extends Node3D
## VRChat-style mirror. A second camera sits at the viewer's reflection behind the glass, looking back
## through the mirror rectangle with an OFF-AXIS frustum whose near plane is exactly the glass (so
## nothing behind the mirror leaks in), renders into a SubViewport, and the glass shows it flipped.
## Modes (button on the frame, per person — like VRChat): Off · Avatars only · Everything.
## Your OWN avatar is drawn on visual layer VIS_SELF: hidden from your eyes, visible in mirrors.
## Quality = Settings ▸ Graphics ▸ Mirror quality. Only renders while someone is in front and close.

enum Mode { OFF, AVATARS, EVERYTHING }
const MODE_NAMES := ["MIRROR: OFF", "MIRROR: AVATARS", "MIRROR: EVERYTHING"]
const VIS_WORLD := 1
const VIS_SELF := 2           ## my own avatar (mirror-only)
const VIS_AVATARS := 4        ## other people's avatars
const VIS_FIRST_PERSON := 8   ## my head-less first-person body (my eyes only, never mirrors)
const W := 1.6
const H := 2.1
var mode := Mode.OFF
var _vp: SubViewport
var _cam: Camera3D
var _glass: MeshInstance3D
var _mat: ShaderMaterial
var _dark: StandardMaterial3D
var _label: Label3D
var _bg_env: Environment
var _buttons := []
var _quality := "medium"

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D view : source_color, filter_linear;
void fragment() {
	ALBEDO = texture(view, vec2(1.0 - UV.x, UV.y)).rgb;
}
"""

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0)
	for spec in [[Vector3(W + 0.16, 0.08, 0.08), Vector3(0, H + 0.24, 0)], [Vector3(W + 0.16, 0.08, 0.08), Vector3(0, 0.16, 0)],
			[Vector3(0.08, H + 0.16, 0.08), Vector3(-W * 0.5 - 0.04, H * 0.5 + 0.2, 0)], [Vector3(0.08, H + 0.16, 0.08), Vector3(W * 0.5 + 0.04, H * 0.5 + 0.2, 0)],
			[Vector3(W + 0.5, 0.12, 0.6), Vector3(0, 0.06, -0.1)]]:
		var m := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = spec[0]
		m.mesh = b; m.position = spec[1]; m.material_override = wood
		add_child(m); Solid.box(m)
	_vp = SubViewport.new(); _vp.name = "MirrorView"
	_vp.handle_input_locally = false; _vp.msaa_3d = Viewport.MSAA_2X
	add_child(_vp)
	_cam = Camera3D.new(); _cam.current = true; _cam.projection = Camera3D.PROJECTION_FRUSTUM
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_vp.add_child(_cam)
	_bg_env = Environment.new(); _bg_env.background_mode = Environment.BG_COLOR
	_bg_env.background_color = Color(0.08, 0.07, 0.1); _bg_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_bg_env.ambient_light_color = Color(0.7, 0.68, 0.75); _bg_env.ambient_light_energy = 1.0
	_glass = MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(W, H)
	_glass.mesh = q; _glass.position = Vector3(0, H * 0.5 + 0.2, 0.0)
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SHADER; _mat.shader = sh
	_mat.set_shader_parameter("view", _vp.get_texture())
	_dark = StandardMaterial3D.new(); _dark.albedo_color = Color(0.05, 0.06, 0.08); _dark.metallic = 0.9; _dark.roughness = 0.08
	add_child(_glass); Solid.decor(_glass)
	# VRChat-style panel beside the glass: point + trigger (VR) or look + click (desktop)
	var panel := Node3D.new(); panel.name = "Panel"
	panel.position = Vector3(W * 0.5 + 0.36, 1.25, 0.05); add_child(panel)
	var board := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(0.36, 0.62, 0.03)
	board.mesh = bb; board.material_override = wood; board.position.z = -0.02; panel.add_child(board); Solid.box(board)
	var title := Label3D.new(); title.text = "MIRROR"; title.font_size = 34; title.pixel_size = 0.0016
	title.position = Vector3(0, 0.26, 0.0); panel.add_child(title)
	var names := ["OFF", "LOW", "MEDIUM", "HIGH"]
	for i in names.size():
		var btn := StaticBody3D.new(); btn.set_script(load("res://scripts/point_button.gd"))
		btn.label_text = names[i]; btn.position = Vector3(0, 0.15 - i * 0.13, 0.0)
		panel.add_child(btn); _buttons.append(btn)
		btn.pressed.connect(_on_panel.bind(names[i]))
	_apply_quality()
	_quality = str(Settings.get_value("graphics", "mirror_quality"))
	_apply_quality()
	set_mode(Mode.OFF)          # like VRChat: mirrors start off — you turn one on

func _on_panel(which: String) -> void:
	if which == "OFF":
		set_mode(Mode.OFF)
	else:
		_quality = which.to_lower(); _apply_quality(); set_mode(Mode.EVERYTHING)

func set_mode(m: int) -> void:
	mode = m
	for b in _buttons:
		b.active = (b.label_text == "OFF" and mode == Mode.OFF) or (mode != Mode.OFF and b.label_text.to_lower() == _quality)
	_glass.material_override = _dark if mode == Mode.OFF else _mat
	_cam.cull_mask = (VIS_SELF | VIS_AVATARS) if mode == Mode.AVATARS else (0xFFFFF & ~VIS_FIRST_PERSON)
	_cam.environment = _bg_env if mode == Mode.AVATARS else null

func _apply_quality() -> void:
	var h: int = {"low": 512, "medium": 1024, "high": 1600}.get(_quality, 1024)
	_vp.size = Vector2i(int(h * W / H), h)

func _process(_d: float) -> void:
	var viewer := get_viewport().get_camera_3d()
	var active := mode != Mode.OFF and viewer != null
	var n := global_transform.basis.z.normalized()          # the glass faces local +Z
	var p0 := _glass.global_position
	var c := viewer.global_position if viewer else Vector3.ZERO
	var d := (c - p0).dot(n) if viewer else -1.0
	if active and (d < 0.05 or c.distance_to(p0) > 14.0): active = false   # behind it or far away: don't render
	if active:                                                # looking away from it: don't render either
		var seen := false
		for corner in [Vector3(-W, -H, 0), Vector3(W, -H, 0), Vector3(-W, H, 0), Vector3(W, H, 0), Vector3.ZERO]:
			if viewer.is_position_in_frustum(_glass.global_transform * (corner * 0.5)): seen = true; break
		active = seen
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if not active: return
	var mx := global_transform.basis.x.normalized(); var my := global_transform.basis.y.normalized()
	var c2 := c - 2.0 * d * n                                 # the viewer reflected behind the glass
	_cam.global_transform = Transform3D(Basis(-mx, my, -n), c2)   # looks along +n, back through the glass
	var rel := p0 - c2
	_cam.set_frustum(H, Vector2(rel.dot(-mx), rel.dot(my)), d, 60.0)
