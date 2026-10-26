extends Node3D
## JOINT GARDEN — PHYSICS PASS 6 (gap #6: "no joints at all — no doors, levers, seesaws, swings").
## Real Jolt hinges (HingeJoint3D: Godot-Jolt supports the hinge, its limits and motors; NOT the soft-limit params —
## bias/softness/relaxation only warn, so none are set). Each moving part is an ordinary synced Prop marked `jointed`:
## grab it and the joint decides how it moves (you swing a door, you don't lift it); whoever simulates it (the server
## at rest, the grabber while held) runs the joint, everyone else follows its transform. Local +Z faces the visitors.
##   DOOR    — a hollow-core door (~15 kg) on a vertical hinge in a frame, swings ±100°, damped like a real door
##   LEVER   — a steel lever on a base, ±35°; pull it toward you and the LAMP comes on, push it back and it goes off
##              (every player reads the same synced lever, so everyone sees the same lamp)
##   SEESAW  — a plank on a fulcrum, ±16°: stand on an end, drop a crate on it, roll a ball down it
##   SWING   — a seat on two ropes hanging from a frame: push it, or sit-ride it with your hand
## A hinge's axis is the joint node's local Z (Godot convention), so each joint is turned to point Z along its axis.

const DOOR_AT := Vector3(-2.2, 0, 0)
const LEVER_AT := Vector3(-0.5, 0, 0.8)
const LAMP_AT := Vector3(0.3, 0, 0.3)
const SEESAW_AT := Vector3(1.6, 0, 0.6)
const SWING_AT := Vector3(4.6, 0, 0)
const BAG_AT := Vector3(3.05, 0, -0.75)
const CURTAIN_AT := Vector3(-3.75, 0, 0)
var curtain: SoftBody3D
var lever: RigidBody3D
var _lamp: OmniLight3D
var _bulb: StandardMaterial3D
var lamp_on := false

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.8, 0.77, 0.74))
	var wood := PBR.mat("wood", 1.0, Color(0.62, 0.56, 0.5))
	var sign := Label3D.new(); sign.text = "HINGES & LEVERS"; sign.font_size = 80; sign.pixel_size = 0.005
	sign.outline_size = 14; sign.modulate = Color(0.75, 0.9, 1.0); sign.position = Vector3(1.2, 3.4, -0.6)
	add_child(sign)
	_door(wood)
	_lever(stone)
	_seesaw(stone)
	_swing(wood)
	_punching_bag(wood)
	_curtain(wood)

# ---------- helpers ----------
func _block(size: Vector3, at: Vector3, m: Material) -> StaticBody3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	add_child(mi)
	return Solid.box(mi)

func _part_prop(id: String, parts: Array, at: Transform3D) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.parts = parts; p.jointed = true
	p.transform = at
	add_child(p); Props.register(p)
	return p

## a hinge between a static anchor and a prop, its axis along `axis` (local garden frame), through `pivot`
func _hinge(anchor: Node3D, p: RigidBody3D, pivot: Vector3, axis: Vector3, lo_deg: float, hi_deg: float, limited := true) -> HingeJoint3D:
	var j := HingeJoint3D.new()
	var z := axis.normalized()
	var x := (Vector3.UP if abs(z.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).cross(z).normalized()
	j.transform = Transform3D(Basis(x, z.cross(x), z), pivot)
	add_child(j)
	j.node_a = j.get_path_to(anchor); j.node_b = j.get_path_to(p)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, limited)
	if limited:
		j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(lo_deg))
		j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(hi_deg))
	return j

static func _box(size: Vector3, at: Vector3, col: Color, mat := "wood") -> Dictionary:
	return {"k": "box", "s": size, "c": col, "m": mat, "o": Transform3D(Basis(), at)}

# ---------- the pieces ----------
## CLOTH: a curtained doorway next to the door — walk through it, push it aside with your hand, throw a ball at it
func _curtain(wood: Material) -> void:
	var w := 0.95; var h := 2.0
	_block(Vector3(0.1, h + 0.1, 0.1), CURTAIN_AT + Vector3(-w * 0.5 - 0.06, (h + 0.1) * 0.5, 0), wood)
	_block(Vector3(0.1, h + 0.1, 0.1), CURTAIN_AT + Vector3(w * 0.5 + 0.06, (h + 0.1) * 0.5, 0), wood)
	_block(Vector3(w + 0.22, 0.1, 0.1), CURTAIN_AT + Vector3(0, h + 0.15, 0), wood)
	curtain = SoftBody3D.new(); curtain.set_script(load("res://scripts/cloth.gd")); curtain.name = "Curtain"
	curtain.cloth_size = Vector2(w, h - 0.12); curtain.cells = Vector2i(10, 20); curtain.pin_edge = "top"
	curtain.color = Color(0.45, 0.08, 0.1); curtain.trim = Color(0.9, 0.72, 0.3); curtain.emblem = false
	curtain.wind = Vector3(0.25, 0, 0.15); curtain.gust = 0.3
	curtain.position = CURTAIN_AT + Vector3(0, h + 0.1 - (h - 0.12) * 0.5, 0.07)
	add_child(curtain)


func _door(wood: Material) -> void:
	var w := 0.9; var h := 2.0
	var post := _block(Vector3(0.12, h + 0.1, 0.12), DOOR_AT + Vector3(-w * 0.5 - 0.07, (h + 0.1) * 0.5, 0), wood)
	_block(Vector3(0.12, h + 0.1, 0.12), DOOR_AT + Vector3(w * 0.5 + 0.07, (h + 0.1) * 0.5, 0), wood)
	_block(Vector3(w + 0.26, 0.12, 0.12), DOOR_AT + Vector3(0, h + 0.16, 0), wood)
	var col := Color(0.55, 0.36, 0.22)
	# body origin AT THE HINGE (left edge, mid-height): the slab hangs off to +X
	var door := _part_prop("jg_door", [
		_box(Vector3(w - 0.01, h - 0.02, 0.045), Vector3(w * 0.5, 0, 0), col),
		_box(Vector3(0.03, 0.03, 0.12), Vector3(w - 0.09, -0.05, 0), Color(0.75, 0.7, 0.4), "metal")],   # handle (both faces)
		Transform3D(Basis(), DOOR_AT + Vector3(-w * 0.5, h * 0.5 + 0.02, 0)))
	door.grips = [{"at": Vector3(w - 0.09, -0.05, 0.075), "curl": Vector2(0.8, 0.7)},     # the handle, from either side
		{"at": Vector3(w - 0.09, -0.05, -0.075), "curl": Vector2(0.8, 0.7)}]
	door.mass = 15.0                                        # a hollow-core door (the solid slab would be ~47 kg)
	door.angular_damp = 1.2                                 # air + hinge friction: it doesn't swing forever
	_hinge(post, door, DOOR_AT + Vector3(-w * 0.5, h * 0.5 + 0.02, 0), Vector3.UP, -100.0, 100.0)

func _lever(stone: Material) -> void:
	var base := _block(Vector3(0.3, 0.5, 0.3), LEVER_AT + Vector3(0, 0.25, 0), stone)
	var steel := Color(0.72, 0.74, 0.78)
	lever = _part_prop("jg_lever", [
		_box(Vector3(0.04, 0.55, 0.04), Vector3(0, 0.275, 0), steel, "metal"),
		{"k": "ball", "s": Vector3(0.05, 0, 0), "c": Color(0.85, 0.15, 0.15), "m": "plastic", "o": Transform3D(Basis(), Vector3(0, 0.57, 0))}],
		Transform3D(Basis(), LEVER_AT + Vector3(0, 0.52, 0)))
	lever.grips = [{"at": Vector3(0, 0.47, 0), "curl": Vector2(0.95, 0.9)}]   # the bar under the knob, fist round it
	lever.angular_damp = 2.0
	lever.mass = 1.5                                         # a hollow lever (a solid steel bar would be 6.5 kg)
	_hinge(base, lever, LEVER_AT + Vector3(0, 0.52, 0), Vector3.RIGHT, -35.0, 35.0)
	# the lamp it switches
	_block(Vector3(0.08, 2.2, 0.08), LAMP_AT + Vector3(0, 1.1, 0), stone)
	var bulb := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.14; sm.height = 0.28; bulb.mesh = sm
	_bulb = StandardMaterial3D.new(); _bulb.albedo_color = Color(0.3, 0.3, 0.28); _bulb.emission_enabled = true; _bulb.emission = Color(1, 0.85, 0.5)
	_bulb.emission_energy_multiplier = 0.0; bulb.material_override = _bulb; bulb.position = LAMP_AT + Vector3(0, 2.3, 0); add_child(bulb)
	_lamp = OmniLight3D.new(); _lamp.position = LAMP_AT + Vector3(0, 2.3, 0); _lamp.light_color = Color(1, 0.85, 0.55)
	_lamp.omni_range = 7.0; _lamp.light_energy = 0.0; add_child(_lamp)

func _seesaw(stone: Material) -> void:
	var piv := SEESAW_AT + Vector3(0, 0.5, 0)
	var fulcrum := _block(Vector3(0.3, 0.42, 0.4), SEESAW_AT + Vector3(0, 0.21, 0), stone)
	var plank := _part_prop("jg_seesaw", [
		_box(Vector3(0.32, 0.07, 3.0), Vector3(0, 0, 0), Color(0.6, 0.42, 0.26)),
		_box(Vector3(0.3, 0.2, 0.04), Vector3(0, 0.12, 1.25), Color(0.5, 0.3, 0.2)),          # end stops (something to push against)
		_box(Vector3(0.3, 0.2, 0.04), Vector3(0, 0.12, -1.25), Color(0.5, 0.3, 0.2))],
		Transform3D(Basis(), piv))
	plank.mass = 22.0                                       # a real seesaw plank
	_hinge(fulcrum, plank, piv, Vector3.RIGHT, -16.0, 16.0)

func _swing(wood: Material) -> void:
	var top := 2.4
	for sx in [-0.6, 0.6]:
		for sz in [-0.5, 0.5]:
			_block(Vector3(0.08, top + 0.1, 0.08), SWING_AT + Vector3(sx, (top + 0.1) * 0.5, sz * 0.6), wood)
	var bar := _block(Vector3(1.4, 0.1, 0.1), SWING_AT + Vector3(0, top + 0.05, 0), wood)
	var rope := Color(0.85, 0.8, 0.65)
	var drop := 1.85
	# (10-26 field test "the swing is rigid rods"): the seat hangs on TWO REAL ROPES (rope_chain + prop.gd's one-sided rope
	# constraint) — it swings, twists a little, and goes slack if you push it up — instead of a rigid hinge
	var seat := _part_prop("jg_swing", [
		_box(Vector3(0.5, 0.04, 0.28), Vector3(0, -drop, 0), Color(0.55, 0.35, 0.2))],
		Transform3D(Basis(), SWING_AT + Vector3(0, top, 0)))
	seat.angular_damp = 0.15                                # a swing keeps going a good while
	for sx in [-0.22, 0.22]:
		var rp := Node3D.new(); rp.set_script(load("res://scripts/rope_chain.gd"))
		rp.top = to_global(SWING_AT + Vector3(sx, top, 0)); rp.length = drop - 0.02; rp.radius = 0.009; rp.color = rope
		rp.anchor_body = bar; rp.end_body = seat; rp.weight_bearing = true
		add_child.call_deferred(rp)

## A PUNCHING BAG on a real rope (rope_chain.gd): 25 kg, hangs 1.2 m on the rope from a gallows arm — punch it, shove
## it, swing it into the seesaw. The bag is a synced prop on the rope; you can grab it (it's jointed: the rope holds it).
func _punching_bag(wood: Material) -> void:
	var top := BAG_AT + Vector3(0, 2.75, 0)
	_block(Vector3(0.12, 2.85, 0.12), BAG_AT + Vector3(0, 1.425, -0.55), wood)              # post
	var arm := _block(Vector3(0.1, 0.1, 0.7), BAG_AT + Vector3(0, 2.8, -0.25), wood)           # arm over the bag
	var bag := _part_prop("jg_bag", [
		{"k": "cylinder", "s": Vector3(0.17, 0.75, 0), "c": Color(0.45, 0.12, 0.1), "m": "rubber", "o": Transform3D(), "tex": "leather"},
		{"k": "cylinder", "s": Vector3(0.12, 0.05, 0), "c": Color(0.15, 0.15, 0.15), "m": "rubber", "o": Transform3D(Basis(), Vector3(0, 0.4, 0))}],
		Transform3D(Basis(), top + Vector3(0, -1.2 - 0.425, 0)))
	bag.mass = 25.0
	bag.angular_damp = 0.6
	var rope := Node3D.new(); rope.set_script(load("res://scripts/rope_chain.gd"))
	rope.top = to_global(top); rope.length = 1.2; rope.segments = 8
	rope.anchor_body = arm; rope.end_body = bag; rope.weight_bearing = true
	add_child(rope)
	_rope = rope

var _rope: Node3D
# ---------- the lamp follows the lever (every peer reads the same synced lever) ----------
func lever_deg() -> float:
	if lever == null: return 0.0
	var up: Vector3 = (global_transform.basis.inverse() * lever.global_transform.basis).y
	return rad_to_deg(atan2(up.z, up.y))                     # + = pulled toward the visitors

func _physics_process(_delta: float) -> void:
	var a := lever_deg()
	if not lamp_on and a > 22.0: lamp_on = true; Impacts.play(lever.global_position, "metal", 1.0, 0.3, 0.05)
	elif lamp_on and a < -22.0: lamp_on = false; Impacts.play(lever.global_position, "metal", 1.0, 0.3, 0.05)
	var target := 2.5 if lamp_on else 0.0
	_lamp.light_energy = lerpf(_lamp.light_energy, target, 0.15)
	_bulb.emission_energy_multiplier = _lamp.light_energy * 2.0
	_bulb.albedo_color = Color(1, 0.95, 0.8) if lamp_on else Color(0.3, 0.3, 0.28)

func state() -> Dictionary:
	var out := {"lever_deg": snappedf(lever_deg(), 0.1), "lamp_on": lamp_on}
	if _rope: out["rope"] = Array(_rope.points()).map(func(v): return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)])
	for id in ["jg_door", "jg_seesaw", "jg_swing"]:
		var p = Props._props.get(id)
		if p: out[id] = {"at": [snappedf(p.global_position.x, 0.01), snappedf(p.global_position.y, 0.01), snappedf(p.global_position.z, 0.01)],
			"rot_deg": [snappedf(p.rotation_degrees.x, 0.1), snappedf(p.rotation_degrees.y, 0.1), snappedf(p.rotation_degrees.z, 0.1)], "w": snappedf(p.angular_velocity.length(), 0.01)}
	var sw = Props._props.get("jg_swing")                      # its ropes: how far each attach point is from its anchor vs the
	if sw and not sw.ropes.is_empty():                         # rope's length (> length + a few cm = a stretched rope)
		var over := 0.0; var seat_y := 0.0
		for r in sw.ropes:
			over = maxf(over, (sw.global_transform * (r.local as Vector3)).distance_to(r.anchor) - float(r.len))
			seat_y += (sw.global_transform * (r.local as Vector3)).y / sw.ropes.size()
		out["swing_ropes"] = {"n": sw.ropes.size(), "max_over": snappedf(over, 0.001), "seat_y": snappedf(seat_y, 0.01), "bar_y": snappedf((sw.ropes[0].anchor as Vector3).y, 0.01)}
	return out
