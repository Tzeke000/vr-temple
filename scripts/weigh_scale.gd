extends Node3D
## A weighing scale in the physics playground (strength + weight, 10-23): stand on it and it shows YOUR
## weight (your avatar's fitted body mass), or pile things on it. Every peer computes it from what it sees.
const SIZE := Vector2(0.8, 0.8)
var _label: Label3D
var _t := 0.0

func _ready() -> void:
	var plate := MeshInstance3D.new(); var pm := BoxMesh.new(); pm.size = Vector3(SIZE.x, 0.06, SIZE.y)
	var steel := StandardMaterial3D.new(); steel.albedo_color = Color(0.55, 0.57, 0.6); steel.metallic = 0.8; steel.roughness = 0.35
	plate.mesh = pm; plate.material_override = steel; plate.position = Vector3(0, 0.03, 0)
	add_child(plate); Solid.box(plate)
	var post := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.08, 1.3, 0.08)
	post.mesh = bm; post.material_override = steel; post.position = Vector3(0, 0.65, -SIZE.y * 0.5 - 0.06)
	add_child(post); Solid.box(post)
	var face := MeshInstance3D.new(); var fm := BoxMesh.new(); fm.size = Vector3(0.7, 0.3, 0.04)
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.05, 0.06, 0.07)
	face.mesh = fm; face.material_override = dark; face.position = Vector3(0, 1.4, -SIZE.y * 0.5 - 0.06)
	add_child(face); Solid.box(face)
	_label = Label3D.new(); _label.font_size = 96; _label.pixel_size = 0.0022; _label.outline_size = 0
	_label.modulate = Color(0.45, 1.0, 0.6); _label.position = face.position + Vector3(0, 0, 0.03)
	add_child(_label)
	var cap := Label3D.new(); cap.text = "STAND ON ME"; cap.font_size = 36; cap.pixel_size = 0.0022; cap.outline_size = 8
	cap.position = face.position + Vector3(0, 0.24, 0.03); add_child(cap)
	_label.text = "0.0 kg"

func _on_plate(p: Vector3, max_h := 1.6) -> bool:
	var l := to_local(p)
	return abs(l.x) <= SIZE.x * 0.5 and abs(l.z) <= SIZE.y * 0.5 and l.y > 0.0 and l.y < max_h

func total_kg() -> float:
	var kg := 0.0
	for id in Props._props:
		var b = Props._props[id]
		if is_instance_valid(b) and not b.is_picked_up() and not b.get("desktop_held") and _on_plate(b.global_position): kg += b.mass
	var me = Net.world.player if Net.world else null
	if me and me.get("rig_kind") != "bot":
		var feet: Vector3 = me.global_position
		if _on_plate(feet + Vector3(0, 0.02, 0), 0.25): kg += Strength.body_kg(me)
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra.iris: continue                                  # I float: I weigh nothing on a scale
		var hp: Vector3 = ra._head.global_position
		if _on_plate(Vector3(hp.x, global_position.y + 0.05, hp.z), 0.2) and hp.y - global_position.y < 2.3: kg += Strength.avatar_kg(ra)
	return kg

func _process(delta: float) -> void:
	_t += delta
	if _t < 0.2: return
	_t = 0.0
	_label.text = "%.1f kg" % total_kg()
