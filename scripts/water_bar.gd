extends Node3D
## WATER BAR (Zeke 10-23): a table with a pitcher of water, empty glasses, a glass of juice and a bowl — tilt one over
## another and it pours (liquid.gd), colours mix. REFILL (Net action water_refill) resets everything (authority).
const TOP := 0.76
var cups := []          # [prop, liquid, start volume fraction, start colour]
const WATER := Color(0.55, 0.78, 0.95, 0.5)
const JUICE := Color(1.0, 0.6, 0.12, 0.85)

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.5, 0.36, 0.25))
	var top := MeshInstance3D.new(); var tm := BoxMesh.new(); tm.size = Vector3(1.3, 0.06, 0.7)
	top.mesh = tm; top.position = Vector3(0, TOP - 0.03, 0); top.material_override = wood; add_child(top); Solid.box(top)
	for x in [-0.58, 0.58]:
		for z in [-0.28, 0.28]:
			var leg := MeshInstance3D.new(); var lm := BoxMesh.new(); lm.size = Vector3(0.06, TOP - 0.06, 0.06)
			leg.mesh = lm; leg.position = Vector3(x, (TOP - 0.06) * 0.5, z); leg.material_override = wood; add_child(leg); Solid.box(leg)
	# id, outer r, outer h, inner r, inner h, fill fraction, colour, local x, z
	_cup("water_pitcher", 0.065, 0.22, 0.058, 0.2, 0.85, WATER, -0.4, 0.05)
	_cup("water_glass_0", 0.038, 0.12, 0.033, 0.11, 0.0, WATER, -0.1, 0.12)
	_cup("water_glass_1", 0.038, 0.12, 0.033, 0.11, 0.0, WATER, 0.05, 0.12)
	_cup("water_juice", 0.038, 0.12, 0.033, 0.11, 0.7, JUICE, 0.2, 0.12)
	_cup("water_bowl", 0.09, 0.07, 0.083, 0.06, 0.0, WATER, 0.42, -0.08)
	# WILL IT FLOAT? — a tub beside the bar + things to drop in it
	var tub := Node3D.new(); tub.set_script(load("res://scripts/water_tub.gd")); tub.name = "Tub"; tub.position = Vector3(2.0, 0, 0.1)
	add_child(tub)
	_float_kit()
	var ped := Node3D.new(); ped.set_script(load("res://scripts/pedestal.gd"))
	ped.label = "REFILL"; ped.action = "water_refill"; ped.position = Vector3(0.95, 0, 0.3); add_child(ped)
	var sign_ := Label3D.new(); sign_.text = "WATER BAR — tilt one over another to pour"; sign_.pixel_size = 0.0018; sign_.font_size = 40
	sign_.outline_size = 8; sign_.position = Vector3(0, 1.5, -0.35); sign_.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign_)

func _cup(id: String, r: float, h: float, ir: float, ih: float, fill: float, col: Color, x: float, z: float) -> void:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.shape_kind = "cylinder"; p.material_name = "glass"; p.size = Vector3(r, h, 0); p.color = Color(0.85, 0.92, 1.0)
	p.hollow = 0.12; p.position = Vector3(x, TOP + h * 0.5 + 0.002, z)
	p.vis_model = "res://props/pint_glass/pint_glass.glb"; p.vis_fit = true     # an open, tapered glass (10-26, CC0)
	var lq := Node3D.new(); lq.set_script(load("res://scripts/liquid.gd"))
	lq.radius = ir; lq.height = ih; lq.position = Vector3(0, (h - ih) * 0.5, 0)    # the inside sits on the glass bottom
	lq.volume = lq.capacity() * fill if fill > 0.0 else 0.0
	lq.color = col
	p.add_child(lq)
	add_child(p); Props.register(p)
	lq.shell_kg = p.mass
	cups.append([p, lq, fill, col])

func _float_kit() -> void:
	var wood := Color(0.62, 0.42, 0.25)
	var boat := RigidBody3D.new(); boat.set_script(load("res://scripts/prop.gd")); boat.prop_id = "float_boat"
	boat.parts = [
		{"k": "box", "s": Vector3(0.24, 0.03, 0.1), "c": wood, "m": "wood", "o": Transform3D()},
		{"k": "box", "s": Vector3(0.24, 0.05, 0.012), "c": wood, "m": "wood", "o": Transform3D(Basis(), Vector3(0, 0.035, 0.044))},
		{"k": "box", "s": Vector3(0.24, 0.05, 0.012), "c": wood, "m": "wood", "o": Transform3D(Basis(), Vector3(0, 0.035, -0.044))},
		{"k": "box", "s": Vector3(0.07, 0.05, 0.06), "c": Color(0.9, 0.9, 0.85), "m": "wood", "o": Transform3D(Basis(), Vector3(-0.03, 0.05, 0))},
		{"k": "cylinder", "s": Vector3(0.006, 0.16, 0), "c": wood, "m": "wood", "o": Transform3D(Basis(), Vector3(0.04, 0.1, 0))},
		{"k": "box", "s": Vector3(0.002, 0.09, 0.07), "c": Color(0.95, 0.3, 0.3), "m": "plastic", "o": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.075, 0.12, 0))}]
	boat.position = Vector3(0.45, TOP + 0.02, -0.22); add_child(boat); Props.register(boat)
	_simple("float_steel_ball", "sphere", "metal", Vector3(0.035, 0, 0), Color(0.7, 0.72, 0.75), Vector3(0.2, TOP + 0.036, -0.25), 0.0)
	_simple("float_shell_ball", "sphere", "metal", Vector3(0.05, 0, 0), Color(0.85, 0.75, 0.3), Vector3(0.05, TOP + 0.051, -0.25), 0.07)
	_simple("float_wood_block", "box", "wood", Vector3(0.08, 0.08, 0.08), Color(0.7, 0.5, 0.3), Vector3(-0.1, TOP + 0.041, -0.25), 0.0)

func _simple(id: String, kind: String, mat: String, size: Vector3, col: Color, at: Vector3, hollow: float) -> void:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.shape_kind = kind; p.material_name = mat; p.size = size; p.color = col; p.hollow = hollow
	p.position = at; add_child(p); Props.register(p)

func refill() -> void:
	for c in cups:
		var lq = c[1]
		lq.volume = lq.capacity() * c[2]; lq.color = c[3]
		if Net.online() and Net.is_server: Water._changed[lq.id] = true
