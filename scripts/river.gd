extends "res://scripts/water_tub.gd"
## THE RIVER (water-1105, docket W9 — Zeke 11-04 in the headset: the river "doesn't move like water", it HIDES your body,
## "you just sink"; he asked for the real big-water method, not the tub sim scaled up). City-local child of city_big.gd,
## origin = the middle of the channel BED, +X along the river (it flows toward +X), ±Z to the banks.
##
## HOW SHIPPED GAMES DO BIG WATER, and what this copies (research in the water_1105 report):
##  · SURFACE = analytic waves + flowing normal maps, never a sim. A few small GERSTNER waves (GPU Gems 1 ch. 1; Crest's /
##    UE Water's "animated waves" are the same idea, FFT-summed) move the vertices of the near tiles; the far tiles are flat.
##    The current is drawn with Valve's FLOW-MAP method (Vlachos, "Water Flow in Portal 2", SIGGRAPH 2010): two normal-map
##    layers advected along the flow, each restarting every CYCLE s half a cycle apart and cross-faded, so a current that
##    varies across the river (fast in the channel, still at the banks) never smears the texture. Foam where the water gets
##    shallow (the bank line) and round the bridge piers, from the bed profile we KNOW (mobile water: no depth texture).
##  · LOCAL INTERACTION = Crest's "interaction spheres" idea without its render-target sim: every swimmer, wading leg and
##    floating prop drops ripple RINGS (centre, birth time, strength) into a 16-slot list the surface shader sums
##    analytically; a moving thing leaves a trail of rings = a wake, and the rings drift with the current.
##  · BUOYANCY = the tub's Archimedes + quadratic drag + added mass + slamming (water_tub.gd), with the drag taken RELATIVE
##    TO THE CURRENT (UE's buoyancy component "river forces": downstream push), on the wave height at the prop. Applied by
##    whoever simulates the prop (the SERVER for anything nobody holds) — server-authoritative, nothing extra on the wire.
##  · SEE-THROUGH: a blended surface (Fresnel: clear looking down, mirror-like at grazing angles; from below, Snell's window
##    then total internal reflection), the bed darkened with depth, and UNDER the surface the camera gets a teal
##    distance fog (its own Environment, only while the eyes are under) — no screen-texture copy (vrgame-performance §2).
##  · SWIMMING = swim.gd (shared by the desktop player and movement_swim.gd in VR): you float with your eyes just above the
##    surface, stroke or steer, dive, and the current carries you; the banks are walkable slopes, so you walk out.
## Every wave/flow/phase is a pure function of the shared clock (CityKit.now()), so the server and every client agree.
const Kit := preload("res://scripts/city_kit.gd")

## the waves: [heading° from +X, wavelength m, amplitude m] — small: a city river with a breeze, not a sea
const WAVES := [[0.0, 6.0, 0.035], [28.0, 3.7, 0.02], [-38.0, 2.3, 0.012], [74.0, 9.5, 0.022]]
const STEEP := 0.55                        ## Gerstner Q (crest sharpness, 0 = sine)
const U_MAX := 0.8                         ## m/s — the current in the deep channel (a slow city river: 0.5–1 m/s)
const DEPTH_FULL := 3.0                    ## the current is full speed this deep (∝ √depth shallower: slack at the banks)
const END_FADE := 30.0                     ## m — the current dies out this close to the river's ends (no prop pile-up at the edge)
const CYCLE := 2.0                         ## s — the flow-map restart period
const RINGS := 16
const RING_LIFE := 3.0
const RING_SPEED := 0.85                   ## m/s — how fast a ripple ring spreads
const TILE := 67.0                         ## surface tile along X (near: 1 m grid + waves; far: 8 × 8, flat)
const NEAR_END := 110.0
## (waterhaze-1107, Zeke 11-06 23:02 "incredibly clear — unrealistic for a city river") the murk under the surface: a silty
## green-brown, ~0.6 m⁻¹ of camera fog (was 0.22 teal, ~10 m visibility) — matches the shader's colour seen from below
const UNDER_FOG := Color(0.15, 0.18, 0.10)
const UNDER_FOG_DENSITY := 0.45
const FAR_END := 700.0

var half_x := 335.0
var half_z := 40.0
## the bed, as the city built it (local y; node origin = the channel bed): distance d from the nearest bank edge →
## edge_y until d0, a slope to shelf_y at d1, the wading shelf to d2, a slope to chan_y (0) at d3, then the channel
var edge_y := 3.6
var shelf_y := 2.1
var chan_y := 0.0
var water_y := 3.0
var d0 := 0.25
var d1 := 4.85
var d2 := 10.0
var d3 := 17.25
var piers: Array = []                      ## Rect2 in local x, z: foam rings round them

var _mat_near: ShaderMaterial
var _mat_far: ShaderMaterial
var _wdir := []                            ## per wave: Vector4(dir.x, dir.z, k, amp)
var _omega := []
var _rings := []                           ## [Vector4(x, z, birth, strength)] local
var _ring_i := 0
var _src := {}                             ## interactor key -> [last emit pos (local), last emit time]
var _cam_env: Environment
var _env_cam: Camera3D
var underwater := false                    ## (tests) the local camera is under the surface
var tiles := 0                             ## (tests) surface meshes built
var live_rings := 0                        ## (tests) rings the shader draws this frame

func setup(c: Dictionary) -> void:
	for k in c: set(k, c[k])

func _ready() -> void:
	for w in WAVES:
		var a := deg_to_rad(float(w[0])); var k := TAU / float(w[1])
		_wdir.append(Vector4(cos(a), sin(a), k, float(w[2])))
		# deep-water dispersion ω = √(g k), plus the current carrying the wave train along
		_omega.append(sqrt(G * k) + k * cos(a) * U_MAX)
	for i in RINGS: _rings.append(Vector4(0, 0, -1000.0, 0.0))
	if DisplayServer.get_name() == "headless": return        # the server: physics only
	_build_surface()

# ================================================================ the shape of the water (CPU = the shader's maths)
## the bed height (local y) under local z
func bed_y(lz: float) -> float:
	var d := half_z - absf(lz)
	var y := lerpf(edge_y, shelf_y, clampf((d - d0) / (d1 - d0), 0.0, 1.0))
	return lerpf(y, chan_y, clampf((d - d2) / (d3 - d2), 0.0, 1.0))

func depth_local(lz: float) -> float:
	return maxf(water_y - bed_y(lz), 0.0)

## the clock every peer shares (the cranes / flying cars use the same one)
static func clock() -> float:
	return Kit.now()

## wave height above the still surface at local (x, z), time t; damped where it gets shallow
func wave_h(lx: float, lz: float, t: float) -> float:
	var damp := clampf(depth_local(lz) / 1.2, 0.0, 1.0)
	var h := 0.0
	for i in _wdir.size():
		var w: Vector4 = _wdir[i]
		h += w.w * sin(w.z * (w.x * lx + w.y * lz) - fmod(float(_omega[i]) * t, TAU))
	return h * damp

## the current (local, along +X): √depth across the river, dying out near the ends
func flow_local(lx: float, lz: float) -> Vector3:
	var u := U_MAX * sqrt(clampf(depth_local(lz) / DEPTH_FULL, 0.0, 1.0))
	u *= smoothstep(0.0, END_FADE, half_x - absf(lx))
	return Vector3(u, 0, 0)

func flow_at(p: Vector3) -> Vector3:
	var l := to_local(p)
	if not _inside_xz(l, 0.0): return Vector3.ZERO
	return global_basis * flow_local(l.x, l.z)

## world surface height at world point p (waves included); NAN off the river
func surface_y_at(p: Vector3, t := NAN) -> float:
	var l := to_local(p)
	if not _inside_xz(l, 0.0): return NAN
	if is_nan(t): t = clock()
	return to_global(Vector3(l.x, water_y + wave_h(l.x, l.z, t), l.z)).y

## the world height of the bed under p (tests, swimming: how far down can I dive)
func bed_y_at(p: Vector3) -> float:
	var l := to_local(p)
	return to_global(Vector3(l.x, bed_y(l.z), l.z)).y

## (Water.surface_at, vessels filling, puddles) the still surface
func surface_y() -> float:
	return to_global(Vector3(0, water_y, 0)).y

func _inside_xz(local: Vector3, margin: float) -> bool:
	return absf(local.x) < half_x + margin and absf(local.z) < half_z + margin

## swimming asks this: {surf, bed, flow} at a world point, or {} off the river
func water_info(p: Vector3) -> Dictionary:
	var l := to_local(p)
	if not _inside_xz(l, 0.0): return {}
	var t := clock()
	return {"surf": to_global(Vector3(l.x, water_y + wave_h(l.x, l.z, t), l.z)).y, "bed": to_global(Vector3(l.x, bed_y(l.z), l.z)).y,
		"flow": global_basis * flow_local(l.x, l.z)}

# ================================================================ buoyancy (the tub's physics on the river's surface)
func _physics_process(delta: float) -> void:
	var t := clock()
	for p in Impacts._active.values():
		if not is_instance_valid(p) or p.freeze or p.sleeping: continue
		var l := to_local(p.global_position)
		if not _inside_xz(l, 0.2): continue
		var surf_l := water_y + wave_h(l.x, l.z, t)
		if l.y - 0.5 > surf_l: continue
		var surf_y := to_global(Vector3(l.x, surf_l, l.z)).y
		var sub := _submerged(p, surf_y)
		var iid: int = p.get_instance_id()
		if sub[0] <= 0.0: _madd.erase(iid); continue
		# (splash2-1107) the entry splash: _splash_watch on every client (water_tub.gd), from the motion each one sees
		_water_force(p, sub, delta, global_basis * flow_local(l.x, l.z))

# ================================================================ ripples (visual, each client from what it sees)
## a ring at world point `at` (strength ~0.2 a hand, ~1 a body, up to 3 a hard splash)
func add_ring(at: Vector3, strength: float) -> void:
	var l := to_local(at)
	if not _inside_xz(l, 0.0): return
	_rings[_ring_i] = Vector4(l.x, l.z, fmod(clock(), 1000.0), clampf(strength, 0.05, 3.0))
	_ring_i = (_ring_i + 1) % RINGS

func _ripple(at: Vector3, k: float, _size: float) -> void:
	add_ring(at, 0.6 + 0.8 * k)

## a thing at the surface drops a ring every 0.4 m it travels (a wake) or every 0.7 s while it bobs
func _touch(key, at: Vector3, size: float, now: float) -> void:
	var l := to_local(at)
	if not _inside_xz(l, 0.0): return
	var surf := water_y + wave_h(l.x, l.z, now)
	if absf(l.y - surf) > maxf(size, 0.12): return             # not AT the surface (above it, or deep under)
	var s = _src.get(key)
	if s == null: _src[key] = [l, now]; add_ring(at, 0.4 + size); return
	var moved: float = Vector2(l.x - s[0].x, l.z - s[0].z).length()
	if moved > 0.4 or (now - float(s[1]) > 0.7 and absf(l.y - s[0].y) > 0.02):
		var spd := moved / maxf(now - float(s[1]), 0.05)
		add_ring(at, clampf(0.25 + 0.5 * spd, 0.2, 1.5) * clampf(size * 3.0, 0.4, 1.5))
		_src[key] = [l, now]

func _interactors(now: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var near := cam.global_position if cam else Vector3.INF
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("get_pose"):
		var pose: Dictionary = pl.get_pose()
		var head: Transform3D = pose.get("head", Transform3D())
		_touch("me", head.origin - Vector3(0, 0.15, 0), 0.25, now)          # my chin at the surface while I swim
		var feet := Vector3(head.origin.x, float(pose.get("floor", head.origin.y - 1.6)), head.origin.z)
		_touch("me_legs", Vector3(feet.x, surface_y(), feet.z) if feet.y < surface_y() and head.origin.y > surface_y() else Vector3.INF, 0.2, now)
		for side in ["left", "right"]:
			if pose.get(side) is Transform3D:
				_touch("me_" + side, (pose[side] as Transform3D).origin, 0.06, now)
				_hand_cross("me_" + side, (pose[side] as Transform3D).origin, now)
	for id in Net._remotes:
		var r = Net._remotes[id]
		if is_instance_valid(r) and r.get("_head") and (r._head as Node3D).global_position.distance_to(near) < 60.0:
			_touch(id, (r._head as Node3D).global_position - Vector3(0, 0.15, 0), 0.25, now)
			# (waterhaze-1107) THEIR splashes too: their hands are already synced (remote_avatar.gd interpolates them per frame),
			# so it's the same surface-crossing test on positions I already have — nothing new on the wire
			var hs = r.get("_hands")
			if hs is Array and (r._head as Node3D).global_position.distance_to(near) < SPLASH_NEAR:
				for i in (hs as Array).size():
					if is_instance_valid(hs[i]): _hand_cross("%s_h%d" % [id, i], (hs[i] as Node3D).global_position, now)
	for p in Impacts._active.values():
		if is_instance_valid(p) and (p as Node3D).global_position.distance_to(near) < 60.0:
			_touch(p.get_instance_id(), p.global_position, 0.5 * pow(maxf(_outer_volume(p), 1e-5), 1.0 / 3.0) + 0.04, now)

# ================================================================ SPLASHES (waterhaze-1107, Zeke 11-06 23:00 "hitting the water
## with my hand does not SPLASH"): a hand/limb going through the surface FAST throws spray (pooled GPU particles), a sound and a
## big ring, all scaled by its speed through the surface; a slow dip only ripples (_touch). BUDGETED: SPLASH_POOL particle
## systems reused round-robin (hidden when done: an idle pool draws nothing), at most SPLASH_PER_S a second for everyone
## together (a capped one still rings), one per hand per SPLASH_GAP. Each client splashes what IT sees: my hands + the remote
## players' synced hands within SPLASH_NEAR — no network traffic.
const SPLASH_MIN := 1.1                    ## m/s through the surface (going in); coming OUT needs 1.6× (a flick up throws spray too)
const SPLASH_POOL := 6                    ## (splash2-1107: = splash_fx.gd POOL; + its BIG systems for bodies / heavy things)
const SPLASH_PER_S := 8.0                  ## = splash_fx.gd PER_S: hands, things and bodies together (was 6, hands only)
const SPLASH_GAP := 0.15                   ## s between two splashes of the same hand
const SPLASH_NEAR := 40.0                  ## m: remote hands farther than this don't splash (on top of the 60 m interactor range)
const SPLASH_DROPS := 80                   ## particles per system at full strength (amount_ratio scales a gentle one down)
var splashes := 0                          ## (tests) splashes thrown
var splashes_capped := 0                   ## (tests) splashes the per-second budget refused (they still rang)
var last_splash := {}                      ## (tests) {at, speed, k, key}
var _sp_hand_prev := {}                       ## key -> [local pos, height over the surface, t]
var _sp_hand_last := {}                       ## key -> t of its last splash
static var _splash_wav: AudioStreamWAV

## a hand (or any limb point) at world `at`: did it just go through the surface, fast?
func _hand_cross(key: String, at: Vector3, now: float) -> void:
	var l := to_local(at)
	if not _inside_xz(l, 0.0): _sp_hand_prev.erase(key); return
	var above := l.y - (water_y + wave_h(l.x, l.z, now))
	var pv = _sp_hand_prev.get(key)
	_sp_hand_prev[key] = [l, above, now]
	if pv == null: return
	var dt: float = now - float(pv[2])
	if dt <= 0.0 or dt > 0.25 or (float(pv[1]) > 0.0) == (above > 0.0): return     # (a hitch, or no crossing)
	var v: Vector3 = (l - (pv[0] as Vector3)) / dt
	var into := above <= 0.0
	var speed := v.length()
	if speed < SPLASH_MIN * (1.0 if into else 1.6): return                         # a dip: _touch's ripple is enough
	if now - float(_sp_hand_last.get(key, -10.0)) < SPLASH_GAP: return
	_sp_hand_last[key] = now
	var f: float = float(pv[1]) / (float(pv[1]) - above)                         # where it went through
	var c: Vector3 = (pv[0] as Vector3).lerp(l, clampf(f, 0.0, 1.0))
	var at_w := to_global(Vector3(c.x, water_y + wave_h(c.x, c.z, now), c.z))
	hand_splash(at_w, speed * (1.0 if into else 0.6), global_basis * Vector3(v.x, 0, v.z), key)

## throw a splash at world `at` for a hit `speed` m/s (tests + shot.gd call it directly) → false if the budget refused it
## (splash2-1107) the pool, sound and budget are splash_fx.gd now — shared with things + bodies in every water body
func hand_splash(at: Vector3, speed: float, sweep := Vector3.ZERO, key := "") -> bool:
	var st: Dictionary = FX.strength(FX.HAND_KG, speed, 0.1, 1.2)               # (splashlook-1107) a flat slap's impact energy:
	var k: float = st.k                                                          #   1.1 m/s ≈ 0.17 … 3 m/s ≈ 0.45 … 5 m/s ≈ 0.85, never BIG
	add_ring(at, 0.7 + 2.3 * k)
	if not FX.throw(at, k, false, sweep, key): splashes_capped += 1; return false
	splashes += 1
	last_splash = {"at": at, "speed": snappedf(speed, 0.01), "k": snappedf(k, 0.01), "key": key}
	return true

## the sound, made once (splash_fx.gd plays it): a short broadband WHOOSH of water (filtered noise, fast attack, ~0.35 s
## decay) + three bubble "plinks" (Minnaert resonances: short sines gliding UP, 500–1400 Hz) — no asset needed
static func _splash_sound() -> AudioStreamWAV:
	if _splash_wav: return _splash_wav
	var rate := 22050; var n := int(rate * 0.6)
	var rng := RandomNumberGenerator.new(); rng.seed = 4242
	var vals := PackedFloat32Array(); vals.resize(n)
	var lp := 0.0; var lp2 := 0.0; var peak := 1e-6
	var plinks := [[0.03, 650.0, 1.0], [0.09, 980.0, 0.6], [0.16, 1350.0, 0.45]]
	for i in n:
		var t := float(i) / rate
		var w := rng.randf_range(-1.0, 1.0)
		lp += 0.45 * (w - lp); lp2 += 0.25 * (lp - lp2)
		var env := (1.0 - exp(-t * 400.0)) * exp(-t * 9.0)
		var v := (lp - 0.4 * lp2) * env * 1.4
		for pk in plinks:
			var dt: float = t - float(pk[0])
			if dt > 0.0 and dt < 0.08:
				var f: float = float(pk[1]) * (1.0 + 2.5 * dt)
				v += sin(TAU * f * dt) * exp(-dt * 55.0) * float(pk[2]) * 0.5
		vals[i] = v; peak = maxf(peak, absf(v))
	var data := PackedByteArray(); data.resize(n * 2)
	for i in n: data.encode_s16(i * 2, int(clampf(vals[i] / peak * 0.9, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new(); wav.format = AudioStreamWAV.FORMAT_16_BITS; wav.mix_rate = rate; wav.stereo = false
	wav.data = data
	_splash_wav = wav
	return wav

## (splash2-1107) the river's own surface + bed for the shared crossing test (water_tub.cross_in), and its rings
func surf_local(l: Vector3, now: float) -> float:
	return water_y + wave_h(l.x, l.z, now)
func bed_local(l: Vector3) -> float:
	return bed_y(l.z)
func _xring(at: Vector3, k: float, big: bool, _size: float) -> void:
	add_ring(at, (1.2 + 1.8 * k) if big else (0.5 + 1.8 * k))

## (waterhaze-1107) the FIRST splash compiled its particle + draw shaders in the frame it fired (a still's 6 frames after a
## slap took > the 0.9 s spray life: the spray was gone) — in VR a hitch on the first slap. So at load every pooled system
## (small AND big, splash_fx.gd) emits once, a few drops on the channel bed (under the murk): the compile is in the load.
var _sp_warm := false
func _splash_tick() -> void:
	if _sp_warm: return
	_sp_warm = true
	var pts := []
	for i in FX.POOL + FX.BIG: pts.append(to_global(Vector3(-half_x * 0.5 + i * 2.0, chan_y + 0.15, 0.0)))
	FX.prewarm(pts)

# ================================================================ the surface (clients)
func _build_surface() -> void:
	_mat_near = ShaderMaterial.new(); _mat_near.shader = _river_shader()
	_mat_far = ShaderMaterial.new(); _mat_far.shader = _mat_near.shader
	for m in [_mat_near, _mat_far]:
		if ResourceLoader.exists("res://textures/water_calm/nor.png"): m.set_shader_parameter("nor", load("res://textures/water_calm/nor.png"))
		m.set_shader_parameter("prof", Vector4(half_z, d0, d1, d2)); m.set_shader_parameter("prof2", Vector4(d3, edge_y, shelf_y, chan_y))
		m.set_shader_parameter("water_y", water_y); m.set_shader_parameter("half_x", half_x)
		m.set_shader_parameter("u_max", U_MAX); m.set_shader_parameter("depth_full", DEPTH_FULL); m.set_shader_parameter("end_fade", END_FADE)
		var wd := PackedVector4Array(); for w in _wdir: wd.append(w)
		m.set_shader_parameter("wdir", wd); m.set_shader_parameter("steep", STEEP)
		var pr := PackedVector4Array()
		for i in 4: pr.append(Vector4(piers[i].get_center().x, piers[i].get_center().y, piers[i].size.x * 0.5, piers[i].size.y * 0.5) if i < piers.size() else Vector4(0, 0, -1, -1))
		m.set_shader_parameter("piers", pr)
	_mat_far.set_shader_parameter("waves_on", 0.0); _mat_far.set_shader_parameter("lite", 1.0)
	var n := int(ceil(half_x * 2.0 / TILE))
	for i in n:
		var cx := -half_x + (i + 0.5) * (half_x * 2.0 / n)
		for far in [false, true]:
			var pm := PlaneMesh.new(); pm.size = Vector2(half_x * 2.0 / n, half_z * 2.0)
			pm.subdivide_width = 8 if far else int(pm.size.x) - 1; pm.subdivide_depth = 8 if far else int(pm.size.y) - 1
			var mi := MeshInstance3D.new(); mi.mesh = pm; mi.name = "RiverSurface%s%d" % ["Far" if far else "", i]
			mi.position = Vector3(cx, water_y, 0)
			mi.material_override = _mat_far if far else _mat_near
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 0.3
			if far: mi.visibility_range_begin = NEAR_END; mi.visibility_range_end = FAR_END
			else: mi.visibility_range_end = NEAR_END
			add_child(mi); Solid.decor(mi); tiles += 1
	_set_frame()

func _set_frame() -> void:
	for m in [_mat_near, _mat_far]: m.set_shader_parameter("to_river", Projection(global_transform.affine_inverse()))

var _frame_t := 0.0
func _process(delta: float) -> void:
	if _mat_near == null: return
	var now := clock()
	_frame_t -= delta
	if _frame_t <= 0.0: _frame_t = 2.0; _set_frame()
	var ph := Vector4.ZERO
	for i in mini(4, _omega.size()): ph[i] = fmod(float(_omega[i]) * now, TAU)
	var rl := PackedVector4Array(); var t1000 := fmod(now, 1000.0)
	for r in _rings:                                          # live rings first: the shader stops at nrings
		if r.w > 0.0 and fmod(t1000 - r.z + 1000.0, 1000.0) < RING_LIFE: rl.append(r)
	live_rings = rl.size()
	while rl.size() < RINGS: rl.append(Vector4(0, 0, -1000.0, 0.0))
	for m in [_mat_near, _mat_far]:
		m.set_shader_parameter("wphase", ph); m.set_shader_parameter("flow_t", t1000)
	_mat_near.set_shader_parameter("rings", rl); _mat_near.set_shader_parameter("nrings", live_rings)
	_interactors(now)
	_splash_watch(now)                                        # (splash2-1107) things + bodies going in fast
	_splash_tick()
	_underwater(now)

# ================================================================ under the surface: the camera's own fog
func _underwater(now: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var l := to_local(cam.global_position)
	var under := _inside_xz(l, 0.0) and l.y < water_y + wave_h(l.x, l.z, now) - 0.02 and l.y > bed_y(l.z) - 0.5
	if under and not underwater:
		var we := get_tree().get_first_node_in_group("world_environment") as WorldEnvironment
		if we == null: for n in get_tree().root.find_children("*", "WorldEnvironment", true, false): we = n; break
		var base: Environment = we.environment if we else null
		_cam_env = base.duplicate() if base else Environment.new()
		_cam_env.fog_enabled = true
		_cam_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		_cam_env.fog_density = UNDER_FOG_DENSITY                 # (waterhaze-1107) murky: half gone by ~1.5 m, nothing by ~6 m
		_cam_env.fog_light_color = UNDER_FOG
		_cam_env.fog_light_energy = 0.8
		_cam_env.fog_sun_scatter = 0.0
		_cam_env.fog_sky_affect = 1.0
		_cam_env.fog_height_density = 0.0
		_cam_env.fog_aerial_perspective = 0.0
		cam.environment = _cam_env; _env_cam = cam
	elif not under and underwater:
		if is_instance_valid(_env_cam) and _env_cam.environment == _cam_env: _env_cam.environment = null
		_env_cam = null
	underwater = under

func _exit_tree() -> void:
	if is_instance_valid(_env_cam) and _env_cam.environment == _cam_env: _env_cam.environment = null

const RIVER_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx, shadows_disabled;
uniform sampler2D nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform mat4 to_river;
uniform vec4 prof;          // half_z, d0, d1, d2
uniform vec4 prof2;         // d3, edge_y, shelf_y, chan_y
uniform float water_y;
uniform float half_x;
uniform float u_max;
uniform float depth_full;
uniform float end_fade;
uniform vec4 wdir[4];       // dir.x, dir.z, k, amp
uniform vec4 wphase;
uniform float steep;
uniform float waves_on = 1.0;
uniform float lite = 0.0;   // far tiles: one normal layer, no ripple rings (fill-rate: they cover most of the view)
uniform float flow_t;
uniform int nrings = 0;     // live rings, packed first
uniform vec4 rings[16];     // x, z, birth, strength (river-local)
uniform vec4 piers[4];      // centre x, z, half x, half z
uniform float murk = 1.3;   // (waterhaze-1107) absorption+scatter per metre of water (1/m): ~1.5 m visibility
uniform float murk_max = 0.6;
varying vec3 rl;
varying vec2 wslope;

float bed(float lz) {
	float d = prof.x - abs(lz);
	float y = mix(prof2.y, prof2.z, clamp((d - prof.y) / (prof.z - prof.y), 0.0, 1.0));
	return mix(y, prof2.w, clamp((d - prof.w) / (prof2.x - prof.w), 0.0, 1.0));
}

void vertex() {
	rl = (to_river * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float damp = clamp((water_y - bed(rl.z)) / 1.2, 0.0, 1.0) * waves_on;
	vec3 disp = vec3(0.0); vec2 s = vec2(0.0); float qs = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 w = wdir[i];
		float f = w.z * dot(w.xy, rl.xz) - wphase[i];
		float a = w.w * damp;
		disp.y += a * sin(f);
		disp.xz += steep * a * w.xy * cos(f);
		s += w.z * a * w.xy * cos(f);
		qs += steep * w.z * a * sin(f);
	}
	VERTEX += disp;
	rl += disp;
	wslope = s / max(1.0 - qs, 0.3);
	NORMAL = normalize(vec3(-wslope.x, 1.0, -wslope.y));
}

void fragment() {
	vec2 p = rl.xz;
	float depth = max(water_y - bed(rl.z), 0.0);
	float dist = length(VERTEX);
	float detail = 1.0 - smoothstep(25.0, 160.0, dist);              // far away: calmer (VR shimmer)
	// the current (along +X): Valve's two-phase flow map
	float u = u_max * sqrt(clamp(depth / depth_full, 0.0, 1.0)) * smoothstep(0.0, end_fade, half_x - abs(p.x));
	float jit = 0.25 * sin(p.x * 0.37 + p.y * 0.21) + 0.25 * sin(p.y * 0.53 - p.x * 0.11);
	float ph0 = fract(flow_t / 2.0 + jit);
	float ph1 = fract(ph0 + 0.5);
	float bl = abs(ph0 - 0.5) * 2.0;                                    // 1 when layer 0 restarts → show layer 1
	vec2 off0 = vec2(u * ph0 * 2.0, 0.0); vec2 off1 = vec2(u * ph1 * 2.0, 0.0);
	vec3 n0 = texture(nor, (p - off0) / 3.1).rgb * 2.0 - 1.0;
	vec3 n1 = texture(nor, (p - off1) / 3.1 + vec2(0.37, 0.71)).rgb * 2.0 - 1.0;
	vec2 nm = mix(n0.xy, n1.xy, bl) * 0.55;
	if (lite < 0.5 && detail > 0.0) {                                  // the fine layer, only up close
		vec3 m0 = texture(nor, (p - off0 * 1.3) / 1.15 + vec2(0.5, 0.2)).rgb * 2.0 - 1.0;
		vec3 m1 = texture(nor, (p - off1 * 1.3) / 1.15 + vec2(0.13, 0.9)).rgb * 2.0 - 1.0;
		nm += mix(m0.xy, m1.xy, bl) * 0.3 * detail;
	}
	vec2 s = wslope - nm * (0.35 + 0.65 * min(u / max(u_max, 0.01) + 0.4, 1.0)) * detail;
	// ripple rings (swimmers, legs, floating things): a damped wave packet spreading at 0.85 m/s, drifting with the current
	float ringfoam = 0.0;
	for (int i = 0; i < 16; i++) {
		if (i >= nrings || lite > 0.5 || dist > 40.0) break;
		vec4 r = rings[i];
		float age = mod(flow_t - r.z + 1000.0, 1000.0);
		if (age > 3.0 || r.w <= 0.0) continue;
		vec2 c = r.xy + vec2(u * age, 0.0);
		vec2 dv = p - c;
		float rr = length(dv);
		float front = 0.85 * age;
		float x = rr - front;
		float wdt = 0.22 + 0.12 * age;
		if (abs(x) > 3.0 * wdt) continue;
		float env = exp(-x * x / (wdt * wdt)) * exp(-1.2 * age) * r.w / (1.0 + 1.5 * rr);
		float g = 0.09 * 18.0 * cos(18.0 * x) * env;                 // d/dr of 0.09 env sin(18 x)
		s += g * dv / max(rr, 0.01);
		ringfoam += env * 0.5 * smoothstep(0.6, 0.0, age);
	}
	vec3 n = normalize(vec3(-s.x, 1.0, -s.y));
	// foam: the bank line (shallow water) and round the piers, broken up by the flowing texture
	float noise = mix(n0.z, n1.z, bl) * 0.5 + 0.5;
	float bank = 1.0 - smoothstep(0.05, 0.55, depth);
	float pf = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 pr = piers[i];
		if (pr.z < 0.0) continue;
		vec2 q = abs(p - pr.xy) - pr.zw;
		float dx = q.x > 0.0 && p.x > pr.x ? q.x * 0.3 : q.x;      // a longer tail downstream
		float sd = length(max(vec2(dx, q.y), 0.0));
		pf = max(pf, 1.0 - smoothstep(0.0, 1.6, sd));
	}
	float foam = smoothstep(0.5, 0.8, max(bank, pf) + (noise - 0.5) * 0.7) + min(ringfoam, 0.5);
	foam = clamp(foam, 0.0, 1.0);
	vec3 view_n = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	// (waterhaze-1107, Zeke 11-06: "INCREDIBLY CLEAR" for a city river; "darker the deeper") MURK: the water column absorbs +
	// scatters like a silty green-brown river (Beer-Lambert, ~1.5 m visibility) along the VIEW RAY: the path from the surface
	// down to the bed is depth / (how steeply I look down) — straight down over the shelf you still make out the bed, at a
	// glance or over the 3 m channel it's an opaque murky green. No depth texture (mobile water): the bed profile is known.
	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 vdir = normalize(wpos - INV_VIEW_MATRIX[3].xyz);
	float path = min(depth / max(-vdir.y, 0.12), 12.0);
	float trans = exp(-murk * path);                                   // how much of the bed survives the trip down + back
	vec3 shallow = vec3(0.21, 0.21, 0.11);                              // silt lit from above (green-brown)
	vec3 deep = vec3(0.035, 0.055, 0.035);                              // the column swallows the light: darker the deeper
	vec3 col = mix(shallow, deep, 1.0 - exp(-0.75 * depth));
	if (FRONT_FACING) {
		NORMAL = view_n;
		float cv = clamp(dot(view_n, VIEW), 0.0, 1.0);
		float fres = 0.02 + 0.98 * pow(1.0 - cv, 5.0);
		// capped at murk_max looking down: the shader only knows the BED's depth, not what's in between — a swimmer's body
		// 0.4 m under must still show through (Zeke 11-04 W9 "the water hides your body"; river_test V1); a glance is opaque
		ALPHA = mix(clamp(1.0 - trans, 0.12, murk_max), 0.97, fres);
	} else {                                                           // from under the water
		NORMAL = -view_n;
		float cv = clamp(dot(-view_n, VIEW), 0.0, 1.0);
		ALPHA = mix(0.40, 0.95, smoothstep(0.72, 0.6, cv));           // Snell's window (~48.6°), then total internal reflection
		col = vec3(0.15, 0.18, 0.10);                                   // = river.gd UNDER_FOG: the murk seen from inside
	}
	ALBEDO = mix(col, vec3(0.86, 0.9, 0.9), foam);
	ALPHA = max(ALPHA, foam * 0.92);
	ROUGHNESS = mix(0.04, 0.7, foam);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
"""
static var _rshd: Shader
static func _river_shader() -> Shader:
	if _rshd == null: _rshd = Shader.new(); _rshd.code = RIVER_SHADER
	return _rshd
