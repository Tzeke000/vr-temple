extends Node3D
## A PHYSICAL ROPE (gap list: ropes; research real_physics §7 — Verlet ropes are visual only, so a rope that CARRIES
## weight is a chain of short rigid segments joined by pins: real slack, swing and bending). Drawn as one smooth tube
## through the joints (the segments themselves are invisible). Segments are local physics on every peer: whatever
## they hang between (a static beam, a synced prop like the punching bag) is what everyone agrees on.
@export var top: Vector3                    ## anchor point (world)
@export var length := 1.6
@export var segments := 8
@export var radius := 0.018
@export var color := Color(0.78, 0.7, 0.52)
var anchor_body: PhysicsBody3D               ## what the top is pinned to (a StaticBody3D)
## A HEAVY load (the 25 kg bag) on light rope links is a 400:1 mass ratio — Jolt's solver can't hold it (the rope stretched
## 1.2 → 1.9 m and the bag hit the floor; research: keep ratios < 10:1). So for a weight-bearing rope the load hangs on ONE
## real pin at the rope's length (a true pendulum: swings, spins, the rope stays taut) and the rope is drawn along it.
@export var weight_bearing := false
var _end_local := Vector3.ZERO
var end_body: PhysicsBody3D                  ## what the bottom is pinned to (e.g. the bag prop) — or null (a free end)
var links: Array[RigidBody3D] = []
var _im: ImmediateMesh
var _mi: MeshInstance3D

func _ready() -> void:
	if weight_bearing and end_body:
		# (10-26, field test "rigid rods"): a real ROPE on the load — prop.gd's one-sided constraint: taut it holds the load at
		# `length` from the anchor (swings + twists like a pendulum), slack it lets go (punch the bag UP and it rises and falls)
		_end_local = end_body.global_transform.affine_inverse() * (top + Vector3(0, -length, 0))
		if "ropes" in end_body: end_body.ropes.append({"anchor": top, "local": _end_local, "len": length})
		else: _pin(anchor_body, end_body, top)
		_make_mesh(); return
	var seg := length / segments
	var prev: PhysicsBody3D = anchor_body
	for k in segments:
		var b := RigidBody3D.new()
		var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = radius; cap.height = max(seg, radius * 2.2)
		cs.shape = cap; b.add_child(cs)
		b.mass = 0.08 * seg / 0.2                                  # a stout rope ≈ 0.4 kg/m
		b.collision_layer = Layers.PROPS; b.collision_mask = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.MY_HANDS | Layers.REMOTE_HAND
		b.angular_damp = 2.0; b.linear_damp = 0.3                  # rope internal friction (and no jitter)
		b.continuous_cd = true
		add_child(b)
		b.global_position = top + Vector3(0, -seg * (k + 0.5), 0)
		links.append(b)
		_pin(prev, b, top + Vector3(0, -seg * k, 0))
		prev = b
	if end_body: _pin(links.back(), end_body, top + Vector3(0, -length, 0))
	for i in links.size():                                         # neighbours don't collide (they're joined)
		for j in range(i + 1, min(i + 3, links.size())): links[i].add_collision_exception_with(links[j])
		if end_body: links[i].add_collision_exception_with(end_body)
	_make_mesh()

func _make_mesh() -> void:
	_im = ImmediateMesh.new(); _mi = MeshInstance3D.new(); _mi.mesh = _im
	# (10-26) a real twisted-fibre rope texture (ambientCG Rope001, CC0) — world-triplanar: the mesh is built in world space
	var m: StandardMaterial3D = PBR.mat("rope", 0.06, color.lightened(0.15)) if ResourceLoader.exists("res://textures/rope/diff.jpg") else StandardMaterial3D.new()
	if m.albedo_texture == null: m.albedo_color = color; m.roughness = 0.95
	_mi.material_override = m
	_mi.top_level = true; add_child(_mi); Solid.decor(_mi)
	_rebuild.call_deferred()        # (hitch-1111) the first surface (+ its pipelines) now, at the build, under the loading cover

func _pin(a: PhysicsBody3D, b: PhysicsBody3D, at: Vector3) -> void:
	var j := PinJoint3D.new(); add_child(j); j.global_position = at
	j.node_a = j.get_path_to(a); j.node_b = j.get_path_to(b)

## the rope's centre line: anchor → every joint → the end
func points() -> PackedVector3Array:
	var pts := PackedVector3Array(); pts.append(top)
	if weight_bearing and end_body:
		var e: Vector3 = end_body.global_transform * _end_local
		var d := top.distance_to(e)
		var sag := 0.5 * sqrt(maxf(length * length - d * d, 0.0))   # slack: it hangs in a curve instead of a rod
		for k in range(1, 9):
			var t := k / 8.0
			pts.append(top.lerp(e, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t))
		return pts
	var seg := length / segments
	for b in links: pts.append(b.global_transform * Vector3(0, -seg * 0.5, 0))
	return pts

## (hitch-1111, VR-226) the tube is re-made only when the rope MOVED: at rest (most of the time) the same surface was rebuilt
## and re-uploaded every frame (a new mesh surface = pipeline lookups each frame; rs4bisect_1108 saw one 74 ms call)
var _last_pts := PackedVector3Array()
func _process(_d: float) -> void:
	_rebuild()

func _rebuild() -> void:
	if _im == null: return
	var p := points()
	if p.size() < 2: return
	if p.size() == _last_pts.size():
		var same := true
		for i in p.size():
			if not p[i].is_equal_approx(_last_pts[i]): same = false; break
		if same: return
	_last_pts = p
	_im.clear_surfaces(); _im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 6
	for i in p.size() - 1:
		var a := p[i]; var b := p[i + 1]
		var ax := (b - a).normalized()
		if ax.length_squared() < 1e-8: continue
		var u := ax.cross(Vector3.RIGHT if abs(ax.x) < 0.9 else Vector3.FORWARD).normalized(); var v := ax.cross(u)
		for k in SIDES:
			var t0 := TAU * k / SIDES; var t1 := TAU * (k + 1) / SIDES
			var o0 := (u * cos(t0) + v * sin(t0)) * radius; var o1 := (u * cos(t1) + v * sin(t1)) * radius
			_im.surface_set_normal(o0.normalized()); _im.surface_add_vertex(a + o0)
			_im.surface_set_normal(o1.normalized()); _im.surface_add_vertex(a + o1)
			_im.surface_set_normal(o0.normalized()); _im.surface_add_vertex(b + o0)
			_im.surface_set_normal(o1.normalized()); _im.surface_add_vertex(a + o1)
			_im.surface_set_normal(o1.normalized()); _im.surface_add_vertex(b + o1)
			_im.surface_set_normal(o0.normalized()); _im.surface_add_vertex(b + o0)
	_im.surface_end()
