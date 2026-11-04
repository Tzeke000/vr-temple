extends Node
## Settings — one autoload ("Settings"), persisted to user://settings.cfg.
## Rigs/world read values with Settings.get_value(section, key) and listen to `changed`.
## Everything applies LIVE (no restart).

signal changed(section: String, key: String, value: Variant)
signal setup_finished                               ## (friends-1103) the first-launch wizard ended (finished or skipped)
signal setup_released                               ## …or its panel was closed half-way: either way the join may go ahead

const PATH := "user://settings.cfg"
const BuildInfo := preload("res://scripts/build_info.gd")
## (desktop-1103) graphics/window_mode — replaces the old graphics/fullscreen bool (true ⇒ "borderless": Godot's
## WINDOW_MODE_FULLSCREEN, which that checkbox set, IS the borderless kind; "exclusive" = WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
const WINDOW_MODES := ["windowed", "borderless", "exclusive"]
const BUSES := ["Music", "SFX", "Voice"]

## section -> key -> default
const DEFAULTS := {
	"profile": {"name": "Zeke", "height_m": 1.74, "avatar": "kyle", "avatar_public": "base_male", "strength": 1.0, "owned_offered": false, "units": "lb", "arm_scale": 1.0, "wingspan_m": 0.0, "weight_kg": 0.0},   ## weight_kg (10-31): YOUR real weight; 0 = the avatar physique's   ## units: lb | kg (10-27 spec: the scale defaults to pounds)
	"audio": {"master": 0.8, "music": 0.8, "sfx": 0.8, "voice": 1.0,
		"mic_on": true, "voice_mode": "open", "vox_threshold": 0.05, "mic_device": "Default", "mic_gain": 1.0, "dj_device": "Default", "artnet_in": false,
		"iris_comm": true, "iris_comm_db": -14.0},   ## (10-30) Iris's in-ear comm when she's out of earshot (remote_avatar.gd) — on + quiet
	"graphics": {"render_scale": 1.0, "auto_quality": true, "msaa": 2, "vsync": true, "max_fps": 0, "window_mode": "windowed", "ui_scale": 1.0, "mirror_quality": "medium", "vr_hz": 90.0, "fov": 90.0,
		"preset": "auto", "renderer": "auto", "gpu_seen": "", "auto_pick": ""},   ## (11-02) GPU auto-detect: gpu_profile.gd + auto_graphics() below
	"boot": {"last_load_s": 0.0, "loads_ok": 0},  ## (11-02) the loading screen's "last time this took ~N s" (client_load.gd)
	"comfort": {"haptics": 1.0, "locomotion": "smooth", "turn_mode": "snap", "snap_angle": 30.0, "smooth_turn_speed": 2.0,
		"move_speed": 3.0, "vignette": true, "reduce_flashing": true, "fire_flicker": true, "physics_hold": true,
		"web_mode": "swing",
		"run_mode": "both", "run_dir": "blend", "run_needs_stick": true, "sprint_speed": 6.0, "floor_offset_m": 0.0},   ## RUNNING (Zeke 10-26): both | armswing | joystick                     ## web slinging: "swing" (pendulum) or "pull" (the web reels you in — easier on the stomach)
	"input": {"mouse_sens": 1.0, "invert_y": false, "key_turn": "smooth", "key_turn_speed": 120.0, "key_snap_angle": 45.0},   ## key_turn* (desktop-1103): the arrow keys turn you (player_flat.gd)
	"social": {"speech_bubbles": false, "share_avatar": true, "personal_space": false},
	"net": {"address": "", "port": 7777, "join_code": "", "admin_code": "", "tunnel_ok": ""},   ## tunnel_ok (friends2-1103): the private-network key the temple once let in (net.gd tunnel_hint)
	"archery": {"rest_side": "draw_hand"},       ## arrow side: draw_hand (Zeke 10-26, thumb-draw) | bow_hand (Western 3-finger)
	"powers": {"power": ""},                     ## my chosen superpower (powers.gd LIST) — the server still decides
	"setup": {"done": false, "version": 0, "skipped": false},   ## (friends-1103) the first-launch wizard (setup_wizard.gd)
	"privacy": {"perf_reports": false, "perf_reports_asked": false},          ## (perf-1104) share an anonymous performance report (perf_report.gd) — OFF unless the player says yes
}

var _cfg := ConfigFile.new()

func _ready() -> void:
	print("[version] %s" % BuildInfo.label())   # (bugpass-1104) which release this is, first line of every log
	_ensure_buses()
	if _cfg.load(save_path) != OK:
		print("[settings] no saved settings yet — using defaults")
		fresh_install = true
	else:
		if not _cfg.has_section_key("graphics", "preset"):
			_cfg.set_value("graphics", "preset", "custom")   # (11-02) an install from before auto-detect: the player's own values stay
		migrate_window_mode(_cfg)
		if not _cfg.has_section_key("setup", "done"):
			# (friends-1103) a player from before the wizard (Zeke, the tower): already set up — never shown it
			_cfg.set_value("setup", "done", true); _cfg.set_value("setup", "version", SetupFlow.VERSION)
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if not _cfg.has_section_key(section, key):
				_cfg.set_value(section, key, DEFAULTS[section][key])
	if DisplayServer.get_name() != "headless": auto_graphics(GpuProfile.adapter())   # players (the server/bots draw nothing)
	_apply_all()

## (desktop-1103) the old "Fullscreen (desktop)" checkbox → the window-mode choice (kept: fullscreen = borderless)
static func migrate_window_mode(cfg: ConfigFile) -> void:
	if not cfg.has_section_key("graphics", "fullscreen"): return
	if not cfg.has_section_key("graphics", "window_mode"):
		cfg.set_value("graphics", "window_mode", "borderless" if bool(cfg.get_value("graphics", "fullscreen")) else "windowed")
	cfg.erase_section_key("graphics", "fullscreen")

static func window_mode_of(v: Variant) -> int:
	match str(v):
		"borderless": return DisplayServer.WINDOW_MODE_FULLSCREEN
		"exclusive": return DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	return DisplayServer.WINDOW_MODE_WINDOWED

func get_value(section: String, key: String) -> Variant:
	var d = DEFAULTS.get(section, {}).get(key)
	# (night-1103) a key with no default and nothing saved (e.g. debug/break_log, read on every judged hit): ConfigFile errors
	# "Couldn't find … and no default was given" when the default is null — ~1000 lines a suite on the server
	if d == null and not _cfg.has_section_key(section, key): return null
	return _cfg.get_value(section, key, d)

func set_value(section: String, key: String, value: Variant) -> void:
	_overridden.erase(section + "/" + key)          # set for real ⇒ saved from now on
	if get_value(section, key) == value:
		return
	_cfg.set_value(section, key, value)
	_apply(section, key, value)
	changed.emit(section, key, value)
	_save()
	if section == "graphics":
		if key == "preset": _preset_chosen(str(value))
		elif key == "renderer": _renderer_chosen(str(value))
		elif key in GpuProfile.PRESET_KEYS and not _applying_preset: _knob_tuned()

## ---------- FIRST-LAUNCH SETUP (friends-1103) ----------
## A friend's first start (no settings.cfg yet) opens the setup wizard (setup_wizard.gd, in the settings panel) once the
## loading cover is off; the join waits for it (world._auto_join) so the name/avatar/height they pick go in the hello.
## Only an EXPORTED build does this on its own (dev/harness runs make fresh user dirs all the time): IRIS_SETUP=1 forces
## it anywhere, IRIS_SETUP=0 never. Done = never again; Settings ▸ You ▸ "Run setup again" re-runs it.
var fresh_install := false                          ## no settings.cfg at start

func setup_due() -> bool:
	var env := OS.get_environment("IRIS_SETUP")
	if env == "0" or DisplayServer.get_name() == "headless": return false
	if bool(get_value("setup", "done")) and int(get_value("setup", "version")) >= SetupFlow.VERSION: return false
	return env == "1" or OS.has_feature("template")

## the wizard ended: never shown again (skipped = "Skip setup" — the values it had applied stay)
func finish_setup(skipped: bool) -> void:
	set_value("setup", "skipped", skipped)
	set_value("setup", "version", SetupFlow.VERSION)
	set_value("setup", "done", true)
	print("[setup] wizard %s" % ("skipped" if skipped else "finished"))
	setup_finished.emit()
	setup_released.emit()

## the panel closed with the wizard half-way (≡ / Tab / Esc): the join goes ahead (nobody is kept offline by it); the
## wizard is still there when the panel opens again, and shows again next start until it's finished or skipped
func setup_paused() -> void:
	print("[setup] wizard closed half-way — joining anyway (it comes back with the menu / next start)")
	setup_released.emit()

## ---------- GPU AUTO-DETECT (client-load-1102, Zeke 11-02) ----------
## First launch (or a different GPU than last time) with preset "auto": the adapter → a preset (gpu_profile.gd) is applied and
## remembered. The player can pick a preset or the renderer in Settings ▸ Graphics; tuning a preset's knob by hand makes it
## "custom" (auto-detect never overrides it again). An install from before this keeps its values ("custom"), and is only told
## the recommendation. The renderer goes into the engine's override file (applies at the next start).
var gpu := {}                                       ## GpuProfile.adapter() at start (players; {} headless)
var gpu_note := ""                                  ## what auto-detect did / recommends this start (debug panel, loading screen)
var renderer_note := ""                             ## an automatic renderer fallback is in effect this start
var renderer_override_path := GpuProfile.OVERRIDE_PATH   ## (unit tests point this elsewhere)
var _applying_preset := false

func auto_graphics(info: Dictionary) -> String:
	gpu = info
	var rec: Array = GpuProfile.recommend(info)
	var seen := str(get_value("graphics", "gpu_seen"))
	var preset := str(get_value("graphics", "preset"))
	var new_gpu := seen != str(info.get("name", ""))
	if preset == "auto" and (new_gpu or str(get_value("graphics", "auto_pick")) == ""):
		_cfg.set_value("graphics", "auto_pick", rec[0])
		apply_preset(rec[0])
		gpu_note = "%s → %s preset (%s)" % [info.get("name", "?"), rec[0], rec[1]] if seen == "" \
			else "new GPU %s (was %s) → %s preset" % [info.get("name", "?"), seen, rec[0]]
	elif new_gpu:
		_cfg.set_value("graphics", "auto_pick", rec[0])
		gpu_note = "%s — recommended preset: %s (yours: %s)" % [info.get("name", "?"), rec[0], preset]
	else:
		gpu_note = "%s — preset %s%s" % [info.get("name", "?"), preset, (" (%s)" % get_value("graphics", "auto_pick")) if preset == "auto" else ""]
	_cfg.set_value("graphics", "gpu_seen", str(info.get("name", "")))
	_sync_renderer(str(info.get("api", "")))
	if info.has("threads"): print("[gpu] CPU %s · %d threads · RAM %.1f GB%s" % [info.get("cpu", "?"), int(info.threads), float(info.get("ram_gb", 0.0)),
		("" if GpuProfile.below_minimum(info).is_empty() else " · BELOW THE MINIMUM: " + "; ".join(GpuProfile.below_minimum(info)))])
	print("[gpu] %s · %s %s · %s" % [gpu_note, info.get("api", "?"), info.get("api_version", ""), renderer_note if renderer_note != "" else "renderer " + str(get_value("graphics", "renderer"))])
	_save()
	return gpu_note

## a preset's knobs → the live settings (the preset key itself is left as it is: "auto" stays "auto")
func apply_preset(p: String) -> void:
	if not GpuProfile.PRESETS.has(p): return
	_applying_preset = true
	for k in GpuProfile.PRESETS[p]: set_value("graphics", k, GpuProfile.PRESETS[p][k])
	_applying_preset = false

## the preset the knobs should match now ("" = custom)
func effective_preset() -> String:
	var p := str(get_value("graphics", "preset"))
	if p == "auto": p = str(get_value("graphics", "auto_pick"))
	return p if GpuProfile.PRESETS.has(p) else ""

func _preset_chosen(p: String) -> void:
	if p == "auto":
		var pick := str(get_value("graphics", "auto_pick"))
		if not GpuProfile.PRESETS.has(pick) and not gpu.is_empty(): pick = GpuProfile.recommend(gpu)[0]; _cfg.set_value("graphics", "auto_pick", pick)
		apply_preset(pick)
	else: apply_preset(p)

func _knob_tuned() -> void:
	var p := effective_preset()
	if p == "": return
	var vals := {}
	for k in GpuProfile.PRESET_KEYS: vals[k] = get_value("graphics", k)
	if not GpuProfile.matches(p, vals): set_value("graphics", "preset", "custom")

func _renderer_chosen(r: String) -> void:
	GpuProfile.write_override(renderer_override_path, "" if r == "auto" else r)
	renderer_note = ""
	print("[gpu] renderer → %s (from the next start)" % r)

## start: the override file follows the setting; an automatic fallback (the watchdog wrote it after a launch froze) is kept
## under "auto" and reported
func _sync_renderer(api_now: String) -> void:
	var r := str(get_value("graphics", "renderer"))
	var ov := GpuProfile.read_override(renderer_override_path)
	if r == "auto":
		if ov.auto: renderer_note = "renderer %s — the launch before froze on Vulkan (%s); Settings ▸ Graphics ▸ Renderer to change" % [api_now, ov.note]
		elif ov.driver != "": GpuProfile.write_override(renderer_override_path, "")
	elif ov.driver != r or ov.auto: GpuProfile.write_override(renderer_override_path, r)

## the loading screen's timing memory (client_load.gd, when the cover comes off)
func record_load(secs: float) -> void:
	_cfg.set_value("boot", "last_load_s", snappedf(secs, 0.1))
	_cfg.set_value("boot", "loads_ok", int(get_value("boot", "loads_ok")) + 1)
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

## Windowed / Borderless fullscreen / Exclusive fullscreen, live. (Back to windowed, the engine restores the window it had
## before fullscreen — on a start that was already fullscreen, the project's default window, centred.)
func _apply_window_mode(v: String) -> void:
	var want := window_mode_of(v)
	var was := DisplayServer.window_get_mode()
	if was != want: DisplayServer.window_set_mode(want)
	print("[settings] window mode %s (%d → %d)" % [v, was, DisplayServer.window_get_mode()])

func _window_mode_at_start(_v: String) -> void:
	await get_tree().process_frame; await get_tree().process_frame
	_apply_window_mode(str(get_value("graphics", "window_mode")))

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
				"window_mode":
					if DisplayServer.get_name() == "headless": pass
					elif is_node_ready(): _apply_window_mode(str(v))
					else: _window_mode_at_start.call_deferred(str(v))   # at start: once the window is up (X11 undid it here)
		"profile":
			if key == "height_m" and has_node("/root/XRToolsUserSettings"):
				get_node("/root/XRToolsUserSettings").player_height = float(v)
			if key in ["avatar", "height_m", "avatar_public", "arm_scale"] and has_node("/root/Net"):
				get_node("/root/Net").send_look()
