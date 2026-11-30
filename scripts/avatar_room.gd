extends Node3D
## AVATAR ROOM (Zeke 10-23: "like VRChat — the avatar T-posed in the room and they can just click to
## wear that one… in their own specific room… make the room bigger as the collection grows").
## A building outside the temple with "AVATAR ROOM" over the door. Inside: a GALLERY — two rows of stone plinths facing
## a central aisle, one avatar each at its NATURAL size in T-pose, nameplate + pointable WEAR button.
## (avatars9d, Zeke 11-27 "make the AVATAR ROOM bigger") Each plinth takes its avatar's own T-pose span + GAP along its row
## (a flat 1.4 m crossed the arms of 1.7–2.2 m wide T-poses), and the hall grows in LENGTH only, away from the temple: the
## old half ring grew in width too and, at 21 avatars, reached into the water temple's court + gym (avatar_room_unit AR7).
## Wearing = Settings profile.avatar → my body rebuilds + Net.send_look tells everyone.
## Local +Z = the doorway side (visitors come in from +Z).

const MIN_SPAN := 1.4     ## the least row length a plinth takes (its base is 1.24 m across)
const GAP := 0.4                ## m of clear air between neighbours' fingertips
const ROW_X := 3.0              ## plinth centres either side of the aisle: WEAR buttons 0.92 m in front ⇒ a 4.2 m aisle
const ROW_Z0 := 1.0             ## where the rows start (local z), just inside the doorway (front wall at 3.6)
var hall_len := 0.0             ## the longer row (m)
var footprint := Rect2()          ## the building's floor (local x, z) — world.gd keeps the grass out of it
var _buttons := {}

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.82, 0.78, 0.74))
	var marble := PBR.mat("marble", 1.0)
	var ids := AvatarBodyList.ids() + AvatarBodyList.private_ids()     # my private ones show only on MY PC
	var rows := [0.0, 0.0]          # each row's length so far (left, right)
	for i in ids.size():
		var plinth := Node3D.new()
		add_child(plinth)
		var base := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.55; cm.bottom_radius = 0.62; cm.height = 0.3
		base.mesh = cm; base.position.y = 0.15; base.material_override = stone; plinth.add_child(base); Solid.hull(base)   # round: a box collider stuck 0.3 m out past it (solid S2)
		var top := MeshInstance3D.new(); var tm := CylinderMesh.new(); tm.top_radius = 0.5; tm.bottom_radius = 0.5; tm.height = 0.04
		top.mesh = tm; top.position.y = 0.32; top.material_override = marble; plinth.add_child(top); Solid.decor(top)
		_show_avatar(plinth, ids[i])
		var nice: String = ids[i].trim_prefix("my:").replace("_", " ").capitalize() + ("  (yours)" if AvatarBodyList.is_private(ids[i]) else "")
		if AvatarBodyList.owner_of(ids[i]) != "": nice += "  (%s's)" % AvatarBodyList.owner_of(ids[i])
		var tag := Label3D.new(); tag.text = nice; tag.font_size = 40; tag.pixel_size = 0.0025; TextBoard.board(tag)
		tag.outline_size = 8; tag.position = Vector3(0, 0.55, 0.62); plinth.add_child(tag)
		var btn := StaticBody3D.new(); btn.set_script(load("res://scripts/point_button.gd"))
		btn.label_text = "WEAR"; btn.size = Vector2(0.34, 0.13); btn.position = Vector3(0, 0.95, 0.75)
		plinth.add_child(btn)
		btn.pressed.connect(_wear.bind(ids[i]))
		_buttons[ids[i]] = btn
		var w := maxf(MIN_SPAN, span(plinth) + GAP)
		var side := 0 if rows[0] <= rows[1] else 1; var sx := -1.0 if side == 0 else 1.0   # the shorter row takes the next
		plinth.position = Vector3(sx * ROW_X, 0, ROW_Z0 - rows[side] - w * 0.5); plinth.rotation.y = -sx * PI * 0.5   # facing the aisle
		rows[side] += w
	hall_len = maxf(rows[0], rows[1])
	_build_room(stone)
	_refresh()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k == "avatar": _refresh())

## The building: floor, walls, ceiling, a doorway in the front (+Z) wall, sign over it, indoor lights.
func _build_room(stone: Material) -> void:
	var hw: float = ROW_X + 1.6                   # inner half width: plinth + the avatar's depth + room to walk behind
	var z0: float = ROW_Z0 - hall_len - 1.2      # back wall (inner face)
	var z1: float = 3.6                           # front wall (inner face)
	var h := 5.5; var t := 0.3
	footprint = Rect2(-hw - t, z0 - t, 2.0 * (hw + t), z1 - z0 + 2.0 * t)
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
	var sign := Label3D.new(); sign.text = "AVATAR ROOM"; sign.font_size = 96; sign.pixel_size = 0.005; TextBoard.board(sign)
	sign.outline_size = 14; sign.modulate = Color(0.75, 0.85, 1.0); sign.position = Vector3(0, 3.7, z1 + t + 0.02)
	add_child(sign)
	var nl := clampi(ceili((z1 - z0) / 6.0), 2, 6)     # down the aisle every ~6 m (≤ 6: the Mobile renderer's 8 omni per mesh)
	for i in nl:
		var l := OmniLight3D.new(); l.light_color = Color(1.0, 0.92, 0.82); l.light_energy = 1.3
		l.omni_range = maxf(6.0, (z1 - z0) / nl * 1.2); l.position = Vector3(0, h - 0.5, lerpf(z1, z0, (i + 0.5) / nl)); add_child(l)
	Voice.make_reverb_zone(self, "HallReverb", Vector3(hw * 2, h, z1 - z0), Vector3(0, h * 0.5, cz), 0.5)

func covers(world_p: Vector3, margin := 0.0) -> bool:
	var l := to_local(world_p); return footprint.grow(margin).has_point(Vector2(l.x, l.z))

## a plinth's width across its face (m): the avatar's T-pose arms or the base (measured before the plinth is turned)
func span(plinth: Node3D) -> float:
	var inv := plinth.global_transform.affine_inverse(); var w := 0.0
	for mi: MeshInstance3D in plinth.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible: continue
		var b: AABB = inv * mi.global_transform * mi.get_aabb()
		w = maxf(w, 2.0 * maxf(absf(b.position.x), absf(b.end.x)))
	return w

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
