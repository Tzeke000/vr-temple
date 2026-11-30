# Pump shotgun — source + changes (shotgun6b-1114, DK-49 / 6B)

- **Model:** "Classic Shotgun - Remington M31" by **minghau** — Sketchfab,
  https://sketchfab.com/3d-models/classic-shotgun-remington-m31-9f64764395c54cc7a67fd8a29b9dbabf — **CC BY 4.0**
  (already in the repo as `props/armory/shotgun/shotgun.glb` and credited in CREDITS.txt).
- **Changes (Iris, Blender 5.2 headless — `tools/pump_shotgun/split_pump.py`):** the one mesh cut into **Frame** + **Pump** (every
  loose part whose z-range lies inside the fore-end's span, −0.675 … −0.475 m: 541 of 4607 faces), the Pump's origin at its own
  centre so it slides along +Z by the fore-end value; hand-placed **COL_*** boxes (barrel, tube + fore-end, receiver, wrist, butt).
  Frame unchanged from the armory's (muzzle −Z at z −0.875, up +Y), so the rack's hook data still fits.
- Look check: `research/shotgun6b_1114/cut_sheet.jpg` (workbench; top = pump forward, bottom = pump back 9 cm) — `tools/pump_shotgun/look.py`.
- **Wanted (Iris to download — Sketchfab needs a login):** "Remington 870 (PBR|GR)" by tris.blend,
  https://sketchfab.com/3d-models/26e37df4c38c4e8a9da8adeb4b66bff6 (CC BY 4.0, 4.4k tris, pump known-separable) — the brief's pick;
  firearm.gd LAYOUT["pump_shotgun"] is the only place its measurements would change.
