extends Node
## PHYSICS BLACK BOX (misc8d-1121, DK-D8-54 — temple server hangs #1–#4). Hang #4's symbolised stack (see the misc8d report):
## the MAIN thread spun forever inside Jolt's narrow phase — PhysicsSystem::Update → ProcessBodyPair → StaticCompound vs a
## double-sided (backface) trimesh → MeshShape::sCollideConvexVsMesh → EPA/GJK on a ConvexHullShape — an endless GJK loop on ONE
## body pair. Nothing in GDScript runs again once that happens, and the journal only had the last game lines. So the SERVER keeps
## a tiny rolling record of the bodies that could be in that pair, written EVERY second (the file outlives the hang; the
## watchdog copies it into /root/hang_<ts>/): user://phys_blackbox.json (now) + .prev.json (the second before).
##   · every live earth rock (rid, kind, pos, vel, state, sinking)
##   · the TOP_N fastest awake dynamic bodies (props + earth rocks), their shape classes
##   · every body whose transform / velocity is NOT FINITE (logged once as "[blackbox] NON-FINITE …")
## Cost: one pass over Props._props per second on the server (no allocation per physics tick). Clients never run it.
const PATH := "user://phys_blackbox.json"
const PREV := "user://phys_blackbox.prev.json"
const EVERY_S := 1.0
const TOP_N := 16
var _t := 0.0
var _nan_seen := {}
var writes := 0                         ## (tests)

func _process(delta: float) -> void:
	if not Net.is_server: return
	_t += delta
	if _t < EVERY_S: return
	_t = 0.0
	write_now()

static func _v(v: Vector3) -> Array: return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)] if v.is_finite() else ["nan"]

static func _shapes(b: CollisionObject3D) -> Array:
	var out: Array = []
	for o in b.get_shape_owners():
		for k in b.shape_owner_get_shape_count(o):
			var s: Shape3D = b.shape_owner_get_shape(o, k)
			if s: out.append(s.get_class() + ("(bf)" if s is ConcavePolygonShape3D and (s as ConcavePolygonShape3D).backface_collision else ""))
	return out

## one record → the file (tests call it directly) → the record
func snapshot() -> Dictionary:
	var fast: Array = []; var bad: Array = []
	var seen := {}
	var cands: Array = []
	for k in Props._props:
		var p = Props._props[k]
		if p is RigidBody3D and is_instance_valid(p): cands.append(p)
	var ec0 = Net.powers.earth if Net.get("powers") and Net.powers and Net.powers.get("earth") else null
	if ec0 and ec0.get("rocks") is Dictionary:                         # earth rocks aren't props: their bodies too
		for rid in ec0.rocks:
			var rbody = (ec0.rocks[rid] as Dictionary).get("body")
			if rbody is RigidBody3D and is_instance_valid(rbody): cands.append(rbody)
	for b in cands:
		var rb := b as RigidBody3D
		if seen.has(rb.get_instance_id()): continue
		seen[rb.get_instance_id()] = true
		var xf := rb.global_transform
		var ok := xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite() \
			and rb.linear_velocity.is_finite() and rb.angular_velocity.is_finite()
		if ok and (rb.sleeping or rb.freeze): continue                  # (cheap: only awake/odd bodies get a row)
		var row := {"n": str(rb.get("prop_id")) if rb.get("prop_id") != null else str(rb.name), "s": (rb.get_script() as Script).resource_path.get_file() if rb.get_script() else rb.get_class(),
			"p": _v(xf.origin), "v": snappedf(rb.linear_velocity.length(), 0.01) if ok else -1.0, "w": snappedf(rb.angular_velocity.length(), 0.01) if ok else -1.0,
			"fz": rb.freeze, "sl": rb.sleeping, "sh": _shapes(rb)}
		if not ok:
			bad.append(row)
			if not _nan_seen.has(row.n): _nan_seen[row.n] = true; print("[blackbox] NON-FINITE body %s (%s)" % [row.n, row.s])
			continue
		fast.append(row)
	fast.sort_custom(func(a, b): return float(a.v) + float(a.w) * 0.2 > float(b.v) + float(b.w) * 0.2)
	var rocks: Array = []
	var ec = Net.powers.earth if Net.get("powers") and Net.powers and Net.powers.get("earth") else null
	if ec and ec.get("rocks") is Dictionary:
		for rid in ec.rocks:
			var r: Dictionary = ec.rocks[rid]
			var body = r.get("body")
			if body == null or not is_instance_valid(body): continue
			var rb2 := body as RigidBody3D
			rocks.append({"rid": rid, "k": str(r.get("kind")), "st": int(r.get("st", -1)), "sink": r.has("sink"), "p": _v(rb2.global_position),
				"v": snappedf(rb2.linear_velocity.length(), 0.01) if rb2.linear_velocity.is_finite() else -1.0, "fz": rb2.freeze,
				"lay": rb2.collision_layer, "sh": _shapes(rb2)})
	return {"unix": Time.get_unix_time_from_system(), "phys_frames": Engine.get_physics_frames(), "bodies": cands.size(),
		"fast": fast.slice(0, TOP_N), "nonfinite": bad, "rocks": rocks}

func write_now() -> Dictionary:
	var d := snapshot()
	if FileAccess.file_exists(PATH): DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH), ProjectSettings.globalize_path(PREV))
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(d)); f.close(); writes += 1
	return d
