# guns8e2 — LUMEN 8E: two more SHOT takes per gun (guns8e2-1121, list: DK-8E)

Zeke 11-21: three shot sounds per gun (a round-robin, firearm.gd LAYOUT `sfx.shots`) for the 12 guns that had one. Free only:
every source's licence was read on its own Freesound page (CC0 or CC BY 4.0 — nothing NC / Sampling+ / unclear / ripped). Zero spend,
no account (Freesound HQ previews). **CC BY 4.0 authors to credit in-game: ermfilm, newlocknew, Erokia.**

The Henry lever rifle got ONE new take (the other 30-30 recordings had lever noise / follow-up shots / a loud noise floor). The MP5's
one (a Grease-gun cut) was dropped 11-26 (fix9cguns): bassless, it read as a click; the MP5 now shares the SMG's smg_shot_2.

| file | gun | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| smg_shot_2.ogg | smg | 162435 | Uzi-single_96kHz-24bit.wav | ermfilm | CC BY 4.0 | https://freesound.org/people/ermfilm/sounds/162435/ | cut 0.795–1.115 s |
| smg_shot_3.ogg | smg | 162435 | Uzi-single_96kHz-24bit.wav | ermfilm | CC BY 4.0 | https://freesound.org/people/ermfilm/sounds/162435/ | cut 1.710–2.025 s |
| revolver_shot_2.ogg | revolver | 49512 | 357Mag.wav | Jon285 | CC0 | https://freesound.org/people/Jon285/sounds/49512/ | cut 1.555–2.300 s |
| revolver_shot_3.ogg | revolver | 49512 | 357Mag.wav | Jon285 | CC0 | https://freesound.org/people/Jon285/sounds/49512/ | cut 3.045–3.800 s |
| laser_pistol_shot_2.ogg | laser_pistol | 701997 | Blaster shot 02 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/701997/ | cut 0.025–1.100 s |
| laser_pistol_shot_3.ogg | laser_pistol | 701996 | Small Blaster shot 01 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/701996/ | cut 0.020–1.105 s |
| laser_rifle_shot_2.ogg | laser_rifle | 701999 | Blaster shot 04 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/701999/ | cut 0.005–0.645 s |
| laser_rifle_shot_3.ogg | laser_rifle | 701998 | Blaster shot 03 | xkeril | CC0 | https://freesound.org/people/xkeril/sounds/701998/ | cut 0.005–0.940 s |
| railgun_shot_2.ogg | railgun | 557514 | Sci-fi rifle weapon shot_2-1 (17lrs,mltprcssng).wav | newlocknew | CC BY 4.0 | https://freesound.org/people/newlocknew/sounds/557514/ | cut 0.055–1.540 s |
| railgun_shot_3.ogg | railgun | 557515 | Sci-fi rifle weapon shot. With charging sweep_3 (23lrs,mltprcssng).wav | newlocknew | CC BY 4.0 | https://freesound.org/people/newlocknew/sounds/557515/ | cut 0.695–2.185 s |
| heavy_cannon_shot_2.ogg | heavy_cannon | 569903 | ScifiCannon.wav | BigDino1995 | CC0 | https://freesound.org/people/BigDino1995/sounds/569903/ | cut 0.000–2.200 s |
| heavy_cannon_shot_3.ogg | heavy_cannon | 569901 | PlasmaBlaster.wav | BigDino1995 | CC0 | https://freesound.org/people/BigDino1995/sounds/569901/ | cut 0.000–0.460 s |
| ak47_shot_2.ogg | ak47 | 136399 | Rifle Gun Shot AK47. close recording in a shooting range. | felix.blume | CC0 | https://freesound.org/people/felix.blume/sounds/136399/ | cut 14.795–15.745 s |
| ak47_shot_3.ogg | ak47 | 136399 | Rifle Gun Shot AK47. close recording in a shooting range. | felix.blume | CC0 | https://freesound.org/people/felix.blume/sounds/136399/ | cut 26.380–27.325 s |
| deagle_shot_2.ogg | deagle | 683186 | 357 Magnum Revolver Gunshot | Shark_Anthony | CC0 | https://freesound.org/people/Shark_Anthony/sounds/683186/ | cut 0.035–0.715 s |
| deagle_shot_3.ogg | deagle | 231243 | Desert Eagle .50 | AugustSandberg | CC0 | https://freesound.org/people/AugustSandberg/sounds/231243/ | cut 1.060–2.700 s |
| pulse_pistol_shot_2.ogg | pulse_pistol | 375926 | Laser Zaps.wav | Glitchedtones | CC0 | https://freesound.org/people/Glitchedtones/sounds/375926/ | cut 0.180–0.360 s |
| pulse_pistol_shot_3.ogg | pulse_pistol | 375926 | Laser Zaps.wav | Glitchedtones | CC0 | https://freesound.org/people/Glitchedtones/sounds/375926/ | cut 0.362–0.550 s |
| lever_rifle_shot_2.ogg | lever_rifle | 410400 | 30-30 Lever Rifle Gunshot 2.wav | Erokia | CC BY 4.0 | https://freesound.org/people/Erokia/sounds/410400/ | cut 0.005–0.815 s |
| grenade_launcher_shot_2.ogg | grenade_launcher | 834235 | Two grenade launcger dummy rounds | barryshamir | CC0 | https://freesound.org/people/barryshamir/sounds/834235/ | cut 0.600–0.895 s |
| grenade_launcher_shot_3.ogg | grenade_launcher | 834235 | Two grenade launcger dummy rounds | barryshamir | CC0 | https://freesound.org/people/barryshamir/sounds/834235/ | cut 1.165–1.920 s |

Changes (all): cut from the Freesound HQ preview (range in the table), mono 44.1 kHz, 3 ms fade-in + a fade-out, level-matched to the gun's
existing shot by the loudest 100 ms window (the grenade launcher's two takes are peak-limited at -1 dBFS, 3 and 6 dB under it — real
40 mm practice launches are quiet), Ogg Vorbis q5. Built by `tools/soundpass/guns8e2_build.py` (deterministic) from
`/data/projects/vr_iris/assets_in/sounds_guns8e2/` + its CREDITS.tsv.
