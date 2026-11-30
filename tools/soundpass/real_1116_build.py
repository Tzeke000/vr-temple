#!/usr/bin/env python3
"""sn7a-sounds-1116 (list: 7A): Iris's 11-16 licence-checked Freesound picks (assets_in/sounds_1116 + CREDITS.tsv) cut into game
files in assets/sfx/real_1116/ — the 7A GUNS (x7a revolver / SMG / laser rifle / rail gun / energy cannon + bullet impacts + a shot
tail), EARTH (e7a's missing slide loop / dry crack / wall thud + a real pillar rise) and WATER/ICE (t7a tentacles, w7a slosh / draw /
ice forming / ice-ball hit) slots. Same cutting rules as tools/soundpass/real_1115_build.py (d7b): mono 44.1 kHz, trimmed, 3 ms
fade-in / 25 ms fade-out (longer where a cut ends mid-sound), Ogg Vorbis q5, loops cross-faded (equal power).
LEVELS: each clip is matched to the file it REPLACES (or its neighbour) by the loudest 100 ms RMS window, so the existing volume_db
tuning in the SOUNDS tables keeps meaning (the in-game level = file level + the table's volume_db stays what it was); peaks never
above -1 dBFS. In game nothing new plays hotter than its gun's shot (unit S2 checks file level + volume_db).
Files judged UNFIT for their slot are not built (see SKIPPED + the sn7a report).
Rebuild:  python3 tools/soundpass/real_1116_build.py /data/projects/vr_iris/assets_in/sounds_1116 [/data/projects/vr_iris/assets_in/sounds_1116b]
(sn7b-sounds2-1116: the "b/" sources = Iris's second 11-16 batch — the cannon, Wall thud, slide loop + the dash debris burst.)
Needs ffmpeg + numpy. Deterministic."""
import json, os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SFX = os.path.join(HERE, "..", "..", "assets", "sfx")
OUT = os.path.join(SFX, "real_1116")
SR = 44100
PEAK_MAX = -1.0
AR = "guns/gun_rifle_ar15_1.ogg"
# out, source, start s, end s (None = end), loop xf s (0 = one-shot), fade-out s, pre-silence s, loudness ref (under assets/sfx), what
CUTS = [
    # guns (x7a placeholders → real)
    ("revolver_shot", "revolver_shot.ogg", 0.0, 1.50, 0, 0.30, 0, "guns/gun_rifle_mosin_1.ogg", "revolver: the .38 shot (was the Mosin x1.25)"),
    ("revolver_cyl_open", "revolver_cylinder.ogg", 0.31, 0.72, 0, 0.08, 0, "guns/gun_mag_out_2.ogg", "revolver: the crane swings OUT (click A)"),
    ("revolver_cyl_close", "revolver_cylinder.ogg", 1.42, 1.98, 0, 0.08, 0, "guns/gun_mag_in_1.ogg", "revolver: the crane clicks IN (clicks B)"),
    ("smg_shot", "smg_burst.ogg", 1.064, 1.60, 0, 0.20, 0, "guns/gun_pistol_ppq_1.ogg", "SMG: one shot (the burst's LAST round = the only one with its own tail)"),
    ("laser_rifle_shot", "laser_rifle_shot.ogg", 0.0, 0.95, 0, 0.35, 0, AR, "laser rifle: the bolt"),
    ("railgun_charge", "railgun_charge.ogg", 0.0, None, 0, 0.03, 0, AR, "rail gun / energy cannon: the charge-up (played so it PEAKS at the shot)"),
    ("railgun_fire", "railgun_fire.ogg", 0.0, 1.70, 0, 0.60, 0, AR, "rail gun: the slug"),
    ("plasma_cannon_fire", "b/plasma_cannon_fire.wav", 0.0, 2.20, 0, 0.90, 0, AR, "energy cannon: a LOW heavy plasma boom (sn7b: BigDino1995, centroid ~80 Hz; pitch 1.0 in the table)"),
    ("gun_shot_tail", "gun_shot_tail.ogg", 0.16, 0.66, 0, 0.15, 0.10, "guns/gun_rifle_ar15_1.ogg", "AR / bolt sniper: the shot's tail (room boom), layered on each shot, quiet"),
    ("bullet_impact_metal", "bullet_impact_metal.ogg", 0.0, None, 0, 0.03, 0, "impact/impactGeneric_light_000.ogg", "a bullet hits metal"),
    ("bullet_impact_concrete", "bullet_impact_concrete.ogg", 0.0, None, 0, 0.05, 0, "impact/impactGeneric_light_000.ogg", "a bullet hits stone / concrete / wood"),
    # earth (e7a's missing list)
    ("earth_slide_loop", "b/earth_slide_loop.aiff", 0.75, 2.90, 0.15, 0, 0, "soundpass/earth_powers/earth_rock_rumble.ogg", "earth: stone grinding while you SURF a disc (LOOP, sn7b: 2.0 s body from the steadiest stretch of a long stone-on-stone drag)"),
    ("earth_crack", "earth_rock_crack.ogg", 0.0, 0.23, 0, 0.06, 0, "soundpass/earth_powers/earth_rock_impact.ogg", "earth: the short dry crack (a rock exploded)"),
    ("earth_wall_thud", "b/earth_wall_thud.wav", 0.0, 0.85, 0, 0.35, 0, "soundpass/earth_powers/earth_rock_impact.ogg", "earth: the Wall/Cube summon thud (sn7b: impact-stone-heavy, its own recording; pitched 0.7 in the table)"),
    ("earth_dash_debris", "b/earth_dash_burst.wav", 0.0, 0.70, 0, 0.15, 0, "soundpass/earth_powers/earth_rock_impact.ogg", "earth: the rock-debris burst behind a DASH (sn7b; layered on dash)"),
    ("earth_pillar_rise", "earth_pillar_rise.ogg", 1.25, 3.05, 0, 0.45, 0, "soundpass/earth_powers/earth_stone_wall_rise.ogg", "earth: a pillar / wall grinding up"),
    # water + ice (t7a / w7a placeholders)
    ("water_slosh", "water_slosh.wav", 0.0, None, 0, 0.10, 0, "soundpass/water_powers/water_make.ogg", "water: a hand through the pool"),
    ("water_draw_stream", "water_draw_stream.wav", 0.0, 1.30, 0, 0.40, 0, "soundpass/water_powers/water_make.ogg", "water: the draw stream arriving"),
    ("water_flow_back", "water_flow_back.wav", 0.10, 1.40, 0, 0.45, 0, "soundpass/water_powers/water_make.ogg", "water: a tentacle flows back into the pool"),
    ("water_tent_cast", "water_jet_spray.wav", 2.30, 3.00, 0, 0.35, 0, "soundpass/water_powers/water_make.ogg", "water: a tentacle gushes out of the palm (hose spray)"),
    ("water_whip_crack", "water_whip_crack.ogg", 0.36, 0.95, 0, 0.25, 0, "soundpass/water_powers/water_shot.ogg", "water: the tentacle tip cracks (a real whip)"),
    ("ice_forming", "ice_forming.wav", 0.0, 1.20, 0, 0.40, 0, "soundpass/ice_powers/ice_freeze.ogg", "ice: crackle while an icicle / ice ball forms in the hand"),
    ("ice_ball_hit", "ice_ball_hit.ogg", 0.55, 1.00, 0, 0.12, 0, "soundpass/ice_powers/ice_hit.ogg", "ice: a thrown ice ball breaks on something"),
]
## where each built file lives: the powers' clips beside the files they replace (their SOUNDS tables load SFX_DIR + name);
## the guns + bullets in real_1116/ (firearm.gd sfx_path "real_1116/name")
def dest(out):
    if out.startswith(("water_",)): return os.path.join(SFX, "soundpass", "water_powers")
    if out.startswith("ice_"): return os.path.join(SFX, "soundpass", "ice_powers")
    if out.startswith("earth_"): return os.path.join(SFX, "soundpass", "earth_powers")
    return OUT

SKIPPED = {   # not built: unfit for the slot (judged from title, tags, envelope, spectrum)
    "gun_empty_mag_floor.ogg": "'Book Drop - 4' — a book/paper thud, not a metal/polymer magazine clatter (and int7a has no mag-hits-floor event)",
    "energy_cell_insert.ogg": "'awfulTHEsample_haribo5-2' — a candy bag; no energy-cell insert event exists on int7a (x7a cells are built-in)",
    "earth_dash_burst.ogg": "'Wooden rubble' (tags wood, wooden) — a WOOD debris spray; earth is stone (sn7b: replaced by b/earth_dash_burst.wav, a ROCK burst → earth_dash_debris.ogg)",
    "bullet_ricochet.ogg": "'22 caliber with ricochet' — the .22 GUNSHOT is the loudest part (0.15 s) and the file is truncated at 0.8 s; at an impact it would read as a second shot",
    "earth_rock_land.wav": "fits (single rock on dirt) but no event: free rocks have no 'landed un-broken' hook on int7a",
}

def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", str(SR), "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.float32).copy()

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

def loopify(x, xf):
    n = int(xf * SR); t = np.linspace(0.0, 1.0, n, endpoint=False)
    body = x[:-n].copy()
    body[:n] = x[:n] * np.sin(t * np.pi / 2) + x[-n:] * np.cos(t * np.pi / 2)
    return body

def fades(x, fo_s):
    fi, fo = int(0.003 * SR), max(int(fo_s * SR), int(0.025 * SR))
    x = x.copy(); x[:fi] *= np.linspace(0, 1, fi); x[-fo:] *= np.linspace(1, 0, fo) ** 1.5
    return x

def write(path, y):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", "1", "-ar", str(SR), "-i", "-", "-c:a", "libvorbis", "-q:a", "5", path],
                   input=np.clip(y, -1, 1).astype(np.float32).tobytes(), check=True)

def main(src, src_b=None):
    src_b = src_b or src.rstrip("/") + "b"     # (sn7b) "b/x" sources = the 11-16 second batch, assets_in/sounds_1116b
    os.makedirs(OUT, exist_ok=True)
    ar_db = win_db(read(os.path.join(SFX, AR)))
    rep = []
    for out, s, a, b, xf, fo, pre, ref, what in CUTS:
        x = read(os.path.join(src_b, s[2:]) if s.startswith("b/") else os.path.join(src, s))
        x = x[int(a * SR): (int(b * SR) if b else x.size)]
        y = loopify(x, xf) if xf else fades(trim_lead(x) if a == 0.0 else x, fo)
        tgt = win_db(read(os.path.join(SFX, ref)))
        y = y * 10 ** ((tgt - win_db(y)) / 20)
        pk = 20 * np.log10(np.abs(y).max() + 1e-12)
        if pk > PEAK_MAX: y = y * 10 ** ((PEAK_MAX - pk) / 20)
        if pre: y = np.concatenate([np.zeros(int(pre * SR), np.float32), y])
        p = os.path.join(dest(out), out + ".ogg"); write(p, y)
        z = read(p)
        # (rg7a-1116, sounds7a L2) GUARD: Vorbis overshoots the pre-encode peak (revolver_cyl_close: -1.00 in, -0.78 decoded) ⇒
        # the DECODED file is what must stay under PEAK_MAX — scale by the overshoot (+0.1 dB) and re-encode until it does
        for _ in range(4):
            zpk = 20 * np.log10(np.abs(z).max() + 1e-12)
            if zpk <= PEAK_MAX: break
            y = y * 10 ** ((PEAK_MAX - zpk - 0.1) / 20); write(p, y); z = read(p)
        assert 20 * np.log10(np.abs(z).max() + 1e-12) <= PEAK_MAX, (out, "decoded peak over PEAK_MAX")
        r = {"file": os.path.relpath(p, SFX), "src": s, "from_s": a, "to_s": b, "loop": bool(xf), "len_s": round(z.size / SR, 3),
             "loud_db": round(win_db(z), 2), "ref": ref, "ref_db": round(tgt, 2), "peak_dbfs": round(float(20 * np.log10(np.abs(z).max() + 1e-12)), 2),
             "kb": round(os.path.getsize(p) / 1024, 1), "what": what}
        rep.append(r)
        print(f"{out:24s} {r['len_s']:5.2f}s loud {r['loud_db']:6.1f} (ref {r['ref_db']:6.1f}) peak {r['peak_dbfs']:5.1f} {r['kb']:6.1f} KB {'LOOP' if xf else ''}")
    json.dump({"ar_shot_db": round(ar_db, 2), "built": rep, "skipped": SKIPPED}, open(os.path.join(OUT, "build_report.json"), "w"), indent=1)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/assets_in/sounds_1116", sys.argv[2] if len(sys.argv) > 2 else None)
