extends Node
## EARTH CASTS — the world side of the earth power, step E1 (earthE1-1114, list: none): Disc, Pillar, Straight with RUMBLE's
## real numbers. /root/Net/Powers/EarthCasts. Numbers + pure maths: earth_power.gd. Poses: pose_recognizer.gd + data/poses/earth.json.
## Spec: research/rumble_re_2026-11-14.md (§2.1–2.4, §4.3) + research/rumble_earth_kit_2026-11-13.md §6.6/§8 E1 (the RE wins).
##
## AUTHORITY (server-authoritative, RE §4.3): the CASTER's client runs the recognizer on its own head + palms every physics tick
## (local_tick) and plays the cast at once (a dust puff where the rock will be — zero-latency feel, like RUMBLE's local Stack). It
## sends the SNAPSHOTS the move was struck on (base + finish for a structure, one for a modifier: [dt, head, palm_l, palm_r,
## floor_y]) + its calibration (H, S). The SERVER re-checks the cast with the SAME recognizer (tick_read on a fresh state — the
## pose sequence, the window, the cones/spheres), plus: has earth, the head is where it last saw that player, hands within reach,
## the set's cooldown on the server's clock, grounded-only structures stand on ground, a Straight has a target. Then the server
## spawns + OWNS the rock (a RigidBody3D only it simulates) and streams it at 20 Hz; clients draw kinematic looks (they can stand
## on them — BODY_BLOCK). Rock ids are server-made; a rock ends ONCE (_rock_end).
## ROCKS vs PLAYERS are server-side hit EVENTS (RE §4.3): the rock never physically touches a player body (collision exceptions
## on the server; client looks don't push), a moving rock (≥ 4 m/s) inside a player's capsule = a HIT (tier = damage, RE §2.4;
## the same rock can't hit the same player for 0.9 s; your OWN rocks can hit you — Zeke). No HP system yet ⇒ logged + a hit
## marker sent to the victim + the caster (feeds the damage system being built on dmg6a-1114).
## LIFETIME (RE §2.1, no timer): a rock dies when it hits SCENERY (a steep static contact), leaves the map, or (E2) breaks;
## pools per type (RUMBLE's pre-warmed 15/20) + 12 per player [inf] — over a cap the OLDEST goes.
## RIDING / FLIGHT (E5, earthE5-1114 — RE §E5, kit §2.5/§6.7): no flight code, it falls out of the rules. The server knows who
## stands on which rock (r.riders, from the heads: E.on_top); a rider is never HIT by the rock he stands on, his feet landing ≥ 4
## m/s onto a free rock BREAK it (RUMBLE's mount rule), a ridden Disc that climbs breaks, a ridden rock's speed is capped (comfort),
## and the rock under your feet is your Straight / modifier target (surf it; no recoil). The rock under your feet is ground for
## Jump / Dash / structures (_ground_y already sees ROCK on the server). Clients: a rock look carries its rider through the
## engine's moving-platform floor (CharacterBody) or XR Tools' ground velocity (ride_carry: the LINEAR velocity only, never the
## spin; > 90°/s ⇒ shed). Offline (practice, tests) the server rock itself is BODY_BLOCK so you can stand on it.
## SPAWNING into something (Zeke's class rule: nothing spawns overlapping): PropGuard.overlaps on the rock's FINAL pose; inside
## something ⇒ PropGuard.nearest_clear ≤ 1 m (stepped), none ⇒ the cast is REFUSED (RUMBLE kills a spawn that can't emerge).
const MasterStatue := preload("res://scripts/master_statue.gd")   ## (statues8d-1121) the earth temple centrepiece look
const E := preload("res://scripts/earth_power.gd")
const Rec := preload("res://scripts/pose_recognizer.gd")
const PG := preload("res://scripts/prop_guard.gd")
const PowerFx := preload("res://scripts/power_fx.gd")
const EarthSfx := preload("res://scripts/earth_sfx.gd")
const BC := preload("res://scripts/bend_catch.gd")      ## (powers8d-1121) the shared latency lead (BC.lead_s)
const ROCK := Layers.EARTH_ROCK        ## L26 earth rocks (server bodies) — props scan it (Layers.PROP_MASK, tf7c-1116)
const ROCK_MASK := Layers.WORLD | Layers.PROPS | ROCK | Layers.PROP_SOLID | Layers.HELD
const MOVES := E.MOVES                 ## (E2) the 5 structures + Straight, Kick, Uppercut, Stomp; (E3) + Parry, Hold L/R, Flick, Explode
## (E2) hits → LUMEN's damage system. Every rock hit is a server event (log + _hit_down marker + knockback/stun/hitstop + the
## rock_hit signal) AND (dec6c-1114, Zeke 21:0x "turn it on") Net.damage.apply_server(by, "p<victim>", dmg, "earth", at,
## "rock:<rid>") — damage.gd accepts kind "earth" from the SERVER only (a client's _hit_up "earth" is refused), capped at 7.
const DMG_WIRE := true
signal rock_hit(e: Dictionary)
const SEND_S := 0.05                   ## 20 Hz rock stream (RE: RUMBLE 45 Hz; LUMEN props 20 Hz)
const HEAD_SLACK := 2.0                ## server: the sent head may be this far from the newest head pose it has (latency)
const HAND_REACH := 1.3                ## server: a sent palm this far from its head = not a body
const COOL_FRAC := 0.8                 ## server: two casts of a set ≥ cooldown × this apart (network jitter)
const SNAP_KEEP_S := 1.6               ## client: how much snapshot history the base-pose lookup keeps
enum St { SUMMONING, STABLE, RAIL, FREE }
const ST_NAMES := ["SUMMONING", "STABLE", "RAIL", "FREE"]

var rocks := {}                        ## rid -> server: {rid, kind, owner, body, st, t0, from, at0, push_t, fwd, rail_dir, born}
                                       ##         client: {rid, kind, owner, look, st, pos, rot, vel, rx_t}
var log: Array = []                    ## tests: {ev, …} sent / accepted / refused / spawned / stepped / pushed / straight / hit / end / drawn
var stats := {"sent": 0, "accepted": 0, "refused": 0, "spawned": 0, "stepped": 0, "ended": 0, "hits": 0, "drawn": 0, "recoil": 0}
var hit_marks: Array = []              ## client: hit markers the server sent me ({rid, victim, by, dmg})
var rec                                ## client: MY recognizer (pose_recognizer.gd)
var calib := Vector2.ZERO              ## client: (H, S) set by calibrate(); zero = auto (tallest head in the first 2 s, S = 0.875 H)
var _auto_t := 0.0
var _auto_h := 0.0
var _snaps: Array = []                 ## client: [[t, head, l, r, floor_y], …] recent ticks
var _srec                              ## server: the re-check recognizer (reset per cast)
var _last := {}                        ## server: "id:set" -> seconds of the last ACCEPTED cast
var _rid := 0
var _send_acc := 0.0
var _hits := {}                        ## server: "rid:victim" -> seconds of the last hit
var _headless := DisplayServer.get_name() == "headless"
var _mat: PhysicsMaterial

func _auth() -> bool: return not Net.online() or Net.is_server
func _world() -> Node: return Net.world if Net.world and Net.world.is_inside_tree() else self
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 256: log.pop_front()

func _ready() -> void:
	_mat = PhysicsMaterial.new(); _mat.friction = E.FRICTION; _mat.bounce = E.BOUNCE
	FxWarm.register("earth_rock", _warm_node)        # (lk7a) the rock shader compiles under the loading cover, not on the first cast

## (lk7a look pass) one tiny chipped rock (soil + no-soil variants share ONE pipeline: same shader, vertex colours only)
func _warm_node() -> Node3D:
	var pw := Node3D.new(); pw.name = "EarthRockPrewarm"; pw.top_level = true
	var mi := _mesh("ball", 1); mi.scale = Vector3.ONE * 0.002; pw.add_child(mi)
	return pw

# ---------------------------------------------------------------- the local caster (client)
## set my calibration (standing head height H, T-pose arm span S)
func calibrate(h: float, s: float) -> void:
	calib = Vector2(h, s)
	if rec: rec.calibrate(h, s)

## (d7a-calibcast-1115) NO CASTING DURING CALIBRATION: power_web_vr's calib_gate hushes me while the player calibrates (a
## T-pose, a crouch, touching the floor ARE earth poses). Unhushed ⇒ the recognizer starts fresh and every set whose first
## pose is HELD right now must see it LEFT first (pose_recognizer.hold_off) — a pose made during calibration never fires.
var hushed := false
var _hold_off := false
func set_hushed(on: bool) -> void:
	if on == hushed: return
	hushed = on; _snaps.clear()
	if rec: rec.reset()
	_hold_off = not on

## every physics tick while EARTH is my power (power_web_vr.physics_movement): head + palm transforms, the floor under me
func local_tick(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float, on_ground := true) -> Array:
	_role_sweep()                                                         # (rl7aerr-1122) a cast this frame never sees the other role's rocks
	if rec == null:
		rec = Rec.new()
		if calib != Vector2.ZERO: rec.calibrate(calib.x, calib.y)
	var now := _now()
	if hushed:
		_my_pose = {"head": head.origin, "left": left.origin, "right": right.origin, "t": now, "fwd": E.yaw_fwd(head)}
		return []
	if _hold_off:
		_hold_off = false; rec.hold_off(rec.read(head, left, right, floor_y))
	if calib == Vector2.ZERO and _auto_t < 2.0:                     # auto H/S until a T-pose (earth_practice.gd's rule)
		_auto_t += get_physics_process_delta_time()
		_auto_h = maxf(_auto_h, head.origin.y - floor_y)
		if _auto_h > 0.8: rec.calibrate(_auto_h, _auto_h * 0.875)
	_snaps.append([now, head, left, right, floor_y])
	_my_pose = {"head": head.origin, "left": left.origin, "right": right.origin, "t": now, "fwd": E.yaw_fwd(head)}
	_my_head = head
	while not _snaps.is_empty() and now - float(_snaps[0][0]) > SNAP_KEEP_S: _snaps.pop_front()
	var sp_t := float(rec.state.get("sprint", {}).get("prev_t", -1e9))
	var rd_now: Dictionary = rec.read(head, left, right, floor_y)
	var fired: Array = rec.tick_read(now, rd_now)
	_keep_tick(rd_now, now)                                           # (7A) Hold/Flick throw-release, holdable Dash
	_surf_tick(get_physics_process_delta_time(), head, floor_y, on_ground)   # (7A) sprint with earth = surf a disc
	_sprint_tick(get_physics_process_delta_time(), head, float(rec.state.get("sprint", {}).get("prev_t", -1e9)) != sp_t)
	for f in fired:
		var mv := str(f.move)
		if mv in E.MOVEMENT and not _move_ok_here(mv, on_ground): continue     # (E4) grounded-only + not while knocked: never sent
		if mv == "flick" and (_kept.has("hold_left") or _kept.has("hold_right")): continue   # (powers8d) a holding wrist flick: not a move
		if mv in MOVES:
			cast(mv, _steps_for(mv, now), not on_ground)
			if mv in ["hold_left", "hold_right", "flick"]: _kept[mv] = {"t": now, "out": -1.0}
	return fired

## the snapshots a set was struck on, relative to the finishing tick: [[dt, head, l, r, floor_y], …] (dt ≤ 0, base first)
func _steps_for(move: String, now: float) -> Array:
	var seq: Array = rec.def.sets[move].seq
	var last: Array = _snaps.back()
	var out := [[0.0, last[1], last[2], last[3], last[4]]]
	if seq.size() < 2: return out
	var win: float = rec.window_of(move) if rec.window_of(move) > 0.0 else 1.0
	var base := str(seq[0].pose); var m: String = rec.step_mode(move, seq[0])
	for i in range(_snaps.size() - 2, -1, -1):                       # the NEWEST tick that still matched the base, inside the window
		var s: Array = _snaps[i]
		if now - float(s[0]) > win: break
		var rd: Dictionary = rec.read(s[1], s[2], s[3], s[4])
		if (m != "mirrored" and rec.matches(rd, base, false)) or (m != "normal" and rec.matches(rd, base, true)):
			out.push_front([float(s[0]) - now, s[1], s[2], s[3], s[4]]); return out
	return out

## send a struck move (also the tests' entry point: steps built from the pose table)
func cast(move: String, steps: Array, airborne := false) -> void:
	var hs := Vector2(rec.H, rec.S) if rec else (calib if calib != Vector2.ZERO else Vector2(1.62, 1.42))
	stats.sent += 1; _clog({"ev": "sent", "move": move})
	if not steps.is_empty() and move in E.STRUCTURES:                   # prediction: dust where the rock will rise, this frame
		var last: Array = steps.back()
		var head: Transform3D = last[1]
		var fwd := E.yaw_fwd(head)
		PowerFx.puff(_world(), E.spawn_xz(Vector3(head.origin.x, float(last[4]), head.origin.z), fwd, move), Color(0.55, 0.4, 0.25), 1)
	if move in PREDICT_MODS and not steps.is_empty() and not _auth(): _predict_mod(move, (steps.back() as Array)[1])   # (7A)
	if move == "stomp" and not steps.is_empty(): EarthSfx.play(self, "stomp", ((steps.back() as Array)[1] as Transform3D).origin + Vector3.DOWN * 1.4)
	if move in E.MOVEMENT and not steps.is_empty() and not _auth() and CLIENT_PREDICT:   # (E4) zero ping, like RUMBLE v0.4
		_move_apply(move, E.yaw_fwd((steps.back() as Array)[1]), "predicted")
	if _auth(): _server_cast(Net.powers.my_key(), move, steps, hs.x, hs.y, airborne)
	else: _cast_up.rpc_id(1, move, steps, hs.x, hs.y, airborne)

# ---------------------------------------------------------------- the server: re-check + do the move
@rpc("any_peer", "reliable")
func _cast_up(move: String, steps: Array, h: float, s: float, airborne: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast") or move.length() > 16 or steps.size() > 4: return
	_server_cast(id, move, steps, h, s, airborne)

func _refuse(id: int, move: String, why: String) -> String:
	stats.refused += 1; _clog({"ev": "refused", "id": id, "move": move, "why": why})
	print("[earth] cast %s from %d refused: %s" % [move, id, why])
	if move in E.MOVEMENT and Net.online() and Net.is_server and Net.names.has(id): _move_refused.rpc_id(id, move, why)
	elif Net.online() and Net.is_server and Net.names.has(id): _cast_refused.rpc_id(id, move, why)   # (7A) tell the caster WHY
	if not Net.online() and Net.powers != null and id == int(Net.powers.my_key()): _note_refusal(move, why)
	return why

## server (offline: me): "" = done, else why it was refused
func _server_cast(id: int, move: String, steps: Array, h: float, s: float, airborne: bool) -> String:
	if not move in MOVES: return _refuse(id, move, "not a live earth move")
	if Net.powers and Net.powers.cast_lock(id) != "": return _refuse(id, move, Net.powers.cast_lock(id))   # (d7a-calibcast-1115)
	var have: String = Net.powers.mine() if not Net.online() else Net.powers.power_of(id)
	if have != "earth": return _refuse(id, move, "doesn't have earth")
	if not (is_finite(h) and is_finite(s)) or h < 1.0 or h > 2.3 or s < 0.8 or s > 2.6: return _refuse(id, move, "bad calibration")
	if _srec == null: _srec = Rec.new(); _srec.dwell_on = false     # (tf7c) one snapshot per step: the client already ran the dwell
	var set_def: Dictionary = _srec.def.sets.get(move, {})
	var seq: Array = set_def.get("seq", [])
	if steps.size() != seq.size(): return _refuse(id, move, "wrong step count")
	var win: float = _srec.window_of(move)
	var prev_dt := -INF
	for st in steps:
		if not (st is Array) or (st as Array).size() != 5: return _refuse(id, move, "bad numbers")
		if typeof(st[0]) != TYPE_FLOAT or typeof(st[1]) != TYPE_TRANSFORM3D or typeof(st[2]) != TYPE_TRANSFORM3D \
				or typeof(st[3]) != TYPE_TRANSFORM3D or typeof(st[4]) != TYPE_FLOAT: return _refuse(id, move, "bad numbers")
		var dt: float = st[0]
		if not is_finite(dt) or dt > 0.0 or dt < -(win + 0.05) or dt <= prev_dt: return _refuse(id, move, "bad timing")
		prev_dt = dt
		for k in [1, 2, 3]:
			var x: Transform3D = st[k]
			if not (x.origin.is_finite() and x.basis.x.is_finite() and x.basis.y.is_finite() and x.basis.z.is_finite()):
				return _refuse(id, move, "bad numbers")
		if not is_finite(float(st[4])): return _refuse(id, move, "bad numbers")
		var hd: Vector3 = (st[1] as Transform3D).origin
		if hd.distance_to((st[2] as Transform3D).origin) > HAND_REACH or hd.distance_to((st[3] as Transform3D).origin) > HAND_REACH:
			return _refuse(id, move, "hands out of reach")
		if hd.y - float(st[4]) < 0.5 or hd.y - float(st[4]) > 2.6: return _refuse(id, move, "head not over its floor")
	var last: Array = steps.back()
	var head: Transform3D = last[1]
	if Net.online():
		var srv_head: Vector3 = Net._remote_head(id)
		if not srv_head.is_finite(): return _refuse(id, move, "no pose yet")
		if srv_head.distance_to(head.origin) > HEAD_SLACK: return _refuse(id, move, "not where you are (%.1f m)" % srv_head.distance_to(head.origin))
	var now := _now()
	var k := "%d:%s" % [id, move]
	if now - float(_last.get(k, -1e9)) < float(set_def.get("cooldown_s", 0.0)) * COOL_FRAC: return _refuse(id, move, "cooldown")
	# THE SAME RECOGNIZER: a fresh state, the player's calibration, the snapshots at their relative times
	_srec.reset(); _srec.calibrate(h, s)
	var fired: Array = []
	for st in steps:
		fired = _srec.tick(100.0 + float(st[0]), st[1], st[2], st[3], float(st[4]))
	if fired.is_empty() or str(fired[0].move) != move:
		return _refuse(id, move, "pose re-check failed (%s)" % ("nothing fired" if fired.is_empty() else "fired " + str(fired[0].move)))
	var fwd := E.yaw_fwd(head)
	var feet := Vector3(head.origin.x, float(last[4]), head.origin.z)
	if bool(set_def.get("grounded_only", false)) and _ground_y(feet + Vector3.UP * 0.3, feet.y - E.GROUNDED_FEET_SLACK) == INF:
		return _refuse(id, move, "not on the ground")
	var why := ""
	_look = {"eye": head.origin, "dir": -head.basis.z}                 # (7A) LOOK targeting for this cast's modifier
	if move == "straight": why = _straight(id, feet, fwd, airborne)
	elif move in E.MOVEMENT: why = _move(id, move, feet, fwd, airborne)
	elif move in E.MODIFIERS: why = _modify(id, move, feet, fwd)
	else: why = _spawn(id, move, feet, fwd)
	_look = {}
	if why != "": return _refuse(id, move, why)
	_last[k] = now
	stats.accepted += 1; _clog({"ev": "accepted", "id": id, "move": move})
	return ""

## the highest ground under p down to min_y (WORLD statics + rocks; never a player) — INF if none
func _ground_y(p: Vector3, min_y: float, mask := Layers.WORLD | ROCK) -> float:
	if not is_inside_tree(): return INF
	var space := get_viewport().world_3d.direct_space_state
	var ex: Array[RID] = []
	for _i in 4:
		var q := PhysicsRayQueryParameters3D.create(p, Vector3(p.x, min_y, p.z), mask)
		q.exclude = ex
		var r := space.intersect_ray(q)
		if r.is_empty(): return INF
		if PG._player_part(r.collider): ex.append(r.rid); continue
		return (r.position as Vector3).y
	return INF

func _new_rid() -> int:
	_rid += 1; return _rid

## (DK-D8-14) is any player (the server's heads, + my own body offline / tests) inside this rock? / is MY body inside a look?
func _anyone_inside(r: Dictionary, heads: Dictionary) -> bool:
	var xf: Transform3D = (r.body as Node3D).global_transform
	for id in heads:
		if E.player_inside(str(r.kind), xf, heads[id]): return true
	return _me_inside(xf, str(r.kind)) if not Net.online() else false
func _me_inside(xf: Transform3D, kind: String) -> bool:
	var b := _my_body()
	if not (b is Node3D): return false
	return E.player_inside(kind, xf, (b as Node3D).global_position + Vector3.UP * (E.PLAYER_TALL + 0.2))

## the server body's layers: online the CLIENT looks are what bodies/hands touch; offline the body IS the look
func _rock_layers() -> int:
	var l := ROCK if Net.online() else ROCK | Layers.BODY_BLOCK          # (E5) offline the body IS the look: stand on it
	if SOLID_TO_HANDS and not Net.online(): l |= ROCK_HANDS              # (7A) offline: hands stop at it + push it (real mass)
	return l

## a server rock body (frozen until placed)
func _make_body(kind: String) -> RigidBody3D:
	var sp := E.spec(kind)
	var b := RigidBody3D.new(); b.name = "Rock_%s" % kind
	b.mass = float(sp.mass); b.physics_material_override = _mat
	b.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; b.angular_damp = E.ANG_DAMP
	b.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; b.linear_damp = 0.0
	b.continuous_cd = true; b.max_contacts_reported = 6   # (int6c, boot_clean C6) NO contact_monitor: Jolt reports with max_contacts_reported > 0; _landed/_hit read the direct state (impacts.gd bootspam-1104)
	b.collision_layer = _rock_layers()
	b.collision_mask = ROCK_MASK
	b.freeze = true; b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	b.set_meta("earth_rock", kind)
	var cs := CollisionShape3D.new(); cs.shape = _shape(kind); b.add_child(cs)
	if not _headless: b.add_child(_mesh(kind))
	return b

static func _shape(kind: String) -> Shape3D:
	var sp := E.spec(kind)
	match str(sp.shape):
		"cyl":
			var c := CylinderShape3D.new(); c.radius = float(sp.radius); c.height = float(sp.height); return c
		"sphere":
			var s := SphereShape3D.new(); s.radius = float(sp.radius); return s
		"frustum":                                                       # (fb8b DK-D8-14) a fixed analytic convex (24 points, not a mesh
			return _frustum_shape(kind)                                  # hull): it CIRCUMSCRIBES the look's rings ⇒ the look is inside
	var bx := BoxShape3D.new(); bx.size = sp.size; return bx

const FRUSTUM_SIDES := 12
static var _frustum_shapes := {}
static func _frustum_shape(kind: String) -> ConvexPolygonShape3D:
	if _frustum_shapes.has(kind): return _frustum_shapes[kind]
	var sp := E.spec(kind)
	var hh := float(sp.height) * 0.5; var k := 1.0 / cos(PI / float(FRUSTUM_SIDES))
	var pts := PackedVector3Array()
	for i in FRUSTUM_SIDES:
		var a := TAU * float(i) / float(FRUSTUM_SIDES)
		pts.append(Vector3(cos(a), 0.0, sin(a)) * float(sp.radius) * k + Vector3.DOWN * hh)
		pts.append(Vector3(cos(a), 0.0, sin(a)) * float(sp.top_radius) * k + Vector3.UP * hh)
	var c := ConvexPolygonShape3D.new(); c.points = pts
	_frustum_shapes[kind] = c
	return c

static func _mesh(kind: String, seed := -1, plain := false) -> MeshInstance3D:
	var sp := E.spec(kind)
	var mi := MeshInstance3D.new(); mi.name = "Look"
	var prim: PrimitiveMesh
	match str(sp.shape):
		"cyl":
			var c := CylinderMesh.new(); c.top_radius = float(sp.radius); c.bottom_radius = float(sp.radius) * 0.92; c.height = float(sp.height)
			c.radial_segments = 18; c.rings = 2; prim = c
		"sphere":
			var s := SphereMesh.new(); s.radius = float(sp.radius); s.height = float(sp.radius) * 2.0; s.radial_segments = 20; s.rings = 10; prim = s
		"frustum":                                                       # (fb8b DK-D8-14) the cut-off cone: a rocky trapezoid pillar
			var f := CylinderMesh.new(); f.bottom_radius = float(sp.radius); f.top_radius = float(sp.top_radius); f.height = float(sp.height)
			f.radial_segments = FRUSTUM_SIDES; f.rings = maxi(3, int(float(sp.height) * 3.0)); prim = f
		_:
			var bx := BoxMesh.new(); bx.size = sp.size
			bx.subdivide_width = 3; bx.subdivide_height = maxi(3, int((sp.size as Vector3).y * 3.0))
			bx.subdivide_depth = maxi(3, int((sp.size as Vector3).z * 8.0)); prim = bx    # (fb8b) a long board needs rows to taper
	mi.mesh = chipped(prim, seed if seed >= 0 else randi() % 100000, CHIP_DEPTH.get(kind, 0.045), SOIL_KINDS.has(kind), float(sp.get("taper", 0.0)))
	if kind == "statue" and not plain:                                   # (statues8d-1121, Zeke 21:37 "looks like a pillar") the
		mi.mesh = MasterStatue.mesh(maxi(seed, 0), chipped, _inside_prim, prim)   # temple MASTER carved in stone, inside the same collider
	mi.material_override = rock_mat()
	return mi

## (7A) REAL ROCK LOOK (Zeke 21:37 "a pillar is literally just a bland slab, no texture"): the primitive is CHIPPED — every
## vertex pushed INWARD (never out: the collider stays the primitive, no hand ever sinks into a visible bump) by a seeded 3-D
## noise along the direction from the centre (shared positions move together ⇒ no cracks at the box seams), plus flat facets;
## a stone material: the Poly Haven / ambientCG CC0 scans already in the project (textures/monastery: diff + normal + rough),
## TRIPLANAR (no UV stretch on the chipped faces), tinted brown-grey.
const SOIL_KINDS := ["disc", "pillar", "cube", "wall", "launch", "board", "statue", "slab", "block", "column", "rampart"]   ## (lk7a) torn out of the ground ⇒ a dirt-stained foot
## (lk7a, Zeke 11-16 "look more like rocks") ×1.5 deeper: at 3–8 cm the chips didn't break a primitive's silhouette (Blender proxy
## still, scratch_lk7a). Still INWARD-only (G6): the visible face sits on average ~half this inside the collider a hand stops at.
const CHIP_DEPTH := {"disc": 0.045, "ball": 0.075, "pillar": 0.09, "cube": 0.12, "wall": 0.12, "launch": 0.09, "piece": 0.05, "board": 0.035, "statue": 0.12,
	"boulder": 0.11, "slab": 0.08, "block": 0.14, "column": 0.1, "rampart": 0.13}   ## (temple9) the native rocks
## (tf7b-1116) p clamped into the primitive's solid (cylinder: height + radius, sphere: radius, else its AABB)
static func _inside_prim(prim: PrimitiveMesh, p: Vector3) -> Vector3:
	if prim is CylinderMesh:
		var c := prim as CylinderMesh
		var hh := c.height * 0.5
		var q := Vector3(p.x, clampf(p.y, -hh, hh), p.z)
		var r := lerpf(c.bottom_radius, c.top_radius, clampf(q.y / maxf(c.height, 1e-4) + 0.5, 0.0, 1.0))   # (fb8b) a FRUSTUM's radius here
		var xz := Vector2(q.x, q.z)
		if xz.length() > r: xz = xz.normalized() * r; q.x = xz.x; q.z = xz.y
		return q
	if prim is SphereMesh:
		var rs := (prim as SphereMesh).radius
		return p.normalized() * rs if p.length() > rs else p
	var bb := prim.get_aabb()
	return p.clamp(bb.position, bb.end)
static func chipped(prim: PrimitiveMesh, seed: int, depth: float, soil := false, taper := 0.0) -> ArrayMesh:
	var arr := prim.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n := FastNoiseLite.new(); n.seed = seed; n.frequency = 2.2; n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var n2 := FastNoiseLite.new(); n2.seed = seed + 17; n2.frequency = 5.0
	var cav := PackedFloat32Array(); cav.resize(v.size())
	var y0 := INF; var y1 := -INF
	for i in v.size():
		var p := v[i]
		var dir := p.normalized() if p.length() > 1e-4 else Vector3.UP
		var k := clampf(0.5 + 0.5 * n.get_noise_3dv(p), 0.0, 1.0) * 0.75 + clampf(0.5 + 0.5 * n2.get_noise_3dv(p), 0.0, 1.0) * 0.25
		v[i] = p - dir * depth * k
		cav[i] = k
	# (lk7a) FRACTURE FACETS: a few seeded flat cuts knock off caps of the shape (a corner, an edge, a rim) — a broken-rock
	# silhouette instead of a box/can with dents. Each cut projects the points beyond its plane back ONTO it (straight back
	# along −n ⇒ still inside the primitive: the collider rule above holds, guard G6/R5). Fresh fracture faces read lighter.
	var rng := RandomNumberGenerator.new(); rng.seed = seed * 92821 + 7
	var ncut := 3 + (absi(seed) % 3)
	for c in ncut:
		# a GROUNDED rock (soil) is never cut from below (its base would lift off the floor) nor flat from above (a disc you
		# ride would look thinner than the collider you stand on): its cuts stay within ~30° of horizontal ⇒ corner/rim chamfers
		var ny := rng.randf_range(-0.25, 0.5) if soil else rng.randf_range(-0.8, 1.0)
		var nrm := Vector3(rng.randf_range(-1, 1), ny, rng.randf_range(-1, 1)).normalized()
		var far := -INF
		for p in v: far = maxf(far, p.dot(nrm))
		var cut := depth * rng.randf_range(0.8, 1.6)
		var plane_d := far - cut
		for i in v.size():
			var dd := v[i].dot(nrm) - plane_d
			if dd > 0.0: v[i] -= nrm * dd; cav[i] = 0.0
	# (tf7b-1116) a cut's −n projection is NOT always inside the primitive: on a THIN shape (the Disc) a steep cut normal moves
	# rim points along −n out through the flat cap (earth_7a_unit G6: 60 Disc vertices outside its collider). Clamp every
	# vertex back INTO the primitive — the visible rock never sticks out past what a hand collides with.
	if taper > 0.0:                                                      # (fb8b DK-D8-10) a SURFBOARD outline: x pulled in toward the
		var hz := maxf(prim.get_aabb().size.z * 0.5, 1e-3)                # nose + tail (INWARD only — still inside the box collider)
		for i in v.size():
			var kz := clampf(absf(v[i].z) / hz, 0.0, 1.0)
			v[i].x *= 1.0 - taper * kz * kz
	for i in v.size(): v[i] = _inside_prim(prim, v[i])
	for i in v.size():
		y0 = minf(y0, v[i].y); y1 = maxf(y1, v[i].y)
	# (lk7a look pass) vertex COLOUR for scripts/rock.gdshader: R = cavity (how deep this point was chipped in), G = a per-rock
	# tint seed, B = 0..1 height (soil band at the bottom of a grounded rock; 1 everywhere = no soil)
	var tint_g := fposmod(float(seed) * 0.618034, 1.0)
	var hy := maxf(y1 - y0, 1e-4)
	var cols := PackedColorArray(); cols.resize(v.size())
	for i in v.size():
		cols[i] = Color(clampf((cav[i] - 0.25) / 0.6, 0.0, 1.0), tint_g, (v[i].y - y0) / hy if soil else 1.0, 1.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)                                              # FLAT facets (the default group 0 would smooth them away)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		for i in v.size(): st.set_color(cols[i]); st.add_vertex(v[i])
	else:
		for i in idx: st.set_color(cols[i]); st.add_vertex(v[i])         # de-indexed: every triangle gets its own FLAT normal
	st.generate_normals()
	return st.commit()

## (lk7a look pass, Zeke 11-16 01:0x "the earth rocks look better — they look more like rocks") the ROCK SHADER: Poly Haven
## CC0 scans Rock Face 03 (albedo/normal/ARM) + Rock 05 (large-scale variation), OBJECT-space triplanar (sticks to a moving
## rock), cavity + per-rock tint + soil band from chipped()'s vertex colours. ONE shared material (one pipeline, compiled
## under the loading cover by the earth FxWarm). Falls back to the old StandardMaterial3D only if a texture is missing.
const ROCK_SHADER := "res://scripts/rock.gdshader"
const ROCK_TEX := {"rock_albedo": "res://textures/rock_earth/diff.jpg", "rock_normal": "res://textures/rock_earth/nor.jpg",
	"rock_arm": "res://textures/rock_earth/arm.jpg", "macro_albedo": "res://textures/rock_earth2/diff.jpg"}
static var _rock_m: Material = null
static var _rock_m2: Material = null
## (fb8b DK-D8-12) the rock material drawn from BOTH sides (a broken shell piece seen from inside is rock, never a hole)
static func rock_mat_two_sided() -> Material:
	if _rock_m2 == null:
		var m := rock_mat()
		if m is ShaderMaterial:
			var sh := Shader.new(); sh.code = ((m as ShaderMaterial).shader.code).replace("cull_back", "cull_disabled")
			var sm := (m as ShaderMaterial).duplicate() as ShaderMaterial; sm.shader = sh
			_rock_m2 = sm
		else:
			var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D; d.cull_mode = BaseMaterial3D.CULL_DISABLED
			_rock_m2 = d
	return _rock_m2
static func rock_mat() -> Material:
	if _rock_m == null:
		var ok := ResourceLoader.exists(ROCK_SHADER)
		for k in ROCK_TEX: ok = ok and ResourceLoader.exists(ROCK_TEX[k])
		if ok:
			var sm := ShaderMaterial.new(); sm.shader = load(ROCK_SHADER)
			for k in ROCK_TEX: sm.set_shader_parameter(k, load(ROCK_TEX[k]))
			_rock_m = sm
		else:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.62, 0.52, 0.42); m.roughness = 0.95
			m.uv1_triplanar = true; m.uv1_scale = Vector3(1.6, 1.6, 1.6); m.uv1_triplanar_sharpness = 2.0
			_rock_m = m
	return _rock_m

## (7A) BREAK PIECES (Zeke 21:37 "CRACK like our GLASS breakables: pre-baked fracture … for all of the earth rocks"; 22:15 "it just
## DISAPPEARS and turns into this ball"): FRACTURE_N chipped chunks, the cut is seeded by the rock id (the SAME split on every
## client — prebaked, not random per peer), each a real little rigid body (collides with the world + rocks, not with players or
## hands), flung out from the break point + the rock's own velocity; they SIT ~5 s, then sink into the ground and free. Visual
## only (never on the dedicated server; never in headless) — the server's gameplay is the break EVENT.
func _pieces(kind: String, rid: int, at: Vector3, basis: Basis, v: Vector3) -> void:
	if _headless or not E.ROCKS.has(kind): return                        # (fb8b DK-D8-14) the jump pillar breaks like any rock
	if PRECUT and _pieces_precut(kind, rid, at, basis, v): return         # (rk7a) the glass system's real Voronoi pre-cut
	var rng := RandomNumberGenerator.new(); rng.seed = rid * 7919 + 13
	var hh := E.half_h(kind); var hr := E.horiz_r(kind)
	var vol := 8.0 * hh * hr * hr
	var size := clampf(pow(vol / float(E.FRACTURE_N), 1.0 / 3.0), 0.12, 0.6)
	for i in E.FRACTURE_N:
		var off := Vector3(rng.randf_range(-1, 1) * hr * 0.6, rng.randf_range(-1, 1) * hh * 0.7, rng.randf_range(-1, 1) * hr * 0.6)
		var pc := RigidBody3D.new(); pc.name = "RockPiece"
		pc.mass = maxf(E.mass(kind) / float(E.FRACTURE_N), 5.0)
		pc.collision_layer = 0; pc.collision_mask = Layers.WORLD | ROCK
		var bm := BoxMesh.new(); bm.size = Vector3(size * rng.randf_range(0.7, 1.3), size * rng.randf_range(0.6, 1.1), size * rng.randf_range(0.7, 1.3))
		bm.subdivide_width = 1; bm.subdivide_height = 1; bm.subdivide_depth = 1
		var mi := MeshInstance3D.new(); mi.name = "Look"; mi.mesh = chipped(bm, rid * 31 + i, size * 0.25); mi.material_override = rock_mat()
		pc.add_child(mi)
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = bm.size * 0.85; cs.shape = bs; pc.add_child(cs)
		_world().add_child(pc)
		pc.global_transform = Transform3D(basis * Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)), at + basis * off)
		pc.linear_velocity = PhysSafe.vel(v * 0.5 + (basis * off).normalized() * rng.randf_range(1.5, 3.5) + Vector3.UP * rng.randf_range(0.5, 2.0), "earth_casts.gd:_pieces")
		pc.angular_velocity = PhysSafe.vel(Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)), "earth_casts.gd:_pieces")
		var tw := pc.create_tween()
		tw.tween_interval(E.PIECE_SIT_S)
		tw.tween_callback(func(): if is_instance_valid(pc): pc.freeze = true; pc.collision_mask = 0)
		tw.tween_property(pc, "position:y", pc.position.y - size * 2.0 - 0.3, E.PIECE_SINK_S).as_relative().from_current()
		tw.tween_callback(pc.queue_free)

## a player's body never collides with a rock (hits are events): exceptions with every remote avatar capsule on the server
func _except_players(b: RigidBody3D) -> void:
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra != null and is_instance_valid(ra) and ra.get("_body") is PhysicsBody3D: b.add_collision_exception_with(ra._body)
		if ra != null and is_instance_valid(ra) and ra.get("hand_bodies") is Array:
			for hb in ra.hand_bodies: if hb is PhysicsBody3D: b.add_collision_exception_with(hb)

## spawn a Disc / Pillar for player id. "" = spawned, else why not.
func _spawn(id: int, kind: String, feet: Vector3, fwd: Vector3) -> String:
	var xz := E.spawn_xz(feet, fwd, kind)
	var on := _stack_ground(kind, xz, feet)                          # (rk7a) RUMBLE stacking: WHERE it goes (floor / a rock top)
	var gy: float = on.y
	if gy == INF: return "no ground there"
	if on.has("on"): xz = on.xz
	var xf := E.rest_xf(kind, xz, gy, fwd)
	if not bool(E.spec(kind).grounded): xf.origin.y += 0.01            # (1 cm clear of the floor: an ungrounded spawn)
	var b := _make_body(kind)
	_world().add_child(b); b.global_transform = xf
	_except_players(b)
	var carry: Array = _stack_candidates(kind, xf) if bool(E.spec(kind).grounded) else []   # (7A) rocks on top ride up with it
	for crid in carry: b.add_collision_exception_with(rocks[crid].body)
	var hit := PG.overlaps(b, xf)
	if not hit.is_empty():
		var t = PG.nearest_clear(b, xf, E.STEP_MAX_R)
		if t == null:
			b.queue_free()
			return "blocked by %s" % str(hit[0].name)
		_clog({"ev": "stepped", "kind": kind, "from": xf.origin, "to": (t as Transform3D).origin, "by": str(hit[0].name)})
		print("[earth] %s spawn inside %s at %s — stepped %.2f m" % [kind, hit[0].name, xf.origin, (t.origin - xf.origin).length()])
		stats.stepped += 1; xf = t; b.global_transform = xf
	_cap(id, kind)
	var rid := _new_rid(); var now := _now()
	var r := {"rid": rid, "kind": kind, "owner": id, "body": b, "st": St.FREE, "t0": now, "from": xf, "at0": xf.origin,
		"push_t": -1.0, "fwd": fwd, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now}
	if not carry.is_empty():
		for crid in carry:                                               # RUMBLE: UnGroundedOverlappingGroundedStructures=1 on every
			var cq: Dictionary = rocks[crid]                             # SpawnStructure*Modifier — what the riser overlaps is FREED
			if _grounded(cq) and int(cq.st) != St.SUMMONING: _free(cq)   # (then our kinematic carry stands in for RUMBLE's joint push)
		r.carry = carry
		_clog({"ev": "stack", "rid": rid, "kind": kind, "carries": carry})
		print("[earth] STACK: %s %d rises under %s" % [kind, rid, carry])
	if bool(E.spec(kind).grounded):                                  # rises from under the floor (kinematic), then STABLE
		r.st = St.SUMMONING
		var below := xf; below.origin.y -= E.half_h(kind) * 2.0 + 0.02
		r.from = below; r.to = xf; b.global_transform = below
	else:                                                            # Disc / Ball: free, up Δv now (5.5 / 6.3); the Disc's forward
		b.freeze = false                                             # Δv 14 comes 0.15 s later, the Ball gets none (you hit it)
		b.linear_velocity = PhysSafe.vel(Vector3.UP * float(E.UP_DV.get(kind, 0.0)), "earth_casts.gd:_spawn")
		if kind == "disc": r.push_t = now + E.DISC_WAIT_S
	rocks[rid] = r
	b.set_meta("earth_rid", rid)
	stats.spawned += 1
	if not Net.online() and not _prewarm_started: prewarm_precut()            # (rk7a) offline: the body is the look
	if not Net.online(): EarthSfx.play(self, "rise_big" if kind == "wall" or kind == "cube" else ("rise" if bool(E.spec(kind).grounded) else "throw"), xf.origin)
	if on.has("on"):
		r.stacked_on = int(on.on)
		_clog({"ev": "stack_on", "rid": rid, "kind": kind, "on": int(on.on), "on_kind": str(on.on_kind)})
		print("[earth] STACK: %s %d spawned ON %s %d" % [kind, rid, on.on_kind, on.on])
	_clog({"ev": "spawned", "rid": rid, "kind": kind, "owner": id, "at": xf.origin, "mass": b.mass})
	print("[earth] SPAWN %d %s by %d at %s mass %.0f" % [rid, kind, id, xf.origin, b.mass])
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_new.rpc_id(p, rid, kind, id, b.global_transform, int(r.st))
	return ""

## pools: over a type's pool or the caster's own cap the OLDEST goes (RE §2.1 pools; per-player cap = LUMEN guard)
func _cap(id: int, kind: String) -> void:
	var mine_ := rocks.values().filter(func(r): return int(r.owner) == id and str(r.kind) != "launch" and not r.has("world"))
	if mine_.size() >= E.PER_PLAYER_MAX:
		mine_.sort_custom(func(a, b): return float(a.born) < float(b.born)); _end(int(mine_[0].rid), "cap")
	var same := rocks.values().filter(func(r): return str(r.kind) == kind and not r.has("world"))
	if same.size() >= int(E.spec(kind).pool):
		same.sort_custom(func(a, b): return float(a.born) < float(b.born)); _end(int(same[0].rid), "pool")

## Straight: PieCastFront picks the rock; grounded (STABLE / railed) ⇒ a rail slide 2300/m, free ⇒ 1800/m horizontal
func _straight(id: int, feet: Vector3, fwd: Vector3, airborne: bool) -> String:
	var rid := _pick(feet, fwd, _targets(false, id))                     # (rocklook-1122) THE ROCK RULE — the rock I LOOK at; no
	if rid < 0: return _no_target(rid)                                     #   "my just-spawned rock first" (own_fresh removed, Zeke 17:4x)
	var r: Dictionary = rocks[rid]
	_touch(r)
	var b: RigidBody3D = r.body
	var now := _now()
	var lst: Dictionary = r.get("lst", {})
	if not lst.is_empty() and int(lst.by) != id and E.is_double_straight(float(lst.t), lst.dir, now, fwd):
		_explode(rid, [int(lst.by), id])                                # the two-player CLAP: opposite Straights inside 0.2 s
		return ""
	r.lst = {"t": now, "dir": fwd, "by": id}
	var grounded := _grounded(r)
	var res := E.straight(str(r.kind), grounded, fwd, airborne)
	if r.has("world"): res.dv = (res.dv as Vector3) * _world_mass_k(r)       # (rk7a) a RAW impulse: the real stone's own mass
	_combo_launch(r, id, res.dv, "straight")                                # (rk7a) hold → SHOOT: the hold lets it go
	if grounded:
		r.st = St.RAIL; r.rail_dir = fwd; r.rail_t = _now()
		b.freeze = false
		b.axis_lock_linear_y = true; b.axis_lock_angular_x = true; b.axis_lock_angular_y = true; b.axis_lock_angular_z = true
		var v := b.linear_velocity; v.y = 0.0
		b.linear_velocity = PhysSafe.vel(v + (res.dv as Vector3), "earth_casts.gd:_straight")
	else:
		b.linear_velocity += PhysSafe.vel(res.dv as Vector3, "earth_casts.gd:_straight")
	if not (r.get("riders", {}) as Dictionary).is_empty(): b.linear_velocity = PhysSafe.vel(E.ride_cap(b.linear_velocity), "earth_casts.gd:_straight")   # (E5) ridden: capped NOW
	_clog({"ev": "straight", "rid": rid, "kind": r.kind, "grounded": grounded, "dv": (res.dv as Vector3).length(), "v": b.linear_velocity})
	print("[earth] STRAIGHT %d %s %s Δv %.2f → v %.2f" % [rid, r.kind, "grounded(rail)" if grounded else "free", (res.dv as Vector3).length(), b.linear_velocity.length()])
	if E.RIDE_STRAIGHT_RECOIL or not (r.get("riders", {}) as Dictionary).has(id): _recoil(id, res.recoil)
	else: _clog({"ev": "surf", "rid": rid, "by": id, "kind": r.kind})       # (E5) you Straight the rock you stand on: you go WITH it
	if Net.online(): _push_now(r)
	return ""

## (rocklook-1122, DK-8D-3) powers8d's own_fresh ("a Straight sends the caster's OWN freshly spawned rock instead of someone else's
## wall") is GONE: Zeke 11-22 17:4x — "it's the rock that you look at is the one that you do things with … Nothing changes the
## rules saying prefer the one just spawned." His 20:44 straight hit the wall because the wall was the rock in his look cone; the
## way to hit your ball is to LOOK at it (the outline shows which rock you look at). See earth_power.look_target.

## (rocklook-1122) THE candidate list every rock pick reads — the server's cast pick, the caster's prediction and the look outline:
## every live rock (mine, other players', the world's — no owner / kind / age filter) + the world's stones under pseudo rids ≤
## WCAND_BASE (kept in _wcand until the pick adopts one). Server / offline: the bodies; a client: the rocks as it draws them.
## A move's own restriction (Stomp / Parry: free rocks only) is NOT a filter here — see _pick(ok).
func look_cands(caster := -999999) -> Array:
	var cand: Array = []
	for rid in rocks:
		var r: Dictionary = rocks[rid]
		if r.has("sink"): continue               # (7A) sinking = gone already; (fb8b DK-D8-14) the jump pillar IS a target now
		var n = r.get("body") if is_instance_valid(r.get("body")) else r.get("look")
		if not is_instance_valid(n): continue
		cand.append({"rid": rid, "pos": (n as Node3D).global_position, "spawning": int(r.get("st", St.FREE)) == St.SUMMONING, "kind": str(r.kind),
			"under": (r.get("riders", {}) as Dictionary).has(caster)})     # (E5) the rock I stand on: always my target
	_wcand.clear()
	for p in _world_stones():                                            # (rk7a) the world's own stones (the boulder …): candidates
		var pseudo := WCAND_BASE - _wcand.size()                           # under a pseudo rid until a cast picks one (_pick adopts it)
		_wcand[pseudo] = p
		cand.append({"rid": pseudo, "pos": (p as Node3D).global_position, "spawning": false, "kind": world_kind(p), "under": false})
	return cand
func _targets(_stomp: bool, caster := -999999) -> Array: return look_cands(caster)

## (7A → rocklook-1122) the rock this cast acts on = earth_power.look_target over look_cands (THE ROCK RULE): the rock under my
## feet, else the rock I LOOK at (any rock), else — nothing in the look cone — RUMBLE's PieCastFront. `ok` = the move's own
## restriction (Stomp / Parry take free rocks only): the LOOKED-AT rock failing it ⇒ LOOK_WRONG (the move does nothing — it never
## moves on to another rock); in the PieCastFront fallback it filters, as RUMBLE's PieCastFront-Stomp does.
const LOOK_WRONG := -4
func _pick(feet: Vector3, fwd: Vector3, cand: Array, ok := Callable()) -> int:
	var rid := -1
	if not _look.is_empty():
		rid = E.look_target(_look.eye, _look.dir, feet, fwd, cand, false)
	if rid >= 0 or rid <= WCAND_BASE:
		if ok.is_valid() and not _cand_ok(rid, ok): rid = LOOK_WRONG
	elif rid == -1:
		var pie := cand if not ok.is_valid() else cand.filter(func(c): return _cand_ok(int(c.rid), ok))
		rid = E.pick_target(feet, fwd, pie)
	if rid <= WCAND_BASE: rid = _adopt(_wcand[rid]) if _wcand.has(rid) else -1   # (rk7a) a world stone: it joins the rock table
	_wcand.clear()
	if rid >= 0: _clog({"ev": "picked", "rid": rid, "looked": not _look.is_empty()})
	return rid
func _cand_ok(rid: int, ok: Callable) -> bool: return rid <= WCAND_BASE or (rocks.has(rid) and bool(ok.call(rocks[rid])))
## why a pick found nothing (the cast's refusal)
static func _no_target(rid: int) -> String:
	if rid == E.LOOK_RISING: return "no target (the rock you look at is still rising)"
	if rid == LOOK_WRONG: return "no target (the rock you look at can't take this move)"
	return "no target"

## (7A) a rock being USED stays alive (lifetime). (DK-D8-7) every use RESTARTS its full timer: touch_t = now.
func _touch(r: Dictionary) -> void:
	if r.has("station"): r.erase("station"); r.born = _now(); r.life = E.LIFE_S   # a practice rock once used: the normal timer
	r.touch_t = _now()
	if r.has("world"): r.keep = maxf(float(r.get("keep", 0.0)), _now() + E.MOD_KEEP_S)   # a world stone: earth lets go later

func _grounded(r: Dictionary) -> bool: return int(r.st) == St.STABLE or int(r.st) == St.RAIL or int(r.st) == St.SUMMONING

## a grounded / railed rock becomes a FREE rigid body (Kick, Uppercut, an explosion)
func _free(r: Dictionary) -> void:
	var b: RigidBody3D = r.body
	for side in (r.get("holds", {}) as Dictionary).keys():                # (E3) DetachIfGroundedStructureUnGrounds
		if bool(r.holds[side].grounded): _hold_end(r, side, "un-grounded")
	b.axis_lock_linear_y = false; b.axis_lock_angular_x = false; b.axis_lock_angular_y = false; b.axis_lock_angular_z = false
	b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; b.freeze = false
	if int(r.st) == St.STABLE: b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO
	r.st = St.FREE; r.stomp = false

## Kick / Uppercut / Stomp on the rock PieCastFront picks (RE §2.3). "" = done.
func _modify(id: int, move: String, feet: Vector3, fwd: Vector3) -> String:
	if move in E3_MOVES: return _modify3(id, move, feet, fwd)
	var rid := _pick(feet, fwd, look_cands(id), (func(r): return not _grounded(r)) if move == "stomp" else Callable())
	if rid < 0: return _no_target(rid)
	var r: Dictionary = rocks[rid]
	_touch(r)
	var b: RigidBody3D = r.body
	var grounded := _grounded(r)
	_unfreeze_hitstop(r)
	match move:
		"kick":                                                     # FREE + a fixed Δv up (6 Disc/Ball, 5 the rest)
			_combo_launch(r, id, E.kick_dv(str(r.kind)), "kick")
			_free(r)
			b.linear_velocity += PhysSafe.vel(E.kick_dv(str(r.kind)), "earth_casts.gd:_modify")
		"uppercut":                                                 # FREE + raw impulse up+forward; grounded also topples
			var u: Dictionary = E.uppercut(str(r.kind), grounded, fwd)
			if r.has("world"): u.dv = (u.dv as Vector3) * _world_mass_k(r)    # (rk7a) raw impulse on a world stone: its real mass
			_combo_launch(r, id, u.dv, "uppercut")
			_free(r)
			b.linear_velocity += PhysSafe.vel(u.dv as Vector3, "earth_casts.gd:_modify")
			b.angular_velocity += PhysSafe.vel(_ang_dv(str(r.kind), b.global_basis, u.ang), "earth_casts.gd:_modify")
		"stomp":                                                    # free only: velocity := 5 m/s down, upright, lands ⇒ STABLE
			_drop_mods(r, "stomped")                                    # (E3) a Stomp breaks Hold / Flick / Parry [inf: at the stomp]
			b.linear_velocity = PhysSafe.vel(E.stomp_v(), "earth_casts.gd:_modify"); b.angular_velocity = Vector3.ZERO
			b.global_basis = _upright(b.global_basis)
			r.stomp = true; r.push_t = -1.0
	_clog({"ev": move, "rid": rid, "kind": r.kind, "grounded": grounded, "v": b.linear_velocity, "w": b.angular_velocity, "by": id})
	print("[earth] %s %d %s %s → v %s |%.2f|" % [move.to_upper(), rid, r.kind, "grounded" if grounded else "free", b.linear_velocity, b.linear_velocity.length()])
	if Net.online(): _push_now(r)
	return ""

## an angular IMPULSE L (world) ⇒ Δω for this rock's primitive shape (I⁻¹ L in the body frame; analytic inertia)
static func _ang_dv(kind: String, basis: Basis, L: Vector3) -> Vector3:
	if L == Vector3.ZERO: return Vector3.ZERO
	var i := E.inertia_diag(kind)
	var bo := basis.orthonormalized()
	var ll := bo.transposed() * L
	return bo * Vector3(ll.x / i.x, ll.y / i.y, ll.z / i.z)

static func _upright(b: Basis) -> Basis:
	var f := -b.z; f.y = 0.0
	if f.length() < 1e-3: f = b.x.cross(Vector3.UP); f.y = 0.0
	return Basis.looking_at(f.normalized() if f.length() > 1e-4 else Vector3.FORWARD, Vector3.UP)

## the Double-Straight result (RE §2.3 Explode r 3 / 1000): the rock bursts; rocks in 3 m get Δv 1000/m with falloff (grounded
## ones are freed); players in 3 m get knockback only
func _explode(rid: int, by: Array) -> void:
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return
	var c := (r.body as Node3D).global_position
	_end(rid, "exploded")
	_blast(c, by, rid, str(r.kind))

## the r 3 m / 1000 blast at c (the Double-Straight, or an Explode-marked rock breaking — E3)
func _blast(c: Vector3, by: Array, rid: int, kind: String) -> void:
	var pushed := 0
	for o in rocks.keys():
		var q: Dictionary = rocks[o]
		if int(q.st) == St.SUMMONING: continue
		var dv := E.explode_dv(str(q.kind), c, (q.body as Node3D).global_position)
		if dv == Vector3.ZERO: continue
		_unfreeze_hitstop(q)
		if _grounded(q): _free(q)
		(q.body as RigidBody3D).linear_velocity += PhysSafe.vel(dv, "earth_casts.gd:_blast"); pushed += 1
		if Net.online(): _push_now(q)
	var knocked := []
	var heads := _player_heads()
	for pid in heads:
		var hp: Vector3 = heads[pid]
		var mid := Vector3(hp.x, hp.y - E.PLAYER_TALL * 0.5, hp.z)
		if mid.distance_to(c) > E.EXPLODE_R: continue
		var kdv := E.knockback_dv(mid - c, false)
		_knock(int(pid), kdv, 0.0, 0.0); knocked.append(pid)
	_clog({"ev": "explode", "rid": rid, "kind": kind, "by": by, "at": c, "pushed": pushed, "knocked": knocked})
	print("[earth] EXPLODE %d %s by %s at %s: pushed %d rocks, knocked %s" % [rid, kind, by, c, pushed, knocked])

## the caster's recoil Δv: every client owns its own body (fire's knock pattern) — the server tells that player
func _recoil(id: int, dv: Vector3) -> void:
	if dv == Vector3.ZERO or not dv.is_finite(): return
	stats.recoil += 1; _clog({"ev": "recoil", "id": id, "dv": dv})
	if Net.online() and Net.is_server: _recoil_down.rpc_id(id, dv)
	else: _recoil_apply(dv)

@rpc("authority", "reliable")
func _recoil_down(dv: Vector3) -> void:
	if dv.is_finite(): _recoil_apply(dv.limit_length(E.PLAYER_MAX_DV))

var recoiled := Vector3.ZERO           ## tests: the sum of recoil Δv applied to me
func _recoil_apply(dv: Vector3) -> void:
	recoiled += dv
	var p = Net.world.player if Net.world else null
	if p == null: return
	if "_knock_v" in p: p._knock_v += dv; p._stay_after_knock = true
	elif p is CharacterBody3D: p.velocity += dv
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity += dv

# ---------------------------------------------------------------- the server tick
## (Zeke 11-16 12:5x) Settings ▸ Powers ▸ Earth jump: "launch" (a set launch speed, default) | "shove" (the pillar pushes you)
var test_jump_mode := ""               ## tests: overrides the setting
func jump_mode() -> String:
	if test_jump_mode != "": return test_jump_mode
	var m = Settings.get_value("powers", "earth_jump")
	return "shove" if str(m) == "shove" else "launch"
## SHOVE: from the moment the pillar's top meets my feet (t_contact) until its rise ends (t_end) my velocity along its axis is AT
## LEAST the top's speed — the rock pushes me (a push never pulls: faster already ⇒ untouched); then it lets go, and I fly with
## what it gave me. My CharacterBody still collides (never through a ceiling); the pillar never hits its jumper (no_hit).
var _shove := {}
func _shove_tick(delta: float) -> void:
	if _shove.is_empty(): return
	var b = _shove.body
	if not is_instance_valid(b) or not ("velocity" in b): _shove = {}; return
	_shove.t = float(_shove.t) + delta
	if float(_shove.t) >= float(_shove.tc) and float(_shove.t) <= float(_shove.te) + 1e-4:
		var d: Vector3 = _shove.dir; var along: float = (b.velocity as Vector3).dot(d)
		if along < float(_shove.v): b.velocity += d * (float(_shove.v) - along)
		_shove.max_vy = maxf(float(_shove.max_vy), (b.velocity as Vector3).y)
	if float(_shove.t) > float(_shove.te):
		_clog({"ev": "shove_end", "vy": snappedf(float(_shove.max_vy), 0.01)}); _shove = {}

## (rl7aerr-1122 DK-8D-3) THE AUTHORITY FLIP. `rocks` holds TWO shapes of entry: the AUTHORITY's (server / offline: "body", the
## RigidBody it simulates) and a CLIENT's ("look", the AnimatableBody it draws from the server's stream). A client that LEAVES or
## LOSES the server becomes its own authority (Net.online() false ⇒ _auth() true) with the server's rocks still in the table as
## looks — the authority tick read r.body on them: "Invalid access to property or key 'body'" EVERY tick, forever, and the tick
## died before any rock of my own (mp/rocklift7a S red since 11-21: liftb leaves holding a Disc). Joining from offline is the
## mirror: my offline bodies would sit in a client's table. Every tick, BEFORE anything reads the table, an entry of the other
## role goes (it belongs to a world I am no longer in): its look / body freed (a world stone is released, never freed).
var role_drops: Array = []               ## tests: {rid, kind, was} every entry dropped by the flip sweep
func _role_sweep() -> void:
	if rocks.is_empty(): return
	var auth := _auth()
	for rid in rocks.keys():
		var r: Dictionary = rocks[rid]
		if (r.has("body") if auth else r.has("look")): continue
		var was := "client look" if r.has("look") else ("authority body" if r.has("body") else "shapeless")
		if r.has("world"): _world_release(r, "role flip")              # the prop goes back to its own life (never freed)
		else:
			rocks.erase(rid)
			for k in ["look", "body"]:
				var n = r.get(k)
				if is_instance_valid(n): (n as Node).queue_free()
		if int(riding.get("rid", -2)) == int(rid): riding = {}; _carry_prev = {}
		if outlined == int(rid): outlined = -1
		role_drops.append({"rid": int(rid), "kind": str(r.get("kind", "?")), "was": was})
		_clog({"ev": "role_drop", "rid": int(rid), "was": was})
		print("[earth] ROLE FLIP: dropped %d %s (%s — I am %s now)" % [int(rid), str(r.get("kind", "?")), was, "the authority" if auth else "a client"])

func _physics_process(delta: float) -> void:
	_shove_tick(delta)
	_role_sweep()
	if rocks.is_empty():
		outlined = -1
		if WORLD_STONES: _outline_tick(delta)                             # (rk7a) world stones get the look outline with no rock out
		return
	_outline_tick(delta)                                                  # (7A) the light silhouette on the rock I look at
	if not _auth(): _client_tick(delta); return
	var now := _now()
	var heads := _player_heads()
	_head_vel(heads, now)                                               # (E5) the mount rule needs each rider's fall speed
	for rid in rocks.keys():
		if not rocks.has(rid): continue                                # (E2) ended earlier THIS tick (a clash broke both rocks)
		var r: Dictionary = rocks[rid]
		var b: RigidBody3D = r.body
		if not is_instance_valid(b): rocks.erase(rid); continue
		if float(r.get("fz_until", -1.0)) > 0.0:                        # HITSTOP: frozen in place, then its velocity comes back
			if now < float(r.fz_until): continue
			_unfreeze_hitstop(r)
		if r.has("parry") or r.has("holds") or r.has("flick"): _mods_tick(r, now, delta)   # (E3)
		if r.has("hgrabs"): _hgrab_tick(r, now)                         # (rk7a) hands on it: force-limited springs (co-op sums)
		if not rocks.has(rid): continue
		if r.has("world"): _world_tick(r, now); continue                # (rk7a) a WORLD stone: the prop's own life (no sink/break/stream)
		if r.has("solid_at") and now >= float(r.solid_at):              # (fb8b DK-D8-14) the jump pillar, the jumper clear: a solid rock
			if _anyone_inside(r, heads): r.solid_at = now + 0.1           # never solid AROUND a player (the depenetration launch)
			else: r.erase("solid_at"); b.collision_layer = _rock_layers()
		if not rocks.has(rid): continue
		if _life_tick(r, now): continue                                 # (7A) lifetime: sinking back into the ground
		match int(r.st):
			St.SUMMONING:
				var k := clampf((now - float(r.t0)) / float(r.get("rise", E.RISE_S.get(str(r.kind), 0.35))), 0.0, 1.0)
				var a: Transform3D = r.from; var z: Transform3D = r.to
				b.global_transform = Transform3D(z.basis, a.origin.lerp(z.origin, k))
				if r.has("carry"): _carry_tick(r)                           # (7A) a rock standing on top rises with it (stacking)
				if k >= 1.0:
					r.st = St.STABLE; b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
					# (tf7b-1116) the LAST carry tick, now STABLE: it drops the riser ↔ carried collision exceptions + the carry. Only
					# SUMMONING ever called it, so a lifted rock kept its exception and FELL THROUGH the risen Pillar (earth_7a_unit B6:
					# the Cube's bottom 0.96 m, a free fall from 1.95 in 0.45 s; earth_rk7a_unit S3/G7/W4)
					if r.has("carry"): _carry_tick(r)
					_clog({"ev": "risen", "rid": rid, "kind": r.kind, "at": b.global_position})
					if Net.online(): _push_now(r)
			St.RAIL when (r.get("holds", {}) as Dictionary).is_empty():  # (E3) a held grounded rock: the Hold drives the rail
				var v := b.linear_velocity; v.y = 0.0
				var sp := v.length()
				if sp > 0.0: v -= v / sp * minf(sp, E.RAIL_DRAG * delta)       # the rail's floor drag (earth_power.RAIL_DRAG)
				b.linear_velocity = PhysSafe.vel(v, "earth_casts.gd:_physics_process")
				if now - float(r.rail_t) > 0.05 and (v.length() < E.RAIL_DETACH_V or v.dot(r.rail_dir) < 0.0):
					_ground(r)
			St.FREE:
				if float(r.push_t) > 0.0 and now >= float(r.push_t):
					r.push_t = -1.0
					b.linear_velocity += PhysSafe.vel((r.fwd as Vector3) * E.DISC_FWD_DV, "earth_casts.gd:_physics_process")
					_clog({"ev": "pushed", "rid": rid, "v": b.linear_velocity, "h": Vector2(b.linear_velocity.x, b.linear_velocity.z).length()})
					print("[earth] DISC %d forward: horizontal %.2f m/s" % [rid, Vector2(b.linear_velocity.x, b.linear_velocity.z).length()])
					_recoil(int(r.owner), E.player_dv(E.DISC_RECOIL_I, E.DISC_RECOIL_DIR, r.fwd))
				if bool(r.get("stomp", false)) and _landed(b): _ground(r); continue
		if not b.freeze and b.angular_velocity.length() > E.MAX_ANG: b.angular_velocity = PhysSafe.vel(b.angular_velocity.limit_length(E.MAX_ANG), "earth_casts.gd:_physics_process")
		var p := b.global_position
		if p.y < (r.at0 as Vector3).y - E.KILL_DROP or p.distance_to(r.at0) > E.KILL_R: _end(rid, "left the map"); continue
		if int(r.st) != St.SUMMONING and _hit_scenery(b): _end(rid, "hit scenery"); continue
		if not _ride_tick(r, heads, now): continue                     # (E5) riders; false = their feet broke it
		if r.has("cracks") and not _held(r): _crack_reset(r)          # (hr7a) let go ⇒ its held durability is back to full
		if not _rock_hits(r, now): continue                            # (false = this rock broke)
		_hit_players(r, heads, now)
	for rid in rocks:                                                   # last tick's velocity = the speed a contact was made at
		var r: Dictionary = rocks[rid]
		if is_instance_valid(r.get("body")) and float(r.get("fz_until", -1.0)) <= 0.0: r.pv = (r.body as RigidBody3D).linear_velocity
	_send_acc += delta
	if Net.online() and Net.is_server and _send_acc >= SEND_S:
		_send_acc = 0.0
		var batch := []
		for rid in rocks:
			var r: Dictionary = rocks[rid]; var b: RigidBody3D = r.body
			if r.has("world"): continue                                 # (rk7a) a world stone streams itself (Props)
			if int(r.st) == St.STABLE and not r.has("sink") and not bool(r.get("moved", false)): continue   # still = nothing to send
			r.moved = false
			if b.sleeping:                                             # a FREE rock at rest: its last pose once, then quiet
				if bool(r.get("slept", false)): continue
				r.slept = true
			else: r.slept = false
			batch.append([rid, b.global_position, b.global_basis.get_rotation_quaternion(), Vector3.ZERO if b.freeze else b.linear_velocity, int(r.st)])   # (hitstop: still)
		if not batch.is_empty():
			for p in Net.names.keys(): _rocks_down.rpc_id(p, batch)

func _ground(r: Dictionary) -> void:
	var b: RigidBody3D = r.body
	b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO
	if bool(r.get("stomp", false)): b.global_basis = _upright(b.global_basis); r.stomp = false
	b.axis_lock_linear_y = false; b.axis_lock_angular_x = false; b.axis_lock_angular_y = false; b.axis_lock_angular_z = false
	r.st = St.STABLE; b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC; b.freeze = true
	_clog({"ev": "regrounded", "rid": r.rid, "at": b.global_position, "slid": Vector2(b.global_position.x - (r.at0 as Vector3).x, b.global_position.z - (r.at0 as Vector3).z).length()})
	if Net.online(): _push_now(r)

## a stomped rock touched down: a FLAT contact under it (the floor, another rock) — then it is STABLE again
func _landed(b: RigidBody3D) -> bool:
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	if st == null: return false
	for i in st.get_contact_count():
		var o = st.get_contact_collider_object(i)
		if o == null or PG._player_part(o): continue
		if st.get_contact_local_normal(i).y >= E.STOMP_LAND_NY: return true
	return false

## HITSTOP (RE §2.4): freeze a moving rock in place for s seconds (a STABLE one is already still); its velocity comes back after
func _hitstop(r: Dictionary, s: float) -> void:
	var b: RigidBody3D = r.body
	if s <= 0.0 or not is_instance_valid(b) or b.freeze: return
	r.fz_lv = b.linear_velocity; r.fz_av = b.angular_velocity; r.fz_until = _now() + s
	if float(r.get("push_t", -1.0)) > 0.0: r.push_t = float(r.push_t) + s
	if int(r.st) == St.RAIL: r.rail_t = float(r.rail_t) + s
	b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; b.freeze = true
	_clog({"ev": "hitstop", "rid": r.rid, "s": s})

func _unfreeze_hitstop(r: Dictionary) -> void:
	if float(r.get("fz_until", -1.0)) <= 0.0: return
	var b: RigidBody3D = r.body
	r.fz_until = -1.0
	if not is_instance_valid(b): return
	b.freeze = false
	b.linear_velocity = PhysSafe.vel(r.get("fz_lv", Vector3.ZERO), "earth_casts.gd:_unfreeze_hitstop"); b.angular_velocity = PhysSafe.vel(r.get("fz_av", Vector3.ZERO), "earth_casts.gd:_unfreeze_hitstop")

## rock vs rock (RE §2.4): a contact made at ≥ 5 m/s relative = a collision EVENT — the lower tier breaks (equal: both), the
## survivor gets the hitstop for the tier sum. → false if THIS rock broke.
var _rr := {}                          ## server: "a:b" -> seconds of the last rock-rock event (ricochets ignored 0.3 s)
func _rock_hits(r: Dictionary, now: float) -> bool:
	var b: RigidBody3D = r.body
	if b.freeze or int(r.st) == St.SUMMONING: return true
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	if st == null: return true
	for i in st.get_contact_count():
		var o = st.get_contact_collider_object(i)
		if o == null or not (o as Object).has_meta("earth_rid"): continue
		var orid := int((o as Object).get_meta("earth_rid"))
		var q: Dictionary = rocks.get(orid, {})
		if q.is_empty() or orid == int(r.rid): continue
		var va: Vector3 = r.get("pv", b.linear_velocity)
		var vb: Vector3 = q.get("pv", Vector3.ZERO) if int(q.st) != St.STABLE else Vector3.ZERO
		var rel := (va - vb).length()
		if rel < E.ROCK_HIT_MIN_SPEED: continue
		var k := "%d:%d" % [mini(int(r.rid), orid), maxi(int(r.rid), orid)]
		if now - float(_rr.get(k, -1e9)) < E.ROCK_REHIT_S: continue
		_rr[k] = now
		var ta := E.tier(str(r.kind), va.length(), (_grounded(r) and int(r.st) != St.SUMMONING) or r.has("parry"))   # (E3) floating = +1
		var tb := E.tier(str(q.kind), vb.length(), _grounded(q) or q.has("parry"))
		var br: Array = E.breaks(ta, tb)
		if not E.can_break(rel): br = [false, false]                     # (7A) a light tap never breaks (Zeke 22:15), it just stops
		# (hr7a-1116) a HELD rock survives HELD_SURVIVE_HITS breaking hits (Zeke 17:3x) — the 3rd breaks it; un-held: the tier rule
		var sv := [br[0] and not E.held_breaks(true, _held(r), int(r.get("cracks", 0))), br[1] and not E.held_breaks(true, _held(q), int(q.get("cracks", 0)))]
		if sv[0]: br[0] = false
		if sv[1]: br[1] = false
		var fz := E.freeze_s(ta + tb)
		_clog({"ev": "clash", "a": r.rid, "b": orid, "ka": r.kind, "kb": q.kind, "ta": ta, "tb": tb, "rel": snappedf(rel, 0.01), "broke": br, "survived": sv, "freeze": fz})
		print("[earth] CLASH %d %s (tier %d) × %d %s (tier %d) at %.1f m/s: %s, hitstop %.2f s" % [r.rid, r.kind, ta, orid, q.kind, tb,
			rel, "both break" if br[0] and br[1] else ("%s breaks" % (r.kind if br[0] else q.kind) if br[0] or br[1] else "nothing breaks"), fz])
		if sv[0]: _crack(r, va - vb, int(orid))
		if sv[1]: _crack(q, vb - va, int(r.rid))
		if br[1]: _end(orid, "broke")
		elif fz > 0.0: _hitstop(q, fz)
		if br[0]: _end(int(r.rid), "broke"); return false
		_hitstop(r, fz)
		return true
	return true

## a STEEP contact with a static world body (not a player, not a rock, not a loose prop) = scenery
func _hit_scenery(b: RigidBody3D) -> bool:
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	if st == null: return false
	for i in st.get_contact_count():
		var o = st.get_contact_collider_object(i)
		if o == null or not (o is StaticBody3D or o is CSGShape3D or (o is RigidBody3D and (o as RigidBody3D).freeze and not (o as Node).has_meta("earth_rock"))): continue
		if PG._player_part(o): continue
		if absf(st.get_contact_local_normal(i).y) < E.SCENERY_NORMAL_Y:
			# (k3ride-1122, DK-8D-3) name WHAT a rock hit: "hit scenery" alone hid an earth5mp red (which wall? where?)
			print("[earth] SCENERY rock %s hit %s (%s) at %s normal %s" % [b.get_meta("earth_rid", -1), (o as Node).get_path() if o is Node else o,
				o.get_class(), st.get_contact_collider_position(i), st.get_contact_local_normal(i)])
			return true
	return false

## heads of everyone who could be hit: online every player the server has a pose for; offline me
func _player_heads() -> Dictionary:
	var out := {}
	if Net.online():
		for id in Net.names:
			var h: Vector3 = Net._remote_head(id)
			if h.is_finite(): out[id] = h
	else:
		var p = Net.world.player if Net.world else null
		if p != null and p.has_method("get_pose"): out[0] = (p.get_pose()["head"] as Transform3D).origin
		elif p is Node3D: out[0] = (p as Node3D).global_position + Vector3(0, 1.6, 0)
	for id in test_heads: out[id] = test_heads[id]
	return out
var test_heads := {}                   ## tests: extra "players" (id -> head) the hit scan sees

func _hit_players(r: Dictionary, heads: Dictionary, now: float) -> void:
	var b: RigidBody3D = r.body
	if b.freeze: return
	var sp := b.linear_velocity.length()
	if sp < E.HIT_MIN_SPEED: return
	if r.has("sink"): return
	for id in heads:
		if (r.get("riders", {}) as Dictionary).has(id): continue           # (E5) the rock you STAND on carries you, it doesn't hit you
		if int(r.get("no_hit", -999999)) == int(id): continue             # (7A) your own JUMP pillar never hurts you
		if not E.touches_player(str(r.kind), b.global_position, heads[id]): continue
		var k := "%d:%d" % [int(r.rid), int(id)]
		if now - float(_hits.get(k, -1e9)) < E.REHIT_S: continue
		_hits[k] = now
		var grounded := int(r.st) == St.RAIL
		var dmg := E.damage(str(r.kind), sp, grounded)
		var hd: Vector3 = heads[id]
		var below := b.linear_velocity.y > 2.0 and b.global_position.y < hd.y - E.PLAYER_TALL + 0.3   # rising into them from under
		var kdv := E.knockback_dv(b.linear_velocity, below)
		var stun := E.stun_s(str(r.kind), dmg)
		var fz := E.freeze_s(dmg, true)
		stats.hits += 1
		var e := {"ev": "hit", "rid": r.rid, "kind": r.kind, "victim": id, "by": r.owner, "self": int(id) == int(r.owner), "speed": snappedf(sp, 0.01), "dmg": dmg,
			"knock": kdv, "below": below, "stun": snappedf(stun, 0.001), "freeze": snappedf(fz, 0.001), "at": b.global_position}
		_clog(e)
		print("[earth] HIT rock %d (%s, %.1f m/s) → player %d by %d%s: tier/damage %d, knockback %.2f m/s%s, stun %.2f s, hitstop %.2f s" % [r.rid, r.kind, sp, id, r.owner, " (SELF)" if e.self else "", dmg, kdv.length(), " from BELOW" if below else "", stun, fz])
		EarthSfx.play(self, "impact", b.global_position)   # (d7b-sounds-1115, on 7A EarthSfx — i7bc) a rock HITS a player
		_hitstop(r, fz)
		_knock(int(id), kdv, stun, fz)
		_damage(e)
		if Net.online() and Net.is_server:
			for p in ([id, r.owner] if int(id) != int(r.owner) else [id]):
				if Net.names.has(p): _hit_down.rpc_id(p, int(r.rid), int(id), int(r.owner), dmg)
		else: hit_marks.append({"rid": r.rid, "victim": id, "by": r.owner, "dmg": dmg})

## damage: the event goes out on rock_hit; with DMG_WIRE also into damage.gd's server-auth HP (the server only — a client
## never applies an earth hit; offline = me). Offline earth calls me 0 and damage.gd calls me 1 (_my_id) ⇒ mapped here.
var dmg_applied: Array = []            ## tests: [ok, …] what damage.gd said for each wired hit
func _damage(e: Dictionary) -> void:
	rock_hit.emit(e)
	if not DMG_WIRE or (Net.online() and not Net.is_server): return
	var d = Net.get("damage")
	if d == null or not d.has_method("apply_server"): return
	var by := int(e.by); var victim := int(e.victim)
	if not Net.online():
		if by == 0: by = d._my_id()
		if victim == 0: victim = d._my_id()
	var ok: bool = d.apply_server(by, "p%d" % victim, float(e.dmg), "earth", e.at, "rock:%d" % int(e.rid))
	dmg_applied.append(ok); if dmg_applied.size() > 32: dmg_applied.pop_front()

## knockback + stun on a player (every client owns its own body): the server tells the victim; offline = me if it's me
func _knock(id: int, dv: Vector3, stun: float, fz: float) -> void:
	if not dv.is_finite(): return
	_stun_until[id] = maxf(float(_stun_until.get(id, 0.0)), _now() + fz + stun)     # (E4) the server's copy: no Jump/Dash while knocked
	if Net.online() and Net.is_server:
		if Net.names.has(id): _knock_down.rpc_id(id, dv, stun, fz)
	elif id == int(Net.powers.my_key()): _knock_apply(dv, stun, fz)

@rpc("authority", "reliable")
func _knock_down(dv: Vector3, stun: float, fz: float) -> void:
	if dv.is_finite() and is_finite(stun) and is_finite(fz): _knock_apply(dv.limit_length(E.PLAYER_MAX_DV), clampf(stun, 0.0, 3.0), clampf(fz, 0.0, 1.0))

var knocks: Array = []                 ## tests: the knockbacks I got ({dv, stun, freeze})
var stunned_until := 0.0               ## movement is off until this (the rig reads it: movement_off()) [hook: no stun path in the rig yet]
func movement_off() -> bool: return _now() < stunned_until
## RUMBLE: both bodies freeze for the hitstop, then the knockback CLEARS the player's velocity and sets the new one
func _knock_apply(dv: Vector3, stun: float, fz: float) -> void:
	knocks.append({"dv": dv, "stun": stun, "freeze": fz})
	_rail_end("knocked")                                                    # (E4) a knockback overrides a Dash rail
	if knocks.size() > 32: knocks.pop_front()
	stunned_until = maxf(stunned_until, _now() + fz + stun)
	if fz > 0.0 and is_inside_tree(): await get_tree().create_timer(fz).timeout
	var p = Net.world.player if Net.world else null
	if p == null: return
	if "_knock_v" in p: p._knock_v = dv; p._stay_after_knock = true
	elif p is CharacterBody3D: p.velocity = dv
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity = dv

@rpc("authority", "reliable")
func _hit_down(rid: int, victim: int, by: int, dmg: int) -> void:
	hit_marks.append({"rid": rid, "victim": victim, "by": by, "dmg": dmg})
	if hit_marks.size() > 64: hit_marks.pop_front()
	EarthSfx.play(self, "impact", rock_pos(rid))   # (d7b-sounds-1115, on 7A EarthSfx — i7bc) victim + caster hear the hit
	print("[earth] hit marker: rock %d hit %d (by %d) for %d" % [rid, victim, by, dmg])

func _push_now(r: Dictionary) -> void:
	if not (Net.online() and Net.is_server) or r.has("world"): return
	var b: RigidBody3D = r.body
	var row := [int(r.rid), b.global_position, b.global_basis.get_rotation_quaternion(), Vector3.ZERO if b.freeze else b.linear_velocity, int(r.st)]
	for p in Net.names.keys(): _rocks_down.rpc_id(p, [row])

## a rock ends ONCE (server: frees the body, tells everyone)
func _end(rid: int, why: String) -> void:
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return
	if r.has("world"): _world_release(r, why); return                     # (rk7a) a world stone is never destroyed — just let go
	rocks.erase(rid)
	var at := Vector3.ZERO
	if is_instance_valid(r.get("body")):
		at = (r.body as Node3D).global_position
		if not Net.online() and why in BREAK_WHYS:                         # offline the body IS the look: its pieces + sound here
			_pieces(str(r.kind), rid, at, (r.body as Node3D).global_basis, (r.body as RigidBody3D).linear_velocity)
			EarthSfx.play(self, "impact", at)
		(r.body as Node).queue_free()
	if is_instance_valid(r.get("look")): at = (r.look as Node3D).global_position; (r.look as Node).queue_free()
	stats.ended += 1; _clog({"ev": "end", "rid": rid, "kind": r.kind, "why": why, "at": at})
	print("[earth] END %d %s: %s" % [rid, r.kind, why])
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_end.rpc_id(p, rid, why)
	if r.has("explode") and why in E.EXPLODE_ON:                          # (E3) an Explode-marked rock that BREAKS bursts
		_blast(at, [int(r.explode)], rid, str(r.kind))

func peer_gone(id: int) -> void:
	for rid in rocks.keys(): if int(rocks[rid].owner) == id: _end(rid, "owner left")
	for rid in rocks.keys():                                              # (E3) their holds / flick on other people's rocks drop
		var r: Dictionary = rocks[rid]
		for side in (r.get("holds", {}) as Dictionary).keys(): if int(r.holds[side].by) == id: _hold_end(r, side, "holder left")
		if r.has("flick") and int(r.flick.by) == id: _flick_end(r, "flicker left")
	for k in _last.keys(): if str(k).begins_with("%d:" % id): _last.erase(k)
	_stun_until.erase(id)
	for rid in rocks.keys():                                              # (rk7a) their hands let go
		for side in [0, 1]: hand_grab(id, int(rid), side, Vector3.ZERO, false)

## a late joiner gets every live rock
func send_all_to(id: int) -> void:
	for rid in rocks:
		var r: Dictionary = rocks[rid]
		if r.has("world"): continue                                       # (rk7a) world stones are props: they already have them
		if is_instance_valid(r.get("body")): _rock_new.rpc_id(id, rid, str(r.kind), int(r.owner), (r.body as Node3D).global_transform, int(r.st))
		if is_instance_valid(r.get("body")) and int(r.get("cracks", 0)) > 0: _crack_down.rpc_id(id, rid, int(r.cracks), Vector3.ZERO)   # (hr7a)

# ---------------------------------------------------------------- clients: kinematic looks of the server's rocks
@rpc("authority", "reliable")
func _rock_new(rid: int, kind: String, owner: int, xf: Transform3D, st: int) -> void:
	if Net.is_server or not E.ROCKS.has(kind): return
	if rocks.has(rid):
		if not rocks[rid].has("body"): return                                 # already drawn
		# (fix9cworld-1126) my OWN offline rock (the statue + gym stock I raised before joining count rids from 1 like the
		# server's): the server's rock wins — was skipped as "already have it", then freed with my local ones ⇒ no statue on live
		if is_instance_valid(rocks[rid].body): (rocks[rid].body as Node).queue_free()
		rocks.erase(rid)
	var look := AnimatableBody3D.new(); look.name = "RockLook_%d" % rid
	look.set_meta("earth_rid", rid)                                           # (E5) ride_carry knows what you stand on
	look.sync_to_physics = false
	look.collision_layer = LOOK_LAYERS if kind != "launch" else 0             # stand on it / can't walk through it; never pushes; (7A) hands stop at it
	# (fb8b DK-D8-14) a jump pillar turns solid JUMP_PILLAR_RISE_S + JUMP_SOLID_S after it appears (the same clock as the server;
	# no extra RPC) — _client_tick sets it
	look.collision_mask = 0
	var cs := CollisionShape3D.new(); cs.shape = _shape(kind); look.add_child(cs)
	if not _headless: look.add_child(_mesh(kind, rid))
	_world().add_child(look); look.global_transform = xf
	if st == St.SUMMONING: EarthSfx.play(self, "rise_big" if kind == "wall" or kind == "cube" else "rise", xf.origin)
	rocks[rid] = {"rid": rid, "kind": kind, "owner": owner, "look": look, "st": st, "pos": xf.origin, "rot": xf.basis.get_rotation_quaternion(),
		"vel": Vector3.ZERO, "rx_t": _now(), "rows": 0}
	if kind == "launch": rocks[rid].solid_at = _now() + E.JUMP_PILLAR_RISE_S + E.JUMP_SOLID_S
	stats.drawn += 1; _clog({"ev": "drawn", "rid": rid, "kind": kind, "owner": owner, "at": xf.origin})
	if not _prewarm_started: prewarm_precut()                                # (rk7a) the pre-cut pieces, ready before the first break
	print("[earth] DRAWN %d %s by %d at %s" % [rid, kind, owner, xf.origin])

@rpc("authority", "unreliable_ordered")
func _rocks_down(batch: Array) -> void:
	if Net.is_server: return
	var now := _now()
	for row in batch:
		if not (row is Array) or (row as Array).size() != 5: continue
		var r: Dictionary = rocks.get(int(row[0]), {})
		if r.is_empty(): continue
		r.pos = row[1]; r.rot = row[2]; r.vel = row[3]; r.st = int(row[4]); r.rx_t = now; r.rows = int(r.rows) + 1

@rpc("authority", "reliable")
func _rock_end(rid: int, why: String) -> void:
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return
	rocks.erase(rid)
	stats.ended += 1; _clog({"ev": "end", "rid": rid, "kind": r.kind, "why": why})
	if is_instance_valid(r.get("look")):
		var lk: Node3D = r.look
		if why in BREAK_WHYS:                                               # (7A) prebaked pieces + a crack, not a puff-ball
			_pieces(str(r.kind), rid, lk.global_position, lk.global_basis, r.get("vel", Vector3.ZERO))
			EarthSfx.play(self, "impact" if why != "exploded" else "crack", lk.global_position)
		elif why != "sank": PowerFx.puff(_world(), lk.global_position, Color(0.55, 0.4, 0.25), 1)
		lk.queue_free()

func _client_tick(delta: float) -> void:
	var now := _now()
	for rid in rocks:
		var r: Dictionary = rocks[rid]
		var look: Node3D = r.get("look")
		if not is_instance_valid(look): continue
		if r.has("solid_at") and now >= float(r.solid_at):              # (DK-D8-14) solid once MY body is clear of it (my client's own look)
			if _me_inside(look.global_transform, str(r.kind)): r.solid_at = now + 0.1
			else: (look as CollisionObject3D).collision_layer = LOOK_LAYERS; r.erase("solid_at")
		var ahead := minf(now - float(r.rx_t), 0.15) + BC.lead_s()        # (powers8d) + the snapshot's transit: where the server's rock is NOW
		var tgt: Vector3 = led_target(r, ahead) if int(r.st) != St.STABLE else r.pos   # (tri8d) never through the ground
		var tv: Vector3 = (r.vel as Vector3) if int(r.st) != St.STABLE else Vector3.ZERO   # (projsync) how fast that target moves
		var clamped := int(r.st) != St.STABLE and tgt.y > ((r.pos as Vector3) + (r.vel as Vector3) * ahead).y + 1e-4
		if clamped and tv.y < 0.0: tv.y = 0.0                             # held at the ground line: the target is NOT falling
		if r.has("pred"):                                                 # (7A) my own modifier, before the server's answer
			var pr: Dictionary = r.pred
			var pt := now - float(pr.t0)
			if float(r.rx_t) > float(pr.t0) + 0.02 or pt > PREDICT_S: r.erase("pred")
			else:
				tgt = (pr.from as Vector3) + (pr.v as Vector3) * pt + Vector3.DOWN * 4.9 * pt * pt * float(pr.g)
				tv = (pr.v as Vector3) + Vector3.DOWN * 9.8 * pt * float(pr.g)
		var k := 1.0 - exp(-25.0 * delta)
		var q: Quaternion = look.global_basis.get_rotation_quaternion().slerp(r.rot, k)
		var dp := draw_pos(r, tgt, tv, look.global_position, now)
		if clamped and dp.y < tgt.y: dp.y = tgt.y; r.err = Vector3((r.err as Vector3).x, 0.0, (r.err as Vector3).z)   # (tri8d) never under the ground line
		look.global_transform = Transform3D(Basis(q), dp)

## (projsync-1122, DK-9 — Zeke VR 11-22 22:43–22:49, boulders) WHERE THE LOOK GOES: AT the led target, plus a decaying CORRECTION
## offset — never a chase. The old `look.lerp(tgt, 1 − e^(−25·dt))` was a first-order filter (τ 40 ms): at steady speed it trails
## by v·τ (0.4 m at 10 m/s — mp/projsyncmp measured −0.33 m along the flight at 45 ms one-way). Gaffer's rule (vrgame-multiplayer-
## architecture §3.5): the drawn thing follows the extrapolation exactly and only the JUMP a new snapshot makes (where the old
## data said "now" vs where the new data says "now") is smoothed away. A jump over SNAP_M (a teleport, a respawn) is not smoothed.
const CORR_DECAY := 25.0               ## 1/s: a correction is ~92 % gone in 0.1 s (the old filter's rate — same smoothness on a jump)
const SNAP_M := 2.0
## `now` = the SAME clock the target is aged on (_now(), wall time) — a physics `delta` drifts from it under load (game time ≠ wall
## time) and every tick's mismatch would read as a "jump" (projsync_unit P1 caught exactly that).
func draw_pos(r: Dictionary, tgt: Vector3, tv: Vector3, drawn: Vector3, now: float) -> Vector3:
	var err: Vector3 = r.get("err", drawn - tgt)                         # (first tick: whatever the look shows now is the offset)
	var dt := clampf(now - float(r.get("last_now", now)), 0.0, 0.25)
	if r.has("last_tgt"):
		var was: Vector3 = (r.last_tgt as Vector3) + (r.get("last_v", Vector3.ZERO) as Vector3) * dt   # the OLD data's "now"
		err += was - tgt                                                 # a new snapshot / a change of plan = a jump to absorb
	err *= exp(-CORR_DECAY * dt)
	if not err.is_finite() or err.length() > SNAP_M: err = Vector3.ZERO
	r.err = err; r.last_tgt = tgt; r.last_now = now; r.last_v = tv if tv.is_finite() else Vector3.ZERO
	return tgt + err

## (tri8d-1122, DK-8D-0 — the 8D ship's mp/earth2mp K4 red) WHERE A CLIENT DRAWS A MOVING ROCK: the server's last pos + vel × ahead
## (the snapshot's age ≤ 0.15 s + powers8d's transit lead ≤ 0.25 s; ENet's RTT starts at its 500 ms default, so early in a session
## the lead sits at its cap). A FALLING rock's last snapshot before it lands (~6 m/s down) was led up to 0.4 s ⇒ ~2.4 m THROUGH the
## floor: the look dipped under the ground and sprang back when the "landed" snapshot came (earth2mp: a phantom 3rd Ball apex; a
## player: the Ball sinks into the floor and pops out). The rule, every rock kind: the extrapolation never takes a rock's centre
## below the ground under it + its half height (WORLD statics, one ray per FALLING rock per frame); a rock the server already has
## at/under that line (sinking, summoning) keeps the server's own height — never lifted out. Guard: harness unit/earthlead_unit.gd.
func led_target(r: Dictionary, ahead: float) -> Vector3:
	var pos: Vector3 = r.pos; var vel: Vector3 = r.vel
	var tgt := pos + vel * ahead
	if vel.y >= 0.0 or ahead <= 0.0 or not tgt.is_finite(): return tgt
	var hh: float = E.half_h_at(str(r.kind), Basis(r.rot as Quaternion)) if r.get("rot") is Quaternion else E.half_h(str(r.kind))
	var gy := _ground_y(Vector3(tgt.x, pos.y, tgt.z), tgt.y - hh - 0.05, Layers.WORLD)
	if not is_finite(gy): return tgt
	tgt.y = maxf(tgt.y, minf(pos.y, gy + hh))
	return tgt

# ---------------------------------------------------------------- (hr7a-1116, list 7A) HELD DURABILITY: cracks
## Zeke 11-16 17:3x: "the one that you have held can survive a couple of hits". The SERVER counts (r.cracks = breaking hits a held
## rock survived, earth_power.held_breaks); every survived hit = a bump (HELD_CRACK_KNOCK along the blow) + ONE reliable RPC
## (_crack_down) ⇒ every client shows a crack decal per level, chips falling off and the dry "crack" sound. Let go ⇒ reset (n 0).
var crack_log: Array = []              ## tests: {ev: crack/reset, rid, n, by}
func _held(r: Dictionary) -> bool: return (r.has("holds") or r.has("hgrabs")) and not r.has("world")   # a world stone never breaks anyway

func _crack(r: Dictionary, blow: Vector3, by: int) -> void:
	r.cracks = int(r.get("cracks", 0)) + 1
	var b: RigidBody3D = r.body
	var dir := blow.normalized() if blow.length() > 1e-3 else Vector3.ZERO
	_unfreeze_hitstop(r)
	# a held rock STANDS: the blow's contact velocity is replaced by its pre-hit velocity + a small bump (the hitstop keeps it)
	var kn := E.HELD_CRACK_KNOCK if r.has("holds") else E.HELD_GRIP_KNOCK
	if is_instance_valid(b) and not b.freeze: b.linear_velocity = PhysSafe.vel((r.get("pv", b.linear_velocity) as Vector3) + dir * kn, "earth_casts.gd:_crack"); b.angular_velocity *= 0.3
	var e := {"ev": "crack", "rid": int(r.rid), "n": int(r.cracks), "by": by, "dir": dir}
	_clog(e); crack_log.append(e); if crack_log.size() > 64: crack_log.pop_front()
	print("[earth] CRACK %d %s: held, survived hit %d of %d (by rock %d)" % [r.rid, r.kind, r.cracks, E.HELD_SURVIVE_HITS, by])
	_crack_show(r, int(r.cracks), dir)

func _crack_reset(r: Dictionary) -> void:
	r.erase("cracks")
	var e := {"ev": "crack_reset", "rid": int(r.rid), "n": 0}
	_clog(e); crack_log.append(e); if crack_log.size() > 64: crack_log.pop_front()
	_crack_show(r, 0, Vector3.ZERO)

## server → everyone (online), or this peer's own body (offline: the body IS the look)
func _crack_show(r: Dictionary, n: int, dir: Vector3) -> void:
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _crack_down.rpc_id(p, int(r.rid), n, dir)
	elif is_instance_valid(r.get("body")): _crack_look(r.body, str(r.kind), int(r.rid), n, dir)

@rpc("authority", "reliable")
func _crack_down(rid: int, n: int, dir: Vector3) -> void:
	if Net.is_server or not dir.is_finite(): return
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return
	r.cracks = clampi(n, 0, 8)
	if is_instance_valid(r.get("look")): _crack_look(r.look, str(r.kind), rid, r.cracks, dir.limit_length(1.0))

var crack_shown := {}                  ## tests: rid -> the crack level this peer last drew
func _crack_look(n3: Node3D, kind: String, rid: int, n: int, dir: Vector3) -> void:
	crack_shown[rid] = n
	for c in n3.get_children(): if str(c.name).begins_with("Crack_"): n3.remove_child(c); c.queue_free()
	if n <= 0: return
	EarthSfx.play(self, "crack", n3.global_position)
	if _headless: return
	var ext := Vector3(E.horiz_r(kind), E.half_h(kind), E.horiz_r(kind)) * 2.3
	var rng := RandomNumberGenerator.new(); rng.seed = rid * 104729 + n
	for i in n * 2:                                                       # level n = 2n decals, alternating up/side projections
		var d := Decal.new(); d.name = "Crack_%d" % i
		d.texture_albedo = _crack_tex(); d.size = ext
		d.normal_fade = 0.0; d.upper_fade = 0.0; d.lower_fade = 0.0; d.modulate = Color(1, 1, 1, 0.9)
		var axis := Basis() if i % 2 == 0 else Basis(Vector3.RIGHT, PI * 0.5)
		d.basis = axis * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		n3.add_child(d)
	_chips(n3.global_position, kind, rid * 13 + n, dir)

static var _crack_t: ImageTexture
## a procedural crack mask (dark jagged branching lines on transparent), made once
static func _crack_tex() -> ImageTexture:
	if _crack_t: return _crack_t
	var S := 256
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8); img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new(); rng.seed = 7741
	var stack := [[Vector2(S * 0.5, S * 0.5), 0.0, 5, 3.0]]
	for k in 5: stack.append([Vector2(S * 0.5, S * 0.5), TAU * k / 5.0 + rng.randf_range(-0.3, 0.3), 5, 3.0])
	while not stack.is_empty():
		var it: Array = stack.pop_back()
		var p: Vector2 = it[0]; var a: float = it[1]; var left: int = it[2]; var w: float = it[3]
		for seg in 6:
			a += rng.randf_range(-0.5, 0.5)
			var q := p + Vector2(cos(a), sin(a)) * rng.randf_range(6.0, 14.0)
			for st in 12:
				var c := p.lerp(q, st / 12.0)
				for dx in range(-int(w), int(w) + 1):
					for dy in range(-int(w), int(w) + 1):
						var x := int(c.x) + dx; var y := int(c.y) + dy
						if x >= 0 and y >= 0 and x < S and y < S: img.set_pixel(x, y, Color(0.08, 0.06, 0.05, 0.95))
			p = q
			if left > 0 and rng.randf() < 0.25: stack.append([p, a + rng.randf_range(-1.0, 1.0), left - 1, maxf(1.0, w - 1.0)])
	_crack_t = ImageTexture.create_from_image(img)
	return _crack_t

## a few stone chips knocked off by a survived hit (layer 0: never a hit; gone in 2.5 s)
func _chips(at: Vector3, kind: String, seed_: int, dir: Vector3) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = seed_
	var hr := E.horiz_r(kind)
	for i in 4:
		var pc := RigidBody3D.new(); pc.name = "RockChip_%d_%d" % [seed_, i]
		pc.mass = 1.0; pc.collision_layer = 0; pc.collision_mask = Layers.WORLD | ROCK
		var sz := rng.randf_range(0.04, 0.09)
		var bm := BoxMesh.new(); bm.size = Vector3(sz, sz * 0.7, sz)
		var mi := MeshInstance3D.new(); mi.mesh = chipped(bm, seed_ + i, sz * 0.25); mi.material_override = rock_mat(); pc.add_child(mi)
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = bm.size; cs.shape = sh; pc.add_child(cs)
		_world().add_child(pc)
		var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 1), rng.randf_range(-1, 1)).normalized() * hr * 0.8
		pc.global_position = at + off - dir * hr * 0.5
		pc.linear_velocity = PhysSafe.vel((off.normalized() * rng.randf_range(1.0, 2.5) - dir * 1.5) + Vector3.UP * 1.0, "earth_casts.gd:_chips")
		get_tree().create_timer(2.5).timeout.connect(pc.queue_free)

# ---------------------------------------------------------------- tests
## a live rock's pose as this peer has it (server: the body; client: the look)
## (w8dfixa-1122, DK-8D-3) the WORLD's rocks (owner −1: the temple gyms' stock rocks + statues, a station's ball, world stones) vs
## rocks a PLAYER cast (owner = their peer id; 0 offline). 8D put 15 stock rocks in the earth gym beside the test pads, and every
## test that counted "the pillars / balls / the first cube" in `rocks` started counting the gym's — ask THESE instead.
const WORLD_OWNER := -1
func is_world_rock(rid: int) -> bool:
	return rocks.has(rid) and int(rocks[rid].get("owner", WORLD_OWNER)) == WORLD_OWNER

## (rocklook-1122) w8dfixa's cast_rocks(kind) ("the rocks players cast, by kind") is GONE: picking a rock by kind is the shortcut
## Zeke rejected (11-22 17:4x) — tests LOOK at the rock they mean (earth_power.aim_head) or take the rock their own cast made.
## is_world_rock stays: a read-only query (tests' samplers skip the gym's stock with it).

func rock_pos(rid: int) -> Vector3:
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return Vector3.INF
	var n = r.get("body") if is_instance_valid(r.get("body")) else r.get("look")
	return (n as Node3D).global_position if is_instance_valid(n) else Vector3.INF

## the server's rock body (tests)
func rock_body(rid: int) -> RigidBody3D:
	var r: Dictionary = rocks.get(rid, {})
	return r.get("body") if is_instance_valid(r.get("body")) else null

func rock_state(rid: int) -> String:
	var r: Dictionary = rocks.get(rid, {})
	return "" if r.is_empty() else ST_NAMES[int(r.st)]

## (E3, tests) what's on a rock: {parry: bool, holds: {side: by}, flick: by or -1, explode: bool, gravity}
func rock_mods(rid: int) -> Dictionary:
	var r: Dictionary = rocks.get(rid, {})
	if r.is_empty(): return {}
	var hs := {}
	for side in (r.get("holds", {}) as Dictionary): hs[side] = int(r.holds[side].by)
	var b = r.get("body")
	return {"parry": r.has("parry"), "holds": hs, "flick": int(r.flick.by) if r.has("flick") else -1, "explode": r.has("explode"),
		"gravity": (b as RigidBody3D).gravity_scale if is_instance_valid(b) else 1.0}

## tests: a server rock placed directly (no cast): free = a loose FREE rock at rest, else STABLE (grounded). Returns its rid.
func test_spawn(owner: int, kind: String, xf: Transform3D, free := true, life := 1e9) -> int:
	var b := _make_body(kind)
	_world().add_child(b); b.global_transform = xf
	_except_players(b)
	_cap(owner, kind)
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": kind, "owner": owner, "body": b, "st": St.FREE if free else St.STABLE, "t0": now, "from": xf,
		"at0": xf.origin, "push_t": -1.0, "fwd": Vector3.FORWARD, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now, "life": life}
	if free: b.freeze = false
	else: b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	b.set_meta("earth_rid", rid)
	return rid

# ================================================================ E3 (earthE3-1114): Parry, Hold L/R, Flick, Explode
## Spec: research/rumble_re_2026-11-14.md §2.3 (+ the hold point, §4.3 PD per second). Numbers + maths: earth_power.gd (E3 block).
## All server-side: the cast is re-checked like every other move, then the SERVER runs the PD every physics tick from the
## holder's newest head + hand pose — online = the pose stream the server already keeps for every player (net.gd → the remote
## avatar's buffer, 30 Hz: no new stream), offline = mine. Clients just draw the rock moving (the normal rock stream).
const E3_MOVES := ["parry", "hold_left", "hold_right", "flick", "explode"]
var test_poses := {}                   ## tests: id -> {head, left, right} (world positions) — a holder's pose, overriding the stream
var _my_pose := {}                     ## offline: my last local_tick pose {head, left, right, t}

## (powers8d-1121, DK-8D-0, Zeke 20:52 "pointing my fingertips up drops the boulder — that's a fix we need") a FLICK is refused
## while its caster HOLDS a rock (in CONTROL): the wrist flick of a holding hand looks like earth's Flick, and a Flick ended every
## hold on the rock it took. A hold ends on letting the pose go (the keep tick) / an explicit Straight / a new hold — not a flick.
## → the rid this player holds (any hand), or −1
func holding(id: int) -> int:
	for rid in rocks:
		for side in (rocks[rid].get("holds", {}) as Dictionary):
			if int(rocks[rid].holds[side].by) == id: return int(rid)
	return -1

func _modify3(id: int, move: String, feet: Vector3, fwd: Vector3) -> String:
	var free_only := move == "parry" or (move == "flick" and not FLICK_GROUNDED)   # Parry: no grounded process (RE §2.3)
	var rid := _pick(feet, fwd, look_cands(id), (func(r): return not _grounded(r)) if free_only else Callable())
	if rid < 0: return _no_target(rid)
	_touch(rocks[rid])
	if move in ["hold_left", "hold_right", "flick"] and _pose_of(id).is_empty(): return "no hand pose yet"
	if move == "flick" and holding(id) >= 0: return "holding a rock (a wrist flick never drops a hold)"   # (powers8d) Zeke 20:52
	var r: Dictionary = rocks[rid]
	var b: RigidBody3D = r.body
	_unfreeze_hitstop(r)
	var now := _now()
	if move != "explode": r.push_t = -1.0                                 # (a Disc taken before its forward push: no push)
	b.sleeping = false
	match move:
		"parry":
			if r.has("parry"):                                          # StopAndDontExecute: a 2nd Parry CANCELS the float
				_parry_end(r, "cancelled by a 2nd parry")
				_clog({"ev": "parry", "rid": rid, "kind": r.kind, "by": id, "cancel": true})
				return ""
			_drop_mods(r, "parried")
			b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO
			r.parry = {"by": id, "t0": now, "until": now + E.PARRY_S}
			_clog({"ev": "parry", "rid": rid, "kind": r.kind, "by": id, "at": b.global_position})
			print("[earth] PARRY %d %s by %d: FLOAT %.1f s" % [rid, r.kind, id, E.PARRY_S])
		"hold_left", "hold_right":
			var side := "left" if move == "hold_left" else "right"
			for orid in rocks.keys():                                    # one rock per hand: my old same-side hold elsewhere drops
				var o: Dictionary = rocks[orid]
				if orid != rid and o.has("holds") and o.holds.has(side) and int(o.holds[side].by) == id: _hold_end(o, side, "re-held elsewhere")
			if r.has("holds") and r.holds.has(side):                     # a 2nd SAME-side hold on this rock cancels the first
				_hold_end(r, side, "cancelled by %d's %s hold" % [id, side])
			if r.has("parry"): _parry_end(r, "held")
			if r.has("flick"): _flick_end(r, "held")
			var grounded := _grounded(r) and int(r.st) != St.SUMMONING
			if grounded and int(r.st) != St.RAIL:                       # a grounded rock slides on a ground rail (y locked)
				r.st = St.RAIL; r.rail_dir = fwd; r.rail_t = now
				b.freeze = false
				b.axis_lock_linear_y = true; b.axis_lock_angular_x = true; b.axis_lock_angular_y = true; b.axis_lock_angular_z = true
			if (r.get("holds", {}) as Dictionary).is_empty():
				b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO   # Hold clears velocity
			if not r.has("holds"): r.holds = {}
			var pose := _pose_of(id)
			var pt := E.hold_point(str(r.kind), pose.head, pose[side])
			if grounded: pt.y = b.global_position.y
			r.holds[side] = {"by": id, "t0": now, "grounded": grounded, "pt": pt, "vt": Vector3.ZERO}
			_clog({"ev": "hold", "rid": rid, "kind": r.kind, "by": id, "side": side, "grounded": grounded, "pt": pt, "at": b.global_position})
			print("[earth] HOLD %d %s by %d (%s hand%s) → point %s" % [rid, r.kind, id, side, ", grounded rail" if grounded else "", pt])
		"flick":
			if _grounded(r): _free(r)                                      # (7A FLICK_GROUNDED) the Wall/Pillar comes free
			for orid in rocks.keys():                                    # StopAndReplace: my old flick (any rock) ends
				var o: Dictionary = rocks[orid]
				if o.has("flick") and int(o.flick.by) == id: _flick_end(o, "replaced")
			if r.has("flick"): _flick_end(r, "replaced by %d" % id)
			if r.has("parry"): _parry_end(r, "flicked")
			for side in (r.get("holds", {}) as Dictionary).keys(): _hold_end(r, side, "flicked")
			var pose := _pose_of(id)
			var up_side := "right" if (pose.right as Vector3).y >= (pose.left as Vector3).y else "left"
			var pt := E.hold_point(str(r.kind), pose.head, pose[up_side])
			r.flick = {"by": id, "t0": now, "pt": pt, "vt": Vector3.ZERO, "ie": Vector3.ZERO, "iw": Vector3.ZERO, "fwd": fwd}
			_clog({"ev": "flick", "rid": rid, "kind": r.kind, "by": id, "pt": pt, "at": b.global_position})
			print("[earth] FLICK %d %s by %d → point %s" % [rid, r.kind, id, pt])
		"explode":
			r.explode = id
			_clog({"ev": "marked", "rid": rid, "kind": r.kind, "by": id})
			print("[earth] EXPLODE-MARK %d %s by %d (bursts when it breaks)" % [rid, r.kind, id])
	_gravity(r)
	if Net.online(): _push_now(r)
	return ""

## the holder's newest pose (world positions): tests → online the server's copy of their pose stream → offline me
const CROUCH_DROP := 0.8      ## m a desktop body's reach may drop below its head for a low hand (a VR body crouches instead)
func _pose_of(id: int) -> Dictionary:
	if test_poses.has(id): return test_poses[id]
	if Net.online():
		var ra = Net._remotes.get(id)
		if ra == null or not is_instance_valid(ra) or (ra._buf as Array).is_empty(): return {}
		var s: Array = ra._buf.back()
		if s.size() > 5 and int(s[5]) >= 0: return {}                    # riding a car: poses are in the car's frame (no hold)
		# (9HF-10, Zeke 11-29: desktop earth reached WAY too far) a non-VR hand is synthetic (Net.hand_reach floors it at 2.6 m): every
		# earth hand read (Hold / Flick point, rock hand-grab) gets a real ARM (Net.arm_reach), as a VR body has. Guard: earth_desk_reach_unit
		var hd: Vector3 = (s[1] as Transform3D).origin; var ar: float = Net.arm_reach(id)
		# (rockreach-1129) …but a VR body CROUCHES to reach a rock at its feet and a desktop body can't: a non-VR arm is measured from a
		# shoulder that may sink up to CROUCH_DROP below the head (only for hands below it), so a floor rock ~1.3 m ahead stays grabbable
		# (mp/rocklift7a R2) while a far / head-height reach stays capped (earth_desk_reach_unit R1–R3).
		var lo: float = hd.y - (CROUCH_DROP if str(Net.kinds.get(id, "")) != "vr" else 0.0)
		var arm := func(x: Transform3D) -> Vector3:
			var a := Vector3(hd.x, clampf(x.origin.y, lo, hd.y), hd.z)
			return a + (x.origin - a).limit_length(ar)
		return {"head": hd, "left": arm.call(s[2]), "right": arm.call(s[3]), "st": float(s[0]),
			"fwd": E.yaw_fwd(s[1])}   # st = the sender's stamp · fwd = their facing (DK-9-S flick whip)
	if id != int(Net.powers.my_key()): return {}
	if not _my_pose.is_empty() and _now() - float(_my_pose.t) < 0.5: return _my_pose
	var p = Net.world.player if Net.world else null
	if p != null and p.has_method("get_pose"):
		var g: Dictionary = p.get_pose()
		if g.get("left") is Transform3D and g.get("right") is Transform3D:
			return {"head": (g.head as Transform3D).origin, "left": (g.left as Transform3D).origin, "right": (g.right as Transform3D).origin, "fwd": E.yaw_fwd(g.head)}
	return {}

## gravity is off while a rock floats (Parry), is held free, or flicked (RUMBLE's anti-gravity)
func _gravity(r: Dictionary) -> void:
	var b = r.get("body")
	if not is_instance_valid(b): return
	var anti := r.has("parry") or r.has("flick")
	for side in (r.get("holds", {}) as Dictionary): if not bool(r.holds[side].grounded): anti = true
	var g := 0.0 if anti else 1.0
	var driven := r.has("holds") or r.has("flick")                       # a PD-driven rock must never sleep (it would stop
	(b as RigidBody3D).can_sleep = not driven                             # following the hand while it sits still at the point)
	if (b as RigidBody3D).gravity_scale != g:
		(b as RigidBody3D).gravity_scale = g
		if not (b as RigidBody3D).freeze: (b as RigidBody3D).sleeping = false   # a rock that slept while floating must FALL now

## the E3 modifiers' per-tick work (server): Parry's float + break, the Hold PD + its 8 m/s throw, the Flick PID + 3.5 m break
func _mods_tick(r: Dictionary, now: float, dt: float) -> void:
	var b: RigidBody3D = r.body
	var kind := str(r.kind)
	if r.has("parry"):
		if now >= float(r.parry.until): _parry_end(r, "3 s up")
		elif now - float(r.parry.t0) > 0.03 and E.parry_breaks(b.linear_velocity): _parry_end(r, "moved %.2f m/s" % b.linear_velocity.length())
	if r.has("holds") and E.TIGHT_HOLD: _hold_tight(r, kind, dt)
	elif r.has("holds"):
		if E.hold_throws(b.linear_velocity): _throw(r, "hit 8 m/s")
		else:
			for side in (r.holds as Dictionary).keys():
				var h: Dictionary = r.holds[side]
				var pose := _pose_of(int(h.by))
				if pose.is_empty(): _hold_end(r, side, "holder gone"); continue
				var pt := E.hold_point(kind, pose.head, pose[side])
				if bool(h.grounded): pt.y = b.global_position.y
				var vraw := (pt - (h.pt as Vector3)) / maxf(dt, 1e-4)
				h.vt = (h.vt as Vector3).lerp(vraw, 1.0 - exp(-dt / 0.06)); h.pt = pt
				var e := pt - b.global_position
				if e.length() > E.HOLD_LOST_R: _hold_end(r, side, "lost (%.1f m)" % e.length()); continue
				b.linear_velocity += PhysSafe.vel(E.hold_dv(kind, e, (h.vt as Vector3) - b.linear_velocity, dt, bool(h.grounded)), "earth_casts.gd:_mods_tick")
			if r.has("holds") and E.hold_throws(b.linear_velocity): _throw(r, "hit 8 m/s")
	if r.has("flick"):
		var f: Dictionary = r.flick
		var pose := _pose_of(int(f.by))
		if pose.is_empty(): _flick_end(r, "flicker gone")
		else:
			var up_side := "right" if (pose.right as Vector3).y >= (pose.left as Vector3).y else "left"
			var lo_side := "left" if up_side == "right" else "right"
			var pt := E.hold_point(kind, pose.head, pose[up_side])
			var vraw := (pt - (f.pt as Vector3)) / maxf(dt, 1e-4)
			f.vt = (f.vt as Vector3).lerp(vraw, 1.0 - exp(-dt / 0.06)); f.pt = pt
			# (solid9-1123 DK-9-S) the WHIPLASH: the steering hand's swing relative to the head (new pose samples only, as _hold_tight)
			var now_s := _now()
			var hand_rel: Vector3 = (pose[up_side] as Vector3) - (pose.head as Vector3)
			if not f.has("hr") or str(f.get("hs", "")) != up_side: f.hr = hand_rel; f.hr_t = now_s; f.hv = Vector3.ZERO; f.hs = up_side
			var st_now: float = float(pose.get("st", float(pose.get("t", now_s))))
			var sdt := now_s - float(f.hr_t)
			if st_now != float(f.get("st", -INF)) and sdt > 1e-4:
				f.hv = (f.hv as Vector3).lerp((hand_rel - (f.hr as Vector3)) / sdt, 1.0 - exp(-sdt / 0.05)); f.hr = hand_rel; f.hr_t = now_s
			elif sdt > 0.1: f.hv = Vector3.ZERO; f.hr_t = now_s
			f.st = st_now
			var e := pt - b.global_position
			if now_s - float(f.t0) > 0.15 and E.flick_whip(f.hv, pose.get("fwd", f.fwd)):
				_release(r, "flick", "whip %.1f m/s" % (f.hv as Vector3).length()); _gravity(r); return
			if e.length() > E.FLICK_BREAK_R: _flick_end(r, "3.5 m away (%.2f m)" % e.length())
			else:
				f.ie = ((f.ie as Vector3) + e * dt).limit_length(E.PID_I_MAX)
				if E.TIGHT_HOLD: b.linear_velocity = PhysSafe.vel(E.tight_v(kind, b.linear_velocity, e, f.vt, dt, E.FLICK_TAU), "earth_casts.gd:_mods_tick")   # (7A) tighter
				else: b.linear_velocity += PhysSafe.vel(E.flick_dv(kind, e, (f.vt as Vector3) - b.linear_velocity, f.ie, dt), "earth_casts.gd:_mods_tick")
				var want := E.flick_basis(pose[lo_side], pose[up_side], f.fwd)
				var err := E.rot_err(b.global_basis, want)
				f.iw = ((f.iw as Vector3) + err * dt).limit_length(E.PID_I_MAX)
				b.angular_velocity += PhysSafe.vel(E.flick_dw(err, b.angular_velocity, f.iw, dt), "earth_casts.gd:_mods_tick")
	_gravity(r)

func _throw(r: Dictionary, why: String) -> void:
	var b: RigidBody3D = r.body
	var v := b.linear_velocity
	for side in (r.holds as Dictionary).keys(): _hold_end(r, side, why)
	_clog({"ev": "thrown", "rid": r.rid, "kind": r.kind, "v": v, "speed": snappedf(v.length(), 0.01)})
	print("[earth] THROW %d %s at %.2f m/s %s" % [r.rid, r.kind, v.length(), v])

func _hold_end(r: Dictionary, side: String, why: String) -> void:
	if not r.has("holds") or not (r.holds as Dictionary).has(side): return
	var h: Dictionary = r.holds[side]
	(r.holds as Dictionary).erase(side)
	if (r.holds as Dictionary).is_empty(): r.erase("holds")
	var b = r.get("body")
	if bool(h.grounded) and int(r.st) == St.RAIL and is_instance_valid(b):   # the rail slides on by itself (drag, re-ground)
		var v := (b as RigidBody3D).linear_velocity; v.y = 0.0
		if v.length() > 1e-3: r.rail_dir = v.normalized()
		r.rail_t = _now()
	_gravity(r)
	_clog({"ev": "hold_end", "rid": r.rid, "side": side, "by": h.by, "why": why, "held_s": snappedf(_now() - float(h.t0), 0.01)})
	print("[earth] HOLD END %d %s hand of %d: %s" % [r.rid, side, h.by, why])

func _flick_end(r: Dictionary, why: String) -> void:
	if not r.has("flick"): return
	var f: Dictionary = r.flick
	r.erase("flick")
	_gravity(r)
	_clog({"ev": "flick_end", "rid": r.rid, "by": f.by, "why": why})
	print("[earth] FLICK END %d (by %d): %s" % [r.rid, f.by, why])

func _parry_end(r: Dictionary, why: String) -> void:
	if not r.has("parry"): return
	var p: Dictionary = r.parry
	r.erase("parry")
	_gravity(r)
	_clog({"ev": "parry_end", "rid": r.rid, "why": why, "float_s": snappedf(_now() - float(p.t0), 0.01)})
	print("[earth] PARRY END %d: %s after %.2f s" % [r.rid, why, _now() - float(p.t0)])

## every manipulation on a rock ends (Stomp; a new Parry)
func _drop_mods(r: Dictionary, why: String) -> void:
	for side in (r.get("holds", {}) as Dictionary).keys(): _hold_end(r, side, why)
	_flick_end(r, why)
	_parry_end(r, why)

# ================================================================ E4 MOVEMENT: Jump, Dash, Sprint (earthE4-1114, list: none)
## Numbers + pure maths: earth_power.gd E4 block (RUMBLE's own data). WHO MOVES THE BODY: every client owns its own body (LUMEN's
## rule — fire's knock, the recoil), so Jump/Dash are applied by the CASTER's client. Server-validated like E1–E3: the cast
## (the pose snapshot) goes through _server_cast — earth, calibration, reach, head-where-the-server-saw-it, cooldown, THE SAME
## recognizer, ground under the feet — plus: not airborne, not knocked (the server's stun copy). The caster PREDICTS (applies
## at once — RUMBLE moved Jump/Dash to the client in v0.4 for zero ping; it is the player's own intent, so no comfort rule is
## broken); a REFUSAL comes back as _move_refused (a Dash rail still running stops; a Jump already taken can't be taken back —
## yanking the camera down would be worse — it's logged on the server as a refusal). CLIENT_PREDICT = false ⇒ the client waits
## for the server's _move_go instead (one round trip late). Offline the server check runs first (no latency to hide).
## The server's head-plausibility budget (net.gd POSE PLAUSIBILITY) still caps how fast any body may travel.
## Sprint is client-only (RUMBLE: no stack process) — a multiplier on my stick speed, capped at my avatar's own sprint.
const CLIENT_PREDICT := true
var rail := {}                         ## client: my Dash rail {axis, speed, from, t, back_t, last, move} — {} = not railed
var sprint_f := 0.0                    ## client: RUMBLE's sprint factor 0 … 2.4
var _sprint_timer := 0.0
var _sprint_heading := Vector3.ZERO
var moves: Array = []                  ## client tests: {move, how: predicted|granted|refused, dv, at}
var move_fx: Array = []                ## client: other players' Jump/Dash dust the server told me about ({id, move, at})
var _stun_until := {}                  ## server: id -> seconds (from _knock)

## the client's own gate before a movement cast is even sent (the server repeats it)
func _move_ok_here(move: String, on_ground: bool) -> bool:
	if movement_off(): _clog({"ev": "move_skip", "move": move, "why": "knocked"}); return false
	if not on_ground: _clog({"ev": "move_skip", "move": move, "why": "airborne"}); return false
	return true

## server (offline: me) — the Jump/Dash part of _server_cast: "" = granted
func _move(id: int, move: String, feet: Vector3, fwd: Vector3, airborne: bool) -> String:
	if airborne: return "airborne"
	if _now() < float(_stun_until.get(id, 0.0)): return "knocked"
	_clog({"ev": "move", "id": id, "move": move, "at": feet, "fwd": fwd})
	if move == "jump" and LAUNCH_JUMP:                                     # (7A) a real rock pillar rises under the jumper
		var hv: Vector3 = head_v(id) if Net.online() else (_my_body().velocity if _my_body() != null and "velocity" in _my_body() else Vector3.ZERO)
		_jump_pillar(id, feet, hv)
	print("[earth] MOVE %s by %d at %s fwd %s" % [move, id, feet, fwd])
	if not Net.online(): _move_apply(move, fwd, "granted")
	elif Net.is_server:
		for pid in Net.names:
			if int(pid) != id: _move_fx_down.rpc_id(int(pid), id, move, feet)
		if not CLIENT_PREDICT and Net.names.has(id): _move_go.rpc_id(id, move, fwd)
	if not _headless: PowerFx.puff(_world(), feet + Vector3.UP * 0.05, Color(0.55, 0.4, 0.25), 1)
	return ""

@rpc("authority", "reliable")
func _move_go(move: String, fwd: Vector3) -> void:
	if move in E.MOVEMENT and fwd.is_finite(): _move_apply(move, fwd, "granted")

@rpc("authority", "reliable")
func _move_refused(move: String, why: String) -> void:
	moves.append({"move": move, "how": "refused", "why": why, "t": _now()})
	print("[earth] my %s was refused by the server: %s" % [move, why])
	if not rail.is_empty() and str(rail.move) == move: _rail_end("refused")

@rpc("authority", "reliable")
func _move_fx_down(id: int, move: String, at: Vector3) -> void:
	if not at.is_finite(): return
	move_fx.append({"id": id, "move": move, "at": at})
	if move_fx.size() > 32: move_fx.pop_front()
	if not _headless: PowerFx.puff(_world(), at + Vector3.UP * 0.05, Color(0.55, 0.4, 0.25), 1)

## my body: (rig_xr) .body = the XR Tools PlayerBody, (player_flat) a CharacterBody3D — the recoil's lookup
var test_body: Node = null             ## tests: a body to move instead of Net.world.player's
var move_body: Node = null             ## the XR body physics_movement drove this tick (power_web_vr sets it before local_tick)
var _move_body_t := -1e9
func set_move_body(b: Node) -> void: move_body = b; _move_body_t = _now()
func _my_body() -> Node:
	if test_body != null and is_instance_valid(test_body): return test_body
	if move_body != null and is_instance_valid(move_body) and _now() - _move_body_t < 0.5: return move_body
	var p = Net.world.player if Net.world else null
	if p == null: return null
	if p is CharacterBody3D: return p
	var b = p.get("body")
	return b if b != null and "velocity" in b else null

## apply a Jump / Dash to MY body (predicted, granted)
func _move_apply(move: String, fwd: Vector3, how: String) -> void:
	var b := _my_body()
	var at: Vector3 = (b as Node3D).global_position if b is Node3D else Vector3.ZERO
	var dv := Vector3.ZERO
	if move == "jump":
		var p = Net.world.player if Net.world else null
		var ts = p.get("tracking_scale") if p else null
		dv = E.jump_dv(float(ts) if ts != null else 1.0)
		if LAUNCH_JUMP:                                                      # (7A) the rock PILLAR launch: +1 m, tilted with the run
			var hv0: Vector3 = b.velocity if b != null and "velocity" in b else Vector3.ZERO
			dv = E.jump_launch_dv(float(ts) if ts != null else 1.0, hv0)
			EarthSfx.play(self, "launch", at)
			if jump_mode() == "shove" and b != null:                         # (Zeke 11-16) SHOVE: no set speed — the pillar pushes me
				var sp: Dictionary = E.shove_profile()
				dv = E.pillar_axis(hv0) * float(sp.v)                        # what the push will have given me (moves[] / tests)
				_shove = {"body": b, "t": 0.0, "dir": E.pillar_axis(hv0), "v": float(sp.v), "tc": float(sp.t_contact), "te": float(sp.t_end), "max_vy": 0.0}
				_clog({"ev": "shove", "v": snappedf(float(sp.v), 0.01)})
				b = null                                                     # (no instant Δv below)
		_rail_end("jump")                                                    # ClearActiveRails
		if b: b.velocity += dv
	elif move == "dash":
		dv = E.dash_dv(fwd)
		_rail_end("override")                                                # a new rail replaces the old one (RailOverride)
		if DASH_HOLD: dv = dv.normalized() * E.DASH_BURST_V                  # (7A) the big shove from behind
		if b != null: rail = {"axis": dv.normalized(), "speed": dv.length(), "from": at, "t": 0.0, "back_t": 0.0, "last": at, "move": move, "body": b, "held": true, "held_t": _now()}
		EarthSfx.play(self, "dash", at)
		if not _headless: _dash_burst(at, dv.normalized(), 1.0)
		if b:                                                                # the horizontal velocity IS the rail's now
			var vy: float = b.velocity.y
			b.velocity = dv + Vector3.UP * vy
	moves.append({"move": move, "how": how, "dv": dv, "at": at, "t": _now()})
	if moves.size() > 64: moves.pop_front()
	print("[earth] %s %s: Δv %s at %s" % [how, move, dv, at])

func _rail_end(why: String) -> void:
	if rail.is_empty(): return
	var b := _my_body()
	var at: Vector3 = (b as Node3D).global_position if b is Node3D else Vector3.ZERO
	var along: float = (at - (rail.from as Vector3)).dot(rail.axis) if b else -1.0
	_clog({"ev": "rail_end", "why": why, "along": along, "t": float(rail.t)})
	print("[earth] dash rail ended: %s after %.2f m, %.2f s" % [why, along, float(rail.t)])
	rail = {}

## the movement code calls this every physics tick with ITS body: → the horizontal rail velocity, or null (not railed, not the
## body that dashed, or it just detached). The caller keeps its own vertical (gravity, the floor) — the rail is level (RUMBLE:
## Horizontal 1).
func rail_velocity(body: Node3D, dt: float):
	if rail.is_empty() or dt <= 0.0 or body != rail.get("body"): return null
	var pos: Vector3 = body.global_position
	var meas: float = (pos - (rail.last as Vector3)).dot(rail.axis) / dt if float(rail.t) > 0.0 else float(rail.speed)
	rail.last = pos
	if DASH_HOLD and str(rail.get("move", "")) == "dash":                 # (7A) burst, then HELD = it keeps going, tapering
		var held := bool(rail.get("held", false)) and _now() - float(rail.get("held_t", -1e9)) < 0.1 and float(rail.t) < E.DASH_HOLD_MAX_S   # a stale "held" (no recognizer tick: power switched, menu) never keeps a dash going
		rail.speed = E.dash_speed(float(rail.t), held)
		var along_now: float = (pos - (rail.from as Vector3)).dot(rail.axis)
		if held: rail.len = maxf(E.DASH_RAIL_M, along_now + 1.0); rail.max_s = E.DASH_HOLD_MAX_S + 0.1
		elif float(rail.get("len", E.DASH_RAIL_M)) > E.DASH_RAIL_M: rail.len = maxf(E.DASH_RAIL_M, along_now + 0.3)   # let go: ends just ahead
		if not _headless and fmod(float(rail.t), 0.12) < dt: _dash_burst(pos, rail.axis, 0.6 if held else 0.0)
	var r: Array = E.rail_step(rail, pos, meas, dt)
	if r[0] == null:
		_rail_end(str(r[1])); return null
	return r[0]

## one sprint tick (from local_tick): stepped = a sprint pose (either side) was struck this tick
func _sprint_tick(dt: float, head: Transform3D, stepped: bool) -> void:
	var fwd := E.yaw_fwd(head)
	if stepped:
		_sprint_timer = E.SPRINT_DECEL_AFTER; _sprint_heading = fwd
		_clog({"ev": "sprint_step", "f": sprint_f})
		EarthSfx.play(self, "footfall", Vector3(head.origin.x, (float(_snaps.back()[4]) if not _snaps.is_empty() else head.origin.y - 1.6), head.origin.z))   # (d7b-sounds-1115, on 7A EarthSfx — i7bc) an earth-sprint footfall
	var ok: bool = _sprint_heading != Vector3.ZERO and fwd.dot(_sprint_heading) >= E.SPRINT_HEADING_DOT
	var r: Array = E.sprint_step(sprint_f, _sprint_timer, dt, ok)
	sprint_f = r[0]; _sprint_timer = r[1]

## the stick-speed multiplier the movement code applies (1 = walking as normal)
func sprint_mult() -> float: return E.sprint_mult(sprint_f) * (E.SURF_SPEED_X if surfing else 1.0)   # (fb8b DK-D8-11) surfing ≈ 2×

# ---------------------------------------------------------------- E5 (earthE5-1114): riding rocks + flight
var _hv := {}                          ## server: id -> {p, t, v} each player's head velocity (from the pose stream; changes only)
var _cap_log_t := {}                   ## server: rid -> seconds of the last "ride_cap" log line (one a second)

## the server's estimate of each head's velocity: a stream sample is new when the head moved; v = Δp / Δt between samples
func _head_vel(heads: Dictionary, now: float) -> void:
	for id in heads:
		var p: Vector3 = heads[id]
		var h: Dictionary = _hv.get(id, {})
		if h.is_empty(): _hv[id] = {"p": p, "t": now, "v": Vector3.ZERO}; continue
		if p == (h.p as Vector3): continue
		var dt := now - float(h.t)
		var v := (p - (h.p as Vector3)) / dt if dt > 1e-4 else (h.v as Vector3)
		if dt > E.HEAD_V_GAP_S or v.length() > E.HEAD_V_TELEPORT: v = Vector3.ZERO   # a gap / a teleport / a respawn is not a fall
		h.v = v
		h.p = p; h.t = now
	for id in _hv.keys(): if not heads.has(id): _hv.erase(id)

func head_v(id: int) -> Vector3: return (_hv.get(id, {}) as Dictionary).get("v", Vector3.ZERO)

## who stands on this rock (server), the mount rule, the Disc's no-lift rule, the ridden comfort cap. false = the rock broke.
func _ride_tick(r: Dictionary, heads: Dictionary, now: float) -> bool:
	var b: RigidBody3D = r.body
	var old: Dictionary = r.get("riders", {})
	var nw := {}
	if int(r.st) != St.SUMMONING:
		var lag := Vector2(b.linear_velocity.x, b.linear_velocity.z).length() * E.RIDE_LAG_S
		var bn: Dictionary = r.get("beneath", {})                     # ids this rock came UP into: launched by it, never its riders
		for id in heads:
			if not E.on_top(str(r.kind), b.global_position, heads[id], lag if old.has(id) else 0.0): bn.erase(id); continue
			if not old.has(id) and not b.freeze and now - float((r.get("left", {}) as Dictionary).get(id, -1e9)) >= E.REMOUNT_S \
				and (bn.has(id) or E.rises_into(head_v(int(id)), b.linear_velocity)):
				# a rock coming up under him / past him is never a mount — and once it has, it stays a launch while he's over it: the
				# pop carries him UP WITH it, so the next tick's relative speed is ~0 and he'd "mount" a Disc that then lift-breaks
				# under him (mp/earth2mp K5: the Disc spawned under the Watcher, launched him +10 m/s, "a disc can't lift you")
				bn[id] = true; continue
			if not old.has(id) and not b.freeze and E.lifts_off(head_v(int(id)), b.linear_velocity): continue   # flying UP off it
			nw[id] = old.get(id, now)
		r.beneath = bn
	var moving := not b.freeze
	var left: Dictionary = r.get("left", {})                            # rider id -> seconds he stepped off (the re-land grace)
	for id in nw:
		if old.has(id): continue
		var hv := head_v(int(id))
		var same_ride := now - float(left.get(id, -1e9)) < E.REMOUNT_S   # a bounce / a hop: the same ride, never a new mount
		if moving and not same_ride and E.mount_breaks(hv, b.linear_velocity):
			_clog({"ev": "mount_break", "rid": r.rid, "kind": r.kind, "rider": id, "rel_vy": snappedf(hv.y - b.linear_velocity.y, 0.01)})
			print("[earth] FEET BROKE rock %d (%s): player %d landed %.1f m/s onto it" % [r.rid, r.kind, id, b.linear_velocity.y - hv.y])
			_end(int(r.rid), "feet broke it")
			return false
		_clog({"ev": "ride_on", "rid": r.rid, "kind": r.kind, "rider": id, "st": ST_NAMES[int(r.st)]})
		print("[earth] RIDE %d stands on rock %d (%s) · head %s v %s · rock %s v %s · %s" % [id, r.rid, r.kind, heads[id], head_v(int(id)),
			b.global_position, b.linear_velocity, ST_NAMES[int(r.st)]])
	for id in old:
		if not nw.has(id):
			_clog({"ev": "ride_off", "rid": r.rid, "rider": id, "rode_s": snappedf(now - float(old[id]), 0.01)})
			left[id] = now
	r.left = left
	r.riders = nw
	if nw.is_empty() or not moving: return true
	var v := b.linear_velocity
	if str(r.kind) in E.DISC_LIKE and v.y > E.DISC_LIFT_BREAK_V and now - float(r.born) > 0.5:
		_clog({"ev": "disc_lift_break", "rid": r.rid, "vy": snappedf(v.y, 0.01)})
		_end(int(r.rid), "a disc can't lift you")
		return false
	var c := E.ride_cap(v, r.has("holds") or r.has("flick"))
	if not c.is_equal_approx(v):
		b.linear_velocity = PhysSafe.vel(c, "earth_casts.gd:_ride_tick")
		if now - float(_cap_log_t.get(r.rid, -1e9)) > 1.0:
			_cap_log_t[r.rid] = now
			_clog({"ev": "ride_cap", "rid": r.rid, "from": v, "to": c})
	return true

## (server, tests) the rock a player stands on, or -1
func riding_rock(id: int) -> int:
	for rid in rocks:
		if (rocks[rid].get("riders", {}) as Dictionary).has(id): return int(rid)
	return -1

## (server, tests) a rock's riders
func riders_of(rid: int) -> Array: return (rocks.get(rid, {}).get("riders", {}) as Dictionary).keys()

# ---- the rider's own client: what carries me
var riding := {}                       ## client: the rock under MY feet {rid, since, shed, v} — {} = on the ground / in the air
var rides: Array = []                  ## client tests: {ev: on/off/shed, rid, t}
var _carry_prev := {}                  ## node instance id -> [origin, basis, t]

## XR Tools' PlayerBody asks this with its ground node every tick: null = not an earth rock (XR Tools' own rule), else the
## velocity the rock carries me with — its LINEAR velocity (a look: the change of its origin; a server rock: its body),
## never the velocity of the point under my foot (that's spin — it would swing the camera), zero while it spins > 90°/s (shed).
func ride_carry(ground: Node, dt: float, body: Node = null):
	var mine := body == null or body == _my_body()                     # only MY moving body owns `riding` (a 2nd body — the probe
	if ground == null or not is_instance_valid(ground) or not ground.has_meta("earth_rid") or not (ground is Node3D):   # world's desktop
		if mine: ride_none()                                            # player — must not wipe it)
		return null
	var g := ground as Node3D
	var v := Vector3.ZERO; var w := Vector3.ZERO
	if ground is RigidBody3D:
		v = (ground as RigidBody3D).linear_velocity; w = (ground as RigidBody3D).angular_velocity
	else:
		var k := g.get_instance_id()
		var prev: Array = _carry_prev.get(k, [])
		if not prev.is_empty() and dt > 1e-4:
			v = (g.global_position - (prev[0] as Vector3)) / dt
			var dq: Quaternion = g.global_basis.get_rotation_quaternion() * (prev[1] as Quaternion).inverse()
			w = dq.get_axis() * dq.get_angle() / dt if dq.get_angle() > 1e-5 else Vector3.ZERO
		_carry_prev = {k: [g.global_position, g.global_basis.get_rotation_quaternion()]}
	var c: Array = E.carry(v, w)
	if mine: _ride_note(int(ground.get_meta("earth_rid")), bool(c[1]), c[0])
	return c[0]

## the desktop body / tests: what's under `body` → the rock's STEP this tick (its linear displacement; zero = none / shed / not
## my body). player_flat moves itself by it (the elevator / sky-car pattern): city_skylanes strips BODY_BLOCK from the desktop
## body's platform layers every tick, so the engine's moving-floor carry can't be relied on (mp/earth5mp, first run).
func ride_step(body: Node3D, dt: float) -> Vector3:
	if body != _my_body(): return Vector3.ZERO                          # (not the body I move)
	if rocks.is_empty() or body == null or not body.is_inside_tree():
		ride_none(); return Vector3.ZERO
	var space := body.get_world_3d().direct_space_state
	var p := body.global_position
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.15, p + Vector3.DOWN * (0.45 if not riding.is_empty() else 0.25), Layers.BODY_BLOCK | ROCK)
	if body is CollisionObject3D: q.exclude = [(body as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty() or not (hit.collider as Node).has_meta("earth_rid") or (hit.normal as Vector3).y < 0.5: ride_none(); return Vector3.ZERO
	var c = ride_carry(hit.collider, dt, body)
	return (c as Vector3) * dt if c is Vector3 else Vector3.ZERO

## (kept for the unit rider) note what's under body
func ride_probe(body: Node3D) -> void: ride_step(body, get_physics_process_delta_time())

func _ride_note(rid: int, shed: bool, v: Vector3) -> void:
	if riding.is_empty() or int(riding.rid) != rid:
		ride_none()
		riding = {"rid": rid, "since": _now(), "shed": false, "v": v}
		rides.append({"ev": "on", "rid": rid, "t": _now()}); _clog({"ev": "my_ride_on", "rid": rid})
	if shed and not bool(riding.shed):
		rides.append({"ev": "shed", "rid": rid, "t": _now()}); _clog({"ev": "my_ride_shed", "rid": rid})
		print("[earth] rock %d spins too fast — it sheds me" % rid)
	riding.shed = shed; riding.v = v
	if rides.size() > 64: rides.pop_front()

func ride_none() -> void:
	if riding.is_empty(): return
	rides.append({"ev": "off", "rid": riding.rid, "t": _now()}); _clog({"ev": "my_ride_off", "rid": riding.rid, "rode_s": _now() - float(riding.since)})
	riding = {}; _carry_prev = {}

# ================================================================ 7A (e7a-earth-1115, list: 7A) — Zeke's 6C headset test 11-15
## Numbers + pure maths: earth_power.gd 7A block. Raw notes: IRIS scratch/helpers/vrtest_6c_1115.md 21:31–22:2x.
const LAUNCH_JUMP := true              ## Jump = a rock pillar launch (+1 m, run-tilted) — not an invisible boost (21:34)
const DASH_HOLD := true                ## Dash = a burst, then holdable + tapering (22:06)
const SOLID_TO_HANDS := true           ## rocks are solid to HANDS (21:43): client looks + the offline body also on ROCK_HANDS [grab: owed]
const ROCK_HANDS := 1 << 3             ## L4: scanned by XR Tools hands (HAND_MASK = L1-5 …) + locomotion (L1-10), NOT by props / rays /
                                       ## bullets — so a kinematic rock look never shoves a prop (PROPS would have) and no prop code
                                       ## meets an AnimatableBody where it expects a RigidBody prop. Nothing else uses L4 (grep 11-15); it is
                                       ## XR Tools' default "wall walking" layer — LUMEN has no wall-walk / grapple movement (grep 11-15).
## (rq7a-1116) EVERY layer a client rock look carries — and the rider strips ALL of them (+ ROCK) from his body's platform layers
## (player_flat._earth_ride_note): ride_step is the ONE carry on a rock. 7A added ROCK_HANDS to the looks but the rider stripped only
## BODY_BLOCK, so the engine's moving-floor carry rode L4 ON TOP of ride_step — carried twice, he ran off the front of a railed
## Cube (mp/earth5mp K3/K4: rode 14.25 m on a 10.73 m slide, off it at 3.3 s, then it sank). Guard: unit/earth_ride_layers_unit.
const LOOK_LAYERS := Layers.BODY_BLOCK | (ROCK_HANDS if SOLID_TO_HANDS else 0)
const RIDE_STRIP := LOOK_LAYERS | ROCK  ## what a rider's body never takes an engine platform carry from
const BREAK_WHYS := ["broke", "exploded", "hit scenery", "feet broke it", "a disc can't lift you"]
const SINK_REST_V := 0.5               ## a rock past its life sinks only once it moves slower than this (never "sinks" mid-air) …
const SINK_WAIT_S := 4.0               ## … or this long after its life ran out, whatever it's doing
const HOLD_KEEP_K := 2.6              ## a Hold is KEPT while the holding hand is within 2.6 × its match radius (~0.65 m) of the pose
const FLICK_GROUNDED := true           ## a Flick takes a GROUNDED rock too (frees it) — "all modifiers fail on walls" (22:01)
var _look := {}                        ## server: this cast's {eye, dir} (the caster's head forward, WITH pitch) — {} = none
var _my_head := Transform3D()          ## client: my head this tick (the look outline)
var _kept := {}                        ## client: my Hold/Flick casts that are being KEPT: move -> {t, out} (out = when the pose left)
var releases: Array = []               ## tests: {side, rid, v, why} every throw-release the server did

# ---------------------------------------------------------------- lifetime + sink (server)
## → true = the rock is sinking (or just ended) this tick: skip the rest of its tick
func _life_tick(r: Dictionary, now: float) -> bool:
	var b: RigidBody3D = r.body
	if r.has("sink"):
		var sk: Dictionary = r.sink
		var k := clampf((now - float(sk.t0)) / float(sk.s), 0.0, 1.0)
		b.global_position = (sk.from as Vector3) + Vector3.DOWN * float(sk.depth) * k
		r.moved = true
		if k >= 1.0: _end(int(r.rid), "sank")
		return true
	# (DK-D8-7) IN USE = touched NOW: held / flicked / parried / hand-grabbed / stood on / a palm on it ⇒ the timer restarts every
	# tick, so it gets the FULL LIFE_S after the last use ends (it never sinks mid-use, and never right after it either)
	if int(r.st) == St.SUMMONING or r.has("holds") or r.has("flick") or r.has("parry") or r.has("hgrabs"): r.touch_t = now; return false
	if not (r.get("riders", {}) as Dictionary).is_empty(): r.touch_t = now; return false   # never sink under someone standing on it
	if _palm_on(r, now): r.touch_t = now; return false
	var left := E.life_left(maxf(float(r.born), float(r.get("touch_t", -INF))), now, float(r.get("life", E.LIFE_S)))
	if left > 0.0: return false
	if not b.freeze and b.linear_velocity.length() > SINK_REST_V and left > -SINK_WAIT_S: return false   # still flying/rolling:
	_sink(r, E.SINK_S)                                                    # it sinks once it has come to rest (≤ 4 s more)
	return true

## (DK-D8-7) a player's palm on the rock (any player — the server's copy of their pose stream), sampled every PALM_CHECK_S per
## rock (cheap: 2 palms × players). Sampled ALL the time, not only near the end — the timer must restart from the LAST contact
## (earth_8b_unit B1 caught a palm-only-in-the-last-second version: the Ball sank LIFE_S after the last CHECK).
const PALM_CHECK_S := 0.2
var test_palm_ids: Array = []          ## tests: the player ids whose palms are checked (default: everyone the server sees)
func _palm_on(r: Dictionary, now: float) -> bool:
	if now - float(r.get("palm_t", -1e9)) < PALM_CHECK_S: return false
	r.palm_t = now
	var b: RigidBody3D = r.body
	var ids: Array = test_palm_ids if not test_palm_ids.is_empty() else ((Net.names.keys() if Net.online() else [int(Net.powers.my_key())]) + test_poses.keys())
	for id in ids:
		var pz := _pose_of(int(id))
		for side in ["left", "right"]:
			if pz.get(side) is Vector3 and E.palm_touches(str(r.kind), b.global_transform, pz[side]): return true
	return false

## start the sink: kinematic, no collisions with anything (it melts into the ground), straight down by its own height
func _sink(r: Dictionary, s: float) -> void:
	var b: RigidBody3D = r.body
	_drop_mods(r, "sinking")
	b.axis_lock_linear_y = false
	b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; b.freeze = true
	b.collision_layer = 0; b.collision_mask = 0
	r.sink = {"t0": _now(), "s": s, "from": b.global_position, "depth": E.half_h(str(r.kind)) * 2.0 + 0.15}
	_clog({"ev": "sink", "rid": r.rid, "kind": r.kind, "age": snappedf(_now() - float(r.born), 0.01)})
	print("[earth] SINK %d %s after %.1f s" % [r.rid, r.kind, _now() - float(r.born)])
	EarthSfx.play(self, "sink", b.global_position)

# ---------------------------------------------------------------- stacking (server)
## (rk7a) WHERE a structure goes — RUMBLE's rules (earth_power.gd §RUMBLE STACKING): GROUNDED kinds sample the FLOOR only (WORLD;
## standing on a rock the sample reaches the floor under it) and rise from it, lifting whatever stands there (the carry);
## DISC/BALL sample rock TOPS too (a Ball on a Wall, a Disc on a Pillar), slid into the top's footprint.
## Returns {y} (INF = no ground) + {on: rid, on_kind, xz} when it lands on a rock.
func _stack_ground(kind: String, xz: Vector3, feet: Vector3) -> Dictionary:
	if bool(E.spec(kind).grounded):
		var down := feet.y - E.GROUND_PROBE_DOWN
		var under := _ground_y(feet + Vector3.UP * 0.3, feet.y - 0.6)          # what my feet stand on (rocks count: RUMBLE's Move bit)
		var under_w := _ground_y(feet + Vector3.UP * 0.3, feet.y - 0.6, Layers.WORLD)
		if under != INF and under_w == INF: down -= E.RIDE_PROBE_EXTRA          # on a rock: reach the floor beneath it
		return {"y": _ground_y(Vector3(xz.x, feet.y + E.GROUND_PROBE_UP, xz.z), down, Layers.WORLD)}
	var gy := _ground_y(Vector3(xz.x, feet.y + E.GROUND_PROBE_UP, xz.z), feet.y - E.GROUND_PROBE_DOWN)
	var hit := _rock_top(Vector3(xz.x, feet.y + E.STACK_PROBE_UP, xz.z), (gy if gy != INF else feet.y - E.GROUND_PROBE_DOWN) - 0.01)
	if hit.is_empty(): return {"y": gy}
	var q: Dictionary = rocks[int(hit.rid)]
	var qb: Node3D = q.body
	var at := E.stack_place(str(q.kind), qb.global_transform, kind, hit.at)
	var top := _rock_top(Vector3(at.x, feet.y + E.STACK_PROBE_UP, at.z), float(hit.at.y) - 0.3)   # re-sample at the slid point
	if top.is_empty() or int(top.rid) != int(hit.rid): return {"y": gy}
	return {"y": float(top.at.y), "on": int(hit.rid), "on_kind": str(q.kind), "xz": Vector3(at.x, feet.y, at.z)}

const STACK_REST_V := 1.0               ## [inf] a rock moving faster than this is not a top to spawn on
## the highest stackable earth-rock top under p (ROCK only; sinking rocks, jump pillars and steep faces don't count) — {} = none
func _rock_top(p: Vector3, min_y: float) -> Dictionary:
	if not is_inside_tree(): return {}
	var space := get_viewport().world_3d.direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p, Vector3(p.x, min_y, p.z), ROCK)
	var r := space.intersect_ray(q)
	if r.is_empty() or not (r.collider is Node) or not (r.collider as Node).has_meta("earth_rid"): return {}
	var rid := int((r.collider as Node).get_meta("earth_rid"))
	if not rocks.has(rid): return {}
	var rk: Dictionary = rocks[rid]
	if rk.has("sink") or int(rk.st) == St.SUMMONING: return {}
	var rb: RigidBody3D = rk.body
	if not rb.freeze and rb.linear_velocity.length() > STACK_REST_V: return {}      # a rock in flight is no floor
	if not E.stackable_top(r.normal): return {}
	return {"rid": rid, "at": r.position}

## (tf7c-1116) a rock's half height AS IT LIES NOW (a fallen Pillar is 0.25 to its top, not 0.975)
func _hh(q: Dictionary) -> float:
	var b = q.get("body")
	if b == null or not is_instance_valid(b): return E.half_h(str(q.kind))
	var o: Basis = (b as Node3D).global_transform.basis.orthonormalized()
	if q.has("world"):                                                   # an adopted world stone: ITS size, not the kind's spec (the
		var sz = b.get("size")                                           # 0.87 m boulder typed "ball" was carried as a 0.25 m one)
		if sz is Vector3:
			if str(b.get("shape_kind")) == "sphere": return float((sz as Vector3).x)
			var hs := (sz as Vector3) * 0.5
			return absf(o.x.y) * hs.x + absf(o.y.y) * hs.y + absf(o.z.y) * hs.z
		return world_half_h(b)
	return E.half_h_at(str(q.kind), o)

## rocks standing in the riser's column (on the ground it rises from, or stacked on each other): they ride up with it
func _stack_candidates(kind: String, xf: Transform3D) -> Array:
	var top := xf.origin.y + E.half_h(kind)
	var out: Array = []
	for p in _world_stones():                                            # (rk7a) a pillar under the BOULDER lifts it too
		var wk := world_kind(p); var wp: Vector3 = (p as Node3D).global_position
		if E.stack_carries(kind, xf.origin, top, wk, wp, wp.y - world_half_h(p)): _adopt(p)
	for rid in rocks:
		var q: Dictionary = rocks[rid]
		if q.has("sink") or not is_instance_valid(q.get("body")): continue
		var qp: Vector3 = (q.body as Node3D).global_position
		var bottom := qp.y - _hh(q)                                      # (tf7c) as it LIES, not upright
		if E.stack_carries(kind, xf.origin, top + E.half_h(kind) * 0.0, str(q.kind), qp, bottom): out.append(rid)
	# rocks stacked on those (a tower): anything whose bottom sits within the band of a carried rock's top, same column
	var grew := true
	while grew:
		grew = false
		for rid in rocks:
			if rid in out: continue
			var q: Dictionary = rocks[rid]
			if q.has("sink") or not is_instance_valid(q.get("body")): continue
			var qp: Vector3 = (q.body as Node3D).global_position
			for c in out:
				var cp: Vector3 = (rocks[c].body as Node3D).global_position
				if E.stack_carries(str(rocks[c].kind), cp, cp.y + _hh(rocks[c]), str(q.kind), qp, qp.y - _hh(q)) \
						and qp.y > cp.y:
					out.append(rid); grew = true; break
	return out

## each rise tick: every carried rock is pushed up so its bottom stays on the riser's (or the rock below's) top
func _carry_tick(r: Dictionary) -> void:
	var b: RigidBody3D = r.body
	var carried: Array = (r.carry as Array).filter(func(c): return rocks.has(c) and is_instance_valid(rocks[c].get("body")))
	carried.sort_custom(func(a, c): return (rocks[a].body as Node3D).global_position.y < (rocks[c].body as Node3D).global_position.y)
	var tops: Array = [[b.global_position, str(r.kind), _hh(r)]]
	for c in carried:
		var q: Dictionary = rocks[c]
		var qb: RigidBody3D = q.body
		var qp := qb.global_position
		var floor_y := -INF
		for t in tops:
			var tp: Vector3 = t[0]
			if Vector2(qp.x - tp.x, qp.z - tp.z).length() <= (E.horiz_r(str(t[1])) + E.horiz_r(str(q.kind))) * E.STACK_OVERLAP:
				floor_y = maxf(floor_y, tp.y + float(t[2]))
		var want := floor_y + _hh(q) + 0.005
		if floor_y > -INF and want > qp.y:
			qb.global_position = Vector3(qp.x, want, qp.z)
			if not qb.freeze and qb.linear_velocity.y < 0.0: qb.linear_velocity.y = 0.0
			q.moved = true; q.at0 = qb.global_position
		tops.append([qb.global_position, str(q.kind), _hh(q)])
	if int(r.st) == St.STABLE:                                          # risen: the carried rocks STAND on it now (no more exception —
		for c in r.carry:                                                # a free Disc on top would otherwise fall through it)
			if rocks.has(c) and is_instance_valid(rocks[c].get("body")): b.remove_collision_exception_with(rocks[c].body)
		r.erase("carry")

# ---------------------------------------------------------------- tight hold + throw-release (server)
func _hold_tight(r: Dictionary, kind: String, dt: float) -> void:
	var b: RigidBody3D = r.body
	for side in (r.holds as Dictionary).keys():
		if not r.has("holds") or not (r.holds as Dictionary).has(side): continue
		var h: Dictionary = r.holds[side]
		var pose := _pose_of(int(h.by))
		if pose.is_empty(): _hold_end(r, side, "holder gone"); continue
		var pt := E.hold_point(kind, pose.head, pose[side])
		if bool(h.grounded): pt.y = b.global_position.y
		# velocities from NEW pose samples only (online the stream is ~30 Hz, changes only: per-tick differences at 90 Hz would read
		# 3× spikes and zeros — a 3.7 m/s swing would look like 4.5); a hand that hasn't moved for 0.1 s is still
		var now_s := _now()
		var hand_rel: Vector3 = (pose[side] as Vector3) - (pose.head as Vector3)          # the hand RELATIVE to the head: walking /
		if not h.has("hr"): h.hr = hand_rel; h.hr_t = now_s; h.hv = Vector3.ZERO; h.pt_t = now_s   # turning with a shield never throws
		var sdt := now_s - float(h.hr_t)
		# (tf7b-1116) a NEW sample = a new STAMP (a remote's sender stamp; a test / my own live pose is fresh every tick), never "the
		# hand moved": clients send at SEND_HZ moving or not, so a hand that STOPS sends the same position with new stamps — that
		# zero-velocity sample is what stops the rock. The old "moved" test kept the last 3 m/s point velocity for 0.1 s and carried
		# the Ball ~17 cm PAST a hand that had stopped (earth_7a_unit B2b). Same class as damage.fall_step (a still head never landed).
		var st_now: float = float(pose.get("st", float(pose.get("t", now_s))))
		var moved: bool = st_now != float(h.get("st", -INF))
		h.st = st_now
		if moved and sdt > 1e-4:
			var k := 1.0 - exp(-sdt / 0.05)
			h.hv = (h.hv as Vector3).lerp((hand_rel - (h.hr as Vector3)) / sdt, k)
			h.vt = (h.vt as Vector3).lerp((pt - (h.pt as Vector3)) / maxf(now_s - float(h.pt_t), 1e-4), 1.0 - exp(-sdt / 0.06))
			h.hr = hand_rel; h.hr_t = now_s; h.pt = pt; h.pt_t = now_s
		elif sdt > 0.1: h.hv = Vector3.ZERO; h.vt = Vector3.ZERO; h.pt = pt; h.pt_t = now_s; h.hr_t = now_s
		var e := pt - b.global_position
		if e.length() > E.HOLD_LOST_R: _hold_end(r, side, "lost (%.1f m)" % e.length()); continue
		if now_ok_throw(h) and (h.hv as Vector3).length() >= E.THROW_HAND_V:
			_release(r, side, "swing %.1f m/s" % (h.hv as Vector3).length()); return
		b.linear_velocity = PhysSafe.vel(E.tight_v(kind, b.linear_velocity, e, h.vt, dt, E.HOLD_TAU, bool(h.grounded)), "earth_casts.gd:_hold_tight")

func now_ok_throw(h: Dictionary) -> bool: return _now() - float(h.t0) > 0.15   # (a fresh hold: the grab's own hand motion isn't a throw)

## a hold (side) or the flick ("flick") lets go: the rock flies off with the hold point's velocity (the arm's momentum)
func _release(r: Dictionary, side: String, why: String) -> void:
	var b: RigidBody3D = r.body
	var pv: Vector3
	if side == "flick":
		if not r.has("flick"): return
		pv = r.flick.vt
		_flick_end(r, "released: " + why)
	else:
		if not r.has("holds") or not (r.holds as Dictionary).has(side): return
		pv = r.holds[side].vt
		var grounded := bool(r.holds[side].grounded)
		_hold_end(r, side, "released: " + why)
		if grounded: pv.y = 0.0
	if r.has("holds"): return                                           # the other hand still holds it: no throw yet
	var v := E.release_v(pv, b.linear_velocity)
	if not b.freeze: b.linear_velocity = PhysSafe.vel(v, "earth_casts.gd:_release")
	releases.append({"side": side, "rid": r.rid, "v": v, "why": why})
	if releases.size() > 32: releases.pop_front()
	_clog({"ev": "thrown", "rid": r.rid, "kind": r.kind, "v": v, "speed": snappedf(v.length(), 0.01), "why": why})
	print("[earth] THROW-RELEASE %d %s at %.2f m/s (%s)" % [r.rid, r.kind, v.length(), why])
	if v.length() >= E.RELEASE_MIN_V: EarthSfx.play(self, "throw", b.global_position)
	if Net.online(): _push_now(r)

## the client asks: my hands left the Hold/Flick pose ⇒ let go (offline: called directly)
@rpc("any_peer", "reliable")
func _release_up(which: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	release_for(id, which)

## server: release what player id holds with `which` ("left" / "right" / "flick")
func release_for(id: int, which: String) -> void:
	if not which in ["left", "right", "flick"]: return
	for rid in rocks.keys():
		if not rocks.has(rid): continue
		var r: Dictionary = rocks[rid]
		if which == "flick" and r.has("flick") and int(r.flick.by) == id: _release(r, "flick", "pose left")
		elif which != "flick" and r.has("holds") and (r.holds as Dictionary).has(which) and int(r.holds[which].by) == id:
			_release(r, which, "pose left")

## client: every tick — is a kept Hold/Flick still in its pose (loosely)? out of it for RELEASE_LOST_S ⇒ release; the Dash rail is
## kept going while the Dash pose is held
func _keep_tick(rd: Dictionary, now: float) -> void:
	if not rail.is_empty() and str(rail.get("move", "")) == "dash":
		rail.held = rec.matches_loose(rd, "dash", false) or rec.matches_loose(rd, "dash", true); rail.held_t = now
	for mv in _kept.keys():
		var k: Dictionary = _kept[mv]
		if now - float(k.t) < 0.2: continue                               # the cast is still on its way to the server
		var ok := false
		match mv:
			"hold_right": ok = rec.matches_loose(rd, "hold", false, HOLD_KEEP_K, 360.0, "right")   # the HOLDING hand's place only
			"hold_left": ok = rec.matches_loose(rd, "hold", true, HOLD_KEEP_K, 360.0, "left")
			"flick": ok = E.flick_kept(float(rd.head_y), float((rd.left.pos as Vector3).y), float((rd.right.pos as Vector3).y))   # (DK-9-S) steer freely: kept while a hand is UP (was: the cast pose)
		if ok: k.out = -1.0; continue
		if float(k.out) < 0.0: k.out = now; continue
		if now - float(k.out) < E.RELEASE_LOST_S: continue
		_kept.erase(mv)
		var which := "flick" if mv == "flick" else ("right" if mv == "hold_right" else "left")
		_clog({"ev": "release_sent", "which": which})
		if _auth(): release_for(Net.powers.my_key(), which)
		else: _release_up.rpc_id(1, which)

# ---------------------------------------------------------------- jump pillar (server: the rock; client: the launch)
## the launch pillar under a jumper's feet: rises fast, tilted along the run, never hits the jumper, sinks after 1.2 s
func _jump_pillar(id: int, feet: Vector3, hvel: Vector3) -> int:
	var gy := _ground_y(feet + Vector3.UP * 0.4, feet.y - 1.0)
	if gy == INF: return -1
	var tilt := E.jump_tilt(hvel)
	var bas := Basis()
	var hv := Vector3(hvel.x, 0.0, hvel.z)
	if tilt > 0.0 and hv.length() > 1e-3: bas = Basis(hv.normalized().cross(Vector3.UP).normalized(), -tilt)   # leans INTO the run
	var hh := E.half_h("launch")
	# its flat top ends JUMP_TOP_ABOVE over the floor. (fb8b) the 7A line was `gy + hh - E.JUMP_TOP_ABOVE` = the CENTRE there ⇒ the top
	# really stood 2·hh − 0.25 = 0.75 m up, not the 0.25 the shove profile assumed (earth_8b_unit B4 now MEASURES the top)
	var top := Transform3D(bas, Vector3(feet.x, gy + E.JUMP_TOP_ABOVE - hh, feet.z))
	var below := top; below.origin.y -= hh * 2.0
	var b := _make_body("launch")
	b.collision_layer = ROCK                                           # never a floor for the jumper (no BODY_BLOCK, offline too)
	_world().add_child(b); b.global_transform = below
	_except_players(b)
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": "launch", "owner": id, "body": b, "st": St.SUMMONING, "t0": now, "from": below, "to": top,
		"at0": top.origin, "push_t": -1.0, "fwd": hv.normalized() if hv.length() > 1e-3 else Vector3.FORWARD, "rail_dir": Vector3.ZERO,
		"rail_t": 0.0, "born": now, "life": E.JUMP_PILLAR_LIFE_S, "rise": E.JUMP_PILLAR_RISE_S, "no_hit": id,
		"solid_at": now + E.JUMP_PILLAR_RISE_S + E.JUMP_SOLID_S}         # (fb8b DK-D8-14) then a solid, usable rock
	b.set_meta("earth_rid", rid)
	_clog({"ev": "jump_pillar", "rid": rid, "by": id, "tilt_deg": snappedf(rad_to_deg(tilt), 0.1), "at": top.origin})
	EarthSfx.play(self, "rise", top.origin)
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_new.rpc_id(p, rid, "launch", id, b.global_transform, int(St.SUMMONING))
	return rid

# ---------------------------------------------------------------- surf (client) + the lingering disc (server)
var surfing := false
const SURF_KIND := "board"             ## (fb8b DK-D8-10) the surf rock + the piece left behind = the SURFBOARD (was "disc")
var sprint_input := false              ## (solid9-1123 DK-9-S) the player's SPRINT INPUT this tick (stick click / arm-swing sprint; power_web_vr; tests set it)
var move_stick := Vector2.ZERO          ## (DK-D8-8) the locomotion stick this tick (power_web_vr; tests set it) — y = forward
var _surf_low_t := 0.0
var _surf_look: Node3D = null
var _surf_last := Vector3.INF
var _surf_drops := {}
func surf_cap_mult() -> float: return E.SURF_MULT if (surfing or sprint_f > 0.05) else 1.0
var _surf_seen_t := -1e9
func _surf_tick(dt: float, head: Transform3D, floor_y: float, on_ground: bool) -> void:
	_surf_seen_t = _now()
	var b := _my_body()
	var hv := Vector3.ZERO
	if b != null and "velocity" in b: hv = Vector3(b.velocity.x, 0.0, b.velocity.z)
	var feet := Vector3(head.origin.x, floor_y, head.origin.z)
	# (DK-D8-8) the player's own forward intent (stick fully forward + the arm-pump sprint, moving that way), never speed alone:
	# a recoil jolt is backwards and has no stick ⇒ no surf. move_stick = the locomotion stick, set by power_web_vr every tick.
	# (solid9-1123 DK-9-S) the sprint = an INPUT (stick click / arm-swing sprint) or the earth arm-pump sprint — never a speed
	var sprinting: bool = sprint_input or sprint_f >= E.SURF_SPRINT_F
	if on_ground and E.surf_wants(move_stick, sprinting, hv, E.yaw_fwd(head)) and rail.is_empty():
		_surf_low_t = 0.0
		if not surfing:
			surfing = true; _clog({"ev": "surf_on", "v": snappedf(hv.length(), 0.01)})
			EarthSfx.play(self, "rumble", feet)
		var sdir: Vector3 = hv.normalized() if hv.length() > 0.3 else E.yaw_fwd(head)   # (DK-9-S) a surf from a standstill: hv ≈ 0 ⇒ the look
		_surf_last = feet + sdir * 0.7                         # left just AHEAD of the feet (visible, targetable, not under you)
		if not _headless:
			if _surf_look == null or not is_instance_valid(_surf_look):
				_surf_look = _mesh(SURF_KIND, 7); _world().add_child(_surf_look)   # (DK-D8-10) a SURFBOARD under the feet
			_surf_look.visible = true
			_surf_look.global_transform = Transform3D(Basis.looking_at(sdir, Vector3.UP), feet + Vector3.UP * 0.06)
			_surf_look.rotate_object_local(Vector3.FORWARD, sin(_now() * 9.0) * 0.03)   # a little wobble: it is riding the ground
		EarthSfx.loop(self, "slide", true, feet)                          # (sn7a-1116) the stone grinds while you ride it (headless: logged)
		return
	if not surfing: return
	if _surf_low_t == 0.0: _clog({"ev": "surf_why", "stick": move_stick, "f": snappedf(sprint_f, 0.01), "v": snappedf(hv.length(), 0.01),
		"dot": snappedf(hv.normalized().dot(E.yaw_fwd(head)), 0.01) if hv.length() > 0.01 else 0.0, "ground": on_ground})   # why it is stopping (one line)
	_surf_low_t += dt
	if _surf_look != null and is_instance_valid(_surf_look) and _surf_last.is_finite():
		_surf_look.global_position = _surf_last + Vector3.UP * 0.06
	if _surf_low_t < E.SURF_OFF_S and on_ground: return
	surfing = false
	EarthSfx.loop(self, "slide", false)
	if _surf_look != null and is_instance_valid(_surf_look): _surf_look.visible = false
	_clog({"ev": "surf_off", "at": _surf_last})
	if _surf_last.is_finite() and on_ground:                          # a REAL disc stays there ~5 s (combos: flick / hold it)
		if _auth(): surf_drop(Net.powers.my_key(), _surf_last, head.origin)
		else: _surf_drop_up.rpc_id(1, _surf_last)

@rpc("any_peer", "reliable")
func _surf_drop_up(at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast") or not at.is_finite(): return
	surf_drop(id, at, Net._remote_head(id))

## server: leave a resting Disc at `at` for player id (checked: has earth, near their head, ≤ 1 a second)
func surf_drop(id: int, at: Vector3, head: Vector3) -> int:
	var have: String = Net.powers.mine() if not Net.online() else Net.powers.power_of(id)
	if have != "earth" or not head.is_finite() or head.distance_to(at) > 2.6: return -1
	if _now() - float(_surf_drops.get(id, -1e9)) < 1.0: return -1
	_surf_drops[id] = _now()
	var gy := _ground_y(at + Vector3.UP * 0.5, at.y - 0.6)
	if gy == INF: return -1
	# (DK-D8-10) the piece left behind KEEPS the surfboard shape, nose along the way you surfed (at is left ahead of the feet ⇒
	# head → at is the travel direction; no extra RPC field). (DK-D8-9) it gets the NORMAL earth timer (last touch, LIFE_S).
	var dir := Vector3(at.x - head.x, 0.0, at.z - head.z)
	var bas := Basis.looking_at(dir.normalized(), Vector3.UP) if dir.length() > 0.05 else Basis()
	var xf := Transform3D(bas, Vector3(at.x, gy + E.half_h(SURF_KIND) + 0.01, at.z))
	var b := _make_body(SURF_KIND)
	_world().add_child(b); b.global_transform = xf
	_except_players(b)
	if not PG.overlaps(b, xf).is_empty(): b.queue_free(); return -1
	_cap(id, SURF_KIND)
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": SURF_KIND, "owner": id, "body": b, "st": St.FREE, "t0": now, "from": xf, "at0": xf.origin,
		"push_t": -1.0, "fwd": Vector3.FORWARD, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now, "life": E.LIFE_S, "surf": true}
	b.freeze = false
	b.set_meta("earth_rid", rid)
	stats.spawned += 1
	_clog({"ev": "surf_disc", "rid": rid, "by": id, "at": xf.origin})
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_new.rpc_id(p, rid, SURF_KIND, id, b.global_transform, int(St.FREE))
	return rid

# ---------------------------------------------------------------- the look outline (client + offline)
var outlined := -1                     ## tests: the rid my look outline is on (−1 = none)
var _outline_acc := 0.0
func _outline_tick(delta: float) -> void:
	_outline_acc += delta
	if _outline_acc < 0.1: return
	_outline_acc = 0.0
	var lp := _look_pick()
	var want: int = lp[0]
	_outline_world(lp[1])                                                   # (rk7a) or a world stone I look at
	if want == outlined: return
	_set_outline(outlined, false); _set_outline(want, true)
	outlined = want

func _set_outline(rid: int, on: bool) -> void:
	if rid < 0 or not rocks.has(rid): return
	var r: Dictionary = rocks[rid]
	var n = r.get("look") if is_instance_valid(r.get("look")) else r.get("body")
	if not is_instance_valid(n): return
	var lk = (n as Node).get_node_or_null("Look")
	if not lk is MeshInstance3D: return
	(lk as MeshInstance3D).material_overlay = _outline_mat() if on else null

static var _outline_m: StandardMaterial3D = null
static func _outline_mat() -> StandardMaterial3D:
	if _outline_m == null:
		var m := StandardMaterial3D.new()                                # the LIGHT SILHOUETTE: a grown back-face shell, unshaded, soft
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_FRONT
		m.grow = true; m.grow_amount = 0.035
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1.0, 0.93, 0.7, 0.55)
		m.no_depth_test = false
		_outline_m = m
	return _outline_m

## (7A) the rock burst BEHIND a dash (Zeke 22:06 "a ROCK BURST/trail should erupt BEHIND you — the earth is what propels you"):
## dust + a few chipped chunks kicked back. k = 1 the opening shove, < 1 the held trail. Visual only.
func _dash_burst(at: Vector3, axis: Vector3, k: float) -> void:
	if _headless or k <= 0.0: return
	var back := at - axis * 0.6
	PowerFx.puff(_world(), back + Vector3.UP * 0.05, Color(0.5, 0.4, 0.3), 2 if k >= 1.0 else 1)
	var n := 4 if k >= 1.0 else 1
	for i in n:
		var pc := MeshInstance3D.new(); pc.name = "DashChunk"
		var bm := BoxMesh.new(); var sz := randf_range(0.08, 0.18) * (1.0 if k >= 1.0 else 0.7); bm.size = Vector3(sz, sz * 0.8, sz)
		pc.mesh = chipped(bm, randi() % 9999, sz * 0.25); pc.material_override = rock_mat()
		_world().add_child(pc); pc.global_position = back + Vector3(randf_range(-0.3, 0.3), 0.05, randf_range(-0.3, 0.3))
		var to := pc.global_position - axis * randf_range(0.8, 1.8) + Vector3.UP * randf_range(0.3, 0.9)
		var tw := pc.create_tween()
		tw.tween_property(pc, "global_position", to, 0.35).set_ease(Tween.EASE_OUT)
		tw.tween_property(pc, "global_position:y", at.y - 0.2, 0.4).set_ease(Tween.EASE_IN)
		tw.tween_callback(pc.queue_free)

## (7A) "uppercut / jump fire INSTANTLY, not ~0.5 s late" (Zeke 22:09, 22:1x): Jump/Dash were already predicted (E4); a modifier
## waited for the server's answer + the 20 Hz rock stream + the look's smoothing (~one RTT + 50–100 ms). Now the caster's client
## moves ITS look of the target at once with the same Δv the server will give (the same pick: look first, then the pie), for at
## most PREDICT_S, and lets go of the prediction the moment a newer server row arrives (the server stays the authority).
const PREDICT_MODS := ["kick", "uppercut", "straight"]
const PREDICT_S := 0.35
func _predict_mod(move: String, head: Transform3D) -> void:
	var feet := Vector3(head.origin.x, head.origin.y - 1.6, head.origin.z)
	var fwd := E.yaw_fwd(head)
	var cand := look_cands(Net.powers.my_key() if Net.powers else -999999)   # (rocklook-1122) THE ROCK RULE, the server's list
	_wcand.clear()
	var rid := E.look_target(head.origin, -head.basis.z, feet, fwd, cand)
	if rid < 0 or not rocks.has(rid) or not is_instance_valid(rocks[rid].get("look")): return   # (a world stone: no prediction)
	var r: Dictionary = rocks[rid]
	var grounded := int(r.st) != St.FREE
	var dv := Vector3.ZERO
	match move:
		"kick": dv = E.kick_dv(str(r.kind))
		"uppercut": dv = E.uppercut(str(r.kind), grounded, fwd).dv
		"straight":
			dv = E.straight(str(r.kind), grounded, fwd).dv
			if grounded: dv.y = 0.0
	var base_v: Vector3 = Vector3.ZERO if grounded else (r.vel as Vector3)
	r.pred = {"t0": _now(), "from": (r.look as Node3D).global_position, "v": base_v + dv, "g": 0.0 if move == "straight" and grounded else 1.0}
	_clog({"ev": "predicted_mod", "move": move, "rid": rid, "dv": dv})

# ---------------------------------------------------------------- the temple's practice rocks (authority)
var station_spots := {}                ## spot key -> {at, move, rid, gone_t}
const STATION_RESPAWN_S := 3.0
const STATION_AWAY_M := 3.0
const STATION_NEAR_M := 14.0
var _station_acc := 0.0
func add_station_spot(at: Vector3, move: String) -> void:
	if not at.is_finite(): return
	station_spots["%.1f,%.1f" % [at.x, at.z]] = {"at": at, "move": move, "rid": -1, "gone_t": -1e9}
	set_process(true)

func _process(delta: float) -> void:
	if surfing and _now() - _surf_seen_t > 0.3:                         # (7A) local_tick stopped (power switched, menu): no surf
		surfing = false                                                   # board left hanging in the air
		EarthSfx.loop(self, "slide", false)
		if _surf_look != null and is_instance_valid(_surf_look): _surf_look.visible = false
	if not _auth():
		if not statue_spots.is_empty(): _statue_drop_local()             # (fb8b) a client never keeps a statue IT made before joining
		return
	if not statue_spots.is_empty() and not bool(Net.get("_want_online")): _statue_tick()   # (DK-D8-50; never while JOINING: the
	# temple is built before the client connects — "offline" for a moment = its own authority — earth2mp K7 caught a client statue)
	if station_spots.is_empty(): return
	_station_acc += delta
	if _station_acc < 0.5: return
	_station_acc = 0.0
	var now := _now()
	var heads := _player_heads()
	for k in station_spots:
		var sp: Dictionary = station_spots[k]
		var rid := int(sp.rid)
		var near := false                                                  # only while someone is in the temple (perf; tests)
		for id in heads: if (heads[id] as Vector3).distance_to(sp.at) < STATION_NEAR_M: near = true; break
		if not near:
			if rid >= 0 and rocks.has(rid) and rocks[rid].has("station"): _end(rid, "station idle")
			if rid >= 0 and (not rocks.has(rid) or rocks[rid].has("station")): sp.rid = -1
			continue
		if rid >= 0:
			var alive: bool = rocks.has(rid) and not rocks[rid].has("sink")
			if alive and rock_pos(rid).distance_to(sp.at) <= STATION_AWAY_M: continue
			sp.rid = -1; sp.gone_t = now                                   # used + gone / knocked away: a new one in 3 s
			if alive and rocks[rid].has("station"): rocks[rid].erase("station"); rocks[rid].born = now; rocks[rid].life = E.LIFE_S   # knocked away: the normal 8 s
			continue
		if now - float(sp.gone_t) < STATION_RESPAWN_S: continue
		sp.rid = _station_rock(sp.at)

# ---------------------------------------------------------------- (fb8b DK-D8-50) the earth temple's STATUE (server)
var statue_spots := {}                 ## key -> {at, rid, gone_t, builds}
func add_statue(at: Vector3, yaw := NAN) -> void:
	# (int8dw-1121: statues8d's master facing kept through temples8d's add_stock) the master looks out toward the big temple's
	# centre (the court's gate side) unless the caller names a facing; the frustum collider is round, so facing is look-only
	var tl := TempleSite.local(at)
	if is_nan(yaw): yaw = atan2(tl.x, tl.z) if Vector2(tl.x, tl.z).length() > 1.0 else 0.0
	add_stock(at, "statue", yaw)

## (temples8d-1121, DK-8D-3, Zeke 11-21: "boulders + walls already placed that ALWAYS RESPAWN and can always be used") a STOCK
## spot = the statue's machinery for ANY rock kind: the rock lives forever on its spot (any use keeps it), and once it's broken,
## sunk or knocked off (> STATUE_AWAY_M) it becomes an ordinary rock and a new one RISES there STATUE_REBUILD_S later.
## The temple gyms place cubes / walls / pillars / balls with it (temple_gym.gd). yaw = the rock's facing (a wall's broad side).
func add_stock(at: Vector3, kind: String, yaw := 0.0) -> void:
	if not at.is_finite() or E.spec(kind).is_empty(): return
	statue_spots["%.1f,%.1f,%.1f" % [at.x, at.y, at.z]] = {"at": at, "rid": -1, "gone_t": -1e9, "builds": 0, "kind": kind, "yaw": yaw}
	set_process(true)

## every frame: the statue on its spot lives forever (life 1e9, any use keeps it a statue); destroyed (ended, sinking) or knocked
## off its spot (> STATUE_AWAY_M: that rock becomes a NORMAL rock with the touch timer) ⇒ STATUE_REBUILD_S later a new one RISES
func _statue_tick() -> void:
	var now := _now()
	for k in statue_spots:
		var sp: Dictionary = statue_spots[k]
		var rid := int(sp.rid)
		if rid >= 0:
			var alive: bool = rocks.has(rid) and not rocks[rid].has("sink")
			if alive and int(rocks[rid].st) == St.SUMMONING: continue
			if alive and rock_pos(rid).distance_to(sp.at + Vector3.UP * E.half_h(str(sp.get("kind", "statue")))) <= E.STATUE_AWAY_M: continue
			if alive:                                                      # knocked away: it's an ordinary rock now
				var r: Dictionary = rocks[rid]
				r.erase("statue"); r.life = E.LIFE_S; r.touch_t = now
			sp.rid = -1; sp.gone_t = now
			_clog({"ev": "statue_gone", "rid": rid, "why": "knocked away" if alive else "destroyed"})
			continue
		if now - float(sp.gone_t) < E.STATUE_REBUILD_S: continue
		sp.rid = _statue_rock(sp.at, str(sp.get("kind", "statue")), float(sp.get("yaw", 0.0)))
		if int(sp.rid) >= 0: sp.builds = int(sp.builds) + 1
		else: sp.gone_t = now                                              # something stands there: try again in a moment

func _statue_drop_local() -> void:
	for k in statue_spots:
		var sp: Dictionary = statue_spots[k]
		var rid := int(sp.rid)
		if rid >= 0 and rocks.has(rid) and rocks[rid].has("body"):
			var b = rocks[rid].body
			if is_instance_valid(b): (b as Node).queue_free()
			rocks.erase(rid)
		sp.rid = -1

func _statue_rock(at: Vector3, kind := "statue", yaw := 0.0) -> int:
	if not is_inside_tree(): return -1
	var gy := _ground_y(at + Vector3.UP * 1.0, at.y - 1.0, Layers.WORLD)
	if gy == INF: return -1
	var hh := E.half_h(kind)
	var top := Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, gy + hh, at.z))
	var below := top; below.origin.y -= hh * 2.0 + 0.05
	var b := _make_body(kind)
	# (fix8b-1120, propsettle PS1) the statue RISES out of the ground by design: frozen kinematic, it starts one height below
	# the floor and is driven up to `top` — the overlap test above already refuses a spot where it would rise into anything.
	# PS8 still guards it (never RESTING inside a static once risen).
	b.set_meta("propsettle_exempt", "earth temple statue rises out of the ground (frozen kinematic summon, spot checked clear first)")
	_world().add_child(b); b.global_transform = top
	_except_players(b)
	if not PG.overlaps(b, top).is_empty(): b.queue_free(); return -1      # a rock / prop on the spot: wait (never spawn into it)
	for id in _player_heads():
		if E.player_inside(kind, top, _player_heads()[id]): b.queue_free(); return -1   # never rise INTO a player either (temple9: its OWN size)
	b.global_transform = below
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": kind, "owner": -1, "body": b, "st": St.SUMMONING, "t0": now, "from": below, "to": top,
		"at0": top.origin, "push_t": -1.0, "fwd": Vector3.FORWARD, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now, "life": 1e9,
		"rise": E.STATUE_RISE_S, "statue": true}
	b.set_meta("earth_rid", rid)
	_clog({"ev": "statue_rise", "rid": rid, "at": top.origin, "kind": kind})
	EarthSfx.play(self, "rise_big", top.origin)
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_new.rpc_id(p, rid, kind, -1, b.global_transform, int(St.SUMMONING))
	return rid

## a resting Ball on the spot's floor that lives until someone USES it (then the normal lifetime from that moment)
func _station_rock(at: Vector3) -> int:
	if not is_inside_tree(): return -1
	var gy := _ground_y(at + Vector3.UP * 1.0, at.y - 1.0)
	if gy == INF: return -1
	var xf := Transform3D(Basis(), Vector3(at.x, gy + E.half_h("ball") + 0.01, at.z))
	var b := _make_body("ball")
	_world().add_child(b); b.global_transform = xf
	_except_players(b)
	if not PG.overlaps(b, xf).is_empty(): b.queue_free(); return -1
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": "ball", "owner": -1, "body": b, "st": St.FREE, "t0": now, "from": xf, "at0": xf.origin,
		"push_t": -1.0, "fwd": Vector3.FORWARD, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now, "life": 1e9, "station": true}
	b.freeze = false
	b.set_meta("earth_rid", rid)
	_clog({"ev": "station_rock", "rid": rid, "at": xf.origin})
	if Net.online() and Net.is_server:
		for p in Net.names.keys(): _rock_new.rpc_id(p, rid, "ball", -1, b.global_transform, int(St.FREE))
	return rid

# ---------------------------------------------------------------- (7A) why my cast didn't work (the temple's practice panel shows it)
var last_refusal := {}                 ## client: {move, why, say, t} — the server's last refusal of MY cast
@rpc("authority", "reliable")
func _cast_refused(move: String, why: String) -> void: _note_refusal(move, why)
func _note_refusal(move: String, why: String) -> void:
	last_refusal = {"move": move, "why": why, "say": refusal_words(move, why), "t": _now()}
## the refusal in player words (Zeke 21:51: "a failed kick with no rock should say 'no rock to kick'")
static func refusal_words(move: String, why: String) -> String:
	var mv := move.replace("_", " ").capitalize()
	if why == "no target": return "%s needs a rock: LOOK at one (the practice rock is beside the pad)" % mv
	if why == "cooldown": return "%s: too fast - wait a moment" % mv
	if why == "not on the ground" or why == "airborne": return "%s works only standing on the ground" % mv
	if why.begins_with("blocked by") or why == "no ground there": return "%s: no room for the rock there - step back" % mv
	if why.begins_with("pose re-check failed"): return "%s: the server didn't see the pose - hold it a moment longer" % mv
	if why == "no hand pose yet": return "%s: hold your hands still a moment" % mv
	return "%s: %s" % [mv, why]


# ================================================================ (rk7a, list 7A) HAND GRAB — rocks your hands can take
## earth_power.gd §HAND GRAB has the numbers + why. Server: hand_grab() records the hand (by, side, the grab point in the ROCK's
## frame); _hgrab_tick() pulls that point toward the holder's newest hand pose (the pose stream the Hold already reads) through a
## force-limited spring, every hand summed. Client: rig_xr._try_earth_rock → grab_at_palm() → ONE reliable RPC (_hgrab_up, both
## ways of the grip). Grounded rocks stay planted until the hands TIP them (then they are FREE rigid bodies, RUMBLE's un-ground).
var hgrab_log: Array = []                ## tests: {ev: grab/let/slip/tip/refused, rid, by, side, why}
func _hglog(e: Dictionary) -> void:
	hgrab_log.append(e)
	if hgrab_log.size() > 200: hgrab_log.pop_front()

## the earth rock under a palm (client: the looks; offline: the server bodies — both carry ROCK_HANDS + meta earth_rid). -1 = none
func rock_at_palm(palm: Vector3, r := 0.08) -> int:
	if not is_inside_tree(): return -1
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = r
	q.shape = sh; q.transform = Transform3D(Basis(), palm); q.collision_mask = ROCK_HANDS | ROCK
	for h in get_viewport().world_3d.direct_space_state.intersect_shape(q, 8):
		var o = h.get("collider")
		if o is Node and (o as Node).has_meta("earth_rid") and rocks.has(int((o as Node).get_meta("earth_rid"))): return int((o as Node).get_meta("earth_rid"))
	return -1

## the node that draws rock rid here (client: its look; server/offline: its body)
func rock_node(rid: int) -> Node3D:
	var r: Dictionary = rocks.get(rid, {})
	if is_instance_valid(r.get("look")): return r.look
	if is_instance_valid(r.get("body")): return r.body
	return null

## client: my hand i grips rock rid at palm (world) ⇒ the server (offline: me) gets it in the rock's frame. Returns the rid or -1.
func grab_at_palm(i: int, palm: Vector3) -> int:
	var rid := rock_at_palm(palm)
	if rid < 0: return -1
	var n := rock_node(rid)
	if n == null: return -1
	var off := n.global_transform.affine_inverse() * palm
	if not Net.online(): return rid if hand_grab(int(Net.powers.my_key()), rid, i, off, true) == "" else -1
	_hgrab_up.rpc_id(1, rid, i, off, true)
	return rid

func let_go(i: int, rid: int) -> void:
	if rid < 0: return
	if not Net.online(): hand_grab(int(Net.powers.my_key()), rid, i, Vector3.ZERO, false); return
	_hgrab_up.rpc_id(1, rid, i, Vector3.ZERO, false)

@rpc("any_peer", "reliable")
func _hgrab_up(rid: int, side: int, off: Vector3, on: bool) -> void:
	if not Net.is_server: return
	hand_grab(multiplayer.get_remote_sender_id(), rid, side, off, on)

## server: player id's hand side (0 left / 1 right) takes (on) or lets go of rock rid at off (rock-local). "" = done, else why not.
func hand_grab(id: int, rid: int, side: int, off: Vector3, on: bool) -> String:
	var r: Dictionary = rocks.get(rid, {})
	var key := "%d:%d" % [id, side]
	if not on:
		if r.is_empty() or not r.has("hgrabs") or not (r.hgrabs as Dictionary).has(key): return "not held"
		(r.hgrabs as Dictionary).erase(key)
		if (r.hgrabs as Dictionary).is_empty(): r.erase("hgrabs")
		_touch(r)
		_hglog({"ev": "let", "rid": rid, "by": id, "side": side})
		return ""
	var why := ""
	if r.is_empty() or not is_instance_valid(r.get("body")): why = "no such rock"
	elif side < 0 or side > 1 or not off.is_finite() or off.length() > E.bound_r(str(r.kind)) + 0.2: why = "bad numbers"
	elif r.has("sink"): why = "it is sinking"
	elif (r.get("hgrabs", {}) as Dictionary).size() >= E.HGRAB_MAX_PER_ROCK and not (r.get("hgrabs", {}) as Dictionary).has(key): why = "too many hands"
	else:
		var pose := _pose_of(id)
		if pose.is_empty(): why = "no hand pose yet"
		else:
			var hand: Vector3 = pose.left if side == 0 else pose.right
			var b: RigidBody3D = r.body
			if hand.distance_to(b.global_transform * off) > E.HGRAB_REACH: why = "hand not on it (%.2f m)" % hand.distance_to(b.global_transform * off)
	if why != "":
		_hglog({"ev": "refused", "rid": rid, "by": id, "side": side, "why": why}); return why
	for orid in rocks:                                                   # one rock per hand
		if orid != rid and (rocks[orid].get("hgrabs", {}) as Dictionary).has(key): hand_grab(id, int(orid), side, Vector3.ZERO, false)
	if not r.has("hgrabs"): r.hgrabs = {}
	r.hgrabs[key] = {"by": id, "side": side, "off": off, "t0": _now(), "far_t": -1.0}
	_touch(r)
	(r.body as RigidBody3D).sleeping = false
	_hglog({"ev": "grab", "rid": rid, "by": id, "side": side, "off": off, "grounded": _grounded(r)})
	print("[earth] HAND GRAB %d %s by %d (%s hand)%s" % [rid, r.kind, id, "left" if side == 0 else "right", " — planted (grounded)" if _grounded(r) else ""])
	return ""

## server, every tick of a hand-held rock
var hgrab_force := {}                    ## tests: rid -> the summed hand force last tick (N)
func _hgrab_tick(r: Dictionary, now: float) -> void:
	var b: RigidBody3D = r.body
	var total := Vector3.ZERO; var tau := Vector3.ZERO
	var base := b.global_position - Vector3.UP * E.half_h(str(r.kind))   # tipping is about the base
	for key in (r.hgrabs as Dictionary).keys():
		var g: Dictionary = r.hgrabs[key]
		var pose := _pose_of(int(g.by))
		if pose.is_empty(): continue
		var hand: Vector3 = pose.left if int(g.side) == 0 else pose.right
		var p: Vector3 = b.global_transform * (g.off as Vector3)
		if hand.distance_to(p) > E.HGRAB_SLIP_M:                          # stretched too far ⇒ the grip slips (the client keeps
			if float(g.far_t) < 0.0: g.far_t = now                          # its hand state until it lets go; the server ignores it)
			elif now - float(g.far_t) > E.HGRAB_SLIP_S:
				(r.hgrabs as Dictionary).erase(key)
				_hglog({"ev": "slip", "rid": r.rid, "by": g.by, "side": g.side, "d": hand.distance_to(p)})
				continue
		else: g.far_t = -1.0
		var vp := Vector3.ZERO if b.freeze else b.linear_velocity + b.angular_velocity.cross(p - b.global_position)
		var f := E.hand_force(hand, p, vp)
		total += f
		tau += (p - base).cross(f)
		if not b.freeze and not _grounded(r): PhysSafe.force_at(b, f, p - b.global_position, "earth_casts.gd:_hgrab_tick")
	hgrab_force[int(r.rid)] = total
	if (r.hgrabs as Dictionary).is_empty(): r.erase("hgrabs"); return
	var tau_h := Vector2(tau.x, tau.z).length()                           # the horizontal-axis moment = what tips it
	if _grounded(r) and int(r.st) != St.SUMMONING and (r.get("holds", {}) as Dictionary).is_empty() and E.hands_tip_moment(str(r.kind), tau_h):
		_free(r)                                                          # the hands TIP it: un-grounded, real physics now
		b.sleeping = false
		_hglog({"ev": "tip", "rid": r.rid, "tau": tau_h})
		print("[earth] HANDS TIP %d %s (%.0f N·m)" % [r.rid, r.kind, tau_h])
	if not b.freeze: r.moved = true

## (client + offline) is my hand i still on rock rid? — the look/body exists and (offline) the server still has the grab
func grabbing(i: int, rid: int) -> bool:
	if not rocks.has(rid) or rock_node(rid) == null: return false
	if Net.online(): return true
	return (rocks[rid].get("hgrabs", {}) as Dictionary).has("%d:%d" % [int(Net.powers.my_key()), i])


# ================================================================ (rk7a, list 7A) WORLD STONES — earth bends the world's own rocks
## Zeke 7A §6: "look-targeting + modifiers on WORLD rocks (the physics-stage boulder etc.)". A world stone is a Prop (prop.gd,
## owner-simulated through Props). While NOBODY's hand has it the SERVER owns + simulates it already (Props: owner 1) — so a cast
## that picks one simply ADOPTS it into the rock table for as long as earth acts on it: every modifier (Straight, Kick, Uppercut,
## Stomp, Parry, Hold, Flick, Explode-mark, the stacking carry, hand grab) works unchanged; Props keeps streaming it (no rock
## stream, no new RPC), it never sinks, never breaks, never counts toward a cap, and it is let go (gravity/sleep restored) once
## earth is done with it (idle MOD_KEEP_S) or the moment a player's hand takes it (then THEIR client simulates it: hands win).
## Raw-impulse moves (Straight, Uppercut) use the stone's REAL mass; fixed-Δv moves (Kick, Stomp — RUMBLE "×m") don't care.
const WORLD_STONES := true
const WORLD_STONE_MATS := ["stone", "granite", "marble", "limestone", "sandstone", "slate", "concrete", "basalt", "rock"]
const WORLD_MIN_KG := 20.0               ## [inf] lighter stones are hand-thrown things, not earthbending targets
const WCAND_BASE := -1000                ## pseudo rids ≤ this = a world stone candidate (this cast only)
var _wcand := {}

## is p a world stone earth may bend right now?
func world_stone_ok(p) -> bool:
	# (tf7c-1116) is_instance_valid FIRST: `is` on a freed instance is a SCRIPT ERROR (196 per earth_rk7a run)
	if not WORLD_STONES or p == null or not is_instance_valid(p) or not (p is RigidBody3D) or not (p as Node).is_inside_tree(): return false
	if not ("material_name" in p) or not (str(p.material_name).to_lower() in WORLD_STONE_MATS): return false
	if float(p.get("hollow")) > 0.0 or bool(p.get("docked")): return false
	if (p as RigidBody3D).mass < WORLD_MIN_KG: return false
	if Net.online() and int(p.get("owner_peer")) != 1: return false      # a player's client simulates it (they hold it)
	if p.has_method("is_picked_up") and p.is_picked_up(): return false
	if Props.holders.has(str(p.get("prop_id"))) and not Props.holders[str(p.get("prop_id"))].is_empty(): return false
	return true

## the not-yet-adopted world stones
func _world_stones() -> Array:
	if not WORLD_STONES or Props == null: return []
	var out: Array = []
	for p in (Props._props as Dictionary).values():
		if world_stone_ok(p) and not (p as Node).has_meta("earth_world_rid"): out.append(p)
	return out

## the earth kind whose maths a world stone borrows (look size, hold point, inertia): a sphere = Ball, else a Cube (> 350 kg: Wall)
func world_kind(p) -> String:
	if str(p.get("shape_kind")) == "sphere": return "ball"
	return "wall" if (p as RigidBody3D).mass > 350.0 else "cube"
func world_half_h(p) -> float:
	var sz = p.get("size")
	if sz is Vector3:
		return float((sz as Vector3).x) if str(p.get("shape_kind")) == "sphere" else float((sz as Vector3).y) * 0.5
	return E.half_h(world_kind(p))
func _world_mass_k(r: Dictionary) -> float:
	return E.mass(str(r.kind)) / maxf((r.body as RigidBody3D).mass, 1.0)

## a world stone joins the rock table (server). Returns its rid.
func _adopt(p) -> int:
	var b: RigidBody3D = p
	if b.has_meta("earth_world_rid") and rocks.has(int(b.get_meta("earth_world_rid"))): return int(b.get_meta("earth_world_rid"))
	var rid := _new_rid(); var now := _now()
	rocks[rid] = {"rid": rid, "kind": world_kind(p), "owner": -1, "body": b, "st": St.FREE, "t0": now, "from": b.global_transform,
		"at0": b.global_position, "push_t": -1.0, "fwd": Vector3.FORWARD, "rail_dir": Vector3.ZERO, "rail_t": 0.0, "born": now,
		"world": str(p.get("prop_id")), "w_g": b.gravity_scale, "w_sleep": b.can_sleep, "w_fm": b.freeze_mode, "keep": now + E.MOD_KEEP_S}
	b.set_meta("earth_world_rid", rid)
	b.sleeping = false
	_clog({"ev": "world_adopt", "rid": rid, "prop": str(p.get("prop_id")), "kind": world_kind(p), "mass": b.mass})
	print("[earth] WORLD STONE %s (%.0f kg) bent as a %s — rid %d" % [p.get("prop_id"), b.mass, world_kind(p), rid])
	return rid

## server, every tick of an adopted world stone: let go when a hand takes it or earth is done with it
func _world_tick(r: Dictionary, now: float) -> void:
	var p = r.body
	if (Net.online() and int(p.get("owner_peer")) != 1) or (p.has_method("is_picked_up") and p.is_picked_up()):
		_world_release(r, "a hand took it"); return
	if r.has("holds") or r.has("flick") or r.has("parry") or r.has("hgrabs") or r.has("carry"): return
	if now > float(r.get("keep", 0.0)) and (p as RigidBody3D).linear_velocity.length() < 0.5: _world_release(r, "earth let go")

func _world_release(r: Dictionary, why: String) -> void:
	var rid := int(r.rid)
	if not rocks.has(rid): return
	_unfreeze_hitstop(r)                                                  # (a clash froze it for a hitstop: never leave a prop frozen)
	_drop_mods(r, why)
	r.erase("hgrabs")
	rocks.erase(rid)
	var b = r.get("body")
	if is_instance_valid(b):
		(b as RigidBody3D).gravity_scale = float(r.get("w_g", 1.0)); (b as RigidBody3D).can_sleep = bool(r.get("w_sleep", true))
		(b as RigidBody3D).freeze_mode = int(r.get("w_fm", RigidBody3D.FREEZE_MODE_KINEMATIC)) as RigidBody3D.FreezeMode
		(b as RigidBody3D).axis_lock_linear_y = false; (b as RigidBody3D).axis_lock_angular_x = false
		(b as RigidBody3D).axis_lock_angular_y = false; (b as RigidBody3D).axis_lock_angular_z = false
		(b as Node).remove_meta("earth_world_rid")
	_clog({"ev": "world_release", "rid": rid, "prop": str(r.world), "why": why})

## (rk7a) the look outline on a WORLD stone (no earth rock under my look): the same overlay on the prop's meshes
var outlined_world: Node3D = null       ## tests: the world stone outlined now
## (rocklook-1122) what my look picks right now: [rid or −1, world stone node or null] — step 2 of THE ROCK RULE on THE candidate
## list (rocks + world stones together, a rising rock too — it IS the rock you look at): what the server's pick sees if I cast now
func _look_pick() -> Array:
	var out := [-1, null]
	if Net.powers != null and Net.powers.mine() == "earth" and _my_head != Transform3D():
		var cand := look_cands(Net.powers.my_key())
		var w := E.pick_look(_my_head.origin, -_my_head.basis.z, cand, true)
		if w <= WCAND_BASE: out[1] = _wcand.get(w)
		elif w >= 0: out[0] = w
		_wcand.clear()
	return out

## the outline on a world stone: want = the node (null = none); an int (the pre-rocklook call, rock_want) = "the world stone my look
## picks, if it picks no rock"
func _outline_world(want = null) -> void:
	if want is int: want = _look_pick()[1] if int(want) < 0 else null
	if want == outlined_world: return
	for n in [outlined_world, want]:
		if n == null or not is_instance_valid(n): continue
		for m in (n as Node).find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).material_overlay = _outline_mat() if n == want else null
	outlined_world = want


# ================================================================ (rk7a, list 7A) PRE-CUT FRACTURE "like glass"
## Zeke 7A §6 "real pre-cut fracture like glass if feasible". The glass/ceramic breakables already have a real mesh cutter
## (shards.gd: a Voronoi of the object's own mesh, convex-hull pieces, crack faces). Earth now uses it: ONCE per kind (the first
## break, or prewarm_precut() — started by the first rock seen here, one kind per 0.3 s) the kind's chipped stone mesh is cut into FRACTURE_N cells,
## and every later break of that kind spawns those pre-cut pieces at once (no cut at break time = no hitch — the same reason
## glass pre-fractures). Every client cuts the same seeded mesh ⇒ the same pieces everywhere. Pieces: real little rigid bodies
## (world + rocks, never players), mass = the rock's × the piece's share, flung from the break, sit PIECE_SIT_S, then sink.
## Fallback (cut failed / empty): e7a's 6 chipped chunks. Visual only (never headless / the dedicated server).
const PRECUT := true
const PRECUT_TH := 0.18                  ## [inf] the crack-face depth as a fraction of the rock's height (glass uses 3 mm walls)
const Shards := preload("res://scripts/shards.gd")
static var _precut := {}                 ## kind -> [{mesh, hull, centre, share}] ([] = the cut failed: use the chunks)
var precut_used := 0                     ## tests: breaks that used the pre-cut pieces

func _precut_kind(kind: String) -> Array:
	if _precut.has(kind): return _precut[kind]
	var tmp := Node3D.new(); tmp.name = "PrecutTmp_%s" % kind
	tmp.set_meta("frac_th", PRECUT_TH * E.half_h(kind) * 2.0)            # crack faces this deep: stone CHUNKS, not glass shells [inf]
	add_child(tmp); tmp.global_position = Vector3(0, -2000, 0)
	var mi := _mesh(kind, 4242 + E.STRUCTURES.find(kind) * 97, true)      # one fixed seed per kind: every client cuts the same; the statue
	                                                                      # breaks as its ROCK (plain=true: the frustum), never cut through the figure
	tmp.add_child(mi)
	var cs := CollisionShape3D.new(); cs.shape = _shape(kind); tmp.add_child(cs)
	var rng := RandomNumberGenerator.new(); rng.seed = 7700 + E.STRUCTURES.find(kind)
	var mp: Array = Shards.mesh_pieces(tmp, E.FRACTURE_N, Vector3.ZERO, rng)
	var out: Array = []
	var total := 0.0
	for P in mp: total += float(P.area)
	for P in mp:
		if (P.pts as PackedVector3Array).size() < 4: continue
		var hull := ConvexPolygonShape3D.new(); hull.points = P.pts; hull.margin = 0.001
		# (fb8b DK-D8-12) a CLOSED solid (its hull, proven closed) — else the glass SHELL drawn TWO-SIDED (rock_mat_two_sided): either
		# way no side of a piece can be looked through (earth_8b_unit G6)
		var solid := solid_piece_mesh(P.pts, 4242 + E.ROCKS.keys().find(kind) * 31 + out.size())
		out.append({"mesh": solid if solid != null else Shards._piece_mesh(P), "hull": hull, "centre": P.centre,
			"share": float(P.area) / maxf(total, 1e-9), "two_sided": solid == null})
	tmp.queue_free()
	_precut[kind] = out if out.size() >= 3 else []
	print("[earth] PRE-CUT %s: %d pieces" % [kind, (_precut[kind] as Array).size()])
	return _precut[kind]

# ---------------------------------------------------------------- (fb8b DK-D8-12) SOLID broken pieces
## Zeke 11-18: "broken earth is SEE-THROUGH — a break should split into ACTUAL little SOLID rock pieces". Root cause (verified in
## code): the earth pre-cut reuses the GLASS cutter (shards.gd) — a SHELL fracture (the outer surface + a crack strip PRECUT_TH
## deep), drawn two-sided for glass (BaseMaterial3D copies) but NOT for the rock ShaderMaterial ⇒ back-face culled ⇒ from the
## inside / the open side you look straight through. Fix (the class, not the instance): every earth piece's LOOK is its own CLOSED
## convex hull (the same points as its collider: what you see = what you hit), flat facets, the rock shader with a fresh-break
## tint. earth_8b_unit G6 checks EVERY piece of EVERY kind is watertight (each edge shared by exactly 2 faces) + faces outward.
## The hull is a small incremental 3-D hull (O(n·faces), n ≈ 20–200 points per piece, run once per kind at the pre-cut).
static func hull_tris(pts: PackedVector3Array) -> Array:
	var n := pts.size()
	if n < 4: return []
	# a piece's points lie on FLAT crack faces (many coplanar): an incremental hull's visibility test then flips on rounding and
	# the result is not a manifold. A seeded jitter far below a millimetre (invisible) breaks the ties.
	var rj := RandomNumberGenerator.new(); rj.seed = 9176 + n
	var q := PackedVector3Array(); q.resize(n)
	for i in n: q[i] = pts[i] + Vector3(rj.randf_range(-1, 1), rj.randf_range(-1, 1), rj.randf_range(-1, 1)) * 4e-5
	pts = q
	var bb := AABB(pts[0], Vector3.ZERO)
	for i in n: bb = bb.expand(pts[i])
	var eps := maxf(bb.get_longest_axis_size(), 1e-3) * 2e-6         # a distance tolerance relative to the piece's size
	# an initial tetrahedron: two far points, the farthest from their line, the farthest from that plane
	var i0 := 0; var i1 := 0
	for i in n:
		if pts[i].x < pts[i0].x: i0 = i
		if pts[i].x > pts[i1].x: i1 = i
	if pts[i0].distance_to(pts[i1]) < 1e-5:
		for i in n: if pts[i].distance_to(pts[i0]) > pts[i1].distance_to(pts[i0]): i1 = i
	var i2 := -1; var best := 1e-9
	var d01 := (pts[i1] - pts[i0]).normalized()
	for i in n:
		var w := pts[i] - pts[i0]
		var dd := (w - d01 * w.dot(d01)).length()
		if dd > best: best = dd; i2 = i
	if i2 < 0: return []
	var nrm := (pts[i1] - pts[i0]).cross(pts[i2] - pts[i0]).normalized()
	var i3 := -1; best = 1e-9
	for i in n:
		var dd := absf((pts[i] - pts[i0]).dot(nrm))
		if dd > best: best = dd; i3 = i
	if i3 < 0: return []
	var inner := (pts[i0] + pts[i1] + pts[i2] + pts[i3]) * 0.25
	var faces: Array = []
	for f in [[i0, i1, i2], [i0, i1, i3], [i0, i2, i3], [i1, i2, i3]]: faces.append(_hull_out(pts, f, inner))
	var order := range(n)                                              # FARTHEST first (Quickhull's order): the early hull is big + fat,
	order.sort_custom(func(a, b): return pts[a].distance_squared_to(inner) > pts[b].distance_squared_to(inner))   # later points thin
	for p in order:
		if p == i0 or p == i1 or p == i2 or p == i3: continue
		var vis: Array = []
		for fi in faces.size():
			var f: Array = faces[fi]
			var fn := (pts[f[1]] - pts[f[0]]).cross(pts[f[2]] - pts[f[0]])
			var fl := fn.length()
			if fl > 1e-12 and fn.dot(pts[p] - pts[f[0]]) / fl > eps: vis.append(fi)
		if vis.is_empty(): continue
		var edges := {}                                               # directed edges of the visible faces
		for fi in vis:
			var f: Array = faces[fi]
			for e in 3: edges[Vector2i(f[e], f[(e + 1) % 3])] = true
		var keep: Array = []
		for fi in faces.size(): if not vis.has(fi): keep.append(faces[fi])
		for e in edges.keys():
			if not edges.has(Vector2i(e.y, e.x)): keep.append([e.x, e.y, p])   # a horizon edge (its twin is on a hidden face)
		faces = keep
	return faces

## every directed edge used once and its twin once = a closed, consistently wound surface
static func tris_closed(tris: Array) -> bool:
	var edges := {}
	for f in tris:
		for e in 3:
			var k := Vector2i(f[e], f[(e + 1) % 3])
			if edges.has(k): return false
			edges[k] = true
	for k in edges: if not edges.has(Vector2i(k.y, k.x)): return false
	return true

## a face [a, b, c] turned so its normal (b−a)×(c−a) points away from the inside point
static func _hull_out(pts: PackedVector3Array, f: Array, inner: Vector3) -> Array:
	var fn := (pts[f[1]] - pts[f[0]]).cross(pts[f[2]] - pts[f[0]])
	return f if fn.dot(pts[f[0]] - inner) >= 0.0 else [f[0], f[2], f[1]]

## Godot's front-face winding, measured once on a BoxMesh (never assumed): true ⇒ (b−a)×(c−a) points OUT of a front face
static var _front_ccw := -1
static func front_is_ccw() -> bool:
	if _front_ccw < 0:
		var bm := BoxMesh.new()
		var a: Array = bm.get_mesh_arrays()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var A := v[ix[0]]; var B := v[ix[1]]; var C := v[ix[2]]
		_front_ccw = 1 if (B - A).cross(C - A).dot((A + B + C) / 3.0) > 0.0 else 0
	return _front_ccw == 1

## the CLOSED solid look of a piece: its convex hull, flat facets, rock-shader vertex colours (a fresh break: no cavity, no soil)
static func solid_piece_mesh(pts_in: PackedVector3Array, seed: int) -> ArrayMesh:
	var seen := {}; var pts := PackedVector3Array()                  # weld: the shell's points repeat (de-indexed triangles) — a hull
	for q in pts_in:                                                   # over twins makes zero-area faces + edges used 3–4 times
		var k := Vector3i(roundi(q.x * 2000.0), roundi(q.y * 2000.0), roundi(q.z * 2000.0))
		if not seen.has(k): seen[k] = true; pts.append(q)
	var tris := hull_tris(pts)
	if tris.is_empty() or not tris_closed(tris): return null           # never ship a broken hull (the caller keeps the old look)
	var ccw := front_is_ccw()
	var tint := fposmod(float(seed) * 0.618034, 1.0)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); st.set_smooth_group(-1)
	for f in tris:
		var o: Array = f if ccw else [f[0], f[2], f[1]]
		for k in 3: st.set_color(Color(0.0, tint, 1.0, 1.0)); st.add_vertex(pts[o[k]])
	st.generate_normals()
	var m := st.commit()
	m.surface_set_material(0, rock_mat())
	return m

## cut every kind once, one kind per 0.3 s, the FIRST time any rock appears here (a client that never sees earth never cuts;
## a rock's first break comes seconds after its spawn, so the pieces are ready by then)
var _prewarm_started := false
func prewarm_precut() -> void:
	if _headless or not PRECUT or _prewarm_started or not is_inside_tree(): return
	_prewarm_started = true
	for k in E.STRUCTURES + [SURF_KIND]:
		_precut_kind(k)
		await get_tree().create_timer(0.3).timeout

func _pieces_precut(kind: String, rid: int, at: Vector3, basis: Basis, v: Vector3) -> bool:
	var pcs := _precut_kind(kind)
	if pcs.is_empty(): return false
	var rng := RandomNumberGenerator.new(); rng.seed = rid * 7919 + 13
	var bo := basis.orthonormalized()
	for pi in pcs.size():
		var P = pcs[pi]
		# (tf7c-1116) a UNIQUE name: siblings all called "RockPiece" were renamed by Godot to "@RigidBody3D@N" after the first, so
		# a lookup by name found 1 piece of 6 (earth_rk7a F3 "n 1 mass 67")
		var pc := RigidBody3D.new(); pc.name = "RockPiece_%d_%d" % [rid, pi]
		pc.mass = maxf(E.mass(kind) * float(P.share), 2.0)
		pc.collision_layer = 0; pc.collision_mask = Layers.WORLD | ROCK
		var mi := MeshInstance3D.new(); mi.name = "Look"; mi.mesh = P.mesh       # (fb8b DK-D8-12: its closed solid hull, rock shader …
		if bool(P.get("two_sided", false)): mi.material_override = rock_mat_two_sided()   # … or the shell, drawn from BOTH sides)
		pc.add_child(mi)
		var cs := CollisionShape3D.new(); cs.shape = P.hull; pc.add_child(cs)
		_world().add_child(pc)
		pc.global_transform = Transform3D(bo, at + bo * (P.centre as Vector3))
		var away := bo * (P.centre as Vector3)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		pc.linear_velocity = PhysSafe.vel(v * 0.5 + away * rng.randf_range(1.5, 3.5) + Vector3.UP * rng.randf_range(0.5, 2.0), "earth_casts.gd:_pieces_precut")
		pc.angular_velocity = PhysSafe.vel(Vector3(rng.randf_range(-4, 4), rng.randf_range(-4, 4), rng.randf_range(-4, 4)), "earth_casts.gd:_pieces_precut")
		var drop := E.half_h(kind) * 2.0 + 0.3
		var tw := pc.create_tween()
		tw.tween_interval(E.PIECE_SIT_S)
		tw.tween_callback(func(): if is_instance_valid(pc): pc.freeze = true; pc.collision_mask = 0)
		tw.tween_property(pc, "position:y", -drop, E.PIECE_SINK_S).as_relative().from_current()
		tw.tween_callback(pc.queue_free)
	precut_used += 1
	return true


# ================================================================ (rk7a, list 7A) COMBOS — an impulse on a held / flicked rock
## Zeke 7A §6 "combos felt right (shoot→flick→grab→shield)". Found 11-16: with the TIGHT hold (e7a) an impulse modifier on a rock
## that is being Held or Flicked was EATEN — the tight follow pulls the velocity back to the hold point within ~0.08 s, so
## "Hold it, then Straight it" never launched. RUMBLE [data HoldModifier VelocityTreshold 8 / GroundedVelocityTreshold 8]: a hold
## ends when the rock reaches 8 m/s ⇒ a Straight (Disc 18, Ball 12 m/s) launches a held rock; a Kick (5–6) doesn't. LUMEN keeps
## that rule for OTHER people's impulses (they can't steal your shield with a tap) and adds [inf]: YOUR OWN impulse on the rock
## YOU hold/flick always lets it go — casting a modifier on your own held rock means "now do this with it". Flick: RUMBLE has no
## speed break (9999) — same two rules here, or a flicked rock could never be shot.
var combo_log: Array = []                ## tests: {rid, by, move, dv, released}
func _combo_launch(r: Dictionary, id: int, dv: Vector3, move: String) -> void:
	var held := r.has("holds") or r.has("flick")
	if not held: return
	var mine := r.has("flick") and int(r.flick.by) == id
	for side in (r.get("holds", {}) as Dictionary): if int(r.holds[side].by) == id: mine = true
	var go := mine or E.hold_throws(dv)
	combo_log.append({"rid": int(r.rid), "by": id, "move": move, "dv": dv.length(), "released": go})
	if combo_log.size() > 100: combo_log.pop_front()
	if not go: return
	var why := "%s by %d (%.1f m/s)" % [move, id, dv.length()]
	for side in (r.get("holds", {}) as Dictionary).keys(): _hold_end(r, side, why)
	_flick_end(r, why)
	_clog({"ev": "combo_launch", "rid": r.rid, "by": id, "move": move, "dv": dv.length()})
