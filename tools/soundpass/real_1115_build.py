#!/usr/bin/env python3
"""d7b-sounds-1115 (list: 7B): the 24 licence-checked Freesound picks (Iris, 11-15; assets_in/sounds_1115 + CREDITS.tsv) cut
into game files in assets/sfx/real_1115/ — trimmed to the event, split where one recording holds two (AR charging handle pull |
release, Mosin bolt open | close, shotgun rack back | forward), mono 44.1 kHz, 3 ms fade-in / 25 ms fade-out, loudness-matched
to the neighbours (assets/sfx/guns: peaks at -2 dBFS (encode overshoot stays under 0); and never hotter than INT_MAX LUFS integrated where a clip is long
enough to measure, so a long bed can't out-shout a gunshot), Ogg Vorbis q5. LOOPS: the last xf seconds cross-faded (equal power)
into the first (as tools/soundpass/fire_loops.py) — Godot plays them with loop = true.
Rebuild:  python3 tools/soundpass/real_1115_build.py /data/projects/vr_iris/assets_in/sounds_1115
Needs ffmpeg + numpy. Deterministic."""
import json, os, subprocess, sys
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "sfx", "real_1115")
SR = 44100
PEAK = -2.0
INT_MAX = -16.0
INT_MAX_BED = -20.0
# out, source, start s, end s (None = to the end), loop crossfade s (0 = one-shot), bed (long/loop: the quieter cap), what
CUTS = [
    ("pistol_slide_lock", "pistol_slide_lock", 0.0, None, 0, False, "pistol: the slide locks back on the last shot"),
    ("pistol_slide_release", "pistol_slide_release", 0.0, None, 0, False, "pistol: slide drop (release)"),
    ("casing_drop", "casing_drop", 0.0, 0.40, 0, False, "brass hits the floor (A)"),
    ("casing_drop_2", "casing_drop_2", 0.0, 0.40, 0, False, "brass hits the floor (B)"),
    ("shotgun_shell_drop", "shotgun_shell_drop", 0.0, 1.0, 0, False, "a shotgun hull hits the floor"),
    ("shotgun_rack_back", "shotgun_rack", 0.0, 0.21, 0, False, "pump: the receiver shuck, BACK half (layered on the fore-end pump)"),
    ("shotgun_rack_fwd", "shotgun_rack", 0.21, 0.49, 0, False, "pump: the receiver shuck, FORWARD half"),
    ("rifle_charging_pull", "rifle_charging_handle", 0.0, 0.44, 0, False, "AR charging handle: the pull"),
    ("rifle_charging_release", "rifle_charging_handle", 0.46, 1.15, 0, False, "AR charging handle: the release (bolt home)"),
    ("rifle_bolt_release", "rifle_bolt_release", 0.0, 0.36, 0, False, "AR bolt catch: locks open on empty / drops the bolt"),
    ("bolt_action_open", "bolt_action_cycle", 1.00, 1.82, 0, False, "bolt sniper: bolt UP + BACK (open)"),
    ("bolt_action_close", "bolt_action_cycle", 1.82, 2.58, 0, False, "bolt sniper: bolt FORWARD + DOWN (close)"),
    ("round_insert", "round_insert", 0.0, None, 0, False, "a round pushed into a magazine"),
    ("mag_pouch", "mag_pouch", 0.0, 0.66, 0, False, "a magazine drawn from / put back in the hip pouch"),
    ("velcro_pouch_open", "velcro_pouch_open", 0.12, 1.02, 0, False, "the pouch flap"),
    ("ammo_box", "ammo_box", 0.05, 2.42, 0, False, "the ammo crate pad: box added (rattle)"),
    ("thaw_sizzle_loop", "thaw_sizzle", 0.05, 0.85, 0.20, True, "fire thaw: the melt sizzle (LOOP)"),
    ("ice_crack", "ice_crack", 0.05, 1.02, 0, False, "fire thaw: ice cracking"),
    ("ice_break_free", "ice_break_free", 0.05, None, 0, False, "a freeze breaks: popping free"),
    ("rock_rumble", "rock_rumble", 0.0, None, 0, True, "earth: a rock lifts out of the ground"),
    ("rock_throw_whoosh", "rock_throw_whoosh", 0.0, None, 0, False, "earth: a thrown rock in flight"),
    ("rock_impact", "rock_impact", 0.0, None, 0, False, "earth: a rock hits"),
    ("stone_wall_rise_loop", "stone_wall_rise", 0.15, 3.90, 0.30, True, "earth: a pillar/wall rising (LOOP while it rises)"),
    ("ground_stomp", "ground_stomp", 0.48, 1.45, 0, False, "earth: sprint footfall / stomp"),
    ("energy_charge", "energy_charge", 0.03, 1.56, 0, False, "sonic gun: the charge whine"),
    ("sonic_boom", "sonic_boom", 0.0, None, 0, True, "sonic gun / station: the blast"),
]

def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", str(SR), "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.float32).copy()

def lufs(path):
    r = subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-i", path, "-af", "ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True).stderr
    i = pk = None
    for ln in r.splitlines():
        s = ln.strip()
        if s.startswith("I:"): i = float(s.split()[1])
        if s.startswith("Peak:"): pk = float(s.split()[1])
    return i, pk

def trim_quiet(x, thr_db=-50.0):
    a = np.abs(x); thr = 10 ** (thr_db / 20) * max(a.max(), 1e-9)
    idx = np.nonzero(a > thr)[0]
    if idx.size == 0: return x
    return x[max(idx[0] - int(0.004 * SR), 0): min(idx[-1] + int(0.03 * SR), x.size)]

def loopify(x, xf):
    n = int(xf * SR); t = np.linspace(0.0, 1.0, n, endpoint=False)
    body = x[:-n].copy()
    body[:n] = x[:n] * np.sin(t * np.pi / 2) + x[-n:] * np.cos(t * np.pi / 2)
    return body

def fades(x):
    fi, fo = int(0.003 * SR), int(0.025 * SR)
    x = x.copy(); x[:fi] *= np.linspace(0, 1, fi); x[-fo:] *= np.linspace(1, 0, fo)
    return x

def write(path, y):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", "1", "-ar", str(SR), "-i", "-", "-c:a", "libvorbis", "-q:a", "5", path],
                   input=np.clip(y, -1, 1).astype(np.float32).tobytes(), check=True)

def main(src):
    os.makedirs(OUT, exist_ok=True)
    rep = []
    for out, s, a, b, xf, bed, what in CUTS:
        x = read(os.path.join(src, s + ".ogg"))
        x = x[int(a * SR): (int(b * SR) if b else x.size)]
        if xf: y = loopify(x, xf)
        else: y = fades(trim_quiet(x))
        y = y * (10 ** ((PEAK - 20 * np.log10(np.abs(y).max() + 1e-9)) / 20))       # peak → -2 dBFS
        p = os.path.join(OUT, out + ".ogg"); write(p, y)
        i, pk = lufs(p); cap = INT_MAX_BED if bed else INT_MAX
        if i is not None and i > -69 and i > cap:                                   # too loud for its length ⇒ turn it down
            y = y * 10 ** ((cap - i) / 20); write(p, y); i, pk = lufs(p)
        rep.append({"file": out + ".ogg", "src": s + ".ogg", "from_s": a, "to_s": b, "loop": bool(xf), "len_s": round(y.size / SR, 3),
                    "lufs_i": i, "peak_dbfs": pk, "what": what})
        print(f"{out:26s} {y.size / SR:5.2f}s  I {i}  peak {pk}  {'LOOP' if xf else ''}")
    json.dump(rep, open(os.path.join(OUT, "build_report.json"), "w"), indent=1)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/assets_in/sounds_1115")
