#!/usr/bin/env python3
"""a7b-sfx-1116 (list: 7B): the grenade launcher's real LAUNCH + two NEW events' sounds, into assets/sfx/real_7b/.
  * grenade_launcher_launch  <- Iris's pick gl_launch.wav ('Grenade Launcher', LeMudCrab, CC0): a 0.44 s launch 'thoomp' (fast decay,
                                 body 450-670 Hz) - replaces sn7c's thump carved out of an explosion recording's onset.
                                 (gl_launch_alt.wav = 'Tron 3M' is REJECTED: clipped to +3 dBFS, a bright 5.7 kHz crack ringing 1.6 s.)
  * mag_clatter_1..3         <- SYNTHESISED, no download (no magazine-drop recording fit; sn7a's pick was a book drop): an empty
                                 magazine hitting a hard floor = a small metal hit (Kenney impactMetal_light, x1.12) + the floor knock
                                 (Kenney impactGeneric_light, -1 dB) + its first bounce (another metal hit x1.22, -10 dB, ~90 ms later) +
                                 a last tick (-18 dB, ~170 ms). Kenney 'Impact Sounds' = CC0, already in the game (assets/sfx/impact).
  * energy_cell_seat         <- a cell pushed in (cell_insert.wav, F.M.Audio CC-BY 4.0: the battery-end knock, high-passed 150 Hz)
                                 + the bay's latch snapping shut 45 ms later (cell_insert_alt.wav, xkeril CC0: the latch click).
  * energy_cell_ready        <- the latch alone, x1.3 and short: a built-in cell's regen reaching FULL (firearm.gd cell_full).
Same rules as real_1116(c)_build.py: mono 44.1 kHz, trimmed, 3 ms fade-in / >=25 ms fade-out, Ogg Vorbis q5 bitexact (deterministic),
LEVEL-MATCHED by the loudest 100 ms RMS window to the file each one replaces / sits beside, peaks <= -1 dBFS; the launch also obeys
"file + the gun's LAYOUT shot_db <= the AR shot".
Rebuild:  python3 tools/soundpass/real_7b_build.py /data/projects/vr_iris/assets_in/sounds_7b
Writes assets/sfx/real_7b/build_report.json."""
import json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import real_1116c_build as B   # read / win_db / trim_lead / fades / peak_db / write / limit / shot_dbs

SR = B.SR
SFX = B.SFX
OUT = os.path.join(SFX, "real_7b")
IMP = "impact/"
PITCH = lambda r: "asetrate=%d,aresample=%d" % (SR * r, SR)

def sfx(rel, af=""): return B.read(os.path.join(SFX, rel), af)

def mix(parts):
    """parts: [(signal, at_s, gain_db)] -> one signal"""
    n = max(int(at * SR) + x.size for x, at, _ in parts)
    y = np.zeros(n, np.float32)
    for x, at, g in parts:
        i = int(at * SR); y[i: i + x.size] += x * 10 ** (g / 20)
    return y

def level(y, tgt, fo):
    y = B.fades(y, fo)
    y = y * 10 ** ((tgt - B.win_db(y)) / 20)
    over = B.peak_db(y) - B.PEAK_MAX
    if over > 0:
        y = y * 10 ** (-over / 20); y = B.limit(y, min(over, B.LIMIT_MAX_GR))
    return y

def finish(out, y, src, ref, tgt, what, rep):
    p = os.path.join(OUT, out + ".ogg"); B.write(p, y); z = B.read(p)
    if B.peak_db(z) > B.PEAK_MAX + 0.05:
        y = y * 10 ** ((B.PEAK_MAX - 0.3 - B.peak_db(z)) / 20); B.write(p, y); z = B.read(p)
    r = {"file": os.path.relpath(p, SFX), "src": src, "len_s": round(z.size / SR, 3), "loud_db": round(B.win_db(z), 2), "ref": ref,
         "ref_db": round(tgt, 2), "peak_dbfs": round(B.peak_db(z), 2), "kb": round(os.path.getsize(p) / 1024, 1), "what": what}
    rep.append(r)
    print(f"{out:26s} {r['len_s']:5.2f}s loud {r['loud_db']:6.1f} (ref {r['ref_db']}) peak {r['peak_dbfs']:5.1f} {r['kb']:5.1f} KB")

CLATTER = [  # (main metal hit, bounce hit, tick, floor knock, bounce at s)
    ("impactMetal_light_000", "impactMetal_light_002", "impactMetal_light_004", "impactGeneric_light_000", 0.085),
    ("impactMetal_light_001", "impactMetal_light_003", "impactMetal_light_000", "impactGeneric_light_002", 0.095),
    ("impactMetal_light_002", "impactMetal_light_004", "impactMetal_light_001", "impactGeneric_light_004", 0.075),
]

def main(src):
    os.makedirs(OUT, exist_ok=True)
    rep = []
    ar_db = B.win_db(sfx(B.AR))
    # 1. the grenade launcher's launch
    x = B.trim_lead(B.read(os.path.join(src, "gl_launch.wav")))
    tgt = min(B.win_db(sfx("guns/gun_shotgun_nova_1.ogg")), ar_db - B.shot_dbs()["grenade_launcher"])
    finish("grenade_launcher_launch", level(x, tgt, 0.12), "gl_launch.wav (freesound 163458)", "guns/gun_shotgun_nova_1.ogg (<= AR - shot_db)", tgt,
           "GL-06 fire: a 40 mm launch thoomp (was real_1116/grenade_launcher_thump, an explosion's onset)", rep)
    # 2. the magazine clatter (3 variants: the game rotates them, + a random pitch)
    ref = IMP + "impactMetal_light_000.ogg"; tgt = B.win_db(sfx(ref)) - 3.0
    for k, (m, b, t, fl, at) in enumerate(CLATTER):
        y = mix([(B.trim_lead(sfx(IMP + m + ".ogg", PITCH(1.12))), 0.0, 0.0), (B.trim_lead(sfx(IMP + fl + ".ogg")), 0.0, -1.0),
                 (B.trim_lead(sfx(IMP + b + ".ogg", PITCH(1.22))), at, -10.0), (B.trim_lead(sfx(IMP + t + ".ogg", PITCH(1.35))), at * 2.0, -18.0)])
        finish("mag_clatter_%d" % (k + 1), level(y, tgt, 0.08), "Kenney Impact Sounds (CC0): %s x1.12 + %s -1 dB + %s x1.22 -10 dB @%.3f s + %s x1.35 -18 dB @%.3f s"
               % (m, fl, b, at, t, at * 2), ref + " -3 dB", tgt, "an empty magazine hits the floor (Impacts: a mag prop's hit on a hard surface)", rep)
    # 3. the energy cell seats: the knock + the latch 45 ms later
    knock = B.trim_lead(B.read(os.path.join(src, "cell_insert.wav"), "highpass=f=150,highpass=f=150"))[: int(0.12 * SR)]
    latch = B.read(os.path.join(src, "cell_insert_alt.wav"))
    i0 = int(np.argmax(np.abs(latch) > 10 ** (-26 / 20) * np.abs(latch).max()))       # the latch's onset (the file leads with ~0.1 s of quiet)
    latch = latch[max(i0 - int(0.003 * SR), 0): i0 + int(0.25 * SR)]
    ref = "guns/gun_mag_in_1.ogg"; tgt = B.win_db(sfx(ref))
    finish("energy_cell_seat", level(mix([(knock, 0.0, 0.0), (latch, 0.045, -2.0)]), tgt, 0.08),
           "cell_insert.wav (freesound 560333, 0-0.12 s, HP 150 Hz) + cell_insert_alt.wav (freesound 815493, its latch, 0.25 s) at +45 ms -2 dB",
           ref, tgt, "SONIC-1: a cell seats in the bay (sonic_station swap)", rep)
    # 4. a built-in cell full again: the latch, higher + short, quieter
    ready = B.read(os.path.join(src, "cell_insert_alt.wav"), PITCH(1.3))
    j0 = int(np.argmax(np.abs(ready) > 10 ** (-26 / 20) * np.abs(ready).max()))
    ready = ready[max(j0 - int(0.003 * SR), 0): j0 + int(0.16 * SR)]
    tgt2 = tgt - 6.0
    finish("energy_cell_ready", level(ready, tgt2, 0.06), "cell_insert_alt.wav (freesound 815493) latch x1.3, 0.16 s", ref + " -6 dB", tgt2,
           "a built-in energy cell (laser/rail/cannon/pulse/LP-1) refilled to FULL (firearm.gd cell_full)", rep)
    json.dump({"ar_shot_db": round(ar_db, 2), "built": rep,
               "skipped": {"gl_launch_alt.wav": "clipped (+3 dBFS peak), a bright 5.7 kHz crack ringing 1.6 s: not a 40 mm launch thoomp"}},
              open(os.path.join(OUT, "build_report.json"), "w"), indent=1)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/assets_in/sounds_7b")
