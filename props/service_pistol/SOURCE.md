# Service pistol — source + changes (guns6b-1114, DK-49 / 6B step 1)

- **Model:** "Service Pistol" by **Mateusz Sadek** — Poly Haven, https://polyhaven.com/a/service_pistol — **CC0 1.0** (public domain).
  Staged at `/data/assets_staging/models_6b/service_pistol/` (glTF, 2K textures) by assets6b-1114.
- **Changes (Iris, Blender 5.1 headless — `tools/service_pistol/prep_parts.py` then `split_gun_mag.py`):**
  - variant **A** only (the wood-grip gun; the taped variant B dropped), the empty + loaded magazines kept;
  - decimated: frame 0.6, magazine (loaded) 0.4, slide 0.8 — the gun is ~5.1k tris drawn, the magazine ~2.7k;
  - re-rooted to LUMEN's frame: **origin = the middle of the pistol grip, muzzle along −Z, up +Y** (Godot);
  - cut into two files: `service_pistol.glb` (Frame, Slide, Hammer, Trigger, Round = the cartridge used for ejected cases) and
    `service_pistol_mag.glb` (Mag, MagEmpty — upright, origin = the magazine's centre; seated in the grip at a 12.2° rake);
  - collision = hand-placed **boxes** (`COL_*` meshes — prop.gd's collision proxies): slide, barrel, dust cover, trigger guard,
    grip (raked); magazine: one box;
  - textures ship ONCE beside the two files (service_pistol_diff.jpg 2K, _arm.jpg + _nor_gl.jpg 1K); the GLBs carry no images —
    firearm.gd builds the one material (ARM = AO/roughness/metal in R/G/B) and the gun + magazine share it.
- Measured in the prepped frame (m): muzzle (0, 0.066, −0.172); front sight top (0, 0.0827, −0.160); rear sight top (0, 0.0835, 0.010);
  slide travels along +Z; magazine seat centre (0, 0.0049, 0.002), rake 12.18°.
