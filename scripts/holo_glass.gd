extends Node3D
## THE LOOKING-GLASS HOLOGRAM — Aurelion's high-end emblem (holo2-1107, Zeke 11-07 13:3x: "floating neon text + ring glyphs
## in the air, no box"). Style reference only (Sketchfab "Looking Glass Hologram 1", skyeshark, CC-BY): every mesh and the
## shader here are our own.
##   · the TITLE: real 3-D letters (TextMesh, a little depth so the fresnel rim lights their sides) floating in the air,
##     a slow ≤ 4 cm bob — no panel, no frame, no box behind them
##   · the SUB line under it, smaller
##   · RING GLYPHS behind the words: three thin dashed rings with tick marks (our own annulus mesh, one MultiMesh = 1 draw),
##     each tilted and turning at its own slow speed (≤ 9 °/s: calm in VR), the inner one counter-rotating
##   · the hologram look = holo_fx.gd (additive, fresnel rim, OBJECT-space scan lines, a rare small glitch)
## Cost: 3 draws (title, sub, rings), unshaded, no shadows, drawn ≤ vis_m; the rings stop turning past ANIM_M / off screen.
const HoloFx := preload("res://scripts/holo_fx.gd")
const RINGS := 3
const ANIM_M := 400.0                ## past this the rings hold still (a turning ring 400 m off is a fraction of a pixel/s)
var title := "AURELION"
var sub := ""
var width_m := 12.0                  ## the title's width (m); everything else scales from it
var tint := Color(0.55, 0.96, 1.0)
var ring_tint := Color(1.0, 0.78, 0.35)
var vis_m := 600.0
var seed := 0.0
var rings_mm: MultiMesh
var title_mi: MeshInstance3D
var sub_mi: MeshInstance3D
var _t := 0.0
var _speeds := [0.10, -0.16, 0.07]   ## rad/s (≤ 0.16 = 9 °/s)
var _tilts := [Vector3(0.35, 0, 0.12), Vector3(-0.2, 0.3, 0), Vector3(0.1, -0.25, -0.3)]
var _radii := [0.62, 0.50, 0.74]     ## × width_m

func setup(cfg: Dictionary) -> Node3D:
	title = str(cfg.get("title", title)); sub = str(cfg.get("sub", sub))
	width_m = float(cfg.get("width_m", width_m)); vis_m = float(cfg.get("vis_m", vis_m))
	if cfg.has("tint"): tint = Color(str(cfg.tint))
	if cfg.has("ring_tint"): ring_tint = Color(str(cfg.ring_tint))
	seed = float(absi(hash(str(cfg.get("id", title))) % 1000)) / 1000.0
	name = "HoloGlass_" + str(cfg.get("id", title))
	return self

func _ready() -> void:
	# the title: 3-D letters sized so the word is width_m wide (TextMesh ≈ 0.62 em a capital at the default font)
	var fs := 64
	var px := width_m / maxf(1.0, float(title.length()) * fs * 0.66)
	title_mi = _text(title, fs, px, px * fs * 0.18, HoloFx.material(tint, true, seed, 22.0 / maxf(px * fs, 0.1), 2.2, 0.55))   # ~22 scan lines a letter
	title_mi.name = "Title"
	if sub != "":
		var spx := minf(px * 0.32, width_m * 0.92 / maxf(1.0, float(sub.length()) * fs * 0.62))
		sub_mi = _text(sub, fs, spx, spx * fs * 0.08, HoloFx.material(tint.lerp(Color.WHITE, 0.35), true, seed + 0.31, 10.0 / maxf(spx * fs, 0.05), 1.4, 0.5))
		sub_mi.name = "Sub"; sub_mi.position.y = -px * fs * 0.78
	# the ring glyphs: one dashed annulus mesh, 3 instances (radius by scale)
	rings_mm = MultiMesh.new(); rings_mm.transform_format = MultiMesh.TRANSFORM_3D; rings_mm.mesh = ring_mesh(); rings_mm.instance_count = RINGS
	var mmi := MultiMeshInstance3D.new(); mmi.name = "Rings"; mmi.multimesh = rings_mm
	mmi.material_override = HoloFx.material(ring_tint, true, seed + 0.67, 40.0 / width_m, 1.2, 0.6)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _vis(mmi)
	mmi.position = Vector3(0, -px * fs * 0.2, -width_m * 0.04)
	add_child(mmi); Solid.decor(mmi)
	_spin(0.0)

func _text(s: String, fs: int, px: float, depth: float, m: Material) -> MeshInstance3D:
	var tm := TextMesh.new(); tm.text = s; tm.font_size = fs; tm.pixel_size = px; tm.depth = depth
	tm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; tm.curve_step = 1.0
	var mi := MeshInstance3D.new(); mi.mesh = tm; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _vis(mi)
	add_child(mi); Solid.decor(mi)
	return mi

func _vis(g: GeometryInstance3D) -> void:
	g.visibility_range_end = vis_m; g.visibility_range_end_margin = vis_m * 0.08
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

func _spin(t: float) -> void:
	for i in RINGS:
		var b := Basis.from_euler(_tilts[i]) * Basis(Vector3.FORWARD, t * float(_speeds[i]))
		rings_mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * width_m * float(_radii[i])), Vector3.ZERO))

func _process(dt: float) -> void:
	_t += dt
	if title_mi: title_mi.position.y = sin(_t * 0.7 + seed * 6.0) * minf(0.04, width_m * 0.004)   # ≤ 4 cm bob
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam and cam.global_position.distance_to(global_position) > ANIM_M: return
	_spin(_t)

static var _ring: ArrayMesh
## a UNIT dashed ring in the XY plane (radius 1, ~1.2 % thick): 48 dashes with gaps, a tick every 4th dash pointing in,
## and a broken inner arc — the "glyph ring" read. Our own geometry.
static func ring_mesh() -> ArrayMesh:
	if _ring != null: return _ring
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dashes := 48
	for k in dashes:
		var a0 := TAU * float(k) / dashes; var a1 := a0 + TAU / dashes * 0.68
		_arc(st, a0, a1, 0.985, 1.0, 3)
		if k % 4 == 0: _arc(st, a0, a0 + TAU / dashes * 0.12, 0.93, 0.985, 1)       # the ticks
		if k % 12 < 7: _arc(st, a0, a0 + TAU / dashes, 0.90, 0.905, 2)              # the broken inner arc
	st.generate_normals()
	_ring = st.commit()
	return _ring

static func _arc(st: SurfaceTool, a0: float, a1: float, r0: float, r1: float, seg: int) -> void:
	for s in seg:
		var u0 := lerpf(a0, a1, float(s) / seg); var u1 := lerpf(a0, a1, float(s + 1) / seg)
		var p := [Vector3(cos(u0) * r0, sin(u0) * r0, 0), Vector3(cos(u0) * r1, sin(u0) * r1, 0),
			Vector3(cos(u1) * r1, sin(u1) * r1, 0), Vector3(cos(u1) * r0, sin(u1) * r0, 0)]
		for i in [0, 1, 2, 0, 2, 3]: st.set_normal(Vector3.BACK); st.add_vertex(p[i])

## (aurfix-1114) the emblem's whole drawn volume in its own frame — title, sub line and the three tilted rings (a ring turns
## about its own normal, so its box never changes) — PURE, for the structure-overlap guard (unit/structure_overlap_unit.gd):
## the 11-14 bug was this emblem's rings hanging half inside Aurelion's new 24 m hall roof, and no test knew how big it was.
func local_bounds() -> AABB:
	var fs := 64
	var px := width_m / maxf(1.0, float(title.length()) * fs * 0.66)
	var ab := AABB(Vector3(-width_m * 0.5, -px * fs * 0.2, -px * fs * 0.18), Vector3(width_m, px * fs * 0.95, px * fs * 0.36))
	if sub != "": ab = ab.merge(AABB(Vector3(-width_m * 0.46, -px * fs * 1.1, -0.1), Vector3(width_m * 0.92, px * fs * 0.4, 0.2)))
	var rc := Vector3(0, -px * fs * 0.2, -width_m * 0.04)
	for i in RINGS:
		var n: Vector3 = Basis.from_euler(_tilts[i]) * Vector3.BACK
		var r: float = width_m * float(_radii[i])
		var e := Vector3(r * sqrt(maxf(0.0, 1.0 - n.x * n.x)), r * sqrt(maxf(0.0, 1.0 - n.y * n.y)), r * sqrt(maxf(0.0, 1.0 - n.z * n.z)))
		ab = ab.merge(AABB(rc - e, e * 2.0))
	return ab

func describe() -> Dictionary:
	return {"title": title, "sub": sub, "rings": rings_mm.instance_count if rings_mm else 0, "at": [global_position.x, global_position.y, global_position.z]}
