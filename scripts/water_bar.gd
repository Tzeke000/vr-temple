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
	ped.label = "REFILL"; ped.action = "water_refill"; ped.position = Vector3(0.95, 0, 0.3)
	ped.flush_cap = true; ped.name = "RefillPedestal"; add_child(ped)   # (11-01) flush cap: a raised one rolled the steel ball off
	var sign_ := Label3D.new(); sign_.text = "WATER BAR — tilt one over another to pour"; sign_.pixel_size = 0.0018; sign_.font_size = 40; TextBoard.board(sign_)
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
	p.set_meta("shell_kg", p.mass)                      # (DK-96) its glass alone = density × size; the water it holds is added on top
	cups.append([p, lq, fill, col])

func _float_kit() -> void:
	_boat()
	_simple("float_steel_ball", "sphere", "metal", Vector3(0.035, 0, 0), Color(0.7, 0.72, 0.75), Vector3(0.2, TOP + 0.036, -0.25), 0.0)
	_simple("float_shell_ball", "sphere", "metal", Vector3(0.05, 0, 0), Color(0.85, 0.75, 0.3), Vector3(0.05, TOP + 0.051, -0.25), 0.07)
	_simple("float_wood_block", "box", "wood", Vector3(0.08, 0.08, 0.08), Color(0.7, 0.5, 0.3), Vector3(-0.1, TOP + 0.041, -0.25), 0.0)

## THE TOY BOAT (spec §5 P1, 10-27: "a toy wooden boat ~10–12 in looks like a U/C channel sled with a flag and a wooden
## cube; floating orientation/stability and flooding unconvincing" — research: hull shape, centre of mass vs centre of
## buoyancy, righting moment, water ingress, displaced volume). Now a small open dinghy, 28 cm (11 in):
##  · a real HULL: flat bottom + keel strip, flared sides (10°), a POINTED BOW (two planks meeting at the stem), a transom
##    at the stern, a thwart (seat) across — the cube "cabin" is gone; the mast + flag stay (the flag was the one thing
##    that read as a boat)
##  · it floats on its AIR: the planks alone (0.65 L of pine) would float it nearly awash; the open hull's inside
##    (0.88 L, a liquid.gd box cavity with `displaces`) is part of what it displaces until water gets in — so it rides
##    high (~4 cm freeboard), and wide + low-weighted it has a positive metacentric height (BM = I_wp/V ≈ 4 cm ≫ KG − KB
##    ≈ 1.5 cm): heel it and the centre of buoyancy moves to the low side, the righting moment stands it back up
##  · FLOODING is the vessel physics (liquid.gd immersion): push the gunwale under and water pours in over it (and you can
##    pour a glass into it, or tip it to empty it); the water inside is MASS. Flooded, it still floats — pine is lighter
##    than water (spec: "solid buoyant wood can float even when flooded") — just awash
const BOW_FLOOR := [Vector2(-0.0465, 0.05), Vector2(-0.0365, 0.05), Vector2(0.0465, 0.0), Vector2(-0.0365, -0.05), Vector2(-0.0465, -0.05)]
## (props-1105) the hull's INSIDE outline in the boat's frame, for the tub's water to stay out of (Zeke 10-29: "looking down
## into the boat it looks like there's water inside"): x from the transom to the stem, full width until the bow starts to
## taper, the floor to the gunwale. [x_stern, x_taper, x_stem, half_width, y_floor, y_gunwale]
const HULL_CLIP := [-0.115, 0.08, 0.165, 0.047, -0.01, 0.065]
func _boat() -> void:
	var wood := Color(0.62, 0.42, 0.25); var dark := Color(0.45, 0.3, 0.18)
	var sfl := deg_to_rad(10.0); var bow := atan2(0.05, 0.085)
	var boat := RigidBody3D.new(); boat.set_script(load("res://scripts/prop.gd")); boat.prop_id = "float_boat"
	boat.parts = [
		{"k": "box", "s": Vector3(0.20, 0.010, 0.09), "c": wood, "m": "wood", "o": Transform3D(Basis(), Vector3(-0.02, 0.005, 0)), "tex": "wood"},     # bottom
		# the BOW FLOOR follows the pointed bow (props-1105, Zeke 10-29 + 11-04 "little triangle holes in the bottom"): it was a
		# 5 cm-wide box under a bow that tapers from 10 cm to a point — two triangles of nothing either side of it, and its
		# tip poked out past the stem. Now the outline under the bow planks' outer faces, overlapping the bottom by 5 mm
		{"k": "prism", "s": Vector3(0.093, 0.010, 0.10), "pts": BOW_FLOOR, "c": wood, "m": "wood", "o": Transform3D(Basis(), Vector3(0.1215, 0.005, 0)), "tex": "wood"},
		{"k": "box", "s": Vector3(0.22, 0.008, 0.012), "c": dark, "m": "wood", "o": Transform3D(Basis(), Vector3(0.0, -0.004, 0))},                  # keel
		{"k": "box", "s": Vector3(0.20, 0.055, 0.010), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, sfl), Vector3(-0.02, 0.0325, 0.05)), "tex": "wood"},
		{"k": "box", "s": Vector3(0.20, 0.055, 0.010), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, -sfl), Vector3(-0.02, 0.0325, -0.05)), "tex": "wood"},
		{"k": "box", "s": Vector3(0.10, 0.055, 0.010), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.UP, bow), Vector3(0.1225, 0.0325, 0.025)), "tex": "wood"},
		{"k": "box", "s": Vector3(0.10, 0.055, 0.010), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.UP, -bow), Vector3(0.1225, 0.0325, -0.025)), "tex": "wood"},
		{"k": "box", "s": Vector3(0.010, 0.055, 0.105), "c": dark, "m": "wood", "o": Transform3D(Basis(), Vector3(-0.12, 0.0325, 0))},                # transom
		{"k": "box", "s": Vector3(0.03, 0.006, 0.09), "c": dark, "m": "wood", "o": Transform3D(Basis(), Vector3(-0.005, 0.045, 0))},                 # thwart
		{"k": "cylinder", "s": Vector3(0.005, 0.18, 0), "c": dark, "m": "wood", "o": Transform3D(Basis(), Vector3(0.04, 0.10, 0))},                  # mast
		{"k": "box", "s": Vector3(0.07, 0.045, 0.002), "c": Color(0.95, 0.3, 0.3), "m": "plastic", "o": Transform3D(Basis(), Vector3(0.004, 0.165, 0))}]   # flag
	var lq := Node3D.new(); lq.set_script(load("res://scripts/liquid.gd")); lq.name = "Hull"
	lq.shape = "box"; lq.half = Vector2(0.105, 0.042); lq.height = 0.05; lq.position = Vector3(-0.01, 0.035, 0)   # floor 0.01 → gunwale 0.06
	lq.displaces = true
	boat.add_child(lq)
	boat.set_meta("water_clip", HULL_CLIP); boat.add_to_group("water_clip")
	boat.position = Vector3(0.45, TOP + 0.012, -0.26); add_child(boat); Props.register(boat)   # (propguard-1112) z −0.26: at −0.22 its hull overlapped the bowl's (PS1)
	lq.shell_kg = boat.mass
	cups.append([boat, lq, 0.0, WATER])                  # REFILL empties it again

func _simple(id: String, kind: String, mat: String, size: Vector3, col: Color, at: Vector3, hollow: float) -> void:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.shape_kind = kind; p.material_name = mat; p.size = size; p.color = col; p.hollow = hollow
	p.position = at; add_child(p); Props.register(p)

func refill() -> void:
	for c in cups:
		var lq = c[1]
		lq.volume = lq.capacity() * c[2]; lq.color = c[3]
		if Net.online() and Net.is_server: Water._changed[lq.id] = true
