extends Node
## TESTS for THE WATER MINI TEMPLE in the REAL world (water9-1114, list: none; earthE6's earth_temple_test.gd, adapted) —
## harness watertemple.py runs `--nettest=watertemple` (offline, headless, the whole world built). The court on its own is
## unit/water_temple_unit; this one asks the BUILT WORLD:
##   ET1 the court is in the world at SITE, one station per data/temples/water.json move; ET1c its footprint never meets the
##       earth temple's (earthE6 SITE, not on this branch — both courts at MIN size + 2 m)
##   ET2 no world collider (other than the yard floor) sits inside any of its solids (6 mm, PropGuard's rule) — its site is clear
##   ET3 nothing of anyone else's stands inside its footprint: no collider, no visible mesh (centre inside, < 30 m), no grass
##   ET4 the walk in: a capsule (r 0.3, 1.6 m, lifted over a 25 cm step) swept from the big temple's platform edge → 3 m out
##       of the gate → the centre → every pad meets NOTHING, and a floor collider is under every 0.5 m of it
##   ET5 a REAL WALK: the desktop player, its own controller (W held, turned to face each target), walks from outside the gate
##       onto every pad in turn and arrives (≤ 0.45 m), never stuck (≥ 0.3 m/s made good)
##   ET6 a pad under the real player becomes ITS station's pad (pad_move); walking off clears it
const ET := preload("res://scripts/water_temple.gd")
const TOL := 0.006
var net
var T := {}
var info := []

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	if w.has_method("until_fully_built"): await w.until_fully_built(120.0)
	for i in 30: await get_tree().physics_frame
	var et: Node3D = w.get_node_or_null("WaterTemple")
	T["WT1 the water temple is in the world at SITE"] = et != null and et.global_position.distance_to(ET.SITE) < 0.01
	if et == null: _done(); return
	T["WT1b one station per water.json move (%d)" % (et.def.stations as Array).size()] = et.stations.size() == (et.def.stations as Array).size()
	var clear := true
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var corner := ET.site_xf_at(ET.SITE) * Vector3(sx * (ET.COURT_W * 0.5 + ET.WALL_T), 0, sz * (ET.COURT_D * 0.5 + ET.WALL_T))   # (statues9c) the water court's own size
			if ET.contains_at(ET.EARTH_SITE, corner, 2.0): clear = false
			var ec := ET.site_xf_at(ET.EARTH_SITE) * Vector3(sx * (ET.MIN_W * 0.5 + ET.WALL_T), 0, sz * (ET.MIN_D * 0.5 + ET.WALL_T))
			if ET.contains(ec, 2.0): clear = false
	T["WT1c the water court never meets the earth court's site (2 m)"] = clear and ET.SITE.distance_to(ET.EARTH_SITE) > 30.0
	var space := (w as Node3D).get_world_3d().direct_space_state
	var own := _own_rids(et)
	# ── ET2: its solids vs everything else ──
	var hits := []
	for cs in _all(et, "CollisionShape3D"):
		var sh: Shape3D = (cs as CollisionShape3D).shape
		if not (sh is BoxShape3D): continue
		var b := BoxShape3D.new(); b.size = ((sh as BoxShape3D).size - Vector3.ONE * 2.0 * TOL).max(Vector3.ONE * 0.002)
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = b; q.transform = (cs as Node3D).global_transform
		q.collide_with_areas = false; q.exclude = own
		for r in space.intersect_shape(q, 16):
			if _is_yard(r.collider): continue
			hits.append("%s×%s" % [cs.get_parent().name, _nm(r.collider)])
	T["WT2 no world collider inside any of its solids (6 mm)"] = hits.is_empty()
	if not hits.is_empty(): info.append("WT2 " + ", ".join(hits.slice(0, 8)))
	# ── ET3: nothing else inside the footprint ──
	var fb := BoxShape3D.new(); fb.size = Vector3(et.W + 2.0 * ET.WALL_T, 4.0, et.D + 2.0 * ET.WALL_T)
	var fq := PhysicsShapeQueryParameters3D.new(); fq.shape = fb; fq.transform = et.global_transform * Transform3D(Basis(), Vector3(0, 2.05, 0))
	fq.exclude = own; fq.collide_with_areas = false
	var inside := []
	for r in space.intersect_shape(fq, 32):
		if _is_yard(r.collider) or _is_player(r.collider, w): continue
		inside.append(_nm(r.collider))
	T["WT3 no other collider stands inside the footprint (floor to 4 m)"] = inside.is_empty()
	if not inside.is_empty(): info.append("WT3 colliders " + ", ".join(inside.slice(0, 8)))
	var vis := []
	for v in _all(w, "VisualInstance3D"):
		if et.is_ancestor_of(v) or v == et or not (v as Node3D).is_visible_in_tree(): continue
		if w.player and (w.player as Node).is_ancestor_of(v): continue
		var a: AABB = (v as VisualInstance3D).global_transform * (v as VisualInstance3D).get_aabb()
		if a.size.length() > 30.0 or a.size == Vector3.ZERO: continue
		if ET.contains(a.get_center(), 0.0) and a.get_center().y < 6.0: vis.append("%s@%s" % [v.name, a.get_center().snapped(Vector3.ONE * 0.1)])
	T["WT3b no one else's visible mesh inside the footprint"] = vis.is_empty()
	if not vis.is_empty(): info.append("WT3b " + ", ".join(vis.slice(0, 8)))
	var grass = w.get_node_or_null("Overgrowth")
	var gin := 0
	if grass is MultiMeshInstance3D and (grass as MultiMeshInstance3D).multimesh:
		var mm: MultiMesh = (grass as MultiMeshInstance3D).multimesh
		for i in mm.instance_count:
			if ET.contains((grass as Node3D).global_transform * mm.get_instance_transform(i).origin, 0.0): gin += 1
	T["WT3c the yard's grass stays out of the court (%d tufts inside)" % gin] = gin == 0
	# ── ET4: the walk-in path, swept ──
	var gate_out: Vector3 = et.to_global(Vector3(0, 0, et.D * 0.5 + 3.0))
	var dir_in: Vector3 = (TempleSite.local(gate_out) * Vector3(1, 0, 1)).normalized()   # (tmove9d-1127) from the temple centre
	var platform := TempleSite.AT + dir_in * 33.5                                       # just off the temple platform (ring 28 + 2.6 + 3)
	var centre: Vector3 = et.to_global(Vector3.ZERO)
	# (fb8b-cross DK-D8-49) a CENTREPIECE stands in the middle now: the walk goes gate → the front of it → ROUND it → each pad
	var hub: Vector3 = et.to_global(et.walk_to(Vector3.ZERO)[0])
	var legs := [[platform, gate_out, "platform→gate"], [gate_out, hub, "gate→centre"]]
	for st in et.stations:
		var r: Array = et.walk_to(st.pad)
		for i in r.size() - 1: legs.append([et.to_global(r[i]), et.to_global(r[i + 1]), "centre→" + str(st.move) + ("" if i == r.size() - 2 else "#%d" % i)])
	var blocked := []; var holes := []
	var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.6
	var ex := own.duplicate(); ex.append_array(_player_rids(w))
	for lg in legs:
		var a: Vector3 = lg[0]; var b: Vector3 = lg[1]
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.collide_with_areas = false
		q.transform = Transform3D(Basis(), Vector3(a.x, 0.25 + 0.8, a.z)); q.motion = Vector3(b.x - a.x, 0, b.z - a.z)
		q.exclude = ex
		var frac: PackedFloat32Array = space.cast_motion(q)
		# the court's OWN solids count too (a pad behind a plinth is a blocked path): a second cast with only the yard + player excluded
		var q2 := PhysicsShapeQueryParameters3D.new(); q2.shape = cap; q2.collide_with_areas = false
		q2.transform = q.transform; q2.motion = q.motion; q2.exclude = _player_rids(w)
		var frac2: PackedFloat32Array = space.cast_motion(q2)
		if frac.size() == 2 and frac[0] < 1.0 or frac2.size() == 2 and frac2[0] < 1.0:
			blocked.append("%s at %.0f%%" % [lg[2], 100.0 * minf(frac[0], frac2[0])])
		var ns := int(ceil(a.distance_to(b) / 0.5))
		for k in ns + 1:
			var p := a.lerp(b, float(k) / max(ns, 1))
			var rq := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 0.6, Layers.WORLD)
			if space.intersect_ray(rq).is_empty(): holes.append("%s@%s" % [lg[2], p.snapped(Vector3.ONE * 0.1)]); break
	T["WT4 the swept walk platform → gate → centre → all %d pads meets nothing" % et.stations.size()] = blocked.is_empty()
	if not blocked.is_empty(): info.append("WT4 " + ", ".join(blocked.slice(0, 8)))
	T["WT4b a floor collider under every 0.5 m of the walk"] = holes.is_empty()
	if not holes.is_empty(): info.append("WT4b " + ", ".join(holes.slice(0, 8)))
	# ── ET5/6: the real walk ──
	await _walk(w, et, gate_out)
	_done()

func _walk(w: Node3D, et: Node3D, gate_out: Vector3) -> void:
	var pl = w.player
	if pl == null or not (pl is Node3D):
		info.append("WT5 no local player (skipped)"); return
	Teleport.go(pl, gate_out + Vector3.UP * 0.1, et.global_position, "test")
	for i in 30: await get_tree().physics_frame
	var arrived := 0; var stuck := []; var practiced := 0; var wrong := []
	var key := InputEventKey.new(); key.keycode = KEY_W; key.physical_keycode = KEY_W
	var back := []                                                         # (fix9cmain) leave each pad the way you came (the statues keep off these walks)
	for st in et.stations:
		var target: Vector3 = et.to_global(st.pad)
		var ok := false
		var r: Array = et.walk_to(st.pad).map(func(q): return et.to_global(q))   # (fb8b-cross) round the centrepiece, like a visitor would
		var path: Array = back + r; back = r.slice(0, r.size() - 1); back.reverse()
		for leg in path:
			var t0 := Time.get_ticks_msec(); var last_p: Vector3 = (pl as Node3D).global_position; var last_t := t0
			key.pressed = true; Input.parse_input_event(key)
			while true:
				await get_tree().physics_frame
				var p: Vector3 = (pl as Node3D).global_position
				var to: Vector3 = (leg - p) * Vector3(1, 0, 1)
				if to.length() < (0.45 if leg == target else 0.8): ok = leg == target or ok; break
				pl.set("_yaw", atan2(-to.x, -to.z)); (pl as Node3D).rotation.y = atan2(-to.x, -to.z)   # face the leg's end (its own controller walks forward)
				var now := Time.get_ticks_msec()
				if now - last_t > 1500:
					if p.distance_to(last_p) < 0.45: stuck.append("%s@%s" % [st.move, p.snapped(Vector3.ONE * 0.1)]); break
					last_p = p; last_t = now
				if now - t0 > 30000: stuck.append("%s timeout" % st.move); break
			key.pressed = false; Input.parse_input_event(key)
			for i in 6: await get_tree().physics_frame
		if ok: arrived += 1
		for i in 12: await get_tree().physics_frame            # the temple polls pads every 0.1 s
		if et.pad_move == st.move: practiced += 1
		elif ok: wrong.append("%s→'%s'" % [st.move, et.pad_move])
	T["WT5 the real desktop player WALKS (own controller) onto every pad (%d/%d)" % [arrived, et.stations.size()]] = arrived == et.stations.size()
	if not stuck.is_empty(): info.append("WT5 stuck " + ", ".join(stuck.slice(0, 8)))
	T["WT6 standing on a pad makes it ITS station's pad (%d/%d)" % [practiced, et.stations.size()]] = practiced == et.stations.size()
	if not wrong.is_empty(): info.append("WT6 " + ", ".join(wrong.slice(0, 8)))
	Teleport.go(pl, gate_out + Vector3.UP * 0.1, et.global_position, "test")
	for i in 20: await get_tree().physics_frame
	T["WT6b walking off the pads clears it"] = et.pad_move == ""

func _done() -> void:
	for l in info: print("[watertemple] info ", l)
	for k in T: print("[watertemple] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[watertemple] DONE")
	get_tree().quit()

func _own_rids(et: Node) -> Array[RID]:
	var out: Array[RID] = []
	for b in _all(et, "CollisionObject3D"): out.append((b as CollisionObject3D).get_rid())
	return out

func _player_rids(w: Node) -> Array[RID]:
	var out: Array[RID] = []
	if w.player: for b in _all(w.player, "CollisionObject3D"): out.append((b as CollisionObject3D).get_rid())
	if w.player is CollisionObject3D: out.append((w.player as CollisionObject3D).get_rid())
	return out

func _is_player(c: Object, w: Node) -> bool:
	return w.player != null and c is Node and (c == w.player or (w.player as Node).is_ancestor_of(c))

## the yard's paving collider: the big flat cylinder at y −0.12 the court is built on
func _is_yard(c: Object) -> bool:
	if not (c is StaticBody3D): return false
	for k in (c as Node).get_children():
		if k is CollisionShape3D and (k as CollisionShape3D).shape is CylinderShape3D and ((k as CollisionShape3D).shape as CylinderShape3D).radius > 100.0: return true
	return false

func _nm(c: Object) -> String:
	if c is Node:
		var n := c as Node
		return "%s/%s" % [n.get_parent().name if n.get_parent() else "", n.name]
	return str(c)

func _all(n: Node, cls: String) -> Array:
	var out := []
	var st: Array = [n]
	while not st.is_empty():
		var x = st.pop_back()
		if x.is_class(cls): out.append(x)
		for c in x.get_children(): st.append(c)
	return out
