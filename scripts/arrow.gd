extends Node3D
## An ARROW in flight (research §4): flown here, not by Jolt — gravity + quadratic drag, the nose follows the velocity,
## and a ray sweeps the path every physics tick (at 45 m/s that's 0.5 m per tick; a rigid body would tunnel).
## The SHOOTER's copy judges hits (knock-down targets, pushing props it owns); every other peer flies the same arrow
## for the look. Sticks into things when fast enough and it hits roughly point-first; falls/ricochets otherwise.

const G := Vector3(0, -9.80665, 0)   # standard gravity (Earth)
const MASS := 0.03
const K_DRAG := 5e-5            # ½·ρ·Cd·A for a slim arrow (research §4)
const LEN := 0.72
const STICK_MIN := 8.0
const LIFE_S := 25.0
var vel := Vector3.ZERO
var shooter := 0                # peer id (0 = offline me)
var judge := false              # true on the shooter's copy
var exclude: Array[RID] = []
var _stuck := false
var _age := 0.0

static func make(parent: Node, from: Vector3, v: Vector3, judge_hits: bool, ex: Array[RID] = []) -> Node3D:
	var a := Node3D.new(); a.set_script(load("res://scripts/arrow.gd"))
	a.vel = v; a.judge = judge_hits; a.exclude = ex
	parent.add_child(a); a.global_position = from
	a._face()
	return a

func _ready() -> void:
	var shaft := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.004; cm.bottom_radius = 0.004; cm.height = LEN
	shaft.mesh = cm; shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, 0, LEN * 0.5)
	shaft.material_override = _m(Color(0.55, 0.4, 0.25)); add_child(shaft); Solid.decor(shaft)
	var tip := MeshInstance3D.new(); var tm := CylinderMesh.new(); tm.top_radius = 0.0; tm.bottom_radius = 0.008; tm.height = 0.05
	tip.mesh = tm; tip.rotation_degrees = Vector3(-90, 0, 0); tip.position = Vector3(0, 0, -0.02)
	var steel := _m(Color(0.6, 0.62, 0.66)); steel.metallic = 0.9; tip.material_override = steel; add_child(tip); Solid.decor(tip)
	for k in 3:                                                  # fletching
		var f := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = Vector3(0.002, 0.03, 0.09)
		f.mesh = b; f.position = Vector3(0, 0, LEN - 0.06); f.rotation = Vector3(0, 0, TAU * k / 3.0)
		f.material_override = _m(Color(0.9, 0.2, 0.25)); add_child(f); Solid.decor(f)

func _m(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.6; return m

func _face() -> void:
	if vel.length() > 0.1:
		look_at(global_position + vel, Vector3.UP if abs(vel.normalized().y) < 0.99 else Vector3.RIGHT)

func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LIFE_S: queue_free(); return
	if _stuck: return
	var from := global_position
	vel += G * delta - (K_DRAG / MASS) * vel.length() * vel * delta
	var to := from + vel * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.PROPS | Layers.REMOTE_HAND)
	q.exclude = exclude
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty():
		global_position = to; _face(); return
	global_position = h.position
	var spd := vel.length()
	if judge and OS.get_environment("IRIS_ARROWDBG") != "": print("[arrowdbg] hit %s at %s speed %.1f" % [str(h.collider.name if h.collider else "?") + "/" + str(h.collider.get_parent().name if h.collider and h.collider.get_parent() else ""), h.position, spd])
	var col: Object = h.collider
	if judge:
		if col and col.has_meta("range_target"):
			var rg = _range()
			if rg: rg.hit(int(col.get_meta("range_target")), MASS * spd, "arrow")
		elif col is RigidBody3D and "prop_id" in col and (not Net.online() or col.owner_peer == Props.my_id()):
			col.apply_impulse(vel * MASS, h.position - col.global_position)
	if col is RigidBody3D and col.has_meta("ragdoll") and (not Net.online() or Net.is_server) and not col.freeze:
		col.apply_impulse(vel * MASS * 2.0, h.position - col.global_position)     # the dummy: whoever simulates it (the server)
		var rd = col.get_parent()
		if rd and rd.has_method("hit"): rd.hit(MASS * spd, h.position)
	var n: Vector3 = h.normal
	var head_on: float = -vel.normalized().dot(n)
	var hard: bool = col is RigidBody3D and "material_name" in col and col.material_name in ["stone", "metal", "glass"]
	if spd > STICK_MIN and head_on > 0.5 and not hard:
		_stuck = true
		var depth: float = clamp((spd - STICK_MIN) * 0.003, 0.01, 0.12)
		global_position += vel.normalized() * depth
		if col is Node3D: reparent(col, true)                     # rides along (a target falling over carries it)
	else:
		vel = (vel - 2.0 * vel.dot(n) * n) * 0.3                  # a glancing / weak hit: bounce off, weaker
		global_position += n * 0.01

func _range():
	return Net.world.get_node_or_null("ShootingRange") if Net.world else null
