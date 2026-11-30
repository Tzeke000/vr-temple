class_name GlassPanel extends PanelContainer
## A FROSTED GLASS card (hubglass-1128). Lay it out like any PanelContainer; it draws ui/hub/glass_panel.gdshader over its
## rect + a PAD skirt (the shadow) from the nearest GlassBackdrop's blurred screen. hover = rim/tint up + a 1 % lift.

const SHADER := preload("res://ui/hub/glass_panel.gdshader")
const PAD := 48.0
@export var radius := float(HubStyle.RADIUS)
var _mat := ShaderMaterial.new()

func _ready() -> void:
	theme_type_variation = &"GlassPanel"
	_mat.shader = SHADER
	_mat.set_shader_parameter("pad", PAD)
	_mat.set_shader_parameter("hover", 0.0)   # tweened: must exist as a property
	_mat.set_shader_parameter("radius", radius)
	_mat.set_shader_parameter("tint", HubStyle.GLASS_TINT)
	_mat.set_shader_parameter("shadow", HubStyle.SHADOW)
	var bd := get_tree().get_first_node_in_group(&"glass_backdrop") as GlassBackdrop
	if bd: _mat.set_shader_parameter("backdrop", bd.blurred)
	material = _mat
	resized.connect(func() -> void: pivot_offset = size / 2; queue_redraw())
	mouse_entered.connect(hover.bind(true))
	mouse_exited.connect(hover.bind(false))

func _draw() -> void:
	_mat.set_shader_parameter("size", size)
	draw_rect(Rect2(-Vector2.ONE * PAD, size + Vector2.ONE * PAD * 2), Color.WHITE)

func hover(on: bool) -> void:
	var tw := create_tween().set_parallel()
	HubStyle.tween(tw, _mat, "shader_parameter/hover", 1.0 if on else 0.0, HubStyle.FAST)
	HubStyle.tween(tw, self, "scale", Vector2.ONE * (1.01 if on else 1.0), HubStyle.BASE)

## Entrance: fade + RISE px, after `delay` s. Call once the container has laid the panel out.
func enter(delay := 0.0) -> void:
	var y := position.y
	modulate.a = 0.0
	position.y = y + HubStyle.RISE
	var tw := create_tween().set_parallel()
	HubStyle.tween(tw, self, "modulate:a", 1.0, HubStyle.SLOW).set_delay(delay)
	HubStyle.tween(tw, self, "position:y", y, HubStyle.SLOW).set_delay(delay)
