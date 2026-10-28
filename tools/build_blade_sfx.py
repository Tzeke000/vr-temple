#!/usr/bin/env python3
"""build_blade_sfx.py — cut the BLADE SOUNDS (bug pass 3, 2026-10-28) out of downloaded CC0 packs.

    python3 -I tools/build_blade_sfx.py /data/projects/vr_iris/downloads  assets/sfx/blade

Every source is CC0 (Kenney / OpenGameArt) — the per-file table lands in assets/sfx/blade/SOURCES.md. Each output is ONE event
(onset found from the RMS envelope, trimmed to the tail falling 40 dB under its peak or max_s, 25 ms fade, loudest 100 ms at −12 dBFS RMS (peak ≤ −1 dBFS),
mono 44.1 kHz Vorbis q4). Loudness per hit is the GAME's job (blade_sfx.gd scales by impact speed), so files are peak-matched.
"""
import json, os, subprocess, sys
import numpy as np

SR = 44100
SRC, OUT = sys.argv[1], sys.argv[2]

# category -> [(pack, relative file, author/pack credit, page url, how many events to take, max seconds, which events)]
K_RPG = ("bp3_kenney_rpg/x_rpg/Audio", "Kenney — RPG Audio (CC0)", "https://kenney.nl/assets/rpg-audio")
K_IMP = ("../project/assets/sfx/impact", "Kenney — Impact Sounds (CC0)", "https://kenney.nl/assets/impact-sounds")
MW = ("bp3_oga_metal_wood/x_100-CC0-wood-metal-SFX", "rubberduck — 100 CC0 metal and wood SFX (CC0)", "https://opengameart.org/content/100-cc0-metal-and-wood-sfx")
WA = ("bp3_oga_weapons_apparel/x_weapons-apparel/sfx", "Vehicle (Jan Schupke) — Fantasy Weapons and Apparel SFX Library (CC0)", "https://opengameart.org/content/fantasy-weapons-and-apparel-sfx-library")
SC = ("bp3_oga_scrapes", "AntumDeluge — Scrapes (cinder block) (CC0)", "https://opengameart.org/content/scrapes")
FM = ("bp3_oga_fresh_meat/x_fresh_meat_audio_0/Fresh Meat Audio", "Paul Wortmann — Fresh Meat (CC0)", "https://opengameart.org/content/fresh-meat")
RM = ("bp3_oga_ripping_meat", "Eldritch Grim — Ripping Into Meat (CC0)", "https://opengameart.org/content/ripping-into-meat")
SN = ("bp3_oga_swordclash/x_sword_clash_-_starninjas_0", "StarNinjas — 20 Sword Sound Effects (Attacks and Clashes) (CC0)", "https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes")
PR = ("bp3_oga_paper", "Luckius — Various Paper Sound Effects (CC0)", "https://opengameart.org/content/various-paper-sound-effects")

# (pack, file, n events, max s, first event index)
PLAN = {
    # WOOD: a point going in = a dull THUNK (short, low); an edge biting = a chop; drawing out = a short squeak of the grain
    "wood_stab":    [(MW, "wood_hit_04.ogg", 1, 0.35, 0), (MW, "wood_hit_06.ogg", 1, 0.35, 0), (MW, "wood_hit_09.ogg", 1, 0.35, 0), (K_RPG, "chop.ogg", 1, 0.3, 0)],
    "wood_slice":   [(K_RPG, "chop.ogg", 1, 0.3, 0), (MW, "wood_cracking_01.ogg", 1, 0.25, 0), (K_RPG, "knifeSlice.ogg", 1, 0.45, 0)],
    "wood_pull":    [(MW, "wood_squeak_01.ogg", 1, 0.4, 0), (MW, "wood_squeak_02.ogg", 1, 0.35, 0)],
    # LEATHER: a blade into a leather sheath IS a blade into leather (stab/slice); unsheathing IS pulling it out
    "leather_stab": [(WA, "knife-sheathe-01.wav", 1, 0.45, 0), (WA, "knife-sheathe-02.wav", 1, 0.45, 0), (K_RPG, "dropLeather.ogg", 1, 0.4, 0)],
    "leather_slice":[(WA, "quiver-leather-squeeze-01.wav", 1, 0.45, 0), (WA, "sheath-squeeze-01.wav", 1, 0.45, 0), (K_RPG, "handleSmallLeather.ogg", 1, 0.35, 0)],
    "leather_pull": [(WA, "knife-unsheathe-02.wav", 1, 0.5, 0), (WA, "seax-unsheathe-01.wav", 1, 0.5, 0)],
    # FLESH / DUMMY (gel, skin): foley = meat — a wet squelch in, a tearing rip for a cut, a short suck out
    "flesh_stab":   [(FM, "fresh_meat_001.ogg", 1, 0.45, 0), (FM, "fresh_meat_004.ogg", 1, 0.45, 0), (FM, "fresh_meat_007.ogg", 1, 0.45, 0)],
    "flesh_slice":  [(RM, "rippingintomeat.mp3", 3, 0.5, 0)],
    "flesh_pull":   [(FM, "fresh_meat_002.ogg", 1, 0.35, 1), (FM, "fresh_meat_009.ogg", 1, 0.35, 1), (FM, "fresh_meat_005.ogg", 1, 0.35, 1), (FM, "fresh_meat_010.ogg", 1, 0.35, 0)],
    # RUBBER: a dull, damped thud (no ring) in; a squeaky drag for an edge; out = the same squeak, shorter (pitched up in game)
    "rubber_stab":  [(K_IMP, "impactSoft_heavy_000.ogg", 1, 0.3, 0), (K_IMP, "impactSoft_heavy_002.ogg", 1, 0.3, 0)],
    "rubber_slice": [(WA, "sheath-squeeze-03.wav", 1, 0.4, 0), (WA, "quiver-leather-squeeze-05.wav", 1, 0.4, 0)],
    "rubber_pull":  [(WA, "sheath-squeeze-05.wav", 1, 0.3, 0)],
    # CLOTH: a soft puncture / rustle in; a cut = a rip; out = a rustle
    "cloth_stab":   [(K_RPG, "cloth2.ogg", 1, 0.35, 0), (K_RPG, "cloth4.ogg", 1, 0.35, 0)],
    "cloth_slice":  [(PR, "paper_ripped_-_1.mp3", 1, 0.5, 0), (K_RPG, "cloth1.ogg", 1, 0.5, 0)],
    "cloth_pull":   [(K_RPG, "cloth3.ogg", 1, 0.35, 0)],
    # STONE: never goes in — a hard knock (metal tool on rock) for a square hit, a gritty scrape for a glancing one
    "stone_clang":  [(K_IMP, "impactMining_000.ogg", 1, 0.5, 0), (K_IMP, "impactMining_002.ogg", 1, 0.5, 0), (K_IMP, "impactMining_004.ogg", 1, 0.5, 0)],
    "stone_scrape": [(SC, "scrape-1.ogg", 1, 0.7, 0), (SC, "scrape-3.ogg", 1, 0.7, 0), (SC, "scrape-5.ogg", 1, 0.7, 0)],
    # METAL: never goes in — steel on steel RINGS (clang) square on, screeches/skids when glancing
    "metal_clang":  [(SN, "sword_clash.1.ogg", 1, 0.9, 0), (SN, "sword_clash.4.ogg", 1, 0.9, 0), (SN, "sword_clash.7.ogg", 1, 0.9, 0), (WA, "sword-knife-clash-05.wav", 1, 0.9, 0)],
    "metal_scrape": [(WA, "sword-thermos-scrape-01.wav", 1, 0.8, 0), (WA, "sword-table-leg-scrape-01.wav", 1, 0.8, 0), (K_RPG, "drawKnife1.ogg", 1, 0.45, 0)],
}


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).copy()


def events(x, n, max_s, first):
    hop = int(0.005 * SR)
    env = np.sqrt(np.convolve(x * x, np.ones(hop * 2) / (hop * 2), mode="same"))[::hop] + 1e-9
    db = 20 * np.log10(env / env.max())
    out, i = [], 0
    while i < len(db) and len(out) < first + n:
        if db[i] > -24 and (i == 0 or db[max(0, i - 4):i].max() < db[i] - 6 or not out and i == int(np.argmax(db > -24))):
            peak_i = i + int(np.argmax(db[i:i + 40]))
            j = peak_i
            while j < len(db) and db[j] > db[peak_i] - 40 and (j - i) * hop < max_s * SR: j += 1
            out.append((max(0, i - 2) * hop, min(len(x), j * hop)))
            i = j + 10
        else:
            i += 1
    return out[first:first + n]


def write(seg, path):
    f = int(0.025 * SR)
    seg = seg.copy()
    if len(seg) > f: seg[-f:] *= np.linspace(1, 0, f)
    seg[:64] *= np.linspace(0, 1, 64)
    # equal LOUDNESS, not equal peaks: the loudest 100 ms window at −12 dBFS RMS, but never a peak over −1 dBFS
    w = int(0.1 * SR); rms = np.sqrt(np.convolve(seg * seg, np.ones(w) / w, mode="valid").max()) if len(seg) > w else np.sqrt((seg * seg).mean())
    seg *= min(0.251 / max(1e-6, float(rms)), 0.891 / max(1e-6, float(np.abs(seg).max())))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "4", path],
                   input=seg.astype(np.float32).tobytes(), check=True)


os.makedirs(OUT, exist_ok=True)
rows, manifest = [], {}
for cat, items in PLAN.items():
    k = 0
    for (pack, fn, n, max_s, first) in items:
        src = os.path.normpath(os.path.join(SRC, pack[0], fn))
        x = decode(src)
        for (a, b) in events(x, n, max_s, first):
            name = "%s_%02d.ogg" % (cat, k); k += 1
            write(x[a:b], os.path.join(OUT, name))
            rows.append((name, round((b - a) / SR, 3), fn, "%.2f–%.2f s" % (a / SR, b / SR), pack[1], pack[2]))
            manifest.setdefault(cat, []).append(name)
    print(cat, manifest.get(cat))
with open(os.path.join(OUT, "SOURCES.md"), "w") as fh:
    fh.write("# Blade sounds — sources + licences (bug pass 3, 2026-10-28)\n\nEvery file below is **CC0 1.0** (public domain dedication). "
             "Cut by `tools/build_blade_sfx.py` (one event per file, trimmed, faded, loudness-matched; no other processing).\n\n"
             "| file | s | source file | taken from | pack / author (licence) | page |\n|---|---|---|---|---|---|\n")
    for r in rows: fh.write("| %s | %.2f | %s | %s | %s | %s |\n" % r)
with open(os.path.join(OUT, "manifest.json"), "w") as fh: json.dump(manifest, fh, indent=1)
