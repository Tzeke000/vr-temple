extends "res://scripts/prop.gd"
## A real ARROW you pick up (Zeke 10-23: "you'll need a bow and some arrows to actually pick up … grab the arrow on the
## shaft or anywhere, put it near the string and it attaches automatically, then pull back"). Research
## bs_archery_2026-10-23: Valve's Longbow (BSD-3) numbers — nock snaps within 8 cm of the string.
## A normal synced prop (grab, carry, drop, throw it). When it's NOCKED the bow takes over (its own arrow on the
## string) and this one goes back to its rack slot; the shot itself is the networked flying arrow (arrow.gd).
## Local frame: the shaft runs along Y — NOCK end at +Y, TIP at −Y.

const LEN := 0.78
const ARROW_PRIMS := [{"cap": [Vector3(0, -0.29, 0), Vector3(0, 0.37, 0)], "r": 0.005},
	{"cap": [Vector3(0, -0.375, 0), Vector3(0, -0.27, 0)], "r": 0.012}, {"cap": [Vector3(0, 0.25, 0), Vector3(0, 0.375, 0)], "r": 0.01}]
var home := Transform3D()           # rack slot
## (lb7a-1116, list 7A) ONE script, two items: the bow's ARROW (0.78 m) and the crossbow's BOLT (as_bolt(): 0.38 m, props/bolt — the
## arrow's mesh with the shaft shortened + thickened and short vanes, tools/lb7a_bolt/make_bolt.py). Everything length-dependent
## (nock grip, shaft grip, the stuck pose, the flight's look) reads `length`, never LEN. A BOW REFUSES A BOLT (bow.gd try_nock_item):
## 0.38 m is half a bow's ~0.7 m draw — it would be drawn off the rest behind the riser. The crossbow takes both (its rail is open
## ahead of the nut; a long arrow just overhangs, as xb7a shipped).
const BOLT_LEN := 0.38
const BOLT_MODEL := "res://props/bolt/bolt.glb"
## the bolt's 3 capsules (the arrow's, on the remapped mesh: head y −0.19..−0.06 kept r 1.2 cm, shaft r 6.5 mm, fletching y 0.09..0.19 r 1 cm)
const BOLT_PRIMS := [{"cap": [Vector3(0, -0.12, 0), Vector3(0, 0.17, 0)], "r": 0.0065},
	{"cap": [Vector3(0, -0.178, 0), Vector3(0, -0.07, 0)], "r": 0.012}, {"cap": [Vector3(0, 0.10, 0), Vector3(0, 0.178, 0)], "r": 0.01}]
var bolt := false
var length := LEN
var shaft_len := SHAFT_LEN
var nock_from_y := NOCK_FROM_Y
## make me a crossbow BOLT — call before add_child (prop.gd builds the model + prims in _ready)
func as_bolt() -> void:
	bolt = true; length = BOLT_LEN; shaft_len = 0.24; nock_from_y = 0.04     # a bolt stands in the bin with its top ~14 cm out: that's the nock grip
	model_path = BOLT_MODEL; model_prims = BOLT_PRIMS
	mass_kg = 0.03; mass_why = "a crossbow bolt: shorter + stockier than the arrow, ~30 g (kept = the arrow's: the flight model's MASS)"
	_g_nock = _g_nock.duplicate(); _g_nock.at = Vector3(0, length * 0.5 - 0.01, 0)
	_g_shaft = _g_shaft.duplicate(); _g_shaft.len = shaft_len

func _init() -> void:
	material_name = "wood"
	# round 3: Zeke's Meshy target arrow is the LOOK (nock +Y, bodkin tip −Y, 0.78 m); colliders = its COL_ slabs along the shaft
	model_path = "res://props/arrow/arrow.glb"; mass_kg = 0.03
	# (g7a-1115, B&S F1: rod r 5 mm + back r 1 cm + tip r 1.5 cm) 3 capsules fitted to arrow.glb.hulls.json (tip head y −0.39..−0.26,
	# shaft, fletching y 0.19..0.39) — was 6 convex hulls
	model_collider = "prims"; model_prims = ARROW_PRIMS

func _ready() -> void:
	super._ready()
	set_meta("arrow_item", true)
	if bolt: set_meta("bolt", true)
	add_to_group("arrow_item")

## ── ARROW GRIPS (bowfix-1114, research/grab_snap_and_bow_2026-11-13.md §B.1/§C.3 fix 1 — B&S ObjectHandleArrowBack +
## ObjectHandleArrowAxis). Was: NO grips, held wherever the hand closed (the floating, jittery, hard-to-nock arrow of VR-157).
##  · NOCK grip (the main one): the fist 3 cm in from the nock end, the TIP leaving by the THUMB side (grip −Z), "fixed" — never
##    reversed. Taken by a hand closing within NOCK_REACH of it or on the shaft's top part (≥ NOCK_FROM_Y — the bin's arrows stand
##    nock-UP, so whatever sticks out of the bin), and
##    by ANY grab on the arrow while my OTHER hand holds a bow (B&S: the quiver always gives you the nock; you nock by the nock).
##  · SHAFT grip: anywhere along the middle SHAFT_LEN, the hand where it closed on the line (either way round).
##  Off both (the fletching end beyond the nock grip's reach, the tip): held where it closed, as before.
const NOCK_REACH := 0.12
const SHAFT_LEN := 0.60
const SHAFT_REACH := 0.06              ## the hand's distance from the shaft's LINE (not its centre)
const NOCK_FROM_Y := 0.10              ## on the line above this (the arrow's top ~30 cm — what sticks out of the bin) = the nock grip
## (g7a-1115, B&S ObjectHandleArrowBack + HandPose HandleBowString — research/bas_bow_rea_2026-11-15.md G2/G4) the NOCK grip is a DRAW
## HOOK, not a sword fist: the nock 1 cm in from the end at the grip point, the TIP leaving past the KNUCKLES (grip +Y) tilted 30°
## toward the THUMB (grip −Z) — i.e. "axis" (→ −Z) = 60° off the tip in the arrow's YZ plane, "edge" (→ +Y) ⊥ it, 30° off the tip;
## the hold pose is "nock" (data/hand_poses.json). ⚠ The sign of the tilt is from the doc's frame mapping — CONFIRM in the first
## headset/XR run (the arrow must point AWAY from the body in a natural nocking pose). The SHAFT grip wraps ("cylinder").
## (guns8d-1121, DK-8D-0 item 6 — Zeke VR 11-21: "grabbing the fletching puts the arrow in my hand FLIPPED, tip toward me") the ⚠ above was
## right to doubt the sign: OpenXR's grip +Y points BACK toward the wrist for a thumb-up fist (the knuckles are −Y — the same mapping
## vrbugs-1121 fixed for the backwards bow, prop.gd _pick_orient), so "edge" = 30° off the TIP sent the tip to the wrist = at the player.
## Both NEGATED: the nock stays in the fist, the arrow turned 180° about grip X — the tip leaves AWAY (guard: guns8d_unit A1).
const NOCK_AXIS := Vector3(0.0, 0.5, -0.8660254)
const NOCK_EDGE := Vector3(0.0, 0.8660254, 0.5)
const NOCK_SEG := 0.10                 ## (guns8d) the nock grip is a SEGMENT: the back 10 cm (nock + fletching), like B&S's nock touch volume
var _g_nock := {"name": "nock", "at": Vector3(0, LEN * 0.5 - 0.01, 0), "axis": NOCK_AXIS, "edge": NOCK_EDGE, "fixed": true, "reach": NOCK_REACH, "curl": Vector2(0.9, 0.85), "pose": "nock"}
var _g_shaft := {"name": "shaft", "at": Vector3.ZERO, "axis": Vector3(0, 1, 0), "len": SHAFT_LEN, "reach": 9.0, "curl": Vector2(0.85, 0.75), "pose": "nock"}   # (7A W7) B&S HandleArrow == HandleBowString joint-for-joint: the shaft is held in the same hook as the nock (was "cylinder", a cup fist)

## which grip a hand closing at local point `at_l` takes ("" = none: held where it closed); `bow_in_other` = my other hand holds a bow
## (g7a-1115, G4) the "other hand holds a bow ⇒ always the nock" override is GONE (B&S: the shaft is the shaft; only the nock
## nocks) — it hid the wrong nock pose and made a mid-shaft grab teleport the arrow ~35 cm. The parameter stays for callers.
func grip_for(at_l: Vector3, _bow_in_other: bool) -> String:
	if at_l.distance_to(_nock_seg_pt(at_l)) <= NOCK_REACH: return "nock"
	var hl := shaft_len * 0.5
	var on := Vector3(0, clampf(at_l.y, -hl, hl), 0)
	if at_l.distance_to(on) <= SHAFT_REACH: return "nock" if at_l.y >= nock_from_y else "shaft"
	return ""

## (guns8d) the nearest point of the nock segment (the back NOCK_SEG of the arrow, ending at the nock grip point) to local point l
func _nock_seg_pt(l: Vector3) -> Vector3:
	var top: float = (_g_nock.at as Vector3).y
	return Vector3(0, clampf(l.y, top - NOCK_SEG, top), 0)

## (guns8d, DK-8D-0 item 6 — "the nock end can't be grabbed") the grip a HAND takes: the palm (grip_for), else — like every grip-only item
## (prop.gd FINGERTIPS COUNT, hands8c) — the FINGER segment within TIP_GRAB_R of the nock segment / the shaft line, with a clear line.
## Was: can_pick_up refused on its own palm-only test BEFORE prop.gd's fingertip path could run.
var last_by_tip := false               ## (tests)
func grip_for_hand(by: Node3D) -> String:
	last_by_tip = false
	var inv := global_transform.affine_inverse()
	var w := grip_for(inv * by.global_position, false)
	if w != "": return w
	var seg := finger_segment(by)
	if seg.is_empty(): return ""
	var a: Vector3 = inv * (seg[0] as Vector3); var b: Vector3 = inv * (seg[1] as Vector3)
	var best := ""; var bd := INF
	var tr := tip_r(by)                                             # (gfgrab-1123) the finger's radius × the hand's size (big-handed avatars)
	for k in 9:                                                     # sample the finger (9 points palm → tip)
		var p: Vector3 = a.lerp(b, float(k) / 8.0)
		var dn := p.distance_to(_nock_seg_pt(p))
		if dn < tr and dn < bd: bd = dn; best = "nock"
		var hl := shaft_len * 0.5
		var ds := p.distance_to(Vector3(0, clampf(p.y, -hl, hl), 0))
		if ds < tr and ds < bd: bd = ds; best = "nock" if p.y >= nock_from_y else "shaft"
	if best != "" and not _line_clear(seg[0], global_transform * _nock_seg_pt(a.lerp(b, 0.5)) if best == "nock" else global_transform * Vector3(0, clampf(a.lerp(b, 0.5).y, -shaft_len * 0.5, shaft_len * 0.5), 0)): return ""
	last_by_tip = best != ""
	return best

## the grabbing pickup's OTHER hand holds a bow
static func other_hand_bow(grabber: Node) -> bool:
	var n: Node = grabber; var ctl: XRController3D = null
	while n != null and not (n is XROrigin3D):
		if n is XRController3D and ctl == null: ctl = n
		n = n.get_parent()
	if n == null or ctl == null: return false
	var other = n.get("right" if ctl.tracker == "left_hand" else "left")
	if not (other is Node) or not is_instance_valid(other): return false
	var pk = (other as Node).find_child("FunctionPickup", true, false)
	var obj = pk.get("picked_up_object") if pk else null
	return obj is Node and is_instance_valid(obj) and (obj as Node).is_in_group("bow")

func _get_grab_point(grabber: Node3D, current: XRToolsGrabPoint) -> XRToolsGrabPoint:
	if grabber == null or (is_picked_up() and _grab_driver != null and _grab_driver.primary != null and _grab_driver.primary.by != grabber):
		return super._get_grab_point(grabber, current)                  # a second hand: held where it closed
	var which := grip_for_hand(grabber)                               # (guns8d) palm, else the fingers
	var g := grips
	if which == "nock":
		var n := _g_nock.duplicate(); n.reach = 9.0; grips = [n]        # (the choice is made: prop.gd's centre-distance reach must not undo it)
	elif which == "shaft": grips = [_g_shaft]
	else: grips = []
	var pt := super._get_grab_point(grabber, current)
	grips = g
	return pt

func nock_point() -> Vector3:
	return global_transform * Vector3(0, length * 0.5, 0)

func forward() -> Vector3:                  # tip direction
	return -global_transform.basis.y.normalized()

func free_to_take() -> bool:
	return not is_picked_up() and not desktop_held and (not Net.online() or owner_peer == 1 or owner_peer == Props.my_id())

## back to the rack (I simulate it now, so I put it there and let it settle back to the server)
func return_home() -> void:
	if is_picked_up(): drop()
	desktop_held = false
	global_transform = home
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	sleeping = false
	Props.snap(self)                                    # others see it vanish to the rack, not streak there
	Props.local_dropped(self)

## ── NO POP ON THE NOCK (bowfix-1114, research §C.2/§C.3 fix 5). Was: the arrow in your hand teleported to the bin the moment it
## clicked on (others saw it vanish there too) and the bow showed its own copy — a visible pop, and the bin arrow back in view.
## Now the real arrow still goes home at the nock for the NETWORK (Props.snap, as before: every other player sees exactly what they
## saw), but HERE it stays hidden — and can't be taken — until the bow lets it go (the shot, the bow dropped, a slip). The bow's
## arrow starts where this one was in your hand (bow.gd _nock_from) and settles onto the string.
var stashed := false
func stash_nocked() -> void:
	return_home()
	stashed = true; visible = false

func unstash() -> void:
	if not stashed: return
	stashed = false; visible = true

func can_pick_up(by: Node3D) -> bool:
	if stashed: return false
	# (g7a-1115) GRIP-ONLY like every held weapon: a FIRST hand closing off both grips (the fletching beyond the nock grip, the very
	# tip) doesn't take it (was: held where it closed — the floating, wrong-way arrow). A stuck arrow is pulled out anywhere.
	if by is XRToolsFunctionPickup and not is_picked_up() and stuck_t < 0.0:
		var ga = by.get("_object_in_grab_area")
		if ga is Array and (ga as Array).has(self) and grip_for_hand(by) == "":
			grip_refusals += 1; return false
	return super.can_pick_up(by)

## (g7a-1115, N1) held by the NOCK grip? (a bot / desktop hold has no grip record ⇒ yes: they nock by command)
func held_by_nock() -> bool:
	if _held_grip.is_empty(): return true
	for g in _held_grip.values(): if str((g as Dictionary).get("name", "")) == "nock": return true
	return false

func _process(delta: float) -> void:
	# someone ELSE took it from the bin while my bow still had it on (their copy is real): show it again
	if stashed and Net.online() and owner_peer != 0 and owner_peer != Props.my_id(): unstash()
	if stuck_t >= 0.0:
		if is_picked_up(): stuck_t = -1.0
		else:
			stuck_t -= delta
			if stuck_t < 0.0: freeze = false; return_home()             # nobody took it: back to the bin

## (fix6c-1115) a flight that RICOCHETED and came to rest on the still world (arrow.gd _rest): the real arrow lies there — along
## the surface, its shaft just clear of it (frozen kinematic like a stuck one: no depenetration pop, grab areas see it, a grab
## frees it, STUCK_S ⇒ bin)
const SHAFT_R := 0.006
func lie_at(at: Vector3, fwd: Vector3, n: Vector3) -> void:
	var nn := n.normalized(); var f := (fwd - nn * fwd.dot(nn)).normalized()
	if not f.is_finite() or f.length() < 0.5 or not nn.is_finite() or not at.is_finite(): unstash(); return
	var yb := -f
	var xb := yb.cross(nn).normalized()
	stashed = false; visible = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
	global_transform = Transform3D(Basis(xb, yb, xb.cross(yb).normalized()), at + nn * (SHAFT_R + 0.004))
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	stuck_t = STUCK_S
	Props.snap(self)

## ── PICK UP STUCK ARROWS (bowfix-1114, research §B.7/§C.3 fix 8 — B&S: the stuck arrow IS the item; pull it out, use it again).
## The arrow I shot is THIS one (the bow handed it to the flight, arrow.gd `item`): when the flight sticks into the world, this
## arrow appears there, frozen at the same pose (the tip as deep in as the flight's), grabbable; a grab frees it. Not taken in
## STUCK_S ⇒ home to the bin. A flight that doesn't stick (bounced, fell, into a moving thing) just shows it in the bin again.
const STUCK_S := 60.0
var stuck_t := -1.0                    ## seconds left stuck in the world (−1 = not stuck)
func stick_at(tip: Vector3, fwd: Vector3) -> void:
	var f := fwd.normalized()
	if not f.is_finite() or f.length() < 0.5 or not tip.is_finite(): unstash(); return
	var yb := -f
	var xb := yb.cross(Vector3.UP if absf(yb.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	var b := Basis(xb, yb, xb.cross(yb).normalized())
	stashed = false; visible = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
	global_transform = Transform3D(b, tip - f * length * 0.5)
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	stuck_t = STUCK_S
	Props.snap(self)

func pick_up(by: Node3D) -> void:
	if stuck_t >= 0.0:                                                 # pulled out of the target: a loose arrow again
		stuck_t = -1.0; freeze = false
	super.pick_up(by)

