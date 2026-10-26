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
- `Mug, pint glass, wine glass, 250 ml beaker — modelled by Iris (VR IRIS), 2026-10-26, CC0 1.0.`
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
- `Water normal maps (calm, choppy) and spider-web texture — generated by Iris (VR IRIS), 2026-10-26, CC0 1.0.`
