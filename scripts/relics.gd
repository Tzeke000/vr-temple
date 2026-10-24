extends Node3D
## RELICS (Zeke 10-24: six things he made with Meshy AI, made into REAL game props). A small display spot on the temple's
## north-west floor, out of the walkways. Every model was cut down in Blender (world_objects/<prop>/build_<prop>.py:
## decimated, textures baked to 1024, real-world metres, origin set, COL_* convex colliders) — see profiles/vr_iris.md.
##   GYROSCOPE    nested gimbal on a stand (gyroscope.gd): strike or grab a ring, it spins on its own hinge
##   ENERGY CELL  6 kg, two handles = two grip points; its end prongs PLUG into a socket (socket.gd)
##   RECEIVER     ⚠ TEMPORARY — a placeholder socket for the cell until the power altar exists (it glows when powered)
##   TORCHES      two, resting in wall brackets (sockets too): pull one out — real flame + flickering light that goes with it
##   CHEST        heavy oak chest (static), its LID on a real hinge; open inside — put things in it
##   SWORD        arming sword, 1.2 kg, balanced just in front of the guard, grip on the hilt
##   FLASK        corked glass potion flask with red liquid inside — it shatters (breaks.gd) and spills
## All loose pieces are synced Props (Props autoload); the jointed ones (lid, rings) ride their hinges on whoever simulates.
const P := "res://props/"
var sockets := {}               ## name -> socket node
var props := {}                 ## short name -> prop
var chest_body: StaticBody3D
var lid_joint: HingeJoint3D
var gyro: Node3D
var _cell_mat: StandardMaterial3D
var _recv_light: OmniLight3D
var _recv_glow: StandardMaterial3D
var _recv_label: Label3D

func _mat(c: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; return m

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m; add_child(mi); Solid.box(mi)
	return mi

func _prop(id: String, glb: String, xf: Transform3D, mat_name: String, kg: float) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.model_path = P + glb; p.material_name = mat_name; p.mass_kg = kg
	p.transform = xf
	return p

func _add(p: RigidBody3D) -> RigidBody3D:
	add_child(p); Props.register(p)
	return p

func _ready() -> void:
	var stone := PBR.mat("sandstone", 1.5, Color(0.72, 0.68, 0.62))
	var iron := _mat(Color(0.12, 0.11, 0.1), 0.45, 0.85)
	var inlay := MeshInstance3D.new(); var im := BoxMesh.new(); im.size = Vector3(7.2, 0.006, 4.4)
	inlay.mesh = im; inlay.position = Vector3(0, 0.003, 0); inlay.material_override = PBR.mat("marble", 1.5, Color(0.6, 0.58, 0.55))
	add_child(inlay); Solid.decor(inlay)
	var sign := Label3D.new(); sign.text = "RELICS"; sign.font_size = 90; sign.pixel_size = 0.005; sign.outline_size = 14
	sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(0, 2.6, -1.9); add_child(sign)
	var sub := Label3D.new(); sub.text = "made by Zeke · pick them up"; sub.font_size = 40; sub.pixel_size = 0.004; sub.outline_size = 8
	sub.modulate = Color(0.9, 0.85, 0.75); sub.position = Vector3(0, 2.25, -1.9); add_child(sub)
	_gyroscope()
	_chest(stone)
	_table(stone)
	_cell_and_receiver(stone, iron)
	_torches(stone, iron)

# ---------------------------------------------------------------- gyroscope
func _gyroscope() -> void:
	gyro = Node3D.new(); gyro.set_script(load("res://scripts/gyroscope.gd")); gyro.name = "Gyroscope"
	gyro.position = Vector3(0, 0, -1.3)
	add_child(gyro)

# ---------------------------------------------------------------- chest: static oak body + hinged lid
const CHEST_AT := Vector3(-2.0, 0, -0.2)
const HINGE := Vector3(0, 0.3983, -0.3322)        ## lid hinge line in the chest's frame (build_chest.py meta: seam + back edge)
const LID_OPEN_DEG := 105.0
func _chest(_stone: Material) -> void:
	var cxf := Transform3D(Basis(Vector3.UP, 0.35), CHEST_AT)          # turned a little toward the spawn
	chest_body = StaticBody3D.new(); chest_body.name = "ChestBody"; chest_body.transform = cxf
	add_child(chest_body)
	var inst: Node3D = load(P + "chest/chest.glb").instantiate()
	chest_body.add_child(inst)
	for c in inst.get_children():
		if c.name == "chest_lid": inst.remove_child(c); c.free(); continue
		if str(c.name).begins_with("COL_body") and c is MeshInstance3D:            # floor + 4 walls: the inside stays open
			var ab: AABB = c.mesh.get_aabb()
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = ab.size; cs.shape = bs
			cs.position = c.transform * ab.get_center(); chest_body.add_child(cs)
			inst.remove_child(c); c.free()
		elif c is MeshInstance3D: Solid.decor(c)
	chest_body.set_meta("surface", "wood")
	var lid := _prop("relic_chest_lid", "chest/chest.glb", cxf * Transform3D(Basis(), HINGE), "wood", 6.0)
	lid.model_part = "chest_lid"; lid.jointed = true
	lid.grips = [{"at": Vector3(0, 0.1, 0.655), "curl": Vector2(0.85, 0.75)}]           # the hasp at the front edge
	lid.angular_damp = 1.0                                              # a heavy lid on an old iron hinge
	_add(lid); props["lid"] = lid
	lid_joint = HingeJoint3D.new()
	var x: Vector3 = cxf.basis.x.normalized()
	var y0 := Vector3.UP; var z := x; var xx := y0.cross(z).normalized()
	lid_joint.transform = Transform3D(Basis(xx, z.cross(xx), z), cxf * HINGE)
	add_child(lid_joint)
	lid_joint.node_a = lid_joint.get_path_to(chest_body); lid_joint.node_b = lid_joint.get_path_to(lid)
	lid_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	lid_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, 0.0)                            # shut (it rests on this stop)
	lid_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(LID_OPEN_DEG))       # thrown back past upright, it leans on this one

## how far the lid stands open, degrees (0 = shut)
func lid_deg() -> float:
	var l = props.get("lid")
	if l == null: return 0.0
	var rel: Basis = chest_body.global_basis.orthonormalized().inverse() * l.global_basis.orthonormalized()
	return rad_to_deg(atan2(rel.z.y, rel.z.z))          # the lid's forward axis tipping up

# ---------------------------------------------------------------- display table: sword + flask
const TABLE_AT := Vector3(2.0, 0, -0.1)
const TABLE_H := 0.8
func _table(stone: Material) -> void:
	_block(Vector3(1.4, 0.08, 0.62), TABLE_AT + Vector3(0, TABLE_H - 0.04, 0), PBR.mat("wood", 1.0, Color(0.55, 0.42, 0.3)))
	for sx in [-0.6, 0.6]: _block(Vector3(0.14, TABLE_H - 0.08, 0.5), TABLE_AT + Vector3(sx, (TABLE_H - 0.08) * 0.5, 0), stone)
	# SWORD lying flat: blade along +X, the flat facing up (model: blade −Y, guard ±X, flat ±Z). Origin = balance point.
	var flat := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)).rotated(Vector3.UP, 0.12)
	var sw := _prop("relic_sword", "sword/sword.glb", Transform3D(flat, TABLE_AT + Vector3(-0.05, TABLE_H + 0.045, -0.08)), "metal", 1.2)
	sw.com_local = Vector3.ZERO                                         # the model's origin IS the balance point (12 cm before the guard)
	sw.grips = [{"at": Vector3(0, 0.22, 0), "curl": Vector2(0.95, 0.85)}]               # the leather grip
	_add(sw); props["sword"] = sw
	# FLASK standing at the table's end, red liquid inside, corked (sealed: it sloshes, it doesn't pour)
	var fl := _prop("relic_flask", "potion_flask/potion_flask.glb", Transform3D(Basis(Vector3.UP, 2.4), TABLE_AT + Vector3(0.5, TABLE_H + 0.002, 0.12)), "glass", 0.55)
	fl.color = Color(0.75, 0.06, 0.1)                                    # (shard colour when it breaks)
	fl.grips = [{"at": Vector3(0, 0.16, 0), "curl": Vector2(0.85, 0.8)}]                   # the neck
	var lq := Node3D.new(); lq.set_script(load("res://scripts/liquid.gd")); lq.name = "Liquid"
	lq.radius = 0.04; lq.height = 0.08; lq.position = Vector3(0, 0.068, 0)              # a cylinder that fits inside the bulb
	lq.volume = 0.00026; lq.color = Color(0.85, 0.05, 0.18, 0.75); lq.shell_kg = 0.3; lq.sealed = true
	fl.add_child(lq)
	_add(fl); props["flask"] = fl

# ---------------------------------------------------------------- energy cell + the TEMPORARY receiver
const CELL_STAND_AT := Vector3(-0.8, 0, 1.25)
const RECV_AT := Vector3(0.8, 0, 1.25)
const RECV_H := 0.75
const CELL_HALF := 0.275
func _cell_and_receiver(stone: Material, iron: Material) -> void:
	_block(Vector3(0.36, 0.4, 0.36), CELL_STAND_AT + Vector3(0, 0.2, 0), stone)
	var cell := _prop("relic_cell", "energy_cell/energy_cell.glb", Transform3D(Basis(Vector3.UP, 0.5), CELL_STAND_AT + Vector3(0, 0.4 + CELL_HALF + 0.003, 0)), "metal", 6.0)
	cell.grips = [{"at": Vector3(0.136, 0.019, 0), "curl": Vector2(0.95, 0.85), "reach": 0.12},
		{"at": Vector3(-0.136, 0.019, 0), "curl": Vector2(0.95, 0.85), "reach": 0.12}]       # the two side handles
	cell.set_meta("plug_tag", "energy_cell")
	cell.set_meta("plugs", [{"at": Vector3(0, -CELL_HALF, 0), "dir": Vector3.DOWN}, {"at": Vector3(0, CELL_HALF, 0), "dir": Vector3.UP}])
	_add(cell); props["cell"] = cell
	_cell_mat = _glow_material(cell)
	# ⚠ TEMPORARY receiver: hazard-striped plinth + collar + a socket on top. The power altar will replace it.
	_block(Vector3(0.42, RECV_H, 0.42), RECV_AT + Vector3(0, RECV_H * 0.5, 0), stone)
	for k in 4:
		var stripe := MeshInstance3D.new(); var sb := BoxMesh.new(); sb.size = Vector3(0.43, 0.05, 0.43)
		stripe.mesh = sb; stripe.position = RECV_AT + Vector3(0, 0.12 + k * 0.16, 0)
		stripe.material_override = _mat(Color(0.95, 0.75, 0.05) if k % 2 == 0 else Color(0.08, 0.08, 0.08), 0.6)
		add_child(stripe); Solid.decor(stripe)
	var collar := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.085; tm.outer_radius = 0.12
	collar.mesh = tm; collar.position = RECV_AT + Vector3(0, RECV_H + 0.012, 0)
	_recv_glow = _mat(Color(0.2, 0.3, 0.4), 0.4, 0.6); _recv_glow.emission_enabled = true; _recv_glow.emission = Color(0.3, 0.75, 1.0)
	_recv_glow.emission_energy_multiplier = 0.0
	collar.material_override = _recv_glow; add_child(collar); Solid.decor(collar)
	_recv_light = OmniLight3D.new(); _recv_light.position = RECV_AT + Vector3(0, RECV_H + 0.35, 0); _recv_light.light_color = Color(0.4, 0.75, 1.0)
	_recv_light.omni_range = 3.0; _recv_light.light_energy = 0.0; _recv_light.shadow_enabled = false; add_child(_recv_light)
	_recv_label = Label3D.new(); _recv_label.font_size = 34; _recv_label.pixel_size = 0.003; _recv_label.outline_size = 8
	_recv_label.modulate = Color(1.0, 0.82, 0.2); _recv_label.position = RECV_AT + Vector3(0, 1.45, 0)
	_recv_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(_recv_label)
	var s := Node3D.new(); s.set_script(load("res://scripts/socket.gd")); s.name = "TempReceiver"
	s.tag = "energy_cell"; s.position = RECV_AT + Vector3(0, RECV_H + 0.004, 0)
	add_child(s); sockets["receiver"] = s
	s.docked.connect(func(p): _powered(p, true))
	s.undocked.connect(func(p): _powered(p, false))
	_powered(null, false)

## the cell's own glow, as a per-instance material we can brighten when it's powered
func _glow_material(p: Node) -> StandardMaterial3D:
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.mesh.get_surface_count() == 0: continue
		var m = mi.mesh.surface_get_material(0)
		if m is StandardMaterial3D and m.emission_enabled:
			var d: StandardMaterial3D = m.duplicate(); mi.set_surface_override_material(0, d)
			d.emission_energy_multiplier = 1.0
			return d
	return null

var powered := false
func _powered(p, on: bool) -> void:
	powered = on
	_recv_light.light_energy = 1.6 if on else 0.0
	_recv_glow.emission_energy_multiplier = 3.0 if on else 0.0
	if _cell_mat: _cell_mat.emission_energy_multiplier = 3.0 if on else 1.0
	_recv_label.text = ("⚡ POWERED\n" if on else "") + "TEMPORARY RECEIVER\n(the power altar replaces me)"

# ---------------------------------------------------------------- torches in wall brackets
const TORCH_PLUG := 0.30          ## where the bracket ring holds the handle (m above the handle's end)
const TORCH_FLAME := 0.55
func _torches(stone: Material, iron: Material) -> void:
	var i := 0
	for sx in [-3.2, 3.2]:
		i += 1
		var base := Vector3(sx, 0, -1.5)
		_block(Vector3(0.34, 2.2, 0.34), base + Vector3(0, 1.1, 0), stone)                       # a stone post
		var lean := Basis(Vector3.RIGHT, deg_to_rad(15.0))                                        # leans out toward +Z
		var ring_at := base + Vector3(0, 1.45, 0.17 + 0.11)                                       # (handle end clears the post by 1 cm)
		var arm := MeshInstance3D.new(); var am := BoxMesh.new(); am.size = Vector3(0.035, 0.035, 0.08)    # the bracket's arm —
		arm.mesh = am; arm.position = base + Vector3(0, 1.45, 0.17 + 0.04); arm.material_override = iron      # decor: a solid arm
		add_child(arm); Solid.decor(arm)                                                          # snagged the torch on its way out
		var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.026; tm.outer_radius = 0.04
		ring.mesh = tm; ring.position = ring_at; ring.basis = lean; ring.material_override = iron; add_child(ring); Solid.decor(ring)
		var s := Node3D.new(); s.set_script(load("res://scripts/socket.gd")); s.name = "TorchBracket%d" % i
		s.tag = "torch"; s.snap_r = 0.12; s.pull_n = 12.0
		s.transform = Transform3D(lean, ring_at)
		add_child(s); sockets["bracket%d" % i] = s
		var t := _prop("relic_torch_%d" % i, "torch/torch.glb", Transform3D(lean, ring_at - lean * Vector3(0, TORCH_PLUG, 0)), "wood", 0.9)
		t.grips = [{"at": Vector3(0, 0.2, 0), "curl": Vector2(0.95, 0.85)}]
		t.set_meta("plug_tag", "torch")
		t.set_meta("plugs", [{"at": Vector3(0, TORCH_PLUG, 0), "dir": Vector3.DOWN}])
		var fire := Node3D.new(); fire.set_script(load("res://scripts/torch_fire.gd")); fire.name = "Fire"
		fire.seed = 40 + i; fire.position = Vector3(0, TORCH_FLAME, 0)
		t.add_child(fire)
		_add(t); props["torch%d" % i] = t

# ---------------------------------------------------------------- tests + my body's senses
func state() -> Dictionary:
	var out := {"lid_deg": snappedf(lid_deg(), 0.1), "powered": powered, "gyro": gyro.state() if gyro else {}}
	for k in sockets: out["socket_" + k] = sockets[k].state()
	for k in props:
		var p = props[k]
		var e := {"id": p.prop_id, "kg": snappedf(p.mass, 0.001), "at": [snappedf(p.global_position.x, 0.001), snappedf(p.global_position.y, 0.001), snappedf(p.global_position.z, 0.001)],
			"docked": p.docked, "frozen": p.freeze, "held": p.is_picked_up() or p.desktop_held, "grips": p.grips.size(),
			"shapes": p.get_children().filter(func(c): return c is CollisionShape3D).size(),
			"com_world": _v(p.global_transform * (p.center_of_mass if p.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM else Vector3.ZERO))}
		var f = p.get_node_or_null("Fire")
		if f: e["light"] = {"at": _v(f.light.global_position), "expect": _v(p.global_transform * Vector3(0, TORCH_FLAME, 0)), "energy": snappedf(f.light.light_energy, 0.01),
			"flicker": snappedf(f.flicker_max - f.flicker_min, 0.01) if f.flicker_max > -INF else 0.0, "shadow": f.light.shadow_enabled}
		var lq = p.get_node_or_null("Liquid")
		if lq: e["liquid_l"] = snappedf(lq.volume * 1000.0, 0.001)
		out[k] = e
	return out

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
