extends "res://scripts/prop.gd"
## A SHOTGUN SHELL (shotgun6b-1114, DK-49) — the token you load a pump gun with, ONE AT A TIME (data/firearms/firearms.json
## guns.*.shell = my tag). Hold me nose-first at the gun's LOADING PORT (under the receiver): I leave your hand and go into the
## tube (firearm.gd _shell_port_step). The token then goes back to its BOX (go_home) — BONELAB's ammo pouch hands out fresh rounds
## from a pool the same way (research/bonelab_bas_deep_2026-11-13.md §3.5: "the mag is a physical token; the round count is a
## number"); so a box of shells never runs dry and nothing is created or destroyed on the network.
## Real 12-gauge 2¾" shell: 70 mm long, ~20 mm across the hull (22 mm at the rim), ~40 g loaded. Red plastic hull + brass head.
const LEN := 0.07
const R := 0.0105
## (x7a-1115) the same token class loads the REVOLVER: tag "round_38" = a .38 Special cartridge (Ø 9.6 mm × 39 mm overall, 15 g,
## brass case + lead nose) — the size of the round per tag (KINDS); LEN/R stay the 12-gauge numbers (tests + the shell hull read them).
const KINDS := {"shell_12ga": {"r": R, "len": LEN, "kg": 0.04}, "round_38": {"r": 0.0048, "len": 0.039, "kg": 0.015},
	"grenade_40": {"r": 0.02, "len": 0.10, "kg": 0.23},
	"speedloader_38": {"r": 0.019, "len": 0.055, "kg": 0.115}}   # (guns8e2) a revolver SPEED LOADER: a Ø 38 mm knob body + six .38s (6 × 15 g + ~25 g)
## (guns8e2-1121, Zeke 11-21 Q7 "revolver speed loader = YES"; BONELAB has none — ours) a SPEED LOADER is the same token class: it plugs
## into the revolver's port like a .38 (plug_tag "round_38" + meta "speed_loader") but, at the OPEN cylinder, seats `rounds` rounds into
## the empty chambers AT ONCE (firearm.gd _shell_port_step); then slap / flick closes it (guns8e). Armory loaders go back to their stand
## (6 each, like the armory rounds); a hip-drawn one carries what the S pool gave and the server refunds what it didn't load.
const SPEED_LOADER := "speedloader_38"
const LOADER_ROUNDS := 6
var rounds := 1                       ## rounds this token carries (a round / shell: 1; a speed loader: up to 6)   # (gn7a-1116) a 40×46 mm grenade: Ø 40 mm × ~100 mm, ~230 g (M406 class) — the grenade launcher's round
var tag_kind := "shell_12ga"
var r_ := R                           ## my radius / length (KINDS[tag])
var len_ := LEN
var home := Transform3D()             ## where my box keeps me
var homes := 0                        ## (tests) times I went back to the box

func configure(id: String, tag := "shell_12ga") -> void:
	tag_kind = tag if KINDS.has(tag) else "shell_12ga"
	var K: Dictionary = KINDS[tag_kind]; r_ = float(K.r); len_ = float(K.len)
	prop_id = id; shape_kind = "cylinder"; size = Vector3(r_, len_, r_); material_name = "plastic"; color = Color(0.62, 0.08, 0.06)
	mass_kg = float(K.kg); mass_why = "a loaded 12-gauge shell: the plastic hull is mostly lead shot + powder inside (~40 g), not solid plastic"
	if tag_kind == "round_38":
		material_name = "steel"; color = Color(0.78, 0.6, 0.28)
		mass_why = "a .38 Special cartridge: a 10.2 g lead bullet + a brass case + powder ≈ 15 g (a solid brass rod this size would be ~24 g)"
	if tag_kind == "grenade_40":             # (gn7a)
		material_name = "steel"; color = Color(0.35, 0.38, 0.22)
		mass_why = "a 40×46 mm low-velocity grenade (M406 class): an aluminium case + an olive steel projectile with its fuze ≈ 230 g"
	set_meta("plug_tag", tag)
	if tag_kind == SPEED_LOADER:
		material_name = "plastic"; color = Color(0.08, 0.08, 0.09); rounds = LOADER_ROUNDS
		mass_why = "a revolver speed loader: a plastic/alloy body (~25 g) + six .38 Special cartridges (6 × 15 g)"
		set_meta("plug_tag", "round_38"); set_meta("speed_loader", true)   # it goes into the revolver's port, round noses (+Y) first
	set_meta("plugs", [{"at": Vector3(0, len_ * 0.5, 0), "dir": Vector3.UP}])     # the nose (+Y) goes in first
	# (gfgrab-1123, DK-GF-2) a LINE grip over the whole round (BONELAB Mag_12G_Shell: CylinderGrip r = the round, reach ∞ within the hover
	# sphere) — a finger anywhere on it takes it (was a POINT at −len/4: a fingertip had to pass within 3 cm of that one spot) — held OUT in the
	# fingers (hold_out, GlockSlidePar: along the fingers), never buried in the palm. No "pose": no white marker (guns8e4 G1 — a round is all grip).
	# (gfpolish-1124, DK-GF-9 "shells pose = GlockSlidePar" — hands study §1 row "Loose shotgun shell" + §3.2) pose "slide_par" (the fingers'
	# BONELAB GlockSlidePar curls) and "par": the round turns ALONG the finger line (primaryAxis), the nearer way (ignoreFlipOnZ: never flipped).
	grips = [{"at": Vector3.ZERO, "axis": Vector3.UP, "len": len_, "r": r_, "curl": Vector2(0.8, 0.75), "reach": 0.07, "hold_out": HOLD_OUT, "pose": "slide_par", "par": true}]
	grip_only = true                     # (g7a-1115) taken only at its grip (prop.gd) — the snap, like every gun

## (g7a-1115) a loose shell must not ROLL LIKE A BALL (Zeke 11-15): BONELAB cartridges are a capsule + a BOX with angular drag 0.7
## (research/bonelab_bullets_guns_2026-11-15.md §2.2 / row 10). Ours: the round body + a SQUARE RIM plate (2.2 R across, 1.2 cm) at the
## brass end — on its side it rests on a flat of the rim instead of a circle, and the angular damp bleeds the spin.
const RIM := Vector3(R * 2.2, 0.012, R * 2.2)
const ANG_DAMP := 0.7
static func rim_shape(r: float, len: float) -> Array:                  ## [size, local y] of the anti-roll rim box for a round of radius r
	return [Vector3(r * 2.2, minf(0.012, len * 0.2), r * 2.2), -len * 0.5 + minf(0.006, len * 0.1)]

func _ready() -> void:
	super._ready()
	var rs: Array = rim_shape(r_, len_)
	var cs := CollisionShape3D.new(); cs.name = "Rim"; var bx := BoxShape3D.new(); bx.size = rs[0]; cs.shape = bx; cs.position = Vector3(0, rs[1], 0)
	add_child(cs)
	angular_damp_mode = RigidBody3D.DAMP_MODE_COMBINE; angular_damp = ANG_DAMP
	for mi in find_children("*", "MeshInstance3D", true, false): (mi as MeshInstance3D).visible = false
	var hull := MeshInstance3D.new(); hull.mesh = mesh_for(tag_kind); add_child(hull)
	if tag_kind == SPEED_LOADER:                 # (guns8e2) the knob body is `hull` (bottom); the six rounds stand in a ring on it
		hull.position = Vector3(0, -len_ * 0.5 + LOADER_BODY_H * 0.5, 0)
		for k in LOADER_ROUNDS:
			var a := TAU * float(k) / float(LOADER_ROUNDS)
			var rm := MeshInstance3D.new(); rm.name = "LoaderRound%d" % k; rm.mesh = round_mesh()
			rm.position = Vector3(cos(a) * LOADER_RING_R, -len_ * 0.5 + LOADER_BODY_H - 0.004 + 0.0195, sin(a) * LOADER_RING_R); add_child(rm); _loader_rounds.append(rm)
		show_rounds()
const HOLD_OUT := Vector2(0.072, 0.012)  ## (gfgrab-1123) the round sits out along the fingers, ≥ 1.2 cm off the palm (in the curl, visible);
                                         ## (gfpolish-1124) its CENTRE 7.2 cm along them = BONELAB GlockSlidePar's handle (hands study §3.2: z 7.2 cm)
const LOADER_BODY_H := 0.016
const LOADER_RING_R := 0.0115
var _loader_rounds: Array = []
func show_rounds() -> void:
	for k in _loader_rounds.size(): (_loader_rounds[k] as Node3D).visible = k < rounds

## (guns8c-1121) the look of a round by its tag (the hip-draw ghost + my own hull use it)
static func mesh_for(tag: String) -> Mesh:
	if tag == "round_38": return round_mesh()
	if tag == SPEED_LOADER: return loader_body_mesh()
	if tag == "grenade_40": return grenade_mesh()
	return hull_mesh()

## the drawn shell: a red hull with a brass head (also the gun's ejected hull)
static var _mesh: Mesh
static func hull_mesh() -> Mesh:
	if _mesh: return _mesh
	var am := ArrayMesh.new()
	var red := StandardMaterial3D.new(); red.albedo_color = Color(0.62, 0.08, 0.06); red.roughness = 0.55
	var brass := StandardMaterial3D.new(); brass.albedo_color = Color(0.78, 0.6, 0.28); brass.metallic = 1.0; brass.roughness = 0.35
	var parts := [[R, LEN * 0.78, LEN * 0.11, red], [R * 1.04, LEN * 0.22, -LEN * 0.39, brass]]
	for pt in parts:
		var c := CylinderMesh.new(); c.top_radius = pt[0]; c.bottom_radius = pt[0]; c.height = pt[1]; c.radial_segments = 12; c.rings = 1
		var arr: Array = c.get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size(): v[i] += Vector3(0, float(pt[2]), 0)
		arr[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, pt[3])
	_mesh = am
	return am

## (x7a) the .38 round: a brass case (29 mm) + a grey lead nose (10 mm), along +Y, nose up — also the revolver's chamber/ejected look
static var _r38: Mesh
static func round_mesh() -> Mesh:
	if _r38: return _r38
	var am := ArrayMesh.new()
	var brass := StandardMaterial3D.new(); brass.albedo_color = Color(0.78, 0.6, 0.28); brass.metallic = 1.0; brass.roughness = 0.35
	var lead := StandardMaterial3D.new(); lead.albedo_color = Color(0.45, 0.45, 0.47); lead.metallic = 0.3; lead.roughness = 0.6
	var L38 := 0.039; var r := 0.0048
	var parts := [[r, r, 0.029, -L38 * 0.5 + 0.0145, brass], [r * 0.6, r * 0.93, 0.010, L38 * 0.5 - 0.005, lead]]
	for pt in parts:
		var c := CylinderMesh.new(); c.top_radius = pt[0]; c.bottom_radius = pt[1]; c.height = pt[2]; c.radial_segments = 10; c.rings = 1
		var arr: Array = c.get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size(): v[i] += Vector3(0, float(pt[3]), 0)
		arr[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, pt[4])
	_r38 = am
	return am

## (gn7a-1116) the 40 mm grenade: an aluminium case (40 mm) + an olive-drab projectile with a gold-yellow band and a rounded fuze nose,
## along +Y, nose up — also the grenade launcher's chamber/ejected look
static var _g40: Mesh
static func grenade_mesh() -> Mesh:
	if _g40: return _g40
	var am := ArrayMesh.new()
	var alu := StandardMaterial3D.new(); alu.albedo_color = Color(0.72, 0.72, 0.7); alu.metallic = 1.0; alu.roughness = 0.4
	var od := StandardMaterial3D.new(); od.albedo_color = Color(0.3, 0.33, 0.2); od.roughness = 0.6
	var band := StandardMaterial3D.new(); band.albedo_color = Color(0.85, 0.7, 0.15); band.roughness = 0.5
	var Lg := 0.10; var r := 0.02
	var parts := [[r, r, 0.04, -Lg * 0.5 + 0.02, alu], [r * 0.98, r * 0.98, 0.035, -Lg * 0.5 + 0.0575, od], [r * 0.99, r * 0.99, 0.006, -Lg * 0.5 + 0.043, band],
		[r * 0.35, r * 0.95, 0.025, Lg * 0.5 - 0.0125, od]]
	for pt in parts:
		var c := CylinderMesh.new(); c.top_radius = pt[0]; c.bottom_radius = pt[1]; c.height = pt[2]; c.radial_segments = 14; c.rings = 1
		var arr: Array = c.get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size(): v[i] += Vector3(0, float(pt[3]), 0)
		arr[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, pt[4])
	_g40 = am
	return am

static var _loader_body: Mesh
static func loader_body_mesh() -> Mesh:           ## (guns8e2) the speed loader's knob body: a black disc Ø 38 mm × 16 mm
	if _loader_body == null:
		var cm := CylinderMesh.new(); cm.top_radius = 0.019; cm.bottom_radius = 0.017; cm.height = LOADER_BODY_H; cm.radial_segments = 16; cm.rings = 1
		var m := StandardMaterial3D.new(); m.albedo_color = Color(0.08, 0.08, 0.09); m.roughness = 0.55; cm.material = m
		_loader_body = cm
	return _loader_body

func nose_world() -> Vector3: return global_transform * Vector3(0, len_ * 0.5, 0)
func axis_world() -> Vector3: return global_basis.y.normalized()

## loaded into a gun: out of the hand, back into my box (frozen there; followers snap to it)
func go_home() -> void:
	homes += 1
	if Net.ammo: Net.ammo.shell_used(self)       # (d7c-ammo-1115) online: the server's shell token for this load (before the teleport home)
	if has_meta("ammo_drawn") and Net.ammo:      # (d7c-ammo-1115) a shell DRAWN from the hip has no box: it's spent — it goes away
		if is_picked_up(): drop()
		Net.ammo.shell_spent(self); return
	if is_picked_up(): drop()
	if get("desktop_held") == true: set_meta("force_drop", true)
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	global_transform = home
	Props.snap(self)

func state() -> Dictionary:
	return {"id": prop_id, "held": is_picked_up() or desktop_held, "homes": homes, "rounds": rounds, "loader": has_meta("speed_loader"), "at": [global_position.x, global_position.y, global_position.z]}

## (g7a-1115) THE GUIDE ZONE for a shell: held near a HELD shotgun's loading port (tube not full), my hold target is bent onto the
## port's line nose-first (socket.gd guide — BONELAB 0.25 m / 45° / perc²).
const Socket := preload("res://scripts/socket.gd")
var guide_w := 0.0                   ## (tests)
func _hold_target(T: Transform3D) -> Transform3D:
	guide_w = 0.0
	if Net.get("firearms") == null or Net.firearms == null: return T
	var tag := str(get_meta("plug_tag", ""))
	var best = null; var bd := Socket.GUIDE_R
	var nose: Vector3 = T * Vector3(0, len_ * 0.5, 0)
	for g in Net.firearms.guns.values():
		if not is_instance_valid(g) or g.load_port == null or str(g.mech.gun.get("shell", "")) != tag: continue
		if not (g.is_picked_up() or g.desktop_held): continue
		var dd: float = (g.load_port as Node3D).global_position.distance_to(nose)
		if dd < bd: bd = dd; best = g
	if best == null: return T
	var into: Vector3 = (best.global_basis * (best.L.load_into as Vector3)).normalized()
	var r: Array = Socket.guide(T, Vector3(0, len_ * 0.5, 0), Vector3.UP, (best.load_port as Node3D).global_position, into)
	guide_w = r[1]
	return r[0]
