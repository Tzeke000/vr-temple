"""firesound2-1113: fire sounds ROUND 2 (Zeke's picks 11-13 20:2x) + the in-game MIX TABLE + a balance audition.

Zeke kept 1B (synth palm crackle) + 2A (recorded throw — corrected via inbox 11-13; the brief first said 2B). 3A/3B (hit) "sound more like a GUNSHOT" -> 3 new FIRE impacts (3C/3D/3E):
soft attack (no sharp transient), body in the low-mid roar, crackle tail. 10 (fizzle) "doesn't sound like fire fizzling" ->
2 new fire-GOING-OUT candidates (10B/10C): flame flutter collapsing, a soft fwump, dying crackles; no water/steam hiss.
4-9 unchanged (read from the round-1 files). MIX TABLE = per sound its in-game volume_db + unit_size + max_distance;
the audition's balance section plays every sound at its in-game level (NOT normalised).

Usage: python -I fire_build2.py DL_DIR OUT_DIR AUDITION.ogg [--labels]
Helpers below are copied from fire_build.py (round 1 stays byte-for-byte rebuildable).
"""
import sys, os, json, subprocess, argparse, wave
import numpy as np
from scipy import signal

SR = 48000
ap = argparse.ArgumentParser()
ap.add_argument("dl"); ap.add_argument("out"); ap.add_argument("audition"); ap.add_argument("--labels", action="store_true")
ap.add_argument("--piper", default="/home/iris/venvs/iris-v100/bin/piper")
ap.add_argument("--voice", default="/home/iris/IRIS/models/piper/en_US-lessac-high.onnx")
A = ap.parse_args()
os.makedirs(A.out, exist_ok=True)

# ---------------------------------------------------------------- io
def dec(p):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", p, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64)
    return x - x.mean()


def fs(i):  # a downloaded Freesound preview by id
    return dec(os.path.join(A.dl, f"{i}.ogg"))


def write_wav(p, x):
    with wave.open(p, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(np.clip(np.round(x * 32767), -32768, 32767).astype("<i2").tobytes())


def write_ogg(p, x):
    tmp = p + ".tmp.wav"; write_wav(tmp, x)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", "6", p], check=True)
    os.remove(tmp)


# ---------------------------------------------------------------- loudness (BS.1770-4, mono)
def kweight(x):
    b1, a1 = [1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585]
    b2, a2 = [1, -2, 1], [1, -1.99004745483398, 0.99007225036621]
    return signal.lfilter(b2, a2, signal.lfilter(b1, a1, x))


def momentary(x):
    y = kweight(x) ** 2; n = int(0.4 * SR); h = int(0.1 * SR)
    if len(y) < n: y = np.pad(y, (0, n - len(y)))
    return np.array([-0.691 + 10 * np.log10(y[i:i + n].mean() + 1e-12) for i in range(0, len(y) - n + 1, h)])


def integrated(x):
    m = momentary(x); e = 10 ** ((m + 0.691) / 10)
    g = m > -70
    if not g.any(): return -70.0
    rel = -0.691 + 10 * np.log10(e[g].mean()) - 10
    g &= m > rel
    return float(-0.691 + 10 * np.log10(e[g].mean()))


def true_peak_db(x):
    return float(20 * np.log10(np.abs(signal.resample_poly(x, 4, 1)).max() + 1e-12))


def limit(x, ceil_db=-1.0, look=0.003, rel=0.08):
    """look-ahead peak limiter on the 4x-oversampled envelope: gain never jumps, transients are turned down, never clipped"""
    c = 10 ** (ceil_db / 20)
    for _ in range(4):
        up = np.abs(signal.resample_poly(x, 4, 1))
        env = up.reshape(-1, 4).max(1) if len(up) % 4 == 0 else np.abs(x)
        need = np.minimum(1.0, c / (env + 1e-12))
        L = int(look * SR)
        # min over the look-ahead window, then release smoothing
        from scipy.ndimage import minimum_filter1d
        g = minimum_filter1d(need, 2 * L + 1)
        a = np.exp(-1 / (rel * SR)); out = np.empty_like(g); s = 1.0
        for i, v in enumerate(g):
            s = v if v < s else a * s + (1 - a) * v
            out[i] = s
        x = x * out
        if true_peak_db(x) <= ceil_db + 0.05: break
    return x * min(1.0, c / (10 ** (true_peak_db(x) / 20)))


def level(x, target_lufs):
    """role level: the LOUDEST 400 ms of the sound sits at target (max-momentary, like the soundpass set)"""
    y = x
    for _ in range(7):  # the limiter eats level on peaky sounds: re-aim until the max-momentary lands within 0.3 dB
        m = momentary(y).max()
        if abs(m - target_lufs) < 0.3: break
        y = limit(y * 10 ** ((target_lufs - m) / 20))
    return y


# ---------------------------------------------------------------- dsp helpers
def env_ar(n, att, dec, shape=4.0):
    t = np.arange(n) / SR
    a = np.clip(t / max(att, 1e-4), 0, 1)
    d = np.exp(-np.maximum(t - att, 0) * shape / max(dec, 1e-4))
    return a * d


def fade(x, fi=0.003, fo=0.05):
    x = x.copy(); a, b = int(fi * SR), int(fo * SR)
    if a: x[:a] *= np.linspace(0, 1, a)
    if b: x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, hi], "bandpass", fs=SR, output="sos"), x)


def lp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, "lowpass", fs=SR, output="sos"), x)


def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, "highpass", fs=SR, output="sos"), x)


def pink(n, rng):
    X = np.fft.rfft(rng.standard_normal(n)); f = np.fft.rfftfreq(n, 1 / SR); f[0] = f[1]
    y = np.fft.irfft(X / np.sqrt(f), n); return y / np.abs(y).max()


def sweep_filter(x, lo_curve, hi_curve, nper=1024):
    """time-varying band (STFT mask): lo_curve/hi_curve = callables t(0..1)->Hz; soft 12 dB/oct-ish edges"""
    f, t, Z = signal.stft(x, SR, nperseg=nper)
    u = np.clip(t / (len(x) / SR), 0, 1)
    lo = np.array([lo_curve(v) for v in u]); hi = np.array([hi_curve(v) for v in u])
    F = f[:, None] + 1e-3
    M = 1 / (1 + (lo[None, :] / F) ** 4) / (1 + (F / hi[None, :]) ** 4)
    _, y = signal.istft(Z * M, SR, nperseg=nper)
    return y[:len(x)] if len(y) >= len(x) else np.pad(y, (0, len(x) - len(y)))


def crackle(dur, rate, rng, bright=1.0, pop_rate=0.0, size=1.0):
    """Poisson crackle grains: each = a few ms of band-passed noise, exponential decay, random amp (heavy-tailed) + pitch;
    rate = grains/s (can be an array over time); pops = rarer, bigger, lower 'knots popping in the wood'"""
    n = int(dur * SR); y = np.zeros(n)
    rates = np.broadcast_to(np.asarray(rate, float), (n,)) if np.ndim(rate) == 0 else np.interp(np.arange(n), np.linspace(0, n, len(rate)), rate)
    p = rates / SR; hits = np.nonzero(rng.random(n) < p)[0]
    for h in hits:
        L = int(rng.uniform(0.002, 0.012) * SR * size)
        g = rng.standard_normal(L) * np.exp(-np.arange(L) / (L / rng.uniform(3, 6)))
        fc = rng.uniform(1500, 6000) * bright
        g = bp(g, max(200, fc * 0.4), min(SR / 2 - 100, fc * 1.6), 1)
        amp = min(1.0, rng.pareto(2.5) * 0.25 + 0.05)
        e = min(n, h + L); y[h:e] += amp * g[:e - h]
    if pop_rate:
        for h in np.nonzero(rng.random(n) < pop_rate / SR)[0]:
            L = int(rng.uniform(0.02, 0.06) * SR)
            g = rng.standard_normal(L) * np.exp(-np.arange(L) / (L / 5))
            g = bp(g, 300, 3500 * bright, 2) * rng.uniform(1.5, 3.0)
            e = min(n, h + L); y[h:e] += g[:e - h]
    return y / (np.abs(y).max() + 1e-9)


def bed(dur, rng, lo=80, hi=900, flutter=3.0, depth=0.5):
    """the soft 'breathing' roar under a fire: pink noise, band-limited, slowly flickering amplitude"""
    n = int(dur * SR); x = bp(pink(n, rng), lo, hi, 2)
    m = lp(rng.standard_normal(n), flutter, 2); m = m / (np.abs(m).max() + 1e-9)
    return x / (np.abs(x).max() + 1e-9) * (1 - depth / 2 + depth / 2 * m)


def thump(dur, f0, f1, rng, decay=0.25):
    """sub 'whump': a sine gliding f0 -> f1 with a fast exponential decay, + a little low noise for body"""
    n = int(dur * SR); t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t / 0.06); ph = 2 * np.pi * np.cumsum(f) / SR
    s = np.sin(ph) * np.exp(-t / decay)
    s += 0.4 * lp(rng.standard_normal(n), 220, 2) * np.exp(-t / (decay * 0.7)) / 3
    return s / np.abs(s).max()


def room(x, rt=0.5, mix=0.12, rng=None):
    """small diffuse space: convolve with decaying filtered noise (open-air, not a hall)"""
    rng = rng or np.random.default_rng(7)
    n = int(rt * SR); ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (n / 6.9)); ir = lp(ir, 5000)
    ir /= np.sqrt((ir ** 2).sum())
    wet = np.pad(signal.fftconvolve(x, ir), (0, 1))[:len(x) + n]
    dry = np.pad(x, (0, n))
    return (1 - mix) * dry + mix * wet * (np.abs(x).max() / (np.abs(wet).max() + 1e-9))


def speed(x, r):  # r < 1 = slower + deeper (tape-style); r = up/down integer ratio approximated
    from fractions import Fraction
    fr = Fraction(r).limit_denominator(40)
    return signal.resample_poly(x, fr.denominator, fr.numerator)


def seg(x, a, b): return x[int(a * SR):int(b * SR)]


def nrm(x): return x / (np.abs(x).max() + 1e-9)


def mix(*parts):
    n = max(len(p) for _, p in parts); y = np.zeros(n)
    for g, p in parts: y[:len(p)] += g * p
    return y


def at(x, t, n=None):  # place x starting at t seconds
    y = np.zeros(int(t * SR) + len(x) if n is None else n); s = int(t * SR); e = min(len(y), s + len(x))
    y[s:e] = x[:e - s]; return y


# ---------------------------------------------------------------- round-2 helpers
def env_soft(n, att, tau):
    """raised-cosine attack (NO instant onset — the gunshot tell was a 4-5 ms attack) then exponential decay"""
    t = np.arange(n) / SR
    a = 0.5 - 0.5 * np.cos(np.pi * np.clip(t / max(att, 1e-4), 0, 1))
    return a * np.exp(-np.maximum(t - att, 0) / max(tau, 1e-4))


def whomp(dur, f0, f1, att, tau, rng):
    """low 'fwump' with a SOFT attack (unlike round-1 thump(), which starts at full level = a bang)"""
    n = int(dur * SR); t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t / 0.08); s = np.sin(2 * np.pi * np.cumsum(f) / SR)
    s += 0.5 * nrm(lp(rng.standard_normal(n), 250, 2))
    return nrm(s * env_soft(n, att, tau))


def flutter(n, f0, f1, depth, rng, jitter=0.25):
    """flame flutter AM: a rate gliding f0->f1 Hz + slow random flicker"""
    ph = 2 * np.pi * np.cumsum(np.linspace(f0, f1, n)) / SR
    fl = nrm(lp(rng.standard_normal(n), 12, 2))
    return 1 + depth * np.sin(ph) + jitter * fl


def detransient(x, upto_s=0.3, thr_db=5.0):
    """turn down anything that jumps more than thr_db above the 60 ms running level in the first upto_s —
    the impact keeps its body but loses any crack (the 'gunshot' cue)"""
    n = min(len(x), int(upto_s * SR))
    fast = np.sqrt(np.maximum(lp(x ** 2, 300, 1), 1e-12)); slow = np.sqrt(np.maximum(lp(x ** 2, 8, 1), 1e-12))
    g = np.minimum(1.0, slow * 10 ** (thr_db / 20) / fast); g = np.clip(lp(g, 150, 1), 0, 1)
    w = np.ones(len(x)); w[:n] = g[:n]
    tail = np.clip((np.arange(len(x)) - n) / (0.05 * SR), 0, 1)
    return x * (w * (1 - tail) + tail)


def attack_stats(x):
    """attack = time the 5 ms RMS envelope takes from -20 dB to its peak; crack = max 1 ms-level jump in 10 ms (dB)"""
    e = np.sqrt(np.convolve(x ** 2, np.ones(240) / 240, "same")); pk = int(e.argmax())
    st = int(np.nonzero(e > e[pk] * 0.1)[0][0])
    e1 = 20 * np.log10(np.sqrt(np.convolve(x ** 2, np.ones(48) / 48, "same")) + 1e-9)
    e1 = np.maximum(e1, e1.max() - 40)  # floor 40 dB under the peak: a rise out of digital silence is not a crack
    head = e1[:int(0.4 * SR)]
    crack = float((head[480:] - head[:-480]).max())
    X = np.abs(np.fft.rfft(x)); f = np.fft.rfftfreq(len(x), 1 / SR)
    return dict(attack_ms=round(1000 * (pk - st) / SR, 1), crack_db_per_10ms=round(crack, 1),
                centroid_hz=int((X * f).sum() / X.sum()))


def sputter_times(dur, r0, r1, skip0, skip1, rng):
    """flame-puff onset times for a flame guttering out: the flutter rate slows r0->r1 Hz, and more and more puffs
    are MISSED (skip prob skip0->skip1) — the irregular 'it's going, it's going…' of a dying flame"""
    t, out = 0.0, []
    while t < dur:
        u = t / dur; rate = r0 + (r1 - r0) * u
        if rng.random() > skip0 + (skip1 - skip0) * u: out.append(t)
        t += (1 / rate) * rng.uniform(0.75, 1.3)
    return out


S2 = {}  # key -> (array, role_lufs, title, how, sources)
def add2(key, x, lufs, title, how, src): S2[key] = (fade(x, 0.002, 0.08), lufs, title, how, src)


# ---- 3C: FULLY SYNTHESISED fire impact — a fireball splashing into flame. A flame 'bloom' (pink noise whose band
#      opens outward over ~120 ms then closes dark), two following flame tongues, a soft low fwump, crackle tail.
r = np.random.default_rng(31)
d = 1.7; n = int(d * SR); u0 = np.arange(n) / n
bloom = sweep_filter(pink(n, r), lambda u: 70 + 60 * u,
                     lambda u: 650 + 2600 * np.exp(-((u * d - 0.13) / 0.16) ** 2) + 400 * np.exp(-u * 3))
bloom = nrm(bloom) * env_soft(n, 0.075, 0.38) * flutter(n, 22, 7, 0.28, r)
tongues = np.zeros(n)
for t0, lo, hi, g in ((0.05, 250, 1600, 0.6), (0.12, 160, 1100, 0.5)):
    m = int((d - t0) * SR)
    tg = nrm(bp(pink(m, r), lo, hi, 2)) * env_soft(m, 0.06, 0.22) * flutter(m, 18, 9, 0.35, r)
    tongues += g * at(tg, t0, n)
fw = whomp(d, 95, 48, 0.045, 0.22, r)
tail = crackle(d, np.linspace(55, 5, 40), r, bright=0.75, pop_rate=1.5) * np.clip((u0 * d - 0.12) / 0.15, 0, 1) * np.exp(-u0 * d / 0.7)
H3C = 1.0 * bloom + 0.55 * tongues + 0.45 * fw + 0.16 * tail
H3C = nrm(room(detransient(lp(H3C, 7000, 2)), 0.5, 0.12))
add2("hit_small_C", H3C, -17, "normal fireball hit C — FULLY SYNTHESISED: a fireball splashing into flame",
     "numpy: pink noise through a band that blooms open (to ~3.3 kHz at 130 ms) then closes dark, 75 ms raised-cosine attack, "
     "22→7 Hz flame flutter; two flame tongues at +50/+120 ms; a soft-attack 95→48 Hz fwump (45 ms rise); crackle tail 55→5/s; "
     "transient guard + light open-air room", [])

# ---- 3D: HYBRID — LookIMadeAThing 'Basic Fire Whoosh 2' (a low, swelling flame whoomp, centroid ~600 Hz) as the body,
#      led by three synth flame tongues spreading outward, + crackle tail.
r = np.random.default_rng(32)
w2 = seg(fs(260555), 0.14, 1.9); w2 = nrm(w2) * env_soft(len(w2), 0.04, 10.0)
d = 1.9; n = int(d * SR); u0 = np.arange(n) / n
lead = np.zeros(n)
for t0, lo, hi, g in ((0.0, 300, 2200, 0.55), (0.04, 200, 1400, 0.5), (0.09, 400, 2600, 0.35)):
    m = int((d - t0) * SR)
    tg = nrm(bp(pink(m, r), lo, hi, 2)) * env_soft(m, 0.05, 0.2) * flutter(m, 24, 10, 0.3, r)
    lead += g * at(tg, t0, n)
tail = crackle(d, np.linspace(45, 4, 40), r, bright=0.8, pop_rate=1.0) * np.clip((u0 * d - 0.2) / 0.2, 0, 1) * np.exp(-u0 * d / 0.8)
H3D = mix((1.0, at(w2, 0.03, n)), (0.6, lead), (0.3, whomp(d, 85, 45, 0.06, 0.25, r)), (0.14, tail))
H3D = nrm(room(detransient(lp(H3D, 7500, 2)), 0.5, 0.12))
add2("hit_small_D", H3D, -17, "normal fireball hit D — recorded flame whoomp + synth flame tongues",
     "LookIMadeAThing 'Basic Fire Whoosh 2' (0.14–1.9 s, 40 ms fade-in) as the low swelling body, led by three synth flame "
     "tongues (band-passed pink, 50 ms attacks, at 0/40/90 ms) spreading outward; soft 85→45 Hz fwump; crackle tail; transient guard; room", [260555])

# ---- 3E: RECORDED — GrimGrum 'Combust' (gas catching into a roaring flame), cut at the catch, soft fade-in,
#      + a quiet low-mid roar under it and a crackle tail.
r = np.random.default_rng(33)
cb = seg(fs(412558), 0.40, 2.45); n = len(cb); u0 = np.arange(n) / n; d = n / SR
cb = nrm(cb) * env_soft(n, 0.05, 20.0)
under = nrm(bp(pink(n, r), 80, 500, 2)) * env_soft(n, 0.08, 0.4) * flutter(n, 14, 6, 0.3, r)
tail = np.resize(crackle(d + 0.01, np.linspace(40, 4, 40), r, bright=0.8, pop_rate=0.8), n) * np.clip((u0 * d - 0.25) / 0.2, 0, 1) * np.exp(-u0 * d / 0.9)
H3E = nrm(room(detransient(lp(1.0 * cb + 0.35 * under + 0.12 * tail, 8000, 2)), 0.5, 0.10))
add2("hit_small_E", H3E, -17, "normal fireball hit E — recorded 'Combust' (a flame catching and roaring out)",
     "GrimGrum 'Combust' (0.40–2.45 s, cut at the catch, 50 ms fade-in) + quiet low-mid pink roar 80–500 Hz with flutter + crackle tail; "
     "transient guard; light room", [412558])


# ---- 10B: FULLY SYNTHESISED — a small flame guttering out: the palm flame's flutter puffs slow down (14 -> 4 Hz), get
#      quieter and darker, more and more of them miss (sputter); then a soft low 'fwump' as the flame collapses; three dying
#      crackles. Band-limited to < 3 kHz — no hiss, no steam.
r = np.random.default_rng(101)
d = 1.9; n = int(d * SR); y = np.zeros(n)
base = 0.35 * bed(d, r, 90, 800, 3.0, 0.6) * np.exp(-np.arange(n) / SR / 0.6)
for t0 in sputter_times(1.05, 14, 4, 0.05, 0.55, r):
    u = t0 / 1.05; m = int((0.07 + 0.08 * u) * SR)
    g = nrm(bp(pink(m, r), 110 + 40 * (1 - u), 1400 - 900 * u, 2)) * env_soft(m, 0.012 + 0.01 * u, 0.03 + 0.03 * u)
    y += (1.0 - 0.7 * u) * r.uniform(0.6, 1.0) * at(g, t0, n)
y += base
y += 0.55 * at(whomp(0.45, 70, 38, 0.03, 0.1, r) + 0.6 * nrm(lp(pink(int(0.45 * SR), r), 350, 2)) * env_soft(int(0.45 * SR), 0.025, 0.09), 1.08, n)
for t0, a in ((1.30, 0.2), (1.52, 0.12), (1.76, 0.07)):  # dying = SMALL
    y += a * at(crackle(0.04, 300, r, bright=0.6, size=0.8), t0, n)
F10B = nrm(lp(y, 3000, 2))
add2("fizzle_B", F10B, -18, "FIZZLE B — FULLY SYNTHESISED: a small flame sputtering out",
     "numpy: flame-flutter puffs (band-passed pink, soft 12–22 ms attacks) slowing 14→4 Hz, fading and darkening (1.4→0.5 kHz), with "
     "more and more missed (sputter, skip 5→55 %); a soft-attack 70→38 Hz + low-pink 'fwump' at 1.08 s as the flame collapses; three "
     "dying crackles; all low-passed 3 kHz (no hiss/steam)", [])

# ---- 10C: RECORDED flame — magnuswaker 'Flame Loop' as the flame, gated by the same slowing sputter, its low-pass closing
#      4 kHz -> 400 Hz as it dies; soft fwump; two dying crackles.
r = np.random.default_rng(102)
d = 1.9; n = int(d * SR)
fl = np.tile(fs(581078), 2)[:n]
fl = sweep_filter(fl, lambda u: 70, lambda u: 400 + 3600 * (1 - min(u * 1.8, 1)) ** 1.5)
gate = np.zeros(n)
for t0 in sputter_times(1.0, 12, 3.5, 0.0, 0.5, r):
    u = t0 / 1.0; m = int((0.09 + 0.1 * u) * SR)
    gate += (1.0 - 0.75 * u) * at(env_soft(m, 0.015, 0.04 + 0.04 * u), t0, n)
gate = np.minimum(gate, 1.0) * 0.85 + 0.15 * np.exp(-np.arange(n) / SR / 0.35)
y = nrm(fl) * gate
y += 0.5 * at(whomp(0.45, 65, 36, 0.03, 0.11, r) + 0.5 * nrm(lp(pink(int(0.45 * SR), r), 300, 2)) * env_soft(int(0.45 * SR), 0.03, 0.1), 1.02, n)
for t0, a in ((1.28, 0.18), (1.6, 0.09)):
    y += a * at(crackle(0.04, 300, r, bright=0.6, size=0.8), t0, n)
F10C = nrm(lp(y, 3500, 2))
add2("fizzle_C", F10C, -18, "FIZZLE C — recorded flame sputtering out",
     "magnuswaker 'Flame Loop' with its low-pass closing 4→0.4 kHz, chopped by a slowing sputter gate (12→3.5 Hz puffs, fading, up "
     "to 50 % missed); soft 65→36 Hz fwump at 1.02 s; two dying crackles; low-passed 3.5 kHz (no hiss/steam)", [581078])

OFFSET = 3.5  # same as round 1: asset files sit at role LUFS + 3.5 (max-momentary)
NEW = ["hit_small_C", "hit_small_D", "hit_small_E", "fizzle_B", "fizzle_C"]
final = {}; meta = []
for k in NEW:
    x, lufs, title, how, src = S2[k]
    y = level(x, lufs + OFFSET); final[k] = y
    p = os.path.join(A.out, f"fire_{k}.ogg"); write_ogg(p, y)
    meta.append(dict(key=k, file=os.path.basename(p), title=title, how=how, sources=src, dur_s=round(len(y) / SR, 2),
                     max_momentary_lufs=round(float(momentary(y).max()), 1), true_peak_dbfs=round(true_peak_db(y), 2),
                     **attack_stats(y)))
for m in meta: print(m["file"], m["dur_s"], m["max_momentary_lufs"], m["true_peak_dbfs"], m["attack_ms"], m["centroid_hz"])

# ---------------------------------------------------------------- the MIX TABLE (Zeke 11-13: "make sure these sounds aren't too
# loud and overbearing when they're for certain things"). target = how loud the sound should be at its reference distance
# (max-momentary LUFS, same scale as the audition; written relative to the mega burst), little things quiet + close, big moments loud + far. volume_db = what the
# AudioStreamPlayer3D gets = target - the file's own measured level. unit_size / max_distance = Godot inverse-distance params
# (for reference: fire_fx.gd's crackle today = -10 dB / 2 m / 14 m; laser pew = -4 dB / 3 m / 40 m).
BEST_HIT, BEST_FIZZLE = "hit_small_C", "fizzle_B"   # picked by measurement (not by ear — I can't listen): see report
r1 = {m["key"]: m for m in json.load(open(os.path.join(A.out, "build_report.json")))["sounds"]}
def lvl(k): return float(momentary(final[k]).max()) if k in final else r1[k]["max_momentary_lufs"]
def load(k): return final[k] if k in final else dec(os.path.join(A.out, f"fire_{k}.ogg"))
mc = load("mega_charge"); CH_AT = 3.3   # the charged-crackle part of fire_mega_charge.ogg (after the swell)
charged_lvl = float(momentary(mc[int(CH_AT * SR):]).max())
# targets are RELATIVE to the mega burst, which plays at volume_db 0 (its file is already at the -1 dBTP ceiling — boosting it
# would only hit a limiter; round 1 caught that it was only ~3 dB over a hit). No volume_db above 0 anywhere.
REF = lvl("hit_mega")
MIX = [  # key, target dB relative to the mega burst, unit_size m, max_distance m, what / why
    ("palm_crackle_B", -21.5, 1.0, 8, "palm fire LOOP — little: an intimate crackle in your hand, gone a few metres away"),
    ("fist_aura", -20.5, 1.0, 8, "burning-fist aura LOOP — little, close"),
    ("fizzle_B", -18.5, 1.5, 12, "fizzle (early release) — small, close; the flame just dies"),
    ("throw_A", -14.5, 2.5, 25, "throw floosh (2A, recorded — Zeke's pick, corrected 11-13) — moderate"),
    (BEST_HIT, -10, 4.0, 40, "normal fireball hit — moderate, carries across a room"),
    ("fist_punch", -9.5, 3.0, 30, "burning punch — moderate (a hit, but a close one)"),
    ("flight_thrust", -13.5, 3.0, 35, "flight thrust — moderate, sits UNDER the player (it plays the whole time you fly)"),
    ("mega_charge", -7.5, 3.0, 30, "mega charge-up BUILD (0–3 s) — rises toward the big moment, still under the burst"),
    ("mega_charged_crackle", -18.5, 1.5, 12, "charged crackle LOOP (after the build) — palm crackle +3 dB, as asked"),
    ("hit_mega", 0, 10.0, 100, "MEGA burst — the loudest thing in the set, heard across the map"),
    ("jet_ramp", -2, 6.0, 70, "flamethrower jet AT MAX output — the other big one (the file's own ramp makes low output quiet)"),
]
table = []
for k, tgt, us, md, why in MIX:
    own = charged_lvl if k == "mega_charged_crackle" else lvl(k)
    tgt = round(REF + tgt, 1)
    table.append(dict(sound=k, rel_to_mega_db=round(tgt - REF, 1), file=("fire_mega_charge.ogg (from %.1f s)" % CH_AT) if k == "mega_charged_crackle" else f"fire_{k}.ogg",
                      target_lufs=tgt, file_lufs=round(own, 1), volume_db=round(tgt - own, 1), unit_size=us, max_distance=md, why=why))
VOL = {t["sound"]: t["volume_db"] for t in table}
for alt in ("hit_small_D", "hit_small_E"): VOL[alt] = round(REF - 10 - lvl(alt), 1)
VOL["fizzle_C"] = round(REF - 18.5 - lvl("fizzle_C"), 1)
def g(k): return 10 ** (VOL[k] / 20)

# ---------------------------------------------------------------- audition 2
lab_dir = os.path.join(os.path.dirname(os.path.abspath(A.audition)), "firesound_labels")
os.makedirs(lab_dir, exist_ok=True)
def label(text):
    lw = os.path.join(lab_dir, text.replace(" ", "_") + ".wav")
    subprocess.run([A.piper, "-m", A.voice, "-f", lw, "--length-scale", "0.85"], input=text.encode(), capture_output=True, check=True)
    v = dec(lw); nz = np.nonzero(np.abs(v) > 0.003)[0]; v = v[nz[0]:nz[-1] + 1]
    return level(fade(v, 0.005, 0.02), -25)  # labels sit under the hits, over the crackles
pieces, layout, t = [], [], 0.0
def put(x, tag):
    global t
    layout.append(dict(what=tag, start_s=round(t, 2), dur_s=round(len(x) / SR, 2))); pieces.append(x); t += len(x) / SR
def gap(s): put(np.zeros(int(s * SR)), "gap")
for k, lab in (("hit_small_C", "three C"), ("hit_small_D", "three D"), ("hit_small_E", "three E"),
               ("fizzle_B", "ten B"), ("fizzle_C", "ten C")):
    if A.labels: put(label(lab), "label " + lab); gap(0.35)
    put(load(k) * g(k), f"{k} @ {VOL[k]} dB (in-game level)"); gap(1.0)
if A.labels: put(label("balance"), "label balance"); gap(0.6)
# (a) palm crackle -> throw -> hit (the fireball leaves the hand ~2.2 s in, lands 0.5 s later)
pc = load("palm_crackle_B"); n = int(3.6 * SR); a = np.zeros(n)
cr = pc[:int(2.45 * SR)] * g("palm_crackle_B"); cr[-int(0.25 * SR):] *= np.linspace(1, 0, int(0.25 * SR)); a += at(cr, 0, n)
a += at(load("throw_A") * g("throw_A"), 2.2, n)
hit = load(BEST_HIT) * g(BEST_HIT); a = np.concatenate([a, np.zeros(max(0, int(2.7 * SR) + len(hit) - n))]); a += at(hit, 2.7, len(a))
put(a, f"seq: palm crackle 1B -> throw 2A @2.2 s -> hit {BEST_HIT} @2.7 s"); gap(1.0)
# (b) mega: charge build (in-game: build at its level, then the charged crackle at its own lower level) -> MEGA burst
gm = np.full(len(mc), g("mega_charge")); x0, x1 = int(3.0 * SR), int(CH_AT * SR)
gm[x0:x1] = np.linspace(g("mega_charge"), g("mega_charged_crackle"), x1 - x0); gm[x1:] = g("mega_charged_crackle")
ch = (mc * gm)[:int(3.9 * SR)]; ch[-int(0.08 * SR):] *= np.linspace(1, 0, int(0.08 * SR))
mb = load("hit_mega") * g("hit_mega"); b = np.zeros(int(3.9 * SR) + len(mb)); b += at(ch, 0, len(b)); b += at(mb, 3.9, len(b))
put(b, "seq: mega charge 4 (build, then charged crackle) -> MEGA burst 5 @3.9 s"); gap(1.0)
put(load("jet_ramp") * g("jet_ramp"), "jet ramp 6, output 0 -> max"); gap(1.0)
put(load("flight_thrust") * g("flight_thrust"), "flight thrust 7"); gap(1.0)
# (c) burning fist: aura loop, punch lands 1.4 s in, aura carries on under it
au = load("fist_aura") * g("fist_aura"); fp = load("fist_punch") * g("fist_punch")
c = np.zeros(max(len(au), int(1.4 * SR) + len(fp))); c += at(au, 0, len(c)); c += at(fp, 1.4, len(c))
put(c, "seq: fist aura 8 -> burning punch 9 @1.4 s"); gap(1.0)
# (d) extra: palm crackle -> released too early -> fizzle
f = load(BEST_FIZZLE) * g(BEST_FIZZLE); d_ = np.zeros(int(1.8 * SR) + len(f))
cr = pc[:int(1.9 * SR)] * g("palm_crackle_B"); cr[-int(0.12 * SR):] *= np.linspace(1, 0, int(0.12 * SR))
d_ += at(cr, 0, len(d_)); d_ += at(f, 1.8, len(d_))
put(d_, f"seq (extra): palm crackle 1B -> fizzle {BEST_FIZZLE} @1.8 s")
au2 = limit(np.concatenate(pieces), -1.5)
write_ogg(A.audition, au2)
y = dec(A.audition)
# loudness of each played thing as heard (max-momentary), for the balance check
heard = {}
for L in layout:
    if L["what"].startswith(("label", "gap")): continue
    s0 = int(L["start_s"] * SR); heard[L["what"]] = round(float(momentary(y[s0:s0 + int(L["dur_s"] * SR)]).max()), 1)
hm = momentary(load("hit_mega") * g("hit_mega")).max(); hh = momentary(load(BEST_HIT) * g(BEST_HIT)).max()
res = dict(audition=A.audition, duration_s=round(len(y) / SR, 2), integrated_lufs=round(integrated(y), 1),
           true_peak_dbfs=round(true_peak_db(y), 2), max_abs=round(float(np.abs(y).max()), 4),
           mega_vs_hit_db=round(float(hm - hh), 1),
           mega_vs_hit_dur_s=[round(len(load("hit_mega")) / SR, 2), round(len(load(BEST_HIT)) / SR, 2)],
           best_hit=BEST_HIT, best_fizzle=BEST_FIZZLE, mix_table=table, alt_volume_db={k: VOL[k] for k in ("hit_small_D", "hit_small_E", "fizzle_C")},
           layout=layout, heard_max_momentary=heard, new_sounds=meta)
res["ok"] = bool(res["max_abs"] < 1.0 and res["true_peak_dbfs"] <= -0.5)
json.dump(res, open(os.path.join(A.out, "build_report2.json"), "w"), indent=1, ensure_ascii=False)
print(json.dumps({k: v for k, v in res.items() if k not in ("new_sounds", "layout")}, indent=1, ensure_ascii=False))
sys.exit(0 if res["ok"] else 1)
