#!/usr/bin/env python3
"""sn7c-gunsnd-1116 (list: 7A): real sounds for gn7a's NEW guns (Desert Eagle, AK-47, MP5, pulse pistol, Henry lever rifle,
double barrel, 40 mm grenade launcher + its explosion) from Iris's 11-16 licence-checked Freesound picks
(/data/projects/vr_iris/assets_in/sounds_1116c + CREDITS.tsv), cut into assets/sfx/real_1116/ beside sn7a's files.
Same rules as tools/soundpass/real_1116_build.py (sn7a): mono 44.1 kHz, trimmed, 3 ms fade-in / >=25 ms fade-out, Ogg Vorbis q5,
LEVEL-MATCHED by the loudest 100 ms RMS window to the file each one REPLACES (so the LAYOUT shot_db / spec volume_db keep their
meaning), peaks <= -1 dBFS. The grenade EXPLOSION is the one exception: normalised to a -1 dBFS PEAK (the loudest file in the game;
firearms.gd boom_fx plays it at EXPLOSION_DB). The lever clacks are NOT downloads: real_1115's pump receiver shuck halves
(dasBUTCHER84, CC0) pitched up for a lighter lever action.
Rebuild:  python3 tools/soundpass/real_1116c_build.py /data/projects/vr_iris/assets_in/sounds_1116c
Needs ffmpeg + numpy. Deterministic. Writes assets/sfx/real_1116/build_report_c.json."""
import json, os, re, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SFX = os.path.join(HERE, "..", "..", "assets", "sfx")
OUT = os.path.join(SFX, "real_1116")
SR = 44100
PEAK_MAX = -1.0
AR = "guns/gun_rifle_ar15_1.ogg"
GAME = "@sfx/"   # a source under assets/sfx (a re-cut of a file already in the game), not the downloads folder
# out, source, start s, end s (None = end), fade-out s, ffmpeg filter (pitch/eq) or "", loudness ref (under assets/sfx; "PEAK" = -1 dBFS peak), what
CUTS = [
    ("deagle_shot", "deagle_shot.mp3", 0.0, 1.70, 0.50, "", "guns/gun_pistol_ppq_1.ogg", "Desert Eagle: the .44 shot with its tail (was the PPQ x0.78)"),
    ("ak47_shot", "ak47_shot.wav", 0.0, None, 0.20, "", AR, "AK-47: the 7.62x39 shot (was the AR-15 x0.88)"),
    ("mp5_shot", "mp5_shot.ogg", 0.0, None, 0.08, "", "guns/gun_pistol_ppq_1.ogg", "MP5: one 9 mm shot (was the PPQ x1.04)"),
    ("pulse_pistol_zap", "pulse_pistol_zap.ogg", 0.0, 0.175, 0.05, "highpass=f=150,highpass=f=150", "guns/gun_pistol_ppq_1.ogg", "pulse pistol: ONE zap (the first of eight, its sub-150 Hz drone filtered off; was the synth pew x1.35)"),
    ("lever_rifle_shot", "lever_rifle_shot.wav", 0.073, None, 0.30, "", "guns/gun_rifle_mosin_1.ogg", "lever rifle: the shot from its crack (the file has 75 ms of low pre-rumble; was the Mosin x1.12)"),
    ("grenade_launcher_thump", "grenade_launcher_thump.wav", 0.0, 0.40, 0.20, "lowpass=f=1200,lowpass=f=1200,asetrate=%d,aresample=%d" % (SR * 0.85, SR), "guns/gun_shotgun_nova_1.ogg", "grenade launcher: the 40 mm 'thoomp' (the recording's onset, low-passed, x0.85, shaped to a 90 ms decay; was the Nova x0.6)"),
    ("double_barrel_load", "double_barrel_break.ogg", 0.05, 0.50, 0.10, "", "guns/gun_shell_insert_1.ogg", "double barrel: a shell slides into a barrel and seats (sfx.load)"),
    ("double_barrel_close", "double_barrel_break.ogg", 0.224, 0.50, 0.10, "asetrate=%d,aresample=%d" % (SR * 0.8, SR), "guns/gun_mag_in_1.ogg", "double barrel: the action shuts (sfx.chamber; the seat click pitched 0.8 for a heavier clack)"),
    ("lever_clack_down", GAME + "real_1115/shotgun_rack_back.ogg", 0.0, None, 0.05, "asetrate=%d,aresample=%d" % (SR * 1.2, SR), "guns/gun_shotgun_pump_1.ogg", "lever rifle: the lever thrown DOWN (sfx.rack; the pump shuck's back half x1.2, was pump_1)"),
    ("lever_clack_up", GAME + "real_1115/shotgun_rack_fwd.ogg", 0.0, None, 0.05, "asetrate=%d,aresample=%d" % (SR * 1.2, SR), "guns/gun_shotgun_pump_2.ogg", "lever rifle: the lever closed UP (sfx.chamber; the shuck's forward half x1.2, was pump_2)"),
]
# the grenade EXPLOSION: the explosion recording + the long roar of 'Grenade_Fire_Eplosion_06' under it (from ROAR_FROM s, ROAR_DB, starting
# ROAR_AT s in) so the burst rings out ~1.8 s instead of stopping at 1.0 s; normalised to a -1 dBFS peak, then
# BOOM_PUSH_DB more through the lookahead limiter.
EXPLOSION = ("grenade_explosion", "grenade_explosion.mp3", "grenade_launcher_thump.wav", "40 mm grenade: the explosion (firearms.gd boom_fx; was sonic_sfx.boom())")
ROAR_FROM, ROAR_AT, ROAR_DB = 0.30, 0.25, -5.0
BOOM_PUSH_DB = 4.0
SKIPPED = {}
## the new SHOTS also obey "nothing in game louder than the AR shot except the explosion": file + the gun's LAYOUT shot_db <= the AR
## file (AR shot_db 0) — so a gun gn7a gave +1.5 / +2 dB gets a file that much quieter. shot_db is read from scripts/firearm.gd.
SHOT_GUN = {"deagle_shot": "desert_eagle", "ak47_shot": "ak47", "mp5_shot": "mp5", "pulse_pistol_zap": "pulse_pistol",
            "lever_rifle_shot": "henry_lever", "grenade_launcher_thump": "grenade_launcher"}
def shot_dbs():
    src = open(os.path.join(HERE, "..", "..", "scripts", "firearm.gd")).read(); out = {}; g = None
    for line in src.splitlines():
        m = re.match(r'\t"([a-z_0-9]+)": \{"glb"', line)
        if m: g = m.group(1)
        m = re.search(r'"shot_db": ?(-?[0-9.]+)', line)
        if m and g and g not in out: out[g] = float(m.group(1))
    return out
DECAY = {"grenade_launcher_thump": 0.09}   # out -> tau s: an exponential decay after 5 ms (the source is a flat roar; this makes it a THUMP)

def read(path, af=""):
    cmd = ["ffmpeg", "-v", "error", "-i", path] + (["-af", af] if af else []) + ["-f", "f32le", "-ac", "1", "-ar", str(SR), "-"]
    return np.frombuffer(subprocess.run(cmd, check=True, capture_output=True).stdout, np.float32).copy()

def win_db(x, w=0.1) -> float:
    n = int(w * SR); h = n // 2
    if x.size <= n: return float(20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12))
    c = np.cumsum(np.concatenate([[0.0], x.astype(np.float64) ** 2]))
    e = (c[n::h][: (x.size - n) // h + 1] - c[: -n: h][: (x.size - n) // h + 1]) / n
    return float(10 * np.log10(e.max() + 1e-12))

def trim_lead(x, thr_db=-50.0):
    a = np.abs(x); thr = 10 ** (thr_db / 20) * max(a.max(), 1e-9)
    idx = np.nonzero(a > thr)[0]
    if idx.size == 0: return x
    return x[max(idx[0] - int(0.004 * SR), 0): min(idx[-1] + int(0.03 * SR), x.size)]

def fades(x, fo_s):
    fi, fo = int(0.003 * SR), max(int(fo_s * SR), int(0.025 * SR))
    x = x.copy(); x[:fi] *= np.linspace(0, 1, fi); x[-fo:] *= np.linspace(1, 0, fo) ** 1.5
    return x

def peak_db(x) -> float: return float(20 * np.log10(np.abs(x).max() + 1e-12))

def write(path, y):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", "1", "-ar", str(SR), "-i", "-", "-c:a", "libvorbis", "-q:a", "5", "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
                   input=np.clip(y, -1, 1).astype(np.float32).tobytes(), check=True)

LIMIT_MAX_GR = 8.0   # a CLICK's peak can sit 10+ dB over its RMS: up to this much lookahead limiting reaches the ref level, past it the clip stays quieter
def limit(y, gain_db, la_s=0.002, rel_s=0.040):
    """raise y by gain_db through a lookahead peak limiter (2 ms window, 40 ms release) whose ceiling is PEAK_MAX - 0.3 dBFS"""
    lim = 10 ** ((PEAK_MAX - 0.3) / 20)
    x = y.astype(np.float64) * 10 ** (gain_db / 20)
    n = int(la_s * SR); a = np.abs(x)
    pad = np.concatenate([np.zeros(n), a, np.zeros(n)])
    win = np.lib.stride_tricks.sliding_window_view(pad, 2 * n + 1).max(axis=1)   # the peak within +-n samples
    g = np.minimum(1.0, lim / np.maximum(win, 1e-12))
    k = np.exp(-1.0 / (rel_s * SR)); out = np.empty_like(g); cur = 1.0
    for i in range(g.size):                                   # instant attack (the lookahead already saw it), slow release
        cur = g[i] if g[i] < cur else g[i] + (cur - g[i]) * k
        out[i] = cur
    return (x * out).astype(np.float32)

def src_path(src, s): return os.path.join(SFX, s[len(GAME):]) if s.startswith(GAME) else os.path.join(src, s)

def finish(out, y, src_name, a, b, ref, tgt, what, rep):
    p = os.path.join(OUT, out + ".ogg"); write(p, y)
    z = read(p)
    if peak_db(z) > PEAK_MAX + 0.05:   # Vorbis can overshoot the PCM peak a little: pull it back under and re-encode
        y = y * 10 ** ((PEAK_MAX - 0.3 - peak_db(z)) / 20); write(p, y); z = read(p)
    r = {"file": os.path.relpath(p, SFX), "src": src_name, "from_s": a, "to_s": b, "len_s": round(z.size / SR, 3), "loud_db": round(win_db(z), 2),
         "ref": ref, "ref_db": round(tgt, 2) if tgt is not None else None, "peak_dbfs": round(peak_db(z), 2), "kb": round(os.path.getsize(p) / 1024, 1), "what": what}
    rep.append(r)
    print(f"{out:24s} {r['len_s']:5.2f}s loud {r['loud_db']:6.1f} (ref {r['ref_db']}) peak {r['peak_dbfs']:5.1f} {r['kb']:6.1f} KB")

def main(src):
    os.makedirs(OUT, exist_ok=True)
    ar_db = win_db(read(os.path.join(SFX, AR)))
    sdb = shot_dbs()
    rep = []
    for out, s, a, b, fo, af, ref, what in CUTS:
        x = read(src_path(src, s), af)
        x = x[int(a * SR): (int(b * SR) if b else x.size)]
        if out in DECAY:
            t = np.arange(x.size) / SR; x = x * np.where(t < 0.005, 1.0, np.exp(-(t - 0.005) / DECAY[out]))
        y = fades(trim_lead(x) if a == 0.0 else x, fo)
        tgt = win_db(read(os.path.join(SFX, ref)))
        if out in SHOT_GUN: tgt = min(tgt, ar_db - sdb[SHOT_GUN[out]])   # in game (file + shot_db) never over the AR shot
        y = y * 10 ** ((tgt - win_db(y)) / 20)
        over = peak_db(y) - PEAK_MAX
        if over > 0:
            y = y * 10 ** (-over / 20)                       # under the ceiling first, then limit back up (at most LIMIT_MAX_GR)
            y = limit(y, min(over, LIMIT_MAX_GR))
        finish(out, y, s, a, b, ref, tgt, what, rep)
    out, s1, s2, what = EXPLOSION
    boom = trim_lead(read(os.path.join(src, s1)))
    roar = read(os.path.join(src, s2))[int(ROAR_FROM * SR):]
    roar = roar * np.minimum(1.0, np.arange(roar.size) / (0.06 * SR)) * 10 ** (ROAR_DB / 20)   # 60 ms fade-in under the burst
    at = int(ROAR_AT * SR); y = np.zeros(max(boom.size, at + roar.size), np.float32)
    y[: boom.size] += boom; y[at: at + roar.size] += roar
    y = fades(y, 0.60)
    y = y * 10 ** ((PEAK_MAX - peak_db(y)) / 20)
    y = limit(y, BOOM_PUSH_DB)                                 # the loudest file in the game: pushed into the limiter
    finish(out, y, s1 + " + " + s2 + " %.2f s- at %.2f s %+.0f dB" % (ROAR_FROM, ROAR_AT, ROAR_DB), 0.0, None, "PEAK", None, what, rep)
    json.dump({"ar_shot_db": round(ar_db, 2), "built": rep, "skipped": SKIPPED}, open(os.path.join(OUT, "build_report_c.json"), "w"), indent=1)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/assets_in/sounds_1116c")
