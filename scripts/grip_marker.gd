extends MeshInstance3D
## (g7a-1115, list 7A §2) THE WHITE GRIP MARKER — a small white dot on a grip while a hand is near it (prop.gd _grip_marker). Zeke 11-15:
## BONELAB shows "a white thing that pops up" where you can grab. Dim = near, bright = a close now takes this grip. Drawn on top
## (no depth test: the grip point is INSIDE the gun's handle), unshaded, never casts. It hides itself 3 frames after the last
## sighting (no hand asks any more: the hand left, or it closed and is holding something), and stops processing while hidden.
static var _m_dim: StandardMaterial3D
static var _m_lit: StandardMaterial3D
static var _mesh: SphereMesh
var _seen := -100

static func _mat(a: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, a); m.no_depth_test = true; m.render_priority = 10; m.disable_receive_shadows = true
	return m

func _ready() -> void:
	if _mesh == null:
		_mesh = SphereMesh.new(); _mesh.radius = 0.008; _mesh.height = 0.016; _mesh.radial_segments = 10; _mesh.rings = 5
		_m_dim = _mat(0.45); _m_lit = _mat(0.95)
	mesh = _mesh; material_override = _m_dim; cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group("decor"); visible = false; set_process(false)

func show_for(takes: bool) -> void:
	_seen = Engine.get_process_frames()
	material_override = _m_lit if takes else _m_dim
	scale = Vector3.ONE * (1.25 if takes else 1.0)
	if not visible: visible = true; set_process(true)

func _process(_d: float) -> void:
	if Engine.get_process_frames() - _seen > 3: visible = false; set_process(false)
