# ASSET_SOURCES — table props + surface textures (added 2026-10-26)

Zeke asked for real props and textures to make the temple look more real: "cups, mugs, glass, beakers, plates, fruits and whatnot … water textures … ropes, punching bags, hinges, spider webs".

**Licence rule.** Everything here is free and allowed in a public repo. **No money was spent.** Every item is **CC0 1.0**: either downloaded from Poly Haven or ambientCG, or made by Iris.
- Nothing is CC-BY, CC-BY-SA or NC, so no credit is legally required. The credit lines below are a courtesy and are also listed in `../CREDITS.txt`.
- Poly Haven licence: https://polyhaven.com/license ("CC0 … use for any purpose … no need to give credit").
- ambientCG licence: https://docs.ambientcg.com/license/ (CC0 1.0).

**Why Sketchfab wasn't used.** Sketchfab's download API needs an API token, and none is configured. The Blender-MCP Sketchfab bridge was also offline because the add-on wasn't running. So nothing came from Sketchfab.

## Format conventions

- **Models:** each prop is a single mesh in one GLB, in metres.
  - Origin is the centre of the base, and +Y is up (glTF).
  - Each prop gets one convex-hull collider from `prop.gd`. No `COL_*` proxies.
  - Build script: `world_objects/kitchen_props/build_props.py` (run with `build.sh NAME`, Blender 5.2 headless, capped render slice).
- **Glass:** uses glTF `alphaMode: BLEND`.
  - Godot's importer ignores `KHR_materials_transmission`, so transmissive glass would arrive opaque.
  - Clear glass is base colour (0.92, 0.96, 0.97) with alpha 0.18 and roughness 0.04.
- **Textures:** `diff` (albedo, sRGB), `nor` (OpenGL normal, which Godot expects), `rough`, and where available `metal` and `ao`. Every map except `diff` is non-colour data.

## Props

| # | File | Source | Author | Licence | Tris | Real size after scaling | GLB |
|---|---|---|---|---|---|---|---|
| 1 | `props/mug/mug.glb` | Made by Iris: a lathe profile plus a swept handle (`build_props.py::build_mug`) | Iris | CC0 1.0 | 2,048 | Body Ø8.3 × 9.5 cm high (11.8 cm across the handle). Open top, 4.3 mm wall, 8 mm floor, real hollow handle loop | 61 KB |
| 2 | `props/pint_glass/pint_glass.glb` | Made by Iris (`build_pint_glass`) | Iris | CC0 1.0 | 1,344 | Top Ø8.6, base Ø6.0, height 15.0 cm. 2.8 mm wall, 12 mm heavy base, open | 38 KB |
| 3 | `props/wine_glass/wine_glass.glb` | Made by Iris (`build_wine_glass`) | Iris | CC0 1.0 | 2,480 | Height 21.0 cm, bowl Ø8.7 (rim Ø6.6), foot Ø7.5, stem Ø0.76. 1.2 mm bowl wall, open | 62 KB |
| 4 | `props/beaker/beaker.glb` | Made by Iris (`build_beaker`) | Iris | CC0 1.0 | 1,160 | 250 ml Griffin low-form beaker. Ø7.0 × 9.5 cm (rim bead Ø7.26; the spout at +X reaches 4.2 cm from the axis and 9.62 cm high). 1.5 mm wall, open. White graduations every 25 ml up to 250 ml on the −X side, at volume-correct heights | 42 KB |
| 5 | `props/dinner_plate/dinner_plate.glb` | Poly Haven "Tea Set 01", mesh `plate_large_circular_03`. https://polyhaven.com/a/tea_set_01 | James Ray Cock, Rico Cilliers, Jurita Burger | CC0 1.0 | 3,168 | Ø27.0 × 2.5 cm (source Ø18.75 cm, scaled ×1.44, height ×1.41) | 1.40 MB |
| 6 | `props/bowl/bowl.glb` | Poly Haven "Wooden Bowl 02". https://polyhaven.com/a/wooden_bowl_02 | Kuutti Siitonen | CC0 1.0 | 4,666 | 15.0 × 14.3 × 6.5 cm high. The hand-carved bowl is slightly oval; the source was 13.1 × 12.5 × 7.3 cm. 1k textures re-encoded at JPEG q82 | 0.69 MB |
| 7 | `props/apple/apple.glb` | Poly Haven "Food Apple 01". https://polyhaven.com/a/food_apple_01 | Oliver Harries | CC0 1.0 | 4,000 (from 7,012) | Ø7.5 × 6.6 cm high | 0.41 MB |
| 8 | `props/banana/banana.glb` | Poly Haven "Bananas", single fruit `bananas_d`. https://polyhaven.com/a/bananas | Alexander Shulha | CC0 1.0 | 3,999 (from 5,860) | 19.0 cm long (bounding box) × 11.0 cm curve depth × 3.9 cm thick | 1.48 MB |
| 9 | `props/orange/orange.glb` | Derived from Poly Haven "Food Lime 01". https://polyhaven.com/a/food_lime_01 | Oliver Harries; adapted by Iris | CC0 1.0 | 3,999 (from 8,100) | Ø7.5 × 7.1 cm high. The lime was reshaped from egg-shaped to near-spherical, and its albedo was hue-shifted green → orange (mean sRGB 231/130/28). No free CC0 orange model was found | 0.52 MB |
| 10 | `props/wine_bottle/wine_bottle.glb` | Poly Haven "Wine Bottles 01", mesh `bordeaux`. https://polyhaven.com/a/wine_bottles_01 | Rico Cilliers, Jurita Burger | CC0 1.0 | 4,799 (from 6,520) | Height 30.0 × Ø7.5 cm. Has its label, cork seal and red wine inside. The glass was changed from transmission to dark-green alpha 0.82. The paper normal map was downsized to 512² | 1.26 MB |

Download URLs for the Poly Haven 1k glTF sources. The md5 of each file and of every `include` was verified against the Poly Haven API at download time.
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/tea_set_01/tea_set_01_1k.gltf (md5 157b3a5ace1f2dfd4419789ff4180c59)
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/wooden_bowl_02/wooden_bowl_02_1k.gltf (md5 7e1269b42d3cf9e96d3a7a43784a9fc5)
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/food_apple_01/food_apple_01_1k.gltf (md5 222a8e136b40f36c1acb87a6036c1106)
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/bananas/bananas_1k.gltf (md5 b710301bd65174db1d3a6dccccb299e0)
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/food_lime_01/food_lime_01_1k.gltf (md5 1b24ddf8c097918e6e9c134c59bd852d)
- https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/wine_bottles_01/wine_bottles_01_1k.gltf (md5 56ed090c274714cccafefe08f5b9c1a8)

### Attribution lines for the props (courtesy, CC0)
- `Mug, pint glass, wine glass, 250 ml beaker — modelled by Iris (LUMEN), 2026-10-26, CC0 1.0.`
- `Dinner plate from "Tea Set 01" by James Ray Cock, Rico Cilliers, Jurita Burger, Poly Haven (polyhaven.com), CC0 1.0.`
- `Bowl: "Wooden Bowl 02" by Kuutti Siitonen, Poly Haven (polyhaven.com), CC0 1.0.`
- `Apple: "Food Apple 01" by Oliver Harries, Poly Haven (polyhaven.com), CC0 1.0.`
- `Banana from "Bananas" by Alexander Shulha, Poly Haven (polyhaven.com), CC0 1.0.`
- `Orange: adapted by Iris from "Food Lime 01" by Oliver Harries, Poly Haven (polyhaven.com), CC0 1.0.`
- `Wine bottle from "Wine Bottles 01" by Rico Cilliers, Jurita Burger, Poly Haven (polyhaven.com), CC0 1.0.`

## Textures

| File(s) | Source | Author | Licence | Resolution | Notes |
|---|---|---|---|---|---|
| `textures/water_calm/nor.png`, `height.png` | Made by Iris: Fourier synthesis on integer wave-vectors, so it tiles exactly (`world_objects/kitchen_props/gen_textures.py`) | Iris | CC0 1.0 | 1024² | Gentle wind-swell for a pond or fountain basin, RMS slope 0.10, OpenGL normal. Neither Poly Haven nor ambientCG has a water normal map |
| `textures/water_choppy/nor.png`, `height.png` | Made by Iris (same script) | Iris | CC0 1.0 | 1024² | Wind chop with folded peaky crests, RMS slope 0.30. Tile check: a 2×2 repeat shows no seams |
| `textures/rope/diff.jpg`, `nor.jpg`, `rough.jpg` | ambientCG "Rope 001". https://ambientcg.com/view?id=Rope001 (zip https://ambientcg.com/get?file=Rope001_2K-JPG.zip) | ambientCG (Lennart Demes) | CC0 1.0 | 2K | Twisted natural-fibre rope strands. The flat-black metalness map was dropped |
| `textures/leather/diff.jpg`, `nor.jpg`, `rough.jpg`, `ao.jpg` | Poly Haven "Brown Leather". https://polyhaven.com/a/brown_leather | Rob Tuytel | CC0 1.0 | 2K | For the punching bag or other upholstery |
| `textures/metal_brushed/diff.jpg`, `nor.jpg`, `rough.jpg`, `metal.jpg` | ambientCG "Metal 009" (brushed steel). https://ambientcg.com/view?id=Metal009 | ambientCG (Lennart Demes) | CC0 1.0 | 2K | For hinges and fittings |
| `textures/metal_rusty/diff.jpg`, `nor.jpg`, `rough.jpg`, `metal.jpg` | ambientCG "Metal 041 B" (rusted iron). https://ambientcg.com/view?id=Metal041B | ambientCG (Lennart Demes) | CC0 1.0 | 2K | For old hinges, chains and brackets. The metalness map marks the bare-metal areas |
| `textures/spider_web/web_albedo_alpha.png` | Made by Iris (`gen_textures.py`) | Iris | CC0 1.0 | 2048² RGBA | Orb web: 23 spokes, sagging capture spiral, hub and loose strands. White silk on transparent, so use it as an alpha-scissor or alpha-blend quad, double-sided. The only CC0 web found (OpenGameArt "Simple Spider Web", Syntaxxor) is 128² pixel-art, too small for VR |

Each texture folder has a `SOURCE.md` with the md5 and sha256 of every file.

### Attribution lines for the textures (courtesy, CC0)
- `Rope 001, Metal 009, Metal 041 B — ambientCG (ambientCG.com), CC0 1.0.`
- `Brown Leather by Rob Tuytel, Poly Haven (polyhaven.com), CC0 1.0.`
- `Water normal maps (calm, choppy) and spider-web texture — generated by Iris (LUMEN), 2026-10-26, CC0 1.0.`

## ARMORY weapons (armory-1108, Zeke 11-06/11-07: real weapons from Sketchfab for the temple armory)

**Licence rule.** Only CC0 or CC-BY models were taken (checked through the Sketchfab API at download time; no NC/ND/editorial). **CC-BY needs credit** — given here and in `../CREDITS.txt`. No money was spent (Zeke's free Sketchfab account API key).
Each model was normalised by `world_objects/armory/build_armory.sh` (Blender 5.2 headless): junk objects dropped (the shotgun file carried a second copy + a default cube), joined, turned (blades/hafts tip +Y; guns muzzle −Z, up +Y; shield face +Z), scaled to a real size, **origin = the grip** (shield: back rim centre), ≤ 15k tris, textures ≤ 1024 px re-encoded JPEG q88. The in-game names are generic (no maker trademarks on the labels).

| # | File | Section · in-game name | Source (Sketchfab title) | Author | Licence | Tris | Size (L × H × W) |
|---|---|---|---|---|---|---|---|
| 1 | `props/armory/sword/sword.glb` | MEDIEVAL · ARMING SWORD | "Lowpoly Arming Sword" https://sketchfab.com/3d-models/lowpoly-arming-sword-6d2ffe39727c46488280c74e60b9f79f | leeeck | CC BY 4.0 | 6,370 | 0.95 m (box 0.180 × 0.950 × 0.025) |
| 2 | `props/armory/dagger/dagger.glb` | MEDIEVAL · KAMA DAGGER | ""Kama" Dagger" https://sketchfab.com/3d-models/kama-dagger-f5236789a5094b8fa1d800ffdb29dfa6 | ArmsMuseum (Arms Museum) | CC0 1.0 | 5,466 | 0.50 m (box 0.036 × 0.500 × 0.022) |
| 3 | `props/armory/shield/shield.glb` | MEDIEVAL · ROUND SHIELD | "Medieval Shield" https://sketchfab.com/3d-models/medieval-shield-b98b8f64d935415aab0fe9b70074511f | CGArtem (Artem Mykhailov) | CC BY 4.0 | 4,970 | 0.70 m (box 0.700 × 0.702 × 0.154) |
| 4 | `props/armory/axe/axe.glb` | MEDIEVAL · BATTLE AXE | "Decorative Battle Axe" https://sketchfab.com/3d-models/decorative-battle-axe-97575b982f5944baa0c9062d8107a983 | ArmsMuseum (Arms Museum) | CC0 1.0 | 11,344 | 0.85 m (box 0.285 × 0.850 × 0.047) |
| 5 | `props/armory/mace/mace.glb` | MEDIEVAL · FLANGED MACE | "Medieval Steel Mace (Game Model)" https://sketchfab.com/3d-models/medieval-steel-mace-game-model-70f78341e5124b4b895dd40389d34eb9 | makivic (Michael Makivic) | CC BY 4.0 | 1,516 | 0.68 m (box 0.155 × 0.680 × 0.155) |
| 6 | `props/armory/rifle/rifle.glb` | MODERN · RIFLE | "AR-181" https://sketchfab.com/3d-models/ar-181-f32fe06215434fb2a159d29343079a1e | Frostoise | CC BY 4.0 | 4,582 | 0.85 m (box 0.064 × 0.306 × 0.850) |
| 7 | `props/armory/shotgun/shotgun.glb` | MODERN · PUMP SHOTGUN | "Classic Shotgun - Remington M31" https://sketchfab.com/3d-models/classic-shotgun-remington-m31-9f64764395c54cc7a67fd8a29b9dbabf | minghau (minghauLoh) | CC BY 4.0 | 4,607 | 1.00 m (box 0.054 × 0.181 × 1.000) |
| 8 | `props/armory/smg/smg.glb` | MODERN · SMG | "SMG-M32" https://sketchfab.com/3d-models/smg-m32-3a5f98f75e804e5888379cbe640cc883 | Frostoise | CC BY 4.0 | 4,399 | 0.62 m (box 0.039 × 0.263 × 0.620) |
| 9 | `props/armory/pistol/pistol.glb` | MODERN · PISTOL | "Colt M1911" https://sketchfab.com/3d-models/colt-m1911-26adfd631730494ab0fc80c806eada77 | FrenchBaguette (Ole Gunnar Isager) | CC BY 4.0 | 3,857 | 0.22 m (box 0.031 × 0.137 × 0.216) |
| 10 | `props/armory/revolver/revolver.glb` | MODERN · REVOLVER | "Revolver Navy Colt 1851 Silver" https://sketchfab.com/3d-models/revolver-navy-colt-1851-silver-c254bb8ee01a4d9db9e6bbdc652d6c11 | johanpindeville (Johan Pindeville) | CC BY 4.0 | 12,492 | 0.33 m (box 0.036 × 0.128 × 0.330) |
| 11 | `props/armory/railgun/railgun.glb` | FUTURISTIC · RAIL GUN (heavy arms) | "Sci-fi rifle M13-Gaus" https://sketchfab.com/3d-models/sci-fi-rifle-m13-gaus-648847589fec4ecc9b91d7cdcc9c4d84 | irons (DigitalTales) | CC BY 4.0 | 13,318 | 1.20 m (box 0.172 × 0.305 × 1.200) |
| 12 | `props/armory/heavy_cannon/heavy_cannon.glb` | FUTURISTIC · ENERGY CANNON (heavy arms) | "Railgun Energy Cannon" https://sketchfab.com/3d-models/railgun-energy-cannon-dbb2f5c1d8a04b04be51571330d3a175 | EvesStudio2008 | CC BY 4.0 | 14,550 | 1.40 m (box 0.364 × 0.599 × 1.400) |
| 13 | `props/armory/laser_pistol/laser_pistol.glb` | FUTURISTIC · LASER PISTOL (Aurelion) | "Sci-fi Pistol Game-Ready" https://sketchfab.com/3d-models/sci-fi-pistol-game-ready-1613f084d05d461ca9dd87dde66cdb3b | alihaghshenas821 (Ali haghshenas) | CC BY 4.0 | 5,358 | 0.27 m (box 0.053 × 0.193 × 0.270) |
| 14 | `props/armory/laser_rifle/laser_rifle.glb` | FUTURISTIC · LASER RIFLE (Aurelion) | "Sci Fi Assault rifle laser blaster" https://sketchfab.com/3d-models/sci-fi-assault-rifle-laser-blaster-f730872e1ee843e9a3934e9e3f6719c0 | Artem.Goyko (Artem Goyko) | CC BY 4.0 | 9,526 | 0.90 m (box 0.070 × 0.332 × 0.900) |
| 15 | `props/armory/sonic_cannon/sonic_cannon.glb` | FUTURISTIC · SONIC CANNON (Aurelion Defense Division) | made by Iris (`world_objects/armory/sonic_cannon.py`) — no fitting free model existed (searches: sonic cannon / sonic blaster / sound gun → only Sonic-the-Hedgehog fan items) | Iris | CC0 1.0 | 1,304 | 0.83 m (box 0.30 × 0.31 × 0.83) |
|    | ↳ (integ5-1108) **not loaded any more**: the armory's sonic cannon is ZEKE's SONIC-1 (`props/sonic_cannon/sonic_cannon.glb`, credits in `props/sonic_cannon/ASSETS.md`) — Zeke's lobby rule, same rack slot | | | | |
