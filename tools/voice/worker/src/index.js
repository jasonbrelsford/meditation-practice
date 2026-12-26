// Orbit voice recorder.
//
// Every 15 minutes it records the next few missing clips, until it reaches the day's
// neuron cap, then waits for the next UTC day. It records the sample line for every
// voice first, so each voice can be heard early, then finishes one voice at a time.
//
//   GET /status                    how far each voice has got and today's spend
//   GET /clip/<voice>/<clip>.mp3   a finished clip
import lines from "../../lines.json";
import voices from "../../voices.json";

const SAMPLE = "intro_settle";
const PER_RUN = 12;

export function plan(done) {
  // done: Set of "voice/clip/hash" already recorded. Returns jobs in recording order.
  const jobs = [];
  const add = (v, clip) => {
    const text = spoken(v, clip);
    const hash = textHash(text);
    if (!done.has(`${v.id}/${clip}/${hash}`)) jobs.push({ voice: v, clip, text, hash });
  };
  for (const v of voices) add(v, SAMPLE);
  for (const v of voices) for (const clip of Object.keys(lines)) if (clip !== SAMPLE) add(v, clip);
  return jobs;
}

export function spoken(voice, clip) {
  // A voice can respell words it says badly, e.g. {"Dahn-tyen": "Don-tyen"}.
  let text = lines[clip];
  for (const [from, to] of Object.entries(voice.respell || {})) text = text.split(from).join(to);
  return text;
}

export function textHash(text) {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619);
  return (h >>> 0).toString(16);
}

/// Real speech runs well above 150 bytes of MP3 a character; silence comes in far below.
export function tooSmall(bytes, text) {
  return bytes < 1500 + 150 * text.length;
}

const today = () => new Date().toISOString().slice(0, 10);

async function record(env) {
  const day = today();
  const cap = Number(env.DAILY_NEURON_CAP);
  const perChar = Number(env.NEURONS_PER_CHAR);
  const row = await env.DB.prepare("SELECT neurons FROM usage WHERE day = ?").bind(day).first();
  let spent = row ? row.neurons : 0;
  const { results } = await env.DB.prepare("SELECT voice, clip, text_hash FROM clips").all();
  const done = new Set(results.map((r) => `${r.voice}/${r.clip}/${r.text_hash}`));
  let made = 0;
  for (const job of plan(done)) {
    if (made >= PER_RUN) break;
    const cost = job.text.length * perChar;
    if (spent + cost > cap) break; // keep the order: wait for tomorrow rather than skip ahead
    const audio = await env.AI.run(env.MODEL, { text: job.text, speaker: job.voice.speaker, encoding: "mp3" }, { returnRawResponse: true });
    const bytes = new Uint8Array(await audio.arrayBuffer());
    if (!audio.ok) throw new Error(`recording ${job.voice.id}/${job.clip} failed: ${audio.status}`);
    // A clip far too small for its text is silence (Pandora's "Bye-hway." came back as 2.4 KB of it).
    if (tooSmall(bytes.length, job.text)) throw new Error(`recording ${job.voice.id}/${job.clip} looks silent: ${bytes.length} bytes`);
    let bin = "";
    for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    // The same audio as another of this voice's lines means the model failed on one of them.
    const twin = await env.DB.prepare("SELECT clip FROM clips WHERE voice = ? AND clip != ? AND audio_b64 = ?")
      .bind(job.voice.id, job.clip, btoa(bin)).first();
    if (twin) throw new Error(`recording ${job.voice.id}/${job.clip} is identical to ${twin.clip}`);
    spent += cost;
    made += 1;
    await env.DB.batch([
      env.DB.prepare("INSERT OR REPLACE INTO clips (voice, clip, text_hash, chars, audio_b64, created_at) VALUES (?, ?, ?, ?, ?, ?)")
        .bind(job.voice.id, job.clip, job.hash, job.text.length, btoa(bin), new Date().toISOString()),
      env.DB.prepare("INSERT INTO usage (day, neurons, clips) VALUES (?, ?, 1) ON CONFLICT(day) DO UPDATE SET neurons = neurons + ?, clips = clips + 1")
        .bind(day, cost, cost),
    ]);
  }
  return made;
}

async function status(env) {
  const { results } = await env.DB.prepare("SELECT voice, clip, text_hash FROM clips").all();
  const done = new Set(results.map((r) => `${r.voice}/${r.clip}/${r.text_hash}`));
  const left = plan(done);
  const total = Object.keys(lines).length;
  const usage = await env.DB.prepare("SELECT day, neurons, clips FROM usage ORDER BY day DESC LIMIT 7").all();
  return {
    voices: voices.map((v) => ({
      id: v.id,
      recorded: total - left.filter((j) => j.voice.id === v.id).length,
      of: total,
      sample: !left.some((j) => j.voice.id === v.id && j.clip === SAMPLE),
    })),
    clipsLeft: left.length,
    neuronsLeft: Math.round(left.reduce((n, j) => n + j.text.length, 0) * Number(env.NEURONS_PER_CHAR)),
    dailyCap: Number(env.DAILY_NEURON_CAP),
    recentDays: usage.results,
  };
}

export default {
  async scheduled(_event, env, ctx) {
    ctx.waitUntil(record(env));
  },
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/status") return Response.json(await status(env));
    const m = url.pathname.match(/^\/clip\/([a-z0-9]+)\/([a-zA-Z0-9_]+)\.mp3$/);
    if (m) {
      const row = await env.DB.prepare("SELECT audio_b64 FROM clips WHERE voice = ? AND clip = ?").bind(m[1], m[2]).first();
      if (!row) return new Response("not recorded yet", { status: 404 });
      const bin = atob(row.audio_b64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new Response(bytes, { headers: { "content-type": "audio/mpeg", "cache-control": "public, max-age=86400" } });
    }
    return new Response("Orbit voice recorder. See /status.", { status: 200 });
  },
};
