# The modular building kit + the building gallery (bkit-1107)

Zeke 11-07 18:5x (docket: CITY MASTER PLAN): *make ONE building style really good, close to Aurelion's quality, as stackable
SECTIONS — a 1-storey and a 10-storey piece (23 = 2×10 + 3×1), interchangeable LOBBIES, different ROOFTOPS, interesting cuts
(a VALET/porte-cochère with PILLARS); combine them instead of building each tower from scratch.* Plus a BUILDING GALLERY that
is not part of the city, where he can see every building and help improve them (master plan v3).

## Code
- `scripts/building_kit.gd` — the kit. `BuildingKit.new(kit).build(spec, at, face) → info`; every piece is batched through a
  `city_kit.gd` instance (MultiMesh per mesh × material × cell; colliders = boxes / cylinders / convex prisms on one body).
- `scripts/building_gallery.gd` — the gallery (City-local slab centre (930, 0, 765), 480 × 170 m; the row at z 805, frontage
  toward −Z). Built by `city.gd::_gallery()` after Lumen's LOD pass (`lod_self`); `IRIS_NO_GALLERY=1` skips it,
  `IRIS_GALLERY_SPAWN=1` starts the local player at its arrival plaza.
- Tests: harness `unit/bkit_unit.gd` (K1–K10), renderbudget vantages `gallery_arrive|valet|skywalk` (in the lumen set;
  `RB_SET=gallery` alone), stills `shot.gd bkit_*` (`lumenshots.sh DIR bkit_wide_day,…`).

## Spec
```
{footprint: square|rect|chamfer|round, floors: int (shaft storeys), facade: curtain|banded|ledge,
 base: lobby|valet|arcade, roof: crown|holopad|garden|antenna|terrace,
 setbacks: [{floor (from the ground), inset (m per side)}], skywalk_floors: [floor from the ground],
 front: plaza depth (m, ≥ the base's minimum), seed, tint}
```
- Storey height FH = 4.2 m (= Aurelion's). Floors count from the ground: a base takes 3 (lobby, valet) or 2 (arcade) storeys,
  so a skywalk at floor n is at y = n·FH whatever the base, and every kit tower's floor lines agree (the facade shader draws
  floors from world height).
- The shaft: per tier, `decompose(n)` → every 10 first, then the 1s; one prism mesh per tier outline (unit height, exact x/z;
  UV.x = perimeter metres for the window bays), the instance scales it. A lit sky band tops every 10-storey section.
- Every base owns its lot: a stone plaza + the Finland sidewalk on the frontage = ROAD_W (12 m): a 7 m walking zone, a
  two-way hoverboard lane (2 × 2.5 m, dashed divider, edge lines, lit studs), a kerb.
- Signs (arcade shops, the sky pad) are holo_board.gd cards (`holobox`) — the one hologram template.

## Budgets (measured)
- One kit tower alone: ≤ 18 batched draws (max over 720 combos = 18, mean 12.3), ≤ 3 shadow casters (the shaft tiers only),
  ≤ 21 colliders. Why 18: Lumen's street vantages run 210–270 draws (renderbudget ceilings); a block of ~10 kit towers in one
  110 m cell shares its batches (same footprints ⇒ same meshes), so a kit street costs about what one tower's set does, not ×10.
- The gallery (8 different towers, every combo on show, one cell): 37 batches; VR headset view 29–50 draws, ~2–3 ms GPU.

## Sketchfab (searched first, 11-07)
"modular skyscraper", "futuristic building facade modular", "porte cochere": low-poly or realistic textured meshes (CC-BY,
3–5k tris) — none in Aurelion's style, and a textured mesh would break the batched lit-window shader (one material, day/night
`city_lights`). Built procedurally instead; nothing downloaded.
