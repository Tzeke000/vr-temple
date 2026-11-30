extends Node3D
## FLOOR LEVER (Zeke's Meshy "conduit floor lever", 10-24): the BASE is fixed to the floor; the ARM is a synced, jointed prop on
## a real hinge (pull it by its handle — the hinge decides how it moves); the PISTON (blue/white cylinder) is visual only and
## re-aims + stretches every frame between its base ring and its pin on the arm, so it telescopes as the arm swings.
## Two DETENTS: past the middle an over-centre spring drives it to the nearer end stop (a clunk there), so it's always clearly
## OFF (leaning away) or ON (pulled toward you). `on` has hysteresis; signal `toggled(on)`. Every peer reads the same synced
## arm, so everyone agrees whether it's thrown. Mesh split + measurements: world_objects/floor_lever/build_floor_lever.py.
signal toggled(on: bool)
const GLB := "res://props/floor_lever/floor_lever.glb"
const HINGE := Vector3(0, 0.424, -0.158)        ## in my frame (build meta, Blender (x, y, z) → Godot (x, z, −y))
const PISTON_A := Vector3(0, 0.381, 0.003)       ## piston's base ring (its origin)
const PISTON_B := Vector3(0, 0.810, 0.137)       ## where the piston pins onto the arm, at the MODELLED pose (= ON)
const GRIP := Vector3(0, 0.536, 0.563)           ## the handle, in the arm's frame
const THROW_DEG := 60.0                         ## OFF (leaning away) → ON (pulled toward you, the modelled pose)
const DETENT_NM := 7.0
const DAMP_NMS := 1.5
var id := "lever"
var arm: RigidBody3D
var base: StaticBody3D
var joint: HingeJoint3D
var on := false
var _piston: Node3D
var _d0: Vector3

func _ready() -> void:
	base = StaticBody3D.new(); base.name = "LeverBase"; add_child(base)
	var inst: Node3D = load(GLB).instantiate(); base.add_child(inst)
	for c in inst.get_children():
		if c.name == "lever_arm": inst.remove_child(c); c.free()
		elif c.name == "lever_piston": _piston = c
		elif str(c.name).begins_with("COL_lever_base") and c is MeshInstance3D:
			var hull := (c as MeshInstance3D).mesh.create_convex_shape(true, true)
			var cs := CollisionShape3D.new(); cs.shape = hull; cs.transform = c.transform; base.add_child(cs)
			inst.remove_child(c); c.free()
		elif c is MeshInstance3D: Solid.decor(c)
	if _piston:
		_piston.get_parent().remove_child(_piston); add_child(_piston); _piston.position = PISTON_A; Solid.decor(_piston)
	_d0 = PISTON_B - PISTON_A
	base.set_meta("surface", "metal")
	arm = RigidBody3D.new(); arm.set_script(load("res://scripts/prop.gd"))
	arm.prop_id = id + "_arm"; arm.model_path = GLB; arm.model_part = "lever_arm"
	arm.material_name = "metal"; arm.mass_kg = 3.0; arm.set("mass_why", "a hollow lever arm (a solid steel bar would be ~40 kg)"); arm.jointed = true
	arm.grips = [{"at": GRIP, "curl": Vector2(0.95, 0.9), "reach": 0.14}]
	arm.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-THROW_DEG)), HINGE)       # starts OFF (leaning away)
	add_child(arm); Props.register(arm)
	arm.angular_damp = 0.5
	joint = HingeJoint3D.new()
	var z := Vector3.RIGHT; var xx := Vector3.UP.cross(z).normalized()
	joint.transform = Transform3D(Basis(xx, z.cross(xx), z), HINGE)
	add_child(joint)
	joint.node_a = joint.get_path_to(base); joint.node_b = joint.get_path_to(arm)
	joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# limits count from the pose at creation (OFF), and this hinge's angle runs OPPOSITE to Rx (measured: [0, 60] let it fall
	# backwards to −120°) — so OFF → ON is [−60°, 0]
	joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-THROW_DEG))
	joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.0)

## how far it's thrown: 0 = OFF … THROW_DEG = ON
func throw_deg() -> float:
	var rel: Basis = global_basis.orthonormalized().inverse() * arm.global_basis.orthonormalized()
	return rad_to_deg(atan2(rel.y.z, rel.y.y)) + THROW_DEG

func _physics_process(_delta: float) -> void:
	if arm == null: return
	var a := throw_deg()
	if not on and a > THROW_DEG * 0.75:
		on = true; Impacts.play(arm.global_position, "metal", 2.5, 0.35, 0.05); toggled.emit(true)
	elif on and a < THROW_DEG * 0.25:
		on = false; Impacts.play(arm.global_position, "metal", 2.5, 0.35, 0.05); toggled.emit(false)
	# the over-centre detent spring, on whichever peer simulates the arm (everyone else follows its transform)
	if arm.freeze or (Net.online() and arm.owner_peer != Props.my_id()): return
	var ax: Vector3 = global_basis.x.normalized()
	var w: float = arm.angular_velocity.dot(ax)
	var t: float = DETENT_NM * (1.0 if a > THROW_DEG * 0.5 else -1.0)
	if (a < 1.0 and t < 0.0 or a > THROW_DEG - 1.0 and t > 0.0) and abs(w) < 0.05: return    # resting on a stop: let it sleep
	PhysSafe.torque(arm, ax * (t - DAMP_NMS * w), "floor_lever.gd:_physics_process")

func _process(_delta: float) -> void:
	if _piston == null or arm == null: return
	var b: Vector3 = to_local(arm.global_transform * (PISTON_B - HINGE))
	var d: Vector3 = b - PISTON_A
	var k: float = d.length() / max(_d0.length(), 1e-4)
	var d0n := _d0.normalized(); var dn := d.normalized()
	var R := Basis()
	var ax := d0n.cross(dn)
	if ax.length() > 1e-6: R = Basis(ax.normalized(), d0n.angle_to(dn))
	var S := Basis(Vector3.RIGHT + d0n * (k - 1.0) * d0n.x, Vector3.UP + d0n * (k - 1.0) * d0n.y, Vector3.BACK + d0n * (k - 1.0) * d0n.z)
	_piston.transform = Transform3D(R * S, PISTON_A)

func state() -> Dictionary:
	return {"on": on, "throw_deg": snappedf(throw_deg(), 0.1), "w": snappedf(arm.angular_velocity.length(), 0.01)}
