extends Node3D
## A weighing scale in the physics playground (strength + weight, 10-23): stand on it and it shows YOUR
## weight (your avatar's fitted body mass), or pile things on it. Every peer computes it from what it sees.
## (10-27, Zeke+Vale spec §7 P1 "reads 0 at the right edge but ~100.2 kg near the centre"): it judged a VR player by
## the XR ORIGIN (the play-space centre) — in room-scale your body is wherever you physically stand, often half a
## metre from the origin, so stepping onto the edge left the origin off the plate. Now it reads your BODY (XR Tools'
## PlayerBody, which follows the headset) and your FOOTPRINT (feet are ~0.26 m across, not a point): any part of you
## standing on the plate counts, and if the PlayerBody's floor IS the plate that alone counts. Props count by their
## collider footprint resting on the plate (not their centre). Summing + jump-off-to-zero are unchanged.
## Units: Settings profile/units "lb" (default — spec "default to pounds for this tester") or "kg"; the other unit
## is shown small underneath.
const SIZE := Vector2(0.8, 0.8)
const PLATE_H := 0.06
const FOOT_R := 0.13            ## m: half a stance width (heel-to-toe ~0.26 m) — your footprint around your body point
const KG_TO_LB := 2.20462262    ## exact by definition (1 lb = 0.45359237 kg, International Yard and Pound Agreement 1959)
var _label: Label3D
var _sub: Label3D
var _t := 0.0
var plate_body: StaticBody3D

func _ready() -> void:
	var plate := MeshInstance3D.new(); var pm := BoxMesh.new(); pm.size = Vector3(SIZE.x, PLATE_H, SIZE.y)
	var steel := StandardMaterial3D.new(); steel.albedo_color = Color(0.55, 0.57, 0.6); steel.metallic = 0.8; steel.roughness = 0.35
	plate.mesh = pm; plate.material_override = steel; plate.position = Vector3(0, PLATE_H * 0.5, 0)
	add_child(plate); plate_body = Solid.box(plate)
	var post := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.08, 1.3, 0.08)
	post.mesh = bm; post.material_override = steel; post.position = Vector3(0, 0.65, -SIZE.y * 0.5 - 0.06)
	add_child(post); Solid.box(post)
	var face := MeshInstance3D.new(); var fm := BoxMesh.new(); fm.size = Vector3(0.7, 0.3, 0.04)
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.05, 0.06, 0.07)
	face.mesh = fm; face.material_override = dark; face.position = Vector3(0, 1.4, -SIZE.y * 0.5 - 0.06)
	add_child(face); Solid.box(face)
	_label = Label3D.new(); _label.font_size = 80; _label.pixel_size = 0.0022; _label.outline_size = 0; TextBoard.mounted(_label, face)
	_label.modulate = Color(0.45, 1.0, 0.6); _label.position = face.position + Vector3(0, 0.02, 0.03)
	add_child(_label)
	_sub = Label3D.new(); _sub.font_size = 40; _sub.pixel_size = 0.0022; _sub.outline_size = 0; TextBoard.mounted(_sub, face)
	_sub.modulate = Color(0.45, 1.0, 0.6, 0.75); _sub.position = face.position + Vector3(0, -0.1, 0.03)
	add_child(_sub)
	var cap := Label3D.new(); cap.text = "STAND ON ME"; cap.font_size = 36; cap.pixel_size = 0.0022; cap.outline_size = 8; TextBoard.board(cap)
	cap.position = face.position + Vector3(0, 0.24, 0.03); add_child(cap)
	_show(0.0)

func top_y() -> float:
	return global_position.y + PLATE_H

## a circle of radius r (centre p, world) overlaps the plate's top rectangle, at plate height (feet within max_h above it)
func _circle_on_plate(p: Vector3, r: float, max_h := 0.12) -> bool:
	var l := to_local(p)
	if l.y < PLATE_H - 0.03 or l.y > PLATE_H + max_h: return false
	var dx: float = maxf(absf(l.x) - SIZE.x * 0.5, 0.0); var dz: float = maxf(absf(l.z) - SIZE.y * 0.5, 0.0)
	return dx * dx + dz * dz <= r * r

## a prop rests on the plate: its collider footprint overlaps the plate and its bottom is at the plate (or it sits within
## the column above it — a box on a box on the scale)
func _prop_on_plate(b) -> bool:
	# (cheap first: only things near the plate get the footprint test — the AABB of every collider of every prop in the world
	# every 0.2 s was a frame hitch the VR punch-vs-grab timing tripped over, xr/mech P1/P2, 10-27)
	var c0: Vector3 = b.global_position - global_position
	if Vector2(c0.x, c0.z).length_squared() > 1.0 or c0.y < -0.5 or c0.y > 2.2: return false
	var bb := _world_aabb(b)
	var l0 := to_local(bb.position); var l1 := to_local(bb.end)
	var lo := Vector3(minf(l0.x, l1.x), minf(l0.y, l1.y), minf(l0.z, l1.z)); var hi := Vector3(maxf(l0.x, l1.x), maxf(l0.y, l1.y), maxf(l0.z, l1.z))
	if hi.x < -SIZE.x * 0.5 or lo.x > SIZE.x * 0.5 or hi.z < -SIZE.y * 0.5 or lo.z > SIZE.y * 0.5: return false
	if lo.y < PLATE_H - 0.02 or lo.y > 1.6: return false                  # on the floor beside it / far above
	var c := to_local(b.global_position)                                   # resting on it (bottom at the plate) …
	if lo.y < PLATE_H + 0.03: return true
	return absf(c.x) <= SIZE.x * 0.5 and absf(c.z) <= SIZE.y * 0.5        # … or stacked over it
static var _shape_bb := {}
static func _world_aabb(b) -> AABB:
	var out := AABB(b.global_position, Vector3.ZERO); var first := true
	for cs in b.get_children():
		if cs is CollisionShape3D and cs.shape and not cs.disabled:
			if not _shape_bb.has(cs.shape): _shape_bb[cs.shape] = cs.shape.get_debug_mesh().get_aabb()
			var a: AABB = cs.global_transform * (_shape_bb[cs.shape] as AABB)
			out = a if first else out.merge(a); first = false
	return out

## where a player's feet are: a VR rig's PlayerBody (it follows the headset — the XR origin is just the play-space centre)
static func feet_of(pl) -> Vector3:
	var b = pl.get("body")
	if b is Node3D and is_instance_valid(b): return (b as Node3D).global_position
	return (pl as Node3D).global_position

## standing on it: the PlayerBody says its floor IS the plate, or the footprint overlaps the plate at plate height
func player_on(pl) -> bool:
	var b = pl.get("body")
	if b is Object and is_instance_valid(b) and b.get("ground_node") == plate_body and b.get("on_ground") == true: return true
	return _circle_on_plate(feet_of(pl) + Vector3(0, 0.02, 0), FOOT_R)

func total_kg() -> float:
	var kg := 0.0
	for id in Props._props:
		var b = Props._props[id]
		if is_instance_valid(b) and not b.is_picked_up() and not b.get("desktop_held") and _prop_on_plate(b): kg += b.mass
	var me = Net.world.player if Net.world else null
	if me and me.get("rig_kind") != "bot" and player_on(me): kg += Strength.body_kg(me)
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra.iris: continue                                  # I float: I weigh nothing on a scale
		var hp: Vector3 = ra._head.global_position
		if hp.y - global_position.y < 2.3 and _circle_on_plate(Vector3(hp.x, top_y() + 0.02, hp.z), FOOT_R): kg += Strength.avatar_kg(ra)
	return kg

static func fmt(kg: float, units: String) -> Array:
	var lb := kg * KG_TO_LB
	return ["%.1f lb" % lb, "%.1f kg" % kg] if units != "kg" else ["%.1f kg" % kg, "%.1f lb" % lb]

func _show(kg: float) -> void:
	var u = Settings.get_value("profile", "units")
	var f := fmt(kg, str(u) if u != null else "lb")
	_label.text = f[0]; _sub.text = f[1]

func reading() -> Dictionary:
	var kg := total_kg()
	return {"kg": snappedf(kg, 0.01), "text": _label.text, "sub": _sub.text}

func _process(delta: float) -> void:
	_t += delta
	if _t < 0.2: return
	_t = 0.0
	_show(total_kg())
