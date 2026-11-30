extends Node3D
## WORKING REAR-VIEW MIRRORS on the vehicles that HAVE mirrors (mirrors9b-1124, list DK-9B mirrors — Zeke 11-24 Discord: "vehicles that
## have mirrors get working mirrors; sport bikes have no mirrors; low quality is fine; it must be a GRAPHICS SETTING (off/low/medium)").
## Which bikes: Moto.MODELS[kind].mirrors — the Cyber Bike (street, its own-built bars carry two oval mirrors) and the moped. The Ionstorm
## (cruiser) and the Neon Shadow Rider (sport) models have bars + levers but NO mirror heads (close-ups 11-24:
## scratch_mirrors9b/no_mirrors_cruiser_sport.jpg), so they get nothing; the kart is primitives without mirrors and the city cars/sedan
## have no driver (scenery / liftable props).
##
## WHO SEES A REFLECTION (Zeke-approved plan): ONLY the bike's own rider, on their own machine (Moto.mine). A parked bike, a bike a
## remote player rides, and Settings ▸ Graphics ▸ Vehicle mirrors = Off all show the SAME glass with a plain bright, glossy metal
## material (it reflects the sky/probes like any shiny surface) and own NO SubViewport — the viewport is created when the local rider
## gets on with the setting on, and FREED when they get off (unit/moto_mirrors_unit G1–G5).
##
## HOW (vrgame-performance §5.1 "mirrors/SubViewports": render only when needed, low res, reduced cull mask; mirror.gd's planar method):
##  · Both glasses of a bike lie in ONE plane (measured off the exported GLBs — the flat rear faces of the mirror heads, normal +Z = toward
##    the rider), so ONE camera at the rider's eye REFLECTED across that plane sees what both mirrors show; its off-axis frustum is the
##    rectangle spanning both glasses, its near plane IS the glass (nothing behind the mirror leaks in). ONE SubViewport per bike, MONO
##    (both eyes sample the same image: at 9 × 4 cm the reflection's missing disparity is the "low quality is fine" trade).
##  · The glass is a real ellipse mesh on the mirror head's flat face (1.5 mm proud of it), its UVs = where it sits in that span, so the
##    two ovals sample their own part of the one image (mirrored left↔right, like mirror.gd's glass).
##  · Low: ~0.4 of the headset's pixel density, rendered every OTHER frame, 35 m deep. Medium: ~0.8, every frame, 70 m. No omni/spot
##    shadow atlas, no first-person body, the main camera's zones (nothing underground on a street). MSAA = the main view's (pipelines). The rider's own avatar (VIS_SELF) IS in it — you see your arms.
##  · It doesn't render a frame in which neither glass is in the rider's view (looking back over a shoulder).
## ADJUSTED, like a real mirror (mirfix-1125): the heads sit at bar height, 0.35–0.6 m UNDER the seated eye, so glass reflecting as
## the heads' vertical faces sends every ray steeply DOWN into the bike's own dash and the road a metre behind it — 9B's "plain dark glass"
## (Iris's stills 11-24). A rider tilts the glass in its housing until the road behind is in the middle. So the reflecting plane is the
## glass plane PITCHED about the line through both glass centres by `aim_pitch`, chosen once from the bike's nominal seated eye
## (Moto.head_point) so that eye's centre ray leaves the glass HORIZONTAL, rearward. Pitch only (both centres lie on that line) ⇒ still ONE
## camera for both glasses; each glass's own outward angle (eye → glass) shows the road behind ITS side. The drawn glass stays on the
## head (the housing doesn't move — the glass inside it is what you adjust); the shader maps each glass fragment through the reflection
## (bike frame, matrix of the frame that rendered) so the picture is exact per fragment and per eye. Guard: harness mirrorlook.sh L1–L3
## (rendered: red pillar behind-left IN the left glass, blue behind-right in the right).
## Physically right (Zeke: "what you see is what it is"): guard G7 projects a world point through the mirror camera and checks it lands
## on the glass exactly where the eye→reflected-point ray crosses the plane (the law of reflection), not just "something renders".

const VIS_SELF := 2                 ## my own avatar: hidden from my eyes, shown in mirrors (mirror.gd)
const VIS_FIRST_PERSON := 8
const VIS_UNDER := 1 << 12          ## far_layer.gd VIS_UNDER: tunnels — never from a street
const COVER_LAYER := 1 << 19        ## client_load.gd: the loading cover's meshes
## render layer 18: the bike-mirror GLASS itself. Every other camera sees it (eyes, third person, scopes, temple mirrors); only the
## bike-mirror camera doesn't — the glass lies ON that camera's near plane and samples that camera's own image (drawing it into its
## own render target would be a read-while-write feedback loop). Unit M10.
const VIS_GLASS := 1 << 17
const LEVELS := ["off", "low", "medium"]
## per level: px per metre of glass span (≈ headset 20 px/deg at a 0.6 m eye distance = 1900 px/m), render every Nth frame, far plane (m)
const Q := {"low": {"ppm": 760.0, "every": 2, "far": 35.0}, "medium": {"ppm": 1520.0, "every": 1, "far": 70.0}}
const MAX_W := 1024
const GLASS_LIFT := 0.0015          ## m: the glass sits this far proud of the mirror head's flat face (no z-fight, still on it)
const SEGS := 24

var bike: Node3D                    ## the Moto (reads .mine, .rider)
var spec: Dictionary                ## Moto.MODELS[kind].mirrors: {"c": [[x,y,z]…] glass centres (model frame), "half": [hx, hy]}
var level := "low"
var _glass: MeshInstance3D
var _plain: StandardMaterial3D
var _mat: ShaderMaterial
var _vp: SubViewport                ## only while the LOCAL rider rides with the setting on
var _cam: Camera3D
var _frame := 0
var rect := {}                      ## the span rectangle in the model frame: {"cx","cy","z","w","h"}
var renders := 0                    ## (tests) frames a render was requested
var aim_pitch := 0.0                ## rad: the adjusted glass's tilt (top back, normal up toward the eye) — see the header
var eye_local := Vector3.ZERO       ## the nominal seated eye in this node's frame (= Moto.dims frame) the pitch was set for
var _due := false                   ## a render was requested for this frame: pose the camera + the glass mapping in frame_pre_draw
var dbg := {}                       ## (tests, mirxr-1125) one-factor overrides in _pose: "msaa" / "cull" / "persp" (xr_probe motolook steps)
var last_eye := Vector3.ZERO        ## (tests) the eye the camera was reflected from

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque;
uniform sampler2D view : source_color, filter_linear, repeat_disable;
uniform mat4 glass_to_clip;   // bike-frame glass point → reflected → the mirror camera's clip space (the frame that rendered)
varying vec4 clip;
void vertex() {
	clip = glass_to_clip * vec4(VERTEX, 1.0);
}
void fragment() {
	vec2 ndc = clip.xy / clip.w;
	ALBEDO = texture(view, vec2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5)).rgb * 0.92;   // a real mirror loses a few %
}
"""

func setup(b: Node3D, s: Dictionary) -> void:
	bike = b; spec = s; name = "Mirrors"

func _ready() -> void:
	var cs: Array = spec.c; var hf: Array = spec.half
	var hx := float(hf[0]); var hy := float(hf[1])
	var xs := []; var ys := []
	for c in cs: xs.append(float(c[0])); ys.append(float(c[1]))
	var x0: float = xs.min() - hx; var x1: float = xs.max() + hx
	var y0: float = ys.min() - hy; var y1: float = ys.max() + hy
	var z: float = float(cs[0][2]) + GLASS_LIFT
	rect = {"cx": (x0 + x1) * 0.5, "cy": (y0 + y1) * 0.5, "z": z, "w": x1 - x0, "h": y1 - y0}
	_aim()
	# the glass: one mesh, an ellipse fan per mirror; UV = where the point sits in the span image (u flipped: a mirror)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in cs:
		var o := Vector3(float(c[0]), float(c[1]), z)
		for i in SEGS:
			var a0 := TAU * i / SEGS; var a1 := TAU * (i + 1) / SEGS
			# CLOCKWISE seen from the rider (+Z) = Godot's FRONT face. (mirfix-1125: 9B wound it counter-clockwise ⇒ every glass triangle
			# was back-face culled from the rider's eye — the "plain dark glass" in Iris's stills was the bare head; guard mirrorlook L1/L2)
			for p: Vector3 in [o, o + Vector3(cos(a1) * hx, sin(a1) * hy, 0), o + Vector3(cos(a0) * hx, sin(a0) * hy, 0)]:
				st.set_normal(Vector3(0, 0, 1)); st.set_uv(Vector2((x1 - p.x) / (x1 - x0), (y1 - p.y) / (y1 - y0))); st.add_vertex(p)
	_glass = MeshInstance3D.new(); _glass.name = "Glass"; _glass.mesh = st.commit()
	_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glass.layers = VIS_GLASS
	add_child(_glass)
	# a real mirror reflects ~90 %: a bright metal that shows the sky / probes (mirfix-1125: 9B's albedo 0.06 never drew — the glass was
	# back-face culled — and once drawn it was a pitch-black hole on every parked bike; vrgame-graphics-lookdev "no pure black")
	_plain = StandardMaterial3D.new(); _plain.albedo_color = Color(0.62, 0.64, 0.67); _plain.metallic = 1.0; _plain.roughness = 0.1
	_glass.material_override = _plain
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SHADER; _mat.shader = sh
	var sm = get_node_or_null("/root/Settings")
	if sm != null:
		level = _norm(sm.get_value("graphics", "vehicle_mirrors"))
		sm.changed.connect(func(sec, key, v): if sec == "graphics" and key == "vehicle_mirrors": level = _norm(v))
	RenderingServer.frame_pre_draw.connect(_pre_draw)

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_pre_draw): RenderingServer.frame_pre_draw.disconnect(_pre_draw)

## the adjustment: pitch the reflecting plane so the nominal eye's ray off the span centre leaves horizontal (+Z = rearward). In the
## YZ plane: incoming d (eye → glass), wanted out = +Z ⇒ normal ∝ out − d. Both glass centres are on the pitch axis, so one plane.
func _aim() -> void:
	var dm = bike.get("dims") if bike != null else null
	if dm is Dictionary and dm.has("seat_y"):
		eye_local = Vector3(0, float(dm.seat_y) + 0.72, float(dm.get("seat_z", 0.0)) - 0.12)   # = Moto.head_point (model frame)
	else:
		eye_local = Vector3(0, float(rect.cy), float(rect.z) + 0.6)                          # no seat known: straight on, no tilt
	var d := Vector3(0, float(rect.cy) - eye_local.y, float(rect.z) - eye_local.z)
	if d.length() < 0.05 or d.z >= 0.0: aim_pitch = 0.0; return
	var nrm := (Vector3(0, 0, 1) - d.normalized()).normalized()
	aim_pitch = atan2(nrm.y, nrm.z)

static func _norm(v) -> String:
	var s := str(v).to_lower()
	return s if s in LEVELS else "low"

## does THIS machine draw a reflection? only its own rider, with the setting on
func wants_view() -> bool:
	return level != "off" and bike != null and bool(bike.get("mine")) and int(bike.get("rider")) != 0 and is_inside_tree()

func viewport() -> SubViewport: return _vp

func _process(_d: float) -> void:
	if wants_view():
		if _vp == null: _make_vp()
		_size_vp()
	elif _vp != null:
		_free_vp()
	if _vp == null:
		_show(_plain)
		return
	_frame += 1
	var q: Dictionary = Q[level]
	var viewer := get_viewport().get_camera_3d()
	var go := viewer != null and _frame % int(q.every) == 0 and _eye_side(viewer.global_position) > 0.02 and _in_view(viewer)
	if go:
		_pose()
		_due = true                                  # re-posed in frame_pre_draw (after the rig's last move this frame)
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		renders += 1
	_show(_mat)

## (only on a change: a parked bike costs one bool check a frame, no RenderingServer call)
func _show(m: Material) -> void:
	if _glass.material_override != m: _glass.material_override = m

func _make_vp() -> void:
	_vp = SubViewport.new(); _vp.name = "MirrorView"
	_vp.handle_input_locally = false; _vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_vp.msaa_3d = get_tree().root.msaa_3d     # (re-read every render) see _pose: the MAIN view's MSAA, rifle_hold.scope_msaa's lesson
	_vp.positional_shadow_atlas_size = 0          # no omni/spot shadow maps in the reflection
	_vp.use_occlusion_culling = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	_cam = Camera3D.new(); _cam.current = true; _cam.projection = Camera3D.PROJECTION_FRUSTUM
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.cull_mask = 0xFFFFF & ~VIS_FIRST_PERSON & ~VIS_UNDER & ~COVER_LAYER & ~VIS_GLASS
	_vp.add_child(_cam)
	_mat.set_shader_parameter("view", _vp.get_texture())

func _free_vp() -> void:
	_vp.queue_free(); _vp = null; _cam = null
	_show(_plain)

func _size_vp() -> void:
	var q: Dictionary = Q[level]
	var w := mini(MAX_W, int(round(float(rect.w) * float(q.ppm))))
	var h := maxi(8, int(round(w * float(rect.h) / float(rect.w))))
	if _vp.size != Vector2i(w, h): _vp.size = Vector2i(w, h)
	_cam.far = float(q.far)

## the glass plane in the world: [point (span centre), normal (toward the rider), right, up]
func plane() -> Array:
	var g := global_transform
	return [g * Vector3(float(rect.cx), float(rect.cy), float(rect.z)), g.basis.z.normalized(), g.basis.x.normalized(), g.basis.y.normalized()]

func _eye_side(c: Vector3) -> float:
	var pl := plane()
	return (c - (pl[0] as Vector3)).dot(pl[1])

## the ADJUSTED reflecting plane in the world: the glass plane pitched by aim_pitch about the line through the glass centres
func aim_plane() -> Array:
	var pl := plane(); var mx: Vector3 = pl[2]
	var n: Vector3 = (pl[1] as Vector3).rotated(mx, -aim_pitch)
	var my: Vector3 = (pl[3] as Vector3).rotated(mx, -aim_pitch)
	return [pl[0], n, mx, my]

## the reflection across the adjusted plane (an affine map: world → its mirror image)
func reflection() -> Transform3D:
	var ap := aim_plane(); var p0: Vector3 = ap[0]; var n: Vector3 = ap[1]
	var b := Basis(Vector3(1, 0, 0) - 2.0 * n.x * n, Vector3(0, 1, 0) - 2.0 * n.y * n, Vector3(0, 0, 1) - 2.0 * n.z * n)
	return Transform3D(b, 2.0 * p0.dot(n) * n)

## the reflected camera for an eye at c (mirror.gd reflect_camera, on the ADJUSTED plane): behind the glass, looking back out through it.
## Its window = the glass span's corners seen from c, reflected, on the near plane ("offset"/"size" for set_frustum at aspect `asp`).
## The camera's near plane is PARALLEL TO THE REAL GLASS, 0.5 mm before it (not to the adjusted plane): the adjusted plane cuts through
## the mirror head, and a near plane square to it left the head's upper housing in front of the camera — two dark ovals over the
## whole picture (mirfix-1125, seen on the viewport image). Parallel to the glass it clips everything on the head's side exactly.
func reflect(c: Vector3, asp := 0.0) -> Dictionary:
	var ap := aim_plane(); var pl := plane()
	var p0: Vector3 = ap[0]; var n: Vector3 = ap[1]
	var gn: Vector3 = pl[1]; var gx: Vector3 = pl[2]; var gy: Vector3 = pl[3]
	var d := (c - p0).dot(n)
	var R := reflection()
	var xf := Transform3D(Basis(-gx, gy, -gn), R * c)
	var inv := xf.affine_inverse(); var g := global_transform
	var near := (p0 - xf.origin).dot(gn) - 0.0005
	var hx := float(rect.w) * 0.5; var hy := float(rect.h) * 0.5
	var qs := []
	for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector3 = g * Vector3(float(rect.cx) + k.x * hx, float(rect.cy) + k.y * hy, float(rect.z))
		qs.append(inv * (R * p))
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for q: Vector3 in qs:
		var w := Vector2(q.x, q.y) * (near / -q.z)
		lo = lo.min(w); hi = hi.max(w)
	var sz := hi - lo
	var h := maxf(sz.y, sz.x / asp) if asp > 0.0 else sz.y
	return {"xf": xf, "offset": (lo + hi) * 0.5, "near": near, "size": h * 1.02, "dist": d}

func _pre_draw() -> void:
	if _due: _due = false; _pose()

func _pose() -> void:
	if _cam == null or not is_inside_tree(): return
	var viewer := get_viewport().get_camera_3d()
	if viewer == null: return
	last_eye = viewer.global_position
	# DRAWS LIKE THE MAIN VIEW (scopefix-1114, measured on the tower for the rifle scope: a SubViewport at MSAA off while the eyes run
	# 2–4× needs its OWN pipeline variant of every material it sees — 12–28 compiles, 19–30 ms frames on the first look; at the main
	# view's MSAA 0–2). At ~430×32 px the MSAA itself is free. Mask = the main camera's (far_layer's street/tunnel zones hold) + my
	# own avatar (mirror-only layer 2), minus my first-person body, the cover and this glass.
	var root_msaa: Viewport.MSAA = dbg.get("msaa", get_tree().root.msaa_3d)
	if _vp.msaa_3d != root_msaa: _vp.msaa_3d = root_msaa
	var cm: int = dbg.get("cull", (viewer.cull_mask | VIS_SELF) & ~VIS_FIRST_PERSON & ~COVER_LAYER & ~VIS_GLASS)
	if _cam.cull_mask != cm: _cam.cull_mask = cm
	var vsz := Vector2(_vp.size)
	var r := reflect(last_eye, vsz.x / vsz.y if vsz.y > 0 else 0.0)
	if float(r.dist) < 0.02 or float(r.near) < 0.02: return
	_cam.global_transform = r.xf
	if dbg.get("persp", false): _cam.global_transform = Transform3D(r.xf.basis, r.xf.origin); _cam.set_perspective(60.0, 0.05, 35.0)
	else: _cam.set_frustum(float(r.size), r.offset, r.near, float(Q.get(level, Q.low).far))
	# the glass mapping for THIS image, in the bike frame (glass vertex → world → reflected → camera clip): exact per fragment and per
	# eye, and it rides with the bike between Low's every-other-frame renders (a world-space matrix would slide the picture at speed)
	var m := _cam.get_camera_projection() * Projection(_cam.global_transform.affine_inverse() * reflection() * global_transform)
	_mat.set_shader_parameter("glass_to_clip", m)

## is the span rectangle in what the viewer can see? (mirror.gd's clip-space test, both eyes in VR)
func _in_view(viewer: Camera3D) -> bool:
	var g := global_transform; var hx := float(rect.w) * 0.5; var hy := float(rect.h) * 0.5
	var pts := []
	for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var w: Vector3 = g * Vector3(float(rect.cx) + k.x * hx, float(rect.cy) + k.y * hy, float(rect.z))
		pts.append(Vector4(w.x, w.y, w.z, 1.0))
	var xi := XRServer.primary_interface
	if viewer is XRCamera3D and xi and xi.is_initialized() and xi.get_view_count() >= 1:
		var org := viewer.get_parent() as Node3D
		var ot: Transform3D = org.global_transform if org else Transform3D()
		var vs := get_viewport().get_visible_rect().size
		var asp: float = vs.x / vs.y if vs.y > 0 else 1.0
		for i in xi.get_view_count():
			if rect_in_clip(pts, xi.get_projection_for_view(i, asp, viewer.near, viewer.far), xi.get_transform_for_view(i, ot)): return true
		return false
	return rect_in_clip(pts, viewer.get_camera_projection(), viewer.global_transform)

## a convex polygon (world Vector4 points) vs one view frustum, in clip space (the same test as mirror.gd rect_in_clip)
static func rect_in_clip(pts: Array, proj: Projection, eye: Transform3D) -> bool:
	var inv := eye.affine_inverse()
	var outs := 0x3F
	for p in pts:
		var vp: Vector3 = inv * Vector3(p.x, p.y, p.z)
		var q: Vector4 = proj * Vector4(vp.x, vp.y, vp.z, 1.0)
		var code := 0
		if q.x < -q.w: code |= 1
		if q.x > q.w: code |= 2
		if q.y < -q.w: code |= 4
		if q.y > q.w: code |= 8
		if q.z < -q.w: code |= 16
		if q.z > q.w: code |= 32
		outs &= code
	return outs == 0
