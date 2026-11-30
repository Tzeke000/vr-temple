extends Control
## The #191 Client cold-start intro (hubintro-1128, beat sheet hub9d_look/beat_sheet_20s.md). The launcher adds it ONLY on a
## cold start (its own per-process flag) and raises its panels on `finished` (17.0 s); the intro then stays behind them as
## the hub sky (stars + the galaxy). The eye is a pre-rendered video (Cycles is ~4 s/frame: see the harness hub/intro/);
## glyphs, waves, galaxy zoom, logo and timing are live, so one 9.4 s video is the only heavy asset.
##   godot --path . res://scenes/hub/intro.tscn [-- --short]        --short = reduced motion: still title, then the hub
signal finished

const EYE := preload("res://assets/hub/intro/eye.ogv")
const GALAXY := preload("res://assets/hub/intro/galaxy.jpg")
const LOGO := preload("res://assets/hub/intro/logo.png")     # "Experiment #191 Studios", option B (hub9d_look/logo)
const SFX := preload("res://assets/hub/intro/intro_sfx.ogg")
const MUSIC_AT := 11.0          # Zeke's track enters here (beat sheet ♪); set `music` before adding the intro
const DONE_AT := 17.0
const SKIP_LOCK := 1.0          # input ignored this long, so a stray click can't skip
const CUT := 9.4                # hidden cut: pupil black -> galaxy speck, same screen point (the centre)

@export var short := false      # reduced motion / intro=short: still title (galaxy + logo), then the hub
var music: AudioStream          # Zeke's track; null = the silent slot

var t := 0.0
var _done := false
var _skip_t := -1.0             # >= 0 while a skip fade runs
var sky := ColorRect.new()
var galaxy := TextureRect.new()
var speck := ColorRect.new()    # the 9.6 s light point (the minified galaxy alone averages to black)
var eye := VideoStreamPlayer.new()
var glyphs := ColorRect.new()
var logo := TextureRect.new()
var black := ColorRect.new()
var sfx := AudioStreamPlayer.new()
var music_player := AudioStreamPlayer.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	var stars := _mat(load("res://ui/hub/stars.gdshader"))
	stars.set_shader_parameter("extras", 0.0)
	sky.material = stars
	galaxy.texture = GALAXY
	galaxy.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # the 9.6 s speck is the whole galaxy minified (+ the defocus)
	galaxy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	galaxy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	galaxy.material = _mat(_shader("render_mode blend_add;   // drawn on black\nuniform float blur = 0.0;\nvoid fragment() { COLOR = textureLod(TEXTURE, UV, blur) * COLOR; }"))
	speck.material = _mat(_shader("render_mode blend_add;\nvoid fragment() { float d = length(UV - 0.5) * 2.0; COLOR = vec4(vec3(1.0, 0.95, 0.85) * exp(-d * d * 6.0), 1.0) * COLOR.a; }"))
	eye.stream = EYE
	eye.expand = true
	glyphs.material = _mat(load("res://scripts/hub/ascii_screen.gdshader"))
	logo.texture = LOGO
	logo.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.material = CanvasItemMaterial.new()
	logo.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD  # the logo is drawn on black: add it over the galaxy
	black.color = Color.BLACK
	for c: Control in [bg, sky, galaxy, speck, eye, glyphs, logo, black]:
		c.mouse_filter = MOUSE_FILTER_IGNORE
		if c not in [galaxy, speck, eye, logo]:   # those are placed by _layout (anchors would fight the pivot)
			c.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		add_child(c)
	sfx.stream = SFX
	music_player.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
	add_child(sfx)
	add_child(music_player)
	short = short or "--short" in OS.get_cmdline_user_args()
	if short:
		t = 14.0 - 0.6                # straight to the title card (no zoom, no eye)
	else:
		eye.play()
	sfx.play(t)
	resized.connect(_layout)
	_layout()
	_apply()

func _layout() -> void:          # the video covers the screen (crop, no letterbox); the galaxy fills the height
	var vs := Vector2(16, 9)
	var k := maxf(size.x / vs.x, size.y / vs.y)
	eye.size = vs * k
	eye.position = (size - eye.size) * 0.5
	galaxy.size = Vector2.ONE * size.y * 1.25
	galaxy.pivot_offset = galaxy.size * 0.5
	galaxy.position = (size - galaxy.size) * 0.5
	logo.size = Vector2(size.y * 0.55, size.y * 0.47)
	speck.size = Vector2.ONE * maxf(12.0, size.y / 45.0)
	speck.position = (size - speck.size) * 0.5
	logo.pivot_offset = logo.size * 0.5

func _process(dt: float) -> void:
	t += dt
	if _skip_t >= 0.0:
		_skip_t += dt
		if _skip_t >= 0.2 and t < DONE_AT + 0.6:
			t = DONE_AT + 0.6      # behind the black: jump to the settled hub sky
		sfx.volume_db = linear_to_db(maxf(0.0, 1.0 - _skip_t / 0.2))
	if t >= MUSIC_AT and music and not music_player.playing:
		music_player.stream = music
		music_player.play()
	if t >= DONE_AT and not _done:
		_done = true
		finished.emit()
	_apply()

func _input(e: InputEvent) -> void:  # beat sheet: any key / mouse button / pad button after 1.0 s = a 400 ms fade
	var press := (e is InputEventKey or e is InputEventMouseButton or e is InputEventJoypadButton) and e.is_pressed()
	if press and t >= SKIP_LOCK:
		skip()
		get_viewport().set_input_as_handled()

func skip() -> void:   # 400 ms: 200 ms to black (SFX ducked), jump to the settled hub sky, 200 ms back (also the VR window's hook)
	if _skip_t < 0.0 and t < DONE_AT:
		_skip_t = 0.0

func _apply() -> void:
	var on_eye := t < CUT
	eye.visible = on_eye
	if not on_eye and eye.is_playing():
		eye.stop()                # a hidden player still decodes
	glyphs.visible = on_eye
	var m: ShaderMaterial = glyphs.material
	# boot: cells switch on from the catchlight outward over 0.8 s; push-in: cells 12 -> 8 -> 5 (whole px, so they
	# don't swim), then the flip wave from the pupil 7.5 -> 9.0 s while the cells keep shrinking to 2 px
	m.set_shader_parameter("reveal", 1.3 * _ease(t / 0.8))
	m.set_shader_parameter("fx_center", Vector2(0.56, 0.42) if t < 4.4 else Vector2(0.5, 0.5))
	m.set_shader_parameter("cell_px", float(round(lerpf(12.0, 5.0, _ease((t - 4.4) / 3.1)) if t < 7.5 else lerpf(5.0, 2.0, _ease((t - 7.5) / 1.5)))))
	m.set_shader_parameter("real_mix", 1.05 * _ease((t - 7.5) / 1.5))
	# galaxy: a speck at the pupil centre from 9.6 s, brightening over 1.2 s (no pop); from 11 s it resolves, the log-scale
	# push decelerating into a hold at 14.0; slow turn; 14-17 dims to 35 % + defocus under the title; then the settled hub sky
	var ls := log(0.004) + 0.49 * clampf(t - 9.6, 0.0, 1.4)        # the eye push's k (0.49/s) carries through the black
	galaxy.scale = Vector2.ONE * (1.0 if short else exp(lerpf(ls, 0.0, _ease((t - 11.0) / 3.0))))
	galaxy.rotation = 0.0 if short else deg_to_rad(-2.0 * (t - 9.6))
	var title := _ease((t - 14.0) / 0.6) - _ease((t - DONE_AT) / 0.5)
	var dim := lerpf(1.0, 0.35, title) * (0.75 if t >= DONE_AT + 0.5 else 1.0)
	galaxy.modulate = Color(dim, dim, dim) * clampf((t - 9.6) / 1.2, 0.0, 1.0)
	speck.modulate.a = 0.0 if short else clampf((t - 9.6) / 1.2, 0.0, 1.0) * (1.0 - _ease((t - 11.0) / 1.5))
	(galaxy.material as ShaderMaterial).set_shader_parameter("blur", 2.5 * title)
	sky.modulate.a = 0.18 * clampf((t - 9.6) / 1.4, 0.0, 1.0) + 0.82 * _ease((t - 13.0) / 4.0)
	logo.modulate.a = title
	logo.position = (size - logo.size) * 0.5 + Vector2(0, 12.0 * (1.0 - _ease((t - 14.0) / 0.6)) - 24.0 * _ease((t - DONE_AT) / 0.5))
	# true black 9.0-9.4 around the hidden cut (beat sheet: ≤ 2 % luma; the rendered pupil is ~9 %), and the skip fade
	var cut := clampf((t - 8.7) / 0.3, 0.0, 1.0) * (1.0 - clampf((t - CUT) / 0.15, 0.0, 1.0))
	var skip := 0.0 if _skip_t < 0.0 else 1.0 - absf(_skip_t - 0.2) / 0.2
	black.modulate.a = maxf(cut, clampf(skip, 0.0, 1.0))
	black.visible = black.modulate.a > 0.0

static func _ease(x: float) -> float:   # ≈ cubic-bezier(0.4,0,0.2,1) (the beat sheet's "premium" curve), clamped
	x = clampf(x, 0.0, 1.0)
	return x * x * x * (x * (6.0 * x - 15.0) + 10.0)

static func _shader(body: String) -> Shader:
	var s := Shader.new()
	s.code = "shader_type canvas_item;\n" + body
	return s

static func _mat(s: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	return m
