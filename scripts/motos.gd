extends Node
## MOTOS (autoload) — every drivable motorcycle in the world, who rides which, and the riding itself (moto9-1123, DK-9-6).
##
## AUTHORITY (vrgame-multiplayer-architecture §1, the row for a vehicle):
##   simulator  = the RIDER's machine (moto.gd drive → MotoSim): the rider's view is glued to the bike, it can't wait for the net
##   arbiter    = the SERVER: who rides (one rider per bike, the rider within MOUNT_REACH of it by the server's OWN copy of their
##                head, not already on another bike), and every streamed state is CLIPPED (vr-anticheat-plausibility §2/§3: clip,
##                don't kick): speed ≤ the type's vmax × 1.05, travel ≤ (vmax × 1.15) × (arrival gap + 0.1 s) + 1 m. A clipped state
##                is what the server keeps and relays; a [netsafe] line names it.
##   playback   = everyone else, 0.1 s behind (moto.gd push_state) — the same delay as the rider's avatar, so rider + bike match.
##   contested  = two mount asks on one bike: the first the server sees wins; the second gets a refusal.
##   late join  = a client asks for the snapshot (_snap_up) once it's online: every bike's rider + state.
##   disconnect = the server frees the bike where it last was.
##   RIDERLESS  (motonet-1126, the engine bike) = the AUTHORITY's: on getting off the rider hands over the bike as it leaves it (pose +
##                velocity, clipped like a state) and the authority's MotoBody plays out the roll / the crash, then sleeps (a bike left at
##                rest upright sleeps at once: on its stand). It streams while awake; late joiners get its state in the snapshot. A push
##                (push / _push_up: the pusher's server head within MOUNT_REACH, ≤ PUSH_MAX) wakes it. Mount = the authority's body goes,
##                the rider's machine spawns its own (Fiedler: one simulator at a time).
## RIDES, NOT TELEPORTS (vr-anticheat-plausibility §4): the rider is CARRIED every physics tick (≤ 58 m/s, under Net.HEAD_V_MAX
## 150) — no exemption, no claim; only mounting / getting off are short hops through Teleport.move ("sit" / "stand").
##
## CONTROLS — the same on every bike (Zeke 20:57):
##   VR: GRAB THE HANDLEBARS (grip near a grip) = get on · RIGHT WRIST TWIST back (or right stick up) = throttle · RIGHT TRIGGER =
##       front brake · RIGHT STICK DOWN = rear brake (hard = slide) · LEFT TRIGGER = clutch · LEFT STICK up / down = shift up / down
##       (the real pattern 1–N–2–…: 1st is DOWN from N) · LEAN: push the right bar forward (counter-steer) or left stick X; at speed your BODY lean leans the
##       bike with you, at low speed leaning your body the OTHER way (counter-lean) tightens the turn · let go of both bars while
##       (nearly) stopped = get off.
##   Desktop: look at a bike + X (sit) = get on · W throttle · S brake (both) · Space rear brake (slide) · A / D lean · Shift clutch ·
##       Up / Down shift (when manual; auto-shift is the desktop default) · X = get off.
##   Bot (rig_iris ctl): {"cmd":"moto","op":"mount|input|dismount|state", …}.

const Sim := preload("res://scripts/moto_sim.gd")
const MotoN := preload("res://scripts/moto.gd")
const Ctl := preload("res://scripts/moto_controls.gd")   ## (moto9b) controls only while that hand is ON its grip
const SEND_HZ := 30.0
const MOUNT_REACH := 4.0             ## m, server: the rider's head (server copy) to the bike — a grab/sit reach + lag slack
const GET_OFF_V := 2.5               ## m/s: letting go of both bars below this = get off
const LET_GO_S := 0.6
const ORPHAN_S := 4.0                ## s, server: a claim whose rider streams no state this long is released (riders stream at SEND_HZ)
const PUSH_MAX := 120.0              ## N·s: a hard two-handed shove (~400 N for 0.3 s) — the server caps any push to this
signal rider_thrown(me, fling: Vector3)   ## (motonet) a crash threw the local rider off — the ragdoll / pick-yourself-up helper hooks here

var bikes := {}                      ## id → Moto
var riders := {}                     ## (server) id → peer
var riding: Moto = null              ## the bike the LOCAL player rides
var _me = null
var _kind := ""                      ## "flat" | "vr" | "bot"
var _o_local := Transform3D()        ## (VR) the XR origin in the bike's level frame (fixed at mount)
var _send_t := 0.0
var _last := {}                      ## (server) id → [pos, t]
var _snapped := false
var _let_go := 0.0
var _armed := false                  ## (motonet2) let-go counts only once a hand has been on the bars this ride
var _shift_lock := false
var _bars0 := 0.0
var _body_lp := 0.0                  ## (C5) the low-passed, dead-zoned body offset
var _kthr := 0.0                     ## (motobody) the desktop W / S keys as RAMPED levers (Forza Horizon smooths its digital keys the same
var _kbrk := 0.0                     ## way): W opens 0 → 1 in KEY_UP_S and shuts in KEY_DN_S; S squeezes to its firm 0.8 in BRAKE_UP_S
const KEY_UP_S := 0.5
const KEY_DN_S := 0.1
const BRAKE_UP_S := 0.3
var _back_t := 0.0                   ## (C9) how long "back" (VR right stick down / desktop S) has been held while stopped
var _regime_seen := "steer"          ## (C2) for the haptic tick on a regime switch
const BACK_HOLD_S := 0.4             ## (C9) hold back this long while stopped ⇒ paddle backwards
var _twist0 := 0.0
var hand_on := [false, false]        ## (moto9b, VR) hand i is on its grip (MotoControls.on_bar) — the gate for every control on that hand
var _saved := []
var _prev_yaw := 0.0
var last_inp := {}                   ## (tests) the input the bike got this tick (after the hand-on-bar gate)
var bot_in := {}                     ## (bot) the last ctl input
var clips := 0                       ## (tests) server: states clipped
var refused := 0                     ## (tests) server: mount asks refused
var log_ticks := false
var _rumble := 0.0
var last_fling := Vector3.ZERO       ## (tests) the velocity the last crash threw me off with
var forge := Vector3.ZERO            ## (tests, bot ctl "forge") added to the next streamed state only

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_gone)

# ---------------------------------------------------------------- the fleet (every peer builds the same bikes)
## put a bike in the world; called by city.gd as it builds (deterministic ids ⇒ the same on every peer)
func spawn(parent: Node3D, id: String, kind: String, at: Transform3D) -> Moto:
	if bikes.has(id) and is_instance_valid(bikes[id]): return bikes[id]
	var m: Moto = MotoN.new()
	m.setup(id, kind)
	parent.add_child(m)
	m.place(at)
	bikes[id] = m
	return m

func reset() -> void:
	bikes.clear(); riders.clear(); riding = null; _snapped = false

func authority() -> bool: return not Net.online() or Net.is_server
func my_id() -> int: return multiplayer.get_unique_id() if Net.online() else 1

func describe() -> Dictionary:
	var out := {}
	for id in bikes:
		var b: Moto = bikes[id]
		if not is_instance_valid(b): continue
		out[id] = {"kind": b.kind, "rider": b.rider, "pos": [snappedf(b.sim.pos.x, 0.01), snappedf(b.sim.pos.y, 0.01), snappedf(b.sim.pos.z, 0.01)],
			"yaw": snappedf(b.sim.yaw, 0.001), "v": snappedf(b.sim.v, 0.01), "lean": snappedf(rad_to_deg(b.sim.lean), 0.1), "pitch": snappedf(rad_to_deg(b.sim.pitch), 0.1), "stoppie": snappedf(rad_to_deg(b.sim.stoppie), 0.1), "regime": b.sim.regime, "steer": snappedf(rad_to_deg(b.sim.steer_vis), 0.1),
			"gear": b.sim.gear, "rpm": roundi(b.sim.rpm), "engine": b.sim.engine_on, "fallen": b.sim.fallen, "crashed": b.crashed, "max_v": snappedf(b.max_v, 0.01),
			"rider_off": _rider_off(b), "fly": b.sim is MotoHover}
	return {"bikes": out, "riding": riding.bike_id if riding else "", "clips": clips, "refused": refused}

## (tests) how far a REMOTE rider's drawn head is from where it should be on this bike (−1 = no remote rider here)
func _rider_off(b: Moto) -> float:
	if b.rider <= 0 or b.mine: return -1.0
	var ra = Net._remotes.get(b.rider)
	if ra == null or not is_instance_valid(ra) or ra.get("_head") == null: return -1.0
	var h: Vector3 = (ra._head as Node3D).global_position
	var lp: Vector3 = b.level_xf().affine_inverse() * h
	return snappedf(Vector2(lp.x, lp.z - (float(b.dims.seat_z) - 0.12)).length(), 0.001)   # (horizontal: on the saddle, any head height)

# ---------------------------------------------------------------- getting on / off
## the nearest bike whose seat is within `r` m of `p` (and not ridden)
func nearest(p: Vector3, r := 2.6) -> Moto:
	var best: Moto = null; var bd := r
	for id in bikes:
		var b: Moto = bikes[id]
		if not is_instance_valid(b) or b.rider != 0: continue
		var d := b.seat_xf().origin.distance_to(p)
		if d < bd: bd = d; best = b
	return best

## ask to ride `b` (the local player `me`)
func request_mount(me, b: Moto) -> void:
	if b == null or riding != null: return
	_me = me
	if authority(): _grant(my_id(), b.bike_id)
	else: _mount_up.rpc_id(1, b.bike_id)

func request_dismount() -> void:
	if riding == null: return
	var id: String = riding.bike_id
	var s := riding.sim                                        # the hand-off: the bike as I leave it (a crash keeps its slide)
	var vel: Vector3 = s.body.linear_velocity if s is MotoBody and s.body else s.fwd() * s.v
	var r := [s.pos, s.yaw, s.lean, s.draw_pitch(), vel]
	_get_off()
	if authority(): _release(id, r)
	else: _dismount_up.rpc_id(1, id, r[0], r[1], r[2], r[3], r[4])

@rpc("any_peer", "reliable")
func _mount_up(id: String) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not bikes.has(id) or id.length() > 32: return
	var b: Moto = bikes[id]
	var why := ""
	if b.rider != 0: why = "taken"
	elif riders.values().has(who): why = "already riding"
	elif not Net.head_near(who, b.seat_xf().origin, MOUNT_REACH): why = "too far"
	if why != "":
		refused += 1; Net._safe_note(who, "moto_far" if why == "too far" else "moto_refused", "mount %s refused (%s)" % [id, why])
		_mount_down.rpc_id(who, id, -who); return
	_grant(who, id)

## (authority) `who` rides `id`: tell everyone
func _grant(who: int, id: String) -> void:
	var b: Moto = bikes.get(id)
	if b == null or b.rider != 0: return
	riders[id] = who; b.rider = who
	_last[id] = [b.sim.pos, Time.get_ticks_msec() / 1000.0, 0.0]
	if Net.online() and Net.is_server:
		Teleport.grant(who, b.seat_xf().origin, "seat")
		for p in Net.names.keys(): _mount_down.rpc_id(p, id, who)
	_on_mount(id, who)

@rpc("any_peer", "reliable")
func _dismount_up(id: String, p: Vector3, yaw: float, lean: float, pitch: float, vel: Vector3) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if riders.get(id, 0) != who: return
	var b: Moto = bikes[id]
	if not (p.is_finite() and vel.is_finite() and is_finite(yaw) and is_finite(lean) and is_finite(pitch)): _release(id); return
	var st := clip(b, p, 0.0, Time.get_ticks_msec() / 1000.0)   # the hand-off is a state like any other: same budget
	if st[2]: clips += 1; Net._safe_note(who, "moto_fast", "bike %s: a hand-off %.1f m off its budget — clipped" % [id, float(st[3])])
	_release(id, [st[0], wrapf(yaw, -PI, PI), clampf(lean, -PI, PI), clampf(pitch, -deg_to_rad(Sim.ENDO_DEG), deg_to_rad(Sim.LOOP_DEG)),
		vel.limit_length(float(b.sim.spec.vmax) * 1.05)])

## (authority) nobody rides `id` now; r = the rider's hand-off [pos, yaw, lean, draw pitch, velocity] (none = where it last was)
func _release(id: String, r := []) -> void:
	riders.erase(id)
	var b: Moto = bikes.get(id)
	if b:
		b.rider = 0
		if b.sim is MotoBody:
			var s: MotoBody = b.sim
			if r.size() == 5:
				s.pos = r[0]; s.yaw = r[1]; s.lean = r[2]; s.set_draw_pitch(r[3])
			s.let_go(r[4] if r.size() == 5 else s.fwd() * s.v)
			_last[id] = [s.pos, Time.get_ticks_msec() / 1000.0, 0.0]
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _mount_down.rpc_id(p, id, 0)
	_on_mount(id, 0)

## (server, motonet2 — Zeke 14:30 live 9B "someone's already on that bike" with NOBODY on it) a claim whose rider streams no state for
## ORPHAN_S (a failed / ejected mount the server never heard end) is released: _last[id] is stamped at the grant and on every state
func _orphans(now: float) -> void:
	for id in riders.keys():
		if riders[id] != my_id() and now - float(_last.get(id, [null, now])[1]) > ORPHAN_S: _release(id)   # (my own ride streams nothing to me)

func _gone(peer: int) -> void:
	if not Net.is_server: return
	for id in riders.keys(): if riders[id] == peer: _release(id)

## (everyone) bike `id` now has rider `who` (0 = free; < 0 = MY ask was refused)
@rpc("authority", "reliable")
func _mount_down(id: String, who: int) -> void:
	_on_mount(id, who)

func _on_mount(id: String, who: int) -> void:
	var b: Moto = bikes.get(id)
	if b == null: return
	if who < 0: _notice("Someone's already on that bike" if b.rider != 0 else "Get closer to the bike"); return
	var prev := b.rider
	b.rider = who
	b._buf.clear()
	if who > 0 and b.sim is MotoBody: b.sim.park()                    # (motonet) the riderless body goes: the rider's machine simulates now
	if who == my_id() and who != 0 and riding == null: _get_on(b)
	elif who == 0 and riding == b: _get_off()
	# their avatar sits on it (remote_avatar.set_seat each tick while they ride: _physics_process)
	for pid in [prev, who]:
		if pid > 0 and pid != my_id() and Net._remotes.has(pid):
			var ra = Net._remotes[pid]
			ra.set_seat(pid == who and who != 0, b.seat_xf())
			if ra.body: ra.body.seat_pegs = b.pegs_drawn() if (pid == who and who != 0) else null

func _notice(t: String) -> void:
	if _me and _me.has_method("show_notice"): _me.show_notice(t)

func _get_on(b: Moto) -> void:
	if _me == null: _me = Net.world.player if Net.world else null
	if _me == null: return
	riding = b; b.mine = true
	Interact.ride_exit = request_dismount                      # (int9a, interact9's TODO) desktop E again = get off
	b.sim.fallen = false; b.sim.lean = 0.0; b.sim.pitch = 0.0; b.sim.stoppie = 0.0; b.sim.v = 0.0; b.sim.regime = "steer"
	b.sim.auto_shift = _kind_of(_me) != "vr" or bool(_setting("moto_auto_shift", false))
	# (moto9c, Zeke's real-physics rule) the assists are PHYSICAL (an ECU throttle cut / ABS pressure), and the two that would stop a
	# stunt are OFF unless the rider turns them on; front ABS (incl. cornering) is ON like a real modern bike.
	# (motobody-1126, Zeke 11-26 "keep it real physics just like VR") OFF for VR AND the keyboard: W / S RAMP like a hand on a twist
	# grip / a lever (_input_flat, Forza Horizon's keyboard smoothing), so a desktop rider feathers a wheelie / stoppie as a VR rider
	# does. Bots keep them (a bot's throttle is on-or-off and the mp suites ride bots).
	b.sim.wheelie_control = bool(_setting("moto_wheelie_control", _kind_of(_me) == "bot"))
	b.sim.stoppie_control = bool(_setting("moto_stoppie_control", _kind_of(_me) == "bot"))
	b.sim.cornering_abs = bool(_setting("moto_abs", true))
	_body_lp = 0.0; _back_t = 0.0; _kthr = 0.0; _kbrk = 0.0; _let_go = 0.0; _armed = false   # (motobody) per-ride state: a let-go dismount left _let_go ≥ LET_GO_S ⇒ the next mount dropped you at once (xr/moto XM2)
	b.sim.gear = 1 if b.sim.auto_shift else 0
	# (fix9cbike, Zeke VR 11-26 14:31:25 "even when you sit in [it] it doesn't have to be turned on") VR: you sit on a bike that is OFF and
	# press the dash key; desktop + bots have no finger for it ⇒ it starts as they get on (getting off turns it off for everyone)
	b.sim.engine_on = _kind_of(_me) != "vr"
	_kind = _kind_of(_me)
	_prev_yaw = b.sim.yaw
	_saved.clear()
	hand_on = [false, false]
	var seat := b.seat_xf()
	match _kind:
		"flat":
			if _me.has_method("_hands_free"): _me._hands_free()
			_saved = [_me.collision_layer, _me.collision_mask]; _me.collision_layer = 0; _me.collision_mask = 0
			_me._sit = seat; _me._sit_floor = b.sim.pos.y
			var f := -seat.basis.z; _me._yaw = atan2(-f.x, -f.z); _me._pitch = 0.0; _me._apply_look()
			Teleport.move(_me, b.head_point() - _eye_off(), "sit", _me, b.head_point())
		"vr":
			_me._sit = seat; _me._sit_floor = b.sim.pos.y; _me.body.enabled = false; _me.move.enabled = false
			# turn me to face along the bike, then put my eyes at the rider's head point
			var cam: Node3D = _me.camera
			var cf := -cam.global_transform.basis.z; cf.y = 0.0
			var cyaw := atan2(-cf.x, -cf.z) if cf.length() > 0.01 else 0.0
			var o: Transform3D = _me.global_transform
			var piv := cam.global_position
			var rot := Transform3D(Basis(Vector3.UP, b.sim.yaw - cyaw), Vector3.ZERO)
			o = Transform3D(Basis(), piv) * rot * Transform3D(Basis(), -piv) * o
			var cam_after: Vector3 = o * (_me.global_transform.affine_inverse() * piv)
			o.origin += b.head_point() - cam_after
			Teleport.move(_me, o.origin, "sit", _me, b.head_point())
			var me = _me
			me.global_transform = o                                    # tp-guard: ride (the yaw half of the mount hop; Teleport.move just claimed it)
			_o_local = b.level_xf().affine_inverse() * o
			_bars0 = _bars(b); _twist0 = _twist(b)
		"bot":
			_saved = [_me.collision_layer, _me.collision_mask] if _me is CollisionObject3D else []
			if _me is CollisionObject3D: _me.collision_layer = 0; _me.collision_mask = 0
	if _me.get("own_body") and _me.own_body: _me.own_body.seat = seat; _me.own_body.seat_floor = b.sim.pos.y
	Net.send_sit(true, seat)
	if _kind == "vr":                                                  # (vrgame-interaction-physics §5: every contact verb gets a pulse)
		for sd in ["L", "R"]: Haptics.pulse(sd, 0.45, 0.08, 0.0, "moto_mount")
	_notice("On the %s — %s" % [b.kind, "press the green key by the dash to start it, hands ON the bars: twist the right grip to go, let go of both to get off" if _kind == "vr" else "W go · S brake · A/D lean · X get off"])
	print("[moto] mounted %s (%s, %s)" % [b.bike_id, b.kind, _kind])

func _get_off() -> void:
	var b := riding
	if b == null: return
	riding = null; b.mine = false
	if Interact.ride_exit.is_valid() and Interact.ride_exit.get_object() == self: Interact.ride_exit = Callable()   # (int9a) a crash / server off too
	var crash_v: float = b.sim.v if b.sim.fallen else 0.0
	# THE FLING (Zeke 20:57: hitting something fast throws you off): forward at up to half the bike's speed (≤ 12 m/s) + up 3.5 m/s;
	# your own body then flies and lands under the game's normal rules (the server's fall tick judges the landing)
	var fling: Vector3 = b.sim.fwd() * minf(crash_v * 0.5, 12.0) + Vector3(0, 3.5, 0) if crash_v > 0.0 else Vector3.ZERO
	var stand := b.level_xf() * Vector3(-0.9, 0.0, 0.0)                # step off on the left (the kickstand side)
	if b.sim.fallen: stand = b.level_xf() * Vector3(-1.6, 0.0, 0.6)
	match _kind:
		"flat":
			_me._sit = null
			if _saved.size() == 2: _me.collision_layer = _saved[0]; _me.collision_mask = _saved[1]
			Teleport.move(_me, stand + Vector3(0, 0.05, 0), "stand", _me)
			_me.velocity = fling
		"vr":
			_me._sit = null; _me.body.enabled = true; _me.move.enabled = true
			Teleport.move(_me, stand - Vector3(_me.camera.position.x, 0, _me.camera.position.z), "stand", _me)
			if fling != Vector3.ZERO and _me.body.get("velocity") != null: _me.body.velocity = fling   # (no forced camera ROTATION: the comfort rule; the tumble is owed)
		"bot":
			if _saved.size() == 2: _me.collision_layer = _saved[0]; _me.collision_mask = _saved[1]
			var me = _me
			me._target = stand + Vector3(0, 1.5, 0); me._pos = me._target   # tp-guard: ride (the bot's eye steps off beside the bike)
	if _me.get("own_body") and _me.own_body: _me.own_body.seat = null; _me.own_body.seat_pegs = null
	Net.send_sit(false, Transform3D())
	last_fling = fling
	if fling != Vector3.ZERO: rider_thrown.emit(_me, fling)
	if b.sim is MotoBody: b.sim.park()                                 # (the authority's riderless body takes over in _release)
	elif b.sim.fallen: b.sim.lean = deg_to_rad(78.0); b._draw_state()  # (the kinematic sim) it lies on its side till someone picks it up
	b.sim.v = 0.0
	if authority(): riders.erase(b.bike_id); b.rider = 0
	_send(b, true)
	print("[moto] off %s%s" % [b.bike_id, (" — FELL: " + b.sim.fall_why) if b.sim.fallen else ""])

## (desktop) the eye over the body's origin (the camera's offset, straight up)
func _eye_off() -> Vector3:
	var c = _me.get("_cam")
	return Vector3(0, (c as Node3D).global_position.y - (_me as Node3D).global_position.y, 0) if c else Vector3(0, 1.6, 0)

func _kind_of(me) -> String:
	if me == null: return ""
	if "_pos" in me and "_target" in me: return "bot"
	if me.get("body") != null and me.get("camera") != null: return "vr"
	return "flat"

func _setting(k: String, d):
	var s = get_node_or_null("/root/Settings")
	if s and s.has_method("get_value"):
		var v = s.get_value("comfort", k)
		if v != null: return v
	return d

# ---------------------------------------------------------------- every tick: input → drive → carry → stream
func _physics_process(dt: float) -> void:
	if not _snapped and Net.online() and not Net.is_server and Net._accepted:
		_snapped = true; _snap_up.rpc_id(1)
	if Net.online() and Net.is_server: _orphans(Time.get_ticks_msec() / 1000.0)
	if authority():                                                    # (motonet) riderless engine bikes: the authority simulates them
		for id in bikes:
			var fb: Moto = bikes[id]
			if is_instance_valid(fb) and fb.rider == 0 and fb.sim is MotoBody and fb.sim.free_step(dt):
				_edge(fb)
				fb.global_transform = fb.level_xf(); fb._draw_state()
				if fb.sim.body.freeze or Engine.get_physics_frames() % 3 == 0: _send(fb)   # 30 Hz while it moves; once more as it sleeps
	# everyone: a remote rider's avatar sits on the moving seat
	for id in bikes:
		var b: Moto = bikes[id]
		if not is_instance_valid(b) or b.rider <= 0 or b.mine: continue
		var ra = Net._remotes.get(b.rider)
		if ra and is_instance_valid(ra):
			ra._seat = b.seat_drawn()
			if ra.body: ra.body.seat = ra._seat; ra.body.seat_pegs = b.pegs_drawn()
	var b := riding
	if b == null or not is_instance_valid(b): riding = null; return
	if _me == null or not is_instance_valid(_me): request_dismount(); return
	var inp := _read_input(b, dt)
	last_inp = inp
	if inp.get("off", false): request_dismount(); return
	b.drive(dt, inp)
	_edge(b)
	if _kind == "vr" and b.sim.rpm > 0.0:                              # the engine through the bars: a faint rumble ∝ rpm, every 0.25 s
		_rumble -= dt
		if _rumble <= 0.0:
			_rumble = 0.25
			var a: float = 0.04 + 0.10 * clampf(b.sim.rpm / float(b.sim.spec.redline), 0.0, 1.0)
			for sd in ["L", "R"]: Haptics.pulse(sd, a, 0.2, 0.0, "moto_engine")
	if b.sim.fallen:
		if _kind == "vr":
			for sd in ["L", "R"]: Haptics.pulse(sd, 1.0, 0.3, 0.0, "moto_crash")
		_notice("You came off the bike! (%s)" % b.sim.fall_why)
		request_dismount(); return
	_carry(b)
	_send_t -= dt
	if _send_t <= 0.0: _send_t = 1.0 / SEND_HZ; _send(b)

## (9HF-12, Zeke 11-28 22:38 "that went OFF THE SIDE OF THE MAP") a bike — ridden or riderless — stops at the map's edge (world.edge_hold)
func _edge(b: Moto) -> void:
	var w = Net.world
	if w == null or not w.has_method("edge_hold"): return
	var bd = b.sim.get("body")
	var p: Vector3 = (bd as Node3D).global_position if bd is Node3D else b.sim.pos
	var q: Vector3 = w.edge_hold(p)
	if q == p: return
	if bd is RigidBody3D: (bd as RigidBody3D).global_position = q; (bd as RigidBody3D).linear_velocity = Vector3.ZERO
	else: b.sim.pos = q
	b.sim.v = 0.0

## ★ the carry (per-tick locomotion, not a teleport: the teleport guard allowlists these lines)
func _carry(b: Moto) -> void:
	var seat := b.seat_xf()
	var dyaw := angle_difference(_prev_yaw, b.sim.yaw); _prev_yaw = b.sim.yaw
	var me = _me
	match _kind:
		"flat":
			me._sit = seat
			me._yaw += dyaw; me._apply_look()
			me.velocity = Vector3.ZERO
			me.global_position = b.head_point() - _eye_off()            # tp-guard: ride
		"vr":
			me._sit = seat
			me.global_transform = b.level_xf() * _o_local               # tp-guard: ride (position + YAW only: never the lean/pitch)
		"bot":
			me._target = b.head_point(); me._pos = me._target           # tp-guard: ride
	if _me.get("own_body") and _me.own_body: _me.own_body.seat = b.seat_drawn(); _me.own_body.seat_pegs = b.pegs_drawn()   # (my avatar leans with the bike; my view doesn't)

# ---------------------------------------------------------------- input per rig kind
func _read_input(b: Moto, dt: float) -> Dictionary:
	match _kind:
		"flat": return _input_flat(b)
		"vr": return _input_vr(b, dt)
		"bot": return bot_in
	return {}

func _input_flat(b: Moto) -> Dictionary:
	var lean := (1.0 if Keybinds.held("right") else 0.0) - (1.0 if Keybinds.held("left") else 0.0)
	var up := Keybinds.held("look_up"); var dn := Keybinds.held("look_down")
	if not b.sim.auto_shift:
		if (up or dn) and not _shift_lock: b.sim.shift(1 if up else -1)
		_shift_lock = up or dn
	var dt := get_physics_process_delta_time()
	_kthr = move_toward(_kthr, 1.0 if Keybinds.held("forward") else 0.0, dt / (KEY_UP_S if Keybinds.held("forward") else KEY_DN_S))
	_kbrk = move_toward(_kbrk, 1.0 if Keybinds.held("back") else 0.0, dt / (BRAKE_UP_S if Keybinds.held("back") else KEY_DN_S))
	var brake := _kbrk
	var thr := _kthr
	var back := _back_hold(Keybinds.held("back") and thr == 0.0, b, dt)   # (C9) hold S while stopped = paddle back
	# (C10) S is a key, not a lever: it asks for a FIRM stop (front 0.8 = 1.0 g on a sport bike), not a pinned lever (1.25 g = a stoppie)
	return {"throttle": thr, "front": brake * 0.8, "rear": maxf(brake * 0.5, 1.0 if Keybinds.held("jump") and not b.sim is MotoHover else 0.0),
		"lean": lean, "body": lean * 0.5, "clutch": 1.0 if Keybinds.held("run") else 0.0, "back": back,
		# (bikes9cimp) a flying bike: Space / Ctrl = up / down (Space is no rear brake there), R = altitude hold
		"up": (1.0 if Keybinds.held("jump") else 0.0) - (1.0 if Keybinds.held("crouch") else 0.0), "hold": Keybinds.held("rotate_held")}

## (C9) paddle back: "back" held ≥ BACK_HOLD_S with the bike (nearly) stopped and the throttle shut
func _back_hold(held: bool, b: Moto, dt: float) -> bool:
	_back_t = _back_t + dt if held and b.sim.v < 0.5 else 0.0
	return _back_t >= BACK_HOLD_S

## (VR) the right controller's twist about the bar: its pointing direction's pitch in the bike's frame
func _twist(b: Moto) -> float:
	var d: Vector3 = b.level_xf().basis.inverse() * (-(_me.right as Node3D).global_transform.basis.z)
	return asin(clampf(d.y, -1.0, 1.0))

## (VR) the bars' push: how much further forward the right grip is than the left (m; > 0 = the right grip forward = bars turned LEFT)
## (C1) → the real bar angle β = atan2(−push, 2·bar_x) (+ = bars turned RIGHT): see _input_vr
func _bars(b: Moto) -> float:
	var li: Vector3 = b.level_xf().affine_inverse() * (_me.left as Node3D).global_position
	var ri: Vector3 = b.level_xf().affine_inverse() * (_me.right as Node3D).global_position
	return li.z - ri.z

## (moto9b-1124) is hand i on its grip right now? (MotoControls.on_bar: squeezed + holding nothing + at its grip in the LEVEL frame)
func _hand_on(b: Moto, i: int) -> bool:
	var c: Node3D = _me.left if i == 0 else _me.right
	var pk = _me._pickup(i) if _me.has_method("_pickup") else null
	var empty: bool = pk == null or pk.get("picked_up_object") == null
	var hl: Vector3 = b.level_xf().affine_inverse() * c.global_position
	return Ctl.on_bar(_me.grab_held(i), empty, hl, b.grip_local(i), bool(hand_on[i]))   # (wheels9b) the grip as turned with the bars

func _input_vr(b: Moto, dt: float) -> Dictionary:
	var L: XRController3D = _me.left; var R: XRController3D = _me.right
	var was: Array = hand_on.duplicate()
	for i in 2: hand_on[i] = _hand_on(b, i)                            # (moto9b) ONE state per hand: on its grip, or a FREE hand
	if bool(hand_on[1]) and not bool(was[1]): _twist0 = _twist(b)       # the twist counts from where the wrist TOOK the bar
	if bool(hand_on[0]) and bool(hand_on[1]) and not (bool(was[0]) and bool(was[1])): _bars0 = _bars(b)
	_armed = _armed or bool(hand_on[0]) or bool(hand_on[1])
	# (motonet2, Zeke 14:16 live 9B "a one-hand grab ejects me") the mount hop puts my EYE on the rider's head point and the hands move
	# with it, off the grips: counted from the mount, 0.6 s later I was dropped. Let-go counts once a hand has held the bars this ride.
	# (mount9c-1127, Zeke VR 11-27) getting off is DELIBERATE: both hands OPEN (a hand holding a gun or squeezing mid-air is not a let-go)
	if not _me.grab_held(0) and not _me.grab_held(1) and _armed:
		_let_go += dt
		if _let_go >= LET_GO_S and b.sim.v < GET_OFF_V: return {"off": true}
		# (9HF-33, Zeke VR 11-28 22:38 "I actually CAN'T GET OFF") hands off at speed only COASTS — say so once, when the let-go counts
		if _let_go >= LET_GO_S and _let_go - dt < LET_GO_S: _notice("Too fast to step off — hold the bars and brake to a walk, then let go")
	else: _let_go = 0.0
	var head: Vector3 = b.level_xf().affine_inverse() * (_me.camera as Node3D).global_position
	# (C5) the head-to-seat offset, dead-zoned (6 cm) + low-passed (τ 0.3 s): a shoulder check or a quick look doesn't lean the bike
	_body_lp = Ctl.body_filter(_body_lp, head.x, dt)
	var raw := {"twist": _twist(b) - _twist0, "rs": R.get_vector2("primary"), "ls": L.get_vector2("primary"), "rt": R.get_float("trigger"),
		"lt": L.get_float("trigger"), "bars": Ctl.bar_angle(_bars(b) - _bars0, float(b.dims.bar_x)), "body": _body_lp}
	var inp := Ctl.gate(raw, bool(hand_on[0]), bool(hand_on[1]))
	if b.sim is MotoHover:                  # (bikes9cimp) right stick Y = up / down (not throttle / rear brake), B = altitude hold
		var on_r := bool(hand_on[1])
		inp.up = Ctl.dead((raw.rs as Vector2).y, Ctl.STICK_DEAD) if on_r else 0.0; inp.rear = 0.0
		inp.throttle = clampf(Ctl.dead(float(raw.twist), Ctl.TWIST_DEAD, Ctl.TWIST_FULL) / Ctl.TWIST_FULL, 0.0, 1.0) if on_r else 0.0
		inp.hold = R.is_button_pressed("by_button")
	# (C9) right stick DOWN (= the rear brake) held while stopped, throttle shut ⇒ paddle back (the brake lets go)
	inp["back"] = _back_hold(bool(hand_on[1]) and (raw.rs as Vector2).y < -0.5 and float(inp.throttle) < 0.05, b, dt)
	if b.sim.regime != _regime_seen:                                  # (C2) a light tick on both grips when the regime latches
		_regime_seen = b.sim.regime
		for sd in ["L", "R"]: Haptics.pulse(sd, 0.25, 0.04, 0.0, "moto_regime")
	if not b.sim.auto_shift:                                            # (gate: a shift only exists while the LEFT hand is on its grip)
		var sh: int = int(inp.shift)
		if sh != 0 and not _shift_lock: b.sim.shift(sh)
		_shift_lock = absf((raw.ls as Vector2).y) > Ctl.SHIFT_OFF      # (re-armed only by the stick coming back, hand on or off)
	inp.erase("shift")
	return inp

## (VR, not riding) grabbing a parked bike's handlebar = get on — rig_xr calls this on a grip press with that hand's position
func try_grab_mount(me, hand_pos: Vector3) -> bool:
	if riding != null: return false
	for id in bikes:
		var b: Moto = bikes[id]
		if not is_instance_valid(b) or b.rider != 0: continue
		for i in 2:
			if b.grip_point(i).distance_to(hand_pos) <= Moto.GRIP_R:
				request_mount(me, b); return true
	return false

# ---------------------------------------------------------------- the stream
func _send(b: Moto, force := false) -> void:
	if not Net.online(): return
	var s := b.sim
	var t: float = Net.sim_t                                   # (fix9b) the SAME clock as my pose stamps: watchers play bike + me on one clock
	if Net.is_server:
		for p in Net.names.keys(): _st_down.rpc_id(p, b.bike_id, s.pos, s.yaw, s.v, s.lean, s.draw_pitch(), s.gear, s.rpm, -1.0)
	elif Net._accepted:
		var p: Vector3 = s.pos + forge; forge = Vector3.ZERO           # (tests) a forged jump in ONE packet — the server must clip it
		_st_up.rpc_id(1, b.bike_id, p, s.yaw, s.v, s.lean, s.draw_pitch(), s.gear, s.rpm, t)

var _bucket := {}                    ## (server) peer → [tokens, t]
@rpc("any_peer", "unreliable_ordered")
func _st_up(id: String, p: Vector3, yaw: float, v: float, lean: float, pitch: float, gear: int, rpm: float, t: float) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if riders.get(id, 0) != who: return
	var now: float = Time.get_ticks_msec() / 1000.0
	var bk: Array = _bucket.get(who, [SEND_HZ, now])
	bk[0] = minf(SEND_HZ * 2.0, bk[0] + (now - bk[1]) * SEND_HZ * 1.5); bk[1] = now; _bucket[who] = bk
	if bk[0] < 1.0: return
	bk[0] -= 1.0
	if not (p.is_finite() and is_finite(yaw) and is_finite(v) and is_finite(lean) and is_finite(pitch) and is_finite(rpm)): return
	var b: Moto = bikes[id]
	var vmax: float = float(b.sim.spec.vmax)
	var st := clip(b, p, v, now)
	if st[2]: clips += 1; Net._safe_note(who, "moto_fast", "bike %s: a state %.1f m off its budget / %.1f m/s — clipped" % [id, float(st[3]), v])
	var s := b.sim
	# (C9) backwards is legal now (paddling, ≥ REV_MIN); (C10) a stoppie streams as a NEGATIVE pitch (≥ −ENDO_DEG)
	s.pos = st[0]; s.yaw = wrapf(yaw, -PI, PI); s.v = clampf(st[1], Sim.REV_MIN, vmax * 1.05)
	s.lean = clampf(lean, -Sim.MAX_LEAN, Sim.MAX_LEAN); s.set_draw_pitch(clampf(pitch, -deg_to_rad(Sim.ENDO_DEG), deg_to_rad(Sim.LOOP_DEG))); s.gear = clampi(gear, 0, s.gears()); s.rpm = clampf(rpm, 0.0, float(s.spec.redline))
	b.global_transform = b.level_xf(); b._draw_state()
	for o in Net.names.keys():
		if o != who: _st_down.rpc_id(o, id, s.pos, s.yaw, s.v, s.lean, s.draw_pitch(), s.gear, s.rpm, t if is_finite(t) else -1.0)   # (fix9b) the rider's stamp

## (server) the plausibility clip: → [pos, v, clipped?, metres over]. Each axis gets its own budget (vr-anticheat-plausibility §3):
##   horizontal ≤ vmax × 1.15 × (gap + 0.1) + 1 m (the bike's own top speed + lag slack, as moto9);
##   up         ≤ the same (a ramp can't lift it faster than it goes);
##   down       ≤ a FALL from its last vertical speed: (|vy| + g·(gap + 0.1))·(gap + 0.1) + 1 m (motonet: the engine bike really drops off
##                kerbs / roofs / jumps — a 6 m or 20 m drop passes, a teleport 30 m down in one packet doesn't). vy is tracked from the
##                ACCEPTED states, so a fake fall can't bank speed faster than gravity gives it.
func clip(b: Moto, p: Vector3, v: float, now: float) -> Array:
	var vmax: float = float(b.sim.spec.vmax)
	var last: Array = _last.get(b.bike_id, [b.sim.pos, now - 1.0 / SEND_HZ, 0.0])
	var gap: float = clampf(now - float(last[1]), 0.0, 2.0)
	var tt := gap + 0.1
	var budget := vmax * 1.15 * tt + 1.0
	var d: Vector3 = p - (last[0] as Vector3)
	var dh := Vector2(d.x, d.z)
	var dy := clampf(d.y, -((absf(float(last[2])) + Sim.G * tt) * tt + 1.0), budget)
	var over := maxf(dh.length() - budget, 0.0) + absf(d.y - dy)
	dh = dh.limit_length(budget)
	var out := (last[0] as Vector3) + Vector3(dh.x, dy, dh.y)
	var clipped := over > 0.0 or v > vmax * 1.05 or v < Sim.REV_MIN
	_last[b.bike_id] = [out, now, clampf(dy / maxf(gap, 1.0 / SEND_HZ), -Net.HEAD_V_MAX, vmax)]
	return [out, clampf(v, Sim.REV_MIN, vmax * 1.05), clipped, over]

@rpc("authority", "unreliable_ordered")
func _st_down(id: String, p: Vector3, yaw: float, v: float, lean: float, pitch: float, gear: int, rpm: float, t: float) -> void:
	var b: Moto = bikes.get(id)
	if b == null or b.mine: return
	b.push_state(Time.get_ticks_msec() / 1000.0, [p, yaw, v, lean, pitch, gear, rpm], t)   # (fix9b) + the rider's own stamp (Net.sim_t)

## shove a riderless bike (tests: bot ctl "push"; the hand / body shove is the next helper's): the authority's body takes it, a parked
## bike wakes up (and, with no kickstand yet, falls)
func push(b: Moto, imp: Vector3) -> void:
	if authority(): _push(b, imp)
	else: _push_up.rpc_id(1, b.bike_id, imp)

@rpc("any_peer", "reliable")
func _push_up(id: String, imp: Vector3) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	var b: Moto = bikes.get(id)
	if b == null or not Net.names.has(who) or not imp.is_finite(): return
	if not Net.head_near(who, b.seat_xf().origin, MOUNT_REACH): Net._safe_note(who, "moto_far", "push %s refused (too far)" % id); return
	_push(b, imp)

func _push(b: Moto, imp: Vector3) -> void:
	if b.rider != 0 or not b.sim is MotoBody: return
	var s: MotoBody = b.sim
	if s.body == null: s.let_go(Vector3.ZERO)
	s.body.freeze = false
	PhysSafe.impulse_at(s.body, imp.limit_length(PUSH_MAX), b.seat_xf().origin - s.body.global_position, "motos.push")

@rpc("any_peer", "reliable")
func _snap_up() -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	for id in bikes:
		var b: Moto = bikes[id]
		var s := b.sim
		_st_down.rpc_id(who, id, s.pos, s.yaw, s.v, s.lean, s.draw_pitch(), s.gear, s.rpm, -1.0)
		if b.rider != 0: _mount_down.rpc_id(who, id, b.rider)

# ---------------------------------------------------------------- (bot / tests) rig_iris ctl {"cmd":"moto", …}
func ctl(me, r: Dictionary) -> Dictionary:
	match str(r.get("op", "state")):
		"mount":
			var b: Moto = bikes.get(str(r.get("bike", "")))
			if b == null: b = nearest(me._pos, 4.0)
			if b == null: return {"ok": false, "error": "no free bike near"}
			request_mount(me, b); return {"ok": true, "bike": b.bike_id}
		"input":
			bot_in = {}
			for k in ["throttle", "front", "rear", "lean", "bars", "body", "clutch", "up"]: bot_in[k] = float(r.get(k, 0.0))   # (bikes9cimp) up: a flyer
			bot_in["back"] = bool(r.get("back", false)); bot_in["hold"] = bool(r.get("hold", false))
			if riding and r.has("shift"): riding.sim.shift(int(r.shift))
			if riding and r.has("auto"): riding.sim.auto_shift = bool(r.auto)
			return {"ok": riding != null}
		"dismount": request_dismount(); return {"ok": true}
		"tick_log": log_ticks = bool(r.get("on", true)); return {"ok": true}
		"push":                                                        # (motonet tests) shove a riderless bike: by = [x, y, z] N·s
			var pb: Moto = bikes.get(str(r.get("bike", "")))
			var a2: Array = r.get("by", [0, 0, 0])
			if pb == null: return {"ok": false, "error": "no such bike"}
			push(pb, Vector3(float(a2[0]), float(a2[1]), float(a2[2]))); return {"ok": true}
		"forge":
			var a: Array = r.get("by", [0, 0, 0]); forge = Vector3(float(a[0]), float(a[1]), float(a[2])); return {"ok": riding != null}
		"id": return {"id": my_id()}
	return describe()
