extends Node3D
## AVATAR ROOM (Zeke 10-23: "like VRChat — the avatar T-posed in the room and they can just click to
## wear that one… in their own specific room… make the room bigger as the collection grows").
## A building outside the temple with "AVATAR ROOM" over the door. Inside: a half-ring of stone
## plinths, one avatar each at its NATURAL size in T-pose, nameplate + pointable WEAR button.
## The ring radius and the room grow with the number of avatars (≈1.4 m of arc per plinth).
## Wearing = Settings profile.avatar → my body rebuilds + Net.send_look tells everyone.
## Local +Z = the doorway side (visitors come in from +Z).

const ARC_PER_AVATAR := 1.4
const ARC := PI * 0.84
var RADIUS := 5.0
var room_half := Vector2.ZERO          # half width (x), half depth (z) — world.gd keeps grass out
var _buttons := {}

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.82, 0.78, 0.74))
	var marble := PBR.mat("marble", 1.0)
	var ids := AvatarBodyList.ids() + AvatarBodyList.private_ids()     # my private ones show only on MY PC
	var n := ids.size()
	RADIUS = max(5.0, n * ARC_PER_AVATAR / ARC)
	_build_room(stone)
	for i in n:
		# spread across a half ring facing +Z (toward the visitors)
		var a: float = lerp(-ARC * 0.5, ARC * 0.5, float(i) / max(n - 1, 1))
		var pos := Vector3(sin(a) * RADIUS, 0, -cos(a) * RADIUS)
		var plinth := Node3D.new(); plinth.position = pos
		plinth.rotation.y = atan2(-pos.x, -pos.z)          # each faces the room's centre
		add_child(plinth)
		var base := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.55; cm.bottom_radius = 0.62; cm.height = 0.3
		base.mesh = cm; base.position.y = 0.15; base.material_override = stone; plinth.add_child(base); Solid.box(base)
		var top := MeshInstance3D.new(); var tm := CylinderMesh.new(); tm.top_radius = 0.5; tm.bottom_radius = 0.5; tm.height = 0.04
		top.mesh = tm; top.position.y = 0.32; top.material_override = marble; plinth.add_child(top); Solid.decor(top)
		_show_avatar(plinth, ids[i])
		var nice: String = ids[i].trim_prefix("my:").replace("_", " ").capitalize() + ("  (yours)" if AvatarBodyList.is_private(ids[i]) else "")
		if AvatarBodyList.owner_of(ids[i]) != "": nice += "  (%s's)" % AvatarBodyList.owner_of(ids[i])
		var tag := Label3D.new(); tag.text = nice; tag.font_size = 40; tag.pixel_size = 0.0025
		tag.outline_size = 8; tag.position = Vector3(0, 0.55, 0.62); plinth.add_child(tag)
		var btn := StaticBody3D.new(); btn.set_script(load("res://scripts/point_button.gd"))
		btn.label_text = "WEAR"; btn.size = Vector2(0.34, 0.13); btn.position = Vector3(0, 0.95, 0.75)
		plinth.add_child(btn)
		btn.pressed.connect(_wear.bind(ids[i]))
		_buttons[ids[i]] = btn
	_refresh()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k == "avatar": _refresh())

## The building: floor, walls, ceiling, a doorway in the front (+Z) wall, sign over it, indoor lights.
func _build_room(stone: Material) -> void:
	var hw: float = RADIUS + 2.2                  # inner half width
	var z0: float = -RADIUS - 1.6                 # back wall (inner face)
	var z1: float = 3.6                           # front wall (inner face)
	var h := 4.6; var t := 0.3
	room_half = Vector2(hw + t, (z1 - z0) * 0.5 + t)
	var cz := (z0 + z1) * 0.5
	var floor_m := PBR.mat("marble", 1.6, Color(0.8, 0.8, 0.84))
	_block(Vector3(hw * 2 + 2 * t, 0.06, z1 - z0 + 2 * t), Vector3(0, 0.03, cz), floor_m)
	_block(Vector3(hw * 2 + 2 * t, t, z1 - z0 + 2 * t), Vector3(0, h + t * 0.5, cz), stone)
	_block(Vector3(t, h, z1 - z0 + 2 * t), Vector3(-hw - t * 0.5, h * 0.5, cz), stone)
	_block(Vector3(t, h, z1 - z0 + 2 * t), Vector3(hw + t * 0.5, h * 0.5, cz), stone)
	_block(Vector3(hw * 2 + 2 * t, h, t), Vector3(0, h * 0.5, z0 - t * 0.5), stone)
	var door := 2.6; var side := hw - door * 0.5
	_block(Vector3(side + t, h, t), Vector3(-hw + side * 0.5 - t * 0.5, h * 0.5, z1 + t * 0.5), stone)
	_block(Vector3(side + t, h, t), Vector3(hw - side * 0.5 + t * 0.5, h * 0.5, z1 + t * 0.5), stone)
	_block(Vector3(door, h - 3.0, t), Vector3(0, 3.0 + (h - 3.0) * 0.5, z1 + t * 0.5), stone)
	var sign := Label3D.new(); sign.text = "AVATAR ROOM"; sign.font_size = 96; sign.pixel_size = 0.005
	sign.outline_size = 14; sign.modulate = Color(0.75, 0.85, 1.0); sign.position = Vector3(0, 3.7, z1 + t + 0.02)
	add_child(sign)
	for lx in [-RADIUS * 0.6, 0.0, RADIUS * 0.6]:
		var l := OmniLight3D.new(); l.light_color = Color(1.0, 0.92, 0.82); l.light_energy = 1.3
		l.omni_range = RADIUS + 3.0; l.position = Vector3(lx, h - 0.5, cz - 1.0); add_child(l)
	Voice.make_reverb_zone(self, "HallReverb", Vector3(hw * 2, h, z1 - z0), Vector3(0, h * 0.5, cz), 0.5)

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	add_child(mi); Solid.box(mi)
	return mi

func _show_avatar(plinth: Node3D, id: String) -> void:
	var m: Node3D = null
	if AvatarBodyList.is_private(id):
		var doc := GLTFDocument.new(); var st := GLTFState.new()
		if doc.append_from_file(AvatarBodyList.private_path(id), st) == OK: m = doc.generate_scene(st) as Node3D
	else:
		var ps: PackedScene = load(AvatarBodyList.bundled_path(id))
		if ps: m = ps.instantiate()
	if m == null: return
	plinth.add_child(m)
	m.position.y = 0.34
	# VRMs (and our glTF avatars) import facing +Z; the plinth's +Z faces the visitors, so no turn needed. Hide first-person copies.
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
