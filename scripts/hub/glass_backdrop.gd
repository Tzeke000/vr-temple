class_name GlassBackdrop extends Control
## THE BLURRED BACKGROUND every glass panel samples (hubglass-1128, research §2.2).
## Put the background (the hub universe; the demo's star shader) under `space`. It is drawn full screen, and blurred ONCE
## per frame for all panels: H pass at ¼ width, V pass at ¼ height (separable Gaussian, ui/hub/blur.gdshader).
## No per-panel back-buffer copies, no screen-texture mips (those misbehave on Mobile).

const BLUR := preload("res://ui/hub/blur.gdshader")
@export var sigma_1080 := 24.0   # blur radius in px at 1080p (research: 20-40)
@export var live := true         # false = a STATIC background (the #191 Client): the chain renders a few frames after each resize, then stops

var space := SubViewport.new()
var blurred: Texture2D
var _h := SubViewport.new()
var _v := SubViewport.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_to_group(&"glass_backdrop")
	for vp: SubViewport in [space, _h, _v]:
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
	_h.disable_3d = true
	_v.disable_3d = true
	var show := TextureRect.new()
	show.texture = space.get_texture()
	show.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	show.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	show.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(show)
	_h.add_child(_pass(space.get_texture(), Vector2.RIGHT))
	_v.add_child(_pass(_h.get_texture(), Vector2.DOWN))
	blurred = _v.get_texture()
	get_viewport().size_changed.connect(_fit)
	_fit()

func _pass(src: Texture2D, dir: Vector2) -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	r.material = ShaderMaterial.new()
	r.material.shader = BLUR
	r.material.set_shader_parameter("src", src)
	r.material.set_shader_parameter("dir", dir)
	return r

func _fit() -> void:
	var s := Vector2i(get_viewport().get_texture().get_size())   # real pixels (canvas units differ under content scale)
	space.size = s
	_h.size = Vector2i(maxi(s.x / 4, 1), s.y)
	_v.size = Vector2i(maxi(s.x / 4, 1), maxi(s.y / 4, 1))
	for vp in [_h, _v]:
		vp.get_child(0).material.set_shader_parameter("sigma_px", sigma_1080 * s.y / 1080.0)
	if not live: _settle()

func _settle() -> void:
	for vp: SubViewport in [space, _h, _v]: vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 3: await get_tree().process_frame   # space → H → V: a frame each, whatever order they draw in
	for vp: SubViewport in [space, _h, _v]: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
