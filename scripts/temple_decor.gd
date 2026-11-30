extends Node3D
## TEMPLE DRESSING (Zeke's Meshy pieces, 10-24 round 3 "TTTT"). Children of the world, built in world coordinates:
##   WALL BRAZIERS  on the inner face of 8 columns (between the old wall torches): carved stone mount + bronze bowl with its
##                  stylised cyan energy fire (emissive) + torch_fire.gd's flame in CYAN + a flickering cyan light (no shadows)
##   LANTERNS       4 iron shepherd's-hook posts, a lantern HANGING on each by a pin joint: bump it and it swings; cyan
##                  crystal glow + a soft cyan light that swings with it (synced props: jointed, so you push, not lift)
##   FOUNTAIN       the tiered water fountain (fountain.gd: animated water, falling drops, buoyant basin) on the SW floor
##   BENCHES        3 stone benches round the fountain — static; Seats.gd makes their 0.46 m flat tops sittable
const P := "res://props/"
const FOUNTAIN_AT := Vector3(-9.0, 0, 20.5)
const LANTERN_POSTS := [[Vector3(-12.4, 0, 22.4), 0.9], [Vector3(-5.6, 0, 22.6), -0.9], [Vector3(-4.6, 0, 3.2), 2.3], [Vector3(4.6, 0, 3.2), -2.3]]
const HOOK_H := 2.1
var lanterns: Array = []
var braziers: Array = []
var fountain: Node3D

func _ready() -> void:
	_braziers()
	_fountain_and_benches()
	_lanterns()

func _static_glb(path: String, xf: Transform3D, name_: String) -> StaticBody3D:
	var sb := StaticBody3D.new(); sb.name = name_; sb.transform = xf; add_child(sb)
	var inst: Node3D = load(path).instantiate(); sb.add_child(inst)
	for c in inst.get_children():
		if str(c.name).begins_with("COL_") and c is MeshInstance3D:
			var cs := CollisionShape3D.new(); cs.shape = (c as MeshInstance3D).mesh.create_convex_shape(true, true); cs.transform = c.transform; sb.add_child(cs)
			inst.remove_child(c); c.free()
		elif c is MeshInstance3D: Solid.decor(c)
	sb.set_meta("surface", "stone")
	return sb

func _braziers() -> void:
	var W = get_parent()
	var n: int = W.COLUMN_COUNT if W and "COLUMN_COUNT" in W else 32
	var R: float = W.RING_RADIUS if W and "RING_RADIUS" in W else 28.0
	for i in n:
		if i % 4 != 2: continue
		var a := TAU * i / n
		var out := Vector3(cos(a), 0, sin(a))
		var at := out * (R - 0.73) + Vector3(0, 1.95, 0)                    # flush on the column's inner face
		var sb := _static_glb(P + "wall_brazier/wall_brazier.glb", Transform3D(Basis(Vector3.UP, atan2(-out.x, -out.z)), at), "Brazier%d" % i)
		var f := Node3D.new(); f.set_script(load("res://scripts/torch_fire.gd")); f.name = "Fire"
		f.cyan = true; f.seed = 100 + i; f.energy = 1.4; f.light_range = 7.0; f.position = Vector3(0, 0.26, 0.42)
		sb.add_child(f)
		braziers.append(sb)

func _fountain_and_benches() -> void:
	fountain = Node3D.new(); fountain.set_script(load("res://scripts/fountain.gd")); fountain.name = "Fountain"
	fountain.position = FOUNTAIN_AT; add_child(fountain)
	var k := 0
	for deg in [-140.0, 20.0, 100.0]:
		var a := deg_to_rad(deg)
		var at := FOUNTAIN_AT + Vector3(cos(a), 0, sin(a)) * 2.6
		var face := (FOUNTAIN_AT - at).normalized()                          # its long side faces the fountain
		_static_glb(P + "stone_bench/stone_bench.glb", Transform3D(Basis(Vector3.UP, atan2(face.x, face.z)), at), "Bench%d" % k)
		k += 1

func _lanterns() -> void:
	var iron := StandardMaterial3D.new(); iron.albedo_color = Color(0.1, 0.1, 0.11); iron.metallic = 0.8; iron.roughness = 0.45
	var j := 0
	for spec in LANTERN_POSTS:
		var base: Vector3 = spec[0]; var yaw: float = spec[1]
		var post := StaticBody3D.new(); post.name = "LanternPost%d" % j; post.transform = Transform3D(Basis(Vector3.UP, yaw), base); add_child(post)
		for part in [[Vector3(0.05, HOOK_H + 0.15, 0.05), Vector3(0, (HOOK_H + 0.15) * 0.5, 0)], [Vector3(0.04, 0.04, 0.55), Vector3(0, HOOK_H + 0.12, 0.26)],
				[Vector3(0.36, 0.05, 0.36), Vector3(0, 0.025, 0)]]:
			var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = part[0]; mi.mesh = bm; mi.position = part[1]; mi.material_override = iron
			post.add_child(mi); Solid.decor(mi)
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = part[0]; cs.shape = bs; cs.position = part[1]; post.add_child(cs)
		var hook: Vector3 = post.transform * Vector3(0, HOOK_H + 0.09, 0.5)
		var l := RigidBody3D.new(); l.set_script(load("res://scripts/prop.gd"))
		l.prop_id = "lantern_%d" % j; l.model_path = P + "hanging_lantern/hanging_lantern.glb"; l.material_name = "metal"; l.mass_kg = 2.5; l.set("mass_why", "a sheet-metal + glass lantern (hollow)")
		l.jointed = true; l.transform = Transform3D(Basis(Vector3.UP, yaw), hook)
		add_child(l); Props.register(l)
		l.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; l.angular_damp = 0.25
		l.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; l.linear_damp = 0.05
		l.add_collision_exception_with(post)
		var pin := PinJoint3D.new(); pin.position = hook; add_child(pin)
		pin.node_a = pin.get_path_to(post); pin.node_b = pin.get_path_to(l)
		var lt := OmniLight3D.new(); lt.name = "Glow"; lt.light_color = Color(0.35, 0.85, 1.0); lt.omni_range = 4.5; lt.light_energy = 1.0
		lt.shadow_enabled = false; lt.position = Vector3(0, -0.32, 0); l.add_child(lt)
		lanterns.append(l)
		j += 1

func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for i in lanterns.size():
		var g = lanterns[i].get_node_or_null("Glow")
		if g: g.light_energy = 1.0 + 0.12 * sin(t * 2.3 + i) + 0.06 * sin(t * 7.1 + i * 2.0)    # the crystal shimmers

func state() -> Dictionary:
	var out := {"braziers": braziers.size(), "lanterns": [], "fountain": fountain.state() if fountain else {}}
	for i in lanterns.size():
		var l = lanterns[i]
		out.lanterns.append({"id": l.prop_id, "swing_deg": snappedf(rad_to_deg(l.global_basis.y.normalized().angle_to(Vector3.UP)), 0.1),
			"hook_drift_m": snappedf(l.global_position.distance_to(get_node("LanternPost%d" % i).global_transform * Vector3(0, HOOK_H + 0.09, 0.5)), 0.0001),
			"light_at": [snappedf(l.get_node("Glow").global_position.x, 0.01), snappedf(l.get_node("Glow").global_position.y, 0.01), snappedf(l.get_node("Glow").global_position.z, 0.01)],
			"w": snappedf(l.angular_velocity.length(), 0.01), "sleeping": l.sleeping})
	var b0 = braziers[0] if braziers.size() > 0 else null
	if b0:
		var f = b0.get_node("Fire")
		out["brazier0"] = {"light": f.light.light_color.to_html(false), "shadow": f.light.shadow_enabled, "flicker": snappedf(f.flicker_max - f.flicker_min, 0.01) if f.flicker_max > -INF else 0.0}
	return out
