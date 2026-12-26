"""Cuts one recorded batch into the app's voice clips.

Each batch in batches.json was recorded as one take, with a 2.5 second
<break> between lines. This finds those pauses, cuts on them, trims the
silence and writes App/iOS/Voice/<clip>.m4a (AAC, mono, 64 kbps).

    python3 tools/voice/split_batch.py BATCH_NUMBER take.mp3 [OUT_DIR]

It stops if the number of pauses doesn't match the number of lines, so a
take with a missed or extra pause never mislabels a clip.
"""
import json, pathlib, re, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
batch = int(sys.argv[1])
src = sys.argv[2]
out = pathlib.Path(sys.argv[3]) if len(sys.argv) > 3 else here.parents[1] / "App/iOS/Voice"
out.mkdir(parents=True, exist_ok=True)
ids = json.loads((here / "batches.json").read_text())[batch]

log = subprocess.run(["ffmpeg", "-hide_banner", "-i", src, "-af", "silencedetect=noise=-40dB:d=1.8",
                      "-f", "null", "-"], capture_output=True, text=True).stderr
starts = [float(x) for x in re.findall(r"silence_start: ([\d.]+)", log)]
ends = [float(x) for x in re.findall(r"silence_end: ([\d.]+)", log)]
if len(ends) != len(ids) - 1:
    sys.exit(f"batch {batch}: found {len(ends)} pauses, expected {len(ids) - 1}; record it again")
cuts = [0.0] + [(s + e) / 2 for s, e in zip(starts, ends)] + [None]
trim = ("silenceremove=start_periods=1:start_threshold=-45dB,areverse,"
        "silenceremove=start_periods=1:start_threshold=-45dB,areverse,afade=t=in:d=0.02")
for i, clip in enumerate(ids):
    a, b = cuts[i], cuts[i + 1]
    cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-ss", f"{a:.3f}", "-i", src]
    if b is not None:
        cmd += ["-t", f"{b - a:.3f}"]
    cmd += ["-af", trim, "-ac", "1", "-c:a", "aac", "-b:a", "64k", str(out / f"{clip}.m4a")]
    subprocess.run(cmd, check=True)
    print(clip)
