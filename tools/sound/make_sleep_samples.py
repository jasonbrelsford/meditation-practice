"""Renders samples of the Sleep practice's sound, following App/iOS/Soundscape.swift sample for sample
(default sounds: chord with heartbeat pulse, breath swell, 6 Hz beat; headphone version of the beat).

    python3 make_sleep_samples.py OUT_DIR

Writes:
  sleep-easing-shortened.m4a  30 s of the usual sound, the easing squeezed into 3 minutes, 30 s of the
                              sleep sound. In the app the easing takes the meditation plus 15 minutes
                              (25 minutes for a 10-minute meditation). The sound itself plays at real speed.
  sleep-sound-settled.m4a     2 minutes of the full sleep sound, at real speed.
and prints checks for clicks, level jumps and peaks.
"""
import subprocess
import sys

import numpy as np
from scipy.signal import lfilter

SR = 44_100
rng = np.random.default_rng(22_222)


def onepole(x, hz):
    k = 1 - np.exp(-2 * np.pi * hz / SR)
    return lfilter([k], [1, -(1 - k)], x)


def follower(power, seconds):
    """The app's slow power follower: one pole, about `seconds` long."""
    k = 1 / (seconds * SR)
    y = lfilter([k], [1, -(1 - k)], power)
    y[: int(8 * SR)] = np.maximum(y[: int(8 * SR)], power[: int(8 * SR)].mean())  # app starts faster
    return np.maximum(y, 1e-8)


def ease(x):
    x = np.clip(x, 0, 1)
    return 0.5 - 0.5 * np.cos(np.pi * x)


def pulses(n):
    """The deep sleep pulses, as in the app: pink noise softened above 1 kHz, normalised, shaped into
    half-second swells every 1.25 s, in 10 s groups with 5 s gaps, each group easing in and out over 1 s."""
    t = np.arange(n) / SR
    white = rng.uniform(-1, 1, n)
    # Paul Kellet's pink filter, approximated by summed one-pole sections.
    b = [0.99886, 0.99332, 0.96900, 0.86650, 0.55000]
    g = [0.0555179, 0.0750759, 0.1538520, 0.3104856, 0.5329522]
    y = sum(lfilter([gi], [1, -bi], white) for bi, gi in zip(b, g)) + white * 0.5362
    y = onepole(y, 1000)
    y = y / np.sqrt(np.maximum(follower(y * y, 20), 1e-8))
    c = t % 15
    group = np.clip(np.minimum(c, 10 - c), 0, 1)
    gate = 0.5 - 0.5 * np.cos(np.pi * group)
    p = t % 1.25
    swell = np.where(p < 0.5, np.sin(np.pi * p / 0.5) ** 2, 0)
    return y * swell * gate


def render(depth, level=0.35, pulse_level=None):
    n = len(depth)
    t = np.arange(n) / SR
    d = depth
    # Breath: unlocked, 6 a minute, breathing in for 40% of each breath.
    phase = (t * 6 / 60) % 1
    share = 0.4
    env = np.where(phase < share, 0.5 - 0.5 * np.cos(np.pi * phase / share),
                   0.5 + 0.5 * np.cos(np.pi * (phase - share) / (1 - share)))
    sg = 1 - 0.37 * (1 - 0.6 * d) * (1 - env)
    # Heartbeat pulse, 72 a minute with no Watch, easing toward 56; chord partials detuned by pulse/120.
    pulse = 72 + d * (56 - 72)
    detune = np.clip(pulse / 120, 0.3, 0.75)
    l = np.zeros(n); r = np.zeros(n)
    for k, f in enumerate([110, 164.8, 220, 277.2]):
        sw = 0.55 + 0.45 * np.sin(2 * np.pi * t / (23 + 7 * k) + k)
        if k >= 2:
            sw = sw * (1 - 0.8 * d)
        for j, sign in enumerate([-1, 1]):
            ph = 2 * np.pi * np.cumsum(f + sign * detune) / SR
            s = (np.sin(ph) + 0.18 * np.sin(2 * ph)) * sw
            if j == 0:
                l += s * 0.65; r += s * 0.35
            else:
                l += s * 0.35; r += s * 0.65
    l /= 4; r /= 4
    p = follower((l * l + r * r) / 2, 20)
    g = 0.02 / np.sqrt(p) * sg
    L = l * g; R = r * g
    # The beat: 180 Hz carrier, 6 Hz falling to 3 toward sleep, at half its level.
    beat = 6 - 3 * d
    bg = 0.0071 * (1 - 0.5 * d)
    L += np.sin(2 * np.pi * np.cumsum(np.full(n, 180.0)) / SR) * bg
    R += np.sin(2 * np.pi * np.cumsum(180.0 + beat) / SR) * bg
    # Toward sleep: everything down about 6 dB, and the low bed underneath.
    down = 1 - 0.5 * d
    L *= down; R *= down
    white = rng.uniform(-1, 1, (2, n))
    brown = lfilter([0.02], [1, -0.998], white, axis=1)
    bed = np.stack([onepole(brown[0], 300), onepole(brown[1], 300)])
    bp = follower((bed[0] ** 2 + bed[1] ** 2) / 2, 20)
    gb = 0.008 / np.sqrt(bp) * d
    L += bed[0] * gb; R += bed[1] * gb
    if pulse_level is not None:
        pv = pulses(n) * 0.007 * pulse_level
        L += pv; R += pv
    # Master level, faded in over 6 seconds as the app does.
    gain = level * 2.5 * np.minimum(1, t / 6)
    out = np.stack([L * gain, R * gain], axis=1)
    return np.clip(out, -0.9, 0.9)


def checks(name, x):
    step = np.max(np.abs(np.diff(x, axis=0)))
    win = int(0.1 * SR)
    m = len(x) // win
    rms = np.sqrt((x[: m * win] ** 2).reshape(m, win, 2).mean(axis=(1, 2)))
    db = 20 * np.log10(np.maximum(rms, 1e-9))
    body = db[int(8 / 0.1):] if len(db) > 2000 else db  # after the app's own fade-in
    jump = np.max(np.abs(np.diff(body)))
    # Level over 3-second stretches, to see the slow trend rather than the breath swell.
    w3 = int(3 / 0.1)
    trend = [body[i:i + w3].mean() for i in range(0, len(body) - w3, w3)]
    print(f"{name}: peak {20*np.log10(np.max(np.abs(x))):.1f} dBFS, largest sample step {step:.4f}, "
          f"largest 100 ms level change {jump:.2f} dB, level from {trend[0]:.1f} to {trend[-1]:.1f} dB, "
          f"largest 3 s trend step {np.max(np.abs(np.diff(trend))):.2f} dB")


def write_m4a(path, x):
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes()
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2",
                    "-i", "-", "-c:a", "aac", "-b:a", "160k", path], input=pcm, check=True)


def fade_ends(x, start=True):
    f = int(4 * SR)
    ramp = ease(np.linspace(0, 1, f))
    if start:
        x[:f] *= ramp[:, None]
    x[-f:] *= ramp[::-1, None]
    return x


if __name__ == "__main__":
    out = sys.argv[1]
    n1 = int(240 * SR)
    t = np.arange(n1) / SR
    depth = ease((t - 30) / 180)
    a = render(depth)
    checks("sleep-easing-shortened", a[: -int(4 * SR)])
    a = fade_ends(a, start=False)
    write_m4a(f"{out}/sleep-easing-shortened.m4a", a)
    n2 = int(130 * SR)
    b = render(np.ones(n2))[int(10 * SR):]
    checks("sleep-sound-settled", b[: -int(4 * SR)])
    b = fade_ends(b)
    write_m4a(f"{out}/sleep-sound-settled.m4a", b)
    # The settled sound with the deep sleep pulses: they glide in over 30 s (in the app, 10 minutes).
    n3 = int(160 * SR)
    t3 = np.arange(n3) / SR
    c = render(np.ones(n3), pulse_level=np.clip((t3 - 10) / 30, 0, 1))[int(10 * SR):]
    checks("sleep-deep-pulses", c[: -int(4 * SR)])
    c = fade_ends(c)
    write_m4a(f"{out}/sleep-deep-pulses.m4a", c)
