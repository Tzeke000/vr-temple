extends Node
## MOCAP RECORDER (Zeke 10-26: "record my FBT trackers in the temple → retarget onto a Blender humanoid for the music scenes";
## research gestures_menus_mocap_2026-10-26 §3.3). Records, every physics tick (= the headset's refresh: 72/90/120 Hz):
## head, both palms, finger curl, and every LIVE full-body tracker (fbt.gd roles), origin-local, plus the XR origin itself
## (so walking/flying is root motion Blender can keep or drop). One JSON line per frame → user://mocap/take_<time>.jsonl
## (Windows: %APPDATA%\Godot\app_userdata\LUMEN\mocap). Every take begins with a 2 s T-POSE prompt (calibration for the
## retarget: tracker → bone offsets). Start/stop: the wrist panel's "Rec" button. A red ● REC shows in view while recording.

var rig: Node3D
var recording := false
var path := ""
var frames := 0
var _f: FileAccess
var _t0 := 0
var _icon: Label3D

func toggle() -> void:
	if recording: stop()
	else: start()

func start() -> void:
	if recording or rig == null: return
	DirAccess.make_dir_recursive_absolute("user://mocap")
	path = "user://mocap/take_%s.jsonl" % Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	_f = FileAccess.open(path, FileAccess.WRITE)
	if _f == null: rig.show_notice("Can't write mocap"); return
	_t0 = Time.get_ticks_usec(); frames = 0; recording = true
	var roles: Array = rig.fbt.ROLES if rig.get("fbt") else []
	_f.store_line(JSON.stringify({"v": 1, "hz": Engine.physics_ticks_per_second, "world_scale": XRServer.world_scale,
		"height_m": Settings.get_value("profile", "height_m"), "roles": roles, "space": "godot_y_up_xrorigin_local",
		"calibration": "first 2 s = T-pose (arms out, feet together, facing forward)", "avatar": Settings.get_value("profile", "avatar")}))
	rig.show_notice("REC — hold a T-pose for 2 s")
	if _icon == null:
		_icon = Label3D.new(); _icon.text = "● REC"; _icon.font_size = 40; _icon.pixel_size = 0.001; _icon.outline_size = 8; TextBoard.exempt(_icon, "hud")
		_icon.modulate = Color(1, 0.2, 0.2); _icon.no_depth_test = true; _icon.position = Vector3(0.18, 0.16, -0.8)
		rig.camera.add_child(_icon)
	_icon.visible = true

func stop() -> void:
	if not recording: return
	recording = false
	if _f: _f.close(); _f = null
	if _icon: _icon.visible = false
	rig.show_notice("Saved %d frames (%.1f s)" % [frames, frames / float(maxi(Engine.physics_ticks_per_second, 1))])
	print("[mocap] saved ", ProjectSettings.globalize_path(path), " frames ", frames)

static func _x(t: Transform3D) -> Array:                       # pos xyz + quat xyzw
	var q := t.basis.orthonormalized().get_rotation_quaternion()
	return [snappedf(t.origin.x, 0.0001), snappedf(t.origin.y, 0.0001), snappedf(t.origin.z, 0.0001),
		snappedf(q.x, 0.0001), snappedf(q.y, 0.0001), snappedf(q.z, 0.0001), snappedf(q.w, 0.0001)]

func _physics_process(_d: float) -> void:
	if not recording or _f == null or rig == null: return
	var o: Transform3D = rig.global_transform
	var inv := o.affine_inverse()
	var cu: Vector4 = rig.curl()
	var fr := {"t": snappedf((Time.get_ticks_usec() - _t0) / 1e6, 0.0001), "origin": _x(o),
		"head": _x(inv * rig.camera.global_transform), "l": _x(inv * rig.palm_l.global_transform),
		"r": _x(inv * rig.palm_r.global_transform), "curl": [snappedf(cu.x, 0.01), snappedf(cu.y, 0.01), snappedf(cu.z, 0.01), snappedf(cu.w, 0.01)]}
	if rig.get("fbt"):
		for role in rig.fbt.live:
			var c = rig.fbt.nodes.get(role)
			if c and (c as Node3D).is_inside_tree(): fr[role] = _x(inv * (c as Node3D).global_transform)
	_f.store_line(JSON.stringify(fr))
	frames += 1
