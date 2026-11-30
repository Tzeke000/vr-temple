extends StaticBody3D
## A VRChat-style pointable menu button: aim the VR laser at it and pull the trigger (XR Tools
## pointer events), or on desktop look at it and click (player_flat calls point_press()).
## Lives on the UI layer (XR Tools' pointer mask); emits `pressed`.
signal pressed
var label_text := "BUTTON"
var size := Vector2(0.26, 0.11)
var active := false: set = set_active
var _mat: StandardMaterial3D
var _label: Label3D
var _hover := false

func _ready() -> void:
	collision_layer = Layers.UI; collision_mask = 0
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(size.x, size.y, 0.03)
	cs.shape = bs; add_child(cs)
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(size.x, size.y, 0.025)
	mi.mesh = bm; _mat = StandardMaterial3D.new(); _mat.roughness = 0.4
	mi.material_override = _mat; add_child(mi); Solid.decor(mi)
	var l := Label3D.new(); l.text = label_text; l.font_size = 40; l.pixel_size = 0.0016; l.outline_size = 6; TextBoard.mounted(l, self)
	l.position = Vector3(0, 0, 0.016); add_child(l); _label = l
	_refresh()

func set_active(on: bool) -> void:
	active = on; if _mat: _refresh()

func _process(_d: float) -> void:
	if _label and _label.text != label_text: _label.text = label_text

func _refresh() -> void:
	var c := Color(0.25, 0.55, 1.0) if active else Color(0.16, 0.15, 0.2)
	if _hover: c = c.lightened(0.25)
	_mat.albedo_color = c
	_mat.emission_enabled = active; _mat.emission = Color(0.2, 0.45, 1.0); _mat.emission_energy_multiplier = 0.6

## XR Tools laser pointer
func pointer_event(e) -> void:
	match e.event_type:
		XRToolsPointerEvent.Type.ENTERED: _hover = true; _refresh()
		XRToolsPointerEvent.Type.EXITED: _hover = false; _refresh()
		XRToolsPointerEvent.Type.PRESSED: point_press()

## desktop click / VR trigger
func point_press() -> void:
	Haptics.click()
	pressed.emit()
