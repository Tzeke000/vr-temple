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
	add_to_group("cloth")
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
	_hands_push(delta)
	_PERF.add("cloth", Time.get_ticks_usec() - t0)

## ---------- HANDS (10-27, Zeke+Vale spec §6 "fan-driven flags move in wind but cannot be grabbed or struck; other flags
## near the wall likewise lack contact") ----------
## STRUCK: Jolt collides a soft body by its VERTICES only (no vertex radius in Godot's API), and these sheets have a vertex
## every ~10 cm — a 3 cm-thick palm slips between them, so a slap went straight through. Same remedy as my own cables
## (iris_body._push_cable): every hand this peer knows (my two + everyone's hand colliders) is a 5 cm ball; a point inside
## it gets the hand's approach speed along the contact normal (an inelastic hit: Δv = max(0, (v_hand − v_point)·n),
## impulse = m_point·Δv) plus a half-step depenetration — a slap throws the sheet, a slow hand parts it.
## GRABBED: a closed hand pins the points it closes on to an attachment node that follows the hand (SoftBody3D's own
## pinned-point attachments — the engine moves them; the sheet's constraints drag the rest), let go = unpinned, it falls
## back under gravity + wind. LOCAL like the rest of the cloth: your copy is the one you're holding.
const HAND_R := 0.05
const TELEPORT_HOP := 0.3                ## a hand that moved more than this in one physics tick was placed, not swung
var _prev := PackedVector3Array()
var _hand_prev := {}
var handles := {}                        ## handle id -> {"node": Node3D, "idx": PackedInt32Array}
var touched := 0                         ## points pushed by a hand so far (tests)

func _hand_points() -> Array:            ## [[key, centre]] of every hand near this sheet
	var out := []
	var reach: float = max(cloth_size.x, cloth_size.y) + 0.4
	var me = Net.world.player if Net.world else null
	if me and me.has_method("get_pose"):
		var pose: Dictionary = me.get_pose()
		for sd in ["left", "right"]:
			if not pose.has(sd): continue
			var px: Transform3D = pose[sd]
			var c := px * Vector3(-0.015 if sd == "left" else 0.015, 0, -0.045)
			if c.distance_to(_anchor) < reach: out.append(["vr:%d" % (0 if sd == "left" else 1), c])   # (= its grab handle id: a hand doesn't shove what it holds)
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		if not (rh is CollisionObject3D) or (rh as CollisionObject3D).collision_layer == 0: continue
		var c2: Vector3 = (rh as Node3D).global_position
		if c2.distance_to(_anchor) < reach: out.append([str(rh.get_instance_id()), c2])
	return out

func _hands_push(delta: float) -> void:
	if delta <= 0.0: return
	var hands := _hand_points()
	if hands.is_empty():                                         # nobody's hand near this sheet: nothing to do (cost)
		_prev.clear(); _hand_prev.clear(); return
	if _prev.size() != _n:                                       # a hand just arrived: point velocities start from here
		_prev.resize(_n)
		for i in _n: _prev[i] = get_point_transform(i)
	var seen := {}
	var mp: float = total_mass / float(max(1, _n))
	var frame := Engine.get_physics_frames()
	for h in hands:
		var key: String = h[0]; var c: Vector3 = h[1]
		seen[key] = true
		# SWEPT CONTACT (bug pass 1, 10-27 — xr/mech F1): the hand pose only changes when a FRAME renders (every 2–4 physics
		# ticks in VR), so the old per-tick speed read 0, 0, 3×, 0, 0, 3× — and a hand that jumped 8–9 cm in one tick ended
		# up PAST the points it struck, whose depenetration (along point − hand) then shoved them BACK toward the side the
		# hand came from: a strike tunnelled through the sheet (centre moved 0.5–2 cm; 2 of 11 runs ≥ 3 cm). Now (PhysX
		# cloth's eSWEPT_CONTACT / Obi's continuous collision): speed = the move over the time since the hand LAST moved,
		# the hand is a capsule from where it was to where it is, a point the capsule passed through is pushed ALONG the
		# motion (it stays in front of the hand, like fabric that can't let a hand through), and a > 30 cm hop is a
		# teleport (recentre, tracking glitch, test placement): no impulse at all (it used to smack points at 36 m/s).
		var c0: Vector3 = c; var vh := Vector3.ZERO; var moved := false; var stamp := true
		if _hand_prev.has(key):
			var hp: Array = _hand_prev[key]
			c0 = hp[0]
			var hop: float = c.distance_to(c0)
			if hop > TELEPORT_HOP: c0 = c
			elif hop > 1e-5:                                       # over the ticks since it last moved, at most one rendered frame
				var per_frame: float = ceilf(1.0 / (maxf(Engine.get_frames_per_second(), 1.0) * delta))
				vh = (c - c0) / (clampf(float(frame - int(hp[1])), 1.0, clampf(per_frame, 1.0, 9.0)) * delta); moved = true
			else: stamp = false                                    # no new pose this tick (no frame rendered): keep the stamp
		if stamp: _hand_prev[key] = [c, frame]
		var held_by_this := handles.has(key)
		# a hand that passes through the MIDDLE of a cell touches its face, not a vertex: the corners within (hand radius +
		# half the cell's diagonal) share the hit, weighted by how close they are (the face's own barycentric-ish share)
		var reach: float = HAND_R + 0.5 * Vector2(cloth_size.x / cells.x, cloth_size.y / cells.y).length()
		var seg: Vector3 = c - c0; var seg2: float = seg.length_squared()
		var vdir: Vector3 = vh.normalized() if moved else Vector3.ZERO
		for i in _free:
			if held_by_this: break
			var p := get_point_transform(i)
			var u: float = clampf((p - c0).dot(seg) / seg2, 0.0, 1.0) if seg2 > 1e-10 else 1.0
			var d: Vector3 = p - (c0 + seg * u)
			var dl := d.length()
			if dl >= reach: continue
			var share: float = 1.0 if dl <= HAND_R else 1.0 - (dl - HAND_R) / (reach - HAND_R)
			var vp := (p - _prev[i]) / delta
			var dv := 0.0; var nrm: Vector3
			if moved and u < 1.0 and (p - c).dot(vdir) < 0.0:
				nrm = vdir                                           # swept through: carried along in front of the hand
				dv = max(0.0, (vh - vp).dot(nrm)) * share
			else:
				if dl < 1e-5: continue
				nrm = d / dl
				dv = max(0.0, (vh - vp).dot(nrm)) * share + max(0.0, HAND_R - dl) / delta * 0.5
			if dv <= 0.0: continue
			apply_impulse(i, nrm * dv * mp)
			touched += 1
	for k in _hand_prev.keys(): if not seen.has(k): _hand_prev.erase(k)
	for i in _n: _prev[i] = get_point_transform(i)

## a closed hand at `pos`: pin the free points within reach to it (returns how many). hid = who (e.g. "vr:1")
func grab(hid: String, pos: Vector3, r := 0.07) -> int:
	release(hid)
	var idx := PackedInt32Array()
	var best := -1; var bd := INF
	for i in _free:
		var d := get_point_transform(i).distance_to(pos)
		if d < r: idx.append(i)
		if d < bd: bd = d; best = i
	if idx.is_empty() and best >= 0 and bd < r * 1.5: idx.append(best)
	if idx.is_empty(): return 0
	# the hand CLOSES on it: the attachment starts at the grabbed patch's centre (each point keeps its offset from there)
	# and then goes to the palm, so the patch ends up in the hand instead of hovering where it was touched
	var cen := Vector3.ZERO
	for i in idx: cen += get_point_transform(i)
	cen /= float(idx.size())
	var hn := Node3D.new(); hn.name = "Grip_" + hid.replace(":", "_"); hn.top_level = true
	add_child(hn); hn.global_position = cen
	for i in idx: set_point_pinned(i, true, get_path_to(hn))
	hn.global_position = pos
	handles[hid] = {"node": hn, "idx": idx}
	return idx.size()

func move_handle(hid: String, pos: Vector3) -> void:
	if handles.has(hid): (handles[hid].node as Node3D).global_position = pos

func release(hid: String) -> void:
	if not handles.has(hid): return
	var h: Dictionary = handles[hid]; handles.erase(hid)
	for i in h.idx: set_point_pinned(i, false)
	(h.node as Node).queue_free()

func held_points() -> int:
	var n := 0
	for k in handles: n += (handles[k].idx as PackedInt32Array).size()
	return n

## anything of this sheet within r of a point (a hand deciding whether a grip is for the cloth)
func near(pos: Vector3, r := 0.07) -> bool:
	if _n == 0 or pos.distance_to(_anchor) > max(cloth_size.x, cloth_size.y) + r: return false
	for i in _free: if get_point_transform(i).distance_to(pos) < r: return true
	return false

## AIR ON THE SHEET (bug pass 2 #3): drag is ½ρ·Cd·A·|w − v|(w − v) on each point — the air RELATIVE to the cloth. It used
## to push with the wind's speed alone (w|w|), so a sheet's own motion met no air at all: the fan flag, once set swinging,
## kept circling its pole at ~0.33 m/s with the breeze, the blower AND this script all switched off (measured 30 s, no
## decay; Jolt's own damping 0.02 is nearly nothing) — that circling swamped every strike test (xr/mech F1). A real flag
## stops swinging in a few seconds because air damps it; now it does (a still sheet gets exactly the old push).
var _wp := PackedVector3Array()          ## each point last tick (its velocity for the drag)
func _wind(delta: float) -> void:
	_t += delta
	var w := wind * (1.0 - gust * 0.5 + gust * 0.5 * sin(_t * 0.7) * sin(_t * 1.9 + 1.0))
	if extra_wind.is_valid(): w += extra_wind.call(_anchor)
	var nf := _free.size()
	if nf == 0 or delta <= 0.0: return
	if _wp.size() != _n:
		_wp.resize(_n)
		for i in _n: _wp[i] = get_point_transform(i)
	var k_pt := 0.5 * RHO * CD * cloth_size.x * cloth_size.y / float(nf)    # ½ρ·Cd·(the area each point stands for)
	var cap := total_mass * 9.80665 * 3.0 / float(nf)              # (keep it physical-looking even in a 16 m/s blast)
	var half := int(_t * 90.0) % 2                              # half the points per tick (cost), twice the push — as before;
	var windy := w.length() > 0.05                              # each point's velocity is over the 2 ticks since it was last read
	for k in range(half, nf, 2):
		var i: int = _free[k]
		var p := get_point_transform(i)
		var rel: Vector3 = w - (p - _wp[i]) / (2.0 * delta)
		_wp[i] = p
		var f: Vector3 = (rel * rel.length() * k_pt).limit_length(cap) * 2.0
		if f.length_squared() < 1e-12: continue
		apply_force(i, f * (0.55 + 0.45 * sin(_t * 6.0 + _phase[i])) if windy else f)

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
	return {"points": _n, "centre": c / max(1, _n), "lowest": lo, "held": held_points(), "touched": touched}
