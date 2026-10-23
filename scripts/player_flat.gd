extends CharacterBody3D
## Shares the player interface with rig_xr.gd: rig_kind, display_name, get_pose(), action_pressed.
## Flatscreen player — mouse+keyboard walk-around for Parsec testing before VR.
## WASD move, mouse look, Shift run, Space jump, Esc release mouse, F toggle.
## Built in code so no InputMap setup is needed (reads raw keys).

const WALK := 3.2
const RUN := 6.0
const JUMP := 4.8
const MOUSE_SENS := 0.0024   # × Settings input/mouse_sens
const EYE_H := 1.70

signal action_pressed(action: String)
var rig_kind := "desktop"
var display_name := "Zeke"
var hud_note := ""
var _menu_layer: CanvasLayer

var _yaw := 0.0
var _pitch := 0.0
var _cam: Camera3D
var _captured := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)

func _ready() -> void:
	collision_mask = Layers.WORLD | Layers.PROPS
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
	# face the dais (-Z toward centre from the spawn at +Z)
	_yaw = 0.0   # camera looks down -Z = toward the dais
	_apply_look()
	_capture(true)
	# a small HUD hint
	var lbl := Label.new()
	lbl.text = "WASD move  ·  mouse look  ·  Shift run  ·  Space jump  ·  Esc free mouse  ·  Tab settings  ·  E = grab / press  ·  click = throw  ·  1-6 build · P pen · Q sit · Space at a wall = climb"
	if hud_note != "":
		lbl.text += "\n" + hud_note
	lbl.position = Vector2(16, 12)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	var ci := CanvasLayer.new(); ci.add_child(lbl); add_child(ci)
	# Settings overlay (Tab). Same Control the VR panel uses.
	_menu_layer = CanvasLayer.new(); _menu_layer.layer = 10
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate()
	var center := CenterContainer.new(); center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(menu); _menu_layer.add_child(center)
	_menu_layer.visible = false
	add_child(_menu_layer)
	menu.close_requested.connect(func(): set_menu(false))
	display_name = Settings.get_value("profile", "name")
	Settings.changed.connect(_on_setting)
	Net.notice.connect(show_notice)
	_rebuild_own_body()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k in ["avatar", "height_m"]: _rebuild_own_body())

func _capture(on: bool) -> void:
	_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _unhandled_input(e: InputEvent) -> void:
	if _menu_layer.visible:
		return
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
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _held:
		desktop_release(true)                     # throw
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _captured:
		_click_pointable()
	elif e is InputEventKey and e.pressed:
		if e.keycode == KEY_ESCAPE:
			_capture(false)
		elif e.keycode == KEY_F:
			_capture(not _captured)
		elif e.keycode == KEY_E and not e.echo:
			if _held: desktop_release(false)
			elif not _grab_looked_at(): _press_looked_at()
		elif e.keycode == KEY_V:
			Voice.set_ptt(true)
		elif not e.echo: _build_key(e.keycode)
	elif e is InputEventKey and not e.pressed and e.keycode == KEY_V:
		Voice.set_ptt(false)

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
func show_notice(t: String) -> void:
	if not _notice:
		_notice = Label.new(); _notice.add_theme_font_size_override("font_size", 22)
		_notice.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
		_notice.position = Vector2(16, 60)
		var l := CanvasLayer.new(); l.add_child(_notice); add_child(l)
	_notice.text = t; _notice.visible = true; _notice_t = 3.5

func _process(delta: float) -> void:
	_drive_own_body(delta)
	if Build.drawing: Build.pen_move(_pen_point())
	if _notice_t > 0.0:
		_notice_t -= delta
		if _notice_t <= 0.0: _notice.visible = false

func _on_setting(section: String, key: String, value: Variant) -> void:
	if section == "profile" and key == "name":
		display_name = value

## Tab (and Esc while open) handled in _input, BEFORE the GUI eats Tab for focus navigation.
func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_TAB or (e.keycode == KEY_ESCAPE and _menu_layer.visible):
			set_menu(not _menu_layer.visible)
			get_viewport().set_input_as_handled()

func set_menu(on: bool) -> void:
	_menu_layer.visible = on
	_capture(not on)

func _apply_look() -> void:
	rotation.y = _yaw
	if _cam:
		_cam.rotation.x = _pitch

func _physics_process(delta: float) -> void:
	if _sit != null:
		velocity = Vector3.ZERO
		return
	if _climb_step(delta): return
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_key_pressed(KEY_SPACE):
		velocity.y = JUMP
	var dir := Vector3.ZERO
	if _menu_layer.visible:
		velocity.x = 0; velocity.z = 0
		move_and_slide()
		return
	if Input.is_key_pressed(KEY_W): dir -= transform.basis.z
	if Input.is_key_pressed(KEY_S): dir += transform.basis.z
	if Input.is_key_pressed(KEY_A): dir -= transform.basis.x
	if Input.is_key_pressed(KEY_D): dir += transform.basis.x
	dir.y = 0
	dir = dir.normalized()
	var speed := RUN if (Input.is_key_pressed(KEY_SHIFT)) else WALK
	if _held and is_instance_valid(_held): speed *= Strength.carry_slow(self, _held.mass)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_step_up(delta)
	move_and_slide()
	_hold_step(delta)
	# walking into loose objects shoves them (a CharacterBody doesn't push rigid bodies by itself)
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody3D
		if rb and rb != _held and not rb.freeze:
			rb.apply_central_impulse(-c.get_normal() * clamp(velocity.length() * 0.25, 0.0, 3.0))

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
	return {"head": head, "left": l, "right": r}

# ---------- desktop grab: E picks up what you look at, E drops, left-click throws ----------
## The held object stays a real rigid body pulled toward a point in front of you, so it still
## collides (can't be pushed through walls) and heavy things lag behind like they should.
var _held: RigidBody3D = null
var _heavy_told := false
const HOLD_DIST := 1.1

func _grab_looked_at() -> bool:
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_transform.basis.z * 2.6, Layers.PROPS)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_method("net_set"): return false
	if hit.collider.get("fixed"):
		Build.select(hit.collider); show_notice("Selected %s (fixed — Z to unfix)" % hit.collider.prop_id); return true
	_held = hit.collider; _heavy_told = false
	_held.set("desktop_held", true)
	_held.freeze = false
	Props.local_grabbed(_held)
	return true

func desktop_release(throw: bool) -> void:
	if not _held: return
	var p := _held
	_held = null
	p.set("desktop_held", false)
	if throw:
		p.apply_central_impulse(-_cam.global_transform.basis.z * clamp(9.0 * sqrt(p.mass), 0.5, 60.0) * Strength.factor(self))
	Props.local_dropped(p)

func _hold_step(delta: float) -> void:
	if not _held: return
	if not is_instance_valid(_held): _held = null; return
	var target := _cam.global_position - _cam.global_transform.basis.z * HOLD_DIST
	var to := target - _held.global_position
	if to.length() > 2.5: desktop_release(false); return        # snagged on something: let go
	# Your arms are a force-limited spring (Strength): light things follow, heavy ones lag and sag,
	# past what you can lift they stay on the ground and you DRAG them. Desktop = both hands.
	var max_speed: float = clamp(12.0 / sqrt(max(_held.mass, 0.1)), 0.6, 12.0)   # heavy = slow
	var want_v := (to * 14.0).limit_length(max_speed)
	var f: Vector3 = _held.mass * ((want_v - _held.linear_velocity) / max(delta, 0.001) * 0.5 + Vector3(0, Strength.G, 0))
	_held.apply_central_force(f.limit_length(Strength.max_force(self, 2)))
	_held.angular_velocity *= 0.85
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
		if k in [KEY_Z, KEY_G, KEY_C, KEY_X, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]: show_notice("Nothing selected — grab a piece (E) first")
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
		KEY_C: Build.op("copy", {"id": id}); show_notice("Copied")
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
	if _held: desktop_release(false)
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
	if _held or _menu_layer.visible: _climbing = false; return false
	var up_key := Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W)
	var near := _holds_in_reach()
	if not _climbing:
		if near > 0 and not _climb_hint: _climb_hint = true; show_notice("Climbing wall — Space / W to climb, Shift to let go")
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
