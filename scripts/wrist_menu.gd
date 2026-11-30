extends Node3D
## QUICK WRIST MENU + "hold X for the menu" (Zeke 10-26: "I couldn't open settings in VR").
##
## • Turn your LEFT palm toward your face (like checking a watch) → only a small flat black MENU square shows, lying on
##   the inside of the wrist (Zeke 10-29: "flipping my palm shouldn't throw a menu over my hand when I turn something I'm
##   holding"). LASER-point at it with the right hand + pull the trigger (or poke it) → the small panel opens above the
##   wrist: No power / Web / Flight · Menu / Sit / Mic · Body / Rec / Calib · Spawn (unstuck, b3s 11-07) / More ▸ / <preview power> (powersfw-1110: cycle + pick the element/utility PREVIEWS you may have). Its buttons take the LASER + trigger too (the poke
##   hit-boxes sat right/below the drawn buttons on his Quest — the laser is exact), poking still works.
## • HOLD left X for 3 s → the full settings menu opens (or closes), with a haptic tick every half second
##   and a strong buzz when it opens. A short X TAP stays free (kick, Zeke+Vale spec) → signal x_tap.
## • The left menu button still toggles the full menu too.
## rig_xr.gd adds this as a child of the rig; it reads the rig's controllers + camera, never edits them.

signal x_tap                              ## a short X press (< TAP_MAX) — the kick hooks in here

const HOLD_MENU := 3.0                    ## seconds of X for the full menu (spec: "hold left X 3 seconds")
const TAP_MAX := 0.35
const SHOW_DOT := 0.55                    ## palm-normal · (palm→eyes) needed to show …
const HIDE_DOT := 0.30                    ## … and below which it hides again (hysteresis)
const SHOW_DWELL := 0.18                  ## must look at the wrist this long (no flicker on a passing wave)
const MAX_DIST := 0.75                    ## wrist within this of the eyes
const BTN := Vector2(0.046, 0.034)        ## button face (m)
const GAP := 0.008
const PRESS_DEPTH := 0.004                ## fingertip this far past the face = pressed
const COOLDOWN := 0.35

var rig: Node3D
var panel: Node3D
var shown := false                        ## the wrist is turned to the face: the MENU square is up
var expanded := false                     ## the panel itself is open (the square was clicked)
var square: StaticBody3D                  ## the flat MENU square on the inside of the wrist
const SQUARE := 0.045
var _look_t := 0.0
var _buttons: Array = []                  ## {id, node, mat, label, pos: Vector2}
var _prev_z := {}                         ## button id -> true while the fingertip is armed in front of it
var _cool := 0.0
var _x_t := -1.0                          ## how long X has been held (-1 = up)
var _x_fired := false
var _x_tick := 0
var _hold_label: Label3D
var _ammo_label: Label3D            ## (d7c-ammo-1115)
var test_tip = null                       ## tests: a Vector3 fingertip that overrides the real one
var test_x = null                         ## tests: true/false overrides the real X button
var test_dry := OS.get_environment("IRIS_WRIST_DRY") == "1"   ## tests: a press is only RECORDED (no menu / calib / sit)
var presses: Array = []                   ## tests: [id, …] every button press, in order

const ROWS := [
	[["power:", "None"], ["power:web", "Web"], ["power:flight", "Flight"]],   # (flystack-1110) None/Web = the ONE main power; Flight = a TOGGLE (stacks on it)
	[["menu", "Menu"], ["sit", "Sit"], ["mic", "Mic"]],
	[["body", "Body"], ["rec", "Rec"], ["calib", "Calib"]],   # (10-29) Calib = height + T-pose arms + the real floor                   # re-take the full-body trackers' standing heights (fbt.gd) — stand straight, then poke
	[["spawn", "Spawn"], ["pwr_next", "More ▸"], ["pwr_pick", "Fire"]],   # (powersfw-1110) PREVIEW powers: More ▸ cycles, the next button picks it   # (b3s 11-07, Zeke 22:32: stuck in the elevator shaft) UNSTUCK — back to the temple spawn: ONE tap (Zeke 11-07)
	[["hands", "Reset hands"], ["course", "End run"]],   # (9HF-15) End run = stop the ring time trial (city.menu_cancel). (nanguard-1124, BONELAB "Unstick controllers") drop everything + both hands back on the controllers (rig_xr.reset_hands)
]

func _ready() -> void:
	name = "WristMenu"
	panel = Node3D.new(); panel.name = "Panel"
	add_child(panel)
	var w := 3 * BTN.x + 2 * GAP + 0.02
	var h := ROWS.size() * BTN.y + (ROWS.size() - 1) * GAP + 0.03
	var back := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(w, h, 0.004)
	back.mesh = bm; back.position = Vector3(0, -0.004, -0.004)
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.05, 0.06, 0.09, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	back.material_override = mat
	panel.add_child(back)
	for r in ROWS.size():
		for c in ROWS[r].size():
			var spec: Array = ROWS[r][c]
			var p := Vector2((c - 1 + (3 - ROWS[r].size()) * 0.5) * (BTN.x + GAP), ((ROWS.size() - 1) * 0.5 - r) * (BTN.y + GAP))
			_add_button(str(spec[0]), str(spec[1]), p)
	# (d7c-ammo-1115) the AMMO line on the open panel, above the buttons: S / M / L + E-S / E-M / E-L (∞ under the cheat)
	_ammo_label = Label3D.new(); _ammo_label.name = "AmmoLine"; _ammo_label.font_size = 30; _ammo_label.pixel_size = 0.0009
	TextBoard.exempt(_ammo_label, "hud"); _ammo_label.outline_size = 8; _ammo_label.modulate = Color(0.85, 0.95, 1.0)
	_ammo_label.position = Vector3(0, h * 0.5 + 0.022, 0); panel.add_child(_ammo_label)
	_hold_label = Label3D.new(); _hold_label.font_size = 36; _hold_label.pixel_size = 0.0011; TextBoard.exempt(_hold_label, "hud")
	_hold_label.outline_size = 8; _hold_label.no_depth_test = true; _hold_label.modulate = Color(1, 0.9, 0.55)
	_hold_label.visible = false
	add_child(_hold_label)
	square = StaticBody3D.new(); square.set_script(load("res://scripts/point_button.gd"))
	square.name = "MenuSquare"; square.set("label_text", "MENU"); square.set("size", Vector2(SQUARE, SQUARE))
	add_child(square)
	square.pressed.connect(func(): _toggle_expanded())
	var sl = square.get("_label")
	if sl: sl.pixel_size = 0.0005; sl.font_size = 26
	panel.visible = false
	_set_hit(false)
	for n in find_children("*", "MeshInstance3D", true, false): Solid.decor(n)

func _add_button(id: String, text: String, p: Vector2) -> void:
	var pb := StaticBody3D.new(); pb.set_script(load("res://scripts/point_button.gd"))
	pb.set("label_text", text); pb.set("size", BTN)
	pb.position = Vector3(p.x, p.y, -0.0125)                         # its 2.5 cm box's FRONT face on the panel plane (z 0)
	panel.add_child(pb)
	pb.pressed.connect(func(): if expanded and _cool <= 0.0: _cool = COOLDOWN; _press(id))
	var lb = pb.get("_label")
	if lb: lb.font_size = 28; lb.pixel_size = 0.00052; lb.no_depth_test = true
	_buttons.append({"id": id, "node": pb, "mat": pb.get("_mat"), "label": lb, "pos": p})

## laser hit-boxes only while visible (a hidden button must not eat the right hand's laser)
func _set_hit(on_square: bool) -> void:
	if square: square.collision_layer = Layers.UI if on_square else 0
	for b in _buttons: (b.node as StaticBody3D).collision_layer = Layers.UI if (on_square and expanded) else 0

func _toggle_expanded() -> void:
	if not shown: return
	expanded = not expanded; panel.visible = expanded; _prev_z.clear(); _prev_lp.clear(); _cross.clear()
	_set_hit(true)
	rig.haptic("L", 0.2, 0.03)

## (6C W0, plan C5) the left hand is casting a power (trigger held / just let go, charging, fire jet/fist): the dwell that
## shows the MENU square doesn't run — palm up while adding water / holding a palm ball never pops the menu. Already shown
## stays shown (only the dwell is gated).
func power_blocks() -> bool:
	var pw = rig.get_node_or_null("PowerWebVR") if rig else null
	return pw != null and pw.has_method("wrist_menu_blocked") and pw.wrist_menu_blocked()

func _left() -> XRController3D: return rig.left
func _right() -> XRController3D: return rig.right

## the right index fingertip = THE ONE YOU SEE (10-30, Zeke: the watch buttons are "off … those buttons can't be off").
## It used to be aim × (0, −0.01, −0.10): on a real Quest Touch the aim pose sits ~10 cm ahead of + 5 cm above the palm
## (XR Tools' table), and the poke point landed 8–10 cm from the visible fingertip (xr_wristfit.py WF1, both controller
## models) — no press anywhere on the drawn buttons (WF2 0/45). Now: my avatar's own index tip after IK + finger curl
## (AvatarBody.index_tip), else the drawn palm 9.5 cm out along the fingers (hand_presser.FINGER_M, the world buttons' rule).
const TIP_FINGER := 0.095
var last_tip = null                       ## tests (xr_probe glue/tip_err): the poke point this frame's presses used
var last_tip_rig = null                   ## tests: the same, in my rig's frame (drawn-pose path)
var last_tip_frame := -1                  ## tests: the process frame last_tip_panel was taken in (staleness)
var last_tip_panel = null                 ## tests: the same, in the open panel's frame (drawn-pose path, frame-true)
func _tip():
	last_tip = _tip_now()
	return last_tip
func _tip_now():
	if test_tip != null: return test_tip
	var r := _right()
	if r == null or not r.get_has_tracking_data(): return null
	var ob = rig.get("own_body")
	if ob and ob.get("ready_ok") and ob.visible:
		# (wristmenu-1109, DK-59) the drawn tip on THIS frame's palm pose (avatar_body.tip_rel), not last frame's world point —
		# that one trailed by my speed × a frame (28 cm free-falling): pokes mid-air hit nothing
		var tr = ob.get("tip_rel")[1] if ob.get("tip_rel") != null else null
		var it = rig._palm_pose(1) * (tr as Vector3) if tr is Vector3 and rig.has_method("_palm_pose") else ob.index_tip[1]
		if it is Vector3 and (it as Vector3).distance_to(r.global_position) < 0.45 * _k(): return it
	return rig._palm_pose(1) * Vector3(0, 0, -TIP_FINGER * _k()) if rig.has_method("_palm_pose") else r.global_transform * (Vector3(0, -0.01, -0.10) * _k())

## (avatarscale-1105) my body's size (rig_xr TRACKING SCALE): the menu sits on a ×k wrist, ×k big — the same menu to my eyes
## and to my finger (button faces, press depth and columns are in the panel's own, scaled, frame)
func _k() -> float:
	var v = rig.get("tracking_scale") if rig else null
	return float(v) if v != null else 1.0

## where the wrist is + which way the inside of the wrist faces (left Touch: palm faces the controller's +X)
## (wristmenu-1109, DK-59 — Zeke 11-08 21:31–21:32: the MENU button "moved from the middle of my wrist to my THUMB" falling fast
## and STAYED there after landing; "does the button have its own weight?") It never had a body of its own: it was placed from
## the AIM controller, while the hand everyone sees is drawn at rig._palm_pose(0) — the palm pose PLUS the collision hand's
## lag/blocked offset (BONELAB-style, up to 30 cm), solved by the arm IK. Whenever the two disagree (fast motion: the physics
## hand trails; it's held against something; a grip pose rotates the drawn hand) the button sat on the controller and the
## drawn wrist slid away under it. Now it is placed ON THE DRAWN WRIST: my avatar's hand bone, kept in its palm's frame
## (avatar_body.wrist_rel) and put on this frame's palm pose — the same pose the hand is drawn at, so they move as one at
## any speed. Square + panel faces = that palm's axes (+X out of the left palm, −Z along the fingers).
const WRIST_SKIN := 0.008                 ## wrist joint centre → just under the skin of the inside of the wrist (× my scale)
func _wrist() -> Array:
	var ob = rig.get("own_body")
	var wr = ob.get("wrist_rel")[0] if ob and ob.get("ready_ok") and ob.get("wrist_rel") != null else null
	if wr is Transform3D and rig.has_method("_palm_pose"):
		var pp: Transform3D = rig._palm_pose(0)
		var pn := pp.basis.x.normalized()
		return [(pp * (wr as Transform3D)).origin + pn * WRIST_SKIN * _k(), pn, -pp.basis.z.normalized()]
	var g: Transform3D = _left().global_transform
	var palm_n := g.basis.x.normalized()
	var at := g.origin + g.basis.z.normalized() * 0.07 * _k()
	return [at, palm_n, -g.basis.z.normalized()]

func _process(delta: float) -> void:
	if rig == null or _left() == null: return
	_cool = max(0.0, _cool - delta)
	_x_hold(delta)
	var cam: Vector3 = rig.camera.global_position
	var w := _wrist()
	var at: Vector3 = w[0]; var palm_n: Vector3 = w[1]
	var to_eye := cam - at
	var facing := palm_n.dot(to_eye.normalized()) if to_eye.length() > 0.01 else 0.0
	var tracked: bool = _left().get_has_tracking_data() if _left().has_method("get_has_tracking_data") else true
	var ok: bool = tracked and to_eye.length() < MAX_DIST * _k() and not rig.menu_panel.visible
	if shown:
		if not ok or facing < HIDE_DOT: _set_shown(false)
	else:
		_look_t = _look_t + delta if (ok and facing > SHOW_DOT and not power_blocks()) else 0.0
		if _look_t >= SHOW_DWELL: _set_shown(true)
	_hook_skel()
	if _skel != null:
		# (wristmenu-1109) the drawn-pose path: placed + poked in _on_drawn (skeleton_updated), here only kept riding with my
		# body until then, and lit
		if shown and _sq_rel is Transform3D: square.global_transform = rig.global_transform * (_sq_rel as Transform3D)
		if shown and expanded:
			if _pn_rel is Transform3D: panel.global_transform = rig.global_transform * (_pn_rel as Transform3D)
			_refresh()
		return
	if shown: _place(w, cam)
	if shown and expanded:
		_refresh()
		_poke()
	elif shown:
		_poke_square()

## the MENU square lies FLAT on the inside of the wrist (its face = the palm normal, label reading toward the fingers); the
## open panel floats just off the inside of the wrist, upright, facing the eyes. w = [wrist point, palm normal, fingers]
func _place(w: Array, cam: Vector3) -> void:
	var at: Vector3 = w[0]; var palm_n: Vector3 = w[1]; var fingers: Vector3 = w[2]
	var up := (fingers - palm_n * fingers.dot(palm_n)).normalized()
	if up.length() < 0.5: up = Vector3.UP
	var sx := up.cross(palm_n).normalized()
	square.global_transform = Transform3D(Basis(sx, up, palm_n).scaled_local(Vector3.ONE * _k()), at + palm_n * 0.014 * _k())
	if expanded:
		var pos := at + (palm_n * 0.06 + Vector3.UP * 0.03) * _k()
		var fwd := cam - pos; fwd.y *= 0.6
		if fwd.length() > 0.01:
			panel.global_transform = Transform3D(Basis.looking_at(-fwd.normalized(), Vector3.UP).scaled_local(Vector3.ONE * _k()), pos)

## ★ GLUED TO THE DRAWN WRIST (wristmenu-1109, DK-59 — Zeke 11-08 21:31–21:42: the button "moved from the middle of my wrist to
## my THUMB" moving fast; "it must be EXACTLY where the wrist is at ALL times"). The hand you see only exists once my skeleton
## is posed (arm IK + wrist limits + the reach clamp, which lets the drawn wrist fall short of the controller near full reach),
## and that happens AFTER every _process — so anything placed in _process from a controller or palm pose sits where the hand
## WAS or where the controller IS, not on the hand. Godot's own answer is BoneAttachment3D: follow the bone after the pose.
## Here: on skeleton_updated, the square (and the open panel) are placed from the posed LEFT HAND bone of THIS frame, the poke
## is tested against the index tip drawn in THIS frame (both sides of the press are the same frame — no speed in the error),
## and the result is kept in my rig's frame so the physics step (laser, 9da1481) and the next _process carry it with my body.
var _skel: Skeleton3D = null
var _sq_rel = null                        ## the square in my rig's frame, from the last drawn pose (Transform3D)
var _pn_rel = null                        ## the open panel in my rig's frame
func _hook_skel() -> void:
	var ob = rig.get("own_body") if rig else null
	var sk = ob.get("skel") if ob and is_instance_valid(ob) and ob.get("ready_ok") and ob.visible else null
	if sk != null and int((ob.get("_bone") as Dictionary).get("LeftHand", -1)) < 0: sk = null
	if sk == _skel: return
	if _skel and is_instance_valid(_skel) and _skel.skeleton_updated.is_connected(_on_drawn): _skel.skeleton_updated.disconnect(_on_drawn)
	_skel = sk; _sq_rel = null; _pn_rel = null; _prev_lp.clear(); _cross.clear()
	if sk: sk.skeleton_updated.connect(_on_drawn)

func _on_drawn() -> void:
	if not shown or rig == null: return
	var ob = rig.get("own_body")
	if ob == null or not is_instance_valid(ob) or ob.get("skel") != _skel: return
	var dp = ob._drive_palm[0]
	var tg = ob._t.get("LHand")
	if not (dp is Transform3D) or tg == null: return
	var hb: Transform3D = _skel.global_transform * _skel.get_bone_global_pose(int(ob._bone["LeftHand"]))
	# the palm's axes carried by the DRAWN hand bone: palm = target · C⁻¹ (avatar_body: hand target = palm · tilt · offset)
	var c_inv: Basis = (tg as Node3D).global_basis.orthonormalized().inverse() * (dp as Transform3D).basis.orthonormalized()
	var pb: Basis = hb.basis.orthonormalized() * c_inv
	var pn := pb.x.normalized()
	_place([hb.origin + pn * WRIST_SKIN * _k(), pn, -pb.z.normalized()], rig.camera.global_position)
	var inv: Transform3D = rig.global_transform.affine_inverse()
	_sq_rel = inv * square.global_transform
	_pn_rel = inv * panel.global_transform if expanded else null
	ob._read_tips()                                       # this frame's drawn tip (whatever order skeleton_updated runs in)
	var it = ob.index_tip[1]
	last_tip = it if test_tip == null else test_tip
	if last_tip == null: return
	last_tip_rig = inv * (last_tip as Vector3)            # (tests: the probe re-places it with my body, like the panel)
	# (tests, wristmenu2-1109) the tip in the OPEN PANEL's own frame, from this same drawn frame — the one tip↔button relation that
	# is true while I fall (the probe's world tip and world buttons are written at different moments of a tick)
	last_tip_panel = panel.to_local(last_tip as Vector3) if expanded else null
	last_tip_frame = Engine.get_process_frames()
	if expanded: _poke(last_tip)
	else: _poke_square(last_tip)

## (b3s 11-07) after the PlayerBody moved me this tick and before the laser's RayCast casts (rig_xr: priorities 400 < 500): put
## every visible UI body where it is NOW (see rig_xr — a fall/flight left them a tick behind and the laser missed)
func _physics_process(_d: float) -> void:
	if rig == null: return
	if shown:
		if _skel != null and _sq_rel is Transform3D: square.global_transform = rig.global_transform * (_sq_rel as Transform3D)
		if _skel != null and expanded and _pn_rel is Transform3D: panel.global_transform = rig.global_transform * (_pn_rel as Transform3D)
		_sync_body(square)
		if expanded: for b in _buttons: _sync_body(b.node)
	if rig.get("menu_panel") and rig.menu_panel.visible: _sync_body(rig.menu_panel.get_node_or_null("StaticBody3D"))
	if rig.get("keyboard") and rig.keyboard.visible: _sync_body(rig.keyboard.get_node_or_null("StaticBody3D"))

static func _sync_body(b) -> void:
	if b is CollisionObject3D and (b as CollisionObject3D).is_inside_tree():
		PhysicsServer3D.body_set_state((b as CollisionObject3D).get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, (b as Node3D).global_transform)

## (d7c-ammo-1115) my pools as the server last said them
static func ammo_text() -> String:
	if Net.ammo == null: return ""
	if Net.ammo.my_inf: return "AMMO ∞"
	var m: Dictionary = Net.ammo.mine
	return "S %d · M %d · L %d\nE-S %d · E-M %d · E-L %d" % [int(m.get("s", 0)), int(m.get("m", 0)), int(m.get("l", 0)), int(m.get("es", 0)), int(m.get("em", 0)), int(m.get("el", 0))]

func _set_shown(on: bool) -> void:
	shown = on; _look_t = 0.0; _prev_z.clear(); _prev_lp.clear(); _cross.clear()
	if not on: expanded = false
	panel.visible = on and expanded; square.visible = on
	_set_hit(on)
	if on: rig.haptic("L", 0.15, 0.03)

## (powersfw-1110; u7a-ui-1115) the element power the wrist offers right now: Registry.wrist_cycle() — the PLAYABLE element
## powers (fire, water, earth), only ones I may pick. Placeholders (status stub) are no longer in the cycle (Zeke 11-15 20:48
## landed on "Light" cycling blind).
var preview_i := 0
func preview_choices() -> Array:
	var pw = get_node_or_null("/root/Net/Powers")
	if pw == null: return []
	return pw.Registry.wrist_cycle().filter(func(p): return pw.may_pick(p))

func preview_now() -> String:
	var ch := preview_choices()
	return "" if ch.is_empty() else str(ch[posmod(preview_i, ch.size())])

func _active(id: String) -> bool:
	if id == "pwr_pick":
		var pw = get_node_or_null("/root/Net/Powers")
		return pw != null and preview_now() != "" and pw.mine() == preview_now()
	if id == "power:flight":
		var pw = get_node_or_null("/root/Net/Powers")
		return pw != null and pw.flies_mine()
	if id.begins_with("power:"):
		var pw = get_node_or_null("/root/Net/Powers")
		return pw != null and pw.mine() == id.substr(6)
	match id:
		"menu": return rig.menu_panel.visible
		"sit": return rig._sit != null
		"mic": return bool(Settings.get_value("audio", "mic_on"))
		"body": return rig.get("fbt") != null and not rig.fbt.live.is_empty()
		"rec": return rig.get("mocap") != null and rig.mocap.recording
	return false

var lit: Array = []                       ## tests: the buttons drawn lit (laser / fingertip on them) this frame
func _refresh() -> void:
	if _ammo_label and Net.ammo: _ammo_label.text = ammo_text()
	lit.clear()
	var tip = _tip()
	var lp: Vector3 = panel.to_local(tip) if tip != null else Vector3(0, 0, 1)
	for b in _buttons:
		var on: bool = _active(b.id) and not (calib_page and CALIB_PAGE.has(b.id))
		var col := Color(0.15, 0.55, 0.95) if on else Color(0.22, 0.24, 0.3)
		if b.id == "mic" and not on: col = Color(0.6, 0.15, 0.15)
		# (d7a-calib-1115, §9.2) "FLOOR NOT CHECKED" tint: amber on Calib (and on the page's Floor 10 s) until this session's floor is measured
		if rig.get("floor_checked") == false and ((b.id == "calib" and not calib_page) or (b.id == "body" and calib_page)): col = Color(0.75, 0.5, 0.1)
		# (d7a-fbt-1115) BODY PULSES AMBER: a tracker drifted (or a live one isn't calibrated) — Body or both triggers re-calibrate
		if b.id == "body" and not calib_page and rig.get("fbt") != null and rig.fbt.needs_attention():
			col = Color(0.75, 0.5, 0.1).lerp(Color(1.0, 0.72, 0.2), 0.5 + 0.5 * sin(Time.get_ticks_msec() / 250.0))
		# (10-30) LIGHT UP under the laser or the fingertip: this repaint used to wipe point_button's hover every frame, and the
		# laser beam itself is hidden this close (rig_xr POKE_REACH) — you couldn't see which button you were on
		var p: Vector2 = b.pos
		var over := absf(lp.x - p.x) < BTN.x * 0.5 and absf(lp.y - p.y) < BTN.y * 0.5 and lp.z > -0.01 and lp.z < 0.03
		if b.node.get("_hover") or over: col = col.lightened(0.35); lit.append(b.id)
		b.mat.albedo_color = col
		if calib_page and CALIB_PAGE.has(b.id): continue      # (d7a-calib-1115) the Calib page's labels stay put (set_calib_page sets them)
		var txt = button_text(str(b.id), on)
		if txt != null: set_label(b, str(txt))

## (u7a-ui-1115, Zeke 11-15 20:48: "More ▸ changes the power but the button still says Fire") the text a LIVE-labelled
## button shows now, or null = its fixed text. ROOT CAUSE of the stuck label: point_button.gd's _process copies label_text
## into its Label3D EVERY frame, so writing b.label.text (as this did for Sit/Mic/Body/Rec/the power button) was undone on
## the very next frame — none of these labels ever changed. set_label() writes label_text, the property the button keeps.
func button_text(id: String, on: bool):
	match id:
		"sit": return "Stand" if on else "Sit"
		"mic": return "Mic on" if on else "Mic off"
		"body": return ("Body !" if rig.fbt.needs_attention() else "Body %d" % rig.fbt.live.size()) if on else "Body"   # (d7a-fbt-1115) ! = a tracker needs a recal
		"rec": return "Stop" if on else "Rec"
		"pwr_pick":
			var pv := preview_now()
			var nm := str(Net.powers.Registry.def(pv).get("name", pv)) if pv != "" and Net.powers else "—"
			return nm if nm.length() <= 7 else nm.substr(0, 5) + "."     # a 4.6 cm button: Telekinesis → Telek.
	return null

func set_label(b: Dictionary, txt: String) -> void:
	b.node.set("label_text", txt)
	if b.label: b.label.text = txt

## (tests) the text a wrist button carries (what point_button will draw)
func label_of(id: String) -> String:
	for b in _buttons: if b.id == id: return str(b.node.get("label_text"))
	return ""

## the square takes a poke too (same rule; its box front face is +1.25 cm off its centre)
func _poke_square(tip = null) -> void:
	if tip == null: tip = _tip()
	if tip == null: _prev_lp.erase("square"); _cross.erase("square"); return
	var lp: Vector3 = square.to_local(tip) - Vector3(0, 0, 0.0125)
	if _poke_hit("square", lp, Vector2.ZERO, Vector2(SQUARE, SQUARE)) and _cool <= 0.0:
		_cool = COOLDOWN; _toggle_expanded()

## a press = the fingertip ENTERS the button's column from the FRONT (armed), then sinks PRESS_DEPTH past the face.
## (v1 needed the crossing inside ONE frame — a slow, careful poke never fired; caught by xr_menu.py 10-26.)
func _poke(tip = null) -> void:
	if tip == null: tip = _tip()
	if tip == null: _prev_lp.clear(); _cross.clear(); return
	var lp: Vector3 = panel.to_local(tip)
	for b in _buttons:
		if _poke_hit(str(b.id), lp, b.pos, BTN) and _cool <= 0.0:
			_press(str(b.id))
			_cool = COOLDOWN

## (wristmenu-1109, DK-59 — Zeke 11-08 21:30 "poking the menu button does nothing" while free-falling) SWEPT POKE. The tip is
## sampled once a frame; a fast poke (or the menu hand swinging the button onto a still finger — it's the RELATIVE motion that
## counts, so the last sample is kept in the BUTTON's own frame) moves 3–10 cm a frame, and the armed-then-sink rule needed one
## sample in front of the face inside the column AND one 4 mm–5 cm behind it: a fast tip jumped over one of them and nothing
## happened. Now the segment between the last two samples is tested too (Meta Interaction SDK's PokeInteractor / MRTK's
## swept poke): it crosses the face front → back, and WHERE it crosses is on the button ⇒ pressed. One press per approach
## (the tip has to come back in front to arm again); a swipe in front of the panel never crosses it, a hand coming out from
## behind crosses the wrong way, and the old slow rule still works as before. lp = the tip in the button's frame, face at z 0.
const HOVER_MAX := 0.12                   ## a sample further in front than this doesn't sweep (a far hand; panel units = × my scale)
var _prev_lp := {}                        ## id -> the tip's last sample in that button's frame (Vector3)
## (wristmenu2-1109, DK-59 — xr/wristglue P1's rare ON-CENTRE miss) id -> where the tip last crossed the face front → back
## (Vector2 in the button's frame), kept until the tip is pushed PRESS_DEPTH in or comes back in front. The sweep used to need
## the PREVIOUS sample in front: a crossing sample that landed in the 4 mm dead band just behind the face (0 … −4 mm) left the
## next frame's prev behind the face — no sweep — and a next sample past −5 cm got no slow press either (and cleared the latch):
## a poke straight through the centre did nothing (unit W11).
var _cross := {}
func _poke_hit(id: String, lp: Vector3, c: Vector2, size: Vector2) -> bool:
	var inside := absf(lp.x - c.x) < size.x * 0.5 and absf(lp.y - c.y) < size.y * 0.5
	var prev = _prev_lp.get(id)
	_prev_lp[id] = lp
	var hit := false
	var latch0 = _prev_z.get(id)
	var crossed = null                                            # (tests) this sample's front → back crossing, button frame
	# swept: a sample in front, then one at/behind the face — WHERE the segment crossed the face is remembered; it presses once
	# the tip is PRESS_DEPTH in (this frame or a later one, as long as it hasn't come back out in front)
	# (any sample in front counts: xr/wristglue P1 miss #8 went +0.1 cm → −5 cm in one frame, square on the centre)
	if lp.z > 0.0: _cross.erase(id)
	elif prev is Vector3 and (prev as Vector3).z > 0.0 and (prev as Vector3).z < HOVER_MAX:
		var pv: Vector3 = prev
		var t := pv.z / (pv.z - lp.z)
		var x := pv.lerp(lp, t)
		crossed = Vector2(x.x - c.x, x.y - c.y)
		_cross[id] = crossed
	if lp.z <= -PRESS_DEPTH and _cross.has(id):
		var cx: Vector2 = _cross[id]
		_cross.erase(id)
		if absf(cx.x) < size.x * 0.5 and absf(cx.y) < size.y * 0.5: hit = _prev_z.get(id, true)
	# slow: armed in front inside the column, then sunk past the face
	if not hit and inside and lp.z <= -PRESS_DEPTH and lp.z >= -0.05 and _prev_z.get(id, false): hit = true
	if inside and lp.z > PRESS_DEPTH * 0.5 and lp.z < 0.08: _prev_z[id] = true            # armed: in front of this button
	elif not inside or lp.z > 0.08 or lp.z < -0.05: _prev_z.erase(id)
	if hit:
		_prev_z[id] = false                                       # one press per approach: re-arm in front first
	if id == poke_log_id:                                         # (tests) what the press test saw, frame by frame
		# only the frames NEAR the face (|z| < 15 cm, or this one crossed it): the crossing itself, not a parked tail
		if absf(lp.z) < 0.15 or crossed != null:
			poke_log.append([Engine.get_process_frames(), snappedf(prev.z, 0.001) if prev is Vector3 else null, snappedf(lp.z, 0.001),
				inside, hit, snappedf(_cool, 0.01), latch0, snappedf(lp.x - c.x, 0.001), snappedf(lp.y - c.y, 0.001)])
			if poke_log.size() > 48: poke_log.pop_front()
		# (wristmenu2-1109) the game's OWN crossing record, frame-true by construction (tip + button from the same drawn frame):
		# [seq, frame, x, y (m, from the button centre, on its face), on the button, prev z, z, hit, cooldown, scale k]
		if crossed != null:
			cross_seq += 1
			cross_log.append([cross_seq, Engine.get_process_frames(), snappedf(crossed.x, 0.0001), snappedf(crossed.y, 0.0001),
				absf(crossed.x) < size.x * 0.5 and absf(crossed.y) < size.y * 0.5, snappedf((prev as Vector3).z, 0.001),
				snappedf(lp.z, 0.001), hit, snappedf(_cool, 0.01), snappedf(_k() if rig else 1.0, 0.001)])
			if cross_log.size() > 32: cross_log.pop_front()
		elif hit and cross_log.size() > 0 and int(cross_log[-1][1]) < Engine.get_process_frames():
			cross_log[-1][7] = true                               # the press came on a later frame than the crossing (dead band)
	return hit
var poke_log: Array = []                  ## tests: [frame, prev z, z, inside, hit, cooldown, latch, x, y] near the face, poke_log_id
var poke_log_id := ""
var cross_log: Array = []                 ## tests: every front → back face crossing of poke_log_id (see above)
var cross_seq := 0

## (d7a-calib-1115, §9.1/§9.2) THE CALIB PAGE: Calib now opens a page on rows 3–4 — Floor (10 s) · Full body · Size / ◂ Back · Skip
## floor — instead of starting the full calibration. Full body keeps the arm-then-confirm press (rig.calib_press).
## (floor8b-1120) + MY FLOOR on row 2: Floor −1 · the value (press = back to 0) · Floor +1 (1 cm steps, rig.floor_trim_step — added on top
## of the measured session floor, never overwritten by it), and the empty slot = Auto (the once-per-session floor prompt on/off)
const CALIB_PAGE := {"body": ["cal_floor", "Floor 10 s"], "rec": ["cal_full", "Full body"], "calib": ["cal_size", "Size"],
	"spawn": ["cal_back", "◂ Back"], "pwr_next": ["cal_skip", "Skip floor"], "pwr_pick": ["cal_auto", "Auto"],
	"menu": ["cal_fdown", "Floor −1"], "sit": ["cal_ftrim", "±0 cm"], "mic": ["cal_fup", "Floor +1"]}
func _calib_label(id: String) -> String:
	var lab := str(CALIB_PAGE[id][1])
	if id == "sit" and rig.has_method("floor_trim"): lab = "%+d cm" % roundi(float(rig.floor_trim()) * 100.0) if absf(float(rig.floor_trim())) >= 0.005 else "±0 cm"
	if id == "pwr_pick" and rig.has_method("floor_auto_on"): lab = "Auto ✓" if rig.floor_auto_on() else "Auto ✗"
	return lab
var calib_page := false
func set_calib_page(on: bool) -> void:
	calib_page = on
	for b in _buttons:
		var lab := ""
		if on and CALIB_PAGE.has(b.id): lab = _calib_label(b.id)
		else:
			for row in ROWS:
				for spec in row:
					if str(spec[0]) == b.id: lab = str(spec[1])
		if not on and b.id == "pwr_pick": continue                # (its label is the live preview power; _process keeps it)
		set_label(b, lab)                                           # (P5 guard: only set_label may touch a button's Label3D)

func _press(id: String) -> void:
	rig.haptic("R", 0.45, 0.04)
	if calib_page and CALIB_PAGE.has(id): id = str(CALIB_PAGE[id][0])
	elif calib_page: set_calib_page(false)                        # (any other button: leave the page, then act)
	presses.append(id)
	if test_dry: return                                           # (dry = record only: the page never opens — xr/wristfit presses all 12)
	match id:
		"cal_none": return
		"cal_fdown", "cal_fup", "cal_ftrim", "cal_auto":         # (floor8b-1120) my manual floor + the auto prompt switch (page stays open)
			if id == "cal_auto":
				if rig.has_method("floor_auto_toggle"): rig.floor_auto_toggle()
			elif rig.has_method("floor_trim_step"):
				rig.floor_trim_step(-1 if id == "cal_fdown" else (1 if id == "cal_fup" else -roundi(float(rig.floor_trim()) * 100.0)))
			set_calib_page(true); return
		"cal_back":
			set_calib_page(false); return
		"cal_floor":
			set_calib_page(false); _set_shown(false)
			if rig.has_method("floor_prompt"): rig.floor_prompt()
			return
		"cal_skip":
			if rig.has_method("floor_skip"): rig.floor_skip()
			if rig.get("floor_prompt_busy") != true: rig.show_notice("No floor prompt running")
			return
		"cal_full":
			# (10-31) arm, then a second press starts it (the panel stays up for that press; it hides once it runs)
			if rig.has_method("calib_press") and rig.calib_press() == "start": set_calib_page(false); _set_shown(false)
			return
		"cal_size":
			# (d7a-body-1115) REAL now: each press steps the torso size Auto → XS → … → XXL → Auto (BONELAB-style shirt size; Auto =
			# from height + weight, Settings ▸ You) and says what it makes. The avatar mapping (body_model.gd) uses it next frame.
			var cur = Settings.get_value("profile", "body_size")
			var i := BodyModel.SIZES.find(str(cur) if cur != null else "AUTO")
			var nxt: String = BodyModel.SIZES[(maxi(i, 0) + 1) % BodyModel.SIZES.size()]
			Settings.set_value("profile", "body_size", nxt)
			var h := float(Settings.get_value("profile", "height_m")); var kg = Settings.get_value("profile", "weight_kg")
			rig.show_notice("Size %s · %s" % ["Auto" if nxt == "AUTO" else nxt, BodyModel.size_text(h, float(kg) if kg != null else 0.0, nxt, str(Settings.get_value("profile", "units")))], 5.0)
			return
	if id == "pwr_next":
		preview_i += 1
		for b in _buttons: if b.id == "pwr_pick": set_label(b, str(button_text("pwr_pick", false)))
		var pv := preview_now()
		if pv != "": rig.show_notice("Next power: " + Net.powers.label(pv) + " — press it to pick")
		return
	if id == "pwr_pick":
		var pv := preview_now()
		if pv == "": return
		Net.powers.pick(pv)
		rig.show_notice("Power: " + Net.powers.label(pv))
		return
	if id == "power:flight":                      # (flystack-1110) flight = an add-on: the button toggles it, the main power stays
		var pf = get_node_or_null("/root/Net/Powers")
		if pf == null: return
		var on: bool = not pf.flies_mine()
		pf.set_flight(on)
		rig.show_notice("Flight " + ("on" if on else "off") + (" + " + pf.label(pf.mine()) if on and pf.mine() != "" else ""))
		return
	if id.begins_with("power:"):
		var pw = get_node_or_null("/root/Net/Powers")
		if pw: pw.pick(id.substr(6))
		rig.show_notice("Power: " + (pw.label(id.substr(6)) if pw else id.substr(6)))
		return
	match id:
		"menu":
			_set_shown(false); rig.set_menu(not rig.menu_panel.visible)
		"sit":
			rig.toggle_sit()
		"rec":
			if rig.get("mocap"): rig.mocap.toggle()
		"course":
			_set_shown(false); load("res://scripts/city.gd").menu_cancel()
		"hands":
			_set_shown(false)
			if rig.has_method("reset_hands"): rig.reset_hands()
		"spawn":
			# (b3s 11-07) UNSTUCK: ONE tap asks the server (Net.unstuck_request → an ORDERED hop through Teleport: never an
			# anti-cheat flag). Zeke 11-07: one tap, not press-twice — the server's UNSTUCK_COOL_S still rate-limits it.
			_set_shown(false); rig.show_notice("Back to the temple spawn"); Net.unstuck_request()
		"calib":
			# (d7a-calib-1115) the Calib PAGE (Floor 10 s · Full body · Size); a floor prompt running ⇒ the page's Skip is right there
			set_calib_page(true)
		"body":
			if rig.get("fbt") == null or rig.fbt.live.is_empty():
				# (d7a-calib-1115, §9.2) trackers reach us ONLY through SteamVR (incl. Air Link/Link → SteamVR): say so on another runtime
				var rk: String = rig.runtime_kind() if rig.has_method("runtime_kind") else ""
				if rk == "meta": rig.show_notice("Body trackers need SteamVR as the OpenXR runtime — you're on the Meta (Oculus) runtime", 5.0)
				else: rig.show_notice("No body trackers on (SteamVR ▸ Manage Trackers)")
			else:
				# (d7a-fbt-1115) VRChat-shaped: the calibration POSE on the shared 10 s countdown (a press while it runs cancels)
				_set_shown(false); rig.fbt.calibrate_pose()
		"mic":
			var on := not bool(Settings.get_value("audio", "mic_on"))
			Settings.set_value("audio", "mic_on", on)
			rig.show_notice("Microphone " + ("ON" if on else "OFF"))

## left X: tap = x_tap (kick); hold 3 s = full menu, with a growing bar by the wrist and haptic ticks
func _x_hold(delta: float) -> void:
	var down: bool = bool(test_x) if test_x != null else _left().is_button_pressed("ax_button")
	if down:
		if _x_t < 0.0: _x_t = 0.0; _x_fired = false; _x_tick = 0
		_x_t += delta
		if not _x_fired:
			if _x_t > TAP_MAX:
				var k := clampf(_x_t / HOLD_MENU, 0.0, 1.0)
				var n := int(round(k * 10))
				_hold_label.text = ("Close menu " if rig.menu_panel.visible else "Menu ") + "█".repeat(n) + "░".repeat(10 - n)
				_hold_label.visible = true
				var w := _wrist()
				_hold_label.global_position = (w[0] as Vector3) + Vector3.UP * 0.12
				var cam: Vector3 = rig.camera.global_position
				var f := cam - _hold_label.global_position
				if f.length() > 0.01: _hold_label.global_basis = Basis.looking_at(-f.normalized(), Vector3.UP)
				var tick := int(_x_t / 0.5)
				if tick > _x_tick: _x_tick = tick; rig.haptic("L", 0.12 + 0.1 * k, 0.02)
			if _x_t >= HOLD_MENU:
				_x_fired = true; _hold_label.visible = false
				rig.haptic("L", 0.9, 0.18)
				rig.set_menu(not rig.menu_panel.visible)
	elif _x_t >= 0.0:
		if _x_t < TAP_MAX and not rig.menu_panel.visible: x_tap.emit()   # (friends-1103) no kick while the menu is up
		_x_t = -1.0; _hold_label.visible = false
