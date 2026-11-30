# ice_powers — LUMEN ice projectile sounds (6C ice W5, iceW5-1114) — PLACEHOLDER PICKS, not Zeke's yet

Copied unchanged from the 6B game sound pass (`/data/assets_staging/sfx_6b_game/powers_ice`, built 11-14: cut into single
events, trimmed, faded, loudness-normalised, mixed to mono, re-encoded as Ogg Vorbis — see that pass's MANIFEST/LEVELS).
Wired in `scripts/ice_casts.gd` (SOUNDS). Picked by Iris's helper as first placeholders; Zeke picks the real ones (as fire round 2).

| file | event | staged file | licence | source |
|---|---|---|---|---|
| ice_ready.ogg | an icicle / ice ball / co-op mega becomes READY | ice_cast_freeze_2.ogg | CC-BY 3.0 | "Ice Electricity Magic" by Iwan 'qubodup' Gabovitch — https://opengameart.org/content/ice-electricity-magic |
| ice_throw.ogg | a launch (icicle / ice ball / mega) | ice_cast_freeze_5.ogg | CC-BY 3.0 | "Ice Electricity Magic" by Iwan 'qubodup' Gabovitch — https://opengameart.org/content/ice-electricity-magic |
| ice_freeze.ogg | the co-op mega FREEZES a player | ice_cast_freeze_1.ogg | CC0 | "Freeze Spell" by artisticdude — https://opengameart.org/content/freeze-spell-0 |
| ice_hit.ogg | an icicle / ice ball hits a player or a prop | ice_impact_3.ogg | CC0 | "150 Combat Sound Effects" by untamedpixels — https://opengameart.org/content/150-combat-sound-effects |
| ice_hit_mega.ogg | the co-op mega hits | ice_impact_2.ogg | CC-BY 4.0 | "8 Magic Attacks" by leohpaz — https://opengameart.org/content/8-magic-attacks |
| ice_shatter.ogg | ice shatters on the world / into a fireball (steam) | ice_shatter_4.ogg | CC0 | "Ice Breaking/Shattering" by IgnasD — https://opengameart.org/content/ice-breakingshattering |
| ice_lodge.ogg | an icicle lodges | ice_shatter_3.ogg | CC0 | "Ice Breaking/Shattering" by IgnasD — https://opengameart.org/content/ice-breakingshattering |

Licences: CC-BY 3.0 https://creativecommons.org/licenses/by/3.0/ · CC-BY 4.0 https://creativecommons.org/licenses/by/4.0/ · CC0 1.0.
Changes (all files, by the sound pass): cut into single events, trimmed, faded, loudness-normalised, mixed to mono, re-encoded.

## W7 additions (iceW7-1114: blizzard + ice pillars) — PLACEHOLDER PICKS, stand-ins until the Freesound gaps are filled

| file | event | staged file | licence | source |
|---|---|---|---|---|
| ice_blizzard_loop.ogg | a blizzard stream (looped while it streams) — STAND-IN for a wind/snow loop | water_torrent_loop_1.ogg | CC-BY 3.0 | "Stream Sounds" by kurt — https://opengameart.org/content/stream-sounds |
| ice_pillar.ogg | an ice pillar starts to grow | ice_cast_freeze_6.ogg | CC-BY 3.0 | "Ice Electricity Magic" by Iwan 'qubodup' Gabovitch — https://opengameart.org/content/ice-electricity-magic |
| ice_melt_splash.ogg | a melted pillar leaves its puddle | water_splash_2.ogg | CC0 | "40 CC0 water / splash / slime SFX" by rubberduck — https://opengameart.org/content/40-cc0-water-splash-slime-sfx |

Wired in `scripts/ice_streams.gd` (SOUNDS). Gaps (Freesound, needs Zeke's login): a real wind/snow BLIZZARD loop, an ice
CREAK/GROW loop while a pillar rises, a DRIP/TRICKLE loop while it melts, an ice CRACK when a co-op freeze thaws.

## (sn7a-1116) REAL ice sounds — the w7a forming placeholder replaced + an ice-ball hit

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| ice_forming.ogg | an icicle / ice ball forms in the hand (ice_casts SOUNDS.forming) | 844260 | Subzero Frost Loop (Short) | qubodup | CC0 | https://freesound.org/people/qubodup/sounds/844260/ | cut 0.0–1.2 s |
| ice_ball_hit.ogg | a thrown ice ball breaks (SOUNDS.hit_ball) | 422620 | Breaking ice - small 3 | Aurelon | CC0 | https://freesound.org/people/Aurelon/sounds/422620/ | cut 0.55–1.0 s |

Changes (all): cut from the original (range in the table), mono 44.1 kHz, faded, level-matched to the file each replaces (loudest 100 ms window), Ogg Vorbis q5; loops cross-faded. Built by `tools/soundpass/real_1116_build.py` (deterministic) from Iris's 11-16 Freesound picks (`/data/projects/vr_iris/assets_in/sounds_1116/CREDITS.tsv`, licence-checked CC0 / CC-BY).
