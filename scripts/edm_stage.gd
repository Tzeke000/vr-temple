extends Node3D
## An EDM / DJ stage set piece that builds ITSELF when spawned and is fully freed when dismissed
## (queue_free, not just hidden). Lights pulse to a tempo so it feels alive. This is the template
## for "Iris makes things appear" — any set piece is a scene like this you add_child / queue_free.

var _t := 0.0
var _beams: Array[SpotLight3D] = []
var _emat: StandardMaterial3D

## Footprint (local, incl. the stop pedestal) — world.gd keeps this clear of people + walls.
const FOOTPRINT_MIN := Vector3(-6.5, 0.0, -2.3)      # incl. the LED wall behind + the (big) arch truss (stage_show.gd)
const FOOTPRINT_MAX := Vector3(6.5, 9.6, 2.7)

func _ready() -> void:
	_emat = _mk(Color(0.1, 0.9, 1.0), 0.5, Color(0.1, 0.9, 1.0), 3.0)
	_build()
	_build_stairs()
	Surfaces.tag_tree.call_deferred(self)
	# everything you can see on the stage is solid (platform already has its own body)
	for c in get_children():
		if c is MeshInstance3D and not c.get_meta("solid", false): Solid.box(c)
	# its own off-switch: a red button on a pedestal at the front-right corner, on the ground
	var stop := Node3D.new(); stop.set_script(load("res://scripts/pedestal.gd"))
	stop.label = "END STAGE"; stop.action = "stage_off"
	stop.position = Vector3(2.4, 0, 2.3)
	add_child(stop)

func _build() -> void:
	# raised stage platform
	var stage := MeshInstance3D.new()
	var box := BoxMesh.new(); box.size = Vector3(6, 0.6, 3)
	stage.mesh = box
	stage.position = Vector3(0, 0.3, 0)
	stage.material_override = _mk(Color(0.08, 0.08, 0.1), 0.4, Color.BLACK, 0.0, 0.6)
	add_child(stage)
	_static(stage, box, stage.position)
	stage.set_meta("solid", true)

	# DJ booth + two decks
	var booth := MeshInstance3D.new()
	var bb := BoxMesh.new(); bb.size = Vector3(2.4, 1.1, 0.8)
	booth.mesh = bb
	booth.position = Vector3(0, 1.15, -0.4)
	booth.material_override = _mk(Color(0.05, 0.05, 0.07), 0.3, Color.BLACK, 0.0, 0.8)
	add_child(booth)
	for dx in [-0.6, 0.6]:
		var deck := MeshInstance3D.new()
		var dc := CylinderMesh.new(); dc.top_radius = 0.28; dc.bottom_radius = 0.28; dc.height = 0.06
		deck.mesh = dc
		deck.position = Vector3(dx, 1.74, -0.3)
		deck.material_override = _emat
		add_child(deck)

	# speaker stacks
	for sx in [-2.6, 2.6]:
		for sy in range(3):
			var sp := MeshInstance3D.new()
			var sb := BoxMesh.new(); sb.size = Vector3(1.0, 0.9, 0.8)
			sp.mesh = sb
			sp.position = Vector3(sx, 0.95 + sy * 0.92, 0)
			sp.material_override = _mk(Color(0.03, 0.03, 0.04), 0.5)
			add_child(sp)
			var cone := MeshInstance3D.new()
			var cc := CylinderMesh.new(); cc.top_radius = 0.3; cc.bottom_radius = 0.22; cc.height = 0.08
			cone.mesh = cc
			cone.rotation_degrees = Vector3(90, 0, 0)
			cone.position = Vector3(sx, 0.95 + sy * 0.92, 0.42)
			cone.material_override = _mk(Color(0.1, 0.1, 0.12), 0.4, Color.BLACK, 0.0, 0.7)
			add_child(cone)

	# the decks (play tracks, crossfade, go on air)
	var dk := Node3D.new(); dk.set_script(load("res://scripts/dj_decks.gd")); dk.name = "Decks"; add_child(dk)
	# the DJ stream plays from the top of each stack (dj.gd finds these markers)
	for sx in [-2.6, 2.6]:
		var mk := Marker3D.new(); mk.position = Vector3(sx, 2.8, 0.3); mk.add_to_group("dj_speaker"); add_child(mk)

	# the show: LED wall, arch truss, moving heads, lasers + the engine that drives them from the music
	var show := Node3D.new(); show.set_script(load("res://scripts/stage_show.gd")); show.name = "Show"; add_child(show)

func _process(delta: float) -> void:
	_t += delta
	var beat := 0.5 + 0.5 * sin(_t * TAU * 2.0)   # ~120 bpm pulse when nothing's playing…
	if DJ.music_playing(): beat = clamp(DJ.kick * 0.85 + DJ.level * 0.4, 0.0, 1.2)   # …the real music's kick when it is
	if _emat:
		_emat.emission_energy_multiplier = 1.5 + beat * 4.0

## Stairs up onto the stage at the front-left (so the DJ can actually get to the decks).
## Visible treads + one invisible wedge ramp you walk up, same trick as the dais.
func _build_stairs() -> void:
	var steps := 3
	var x := -2.0
	for i in steps:
		var t := MeshInstance3D.new(); var tb := BoxMesh.new()
		var h := 0.6 * (i + 1) / steps
		tb.size = Vector3(1.0, h, 0.32)
		t.mesh = tb; t.position = Vector3(x, h * 0.5, 1.5 + 0.32 * (steps - i) - 0.16)
		t.material_override = _mk(Color(0.1, 0.1, 0.12), 0.5, Color.BLACK, 0.0, 0.5)
		t.set_meta("solid", true)               # covered by the ramp below, no box per tread
		add_child(t)
	var wedge := ConvexPolygonShape3D.new()
	var z0 := 1.5; var z1 := 1.5 + 0.32 * steps + 0.05
	wedge.points = PackedVector3Array([
		Vector3(x - 0.5, 0, z1), Vector3(x + 0.5, 0, z1),
		Vector3(x - 0.5, 0, z0), Vector3(x + 0.5, 0, z0),
		Vector3(x - 0.5, 0.6, z0), Vector3(x + 0.5, 0.6, z0)])
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new(); cs.shape = wedge
	sb.add_child(cs); add_child(sb)

func _static(vis: Node3D, mesh: Mesh, at: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new(); cs.shape = mesh.create_trimesh_shape()
	sb.add_child(cs); sb.position = at
	add_child(sb)

func _mk(base: Color, rough := 0.5, emit := Color.BLACK, emit_e := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = base; m.roughness = rough; m.metallic = metal
	if emit_e > 0.0:
		m.emission_enabled = true; m.emission = emit; m.emission_energy_multiplier = emit_e
	return m
