extends SoftBody3D
const _PERF = preload("res://scripts/perf_stats.gd")
## CLOTH (gap list #16 — "no SoftBody3D anywhere"). A real Jolt soft body: a grid of mass points held by edge + bend
## constraints (Godot's SoftBody3D on Jolt — "faster and more reliable" per the Godot docs, research gaps §2.4).
##  · pinned along one edge (a banner's top, a flag's pole side, a curtain rail); the rest hangs under real gravity
##  · WIND: gusty air pushes it — ½ρ·Cd·A·v² spread over the points with a travelling phase, so it ripples, not slides
##    (plus any blower aimed at it: the playground fan blows the flag out straight)
##  · it's PUSHED by everything solid — hands, bodies, props, arrows — but it never pushes back: one-way layers
##    (nothing scans CLOTH), so a curtain can't block a doorway or knock a cup off a table
##  · cosmetic + LOCAL: each player simulates their own copy (nobody needs to agree where a fold is); not on the
##    dedicated server or my headless body
##  · COST: Jolt runs soft bodies as jobs on Godot's worker pool, and idle workers SPIN — uncapped (36 threads on the
##    server) four sheets cost 0.75 core; project.godot caps the pool at 4 ⇒ +7%.
## Measured in a bare project first (10-24): a slow ball / a moving hand-box push a hanging curtain aside, a dropped
## ball bounces on a pinned sheet.

const RHO := 1.225
const CD := 0.3                          ## an effective drag coefficient for a fluttering sheet (it doesn't stay square to the wind)

var cloth_size := Vector2(1.0, 1.5)
var cells := Vector2i(10, 15)
var pin_edge := "top"                    ## top | left | right  (⚠ prefer TOP + rotate the node: a left-pinned flag made Jolt
                                         ##   refuse forces on a point the API calls free — index spaces disagree, 10-24)
var color := Color(0.55, 0.1, 0.12)
var trim := Color(0.95, 0.78, 0.3)
var emblem := true
var wind := Vector3(1.0, 0, 0.3)         ## ambient breeze (m/s, world)
var gust := 0.5                          ## 0..1 how gusty
var extra_wind: Callable                 ## optional: func(pos: Vector3) -> Vector3 (a blower)

var _n := 0
var _t := 0.0
var _phase := PackedFloat32Array()
var _free := PackedInt32Array()          ## the points wind may push (pinned ones refuse forces)
var _xf0 := Transform3D()                ## the sheet's frame when it entered (its points are baked from it)
var _anchor := Vector3.ZERO             ## where the sheet is (the node reports the origin — points live in world space)

## ⚠ JOLT (Godot 4.7, bare repros 10-24): the mesh must be on the node BEFORE add_child — assigned in _enter_tree, _ready,
## deferred or after add_child, the soft body never gets a physics space ("Failed to set transform … without a physics
## space"; every point reads 0,0,0). NOTIFICATION_PARENTED comes before the node enters the tree, so the sheet is built
## there. Its points are baked in WORLD space from the node's transform when it enters — set position before add_child,
## never move it after (the node itself then reports the origin).
static func skip() -> bool:          ## cosmetic: no cloth on the dedicated server or a headless body (tests set IRIS_CLOTH=1)
	if Net.arg("server") != "" or OS.get_environment("IRIS_NO_CLOTH") != "": return true
	return DisplayServer.get_name() == "headless" and OS.get_environment("IRIS_CLOTH") == ""

func _notification(what: int) -> void:
	if what != NOTIFICATION_PARENTED or mesh != null or skip(): return
	var par := get_parent() as Node3D
	_xf0 = (par.global_transform * transform) if par and par.is_inside_tree() else transform
	var pm := PlaneMesh.new(); pm.size = cloth_size; pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = cells.x; pm.subdivide_depth = cells.y
	simulation_precision = 4                                     # (6 cost ~160 µs/sheet/tick incl. Jolt; 4 is enough for drape)
	total_mass = cloth_size.x * cloth_size.y * 0.25             # ~250 g/m² — a heavy cotton banner
	linear_stiffness = 0.9
	damping_coefficient = 0.02
	collision_layer = Layers.CLOTH
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.SELF_BODY | Layers.PLAYER_BODY | Layers.OWN_ARMS
	mesh = pm

func _ready() -> void:
	if skip():
		queue_free(); return                                   # cosmetic: the dedicated server doesn't simulate cloth
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.roughness = 0.95
	m.albedo_texture = _texture()
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	await get_tree().physics_frame
	# find the edge to pin from the POINTS themselves (the API's own index space — the rendered mesh's vertex order differs,
	# and Jolt welds duplicates), read in the sheet's original frame
	_n = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	var inv := _xf0.affine_inverse()
	var local := PackedVector3Array(); local.resize(_n)
	var edge := -INF
	for i in _n:
		local[i] = inv * get_point_transform(i)
		edge = max(edge, _edge_coord(local[i]))
	_phase.resize(_n)
	for i in _n:
		if abs(_edge_coord(local[i]) - edge) < 0.004: set_point_pinned(i, true)
		_phase[i] = local[i].x * 2.3 + local[i].y * 1.7           # the travelling ripple
	for i in _n:
		_anchor += _xf0 * local[i]
		if abs(_edge_coord(local[i]) - edge) >= 0.004: _free.append(i)
	_anchor /= float(max(1, _n))

func _edge_coord(v: Vector3) -> float:
	match pin_edge:
		"left": return -v.x
		"right": return v.x
	return v.y

func _physics_process(delta: float) -> void:
	if _n == 0: return
	var t0 := Time.get_ticks_usec()
	_wind(delta)
	_PERF.add("cloth", Time.get_ticks_usec() - t0)

func _wind(delta: float) -> void:
	_t += delta
	var w := wind * (1.0 - gust * 0.5 + gust * 0.5 * sin(_t * 0.7) * sin(_t * 1.9 + 1.0))
	if extra_wind.is_valid(): w += extra_wind.call(_anchor)
	var speed := w.length()
	if speed < 0.05: return
	var total := 0.5 * RHO * CD * cloth_size.x * cloth_size.y * speed * speed   # N on the whole sheet
	total = min(total, total_mass * 9.80665 * 3.0)               # (keep it physical-looking even in a 16 m/s blast)
	var dir := w / speed
	var nf := _free.size()
	if nf == 0: return
	var half := int(_t * 90.0) % 2                              # half the points per tick (cost), twice the push
	var per := total * 2.0 / float(nf)
	for k in range(half, nf, 2):
		var i: int = _free[k]
		apply_force(i, dir * per * (0.55 + 0.45 * sin(_t * 6.0 + _phase[i])))

func _texture() -> ImageTexture:
	var W := 64; var H := int(64.0 * cloth_size.y / max(0.1, cloth_size.x))
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(color)
	for y in H:
		for x in W:
			var b: bool = x < 3 or x >= W - 3 or y < 3 or y >= H - 3
			if b: img.set_pixel(x, y, trim)
			if emblem:                                          # an eye (an iris) in the middle
				var dx := (x - W * 0.5) / (W * 0.32); var dy := (y - H * 0.45) / (W * 0.2)
				var r := sqrt(dx * dx + dy * dy)
				if abs(dy) < 1.0 - dx * dx and abs(dx) <= 1.0:
					img.set_pixel(x, y, trim if r > 0.55 else (Color(0.08, 0.06, 0.1) if r < 0.28 else trim.darkened(0.35)))
	return ImageTexture.create_from_image(img)

## (a soft body's points live in WORLD space and the node itself reports the origin: Godot bakes the node's transform
## into the points when the mesh goes in — so place the node BEFORE it enters the tree, and never move it after)
func state() -> Dictionary:
	var lo := INF; var c := Vector3.ZERO
	for i in _n:
		var p := get_point_transform(i); c += p; lo = min(lo, p.y)
	return {"points": _n, "centre": c / max(1, _n), "lowest": lo}
