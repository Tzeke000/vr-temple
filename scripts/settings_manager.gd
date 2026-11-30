extends Node
const XrRender := preload("res://scripts/xr_render.gd")
const ShadowQ := preload("res://scripts/shadow_quality.gd")   ## (shadows-1110) Settings ▸ Graphics ▸ Shadows   ## (xrfix-1104) render scale + foveation in VR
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
	"profile": {"name": "Zeke", "height_m": 1.74, "avatar": "kyle", "avatar_public": "base_male", "strength": 1.0, "owned_offered": false, "units": "lb", "arm_scale": 1.0, "wingspan_m": 0.0, "weight_kg": 0.0, "body_size": "AUTO", "match_height": false,
		"stand_eye_m": 0.0, "crouch_eye_m": 0.0, "kneel_eye_m": 0.0, "sit_floor_eye_m": 0.0, "shoulder_w_m": 0.0, "shoulder_drop_m": 0.0, "shoulder_fwd_m": 0.0, "arm_len_m": 0.0},   ## match_height (avatarscale-1105): false = the avatar's OWN height (tracking scale), true = resized to me   ## weight_kg (10-31): YOUR real weight; 0 = the avatar physique's   ## units: lb | kg (10-27 spec: the scale defaults to pounds)
	"audio": {"master": 0.8, "music": 0.8, "sfx": 0.8, "voice": 1.0,
		"mic_on": true, "voice_mode": "open", "vox_threshold": 0.05, "mic_device": "auto", "mic_gain": 1.0, "dj_device": "Default", "artnet_in": false,
		"iris_comm": true, "iris_comm_db": -14.0, "iris_comm_radio": true},   ## (irisbody-1105) …as a radio (radio_fx.gd) · (10-30) Iris's in-ear comm when she's out of earshot (remote_avatar.gd) — on + quiet
	"graphics": {"render_scale": 1.0, "auto_quality": true, "msaa": 2, "vsync": true, "max_fps": 120, "window_mode": "windowed", "ui_scale": 1.0, "mirror_quality": "medium", "foveation": "smooth", "vr_hz": 90.0, "fov": 90.0,
		"preset": "auto", "renderer": "auto", "gpu_seen": "", "auto_pick": "", "sky_lane_lights": false,
		"shadows": "medium", "vehicle_mirrors": "low"},   ## vehicle_mirrors (mirrors9b-1124): off | low | medium — the rider's own bike mirrors (vehicle_mirrors.gd)   ## shadows (shadows-1110): off | low | medium | high — shadow_quality.gd   ## (11-02) GPU auto-detect: gpu_profile.gd + auto_graphics() below
	"boot": {"last_load_s": 0.0, "loads_ok": 0, "last_warm_s": 0.0, "last_warm_jobs": 0},   ## (hitch2-1111) + the cover's WARMING phase: its length + deferred loads (the "N of M" / bar)  ## (11-02) the loading screen's "last time this took ~N s" (client_load.gd)
	"comfort": {"haptics": 1.0, "locomotion": "smooth", "turn_mode": "snap", "snap_angle": 30.0, "smooth_turn_speed": 2.0,
		"speed_mult": 1.0, "vignette": true, "reduce_flashing": true, "strobe": "full", "fire_flicker": true, "physics_hold": true,
		"web_mode": "swing",
		"run_mode": "both", "run_dir": "blend", "run_needs_stick": true, "floor_offset_m": 0.0, "floor_trim_m": 0.0, "floor_auto": true,
		"dominant_eye": "right", "desk_scope": "toggle", "stick_crouch": true},   ## (7A) dominant_eye: the eye that looks through a SCOPE (VR) — left | right · desk_scope: right-click scope on desktop — toggle | hold · stick_crouch: right stick DOWN   ## (floor8b-1120) floor_trim_m: MY manual floor (wrist Calib ▸ Floor −1/+1 cm), ADDED to the session floor_offset_m — the auto prompt never touches it · floor_auto: the once-per-session floor prompt on/off crouches (BONELAB)   ## RUNNING (Zeke 10-26): both | armswing | joystick                     ## web slinging: "swing" (pendulum) or "pull" (the web reels you in — easier on the stomach)
	"input": {"mouse_sens": 1.0, "invert_y": false, "key_turn": "smooth", "key_turn_speed": 120.0, "key_snap_angle": 45.0,
		"air_strafe": true, "controls_notice": false,
		"desk_swap_hands": false, "desk_chord_ms": 120.0, "desk_charge": "hold", "desk_grip": "hold",
		"desk_control": "hold", "desk_flick": "hold", "desk_dash": "tap", "desk_earth_hold_range": false},   ## desk_* (deskcore8f-1122, 8F desktop powers — desk_bend.gd; Settings ▸ Controls ▸ Powers): swap hands (LMB = right) · the both-hands chord window ms (80–250) · charge hold | click · grip / control / flick hold | toggle · Shift-tap earth Dash tap | off · earth Q/E prefer the Hold power over the hand grab   ## air_strafe + controls_notice (deskctl-1111): see player_flat _air_control / Keybinds
	"keys": Keybinds.DEFAULTS,   ## (deskctl-1111) desktop keybinds: action → "E" / "Ctrl,C" / "Mouse1" (keybinds.gd; Settings ▸ Controls)   ## key_turn* (desktop-1103): the arrow keys turn you (player_flat.gd)
	"social": {"speech_bubbles": false, "share_avatar": true, "personal_space": false},
	"net": {"address": "", "port": 7777, "join_code": "", "admin_code": "", "tunnel_ok": ""},   ## tunnel_ok (friends2-1103): the private-network key the temple once let in (net.gd tunnel_hint)
	"archery": {"rest_side": "draw_hand"},       ## arrow side: draw_hand (Zeke 10-26, thumb-draw) | bow_hand (Western 3-finger)
	"powers": {"power": "", "flight": false, "earth_jump": "launch"},   ## earth_jump (Zeke 11-16 12:5x): launch = a set launch speed | shove = the rising pillar pushes you
	"water": {"skate_loops": true, "skate_view_roll": true},   ## (6C ice W8, Zeke Q4) real upside-down skating LOOPS + the VIEW rotating with the trail — default ON; either off = the comfort fallback (pitch ±60°, upright view, no inversion) for the headset A/B
	"fire": {"linked_power": true},              ## (5A, Zeke 11-13) the jets' power: linked = both sticks move both hands' throttle; off = per hand    ## my chosen MAIN superpower (powers.gd LIST) + the flight ADD-ON (flystack-1110) — the server still decides
	"setup": {"done": false, "version": 0, "skipped": false},   ## (friends-1103) the first-launch wizard (setup_wizard.gd)
	"privacy": {"perf_reports": false, "perf_reports_asked": false},          ## (perf-1104) share an anonymous performance report (perf_report.gd) — OFF unless the player says yes
}

var _cfg := ConfigFile.new()
var _started := false                  ## (xrfix-1104) _ready's first _apply_all is done (is_node_ready() is already true inside _ready)

func _ready() -> void:
	print("[version] %s" % BuildInfo.label())   # (bugpass-1104) which release this is, first line of every log
	_ensure_buses()
	if _cfg.load(save_path) != OK:
		print("[settings] no saved settings yet — using defaults")
		fresh_install = true
	else:
		migrate_schema(_cfg)   # (updater-1107) [meta] schema=N, one step per change — unknown keys are always kept
	if not fresh_install:   # (deskcore8f-1122) NEW key rows never steal a key the player already uses (CLASSIC T = left hand)
		var have := {}
		for a in Keybinds.DEFAULTS: if _cfg.has_section_key("keys", a): have[a] = str(_cfg.get_value("keys", a))
		var add := Keybinds.fill_missing(have)
		for a in add: _cfg.set_value("keys", a, add[a])
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if not _cfg.has_section_key(section, key):
				_cfg.set_value(section, key, DEFAULTS[section][key])
	if fresh_install: _cfg.set_value("meta", "schema", SCHEMA)   # a fresh file is already at the newest layout
	if DisplayServer.get_name() != "headless": auto_graphics(GpuProfile.adapter())   # players (the server/bots draw nothing)
	_apply_all()
	_started = true

## (updater-1107) SETTINGS SCHEMA — settings.cfg carries [meta] schema=N. Every change to the file's layout bumps SCHEMA and
## appends ONE step to migrate_step (N-1 → N). Steps run once, in order, from the file's schema (none = 0 = before this
## existed) up to SCHEMA. Keys this build doesn't know are NEVER erased (a rolled-back older build keeps a newer file's
## keys, and a newer schema than ours is left as-is — only steps we know run). Returns the schema the file ends at.
const SCHEMA := 4
static func migrate_schema(cfg: ConfigFile) -> int:
	var at := int(cfg.get_value("meta", "schema", 0))
	while at < SCHEMA:
		migrate_step(cfg, at + 1)
		at += 1
		cfg.set_value("meta", "schema", at)
	return at

static func migrate_step(cfg: ConfigFile, to: int) -> void:
	match to:
		1:   # every migration from before the schema existed (each was already idempotent, they ran on every load)
			if not cfg.has_section_key("graphics", "preset"):
				cfg.set_value("graphics", "preset", "custom")   # (11-02) an install from before auto-detect: the player's own values stay
			migrate_window_mode(cfg)
			migrate_foveation(cfg)
			if not cfg.has_section_key("setup", "done"):
				# (friends-1103) a player from before the wizard (Zeke, the tower): already set up — never shown it
				cfg.set_value("setup", "done", true); cfg.set_value("setup", "version", SetupFlow.VERSION)
		2:   # (fpscap-1111, Zeke 11-11 "it should be at like 120") desktop frame cap: 0 (= unlimited) was the old DEFAULT and
			# no menu could choose it, so every saved 0 is the default, not a choice ⇒ the new default 120
			if int(cfg.get_value("graphics", "max_fps", 0)) == 0: cfg.set_value("graphics", "max_fps", 120)
		3:   # (deskctl-1111, DK-72) desktop keybinds. A player from before them learned T = left hand, Q = sit, X = delete: they
			# keep that CLASSIC layout (nothing moves under their fingers) + a one-time notice about Settings ▸ Controls
			for a in Keybinds.CLASSIC:
				if not cfg.has_section_key("keys", a): cfg.set_value("keys", a, Keybinds.CLASSIC[a])
			cfg.set_value("input", "controls_notice", true)
		4:   # (mmb8f-1122, Zeke 11-22 21:2x: "middle mouse button becomes the power key") every saved file holds web_ball = Mouse3 (the
			# defaults are written on first load) — the web ball is now the POWER KEY + Left click, and Mouse3 is the power key. A
			# player who moved the web ball elsewhere keeps their key (it becomes power key + that key). Without this, fill_missing
			# would see Mouse3 taken and leave the power key UNBOUND for every existing player. Guard: settings_schema_unit.
			if cfg.has_section_key("keys", "web_ball") and str(cfg.get_value("keys", "web_ball")).strip_edges() == "Mouse3":
				cfg.set_value("keys", "web_ball", Keybinds.DEFAULTS.web_ball)

## (desktop-1103) the old "Fullscreen (desktop)" checkbox → the window-mode choice (kept: fullscreen = borderless)
static func migrate_window_mode(cfg: ConfigFile) -> void:
	if not cfg.has_section_key("graphics", "fullscreen"): return
	if not cfg.has_section_key("graphics", "window_mode"):
		cfg.set_value("graphics", "window_mode", "borderless" if bool(cfg.get_value("graphics", "fullscreen")) else "windowed")
	cfg.erase_section_key("graphics", "fullscreen")

## (foveation-1105) Zeke 11-05: foveation ON (smooth) by default. Every saved "off" dates from xrfix-1104's off-by-default
## (11-04 → 11-05) and low/medium/high are the old names: once, they become the new choices; after that it's the player's.
static func migrate_foveation(cfg: ConfigFile) -> void:
	if cfg.has_section_key("graphics", "foveation_v"): return
	if cfg.has_section_key("graphics", "foveation"):
		var v := str(cfg.get_value("graphics", "foveation"))
		cfg.set_value("graphics", "foveation", "max" if v == "high" or v == "max" else "smooth")
	cfg.set_value("graphics", "foveation_v", 2)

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
## (hitch2-1111) the cover's warming phase this boot: seconds + deferred loads under it (next boot's "N of M" and bar)
func record_warm(secs: float, jobs: int) -> void:
	_cfg.set_value("boot", "last_warm_s", snappedf(secs, 0.1))
	_cfg.set_value("boot", "last_warm_jobs", jobs)
	_save()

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
## (d7a-calib-1115) v2 adds the pose + shoulder keys (0 = never measured ⇒ the bodies fall back to today's crouch); the FLOOR left
## the store — it is SESSION state now (rig_xr floor_session_start / user://floor_session.cfg): yesterday's floor on today's runtime
## floor was the 2–6 in error. Old files still load (an old file's floor_offset_m is simply not restored; missing keys stay as they are).
const CALIB_KEYS := [["profile", "height_m"], ["profile", "arm_scale"], ["profile", "wingspan_m"],
	["profile", "stand_eye_m"], ["profile", "crouch_eye_m"], ["profile", "kneel_eye_m"], ["profile", "sit_floor_eye_m"],
	["profile", "shoulder_w_m"], ["profile", "shoulder_drop_m"], ["profile", "shoulder_fwd_m"], ["profile", "arm_len_m"]]
var calib_path := CALIB_PATH                        ## (unit tests point this elsewhere)
## (floor8c-1120) the extra-tracker calibration (TrackerRoles): {"manual": {id: role}, "offsets": {role: [12 floats]}} — saved per
## player in calibration.cfg as "trackers" (not a settings.cfg key: it belongs to the person, like the body numbers)
var tracker_cal := {"manual": {}, "offsets": {}}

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
	c.set_value(k, "trackers", tracker_cal)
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
			var tv = c.get_value(k, "trackers", null)
			if tv is Dictionary: tracker_cal = tv
			c.set_value("_live", "who", k); c.save(calib_path)
		"adopt": save_calibration(who)
	print("[calib] %s: %s" % [k, d])
	return d

## (deskctl-1111) DESKTOP KEYBINDS — the writes (keybinds.gd keeps the reads; see Keybinds.bound_value for why they're here).
## bind_key: `tok` becomes the action's key (add = an extra one); returns the other actions now sharing it, or ["reserved"]
func bind_key(action: String, tok: String, add := false) -> Array:
	var v := Keybinds.bound_value(action, tok, add)
	if v == "": return ["reserved"]
	set_value("keys", action, v)
	return Keybinds.sharing(action, tok)

## set_keys: a whole layout ("standard" = reset to defaults, "classic" = before 11-11)
func set_keys(which: String) -> void:
	var d := Keybinds.layout(which)
	for a in d: set_value("keys", a, d[a])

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
	load("res://scripts/sfx_duck.gd").ensure()   # (d7b-rest-1115) the Loud bus + sidechain ducks: speech > SFX/Music, guns/fire > Music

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
		"keys":
			if _started: Keybinds.reload()            # (deskctl-1111) a rebind lands at once (start: the first read loads them)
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
				"render_scale":
					# (xrfix-1104) in VR the 3D buffer is never scaled (a scaled one broke the headset view): the scale is the
					# OpenXR swapchain size, set once at start — a change in VR is saved and applies next start (xr_session.gd)
					if XrRender.headset(vp):
						vp.scaling_3d_scale = 1.0
						if not _started: XrRender.set_vr_resolution(float(v))
						else: print("[settings] render scale %.2f saved — in VR it applies at the next start" % float(v))
					else: vp.scaling_3d_scale = clamp(float(v), 0.5, 2.0)
				"foveation":
					if XrRender.headset(vp): XrRender.apply_foveation(vp, str(v))
				"msaa": vp.msaa_3d = int(v) as Viewport.MSAA   # 0 off, 1 2x, 2 4x, 3 8x
				"shadows": ShadowQ.set_level(str(v))           # (shadows-1110) live: sun/moon on/off, distance, atlas, mid-caster cull
				# (fpscap-1111) a DESKTOP cap (vsync is the first limit; this is the backstop when vsync is off or ignored, so
				# the GPU isn't burned on frames nobody sees). In VR OpenXR paces every frame ⇒ no engine cap there.
				"max_fps":
					if DisplayServer.get_name() != "headless":   # the dedicated server / bots keep world.gd's own tick cap
						Engine.max_fps = 0 if XrRender.headset(vp) else int(v)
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
			if key in ["avatar", "height_m", "avatar_public", "arm_scale", "match_height"] and has_node("/root/Net"):
				get_node("/root/Net").send_look()
