extends Node3D
const FarLayer := preload("res://scripts/far_layer.gd")
## VRChat-style mirror. A second camera sits at the viewer's reflection behind the glass, looking back
## through the mirror rectangle with an OFF-AXIS frustum whose near plane is exactly the glass (so
## nothing behind the mirror leaks in), renders into a SubViewport, and the glass shows it flipped.
## Modes (button on the frame, per person — like VRChat): Off · Avatars only · Everything.
## Your OWN avatar is drawn on visual layer VIS_SELF: hidden from your eyes, visible in mirrors.
## Quality = Settings ▸ Graphics ▸ Mirror quality. Only renders while someone is in front and close.
## ★ STEREO (Zeke+Vale P0 10-26: "shrinks/zooms with distance, a moving 3-D picture, wrong angle"): ONE camera at the
## head centre fed BOTH eyes ⇒ zero disparity ⇒ the reflection sat ON the glass while parallax said "deep". Now each eye
## gets its own reflected camera (XR eye poses, get_transform_for_view) and the glass shader picks by VIEW_INDEX — the
## V-Sekai godot_planar_reflection method (research rope_magnets_mirror_shapes_2026-10-26 §1). The eye cameras are posed
## in RenderingServer.frame_pre_draw (the pose the eyes render with — no one-frame swim). Quality changes RESOLUTION
## only; the frustum is analytic per eye, so every tier shows the same geometry.

enum Mode { OFF, AVATARS, EVERYTHING }
const MODE_NAMES := ["MIRROR: OFF", "MIRROR: AVATARS", "MIRROR: EVERYTHING"]
const VIS_WORLD := 1
const VIS_SELF := 2           ## my own avatar (mirror-only)
const VIS_AVATARS := 4        ## other people's avatars
const VIS_FIRST_PERSON := 8   ## my head-less first-person body (my eyes only, never mirrors)
const VIS_FAR := FarLayer.VIS_FAR   ## (xrfix-1104) render layer 11: the cities' scenery (far_layer.gd) — eyes yes, mirrors no
## ── MIRROR DIET (xrfix-1104, research vr_render_lod_streaming §2.8: +8 ms Low / +12 ms High on the tower = two extra FULL
## scene passes, not pixels). What the mirror draws now: ≤ FAR_M behind the glass (cull + its sun-shadow splits shrink with
## it), never the far/city layer, no omni/spot shadows (positional atlas 0), MSAA off on Low; and it renders only while the
## viewer is within NEAR_M and some glass is in an eye's real view. Godot has no per-viewport switch for the SUN's shadow:
## the short far plane is what shrinks that pass. Nearby avatars look the same (same layers, same lights, ≤ FAR_M).
const FAR_M := 15.0
const NEAR_M := 10.0
const MSAA := {"low": Viewport.MSAA_DISABLED, "medium": Viewport.MSAA_2X, "high": Viewport.MSAA_2X}
const W := 1.6
const H := 2.1
var mode := Mode.OFF
var _vp: SubViewport               ## left eye (and the flat-screen view)
var _cam: Camera3D
var _vp_r: SubViewport             ## right eye (VR)
var _cam_r: Camera3D
var _active := false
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
uniform sampler2D view_r : source_color, filter_linear;
void fragment() {
	vec2 uv = vec2(1.0 - UV.x, UV.y);
	ALBEDO = (VIEW_INDEX == VIEW_RIGHT) ? texture(view_r, uv).rgb : texture(view, uv).rgb;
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
	# the back of the glass: a solid panel (spec P1: invisible from behind, hands/head/body passed through it)
	var back := MeshInstance3D.new(); var bk := BoxMesh.new(); bk.size = Vector3(W, H, 0.03)
	back.mesh = bk; back.position = Vector3(0, H * 0.5 + 0.2, -0.02); back.material_override = wood
	add_child(back); Solid.box(back)
	var pair := []
	for nm in ["MirrorView", "MirrorViewR"]:
		var vp := SubViewport.new(); vp.name = nm
		vp.handle_input_locally = false; vp.msaa_3d = Viewport.MSAA_2X
		vp.positional_shadow_atlas_size = 0          # (xrfix-1104) no omni/spot shadow maps in the reflection
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(vp)
		var cam := Camera3D.new(); cam.current = true; cam.projection = Camera3D.PROJECTION_FRUSTUM
		cam.keep_aspect = Camera3D.KEEP_HEIGHT; cam.far = FAR_M
		vp.add_child(cam)
		pair.append([vp, cam])
	_vp = pair[0][0]; _cam = pair[0][1]; _vp_r = pair[1][0]; _cam_r = pair[1][1]
	RenderingServer.frame_pre_draw.connect(_pose_cameras)
	_bg_env = Environment.new(); _bg_env.background_mode = Environment.BG_COLOR
	_bg_env.background_color = Color(0.08, 0.07, 0.1); _bg_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_bg_env.ambient_light_color = Color(0.7, 0.68, 0.75); _bg_env.ambient_light_energy = 1.0
	_glass = MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(W, H)
	_glass.mesh = q; _glass.position = Vector3(0, H * 0.5 + 0.2, 0.0)
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SHADER; _mat.shader = sh
	_mat.set_shader_parameter("view", _vp.get_texture())
	_mat.set_shader_parameter("view_r", _vp_r.get_texture())
	_dark = StandardMaterial3D.new(); _dark.albedo_color = Color(0.05, 0.06, 0.08); _dark.metallic = 0.9; _dark.roughness = 0.08
	add_child(_glass); Solid.decor(_glass)
	# VRChat-style panel beside the glass: point + trigger (VR) or look + click (desktop)
	var panel := Node3D.new(); panel.name = "Panel"
	panel.position = Vector3(W * 0.5 + 0.36, 1.25, 0.05); add_child(panel)
	var board := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(0.36, 0.62, 0.03)
	board.mesh = bb; board.material_override = wood; board.position.z = -0.02; panel.add_child(board); Solid.box(board)
	var title := Label3D.new(); title.text = "MIRROR"; title.font_size = 34; title.pixel_size = 0.0016; TextBoard.mounted(title, panel)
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
	# PER PLAYER (spec P1 "mirror quality Low/Medium/High should be per-player" → "client-local render resolution, identical
	# geometry/perspective for all"): the mirror is drawn by each player's own machine and nothing here is networked, so a
	# choice is always yours alone; it is now ALSO your saved setting (the panel writes Settings ▸ Graphics ▸ Mirror quality,
	# the menu's choice reaches a mirror that's already on) instead of a panel-only state that reset every visit.
	Settings.changed.connect(func(sec, key, v):
		if sec == "graphics" and key == "mirror_quality" and str(v) != _quality:
			_quality = str(v); _apply_quality(); set_mode(mode))
	set_mode(Mode.OFF)          # like VRChat: mirrors start off — you turn one on

func _on_panel(which: String) -> void:
	if which == "OFF":
		set_mode(Mode.OFF)
	else:
		_quality = which.to_lower(); _apply_quality(); set_mode(Mode.EVERYTHING)
		if str(Settings.get_value("graphics", "mirror_quality")) != _quality: Settings.set_value("graphics", "mirror_quality", _quality)

func set_mode(m: int) -> void:
	mode = m
	for b in _buttons:
		b.active = (b.label_text == "OFF" and mode == Mode.OFF) or (mode != Mode.OFF and b.label_text.to_lower() == _quality)
	_glass.material_override = _dark if mode == Mode.OFF else _mat
	for cam in [_cam, _cam_r]:
		cam.cull_mask = (VIS_SELF | VIS_AVATARS) if mode == Mode.AVATARS else (0xFFFFF & ~VIS_FIRST_PERSON & ~VIS_FAR & ~FarLayer.VIS_UNDER)
		cam.environment = _bg_env if mode == Mode.AVATARS else null

func _apply_quality() -> void:
	var h: int = {"low": 512, "medium": 1024, "high": 1600}.get(_quality, 1024)
	_vp.size = Vector2i(int(h * W / H), h)
	_vp_r.size = _vp.size                     # per EYE (like VRChat): quality is resolution only, never perspective
	_vp.msaa_3d = MSAA.get(_quality, Viewport.MSAA_2X); _vp_r.msaa_3d = _vp.msaa_3d   # (xrfix-1104) Low: no MSAA

## where the eyes are this frame: [left, right] world positions. VR: the runtime's eye poses (sanity-checked against
## a 5–8 cm IPD, else head ± 3.2 cm). Flat screen: the one camera for both.
func eye_positions(viewer: Camera3D) -> Array:
	var c := viewer.global_position
	var xi := XRServer.primary_interface
	if viewer is XRCamera3D and xi and xi.is_initialized():
		var org := viewer.get_parent() as Node3D
		var ot: Transform3D = org.global_transform if org else Transform3D()
		var l: Vector3 = xi.get_transform_for_view(0, ot).origin
		var r: Vector3 = xi.get_transform_for_view(1, ot).origin
		var ipd := l.distance_to(r)
		if ipd > 0.045 and ipd < 0.085 and l.is_finite() and r.is_finite(): return [l, r]
		var hx := viewer.global_basis.x.normalized() * 0.032
		return [c - hx, c + hx]
	return [c, c]

## a reflected camera for an eye at `c`: behind the glass, looking back through it, near plane = the glass rectangle
func reflect_camera(c: Vector3) -> Dictionary:
	var n := global_transform.basis.z.normalized()          # the glass faces local +Z
	var p0 := _glass.global_position
	var mx := global_transform.basis.x.normalized(); var my := global_transform.basis.y.normalized()
	var d := (c - p0).dot(n)
	var c2 := c - 2.0 * d * n                                 # the eye reflected behind the glass
	var rel := p0 - c2
	return {"xf": Transform3D(Basis(-mx, my, -n), c2), "offset": Vector2(rel.dot(-mx), rel.dot(my)), "near": d}

func _process(_d: float) -> void:
	var viewer := get_viewport().get_camera_3d()
	var active := mode != Mode.OFF and viewer != null
	var n := global_transform.basis.z.normalized()          # the glass faces local +Z
	var p0 := _glass.global_position
	var c := viewer.global_position if viewer else Vector3.ZERO
	var d := (c - p0).dot(n) if viewer else -1.0
	if active and (d < 0.05 or c.distance_to(p0) > NEAR_M): active = false   # behind it or far away: don't render
	if active: active = glass_in_view(viewer)                 # looking away from it: don't render either
	var stereo := active and viewer is XRCamera3D
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	_vp_r.render_target_update_mode = SubViewport.UPDATE_ALWAYS if stereo else SubViewport.UPDATE_DISABLED
	_mat.set_shader_parameter("view_r", _vp_r.get_texture() if stereo else _vp.get_texture())
	# (10-31, Zeke 10-28/29 "at a specific angle the mirror FREEZES into a still picture"): a viewport that isn't updating
	# keeps its LAST image, so whenever the mirror isn't rendering the glass shows plain dark glass — never a stale picture
	if mode != Mode.OFF: _glass.material_override = _mat if active else _dark
	_active = active
	if active: _pose_cameras()                               # (again in frame_pre_draw with the freshest head pose)

## is any of the glass inside what the viewer's EYES can see? (10-31) The old test sampled 5 points (4 corners + centre)
## against the Camera3D's own nominal frustum: close up, looking at a stretch of glass holding none of those 5 points — or
## with the glass in the headset's wider real FOV but outside the camera's 75° — it said "not seen", the viewport stopped
## updating and the glass FROZE on its last frame (Zeke 10-28 23:37 + 10-29). Now: the glass RECTANGLE vs each eye's real
## projection (OpenXR's per-view FOV) in clip space — hidden only if all 4 corners are outside ONE of the 6 frustum planes
## (conservative: an edge case renders a frame it didn't need to, never freezes one it did).
func glass_in_view(viewer: Camera3D) -> bool:
	var corners := []
	for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var w: Vector3 = _glass.global_transform * Vector3(k.x * W * 0.5, k.y * H * 0.5, 0.0)
		corners.append(Vector4(w.x, w.y, w.z, 1.0))
	for v in view_projections(viewer):
		if rect_in_clip(corners, v[0], v[1]): return true
	return false

## [[Projection, eye→world Transform3D], …] — both eyes in VR (the runtime's FOV), the camera itself on a flat screen
func view_projections(viewer: Camera3D) -> Array:
	var xi := XRServer.primary_interface
	if viewer is XRCamera3D and xi and xi.is_initialized() and xi.get_view_count() >= 1:
		var org := viewer.get_parent() as Node3D
		var ot: Transform3D = org.global_transform if org else Transform3D()
		var out := []
		var asp := 1.0
		var vs := get_viewport().get_visible_rect().size
		if vs.y > 0: asp = vs.x / vs.y
		for i in xi.get_view_count():
			out.append([xi.get_projection_for_view(i, asp, viewer.near, viewer.far), xi.get_transform_for_view(i, ot)])
		return out
	return [[viewer.get_camera_projection(), viewer.global_transform]]

## a convex polygon (world Vector4 points, w = 1) vs one view frustum, Cohen–Sutherland in homogeneous clip space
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
		if q.z < -q.w: code |= 16          # (Godot's Projection is OpenGL-style: z in −w…w)
		if q.z > q.w: code |= 32
		outs &= code
	return outs == 0                       # no single plane has every corner outside ⇒ (possibly) visible

func _pose_cameras() -> void:
	if not _active or not is_inside_tree(): return
	var viewer := get_viewport().get_camera_3d()
	if viewer == null: return
	var eyes := eye_positions(viewer)
	var i := 0
	for cam in [_cam, _cam_r]:
		var r := reflect_camera(eyes[i]); i += 1
		if float(r.near) < 0.02: continue
		cam.global_transform = r.xf
		cam.set_frustum(H, r.offset, r.near, FAR_M)

