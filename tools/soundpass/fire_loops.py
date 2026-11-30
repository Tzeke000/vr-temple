#!/usr/bin/env python3
"""firesfx-1113: SEAMLESS LOOP files cut from Zeke's picked fire sounds (firesound-1113 32cbb51) for the in-game wiring.
Each loop = a window [a, b) of its source whose LAST xf seconds are cross-faded (equal power) into its FIRST xf seconds,
so the wrap point is continuous — Godot plays it with AudioStreamOggVorbis.loop = true, loop_offset 0.
Same sources/licences as the files they come from (fire_powers/ASSETS.md). Rebuild: python3 tools/soundpass/fire_loops.py
Needs ffmpeg + numpy. Deterministic (no randomness)."""
import json, os, subprocess, sys
import numpy as np

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "sfx", "soundpass", "fire_powers")
SR = 48000
LOOPS = [  # out, source, start s, end s, crossfade s, what
    ("fire_palm_crackle_B_loop", "fire_palm_crackle_B", 0.0, 4.0, 0.30, "palm crackle 1B (whole file)"),
    ("fire_fist_aura_loop", "fire_fist_aura", 0.0, 2.52, 0.25, "burning-fist aura 8 (whole file)"),
    ("fire_flight_thrust_loop", "fire_flight_thrust", 0.55, 2.75, 0.35, "flight thrust 7: its steady middle"),
    ("fire_jet_low_loop", "fire_jet_ramp", 4.6, 6.75, 0.35, "jet 6 at LOW output: the same window LOW-PASSED 900 Hz, no hiss (the ramp's own 'closed' end)"),
    ("fire_jet_high_loop", "fire_jet_ramp", 4.6, 6.75, 0.35, "jet 6 at MAX output (loud, bright, the hiss)"),
]

def read(name):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", os.path.join(D, name + ".ogg"), "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2).copy()

def make(a, b, xf, src):
    x = src[int(a * SR):int(b * SR)]
    n = int(xf * SR)
    t = np.linspace(0.0, 1.0, n, endpoint=False)[:, None]
    fi, fo = np.sin(t * np.pi / 2), np.cos(t * np.pi / 2)
    body = x[:-n].copy()
    body[:n] = x[:n] * fi + x[-n:] * fo           # the tail flows into the head: body[-1] → x[-n-1], next = body[0] ≈ x[-n]
    return body

def write(name, y):
    p = os.path.join(D, name + ".ogg")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", "2", "-ar", str(SR), "-i", "-", "-c:a", "libvorbis", "-q:a", "6", p],
                   input=np.clip(y, -1, 1).astype(np.float32).tobytes(), check=True)

def lowpass(x, fc):
    """2 x one-pole low-pass (12 dB/oct), forward + backward (zero phase), level matched back to the source RMS"""
    a = np.exp(-2 * np.pi * fc / SR); y = x.copy()
    for _ in range(2):
        for rev in (False, True):
            z = y[::-1] if rev else y
            o = np.empty_like(z); s = np.zeros(2, np.float32)
            for i in range(len(z)): s = (1 - a) * z[i] + a * s; o[i] = s
            y = o[::-1] if rev else o
    return y * (np.sqrt(np.mean(x ** 2)) / (np.sqrt(np.mean(y ** 2)) + 1e-12))

def rms_db(y): return float(20 * np.log10(np.sqrt(np.mean(y ** 2)) + 1e-12))

rep = []
for out, srcn, a, b, xf, what in LOOPS:
    src = read(srcn)
    if out == "fire_jet_low_loop":                         # (the ramp's quiet start is a RAMP — it can't loop: 4 dB seam)
        src = lowpass(src, 900.0)
    y = make(a, b, xf, src)
    write(out, y)
    w = int(0.05 * SR)                                     # seam check: level just before vs just after the wrap
    seam = abs(rms_db(y[-w:]) - rms_db(y[:w]))
    jump = float(np.max(np.abs(y[0] - y[-1])))
    rep.append({"file": out + ".ogg", "from": srcn + ".ogg", "window_s": [a, b], "xfade_s": xf, "len_s": round(len(y) / SR, 3),
                "rms_db": round(rms_db(y), 2), "seam_level_step_db": round(seam, 2), "seam_sample_jump": round(jump, 4), "what": what})
    print(rep[-1])
json.dump(rep, open(os.path.join(D, "loops_report.json"), "w"), indent=1)
