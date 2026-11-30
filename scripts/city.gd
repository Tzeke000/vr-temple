extends Node3D
## THE CITY (Zeke 10-25: "a mini city with tall skyscrapers / an obstacle course" to web-swing through). North of the
## temple yard: walk out the north side of the courtyard (the ground runs on), or step through the CITY GATE in the north
## yard. Built for VR frame rates: ALL the towers are ONE MultiMesh (one draw call + one shadow pass) with a window
## shader (lit windows from world position — no textures), collision = one StaticBody with a box per tower.
## Local frame: +Z toward the temple. A central AVENUE (x ≈ 0) runs −Z between two walls of skyscrapers (the swing
## canyon) with SKY BRIDGES over it (anchors straight overhead); cross streets every block. The near row is low so the
## skyline steps up from the temple. Everything stays inside the net's pose limit (PosePack.MAX_RANGE) — asserted below.
## THE BIG CITY (Zeke 10-29: "about 8× bigger", varied shapes, cranes, a train) grows round this core: city_big.gd.
## THE COURSE: glowing rings down the avenue then east along a cross street. Fly through ring 1 to start the clock,
## the rings in order (the next one glows), the last one stops it. Each player times themself; best times on the board.

const WinKit := preload("res://scripts/city_kit.gd")
const SidewalkKit := preload("res://scripts/kit/sidewalk_kit.gd")   ## (d7c-street-1115) the finished sidewalk's two pieces   ## (flicker-1112) WIN_AA: the anti-aliased window helpers
const BLOCK_X := [-56.25, -18.75, 18.75, 56.25]
const BLOCK_Z := [52.0, 15.0, -22.0, -59.0]
const BLOCK_HALF := 12.0
const AVENUE_HALF := 6.75
const STREET_Z := [33.5, -3.5, -40.5]                   ## cross-street centres between the rows
const SKY_BRIDGES := [[28.0, 34.0], [-16.0, 40.0], [-52.0, 30.0]]    ## [z, height] over the avenue
const RINGS := [Vector3(0, 2.6, 70), Vector3(2, 12, 45), Vector3(-3, 19, 24), Vector3(3, 9, 4), Vector3(0, 22, -12),
	Vector3(-3, 13, -30), Vector3(0, 9, -40.5), Vector3(16, 16, -40.5), Vector3(37.5, 11, -40.5), Vector3(60, 15, -40.5)]
const RING_R := 3.0
const GATE_LOCAL := Vector3(-14, 0, 78)                 ## the gate home (city plaza, by the yard edge)
const ARRIVE_LOCAL := Vector3(0, 0, 74)                 ## where the temple's gate drops you (facing the avenue)
const TEMPLE_GATE := TempleSite.AT + Vector3(0, 0, -44)  ## world: the gate in the temple's north yard
const TEMPLE_ARRIVE := TempleSite.AT + Vector3(0, 0, -38)  ## world: where coming home drops you (facing the temple)
const SEED := 1025

var towers: Array = []                                  ## [{c: Vector3 (world centre of the base), s: Vector3 size}]
var sidewalk_pieces := {}                               ## (d7c-street-1115) {straight, corner, blocks, half, top} — the finished band (tests)
var holo_places: Array = []                             ## (holofix-1107) the "city"-anchored holograms (holo_places.gd: the rooftop ad)
var rings: Array = []                                   ## [{node, mat, area}]
var _next := 0
var _t0 := -1.0
var best := {}                                          ## name -> seconds (local, user://course.cfg)
var last_time := -1.0
var _board: Label3D
var _clock: Label3D
var _mats := {}

func _ready() -> void:
	_mats.ground = _mat(Color(0.16, 0.16, 0.17), 0.95)
	_mats.walk = _mat(Color(0.42, 0.41, 0.4), 0.9)
	_mats.bridge = _mat(Color(0.3, 0.32, 0.36), 0.5, 0.4)
	_ground()
	_build_towers()
	holo_places = load("res://scripts/holo_places.gd").spawn("city", self, Vector3.ZERO, towers)   # (holofix-1107) rooftop holograms (data)
	_downtown()
	_big_city.call_deferred()
	_sky_bridges()
	_course()
	_gates()
	_load_best()
	_refresh_board()
	_car.call_deferred()

func _mat(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; return m

func _box(size: Vector3, at: Vector3, m: Material, solid := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b
	mi.position = at; mi.material_override = m; add_child(mi)
	if solid: Solid.box(mi)
	else: Solid.decor(mi)
	return mi

# ---------------------------------------------------------------- ground: asphalt + sidewalk blocks + lane marks
func _ground() -> void:
	# 2 cm under the yard's top so the overlap at the courtyard edge never z-fights; walking across is seamless
	# (runs on under the courtyard's curved edge so there's never a gap between the two)
	var g := _box(Vector3(176, 0.2, 200), Vector3(0, -0.14, 22.0), _mats.ground)
	(g.get_child(0) as StaticBody3D).set_meta("surface", "asphalt")   # (DK-96) the street ground is asphalt
	# sidewalks round every block: ONE MultiMesh (one draw call) + one body with a box each
	var walk := MultiMesh.new(); walk.transform_format = MultiMesh.TRANSFORM_3D; walk.mesh = BoxMesh.new()
	walk.instance_count = BLOCK_X.size() * BLOCK_Z.size()
	var wsb := StaticBody3D.new(); wsb.name = "Sidewalks"; wsb.set_meta("surface", "concrete"); add_child(wsb)
	var wsz := Vector3(BLOCK_HALF * 2 + 1.5, 0.14, BLOCK_HALF * 2 + 1.5); var k := 0
	# (d7c-street-1115, Zeke VR 11-14 22:53: the entrance's sidewalks were "the old unfinished ones") the FINISHED band round every
	# block = SidewalkKit's two pieces (a straight + a corner, 2 MultiMeshes for the whole core); the plain slab now draws only
	# INSIDE the band (under the towers) so nothing is coplanar; the colliders are the full slabs as before. IRIS_OLD_WALKS=1 = A/B.
	var finished := OS.get_environment("IRIS_OLD_WALKS") != "1"
	var inner := wsz - Vector3(2.0 * SidewalkKit.BAND - 0.1, 0.0, 2.0 * SidewalkKit.BAND - 0.1) if finished else wsz
	var pieces := {"straight": [], "corner": []}
	for bx in BLOCK_X:
		for bz in BLOCK_Z:
			walk.set_instance_transform(k, Transform3D(Basis.from_scale(inner), Vector3(bx, 0.03, bz))); k += 1
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = wsz; cs.shape = bs; cs.position = Vector3(bx, 0.03, bz); wsb.add_child(cs)
			if finished:
				var pb: Dictionary = SidewalkKit.block(Vector2(bx, bz), wsz.x * 0.5, wsz.z * 0.5, 0.03 + wsz.y * 0.5 + SidewalkKit.LIFT)
				pieces.straight.append_array(pb.straight); pieces.corner.append_array(pb.corner)
	var wmi := MultiMeshInstance3D.new(); wmi.multimesh = walk; wmi.material_override = _mats.walk; add_child(wmi); Solid.decor(wmi)
	if finished:
		for pc in ["straight", "corner"]:
			var smi := SidewalkKit.multimesh(pc, pieces[pc], "SidewalkFinished_" + pc); add_child(smi); Solid.decor(smi)
	sidewalk_pieces = {"straight": pieces.straight.size(), "corner": pieces.corner.size(), "blocks": BLOCK_X.size() * BLOCK_Z.size(), "half": wsz.x * 0.5, "top": 0.03 + wsz.y * 0.5}
	_roads()

## THE STREETS (roads-1107, Zeke 11-06 "make the roads look realistic"): real American markings as painted road PIECES
## over the street gaps — the core + the Heights grid, ONE MultiMesh (one draw, no shadows): city_roads.gd / kit/road_paint.gd.
## (Replaced the three plain yellow strips.) Visual only: the slab + sidewalk colliders above are the ground.
var roads := {}                                         ## {node, pieces, junctions, counts} (tests)
func _roads() -> void:
	roads = load("res://scripts/city_roads.gd").build(OS.get_environment("IRIS_NO_BIG_CITY") != "1")
	add_child(roads.node); Solid.decor(roads.node)

# ---------------------------------------------------------------- the towers (one MultiMesh)
func _build_towers() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = SEED
	for bx in BLOCK_X:
		for bz in BLOCK_Z:
			var inner: bool = abs(bx) < 30.0                     # the two columns lining the avenue
			var near: bool = bz > 40.0                           # the first row (toward the temple) stays low
			if inner and not near:                               # canyon walls: one full-block skyscraper each
				_tower(rng, Vector3(bx, 0, bz), Vector2(BLOCK_HALF * 2, BLOCK_HALF * 2) - Vector2(rng.randf_range(0, 3), rng.randf_range(0, 3)), rng.randf_range(52.0, 88.0))
				continue
			var lots := [[-6.0, -6.0], [6.0, -6.0], [-6.0, 6.0], [6.0, 6.0]]
			if rng.randf() < 0.35:                               # sometimes one wide tower
				_tower(rng, Vector3(bx, 0, bz), Vector2(rng.randf_range(16, 22), rng.randf_range(16, 22)), rng.randf_range(14, 26) if near else rng.randf_range(24, 44))
				continue
			for l in lots:
				if rng.randf() < 0.15: continue                  # an empty lot here and there
				var h: float = rng.randf_range(8, 18) if near else rng.randf_range(14, 40)
				_tower(rng, Vector3(bx + l[0], 0, bz + l[1]), Vector2(rng.randf_range(8, 10.5), rng.randf_range(8, 10.5)), h)
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = BoxMesh.new(); mm.instance_count = towers.size()
	var sb := StaticBody3D.new(); sb.name = "Towers"; sb.set_meta("surface", "concrete"); sb.set_meta("city", true); add_child(sb)
	for i in towers.size():
		var t: Dictionary = towers[i]
		var c: Vector3 = t.c + Vector3(0, t.s.y * 0.5, 0)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(t.s), c))
		mm.set_instance_color(i, t.col)
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = t.s; cs.shape = bs; cs.position = c; sb.add_child(cs)
	var mmi := MultiMeshInstance3D.new(); mmi.name = "TowerMeshes"; mmi.multimesh = mm
	mmi.material_override = _window_material(); add_child(mmi); Solid.decor(mmi)

## DOWNTOWN (10-29): slim skyscrapers + narrow alleys + tunnels east of the grid (city_downtown.gd); its towers join
## `towers` (aim assist, the pose-limit check) after the main MultiMesh is built
var downtown: Node3D
func _downtown() -> void:
	downtown = Node3D.new(); downtown.set_script(load("res://scripts/city_downtown.gd")); add_child(downtown)
	downtown.build(_window_material())
	towers.append_array(downtown.towers)

## THE BIG CITY (10-29): every district round the core (city_big.gd); its towers join `towers` too. Built (deferred)
## AFTER the rest of the world: its ~40 bodies made first shifted every later prop's Jolt body id → the solver's contact
## order → the table glasses settled 2 cm apart and fullbreak's slam hit a neighbour (10-29 regress, A/B 7/10 vs 10/10)
## (bootchunks-1106) A PLAYER (world.gd's loading cover is up) builds it in FRAME-SIZED chunks once the world is built: it waits for
## world_built (the bots' order: world, player, big city), loads its scripts one per frame (city_big.gd + its preloads were ONE
## ~200 ms compile), then city_big.gd yields a frame between chunks (spread). The cover lifts only when big.built. Bots, the
## server, stills and IRIS_CITY_SPREAD=0 build it as before: all at once, the moment it's deferred to.
const BIG_SCRIPTS := ["res://scripts/city_kit.gd", "res://scripts/city_movers.gd", "res://scripts/city_cars.gd", "res://scripts/kit/tree_kit.gd",
	"res://scripts/city_lumen.gd", "res://scripts/city_skylanes.gd", "res://scripts/river.gd", "res://scripts/city_big.gd"]
var big: Node3D
var big_pending := false         ## (bootchunks-1106) a spread build is still going (world.gd's join waits on big_ready())
signal big_done
func _big_city() -> void:
	if OS.get_environment("IRIS_NO_BIG_CITY") == "1": return        # (A/B perf: the old city alone)
	var cover = _cover()
	big_pending = cover != null
	if cover:
		while is_instance_valid(cover) and not bool(cover.get("built")): await get_tree().process_frame
		var ms := {}
		for p in BIG_SCRIPTS:
			if ResourceLoader.has_cached(p): continue
			var t0 := Time.get_ticks_usec(); load(p); ms[p.get_file()] = (Time.get_ticks_usec() - t0) / 1000
			await get_tree().process_frame
		print("[city] big city scripts, one per frame (ms): ", ms)
	big = Node3D.new(); big.set_script(load("res://scripts/city_big.gd")); add_child(big)
	big.spread = cover != null
	await big.build()
	await _construction()
	towers.append_array(big.towers)
	_build_lod()
	_gallery()
	# (bp-world-1116) LAST: big_done resumes world._join_after_big_city → _auto_join synchronously INSIDE the emit — emitted
	# before the lines above, the join ran with the big city's towers missing from `towers` and no LOD/gallery yet
	big_pending = false; big_done.emit()

## CONSTRUCTION SITES (construct-1111, DK-63 — Zeke 11-11 "when a section hasn't been built yet … put construction stuff
## there"): every master-plan lot that isn't built yet, on today's land, gets a site (construction_site.gd) — under the big
## city's node (City-local, like its districts), before the LOD pass so the stand-in carries it. IRIS_NO_CONSTRUCTION=1 = off.
var construction := {}
func _construction() -> void:
	construction = await load("res://scripts/construction_site.gd").place_all(big, big.spread)
	if not construction.is_empty() and construction.has("ms"):
		print("[city] construction sites: %d (%d pieces, %d shapes, %d batches, %d reactive cranes) in %d ms" % [construction.sites.size(),
			int(construction.get("pieces", 0)), int(construction.get("shapes", 0)), int(construction.get("batches", 0)), (construction.get("reactive", []) as Array).size(), construction.ms])

## THE BUILDING GALLERY (bkit-1107, master plan v3): the modular building kit's exhibits on a lot of their own, OUTSIDE Lumen
## (building_gallery.gd) — after the LOD pass (it's lod_self: never merged into the stand-in or hidden with the city)
var gallery: Node3D
func _gallery() -> void:
	if OS.get_environment("IRIS_NO_GALLERY") == "1": return
	gallery = Node3D.new(); gallery.set_script(load("res://scripts/building_gallery.gd")); add_child(gallery)

## (bootchunks-1106) world.gd: wait until the big city is in (a player's spread build) — the join must find every city node, as it
## always did when the city was built inside the world build
func big_ready() -> void:
	while big_pending: await big_done

## the world's loading cover (client_load.gd) while a player's world is building, else null
func _cover() -> Node:
	if OS.get_environment("IRIS_CITY_SPREAD") == "0": return null
	var w := get_parent()
	var ld = w.get("_load") if w else null
	return ld if ld != null and is_instance_valid(ld) and not bool(ld.get("built")) else null

## ---------------------------------------------------------------- ONLY THE DESTINATION YOU'RE IN, AT FULL DETAIL (perf-1105)
## Zeke 11-04: "only the player's current destination at full detail". From the temple Lumen's full kit cost ~220–260
## colour draws of the headset view (xr/renderbudget attribution) for buildings 120–700 m off in the fog. Now:
##   NOT IN LUMEN (the temple, the yard, a real city …): the SKYLINE stand-in (city_skyline.gd: ~one draw per 110 m cell,
##     no shadows) and the full city HIDDEN — visuals only: every collider, prop, mover, web anchor and the gates stay live
##   IN LUMEN: the full city near you, the stand-in only for cells past FAR_M − 20 m and OCCLUSION CULLING on (an occluder box
##     per tower). (flicker2-1112) The handover is Godot's HLOD: each cell is the VISIBILITY PARENT of the full pieces it copies,
##     so exactly ONE of the two draws a surface (they used to overlap 280–330 m and z-fight: a photosensitivity hazard)
## "In Lumen" = feet inside its ground (city_big.gd BOUNDS, + the core) and outside the temple's yard — with hysteresis
## (ENTER_R / LEAVE_R from the temple, LEAVE_MARGIN outside the ground) so standing on the line never flickers.
## Off on a headless game (bots, the server: no renders) and with IRIS_NO_LUMEN_LOD=1 (A/B).
const Skyline := preload("res://scripts/city_skyline.gd")
const FAR_M := 300.0
const LIFT_Y := 60.0                  ## (tallcore2-1112) a stand-in cell whose AABB centre is higher is measured from the ground
const ENTER_R := 95.0                 ## m from the temple centre: further than this (and on Lumen's ground) = in Lumen
const LEAVE_R := 85.0
const LEAVE_MARGIN := 40.0
const LUMEN_GROUND := Rect2(-335.0, -938.0, 670.0, 1060.0)   ## City-local x, z (city_big.gd BOUNDS — it contains the core)
var skyline: Node3D                   ## city_skyline.gd (null until built / on headless)
var full_shown := true
var lod_state := "full"               ## "full" | "standin" (tests: xr_probe lumen_state)
var gate_nodes: Array = []
var _hidden: Array = []               ## the subtrees the stand-in replaces
var _lod_t := 0.0
## (d7c-look-1115) THE TALL CELLS FOLLOW YOUR HEIGHT. A ground-centred tall cell (LIFT_Y, above) was measured from a point on the
## GROUND, so flying up beside a tower past ~FAR_M − 20 m (280 m) handed it to the stand-in while you were still touching it (Zeke VR
## 11-14 22:39: City Hall "loses ALL its window texture suddenly as I fly up" — reproduced: stills at 200 m windows, 270 m+ plain).
## Now each tall cell's AABB is re-centred at the CAMERA's height clamped to the cell's own [ground, top] (still containing all of
## it): beside a tower the handover distance is the HORIZONTAL distance (a column test), on the street it is the old ground point
## (the 11-12 shimmer fix kept), over the roof it's the distance to the roof. Re-set only when the centre moves ≥ TALL_STEP.
## Guard: harness unit/standin_lod_unit SL3–SL5. IRIS_LOD_COLUMN=0 = the old ground point (A/B).
const TALL_STEP := 4.0
## (rb7d-1117) …but only NEAR the tower: the centre sits COLUMN_V below the camera (clamped as before), so at altitude the full kit
## draws while the HORIZONTAL distance to the cell's centre is < COLUMN_R, and the stand-in (same windows: STYLE_SWITCH) past that.
## The unlimited column (centre AT the camera's height) kept every tall cell within 280 m horizontally at full detail from any
## altitude: xr/renderbudget lumen_tower_glass (400 m) 26 → 45 draws (ceiling 40: the whole tall-core kit, 2 cells × ~9 batches)
## and lumen_skylobby (205 m) 67 → 89, for a view that looked the same (stills scratch/rb7d). d < R ⇒ full at ANY height (the
## City Hall fix), on the street (y < COLUMN_V) the old ground point exactly. IRIS_LOD_COLUMN_R=<m> = A/B (280 = the unlimited one).
const COLUMN_R := 150.0
var _column_v := sqrt(maxf((FAR_M - 20.0) * (FAR_M - 20.0) - pow(float(OS.get_environment("IRIS_LOD_COLUMN_R")) if OS.get_environment("IRIS_LOD_COLUMN_R") != "" else COLUMN_R, 2.0), 0.0))
var _tall := {}                       ## MeshInstance3D (a lifted cell) -> [its real AABB, the centre y last set]
var _column := OS.get_environment("IRIS_LOD_COLUMN") != "0"

func _build_lod() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("IRIS_NO_LUMEN_LOD") == "1": return
	var skip: Array = gate_nodes.duplicate()
	for ch in get_children(): if ch.has_meta("lod_self"): skip.append(ch)   # (tower2-1105) Lumen Tower is its own LOD: never merged/hidden
	skyline = Node3D.new(); skyline.set_script(Skyline); add_child(skyline)
	skyline.build(self, skip)
	for ch in get_children():
		if ch == skyline or ch in skip or ch.get("prop_id") != null or ch is RigidBody3D or not ch is Node3D: continue
		_hidden.append(ch)
	var ln: Dictionary = skyline.link()                  # (flicker2-1112) each source's home cell is its visibility parent
	_far_ranges(self)
	var lifted := 0
	var lift_y := LIFT_Y
	if OS.get_environment("IRIS_LOD_LIFT_Y") != "": lift_y = float(OS.get_environment("IRIS_LOD_LIFT_Y"))   # A/B only
	for k in skyline.cells:
		var mi: MeshInstance3D = skyline.cells[k]
		mi.visibility_range_begin_margin = 10.0
		# (tallcore2-1112, photosensitivity) Godot measures a visibility range from the instance AABB's CENTRE: a cell holding
		# 550–840 m towers has it ~350 m up, so on the street under it the cell counted as 'past FAR_M' and drew its copy of the
		# sidewalk/plaza slabs exactly on the full ones (measured: a 1 cm camera nudge changed 93k ground pixels vs 4.7k with
		# the stand-in off — the hoverboard-lane shimmer). A tall cell gets an AABB mirrored below the ground: the same
		# footprint above ground (culling unchanged where you can look), its centre on the ground like every low cell's.
		var ab: AABB = mi.get_aabb()
		if ab.size != Vector3.ZERO and ab.get_center().y > lift_y:
			var top := ab.end.y
			mi.custom_aabb = AABB(Vector3(ab.position.x, -top, ab.position.z), Vector3(ab.size.x, top * 2.0, ab.size.z))
			_tall[mi] = [ab, 0.0]
			lifted += 1
	skyline.set_meta("ground_centred", lifted)
	print("[city] lumen skyline stand-in: %s handover %s ground-centred cells %d" % [JSON.stringify(skyline.describe()), JSON.stringify(ln), lifted])
	_lod_apply(_in_lumen(false))

## the full city's big pieces (the district class, ≥ 450 m) end at FAR_M + 30: past that the stand-in draws them — only for
## pieces the stand-in did NOT copy (a source hands over to its own cell instead: skyline.link(), no overlap band)
func _far_ranges(n: Node) -> void:
	if n == skyline or n.has_meta("lod_self"): return
	if n is GeometryInstance3D and not skyline.sources.has(n) and (n as GeometryInstance3D).visibility_range_end >= 450.0:
		(n as GeometryInstance3D).visibility_range_end = FAR_M + 30.0
		(n as GeometryInstance3D).visibility_range_end_margin = 10.0
	for ch in n.get_children(): _far_ranges(ch)

func _in_lumen(was: bool) -> bool:
	var me = Net.world.player if Net.world else null
	if me == null: return false
	var b = me.get("body")
	var at: Vector3 = (b as Node3D).global_position if b is Node3D and is_instance_valid(b) else (me as Node3D).global_position
	var tl := TempleSite.local(at); var r := Vector2(tl.x, tl.z).length()
	var lp := to_local(at)
	var g := LUMEN_GROUND.grow(LEAVE_MARGIN) if was else LUMEN_GROUND
	return g.has_point(Vector2(lp.x, lp.z)) and r > (LEAVE_R if was else ENTER_R)

func _lod_tick(delta: float) -> void:
	if skyline == null: return
	_lod_t -= delta
	if _lod_t > 0.0: return
	_lod_t = 0.25
	var want := _in_lumen(full_shown)
	if want != full_shown: _lod_apply(want)
	if full_shown and _column and not _tall.is_empty():
		var cam := get_viewport().get_camera_3d() if get_viewport() else null
		if cam: tall_follow(skyline.to_local(cam.global_position).y)

## re-centre every tall cell's AABB at height y (cell-local), clamped to the cell; returns how many moved (tests call it directly)
func tall_follow(y: float) -> int:
	var moved := 0
	for mi in _tall:
		if not is_instance_valid(mi): continue
		var ab: AABB = _tall[mi][0]
		var lo := minf(ab.position.y, 0.0); var top := ab.end.y
		var c := clampf(y - _column_v, 0.0, top)                # (rb7d-1117) COLUMN_V under the camera: the column reaches COLUMN_R
		if absf(c - float(_tall[mi][1])) < TALL_STEP and not (c == top and float(_tall[mi][1]) != top) and not (c == 0.0 and float(_tall[mi][1]) != 0.0): continue
		var half := maxf(c - lo, top - c)
		(mi as MeshInstance3D).custom_aabb = AABB(Vector3(ab.position.x, c - half, ab.position.z), Vector3(ab.size.x, half * 2.0, ab.size.z))
		_tall[mi][1] = c; moved += 1
	return moved

func _lod_apply(full: bool) -> void:
	full_shown = full; lod_state = "full" if full else "standin"
	for n in _hidden:
		if is_instance_valid(n): (n as Node3D).visible = full
	for k in skyline.cells:
		(skyline.cells[k] as MeshInstance3D).visibility_range_begin = (FAR_M - 20.0) if full else 0.0
	skyline._mat.set_shader_parameter("full_city", full)
	for oi in skyline.occluders: (oi as Node3D).visible = full
	if get_viewport(): get_viewport().use_occlusion_culling = full      # (destinations.gd keeps it on in a real city too)

func _tower(rng: RandomNumberGenerator, at: Vector3, foot: Vector2, h: float) -> void:
	var tint := rng.randf_range(0.0, 1.0)
	var col := Color(0.48, 0.5, 0.55).lerp(Color(0.62, 0.55, 0.47), tint) * rng.randf_range(0.8, 1.1)
	towers.append({"c": at, "s": Vector3(foot.x, h, foot.y), "col": col})

## windows from world position: 3.6 m floors, 3 m bays; some lit warm (a city at dusk). Roofs are plain.
func _window_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;   // 0 noon … 1 night (daynight.gd)
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
WIN_AA_HERE
void fragment() {
	vec3 base = COLOR.rgb;
	float side = step(abs(wnrm.y), 0.5);
	float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
	float RATE = win_rate(SCREEN_UV, int(VIEW_INDEX));          // (flicker-1112) anti-aliased windows: city_kit.gd WIN_AA
	float fwy = fwidth(wpos.y / 3.6) / RATE; float fwx = fwidth(u / 3.0) / RATE;
	float win = side * win_pulse(wpos.y / 3.6, 0.28, 0.86, fwy) * win_pulse(u / 3.0, 0.14, 0.86, fwx) * step(3.2, wpos.y);
	float face = abs(wnrm.x) > 0.5 ? sign(wnrm.x) * 37.0 : sign(wnrm.z) * 71.0;   // per face, never per pixel (interpolated normals wobble)
	vec2 id = vec2(floor(u / 3.0) + face, floor(wpos.y / 3.6));
	float r = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 glass = vec3(0.07, 0.09, 0.13);
	ALBEDO = mix(base * (side > 0.5 ? 1.0 : 0.55), glass, win);
	ROUGHNESS = mix(0.85, 0.12, win);
	METALLIC = win * 0.4;
	float thr = mix(0.9, 0.62, city_lights);
	EMISSION = win * mix(step(thr, r), 1.0 - thr, win_far(fwx, fwy)) * vec3(1.0, 0.78, 0.48) * 0.9 * mix(0.15, 1.0, city_lights);
}
""".replace("WIN_AA_HERE", WinKit.WIN_AA)
	var m := ShaderMaterial.new(); m.shader = sh
	return m

# ---------------------------------------------------------------- sky bridges over the avenue (anchor overhead)
func _sky_bridges() -> void:
	for b in SKY_BRIDGES:
		var z: float = b[0]; var h: float = b[1]
		var span := AVENUE_HALF * 2.0 + 4.0                     # into the towers on both sides
		var mi := _box(Vector3(span, 2.4, 3.2), Vector3(0, h, z), _mats.bridge)
		(mi.get_child(0) as StaticBody3D).set_meta("surface", "metal")
		for sx in [-1.0, 1.0]:                                  # glass strip along each side (decor)
			var gl := _box(Vector3(span - 0.4, 1.0, 0.05), Vector3(0, h + 0.2, z + sx * 1.62), _window_glow(), false)
			gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

var _glow_m: StandardMaterial3D
func _window_glow() -> StandardMaterial3D:
	if _glow_m == null:
		_glow_m = _mat(Color(0.1, 0.12, 0.16), 0.1, 0.4); _glow_m.emission_enabled = true
		_glow_m.emission = Color(0.55, 0.75, 1.0); _glow_m.emission_energy_multiplier = 0.6
	return _glow_m

# ---------------------------------------------------------------- the course
func _course() -> void:
	for i in RINGS.size():
		var at: Vector3 = RINGS[i]
		var nxt: Vector3 = RINGS[i + 1] if i + 1 < RINGS.size() else at + (at - RINGS[i - 1])
		var fwd := (nxt - at).normalized()
		var basis := Basis.looking_at(fwd, Vector3.UP)          # ring faces along the course (−Z = forward)
		var holder := Node3D.new(); holder.transform = Transform3D(basis, at); holder.name = "Ring%d" % i; add_child(holder)
		var tor := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = RING_R - 0.18; tm.outer_radius = RING_R + 0.18
		tm.rings = 32; tm.ring_segments = 8; tor.mesh = tm; tor.rotation_degrees = Vector3(90, 0, 0)
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.4, 0.5, 0.7); tor.material_override = m; tor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(tor); Solid.decor(tor)     # (holes-1105: stays a trigger — a solid tube stopped powers E1–E3's pendulum dead)
		var num := Label3D.new(); num.text = "START" if i == 0 else ("FINISH" if i == RINGS.size() - 1 else str(i)); num.pixel_size = 0.01; TextBoard.board(num)
		num.font_size = 64; num.outline_size = 12; num.position = Vector3(0, RING_R + 0.9, 0); num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		holder.add_child(num)
		var ar := Area3D.new(); ar.collision_layer = 0; ar.collision_mask = Layers.PLAYER_BODY
		var cs := CollisionShape3D.new(); var cyl := CylinderShape3D.new(); cyl.radius = RING_R; cyl.height = 1.6
		cs.shape = cyl; cs.rotation_degrees = Vector3(90, 0, 0); ar.add_child(cs); holder.add_child(ar)
		var idx := i
		ar.body_entered.connect(func(b): _through(idx, b))
		rings.append({"node": holder, "mat": m, "area": ar})
	_board = Label3D.new(); _board.pixel_size = 0.006; _board.font_size = 64; _board.outline_size = 12; TextBoard.board(_board)
	_board.position = Vector3(8, 6, 76); _board.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(_board)
	_clock = Label3D.new(); _clock.pixel_size = 0.0035; _clock.font_size = 72; _clock.outline_size = 14; TextBoard.exempt(_clock, "hud")   # (10-29 Zeke: "the timer is big in the MIDDLE of my screen — put it top-middle, out of the way") ~8° tall
	_clock.modulate = Color(1, 0.9, 0.5); _clock.visible = false; _clock.no_depth_test = true
	add_child(_clock)
	_light_rings()

func _light_rings() -> void:
	for i in rings.size():
		var m: StandardMaterial3D = rings[i].mat
		if i == _next: m.albedo_color = Color(1.0, 0.75, 0.2)          # the one to go for
		elif i < _next: m.albedo_color = Color(0.3, 0.9, 0.5)          # done
		else: m.albedo_color = Color(0.35, 0.45, 0.7)

## the LOCAL player's body went through ring i (each client times itself)
func _through(i: int, b: Node) -> void:
	if not _is_me(b): return
	course_pass(i)

func course_pass(i: int) -> void:
	if i == 0:
		_next = 1; _t0 = Time.get_ticks_msec() / 1000.0; _ring_t = _t0; _out_t = INF; _light_rings(); _say("GO! Ring 1 of %d" % (rings.size() - 1)); return
	if _t0 < 0.0 or i != _next: return
	_next += 1
	_ring_t = Time.get_ticks_msec() / 1000.0
	if _next >= rings.size():
		last_time = Time.get_ticks_msec() / 1000.0 - _t0; _t0 = -1.0; _next = 0
		var who := _me_name()
		var pb := float(best.get(who, INF))
		if last_time < pb: best[who] = last_time; _save_best()
		_say("FINISH  %.2f s%s" % [last_time, "  — your best!" if last_time < pb else "  (best %.2f)" % pb])
		_refresh_board()
	else: _say("Ring %d of %d" % [_next - 1, rings.size() - 1])
	_light_rings()

func _is_me(b: Node) -> bool:
	var me = Net.world.player if Net.world else null
	if me == null: return false
	return b == me or (me.get("body") != null and b == me.get("body"))

func _me_name() -> String:
	var me = Net.world.player if Net.world else null
	return str(me.display_name) if me and "display_name" in me else "me"

func _say(t: String) -> void:
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice"): me.show_notice(t)
	print("[course] ", t)

## (bugs8d-1121 DK-D8-55 RING-COURSE TIMER HAS NO CANCEL — a guest flew through the START ring by accident and the clock sat in
## the middle of the view until every ring was done.) A running course CANCELS when: I'm more than LEAVE_M from the course's
## line (start ring … finish) for LEAVE_S (flew off / went home / teleported away), or no ring for RING_IDLE_S (gave up),
## or course_cancel() (Settings menu "End time trial" + wrist ▸ End run → menu_cancel, 9HF-15; + tests). The clock goes, the rings go back to "start", a notice says why.
## Guard: unit/course_cancel_unit (every exit path, and a real run inside the line is never cancelled).
const LEAVE_M := 30.0
const LEAVE_S := 2.0
const RING_IDLE_S := 45.0
var _ring_t := -1.0                                     ## when the last ring (or the start) was passed
var _out_t := INF                                       ## when I first left the course's line (INF = on it)
var cancels := 0                                        ## (tests)
var last_cancel := ""

func course_running() -> bool: return _t0 >= 0.0

func course_cancel(why := "cancelled") -> void:
	if _t0 < 0.0: return
	_t0 = -1.0; _next = 0; _out_t = INF; _ring_t = -1.0
	cancels += 1; last_cancel = why
	if _clock: _clock.visible = false
	_light_rings()
	_say("Course cancelled (%s)" % why)

## (9HF-15, Zeke 11-28 22:39 "how do I stop the time trial") the ONE menu path (Settings menu + wrist ▸ End run): end MY run, or say none runs
static func menu_cancel() -> void:
	var c = Net.world.get_node_or_null("City") if Net.world else null
	if c and c.course_running(): c.course_cancel("you ended it"); return
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice"): me.show_notice("No time trial running")

## the course's line in WORLD space (ring centres in order)
func course_line() -> Array:
	var out := []
	for r in rings:
		if is_instance_valid(r.node): out.append((r.node as Node3D).global_position)
	return out

## pure: why a running course should end now ("" = keep running). pos = my body; line = course_line(); now / ring_t / out_t in s
static func cancel_why(pos: Vector3, line: Array, now: float, ring_t: float, out_t: float) -> String:
	if not pos.is_finite(): return "lost"
	if now - ring_t > RING_IDLE_S: return "no ring for %d s" % int(RING_IDLE_S)
	if now - out_t > LEAVE_S: return "left the course"
	return ""

static func off_line(pos: Vector3, line: Array) -> bool:
	if line.size() == 0: return true
	var best := INF
	for i in line.size():
		var a: Vector3 = line[i]
		var b: Vector3 = line[mini(i + 1, line.size() - 1)]
		best = minf(best, pos.distance_to(Geometry3D.get_closest_point_to_segment(pos, a, b)))
	return best > LEAVE_M

func _course_watch(me) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var b = me.get("body") if me.get("body") != null else me
	var pos: Vector3 = (b as Node3D).global_position if b is Node3D else Vector3.INF
	if pos.is_finite() and off_line(pos, course_line()):
		if is_inf(_out_t): _out_t = now
	else: _out_t = INF
	var why := cancel_why(pos, [], now, _ring_t, _out_t)
	if why != "": course_cancel(why)

func _process(_delta: float) -> void:
	_lod_tick(_delta)
	if _t0 < 0.0: _clock.visible = false; return
	var me = Net.world.player if Net.world else null
	if me == null: return
	_course_watch(me)
	if _t0 < 0.0: return
	var head: Transform3D = me.get_pose()["head"]
	_clock.visible = true
	_clock.global_transform = Transform3D(head.basis, head * Vector3(0, 0.62, -1.6))      # top-middle of the view (~21° up)
	_clock.text = "%.1f" % (Time.get_ticks_msec() / 1000.0 - _t0)

func _refresh_board() -> void:
	var lines := ["SKYLINE COURSE", "through the rings in order", ""]
	var ns := best.keys(); ns.sort_custom(func(a, b): return float(best[a]) < float(best[b]))
	for n in ns.slice(0, 5): lines.append("%s  %.2f s" % [n, best[n]])
	if ns.is_empty(): lines.append("(no times yet)")
	_board.text = "\n".join(lines)

func _load_best() -> void:
	var c := ConfigFile.new()
	if c.load("user://course.cfg") == OK: best = c.get_value("course", "best", {})

func _save_best() -> void:
	var c := ConfigFile.new(); c.set_value("course", "best", best); c.save("user://course.cfg")

# ---------------------------------------------------------------- gates (temple ⇄ city)
func _gates() -> void:
	_gate(to_global(GATE_LOCAL), "TEMPLE", Transform3D(Basis(Vector3.UP, 0.0), TEMPLE_ARRIVE), TempleSite.AT + Vector3(0, 0, 9.0))
	_gate(TEMPLE_GATE, "LUMEN", Transform3D(Basis(Vector3.UP, 0.0), to_global(ARRIVE_LOCAL)), to_global(Vector3(0, 0, -40)))   # (our city = LUMEN, Zeke 10-31)

## a glowing arch at world `at`; walking into it sends the local player to `dest` facing `face_to`
func _gate(at: Vector3, label: String, dest: Transform3D, face_to: Vector3) -> void:
	var g := Node3D.new(); g.top_level = true; add_child(g); g.global_position = at
	g.name = "Gate" + label.capitalize(); gate_nodes.append(g)
	var stone := _mat(Color(0.55, 0.52, 0.5), 0.85)
	for sx in [-1.6, 1.6]: _gbox(g, Vector3(0.5, 4.2, 0.6), Vector3(sx, 2.1, 0), stone)
	_gbox(g, Vector3(3.7, 0.5, 0.6), Vector3(0, 4.45, 0), stone)
	var veil := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(2.7, 3.9); veil.mesh = q; veil.position = Vector3(0, 1.98, 0)
	var vm := StandardMaterial3D.new(); vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vm.albedo_color = Color(0.45, 0.65, 1.0, 0.35); vm.cull_mode = BaseMaterial3D.CULL_DISABLED; veil.material_override = vm
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; g.add_child(veil); Solid.decor(veil)
	var lb := Label3D.new(); lb.text = label; lb.pixel_size = 0.008; lb.font_size = 64; lb.outline_size = 12; TextBoard.board(lb)
	lb.position = Vector3(0, 5.2, 0); lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; g.add_child(lb)
	var ar := Area3D.new(); ar.collision_layer = 0; ar.collision_mask = Layers.PLAYER_BODY
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(2.6, 3.6, 0.8); cs.shape = bs; cs.position = Vector3(0, 1.8, 0)
	ar.add_child(cs); g.add_child(ar)
	ar.body_entered.connect(func(b): if _is_me(b): send_player(dest.origin, face_to, "gate " + label))
	# (telesafe-1106) a teleport SOURCE: the server lets a Teleport claim onto this arrival through (from beside the gate)
	Teleport.register("gate " + label, "gate", dest.origin, func(): send_player(dest.origin, face_to, "gate " + label), at, face_to)

func _gbox(parent: Node3D, size: Vector3, at: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b; mi.position = at; mi.material_override = m
	parent.add_child(mi); Solid.box(mi)

## put the local player at `at` (feet), facing `face_to` — through THE teleport (Teleport.go: desktop body, VR rig, my bot)
func send_player(at: Vector3, face_to: Vector3, reason := "city") -> void:
	var me = Net.world.player if Net.world else null
	if me == null: return
	Teleport.go(me, at, face_to, reason)
	_say("→ " + ("the city" if at.z < -60.0 else "the temple"))

## for tests: the towers + key spots in world coordinates
func describe() -> Dictionary:
	var tall := 0.0; var far := 0.0
	for t in towers:
		tall = max(tall, t.s.y)
		for cx in [-0.5, 0.5]:
			for cz in [-0.5, 0.5]:
				far = max(far, (to_global(t.c) + Vector3(t.s.x * cx, t.s.y + 25.0, t.s.z * cz)).length())
	return {"towers": towers.size(), "tallest_m": snappedf(tall, 0.1), "farthest_reach_m": snappedf(far, 0.1),
		"rings": rings.size(), "next_ring": _next, "running": _t0 >= 0.0, "last_time": last_time}

# ---------------------------------------------------------------- THE CAR (web glue strength test, Zeke 10-25: "I might need
# more than about 12 webs to stick a CAR to a building"). Kenney's CC0 sedan as a real 1300 kg prop, parked against the
# east canyon tower. A kiosk on the avenue: LIFT CAR = a hoist holds it 2.5 m up against the wall for HOIST_S — web it to
# the wall (shoot the seam between car and wall) before it lets go; RESET CAR = back to its spot, glue gone.
# The hoist is a PD force on the car (it stays a normal server-simulated prop: everyone sees it via the prop stream).
const CAR_ID := "city_car"
const CAR_KG := 1300.0                      ## a mid-size sedan's kerb mass (~1.2–1.5 t)
const CAR_SCALE := 1.6                      ## Kenney's toy sedan → 2.4 × 1.84 × 4.1 m
const CAR_GAP := 0.01                       ## m between the car's side and the wall (the glue bridges it; 10-31: the real 1.34 m sedan pries off a 3 cm gap — 1 cm holds)
const HOIST_UP := 2.5
const HOIST_S := 12.0
var car: RigidBody3D
var car_home := Transform3D()
var wall_x := 0.0                           ## local x of the tower face the car parks against
var _hoist_t := -1.0
var _hoist_to := Transform3D()

func _car() -> void:
	if not ResourceLoader.exists("res://props/car_sedan/sedan.glb"): return
	var tw = null
	for t in towers:
		if abs(t.c.x - 18.75) < 0.5 and abs(t.c.z - 15.0) < 0.5: tw = t
	if tw == null: return
	wall_x = tw.c.x - tw.s.x * 0.5
	car = RigidBody3D.new(); car.set_script(load("res://scripts/prop.gd"))
	car.prop_id = CAR_ID; car.model_path = "res://props/car_sedan/sedan.glb"; car.model_scale = CAR_SCALE
	car.material_name = "metal"; car.mass_kg = CAR_KG; car.set("mass_why", "a sedan's kerb mass — a hollow steel body, not a solid block"); car.model_collider = "box"
	car.name = "CityCar"
	car.position = Vector3(wall_x - CAR_GAP - 1.2 * CAR_SCALE * 0.5 / 0.75 * 0.75, 0.10, 15.0 + 4.0)   # (propguard-1112) y 0.10: it sits on the sidewalk (at 0.02 it spawned INSIDE it and was shoved up 8 cm — PS1)   # (body half-width 0.75 × scale)
	add_child(car)
	for c in car.get_children():                                  # a car's edges are nearly square (prop.gd bevels a box by 10 %
		if c is CollisionShape3D and c.shape is BoxShape3D: c.shape.margin = 0.04   # of its smallest side = 18 cm: glue couldn't reach the seam)
	# the box collider is the model's AABB: put its side exactly CAR_GAP off the wall
	var ab := _car_aabb()
	car.position.x += (wall_x - CAR_GAP) - (car.position.x + ab.end.x)
	car.position.y += -ab.position.y + 0.01
	car_home = car.global_transform
	Props.register(car)
	_car_kiosk()
	_kart()
	_motos()

# ---------------------------------------------------------------- THE KART (co-op step 6, Zeke 11-04: "a CROWD-LIFTABLE vehicle —
# a compact car or a go-kart or something"). A heavy rental go-kart beside the car, made here from primitives (own-made, no
# asset licence): steel floor pan + frame rails, four tyres, a fibreglass seat, a 270 cc engine block, full plastic bumpers.
# KART_KG = 215 kg (a rental kart with a full bumper cage is ~160–220 kg). WHO CAN LIFT IT — co-op lift gate (props.gd LIFT_GATE):
# it leaves the ground when Σ lift ≥ mass (Σ capacity × 1.3). (carry-1105, Zeke 11-05: one person lifts ~70 kg) one player's
# two-hand lift = 78 kg × (body kg / 80)^⅔ × Strength (strength_profile.gd):
#   a 75 kg body (the bots, the default avatar weight on the server) 74.7 kg a player:
#     2 players 149 kg < 215 (stays down) · 3 players 224 kg ≥ 215 (lifts — only just: ~0.4 m/s² of spare force) · 4 = 299 (easily)
#   Zeke's 70 kg body 71.4 a player: 3 = 214 (just short) · 4 = 286 (yes)
# ⇒ 3–4 people at the default Strength; 1–2 can't. Heavier than the boulder (156 kg, now a 3-person lift; 2 = 149 just can't).
# RESET CAR puts it back too; past HAND_PROOF_KG (124) a hand can't shove it, only lift/drag it.
const KART_ID := "city_kart"
const KART_KG := 215.0
var kart: RigidBody3D
var kart_home := Transform3D()

static func kart_parts() -> Array:
	var P := []
	var red := Color(0.78, 0.12, 0.1); var blk := Color(0.08, 0.08, 0.09); var steel := Color(0.55, 0.56, 0.58); var yel := Color(0.95, 0.75, 0.1)
	var side := Basis(Vector3(0, 0, 1), PI * 0.5)                  # a cylinder's axis (y) along x: an axle / tyre
	P.append({"k": "box", "s": Vector3(0.9, 0.04, 1.7), "c": steel, "m": "steel", "o": Transform3D(Basis(), Vector3(0, 0.09, 0)), "h": 0.25})   # floor pan
	for sx in [-0.42, 0.42]:                                       # frame rails
		P.append({"k": "box", "s": Vector3(0.05, 0.05, 1.8), "c": steel, "m": "steel", "o": Transform3D(Basis(), Vector3(sx, 0.12, 0)), "h": 0.35})
	for w in [[-0.55, 0.14, -0.62, 0.14], [0.55, 0.14, -0.62, 0.14], [-0.57, 0.15, 0.64, 0.15], [0.57, 0.15, 0.64, 0.15]]:   # tyres
		P.append({"k": "cylinder", "s": Vector3(w[3], 0.16, 0), "c": blk, "m": "rubber", "o": Transform3D(side, Vector3(w[0], w[1], w[2])), "h": 0.35})
	for sx in [-0.56, 0.56]:                                       # side pods (plastic bumpers between the wheels)
		P.append({"k": "box", "s": Vector3(0.08, 0.12, 0.85), "c": red, "m": "plastic", "o": Transform3D(Basis(), Vector3(sx, 0.17, 0.0)), "h": 0.3})
	P.append({"k": "box", "s": Vector3(1.0, 0.12, 0.12), "c": red, "m": "plastic", "o": Transform3D(Basis(), Vector3(0, 0.17, -0.95)), "h": 0.3})   # front bumper
	P.append({"k": "box", "s": Vector3(1.3, 0.14, 0.12), "c": red, "m": "plastic", "o": Transform3D(Basis(), Vector3(0, 0.19, 0.96)), "h": 0.3})    # rear bumper
	P.append({"k": "box", "s": Vector3(0.6, 0.14, 0.32), "c": red, "m": "plastic", "o": Transform3D(Basis(), Vector3(0, 0.2, -0.72)), "h": 0.25})   # nose
	P.append({"k": "box", "s": Vector3(0.42, 0.12, 0.46), "c": blk, "m": "fibreglass", "o": Transform3D(Basis(), Vector3(0, 0.2, 0.22)), "h": 0.3})  # seat pan
	P.append({"k": "box", "s": Vector3(0.42, 0.42, 0.06), "c": blk, "m": "fibreglass", "o": Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0, 0.44, 0.47)), "h": 0.3})   # seat back
	P.append({"k": "box", "s": Vector3(0.28, 0.28, 0.3), "c": steel, "m": "steel", "o": Transform3D(Basis(), Vector3(0.36, 0.28, 0.62)), "h": 0.45})   # engine
	P.append({"k": "cylinder", "s": Vector3(0.02, 0.42, 0), "c": blk, "m": "steel", "o": Transform3D(Basis(Vector3.RIGHT, -0.9), Vector3(0, 0.3, -0.33))})   # column
	P.append({"k": "cylinder", "s": Vector3(0.15, 0.03, 0), "c": yel, "m": "plastic", "o": Transform3D(Basis(Vector3.RIGHT, -0.9 + PI * 0.5), Vector3(0, 0.46, -0.2)), "h": 0.3})   # wheel
	return P

# ---------------------------------------------------------------- (moto9-1123, DK-9-6) DRIVABLE MOTORCYCLES, side by side on the
# cross street west of the kart (city-local x 7, z −1 … −6.4), noses along −X: a 90 m clear run ahead, 25 m clear behind (moto_test
# SCAN; the first spot by the car had only 14–19 m before the kiosk/kerbs). One of each type (scripts/motos.gd).
const MOTO_PARK := [["moto_sport", "sport", -1.0], ["moto_street", "street", -2.8], ["moto_cruiser", "cruiser", -4.6], ["moto_moped", "moped", -6.4],
	["moto_projmx", "projmx", -8.2], ["moto_cyberpunk", "cyberpunk", 0.8],
	["moto_cheetax", "cheetax", -8.4, 11.0, PI], ["moto_gorilla", "gorilla", -6.75, 11.0, PI], ["moto_semyon", "semyon", -5.1, 11.0, PI],
	["moto_alet", "alet", -3.45, 11.0, PI], ["moto_cozydino", "cozydino", -1.8, 11.0, PI], ["moto_rocket", "rocket", -0.15, 11.0, PI],
	["moto_madracer", "madracer", 1.5, 11.0, PI]]   # (bikes9cimp-1126) Zeke's 9C wheeled picks
# [id, kind, z, x = 7, extra yaw = 0] city-local, nose −x (+x with PI). Both rows stand in the cross street (road z −9..2; the avenue is
# x −6..5): the 9C row behind the first, nose east (56+ m clear), so the first row's run west stays open. Past z 2 is the 0.10 m sidewalk
# (fix9cpark: the 9C row at x 7, z 2.6–14 sat 0.10 m INTO it ⇒ the Alet only climbed, the Gorilla sat nose-down; guard moto_test D1)
func _motos() -> void:
	for m in MOTO_PARK:
		var at := Transform3D(Basis(Vector3.UP, PI * 0.5 + (float(m[4]) if m.size() > 4 else 0.0)), Vector3(float(m[3]) if m.size() > 3 else 7.0, 0.0, float(m[2])))
		Motos.spawn(self, str(m[0]), str(m[1]), global_transform * at)

func _kart() -> void:
	kart = RigidBody3D.new(); kart.set_script(load("res://scripts/prop.gd"))
	kart.prop_id = KART_ID; kart.parts = kart_parts(); kart.name = "CityKart"
	kart.position = Vector3(wall_x - 4.6, -0.039, 15.0)   # (propguard-1112) its measured rest height (at 0.01 it dropped 5 cm — PS2)             # on the avenue, beside the car (car z 17–21, kiosk z 23)
	kart.rotation.y = PI * 0.5                                       # nose along the avenue
	kart.set("mass_why", "a rental kart's real mass (tube frame + engine)"); kart.mass_kg = KART_KG                                           # (the parts' density sum is only a guess; the centre of mass stays theirs)
	add_child(kart)
	kart_home = kart.global_transform
	Props.register(kart)

func _car_aabb() -> AABB:
	for c in car.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D: return AABB(c.position - c.shape.size * 0.5, c.shape.size)
	return AABB(Vector3(-1.2, 0, -2.0), Vector3(2.4, 1.84, 4.1))

func _car_kiosk() -> void:
	var at := Vector3(wall_x - 4.2, 0, 15.0 + 8.0)
	var post := _box(Vector3(0.3, 1.0, 0.3), at + Vector3(0, 0.5, 0), _mats.bridge)
	post.name = "CarKiosk"
	for k in 2:
		var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
		b.color = Color(0.95, 0.75, 0.1) if k == 0 else Color(0.3, 0.6, 1.0)
		b.position = at + Vector3(-0.07 if k == 0 else 0.07, 1.0, 0) + Vector3(0, 0, 0)
		b.cap_r = 0.05
		add_child(b)
		var act := "car_hoist" if k == 0 else "car_reset"
		b.pressed.connect(func(): Net.do_action(act))
	var lb := Label3D.new(); lb.text = "LIFT CAR  ·  RESET (car + kart)\nlift = held up against the wall %d s:\nweb the seam (balls: grip twice) before it drops" % int(HOIST_S); TextBoard.board(lb)
	lb.font_size = 40; lb.pixel_size = 0.004; lb.outline_size = 8; lb.position = at + Vector3(0, 1.45, 0)
	lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(lb)

## (authority: Net._server_do) hold the car up against the wall for HOIST_S
func car_hoist() -> void:
	if car == null: return
	Props.take_back(car)
	_hoist_to = Transform3D(car_home.basis, car_home.origin + Vector3(0, HOIST_UP, 0))
	_hoist_t = 0.0
	car.sleeping = false

func car_reset() -> void:
	if car == null: return
	_hoist_t = -1.0
	var g = Net.powers.glue if Net.powers else null
	if g: for id in g.blobs.keys(): if g.blobs.has(id) and (g.blobs[id].a == car or g.blobs[id].b == car): g._remove(id, "reset")
	Props.take_back(car)
	car.global_transform = car_home; car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
	Props.snap(car)
	if kart != null and is_instance_valid(kart):                     # (step 6) the kart comes home with it
		if g: for id in g.blobs.keys(): if g.blobs.has(id) and (g.blobs[id].a == kart or g.blobs[id].b == kart): g._remove(id, "reset")
		Props.take_back(kart)
		kart.global_transform = kart_home; kart.linear_velocity = Vector3.ZERO; kart.angular_velocity = Vector3.ZERO
		Props.snap(kart)

func hoisting() -> bool: return _hoist_t >= 0.0

func _physics_process(delta: float) -> void:
	if _hoist_t < 0.0 or car == null or not is_instance_valid(car): return
	_hoist_t += delta
	if _hoist_t > HOIST_S or car.freeze: _hoist_t = -1.0; return
	var st := PhysicsServer3D.body_get_direct_state(car.get_rid())
	var w := TAU * 1.2; var z := 0.9
	var x: Vector3 = _hoist_to.origin - car.global_position
	var f: Vector3 = (x * w * w - st.linear_velocity * 2.0 * z * w + Vector3(0, Strength.G, 0)) * car.mass
	PhysSafe.force(car, f, "city.gd:_physics_process")
	var q := (_hoist_to.basis.orthonormalized() * car.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := q.get_angle(); var axis := q.get_axis() if ang > 1e-5 else Vector3.ZERO
	if ang > PI: ang -= TAU
	var i_inv: Basis = st.inverse_inertia_tensor
	var tq: Vector3 = (axis * ang * w * w - st.angular_velocity * 2.0 * z * w)
	PhysSafe.torque(car, i_inv.inverse() * tq, "city.gd:_physics_process")

