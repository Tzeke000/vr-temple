@tool
extends XRToolsMovementProvider
## RUNNING (Zeke 10-26: "arm-swing sprint + joystick sprint; Settings: arm-swing / joystick / BOTH").
## research locomotion_daynight_pa_mass_2026-10-26 §1 — ArmSwinger (MIT) numbers, XR Tools' anti-phase jog gate,
## Blade & Sorcery's "stick steers, arms are the throttle", Meta comfort ceilings.
##
##  JOYSTICK : the left stick walks (XR Tools movement_direct at my avatar's walk, Gait); CLICK the left stick = my full sprint
##  ARM-SWING: pump your arms like running — hand speed RELATIVE TO YOUR HEAD (head bob / real walking don't count) in the
##             body's forward plane; it engages only after ~2 alternating strokes (a punch, throw, clap or wave never moves
##             you); 5-sample average-minus-highest + 0.12 s EMA; 0.45 m/s dead zone → full speed at 2.6 m/s hand speed;
##             speed walk→sprint with a slight ease-in; +7 / −10 m/s² limits; direction Head / Hands / Blend (default Blend)
##  BOTH     : (default) the stick steers when it's pushed and the arms are the throttle — the faster of the two, never added
##  STICK MAXED (VR-251, Zeke 11-11: "that's how you start moving when you don't want to just because you're swinging your
##             arms — should be maxed forward or maxed back"): with run_needs_stick (default on) the arms count ONLY while the
##             left stick is pushed FULLY forward (run forward) or FULLY back (run backward, capped at BACK_FRAC of the sprint);
##             stick idle or part-way ⇒ arm swing ignored, the stick walks as normal. Off ⇒ the old free arm-swing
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
## (DK-52, Zeke VR 11-08: "if I barely move my hands up and down — almost like finger drumming — it still thinks I'm running;
## there has to be an actual LENGTH of motion") — a REAL STROKE: each hand's head-relative path, in the body's forward +
## vertical plane, must span ≥ MIN_STROKE peak-to-peak within the last STROKE_WIN seconds. Measured on his labelled mocap
## take (state/vr_temple/recordings/zeke_mocap_armpump_2026-11-08.jsonl, replayed in unit/armswing_stroke_unit.gd): his
## "this should NOT be a run" demos span 0.19–0.32 m (per-second medians, the slower hand) at ~3.5 Hz and 1.4–1.9 m/s hand
## speed — fast enough to pass DEAD, which is the bug; his "this IS a run" / "normal" / "excessive" demos span 0.44–1.0 m
## (0.7 s windows, the worst hand of every second ≥ 0.44 except the transitions). 0.40 sits in that gap.
const MIN_STROKE := 0.40                ## m, real (÷ tracking scale), per hand, peak-to-peak
const STROKE_WIN := 0.7                 ## s — a ~0.7 Hz pump still completes a stroke inside it
var stroke := [0.0, 0.0]                ## each hand's current stroke span (m, real) — read by tests
var _trail := [[], []]                  ## per hand: [time, Vector2(forward, up)] head-relative samples over STROKE_WIN
var test_track = null                   ## tests: {now, head_pos, head_basis, l, r} — origin-local poses instead of tracking
var _pt := [0.0, 0.0]
var _pv := [Vector3.ZERO, Vector3.ZERO]
var _dir := Vector3.ZERO                ## low-passed run direction (world XZ)
var _cur_vel := Vector3.ZERO
var test_hand_vel = null                ## tests: [Vector3, Vector3] head-relative hand velocities instead of tracking

## (VR-251) the stick gate: the deadzone-adjusted left stick's FORWARD axis (y) must reach ±STICK_MAX to arm the swing and
## stays armed down to ±STICK_HOLD (hysteresis: a thumb easing off the rim at 0.88 doesn't flicker the run on/off). 0.9 —
## no VR title publishes its number (Natural Locomotion gates arm-swing on a held button instead); a worn or circular-gate
## stick at "full" still reads ≥ 0.95, and a 25° diagonal at full tilt reads 0.906 — still "forward", a 45° one (0.71) isn't.
const STICK_MAX := 0.9
const STICK_HOLD := 0.8
## (VR-251) running BACKWARD is ~30 % slower than forward in people (shorter strides — Uthoff et al., high-school backward
## vs forward sprint, citing the literature) and backward self-motion is the sicker direction in VR (SilverCycling 2024
## removed backward motion for that reason) ⇒ the arm-swing backward run tops out at 0.7 × my forward sprint (never below walk)
const BACK_FRAC := 0.7
var stick_gate := 0                     ## +1 maxed forward, −1 maxed back, 0 neither (hysteresis state) — read by tests
var test_stick = null                   ## tests: Vector2 deadzone-adjusted left stick instead of the controller
## (solid9-1123, DK-9-S, Zeke 11-23 01:2x "surfing starts whenever you SPRINT") the player is ASKING to sprint this tick: the stick
## CLICK sprint (held, stick pushed) OR the arm-swing sprint motion driving the run above walking pace. An INPUT, not a speed —
## the earth surf reads it (power_web_vr → earth_casts.sprint_input). One tick behind the earth tick at worst.
var sprint_input := false

## (VR-251) the hysteresis gate on the stick's forward axis → +1 / −1 / 0 (pure: state in stick_gate)
func gate_stick(y: float) -> int:
	if stick_gate > 0 and y >= STICK_HOLD: return stick_gate
	if stick_gate < 0 and y <= -STICK_HOLD: return stick_gate
	stick_gate = 1 if y >= STICK_MAX else (-1 if y <= -STICK_MAX else 0)
	return stick_gate

const SPIDER_SPRINT := 15.0             ## m/s — web-power top run speed (human sprint ≈ 7–10; Usain Bolt's peak 12.4)

func _mode() -> String: return str(Settings.get_value("comfort", "run_mode"))

func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool):
	sprint_input = false
	if rig == null or delta <= 0.0: return
	var cam: XRCamera3D = rig.camera
	var head_f := -cam.global_basis.z; head_f.y = 0
	head_f = head_f.normalized() if head_f.length() > 0.01 else Vector3.FORWARD
	var head_r := head_f.cross(Vector3.UP)
	# (stride-1105, Zeke 11-05) walk + FULL sprint from my avatar's own legs (rig.gait_speeds — Gait's Froude scaling: a giant
	# runs faster, a short avatar slower). Speeds here are XR Tools ground-control units = world m/s ÷ tracking scale
	# (PlayerBody multiplies by XRServer.world_scale — the old ×k here and in rig_xr counted the scale twice, S6)
	var k: float = float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0
	var gs: Vector2 = rig.gait_speeds() if rig.has_method("gait_speeds") else Vector2(Gait.WALK_REF, Gait.SPRINT_REF)
	var v_walk := gs.x
	var v_sprint := maxf(gs.y, v_walk)
	# SPIDER-MAN RUNS FASTER (Zeke 10-29: "as Spider-Man max running speed should be a lot faster than a normal human"):
	# with the web power on, the sprint ceiling is the power's own (≥ SPIDER_SPRINT — powers keep their numbers, stride-1105)
	var pw = get_node_or_null("/root/Net/Powers")
	var spider: bool = pw != null and pw.has_method("mine") and pw.mine() == "web"
	if spider: v_sprint = maxf(v_sprint, SPIDER_SPRINT)
	v_walk /= k; v_sprint /= k
	var smul: float = rig.status_mult() if rig.has_method("status_mult") else 1.0   # (6C water W4) slowed / FROZEN: the arms run slower too (Q7)
	v_walk *= smul; v_sprint *= smul
	# (rig_xr TRACKING SCALE) my arms' speed is measured in the scaled world: the swing thresholds read it back in real m/s
	var mode := _mode()
	# ---- the stick as movement_direct left it (head frame: x = right, y = forward)
	var gcv: Vector2 = player_body.ground_control_velocity
	var stick_mag := clampf(gcv.length() / maxf(v_walk, 0.01), 0.0, 1.0)
	var stick_dir := (head_r * gcv.x + head_f * gcv.y)
	stick_dir = stick_dir.normalized() if stick_dir.length() > 0.01 else Vector3.ZERO
	# ---- arm swing
	_update_swing(delta, cam, head_f, k)
	var locked: bool = disabled or not player_body.on_ground or _busy_hands()
	var v_swing := 0.0
	# (10-31, Zeke 10-28 23:03 "a quick turn / wrist twist reads as arm-pumping and shoves me … must be WALKING before you
	# can run"): with run_needs_stick (default on) the arms are only the throttle while the stick is already moving you —
	# (VR-251, Zeke 11-11) and only with the stick MAXED forward or back: a resting thumb or a part-way push never runs.
	# Its own lock: the stick-click sprint keeps the old rule (it needs the stick pushed, not maxed)
	var needs_stick: bool = Settings.get_value("comfort", "run_needs_stick") != false
	var raw: Vector2 = test_stick if test_stick != null else _stick_raw()
	var gate := gate_stick(raw.y)
	var arms_locked: bool = locked or (needs_stick and (gate == 0 or stick_mag <= 0.25))
	if mode != "joystick" and engaged and not arms_locked:
		var x := clampf((swing / k - DEAD) / (FULL - DEAD), 0.0, 1.0)
		v_swing = v_walk + (v_sprint - v_walk) * pow(x, 1.3)
		if needs_stick and gate < 0: v_swing = minf(v_swing, maxf(v_walk, BACK_FRAC * v_sprint))   # (VR-251) backward run cap
	# ---- stick sprint (left stick CLICK, held)
	var v_stick := stick_mag * v_walk
	if mode != "armswing" and stick_mag > 0.25 and rig.input_state(0).get("stick_click", false) and not locked:
		v_stick = v_sprint * stick_mag          # (stride-1105) CLICK = my FULL sprint (ramped by ACCEL), not ×2 the walk
		sprint_input = true
	if v_swing > v_walk + 0.01: sprint_input = true             # (DK-9-S) the arm-swing sprint motion is running me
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

## (VR-251) the left stick as movement_direct reads it (XR Tools' deadzone remap, so a full push is 1.0)
func _stick_raw() -> Vector2:
	var mv = rig.get("move")
	var c = rig.get("left")
	if mv == null or c == null or not (c is XRController3D): return Vector2.ZERO
	return XRToolsUserSettings.get_adjusted_vector2(c, mv.input_action)

## (vrbugs-1121, Zeke 11-21 VR: "I can't run with an item in each hand — gun in one, mag in the other — still") this counted EVERY
## held object and called any two "a two-handed hold" ⇒ locked ⇒ no arm-swing run AND no stick-click sprint with a gun + its mag,
## two mugs, sword + shield … A two-handed hold is ONE object in BOTH hands; two separate light things lock nothing (guard harness
## xr/xr_runheld). Heavy (> 8 kg) in either hand still locks.
func _busy_hands() -> bool:
	var pk = rig.get("_pickups")
	var seen := {}
	if pk is Array:
		for p in pk:
			var o = p.picked_up_object if p and is_instance_valid(p) else null
			if o == null: continue
			if o is RigidBody3D and (o as RigidBody3D).mass > 8.0: return true   # (a heavy thing in the hand; was ONE_HAND_KG × 0.5 = 8 kg — kept at 8 kg, carry-1105)
			if seen.has(o.get_instance_id()): return true    # the SAME object in both hands = a two-handed hold
			seen[o.get_instance_id()] = true
	var car = rig.get("_carrying")
	if car is Array and (car[0] or car[1]): return true      # carrying Iris
	return false

func _update_swing(delta: float, cam: XRCamera3D, head_f: Vector3, tscale := 1.0) -> void:
	var vs := [Vector3.ZERO, Vector3.ZERO]
	if test_hand_vel != null:
		vs = test_hand_vel
	else:
		# velocity from position CHANGES over the real time between them (controller poses update per rendered frame,
		# physics may tick more often — per-tick deltas read 0 on the in-between ticks and halved the hand speed)
		var tt = test_track
		var now: float = float(tt.now) if tt != null else Time.get_ticks_usec() / 1e6
		var hp: Vector3 = tt.head_pos if tt != null else cam.position
		var hb: Basis = (tt.head_basis as Basis).orthonormalized() if tt != null else cam.basis.orthonormalized()
		var hf_local := -hb.z; hf_local.y = 0.0
		hf_local = hf_local.normalized() if hf_local.length() > 0.01 else Vector3.FORWARD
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
			var c: XRController3D = null if tt != null else (rig.left if i == 0 else rig.right)
			var p: Vector3 = (tt.l if i == 0 else tt.r) if tt != null else c.position   # origin-local: locomotion doesn't count
			if _prev[i] == Vector3.INF or (c != null and not c.get_has_tracking_data()):
				_prev[i] = p; _pt[i] = now; _trail[i].clear(); stroke[i] = 0.0; continue
			if p != _prev[i]:
				_pv[i] = (p - _prev[i]) / maxf(now - float(_pt[i]), 1e-3); _prev[i] = p; _pt[i] = now
				_stroke_add(i, now, p - hp, hf_local, tscale)
			elif now - float(_pt[i]) > 0.05: _pv[i] = Vector3.ZERO
			vs[i] = (rig.global_basis if tt == null else Basis()) * ((_pv[i] as Vector3) - _head_v - _head_w.cross(p - hp))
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
	# (DK-52) both hands must be making REAL strokes — finger-drumming / tiny wiggles never pump, however fast. The span is a
	# gate on ENGAGING (and staying engaged), not on the pump confidence, so a real pump's two-stroke engage time is unchanged
	# (the span fills in half a stroke, inside ENGAGE_S) — gating the confidence instead delayed it 0.50 → 0.84 s (unit S6)
	var real_stroke: bool = test_hand_vel != null or minf(float(stroke[0]), float(stroke[1])) >= MIN_STROKE
	if _conf > ENGAGE and swing > DEAD:
		_conf_t += delta
		if real_stroke:
			_low_t = 0.0
			if _conf_t >= ENGAGE_S: engaged = true
		else:
			_low_t += delta
			if _low_t >= DISENGAGE_S: engaged = false
	else:
		_low_t += delta
		if _low_t >= DISENGAGE_S: engaged = false; _conf_t = 0.0

## (DK-52) one head-relative hand sample → the hand's stroke span over the last STROKE_WIN s (forward + vertical plane, real m)
func _stroke_add(i: int, now: float, rel: Vector3, hf_local: Vector3, k: float) -> void:
	var tr: Array = _trail[i]
	tr.append([now, Vector2(rel.dot(hf_local), rel.y)])
	while tr.size() > 1 and now - float(tr[0][0]) > STROKE_WIN: tr.pop_front()
	var lo := Vector2(INF, INF); var hi := -lo
	for e in tr:
		var q: Vector2 = e[1]
		lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y)); hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
	stroke[i] = (hi - lo).length() / maxf(k, 0.01)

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
