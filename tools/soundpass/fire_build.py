"""firesound-1113: build the FIRE POWER sound set + one labelled audition clip.

Usage: python -I fire_build.py DL_DIR OUT_DIR AUDITION.ogg [--labels]
  DL_DIR  = the CC0 Freesound previews (downloaded into their own dir; only DECODED here, never executed)
  OUT_DIR = assets/sfx/soundpass/fire_powers   (one .ogg per sound, mono 48 kHz Vorbis)

Every sound = recorded CC0 layers and/or numpy synthesis (filtered noise, sub thumps, Poisson crackle grains,
STFT-mask filter sweeps). Each is levelled to a ROLE loudness (max-momentary LUFS, BS.1770 K-weighting) — little sounds
quiet, big moments loud (Zeke 11-13) — then a look-ahead peak limiter holds the 4x-oversampled true peak <= -1 dBFS.
Deterministic: fixed RNG seeds, so a rebuild gives the same files.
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


# ---------------------------------------------------------------- the sounds
S = {}   # key -> (array, role_lufs, title, how, sources)


def add(key, x, lufs, title, how, src):
    S[key] = (fade(x), lufs, title, how, src)


# 1 palm crackle A: the real campfire (craigsmith CC0), dimmed: low-passed 4.5 kHz, high mids softened, + a quiet synth ember bed
r = np.random.default_rng(1)
cf = seg(fs(483315), 0.35, 4.35)
cA = lp(cf, 4500, 2); cA = nrm(cA) + 0.18 * bed(len(cA) / SR, r, 90, 700, 2.0)
add("palm_crackle_A", nrm(cA), -22, "palm fire — soft campfire crackle (LOOP) A: recorded",
    "craigsmith 'Campfire Crackle' 4.0 s cut, low-passed 4.5 kHz (dimmed), + quiet synth ember bed (pink noise 90–700 Hz, slow flicker)", [483315])

# 2 palm crackle B: fully synthesised — sparse warm crackles + rarer wood-knot pops over a breathing bed
r = np.random.default_rng(2)
d = 4.0
cB = 0.55 * crackle(d, 9, r, bright=0.7, pop_rate=0.6) + 0.35 * bed(d, r, 70, 600, 2.5, 0.6)
cB = lp(cB, 5000, 2)
add("palm_crackle_B", nrm(cB), -22, "palm fire — soft campfire crackle (LOOP) B: synthesised",
    "numpy: Poisson crackle grains (9/s, band-passed noise 2–12 ms, heavy-tailed amps, pitch ~1–4 kHz) + wood-knot pops (0.6/s) over a pink-noise bed 70–600 Hz with 2.5 Hz flicker; low-passed 5 kHz", [])

# 3/4 throw floosh A: LookIMadeAThing 'Basic Fire whoosh' (fast attack, low 'whoomp' body) cut to 0.9 s + a rising air streak
r = np.random.default_rng(3)
w = seg(fs(260554), 0.05, 1.0)
streak = sweep_filter(r.standard_normal(len(w)), lambda u: 300 + 1500 * u, lambda u: 1500 + 5000 * u) * env_ar(len(w), 0.08, 0.5, 5)
tA = nrm(w) + 0.25 * nrm(streak)
add("throw_A", nrm(tA), -18, "throw — fire 'floosh' A: recorded + air streak",
    "LookIMadeAThing 'Basic Fire whoosh' (0.05–1.0 s) + synth air streak (noise, band sweeping up 300→1800 / 1.5→6.5 kHz, 80 ms attack)", [260554])

# throw B: synthesised floosh — a band-passed noise 'whoomp' that sweeps up then away, a fire-flutter AM, a crackle tail
r = np.random.default_rng(4)
n = int(0.85 * SR)
body = sweep_filter(pink(n, r), lambda u: 120 + 500 * np.sin(np.pi * min(u * 1.4, 1)), lambda u: 900 + 3500 * np.sin(np.pi * min(u * 1.2, 1)))
flut = 1 + 0.35 * np.sin(2 * np.pi * np.cumsum(np.linspace(28, 12, n)) / SR)
tB = nrm(body * flut * env_ar(n, 0.06, 0.45, 4.5)) + 0.25 * thump(0.85, 110, 50, r, 0.12) + 0.12 * crackle(0.85, 25, r) * env_ar(n, 0.15, 0.5, 3)
add("throw_B", nrm(tB), -18, "throw — fire 'floosh' B: synthesised",
    "numpy: pink noise through a band that opens and sweeps up/away (120→620 / 0.9→4.4 kHz), 28→12 Hz fire-flutter AM, 60 ms attack; + soft 110→50 Hz whump + crackle tail", [])

# 5/6 small hit A: qubodup 'Fire Explosion' (CC0) + a short sub whump + ember crackle tail
r = np.random.default_rng(5)
fx = fs(855898)
hA = mix((1.0, nrm(fx)), (0.35, thump(0.6, 140, 45, r, 0.12)), (0.10, at(crackle(0.9, 30, r) * env_ar(int(0.9 * SR), 0.05, 0.6, 3), 0.25)))
add("hit_small_A", nrm(room(hA, 0.4, 0.10)), -17, "normal fireball hit — SMALL fire explosion A: recorded + sub",
    "qubodup 'Fire Explosion' (1.23 s) + 140→45 Hz sub whump + ember crackle tail from 0.25 s; light open-air room", [855898])

# small hit B: synthesised puff-burst — noise burst that opens bright then closes dark, whump, debris crackles
r = np.random.default_rng(6)
n = int(1.1 * SR)
burst = sweep_filter(pink(n, r) + 0.3 * r.standard_normal(n), lambda u: 60, lambda u: 900 + 6000 * np.exp(-u * 6))
hB = nrm(burst * env_ar(n, 0.008, 0.6, 5)) + 0.5 * thump(1.1, 120, 40, r, 0.14) + 0.15 * crackle(1.1, 45, r) * env_ar(n, 0.06, 0.7, 4)
add("hit_small_B", nrm(room(hB, 0.45, 0.12)), -17, "normal fireball hit — SMALL fire explosion B: synthesised",
    "numpy: pink+white noise burst, 8 ms attack, low-pass closing 6.9→0.9 kHz (the 'fwump' going dark), 120→40 Hz whump, debris crackles; open-air room", [])

# 7 mega charge-up: merging hands — a roar that BUILDS for 3 s (gain + brightness + crackle density all rising),
#   swells into the 'charged' state, then settles into a slightly LOUDER campfire crackle (1.5 s shown)
r = np.random.default_rng(7)
n = int(3.0 * SR); u = np.linspace(0, 1, n)
loop = fs(581078)  # magnuswaker 'Flame Loop'
roar = sweep_filter(np.tile(loop, 2)[:n], lambda v: 80, lambda v: 400 + 7000 * v ** 2)
build = nrm(roar) * (0.05 + 0.95 * u ** 1.6)
build += 0.30 * crackle(3.0, np.linspace(5, 70, 50), r, bright=1.1) * (0.2 + 0.8 * u)
build += 0.15 * nrm(sweep_filter(r.standard_normal(n), lambda v: 1500 + 3000 * v, lambda v: 2500 + 6000 * v)) * u ** 3  # rising air
swell = thump(0.7, 90, 55, r, 0.3)
settle = cf[:int(1.3 * SR)].copy(); settle = lp(settle, 5500, 2)
ch = np.concatenate([build, np.zeros(int(1.3 * SR))])
ch += 0.45 * at(swell, 2.95, len(ch))
SETTLE = nrm(settle) * np.minimum(1, np.arange(len(settle)) / (0.08 * SR))  # levelled on its own: palm level +3 dB
add("mega_charge", nrm(ch), -14, "two hands merge -> MEGA charge-up (3 s build) then settles into the louder charged crackle",
    "magnuswaker 'Flame Loop' through an opening low-pass (0.4→7.4 kHz), gain rising as u^1.6; crackle density 5→70/s; rising air band; a soft 90→55 Hz swell at full charge; then the craigsmith campfire (5.5 kHz LP) ~4 dB louder than palm level", [581078, 483315])

# 8 MEGA burst: bigger fire explosion — the qubodup explosion slowed to 0.8x (deeper/longer), layered with the
#   magnuswaker 'Flame Burst' head, a deeper sub, a fire 'whoomp' tail and falling embers. Fire, not ordnance.
r = np.random.default_rng(8)
big = speed(fs(855898), 0.8)
fb = seg(fs(592572), 0, 1.6)
n = int(2.6 * SR)
tail = sweep_filter(pink(n, r), lambda u: 50, lambda u: 2500 * np.exp(-u * 2.5) + 300) * env_ar(n, 0.05, 1.8, 4)
mB = mix((1.0, nrm(big)), (0.45, nrm(fb)), (0.55, thump(1.4, 110, 32, r, 0.35)), (0.35, nrm(tail)),
         (0.12, at(crackle(2.0, np.linspace(60, 8, 30), r) , 0.4)))
add("hit_mega", nrm(room(mB, 0.7, 0.15)), -11, "MEGA fireball burst — bigger fire explosion",
    "qubodup 'Fire Explosion' slowed 0.8x + magnuswaker 'Flame Burst' head (0–1.6 s) + 110→32 Hz sub whump + darkening pink-noise fire tail + falling ember crackles (60→8/s); open-air room 0.7 s", [855898, 592572])

# 9 flame jet ramp: output 0 -> max over 6 s, held 1 s at max. Louder AND brighter with output; at the top a
#   hissing high 'blue' layer comes in (the blue-flame tell).
r = np.random.default_rng(9)
n = int(6.8 * SR); t = np.arange(n) / SR; o = np.clip(t / 6.0, 0, 1)
base = np.tile(loop, 3)[:n]
jet = sweep_filter(base, lambda v: 60, lambda v: 700 + 11000 * min(v * 7 / 6, 1) ** 1.5)
rumble = lp(pink(n, r), 300, 2)
hiss = nrm(hp(r.standard_normal(n), 5000, 2)) * np.clip((o - 0.6) / 0.4, 0, 1) ** 2
J = (nrm(jet) + 0.5 * nrm(rumble)) * 10 ** ((-26 + 26 * o ** 0.8) / 20) + 0.22 * hiss
add("jet_ramp", nrm(J), -13, "FLAMETHROWER jet roar — output ramp 0 -> MAX over 6 s (+0.8 s held at max)",
    "magnuswaker 'Flame Loop' through a low-pass opening 0.7→11.7 kHz with output, gain −26→0 dB, pink rumble <300 Hz, and a >5 kHz hiss 'blue' layer fading in over the last 40 % — loud+bright = maxed", [581078])

# 10 flight thrust: NickTimesAudio 'Seamless Rocket Booster Roar & Crackle' (CC0), darkened, with a throttle swell
r = np.random.default_rng(10)
th = seg(fs(494827), 0.5, 3.5); n = len(th); u = np.linspace(0, 1, n)
thr = 0.35 + 0.65 * np.clip(np.sin(np.pi * u) * 1.3, 0, 1)
T = sweep_filter(th, lambda v: 40, lambda v: 1800 + 4000 * np.clip(np.sin(np.pi * v) * 1.3, 0, 1)) * thr
T = nrm(T) + 0.25 * nrm(lp(pink(n, r), 150, 2)) * thr
add("flight_thrust", nrm(T), -16, "FLIGHT thrust — palm jets holding you up (throttle swells up then back down)",
    "NickTimesAudio 'Seamless Rocket Booster Roar & Crackle' (0.5–3.5 s), low-passed 1.8→5.8 kHz with throttle, + sub pink <150 Hz; throttle curve 35 %→100 %→35 %", [494827])

# 11 burning-fist aura: tighter, faster, smaller crackle with a faint sizzle — a hand ON fire, not a campfire
r = np.random.default_rng(11)
d = 2.5; n = int(d * SR)
au = 0.6 * crackle(d, 40, r, bright=1.3, size=0.6) + 0.18 * bed(d, r, 200, 1800, 6, 0.7) \
     + 0.06 * nrm(bp(r.standard_normal(n), 6000, 11000, 2)) * (0.6 + 0.4 * nrm(lp(r.standard_normal(n), 8, 2)))
add("fist_aura", nrm(lp(au, 9000, 2)), -21, "burning FIST aura (LOOP) — tight fast crackle + faint sizzle",
    "numpy: smaller/brighter crackle grains (40/s, 60 % length) + breathing bed 200–1800 Hz with 6 Hz flicker + a faint 6–11 kHz sizzle", [])

# 12 burning punch: whoosh-in (150 ms) then a flared fire hit — Za-Games 'Fire Burst Flash' + thump
r = np.random.default_rng(12)
n = int(0.18 * SR)
swish = sweep_filter(pink(n, r), lambda u: 300 + 900 * u, lambda u: 1500 + 5000 * u) * (np.linspace(0, 1, n) ** 2)
flash = fs(539972)
P = np.concatenate([0.45 * nrm(swish), np.zeros(1)])
P = mix((1.0, P), (1.0, at(nrm(flash), 0.17)), (0.6, at(thump(0.4, 160, 60, r, 0.07), 0.17)))
add("fist_punch", nrm(P), -13, "burning PUNCH — whoosh-in then a flared fire hit",
    "numpy swish (pink noise, band rising 0.3→1.2 / 1.5→6.5 kHz, 180 ms swell) → Za-Games 'Fire Burst Flash' + 160→60 Hz thump", [539972])

# 13 fizzle: released too early — a little puff, the flame gutters out (descending hiss), two last embers
r = np.random.default_rng(13)
n = int(1.2 * SR); t = np.arange(n) / SR
puff = nrm(lp(pink(n, r), 900, 2)) * env_ar(n, 0.01, 0.15, 5)
gut = nrm(sweep_filter(r.standard_normal(n), lambda u: 300 + 2500 * (1 - u), lambda u: 1500 + 7000 * (1 - u) ** 2)) * env_ar(n, 0.03, 0.9, 4)
gut *= 1 + 0.5 * np.sin(2 * np.pi * np.cumsum(np.linspace(18, 5, n)) / SR)
emb = np.zeros(n)
for tt in (0.55, 0.85):
    g = crackle(0.05, 400, r, bright=0.8); emb[int(tt * SR):int(tt * SR) + len(g)] += g * 0.5
F = 0.7 * puff + 0.6 * gut + emb
add("fizzle", nrm(F), -18, "FIZZLE — released too early, the flame gutters out",
    "numpy: soft low puff (pink <900 Hz, 150 ms) + noise band sliding DOWN (2.8→0.3 / 8.5→1.5 kHz) with slowing 18→5 Hz gutter flutter + two last ember ticks", [])

# ---------------------------------------------------------------- level + write each
ORDER = ["palm_crackle_A", "palm_crackle_B", "throw_A", "throw_B", "hit_small_A", "hit_small_B",
         "mega_charge", "hit_mega", "jet_ramp", "flight_thrust", "fist_aura", "fist_punch", "fizzle"]
LABEL = {"palm_crackle_A": "one A", "palm_crackle_B": "one B", "throw_A": "two A", "throw_B": "two B",
         "hit_small_A": "three A", "hit_small_B": "three B", "mega_charge": "four", "hit_mega": "five",
         "jet_ramp": "six", "flight_thrust": "seven", "fist_aura": "eight", "fist_punch": "nine", "fizzle": "ten"}
meta = []
final = {}
OFFSET = 3.5   # all roles +3.5 dB so the audition lands ~-16 LUFS integrated (pass 1 measured -19.5); relative levels unchanged
for k in ORDER:
    x, lufs, title, how, src = S[k]
    y = level(x, lufs + OFFSET)
    if k == "mega_charge":  # the charged state = the campfire crackle, slightly LOUDER than the palm crackle (+3 dB)
        y = limit(y + at(level(SETTLE, S["palm_crackle_A"][1] + OFFSET + 3), 3.0, len(y)))
    final[k] = y
    p = os.path.join(A.out, f"fire_{k}.ogg"); write_ogg(p, y)
    meta.append(dict(key=k, file=os.path.basename(p), title=title, how=how, sources=src, dur_s=round(len(y) / SR, 2),
                     max_momentary_lufs=round(float(momentary(y).max()), 1), true_peak_dbfs=round(true_peak_db(y), 2)))

# ---------------------------------------------------------------- audition: [spoken label] 0.35 s [sound] 1 s ...
pieces = []; layout = []; t = 0.0
lab_dir = os.path.join(os.path.dirname(os.path.abspath(A.audition)), "firesound_labels")
os.makedirs(lab_dir, exist_ok=True)
for k in ORDER:
    if A.labels:
        lw = os.path.join(lab_dir, k + ".wav")
        subprocess.run([A.piper, "-m", A.voice, "-f", lw, "--length-scale", "0.85"], input=LABEL[k].encode(),
                       capture_output=True, check=True)
        v = dec(lw)
        nz = np.nonzero(np.abs(v) > 0.003)[0]; v = v[nz[0]:nz[-1] + 1]
        v = level(fade(v, 0.005, 0.02), -20)
        pieces.append(v); t += len(v) / SR
        pieces.append(np.zeros(int(0.35 * SR))); t += 0.35
    y = final[k]; layout.append(dict(key=k, start_s=round(t, 2), dur_s=round(len(y) / SR, 2)))
    pieces.append(y); t += len(y) / SR
    pieces.append(np.zeros(int(1.0 * SR))); t += 1.0
au = np.concatenate(pieces[:-1])
au = limit(au, -1.5)  # audition ceiling a bit lower: Vorbis encoding overshoots peaks by ~0.5 dB
write_ogg(A.audition, au)
y = dec(A.audition)
res = dict(audition=A.audition, duration_s=round(len(y) / SR, 2), integrated_lufs=round(integrated(y), 1),
           true_peak_dbfs=round(true_peak_db(y), 2), max_abs=round(float(np.abs(y).max()), 4), layout=layout, sounds=meta)
res["ok"] = bool(res["max_abs"] < 1.0 and res["true_peak_dbfs"] <= -0.5)
# the charged-state crackle (end of mega_charge) vs the palm crackle: Zeke wants it "slightly LOUDER"
cm = momentary(final["mega_charge"][int(3.5 * SR):]).mean(); pm = momentary(final["palm_crackle_A"]).mean()
res["charged_vs_palm_crackle_db"] = round(float(cm - pm), 1)
json.dump(res, open(os.path.join(A.out, "build_report.json"), "w"), indent=1)
print(json.dumps({k: v for k, v in res.items() if k != "sounds"}, indent=1))
for m in meta: print(m["file"], m["dur_s"], m["max_momentary_lufs"], m["true_peak_dbfs"])
sys.exit(0 if res["ok"] else 1)
