extends CharacterBody3D
## Shares the player interface with rig_xr.gd: rig_kind, display_name, get_pose(), action_pressed.
## Flatscreen player — mouse+keyboard walk-around for Parsec testing before VR.
## WASD move, mouse look (or the arrow keys), Shift run, Space jump, Esc / Tab menu (frees the mouse), F free / catch the mouse.
## Built in code so no InputMap setup is needed (reads raw keys).

## (stride-1105, Zeke 11-05) walk / Shift-run = my avatar's OWN walk + full sprint (Gait, from its leg length) — the SAME
## numbers a VR player in that body gets (crossplay: one speed table). Was a fixed 3.2 / 4.5 m/s.
## (9HF-18) …and the web power's sprint ceiling, like a VR web-runner's (movement_armswing SPIDER_SPRINT: VR ran 15 m/s, desktop stayed at 8)
func gait_speeds() -> Vector2:
	var leg := Gait.leg_of(own_body, float(Settings.get_value("profile", "height_m")))
	var web: bool = Net.powers != null and Net.powers.mine() == "web"
	return Vector2(Gait.walk(leg), maxf(Gait.sprint(leg), SPIDER_SPRINT) if web else Gait.sprint(leg))
const SPIDER_SPRINT: float = preload("res://scripts/movement_armswing.gd").SPIDER_SPRINT
const JUMP := 4.8
const MOUSE_SENS := 0.0024   # × Settings input/mouse_sens
const EYE_H := 1.70
## the key line at the top of the screen = Keybinds.hud_text(): the CURRENT bindings (deskctl-1111; was a hard-coded HUD_KEYS
## string). The full sheet: setup_controls.gd "desktop" — unit/setup_unit C5/C7.
func hud_keys() -> String:
	return Keybinds.hud_text() + (("\n" + Keybinds.hud_stance(Powers.mine())) if _desk and _desk.can_stance(Powers.mine()) else "") + (("\n" + hud_note) if hud_note != "" else "")

signal action_pressed(action: String)
var rig_kind := "desktop"
var display_name := "Zeke"
var hud_note := ""
var health_hud: Node3D                   ## (u7a) health_hud.gd
var _menu_layer: CanvasLayer

var _yaw := 0.0
var _pitch := 0.0
var _cam: Camera3D
var _captured := false
var _coyote := 0.0
var _grab_local := Vector3.ZERO
var _grab_local_l := Vector3.ZERO
var _jump_queued := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)

func _ready() -> void:
	collision_layer = Layers.PLAYER_BODY             # (was WORLD: props' solver contacts plowed them with infinite mass)
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.BODY_BLOCK   # (10-31) + Iris's eye: walk into it and you stop
	# (desk9-1123) STANDING ON LOOSE PROPS never carries/launches me — VR parity with rig_xr (10-26: a spinning beach ball launched a VR
	# player 42 m up). The engine's platform carry takes the floor's contact-point velocity (spin included) and fires it into me on
	# leaving; mp/deskgunmp's bot walked onto guns it had set down at its feet ⇒ lifted 2.2 m, shoved 5–9 m. Only LOOSE props (PROPS,
	# the one dynamic layer in my mask) are taken out: kinematic platforms (WORLD lifts/trains, BODY_BLOCK sky cars + the tower elevator,
	# which strip themselves while riding) carry me as before. Guard: harness unit/desk_guns_unit P1.
	platform_floor_layers &= ~Layers.PROPS
	platform_wall_layers &= ~Layers.PROPS
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new(); cap.height = 1.7; cap.radius = 0.3
	col.shape = cap; _col = col
	col.position = Vector3(0, 0.85, 0)
	add_child(col)
	_cam = Camera3D.new()
	_cam.position = Vector3(0, EYE_H, 0)
	_cam.current = true
	_cam.cull_mask &= ~2               # my own avatar (layer 2) shows only in mirrors
	add_child(_cam)
	# F5 THIRD PERSON (crossplay research #8): a boom camera behind my eyes; sees my whole avatar (head too)
	_tp = Camera3D.new(); _tp.cull_mask = (_cam.cull_mask | 2) & ~8; _tp.current = false
	_cam.add_child(_tp)
	# face the dais (-Z toward centre from the spawn at +Z)
	_yaw = 0.0   # camera looks down -Z = toward the dais
	_apply_look()
	_capture(true)
	# a small HUD hint
	var lbl := Label.new(); lbl.name = "KeysHint"
	lbl.text = hud_keys()
	lbl.position = Vector2(16, 12); lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.set_anchors_preset(Control.PRESET_TOP_WIDE); lbl.offset_left = 16; lbl.offset_right = -16; lbl.offset_top = 12
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	var ci := CanvasLayer.new(); ci.name = "HudLayer"; ci.add_child(lbl); add_child(ci)
	# (u7a-ui-1115) HEALTH: bar + numbers bottom-left, low-health vignette, hit flash — health_hud.gd
	health_hud = Node3D.new(); health_hud.set_script(load("res://scripts/health_hud.gd")); add_child(health_hud); health_hud.attach_desktop(self)
	# CROSSHAIR + what E / Q / Space would do here (crossplay research #3)
	_dot = ColorRect.new(); _dot.name = "Crosshair"; _dot.size = Vector2(6, 6); _dot.color = Color(1, 1, 1, 0.75)
	# (desktop-1103) MOUSE_FILTER_IGNORE: a ColorRect STOPS the mouse by default, and this one sits at the screen centre —
	# exactly where a CAPTURED mouse's events are reported. Since 10-23 it ate every motion + click before _unhandled_input:
	# no mouse look, no click-to-throw/web, on any mouse or touchpad (Zeke 11-03). _input now routes a captured mouse first.
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.set_anchors_preset(Control.PRESET_CENTER); _dot.position = -_dot.size * 0.5
	var cc := Control.new(); cc.set_anchors_preset(Control.PRESET_FULL_RECT); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(_dot); ci.add_child(cc)
	_prompt = Label.new(); _prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE; _prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.set_anchors_preset(Control.PRESET_CENTER); _prompt.position = Vector2(-160, 18); _prompt.size = Vector2(320, 30)
	_prompt.add_theme_color_override("font_color", Color(1, 0.95, 0.8)); _prompt.add_theme_constant_override("outline_size", 4)
	_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8)); cc.add_child(_prompt)
	_apply_fov()
	# Settings overlay (Tab). Same Control the VR panel uses.
	_menu_layer = CanvasLayer.new(); _menu_layer.layer = 10
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate()
	var holder := Control.new(); holder.name = "MenuHolder"; holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(menu); _menu_layer.add_child(holder)
	_menu_layer.visible = false
	add_child(_menu_layer)
	menu.resized.connect(_layout_menu)
	get_viewport().size_changed.connect(func(): _apply_ui_scale(); _apply_fov())   # window mode / resize
	menu.close_requested.connect(func(): set_menu(false))
	_menu = menu
	_apply_ui_scale()
	# _fit_first_window()   # DROPPED (Zeke 11-11: "drop it, no need") — the first window stays at the project default
	display_name = Settings.get_value("profile", "name")
	Settings.changed.connect(_on_setting)
	Net.notice.connect(show_notice)
	_rebuild_own_body()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k in ["avatar", "height_m", "arm_scale", "match_height"]: _rebuild_own_body())
	_web_setup()
	_desk = DeskBend.new(self); cc.add_child(_desk.hud_control())     # (deskcore8f-1122, 8F) desktop powers + guns input (desk_bend.gd)
	if Settings.get_value("input", "controls_notice"):                 # (deskctl-1111) once, for players from before keybinds
		Settings.set_value("input", "controls_notice", false)
		show_notice.call_deferred("New: Settings ▸ Controls — change any key, or try the Standard layout (Q / E = left / right hand). Air strafe is there too. Your keys haven't changed.", 9.0)

func _capture(on: bool) -> void:
	_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

## (IRIS_FLAT_TRACE, harness/client/deskflat.sh) where the menu's controls are ON SCREEN (window pixels), so a test can
## click them with the real mouse: every tab, every dropdown (+ its items while open), check boxes, Close
func _ui_dump() -> Dictionary:
	var out := {"tabs": [], "ctl": {}}
	var tabs: TabContainer = _menu.get("tabs")
	if tabs:
		var bar := tabs.get_tab_bar()
		for i in bar.tab_count:
			var r := bar.get_tab_rect(i); var g := bar.get_global_transform() * r.get_center()
			out.tabs.append([bar.get_tab_title(i), roundi(g.x), roundi(g.y)])
		out["tab"] = tabs.current_tab
	for c in _menu.find_children("*", "Control", true, false):
		var n := str(c.name)
		if not (n.begins_with("dd_") or n.begins_with("ck_") or n in ["Close", "RunSetup", "ResetKeys", "ClassicKeys"] or n.begins_with("key_") or (n.begins_with("item") and c.get_parent() is GridContainer)): continue
		if not (c as Control).is_visible_in_tree(): continue
		var r2 := (c as Control).get_global_rect()
		var key := n
		if n.begins_with("item"):                       # a dropdown's choice: its list sits right after the dropdown's row
			var lst := c.get_parent().get_parent(); var row := lst.get_parent().get_child(lst.get_index() - 1) if lst.get_index() > 0 else null
			var dd := row.find_child("dd_*", true, false) if row else null
			if dd == null: continue
			key = str(dd.name) + "/" + n
		out.ctl[key] = [roundi(r2.get_center().x), roundi(r2.get_center().y), roundi(r2.size.x), roundi(r2.size.y), c.get("open") if c.has_method("set_open") else null, (c as Control).get("text")]
	return out

static func _r4(r: Rect2) -> String: return "%d,%d,%d,%d" % [r.position.x, r.position.y, r.size.x, r.size.y]

func _hover_path() -> String:
	var c := get_viewport().gui_get_hovered_control()
	return (str(c.get_path()) + ":" + c.get_class()).replace(" ", "_") if c else "-"
var _mm_in := 0          ## (desktop-1103) mouse-motion events seen in _input / reaching the game (IRIS_FLAT_TRACE)
var _mm_game := 0
func _unhandled_input(e: InputEvent) -> void:
	_game_input(e)

## everything the game does with keys + mouse. A CAPTURED mouse comes here straight from _input (no GUI in between);
## keys, and a free mouse's clicks (click = catch it), come via _unhandled_input after the GUI had its turn
func _game_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion: _mm_game += 1
	if _menu_layer.visible:
		return
	if _desk and (_captured or e is InputEventKey) and _desk.input(e): return   # (deskcore8f, 8F) bend stance / gun keys (desk_bend.gd)
	if _web_input(e): return                                             # POWERS: web slinging (mouse buttons, wheel, Space)
	if _fly_input(e): return                                             # POWERS: flight (double-tap Space)
	if _ev("set_down", e) and desk_gun() != null:                        # (deskguns8f, D4) a GUN: right-click = AIM DOWN SIGHTS (every gun; a scope
		var on: bool = e.pressed if str(Settings.get_value("comfort", "desk_scope")) == "hold" else (e.pressed and not desk_ads())   # also shows its 7A picture)
		if str(Settings.get_value("comfort", "desk_scope")) == "hold" or e.pressed: set_desk_ads(on)
		return                                                           #   (E / Q sets it down)
	if _ev("use", e) and e.pressed and _desk and _desk.gun_handler() != null: _desk.gun_handler().cancel()   # (D4) a click stops a shell-by-shell reload
	if _ev("set_down", e) and e.pressed and _held:
		desktop_release(false); return                                   # right-click: set it down
	if e is InputEventMouseButton and e.pressed and _held and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_hold_dist = clamp(_hold_dist + (0.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1), 0.5, 2.0); return
	if e is InputEventMouseMotion and _captured and _held and Keybinds.held("rotate_held") and desk_gun() == null:   # (D4: R is the gun's reload)
		_hold_rot = (Basis(Vector3.UP, e.relative.x * 0.01) * Basis(Vector3.RIGHT, e.relative.y * 0.01) * _hold_rot).orthonormalized()
		return                                                           # R + mouse: turn what you hold (not your view)
	if e is InputEventMouseMotion and _captured:
		look_by(e.relative)
	elif e is InputEventMouseButton and e.pressed and not _captured:
		_capture(true)
	elif _ev("use", e) and Build.pen and not _held:
		if e.pressed: Build.pen_down(); Build.pen_move(_pen_point())
		else: Build.pen_up()
	elif _ev("use", e) and e.pressed and _carrying_iris:
		_carrying_iris = false                              # click while carrying her = a toss
		Net.carry_iris(false, 2, -_cam.global_transform.basis.z * 6.0 * Strength.factor(self) + velocity * 0.5)
	elif _ev("use", e) and _held and _held.has_method("desktop_draw_start"):
		if e.pressed: _held.desktop_draw_start()                 # holding a BOW: hold to draw, release to shoot where you look
		else: _held.desktop_fire(_cam.global_position, -_cam.global_transform.basis.z)
	elif _ev("use", e) and _held and str(_held.get_meta("spleef_tool", "")) == "shovel":
		if e.pressed: Net.spleef.desktop_strike(_cam.global_position, -_cam.global_transform.basis.z, [_held.get_rid(), get_rid()])   # (spleef-1105) a click = one shovel stab at the tile you look at (fixed impulse = a median VR stab)
	elif _ev("use", e) and _held and _potion_of(_held) != null:
		_potion_of(_held).desktop_use(e.pressed)               # (7A W8) a HEALTH POTION: click = uncork, hold = drink (never thrown)
	elif _ev("use", e) and not _held and DeskBend.is_gun(_held_l):   # (deskguns8f, D4) a gun in the LEFT hand only: left click fires it
		if e.pressed: _held_l.use()
		else: _held_l.use_release()
	elif _ev("use", e) and _held and _held.has_method("use"):
		if e.pressed: _held.use()                              # holding a TOOL (the laser gun): click = its trigger
		elif _held.has_method("use_release"): _held.use_release()   # (sonic_gun_1108) a hold-to-charge trigger lets go
	elif _ev("use", e) and _held:
		if e.pressed: _charging = true; _charge = 0.0          # hold to throw harder
		elif _charging: _charging = false; desktop_release(true)
	elif _ev("use", e) and e.pressed and not _held and Net.spleef and Net.spleef.snow_round_mine():
		if not Net.spleef.desktop_throw(_cam.global_position, -_cam.global_transform.basis.z):   # (spleef2-1105) infinite snowballs:
			show_notice("Reloading…", 0.8)                     #   a click throws, a new one is in your hand 1.8 s later
	elif _ev("use", e) and e.pressed and _captured:
		_click_pointable()
	elif (e is InputEventKey or e is InputEventMouseButton) and e.pressed:
		if (Keybinds.is_event("turn_left", e) or Keybinds.is_event("turn_right", e)) and not e.is_echo() and str(Settings.get_value("input", "key_turn")) == "snap":
			_yaw += deg_to_rad(float(Settings.get_value("input", "key_snap_angle"))) * (1.0 if Keybinds.is_event("turn_left", e) else -1.0)
			_apply_look()
		elif Keybinds.is_event("free_mouse", e):
			_capture(not _captured)
		elif Keybinds.is_event("grab_left", e) and not e.is_echo():                  # LEFT hand (Zeke 10-23: "one in each hand")
			if _held_l: _release_left()
			else: _grab_left()
		elif Keybinds.is_event("grab_right", e) and not e.is_echo():
			if _carrying_iris: _carrying_iris = false; Net.carry_iris(false, 2)
			elif _iris_hand != {}: Net.iris_hand(false, 2, _iris_hand["side"]); _iris_hand = {}
			elif _held: desktop_release(false)
			elif Interact.get_off(): pass                                    # (interact9) on a ride: E again = get off
			elif _sliming: _sliming = false; for sl in get_tree().get_nodes_in_group("slime"): sl.release("desk")
			elif _tug != null: _tug_release()
			elif _rock != null: _rock_release()
			else: interact()                                                 # (interact9-1123, DK-9-9) THE ONE INTERACT KEY
		elif Keybinds.is_event("talk", e):
			# (deskctl-1111) the FIRST press latches push-to-talk; key-repeats don't — a repeat still queued when the window
			# loses focus re-latched it right after release_held_inputs (deskflat D14, 4 of 5 runs on this branch)
			if not e.is_echo(): Voice.set_ptt(true); ptt_down = true
		elif Keybinds.is_event("third_person", e) and not e.is_echo():
			_toggle_third()
		elif e is InputEventKey and e.keycode == KEY_F3 and not e.is_echo():
			PhysDebug.toggle()                       # physics debug overlay (owners, velocities, holds, joints)
		elif Keybinds.is_event("jump", e) and not e.is_echo() and _sit == null and not _climbing:
			_jump_queued = 0.15                      # jump on PRESS, with a short grace window
		elif not e.is_echo(): _build_key(Keybinds.action_of(e))
	elif (e is InputEventKey or e is InputEventMouseButton) and not e.pressed and Keybinds.is_event("talk", e):
		Voice.set_ptt(false); ptt_down = false

## (deskctl-1111) this event is the action's key / button (Settings ▸ Controls) and not a key-repeat
func _ev(action: String, e: InputEvent) -> bool:
	return (e is InputEventKey or e is InputEventMouseButton) and not e.is_echo() and Keybinds.is_event(action, e)

## (interact9-1123, DK-9-9 — Zeke 11-23 "E is fine") E with empty hands = THE ONE INTERACT: Interact.query picks what's in reach under
## the crosshair, vehicle seat (ride) > button / kiosk / door (press) > prop / gun (pick = the hand grab chain below, unchanged). The
## HUD prompt (_update_prompt) shows the same query's answer. Guard: harness unit/interact_unit (L1 lint over the registry, W1–W5 walk
## the player to each kind and press E).
var last_interact := {}                          ## (tests) what the last E acted on: {kind, label} ({} = nothing)
func interact_target() -> Dictionary:
	return Interact.query(self, _cam.global_position, -_cam.global_transform.basis.z, _my_rids())
func interact() -> void:
	var t := interact_target()
	last_interact = {} if t.is_empty() else {"kind": t["kind"], "label": t["label"]}
	if not t.is_empty() and t["kind"] != "pick" and Interact.act(t, self): return
	if _grab_looked_at() or _slime_looked_at() or _tug_looked_at() or _iris_hand_looked_at() or _carry_looked_at() or _rock_looked_at(): return
	last_interact = {}
	show_notice("Nothing to use here — get closer and look at it.")

## Desktop stand-in for a hand: press the pressable you're looking at, if it's within reach. (interact9: E goes through interact() now;
## kept for callers/tests that press directly)
func _press_looked_at() -> void:
	var best: Node = null
	var best_ang := deg_to_rad(18.0)
	var eye := _cam.global_position
	var look := -_cam.global_transform.basis.z
	for btn in get_tree().get_nodes_in_group("pressable"):
		var to: Vector3 = btn.global_position - eye
		if to.length() > 2.3: continue
		var ang := look.angle_to(to)
		if ang < best_ang:
			best_ang = ang
			best = btn
	if best: best.desktop_press()
	else: show_notice("Get closer and look at the button.")

var _notice: Label
var _notice_t := 0.0
func show_notice(t: String, secs := 3.5) -> void:
	if not _notice:
		_notice = Label.new(); _notice.add_theme_font_size_override("font_size", int(round(22.0 * _hud_s))); _notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
		# (textui-1109, DK-53) the same hint rules as VR: wrapped, ≤ half the window wide, bottom-centre (HintText.flat_rect)
		_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_notice.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85)); _notice.add_theme_constant_override("outline_size", 6)
		var l := CanvasLayer.new(); l.add_child(_notice); add_child(l)
	_notice.text = t; _notice.visible = true; _notice_t = secs
	var vp := get_viewport().get_visible_rect().size
	_notice.size = Vector2(vp.x * HintText.FLAT_W_FRAC, 0.0); _notice.reset_size()
	_notice.size.x = vp.x * HintText.FLAT_W_FRAC
	var r := HintText.flat_rect(vp, _notice.get_combined_minimum_size().y)
	_notice.position = r.position; _notice.size = r.size

var _trace_t := 0.0
## (spleef2-1105) the SNOWBALL RELOAD under the crosshair while I'm in a snowball round: a bar that fills over the 1.8 s,
## white = a snowball is in your hand
var _reload_bar: ProgressBar
func _reload_hud() -> void:
	var on: bool = Net.spleef != null and Net.spleef.snow_round_mine()
	if not on:
		if _reload_bar: _reload_bar.visible = false
		return
	if _reload_bar == null:
		_reload_bar = ProgressBar.new(); _reload_bar.name = "SnowReload"; _reload_bar.show_percentage = false
		_reload_bar.min_value = 0.0; _reload_bar.max_value = 1.0; _reload_bar.custom_minimum_size = Vector2(60, 6)
		_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reload_bar.set_anchors_preset(Control.PRESET_CENTER); _reload_bar.position = Vector2(-30, 16)
		var l := CanvasLayer.new(); l.name = "SnowReloadLayer"; l.add_child(_reload_bar); add_child(l)
	var f: float = Net.spleef.reload_frac()
	_reload_bar.visible = true; _reload_bar.value = f
	_reload_bar.modulate = Color(1, 1, 1, 0.9) if f >= 1.0 else Color(0.55, 0.75, 1.0, 0.8)

func _process(delta: float) -> void:
	_reload_hud()
	_drive_own_body(delta)
	_key_turn(delta)
	if OS.get_environment("IRIS_FLAT_TRACE") != "":
		_trace_t -= delta
		if _trace_t <= 0.0:
			_trace_t = 0.25
			print("[flat] yaw=%.4f pitch=%.4f mode=%d captured=%s menu=%s focus=%s mm_in=%d mm_game=%d hover=%s ui=%.3f menu_rect=%s vp=%s win=%d" % [_yaw, _pitch,
				Input.mouse_mode, _captured, _menu_layer.visible, get_window().has_focus(), _mm_in, _mm_game, _hover_path(), ui_scale,
				_r4(menu_rect()), "%dx%d" % [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y], DisplayServer.window_get_mode()]
				+ " ptt=%s charging=%s pos=%.2f,%.2f,%.2f font=%d" % [ptt_down, _charging, global_position.x, global_position.y, global_position.z,
				(get_node("HudLayer/KeysHint") as Label).get_theme_font_size("font_size")])
			if _menu_layer.visible: print("[flat-ui] " + JSON.stringify(_ui_dump()))
	if _web and (_web.any() or _web_was_on or _web.is_flying(0) or _web.is_flying(1) or _web.fading_count() > 0):
		var pp := get_pose(); _web.set_body_point(global_position + CHEST); _web.draw([pp["left"].origin, pp["right"].origin], delta)
		_web_was_on = _web.any() or _web.is_flying(0) or _web.is_flying(1)
	if _yanking: _yank_charge = min(_yank_charge + delta / YANK_FULL_S, 1.0)
	if _mmb_t > 0.0 and Keybinds.held("web_ball") and Powers.mine() == "web":    # hold = cycle the ball size
		var held_s: float = Time.get_ticks_msec() / 1000.0 - _mmb_t
		var steps := int(held_s / float(_web.T.size_cycle_s))
		if steps > 0 and steps != _mmb_steps: _mmb_steps = steps; _mmb_cycled = true; ball_size = (ball_size + 1) % 3; show_notice("size: " + ["normal", "large", "extra-large"][ball_size])
	elif _mmb_t > 0.0 and not Keybinds.held("web_ball"): _mmb_t = 0.0; _mmb_steps = 0
	if _prompt: _update_prompt(delta)
	if _desk: _desk.hud_update()                                         # (deskcore8f, 8F) stance ring + charge arcs
	_gun_hud()                                                           # (deskguns8f, D4) a gun in hand: NO crosshair at all
	if _third: _place_tp()
	if _charging: _charge = min(_charge + delta / 0.6, 1.0)
	if Build.drawing: Build.pen_move(_pen_point())
	if _notice_t > 0.0:
		_notice_t -= delta
		if _notice_t <= 0.0: _notice.visible = false

var _tp: Camera3D
var _third := false
func _toggle_third() -> void:
	_third = not _third
	_tp.current = _third; _cam.current = not _third
	show_notice("Third person (F5 to go back)" if _third else "First person")

func _place_tp() -> void:
	var eye := _cam.global_position
	var want: Vector3 = _cam.global_transform * Vector3(0.35, 0.25, 2.3)
	var q := PhysicsRayQueryParameters3D.create(eye, want, Layers.WORLD); q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	_tp.global_position = want if hit.is_empty() else hit.position + (eye - hit.position).normalized() * 0.2
	_tp.global_basis = _cam.global_basis

var _dot: ColorRect
var _prompt: Label
var _prompt_t := 0.0
## what the crosshair is on, and the key that would act on it
func _update_prompt(delta: float) -> void:
	_prompt_t -= delta
	if _prompt_t > 0.0: return
	_prompt_t = 0.08
	var txt := ""
	if _held and is_instance_valid(_held):
		var pot = _potion_of(_held)
		if pot != null: txt = "%s: %s · %s / %s: set down · scroll: nearer/further" % [K("use"), "pull the cork" if bool(pot.corked) else ("drinking…" if bool(pot.drinking) else "hold to DRINK"), K("grab_right"), K("set_down")]
		else: txt = "%s: throw (hold = harder) · %s / %s: set down · scroll: nearer/further · %s+mouse: turn" % [K("use"), K("grab_right"), K("set_down"), K("rotate_held")] + (("  · %s: fix" % K("build_fix")) if str(_held.get("prop_id")).begins_with("b") else "")
	elif Motos.riding != null and Motos.riding.sim is MotoHover: txt = "W go · S brake · A / D lean · Space / Ctrl up / down · %s hold altitude · %s / %s: get off" % [K("rotate_held"), K("grab_right"), K("sit")]   # (bikes9cimp)
	elif Motos.riding != null: txt = "W go · S brake · A / D lean · Space rear brake · Shift clutch · %s / %s: get off" % [K("grab_right"), K("sit")]   # (moto9 + int9a: E gets off)
	elif Interact.riding(): txt = "%s — get off" % K("grab_right")             # (interact9) on a ride (a vehicle's own prompt may extend it)
	elif _sit != null: txt = "%s / %s: stand up" % [K("sit"), K("jump")]
	elif _web and _web.any(): txt = ("PULL… %d %%  (let go of %s to fling)" % [int(_yank_charge * 100.0), K("run")]) if _yanking else "let go of the mouse: let go · hold %s + let go: PULL (longer = harder) · wheel: reel · %s: let go of both" % [K("run"), K("jump")]
	elif _fly and _fly.flying: txt = "%s fly where you look · %s up · %s down · %s fast · double-tap %s: stop flying" % [Keybinds.wasd(), K("jump"), K("crouch"), K("run"), K("jump")]
	elif _climbing: txt = "%s/%s up · %s down · %s let go" % [K("jump"), K("forward"), K("back"), K("run")]
	else:
		var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
		var space := get_world_3d().direct_space_state
		var it := interact_target()                                      # (interact9-1123) what E does: "E — ride / press / pick up X"
		if not it.is_empty() and it["kind"] != "pick": txt = Interact.prompt_of(it)
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * 2.6, Layers.PROPS | Layers.UI | Layers.WORLD | Layers.CLIMBABLE)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q) if txt == "" else {}
		if not hit.is_empty():
			var c = hit.collider
			if c.has_method("point_press"): txt = "%s — press  (or click)" % K("grab_right")
			elif c.has_method("net_set"):
				var kg: float = c.mass
				var nm := Interact.name_of(c); nm = (" " + nm) if nm != "" else ""
				if c.get("fixed"): txt = "%s — select%s (fixed)" % [K("grab_right"), nm]
				elif kg > Strength.capacity(self, 2) * 1.3 and c.get("jointed") != true: txt = "%s — drag%s  (%.0f kg — too heavy to lift)" % [K("grab_right"), nm, kg]
				else: txt = "%s — pick up%s  (%s)" % [K("grab_right"), nm, (("%.0f g" % (kg * 1000.0)) if kg < 1.0 else ("%.1f kg" % kg))]
			elif c is CollisionObject3D and (c.collision_layer & Layers.CLIMBABLE) != 0 and hit.position.distance_to(from) < 1.4: txt = "%s: climb" % K("jump")
			elif Seats.find(space, from, fwd, global_position.y, [get_rid()]) != null: txt = "%s: sit" % K("sit")
		if txt == "" and _web and Powers.mine() == "web":
			var an := _web.find_anchor(space, from, fwd, global_position + CHEST)
			if not an.is_empty(): txt = "hold right / left click: web" + ("  (assist)" if an.assisted else "") + " · %s+%s: web ball" % [Keybinds.pkey(), K("web_ball")]
		if txt == "":
			for btn in get_tree().get_nodes_in_group("pressable"):
				var to: Vector3 = btn.global_position - from
				if to.length() < 2.3 and fwd.angle_to(to) < deg_to_rad(18.0): txt = "%s — press" % K("grab_right"); break
	_prompt.text = txt
	_dot.color = Color(1, 0.85, 0.4, 0.95) if txt != "" else Color(1, 1, 1, 0.6)

## (deskguns8f-1123, D4 — Zeke 11-22 22:0x "CROSSHAIR = NONE AT ALL") with a gun in either hand the centre dot is hidden (the muzzle
## decides where the shot goes, Bodycam); aiming ends when the gun leaves my hands. Guard: harness unit/desk_guns_unit N1.
func _gun_hud() -> void:
	var g = desk_gun()
	if _dot: _dot.visible = g == null
	if g == null and _ads: set_desk_ads(false)

## (deskctl-1111) an action's first key for a prompt ("E", "Left click")
static func K(action: String) -> String: return Keybinds.key1(action)

## FOV in HORIZONTAL degrees like most PC games (Godot's camera fov is vertical by default)
func _apply_fov_tp() -> void:
	if _tp: _tp.fov = _cam.fov

func _apply_fov() -> void:
	var h: float = deg_to_rad(float(Settings.get_value("graphics", "fov")))
	var vp := get_viewport().get_visible_rect().size
	var aspect: float = vp.x / max(vp.y, 1.0)
	_cam.fov = rad_to_deg(2.0 * atan(tan(h * 0.5) / aspect))
	_apply_fov_tp()

func _on_setting(section: String, key: String, value: Variant) -> void:
	if section == "keys" or (section == "powers" and key == "power"):   # (deskctl-1111) a rebind: the key line follows at once (deskcore8f: + the stance line when a power is picked)
		var kl := get_node_or_null("HudLayer/KeysHint") as Label
		if kl: kl.text = hud_keys()
	if section == "graphics" and key == "fov": _apply_fov()
	if section == "graphics" and key == "ui_scale": _apply_ui_scale()
	if section == "profile" and key == "name":
		display_name = value

## Tab / Esc open + close the menu (desktop-1103: Esc too, like every PC game) — in _input, BEFORE the GUI eats Tab for focus
## navigation. A CAPTURED mouse goes to the game here, before any Control can stop it (see the crosshair note in _ready).
func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion: _mm_in += 1
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_TAB or e.keycode == KEY_ESCAPE:
			set_menu(not _menu_layer.visible)
			get_viewport().set_input_as_handled()
			return
	if _captured and not _menu_layer.visible and (e is InputEventMouseMotion or e is InputEventMouseButton):
		_game_input(e)
		get_viewport().set_input_as_handled()

## (desktop-1103) alt-tab / a click on another window: the key-ups + button-ups never arrive, so nothing may stay held
## (push-to-talk stuck on, a throw charging forever, a web or a pen that never lets go). Godot clears its own key state
## (Input.is_key_pressed: WASD, crouch, the arrow keys) on its own; this is what the GAME latched on a press.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if not _released_on_blur: _released_on_blur = true; release_held_inputs()      # (both fire for one alt-tab)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_released_on_blur = false

var _released_on_blur := false

var ptt_down := false                ## V is held (push-to-talk) — what the game latched, whatever the mic plugin does with it
func release_held_inputs() -> void:
	if not is_inside_tree(): return
	Voice.set_ptt(false); ptt_down = false
	_charging = false; _charge = 0.0
	if _potion_of(_held) != null: _potion_of(_held).desktop_use(false)   # (7A W8) a held drink-click lost its button-up
	_yanking = false; _yank_charge = 0.0
	_jump_queued = 0.0; _mmb_t = 0.0; _mmb_steps = 0
	if Build.drawing: Build.pen_up()
	if _web: for h in 2: if _web.is_on(h) or _web.is_flying(h): web_release(h)
	if desk_scoped and str(Settings.get_value("comfort", "desk_scope")) == "hold": set_desk_scope(false)   # (7A) a held right-click lost its button-up
	print("[flat] focus lost: held inputs released")

## THE NO-MOUSE HINT: ~8 s of walking and not one mouse movement reached the game ⇒ say once how to turn without it
## (Zeke's laptop 11-03: WASD walked, the touchpad didn't turn — Windows' palm rejection mutes a touchpad while keys are held)
const NO_MOUSE_HINT := "Mouse or touchpad not turning you? Turn with the arrow keys ← →  (look up / down: ↑ ↓). A laptop touchpad is ignored while keys are held."
var _walk_no_mouse := 0.0
var _no_mouse_hinted := false
func _no_mouse_hint(delta: float, walking: bool) -> void:
	if _no_mouse_hinted or _mm_game > 0 or not walking: return
	_walk_no_mouse += delta
	if _walk_no_mouse >= 8.0:
		_no_mouse_hinted = true; show_notice(NO_MOUSE_HINT, 9.0); print("[flat] no-mouse hint shown")

## ---------- KEYBOARD TURNING (desktop-1103) ----------
## ← → turn (smooth at input/key_turn_speed °/s, or snap by input/key_snap_angle on each press), ↑ ↓ look up / down. For a
## laptop touchpad (Windows ignores it while keys are held — "palm rejection") or no mouse at all.
func _key_turn(delta: float) -> void:
	if _menu_layer.visible: return
	var turn := float(Keybinds.held("turn_left")) - float(Keybinds.held("turn_right"))
	var tilt := float(Keybinds.held("look_up")) - float(Keybinds.held("look_down"))
	if turn == 0.0 and tilt == 0.0: return
	var spd := deg_to_rad(float(Settings.get_value("input", "key_turn_speed")))
	if turn != 0.0 and str(Settings.get_value("input", "key_turn")) != "snap": _yaw += turn * spd * delta
	if tilt != 0.0: _pitch = clamp(_pitch + tilt * spd * 0.6 * delta, -1.4, 1.4)
	_apply_look()

## ---------- MENU SIZE (desktop-1103: "too small" on a 1080p laptop) ----------
## The panel is laid out for 600 px (the VR panel's SubViewport). Here it's scaled to the window — about ¾ of its height,
## never past the edges — × Settings ▸ Graphics ▸ "Menu + text size". The Control itself is scaled (not the layer), so the
## menu's own hit tests (dropdowns, drag-scroll: get_global_rect) stay in viewport pixels. The HUD lines scale with it.
const MENU_BASE := Vector2(600, 480)
var ui_scale := 1.0
var _hud_s := 1.0
## (wizscale-1111, Bee's first login 11-11: "the setup window is small and hard to read") `dpi` = the OS display scale
## (os_ui_scale: 1.0 at 100 %, 1.5 at 150 %): the menu is never smaller than its 600 px layout at that scale (still capped by
## the window). Most of the fix is first_window_size: the game opened in Godot's default 1152×648 window, which on a 1440p /
## 4K / 150 %-scaled screen is a postage stamp — the menu filled it, but it was tiny.
static func menu_scale_for(vp: Vector2, user: float, dpi := 1.0) -> float:
	var fit := minf(vp.x * 0.9 / MENU_BASE.x, vp.y * 0.9 / MENU_BASE.y)          # never past the window
	var want := minf(vp.x * 0.6 / MENU_BASE.x, vp.y * 0.72 / MENU_BASE.y)        # comfortable: ~¾ of the height
	return clampf(minf(maxf(want, maxf(dpi, 1.0)) * user, fit), 0.5, 4.0)

## the OS display scale (Windows: Settings ▸ Display ▸ Scale = the monitor's effective DPI / 96 — Godot's screen_get_scale is
## 1.0 there; macOS / Wayland report it directly). IRIS_UI_DPI=1.5 fakes it (tests). 1.0 headless / unknown.
static func os_ui_scale() -> float:
	var o := OS.get_environment("IRIS_UI_DPI")
	if o != "": return clampf(float(o), 1.0, 3.0)
	if DisplayServer.get_name() == "headless": return 1.0
	var s := DisplayServer.screen_get_scale()
	if OS.get_name() == "Windows": s = maxf(s, DisplayServer.screen_get_dpi() / 96.0)
	return clampf(s, 1.0, 3.0)

## THE FIRST WINDOW (wizscale-1111): a windowed start at the project's default size (nobody asked for one: no --resolution)
## grows — never shrinks — to ~80 % of the screen's usable area (16:9, centred), at least the default × the OS scale. On a
## 1080p screen 1536×864, 1440p 2048×1152, 4K 3072×1728; a 1366×768 laptop keeps 1152×648.
static func first_window_size(cur: Vector2i, usable: Vector2i, dpi := 1.0) -> Vector2i:
	if usable.x <= 0 or usable.y <= 0: return cur
	var h := minf(usable.y * 0.8, usable.x * 0.8 * 9.0 / 16.0)
	h = maxf(h, minf(cur.y * dpi, usable.y * 0.9))
	var want := Vector2i(int(round(h * 16.0 / 9.0)), int(round(h)))
	if want.x > usable.x or want.y > usable.y: return cur
	return want if want.y > cur.y else cur

func _fit_first_window() -> void:
	# Windows / macOS (friends' PCs) only: the harness's Linux/Xvfb windowed runs (boot probes, stills, perf) keep their sizes.
	# IRIS_WINDOW_FIT=1 forces it anywhere (tests), =0 turns it off.
	var force := OS.get_environment("IRIS_WINDOW_FIT")
	if force == "0" or DisplayServer.get_name() == "headless": return
	if force != "1" and not OS.get_name() in ["Windows", "macOS"]: return
	for a in OS.get_cmdline_args():
		if a.begins_with("--resolution") or a == "-f" or a == "--fullscreen" or a.begins_with("--position"): return
	await get_tree().process_frame; await get_tree().process_frame; await get_tree().process_frame   # after settings' window mode
	var w := get_window()
	if w == null or w.mode != Window.MODE_WINDOWED: return
	var dflt := Vector2i(int(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 648)))
	if w.size != dflt: return
	var scr := DisplayServer.window_get_current_screen()
	var ur := DisplayServer.screen_get_usable_rect(scr)
	var sz := first_window_size(w.size, ur.size, os_ui_scale())
	if sz == w.size: return
	w.size = sz
	w.position = ur.position + (ur.size - sz) / 2
	print("[flat] first window %dx%d → %dx%d (screen %dx%d usable, os scale %.2f)" % [dflt.x, dflt.y, sz.x, sz.y, ur.size.x, ur.size.y, os_ui_scale()])

func _apply_ui_scale() -> void:
	var vp := get_viewport().get_visible_rect().size
	ui_scale = menu_scale_for(vp, float(Settings.get_value("graphics", "ui_scale")), os_ui_scale())
	_layout_menu()
	var hud_s := clampf(maxf(vp.y / 900.0, os_ui_scale()), 1.0, 2.5) * float(Settings.get_value("graphics", "ui_scale"))   # the key line + prompt + notices
	_hud_s = hud_s
	for l in [get_node_or_null("HudLayer/KeysHint"), _prompt, _notice]:
		if l: l.add_theme_font_size_override("font_size", int(round((22.0 if l == _notice else 16.0) * hud_s)))
	if _prompt: _prompt.size = Vector2(640, 40) * hud_s; _prompt.position = Vector2(-_prompt.size.x * 0.5, 18 * hud_s)

func _layout_menu() -> void:
	if _menu == null: return
	var vp := get_viewport().get_visible_rect().size
	ui_scale = menu_scale_for(vp, float(Settings.get_value("graphics", "ui_scale")), os_ui_scale())
	_menu.scale = Vector2(ui_scale, ui_scale)
	var sz: Vector2 = _menu.size * ui_scale
	if sz.y > vp.y * 0.96 and _menu.size.y > 1.0:                                # a tall page: shrink to fit
		ui_scale *= vp.y * 0.96 / sz.y; _menu.scale = Vector2(ui_scale, ui_scale); sz = _menu.size * ui_scale
	_menu.position = ((vp - sz) * 0.5).floor()

## the menu's on-screen rectangle (tests: harness/client/deskflat.sh)
func menu_rect() -> Rect2:
	return _menu.get_global_rect() if _menu else Rect2()

var _menu: Control
func set_menu(on: bool) -> void:
	if not on and _menu_layer.visible and _menu.wizard_on() and Settings.setup_due(): Settings.setup_paused()
	if not on and _menu.has_method("close_transient"): _menu.close_transient()      # an open dropdown / text field
	_menu_layer.visible = on
	if on: _layout_menu.call_deferred()
	_capture(not on)
	print("[flat] menu %s" % ("open" if on else "closed"))

## FIRST-LAUNCH SETUP (friends-1103, world._open_setup): the settings overlay with the setup wizard in it
func open_setup() -> void:
	set_menu(true)
	_menu.start_wizard(false)

## mouse look: `rel` px of mouse motion turn the view (a captured mouse; the setup wizard's "try it" pad, wizscale-1111)
func look_by(rel: Vector2) -> void:
	var sens: float = MOUSE_SENS * float(Settings.get_value("input", "mouse_sens"))
	var inv := -1.0 if Settings.get_value("input", "invert_y") else 1.0
	var y0 := _yaw; var p0 := _pitch
	_yaw -= rel.x * sens
	_pitch = clamp(_pitch - rel.y * sens * inv, -1.4, 1.4)
	_apply_look()
	var dg = _desk.gun_handler() if _desk else null                  # (deskguns8f, D4) the held gun lags behind the look (sway)
	if dg != null and desk_gun() != null: dg.look(rad_to_deg(_yaw - y0), rad_to_deg(_pitch - p0))

func _apply_look() -> void:
	rotation.y = _yaw
	if _cam:
		_cam.rotation.x = _pitch

func _physics_process(delta: float) -> void:
	if _desk: _desk.tick(delta); _desk.pose.tick(delta, _cam.global_transform, global_position.y)   # (deskcore8f, 8F)
	if _sliming:
		for sl in get_tree().get_nodes_in_group("slime"): sl.move_handle("desk", _cam.global_position - _cam.global_transform.basis.z * _slime_dist)
	if _sit != null:
		velocity = Vector3.ZERO
		return
	if _web and (_web.is_flying(0) or _web.is_flying(1)):                 # POWERS: strands in flight (stick on arrival if held)
		var pp := get_pose(); _web.step_shots(delta, [pp["left"].origin, pp["right"].origin], global_position + CHEST)
	_earth_ride_note()                                                   # (earthE5-1114) which rock carries me (the floor does the carrying)
	if _earth_rail_step(delta): return                                   # (earthE4-1114) an earth DASH rail drives me
	if _climb_step(delta): return
	if _leg_catch_step(delta): return                                    # LEDGES: a leg is stepping me up onto one
	if _web_step(delta): return                                          # POWERS: swinging on a web
	if _desk and _desk.move_step(delta): return                          # (deskfirewater8f, 8F) fire / water jets, skating (desk_bend → handler.move)
	if _fly_step(delta): return                                          # POWERS: flying
	if _swim_step(delta): return                                         # (water-1105) floating / swimming in the river
	if is_on_floor(): _coyote = 0.12
	else: _coyote -= delta
	if not is_on_floor():
		var ff = get_tree().get_first_node_in_group("force_fields")      # the Moon zone (physics pass 7): jump moon-high
		velocity.y -= (ff.gravity_at(global_position + Vector3(0, 0.9, 0), _gravity) if ff else _gravity) * delta
	if _jump_queued > 0.0:
		_jump_queued -= delta
		if _coyote > 0.0: velocity.y = JUMP * sqrt(size_s); _coyote = 0.0; _jump_queued = 0.0   # (×s as high)
	# crouch (C or Ctrl, held): eyes drop to ~1.15 m; the avatar crouches with them for everyone
	var crouch := _desk.held("crouch") if _desk else Keybinds.held("crouch")   # (mmb8f) MMB+Ctrl = earth Stomp, not a crouch
	_cam.position.y = move_toward(_cam.position.y, (1.15 if crouch else EYE_H) * size_s, delta * 4.0 * size_s)
	var dir := Vector3.ZERO
	if _menu_layer.visible:
		velocity.x = 0; velocity.z = 0
		move_and_slide()
		_hold_step(delta); _hold_step_left(delta)                        # keep holding while the menu's open
		return
	if Keybinds.held("forward"): dir -= transform.basis.z
	if Keybinds.held("back"): dir += transform.basis.z
	if Keybinds.held("left"): dir -= transform.basis.x
	if Keybinds.held("right"): dir += transform.basis.x
	_no_mouse_hint(delta, dir != Vector3.ZERO)
	dir.y = 0
	dir = dir.normalized()
	var gs := gait_speeds()
	var speed := gs.y if Keybinds.held("run") else gs.x         # (already the avatar's size: its own legs)
	var carried := (Props.carry_share_kg(_held) if _held and is_instance_valid(_held) and _held.get("jointed") != true else 0.0) + (Props.carry_share_kg(_held_l) if _held_l and is_instance_valid(_held_l) and _held_l.get("jointed") != true else 0.0)   # (carry-1105: shared ⇒ my share)
	if carried > 0.0: speed *= Strength.carry_slow(self, carried)
	if Net.powers and Net.powers.get("status") != null: speed *= Net.powers.status.my_mult()   # (6C water W4) slowed / FROZEN (status_fx)
	if crouch: speed *= 0.5
	speed *= swim.wade                                                   # (water-1105) wading: the water drags on my legs
	# accelerate / brake instead of instant start-stop (crossplay research #4)
	var want := Vector3(dir.x * speed, 0, dir.z * speed)
	# (street-1105, docket P3 — Zeke 11-04 22:43 "in the real world you would not be able to do that"): NO air steering —
	# in the air you keep the run-up's momentum (was 3 m/s² toward the keys); the legs catch a ledge instead (_leg_catch)
	var acc: float = (14.0 if want.length() > 0.1 else 18.0) if is_on_floor() else 0.0
	if is_on_floor():                                  # (10-27 spec §6) on ice the floor can only push your feet μ·g: you slide
		var fl: Object = null
		for i in get_slide_collision_count():
			var sc := get_slide_collision(i)
			if sc.get_normal().dot(Vector3.UP) > 0.7: fl = sc.get_collider(); break
		var ffg = get_tree().get_first_node_in_group("force_fields")      # (bug pass 3) grip = μ·g: the Moon zone's g too
		var g_here: float = ffg.gravity_at(global_position + Vector3(0, 0.9, 0), _gravity) if ffg else _gravity
		acc = minf(acc, Surfaces.walk_accel_cap(fl, g_here) if fl else acc)
		if fl: want = want.limit_length(Surfaces.walk_speed_cap(fl, g_here))   # short steps: the most you can WALK on ice / the Moon
	var hv := Vector3(velocity.x, 0, velocity.z).move_toward(want, acc * delta)
	if not is_on_floor() and Vector2(velocity.x, velocity.z).length() > speed + 0.5:   # flung (a web): keep the momentum, steer only
		hv = Vector3(velocity.x, 0, velocity.z)
		hv = (hv + dir * WebSling.AIR_ACCEL * 0.6 * delta).limit_length(hv.length())
	elif not is_on_floor() and air_strafe_on():                       # (deskctl-1111) AIR STRAFE (a setting): steer with the keys
		hv = air_strafe(Vector3(velocity.x, 0, velocity.z), dir, speed, delta)
	velocity.x = hv.x; velocity.z = hv.z
	_step_up(delta)
	if _leg_catch_begin(dir, delta): return
	var want_v := velocity                         # what I tried to do (move_and_slide trims the part a prop blocked)
	move_and_slide()
	_hold_step(delta)
	_hold_step_left(delta)
	# walking into loose objects shoves them: mass-aware + strength-capped (it used to give a flat ≤3 N·s ⇒ a cup
	# flew off at ~19 m/s — and since pass 3, a glass would SHATTER from being walked into)
	Strength.push_props(self, want_v, delta, self, [_held, _held_l])

## LEDGES (street-1105, docket P3): in the air my shins meet a ledge whose top a leg can reach (LegCatch.REACH × size_s above
## my feet) ⇒ the leg steps me up and on, keeping my momentum (the run-up's: my speed at take-off). Moving into it, or
## pressing W against a face I'm touching.
var leg_catch := {}                 ## the active catch (LegCatch.start) — {} = none
var leg_catches := 0                ## tests: how many catches so far
var _leg_run_up := Vector3.ZERO     ## my horizontal velocity the last tick I was on the floor
func _leg_catch_begin(wish: Vector3, delta: float) -> bool:
	if is_on_floor(): _leg_run_up = Vector3(velocity.x, 0, velocity.z)
	if is_on_floor() or velocity.y < -LegCatch.max_fall(size_s): return false
	var hv := Vector3(velocity.x, 0, velocity.z)
	var it: Array = LegCatch.intent(hv, wish, delta, size_s, _leg_run_up)
	if (it[0] as Vector3) == Vector3.ZERO: return false
	var c := LegCatch.find(self, it[0], it[1], size_s)
	if c.is_empty(): return false
	leg_catch = LegCatch.start(self, c, hv, size_s, _leg_run_up); leg_catches += 1
	print("[legcatch] desk rise %.2f m, on at %.2f m/s" % [float(c.rise), float(leg_catch.fwd)])
	return _leg_catch_step(delta)

func _leg_catch_step(delta: float) -> bool:
	if leg_catch.is_empty(): return false
	var v := LegCatch.step_velocity(self, leg_catch, delta)
	if v == Vector3.INF:
		leg_catch = {}; velocity.y = minf(velocity.y, 0.0)
		return false
	velocity = v
	move_and_slide()
	_hold_step(delta); _hold_step_left(delta)
	return true

## AUTO STEP-UP (batch3safety-1107, Zeke 11-06 23:08): every stair / small ledge I walk into, I go up — a step as high as MY
## avatar's legs take (StepUp: 0.45 × leg; was a fixed 0.30 m × size, which stuck on the station's 0.30 m risers)
func step_height() -> float:
	return StepUp.height(Gait.leg_of(own_body, float(Settings.get_value("profile", "height_m"))))
func _step_up(delta: float) -> void:
	if not is_on_floor(): return
	StepUp.step(self, Vector3(velocity.x, 0, velocity.z), step_height(), delta)

## Desktop players have no tracked hands — give them procedural ones held out in front,
## so multiplayer peers still see two hands move with the head.
## desktop hands: a fist around what I'm holding, relaxed otherwise
func curl() -> Vector4:
	var r := 0.9 if (_held and is_instance_valid(_held)) else 0.15
	return Vector4(0.15, 0.15, r, r)

## (earthE5-1114) riding a rock: it carries me by its own STEP each tick (EarthCasts.ride_step: its linear displacement, never its
## spin, nothing while it spins > 90°/s) — the sky-car / elevator pattern. The engine's floor carry is OFF for rock looks
## (BODY_BLOCK): city_skylanes strips it every tick anyway, and two carries would double. Leaving it, I keep its velocity.
var _ride_v := Vector3.ZERO
func _earth_ride_note() -> void:
	var pw = Net.get("powers")
	var ec = pw.get("earth") if pw else null
	if ec == null or (ec.rocks.is_empty() and ec.riding.is_empty()):
		_ride_v = Vector3.ZERO; return
	var dt := get_physics_process_delta_time()
	var was: bool = not ec.riding.is_empty()
	var step: Vector3 = ec.ride_step(self, dt)
	if not ec.riding.is_empty():
		platform_floor_layers &= ~int(ec.RIDE_STRIP)                  # (rq7a) EVERY rock-look layer: ride_step is the only carry
		if step != Vector3.ZERO: global_position += step
		_ride_v = step / maxf(dt, 1e-4)
	elif was:                                                            # stepped / jumped off: the rock's momentum is mine
		velocity += Vector3(_ride_v.x, maxf(_ride_v.y, 0.0), _ride_v.z); _ride_v = Vector3.ZERO

## (earthE4-1114) an earth Dash rail (EarthCasts.rail_velocity): level along the rail at its speed, my keys off, gravity + the
## floor stay mine. → true = it drove me this tick
func _earth_rail_step(delta: float) -> bool:
	var pw = Net.get("powers")
	var ec = pw.get("earth") if pw else null
	if ec == null or ec.rail.is_empty(): return false
	var rv = ec.rail_velocity(self, delta)
	if rv == null: return false
	velocity.x = rv.x; velocity.z = rv.z
	if not is_on_floor(): velocity.y -= _gravity * delta
	move_and_slide()
	_hold_step(delta); _hold_step_left(delta)                            # (what I hold rides along)
	return true

func get_pose() -> Dictionary:
	var head := _cam.global_transform
	# relaxed arms at the sides (yaw only — looking down doesn't swing them up); right hand goes to
	# whatever I'm holding
	var body := Transform3D(Basis(Vector3.UP, _yaw), head.origin)
	var B := body.basis
	# relaxed arms: fingers point down (−Z = down ⇒ z = up), palms face the thighs.
	# OpenXR grip_surface: X = palm normal for the LEFT hand, X = −palm normal for the RIGHT hand.
	# left palm faces +X (toward the body) ⇒ X = +B.x ; right palm faces −X ⇒ X = −(−B.x) = +B.x
	var lz := B.y; var lx := B.x; var rx := B.x
	var l := Transform3D(Basis(lx, lz.cross(lx), lz), body * (Vector3(-0.24, -0.78, 0.0) * size_s))
	var r := Transform3D(Basis(rx, lz.cross(rx), lz), body * (Vector3(0.24, -0.78, 0.0) * size_s))
	if _held and is_instance_valid(_held):
		var fz := B.z; var fx := B.x           # holding: fingers forward, palm inward (−X) ⇒ right-hand X = +B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), _held.global_position)
	elif _iris_hand != {}:                     # holding Iris's hand: my right hand is out on the crosshair (hers follows it)
		var fz := B.z; var fx := B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), head.origin - head.basis.z * float(_iris_hand["dist"]))
	elif _tug != null:                         # holding someone's antenna/tail: the hand is out on the crosshair
		var fz := B.z; var fx := B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), head.origin - head.basis.z * float(_tug["dist"]))
	elif _rock != null:                        # (rk7a) a hand on an earth rock: out on the crosshair (the server's spring pulls it)
		var fz := B.z; var fx := B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), head.origin - head.basis.z * float(_rock["dist"]))
	if _held_l and is_instance_valid(_held_l): # (deskguns8f, D4) the LEFT hand is where its held thing is (a drawn mag in it, a gun)
		var fz := B.z; var fx := B.x
		l = Transform3D(Basis(fx, fz.cross(fx), fz), _held_l.global_position)
	elif _hand_xf.has("left"): l = Transform3D(l.basis, (_hand_xf["left"] as Transform3D).origin)    # (D4) an empty hand sent somewhere (the hip)
	if not (_held and is_instance_valid(_held)) and _hand_xf.has("right"): r = Transform3D(r.basis, (_hand_xf["right"] as Transform3D).origin)
	if _web and _web.any():                    # a web in a hand: that arm reaches up the line (everyone sees it)
		for h in 2:
			if not _web.is_on(h): continue
			var sh: Vector3 = body * Vector3(-0.2 if h == 0 else 0.2, -0.25, 0.0)
			var to: Vector3 = (_web.anchor(h) as Vector3) - sh
			var fz: Vector3 = -to.normalized(); var fx: Vector3 = B.x - fz * B.x.dot(fz)
			var xf := Transform3D(Basis(fx.normalized(), fz.cross(fx.normalized()), fz), sh + to.normalized() * 0.62)
			if h == 0: l = xf
			else: r = xf
	if _desk and _desk.pose.playing():          # (deskcore8f, 8F) the desktop hands PLAY an earth / counter pose (desk_pose.gd)
		var dp: Dictionary = _desk.pose.hands(head, global_position.y, l, r)
		if not dp.is_empty(): l = dp.left; r = dp.right
	for k in test_hands:                       # (earthE3-1114 tests) an arm placed by a test: offset in my yaw frame
		var o: Vector3 = test_hands[k]
		var xf := Transform3D(B, body * o)
		if k == "left": l = xf
		elif k == "right": r = xf
	return {"head": head, "left": l, "right": r, "floor": global_position.y}
## ---------- (deskcore8f-1122, 8F) DESKTOP POWERS HOOKS — the logic lives in desk_bend.gd / desk_pose.gd (+ desk_fire / desk_water /
## desk_earth / desk_guns). These only tell desk_bend what this rig holds and let Q / E grab first (grab wins, the VR rule).
var _desk: DeskBend
## (int8f-1122) while an XR rig drives powers in this process (group "xr_rig": the offline VR-rig suites add one beside this
## default player) the desktop powers layer is INERT — its idle tick would clear the VR rig's jets/charges (same client state).
## A real client builds ONE of the two (world.gd). Guard: harness unit/desk_fire_unit XR1–XR4.
## (mmb8f) the POWER KEY is held (desk_bend tracks its events — every power incl. web reads it here)
func power_key_down() -> bool: return _desk.power_down if _desk else Keybinds.held("power_key")
func desk_power() -> String: return "" if get_tree() != null and get_tree().get_first_node_in_group("xr_rig") != null else Powers.mine()
func desk_hands_empty() -> bool:
	return not (_held and is_instance_valid(_held)) and not (_held_l and is_instance_valid(_held_l)) and _rock == null and _tug == null \
		and not _sliming and not _carrying_iris and _iris_hand.is_empty()
func desk_hand_gun(side: String) -> bool:        ## (Zeke Q5: per hand) a gun in THIS hand (left = _held_l, right = _held)
	return DeskBend.is_gun(_held_l if side == "left" else _held)
func desk_hand_empty(side: String) -> bool:      ## one hand: left = _held_l, right = everything else
	if side == "left": return not (_held_l and is_instance_valid(_held_l))
	return not (_held and is_instance_valid(_held)) and _rock == null and _tug == null and not _sliming and not _carrying_iris and _iris_hand.is_empty()
func desk_gun():
	if DeskBend.is_gun(_held): return _held
	if DeskBend.is_gun(_held_l): return _held_l
	return null
## ---------- (deskguns8f-1123, 8F D4) DESKTOP GUNS HOOKS — the logic lives in desk_guns.gd ----------
var _hand_xf := {}                             ## side → Transform3D: where desk_guns sends that hand (the hip, a gun's well) — the held thing
                                               ## follows it and the streamed hand pose shows it (the SERVER checks the hip from that pose)
func desk_gun_in(side: String):                ## the gun in THIS hand (or null)
	var p = _held_l if side == "left" else _held
	return p if DeskBend.is_gun(p) else null
func desk_held_in(side: String):               ## whatever THIS hand holds (or null)
	var p = _held_l if side == "left" else _held
	return p if p != null and is_instance_valid(p) else null
func desk_head() -> Transform3D: return _cam.global_transform
func desk_hand_target(side: String, xf) -> void:
	if xf is Transform3D: _hand_xf[side] = xf
	else: _hand_xf.erase(side)
## put THIS prop in THIS (free) hand — a drawn mag / cell / shell from the hip (Ammo.drawn); the same grab bookkeeping as Q / E
func desk_take(side: String, p) -> bool:
	if p == null or not is_instance_valid(p) or not (p is RigidBody3D) or desk_held_in(side) != null: return false
	var rb: RigidBody3D = p
	if side == "left":
		_held_l = rb; _grab_local_l = Vector3.ZERO; _hold_rot_l = (Basis(Vector3.UP, _yaw).inverse() * rb.global_basis).orthonormalized()
	else:
		_held = rb; _grab_local = Vector3.ZERO; _hold_rot = (Basis(Vector3.UP, _yaw).inverse() * rb.global_basis).orthonormalized()
	rb.set("desktop_held", true); rb.freeze = false
	_ignore_me(rb, true)
	Props.local_grabbed(rb, 0 if side == "left" else 1)          # (D4) THIS hand's index (0 left / 1 right — Props._my_hand_xf)
	return true
## where a held gun goes (desk_guns.hold_xf), or null (not a gun / no gun handler)
func _gun_hold_xf(p, left: bool):
	if not DeskBend.is_gun(p) or _desk == null: return null
	var dg = _desk.gun_handler()
	if dg == null: return null
	return dg.hold_xf(p, _cam.global_transform, desk_scoped and p == _held, left)
## (D4) RMB with a gun: aim down sights (every gun) — a scoped gun in the right hand also looks through its scope (7A picture)
var _ads := false
func desk_ads() -> bool: return _ads
func set_desk_ads(on: bool) -> void:
	if desk_gun() == null: on = false
	_ads = on
	var dg = _desk.gun_handler() if _desk else null
	if dg != null: dg.set_ads(on)
	if _scoped_gun() != null or desk_scoped: set_desk_scope(on)

## (mmb8f: desk_bend no longer calls this — with the power key held Q / E are power keys, without it they grab as always; kept for
## the test hooks) Q / E: grab what's in reach (true = grabbed). input/desk_earth_hold_range = earth
## prefers its Hold power over the rk7a hand grab on a rock.
func desk_grab(side: String) -> bool:
	if side == "left":
		var from := _cam.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 2.6, Layers.PROPS)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or not hit.collider.has_method("net_set") or hit.collider.get("fixed"): return false
		_grab_left(); return _held_l != null
	if _grab_looked_at() or _slime_looked_at() or _tug_looked_at() or _iris_hand_looked_at() or _carry_looked_at(): return true
	return not (Powers.mine() == "earth" and bool(Settings.get_value("input", "desk_earth_hold_range"))) and _rock_looked_at()
var test_hands := {}                           ## (earthE3-1114, mp/earth3mp) {"left"/"right": Vector3 from my head, x right, y up,
                                               ## z back} — that arm is streamed there (an earth Hold needs a hand held out)

# ---------- desktop grab: E picks up what you look at, E drops, left-click throws ----------
## The held object stays a real rigid body pulled toward a point in front of you, so it still
## collides (can't be pushed through walls) and heavy things lag behind like they should.
var _held: RigidBody3D = null
const MAX_THROW := 16.0          ## m/s — the same cap VR throws get (prop.gd)
var _hold_dist := 1.1
var _hold_rot := Basis()         ## held object's orientation relative to my view (R + mouse turns it)
var _charging := false
var _charge := 0.0
var _heavy_told := false
const HOLD_DIST := 1.1

## E on a SLIME: grab the bit you look at; it hangs 0.9 m ahead and follows your view (E again to let go)
var _sliming := false
func _slime_looked_at() -> bool:
	var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
	for sl in get_tree().get_nodes_in_group("slime"):
		var to: Vector3 = sl.centroid() - from
		if to.length() > 2.6 or to.normalized().dot(fwd) < 0.96: continue
		var at: Vector3 = from + fwd * to.length()
		if sl.grab("desk", sl.centroid() if sl.near(at, 0.12) else at) > 0:
			_sliming = true; _slime_dist = clamp(to.length(), 0.6, 1.4); return true
	return false
var _slime_dist := 0.9

## E on someone's ANTENNA / TAIL (avatars with spring chains — the Bee, 10-24) = hold it with the right hand: it
## follows the crosshair at the distance you grabbed it (mouse to pull it about), E again lets go and it springs back.
var _tug = null                  ## {target, chain, dist} while holding
func _tug_looked_at() -> bool:
	var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
	var best = null; var best_d := 0.09
	for id in Net._remotes:
		var b = Net._remotes[id].body
		if b == null or b.springs == null or not b.visible: continue
		for gp in b.springs.grab_points():
			var to: Vector3 = (gp[1] as Vector3) - from
			var along := to.dot(fwd)
			if along < 0.2 or along > 2.0: continue
			var off := (to - fwd * along).length()            # how far the crosshair ray passes from the point
			if off < best_d: best_d = off; best = [id, gp[0], along]
	if best == null: return false
	_tug = {"target": best[0], "chain": best[1], "dist": best[2]}
	Net.tug(best[0], best[1], 1, true)
	show_notice("Holding %s's %s — E to let go" % [Net._remotes[best[0]].display_name, "tail" if Net._remotes[best[0]].body.springs.chains[best[1]]["name"] == "tail" else "antenna"])
	return true

func _tug_release() -> void:
	if _tug == null: return
	Net.tug(_tug["target"], _tug["chain"], 1, false)
	_tug = null

## E on one of IRIS's hands = take her hand (a handshake — move your view to shake it; E again lets go). Your right hand
## goes out to hers (everyone sees it) and her hand follows it.
var _iris_hand := {}
func iris_carry_points() -> Array:              ## (10-31) a desktop carry: her bot holds her 1.1 m ahead of my head — so does my copy
	return [get_pose()["head"] * Vector3(0, 0, -1.1)] if _carrying_iris else []

func iris_hand_hold() -> Dictionary:           ## my copy of her held hand sits in my hand (no network lag)
	if _iris_hand == {}: return {}
	return {_iris_hand["side"]: get_pose()["right"] * Vector3(0, 0, -0.05)}

func _iris_hand_looked_at() -> bool:
	var ir = Net.iris_remote()
	if ir == null: return false
	var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
	var best := ""; var best_d := 0.08; var along_best := 0.0
	for k in (["L", "R", "U", "D"] if ir.iris else ["L", "R"]):          # (10-27 spec §1: all four of her plugs)
		var tp: Vector3 = (ir.iris._arms[k].tip as Node3D).global_position if ir.iris else ir._hands[0 if k == "L" else 1].global_position
		var to: Vector3 = tp - from
		var along := to.dot(fwd)
		if along < 0.2 or along > 2.2: continue
		var off := (to - fwd * along).length()
		if off < best_d: best_d = off; best = k; along_best = along
	if best == "": return false
	_iris_hand = {"side": best, "dist": clamp(along_best, 0.35, 0.8)}
	Net.iris_hand(true, 2, best)
	show_notice("Holding Iris's %s hand — look up/down to shake it, E to let go" % {"L": "left", "R": "right", "U": "top", "D": "bottom"}[best])
	return true

## E on IRIS's eye = ask to carry her (she decides). Held 1.1 m ahead like anything you carry.
var _carrying_iris := false
func _carry_looked_at() -> bool:
	var ir = Net.iris_remote()
	if ir == null: return false
	var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
	var to: Vector3 = ir._head.global_position - from
	if to.length() > 2.6 or to.normalized().dot(fwd) < 0.97: return false
	_carrying_iris = true; Net.carry_iris(true, 2); show_notice("Picking Iris up… (E to put her down, click to toss)")
	return true

func _grab_looked_at() -> bool:
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 2.6, Layers.PROPS)
	if _held_l and is_instance_valid(_held_l): q.exclude = [_held_l.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_method("net_set"): return false
	if hit.collider.get("fixed"):
		Build.select(hit.collider); show_notice("Selected %s (fixed — Z to unfix)" % hit.collider.prop_id); return true
	_held = hit.collider; _heavy_told = false; _hold_dist = clamp(from.distance_to(hit.position), 0.7, HOLD_DIST)
	_grab_local = _held.global_transform.affine_inverse() * hit.position      # where on it I took hold (hinged things pivot about it)
	_hold_rot = (Basis(Vector3.UP, _yaw).inverse() * _held.global_basis).orthonormalized()
	_held.set("desktop_held", true)
	_held.freeze = false
	_ignore_me(_held, true)
	Props.local_grabbed(_held)
	return true

## what I hold doesn't collide with ME (my capsule + my own avatar's body parts) — swinging a held thing through
## yourself used to shove you across the map (10-23 two-hands test)
func _my_rids() -> Array[RID]:
	var out: Array[RID] = [get_rid()]
	var ob = get("own_body")
	if ob and is_instance_valid(ob):
		for c in ob.find_children("*", "CollisionObject3D", true, false): out.append(c.get_rid())
	return out

## (deskguns8f-1123) a let-go prop collides with me again only once it no longer OVERLAPS my body: re-enabling the pair while a dropped
## gun's stock was still inside my capsule made the depenetration fling ME (mp/deskgunmp: 45 m after setting a Desert Eagle down from
## the hip; 4 m up off the heavy cannon). First look after 0.6 s (as before), then every 0.25 s while it overlaps, at most ~5 s.
## Guard: harness unit/desk_guns_unit D1.
var unignore_waits := 0                          ## (tests) re-checks that found the prop still inside me
var unignore_tries := 20                         ## (tests: 0 = the old fixed 0.6 s, to prove the guard fails without the fix)
func _unignore_when_clear(p: RigidBody3D, tries := -1, first := 0.6) -> void:
	if tries < 0: tries = unignore_tries
	get_tree().create_timer(first).timeout.connect(func():
		if not is_instance_valid(p) or not is_inside_tree(): return
		if tries > 0 and _overlaps_me(p): unignore_waits += 1; _unignore_when_clear(p, tries - 1, 0.25); return
		_ignore_me(p, false))
## does this prop's shape touch my body's capsule right now? (a shape query with my own collider)
func _overlaps_me(p: RigidBody3D) -> bool:
	if _col == null or _col.shape == null or not is_inside_tree(): return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _col.shape; q.transform = _col.global_transform; q.collision_mask = 0xFFFFFFFF; q.margin = 0.02
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 16):
		if hit.get("collider") == p: return true
	return false

func _ignore_me(p: RigidBody3D, on: bool) -> void:
	if not is_instance_valid(p): return
	if not on and (p == _held or p == _held_l): return                 # re-grabbed before the timer fired: keep ignoring me
	for rid in _my_rids():
		if on: PhysicsServer3D.body_add_collision_exception(p.get_rid(), rid)
		else: PhysicsServer3D.body_remove_collision_exception(p.get_rid(), rid)

## ---------- the LEFT hand: T grabs what you look at, T again sets it down (one hand's strength, no throw) ----------
var _held_l: RigidBody3D = null
var _hold_rot_l := Basis()
func _grab_left() -> void:
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 2.6, Layers.PROPS)
	if _held and is_instance_valid(_held): q.exclude = [_held.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_method("net_set") or hit.collider.get("fixed"): show_notice("Look at something you can pick up (T = left hand)"); return
	_held_l = hit.collider
	_grab_local_l = _held_l.global_transform.affine_inverse() * hit.position
	_hold_rot_l = (Basis(Vector3.UP, _yaw).inverse() * _held_l.global_basis).orthonormalized()
	_held_l.set("desktop_held", true); _held_l.freeze = false
	_ignore_me(_held_l, true)
	Props.local_grabbed(_held_l, 0)         # (deskguns8f-1123) the LEFT hand = 0: with the default 1 an online coop hold re-registered my RIGHT
	                                        # hand onto this prop and the server took it off what the right hand held (_force_drop) — guard desk_guns_unit K1

func _release_left() -> void:
	if not _held_l: return
	var p := _held_l; _held_l = null
	if is_instance_valid(p):
		p.set("desktop_held", false); Props.local_dropped(p)
		_unignore_when_clear(p)

func _hold_step_left(delta: float) -> void:
	if not _held_l: return
	if not is_instance_valid(_held_l): _held_l = null; return
	if _held_l.has_meta("force_drop"): _held_l.remove_meta("force_drop"); _release_left(); return   # (D4) a well took it out of my hand
	var b := _cam.global_transform.basis
	var target := _cam.global_position - b.z * 0.85 - b.x * 0.32 - b.y * 0.18     # held a bit to your left
	var gxf = _gun_hold_xf(_held_l, true)                           # (deskguns8f, D4) a gun in the LEFT hand: hip / aimed, mirrored
	if gxf is Transform3D: target = (gxf as Transform3D).origin
	elif _hand_xf.has("left"): target = (_hand_xf["left"] as Transform3D).origin     # (D4) carried to a gun's well / port (a reload)
	var jt: bool = _held_l.get("jointed") == true                     # a door / lever / seesaw (same as the right hand, #11)
	var grip: Vector3 = _held_l.global_transform * _grab_local_l if jt else _held_l.global_position
	var to := target - grip
	if to.length() > 2.5: _release_left(); return
	var max_speed: float = clamp(12.0 / sqrt(max(_held_l.mass, 0.1)), 0.6, 12.0)
	var lk: float = 1.0 if jt else Strength.lag_k(self, _held_l.mass, 1)          # (carry-1105) heavy = it trails your hand
	var want_v := velocity + (to * 14.0 * lk).limit_length(max_speed * lk)   # (9HF-30) + MY body's motion: what I carry walks WITH me (it trailed v/14 m — 0.3 m at a walk: a walking reload never reached the well)
	var v_now: Vector3 = _held_l.linear_velocity + _held_l.angular_velocity.cross(grip - _com_of(_held_l)) if jt else _held_l.linear_velocity
	var f: Vector3 = _held_l.mass * ((want_v - v_now) / max(delta, 0.001) * 0.5 + (Vector3(0, Strength.G, 0) if not jt else Vector3.ZERO)) * (0.35 if jt else 1.0)
	var f_l: Vector3 = f.limit_length(Strength.max_force(self, 1))
	if "_hold_dv" in _held_l: _held_l._hold_dv = f_l / maxf(_held_l.mass, 0.01) * delta   # (rp7a) Impacts subtracts MY hold push (as VR's prop._hold does)
	if jt: PhysSafe.force_at(_held_l, f_l, grip - _held_l.global_position, "player_flat.gd:_hold_step_left"); return
	PhysSafe.force(_held_l, f_l, "player_flat.gd:_hold_step_left")     # ONE hand's strength
	if _tired(_held_l, delta): _release_left(); return
	var want_b: Basis = Basis(Vector3.UP, _yaw) * _hold_rot_l
	if gxf is Transform3D: want_b = (gxf as Transform3D).basis
	elif _hand_xf.has("left"): want_b = (_hand_xf["left"] as Transform3D).basis.orthonormalized()
	var dq: Quaternion = (want_b * _held_l.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := dq.get_angle(); var ax := dq.get_axis()
	if ang > PI: ang -= TAU                            # (bp_rig_1116 #4) the short way round, like the right hand
	if ax.is_finite() and abs(ang) > 0.001: _held_l.angular_velocity = PhysSafe.vel((ax * ang * 10.0).limit_length(clamp(14.0 / sqrt(max(_held_l.mass, 0.1)), 1.0, 14.0)), "player_flat.gd:_hold_step_left")

## let go of THIS prop, whichever hand has it (a lost grab race / a reset button)
func release_prop(p) -> void:
	if p == _held: desktop_release(false)
	elif p == _held_l: _release_left()

func _hands_free() -> void:
	if _held: desktop_release(false)
	if _held_l: _release_left()

## (nanguard-1124, BONELAB "Unstick controllers") Settings ▸ Reset hands — the desktop twin of rig_xr.reset_hands: let go of both
## holds (no throw, nothing keeps a velocity from the hold) and any web. A desktop body has no physics hands to snap back.
func reset_hands() -> Dictionary:
	var was: Array = []
	for p in [_held, _held_l]: if p and is_instance_valid(p): was.append(p)
	_hands_free()
	if get("_web") and _web.any(): _web.release_all(Vector3.ZERO)
	for p in was:
		if is_instance_valid(p) and p is RigidBody3D and not p.freeze and p.get("desktop_held") != true:
			p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	show_notice("Hands reset" + (" — let go of %d thing%s" % [was.size(), "" if was.size() == 1 else "s"] if not was.is_empty() else ""))
	print("[hands] reset (desktop): dropped %d" % was.size())
	return {"dropped": was.size(), "snapped": 0}

## ── (7A, Zeke 22:33) DESKTOP SCOPE: holding a gun with a scope, RIGHT-CLICK = look through it — Settings ▸ Comfort ▸ "Scope on
## right-click (desktop)": toggle | hold. The gun's OWN scope picture (its SubViewport) fills a circle in the middle of the screen,
## and while scoped the gun is held ALONG THE VIEW (its bore = where I look), so the picture is where the shot goes. No eye maths
## on a flat screen. Set the gun down with E (grab) — right-click belongs to the scope on a scoped gun.
var desk_scoped := false
var _scope_layer: CanvasLayer = null
var _scope_rect: TextureRect = null
func _scoped_gun():
	if not _held or not is_instance_valid(_held): return null
	var lay = _held.get("L")
	return _held if lay is Dictionary and str((lay as Dictionary).get("optic", "")) == "scope" and _held.has_method("set_desk_scope") else null
func set_desk_scope(on: bool) -> void:
	var g = _scoped_gun()
	if g == null: on = false
	if on == desk_scoped and (not on or _scope_rect != null): return
	desk_scoped = on
	if g: g.set_desk_scope(on)
	if on:
		if _scope_layer == null:
			_scope_layer = CanvasLayer.new(); _scope_layer.name = "DeskScopeLayer"; _scope_layer.layer = 5; add_child(_scope_layer)
			_scope_rect = TextureRect.new(); _scope_rect.name = "DeskScope"
			_scope_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; _scope_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			_scope_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sm := ShaderMaterial.new(); sm.shader = Shader.new()
			sm.shader.code = DESK_SCOPE_SHADER
			_scope_rect.material = sm
			_scope_layer.add_child(_scope_rect)
		var vp = g.get("scope_vp")
		_scope_rect.texture = vp.get_texture() if vp else null
		var sz := get_viewport().get_visible_rect().size
		var d: float = minf(sz.x, sz.y) * 0.85
		_scope_rect.size = Vector2(d, d); _scope_rect.position = (sz - Vector2(d, d)) * 0.5
		_scope_layer.visible = true
	elif _scope_layer: _scope_layer.visible = false
## a round field with the reticle (the same crosshair + posts as scope_lens.gdshader) and a dark surround
const DESK_SCOPE_SHADER := """shader_type canvas_item;
void fragment() {
	vec2 c = UV - vec2(0.5);
	float r = length(c);
	vec3 col = texture(TEXTURE, UV).rgb;
	float lw = 0.002; float gap = 0.03;
	float cross = (abs(c.x) < lw && abs(c.y) > gap) || (abs(c.y) < lw && abs(c.x) > gap) ? 1.0 : 0.0;
	float post = (abs(c.x) < lw * 3.0 && c.y > 0.25) || (abs(c.y) < lw * 3.0 && abs(c.x) > 0.25) ? 1.0 : 0.0;
	col = mix(col, vec3(0.0), max(cross, post));
	col *= 1.0 - smoothstep(0.46, 0.5, r);
	COLOR = vec4(col, r > 0.5 ? 0.0 : 1.0);
}"""

func desktop_release(throw: bool) -> void:
	if not _held: return
	if desk_scoped: set_desk_scope(false)                            # (7A)
	var p := _held
	_held = null
	p.set("desktop_held", false)
	_unignore_when_clear(p)
	if throw:
		# release speed: a quick tap lobs, a full 0.6 s charge throws hard; light things don't fly off at 90 m/s
		# any more and nobody (desktop or VR) out-throws MAX_THROW (crossplay fairness)
		var spd: float = min(lerpf(3.0, 13.0, _charge) * Strength.factor(self) / sqrt(max(p.mass, 0.35)) * 0.8, MAX_THROW)
		p.linear_velocity = PhysSafe.vel(-_cam.global_transform.basis.z * spd + velocity * 0.5, "player_flat.gd:desktop_release")
		Impacts.forget(p.prop_id)                                   # (a throw isn't a hit — it shattered quick-thrown mugs)
	Props.local_dropped(p)
	if not throw and p.has_method("_maybe_wear"): p._maybe_wear()  # headphones let go at my head: I put them on

func _hold_step(delta: float) -> void:
	if not _held: return
	if not is_instance_valid(_held): _held = null; return
	if _held.has_meta("force_drop"): _held.remove_meta("force_drop"); desktop_release(false); return   # (D4) a well took it out of my hand
	var target := _cam.global_position - _cam.global_transform.basis.z * _hold_dist + (_cam.global_transform.basis.x * 0.3 if _held_l else Vector3.ZERO)
	var gxf = _gun_hold_xf(_held, false)                            # (deskguns8f, D4) a GUN: hip / aimed + sway (desk_guns.hold_xf)
	if gxf is Transform3D: target = (gxf as Transform3D).origin
	elif _hand_xf.has("right"): target = (_hand_xf["right"] as Transform3D).origin   # (D4) the hand carries it somewhere (a reload)
	var pot = _potion_of(_held)
	var drink_xf = null                                              # (7A W8) a held potion + "use" held: the flask goes to my MOUTH
	if pot != null and bool(pot.desk_drink) and not bool(pot.corked):
		drink_xf = pot.desktop_mouth_xf(_cam.global_transform); target = (drink_xf as Transform3D).origin
	var jt0: bool = _held.get("jointed") == true
	var grip: Vector3 = _held.global_transform * _grab_local if jt0 else _held.global_position
	var to := target - grip
	if to.length() > 2.5: desktop_release(false); return        # snagged on something: let go
	# Your arms are a force-limited spring (Strength): light things follow, heavy ones lag and sag,
	# past what you can lift they stay on the ground and you DRAG them. Desktop = both hands.
	var max_speed: float = clamp(12.0 / sqrt(max(_held.mass, 0.1)), 0.6, 12.0)   # heavy = slow
	var jt: bool = _held.get("jointed") == true                      # a door / lever / seesaw: swing it, don't lift it
	var lk: float = 1.0 if jt else Strength.lag_k(self, _held.mass, 2)            # (carry-1105) heavy = it trails your hand
	var want_v := velocity + (to * 14.0 * lk).limit_length(max_speed * lk)   # (9HF-30) + my body's motion (as the left hand)
	# damp with the GRIP's velocity on a hinge (the COM sits on the seesaw's hinge — it never moves; #4), at reduced gain
	var v_now: Vector3 = _held.linear_velocity + _held.angular_velocity.cross(grip - _com_of(_held)) if jt else _held.linear_velocity
	var f: Vector3 = _held.mass * ((want_v - v_now) / max(delta, 0.001) * 0.5 + (Vector3(0, Strength.G, 0) if not jt else Vector3.ZERO)) * (0.35 if jt else 1.0)
	var f_r: Vector3 = f.limit_length(Strength.max_force(self, 2))
	# (rp7a) the DESKTOP hold spring's own push is not a hit: without this, Impacts read a held flask swinging to the mouth
	# while touching its just-popped 6 g cork as dv 5.4 vs the cork (eff 60 / limit 2.9) and the glass shattered (mp/potion7a)
	if "_hold_dv" in _held: _held._hold_dv = f_r / maxf(_held.mass, 0.01) * delta
	if jt: PhysSafe.force_at(_held, f_r, grip - _held.global_position, "player_flat.gd:_hold_step"); return   # on a hinge: at the grip (#3)
	PhysSafe.force(_held, f_r, "player_flat.gd:_hold_step")
	if _tired(_held, delta): desktop_release(false); return
	# keep it turned the way I set it (relative to where I face); heavy things turn slower
	var want_b: Basis = Basis(Vector3.UP, _yaw) * _hold_rot
	if drink_xf != null: want_b = (drink_xf as Transform3D).basis.orthonormalized()   # (7A W8) drinking: tipped toward my face
	if desk_scoped: want_b = _cam.global_basis.orthonormalized()     # (7A) scoped: the bore = where I look (gun −Z = camera −Z) — RIGHT hand (int7a fix: the scope line had landed in _hold_step_left)
	if gxf is Transform3D: want_b = (gxf as Transform3D).basis      # (D4) the gun: the bore along the view, turned by the sway (scoped too)
	elif _hand_xf.has("right"): want_b = (_hand_xf["right"] as Transform3D).basis.orthonormalized()
	var dq: Quaternion = (want_b * _held.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := dq.get_angle(); var ax := dq.get_axis()
	if ang > PI: ang -= TAU
	if ax.is_finite() and abs(ang) > 0.001: _held.angular_velocity = PhysSafe.vel((ax * ang * 10.0).limit_length(clamp(14.0 / sqrt(max(_held.mass, 0.1)), 1.0, 14.0)), "player_flat.gd:_hold_step")
	else: _held.angular_velocity *= 0.85
	if _held.mass > Strength.capacity(self, 2) * 1.3 and not _heavy_told:
		_heavy_told = true; show_notice("%.0f kg — too heavy to lift. You can drag it." % _held.mass)

## (7A W8) the potion.gd child of a held relic flask, or null
func _potion_of(p) -> Node:
	if p == null or not is_instance_valid(p) or not (p as Node).has_meta("potion"): return null
	return (p as Node).get_node_or_null("Potion")

## (carry-1105) ENDURANCE: what this hold carries (its weight minus what the floor holds up) goes on my budget; spent ⇒ true (drop it)
func _tired(p: RigidBody3D, delta: float) -> bool:
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
	if not Impacts.reporting(p): Impacts.set_reporting(p, true); p.max_contacts_reported = maxi(p.max_contacts_reported, 8)
	if Strength.exert(self, Strength.carried_kg(p, st, delta), delta) > 0.0: return false
	show_notice("your arms gave out — %.0f kg is too much to hold any longer. Rest a moment." % p.mass)
	return true

# ---------- my own avatar (seen in mirrors; its fitted physique also blocks props) ----------
var own_body: Node3D
func _rebuild_own_body() -> void:
	if own_body: own_body.queue_free(); own_body = null
	var aid := str(Settings.get_value("profile", "avatar"))
	if aid == "": _apply_size(); return
	own_body = Node3D.new(); own_body.set_script(load("res://scripts/avatar_body.gd"))
	own_body.top_level = true; own_body.is_self = true
	add_child(own_body)
	own_body.arm_scale = float(Settings.get_value("profile", "arm_scale"))   # the same arms everyone else sees (10-30 parity)
	own_body.real_size = not bool(Settings.get_value("profile", "match_height"))
	if not own_body.setup(aid, float(Settings.get_value("profile", "height_m"))):
		own_body.queue_free(); own_body = null
	_apply_size()
	if own_body and own_body.size_note != "": show_notice.call_deferred(own_body.size_note)
	if has_node("/root/Net"): Net.send_look()           # (avatarscale-1105) others see my body at the size I see it

## ---------- MY SIZE (avatarscale-1105, docket A7 — the method: avatar_body.gd § TRACKING SCALE) ----------
## Desktop has no tracking to scale: my EYES go where the avatar's are (EYE_H × size_s = its own standing eye height) and the
## rest follows the same ratio — capsule height + radius, jump height (take-off ×√s), step-up, crouch, sitting,
## the hands' rest pose, the climb reach. size_s = 1 (EYE_H 1.70, as before) with "Match my height" or no avatar.
var size_s := 1.0
var _col: CollisionShape3D
func _apply_size() -> void:
	var s := 1.0
	if own_body and own_body.ready_ok and own_body.real_size: s = clampf(own_body.eye_height() / EYE_H, 0.25, 4.0)
	size_s = s
	if _col and _col.shape is CapsuleShape3D:
		var cap: CapsuleShape3D = _col.shape
		cap.radius = 0.3 * s; cap.height = 1.7 * s; _col.position = Vector3(0, 0.85 * s, 0)
	if _cam and _sit == null: _cam.position.y = EYE_H * s

func _drive_own_body(delta: float) -> void:
	if not own_body or not own_body.ready_ok: return
	var p := get_pose()
	# desktop eyes sit at EYE_H; drive the avatar as if the camera were the headset
	own_body.seat = _sit; own_body.seat_floor = _sit_floor
	own_body.talk_level = Voice.level()
	own_body.curl = curl()
	own_body.hold = ["", _held.hold_pose(self) if _held and is_instance_valid(_held) and _held.has_method("hold_pose") else ""]   # (holdposes-1114)
	own_body.drive(p["head"], p["left"], p["right"], global_position.y, delta)
	own_body.feed_ground(is_on_floor() or _climbing or _sit != null, delta)        # airborne ⇒ wings flutter (the Bee)
	_rock_tick(delta)                      # (rk7a)
	if _tug != null:                       # the server confirms a grab a moment later; it can also end it (they left / too far)
		_tug["t"] = float(_tug.get("t", 0.0)) + delta
		if Net.my_tug(1) != null: _tug["seen"] = true
		elif _tug.get("seen", false) or _tug["t"] > 2.0 or not Net._remotes.has(_tug["target"]): _tug = null

## (rk7a, list 7A) EARTH ROCKS for desktop players (crossplay parity with rig_xr._try_earth_rock): E on a rock under the
## crosshair (≤ an arm, Net.arm_reach — 9HF-10) puts my right hand out on it; the grab is sent once my streamed pose has the hand there (0.15 s — the
## server checks the hand is ON the rock), then the server's force-limited spring pulls the rock toward my hand (heavy: you
## drag it). E again lets go.
var _rock = null                          ## {rid, dist, off (rock-local grab point), t, sent}
func _rock_looked_at() -> bool:
	var ec = Net.powers.earth if Net.powers else null
	if ec == null: return false
	var from := _cam.global_position
	var arm: float = Net.arm_reach(Props.my_id())                       # (9HF-10) a real arm, as the server allows (earth_casts._pose_of)
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * arm, ec.ROCK_HANDS | ec.ROCK)
	q.exclude = _my_rids()
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit.collider is Node) or not (hit.collider as Node).has_meta("earth_rid"): return false
	var n: Node3D = hit.collider
	_rock = {"rid": int(n.get_meta("earth_rid")), "dist": clampf(from.distance_to(hit.position), 0.7, arm),
		"off": n.global_transform.affine_inverse() * hit.position, "t": 0.0, "sent": false}
	return true

func _rock_tick(delta: float) -> void:
	if _rock == null: return
	var ec = Net.powers.earth if Net.powers else null
	if ec == null or not ec.rocks.has(int(_rock["rid"])): _rock = null; return      # it sank / broke
	_rock["t"] = float(_rock["t"]) + delta
	if not bool(_rock["sent"]) and float(_rock["t"]) >= 0.15:
		_rock["sent"] = true
		var nd = ec.rock_node(int(_rock["rid"]))
		var at: Vector3 = (nd as Node3D).global_transform * (_rock["off"] as Vector3) if nd != null else Vector3.INF
		if nd == null or ec.grab_at_palm(1, at) < 0: _rock = null; show_notice("Can't get a grip on that rock")

func _rock_release() -> void:
	var ec = Net.powers.earth if Net.powers else null
	if ec != null and _rock != null and bool(_rock["sent"]): ec.let_go(1, int(_rock["rid"]))
	_rock = null

## Desktop "laser": click what's under the crosshair (menu panels on the UI layer), up to 4 m.
func _click_pointable() -> void:
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 4.0, Layers.UI)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider.has_method("point_press"): hit.collider.point_press()

## ---------- live building (build.gd) ----------
## pen tip: ON the surface under the crosshair (so you can paint a canvas/wall), else 1 m out in the air
func _pen_point() -> Vector3:
	var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * 3.0, Layers.WORLD | Layers.PROPS)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty(): return hit.position + hit.normal * (Build.pen_width * 0.5 + 0.002)
	return from + fwd * 1.0

const _MAKE_KEYS := {"make_box": "box", "make_plank": "plank", "make_beam": "beam", "make_panel": "panel", "make_cylinder": "cylinder", "make_ball": "ball"}
## (deskctl-1111) by ACTION now (Keybinds.action_of(the event)), not by key — every one of these is rebindable
func _build_key(k: String) -> void:
	if _MAKE_KEYS.has(k):
		var f := -_cam.global_transform.basis.z; f.y = 0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
		Build.spawn(_MAKE_KEYS[k], Transform3D(Basis(Vector3.UP, _yaw), _cam.global_position + f * 0.8 + Vector3(0, -0.25, 0)))
		show_notice("Made a %s (%s to grab it)" % [_MAKE_KEYS[k], Keybinds.key1("grab_right")]); return
	if k == "sit" or (k == "jump" and _sit != null and Motos.riding == null):   # (moto9-1123: on a bike Space is the rear brake)
		toggle_sit(); return
	if k == "pen":
		Build.pen = not Build.pen; show_notice("Pen %s — hold click to draw" % ("ON" if Build.pen else "off")); return
	var id := Build.selected_id()
	if id == "":
		if k in ["build_fix", "build_glue", "build_copy", "build_delete", "build_smaller", "build_bigger"]: show_notice("Nothing selected — grab a piece (%s) first" % Keybinds.key1("grab_right"))
		return
	match k:
		"build_fix":
			var fx: bool = not Build.pieces.get(id, {}).get("fixed", false)
			if _held and _held == Build.selected: desktop_release(false)
			Build.op("edit", {"id": id, "fixed": fx}); show_notice("Fixed in place" if fx else "Unfixed")
		"build_glue":
			var b := Build.nearest_to_selected()
			if b == "": show_notice("Nothing close enough to glue to")
			else:
				if _held: desktop_release(false)
				Build.op("glue", {"a": id, "b": b}); show_notice("Glued %s to %s" % [b, id])
		"build_copy": Build.op("copy", {"id": id}); show_notice("Copied (%s)" % Keybinds.key1("build_copy"))   # (friends-1103) was C — C/Ctrl is crouch
		"build_delete":
			if _held: desktop_release(false)
			Build.op("delete", {"id": id}); show_notice("Deleted")
		"build_bigger": Build.op("edit", {"id": id, "scale": Vector3.ONE * 1.25})
		"build_smaller": Build.op("edit", {"id": id, "scale": Vector3.ONE * 0.8})

## ---------- sitting (seats.gd) ----------
var _sit = null
var _sit_floor := 0.0
var _sit_layer := 0
func toggle_sit() -> void:
	if Motos.riding != null: Motos.request_dismount(); return          # (moto9-1123) X on a bike = get off (E too: Interact.ride_exit)
	# (int9a-1123, interact9's TODO step 3) getting ON a bike is E now (moto.gd interact()), not X: X = sit only
	if _sit != null:
		var up := Seats.stand_point(_sit, _sit_floor)
		_sit = null; collision_layer = _sit_layer
		Teleport.move(self, up, "stand", self)                                   # (telesafe-1106) THE teleport
		Net.send_sit(false, Transform3D()); show_notice("Stood up"); return
	_hands_free()
	var seat = Seats.find(get_world_3d().direct_space_state, _cam.global_position, -_cam.global_transform.basis.z, global_position.y, [get_rid()])
	if seat == null:
		show_notice("Look at something to sit on (25–90 cm high), then Q"); return
	_sit = seat; _sit_floor = global_position.y; _sit_layer = collision_layer; collision_layer = 0
	var face: Vector3 = -seat.basis.z
	_yaw = atan2(-face.x, -face.z); _pitch = 0.0; _apply_look()
	Teleport.move(self, Vector3(seat.origin.x, seat.origin.y + (0.8 - EYE_H) * size_s, seat.origin.z) + seat.basis.z * 0.06, "sit", self)   # (telesafe-1106)
	Net.send_sit(true, seat); show_notice("Sitting — Q or Space to stand")

## ---------- desktop climbing (VR climbs with real grip on the holds) ----------
## Face a wall with climbing holds within arm's reach: Space / W climb up, S down, A/D across,
## let go = Shift. Over the top you pull yourself up onto the ledge. Needs your hands free.
var _climbing := false
var _climb_hint := false
func _holds_in_reach() -> int:
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.85
	q.shape = sp; q.transform = Transform3D(Basis(), global_position + Vector3(0, 1.25 * size_s, 0) - transform.basis.z * 0.3)
	q.collision_mask = Layers.CLIMBABLE
	return get_world_3d().direct_space_state.intersect_shape(q, 8).size()

var _mantle := 0.0
func _climb_step(delta: float) -> bool:
	if _mantle > 0.0:                         # hauling myself up and over the top edge
		_mantle -= delta
		velocity = Vector3(0, 2.2 if _mantle > 0.3 else 0.4, 0) - transform.basis.z * (0.6 if _mantle > 0.3 else 2.0)
		move_and_slide(); return true
	if _held or _held_l or _menu_layer.visible: _climbing = false; return false
	var up_key := Keybinds.held("jump") or Keybinds.held("forward")
	var near := _holds_in_reach()
	var cling: bool = near == 0 and Powers.mine() == "web" and _facing_wall()     # POWERS: web = cling to ANY wall (Spider-Man)
	if cling: near = 1
	if not _climbing:
		if near > 0 and not _climb_hint and not cling: _climb_hint = true; show_notice("Climbing wall — Space / W to climb, Shift to let go")
		if cling and not Keybinds.held("jump"): return false      # (a wall cling starts with Space, not just walking into it)
		if near > 0 and up_key and not is_on_floor() or (near > 0 and up_key and _facing_wall()): _climbing = true
		else: return false
	if Keybinds.held("run"): _climbing = false; return false            # let go
	if near == 0:
		_climbing = false
		if up_key: _mantle = 0.75                                                         # over the top: pull up onto the ledge
		return false
	var v := Vector3.ZERO
	if up_key: v.y += 1.3
	if Keybinds.held("back"): v.y -= 1.3
	if Keybinds.held("left"): v -= transform.basis.x * 0.8
	if Keybinds.held("right"): v += transform.basis.x * 0.8
	v -= transform.basis.z * 0.4                                                          # keep in against the wall
	velocity = v
	move_and_slide()
	if is_on_floor() and Keybinds.held("back"): _climbing = false
	return true

func _facing_wall() -> bool:
	var from := global_position + Vector3(0, 1.0, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from - transform.basis.z * 0.9, Layers.WORLD)
	q.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## a body's centre of mass in the world (custom for built/hinged props) — the lever arm for its grip velocity
static func _com_of(b: RigidBody3D) -> Vector3:
	return b.global_position + b.global_basis * (b.center_of_mass if b.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM else Vector3.ZERO)

## ---------- POWERS: WEB SLINGING (web_sling.gd; Zeke 10-25) ----------
## Settings ▸ Powers ▸ Web slinging. Hold RIGHT mouse = a web from the right hand toward the crosshair (aim assist finds
## the nearest good anchor if you just miss), LEFT mouse = the left hand's web (when your hand is empty and you're not
## clicking a panel). Let go of the button = let go of that web (momentum + a little fling). Shift or wheel-up = reel in,
## wheel-down = out, Space = let go of both. WASD steers / pumps the swing.
const WebSling := preload("res://scripts/web_sling.gd")
const CHEST := Vector3(0, 1.2, 0)          ## the swing point (the rope pulls you here)
var _web: WebSling
var _web_was_on := false
var _powers: Node

func _web_setup() -> void:
	_web = WebSling.new(); _web.name = "WebSling"; _web.rig = self; add_child(_web)
	_web.exclude = [get_rid()]
	_web.attached.connect(func(h, at): Powers.web_event(h, true, at, _web.anchor_body(h)))
	_web.detached.connect(func(h): Powers.web_event(h, false, Vector3.ZERO))
	_web.fired.connect(func(h, from, to, _w): Powers.web_fire(h, from, to))
	_web.player_kg = Strength.body_kg(self)
	_web.released.connect(func(_h, info): Powers.strands.add_loose(info))          # let go = it HANGS for 10 s (spec §4)
	_web.landed_loose.connect(func(_h, info): Powers.strands.add_loose(info))

var Powers: Node:
	get:
		if _powers == null: _powers = Net.powers
		return _powers

func _web_input(e: InputEvent) -> bool:
	if _web == null or Powers.mine() != "web" or _sit != null: return false
	if e is InputEventKey and Keybinds.is_event("run", e) and not e.echo and _web.any() and not _climbing:
		if e.pressed: _yanking = true; _yank_charge = 0.0                  # PULL: hold Shift to wind up…
		elif _yanking:                                                    # …let go to yank (longer = harder)
			_yanking = false
			for h in 2: if _web.is_on(h): velocity = _web.yank(h, _yank_charge, global_position + CHEST, velocity)
		return true
	# (mmb8f-1122, Zeke: "web ball → MMB + click") the web ball is the POWER KEY + its key (Left click); its release still fires
	# the ball when the power key was let go first
	if _ev("web_ball", e) and _captured and not _held and (power_key_down() or (not e.pressed and _mmb_t > 0.0)):
		if e.pressed: _mmb_t = Time.get_ticks_msec() / 1000.0; _mmb_cycled = false
		elif not _mmb_cycled: web_ball()                                   # a click = a ball of the selected size
		else: show_notice("Web ball size: " + ["normal", "large", "extra-large"][ball_size])   # held = it only SELECTS
		return true
	if e is InputEventKey and e.pressed and not e.echo and Keybinds.is_event("web_ball_kind", e):
		ball_mat = "elastic" if ball_mat == "sticky" else "sticky"; show_notice("Web balls: " + ball_mat); return true
	if (e is InputEventMouseButton or e is InputEventKey) and _captured and not e.is_echo():
		var b: int = e.button_index if e is InputEventMouseButton else -1
		if Keybinds.is_event("set_down", e) and not _held:
			if e.pressed: web_shoot(1)
			else: web_release(1)
			return true
		if Keybinds.is_event("use", e) and not _held and not Build.pen and not _carrying_iris:
			if e.pressed:
				if _ui_under_crosshair(): return false                     # a panel: click it as usual
				web_shoot(0)
			else: web_release(0)
			return _web.any() or not e.pressed
		if e.pressed and _web.any() and not _held and b in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			for h in 2: if _web.is_on(h): _web.webs[h]["len"] = clamp(_web.rope_len(h) + (-1.0 if b == MOUSE_BUTTON_WHEEL_UP else 1.0), WebSling.MIN_LEN, WebSling.RANGE)
			return true
	if e is InputEventKey and e.pressed and not e.echo and Keybinds.is_event("jump", e) and _web.any():
		velocity = _web.release_all(velocity); return true
	return false

func _ui_under_crosshair() -> bool:
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 4.0, Layers.UI)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.collider.has_method("point_press")

## shoot hand's web where the crosshair points (or along `dir`, for tests). The strand flies out and sticks if the
## button is still down when it lands (instant = stick now: tests). → the predicted anchor dict ({} = it will miss)
func web_shoot(hand: int, dir := Vector3.ZERO, instant := false) -> Dictionary:
	if Powers.mine() != "web": return {}
	var d: Vector3 = dir if dir != Vector3.ZERO else -_cam.global_transform.basis.z
	var hit: Dictionary
	if instant: hit = _web.shoot(hand, get_world_3d().direct_space_state, _cam.global_position, d, global_position + CHEST)
	else: hit = _web.fire(hand, get_world_3d().direct_space_state, get_pose()["left" if hand == 0 else "right"].origin, d, global_position + CHEST, velocity)
	if hit.is_empty(): show_notice("Nothing to stick to that way")
	return hit

func web_release(hand: int) -> void:
	_web.hold(hand, false)
	if _web.is_on(hand): velocity = _web.release(hand, velocity)

## a web BALL where the crosshair points (glues things together / to the world for ~2 min — web_glue.gd)
func web_ball(dir := Vector3.ZERO) -> void:
	if Powers.mine() != "web": return
	var d: Vector3 = dir if dir != Vector3.ZERO else -_cam.global_transform.basis.z
	var g = Net.powers.glue
	g.fire_ball(_cam.global_position + d * 0.4, d, velocity, self, ball_size, ball_mat)      # (on the crosshair line: balls fly straight)
var ball_size := 0                        ## desktop web balls: size 0/1/2 (normal/large/XL) — middle mouse held = cycle (release = select)
var ball_mat := "sticky"                  ## "sticky" | "elastic" — B toggles (while you have the web power)
const YANK_FULL_S := 0.6                  ## desktop: Shift held this long = the hardest pull
var _mmb_t := 0.0
var _mmb_cycled := false
var _mmb_steps := 0
var _yanking := false
var _yank_charge := 0.0

## one physics step on a web: gravity + rope + steering; returns false when no web is on (normal walking)
func _web_step(delta: float) -> bool:
	if _web == null: return false
	if Powers.mine() != "web" and _web.any(): velocity = _web.release_all(velocity)
	if not _web.any(): return false
	if _fly and _fly.flying: _fly.flying = false          # (flystack-1110) web + flight: a web that sticks mid-flight takes over (swing out of flight)
	var dir := Vector3.ZERO
	if not _menu_layer.visible:
		if Keybinds.held("forward"): dir -= transform.basis.z
		if Keybinds.held("back"): dir += transform.basis.z
		if Keybinds.held("left"): dir -= transform.basis.x
		if Keybinds.held("right"): dir += transform.basis.x
	dir.y = 0
	_web.pull_mode = str(Settings.get_value("comfort", "web_mode")) == "pull"
	var reel := 0.0                           # (Shift is the PULL now; the wheel reels)
	for h in 2: _web.set_reel(h, reel if web_reel_override == null else float(web_reel_override))
	var ff = get_tree().get_first_node_in_group("force_fields")
	var g := Vector3(0, -(ff.gravity_at(global_position + Vector3(0, 0.9, 0), _gravity) if ff else _gravity), 0)
	velocity = _web.step(global_position + CHEST, velocity, delta, g, dir.normalized(), is_on_floor())
	var v0 := velocity
	move_and_slide()
	velocity = WebSling.hull_slide(self, v0, velocity)              # (vehfix-1105) a flying car's hull: slide relative to it
	_hold_step(delta); _hold_step_left(delta)
	return true
var web_reel_override = null              ## tests: a fixed reel rate (−1…1) instead of the Shift key

## ---------- POWERS: FLIGHT (flight.gd; Demigod-style) ----------
## Settings ▸ Powers ▸ Flight. Jump, then press Space again in the air = take off. Flying: WASD = where you LOOK (pitch
## included), Space = up, C/Ctrl = down, Shift = fast; let go of everything = hover. Double-tap Space = stop flying (fall);
## coming down onto the ground lands you.
const FlightPower := preload("res://scripts/flight.gd")
var _fly = FlightPower.new()

## SWIMMING (water-1105, docket W9 — swim.gd): neck-deep in the river I float, WASD swims along where I look (look down +
## W dives), Space up / C or Ctrl down, the current carries me; touching a bottom I can stand on, I walk again.
const Swim := preload("res://scripts/swim.gd")
var swim = Swim.new()
var swim_input_override = null           ## tests: {"dir": Vector3 (world, ≤ 1), "up": float}
func _swim_step(delta: float) -> bool:
	if not swim.update(global_position, _cam.global_position.y, is_on_floor()): return false
	var b := _cam.global_transform.basis
	var dir := Vector3.ZERO; var up := 0.0
	if swim_input_override != null:
		dir = swim_input_override.get("dir", Vector3.ZERO); up = float(swim_input_override.get("up", 0.0))
	elif not _menu_layer.visible:
		if Keybinds.held("forward"): dir -= b.z
		if Keybinds.held("back"): dir += b.z
		if Keybinds.held("left"): dir -= b.x
		if Keybinds.held("right"): dir += b.x
		if Keybinds.held("jump"): up += 1.0
		if (_desk.held("crouch") if _desk else Keybinds.held("crouch")): up -= 1.0
		if Keybinds.held("run"): dir *= 1.4
	_jump_queued = 0.0
	_cam.position.y = move_toward(_cam.position.y, EYE_H, delta * 4.0)
	swim.speed_k = Swim.my_speed_k(self)                                 # (8B DK-D8-37) water users swim 2×, strong ones faster
	velocity = swim.step(velocity, _cam.global_position.y, dir.limit_length(1.4), up, Vector3.ZERO, delta)
	var want_v := velocity
	move_and_slide()
	_hold_step(delta); _hold_step_left(delta)
	Strength.push_props(self, want_v, delta, self, [_held, _held_l])
	return true
var fly_input_override = null             ## tests: {"dir": Vector3 (world, unit-ish), "up": -1…1, "boost": bool}

func _fly_input(e: InputEvent) -> bool:
	if not Powers.flies_mine() or _sit != null or _climbing: return false     # (flystack-1110) flight = an ADD-ON, with any main power
	if e is InputEventKey and e.pressed and not e.echo and Keybinds.is_event("jump", e):
		return _fly.tap(Time.get_ticks_msec() / 1000.0, is_on_floor())     # (not a toggle ⇒ the normal jump happens)
	return false

## ---------- AIR STRAFE (deskctl-1111, DK-72 — Bee 11-11: "strafe in the air") ----------
## Source / Quake air acceleration: in the air the keys add speed ALONG the wish direction only up to AIR_WISH_CAP — so
## A / D drift you sideways ≤ 1 m/s and turning the mouse while holding A / D curves the jump — and the horizontal speed
## never grows past max(what you had, your ground speed for this gait) ⇒ no bunny-hop / strafe-jump speed gain (plausibility:
## nothing a VR player can't do by walking). Sources: Quake/QW pm_airaccelerate (wishspd capped at 30 u), CS sv_airaccelerate 12.
## OFF by default: Zeke 11-04 22:43 took air steering OUT ("in the real world you would not be able to do that",
## street-1105 P3) — Settings ▸ Controls ▸ "Air strafe" turns it on for whoever wants it.
const AIR_WISH_CAP := 1.0        ## m/s along the wish direction (Source 30 u ≈ 0.76 m/s; a touch more for our short jumps)
const AIR_ACCEL := 12.0          ## × ground speed per second (sv_airaccelerate 12)
static func air_strafe(hv: Vector3, wish: Vector3, ground_speed: float, delta: float) -> Vector3:
	if wish.length() < 0.01: return hv
	var wd := Vector3(wish.x, 0, wish.z).normalized()
	var add := AIR_WISH_CAP - hv.dot(wd)
	if add <= 0.0: return hv
	var out := hv + wd * minf(AIR_ACCEL * ground_speed * delta, add)
	return out.limit_length(maxf(hv.length(), ground_speed))

func air_strafe_on() -> bool:
	return bool(Settings.get_value("input", "air_strafe"))

func _fly_step(delta: float) -> bool:
	if not Powers.flies_mine(): _fly.flying = false; return false
	if not _fly.flying: return false
	var b := _cam.global_transform.basis
	var dir := Vector3.ZERO; var up := 0.0; var boost := false
	if fly_input_override != null:
		dir = fly_input_override.get("dir", Vector3.ZERO); up = float(fly_input_override.get("up", 0.0)); boost = bool(fly_input_override.get("boost", false))
	elif not _menu_layer.visible:
		if Keybinds.held("forward"): dir -= b.z
		if Keybinds.held("back"): dir += b.z
		if Keybinds.held("left"): dir -= b.x
		if Keybinds.held("right"): dir += b.x
		if Keybinds.held("jump"): up += 1.0
		if (_desk.held("crouch") if _desk else Keybinds.held("crouch")): up -= 1.0
		boost = Keybinds.held("run")
	var spd: float = FlightPower.BOOST if boost else FlightPower.SPEED
	var want := (dir.normalized() * spd if dir.length() > 0.01 else Vector3.ZERO) + Vector3(0, up * FlightPower.SPEED * 0.8, 0)
	velocity = _fly.step(velocity, want, delta)
	move_and_slide()
	_fly.check_land(is_on_floor(), velocity)
	_hold_step(delta); _hold_step_left(delta)
	return true
