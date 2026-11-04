extends CharacterBody3D
## Shares the player interface with rig_xr.gd: rig_kind, display_name, get_pose(), action_pressed.
## Flatscreen player — mouse+keyboard walk-around for Parsec testing before VR.
## WASD move, mouse look (or the arrow keys), Shift run, Space jump, Esc / Tab menu (frees the mouse), F free / catch the mouse.
## Built in code so no InputMap setup is needed (reads raw keys).

const WALK := 3.2
const RUN := 4.5          # crossplay: VR walks 3 m/s — desktop sprint no longer doubles it
const JUMP := 4.8
const MOUSE_SENS := 0.0024   # × Settings input/mouse_sens
const EYE_H := 1.70
## the key line at the top of the screen (the full sheet: setup_controls.gd "desktop" — unit/setup_unit C5/C7)
const HUD_KEYS := "WASD move · Mouse or ← → ↑ ↓ look · Shift run · Space jump · C crouch · Q sit · E grab (right hand) · T grab (left hand) · V push-to-talk · F5 3rd person\nEsc or Tab: menu (frees the mouse) · F: free / catch the mouse · Build: 1-6, P pen"

signal action_pressed(action: String)
var rig_kind := "desktop"
var display_name := "Zeke"
var hud_note := ""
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
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new(); cap.height = 1.7; cap.radius = 0.3
	col.shape = cap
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
	lbl.text = HUD_KEYS
	if hud_note != "":
		lbl.text += "\n" + hud_note
	lbl.position = Vector2(16, 12); lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.set_anchors_preset(Control.PRESET_TOP_WIDE); lbl.offset_left = 16; lbl.offset_right = -16; lbl.offset_top = 12
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	var ci := CanvasLayer.new(); ci.name = "HudLayer"; ci.add_child(lbl); add_child(ci)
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
	display_name = Settings.get_value("profile", "name")
	Settings.changed.connect(_on_setting)
	Net.notice.connect(show_notice)
	_rebuild_own_body()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k in ["avatar", "height_m", "arm_scale"]: _rebuild_own_body())
	_web_setup()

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
		if not (n.begins_with("dd_") or n.begins_with("ck_") or n in ["Close", "RunSetup"] or (n.begins_with("item") and c.get_parent() is GridContainer)): continue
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
	if _web_input(e): return                                             # POWERS: web slinging (mouse buttons, wheel, Space)
	if _fly_input(e): return                                             # POWERS: flight (double-tap Space)
	if e is InputEventMouseButton and e.pressed and _held and e.button_index == MOUSE_BUTTON_RIGHT:
		desktop_release(false); return                                   # right-click: set it down
	if e is InputEventMouseButton and e.pressed and _held and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_hold_dist = clamp(_hold_dist + (0.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1), 0.5, 2.0); return
	if e is InputEventMouseMotion and _captured and _held and Input.is_key_pressed(KEY_R):
		_hold_rot = (Basis(Vector3.UP, e.relative.x * 0.01) * Basis(Vector3.RIGHT, e.relative.y * 0.01) * _hold_rot).orthonormalized()
		return                                                           # R + mouse: turn what you hold (not your view)
	if e is InputEventMouseMotion and _captured:
		var sens: float = MOUSE_SENS * float(Settings.get_value("input", "mouse_sens"))
		var inv := -1.0 if Settings.get_value("input", "invert_y") else 1.0
		_yaw -= e.relative.x * sens
		_pitch = clamp(_pitch - e.relative.y * sens * inv, -1.4, 1.4)
		_apply_look()
	elif e is InputEventMouseButton and e.pressed and not _captured:
		_capture(true)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and Build.pen and not _held:
		if e.pressed: Build.pen_down(); Build.pen_move(_pen_point())
		else: Build.pen_up()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed and _carrying_iris:
		_carrying_iris = false                              # click while carrying her = a toss
		Net.carry_iris(false, 2, -_cam.global_transform.basis.z * 6.0 * Strength.factor(self) + velocity * 0.5)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and _held and _held.has_method("desktop_draw_start"):
		if e.pressed: _held.desktop_draw_start()                 # holding a BOW: hold to draw, release to shoot where you look
		else: _held.desktop_fire(_cam.global_position, -_cam.global_transform.basis.z)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and _held and _held.has_method("use"):
		if e.pressed: _held.use()                              # holding a TOOL (the laser gun): click = its trigger
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and _held:
		if e.pressed: _charging = true; _charge = 0.0          # hold to throw harder
		elif _charging: _charging = false; desktop_release(true)
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _captured:
		_click_pointable()
	elif e is InputEventKey and e.pressed:
		if e.keycode in [KEY_LEFT, KEY_RIGHT] and not e.echo and str(Settings.get_value("input", "key_turn")) == "snap":
			_yaw += deg_to_rad(float(Settings.get_value("input", "key_snap_angle"))) * (1.0 if e.keycode == KEY_LEFT else -1.0)
			_apply_look()
		elif e.keycode == KEY_F:
			_capture(not _captured)
		elif e.keycode == KEY_T and not e.echo:                  # LEFT hand (Zeke 10-23: "one in each hand")
			if _held_l: _release_left()
			else: _grab_left()
		elif e.keycode == KEY_E and not e.echo:
			if _carrying_iris: _carrying_iris = false; Net.carry_iris(false, 2)
			elif _iris_hand != {}: Net.iris_hand(false, 2, _iris_hand["side"]); _iris_hand = {}
			elif _held: desktop_release(false)
			elif _sliming: _sliming = false; for sl in get_tree().get_nodes_in_group("slime"): sl.release("desk")
			elif _tug != null: _tug_release()
			elif not _grab_looked_at() and not _slime_looked_at() and not _tug_looked_at() and not _iris_hand_looked_at() and not _carry_looked_at(): _press_looked_at()
		elif e.keycode == KEY_V:
			Voice.set_ptt(true); ptt_down = true
		elif e.keycode == KEY_F5 and not e.echo:
			_toggle_third()
		elif e.keycode == KEY_F3 and not e.echo:
			PhysDebug.toggle()                       # physics debug overlay (owners, velocities, holds, joints)
		elif e.keycode == KEY_SPACE and not e.echo and _sit == null and not _climbing:
			_jump_queued = 0.15                      # jump on PRESS, with a short grace window
		elif not e.echo: _build_key(e.keycode)
	elif e is InputEventKey and not e.pressed and e.keycode == KEY_V:
		Voice.set_ptt(false); ptt_down = false

## Desktop stand-in for a hand: press the pressable you're looking at, if it's within reach.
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
		_notice.position = Vector2(16, 60)
		var l := CanvasLayer.new(); l.add_child(_notice); add_child(l)
	_notice.text = t; _notice.visible = true; _notice_t = secs

var _trace_t := 0.0
func _process(delta: float) -> void:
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
	if _mmb_t > 0.0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) and Powers.mine() == "web":    # hold = cycle the ball size
		var held_s: float = Time.get_ticks_msec() / 1000.0 - _mmb_t
		var steps := int(held_s / float(_web.T.size_cycle_s))
		if steps > 0 and steps != _mmb_steps: _mmb_steps = steps; _mmb_cycled = true; ball_size = (ball_size + 1) % 3; show_notice("size: " + ["normal", "large", "extra-large"][ball_size])
	elif _mmb_t > 0.0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE): _mmb_t = 0.0; _mmb_steps = 0
	if _prompt: _update_prompt(delta)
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
		txt = "click: throw (hold = harder) · right-click: set down · scroll: nearer/further · R+mouse: turn" + ("  · Z: fix" if str(_held.get("prop_id")).begins_with("b") else "")
	elif _sit != null: txt = "Q / Space: stand up"
	elif _web and _web.any(): txt = ("PULL… %d %%  (let go of Shift to fling)" % int(_yank_charge * 100.0)) if _yanking else "let go of the mouse: let go · hold Shift + let go: PULL (longer = harder) · wheel: reel · Space: let go of both"
	elif _fly and _fly.flying: txt = "WASD fly where you look · Space up · C down · Shift fast · double-tap Space: stop flying"
	elif _climbing: txt = "Space/W up · S down · Shift let go"
	else:
		var from := _cam.global_position; var fwd := -_cam.global_transform.basis.z
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * 2.6, Layers.PROPS | Layers.UI | Layers.WORLD | Layers.CLIMBABLE)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var c = hit.collider
			if c.has_method("point_press"): txt = "click: press"
			elif c.has_method("net_set"):
				var kg: float = c.mass
				if c.get("fixed"): txt = "E: select (fixed)"
				elif kg > Strength.capacity(self, 2) * 1.3 and c.get("jointed") != true: txt = "E: drag  (%.0f kg — too heavy to lift)" % kg
				else: txt = "E: grab  (%s)" % (("%.0f g" % (kg * 1000.0)) if kg < 1.0 else ("%.1f kg" % kg))
			elif c is CollisionObject3D and (c.collision_layer & Layers.CLIMBABLE) != 0 and hit.position.distance_to(from) < 1.4: txt = "Space: climb"
			elif Seats.find(space, from, fwd, global_position.y, [get_rid()]) != null: txt = "Q: sit"
		if txt == "" and _web and Powers.mine() == "web":
			var an := _web.find_anchor(space, from, fwd, global_position + CHEST)
			if not an.is_empty(): txt = "hold right / left click: web" + ("  (assist)" if an.assisted else "") + " · middle click: web ball"
		if txt == "":
			for btn in get_tree().get_nodes_in_group("pressable"):
				var to: Vector3 = btn.global_position - from
				if to.length() < 2.3 and fwd.angle_to(to) < deg_to_rad(18.0): txt = "E: press"; break
	_prompt.text = txt
	_dot.color = Color(1, 0.85, 0.4, 0.95) if txt != "" else Color(1, 1, 1, 0.6)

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
	_yanking = false; _yank_charge = 0.0
	_jump_queued = 0.0; _mmb_t = 0.0; _mmb_steps = 0
	if Build.drawing: Build.pen_up()
	if _web: for h in 2: if _web.is_on(h) or _web.is_flying(h): web_release(h)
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
	var turn := float(Input.is_key_pressed(KEY_LEFT)) - float(Input.is_key_pressed(KEY_RIGHT))
	var tilt := float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))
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
static func menu_scale_for(vp: Vector2, user: float) -> float:
	var fit := minf(vp.x * 0.9 / MENU_BASE.x, vp.y * 0.9 / MENU_BASE.y)          # never past the window
	var want := minf(vp.x * 0.6 / MENU_BASE.x, vp.y * 0.72 / MENU_BASE.y)        # comfortable: ~¾ of the height
	return clampf(minf(maxf(want, 1.0) * user, fit), 0.5, 4.0)

func _apply_ui_scale() -> void:
	var vp := get_viewport().get_visible_rect().size
	ui_scale = menu_scale_for(vp, float(Settings.get_value("graphics", "ui_scale")))
	_layout_menu()
	var hud_s := clampf(vp.y / 900.0, 1.0, 2.5) * float(Settings.get_value("graphics", "ui_scale"))   # the key line + prompt + notices
	_hud_s = hud_s
	for l in [get_node_or_null("HudLayer/KeysHint"), _prompt, _notice]:
		if l: l.add_theme_font_size_override("font_size", int(round((22.0 if l == _notice else 16.0) * hud_s)))
	if _prompt: _prompt.size = Vector2(640, 40) * hud_s; _prompt.position = Vector2(-_prompt.size.x * 0.5, 18 * hud_s)

func _layout_menu() -> void:
	if _menu == null: return
	var vp := get_viewport().get_visible_rect().size
	ui_scale = menu_scale_for(vp, float(Settings.get_value("graphics", "ui_scale")))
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

func _apply_look() -> void:
	rotation.y = _yaw
	if _cam:
		_cam.rotation.x = _pitch

func _physics_process(delta: float) -> void:
	if _sliming:
		for sl in get_tree().get_nodes_in_group("slime"): sl.move_handle("desk", _cam.global_position - _cam.global_transform.basis.z * _slime_dist)
	if _sit != null:
		velocity = Vector3.ZERO
		return
	if _web and (_web.is_flying(0) or _web.is_flying(1)):                 # POWERS: strands in flight (stick on arrival if held)
		var pp := get_pose(); _web.step_shots(delta, [pp["left"].origin, pp["right"].origin], global_position + CHEST)
	if _climb_step(delta): return
	if _web_step(delta): return                                          # POWERS: swinging on a web
	if _fly_step(delta): return                                          # POWERS: flying
	if is_on_floor(): _coyote = 0.12
	else: _coyote -= delta
	if not is_on_floor():
		var ff = get_tree().get_first_node_in_group("force_fields")      # the Moon zone (physics pass 7): jump moon-high
		velocity.y -= (ff.gravity_at(global_position + Vector3(0, 0.9, 0), _gravity) if ff else _gravity) * delta
	if _jump_queued > 0.0:
		_jump_queued -= delta
		if _coyote > 0.0: velocity.y = JUMP; _coyote = 0.0; _jump_queued = 0.0
	# crouch (C or Ctrl, held): eyes drop to ~1.15 m; the avatar crouches with them for everyone
	var crouch := Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL)
	_cam.position.y = move_toward(_cam.position.y, 1.15 if crouch else EYE_H, delta * 4.0)
	var dir := Vector3.ZERO
	if _menu_layer.visible:
		velocity.x = 0; velocity.z = 0
		move_and_slide()
		_hold_step(delta); _hold_step_left(delta)                        # keep holding while the menu's open
		return
	if Input.is_key_pressed(KEY_W): dir -= transform.basis.z
	if Input.is_key_pressed(KEY_S): dir += transform.basis.z
	if Input.is_key_pressed(KEY_A): dir -= transform.basis.x
	if Input.is_key_pressed(KEY_D): dir += transform.basis.x
	_no_mouse_hint(delta, dir != Vector3.ZERO)
	dir.y = 0
	dir = dir.normalized()
	var speed := RUN if (Input.is_key_pressed(KEY_SHIFT)) else WALK
	var carried := (_held.mass if _held and is_instance_valid(_held) and _held.get("jointed") != true else 0.0) + (_held_l.mass if _held_l and is_instance_valid(_held_l) and _held_l.get("jointed") != true else 0.0)
	if carried > 0.0: speed *= Strength.carry_slow(self, carried)
	if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL): speed *= 0.5
	# accelerate / brake instead of instant start-stop (crossplay research #4)
	var want := Vector3(dir.x * speed, 0, dir.z * speed)
	var acc: float = (14.0 if want.length() > 0.1 else 18.0) if is_on_floor() else 3.0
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
	velocity.x = hv.x; velocity.z = hv.z
	_step_up(delta)
	var want_v := velocity                         # what I tried to do (move_and_slide trims the part a prop blocked)
	move_and_slide()
	_hold_step(delta)
	_hold_step_left(delta)
	# walking into loose objects shoves them: mass-aware + strength-capped (it used to give a flat ≤3 N·s ⇒ a cup
	# flew off at ~19 m/s — and since pass 3, a glass would SHATTER from being walked into)
	Strength.push_props(self, want_v, delta, self, [_held, _held_l])

## Climb small ledges (≤ 30 cm) instead of being stopped dead by them.
const STEP_H := 0.3
func _step_up(delta: float) -> void:
	var horiz := Vector3(velocity.x, 0, velocity.z) * delta
	if not is_on_floor() or horiz.length() < 0.0001: return
	if not test_move(global_transform, horiz): return                 # nothing in the way
	if test_move(global_transform, Vector3(0, STEP_H, 0)): return     # no headroom
	var up := global_transform.translated(Vector3(0, STEP_H, 0))
	if test_move(up, horiz): return                                    # a wall, not a ledge
	global_position.y += STEP_H                                        # gravity settles us onto it

## Desktop players have no tracked hands — give them procedural ones held out in front,
## so multiplayer peers still see two hands move with the head.
## desktop hands: a fist around what I'm holding, relaxed otherwise
func curl() -> Vector4:
	var r := 0.9 if (_held and is_instance_valid(_held)) else 0.15
	return Vector4(0.15, 0.15, r, r)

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
	var l := Transform3D(Basis(lx, lz.cross(lx), lz), body * Vector3(-0.24, -0.78, 0.0))
	var r := Transform3D(Basis(rx, lz.cross(rx), lz), body * Vector3(0.24, -0.78, 0.0))
	if _held and is_instance_valid(_held):
		var fz := B.z; var fx := B.x           # holding: fingers forward, palm inward (−X) ⇒ right-hand X = +B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), _held.global_position)
	elif _iris_hand != {}:                     # holding Iris's hand: my right hand is out on the crosshair (hers follows it)
		var fz := B.z; var fx := B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), head.origin - head.basis.z * float(_iris_hand["dist"]))
	elif _tug != null:                         # holding someone's antenna/tail: the hand is out on the crosshair
		var fz := B.z; var fx := B.x
		r = Transform3D(Basis(fx, fz.cross(fx), fz), head.origin - head.basis.z * float(_tug["dist"]))
	if _web and _web.any():                    # a web in a hand: that arm reaches up the line (everyone sees it)
		for h in 2:
			if not _web.is_on(h): continue
			var sh: Vector3 = body * Vector3(-0.2 if h == 0 else 0.2, -0.25, 0.0)
			var to: Vector3 = (_web.anchor(h) as Vector3) - sh
			var fz: Vector3 = -to.normalized(); var fx: Vector3 = B.x - fz * B.x.dot(fz)
			var xf := Transform3D(Basis(fx.normalized(), fz.cross(fx.normalized()), fz), sh + to.normalized() * 0.62)
			if h == 0: l = xf
			else: r = xf
	return {"head": head, "left": l, "right": r, "floor": global_position.y}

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
	Props.local_grabbed(_held_l)

func _release_left() -> void:
	if not _held_l: return
	var p := _held_l; _held_l = null
	if is_instance_valid(p):
		p.set("desktop_held", false); Props.local_dropped(p)
		get_tree().create_timer(0.6).timeout.connect(func(): _ignore_me(p, false))

func _hold_step_left(delta: float) -> void:
	if not _held_l: return
	if not is_instance_valid(_held_l): _held_l = null; return
	var b := _cam.global_transform.basis
	var target := _cam.global_position - b.z * 0.85 - b.x * 0.32 - b.y * 0.18     # held a bit to your left
	var jt: bool = _held_l.get("jointed") == true                     # a door / lever / seesaw (same as the right hand, #11)
	var grip: Vector3 = _held_l.global_transform * _grab_local_l if jt else _held_l.global_position
	var to := target - grip
	if to.length() > 2.5: _release_left(); return
	var max_speed: float = clamp(12.0 / sqrt(max(_held_l.mass, 0.1)), 0.6, 12.0)
	var want_v := (to * 14.0).limit_length(max_speed)
	var v_now: Vector3 = _held_l.linear_velocity + _held_l.angular_velocity.cross(grip - _com_of(_held_l)) if jt else _held_l.linear_velocity
	var f: Vector3 = _held_l.mass * ((want_v - v_now) / max(delta, 0.001) * 0.5 + (Vector3(0, Strength.G, 0) if not jt else Vector3.ZERO)) * (0.35 if jt else 1.0)
	if jt: _held_l.apply_force(f.limit_length(Strength.max_force(self, 1)), grip - _held_l.global_position); return
	_held_l.apply_central_force(f.limit_length(Strength.max_force(self, 1)))     # ONE hand's strength
	var want_b: Basis = Basis(Vector3.UP, _yaw) * _hold_rot_l
	var dq: Quaternion = (want_b * _held_l.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := dq.get_angle(); var ax := dq.get_axis()
	if ax.is_finite() and abs(ang) > 0.001: _held_l.angular_velocity = (ax * ang * 10.0).limit_length(clamp(14.0 / sqrt(max(_held_l.mass, 0.1)), 1.0, 14.0))

## let go of THIS prop, whichever hand has it (a lost grab race / a reset button)
func release_prop(p) -> void:
	if p == _held: desktop_release(false)
	elif p == _held_l: _release_left()

func _hands_free() -> void:
	if _held: desktop_release(false)
	if _held_l: _release_left()

func desktop_release(throw: bool) -> void:
	if not _held: return
	var p := _held
	_held = null
	p.set("desktop_held", false)
	get_tree().create_timer(0.6).timeout.connect(func(): _ignore_me(p, false))
	if throw:
		# release speed: a quick tap lobs, a full 0.6 s charge throws hard; light things don't fly off at 90 m/s
		# any more and nobody (desktop or VR) out-throws MAX_THROW (crossplay fairness)
		var spd: float = min(lerpf(3.0, 13.0, _charge) * Strength.factor(self) / sqrt(max(p.mass, 0.35)) * 0.8, MAX_THROW)
		p.linear_velocity = -_cam.global_transform.basis.z * spd + velocity * 0.5
		Impacts.forget(p.prop_id)                                   # (a throw isn't a hit — it shattered quick-thrown mugs)
	Props.local_dropped(p)
	if not throw and p.has_method("_maybe_wear"): p._maybe_wear()  # headphones let go at my head: I put them on

func _hold_step(delta: float) -> void:
	if not _held: return
	if not is_instance_valid(_held): _held = null; return
	var target := _cam.global_position - _cam.global_transform.basis.z * _hold_dist + (_cam.global_transform.basis.x * 0.3 if _held_l else Vector3.ZERO)
	var jt0: bool = _held.get("jointed") == true
	var grip: Vector3 = _held.global_transform * _grab_local if jt0 else _held.global_position
	var to := target - grip
	if to.length() > 2.5: desktop_release(false); return        # snagged on something: let go
	# Your arms are a force-limited spring (Strength): light things follow, heavy ones lag and sag,
	# past what you can lift they stay on the ground and you DRAG them. Desktop = both hands.
	var max_speed: float = clamp(12.0 / sqrt(max(_held.mass, 0.1)), 0.6, 12.0)   # heavy = slow
	var want_v := (to * 14.0).limit_length(max_speed)
	var jt: bool = _held.get("jointed") == true                      # a door / lever / seesaw: swing it, don't lift it
	# damp with the GRIP's velocity on a hinge (the COM sits on the seesaw's hinge — it never moves; #4), at reduced gain
	var v_now: Vector3 = _held.linear_velocity + _held.angular_velocity.cross(grip - _com_of(_held)) if jt else _held.linear_velocity
	var f: Vector3 = _held.mass * ((want_v - v_now) / max(delta, 0.001) * 0.5 + (Vector3(0, Strength.G, 0) if not jt else Vector3.ZERO)) * (0.35 if jt else 1.0)
	if jt: _held.apply_force(f.limit_length(Strength.max_force(self, 2)), grip - _held.global_position); return   # on a hinge: at the grip (#3)
	_held.apply_central_force(f.limit_length(Strength.max_force(self, 2)))
	# keep it turned the way I set it (relative to where I face); heavy things turn slower
	var want_b: Basis = Basis(Vector3.UP, _yaw) * _hold_rot
	var dq: Quaternion = (want_b * _held.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := dq.get_angle(); var ax := dq.get_axis()
	if ang > PI: ang -= TAU
	if ax.is_finite() and abs(ang) > 0.001: _held.angular_velocity = (ax * ang * 10.0).limit_length(clamp(14.0 / sqrt(max(_held.mass, 0.1)), 1.0, 14.0))
	else: _held.angular_velocity *= 0.85
	if _held.mass > Strength.capacity(self, 2) * 1.3 and not _heavy_told:
		_heavy_told = true; show_notice("%.0f kg — too heavy to lift. You can drag it." % _held.mass)

# ---------- my own avatar (seen in mirrors; its fitted physique also blocks props) ----------
var own_body: Node3D
func _rebuild_own_body() -> void:
	if own_body: own_body.queue_free(); own_body = null
	var aid := str(Settings.get_value("profile", "avatar"))
	if aid == "": return
	own_body = Node3D.new(); own_body.set_script(load("res://scripts/avatar_body.gd"))
	own_body.top_level = true; own_body.is_self = true
	add_child(own_body)
	own_body.arm_scale = float(Settings.get_value("profile", "arm_scale"))   # the same arms everyone else sees (10-30 parity)
	if not own_body.setup(aid, float(Settings.get_value("profile", "height_m"))):
		own_body.queue_free(); own_body = null

func _drive_own_body(delta: float) -> void:
	if not own_body or not own_body.ready_ok: return
	var p := get_pose()
	# desktop eyes sit at EYE_H; drive the avatar as if the camera were the headset
	own_body.seat = _sit; own_body.seat_floor = _sit_floor
	own_body.talk_level = Voice.level()
	own_body.curl = curl()
	own_body.drive(p["head"], p["left"], p["right"], global_position.y, delta)
	own_body.feed_ground(is_on_floor() or _climbing or _sit != null, delta)        # airborne ⇒ wings flutter (the Bee)
	if _tug != null:                       # the server confirms a grab a moment later; it can also end it (they left / too far)
		_tug["t"] = float(_tug.get("t", 0.0)) + delta
		if Net.my_tug(1) != null: _tug["seen"] = true
		elif _tug.get("seen", false) or _tug["t"] > 2.0 or not Net._remotes.has(_tug["target"]): _tug = null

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

const _MAKE_KEYS := {KEY_1: "box", KEY_2: "plank", KEY_3: "beam", KEY_4: "panel", KEY_5: "cylinder", KEY_6: "ball"}
func _build_key(k: int) -> void:
	if _MAKE_KEYS.has(k):
		var f := -_cam.global_transform.basis.z; f.y = 0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
		Build.spawn(_MAKE_KEYS[k], Transform3D(Basis(Vector3.UP, _yaw), _cam.global_position + f * 0.8 + Vector3(0, -0.25, 0)))
		show_notice("Made a %s (E to grab it)" % _MAKE_KEYS[k]); return
	if k == KEY_Q or (k == KEY_SPACE and _sit != null):
		toggle_sit(); return
	if k == KEY_P:
		Build.pen = not Build.pen; show_notice("Pen %s — hold click to draw" % ("ON" if Build.pen else "off")); return
	var id := Build.selected_id()
	if id == "":
		if k in [KEY_Z, KEY_G, KEY_N, KEY_X, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]: show_notice("Nothing selected — grab a piece (E) first")
		return
	match k:
		KEY_Z:
			var fx: bool = not Build.pieces.get(id, {}).get("fixed", false)
			if _held and _held == Build.selected: desktop_release(false)
			Build.op("edit", {"id": id, "fixed": fx}); show_notice("Fixed in place" if fx else "Unfixed")
		KEY_G:
			var b := Build.nearest_to_selected()
			if b == "": show_notice("Nothing close enough to glue to")
			else:
				if _held: desktop_release(false)
				Build.op("glue", {"a": id, "b": b}); show_notice("Glued %s to %s" % [b, id])
		KEY_N: Build.op("copy", {"id": id}); show_notice("Copied (N)")   # (friends-1103) was C — C/Ctrl is crouch
		KEY_X:
			if _held: desktop_release(false)
			Build.op("delete", {"id": id}); show_notice("Deleted")
		KEY_BRACKETRIGHT: Build.op("edit", {"id": id, "scale": Vector3.ONE * 1.25})
		KEY_BRACKETLEFT: Build.op("edit", {"id": id, "scale": Vector3.ONE * 0.8})

## ---------- sitting (seats.gd) ----------
var _sit = null
var _sit_floor := 0.0
var _sit_layer := 0
func toggle_sit() -> void:
	if _sit != null:
		var up := Seats.stand_point(_sit, _sit_floor)
		_sit = null; collision_layer = _sit_layer
		global_position = up
		Net.send_sit(false, Transform3D()); show_notice("Stood up"); return
	_hands_free()
	var seat = Seats.find(get_world_3d().direct_space_state, _cam.global_position, -_cam.global_transform.basis.z, global_position.y, [get_rid()])
	if seat == null:
		show_notice("Look at something to sit on (25–90 cm high), then Q"); return
	_sit = seat; _sit_floor = global_position.y; _sit_layer = collision_layer; collision_layer = 0
	var face: Vector3 = -seat.basis.z
	_yaw = atan2(-face.x, -face.z); _pitch = 0.0; _apply_look()
	global_position = Vector3(seat.origin.x, seat.origin.y + 0.8 - EYE_H, seat.origin.z) + seat.basis.z * 0.06
	Net.send_sit(true, seat); show_notice("Sitting — Q or Space to stand")

## ---------- desktop climbing (VR climbs with real grip on the holds) ----------
## Face a wall with climbing holds within arm's reach: Space / W climb up, S down, A/D across,
## let go = Shift. Over the top you pull yourself up onto the ledge. Needs your hands free.
var _climbing := false
var _climb_hint := false
func _holds_in_reach() -> int:
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.85
	q.shape = sp; q.transform = Transform3D(Basis(), global_position + Vector3(0, 1.25, 0) - transform.basis.z * 0.3)
	q.collision_mask = Layers.CLIMBABLE
	return get_world_3d().direct_space_state.intersect_shape(q, 8).size()

var _mantle := 0.0
func _climb_step(delta: float) -> bool:
	if _mantle > 0.0:                         # hauling myself up and over the top edge
		_mantle -= delta
		velocity = Vector3(0, 2.2 if _mantle > 0.3 else 0.4, 0) - transform.basis.z * (0.6 if _mantle > 0.3 else 2.0)
		move_and_slide(); return true
	if _held or _held_l or _menu_layer.visible: _climbing = false; return false
	var up_key := Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W)
	var near := _holds_in_reach()
	var cling: bool = near == 0 and Powers.mine() == "web" and _facing_wall()     # POWERS: web = cling to ANY wall (Spider-Man)
	if cling: near = 1
	if not _climbing:
		if near > 0 and not _climb_hint and not cling: _climb_hint = true; show_notice("Climbing wall — Space / W to climb, Shift to let go")
		if cling and not Input.is_key_pressed(KEY_SPACE): return false      # (a wall cling starts with Space, not just walking into it)
		if near > 0 and up_key and not is_on_floor() or (near > 0 and up_key and _facing_wall()): _climbing = true
		else: return false
	if Input.is_key_pressed(KEY_SHIFT): _climbing = false; return false            # let go
	if near == 0:
		_climbing = false
		if up_key: _mantle = 0.75                                                         # over the top: pull up onto the ledge
		return false
	var v := Vector3.ZERO
	if up_key: v.y += 1.3
	if Input.is_key_pressed(KEY_S): v.y -= 1.3
	if Input.is_key_pressed(KEY_A): v -= transform.basis.x * 0.8
	if Input.is_key_pressed(KEY_D): v += transform.basis.x * 0.8
	v -= transform.basis.z * 0.4                                                          # keep in against the wall
	velocity = v
	move_and_slide()
	if is_on_floor() and Input.is_key_pressed(KEY_S): _climbing = false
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
	if e is InputEventKey and e.keycode == KEY_SHIFT and not e.echo and _web.any() and not _climbing:
		if e.pressed: _yanking = true; _yank_charge = 0.0                  # PULL: hold Shift to wind up…
		elif _yanking:                                                    # …let go to yank (longer = harder)
			_yanking = false
			for h in 2: if _web.is_on(h): velocity = _web.yank(h, _yank_charge, global_position + CHEST, velocity)
		return true
	if e is InputEventMouseButton and _captured and e.button_index == MOUSE_BUTTON_MIDDLE and not _held:
		if e.pressed: _mmb_t = Time.get_ticks_msec() / 1000.0; _mmb_cycled = false
		elif not _mmb_cycled: web_ball()                                   # a click = a ball of the selected size
		else: show_notice("Web ball size: " + ["normal", "large", "extra-large"][ball_size])   # held = it only SELECTS
		return true
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_B:
		ball_mat = "elastic" if ball_mat == "sticky" else "sticky"; show_notice("Web balls: " + ball_mat); return true
	if e is InputEventMouseButton and _captured:
		var b: int = e.button_index
		if b == MOUSE_BUTTON_RIGHT and not _held:
			if e.pressed: web_shoot(1)
			else: web_release(1)
			return true
		if b == MOUSE_BUTTON_LEFT and not _held and not Build.pen and not _carrying_iris:
			if e.pressed:
				if _ui_under_crosshair(): return false                     # a panel: click it as usual
				web_shoot(0)
			else: web_release(0)
			return _web.any() or not e.pressed
		if e.pressed and _web.any() and not _held and b in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			for h in 2: if _web.is_on(h): _web.webs[h]["len"] = clamp(_web.rope_len(h) + (-1.0 if b == MOUSE_BUTTON_WHEEL_UP else 1.0), WebSling.MIN_LEN, WebSling.RANGE)
			return true
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_SPACE and _web.any():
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
	var dir := Vector3.ZERO
	if not _menu_layer.visible:
		if Input.is_key_pressed(KEY_W): dir -= transform.basis.z
		if Input.is_key_pressed(KEY_S): dir += transform.basis.z
		if Input.is_key_pressed(KEY_A): dir -= transform.basis.x
		if Input.is_key_pressed(KEY_D): dir += transform.basis.x
	dir.y = 0
	_web.pull_mode = str(Settings.get_value("comfort", "web_mode")) == "pull"
	var reel := 0.0                           # (Shift is the PULL now; the wheel reels)
	for h in 2: _web.set_reel(h, reel if web_reel_override == null else float(web_reel_override))
	var ff = get_tree().get_first_node_in_group("force_fields")
	var g := Vector3(0, -(ff.gravity_at(global_position + Vector3(0, 0.9, 0), _gravity) if ff else _gravity), 0)
	velocity = _web.step(global_position + CHEST, velocity, delta, g, dir.normalized(), is_on_floor())
	move_and_slide()
	_hold_step(delta); _hold_step_left(delta)
	return true
var web_reel_override = null              ## tests: a fixed reel rate (−1…1) instead of the Shift key

## ---------- POWERS: FLIGHT (flight.gd; Demigod-style) ----------
## Settings ▸ Powers ▸ Flight. Jump, then press Space again in the air = take off. Flying: WASD = where you LOOK (pitch
## included), Space = up, C/Ctrl = down, Shift = fast; let go of everything = hover. Double-tap Space = stop flying (fall);
## coming down onto the ground lands you.
const FlightPower := preload("res://scripts/flight.gd")
var _fly = FlightPower.new()
var fly_input_override = null             ## tests: {"dir": Vector3 (world, unit-ish), "up": -1…1, "boost": bool}

func _fly_input(e: InputEvent) -> bool:
	if Powers.mine() != "flight" or _sit != null or _climbing: return false
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_SPACE:
		return _fly.tap(Time.get_ticks_msec() / 1000.0, is_on_floor())     # (not a toggle ⇒ the normal jump happens)
	return false

func _fly_step(delta: float) -> bool:
	if Powers.mine() != "flight": _fly.flying = false; return false
	if not _fly.flying: return false
	var b := _cam.global_transform.basis
	var dir := Vector3.ZERO; var up := 0.0; var boost := false
	if fly_input_override != null:
		dir = fly_input_override.get("dir", Vector3.ZERO); up = float(fly_input_override.get("up", 0.0)); boost = bool(fly_input_override.get("boost", false))
	elif not _menu_layer.visible:
		if Input.is_key_pressed(KEY_W): dir -= b.z
		if Input.is_key_pressed(KEY_S): dir += b.z
		if Input.is_key_pressed(KEY_A): dir -= b.x
		if Input.is_key_pressed(KEY_D): dir += b.x
		if Input.is_key_pressed(KEY_SPACE): up += 1.0
		if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL): up -= 1.0
		boost = Input.is_key_pressed(KEY_SHIFT)
	var spd: float = FlightPower.BOOST if boost else FlightPower.SPEED
	var want := (dir.normalized() * spd if dir.length() > 0.01 else Vector3.ZERO) + Vector3(0, up * FlightPower.SPEED * 0.8, 0)
	velocity = _fly.step(velocity, want, delta)
	move_and_slide()
	_fly.check_land(is_on_floor(), velocity)
	_hold_step(delta); _hold_step_left(delta)
	return true
