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
## (client-load-1102, Zeke 11-02: "a loading menu … so that you know it is working, so you don't have to just sit in the SteamVR
## space screen wondering if the game has worked") — the cover's first frame came AFTER the ~15 s build (19–20 s after start on
## the tower, 11-02 smoke logs): the headset sat in the SteamVR void the whole time. Now:
##   * world.gd awaits wait_shown() BEFORE building: the cover is drawn first (VR: until the OpenXR session is VISIBLE, capped at
##     SHOW_WAIT_S) — "[load] loading screen up after N s (before the world build)" (the client smoke test checks the order)
##   * the build yields a frame between steps (world.gd BUILD_YIELD_MS) and the half-built world can't be drawn into them: my
##     meshes sit on COVER_LAYER and my stand-in cameras only see that layer, with their own plain environment (no sky radiance,
##     no world pipelines compiled per frame — the 10-31 measurement that made per-step frames slow drew the world)
##   * the panel says what is happening: the step, a bar, the time since start, what to expect (first launch compiles shaders;
##     else "last time ~N s", Settings boot/last_load_s), and once it's slower than usual the details (last phase, GPU, renderer,
##     net) — the same lines the client debug panel (client_debug.gd, F9) shows. A frozen main loop can't redraw it: the runtime
##     re-projects the last frame; the watchdog writes the report.
const FADE_S := 0.35
const Brand := preload("res://scripts/brand.gd")   ## (lumen-rename-1107) the game's name — one place
const QUIET_FRAMES := 20
const HITCH_MS := 50.0                   ## a frame under this is always calm…
const HITCH_X := 1.6                     ## …and so is one under 1.6× the median of the last 30
const MIN_HOLD_S := 0.5
const MAX_HOLD_S := 20.0
## (hitch-1111, VR-226) …but while LoadGate still has deferred loads (flycar models, cars, tree species: one at a time, a
## second of compile-quiet between them) the cover holds up to this long after the build — they used to land in the first
## ~25 s of PLAY (3060: 130–510 ms frames); a slow box that can't finish in time still gets in, the rest load in play
const MAX_LOAD_HOLD_S := 45.0
## (bp-world-1116) the cap is STICKY: once loads were pending under the cover it stays MAX_LOAD_HOLD_S. Before, loads that
## finished past MAX_HOLD_S (say at 30 s) snapped the cap back to 20 s on that very frame ⇒ the cover faded at once, without
## the quiet-frame settle of the models that had just landed (their first compiles in PLAY — the hitch the hold is for).
var _cap_s := MAX_HOLD_S
static func hold_cap(prev_cap: float, loads_ok: bool) -> float:
	return MAX_LOAD_HOLD_S if not loads_ok else prev_cap
var _lp := OS.get_environment("IRIS_LOADPROF") == "1"     ## (loadfast-1113, DK-121) the launch->world profile's lines
var _lp_last := -10.0
var loads_under_cover := 0          ## gated jobs started while the cover was up (report)
var warm_m := 0                     ## (hitch2-1111) last boot's deferred loads under the cover (Settings boot/last_warm_jobs; 0 = unknown)
var warm_expected_s := 0.0          ## …and its warming length (boot/last_warm_s; 0 = first launch on this install)
var warm_frac := 0.0                ## the warming phase's own bar (0..1, never goes back)
const FIRST_WARM_S := 30.0          ## a first launch's warm-up, roughly (3060 11-11: 31 s; the sim 22 s)
var _loads0 := -1
const JOIN_WAIT_S := 10.0
var join_note := ""                                 ## (friends2-1103) "waiting for Zeke to approve your key — …" under the cover
const SHOW_WAIT_S := 6.0                 ## VR: longest wait for the session to become visible before building anyway
const SLOW_S := 45.0                     ## slower than this (and than 2× the last load) ⇒ the details lines appear
const COVER_LAYER := 1 << 19             ## render layer 20: the cover's meshes; its stand-in cameras see only this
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
var shown := false                       ## the cover's first frame was drawn
var t_shown_s := -1.0                    ## seconds since process start when it was
var hint := ""                           ## the line under the bar (what to expect / what's slow)
var expected_s := 0.0                    ## the last load's duration (0 = first launch on this install)
var details := false                     ## the details block is showing (slow)
var _show_t := 0.0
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
var _sub: Label3D
var _origin: XROrigin3D
var _flatcam: Camera3D
var _yaw := 0.0
var _placed := false
var _placed_for: Camera3D

func _ready() -> void:
	name = "ClientLoad"
	LoadGate.cover = self                                    # (night-1103) the gate sees me before Net.world exists
	process_priority = 1000                                  # after the cameras moved this frame
	top_level = true
	var st := get_node_or_null("/root/Settings")
	expected_s = float(st.get_value("boot", "last_load_s")) if st else 0.0
	warm_m = int(st.get_value("boot", "last_warm_jobs")) if st else 0
	warm_expected_s = float(st.get_value("boot", "last_warm_s")) if st else 0.0
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SKY_SHADER; _mat.shader = sh
	_mat.render_priority = Material.RENDER_PRIORITY_MAX - 3     # sky < track < bar/spinner < text
	_sky = MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 3.0; sm.height = 6.0; sm.radial_segments = 32; sm.rings = 16
	_sky.mesh = sm; _sky.material_override = _mat; _sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky.extra_cull_margin = 16384.0; add_child(_sky)
	_panel = Node3D.new(); add_child(_panel)
	_label = Label3D.new(); _label.font_size = 48; _label.pixel_size = 0.0022; _label.outline_size = 10; TextBoard.exempt(_label, "loading")
	_label.no_depth_test = true; _label.render_priority = Material.RENDER_PRIORITY_MAX; _label.outline_render_priority = Material.RENDER_PRIORITY_MAX - 1
	_label.fixed_size = false; _label.position = Vector3(0, 0.17, 0); _panel.add_child(_label)
	_bar = _quad(Vector2(0.9, 0.035), Color(0.95, 0.6, 0.85)); _bar.position = Vector3(0, -0.06, 0)
	var track := _quad(Vector2(0.9, 0.035), Color(0.25, 0.18, 0.28)); track.position = Vector3(0, -0.06, -0.001)
	(track.material_override as StandardMaterial3D).render_priority = Material.RENDER_PRIORITY_MAX - 2   # (fixed: depth sorting drew the track over a short bar)
	_panel.add_child(track); _panel.add_child(_bar)
	_spin = MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.045; tm.outer_radius = 0.06; tm.rings = 24; tm.ring_segments = 6
	_spin.mesh = tm; _spin.material_override = _flat(Color(0.95, 0.75, 0.95)); _spin.position = Vector3(0, -0.2, 0)
	_spin.rotation.x = PI * 0.5; _panel.add_child(_spin)
	_sub = Label3D.new(); _sub.font_size = 34; _sub.pixel_size = 0.0022; _sub.outline_size = 8; _sub.no_depth_test = true; TextBoard.exempt(_sub, "loading")
	_sub.render_priority = Material.RENDER_PRIORITY_MAX; _sub.outline_render_priority = Material.RENDER_PRIORITY_MAX - 1
	_sub.modulate = Color(0.85, 0.8, 0.95); _sub.vertical_alignment = VERTICAL_ALIGNMENT_TOP; _sub.position = Vector3(0, -0.29, 0)
	_sub.width = 760.0; _sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _panel.add_child(_sub)
	for n in find_children("*", "VisualInstance3D", true, false): (n as VisualInstance3D).layers = COVER_LAYER
	var env := Environment.new(); env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.03, 0.02, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	if vr and XRServer.find_interface("OpenXR") and XRServer.find_interface("OpenXR").is_initialized():
		_origin = XROrigin3D.new(); var cam := XRCamera3D.new(); _origin.add_child(cam); add_child(_origin)   # until the player rig exists
		cam.cull_mask = COVER_LAYER; cam.environment = env
		_origin.current = true
		get_viewport().use_xr = true
	else:                                                     # desktop: a stand-in camera at the spawn until the player's
		_origin = null; _flatcam = Camera3D.new(); add_child(_flatcam)
		_flatcam.global_transform = Transform3D(Basis(), Vector3(0, 1.6, 9.0)); _flatcam.current = true
		_flatcam.cull_mask = COVER_LAYER; _flatcam.environment = env
	hint = "First launch on this PC: shaders are prepared once — this can take ~30 s or more" if expected_s <= 0.0 \
		else "Last time this took about %d s" % int(round(expected_s))
	RenderingServer.frame_post_draw.connect(_on_drawn, CONNECT_ONE_SHOT)
	_update_text()

func _on_drawn() -> void:
	shown = true; t_shown_s = Time.get_ticks_msec() / 1000.0
	Watchdog.mark("loading screen up")
	print("[load] loading screen up after %.1f s (%s)" % [t_shown_s, "before the world build" if not built else "after the build"])

## world.gd awaits this before it builds: the cover is on screen (VR: the session shows it — or SHOW_WAIT_S passed)
func wait_shown() -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(SHOW_WAIT_S * 1000.0):
		if shown and (_origin == null or _xr_visible()): break
		await get_tree().process_frame
	if _origin and _xr_visible() and Net.arg("intro") != "" and IntroWindow.available(): await _intro()
	await get_tree().process_frame                       # one more frame with the text as it stands
	if _origin and not _xr_visible(): print("[load] the headset session isn't visible after %.0f s — building anyway" % SHOW_WAIT_S)

## (hubvr-1128) the #191 Client's cold-start intro, in a window, BEFORE the build (the build's long frames would stutter it)
const IntroWindow := preload("res://scripts/hub/intro_window.gd")
func _intro() -> void:
	var w := IntroWindow.new(); w.head = _origin.get_child(0); w.layers = COVER_LAYER
	_panel.visible = false                               # my dusk stays: the intro draws over it and fades into it
	add_child(w); Watchdog.mark("intro")
	await w.done
	print("[load] intro window done after %.1f s" % w.t())
	_panel.visible = true

func _xr_visible() -> bool:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null or not xr.is_initialized(): return true
	var st := xr.get_session_state()
	return st == OpenXRInterface.SESSION_STATE_VISIBLE or st == OpenXRInterface.SESSION_STATE_FOCUSED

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
	var up := Time.get_ticks_msec() / 1000.0
	var bf := warm_frac if built else frac                   # (hitch2-1111) the bar: build steps, then the warming phase's own
	if _label: _label.text = "%s\n%s\n%s" % [Brand.NAME, text, ("warming up %d %%  ·  %d s" % [int(round(bf * 100.0)), int(up)]) if built else "%d %%  ·  %d s" % [int(round(frac * 100.0)), int(up)]]
	if _bar: _bar.scale.x = maxf(bf, 0.001); _bar.position.x = -0.45 * (1.0 - bf)
	if _sub:
		var slow := up > maxf(SLOW_S, expected_s * 2.0)
		if slow and not details: details = true; Watchdog.mark("loading slow (%.0f s)" % up)
		var lines := PackedStringArray([hint] if join_note == "" else [join_note, hint])
		if slow: lines.append("Slower than usual — this is what it's doing (F9 on a keyboard: debug panel + copy for Iris):")
		if slow or OS.get_environment("IRIS_LOAD_DETAILS") == "1": lines.append_array(ClientDebug.status_lines(true))
		_sub.text = "\n".join(lines)

## world.gd: the step that just finished + what's next (the build runs on this thread: between steps is all I get to draw)
func step(done_what: String, done_ms: int, next_what: String, f: float) -> void:
	frac = clampf(f, 0.0, 1.0)
	text = "Building: %s…" % next_what
	if done_ms > 4000: hint = "(%s took %.0f s — %s)" % [done_what, done_ms / 1000.0, "first launch prepares shaders, normal" if expected_s <= 0.0 else "slower than last time"]
	_update_text()

## world.gd: build done + player rig spawned (VR: the loading origin hands the view over to the rig's camera this frame)
func world_built() -> void:
	built = true; t_built = _t; state = "warming"
	hint = warm_view({"held": 0.0, "loads_ok": false, "warm_expected_s": warm_expected_s}).hint
	progress(1.0, "Warming up…")

func _now_cam() -> Camera3D:
	return get_viewport().get_camera_3d()

## (smokefix-1113) THE COVER'S STAND-IN CAMERA DRAWS ONLY THE COVER. 11-13: far_layer.gd OR-ed the city's layers into the
## current camera and this camera drew the whole world behind the cover — deploy #3's client smoke hung 3/3 on win101.
## Whatever adds a layer to it, it's taken back off here (I run after every other _process: priority 1000) and named once.
var cover_mask_fixes := 0
func _keep_cover_only() -> void:
	var cams: Array = []
	if _flatcam: cams.append(_flatcam)
	if _origin:
		for c in _origin.get_children(): if c is Camera3D: cams.append(c)
	for c in cams:
		var m := (c as Camera3D).cull_mask
		if m != COVER_LAYER:
			if cover_mask_fixes == 0: print("[load] ⚠ something put layers %x on the loading cover's camera — taken off (only the cover is drawn under it)" % (m & ~COVER_LAYER))
			cover_mask_fixes += 1
			(c as Camera3D).cull_mask = COVER_LAYER

func _process(delta: float) -> void:
	_t += delta
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0 if _last_us else 0.0
	_last_us = now
	if state != "done" and state != "fading":
		frames_seen += 1
		if frames_seen > 2: max_frame_ms = maxf(max_frame_ms, ms)
	_keep_cover_only()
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
	_show_t += delta
	if _show_t >= 0.5 and state != "fading": _show_t = 0.0; _update_text()     # the clock + "slower than usual" between steps
	match state:
		"warming": _warm(ms)
		"fading":
			_fade += delta / FADE_S
			var a := clampf(1.0 - _fade, 0.0, 1.0)
			_mat.set_shader_parameter("alpha", a)
			_label.modulate.a = a; _label.outline_modulate.a = a
			for q in [_bar, _spin, _panel.get_child(1)]: (q.material_override as StandardMaterial3D).albedo_color.a = a
			_sub.modulate.a = a; _sub.outline_modulate.a = a
			if _fade >= 1.0:
				state = "done"; t_done = _t; Watchdog.mark("cover off")
				var up := Time.get_ticks_msec() / 1000.0
				print("[load] cover off after %.1f s (%s; worst frame under it %.0f ms, %d compiles under it, %d deferred loads under it) — %.1f s since start, screen up at %.1f s" % [_t, why_done, max_frame_ms, compiles_under_cover, loads_under_cover, up, t_shown_s])
				var st := get_node_or_null("/root/Settings")
				if st:
					st.record_load(up)
					if st.has_method("record_warm") and t_built >= 0.0: st.record_warm(t_done - t_built, loads_under_cover)
					for n in [st.renderer_note]: if str(n) != "": Net._notice(str(n))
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
	if _loads0 < 0: _loads0 = LoadGate.loads_started
	loads_under_cover = LoadGate.loads_started - _loads0
	var loads_ok := not LoadGate.pending()
	join_note = ""
	if joining and held < JOIN_WAIT_S and Net.status.begins_with("waiting for Zeke"):
		# (friends2-1103) the private-network key isn't approved yet: short on the big line, the how-to underneath
		text = "Waiting for Zeke to approve your key…"; var u: String = Net._unreachable(); join_note = u.left(1).to_upper() + u.substr(1) + ". The game keeps trying on its own."
	elif joining and held < JOIN_WAIT_S: text = "Joining the temple… (%s)" % Net.status
	var wv := warm_view({"loads": loads_under_cover, "m": warm_m, "what": LoadGate.doing(), "loads_ok": loads_ok or held >= MAX_LOAD_HOLD_S,
		"compiles": compiles_under_cover, "quiet": _quiet, "quiet_need": QUIET_FRAMES, "held": held, "warm_expected_s": warm_expected_s})
	warm_frac = maxf(warm_frac, float(wv.frac))
	if join_note == "": hint = wv.hint
	if joining and held < JOIN_WAIT_S: pass
	elif not big_ok: text = "Building the city…"
	else: text = wv.text
	_update_text()
	if _lp and _t - _lp_last >= 1.0:              # (loadfast-1113) IRIS_LOADPROF=1: what holds the cover, once a second
		_lp_last = _t
		print("[loadprof] cover held %.1f s: quiet %d calm %d big %s joining %s loads_ok %s doing '%s' compiles %d loads %d frame %.0f ms (t %.2f s)" % [held, _quiet, _calm,
			big_ok, joining, loads_ok, LoadGate.doing(), compiles_under_cover, loads_under_cover, ms, Time.get_ticks_msec() / 1000.0])
	var ready := held >= MIN_HOLD_S and _quiet >= QUIET_FRAMES and _calm >= QUIET_FRAMES and big_ok and (not joining or held >= JOIN_WAIT_S) and loads_ok
	_cap_s = hold_cap(_cap_s, loads_ok)
	var cap := _cap_s
	if ready or held >= cap:
		why_done = "warm" if ready else "max hold %.0f s (quiet %d, calm %d, city %s, joining %s, loads done %s)" % [cap, _quiet, _calm, big_ok, joining, loads_ok]
		if joining and ready: why_done = "join wait over"
		state = "fading"; Watchdog.mark("cover fading (%s)" % why_done)

## (hitch2-1111, Zeke 11-11: "make sure the loading screen shows what it's doing so people aren't wondering and think it
## froze") THE WARMING PHASE IN WORDS — pure, so unit/cover_text_unit tests every state. d: loads (deferred loads started
## under the cover), m (last boot's count, 0 = unknown), what (LoadGate.doing(): "flying cars", "street cars", "trees",
## "city districts", …), loads_ok (none pending), compiles, quiet / quiet_need (frames without a compile), held (s since
## the build), warm_expected_s (last boot's warming length, 0 = first launch). → {text, frac (0..1), hint}
##   * the loads: 0 → 0.85 of the bar by N of M (first launch: by time against FIRST_WARM_S, never past 0.85)
##   * the shader settle after them: 0.85 → 1.0 by quiet frames
static func warm_view(d: Dictionary) -> Dictionary:
	var n := int(d.get("loads", 0)); var m := int(d.get("m", 0))
	var what := str(d.get("what", ""))
	var held := float(d.get("held", 0.0)); var exp_s := float(d.get("warm_expected_s", 0.0))
	var text := ""; var f := 0.0
	if not bool(d.get("loads_ok", true)):
		var count := ("%d of %d" % [n, m]) if m > 0 and n <= m else ("%d so far" % n)
		text = ("Loading %s… (%s)" % [what, count]) if what != "" else ("Loading the city's cars and trees… (%s)" % count)
		f = 0.85 * (clampf(float(n) / m, 0.0, 1.0) if m > 0 else clampf(held / (exp_s if exp_s > 0.0 else FIRST_WARM_S), 0.0, 1.0))
	else:
		var q := int(d.get("quiet", 0)); var need := maxi(int(d.get("quiet_need", 1)), 1)
		text = ("Compiling shaders… (%d so far)" % int(d.get("compiles", 0))) if q < need else "Almost ready…"
		f = 0.85 + 0.15 * clampf(float(q) / need, 0.0, 1.0)
	var hint := ""
	if exp_s <= 0.0: hint = "First launch on this PC takes longer: shaders are compiled once (usually ~%d s)" % int(FIRST_WARM_S)
	elif exp_s - held > 2.0: hint = "Usually about %d s more (last time %d s)" % [int(ceil(exp_s - held)), int(round(exp_s))]
	else: hint = "Nearly there (last time this part took %d s)" % int(round(exp_s))
	return {"text": text, "frac": f, "hint": hint}

func report() -> Dictionary:
	return {"state": state, "t_shown_s": snappedf(t_shown_s, 0.01), "t_built": snappedf(t_built, 0.01), "t_done": snappedf(t_done, 0.01), "why": why_done,
		"max_frame_ms": snappedf(max_frame_ms, 0.1), "compiles_under_cover": compiles_under_cover, "frames": frames_seen,
		"loads_under_cover": loads_under_cover, "loads_pending": LoadGate.pending(), "warm_frac": snappedf(warm_frac, 0.01), "text": text, "hint": hint}
