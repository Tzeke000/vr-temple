extends Node3D
## QUICK WRIST MENU + "hold X for the menu" (Zeke 10-26: "I couldn't open settings in VR").
##
## • Turn your LEFT palm toward your face (like checking a watch) → a small panel floats above the wrist.
##   Poke its buttons with your RIGHT index finger: No power / Web / Flight · Menu / Sit / Mic.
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
var shown := false
var _look_t := 0.0
var _buttons: Array = []                  ## {id, node, mat, label, pos: Vector2}
var _prev_z := {}                         ## button id -> true while the fingertip is armed in front of it
var _cool := 0.0
var _x_t := -1.0                          ## how long X has been held (-1 = up)
var _x_fired := false
var _x_tick := 0
var _hold_label: Label3D
var test_tip = null                       ## tests: a Vector3 fingertip that overrides the real one
var test_x = null                         ## tests: true/false overrides the real X button

const ROWS := [
	[["power:", "None"], ["power:web", "Web"], ["power:flight", "Flight"]],
	[["menu", "Menu"], ["sit", "Sit"], ["mic", "Mic"]],
	[["body", "Body"], ["rec", "Rec"]],                   # re-take the full-body trackers' standing heights (fbt.gd) — stand straight, then poke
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
			var p := Vector2((c - 1) * (BTN.x + GAP), ((ROWS.size() - 1) * 0.5 - r) * (BTN.y + GAP))
			_add_button(str(spec[0]), str(spec[1]), p)
	_hold_label = Label3D.new(); _hold_label.font_size = 36; _hold_label.pixel_size = 0.0011
	_hold_label.outline_size = 8; _hold_label.no_depth_test = true; _hold_label.modulate = Color(1, 0.9, 0.55)
	_hold_label.visible = false
	add_child(_hold_label)
	panel.visible = false
	for n in find_children("*", "MeshInstance3D", true, false): Solid.decor(n)

func _add_button(id: String, text: String, p: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new(); m.size = Vector3(BTN.x, BTN.y, 0.006)
	mi.mesh = m; mi.position = Vector3(p.x, p.y, -0.003)
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	panel.add_child(mi)
	var lb := Label3D.new(); lb.text = text; lb.font_size = 28; lb.pixel_size = 0.00052; lb.outline_size = 6   # (fits a 4.6 cm button — seen in a sim still 10-26)
	lb.position = Vector3(p.x, p.y, 0.001); lb.no_depth_test = true
	panel.add_child(lb)
	_buttons.append({"id": id, "node": mi, "mat": mat, "label": lb, "pos": p})

func _left() -> XRController3D: return rig.left
func _right() -> XRController3D: return rig.right

## the right index fingertip, from the RAW controller (not the collision hand): a UI poke must never be blocked by
## physics — the collision hand meets the left hand / my own body when reaching across (measured in xr_menu.py)
const TIP := Vector3(0, -0.01, -0.10)
func _tip():
	if test_tip != null: return test_tip
	var r := _right()
	if r == null or not r.get_has_tracking_data(): return null
	return r.global_transform * TIP

## where the wrist is + which way the inside of the wrist faces (left Touch: palm faces the controller's +X)
func _wrist() -> Array:
	var g: Transform3D = _left().global_transform
	var palm_n := g.basis.x.normalized()
	var at := g.origin + g.basis.z.normalized() * 0.07
	return [at, palm_n]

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
	var ok: bool = tracked and to_eye.length() < MAX_DIST and not rig.menu_panel.visible
	if shown:
		if not ok or facing < HIDE_DOT: _set_shown(false)
	else:
		_look_t = _look_t + delta if (ok and facing > SHOW_DOT) else 0.0
		if _look_t >= SHOW_DWELL: _set_shown(true)
	if shown:
		# float just off the inside of the wrist, upright, facing the eyes
		var pos := at + palm_n * 0.06 + Vector3.UP * 0.03
		var fwd := cam - pos; fwd.y *= 0.6
		if fwd.length() > 0.01:
			panel.global_transform = Transform3D(Basis.looking_at(-fwd.normalized(), Vector3.UP), pos)
		_refresh()
		_poke()

func _set_shown(on: bool) -> void:
	shown = on; panel.visible = on; _look_t = 0.0; _prev_z.clear()
	if on: rig.haptic("L", 0.15, 0.03)

func _active(id: String) -> bool:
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

func _refresh() -> void:
	for b in _buttons:
		var on: bool = _active(b.id)
		var col := Color(0.15, 0.55, 0.95) if on else Color(0.22, 0.24, 0.3)
		if b.id == "mic" and not on: col = Color(0.6, 0.15, 0.15)
		b.mat.albedo_color = col
		if b.id == "sit": b.label.text = "Stand" if on else "Sit"
		if b.id == "mic": b.label.text = "Mic on" if on else "Mic off"
		if b.id == "body": b.label.text = ("Body %d" % rig.fbt.live.size()) if on else "Body"
		if b.id == "rec": b.label.text = "Stop" if on else "Rec"

## a press = the fingertip ENTERS the button's column from the FRONT (armed), then sinks PRESS_DEPTH past the face.
## (v1 needed the crossing inside ONE frame — a slow, careful poke never fired; caught by xr_menu.py 10-26.)
func _poke() -> void:
	var tip = _tip()
	if tip == null: return
	var lp: Vector3 = panel.to_local(tip)
	for b in _buttons:
		var p: Vector2 = b.pos
		var inside := absf(lp.x - p.x) < BTN.x * 0.5 and absf(lp.y - p.y) < BTN.y * 0.5
		if not inside or lp.z < -0.05 or lp.z > 0.08:
			_prev_z.erase(b.id); continue
		if lp.z > PRESS_DEPTH * 0.5: _prev_z[b.id] = true            # armed: in front of this button
		elif lp.z <= -PRESS_DEPTH and _prev_z.get(b.id, false) and _cool <= 0.0:
			_prev_z.erase(b.id)                                         # one press per approach
			_press(str(b.id))
			_cool = COOLDOWN

func _press(id: String) -> void:
	rig.haptic("R", 0.45, 0.04)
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
		"body":
			if rig.get("fbt") == null or rig.fbt.live.is_empty():
				rig.show_notice("No body trackers on (SteamVR ▸ Manage Trackers)")
			else:
				rig.fbt.calibrate(); rig.show_notice("Body trackers calibrated: " + ", ".join(rig.fbt.live))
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
		if _x_t < TAP_MAX: x_tap.emit()
		_x_t = -1.0; _hold_label.visible = false
