extends Node3D
## LOADING COVER (client-1031, Zeke 10-31 + 10-29 "a loading screen on join, so people aren't sitting in the DARK").
## The world builds in one ~15 s step before the first frame and then hitched as it first drew (650 ms + 170 ms frames,
## 26 frames > 50 ms, 144 pipeline compiles in its first seconds) — a frozen headset showing a half-drawn world. Now (players
## only — bots, the server and stills keep the old path exactly) the FIRST frame the headset gets is this cover, and it
## stays until the world is warm (world.gd: why the build itself isn't split across frames):
##   * a WORLD-LOCKED sky sphere round the head (dusk gradient + horizon line ⇒ head-tracked: turning your head shows it
##     turn, never a head-locked black void) + a panel 2 m ahead: "Loading the temple…", a progress bar, a spinner that
##     keeps turning (proof the app is alive), drawn on top of everything (no depth test, last in the transparent pass)
##   * the compositor gets a frame every main-loop iteration (VR: its own XROrigin/XRCamera until the player rig exists);
##     a long frame shows the cover re-projected by the runtime — a still, world-locked dusk, never a half-drawn world
##   * after the build the real scene keeps rendering BEHIND the cover until it is WARM: the engine's pipeline compile
##     counters quiet for QUIET_FRAMES, frames under the hitch line, the big city's chunked build done, and — when joining —
##     the server's welcome (or JOIN_WAIT_S); never longer than MAX_HOLD_S after the build (it must not trap anyone)
##   (measured 10-31, then dropped: prefetching the boot's assets on worker threads first — ResourceLoader.load_threaded_request
##    — cost 5.4 s and saved ~5 s of step time (the steps are CPU + pipeline compiles, not disk), and a threaded VRM load
##    deadlocked the boot; see research/client_1031_research.md)
##   * then a FADE_S fade to the world. reasons/timings are kept for tests (`report()`).
const FADE_S := 0.35
const QUIET_FRAMES := 20
const HITCH_MS := 50.0                   ## a frame under this is always calm…
const HITCH_X := 1.6                     ## …and so is one under 1.6× the median of the last 30
const MIN_HOLD_S := 0.5
const MAX_HOLD_S := 20.0
const JOIN_WAIT_S := 10.0
const COUNTERS := [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS]
const SKY_SHADER := """shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled;
uniform float alpha = 1.0;
varying vec3 dir;
void vertex() { dir = VERTEX; }
void fragment() {
	vec3 d = normalize(dir);
	vec3 top = vec3(0.05, 0.035, 0.11), hor = vec3(0.32, 0.16, 0.26), low = vec3(0.02, 0.015, 0.03);
	vec3 c = d.y > 0.0 ? mix(hor, top, pow(d.y, 0.55)) : mix(hor * 0.6, low, pow(-d.y, 0.4));
	c += vec3(0.55, 0.32, 0.45) * exp(-abs(d.y) * 90.0) * 0.6;              // the horizon line
	float grid = step(0.985, fract(atan(d.z, d.x) * 6.0 / 3.14159265)) * smoothstep(0.35, 0.0, abs(d.y));
	c += vec3(0.25, 0.15, 0.3) * grid * 0.35;                                 // faint meridians: turning reads as turning
	ALBEDO = c; ALPHA = alpha;
}"""

var vr := false
var frac := 0.0
var text := "Loading the temple…"
var world: Node
var built := false                       ## world.gd: the build steps are done and the player rig is in
var state := "building"                  ## building → warming → fading → done
var t_built := -1.0
var t_done := -1.0
var why_done := ""
var frames_seen := 0
var max_frame_ms := 0.0                  ## the worst frame while the cover was up (what the headset would have shown frozen)
var compiles_under_cover := 0
var _t := 0.0
var _quiet := 0
var _calm := 0
var _recent: Array = []
var _prev := -1
var _last_us := 0
var _fade := 0.0
var _sky: MeshInstance3D
var _mat: ShaderMaterial
var _panel: Node3D
var _label: Label3D
var _bar: MeshInstance3D
var _spin: MeshInstance3D
var _origin: XROrigin3D
var _flatcam: Camera3D
var _yaw := 0.0
var _placed := false
var _placed_for: Camera3D

func _ready() -> void:
	name = "ClientLoad"
	process_priority = 1000                                  # after the cameras moved this frame
	top_level = true
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SKY_SHADER; _mat.shader = sh
	_mat.render_priority = Material.RENDER_PRIORITY_MAX - 2
	_sky = MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 3.0; sm.height = 6.0; sm.radial_segments = 32; sm.rings = 16
	_sky.mesh = sm; _sky.material_override = _mat; _sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky.extra_cull_margin = 16384.0; add_child(_sky)
	_panel = Node3D.new(); add_child(_panel)
	_label = Label3D.new(); _label.font_size = 56; _label.pixel_size = 0.0022; _label.outline_size = 10
	_label.no_depth_test = true; _label.render_priority = Material.RENDER_PRIORITY_MAX; _label.outline_render_priority = Material.RENDER_PRIORITY_MAX - 1
	_label.fixed_size = false; _label.position = Vector3(0, 0.12, 0); _panel.add_child(_label)
	_bar = _quad(Vector2(0.9, 0.035), Color(0.95, 0.6, 0.85)); _bar.position = Vector3(0, -0.06, 0)
	var track := _quad(Vector2(0.9, 0.035), Color(0.25, 0.18, 0.28)); track.position = Vector3(0, -0.06, -0.001)
	_panel.add_child(track); _panel.add_child(_bar)
	_spin = MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.045; tm.outer_radius = 0.06; tm.rings = 24; tm.ring_segments = 6
	_spin.mesh = tm; _spin.material_override = _flat(Color(0.95, 0.75, 0.95)); _spin.position = Vector3(0, -0.2, 0)
	_spin.rotation.x = PI * 0.5; _panel.add_child(_spin)
	if vr and XRServer.find_interface("OpenXR") and XRServer.find_interface("OpenXR").is_initialized():
		_origin = XROrigin3D.new(); var cam := XRCamera3D.new(); _origin.add_child(cam); add_child(_origin)   # until the player rig exists
		_origin.current = true
		get_viewport().use_xr = true
	else:                                                     # desktop: a stand-in camera at the spawn until the player's
		_origin = null; _flatcam = Camera3D.new(); add_child(_flatcam)
		_flatcam.global_transform = Transform3D(Basis(), Vector3(0, 1.6, 9.0)); _flatcam.current = true
	_update_text()

## world.gd, just before it spawns the player rig: drop my stand-in view so the rig's origin/camera is the only one
func release_view() -> void:
	if _origin: _origin.current = false; remove_child(_origin); _origin.free(); _origin = null
	if _flatcam: remove_child(_flatcam); _flatcam.free(); _flatcam = null

func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = c
	m.no_depth_test = true; m.render_priority = Material.RENDER_PRIORITY_MAX - 1; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_fog = true; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _quad(sz: Vector2, c: Color) -> MeshInstance3D:
	var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = sz; q.mesh = qm; q.material_override = _flat(c); return q

## world.gd: a build step finished (0..1)
func progress(f: float, what := "") -> void:
	frac = clampf(f, 0.0, 1.0)
	if what != "": text = what
	_update_text()

func _update_text() -> void:
	if _label: _label.text = text if built else "%s\n%d %%" % [text, int(round(frac * 100.0))]
	if _bar: _bar.scale.x = maxf(frac, 0.001); _bar.position.x = -0.45 * (1.0 - frac)

## world.gd: build done + player rig spawned (VR: the loading origin hands the view over to the rig's camera this frame)
func world_built() -> void:
	built = true; t_built = _t; state = "warming"
	progress(1.0, "Warming up…")

func _now_cam() -> Camera3D:
	return get_viewport().get_camera_3d()

func _process(delta: float) -> void:
	_t += delta
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0 if _last_us else 0.0
	_last_us = now
	if state != "done" and state != "fading":
		frames_seen += 1
		if frames_seen > 2: max_frame_ms = maxf(max_frame_ms, ms)
	var cam := _now_cam()
	if cam:
		var cp := cam.global_position
		_sky.global_position = cp
		if not _placed or cam != _placed_for:            # the rig took over the view (another camera, elsewhere): re-place
			_placed_for = cam
			var f := -cam.global_transform.basis.z; f.y = 0.0
			if f.length() > 0.01: _yaw = atan2(f.x, f.z)
			_placed = true
		_panel.global_transform = Transform3D(Basis(Vector3.UP, _yaw + PI), cp + Basis(Vector3.UP, _yaw) * Vector3(0, 0, 2.0) + Vector3(0, -0.05, 0))
	_spin.rotate_object_local(Vector3.UP, delta * 4.0)
	match state:
		"warming": _warm(ms)
		"fading":
			_fade += delta / FADE_S
			var a := clampf(1.0 - _fade, 0.0, 1.0)
			_mat.set_shader_parameter("alpha", a)
			_label.modulate.a = a; _label.outline_modulate.a = a
			for q in [_bar, _spin, _panel.get_child(1)]: (q.material_override as StandardMaterial3D).albedo_color.a = a
			if _fade >= 1.0:
				state = "done"; t_done = _t; Watchdog.mark("cover off")
				print("[load] cover off after %.1f s (%s; worst frame under it %.0f ms, %d compiles under it)" % [_t, why_done, max_frame_ms, compiles_under_cover])
				visible = false; set_process(false)
				queue_free.call_deferred()

func _warm(ms: float) -> void:
	var c := 0
	for k in COUNTERS: c += RenderingServer.get_rendering_info(k)
	if _prev >= 0 and c != _prev: compiles_under_cover += c - _prev; _quiet = 0
	else: _quiet += 1
	_prev = c
	# calm = no frame far above THIS machine's normal: a slow box (the XR sim draws ~60 ms frames all the time) never meets
	# a fixed 50 ms line — 10-31: every simulated-headset cover ran into the 20 s cap
	_recent.append(ms)
	if _recent.size() > 30: _recent.pop_front()
	var srt := _recent.duplicate(); srt.sort()
	var normal: float = srt[srt.size() / 2]
	_calm = _calm + 1 if ms < maxf(HITCH_MS, normal * HITCH_X) else 0
	var held := _t - t_built
	var city = world.get_node_or_null("City") if world else null
	var big_ok: bool = city == null or city.get("big") == null or bool(city.big.get("built"))
	var joining: bool = Net._want_online and not Net.online() and Net.arg("server") == ""
	if joining and held < JOIN_WAIT_S: text = "Joining the temple…"
	elif not big_ok: text = "Building the city…"
	else: text = "Warming up…"
	_update_text()
	var ready := held >= MIN_HOLD_S and _quiet >= QUIET_FRAMES and _calm >= QUIET_FRAMES and big_ok and (not joining or held >= JOIN_WAIT_S)
	if ready or held >= MAX_HOLD_S:
		why_done = "warm" if ready else "max hold %.0f s (quiet %d, calm %d, city %s, joining %s)" % [MAX_HOLD_S, _quiet, _calm, big_ok, joining]
		if joining and ready: why_done = "join wait over"
		state = "fading"; Watchdog.mark("cover fading (%s)" % why_done)

func report() -> Dictionary:
	return {"state": state, "t_built": snappedf(t_built, 0.01), "t_done": snappedf(t_done, 0.01), "why": why_done,
		"max_frame_ms": snappedf(max_frame_ms, 0.1), "compiles_under_cover": compiles_under_cover, "frames": frames_seen}
