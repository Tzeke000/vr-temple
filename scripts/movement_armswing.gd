@tool
extends XRToolsMovementProvider
## RUNNING (Zeke 10-26: "arm-swing sprint + joystick sprint; Settings: arm-swing / joystick / BOTH").
## research locomotion_daynight_pa_mass_2026-10-26 §1 — ArmSwinger (MIT) numbers, XR Tools' anti-phase jog gate,
## Blade & Sorcery's "stick steers, arms are the throttle", Meta comfort ceilings.
##
##  JOYSTICK : the left stick walks (XR Tools movement_direct, move_speed); CLICK the left stick = sprint ×2 (≤ sprint_speed)
##  ARM-SWING: pump your arms like running — hand speed RELATIVE TO YOUR HEAD (head bob / real walking don't count) in the
##             body's forward plane; it engages only after ~2 alternating strokes (a punch, throw, clap or wave never moves
##             you); 5-sample average-minus-highest + 0.12 s EMA; 0.45 m/s dead zone → full speed at 2.6 m/s hand speed;
##             speed walk→sprint with a slight ease-in; +7 / −10 m/s² limits; direction Head / Hands / Blend (default Blend)
##  BOTH     : (default) the stick steers when it's pushed and the arms are the throttle — the faster of the two, never added;
##             stick idle ⇒ pure arm-swing
##  Off in mid-air (no air control from swinging), while climbing, carrying something heavy or two-handed, or while a power
##  drives the body. Runs after movement_direct (order 10) and rewrites the player's ground_control_velocity.

@export var order : int = 11

const DEAD := 0.45
const FULL := 2.6
const ACCEL := 7.0
const DECEL := 10.0
const ENGAGE := 0.35
const DISENGAGE_S := 0.35
const ENGAGE_S := 0.45
const ENV_FALL := 2.5                   ## m/s per second: the held stroke peak decays this fast (a 1.6 Hz stroke ≈ 0.3 s gap)

var rig: Node3D                         ## rig_xr.gd (set by it)
var speed := 0.0                        ## current run speed (m/s, horizontal)
var swing := 0.0                        ## smoothed hand speed (m/s)
var _env := 0.0
var engaged := false
var _conf := 0.0
var _conf_t := 0.0
var _low_t := 0.0
var _hist := [[], []]
var _prev := [Vector3.INF, Vector3.INF]
var _prev_head := Vector3.INF
var _head_t := 0.0
var _head_v := Vector3.ZERO
var _head_w := Vector3.ZERO             ## (10-31) head angular velocity (origin frame) — a body turn isn't a pump
var _prev_hb := Basis()
var _hy := [-1.0, -1.0]                 ## each hand's height relative to the head
const PUMP_BELOW_HEAD := 0.25           ## (10-31) both hands at least this far below the eyes (shoulder line ≈ 0.25 m)
const PUMP_BALANCE := 0.4               ## (10-31) the slower arm moves ≥ 40 % of the faster one
var _pt := [0.0, 0.0]
var _pv := [Vector3.ZERO, Vector3.ZERO]
var _dir := Vector3.ZERO                ## low-passed run direction (world XZ)
var _cur_vel := Vector3.ZERO
var test_hand_vel = null                ## tests: [Vector3, Vector3] head-relative hand velocities instead of tracking

const SPIDER_SPRINT := 15.0             ## m/s — web-power top run speed (human sprint ≈ 7–10; Usain Bolt's peak 12.4)

func _mode() -> String: return str(Settings.get_value("comfort", "run_mode"))

func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool):
	if rig == null or delta <= 0.0: return
	var cam: XRCamera3D = rig.camera
	var head_f := -cam.global_basis.z; head_f.y = 0
	head_f = head_f.normalized() if head_f.length() > 0.01 else Vector3.FORWARD
	var head_r := head_f.cross(Vector3.UP)
	var v_walk := float(Settings.get_value("comfort", "move_speed"))
	var v_sprint := maxf(float(Settings.get_value("comfort", "sprint_speed")), v_walk)
	# SPIDER-MAN RUNS FASTER (Zeke 10-29: "as Spider-Man max running speed should be a lot faster than a normal human"):
	# with the web power on, the sprint ceiling is ×2.2 the human one (≥ SPIDER_SPRINT) and the stick sprint is ×4 the walk
	var pw = get_node_or_null("/root/Net/Powers")
	var spider: bool = pw != null and pw.has_method("mine") and pw.mine() == "web"
	if spider: v_sprint = maxf(v_sprint * 2.2, SPIDER_SPRINT)
	var mode := _mode()
	# ---- the stick as movement_direct left it (head frame: x = right, y = forward)
	var gcv: Vector2 = player_body.ground_control_velocity
	var stick_mag := clampf(gcv.length() / maxf(v_walk, 0.01), 0.0, 1.0)
	var stick_dir := (head_r * gcv.x + head_f * gcv.y)
	stick_dir = stick_dir.normalized() if stick_dir.length() > 0.01 else Vector3.ZERO
	# ---- arm swing
	_update_swing(delta, cam, head_f)
	var locked: bool = disabled or not player_body.on_ground or _busy_hands()
	var v_swing := 0.0
	# (10-31, Zeke 10-28 23:03 "a quick turn / wrist twist reads as arm-pumping and shoves me … must be WALKING before you
	# can run"): with run_needs_stick (default on) the arms are only the throttle while the stick is already moving you
	var needs_stick: bool = Settings.get_value("comfort", "run_needs_stick") != false
	if needs_stick and stick_mag <= 0.25: locked = true
	if mode != "joystick" and engaged and not locked:
		var x := clampf((swing - DEAD) / (FULL - DEAD), 0.0, 1.0)
		v_swing = v_walk + (v_sprint - v_walk) * pow(x, 1.3)
	# ---- stick sprint (left stick CLICK, held)
	var v_stick := stick_mag * v_walk
	if mode != "armswing" and stick_mag > 0.25 and rig.input_state(0).get("stick_click", false) and not locked:
		v_stick = minf(v_stick * (4.0 if spider else 2.0), v_sprint)
	if mode == "armswing": v_stick = stick_mag * v_walk          # (the stick still walks; it just doesn't sprint)
	# ---- choose speed + direction
	var want_speed := maxf(v_stick, v_swing)
	var want_dir := stick_dir
	if want_dir == Vector3.ZERO and v_swing > 0.0: want_dir = _swing_dir(delta, head_f)
	if want_dir == Vector3.ZERO: want_speed = 0.0
	# ---- acceleration limits (only above walking pace — the stick's own response stays exactly XR Tools')
	if want_speed > speed: speed = minf(want_speed, speed + ACCEL * delta)
	else: speed = maxf(want_speed, speed - DECEL * delta)
	if speed <= v_walk + 0.01 and v_swing <= 0.0 and v_stick <= v_walk + 0.01:
		speed = want_speed                                      # plain walking: untouched
		return
	var v := want_dir * speed
	player_body.ground_control_velocity = Vector2(v.dot(head_r), v.dot(head_f))

func _busy_hands() -> bool:
	var pk = rig.get("_pickups")
	var heavy := 0
	if pk is Array:
		for p in pk:
			var o = p.picked_up_object if p and is_instance_valid(p) else null
			if o == null: continue
			if o is RigidBody3D and (o as RigidBody3D).mass > Strength.ONE_HAND_KG * 0.5: return true
			heavy += 1
	if heavy >= 2: return true                               # two-handed hold
	var car = rig.get("_carrying")
	if car is Array and (car[0] or car[1]): return true      # carrying Iris
	return false

func _update_swing(delta: float, cam: XRCamera3D, head_f: Vector3) -> void:
	var vs := [Vector3.ZERO, Vector3.ZERO]
	if test_hand_vel != null:
		vs = test_hand_vel
	else:
		# velocity from position CHANGES over the real time between them (controller poses update per rendered frame,
		# physics may tick more often — per-tick deltas read 0 on the in-between ticks and halved the hand speed)
		var now := Time.get_ticks_usec() / 1e6
		var hp := cam.position
		var hb := cam.basis.orthonormalized()
		if _prev_head == Vector3.INF: _prev_head = hp; _head_t = now; _prev_hb = hb
		elif hp != _prev_head or not hb.is_equal_approx(_prev_hb):
			var dt := maxf(now - _head_t, 1e-3)
			_head_v = (hp - _prev_head) / dt
			# (10-31) the head's ANGULAR velocity too: turning your body swings both hands round you in opposite directions
			# along your facing — exactly the anti-phase signature of a pump (Zeke: "a quick turn reads as arm-pumping")
			var dq := Quaternion(hb * _prev_hb.inverse())
			var ang := dq.get_angle()
			_head_w = (dq.get_axis() * wrapf(ang, -PI, PI) / dt) if ang > 1e-5 else Vector3.ZERO
			_prev_head = hp; _head_t = now; _prev_hb = hb
		elif now - _head_t > 0.05: _head_v = Vector3.ZERO; _head_w = Vector3.ZERO
		for i in 2:
			var c: XRController3D = rig.left if i == 0 else rig.right
			var p := c.position                                  # origin-local: player locomotion doesn't count
			if _prev[i] == Vector3.INF or not c.get_has_tracking_data():
				_prev[i] = p; _pt[i] = now; continue
			if p != _prev[i]:
				_pv[i] = (p - _prev[i]) / maxf(now - float(_pt[i]), 1e-3); _prev[i] = p; _pt[i] = now
			elif now - float(_pt[i]) > 0.05: _pv[i] = Vector3.ZERO
			vs[i] = rig.global_basis * ((_pv[i] as Vector3) - _head_v - _head_w.cross(p - hp))
			_hy[i] = p.y - hp.y
	var body_r := head_f.cross(Vector3.UP)
	var sp := [0.0, 0.0]
	for i in 2:
		var v: Vector3 = vs[i]
		v -= body_r * v.dot(body_r)                              # forward + vertical only
		var h: Array = _hist[i]
		h.append(v.length()); if h.size() > 5: h.pop_front()
		var m := 0.0
		if h.size() >= 3:
			var srt := h.duplicate(); srt.sort()
			for k in srt.size() - 1: m += srt[k]
			m /= (srt.size() - 1)
		sp[i] = m
	var vl: Vector3 = vs[0]; var vr: Vector3 = vs[1]
	var conf := -(vl.dot(head_f) * vr.dot(head_f)) - vl.y * vr.y  # arms moving OPPOSITE ways ⇒ positive
	# (10-31, Zeke 10-28 23:06–23:10: "even a WAVE moved me", "raising a hand ABOVE my head triggered the run") — a jogging pump
	# is BOTH arms swinging comparably, below the shoulders: a hand up high, or one arm doing most of the moving, isn't running
	if test_hand_vel == null and (float(_hy[0]) > -PUMP_BELOW_HEAD or float(_hy[1]) > -PUMP_BELOW_HEAD): conf = minf(conf, 0.0)
	if minf(float(sp[0]), float(sp[1])) < PUMP_BALANCE * maxf(float(sp[0]), float(sp[1])): conf = minf(conf, 0.0)
	_conf = minf(_conf + conf * 20.0 * delta, 1.0) if conf > 0.0 else maxf(_conf - 2.0 * delta, 0.0)
	var s: float = 0.5 * (float(sp[0]) + float(sp[1]))
	# PEAK-HOLD ENVELOPE over the stroke: a hand's speed passes through 0 at every turnaround, and a plain average made the
	# run surge and sag twice per arm cycle (measured xr_run 10-26: 3.3–4.5 m/s at a steady pump). Hold the stroke's peak,
	# let it fall at ENV_FALL m/s per second, then smooth (τ 0.12 s).
	_env = maxf(s, _env - ENV_FALL * delta)
	swing = lerpf(swing, _env * 0.85, clampf(delta / 0.12, 0.0, 1.0))
	if _conf > ENGAGE and swing > DEAD:
		_conf_t += delta; _low_t = 0.0
		if _conf_t >= ENGAGE_S: engaged = true
	else:
		_low_t += delta
		if _low_t >= DISENGAGE_S: engaged = false; _conf_t = 0.0

func _swing_dir(delta: float, head_f: Vector3) -> Vector3:
	var setting := str(Settings.get_value("comfort", "run_dir"))
	var d := head_f
	if setting != "head":
		var cf := Vector3.ZERO
		var yaws := []
		for c in [rig.left, rig.right]:
			var f: Vector3 = -(c as XRController3D).global_basis.z; f.y = 0
			if f.length() > 0.05: cf += f.normalized(); yaws.append(atan2(f.x, f.z))
		var crossed: bool = yaws.size() == 2 and abs(wrapf(yaws[0] - yaws[1], -PI, PI)) > deg_to_rad(60.0)
		if cf.length() > 0.05 and not crossed:
			cf = cf.normalized()
			d = cf if setting == "hands" else (cf * 0.65 + head_f * 0.35).normalized()
	_dir = d if _dir == Vector3.ZERO else _dir.lerp(d, clampf(delta / 0.25, 0.0, 1.0)).normalized()
	return _dir
