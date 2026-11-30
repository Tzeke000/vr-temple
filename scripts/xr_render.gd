extends RefCounted
## RENDER SCALE + FOVEATION IN VR (xrfix-1104). Static helpers with no autoload references (Settings' own _apply calls them,
## and the headless unit suites load this file without autoloads). Used by settings_manager / xr_session / quality_governor.
## ── RENDER SCALE IN VR (xrfix-1104, Zeke 11-04 in the headset: any render scale ≠ 1.0 ⇒ "flat paper"/grey/black + endless
## Vulkan "When supplying a custom region, it must be contained within the framebuffer rectangle" then "!draw_list.active").
## ROOT CAUSE: the godotopenxrvendors plugin's XR_META_recommended_layer_resolution ("meta/dynamic_resolution", on by
## default; openxr_meta_recommended_layer_resolution_extension.cpp:108-109) calls OpenXRAPI.set_render_region() every frame
## with a rect in SWAPCHAIN pixels; Godot hands that rect to the 3D pass as its draw region (renderer_viewport.cpp:896 →
## renderer_scene_render_rd.cpp:1476 → render_forward_mobile.cpp:1253/1368 draw_list_begin(..., render_region)). With
## scaling_3d_scale < 1 the 3D framebuffer is scale × the swapchain, so the region sticks out of it, draw_list_begin fails
## (rendering_device.cpp:5573), every draw after it errors and nothing reaches the eyes. Only Meta's runtime offers that
## extension — the Monado sim never set a region, which is why no test ever saw it.
## FIX (both halves): project.godot turns meta/dynamic_resolution off (no region ever) AND in XR the 3D buffer is never
## scaled: the VR render scale is the swapchain itself (the compositor scales it, no extra upscale pass), set at start.
## A live change in VR is saved and applies at the next start (a live swapchain resize = a hitch + re-allocation).

## is this viewport (or, before the rig exists, this launch) drawing to the headset?
static func headset(vp: Viewport) -> bool:
	if vp != null and vp.use_xr: return true
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized() and LaunchMode.requested() != "desktop" and DisplayServer.get_name() != "headless"

## the player's render scale → the OpenXR swapchain size (call before the first XR frame: Settings does, at start)
static func set_vr_resolution(scale: float) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null or not xr.is_initialized(): return
	xr.render_target_size_multiplier = clampf(scale, 0.5, 2.0)
	print("[xr] render scale %.2f → swapchain ×%.2f (%s per eye)" % [scale, xr.render_target_size_multiplier, xr.get_render_target_size()])

## ── FOVEATION (xrfix-1104 turned it off; foveation-1105 turns it back ON, smooth — Zeke 11-05: "save GPU, but so that
## circle isn't seen as much"). What he saw 11-04 in New York ("the centre normal, the periphery with NO lights and
## simplified textures"), from the 4.7.2 source:
##   · Godot's VRS_XR map (servers/xr/xr_vrs.cpp) is ONE radial ramp quantised to three rates by effects/vrs.glsl
##     (floor(d·2 + 0.1): 1×1 / 2×2 / 4×4). Defaults min_radius 20 %, strength 1 ⇒ 2×2 from 0.56 and 4×4 from 0.96 of the
##     half-height: two hard-edged rings — the circle.
##   · coarse shading makes screen derivatives 2–4× bigger, so (a) textures take 1–2 mips blurrier ("simplified textures")
##     and (b) city2's facade shader fades windows to their AVERAGE by fwidth — at 4×4 every lit window became a flat
##     glow ("no lights"). Not a light cull: New York has no light nodes; its lights are those shaded windows.
##   · project xr/openxr/foveation_level=3 also asked the runtime for XR_FB_foveation (a Meta density map, overrides
##     Godot's map where offered; openxr_interface.cpp get_vrs_texture). Kept 0: its shape is the runtime's, not ours.
## NOW: our OWN per-eye map (Viewport.VRS_TEXTURE, a layered texture — vrs.cpp copies layer N to view N): a wide full-rate
## centre, then a DITHERED band where 2×2 tiles thin in gradually (an ordered Bayer pattern on the tile grid, no single
## edge), and for "smooth" never 4×4. The same map is a global shader uniform (vrs_map) so a derivative-filtered shader
## divides fwidth by the tile's rate (city2 facade): windows stay lit at the edges. Settings graphics/foveation:
## "off" | "smooth" (default) | "max". Radii are fractions of the eye's half-height (Godot's max_radius) from its focus.
const FOVEATION := ["off", "smooth", "max"]
const LEGACY := {"low": "smooth", "medium": "smooth", "high": "max"}
## [r1: full-rate radius, r2: fully 2×2 by, r3: 4×4 starts thinning in (≥ 9 = never), r4: fully 4×4 by]
const PROFILE := {"smooth": [0.70, 1.05, 9.0, 9.0], "max": [0.40, 0.60, 0.82, 1.08]}
const MAP_TEXEL := 16                                       ## px per map texel (NVIDIA/AMD shading-rate tile ≤ 16; vrs.cpp samples by UV)
const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

static func level_of(v: Variant) -> String:
	var s := str(v)
	if LEGACY.has(s): s = LEGACY[s]
	return s if FOVEATION.has(s) else "off"

## the rate code (0 = 1×1, 1 = 2×2, 2 = 4×4) of map texel (x, y) at distance r (units of max radius) — dithered bands
static func rate_at(prof: Array, r: float, x: int, y: int) -> int:
	var th := (float(BAYER4[(y % 4) * 4 + (x % 4)]) + 0.5) / 16.0
	var c := 0
	if r >= prof[1] or (r > prof[0] and (r - prof[0]) / (prof[1] - prof[0]) > th): c = 1
	if r >= prof[3] or (r > prof[2] and (r - prof[2]) / (prof[3] - prof[2]) > th): c = 2
	return c

## one Image per eye (RG8, Godot's unified VRS format: 0 = 1×1, 128 = 2×2, 255 = 4×4 with max_texel_factor 2)
static func make_map(level: String, size: Vector2i, foci: Array) -> Array:
	var prof: Array = PROFILE.get(level, [])
	var w := maxi(1, int(ceil(size.x / float(MAP_TEXEL)))); var h := maxi(1, int(ceil(size.y / float(MAP_TEXEL))))
	var max_r := 0.5 * minf(w, h)
	var out := []
	for f in foci:
		var cx: float = w * (f.x + 1.0) * 0.5; var cy: float = h * (-f.y + 1.0) * 0.5
		var data := PackedByteArray(); data.resize(w * h * 2)
		var d := 0
		for y in h:
			for x in w:
				var r := Vector2(x + 0.5 - cx, y + 0.5 - cy).length() / max_r
				var v: int = [0, 128, 255][rate_at(prof, r, x, y)] if not prof.is_empty() else 0
				data[d] = v; data[d + 1] = v; d += 2
		out.append(Image.create_from_data(w, h, false, Image.FORMAT_RG8, data))
	return out

## share of shading work per rate over the map: [1×1, 2×2, 4×4] pixel fractions + fragment invocations vs no foveation
static func map_stats(images: Array) -> Dictionary:
	var n := [0, 0, 0]; var tot := 0
	for im in images:
		var data: PackedByteArray = im.get_data()
		for i in range(0, data.size(), 2):
			n[0 if data[i] < 64 else (1 if data[i] < 192 else 2)] += 1; tot += 1
	var f := [n[0] / float(maxi(tot, 1)), n[1] / float(maxi(tot, 1)), n[2] / float(maxi(tot, 1))]
	return {"px": f, "invocations": f[0] + f[1] / 4.0 + f[2] / 16.0}

## each eye's focus in NDC, as OpenXRAPI::get_eye_focus does (the projection of straight ahead; asymmetric FOVs ≠ 0)
static func eye_foci(xr: XRInterface) -> Array:
	var out := []
	if xr == null or not xr.is_initialized(): return [Vector2.ZERO, Vector2.ZERO]
	var ts := xr.get_render_target_size(); var asp := ts.x / maxf(ts.y, 1.0)
	for v in maxi(xr.get_view_count(), 1):
		var p: Projection = xr.get_projection_for_view(v, asp, 0.1, 1000.0)
		var c: Vector4 = p * Vector4(0.0, 0.0, -999.9, 1.0)
		out.append(Vector2(c.x / c.w, c.y / c.w) if absf(c.w) > 1e-6 else Vector2.ZERO)
	return out

static func apply_foveation(vp: Viewport, level: String) -> void:
	level = level_of(level)
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var live := xr != null and xr.is_initialized()
	if live:
		xr.foveation_level = 0                              # the runtime's own (FB) map off — ours is the only one
		xr.foveation_dynamic = false                        # Meta: dynamic level changes are "fairly noticeable"
	if vp == null: return
	if level == "off":
		vp.vrs_mode = Viewport.VRS_DISABLED
		RenderingServer.global_shader_parameter_set("vrs_on", 0.0)
		return
	var size := xr.get_render_target_size() if live else Vector2(vp.get_visible_rect().size)
	if size.x < 16.0: size = Vector2(2048, 2048)
	var imgs := make_map(level, Vector2i(size), eye_foci(xr) if live else [Vector2.ZERO])
	var tex := Texture2DArray.new(); tex.create_from_images(imgs)
	vp.vrs_mode = Viewport.VRS_TEXTURE
	vp.set_meta("vrs_map", tex)                             # (Viewport.vrs_texture is typed Texture2D; the server takes a layered one)
	RenderingServer.viewport_set_vrs_texture(vp.get_viewport_rid(), tex.get_rid())
	vp.vrs_update_mode = Viewport.VRS_UPDATE_ALWAYS          # a ~130×140 copy per frame; survives a buffer re-create
	RenderingServer.global_shader_parameter_set("vrs_map", tex)
	RenderingServer.global_shader_parameter_set("vrs_on", 1.0)
	var st := map_stats(imgs)
	print("[xr] foveation %s: map %dx%d ×%d eye(s), shaded px 1×1 %.0f %% · 2×2 %.0f %% · 4×4 %.0f %% ⇒ %.0f %% of the fragment work; runtime FB foveation %s" % [
		level, imgs[0].get_width(), imgs[0].get_height(), imgs.size(), st.px[0] * 100, st.px[1] * 100, st.px[2] * 100,
		st.invocations * 100, "supported (kept off)" if live and xr.is_foveation_supported() else "n/a"])
