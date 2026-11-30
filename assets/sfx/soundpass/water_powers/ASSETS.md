# water_powers — LUMEN water power sounds (6C water W9, water9-1114) — PLACEHOLDER PICKS, not Zeke's yet

Copied unchanged from the 6B game sound pass (`/data/assets_staging/sfx_6b_game/powers_water`, built 11-14: cut into single
events, trimmed, faded, loudness-normalised, mixed to mono, re-encoded as Ogg Vorbis — see that pass's MANIFEST/LEVELS).
Wired in `scripts/water_casts.gd` (SOUNDS, one key per event). Picked by Iris's helper as first placeholders; Zeke picks the
real ones (as fire round 2). Ice sounds: `../ice_powers/`; steam (extinguish): `../steam/`.

| file | event (SOUNDS key) | staged file | licence | source |
|---|---|---|---|---|
| water_make.ogg | `make` — +1 into a pool (make or draw), at its owner | water_bubble_1.ogg | CC0 | "40 CC0 water / splash / slime SFX" by rubberduck — https://opengameart.org/content/40-cc0-water-splash-slime-sfx |
| water_shot.ogg | `shot` — a punched shot / thrown scoop leaves the hand | water_cast_2.ogg | CC0 | "150 Combat Sound Effects" by untamedpixels — https://opengameart.org/content/150-combat-sound-effects |
| water_dump.ogg | `dump` — the whole pool dumped | water_cast_1.ogg | CC-BY 4.0 | "8 Magic Attacks" by leohpaz — https://opengameart.org/content/8-magic-attacks |
| water_splash.ogg | `splash` — a parcel lands (ground / prop / player); `tent_slap` — a tentacle's tip slaps (7A) | water_splash_3.ogg | CC0 | "6 Short Water Splashes" by qubodup — https://opengameart.org/content/6-short-water-splashes |
| water_jet_loop.ogg | `jet` — a water jet, LOOPED, follows the hand | water_torrent_loop_1.ogg | CC-BY 3.0 | "Stream Sounds" by kurt — https://opengameart.org/content/stream-sounds |

Licences: CC0 1.0 (no attribution required; credited anyway) · CC BY 4.0 https://creativecommons.org/licenses/by/4.0/ ·
CC BY 3.0 https://creativecommons.org/licenses/by/3.0/. Changes (all): as above.

## Sound GAPS (nothing staged fits; Freesound needs Zeke's login)
- (7A tentacles) a real WHIP CRACK + a wet tentacle slap: `tent_crack` / `tent_slap` / `tent_cast` / `tent_back` reuse water_shot / water_splash / water_make (PLACEHOLDERS — no new files, no new licences) — SUPERSEDED by the sn7a-1116 rows below except `tent_slap` (still water_splash)
- a player-HIT water slap distinct from the ground splash (staged `water_impact_slime_*` read as slime, not water)
- a scoop / handful pick-up (a short wet grab)
- a jet ramp-up / cut-off (the loop starts and stops hard)
- a skating ice-carve loop + a landing on ice (W8 has none)
- the temples' "✓ clean cast" chime on a try-it pad (earth has none either; haptic click only)
- a real steam hiss (W6's is a pitched splash)

## (sn7a-1116) REAL water sounds — the t7a tentacle + w7a slosh/draw placeholders replaced

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| water_slosh.ogg | a hand through a pool (`slosh`) | 667273 | Bottle Slosh 2 | alegemaate | CC0 | https://freesound.org/people/alegemaate/sounds/667273/ | cut 0.0–end s |
| water_draw_stream.ogg | the visible draw stream arriving (`draw`) | 561897 | Liquid, pour, splash, stream, water_96Khz_Mono_ZoomH4n_NT5-001.wav | MattRuthSound | CC BY 4.0 | https://freesound.org/people/MattRuthSound/sounds/561897/ | cut 0.0–1.3 s |
| water_flow_back.ogg | a tentacle flows back into the pool (`tent_back`) | 847975 | Water going down a storm drain | Ash128 | CC BY 4.0 | https://freesound.org/people/Ash128/sounds/847975/ | cut 0.1–1.4 s |
| water_tent_cast.ogg | a tentacle gushes out of the palm (`tent_cast`) | 634608 | water sea spray H05.wav | volivieri | CC BY 4.0 | https://freesound.org/people/volivieri/sounds/634608/ | cut 2.3–3.0 s |
| water_whip_crack.ogg | a tentacle's tip cracks (`tent_crack`) | 93100 | Whip Crack 01.wav | CGEffex | CC BY 4.0 | https://freesound.org/people/CGEffex/sounds/93100/ | cut 0.36–0.95 s |

Changes (all): cut from the original (range in the table), mono 44.1 kHz, faded, level-matched to the file each replaces (loudest 100 ms window), Ogg Vorbis q5; loops cross-faded. Built by `tools/soundpass/real_1116_build.py` (deterministic) from Iris's 11-16 Freesound picks (`/data/projects/vr_iris/assets_in/sounds_1116/CREDITS.tsv`, licence-checked CC0 / CC-BY).

## (water8c-1121) FLOWING-WATER loops — Zeke VR 11-21: "the water fan should look like actively flowing water + flowing-water sounds"

| file | event | staged file | licence | source | changes |
|---|---|---|---|---|---|
| water_fountain_loop.ogg | the water temple's freezing fountain while it RUNS (`temple_fountain.gd` FlowSound; level follows the share still water, silent frozen) | water_torrent_loop_2.ogg (waterfall2.ogg @14.2 s) | CC-BY 3.0 | "Stream Sounds" by kurt — https://opengameart.org/content/stream-sounds | as the 6B pass: 4.0 s cut, 0.5 s equal-power cross-fade at the wrap, loudness-normalised (−20.2 LUFS), mono, Ogg Vorbis; copied unchanged (md5 = the staged file) |
| water_whip_flow_loop.ogg | a water whip (tentacle) is out: quiet at rest, louder with its tip speed (`water_tentacles.gd` FlowSound) | water_stream_loop_2.ogg (stream3.ogg @4.6 s) | CC-BY 3.0 | "Stream Sounds" by kurt — https://opengameart.org/content/stream-sounds | as above |

Licence: CC BY 3.0 https://creativecommons.org/licenses/by/3.0/ — credited in CREDITS.txt (WATER POWERS). Same pack + licence as water_jet_loop.ogg.
