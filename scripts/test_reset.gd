extends RefCounted
## (fasttest2-1113, DK-82 part 2) WORLD RESET for the OFFLINE TEST BOT — Zeke 11-13: "run the game ONE time and do all the
## tests … you just need a RESET button in the middle so the game stays on and resets everything back to the way it was".
##
## TEST BUILDS ONLY: the bot's control socket (rig_iris.gd) answers world_reset_* only when the harness set the env
## IRIS_TEST_RESET=1 (run.sh) AND the game is offline (Net.online() false) AND it was started with --bot. No player build sets
## that env, and a live/online world refuses it (no player can ever trigger it).
##
##   world_reset_base   snapshot THIS state (right after boot, once the world is fully built + settled) as the clean baseline
##   world_reset        put the world back: hands empty, broken props whole, fire out, props on their baseline poses (velocity
##                      zero, frozen/asleep/mass/gravity as at baseline), liquids refilled, spleef/settings/day/time-scale/
##                      gravity back, nodes a suite added freed (props unregistered first), me back where I booted
##   world_reset_check  the COMPLETENESS CHECK: a fingerprint of the world now vs the baseline's → {ok, dirty:[…]}. Anything it
##                      can't make identical (within tolerance) is listed; the harness then throws this game away and boots a
##                      fresh one — so a dirty reset costs a boot, never a wrong test result.
##   world_fp           the fingerprint itself (debug / the proof)

const POS_TOL := 0.01        # m   a prop counts as "home" within 1 cm …
const ROT_TOL := 0.02        # rad … and ~1°
const VOL_TOL := 1e-4        # m³

var base := {}               ## the baseline (see snapshot)
var base_fp := {}

static func _plain(v) -> bool:                       # data with no Object inside (safe to deep-copy + compare)
	if v is Object: return false
	if v is Array:
		for x in v: if not _plain(x): return false
	elif v is Dictionary:
		for k in v: if not _plain(k) or not _plain(v[k]): return false
	return true

const SPLEEF_VARS := ["phase", "t_in", "joined", "alive", "outs", "side", "floors", "lobby", "readied", "ready_pads", "ready_t",
	"round_t", "hp", "tiles", "ring_done", "solo", "solo_tiles", "_fakes", "_out_t", "_tool_t", "mode"]

const SPLEEF_CLOCKS := ["t_in", "ready_t"]

static func _scene_parents(rig: Node) -> Array:
	var t := rig.get_tree()
	var o := [t.root, t.current_scene]
	if Net.world: o.append(Net.world)
	if rig.get_parent(): o.append(rig.get_parent())
	var u := []
	for n in o: if n and not u.has(n): u.append(n)
	return u

static func _gravity(rig: Node) -> Array:
	var sp := (rig as Node3D).get_world_3d().space
	return [PhysicsServer3D.area_get_param(sp, PhysicsServer3D.AREA_PARAM_GRAVITY),
		PhysicsServer3D.area_get_param(sp, PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR)]

static func _liquids(rig: Node) -> Dictionary:
	var o := {}
	for lq in rig.get_tree().get_nodes_in_group("liquid"):
		if is_instance_valid(lq) and lq.get("volume") != null: o[str(lq.get_path())] = float(lq.volume)
	return o

static func _settings() -> Dictionary:
	var o := {}
	var cf: ConfigFile = Settings._cfg
	for sec in cf.get_sections():
		for k in cf.get_section_keys(sec): o[sec + "/" + k] = cf.get_value(sec, k)
	return o

## the fingerprint: everything a suite can leave behind that the next suite could trip on
static func fingerprint(rig: Node) -> Dictionary:
	var props := {}
	for id in Props._props:
		var p = Props._props[id]
		if not is_instance_valid(p): props[id] = {"gone": true}; continue
		props[id] = {"xf": p.global_transform, "freeze": bool(p.freeze), "vis": bool(p.visible), "broken": bool(p.get_meta("broken", false)),
			"mass": float(p.mass), "gs": float(p.gravity_scale), "layer": int(p.collision_layer), "mask": int(p.collision_mask),
			"lv": p.linear_velocity.length(), "av": p.angular_velocity.length(), "meta": _metas(p), "sleep": bool(p.sleeping)}
	var kids := {}
	for n in _scene_parents(rig):
		var a := []
		for ch in n.get_children(): if not ch.is_queued_for_deletion(): a.append(ch.get_instance_id())
		kids[n.get_instance_id()] = a
	var fire := {}
	for k in Fire.E: fire[k] = int(Fire.E[k].state)
	var torches := {}
	for t in Fire.torches: torches[t] = bool(Fire.torches[t].lit)
	var sp := {}
	if Net.spleef: for v in SPLEEF_VARS: sp[v] = Net.spleef.get(v)
	var held := []
	for s in rig._held: if rig._held[s] != null: held.append(s)
	var dn = Net.world.daynight.phase if Net.world and Net.world.get("daynight") else null
	return {"props": props, "kids": kids, "fire": fire, "torches": torches, "igniters": Fire.igniters.size(), "broken": Breaks.broken.keys(),
		"liquids": _liquids(rig), "spleef": sp, "settings": _settings(), "held": held, "day": dn, "ts": Engine.time_scale,
		"grav": _gravity(rig), "pos": rig._pos, "follow": bool(rig.follow.active) if rig.follow else false}

static func _metas(p: Object) -> String:              # a prop's metas (names + plain values): a suite's pin/crack/test tag
	var o := []
	for m in p.get_meta_list():
		var v = p.get_meta(m)
		o.append(str(m) + ("=" + str(v) if (v is bool or v is int or v is float or v is String or v is StringName) else ""))
	o.sort()
	return ",".join(o)

## a vs b → the list of differences (empty = identical within tolerance)
static func diff(a: Dictionary, b: Dictionary) -> Array:
	var d := []
	for id in a.props:
		if not b.props.has(id): d.append("prop gone " + str(id)); continue
		var x: Dictionary = a.props[id]; var y: Dictionary = b.props[id]
		if x.has("gone") or y.has("gone"):
			if x.has("gone") != y.has("gone"): d.append("prop freed " + str(id))
			continue
		var xa: Transform3D = x.xf; var xb: Transform3D = y.xf
		if xa.origin.distance_to(xb.origin) > POS_TOL: d.append("prop moved %s (%.3f m)" % [id, xa.origin.distance_to(xb.origin)])
		elif xa.basis.get_rotation_quaternion().angle_to(xb.basis.get_rotation_quaternion()) > ROT_TOL:
			d.append("prop turned %s (%.1f°)" % [id, rad_to_deg(xa.basis.get_rotation_quaternion().angle_to(xb.basis.get_rotation_quaternion()))])
		for k in ["freeze", "vis", "broken", "layer", "mask", "meta"]: if x[k] != y[k]: d.append("prop %s %s %s→%s" % [id, k, x[k], y[k]])
		for k in ["mass", "gs"]: if absf(x[k] - y[k]) > 1e-4: d.append("prop %s %s %s→%s" % [id, k, x[k], y[k]])
		if y.lv > 0.05 and x.lv <= 0.05 or y.av > 0.1 and x.av <= 0.1: d.append("prop moving " + str(id))
	for id in b.props: if not a.props.has(id): d.append("new prop " + str(id))
	for n in a.kids:
		if not b.kids.has(n): continue
		var was: Array = a.kids[n]
		for c in b.kids[n]:
			if not was.has(c):
				var o = instance_from_id(c)
				d.append("new node " + (str(o.get_path()) if o is Node and o.is_inside_tree() else str(c)))
		for c in was: if not b.kids[n].has(c): d.append("node gone " + str(c))
	for k in a.fire: if b.fire.get(k, -1) != a.fire[k]: d.append("fire %s state %s→%s" % [k, a.fire[k], b.fire.get(k, -1)])
	for k in a.torches: if b.torches.get(k) != a.torches[k]: d.append("torch " + str(k))
	if a.igniters != b.igniters: d.append("igniters %d→%d" % [a.igniters, b.igniters])
	if a.broken != b.broken: d.append("broken %s" % [b.broken])
	for k in a.liquids: if absf(float(b.liquids.get(k, -1.0)) - float(a.liquids[k])) > VOL_TOL: d.append("liquid " + str(k))
	for k in b.liquids: if not a.liquids.has(k): d.append("new liquid " + str(k))
	for k in a.spleef:
		if k in SPLEEF_CLOCKS: continue                          # (the lobby clock ticks on its own)
		if str(a.spleef[k]) != str(b.spleef.get(k)): d.append("spleef " + k)
	for k in a.settings: if not b.settings.has(k) or str(b.settings[k]) != str(a.settings[k]): d.append("setting " + k)
	for k in b.settings: if not a.settings.has(k): d.append("new setting " + k)
	if not b.held.is_empty(): d.append("holding %s" % [b.held])
	if a.day != null and (b.day == null or absf(float(a.day) - float(b.day)) > 1e-3): d.append("day phase")
	if absf(a.ts - b.ts) > 1e-6: d.append("time_scale %s" % b.ts)
	if str(a.grav) != str(b.grav): d.append("gravity %s" % [b.grav])
	if (a.pos as Vector3).distance_to(b.pos) > 0.05: d.append("bot not at its boot spot")
	if b.follow: d.append("bot following")
	return d

func snapshot(rig: Node) -> Dictionary:
	var props := {}
	for id in Props._props:
		var p = Props._props[id]
		if is_instance_valid(p): props[id] = {"xf": p.global_transform, "freeze": p.freeze, "sleep": p.sleeping, "mass": p.mass,
			"gs": p.gravity_scale, "layer": p.collision_layer, "mask": p.collision_mask, "vis": p.visible,
			"metas": Array(p.get_meta_list()).map(func(m): return [m, p.get_meta(m)])}
	var sp := {}
	if Net.spleef: for v in SPLEEF_VARS:
		var x = Net.spleef.get(v)
		if _plain(x): sp[v] = x.duplicate(true) if (x is Array or x is Dictionary) else x
	base = {"props": props, "spleef": sp, "settings": _settings(), "pos": rig._pos, "ts": Engine.time_scale, "grav": _gravity(rig),
		"day": Net.world.daynight.phase if Net.world and Net.world.get("daynight") else null}
	base_fp = fingerprint(rig)
	return {"ok": true, "props": props.size(), "settings": base.settings.size()}

## put everything back (synchronous; the harness lets physics settle a few frames, then asks world_reset_check)
func reset(rig: Node) -> Dictionary:
	if base.is_empty(): return {"ok": false, "error": "no world_reset_base"}
	var did := {}
	# 1) my hands empty, not following, back at my boot spot
	for s in ["L", "R", "U", "D"]:
		if rig._held[s] != null: rig._handle({"cmd": "release", "side": s})
		rig._hands[s] = null
	if rig.follow and rig.follow.active: rig.follow.stop("reset")
	rig._pos = base.pos; rig._target = base.pos   # tp-guard: test (offline world reset)
	# 2) fire out + torches lit (fire.gd's own test reset), broken props whole again (breaks.gd's respawn)
	Fire.test_op({"op": "reset"})
	for id in Breaks.broken.keys(): Breaks._respawn(id)
	for id in Props._props:
		var p = Props._props[id]
		if is_instance_valid(p) and p.get_meta("broken", false): Breaks._respawn(id); did["respawned"] = did.get("respawned", 0) + 1
	# 3) nodes a suite added (test props, shards, slabs, snowballs …) — freed; a new prop leaves the registry first
	var bk: Dictionary = base_fp.kids
	for n in _scene_parents(rig):
		if not bk.has(n.get_instance_id()): continue
		var was: Array = bk[n.get_instance_id()]
		for ch in n.get_children():
			if ch.is_queued_for_deletion() or was.has(ch.get_instance_id()): continue
			for p in ([ch] + ch.find_children("*", "", true, false)):
				if p.get("prop_id") != null and Props._props.get(p.prop_id) == p: Props.unregister(p.prop_id)
			ch.queue_free(); did["freed"] = did.get("freed", 0) + 1
			if not did.has("names"): did["names"] = []
			did["names"].append(str(ch.get_path()))
	for id in Props._props.keys():                   # a new prop parented somewhere deeper
		if base.props.has(id): continue
		var p = Props._props[id]
		Props.unregister(id)
		if is_instance_valid(p): p.queue_free()
		did["freed"] = did.get("freed", 0) + 1
	# 4) every prop a suite TOUCHED back on its baseline pose, still, frozen/asleep/mass/gravity/metas as then. An untouched prop
	#    is left alone: rewriting a sleeping prop's pose wakes it and a rack arrow re-settles 1–5° (measured 11-13) — and a
	#    restored one is re-pinned asleep at its pose for the next physics frames (see _pin)
	var moved := []
	for id in base.props:
		var p = Props._props.get(id)
		if p == null or not is_instance_valid(p): continue
		var b: Dictionary = base.props[id]
		if not _touched(p, b): continue
		if p.has_method("net_reset"): p.net_reset(b.xf)
		p.global_transform = b.xf; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		p.freeze = b.freeze; p.mass = b.mass; p.gravity_scale = b.gs; p.collision_layer = b.layer; p.collision_mask = b.mask
		p.visible = b.vis; p.sleeping = b.sleep
		var keep := {}
		for mv in b.metas: keep[mv[0]] = true; p.set_meta(mv[0], mv[1])       # a suite's pin / crack / test tag goes
		for m in p.get_meta_list(): if not keep.has(m): p.remove_meta(m)
		Impacts.forget(str(id)); moved.append(id)
	did["restored"] = moved.size()
	if not moved.is_empty(): _pin(rig, moved)
	for lq in rig.get_tree().get_nodes_in_group("liquid"):
		if is_instance_valid(lq) and lq.has_meta("home_v"): lq.volume = lq.get_meta("home_v"); lq.color = lq.get_meta("home_c")
	# 5) spleef round state, settings, day, time scale, gravity
	if Net.spleef: for v in base.spleef:
		var x = base.spleef[v]
		Net.spleef.set(v, x.duplicate(true) if (x is Array or x is Dictionary) else x)
	var now := _settings(); var bs: Dictionary = base.settings
	for sk in bs:
		if not now.has(sk) or str(now[sk]) != str(bs[sk]):
			var a: PackedStringArray = sk.split("/", true, 1); Settings.set_value(a[0], a[1], bs[sk])
	for sk in now:
		if not bs.has(sk):
			var a: PackedStringArray = sk.split("/", true, 1); Settings._cfg.erase_section_key(a[0], a[1])
	# (Settings._overridden is NOT cleared: the bot boots with overrides (profile/avatar) and set_value already drops the ones it sets)
	if base.day != null and Net.world and Net.world.get("daynight"): Net.world.daynight.set_phase(float(base.day))
	Engine.time_scale = base.ts
	var sp := (rig as Node3D).get_world_3d().space
	PhysicsServer3D.area_set_param(sp, PhysicsServer3D.AREA_PARAM_GRAVITY, base.grav[0])
	PhysicsServer3D.area_set_param(sp, PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR, base.grav[1])
	return {"ok": true, "did": did}

## did a suite change this prop (pose beyond tolerance, moving, or any restored attribute)?
func _touched(p, b: Dictionary) -> bool:
	var xf: Transform3D = b.xf
	if p.global_position.distance_to(xf.origin) > POS_TOL * 0.2: return true
	if p.global_transform.basis.get_rotation_quaternion().angle_to(xf.basis.get_rotation_quaternion()) > ROT_TOL * 0.2: return true
	if p.linear_velocity.length() > 0.01 or p.angular_velocity.length() > 0.02: return true
	if p.freeze != b.freeze or p.visible != b.vis or p.collision_layer != b.layer or p.collision_mask != b.mask: return true
	if absf(p.mass - b.mass) > 1e-5 or absf(p.gravity_scale - b.gs) > 1e-5 or p.sleeping != b.sleep: return true
	if p.get_meta_list().size() != b.metas.size(): return true
	for mv in b.metas: if not p.has_meta(mv[0]) or str(p.get_meta(mv[0])) != str(mv[1]): return true
	return false

## the restored props stay on their baseline pose, asleep as they were, through the next physics frames (Jolt wakes a body
## whose transform was written; left alone a rack item slides to a new rest a few degrees off)
func _pin(rig: Node, ids: Array) -> void:
	for i in 4:
		await rig.get_tree().physics_frame
		for id in ids:
			var p = Props._props.get(id)
			if p == null or not is_instance_valid(p) or not base.props.has(id): continue
			var b: Dictionary = base.props[id]
			p.global_transform = b.xf; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			if b.sleep: p.sleeping = true

func check(rig: Node) -> Dictionary:
	if base_fp.is_empty(): return {"ok": false, "dirty": ["no world_reset_base"]}
	var d := diff(base_fp, fingerprint(rig))
	return {"ok": d.is_empty(), "dirty": d.slice(0, 40), "n_dirty": d.size()}
