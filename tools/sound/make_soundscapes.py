"""Layered background soundscapes for Orbit: soft, slow, and meant to sit far in the background.

Each one is a bed (surf, rain, wind or a warm drone) with a quiet chord pad, and a breathing-paced
beat mixed well underneath. The same recipes are synthesized live in App/iOS/Soundscape.swift.
Everything is made here from scratch, so there is no licence question.

Usage: python3 make_soundscapes.py OUTDIR [seconds]
"""
import math, subprocess, sys
import numpy as np

SR = 44100
rng = np.random.default_rng(7)

def onepole_lp(x, fc):
    a = math.exp(-2 * math.pi * fc / SR)
    y = np.empty_like(x); s = 0.0
    for i in range(len(x)):
        s = (1 - a) * x[i] + a * s; y[i] = s
    return y

def lp(x, fc, order=2):
    for _ in range(order): x = onepole_lp(x, fc)
    return x

def hp(x, fc):
    return x - lp(x, fc, 1)

def pink(n):
    # Voss-McCartney-ish via filtered white: sum of one-pole lowpasses
    w = rng.standard_normal(n)
    b = [0.99886, 0.99332, 0.96900, 0.86650, 0.55000]
    g = [0.0555179, 0.0750759, 0.1538520, 0.3104856, 0.5329522]
    out = np.zeros(n)
    for bi, gi in zip(b, g):
        s = 0.0; y = np.empty(n)
        for i in range(n):
            s = bi * s + gi * w[i]; y[i] = s
        out += y
    return out * 0.11

def brown(n):
    w = rng.standard_normal(n) * 0.02
    y = np.empty(n); s = 0.0
    for i in range(n):
        s = 0.998 * s + w[i]; y[i] = s
    return y

def smooth_random(n, every_s, lo, hi):
    """A slowly wandering value between lo and hi, new target every ~every_s seconds."""
    pts = int(n / (every_s * SR)) + 3
    vals = rng.uniform(lo, hi, pts)
    t = np.linspace(0, pts - 1, n)
    i = np.floor(t).astype(int); f = t - i
    f = 0.5 - 0.5 * np.cos(np.pi * f)
    return vals[i] * (1 - f) + vals[np.minimum(i + 1, pts - 1)] * f

def pad(n, t, notes, level=1.0, detune=0.6):
    """Soft chord: each note is two slightly detuned sines with a slow swell, no attack.

    The two partials sit `detune` Hz either side of the note, so the chord pulses 2 x detune
    times a second (1.2 Hz, about 72 a minute: the "heartbeat"). With detune=0 it holds steady."""
    out = np.zeros((n, 2))
    for k, f in enumerate(notes):
        swell = 0.55 + 0.45 * np.sin(2 * np.pi * t / (23 + 7 * k) + k)
        for d, pan in ((-detune, 0.35), (detune, 0.65)):
            ph = rng.uniform(0, 2 * np.pi)
            s = np.sin(2 * np.pi * (f + d) * t + ph) + 0.18 * np.sin(2 * np.pi * 2 * (f + d) * t + ph)
            out[:, 0] += s * swell * (1 - pan)
            out[:, 1] += s * swell * pan
    return out * level / len(notes)

def beat(n, t, carrier, freq, level):
    """Binaural beat (left carrier, right carrier + freq), very low."""
    l = np.sin(2 * np.pi * carrier * t)
    r = np.sin(2 * np.pi * (carrier + freq) * t)
    return np.stack([l, r], 1) * level

def surf(n, t):
    # Waves every ~9 s with natural variation: noise swelled by a slow, uneven envelope.
    period = smooth_random(n, 30, 8, 12)
    phase = np.cumsum(1 / (period * SR))
    env = (0.5 - 0.5 * np.cos(2 * np.pi * phase)) ** 1.6
    env = 0.25 + 0.75 * env
    l = lp(brown(n) * 0.8 + pink(n) * 1.0, 1800) * env
    r = lp(brown(n) * 0.8 + pink(n) * 1.0, 1800) * np.roll(env, int(0.4 * SR))
    return np.stack([l, r], 1)

def rain(n, t):
    bed_l = lp(hp(pink(n), 300), 2500); bed_r = lp(hp(pink(n), 300), 2500)
    drops = np.zeros((n, 2))
    count = int(n / SR * 9)
    for _ in range(count):
        at = rng.integers(0, n - 4000); f = rng.uniform(1500, 3200); length = 2200
        tt = np.arange(length) / SR
        d = np.sin(2 * np.pi * f * tt) * np.exp(-tt * rng.uniform(60, 120)) * rng.uniform(0.02, 0.07)
        pan = rng.uniform(0.15, 0.85)
        drops[at:at + length, 0] += d * (1 - pan); drops[at:at + length, 1] += d * pan
    drops[:, 0] = lp(drops[:, 0], 3500, 1); drops[:, 1] = lp(drops[:, 1], 3500, 1)
    swell = smooth_random(n, 20, 0.75, 1.0)
    return np.stack([bed_l * swell, bed_r * swell], 1) + drops

def wind(n, t):
    gust = smooth_random(n, 12, 0.35, 1.0)
    cut = smooth_random(n, 9, 500, 1400)
    l = pink(n); r = pink(n)
    # A slowly moving low-pass gives the whoosh; approximate with two fixed filters blended.
    lo_l, hi_l = lp(l, 500), lp(l, 1400); lo_r, hi_r = lp(r, 500), lp(r, 1400)
    m = (cut - 500) / 900
    return np.stack([(lo_l * (1 - m) + hi_l * m) * gust, (lo_r * (1 - m) + hi_r * m) * gust], 1) * 1.6

def bowl(n, t):
    """Sparse, distant singing-bowl tones every 25 to 45 seconds."""
    out = np.zeros((n, 2))
    at = int(rng.uniform(3, 8) * SR)
    while at < n:
        base = rng.choice([220.0, 261.6, 293.7])
        length = min(n - at, int(14 * SR)); tt = np.arange(length) / SR
        tone = (np.sin(2 * np.pi * base * tt) * np.exp(-tt * 0.35)
                + 0.35 * np.sin(2 * np.pi * base * 2.76 * tt) * np.exp(-tt * 0.8)
                + 0.12 * np.sin(2 * np.pi * base * 5.4 * tt) * np.exp(-tt * 1.6))
        tone *= np.minimum(1, tt * 40) * 0.18
        pan = rng.uniform(0.3, 0.7)
        out[at:at + length, 0] += tone * (1 - pan); out[at:at + length, 1] += tone * pan
        at += int(rng.uniform(25, 45) * SR)
    return out

def norm_rms(x, db):
    rms = np.sqrt(np.mean(x ** 2)) + 1e-12
    return x * (10 ** (db / 20) / rms)

RECIPES = {
    # name: (bed, pad notes, beat carrier, beat Hz, extra)
    "surf-and-pad": ("surf", [110.0, 164.8, 220.0, 277.2], 180.0, 6.0, None),
    "soft-rain": ("rain", [98.0, 146.8, 196.0, 246.9], 170.0, 6.0, None),
    "warm-drone": ("wind", [55.0, 110.0, 165.0, 220.0], 160.0, 10.0, None),
    "distant-bowls": ("wind", [130.8, 196.0, 261.6], 180.0, 6.0, "bowl"),
}

def make(name, seconds):
    bed_name, notes, carrier, bfreq, extra = RECIPES[name]
    n = int(seconds * SR); t = np.arange(n) / SR
    bed = {"surf": surf, "rain": rain, "wind": wind}[bed_name](n, t)
    mix = norm_rms(bed, -30)
    p = pad(n, t, notes)
    mix += norm_rms(p, -37 if bed_name != "wind" else -33)
    if extra == "bowl":
        mix += norm_rms(bowl(n, t), -38)
    # The beat sits about 16 dB under the bed: there if you listen for it, not otherwise.
    mix += norm_rms(beat(n, t, carrier, bfreq, 1.0), -46)
    # Gentle on phone speakers: roll off the very low end and the top.
    for c in range(2):
        mix[:, c] = lp(hp(mix[:, c], 70), 6000, 1)
    mix = norm_rms(mix, -28)
    fade = int(8 * SR); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fade))
    mix[:fade] *= ramp[:, None]; mix[-fade:] *= ramp[::-1, None]
    peak = np.max(np.abs(mix))
    if peak > 0.89: mix *= 0.89 / peak
    return mix

def write_m4a(path, x):
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes()
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2",
                    "-i", "-", "-c:a", "aac", "-b:a", "160k", path], input=pcm, check=True)

if __name__ == "__main__":
    out = sys.argv[1]; seconds = float(sys.argv[2]) if len(sys.argv) > 2 else 120
    for name in RECIPES:
        write_m4a(f"{out}/{name}.m4a", make(name, seconds))
        print("wrote", name)


def smooth(x, a, b):
    y = np.clip((x - a) / (b - a), 0, 1)
    return y * y * (3 - 2 * y)


def journey(seconds):
    """The default arc: surf and pad alone, rain drifting in, then sparse bowls, then a settled mix.

    In the app the arc follows the sit's own length; here it is squeezed into `seconds`.
    """
    n = int(seconds * SR); t = np.arange(n) / SR; p = t / seconds
    s = norm_rms(surf(n, t), -30)
    r = norm_rms(rain(n, t), -30)
    w_rain = 0.75 * smooth(p, 0.2, 0.5)
    w_surf = np.sqrt(1 - w_rain ** 2)
    mix = s * w_surf[:, None] + r * w_rain[:, None]
    mix += norm_rms(pad(n, t, [110.0, 164.8, 220.0, 277.2]), -37)
    # Bowls in the pad's key, swelling in softly so they never sound like the struck end bell.
    bowls = np.zeros((n, 2)); at = int(0.45 * n)
    while at < n - int(4 * SR):
        base = rng.choice([220.0, 277.2, 329.6]); length = min(n - at, int(14 * SR)); tt = np.arange(length) / SR
        tone = (np.sin(2 * np.pi * base * tt) * np.exp(-tt * 0.35)
                + 0.3 * np.sin(2 * np.pi * base * 2.76 * tt) * np.exp(-tt * 0.8)) * np.minimum(1, tt / 0.4) * 0.05
        pan = rng.uniform(0.3, 0.7)
        bowls[at:at + length, 0] += tone * (1 - pan); bowls[at:at + length, 1] += tone * pan
        at += int(rng.uniform(30, 50) * SR)
    mix += bowls * (10 ** (-30 / 20) / 0.05) * 0.9 * smooth(p, 0.45, 0.65)[:, None]
    mix += norm_rms(beat(n, t, 180.0, 6.0, 1.0), -46)
    for c in range(2):
        mix[:, c] = lp(hp(mix[:, c], 70), 6000, 1)
    mix = norm_rms(mix, -28)
    fade = int(6 * SR); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fade))
    mix[:fade] *= ramp[:, None]; mix[-fade:] *= ramp[::-1, None]
    peak = np.max(np.abs(mix))
    if peak > 0.89: mix *= 0.89 / peak
    return mix


def bucket_drop(f0, amp):
    """One drop landing in a bucket of water: a soft rising plink with a hollow body. About half a second."""
    n = int(0.6 * SR); tt = np.arange(n) / SR
    attack = 1 - np.exp(-tt / 0.002)
    freq = f0 * (1 + 0.45 * (1 - np.exp(-tt / 0.012)))
    phase = 2 * np.pi * np.cumsum(freq) / SR
    plink = np.sin(phase) * np.exp(-tt / 0.05)
    body = 0.35 * np.sin(2 * np.pi * f0 * 0.42 * tt) * np.exp(-tt / 0.22) \
         + 0.2 * np.sin(2 * np.pi * f0 * 1.27 * tt) * np.exp(-tt / 0.12)
    return (plink + body) * attack * amp


def arc_times(total):
    """When each layer comes in, in seconds of a sit `total` seconds long (same as the app)."""
    rain_in = max(30, 0.05 * total); rain_len = max(40, 0.08 * total)
    surf_in = max(rain_in + rain_len + 30, 0.3 * total); surf_len = max(60, 0.25 * total)
    bowls_in = max(surf_in + 60, 0.6 * total)
    return rain_in, rain_len, surf_in, surf_len, bowls_in


def journey2(seconds, sit_seconds):
    """The journey as Jason asked on Dec 26: the chord pad alone, then very light outdoor rain with a
    drop landing in a bucket every 13 to 20 seconds, then soft surf, then sparse bowls late in the sit.

    `sit_seconds` is the length of the sit being imitated; the arc is squeezed into `seconds`,
    but drops and bowls keep their real spacing.
    """
    n = int(seconds * SR); t = np.arange(n) / SR
    ts = t * sit_seconds / seconds           # where in the imagined sit each sample falls
    rain_in, rain_len, surf_in, surf_len, bowls_in = arc_times(sit_seconds)
    w_rain = 0.55 * smooth(ts, rain_in, rain_in + rain_len)
    w_surf = 0.6 * smooth(ts, surf_in, surf_in + surf_len)
    p = norm_rms(pad(n, t, [110.0, 164.8, 220.0, 277.2]), -34)
    pad_in = smooth(t, 0, 20)
    mix = p * pad_in[:, None]
    light_rain = norm_rms(lp(hp(pink(n), 400), 3000)[:, None] * np.ones((1, 2)) * 0.5
                          + np.stack([lp(hp(pink(n), 400), 3000), lp(hp(pink(n), 400), 3000)], 1), -30)
    mix += light_rain * w_rain[:, None]
    mix += norm_rms(surf(n, t), -30) * w_surf[:, None]
    # Drops in a bucket, real spacing, once the rain is in.
    drops = np.zeros((n, 2)); at = None; bowl_times = []
    i = int(np.argmax(w_rain > 0.3 * 0.55)) if np.any(w_rain > 0.3 * 0.55) else n
    at = i + int(rng.uniform(2, 8) * SR)
    drop_times = []
    while at < n - int(0.6 * SR):
        d = bucket_drop(rng.uniform(700, 950), rng.uniform(0.035, 0.055))
        pan = rng.uniform(0.55, 0.65)
        drops[at:at + len(d), 0] += d * (1 - pan); drops[at:at + len(d), 1] += d * pan
        drop_times.append(at / SR)
        at += int(rng.uniform(13, 20) * SR)
    mix += drops
    # Sparse bowls late in the sit, never within 3 seconds of a drop.
    bowls = np.zeros((n, 2))
    start = np.argmax(ts >= bowls_in) if np.any(ts >= bowls_in) else n
    at = start + int(5 * SR)
    while at < n - int(4 * SR):
        if any(abs(at / SR - d) < 3 for d in drop_times):
            at += int(3.5 * SR); continue
        base = rng.choice([220.0, 277.2, 329.6]); length = min(n - at, int(14 * SR)); tt = np.arange(length) / SR
        tone = (np.sin(2 * np.pi * base * tt) * np.exp(-tt * 0.35)
                + 0.3 * np.sin(2 * np.pi * base * 2.76 * tt) * np.exp(-tt * 0.8)) * np.minimum(1, tt / 0.4) * 0.03
        bowls[at:at + length, 0] += tone * 0.5; bowls[at:at + length, 1] += tone * 0.5
        at += int(rng.uniform(30, 50) * SR)
    mix += bowls
    mix += norm_rms(beat(n, t, 180.0, 6.0, 1.0), -46)
    for c in range(2):
        mix[:, c] = lp(hp(mix[:, c], 70), 7000, 1)
    mix *= 10 ** (-28 / 20) / (np.sqrt(np.mean(mix[-n // 3:] ** 2)) + 1e-12)
    fade = int(4 * SR); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fade))
    mix[-fade:] *= ramp[::-1, None]
    peak = np.max(np.abs(mix))
    if peak > 0.89: mix *= 0.89 / peak
    return mix, drop_times


def chord_default(seconds, heartbeat=True, beat_on=True):
    """The default sound since Dec 26: the chord (with or without its heartbeat pulse) and the quiet 6 Hz beat.
    Levels match the app: chord at 0.02 RMS, beat at 0.005 RMS."""
    n = int(seconds * SR); t = np.arange(n) / SR
    mix = norm_rms(pad(n, t, [110.0, 164.8, 220.0, 277.2], detune=0.6 if heartbeat else 0.0), -34)
    if beat_on:
        mix += norm_rms(beat(n, t, 180.0, 6.0, 1.0), -46)
    for c in range(2):
        mix[:, c] = lp(hp(mix[:, c], 70), 7000, 1)
    mix = norm_rms(mix, -30)
    fade = int(6 * SR); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fade))
    mix[:fade] *= ramp[:, None]; mix[-fade:] *= ramp[::-1, None]
    return mix


def follow_rates(seconds, heart=None, breath=None, baseline=None):
    """Per-second heartbeat and swell rates, following the app's rules (App/Shared/Follow.swift).
    heart and breath are functions of time in seconds returning a reading or None."""
    import statistics, math
    hr_rate, hr_recent, hr_good = 72.0, [], None
    fb = (lambda b: max(3, b) if b <= 6 else max(6, 0.75 * b))
    fallback = fb(baseline) if baseline and 2 <= baseline <= 30 else 6.0
    br_rate, br_recent, br_good = fallback, [], None
    out = []
    for t in range(int(seconds) + 1):
        h = heart(t) if heart else None
        if h is not None and math.isfinite(h) and 35 <= h <= 200:
            hr_recent = (hr_recent + [h])[-15:]; hr_good = t
        elif hr_good is not None and t - hr_good > 60:
            hr_recent = []
        tg = 72.0 if not hr_recent else min(72, max(50, statistics.median(hr_recent) * 0.93))
        if t: hr_rate += max(-0.05, min(0.05, tg - hr_rate))
        b = breath(t) if breath else None
        if b is not None and math.isfinite(b) and 2 <= b <= 30:
            br_recent = (br_recent + [b])[-30:]; br_good = t
        elif br_good is not None and t - br_good > 60:
            br_recent = []
        tb = fallback if not br_recent else fb(statistics.median(br_recent))
        if t: br_rate += max(-0.02, min(0.02, tb - br_rate))
        out.append((hr_rate, br_rate))
    return np.array(out)


def adaptive(seconds, rates, chord=True, heartbeat=True, swell=True, beat_on=True):
    """The chord with a heartbeat pulse and breath swell whose rates change each second, as in the app."""
    n = int(seconds * SR); t = np.arange(n) / SR
    sec = np.minimum(t.astype(int), len(rates) - 1)
    pulse = rates[sec, 0]; brate = rates[sec, 1]
    detune = pulse / 120.0 if heartbeat else np.zeros(n)
    breath_phase = np.cumsum(brate / 60.0) / SR % 1.0
    share = 0.4
    env = np.where(breath_phase < share, 0.5 - 0.5 * np.cos(np.pi * breath_phase / share),
                   0.5 + 0.5 * np.cos(np.pi * (breath_phase - share) / (1 - share)))
    sg = 1 - 0.37 * (1 - env) if swell else np.ones(n)
    mix = np.zeros((n, 2))
    if chord:
        out = np.zeros((n, 2))
        for k, f in enumerate([110.0, 164.8, 220.0, 277.2]):
            sw = 0.55 + 0.45 * np.sin(2 * np.pi * t / (23 + 7 * k) + k)
            for sign, pan in ((-1, 0.35), (1, 0.65)):
                ph = np.cumsum(2 * np.pi * (f + sign * detune) / SR) + rng.uniform(0, 2 * np.pi)
                s = (np.sin(ph) + 0.18 * np.sin(2 * ph)) * sw
                out[:, 0] += s * (1 - pan); out[:, 1] += s * pan
        out = norm_rms(out / 4, -34)
        mix += out * sg[:, None]
    elif heartbeat:
        hp_ = np.cumsum(pulse / 60.0) / SR % 1.0
        e = np.where(hp_ < 0.45, np.sin(np.pi * hp_ / 0.45), 0.0)
        tone = np.sin(2 * np.pi * 98 * t) + 0.5 * np.sin(2 * np.pi * 196 * t) + 0.25 * np.sin(2 * np.pi * 294 * t)
        h = tone * e * e * 0.036 * sg
        mix += np.stack([h, h], 1)
    if beat_on:
        mix += norm_rms(beat(n, t, 180.0, 6.0, 1.0), -46)
    for c in range(2):
        mix[:, c] = lp(hp(mix[:, c], 70), 7000, 1)
    mix = norm_rms(mix, -30)
    fade = int(6 * SR); ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fade))
    mix[:fade] *= ramp[:, None]; mix[-fade:] *= ramp[::-1, None]
    return mix
