extends Node
## PHYSICS DEBUG OVERLAY (gap list #10 — "every future physics pass gets faster; ownership bugs become visible").
## Local only (each player toggles their own): desktop F3 · Settings ▸ Build ▸ "Physics debug" · Iris: `physdebug`.
## Draws, for every prop near the camera:
##   · its collision shape as a wireframe, coloured by WHO SIMULATES IT — green = me, white = the server,
##     orange = another player; blue = asleep; magenta = being held
##   · a yellow velocity arrow (0.2 s of travel) and, while held, a red line to where the hold spring is pulling it
##   · joints (hinges, ropes, ragdoll) as cyan lines between the two bodies
## plus a readout pinned in front of the camera: fps, props (awake / mine / held), the impact system's active set, and the per-system µs costs from PerfStats.

const _PERF = preload("res://scripts/perf_stats.gd")
const RADIUS := 20.0
var on := false
var _mesh: ImmediateMesh
var _mi: MeshInstance3D
var _label: Label3D
var _joints: Array = []
var _joint_t := 0.0
var _vcount := 0
var _verts := 0                         ## line vertices drawn last frame (tests read it)

func toggle(v = null) -> bool:
	on = (not on) if v == null else bool(v)
	if on: _ensure()
	elif _mi:
		_mi.queue_free(); _mi = null
		if is_instance_valid(_label): _label.queue_free()
		_label = null
	return on

func _ensure() -> void:
	if _mi: return
	_mesh = ImmediateMesh.new()
	_mi = MeshInstance3D.new(); _mi.mesh = _mesh; _mi.top_level = true
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.vertex_color_use_as_albedo = true
	m.no_depth_test = true; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mi.material_override = m
	add_child(_mi)
	_joint_t = 0.0

func _process(delta: float) -> void:
	if not on: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: cam = _fallback_cam()
	if cam == null: return
	_ensure()
	if not is_instance_valid(_label) or _label.get_parent() != cam:
		if is_instance_valid(_label): _label.queue_free()
		_label = Label3D.new(); _label.pixel_size = 0.0006; _label.font_size = 28; _label.outline_size = 6; TextBoard.exempt(_label, "debug")
		_label.no_depth_test = true; _label.fixed_size = false; _label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP; _label.modulate = Color(0.85, 1.0, 0.9)
		_label.position = Vector3(-0.32, 0.17, -0.6)
		cam.add_child(_label)
	_mesh.clear_surfaces(); _vcount = 0
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var me := Props.my_id()
	var eye := cam.global_position
	var n := 0; var mine := 0; var asleep := 0; var held := 0
	for p in Props._props.values():
		if not is_instance_valid(p) or not (p is RigidBody3D): continue
		n += 1
		if p.owner_peer == me: mine += 1
		if p.sleeping: asleep += 1
		var is_held: bool = p.has_method("is_picked_up") and p.is_picked_up() or p.desktop_held
		if is_held: held += 1
		if p.global_position.distance_to(eye) > RADIUS: continue
		var c := Color(1, 1, 1, 0.8)
		if p.owner_peer == me and me != 1: c = Color(0.3, 1.0, 0.4, 0.9)
		elif p.owner_peer != 1: c = Color(1.0, 0.6, 0.15, 0.9)
		if p.sleeping: c = Color(0.35, 0.55, 1.0, 0.7)
		if is_held: c = Color(1.0, 0.3, 0.9, 1.0)
		_shape(p, c)
		var v: Vector3 = p.linear_velocity
		if v.length() > 0.05: _arrow(p.global_position, p.global_position + v * 0.2, Color(1, 0.9, 0.2))
		if is_held and p.get("_grab_driver") and is_instance_valid(p._grab_driver):
			_line(p.global_position, p._grab_driver.global_position, Color(1, 0.15, 0.15))
	_joint_t -= delta
	if _joint_t <= 0.0:
		_joint_t = 2.0
		_joints = get_tree().root.find_children("*", "Joint3D", true, false)
	for j in _joints:
		if not is_instance_valid(j) or not j.is_inside_tree(): continue
		var a = j.get_node_or_null(j.node_a); var b = j.get_node_or_null(j.node_b)
		var pa: Vector3 = a.global_position if a is Node3D else j.global_position
		var pb: Vector3 = b.global_position if b is Node3D else j.global_position
		if pa.distance_to(eye) > RADIUS: continue
		_line(pa, j.global_position, Color(0.2, 0.95, 1.0)); _line(j.global_position, pb, Color(0.2, 0.95, 1.0))
	_verts = _vcount
	_mesh.surface_end()
	var t := "PHYSICS DEBUG  (F3)\n"
	t += "fps %d   physics tick %d Hz   (Jolt leaves Godot's physics monitors at 0 — counts below are ours)\n" % [Engine.get_frames_per_second(), Engine.physics_ticks_per_second]
	t += "props %d   awake %d   mine %d   held %d   impacts-active %d   joints %d\n" % [n, n - asleep, mine, held, Impacts._active.size(), _joints.size()]
	t += "green=me  white=server  orange=other  blue=asleep  pink=held\n"
	var ks: Array = _PERF.avg.keys(); ks.sort()
	for k in ks: t += "%s %d us   " % [k, int(_PERF.avg[k])]
	_label.text = t

func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_vcount += 2
	_mesh.surface_set_color(c); _mesh.surface_add_vertex(a)
	_mesh.surface_set_color(c); _mesh.surface_add_vertex(b)

func _arrow(a: Vector3, b: Vector3, c: Color) -> void:
	_line(a, b, c)
	var d := (b - a); if d.length() < 0.01: return
	var side := d.cross(Vector3.UP); if side.length() < 0.001: side = d.cross(Vector3.RIGHT)
	side = side.normalized() * d.length() * 0.15
	_line(b, b - d * 0.2 + side, c); _line(b, b - d * 0.2 - side, c)

func _circle(xf: Transform3D, r: float, axis: int, c: Color, off := Vector3.ZERO) -> void:
	var prev := Vector3.ZERO
	for i in 17:
		var a := TAU * i / 16.0
		var l := Vector3(cos(a) * r, sin(a) * r, 0) if axis == 2 else (Vector3(cos(a) * r, 0, sin(a) * r) if axis == 1 else Vector3(0, cos(a) * r, sin(a) * r))
		var w := xf * (l + off)
		if i > 0: _line(prev, w, c)
		prev = w

## every collision shape the body owns (boxes, spheres, cylinders, capsules; hulls as their AABB)
func _shape(body: RigidBody3D, c: Color) -> void:
	for cs in body.get_children():
		if not (cs is CollisionShape3D) or cs.disabled or cs.shape == null: continue
		var xf: Transform3D = cs.global_transform
		var s: Shape3D = cs.shape
		if s is BoxShape3D: _box(xf, s.size * 0.5, c)
		elif s is SphereShape3D:
			for ax in 3: _circle(xf, s.radius, ax, c)
		elif s is CylinderShape3D or s is CapsuleShape3D:
			var h: float = s.height * 0.5
			_circle(xf, s.radius, 1, c, Vector3(0, h, 0)); _circle(xf, s.radius, 1, c, Vector3(0, -h, 0))
			for k in 4:
				var a := TAU * k / 4.0
				_line(xf * Vector3(cos(a) * s.radius, h, sin(a) * s.radius), xf * Vector3(cos(a) * s.radius, -h, sin(a) * s.radius), c)
		elif s is ConvexPolygonShape3D:
			var bb := AABB()
			for i in s.points.size():
				bb = AABB(s.points[i], Vector3.ZERO) if i == 0 else bb.expand(s.points[i])
			_box(xf * Transform3D(Basis(), bb.get_center()), bb.size * 0.5, c)

func _box(xf: Transform3D, e: Vector3, c: Color) -> void:
	var p := []
	for i in 8: p.append(xf * Vector3(e.x if i & 1 else -e.x, e.y if i & 2 else -e.y, e.z if i & 4 else -e.z))
	for pair in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		_line(p[pair[0]], p[pair[1]], c)

## no camera (my headless body): a stand-in at the player's eyes so the overlay still runs (tests)
func _fallback_cam() -> Camera3D:
	var c := get_node_or_null("_DbgCam") as Camera3D
	if c == null:
		c = Camera3D.new(); c.name = "_DbgCam"; add_child(c)
	var w = Net.world
	var pl = w.player if w else null
	c.global_position = pl.global_position + Vector3(0, 1.6, 0) if pl is Node3D else Vector3(0, 1.6, 0)
	return c

func stats() -> Dictionary:
	return {"on": on, "line_vertices": _verts, "text": _label.text if is_instance_valid(_label) else ""}
