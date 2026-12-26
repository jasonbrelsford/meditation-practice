"""Makes the sound samples Orbit offers, from code only (nothing recorded or sampled).

    python3 tools/sound/make_samples.py OUT_DIR [SECONDS]

Writes one .m4a per sound. The app makes the same sounds live (App/iOS/Soundscape.swift);
this script mirrors its numbers so they can be listened to without a phone.
Levels are kept low on purpose: about -26 dBFS RMS.
"""
import math, pathlib, subprocess, sys, tempfile, wave
import numpy as np

RATE = 44100
out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
SECONDS = float(sys.argv[2]) if len(sys.argv) > 2 else 120.0
n = int(RATE * SECONDS)
t = np.arange(n) / RATE
rng = np.random.default_rng(7)

def brown_noise(count):
    # Integrated white noise with a leak, so it stays centered: a soft, low rumble like distant surf.
    white = rng.standard_normal(count)
    out = np.empty(count); acc = 0.0
    for i in range(count):
        acc = 0.998 * acc + white[i] * 0.02
        out[i] = acc
    return out / (np.max(np.abs(out)) + 1e-9)

def pink_noise(count):
    # Paul Kellet's filter: noise with equal energy per octave, softer than white noise.
    w = rng.standard_normal(count)
    b = np.zeros(7); y = np.empty(count)
    for i, x in enumerate(w):
        b[0] = 0.99886 * b[0] + x * 0.0555179; b[1] = 0.99332 * b[1] + x * 0.0750759
        b[2] = 0.96900 * b[2] + x * 0.1538520; b[3] = 0.86650 * b[3] + x * 0.3104856
        b[4] = 0.55000 * b[4] + x * 0.5329522; b[5] = -0.7616 * b[5] - x * 0.0168980
        y[i] = b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + x * 0.5362; b[6] = x * 0.115926
    return y / (np.max(np.abs(y)) + 1e-9)

def fade(sig, seconds=6.0):
    k = int(RATE * seconds)
    env = np.ones(len(sig)); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, math.pi, k))
    env[:k] = ramp; env[-k:] = ramp[::-1]
    return sig * (env[:, None] if sig.ndim == 2 else env)

def level(sig, rms_db=-26.0):
    rms = np.sqrt(np.mean(sig ** 2)); return sig * (10 ** (rms_db / 20) / (rms + 1e-12))

def save(name, sig, note):
    sig = fade(level(sig))
    stereo = sig if sig.ndim == 2 else np.stack([sig, sig], axis=1)
    pcm = (np.clip(stereo, -1, 1) * 32767).astype("<i2")
    with tempfile.NamedTemporaryFile(suffix=".wav") as f:
        with wave.open(f.name, "wb") as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", f.name,
                        "-c:a", "aac", "-b:a", "160k", str(out / f"{name}.m4a")], check=True)
    print(f"{name}.m4a  {note}")

bed = pink_noise(n) * 0.35

# 1-2. Binaural beats (headphones only): a different tone in each ear; the beat is heard, not played.
for beat, carrier, label in ((10, 200, "alpha 10 Hz"), (6, 180, "theta 6 Hz")):
    left = np.sin(2 * math.pi * carrier * t); right = np.sin(2 * math.pi * (carrier + beat) * t)
    save(f"binaural-{beat}hz-headphones", np.stack([left + bed, right + bed], axis=1),
         f"{label} binaural beat on a {carrier} Hz tone, soft pink noise under it. Headphones only.")

# 3. Monaural beat (works on a speaker): both tones in both ears, so the beat is in the air.
beat, carrier = 6, 180
mono = 0.5 * (np.sin(2 * math.pi * (carrier - beat / 2) * t) + np.sin(2 * math.pi * (carrier + beat / 2) * t))
save("monaural-6hz-speaker", mono + bed, "6 Hz monaural beat on a 180 Hz tone, for a speaker.")

# 4. Isochronic tone (works on a speaker): one tone pulsed on and off with smooth edges.
pulse = 0.5 - 0.5 * np.cos(2 * math.pi * 6 * t)
save("isochronic-6hz-speaker", np.sin(2 * math.pi * 180 * t) * pulse ** 2 + bed, "180 Hz tone pulsing 6 times a second, for a speaker.")

# 5. Breath pacer: a soft swell for 4 seconds in, a fall for 6 out (6 breaths a minute).
cycle = 10.0; ph = (t % cycle)
env = np.where(ph < 4, 0.5 - 0.5 * np.cos(math.pi * ph / 4), 0.5 + 0.5 * np.cos(math.pi * (ph - 4) / 6))
swell = (np.sin(2 * math.pi * 110 * t) + 0.5 * np.sin(2 * math.pi * 165 * t) + 0.25 * np.sin(2 * math.pi * 220 * t)) / 1.75
save("breath-pacer-6-per-minute", swell * (0.15 + 0.85 * env) + bed * (0.6 + 0.4 * env),
     "Swells as you breathe in for 4, fades as you breathe out for 6. Any speaker.")

# 6. Plain steady sound, the comparison: brown noise, like distant surf.
save("steady-brown-noise", brown_noise(n), "Steady low noise with no beat, to compare against.")
