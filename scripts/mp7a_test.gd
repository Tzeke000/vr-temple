extends Node
## (mt7a-mpsuites-1116, list: 7A) TEST DRIVER for the 3 owed 7A multiplayer suites — harness mp/rocklift7a.py,
## mp/webcar7a.py, mp/potion7a.py (shared launcher mp/mp7a_lib.py). TEST-ONLY: no gameplay code changes, NO new @rpc
## (the protocol hash is unchanged — it hashes only @rpc methods of net.gd RPC_SCRIPTS; this script is not one of them).
##   --nettest=mp7a_srv   on the SERVER (`--server --port=… --nettest=mp7a_srv`): runs the commands the harness appends to
##                        $MP7A_DIR/server.q and prints what the suites assert on, as the SERVER sees it:
##                          [mp7a] RPOS t rid kind state x y z tilt hands force      every 0.1 s, every live earth rock
##                          [mp7a] HG {…}        every new earth hand-grab event (grab / let / slip / tip / refused + why)
##                          [mp7a] HEAL {…}      every heal the server judged (ok + HP given, or the refusal's why)
##                          [mp7a] HP key v      a player's server HP changed
##                          [mp7a] PEND key ref  a web→prop/car link STASHED while its web waited for the swinger's pose (bp-net #3)
##                          [mp7a] LINK key ref  the server's _props_of (a web riding a prop/car) changed
##                          [mp7a] CARS name [k] the server's cars_webbed(peer) changed
##                          [mp7a] CORK prop corked   the server's copy of a potion's cork changed
##   --nettest=mp7a_cli   a desktop CLIENT (its name = its invite): runs $MP7A_DIR/<name lower>.q and, once told to "watch",
##                        prints what IT sees: [mp7a] VIEW (rocks) · WEBV (others' webs + the car they ride) · CORKV · HPV
## A queue = JSON lines {"seq": n, "op": …} appended by the harness; each is run in order and answered with
## "[mp7a] DONE <seq> <json>". The file $MP7A_DIR/stop ⇒ the driver returns (net.gd's _self_test tail then quits).
## Every teleport below is a TEST placement (`# tp-guard: test (--nettest)`).
const Rec := preload("res://scripts/pose_recognizer.gd")
const WebSling := preload("res://scripts/web_sling.gd")
const BCatch := preload("res://scripts/bend_catch.gd")   ## (projsync) the client's latency lead, reported by pballs
var net
var dir := ""
var me_name := ""
var _q := ""
var _qpos := 0
var _t0 := 0
var _watch := {}
var _hz := 10.0
var _acc := 0.0
var _hands_w := {}                     ## client: "left"/"right" -> WORLD point the test holds that hand at
var _mine_rocks: Array = []            ## server: rids this driver spawned
var _last := {}                        ## change-detectors (key -> last printed value)
var _pw_cur := 0.0                     ## (fix9a5) ticks-clock time of THIS physics_frame signal (the step has not run yet)
var _pw_prev := 0.0                    ## (fix9a5) … of the previous one = when the positions we report now were COMPUTED
func _on_pframe() -> void: _pw_prev = _pw_cur; _pw_cur = Time.get_ticks_usec() / 1e6

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	_t0 = Time.get_ticks_msec()
	get_tree().physics_frame.connect(_on_pframe)                         # (fix9a5) frame-true stamps for an AUTHORITATIVE ball (no w_last)
	dir = OS.get_environment("MP7A_DIR")
	if dir == "": dir = "/tmp/mp7a"
	if which == "mp7a_srv":
		me_name = "server"
	else:
		for i in 100:
			if net.online(): break
			await get_tree().create_timer(0.2).timeout
		await get_tree().create_timer(1.0).timeout
		me_name = str(net.names.get(net.multiplayer.get_unique_id(), OS.get_environment("MP7A_NAME"))).to_lower()
		if OS.get_environment("MP7A_NAME") != "": me_name = OS.get_environment("MP7A_NAME").to_lower()
	_q = dir + "/" + me_name + ".q"
	print("[mp7a] READY %s id %d queue %s" % [me_name, net.multiplayer.get_unique_id(), _q])
	var limit := Time.get_ticks_msec() + int(float(OS.get_environment("MP7A_MAX_S") if OS.get_environment("MP7A_MAX_S") != "" else "900") * 1000.0)
	while not FileAccess.file_exists(dir + "/stop") and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame
		_tick(get_physics_process_delta_time())
		for line in _new_lines():
			var c = JSON.parse_string(line)
			if not (c is Dictionary): continue
			var res = await _do(c)
			print("[mp7a] DONE %d %s" % [int(c.get("seq", -1)), JSON.stringify(res)])
	print("[mp7a] STOP %s" % me_name)

func _t() -> float: return float(Time.get_ticks_msec() - _t0) / 1000.0

func _new_lines() -> PackedStringArray:
	var out := PackedStringArray()
	if not FileAccess.file_exists(_q): return out
	var f := FileAccess.open(_q, FileAccess.READ)
	if f == null: return out
	if f.get_length() <= _qpos: return out
	f.seek(_qpos)
	var txt := f.get_buffer(f.get_length() - _qpos).get_string_from_utf8()
	var cut := txt.rfind("\n")
	if cut < 0: return out                                              # a half-written line: next frame
	_qpos += txt.substr(0, cut + 1).to_utf8_buffer().size()
	for l in txt.substr(0, cut).split("\n"):
		if l.strip_edges() != "": out.append(l)
	return out

static func _v(a) -> Vector3:
	if a is Array and a.size() >= 3: return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO
static func _num(x: float):                    ## JSON-safe: NaN/INF → null (Python's json can't read Godot's "nan")
	return null if is_nan(x) or is_inf(x) else snappedf(x, 0.001)
static func _a(v: Vector3) -> Array: return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
func _changed(k: String, v) -> bool:
	var s := str(v)
	if str(_last.get(k, "\u0000")) == s: return false
	_last[k] = s
	return true

# ================================================================ every frame
func _tick(delta: float) -> void:
	var pl = net.world.player if net.world else null
	if pl != null and not _hands_w.is_empty():                          # hold the test hands at their WORLD points (yaw frame)
		var head: Transform3D = pl.get_pose()["head"]
		var body := Transform3D(Basis(Vector3.UP, float(pl._yaw)), head.origin)
		var th := {}
		for k in _hands_w: th[k] = body.affine_inverse() * (_hands_w[k] as Vector3)
		pl.test_hands = th
	if net.is_server: _srv_frame()
	_acc += delta
	if _acc < 1.0 / _hz: return
	_acc = 0.0
	if net.is_server: _srv_report()
	else: _cli_report()

## server, every physics frame: the short-lived web states (a stash lives ~ the pose wait)
func _srv_frame() -> void:
	var pw = net.powers
	if pw == null: return
	for k in pw._web_prop_pend:
		if _changed("pend:" + str(k), pw._web_prop_pend[k]): print("[mp7a] PEND %.3f %s %s" % [_t(), k, str(pw._web_prop_pend[k][0])])
	for k in _last.keys():
		if str(k).begins_with("pend:") and not pw._web_prop_pend.has(str(k).substr(5)) and str(_last[k]) != "-":
			_last[k] = "-"; print("[mp7a] PEND %.3f %s -" % [_t(), str(k).substr(5)])
	var links := {}
	for k in pw._props_of: links[k] = str(pw._props_of[k][0])
	if _changed("links", links): print("[mp7a] LINK %.3f %s" % [_t(), JSON.stringify(links)])
	for id in net.names:
		var cw: Array = pw.cars_webbed(id)
		if _changed("cars:%d" % id, cw): print("[mp7a] CARS %.3f %s %s" % [_t(), str(net.names[id]).to_lower(), JSON.stringify(cw)])

func _srv_report() -> void:
	var ec = net.powers.earth if net.powers else null
	if ec != null:
		for rid in ec.rocks:   # world-rocks-ok: reports EVERY rock by rid (mp7a.py picks its own by rid)
			var r: Dictionary = ec.rocks[rid]
			var b = r.get("body")
			if not is_instance_valid(b): continue
			var p: Vector3 = (b as Node3D).global_position
			var tilt := rad_to_deg((b as Node3D).global_basis.orthonormalized().y.angle_to(Vector3.UP))
			var f: Vector3 = ec.hgrab_force.get(int(rid), Vector3.ZERO) if r.has("hgrabs") else Vector3.ZERO
			print("[mp7a] RPOS %.2f %d %s %s %.3f %.3f %.3f %.1f %d %.0f" % [_t(), int(rid), str(r.kind), ec.rock_state(int(rid)), p.x, p.y, p.z, tilt,
				(r.get("hgrabs", {}) as Dictionary).size(), f.length()])
		for e in ec.hgrab_log:
			if (e as Dictionary).has("_p"): continue
			e["_p"] = true
			var o := (e as Dictionary).duplicate(); o.erase("_p"); o["t"] = snappedf(_t(), 0.01)
			if o.has("off"): o["off"] = _a(o.off)
			o["by_name"] = str(net.names.get(int(o.get("by", 0)), "?")).to_lower()
			print("[mp7a] HG %s" % JSON.stringify(o))
	var dm = net.damage
	if dm != null:
		for e in dm.heals:
			if (e as Dictionary).has("_p"): continue
			e["_p"] = true
			var o := (e as Dictionary).duplicate(); o.erase("_p"); o["t"] = snappedf(_t(), 0.01)
			print("[mp7a] HEAL %s" % JSON.stringify(o))
		for k in dm.hp:
			if _changed("hp:" + str(k), snappedf(float(dm.hp[k]), 0.01)): print("[mp7a] HP %.2f %s %.2f" % [_t(), k, float(dm.hp[k])])
	for pid in Props._props:
		var pot = Props._props[pid].get_node_or_null("Potion") if Props._props[pid].has_meta("potion") else null
		if pot != null and _changed("cork:" + str(pid), pot.corked): print("[mp7a] CORK %.2f %s %s" % [_t(), pid, str(pot.corked)])

func _cli_report() -> void:
	if _watch.get("rocks", false):
		var ec = net.powers.earth
		for rid in ec.rocks:   # world-rocks-ok: reports EVERY rock by rid (mp7a.py picks its own by rid)
			var n = ec.rock_node(int(rid))
			if n == null: continue
			var p: Vector3 = (n as Node3D).global_position
			print("[mp7a] VIEW %.2f %s %d %s %.3f %.3f %.3f %.1f" % [_t(), me_name, int(rid), str(ec.rocks[rid].get("kind", "?")), p.x, p.y, p.z,
				rad_to_deg((n as Node3D).global_basis.orthonormalized().y.angle_to(Vector3.UP))])
	if _watch.get("webs", false):
		var pw = net.powers
		for id in pw.webs:
			if id == net.multiplayer.get_unique_id(): continue
			for h in (pw.webs[id] as Dictionary).keys():
				var a: Vector3 = pw._anchor_now(int(id), int(h))
				print("[mp7a] WEBV %.2f %s %s %d %.3f %.3f %.3f %s" % [_t(), me_name, str(net.names.get(id, "?")).to_lower(), int(h), a.x, a.y, a.z,
					JSON.stringify(pw.cars_webbed(id))])
	if _watch.get("potion", false):
		for pid in Props._props:
			var p = Props._props[pid]
			if not p.has_meta("potion"): continue
			var pot = p.get_node_or_null("Potion")
			if pot == null: continue
			var v := "%s %s" % [str(pot.corked), str(pot.cork_body != null and is_instance_valid(pot.cork_body))]
			if _changed("corkv:" + str(pid), v): print("[mp7a] CORKV %.2f %s %s %s" % [_t(), me_name, pid, v])
	if _watch.get("hp", false) and net.damage:
		for k in net.damage.view:
			if _changed("hpv:" + str(k), snappedf(float(net.damage.view[k]), 0.01)): print("[mp7a] HPV %.2f %s %s %.2f" % [_t(), me_name, k, float(net.damage.view[k])])

# ================================================================ commands
func _do(c: Dictionary):
	var op := str(c.get("op", ""))
	var pl = net.world.player if net.world else null
	match op:
		"mark":
			print("[mp7a] MARK %.2f %s %s" % [_t(), me_name, str(c.get("tag", ""))]); return {"ok": true}
		"ids":
			var o := {}
			for id in net.names: o[str(net.names[id]).to_lower()] = int(id)
			return {"ok": true, "ids": o, "me": net.multiplayer.get_unique_id()}
		"watch":
			for k in ["rocks", "webs", "potion", "hp"]: if c.has(k): _watch[k] = bool(c[k])
			if c.has("hz"): _hz = clampf(float(c.hz), 1.0, 60.0)
			return {"ok": true, "watch": _watch}
		# ---------------- server
		"rock":
			if not net.is_server: return {"ok": false, "error": "server only"}
			var ec = net.powers.earth
			var kind := str(c.get("kind", "disc"))
			var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(float(c.get("yaw", 0.0)))), _v(c.get("at")))
			var over := _overlaps(ec, kind, xf)
			var rid: int = ec.test_spawn(0, kind, xf, bool(c.get("free", true)))
			_mine_rocks.append(rid)
			for p in net.names.keys(): ec._rock_new.rpc_id(p, rid, kind, 0, xf, int(ec.rocks[rid].st))
			print("[mp7a] ROCK %.2f %d %s %s overlaps %s" % [_t(), rid, kind, ec.rock_state(rid), JSON.stringify(over)])
			return {"ok": true, "rid": rid, "state": ec.rock_state(rid), "overlaps": over}
		"clear":
			if not net.is_server: return {"ok": false}
			var ec = net.powers.earth
			for rid in _mine_rocks: if ec.rocks.has(rid): ec._end(int(rid), "test clear")
			_mine_rocks.clear()
			return {"ok": true}
		"hurt":                                                           # set a player's SERVER hp (regen waits REGEN_DELAY_S after it)
			if not net.is_server: return {"ok": false}
			var id := _id_of(str(c.get("name", "")))
			if id < 0: return {"ok": false, "error": "no such player"}
			var dm = net.damage; var key: String = dm.player_key(id); var v := float(c.get("hp", 10.0))
			if not is_finite(v) or v < 0.0 or v > dm.max_hp(key):          # (rp7a GUARD) potion7a set 60 of MAX_HP 20: every heal gave 0
				return {"ok": false, "error": "hp %s outside 0..max_hp %s" % [v, dm.max_hp(key)]}
			var cur := float(dm.hp.get(key, dm.max_hp(key)))
			dm.hp[key] = v; dm.view[key] = v; dm.regen_sent[key] = v; dm.last_hit[key] = dm._t
			dm._hp_down.rpc(key, v, maxf(cur - v, 0.0), "fall", 0)
			return {"ok": true, "key": key, "hp": v, "was": cur}
		# ---------------- (powers8d-1121, DK-8D-0) the remote-ball DESYNC probe: every peer reports its fire balls + water parcels with
		# a wall-clock stamp (mp/powers8dmp.py compares a lagged client's drawn ball to the SERVER's at equal wall time)
		"pballs":
			var fo := []
			for bid in net.powers.fire.balls:
				var b: Dictionary = net.powers.fire.balls[bid]
				fo.append({"k": int(bid), "pos": _a(b.pos), "vel": _a(b.vel), "held": b.has("held")})
			var wo := []
			for k in net.powers.water.parcels:
				var b: Dictionary = net.powers.water.parcels[k]
				wo.append({"k": int(k), "pos": _a(b.pos), "vel": _a(b.vel), "held": b.has("held")})
			var rtt := -1.0
			if not net.is_server and net.multiplayer.multiplayer_peer is ENetMultiplayerPeer:
				var sp = (net.multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(1)
				if sp: rtt = sp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0
			# (projsync-1122, DK-9) every remote projectile KIND, and the DRAWN look where one exists: ice balls, earth rocks
			# (a client's rock "pos" = the look it DRAWS; "data" = the last snapshot it got), and "look" for fire/water/ice when not headless
			var _w0 := Time.get_ticks_usec() / 1e6 - Time.get_unix_time_from_system()     # ticks clock → unix wall (frame-true stamps)
			var _w0e := Time.get_ticks_msec() / 1000.0 - Time.get_unix_time_from_system()  # earth's _now() is in ms ticks
			var io := []
			for k in net.powers.ice.ices:
				var b: Dictionary = net.powers.ice.ices[k]
				io.append({"k": int(k), "pos": _a(b.pos), "vel": _a(b.vel), "held": b.has("held")})
			var eo := []
			var ecs = net.powers.earth
			for rid in ecs.rocks:
				var r: Dictionary = ecs.rocks[rid]
				if r.has("world"): continue
				if net.is_server or not net.online():
					var bd = r.get("body")
					if not is_instance_valid(bd): continue
					var es := {"k": int(rid), "pos": _a((bd as Node3D).global_position), "vel": _a((bd as RigidBody3D).linear_velocity), "held": false}
					if _pw_prev > 0.0: es["w"] = _pw_prev - _w0                # (fix9a5) frame-true: the body stepped on the LAST physics tick
					eo.append(es)
				else:
					var lk = r.get("look")
					if not is_instance_valid(lk): continue
					var ee := {"k": int(rid), "pos": _a((lk as Node3D).global_position), "data": _a(r.pos), "vel": _a(r.vel), "held": false}
					if r.has("last_now"): ee["w"] = float(r.last_now) - _w0e
					eo.append(ee)
			for arr_k in [["fire", fo, net.powers.fire.balls], ["water", wo, net.powers.water.parcels], ["ice", io, net.powers.ice.ices]]:
				for e in arr_k[1]:
					var src: Dictionary = (arr_k[2] as Dictionary).get(int(e.k), {})
					if is_instance_valid(src.get("mi")): e["look"] = _a((src.mi as Node3D).global_position)
					if src.has("w_last"): e["w"] = float(src.w_last) - _w0   # FRAME-TRUE: when this pos was computed (unix wall)
					elif _pw_prev > 0.0: e["w"] = _pw_prev - _w0               # (fix9a5) the server's own ball: stepped on the LAST physics tick
			var lead := -1.0
			if not net.is_server: lead = BCatch.lead_s()
			return {"ok": true, "wall": Time.get_unix_time_from_system(), "fire": fo, "water": wo, "ice": io, "earth": eo, "rtt": rtt, "lead": lead,
				"phys_t": float(Engine.get_physics_frames()) / float(maxi(Engine.physics_ticks_per_second, 1)), "fps": Engine.get_frames_per_second()}
		"ispawn":                                                         # (projsync) server: an ice ball as if `name` threw it
			if not net.is_server: return {"ok": false, "error": "server only"}
			var iid: int = net.powers.ice._server_spawn(maxi(_id_of(str(c.get("name", ""))), 0), 0, _v(c.get("at")), _v(c.get("vel")), 1)
			return {"ok": true, "k": iid, "wall": Time.get_unix_time_from_system()}
		"rfling":                                                         # (projsync) server: a FREE rock at `at` flying at `vel` (a thrown boulder)
			if not net.is_server: return {"ok": false, "error": "server only"}
			var ec2 = net.powers.earth
			var kind2 := str(c.get("kind", "ball"))
			var xf2 := Transform3D(Basis(), _v(c.get("at")))
			var rid2: int = ec2.test_spawn(0, kind2, xf2, true)
			_mine_rocks.append(rid2)
			for p in net.names.keys(): ec2._rock_new.rpc_id(p, rid2, kind2, 0, xf2, int(ec2.rocks[rid2].st))
			var bd2: RigidBody3D = ec2.rocks[rid2].body
			bd2.linear_velocity = _v(c.get("vel")); bd2.angular_velocity = Vector3.ZERO
			if c.has("gravity"): bd2.gravity_scale = float(c.gravity)
			return {"ok": true, "k": rid2, "wall": Time.get_unix_time_from_system()}
		"fspawn":                                                         # server: a fireball as if `name` threw it (the accepted path)
			if not net.is_server: return {"ok": false, "error": "server only"}
			net.powers.fire._server_spawn(maxi(_id_of(str(c.get("name", ""))), 0), 0, _v(c.get("at")), _v(c.get("vel")), 1)
			return {"ok": true, "bid": int(net.powers.fire.balls.keys().back()), "wall": Time.get_unix_time_from_system()}
		"wspawn":                                                         # server: a water parcel as if `name` punched it
			if not net.is_server: return {"ok": false, "error": "server only"}
			var wc = net.powers.water; var own := maxi(_id_of(str(c.get("name", ""))), 0); var u := float(c.get("u", 1.0))
			wc.ledger.generate(own, u)
			var k: int = wc.ledger.pool_to_parcel(own, u)
			wc._launch(k, own, 0, _v(c.get("at")), _v(c.get("vel")), u, "shot")
			return {"ok": true, "k": k, "wall": Time.get_unix_time_from_system()}
		# ---------------- client
		"me":
			if pl == null: return {"ok": false}
			var head: Transform3D = pl.get_pose()["head"]
			var f := Rec.yaw_frame(head)
			return {"ok": true, "id": net.multiplayer.get_unique_id(), "pos": _a(pl.global_position), "head": _a(head.origin), "fwd": _a(f.fwd),
				"right": _a((f.fwd as Vector3).cross(Vector3.UP).normalized()), "floor": _num(_floor_under(pl.global_position + Vector3(0, 1.0, 0))),
				"yaw": snappedf(float(pl._yaw), 0.0001), "power": net.powers.mine()}
		"floor":
			return {"ok": true, "y": _num(_floor_under(_v(c.get("at"))))}
		"pick":
			net.powers.set_flight(false); net.powers.pick(str(c.get("power", "")))
			for i in 40:
				if net.powers.mine() == str(c.get("power", "")): break
				await get_tree().create_timer(0.1).timeout
			return {"ok": net.powers.mine() == str(c.get("power", "")), "mine": net.powers.mine()}
		"put":
			if pl == null: return {"ok": false}
			_place(pl, _v(c.get("at")), _v(c.get("face")) if c.has("face") else Vector3.INF)
			await get_tree().physics_frame
			return {"ok": true, "pos": _a(pl.global_position)}
		"hands":
			for k in ["left", "right"]:
				if not c.has(k): continue
				if c[k] == null: _hands_w.erase(k)
				else: _hands_w[k] = _v(c[k])
			if _hands_w.is_empty() and pl != null: pl.test_hands = {}
			return {"ok": true}
		"shift":                                                          # move the held test hands by d (world) over secs, linearly
			var d := _v(c.get("d")); var secs := maxf(float(c.get("secs", 1.0)), 0.02)
			var from := _hands_w.duplicate(); var t0 := Time.get_ticks_msec()
			while true:
				var k := clampf(float(Time.get_ticks_msec() - t0) / 1000.0 / secs, 0.0, 1.0)
				for h in from: _hands_w[h] = (from[h] as Vector3) + d * k
				if k >= 1.0: break
				await get_tree().physics_frame
			return {"ok": true}
		"grab":                                                           # the REAL client path: earth_casts.grab_at_palm → _hgrab_up
			var side := int(c.get("side", 1))
			var rid: int = net.powers.earth.grab_at_palm(side, _v(c.get("at")))
			return {"ok": rid >= 0, "rid": rid}
		"let":
			net.powers.earth.let_go(int(c.get("side", 1)), int(c.get("rid", -1)))
			return {"ok": true}
		"leave":                                                          # a player LEAVES (a clean disconnect, as quitting does)
			net.leave()
			await get_tree().create_timer(0.5).timeout
			print("[mp7a] LEFT %s" % me_name)
			get_tree().quit()
			return {"ok": true}
		"webcar":
			return await _webcar(pl, c)
		"city":                                                           # wait until the big city (+ its sky lanes) is built here
			var city = net.world.get_node_or_null("City") if net.world else null
			var big = city.get("big") if city else null
			var t_end := Time.get_ticks_msec() + int(float(c.get("secs", 240.0)) * 1000.0)
			while Time.get_ticks_msec() < t_end and not (big and big.built):
				await get_tree().create_timer(0.2).timeout
				big = city.get("big") if city else null
			return {"ok": big != null and big.built, "lanes": big != null and big.get("skylanes") != null}
		"flask_grab":
			return await _flask_grab(pl, str(c.get("prop", "relic_flask")), float(c.get("stand", 0.75)))
		"use":                                                            # the desktop "use" button (Mouse1) through player_flat's input
			if pl == null: return {"ok": false}
			pl._captured = true
			var ev := InputEventMouseButton.new(); ev.button_index = MOUSE_BUTTON_LEFT; ev.pressed = bool(c.get("pressed", true))
			pl._game_input(ev)
			var pot = pl._potion_of(pl._held) if pl._held else null
			return {"ok": true, "held": str(pl._held.prop_id) if pl._held else "", "corked": pot.corked if pot else null,
				"desk_drink": pot.desk_drink if pot else null}
		"potion":                                                         # the drinker's own potion state
			var p = Props._props.get(str(c.get("prop", "relic_flask")))
			var pot = p.get_node_or_null("Potion") if p else null
			if pot == null: return {"ok": false}
			var mouth: Vector3 = pot._mouth(pl) if pl else Vector3.INF
			return {"ok": true, "corked": pot.corked, "drinking": pot.drinking, "drunk_ml": snappedf(float(pot.drunk_l), 0.1),
				"healed_sent": snappedf(float(pot.healed_sent), 0.01), "neck_mouth_m": snappedf(pot.neck_top().distance_to(mouth), 0.001),
				"held": pl != null and pl._held == p, "owner": int(p.owner_peer)}
		"turn":                                                           # sweep my yaw by deg over secs (the head turns while drinking)
			if pl == null: return {"ok": false}
			var y0 := float(pl._yaw); var dd := deg_to_rad(float(c.get("deg", 20.0))); var secs := maxf(float(c.get("secs", 1.0)), 0.05)
			var t0 := Time.get_ticks_msec()
			while true:
				var k := clampf(float(Time.get_ticks_msec() - t0) / 1000.0 / secs, 0.0, 1.0)
				pl._yaw = y0 + dd * k; pl._apply_look()
				if k >= 1.0: break
				await get_tree().physics_frame
			return {"ok": true}
		"forge_heal":                                                     # a cheat: ask the server for a heal from a flask I'm NOT drinking
			net.damage._heal_up.rpc_id(1, str(c.get("prop", "relic_flask")), float(c.get("amt", 5.0)))
			return {"ok": true}
		"release":
			if pl and pl._held: pl.desktop_release(false)
			return {"ok": true}
	return {"ok": false, "error": "unknown op " + op}

func _id_of(name: String) -> int:
	for id in net.names: if str(net.names[id]).to_lower() == name.to_lower(): return int(id)
	return -1

func _place(pl, at: Vector3, face: Vector3) -> void:
	pl.global_position = at; pl.velocity = Vector3.ZERO                   # tp-guard: test (--nettest)
	if face != Vector3.INF:
		var f: Vector3 = face - at
		pl._yaw = atan2(-f.x, -f.z); pl._pitch = 0.0; pl._apply_look()

func _floor_under(from: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from - Vector3(0, 30.0, 0), Layers.WORLD)
	var ex: Array[RID] = []
	var space := get_viewport().world_3d.direct_space_state
	for i in 6:
		q.exclude = ex
		var r := space.intersect_ray(q)
		if r.is_empty(): return NAN
		if preload("res://scripts/prop_guard.gd")._player_part(r.collider): ex.append(r.rid); continue
		return (r.position as Vector3).y
	return NAN

## server: what WORLD scenery a rock of `kind` at xf would sit inside (lifted 3 cm so the floor it stands on doesn't count)
func _overlaps(ec, kind: String, xf: Transform3D) -> Array:
	var b: RigidBody3D = ec._make_body(kind)
	var out: Array = []
	for cs in b.get_children():
		if not (cs is CollisionShape3D): continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = (cs as CollisionShape3D).shape
		q.transform = Transform3D(xf.basis, xf.origin + Vector3(0, 0.03, 0)) * (cs as CollisionShape3D).transform
		q.collision_mask = Layers.WORLD
		for h in get_viewport().world_3d.direct_space_state.intersect_shape(q, 8):
			var o = h.get("collider")
			if o is Node and not preload("res://scripts/prop_guard.gd")._player_part(o): out.append(str((o as Node).name))
	b.free()
	return out

# ================================================================ WEB ONTO A MOVING CAR, the swinger's pose LATE (bp-net #3)
## Copied from power_test._online_flycar (the car pick + aim), with the LAG built in: I stand far ABOVE the pad (> RANGE +
## WEB_REACH_SLACK from the car, so the server's newest pose of me is out of reach), then in ONE frame I'm put beside the
## parked car and web it. That hop is > HEAD_BURST_M ⇒ the server's copy of my pose WAITS (net._head_ok holds it
## HEAD_ACCEPT_S) ⇒ powers._web_up sits in _reach_wait while my _web_prop_up("car:k") arrives — the exact race bp-net #3
## fixed (before: the link was dropped; others drew the web pinned in the air and cars_webbed() missed the car).
## Then I ride `ride_s` printing [cartruth] (my own anchor, every physics frame), let go, and say DONE.
func _webcar(pl, c: Dictionary) -> Dictionary:
	const Kit := preload("res://scripts/city_kit.gd")
	if pl == null: return {"ok": false, "error": "no player"}
	if net.powers.mine() != "web":
		net.powers.set_flight(false); net.powers.pick("web")
		for i in 30:
			if net.powers.mine() == "web": break
			await get_tree().create_timer(0.1).timeout
	if net.powers.mine() != "web": return {"ok": false, "error": "web not granted"}
	var city = net.world.get_node("City")
	var big = city.get("big")
	for i in 1800:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big")
	var sl = big.get("skylanes") if big else null
	if sl == null: return {"ok": false, "error": "no sky lanes here"}
	var k := -1
	for i in 600:                                                         # a car parked with 5–8 s of its dwell left
		for ci in sl.cars.size():
			var ph: Array = sl.phase_of(ci, Kit.now())
			if float(ph[1]) > sl.DWELL - 9.0 and float(ph[1]) < sl.DWELL - 6.0: k = ci; break
		if k >= 0: break
		await get_tree().create_timer(0.2).timeout
	if k < 0: return {"ok": false, "error": "no car parked within 2 min"}
	var pd: Dictionary = sl.pads[sl.parked_on(k, Kit.now())]
	var cx: Transform3D = sl.car_world(k)
	var stand: Vector3 = city.to_global(pd.top) + cx.basis.x.normalized() * minf(4.4, float(pd.r) - 0.6) + Vector3(0, 0.05, 0)
	var up := float(c.get("far_up", 90.0))
	_place(pl, stand + Vector3(0, up, 0), Vector3.INF)                    # FAR: straight up (open sky) — out of web reach of the car
	print("[webtest7a] FAR %.3f %.1f m above the pad" % [_t(), up])
	await get_tree().create_timer(float(c.get("far_s", 1.6))).timeout   # (the server takes the far hop: HEAD_ACCEPT_S 0.75 + slack)
	var far_at: Vector3 = pl.global_position
	# ---- ONE frame: put beside the car + web it (no await in between: no pose of "here" can reach the server first)
	_place(pl, stand, Vector3.INF)
	var aim: Vector3 = sl.car_world(k) * Vector3(0, float(sl.MODELS[sl.cars[k].model][2]) * 0.8, 0) - pl._cam.global_position
	var hit: Dictionary = pl.web_shoot(1, aim.normalized(), true)
	var w = pl._web.webs[1]
	var stuck: bool = w != null and w.body == sl.cars[k].body
	var stick_d := far_at.distance_to(w.anchor if w != null else stand)
	print("[webtest7a] CAR_WEB %.3f car %d %s stuck %s server-pose-gap %.1f m (out of reach > %.0f m)" % [_t(), k, sl.cars[k].model, str(stuck), stick_d,
		WebSling.RANGE + float(net.powers.get_script().get_script_constant_map().get("WEB_REACH_SLACK", 12.0))])
	var ride_ms := int(1000.0 * float(c.get("ride_s", 12.0)))
	var t_end := Time.get_ticks_msec() + ride_ms
	var held := true
	while Time.get_ticks_msec() < t_end:
		await get_tree().physics_frame
		var ww = pl._web.webs[1]
		if ww == null: held = false; break
		var a: Vector3 = ww.anchor
		print("[cartruth] %.4f %.3f %.3f %.3f" % [_t(), a.x, a.y, a.z])
	print("[webtest7a] CAR_RIDDEN %.3f held %s" % [_t(), str(held)])
	pl.web_release(1)
	return {"ok": true, "car": k, "stuck": stuck, "held": held, "gap_m": snappedf(stick_d, 0.1), "hit": not hit.is_empty(),
		"reach_m": WebSling.RANGE + float(net.powers.get_script().get_script_constant_map().get("WEB_REACH_SLACK", 12.0))}

# ================================================================ DESKTOP POTION: pick up the relic flask the desktop way
func _flask_grab(pl, pid: String, stand_m: float) -> Dictionary:
	if pl == null: return {"ok": false, "error": "no player"}
	var p = Props._props.get(pid)
	if p == null: return {"ok": false, "error": "no prop " + pid}
	var fp: Vector3 = (p as Node3D).global_position
	var rl = net.world.get_node_or_null("Relics")
	var away := Vector3(1, 0, 0)
	var tab = rl.get_script().get_script_constant_map().get("TABLE_AT") if rl != null and rl.get_script() != null else null
	if tab is Vector3 and rl is Node3D:
		var ta: Vector3 = (rl as Node3D).to_global(tab)
		away = Vector3(fp.x - ta.x, 0, fp.z - ta.z)
	away = away.normalized() if away.length() > 0.01 else Vector3(1, 0, 0)
	var spot := fp + away * stand_m
	var fy := _floor_under(Vector3(spot.x, fp.y + 1.0, spot.z))
	if is_nan(fy): return {"ok": false, "error": "no floor beside the flask"}
	_place(pl, Vector3(spot.x, fy + 0.05, spot.z), fp)
	await get_tree().create_timer(1.6).timeout                            # (the server takes the hop)
	var tries := 0
	while tries < 4:
		tries += 1
		var to: Vector3 = (p as Node3D).global_position - pl._cam.global_position
		pl._yaw = atan2(-to.x, -to.z); pl._pitch = atan2(to.y, Vector2(to.x, to.z).length()); pl._apply_look()
		await get_tree().physics_frame
		if pl._grab_looked_at() and pl._held == p: break
		await get_tree().create_timer(0.4).timeout
	var mine := false
	for i in 40:
		if int(p.owner_peer) == net.multiplayer.get_unique_id(): mine = true; break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.8).timeout
	return {"ok": pl._held == p and mine, "held": pl._held == p, "owner": int(p.owner_peer), "tries": tries,
		"flask": _a((p as Node3D).global_position), "head": _a(pl.get_pose()["head"].origin)}
