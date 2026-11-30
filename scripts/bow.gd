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
var loaded := false:                   # an arrow is on the string
	set(v):
		loaded = v
		if not v and _item != null:                                  # (bowfix-1114) the real arrow is shown again (in the bin)
			if is_instance_valid(_item): _item.unstash()
			_item = null
var _item: Node = null                 ## (bowfix-1114) the real arrow_item nocked here (hidden in its bin slot until I let it go)
const NOCK_EASE_S := 0.08              ## the bow's arrow settles from where the held one was onto the string over this long
var _nock_from := Transform3D()        ## the held arrow's pose at the nock, in the bow's frame (shaft frame: nock at the origin, tip −Z)
var _nock_ease := 1.0                  ## 0 → 1 after a nock
var held_by_test := false              # (headless tests stand in for a hand)
var _last_cm := 0
var desk_draw := -1.0                  # desktop: 0..1 while drawing, −1 = not
var _string: MeshInstance3D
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
	# (g7a-1115, B&S F1 — research/bas_bow_rea_2026-11-15.md C.1: 7 capsules) the bow collides as a riser + 3 capsules per limb, fitted
	# to the model's own decomposition (bow.glb.hulls.json profile: riser z −0.065..0.03 over y ±0.11, limbs recurving to z ≈ 0.12 at
	# the tips) — was 44 convex hulls (~2,800 verts) teleported every tick while drawn
	model_collider = "prims"; model_prims = BOW_PRIMS

## (g7a-1115, B&S HandleBow — research/bas_bow_rea_2026-11-15.md G1) the riser grip SNAPS to one of two AUTHORED orientations
## (upright: upper limb +Y out of the thumb, the flight −Z past the knuckles, the hand 5 cm under the centre; or upside down), the
## nearer one to how you took it (prop.gd orients). Reach 0.12 (B&S 0.10; was 0.25 = grabbed from too far, wrist angle kept).
## grip_only for the FIRST hand (a second hand still holds a limb anywhere: second_free).
## (tf7a-1116) the RISER is a BOX (its measured half-width 0.0285 = REST_X's): as a capsule the bow lay on ONE round line on the
## range bench and rocked about it forever (ω 6.8 rad/s after 8 s, never asleep — propsettle PS3 red on both range bows)
const BOW_PRIMS := [{"box": Vector3(0.057, 0.38, 0.06), "at": Vector3(0, 0, -0.012)},
	{"cap": [Vector3(0, 0.16, -0.012), Vector3(0, 0.38, 0.0)], "r": 0.02}, {"cap": [Vector3(0, 0.38, 0.0), Vector3(0, 0.52, 0.07)], "r": 0.016},
	{"cap": [Vector3(0, 0.52, 0.07), Vector3(0, 0.635, 0.125)], "r": 0.013},
	{"cap": [Vector3(0, -0.16, -0.012), Vector3(0, -0.38, 0.0)], "r": 0.02}, {"cap": [Vector3(0, -0.38, 0.0), Vector3(0, -0.52, 0.07)], "r": 0.016},
	{"cap": [Vector3(0, -0.52, 0.07), Vector3(0, -0.635, 0.125)], "r": 0.013}]
const GRIP_R := 0.12
## (vrbugs-1121, Zeke 11-21 VR: "the bow is held BACKWARDS — the string faces AWAY from me", every grab, either hand) the edge
## was −Z (the FLIGHT) → grip +Y. On the OpenXR grip pose (−Z through the fist toward the thumb, ±X the palm normal) a thumb-UP
## archer's fist has +Y pointing BACK at the archer — so the flight pointed at his face (MEASURED xr/xr_bowface: head-fwd·flight
## −1.00 both hands). The STRING side (+Z) goes to grip +Y now ⇒ the flight runs out past the knuckles. (xr_bow2's "archer" pose
## was a thumb-DOWN fist, where the old mapping happened to look right.)
const ORIENTS := [{"axis": Vector3(0, 1, 0), "edge": Vector3(0, 0, 1), "at": Vector3(0, -0.05, 0)},
	{"axis": Vector3(0, -1, 0), "edge": Vector3(0, 0, 1), "at": Vector3(0, 0.05, 0)}]
func _ready() -> void:
	super._ready()
	grips = [{"at": Vector3.ZERO, "curl": Vector2(0.95, 0.85), "reach": GRIP_R, "orients": ORIENTS, "pose": "bow_riser"}]   # (7A W7) B&S HandleBow: a push grip, knuckles rolled in
	grip_only = true; second_free = true
	# TWO HANDS ON THE BOW (bugpass4 11-02, Zeke 10-29 00:30/00:32 + 11-02 on the boat: "grabbing the bottom wood part with both
	# hands makes his hand glitch out"): this was IGNORE — a second hand on the body couldn't hold it, so its collision hand
	# just pressed into the held bow and shoved it 4–9 cm off the bow hand (xr/bow2, main). Now a second hand on the BODY holds it
	# like any two-hand thing (prop.gd's joint, the second hand aims); a hand at the NOCK of a loaded bow still draws
	# (can_pick_up refuses it there, rig_xr._try_draw takes it)
	second_hand_grab = SecondHandGrab.SECOND
	add_to_group("bow")
	# (g7a-1115, B&S F2) THE STRING = TWO thin cylinders whose TRANSFORMS are set (B&S poses string bones by one animation sample) —
	# was an ImmediateMesh cleared + rebuilt + re-uploaded every frame while drawn (and at 12 Hz on every remote copy)
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color(0.95, 0.93, 0.85)
	if _seg_mesh == null:
		_seg_mesh = CylinderMesh.new(); _seg_mesh.top_radius = STRING_R; _seg_mesh.bottom_radius = STRING_R; _seg_mesh.height = 1.0
		_seg_mesh.radial_segments = 4; _seg_mesh.rings = 1; _seg_mesh.cap_top = false; _seg_mesh.cap_bottom = false
	_string = MeshInstance3D.new(); _string.name = "String"; add_child(_string); Solid.decor(_string)
	for k in 2:
		var seg := MeshInstance3D.new(); seg.mesh = _seg_mesh; seg.material_override = sm; seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_string.add_child(seg); _segs.append(seg)
	_nocked = Node3D.new(); add_child(_nocked); _nocked.visible = false
	var shaft: Node3D = load(ARROW_MODEL).instantiate()                   # the arrow on the string (nock at the string, tip −Z)
	shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, 0, -ARROW_LEN * 0.5)
	for c in shaft.find_children("COL_*", "MeshInstance3D", true, false): c.queue_free()
	_nocked.add_child(shaft); Solid.decor(shaft)
	_draw_string(Vector3(0, 0, STRING_Z))

const STRING_R := 0.0012
static var _seg_mesh: CylinderMesh
var _segs: Array = []
var string_writes := 0                 ## (tests) transform writes (no mesh is rebuilt any more)
func _draw_string(nock_local: Vector3) -> void:
	if _segs.size() < 2: return
	string_writes += 1
	var ends := [Vector3(0, TIP_Y, TIP_Z), Vector3(0, -TIP_Y, TIP_Z)]
	for k in 2:
		var a: Vector3 = ends[k]; var d: Vector3 = nock_local - a; var ln := d.length()
		if ln < 1e-5: (_segs[k] as Node3D).visible = false; continue
		var y := d / ln
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized(); var z := x.cross(y)
		(_segs[k] as Node3D).transform = Transform3D(Basis(x, y * ln, z), a + d * 0.5)   # a unit cylinder stretched along the segment
		(_segs[k] as Node3D).visible = true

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

## ── TWO HANDS ON THE BODY vs A HAND ON THE STRING (bugpass4 11-02) ──────────────────────────────────────────────────────
const DRAW_R := 0.14                   ## a palm this close to the nock of a LOADED bow grips the STRING (try_draw)
const STRING_KEEP_R := DRAW_R + 0.04   ## …and a second-hand grab on the body is refused a little wider (the pickup point ≠ the palm)
const LIMB_MIN_Y := 0.10               ## a second hand closing on the riser where the bow hand is slides out to here along the limb

## the palm the rig draws with for the hand that owns this pickup (rig_xr palm_l/_r), else the pickup itself
static func _palm_of(by: Node3D) -> Vector3:
	var n: Node = by
	while n != null and not (n is XRController3D): n = n.get_parent()
	if n != null:
		var org: Node = n.get_parent()
		var palm = org.get("palm_l" if (n as XRController3D).tracker == "left_hand" else "palm_r") if org else null
		if palm is Node3D and is_instance_valid(palm): return (palm as Node3D).global_position
	return by.global_position

func can_pick_up(by: Node3D) -> bool:
	if not super.can_pick_up(by): return false
	if not is_picked_up() or not (by is XRToolsFunctionPickup): return true
	if drawing_hand != null: return false                                   # mid-draw: the other hand IS on the string
	if loaded and _palm_of(by).distance_to(nock_world()) <= STRING_KEEP_R: return false   # at the nock: that's a draw, not a hold
	return true

## the second hand is held WHERE IT CLOSED (on a limb / the riser beside the bow hand), never slid onto the bow hand's riser grip
## (two hands at one point = no aim line for the second hand to steer)
func _get_grab_point(grabber: Node3D, current: XRToolsGrabPoint) -> XRToolsGrabPoint:
	if not is_picked_up() or _grab_driver.primary == null or _grab_driver.primary.by == grabber:
		return super._get_grab_point(grabber, current)
	var g := grips; grips = []
	var pt := super._get_grab_point(grabber, current)
	grips = g
	if pt == null:
		var rel := global_transform.affine_inverse() * grabber.global_transform
		if absf(rel.origin.y) < LIMB_MIN_Y:
			pt = _dyn_points.get(grabber)
			if pt == null or not is_instance_valid(pt):
				pt = XRToolsGrabPoint.new(); pt.name = "Grip_%d" % _dyn_points.size(); add_child(pt); _dyn_points[grabber] = pt
			var y := LIMB_MIN_Y * (1.0 if rel.origin.y >= 0.0 else -1.0)
			pt.transform = Transform3D(rel.basis, Vector3(rel.origin.x, y, rel.origin.z))
	return pt

## MY OTHER HAND never shoves the bow I'm holding: while either of my hands holds it, BOTH of my collision hands pass through it
## (the free one reaches past the riser for the string / an arrow / the limb). The world still stops it.
func _rig_hands(by: Node3D) -> Array:
	var n: Node = by
	while n != null and not (n is XROrigin3D): n = n.get_parent()
	var out := []
	if n == null: return out
	for c in [n.get("left"), n.get("right")]:
		if c is Node and is_instance_valid(c):
			var ch = (c as Node).get_node_or_null("CollisionHand")
			if ch: out.append(ch)
	return out

var _my_hands: Array = []              ## the holder's two collision hands (excepted while either holds me)
func pick_up(by: Node3D) -> void:
	super.pick_up(by)
	if phys_hold and is_picked_up() and by is XRToolsFunctionPickup:
		_my_hands = _rig_hands(by)
		for h in _my_hands: _except_hand(h, true)

## prop.gd un-excepts a hand 0.2 s after IT lets go — but the limb hand letting go of a bow the riser hand still holds is often
## INSIDE the wood: un-excepted there it kicked the bow round 150°+ (xr/bow2 B5, first branch run). Kept while I'm held.
func _except_hand(hand, on: bool) -> void:
	if not on and is_picked_up() and _my_hands.has(hand): return
	super._except_hand(hand, on)

func let_go(by: Node3D, p_linear_velocity: Vector3, p_angular_velocity: Vector3) -> void:
	var hands := _my_hands.duplicate()
	super.let_go(by, p_linear_velocity, p_angular_velocity)
	if not is_picked_up():
		_my_hands = []                                   # the last hand let go: the free hand collides again after the grace too
		get_tree().create_timer(0.2).timeout.connect(func():
			if is_instance_valid(self) and not is_picked_up():
				for h in hands: if is_instance_valid(h): _except_hand(h, false))

## (bowfix-1114, B&S BowString: research/grab_snap_and_bow_2026-11-13.md §B.4/§C.3 fix 2) THE NOCK ZONE IS THE WHOLE STRING:
## the arrow's NOCK within NOCK_ZONE_M of the string's line (top tip → nock point → bottom tip, at rest), NO angle gate — only
## "not pointing back at me" (B&S has no angle or speed test at all). Was: an 8 cm ball round ONE point (the string's centre)
## + ≥ 60° toward the target, which refused every off-centre or fumbly approach. SNAP_M stays the co-op hand-slack radius.
const NOCK_ZONE_M := 0.07
var nock_refused := 0                  ## (tests, g7a) arrows at the string held by the SHAFT (not the nock): no nock              ## B&S: the string's 2 cm capsule ⊕ the nock's 5 cm sphere
static func string_dist(p_local: Vector3) -> float:
	var top := Vector3(0, TIP_Y, TIP_Z); var mid := Vector3(0, 0, STRING_Z); var bot := Vector3(0, -TIP_Y, TIP_Z)
	var a := Geometry3D.get_closest_point_to_segment(p_local, top, mid)
	var b := Geometry3D.get_closest_point_to_segment(p_local, mid, bot)
	return minf(p_local.distance_to(a), p_local.distance_to(b))

## an arrow whose nock is at (world) `nock_w`, tip along `fwd_w`: would it click onto my string?
func nock_ok(nock_w: Vector3, fwd_w: Vector3) -> bool:
	if string_dist(global_transform.affine_inverse() * nock_w) > NOCK_ZONE_M: return false
	return fwd_w.dot(-global_transform.basis.z) > 0.0                        # not pointing back at the archer

## VR: an ARROW held in the other hand, its nock end at the string ⇒ it clicks on; that hand now holds the string
func try_nock_item(item: Node, hand: Node3D) -> bool:
	if not _held() or loaded or drawing_hand != null: return false
	if item.has_method("held_by_nock") and not item.held_by_nock(): nock_refused += 1; return false   # (g7a) only the NOCK grip nocks (B&S nockOnlyMainHandle)
	if bool(item.get("bolt")): nock_refused += 1; return false   # (lb7a-1116) a crossbow BOLT (0.38 m) is half my draw: it'd come off the rest behind the riser
	if not nock_ok(item.nock_point(), item.forward()): return false
	# (bowfix-1114) the bow's arrow STARTS where the held one is (no pop), then eases onto the string; the real one is hidden in its slot
	var it_x: Transform3D = (item as Node3D).global_transform
	_nock_from = global_transform.affine_inverse() * Transform3D(it_x.basis.orthonormalized() * Basis(Vector3.RIGHT, -PI * 0.5), item.nock_point())
	_nock_ease = 0.0
	if item.has_method("stash_nocked"): item.stash_nocked()
	else: item.return_home()
	loaded = true; _item = item; drawing_hand = hand; _last_cm = 0; sigma = _pick_sigma(hand); _s_f = Vector3.INF; _aim_hist.clear()
	_nocked.visible = true
	Haptics.pulse("L", 0.3, 0.03); Haptics.pulse("R", 0.3, 0.03)
	return true

## VR: grip the string again (an arrow is already on it)
func try_draw(palm: Node3D) -> bool:
	if not _held() or not loaded or drawing_hand != null: return false
	if palm.global_position.distance_to(nock_world()) > 0.14: return false
	_release_body_grab_of(palm)
	drawing_hand = palm; _s_f = Vector3.INF; _aim_hist.clear()
	if sigma == 0.0: sigma = _pick_sigma(palm)
	Haptics.pulse("L", 0.2, 0.02); Haptics.pulse("R", 0.2, 0.02)
	return true

## the drawing hand can't also hold the body: if its pickup closed on the bow as a second hand in the same tick, let that go
func _release_body_grab_of(palm: Node3D) -> void:
	if _grab_driver == null or _grab_driver.secondary == null: return
	var g = _grab_driver.secondary
	if g.controller and palm is XRController3D and (g.controller as XRController3D).tracker == (palm as XRController3D).tracker:
		var pk = g.by
		if pk and pk.has_method("drop_object"): pk.drop_object()
		else: let_go(pk, Vector3.ZERO, Vector3.ZERO)

func vr_release() -> void:
	if string_remote_mine:                               # (co-op R1) my hand is on SOMEONE ELSE's string: they loose it
		string_remote_mine = false; Props.string_release(self); return
	if drawing_hand == null: return
	var d := _draw_d
	var arrow_w: Transform3D = global_transform * _arrow_local      # what you SEE is what flies
	var aim := -arrow_w.basis.z
	var lat := latched(_aim_hist, Time.get_ticks_usec() / 1e6, LATCH_S)   # (bowfix-1114) …as it was ~30 ms BEFORE the fingers opened
	if not lat.is_empty():
		aim = lat.aim; d = maxf(d, float(lat.d))                    # (the hand relaxing forward on the release doesn't weaken the shot)
	_aim_hist.clear()
	drawing_hand = null; _draw_string(Vector3(0, 0, STRING_Z)); overdraw_w = Vector3.ZERO
	if d < MIN_DRAW:                                     # barely drawn: the arrow stays on the string
		_arrow_local = two_hand_pose(Transform3D(), Vector3(0, 0, STRING_Z), sigma).arrow
		_nocked.transform = _arrow_local; return
	var it := _item; _item = null                         # (bowfix-1114) the real arrow flies with the shot (shown again where it lands)
	loaded = false; _nocked.visible = false; overdraw_w = Vector3.ZERO
	_fire(global_transform * (Vector3(sigma * REST_X, REST_Y, 0.0)) + aim * 0.08, aim * speed_for(d), false, it)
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

## (bowfix-1114, research §C.3 fix 6; B&S arrowTwistFix holds the launch line through the release) RELEASE-AIM LATCH: opening
## the fingers jerks the string hand (and so the two-hand line) in the last ticks before the grip falls under its threshold.
## The arrow flies along the aim from LATCH_S before the release (the newest sample at least that old), from where it is now.
const LATCH_S := 0.03
const AIM_HIST_N := 12                 ## ≥ 0.1 s at 120 Hz
var _aim_hist: Array = []              ## [[t s, aim (world, unit), draw m]], newest last

func _aim_sample() -> void:
	var w: Transform3D = global_transform * _arrow_local
	_aim_hist.append([Time.get_ticks_usec() / 1e6, -w.basis.z.normalized(), _draw_d])
	while _aim_hist.size() > AIM_HIST_N: _aim_hist.pop_front()

## the newest sample at least `lag` s older than `now` (else the oldest there is) → {aim, d}; {} with none
static func latched(hist: Array, now: float, lag: float) -> Dictionary:
	if hist.is_empty(): return {}
	var pick: Array = hist[0]
	for h in hist:
		if now - float(h[0]) >= lag - 1e-6: pick = h
	var a: Vector3 = pick[1]
	if not a.is_finite() or a.length() < 0.5: return {}
	return {"aim": a.normalized(), "d": float(pick[2])}

## (bowfix-1114, research §B.5/§C.3 fix 7 — B&S's soft wall: past 85 % draw the string hand has ~no pull left) THE FULL-DRAW FEEL:
## from WALL_AT of full draw the ticks come every ½ cm and climb steeply to full strength (was a flat 0.1 → 0.5 ramp per cm);
## past full draw the hand you SEE stays at the nock (rig_xr reads overdraw_w) while the controller goes on.
const WALL_AT := 0.85
static func draw_buzz(d: float) -> Dictionary:
	var x: float = clampf(d / DRAW_MAX, 0.0, 1.0)
	if x < WALL_AT: return {"step": 0.01, "string": 0.1 + 0.4 * x, "bow": 0.05 + 0.3 * x}
	var w: float = (x - WALL_AT) / (1.0 - WALL_AT)
	return {"step": 0.005, "string": lerpf(0.1 + 0.4 * WALL_AT, 1.0, w * w), "bow": lerpf(0.05 + 0.3 * WALL_AT, 0.6, w * w)}
var overdraw_w := Vector3.ZERO         ## (world) where the drawing hand would have to move to sit at the nock — non-zero only past full draw

var _pose_bow := Transform3D()
var _prev_up := Vector3.UP
## both hands → draw, the arrow (bow frame) and where the bow should be (F = the bow hand's frame)
func _update_draw(F: Transform3D, delta: float) -> void:
	var s_raw: Vector3 = F.affine_inverse() * drawing_hand.global_position
	var sl := _one_euro(s_raw, delta)
	var p := two_hand_pose(F, sl, sigma if sigma != 0.0 else 1.0, _prev_up)
	_pose_bow = p.bow; _draw_d = p.d; _arrow_local = p.arrow
	var over: float = s_raw.z - STRING_Z - DRAW_MAX                       # (bowfix-1114) the controller pulled past full draw
	overdraw_w = (_pose_bow * _arrow_local).origin - drawing_hand.global_position if over > 0.0 else Vector3.ZERO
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
	linear_velocity = PhysSafe.vel((_pose_bow.origin - global_position) / delta, "bow.gd:_hold_step")
	angular_velocity = Vector3.ZERO
	global_transform = _pose_bow
	_aim_sample()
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
	if _rd_peer != 0: _rd_step(delta)
	if drawing_hand != null:
		if not _held():
			if Props.coop: _string_slip("the bow was pulled away"); return     # (co-op R1) it looses, it doesn't vanish
			drawing_hand = null; loaded = false; _nocked.visible = false; return
		if not phys_hold: _update_draw(global_transform, delta); _aim_sample()   # rigid (comfort-off) hold: the bow IS the hand frame
		var d := _draw_d
		var bz := draw_buzz(d)
		var cm := int(d / float(bz.step))
		if cm != _last_cm:                                 # a tick every centimetre (½ cm in the wall), stronger as it bends
			_last_cm = cm; Haptics.pulse("R", bz.string, 0.012); Haptics.pulse("L", bz.bow, 0.012)
			if d >= DRAW_MAX - 0.001: Haptics.pulse("R", 0.6, 0.04)
		_draw_string(_arrow_local.origin)                  # string, nock and shaft all in the BOW's frame: glued to the mesh
		_nocked.visible = true
		_nocked.transform = _arrow_local
		if _nock_ease < 1.0:                               # (bowfix-1114) settling from where the held arrow was
			_nock_ease = minf(1.0, _nock_ease + delta / NOCK_EASE_S)
			_nocked.transform = _nock_from.interpolate_with(_arrow_local, smoothstep(0.0, 1.0, _nock_ease))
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

func _fire(from: Vector3, v: Vector3, slip := false, item: Node = null) -> void:
	shots.append({"v": snappedf(v.length(), 0.01), "slip": slip, "by": _rd_peer, "t": Time.get_unix_time_from_system()})
	if shots.size() > 16: shots.pop_front()
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	var ex: Array[RID] = [get_rid()]                  # fire_arrow wants Array[RID] — an untyped literal made EVERY shot fail
	if rg: rg.fire_arrow(from, v, ex, item)
	elif item != null and is_instance_valid(item) and item.has_method("unstash"): item.unstash()


## ── STEP 6 R1 (co-op, Zeke 11-04): ANOTHER PLAYER ON MY STRING (Props string_*). I hold the bow and simulate it, as for my own
## draw; their hand reaches me as `_rd_proxy` — the STRING's point, following their newest hand pose (in my bow hand's frame)
## at no more than DRAW_V_MAX. The string SLIPS off their fingers — and the arrow goes with the draw it had, wobbling the more the
## less it was drawn — when their hand ends up STRING_SLIP_M from where the string can be (the bow yanked away faster than a string
## follows a hand, or pulled past full draw), when their poses stop, or when the bow leaves my hand. Their letting go = a normal
## loose (under MIN_DRAW the arrow stays on, as for anyone). Not a co-hold: they never hold the bow, so I keep simulating it.
const DRAW_V_MAX := 1.6                ## m/s: the fastest the string follows a pulling hand (a quick real draw is ~1 m/s)
const STRING_SLIP_M := 0.12            ## the drawing hand this far from where the string is ⇒ the string has slipped off it
const RD_STALE_S := 0.5                ## no newer pose of their hand for this long ⇒ their hand is gone: the string slips
const TAKE_SLACK_M := 0.3             ## their hand (as I see it) this close to my nock to take the string (latency slack)
const SLIP_WOBBLE_DEG := 12.0          ## a slip at no draw throws the aim off by up to this (none at full draw)
var _rd_peer := 0                      ## the OTHER player drawing my string (0 = none)
var _rd_hand := 1
var _rd_proxy: Node3D = null
var _rd_local := Vector3.INF           ## the string point in my bow hand's frame
var string_remote_mine := false        ## (the drawer's copy) my hand is on this bow's string; letting go tells its holder
var shots := []                        ## (tests) arrows this bow fired HERE: {v, slip, by}

func _rd_frame() -> Transform3D:
	if phys_hold and _grab_driver != null and is_instance_valid(_grab_driver.primary): return _grab_driver.global_transform
	return global_transform

func remote_draw_start(peer: int, hand: int, nock: bool) -> bool:
	if not _held() or drawing_hand != null or (not loaded and not nock): return false
	var hx = Props.remote_hand_now(peer, hand)
	if hx == null: return false
	var F := _rd_frame()
	var want: Vector3 = F.affine_inverse() * (hx[0] as Vector3)
	if want.distance_to(F.affine_inverse() * nock_world()) > TAKE_SLACK_M: return false   # (their hand isn't at my string here)
	if _rd_proxy == null or not is_instance_valid(_rd_proxy):
		_rd_proxy = Node3D.new(); _rd_proxy.name = "RemoteString"; _rd_proxy.top_level = true; add_child(_rd_proxy)
	_rd_peer = peer; _rd_hand = hand
	_rd_local = want                                               # the string is where their fingers closed on it
	_rd_proxy.global_position = F * want
	loaded = true; drawing_hand = _rd_proxy; _last_cm = 0; _s_f = Vector3.INF; _draw_d = 0.0; _aim_hist.clear()
	if sigma == 0.0: sigma = _pick_sigma(_rd_proxy)
	_nocked.visible = true
	print("[bow] %s: player %d is drawing my string (hand %d%s)" % [prop_id, peer, hand, ", their arrow" if nock else ""])
	return true

func remote_draw_end(peer: int) -> void:
	if peer != _rd_peer: return
	_rd_peer = 0
	if drawing_hand == _rd_proxy: vr_release()
	_rd_clear()

func _rd_clear() -> void:
	_rd_peer = 0
	if drawing_hand == _rd_proxy and _rd_proxy != null: drawing_hand = null
	if _rd_proxy != null and is_instance_valid(_rd_proxy): _rd_proxy.queue_free()
	_rd_proxy = null

func _rd_step(delta: float) -> void:
	if drawing_hand != _rd_proxy or _rd_proxy == null: _rd_clear(); return
	if not _held(): _string_slip("the bow was pulled away"); return
	var hx = Props.remote_hand_now(_rd_peer, _rd_hand)
	if hx == null or float(hx[1]) > RD_STALE_S: _string_slip("their hand went away"); return
	var F := _rd_frame()
	var want: Vector3 = F.affine_inverse() * (hx[0] as Vector3)
	var rest: Vector3 = F.affine_inverse() * nock_world()
	if want.distance_to(rest) > DRAW_MAX + STRING_SLIP_M: _string_slip("pulled past full draw"); return
	var nxt: Vector3 = _rd_local.move_toward(want, DRAW_V_MAX * delta)
	if nxt.distance_to(want) > STRING_SLIP_M: _string_slip("the string slipped off their fingers"); return
	_rd_local = nxt
	_rd_proxy.global_position = F * _rd_local

## the string got away from the drawing hand (theirs or mine): the arrow goes NOW with the draw it had — weak and wobbly if little
func _string_slip(why: String) -> void:
	var d := _draw_d
	var arrow_w: Transform3D = global_transform * _arrow_local
	var aim := -arrow_w.basis.z
	var was_remote := _rd_peer != 0
	drawing_hand = null; _draw_string(Vector3(0, 0, STRING_Z))
	if was_remote: Props.string_gone(self, why)
	_rd_clear()
	if not loaded: return
	loaded = false; _nocked.visible = false
	var x: float = clampf(d / DRAW_MAX, 0.0, 1.0)
	var wob := deg_to_rad(SLIP_WOBBLE_DEG) * (1.0 - x)
	if wob > 0.0 and aim.is_finite() and aim.length() > 0.5:
		var side := aim.cross(Vector3.UP if absf(aim.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).normalized()
		aim = aim.rotated(side.rotated(aim, randf() * TAU), randf_range(0.3, 1.0) * wob).normalized()
	print("[bow] %s: the string slipped (%s) at %.2f m of draw — it looses" % [prop_id, why, d])
	_fire(global_transform * (Vector3(sigma * REST_X, REST_Y, 0.0)) + aim * 0.08, aim * maxf(speed_for(d), 0.5), true)
	sigma = 0.0
