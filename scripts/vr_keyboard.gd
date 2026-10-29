extends Control
## THE VR KEYBOARD (Zeke 10-29: "a keyboard I can actually type on in VR · key hit areas must be EXACT · numbers, a working
## shift, backspace, space, enter, a clear X close"). Shown under the settings panel (rig_xr.gd) while a text field there has
## focus; drawn in its own Viewport2Din3D and pressed with the laser + trigger.
## Modelled on the Meta Quest keyboard (VK sample docs: shift once = ONE capital, twice quickly = caps lock; laser with a
## hover highlight) and the SteamVR overlay keyboards (sticky modifiers; hiding the keyboard drops them). XR Tools ships a
## keyboard too (objects/virtual_keyboard.tscn) — first used here, then replaced: no close key, shift doesn't give symbols,
## no hover, 8-px dead gaps, and its keys post GLOBAL key events (Input.parse_input_event) the whole game sees.
## • HIT AREA = THE WHOLE CELL. Keys tile a U-px grid; each Button's rect is its full cell (the drawn key is inset 3 px by a
##   clear border), so any point maps to exactly one key — never its neighbour. Buttons fire on RELEASE over the same key
##   (Godot's press-attempt rule): press on one key, slide onto the next, let go = nothing typed.
## • Layers: abc · Shift (one capital, number row → ! @ # …, , . → < >) · CAPS (double-tap Shift) · ?123 (symbols).
## • Bksp repeats while held (0.5 s, then ~14/s); ‹ › move the caret; Enter = done; X = close (focus released ⇒ hidden).
## • Keys go ONLY into the settings panel (signal send → rig pushes InputEventKey into that SubViewport), never to the game.

signal send(keycode: int, unicode: int)   ## one key for the focused text field (KEY_NONE + unicode for a character)
signal close_requested
signal clicked                            ## any key (the rig buzzes the right hand)

const U := 70.0                           ## one key cell, px (viewport 792 × 372 at 0.64 m wide ⇒ ~5.7 cm keys)
const PAD := 11.0
const SIZE := Vector2(792, 372)
const ACCENT := Color(0.72, 0.55, 1.0)
const LOWER := ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm,."]
const UPPER := ["!@#$%^&*()", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM<>"]
const SYMS := ["1234567890", "-_=+[]{}\\|", ";:'\"/?~`*", "<>()!#$%&"]
const ROW_X := [0.0, 0.0, 0.5, 2.0]       ## where each character row starts (cells)
const SHIFT_DOUBLE_S := 0.45

enum { ABC, SHIFT, CAPS, SYM }
var layer := ABC
var _chars := []                          ## [Button, row, col]
var _shift_btn: Button
var _sym_btn: Button
var _shift_t := -10.0
var _bk_hold := false
var _bk_t := 0.0
var _bk_next := 0.0
var _bk_rep := false

func _ready() -> void:
	custom_minimum_size = SIZE; size = SIZE
	var bg := Panel.new(); bg.size = SIZE
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.07, 0.05, 0.11, 0.97)
	sb.border_color = ACCENT; sb.set_border_width_all(2); sb.set_corner_radius_all(12)
	bg.add_theme_stylebox_override("panel", sb); add_child(bg)
	for r in 4:
		for c in (LOWER[r] as String).length():
			var b := _key(Vector2(ROW_X[r] + c, r), 1.0, "")
			b.pressed.connect(func(): _char(r, c))
			_chars.append([b, r, c])
	var bk := _key(Vector2(10, 0), 1.0, "Bksp", "Bksp")
	bk.button_down.connect(func(): _bk_hold = true; _bk_t = 0.0; _bk_next = 0.5; _bk_rep = false)
	bk.button_up.connect(func(): _bk_hold = false)
	bk.pressed.connect(func(): if not _bk_rep: _send(KEY_BACKSPACE, 0))
	var x := _key(Vector2(10, 1), 1.0, "X", "X", Color(0.62, 0.12, 0.16))
	x.add_theme_font_size_override("font_size", 34)
	x.pressed.connect(func(): clicked.emit(); close_requested.emit())
	_key(Vector2(9.5, 2), 1.5, "Enter", "Enter", Color(0.22, 0.32, 0.55)).pressed.connect(func(): _send(KEY_ENTER, 0))
	_shift_btn = _key(Vector2(0, 3), 2.0, "Shift", "Shift")
	_shift_btn.pressed.connect(_shift)
	_sym_btn = _key(Vector2(0, 4), 2.0, "?123", "Sym")
	_sym_btn.pressed.connect(func(): clicked.emit(); _set_layer(ABC if layer == SYM else SYM))
	_key(Vector2(2, 4), 1.0, "@", "@").pressed.connect(func(): _send(KEY_NONE, "@".unicode_at(0)))
	_key(Vector2(3, 4), 5.0, "Space", "Space").pressed.connect(func(): _send(KEY_NONE, 32))
	_key(Vector2(8, 4), 1.0, ":", ":").pressed.connect(func(): _send(KEY_NONE, ":".unicode_at(0)))
	_key(Vector2(9, 4), 1.0, "‹", "Left").pressed.connect(func(): _send(KEY_LEFT, 0))
	_key(Vector2(10, 4), 1.0, "›", "Right").pressed.connect(func(): _send(KEY_RIGHT, 0))
	_set_layer(ABC)

## one key: its Button covers the WHOLE cell (the hit area); the visible key is inset by a clear 3-px border
func _key(cell: Vector2, w: float, text: String, id := "", col := Color(0.17, 0.15, 0.24)) -> Button:
	var b := Button.new(); b.text = text; b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2(PAD, PAD) + cell * U; b.size = Vector2(w * U, U)
	b.add_theme_font_size_override("font_size", 28)
	for st in [["normal", col], ["hover", col.lightened(0.28)], ["pressed", ACCENT], ["hover_pressed", ACCENT]]:
		var s := StyleBoxFlat.new(); s.bg_color = st[1]; s.set_corner_radius_all(9)
		s.border_color = Color(0, 0, 0, 0); s.set_border_width_all(3)
		b.add_theme_stylebox_override(st[0], s)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	if id != "": b.set_meta("key", id)
	add_child(b)
	return b

func _rows() -> Array:
	match layer:
		SHIFT, CAPS: return UPPER
		SYM: return SYMS
	return LOWER

func _set_layer(l: int) -> void:
	layer = l
	var rows := _rows()
	for k in _chars:
		var ch: String = (rows[k[1]] as String)[k[2]]
		(k[0] as Button).text = ch; (k[0] as Button).set_meta("key", ch)
	_shift_btn.text = "CAPS" if layer == CAPS else ("SHIFT" if layer == SHIFT else "Shift")
	_shift_btn.add_theme_color_override("font_color", ACCENT if layer in [SHIFT, CAPS] else Color.WHITE)
	_sym_btn.text = "ABC" if layer == SYM else "?123"

func _char(r: int, c: int) -> void:
	_send(KEY_NONE, (_rows()[r] as String).unicode_at(c))
	if layer == SHIFT: _set_layer(ABC)                 # one-shot shift

func _shift() -> void:
	clicked.emit()
	var now := Time.get_ticks_msec() / 1000.0
	if layer == SHIFT and now - _shift_t < SHIFT_DOUBLE_S: _set_layer(CAPS)
	elif layer == SHIFT or layer == CAPS: _set_layer(ABC)
	else: _set_layer(SHIFT)
	_shift_t = now

func _send(kc: int, uc: int) -> void:
	clicked.emit(); send.emit(kc, uc)

## back to plain lower case (the rig calls this every time it shows the keyboard — modifiers don't outlive it)
func reset() -> void:
	_bk_hold = false; _set_layer(ABC)

func _process(delta: float) -> void:
	if not _bk_hold: return
	_bk_t += delta
	if _bk_t >= _bk_next:
		_bk_next = _bk_t + 0.07; _bk_rep = true
		_send(KEY_BACKSPACE, 0)
