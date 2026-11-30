# real_7b — LUMEN 7B gun sounds (a7b-sfx-1116, list: 7B)

Built by `tools/soundpass/real_7b_build.py` from Iris's 11-16 licence-checked picks (`/data/projects/vr_iris/assets_in/sounds_7b` + CREDITS.tsv)
and from CC0 clips already in the game. Mono 44.1 kHz, Ogg Vorbis q5 (bitexact), 3 ms fade-in / ≥ 25 ms fade-out, levelled by the loudest
100 ms RMS window to the file each one replaces or sits beside, peaks ≤ −1 dBFS. Levels: `build_report.json`.

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| grenade_launcher_launch.ogg | GL-06: shot (firearm.gd LAYOUT grenade_launcher sfx.shots) — was real_1116/grenade_launcher_thump | 163458 | Grenade Launcher | LeMudCrab | CC0 | https://freesound.org/people/LeMudCrab/sounds/163458/ | trimmed, level ≤ the AR shot |
| mag_clatter_1.ogg, mag_clatter_2.ogg, mag_clatter_3.ogg | an empty / dropped magazine hits a hard floor (impacts.gd MAG_SFX: Impacts.play for a prop with meta impact_sfx="mag") | — | Impact Sounds (impactMetal_light + impactGeneric_light) | Kenney | CC0 | https://kenney.nl/assets/impact-sounds (assets/sfx/impact) | SYNTHESISED: a metal hit ×1.12 + the floor knock −1 dB + a bounce hit ×1.22 −10 dB ~85 ms later + a tick ×1.35 −18 dB |
| energy_cell_seat.ogg | SONIC-1: a cell seats in the bay (sonic_station.gd swap → sonic_gun.gd seat_click) | 560333 | Battering End of Battery into Wooden Panel 4.wav | F.M.Audio | CC BY 4.0 | https://freesound.org/people/F.M.Audio/sounds/560333/ | the knock 0–0.12 s, high-passed 150 Hz |
| energy_cell_seat.ogg (layer) | (the latch snapping shut, +45 ms, −2 dB) | 815493 | Mechanical switch (latch) 02 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/815493/ | the latch, 0.25 s from its onset |
| energy_cell_ready.ogg | a built-in energy cell refilled to FULL (firearm.gd cell_full: laser pistol/rifle, rail gun, energy cannon, pulse pistol) | 815493 | Mechanical switch (latch) 02 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/815493/ | latch ×1.3, 0.16 s, −6 dB under the seat |

Not used: `gl_launch_alt.wav` (freesound 543912 "Trốn 3M", SieuAmThanh, CC0) — clipped to +3 dBFS, a bright 5.7 kHz crack ringing 1.6 s: not a 40 mm launch.
