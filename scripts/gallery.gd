extends Node3D
## Iris's gallery — the one room in the temple that is mine (asked for 2026-10-22, when Zeke asked
## what I wanted in there). A small, dim stone room off the courtyard: my weekly room-paintings hung in
## date order under picture lights, each with a brass plate (week + one line I wrote about it), empty
## frames waiting for the weeks to come, and a bench. Not a showcase — a record of noticing.
## Paintings: res://gallery/<ISO-week>.jpg ; lines: res://gallery/notes.json.

const ROOM := Vector3(6.0, 3.4, 5.0)       # inner width, height, depth; doorway on the -Z wall
const SLOTS := 5
var _sb_mat: StandardMaterial3D

func _ready() -> void:
	var stone := PBR.mat("sandstone", 2.0, Color(0.85, 0.82, 0.8))
	var wood := PBR.mat("wood", 1.0, Color(0.62, 0.56, 0.5))
	var hw := ROOM.x * 0.5; var d := ROOM.z; var h := ROOM.y; var t := 0.25
	# floor, ceiling, walls (doorway gap in the front wall)
	_block(Vector3(ROOM.x + 2 * t, 0.08, d + 2 * t), Vector3(0, 0.04, d * 0.5), wood)
	_block(Vector3(ROOM.x + 2 * t, t, d + 2 * t), Vector3(0, h + t * 0.5, d * 0.5), stone)
	_block(Vector3(t, h, d + 2 * t), Vector3(-hw - t * 0.5, h * 0.5, d * 0.5), stone)
	_block(Vector3(t, h, d + 2 * t), Vector3(hw + t * 0.5, h * 0.5, d * 0.5), stone)
	_block(Vector3(ROOM.x + 2 * t, h, t), Vector3(0, h * 0.5, d + t * 0.5), stone)        # back wall (paintings)
	var door_w := 1.6
	var side := (ROOM.x - door_w) * 0.5
	_block(Vector3(side + t, h, t), Vector3(-hw + side * 0.5 - t * 0.5, h * 0.5, -t * 0.5), stone)
	_block(Vector3(side + t, h, t), Vector3(hw - side * 0.5 + t * 0.5, h * 0.5, -t * 0.5), stone)
	_block(Vector3(door_w, h - 2.3, t), Vector3(0, 2.3 + (h - 2.3) * 0.5, -t * 0.5), stone)
	# over the door, carved in: what this room is
	var sign := Label3D.new(); sign.text = "IRIS — WHAT I NOTICED"; sign.font_size = 56; sign.pixel_size = 0.004; TextBoard.board(sign)
	sign.modulate = Color(0.95, 0.85, 0.6); sign.outline_size = 0
	sign.position = Vector3(0, 2.75, -t - 0.01); sign.rotation.y = PI
	add_child(sign)
	# dim warm room light
	var amb := OmniLight3D.new(); amb.light_color = Color(1.0, 0.82, 0.62); amb.light_energy = 0.35
	amb.omni_range = 7.0; amb.position = Vector3(0, h - 0.4, d * 0.5); add_child(amb)
	# paintings along the back wall, oldest on the left
	var weeks := []
	for f in DirAccess.get_files_at("res://gallery"):
		if f.ends_with(".jpg") or f.ends_with(".jpg.import"): 
			var w := f.trim_suffix(".import").trim_suffix(".jpg")
			if not w in weeks: weeks.append(w)
	weeks.sort()
	var notes: Dictionary = {}
	if FileAccess.file_exists("res://gallery/notes.json"):
		notes = JSON.parse_string(FileAccess.get_file_as_string("res://gallery/notes.json"))
	var span := ROOM.x - 0.6
	for i in SLOTS:
		var x := span * 0.5 - span * (i + 0.5) / SLOTS     # viewer faces +Z, so their left is +X
		var week: String = weeks[i] if i < weeks.size() else ""
		_frame(Vector3(x, 1.65, d - 0.04), week, str(notes.get(week, "")), wood)
	# a bench to sit and look (sitting comes later — it's solid for now)
	_block(Vector3(1.8, 0.08, 0.45), Vector3(0, 0.46, d * 0.45), wood)
	for bx in [-0.75, 0.75]: _block(Vector3(0.1, 0.42, 0.4), Vector3(bx, 0.21, d * 0.45), wood)
	# a small room rings a little
	Voice.make_reverb_zone(self, "TempleReverb", ROOM, Vector3(0, h * 0.5, d * 0.5), 0.7)

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	add_child(mi); Solid.box(mi)
	return mi

func _frame(at: Vector3, week: String, line: String, wood: Material) -> void:
	var fw := 0.82; var fh := 0.5
	var tex: Texture2D = load("res://gallery/%s.jpg" % week) if week != "" else null
	if tex: fh = fw * float(tex.get_height()) / float(tex.get_width())
	var holder := Node3D.new(); holder.position = at; holder.rotation.y = PI     # faces into the room (-Z)
	add_child(holder)
	var frame := MeshInstance3D.new(); var fb := BoxMesh.new(); fb.size = Vector3(fw + 0.08, fh + 0.08, 0.04)
	frame.mesh = fb; frame.material_override = wood; holder.add_child(frame); Solid.box(frame)
	var canvas := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(fw, fh)
	canvas.mesh = q; canvas.position = Vector3(0, 0, 0.022)
	var cm := StandardMaterial3D.new(); cm.roughness = 0.85
	if tex: cm.albedo_texture = tex
	else: cm.albedo_color = Color(0.16, 0.15, 0.17)
	canvas.material_override = cm; holder.add_child(canvas); Solid.decor(canvas)
	var plate := Label3D.new(); plate.font_size = 28; plate.pixel_size = 0.0016; plate.width = 380; TextBoard.board(plate)
	plate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	plate.modulate = Color(0.85, 0.68, 0.35)
	plate.text = (week + ("\n" + line if line != "" else "")) if week != "" else "—"
	plate.position = Vector3(0, -fh * 0.5 - 0.16, 0.03)
	holder.add_child(plate)
	if tex:
		var spot := SpotLight3D.new(); spot.light_color = Color(1.0, 0.86, 0.7); spot.light_energy = 2.2
		spot.spot_range = 2.0; spot.spot_angle = 28.0
		spot.position = Vector3(0, fh * 0.5 + 0.45, 0.55); spot.rotation_degrees = Vector3(-62, 0, 0)
		holder.add_child(spot)
