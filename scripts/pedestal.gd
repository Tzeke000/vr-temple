extends Node3D
## Stone pedestal with a labelled red button on top. Fires Net.do_action(action) when pressed.
## Front (label side) = local +Z.
var label := "EDM STAGE"
var action := "stage_on"
var height := 1.0
var button: Node3D

func _ready() -> void:
	var stone := StandardMaterial3D.new(); stone.albedo_color = Color(0.58, 0.55, 0.52); stone.roughness = 0.8
	var col := MeshInstance3D.new()
	var cm := BoxMesh.new(); cm.size = Vector3(0.34, height - 0.08, 0.34)
	col.mesh = cm; col.position.y = (height - 0.08) * 0.5; col.material_override = stone
	add_child(col)
	var top := MeshInstance3D.new()
	var tm := BoxMesh.new(); tm.size = Vector3(0.46, 0.08, 0.46)
	top.mesh = tm; top.position.y = height - 0.04; top.material_override = stone
	add_child(top)
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(0.46, height, 0.46)
	cs.shape = bs; cs.position.y = height * 0.5
	sb.add_child(cs); add_child(sb)
	button = Node3D.new(); button.set_script(load("res://scripts/press_button.gd"))
	button.position.y = height
	add_child(button)
	button.pressed.connect(func(): Net.do_action(action))
	var tag := Label3D.new()
	tag.text = label; tag.font_size = 48; tag.pixel_size = 0.0022; tag.outline_size = 10
	tag.modulate = Color(1, 0.92, 0.85)
	tag.position = Vector3(0, height - 0.22, 0.175)
	add_child(tag)
