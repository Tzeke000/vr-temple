extends Node
## TESTS for THE TEMPLE GYMS in the REAL world (temples8d-1121, list: DK-8D-3) — harness templegym.py runs `--nettest=templegym`
## (offline, headless, the whole world built). Asks the BUILT WORLD, per gym (fire / water / earth):
##   TG1 every element temple has its gym at TempleGym.xf_at(SITE); the court's back wall never reaches the gym (COURT_HALF);
##       TempleGym.SITES = the temples' SITEs (world.gd's grass filter uses them)
##   TG2 no world collider (other than the yard floor + its own court) sits inside any gym solid (6 mm, PropGuard's rule);
##       the gym's solids never cut into its own court's
##   TG3 nothing of anyone else's stands inside the footprint: no collider, no visible mesh, no grass
##   TG4 the RESERVED spots (master dais, 2 NPC spots, teaching row) hold nothing solid — free for the statues + NPCs
##   TG5 KNIFE-EDGE / OVERLAP GUARD (class: no object may spawn overlapping or rest on an edge, Zeke 11-12): every earth stock
##       spot's rock fits clear of the gym's solids and its whole footprint stands on ONE flat floor; every pool's curb ring
##       stands fully on its level; every torch is mounted ON a wall (stone within 0.2 m behind it)
##   TG6 the bars: ≥ 12, each a climbable (XR Tools script + Layers.CLIMBABLE) with room to HANG under it (a body-sized capsule)
##   TG17 (swing9) every bar is a swing bar (bar_axis/bar_half/bar_r, group swing_bar) with a free swing arc
##   TG7 every level is REACHABLE by jumps the flat player clears (rise ≤ STEP + 5 cm per hop) and has head room on top
##   TG8 targets: ≥ 13 per gym, each SOLID (one static WORLD disc collider = the drawn bullseye, solid9-1123 — was 'no collider'), never a prop; a projectile flying THROUGH each counts one hit (swept: a fast ball
##       sampled before + after still counts), one sitting on it never double-counts
##   TG9 the STOCK — fire: every torch + the great flame are fire SOURCES (in Fire.flame_points; a palm aimed at one 1.2 m away
##       draws faster); water: ≥ 5 pools on ≥ 3 levels, each an open water surface (Water.surface_at); earth: ≥ 12 stock spots
##       RISE a rock, and a rock knocked off its spot is REPLACED (a new one rises)
##   TG9h (solid9-1123) every flame of the fire gym (torches + the great flame's column) is a Hazards volume — bodies never park in it
##   TG10 the swept walk: court side → the lane → an entrance → the dais meets nothing, a floor under every 0.5 m
const TG := preload("res://scripts/temple_gym.gd")
const PT := preload("res://scripts/power_temple.gd")
const FireBend := preload("res://scripts/fire_bend.gd")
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
	var temples := {"fire": w.get_node_or_null("FireTemple"), "water": w.get_node_or_null("WaterTemple"), "earth": w.get_node_or_null("EarthTemple")}
	var sites_ok := true
	for el in temples:
		var tp: Node3D = temples[el]
		if tp == null: T["TG1 %s temple in the world" % el] = false; continue
		var g: Node3D = tp.get("gym")
		T["TG1 %s: the gym is there at xf_at(SITE)" % el] = g != null and g.global_transform.origin.distance_to(TG.xf_at(tp.SITE).origin) < 0.01
		if g == null: continue
		var half: float = float(tp.D) * 0.5 + PT.WALL_T
		T["TG1b %s: the court's back wall (%.2f m) stays inside COURT_HALF (%.1f)" % [el, half, TG.COURT_HALF]] = half <= TG.COURT_HALF
		if not TG.SITES.has(tp.SITE): sites_ok = false
		await _gym(el, tp, g, w, space)
	T["TG1c TempleGym.SITES = the three temples' SITEs (the grass filter)"] = sites_ok
	_done()

var w_ref: Node = null
func _gym(el: String, tp: Node3D, g: Node3D, w: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	w_ref = w
	var own := _rids(g)
	var court_own := _rids(tp)
	# ── TG2: its solids vs the world (the court's too) ──
	var hits := []
	for cs in _all(g, "CollisionShape3D"):
		var sh: Shape3D = (cs as CollisionShape3D).shape
		var q := PhysicsShapeQueryParameters3D.new(); q.collide_with_areas = false
		if sh is BoxShape3D:
			var b := BoxShape3D.new(); b.size = ((sh as BoxShape3D).size - Vector3.ONE * 2.0 * TOL).max(Vector3.ONE * 0.002); q.shape = b
		elif sh is CylinderShape3D:
			var c := CylinderShape3D.new(); c.radius = maxf((sh as CylinderShape3D).radius - TOL, 0.002); c.height = maxf((sh as CylinderShape3D).height - 2.0 * TOL, 0.002); q.shape = c
		else: continue
		q.transform = (cs as Node3D).global_transform; q.exclude = own
		for r in space.intersect_shape(q, 16):
			if _is_yard(r.collider) or _is_rock(r.collider): continue
			hits.append("%s×%s" % [cs.get_parent().name, _nm(r.collider)])
	T["TG2 %s: no world collider (nor its court's) inside any gym solid (6 mm)" % el] = hits.is_empty()
	if not hits.is_empty(): info.append("TG2 %s %s" % [el, ", ".join(hits.slice(0, 10))])
	# ── TG3: nothing else in the footprint ──
	var fb := BoxShape3D.new(); fb.size = Vector3(TG.GW + 2.0 * TG.WT, TG.WALL_H, TG.GD + 2.0 * TG.WT)
	var fq := PhysicsShapeQueryParameters3D.new(); fq.shape = fb; fq.transform = g.global_transform * Transform3D(Basis(), Vector3(0, TG.WALL_H * 0.5 + 0.05, 0))
	fq.exclude = own; fq.collide_with_areas = false
	var inside := []
	for r in space.intersect_shape(fq, 64):
		if _is_yard(r.collider) or _is_player(r.collider, w) or _is_rock(r.collider) or _is_statue(r.collider, tp): continue   # statues: TG11
		inside.append(_nm(r.collider))
	T["TG3 %s: no other collider inside the gym's footprint" % el] = inside.is_empty()
	if not inside.is_empty(): info.append("TG3 %s colliders %s" % [el, ", ".join(inside.slice(0, 10))])
	var vis := []
	for v in _all(w, "VisualInstance3D"):
		if g.is_ancestor_of(v) or not (v as Node3D).is_visible_in_tree(): continue
		if w.player and (w.player as Node).is_ancestor_of(v): continue
		if _rock_node(v) or _is_statue(v, tp): continue   # (int8dw) the teaching statues belong in the gym — TG11 checks WHERE
		var a: AABB = (v as VisualInstance3D).global_transform * (v as VisualInstance3D).get_aabb()
		if a.size.length() > 40.0 or a.size == Vector3.ZERO: continue
		if TG.contains_at(tp.SITE, a.get_center(), 0.0) and a.get_center().y < TG.WALL_H + 2.0: vis.append("%s@%s" % [v.name, a.get_center().snapped(Vector3.ONE * 0.1)])
	T["TG3b %s: no one else's visible mesh inside the gym" % el] = vis.is_empty()
	if not vis.is_empty(): info.append("TG3b %s %s" % [el, ", ".join(vis.slice(0, 10))])
	var grass = w.get_node_or_null("Overgrowth")
	var gin := 0
	if grass is MultiMeshInstance3D and (grass as MultiMeshInstance3D).multimesh:
		var mm: MultiMesh = (grass as MultiMeshInstance3D).multimesh
		for i in mm.instance_count:
			if TG.contains_at(tp.SITE, (grass as Node3D).global_transform * mm.get_instance_transform(i).origin, 0.0): gin += 1
	T["TG3c %s: no grass inside the gym (%d tufts)" % [el, gin]] = gin == 0
	# ── TG4: the reserved spots ──
	var res_bad := []
	var rbs: Array = TG.reserved_boxes()
	for ri in rbs.size():
		var rb: Array = rbs[ri]
		var teach_band: bool = ri >= 1 + TG.NPC_SPOTS.size()     # (int8dw) the teaching rows are FOR the statues; dais + NPC spots stay empty
		var bb := BoxShape3D.new(); bb.size = rb[0]
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = bb; q.transform = g.global_transform * Transform3D(Basis(), (rb[1] as Vector3) + Vector3(0, 0.03, 0))
		q.collide_with_areas = false; q.exclude = _player_rids(w)
		for r in space.intersect_shape(q, 8):
			if _is_yard(r.collider) or _nm(r.collider).ends_with("GymFloor/StaticBody3D") or _is_floor(r.collider, g): continue
			if teach_band and _is_statue(r.collider, tp): continue
			if (r.collider as Object).has_meta("npc"): continue          # (npc9d-1126) the NPC spots are FOR the NPCs (npc.gd)
			res_bad.append("%s in %s" % [_nm(r.collider), (rb[1] as Vector3).snapped(Vector3.ONE * 0.1)])
	T["TG4 %s: the master dais, both NPC spots + the teaching row hold nothing solid" % el] = res_bad.is_empty()
	if not res_bad.is_empty(): info.append("TG4 %s %s" % [el, ", ".join(res_bad.slice(0, 8))])
	# ── TG5: knife edges + overlaps (class guard) ──
	var edge := []
	var rocks_l: Array = TG.layout_rocks() if el == "earth" else []
	for r in rocks_l:
		var at: Vector3 = g.to_global(r[0] as Vector3)
		var kind := str(r[1])
		var E := preload("res://scripts/earth_power.gd")
		var hh: float = E.half_h(kind)
		var sh: Shape3D = preload("res://scripts/earth_casts.gd")._shape(kind)
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = sh; q.collide_with_areas = false
		q.transform = Transform3D(Basis(Vector3.UP, float(r[2]) + g.global_rotation.y), at + Vector3(0, hh + 0.02, 0)); q.exclude = _player_rids(w)
		for x in space.intersect_shape(q, 8):
			if _is_rock(x.collider): continue
			edge.append("%s@%s overlaps %s" % [kind, (r[0] as Vector3).snapped(Vector3.ONE * 0.1), _nm(x.collider)])
		var hr: float = E.horiz_r(kind)
		for k in 8:
			var a := TAU * k / 8.0
			var p := at + Vector3(cos(a), 0, sin(a)) * hr * 0.95
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 0.5, Layers.WORLD))
			if hit.is_empty() or absf(float(hit.position.y) - at.y) > 0.02: edge.append("%s@%s off its floor at %d" % [kind, (r[0] as Vector3).snapped(Vector3.ONE * 0.1), k]); break
	if el == "water":
		for pl in TG.layout_pools():
			var at: Vector3 = g.to_global(pl[0] as Vector3); var rr: float = float(pl[1]) + TG.POOL_CURB_W
			for k in 12:
				var a := TAU * k / 12.0
				var p := at + Vector3(cos(a), 0, sin(a)) * (rr + 0.02)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.12, p + Vector3.DOWN * 0.5, Layers.WORLD))
				if hit.is_empty() or absf(float(hit.position.y) - at.y) > 0.02: edge.append("pool@%s curb off its level" % (pl[0] as Vector3).snapped(Vector3.ONE * 0.1)); break
	if el == "fire":
		for tn in g.torches:
			var n := (tn as Node3D).global_basis.z.normalized()
			var p := (tn as Node3D).global_position
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + n * 0.05, p - n * 0.25, Layers.WORLD))
			if hit.is_empty(): edge.append("%s not on a wall" % tn.name)
	T["TG5 %s: every stock piece sits clear + flat (no overlap, no knife edge) and every torch is on a wall" % el] = edge.is_empty()
	if not edge.is_empty(): info.append("TG5 %s %s" % [el, ", ".join(edge.slice(0, 8))])
	# ── TG6: the bars ──
	var bad_bars := []
	for b in g.bars:
		if not (b is StaticBody3D) or (b as Object).get_script() == null or ((b as StaticBody3D).collision_layer & Layers.CLIMBABLE) == 0: bad_bars.append("%s not climbable" % b.name); continue
		var cap := CapsuleShape3D.new(); cap.radius = 0.22; cap.height = 1.3
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.collide_with_areas = false
		q.transform = Transform3D(Basis(), (b as Node3D).global_position + Vector3(0, -0.35 - 0.65, 0)); q.exclude = _player_rids(w)
		for x in space.intersect_shape(q, 4):
			if _is_rock(x.collider): continue
			bad_bars.append("%s: no room to hang (%s)" % [b.name, _nm(x.collider)]); break
	T["TG6 %s: %d bars, each climbable with room to hang" % [el, g.bars.size()]] = g.bars.size() >= 12 and bad_bars.is_empty()
	if not bad_bars.is_empty(): info.append("TG6 %s %s" % [el, ", ".join(bad_bars.slice(0, 8))])
	# ── TG17 (swing9-1123, DK-9-T): every bar is a SWING BAR (the pendulum reads its axis/half/radius) and a body hanging from it at
	# a straight arm can SWING: the eye ≈ 0.5 m under the bar (ClimbPhys ARM_LEN − SHOULDER_DOWN: the head between the arms), feet
	# 1.62 m under the eye clear the floor by ≥ 0.3 m (legs swing through the bottom), and the body's arc ±60° about the bar (a 0.25 m
	# ball at the eye AND at the hips 1.0 m down) meets nothing solid. Fails before swing9: no bar carried bar_axis.
	var swing_bad := []
	var eye_r: float = ClimbPhys.ARM_LEN - ClimbPhys.SHOULDER_DOWN
	for b in g.bars:
		var bn := b as Node3D
		if not bn.has_meta("bar_axis") or not bn.is_in_group("swing_bar"): swing_bad.append("%s untagged" % bn.name); continue
		var ax: Vector3 = (bn.global_basis * (bn.get_meta("bar_axis") as Vector3)).normalized()
		var f := ax.cross(Vector3.UP).normalized()
		var hit_floor := space.intersect_ray(PhysicsRayQueryParameters3D.create(bn.global_position + Vector3.DOWN * 0.1, bn.global_position + Vector3.DOWN * 12.0, Layers.WORLD))
		var floor_y: float = float(hit_floor.position.y) if not hit_floor.is_empty() else -INF
		var feet_y: float = bn.global_position.y - eye_r - 1.62
		if feet_y - floor_y < 0.3: swing_bad.append("%s feet %.2f m over the floor" % [bn.name, feet_y - floor_y])
		var ball := SphereShape3D.new(); ball.radius = 0.25
		for pt in [[-60.0, eye_r], [-30.0, eye_r], [0.0, eye_r], [30.0, eye_r], [60.0, eye_r], [-60.0, 1.0], [-30.0, 1.0], [30.0, 1.0], [60.0, 1.0]]:
			var deg: float = pt[0]; var rr: float = pt[1]
			var th := deg_to_rad(deg)
			var at: Vector3 = bn.global_position + f * sin(th) * rr + Vector3.DOWN * cos(th) * rr
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = ball; q.collide_with_areas = false
			q.transform = Transform3D(Basis(), at); q.exclude = _player_rids(w) + [bn.get_rid()]
			var arc_hits := space.intersect_shape(q, 4)
			for x in arc_hits:
				if _is_rock(x.collider): continue
				swing_bad.append("%s arc %d°: %s" % [bn.name, int(deg), _nm(x.collider)]); break
	T["TG17 %s: every bar is a swing bar with a free swing arc (feet clear the floor, ±60° clear)" % el] = swing_bad.is_empty()
	if not swing_bad.is_empty(): info.append("TG17 %s %s" % [el, ", ".join(swing_bad.slice(0, 8))])
	# ── TG7: every level reachable by jumps ──
	var route_bad := []
	for sx: float in [-1.0, 1.0]:
		var xs: float = sx * (TG.GW * 0.5 - TG.SIDE_D * 0.5)
		var pts := [Vector3(xs, 0, 15.5), Vector3(xs, 0, 13.0), Vector3(xs, 0, 10.5), Vector3(xs, 0, 5.0), Vector3(xs, 0, TG.SIDE_Z[0] + 1.0), Vector3(xs, 0, -15.0)]
		var last := -1.0
		for pt in pts:
			var p: Vector3 = g.to_global(pt)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 9.0, p + Vector3.DOWN * 0.3, Layers.WORLD))
			if hit.is_empty(): route_bad.append("no top at %s" % pt); break
			var top: float = float(hit.position.y) - g.global_position.y
			if last >= 0.0 and top - last > TG.STEP + 0.05: route_bad.append("rise %.2f at %s" % [top - last, pt])
			var cap := CapsuleShape3D.new(); cap.radius = 0.25; cap.height = 1.7
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.collide_with_areas = false
			q.transform = Transform3D(Basis(), hit.position + Vector3(0, 0.9, 0)); q.exclude = _player_rids(w)
			for x in space.intersect_shape(q, 4):
				if _is_rock(x.collider): continue
				route_bad.append("no head room at %s (%s)" % [pt, _nm(x.collider)]); break
			last = top
		if last < TG.UPPER_TOP - 0.05: route_bad.append("route %+.0f ends at %.2f, not the upper deck" % [sx, last])
	T["TG7 %s: floor → steps → side deck → upper deck, every hop ≤ %.2f m with head room" % [el, TG.STEP + 0.05]] = route_bad.is_empty()
	if not route_bad.is_empty(): info.append("TG7 %s %s" % [el, ", ".join(route_bad.slice(0, 8))])
	# ── TG8: targets (temple9-1123, DK-9-S: SOLID, thrown + touching only, break + respawn, three sizes) ──
	var tbad := []
	var radii := {}
	for tg in g.targets:
		radii[snappedf(float(tg.r), 0.01)] = true
		var cs: CollisionShape3D = tg.shape
		if cs == null or not (cs.shape is CylinderShape3D) or cs.disabled: tbad.append("%s has no live disc collider" % tg.node.name); continue
		var cy: CylinderShape3D = cs.shape
		if absf(cy.radius - float(tg.r)) > 0.005 or absf(cy.height - TG.T_THICK) > 0.005: tbad.append("%s collider r %.2f ≠ its look r %.2f" % [tg.node.name, cy.radius, tg.r])
		var co := cs.get_parent() as CollisionObject3D
		if co == null or (co.collision_layer & Layers.WORLD) == 0: tbad.append("%s collider not on WORLD" % tg.node.name)
		var face_w: Vector3 = (tg.node as Node3D).global_transform * Vector3(0, float(tg.face) - TG.T_THICK * 0.5, 0)
		if cs.global_position.distance_to(face_w) > 0.01: tbad.append("%s collider %.3f m off its disc" % [tg.node.name, cs.global_position.distance_to(face_w)])
		for pid in Props._props: if Props._props[pid] == tg.node or (Props._props[pid] as Node).is_ancestor_of(tg.node): tbad.append("%s is a prop" % tg.node.name)
		# (temple9) a WALL target is ON a wall: straight behind its back there is gym stone within 2 cm (an opening moved = a floater)
		if str(tg.kind) == "wall":
			var nb: Vector3 = (tg.node as Node3D).global_basis.y.normalized()
			var c0w: Vector3 = (tg.node as Node3D).global_position
			var rq := PhysicsRayQueryParameters3D.create(c0w + nb * 0.01, c0w - nb * 0.05, Layers.WORLD); rq.exclude = [(cs.get_parent() as CollisionObject3D).get_rid()]
			var rh := space.intersect_ray(rq)
			if rh.is_empty() or not g.is_ancestor_of(rh.collider): tbad.append("%s floats: no wall behind it" % tg.node.name)
	T["TG8 GUARD %s: %d targets, every one SOLID (a WORLD disc collider = its look), none a prop" % [el, g.targets.size()]] = g.targets.size() >= 13 and tbad.is_empty()
	if not tbad.is_empty(): info.append("TG8 %s %s" % [el, ", ".join(tbad.slice(0, 8))])
	T["TG8f %s: targets in 3 sizes (smaller + bigger, Zeke 22:13:18): %s" % [el, str(radii.keys())]] = radii.size() >= 3
	var h0: int = g.target_hits
	g.set_process(false)
	var counted := 0; var broke := 0; var back := 0
	for i in g.targets.size():
		var c: Vector3 = g.to_global(g.targets[i].at)
		var nrm: Vector3 = g.targets[i].node.global_basis.y.normalized()
		g.hit_step({"p%d" % i: c + nrm * 3.0})                     # 3 m out …
		counted += g.hit_step({"p%d" % i: c - nrm * 1.5})          # … one sample later 1.5 m behind it: flew THROUGH (swept)
		g.hit_step({})
		if g.targets[i].broken and (g.targets[i].shape as CollisionShape3D).get("disabled") != null: broke += 1
	await get_tree().physics_frame
	var coll_off := true
	for tg in g.targets: coll_off = coll_off and (tg.shape as CollisionShape3D).disabled
	g.targets_tick(TG.T_RESPAWN_S + 0.05)
	await get_tree().physics_frame
	for tg in g.targets: if not tg.broken and not (tg.shape as CollisionShape3D).disabled: back += 1
	T["TG8b %s: a fast projectile through each target counts once and BREAKS it (%d/%d hits, %d broken, colliders off)" % [el, counted, g.targets.size(), broke]] = counted == g.targets.size() and g.target_hits - h0 == g.targets.size() and broke == g.targets.size() and coll_off
	T["TG8e %s: every broken target RESPAWNS %.0f s later, solid again (%d/%d)" % [el, TG.T_RESPAWN_S, back, g.targets.size()]] = back == g.targets.size()
	var c0: Vector3 = g.to_global(g.targets[0].at)
	var n0: Vector3 = g.targets[0].node.global_basis.y.normalized()
	var h1: int = g.target_hits
	for k in 5: g.hit_step({"sit": c0 + n0 * (TG.T_THICK + 0.05)})
	g.hit_step({})
	T["TG8c %s: a projectile resting on a target counts ONE hit, not one per poll (%d)" % [el, g.target_hits - h1]] = g.target_hits - h1 == 1
	g.targets_tick(TG.T_RESPAWN_S + 0.05)
	# TG8d GUARD (Zeke 22:27:14: walking up with a fireball lit it) a projectile that doesn't TOUCH the disc is no hit: one passing
	# 0.5 m in front of every target's face (the old 1 m sphere counted it), and a HELD / caught / charging ball is never a projectile
	var h2: int = g.target_hits
	for i in g.targets.size():
		var c: Vector3 = g.to_global(g.targets[i].at); var nrm: Vector3 = g.targets[i].node.global_basis.y.normalized()
		var side: Vector3 = g.targets[i].node.global_basis.x.normalized()
		var front := c + nrm * (float(g.targets[i].face) + 0.5)
		g.hit_step({"near%d" % i: front - side * 2.0}); g.hit_step({"near%d" % i: front + side * 2.0}); g.hit_step({})
	var skip_ok: bool = TG.thrown_skip({"pos": c0, "held": true}) and TG.thrown_skip({"pos": c0, "held_by": 3}) and TG.thrown_skip({"pos": c0, "charging": true}) \
		and TG.thrown_skip({"holds": {"left": 1}}) and not TG.thrown_skip({"pos": c0, "vel": Vector3.ONE})
	T["TG8d GUARD %s: no hit without TOUCHING the disc (%d false hits 0.5 m in front) and a held/caught/charging ball is never a projectile" % [el, g.target_hits - h2]] = g.target_hits - h2 == 0 and skip_ok
	# TG8g a ball that BURSTS on the disc (gone before a poll sees it there) still counts — its last leg carried on
	var h3: int = g.target_hits
	var c1: Vector3 = g.to_global(g.targets[1].at); var n1: Vector3 = g.targets[1].node.global_basis.y.normalized()
	g.hit_step({"burst": c1 + n1 * 1.0}); g.hit_step({"burst": c1 + n1 * 0.6}); g.hit_step({})
	T["TG8g %s: a ball that bursts on a target between two polls still breaks it" % el] = g.target_hits - h3 == 1 and g.targets[1].broken
	g.targets_tick(TG.T_RESPAWN_S + 0.05)
	g.set_process(true)
	# ── TG13 (temple9-1123, DK-9-T) GUARD the temple is built of its ELEMENT: court walls + floor and gym walls + floor ──
	var mbad := []
	var court_walls: MeshInstance3D = tp.get_node_or_null("Walls"); var court_floor: MeshInstance3D = tp.get_node_or_null("Floor")
	var ms := {"gym walls": g.wall_mat, "gym floor": g.floor_mat, "court walls": court_walls.material_override if court_walls else null,
		"court floor": court_floor.material_override if court_floor else null}
	for k in ms:
		var m = ms[k]
		if not (m is StandardMaterial3D): mbad.append("%s: no material" % k); continue
		var sm: StandardMaterial3D = m
		var nm: String = sm.resource_name
		if nm in ["sandstone", "travertine", "wood"]: mbad.append("%s still %s (the shared look)" % [k, nm])
		match el:
			"earth":
				if not nm.begins_with("rock_earth"): mbad.append("%s %s is not dirt/stone" % [k, nm])
				if sm.metallic_specular > 0.2 or sm.roughness < 0.95 or sm.roughness_texture != null or sm.metallic > 0.0: mbad.append("%s shiny (spec %.2f rough %.2f)" % [k, sm.metallic_specular, sm.roughness])
			"fire":
				if not nm.begins_with("metal_") or sm.metallic < 0.6: mbad.append("%s %s is not skyrite metal (metallic %.2f)" % [k, nm, sm.metallic])
			"water":
				if not (nm in ["marble", "ice"]): mbad.append("%s %s is not the water look" % [k, nm])
	T["TG13 GUARD %s: court + gym built of the element (earth matte dirt/stone, fire skyrite metal, water sea-glass marble)" % el] = mbad.is_empty()
	if not mbad.is_empty(): info.append("TG13 %s %s" % [el, ", ".join(mbad.slice(0, 6))])
	# ── TG14 (temple9) GUARD every gym torch IS torch.gd's torch (its parts, vertex for vertex) — no second torch style ──
	if el == "fire":
		var TorchS = load("res://scripts/torch.gd")
		var tb := []
		var per := {"iron": PackedVector3Array(), "wood": PackedVector3Array()}
		for pp in TorchS.parts():
			var v: PackedVector3Array = (pp[0] as Mesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for x in v: per[str(pp[2])].append((pp[1] as Transform3D) * x)
		for k in ["iron", "wood"]:
			var mi: MeshInstance3D = g.get_node_or_null("Torch_" + k)
			if mi == null: tb.append("no Torch_" + k); continue
			var got: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var want_n: int = (per[k] as PackedVector3Array).size() * g.torches.size()
			if got.size() != want_n: tb.append("%s: %d verts, torch.gd × %d = %d" % [k, got.size(), g.torches.size(), want_n]); continue
			var xf0: Transform3D = (g.torches[0] as Node3D).transform
			var worst := 0.0
			for j in (per[k] as PackedVector3Array).size(): worst = maxf(worst, got[j].distance_to(xf0 * per[k][j]))
			if worst > 1e-4: tb.append("%s: torch 0 is %.4f m off torch.gd's parts" % [k, worst])
		T["TG14 GUARD fire: every gym torch is torch.gd's torch (parts vertex-for-vertex, %d torches)" % g.torches.size()] = tb.is_empty()
		if not tb.is_empty(): info.append("TG14 " + ", ".join(tb))
	# ── TG15 (temple9-1123, DK-9-T) GUARD storeys you can FIGHT on: 3 levels with head room, ramps you can WALK up, ladders you can
	# CLIMB to the top, cover to hide behind, a wall-run lane on every side ──
	var fbad := []
	var top_of := func(pt: Vector3) -> float:
		var p: Vector3 = g.to_global(pt)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 12.0, p + Vector3.DOWN * 0.3, Layers.WORLD))
		return -1.0 if hit.is_empty() else float(hit.position.y) - g.global_position.y
	var levels := {"floor": [Vector3(0, 0, 3.0), 0.0], "side deck": [Vector3(TG.GW * 0.5 - TG.SIDE_D * 0.5, 0, 6.0), TG.SIDE_TOP],
		"upper deck": [Vector3(-16.0 + 3.0, 0, -TG.GD * 0.5 + TG.UPPER_D - 1.0), TG.UPPER_TOP], "top deck": [Vector3(0, 0, -TG.GD * 0.5 + TG.TOP_D * 0.5), TG.TOP_TOP]}
	for k in levels:
		var y: float = top_of.call(levels[k][0])
		if absf(y - float(levels[k][1])) > 0.05: fbad.append("%s top %.2f ≠ %.2f" % [k, y, levels[k][1]]); continue
		var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.8
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.collide_with_areas = false; q.exclude = _player_rids(w)
		q.transform = Transform3D(Basis(), g.to_global(levels[k][0] as Vector3) + Vector3(0, y + 0.95, 0))
		for x in space.intersect_shape(q, 4): if not _is_rock(x.collider): fbad.append("%s: no head room (%s)" % [k, _nm(x.collider)]); break
	var storeys := 0
	for k in levels: if not ("%s top" % k) in ", ".join(fbad): storeys += 1
	# ramps: walk the centre line, 0.25 m at a time — never a rise a foot can't take, ≤ 25°, ends at the island's top
	for r in TG.layout_ramps():
		var lo := Vector3(float(r[0]), 0, float(r[2]) - 0.2); var hi := Vector3(float(r[0]), 0, float(r[1]) - 0.3)
		var last := -1.0; var worst := 0.0
		var n := int(ceil(lo.distance_to(hi) / 0.25))
		for j in n + 1:
			var y: float = top_of.call(lo.lerp(hi, float(j) / n))
			if last >= 0.0: worst = maxf(worst, y - last)
			last = y
		var ang := rad_to_deg(atan2(TG.SIDE_TOP, float(r[2]) - float(r[1])))
		if worst > 0.12 or ang > 25.0 or absf(last - TG.SIDE_TOP) > 0.05: fbad.append("ramp @x %.1f: step %.2f, %.0f°, ends at %.2f" % [float(r[0]), worst, ang, last])
	# ladders: climbable rungs ≤ 0.35 apart from the foot to over the top, each a climbable on CLIMBABLE
	var by_ld := {}
	for rg in g.rungs:
		if (rg as Node).get_script() == null or not (rg as CollisionObject3D).collision_layer & Layers.CLIMBABLE: fbad.append("%s not climbable" % rg.name)
	for ld in TG.layout_ladders():
		var ys := []
		for rg in g.rungs:
			var lp: Vector3 = (rg as Node3D).position
			if Vector2(lp.x - (ld[0] as Vector3).x, lp.z - ((ld[0] as Vector3) + (ld[1] as Vector3) * TG.RUNG_OFF).z).length() < 0.05: ys.append(lp.y)
		ys.sort()
		if ys.is_empty(): fbad.append("ladder @%s no rungs" % ld[0]); continue
		var gap_ok: bool = float(ys[0]) - (ld[0] as Vector3).y <= 0.45 and float(ys[-1]) >= float(ld[2])
		for j in ys.size() - 1: gap_ok = gap_ok and float(ys[j + 1]) - float(ys[j]) <= 0.35
		if not gap_ok: fbad.append("ladder @%s rungs %s" % [ld[0], ys])
	# cover: ≥ 6 walls you can crouch behind (1.0–1.4 m tall, standing on a level)
	var cover := 0
	for b in TG.layout_fight():
		var h: float = (b[0] as Vector3).y; var base: float = (b[1] as Vector3).y - h * 0.5
		if h >= 0.95 and h <= 1.4 and (absf(base) < 0.01 or absf(base - TG.SIDE_TOP) < 0.01 or absf(base - TG.UPPER_TOP) < 0.01): cover += 1
	if cover < 6: fbad.append("only %d cover walls" % cover)
	# wall-run lanes: per side two walls ≥ 3 m tall + ≥ 4 m long, RUN_GAP apart, the gap clear to run through
	for sx in [-1.0, 1.0]:
		var a0: Vector3 = g.to_global(Vector3(sx * (TG.RUN_X + 0.2 + TG.RUN_GAP * 0.5), 1.05, TG.RUN_Z[1] + 0.5))
		var a1: Vector3 = g.to_global(Vector3(sx * (TG.RUN_X + 0.2 + TG.RUN_GAP * 0.5), 1.05, TG.RUN_Z[0] - 0.5))
		var capr := CapsuleShape3D.new(); capr.radius = 0.3; capr.height = 1.6
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = capr; q.collide_with_areas = false; q.exclude = _player_rids(w)
		q.transform = Transform3D(Basis(), a0); q.motion = a1 - a0
		var fr: PackedFloat32Array = space.cast_motion(q)
		if fr.size() == 2 and fr[0] < 1.0: fbad.append("wall-run lane %+.0f blocked at %.0f%%" % [sx, 100.0 * fr[0]])
		for wx in [TG.RUN_X, TG.RUN_X + TG.RUN_GAP + 0.4]:
			var hw: float = top_of.call(Vector3(sx * wx, 0, (TG.RUN_Z[0] + TG.RUN_Z[1]) * 0.5))
			if hw < 3.0: fbad.append("wall-run wall @%.1f only %.2f m" % [sx * wx, hw])
	T["TG15 GUARD %s: %d storeys with head room, ramps walkable, ladders climbable to the top, cover, wall-run lanes (Zeke 22:20:37–22:21:17)" % [el, storeys]] = fbad.is_empty() and storeys >= 4 and g.rungs.size() >= 20 and g.ramps.size() >= 2
	if not fbad.is_empty(): info.append("TG15 %s %s" % [el, ", ".join(fbad.slice(0, 8))])
	# ── TG9: the stock ──
	match el:
		"fire":
			var pts: Array = Fire.flame_points()
			var miss := []
			var srcs: Array = []
			for tn in g.torches: srcs.append((tn as Node).get_node("FlamePoint"))
			srcs.append_array(g.flame_points)
			for fp in srcs:
				var at: Vector3 = (fp as Node3D).global_position
				var found := false
				for q in pts: if (q as Vector3).distance_to(at) < 0.01: found = true; break
				if not found: miss.append(fp.get_parent().name + "/" + fp.name)
			T["TG9 fire: %d torches + the great flame (%d points) are all fire sources in Fire.flame_points" % [g.torches.size(), g.flame_points.size()]] = g.torches.size() >= 14 and g.flame != null and miss.is_empty()
			if not miss.is_empty(): info.append("TG9 fire not sources: " + ", ".join(miss.slice(0, 8)))
			var slow := []
			for fp in srcs:
				var at: Vector3 = (fp as Node3D).global_position
				var dir := Vector3(1, 0, 0)                               # the great flame: from the side
				if g.torches.has(fp.get_parent()): dir = (fp.get_parent() as Node3D).global_basis.z.normalized()   # a torch: from in front
				var palm := at + dir * 1.2
				if FireBend.draw_rate(palm, -dir, [at], 1.0) <= 1.0: slow.append(fp.get_parent().name)
			T["TG9b fire: a palm aimed at any of them from 1.2 m DRAWS (faster charge)"] = slow.is_empty()
			if not slow.is_empty(): info.append("TG9b " + ", ".join(slow.slice(0, 8)))
			# (solid9-1123, DK-9-T — Zeke 11-22 22:22:50: my follow parked my body IN the great flame) TG9h every flame of the
			# gym is a HAZARD a body won't park in (hazards.gd), incl. the great flame's open column at head height, and a spot
			# pushed out of the flame is clear of every hazard; 2 m outside the bowl is not a hazard (the gym stays usable)
			Hazards.flush()
			var hot := []
			for fp in srcs:
				if not Hazards.inside((fp as Node3D).global_position, 0.25): hot.append(fp.get_parent().name + "/" + fp.name)
			var fc: Vector3 = (g.flame as Node3D).global_position
			for q: Vector3 in [fc + Vector3(0, 1.6, 0), fc + Vector3(1.5, 1.8, 0.3), fc + Vector3(-0.8, 3.5, 0)]:
				if not Hazards.inside(q, 0.25): hot.append("column %s" % q)
			var po: Vector3 = Hazards.push_out(fc + Vector3(0.3, 1.6, 0), 0.25, fc + Vector3(6, 1.6, 0))
			if Hazards.inside(po, 0.25): hot.append("pushed-out spot %s still in" % po)
			if Hazards.inside(fc + Vector3(TG.FLAME_BOWL_R + 2.0, 1.6, 0), 0.25): hot.append("2 m outside the bowl is a hazard")
			T["TG9h fire: every flame (%d torches + the great flame's column) is a hazard a body won't park in" % g.torches.size()] = hot.is_empty()
			if not hot.is_empty(): info.append("TG9h " + ", ".join(hot.slice(0, 8)))
		"water":
			var lv := {}
			var dry := []
			for pl in g.pools:
				lv[snappedf(float((pl.at as Vector3).y), 0.1)] = true
				var top: Vector3 = (pl.body as Node3D).global_position + Vector3(0, 0.32 - 0.1, 0)
				if not (pl.body as Node).is_in_group("water_body") or is_nan(Water.surface_at(top)): dry.append(pl.body.name)
			T["TG9 water: %d pools on %d levels, each open water (water_body + Water.surface_at)" % [g.pools.size(), lv.size()]] = g.pools.size() >= 5 and lv.size() >= 3 and dry.is_empty()
			if not dry.is_empty(): info.append("TG9 water dry: " + ", ".join(dry))
			# TG9d (temple9-1123, Zeke 22:19:59–22:20:27) GUARD the water gym's own identity: the big CENTRE pool kept, a RIVER that is
			# open water along its whole length, a WATERFALL you can draw from anywhere along its fall
			var wbad := []
			var big := false
			for pl in g.pools: if float(pl.r) >= 2.9 and (pl.at as Vector3).distance_to(TG.RING_C) < 0.1: big = true
			if not big: wbad.append("no big centre pool")
			if g.river == null or g.waterfall == null: wbad.append("no river / waterfall")
			else:
				for k in 7:
					var x: float = lerpf(-TG.RIVER_X + 0.3, TG.RIVER_X - 0.3, k / 6.0)
					var p: Vector3 = g.to_global(Vector3(x, 0.08, TG.RIVER_Z))
					if is_nan(Water.surface_at(p)): wbad.append("river dry at x %.1f" % x)
				for h in [0.6, 1.5, 2.5, 3.5, 4.3]:
					var p: Vector3 = g.to_global(Vector3(TG.FALL_X, h, TG.FALL_LIP_Z - 0.05))
					if is_nan(Water.surface_at(p)): wbad.append("waterfall dry at %.1f m" % h)
				var off: Vector3 = g.to_global(Vector3(TG.FALL_X + TG.FALL_W, 2.5, TG.FALL_LIP_Z - 0.05))
				if not is_nan(Water.surface_at(off)): wbad.append("water in the air beside the fall")
			T["TG9d GUARD water: the big centre pool, a river (open water end to end) and a waterfall you draw from at any height"] = wbad.is_empty()
			if not wbad.is_empty(): info.append("TG9d " + ", ".join(wbad))
		"earth":
			var ec = Net.powers.get("earth")
			var spots := []
			for k in ec.statue_spots:
				if str(ec.statue_spots[k].get("kind", "statue")) != "statue": spots.append(ec.statue_spots[k])
			for i in 200:
				await get_tree().physics_frame
				var up := 0
				for sp in spots: if int(sp.rid) >= 0 and ec.rocks.has(int(sp.rid)) and int(ec.rocks[int(sp.rid)].st) != 0 and _risen(ec, sp): up += 1
				if up == spots.size(): break
			var up_n := 0; var down := []
			for sp in spots:
				if _risen(ec, sp): up_n += 1
				else: down.append("%s@%s" % [sp.kind, (sp.at as Vector3).snapped(Vector3.ONE * 0.1)])
			T["TG9 earth: %d stock spots, every one has RISEN its rock (%d)" % [spots.size(), up_n]] = spots.size() >= 12 and up_n == spots.size()
			if not down.is_empty(): info.append("TG9 earth not risen: " + ", ".join(down.slice(0, 8)))
			if not spots.is_empty():
				var sp: Dictionary = spots[0]
				var rid0 := int(sp.rid); var b0 := int(sp.builds)
				if rid0 >= 0 and ec.rocks.has(rid0):
					var b: RigidBody3D = ec.rocks[rid0].body
					b.freeze = true; b.global_position += Vector3(0.0, 3.0, 0.0)   # knocked 3 m off its spot (up: nothing to land in)
				for i in 300:
					await get_tree().physics_frame
					if int(sp.builds) > b0 and _risen(ec, sp): break
				# TG9c (perf guard): a rock ON its spot is range-culled (STOCK_VIS_M), the knocked-off one is an ordinary rock again
				g.stock_vis_step()
				var on_ok := true
				for sp2 in spots:
					var rb = ec.rocks.get(int(sp2.rid), {}).get("body") if int(sp2.rid) >= 0 else null
					if rb is Node:
						if not (rb as Node).has_meta("gym_vis"): on_ok = false        # (headless bodies carry no mesh: the mark is what's checked)
						for c in (rb as Node).get_children(): if c is GeometryInstance3D and absf((c as GeometryInstance3D).visibility_range_end - TG.STOCK_VIS_M) > 0.01: on_ok = false
				var off_ok := true
				if ec.rocks.has(rid0) and ec.rocks[rid0].get("body") is Node:
					if (ec.rocks[rid0].body as Node).has_meta("gym_vis"): off_ok = false
					for c in (ec.rocks[rid0].body as Node).get_children(): if c is GeometryInstance3D and (c as GeometryInstance3D).visibility_range_end != 0.0: off_ok = false
				T["TG9c earth: stock rocks on their spots are drawn within %.0f m only; the knocked-off one is ordinary again" % TG.STOCK_VIS_M] = on_ok and off_ok
				T["TG9b earth: a stock rock knocked off its spot is REPLACED (builds %d → %d, the new one risen)" % [b0, int(sp.builds)]] = int(sp.builds) > b0 and _risen(ec, sp) and int(sp.rid) != rid0
			# TG16 (temple9-1123, DK-9-T) GUARD NATIVE ROCKS: shapes no earthbender can cast (≥ 4 kinds, none a cast structure or move),
			# every one risen on its spot, a CONJOINED wall cluster (two ramparts touching end to end, not overlapping), and a native
			# knocked away is REPLACED like any stock rock
			var EP = load("res://scripts/earth_power.gd")
			var nk: Array = EP.native_kinds()
			var nbad := []
			for k in nk: if EP.STRUCTURES.has(k) or EP.MOVES.has(k): nbad.append("%s is castable" % k)
			var nspots: Array = spots.filter(func(x): return nk.has(str(x.kind)))
			var kinds_seen := {}
			for x in nspots:
				kinds_seen[str(x.kind)] = true
				if not _risen(ec, x): nbad.append("%s@%s not risen" % [x.kind, (x.at as Vector3).snapped(Vector3.ONE * 0.1)])
			var rp: Array = nspots.filter(func(x): return str(x.kind) == "rampart")
			var joined := 0
			for i in rp.size():
				for j in range(i + 1, rp.size()):
					var gap: float = (rp[i].at as Vector3).distance_to(rp[j].at) - (EP.spec("rampart").size as Vector3).x
					if absf(gap) < 0.02: joined += 1
			if kinds_seen.size() < 4: nbad.append("only %d native kinds placed" % kinds_seen.size())
			if joined < 1: nbad.append("no conjoined rampart pair")
			if not nspots.is_empty():
				var ns: Dictionary = nspots[0]
				var nrid := int(ns.rid); var nb0 := int(ns.builds)
				if nrid >= 0 and ec.rocks.has(nrid):
					var nbody: RigidBody3D = ec.rocks[nrid].body
					nbody.freeze = true; nbody.global_position += Vector3(0.0, 4.0, 0.0)
				for i in 300:
					await get_tree().physics_frame
					if int(ns.builds) > nb0 and _risen(ec, ns): break
				if not (int(ns.builds) > nb0 and _risen(ec, ns)): nbad.append("a knocked-away %s was not replaced" % ns.kind)
			T["TG16 GUARD earth: %d NATIVE rocks (%s) — uncastable shapes, all risen, a conjoined wall pair, they come back" % [nspots.size(), ", ".join(kinds_seen.keys())]] = nbad.is_empty() and nspots.size() >= 8
			if not nbad.is_empty(): info.append("TG16 " + ", ".join(nbad.slice(0, 6)))
	# ── TG10: the swept walk in ──
	var cl := func(v: Vector3) -> Vector3: return tp.to_global(v)
	var wx: float = float(tp.W) * 0.5 + PT.WALL_T + 1.5
	var ez: float = TG.GYM_Z + TG.GD * 0.5 + TG.WT + 1.5
	var ex: float = (TG.ENTRY_X[0] + TG.ENTRY_X[1]) * 0.5
	var legs := [[cl.call(Vector3(wx, 0, 2.0)), cl.call(Vector3(wx, 0, ez)), "court side→lane"], [cl.call(Vector3(wx, 0, ez)), cl.call(Vector3(ex, 0, ez)), "lane→entrance"],
		[cl.call(Vector3(ex, 0, ez)), cl.call(Vector3(ex, 0, TG.GYM_Z + TG.GD * 0.5 - 4.0)), "entrance→in"],
		[cl.call(Vector3(ex, 0, TG.GYM_Z + TG.GD * 0.5 - 4.0)), cl.call(Vector3(0, 0, TG.GYM_Z + TG.DAIS.z)), "in→dais"]]
	var blocked := []; var holes := []
	var capw := CapsuleShape3D.new(); capw.radius = 0.3; capw.height = 1.6
	for lg in legs:
		var a: Vector3 = lg[0]; var b: Vector3 = lg[1]
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = capw; q.collide_with_areas = false
		q.transform = Transform3D(Basis(), Vector3(a.x, 0.25 + 0.8, a.z)); q.motion = Vector3(b.x - a.x, 0, b.z - a.z); q.exclude = _player_rids(w)
		var frac: PackedFloat32Array = space.cast_motion(q)
		if frac.size() == 2 and frac[0] < 1.0: blocked.append("%s at %.0f%%" % [lg[2], 100.0 * frac[0]])
		var ns := int(ceil(a.distance_to(b) / 0.5))
		for k in ns + 1:
			var p := a.lerp(b, float(k) / max(ns, 1))
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 0.6, Layers.WORLD)).is_empty(): holes.append("%s@%s" % [lg[2], p.snapped(Vector3.ONE * 0.1)]); break
	# (temple9-1123, DK-9-T) TG12 GUARD the court and its gym are ONE place: from the court's middle, through a back DOORWAY, down
	# the passage, into the gym — a swept walk meets nothing and has floor all the way (fails on the old closed back wall)
	var dx: float = (tp.back_door_x()[0] + tp.back_door_x()[1]) * 0.5 if tp.has_method("back_door_x") else 9.0
	var cd2: float = float(tp.D) * 0.5
	var wp: Array = (tp.back_walk(1.0) if tp.has_method("back_walk") else []) + [Vector3(dx, 0, TG.GYM_Z + TG.GD * 0.5 - 2.0), Vector3(0, 0, TG.GYM_Z + 6.0)]
	var mblk := []; var mhole := []
	for sx in [-1.0, 1.0]:
		for k in wp.size() - 1:
			var a: Vector3 = tp.to_global(Vector3(sx * wp[k].x, 0, wp[k].z)); var b: Vector3 = tp.to_global(Vector3(sx * wp[k + 1].x, 0, wp[k + 1].z))
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = capw; q.collide_with_areas = false
			q.transform = Transform3D(Basis(), Vector3(a.x, 0.25 + 0.8, a.z)); q.motion = Vector3(b.x - a.x, 0, b.z - a.z); q.exclude = _player_rids(w)
			var fr: PackedFloat32Array = space.cast_motion(q)
			if fr.size() == 2 and fr[0] < 1.0:
				var q2 := PhysicsShapeQueryParameters3D.new(); q2.shape = capw; q2.collide_with_areas = false; q2.exclude = _player_rids(w)
				q2.transform = Transform3D(Basis(), Vector3(a.x, 1.05, a.z) + Vector3(b.x - a.x, 0, b.z - a.z) * minf(fr[1], 1.0))
				var who := []
				for r in space.intersect_shape(q2, 4): who.append(_nm(r.collider))
				mblk.append("%s leg %d at %.0f%% %s" % ["L" if sx < 0 else "R", k, 100.0 * fr[0], str(who)])
			var ns := int(ceil(a.distance_to(b) / 0.5))
			for j in ns + 1:
				var p := a.lerp(b, float(j) / max(ns, 1))
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 0.6, Layers.WORLD)).is_empty(): mhole.append("%s@%s" % [k, p.snapped(Vector3.ONE * 0.1)]); break
	T["TG12 GUARD %s: ONE temple — court → back doorway → passage → gym, both sides, a swept walk meets nothing, floor all the way" % el] = mblk.is_empty() and mhole.is_empty()
	if not (mblk.is_empty() and mhole.is_empty()): info.append("TG12 %s %s %s" % [el, ", ".join(mblk), ", ".join(mhole.slice(0, 4))])
	T["TG10 %s: the swept walk court side → lane → entrance → dais meets nothing" % el] = blocked.is_empty()
	if not blocked.is_empty(): info.append("TG10 %s %s" % [el, ", ".join(blocked)])
	T["TG10b %s: a floor under every 0.5 m of that walk" % el] = holes.is_empty()
	if not holes.is_empty(): info.append("TG10b %s %s" % [el, ", ".join(holes.slice(0, 6))])
	_statues_in(el, tp, g, space)
	info.append("%s gym: %s" % [el, JSON.stringify(g.describe())])

## (temple9-1123, DK-9-T, Zeke VR 11-22 22:14:34 "the statues inside the gym are NOT needed — already in the temple") TG11 the
## teaching statues stand at the TEMPLE, never in the gym: every one outside the gym's footprint, its pedestal + lectern clear of
## every collider but its own (class guard: nothing spawns overlapping), its try-it circle on a floor with nothing standing in it
func _statues_in(el: String, tp: Node3D, g: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	var ts: Node3D = tp.get_node_or_null("TeachingStatues")
	if ts == null:
		T["TG11 %s: the teaching statues stand at the temple (statues off: IRIS_NO_STATUES)" % el] = OS.get_environment("IRIS_NO_STATUES") == "1"
		return
	var bad := []
	var own := _rids(ts)
	var n := 0
	var TSs = load("res://scripts/teaching_statues.gd")
	for e in ts.entries:
		for f in e.figs:
			n += 1
			var fw: Transform3D = ts.global_transform * (f.xf as Transform3D)
			if TG.contains_at(tp.SITE, fw.origin, 0.0): bad.append("%s stands in the GYM" % e.move)
			var b := BoxShape3D.new(); b.size = Vector3(TS_PED_R * 2.0, 1.9, TS_PED_R * 2.0) - Vector3.ONE * 2.0 * TOL
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = b; q.collide_with_areas = false; q.exclude = own
			q.transform = Transform3D(fw.basis, fw.origin + fw.basis.y * 0.95)
			for r in space.intersect_shape(q, 8):
				if _is_yard(r.collider) or _is_player(r.collider, w_ref) or _is_rock(r.collider): continue
				bad.append("%s × %s" % [e.move, _nm(r.collider)])
		var pq = e.get("plaque")
		if pq is Node3D:
			var pb := BoxShape3D.new(); pb.size = TSs.PLAQUE - Vector3.ONE * 2.0 * TOL
			var q2 := PhysicsShapeQueryParameters3D.new(); q2.shape = pb; q2.collide_with_areas = false; q2.exclude = own
			q2.transform = (pq as Node3D).global_transform
			for r in space.intersect_shape(q2, 8):
				if _is_player(r.collider, w_ref) or _is_rock(r.collider): continue
				bad.append("%s lectern × %s" % [e.move, _nm(r.collider)])
		if e.has("pad"):
			var pw: Vector3 = ts.global_transform * (e.pad as Vector3)
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(pw + Vector3.UP * 0.5, pw + Vector3.DOWN * 0.5, Layers.WORLD)).is_empty(): bad.append("%s circle has no floor" % e.move)
			var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.6
			var q3 := PhysicsShapeQueryParameters3D.new(); q3.shape = cap; q3.collide_with_areas = false; q3.exclude = own
			q3.transform = Transform3D(Basis(), pw + Vector3.UP * 1.05)
			for r in space.intersect_shape(q3, 8):
				if _is_yard(r.collider) or _is_player(r.collider, w_ref) or _is_rock(r.collider): continue
				bad.append("%s circle blocked by %s" % [e.move, _nm(r.collider)])
	T["TG11 %s GUARD: all %d teaching statues stand at the TEMPLE (never in the gym), pedestal + lectern clear, the circle walkable (in_gym=%s)" % [el, n, ts.get("in_gym")]] = bad.is_empty() and not bool(ts.get("in_gym")) and (n > 0 or el == "earth")
	if not bad.is_empty(): info.append("TG11 %s %s" % [el, ", ".join(bad.slice(0, 8))])

const TS_PED_R := 0.36   ## teaching_statues.PED_R (kept literal: this test must not preload the statues' script for TG1-TG10)
func _is_statue(c: Object, tp: Node3D) -> bool:
	var ts := tp.get_node_or_null("TeachingStatues")
	return ts != null and c is Node and ts.is_ancestor_of(c)

func _risen(ec, sp: Dictionary) -> bool:
	var rid := int(sp.rid)
	if rid < 0 or not ec.rocks.has(rid): return false
	var r: Dictionary = ec.rocks[rid]
	return int(r.st) == 1 and not r.has("sink")   # St.STABLE

func _done() -> void:
	for l in info: print("[templegym] info ", l)
	for k in T: print("[templegym] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[templegym] DONE")
	get_tree().quit()

func _rids(n: Node) -> Array[RID]:
	var out: Array[RID] = []
	for b in _all(n, "CollisionObject3D"): out.append((b as CollisionObject3D).get_rid())
	return out

func _player_rids(w: Node) -> Array[RID]:
	var out: Array[RID] = []
	if w.player: for b in _all(w.player, "CollisionObject3D"): out.append((b as CollisionObject3D).get_rid())
	if w.player is CollisionObject3D: out.append((w.player as CollisionObject3D).get_rid())
	return out

func _is_player(c: Object, w: Node) -> bool:
	return w.player != null and c is Node and (c == w.player or (w.player as Node).is_ancestor_of(c))

func _is_rock(c: Object) -> bool:
	return c is Node and (c as Node).has_meta("earth_rock")

func _rock_node(n: Node) -> bool:
	var x := n
	while x != null:
		if x.has_meta("earth_rock"): return true
		x = x.get_parent()
	return false

## the gym's own floor slab (a reserved spot sits ON it)
func _is_floor(c: Object, g: Node) -> bool:
	return c is Node and g.get_node_or_null("GymFloor") != null and (g.get_node("GymFloor") as Node).is_ancestor_of(c)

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

static func _hits_body(hits: Array, body: Object) -> bool:
	for h in hits: if h.collider == body: return true
	return false
