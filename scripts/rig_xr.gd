extends XROrigin3D
const TouchGrade = preload("res://scripts/touch_grade.gd")
## VR rig — the headset player. Same "player" interface as player_flat.gd so the world,
## multiplayer sync and nameplates never care which rig a person is using:
##   rig_kind, display_name, get_pose() -> {head, left, right} (global Transform3D)
## Movement via Godot XR Tools: left stick = smooth walk, right stick = snap turn,
## real-world walking is collided by the PlayerBody. Press world buttons with your actual hands.
## LEFT menu button = settings panel (right-hand laser + trigger to click).

signal action_pressed(action: String)

const XRT := "res://addons/godot-xr-tools/"
var rig_kind := "vr"
var display_name := "Zeke"
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var body: Node
var move: Node
var turn: Node
var pointer: Node
var vignette: Node
var menu_panel: Node3D
var grip_l: XRController3D      ## OpenXR grip poses (palm fallback on runtimes without grip_surface — SteamVR)
var grip_r: XRController3D
var self_body: AnimatableBody3D
var own_body: Node3D
var palm_l: XRController3D      ## OpenXR grip_surface (palm) poses — what avatar hands follow
var palm_r: XRController3D            ## my own avatar (hidden for now) — its fitted physique is my solid body
var _contacts := {}            # "hand|remote_id" -> true while touching
var _prev_pos := {}
var _hand_vel := {}
var _speed := {}                    ## hand → TouchGrade.Speed (10-27: a one-tick difference over-read taps as slaps)

func _ready() -> void:
	camera = XRCamera3D.new()
	camera.name = "Camera"          # XR Tools looks it up by this name (or by owned child)
	camera.cull_mask &= ~2          # my own avatar (layer 2) shows only in mirrors
	add_child(camera)
	camera.owner = self
	left = _controller("left_hand")
	right = _controller("right_hand")
	for side in ["left_hand", "right_hand"]:
		# ⚠ Godot names OpenXR pose ACTIONS' poses: default_pose→"default", aim_pose→"aim", grip_pose→"grip", but
		# palm_pose stays "palm_pose" — `pose = "palm"` never tracked on ANY runtime (measured in harness/xr, 10-25)
		var pc := XRController3D.new(); pc.tracker = side; pc.pose = "palm_pose"; pc.name = side + "_palm"
		add_child(pc)
		var gc := XRController3D.new(); gc.tracker = side; gc.pose = "grip"; gc.name = side + "_grip"
		add_child(gc)                                  # the GRIP pose: palm fallback source (see _palm_watch)
		if side == "left_hand": palm_l = pc; grip_l = gc
		else: palm_r = pc; grip_r = gc
		var pt := Node3D.new(); pt.name = "PalmTarget"; gc.add_child(pt)     # where my collision hand + grab zone go (see _hand_targets)
		_palm_tgt[0 if side == "left_hand" else 1] = pt
	for pr in find_children("*", "Node3D", true, false):       # press volumes follow the PALM (fingertip-accurate buttons)
		if pr.is_in_group("hand_presser") or pr.get_script() == load("res://scripts/hand_presser.gd"):
			pr.palm = palm_l if str(pr.get_meta("side", "")) == "left_hand" else palm_r
	# PlayerBody (collision + gravity + height calibration) must sit directly under the origin.
	body = load(XRT + "player/player_body.tscn").instantiate()
	add_child(body)
	body.owner = self
	body.player_height_offset = float(Settings.get_value("comfort", "floor_offset_m"))   # (10-29) the floor calibration
	# (10-30) XR Tools' PlayerBody "calibrates" on its FIRST physics frame (player_calibrate_height, default true):
	# offset = XRToolsUserSettings.player_height − wherever the headset reads at that instant — it silently overwrote the
	# floor calibration above (measured in harness/xr: standing eyes 1.62 read 1.687), and a game started with the headset
	# on the desk would float. Height is ours: the saved floor offset, "I'm sitting", Calib, the re-mount fix (headset_watch).
	body.player_calibrate_height = false
	# STANDING ON PROPS (field test P0, measured xr_stand.py 10-26: a spinning 50 g beach ball under my feet launched me
	# 42 m up at 31 m/s): Godot's CharacterBody3D adds its FLOOR's contact-point velocity (spin included) and fires it into
	# the player on leaving ("platform_on_leave = ADD_VELOCITY"). XR Tools already tracks ground velocity itself (patched
	# in player_body.gd: mass-gated, no spin, never upward) — so the engine's own platform logic is switched off.
	(body as CharacterBody3D).platform_floor_layers = 0
	(body as CharacterBody3D).platform_wall_layers = 0
	(body as CharacterBody3D).platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	# Left stick: smooth locomotion. Right stick: snap turn (comfort default; smooth = setting later).
	move = load(XRT + "functions/movement_direct.tscn").instantiate()
	move.strafe = true
	left.add_child(move)
	var climb = load(XRT + "functions/movement_climb.tscn").instantiate()
	add_child(climb); climb.owner = self
	turn = load(XRT + "functions/movement_turn.tscn").instantiate()
	right.add_child(turn)
	# COMFORT PACK (research §1): teleport as an alternative to smooth walking (left trigger),
	# jump on right A, and a fade-to-black when my head goes into a wall
	teleport = load(XRT + "functions/function_teleport.tscn").instantiate()
	left.add_child(teleport); teleport.owner = self
	for tm in teleport.find_children("*", "MeshInstance3D", true, false): Solid.decor(tm)
	var jump = load(XRT + "functions/movement_jump.tscn").instantiate()
	jump.jump_button_action = "ax_button"        # Zeke 10-26 (final): JUMP = right A (power_web_vr.gd owns it: on RELEASE, tap/hold); triple-tap B = mic on/off
	right.add_child(jump); jump.owner = self
	# Right-hand laser pointer (trigger = click) for menus.
	pointer = load(XRT + "functions/function_pointer.tscn").instantiate()
	right.add_child(pointer)
	for lm in pointer.find_children("*", "MeshInstance3D", true, false): Solid.decor(lm)   # a beam of light
	# Comfort vignette: narrows the view while moving/turning (XR Tools auto mode).
	vignette = load(XRT + "effects/vignette.tscn").instantiate()
	camera.add_child(vignette)
	# XR Tools draws the vignette on render layer 2 = OUR mirror-only VIS_SELF layer: the headset camera culls 2, so the
	# player never saw it, and every mirror drew the black ring (spec P1 10-26). Layer 8 = VIS_FIRST_PERSON: my eyes only.
	vignette.layers = 8
	# Floating settings panel — hidden until the LEFT menu button.
	menu_panel = load(XRT + "objects/viewport_2d_in_3d.tscn").instantiate()
	# (instantiate() prints "Viewport Texture must be set to use it" ×2: XR Tools' template material holds an empty
	#  ViewportTexture until the panel assigns its real one — harmless upstream noise, measured in harness/xr 10-25)
	# (research gestures_menus_mocap §1, 10-26: 0.9 × 0.72 m at 0.8 m filled ~59° × 49° of view at ~9 px/° — big AND blurry
	#  against the headset's ~19 px/°) ⇒ 0.70 × 0.50 m at 1.0 m (~39° × 28°) with the same 600-px layout rendered 1.4× sharper
	menu_panel.screen_size = Vector2(0.70, 0.50)
	menu_panel.viewport_size = Vector2(840, 600)
	menu_panel.scene = load("res://scenes/settings_menu.tscn")
	add_child(menu_panel)
	menu_panel.visible = false
	menu_panel.enabled = false
	menu_panel.connect_scene_signal("close_requested", func(): set_menu(false))
	_scale_menu.call_deferred()
	# VR KEYBOARD (Zeke 10-29: "a keyboard I can actually type on in VR · hit areas EXACT · numbers, shift, X close"):
	# vr_keyboard.gd in its own Viewport2Din3D under the panel, up while one of the panel's text fields has focus. Its keys
	# are pushed ONLY into the panel's SubViewport (the focused LineEdit types; nothing reaches the game). X / Enter = done.
	keyboard = load(XRT + "objects/viewport_2d_in_3d.tscn").instantiate()
	keyboard.name = "VRKeyboard"
	keyboard.screen_size = Vector2(0.64, 0.64 * 372.0 / 792.0)
	keyboard.viewport_size = Vector2(792, 372)
	keyboard.input_keyboard = false
	keyboard.scene = load("res://scenes/vr_keyboard.tscn")
	add_child(keyboard)
	keyboard.visible = false; keyboard.enabled = false
	keyboard.connect_scene_signal("send", _kb_send)
	keyboard.connect_scene_signal("close_requested", func(): _menu_root_call("end_text"); _on_text_focus(false))
	keyboard.connect_scene_signal("clicked", func(): haptic("R", 0.25, 0.015))
	menu_panel.connect_scene_signal("text_focus", _on_text_focus)
	# QUICK WRIST MENU + hold-left-X-3-s for this panel (Zeke 10-26: "couldn't open settings in VR") — wrist_menu.gd
	# HEADSET OFF → ON (Zeke 10-29 01:45: "crouched forever + turned away" after a re-mount) — headset_watch.gd
	headset = Node.new(); headset.set_script(load("res://scripts/headset_watch.gd")); headset.name = "HeadsetWatch"; headset.rig = self
	add_child(headset)
	wrist_menu = Node3D.new(); wrist_menu.set_script(load("res://scripts/wrist_menu.gd")); wrist_menu.rig = self
	add_child(wrist_menu)
	# MANTLE (field test P0 10-26): climb up and over any ledge (movement_mantle.gd, order 14 — before XR Tools' climb)
	mantle = Node3D.new(); mantle.set_script(load("res://scripts/movement_mantle.gd")); mantle.name = "MovementMantle"; mantle.rig = self
	mantle.add_to_group("movement_providers")
	add_child(mantle)
	# GESTURES + MOCAP (Zeke 10-26): hand poses → avatar fingers (+ everyone sees them); record my body for the music scenes
	gestures = Node.new(); gestures.set_script(load("res://scripts/gestures.gd")); gestures.name = "Gestures"; gestures.rig = self
	add_child(gestures)
	mocap = Node.new(); mocap.set_script(load("res://scripts/mocap.gd")); mocap.name = "Mocap"; mocap.rig = self
	add_child(mocap)
	# KICK (Zeke+Vale 10-26): a tap of left X — along my gaze, low when I look down (kick.gd)
	kicker = Node3D.new(); kicker.set_script(load("res://scripts/kick.gd")); kicker.name = "Kick"; kicker.rig = self
	add_child(kicker)
	wrist_menu.x_tap.connect(func(): kicker.kick())
	# RUNNING (Zeke 10-26): arm-swing + left-stick-click sprint, mode in Settings ▸ Comfort (movement_armswing.gd, order 11)
	run = Node3D.new(); run.set_script(load("res://scripts/movement_armswing.gd")); run.name = "MovementRun"; run.rig = self
	run.add_to_group("movement_providers")       # (XR Tools providers get the group from their .tscn; this one is built in code)
	add_child(run)
	# FULL-BODY TRACKING: every SteamVR tracker role (SlimeTora/HaritoraX, SlimeVR, Vive) — used only while it tracks
	fbt = Node3D.new(); fbt.set_script(load("res://scripts/fbt.gd")); fbt.rig = self
	add_child(fbt)
	# the laser only appears while it is ON a pointable/UI target (spec P2: "persistent red laser unwanted")
	pointer.show_laser = 2        # XRToolsFunctionPointer.LaserShow.COLLIDE (its mask = pointable + UI layers only)
	pointer.process_priority = -10   # (runs before my _process, so _laser_reach() has the last word each frame)
	self_body = AnimatableBody3D.new(); self_body.set_script(load("res://scripts/self_body.gd"))
	self_body.camera = camera
	add_child(self_body)
	_rebuild_own_body()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k in ["avatar", "height_m", "arm_scale"]: _rebuild_own_body())
	display_name = Settings.get_value("profile", "name")
	_apply_settings()
	Settings.changed.connect(func(_s, _k, _v): _apply_settings())
	Settings.changed.connect(func(s, k, _v): if s == "audio" and k == "mic_on": _mic_icon_update())
	_mic_icon_update.call_deferred()
	Net.notice.connect(show_notice)
	# (10-30) per-player calibration: restored at start (profile name) and on join (invite name); first time ⇒ a prompt
	Settings.changed.connect(func(s, k, v): if s == "comfort" and k == "floor_offset_m": body.player_height_offset = float(v))
	Net.welcomed.connect(func(who: String): _calib_check(who, true))
	_calib_check.call_deferred(str(Settings.get_value("profile", "name")), false)
	XrSession.setup.call_deferred(self)
	right.button_pressed.connect(func(b: String): _on_button("right", b))
	left.button_pressed.connect(func(b: String): _on_button("left", b))
	right.button_released.connect(func(b: String): if b == "trigger_click": Build.pen_up())
	right.button_released.connect(func(b: String): if b == "grip_click": _carry_release(1))
	left.button_released.connect(func(b: String): if b == "grip_click": _carry_release(0))
	for side in ["left", "right"]:                          # every bool Touch input as one signal (see input_state)
		var c: XRController3D = left if side == "left" else right
		c.button_pressed.connect(func(b: String): xr_input.emit(side, XR_NAMES.get(b, b), true))
		c.button_released.connect(func(b: String): xr_input.emit(side, XR_NAMES.get(b, b), false))
	# ★ LOCOMOTION FIX (10-25, Zeke's first headset run: "I can't move"): XR Tools' PlayerBody collects its movement
	# providers ONCE, in its _ready (player_body.gd:247, group "movement_providers") — and the body is added above, BEFORE
	# movement_direct / turn / jump / climb exist ⇒ its list was EMPTY: the stick reached the rig, nothing moved or turned.
	# Re-collect now and whenever a provider joins later (powers may add their own). Proven in harness/xr (xr_move.py).
	refresh_movement_providers()
	get_tree().node_added.connect(func(n: Node): if n.is_in_group("movement_providers"): refresh_movement_providers.call_deferred())
	if OS.get_environment("IRIS_XR_PROBE") != "":          # XR test harness only (harness/xr): JSON state lines
		var pr := Node.new(); pr.set_script(load("res://scripts/xr_probe.gd")); pr.rig = self; pr.name = "XrProbe"
		add_child(pr)

var teleport: Node3D
var wrist_menu: Node3D
var headset: Node                          ## headset_watch.gd: re-anchors height + view after the headset comes off and goes back on
var keyboard: Node3D                      ## the VR keyboard (vr_keyboard.gd in a Viewport2Din3D), up while a menu text field has focus
var fbt: Node3D
var run: Node3D
var kicker: Node3D
var mantle: Node3D
var gestures: Node
var mocap: Node

## (re)build the PlayerBody's movement-provider list from this rig's providers, in XR Tools' `order`
func refresh_movement_providers() -> void:
	if body == null or not is_inside_tree(): return
	var ps := []
	for p in get_tree().get_nodes_in_group("movement_providers"):
		if is_ancestor_of(p): ps.append(p)
	ps.sort_custom(func(a, b): return a.order < b.order)
	body._movement_providers = ps

var _hand_boxes: Array[MeshInstance3D] = []   ## the plain controller blocks — hidden once my avatar's real hands show
var _wall_fade: MeshInstance3D

func _controller(tracker: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = "LeftHandController" if tracker == "left_hand" else "RightHandController"
	c.tracker = tracker
	c.pose = "aim"
	add_child(c)
	c.owner = self   # XR Tools' child search skips un-owned (code-built) nodes
	var m := MeshInstance3D.new()
	var box := BoxMesh.new(); box.size = Vector3(0.05, 0.05, 0.12)
	m.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.88, 0.95); mat.roughness = 0.3
	mat.emission_enabled = true; mat.emission = Color(0.3, 0.4, 0.6); mat.emission_energy_multiplier = 1.5
	m.material_override = mat
	# Collision hand (XR Tools): the visible hand follows the controller but STOPS at walls,
	# tables and other people instead of passing through. Mesh + presser ride on it.
	var ch: Node3D = load(XRT + "hands/collision_hand.gd").new()
	ch.name = "CollisionHand"
	ch.collision_layer = Layers.MY_HANDS
	ch.collision_mask = Layers.HAND_MASK
	ch.set("max_push_force", Strength.max_force(self, 1))   # (10-26 force_body patch: pushes limited by MY arm strength)
	c.add_child(ch)
	ch.owner = self
	# a REAL-SIZED palm (field test P0 10-26 "hands penetrate mugs … pass through each other"): XR Tools' collision palm is a
	# 2 × 6 × 5 cm box — a sliver — so the hand you SEE sank 2–3 cm into everything before the physics hand touched it.
	# An adult palm is ~3 cm thick, ~8.5 cm across, ~9 cm long (research §6: keep hand shapes ≥ 3 cm thick for CCD).
	var palm_cs: CollisionShape3D = null
	for n in ch.get_children(true): if n is CollisionShape3D and n.name == "Palm": palm_cs = n
	if palm_cs:
		var bx := BoxShape3D.new(); bx.size = Vector3(0.03, 0.085, 0.09)
		palm_cs.shape = bx
		# (10-30 PHYSICS HAND ON THE VISIBLE PALM) the collision hand now rides the PALM pose (_hand_targets), not the aim
		# pose: XR Tools' (0, −0.05, 0.11) was its guess at "the palm, seen from the aim point". In the palm frame (OpenXR
		# grip_surface) the origin is ON the palm surface, +X points out of the LEFT palm / into the RIGHT one ⇒ the 3 cm
		# of hand sit behind the surface: centre at x = ∓1.5 cm, so whatever the palm touches meets the palm itself.
		palm_cs.transform = Transform3D(Basis(), Vector3(-0.015 if tracker == "left_hand" else 0.015, 0, 0))
	ch.add_child(m)
	Solid.decor(m)
	_hand_boxes.append(m)
	# the hand's physical pressing volume (buttons in the world read these)
	var pr := Node3D.new(); pr.set_script(load("res://scripts/hand_presser.gd"))
	pr.controller = c
	pr.set_meta("side", tracker)
	ch.add_child(pr)
	# grab: grip to pick up (any loose object), second hand on it = two-handed; held objects keep
	# colliding through the collision hand and weigh it down
	# (10-29) our subclass: picks by the closest point on each candidate's COLLIDER (not its origin) — pickup_surface.gd
	var pick = Node3D.new(); pick.set_script(load("res://scripts/pickup_surface.gd")); pick.name = "FunctionPickup"
	pick.grab_collision_mask = 327684                                          # (XR Tools' scene default)
	pick.grab_distance = PALM_GRAB_M
	# (10-30) FunctionPickup IS an XRToolsHandPalmOffset: on an aim-pose controller it shifted itself by XR Tools' fixed
	# palm-from-aim guess (∓2, −5, +10) cm. It rides the palm already (the collision hand is ON it) ⇒ no guess at all.
	pick.hand_offset_mode = 4
	# XR Tools' grab mask is props (L3) + climbables (L19) — NOT the held layer, so the second hand could never even SEE a
	# held object: two-handed grabs never worked in VR (bug sweep 4). Held + rigid-held are grabbable by the other hand.
	pick.grab_collision_mask = pick.grab_collision_mask | Layers.HELD | Layers.RIGID_HELD
	# THROWING (research §2.5): a long average mixes the slow wind-up into the release ("throwing under water").
	# 4 samples ≈ the last 45 ms at 90 Hz is the release itself; a small boost makes throws feel true.
	pick.velocity_samples = 7; pick._velocity_averager = load("res://scripts/throw_estimator.gd").new(7)   # quadratic fit at release (physics pass 8)
	pick.impulse_factor = 1.05                                                 # (the fit removes most of the lag the 1.15 made up for)
	pick.ranged_enable = true
	pick.ranged_distance = 3.0
	ch.add_child(pick)
	pick.transform = Transform3D()
	pick.owner = self                 # XR Tools' finders only see owned nodes (climbing needs to find it)
	var sd := "L" if tracker == "left_hand" else "R"
	pick.has_picked_up.connect(func(what): Haptics.grab(sd, what.mass if what is RigidBody3D else 2.0))
	pick.has_dropped.connect(func(): Haptics.release(sd))
	for pm in pick.find_children("*", "MeshInstance3D", true, false): Solid.decor(pm)
	return c

## carrying IRIS: grip with a palm near her eye (she decides; Net.carry_iris). Nothing else is in that hand.
var _carrying := [false, false]
func _try_carry(i: int) -> void:
	var ir = Net.iris_remote()
	if ir == null: return
	var palm: XRController3D = palm_l if i == 0 else palm_r
	if palm.global_position.distance_to(ir._head.global_position) > 0.36: return
	_carrying[i] = true; Net.carry_iris(true, i); haptic("L" if i == 0 else "R", 0.6, 0.12)

## (10-31, spec §1 P0 "carrying or pushing Iris causes her to lag behind the hand") my copy of her rides the palms that
## carry her (remote_avatar._carried_by_me) — no round trip through the server + her bot + back
func iris_carry_points() -> Array:
	var out := []
	for i in 2: if _carrying[i]: out.append(_palm_pose(i).origin)
	return out

## HOLDING IRIS'S HAND (10-25, Zeke: "grab your hands and shake them"): grip with your palm on one of her clamps (≤ 10 cm)
## → Net.iris_hand → her body: her hand follows yours until you let go (a handshake). An empty hand only.
var _iris_hand := ["", ""]                  ## per hand: "L"/"R" = which of her hands I'm holding
var _iris_hand_body := [null, null]
var _iris_hand_off := [Vector3.ZERO, Vector3.ZERO]   ## where her clamp sits in my palm (the same rule her body uses)
## MY copy of her held hand sits in my palm with no network lag (her body is still the authority for everyone else)
func iris_hand_hold() -> Dictionary:
	var out := {}
	for i in 2: if _iris_hand[i] != "": out[_iris_hand[i]] = _palm_pose(i) * _iris_hand_off[i]
	return out
func _try_iris_hand(i: int) -> bool:
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var ir = Net.iris_remote()
	if ir == null: return false
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var best := ""
	if ir.iris: best = ir.iris.plug_at(_palm_pose(i) * Vector3(-0.015 if i == 0 else 0.015, 0, -0.045))   # my plug's own grab zone (iris_body, spec §1)
	else:                                                         # (no drawn body: the old 10 cm ball on her L/R hands)
		var bd := 0.10
		for k in ["L", "R"]:
			var d0 := palm.global_position.distance_to(ir._hands[0 if k == "L" else 1].global_position)
			if d0 < bd: bd = d0; best = k
	if best == "": return false
	_iris_hand[i] = best
	var tp0: Vector3 = (ir.iris._arms[best].tip as Node3D).global_position if ir.iris else ir._hands[0 if best == "L" else 1].global_position
	_iris_hand_off[i] = (_palm_pose(i).affine_inverse() * tp0).limit_length(0.12)
	var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")      # my collision hand mustn't fight her clamp
	var tb = ir.iris._arms[best].body if ir.iris else null
	if ch and tb: ch.add_collision_exception_with(tb); _iris_hand_body[i] = tb
	Net.iris_hand(true, i, best); haptic("L" if i == 0 else "R", 0.4, 0.08)
	return true

## IRIS'S CABLES (bug pass 2 #2): grip with the palm on one of her cables, away from the plug ⇒ the node under it follows
## this hand for everyone (Net.tug, chain = iris_body.cable_chain) and the cable swings back when you let go. Visual +
## cable physics only — her clamps stay hers. An empty hand only; her plug (_try_iris_hand) is tried first.
var _iris_cable := [null, null]             ## per hand: [her peer id, chain]
func _try_iris_cable(i: int) -> bool:
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var ir = Net.iris_remote()
	if ir == null or ir.iris == null: return false
	var kn: Array = ir.iris.cable_at(_palm_pose(i), "L" if i == 0 else "R")
	if kn.is_empty(): return false
	var ch: int = ir.iris.cable_chain(kn[0], kn[1])
	_iris_cable[i] = [ir.peer_id, ch]; Net.tug(ir.peer_id, ch, i, true); haptic("L" if i == 0 else "R", 0.3, 0.06)
	return true

## SLIME: a closed hand in a slime holds the bit it closes on
var _sliming := [false, false]
func _try_slime(i: int) -> bool:
	var palm: XRController3D = palm_l if i == 0 else palm_r
	for s in get_tree().get_nodes_in_group("slime"):
		if s.near(palm.global_position, 0.08) and s.grab("vr:%d" % i, palm.global_position) > 0:
			_sliming[i] = true; haptic("L" if i == 0 else "R", 0.25, 0.08); return true
	return false

func _slime_follow() -> void:
	for i in 2:
		if not _sliming[i]: continue
		var palm: XRController3D = palm_l if i == 0 else palm_r
		for s in get_tree().get_nodes_in_group("slime"): s.move_handle("vr:%d" % i, palm.global_position)

## CLOTH (10-27, spec §6 "flags cannot be grabbed"): grip with the palm on a flag / banner / curtain pins the bit of
## cloth under it to this hand (cloth.gd grab — the soft body's own pinned-point attachments); let go = it falls back.
## An empty hand only (a prop in reach wins: XR Tools took it).
var _clothing := [null, null]
func _try_cloth(i: int) -> bool:
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var c := _palm_pose(i).origin                                               # the palm: what closes on the cloth
	for cl in get_tree().get_nodes_in_group("cloth"):
		if cl.has_method("near") and cl.near(c, 0.09) and cl.grab("vr:%d" % i, c, 0.09) > 0:   # (palm + closing fingers ≈ 9 cm)
			_clothing[i] = cl; haptic("L" if i == 0 else "R", 0.2, 0.05); return true
	return false

## the CRASH-TEST DUMMY's limbs (10-27, spec §7 P1 "arms/hands/face/neck cannot be grabbed"): grip with the palm on
## any part (wrist, forearm, head, neck …) and that part follows your hand through a strength-limited spring
## (ragdoll.gd grab) — lead it by the wrist, pull its head; the rest of the body follows through its joints.
## My collision hand stops colliding with that part while I hold it (it would fight the hold).
var _dummying := [null, null]               ## per hand: [ragdoll node, part name]
func _try_dummy(i: int) -> bool:
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var c := _palm_pose(i).origin
	for rd in get_tree().get_nodes_in_group("ragdoll"):
		var part: String = rd.part_near(c)
		if part == "": continue
		if not rd.grab("vr:%d" % i, part, c, Strength.max_force(self, 1)): continue
		_dummying[i] = [rd, part]
		var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
		if ch: ch.add_collision_exception_with(rd.bodies[part])
		haptic("L" if i == 0 else "R", 0.3, 0.06); return true
	return false

func _dummy_follow() -> void:
	for i in 2:
		var dh = _dummying[i]
		if dh == null: continue
		if not is_instance_valid(dh[0]): _dummying[i] = null; continue
		dh[0].move_handle("vr:%d" % i, _palm_pose(i).origin)

func _dummy_release(i: int) -> bool:
	var dh = _dummying[i]
	if dh == null: return false
	_dummying[i] = null
	if is_instance_valid(dh[0]):
		dh[0].release("vr:%d" % i)
		var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
		if ch and dh[0].bodies.has(dh[1]): ch.remove_collision_exception_with(dh[0].bodies[dh[1]])
	return true

func _cloth_follow() -> void:
	for i in 2:
		var cl = _clothing[i]
		if cl == null: continue
		if not is_instance_valid(cl): _clothing[i] = null; continue
		cl.move_handle("vr:%d" % i, _palm_pose(i).origin)

## someone's ANTENNA / TAIL (avatars with spring chains — the Bee, 10-24): grip within 10 cm of it holds it; it
## follows this hand for everyone (Net.tug) and springs back when you let go. An empty hand only (a held prop wins).
var _tugging := [null, null]
func _try_tug(i: int) -> bool:
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var best = null; var bd := 0.10
	for id in Net._remotes:
		var b = Net._remotes[id].body
		if b == null or b.springs == null or not b.visible: continue
		for gp in b.springs.grab_points():
			var d: float = palm.global_position.distance_to(gp[1])
			if d < bd: bd = d; best = [id, gp[0]]
	if best == null: return false
	_tugging[i] = best; Net.tug(best[0], best[1], i, true); haptic("L" if i == 0 else "R", 0.35, 0.06)
	return true

func _carry_release(i: int) -> void:
	if _iris_hand[i] != "":
		Net.iris_hand(false, i, _iris_hand[i]); _iris_hand[i] = ""
		var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
		if ch and _iris_hand_body[i] and is_instance_valid(_iris_hand_body[i]): ch.remove_collision_exception_with(_iris_hand_body[i])
		_iris_hand_body[i] = null
		return
	if _tugging[i] != null:
		Net.tug(_tugging[i][0], _tugging[i][1], i, false); _tugging[i] = null
		return
	if _iris_cable[i] != null:
		Net.tug(_iris_cable[i][0], _iris_cable[i][1], i, false); _iris_cable[i] = null
		return
	if _clothing[i] != null:
		if is_instance_valid(_clothing[i]): _clothing[i].release("vr:%d" % i)
		_clothing[i] = null
		return
	if _dummy_release(i): return
	if _sliming[i]:
		_sliming[i] = false
		for s in get_tree().get_nodes_in_group("slime"): s.release("vr:%d" % i)
		return
	if _drawing[i] != null:
		var bw = _drawing[i]; _drawing[i] = null
		if is_instance_valid(bw): bw.vr_release()
		return
	if not _carrying[i]: return
	_carrying[i] = false
	var palm: XRController3D = (grip_l if i == 0 else grip_r) if _palm_from_grip else (palm_l if i == 0 else palm_r)
	var pose := palm.get_pose()
	Net.carry_iris(false, i, pose.linear_velocity if pose else Vector3.ZERO)

## ARROWS (B&S-style): an arrow held in one hand, its nock brought to the string of a bow in the OTHER hand ⇒ it clicks
## on and that hand is now drawing (keep gripping, pull back, let go). The quiver: grip behind your shoulder.
var _pickups := [null, null]
func _pickup(i: int):
	if _pickups[i] == null or not is_instance_valid(_pickups[i]):
		_pickups[i] = (left if i == 0 else right).find_child("FunctionPickup", true, false)
	return _pickups[i]

func _auto_nock() -> void:
	for i in 2:
		if _drawing[i] != null: continue
		var pk = _pickup(i)
		var obj = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		if obj == null or not obj.has_meta("arrow_item"): continue
		var other: XRController3D = right if i == 0 else left
		for bw in get_tree().get_nodes_in_group("bow"):
			if bw.is_picked_up() and bw.get_picked_up_by_controller() == other and bw.try_nock_item(obj, palm_l if i == 0 else palm_r):
				_drawing[i] = bw; break

const NOCK_PINCH_M := 0.03              ## a quiver draw pinches the arrow this far below its nock
func _try_quiver(i: int) -> bool:
	var pk = _pickup(i)
	if pk == null or is_instance_valid(pk.picked_up_object): return false
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var head := camera.global_transform
	var spot: Vector3 = head * Vector3(0.12 if i == 1 else -0.12, -0.12, 0.2)            # just behind that shoulder
	if palm.global_position.distance_to(spot) > 0.25: return false
	var best = null; var bd := INF
	for a in get_tree().get_nodes_in_group("arrow_item"):
		if a.free_to_take():
			var d: float = a.global_position.distance_to(palm.global_position)
			if d < bd: bd = d; best = a
	if best == null: return false
	# (vrleft 10-31, Zeke 10-29 00:27 "why did it make me grab the MIDDLE?"): it comes out the way it stood in the quiver —
	# nock up, the shaft hanging down into the quiver across my back — held by the NOCK END, the fingers just under the nock
	# (this placed the shaft's MIDDLE at the palm, nock and tip 39 cm either side). The hold keeps this pose (no grip points)
	var qb: Basis = quiver_xf(head, 1.0 if i == 1 else -1.0).basis.orthonormalized()
	best.global_transform = Transform3D(qb, palm.global_position)
	best.global_position = palm.global_position - (best.nock_point() - palm.global_position) + qb.y * NOCK_PINCH_M
	best.linear_velocity = Vector3.ZERO
	# a PRECISE grab (keeps the pose just set: shaft along the hand) — XR Tools only does that for objects already in its
	# grab area, which the teleported arrow isn't until the next physics step (bug sweep 3 #11)
	if not pk._object_in_grab_area.has(best): pk._object_in_grab_area.append(best)
	pk._pick_up_object(best)
	haptic("L" if i == 0 else "R", 0.3, 0.04)
	return true

## QUIVERS YOU CAN SEE (10-27, Zeke+Vale spec §7 P2 "arrows can be pulled over either shoulder but the quivers aren't
## visually obvious"; B&S: the quiver is a real holder worn on the back — research/bas_bow_arrow_code §6): while you hold
## a bow (or reach toward a shoulder) a leather quiver hangs across your back at EACH shoulder, its mouth exactly where
## _try_quiver takes from, fletchings showing while there are arrows to take; a hand entering a mouth gives a soft tick,
## and the first bow you pick up says where they are. Head-YAW only (it rides your back, not your nod). Visible in mirrors.
const QUIVER_SPOT := Vector3(0.12, -0.12, 0.2)          ## (× side on x) — the same point _try_quiver measures from
var _quivers: Array = []
var _quiver_in := [false, false]
var _quiver_told := false
static func quiver_xf(head: Transform3D, side: float) -> Transform3D:
	var f := -head.basis.z; f.y = 0.0
	if f.length() < 1e-3: f = head.basis.y; f.y = 0.0
	var yaw := Basis.looking_at(f.normalized(), Vector3.UP)
	var mouth: Vector3 = head.origin + yaw * Vector3(side * QUIVER_SPOT.x, QUIVER_SPOT.y, QUIVER_SPOT.z)
	var down: Vector3 = (yaw * Vector3(-side * 0.35, -1.0, 0.12)).normalized()     # slung across the back toward the other hip
	var x := down.cross(yaw * Vector3.BACK).normalized(); var y := -down
	return Transform3D(Basis(x, y, x.cross(y)), mouth)

func _quiver_update() -> void:
	var bow := false
	for i in 2:
		var pk = _pickup(i)
		if pk and is_instance_valid(pk.picked_up_object) and pk.picked_up_object.is_in_group("bow"): bow = true
	var head := camera.global_transform
	var reach := false
	for i in 2:
		var palm: XRController3D = palm_l if i == 0 else palm_r
		var inside: bool = palm.global_position.distance_to(head * Vector3(QUIVER_SPOT.x if i == 1 else -QUIVER_SPOT.x, QUIVER_SPOT.y, QUIVER_SPOT.z)) < 0.25
		if inside: reach = true
		var pk = _pickup(i)
		if inside and not _quiver_in[i] and (bow or reach) and not (pk and is_instance_valid(pk.picked_up_object)): haptic("L" if i == 0 else "R", 0.15, 0.03)
		_quiver_in[i] = inside
	var show := bow or reach
	if show and _quivers.is_empty(): _build_quivers()
	if bow and not _quiver_told: _quiver_told = true; show_notice("Arrows: reach over either shoulder and grip")
	var n_free := 0
	if show: for a in get_tree().get_nodes_in_group("arrow_item"): if a.free_to_take(): n_free += 1
	for k in _quivers.size():
		var q: Node3D = _quivers[k]
		q.visible = show
		if not show: continue
		q.global_transform = quiver_xf(head, -1.0 if k == 0 else 1.0)
		for j in q.get_child_count(): if str(q.get_child(j).name).begins_with("Fletch"): q.get_child(j).visible = int(str(q.get_child(j).name).substr(6)) < mini(n_free, 4)

func _build_quivers() -> void:
	var leather := StandardMaterial3D.new(); leather.albedo_color = Color(0.36, 0.2, 0.1); leather.roughness = 0.75
	var trim := StandardMaterial3D.new(); trim.albedo_color = Color(0.2, 0.11, 0.05); trim.roughness = 0.6
	var feather := StandardMaterial3D.new(); feather.albedo_color = Color(0.9, 0.85, 0.75); feather.roughness = 0.9
	for k in 2:
		var q := Node3D.new(); q.top_level = true; q.name = "Quiver%d" % k; add_child(q)
		var tube := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.045; cm.bottom_radius = 0.035; cm.height = 0.5
		tube.mesh = cm; tube.material_override = leather; tube.position = Vector3(0, -0.25, 0); q.add_child(tube)       # mouth at the node
		var rim := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.04; tm.outer_radius = 0.05
		rim.mesh = tm; rim.material_override = trim; q.add_child(rim)
		for j in 4:                                     # fletchings above the mouth (one per arrow there is to take, up to 4)
			var fl := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.004, 0.08, 0.028); fl.mesh = bm
			fl.material_override = feather; fl.name = "Fletch%d" % j
			fl.position = Vector3(cos(j * 1.7) * 0.018, 0.05, sin(j * 1.7) * 0.018); fl.rotation.y = j * 0.8
			q.add_child(fl)
		for mi in q.find_children("*", "MeshInstance3D", true, false): (mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_quivers.append(q)

## BOW: your free hand's grip on the string of a bow your OTHER hand holds (an arrow already on it) = draw; let go = shoot
var _drawing := [null, null]
func _try_draw(i: int) -> bool:
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var mine: XRController3D = left if i == 0 else right
	for bw in get_tree().get_nodes_in_group("bow"):
		if not bw.is_picked_up() or bw.get_picked_up_by_controller() == mine: continue
		if bw.try_draw(palm): _drawing[i] = bw; return true
	return false

func _on_button(hand: String, b: String) -> void:
	if b == "grip_click":
		var i := 0 if hand == "left" else 1
		if not palm_valid(i): return                     # an untracked hand is nowhere: nothing to take (bug pass 1)
		if not _try_quiver(i) and not _try_draw(i) and not _try_slime(i) and not _try_tug(i) and not _try_iris_hand(i) and not _try_iris_cable(i) and not _try_cloth(i) and not _try_dummy(i): _try_carry(i)
	if b == "menu_button" and hand == "left":
		set_menu(not menu_panel.visible)
	if b == "by_button" and hand == "right":
		# Zeke 10-26: TRIPLE-TAP B = mic on/off ALWAYS; with the WEB power B twice = ball material too (both count the taps
		# and act when they stop, so 3 taps never also flip the balls)
		var pw = get_node_or_null("PowerWebVR")
		if pw: pw.by_press(1)
		_b_tap()
	if b == "trigger_click" and hand == "right" and Build.pen and not menu_panel.visible:
		Build.pen_down(); Build.pen_move(_pen_tip())

## TRIPLE-TAP right B = microphone on/off, with a notice + a buzz (Zeke 10-26; open mic is the default). Taps ≤ B_GAP_S
## apart count together; the count is acted on B_GAP_S after the LAST tap (exactly 3 = mic). No VR push-to-talk hold
## any more (his call). A small red "MIC OFF" stays in view while it's off.
const B_GAP_S := 0.4
var _b_n := 0
var _b_t := 0.0
var _mic_icon: Label3D
func _b_tap() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _b_n > 0 and now - _b_t > B_GAP_S: _b_n = 0
	_b_n += 1; _b_t = now

func _b_resolve() -> void:
	if _b_n == 0 or Time.get_ticks_msec() / 1000.0 - _b_t <= B_GAP_S: return
	var n := _b_n; _b_n = 0
	if n == 3:
		var on := not bool(Settings.get_value("audio", "mic_on"))
		Settings.set_value("audio", "mic_on", on)
		haptic("R", 0.7 if on else 0.35, 0.08)
		show_notice("Microphone " + ("ON" if on else "OFF"))

func _mic_icon_update() -> void:
	var off := not bool(Settings.get_value("audio", "mic_on"))
	if off and not _mic_icon:
		_mic_icon = Label3D.new(); _mic_icon.text = "MIC OFF"; _mic_icon.font_size = 36; _mic_icon.pixel_size = 0.0010
		_mic_icon.outline_size = 8; _mic_icon.modulate = Color(1.0, 0.3, 0.3); _mic_icon.no_depth_test = true
		_mic_icon.position = Vector3(0.0, -0.24, -0.8)
		camera.add_child(_mic_icon)
	if _mic_icon: _mic_icon.visible = off

## one haptic pulse on a hand, scaled by the Haptics comfort setting (Haptics.gd builds the vocabulary)
func haptic(side: String, amp: float, secs: float, freq := 0.0) -> void:
	var k := float(Settings.get_value("comfort", "haptics"))
	if k <= 0.0: return
	var c: XRController3D = left if side == "L" else right
	if c: c.trigger_haptic_pulse("haptic", freq, clamp(amp * k, 0.0, 1.0), secs, 0.0)

## the menu's 600 × 428 layout drawn at 1.4× into the 840 × 600 texture (sharp text, same arrangement)
func _scale_menu() -> void:
	var root = menu_panel.get("scene_node")
	if root is Control:
		(root as Control).scale = Vector2(1.4, 1.4)
		(root as Control).size = Vector2(600, 428)

func _menu_root_call(m: String) -> void:
	var root = menu_panel.get("scene_node")
	if root and root.has_method(m): root.call(m)

## a menu text field gained / lost focus → the keyboard comes up under the panel, tilted back toward my eyes / goes away
func _on_text_focus(on: bool) -> void:
	if on and menu_panel.visible:
		if not keyboard.visible:
			var t: Transform3D = menu_panel.global_transform
			keyboard.global_transform = Transform3D(t.basis * Basis(Vector3.RIGHT, deg_to_rad(-28.0)), t * Vector3(0, -0.42, 0.12))
			var kr = keyboard.get("scene_node")
			if kr and kr.has_method("reset"): kr.reset()
		keyboard.visible = true; keyboard.enabled = true
	else:
		keyboard.visible = false; keyboard.enabled = false

## one VR-keyboard key → the settings panel's SubViewport only (press + release), where the focused LineEdit takes it
func _kb_send(kc: int, uc: int) -> void:
	var vp = menu_panel.get_node_or_null("Viewport")
	if vp == null: return
	for down in [true, false]:
		var ev := InputEventKey.new(); ev.keycode = kc; ev.physical_keycode = kc; ev.unicode = uc; ev.pressed = down
		vp.push_input(ev)

## MENU SCROLL ON THE STICK (Zeke 10-29: "long menus must scroll while I point at them"): while the laser is ON the
## settings panel the right stick's up/down scrolls whatever overflows under it — and snap/smooth turn (the only thing on that stick)
## is off meanwhile, staying off until the stick comes back to centre (no snap the moment the laser slides off the panel)
const MENU_SCROLL_PX_S := 700.0           ## layout px per second at full deflection (a 428-px page ≈ 0.6 s)
var _menu_stick_block := false
func _menu_stick(delta: float) -> void:
	var on: bool = menu_panel.visible and pointer.enabled and pointer.last_target != null and pointer.last_target == menu_panel.get_node_or_null("StaticBody3D")
	var st: Vector2 = right.get_vector2("primary")
	var block: bool = on or (_menu_stick_block and st.length() > 0.2)
	if block != _menu_stick_block:
		_menu_stick_block = block; turn.enabled = not block
	if on and absf(st.y) > 0.15:                       # whatever overflows UNDER the laser: the page, an open list, the credits
		var root = menu_panel.get("scene_node")
		var at: Vector2 = pointer.last_target.global_to_viewport(pointer.last_collided_at)
		if root and root.has_method("scroll_at"): root.scroll_at(at, -st.y * MENU_SCROLL_PX_S * delta)

## FIRST-LAUNCH SETUP (friends-1103, world._open_setup): the settings panel in front of me with the setup wizard in it
func open_setup() -> void:
	set_menu(true)
	_menu_root_call("start_wizard_vr")

## Opens the settings panel ~1.0 m in front of the head, upright, facing you.
func set_menu(on: bool) -> void:
	if not on: _menu_root_call("close_transient")        # (10-29) an open dropdown / the keyboard don't outlive the panel
	if not on and menu_panel.visible:
		var root = menu_panel.get("scene_node")
		if root and root.has_method("wizard_on") and root.wizard_on() and Settings.setup_due(): Settings.setup_paused()
	menu_panel.visible = on
	menu_panel.enabled = on
	if not on: _on_text_focus(false)
	if on:
		var head := camera.global_transform
		var fwd := -head.basis.z; fwd.y = 0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
		var at := head.origin + fwd * 1.0 + Vector3(0, -0.12, 0)
		# its FRONT (+Z) must face me: looking_at(fwd) puts −Z away from my head (it was looking_at(−fwd) ⇒ I saw its BACK,
		# mirrored text — measured in a sim screenshot 10-26; nobody had opened it in VR before)
		menu_panel.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), at)

func _apply_settings() -> void:
	var smooth: bool = Settings.get_value("comfort", "turn_mode") == "smooth"
	turn.turn_mode = 2 if smooth else 1      # XRToolsMovementTurn.TurnMode SMOOTH / SNAP
	turn.step_turn_angle = float(Settings.get_value("comfort", "snap_angle"))
	turn.smooth_turn_speed = float(Settings.get_value("comfort", "smooth_turn_speed"))
	move.max_speed = float(Settings.get_value("comfort", "move_speed"))
	var tele: bool = Settings.get_value("comfort", "locomotion") == "teleport"
	move.enabled = not tele and _sit == null           # seated = no walking or teleporting away from your own body
	if teleport: teleport.enabled = tele and _sit == null
	vignette.visible = bool(Settings.get_value("comfort", "vignette"))
	# being solid to yourself is a FACT of the game (Zeke 10-22), not a setting — HAND_MASK always includes SELF_BODY
	display_name = Settings.get_value("profile", "name")

func get_pose() -> Dictionary:
	return {"head": camera.global_transform, "left": _palm_pose(0), "right": _palm_pose(1), "curl": curl(), "fbt": fbt_targets(),
		"gest": gestures.shown if gestures else [0, 0], "floor": global_position.y}   # floor = what MY avatar stands on (10-30 parity)

## the trackers' targets for my avatar (+ the waist tracker's standing height, for hip scaling); {} when none are on
func fbt_targets() -> Dictionary:
	var kf = kicker.foot_target if kicker else null              # a kick drives the right foot (unless a real tracker does)
	if fbt == null or fbt.targets.is_empty():
		return {"r_foot": kf} if kf is Vector3 else {}
	var t: Dictionary = fbt.targets.duplicate()
	if kf is Vector3 and not t.has("r_foot"): t["r_foot"] = kf
	if t.has("waist"): t["waist_rest_h"] = float(fbt.rest_y.get("waist", 0.0))
	return t

## the palm pose my avatar (and everyone else) sees: on the held object while it's blocked, else my real palm
func _palm_pose(i: int) -> Transform3D:
	var pp: XRController3D = palm_l if i == 0 else palm_r
	if _hand_on_obj[i] is Transform3D: return _hand_on_obj[i]
	if not palm_valid(i): return _untracked_palm(i)      # (bug pass 7) never the rig origin (= my FEET) — see _untracked_palm
	# (10-26, field test P0 "hands penetrate mugs before a delayed response"): the hand you SEE stops where the physics hand
	# stopped (a table, a mug, a wall) instead of sinking in — offset by how far the collision hand was held back from its
	# controller (BONELAB). Big gaps (> 30 cm: stuck behind a wall) show the real hand again.
	var c: XRController3D = left if i == 0 else right
	var ch = c.get_node_or_null("CollisionHand") if c else null
	if ch:
		var gap: Vector3 = (ch as Node3D).global_position - hand_target(i).global_position
		if gap.length() > 0.004 and gap.length() < 0.3:
			var t := pp.global_transform
			return Transform3D(t.basis, t.origin + gap)
	return pp.global_transform          # (in fallback mode _palm_follow_grip has already put it on the palm)

## PALM FALLBACK (10-25, Zeke's first headset run over Air Link → SteamVR): the avatar's hands sat frozen while the
## laser (aim pose) followed the controllers. Two causes: (1) the palm nodes asked for pose "palm" — Godot calls it
## "palm_pose", so they never tracked anywhere; (2) SteamVR (OpenXR 1.0) may offer no grip_surface / XR_EXT_palm_pose at all.
## If the aim pose tracks but the palm never does, the palm nodes are DRIVEN from the GRIP pose instead — corrected per
## the spec (OpenXR 1.1 §standard pose identifiers): grip and grip_surface share +X (⟂ palm: out of the LEFT palm, into
## the RIGHT), but grip −Z runs through the closed fingers' tube (along the handle, little finger → thumb) while
## grip_surface −Z is the straightened index finger ⇒ a rotation about X (XR Tools' measured table: −60° Touch/Touch
## Plus/Pro, −40° Pico, −45° otherwise), and the origin moves from the handle centre out onto the palm surface.
const GRIP_PALM_OFS := 0.02
var _palm_from_grip := false
var _xr_age := 0.0
var _diag_next := 2.0
static func grip_to_palm(left_hand: bool, profile: String) -> Transform3D:
	var a := -45.0
	if "touch" in profile: a = -60.0
	elif "pico" in profile: a = -40.0
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(a)), Vector3(-GRIP_PALM_OFS if left_hand else GRIP_PALM_OFS, 0, 0))

## (bug pass 1, 10-27) PER-HAND, EVERY FRAME: a palm with no valid pose of its own takes the grip's (rotated onto the palm)
## even before the permanent switch below — during a slow VR boot the palm nodes sat at the rig origin (the player's FEET)
## for many seconds, and trigger grabs searched there. OpenXR's rule (XR_SPACE_LOCATION_*_VALID_BIT; Unity XRI
## isTracked, SteamVR bPoseIsValid): never use a pose the runtime hasn't marked valid.
func _palm_follow_grip() -> void:
	_hand_targets()
	for i in 2:
		var pc: XRController3D = palm_l if i == 0 else palm_r
		if not _palm_from_grip and pc.get_has_tracking_data(): continue
		var g: XRController3D = grip_l if i == 0 else grip_r
		if not g.get_has_tracking_data() and not _palm_from_grip: continue
		var tr = XRServer.get_tracker(g.tracker)
		pc.transform = g.transform * grip_to_palm(i == 0, str(tr.profile) if tr else "")

## ★ PHYSICS HAND ON THE VISIBLE PALM (10-30, Zeke 10-29: "I grab ~4 INCHES away from the cube and it floats in my hand
## at that gap", "the ball's grab zone is NOT WHERE THE BALL IS", "grabbing the actual ball grabs NOTHING"). ROOT CAUSE:
## the controller node that carries XR Tools' CollisionHand tracks the AIM pose (pose = "aim", for the laser); every hand
## anyone SEES is drawn at the PALM pose. Everything physical was placed from the aim point by FIXED guesses: the collision
## hand's origin AT the aim point, its palm box at aim × (0, −5, +11) cm, and the grab sphere at aim × (∓2, −5, +10) cm
## (FunctionPickup is an XRToolsHandPalmOffset — XR Tools' 2020 Oculus-runtime table, "fairly unreliable now for many
## headsets"). Where the aim point sits relative to the hand is the RUNTIME's choice — so on a runtime whose aim isn't that
## table, the grab sphere sits ~11 cm (4.4 in) off the palm: things there are grabbed + held at that gap, things touching
## the palm are not (harness xr_palmgrab A: exactly that, measured). The [xr] boot diag now logs this runtime's aim-from-grip.
## (The harness never saw it: its simulated controllers reported aim == grip, and suites were tuned to that — Monado's
## remote driver now takes REMOTE_AIM_OFS to model other runtimes; xr_palmgrab runs both.) FIX (BONELAB / Hurricane VR:
## one physics hand on the tracked hand pose — the grab origin, the colliders and the drawn hand are the same object): the collision hand — and
## with it the grab sphere, the press/touch volumes and held objects — targets PalmTarget, a child of the GRIP controller
## held at grip→palm (grip_to_palm in fallback mode, the runtime's own grip⁻¹·palm otherwise; a RIGID offset, so it is
## never a frame late). It's XR Tools' lowest-priority target override: climbing handles (0) and grab-point snaps (100)
## still win. A hand with no valid pose keeps following the aim controller as before (offline bots + tests drive that).
const PALM_TARGET_PRIORITY := -1000
var _palm_tgt := [null, null]
var _palm_tgt_on := [false, false]
## where hand i's collision hand sits when nothing blocks it (the palm target, or the aim controller when that's off)
func hand_target(i: int) -> Node3D:
	if _palm_tgt_on[i] and _palm_tgt[i] and is_instance_valid(_palm_tgt[i]): return _palm_tgt[i]
	return left if i == 0 else right

func _hand_targets() -> void:
	for i in 2:
		var t: Node3D = _palm_tgt[i]
		var c: XRController3D = left if i == 0 else right
		var ch = c.get_node_or_null("CollisionHand") if c else null
		if t == null or ch == null: continue
		var g: XRController3D = grip_l if i == 0 else grip_r
		var pc: XRController3D = palm_l if i == 0 else palm_r
		if not _palm_from_grip and pc.get_has_tracking_data() and g.get_has_tracking_data():
			t.transform = g.transform.affine_inverse() * pc.transform        # the runtime's own palm, held rigidly on the grip
		else:
			var tr = XRServer.get_tracker(g.tracker)
			t.transform = grip_to_palm(i == 0, str(tr.profile) if tr else "")
		var on: bool = g.get_has_tracking_data()
		if on == _palm_tgt_on[i]: continue
		_palm_tgt_on[i] = on
		if on: ch.add_target_override(t, PALM_TARGET_PRIORITY)
		else: ch.remove_target_override(t)

## a hand whose palm pose can be trusted: its own palm pose, or the grip pose it falls back on, is tracked. A hand with
## neither is NOWHERE (its nodes sit at the rig origin) — nothing may be grabbed, carried or pulled from there.
func palm_valid(i: int) -> bool:
	var pc: XRController3D = palm_l if i == 0 else palm_r
	var g: XRController3D = grip_l if i == 0 else grip_r
	if pc == null or g == null: return false
	return (pc.get_has_tracking_data() and not _palm_from_grip) or g.get_has_tracking_data()

## (bug pass 7, 10-28) A hand with NO valid pose (neither palm nor grip: the first seconds of a slow VR boot before the
## controllers wake, a controller asleep / out of battery / lost) used to be drawn — on my avatar, in the mirror and for
## EVERYONE ELSE through get_pose() — wherever its palm node sat: the rig origin, i.e. AT MY FEET (pass 1 fixed only the
## tracked-grip-but-no-palm case). How others do it: OpenXR says never use a pose without its VALID bit; Unity XRI hides
## or rests untracked hands (isTracked); VRChat/Rec Room drop an untracked controller's hand to the side. Here: a hand
## that never tracked rests at the side; one that LOSES tracking holds its last pose (in my body frame, so it walks with
## me) for 0.3 s — a blink of lost tracking doesn't jump — then glides to the side over 0.4 s.
## Rest pose (anthropometry, Drillis & Contini 1966 segment ratios of stature H: eye 0.936 H, wrist 0.485 H, fingertip
## 0.377 H ⇒ palm centre ≈ 0.45 H ≈ 0.48 × eye height below the eyes; palm beside the thigh ≈ 0.11 H out from the midline).
const REST_DOWN := 0.52            ## × eye height (eyes above the rig floor) — palm centre below the eyes, arm hanging
const REST_SIDE := 0.115           ## × eye height — out from the midline
const LOST_HOLD_MS := 300
const LOST_GLIDE_MS := 400
var _lost_ms := [-1, -1]           ## when the hand last stopped having a valid pose (-1 = valid now)
var _last_rel := [null, null]      ## its last valid palm pose in my body frame (null = it never had one)
func _body_frame() -> Transform3D:
	var f := -camera.global_basis.z; f.y = 0.0
	if f.length() < 0.05: f = -global_basis.z; f.y = 0.0
	if f.length() < 0.05: f = Vector3.FORWARD
	return Transform3D(Basis.looking_at(f.normalized(), Vector3.UP), camera.global_position)
func _rest_palm(i: int) -> Transform3D:
	var eye_h: float = clampf(camera.global_position.y - global_position.y, 0.9, 2.1)    # the rig origin is the floor
	# palm frame (grip_surface): fingers along −Z (hanging ⇒ Z up), +X out of the LEFT palm / into the right (⇒ both +x)
	var b := Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP)
	return _body_frame() * Transform3D(b, Vector3((-1.0 if i == 0 else 1.0) * REST_SIDE * eye_h, -REST_DOWN * eye_h, 0.0))
func _untracked_palm(i: int) -> Transform3D:
	var rest := _rest_palm(i)
	if not (_last_rel[i] is Transform3D): return rest
	if int(_lost_ms[i]) < 0: _lost_ms[i] = Time.get_ticks_msec()     # asked before _track_validity saw it go (physics-time callers)
	var w := clampf(float(Time.get_ticks_msec() - int(_lost_ms[i]) - LOST_HOLD_MS) / LOST_GLIDE_MS, 0.0, 1.0)
	return (_body_frame() * (_last_rel[i] as Transform3D)).interpolate_with(rest, w * w * (3.0 - 2.0 * w))
func _track_validity() -> void:
	for i in 2:
		if palm_valid(i):
			_lost_ms[i] = -1
			_last_rel[i] = _body_frame().affine_inverse() * (palm_l if i == 0 else palm_r).global_transform
		elif int(_lost_ms[i]) < 0: _lost_ms[i] = Time.get_ticks_msec()

var _aim_since_ms := -1
## (night-1103) a palm pose that HAS tracking data but never moves = stale: since client-load-1102 builds the world under the
## loading cover, the rig appears ~20 s after the XR session started and a runtime without a palm pose (SteamVR; the sim) had
## left one old palm sample — has_tracking_data true, so the fallback above never engaged and the avatar hands, the physics
## hands and the grab zones stayed where they spawned while the laser moved (xr/body/mech/menu/web/touch… in the integration
## regress; Zeke's 10-25 "frozen hands"). Stale = the aim moved ≥ 5 cm while the palm's pose stayed exactly the same.
var _stale_palm: Array = [null, null]
var _stale_aim0: Array = [Vector3.ZERO, Vector3.ZERO]
func _palm_stale(i: int) -> bool:
	var a: Vector3 = (left if i == 0 else right).transform.origin
	var p: Transform3D = (palm_l if i == 0 else palm_r).transform
	if _stale_palm[i] == null or not p.is_equal_approx(_stale_palm[i]):
		_stale_palm[i] = p; _stale_aim0[i] = a; return false
	return a.distance_to(_stale_aim0[i]) >= 0.05

func _palm_watch(delta: float) -> void:
	_xr_age += delta
	# the permanent "this runtime has no palm pose" decision waits 2 s of WALL CLOCK after the aim pose first tracks (it was
	# 2 s of game time: at the 1–6 fps of a VR boot that's many real seconds — bug pass 1)
	if _aim_since_ms < 0 and left.get_has_tracking_data(): _aim_since_ms = Time.get_ticks_msec()
	if not _palm_from_grip and _aim_since_ms >= 0 and Time.get_ticks_msec() - _aim_since_ms > 2000 \
			and (not palm_l.get_has_tracking_data() or _palm_stale(0) or _palm_stale(1)):
		_palm_from_grip = true
		palm_l.pose = "_grip_fallback"; palm_r.pose = "_grip_fallback"      # no such pose ⇒ XR leaves them to me
		print("[xr] no palm pose from this runtime — avatar hands follow the GRIP pose (rotated onto the palm) instead")
	_palm_follow_grip()
	_track_validity()
	if _xr_age < 60.0 and _xr_age >= _diag_next:      # first minute of every session: what the runtime actually gives us
		_diag_next += 5.0
		var lt = XRServer.get_tracker("left_hand"); var rt = XRServer.get_tracker("right_hand")
		print("[xr] t=%.0f aim L/R %s/%s palm L/R %s/%s (fallback %s) profile %s | stick L %s R %s | move %s body %s on_ground %s | trig %.2f grip %.2f" % [
			_xr_age, left.get_has_tracking_data(), right.get_has_tracking_data(), palm_l.get_has_tracking_data(), palm_r.get_has_tracking_data(),
			_palm_from_grip, lt.profile if lt else "-", left.get_vector2("primary"), right.get_vector2("primary"),
			move.enabled, body.enabled, body.on_ground, right.get_float("trigger"), right.get_float("grip")])
		if right.get_has_tracking_data() and grip_r.get_has_tracking_data():
			# (10-30) THIS runtime's aim pose seen from its grip pose — the number the old aim-pose hand depended on
			# (XR Tools' Touch table ≈ aim at (−2, −6, −9) cm, 60°; harness xr_palmgrab A/B covers both ends)
			var ag: Transform3D = grip_r.transform.affine_inverse() * right.transform
			print("[xr] aim-from-grip R: (%.1f, %.1f, %.1f) cm, %.0f° | grab point ↔ visible palm %.1f cm" % [ag.origin.x * 100,
				ag.origin.y * 100, ag.origin.z * 100, rad_to_deg(ag.basis.get_rotation_quaternion().get_angle()),
				_pickup(1).global_position.distance_to(_palm_pose(1).origin) * 100 if _pickup(1) else -1.0])

## ---------- FULL TOUCH INPUT (10-25) — the ONE API gameplay/superpowers read ----------
## input_state("left"|"right"|0|1) -> Dictionary, every value the controller gives (Quest Touch / Touch Plus / Pro,
## Index, Pico — whatever profile the runtime picked; missing inputs read false/0):
##   trigger 0..1 · trigger_click · trigger_touch (finger resting on it) · grip 0..1 · grip_click
##   stick Vector2 · stick_click · stick_touch (thumb resting on the stick) · thumbrest_touch
##   ax / ax_touch (A right, X left) · by / by_touch (B right, Y left) · menu (left menu button)
##   thumb_down (thumb on ANY surface: stick, A/X, B/Y, thumbrest) · index_down (finger on the trigger or pulling)
##   tracked (pose valid) · profile (the OpenXR interaction profile path in use)
## Edges: signal xr_input(side, name, pressed) for every bool above (names as in the dict), plus the old
## XRController3D button_pressed/released (action names) which XR Tools and this rig keep using.
signal xr_input(side: String, name: String, pressed: bool)
const XR_NAMES := {"trigger_click": "trigger_click", "trigger_touch": "trigger_touch", "grip_click": "grip_click",
	"primary_click": "stick_click", "primary_touch": "stick_touch", "thumbrest_touch": "thumbrest_touch",
	"ax_button": "ax", "ax_touch": "ax_touch", "by_button": "by", "by_touch": "by_touch", "menu_button": "menu"}
func input_state(side) -> Dictionary:
	var c: XRController3D = left if (side is int and side == 0) or str(side).begins_with("l") else right
	var tr = XRServer.get_tracker(c.tracker)
	var st := {"trigger": c.get_float("trigger"), "grip": c.get_float("grip"), "stick": c.get_vector2("primary"),
		"tracked": c.get_has_tracking_data(), "profile": str(tr.profile) if tr else ""}
	for a in XR_NAMES: st[XR_NAMES[a]] = c.is_button_pressed(a)
	st["thumb_down"] = st.stick_touch or st.thumbrest_touch or st.ax_touch or st.by_touch or st.ax or st.by or st.stick_click
	st["index_down"] = st.trigger_touch or st.trigger > 0.05
	return st

## finger curl for my avatar + everyone else: (left grip, left trigger, right grip, right trigger)
## while a hand HOLDS something, its fingers take the object's shape (prop.hand_curl — grip points / size), not the triggers
## REAL FINGER PLACEMENT (10-25): on controllers with capacitive sensors (Touch family, Index, Pico) the index channel
## follows the finger — off the trigger = pointing (0), resting on it = wrapped around it (0.4), pulling = 0.4→1.
## Without touch sensors it stays the raw trigger. Thumb: thumb_curl() (own avatar; other people derive it).
func _has_touch_sensors(c: XRController3D) -> bool:
	var tr = XRServer.get_tracker(c.tracker)
	var pf := str(tr.profile) if tr else ""
	return "touch" in pf or "index" in pf or "pico" in pf

func _index_curl(c: XRController3D) -> float:
	var t := c.get_float("trigger")
	if not _has_touch_sensors(c): return t
	return 0.4 + 0.6 * t if (c.is_button_pressed("trigger_touch") or t > 0.02) else 0.0

## thumb curl per hand: on a surface (stick / A / B / X / Y / thumbrest) = down across the controller, else lifted
func thumb_curl() -> Vector2:
	var o := Vector2(-1, -1)        # -1 = no sensor: avatar_body derives it from grip + trigger as before
	for i in 2:
		var c: XRController3D = left if i == 0 else right
		var pk = _pickup(i)
		if pk and is_instance_valid(pk.picked_up_object): continue      # holding: the object's shape decides (hand_curl)
		if _has_touch_sensors(c): o[i] = 0.75 if input_state(i).thumb_down else 0.1
	return o

func curl() -> Vector4:
	var c := Vector4(left.get_float("grip"), _index_curl(left), right.get_float("grip"), _index_curl(right))
	for i in 2:
		var pk = _pickup(i)
		var obj = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		if obj and obj.has_method("hand_curl"):
			var hc: Vector2 = obj.hand_curl(pk)
			if i == 0: c.x = hc.x; c.y = hc.y
			else: c.z = hc.x; c.w = hc.y
	return c

## A short message floating in front of your eyes for a few seconds.
var _notice: Label3D
func show_notice(t: String) -> void:
	if not _notice:
		_notice = Label3D.new(); _notice.font_size = 40; _notice.pixel_size = 0.0012
		_notice.outline_size = 8; _notice.modulate = Color(1, 0.85, 0.5); _notice.no_depth_test = true
		_notice.position = Vector3(0, -0.12, -0.9)
		camera.add_child(_notice)
	_notice.text = t; _notice.visible = true
	await get_tree().create_timer(3.5).timeout
	if _notice and _notice.text == t: _notice.visible = false

## Touch: when one of my hands meets another player's hand — high-five, fist-bump, a tap — I feel
## a buzz and hear a slap whose loudness follows how hard we hit. They detect the same contact on
## their side from their own view, so both people feel it. (Grabbing/holding hands = with avatars.)
## PHYSICS HOLD visuals (prop.gd): a held thing that's blocked (table, wall) or too heavy to follow stays where
## physics puts it — my hand stays ON it, a faint ghost shows where my real hand is (BONELAB), and I feel a
## strain rumble when I'm at the limit of my strength.
var _ghosts: Array[MeshInstance3D] = []
var _hand_on_obj := [null, null]                ## where my avatar's hand should be drawn while a held thing is blocked
var _strain_t := [0.0, 0.0]
func _hold_visuals(delta: float) -> void:
	for i in 2:
		if i >= _hand_boxes.size(): return
		var h: XRController3D = left if i == 0 else right
		var ch = h.get_node_or_null("CollisionHand")
		var box := _hand_boxes[i]
		if ch == null: continue
		if _ghosts.size() <= i:
			var g := MeshInstance3D.new(); g.mesh = box.mesh
			var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.7, 0.85, 1.0, 0.22)
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			g.material_override = gm; g.visible = false; ch.add_child(g); Solid.decor(g)
			_ghosts.append(g)
		var pk = _pickup(i)
		var obj = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		var apart: bool = obj != null and obj.get("phys_hold") == true and obj.hold_gap > 0.04
		if apart:
			var pose: Transform3D = obj.hand_pose_for(pk)
			box.global_transform = pose * pk.transform.affine_inverse()       # the hand sits on the object at its grip
		elif box.transform != Transform3D():
			box.transform = Transform3D()
		_ghosts[i].visible = apart                                          # (also with an avatar: its hand goes onto the object, #10)
		# where the controller WOULD be if the hand were on the object at its grip, then my palm relative to that controller
		# (the CollisionHand is TOP-LEVEL: compose with GLOBAL poses — bug sweep 4 #1: a local-frame mix threw the hand to the origin)
		# virtual palm = (pickup on the object) × (pickup→hand target when unblocked: the collision hand sits ON its target —
		#                the palm since 10-30) × (target→palm, both live; ≈ identity) — not via the blocked collision hand (sweep 5 #9)
		var palm_rel: Transform3D = hand_target(i).global_transform.affine_inverse() * (palm_l if i == 0 else palm_r).global_transform
		_hand_on_obj[i] = (obj.hand_pose_for(pk) * pk.transform.affine_inverse() * palm_rel) if apart else null
		var strain: float = obj.strain if obj != null and obj.get("strain") != null else 0.0
		_strain_t[i] -= delta
		if strain > 0.0 and _strain_t[i] <= 0.0:
			_strain_t[i] = 0.12
			haptic("L" if i == 0 else "R", 0.08 + 0.22 * strain, 0.05, 60.0)

## STANDING ON A PROP (10-27, spec §6 "the seesaw rotates around unexpected axes when walked on"): my own body segments
## (self_body / the fitted avatar's legs + feet, SELF_BODY) are KINEMATIC and props collide with them — so the feet I
## stand on a plank with sank into it as it tipped and shoved it with infinite mass, against its hinge: measured in the
## sim 10-27, the seesaw's pivot was forced 10 cm off the fulcrum and past its 16° stop. What holds me up is the PlayerBody
## and what presses down is my weight (Strength.push_props, m·g once per step) — the thing under my feet must not ALSO
## be plowed by my legs. So the prop I'm standing on ignores my body segments until I step off it.
var _stood_on: RigidBody3D = null
func _stand_exceptions() -> void:
	var g = body.ground_node if body and body.on_ground else null
	var now: RigidBody3D = g as RigidBody3D if g is RigidBody3D and "prop_id" in g else null
	if now == _stood_on: return
	for b in _self_solids():
		if _stood_on and is_instance_valid(_stood_on): b.remove_collision_exception_with(_stood_on)
		if now: b.add_collision_exception_with(now)
	_stood_on = now

func _self_solids() -> Array:
	var out := []
	if self_body and self_body.collision_layer != 0: out.append(self_body)
	var ph = own_body.get("physique") if own_body and is_instance_valid(own_body) else null
	if ph and ph.get("segs"):
		for n in ph.segs: if (ph.segs[n].body as CollisionObject3D).collision_layer == Layers.SELF_BODY: out.append(ph.segs[n].body)
	return out

## (bug pass 2 #1, xr/hold H2 "two held cans pass through each other"): a hand holding something PHYSICALLY (prop.gd hold)
## is excepted from that object, so its kinematic collision hand sat INSIDE its own can — and, still solid to the OTHER
## held can and the other hand, acted as an infinite-mass wall inside the pair: each hand reached through its own can and
## pressed the other one, so the two cans were squeezed into each other by 3–5 cm (Jolt contact pairs, measured) and
## jittered. Boneworks / Hurricane VR / Alyx: the hand + its held object are ONE dynamic system joined by a force-limited
## joint — the held object does the colliding, nothing kinematic presses on held things (HVR: DisableHandCollision while
## held). So while a hand holds a physical prop, its collision hand stops meeting other held things and my other hand;
## the held object (HOLD_MASK: HELD + MY_HANDS) meets them instead. Empty hands are unchanged (H1, H3).
const HOLDING_DROP := Layers.HELD | Layers.MY_HANDS
func _holding_hand_masks() -> void:
	for i in 2:
		var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
		if ch == null: continue
		var pk = _pickup(i)
		var o = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		var phys: bool = o != null and o.get("phys_hold") == true
		var want: int = (Layers.HAND_MASK & ~HOLDING_DROP) if phys else Layers.HAND_MASK
		if ch.collision_mask != want: ch.collision_mask = want

## ★ LEFT-HAND "GRAB MEMORY" (Zeke 10-29: "there's some type of memory when I grab things — I grab thin air and an
## arrow / the bow / the boat comes flying across the temple at me, glasses break, then 'it slipped out'"). ROOT CAUSE:
## XR Tools' FunctionPickup keeps `_object_in_grab_area` (filled by its grab Area3D's enter/exit) and picks the CLOSEST
## entry within MAX_GRAB_DISTANCE2 = 1 000 000 m². Four of our paths APPEND objects by hand (the quiver's teleported
## arrow, the web power's trigger grab, the web catch, chess) — an object that never physically ENTERED the area never
## EXITS it, so it stays in the list forever; the next grip anywhere "grabs" it from across the world and the hold spring
## drags it to the hand (smashing whatever is in the way) until the slip rule lets go. FIX: every physics tick drop any
## entry that is gone, or not overlapping the grab area AND farther than GRAB_MEMORY_M from the hand (held = kept).
const GRAB_MEMORY_M := 0.6
const PALM_GRAB_M := 0.12            ## grab sphere radius around the PALM (10-30: the sphere now sits ON the palm you see — _hand_targets)
var grab_memory_pruned := 0                      ## (tests) stale entries removed
func _prune_grab_memory() -> void:
	for i in 2:
		var pk = _pickup(i)
		if pk == null: continue
		# (10-29 tried moving ONLY the grab sphere onto the palm: a held can then sat away from the collision hand, xr/hold
		# H3. 10-30: the collision hand moves WITH it — the whole hand rides the palm pose, see _hand_targets.)
		var area: Area3D = pk.get("_grab_area")
		var list: Array = pk._object_in_grab_area
		for o in list.duplicate():
			var drop := not is_instance_valid(o)
			if not drop and o != pk.picked_up_object:
				var inside := area != null and o is PhysicsBody3D and area.overlaps_body(o)
				drop = not inside and (o as Node3D).global_position.distance_to(pk.global_position) > GRAB_MEMORY_M
			if drop:
				list.erase(o); grab_memory_pruned += 1

## (10-30) IRIS GIVES WAY TO A HAND — her bot moves herself (rig_iris/iris_body: "touching never shoves, pushing does",
## measured against MY hand's pose as it reaches her). Since my collision hand rides the palm, her eye + clamps (solid
## REMOTE_HAND bodies to me, infinite mass) would stop my hand AT her surface, the palm I report would stop there too, and
## she could never be pushed at all (harness xr/touch E2/P1). So my collision hands pass into HER bodies (only hers —
## other players' hands + bodies stay solid) and she does the giving way, as she did before.
func _iris_hand_exceptions() -> void:
	var ir = Net.iris_remote() if Net.has_method("iris_remote") else null
	if ir == null or not is_instance_valid(ir) or ir.get("iris") == null: return
	var ib = ir.iris
	var bodies := []
	for g in ["touch_target", "remote_hand"]:
		for b in get_tree().get_nodes_in_group(g):
			var av = b.get_meta("avatar", null)
			if b is PhysicsBody3D and (av == ib or av == ir): bodies.append(b)        # her eye + clamps (iris_body) + her copy's hand bodies
	var ec = ir.get("_iris_eye_col")
	if ec is PhysicsBody3D and is_instance_valid(ec): bodies.append(ec)                   # (remote_avatar's solid copy of her eye)
	for h in [left, right]:
		var ch = h.get_node_or_null("CollisionHand")
		if ch == null: continue
		var ex: Array = ch.get_collision_exceptions()
		for b in bodies: if not ex.has(b): ch.add_collision_exception_with(b)

func _physics_process(delta: float) -> void:
	_prune_grab_memory()
	_iris_hand_exceptions()
	_holding_hand_masks()
	_palm_follow_grip()
	_slime_follow()
	_cloth_follow()
	_dummy_follow()
	_quiver_update()
	_stand_exceptions()
	_auto_nock()
	_hold_visuals(delta)
	# what I'm carrying slows me (Strength)
	var held_kg := 0.0
	var counted := []                                              # a two-handed object counts once (sweep 5 #6)
	for h in [left, right]:
		var pk = h.find_child("FunctionPickup", true, false)
		if pk and pk.get("picked_up_object") and is_instance_valid(pk.picked_up_object) and pk.picked_up_object is RigidBody3D and pk.picked_up_object.get("jointed") != true and not pk.picked_up_object in counted:
			counted.append(pk.picked_up_object); held_kg += pk.picked_up_object.mass
	move.max_speed = float(Settings.get_value("comfort", "move_speed")) * (Strength.carry_slow(self, held_kg) if held_kg > 0.0 else 1.0)
	var tele: bool = Settings.get_value("comfort", "locomotion") == "teleport"
	move.enabled = not tele and _sit == null          # seated: no walking/teleporting away from your own body
	if teleport: teleport.enabled = tele and _sit == null
	for h in [left, right]:
		var ch = h.get_node_or_null("CollisionHand")
		if not ch: continue
		var p: Vector3 = ch.global_position
		if not _speed.has(h): _speed[h] = TouchGrade.Speed.new()
		if delta > 0.0: _hand_vel[h] = (_speed[h] as TouchGrade.Speed).add(delta, p)     # windowed: see TouchGrade.Speed
		_prev_pos[h] = p
		# TOUCH GRADES (Zeke 10-26: a tap must not sound like I'm hurting someone): every hand I meet — another player's,
		# Iris's clamps, Iris's EYE (group touch_target, meta touch_r) — is graded by closing speed, slide, hand part, time
		var hi: int = 0 if h == left else 1
		for rh in get_tree().get_nodes_in_group("remote_hand") + get_tree().get_nodes_in_group("touch_target"):
			var key: int = rh.get_instance_id() * 2 + hi
			var rr: float = float(rh.get_meta("touch_r", 0.0))
			# (10-31, Zeke 10-28 23:16 "at ~4 in from your hand it says TOUCHING + rub buzzes"; "holding your hand sounds like
			# RUBBING, shaking it like little TAPS"): Iris's clamps were graded as HANDS — centre to centre at 14 cm — though a
			# clamp is a 3.5 cm sphere ⇒ a touch fired ~10 cm before the hands met. A clamp is a SURFACE (its sphere, like her
			# eye). Her remote copy's own two hand bodies sit on the same clamps: skipped, or one touch played twice.
			var av0 = rh.get_meta("avatar", null)
			if rh.has_meta("iris_hand"):
				if av0 != null and av0.get("iris") != null: continue          # her copy's duplicate L/R bodies (iris_body has the 4 real ones)
				rr = 0.035
				var plug: String = ["L", "R", "U", "D"][clampi(int(rh.get_meta("index", 0)), 0, 3)]
				if _iris_hand[hi] == plug:                                      # I'm HOLDING this clamp: a grip, not touches —
					_contacts[key] = {"t": 0.0, "next": 1e9}                    # no taps/rubs while held; after letting go it
					continue                                                    # must come apart before it can arrive again
			# (10-30) a SURFACE (Iris's eye / clamps, touch_r > 0) is touched where my palm COLLIDER meets it, not where the
			# palm centre is: since the collision hand rides the palm, an edge-first tap is stopped by the hand's edge ~5 cm
			# before the palm centre gets there (harness xr/body T1). Hand↔hand stays centre to centre.
			var q: Vector3 = _palm_box_closest(ch, rh.global_position) if rr > 0.0 else p
			var d: float = q.distance_to(rh.global_position) - rr
			var on_d: float = 0.14 if rr == 0.0 else 0.015           # (hand↔hand: centres; hand↔surface: my palm collider to it)
			var rv: Vector3 = Vector3.ZERO
			var av = rh.get_meta("avatar", null)
			if av and rh.has_meta("index") and "hand_vel" in av: rv = av.hand_vel[int(rh.get_meta("index"))]
			var vrel: Vector3 = _hand_vel.get(h, Vector3.ZERO) - rv
			var n: Vector3 = (rh.global_position - q).normalized()
			var vn: float = vrel.dot(n); var vt: float = (vrel - n * vn).length()
			var mid: Vector3 = (p + rh.global_position) * 0.5 if rr == 0.0 else rh.global_position - n * rr
			if d < on_d and not _contacts.has(key):
				var area: String = TouchGrade.area_of(int(gestures.shown[hi]) if gestures else 0)
				var gr: String = TouchGrade.arrival(maxf(vn, 0.0), area)
				_contacts[key] = {"t": 0.0, "next": 0.0}
				_touch_fx(hi, gr, maxf(vn, 0.0), mid, area)
			elif _contacts.has(key):
				if d > on_d + 0.04: _contacts.erase(key)
				else:
					var c: Dictionary = _contacts[key]
					c.t = float(c.t) + delta; c.next = float(c.next) - delta
					if TouchGrade.is_caress(vt, vn, float(c.t)) and float(c.next) <= 0.0:
						c.next = 0.35; _touch_fx(hi, "caress", vt, mid, "palm")

## the point of hand `ch`'s palm collider (its box, in the collision hand) nearest `pt` — the hand's own surface
var _palm_cs := {}
func _palm_box_closest(ch: Node3D, pt: Vector3) -> Vector3:
	var cs: CollisionShape3D = _palm_cs.get(ch)
	if cs == null or not is_instance_valid(cs):
		for n in ch.get_children(true): if n is CollisionShape3D and n.name == "Palm": cs = n
		_palm_cs[ch] = cs
	if cs == null or not (cs.shape is BoxShape3D): return ch.global_position
	var t: Transform3D = cs.global_transform
	var l: Vector3 = t.affine_inverse() * pt
	var he: Vector3 = (cs.shape as BoxShape3D).size * 0.5
	return t * Vector3(clampf(l.x, -he.x, he.x), clampf(l.y, -he.y, he.y), clampf(l.z, -he.z, he.z))

var touch_log: Array = []           ## tests + me: the last graded touches {grade, v, area}
var touch_count := 0                ## (tests, 10-31) every graded touch ever played
func _touch_fx(hi: int, grade: String, v: float, at: Vector3, area: String) -> void:
	var fl: Dictionary = TouchGrade.feel(grade, v)
	haptic("L" if hi == 0 else "R", float(fl.amp), float(fl.dur))       # respects Comfort ▸ Haptics
	TouchGrade.play_at(get_parent(), at, grade, v)
	touch_count += 1
	touch_log.append({"grade": grade, "v": snappedf(v, 0.01), "area": area, "hand": hi, "sound": str(fl.sound), "db": snappedf(float(fl.db), 0.1), "amp": float(fl.amp)})
	if touch_log.size() > 20: touch_log.pop_front()

## My own avatar, fitted into a physical body (BONELAB-style). Not drawn yet (needs first-person head
## hiding / a mirror) — but its segments are real: my hands stop on my own chest and legs, props
## bounce off my arms and legs. Falls back to the generic self_body when no avatar is chosen.
func _rebuild_own_body() -> void:
	if own_body: own_body.queue_free(); own_body = null
	var aid := str(Settings.get_value("profile", "avatar"))
	for hb in _hand_boxes: hb.visible = true
	if aid == "":
		self_body.process_mode = Node.PROCESS_MODE_INHERIT; self_body.collision_layer = Layers.SELF_BODY
		return
	own_body = Node3D.new(); own_body.set_script(load("res://scripts/avatar_body.gd"))
	own_body.top_level = true; own_body.is_self = true
	add_child(own_body)
	own_body.arm_scale = float(Settings.get_value("profile", "arm_scale"))
	if own_body.setup(aid, float(Settings.get_value("profile", "height_m"))):
		self_body.process_mode = Node.PROCESS_MODE_DISABLED; self_body.collision_layer = 0
		for hb in _hand_boxes: hb.visible = false
		print("[body] my physical body: ", own_body.physique.describe())

## pen tip 6 cm past the right controller; snaps onto a surface it touches (paint the canvas, a wall…)
func _pen_tip() -> Vector3:
	var t := right.global_transform
	var tip := t * Vector3(0, 0, -0.06)
	var q := PhysicsRayQueryParameters3D.create(t * Vector3(0, 0, -0.02), t * Vector3(0, 0, -0.09), Layers.WORLD | Layers.PROPS)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position + hit.normal * (Build.pen_width * 0.5 + 0.002) if not hit.is_empty() else tip

## head inside a wall / column ⇒ fade to black (you can't peek through geometry, and it isn't sickening)
func _fade_in_walls(delta: float) -> void:
	if _wall_fade == null:
		_wall_fade = MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(0.6, 0.6); _wall_fade.mesh = q
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(0, 0, 0, 0)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.no_depth_test = true; m.render_priority = 127
		_wall_fade.material_override = m; _wall_fade.position = Vector3(0, 0, -0.06); _wall_fade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		camera.add_child(_wall_fade); Solid.decor(_wall_fade)
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.09
	q.shape = sp; q.transform = Transform3D(Basis(), camera.global_position); q.collision_mask = Layers.WORLD
	var inside := not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
	var m: StandardMaterial3D = _wall_fade.material_override
	m.albedo_color.a = move_toward(m.albedo_color.a, 1.0 if inside else 0.0, delta * 6.0)
	_wall_fade.visible = m.albedo_color.a > 0.01

## HEIGHT (Comfort tab): "I'm sitting" lifts my view to my standing height; "I'm standing" uses my real
## height; "Measure me" sets my profile height from where my eyes are right now (eyes ≈ 93.5 % of height).
func calibrate(mode: String) -> void:
	match mode:
		"seated": body.calibrate_player_height(); show_notice("Seated mode — your view is at your standing height")
		"standing":
			# (10-30, Zeke 10-29: crouched forever after a re-mount) "I'm standing" = I am standing up straight RIGHT NOW:
			# the saved floor calibration if it agrees with that (±8 cm), else re-baseline the view to my standing eye height
			# (a floor the runtime brought back wrong after the headset came off). Session-only — Calib saves a new floor.
			var fo := float(Settings.get_value("comfort", "floor_offset_m"))
			var want: float = headset.stand_eye() if headset else float(Settings.get_value("profile", "height_m")) * 0.935
			if absf(camera.position.y + fo - want) <= 0.08:
				body.player_height_offset = fo; show_notice("Standing — your real height")
			else:
				body.player_height_offset = want - camera.position.y
				show_notice("Standing — view reset to your standing height (%+.0f cm)" % ((body.player_height_offset - fo) * 100.0))
		"measure":
			var h := snappedf(camera.position.y / 0.935, 0.01)
			if h > 1.0 and h < 2.4:
				Settings.set_value("profile", "height_m", h); show_notice("Your height: %.2f m" % h)
			else: show_notice("Stand up straight and try again")

## BODY CALIBRATION (Zeke 10-29: "a calibration thing — T-pose, and putting your hands where the ground is in real life so the
## VR ground and real ground match, wingspans with the T-pose; see what Bonelab has"). Bonelab asks for measurements
## (height, wingspan, …; UploadVR 2022); mocap suites take them from a T-pose (Qualisys/Vicon). Here, guided, 3 × 10 s:
##   1 STAND TALL        → height = eye height / 0.935
##   2 T-POSE            → palm-to-palm span → my avatar's arm length (arm_scale, ±15 %) + wingspan shown
##   3 TOUCH THE FLOOR   → the lowest a controller gets vs where a controller lying on a floor sits ⇒ floor offset
##                          (XR Tools player_height_offset), so the VR floor is the real floor. Saved; applied at start.
## (10-31, Zeke 10-29 "it works done properly — I just didn't T-pose in time … make each step 10 s, with COUNTDOWN BEEPS on
## the last 3 seconds right before it measures"): every step is CAL_STEP_S long, the notice counts down, and 3 beeps (+ a
## buzz in both hands) mark the last 3 s — the MEASURING window (hold the pose through the beeps); a higher beep = done.
## And it was "too easy to hit by accident": Calib now ARMS on the first press and starts only on a second press within
## CAL_ARM_S; a press while it's running cancels it (nothing saved).
const CTRL_ON_FLOOR_M := 0.05      ## a Touch controller's tracked centre above the floor when its ring touches it
const CAL_STEP_S := 10.0           ## each calibration step (Zeke's spec)
const CAL_MEASURE_S := 3.0         ## …of which the last 3 s (the beeps) are measured
const CAL_ARM_S := 4.0             ## a second Calib press within this starts it
var cal_busy := false
var cal_last := {}                 ## (tests) the last calibration's numbers
var cal_beeps := 0                 ## (tests) countdown beeps played (the last run)
var cal_armed_ms := -1
var _cal_cancel := false
var _beep_lo: AudioStreamWAV = null
var _beep_hi: AudioStreamWAV = null
## the wrist menu's Calib button: arm → start; while running → cancel
func calib_press() -> String:
	if cal_busy:
		_cal_cancel = true; return "cancel"
	var now := Time.get_ticks_msec()
	if cal_armed_ms >= 0 and now - cal_armed_ms <= int(CAL_ARM_S * 1000.0):
		cal_armed_ms = -1; body_calibrate(); return "start"
	cal_armed_ms = now
	show_notice("Body calibration — press Calib again to start (3 steps × 10 s)"); haptic("L", 0.2, 0.03); haptic("R", 0.2, 0.03)
	return "armed"

func _cal_beep(hi: bool) -> void:
	if _beep_lo == null:
		for k in 2:
			var rate := 22050; var f := 880.0 if k == 0 else 1320.0; var n := int(rate * (0.12 if k == 0 else 0.3))
			var data := PackedByteArray(); data.resize(n * 2)
			for j in n:
				var env := minf(1.0, minf(j / 200.0, (n - j) / 600.0))
				data.encode_s16(j * 2, int(sin(TAU * f * j / rate) * env * 9000.0))
			var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
			if k == 0: _beep_lo = w
			else: _beep_hi = w
	var pl := AudioStreamPlayer.new(); pl.stream = _beep_hi if hi else _beep_lo; pl.bus = "SFX"; pl.volume_db = -8.0
	add_child(pl); pl.play(); pl.finished.connect(pl.queue_free)
	haptic("L", 0.5 if hi else 0.3, 0.12 if hi else 0.05); haptic("R", 0.5 if hi else 0.3, 0.12 if hi else 0.05)
	if not hi: cal_beeps += 1

## one step: CAL_STEP_S with a counting-down notice; `sample` runs every physics frame of the last CAL_MEASURE_S. false = cancelled
func _cal_step(title: String, sample: Callable) -> bool:
	var t0 := Time.get_ticks_msec(); var shown := -1; var beeped := 0
	while true:
		await get_tree().physics_frame
		if _cal_cancel: return false
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		if t >= CAL_STEP_S: break
		var left_s := int(ceil(CAL_STEP_S - t))
		if left_s != shown:
			shown = left_s
			show_notice("%s — %s" % [title, ("measuring… hold it  %d" % left_s) if t >= CAL_STEP_S - CAL_MEASURE_S else ("measuring in %d s" % int(ceil(CAL_STEP_S - CAL_MEASURE_S - t)))])
		var due := int(floor(t - (CAL_STEP_S - CAL_MEASURE_S))) + 1      # beeps at 7, 8, 9 s
		if due > beeped and beeped < int(CAL_MEASURE_S):
			beeped += 1; _cal_beep(false)
		if t >= CAL_STEP_S - CAL_MEASURE_S: sample.call()
	_cal_beep(true)
	return true

func body_calibrate() -> void:
	if cal_busy: return
	cal_busy = true; _cal_cancel = false; cal_beeps = 0
	var acc := {"eye": 0.0, "span": 0.0, "low": INF}
	var ok: bool = await _cal_step("CALIBRATE 1/3: stand up straight, look ahead", func(): acc["eye"] = maxf(acc["eye"], camera.position.y))
	if ok: ok = await _cal_step("CALIBRATE 2/3: T-POSE, arms straight out to the sides",     # the WIDEST palm-to-palm span (controllers in the palms)
		func(): acc["span"] = maxf(acc["span"], left.global_position.distance_to(right.global_position)))
	if ok: ok = await _cal_step("CALIBRATE 3/3: touch the REAL floor with a controller",
		func(): acc["low"] = minf(acc["low"], minf(left.position.y, right.position.y)))
	if not ok:
		cal_busy = false; _cal_cancel = false; show_notice("Calibration cancelled — nothing changed"); return
	var eye_max: float = acc["eye"]
	var span: float = acc["span"]
	var low: float = acc["low"]
	var h := snappedf(eye_max / 0.935, 0.01)
	var floor_err := low - CTRL_ON_FLOOR_M
	var msg := []
	# (10-30) the height is the eyes above the REAL floor: tracked eye + the floor offset this calibration ends with (the
	# one it measures in step 3, else the live one) — it used the tracked eye alone, so a floor the runtime had shifted
	# (a headset re-mount) or a floor correction got baked into "your height" as well
	var off_end: float = snappedf(-floor_err, 0.005) if absf(floor_err) < 0.4 else float(body.player_height_offset)
	h = snappedf((eye_max + off_end) / 0.935, 0.01)
	if h > 1.0 and h < 2.4:
		Settings.set_value("profile", "height_m", h); msg.append("height %.2f m" % h)
	if span > 1.0 and span < 2.6 and own_body and own_body.has_method("arm_scale_for"):
		var s: float = own_body.arm_scale_for(span)
		Settings.set_value("profile", "wingspan_m", snappedf(span + 2.0 * 0.09, 0.01))
		Settings.set_value("profile", "arm_scale", snappedf(s, 0.001)); msg.append("wingspan %.2f m (arms ×%.2f)" % [span + 0.18, s])
	if absf(floor_err) < 0.4:
		var off := snappedf(-floor_err, 0.005)
		Settings.set_value("comfort", "floor_offset_m", off); body.player_height_offset = off; msg.append("floor %+.0f cm" % (off * 100.0))
	else: msg.append("floor not changed (touch it next time)")
	cal_last = {"height": h, "span": span, "low": low, "floor_err": floor_err}
	Settings.save_calibration(_calib_who())          # (10-30) remembered for this player: no prompt next time
	calib_status = "saved:" + Settings.calib_key(_calib_who())
	show_notice("Calibrated: " + ", ".join(msg)); haptic("L", 0.8, 0.15); haptic("R", 0.8, 0.15)
	cal_busy = false

## PER-PLAYER CALIBRATION (Zeke 10-30): who I am for the store = my invite name once the server welcomed me, else my profile
## name. Saved values come back on their own; with none, a one-line prompt points at the wrist menu's Calib.
var calib_status := ""             ## (tests) "restore:<who>" | "adopt:<who>" | "prompt:<who>" | "saved:<who>"
func _calib_who() -> String:
	if Net.online() and Net.names.has(multiplayer.get_unique_id()): return str(Net.names[multiplayer.get_unique_id()])
	return str(Settings.get_value("profile", "name"))

func _calib_check(who: String, joined: bool) -> void:
	if who == "" or cal_busy: return
	var d: String = Settings.load_calibration(who)
	calib_status = d + ":" + Settings.calib_key(who)
	match d:
		"restore": if joined: show_notice("Welcome back — your body calibration is loaded (wrist menu ▸ Calib to redo it)")
		"prompt": if not Settings.setup_due(): show_notice("First time here? Calibrate your body: wrist menu ▸ Calib (height, arms, the real floor)")   # (the setup wizard asks itself)

## SITTING in VR: B on the right controller. Your view drops to the seat (VRChat station style), walking
## is off until you press B again; your avatar sits for everyone.
var _sit = null
var _sit_floor := 0.0
var _sit_from := Vector3.ZERO
func toggle_sit() -> void:
	if _sit != null:
		global_position = Seats.stand_point(_sit, _sit_floor) - Vector3(camera.position.x, 0, camera.position.z)
		_sit = null; body.enabled = true; move.enabled = true
		if own_body: own_body.seat = null
		Net.send_sit(false, Transform3D()); show_notice("Stood up"); return
	var f := -camera.global_transform.basis.z; f.y = 0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var seat = Seats.find(get_world_3d().direct_space_state, camera.global_position, f * 0.55 + Vector3.DOWN, global_position.y)
	if seat == null: show_notice("Nothing to sit on in front of you"); return
	_sit = seat; _sit_floor = global_position.y; _sit_from = global_position
	body.enabled = false; move.enabled = false
	var want: Vector3 = seat.origin + Vector3(0, 0.8, 0) + seat.basis.z * 0.06
	global_position += want - camera.global_position
	if own_body: own_body.seat = seat; own_body.seat_floor = _sit_floor
	Net.send_sit(true, seat); show_notice("Sitting — wrist menu ▸ Sit to stand up")   # (friends-1103: B never stood you up)

## CONTEXTUAL LASER (spec P2 "persistent red laser pointer from finger unwanted" → "only show contextual pointer when hovering/
## selecting a DISTANT UI target, otherwise hide"): XR Tools (COLLIDE) draws it whenever the ray is on a UI target — even one
## within reach of the fingertip, where you'd simply poke (menu panel, mirror buttons up close) and a beam out of the finger
## is just clutter. Within POKE_REACH it stays hidden; pointing/clicking still works.
const POKE_REACH := 0.35
func _laser_reach() -> void:
	var lz = pointer.get_node_or_null("Laser") if pointer else null
	if lz == null: return
	var lt = pointer.last_target
	# (set every frame: XR Tools only re-shows it on ENTERING a target, so one hidden up close would stay hidden at range)
	var want: bool = lt != null and is_instance_valid(lt) and pointer.enabled and pointer.global_position.distance_to(pointer.last_collided_at) >= POKE_REACH
	if lz.visible != want: lz.visible = want

## MINIMIZED = FRAME TEARS (Zeke 10-29, found it himself: "the tears come from having the game minimized"): Godot skips
## drawing a window that can't draw (minimized) and the headset's frames starve with it. While in VR, a minimize is turned
## into a SMALL window in the corner instead — still drawing, out of the way.
var _min_fix_t := 0.0
func _keep_drawing(delta: float) -> void:
	_min_fix_t -= delta
	if _min_fix_t > 0.0: return
	_min_fix_t = 0.5
	var w := get_window()
	if w and w.mode == Window.MODE_MINIMIZED:
		w.mode = Window.MODE_WINDOWED
		w.size = Vector2i(320, 180)
		var scr := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		w.position = scr.position + scr.size - Vector2i(340, 220)
		print("[xr] the game window was minimized — turned into a small corner window so VR keeps drawing")

func _process(delta: float) -> void:
	_keep_drawing(delta)
	_laser_reach()
	_menu_stick(delta)
	_b_resolve()
	_palm_watch(delta)
	if Build.drawing: Build.pen_move(_pen_tip())
	if own_body and own_body.ready_ok:
		own_body.talk_level = Voice.level()
		own_body.curl = curl()
		own_body.thumb = thumb_curl()
		own_body.fbt = fbt_targets()
		own_body.drive(camera.global_transform, _palm_pose(0), _palm_pose(1), global_position.y, delta)
		own_body.feed_ground(body.on_ground or not body.enabled, delta)          # airborne ⇒ wings flutter (the Bee)
