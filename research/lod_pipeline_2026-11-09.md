# LODs for everything — the pipeline (lod-1109, VR-234, 2026-11-09)

Zeke 11-08 (worried about frame drops): *"we need to have high, med and low resolution objs for honestly EVERYTHING —
even if something is far away it's not drawing high res but just low polygon stuff until you get up close."*

Helper research + build. Measurements are from the headless audit (`harness/tools/lod_audit.gd`, the game booted as the
offline bot) and the simulated-headset render budget (`vr.sh xr renderbudget`, V100 standing in for the 3060). Guesses are
marked **HYPOTHESIS**.

## 1. What Godot 4.7 already gives (and whether we use it)

| feature | what it does | in LUMEN before this pass |
|---|---|---|
| **Import mesh LOD** (`meshes/generate_lods`, meshoptimizer) | every imported glTF mesh gets a chain of index buffers; the renderer picks one per instance by **screen-space error**, `Viewport.mesh_lod_threshold` = 1 px by default ("tuned to look perceptually lossless" — [Godot docs, Mesh LOD](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html)); `GeometryInstance3D.lod_bias` per object | ON for 96 of 121 models (all but the vehicles, which are OFF on purpose — §3). The quality governor coarsens `mesh_lod_threshold` 1 → 4 under load (`quality_governor.gd:107`) |
| **Shadow meshes** (`meshes/create_shadow_meshes`) | a welded position-only copy for the shadow passes | ON for all 121 |
| **Visibility ranges (HLOD)** | `visibility_range_begin/end` + margin + fade; distance is camera → AABB centre; fade *Self* = transparent during the fade | Lumen's kit batches (220 / 400 / 480 m), the skyline stand-in (perf-1105), cars' near/far swap, flycars `_far`, trees' impostor level, holo boards, ~1,000 nodes in all |
| **Occlusion culling** | CPU raster of occluders | real cities + Aurelion/the skyline stand-in (city1-1107) |
| **MultiMesh** | one draw for many; **culled and LOD-picked as ONE AABB** (docs: "all instances … share the same LOD level") | city kits, motes, spleef tiles |
| **ImporterMesh.generate_lods() at runtime** | the importer's exact algorithm, callable on any mesh in a running game; meshoptimizer is built into release templates (`modules/meshoptimizer/config.py`: "on release by default … a lot of users like to do procedural stuff") | **not used** — every code-built mesh had no LODs |

XR: LOD selection is screen-space, so FOV and resolution are accounted for. How Godot picks the error for a **stereo**
(multiview) view isn't covered in the docs page; **HYPOTHESIS:** it uses the combined camera the culling uses, so it should
behave like a slightly wider mono view. Not measured here.

## 2. The audit (before this pass)

`godot --headless --path project -s harness/tools/lod_audit.gd -- --bot --ctl-port=7899` → JSON;
`python3 -I harness/tools/lod_report.py AFTER.json BEFORE.json` → tables. "far cost" = the triangles a thing still sends at
300 m (0 if a visibility range ends before then, its coarsest LOD's tris otherwise, ×2 if it casts shadows).

What auto-LOD did **not** cover:
1. **Code-built meshes** — 765 MeshInstance3Ds with a PrimitiveMesh / ArrayMesh and no range, **80 of them ≥ 1,000 tris**
   (a default `SphereMesh` is 64×32 = 4,224 tris; `TorusMesh`, `CylinderMesh` caps…): the physics playground's balls and
   rails, the crash-test dummy, the shooting range, force fields, PA system, Iris's own body parts, the avatar room's plinths.
   Drawn at full resolution from anywhere, shadows included.
2. **Imported Meshy props that the importer could NOT simplify** — `generate_lods=true` but 0 or 1 levels: `dock_xl`
   15,093 tris / 0 LODs, `dock_large` 13,604 / 0, `sonic_cannon` 10,186 / 0, `hanging_lantern` 8,000 / 0, `shield`,
   `chest`, `robot_arm` (75 % at its coarsest), the brazier / torch / headphones family stuck at one 50 % level. **Why
   (from the 4.7.2 source, `importer_mesh.cpp`):** the importer merges vertices only when position AND UV AND normal match,
   then simplifies with `SIMPLIFY_LOCK_BORDER`. Meshy's auto-unwrap (`output_unwrapped`) cuts the surface into many UV
   islands, so every island edge is a locked border, and it stops at the first level that isn't < 75 % of the previous one.
3. **Avatars / VRMs** (skinned) — the bee warrior 25k tris on display in the avatar room; far-avatar LOD is VR-16.
4. **CSG** — none of significant size in the world (the audit found no heavy CSG root).

Full tables: §6.

## 3. What was built

### 3.1 `project/scripts/lod_kit.gd` — the runtime half (hooked in `world.gd` `_ready`, every client; not on the dedicated server)
Watches `SceneTree.node_added` under the World (like `far_layer.gd`), so it covers what spawns later. A deferred queue,
≤ 2 ms per frame. Two rules:
1. **Code mesh ≥ 1,000 tris → engine LOD chain.** An ArrayMesh "twin" built with `ImporterMesh.generate_lods(60°)` —
   the importer's own path, so the levels switch by the same 1 px screen-space error (visually lossless by design).
   Twins are cached: identical primitives (class + every stored property) share one. If the original changes later (a
   script animating a radius, an ArrayMesh re-filled) its `changed` signal puts the original back. Skipped: skinned,
   blend shapes, custom channels, `ARRAY_FLAG_USE_DYNAMIC_UPDATE`, anything under a Skeleton3D / XROrigin3D, group or meta
   `lod_keep`. A 64×32 sphere gets 9 levels.
2. **Small thing (< 8 m) with no range → far range `size × 300`** (25 … 1,000 m), 10 % hysteresis, no fade (no transparent
   pass). It leaves the view when it's ~0.19° wide ≈ 3–5 px on a 14–25 px/° headset, and it leaves the **shadow** passes
   with it. This is the "low" level for the Meshy props of §2.2 that can't be simplified, and the cheapest one: it also
   saves the **draw call**, which LODs never do.
3. **Rule 1b — imported meshes the importer couldn't simplify** (≥ 2,000 tris, ≤ 1 level): `generate_lods` on a copy of
   each surface WITHOUT the UV/tangent arrays (that welds the UV seams), whose index buffers come back remapped to the
   ORIGINAL vertex buffer (`importer_mesh.cpp`: "remap the LOD indices back to the original vertex array"), attached to the
   full arrays with `ArrayMesh.add_surface_from_arrays(…, lods)`, after the importer's own levels and at ≥ 3× their error
   (`SEAM_BIAS`): a seam vertex takes one island's UV in those far levels. dock_xl 15,093 → 7,543 → 5,453; torch
   3,999 (importer's 50 %) → 1,997 → 995 → 507; lantern 8,000 → 5,036; robot arm base 2,116 → … → 188. 0–41 ms per mesh.
Code meshes on a RigidBody3D prop are left as they are (shards.gd fractures a prop by mesh class — PrimitiveMeshes are
skipped); props still get rule 2's range. `IRIS_NO_LOD_KIT=1` = A/B off.

### 3.2 Importer settings — `harness/tools/lod_import.py [PROJECT] [--fix]`
Every .glb/.gltf: `generate_lods=true` + `create_shadow_meshes=true`, the vehicles exempt (Zeke 11-04: auto-LOD on the
cars was half of "not rendered at all"; they have hand-made near (`city_cars/hd/`, ≤ 36 m) / far tiers, flycars `_far`).
Today: 110 imports, 0 non-compliant — nothing to change.

### 3.3 The gate — `harness/unit/lod_unit.gd` (in `vr.sh unit`, ~80 s)
L1 import gate (+ every vehicle has its other tier) · L2/L3 the kit's rules on synthetic meshes · **L4 the world booted
headless: every geometry ≥ 2,000 tris per instance has LODs or a range** (allow-list with reasons: the skinned bee warrior,
VR-16). With `IRIS_NO_LOD_KIT=1` L4 fails with 75 offenders; with the kit, 0.

## 4. Before / after
Audit (headless, §6): far cost 1,559,939 → 448,113 tris; geometry ≥ 2,000 tris with neither LODs nor a range 76 → 1
(the allow-listed skinned bee warrior, VR-16); 176 meshes lodded by the kit (78 unique twins); +955 far ranges.

Stills A/B (kit on vs `IRIS_NO_LOD_KIT=1`, same cameras, desktop renderer on the V100, `harness/run/lod/shots.sh`):
near the yard 0.165 % of pixels changed vs a 0.122 % noise floor (two identical kit-off runs), mid (45 m) 1.56 % vs 1.40 %
(grass tufts animate), far (200 m) 1 px, a Lumen street 0.013 %. The near excess (308 px) is scattered round animated
things (the crystal, motes, the gun's lights); no object missing by eye. Downscaled sheets: `harness/run/lod/stills_900/`.

### 4.1 Render budget — `vr.sh xr renderbudget` (simulated headset on the V100, 3 repeats, all 25 vantages + the swing)
Before = main 2b81d1f (lane 2), after = this branch with the kit as of rule 1b — booted 06:13, before bc8922b (the prop exclusion) (lane 3), run in PARALLEL 06:12–06:33
on a box that was NOT quiet (a regress in lane 1): **draw/prim counts are load-independent; the GPU ms column is
load-suspect and V100-relative — not a result.** Draw columns = worst repeat (what the ceilings judge), prims = mean.

| vantage | draws col+sh worst (ceil) before → after | shadow worst (ceil) before → after | prims vis mean before → after | prims shadow mean before → after | GPU ms mean before → after |
|---|---|---|---|---|---|
| temple_centre_n | 354.5 → **354.8** (360) | 156.8 → **157.1** (180) | 319,962 → 305,172 | 206,587 → 193,125 | 4.1 → 4.1 |
| temple_centre_s | 692.6 → **672.9** (740) | 133.0 → **132.4** (150) | 560,243 → 420,484 | 160,518 → 160,104 | 4.3 → 4.4 |
| temple_spawn | 579.6 → **578.7** (640) | 254.0 → **254.0** (300) | 405,493 → 345,909 | 203,958 → 180,698 | 4.1 → 4.3 |
| table | 599.8 → **598.8** (720) | 256.0 → **256.0** (320) | 413,690 → 355,591 | 198,858 → 175,594 | 4.4 → 4.4 |
| mirror_off | 347.0 → **347.0** (410) | 130.0 → **130.0** (150) | 275,685 → 263,495 | 165,485 → 165,485 | 2.8 → 3.0 |
| lumen_avenue | 239.2 → **242.3** (270) | 46.0 → **46.0** (60) | 256,354 → 233,854 | 23,426 → 23,426 | 2.4 → 2.4 |
| lumen_north_street | 206.9 → **205.9** (210) | 47.0 → **45.9** (60) | 491,958 → 487,580 | 124,514 → 124,408 | 2.8 → 2.8 |
| lumen_high_back | 269.5 → **269.9** (360) | 10.0 → **10.0** (20) | 385,047 → 370,214 | 19,370 → 19,369 | 2.7 → 2.6 |
| lumen_tower_roof | 677.0 → **677.1** (760) | 111.0 → **111.0** (110) | 111,957 → 112,046 | 51,614 → 51,614 | 2.3 → 2.3 |
| lumen_tower_lobby | 274.1 → **274.6** (320) | 77.6 → **77.6** (110) | 425,664 → 466,917 | 170,288 → 170,289 | 3.0 → 3.1 |
| lumen_tower_gallery | 250.8 → **254.8** (260) | 78.4 → **77.6** (125) | 492,706 → 494,264 | 156,811 → 156,956 | 3.1 → 3.0 |
| lumen_tower_glass | 27.3 → **27.0** (40) | 6.0 → **6.0** (10) | 179,749 → 159,585 | 18,722 → 18,722 | 2.9 → 3.0 |
| lumen_tower_far | 233.3 → **227.2** (280) | 74.3 → **72.0** (90) | 309,224 → 332,884 | 122,178 → 122,129 | 2.5 → 2.5 |
| lumen_river_bank | 39.0 → **37.0** (50) | 14.0 → **14.0** (20) | 42,399 → 11,242 | 20,882 → 20,882 | 2.0 → 2.0 |
| lumen_spleef_deck | 107.1 → **106.0** (170) | 13.0 → **13.0** (20) | 291,356 → 274,239 | 19,706 → 19,706 | 2.6 → 2.5 |
| lumen_spleef_floor | 101.9 → **101.9** (110) | 33.9 → **33.9** (40) | 243,472 → 157,424 | 22,257 → 22,257 | 2.2 → 2.2 |
| lumen_spleef_top | 129.4 → **130.1** (170) | 6.0 → **6.0** (10) | 299,279 → 294,811 | 19,502 → 19,502 | 2.3 → 2.3 |
| lumen_spleef_lobby | 123.3 → **123.3** (160) | 65.0 → **65.0** (90) | 162,756 → 164,393 | 27,921 → 27,338 | 2.6 → 2.3 |
| gallery_arrive | 40.0 → **40.9** (50) | 12.0 → **12.0** (20) | 50,505 → 50,524 | 21,914 → 21,914 | 2.0 → 1.9 |
| gallery_valet | 31.9 → **31.9** (40) | 8.0 → **8.0** (10) | 47,794 → 47,795 | 19,592 → 19,592 | 1.9 → 1.9 |
| gallery_skywalk | 52.0 → **52.0** (60) | 12.0 → **12.0** (20) | 52,181 → 52,181 | 21,872 → 21,872 | 2.4 → 2.4 |
| nyc_street_side | 202.9 → **203.6** (240) | 92.6 → **92.6** (120) | 175,599 → 176,665 | 74,167 → 74,167 | 2.8 → 2.9 |
| nyc_street_avenue | 196.1 → **197.0** (230) | 75.0 → **75.0** (90) | 91,590 → 91,492 | 54,480 → 54,479 | 2.5 → 2.4 |
| nyc_subway_platform | 83.3 → **91.7** (90) | 2.0 → **2.0** (10) | 50,293 → 62,234 | 18,326 → 18,326 | 2.2 → 2.2 |
| nyc_subway_across | 38.6 → **40.9** (40) | 2.0 → **2.0** (10) | 36,087 → 35,677 | 18,326 → 18,326 | 2.0 → 2.1 |
swing before: worst 310 mean 174 step 157 frames 538 ser3 mean 3
swing before: worst 310 mean 173 step 158 frames 539 ser3 mean 3
swing before: worst 324 mean 170 step 92 frames 538 ser3 mean 3
swing after: worst 320 mean 174 step 158 frames 539 ser3 mean 3
swing after: worst 338 mean 175 step 98 frames 538 ser3 mean 3
swing after: worst 336 mean 171 step 158 frames 539 ser3 mean 3

**Read honestly:**
- **Triangles went down where the code-built / Meshy geometry is:** temple_centre_s colour prims −25 % (560 k → 420 k),
  temple_spawn −15 %, table −14 %, temple shadow prims −6…−12 %, river bank −73 %, spleef floor −35 %.
- **Draw calls barely moved** (temple_centre_s −20, lumen_tower_far −6, the rest ±3). That is expected: mesh LODs cut
  triangles, never draws; the far ranges only drop draws for small things far away, and the city vantages' small things
  were already ranged or batched. **RB3 (roof shadow 111 vs 110) is identical before and after** — the 3rd repeat spikes to
  677 total / 111 shadow in BOTH runs, so it isn't the LOD question at all (HYPOTHESIS: a moving show caster, as the
  quarantine note says). **This pass does not bring RB3 back under.**
- **New reds in the after run, judged against the before run's own spread:** nyc_subway_platform 91.7 (ceil 90) /
  nyc_subway_across 41.0 (ceil 40): per repeat before 83 / 62 / 51 and after 86 / 92 / 51 — the same vantage swings 40
  draws between repeats in BOTH trees (a train in view or not: prims move with the draws), the empty repeat is
  identical (51.0 / 51.0). HYPOTHESIS: train timing, not the kit. Swing worst: before 310 / 310 / 324, after 320 / 338 /
  336, means identical (174 / 173 / 170 vs 174 / 175 / 171). n = 3 can't separate that — see §4.2.

### 4.2 Second pair (06:35–06:51, RB_SET=nyc,lumen, 3 repeats + the swing; after = the FINAL code incl. bc8922b)
| | before (main) | after (lod-1109) |
|---|---|---|
| verdict | ✗ 4/5 — RB2 lumen_north_street 210.01 > 210 | **✓ 5/5** |
| swing worst per repeat (ceil 330) | 327 / 321 / 308 | 326 / 317 / 311 |
| swing mean draws | 174 / 173 / 173 | 176 / 174 / 175 |
| lumen_tower_roof shadow per repeat (ceil 110) | 86 / 88 / 95 | 86 / 88 / 94 |
| nyc_subway_platform total per repeat (ceil 90) | 60 / 86 / 51 | 81 / 85 / 51 |
| lumen_north_street total per repeat (ceil 210) | 210.0 / 200.9 / 197.6 | 206.0 / 202.3 / 197.8 |

**Over both pairs (6 repeats per tree):** swing worst before 310, 310, 324, 327, 321, 308 · after 320, 338, 336, 326, 317, 311;
roof shadow worst before 111 / 95, after 111 / 94. The kit does not move draws on these paths; RB3/RB4 pass or fail on the
same intermittent spikes in both trees. **RB3/RB4 are NOT fixed by this pass and their ceilings were not touched.** The
first pair's subway reds didn't reproduce (after: 81 / 85 / 51, under 90). HYPOTHESIS (unchanged): RB3 = a moving show
caster on the roof; RB4 = which batches pop near the swing's worst frame. Those need RB_ATTR / a per-frame trace, not LODs.

### 4.3 What to measure on the tower (real GPU — not done by me; needs trusted ssh + Zeke's OK, never while he plays)
A/B the SAME export with the env var only, so nothing else moves: `IRIS_NO_LOD_KIT=1` (kit off) vs unset (kit on).
1. **SteamVR frame timing** (app GPU ms, reprojection %) at: the temple spawn, the temple centre looking S (the yard: playground,
   sonic station, avatar room), the shooting range, Lumen avenue, the Lumen Tower roof with the show on, and one web-swing
   down the avenue. 30 s each, kit on vs off, mirror OFF, auto quality OFF (same protocol as xr/renderbudget).
2. **Expected:** small wins (est. 0–0.5 ms) at the temple/yard — the kit cuts triangles (prims) and far small-prop draws;
   Lumen/roof ~unchanged (the city kit already ranged/batched everything there). If the 3060 is not vertex-bound, the LOD
   half will show ~0 ms: that is a real result, not a failure — the draw-call half (ranges) is what can move ms there.
3. **Look for:** popping of small props at ~size×300 m (a 0.3 m prop leaves at 90 m); texture streaks on Meshy props
   (dock / lantern / torch / robot arm) at mid distance from the seam-welded levels — those levels switch ≥3× later than
   their geometric error says, but only an eye in the headset can judge streaks. If seen: set `SEAM_BIAS` higher in
   scripts/lod_kit.gd (or 0-out rule 1b) — no other change needed.
4. **Boot cost:** the kit's queue is ≤2 ms/frame; the twin builds total ~1–2 s of CPU across the first seconds (78 twins,
   0–41 ms each on the server CPU). Check the client debug panel (F9) for a hitch right after the world fades in.


## 5. Open / next
- **Seam-welded levels (rule 1b) need an eye in the headset** for texture streaks at mid distance; they switch ≥ 3× later
  than their geometric error (`SEAM_BIAS`). Not all Meshy meshes gain: `sonic_cannon` (10k) still simplifies < 25 %.
- **Motes**: one 320-instance MultiMesh of 168-tri spheres (54k tris) drawn everywhere — a MultiMesh's LOD is picked from
  its whole AABB (around the player ⇒ always LOD0). **DONE 11-09 (Zeke: "yes go for it")**: a 20-tri ICOSAHEDRON
  (6,400 tris total, −47,360). The 8-tri octahedron was built first and rejected on stills: at 0.35 m and 1.2 m it reads as a
  diamond; the icosahedron reads as a round ball like the old sphere (sheets: `harness/run/lod/motes/sheets/`). Same-code A/B
  (IRIS_OLD_MOTES=1) on xr/renderbudget temple: visible prims −51k at every vantage with the octahedron, draws identical.
  `IRIS_MOTE_SHAPE=oct|ico` / `IRIS_OLD_MOTES=1` for A/B; lod_unit L5 guards ≤ 20 tris per mote.
- **Far avatars** = VR-16.
- **Draws, not triangles, are what RB3/RB4 measure.** LODs cut prims; only ranges/merging cut draws. See §4.
- **Streaming by distance** (VR-234's other half): real cities already stream (destinations.gd); Lumen has the skyline
  stand-in. Not touched here.
- **Tower:** what to measure on the real GPU — §4.

## 6. Audit tables
Generated by `lod_report.py` (after = this branch with the kit incl. rule 1b; before = main 2b81d1f's tree, same boot).

## Assets (.glb/.gltf) — worst first

| asset | tris LOD0 | LOD levels (min over meshes) | coarsest % | generate_lods |
|---|---:|---:|---:|---|
| assets/iris_eye_body.glb | 70,716 | 0 | 25 % | true |
| props/spartan_helmet/helmet.glb | 64,318 | 6 | 7 % | true |
| props/city_cars/hd/sports.glb | 60,000 | 0 | 100 % | false |
| props/city_cars/hd/police_suv.glb | 59,998 | 0 | 100 % | false |
| props/gyroscope/gyroscope.glb | 44,859 | 1 | 32 % | true |
| props/robot_arm/robot_arm.glb | 32,322 | 0 | 75 % | true |
| props/city_cars/hd/charger.glb | 31,382 | 0 | 100 % | false |
| avatars/bee_warrior/bee_warrior.glb | 30,731 | 0 | 70 % | true |
| props/chest/chest.glb | 15,874 | 0 | 39 % | true |
| props/city_cars/hd/boxtruck.glb | 15,846 | 0 | 100 % | false |
| props/water_fountain/water_fountain.glb | 15,228 | 1 | 63 % | true |
| props/cells/dock_xl.glb | 15,093 | 0 | 100 % | true |
| props/armory/heavy_cannon/heavy_cannon.glb | 14,550 | 4 | 10 % | true |
| props/flycars/airspeeder.glb | 13,720 | 0 | 100 % | false |
| props/flycars/raven.glb | 13,720 | 0 | 100 % | false |
| props/flycars/atra.glb | 13,719 | 0 | 100 % | false |
| props/flycars/davis.glb | 13,719 | 0 | 100 % | false |
| props/flycars/skyliner.glb | 13,719 | 0 | 100 % | false |
| props/cells/dock_large.glb | 13,604 | 0 | 100 % | true |
| props/subway_train/car.glb | 13,549 | 0 | 40 % | true |

## World totals (headless bot boot; far cost = tris still sent at 300 m, ×2 if it casts shadows)

| |  before | after |
|---|---:|---:|
| geometry | 2,116 | 2,116 |
| tris_near | 2,933,123 | 2,933,123 |
| far_cost | 1,559,939 | 448,113 |
| heavy_unlodded | 76 | 1 |
| code_meshes_lodded | 0 | 176 |
| ranged | 1,043 | 1,998 |

## World — cost if seen far, by owner (top 20)

| owner | source | mesh | far level | n | tris near | far cost |
|---|---|---|---|---:|---:|---:|
| World/City/BigCity | code | BoxMesh | range | 276 | 59,832 | 69,924 |
| World/Motes | code | SphereMesh | — | 1 | 53,760 | 53,760 |
| World/AvatarRoom/@ | code | CylinderMesh | range | 26 | 19,968 | 39,936 |
| World/AvatarRoom/@ | imported | ArrayMesh | LOD | 1 | 25,107 | 32,374 |
| World/City/SpleefArena | code | BoxMesh | range | 15 | 30,888 | 30,720 |
| World/City/BuildingGallery | code | CylinderMesh | range | 4 | 25,680 | 25,680 |
| World/PhysicsPlayground/SonicStation | imported | ArrayMesh | range | 1 | 10,186 | 20,372 |
| World/@ | code | CylinderMesh | — | 33 | 9,984 | 19,968 |
| World/City/BuildingGallery | code | BoxMesh | range | 6 | 14,088 | 14,088 |
| World/AvatarRoom/@ | scene | ArrayMesh | LOD | 21 | 181,290 | 13,914 |
| World/City/LumenTower | code | CylinderMesh | range | 34 | 36,864 | 12,288 |
| World/City/BigCity | code | BoxMesh | — | 15 | 11,472 | 11,664 |
| World/AvatarRoom/@ | imported | ArrayMesh | — | 1 | 5,624 | 11,248 |
| World/City/BuildingGallery | code | ArrayMesh | range | 27 | 5,655 | 8,523 |
| World/ForceFields/@ | code | CylinderMesh | range | 5 | 3,712 | 7,424 |
| World/City/BigCity | code | CylinderMesh | range | 45 | 49,296 | 6,384 |
| World/City/BigCity | code | ArrayMesh | range | 22 | 3,108 | 6,000 |
| World/PlayCorner/@ | imported | ArrayMesh | LOD | 6 | 15,562 | 5,990 |
| World/RobotArm/@ | code | ArrayMesh | LOD | 3 | 20,783 | 5,792 |
| World/City/LumenTower | code | ArrayMesh | range | 54 | 11,536 | 5,232 |

lod_kit stats: {'lodded': 178, 'ranged': 960, 'reverted': 0, 'skipped': 53, 'twins': 78}

