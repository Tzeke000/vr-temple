extends Node
## Settings — one autoload ("Settings"), persisted to user://settings.cfg.
## Rigs/world read values with Settings.get_value(section, key) and listen to `changed`.
## Everything applies LIVE (no restart) except fullscreen on some platforms.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
const BUSES := ["Music", "SFX", "Voice"]

## section -> key -> default
const DEFAULTS := {
	"profile": {"name": "Zeke", "height_m": 1.74, "avatar": "kyle", "avatar_public": "base_male", "strength": 1.0, "owned_offered": false, "units": "lb", "arm_scale": 1.0, "wingspan_m": 0.0, "weight_kg": 0.0},   ## weight_kg (10-31): YOUR real weight; 0 = the avatar physique's   ## units: lb | kg (10-27 spec: the scale defaults to pounds)
	"audio": {"master": 0.8, "music": 0.8, "sfx": 0.8, "voice": 1.0,
		"mic_on": true, "voice_mode": "open", "vox_threshold": 0.05, "mic_device": "Default", "mic_gain": 1.0, "dj_device": "Default", "artnet_in": false,
		"iris_comm": true, "iris_comm_db": -14.0},   ## (10-30) Iris's in-ear comm when she's out of earshot (remote_avatar.gd) — on + quiet
	"graphics": {"render_scale": 1.0, "auto_quality": true, "msaa": 2, "vsync": true, "max_fps": 0, "fullscreen": false, "mirror_quality": "medium", "vr_hz": 90.0, "fov": 90.0},
	"comfort": {"haptics": 1.0, "locomotion": "smooth", "turn_mode": "snap", "snap_angle": 30.0, "smooth_turn_speed": 2.0,
		"move_speed": 3.0, "vignette": true, "reduce_flashing": true, "physics_hold": true,
		"web_mode": "swing",
		"run_mode": "both", "run_dir": "blend", "run_needs_stick": true, "sprint_speed": 6.0, "floor_offset_m": 0.0},   ## RUNNING (Zeke 10-26): both | armswing | joystick                     ## web slinging: "swing" (pendulum) or "pull" (the web reels you in — easier on the stomach)
	"input": {"mouse_sens": 1.0, "invert_y": false},
	"social": {"speech_bubbles": false, "share_avatar": true, "personal_space": false},
	"net": {"address": "", "port": 7777, "join_code": "", "admin_code": ""},
	"archery": {"rest_side": "draw_hand"},       ## arrow side: draw_hand (Zeke 10-26, thumb-draw) | bow_hand (Western 3-finger)
	"powers": {"power": ""},                     ## my chosen superpower (powers.gd LIST) — the server still decides
}

var _cfg := ConfigFile.new()

func _ready() -> void:
	_ensure_buses()
	if _cfg.load(PATH) != OK:
		print("[settings] no saved settings yet — using defaults")
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if not _cfg.has_section_key(section, key):
				_cfg.set_value(section, key, DEFAULTS[section][key])
	_apply_all()

func get_value(section: String, key: String) -> Variant:
	return _cfg.get_value(section, key, DEFAULTS.get(section, {}).get(key))

func set_value(section: String, key: String, value: Variant) -> void:
	_overridden.erase(section + "/" + key)          # set for real ⇒ saved from now on
	if get_value(section, key) == value:
		return
	_cfg.set_value(section, key, value)
	_apply(section, key, value)
	changed.emit(section, key, value)
	_save()

## In-memory only (CLI flags like --code/--admin, invite.txt): applies now, never written to disk.
## (10-30) it used to land in settings.cfg anyway with the next set_value (the whole file is saved) — an invite key from
## invite.txt / --code / --code-file outlived the file it came from. Overridden keys now save as their pre-override value.
var _overridden := {}                               ## "section/key" -> the value on disk before the override
func override(section: String, key: String, value: Variant) -> void:
	var k := section + "/" + key
	if not _overridden.has(k): _overridden[k] = _cfg.get_value(section, key, DEFAULTS.get(section, {}).get(key))
	_cfg.set_value(section, key, value)
	_apply(section, key, value)
	changed.emit(section, key, value)

var save_path := PATH                               ## (unit tests point this elsewhere)
func _save() -> void:
	if _overridden.is_empty():
		_cfg.save(save_path); return
	var out := ConfigFile.new()
	out.parse(_cfg.encode_to_text())
	for k in _overridden: out.set_value(k.get_slice("/", 0), k.get_slice("/", 1), _overridden[k])
	out.save(save_path)

## ---------- PER-PLAYER CALIBRATION (Zeke 10-30: "calibrate once, remembered next join") ----------
## The guided body calibration (rig_xr.body_calibrate: height, T-pose arms, the real floor) is saved on THIS PC in
## user://calibration.cfg under the player's invite name (offline: their profile name) and restored on the next start /
## join, so a player calibrates the first time only. The wrist menu's Calib re-does it (and re-saves).
const CALIB_PATH := "user://calibration.cfg"
const CALIB_KEYS := [["profile", "height_m"], ["profile", "arm_scale"], ["profile", "wingspan_m"], ["comfort", "floor_offset_m"]]
var calib_path := CALIB_PATH                        ## (unit tests point this elsewhere)

## "Zeke (remote)" / "Bee (412)" / " bee " → "bee": the same person, wherever they joined from
static func calib_key(who: String) -> String:
	var k := who.strip_edges()
	if k.ends_with(" (remote)"): k = k.trim_suffix(" (remote)")
	var rx := RegEx.create_from_string("\\s\\(\\d+\\)$")
	k = rx.sub(k, "").strip_edges().to_lower()
	return k if k != "" else "player"

## what to do for `who`: "restore" (they have one saved), "adopt" (the live values ARE a calibration nobody else owns:
## made offline on this install as `offline_who`, or from before this store existed), or "prompt" (first time).
static func calib_decide(store: ConfigFile, who: String, offline_who: String, live_has_cal: bool) -> String:
	var k := calib_key(who)
	if store.has_section(k): return "restore"
	if not live_has_cal: return "prompt"
	var live_owner := str(store.get_value("_live", "who", ""))
	if live_owner == "" or live_owner == calib_key(offline_who): return "adopt"
	return "prompt"

func _calib_store() -> ConfigFile:
	var c := ConfigFile.new(); c.load(calib_path); return c

func save_calibration(who: String) -> void:
	var c := _calib_store(); var k := calib_key(who)
	for sk in CALIB_KEYS: c.set_value(k, sk[1], get_value(sk[0], sk[1]))
	c.set_value(k, "saved", Time.get_datetime_string_from_system())
	c.set_value("_live", "who", k)
	c.save(calib_path)
	print("[calib] saved for %s" % k)

## restore / adopt / prompt (see calib_decide) — returns the decision
func load_calibration(who: String) -> String:
	var c := _calib_store(); var k := calib_key(who)
	var d := calib_decide(c, who, str(get_value("profile", "name")), float(get_value("profile", "wingspan_m")) > 0.0)
	match d:
		"restore":
			for sk in CALIB_KEYS:
				if c.has_section_key(k, sk[1]): set_value(sk[0], sk[1], c.get_value(k, sk[1]))
			c.set_value("_live", "who", k); c.save(calib_path)
		"adopt": save_calibration(who)
	print("[calib] %s: %s" % [k, d])
	return d

func reset_section(section: String) -> void:
	for key in DEFAULTS.get(section, {}):
		set_value(section, key, DEFAULTS[section][key])

func _ensure_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, b)
			AudioServer.set_bus_send(idx, "Master")

func _apply_all() -> void:
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			_apply(section, key, get_value(section, key))

func _apply(section: String, key: String, v: Variant) -> void:
	match section:
		"audio":
			if not key in ["master", "music", "sfx", "voice"]: return
			var bus := "Master" if key == "master" else key.capitalize()
			var idx := AudioServer.get_bus_index(bus)
			if idx != -1:
				AudioServer.set_bus_volume_db(idx, linear_to_db(max(float(v), 0.0001)))
				AudioServer.set_bus_mute(idx, float(v) <= 0.001)
		"graphics":
			var vp := get_viewport()
			match key:
				"render_scale": vp.scaling_3d_scale = clamp(float(v), 0.5, 2.0)
				"msaa": vp.msaa_3d = int(v) as Viewport.MSAA   # 0 off, 1 2x, 2 4x, 3 8x
				"max_fps": Engine.max_fps = int(v)
				"vsync":
					if DisplayServer.get_name() != "headless" and not vp.use_xr:      # in VR OpenXR paces frames
						DisplayServer.window_set_vsync_mode(
							DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
				"fullscreen":
					if DisplayServer.get_name() != "headless":
						DisplayServer.window_set_mode(
							DisplayServer.WINDOW_MODE_FULLSCREEN if v else DisplayServer.WINDOW_MODE_WINDOWED)
		"profile":
			if key == "height_m" and has_node("/root/XRToolsUserSettings"):
				get_node("/root/XRToolsUserSettings").player_height = float(v)
			if key in ["avatar", "height_m", "avatar_public", "arm_scale"] and has_node("/root/Net"):
				get_node("/root/Net").send_look()
