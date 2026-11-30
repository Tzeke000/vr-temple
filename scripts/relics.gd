extends Node3D
## RELICS (Zeke 10-24: six things he made with Meshy AI, made into REAL game props). A small display spot on the temple's
## north-west floor, out of the walkways. Every model was cut down in Blender (world_objects/<prop>/build_<prop>.py:
## decimated, textures baked to 1024, real-world metres, origin set, COL_* convex colliders) — see profiles/vr_iris.md.
##   GYROSCOPE    nested gimbal on a stand (gyroscope.gd): strike or grab a ring, it spins on its own hinge
##   ENERGY CELL  6 kg, two handles = two grip points; its end prongs PLUG into a socket (socket.gd)
##   POWER ALTAR  (round 2) the cell docks into its receptacle (socket.gd); with the FLOOR LEVER thrown it powers up:
##                glow + light + hum, and the gyroscope's core spins up. Pull the lever back / the cell out: it winds down.
##   TORCHES      two, resting in wall brackets (sockets too): pull one out — real flame + flickering light that goes with it
##   CHEST        heavy oak chest (static), its LID on a real hinge; open inside — put things in it
##   SWORD        arming sword, 1.2 kg, balanced just in front of the guard, grip on the hilt
##   FLASK        corked glass HEALTH POTION (u7a: potion.gd — uncork, drink at your mouth = heal) — it shatters (breaks.gd) and spills
## All loose pieces are synced Props (Props autoload); the jointed ones (lid, rings) ride their hinges on whoever simulates.
const P := "res://props/"
var sockets := {}               ## name -> socket node
var props := {}                 ## short name -> prop
var chest_body: StaticBody3D
var lid_joint: HingeJoint3D
var gyro: Node3D
var _cell_mat: StandardMaterial3D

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
	var sign := Label3D.new(); sign.text = "RELICS"; sign.font_size = 90; sign.pixel_size = 0.005; sign.outline_size = 14; TextBoard.board(sign)
	sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(0, 2.6, -1.9); add_child(sign)
	var sub := Label3D.new(); sub.text = "made by Zeke · pick them up"; sub.font_size = 40; sub.pixel_size = 0.004; sub.outline_size = 8; TextBoard.board(sub)
	sub.modulate = Color(0.9, 0.85, 0.75); sub.position = Vector3(0, 2.25, -1.9); add_child(sub)
	_gyroscope()
	_chest(stone)
	_table(stone)
	_cell_and_altar(stone, iron)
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
	chest_body.set_meta("surface_map", P + "chest/chest_metal.json")      # (10-31) its iron straps/corners: a stab there clangs
	var lid := _prop("relic_chest_lid", "chest/chest.glb", cxf * Transform3D(Basis(), HINGE), "wood", 6.0)
	lid.set("mass_why", "an iron-strapped chest lid: 6 kg tuned for the hinge (pine of its drawn size 4.5 kg + the iron straps)")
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
	# (10-27, Zeke+Vale spec §7 P1 "sword too light and poorly aligned in grip"): its REAL mass distribution, not uniform
	# density over the hulls (Jolt gave I_com 0.053 kg·m² — the fat crossguard hull carried mass the thin blade should):
	# steel blade 0.70 kg tapering to the point (distal + profile taper: the tip end ~40 % of the base's mass per cm), cross
	# 0.17, leather grip 0.08, pommel 0.25 = 1.20 kg; point of balance 12.6 cm before the cross. One-handed arming swords
	# (Oakeshott type XII; reproduction makers such as Albion publish 1.1–1.4 kg, balance 10–15 cm before the cross);
	# I_com 0.088 kg·m² ≈ a uniform 0.95 m rod's m·L²/12 = 0.090 (the pommel counterweights the tapered blade), I about the
	# hand 0.154 — it swings with real momentum now. (Model frame: blade −Y, cross along ±X, the flat faces ±Z.)
	sw.mass_model = [{"from": Vector3(0, 0.108, 0), "to": Vector3(0, -0.576, 0), "kg": 0.70, "taper": 0.6, "w": 0.020},
		{"at": Vector3(0, 0.123, 0), "kg": 0.17, "w": 0.118}, {"from": Vector3(0, 0.138, 0), "to": Vector3(0, 0.324, 0), "kg": 0.08, "w": 0.015},
		{"at": Vector3(0, 0.349, 0), "kg": 0.25, "w": 0.03}]
	# the leather grip: the handle goes IN the fist (blade out of the thumb side, true edge to the knuckles), anywhere along
	# its 16 cm; a hand closing on the cross or pommel slides onto it too (prop.gd HANDLE GRIPS)
	sw.grips = [{"at": Vector3(0, 0.231, 0), "curl": Vector2(0.95, 0.85), "axis": Vector3(0, -1, 0), "edge": Vector3(1, 0, 0), "len": 0.16, "reach": 0.17}]
	# SHARP (pierce.gd): the point (thrust) goes in up to the guard; both edges cut 2 cm max and drag (B&S SwordPierce/Slash)
	var PC = load("res://scripts/pierce.gd")
	PC.add(sw, {"mode": "point", "tip_local": Vector3(0, -0.578, 0), "axis_local": Vector3(0, -1, 0), "max_depth": 0.70, "short_depth": 0.10,
		"s_tip": 1.3, "damp_held": Vector2(1000, 500), "damp_free": 1250.0, "lock_s": 0.5, "tip_mm2": 2.0, "melee_cls": "sword_pierce"}, "Pierce")
	for e in [["EdgeL", -0.0226, Vector3.LEFT], ["EdgeR", 0.0226, Vector3.RIGHT]]:   # (edges measured on the model: x ±22.6 mm)
		PC.add(sw, {"mode": "edge", "tip_local": Vector3(e[1], -0.22, 0), "axis_local": Vector3(0, -1, 0), "edge_out_local": e[2], "edge_len": 0.62,
			"max_depth": 0.02, "short_depth": 0.1, "s_tip": 2.5, "slide": true, "damp_held": Vector2(10000, 100), "damp_free": 100.0, "lock_s": 0.5, "tip_mm2": 8.0, "melee_cls": "sword_slash"}, e[0])
	# (melee6b-1114) B&S: SwordPierce point, SwordSlash1H edges, the cross/grip/pommel a HandleHeavy damager
	sw.set_meta("melee", "handle_heavy")
	sw.set_meta("melee_zones", [{"cls": "handle_heavy", "from": Vector3(0, 0.10, 0), "to": Vector3(0, 0.36, 0), "r": 0.06}])
	_add(sw); props["sword"] = sw
	# FLASK standing at the table's end, red liquid inside, corked (sealed: it sloshes, it doesn't pour)
	var fl := _prop("relic_flask", "potion_flask/potion_flask.glb", Transform3D(Basis(Vector3.UP, 2.4), TABLE_AT + Vector3(0.5, TABLE_H + 0.002, 0.12)), "glass", 0.55)
	fl.set("mass_why", "a real thin-walled potion flask's glass (+ the liquid it holds)")
	fl.color = Color(0.75, 0.06, 0.1)                                    # (shard colour when it breaks)
	# (propguard-1112) a ROUND-bottomed flask (Zeke 11-12: "mace and flask are fine as they are" — round things rolling is fine):
	# its 14 cm bulb has a 2.5 cm flat dimple, so the collider alone reads as a (narrow) flat base — geometry can't tell here
	fl.set_meta("prop_base", "round")
	fl.grips = [{"at": Vector3(0, 0.16, 0), "curl": Vector2(0.85, 0.8)}]                   # the neck
	var lq := Node3D.new(); lq.set_script(load("res://scripts/liquid.gd")); lq.name = "Liquid"
	# (10-27, Zeke+Vale spec §7 P1 "potion liquid looks offset, flat/see-through"): it was an 8 × 8 cm CYLINDER on the flask's
	# origin — but the bulb is a 11.6 × 13.2 × 10.1 cm round body centred 1 cm off that axis (COL_flask_0, measured on the
	# model), so a flat-topped can of liquid floated off-centre in a round glass. Now the liquid IS the bulb's inside
	# (inner radii = the hull's half-extents less a 3 mm wall), centred on it, drawn as that ellipsoid cut by the level
	# plane; the volume maths uses the equal-volume cylinder of the same height (697 ml ⇒ r 4.19 cm). Filled to 450 ml
	# (a 500 ml round flask, ~⅔), a deeper, less see-through red (α 0.9). Broken, it spills as a red puddle (breaks.gd).
	lq.position = Vector3(-0.0096, 0.0657, -0.0065)
	lq.look = "ellipsoid"; lq.look_radii = Vector3(0.0548, 0.0628, 0.0476)
	lq.height = 2.0 * 0.0628; lq.radius = sqrt(4.0 / 3.0 * 0.0548 * 0.0628 * 0.0476 / lq.height)
	lq.volume = 0.00045; lq.color = Color(0.78, 0.04, 0.14, 0.9); lq.shell_kg = 0.3; lq.sealed = true
	fl.add_child(lq)
	# (u7a-ui-1115, Zeke 11-15 22:46) a REAL HEALTH POTION: the cork comes off (pinch it with the other hand, pull), drink it at
	# your mouth = heals (server-checked); spilled or broken = no heal — potion.gd
	var pot := Node3D.new(); pot.set_script(load("res://scripts/potion.gd")); fl.add_child(pot)
	fl.set_meta("prop_name", "health potion")
	_add(fl); props["flask"] = fl

# ---------------------------------------------------------------- energy cell + the POWER ALTAR + the floor lever
const CELL_STAND_AT := Vector3(-0.8, 0, 1.25)
const ALTAR_AT := Vector3(0.8, 0, 1.25)
const ALTAR_SEAT := 0.735          ## the cell's prong tips sit here (build meta: collar top 0.90, inner ledge 0.78, pit 0.72)
const LEVER_AT := Vector3(2.15, 0, 1.55)
const CELL_HALF := 0.275
const CORE_SPIN := 5.0             ## rad/s the gyroscope's core spins up to while the altar is powered
var altar: StaticBody3D
var lever: Node3D
var _altar_mat: StandardMaterial3D
var _altar_light: OmniLight3D
var _hum: AudioStreamPlayer3D
func _cell_and_altar(stone: Material, _iron: Material) -> void:
	_block(Vector3(0.36, 0.4, 0.36), CELL_STAND_AT + Vector3(0, 0.2, 0), stone)
	var cell := _prop("relic_cell", "energy_cell/energy_cell.glb", Transform3D(Basis(Vector3.UP, 0.5), CELL_STAND_AT + Vector3(0, 0.4 + CELL_HALF + 0.003, 0)), "metal", 6.0)
	cell.set("mass_why", "a cased energy cell (hollow shell + cells), not a solid metal cylinder")
	cell.grips = [{"at": Vector3(0.136, 0.019, 0), "curl": Vector2(0.95, 0.85), "reach": 0.12},
		{"at": Vector3(-0.136, 0.019, 0), "curl": Vector2(0.95, 0.85), "reach": 0.12}]       # the two side handles
	cell.set_meta("plug_tag", "energy_cell")
	cell.set_meta("plugs", [{"at": Vector3(0, -CELL_HALF, 0), "dir": Vector3.DOWN}, {"at": Vector3(0, CELL_HALF, 0), "dir": Vector3.UP}])
	_add(cell); props["cell"] = cell
	# (propguard-1112) the cell's STAND is a dock (socket.gd, like the mic's clip and the torch brackets): the cell stands on 3 prong
	# tips 12 cm across with its 6 kg centre of mass 28 cm up — 5-6° from tipping (propsettle PS6: a 5° nudge sent it off the
	# stand, 58 cm down). Docked it is held upright on its stand until someone grabs it; put it back and it snaps in again.
	var st := Node3D.new(); st.set_script(load("res://scripts/socket.gd")); st.name = "CellStandSocket"
	st.tag = "energy_cell"; st.position = CELL_STAND_AT + Vector3(0, 0.4 + 0.003, 0)       # its bottom prong tips, as spawned
	add_child(st); sockets["stand"] = st
	_cell_mat = _glow_material(cell)
	# THE POWER ALTAR (Zeke's Meshy model): static, its receptacle takes the cell (socket.gd at the real hole)
	altar = StaticBody3D.new(); altar.name = "PowerAltar"; altar.position = ALTAR_AT
	altar.rotation.y = 0.3
	add_child(altar)
	var inst: Node3D = load(P + "power_altar/power_altar.glb").instantiate(); altar.add_child(inst)
	for c in inst.get_children():
		if str(c.name).begins_with("COL_"): inst.remove_child(c); c.free()
		elif c is MeshInstance3D: Solid.decor(c)
	var cs := CollisionShape3D.new(); var cyl := CylinderShape3D.new(); cyl.radius = 0.36; cyl.height = 0.78
	cs.shape = cyl; cs.position = Vector3(0, 0.39, 0); altar.add_child(cs)                    # solid to the ledge (the hole stays open)
	altar.set_meta("surface", "stone")
	_altar_mat = _glow_material(inst)
	_altar_light = OmniLight3D.new(); _altar_light.position = Vector3(0, 1.3, 0); _altar_light.light_color = Color(0.4, 0.75, 1.0)
	_altar_light.omni_range = 5.0; _altar_light.light_energy = 0.0; _altar_light.shadow_enabled = false; altar.add_child(_altar_light)
	_hum = AudioStreamPlayer3D.new(); _hum.stream = _hum_stream(); _hum.volume_db = -14.0; _hum.unit_size = 3.0
	_hum.position = Vector3(0, 0.8, 0); altar.add_child(_hum)
	var s := Node3D.new(); s.set_script(load("res://scripts/socket.gd")); s.name = "AltarSocket"
	s.tag = "energy_cell"; s.position = Vector3(0, ALTAR_SEAT, 0)
	altar.add_child(s); sockets["altar"] = s
	s.docked.connect(func(_p): _update_power())
	s.undocked.connect(func(_p): _update_power())
	# THE FLOOR LEVER beside it: cell seated + lever thrown = the altar wakes
	lever = Node3D.new(); lever.set_script(load("res://scripts/floor_lever.gd")); lever.name = "FloorLever"
	lever.id = "relic_lever"; lever.position = LEVER_AT; lever.rotation.y = -0.35
	add_child(lever); props["lever_arm"] = lever.arm
	lever.toggled.connect(func(_on): _update_power())
	_update_power()

## the cell's / altar's own glow, as a per-instance material we can brighten when powered
func _glow_material(p: Node) -> StandardMaterial3D:
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.mesh.get_surface_count() == 0: continue
		var m = mi.mesh.surface_get_material(0)
		if m is StandardMaterial3D and m.emission_enabled:
			var d: StandardMaterial3D = m.duplicate(); mi.set_surface_override_material(0, d)
			d.emission_energy_multiplier = 1.0
			return d
	return null

## a cheap looping 55 Hz mains-ish hum (generated once, 1 s of 16-bit PCM)
static func _hum_stream() -> AudioStreamWAV:
	var rate := 22050; var data := PackedByteArray(); data.resize(rate * 2)
	for i in rate:
		var t := float(i) / rate
		var v := 0.45 * sin(TAU * 55.0 * t) + 0.25 * sin(TAU * 110.0 * t) + 0.08 * sin(TAU * 165.0 * t)
		data.encode_s16(i * 2, int(clamp(v, -1.0, 1.0) * 20000.0))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false
	w.data = data; w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = rate
	return w

var powered := false
## POWER = the cell seated in the altar AND the lever thrown. Every peer works it out from synced facts (the seated prop, the
## lever arm's pose), so everyone sees the same thing. Reversible: pull the lever back or the cell out and it all winds down.
func _update_power() -> void:
	var on: bool = sockets["altar"].seated != null and lever != null and lever.on
	var changed := on != powered
	powered = on
	_altar_light.light_energy = 2.2 if on else 0.0
	if _altar_mat: _altar_mat.emission_energy_multiplier = 4.0 if on else (1.0 if sockets["altar"].seated != null else 0.35)
	if _cell_mat: _cell_mat.emission_energy_multiplier = 3.0 if on else 1.0
	if on and not _hum.playing and DisplayServer.get_name() != "headless": _hum.play()
	if not on and _hum.playing: _hum.stop()
	if changed: Impacts.play(altar.global_position + Vector3(0, 0.9, 0), "metal", 3.0 if on else 1.5, 0.5, 0.1)

## while powered, the gyroscope's CORE spins up (torque toward CORE_SPIN about its own axis, on whoever simulates it)
func _physics_process(_delta: float) -> void:
	if not powered or gyro == null: return
	var core = gyro.rings.get("core"); var inner = gyro.rings.get("inner")
	if core == null or core.freeze or (Net.online() and core.owner_peer != Props.my_id()): return
	var ax: Vector3 = (inner.global_basis * Vector3.UP).normalized()
	var w: float = core.angular_velocity.dot(ax)
	if w < CORE_SPIN:
		core.sleeping = false
		PhysSafe.torque(core, ax * clamp((CORE_SPIN - w) * 0.004, 0.0, 0.01), "relics.gd:_physics_process")        # ~1 s to spin up (core I ≈ 0.0014 kg·m²)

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
	var out := {"lid_deg": snappedf(lid_deg(), 0.1), "powered": powered, "gyro": gyro.state() if gyro else {}, "lever": lever.state() if lever else {}}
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
		if lq and lq.get("look") == "ellipsoid":                   # (10-27) is the liquid where the bulb is, and its shape?
			e["liquid_look"] = lq.look; e["liquid_at_local"] = [snappedf(lq.position.x, 0.0001), snappedf(lq.position.y, 0.0001), snappedf(lq.position.z, 0.0001)]
			e["liquid_cap_l"] = snappedf(lq.capacity() * 1000.0, 0.1)
		out[k] = e
	return out

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
