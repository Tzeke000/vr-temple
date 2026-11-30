extends Node
## TESTS for EARTH E1 online (earthE1-1114, list: none) — harness mp/earthmp.py. Through Net's self test:
##   --nettest=earthmp        online "Rocky", the CASTER: picks earth; casts Base → Disc and Base → Pillar from snapshots built
##                            from the pose table at MY real head (as local_tick sends them), then a Straight on the Pillar;
##                            then FORGED casts straight at the server RPC — 30 m from where I am, a wrong finishing pose, a
##                            2nd Pillar inside the cooldown, NaN, a move that isn't E1 — each must be refused (server log).
##   --nettest=earthpow       offline, the REAL VR rig (rig_xr + power_web_vr): the camera + palm controllers are posed from the pose
##                            table every physics tick (scripted tracks) ⇒ physics_movement → EarthCasts.local_tick: the trigger
##                            casts NOTHING for earth (no buttons), Base → Disc spawns one Disc ahead of the camera's yaw, Base →
##                            Pillar raises one Pillar, a Straight rails it, the recoil reaches my body. Harness earthpow.py.
##   --nettest=earthmp_watch  online "Watcher": logs every rock the server tells it about.
##   --nettest=earth3mp       (E3, earthE3-1114) online "Rocky": holds its right arm out (player_flat.test_hands), Base → Ball,
##                            HOLD (right) — the server pulls the Ball to the hold point — then sweeps the arm 0.4 m sideways
##                            (the point moves ~1.2 m): both views must see the held Ball travel the same path; a STOMP drops it.
##                            Then Rocky stands 5 m behind the Watcher, facing it; the Watcher turns round + casts a Disc at Rocky; when the
##                            Disc comes within 2.4 m (Rocky's view) Rocky PARRIES it: it must stop dead and float, not hit Rocky.
##   --nettest=earth3mp_watch (E3) the Watcher: earthmp_watch + earth picked + casts the Disc when /tmp/ep3_disc appears.
##   --nettest=earth4mp       (E4, earthE4-1114) online "Rocky": a JUMP (predicted on my body, re-checked by the server), then a
##                            DASH along a clear line (away from the Watcher); my own head track is printed (STRACK). Then FORGED
##                            movement casts: an airborne Jump, a Dash 30 m from where I am, a 2nd Jump inside the cooldown, a
##                            Sprint (never a cast) — each refused, and the airborne/far ones come back to me as _move_refused.
##   --nettest=earth4mp_watch (E4) the Watcher: prints Rocky's head as the pose stream shows it to me (RTRACK) + the move dust.
##   --nettest=earth2mp       (E2, earthE2-1114) online "Rocky": Base → Ball, then a KICK lifts it (both views must agree on the
##                            peak); then a WALL turned 90° and a Disc from 1.5 m behind its line — the Disc must BREAK on the Wall
##                            (tier 1 vs 4) and the Wall stand. Harness mp/earth2mp.py (the Watcher = earthmp_watch).
## Both print "[eptest] DRAWN {…}" for every rock drawn + "[eptest] POS rid x y z state" for every live rock at the end, and
## whether they hold a RigidBody for any rock (they must not: the SERVER owns the rocks; clients draw kinematic looks).
const Rec := preload("res://scripts/pose_recognizer.gd")
const EP := preload("res://scripts/earth_power.gd")
const EC := preload("res://scripts/earth_casts.gd")
var net
var T := {}
var rec

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	if which == "earthpow": await _rig()
	elif which == "earthmp": await _caster()
	elif which == "earthmp_watch": await _watcher()
	elif which == "earth2mp": await _caster2()
	elif which == "earth3mp": await _caster3()
	elif which == "earth3mp_watch": await _watcher3()
	elif which == "earth4mp": await _caster4()
	elif which == "earth4mp_watch": await _watcher4()
	elif which == "earth5mp": await _caster5()
	elif which == "earth5mp_watch": await _watcher5()
	for k in T: print("[eptest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _online_wait() -> void:
	for i in 80:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout

## my real head + the floor under it
func _me() -> Array:
	var pl = net.world.player if net.world else null
	var head: Transform3D = pl.get_pose()["head"] if pl and pl.has_method("get_pose") else Transform3D(Basis(), Vector3(0, 1.6, 0))
	var space := get_viewport().world_3d.direct_space_state
	var q := PhysicsRayQueryParameters3D.create(head.origin, head.origin - Vector3(0, 3.0, 0), Layers.WORLD)
	var ex: Array[RID] = []
	var fy := head.origin.y - 1.6
	for i in 4:
		q.exclude = ex
		var r := space.intersect_ray(q)
		if r.is_empty(): break
		if preload("res://scripts/prop_guard.gd")._player_part(r.collider): ex.append(r.rid); continue
		fy = (r.position as Vector3).y; break
	return [head, fy]

## a snapshot of pose pid at my real head position (yaw from my head, height = the pose's head height)
func _snap(dt: float, pid: String, head: Transform3D, fy: float, mir := false) -> Array:
	var f := Rec.yaw_frame(head)
	var h := Transform3D(Basis.looking_at(f.fwd, Vector3.UP), Vector3(head.origin.x, fy + rec.target_head_y(pid), head.origin.z))
	var w: Dictionary = rec.target_world(pid, mir, h, fy)
	return [dt, h, w.left, w.right, fy]

## (rocklook-1122, DK-8D-3 — Zeke 11-22 17:4x "the rock that you look at is the one that you do things with … bots … all need
## that") THE ROCK RULE in the tests: a test that means a rock LOOKS at it (its head turned onto the rock — earth_power.aim_head),
## then casts through the normal path; it never picks "the rock of this kind" or "the one just spawned".
## _snap_at = _snap with my head LOOKING at `at` (the hands struck in that head's yaw frame, as a VR player's are)
func _snap_at(dt: float, pid: String, head: Transform3D, fy: float, at: Vector3, mir := false) -> Array:
	var s := _snap(dt, pid, head, fy, mir)
	if not at.is_finite(): return s
	var h: Transform3D = EP.aim_head((s[1] as Transform3D).origin, at)
	var w: Dictionary = rec.target_world(pid, mir, h, fy)
	return [dt, h, w.left, w.right, fy]

## (e2disc-1122, DK-8D-3) EVERY test cast goes through here: a cast is made where the caster's BODY is. The server accepts a head up
## to HEAD_SLACK (2 m) from my newest pose (latency), so a test that casts from a made-up pose 1.5 m away passes — and then the rock
## spawns where no player could have cast it (mp/earth2mp: a Disc spawned behind me and flew through my own feet ⇒ "a disc can't lift
## you", K5/K6 red 2/4). _pose_gap = the widest horizontal gap (m) between a cast's head and my real head; _report prints POSEGAP.
var _pose_gap := 0.0
func _cast(ec, move: String, steps: Array, airborne := false) -> void:
	var real: Vector3 = (_me()[0] as Transform3D).origin
	for st in steps:
		var o: Vector3 = (st[1] as Transform3D).origin
		var g := Vector2(o.x - real.x, o.z - real.z).length()
		if g > 0.35: print("[eptest] ⚠ cast %s from %.2f m off my body" % [move, g])
		_pose_gap = maxf(_pose_gap, g)
	ec.cast(move, steps, airborne)

## the rock MY cast made: the rid that appeared since `before` (ec.rocks keys before the cast) and is mine — what a player sees
## rise from their own cast (never "a rock of this kind"). −1 = none.
func _made(ec, before: Array) -> int:
	var mine := int(net.powers.my_key())
	for rid in ec.rocks:
		if not before.has(rid) and int(ec.rocks[rid].get("owner", -99)) == mine: return int(rid)
	return -1
## wait until my cast's rock shows up (online: the server's spawn reaches me ~1 RTT later)
func _await_made(ec, before: Array, secs := 2.0) -> int:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		var r := _made(ec, before)
		if r >= 0: return r
		await get_tree().physics_frame
	return -1

func _caster() -> void:
	await _online_wait()
	var pw = net.powers
	var ec = pw.earth
	_watch_rest = true
	pw.pick("earth")
	for i in 40:
		if pw.mine() == "earth": break
		await get_tree().create_timer(0.1).timeout
	T["N1 the server granted my pick (earth)"] = pw.mine() == "earth"
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	T["N0 the Watcher is online before I cast"] = net.names.values().has("Watcher")
	await get_tree().create_timer(3.0).timeout
	var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
	var H := clampf(head.origin.y - fy, 1.2, 2.1)
	rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
	print("[eptest] info head %s floor %.2f H %.2f" % [head.origin, fy, H])
	print("[eptest] CAST disc"); _cast(ec, "disc", [_snap(-0.35, "base", head, fy), _snap(0.0, "disc", head, fy)])
	await get_tree().create_timer(1.5).timeout
	me = _me(); head = me[0]; fy = me[1]
	var before: Array = ec.rocks.keys()
	print("[eptest] CAST pillar"); _cast(ec, "pillar", [_snap(-0.35, "base", head, fy), _snap(0.0, "pillar", head, fy)])
	await get_tree().create_timer(0.1).timeout
	var pil_rid: int = await _await_made(ec, before)                    # (rocklook) the Pillar MY cast raised: the Straight LOOKS at it
	print("[eptest] CAST pillar2 (cooldown)"); ec._cast_up.rpc_id(1, "pillar", [_snap(-0.35, "base", head, fy), _snap(0.0, "pillar", head, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.8).timeout
	var far_h := head; far_h.origin += Vector3(30, 0, 0)
	print("[eptest] CAST far"); ec._cast_up.rpc_id(1, "disc", [_snap(-0.35, "base", far_h, fy), _snap(0.0, "disc", far_h, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.4).timeout
	print("[eptest] CAST wrongpose"); ec._cast_up.rpc_id(1, "disc", [_snap(-0.35, "base", head, fy), _snap(0.0, "parry", head, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.4).timeout
	var nan_s := _snap(0.0, "disc", head, fy); nan_s[2] = Transform3D(Basis(), Vector3(NAN, 0, 0))
	print("[eptest] CAST nan"); ec._cast_up.rpc_id(1, "disc", [_snap(-0.35, "base", head, fy), nan_s], H, H * 0.875, false)
	await get_tree().create_timer(0.4).timeout
	print("[eptest] CAST sprint"); ec._cast_up.rpc_id(1, "sprint", [_snap(0.0, "sprint", head, fy)], H, H * 0.875, false)   # (E4: jump is live; sprint is never a cast)
	await get_tree().create_timer(0.6).timeout
	print("[eptest] CAST straight (looking at my pillar %d)" % pil_rid); _cast(ec, "straight", [_snap_at(0.0, "straight", head, fy, ec.rock_pos(pil_rid) if pil_rid >= 0 else Vector3.INF)])
	await get_tree().create_timer(6.0).timeout                        # the Pillar slides (≈ 4.3 s) and re-grounds; the Disc lands
	T["N2 my casts were sent (3: disc, pillar, straight)"] = ec.stats.sent == 3
	_report(ec)
	print("[eptest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

## E2: Ball + Kick, then Wall + Disc (the Disc breaks on the Wall)
func _caster2() -> void:
	await _online_wait()
	var pw = net.powers
	var ec = pw.earth
	_watching = true
	pw.pick("earth")
	for i in 40:
		if pw.mine() == "earth": break
		await get_tree().create_timer(0.1).timeout
	T["N1 the server granted my pick (earth)"] = pw.mine() == "earth"
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	T["N0 the Watcher is online before I cast"] = net.names.values().has("Watcher")
	await get_tree().create_timer(3.0).timeout
	var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
	var H := clampf(head.origin.y - fy, 1.2, 2.1)
	rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
	var f0: Vector3 = Rec.yaw_frame(head).fwd
	print("[eptest] info head %s floor %.2f H %.2f fwd %s" % [head.origin, fy, H, f0])
	var before: Array = ec.rocks.keys()
	print("[eptest] CAST ball"); _cast(ec, "ball", [_snap(-0.35, "base", head, fy), _snap(0.0, "ball", head, fy)])
	var ball_rid: int = await _await_made(ec, before)                   # (rocklook) MY Ball: the Kick LOOKS at it
	await get_tree().create_timer(2.2).timeout                        # it pops up 6.3 m/s and settles
	_mark = true
	print("[eptest] CAST kick (looking at my ball %d)" % ball_rid); _cast(ec, "kick", [_snap_at(0.0, "kick", head, fy, ec.rock_pos(ball_rid) if ball_rid >= 0 else Vector3.INF)])
	await get_tree().create_timer(2.5).timeout
	_mark = false
	# the Wall, then the Disc flies into it. (e2disc-1122, DK-8D-3) the Disc used to be cast from a pose 1.5 m away from my body (the
	# server's HEAD_SLACK 2 m let it through) ⇒ it spawned 0.5 m BEHIND me and flew THROUGH MY OWN FEET — or the Watcher's, who spawns
	# ~0.2 m from me: the pass lifted him, he "rode" it, the Disc broke "a disc can't lift you" (K5/K6 red 2/4 on 582e2b9 AND main).
	# Now every cast is made where my body IS (_cast: POSEGAP): I WALK out along the clearest line u — to 2 m out to raise the Wall
	# (it stands 1.5 m ahead, at 3.5 m), then back to 0.5 m to cast the Disc (spawn ~1.5 m, flight to the Wall) — and the line is
	# the clearest of 8 directions over the Disc's flight (1 → 4 m; my 0.5 m spot not inside anyone) against every other player AND my Ball.
	var obst := []
	for id in net.names:
		if int(id) == net.powers.my_key(): continue
		var rh = net._remote_head(id)
		if rh is Vector3 and (rh as Vector3).is_finite(): obst.append(rh)
	if ball_rid >= 0 and ec.rock_pos(ball_rid).is_finite(): obst.append(ec.rock_pos(ball_rid))
	var h2 := Vector2(head.origin.x, head.origin.z)
	var clear := func(u: Vector3) -> float:
		var m := 99.0
		var a := h2 + Vector2(u.x, u.z) * 1.0                          # the Disc's flight: spawn ~1.5 m → the Wall at 3.5 m
		var b := h2 + Vector2(u.x, u.z) * 4.0
		var spot := h2 + Vector2(u.x, u.z) * 0.5                        # where I stand to cast it: not inside anyone (≥ 0.4 m)
		for o in obst:
			var q := Vector2(o.x, o.z)
			m = minf(m, q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)))
			if q.distance_to(spot) < 0.4: m = minf(m, q.distance_to(spot))
		# … and no SCENERY on it (21:27: the clearest line by players ran into the world behind the spawn ⇒ "hit scenery")
		var space := get_viewport().world_3d.direct_space_state
		var lat := u.cross(Vector3.UP).normalized()
		for hy in [0.2, 0.6, 1.2]:
			for lo in [-0.45, 0.0, 0.45]:
				var p0: Vector3 = Vector3(head.origin.x, fy + hy, head.origin.z) + u * 0.3 + lat * lo
				var rq := PhysicsRayQueryParameters3D.create(p0, p0 + u * 4.5, Layers.WORLD)
				var hit := space.intersect_ray(rq)
				if not hit.is_empty() and not preload("res://scripts/prop_guard.gd")._player_part(hit.collider): return 0.0
		return m
	var u0 := f0.cross(Vector3.UP).normalized()
	var cs := []; var bc := -1.0; var u := u0
	for k in 8:
		var sd := u0.rotated(Vector3.UP, k * PI / 4.0)
		var c: float = clear.call(sd); cs.append(snappedf(c, 0.01))
		if c > bc + 0.05: u = sd; bc = c
	print("[eptest] info line %s · clearance of the Wall/Disc stretch %.2f m (8 dirs %s) · others+ball at %s" % [u, bc, cs, obst])
	if bc < 1.0: print("[eptest] ⚠ setup: a player or my Ball stands %.2f m from the Disc's line" % bc)
	var pl = net.world.player
	pl.global_position += u * 2.0; pl.velocity = Vector3.ZERO           # walk out 2 m (a test step, as earth5mp's)
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 0.6).timeout     # the server has my new head before the cast
	var me2 := _me()
	var hw := Transform3D(Basis.looking_at(u, Vector3.UP), (me2[0] as Transform3D).origin)
	print("[eptest] info wall from %s" % hw.origin)
	print("[eptest] CAST wall"); _cast(ec, "wall", [_snap(-0.35, "base", hw, me2[1]), _snap(0.0, "wall", hw, me2[1])])
	await get_tree().create_timer(1.0).timeout
	pl.global_position -= u * 1.5; pl.velocity = Vector3.ZERO           # back 1.5 m along the Wall's line
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 0.6).timeout
	me2 = _me()
	var hd := Transform3D(Basis.looking_at(u, Vector3.UP), (me2[0] as Transform3D).origin)
	print("[eptest] info disc from %s" % hd.origin)
	print("[eptest] CAST disc"); _cast(ec, "disc", [_snap(-0.35, "base", hd, me2[1]), _snap(0.0, "disc", hd, me2[1])])
	await get_tree().create_timer(3.0).timeout
	T["N2 my casts were sent (4: ball, kick, wall, disc)"] = ec.stats.sent == 4
	_report(ec)
	print("[eptest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

var _mark := false                     ## (unused marker kept for the caster's log lines)
var _peaks := {}                       ## (E2) rid -> [every apex this view drew the Ball at] (rise ≥ 0.5 m above its low)
var _trk := {}                         ## rid -> [last y, rising, lowest y since the last apex]
func _sample_peaks() -> void:
	var ec = net.powers.earth if net and net.powers else null
	if ec == null: return
	for rid in ec.rocks:
		if ec.is_world_rock(rid): continue   # (w8dfixa-1122, DK-8D-3) the world's rocks (gym stock, statues) are not this test's
		if str(ec.rocks[rid].kind) != "ball": continue
		var y: float = ec.rock_pos(rid).y
		if not is_finite(y): continue
		var k: Array = _trk.get(rid, [y, false, y])
		if y > float(k[0]) + 1e-4: k[1] = true
		elif y < float(k[0]) - 1e-4:
			if bool(k[1]) and float(k[0]) - float(k[2]) >= 0.5:
				if not _peaks.has(rid): _peaks[rid] = []
				_peaks[rid].append(snappedf(float(k[0]), 0.001)); k[2] = float(k[0])
			k[1] = false
		k[2] = minf(float(k[2]), y); k[0] = y
		_trk[rid] = k

func _report(ec) -> void:
	for rid in _peaks: print("[eptest] PEAKS %d %s" % [rid, JSON.stringify(_peaks[rid])])
	for e in ec.log.filter(func(e): return str(e.ev) == "end"): print("[eptest] ENDED %d %s %s" % [e.rid, e.kind, e.why])
	for e in ec.log.filter(func(e): return str(e.ev) == "drawn"): print("[eptest] DRAWN %s" % JSON.stringify({"rid": e.rid, "kind": e.kind, "owner": int(e.get("owner", 0))}))
	for rid in ec.rocks:
		if ec.is_world_rock(rid): continue   # (w8dfixa-1122, DK-8D-3) the world's rocks (gym stock, statues) are not this test's
		var p: Vector3 = ec.rock_pos(rid)
		print("[eptest] POS %d %.3f %.3f %.3f %s %s" % [rid, p.x, p.y, p.z, ec.rock_state(rid), ec.rocks[rid].kind])
	for rid in _rest:
		if _rest[rid][2] != null:
			var q: Vector3 = _rest[rid][2]
			print("[eptest] REST %d %.3f %.3f %.3f %s" % [rid, q.x, q.y, q.z, _rest[rid][3]])
	print("[eptest] POSEGAP %.3f" % _pose_gap)
	var rb := 0
	for n in get_tree().root.find_children("Rock_*", "RigidBody3D", true, false): rb += 1
	print("[eptest] RIGIDROCKS %d" % rb)
	print("[eptest] HASBODY %d" % ec.rocks.values().filter(func(r): return r.has("body")).size())
	print("[eptest] STATUES %d" % ec.rocks.keys().filter(func(rid): return ec.is_world_rock(rid) and str(ec.rocks[rid].kind) == "statue" and is_instance_valid(ec.rocks[rid].get("look"))).size())   # (fix9cworld) the earth-temple statue, drawn

func _watcher() -> void:
	await _online_wait()
	var ec = net.powers.earth
	_watching = true; _watch_rest = true
	var t := 0.0
	var secs := float(OS.get_environment("EP_WATCH_S")) if OS.get_environment("EP_WATCH_S") != "" else 60.0
	while t < secs:
		await get_tree().create_timer(0.5).timeout; t += 0.5
		if FileAccess.file_exists("/tmp/ep_watch_stop"): break
	_report(ec)
	print("[eptest] WATCH DONE")

# ---------------------------------------------------------------- offline: the real VR rig
var _pose_now := {}                    ## the scripted pose the rig holds this tick: {head, left, right} (world)
var _rig_node
var _floor_y := 0.0

func _hold(head: Transform3D, l: Transform3D, r: Transform3D, secs: float) -> void:
	_pose_now = {"head": head, "left": l, "right": r}
	var t := 0.0
	while t < secs:
		_apply_pose()
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _apply_pose() -> void:
	if _pose_now.is_empty() or _rig_node == null: return
	_rig_node.camera.global_transform = _pose_now.head
	_rig_node.palm_l.global_transform = _pose_now.left
	_rig_node.palm_r.global_transform = _pose_now.right
	# (tf7a-1116) the AIM controllers carry the XR Tools collision hands: posed with the palms, never left at the rig origin — since
	# 7A rocks are SOLID TO HANDS (e7a), two hands parked under my feet were pinched between a rising Cube and my own body
	# (SELF_BODY) and shoved me off it (earthpow R15a red, 0.4 m in 0.3 s). A real player's hands are where his palms are.
	if _rig_node.get("left") is Node3D: (_rig_node.left as Node3D).global_transform = _pose_now.left
	if _rig_node.get("right") is Node3D: (_rig_node.right as Node3D).global_transform = _pose_now.right
	if _e5_head: net.powers.earth.test_heads[net.powers.my_key()] = (_pose_now.head as Transform3D).origin

func _physics_process(_d: float) -> void:
	_apply_pose()
	if net and _watching: _sample_peaks()
	if net and _watching3: _sample_track()
	if net and _watch_rest: _sample_rest()
var _watching := false

## (mp7a-1117) E5: WHERE EACH ROCK CAME TO REST in this view — the last spot it sat still (< 3 mm for ≥ 0.5 s) before it ended. Since
## 7A every rock lives LIFE_S (8 s) then SINKS (earth_power LIFE_S/SINK_S): an end-of-run POS snapshot catches a rock mid-sink in
## one view and already gone in the other (the caster reports ~1 s before the watcher), so E5 compares these instead.
var _watch_rest := false
var _rest := {}                        ## rid -> [still_pos, still_since (s), rest_pos or null, kind]
func _sample_rest() -> void:
	var ec = net.powers.earth if net and net.powers else null
	if ec == null: return
	var now := Time.get_ticks_msec() / 1000.0
	for rid in ec.rocks:
		if ec.is_world_rock(rid): continue   # (w8dfixa-1122, DK-8D-3) the world's rocks (gym stock, statues) are not this test's
		var p: Vector3 = ec.rock_pos(rid)
		if not p.is_finite(): continue
		var k: Array = _rest.get(rid, [p, now, null, str(ec.rocks[rid].kind)])
		if p.distance_to(k[0]) > 0.003: k[0] = p; k[1] = now
		elif now - float(k[1]) >= 0.5: k[2] = k[0]
		_rest[rid] = k

var _body: Node3D
const PAD := TempleSite.AT + Vector3(60.0, 40.0, 60.0)       ## the test floor's top centre
## the floor point physics_movement uses: the XR-Tools PlayerBody's position (NOT the origin's — they differ)
func _feet() -> Vector3: return _body.global_position if _body else _rig_node.global_position

func _rig_pose(pid: String, mir := false) -> Array:
	var o: Vector3 = _feet(); _floor_y = o.y
	var h := Transform3D(Basis(), Vector3(o.x, _floor_y + rec.target_head_y(pid), o.z))
	var w: Dictionary = rec.target_world(pid, mir, h, _floor_y)
	return [h, w.left, w.right]

## (rocklook-1122) a rig pose with the camera LOOKING at `at` (the hands in that head's yaw frame)
func _rig_pose_at(pid: String, at: Vector3, mir := false) -> Array:
	var p := _rig_pose(pid, mir)
	if not at.is_finite(): return p
	var h: Transform3D = EP.aim_head((p[0] as Transform3D).origin, at)
	var w: Dictionary = rec.target_world(pid, mir, h, _floor_y)
	return [h, w.left, w.right]

func _rig() -> void:
	await get_tree().create_timer(1.0).timeout
	var pw = net.powers; var ec = pw.earth
	pw.set_flight(false); pw.pick("earth")
	T["R0 earth is my power"] = pw.mine() == "earth"
	var pl = net.world.player if net.world else null
	var rig := XROrigin3D.new(); rig.set_script(load("res://scripts/rig_xr.gd"))
	rig.set("floor_prompt_auto", false)   # (i7bc_1117) the once-per-session FLOOR PROMPT (7B) counts as calibrating = no casting for its 10 s: a test driver turns it off, as the xr probe does
	var pad := StaticBody3D.new(); pad.name = "EarthPowPad"                # a test floor of my own, high above the world (as firepow's
	var pcs := CollisionShape3D.new(); var pbx := BoxShape3D.new(); pbx.size = Vector3(40, 1, 40); pcs.shape = pbx; pad.add_child(pcs)
	pad.collision_layer = Layers.WORLD; net.world.add_child(pad); pad.global_position = PAD + Vector3(0, -0.5, 0)   # BASE): nothing to step around
	rig.position = PAD + Vector3(0, 0.02, 0)
	net.world.add_child(rig)
	var pv := Node3D.new(); pv.set_script(load("res://scripts/power_web_vr.gd")); pv.name = "PowerWebVR"; pv.set("rig", rig); rig.add_child(pv)
	for i in 5: await get_tree().physics_frame
	if rig.has_method("refresh_movement_providers"): rig.refresh_movement_providers()
	_rig_node = rig
	var idle := {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax": false, "by": false, "stick_click": false, "ax_touch": false, "by_touch": false}
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	for i in 30: await get_tree().physics_frame                      # the body settles on the floor
	_body = XRToolsPlayerBody.find_instance(rig)
	_floor_y = _feet().y
	rec = Rec.new(); rec.calibrate(1.62, 1.42); ec.calibrate(1.62, 1.42)
	print("[eptest] info rig origin %s, player body %s, floor %.2f" % [rig.global_position, _feet(), _floor_y])
	var rest := _rig_pose("base"); rest[1] = Transform3D(Basis(), rest[0].origin + Vector3(-0.25, -0.75, 0.05)); rest[2] = Transform3D(Basis(), rest[0].origin + Vector3(0.25, -0.75, 0.05))
	# R1 no buttons: a held trigger on each hand for 2 s casts nothing
	var trig := idle.duplicate(); trig.trigger = 1.0
	pv.test_input = [trig.duplicate(), trig.duplicate()]
	await _hold(rest[0], rest[1], rest[2], 2.0)
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	await _hold(rest[0], rest[1], rest[2], 0.5)
	T["R1 no buttons: a held trigger casts nothing for earth (no charge, no puff, nothing sent)"] = pv.cast_events.is_empty() and ec.stats.sent == 0
	# R2 Base → Disc on the real rig
	var b := _rig_pose("base"); var d := _rig_pose("disc")
	await _hold(b[0], b[1], b[2], 0.3)
	await _hold(d[0], d[1], d[2], 0.1)
	var sp: Array = ec.log.filter(func(e): return str(e.ev) == "spawned")
	var o: Vector3 = _feet()
	info_line("after Disc: body %s camera %s fired %s" % [_feet(), rig.camera.global_position, ec.rec.last_frame.get("head_y", -1) if ec.rec else "no rec"])
	T["R2 Base → Disc posed on the REAL rig spawns ONE Disc 1.0 m ahead (−Z) on the floor"] = sp.size() == 1 and str(sp[0].kind) == "disc" \
		and absf((sp[0].at as Vector3).z - (o.z - 1.0)) < 0.1 and absf((sp[0].at as Vector3).x - o.x) < 0.1
	if not sp.is_empty(): info_line("disc at %s (rig %s)" % [sp[0].at, o])
	await _hold(rest[0], rest[1], rest[2], 0.6)
	var pushed: Array = ec.log.filter(func(e): return str(e.ev) == "pushed")
	T["R3 the Disc leaves at 14 ± 0.5 m/s horizontal"] = pushed.size() == 1 and absf(float(pushed[0].h) - 14.0) < 0.5
	T["R4 the recoil Δv reached my body (6.25 m/s)"] = absf(ec.recoiled.length() - 6.25) < 0.05
	await _hold(rest[0], rest[1], rest[2], 1.0)
	# R5 Base → Pillar, then Straight, on the rig
	o = _feet()
	var bp := _rig_pose("base"); var pp := _rig_pose("pillar")
	var before: Array = ec.rocks.keys()
	await _hold(bp[0], bp[1], bp[2], 0.3)
	await _hold(pp[0], pp[1], pp[2], 0.1)
	await _hold(rest[0], rest[1], rest[2], 0.6)
	# (rocklook-1122) the rocks MY cast raised = the new ones that are mine (never "the pillars": the gym's stock is beside the pad)
	var pil: Array = ec.rocks.keys().filter(func(r): return not before.has(r) and int(ec.rocks[r].owner) == int(pw.my_key()))
	T["R5 Base → Pillar on the rig raises ONE Pillar, STABLE"] = pil.size() == 1 and str(ec.rocks[pil[0]].kind) == "pillar" and ec.rock_state(pil[0]) == "STABLE"
	var st := _rig_pose_at("straight", ec.rock_pos(pil[0]) if pil.size() == 1 else Vector3.INF)   # the Straight LOOKS at my pillar
	await _hold(st[0], st[1], st[2], 0.1)
	await _hold(rest[0], rest[1], rest[2], 0.2)
	var sl: Array = ec.log.filter(func(e): return str(e.ev) == "straight")
	T["R6 a Straight posed on the rig rails the Pillar (8.36 m/s)"] = sl.size() == 1 and bool(sl[0].grounded) and absf((sl[0].v as Vector3).length() - 8.36) < 0.1
	# R7–R8 (E2): Base → Ball on the rig, then a KICK pose lifts it (6 m/s up) — modifiers go through the same local_tick path
	await _hold(rest[0], rest[1], rest[2], 0.8)
	var bb := _rig_pose("base"); var bl := _rig_pose("ball")
	before = ec.rocks.keys()
	await _hold(bb[0], bb[1], bb[2], 0.3)
	await _hold(bl[0], bl[1], bl[2], 0.1)
	await _hold(rest[0], rest[1], rest[2], 1.8)
	var balls: Array = ec.rocks.keys().filter(func(r): return not before.has(r) and int(ec.rocks[r].owner) == int(pw.my_key()))   # (rocklook) MY cast's rock
	T["R7 Base → Ball on the rig spawns ONE Ball (150 kg) 1.5 m ahead"] = balls.size() == 1 and str(ec.rocks[balls[0]].kind) == "ball" and absf(ec.rock_pos(balls[0]).z - (_feet().z - 1.5)) < 0.3
	var kk := _rig_pose_at("kick", ec.rock_pos(balls[0]) if balls.size() == 1 else Vector3.INF)   # the Kick LOOKS at my ball
	await _hold(kk[0], kk[1], kk[2], 0.1)
	await _hold(rest[0], rest[1], rest[2], 0.2)
	var kl: Array = ec.log.filter(func(e): return str(e.ev) == "kick")
	T["R8 a Kick posed on the rig lifts the Ball: Δv 6 up"] = kl.size() == 1 and not balls.is_empty() and int(kl[0].rid) == int(balls[0]) and absf((kl[0].v as Vector3).y - 6.0) < 0.4
	if not kl.is_empty(): info_line("kick %s" % kl[0])
	# R9–R10 (E3): HOLD posed on the rig (normal = the RIGHT hand) pulls the Ball to RUMBLE's hold point from MY camera + right
	# palm (the offline holder pose = local_tick's); then a PARRY pose takes it: the hold ends, the Ball floats
	await _hold(rest[0], rest[1], rest[2], 1.5)
	var hp := _rig_pose_at("hold", ec.rock_pos(balls[0]) if not balls.is_empty() else Vector3.INF)   # (rocklook) LOOKING at my ball
	await _hold(hp[0], hp[1], hp[2], 2.5)
	var hl: Array = ec.log.filter(func(e): return str(e.ev) == "hold")
	var hpt := Vector3.INF
	if not balls.is_empty(): hpt = preload("res://scripts/earth_power.gd").hold_point("ball", rig.camera.global_position, rig.palm_r.global_position)
	var bpos: Vector3 = ec.rock_pos(balls[0]) if not balls.is_empty() else Vector3.INF
	T["R9 a Hold pose on the rig takes the Ball with the RIGHT hand; 2.5 s later it hangs at the hold point (≤ 0.15 m), no gravity"] = hl.size() == 1 \
		and str(hl[0].side) == "right" and bpos.distance_to(hpt) <= 0.15 and ec.rock_mods(balls[0]).get("gravity", 1.0) == 0.0
	info_line("hold %s · ball at %s · point %s (%.3f m)" % [hl, bpos, hpt, bpos.distance_to(hpt) if bpos.is_finite() else -1.0])
	var pr := _rig_pose_at("parry", ec.rock_pos(balls[0]) if not balls.is_empty() else Vector3.INF)   # (rocklook) LOOKING at my ball
	await _hold(pr[0], pr[1], pr[2], 0.1)
	var p_at: Vector3 = ec.rock_pos(balls[0]) if not balls.is_empty() else Vector3.INF
	await _hold(rest[0], rest[1], rest[2], 1.0)
	var pl_: Array = ec.log.filter(func(e): return str(e.ev) == "parry")
	var he: Array = ec.log.filter(func(e): return str(e.ev) == "hold_end")
	var p_now: Vector3 = ec.rock_pos(balls[0]) if not balls.is_empty() else Vector3.INF
	T["R10 a Parry pose on the rig takes the held Ball: the hold ends ('parried'), it floats still (moved ≤ 3 cm in 1 s)"] = pl_.size() == 1 \
		and he.size() == 1 and str(he[0].why) == "parried" and ec.rock_mods(balls[0]).get("parry", false) and p_now.distance_to(p_at) <= 0.03
	info_line("parry %s · hold_end %s · moved %.3f m" % [pl_, he, p_now.distance_to(p_at) if p_now.is_finite() else -1.0])
	await _e4_rig(rig, pv, ec, idle)
	await _e5_rig(rig, pv, ec, idle)
	for e in ec.log.filter(func(e): return str(e.ev) == "refused"): info_line("refused: %s" % e)
	for line in _info: print("[eptest] info ", line)
	rig.queue_free()

## (E4, earthE4-1114) poses in TRACKING SPACE (origin-local), as a real headset reports them: the head + hands ride the origin
## when the body jumps / dashes (a world-fixed head would pull the XR body back under it). Built once at the E4 start, over my feet.
var _loc := {}
func _e4_locals(rig) -> void:
	var o: Vector3 = _feet(); var inv: Transform3D = rig.global_transform.affine_inverse()
	for pid in ["rest", "jump", "dash", "sprint", "sprint_m"]:
		var pp: String = "sprint" if pid == "sprint_m" else pid
		var h := Transform3D(Basis(), Vector3(o.x, o.y + rec.target_head_y(pp if pp != "rest" else "base"), o.z))
		var w: Dictionary
		if pp == "rest": w = {"left": Transform3D(Basis(), h.origin + Vector3(-0.25, -0.75, 0.05)), "right": Transform3D(Basis(), h.origin + Vector3(0.25, -0.75, 0.05))}
		else: w = rec.target_world(pp, pid == "sprint_m", h, o.y)
		_loc[pid] = [inv * h, inv * (w.left as Transform3D), inv * (w.right as Transform3D)]

func _hold_rel(pid: String, secs: float, mir := false) -> void:
	var l: Array = _loc[pid + ("_m" if mir else "")]
	var t := 0.0
	while t < secs:
		var g: Transform3D = _rig_node.global_transform
		_pose_now = {"head": g * (l[0] as Transform3D), "left": g * (l[1] as Transform3D), "right": g * (l[2] as Transform3D)}
		_apply_pose()
		await get_tree().physics_frame; t += get_physics_process_delta_time()

## R11–R13 (E4): Jump, Dash, Sprint posed on the REAL rig (rig_xr + power_web_vr + the XR Tools PlayerBody)
func _e4_rig(rig, pv, ec, idle: Dictionary) -> void:
	for rid in ec.rocks.keys(): ec._end(rid, "test reset")             # (E5) offline rocks are SOLID now (you stand on them): a clear pad
	for i in 3: await get_tree().physics_frame
	_e4_locals(rig)
	await _hold_rel("rest", 1.5)
	var mv0: int = ec.moves.size()
	var y0: float = _feet().y
	await _hold_rel("jump", 0.1)
	var ymax := y0; var vy := 0.0
	var t := 0.0
	# (fb8b DK-D8-13) the air time follows the jump: up + down of the launch apex + 0.6 s to settle (2.0 s fixed was a +1 m jump)
	var air_s: float = 2.0 * EP.jump_launch_dv(1.0, Vector3.ZERO).y / 9.81 + 0.6
	while t < air_s:
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		ymax = maxf(ymax, _feet().y); vy = maxf(vy, _body.velocity.y)
	var jm: Array = ec.moves.slice(mv0)
	# (7A, Zeke 22:1x) Jump = a rock PILLAR launch: +JUMP_EXTRA_M over the old 2.87 m (7.5²/2g), standing still ⇒ straight up (no tilt)
	var rise_want: float = EP.jump_launch_dv(1.0, Vector3.ZERO).y if EC.LAUNCH_JUMP else EP.JUMP_DV
	rise_want = rise_want * rise_want / (2.0 * 9.81)
	T["R11 a Jump pose on the rig: granted, the XR body rises ≈ 2.87 m + the pillar's +1 m (earth_power.jump_launch_dv), lands"] = jm.size() == 1 and str(jm[0].move) == "jump" \
		and absf(ymax - y0 - rise_want) < 0.25 and (absf(_feet().y - y0) < 0.1 or absf(_feet().y - y0 - EP.JUMP_TOP_ABOVE) < 0.1)
	info_line("jump: moves %s · peak vy %.2f · rise %.2f m · back at %.3f" % [jm, vy, ymax - y0, _feet().y - y0])
	# (fb8b DK-D8-14) the jump pillar is a solid, usable rock now: straight up = you land back ON it (JUMP_TOP_ABOVE). Clear it so
	# the next jump starts from the pad.
	for rid in ec.rocks.keys(): if str(ec.rocks[rid].kind) == "launch" and int(ec.rocks[rid].owner) == int(net.powers.my_key()): ec._end(rid, "test reset")   # my jump pillar (world-rocks-ok: owner checked)
	await _settle()
	# R11b (Zeke 11-16 12:5x, Settings ▸ Powers ▸ Earth jump = SHOVE): no set speed — the pillar's top meets my feet and pushes me at
	# its own speed (earth_power.shove_profile), then lets go: no instant Δv at the cast, the push peaks at the pillar's speed, I rise
	# ≈ v²/2g + the push, land, and the pillar never hits me
	await _hold_rel("rest", 0.8)
	ec.test_jump_mode = "shove"
	var shp: Dictionary = EP.shove_profile()
	var hits0: int = ec.stats.hits
	mv0 = ec.moves.size(); y0 = _feet().y
	var vy_cast: float = _body.velocity.y
	await _hold_rel("jump", 0.1)
	var vy_at_cast: float = _body.velocity.y
	ymax = y0; vy = 0.0; t = 0.0
	while t < air_s + 0.3:
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		ymax = maxf(ymax, _feet().y); vy = maxf(vy, _body.velocity.y)
	ec.test_jump_mode = ""
	var sh: Array = ec.log.filter(func(e): return str(e.ev) == "shove_end")
	var rise_sh: float = float(shp.v) * float(shp.v) / (2.0 * 9.81) + float(shp.push_m)
	T["R11b SHOVE (Settings ▸ Powers ▸ Earth jump): the pillar pushes me at its own speed (≈ %.1f m/s) then lets go: I rise ≈ %.2f m, land, never hit" % [float(shp.v), rise_sh]] = \
		ec.moves.size() == mv0 + 1 and not sh.is_empty() and absf(vy - float(shp.v)) < 0.6 and absf(ymax - y0 - rise_sh) < 0.35 \
		and (absf(_feet().y - y0) < 0.1 or absf(_feet().y - y0 - EP.JUMP_TOP_ABOVE) < 0.1) and ec.stats.hits == hits0
	for rid in ec.rocks.keys(): if str(ec.rocks[rid].kind) == "launch" and int(ec.rocks[rid].owner) == int(net.powers.my_key()): ec._end(rid, "test reset")   # (fb8b) its pillar too (owner checked)
	await _settle()
	info_line("shove: vy before %.2f, 0.1 s after the cast %.2f · peak vy %.2f (pillar %.2f) · rise %.2f m (want %.2f) · back at %.3f · shove_end %s" % [vy_cast, vy_at_cast, vy, float(shp.v), ymax - y0, rise_sh, _feet().y - y0, sh.back() if not sh.is_empty() else {}])
	await _hold_rel("rest", 0.8)
	var p0: Vector3 = _feet(); mv0 = ec.moves.size()
	await _hold_rel("dash", 0.1)
	var vmax := 0.0; t = 0.0
	while t < 1.5:
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		vmax = maxf(vmax, Vector2(_body.velocity.x, _body.velocity.z).length())
	var re: Array = ec.log.filter(func(e): return str(e.ev) == "rail_end")
	var p1: Vector3 = _feet()
	# (7A, Zeke 22:06) Dash = a BURST (DASH_BURST_V) shoved from behind; a tap (pose not held) ends 'end reached' at the 4 m rail
	var dash_v: float = EP.DASH_BURST_V if EC.DASH_HOLD else EP.DASH_DV
	T["R12 a Dash pose on the rig: the XR body rides the rail −Z at the burst speed (7A: DASH_BURST_V), ends 'end reached' at 4 m (no sideways drift)"] = ec.moves.size() == mv0 + 1 \
		and not re.is_empty() and str(re.back().why) == "end reached" and absf(vmax - dash_v) < 0.15 and p0.z - p1.z > 4.0 and absf(p1.x - p0.x) < 0.05
	info_line("dash: vmax %.2f · moved %.2f m −Z, %.3f m x · rail_end %s" % [vmax, p0.z - p1.z, p1.x - p0.x, re.back() if not re.is_empty() else {}])
	await _hold_rel("rest", 1.0)
	# R13 Sprint: pump alternating sprint poses 3 s (the factor builds), then push the stick fully forward while still pumping
	for k in 10: await _hold_rel("sprint", 0.3, k % 2 == 1)
	var f_hi: float = ec.sprint_f
	var fwd_in := idle.duplicate(); fwd_in.stick = Vector2(0, 1)
	pv.test_input = [fwd_in, idle.duplicate()]
	var sp := 0.0; var mult := 1.0; var surfed := false
	for k in 4:                                                        # (fb8b) 4 × 0.3 s, not 6: surfing at ~9.8 m/s the body ran off the
		await _hold_rel("sprint", 0.3, k % 2 == 1)                    # pad's end (and R14 after it never saw its Straight)
		if not _body.on_ground: break                                  # sample ON the pad only
		sp = Vector2(_body.velocity.x, _body.velocity.z).length(); mult = pv.earth_sprint_applied; surfed = surfed or bool(ec.surfing)
	var walk: float = rig.gait_speeds().x if rig.has_method("gait_speeds") else 1.4
	# (fb8b DK-D8-8 + 11) stick FULLY forward + the arm pump + moving that way = a SURF (the real rig's intent path), and surfing
	# multiplies the stick × SURF_SPEED_X: walk × 3.4 × 2 ≈ 9.8 m/s (was walk × 3.4)
	var want_x: float = (1.0 + EP.SPRINT_MAX) * EP.SURF_SPEED_X
	T["R13 Sprint on the rig: alternating poses build the factor to 2.4; the stick fully forward then SURFS me at walk × 3.4 × SURF_SPEED_X"] = f_hi > 2.3 \
		and surfed and absf(sp - walk * want_x) < 0.8
	info_line("sprint: factor %.2f · stick × %.2f · surfing %s · speed %.2f m/s (walk %.2f, want %.2f) · surf on/off %s" % [f_hi, mult, surfed, sp, walk, walk * want_x,
		ec.log.filter(func(e): return str(e.ev) in ["surf_on", "surf_off", "surf_why"]).slice(-8)])
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	await _hold_rel("rest", 0.5)

## (fb8b) after a test's own jump pillar is removed the body drops back to the pad: wait till it stands still (≤ 3 s) — a cast
## made while it's still falling is refused "airborne" (earthpow R11b)
func _settle() -> void:
	var still := 0.0; var t := 0.0
	while t < 3.0 and still < 0.3:
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		still = still + 1.0 / 90.0 if _body.on_ground and absf(_body.velocity.y) < 0.2 else 0.0

## R14 (E5, earthE5-1114): SURF on the real rig — teleport the XR body onto a resting Disc, a Straight POSE (facing +Z) takes the
## Disc under my feet (no recoil), the ridden Disc is capped at 6.5 m/s and the XR Tools PlayerBody rides it (ride_carry: the
## rock's linear velocity); the stick steps me off ⇒ the ride ends, nothing carries me. The server's view of my head = the camera
## (the probe world's Net.world.player is its desktop player, so the test streams my head as test_heads, like a real VR session).
var _e5_head := false
var _fly_trace: Array = []
func _e5_rig(rig, pv, ec, idle: Dictionary) -> void:
	var key: int = net.powers.my_key()
	var spot := PAD + Vector3(-8.0, 0.0, -2.0)
	var did: int = ec.test_spawn(key, "disc", Transform3D(Basis(), spot + Vector3(0, 0.11, 0)), true)
	for i in 30: await get_tree().physics_frame
	var db: RigidBody3D = ec.rock_body(did)
	_pose_now = {}                                                    # (stop pinning the camera to the old world pose: it pulls the
	_body.velocity = Vector3.ZERO                                     # (fb8b) R13 now ends at ~9.8 m/s: a teleport keeps the velocity
	_body.teleport(Transform3D(Basis(), db.global_position + Vector3(0, 0.13, 0)))   # body back under it)
	for i in 3: await get_tree().physics_frame
	var o: Vector3 = _feet(); var inv: Transform3D = rig.global_transform.affine_inverse()
	var yb := Basis(Vector3.UP, PI)                                   # face +Z (the long way across the pad)
	for pid in ["rest", "straight"]:
		var h := Transform3D(yb, Vector3(o.x, o.y + rec.target_head_y("base" if pid == "rest" else pid), o.z))
		var w: Dictionary
		if pid == "rest": w = {"left": Transform3D(yb, h.origin + yb * Vector3(-0.25, -0.75, 0.05)), "right": Transform3D(yb, h.origin + yb * Vector3(0.25, -0.75, 0.05))}
		else: w = rec.target_world(pid, false, h, o.y)
		_loc[pid] = [inv * h, inv * (w.left as Transform3D), inv * (w.right as Transform3D)]
	_e5_head = true
	await _hold_rel("rest", 1.0)
	var on_ok: bool = int(ec.riding.get("rid", -1)) == did and ec.riders_of(did).has(key)
	info_line("surf: xr ground %s (meta %s) on_ground %s gv %s" % [_body.get("ground_node"), _body.ground_node.has_meta("earth_rid") if _body.get("ground_node") else "-", _body.get("on_ground"), _body.get("ground_velocity")])
	info_line("surf: on the disc %s · client riding %s · server riders %s · feet %s disc %s" % [on_ok, ec.riding, ec.riders_of(did), _feet(), db.global_position])
	var rc0: int = ec.stats.recoil; var hits0: int = ec.stats.hits
	ec._last.clear()
	await _hold_rel("straight", 0.1)
	var sl: Array = ec.log.filter(func(e): return str(e.ev) == "straight")
	var took: bool = not sl.is_empty() and int(sl.back().rid) == did
	info_line("surf: after the Straight pose · refused %s · last events %s" % [ec.log.filter(func(e): return str(e.ev) == "refused").slice(-2), ec.log.slice(-4).map(func(e): return e.ev)])
	var f0: Vector3 = _feet(); var d0: Vector3 = db.global_position
	var vmax := 0.0; var dev := 0.0; var t := 0.0; var vig := false
	while t < 1.2 and is_instance_valid(db):
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		if float(pv.get("_flying_t")) > 0.0: vig = true
		vmax = maxf(vmax, Vector2(db.linear_velocity.x, db.linear_velocity.z).length())
		dev = maxf(dev, Vector2((_feet() - f0).x - (db.global_position - d0).x, (_feet() - f0).z - (db.global_position - d0).z).length())
	var rode: float = (_feet() - f0).z
	T["R14a SURF on the rig: standing on a Disc, a Straight pose takes THAT Disc (no recoil), it's capped at 6.5 m/s"] = on_ok and took \
		and ec.stats.recoil == rc0 and vmax <= 6.55 and vmax > 3.0
	T["R14b the XR body RIDES the Disc (+Z ≥ 2 m in 1.2 s, off its track ≤ 0.25 m), is never hit by it, the >1 g vignette is armed"] = rode >= 2.0 and dev <= 0.25 \
		and ec.stats.hits == hits0 and vig
	info_line("surf: comfort vignette armed while riding: %s" % vig)
	info_line("surf: straight %s · vmax %.2f · rode %.2f m +Z · track dev %.3f m · hits %d→%d · recoil %d→%d" % [sl.back() if not sl.is_empty() else {}, vmax, rode, dev, hits0, ec.stats.hits, rc0, ec.stats.recoil])
	var side := idle.duplicate(); side.stick = Vector2(1, 0)
	pv.test_input = [side, idle.duplicate()]
	await _hold_rel("rest", 1.0)
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	await _hold_rel("rest", 0.5)
	var p_off: Vector3 = _feet()
	await _hold_rel("rest", 0.5)
	T["R14c step off with the stick ⇒ the ride ends (client + server), nothing carries me"] = ec.riding.is_empty() and not ec.riders_of(did).has(key) \
		and Vector2(_feet().x - p_off.x, _feet().z - p_off.z).length() < 0.1
	info_line("surf: off → riding %s riders %s drift %.3f" % [ec.riding, ec.riders_of(did), Vector2(_feet().x - p_off.x, _feet().z - p_off.z).length()])
	# ---- R15 FLIGHT on the rig: stand on a free Cube, Hold it (right hand) with the hand held a little high ⇒ the Cube + the XR body
	# climb together (the hold point rides up with my head — no flight code), capped at 4 m/s; let go ⇒ we come down together
	for r_ in ec.rocks.keys(): ec._end(r_, "test reset")
	var spot2 := PAD + Vector3(8.0, 0.0, 8.0)
	var cid: int = ec.test_spawn(key, "cube", Transform3D(Basis(), spot2 + Vector3(0, 0.5, 0)), true)
	for i in 30: await get_tree().physics_frame
	var cb: RigidBody3D = ec.rock_body(cid)
	_pose_now = {}
	_body.teleport(Transform3D(Basis(), cb.global_position + Vector3(0, 0.52, 0)))
	for i in 3: await get_tree().physics_frame
	o = _feet(); inv = rig.global_transform.affine_inverse()
	var hf := Transform3D(Basis(), Vector3(o.x, o.y + rec.target_head_y("base"), o.z))
	_loc["rest"] = [inv * hf, inv * Transform3D(Basis(), hf.origin + Vector3(-0.25, -0.75, 0.05)), inv * Transform3D(Basis(), hf.origin + Vector3(0.25, -0.75, 0.05))]
	_loc["fly"] = [inv * hf, inv * Transform3D(Basis(), hf.origin + Vector3(-0.3, -0.9, 0.0)), inv * Transform3D(Basis(), hf.origin + Vector3(0.0, -0.55, 0.0))]
	await _hold_rel("rest", 0.8)
	var on2: bool = int(ec.riding.get("rid", -1)) == cid and ec.riders_of(cid).has(key)
	var y0: float = _feet().y
	var nlog0: int = ec.log.size(); var nmv0: int = ec.moves.size()
	await _hold_rel("fly", 0.05)
	var why2: String = ec._modify3(key, "hold_right", _feet(), Vector3.FORWARD)
	var vyx := 0.0; var stayed := true; t = 0.0
	while t < 2.0 and is_instance_valid(cb):
		await _hold_rel("fly", 1.0 / 90.0); t += 1.0 / 90.0
		vyx = maxf(vyx, cb.linear_velocity.y)
		if t > 0.1 and int(ec.riding.get("rid", -1)) != cid: stayed = false
		if int(t * 90.0) % 6 == 0 and t < 0.8: _fly_trace.append([snappedf(t, 0.01), snappedf(_feet().x - cb.global_position.x, 0.01), snappedf(_feet().y, 0.01), snappedf(cb.global_position.y + 0.5, 0.01), snappedf(_feet().z - cb.global_position.z, 0.01), snappedf(_feet().z, 0.01), snappedf(rig.camera.global_position.z, 0.01), snappedf(cb.linear_velocity.z, 0.01), snappedf(_body.velocity.z, 0.01), snappedf(_body.velocity.y, 0.01), snappedf(cb.linear_velocity.y, 0.01), ec.riders_of(cid).size(), int(ec.riding.get("rid", -1))])
	var rose2: float = _feet().y - y0
	info_line("flight: ec.log during the climb %s · moves %s · sprint_f %.2f" % [ec.log.slice(nlog0), ec.moves.slice(nmv0), ec.sprint_f])
	info_line("flight: climb trace [t, dx, feet, top, dz, feet z, cam z, rock vz, my vz, my vy, rock vy, server riders, client riding] %s" % [_fly_trace])
	var gap: float = _feet().y - (cb.global_position.y + 0.5) if is_instance_valid(cb) else 99.0
	T["R15a FLIGHT on the rig: Hold the Cube I stand on, hand a little high ⇒ the XR body climbs with it ≥ 1.5 m in 2 s, ≤ 4 m/s, never leaving it"] = on2 \
		and why2 == "" and rose2 >= 1.5 and vyx <= 4.1 and stayed and absf(gap) < 0.1
	info_line("flight: on %s · hold '%s' · rose %.2f m · peak climb %.2f m/s · stayed %s · feet-to-top gap %.3f" % [on2, why2, rose2, vyx, stayed, gap])
	var hb_: Dictionary = ec.rocks.get(cid, {})
	if hb_.has("holds"): ec._hold_end(hb_, "right", "test let go")
	var ytop: float = _feet().y
	var gmin := 99.0; var gmax := -99.0; var trace := []; t = 0.0
	while t < 2.5:
		await _hold_rel("rest", 1.0 / 90.0); t += 1.0 / 90.0
		if is_instance_valid(cb):
			var g_: float = _feet().y - (cb.global_position.y + 0.5)
			gmin = minf(gmin, g_); gmax = maxf(gmax, g_)
			if int(t * 90.0) % 9 == 0: trace.append([snappedf(t, 0.01), snappedf(_feet().y, 0.01), snappedf(cb.global_position.y + 0.5, 0.01), snappedf(_body.velocity.y, 0.01), snappedf(cb.linear_velocity.y, 0.01)])
	info_line("flight: fall gap min %.3f max %.3f · trace [t, feet, top, v_me, v_rock] %s" % [gmin, gmax, trace])
	T["R15b let go ⇒ the Cube falls and the XR body comes down with it (lands on the pad, on the Cube, the Cube unbroken)"] = ec.rocks.has(cid) \
		and _feet().y < ytop - 1.0 and int(ec.riding.get("rid", -1)) == cid
	info_line("flight: let go at %.2f → %.2f · cube alive %s · riding %s" % [ytop, _feet().y, ec.rocks.has(cid), ec.riding])
	_e5_head = false; ec.test_heads.erase(key)

var _info: Array = []
func info_line(s: String) -> void: _info.append(s)

# ---------------------------------------------------------------- E3 (earthE3-1114): Hold + Parry online
var _track := {}                       ## rid -> [[t, x, y, z], …] every ~0.1 s for every Ball (both views)
var _track_t := 0.0
func _sample_track() -> void:
	var ec = net.powers.earth if net and net.powers else null
	if ec == null: return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _track_t < 0.1: return
	_track_t = now
	for rid in ec.rocks:
		if ec.is_world_rock(rid): continue   # (w8dfixa-1122, DK-8D-3) the world's rocks (gym stock, statues) are not this test's
		if str(ec.rocks[rid].kind) != "ball" and str(ec.rocks[rid].kind) != "disc": continue
		var p: Vector3 = ec.rock_pos(rid)
		if not p.is_finite(): continue
		if not _track.has(rid): _track[rid] = []
		_track[rid].append([snappedf(now, 0.01), snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])

func _report3(ec) -> void:
	for rid in _track: print("[eptest] TRACK %d %s %s" % [rid, ec.rocks[rid].kind if ec.rocks.has(rid) else "-", JSON.stringify(_track[rid])])
	_report(ec)

func _pick_earth() -> bool:
	var pw = net.powers
	pw.pick("earth")
	for i in 40:
		if pw.mine() == "earth": return true
		await get_tree().create_timer(0.1).timeout
	return pw.mine() == "earth"

func _caster3() -> void:
	await _online_wait()
	var ec = net.powers.earth
	_watching3 = true
	T["N1 the server granted my pick (earth)"] = await _pick_earth()
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	T["N0 the Watcher is online before I cast"] = net.names.values().has("Watcher")
	await get_tree().create_timer(3.0).timeout
	var pl = net.world.player
	pl.test_hands = {"right": Vector3(0.0, -0.15, -0.5), "left": Vector3(-0.1, -0.4, -0.3)}   # right arm out at shoulder height
	var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
	var H := clampf(head.origin.y - fy, 1.2, 2.1)
	rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
	print("[eptest] info head %s floor %.2f H %.2f" % [head.origin, fy, H])
	var before: Array = ec.rocks.keys()
	print("[eptest] CAST ball"); _cast(ec, "ball", [_snap(-0.35, "base", head, fy), _snap(0.0, "ball", head, fy)])
	var ball_rid: int = await _await_made(ec, before)                   # (rocklook) MY Ball: Hold + Stomp LOOK at it
	await get_tree().create_timer(2.0).timeout
	print("[eptest] CAST hold_right (looking at my ball %d)" % ball_rid); _cast(ec, "hold_right", [_snap_at(0.0, "hold", head, fy, ec.rock_pos(ball_rid) if ball_rid >= 0 else Vector3.INF)])
	await get_tree().create_timer(5.0).timeout                         # it rises to the hold point and settles (~2 s to 5 cm, ζ ≈ 0.37)
	print("[eptest] MARK sweep_start")
	for i in 30:                                                       # the arm sweeps 0.4 m to the right over 1.5 s
		pl.test_hands["right"] = Vector3(0.4 * float(i + 1) / 30.0, -0.15, -0.5)
		await get_tree().create_timer(0.05).timeout
	await get_tree().create_timer(4.0).timeout                         # … and the Ball settles at the new point
	print("[eptest] MARK sweep_end")
	print("[eptest] CAST stomp (looking at my ball %d)" % ball_rid); _cast(ec, "stomp", [_snap_at(0.0, "stomp", head, fy, ec.rock_pos(ball_rid) if ball_rid >= 0 else Vector3.INF)])
	await get_tree().create_timer(1.5).timeout
	pl.test_hands = {}
	# PARRY: stand 5 m in front of the Watcher, facing it; it casts a Disc at me
	var wid := -1
	for id in net.names: if str(net.names[id]) == "Watcher": wid = id
	var ra = net._remotes.get(wid)
	var placed := false
	if ra != null and not (ra._buf as Array).is_empty():
		var wh: Transform3D = ra._buf.back()[1]
		var wf: Vector3 = Rec.yaw_frame(wh).fwd
		# 5 m BEHIND the Watcher (the open spawn side, away from the dais), facing it; the Watcher turns round to cast
		var spot: Vector3 = Vector3(wh.origin.x, pl.global_position.y, wh.origin.z) - wf * 5.0
		pl.global_position = spot; pl.velocity = Vector3.ZERO
		pl._yaw = atan2(-wf.x, -wf.z); pl._apply_look()                # my forward (−Z of my body) = wf = toward the Watcher
		placed = true
		print("[eptest] info placed at %s facing %s (watcher at %s fwd %s)" % [spot, wf, wh.origin, wf])
	T["N3 I stood in front of the Watcher"] = placed
	await get_tree().create_timer(1.5).timeout
	me = _me(); head = me[0]; fy = me[1]
	var f := FileAccess.open("/tmp/ep3_disc", FileAccess.WRITE); f.store_string("1"); f.close()
	var parried := 0
	var t0 := Time.get_ticks_msec()
	var last_cast := -10.0
	while Time.get_ticks_msec() - t0 < 6000 and parried < 1:            # ONE parry (a 2nd would cancel the float)
		await get_tree().physics_frame
		for rid in ec.rocks:
			var r: Dictionary = ec.rocks[rid]
			if str(r.kind) != "disc" or int(r.owner) != wid: continue
			var p: Vector3 = ec.rock_pos(rid)
			var hd: Vector3 = (net.world.player.get_pose()["head"] as Transform3D).origin
			var dist := Vector2(p.x - hd.x, p.z - hd.z).length()
			var sp := (r.vel as Vector3).length()
			var now := Time.get_ticks_msec() / 1000.0
			if dist < 2.4 and sp > 2.0 and now - last_cast > 0.35:
				me = _me(); head = me[0]; fy = me[1]
				print("[eptest] CAST parry (disc %d at %.2f m, %.1f m/s in my view)" % [rid, dist, sp])
				_cast(ec, "parry", [_snap_at(0.0, "parry", head, fy, p)]); parried += 1; last_cast = now   # (rocklook) LOOKING at the Disc
	await get_tree().create_timer(2.4).timeout                         # mid-float (3 s): the track has ≥ 2 s of the Disc hanging
	print("[eptest] MARK float_mid")
	_report3(ec)
	await get_tree().create_timer(2.0).timeout
	T["N2 my casts were sent (ball, hold_right, stomp + ≥ 1 parry)"] = ec.stats.sent >= 4
	print("[eptest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

func _watcher3() -> void:
	await _online_wait()
	var ec = net.powers.earth
	_watching3 = true
	var got: bool = await _pick_earth()
	print("[eptest] info watcher earth %s" % got)
	var t := 0.0
	var secs := float(OS.get_environment("EP_WATCH_S")) if OS.get_environment("EP_WATCH_S") != "" else 60.0
	while t < secs:
		await get_tree().create_timer(0.1).timeout; t += 0.1
		if FileAccess.file_exists("/tmp/ep3_disc"):
			DirAccess.remove_absolute("/tmp/ep3_disc")
			var wpl = net.world.player                                   # turn round to face Rocky (5 m behind me)
			wpl._yaw += PI; wpl._apply_look()
			await get_tree().create_timer(0.8).timeout                   # (the server sees my new head yaw)
			var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
			var H := clampf(head.origin.y - fy, 1.2, 2.1)
			rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
			print("[eptest] WCAST disc at %s" % head.origin)
			_cast(ec, "disc", [_snap(-0.35, "base", head, fy), _snap(0.0, "disc", head, fy)])
		if FileAccess.file_exists("/tmp/ep_watch_stop"): break
	_report3(ec)
	print("[eptest] WATCH DONE")
var _watching3 := false

# ================================================================ E4 online (earthE4-1114): Jump + Dash seen by both
var _head_track: Array = []            ## [[t, x, y, z], …] at ~30 Hz: mine (caster) or Rocky's as the stream shows it (watcher)
var _htrack_id := -2                    ## -1 = me, else the remote peer whose head I track
var _htrack_t := 0.0
func _sample_head(delta: float) -> void:
	_htrack_t += delta
	if _head_track.size() > 0 and _htrack_t - float(_head_track.back()[0]) < 0.033: return
	var p := Vector3.INF
	if _htrack_id == -1:
		var pl = net.world.player if net.world else null
		if pl and pl.has_method("get_pose"): p = (pl.get_pose()["head"] as Transform3D).origin
	elif _htrack_id >= 0: p = net._remote_head(_htrack_id)
	if p.is_finite(): _head_track.append([snappedf(_htrack_t, 0.001), snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])

## the peer called `nm` once it is online, else -2 = "track nobody" (fix9d_motion: a not-found -1 was _htrack_id's "me" ⇒ the
## Watcher recorded its OWN still head as Rocky's ⇒ earth4mp J3/J4 + earth5mp K4 red whenever Rocky booted > 30 s late)
func _peer_named(nm: String, secs: float) -> int:
	for i in int(secs / 0.2):
		for id in net.names: if str(net.names[id]) == nm: return id
		await get_tree().create_timer(0.2).timeout
	print("[eptest] ⚠ setup: %s never came online" % nm)
	return -2

func _process(delta: float) -> void:
	if _htrack_id != -2: _sample_head(delta)
	if _rtrack_on: _sample_rock()

func _caster4() -> void:
	await _online_wait()
	var ec = net.powers.earth
	T["N1 the server granted my pick (earth)"] = await _pick_earth()
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	var wid: int = await _peer_named("Watcher", 20.0)
	T["N0 the Watcher is online before I move"] = wid >= 0
	await get_tree().create_timer(3.0).timeout
	var pl = net.world.player
	# a clear line for the Dash: away from the Watcher (and nothing WORLD within 6 m ahead at knee + chest height)
	var wh: Vector3 = net._remote_head(wid)
	var away := Vector3(pl.global_position.x - wh.x, 0, pl.global_position.z - wh.z) if wh.is_finite() else Vector3.ZERO
	var base_yaw: float = atan2(-away.x, -away.z) if away.length() > 0.1 else pl._yaw   # (E5 fix: forward = (−sin, −cos) ⇒ AWAY)
	var chosen := -1.0
	var space := get_viewport().world_3d.direct_space_state
	for k in 8:
		var yaw: float = base_yaw + [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, PI][k]
		var dir := Vector3(-sin(yaw), 0, -cos(yaw))                     # player_flat: forward = −Z of the body
		var clear := true
		for hh in [0.4, 1.2]:
			var from: Vector3 = pl.global_position + Vector3.UP * hh
			var q := PhysicsRayQueryParameters3D.create(from, from + dir * 6.0, Layers.WORLD)
			if not space.intersect_ray(q).is_empty(): clear = false
		if clear: chosen = yaw; break
	if chosen != -1.0: pl._yaw = chosen; pl._apply_look()
	T["N3 a clear 6 m line to dash along"] = chosen != -1.0
	await get_tree().create_timer(1.2).timeout                        # (the server sees my new head yaw)
	var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
	var H := clampf(head.origin.y - fy, 1.2, 2.1)
	rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
	print("[eptest] info head %s floor %.2f H %.2f fwd %s" % [head.origin, fy, H, Rec.yaw_frame(head).fwd])
	_htrack_id = -1
	await get_tree().create_timer(1.0).timeout
	print("[eptest] MARK jump %.3f" % _htrack_t); _cast(ec, "jump", [_snap(0.0, "jump", head, fy)])
	await get_tree().create_timer(3.0).timeout
	me = _me(); head = me[0]; fy = me[1]
	var p0: Vector3 = pl.global_position
	print("[eptest] MARK dash %.3f" % _htrack_t); _cast(ec, "dash", [_snap(0.0, "dash", head, fy)])
	await get_tree().create_timer(3.0).timeout
	var p1: Vector3 = pl.global_position
	var fwd: Vector3 = Rec.yaw_frame(head).fwd
	print("[eptest] SELFDASH %s" % JSON.stringify({"from": [p0.x, p0.y, p0.z], "to": [p1.x, p1.y, p1.z], "along": (p1 - p0).dot(fwd), "side": absf((p1 - p0).dot(fwd.cross(Vector3.UP)))}))
	var mv: Array = ec.moves.filter(func(m): return str(m.how) == "predicted")
	T["N4 my Jump + Dash were PREDICTED on my body (zero ping) and sent"] = mv.size() == 2 and str(mv[0].move) == "jump" and str(mv[1].move) == "dash" and ec.stats.sent == 2
	var re: Array = ec.log.filter(func(e): return str(e.ev) == "rail_end")
	print("[eptest] info rail ends %s" % [re])
	# FORGERIES (straight at the server RPC)
	me = _me(); head = me[0]; fy = me[1]
	print("[eptest] CAST jump airborne"); ec._cast_up.rpc_id(1, "jump", [_snap(0.0, "jump", head, fy)], H, H * 0.875, true)
	await get_tree().create_timer(0.5).timeout
	var far_h := head; far_h.origin += Vector3(30, 0, 0)
	print("[eptest] CAST dash far"); ec._cast_up.rpc_id(1, "dash", [_snap(0.0, "dash", far_h, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.5).timeout
	print("[eptest] CAST jump twice"); ec._cast_up.rpc_id(1, "jump", [_snap(0.0, "jump", head, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.08).timeout
	ec._cast_up.rpc_id(1, "jump", [_snap(0.0, "jump", head, fy)], H, H * 0.875, false)
	await get_tree().create_timer(0.5).timeout
	print("[eptest] CAST sprint"); ec._cast_up.rpc_id(1, "sprint", [_snap(0.0, "sprint", head, fy)], H, H * 0.875, false)
	await get_tree().create_timer(1.5).timeout
	var rf: Array = ec.moves.filter(func(m): return str(m.how) == "refused")
	print("[eptest] REFUSED_RX %s" % JSON.stringify(rf.map(func(m): return [m.move, m.why])))
	T["N5 the server's refusals came back to me (airborne Jump, far Dash, the 2nd Jump)"] = rf.size() == 3
	_htrack_id = -2
	print("[eptest] STRACK %s" % JSON.stringify(_head_track))
	print("[eptest] POSEGAP %.3f" % _pose_gap)              # (e2disc) this caster has no _report
	print("[eptest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

func _watcher4() -> void:
	await _online_wait()
	var ec = net.powers.earth
	var got: bool = await _pick_earth()
	print("[eptest] info watcher earth %s" % got)
	var rid: int = await _peer_named("Rocky", 120.0)   # (fix9d_motion) Rocky boots AFTER I'm online: 30 s ran out under load
	T["W0 Rocky came online (I track HIS head, not mine)"] = rid >= 0
	_htrack_id = rid
	var t := 0.0
	var secs := float(OS.get_environment("EP_WATCH_S")) if OS.get_environment("EP_WATCH_S") != "" else 60.0
	while t < secs:
		await get_tree().create_timer(0.5).timeout; t += 0.5
		if FileAccess.file_exists("/tmp/ep_watch_stop"): break
	_htrack_id = -2
	print("[eptest] RTRACK %s" % JSON.stringify(_head_track))
	print("[eptest] MOVEFX %s" % JSON.stringify(ec.move_fx.map(func(m): return [m.id, m.move])))
	_report(ec)
	print("[eptest] WATCH DONE")

# ================================================================ E5 online (earthE5-1114): RIDING a rock, seen by both
## Rocky raises a Cube on a clear line away from the Watcher, steps onto it (a test teleport — every client owns its body), the
## server lists him as its rider, a Straight pose takes the Cube under his feet (no recoil) and rail-slides it (capped 6.5 ridden):
## he rides it. Both print a head track (STRACK / RTRACK) + the Cube as their view draws it (SROCK / WROCK).
var _rtrack: Array = []                ## [[t, x, y, z], …] the first Cube this view draws, at ~30 Hz
var _rtrack_on := false
var _rtrack_t := 0.0
func _sample_rock() -> void:
	var ec = net.powers.earth if net and net.powers else null
	if ec == null: return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _rtrack_t < 0.033: return
	_rtrack_t = now
	for rid in ec.rocks:
		if ec.is_world_rock(rid): continue   # (w8dfixa-1122, DK-8D-3) the world's rocks (gym stock, statues) are not this test's
		if str(ec.rocks[rid].kind) != "cube": continue
		var p: Vector3 = ec.rock_pos(rid)
		if p.is_finite(): _rtrack.append([snappedf(_htrack_t, 0.001), snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
		return

## (k3ride-1122, DK-8D-3) how far a rock of `kind` can slide from `at` (its spawn spot, feet level) along `dir` before its OWN box
## touches anything a rock collides with (earth_casts.ROCK_MASK minus other rocks), from 3 cm over the floor up. Returns
## [free metres (capped at length), "what it hits first" or ""]. Every test that sends a rock sliding along a line it chose must
## check the line with THIS (rays from 0.12 m passed over the Mirror's 0.115 m base: earth5mp K3 red).
const K3_RIDE_LINE := 13.0             ## the ridden slide (~10.7 m at the 6.5 m/s ride cap in the test's 4 s) + margin
func _rock_line_free(space: PhysicsDirectSpaceState3D, kind: String, at: Vector3, dir: Vector3, length: float) -> Array:
	var sz: Vector3 = EP.spec(kind).get("size", Vector3.ONE)
	var bx := BoxShape3D.new(); bx.size = Vector3(sz.x + 0.06, sz.y - 0.06, sz.z + 0.06)
	var sq := PhysicsShapeQueryParameters3D.new(); sq.shape = bx
	sq.collision_mask = Layers.WORLD | Layers.PROPS | Layers.PROP_SOLID | Layers.HELD
	sq.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), at + Vector3.UP * (0.03 + bx.size.y * 0.5))
	sq.motion = dir * length
	var fr := space.cast_motion(sq)
	if fr.size() != 2 or float(fr[0]) >= 1.0: return [length, ""]
	sq.transform.origin += sq.motion * float(fr[1]); sq.motion = Vector3.ZERO
	var ri := space.get_rest_info(sq)
	var what := ""
	if not ri.is_empty():
		var o = instance_from_id(int(ri.collider_id))
		what = "%s (%s, layer %s) at %s" % [(o as Node).get_path() if o is Node else o, o.get_class() if o else "?", (o as CollisionObject3D).collision_layer if o is CollisionObject3D else -1, ri.point]
	return [length * float(fr[0]), what]

func _caster5() -> void:
	await _online_wait()
	var ec = net.powers.earth
	T["N1 the server granted my pick (earth)"] = await _pick_earth()
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	var wid: int = await _peer_named("Watcher", 20.0)
	T["N0 the Watcher is online before I move"] = wid >= 0
	await get_tree().create_timer(3.0).timeout
	var pl = net.world.player
	var wh: Vector3 = net._remote_head(wid)
	var away := Vector3(pl.global_position.x - wh.x, 0, pl.global_position.z - wh.z) if wh.is_finite() else Vector3.ZERO
	var base_yaw: float = atan2(-away.x, -away.z) if away.length() > 0.1 else pl._yaw   # (E5 fix: forward = (−sin, −cos) ⇒ AWAY)
	var chosen := -1.0
	var space := get_viewport().world_3d.direct_space_state
	# (k3ride-1122, DK-8D-3) the line is judged by the CUBE'S OWN BOX sliding along it from the floor up (_rock_line_free), not by rays
	# from 0.12 m: K3 went red 3 in ~10 runs (582e2b9 AND main) when the Cube ran into low scenery the rays passed over (the Mirror's
	# base at 0.115 m, the DaisRamp) — the server ended it ("hit scenery") mid-ride and Rocky's end sample found no Cube (-1 / 99 m).
	# 16 yaws, nearest-to-away first, so a crowded spawn still finds a line. Rays above the Cube still check the RIDER (1.6-2.9 m).
	var yaws: Array = [0.0]
	for i in range(1, 9): yaws.append(i * PI / 8.0); yaws.append(-i * PI / 8.0)
	var free_m := 0.0
	for off in yaws.slice(0, 16):
		var yaw: float = base_yaw + float(off)
		var dir := Vector3(-sin(yaw), 0, -cos(yaw))
		var fr := _rock_line_free(space, "cube", pl.global_position + dir * float(EP.spec("cube").ahead), dir, K3_RIDE_LINE)
		var clear: bool = float(fr[0]) >= K3_RIDE_LINE
		for hh in [1.6, 2.4, 2.9]:                                         # the rider standing on it
			for side in [-0.45, 0.0, 0.45]:
				var from: Vector3 = pl.global_position + Vector3.UP * hh + dir.cross(Vector3.UP) * side
				var q := PhysicsRayQueryParameters3D.create(from, from + dir * 16.0, Layers.WORLD | Layers.PROPS | Layers.PROP_SOLID | Layers.HELD)
				if not space.intersect_ray(q).is_empty(): clear = false
		print("[eptest] K3LINE yaw %.2f dir %s cube-free %.2f m%s%s" % [yaw, dir, float(fr[0]), (" · first hit " + str(fr[1])) if str(fr[1]) != "" else "", " CHOSEN" if clear else ""])
		if clear: chosen = yaw; free_m = float(fr[0]); break
	var force := OS.get_environment("EP_K3_AT").split(",")          # tests only: "x,z,yaw" replays a known geometry (the K3 reds)
	if force.size() == 3:
		pl.global_position = Vector3(float(force[0]), pl.global_position.y, float(force[1])); pl.velocity = Vector3.ZERO
		chosen = float(force[2]); var fd := Vector3(-sin(chosen), 0, -cos(chosen))
		var ff := _rock_line_free(space, "cube", pl.global_position + fd * float(EP.spec("cube").ahead), fd, K3_RIDE_LINE)
		free_m = float(ff[0]); print("[eptest] K3LINE FORCED at %s yaw %.2f cube-free %.2f m · first hit %s" % [pl.global_position, chosen, free_m, ff[1]])
	if chosen != -1.0: pl._yaw = chosen; pl._apply_look()
	T["N3 a clear 16 m line to ride along"] = chosen != -1.0
	print("[eptest] K3FREE %.2f" % free_m)                              # the harness's K3S: the chosen line's Cube-box free length
	await get_tree().create_timer(1.2).timeout
	var me := _me(); var head: Transform3D = me[0]; var fy: float = me[1]
	var H := clampf(head.origin.y - fy, 1.2, 2.1)
	rec = Rec.new(); rec.calibrate(H, H * 0.875); ec.calibrate(H, H * 0.875)
	var before: Array = ec.rocks.keys()
	print("[eptest] CAST cube"); _cast(ec, "cube", [_snap(-0.35, "base", head, fy), _snap(0.0, "cube", head, fy)])
	var cid := -1
	for i in 40:
		await get_tree().create_timer(0.1).timeout
		if cid == -1: cid = _made(ec, before)                         # (rocklook) the Cube MY cast raised (not "a cube of mine")
		if cid != -1 and ec.rock_state(cid) == "STABLE": break
	await get_tree().create_timer(0.8).timeout
	T["N2 my Cube rose (STABLE)"] = cid != -1 and ec.rock_state(cid) == "STABLE"
	var cp: Vector3 = ec.rock_pos(cid) if cid != -1 else pl.global_position
	pl.global_position = Vector3(cp.x, cp.y + 0.53, cp.z); pl.velocity = Vector3.ZERO      # step onto it
	_htrack_id = -1; _rtrack_on = true
	await get_tree().create_timer(1.5).timeout
	T["N4 my client stands on the Cube (on the floor, riding it)"] = pl.is_on_floor() and int(ec.riding.get("rid", -1)) == cid
	print("[eptest] info on cube: riding %s floor %s feet %s cube %s" % [ec.riding, pl.is_on_floor(), pl.global_position, ec.rock_pos(cid)])
	head = pl.get_pose()["head"]; fy = pl.global_position.y
	var f0: Vector3 = pl.global_position; var c0: Vector3 = ec.rock_pos(cid)
	# (rocklook) the Cube is UNDER my feet: THE ROCK RULE's first step (the rock I stand on) — the level head is kept so the
	# ride's forward stays the yaw this test chose for its clear line
	print("[eptest] MARK straight %.3f" % _htrack_t); _cast(ec, "straight", [_snap(0.0, "straight", head, fy)])
	await get_tree().create_timer(4.0).timeout
	var f1: Vector3 = pl.global_position; var c1: Vector3 = ec.rock_pos(cid)
	var fwd: Vector3 = Rec.yaw_frame(head).fwd
	print("[eptest] SELFRIDE %s" % JSON.stringify({"along": (f1 - f0).dot(fwd), "cube_along": (c1 - c0).dot(fwd) if c1.is_finite() else -1.0,
		"over": Vector2(f1.x - c1.x, f1.z - c1.z).length() if c1.is_finite() else 99.0, "dy": f1.y - f0.y, "riding": ec.riding.has("rid"), "knocks": ec.knocks.size(), "recoil": ec.recoiled.length()}))
	_htrack_id = -2; _rtrack_on = false
	print("[eptest] STRACK %s" % JSON.stringify(_head_track))
	print("[eptest] SROCK %s" % JSON.stringify(_rtrack))
	_report(ec)
	print("[eptest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

func _watcher5() -> void:
	await _online_wait()
	var ec = net.powers.earth
	var got: bool = await _pick_earth()
	print("[eptest] info watcher earth %s" % got)
	var rid: int = await _peer_named("Rocky", 120.0)   # (fix9d_motion) Rocky boots AFTER I'm online: 30 s ran out under load
	T["W0 Rocky came online (I track HIS head, not mine)"] = rid >= 0
	_htrack_id = rid; _rtrack_on = true
	var t := 0.0
	var secs := float(OS.get_environment("EP_WATCH_S")) if OS.get_environment("EP_WATCH_S") != "" else 60.0
	while t < secs:
		await get_tree().create_timer(0.5).timeout; t += 0.5
		if FileAccess.file_exists("/tmp/ep_watch_stop"): break
	_htrack_id = -2; _rtrack_on = false
	print("[eptest] RTRACK %s" % JSON.stringify(_head_track))
	print("[eptest] WROCK %s" % JSON.stringify(_rtrack))
	_report(ec)
	print("[eptest] WATCH DONE")
