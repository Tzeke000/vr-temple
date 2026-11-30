@tool
extends XRToolsMovementProvider
## SWIMMING IN VR (water-1105, docket W9 — the model is swim.gd, shared with the desktop player).
## Neck-deep in the river the body floats (eyes just above the surface) and this provider drives it exclusively:
##  · ARM STROKES — each tracked hand under the water pushes me opposite to how it moves through the water, with a
##    paddle's drag: full with the palm facing the motion, ~20 % edge-on, so a real stroke (pull flat, feather back)
##    moves me and splashing about mostly doesn't. Hand speed is measured RELATIVE TO MY HEAD in the tracking space (my
##    own drift, the current, snap turns and leaning don't count as strokes) — the same trick as the arm-swing run
##    (movement_armswing.gd). Pull water UP to dive, push it DOWN to come up. Research prototypes gate strokes with a
##    button (to tell strokes from gestures); the palm-drag model does that physically, with no button to learn.
##  · the LEFT STICK still swims (comfort), along where I look — look down + push = dive.
##  · a soft haptic tick per strong stroke (the water pushing back).
## Off while climbing, webbing, flying or carried — those drive the body. Order 13: after the stick (10) and the run (11),
## before the mantle (14) and XR Tools' climb (15). Touch bottom where I can stand and I walk out (the banks slope).

@export var order : int = 13

const Swim := preload("res://scripts/swim.gd")
var rig: Node3D                         ## rig_xr.gd (set by it)
var swim = Swim.new()
var _prev := [Vector3.INF, Vector3.INF] ## hand positions relative to the head, in the origin's frame
var _hap_t := [0.0, 0.0]
## (triage-1106) the haptic tick reads a SMOOTHED, TIME-CORRECT hand velocity and fires ONCE per stroke: physics runs at 90 Hz but a
## controller's pose only changes per rendered frame, so at a lower render rate most ticks see the hand still and one
## sees the whole frame's move — a 4–9× velocity spike that made an edge-on splash buzz (xr/swim X4: 24 felt) and a
## 0.4 s pull buzz twice per hand with the 0.35 s timer (X3: 26 felt for 6 strokes). Thrust keeps the raw velocity
## (the impulse over a frame is the same); only the "a stroke landed" gate is smoothed and re-armed when the push ends.
const HAP_TAU := 0.08                   ## s — the gate's velocity smoothing
## (batch3body-1107) both in units of the 11-06 paddle (STROKE_K 1.4): thrust grew with STROKE_K, so a feathered edge-on
## return crossed the old 1.0 and buzzed (xr/swim X4: 4 felt) — the gate is on the HAND's motion, not the new thrust
const HAP_ON := 1.0 * Swim.STROKE_K / 1.4      ## m/s² of a hand's thrust ⇒ a stroke (buzz)
const HAP_REARM := 0.5 * Swim.STROKE_K / 1.4   ## …and it re-arms once that hand's push falls under this (the feathered return)
var _hap_v := [Vector3.ZERO, Vector3.ZERO]
var _hap_armed := [true, true]
var _hap_low := [0.0, 0.0]                   ## how long that hand's push has been under HAP_REARM (re-arms at HAP_LOW_S)
const HAP_LOW_S := 0.15
var _pose_at := [Vector3.INF, Vector3.INF]   ## the gate's own sample: the hand where its pose last CHANGED…
var _pose_age := [0.0, 0.0]                  ## …and the time since — a render hitch's whole jump over its real duration
var _pose_v := [Vector3.ZERO, Vector3.ZERO]  ## the hand's velocity over that span (held until the pose moves again)
var test_hands = null                   ## tests: [{v, n, wet}, {v, n, wet}] instead of tracking
var strokes := 0                        ## (tests) power strokes felt

func _busy(player_body: XRToolsPlayerBody) -> bool:
	for p in player_body._movement_providers:
		if p is XRToolsMovementClimb and p.is_active: return true
	var pw = rig.get_node_or_null("PowerWebVR")
	if pw and pw.get("web") != null and (pw.web.is_on(0) or pw.web.is_on(1)): return true
	if pw and pw.get("fly") != null and pw.fly.flying: return true
	if rig.get("_sit") != null: return true                       # sat on a seat
	return false

func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool):
	if rig == null or delta <= 0.0 or Engine.is_editor_hint(): return
	var cam: XRCamera3D = rig.camera
	var on := swim.update(player_body.global_position, cam.global_position.y, player_body.on_ground)
	if not on:
		player_body.ground_control_velocity *= swim.wade           # wading: the water drags on my legs
		_prev = [Vector3.INF, Vector3.INF]; _hap_v = [Vector3.ZERO, Vector3.ZERO]; _pose_at = [Vector3.INF, Vector3.INF]
		return
	if disabled or _busy(player_body):
		_prev = [Vector3.INF, Vector3.INF]; _hap_v = [Vector3.ZERO, Vector3.ZERO]; _pose_at = [Vector3.INF, Vector3.INF]
		return
	var surf: float = swim.info.surf
	# the strokes
	var hands: Array = test_hands if test_hands != null else _hands(delta, cam, surf)
	var thrust: Vector3 = Swim.stroke_thrust(hands)
	for i in mini(2, hands.size()):
		_hap_t[i] = maxf(_hap_t[i] - delta, 0.0)
		var h: Dictionary = hands[i]
		_hap_v[i] = (_hap_v[i] as Vector3).lerp(h.get("vg", h.v), clampf(delta / HAP_TAU, 0.0, 1.0))
		var push := Swim.stroke_thrust([{"v": _hap_v[i], "n": h.get("n", Vector3.ZERO), "wet": h.get("wet", false)}]).length()
		_hap_low[i] = (_hap_low[i] + delta) if push < HAP_REARM else 0.0
		if _hap_low[i] >= HAP_LOW_S: _hap_armed[i] = true             # (the feathered return, not a dip mid-pull)
		# (only a stroke that PUSHES — a flat palm pulling — buzzes; a feathered return or a splash doesn't)
		if push > HAP_ON and _hap_armed[i] and _hap_t[i] <= 0.0:
			strokes += 1; _hap_t[i] = 0.2; _hap_armed[i] = false
			if rig.has_method("haptic"): rig.haptic("L" if i == 0 else "R", 0.18, 0.04)
	# the stick: along where I look (pitch included)
	var gcv := player_body.ground_control_velocity
	var speed := maxf(float(rig.get("move").get("max_speed")) if rig.get("move") else 3.0, 0.1)
	var stick := Vector2(gcv.x, gcv.y) / speed
	var wish: Vector3 = (-cam.global_basis.z) * stick.y + cam.global_basis.x * stick.x
	player_body.ground_control_velocity = Vector2.ZERO
	swim.speed_k = Swim.my_speed_k(rig)                                  # (8B DK-D8-37) water users swim 2×, strong ones faster
	var v: Vector3 = swim.step(player_body.velocity, cam.global_position.y, wish.limit_length(1.0), 0.0, thrust, delta)
	player_body.move_player(v)
	return true

## each hand: its velocity through the water as a stroke (head-relative, tracking space → world), its palm normal, wet?
func _hands(delta: float, cam: XRCamera3D, surf: float) -> Array:
	var out := []
	var ob: Basis = rig.global_basis
	var head_l: Vector3 = rig.to_local(cam.global_position)
	for i in 2:
		var c: XRController3D = (rig.get("palm_l") if i == 0 else rig.get("palm_r"))
		if c == null or not c.get_has_tracking_data(): c = rig.left if i == 0 else rig.right
		var rel: Vector3 = rig.to_local(c.global_position) - head_l
		var v := Vector3.ZERO
		if _prev[i] != Vector3.INF: v = ob * ((rel - _prev[i]) / delta)
		_prev[i] = rel
		_pose_age[i] += delta
		if _pose_at[i] == Vector3.INF: _pose_at[i] = rel; _pose_age[i] = 0.0; _pose_v[i] = Vector3.ZERO
		elif not rel.is_equal_approx(_pose_at[i]):
			_pose_v[i] = ob * ((rel - _pose_at[i]) / maxf(_pose_age[i], delta)); _pose_at[i] = rel; _pose_age[i] = 0.0
		elif _pose_age[i] > 0.25: _pose_v[i] = Vector3.ZERO         # (a hand held still — not a slow frame: the sim draws 10–22 fps)
		# OpenXR grip/palm pose: +X is the palm normal — away from the palm on the left hand, into it on the right
		var n: Vector3 = c.global_basis.x * (1.0 if i == 0 else -1.0)
		out.append({"v": v, "vg": _pose_v[i], "n": n, "wet": c.global_position.y < surf + 0.02})
	return out
