# The guide's voices

The app plays one short recording per script line, in the voice the user picks
in session setup. `lines.json` is the script: clip id to the exact words. Chinese
point names are spelled the way they should sound (Shyah Dahn-tyen, Hway-yin,
Ming-mun), which also helps the phone's own voice.

## Files

- `lines.json`: every line the app can say.
- `voices.json`: the recorded voices, in picker order. `speaker` is the Aura 2 voice;
  `respell` (optional) swaps words a voice says badly, e.g. `{"Dahn-tyen": "Don-tyen"}`.
- `gen_swift.py`: writes `App/Shared/VoiceLines.swift` from both. Run it after any change.
- `worker/`: the `orbit-voices` Cloudflare Worker that records the clips with Workers AI.
- `fetch_clips.py URL`: copies finished voices from the Worker into `App/iOS/Voice/`
  as `<voice>_<clip>.m4a` (AAC mono 48 kbps, about 1.5 MB a voice).
- `make_batches.py`, `split_batch.py`, `batches.json`: for recording one long take in a
  tool like ElevenLabs and cutting it on its pauses. Not needed with the Worker.

## How the Worker records

It runs every 15 minutes and records the next missing clips with
`@cf/deepgram/aura-2-en`, until it has spent `DAILY_NEURON_CAP` neurons that UTC day
(5,000 of the account's 10,000 free daily neurons, so other Workers keep theirs). It
records every voice's sample line first, then finishes one voice at a time. All five
voices take about 47,000 neurons, so about ten days. `/status` shows progress.
A voice appears in the app's picker only once all its clips are in the app.

Deploy: the Worker is built by Cloudflare Workers Builds from this repo, with the
root directory `tools/voice/worker`.

## Licences

- Deepgram Aura 2 on Workers AI: Deepgram's terms say the output belongs to us and ask
  for no credit, but generated speech must not be passed off as a human, so the app says
  its voices are computer-generated (picker footer and About).
- Never commit audio made under a plan that doesn't allow use in a sold app. The
  ElevenLabs trial takes from Dec 26 were made on a free plan and are not used.

Until a voice is in the app, `VoicePlayer` reads each line with the best installed
iOS voice (Premium, then Enhanced, then default).
