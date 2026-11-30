extends Node3D
## CITY CARS — NEAR + FAR, PER CAR, AND SOLID WHERE YOU SEE THEM (vehicles-1105, Zeke 11-04 in the headset):
##  · "the green pickup, the white moving truck, the orange taxis look NOT RENDERED AT ALL up close, the wheels aren't round".
##    The ~140 street cars were ONLY the far tier (props/city_cars/*.glb: voxel-remeshed + decimated to 2.4–4.2k tris,
##    textures dropped, colour per face), batched per 110 m cell into one MultiMesh — and a MultiMesh's mesh LOD is chosen
##    for the WHOLE batch from its AABB, so a car beside you got the LOD of a cell centre 50 m away, and the quality governor's
##    mesh_lod_threshold coarsened it again. Now: import LODs OFF for every car, and each car near the viewer (≤ NEAR_IN m,
##    out again past NEAR_OUT) is swapped to its NEAR model (props/city_cars/hd/<m>.glb — the source model in full: every
##    texture, round wheels, a real cabin; tools/city_cars/build_cars_hd.py) while its own MultiMesh instance is hidden
##    (zero basis). PER CAR, not per cell. Clients only (the server draws nothing); the models load on a worker thread, one
##    at a time, while LoadGate is open — until then the car simply stays far-tier.
##  · "touching a car registers ~1 foot before the visible car" (the same problem as the buttons): every street car collided
##    as one BOX (0.95 × width, 0.84 × height, 0.96 × length) — the box's top hung ~0.3–0.5 m over the hood and the boot, its
##    sides out at the mirrors. Now each model collides as its OWN SHAPE: a ConcavePolygonShape3D (static only — these cars
##    never move) built once per model from <m>.col.json — the same car voxel-remeshed watertight at 3 cm and decimated to
##    2.4k triangles — shared by every car of that model (fit measured by unit/car_fit_unit.gd).
const NEAR_IN := 36.0                ## m — a car closer than this draws its near model…
const NEAR_OUT := 44.0               ## …and goes back to the far tier past this (hysteresis: no flicker at the edge)
const TICK := 0.2                    ## s between distance checks (≈ 140 cars: microseconds)
const HD := "res://props/city_cars/hd/%s.glb"
const COL := "res://props/city_cars/hd/%s.col.json"
const ZERO := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)

static var _shapes := {}             ## model -> ConcavePolygonShape3D (shared by every car of it)
static var _cores := {}              ## model -> [[BoxShape3D, Transform3D (car frame)], …] (shared by every car of it)

## the model's collider (null if its .col.json is missing — the caller falls back to a box)
static func shape(model: String) -> ConcavePolygonShape3D:
	if not _shapes.has(model): install(model, parse(model))
	return _shapes[model]

## (bootchunks-1106) <m>.col.json → plain data: {faces (PackedVector3Array, Godot winding), core: [[size, centre], …]}, or {}
## if it's missing. PURE DATA (no Resource, no server call): city_big.gd runs it on a WorkerThreadPool task — the nine 1.5 MB
## files were 260–375 ms of one boot frame
static func parse(model: String) -> Dictionary:
	var f := FileAccess.open(COL % model, FileAccess.READ)
	if f == null: return {}
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary and d.get("faces") is Array): return {}
	var fl: Array = d.faces
	var pts := PackedVector3Array(); pts.resize(fl.size() / 3)
	for i in pts.size(): pts[i] = Vector3(float(fl[i * 3]), float(fl[i * 3 + 1]), float(fl[i * 3 + 2]))
	for i in range(0, pts.size() - 2, 3):           # the file keeps glTF's counter-clockwise fronts; Godot's are clockwise
		var v := pts[i + 1]; pts[i + 1] = pts[i + 2]; pts[i + 2] = v
	var cores := []
	if d.get("core") is Array:
		for b in d.core: cores.append([Vector3(float(b.size[0]), float(b.size[1]), float(b.size[2])), Vector3(float(b.c[0]), float(b.c[1]), float(b.c[2]))])
	return {"faces": pts, "core": cores}

## parse()'s data → the shared shapes (main thread: these are Resources with physics-server RIDs)
static func install(model: String, data: Dictionary) -> void:
	if _shapes.has(model): return
	var s: ConcavePolygonShape3D = null
	if not data.is_empty():
		s = ConcavePolygonShape3D.new(); s.set_faces(data.faces)
		var cores := []
		for b in data.core:
			var bs := BoxShape3D.new(); bs.size = b[0]
			cores.append([bs, Transform3D(Basis(), b[1])])
		_cores[model] = cores
	_shapes[model] = s

## (carhole-1105) the model's SOLID CORE: the skin above is a hollow 4 cm shell, open under the car, so nothing inside it was
## solid — the hole audit found the SUV's / pickup's cabin floor (seen through the glass, ~1.15 m) with no collider under it
## (H2, 70 sinks); the old box was a convex solid. <m>.col.json "core" = boxes strictly inside the skin, ≥ 5 cm from it
## (tools/city_cars/car_core.py: one per 0.4 m slice, each checked enclosed): they never change where you touch the car,
## they make its inside solid ([] if the data has none). (A body that somehow starts INSIDE a car is pushed out of a core
## box — often down through the open underside onto the street under the car, as before: unit/car_roof_unit info line.)
static func core(model: String) -> Array:
	if not _cores.has(model): shape(model)
	return _cores.get(model, [])

var cars: Array = []                 ## [{model, xf (local to me), at_g, tint, mm, idx, far_xf, near (Node3D or null), shadow}]
var viewer = null                    ## (tests) a global position used instead of the camera
var near_count := 0
var swaps := 0                       ## (tests) far→near + near→far so far
var _scenes := {}                    ## model -> PackedScene
var _loading := {}                   ## res path -> true in flight / false queued
var _pool := {}                      ## "model|tint" -> [free near instances]
var _t := 0.0

## list: [{model, xf (Transform3D, my parent's frame), tint, mmi (MultiMeshInstance3D or null), idx}]
func setup(list: Array) -> void:
	for c in list:
		var e: Dictionary = c.duplicate()
		e.near = null
		e.mm = (c.mmi as MultiMeshInstance3D).multimesh if c.get("mmi") != null else null
		e.far_xf = e.mm.get_instance_transform(int(c.idx)) if e.mm else Transform3D()
		cars.append(e)
		var p := HD % c.model
		if not _loading.has(p) and not _scenes.has(c.model) and ResourceLoader.exists(p): _loading[p] = false
	set_process(true)

func _process(delta: float) -> void:
	_load_step()
	_warm_step()
	_t -= delta
	if _t > 0.0: return
	_t = TICK
	tick()

## one ResourceLoader request in flight at a time, started only while LoadGate is open (as city_skylanes.gd)
func _load_step() -> void:
	for p in _loading.keys():
		if not _loading[p]: continue
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		_loading.erase(p)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			var ps := ResourceLoader.load_threaded_get(p) as PackedScene
			if ps: _scenes[str(p).get_file().get_basename()] = ps
	if not _loading.is_empty() and LoadGate.open():          # (hitch-1111: ask only with a queue — asking = "loads pending" for the cover)
		for p in _loading.keys():
			if not _loading[p]: LoadGate.request(p, "", false, "street cars"); _loading[p] = true; break

## (tests) every near model is in
func loaded() -> bool: return _loading.is_empty()

## NEAR CARS WARM UNDER THE COVER (hitch2-1111, VR-226). After hitch-1111 the renderstress first swing still had 2 hitch
## frames (113 ms): the first time a street car came within NEAR_IN (s≈403 m on the path, the HD hatchback) its near model
## was INSTANTIATED in play (scripts 67 ms that frame) and drew its materials for the first time (2 DRAW + 7–8 SPECIALIZATION
## pipeline compiles, the next frame). Now, once every near model is in and the loading cover is still up, one instance per
## (model, tint) the city uses is built a few a frame, drawn ONCE 1 cm big 0.6 m in front of the camera for DRAW_S (as
## shards.gd / fire_fx.gd prewarm their looks; LoadGate.draw_begin/draw_end: never beside a threaded mesh load), then
## parked hidden in the pool _go_near takes from. The cover waits for it (LoadGate.hold). Clients only; never in play.
const DRAW_S := 0.5
const WARM_PER_FRAME := 2            ## instances built per frame (each is an instantiate of a full near model)
var warmed := 0                      ## (tests/report) near instances pre-built under the cover
var warm_state := "wait"             ## wait → queued → build → draw → done ("skip": headless / the cover was already off)
var _warm_keys: Array = []
var _warm_inst: Array = []
var _warm_t := 0
func _warm_step() -> void:
	if warm_state == "done" or warm_state == "skip": return
	if warm_state == "wait":
		if DisplayServer.get_name() == "headless" or OS.get_environment("IRIS_CAR_WARM") == "0": warm_state = "skip"; return
		if not LoadGate._cover_up(): warm_state = "skip"; return     # (the loads ran past the cover: never prewarm in play)
		if not _loading.is_empty(): return
		var seen := {}
		for c in cars:
			var key := "%s|%s" % [c.model, c.tint]
			if _scenes.has(c.model) and not seen.has(key): seen[key] = true; _warm_keys.append([c.model, c.tint])
		if _warm_keys.is_empty(): warm_state = "done"; return
		LoadGate.hold("near_cars", "street cars"); warm_state = "queued"
	if warm_state == "queued":
		# (bp-world-1116) the cover can lift while we wait here (its cap / the hold's expiry): "never prewarm in play" was
		# checked only in "wait", so the build + draw (2 full near models a frame, drawn at the eye) then ran IN PLAY
		if not LoadGate._cover_up(): LoadGate.release("near_cars"); warm_state = "skip"; return
		if not LoadGate.draws_allowed(): return                      # (bootlock-1106) never beside a threaded mesh load
		LoadGate.draw_begin(); warm_state = "build"                  # (from the first instance drawn on: no load may start)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if warm_state == "build":
		for n in WARM_PER_FRAME:
			if _warm_keys.is_empty(): break
			var k: Array = _warm_keys.pop_front()
			var inst := _make(k[0], k[1]); inst.top_level = true; inst.visible = true
			_warm_inst.append(inst)
		if _warm_keys.is_empty(): warm_state = "draw"; _warm_t = Time.get_ticks_msec()
	if cam:                                   # (prewarmfix-1125) ~1 px (was 0.3 %: a 4 m car = 1.2 cm at the eye) — FxWarm's placement
		var at := FxWarm.warm_xform(cam, FxWarm.TINY)
		for inst in _warm_inst: (inst as Node3D).global_transform = at
	if warm_state == "draw" and Time.get_ticks_msec() - _warm_t > int(DRAW_S * 1000.0):
		for inst in _warm_inst:
			var key := "%s|%s" % [str(inst.get_meta("model")), inst.get_meta("tint")]
			inst.visible = false; inst.top_level = false
			if not _pool.has(key): _pool[key] = []
			_pool[key].append(inst)
		warmed = _warm_inst.size(); _warm_inst.clear()
		LoadGate.draw_end(); LoadGate.release("near_cars"); warm_state = "done"
		print("[load] near cars warmed under the cover: %d instances" % warmed)

func _exit_tree() -> void:                                          # (freed mid-prewarm: never leave the gate shut)
	if warm_state == "build" or warm_state == "draw": LoadGate.draw_end()
	if warm_state != "done" and warm_state != "skip": LoadGate.release("near_cars"); warm_state = "skip"

## a fresh near instance (hidden) of model in tint, a child of mine
func _make(model: String, tint: Color) -> Node3D:
	var inst: Node3D = (_scenes[model] as PackedScene).instantiate()
	inst.name = "Near_" + model
	inst.set_meta("model", model); inst.set_meta("tint", tint)
	if tint != Color.WHITE: _tint(inst, tint)
	inst.visible = false
	add_child(inst); Solid.decor(inst)
	## SHADOW DIET (renderbudget RB2/RB3, 11-05): the near model is 5–13 surfaces, each its own shadow draw (+24 shadow
	## draws on Lumen's north street). It casts none; the far model it replaces casts the car's shadow instead (_go_near).
	for mi in inst.find_children("*", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst

func _viewer_pos():
	if viewer != null: return viewer
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_position if cam else null

func tick() -> void:
	var v = _viewer_pos()
	if v == null: return
	for c in cars:
		if not c.has("at_g"): c.at_g = global_transform * (c.xf as Transform3D).origin
		var d: float = (c.at_g as Vector3).distance_to(v)
		if c.near == null and d < NEAR_IN and _scenes.has(c.model): _go_near(c)
		elif c.near != null and d > NEAR_OUT: _go_far(c)

func _go_near(c: Dictionary) -> void:
	var key := "%s|%s" % [c.model, c.tint]
	var inst: Node3D = null
	var free: Array = _pool.get(key, [])
	if not free.is_empty(): inst = free.pop_back()
	else: inst = _make(c.model, c.tint)
	inst.transform = c.xf; inst.visible = true
	c.near = inst
	if c.mm: (c.mm as MultiMesh).set_instance_transform(int(c.idx), Transform3D(ZERO, (c.far_xf as Transform3D).origin))
	## the far model, SHADOWS ONLY, exactly where its hidden MultiMesh instance stood: one shadow draw per near car
	if c.mm and c.get("mmi") != null and is_instance_valid(c.mmi) and (c.mm as MultiMesh).mesh \
			and (c.mmi as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		if c.get("shadow") == null:
			var sh := MeshInstance3D.new()
			sh.name = "NearShadow"; sh.mesh = (c.mm as MultiMesh).mesh
			sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			(c.mmi as Node3D).add_child(sh); c.shadow = sh
		(c.shadow as MeshInstance3D).transform = c.far_xf; (c.shadow as MeshInstance3D).visible = true
	near_count += 1; swaps += 1

func _go_far(c: Dictionary) -> void:
	var inst: Node3D = c.near
	inst.visible = false
	var key := "%s|%s" % [c.model, c.tint]
	if not _pool.has(key): _pool[key] = []
	_pool[key].append(inst)
	c.near = null
	if c.mm: (c.mm as MultiMesh).set_instance_transform(int(c.idx), c.far_xf)
	if c.get("shadow") != null: (c.shadow as MeshInstance3D).visible = false
	near_count -= 1; swaps += 1

## the far tier tints the whole car (instance colour × vertex colour); the near model tints its PAINT only (a red Kowloon
## taxi keeps black tyres and clear glass)
static var _tinted := {}
func _tint(inst: Node, tint: Color) -> void:
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or not str(mat.resource_name).ends_with("_paint"): continue
			var k := "%s|%s" % [mat.get_instance_id(), tint]
			if not _tinted.has(k):
				var t := mat.duplicate() as StandardMaterial3D
				t.albedo_color = mat.albedo_color * tint; _tinted[k] = t
			m.set_surface_override_material(s, _tinted[k])

## (tests) car i: {near: bool, far_hidden: bool, model}
func car_state(i: int) -> Dictionary:
	var c: Dictionary = cars[i]
	var hidden := false
	if c.mm: hidden = (c.mm as MultiMesh).get_instance_transform(int(c.idx)).basis.determinant() == 0.0
	return {"near": c.near != null, "far_hidden": hidden, "model": c.model,
		"near_at": (c.near as Node3D).global_position if c.near else null, "at": c.get("at_g", global_transform * (c.xf as Transform3D).origin)}
