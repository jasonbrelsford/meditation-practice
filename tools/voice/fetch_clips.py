"""Copies finished voices from the orbit-voices Worker into the app.

    python3 tools/voice/fetch_clips.py https://orbit-voices.<account>.workers.dev [--samples OUT_DIR]

Only voices whose every line is recorded are copied, so the app never mixes a
recorded voice with the phone voice. Each clip is trimmed and converted to AAC
(mono, 48 kbps) as App/iOS/Voice/<voice>_<clip>.m4a. Needs ffmpeg.
With --samples it also writes each voice's sample line to OUT_DIR/<voice>.m4a,
including voices that aren't finished yet.
"""
import json, pathlib, subprocess, sys, tempfile, urllib.request

here = pathlib.Path(__file__).resolve().parent
lines = json.loads((here / "lines.json").read_text())
base = sys.argv[1].rstrip("/")
samples = pathlib.Path(sys.argv[sys.argv.index("--samples") + 1]) if "--samples" in sys.argv else None
out = here.parents[1] / "App/iOS/Voice"
out.mkdir(parents=True, exist_ok=True)
trim = ("silenceremove=start_periods=1:start_threshold=-50dB,areverse,"
        "silenceremove=start_periods=1:start_threshold=-50dB,areverse,afade=t=in:d=0.02")

def get(path):
    with urllib.request.urlopen(base + path, timeout=60) as r:
        return r.read()

def convert(mp3, dest):
    with tempfile.NamedTemporaryFile(suffix=".mp3") as f:
        f.write(mp3); f.flush()
        subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", f.name, "-af", trim,
                        "-ac", "1", "-c:a", "aac", "-b:a", "48k", str(dest)], check=True)

status = json.loads(get("/status"))
for v in status["voices"]:
    if samples and v["sample"]:
        samples.mkdir(parents=True, exist_ok=True)
        convert(get(f"/clip/{v['id']}/intro_settle.mp3"), samples / f"{v['id']}.m4a")
    if v["recorded"] < v["of"]:
        print(f"{v['id']}: {v['recorded']} of {v['of']} recorded, not copied yet")
        continue
    for clip in lines:
        convert(get(f"/clip/{v['id']}/{clip}.mp3"), out / f"{v['id']}_{clip}.m4a")
    print(f"{v['id']}: copied {len(lines)} clips")
