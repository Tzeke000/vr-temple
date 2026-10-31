extends Node3D
## An ARROW in flight (research §4): flown here, not by Jolt — gravity + quadratic drag, the nose follows the velocity,
## and a ray sweeps the path every physics tick (at 45 m/s that's 0.5 m per tick; a rigid body would tunnel).
## The SHOOTER's copy judges hits (knock-down targets, pushing props it owns); every other peer flies the same arrow
## for the look. Sticks into things when fast enough and it hits roughly point-first; falls/ricochets otherwise.

const G := Vector3(0, -9.80665, 0)   # standard gravity (Earth)
const MASS := 0.03
const K_DRAG := 6.0e-5          # ½·ρ·Cd·A — FREE-FLIGHT measured drag (Meyer arXiv 1511.02250: Cd ≈ 1.94; chronographs lose
                                # ~5 fps per 10 yd). Wind-tunnel 5e-5 read low. research/bow_real_physics_2026-10-26.md §5
const S_TIP := 0.6              # a field point vs the dagger point (research: field point 0.6 in flesh, bodkin 0.5)
const MAX_IN := 0.40            # never deeper than about half the shaft
const Pierce = preload("res://scripts/pierce.gd")
const LEN := 0.72
const STICK_MIN := 8.0
const LIFE_S := 25.0
var vel := Vector3.ZERO
var shooter := 0                # peer id (0 = offline me)
var judge := false              # true on the shooter's copy
var exclude: Array[RID] = []
var _stuck := false
var _age := 0.0
var last_hit := {}              ## (tests) what it struck + how deep
var track := PackedVector3Array()   ## (tests, judge copy only) its flight path, one point per tick, capped

static var newest: Node3D = null        ## (tests) the last arrow loosed — a stuck one rides its target, so it can't be found by parent

static func make(parent: Node, from: Vector3, v: Vector3, judge_hits: bool, ex: Array[RID] = []) -> Node3D:
	var a := Node3D.new(); a.set_script(load("res://scripts/arrow.gd"))
	if judge_hits: newest = a
	a.vel = v; a.judge = judge_hits; a.exclude = ex
	parent.add_child(a); a.global_position = from
	a._face()
	return a

func _ready() -> void:
	# round 3: Zeke's Meshy target arrow (nock +Z here, tip at my origin −Z), scaled to my LEN
	var m: Node3D = load("res://props/arrow/arrow.glb").instantiate()
	for c in m.find_children("COL_*", "MeshInstance3D", true, false): c.queue_free()
	var k := LEN / 0.78
	m.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3.ONE * k), Vector3(0, 0, LEN * 0.5))
	add_child(m); Solid.decor(m)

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
	if judge and track.size() < 600: track.append(from)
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
	# STICK by the same energy model as the blades (pierce.gd): E = ½·m·v² against the material's break-in energy E0 and
	# resistance R, scaled by the point's bluntness; stone / glass / ceramic / ice never take it (10-27, replaces a fixed
	# 8 m/s threshold + made-up depth). A 52 m/s arrow (40 J) ≈ 6 cm into pine, ~15 cm into a soft bag; bounces off stone.
	var row: Array = Pierce.row(Pierce.mat_of(col, h.position, h.get("normal")))
	var E: float = 0.5 * MASS * spd * spd
	var bites: bool = head_on > 0.5 and float(row[0]) >= 0.0 and E > float(row[0]) * S_TIP
	if bites:
		_stuck = true
		var depth: float = clampf((E - float(row[0]) * S_TIP) / (float(row[1]) * S_TIP), 0.005, MAX_IN)
		last_hit = {"mat": Pierce.mat_of(col, h.position, h.get("normal")), "E": snappedf(E, 0.1), "depth": snappedf(depth, 0.001)}
		global_position += vel.normalized() * depth
		if col is Node3D: reparent(col, true)                     # rides along (a target falling over carries it)
	else:
		vel = (vel - 2.0 * vel.dot(n) * n) * 0.3                  # a glancing / weak hit: bounce off, weaker
		global_position += n * 0.01

func _range():
	return Net.world.get_node_or_null("ShootingRange") if Net.world else null
