extends Node3D
## AVATAR ROOM (Zeke 10-23: "like VRChat — the avatar T-posed in the room and they can just click to
## wear that one"). A half-ring of stone plinths, one avatar each, standing at its NATURAL size in its
## T-pose with a nameplate and a pointable WEAR button (VR laser + trigger / desktop crosshair click).
## Wearing = Settings profile.avatar → my body rebuilds + Net.send_look tells everyone.
## Local +Z faces the visitors.

const RADIUS := 5.0
var _buttons := {}

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.82, 0.78, 0.74))
	var marble := PBR.mat("marble", 1.0)
	var sign := Label3D.new(); sign.text = "AVATARS"; sign.font_size = 110; sign.pixel_size = 0.006
	sign.outline_size = 16; sign.modulate = Color(0.75, 0.85, 1.0); sign.position = Vector3(0, 4.2, -RADIUS)
	add_child(sign)
	var ids := AvatarBodyList.ids()
	var n := ids.size()
	for i in n:
		# spread across a half ring facing +Z (toward the visitors)
		var a: float = lerp(-PI * 0.42, PI * 0.42, float(i) / max(n - 1, 1))
		var pos := Vector3(sin(a) * RADIUS, 0, -cos(a) * RADIUS)
		var plinth := Node3D.new(); plinth.position = pos
		plinth.rotation.y = atan2(-pos.x, -pos.z)          # each faces the room's centre
		add_child(plinth)
		var base := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.55; cm.bottom_radius = 0.62; cm.height = 0.3
		base.mesh = cm; base.position.y = 0.15; base.material_override = stone; plinth.add_child(base); Solid.box(base)
		var top := MeshInstance3D.new(); var tm := CylinderMesh.new(); tm.top_radius = 0.5; tm.bottom_radius = 0.5; tm.height = 0.04
		top.mesh = tm; top.position.y = 0.32; top.material_override = marble; plinth.add_child(top); Solid.decor(top)
		_show_avatar(plinth, ids[i])
		var tag := Label3D.new(); tag.text = ids[i].replace("_", " ").capitalize(); tag.font_size = 40; tag.pixel_size = 0.0025
		tag.outline_size = 8; tag.position = Vector3(0, 0.55, 0.62); plinth.add_child(tag)
		var btn := StaticBody3D.new(); btn.set_script(load("res://scripts/point_button.gd"))
		btn.label_text = "WEAR"; btn.size = Vector2(0.34, 0.13); btn.position = Vector3(0, 0.95, 0.75)
		plinth.add_child(btn)
		btn.pressed.connect(_wear.bind(ids[i]))
		_buttons[ids[i]] = btn
	_refresh()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k == "avatar": _refresh())

func _show_avatar(plinth: Node3D, id: String) -> void:
	var ps: PackedScene = load("res://avatars/%s/%s.vrm" % [id, id])
	if ps == null: return
	var m: Node3D = ps.instantiate()
	plinth.add_child(m)
	m.position.y = 0.34
	# VRMs import facing +Z; the plinth's +Z faces the visitors, so no turn needed. Hide first-person copies.
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		Solid.decor(mi)
		if (mi.layers & 8) != 0 and (mi.layers & 16) == 0: mi.visible = false
		else: mi.layers = 1
	# spring bones idle — a display, not a person (keeps it cheap)
	for sb in m.find_children("*", "SkeletonModifier3D", true, false): sb.active = false

func _wear(id: String) -> void:
	Settings.set_value("profile", "avatar", id)

func _refresh() -> void:
	var cur := str(Settings.get_value("profile", "avatar"))
	for id in _buttons:
		_buttons[id].active = id == cur
		_buttons[id].label_text = "WEARING" if id == cur else "WEAR"
