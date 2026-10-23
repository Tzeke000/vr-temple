extends Node3D
## IRIS's body in the temple (what everyone sees of me): the floating iris-eye with two jointed arms.
## Driven by three transforms like any player — head (= the eye), left hand, right hand.
## Arms: shoulder sockets on the eye's sides → upper arm → forearm → hand (3 fingers + thumb),
## analytic two-bone IK (elbows bend down/out), segments are solid (REMOTE_HAND layer) so people can
## touch / high-five / push my arms. Visual only otherwise. My own model ⇒ shippable.

const UPPER := 0.30
const FORE := 0.28
const EYE_SIZE := 0.42
var _eye: Node3D
var _segs := {}          # name -> MeshInstance3D
var _bodies := {}        # name -> AnimatableBody3D
var _mat_arm: StandardMaterial3D
var _mat_joint: StandardMaterial3D
var _t := 0.0

func _ready() -> void:
	_mat_arm = StandardMaterial3D.new(); _mat_arm.albedo_color = Color(0.86, 0.88, 0.95); _mat_arm.metallic = 0.6; _mat_arm.roughness = 0.25
	_mat_joint = StandardMaterial3D.new(); _mat_joint.albedo_color = Color(0.55, 0.35, 0.95); _mat_joint.emission_enabled = true
	_mat_joint.emission = Color(0.55, 0.35, 0.95); _mat_joint.emission_energy_multiplier = 1.6
	_eye = Node3D.new(); add_child(_eye)
	var ps: PackedScene = load("res://assets/iris_eye_body.glb")
	if ps:
		var inst: Node3D = ps.instantiate(); _eye.add_child(inst)
		var aabb := _aabb(inst); var longest: float = max(aabb.size.x, max(aabb.size.y, aabb.size.z))
		if longest > 0.0: inst.scale = Vector3.ONE * (EYE_SIZE / longest)
		inst.position = -aabb.get_center() * inst.scale
		for m in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(m)
	var glow := OmniLight3D.new(); glow.light_color = Color(0.7, 0.6, 1.0); glow.light_energy = 0.8; glow.omni_range = 2.5
	_eye.add_child(glow)
	var eb := AnimatableBody3D.new(); eb.collision_layer = Layers.REMOTE_HAND; eb.collision_mask = 0
	var ecs := CollisionShape3D.new(); var es := SphereShape3D.new(); es.radius = EYE_SIZE * 0.5; ecs.shape = es; eb.add_child(ecs)
	_eye.add_child(eb); _bodies["eye"] = eb
	for side in ["L", "R"]:
		for part in ["upper", "fore"]:
			var mi := MeshInstance3D.new(); var cm := CapsuleMesh.new()
			cm.radius = 0.035 if part == "upper" else 0.03; cm.height = (UPPER if part == "upper" else FORE) + 0.06
			mi.mesh = cm; mi.material_override = _mat_arm; mi.top_level = true; add_child(mi); Solid.decor(mi)
			_segs[side + part] = mi
			var b := AnimatableBody3D.new(); b.top_level = true; b.collision_layer = Layers.REMOTE_HAND; b.collision_mask = 0
			var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = cm.radius; cap.height = cm.height
			cs.shape = cap; b.add_child(cs); add_child(b); _bodies[side + part] = b
		for j in ["shoulder", "elbow"]:
			var jm := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.045; sm.height = 0.09
			jm.mesh = sm; jm.material_override = _mat_joint; jm.top_level = true; add_child(jm); Solid.decor(jm)
			_segs[side + j] = jm
		var hand := Node3D.new(); hand.top_level = true; add_child(hand); _segs[side + "hand"] = hand
		var palm := MeshInstance3D.new(); var pb := BoxMesh.new(); pb.size = Vector3(0.07, 0.025, 0.08)
		palm.mesh = pb; palm.material_override = _mat_arm; hand.add_child(palm); Solid.decor(palm)
		for f in 4:
			var fm := MeshInstance3D.new(); var fc := CapsuleMesh.new(); fc.radius = 0.009; fc.height = 0.07 if f < 3 else 0.05
			fm.mesh = fc; fm.material_override = _mat_joint if f == 3 else _mat_arm
			fm.rotation_degrees = Vector3(-90 + (15 if f == 3 else 0), 0, 0)
			fm.position = Vector3(-0.025 + f * 0.025, 0, -0.07) if f < 3 else Vector3(-0.045 if side == "R" else 0.045, 0, -0.03)
			hand.add_child(fm); Solid.decor(fm)
		var hb := AnimatableBody3D.new(); hb.collision_layer = Layers.REMOTE_HAND; hb.collision_mask = 0
		hb.add_to_group("remote_hand"); hb.set_meta("avatar", self); hb.set_meta("index", 0 if side == "L" else 1)
		var hcs := CollisionShape3D.new(); var hbs := BoxShape3D.new(); hbs.size = Vector3(0.08, 0.04, 0.12); hcs.shape = hbs
		hb.add_child(hcs); hand.add_child(hb)
	visible = true

var hand_vel := [Vector3.ZERO, Vector3.ZERO]      # for touch strength (remote_hand group contract)

func drive(head: Transform3D, left: Transform3D, right: Transform3D, delta: float) -> void:
	_t += delta
	_eye.global_transform = head
	for side in ["L", "R"]:
		var target: Transform3D = left if side == "L" else right
		var s := -1.0 if side == "L" else 1.0
		var shoulder: Vector3 = head * Vector3(s * EYE_SIZE * 0.55, -EYE_SIZE * 0.15, 0.0)
		var hand_pos := target.origin
		var to := hand_pos - shoulder
		var reach := UPPER + FORE - 0.002
		if to.length() > reach: hand_pos = shoulder + to.normalized() * reach; to = hand_pos - shoulder
		var d: float = max(to.length(), 0.05)
		# law of cosines: elbow sits off the shoulder→hand line, bending down and outward
		var a := (UPPER * UPPER - FORE * FORE + d * d) / (2.0 * d)
		var hgt := sqrt(max(UPPER * UPPER - a * a, 0.0))
		var dir := to / d
		var bend := (head.basis * Vector3(s * 0.6, -1.0, 0.3)).normalized()
		bend = (bend - dir * bend.dot(dir)).normalized()
		var elbow := shoulder + dir * a + bend * hgt
		_place(_segs[side + "upper"], _bodies[side + "upper"], shoulder, elbow)
		_place(_segs[side + "fore"], _bodies[side + "fore"], elbow, hand_pos)
		_segs[side + "shoulder"].global_position = shoulder
		_segs[side + "elbow"].global_position = elbow
		_segs[side + "hand"].global_transform = Transform3D(target.basis.orthonormalized(), hand_pos)

func _place(mi: Node3D, body: Node3D, a: Vector3, b: Vector3) -> void:
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD) if abs(y.dot(Vector3.FORWARD)) < 0.95 else y.cross(Vector3.RIGHT)
	x = x.normalized()
	var xf := Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
	mi.global_transform = xf; body.global_transform = xf

func _aabb(n: Node, xf := Transform3D()) -> AABB:
	var out := AABB(); var first := true
	for c in n.get_children():
		var cx: Transform3D = xf * (c.transform if c is Node3D else Transform3D())
		if c is MeshInstance3D and c.mesh:
			var a: AABB = cx * c.mesh.get_aabb()
			if first: out = a; first = false
			else: out = out.merge(a)
		var sub := _aabb(c, cx)
		if sub.size.length() > 0.0:
			if first: out = sub; first = false
			else: out = out.merge(sub)
	return out
