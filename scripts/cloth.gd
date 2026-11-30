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
## ---------- TEXTILES (bug pass 4, Zeke 10-28) — research/cloth_flag_physics_2026-10-28.md §"Textile types" ----------
## In Godot/Jolt a cloth's MASS changes nothing you can see on its own (gravity is mass-free, damping scales velocity,
## stiffness is turned into a compliance × inverse mass — T.0 #3, read in source). What makes chiffon look like chiffon is
## its AIR: the drag on a sheet per unit mass goes as 1/σ (areal density), so the textile lives in _air() below and is
## ONE number, σ. mass = σ × area (ASTM D3776 g/m² × the unfolded sheet), never volume × fibre density (fabric is mostly air).
##   chiffon  26.1 g/m²  silk chiffon   (Fuss 2024, Sports Eng. 27:38, Table 1 fabric C)            LIGHT  — curtains, veils
##   poplin  103.6 g/m²  cotton poplin  (Clyde, Teran & Tamstorf 2017, Table 2, ASTM D3776)        MEDIUM — shirts
##   flag    150   g/m²  flag nylon / spun-polyester bunting (100–180 g/m², §1.1 retail specs)    MEDIUM — flags
##   denim   400   g/m²  denim          (CTT17 Table 2; cross-checks 324 / 354 g/m²)             HEAVY  — banners, blankets, tarps
## linear_stiffness 0.96–0.98: all woven cloth is inextensible at these loads (T.3); Godot normalises it by mass, so one k
## gives the same visible stretch for every textile.
const TEXTILES := {
	"chiffon": {"sigma": 0.0261, "stiff": 0.98, "label": "silk chiffon", "class": "light"},
	"poplin": {"sigma": 0.1036, "stiff": 0.97, "label": "cotton poplin", "class": "medium"},
	"flag": {"sigma": 0.150, "stiff": 0.97, "label": "flag nylon", "class": "medium"},
	"denim": {"sigma": 0.400, "stiff": 0.96, "label": "denim", "class": "heavy"},
}
## AIR (Keckeisen et al. 2004 / NvCloth / Chaos Cloth): drag on the air RELATIVE to each point, split along the sheet's
## normal (a flat plate face-on, C_n ≈ 1.2 — Hoerner ~1.17) and along its surface (skin friction, C_t ≈ 0.02, ESTIMATE)
const C_N := 1.2
const C_T := 0.02

var textile := "poplin"                  ## a TEXTILES key
var backstop := 0.1                      ## Jolt damping_coefficient — a SOLVER backstop only (the air is the real damper):
                                         ##   ~0.1 for sheets hung from a top edge, 0.3–0.5 for a flag on a vertical pole
                                         ##   (§3.2: Jolt's solver feeds angular momentum into a sheet folded round a vertical pin line)
var cloth_size := Vector2(1.0, 1.5)
var cells := Vector2i(10, 15)
var pin_edge := "top"                    ## top | left | right | corners (the top two, on movable attachments) | none
                                         ##   (⚠ prefer TOP + rotate the node: a left-pinned flag made Jolt refuse forces on a
                                         ##   point the API calls free — index spaces disagree, 10-24 / research §3.1 #3)
var color := Color(0.55, 0.1, 0.12)
var trim := Color(0.95, 0.78, 0.3)
var emblem := true
var wind := Vector3(1.0, 0, 0.3)         ## ambient breeze (m/s, world)
var gust := 0.5                          ## 0..1 how gusty
const _WindSources := preload("res://scripts/wind_sources.gd")
var extra_wind: Callable                 ## optional: func(pos: Vector3) -> Vector3 (a blower)
var air := true                          ## (lab experiments) false = no script air at all — Jolt's backstop damping only

var _n := 0
var _t := 0.0
var _phase := PackedFloat32Array()
var _free := PackedInt32Array()          ## the points not pinned to the rail/pole (wind and hands may push them)
var _pinned := PackedByteArray()         ## 1 = pinned right now (edge pins AND points held in a hand: Jolt refuses impulses on them)
var _edge_pins := PackedInt32Array()     ## the rail/pole pins, and where each was pinned (T1: they must never move)
var _edge_at := PackedVector3Array()
var _nb := PackedInt32Array()            ## per point: left, right, down, up neighbour (clamped at the border) — for its normal
var _xf0 := Transform3D()                ## the sheet's frame when it entered (its points are baked from it)
var _anchor := Vector3.ZERO             ## where the sheet is (the node reports the origin — points live in world space)
var late_pin := false                    ## (tests) the points weren't readable in _ready, so pinning waited a tick
var corners: Array = []                  ## pin_edge "corners": the two attachment nodes (move them to move the corners)

## ⚠ JOLT (Godot 4.7, bare repros 10-24): the mesh must be on the node BEFORE add_child — assigned in _enter_tree, _ready,
## deferred or after add_child, the soft body never gets a physics space ("Failed to set transform … without a physics
## space"; every point reads 0,0,0). NOTIFICATION_PARENTED comes before the node enters the tree, so the sheet is built
## there. Its points are baked in WORLD space from the node's transform when it enters — set position before add_child,
## never move it after (the node itself then reports the origin).
static func skip() -> bool:          ## cosmetic: no cloth on the dedicated server or a headless body (tests set IRIS_CLOTH=1)
	if Net.arg("server") != "" or OS.get_environment("IRIS_NO_CLOTH") != "": return true
	return DisplayServer.get_name() == "headless" and OS.get_environment("IRIS_CLOTH") == ""

func sigma() -> float:                   ## areal density, kg/m²
	return float(TEXTILES.get(textile, TEXTILES["poplin"]).sigma)

func _notification(what: int) -> void:
	if what != NOTIFICATION_PARENTED or mesh != null: return
	if skip():
		# (night-1103) a SoftBody3D with NO mesh gets no Jolt space and errors "Failed to set transform … without a physics
		# space" on entering the tree (×7 per server/headless boot; bare probe). A 1-quad stand-in, no collisions — _ready
		# frees it before any physics step.
		var stub := PlaneMesh.new(); stub.size = Vector2(0.01, 0.01)
		collision_layer = 0; collision_mask = 0; mesh = stub
		return
	if not TEXTILES.has(textile): push_warning("cloth %s: unknown textile '%s' — poplin" % [name, textile]); textile = "poplin"
	var par := get_parent() as Node3D
	_xf0 = (par.global_transform * transform) if par and par.is_inside_tree() else transform
	var pm := PlaneMesh.new(); pm.size = cloth_size; pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = cells.x; pm.subdivide_depth = cells.y
	simulation_precision = 4                                     # (6 cost ~160 µs/sheet/tick incl. Jolt; 8/16 bought nothing, §3.2)
	total_mass = sigma() * cloth_size.x * cloth_size.y           # m = σ·A
	linear_stiffness = float(get_meta("stiff_override", TEXTILES[textile].stiff))
	damping_coefficient = backstop
	pressure_coefficient = 0.0                                   # (an open sheet — pressure is for closed volumes)
	collision_layer = Layers.CLOTH
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.SELF_BODY | Layers.SELF_LEGS | Layers.PLAYER_BODY | Layers.OWN_ARMS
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
	# PIN BEFORE ANY PHYSICS STEP (bug pass 4, research §3.1 #2): Jolt moves a pinned point by its velocity every substep and
	# never clears it, and Godot's pin only zeroes the inverse mass — a point pinned one step late keeps g/90 = 0.11 m/s and
	# the "pinned" edge slides off down the pole for as long as the body is awake. _ready runs inside add_child, so no
	# step can have run since the body entered its space; only if the points aren't readable yet does it wait a tick.
	_n = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	# (measured 10-28: in _ready the points still read in the MESH's own frame — Godot bakes the node's transform into them
	# on the space's next sync, zeroing every velocity as it does — so they're pinned here by their mesh-frame coordinates)
	if _points_frame() == "":
		late_pin = true
		push_warning("cloth %s: points not readable in _ready — pinning a tick late (expect pinned-point drift)" % name)
		await get_tree().physics_frame
	_pin_setup()

func _points_frame() -> String:          ## "mesh" (not baked yet) | "world" (baked) | "" (neither: unreadable)
	var lim := cloth_size * 0.5 + Vector2(0.01, 0.01)
	var inv := _xf0.affine_inverse()
	for fr in ["mesh", "world"]:
		var ok := true
		for i in [0, _n / 2, _n - 1]:
			var q: Vector3 = get_point_transform(i)
			if fr == "world": q = inv * q
			if absf(q.x) > lim.x or absf(q.y) > lim.y or absf(q.z) > 0.01: ok = false; break
		if ok: return fr
	return ""

func _pin_setup() -> void:
	# find the edge to pin from the POINTS themselves (the API's own index space — the rendered mesh's vertex order differs,
	# and Jolt welds duplicates), read in the sheet's original frame
	var inv: Transform3D = _xf0.affine_inverse() if _points_frame() == "world" else Transform3D()
	var local := PackedVector3Array(); local.resize(_n)
	var edge := -INF; var lo_x := INF; var hi_x := -INF
	for i in _n:
		local[i] = inv * get_point_transform(i)
		edge = max(edge, _edge_coord(local[i])); lo_x = minf(lo_x, local[i].x); hi_x = maxf(hi_x, local[i].x)
	_phase.resize(_n); _pinned.resize(_n); _pinned.fill(0)
	for i in _n:
		var pin := false
		match pin_edge:
			"none": pin = false
			"corners": pin = abs(local[i].y - edge) < 0.004 and (abs(local[i].x - lo_x) < 0.004 or abs(local[i].x - hi_x) < 0.004)
			_: pin = abs(_edge_coord(local[i]) - edge) < 0.004
		if pin:
			if pin_edge == "corners":                            # each corner on its own attachment (the lab moves them)
				var hn := Node3D.new(); hn.name = "Corner_%d" % corners.size(); hn.top_level = true
				add_child(hn); hn.global_position = _xf0 * local[i]; corners.append(hn)
				_attached.append([hn, PackedInt32Array([i]), PackedVector3Array([Vector3.ZERO])])
				set_point_pinned(i, true, get_path_to(hn))
			else: set_point_pinned(i, true)
			_pinned[i] = 1; _edge_pins.append(i); _edge_at.append(_xf0 * local[i])   # (where the sheet put it, in the world)
		else: _free.append(i)
		_phase[i] = local[i].x * 2.3 + local[i].y * 1.7           # the travelling ripple
		_anchor += _xf0 * local[i]
	_anchor /= float(max(1, _n))
	for q in _edge_at: _pole_c += q
	_pole_c /= float(maxi(1, _edge_at.size()))
	# the grid (in the sheet's own frame) → each point's four neighbours, so _air can take its normal every tick
	var top_y := -INF
	for i in _n: top_y = maxf(top_y, local[i].y)
	var ncol := 0
	for i in _n: if abs(local[i].y - top_y) < 0.004: ncol += 1
	ncol = maxi(ncol, 2)
	var nrow: int = maxi(2, _n / ncol)
	var hx: float = cloth_size.x / float(ncol - 1); var hy: float = cloth_size.y / float(nrow - 1)
	var grid := {}
	for i in _n: grid[Vector2i(roundi((local[i].x + cloth_size.x * 0.5) / hx), roundi((local[i].y + cloth_size.y * 0.5) / hy))] = i
	_nb.resize(_n * 4)
	for i in _n:
		var g := Vector2i(roundi((local[i].x + cloth_size.x * 0.5) / hx), roundi((local[i].y + cloth_size.y * 0.5) / hy))
		_nb[i * 4] = grid.get(g + Vector2i(-1, 0), i); _nb[i * 4 + 1] = grid.get(g + Vector2i(1, 0), i)
		_nb[i * 4 + 2] = grid.get(g + Vector2i(0, -1), i); _nb[i * 4 + 3] = grid.get(g + Vector2i(0, 1), i)

func _edge_coord(v: Vector3) -> float:
	match pin_edge:
		"left": return -v.x
		"right": return v.x
	return v.y

func _physics_process(delta: float) -> void:
	if _n == 0: return
	var t0 := Time.get_ticks_usec()
	_move_attached()
	_air(delta)
	var t1 := Time.get_ticks_usec()
	_hands_push(delta)
	_hold_edge_pins()
	var us := Time.get_ticks_usec() - t0
	_PERF.add("cloth_hands", Time.get_ticks_usec() - t1)
	var f := Engine.get_physics_frames()                        # (tests, T8) ALL sheets' cost per physics tick: a true mean
	if f != _cost_frame:
		if _cost_frame >= 0: cost_sum_us += _cost_acc; cost_ticks += 1
		_cost_frame = f; _cost_acc = 0
	_cost_acc += us
	if _perf_key == "": _perf_key = "cloth/" + str(name)
	_PERF.add("cloth", us); _PERF.add(_perf_key, us)

## ATTACHED POINTS FOLLOW EVERY PHYSICS TICK (bug pass 4, research §3.1 #4): Godot moves a soft body's attached pins only
## on RENDERED frames (frame_pre_draw) — a grabbed patch stepped whenever rendering ran slower than 90 Hz physics, and on a
## headless peer it never moved at all. Each tick every attached point goes to (its node's transform × its offset), the
## same target the engine uses on render frames.
var _attached: Array = []                ## [node, PackedInt32Array idx, PackedVector3Array offsets in the node's frame]
func _move_attached() -> void:
	if _attached.is_empty(): return
	var rid := get_physics_rid()
	for a in _attached:
		var hn: Node3D = a[0]
		if not is_instance_valid(hn): continue
		var xf := hn.global_transform; var idx: PackedInt32Array = a[1]; var off: PackedVector3Array = a[2]
		for k in idx.size(): PhysicsServer3D.soft_body_move_point(rid, idx[k], xf * off[k])

## (fix9d2-1128) the EDGE pins are held at their spot too: Jolt solves the points in WORLD coordinates, and 800 m from the
## origin (tmove9d) float32 noise gives a pinned point a creep nothing clears — the banners slid 25 mm in one cloth suite
## (< 1 mm at the origin). Only CREEP (0.1 mm – 5 cm) is put back: before the first sync the points still read in the mesh's
## frame (metres off — see _ready), and that must not be "corrected". (f9dm-1128) ONLY on a tick that already read the points
## (the air / the hands): reading every point of every pinned cloth EVERY tick made textile overrun its 300 s and cost every
## banner in the world (harness unit/cloth_pin_cost_unit P1); creep of µm per tick doesn't need every tick.
func _hold_edge_pins() -> void:
	if _edge_pins.is_empty() or pin_edge == "corners" or _pos_frame != Engine.get_physics_frames(): return
	var rid := get_physics_rid()
	for k in _edge_pins.size():
		var d2 := _pos[_edge_pins[k]].distance_squared_to(_edge_at[k])
		if d2 > 1e-8 and d2 < 0.0025: PhysicsServer3D.soft_body_move_point(rid, _edge_pins[k], _edge_at[k])

var _perf_key := ""
## every point's world position, read ONCE per tick (shared by the air and the hands — each read is a server call)
var _pos := PackedVector3Array()
var _pos_frame := -1
func _read_points() -> void:
	var f := Engine.get_physics_frames()
	if _pos_frame == f: return
	_pos_frame = f
	if _pos.size() != _n: _pos.resize(_n)
	for i in _n: _pos[i] = get_point_transform(i)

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

static var cost_sum_us := 0             ## (tests) µs spent by every sheet's script, summed over cost_ticks physics ticks
static var cost_ticks := 0
static var _cost_frame := -1
static var _cost_acc := 0
static var _all_hands: Array = []        ## every hand this peer knows, gathered ONCE per physics tick for all sheets
static var _all_hands_frame := -1        ##   (per sheet it cost ~28 µs/tick just to find nobody near — bug pass 4, measured)
func _hand_points() -> Array:            ## [[key, centre]] of every hand near this sheet
	var f := Engine.get_physics_frames()
	if _all_hands_frame != f:
		_all_hands_frame = f; _all_hands = []
		var me = Net.world.player if Net.world else null
		if me and me.has_method("get_pose"):
			var pose: Dictionary = me.get_pose()
			for sd in ["left", "right"]:
				if not pose.has(sd): continue
				var px: Transform3D = pose[sd]
				_all_hands.append(["vr:%d" % (0 if sd == "left" else 1), px * Vector3(-0.015 if sd == "left" else 0.015, 0, -0.045)])   # (= its grab handle id: a hand doesn't shove what it holds)
		for rh in get_tree().get_nodes_in_group("remote_hand"):
			if not (rh is CollisionObject3D) or (rh as CollisionObject3D).collision_layer == 0: continue
			_all_hands.append([str(rh.get_instance_id()), (rh as Node3D).global_position])
	var out := []
	var reach: float = max(cloth_size.x, cloth_size.y) + 0.4
	for h in _all_hands: if (h[1] as Vector3).distance_to(_anchor) < reach: out.append(h)
	return out

func _hands_push(delta: float) -> void:
	if delta <= 0.0: return
	var hands := _hand_points()
	if hands.is_empty():                                         # nobody's hand near this sheet: nothing to do (cost)
		_prev.clear(); _hand_prev.clear(); return
	_read_points()
	if _prev.size() != _n:                                       # a hand just arrived: point velocities start from here
		_prev = _pos.duplicate()
	_quiet = false; _quiet_t = 0.0                               # a hand near: the air stays on (it's what settles a slapped sheet)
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
			if _pinned[i]: continue                                  # (held in some hand: Jolt refuses impulses on pinned points)
			var p := _pos[i]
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
			push(i, nrm * dv * mp)
			touched += 1
	for k in _hand_prev.keys(): if not seen.has(k): _hand_prev.erase(k)
	_prev = _pos.duplicate()

## a closed hand at `pos`: pin the free points within reach to it (returns how many). hid = who (e.g. "vr:1")
func grab(hid: String, pos: Vector3, r := 0.07) -> int:
	release(hid)
	var idx := PackedInt32Array()
	var best := -1; var bd := INF
	for i in _free:
		if _pinned[i]: continue                                     # (already in the other hand)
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
	var off := PackedVector3Array()
	for i in idx:
		set_point_pinned(i, true, get_path_to(hn)); _pinned[i] = 1; off.append(get_point_transform(i) - cen)
	wake()
	hn.global_position = pos
	handles[hid] = {"node": hn, "idx": idx}
	_attached.append([hn, idx, off])
	return idx.size()

func move_handle(hid: String, pos: Vector3) -> void:
	if handles.has(hid): (handles[hid].node as Node3D).global_position = pos

func release(hid: String) -> void:
	if not handles.has(hid): return
	var h: Dictionary = handles[hid]; handles.erase(hid)
	for i in h.idx:
		set_point_pinned(i, false); _pinned[i] = 0
	_attached = _attached.filter(func(a): return a[0] != h.node)
	wake()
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

## AIR ON THE SHEET — bug pass 2 #3 put the drag on the air RELATIVE to the cloth (it used to push with the wind's speed
## alone, so a sheet's own motion met no air at all and the fan flag circled its pole forever). Bug pass 4 (research §4.1
## #2, T.4.3) makes it a real flat-plate air model, per point:
##   u = w − v_point (relative air), split along the point's normal n (from its 4 grid neighbours) and the sheet's surface:
##   face-on   F_n = ½ρ·C_n·A_pt·|u_n|·u_n   (C_n 1.2)      edge-on   F_t = ½ρ·C_t·A_pt·|u_t|·u_t   (C_t 0.02)
## A_pt/m_pt = 1/σ (Godot gives every point total_mass/N, so the air uses the same area/N), so per unit mass the air is
## ½ρC/σ — the textile is σ: chiffon's face-on "drag length" 2σ/ρC_n is 3.6 cm, denim's 54 cm (§T.4.1).
## NEVER OVERSHOOTS (T.4.3): applied as an implicit (backward-Euler) impulse Δv = u·β/(1+β), β = ½ρC|u|Δt/σ — it can at most
## carry the point all the way to the air's speed, never past it. This REPLACES the old 3×-weight force cap, which made
## chiffon stream like a heavy fabric (and without it the explicit drag went unstable for chiffon at fan speed).
## The ambient breeze ripples (±35 % turbulence along a travelling phase); a blower (extra_wind) is a steady jet.
## STILL AIR LETS IT SLEEP (§4.1 #6): every apply_impulse wakes a Jolt body (even a zero one), and sleep is what ends the
## last millimetres of motion — so with no wind and a sheet that's come to rest, nothing is applied (a hand, a grab or a
## hit wakes the air again).
const AIR_EVERY_NEAR := 2
const AIR_EVERY_FAR := 6
var _stagger := randi() % 6
var _near_t := -1.0; var _near := true
func _player_near() -> bool:             ## a player's head within ~4 m (checked twice a second)
	if _t - _near_t < 0.5: return _near
	_near_t = _t; _near = false
	var me = Net.world.player if Net.world else null
	if me and me is Node3D and (me as Node3D).global_position.distance_to(_anchor) < 4.0 + cloth_size.length(): _near = true
	if not _near:
		for rh in get_tree().get_nodes_in_group("remote_hand"):
			if (rh as Node3D).global_position.distance_to(_anchor) < 4.0: _near = true; break
	return _near
const REST_V := 0.015                    ## m/s mean point speed: below it, in still air, rest friction takes over
const REST_DAMP := 6.0                   ## Jolt damping (1/s) while resting — see REST FRICTION in _air (bug pass 6: was 2.0)
const QUIET_V := 0.004                   ## m/s mean point speed below which a still-air sheet counts as at rest
var _last := PackedVector3Array()        ## each point last tick (its velocity)
var _last_frame := -1
var _quiet := false
var _quiet_t := 0.0
var mean_speed := 0.0                    ## (tests) mean free-point speed last tick it was measured
var impulses := 0                        ## (tests) air impulses applied (the cloth lab reads + zeroes it)
func wake() -> void:
	if _quiet: _lz_valid = false; _e_valid = false              # (the guards' predictions are stale after a rest)
	_quiet = false; _quiet_t = 0.0

var _every := AIR_EVERY_NEAR
func _air(delta: float) -> void:
	_t += delta
	if _free.is_empty() or delta <= 0.0 or not air: return
	var f0 := Engine.get_physics_frames()                       # (cheap early-out on the ticks between air steps)
	if not _quiet and _last_frame >= 0 and (f0 + _stagger) % _every != 0 and f0 - _last_frame < _every: return
	var wb := wind * (1.0 - gust * 0.5 + gust * 0.5 * sin(_t * 0.7) * sin(_t * 1.9 + 1.0))
	var we: Vector3 = extra_wind.call(_anchor) if extra_wind.is_valid() else Vector3.ZERO
	if not _WindSources.sources.is_empty(): we += _WindSources.wind_at(_anchor)   # (fire5a) flame jets' wash: ONE wind system
	var still := wb.length() < 0.05 and we.length() < 0.05
	var f := Engine.get_physics_frames()
	if still and _quiet and f % 4 != 0: return                  # resting in still air: just look every 4th tick for motion
	# COST (research §4.3 T8: ≤ 0.5 ms/tick for ALL cloth): every point every tick measured 0.24–0.43 ms PER SHEET on the
	# server. The air is an implicit (never-overshoot) update, stable at any step, so it runs every AIR_EVERY_NEAR ticks
	# within reach of a player (or in a blower's jet) and every AIR_EVERY_FAR otherwise, with that many ticks' worth of
	# impulse; sheets are staggered so they don't all land on one tick.
	if not (still and _quiet):
		_every = AIR_EVERY_NEAR if (we.length() > 2.0 or _player_near()) else AIR_EVERY_FAR
		if (f + _stagger) % _every != 0 and _last_frame >= 0 and f - _last_frame < _every: return
	_read_points()
	if _last.size() != _n or _last_frame < 0:
		_last = _pos.duplicate(); _last_frame = f; return
	var dt_v: float = maxf(1.0, float(f - _last_frame)) * delta  # (the velocity is over the ticks since the last look)
	delta = dt_v                                                 # (and the impulse is for that whole interval)
	if still and _quiet:
		var moved := 0.0
		for i in _free: moved = maxf(moved, _pos[i].distance_squared_to(_last[i]))
		_last = _pos.duplicate(); _last_frame = f; _lz_valid = false; _e_valid = false
		if moved > 1e-5 * 1e-5: wake()                           # it moved AT ALL — Jolt hasn't slept it (the solver keeps a stir
		                                                         # going; measured: waking only at 1 cm/s let it pump back up;
		                                                         # bug pass 6: so did waking at Jolt's 3 cm/s sleep speed — with
		                                                         # the guard off the pole spin grows e-fold every ~0.27 s)
		return
	var mp: float = total_mass / float(_n)
	var k: float = 0.5 * RHO / sigma() * delta                   # β per (C·|u|)
	var ripple := wb.length() > 0.05
	var sp := 0.0
	# pass 1: every free point's velocity (+ the sheet's spin about its pole, for the guard below)
	if _vel.size() != _n: _vel.resize(_n)
	var lz := 0.0; var iz := 0.0
	for i in _free:
		if _pinned[i]: continue
		var v: Vector3 = (_pos[i] - _last[i]) / dt_v
		_vel[i] = v; sp += v.length()
		if pole_guard:
			var r: Vector3 = _pos[i] - _pole_c
			lz += r.z * v.x - r.x * v.z; iz += r.x * r.x + r.z * r.z
	var dw := 0.0                                                # the spin to take back out (rad/s), see POLE GUARD
	if pole_guard:
		var gain: float = absf(lz) - absf(_lz_expect)
		if _lz_valid and handles.is_empty() and gain > 0.0 and gain < POLE_GUARD_CAP * float(_free.size()) * delta * 90.0 and iz > 1e-6:
			dw = -signf(lz) * gain / iz
			guard_removed += gain / float(_free.size())
		_lz_valid = true
	var dl_applied := 0.0
	var ke := 0.0; var pe := 0.0; var de_applied := 0.0; var es := 1.0
	if energy_guard:                                             # ENERGY GUARD (see below): this tick's energy vs the prediction
		for i in _free:
			if _pinned[i]: continue
			ke += 0.5 * _vel[i].length_squared(); pe += 9.80665 * _pos[i].y
		var egain: float = (ke + pe) - _e_expect
		if _e_valid and handles.is_empty() and egain > 0.0 and egain < ENERGY_GUARD_CAP * float(_free.size()) * delta * 90.0 and ke > 1e-9:
			es = sqrt(maxf(0.0, 1.0 - egain / ke)); energy_removed += egain / float(_free.size())
		_e_valid = true
	# pass 2: the air (+ the guard's counter-spin), ONE impulse per point.
	# THE STEP: per component (face-on along n, edge-on along the surface) the relative air s = w − v obeys
	# ds/dt = −a − c|s|s, a = everything else accelerating the point (gravity, the sheet pulling on it), c = ½ρC/σ. Solved
	# implicitly (backward Euler on the INTERVAL MEANS) from b = w − v̄ − aΔ, the next interval's mean relative air if
	# there were no air:  s' = b·2/(1 + √(1 + 4cΔ|b|))  — exact terminal speed at any Δ, never overshoots — and the
	# impulse (at the interval's start, so it shifts that whole mean) is the difference the air makes, b − s'. `a` is
	# MEASURED (the change of mean velocity since last time, minus the air impulse given then): a falling sheet gets g,
	# one resting on a floor or hanging still gets ~0 (no phantom lift). Without the aΔ term the mean lagged gravity and
	# chiffon fell 44 % too fast at a 4-tick step; with the end-of-interval form it fell 50 % too slow (both measured).
	if _vprev.size() != _n:
		_vprev = _vel.duplicate(); _dvlast.resize(_n); _dvlast.fill(Vector3.ZERO); _acc.resize(_n); _acc.fill(Vector3.ZERO)
	var inv_dt: float = 1.0 / delta
	var w0: Vector3 = we + wb; var t6: float = _t * 6.0
	var kn4: float = 4.0 * k * C_N; var kt4: float = 4.0 * k * C_T; var km4: float = 2.0 * k * (C_N + C_T)
	for i in _free:
		if _pinned[i]: continue
		var p := _pos[i]
		var v: Vector3 = _vel[i]
		# (only its VERTICAL part, between free fall and none, smoothed: the gravity lag is what biased the drop; sideways
		#  it's the solver's jitter, which mustn't turn into air impulses that pump it — measured: a 2–4 mm/s stir)
		var ay: float = clampf((v.y - _vprev[i].y - _dvlast[i].y) * inv_dt, -9.80665, 0.0)
		ay = lerpf(_acc[i].y, ay, 0.5); _acc[i] = Vector3(0.0, ay, 0.0)
		var acc := Vector3(0.0, ay, 0.0)
		_vprev[i] = v
		var b: Vector3 = (w0 + wb * (0.35 * sin(t6 + _phase[i])) if ripple else w0) - v - acc * delta
		var j4 := i * 4
		var nrm: Vector3 = (_pos[_nb[j4 + 1]] - _pos[_nb[j4]]).cross(_pos[_nb[j4 + 3]] - _pos[_nb[j4 + 2]])
		var dv: Vector3
		var nl2 := nrm.length_squared()
		if nl2 > 1e-10:
			nrm /= sqrt(nl2)
			var bn: float = b.dot(nrm); var bt: Vector3 = b - nrm * bn
			dv = nrm * (bn * (1.0 - 2.0 / (1.0 + sqrt(1.0 + kn4 * absf(bn))))) + bt * (1.0 - 2.0 / (1.0 + sqrt(1.0 + kt4 * bt.length())))
		else:                                                    # a crumpled point (no clear face): the mean of the two
			dv = b * (1.0 - 2.0 / (1.0 + sqrt(1.0 + km4 * b.length())))
		if pole_guard:
			var r: Vector3 = p - _pole_c
			if dw != 0.0: dv += Vector3(r.z, 0.0, -r.x) * dw         # a rigid counter-turn about the pole (ŷ × r)
			dl_applied += r.z * dv.x - r.x * dv.z
		if energy_guard:
			if es < 1.0: dv += v * (es - 1.0)                        # the solver's extra energy out (every velocity scaled)
			de_applied += v.dot(dv) + 0.5 * dv.length_squared()
		_dvlast[i] = dv
		if dv.length_squared() < 1e-14: continue
		PhysSafe.point_impulse(self, i, dv * mp, "cloth.gd:_air"); impulses += 1
	if pole_guard:                                               # what the spin SHOULD be next tick: now + what we (and the hands)
		var c4: float = pow(maxf(0.0, 1.0 - damping_coefficient * delta / float(simulation_precision)), float(simulation_precision))
		_lz_expect = (lz + dl_applied) * c4                    # applied, decayed by Jolt's damping; _hands_push adds its share
	if energy_guard:
		var c4e: float = pow(maxf(0.0, 1.0 - damping_coefficient * delta / float(simulation_precision)), 2.0 * float(simulation_precision))
		_e_expect = pe + (ke + de_applied) * c4e
	_last = _pos.duplicate(); _last_frame = f
	mean_speed = sp / float(maxi(1, _free.size()))
	# REST FRICTION: real woven cloth loses energy inside itself (bending/shear hysteresis — denim's KES 2HB ≈ its whole
	# bending rigidity, research T.2), which is what kills the last small wobbles in still air; Godot's cloth has none. In
	# STILL air, once the sheet is down to a slow stir (< REST_V mean), Jolt's damping goes up to REST_DAMP; any wind, hand
	# or hit puts the backstop back. (Measured need: the pole flag's last 2–4 mm/s stir in still air sometimes kept it
	# above 1 cm/s for 15 s+; the breeze and the fan never see this.)
	# (bug pass 6, measured — textile P2 / cloth C7, 3 of 9 slaps stirring 2–14 mm/s for 28–35 s+): on a sheet folded round
	# its pole Jolt's solver feeds spin at a steady ~0.064 m/s² (logged with every script impulse OFF: speed + Lz rise in a
	# straight line); the POLE GUARD takes it back out every look, so the stir is a sawtooth whose top is set by feed ÷ damping:
	# at 2.0/s the stir's terminal speed ≈ 0.064/2 = 3.2 cm/s, its peaks stayed over the 1 cm/s at-rest line and it never went
	# quiet. At 6.0/s ≈ 1 cm/s: 6/6 slaps settle in 1.8–1.9 s (was 3/6 stuck in the same runs), breeze→still 1.2–1.9 s (was
	# 1.4–4.2). 6/s = an e-fold of 0.17 s on a stir already under 1.5 cm/s; how fast REAL flag nylon kills its last mm/s is
	# UNSOURCED (ESTIMATE — research T.2 only says hysteresis exists). Only ever applied below REST_V in still air, no hands.
	var want_damp: float = REST_DAMP if (still and mean_speed < REST_V and handles.is_empty()) else backstop
	if damping_coefficient != want_damp: damping_coefficient = want_damp
	var vmax := 0.0
	for i in _free: if not _pinned[i]: vmax = maxf(vmax, _vel[i].length_squared())
	if still and mean_speed < QUIET_V and vmax < 0.01 * 0.01:
		_quiet_t += delta
		if _quiet_t > 0.5: _quiet = true                         # half a second at rest: stop touching it, let Jolt sleep it
	else: _quiet_t = 0.0

## POLE GUARD (bug pass 4 — the fan flag's circling, measured). A sheet pinned along a VERTICAL line has no restoring torque
## about it (gravity is vertical, the pins sit on the axis), so the only physical things that change its spin about the pole
## are the air, hands, hits and the pole itself. Jolt's XPBD solver does not conserve angular momentum (Dahl & Bargteil
## 2019) and, once the sheet folds round its pin line, it FEEDS spin in at a steady rate: in-game after a breeze, with the
## pole collider + the 0.4 backstop + this air model, the flag kept orbiting its pole at 0.16 m/s with its angular momentum
## constant for 30 s; backstops 0.6/0.8/1.5 the same (1.0 settled once — chance). The guard is a one-axis version of their
## global momentum fix: each tick it predicts the spin from last tick's spin + every impulse this script applied (minus
## Jolt's damping); any GAIN beyond that, up to POLE_GUARD_CAP per point per tick (≈10× the measured injection — a real
## hit or slap is far bigger and is left alone), is the solver's, and is taken back out as a rigid counter-turn. Losses
## are never touched; it's off while a hand holds the sheet (the hand's torque isn't measured).
const POLE_GUARD_CAP := 0.002            ## m²/s per point per tick (per unit mass) — measured injection ≈ 0.00016
var pole_guard := false                  ## set for a flag on a vertical pole (force_fields)
var guard_removed := 0.0                 ## (tests) total spin the guard has removed, per point
var _pole_c := Vector3.ZERO
var _lz_expect := 0.0
var _lz_valid := false
var _vel := PackedVector3Array()
var _vprev := PackedVector3Array()       ## each point's velocity at the last air step
var _dvlast := PackedVector3Array()      ## …and the air impulse (Δv) it was given then
var _acc := PackedVector3Array()         ## its smoothed non-air acceleration
## ENERGY GUARD (same reasoning, every mode): with the pins fixed, gravity conservative and the air + hands accounted, the
## sheet's energy (½v² + g·y per point) can only FALL between ticks — a gain under ENERGY_GUARD_CAP is the solver's, removed
## by scaling the velocities down. (Measured need: with the spin guard alone the flag stopped orbiting but kept a
## 0.5–2 cm/s stir in still air that never settled.)
const ENERGY_GUARD_CAP := 0.001          ## J/kg per point per tick (the orbit's measured feed ≈ 0.0001)
var energy_guard := false
var energy_removed := 0.0
var _e_expect := 0.0
var _e_valid := false

## an impulse on one point that the pole guard knows about (hands, tests)
func push(i: int, j: Vector3) -> void:
	if _pinned[i]: return
	PhysSafe.point_impulse(self, i, j, "cloth.gd:push")
	if pole_guard and _n > 0:
		var r: Vector3 = get_point_transform(i) - _pole_c; var dv: Vector3 = j / (total_mass / float(_n))
		_lz_expect += r.z * dv.x - r.x * dv.z
	if energy_guard and _n > 0 and _vel.size() == _n:
		var dv2: Vector3 = j / (total_mass / float(_n))
		_e_expect += _vel[i].dot(dv2) + 0.5 * dv2.length_squared()
	wake()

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
	return {"points": _n, "centre": c / max(1, _n), "lowest": lo, "held": held_points(), "touched": touched,
		"textile": textile, "sigma": sigma(), "mass": total_mass, "pins": _edge_pins.size(), "pin_drift": pin_drift(),
		"late_pin": late_pin, "quiet": _quiet, "mean_speed": mean_speed, "damping": damping_coefficient, "pole_guard": pole_guard,
		"guard_removed": guard_removed, "energy_guard": energy_guard, "energy_removed": energy_removed,
		"all_cloth_us_per_tick": float(cost_sum_us) / float(maxi(1, cost_ticks)), "cost_ticks": cost_ticks}

## (tests, research §4.3 T1) the farthest any rail/pole pin has moved from where it was pinned, metres
func pin_drift() -> float:
	var d := 0.0
	for k in _edge_pins.size():
		if pin_edge == "corners": continue                         # (corner attachments are MEANT to be moved)
		d = maxf(d, get_point_transform(_edge_pins[k]).distance_to(_edge_at[k]))
	return d
