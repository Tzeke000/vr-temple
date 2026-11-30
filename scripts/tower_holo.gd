extends Node3D
## LUMEN TOWER's HOLOGRAPHIC 3D BILLBOARDS (tower2-1105, Zeke 11-05: "a couple of holographic 3D billboards on the tower,
## anamorphic-style"). Real anamorphic billboards (Shinjuku's 3D cat, Seoul's COEX "Wave") are a flat L-shaped LED wall wrapped
## round a corner, the picture pre-distorted for ONE sweet spot — from anywhere else it falls apart. In a game the camera moves,
## so this does the effect for real: (city1-1107) a HOLOGRAM VOLUME standing off the facade (holo_board.gd's SPECIAL box — no
## physical screen any more: Zeke 11-06 "all billboards = holograms") with an actual 3D object INSIDE it, drawn as a hologram (additive, a fresnel rim, scan lines,
## a flicker), breaking out past the frame — it reads as a 3D ad from every angle.
## Content (the lore): the company's AUDIO gear (a line-array speaker), its VISION gear (a cinema camera), the CONCERTS on its
## roof (a pulsing "LIVE ON THE ROOF — TZEKE000" ring). Each board cycles through its three every CYCLE_S with a crossfade.
## Cost: ≤ 8 small meshes + 2 labels per board, unshaded, no shadows, drawn ≤ VIS m.
const W := 18.0                      ## the hologram volume (m) — (city1-1107) bigger than the city's (was a 16 × 9 LED box)
const H := 10.5
const D := 5.0                       ## how deep the volume is (its back is D behind its front face, the front at local z = 0)
const CYCLE_S := 9.0
const VIS := 650.0
const HoloBoard := preload("res://scripts/holo_board.gd")
const HoloFx := preload("res://scripts/holo_fx.gd")
const RING2 := 4.05 / 2.75            ## (deployfix-1106) the outer ring = the inner one × this (mean radii 4.05 / 2.75)
var kind := 0
var shows: Array = []                ## [Node3D] one per content, crossfaded
var caption: Label3D
var _t := 0.0
var _mat: ShaderMaterial
var _company := ""

func setup(k: int, tower: Node3D) -> void:
	kind = k; _company = tower.COMPANY_NAME
	name = "Holo%d" % k
	_mat = _holo_mat()
	# (city1-1107, Zeke 11-06 22:5x "ALL billboards = HOLOGRAMS, no physical ones — incl. on Aurelion; Aurelion gets SPECIAL
	# ones") the physical LED box (a gridded back wall, sides, a frame) is GONE: the board is THE hologram template's SPECIAL
	# volume (holo_board.gd — gold double frame, scan lines, the sweep; see-through, no collider) with the 3D show floating
	# inside it, projected from a slim emitter LEDGE under it that runs back to the facade (the only solid part: you can land
	# on it, a web sticks). Same place, same turn as before (the boards stand proud of the face: stage_tower.gd).
	var vol := HoloBoard.make(self, Vector3(0, 0, -D * 0.5), Vector3(W, H, D), HoloBoard.SPECIAL, HoloBoard.slot(""), Basis(), VIS, true)
	vol.name = "HoloVolume"
	var sb := StaticBody3D.new(); sb.name = "HoloEmitter"; add_child(sb)
	var parts := []; var glow := []
	var lb := BoxMesh.new(); lb.size = Vector3(W * 0.9, 0.5, D + 0.8); parts.append([lb, Transform3D(Basis(), Vector3(0, -H * 0.5 - 0.35, -D * 0.5 - 0.4))])
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = lb.size; cs.shape = bs; cs.position = Vector3(0, -H * 0.5 - 0.35, -D * 0.5 - 0.4); sb.add_child(cs)
	var lens := BoxMesh.new(); lens.size = Vector3(W * 0.86, 0.08, D * 0.9); glow.append([lens, Transform3D(Basis(), Vector3(0, -H * 0.5 - 0.06, -D * 0.5))])
	_merged(parts, _std(Color(0.06, 0.06, 0.08), false)).name = "Emitter"
	_merged(glow, _std(Color(1.0, 0.8, 0.4), true)).name = "EmitterLens"
	# the three shows
	shows = [_speaker(), _camera(), _live()]
	for i in shows.size(): (shows[i] as Node3D).name = "Hologram%d" % i
	for i in shows.size(): (shows[i] as Node3D).visible = i == 0
	caption = Label3D.new(); caption.font_size = 120; caption.pixel_size = 0.03; caption.outline_size = 10; TextBoard.board(caption)
	caption.position = Vector3(0, -H * 0.5 - 1.9, 0.4); caption.visibility_range_end = VIS; caption.modulate = Color(1.0, 0.85, 0.5)
	add_child(caption)
	_caption(0)

func _std(c: Color, glow: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c
	if glow: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = 2.5; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else: m.roughness = 0.4; m.metallic = 0.6
	return m

## (holo2-1107) the 3-D shows use THE hologram shader (holo_fx.gd: additive, fresnel rim, OBJECT-space scan lines, a rare
## ≤ 2 cm glitch with an RGB split only while it glitches) — their own material (tint + fade change per frame per board)
func _holo_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = HoloFx.shader(true)
	m.set_shader_parameter("seed", float(kind) * 0.37 + 0.11)
	m.set_shader_parameter("scan_density", 3.0)            # ~3 lines a metre on 5–9 m shows (was 18 rad/m ≈ 2.9 a metre)
	m.set_shader_parameter("rim_gain", 1.6); m.set_shader_parameter("body", 0.18)
	m.render_priority = 2
	return m

## (deployfix-1106) [[mesh, xform]] → ONE MeshInstance3D (one draw) under `parent` (self)
func _merged(parts: Array, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts: st.append_from(p[0], 0, p[1])
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS
	(parent if parent else self).add_child(mi); Solid.decor(mi)
	return mi

## (deployfix-1106) `xforms.size()` copies of `mesh` as ONE MultiMesh (one draw) under `parent` — each copy still moves alone
func _multi(mesh: Mesh, xforms: Array, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh; mm.instance_count = xforms.size()
	for i in xforms.size(): mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mmi.visibility_range_end = VIS
	parent.add_child(mmi); Solid.decor(mmi)
	return mmi

func _mesh(at: Vector3, sz: Vector3, m: Material, parent: Node3D = null, mesh: Mesh = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if mesh == null:
		var bm := BoxMesh.new(); bm.size = sz; mesh = bm
	mi.mesh = mesh; mi.position = at; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS
	(parent if parent else self).add_child(mi)
	if parent == null and m != _mat: Solid.box(mi)        # the LED box's shell + frame are solid (holes: you can land on its top)
	else: Solid.decor(mi)
	return mi

## a line-array speaker cabinet hanging in the box, its woofer cones pumping, rotating slowly — breaking out 2 m past the frame
func _speaker() -> Node3D:
	var g := Node3D.new(); g.position = Vector3(0, 0, -D * 0.35); add_child(g)
	# (deployfix-1106) the 4 cabinets = one merged mesh, the 8 cones = one MultiMesh (pumped per instance): 12 draws → 2
	var cabs := []; _cones.clear()
	for i in 4:
		var y := 2.4 - i * 1.6
		var bm := BoxMesh.new(); bm.size = Vector3(6.5, 1.4, 3.0); cabs.append([bm, Transform3D(Basis(), Vector3(0, y, 0))])
		for s in [-1.0, 1.0]: _cones.append(Vector3(s * 1.8, y, 1.6))
	_merged(cabs, _mat, g)
	var cm := CylinderMesh.new(); cm.top_radius = 0.55; cm.bottom_radius = 0.3; cm.height = 0.3
	_cone_mm = _multi(cm, _cones.map(func(p): return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), p)), g).multimesh
	return g
var _cones: Array = []               ## (deployfix-1106) the cones' centres (speaker-local)
var _cone_mm: MultiMesh
var _ring_mm: MultiMesh

## a cinema camera: body, lens barrel + hood, a top handle — turning to look at you
func _camera() -> Node3D:
	var g := Node3D.new(); g.position = Vector3(0, 0, -D * 0.3); add_child(g)
	# (deployfix-1106) body + lens + hood + handle never move apart: ONE merged mesh (4 draws → 1)
	var body := BoxMesh.new(); body.size = Vector3(4.0, 3.0, 4.5)
	var cm := CylinderMesh.new(); cm.top_radius = 1.2; cm.bottom_radius = 1.0; cm.height = 4.5
	var hm := CylinderMesh.new(); hm.top_radius = 1.7; hm.bottom_radius = 1.25; hm.height = 1.0
	var handle := BoxMesh.new(); handle.size = Vector3(0.4, 1.0, 3.0)
	var rx := Basis(Vector3.RIGHT, PI * 0.5)
	_merged([[body, Transform3D(Basis(), Vector3(0, 0, -0.5))], [cm, Transform3D(rx, Vector3(0, 0, 3.6))],
		[hm, Transform3D(rx, Vector3(0, 0, 6.2))], [handle, Transform3D(Basis(), Vector3(0, 2.0, -0.5))]], _mat, g)
	return g

## the roof concert: two rings pulsing out of the box round "LIVE ON THE ROOF"
func _live() -> Node3D:
	var g := Node3D.new(); g.position = Vector3(0, 0, -D * 0.4); add_child(g)
	# (deployfix-1106) the two rings = one MultiMesh of the inner torus (the outer one is it × its radius ratio, same 0.3 m
	# tube scaled ×1.42 — a ring 0.43 m thick instead of 0.3 at 4 m+, unreadable from where it is seen): 2 draws → 1
	var tm := TorusMesh.new(); tm.inner_radius = 2.6; tm.outer_radius = 2.9
	_ring_mm = _multi(tm, [Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3.ONE * RING2), Vector3.ZERO)], g).multimesh
	var l := Label3D.new(); l.text = "LIVE\nON THE ROOF"; l.font_size = 140; l.pixel_size = 0.018; l.modulate = Color(1.0, 0.45, 0.9); TextBoard.board(l)
	l.outline_size = 0; l.position = Vector3(0, 0, 1.0); l.visibility_range_end = VIS; g.add_child(l)
	return g

func _caption(i: int) -> void:
	caption.text = ["%s SOUND — HEAR EVERYTHING" % _company, "%s VISION — SEE EVERYTHING" % _company, "TZEKE000 · LIVE ON THE %s ROOF" % _company][i]

var _show := 0
func _process(dt: float) -> void:
	_t += dt
	var i := int(_t / CYCLE_S) % shows.size()
	if i != _show:
		(shows[_show] as Node3D).visible = false; _show = i; (shows[i] as Node3D).visible = true; _caption(i)
	var u := fmod(_t, CYCLE_S) / CYCLE_S
	_mat.set_shader_parameter("fade", clampf(minf(u, 1.0 - u) * 8.0, 0.0, 1.0))
	var g: Node3D = shows[i]
	match i:
		0:
			g.rotation.y = sin(_t * 0.4) * 0.6
			var k := 1.0 + 0.12 * maxf(0.0, sin(_t * TAU * 2.0))
			for c in _cones.size(): _cone_mm.set_instance_transform(c, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3.ONE * k), _cones[c]))
		1: g.rotation.y = sin(_t * 0.5) * 0.7; g.rotation.x = sin(_t * 0.3) * 0.15
		2:
			for r in 2: _ring_mm.set_instance_transform(r, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3.ONE * (RING2 if r == 1 else 1.0)
				* (1.0 + 0.25 * fmod(_t * 0.8 + float(r) * 0.5, 1.0))), Vector3.ZERO))
	_mat.set_shader_parameter("tint", Vector3(0.3, 0.9, 1.0) if i != 2 else Vector3(1.0, 0.35, 0.85))

func describe() -> Dictionary:
	return {"kind": kind, "show": _show, "caption": caption.text if caption else "", "shows": shows.size(), "at": [global_position.x, global_position.y, global_position.z]}
