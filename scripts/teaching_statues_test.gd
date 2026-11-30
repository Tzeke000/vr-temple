extends Node
## TESTS for THE TEACHING STATUES in the REAL world (statues8d-1121, DK-8D-1) — harness statues.py runs `--nettest=statues`
## (offline, headless, the whole world built). The statues on their own = unit/teaching_statues_unit. This asks the BUILT WORLD:
##   TS1 (temple9-1123) every element temple carries its TeachingStatues row: exactly the moves NO court station teaches (each
##       move taught once — Zeke 22:14:34), none a station's move
##   TS2 the row's site is clear: no world collider (other than the yard floor / that temple's own court) inside any statue body
##       or plaque footprint, floor → 2 m (6 mm, PropGuard's rule)
##   TS3 a floor under every pedestal: a ray down from each statue's feet meets the ground within 0.25 m (no statue over a hole
##       or floating off a slope)
##   TS5 (temple9-1123, was int8dw "inside the gym") every temple's statues stand at the TEMPLE, never inside its gym
##   TS4 the walk-in lane stays open: a capsule (r 0.3) swept from 6 m out straight to each temple's gate meets no statue
const TS := preload("res://scripts/teaching_statues.gd")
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
	var space := w.get_world_3d().direct_space_state
	var rows := []
	for tn in ["EarthTemple", "WaterTemple", "FireTemple"]:
		var tp := w.get_node_or_null(tn) as Node3D
		var ts: Node3D = tp.get_node_or_null("TeachingStatues") if tp else null
		var st_moves: Array = (tp.stations as Array).map(func(x): return str(x.move)) if tp else []
		var ok: bool = ts != null and (ts.entries as Array).all(func(e): return not st_moves.has(str(e.move))) \
			and (ts.entries as Array).size() == (ts.move_table() as Array).size()
		T["TS1 %s has its teaching statues (%d)" % [tn, (ts.entries as Array).size() if ts else 0]] = ok
		if ts != null: rows.append([tn, tp, ts])
	var hits := []; var holes := []; var lane := []
	for row in rows:
		var tp: Node3D = row[1]; var ts: Node3D = row[2]
		var own: Array[RID] = []
		var gym = tp.get("gym")
		for b in _all(tp, "CollisionObject3D"):
			if gym is Node3D and (gym as Node3D).is_ancestor_of(b): continue   # (int8dw) the gym's solids are NOT the court's: they count
			own.append((b as CollisionObject3D).get_rid())
		var ingym := gym is Node3D and bool(ts.get("in_gym"))
		var none_in := true
		for e in ts.entries:
			for f in e.figs: if load("res://scripts/temple_gym.gd").contains_at(tp.SITE, (ts.global_transform * (f.xf as Transform3D)).origin, 0.0): none_in = false
		T["TS5 %s GUARD: the statues stand at the TEMPLE, never inside its gym (Zeke 22:14:34)" % row[0]] = not ingym and none_in
		for e in ts.entries:
			for f in e.figs:
				var xf: Transform3D = ts.global_transform * (f.xf as Transform3D)
				# the statue's own column + pedestal + the plaque in front of it, floor → 2 m
				var b := BoxShape3D.new(); b.size = Vector3(TS.PED_R * 2.0, 2.0, TS.PED_R * 2.0 + 0.5) - Vector3.ONE * 2.0 * TOL
				var q := PhysicsShapeQueryParameters3D.new(); q.shape = b
				q.transform = xf * Transform3D(Basis(), Vector3(0, 1.0 - TS.PED_H + 0.05, -0.2)); q.exclude = own; q.collide_with_areas = false
				for r in space.intersect_shape(q, 16):
					if _is_yard(r.collider) or _is_player(r.collider, w): continue
					hits.append("%s/%s×%s" % [row[0], e.move, _nm(r.collider)])
				var rq := PhysicsRayQueryParameters3D.create(xf.origin + Vector3.UP * 0.05, xf.origin + Vector3.DOWN * (TS.PED_H + 0.25))
				rq.exclude = own
				var hit := space.intersect_ray(rq)
				if hit.is_empty(): holes.append("%s/%s" % [row[0], e.move])
		# the walk in: 6 m out → the gate, a capsule of r 0.3 against the statues' own bodies only
		var gate: Vector3 = tp.global_transform * Vector3(0, 0, tp.D * 0.5 + 0.5)
		var outp: Vector3 = tp.global_transform * Vector3(0, 0, tp.D * 0.5 + 0.4 + 6.0 + 2.3 * 2.0)
		var sb := ts.get_node_or_null("StatueBodies") as CollisionObject3D
		if sb == null: continue
		var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.6
		for k in 41:
			var p := outp.lerp(gate, k / 40.0) + Vector3.UP * 1.05
			var cq := PhysicsShapeQueryParameters3D.new(); cq.shape = cap; cq.transform = Transform3D(Basis(), p); cq.collide_with_areas = false
			for r in space.intersect_shape(cq, 8):
				if r.collider == sb and not lane.has(row[0]): lane.append(row[0])
	T["TS2 no world collider inside any statue / its plaque (6 mm, floor → 2 m)"] = hits.is_empty()
	if not hits.is_empty(): info.append("TS2 " + ", ".join(hits.slice(0, 10)))
	T["TS3 a floor under every pedestal (≤ 0.25 m below)"] = holes.is_empty()
	if not holes.is_empty(): info.append("TS3 " + ", ".join(holes.slice(0, 10)))
	T["TS4 the walk-in lane to every temple gate is free of statues"] = lane.is_empty()
	if not lane.is_empty(): info.append("TS4 " + ", ".join(lane))
	_done()

func _done() -> void:
	for l in info: print("[statues] info ", l)
	for k in T: print("[statues] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[statues] DONE")
	get_tree().quit()

## (int8dw-1121) every statue figure's feet inside its gym's inner walls (1 m margin), gym-local
func _all_inside(ts: Node3D, gym: Node3D) -> bool:
	var TG = load("res://scripts/temple_gym.gd")
	for e in ts.entries:
		for f in e.figs:
			var o: Vector3 = gym.global_transform.affine_inverse() * (ts.global_transform * (f.xf as Transform3D).origin)
			if absf(o.x) > TG.GW * 0.5 - 1.0 or absf(o.z) > TG.GD * 0.5 - 1.0: return false
	return true

func _is_player(c: Object, w: Node) -> bool:
	return w.player != null and c is Node and (c == w.player or (w.player as Node).is_ancestor_of(c))
## the yard's paving collider: the big flat cylinder the courts are built on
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
