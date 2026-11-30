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
	add_to_group("xr_rig")          # (int8f-1122) the desktop powers layer (player_flat.desk_power) stays inert while a VR rig exists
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
	_floor_trim = float(Settings.get_value("comfort", "floor_trim_m"))   # (floor8b-1120) my manual floor, on top of the session one
	body.player_height_offset = float(Settings.get_value("comfort", "floor_offset_m")) + _floor_trim   # (10-29) the floor calibration — replaced at once by
	floor_session_start.call_deferred()        # (d7a-calib-1115) …this SESSION's floor (CalibMath.floor_start), never yesterday's
	# (10-30) XR Tools' PlayerBody "calibrates" on its FIRST physics frame (player_calibrate_height, default true):
	# offset = XRToolsUserSettings.player_height − wherever the headset reads at that instant — it silently overwrote the
	# floor calibration above (measured in harness/xr: standing eyes 1.62 read 1.687), and a game started with the headset
	# on the desk would float. Height is ours: the saved floor offset, "I'm sitting", Calib, the re-mount fix (headset_watch).
	body.player_calibrate_height = false
	# (mirxr-1125) XR Tools' head-in-wall FADE OFF (head_behavior_mode 1 → 2 "Disabled"). Its fade (effects/fade.tscn) is a FULL-SCREEN
	# clip-space quad (POSITION = VERTEX.xy, 10 km AABB, no depth test) on XR Tools' default render layer 2 = OUR mirror-only VIS_SELF
	# layer: the headset culls 2, so I never saw it — but every camera that draws my own avatar (the bike mirror, temple mirrors)
	# drew a black screen. Mounting a bike started it (the sit hop collides) and the seated rig disables the body, so the fade
	# stayed on for the whole ride: the bike mirror read ALL BLACK in XR (xr/moto XM2, layer bisection). My eyes' wall fade is
	# _fade_in_walls (layer 1); mode 2 = no push-back either, exactly like mode 1, so movement is unchanged.
	# (fix9b-1126) WRONG for movement: XR Tools' mode 2 is `global_transform = target_transform; return` — it SKIPS the lateral
	# move_and_collide, so my body was snapped under my head through whatever stood there (a head leaning at Iris's face carried
	# my whole body into her: xr/touch H2 — closest the face got 8.6 cm, she never moved; red on every 9B run, green on live).
	# Mode 1 (fade) is the movement we had. Its FADE is what mirxr needed gone: so mode 1 + my OWN XR Tools fade node whose quad
	# draws on NO layer (layers 0 — not the headset's, not VIS_SELF's mirrors), out of the global fade_mesh group so no other XR
	# Tools fade call finds it. Guards: xr/touch H1/H2 (movement) + xr/moto XM2 (bike mirror not black).
	body.head_behavior_mode = 1
	var nofade = (load("res://addons/godot-xr-tools/effects/fade.tscn") as PackedScene).instantiate()
	nofade.set("layers", 0)
	nofade.ready.connect(func(): nofade.remove_from_group("fade_mesh"), CONNECT_ONE_SHOT)   # (its _ready joins the group)
	body.add_child(nofade, false, Node.INTERNAL_MODE_BACK)
	if nofade.is_inside_tree(): nofade.remove_from_group("fade_mesh")
	body.set("_fade", nofade)
	# (telesafe-1106) ANY teleport XR Tools does by itself (the comfort-teleport arc, a mantle step) is claimed like Teleport.go's
	body.player_teleported.connect(func(d): Teleport.claim_vr(self, d))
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
	# (climb6a-1114) PHYSICS CLIMBING: XR Tools' climb with the body driven by my arms' force (movement_climb_phys.gd)
	climb = Node3D.new(); climb.set_script(load("res://scripts/movement_climb_phys.gd")); climb.name = "MovementClimb"; climb.rig = self
	climb.add_to_group("movement_providers")
	add_child(climb); climb.owner = self
	# (7A) the right stick the BONELAB way: snap/smooth turn gated off the vertical, stick DOWN = crouch (movement_turn_stick.gd)
	turn = Node3D.new(); turn.set_script(load("res://scripts/movement_turn_stick.gd")); turn.name = "MovementTurn"
	turn.add_to_group("movement_providers")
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
	bright_panel(menu_panel); bright_panel.call_deferred(menu_panel)   # (b3s 11-07) the night can't darken it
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
	bright_panel(keyboard); bright_panel.call_deferred(keyboard)
	keyboard.connect_scene_signal("close_requested", func(): _menu_root_call("end_text"); _on_text_focus(false))
	keyboard.connect_scene_signal("clicked", func(): haptic("R", 0.25, 0.015))
	menu_panel.connect_scene_signal("text_focus", _on_text_focus)
	# QUICK WRIST MENU + hold-left-X-3-s for this panel (Zeke 10-26: "couldn't open settings in VR") — wrist_menu.gd
	# HEADSET OFF → ON (Zeke 10-29 01:45: "crouched forever + turned away" after a re-mount) — headset_watch.gd
	headset = Node.new(); headset.set_script(load("res://scripts/headset_watch.gd")); headset.name = "HeadsetWatch"; headset.rig = self
	add_child(headset)
	wrist_menu = Node3D.new(); wrist_menu.set_script(load("res://scripts/wrist_menu.gd")); wrist_menu.rig = self
	add_child(wrist_menu)
	# (u7a-ui-1115, Zeke 11-15 22:49: no health UI existed) HP watch face on the BACK of the left wrist + low-health vignette +
	# hit flash/haptics — health_hud.gd
	health_hud = Node3D.new(); health_hud.set_script(load("res://scripts/health_hud.gd"))
	add_child(health_hud); health_hud.attach_vr(self)
	# MANTLE (field test P0 10-26): climb up and over any ledge (movement_mantle.gd, order 14 — before XR Tools' climb)
	mantle = Node3D.new(); mantle.set_script(load("res://scripts/movement_mantle.gd")); mantle.name = "MovementMantle"; mantle.rig = self
	mantle.add_to_group("movement_providers")
	add_child(mantle)
	# LEDGES (street-1105, docket P3): my legs catch a ledge in the air and step me onto it (movement_legcatch.gd, order 12)
	legcatch = Node3D.new(); legcatch.set_script(load("res://scripts/movement_legcatch.gd")); legcatch.name = "MovementLegCatch"; legcatch.rig = self
	legcatch.add_to_group("movement_providers")
	add_child(legcatch)
	# AUTO STEP-UP (batch3safety-1107, Zeke 11-06 23:08): every stair / small ledge walked into → up onto it (movement_stepup.gd, order 12)
	stepup = Node3D.new(); stepup.set_script(load("res://scripts/movement_stepup.gd")); stepup.name = "MovementStepUp"; stepup.rig = self
	stepup.add_to_group("movement_providers")
	add_child(stepup)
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
	# SWIMMING (water-1105, docket W9): float + arm strokes + stick in the river (movement_swim.gd, order 13; model swim.gd)
	swim = Node3D.new(); swim.set_script(load("res://scripts/movement_swim.gd")); swim.name = "MovementSwim"; swim.rig = self
	swim.add_to_group("movement_providers")
	add_child(swim)
	# FULL-BODY TRACKING: every SteamVR tracker role (SlimeTora/HaritoraX, SlimeVR, Vive) — used only while it tracks
	fbt = Node3D.new(); fbt.set_script(load("res://scripts/fbt.gd")); fbt.rig = self
	add_child(fbt)
	# the laser only appears while it is ON a pointable/UI target (spec P2: "persistent red laser unwanted")
	pointer.show_laser = 2        # XRToolsFunctionPointer.LaserShow.COLLIDE (its mask = pointable + UI layers only)
	pointer.process_priority = -10   # (runs before my _process, so _laser_reach() has the last word each frame)
	# (b3s 11-07, Zeke 11-06 22:39: "couldn't open my menu mid-swing") MENUS WHILE MOVING FAST: the laser's RayCast casts in the
	# physics tick, and a UI body under my origin (wrist square/buttons, the big panel, the keyboard) only tells the physics
	# server where it went when Godot flushes transform notifications — so falling/flying at 30 m/s the ray hit a square one
	# tick (~0.3 m) behind its drawn place: the 5 cm square was never hit (xr/menuair A1/A4; on the ground it worked).
	# Now: the wrist menu pushes those bodies' poses in a late physics step (after the PlayerBody moved me), and only then
	# does the ray cast.
	var prc = pointer.get_node_or_null("RayCast")
	if prc: prc.process_physics_priority = 500
	wrist_menu.process_physics_priority = 400
	self_body = AnimatableBody3D.new(); self_body.set_script(load("res://scripts/self_body.gd"))
	self_body.camera = camera
	add_child(self_body)
	_rebuild_own_body()
	Settings.changed.connect(func(s, k, _v): if s == "profile" and k in ["avatar", "height_m", "arm_scale", "match_height"]: _rebuild_own_body())
	display_name = Settings.get_value("profile", "name")
	_apply_settings()
	Settings.changed.connect(func(_s, _k, _v): _apply_settings())
	Settings.changed.connect(func(s, k, _v): if s == "audio" and k == "mic_on": _mic_icon_update())
	_mic_icon_update.call_deferred()
	Net.notice.connect(show_notice)
	var upd := get_node_or_null("/root/Updater")    # (updater-1107) the self-updater's question, answerable in the headset
	if upd: upd.asked.connect(_on_update_asked)
	# (10-30) per-player calibration: restored at start (profile name) and on join (invite name); first time ⇒ a prompt
	Settings.changed.connect(func(s, k, v):
		if s == "comfort" and k == "floor_offset_m": body.player_height_offset = float(v) + _floor_trim
		elif s == "comfort" and k == "floor_trim_m":            # (floor8b-1120) a trim moves whatever the live offset is by its change
			body.player_height_offset += float(v) - _floor_trim; _floor_trim = float(v))
	Net.welcomed.connect(func(who: String): _calib_check(who, true))
	_calib_check.call_deferred(str(Settings.get_value("profile", "name")), false)
	XrSession.setup.call_deferred(self)
	right.button_pressed.connect(func(b: String): _on_button("right", b))
	left.button_pressed.connect(func(b: String): _on_button("left", b))
	right.button_released.connect(func(b: String): if b == "trigger_click": Build.pen_up())
	# (grabrule-1114) grab / let go no longer ride the runtime's grip_click bool: _step_grab → _on_grab / _on_grab_release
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
		# (d7a-calib-1115) the once-per-session floor prompt (10 s of ticks/beeps/haptics + a hint) would land in every xr suite's
		# first seconds: off under the probe unless a suite asks for it (IRIS_FLOOR_PROMPT=1, or the probe's floor_auto command)
		floor_prompt_auto = OS.get_environment("IRIS_FLOOR_PROMPT") == "1"

var teleport: Node3D
var wrist_menu: Node3D
var health_hud: Node3D                   ## (u7a) health_hud.gd: wrist HP + vignette + hit feedback
var headset: Node                          ## headset_watch.gd: re-anchors height + view after the headset comes off and goes back on
var keyboard: Node3D                      ## the VR keyboard (vr_keyboard.gd in a Viewport2Din3D), up while a menu text field has focus
var fbt: Node3D
var run: Node3D
var swim: Node3D                ## (water-1105) movement_swim.gd
var kicker: Node3D
var mantle: Node3D
var legcatch: Node3D
var stepup: Node3D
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
	HandSkin.register_hand(ch)                              # (proxy8e) my hand meets a gun's fine SKIN, never its coarse rigid body
	ch.set("max_push_force", Strength.max_force(self, 1))   # (10-26 force_body patch: pushes limited by MY arm strength)
	c.add_child(ch)
	ch.owner = self
	# a REAL-SIZED palm (field test P0 10-26 "hands penetrate mugs … pass through each other"): XR Tools' collision palm is a
	# 2 × 6 × 5 cm box — a sliver — so the hand you SEE sank 2–3 cm into everything before the physics hand touched it.
	# An adult palm is ~3 cm thick, ~8.5 cm across, ~9 cm long (research §6: keep hand shapes ≥ 3 cm thick for CCD).
	var palm_cs: CollisionShape3D = null
	for n in ch.get_children(true): if n is CollisionShape3D and n.name == "Palm": palm_cs = n
	if palm_cs:
		var bx := BoxShape3D.new(); bx.size = PALM_BOX
		palm_cs.shape = bx
		# (10-30 PHYSICS HAND ON THE VISIBLE PALM) the collision hand now rides the PALM pose (_hand_targets), not the aim
		# pose: XR Tools' (0, −0.05, 0.11) was its guess at "the palm, seen from the aim point". In the palm frame (OpenXR
		# grip_surface) the origin is ON the palm surface, +X points out of the LEFT palm / into the RIGHT one ⇒ the 3 cm
		# of hand sit behind the surface: centre at x = ∓1.5 cm, so whatever the palm touches meets the palm itself.
		palm_cs.transform = FingerBox.palm_xf(tracker == "left_hand")   # (solid9) + turned with the drawn hand once it shows (_hand_tilt_step)
	ch.add_child(m)
	Solid.decor(m)
	_hand_boxes.append(m)
	# (fingercol-1114, DK-48) THE FOLDING FINGER BOX (BONELAB): one box for the four fingers on the collision hand, folding
	# with the curl — a pointing finger pushes/pokes props, a fist folds it to a knuckle block; off while holding (finger_box.gd)
	var fb := FingerBox.new(); fb.name = "FingerBox"
	ch.add_child(fb)
	fb.setup(ch, tracker == "left_hand")
	_finger_boxes.append(fb)
	# the hand's physical pressing volume (buttons in the world read these)
	var pr := Node3D.new(); pr.set_script(load("res://scripts/hand_presser.gd"))
	pr.controller = c
	pr.finger_box = fb
	pr.set_meta("side", tracker)
	ch.add_child(pr)
	# grab: grip to pick up (any loose object), second hand on it = two-handed; held objects keep
	# colliding through the collision hand and weigh it down
	# (10-29) our subclass: picks by the closest point on each candidate's COLLIDER (not its origin) — pickup_surface.gd
	var pick = Node3D.new(); pick.set_script(load("res://scripts/pickup_surface.gd")); pick.name = "FunctionPickup"
	var hi := 0 if tracker == "left_hand" else 1
	pick.grip_rule = func() -> bool: return grab_held(hi)          # (grabrule-1114) the ONE grab rule, not XR Tools' 0.8/0.6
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
	for rd in get_tree().get_nodes_in_group("ragdoll") + get_tree().get_nodes_in_group("npc_rag"):   # (npc9d3) + every NPC's body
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

## (rk7a, list 7A) EARTH ROCKS IN YOUR HANDS: grip with the palm on a rock (anyone's) and your hand pulls it through a
## strength-limited spring on the SERVER (earth_casts.hand_grab: B&S drive shape, LUMEN's one-hand lift cap ⇒ heavy: you drag a
## Ball, friends together lift a Disc, an earth Hold carries what you steer). An empty hand only (a held prop wins). My collision
## hand stops colliding with that rock while I hold it (it would fight the spring), like the dummy's limbs.
var _earth_grab := [-1, -1]
func _try_earth_rock(i: int) -> bool:
	var ec = Net.powers.earth if Net.powers else null
	if ec == null: return false
	var pk = _pickup(i)
	if pk and pk.picked_up_object: return false
	var rid: int = ec.grab_at_palm(i, _palm_pose(i).origin)
	if rid < 0: return false
	_earth_grab[i] = rid
	var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
	var n = ec.rock_node(rid)
	if ch and n is PhysicsBody3D: ch.add_collision_exception_with(n)
	haptic("L" if i == 0 else "R", 0.5, 0.08)                      # a heavy thing in the hand: a firm buzz
	return true

func _earth_rock_release(i: int) -> bool:
	var rid: int = _earth_grab[i]
	if rid < 0: return false
	_earth_grab[i] = -1
	var ec = Net.powers.earth if Net.powers else null
	if ec == null: return true
	ec.let_go(i, rid)
	var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
	var n = ec.rock_node(rid)
	if ch and n is PhysicsBody3D: ch.remove_collision_exception_with(n)
	return true

## the rock went away under my hand (sank / broke / the server let go offline): drop the hand state
func _earth_rock_check() -> void:
	var ec = Net.powers.earth if Net.powers else null
	for i in 2:
		if _earth_grab[i] >= 0 and (ec == null or not ec.grabbing(i, _earth_grab[i])): _earth_grab[i] = -1

func _carry_release(i: int) -> void:
	if _earth_rock_release(i): return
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
## on and that hand is now drawing (keep gripping, pull back, let go). Arrows come from the pile by the bow.
## (integ3fix-1106, Zeke 11-06: the back-slot QUIVERS are gone for now — no grip-behind-the-shoulder draw, no quivers on the back;
## B&S-style back slots come later as their own feature)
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
			# (co-op step 6 R1) SOMEONE ELSE's bow: my arrow clicks onto their string and my hand draws it (they simulate the bow)
			if _shared_bow(bw) and not bw.loaded and not bw._nocked.visible and bw.nock_ok(obj.nock_point(), obj.forward()) \
					and Props.string_take(bw, i, true):         # (bowfix-1114) the same whole-string zone as my own bow
				obj.return_home(); bw.string_remote_mine = true; _drawing[i] = bw; break
		# (xb7a-1116) a CROSSBOW my other hand holds, COCKED: the arrow's nock at the string on the nut ⇒ it lies on the rail. The hand
		# is NOT drawing after (the string is latched) — nothing to hold, so no _drawing[i]
		for xb in get_tree().get_nodes_in_group("crossbow"):
			if xb.is_picked_up() and xb.get_picked_up_by_controller() == other and xb.try_nock_item(obj, palm_l if i == 0 else palm_r): break

## (bowfix-1114, research §C.3 fix 3; B&S ignores arrow↔bow collision once nocked, and its nock is a TRIGGER) THE ARROW IN ONE
## HAND PASSES THROUGH THE BOW IN MY OTHER HAND: they collided (HOLD_MASK ∋ HELD), so bringing the nock to the string past the
## riser deflected the arrow off the hand's path. While I hold both, the pair is excepted; when either is let go the exception
## stays BOW_EXC_GRACE_S (a released arrow inside the riser doesn't burst out of it), then the world is back to normal.
const BOW_EXC_GRACE_S := 0.3
var _bow_exc := {}                     ## int key (arrow×bow, or ×bow-hand) → [arrow, bow | the bow hand's CollisionHand, seconds left (INF while both are held)]
func _bow_arrow_exceptions(delta: float) -> void:
	var now := {}
	for i in 2:
		var pk = _pickup(i); var po = _pickup(1 - i)
		var a = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		var b = po.picked_up_object if po and is_instance_valid(po.picked_up_object) else null
		# (xbow9hf-1128, 9HF-29, Zeke VR 11-28 "only the bolt's TIP is solid, the shaft passes through the crossbow") NOT the crossbow: its
		# 25 cm zone round the string covered the whole front stock, so a bolt laid there was a ghost (sandbox: shaft 26 mm into the
		# stock, no resistance). B&S ignores bow↔bolt only once NOCKED (BowString); our crossbow loads on contact (channel / nock zone)
		# and the loaded bolt is a stashed look-only copy ⇒ it never needs the exception. Guard: gfmisc_unit GF12a. The bow keeps it (riser).
		if a != null and b != null and a.has_meta("arrow_item") and (b as Node).is_in_group("bow") \
				and arrow_in_load_zone(a, b):   # (gfmisc-1123) only DURING the load
			var key: int = a.get_instance_id() * 31 + b.get_instance_id()          # (g7a F3: an int key, not a format string per tick)
			now[key] = true
			if not _bow_exc.has(key): (a as PhysicsBody3D).add_collision_exception_with(b)
			_bow_exc[key] = [a, b, INF]
			# (g7a-1115, B&S N2) …and the arrow ignores the BOW HAND's collision hand too: nocking put the arrow's hulls into the hand
			# holding the bow and the joint-held arrow fought it every tick (the bow+arrow hitch, research/bas_bow_rea_2026-11-15.md H1)
			var ch = (left if i == 1 else right).get_node_or_null("CollisionHand")
			if ch is PhysicsBody3D:
				var hk: int = key * 7 + 3
				now[hk] = true
				if not _bow_exc.has(hk): (a as PhysicsBody3D).add_collision_exception_with(ch)
				_bow_exc[hk] = [a, ch, INF]
	for key in _bow_exc.keys():
		if now.has(key): continue
		var e: Array = _bow_exc[key]
		if e[2] == INF: e[2] = BOW_EXC_GRACE_S
		e[2] -= delta
		var ok := is_instance_valid(e[0]) and is_instance_valid(e[1])
		if e[2] <= 0.0 or not ok:
			if ok: (e[0] as PhysicsBody3D).remove_collision_exception_with(e[1])
			_bow_exc.erase(key)

## (gfmisc-1123, DK-GF-12, Zeke VR 11-23 22:49–22:50: "arrows and bolts pass THROUGH things" — bow↔crossbow, LP-1↔crossbow collide,
## but an arrow/bolt went through the crossbow/bow, i.e. exactly this pair) the pair exception above was on for as long as BOTH were held
## — the arrow/bolt was a ghost to the weapon in the other hand everywhere. Zeke's rule: "only ignore the specific bow/crossbow they are
## being loaded into, during the load" ⇒ only while the arrow's NOCK is within LOAD_ZONE_M of that weapon's STRING (the approach past the
## riser/rail to the string); elsewhere they collide like any two held props (the grace below still eases a release out of the riser).
const LOAD_ZONE_M := 0.25
static func arrow_in_load_zone(a: Node, b: Node) -> bool:
	if not a.has_method("nock_point"): return false
	var nk: Vector3 = a.nock_point()
	if b.has_method("nock_ok"): return b.string_dist((b as Node3D).global_transform.affine_inverse() * nk) < LOAD_ZONE_M   # the bow's string
	return false

## (tests) is the arrow `a` excepted from the bow `b` right now (either side)?
static func bow_arrow_excepted(a: PhysicsBody3D, b: PhysicsBody3D) -> bool:
	return a.get_collision_exceptions().has(b) or b.get_collision_exceptions().has(a)

## THE SNOWBALL POCKET (spleef2-1105, Zeke 11-05 "infinite snowballs: reach to a pocket body slot and pull one out every
## time"): only while I'm a contestant in a SNOWBALL round — a hand at either HIP (Rules.pocket_spot: beside the hip, from the
## head's yaw) with grip pulls a fresh snowball into it, every time, no limit; letting go throws it with the hand's velocity
## (its last ~50 ms of motion). Spleef owns the rules (the round, the pocket radius, the server's throw check); the slot is
## a Spleef-only slot, it doesn't exist outside a snowball round.
var _pocket_hist := [[], []]            ## per hand: [[t_ms, palm pos]] of the last frames while a pocket ball is held
func _try_pocket(i: int) -> bool:
	if Net.spleef == null or not Net.spleef.snow_round_mine(): return false
	var pk = _pickup(i)
	if pk and is_instance_valid(pk.picked_up_object): return false
	var palm: XRController3D = palm_l if i == 0 else palm_r
	if not Net.spleef.pocket_grip(i, camera.global_transform, palm): return false
	_pocket_hist[i] = []
	haptic("L" if i == 0 else "R", 0.25, 0.04)
	return true

func _pocket_track() -> void:
	if Net.spleef == null: return
	for i in 2:
		if Net.spleef.pocket_held[i] == null: continue
		var h: Array = _pocket_hist[i]
		h.append([Time.get_ticks_msec(), (palm_l if i == 0 else palm_r).global_position])
		while h.size() > 8: h.pop_front()

func _pocket_throw(i: int) -> void:
	if Net.spleef == null or Net.spleef.pocket_held[i] == null: return
	var h: Array = _pocket_hist[i]; var v := Vector3.ZERO
	if h.size() >= 2:
		var a: Array = h[maxi(0, h.size() - 5)]; var b: Array = h[h.size() - 1]
		var dt := (int(b[0]) - int(a[0])) / 1000.0
		if dt > 0.005: v = ((b[1] as Vector3) - (a[1] as Vector3)) / dt
	if Net.spleef.pocket_release(i, v): haptic("L" if i == 0 else "R", 0.4, 0.05)

## SONIC-1 HIP HOLSTER (props-1108, VR-221 — BONELAB-style): holding the SONIC-1 in one hand, the EMPTY other hand gripping
## at either hip pulls a fresh cell into it (sonic_station.gd holster_grip: the gun's kind, my reserve); bring it to the gun's
## magwell to reload; let go elsewhere = it goes back. A buzz on the draw.
func _try_sonic_hip(i: int) -> bool:
	var st = SonicCells.station(Net.world)
	if st == null: return false
	var pk = _pickup(i)
	if pk and is_instance_valid(pk.picked_up_object): return false
	var palm: XRController3D = palm_l if i == 0 else palm_r
	if not st.holster_grip("L" if i == 0 else "R", camera.global_transform, func(): return palm.global_position, palm): return false
	haptic("L" if i == 0 else "R", 0.3, 0.05)
	return true

## HIP AMMO (d7c-ammo-1115, DEPLOY 7C — BONELAB's pouch for EVERY modern gun): one hand holds a firearm, the EMPTY other hand
## closes at either hip ⇒ ask the server (ammo.gd draw); its mag (or ONE shell for the pump gun) arrives in that hand (≤ 1 RTT,
## `drawn`). Let a DRAWN mag go at the hip (yours or a friend's) ⇒ its rounds go into your pool (ammo.gd pouch). A dry tick =
## the server said no (pouch empty / too fast). The SONIC-1 keeps its own holster above (it runs first).
const AmmoPools := preload("res://scripts/ammo_pools.gd")
const AMMO_HIP_R := AmmoPools.HIP_R             ## my hand this close to the hip BAND = "at the hip" (gfenergy-1124: was a 0.22 m point — ammo_pools.gd hip_dist)
const AMMO_GRIP_KEEP := 0.14                     ## (gfenergy-1124) a hand closing this close to one of the HELD gun's own grips is gripping the gun, never a hip draw
var _ammo_hand_held := [null, null]              ## what each hand held last tick (the grip-release handler runs after the drop)
var _ammo_wired := false
func _try_gun_hip(i: int) -> bool:
	if Net.ammo == null: return false
	if not _ammo_wired:
		_ammo_wired = true
		Net.ammo.drawn.connect(_on_ammo_drawn)
		Net.ammo.draw_refused.connect(_ammo_empty_cue)   # (int8d-1121) the dry pouch tick + buzz + the OUT OF … hint at the hand
		if Net.ammo.has_signal("draw_short"): Net.ammo.draw_short.connect(_ammo_short_cue)   # (gfammo-1123) a SHORT mag: the amber hint
	var pk = _pickup(i)
	var opk = _pickup(1 - i)
	var og = opk.picked_up_object if opk and is_instance_valid(opk.picked_up_object) else null
	var armed: bool = og != null and "gun_id" in og            # (vrbugs-1121) the other hand holds a firearm: every "no" below is LOGGED
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var hd := AmmoPools.hip_dist(camera.global_transform, palm.global_position)
	if pk and is_instance_valid(pk.picked_up_object):
		if armed and hd <= AMMO_HIP_R: _ammo_refusal_log(i, "this hand already holds %s" % pk.picked_up_object.name, hd)
		return false
	var g = Net.ammo.gun_for_draw(og)
	if g == null:
		if armed and hd <= AMMO_HIP_R: _ammo_refusal_log(i, "%s takes nothing from the hip (no pool/magazine in firearms.json)" % str(og.gun_id), hd)
		return false
	if hd > AMMO_HIP_R:
		_ammo_refusal_log(i, "hand not at the hip (%.2f m from the nearest hip spot > %.2f)" % [hd, AMMO_HIP_R], hd)
		return false
	if near_own_grip(og, palm.global_position):          # (gfenergy-1124) the support hand going for the gun's foregrip (hip-fire stance)
		return false
	print("[ammo] draw %s hand=%s hip=%.2f m" % [str(g.gun_id), "L" if i == 0 else "R", hd])
	Net.ammo.draw("L" if i == 0 else "R", g, palm.global_position, camera.global_transform)
	haptic("L" if i == 0 else "R", 0.3, 0.05)
	if Net.online() and not Net.is_server: _ammo_ghost_show(i, Net.ammo.spec_of(g), palm)
	return true

## (gfenergy-1124) is `p` within AMMO_GRIP_KEEP of one of gun g's grips (its hold points, world)? — the wider hip band reaches the
## belly, where a rifle held low has its foregrip: a hand closing THERE grips the gun (the pickup runs after _on_grab)
static func near_own_grip(g, p: Vector3) -> bool:
	if g == null or not is_instance_valid(g) or g.get("grips") == null: return false
	for gr in g.grips:
		if (gr as Dictionary).get("at") is Vector3 and ((g as Node3D).global_transform * (gr.at as Vector3)).distance_to(p) <= AMMO_GRIP_KEEP: return true
	return false

## (vrbugs-1121, Zeke 11-21: "no ammo line at all in the log") every hip-draw refusal is printed — the client's own checks here,
## the server's "no" in _on_ammo_refused — so the next failure names its reason. Throttled per hand (one line per 0.5 s).
var _ammo_log_ms := [0, 0]
func _ammo_refusal_log(i: int, why: String, hd: float) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_ammo_log_ms[i]) < 500: return
	_ammo_log_ms[i] = now
	print("[ammo] draw refused: %s (hand=%s hip=%.2f m)" % [why, "L" if i == 0 else "R", hd])

## online: the server's mag is ≤ 1 RTT away — a GHOST of it sits in the hand at once (BONELAB's pouch is instant), swapped for the
## real prop when it arrives (`drawn`), gone on a refusal or after GHOST_S
const GHOST_S := 1.0
var _ammo_ghost := [null, null]
func _ammo_ghost_show(i: int, spec: Dictionary, palm: Node3D) -> void:
	_ammo_ghost_clear(i)
	var n: Node3D
	if str(spec.get("kind", "")) == "cell":                  # (kick8c-1121) an energy gun's AURELION cell of its size
		n = SonicCells.build_visual(str(spec.get("type", "small")))[0]
	elif str(spec.get("kind", "")) == "shell":
		var mi := MeshInstance3D.new(); mi.mesh = load("res://scripts/firearm_shell.gd").mesh_for(str(spec.get("type", ""))); n = mi   # (guns8c-1121) the round's OWN look (a .38, a grenade), not always a 12 ga hull
	else:
		var K: Dictionary = load("res://scripts/firearm_mag.gd").KINDS.get(str(spec.get("type", "")), {})
		var ps = load(str(K.get("glb", ""))) if K.has("glb") else null
		if ps == null: return
		n = (ps as PackedScene).instantiate()
	n.name = "AmmoGhost"; palm.add_child(n); n.position = Vector3(0, 0, -0.04)
	_ammo_ghost[i] = n
	get_tree().create_timer(GHOST_S).timeout.connect(func(): if _ammo_ghost[i] == n: print("[ammo] ghost timed out: nothing from the server in %.1f s (hand %d)" % [GHOST_S, i]); _ammo_ghost_clear(i))

## (int8d-1121, DK-8D-0 THE EMPTY-POUCH CUE) a refused hip draw is never silent: the drawing hand gets the dry click at the palm
## (the gun's own dry-fire sound, ammo.last_cue.sfx), a short buzz, and a small hint at the hand for AMMO_HINT_S — "OUT OF SMALL
## CELLS" / "OUT OF MAGS (M)" (ammo_pools.empty_cue_text; other refusals: their reason, short). Was: a 0.02 s 0.15 buzz only.
const AMMO_HINT_S := 2.5
const AMMO_CUE_BUZZ := [0.45, 0.08]
var _ammo_hint := [null, null]
var ammo_cue_shown := {}                         ## (tests) what the rig last rendered: {hand, why, text, sfx, buzz, n}
## (gfammo-1123) a drawn mag came out SHORT (the pool ran low): an AMBER hint at the drawing hand + a light buzz — no dry tick (the draw worked)
var ammo_short_shown := {}                       ## (tests) {hand, text, hint_visible}
func _ammo_short_cue(h: String, text: String) -> void:
	var i := 0 if h == "L" else 1
	var palm: Node3D = palm_l if i == 0 else palm_r
	haptic(h, AMMO_CUE_BUZZ[0] * 0.5, AMMO_CUE_BUZZ[1])
	if _ammo_hint[i] != null and is_instance_valid(_ammo_hint[i]):
		var oh: Node = _ammo_hint[i]
		if oh.get_parent(): oh.get_parent().remove_child(oh)
		oh.queue_free()
	_ammo_hint[i] = null
	if text != "" and palm != null:
		var l := Label3D.new(); l.name = "AmmoShortHint"; l.text = text
		l.font_size = 36; l.pixel_size = 0.0005; l.outline_size = 8; TextBoard.exempt(l, "hud")
		l.modulate = Color(1.0, 0.75, 0.2); l.outline_modulate = Color(0, 0, 0, 0.9)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED; l.no_depth_test = true; l.position = Vector3(0, 0.07, 0)
		palm.add_child(l); _ammo_hint[i] = l
		var lw: WeakRef = weakref(l)
		get_tree().create_timer(AMMO_HINT_S).timeout.connect(func(): if lw.get_ref(): (lw.get_ref() as Node).queue_free())
	ammo_short_shown = {"hand": h, "text": text, "hint_visible": _ammo_hint[i] != null}

func _ammo_empty_cue(h: String, why: String) -> void:
	var i := 0 if h == "L" else 1
	print("[ammo] draw refused by the server: %s (hand=%s)" % [why, h])
	_ammo_ghost_clear(i)
	var cue: Dictionary = Net.ammo.last_cue if Net.ammo != null else {}
	var palm: Node3D = palm_l if i == 0 else palm_r
	haptic(h, AMMO_CUE_BUZZ[0], AMMO_CUE_BUZZ[1])
	var sfx := str(cue.get("sfx", ""))
	var played := false
	if sfx != "" and palm != null:
		var path: String = load("res://scripts/firearm.gd").sfx_path(sfx)
		if ResourceLoader.exists(path):
			var a := AudioStreamPlayer3D.new(); a.name = "AmmoDryTick"; a.stream = load(path)
			a.volume_db = -4.0; a.unit_size = 1.0; a.max_distance = 6.0
			palm.add_child(a); a.play(); a.finished.connect(a.queue_free); played = true
	var text := str(cue.get("text", ""))
	if _ammo_hint[i] != null and is_instance_valid(_ammo_hint[i]):   # out of the tree NOW: the new hint keeps the name the probe reads
		var oh: Node = _ammo_hint[i]
		if oh.get_parent(): oh.get_parent().remove_child(oh)
		oh.queue_free()
	_ammo_hint[i] = null
	if text != "" and palm != null:
		var l := Label3D.new(); l.name = "AmmoEmptyHint"; l.text = text
		l.font_size = 36; l.pixel_size = 0.0005; l.outline_size = 8; TextBoard.exempt(l, "hud")
		l.modulate = Color(1.0, 0.35, 0.25); l.outline_modulate = Color(0, 0, 0, 0.9)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED; l.no_depth_test = true; l.position = Vector3(0, 0.07, 0)
		palm.add_child(l); _ammo_hint[i] = l
		var lw: WeakRef = weakref(l)
		get_tree().create_timer(AMMO_HINT_S).timeout.connect(func(): if lw.get_ref(): (lw.get_ref() as Node).queue_free())
	ammo_cue_shown = {"hand": h, "why": why, "text": text, "sfx": sfx if played else "", "buzz": AMMO_CUE_BUZZ, "n": int(cue.get("n", 0)),
		"hint_visible": _ammo_hint[i] != null}

func _ammo_ghost_clear(i: int) -> void:
	if _ammo_ghost[i] != null and is_instance_valid(_ammo_ghost[i]): (_ammo_ghost[i] as Node).queue_free()
	_ammo_ghost[i] = null

func _on_ammo_drawn(mid: String, hand: String) -> void:
	var i := 0 if hand == "L" else 1
	_ammo_ghost_clear(i)
	var p = Props._props.get(mid)
	var pk = _pickup(i)
	if p == null or pk == null or is_instance_valid(pk.picked_up_object):   # (misc8d-1121) never silently: the drawn one falls at the hip
		print("[ammo] %s arrived but NOT put in the %s hand: %s" % [mid, hand, "no prop" if p == null else ("no pickup" if pk == null else "the hand holds %s" % str(pk.picked_up_object.get("prop_id") if pk.picked_up_object.get("prop_id") != null else pk.picked_up_object.name))])
		return
	(p as Node3D).global_position = (palm_l if i == 0 else palm_r).global_position
	pk._pick_up_object(p)
	_ammo_in_hand[i] = {"id": mid, "t": Time.get_ticks_msec()}
	print("[ammo] %s in the %s hand (held=%s)" % [mid, hand, is_instance_valid(pk.picked_up_object) and pk.picked_up_object == p])

## (misc8d-1121) a drawn mag/cell that LEAVES the hand within AMMO_WATCH_MS of arriving while the grip is still closed: say how
var _ammo_in_hand := [{}, {}]
const AMMO_WATCH_MS := 5000
func _ammo_track() -> void:
	for i in 2:
		var pk = _pickup(i)
		_ammo_hand_held[i] = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		var w: Dictionary = _ammo_in_hand[i]
		if w.is_empty(): continue
		var age := Time.get_ticks_msec() - int(w.t)
		var held_id = _ammo_hand_held[i].get("prop_id") if _ammo_hand_held[i] != null else null
		if str(held_id) == str(w.id): 
			if age > AMMO_WATCH_MS: _ammo_in_hand[i] = {}
			continue
		var p = Props._props.get(str(w.id))
		print("[ammo] %s LEFT the %s hand %.2f s after the draw — grip %s, prop %s, hand now holds %s" % [w.id, "L" if i == 0 else "R", age / 1000.0,
			"closed" if grab_held(i) else "open", "FREED/unregistered" if p == null or not is_instance_valid(p) else ("at %s owner %s" % [(p as Node3D).global_position, p.get("owner_peer")]), held_id])
		_ammo_in_hand[i] = {}

func _ammo_pouch(i: int) -> void:
	var m = _ammo_hand_held[i]
	_ammo_hand_held[i] = null
	if Net.ammo == null or m == null or not is_instance_valid(m) or not m.has_meta("ammo_drawn"): return
	if AmmoPools.hip_dist(camera.global_transform, (m as Node3D).global_position) > AMMO_HIP_R: return
	if Net.ammo.pouch(m, (m as Node3D).global_position, camera.global_transform): haptic("L" if i == 0 else "R", 0.2, 0.04)

func _sonic_hip_release(i: int) -> void:
	var st = SonicCells.station(Net.world)
	if st: st.holster_release("L" if i == 0 else "R")

## BOW: your free hand's grip on the string of a bow your OTHER hand holds (an arrow already on it) = draw; let go = shoot
var _drawing := [null, null]
func _try_draw(i: int) -> bool:
	var palm: XRController3D = palm_l if i == 0 else palm_r
	var mine: XRController3D = left if i == 0 else right
	for bw in get_tree().get_nodes_in_group("bow"):
		# (co-op step 6 R1) a LOADED bow someone ELSE holds (I see their arrow on it): my hand takes its string
		if _shared_bow(bw) and bw._nocked.visible and palm.global_position.distance_to(bw.nock_world()) <= bw.DRAW_R:
			if Props.string_take(bw, i, false): bw.string_remote_mine = true; _drawing[i] = bw; return true
		if not bw.is_picked_up() or bw.get_picked_up_by_controller() == mine: continue
		if bw.try_draw(palm): _drawing[i] = bw; return true
	# (xb7a-1116) the free hand on the STRING of a crossbow my other hand holds (uncocked) = cocking it; let go = vr_release (short of
	# the nut the string slaps home; at the nut it latched by itself)
	for xb in get_tree().get_nodes_in_group("crossbow"):
		if not xb.is_picked_up() or xb.get_picked_up_by_controller() == mine: continue
		var bolt = xb.unload_to(palm)                    # (fix9cguns) the free hand on a LOADED bolt lifts it off the rail into the hand
		if bolt != null:
			var pk = _pickup(i)
			if pk != null and not is_instance_valid(pk.picked_up_object): pk._pick_up_object(bolt)
			return true
		if xb.try_draw(palm): _drawing[i] = xb; return true
	return false

## (co-op step 6 R1) a bow another player holds and simulates — its string is mine to draw (Props.string_take)
func _shared_bow(bw) -> bool:
	return Props.coop and Net.online() and not bw.is_picked_up() and bw.owner_peer != Props.my_id() and Props.others_on(bw.prop_id) \
		and not bw.string_remote_mine

func _on_button(hand: String, b: String) -> void:
	if hand == "left" and (b == "ax_button" or b == "by_button"):   # (updater-1107) while the updater ASKS: left X = Yes, left Y = No
		var upd := get_node_or_null("/root/Updater")
		if upd and upd.is_asking(): upd.answer(b == "ax_button"); return
	if hand == "left" and b == "by_button" and floor_prompt_busy:   # (d7a-calib-1115) the floor prompt's SKIP: left Y (= "No", as the updater asks)
		floor_skip(); return
	if b == "menu_button" and hand == "left":
		set_menu(not menu_panel.visible)
	if b == "by_button" and hand == "right":
		# Zeke 10-26: TRIPLE-TAP B = mic on/off ALWAYS; with the WEB power B twice = ball material too (both count the taps
		# and act when they stop, so 3 taps never also flip the balls)
		var pw = get_node_or_null("PowerWebVR")
		var pkr = _pickup(1)                             # (rifle6b) B on a held gun with a FIRE SELECTOR is the selector — its clicks
		var hg = pkr.picked_up_object if pkr else null    #   must not add up to the mic triple-tap (semi→auto→semi→auto = mic off)
		if hg and hg.has_method("owns_face_button") and hg.owns_face_button(): return   # (guns8e-1121, Zeke 11-21) B = the gun's MAG RELEASE — no power, no mic tap
		if pw and pw.has_method("power_takes_by") and pw.power_takes_by(1): return   # (5A fire FIST; 6C W0 C3: ANY power that takes B — never a mic tap)
		if pw: pw.by_press(1)
		if not (hg and hg.get("mech") != null): _b_tap()   # (g7a-1115) B on ANY held gun is the gun's (eject hold / selector tap) — never a mic tap
	if b == "trigger_click" and hand == "right" and Build.pen and not menu_panel.visible:
		Build.pen_down(); Build.pen_move(_pen_tip())

## ---------- THE ONE GRAB RULE (grabrule-1114, DK-48 — Zeke 11-14 answer 11: "switch to BONELAB's") ----------
## BONELAB OpenController: GRAB when the solved grip reaches 0.99, LET GO only when it falls to 0.5, so relaxing a hold never
## drops it. Default solve = the three grip fingers (1.3·g − 0.1) ⇒ grab at raw grip ≥ 0.838 (a FULL squeeze), let go at
## ≤ 0.462 (about HALF) — Zeke's words; IRIS_GRAB_SOLVE=bonelab adds BONELAB's thumb + index terms (FingerMap.CFG.grab_solve). Every grip path reads this ONE state: the XR Tools pickup (props, weapons, climbing, co-op holds —
## pick.grip_rule), the empty-hand grabs below (pocket, holster, bow string, slime, tail/antenna, Iris's hand + cable,
## cloth, the dummy, carrying Iris) and the web power's grip (power_web_vr). Before: pickup 0.8 / 0.6 (XR Tools threshold
## 0.7 ± 0.1), the empty-hand grabs on the RUNTIME's grip_click bool (its own threshold), the web 0.8 / 0.5.
var _grab := [false, false]
var _grab_solved := [0.0, 0.0]
signal grab_changed(i: int, held: bool)
func grab_held(i: int) -> bool: return bool(_grab[i])
func grab_solved(i: int) -> float: return float(_grab_solved[i])

## the solved grip of hand i from the live axes + this hand's EASED touch/thumb (the same values the fingers draw)
func _solved_grip(i: int) -> float:
	var c: XRController3D = left if i == 0 else right
	var th := FingerMap.thumb_term((_fm[i] as FingerMap.Hand).thumb) if _has_touch_sensors(c) else 0.0
	return FingerMap.solved_from(c.get_float("grip"), _index_curl(c), th)

## once per frame, right after the fingers step (rig _process runs before its controllers' children ⇒ before the pickup)
func _step_grab() -> void:
	for i in 2:
		var s := _solved_grip(i)
		_grab_solved[i] = s
		var h := FingerMap.grab_band(bool(_grab[i]), s)
		if h == bool(_grab[i]): continue
		_grab[i] = h
		if h and _sit == null and Motos.try_grab_mount(self, (left if i == 0 else right).global_position): pass   # (moto9-1123) grabbing a bike's handlebar = get on
		if h: _on_grab(i)
		else: _on_grab_release(i)
		grab_changed.emit(i, h)

## ── (body6a-1114, BONELAB PhysHand.SetFriction + RelaxTorqueMult; B&S jumping) THE HAND'S GRIP FRICTION ──
## Each collision hand (palm + finger box) is LOW friction while open — it slides along walls during arm-swing and over props
## instead of catching — and HIGH friction while squeezing (solved grip > 0.5) or bearing weight (support > 0.2), back to low
## only below 0.5 AND 0.1 (hysteresis: no flicker on contact noise). 0 while airborne (B&S: friction 0 while jumping).
## support = how much of a load this hand bears: a held prop's smoothed per-hand load ÷ your one-hand lift, 1 while hanging
## from a climbable. IDLE HAND LIMP: an empty open hand while the OTHER bears > 0.3 pushes at 0.3× (LUMEN's collision hand has
## no wrist servo, so BONELAB's 0.3× wrist torque lands on its push-force cap). IRIS_HANDFRIC=0 ⇒ the old material (A/B).
var _fric_on := [false, false]
var _fric_mat := [null, null]
var hand_support := [0.0, 0.0]          ## (tests) this frame's support per hand
var hand_friction := [-1.0, -1.0]       ## (tests) the friction last set per hand
var _push_base := [-1.0, -1.0]
func _hand_support(i: int) -> float:
	var pk = _pickup(i)
	var o = pk.picked_up_object if pk else null
	if o == null or not is_instance_valid(o): return 0.0
	if o is XRToolsClimbable:                        # (climb6a-1114) the share of my weight this hand really carries
		if climb and climb.get("phys_active"): return clampf(float(climb.hand_kg[i]) / maxf(Strength.lift_kg(self, 1), 1.0), 0.0, 1.0)
		return 1.0
	if o.has_method("hold_load_kg") and o.get("phys_hold") == true:
		var hands := 2 if (o.get("_hold_hands") == 2) else 1
		return clampf(float(o.hold_load_kg()) / float(hands) / maxf(Strength.lift_kg(self, 1), 1.0), 0.0, 1.0)
	return clampf(float(o.get("mass") if o.get("mass") != null else 0.0) / maxf(Strength.lift_kg(self, 1), 1.0), 0.0, 1.0)
func _step_hand_fric() -> void:
	if not HandPhys.handfric: return
	var air: bool = body != null and body.enabled and not body.on_ground
	for i in 2: hand_support[i] = _hand_support(i)
	for i in 2:
		var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
		if ch == null: continue
		_fric_on[i] = HandPhys.friction_on(bool(_fric_on[i]), grab_solved(i), float(hand_support[i]))
		var f := HandPhys.friction_of(bool(_fric_on[i]), air and float(hand_support[i]) < HandPhys.FRIC_SUP_ON)   # (a hand you HANG from isn't jumping)
		if _fric_mat[i] == null:
			_fric_mat[i] = PhysicsMaterial.new(); ch.physics_material_override = _fric_mat[i]
		if not is_equal_approx(float(hand_friction[i]), f):
			(_fric_mat[i] as PhysicsMaterial).friction = f; hand_friction[i] = f
		if float(_push_base[i]) < 0.0: _push_base[i] = float(ch.get("max_push_force"))
		var pk = _pickup(i)
		var empty: bool = pk == null or pk.picked_up_object == null
		var rk := HandPhys.relax_k(empty, grab_solved(i), float(hand_support[i]), float(hand_support[1 - i]))
		var want: float = float(_push_base[i]) * rk
		if not is_equal_approx(float(ch.get("max_push_force")), want): ch.set("max_push_force", want)

## ── (climb6a-1114, B&S RagdollHandClimb) GRAB AFFORDANCE: while an EMPTY hand is right on something I could climb (a
## climbable within ClimbPhys.AFFORD_REACH of the palm) and isn't holding, a soft haptic loop plays (0.5 amplitude, every 0.5 s)
## — you feel you could hold on before you press anything. LUMEN has no per-finger contact test, so every hold is a GRAB grip
## (B&S's 0.2 s pinch loop is unused). IRIS_CLIMBHAPTIC=0 ⇒ off.
var climb: Node3D
var strength_profile: StrengthProfile = null   ## (climb6a-1114) this player's own strength (Strength.profile reads it; null = the human default)
var afford := [false, false]            ## (tests) a grip is available under this hand
var afford_pulses := [0, 0]             ## (tests) loop pulses played
var _afford_t := [0.0, 0.0]
var _afford_q: PhysicsShapeQueryParameters3D
func _step_climb_afford(delta: float) -> void:
	if not ClimbPhys.haptic_on or body == null: return
	if _afford_q == null:
		_afford_q = PhysicsShapeQueryParameters3D.new()
		var sp := SphereShape3D.new(); sp.radius = ClimbPhys.AFFORD_REACH; _afford_q.shape = sp
		_afford_q.collision_mask = Layers.CLIMBABLE; _afford_q.collide_with_areas = false
	var space: PhysicsDirectSpaceState3D = (body as Node3D).get_world_3d().direct_space_state
	for i in 2:
		var pk = _pickup(i)
		var pv: Node3D = palm_l if i == 0 else palm_r
		var ok := false
		if pk and pk.picked_up_object == null and pv and palm_valid(i):
			_afford_q.transform = Transform3D(Basis(), pv.global_position)
			ok = not space.intersect_shape(_afford_q, 1).is_empty()
		afford[i] = ok
		var r: Array = ClimbPhys.afford_tick(float(_afford_t[i]), ok, delta)
		_afford_t[i] = r[0]
		if r[1]:
			afford_pulses[i] = int(afford_pulses[i]) + 1
			haptic("L" if i == 0 else "R", ClimbPhys.AFFORD_AMP, 0.05)

func _on_grab(i: int) -> void:
	if not palm_valid(i): return                     # an untracked hand is nowhere: nothing to take (bug pass 1)
	if _try_pocket(i) or _try_sonic_hip(i) or _try_gun_hip(i): _squeeze_taken(i); return
	if not _try_draw(i) and not _try_slime(i) and not _try_tug(i) and not _try_iris_hand(i) and not _try_iris_cable(i) and not _try_cloth(i) and not _try_dummy(i) and not _try_earth_rock(i): _try_carry(i)

## (fix9b-1126, xr/ammocellmp M1 red on 9B) a pocket / hip DRAW takes this squeeze — XR Tools' FunctionPickup acts on the SAME grip
## press on its own: with nothing near, its closest_object is the RANGED pick (3 m along the aim), so a hand closing at the hip pouch
## grabbed a gun across the armory (the railgun stand's left hip → armory_pulse_pistol, ~2.4 m) and the drawn cell arrived into a full
## hand ("NOT put in the L hand: the hand holds armory_pulse_pistol"). BONELAB: a body slot owns the grip inside its volume; force grab
## is a separate gesture. So: ranged grab OFF for this hand until the grip opens, and its target recomputed now (near grabs only).
var _ranged_off := [false, false]
func _squeeze_taken(i: int) -> void:
	var pk = _pickup(i)
	if pk == null or not pk.ranged_enable: return
	pk.ranged_enable = false; _ranged_off[i] = true
	if pk.has_method("_update_closest_object"): pk._update_closest_object()
func _squeeze_restore(i: int) -> void:
	if not _ranged_off[i]: return
	_ranged_off[i] = false
	var pk = _pickup(i)
	if pk != null: pk.ranged_enable = true

func _on_grab_release(i: int) -> void:
	_squeeze_restore(i)                              # (fix9b-1126) the ranged grab a pocket/hip draw switched off comes back
	_carry_release(i)
	_pocket_throw(i)                                 # (spleef2-1105)
	_sonic_hip_release(i)                            # (props-1108)
	_ammo_pouch(i)                                   # (d7c-ammo-1115)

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
		_mic_icon = Label3D.new(); _mic_icon.text = "MIC OFF"; _mic_icon.font_size = 36; _mic_icon.pixel_size = 0.0010; TextBoard.exempt(_mic_icon, "hud")
		_mic_icon.outline_size = 8; _mic_icon.modulate = Color(1.0, 0.3, 0.3); _mic_icon.no_depth_test = true
		_mic_icon.position = Vector3(0.0, -0.24, -0.8)
		camera.add_child(_mic_icon)
	if _mic_icon: _mic_icon.visible = off

## one haptic pulse on a hand, scaled by the Haptics comfort setting (Haptics.gd builds the vocabulary)
## (damage6a-1114) damage.gd's fists: the controller's grip on hand i (0 = left) — > 0.82 is a fist (a punch, not a slap)
func grip_of(i: int) -> float:
	var c = left if i == 0 else right
	return c.get_float("grip") if c else 0.0

## (damage6a-1114) is hand i holding something (then the HELD thing hits for it — impacts.gd → damage.gd)
func holding_in(i: int) -> bool:
	var c = left if i == 0 else right
	var pk = c.find_child("FunctionPickup", true, false) if c else null
	return pk != null and pk.get("picked_up_object") != null and is_instance_valid(pk.picked_up_object)

func haptic(side: String, amp: float, secs: float, freq := 0.0) -> void:
	var k := float(Settings.get_value("comfort", "haptics"))
	if k <= 0.0: return
	var c: XRController3D = left if side == "L" else right
	if c: c.trigger_haptic_pulse("haptic", freq, clamp(amp * k, 0.0, 1.0), secs, 0.0)

## THE BIG MENU AT NIGHT (batch3safety-1107, Zeke 11-06 21:56: "what is wrong with the menu here? It is dark, really hard to
## see" — wrist ▸ Menu, night in the temple). XR Tools' Viewport2Din3D is SHADED by default (unshaded = false in its .tscn):
## the panel was lit by the scene, so at night it went as dark as the night. Now: UNSHADED (no scene light, no shadows), NO
## FOG, and the texture drawn × 1/tonemap_exposure so the world's FILMIC exposure (0.82, world.gd) brings it back to the
## colours the menu was drawn in — the same panel at noon and at midnight.
const PANEL_EXPOSURE := 0.82              ## world.gd env.tonemap_exposure
static func bright_panel(p: Node) -> void:
	if p == null: return
	p.set("unshaded", true)
	var m = p.get("_screen_material")
	if not (m is StandardMaterial3D): return
	var k := 1.0 / PANEL_EXPOSURE
	(m as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	(m as StandardMaterial3D).disable_fog = true
	(m as StandardMaterial3D).disable_receive_shadows = true
	(m as StandardMaterial3D).albedo_color = Color(k, k, k, 1.0)
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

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
		if block and turn.has_method("release_crouch"): turn.release_crouch()   # (7A) scrolling a menu never leaves me crouched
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
		var at := head.origin + (fwd * 1.0 + Vector3(0, -0.12, 0)) * tracking_scale
		# its FRONT (+Z) must face me: looking_at(fwd) puts −Z away from my head (it was looking_at(−fwd) ⇒ I saw its BACK,
		# mirrored text — measured in a sim screenshot 10-26; nobody had opened it in VR before)
		# (avatarscale-1105) ×tracking_scale big + far: the same panel to a giant's (scaled) eyes and laser
		menu_panel.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP).scaled_local(Vector3.ONE * tracking_scale), at)

func _apply_settings() -> void:
	var smooth: bool = Settings.get_value("comfort", "turn_mode") == "smooth"
	turn.turn_mode = 2 if smooth else 1      # XRToolsMovementTurn.TurnMode SMOOTH / SNAP
	turn.step_turn_angle = float(Settings.get_value("comfort", "snap_angle"))
	turn.smooth_turn_speed = float(Settings.get_value("comfort", "smooth_turn_speed"))
	if "crouch_enabled" in turn: turn.crouch_enabled = bool(Settings.get_value("comfort", "stick_crouch"))   # (7A)
	move.max_speed = gait_speeds().x / tracking_scale
	var tele: bool = Settings.get_value("comfort", "locomotion") == "teleport"
	if teleport and status_mult() <= 0.0: tele = false        # (6C water W4) FROZEN: no teleport hop either (Q8: no walking)
	move.enabled = not tele and _sit == null           # seated = no walking or teleporting away from your own body
	if teleport: teleport.enabled = tele and _sit == null
	vignette.visible = bool(Settings.get_value("comfort", "vignette"))
	# being solid to yourself is a FACT of the game (Zeke 10-22), not a setting — HAND_MASK always includes SELF_BODY
	display_name = Settings.get_value("profile", "name")

func get_pose() -> Dictionary:
	var pw = get_node_or_null("PowerWebVR")
	return {"head": camera.global_transform, "left": _palm_pose(0), "right": _palm_pose(1), "curl": curl(), "fbt": fbt_targets(),
		"gest": gestures.shown if gestures else [0, 0], "floor": global_position.y,   # floor = what MY avatar stands on (10-30 parity)
		# (w5-netvis 11-16) everyone else sees my climbing legs + the icicle / ice ball in my hands (PosePack state byte)
		"climb": str(climb.climb_state(body)) if climb and climb.has_method("climb_state") else "",
		"ice": pw.held_ice_fracs() if pw and pw.has_method("held_ice_fracs") else []}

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
## (grabfix-1108, Zeke 11-08: "the web goes ~30° off my finger" — it fired down the controller AIM pose, which the hand I see
## doesn't follow) THE WEB-SHOOTER: [origin, dir] = the underside of the visible wrist, along the visible middle-finger line.
## With my avatar: its hand (avatar_body.web_muzzle). Hand boxes only: the same frame from the palm pose (PALM_TILT, wrist
## ~4.5 cm behind the palm point). Strands, balls and the probe all read this one function.
const _AB := preload("res://scripts/avatar_body.gd")
func web_muzzle(i: int) -> Array:
	if own_body and is_instance_valid(own_body) and own_body.get("ready_ok") and own_body.has_method("web_muzzle"):
		var m: Array = own_body.web_muzzle(i)
		if m.size() == 2: return m
	var P := _palm_pose(i)
	var b: Basis = P.basis.orthonormalized() * Basis(Vector3.RIGHT, -deg_to_rad(_AB.PALM_TILT))
	var dir: Vector3 = (b * Vector3.FORWARD).normalized()
	return [P.origin - dir * 0.045 + (b.x if i == 0 else -b.x) * 0.004, dir]

## TEST HOOK (grabfix-1108 land): headless suites have no palm tracking, so the muzzle would sit on the REST palm and ignore
## the suite's aim — a suite sets the palm it wants here (null = real tracking). Never set by the game.
var test_palm := [null, null]
## raw = true: without the blocked-hand gap below (d7a-body-1115: the avatar mapping's torso/head touch measures the REAL palm —
## my own collision hand stops on my AVATAR's chest, so the gapped palm reads "off my chest" on a broad avatar)
## (swing9) hand i holds a climbable (a bar, a hold, a rung) right now
func holds_climbable(i: int) -> bool:
	var pk = _pickup(i)
	return pk != null and is_instance_valid(pk.picked_up_object) and pk.picked_up_object is XRToolsClimbable

func _palm_pose(i: int, raw := false) -> Transform3D:
	if test_palm[i] is Transform3D: return test_palm[i]
	var pp: XRController3D = palm_l if i == 0 else palm_r
	if _hand_on_obj[i] is Transform3D: return _hand_on_obj[i]
	if not palm_valid(i): return _untracked_palm(i)      # (bug pass 7) never the rig origin (= my FEET) — see _untracked_palm
	if raw: return pp.global_transform
	# (10-26, field test P0 "hands penetrate mugs before a delayed response"): the hand you SEE stops where the physics hand
	# stopped (a table, a mug, a wall) instead of sinking in — offset by how far the collision hand was held back from its
	# controller (BONELAB). Big gaps (> 30 cm: stuck behind a wall) show the real hand again.
	var c: XRController3D = left if i == 0 else right
	var ch = c.get_node_or_null("CollisionHand") if c else null
	if ch:
		var gap: Vector3 = (ch as Node3D).global_position - hand_target(i).global_position
		# (swing9-1123, DK-9-T — Zeke VR 11-22 22:11:50 "grabbing the swing bar kind of DISCONNECTS from my hand") a hand HOLDING a
		# climbable is drawn on its grip at ANY gap: XR Tools pins the collision hand to the climb handle, but past 30 cm this
		# showed the REAL hand again — and a body swinging under a bar puts the controller 30–60 cm off the bar (the body moves
		# on the arc, your arm doesn't) ⇒ the hand you saw jumped off the bar mid-swing. Same rule as a held prop (7A): the hand
		# you see stays on what it holds. Guard: unit barswing9_unit B1 (every climbable, gap 0.5 m).
		if gap.length() > 0.004 and (gap.length() < 0.3 or holds_climbable(i)):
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
		pc.transform = g.transform * _scaled(grip_to_palm(i == 0, str(tr.profile) if tr else ""))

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
## (nanguard-1124, BONELAB "Unstick controllers" → PhysicsRig.ResetHands) RESET HANDS — wrist ▸ Reset hands, Settings ▸ Reset hands:
## let go of EVERYTHING both hands hold (props through XR Tools' drop ⇒ `dropped` ⇒ Props.local_dropped, i.e. the normal net-synced
## release; climb grips; web strands), with NO throw (what I held keeps no velocity from a stuck hand), then put both collision hands
## back ON their targets with zero velocity / no velocity history. It moves no body: my hands are streamed relative to my head and
## clipped by the server's reach check every pose (Net POSE PLAUSIBILITY), so a hand back on its controller is exactly the pose the
## server expects — nothing goes through Teleport. A non-finite controller pose leaves that hand where it is (BONELAB SetHand N4).
## → {dropped, snapped} for tests
func reset_hands() -> Dictionary:
	var dropped: Array = []
	for c in [left, right]:
		var pk = c.find_child("FunctionPickup", true, false) if c else null
		if pk and is_instance_valid(pk.picked_up_object):
			var o = pk.picked_up_object
			pk.drop_object()
			if o is RigidBody3D and not (o as RigidBody3D).freeze and not dropped.has(o): dropped.append(o)
	var pw = find_child("PowerWebVR", true, false)
	if pw and pw.has_method("drop_all"): pw.drop_all()
	for o in dropped:
		if is_instance_valid(o) and not (o as RigidBody3D).freeze and o.get("is_picked_up") != null and not o.is_picked_up():
			o.linear_velocity = Vector3.ZERO; o.angular_velocity = Vector3.ZERO      # no throw out of a stuck hand
	var snapped := 0
	for i in 2:
		_hand_on_obj[i] = null
		var c: XRController3D = left if i == 0 else right
		var ch = c.get_node_or_null("CollisionHand") if c else null
		if ch == null: continue
		var tgt := hand_target(i).global_transform
		if not PhysSafe.good([tgt], "rig_xr.gd:reset_hands"): continue
		(ch as Node3D).global_transform = tgt
		if ch.get("hand_velocity") != null: ch.set("hand_velocity", Vector3.ZERO)     # (force_body's push speed: an AnimatableBody, no velocity of its own)
		if ch.get("_vel_hist") is Array: (ch.get("_vel_hist") as Array).clear()
		if ch.get("_last_movement") != null: ch.set("_last_movement", Vector3.ZERO)
		(ch as Node3D).force_update_transform()
		snapped += 1
	haptic("L", 0.3, 0.06); haptic("R", 0.3, 0.06)
	show_notice("Hands reset" + (" — let go of %d thing%s" % [dropped.size(), "" if dropped.size() == 1 else "s"] if not dropped.is_empty() else ""))
	print("[hands] reset: dropped %d, snapped %d hand(s)" % [dropped.size(), snapped])
	return {"dropped": dropped.size(), "snapped": snapped}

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
			t.transform = _scaled(grip_to_palm(i == 0, str(tr.profile) if tr else ""))
		var on: bool = g.get_has_tracking_data()
		if on == _palm_tgt_on[i]: continue
		_palm_tgt_on[i] = on
		if on: ch.add_target_override(t, PALM_TARGET_PRIORITY)
		else: ch.remove_target_override(t)

## a hand whose palm pose can be trusted: its own palm pose, or the grip pose it falls back on, is tracked. A hand with
## neither is NOWHERE (its nodes sit at the rig origin) — nothing may be grabbed, carried or pulled from there.
## a real-hand offset (palm from grip) in my scaled world: the runtime's own poses come scaled already, a fixed table doesn't
func _scaled(x: Transform3D) -> Transform3D: return Transform3D(x.basis, x.origin * tracking_scale)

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
	var eye_h: float = clampf(camera.global_position.y - global_position.y, 0.9, 2.1 * maxf(tracking_scale, 1.0))    # the rig origin is the floor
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

## (fingers6a-1114, DK-48) BONELAB's mapping (finger_map.gd): index = trigger + an eased 0.3 while the finger rests on it
## (was a 0 → 0.4 STEP); middle/ring/little = 1.3·grip − 0.1; the thumb eases at 25/s (was a 0.1 ↔ 0.75 step). The eased
## touch/thumb advance ONCE per frame in _step_fingers (_process); curl()/thumb_curl() only read them (get_pose calls curl()
## on the network tick too — reading twice must not step twice).
var _fm := [FingerMap.Hand.new(), FingerMap.Hand.new()]
func _step_fingers(delta: float) -> void:
	for i in 2:
		var st := input_state(i)
		_fm[i].step(delta, bool(st.trigger_touch) or float(st.trigger) > 0.02, bool(st.thumb_down))

func _index_curl(c: XRController3D) -> float:
	var i := 0 if c == left else 1
	return (_fm[i] as FingerMap.Hand).fingers(c.get_float("grip"), c.get_float("trigger"), _has_touch_sensors(c)).y

## thumb curl per hand: on a surface (stick / A / B / X / Y / thumbrest) = down across the controller, else lifted
func thumb_curl() -> Vector2:
	var o := Vector2(-1, -1)        # -1 = no sensor: avatar_body derives it from grip + trigger as before
	for i in 2:
		var c: XRController3D = left if i == 0 else right
		var pk = _pickup(i)
		if pk and is_instance_valid(pk.picked_up_object): continue      # holding: the object's shape decides (hand_curl)
		if _has_touch_sensors(c): o[i] = (_fm[i] as FingerMap.Hand).thumb
	return o

func curl() -> Vector4:
	var c := Vector4(FingerMap.grip_fingers(left.get_float("grip")), _index_curl(left), FingerMap.grip_fingers(right.get_float("grip")), _index_curl(right))
	for i in 2:
		var pk = _pickup(i)
		var obj = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		if obj and obj.has_method("hand_curl"):
			var hc: Vector2 = obj.hand_curl(pk)
			# (holdposes-1114) a pose whose index rides the TRIGGER (pistol) keeps the live trigger finger in the curl bytes — that
			# is how every other player sees the finger come off / squeeze the trigger (no extra bytes); else the object's shape
			var hp: String = obj.hold_pose(pk) if obj.has_method("hold_pose") else ""
			if hp != "" and HoldPoses.uses_index(hp, 1): hc.y = c.y if i == 0 else c.w
			if i == 0: c.x = hc.x; c.y = hc.y
			else: c.z = hc.x; c.w = hc.y
	return c

## (holdposes-1114, DK-48) the hand pose per hand for what it holds (hold_poses.gd grip types; "" = empty hand) — my own avatar
func hold_poses() -> Array:
	var o := ["", ""]
	for i in 2:
		var pk = _pickup(i)
		var obj = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		if obj and obj.has_method("hold_pose"): o[i] = obj.hold_pose(pk)
		elif obj == null and _drawing[i] != null: o[i] = "nock"      # (g7a-1115, B&S G3) the hand on the STRING keeps the arrow's draw hook
	return o

## A short message floating in front of your eyes for a few seconds.
## (updater-1107, Zeke decision 3: ALWAYS ask) the question stays in view until it's answered — LEFT X = Yes, LEFT Y = No
func _on_update_asked(text: String) -> void:
	var upd := get_node_or_null("/root/Updater")
	while upd and upd.is_asking() and is_inside_tree():
		show_notice(text + "\nLEFT X = Relaunch now   ·   LEFT Y = Later")
		await get_tree().create_timer(3.0).timeout

## (textui-1109, DK-53) THE ONE HINT: wrapped to ≤ 28° wide, 20° below eye level, lazy-follow — scripts/ui/hint_text.gd
var _notice: HintText
func show_notice(t: String, secs := 3.5) -> void:
	if not _notice:
		_notice = HintText.make(camera)
		add_child(_notice)
	_notice.show_text(t, secs)

## Touch: when one of my hands meets another player's hand — high-five, fist-bump, a tap — I feel
## a buzz and hear a slap whose loudness follows how hard we hit. They detect the same contact on
## their side from their own view, so both people feel it. (Grabbing/holding hands = with avatars.)
## PHYSICS HOLD visuals (prop.gd): a held thing that's blocked (table, wall) or too heavy to follow stays where
## physics puts it — my hand stays ON it, a faint ghost shows where my real hand is (BONELAB), and I feel a
## strain rumble when I'm at the limit of my strength.
var _ghosts: Array[MeshInstance3D] = []
const GHOST_GAP := 0.04                         ## the ghost hand shows past this gap (the drawn hand is on the item at any gap, 7A)
static var hand_on_item := OS.get_environment("IRIS_HAND_ON_ITEM") != "0"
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
		# (7A, h7a-hands-1115; B&S: the visible hand is ALWAYS IK'd onto the item's grip — research 7a §1.3/§1.7 item 2) the hand I SEE
		# sits on the held thing at EVERY gap — 6C only moved it there past 4 cm, so up to 4 cm of hand-vs-item separation was drawn
		# by design (Zeke 22:35 "the left item floats beside the hand"; hypothesis H3). The GHOST (where my real hand is) still
		# shows only past GHOST_GAP. A/B: IRIS_HAND_ON_ITEM=0 = the 6C rule.
		var held_phys: bool = obj != null and obj.get("phys_hold") == true
		var apart: bool = held_phys and obj.hold_gap > GHOST_GAP
		var on_item: bool = held_phys and (hand_on_item or apart)
		if on_item:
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
		_hand_on_obj[i] = (obj.hand_pose_for(pk) * pk.transform.affine_inverse() * palm_rel) if on_item else null
		# (mount9c-1127, Zeke VR 11-27 15:45 "your hands … physically on the bike") a hand that took its handlebar is DRAWN on the grip
		# (BONELAB Grip attach) wherever the controller drifts, until the grip is released (Motos.hand_on = MotoControls.on_bar's lock)
		if not on_item and Motos.riding != null and bool(Motos.hand_on[i]):
			var off: Vector3 = Motos.riding.grip_point(i) - h.global_position
			box.global_position = ch.global_position + off
			var pp0: Transform3D = (palm_l if i == 0 else palm_r).global_transform
			_hand_on_obj[i] = Transform3D(pp0.basis, pp0.origin + off)
		# (bowfix-1114, fix 7) drawing past full draw: the hand I SEE stays on the string at the nock (the controller goes on back)
		var dbw = _drawing[i]
		if not apart and dbw != null and is_instance_valid(dbw) and dbw.get("overdraw_w") is Vector3 and (dbw.overdraw_w as Vector3).length() > 0.005 \
				and dbw.drawing_hand == (palm_l if i == 0 else palm_r):
			var pp: Transform3D = (palm_l if i == 0 else palm_r).global_transform
			_hand_on_obj[i] = Transform3D(pp.basis, pp.origin + dbw.overdraw_w)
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
const HOLDING_DROP := Layers.HOLD_DROP   # HELD | MY_HANDS (+ proxy8e: HAND_SKIN_HELD, a held gun's hand skin — hand_skin.gd mirrors it)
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
## arrow — quivers removed 11-06 —, the web power's trigger grab, the web catch, chess) — an object that never physically ENTERED the area never
## EXITS it, so it stays in the list forever; the next grip anywhere "grabs" it from across the world and the hold spring
## drags it to the hand (smashing whatever is in the way) until the slip rule lets go. FIX: every physics tick drop any
## entry that is gone, or not overlapping the grab area AND farther than GRAB_MEMORY_M from the hand (held = kept).
const GRAB_MEMORY_M := 0.6
const PropScript := preload("res://scripts/prop.gd")   ## (gfgrab-1123) its static grab-reach helpers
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

var _finger_boxes: Array = []        ## [left, right] FingerBox (fingercol-1114)
## the finger boxes follow each hand's live curl (eased in finger_map) once per tick; off while that hand holds anything
## (solid9-1123) the collision palm + finger slab turn WITH the drawn hand (avatar_body PALM_TILT about the palm normal) while my
## avatar's hands show; the plain controller blocks are square ⇒ 0. finger_box.gd §solid9 has the why; guard unit/hand_hug_unit.
var _hand_tilt := 0.0
var _hand_fit := [{}, {}]            ## (solid9) per hand: FingerBox.fit_palm of my drawn avatar ({} = PALM_BOX)
var _hand_fit_model := 0             ## the avatar model the fit was taken from
var _fit_key := [Vector2(-1, -1), Vector2(-1, -1)]   ## (solid9) the (fold, grip) each hand's fingers were last fitted at
var _fit_age := [0, 0]
func _hand_tilt_step() -> void:
	var want := 0.0
	var shown: bool = own_body != null and own_body.visible and own_body.get("ready_ok")
	if shown: want = float(own_body.get_script().PALM_TILT)
	# (solid9) the palm box + knuckle line FITTED to the drawn palm, once per avatar (needs one drawn frame: wrist_rel)
	var mid: int = own_body.model.get_instance_id() if shown and own_body.get("model") else 0
	var refit := mid != _hand_fit_model and mid != 0 and own_body.get("wrist_rel") is Array and own_body.wrist_rel[0] is Transform3D and own_body.wrist_rel[1] is Transform3D
	if not shown and _hand_fit_model != 0: _hand_fit = [{}, {}]; _hand_fit_model = 0; refit = false; _hand_tilt = -1.0
	if want == _hand_tilt and not refit: return
	_hand_tilt = want
	if refit:
		_hand_fit_model = mid
		for i in 2:
			var pts := PackedVector3Array()
			for p in own_body.palm_points(i): pts.append((own_body.wrist_rel[i] as Transform3D) * p)
			_hand_fit[i] = FingerBox.fit_palm(pts, i == 0, want)
	_apply_hand_shapes()

## palm box (fitted or PALM_BOX × scale) + the finger slab's tilt/knuckle line, on both collision hands
func _apply_hand_shapes() -> void:
	var hs := maxf(tracking_scale, 1.0)
	for i in 2:
		var c: XRController3D = left if i == 0 else right
		var ch = c.get_node_or_null("CollisionHand") if c else null
		if ch == null: continue
		var fit: Dictionary = _hand_fit[i]
		for n in ch.get_children(true):
			if n is CollisionShape3D and n.name == "Palm" and n.shape is BoxShape3D:
				(n.shape as BoxShape3D).size = fit.size if not fit.is_empty() else PALM_BOX * hs
				n.transform = fit.xf if not fit.is_empty() else FingerBox.palm_xf(i == 0, hs, maxf(_hand_tilt, 0.0))
		if i < _finger_boxes.size():
			(_finger_boxes[i] as FingerBox).set_tilt(maxf(_hand_tilt, 0.0))
			(_finger_boxes[i] as FingerBox).set_knuckle(fit.kn if not fit.is_empty() else Vector2.INF, (fit.size as Vector3).y if not fit.is_empty() else 0.0)

func _finger_box_step(delta: float) -> void:
	_hand_tilt_step()
	for i in mini(_finger_boxes.size(), 2):
		var c: XRController3D = left if i == 0 else right
		if c == null: continue
		var pk = _pickup(i)
		var holding: bool = pk != null and is_instance_valid(pk.picked_up_object)
		(_finger_boxes[i] as FingerBox).step(delta, _index_curl(c), FingerMap.grip_fingers(c.get_float("grip")), holding)
		# (solid9) one box per drawn phalanx (FingerBox.fit_all on avatar_body.finger_rel) while my avatar's hands show — refit when
		# the curls move (> 0.02, at most every 3rd tick: fit_all is ~0.4 ms in GDScript) or every 30 ticks (a gesture), not every
		# tick: the palm-frame fingers change only with the curl
		var fbx: FingerBox = _finger_boxes[i]
		if _hand_fit_model != 0 and own_body and own_body.visible:
			own_body.want_finger_rel = true
			var fr = own_body.finger_rel[i]
			var key := Vector2(fbx.fold, fbx.grip)
			_fit_age[i] += 1
			if fr is PackedVector3Array and ((key.distance_to(_fit_key[i]) > 0.02 and _fit_age[i] >= 3) or _fit_age[i] >= 30):
				_fit_key[i] = key; _fit_age[i] = 0
				var pointing := fbx.grip - fbx.fold > 0.7   # (the analytic slab draws a pointing index — finger_box._sync3's rule)
				fbx.set_fingers_fit(FingerBox.fit_all(fr, own_body.finger_is_index[i], not pointing, maxf(_hand_tilt, 0.0)))
		elif fbx.fit_active():
			var none := []
			for g in FingerBox.FIT_GROUPS: none.append({})
			fbx.set_fingers_fit(none); _fit_key[i] = Vector2(-1, -1)
		# (7A) the slab + presser reach the DRAWN fingertip: read it while the index is straight (and not holding)
		if not holding and _index_curl(c) < 0.35 and own_body and own_body.visible and own_body.get("ready_ok"):
			var tr = (own_body.get("tip_rel") as Array)[i] if own_body.get("tip_rel") is Array else null
			if tr is Vector3: (_finger_boxes[i] as FingerBox).observe_reach(tr)
		if pk != null: _grab_reach_step(i, c, pk, holding)

## ═══ (gfgrab-1123, DK-GF-2) THE GRAB REACHES THE FINGERS, AND THE FINGERS DON'T SHOVE WHAT THE HAND CLOSES ON ═══ Zeke VR 11-23 22:46:
## "how can my FINGERS affect the object (push it) when I can't grab it?" — spec bonelab_gun_system_2026-11-21.md §1 (the grab volume holds
## the fingers by construction). (1) XR Tools only offers what is inside its grab sphere (12 cm × scale round the palm) while the finger slab
## runs to the DRAWN tip (16–21 cm on big-handed avatars): the sphere now grows to the finger each tick (prop.grab_sphere_r; prop.can_pick_up
## takes a thing past the old palm sphere ONLY by a finger on it). (2) While the hand CLOSES (grip > CLOSE_GRIP, nothing held) on its grab
## target (XR Tools' closest_object), that loose prop stops colliding with this hand (prop._except_hand — the same exception a hold uses),
## so the curling finger slab can't flick a shell / round / bolt out from under it before the grab lands. Let go without a grab ⇒ back
## after the 0.2 s release grace. Guard: harness unit/gfgrab_unit.gd R1/S1.
const CLOSE_GRIP := 0.08
var _closing_ex := [null, null]          ## per hand: the prop its closing hand is excepted from
var closing_excepts := 0                 ## (tests)
var test_grip := [-1.0, -1.0]            ## (tests) ≥ 0: this hand's grip value for the closing rule (headless has no controller input)
func _grab_reach_step(i: int, c: XRController3D, pk, holding: bool) -> void:
	var gc = pk.get("_grab_collision")
	if gc is CollisionShape3D and (gc as CollisionShape3D).shape is SphereShape3D:
		var sr := ((gc as CollisionShape3D).shape as SphereShape3D)
		var want_r: float = PropScript.grab_sphere_r(pk) if not holding else float(pk.grab_distance)
		if absf(sr.radius - want_r) > 0.002: sr.radius = want_r
	var ch = (left if i == 0 else right).get_node_or_null("CollisionHand")
	if ch == null: return
	var tgt = pk.get("closest_object")
	var want = null
	var gv: float = float(test_grip[i]) if float(test_grip[i]) >= 0.0 else c.get_float("grip")
	if not holding and gv > CLOSE_GRIP and tgt is RigidBody3D and is_instance_valid(tgt) and tgt.has_method("_except_hand") \
			and not tgt.is_picked_up() and not tgt.freeze:
		want = tgt
	var cur = _closing_ex[i]
	if cur == want: return
	_closing_ex[i] = want
	if cur != null and is_instance_valid(cur) and not (holding and pk.picked_up_object == cur):
		var h = ch
		get_tree().create_timer(0.2).timeout.connect(func(): if is_instance_valid(cur) and is_instance_valid(h) and not cur._held_by_hand(h) and not _closing_ex.has(cur): cur._except_hand(h, false))
	if want != null: want._except_hand(ch, true); closing_excepts += 1

func _physics_process(delta: float) -> void:
	_prune_grab_memory()
	_finger_box_step(delta)
	_iris_hand_exceptions()
	_holding_hand_masks()
	_palm_follow_grip()
	_slime_follow()
	_cloth_follow()
	_dummy_follow()
	_earth_rock_check()
	_pocket_track()
	_ammo_track()                                    # (d7c-ammo-1115)
	_stand_exceptions()
	_bow_arrow_exceptions(delta)
	_auto_nock()
	_hold_visuals(delta)
	# (int7a-1116, h7a crouch × 5A/7A jet flight) stick DOWN is a hand's jet THROTTLE while flying (power_web_vr, per-hand sticks) —
	# never also a crouch (it would shrink my capsule mid-air every time I throttle the right hand down)
	if turn and "crouch_blocked" in turn:
		var pwc = get_node_or_null("PowerWebVR")
		var pweb = pwc.get("web") if pwc != null else null
		# (bp_rig_1116 #2) …and never while the RIGHT hand holds a web strand: its stick Y reels the line in/out (web_sling)
		turn.crouch_blocked = pwc != null and (pwc.get("jet_flying") == true or (pweb != null and is_instance_valid(pweb) and pweb.is_on(1)))
	# what I'm carrying slows me (Strength)
	var held_kg := 0.0
	var counted := []                                              # a two-handed object counts once (sweep 5 #6)
	for hi in 2:
		var pk = _pickup(hi)                                       # (g7a F3) cached — was a recursive find_child ×2 every physics tick
		if pk and pk.get("picked_up_object") and is_instance_valid(pk.picked_up_object) and pk.picked_up_object is RigidBody3D and pk.picked_up_object.get("jointed") != true and not pk.picked_up_object in counted:
			counted.append(pk.picked_up_object); held_kg += Props.carry_share_kg(pk.picked_up_object)   # (carry-1105: shared ⇒ my share)
	move.max_speed = gait_speeds().x / tracking_scale * (Strength.carry_slow(self, held_kg) if held_kg > 0.0 else 1.0) * status_mult()
	var tele: bool = Settings.get_value("comfort", "locomotion") == "teleport"
	move.enabled = not tele and _sit == null          # seated: no walking/teleporting away from your own body
	if teleport: teleport.enabled = tele and _sit == null
	for h in [left, right]:
		var ch = h.get_node_or_null("CollisionHand")
		if not ch: continue
		var p: Vector3 = ch.global_position
		if not _speed.has(h): _speed[h] = TouchGrade.Speed.new()
		if delta > 0.0: _hand_vel[h] = (_speed[h] as TouchGrade.Speed).add(delta, p, Time.get_ticks_usec() * 1e-6, Engine.get_process_frames())   # WALL time, per frame (xb8b): see TouchGrade.Speed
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
	own_body.real_size = not bool(Settings.get_value("profile", "match_height"))
	var hm := float(Settings.get_value("profile", "height_m"))
	if own_body.setup(aid, hm):
		self_body.process_mode = Node.PROCESS_MODE_DISABLED; self_body.collision_layer = 0
		for hb in _hand_boxes: hb.visible = false
		print("[body] my physical body: ", own_body.physique.describe())
		own_body.physique.set("carry", self)        # (wristmenu3-1109) my segments ride me between drawn frames
		set_tracking_scale(own_body.tracking_scale(hm) if own_body.real_size else 1.0)
		if own_body.size_note != "": show_notice.call_deferred(own_body.size_note)
	else: set_tracking_scale(1.0)
	if has_node("/root/Net"): Net.send_look()           # (avatarscale-1105) others see my body at the size I see it

## ---------- TRACKING SCALE (avatarscale-1105, docket A7; the method: avatar_body.gd § TRACKING SCALE) ----------
## My real motion × tracking_scale = my avatar's: XROrigin3D.world_scale (= XRServer.world_scale) scales every tracked pose —
## the head (so standing puts my eyes at the AVATAR's eye height, and a real 50 % crouch is a 50 % crouch of the avatar),
## both hands (reach ×s), and the eyes' IPD (a giant sees the world smaller). XR Tools' PlayerBody already sizes its capsule
## (height, radius, head) by world_scale ⇒ my collider is the avatar's size (a 2.4 m giant is a 2.4 m capsule: it does NOT
## fit through a 2 m door — VRChat keeps human colliders; we follow Prismic247's ScaledColliderSystem). Here the rest that
## world_scale doesn't reach: walk/run speed ×s, jump height ×s (take-off speed ×√s), the grab sphere + palm box (×s for a
## bigger hand; never smaller than a human's — CCD needs ≥ 3 cm hands), the palm-from-grip offset, the ledge reach. Heights
## the rig MEASURES (calibration, "I'm standing", the headset re-mount fix) stay in REAL metres: tracked ÷ s.
## 1 = no scaling: Settings ▸ "Match my height", no avatar, or an avatar as tall as me.
var tracking_scale := 1.0
func set_tracking_scale(s: float) -> void:
	s = clampf(s if is_finite(s) else 1.0, 0.25, 4.0)
	tracking_scale = s
	world_scale = s
	if move: move.max_speed = gait_speeds().x / s
	var hs := maxf(s, 1.0)
	for c in [left, right]:
		var ch = c.get_node_or_null("CollisionHand") if c else null
		if ch == null: continue
		var fbx = ch.get_node_or_null("FingerBox")
		if fbx: fbx.set_scale(hs)
		var pk = ch.get_node_or_null("FunctionPickup")
		if pk:
			pk.grab_distance = PALM_GRAB_M * hs
			pk.ranged_distance = 3.0 * s
	_hand_fit_model = 0; _apply_hand_shapes()   # (solid9) the palm boxes (refit to the drawn palm next tick)
	print("[body] tracking scale ×%.3f (my eyes %.2f m%s)" % [s, own_body.eye_height() if own_body and own_body.ready_ok else -1.0,
		"" if s == 1.0 else ", the avatar's own height"])
const PALM_BOX := Vector3(0.03, 0.085, 0.09)
## (stride-1105, Zeke 11-05) my walk (x) + full-sprint (y) speed in the WORLD, m/s — from my avatar's OWN leg length (Gait:
## Froude scaling around a 1.40 / 8.0 m/s adult) × Settings ▸ Comfort ▸ speed multiplier. ⚠ XR Tools' PlayerBody multiplies
## ground_control_velocity by XRServer.world_scale, so a provider's speeds (movement_direct.max_speed, the run's numbers) are
## these ÷ tracking_scale. (S6, 11-05: max_speed was ALSO ×s ⇒ a giant walked ×s² — 4.67 m/s at setting 3.0, ×1.33.)
func gait_speeds() -> Vector2:
	var leg := Gait.leg_of(own_body, float(Settings.get_value("profile", "height_m")))
	return Vector2(Gait.walk(leg), Gait.sprint(leg))
## my camera's height in REAL metres above the tracking floor (what the headset reports, before the scale)
func real_eye_y() -> float: return camera.position.y / tracking_scale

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
		"seated": seated_mode = true; body.calibrate_player_height(); show_notice("Seated mode — your view is at your standing height")
		"standing":
			seated_mode = false
			# (10-30, Zeke 10-29: crouched forever after a re-mount) "I'm standing" = I am standing up straight RIGHT NOW:
			# the saved floor calibration if it agrees with that (±8 cm), else re-baseline the view to my standing eye height
			# (a floor the runtime brought back wrong after the headset came off). Session-only — Calib saves a new floor.
			var fo := float(Settings.get_value("comfort", "floor_offset_m")) + _floor_trim   # (floor8b-1120) + my trim
			var want: float = headset.stand_eye() if headset else float(Settings.get_value("profile", "height_m")) * 0.935
			if absf(real_eye_y() + fo - want) <= 0.08:
				body.player_height_offset = fo; show_notice("Standing — your real height")
			else:
				body.player_height_offset = want - real_eye_y()
				show_notice("Standing — view reset to your standing height (%+.0f cm)" % ((body.player_height_offset - fo) * 100.0))
		"measure":
			var h := snappedf(real_eye_y() / 0.935, 0.01)
			if h > 1.0 and h < 2.4:
				Settings.set_value("profile", "height_m", h); show_notice("Your height: %.2f m" % h)
			else: show_notice("Stand up straight and try again")

## BODY CALIBRATION v2 (d7a-calib-1115, DEPLOY 7A — research/deploy7_body_tracking_plan_2026-11-14.md §9.1, Zeke 11-14 answers 1 + 2).
## History: 10-29 guided 3 × 10 s (stand tall / T-pose / floor), 10-31 countdown beeps on the last 3 s + Calib arms-then-confirms.
## Now SEVEN steps × 10 s on the ONE shared Countdown (big number, soft tick each second, beeps 3-2-1, chime):
##   1 STAND TALL → stand_eye_m + height · 2 T-POSE → wingspan (arm_scale is RETIRED, d7a-body-1115: arm_scale_for returns 1.0 — the avatar mapping fits the reach) · 3 ARMS FORWARD → shoulder
##   pivots (shoulder_w_m, arm_len_m, shoulder_drop_m) · 4 DEEP CROUCH → crouch_eye_m · 5 KNEEL → kneel_eye_m · 6 SIT ON THE
##   FLOOR → sit_floor_eye_m · 7 TOUCH THE FLOOR → this SESSION's floor offset.
## Each measure = the MEDIAN over the last 2 s of its window (CalibMath). Every pose is range-checked; a pose out of range is
## "not saved, try again" (the rest still save). Seated mode skips 4–6. Eye heights are stored as REAL metres above the REAL floor
## (tracked ÷ tracking scale + the floor offset this calibration ends with). Saved per player (settings_manager CALIB_KEYS).
## Calib still ARMS on the first press and starts on a second within CAL_ARM_S; a press while it runs cancels it (nothing saved).
const CTRL_ON_FLOOR_M := CalibMath.CTRL_UNKNOWN_M   ## (kept for old callers) a Touch controller's tracked centre above the floor; the live value is per profile
const CAL_STEP_S := CalibMath.STEP_S
const CAL_MEASURE_S := CalibMath.MEASURE_S
const CAL_ARM_S := 4.0             ## a second Calib press within this starts it
var cal_busy := false
var cal_last := {}                 ## (tests) the last calibration's numbers
var cal_beeps := 0                 ## (tests) countdown beeps played (the last run)
var cal_armed_ms := -1
var seated_mode := false           ## "I'm sitting" (Comfort) — calibration skips the floor poses
var _cal_cancel := false
var countdown: Countdown = null    ## THE shared countdown (calibration, floor prompt; 7B's FBT pose)
## (d7a-calibcast-1115, Zeke 11-15: "No cal first, then when it's done you can cast again") THE one "calibrating?" every caster
## consults (through power_web_vr's calib_gate): the wrist menu's Calib page is OPEN on screen, or a calibration step runs —
## the full body calibration (incl. its armed second press, which happens on that page), the floor 10 s prompt, the FBT pose.
func calibrating() -> bool:
	if cal_busy or floor_prompt_busy: return true
	if fbt != null and is_instance_valid(fbt) and fbt.get("cal_busy") == true: return true
	return wrist_menu != null and is_instance_valid(wrist_menu) and wrist_menu.get("shown") == true and wrist_menu.get("calib_page") == true
## the wrist menu's Calib ▸ Full body button: arm → start; while running → cancel
func calib_press() -> String:
	if cal_busy:
		_cal_cancel = true; return "cancel"
	var now := Time.get_ticks_msec()
	if cal_armed_ms >= 0 and now - cal_armed_ms <= int(CAL_ARM_S * 1000.0):
		cal_armed_ms = -1; body_calibrate(); return "start"
	cal_armed_ms = now
	var n := CalibMath.steps_for(seated_mode).size()
	show_notice("Body calibration — press again to start (%d steps × 10 s)" % n); haptic("L", 0.2, 0.03); haptic("R", 0.2, 0.03)
	return "armed"

func _cd() -> Countdown:
	if countdown == null or not is_instance_valid(countdown): countdown = Countdown.make(self)
	return countdown

## the tracked controllers' interaction profiles + the runtime (CalibMath.controller / runtime_kind; never asks the player)
func ctrl_profile(i: int) -> String:
	var tr := XRServer.get_tracker("left_hand" if i == 0 else "right_hand") as XRPositionalTracker
	return str(tr.profile) if tr else ""
func ctrl_floor_m(i: int) -> float: return float(CalibMath.controller(ctrl_profile(i))["floor_offset_m"])
## THE FLOOR IS EXACTLY WHERE THE DRAWN HAND TOUCHES IT (floor8b/floor8c-1120, Zeke 11-20 17:15: "the calibration we have for the
## floor should be exactly where the controller is instead of adding and subtracting stuff that doesn't even exist"). The floor
## prompt + the full calibration's floor step + the T-pose / arms-forward steps all read THIS point: the tracked point the avatar
## hand is drawn at (_palm_pose raw: the same transform avatar_body + the collision hand's PalmTarget follow — the palm pose, or
## under SteamVR the grip rotated onto the palm), in REAL metres of tracking space. The floor goes AT it: contact 0 for every
## controller and runtime (CalibMath.FLOOR_CONTACT_M) — no per-controller resting height, no palm guess. (Before: 7A measured the
## AIM controller against data/xr_controllers.json's 5 cm; the 8B draft the palm against a 3 cm guess.) No hand pose at all
## (offline bots, the headless rig unit) ⇒ the aim controller, also with contact 0. → {"p": Vector3, "contact_m": 0.0, "src": "palm" | "aim"}
func floor_point(i: int) -> Dictionary:
	var pp: XRController3D = palm_l if i == 0 else palm_r
	var g = null
	if test_palm[i] is Transform3D: g = (test_palm[i] as Transform3D).origin
	elif pp != null and palm_valid(i): g = pp.global_position
	if g is Vector3:
		return {"p": (global_transform.affine_inverse() * (g as Vector3)) / tracking_scale, "contact_m": CalibMath.FLOOR_CONTACT_M, "src": "palm"}
	var c: XRController3D = left if i == 0 else right
	return {"p": c.position / tracking_scale, "contact_m": CalibMath.FLOOR_CONTACT_M, "src": "aim"}
## the drawn hand's point (real m, rig/tracking space) — what every body measurement reads (floor8c-1120)
func hand_point(i: int) -> Vector3: return floor_point(i)["p"]
## (floor8c-1120) the extra trackers present right now: {"present": {id: path}, "poses": {id: Transform3D world}, "head", "floor"}
## — fbt.gd's live runtime roles (id = the role path). tests: test_trackers = {id: [path, Transform3D origin-local]}.
var test_trackers = null
func _tracker_snapshot() -> Dictionary:
	var present := {}; var poses := {}
	if test_trackers is Dictionary:
		for id in test_trackers:
			present[id] = str(test_trackers[id][0]); poses[id] = global_transform * (test_trackers[id][1] as Transform3D)
	elif fbt != null and is_instance_valid(fbt):
		for r in fbt.live:
			var pz = fbt._pose(r)
			if pz is Transform3D: present[TrackerRoles.PREFIX + r] = TrackerRoles.PREFIX + r; poses[TrackerRoles.PREFIX + r] = pz
	return {"present": present, "poses": poses, "head": camera.global_transform, "floor": global_position.y}
func floor_point_tracked(i: int) -> bool:
	if test_palm[i] is Transform3D: return true
	return (left if i == 0 else right).get_has_tracking_data() or palm_valid(i) or OS.has_environment("IRIS_FLOOR_TEST_ANY")

## one step on the shared countdown; `sample(t)` gets the step clock every physics frame → samples [[t, v]]. false = cancelled
func _cal_step(title: String, sample: Callable) -> bool:
	var b0 := _cd().beeps
	var r: String = await _cd().run(title, CAL_STEP_S, sample, func(): return _cal_cancel)
	cal_beeps += _cd().beeps - b0
	return r != "cancel"

func body_calibrate() -> void:
	if cal_busy: return
	cal_busy = true; _cal_cancel = false; cal_beeps = 0
	if floor_prompt_busy:                             # (one countdown at a time: the full calibration measures the floor itself)
		_floor_skip = true
		while floor_prompt_busy: await get_tree().physics_frame
	var steps := CalibMath.steps_for(seated_mode)
	var S := {}                                       # id → [[t, value], …]  (value: float, or [fwd, drop] for "forward")
	var lowi := {"i": 1}
	var trk := {}
	var ok := true
	for k in steps.size():
		var id: String = steps[k]["id"]; S[id] = []
		if id == "tpose": S["tpose_behind"] = []
		var title := "CALIBRATE %d/%d: %s" % [k + 1, steps.size(), steps[k]["title"]]
		var fn: Callable
		match id:
			"stand", "crouch", "kneel", "sit": fn = func(t):
				S[id].append([t, real_eye_y()])
				if id == "stand": trk["snap"] = _tracker_snapshot()   # (floor8c-1120) every present tracker + the head, same instant
			"tpose": fn = func(t):                         # (floor8c-1120) drawn palm to drawn palm (real m), + how far the palms' midpoint
				var h0 := hand_point(0); var h1 := hand_point(1)   # sits behind the eyes = where the shoulder line is (MEASURED, not 7 cm)
				var eye := camera.position / tracking_scale
				var f := -camera.transform.basis.z; f.y = 0.0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
				S[id].append([t, h0.distance_to(h1)]); S["tpose_behind"].append([t, -(((h0 + h1) * 0.5) - eye).dot(f)])
			"forward": fn = func(t):                       # (floor8c-1120) the drawn palms, not the aim controllers
				var h0 := hand_point(0); var h1 := hand_point(1)
				var mid := (h0 + h1) * 0.5
				var eye := camera.position / tracking_scale
				var f := -camera.transform.basis.z; f.y = 0.0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
				S[id].append([t, [(mid - eye).dot(f), eye.y - mid.y, h0.distance_to(h1)]])
			"floor": fn = func(t):                         # (floor8b-1120) the hand you SEE (floor_point), not the aim controller
				var f0 := floor_point(0); var f1 := floor_point(1)
				var li := 0 if (f0["p"] as Vector3).y <= (f1["p"] as Vector3).y else 1; lowi["i"] = li
				var fl: Dictionary = f0 if li == 0 else f1; lowi["contact_m"] = float(fl["contact_m"]); lowi["src"] = str(fl["src"])
				S[id].append([t, (fl["p"] as Vector3).y])
		ok = await _cal_step(title, fn)
		if not ok: break
	if not ok:
		cal_busy = false; _cal_cancel = false; show_notice("Calibration cancelled — nothing changed"); return
	var med := func(id: String) -> float: return CalibMath.window_median(S.get(id, []), CAL_STEP_S) if S.has(id) else NAN
	var eye_t: float = med.call("stand")
	var span: float = med.call("tpose")
	var low: float = med.call("floor")
	var ctrl_m := float(lowi["contact_m"]) if lowi.has("contact_m") else CalibMath.FLOOR_CONTACT_M   # (floor8c-1120) always 0: the floor is AT the hand
	var floor_off := CalibMath.floor_offset_from(low, ctrl_m) if is_finite(low) else NAN
	var msg := []; var bad := []
	# the eyes above the REAL floor: tracked + the floor offset this calibration ends with (step 7's, else the live one)
	var off_end: float = (floor_off + _floor_trim) if is_finite(floor_off) else float(body.player_height_offset)   # (floor8b-1120) the live floor = measured + my trim
	var stand := eye_t + off_end
	var h := snappedf(stand / 0.935, 0.01)
	if is_finite(h) and h > 1.0 and h < 2.4:
		Settings.set_value("profile", "height_m", h); Settings.set_value("profile", "stand_eye_m", snappedf(stand, 0.005)); msg.append("height %.2f m" % h)
	else: bad.append("standing")
	if is_finite(span) and span > 1.0 and span < 2.6 and own_body and own_body.has_method("arm_scale_for"):
		var s: float = own_body.arm_scale_for(span * tracking_scale)          # (the avatar's arms reach my SCALED span)
		# (floor8c-1120) wingspan_m = the MEASURED drawn-palm span — it was the span plus 9 cm a side (a fingertip guess), which is why the saved
		# wingspan (1.87) and arm_len (0.685, from the bare span) disagreed by 9 cm a side: now wingspan = 2 × arm_len + shoulder_w
		Settings.set_value("profile", "wingspan_m", snappedf(span, 0.005))
		Settings.set_value("profile", "arm_scale", snappedf(s, 0.001)); msg.append("wingspan %.2f m" % span)
	elif not (is_finite(span) and span > 1.0 and span < 2.6): bad.append("T-pose")
	# ARMS FORWARD: the medians of forward reach + drop (last 2 s), with the T-pose span → the shoulder pivots
	var fw := []; var dr := []
	for smp in S.get("forward", []):
		if float(smp[0]) >= CAL_STEP_S - CAL_MEASURE_S: fw.append(float(smp[1][0])); dr.append(float(smp[1][1]))
	# the shoulder line behind the eyes: MEASURED in the T-pose (palms' midpoint), 0–25 cm, else the estimate (logged)
	var behind: float = CalibMath.window_median(S.get("tpose_behind", []), CAL_STEP_S) if S.has("tpose_behind") else NAN
	var behind_src := "tpose"
	if not (is_finite(behind) and behind >= 0.0 and behind <= 0.25): behind = CalibMath.SHOULDER_BEHIND_EYE_M; behind_src = "estimate"
	var sh := CalibMath.shoulders(span, CalibMath.median(fw), CalibMath.median(dr), behind) if S.has("forward") else {}
	if not sh.is_empty():
		for key in sh: Settings.set_value("profile", key, sh[key])
		msg.append("shoulders %.0f cm" % (float(sh["shoulder_w_m"]) * 100.0))
	elif S.has("forward"): bad.append("arms forward")
	var poses := {}
	for id in ["crouch", "kneel", "sit"]:
		if not S.has(id): continue
		var e: float = float(med.call(id)) + off_end
		var fr := CalibMath.pose_fraction(id, e, stand)
		poses[id] = {"eye": e, "frac": (e / stand) if stand > 0.0 else NAN, "ok": fr > 0.0}
		if fr > 0.0:
			Settings.set_value("profile", {"crouch": "crouch_eye_m", "kneel": "kneel_eye_m", "sit": "sit_floor_eye_m"}[id], snappedf(e, 0.005))
		else: bad.append(id)
	# EXTRA TRACKERS (floor8c-1120 seam): every tracker present at the end of STAND TALL → its role (runtime, or my manual pick)
	# + the measured offset tracker → body part, saved with the calibration. None present ⇒ an empty record, nothing changes.
	var tc: Dictionary = Settings.get("tracker_cal") if Settings.get("tracker_cal") is Dictionary else {}
	var sn: Dictionary = trk.get("snap", {})
	if not sn.is_empty():
		var tr := TrackerRoles.calibrate(sn["present"], tc.get("manual", {}), sn["poses"], FbtCalib.expected(sn["head"], sn["floor"]))
		Settings.set("tracker_cal", {"manual": tr["manual"], "offsets": tr["offsets"]})
		if not (tr["offsets"] as Dictionary).is_empty(): msg.append("%d trackers" % (tr["offsets"] as Dictionary).size())
	if is_finite(floor_off):
		set_session_floor(floor_off, "calibration"); msg.append("floor %+.0f cm" % (floor_off * 100.0))
	else: msg.append("floor not changed (touch it next time)")
	cal_last = {"height": h, "span": span, "low": low, "floor_err": -floor_off if is_finite(floor_off) else NAN, "stand_eye": stand,
		"shoulders": sh, "poses": poses, "bad": bad, "steps": steps.size(), "ctrl_floor_m": ctrl_m, "floor_src": str(lowi.get("src", "")),
		"behind": behind, "behind_src": behind_src}
	Settings.save_calibration(_calib_who())          # (10-30) remembered for this player: no prompt next time
	calib_status = "saved:" + Settings.calib_key(_calib_who())
	var txt := "Calibrated: " + ", ".join(msg)
	if not bad.is_empty(): txt += "\nNot saved, try again: " + ", ".join(bad)
	show_notice(txt, 6.0); haptic("L", 0.8, 0.15); haptic("R", 0.8, 0.15)
	cal_busy = false

## ---------- THE FLOOR, EVERY SESSION (d7a-calib-1115, §9.2, Zeke 11-14 answer 3) ----------
## The floor offset is SESSION state: at start the rig takes CalibMath.floor_start (the same runtime run within 2 h ⇒ that offset;
## otherwise 0 = the runtime's floor), and once the world is FULLY LOADED (the loading cover gone) and the headset is worn, a
## 10 s FLOOR PROMPT on the shared countdown asks for a controller on the floor: it measures on its own (a controller resting
## low + still, CalibMath.StillDetector), ends early with the chime once it has a reading, or times out / is skipped ⇒ the start
## offset stays and the wrist shows "floor not checked". Wrist Calib ▸ Floor (10 s) runs the same on demand.
const FLOOR_SESSION_PATH := "user://floor_session.cfg"
const FLOOR_PROMPT_S := 10.0
var floor_session_path := FLOOR_SESSION_PATH      ## (tests point this elsewhere)
var floor_checked := false                         ## this session's floor was measured (prompt or calibration)
var floor_state := ""                              ## (tests) "start:<why>" | "prompt" | "measured" | "skipped" | "timeout" | "cancel"
var floor_prompt_busy := false
var floor_last := {}                               ## (tests) the last floor prompt's reading: {y, contact_m, src, i}
var floor_start_why := ""                          ## how this session's start offset was chosen (CalibMath.floor_start "why")
var floor_prompt_auto := true                      ## (tests) the once-per-session auto prompt
var xr_runtime := ""                               ## OpenXR runtime name (e.g. "SteamVR/OpenXR", "Oculus", "Monado") — 7B reads it
var xr_system := ""                                ## headset / system name
var _floor_skip := false
var _floor_prompted := false

func runtime_kind() -> String: return CalibMath.runtime_kind(xr_runtime)

func _read_runtime() -> void:
	var xi := XRServer.find_interface("OpenXR")
	if xi and xi.has_method("get_system_info"):
		var si: Dictionary = xi.get_system_info()
		xr_runtime = str(si.get("XRRuntimeName", "")); xr_system = str(si.get("OpenXRSystemName", ""))
	print("[floor] runtime '%s' (%s) system '%s'" % [xr_runtime, runtime_kind(), xr_system])

func _floor_store() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(floor_session_path) != OK: return {}
	return {"offset": c.get_value("floor", "offset", 0.0), "taken_at": c.get_value("floor", "taken_at", 0.0), "runtime": c.get_value("floor", "runtime", "")}

func _runtime_id() -> String: return xr_runtime + "|" + xr_system

func floor_session_start() -> void:
	_read_runtime()
	var d := CalibMath.floor_start(_floor_store(), Time.get_unix_time_from_system(), _runtime_id())
	floor_state = "start:" + str(d["why"]); floor_start_why = str(d["why"])
	Settings.set_value("comfort", "floor_offset_m", float(d["offset"])); body.player_height_offset = float(d["offset"]) + _floor_trim
	print("[floor] session start offset %+.3f m (%s) + my trim %+.3f m%s" % [float(d["offset"]), d["why"], _floor_trim, "" if floor_auto_on() else " · auto floor prompt OFF"])

func set_session_floor(off: float, why: String) -> void:
	Settings.set_value("comfort", "floor_offset_m", off); body.player_height_offset = off + _floor_trim   # (floor8b-1120) + my trim, never replaced
	floor_checked = true
	var c := ConfigFile.new()
	c.set_value("floor", "offset", off); c.set_value("floor", "taken_at", Time.get_unix_time_from_system()); c.set_value("floor", "runtime", _runtime_id())
	c.save(floor_session_path)
	print("[floor] %s: offset %+.3f m" % [why, off])

## the world is fully loaded: Net's world exists and the loading cover is done
func world_loaded() -> bool:
	var w = Net.get("world")
	if w == null or not is_instance_valid(w): return false
	return not LoadGate._cover_up()

func _floor_auto(_delta: float) -> void:
	if _floor_prompted or not floor_prompt_auto or cal_busy or floor_prompt_busy: return
	if not floor_auto_on(): return                       # (floor8b-1120) Settings comfort.floor_auto = false: no auto prompt
	if headset and not bool(headset.get("worn")): return
	if not world_loaded(): return
	_floor_prompted = true
	floor_prompt()

func floor_skip() -> void: _floor_skip = true

## ---------- MY MANUAL FLOOR (floor8b-1120, Zeke 11-20: "it has to be different for everybody because they have different kinds of
## tracking" · "it added 3 cm which I really needed to be minus 3 cm") ----------
## comfort.floor_trim_m is MINE: wrist Calib ▸ Floor −1 / Floor +1 move it in 1 cm steps (±30 cm), the middle button shows it. It is
## ADDED to the session floor (floor_offset_m, which the auto prompt / Floor 10 s / the full calibration measure) — so no
## measurement ever overwrites it, this session or the next. The sign is the offset's (the "Floor set (±N cm)" notice): +1 = I stand
## 1 cm HIGHER over the world floor (my hand stops 1 cm sooner), −1 = 1 cm LOWER (my hand gets 1 cm closer to / into the floor). comfort.floor_auto = false turns the once-per-session prompt off (Calib ▸ Auto).
const FLOOR_TRIM_MAX := 0.30
var _floor_trim := 0.0
func floor_trim() -> float: return _floor_trim
func floor_auto_on() -> bool:
	var v = Settings.get_value("comfort", "floor_auto")
	return v == null or bool(v)
func floor_trim_step(cm: int) -> float:
	var m := clampf(snappedf(_floor_trim + cm * 0.01, 0.01), -FLOOR_TRIM_MAX, FLOOR_TRIM_MAX)
	Settings.set_value("comfort", "floor_trim_m", m)        # (the changed handler moves the live offset by the difference)
	show_notice("My floor: %+d cm (− = me lower, my hand closer to the floor · on top of the measured floor)" % roundi(m * 100.0), 2.5)
	print("[floor] manual trim %+.2f m (live offset %+.3f m)" % [m, body.player_height_offset])
	return m
func floor_auto_toggle() -> bool:
	var on := not floor_auto_on()
	Settings.set_value("comfort", "floor_auto", on)
	show_notice("Auto floor check at the start of a session: %s" % ("ON" if on else "OFF — wrist ▸ Calib ▸ Floor 10 s any time"), 3.5)
	return on

## the 10 s floor prompt (auto once per session, or Calib ▸ Floor). Returns the offset applied, or NAN
func floor_prompt() -> float:
	if floor_prompt_busy or cal_busy: return NAN
	floor_prompt_busy = true; _floor_skip = false; floor_state = "prompt"
	var det := [CalibMath.StillDetector.new(), CalibMath.StillDetector.new()]
	var got := {"y": NAN, "i": -1, "contact_m": NAN, "src": ""}
	var sample := func(t: float):
		for i in 2:
			if not floor_point_tracked(i): continue
			var fp := floor_point(i)                      # (floor8b-1120) the hand you SEE, not the aim controller
			var y: float = (det[i] as CalibMath.StillDetector).feed(t, fp["p"])
			if is_finite(y) and not is_finite(float(got["y"])): got["y"] = y; got["i"] = i; got["contact_m"] = float(fp["contact_m"]); got["src"] = str(fp["src"])
	var r: String = await _cd().run("FLOOR: touch the REAL floor with a controller and hold still  ·  LEFT Y = Skip", FLOOR_PROMPT_S, sample,
		func(): return _floor_skip or _cal_cancel, func(): return is_finite(float(got["y"])))
	floor_prompt_busy = false
	if r == "early":
		var ci := CalibMath.controller(ctrl_profile(int(got["i"])))   # (the name only — floor8c-1120: no resting height)
		var off := CalibMath.floor_offset_from(float(got["y"]), float(got["contact_m"]))
		print("[floor] prompt: %s point rested at %.3f m (tracking), contact %.3f m ⇒ offset %s (%s)" % [got["src"], float(got["y"]), float(got["contact_m"]), off, ci["name"]])
		floor_last = {"y": float(got["y"]), "contact_m": float(got["contact_m"]), "src": str(got["src"]), "i": int(got["i"])}
		if is_finite(off):
			set_session_floor(off, "floor prompt (%s, %s)" % [ci["name"], got["src"]]); floor_state = "measured"
			show_notice("Floor set (%+.0f cm)" % (off * 100.0)); return off
		floor_state = "timeout"; show_notice("That reading was off by more than 40 cm — floor not changed"); return NAN
	floor_state = "skipped" if r == "cancel" else "timeout"
	show_notice("Floor not checked — wrist ▸ Calib ▸ Floor any time")
	return NAN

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
	if Motos.riding != null: Motos.request_dismount(); return          # (moto9-1123) wrist menu ▸ Sit while riding = get off the bike
	if _sit != null:
		Teleport.move(self, Seats.stand_point(_sit, _sit_floor) - Vector3(camera.position.x, 0, camera.position.z), "stand", self)   # (telesafe-1106)
		_sit = null; body.enabled = true; move.enabled = true
		if own_body: own_body.seat = null
		Net.send_sit(false, Transform3D()); show_notice("Stood up"); return
	var f := -camera.global_transform.basis.z; f.y = 0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var seat = Seats.find(get_world_3d().direct_space_state, camera.global_position, f * 0.55 + Vector3.DOWN, global_position.y)
	if seat == null: show_notice("Nothing to sit on in front of you"); return
	_sit = seat; _sit_floor = global_position.y; _sit_from = global_position
	body.enabled = false; move.enabled = false
	var want: Vector3 = seat.origin + Vector3(0, 0.8, 0) + seat.basis.z * 0.06
	Teleport.move(self, global_position + want - camera.global_position, "sit", self, want)   # (telesafe-1106) THE teleport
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
	_floor_auto(delta)                     # (d7a-calib-1115) the once-per-session floor prompt, after the world is fully loaded
	_laser_reach()
	_menu_stick(delta)
	_b_resolve()
	_palm_watch(delta)
	if Build.drawing: Build.pen_move(_pen_tip())
	_step_fingers(delta)
	_step_grab()
	_step_hand_fric()
	_step_climb_afford(delta)
	if own_body and own_body.ready_ok:
		own_body.talk_level = Voice.level()
		own_body.curl = curl()
		own_body.thumb = thumb_curl()
		own_body.hold = hold_poses()
		own_body.climb_state = climb.climb_state(body) if climb and climb.has_method("climb_state") else ""   # (7A) climbing legs
		own_body.fbt = fbt_targets()
		own_body.raw_palms = [_palm_pose(0, true).origin, _palm_pose(1, true).origin]   # (d7a-body-1115) torso/head touch reads the real palm
		own_body.drive(camera.global_transform, _palm_pose(0), _palm_pose(1), global_position.y, delta)
		own_body.feed_ground(body.on_ground or not body.enabled, delta)          # airborne ⇒ wings flutter (the Bee)

## (6C water W4, list: none) what my walking is multiplied by right now: 0 FROZEN, else 1 − the strongest slow (status_fx.gd,
## server-owned; Zeke Q7 slows apply to walking, jet flight, earth sprint). Head + hands are never touched (Q8).
func status_mult() -> float:
	var pw = Net.powers if Net else null
	return pw.status.my_mult() if pw != null and pw.get("status") != null else 1.0
