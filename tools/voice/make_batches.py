"""Prints each recording batch's text, ready to paste into the text-to-speech tool.

Lines in a batch are joined with a 2.5 second <break>, which split_batch.py
cuts on. batches.json says which clips go in which batch. Pass --regroup to
rebuild batches.json from lines.json (about 500 characters per batch); every
take recorded before that must then be recorded again.
"""
import json, pathlib, sys

here = pathlib.Path(__file__).resolve().parent
lines = json.loads((here / "lines.json").read_text())
if "--regroup" in sys.argv or not (here / "batches.json").exists():
    batches, current, size = [], [], 0
    for clip, text in lines.items():
        if current and (size + len(text) > 500 or len(current) >= 10):
            batches.append(current)
            current, size = [], 0
        current.append(clip)
        size += len(text)
    if current:
        batches.append(current)
    (here / "batches.json").write_text(json.dumps(batches))
batches = json.loads((here / "batches.json").read_text())
missing = set(lines) - {c for b in batches for c in b}
if missing:
    sys.exit(f"lines not in any batch: {sorted(missing)}; run with --regroup")
for n, ids in enumerate(batches):
    print(f"--- batch {n}")
    print(' <break time="2.5s" /> '.join(lines[i] for i in ids))
