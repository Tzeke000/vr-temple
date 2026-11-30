extends Node3D
## THE GYROSCOPE (Zeke's Meshy "ancient futuristic gyroscope", 10-24): a real NESTED GIMBAL on a stand.
##   OUTER  ring turns about the vertical axle (its top/bottom caps sit on the stand's post)        — yaw
##   MIDDLE ring turns inside it about the outer's side bosses (X)                                 — pitch
##   INNER  ring turns inside that about the front–back axis (Z)                                   — roll
##   CORE   (the blue egg + its halos) spins about its own vertical axis inside the inner ring      — yaw
## Each is a synced, JOINTED prop on a Jolt hinge with almost no damping, so a strike keeps it spinning on its own
## momentum for a long time; grab one and the hinge decides how it moves. The rings interpenetrate by design, so they
## never collide with each other — everything else (hands, props, arrows) hits them. Mesh: one Meshy cage split into
## 4 nested shells in Blender (world_objects/gyroscope/build_gyroscope.py); colliders = COL_<ring>_* convex chunks.
## Grabbing any ring CLAIMS the others (MP), so the whole gimbal is simulated on one machine while you play with it.
const GLB := "res://props/gyroscope/gyroscope.glb"
const CENTER_Y := 1.3                    ## centre of the orb above my origin (the floor)
const R_OUTER := 0.265                   ## the outer shell's axle caps (top/bottom) are this far from the centre
const PARTS := ["outer", "middle", "inner", "core"]
const AXES := [Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3.UP]
const KG := {"outer": 2.4, "middle": 1.6, "inner": 1.1, "core": 0.7}   ## bronze bands (a solid ring of this size ~2–3 kg)
const R_BAND := {"outer": 0.25, "middle": 0.205, "inner": 0.175, "core": 0.07}   ## mean radius of each shell's bands (m)
const SPIN_DAMP := 0.04                  ## 1/s: bearings + air — a hard strike spins for most of a minute
var id_prefix := "relic_gyro_"
var rings := {}                          ## part -> prop
var joints := {}                         ## part -> HingeJoint3D

func _ready() -> void:
	var stone := PBR.mat("sandstone", 1.5, Color(0.7, 0.66, 0.6))
	var bronze := StandardMaterial3D.new(); bronze.albedo_color = Color(0.45, 0.33, 0.18); bronze.metallic = 0.9; bronze.roughness = 0.35
	# the stand: a stone plinth + a bronze post up to the outer ring's bottom axle cap
	var plinth := MeshInstance3D.new(); var pb := CylinderMesh.new(); pb.top_radius = 0.26; pb.bottom_radius = 0.32; pb.height = 0.55
	plinth.mesh = pb; plinth.position = Vector3(0, 0.275, 0); plinth.material_override = stone; add_child(plinth)
	var post_h: float = CENTER_Y - R_OUTER - 0.55 + 0.02
	var post := MeshInstance3D.new(); var pm := CylinderMesh.new(); pm.top_radius = 0.022; pm.bottom_radius = 0.04; pm.height = post_h
	post.mesh = pm; post.position = Vector3(0, 0.55 + post_h * 0.5, 0); post.material_override = bronze; add_child(post)
	var stand := StaticBody3D.new(); stand.name = "GyroStand"; add_child(stand)
	var c1 := CollisionShape3D.new(); var s1 := CylinderShape3D.new(); s1.radius = 0.3; s1.height = 0.55; c1.shape = s1; c1.position = plinth.position; stand.add_child(c1)
	var c2 := CollisionShape3D.new(); var s2 := CylinderShape3D.new(); s2.radius = 0.03; s2.height = post_h - 0.03; c2.shape = s2
	c2.position = Vector3(0, 0.55 + (post_h - 0.03) * 0.5, 0); stand.add_child(c2)
	Solid.decor(plinth); Solid.decor(post)
	var centre := Vector3(0, CENTER_Y, 0)
	var parent_body: Node3D = stand
	for i in PARTS.size():
		var part: String = PARTS[i]
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = id_prefix + part; p.model_path = GLB; p.model_part = part
		p.material_name = "metal"; p.mass_kg = KG[part]; p.set("mass_why", "a thin brass ring (its hull pieces are grown to the 12 mm floor)"); p.jointed = true
		p.com_local = Vector3.ZERO                                  # balanced on its axle: the centre IS the centre of mass
		p.transform = Transform3D(Basis(), centre)
		add_child(p); Props.register(p)
		# SYMMETRIC inertia: Jolt derives it from the convex chunks, and Meshy's lopsided cage gave every ring products of
		# inertia — a spin about one ring's axis leaked into its parent through the hinge (a struck inner ring dragged the
		# middle one round). A real gimbal ring is balanced: a thin spherical shell, I = ⅔·m·r² about every axis.
		var kI: float = 0.4 if part == "core" else 2.0 / 3.0
		p.inertia = Vector3.ONE * kI * float(KG[part]) * pow(float(R_BAND[part]), 2)
		p.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; p.angular_damp = SPIN_DAMP
		p.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; p.linear_damp = 0.0
		rings[part] = p
		joints[part] = _hinge(parent_body, p, centre, AXES[i])
		parent_body = p
	for a in rings.values():                                        # nested rings pass through each other
		for b in rings.values():
			if a != b: a.add_collision_exception_with(b)
		a.add_collision_exception_with(stand)

func _hinge(a: Node3D, b: RigidBody3D, pivot: Vector3, axis: Vector3) -> HingeJoint3D:
	var j := HingeJoint3D.new()
	var z := axis.normalized()
	var x := (Vector3.UP if abs(z.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).cross(z).normalized()
	j.transform = Transform3D(Basis(x, z.cross(x), z), pivot)
	add_child(j)
	j.node_a = j.get_path_to(a); j.node_b = j.get_path_to(b)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, false)
	return j

## MP: whoever plays with one ring simulates the WHOLE gimbal. A ring I own hinged to rings the server owns (frozen copies on
## my machine) is LOCKED: turning the outer ring about its axle has to carry the middle one round, and a frozen middle can't
## go. So the moment any ring becomes mine (VR grab, desktop/bot grab, my thrown ball claiming it) I claim the rest.
func _physics_process(_delta: float) -> void:
	if not Net.online() or Net.is_server: return
	var me := Props.my_id()
	var mine := false
	for r in rings.values():
		if r.owner_peer == me: mine = true; break
	if not mine: return
	for r in rings.values():
		if r.owner_peer == 1: Props.claim_now(r)

## (tests + my body's senses) each ring's spin about ITS OWN hinge axis, rad/s, and how far its centre has drifted
func state() -> Dictionary:
	var out := {}
	for i in PARTS.size():
		var p = rings.get(PARTS[i])
		if p == null: continue
		var ax: Vector3 = (p.global_basis * AXES[i]).normalized() if i == 0 else (rings[PARTS[i - 1]].global_basis * AXES[i]).normalized()
		if i == 0: ax = (global_basis * AXES[0]).normalized()
		out[PARTS[i]] = {"w_axis": snappedf(p.angular_velocity.dot(ax), 0.01), "w": snappedf(p.angular_velocity.length(), 0.01),
			"drift_m": snappedf(p.global_position.distance_to(to_global(Vector3(0, CENTER_Y, 0))), 0.0001), "kg": snappedf(p.mass, 0.01),
			"sleeping": p.sleeping, "shapes": p.get_children().filter(func(c): return c is CollisionShape3D).size()}
	return out
