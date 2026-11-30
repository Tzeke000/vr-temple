extends Node3D
const Acoustics = preload("res://scripts/acoustics.gd")
## An EDM / DJ stage set piece that builds ITSELF when spawned and is fully freed when dismissed
## (queue_free, not just hidden). Lights pulse to a tempo so it feels alive. This is the template
## for "Iris makes things appear" — any set piece is a scene like this you add_child / queue_free.

var _t := 0.0
var _beat_lim := 0.0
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
	_ranges.call_deferred()

## (stage-1105) the stage now stands on Lumen Tower's roof, ~290 m from the temple: nothing of it is drawn past DRAW_M (its
## lights fade out before that) — the temple's 8 ms budget never pays for a show 186 m up across the city
const DRAW_M := 160.0
const SMALL_M := 0.6                 ## (city1-1107) a part shorter than this on every side casts no sun shadow
var small_unshadowed := 0            ## (tests) how many
func _ranges() -> void:
	for g in find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if gi.visibility_range_end <= 0.0 or gi.visibility_range_end > DRAW_M: gi.visibility_range_end = DRAW_M; gi.visibility_range_end_margin = 10.0
	# (city1-1107) the roof vantage (renderbudget lumen_tower_roof, first run 11-07): 1,274 draws, 709 of them the SUN's shadow
	# pass — every knob, fader, cable and deck part on the stage cast a sun shadow into each split. Parts under SMALL_M don't
	# any more (a knob's shadow is a few pixels; the platform, the cabinets, the truss, the wall still cast theirs)
	for g in find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or not gi.is_inside_tree(): continue
		if (gi.global_transform * gi.get_aabb()).get_longest_axis_size() < SMALL_M:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; small_unshadowed += 1
	for l in find_children("*", "Light3D", true, false):
		var li := l as Light3D
		if not li.distance_fade_enabled: li.distance_fade_enabled = true; li.distance_fade_begin = DRAW_M - 40.0; li.distance_fade_length = 30.0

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
	# (round 3: the decks' LOOK is Zeke's Meshy DJ controller, placed by dj_decks.gd on the booth — the old cylinders are gone)

	# speaker stacks — Zeke's Meshy 4×10 cabinets (round 3), 2 wide × 3 high each side, grilles to the crowd (+Z)
	var cab: PackedScene = load("res://props/speaker_cabinet/speaker_cabinet.glb")
	for sx in [-2.6, 2.6]:
		for cx in [-0.31, 0.31]:
			for sy in range(3):
				var c: Node3D = cab.instantiate()
				for col in c.find_children("COL_*", "MeshInstance3D", true, false): col.queue_free()
				c.position = Vector3(sx + cx, 0.6 + sy * 0.6, 0); add_child(c)
				for mi in c.find_children("*", "MeshInstance3D", true, false): Solid.decor(mi)

	# the decks (play tracks, crossfade, go on air)
	var dk := Node3D.new(); dk.set_script(load("res://scripts/dj_decks.gd")); dk.name = "Decks"; add_child(dk)
	# the DJ stream plays from the top of each stack (dj.gd finds these markers)
	for sx in [-2.6, 2.6]:
		var mk := Marker3D.new(); mk.position = Vector3(sx, 2.1, 0.32); mk.add_to_group("dj_speaker"); mk.set_meta("spl_1m", Acoustics.CLASSES.stage_stack); add_child(mk)

	# (stage-1105 S3/S4) the SONG MIXER: Zeke's songs ship with the game, the server holds the two-deck mix, everyone plays it
	var mx := Node3D.new(); mx.set_script(load("res://scripts/stage_mixer.gd")); mx.name = "Mixer"; add_child(mx)
	# the show: LED wall, arch truss, moving heads, lasers + the engine that drives them from the music
	var show := Node3D.new(); show.set_script(load("res://scripts/stage_show.gd")); show.name = "Show"; add_child(show)

func _process(delta: float) -> void:
	_t += delta
	var beat := 0.5 + 0.5 * sin(_t * TAU * 2.0)   # ~120 bpm pulse when nothing's playing…
	if DJ.music_playing(): beat = clamp(DJ.kick * 0.85 + DJ.level * 0.4, 0.0, 1.2)   # …the real music's kick when it is
	_beat_lim = StrobeComfort.limit(StrobeComfort.mode(), _beat_lim, beat, delta); beat = _beat_lim   # (stage-1105 S1) no fast flashing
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
