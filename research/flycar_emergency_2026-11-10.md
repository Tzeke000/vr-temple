# Emergency lights + sirens for Zeke's police + fire-rescue flying cars (flycarsfx-1110, VR-230)

Zeke 11-10: *"for the cars no need to glow but yes add tail lights and head lights and siren sounds and flashes for when
they are in an emergency call — research what you need to for that."* Built in `scripts/flycar_fx.gd`, sirens synthesised
by `tools/flycars/make_sirens.py`, tested by harness `unit/flycar_fx_unit.gd`.

## 1. Warning lights: real flash rates, colours

| Source | What it says | Used for |
|---|---|---|
| SAE J595 (flashing warning lamps for authorized emergency vehicles), as summarised by CDC/NIOSH [1] and California CCR Title 13 §813 [2] | **60–120 flashes/min (1–2 Hz) per lamp, 40–60 % on-time** | full mode = **2.0 Hz, 50 % on**: the real spec's top end |
| NFPA 1901 → **NFPA 1900** (2024, replaces 1901/1906/1917/414) [3][4][5] | per light **60–240 flashes/min** (old min 75); apparatus ≥ 25 ft split into 8 zones (upper/lower A front, B, C rear, D); calling for right of way: **red + blue allowed everywhere, white everywhere EXCEPT the rear (zone C)**, yellow anywhere but the front | fire bar = **red / white**, mounted on the front cab roof (zone A upper), so white is allowed; tail lamps stay red |
| US police practice | red / blue split bar, the halves alternating | police bar = **red (driver side) / blue** |

Real bars mix many patterns ("quad flash", "wig-wag", cycling); many run several flashes per second per head. **We do not
copy that.** The photosensitivity cap wins in VR (below).

## 2. Photosensitivity (the hard rule)

* **WCAG 2.3.1** "Three Flashes or Below Threshold": nothing flashes more than 3 times in any 1 s. A flash = a pair of opposing
  ≥ 10 % relative-luminance changes. There is a separate **red-flash** threshold (saturated red transitions). Our meter:
  `StrobeComfort.max_flashes_per_s` (stage-1105 research: `research/stage_1105_research.md`).
* The game's setting is **Settings ▸ Comfort ▸ Stage strobes** (`strobe_comfort.gd`, off / gentle / full, default full).
  The lightbars honour the SAME setting:

| mode | bar halves | OmniLight (lights walls) | metered (unit FX1–FX3, worst of 60/90 Hz, client clock at 1.35×) |
|---|---|---|---|
| off | steady on (0.8), no flashing | none | 0 flashes/s |
| gentle | 1.5 Hz soft sine, never fully dark (0.3 ↔ 1.0) | steady 0.4 | ≤ 2.5 (pattern 1.5) |
| full | 2.0 Hz hard alternate, 50 % on (J595 max) | steady 0.6 | ≤ 2.5 (pattern 2.0) |

* Every bar half goes through `StrobeComfort.Governor` with the cap ON in **every** mode (5 transitions / 1.1 s ⇒ < 2.5/s by
  construction) and on **real** time: a client's car clock can run up to 1.35× the wall (`city_skylanes._clock`), which on
  its own would turn a 2 Hz pattern into 2.7 Hz. The unit tests exactly that worst case.
* The **OmniLight never flashes** in any mode: it is the only output that can light a whole wall (a large field), and with
  red as one colour a flashing wall would also approach the red-flash rule. Only the small bar flashes.
* Mutation check (FX4): a 6 Hz hard strobe meters > 3 raw and ≤ 2.5 through the governor — the meter and the governor both bite.

## 3. Sirens

From the NIJ/OLES report *Emergency Vehicle Sirens* (NIJ Guide, NCJ 181622) [6], tables 5–8, comparing SAE J1849,
CCR Title 13 and the GSA K-specification:

| | SAE J1849 | CCR Title 13 | GSA K-spec |
|---|---|---|---|
| wail cycle rate | 10–30 cycles/min | 10–30 | 10–18 |
| yelp cycle rate | 150–250 cycles/min | 150–250 | 150–250 |
| fundamental | 650–2000 Hz, range ≥ 850 Hz | 100–2500 | 500–2000, ≥ 1 octave |
| max SPL on axis, 3 m | ≥ 118 dB(A) | ≥ 120 (Class A) | 123 wail / 122 yelp |

* Wail and yelp are **a square wave whose fundamental sweeps up and down** [6]; hi-lo alternates two fixed tones and is not
  a "siren" sound in CCR Title 13 [7]; a varying sound cycling faster than 400 cpm isn't a siren either [7].
* **Police** (`siren_police.ogg`, 13 s loop): 650 → 1500 Hz (range 850), **wail 12 cpm** × 2 (rise 2.2 s, fall 2.8 s),
  then **yelp 200 cpm** × 10 (officers switch to yelp approaching junctions). A band-limited square (odd harmonics), coloured
  like a horn driver (roll-off past ~4 kHz — a real siren speaker can't reproduce sharp edges, and it keeps the headset
  from fizzing).
* **Fire** (`siren_fire.ogg`, 9.5 s loop): a mechanical **"Q"-style** siren — a motor-driven rotor chopping air through a
  stator, pitch = rotor speed × ports [8][9]; the Federal Signal Q2B is a 12 V motor with a 14-port rotor whose clutch is
  designed for a **longer coast-down** [8]. Synthesised: wind-up 250 → 1050 Hz (exponential, ~3.5 s), 1 s hold, a 5 s
  coast-down; all harmonics (an air column, not a pure square) + air-rush noise rising with speed; level rises with pitch.
  Exact Q2B pitch figures weren't found — the 1050 Hz top is a judgement, not a spec.
* **Licence:** both are synthesised by our own script (`tools/flycars/make_sirens.py`): no third-party recording, nothing to
  clear (CREDITS notes it). A CC0 freesound recording was considered; synthesis gives a seamless loop + exact spec values.
* Both loops start and end on the same pitch with a whole number of cycles (the loop seam step is inside the normal
  sample-to-sample range: measured).

### Level + mix (vrgame-audio-voice §2, §6; acoustics.gd)

* A real siren is ~118–123 dB at 3 m — far louder than a voice (58 dB @ 1 m). Played to scale it would drown speech across
  the city. Rule: **speech > critical cues > SFX > music**. So:
  * our own curve (`FlycarFX.siren_db`, Godot's attenuation off: its `max_distance` is a straight-line cut, measured on the
    PA): **−6 dB at ≤ 10 m** (a friend's voice at 3 m plays at 0 dB), **−6 dB per doubling**, faded to silence between
    150 m and **HEAR_M = 220 m** (~6 Lumen blocks of 37.5 m: "a few blocks, not the whole city");
  * bus **Siren → SFX** (the player's SFX slider applies) with an **AudioEffectCompressor sidechained on "Voice"**
    (threshold −30 dB, ratio 8, attack 2 ms, release 500 ms): someone talking ducks the siren;
  * **Doppler on** (`DOPPLER_TRACKING_PHYSICS_STEP` on the player — the car moves in physics steps; the listener camera is
    switched to idle-step tracking the first time a siren starts — only players that opt in shift, voices/music don't);
  * the loop starts at `clock mod length`, so two players hear the same part of the cycle.
* Plays only on a call AND within HEAR_M of this client's camera; the headless server makes no player.

## 4. Lamps

* Meshy's single texture can't separate the fire car's tail lamps from its red paint, so the lamps are **small separate
  boxes** at positions ray-cast on the built `.glb` (trimesh, nose −Z): police head (±0.55, 0.35, −1.88), tail (±0.6, 0.7,
  2.36), bar on the roof at (0, 1.17, −0.2); fire head (±1.0, 1.2, −3.11), tail (±1.4, 1.2, 2.98), bar on the cab roof (0, 2.36, −2.3).
* **One MeshInstance per car** for all of them (channel per vertex in UV.x, level per channel = an instance uniform: one
  draw + its depth pass), no shadows, drawn to 300 m like the car; the call light = one OmniLight, no shadow, faded out by 110 m.
  No extra body glow (Zeke: "no need to glow").

## 5. Calls

`city_skylanes.on_call(k, t)`: a pure function of (car, shared car clock) — a 120 s slot is a call in ~35 % of slots
(hash of slot + car), so every peer agrees with nothing sent. Tests/stills: `CitySkylanes.force_call[k] = true|false`, env
`IRIS_FLYCAR_CALL=all|none`. Not done: the car doesn't change route/speed on a call (a shuttle's cars share one timing — the
same reason own speeds are later, see flycars_1110).

## Sources

1. CDC/NIOSH, summary of SAE J595 flash frequency 1–2 Hz — https://stacks.cdc.gov/view/cdc/202242/cdc_202242_DS1.pdf
2. California CCR Title 13 §813 (60–120 flashes/min, 40–60 % on) — https://regulations.justia.com/states/california/title-13/division-2/chapter-2/article-22/section-813
3. Federal Signal, *NFPA 1900: What Fire & EMS Departments Need to Know* — https://www.fedsig.com/blog/new-nfpa-1900-standard-and-implications-for-emergency-warning-lights/
4. Pierce Mfg., *Fire apparatus emergency warning lights* — https://piercemfg.com/pierce/blog/fire-apparatus-emergency-warning-lights
5. Fire Engineering, *Taking the mystery out of apparatus warning light requirements* (zones, colours) — https://emberly.fireengineering.com/?p=208287
6. NIJ, *Emergency Vehicle Sirens* (NCJ 181622), tables 5–8 — https://www.ojp.gov/pdffiles1/nij/181622.pdf
7. California CCR Title 13 §1021 definitions (wail, yelp, hi-lo, > 400 cpm) — https://www.law.cornell.edu/regulations/california/13-CCR-1021
8. Wikipedia, *Q2B* (12 V motor, 14-port rotor, clutch for longer coast-down) — https://en.wikipedia.org/wiki/Q2B
9. Civil Defence Museum, *How sirens work* (rotor/stator, pitch = speed × ports) — https://civildefencemuseum.ca/how-sirens-work
10. WCAG 2.3.1 — https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html
