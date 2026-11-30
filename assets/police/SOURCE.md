# Lumen Police emblems (d7c-look-1115)

Drawn by Iris for LUMEN (her own art, no third-party licence). Zeke picked them 2026-11-15:
- `emblem_police.png` = **B, the shield crest** — ALL police: the HQ door slot (PoliceEmblemSlot), the HQ sign, the parked police
  cars' front doors, the police hologram cards.
- `emblem_air.png` = **C, hex + wings "LPD"** — the AIR UNIT (the flying police): the hangar front + the flying police car's doors.

**ONE-FILE SWAP:** overwrite the PNG (same name, RGBA, square) — every placement reads it from `scripts/city_tallcore.gd`
`EMBLEM_POLICE` / `EMBLEM_AIR` (and `building_kit.gd` POLICE_CARDS for the holo cards) and Godot re-imports it. Guard: harness
unit/townhall_unit PH5–PH7.
