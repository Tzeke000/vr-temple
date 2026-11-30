# fire_powers — LUMEN fire power sounds (firesound-1113, AUDITION ONLY — not wired into fire_casts)

Built by `tools/soundpass/fire_build.py` (deterministic: fixed seeds). Every recorded layer is **CC0 1.0** from Freesound
(search filtered to CC0; licence shown on each result 11-13), used via the HQ preview (the licence covers every copy).
Raw downloads stayed outside the repo (own dir, only decoded by ffmpeg). Synth layers = numpy/scipy (filtered pink/white noise,
Poisson crackle grains, sine sub-whumps, STFT-mask filter sweeps, a small noise-IR "open-air" room).
Levels: role loudness (max-momentary LUFS) — little sounds quiet, big moments loud — then a 4x-oversampled look-ahead limiter
(true peak <= -1 dBFS). Mono 48 kHz Vorbis q6. Measured numbers per file in `build_report.json`.

| file | what | recorded CC0 layers (Freesound id — author — title) |
|---|---|---|
| fire_palm_crackle_A.ogg | palm fire crackle LOOP, recorded | 483315 — craigsmith — R09-73-Campfire Crackle.wav |
| fire_palm_crackle_B.ogg | palm fire crackle LOOP, synthesised | — |
| fire_throw_A.ogg | throw floosh, recorded + synth air streak | 260554 — LookIMadeAThing — Basic Fire whoosh |
| fire_throw_B.ogg | throw floosh, synthesised | — |
| fire_hit_small_A.ogg | normal fireball hit (small fire explosion) | 855898 — qubodup — Fire Explosion |
| fire_hit_small_B.ogg | normal fireball hit, synthesised | — |
| fire_mega_charge.ogg | hands merge → 3 s mega charge-up → charged crackle (+3 dB over palm) | 581078 — magnuswaker — Flame Loop; 483315 (charged crackle) |
| fire_hit_mega.ogg | mega burst (bigger fire explosion) | 855898 (slowed 0.8x); 592572 — magnuswaker — Flame Burst |
| fire_jet_ramp.ogg | flamethrower roar, output 0 → max over 6 s | 581078 — magnuswaker — Flame Loop |
| fire_flight_thrust.ogg | flight thrust with a throttle swell | 494827 — NickTimesAudio — Seamless Rocket Booster Roar & Crackle |
| fire_fist_aura.ogg | burning-fist aura LOOP, synthesised | — |
| fire_fist_punch.ogg | burning punch: whoosh-in + fire hit | 539972 — Za-Games — Fire Burst Flash |
| fire_fizzle.ogg | early release: flame gutters out, synthesised | — |

Source pages: https://freesound.org/s/<id>/ for each id above (all "Creative Commons 0").


## Round 2 (firesound2-1113, Zeke's picks 11-13) — built by `tools/soundpass/fire_build2.py`

Zeke kept **1B** (synth palm crackle) and **2A** (recorded throw). The round-1 hits (3A/3B) "sound more like a GUNSHOT": their
attack was 4–5 ms from silence to full level. The new hits swell in over 40–170 ms instead. The round-1 fizzle "doesn't sound like
fire fizzling", so two new ones were made in which the flame itself sputters out, with no hiss or steam. Sounds 4–9 are unchanged.

| file | what | recorded CC0 layers (Freesound id — author — title) |
|---|---|---|
| fire_hit_small_C.ogg | normal hit C: a fireball splashing into flame, FULLY SYNTHESISED | — |
| fire_hit_small_D.ogg | normal hit D: a recorded low flame whoomp led by synth flame tongues | 260555 — LookIMadeAThing — Basic Fire Whoosh 2 |
| fire_hit_small_E.ogg | normal hit E: a recorded gas 'combust' catching into a roar | 412558 — GrimGrum — Combust.wav |
| fire_fizzle_B.ogg | fizzle B: a small flame sputtering out, FULLY SYNTHESISED | — |
| fire_fizzle_C.ogg | fizzle C: the recorded flame loop sputtering out | 581078 — magnuswaker — Flame Loop |

All three new sources are CC0 1.0 (licence link `creativecommons.org/publicdomain/zero/1.0/`, checked on each page 11-13).

### MIX TABLE (in-game levels, the rule being little sounds for small things and big ones only for big moments)
Every level is relative to the **mega burst**, which plays at volume_db 0. Its file already sits at the −1 dBTP ceiling, and no sound
gets a volume_db above 0. `volume_db` is the target level minus the file's own measured max-momentary loudness. `unit_size` and
`max_distance` are for Godot's AudioStreamPlayer3D (inverse-distance attenuation). For reference, today `fire_fx.gd` plays its crackle
at −10 dB / 2 m / 14 m and the laser pew at −4 dB / 3 m / 40 m.

| sound | file | dB vs mega | volume_db | unit_size m | max_distance m | why |
|---|---|---|---|---|---|---|
| palm_crackle_B | fire_palm_crackle_B.ogg | -21.5 | -13.8 | 1.0 | 8 | palm fire LOOP — little: an intimate crackle in your hand, gone a few metres away |
| fist_aura | fire_fist_aura.ogg | -20.5 | -13.6 | 1.0 | 8 | burning-fist aura LOOP — little, close |
| fizzle_B | fire_fizzle_B.ogg | -18.5 | -14.6 | 1.5 | 12 | fizzle (early release) — small, close; the flame just dies |
| throw_A | fire_throw_A.ogg | -14.5 | -10.8 | 2.5 | 25 | throw floosh (2A, recorded — Zeke's pick, corrected 11-13) — moderate |
| hit_small_C | fire_hit_small_C.ogg | -10.0 | -7.0 | 4.0 | 40 | normal fireball hit — moderate, carries across a room |
| fist_punch | fire_fist_punch.ogg | -9.5 | -8.8 | 3.0 | 30 | burning punch — moderate (a hit, but a close one) |
| flight_thrust | fire_flight_thrust.ogg | -13.5 | -11.8 | 3.0 | 35 | flight thrust — moderate, sits UNDER the player (it plays the whole time you fly) |
| mega_charge | fire_mega_charge.ogg | -7.5 | -7.5 | 3.0 | 30 | mega charge-up BUILD (0–3 s) — rises toward the big moment, still under the burst |
| mega_charged_crackle | fire_mega_charge.ogg (from 3.3 s) | -18.5 | -11.9 | 1.5 | 12 | charged crackle LOOP (after the build) — palm crackle +3 dB, as asked |
| hit_mega | fire_hit_mega.ogg | +0.0 | +0.0 | 10.0 | 100 | MEGA burst — the loudest thing in the set, heard across the map |
| jet_ramp | fire_jet_ramp.ogg | -2.0 | -2.4 | 6.0 | 70 | flamethrower jet AT MAX output — the other big one (the file's own ramp makes low output quiet) |

The alternative hits and fizzle at the same target: hit_small_D -7.3 dB, hit_small_E -7.1 dB, fizzle_C -14.6 dB.
The mega charge needs two players once it is wired: the 0–3 s build is a one-shot, and the charged crackle is its own loop at a lower
level (the audition crossfades the gain between 3.0 and 3.3 s). Measured in the balance audition, the mega burst is **9.9 dB**
louder than a normal hit, and longer (3.31 s against 2.2 s).
Numbers: `fire_powers/build_report2.json`. Audition: labelled 3C 3D 3E, 10B 10C, then a balance section at in-game levels.

## Seamless LOOP files (firesfx-1113, `tools/soundpass/fire_loops.py`) — derived, same sources + licences as the files above
(added to this manifest by d7b-sounds-1115 so the every-sound-is-credited guard sees them)

| file | cut from | credit |
|---|---|---|
| fire_palm_crackle_B_loop.ogg | fire_palm_crackle_B.ogg (whole file) | as fire_palm_crackle_B.ogg |
| fire_fist_aura_loop.ogg | fire_fist_aura.ogg (0–2.52 s) | as fire_fist_aura.ogg |
| fire_flight_thrust_loop.ogg | fire_flight_thrust.ogg (0.55–2.75 s) | as fire_flight_thrust.ogg |
| fire_jet_low_loop.ogg | fire_jet_ramp.ogg (4.6–6.75 s, low-passed 900 Hz) | as fire_jet_ramp.ogg |
| fire_jet_high_loop.ogg | fire_jet_ramp.ogg (4.6–6.75 s) | as fire_jet_ramp.ogg |
