extends "res://scripts/prop.gd"
## A BOW (Zeke 10-23: "a person could use a bow and arrow and have to aim like in Blade & Sorcery").
## A real prop (pick it up like anything). BLADE & SORCERY-STYLE (Zeke 10-23; research bs_archery_2026-10-23 — numbers
## from Valve's Longbow, BSD-3):
##  · VR: hold the bow in one hand; hold a real ARROW (arrow_item.gd — the rack, or reach behind your shoulder) in the
##    other; bring its back end within SNAP_M of the string ⇒ it CLICKS on (keep gripping — that hand now holds the
##    string). Pull back (≤ DRAW_MAX): the arrow lies on the line from your string hand through the arrow rest, that's
##    your aim. Let go ⇒ it flies at V_MAX·(draw/DRAW_MAX)^0.8. Let go under MIN_DRAW ⇒ the arrow STAYS on the string
##    (grip the string again to draw). Buzz every cm, a stop at full draw, a 4-pulse twang on the bow hand.
##  · Desktop: hold the bow (E), hold LEFT CLICK to draw (full in ~1.2 s), release to shoot where you look.
## Bow local frame: grip at the origin, limbs along ±Y, arrows fly along −Z, the string sits on +Z.

const V_MAX := 55.0                    # (old cap — speed now comes from the bow's stored energy below)
const BOW_E_FULL := 51.5               # J stored at full draw: 40 lb recurve @ 28", 0.95 ft·lb per lb (ATARN / Kooi)
const BOW_H := 0.95                    # hysteresis: energy the limbs give back (Meyer: compound 0.96; recurve ~0.95)
const BOW_VMASS := 0.006               # kg Klopsteg virtual mass of limbs + string (modern recurve fit, research §2)
const DRAW_MAX := 0.55
const MIN_DRAW := 0.08
const SNAP_M := 0.08
const ARROW_LEN := 0.78
const TIP_Y := 0.63                    # (round 3: Zeke's Meshy recurve — the string ends + brace height measured on the model)
const TIP_Z := 0.135
const STRING_Z := 0.14
const MODEL := "res://props/bow/bow.glb"
const ARROW_MODEL := "res://props/arrow/arrow.glb"
var drawing_hand: Node3D = null        # VR: the palm holding the string
var loaded := false                    # an arrow is on the string
var held_by_test := false              # (headless tests stand in for a hand)
var _last_cm := 0
var desk_draw := -1.0                  # desktop: 0..1 while drawing, −1 = not
var _string: MeshInstance3D
var _im: ImmediateMesh
var _nocked: Node3D
# ── TWO-HAND BOW (Zeke+Vale P0 10-26 "violent jitter"; research bow_archery_math_2026-10-26.md §0/§6). The arrow + the
# bow's pose while drawn come from ONE source: both TRACKED hands sampled in the same tick, expressed in the bow hand's
# frame (old: the lagging bow body vs the live palm ⇒ ~13° arrow swing at nock when both hands moved together).
const REST_X := 0.035                  # riser half-width 0.0285 + shaft r 0.004 + 2 mm (measured bow.glb) — never inside the wood
const REST_Y := 0.04
const ALIGN_D := 0.12                  # draw at which the bow is fully turned onto the two-hand line (blends in from 0)
var sigma := 0.0                       # which side of the riser the arrow lies on (bow-local x sign), locked at nock
var _s_f := Vector3.INF                # the string hand in the bow-hand frame, 1€-filtered
var _s_dx := Vector3.ZERO
var _arrow_local := Transform3D()      # the nocked arrow in the BOW's frame (what you see = what flies)
var _draw_d := 0.0

func _init() -> void:
	material_name = "wood"
	# round 3: Zeke's Meshy recurve bow is the LOOK (its modelled string removed — I draw the string); colliders = its COL_ slabs
	model_path = MODEL; mass_kg = 1.0

func _ready() -> void:
	super._ready()
	grips = [{"at": Vector3.ZERO, "curl": Vector2(0.95, 0.85), "reach": 0.25}]   # grab it anywhere near the middle → hand on the riser (B&S)
	second_hand_grab = SecondHandGrab.IGNORE          # your other hand draws the STRING, it doesn't grab the bow
	add_to_group("bow")
	_im = ImmediateMesh.new()
	_string = MeshInstance3D.new(); _string.mesh = _im
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color(0.95, 0.93, 0.85)
	_string.material_override = sm; add_child(_string); Solid.decor(_string)
	_nocked = Node3D.new(); add_child(_nocked); _nocked.visible = false
	var shaft: Node3D = load(ARROW_MODEL).instantiate()                   # the arrow on the string (nock at the string, tip −Z)
	shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, 0, -ARROW_LEN * 0.5)
	for c in shaft.find_children("COL_*", "MeshInstance3D", true, false): c.queue_free()
	_nocked.add_child(shaft); Solid.decor(shaft)
	_draw_string(Vector3(0, 0, STRING_Z))

func _draw_string(nock_local: Vector3) -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	_im.surface_add_vertex(Vector3(0, TIP_Y, TIP_Z)); _im.surface_add_vertex(nock_local); _im.surface_add_vertex(Vector3(0, -TIP_Y, TIP_Z))
	_im.surface_end()

func nock_world() -> Vector3:
	return global_transform * Vector3(0, 0, STRING_Z)

## the arrow side, as the archer SEES it: Settings archery/rest_side "draw_hand" (Zeke 10-26, the thumb-draw
## tradition — right-hand bow, left-hand draw ⇒ arrow on the LEFT) or "bow_hand" (Western 3-finger draw).
## Converted to the bow's own x so it holds with the bow canted or upside down.
func _pick_sigma(hand: Node3D) -> float:
	var left := str(hand.get("tracker")) == "left_hand" if hand.get("tracker") != null else false
	var view_side := -1.0 if left else 1.0
	if str(Settings.get_value("archery", "rest_side")) == "bow_hand": view_side = -view_side
	var head_x := Vector3.RIGHT
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam: head_x = cam.global_basis.x
	var sx: float = global_basis.x.dot(head_x)
	return view_side * (1.0 if sx >= 0.0 else -1.0)

## 1€ filter (Casiez 2012) on the string hand's position in the bow-hand frame: kills tracker micro-jitter at rest,
## barely lags a real pull. min_cutoff 1 Hz, β 0.5, d_cutoff 1 Hz.
func _one_euro(x: Vector3, dt: float) -> Vector3:
	if _s_f == Vector3.INF or dt <= 0.0: _s_f = x; _s_dx = Vector3.ZERO; return x
	var a_d := _alpha(1.0, dt)
	_s_dx = _s_dx.lerp((x - _s_f) / dt, a_d)
	var cutoff := 1.0 + 0.5 * _s_dx.length()
	_s_f = _s_f.lerp(x, _alpha(cutoff, dt))
	return _s_f

static func _alpha(cutoff: float, dt: float) -> float:
	var tau := 1.0 / (TAU * cutoff)
	return 1.0 / (1.0 + tau / dt)

## pure geometry. F = the bow hand's frame (where the bow would be held), s = the string hand IN F.
## → {bow: the bow's transform while drawn (turned onto the two-hand line, roll from the bow hand), d: draw,
##    arrow: the arrow in the bow's frame (nock on the string, shaft on the rest at side sg)}
static func two_hand_pose(F: Transform3D, s: Vector3, sg: float, prev_up := Vector3.UP) -> Dictionary:
	var d: float = clamp(s.z - STRING_Z, 0.0, DRAW_MAX)
	var bow := F
	if s.z > STRING_Z - 0.03:                                   # hand behind the string: aim along the hands (else freeze)
		var line := -s                                          # from the string hand to the grip, in F
		line.y = line.y                                         # (vertical offsets aim too)
		if line.length() > 0.05:
			var f_loc := line.normalized()
			var w: float = smoothstep(0.0, ALIGN_D, d)
			var fwd_l := (Vector3.FORWARD.lerp(f_loc, w)).normalized()
			var up_l := Vector3.UP - fwd_l * Vector3.UP.dot(fwd_l)
			if up_l.length() < 0.2: up_l = prev_up
			var b := Basis.looking_at(fwd_l, up_l.normalized())
			bow = Transform3D(F.basis * b, F.origin)
	# the shaft lies PARALLEL to the bow's axis, beside the riser (a toe-in toward the rest flew 2° off the sight line:
	# 30 cm wide at 9 m — measured nocktest 10-26). The nock pulls the string 3.5 cm aside; invisible at arm's length.
	var nock := Vector3(sg * REST_X, REST_Y, STRING_Z + d)
	var rest := Vector3(sg * REST_X, REST_Y, 0.0)
	var a := (rest - nock).normalized()
	var up := Vector3.UP - a * Vector3.UP.dot(a)
	return {"bow": bow, "d": d, "arrow": Transform3D(Basis.looking_at(a, up.normalized()), nock)}

## OFFLINE TEST (rig_iris "call"): move both hands TOGETHER (fixed relative pose) through translations + yaw + roll and
## report how much the arrow moves IN THE BOW'S FRAME (must be ~0) + the side + NaN/flip checks
func geom_check() -> Dictionary:
	var worst_deg := 0.0; var worst_d := 0.0; var nan := false
	var res := {}
	for draw in [0.10, 0.50]:
		var s_loc := Vector3(0.0, -0.01, STRING_Z + draw)
		var ref: Dictionary = {}
		for k in 60:
			var F := Transform3D(Basis(Vector3.UP, k * 0.05) * Basis(Vector3.FORWARD, k * 0.11) * Basis(Vector3.RIGHT, sin(k * 0.3)),
				Vector3(k * 0.025, 1.2 + 0.1 * sin(k), -k * 0.01))
			var p := two_hand_pose(F, s_loc, -1.0)
			var arrow_world: Transform3D = p.bow * p.arrow
			var dir_in_hand: Vector3 = F.basis.inverse() * (-arrow_world.basis.z)
			if is_nan(dir_in_hand.x) or is_nan(p.d): nan = true
			if ref.is_empty(): ref = {"dir": dir_in_hand, "d": p.d}
			worst_deg = max(worst_deg, rad_to_deg(dir_in_hand.angle_to(ref.dir)))
			worst_d = max(worst_d, abs(p.d - ref.d))
	# side: left draw hand ⇒ the rest is at −x in the bow's frame when the bow is upright and faces away from the eyes
	var pl := two_hand_pose(Transform3D(), Vector3(0, 0, STRING_Z + 0.4), -1.0)
	res["side_left_x"] = (pl.arrow as Transform3D).origin.x
	# roll/pitch sweep: forward never flips against the two-hand line, never NaN
	var flips := 0
	for roll in range(0, 360, 15):
		for pitch in [-80.0, 0.0, 80.0]:
			var F := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Basis(Vector3.FORWARD, deg_to_rad(roll)), Vector3.ZERO)
			var p := two_hand_pose(F, Vector3(0.0, 0.0, STRING_Z + 0.4), 1.0)
			var bf: Vector3 = -(p.bow as Transform3D).basis.z
			if is_nan(bf.x) or bf.dot(-F.basis.z) < 0.9: flips += 1
	# hand in FRONT of the string: the bow keeps the hand's pose (no reversed aim)
	var pf := two_hand_pose(Transform3D(), Vector3(0, 0, STRING_Z - 0.08), 1.0)
	res["front_frozen"] = (pf.bow as Transform3D).basis.is_equal_approx(Basis())
	res.merge({"worst_deg": worst_deg, "worst_d": worst_d, "nan": nan, "flips": flips})
	return res

func _held() -> bool:
	return is_picked_up() or desktop_held or held_by_test

## VR: an ARROW held in the other hand, its nock end at the string ⇒ it clicks on; that hand now holds the string
func try_nock_item(item: Node, hand: Node3D) -> bool:
	if not _held() or loaded or drawing_hand != null: return false
	if item.nock_point().distance_to(nock_world()) > SNAP_M: return false
	if item.forward().dot(-global_transform.basis.z) < 0.5: return false     # pointing the right way (toward the target)
	item.return_home()                                    # the real one goes back to the rack; the bow shows its own
	loaded = true; drawing_hand = hand; _last_cm = 0; sigma = _pick_sigma(hand); _s_f = Vector3.INF
	_nocked.visible = true
	Haptics.pulse("L", 0.3, 0.03); Haptics.pulse("R", 0.3, 0.03)
	return true

## VR: grip the string again (an arrow is already on it)
func try_draw(palm: Node3D) -> bool:
	if not _held() or not loaded or drawing_hand != null: return false
	if palm.global_position.distance_to(nock_world()) > 0.14: return false
	drawing_hand = palm; _s_f = Vector3.INF
	if sigma == 0.0: sigma = _pick_sigma(palm)
	Haptics.pulse("L", 0.2, 0.02); Haptics.pulse("R", 0.2, 0.02)
	return true

func vr_release() -> void:
	if drawing_hand == null: return
	var d := _draw_d
	var arrow_w: Transform3D = global_transform * _arrow_local      # what you SEE is what flies
	var aim := -arrow_w.basis.z
	drawing_hand = null; _draw_string(Vector3(0, 0, STRING_Z))
	if d < MIN_DRAW:                                     # barely drawn: the arrow stays on the string
		_arrow_local = two_hand_pose(Transform3D(), Vector3(0, 0, STRING_Z), sigma).arrow
		_nocked.transform = _arrow_local; return
	loaded = false; _nocked.visible = false
	_fire(global_transform * (Vector3(sigma * REST_X, REST_Y, 0.0)) + aim * 0.08, aim * speed_for(d))
	sigma = 0.0
	for k in 4:                                          # the twang: a fading 4-pulse on the bow hand
		get_tree().create_timer(0.05 * k).timeout.connect(func(): Haptics.pulse("L", 0.9 - k * 0.22, 0.03))
	Haptics.pulse("R", 0.3, 0.02)

static func speed_for(d: float) -> float:
	# REAL BOW (research/bow_real_physics_2026-10-26.md; Meyer arXiv 1511.02250, Klopsteg virtual mass): a 40 lb recurve
	# stores E(x) = 51.5 J·x^1.6 at draw fraction x; v = √(2·h·E / (m + m̃)), h 0.95 returned, m̃ 6 g of limb+string
	# ⇒ ~52 m/s for our 30 g arrow at full draw, ~30 m/s at half (the ×0.8 power falls out of the physics)
	var x: float = clamp(d / DRAW_MAX, 0.0, 1.0)
	return sqrt(2.0 * BOW_H * BOW_E_FULL * pow(x, 1.6) / (preload("res://scripts/arrow.gd").MASS + BOW_VMASS))

var _pose_bow := Transform3D()
var _prev_up := Vector3.UP
## both hands → draw, the arrow (bow frame) and where the bow should be (F = the bow hand's frame)
func _update_draw(F: Transform3D, delta: float) -> void:
	var s_raw: Vector3 = F.affine_inverse() * drawing_hand.global_position
	var sl := _one_euro(s_raw, delta)
	var p := two_hand_pose(F, sl, sigma if sigma != 0.0 else 1.0, _prev_up)
	_pose_bow = p.bow; _draw_d = p.d; _arrow_local = p.arrow
	_prev_up = (F.basis.inverse() * _pose_bow.basis.y).normalized()

## PHYSICAL hold while an arrow is drawn: the bow is carried RIGIDLY on the two-hand line (Valve's Longbow pivot) —
## no spring lag between the bow and the arrow. Any other time: the normal physical hold (prop.gd).
func _hold_step(delta: float) -> void:
	if drawing_hand == null or not loaded or _grab_driver == null or not is_instance_valid(_grab_driver.primary) or delta <= 0.0:
		super._hold_step(delta); return
	var F: Transform3D = _grab_driver.global_transform
	_update_draw(F, delta)
	if freeze: freeze = false
	_hj_free()                                                   # carried rigidly while drawn: no hand joint pulling on it
	linear_velocity = (_pose_bow.origin - global_position) / delta
	angular_velocity = Vector3.ZERO
	global_transform = _pose_bow
	_hold_prev = F; _hold_has_prev = true
	hold_gap = 0.0; strain = 0.0; _hold_dv = Vector3.ZERO

## DESKTOP
func desktop_draw_start() -> void:
	desk_draw = 0.0; _desk_t = 0.0; _nocked.visible = true

func desktop_fire(from: Vector3, dir: Vector3) -> void:
	if desk_draw < 0.0: return
	var d := desk_draw
	desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))
	if d * DRAW_MAX >= MIN_DRAW: _fire(from + dir * 0.4, dir * speed_for(d * DRAW_MAX))

## ── what everyone ELSE sees: the owner reports [arrow on?, draw] ~12 Hz (+3 trailing "off"s); a remote copy
## shows it and clears itself if the reports stop (an unreliable final packet can't leave a ghost arrow).
var _net_t := 0.0
var _net_tail := 0
var _remote_seen := 0.0
func _net_report(delta: float) -> void:
	if not Net.online() or owner_peer != Props.my_id(): return
	var on := loaded or desk_draw >= 0.0
	if on: _net_tail = 3
	elif _net_tail <= 0: return
	_net_t += delta
	if _net_t < 1.0 / 12.0: return
	_net_t = 0.0
	if not on: _net_tail -= 1
	var d: float = _last_d if drawing_hand != null else (desk_draw * DRAW_MAX if desk_draw >= 0.0 else 0.0)
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	if rg: rg.bow_state(prop_id, on, d)

func show_remote(on: bool, d: float) -> void:
	_remote_seen = 1.5 if on else 0.0
	var nock := Vector3(0, 0, STRING_Z + (d if on else 0.0))
	_draw_string(nock)
	_nocked.visible = on; _nocked.transform = Transform3D(Basis(), nock)

func _process(delta: float) -> void:
	_net_report(delta)
	if _remote_seen > 0.0:
		_remote_seen -= delta
		if _remote_seen <= 0.0: show_remote(false, 0.0)
	if drawing_hand != null:
		if not _held(): drawing_hand = null; loaded = false; _nocked.visible = false; return
		if not phys_hold: _update_draw(global_transform, delta)   # rigid (comfort-off) hold: the bow IS the hand frame
		var d := _draw_d
		var cm := int(d * 100.0)
		if cm != _last_cm:                                 # a tick every centimetre, stronger as it bends
			_last_cm = cm; Haptics.pulse("R", 0.1 + 0.4 * d / DRAW_MAX, 0.012); Haptics.pulse("L", 0.05 + 0.3 * d / DRAW_MAX, 0.012)
			if d >= DRAW_MAX - 0.001: Haptics.pulse("R", 0.6, 0.04)
		_draw_string(_arrow_local.origin)                  # string, nock and shaft all in the BOW's frame: glued to the mesh
		_nocked.visible = true
		_nocked.transform = _arrow_local
		_last_d = d
	elif desk_draw >= 0.0 and not desktop_held and not is_picked_up():
		desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))   # dropped mid-draw
	elif desk_draw >= 0.0:
		_desk_t += delta
		desk_draw = 1.0 - exp(-_desk_t / 0.45)                       # full draw ≈ 1.2 s
		var nock := Vector3(0, 0, STRING_Z + desk_draw * DRAW_MAX)
		_draw_string(nock)
		_nocked.transform = Transform3D(Basis(), nock)
var _desk_t := 0.0
var _last_d := 0.0

func _fire(from: Vector3, v: Vector3) -> void:
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	var ex: Array[RID] = [get_rid()]                  # fire_arrow wants Array[RID] — an untyped literal made EVERY shot fail
	if rg: rg.fire_arrow(from, v, ex)
