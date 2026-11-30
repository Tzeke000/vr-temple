class_name MotoBody
extends MotoSim
## (motobody-1126, list Deploy 9C — Zeke 11-26 "the physics engine is what does everything") THE ENGINE-DRIVEN BIKE, spec
## profiles/vr_temple/specs/moto_engine_physics_2026-11-26.md option (d). ON for every bike with an engine class (motonet-1126; SPECS[kind].engine_physics = false opts one out):
## Moto builds this instead of a MotoSim, and everything above the sim (input, regime latch, dash, net pack, rig) reads the SAME fields.
##   body    ONE Jolt RigidBody3D = bike + rider: Jolt integrates pitch / roll / yaw / load transfer / collisions / crashes
##   wheels  2 CAST wheels (the tyre, a tread-wide cylinder, swept down the shock / raked fork) + a crowned tyre solved on the contact plane; an unsprung hub
##           on its shock (quarter car, 8 sub-steps); wheel spin I·ω̇ = T − F_x·R implicit on the tyre's slip slope (any tick rate)
##   tyre    F_x = μN·tanh(Cκ·κ/μ), F_y = −μN·tanh((Cα·α − Cγ·γ)/μ) (camber thrust), friction circle; the WHOLE ground force at the patch
##   rider   turns the BARS only (steers into the fall, gains ∝ 1/v²) toward a lean ask; feet below FEET_V. NO roll torque, no clamps:
##           wheelies, stoppies, lowsides and countersteer EMERGE. ECU assists act on torque / brake pressure only.
##   engine  MotoDrive (an engine class), fed the rear wheel's spin: wheelspin revs it, a clutch-up lifts the front by itself.
## Traps (spec §6): body damping REPLACED with 0 (Godot's default 0.1/s = phantom drag); no wheel bodies (Jolt's 47.1 rad/s spin cap
## can't bite — the setting is untouched); Jolt has no gyro ⇒ the wheels' gyro is applied here; casts, not faceted hulls.
## The body exists on ONE machine (Fiedler ownership, vrgame-multiplayer-architecture §1): the RIDER's while ridden; the AUTHORITY's
## (server / offline) while RIDERLESS (motonet-1126: let_go → it plays out its fall, then sleeps; pushes wake it). Everyone else plays
## back the streamed facade fields on the Moto node, whose kinematic collider is what others hit.

const RC := 0.07                       ## tyre crown radius
const TYRE_EDGE := deg_to_rad(55.0)    ## (motonet) past this lean the tread ends (a sport tyre ~55°): no tyre contact
const FEET_V := 2.0
const C_KAPPA := 16.0                  ## longitudinal slip stiffness [recalled moto ranges]
## (bike9d2-1127) tyre ROLLING RESISTANCE, Crr of a road motorcycle tyre (~0.015 [recalled]), as a Coulomb torque on the wheel (the brake's
## path: never reverses the spin). Missing until now — the 72 Hz side-force chatter (±0.45 m/s at the contact, ~1.5 kN flipping per tick)
## held a parked bike like fake friction; with it fixed, a settled bike kept rolling 0.04 m/s forever (xr/moto X1e: the key slid away)
const CRR := 0.015
const C_ALPHA := 14.0                  ## cornering stiffness /rad
const C_GAMMA := 0.9                   ## camber stiffness /rad
const L0 := 0.20                       ## shock length at static sag; bump-stop at L_MIN, top-out at L_MAX
const L_MIN := 0.10
const L_MAX := 0.26
const KT := 200000.0                   ## tyre vertical stiffness N/m
const SUB := 8
const KP := 40.0                       ## rider gains (÷ v², v in 2.5…25 m/s): an inverted pendulum ω_n ≈ √(g/h), ζ ≈ 0.8
const KD := 8.6
const KI := 20.0
const FRONT_BRAKE := 1.15              ## brake torque capacity × m·g·R (front lever 0.8 ≈ an endo on a sport bike, ABS or not)
const REAR_BRAKE := 0.6

var drive_eng: MotoDrive
var host: Node3D                       ## the Moto node (its own collider is excepted)
var body: RigidBody3D
var m := 0.0
var rw := 0.0                          ## the chassis' rolling radius
var w := [0.0, 0.0]                    ## wheel spin rad/s, rear / front
var l := [L0, L0]
var ld := [0.0, 0.0]
var contact := [false, false]
var load := [0.0, 0.0]
var _fx := [0.0, 0.0]
var _fy := [0.0, 0.0]
var _hub := [Vector3.ZERO, Vector3.ZERO]
var _k := [0.0, 0.0]
var _c := [0.0, 0.0]
var _f0 := [0.0, 0.0]
var _iw := [0.8, 0.6]
var _mu_w := [16.0, 12.0]
var _sq := PhysicsShapeQueryParameters3D.new()
var _tyre := CylinderShape3D.new()     ## the wheel probe: the tyre itself (radius 0.8 R, tread-wide, along the axle)
var _lt_ask := 0.0                     ## the lean the intent asks for
var _lt := 0.0                         ## the rider's lean target (rate-limited)
var _li := 0.0
var _delta := 0.0                      ## the front's steer angle (+ right)
var _v_prev := 0.0
var riderless := false                 ## (motonet) nobody rides: no rider, no engine — the authority's body falls / rolls / settles
var _rest := 0.0
var _hit_c := [null, null]             ## (motonet2) what each wheel probe last hit — the launch tripwire names it
var _tripped := false

## eng = swap in another engine class (Zeke 11-26: "swap the engine math in for certain bikes and the bikes keep their own weight
## distribution"); "" = the chassis' own SPECS[kind].engine
func _init(k := "sport", eng := "") -> void:
	super(k)
	drive_eng = MotoDrive.new(eng if eng != "" else str(spec.engine))
	# the chassis keeps its own numbers; the dash / shift / auto-shift read the ENGINE's gearbox + limiter through spec
	spec = spec.duplicate()
	spec.ratios = drive_eng.ratios(); spec.redline = float(drive_eng.p.limiter); spec.idle = float(drive_eng.p.idle)
	spec.torque = drive_eng.peak; spec.peak_rpm = drive_eng.peak_rpm; spec.cvt = drive_eng.p.has("cvt")
	auto_shift = spec.cvt or auto_shift
	m = float(spec.mass); rw = wheel_r()
	var s := m / 275.0
	_k = [18000.0 * s, 15700.0 * s]; _c = [950.0 * sqrt(s), 790.0 * sqrt(s)]
	var ri := s * pow(rw / 0.31, 2.0)                               # a wheel's inertia ∝ m·R² (the numbers are for R 0.31 m)
	_iw = [0.8 * ri, 0.6 * ri]; _mu_w = [16.0 * s, 12.0 * s]
	# (fix9cbike2) tread-wide, not a 0.8 R SPHERE: that felt a city kerb 0.2 m BESIDE the tyre as a 41–49° ground plane and shoved the
	# bike over with zero input (xr/moto X2/X3, guard moto_body_unit B22). Fore-aft it still meets a step like the round tyre does
	_tyre.radius = rw * 0.8; _tyre.height = 2.0 * RC; _sq.shape = _tyre; _sq.collision_mask = Layers.WORLD

func _rake() -> float: return deg_to_rad(float(spec.get("rake", 24.0)))

## build the body at the facade's pose (pos = the contacts' midpoint on the road, yaw), upright, rolling at v
func _spawn() -> void:
	var L := float(spec.wb); var b := float(spec.b); var h := float(spec.h)
	body = RigidBody3D.new()
	body.top_level = true
	body.mass = m
	body.inertia = Vector3(55.0, 50.0, 32.0) * (m / 275.0)      # pitch / yaw / roll about the CG, bike + rider [recalled range]
	body.can_sleep = false
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.collision_layer = 0; body.collision_mask = Layers.WORLD   # the frame scrapes the world in a crash; others hit the Moto's collider
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(0.25, 0.3, L * 0.68); cs.shape = bx
	cs.position = Vector3(0, 0.05, b - L * 0.5); body.add_child(cs)
	var pm := PhysicsMaterial.new(); pm.friction = 0.6; body.physics_material_override = pm
	_hub = [Vector3(0, rw - h, b), Vector3(0, rw - h, b - L)]   # axles from the CG (forward = −Z)
	_f0 = [m * G * (1.0 - b / L), m * G * (b / L) / cos(_rake())]
	body.continuous_cd = true                                     # 58 m/s = 0.64 m a tick: no tunnelling (the kinematic sim swept)
	host.add_child(body)
	if host is PhysicsBody3D: body.add_collision_exception_with(host)
	# at the facade's pose, lean + pitch included (a riderless hand-off can start mid-crash), the draw's pivot contact held
	var bs := Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, -1), lean) * Basis(Vector3.RIGHT, draw_pitch())
	body.global_transform = Transform3D(bs, _pivot_at(pos) - bs * _piv_local())
	body.linear_velocity = PhysSafe.vel(fwd() * v, "moto_body.spawn")
	w = [v / rw, v / rw]; l = [L0, L0]; ld = [0.0, 0.0]; _li = 0.0; _lt = 0.0; _delta = 0.0; _v_prev = v; riderless = false; _tripped = false
	if gear > 0 and not spec.cvt and v > 0.5:                     # already rolling in gear: the crank turns with the wheel, clutch out
		drive_eng.r = float(spec.ratios[gear - 1]); drive_eng.w_e = maxf(v / rw * drive_eng.r, drive_eng.w_e); drive_eng.locked = true

## the ride ended / another machine owns it now: the body goes (the Moto node plays the stream)
func park() -> void:
	if body: body.queue_free()
	body = null; riderless = false

## (motonet, the authority) nobody rides: a body at the facade's pose moving at vel plays out its own fall / roll, then sleeps.
## Got off at rest and upright = it stays up asleep (on its stand — the kickstand itself is owed); anything else falls for real.
func let_go(vel: Vector3) -> void:
	park(); _spawn()
	riderless = true; _rest = 0.0; drive_eng.locked = false
	body.linear_velocity = PhysSafe.vel(vel, "moto_body.let_go")
	body.freeze = not fallen and vel.length() < 1.0 and absf(lean) < 0.2 and absf(draw_pitch()) < 0.1   # frozen = asleep (a push thaws it)
	if fallen and absf(lean) < TYRE_EDGE:                            # a CRASH goes down (toward its lean; the kickstand side if upright)
		PhysSafe.torque_impulse(body, -body.global_basis.z * 3.0 * body.inertia.z * (signf(lean) if absf(lean) > 0.01 else -1.0), "moto_body.crash_tip")   # ≈ 3 rad/s of roll
	elif not body.freeze:                                            # (bike9d) let go ROLLING: the rider stepping off tips it a little toward
		PhysSafe.torque_impulse(body, -body.global_basis.z * 0.05 * body.inertia.z * -1.0, "moto_body.step_off")   # the stand (0.05 rad/s): a perfectly upright riderless bike never fell once the 72 Hz tyre chatter was gone (B19)

## (motonet) one riderless tick; → false while it sleeps (frozen: nothing to simulate or stream). Left in gear, its stalled engine
## drags the rear (else a riderless bike rolls on self-stable forever: the model has no rolling resistance)
func free_step(dt: float) -> bool:
	if body == null or body.freeze or not riderless: return false
	_read()
	_wheels(dt, 0.0, [0.3 * REAR_BRAKE * m * G * rw, 0.0])
	fallen = absf(lean) > deg_to_rad(60.0)
	# off its tyres, the bars / pegs / bodywork dig in (one frame box has none of them): without this a fallen bike rolled right over
	# onto its back (B19)
	body.angular_damp = 6.0 if absf(lean) > TYRE_EDGE else 0.0
	_rest = _rest + dt if body.linear_velocity.length() < 0.05 and body.angular_velocity.length() < 0.05 else 0.0
	if _rest > 0.5: body.freeze = true
	return true

## the contact the draw pivots on (Moto._draw_state: the REAR in a wheelie, the FRONT in a stoppie), in the body's frame / the world
func _piv_local() -> Vector3: return Vector3(0, -float(spec.h), float(spec.b) - (float(spec.wb) if draw_pitch() < 0.0 else 0.0))
func _pivot_at(p: Vector3) -> Vector3: return p + Basis(Vector3.UP, yaw) * Vector3(0, 0, float(spec.wb) * (0.5 if draw_pitch() >= 0.0 else -0.5))
func step(dt: float, inp: Dictionary) -> void:
	if dt <= 0.0 or fallen: return
	if body == null: _spawn()
	_read()
	if body.linear_velocity.y > 4.0: trip("launch")
	if absf(lean) > deg_to_rad(70.0): fall("lowside" if load[0] + load[1] < m * G * 0.3 else "highside"); return
	if pitch > deg_to_rad(LOOP_DEG): fall("looped out"); return
	if stoppie > deg_to_rad(ENDO_DEG): fall("endo"); return
	var thr := clampf(float(inp.get("throttle", 0.0)), 0.0, 1.0)
	var fb := clampf(float(inp.get("front", 0.0)), 0.0, 1.0)
	var rb := clampf(float(inp.get("rear", 0.0)), 0.0, 1.0)
	var ask := clampf(float(inp.get("lean", 0.0)), -1.0, 1.0)
	var beta := clampf(float(inp.get("bars", 0.0)), -MAX_STEER, MAX_STEER)
	var bdy := clampf(float(inp.get("body", 0.0)), -1.0, 1.0)
	var L := float(spec.wb)
	backing = bool(inp.get("back", false)) and v < 0.5 and thr < 0.05
	if backing: fb = 0.0; rb = 0.0
	# ECU assists (each a real system, on torque / pressure only; OFF unless the rider turns them on): anti-wheelie throttle cut on the
	# predicted pitch; rear-lift mitigation eases the front lever when the rear goes light
	if wheelie_control: thr *= 1.0 - clampf((pitch + 0.3 * _pitch_rate() - deg_to_rad(WC_DEG)) / deg_to_rad(8.0), 0.0, 1.0)
	if stoppie_control and fb > 0.0 and load[0] < 0.08 * _f0[0]: fb *= 0.5
	if float(spec.vmax) > 0.0 and v > float(spec.vmax): thr = 0.0                # the ECU speed limiter (the city cap)
	# INTENT → the rider's lean ask: STEER = the bars' (+ stick's) front angle, as the lean that steer turns at (so the bars steer);
	# LEAN = countersteer push / stick / body (A1/C1/C5). One rider below, so the regime switch can't step (A22).
	_latch(dt, beta, L)
	var v1 := maxf(absf(v), 1.0)
	if regime == "steer":
		steer = steer_ask(ask, beta, L, _rake())
		_lt_ask = atan(v1 * v1 * tan(steer) * cos(_rake()) / (G * L))
	else:
		steer = 0.0
		_lt_ask = clampf(clampf(ask + bar_lean(beta), -1.0, 1.0) * MAX_LEAN + bdy * deg_to_rad(BODY_CG_DEG), -MAX_LEAN, MAX_LEAN)
	# hanging off is real: the rider's 80 kg moves in, the CG with it
	var cm := Vector3(snappedf(bdy * 0.2 * 80.0 / m * clampf(absf(v) / STAND_V, 0.0, 1.0), 0.002), 0, 0)
	if cm != body.center_of_mass: body.center_of_mass = cm
	_rider(dt)
	var t_drive := 0.0
	if engine_on: t_drive = drive_eng.step(dt, float(w[0]), thr, float(inp.get("clutch", 0.0)), gear if gear > 0 else 0)
	else: drive_eng.w_e = float(drive_eng.p.idle) * TAU / 60.0; drive_eng.locked = false   # (fix9cbike) off: the clutch passes nothing; restarts at idle
	rpm = drive_eng.rpm if engine_on else 0.0
	_wheels(dt, t_drive, [rb * REAR_BRAKE * m * G * rw, fb * FRONT_BRAKE * m * G * rw])
	var vel := body.linear_velocity
	PhysSafe.force(body, -vel * vel.length() * RHO_CDA, "moto_body.aero")
	if backing: PhysSafe.force(body, fwd() * (REV_V - v) * m * 2.0, "moto_body.paddle")   # (C9) the feet walk it back
	# auto-shift (desktop / bots / the comfort setting): up near the limiter — or SHORT-SHIFT the moment the front goes light, as a rider
	# does when 1st/2nd are wheelie-limited (fix9cbike2: holding a litre bike's 1st to 92 % only feathers a wheelie; test moto D3) while
	# the next gear's drive still reaches the wheelie limit m·g·b/h (so no usable pull is lost); down only when it lugs (< 25 % of the limiter)
	if auto_shift and gear > 0 and gears() > 1 and not spec.cvt:
		var red := float(spec.redline)
		var r1 := v / rw * 60.0 / TAU                                  # rpm per unit ratio off the GROUND speed (a slipping clutch / a spinning tyre over-read)
		var rn := float(spec.ratios[mini(gear, gears() - 1)])
		var f_next := drive_eng.torque_at(r1 * rn) * rn * float(drive_eng.p.eta) / rw   # the next gear's drive at the wheel…
		var light: bool = contact[0] and load[1] < 0.2 * float(_f0[1]) and f_next >= m * G * float(spec.b) / float(spec.h)   # …still lifts the front
		if gear < gears() and (rpm > red * 0.92 or light): gear += 1
		elif gear > 1 and r1 * float(spec.ratios[gear - 1]) < red * 0.25: gear -= 1
	if auto_shift and gear == 0: gear = 1


## the body → the facade (the same fields MotoSim exposes)
func _read() -> void:
	var xf := body.global_transform
	# the EXACT inverse of yaw · lean (about −Z) · pitch (about X) — how _spawn and Moto._draw_state compose it (motonet: asin(fwd.y)
	# read sin p·cos φ, a wheelie in a lean came out 2° short), and it holds for a bike lying on its side
	var xa := xf.basis.x
	yaw = atan2(-xa.z, xa.x)
	lean = asin(clampf(-xa.y, -1.0, 1.0))
	var q := (Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, -1), lean)).inverse() * -xf.basis.z
	var p := atan2(q.y, -q.z)
	pitch = maxf(p, 0.0); stoppie = maxf(-p, 0.0)
	var f := fwd()
	# pos such that the drawn bike pivots on the REAL contact: a 30° wheelie drawn about the midpoint floated the rear tyre 0.37 m
	pos = xf * _piv_local() - _pivot_at(Vector3.ZERO)
	v = body.linear_velocity.dot(f)
	yaw_rate = body.angular_velocity.y
	var dt := 1.0 / Engine.physics_ticks_per_second
	accel = (v - _v_prev) / dt; _v_prev = v
	steer_vis = _delta
	sliding = contact[0] and absf(float(w[0]) * rw - v) > 2.0

func _pitch_rate() -> float: return body.angular_velocity.dot(body.global_basis.x)
func _roll_rate() -> float: return body.angular_velocity.dot(-body.global_basis.z)

## the virtual rider: the bars only (δ = steady steer for the ask + PD/I on the lean error ÷ v²), feet at walking pace
func _rider(dt: float) -> void:
	var L := float(spec.wb)
	var vv := maxf(absf(v), 1.0)
	var lmax := atan(vv * vv * tan(0.6 * MAX_STEER) / (G * L))   # never ask a lean 60 % of the lock can't hold at this speed
	# (motonet) below STAND_V the feet are down and THEY balance it: the lean ask, the balance steer and the hang-off fade out (test moto
	# D8: at rest with A held the bars slammed to full lock, the fork's flop tipped it to −33°)
	var up := clampf(absf(v) / STAND_V, 0.0, 1.0)
	_lt = move_toward(_lt, clampf(_lt_ask, -lmax, lmax) * up, 1.0 * dt)
	var v2 := clampf(vv, 2.5, 25.0) ** 2
	if contact[1]: _li = clampf(_li + (lean - _lt) * dt, -0.5, 0.5) * up   # (frozen while the front is up: no wind-up in a wheelie)
	var ts := atan(L * G * tan(_lt) / (vv * vv)) + (KP * (lean - _lt) + KD * _roll_rate() + KI * _li) / v2 * up
	_delta = move_toward(_delta, clampf(ts, -MAX_STEER, MAX_STEER), 6.0 * dt)
	if absf(v) < FEET_V:
		var k := clampf((FEET_V - absf(v)) / (FEET_V - STAND_V), 0.0, 1.0) * m / 275.0   # the rider's legs (scaled with the bike's mass): full below STAND_V (motonet: at 25 % at 1.5 m/s they lost a full-lock turn to its fall, B15)
		PhysSafe.torque(body, -body.global_basis.z * (-3000.0 * (lean - _lt) - 600.0 * _roll_rate()) * k, "moto_body.feet")

func _sdir(i: int) -> Vector3:
	if i == 0: return -body.global_basis.y
	return body.global_basis * Vector3(0, -cos(_rake()), -sin(_rake()))

func _wheels(dt: float, t_drive: float, t_brake: Array) -> void:
	var space := body.get_world_3d().direct_space_state
	var com := body.global_position + body.global_basis * body.center_of_mass
	for i in 2:
		var s := _sdir(i)
		var mount: Vector3 = body.global_transform * _hub[i] - s * L0
		var a := body.global_basis.x
		if i == 1: a = a.rotated(-s, -_delta)
		# past the tyre's edge (55°) there is no tread: the frame lies on the road (motonet: the cast tyre's spring kicked a fallen bike
		# back up from 77° and over the other side, B19)
		var hit := _probe(space, mount, s, a) if absf(lean) < TYRE_EDGE else {}
		contact[i] = false
		_hit_c[i] = hit.get("collider")
		var fz := 0.0
		var td := t_drive if i == 0 else 0.0
		if not hit.is_empty():
			var n: Vector3 = hit.normal
			var reach := (rw - RC) * sqrt(maxf(1.0 - pow(a.dot(n), 2), 0.0)) + RC   # the crowned tyre's lowest point below the hub
			var sn := s.dot(n)
			var l_c := (reach - (mount - (hit.position as Vector3)).dot(n)) / sn     # the shock length at which the tyre touches
			var fwd_g := n.cross(a).normalized(); var rgt_g := fwd_g.cross(n)
			var up_s := -s
			var ft := 0.0; var fs_avg := 0.0; var gs_avg := 0.0
			for _k in SUB:                                               # the hub on its shock vs the tyre spring
				var fs := _susp(i)
				var pen := (float(l[i]) - l_c) * -sn
				var nrm := maxf(KT * pen + 600.0 * float(ld[i]) * -sn * (1.0 if pen > 0.0 else 0.0), 0.0)
				var g_s := (nrm * -sn + float(_fx[i]) * fwd_g.dot(up_s) + float(_fy[i]) * rgt_g.dot(up_s)) if nrm > 0.0 else 0.0
				ld[i] = float(ld[i]) + (fs - g_s) / float(_mu_w[i]) * dt / SUB   # (motonet) no hub weight: the body's mass carries it all — along the RAKED fork it pushed the frame 44 N (a parked bike crept 0.16 m/s²)
				l[i] = float(l[i]) + float(ld[i]) * dt / SUB
				var stop := float(l[i]) > L_MAX or float(l[i]) < L_MIN - 0.02
				if stop:
					l[i] = clampf(float(l[i]), L_MIN - 0.02, L_MAX); ld[i] = 0.0
					fs = g_s                                             # an end-stop cancels the preload INSIDE the shock (no fake lift)
				ft += nrm / SUB; fs_avg += fs / SUB; gs_avg += g_s / SUB
			if ft > 0.0:
				contact[i] = true; fz = ft
				var d_in := (-n - a * a.dot(-n)).normalized()
				var p: Vector3 = mount + s * float(l[i]) + d_in * (rw - RC) - n * RC
				var vc := body.linear_velocity + body.angular_velocity.cross(p - com)
				var vx := vc.dot(fwd_g); var vy := vc.dot(rgt_g)
				var vden := maxf(absf(vx), 3.0)
				var gamma := asin(clampf(-a.dot(n), -1.0, 1.0))         # camber: + = leaning right
				# camber thrust is a ROLLING effect: faded out below 1 m/s (motonet: at a standstill it pushed a leaned tyre's contact back
				# under the CG — a riderless bike could not fall over, B19)
				var fy := -MU * fz * tanh((C_ALPHA * atan2(vy, vden) - C_GAMMA * gamma * clampf(absf(vx), 0.0, 1.0)) / MU)
				# (bike9d-1127, xr/moto X2–X4 'FELL: hit something / lowside' on main) never more than stops the slide — of the mass the side force
				# really moves AT THE CONTACT (it rolls + yaws the bike too: ~40 kg on the sport, not m/2): at XR's 72 Hz m/2 overshot every
				# tick ⇒ the steer flipped ±2.4°/tick, the bike veered 3–16° at launch into a kerb. Guard moto_body_unit B24 (any tick rate)
				var rx: Vector3 = body.global_basis.inverse() * (p - com).cross(rgt_g)
				var m_c := 1.0 / (1.0 / m + rx.x * rx.x / body.inertia.x + rx.y * rx.y / body.inertia.y + rx.z * rx.z / body.inertia.z)
				if signf(fy) == -signf(vy): fy = clampf(fy, -absf(vy) * m_c * 0.5 / dt, absf(vy) * m_c * 0.5 / dt)
				var tb: float = t_brake[i] + CRR * fz * rw
				if i == 1 and cornering_abs: tb = minf(tb, sqrt(maxf(1.0 - pow(fy / (MU * fz), 2), 0.0)) * MU * fz * rw)   # front ABS: the circle
				var kap := (float(w[i]) * rw - vx) / vden
				var slope := fz * C_KAPPA * (1.0 - pow(tanh(C_KAPPA * kap / MU), 2)) * rw / vden
				var iw := float(_iw[i]) + (drive_eng.wheel_inertia() if i == 0 else 0.0)
				var den := iw + dt * rw * slope
				var w1 := float(w[i]) + dt * (td - rw * MU * fz * tanh(C_KAPPA * kap / MU)) / den
				var bs := tb * dt / den                                  # Coulomb brake: never reverses the spin
				w[i] = 0.0 if absf(w1) <= bs else w1 - signf(w1) * bs
				var fx := MU * fz * tanh(C_KAPPA * ((float(w[i]) * rw - vx) / vden) / MU)
				var fv := Vector2(fx, fy).limit_length(MU * fz)
				_fx[i] = fv.x; _fy[i] = fv.y
				PhysSafe.force_at(body, n * fz + fwd_g * fv.x + rgt_g * fv.y, p - com, "moto_body.tyre")
				PhysSafe.force_at(body, up_s * (fs_avg - gs_avg), mount + s * float(l[i]) - com, "moto_body.hub")
		if not contact[i]:
			_fx[i] = 0.0; _fy[i] = 0.0
			var iwa := float(_iw[i]) + (drive_eng.wheel_inertia() if i == 0 else 0.0)
			w[i] = float(w[i]) + dt * td / iwa
			var bs2: float = float(t_brake[i]) * dt / iwa
			w[i] = 0.0 if absf(float(w[i])) <= bs2 else float(w[i]) - signf(float(w[i])) * bs2
			if i == 0: PhysSafe.torque(body, a * td, "moto_body.chain")   # the chain's reaction on the frame with the rear in the air
		load[i] = fz
		PhysSafe.torque(body, -body.angular_velocity.cross(-a * float(_iw[i]) * float(w[i])), "moto_body.gyro")   # the wheels' gyro

## (motonet2) one-shot per ride: the bike rises > 4 m/s or crashes on an impact ⇒ name what the wheels and the frame are touching
func trip(why: String) -> void:
	if _tripped or body == null: return
	_tripped = true
	var tag := func(o) -> String: return "-" if o == null else "%s L%d %s" % [o.get_class(), o.get("collision_layer"), (o as Node).get_path() if o is Node else ""]
	var msg := "[motolaunch] %s pos=%s yaw=%.0f vy=%.2f v=%.2f lean=%.1f pitch=%.1f" % [why, pos.snappedf(0.01), rad_to_deg(yaw), body.linear_velocity.y, v, rad_to_deg(lean), rad_to_deg(pitch - stoppie)]
	for i in 2: msg += " | w%d c=%s load=%.0f l=%.3f ld=%.2f hit=%s" % [i, contact[i], load[i], l[i], ld[i], tag.call(_hit_c[i])]
	var q := PhysicsShapeQueryParameters3D.new()
	var cs := body.get_child(0) as CollisionShape3D
	q.shape = cs.shape; q.transform = cs.global_transform; q.collision_mask = Layers.WORLD; q.exclude = _sq.exclude
	for h in body.get_world_3d().direct_space_state.intersect_shape(q, 8): msg += " | frame: " + tag.call(h.collider)
	print(msg)

func _susp(i: int) -> float:
	var li := float(l[i]); var ldi := float(ld[i])
	var f := float(_f0[i]) + float(_k[i]) * (L0 - li) - float(_c[i]) * ldi
	if li < L_MIN: f += 200000.0 * (L_MIN - li) + 4000.0 * maxf(-ldi, 0.0)   # bump-stop
	return maxf(f, 0.0)

## sweep the tyre (axle a) down the shock from above the hub's highest point; the first touch gives the contact plane
func _probe(space: PhysicsDirectSpaceState3D, mount: Vector3, s: Vector3, a: Vector3) -> Dictionary:
	var start := mount - s * 0.05
	var ex: Array[RID] = [body.get_rid()]
	if host is CollisionObject3D: ex.append((host as CollisionObject3D).get_rid())
	_sq.exclude = ex
	var bs := Basis(a.cross(s), a, s)                                  # the cylinder's axis (local Y) along the axle
	_sq.transform = Transform3D(bs, start); _sq.motion = s * (L_MAX + rw - _tyre.radius + 0.35)
	var fr := space.cast_motion(_sq)
	if fr.is_empty() or fr[1] >= 1.0: return {}
	_sq.transform = Transform3D(bs, start + _sq.motion * fr[1] + s * 0.005); _sq.motion = Vector3.ZERO   # 5 mm in: a rolling cylinder's LINE touch
	# at the cast's first-overlap fraction can be < 1 mm deep and read no contact (B14: the moped's wheels "left" a flat floor for a tick)
	var info := space.get_rest_info(_sq)
	if info.is_empty(): return {}
	var n: Vector3 = info.normal
	if n.y >= 0.2: return {"position": info.point, "normal": n, "collider": instance_from_id(info.collider_id)}
	# (motonet2) the probe's first touch is a WALL / kerb face, not ground: it was read as ground (normal UP) at hub height ⇒ a 43–67 kN
	# tyre spring LAUNCHED the bike 5–9 m/s up (xr/moto, a tower's wall). Ground = a ray down the shock line (BONELAB's ATV: Unity
	# WheelColliders cast down the suspension; walls are the chassis' job)
	# (9HF-13, Zeke 11-28 "the bike is HALFWAY UNDER THE GROUND" after a wall hit + walking it back) the ray goes STRAIGHT DOWN: along the
	# RAKED fork it ran forward into the same wall ⇒ the front read no ground ⇒ nose-dive ⇒ the tyre came back 0.15 m deep ⇒ the spring
	# kicked both probes under the floor for good (moto_sink_unit). The contact is a plane, so any point on it below the hub will do
	var r := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * (L_MAX + rw + 0.35), _sq.collision_mask, ex))
	if r.is_empty() or (r.normal as Vector3).y < 0.2: return {}
	return {"position": r.position, "normal": r.normal, "collider": r.collider}
