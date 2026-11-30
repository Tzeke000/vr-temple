extends XRToolsMovementClimb
## ── 6A PHYSICS CLIMBING (climb6a-1114) ── XR Tools' climb, but the hold drives the BODY with your arms' FORCE (climb_phys.gd)
## instead of teleporting it 1:1 to the hand. Same grabbing, same handles, same signals, same mantle (movement_mantle.gd) — only
## the "how does the body move while I hold on" changed. The camera moves only from your own pull (or the momentum you already
## had): hold still on a bar and you hang still; pull down and you rise as fast as your arms can lift you.
## Web clings (power_web_vr.gd: meta "climb_kinematic") stay XR Tools' kinematic hold — Spider grip is a power, not muscle.
## IRIS_CLIMBPHYS=0 ⇒ the old kinematic climb everywhere.

var rig: Node3D                         ## the player (Strength reads its profile)
var phys_active := false                ## (tests) this tick ran the physics climb
var vel := Vector3.ZERO                 ## the body's velocity while climbing (its own: XR Tools zeroes the body's)
var hand_support := [0.0, 0.0]          ## (tests / rig friction) each hand's share of my weight
var hand_kg := [0.0, 0.0]               ## each hand's carried kg, smoothed the BONELAB way (HandPhys.smooth_load)
var foot := 0.0                         ## what my legs carry (1 ground, WALL_FOOT on a wall, 0 in the air)
var dangling := false
var caps := []                          ## this tick's per-hand lift limits (N) — the mantle reads them
var snaps := 0                          ## (tests) grips torn off (hand > SNAP_DISTANCE from its grip)
var gave_out := 0                       ## (tests) times the grip gave out (endurance empty)
var arm_pull := 0.0                     ## (tests) the last arm-length correction (m)
const FOOT_REACH := 0.6                 ## m — the knee-to-wall reach where the feet can smear (fix6alive-1115: was one 0.5 m ray)
var foot_hit := ""                      ## (tests) what the knee ray last hit: "name n.y" / "" (fix6alive-1115)
var _kin_mode := false                  ## this climb started on a kinematic hold (web cling) / with the switch off
## ── (swing9-1123, DK-9-T) BAR SWINGING (bar_swing.gd): hanging free from ONE bar (one hand, or both on the same bar) the body is a
## PENDULUM about the bar's axis — the joystick pumps (+) / brakes (−), letting go keeps the swing's exact velocity, and for
## BarSwing.CATCH_S after a release a HELD grip catches the next bar its palm reaches. Bars carry meta "bar_axis" (local unit axis)
## + "bar_half" (half length) and sit in group "swing_bar" (temple_gym.gd).
var swinging := false                   ## (tests) this tick ran the bar pendulum
var swing := {}                         ## (tests) the last swing state: r, theta, omega, amp, pump, bar
var test_pump = null                    ## (tests) a float overrides the joystick
var test_grip := [null, null]           ## (tests) true/false overrides "is this hand's grip held" for the catch
var catches := 0                        ## (tests) bars caught by the catch window
var _bar_release_t := -1.0              ## seconds since my last bar was let go (−1 = none pending)
var _last_bar: Node3D = null
var _e_own := 0.0                       ## the swing energy I put in myself (BarSwing.energy_own)
var _ctl_prev := [Vector3.ZERO, Vector3.ZERO]
var _rel_v := Vector3.ZERO              ## (swing9) the CoM velocity a release keeps (BarSwing.release_velocity), updated every swing tick
var release_v := Vector3.ZERO           ## (tests) the velocity the last bar release flew with
var _was_swinging := false
var _th := 0.0                          ## the swing's own state while swinging: angle (rad, + = toward f), …
var _om := 0.0                          ## … angular speed (rad/s) …
var _r := 0.5                           ## … the eye's radius from the bar (m) …
var _rd := 0.0                          ## … and its rate (the arms pulling in / letting out)
var _v_prev := Vector3.ZERO             ## the velocity the swing drove last tick (the camera is drawn a tick after the body moves)

func _kinematic() -> bool:
	if not ClimbPhys.enabled: return true
	for hd in [_left_handle, _right_handle]:
		if hd == null or not is_instance_valid(hd): continue
		var cl = hd.get_parent()
		if cl and cl.has_meta("climb_kinematic"): return true
	return false

func _climbable_rb(hd: Node3D) -> RigidBody3D:
	var n: Node = hd.get_parent() if hd else null
	for _k in 2:
		if n == null: return null
		if n is RigidBody3D: return n
		n = n.get_parent()
	return null

## (dec6c-1114, Zeke 21:0x "freezing should be no climbing") frozen SOLID (status_fx: co-op blizzard, mega ice ball) ⇒ no
## climbing: a climb can't start and a held one lets go (you fall — an ice block, not an anchor). SLOWED still climbs.
## Every climb, web clings too (a frozen hand can't hold a strand; frozen ⇒ power_web_vr casts nothing either).
var frozen_drops := 0                   ## (tests) climbable grips let go because I was frozen
var test_frozen = null                  ## (tests) true/false overrides status_fx
func _frozen() -> bool:
	if test_frozen != null: return bool(test_frozen)
	var pw = Net.get("powers") if Net else null
	var sf = pw.get("status") if pw else null
	return sf != null and sf.has_method("my_frozen") and bool(sf.my_frozen())

func _frozen_release() -> void:
	for pk in [_left_pickup_node, _right_pickup_node]:
		if pk and is_instance_valid(pk.picked_up_object) and pk.picked_up_object is XRToolsClimbable:
			frozen_drops += 1; pk.drop_object()

func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool):
	if (_left_handle != null or _right_handle != null or is_active) and _frozen():
		_frozen_release()
		_left_handle = null; _right_handle = null; _dominant = null
		_set_climbing(false, player_body)
		phys_active = false
		return
	if _kinematic() or (_kin_mode and is_active):
		phys_active = false
		return super(delta, player_body, disabled)
	if disabled or !enabled:
		_set_climbing(false, player_body)
		return
	if not is_instance_valid(_left_handle): _left_handle = null
	if not is_instance_valid(_right_handle): _right_handle = null
	if not is_instance_valid(_dominant): _dominant = null
	# a hand torn more than SNAP_DISTANCE off its grip lets go (as XR Tools) — (swing9) except while SWINGING on a bar: the body rides
	# the arc, so the controller sits up to a chord (2·r·sin(θ/2) ≈ 0.9 m at 104°, more on a tall avatar) off the bar while the hand is
	# ON it; a swing ends only by letting go of the grip
	if swinging: pass
	elif _left_handle and _left_controller.global_position.distance_to(_left_handle.global_position) > SNAP_DISTANCE:
		snaps += 1; _left_pickup_node.drop_object()
	if not swinging and _right_handle and _right_controller.global_position.distance_to(_right_handle.global_position) > SNAP_DISTANCE:
		snaps += 1; _right_pickup_node.drop_object()
	_set_climbing(_dominant != null, player_body)
	if !is_active:
		swinging = false; _was_swinging = false
		_catch_tick(delta)
		phys_active = false; dangling = false; hand_support = [0.0, 0.0]
		for i in 2: hand_kg[i] = HandPhys.smooth_load(float(hand_kg[i]), 0.0, delta)
		return
	phys_active = true
	var M: float = Strength.body_kg(rig) if rig else 75.0
	var cam: Node3D = player_body.camera_node
	var fwd: Vector3 = -cam.global_transform.basis.z
	var k: float = float(rig.get("tracking_scale")) if rig and rig.get("tracking_scale") != null else 1.0
	var sh: Array = ClimbPhys.shoulders(cam.global_position, fwd, k)
	var idx := []; var hands := []
	var ctrls := [_left_controller, _right_controller]
	var hds := [_left_handle, _right_handle]
	for i in 2:
		if hds[i] != null: idx.append(i)
	var cap: float = ClimbPhys.hand_cap(rig, idx.size())
	caps = []
	for i in idx:
		var hd: Node3D = hds[i]
		var vh := Vector3.ZERO
		var rb := _climbable_rb(hd)
		if rb:
			vh = rb.linear_velocity + rb.angular_velocity.cross(hd.global_position - rb.global_position)
		hands.append({"grip": hd.global_position, "ctrl": (ctrls[i] as Node3D).global_position, "shoulder": sh[i], "cap": cap, "vh": vh})
		caps.append(cap)
	foot = _foot(player_body, hands)
	var r := ClimbPhys.forces(hands, vel, M, fwd, foot)
	# the reaction goes into a grip that can move (a swinging pole, a hanging plank)
	for j in idx.size():
		var rb := _climbable_rb(hds[idx[j]])
		if rb: PhysSafe.force_at(rb, -(r.f[j] as Vector3), (hands[j].grip as Vector3) - rb.global_position, "movement_climb_phys.gd:physics_movement")
	var sw := _swing_setup(idx, hds, cam, fwd)
	vel = ClimbPhys.accel(vel, r.total, M, delta)
	swinging = not sw.is_empty()
	if swinging:
		vel = _swing_tick(sw, idx, ctrls, player_body, cam, M, delta)
	_was_swinging = swinging
	var p0 := player_body.global_position
	vel = ClimbPhys.move(player_body, vel, delta)
	var moved := player_body.global_position - p0
	var shs := []; var grips := []
	for j in idx.size():
		shs.append((sh[idx[j]] as Vector3) + moved); grips.append(hands[j].grip)
	if not swinging:                                                     # (swing9) on a bar the swing's own radius IS the arm
		var al: Array = ClimbPhys.arm_limit(player_body, vel, shs, grips, ClimbPhys.ARM_LEN * k)
		vel = al[0]; arm_pull = (al[1] as Vector3).length()
	player_body.velocity = Vector3.ZERO
	_averager.add_distance(delta, player_body.global_position - p0)
	# load per hand (BONELAB: hanging = body kg, half each) + dangle + endurance
	hand_support = [0.0, 0.0]
	for j in idx.size(): hand_support[idx[j]] = float(r.support[j])
	# a STRAIGHT arm (at the arm-length limit) carries its whole share even where the muscles gave out — the grip still holds it
	var eye_moved := player_body.camera_node.global_position
	var sh2: Array = ClimbPhys.shoulders(eye_moved, fwd, k)
	for j in idx.size():
		if (sh2[idx[j]] as Vector3).distance_to(hands[j].grip) >= ClimbPhys.ARM_LEN * k - 0.01:
			hand_support[idx[j]] = maxf(float(hand_support[idx[j]]), (1.0 - foot) / float(idx.size()))
	for i in 2: hand_kg[i] = HandPhys.smooth_load(float(hand_kg[i]), float(hand_support[i]) * M, delta)
	dangling = bool(r.dangle)
	if rig and ClimbPhys.hang_endurance:                                # (7A) off by default: hanging never tires you (BONELAB/B&S)
		var kgs := []
		for i in idx: kgs.append(float(hand_kg[i]))
		var sp := Strength.profile(rig); var ff := Strength.fresh_factor(rig)
		var left := Strength.exert(rig, ClimbPhys.endure_kg_hands(kgs, sp.lift_one_kg * ff, sp.lift_two_kg * ff), delta)
		if left <= 0.0 and float(r.hang_kg) > 1.0:                        # the grip gives out
			gave_out += 1
			for pk in [_left_pickup_node, _right_pickup_node]:
				if pk and pk.picked_up_object is XRToolsClimbable: pk.drop_object()
			if rig.has_method("haptic"): rig.haptic("L", 0.6, 0.15); rig.haptic("R", 0.6, 0.15)
	return true

## (7A) the climb's LEG SHAPE for my avatar (avatar_body.climb_state): "" not climbing / feet on the ground, "up" rising (pulling up),
## "wall" smearing on a wall face, "dangle" hanging free. The kinematic climb (web cling / IRIS_CLIMBPHYS=0) has no foot reading:
## "dangle" unless the body is on the ground.
func climb_state(player_body = null) -> String:
	if not is_active: return ""
	if not phys_active:
		return "" if player_body != null and player_body.get("on_ground") == true else "dangle"
	if foot >= 1.0: return ""
	if vel.y > 0.2: return "up"
	if foot > ClimbPhys.DANGLE_FEET: return "wall"
	return "dangle"

## what my legs carry: the ground = all of it; a wall face right in front of my knees = WALL_FOOT (smearing); else nothing
func _foot(player_body: XRToolsPlayerBody, hands: Array) -> float:
	if player_body.on_ground: return 1.0
	var space := player_body.get_world_3d().direct_space_state
	# the knee from the EYES: while climbing XR Tools collapses the body to the head (override_player_height 0) and moves it
	# up under the camera every tick, so the body's position isn't the feet
	var k: float = float(rig.get("tracking_scale")) if rig and rig.get("tracking_scale") != null else 1.0
	var knee := player_body.camera_node.global_position + Vector3.DOWN * 1.15 * k
	# (fix6alive-1115) the legs find the wall the climber FACES, not only where the hands are: one ray toward the grips' average
	# missed the wall whenever the hands were spread to one side (xr/mantle on 6A: knee 0.28 m off the face, ray (0.63, 0, 0.78)
	# ALONG the wall ⇒ foot 0 ⇒ every one-hand re-grab dropped the body to a straight arm and the endurance gave out). BONELAB's
	# feet are a physical ball that touches the face (StepState Foothold). Rays: toward the grips' average, toward each grip,
	# and straight ahead (camera yaw); any wall face (|n.y| < 0.5) within FOOT_REACH carries WALL_FOOT.
	var dirs := []
	var to := Vector3.ZERO
	for h in hands:
		var dh: Vector3 = (h.grip as Vector3) - knee; dh.y = 0.0
		to += dh
		if dh.length() > 1e-3: dirs.append(dh.normalized())
	if to.length() > 1e-3: dirs.push_front(to.normalized())
	var fw := -player_body.camera_node.global_transform.basis.z; fw.y = 0.0
	if fw.length() > 1e-3: dirs.append(fw.normalized())
	if dirs.is_empty(): return 0.0
	foot_hit = ""
	for dv in dirs:
		var q := PhysicsRayQueryParameters3D.create(knee, knee + (dv as Vector3) * FOOT_REACH * k, Layers.WORLD)
		q.exclude = [player_body.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty(): continue
		foot_hit = "%s %.2f" % [(hit.collider as Node).name if hit.collider else "?", (hit.normal as Vector3).y]
		if absf((hit.normal as Vector3).y) < 0.5: return ClimbPhys.WALL_FOOT
	if foot_hit == "": foot_hit = "miss knee %s dirs %d" % [knee.snapped(Vector3.ONE * 0.01), dirs.size()]
	return 0.0

func _set_climbing(active: bool, player_body: XRToolsPlayerBody) -> void:
	if active == is_active: return
	if active: _kin_mode = _kinematic()
	if _kin_mode: return super(active, player_body)
	if active: vel = player_body.velocity                             # grabbing mid-air keeps the momentum I had
	super(active, player_body)
	if not active:
		if swinging:                                                  # (swing9) a bar release flies with the body's CoM momentum
			vel = _rel_v; release_v = _rel_v
			_bar_release_t = 0.0                                      # … and the catch window opens
		player_body.velocity = vel                                    # letting go keeps it too — no fling ×, no forward push
		dangling = false
		swinging = false

## (swing9) ONE SWING TICK. The swing keeps its OWN state (θ, ω, r, ṙ) — integrating it from the camera each tick mixed two
## frames (the arm spring works on the shoulder→grip line, the swing on the eye's; the camera is drawn a tick after the body moves)
## and leaked ~1 rad/s² of the arm damper into the swing (unit R2 drifted one way and tore the grip at 60°). The ARMS set the radius:
## r follows where the controllers say the eye is (pull down ⇒ shorter ⇒ faster — real angular momentum, ω·r² kept); the pendulum
## sets θ. The body is driven onto that point every tick. → the body velocity for this tick
func _swing_tick(sw: Dictionary, idx: Array, ctrls: Array, player_body: XRToolsPlayerBody, cam: Node3D, M: float, delta: float) -> Vector3:
	var ax: Vector3 = sw.axis; var f: Vector3 = sw.f; var piv: Vector3 = sw.pivot
	# where the controllers put my eye: the eye relative to the hands' midpoint, hung from the grips' midpoint
	var cm := Vector3.ZERO
	for i in idx: cm += (ctrls[i] as Node3D).global_position
	cm /= float(idx.size())
	var want_eye: Vector3 = piv + (cam.global_position - cm)
	var wst := BarSwing.state(want_eye, Vector3.ZERO, piv, ax, f)
	var r_want: float = clampf(float(wst.r), BarSwing.R_MIN, ClimbPhys.ARM_LEN - ClimbPhys.SHOULDER_DOWN + 0.05)
	if not _was_swinging:
		_v_prev = vel
		var st := BarSwing.state(cam.global_position, vel, piv, ax, f)
		_th = float(st.theta); _om = float(st.omega); _r = float(st.r); _rd = float(st.vr)
		# the speed I grabbed with is mine — a run-up / a jump to the bar (≥ ENTRY_OWN m/s along the arc); sagging into a hang isn't
		_e_own = 0.5 * _om * _om if absf(_om * _r) >= BarSwing.ENTRY_OWN else 0.0
		for i in idx: _ctl_prev[i] = (ctrls[i] as Node3D).position
	var pump := _pump_input()
	var Ls: float = _r + BarSwing.LEG_EXTRA
	var e_now := BarSwing.energy(_th, _om, Ls)
	var arm_v := 0.0                                                          # my real arms working (controllers in the origin frame)
	for i in idx:
		var lp: Vector3 = (ctrls[i] as Node3D).position
		arm_v = maxf(arm_v, lp.distance_to(_ctl_prev[i]) / maxf(delta, 1e-4))
		_ctl_prev[i] = lp
	_e_own = BarSwing.energy_own(_e_own, e_now, pump, arm_v)
	var settle: bool = e_now > _e_own + 0.002 * BarSwing.G / Ls
	# the radius: a critically damped follow of the arms (ω 12 rad/s), the pull's speed capped (a fast pull-up ≈ 1 m/s)
	var r0 := _r
	_rd += (BarSwing.ARM_W * BarSwing.ARM_W * (r_want - _r) - 2.0 * BarSwing.ARM_W * _rd) * delta
	_rd = clampf(_rd, -BarSwing.PULL_MAX, BarSwing.PULL_MAX)
	_r = clampf(_r + _rd * delta, BarSwing.R_MIN, ClimbPhys.ARM_LEN - ClimbPhys.SHOULDER_DOWN + 0.05)
	_om *= (r0 * r0) / (_r * _r)                                              # angular momentum kept as the arms pull in / let out
	_om = BarSwing.step_omega(_th, _om, _r, pump, M, idx.size(), delta, settle)
	_th += _om * delta
	var q := f * sin(_th) - Vector3.UP * cos(_th)
	var tg := f * cos(_th) + Vector3.UP * sin(_th)
	# drive the body with the ARC's velocity (XR Tools re-seats the climbing body under the camera every tick, so a position target
	# on the body fights it) + a gentle pull toward the swing's point (the camera is drawn a tick late: predict it a tick on) — a
	# wall / a bar in the way slides the body (ClimbPhys.move) and the swing's state follows it back
	var v := tg * (_om * _r) + q * _rd
	var cam_now: Vector3 = cam.global_position + _v_prev * delta
	var drift: Vector3 = (piv + q * _r) - cam_now
	drift -= ax * drift.dot(ax)
	if drift.length() > 0.25:                                                 # blocked: the swing gives way to where I really am
		var st2 := BarSwing.state(cam_now, v, piv, ax, f)
		_th = float(st2.theta); _r = float(st2.r); _om = 0.0 if absf(_om) < 0.2 else _om * 0.5
	else:
		v += drift * BarSwing.DRIFT_K
	_v_prev = v
	_rel_v = BarSwing.release_velocity(tg, _om, _r, q, _rd)               # what letting go flies with (the CoM's momentum)
	swing = {"r": _r, "theta": _th, "omega": _om, "pump": pump, "bar": sw.bar, "amp": BarSwing.amplitude(_th, _om, Ls),
		"settle": settle, "e": e_now, "own": _e_own, "vr": _rd, "r_want": r_want}
	_last_bar = sw.bar
	return v

## (swing9) the bar I'm swinging on, or {} — dangling, every gripping hand on ONE swing bar (both hands on the same bar, or one)
func _swing_setup(idx: Array, hds: Array, cam: Node3D, fwd: Vector3) -> Dictionary:
	if not BarSwing.enabled or idx.is_empty() or foot > ClimbPhys.DANGLE_FEET: return {}
	var bar: Node3D = null
	for i in idx:
		var cl = (hds[i] as Node3D).get_parent()
		if cl == null or not (cl as Node).has_meta("bar_axis"): return {}
		if bar != null and cl != bar: return {}                           # two different bars: the 6A climb (monkey-bar hand-over-hand)
		bar = cl
	var ax: Vector3 = (bar.global_basis * (bar.get_meta("bar_axis") as Vector3)).normalized()
	if absf(ax.y) > 0.3: return {}                                        # not a horizontal bar
	var h: float = float(bar.get_meta("bar_half", 1.0))
	var piv := Vector3.ZERO
	for i in idx: piv += BarSwing.on_axis((hds[i] as Node3D).global_position, bar.global_position, ax, h)
	piv /= float(idx.size())
	var f := BarSwing.plane_fwd(ax, fwd)
	if f == Vector3.ZERO: return {}
	if cam.global_position.y > piv.y: return {}                          # above the bar (a mantle / a press): not a hang
	return {"bar": bar, "axis": ax, "pivot": piv, "f": f}

## (swing9) the pump: the joystick (either hand's, the one pushed further) — forward = pump, back = brake
func _pump_input() -> float:
	if test_pump != null: return float(test_pump)
	var best := 0.0
	for c in [_left_controller, _right_controller]:
		if c == null or not is_instance_valid(c): continue
		var y: float = (c as XRController3D).get_vector2("primary").y
		if absf(y) > absf(best): best = y
	return clampf(best, -1.0, 1.0)

## (swing9) THE CATCH WINDOW: for CATCH_S after letting go of a bar, an EMPTY hand whose grip is HELD catches a swing bar its palm
## comes within CATCH_R of (the surface) — the release→regrab of a bar-to-bar flight without a frame-perfect squeeze
func _catch_tick(delta: float) -> void:
	if _bar_release_t < 0.0: return
	_bar_release_t += delta
	if _bar_release_t > BarSwing.CATCH_S or not BarSwing.enabled: _bar_release_t = -1.0; return
	var pks := [_left_pickup_node, _right_pickup_node]
	for i in 2:
		var pk = pks[i]
		if pk == null or not is_instance_valid(pk) or is_instance_valid(pk.picked_up_object): continue
		# the grip of record is the rig's ONE grab rule (rig_xr.grab_held, BONELAB's 0.99 / 0.5 band) — XR Tools' own grip_pressed isn't
		# driven on the rig (xr/barswing X4 caught nothing with it)
		var held: bool
		if test_grip[i] != null: held = bool(test_grip[i])
		elif rig and rig.has_method("grab_held"): held = rig.grab_held(i)
		else: held = bool(pk.get("grip_pressed"))
		if not held: continue
		var palm: Vector3 = (rig.hand_target(i) as Node3D).global_position if rig and rig.has_method("hand_target") else (pk as Node3D).global_position
		var best: Node3D = null; var bd := BarSwing.CATCH_R
		for b in get_tree().get_nodes_in_group("swing_bar"):
			var bn := b as Node3D
			if bn == null or not bn.has_meta("bar_axis"): continue
			var ax: Vector3 = (bn.global_basis * (bn.get_meta("bar_axis") as Vector3)).normalized()
			var d := palm.distance_to(BarSwing.on_axis(palm, bn.global_position, ax, float(bn.get_meta("bar_half", 1.0)))) - float(bn.get_meta("bar_r", 0.035))
			if d < bd: bd = d; best = bn
		if best:
			pk._pick_up_object(best)
			if is_instance_valid(pk.picked_up_object):
				catches += 1; _bar_release_t = -1.0
				if rig and rig.has_method("haptic"): rig.haptic("L" if i == 0 else "R", 0.5, 0.08)
				return
