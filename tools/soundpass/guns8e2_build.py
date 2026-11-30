#!/usr/bin/env python3
"""guns8e2-1121 (list: DK-8E, Zeke 11-21 "three shot sounds per gun"): the 12 guns that had ONE shot file get two more takes
(assets/sfx/guns8e2/<gun>_shot_<n>.ogg) for the round-robin (firearm.gd LAYOUT sfx.shots). Free, licence-checked Freesound picks
(CC0 / CC-BY 4.0, credits in assets/sfx/guns8e2/ASSETS.md) from /data/projects/vr_iris/assets_in/sounds_guns8e2/ (+ CREDITS.tsv).
The Henry got ONE new take (no second source matched its shot — not padded with a bad one); the MP5's was dropped 11-26 (fix9cguns).
Same rules as real_1116_build.py: mono 44.1 kHz, the cut, 3 ms fade-in + a fade-out, Ogg Vorbis q5, LEVEL-MATCHED to the gun's
EXISTING shot (loudest 100 ms window) so the gun's shot_db keeps meaning; decoded peaks ≤ -1 dBFS.
Rebuild:  python3 tools/soundpass/guns8e2_build.py [/data/projects/vr_iris/assets_in/sounds_guns8e2]   (ffmpeg + numpy; deterministic)"""
import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from real_1116_build import read, win_db, fades, write, SR, PEAK_MAX, SFX   # noqa: E402
OUT = os.path.join(SFX, "guns8e2")
# out, source, start s, end s, fade-out s, the gun's existing shot (level ref, under assets/sfx)
CUTS = [
    ("smg_shot_2", "smg_src.mp3", 0.795, 1.115, 0.12, "real_1116/smg_shot.ogg"),
    ("smg_shot_3", "smg_src.mp3", 1.710, 2.025, 0.12, "real_1116/smg_shot.ogg"),
    ("revolver_shot_2", "revolver_src.mp3", 1.555, 2.300, 0.30, "real_1116/revolver_shot.ogg"),
    ("revolver_shot_3", "revolver_src.mp3", 3.045, 3.800, 0.30, "real_1116/revolver_shot.ogg"),
    ("laser_pistol_shot_2", "laser_pistol_shot_2.mp3", 0.025, 1.100, 0.35, "real_1116/laser_rifle_shot.ogg"),
    ("laser_pistol_shot_3", "laser_pistol_shot_3.mp3", 0.020, 1.105, 0.35, "real_1116/laser_rifle_shot.ogg"),
    ("laser_rifle_shot_2", "laser_rifle_shot_2.mp3", 0.005, 0.645, 0.25, "real_1116/laser_rifle_shot.ogg"),
    ("laser_rifle_shot_3", "laser_rifle_shot_3.mp3", 0.005, 0.940, 0.30, "real_1116/laser_rifle_shot.ogg"),
    ("railgun_shot_2", "railgun_shot_2.mp3", 0.055, 1.540, 0.50, "real_1116/railgun_fire.ogg"),
    ("railgun_shot_3", "railgun_shot_3.mp3", 0.695, 2.185, 0.50, "real_1116/railgun_fire.ogg"),
    ("heavy_cannon_shot_2", "energy_cannon_shot_2.mp3", 0.000, 2.200, 0.40, "real_1116/plasma_cannon_fire.ogg"),
    ("heavy_cannon_shot_3", "energy_cannon_shot_3.mp3", 0.000, 0.460, 0.12, "real_1116/plasma_cannon_fire.ogg"),
    ("ak47_shot_2", "ak47_src.mp3", 14.795, 15.745, 0.30, "real_1116/ak47_shot.ogg"),
    ("ak47_shot_3", "ak47_src.mp3", 26.380, 27.325, 0.30, "real_1116/ak47_shot.ogg"),
    ("deagle_shot_2", "deagle_shot_2.mp3", 0.035, 0.715, 0.25, "real_1116/deagle_shot.ogg"),
    ("deagle_shot_3", "deagle_shot_3.mp3", 1.060, 2.700, 0.50, "real_1116/deagle_shot.ogg"),
    ("pulse_pistol_shot_2", "pulse_pistol_src.mp3", 0.180, 0.360, 0.06, "real_1116/pulse_pistol_zap.ogg"),
    ("pulse_pistol_shot_3", "pulse_pistol_src.mp3", 0.362, 0.550, 0.06, "real_1116/pulse_pistol_zap.ogg"),
    ("lever_rifle_shot_2", "lever_rifle_shot_2.mp3", 0.005, 0.815, 0.30, "real_1116/lever_rifle_shot.ogg"),
    ("grenade_launcher_shot_2", "grenade_launcher_src.mp3", 0.600, 0.895, 0.10, "real_7b/grenade_launcher_launch.ogg"),
    ("grenade_launcher_shot_3", "grenade_launcher_src.mp3", 1.165, 1.920, 0.25, "real_7b/grenade_launcher_launch.ogg"),
]

def main(src):
    os.makedirs(OUT, exist_ok=True); rep = []
    for out, s, a, b, fo, ref in CUTS:
        x = read(os.path.join(src, s))[int(a * SR): int(b * SR)]
        y = fades(x, fo)
        tgt = win_db(read(os.path.join(SFX, ref)))
        y = y * 10 ** ((tgt - win_db(y)) / 20)
        pk = 20 * np.log10(np.abs(y).max() + 1e-12)
        if pk > PEAK_MAX: y = y * 10 ** ((PEAK_MAX - pk) / 20)
        p = os.path.join(OUT, out + ".ogg"); write(p, y); z = read(p)
        for _ in range(4):
            zpk = 20 * np.log10(np.abs(z).max() + 1e-12)
            if zpk <= PEAK_MAX: break
            y = y * 10 ** ((PEAK_MAX - zpk - 0.1) / 20); write(p, y); z = read(p)
        assert 20 * np.log10(np.abs(z).max() + 1e-12) <= PEAK_MAX, out
        r = {"file": os.path.relpath(p, SFX), "src": s, "from_s": a, "to_s": b, "len_s": round(z.size / SR, 3), "loud_db": round(win_db(z), 2),
             "ref": ref, "ref_db": round(tgt, 2), "peak_dbfs": round(float(20 * np.log10(np.abs(z).max() + 1e-12)), 2), "kb": round(os.path.getsize(p) / 1024, 1)}
        rep.append(r); print(f"{out:26s} {r['len_s']:5.2f}s loud {r['loud_db']:6.1f} (ref {r['ref_db']:6.1f}) peak {r['peak_dbfs']:5.1f} {r['kb']:6.1f} KB")
    json.dump({"built": rep}, open(os.path.join(OUT, "build_report.json"), "w"), indent=1)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/assets_in/sounds_guns8e2")
