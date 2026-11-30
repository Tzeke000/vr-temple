extends Node3D
## PHYSICS PLAYGROUND (Zeke 10-23: "a little stage where we can show off the physics… pushing a
## button, throwing something, plastic ball vs bouncy ball vs stone ball, crates, rock climbing").
## Local +Z faces the visitors. Everything loose is a real Prop (mass = volume × density).
## Buttons ask the authority (server / offline) via Net.do_action: "drop_test", "reset_cans".

const BALLS := [  # id, label, material, radius, hollow, colour
	["plastic", "PLASTIC", "plastic", 0.11, 0.055, Color(0.2, 0.55, 0.95)],
	["bouncy", "BOUNCY", "bouncy", 0.04, 0.0, Color(0.95, 0.2, 0.55)],
	["foam", "FOAM", "foam", 0.12, 0.0, Color(0.95, 0.85, 0.25)],
	["stone", "STONE", "stone", 0.12, 0.0, Color(0.5, 0.48, 0.45)],
	["metal", "STEEL", "metal", 0.06, 0.0, Color(0.75, 0.77, 0.8)]]
const RACK := Vector3(-3.0, 0, 0.0)
const DROP := Vector3(-3.0, 2.4, 3.0)
const RANGE_SHELF := Vector3(4.5, 1.0, -3.5)
const THROW_LINE := Vector3(4.5, 0, 2.2)
const WALL := Vector3(-0.5, 0, -4.2)
const DUMMY_AT := Vector3(6.4, 0, -0.6)
var balls := {}
var cans: Array = []
var _can_home: Array = []
var throw_balls: Array = []
var _ball_home: Array = []
const CAN_ROWS := 4                    ## 4-3-2-1 = 10 cans
const CAN_R := 0.0515                  ## #2½ can: 103 mm across …
const CAN_H := 0.119                   ## … 119 mm tall
const CAN_PITCH := 0.108               ## a 5 mm gap between neighbours
const CAN_HOLLOW := 0.012              ## the tinplate's share of the solid cylinder ⇒ ≈ 0.09 kg of steel
const THROW_BALLS := 6

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.8, 0.77, 0.74))
	var wood := PBR.mat("wood", 1.0, Color(0.62, 0.56, 0.5))
	var sign := Label3D.new(); sign.text = "PHYSICS PLAYGROUND"; sign.font_size = 96; sign.pixel_size = 0.006; TextBoard.board(sign)
	sign.outline_size = 16; sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(0, 5.6, -4.2)
	add_child(sign)
	# --- ball rack: a shelf with a cradle + weight label per ball ---
	_block(Vector3(2.8, 0.08, 0.5), RACK + Vector3(0, 0.9, 0), wood)
	for lx in [-1.3, 1.3]: _block(Vector3(0.08, 0.9, 0.45), RACK + Vector3(lx, 0.45, 0), wood)
	for i in BALLS.size():
		var b: Array = BALLS[i]
		var at := RACK + Vector3(-1.0 + i * 0.5, 0.94 + b[3], 0)
		var cradle := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.035; tm.outer_radius = 0.06
		cradle.mesh = tm; cradle.position = RACK + Vector3(-1.0 + i * 0.5, 0.95, 0); cradle.material_override = wood
		add_child(cradle); Solid.decor(cradle)
		var p := _prop("pp_ball_" + b[0], "sphere", b[2], Vector3(b[3], 0, 0), b[5], at, b[4])
		balls[b[0]] = p
		# (11-13, Zeke: "turn to physics and do some RESEARCH") the stone ball has NO bounce override any more: it takes granite's
		# researched e 0.40 (a ~1 m drop on rock; research/stone_restitution_2026-11-13.md) — one ~e²·h hop on stone, then still;
		# dead on grass/soil/sand by the pair (absorbent ground). (10-29 it was hand-deadened to e ≈ 0.14 off a 0.75 estimate.)
		var lab := Label3D.new(); lab.font_size = 30; lab.pixel_size = 0.0022; lab.outline_size = 8; TextBoard.board(lab)
		lab.text = "%s\n%s" % [b[1], _kg(p.mass)]
		lab.position = RACK + Vector3(-1.0 + i * 0.5, 0.72, 0.27)
		add_child(lab)
	# drop slab + the big button
	_block(Vector3(3.0, 0.1, 1.4), Vector3(DROP.x, 0.05, DROP.z), stone)
	_button("DROP TEST", "drop_test", RACK + Vector3(1.9, 0, 1.2))
	# --- crates to stack / knock down ---
	for i in 6:
		var at := Vector3(0.6 + (i % 3) * 0.48, 0.21 + (i / 3) * 0.425, 0.4)
		_prop("pp_crate_%d" % i, "box", "wood", Vector3(0.42, 0.42, 0.42), Color(0.55, 0.4, 0.25), at, 0.3)
	# --- (fire-1104) FAST FUEL beside the crates: three cardboard boxes + a stack of paper (fire.gd — a relic torch lights them) ---
	for i in 3:
		_prop("pp_box_%d" % i, "box", "cardboard", Vector3(0.36, 0.3, 0.3), Color(0.66, 0.5, 0.32), Vector3(0.2 + i * 0.46, 0.151, 1.55), 0.06)
	_prop("pp_paper", "box", "paper", Vector3(0.3, 0.06, 0.21), Color(0.93, 0.92, 0.88), Vector3(1.6, 0.031, 1.55), 1.0)
	# --- throwing range: tin cans on a stone shelf, throwables at the line ---
	# (10-27, Zeke+Vale spec §7 P2 "can pyramid too small/sparse for throwing practice; the cans reset but the balls can't"):
	# a carnival "tin can alley" pyramid — TEN cans 4-3-2-1 (the classic count) of a real #2½ food can, 401×411 =
	# 103 mm × 119 mm (Can Manufacturers Institute dimension code: inches + sixteenths), empty tinplate ≈ 0.09 kg
	# (0.055 m² of 0.22 mm steel) — was 6 soda-sized 70 mm cans. RESET puts the cans AND the six throwing balls back.
	_block(Vector3(2.6, 1.0, 0.6), RANGE_SHELF - Vector3(0, 0.5, 0), stone)
	var k := 0
	for row in CAN_ROWS:
		for j in CAN_ROWS - row:
			var at := RANGE_SHELF + Vector3((j - (CAN_ROWS - row - 1) * 0.5) * CAN_PITCH, CAN_H * 0.5 + 0.001 + row * (CAN_H + 0.002), 0)
			var c := _prop("pp_can_%d" % k, "cylinder", "metal", Vector3(CAN_R, CAN_H, 0), Color(0.8, 0.3 + 0.2 * (k % 2), 0.2), at, CAN_HOLLOW)
			cans.append(c); _can_home.append(at); k += 1
	var line := MeshInstance3D.new(); var lb := BoxMesh.new(); lb.size = Vector3(2.4, 0.01, 0.06)
	line.mesh = lb; line.position = THROW_LINE + Vector3(0, 0.005, 0)
	var lm := StandardMaterial3D.new(); lm.albedo_color = Color(0.95, 0.9, 0.3); lm.emission_enabled = true; lm.emission = Color(0.9, 0.8, 0.2)
	line.material_override = lm; add_child(line); Solid.decor(line)
	_block(Vector3(0.6, 0.7, 0.4), THROW_LINE + Vector3(0, 0.35, 0.6), wood)
	for i in THROW_BALLS:                      # baseball-sized (73–75 mm, MLB Rule 3.01), rubber
		var at := THROW_LINE + Vector3(-0.25 + i * 0.1, 0.75, 0.6)
		throw_balls.append(_prop("pp_throw_%d" % i, "sphere", "rubber", Vector3(0.037, 0, 0), Color(0.95, 0.95, 0.9), at, 0.0)); _ball_home.append(at)
	_button("RESET CANS\n+ BALLS", "reset_cans", THROW_LINE + Vector3(1.4, 0, 0.5))
	# --- strength + weight: a scale to stand on (or load), and a boulder too heavy to lift ---
	var sc := Node3D.new(); sc.set_script(load("res://scripts/weigh_scale.gd")); sc.position = Vector3(2.7, 0, 2.3); sc.name = "Scale"
	add_child(sc)
	var boulder := _prop("pp_boulder", "sphere", "stone", Vector3(0.24, 0, 0), Color(0.5, 0.48, 0.45), Vector3(2.7, 0.25, 0.9), 0.0)
	var bl := Label3D.new(); bl.font_size = 30; bl.pixel_size = 0.0022; bl.outline_size = 8; TextBoard.board(bl)
	bl.text = "BOULDER  %s\ntoo heavy to lift — drag it" % _kg(boulder.mass); bl.position = Vector3(2.7, 0.75, 1.25)
	add_child(bl)
	_boulder_coop(Props.coop, boulder, bl)
	# (coopon-1106) the switch is the SERVER's: it arrives at join, after this stage is built — the sign follows it
	Props.coop_changed.connect(_boulder_coop.bind(boulder, bl))    # (a method of mine: it goes when the stage does)
	# --- climbing wall (VR: grab the holds with grip and pull yourself up) ---
	_climb_wall(stone)
	# --- SURFACE LANES (Zeke 10-24: friction for surfaces): the same rubber ball rolled on stone / ice / grass / carpet ---
	_surface_lanes()
	# (armorymove-1109, VR-231) the SONIC-1 station + cell bench moved to THE ARMORY (armory.gd) — none here any more
	# --- CLOTH BANNERS on the back wall (soft bodies: they sway, and you can push them / throw things at them) ---
	for bx in [-3.0, 3.0]:
		var rod := MeshInstance3D.new(); var rm := CylinderMesh.new(); rm.top_radius = 0.015; rm.bottom_radius = 0.015; rm.height = 1.0
		rod.mesh = rm; rod.rotation.z = PI * 0.5; rod.position = WALL + Vector3(bx + 0.5, 3.62, 0.45); add_child(rod)
		var bn := SoftBody3D.new(); bn.set_script(load("res://scripts/cloth.gd")); bn.name = "Banner_%d" % int(bx)
		# (bug pass 4) a HEAVY banner: denim 400 g/m², on the research's coarse 10–15 cm grid for heavy cloth (Godot has no
		# bend stiffness, so the grid spacing IS the smallest fold: fewer, broader folds — and 120 points, not 180)
		bn.cloth_size = Vector2(0.85, 1.7); bn.cells = Vector2i(6, 13); bn.textile = "denim"
		bn.color = Color(0.5, 0.08, 0.12) if bx < 0 else Color(0.1, 0.3, 0.2); bn.wind = Vector3(0.4, 0, 0.5); bn.gust = 0.4
		bn.position = WALL + Vector3(bx + 0.5, 3.6 - 0.85, 0.45); add_child(bn)
	# --- CRASH-TEST DUMMY (a ragdoll on a stand): punch it, throw things, shoot it — STAND UP re-mounts it ---
	var dummy := Node3D.new(); dummy.set_script(load("res://scripts/ragdoll.gd")); dummy.name = "Dummy"
	dummy.position = DUMMY_AT; add_child(dummy)
	_button("STAND UP", "ragdoll_reset", DUMMY_AT + Vector3(0.9, 0, 0.6))

const LANES := [["STONE", "stone", Color(0.62, 0.6, 0.57)], ["ICE", "ice", Color(0.75, 0.9, 1.0)],
	["GRASS", "grass", Color(0.25, 0.55, 0.2)], ["CARPET", "carpet", Color(0.55, 0.15, 0.18)]]
const LANE_TEX := {"stone": ["sandstone", 0.8], "ice": ["ice", 1.2], "grass": ["grass", 0.9], "carpet": ["carpet", 0.6]}   # [texture set, metres per tile]
const LANE_X0 := -5.2
const LANE_DX := -0.8
const LANE_Z0 := -2.0
const LANE_LEN := 5.0
var lane_balls: Array = []
func _surface_lanes() -> void:
	for i in LANES.size():
		var L: Array = LANES[i]
		var x := LANE_X0 + i * LANE_DX
		# (10-27, Zeke+Vale spec §6 P2 "carpet, grass, ice and stone lanes are coloured rectangular prisms without
		# realistic surface texture"): scanned CC0 surfaces (textures/*/SOURCE.md) — the LOOK only; the physics stays
		# Surfaces.tag below (the ball distances Zeke saw are preserved: nothing about friction changed here)
		var m: StandardMaterial3D = PBR.mat(LANE_TEX[L[1]][0], LANE_TEX[L[1]][1])
		if L[1] == "ice":                                       # wet polished ice: a mirror-ish clear coat over the scan
			m = m.duplicate(); m.clearcoat_enabled = true; m.clearcoat = 1.0; m.clearcoat_roughness = 0.03; m.metallic_specular = 0.9
		var slab := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.6, 0.02, LANE_LEN)
		slab.mesh = bm; slab.material_override = m; slab.position = Vector3(x, 0.01, LANE_Z0 + LANE_LEN * 0.5); add_child(slab)
		var sb := Solid.box(slab); Surfaces.tag(sb, L[1])
		var rail_m := StandardMaterial3D.new(); rail_m.albedo_color = Color(0.35, 0.3, 0.25)
		for side in [-1, 1]:
			var r := MeshInstance3D.new(); var rm := BoxMesh.new(); rm.size = Vector3(0.04, 0.06, LANE_LEN)
			r.mesh = rm; r.material_override = rail_m; r.position = Vector3(x + side * 0.32, 0.03, LANE_Z0 + LANE_LEN * 0.5); add_child(r)
			Surfaces.tag(Solid.box(r), "wood")
		var lab := Label3D.new(); lab.text = L[0]; lab.font_size = 34; lab.pixel_size = 0.0025; lab.outline_size = 8; TextBoard.board(lab)
		lab.position = Vector3(x, 0.45, LANE_Z0 - 0.25); lab.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(lab)
		lane_balls.append(_prop("pp_lane_ball_%d" % i, "sphere", "rubber", Vector3(0.05, 0, 0), Color(0.95, 0.85, 0.2), Vector3(x, 0.08, LANE_Z0 + 0.15), 0.0))
	_button("LANE TEST", "lanes_test", Vector3(LANE_X0 + 1.0, 0, LANE_Z0 - 0.6))

func ragdoll_reset() -> void:
	var d = get_node_or_null("Dummy")
	if d: d.stand_up()

## the same push for every lane ball: watch where each stops (stone far, ice farthest — it slides —, grass short, carpet shortest-ish)
func lanes_test() -> void:
	for i in lane_balls.size():
		var p = lane_balls[i]
		Props.take_back(p)
		p.global_transform = Transform3D(Basis(), to_global(Vector3(LANE_X0 + i * LANE_DX, 0.08, LANE_Z0 + 0.15)))
		p.angular_velocity = Vector3.ZERO
		p.linear_velocity = PhysSafe.vel(global_transform.basis * Vector3(0, 0, 2.6), "physics_stage.gd:lanes_test"); p.sleeping = false
		Props.snap(p); Impacts.forget(p.prop_id)

func _kg(m: float) -> String:
	return ("%.0f g" % (m * 1000.0)) if m < 1.0 else ("%.1f kg" % m)

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	add_child(mi); Solid.box(mi)
	return mi

func _prop(id: String, kind: String, mat: String, sz: Vector3, col: Color, at: Vector3, hollow: float) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.shape_kind = kind; p.material_name = mat; p.size = sz; p.color = col; p.hollow = hollow
	p.position = at
	add_child(p); Props.register(p)
	return p

func _button(label: String, action: String, at: Vector3) -> void:
	var ped := Node3D.new(); ped.set_script(load("res://scripts/pedestal.gd"))
	ped.label = label; ped.action = action; ped.position = at
	add_child(ped)

func _climb_wall(stone: Material) -> void:
	var w := 3.0; var h := 4.5
	var wall := _block(Vector3(w, h, 0.5), WALL + Vector3(0, h * 0.5, 0), stone)
	_block(Vector3(w, 0.3, 2.0), WALL + Vector3(0, h - 0.15, -1.25), stone)     # ledge on top
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var hold_mat := StandardMaterial3D.new(); hold_mat.albedo_color = Color(0.85, 0.35, 0.2); hold_mat.roughness = 0.9
	# (fix6alive2-1115) + 2 PLACED holds at y ≈ 4.0 on the left line: the seeded 34 leave NO hold between 3.82 and 4.30 there (±0.75 m),
	# so a real-reach climber (hand ≤ 0.72 m from the shoulder) hung at head 3.81 m and could never get a hand on the top hold or
	# mantle (xr/mantle M2b/M3, 6A). Clear of every seeded hold (≥ 0.25 m)
	var hps := []
	for i in 34: hps.append(WALL + Vector3(rng.randf_range(-w * 0.45, w * 0.45), rng.randf_range(0.4, h - 0.2), 0.3))
	for q in [Vector2(-1.35, 4.02), Vector2(-0.72, 4.05)]: hps.append(WALL + Vector3(q.x, q.y, 0.3))
	for hp in hps:
		var sb := StaticBody3D.new(); sb.set_script(load("res://addons/godot-xr-tools/objects/climbable.gd"))
		sb.collision_layer = Layers.WORLD | Layers.CLIMBABLE
		var cs := CollisionShape3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.07; cs.shape = sp; sb.add_child(cs)
		var mi := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.07; sm.height = 0.1
		mi.mesh = sm; mi.material_override = hold_mat; mi.scale = Vector3(1.2, 0.8, 0.9); sb.add_child(mi); Solid.decor(mi)
		sb.position = hp
		add_child(sb)

# ---------- authority-side actions (server, or the local game offline) ----------
func drop_test() -> void:
	var i := 0
	for id in ["plastic", "bouncy", "foam", "stone", "metal"]:
		var p = balls[id]
		Props.take_back(p)
		p.global_position = to_global(DROP + Vector3(-1.0 + i * 0.5, 0, 0))
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
		Props.snap(p)
		i += 1

func reset_cans() -> void:
	for i in cans.size():
		var c = cans[i]
		Props.take_back(c)
		c.global_transform = Transform3D(Basis(), to_global(_can_home[i]))
		c.linear_velocity = Vector3.ZERO; c.angular_velocity = Vector3.ZERO; c.sleeping = false
		Props.snap(c)
	for i in throw_balls.size():                                   # the balls come back to the throwing table too (spec §7)
		var b = throw_balls[i]
		if b.is_picked_up() or b.get("desktop_held") == true: continue     # (not out of someone's hand)
		Props.take_back(b)
		b.global_transform = Transform3D(Basis(), to_global(_ball_home[i]))
		b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO; b.sleeping = false
		Props.snap(b)

## (tests) the pyramid: how many cans stand at home, their size/mass, and where the balls are
func range_state() -> Dictionary:
	var home := 0
	for i in cans.size(): if cans[i].global_position.distance_to(to_global(_can_home[i])) < 0.02: home += 1
	var bh := 0
	for i in throw_balls.size(): if throw_balls[i].global_position.distance_to(to_global(_ball_home[i])) < 0.03: bh += 1
	return {"cans": cans.size(), "cans_home": home, "can_kg": snappedf(cans[0].mass, 0.001) if cans.size() else 0.0, "can_r": CAN_R, "can_h": CAN_H,
		"balls": throw_balls.size(), "balls_home": bh, "pyramid_w": snappedf((CAN_ROWS - 1) * CAN_PITCH + 2.0 * CAN_R, 0.001),
		"pyramid_h": snappedf(CAN_ROWS * (CAN_H + 0.002), 0.001)}

## a dead stone (the coop BOULDER only, 11-13): Jolt SUMS the two bounces (floors carry +0.34), so the ball gets an ABSORBENT 0.2 ⇒ e ≈ 0.14 on stone
## (coopgrab step 4, Zeke 11-03: the boulder is the four-person lift) — and a dead stone ball like pp_ball_stone: three of four
## lowering it hit the floor and it came back up 3–6 cm (e ≈ 0.75, coop4 CO7). Off: the old sign + the old bounce.
var _boulder_pm = null
func _boulder_coop(on: bool, boulder: RigidBody3D, bl: Label3D) -> void:
	if not is_instance_valid(boulder) or not is_instance_valid(bl): return
	bl.text = ("BOULDER  %s\nfour people can lift it together" if on else "BOULDER  %s\ntoo heavy to lift — drag it") % _kg(boulder.mass)
	if on:
		if _boulder_pm == null: _boulder_pm = [boulder.physics_material_override]
		_stone_dead.call_deferred(boulder)
	elif _boulder_pm != null:
		boulder.physics_material_override = _boulder_pm[0]; _boulder_pm = null

func _stone_dead(p: RigidBody3D) -> void:
	if not is_instance_valid(p): return
	var pm: PhysicsMaterial = (p.physics_material_override.duplicate() if p.physics_material_override else PhysicsMaterial.new())
	pm.absorbent = true; pm.bounce = 0.2
	p.physics_material_override = pm
	p.set("material_why", "the four-person lift (11-03): a boulder lowered by four hands must not hop (coop4 CO7); a 139 kg angular block's field rockfall e is ~0.2-0.35 anyway (research/stone_restitution_2026-11-13.md) — e ≈ 0.14 on stone")
