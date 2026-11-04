extends Node
## FIRE LOOKS (fire-1104) — made by fire.gd on peers with a SCREEN only (the server and headless bots never draw fire).
## THE PUDDLE-LAG RULE (10-31: a new Shader per puddle = ~50 ms compile, 0.4–0.6 s frames): every material and particle
## process material is built ONCE here at boot, and one of each is DRAWN for a moment (prewarm) so its pipelines exist
## before the first ignite. Per fire only nodes are made (and process-material COPIES — same shader, own emission box).
##  · flames + sparks: torch_fire.gd's shared additive soft-dot material, emission box = the prop's box, 16–48 by size
##  · smoke: 6–12 big dark ALPHA quads per fire, alpha ≤ 0.35, rising ~0.6 m/s, drifting with the breeze; the material
##    FADES TO NOTHING near the eye (distance fade 0.5 → 1.5 m): your head in the plume thins it, never a grey wall
##  · char: ONE overlay ShaderMaterial (char_overlay.gdshader) with INSTANCE uniforms char_amt / ember_amt (gate F0: works
##    on the Mobile renderer). Only props that have burned carry it; a respawned prop loses it.
##  · light: a POOL of 4 OmniLights (Mobile: ≤ 8 lights per mesh) given to the 4 biggest/nearest fires, fires within 1.5 m
##    merged into one. Flicker = smooth noise at 1.7 Hz, ±25 % (WCAG/Xbox AG 118: < 3 Hz, small swing); Settings ▸ Comfort
##    ▸ "Fire flicker" off = steady. No shadows. An ignite grows in over GROW_S (no flash).
##  · sound: procedural (no licence to check): a crackle loop per fire (the 4 nearest audible), a whoosh on ignite, a hiss
##    on a douse.
const TF = preload("res://scripts/torch_fire.gd")
const FIRE = preload("res://scripts/fire.gd")
const N_LIGHTS := 4
const MERGE_M := 1.5
const FLICKER_HZ := 1.7
const FLICKER_A := 0.25
const LIGHT_E := 1.6
static var char_mat: ShaderMaterial
static var smoke_mat: StandardMaterial3D
static var _pm := {}               ## name → the boot-built ParticleProcessMaterial
var fx := {}                       ## prop id → {node, flame, sparks, smoke, crackle, t_end}
var overlaid := {}                 ## prop id → [MeshInstance3D]
var lights: Array = []
var light_base: Array = []         ## (tests) each pool light's un-flickered energy
var _noise := FastNoiseLite.new()
var _t := 0.0
var _lt := 0.0
var _ct := 0.0
var energy_log := PackedFloat32Array()   ## (gate F8) pool light 0's energy ÷ its base at 90 Hz (last 1500)
var _ns := 0.0
var _prewarm: Node3D
var prewarm_done := false
var _pw_t := -1.0
var ignites := 0
var _streams := {}

func _ready() -> void:
	_noise.seed = 1104; _noise.frequency = FLICKER_HZ
	_build()
	# the procedural sounds take ~57k GDScript samples — made on a worker at boot, never on the first ignite (a 35 ms frame)
	WorkerThreadPool.add_task(func():
		var made := {}
		for k in ["crackle", "whoosh", "hiss"]: made[k] = _make_stream(k)
		(func(): _streams.merge(made)).call_deferred())
	for i in N_LIGHTS:
		var l := OmniLight3D.new(); l.name = "FireLight%d" % i; l.top_level = true; l.visible = false
		l.light_color = Color(1.0, 0.58, 0.28); l.omni_range = 5.5; l.omni_attenuation = 1.4; l.shadow_enabled = false
		l.distance_fade_enabled = true; l.distance_fade_begin = 25.0; l.distance_fade_length = 8.0
		add_child(l); lights.append(l); light_base.append(0.0)

# ----------------------------------------------------------------------------------------------------- boot-built looks
func _build() -> void:
	if char_mat == null:
		char_mat = ShaderMaterial.new(); char_mat.shader = load("res://scripts/char_overlay.gdshader")
	if smoke_mat == null:
		smoke_mat = StandardMaterial3D.new()
		smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smoke_mat.vertex_color_use_as_albedo = true
		smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		smoke_mat.albedo_texture = load("res://scripts/torch.gd")._soft_dot()
		smoke_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA     # head in the plume ⇒ it thins, never a wall
		smoke_mat.distance_fade_min_distance = 0.5; smoke_mat.distance_fade_max_distance = 1.5
		smoke_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _pm.is_empty():
		_pm.flame = _proc(Vector3.UP, 12.0, Vector2(0.35, 0.8), Vector3(0, 1.4, 0), Vector2(0.7, 1.25),
			[Color(1.0, 0.75, 0.35, 0.55), Color(1.0, 0.42, 0.08, 0.5), Color(0.7, 0.1, 0.02, 0.0)], [0.0, 0.3, 1.0], [Vector2(0, 0.6), Vector2(0.25, 1.0), Vector2(1, 0.1)])
		# (a prop's flame overlaps itself far more than a torch's: dimmer + more orange, or the additive pile goes white)
		_pm.sparks = _proc(Vector3.UP, 25.0, Vector2(0.5, 1.2), Vector3(0, 0.5, 0), Vector2(0.15, 0.3),
			[Color(1.0, 0.8, 0.4, 1.0), Color(1.0, 0.3, 0.05, 0.0)], [0.0, 1.0], [])
		_pm.smoke = _proc(Vector3.UP, 14.0, Vector2(0.45, 0.75), Vector3(0.12, 0.12, 0.15), Vector2(0.7, 1.1),
			[Color(0.16, 0.15, 0.14, 0.0), Color(0.14, 0.13, 0.12, 0.33), Color(0.2, 0.2, 0.2, 0.0)], [0.0, 0.18, 1.0], [Vector2(0, 0.4), Vector2(1, 1.6)])
		_pm.steam = _proc(Vector3.UP, 20.0, Vector2(0.6, 1.0), Vector3(0, 0.3, 0), Vector2(0.6, 1.0),
			[Color(0.85, 0.85, 0.85, 0.0), Color(0.8, 0.8, 0.8, 0.3), Color(0.8, 0.8, 0.8, 0.0)], [0.0, 0.15, 1.0], [Vector2(0, 0.5), Vector2(1, 1.5)])
		_pm.ash = _proc(Vector3.UP, 70.0, Vector2(0.2, 0.9), Vector3(0, -3.0, 0), Vector2(0.4, 0.9),
			[Color(0.06, 0.05, 0.05, 1.0), Color(0.1, 0.09, 0.08, 0.9), Color(0.15, 0.15, 0.15, 0.0)], [0.0, 0.6, 1.0], [])
	_prewarm = Node3D.new(); _prewarm.name = "FirePrewarm"; _prewarm.top_level = true
	add_child(_prewarm)
	var box := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3.ONE * 0.01; box.mesh = bm
	box.material_overlay = char_mat; box.set_instance_shader_parameter("char_amt", 0.5); box.set_instance_shader_parameter("ember_amt", 0.5)
	_prewarm.add_child(box)
	for k in ["flame", "sparks", "smoke", "steam", "ash"]:
		var gp := _particles(k, Vector3.ONE * 0.01, 4, 0.02, false); gp.emitting = true; _prewarm.add_child(gp)
	var pl := OmniLight3D.new(); pl.omni_range = 0.5; pl.light_energy = 0.01; pl.shadow_enabled = false; _prewarm.add_child(pl)

## a boot-built process material (BOX emission; each fire uses a COPY with its own extents — the same shader)
static func _proc(dir: Vector3, spread: float, vel: Vector2, grav: Vector3, scl: Vector2, cols: Array, offs: Array, curve: Array) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX; pm.emission_box_extents = Vector3.ONE * 0.1
	pm.direction = dir; pm.spread = spread; pm.initial_velocity_min = vel.x; pm.initial_velocity_max = vel.y
	pm.gravity = grav; pm.damping_min = 0.3; pm.damping_max = 0.8; pm.scale_min = scl.x; pm.scale_max = scl.y
	var g := Gradient.new(); g.offsets = PackedFloat32Array(offs); g.colors = PackedColorArray(cols)
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	if not curve.is_empty():
		var c := Curve.new(); c.max_value = 2.0
		for v in curve: c.add_point(v)
		var ct := CurveTexture.new(); ct.curve = c; pm.scale_curve = ct
	return pm

func _particles(kind: String, ext: Vector3, amount: int, quad: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.name = kind; p.amount = amount; p.local_coords = false; p.one_shot = one_shot
	var pm: ParticleProcessMaterial = _pm[kind].duplicate()
	pm.emission_box_extents = ext
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(quad, quad * (1.4 if kind == "flame" else 1.0))
	q.material = smoke_mat if kind in ["smoke", "steam", "ash"] else TF._additive()
	p.draw_pass_1 = q
	p.lifetime = {"flame": 0.6, "sparks": 1.2, "smoke": 3.0, "steam": 1.6, "ash": 1.8}[kind]
	p.visibility_aabb = AABB(-Vector3(1.5, 0.5, 1.5) - ext, Vector3(3, 4.5, 3) + ext * 2.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if one_shot: p.explosiveness = 0.9
	return p

# ---------------------------------------------------------------------------------------------------- state → looks
func _wbox(p) -> AABB:
	var e = get_parent().E.get(str(p.prop_id))
	var ab: AABB = e.ab if e else AABB(-Vector3.ONE * 0.1, Vector3.ONE * 0.2)
	return Transform3D(p.global_basis.orthonormalized(), Vector3.ZERO) * ab if p.is_inside_tree() else ab

func on_state(id: String, e: Dictionary) -> void:
	var p = e.p
	if not is_instance_valid(p): return
	match int(e.state):
		FIRE.SMOKING: if not _queue.has(id): _queue.append(id)
		FIRE.BURNING:
			if not _queue.has(id): _queue.append(id)               # built in _process, ONE fire per frame (5 at once = a long frame)
		FIRE.OUT_WET:
			_stop(id, 2.5); _sfx(p.global_position, "hiss", -2.0); _burst(p, "steam", 14)
		FIRE.ASH:
			_stop(id, 0.0); _burst(p, "ash", 40)
		FIRE.COLD:
			_stop(id, 0.0)
			if float(e.fuel) >= 0.999: _overlay(id, p, false)            # whole again (respawned): no char

var _queue: Array = []             ## prop ids whose smoke/flames are still to be built (one per frame)
func _build_next() -> void:
	while not _queue.is_empty():
		var id: String = _queue.pop_front()
		var e = get_parent().E.get(id)
		if e == null or not is_instance_valid(e.p): continue
		if int(e.state) == FIRE.BURNING:
			if not fx.has(id) or fx[id].flame == null: ignites += 1; _sfx(e.p.global_position, "whoosh", -4.0)
			_ensure(id, e.p, true); _overlay(id, e.p, true); return
		if int(e.state) == FIRE.SMOKING: _ensure(id, e.p, false); return

func forget(id: String) -> void:                         # its prop was freed (fire.gd)
	_queue.erase(id); overlaid.erase(id)
	var f: Dictionary = fx.get(id, {})
	if not f.is_empty(): f.node.queue_free(); fx.erase(id)

func on_torch(_tid: String, lit: bool) -> void:
	pass                                                         # (fire.gd hides/shows the torch's own Fire node)

func _ensure(id: String, p, burning: bool) -> void:
	var f: Dictionary = fx.get(id, {})
	if f.is_empty():
		var n := Node3D.new(); n.name = "FireFX_" + id; n.top_level = true
		add_child(n)
		f = {"node": n, "flame": null, "sparks": null, "smoke": null, "crackle": null, "t_end": -1.0, "p": p}
		fx[id] = f
	var ab := _wbox(p); var ext: Vector3 = ab.size * 0.5
	var area: float = maxf(ab.size.x * ab.size.z, 0.01)
	if f.smoke == null:
		f.smoke = _particles("smoke", Vector3(ext.x * 0.6, 0.05, ext.z * 0.6), 6 if not burning else clampi(int(area * 50.0), 6, 12), clampf(0.35 + sqrt(area), 0.4, 0.9), false)
		f.smoke.position = Vector3(0, ext.y, 0); f.node.add_child(f.smoke)
	if burning and f.flame == null:
		f.flame = _particles("flame", ext * Vector3(0.85, 0.7, 0.85), clampi(int(area * 220.0), 16, 48), clampf(0.1 + sqrt(area) * 0.35, 0.12, 0.3), false)
		f.flame.position = Vector3(0, ext.y * 0.3, 0); f.node.add_child(f.flame)
		f.sparks = _particles("sparks", ext * 0.8, clampi(int(area * 40.0), 4, 10), 0.03, false)
		f.node.add_child(f.sparks)
		f.smoke.amount = clampi(int(area * 50.0), 6, 12)
		var cr := AudioStreamPlayer3D.new(); cr.stream = _stream("crackle"); cr.volume_db = -10.0; cr.max_distance = 14.0; cr.unit_size = 2.0
		cr.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		f.node.add_child(cr); cr.play(); f.crackle = cr
	f.t_end = -1.0

func _stop(id: String, linger: float) -> void:
	_queue.erase(id)
	var f: Dictionary = fx.get(id, {})
	if f.is_empty(): return
	for k in ["flame", "sparks", "smoke"]:
		if f[k] != null: f[k].emitting = false
	if f.crackle != null: f.crackle.stop()
	f.t_end = _t + linger + 3.0                                  # (the last smoke rises out, then the node goes)
	if linger <= 0.0: f.node.queue_free(); fx.erase(id)

func _burst(p, kind: String, n: int) -> void:
	var ab := _wbox(p)
	var b := _particles(kind, ab.size * 0.45, n, 0.06 if kind == "ash" else 0.5, true)
	b.top_level = true; add_child(b); b.global_position = p.global_position; b.emitting = true
	get_tree().create_timer(b.lifetime + 0.5).timeout.connect(b.queue_free)

func _overlay(id: String, p, on: bool) -> void:
	if not on:
		for mi in overlaid.get(id, []):
			if is_instance_valid(mi): mi.material_overlay = null
		overlaid.erase(id); return
	if overlaid.has(id): return
	var list := []
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.visible: continue
		mi.material_overlay = char_mat
		mi.set_instance_shader_parameter("char_amt", 0.0); mi.set_instance_shader_parameter("ember_amt", 0.0)
		list.append(mi)
	overlaid[id] = list

# ---------------------------------------------------------------------------------------------------------- per frame
func _fuel_now(e: Dictionary) -> float:
	var f := float(e.fuel)
	if int(e.state) == FIRE.BURNING and e.has("fuel_t"):          # a client: extrapolate from the row
		f -= (get_parent().now() - float(e.fuel_t)) / float(get_parent().fams[e.fam].burn_s)
	return clampf(f, 0.0, 1.0)

func _process(delta: float) -> void:
	_t += delta
	_frame_stats(delta)
	if not _queue.is_empty(): _build_next()
	if not prewarm_done:
		var cam := get_viewport().get_camera_3d()
		if cam:                                                  # drawn 0.6 m ahead of whatever camera there is, for 1 s
			_prewarm.global_position = cam.global_position - cam.global_basis.z * 0.6
			if _pw_t < 0.0: _pw_t = _t
			if _t - _pw_t > 1.0: _prewarm.queue_free(); prewarm_done = true
	var F = get_parent()
	for id in fx.keys():
		var f: Dictionary = fx[id]
		if f.t_end >= 0.0 and _t > f.t_end: f.node.queue_free(); fx.erase(id); continue
		if is_instance_valid(f.p): f.node.global_position = f.p.global_transform * (F.E[id].ab.get_center() if F.E.has(id) else Vector3.ZERO)
		if f.smoke: f.smoke.process_material.gravity = Vector3(F.wind.x * 0.25, 0.12, F.wind.z * 0.25)
	_ct += delta
	if _ct >= 0.1:
		_ct = 0.0
		for id in overlaid:
			var e = F.E.get(id)
			if e == null: continue
			var c := 1.0 - _fuel_now(e)
			var emb := 0.0
			if int(e.state) == FIRE.BURNING: emb = clampf(c * 2.0, 0.0, 1.0)
			elif int(e.state) == FIRE.OUT_WET: emb = 0.0
			for mi in overlaid[id]:
				if is_instance_valid(mi): mi.set_instance_shader_parameter("char_amt", c); mi.set_instance_shader_parameter("ember_amt", emb)
	_lt += delta
	if _lt >= 0.1 and not lights_off: _lt = 0.0; _assign_lights(F)
	if lights_off: for l in lights: l.visible = false
	var amp := FLICKER_A if bool(Settings.get_value("comfort", "fire_flicker")) else 0.0
	var n := _noise.get_noise_1d(_t) * 0.75 + _noise.get_noise_1d(_t * 1.6 + 40.0) * 0.25     # smooth, dominant < 3 Hz
	n = clampf(n * 1.6, -1.0, 1.0)
	for i in N_LIGHTS:
		var l: OmniLight3D = lights[i]
		if l.visible: l.light_energy = light_base[i] * (1.0 + amp * n)
	if lights[0].visible and light_base[0] > 0.0:                # sampled at 90 Hz (a headset's rate), whatever my frame rate
		if _ns < _t - 1.0: _ns = _t
		while _ns <= _t:
			energy_log.append(lights[0].light_energy / light_base[0]); _ns += 1.0 / 90.0
		if energy_log.size() > 1500: energy_log = energy_log.slice(energy_log.size() - 1500)

## the 4 lights → the most important fires (size ÷ distance to my head); fires within MERGE_M share one
func _assign_lights(F) -> void:
	var cam := get_viewport().get_camera_3d()
	var eye: Vector3 = cam.global_position if cam else Vector3.ZERO
	var cl: Array = []                                           # [pos·w sum, w sum, score]
	for id in F.E:
		var e: Dictionary = F.E[id]
		if int(e.state) != FIRE.BURNING or not is_instance_valid(e.p) or not e.p.visible: continue
		var c: Vector3 = F._centre(e); var w: float = maxf(e.ab.size.x * e.ab.size.z, 0.02) * F._grow(e)
		var hit := false
		for k in cl:
			if (k[0] / k[1]).distance_to(c) < MERGE_M: k[0] += c * w; k[1] += w; hit = true; break
		if not hit: cl.append([c * w, w, 0.0])
	for k in cl: k[2] = k[1] / maxf((k[0] / k[1]).distance_to(eye), 0.5)
	cl.sort_custom(func(a, b): return a[2] > b[2])
	for i in N_LIGHTS:
		var l: OmniLight3D = lights[i]
		if i < cl.size():
			l.visible = true; l.global_position = cl[i][0] / cl[i][1] + Vector3(0, 0.35, 0)
			light_base[i] = LIGHT_E * clampf(sqrt(cl[i][1] / 0.176), 0.4, 2.0)
		else:
			l.visible = false; light_base[i] = 0.0

# ---------------------------------------------------------------------------------------------------------- sounds
func _sfx(at: Vector3, kind: String, db: float) -> void:
	var a := AudioStreamPlayer3D.new(); a.stream = _stream(kind); a.volume_db = db; a.max_distance = 18.0; a.top_level = true
	a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(a); a.global_position = at; a.play()
	a.finished.connect(a.queue_free)

## procedural sounds (made once): crackle = soft noise bed + random pops (loops), whoosh = a noise swell, hiss = bright decaying noise
func _stream(kind: String) -> AudioStreamWAV:
	if not _streams.has(kind): _streams[kind] = _make_stream(kind)     # (only if the boot worker hasn't finished yet)
	return _streams[kind]

static func _make_stream(kind: String) -> AudioStreamWAV:
	var rate := 22050; var secs: float = {"crackle": 2.0, "whoosh": 0.6, "hiss": 0.9}[kind]
	var n := int(rate * secs); var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = hash(kind)
	var lp := 0.0; var pop := 0.0
	for i in n:
		var t := float(i) / rate; var w := rng.randf_range(-1.0, 1.0); var s := 0.0
		match kind:
			"crackle":
				lp = lerpf(lp, w, 0.08); s = lp * 0.25
				if rng.randf() < 0.0009: pop = rng.randf_range(0.5, 1.0)
				s += w * pop; pop *= 0.93
			"whoosh":
				lp = lerpf(lp, w, 0.15); s = lp * sin(PI * t / secs) * 0.9
			"hiss":
				s = w * 0.5 * exp(-t * 3.0)
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000.0))
	var st := AudioStreamWAV.new(); st.format = AudioStreamWAV.FORMAT_16_BITS; st.mix_rate = rate; st.data = data
	if kind == "crackle": st.loop_mode = AudioStreamWAV.LOOP_FORWARD; st.loop_end = n
	return st

# ---------------------------------------------------------------------------------------------------------- tests
const _PIPE := [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]
var _measuring := false
var worst_ms := 0.0
var frames := 0
var gpu_sum := 0.0
var cpu_sum := 0.0
static func compiles() -> int:
	var n := 0
	for k in _PIPE: n += RenderingServer.get_rendering_info(k)
	return n

## (tests) zero the frame stats; from now on measure the viewport's GPU/CPU render time
func stats_reset() -> void:
	if not _measuring: RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true); _measuring = true
	worst_ms = 0.0; frames = 0; gpu_sum = 0.0; cpu_sum = 0.0

func _frame_stats(delta: float) -> void:
	if not _measuring: return
	worst_ms = maxf(worst_ms, delta * 1000.0); frames += 1
	var vp := get_viewport().get_viewport_rid()
	gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(vp); cpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(vp)

var lights_off := false                ## (tests) the light pool A/B
func set_smoke_visible(on: bool) -> void:
	for id in fx: if fx[id].smoke: fx[id].smoke.visible = on

func state() -> Dictionary:
	var ls := []
	for i in N_LIGHTS: ls.append({"on": lights[i].visible, "base": snappedf(light_base[i], 0.001), "energy": snappedf(lights[i].light_energy, 0.001), "shadow": lights[i].shadow_enabled})
	return {"fx": fx.size(), "overlaid": overlaid.size(), "lights": ls, "ignites": ignites, "prewarm_done": prewarm_done,
		"compiles": compiles(), "compiles_by": _PIPE.map(func(k): return RenderingServer.get_rendering_info(k)), "worst_ms": snappedf(worst_ms, 0.01), "frames": frames, "gpu_ms": snappedf(gpu_sum / maxi(frames, 1), 0.001),
		"cpu_ms": snappedf(cpu_sum / maxi(frames, 1), 0.001), "fps": Engine.get_frames_per_second(),
		"smoke_fade": [smoke_mat.distance_fade_min_distance, smoke_mat.distance_fade_max_distance, int(smoke_mat.distance_fade_mode)],
		"flicker_on": bool(Settings.get_value("comfort", "fire_flicker")), "energy_log_n": energy_log.size()}

func energy_log_read(n: int) -> Array:
	return Array(energy_log.slice(maxi(0, energy_log.size() - n)))
