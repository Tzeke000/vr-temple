# real_1116 — LUMEN 7A gun sounds (sn7a-sounds-1116, list: 7A)

Real recordings replacing x7a's placeholders (revolver = Mosin ×1.25, SMG = PPQ ×1.08, energy guns = the laser synth + hiss) and
adding a shot tail (AR, bolt sniper) and a bullet-impact layer (metal, stone-like). Wired in `scripts/firearm.gd` (LAYOUT sfx,
`sfx_path`, `charge_from`) and `scripts/firearms.gd` (BULLET_SFX).

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| revolver_shot.ogg | revolver: shot (firearm.gd LAYOUT revolver sfx.shots) | 415912 | Heathers Gunshot Effect2.wav | okieactor | CC0 | https://freesound.org/people/okieactor/sounds/415912/ | cut 0.0–1.5 s |
| revolver_cyl_open.ogg | revolver: cylinder swings OUT (sfx.rack, cyl_open) | 240698 | Revolver Cocking.wav | ajoyce86 | CC0 | https://freesound.org/people/ajoyce86/sounds/240698/ | cut 0.31–0.72 s |
| revolver_cyl_close.ogg | revolver: cylinder clicks IN (sfx.chamber, cyl_close) | 240698 | Revolver Cocking.wav | ajoyce86 | CC0 | https://freesound.org/people/ajoyce86/sounds/240698/ | cut 1.42–1.98 s |
| smg_shot.ogg | SMG: shot (sfx.shots) | 418431 | FNP90 burst.mp3 | CraftyIndividual | CC0 | https://freesound.org/people/CraftyIndividual/sounds/418431/ | cut 1.064–1.6 s |
| laser_rifle_shot.ogg | laser rifle: shot (sfx.shots) | 702000 | Heavy blaster shot 05 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/702000/ | cut 0.0–0.95 s |
| railgun_charge.ogg | rail gun + energy cannon: the charge (sfx.charge, ChargeHum, ends as the charge fills) | 588242 | Laser Charge Up | magnuswaker | CC0 | https://freesound.org/people/magnuswaker/sounds/588242/ | cut 0.0–end s |
| railgun_fire.ogg | rail gun: shot (sfx.shots) | 557513 | Sci-fi rifle weapon shot_3 (14lrs,mltprcssng).wav | newlocknew | CC BY 4.0 | https://freesound.org/people/newlocknew/sounds/557513/ | cut 0.0–1.7 s |
| plasma_cannon_fire.ogg | energy cannon: shot (sfx.shots, pitch 1.0) — sn7b: a LOW heavy boom (was newlocknew 514059, too bright) | 567308 | PlasmaCannon.wav | BigDino1995 | CC0 | https://freesound.org/people/BigDino1995/sounds/567308/ | cut 0.0–2.2 s |
| gun_shot_tail.ogg | AR + bolt sniper: the shot's tail (sfx.tail, −10 dB under the shot) | 399266 | Simple Gunshot Reverb Test.wav | morganpurkis | CC0 | https://freesound.org/people/morganpurkis/sounds/399266/ | cut 0.16–0.66 s |
| bullet_impact_metal.ogg | a bullet hits metal (firearms.gd BULLET_SFX) | 777959 | Small_Bullet_Medium_Hit_Metallic_04 | BlondPanda | CC0 | https://freesound.org/people/BlondPanda/sounds/777959/ | cut 0.0–end s |
| bullet_impact_concrete.ogg | a bullet hits concrete / stone / brick / asphalt (firearms.gd BULLET_SFX) | 150839 | Bullet_Impact_3 | toxicwafflezz | CC BY 3.0 | https://freesound.org/people/toxicwafflezz/sounds/150839/ | cut 0.0–end s |

Changes (all): cut from the original (range in the table), mono 44.1 kHz, faded, level-matched to the file each replaces (loudest 100 ms window), Ogg Vorbis q5; loops cross-faded. Built by `tools/soundpass/real_1116_build.py` (deterministic) from Iris's 11-16 Freesound picks (`/data/projects/vr_iris/assets_in/sounds_1116/CREDITS.tsv` + the second batch `sounds_1116b/CREDITS.tsv`, licence-checked CC0 / CC-BY).

## Ported from d7b-sounds-1115 (7B) for 7A — the pump shotgun's receiver shuck split (Iris 11-16, audit W4)

Files copied byte-identical from d7b-sounds-1115 commit 16fe494 (`assets/sfx/real_1115/`, cut there by
`tools/soundpass/real_1115_build.py`: shotgun_rack 0.00–0.21 s / 0.21–0.49 s, mono, faded, peaks −2 dBFS) so the 7B merge brings
the same bytes. Wired as d7b 0f6043c does: LAYOUT pump_shotgun `rack+` / `chamber+` (firearm.gd `play_events`).

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| ../real_1115/shotgun_rack_back.ogg | pump BACK stroke: the receiver shuck's back half, layered on gun_shotgun_pump_1 | 449614 | SXP_SHOTGUN_RACK_01 | dasBUTCHER84 | CC0 | https://freesound.org/people/dasBUTCHER84/sounds/449614/ | cut 0.00–0.21 s |
| ../real_1115/shotgun_rack_fwd.ogg | pump HOME (forward): the receiver shuck's forward half, layered on gun_shotgun_pump_2 | 449614 | SXP_SHOTGUN_RACK_01 | dasBUTCHER84 | CC0 | https://freesound.org/people/dasBUTCHER84/sounds/449614/ | cut 0.21–0.49 s |

## sn7c-gunsnd-1116 — gn7a's new guns (Iris's 11-16 picks, `/data/projects/vr_iris/assets_in/sounds_1116c/CREDITS.tsv`)

Built by `tools/soundpass/real_1116c_build.py` (deterministic; report `build_report_c.json`). Same rules as above; the explosion is
normalised to a −1 dBFS peak and pushed 4 dB into a lookahead limiter (the loudest file in the game) instead of level-matched.
The new SHOTS are also capped so file + the gun's LAYOUT shot_db ≤ the AR shot (AK −1.5 dB, lever −2 dB, GL −0.5 dB under their refs).

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| deagle_shot.ogg | Desert Eagle: shot (sfx.shots) | 683175 | 357 Magnum Revolver Gunshot with Tail | Shark_Anthony | CC0 | https://freesound.org/people/Shark_Anthony/sounds/683175/ | cut 0.0–1.7 s, lead trimmed |
| ak47_shot.ogg | AK-47: shot (sfx.shots; + the AR's gun_shot_tail) | 163457 | AK47 Shot | LeMudCrab | CC0 | https://freesound.org/people/LeMudCrab/sounds/163457/ | whole file, trimmed |
| mp5_shot.ogg | MP5: shot (sfx.shots) | 258198 | Thompson SMG Shot | wadaltmon | CC0 | https://freesound.org/people/wadaltmon/sounds/258198/ | whole file, trimmed |
| pulse_pistol_zap.ogg | pulse pistol: shot (sfx.shots) | 375926 | Laser Zaps.wav | Glitchedtones | CC0 | https://freesound.org/people/Glitchedtones/sounds/375926/ | the first zap 0.0–0.175 s, high-pass 150 Hz |
| lever_rifle_shot.ogg | lever rifle: shot (sfx.shots) | 410399 | 30-30 Lever Rifle Gunshot.wav | Erokia | CC BY 4.0 | https://freesound.org/people/Erokia/sounds/410399/ | cut 0.073 s–end |
| grenade_launcher_thump.ogg | grenade launcher: shot (sfx.shots) | 520040 | Grenade_Fire_Eplosion_06.wav | xFromarge1 | CC0 | https://freesound.org/people/xFromarge1/sounds/520040/ | cut 0.0–0.4 s, low-pass 1.2 kHz, pitch 0.85, 90 ms decay envelope |
| grenade_explosion.ogg | 40 mm grenade burst (firearms.gd boom_fx, BOOM_SFX) | 807381 | Sci-Fi Grenade explosion | Jean_Filho | CC0 | https://freesound.org/people/Jean_Filho/sounds/807381/ | whole file + 520040's roar (0.3 s–end, −5 dB, from 0.25 s) under it, limited |
| double_barrel_load.ogg | double barrel: a shell goes in (sfx.load) | 108793 | shell load.ogg | CeebFrack | CC0 | https://freesound.org/people/CeebFrack/sounds/108793/ | cut 0.05–0.5 s |
| double_barrel_close.ogg | double barrel: the action shuts (sfx.chamber) | 108793 | shell load.ogg | CeebFrack | CC0 | https://freesound.org/people/CeebFrack/sounds/108793/ | cut 0.224–0.5 s, pitch 0.8 |
| lever_clack_down.ogg | lever rifle: lever thrown down (sfx.rack) | 449614 | SXP_SHOTGUN_RACK_01 | dasBUTCHER84 | CC0 | https://freesound.org/people/dasBUTCHER84/sounds/449614/ | real_1115/shotgun_rack_back ×1.2 pitch (no download) |
| lever_clack_up.ogg | lever rifle: lever closed up (sfx.chamber) | 449614 | SXP_SHOTGUN_RACK_01 | dasBUTCHER84 | CC0 | https://freesound.org/people/dasBUTCHER84/sounds/449614/ | real_1115/shotgun_rack_fwd ×1.2 pitch (no download) |
