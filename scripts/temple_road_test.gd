extends Node
## THE MOVED TEMPLE IN THE BUILT WORLD (tmove9d-1127, DK-127): --nettest=templeroad (harness templeroad.py), offline desktop.
##   TR1  the spawn lands IN the temple: the local player stands on a temple floor round TempleSite.AT, dest_at = "temple"
##   TR2  the new site is clear: no collider of the city / the real cities / anything not of the temple area inside the yard
##   TR2b nothing was left behind: at the OLD site only Lumen's ground and Temple Avenue remain
##   TR3  Temple Avenue: a capsule swept from Lumen's edge to the yard meets nothing; a floor under every 1 m (3 lanes)
##   TR4  a REAL walk (own controller, W held) across both seams: Lumen → avenue and avenue → yard, feet never drop
##   TR5  the city's TEMPLE gate drops you on the temple's floor
const W := preload("res://scripts/world.gd")
const CityS := preload("res://scripts/city.gd")
var net
var T := {}
var info := []

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	if w.has_method("until_fully_built"): await w.until_fully_built(120.0)
	for i in 30: await get_tree().physics_frame
	var pl: Node3D = w.player
	var space := w.get_world_3d().direct_space_state
	var AT := TempleSite.AT
	var me: Array[RID] = []
	for b in _all(pl, "CollisionObject3D"): me.append((b as CollisionObject3D).get_rid())
	# TR1
	var f := pl.global_position
	var hit := _floor(space, f, me)
	T["TR1 the spawn lands in the temple (feet %s, floor %s, %s)" % [f.snapped(Vector3.ONE * 0.01), hit.get("collider_name", "none"), w.dest_at(f)]] = \
		TempleSite.local(f).length() < 12.0 and not hit.is_empty() and absf(f.y - hit.position.y) < 0.3 and w.dest_at(f) == "temple"
	# TR2 / TR2b
	var intruders := _owners_in(space, AT, W.YARD_R - 1.0, me).filter(func(o): return (o.begins_with("City") or o.begins_with("Destinations")) and not (o.contains("TeleportHub") or o.contains("GateLumen")))   # the hub + the yard's gate TO Lumen are the temple's
	T["TR2 nothing of the city or the real cities inside the moved yard (%d)" % intruders.size()] = intruders.is_empty()
	if not intruders.is_empty(): info.append("TR2 " + ", ".join(intruders.slice(0, 10)))
	var left := _owners_in(space, Vector3.ZERO, W.YARD_R - 1.0, me).filter(func(o): return not (o.begins_with("City") or o.begins_with("TempleAvenue")))
	T["TR2b nothing left behind at the old site (%d)" % left.size()] = left.is_empty()
	if not left.is_empty(): info.append("TR2b " + ", ".join(left.slice(0, 10)))
	# TR3
	var z0: float = W.CITY_POS.z + CityS.LUMEN_GROUND.end.y
	var z1: float = AT.z - W.YARD_R
	var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.exclude = me
	q.transform = Transform3D(Basis(), Vector3(0, 0.95, z0 + 2.0)); q.motion = Vector3(0, 0, (z1 + 4.0) - (z0 + 2.0))
	var frac := space.cast_motion(q)
	T["TR3 the avenue is open from Lumen's edge (z %.0f) to the yard (z %.0f) — swept %.0f %%" % [z0, z1, frac[0] * 100.0]] = frac[0] >= 0.999
	var holes := []
	for x in [-CityS.AVENUE_HALF + 0.6, 0.0, CityS.AVENUE_HALF - 0.6]:
		var z := z0 - 3.0
		while z < z1 + 3.0:
			var h := _floor(space, Vector3(x, 0.0, z), me)
			if h.is_empty() or absf(h.position.y) > 0.06: holes.append("(%.1f, %.0f)" % [x, z])
			z += 1.0
	T["TR3b a floor (|y| ≤ 6 cm) under every 1 m of the avenue, 3 lanes (%d holes)" % holes.size()] = holes.is_empty()
	if not holes.is_empty(): info.append("TR3b " + ", ".join(holes.slice(0, 10)))
	# TR4
	for seam in [[Vector3(0, 0.1, z0 - 10.0), Vector3(0, 0, z0 + 10.0), "Lumen→avenue"], [Vector3(0, 0.1, z1 - 10.0), Vector3(0, 0, z1 + 10.0), "avenue→yard"]]:
		var res: Array = await _walk(pl, seam[0], seam[1])
		T["TR4 a real walk %s arrives, feet never drop (min y %.2f)" % [seam[2], res[1]]] = res[0] and res[1] > -0.15
	# TR5
	var arr: Vector3 = CityS.TEMPLE_ARRIVE
	var ah := _floor(space, arr, me)
	T["TR5 the city's TEMPLE gate lands on the temple's floor at %s" % arr] = not ah.is_empty() and absf(ah.position.y - arr.y) < 0.1 and TempleSite.local(arr).length() < W.YARD_R
	for k in info: print("[templeroad] info ", k)
	for k in T: print("[templeroad] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[templeroad] DONE")
	get_tree().quit()

func _floor(space: PhysicsDirectSpaceState3D, at: Vector3, ex: Array[RID]) -> Dictionary:
	var rq := PhysicsRayQueryParameters3D.create(at + Vector3(0, 1.0, 0), at + Vector3(0, -2.0, 0), Layers.WORLD); rq.exclude = ex
	var h := space.intersect_ray(rq)
	if not h.is_empty(): h["collider_name"] = str((h.collider as Node).name) if h.collider is Node else "?"
	return h

## the World child (+ path) owning each collider inside a cylinder of radius r round `c` (floor to 30 m)
func _owners_in(space: PhysicsDirectSpaceState3D, c: Vector3, r: float, ex: Array[RID]) -> Array:
	var cyl := CylinderShape3D.new(); cyl.radius = r; cyl.height = 30.0
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = cyl; q.transform = Transform3D(Basis(), c + Vector3(0, 15.2, 0)); q.exclude = ex
	var out := []
	for h in space.intersect_shape(q, 4096):
		if h.collider is Node:
			var p := str(net.world.get_path_to(h.collider as Node))
			if not out.has(p): out.append(p)
	return out

## walk from `a` to `b` with the player's own controller (W held, facing b); [arrived, lowest feet y]
func _walk(pl: Node3D, a: Vector3, b: Vector3) -> Array:
	Teleport.go(pl, a, b, "test")
	for i in 20: await get_tree().physics_frame
	var key := InputEventKey.new(); key.keycode = KEY_W; key.physical_keycode = KEY_W; key.pressed = true; Input.parse_input_event(key)
	var t0 := Time.get_ticks_msec(); var low := INF; var ok := false
	while Time.get_ticks_msec() - t0 < 40000:
		await get_tree().physics_frame
		var p := pl.global_position; low = minf(low, p.y)
		var to := (b - p) * Vector3(1, 0, 1)
		if to.length() < 0.8: ok = true; break
		pl.set("_yaw", atan2(-to.x, -to.z)); pl.rotation.y = atan2(-to.x, -to.z)
	key.pressed = false; Input.parse_input_event(key)
	return [ok, low]

func _all(n: Node, cls: String) -> Array:
	var out := []; var st: Array = [n]
	while not st.is_empty():
		var x = st.pop_back()
		if x.is_class(cls): out.append(x)
		for c in x.get_children(): st.append(c)
	return out
