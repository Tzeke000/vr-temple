extends Node3D
## SPLASHES v2 (splash2-1107, Zeke 11-07 "SPLASHES for ITEMS" + bodies): ONE pooled splash effect for EVERY water body —
## the river, the tubs, the fountain basin. waterhaze-1107 built the pool inside river.gd for hands; this is that pool moved
## out so a thrown can, a dropped crate and a player cannonballing off the bank all draw from the same budget:
##  · SMALL systems (POOL × DROPS soft drops) for hands and small/slow things, BIG systems (BIG × BIG_DROPS, wider crown,
##    bigger drops, higher throw) for bodies and heavy/fast things. Reused round-robin, HIDDEN when their drops have
##    landed — an idle pool draws nothing.
##  · ONE budget for everyone: at most PER_S splashes a second (hands, things and bodies together). A refused splash still
##    gets its ring from the water body (cheap: a shader uniform).
##  · The sound: one procedural water splash (river.gd's), 3 small voices + 1 big voice (deeper, louder).
##  · PREWARM: every system emits once at load, a few drops where the caller says (under murk / under a floor) — so the
##    first splash never compiles its particle + draw shaders in its own frame (waterhaze-1107 measured > 0.9 s).
## LOOK (splashlook-1107, Zeke 11-07: "splashes that clearly READ as splashes" — in daylight a thrown block was a ring + 2
## drops, a cannonball a pale bluish mist): each system is now THREE cheap parts that share its life —
##  · DROPS: white, bright-cored, STRETCHED ALONG THEIR VELOCITY (axial billboards: fast drops streak, slow ones round up at
##    the top of their arc), arcing under gravity and fading as they fall back through the surface (no hard clip). Unshaded,
##    dimmed by the shared `city_lights` global, so they read by day AND at dusk without glowing at night.
##  · a CROWN: a thin open sheet (a 20-sided tube, no texture) that rises, flares, tears into fingers and holes, falls.
##    Bodies + heavy things get a tall one; a small thing / a hand slap a little one.
##  · a FOAM patch on the surface at the entry: lacy white that spreads and fades, + small secondary rings where the big
##    drops land (all in one flat quad's shader — no extra draws per ring).
## The DECISION + the budget run everywhere (the server and headless tests count them); particles only on clients.
## Each client splashes what IT sees (its own hands/body + other players' and props' synced motion): no network traffic.
const PER_S := 8.0                 ## splashes / s for everyone together (waterhaze-1107 hands-only: 6)
const POOL := 6
const BIG := 2
const DROPS := 110
const BIG_DROPS := 340
const CROWN_MIN_K := 0.25          ## a small splash this strong or more gets its little crown (a hand slap ≈ 0.7)

static var tokens := PER_S
static var tok_ms := 0
static var thrown := 0             ## (tests) splashes thrown, all water bodies
static var capped := 0             ## (tests) refused by the budget
static var thrown_big := 0         ## (tests)
static var last := {}              ## (tests) {at, k, big, key}
static var _fx: Node3D             ## the one holder node (clients), under the root: it outlives a world change

var _small: Array[GPUParticles3D] = []
var _big: Array[GPUParticles3D] = []
var _end := {}                     ## system -> msec its last drop has landed (→ hidden)
var _ns := 0
var _nb := 0
var _snd: Array[AudioStreamPlayer3D] = []
var _snd_big: AudioStreamPlayer3D
var _ni := 0
static var _drop_sh: Shader
static var _crown_sh: Shader
static var _foam_sh: Shader
var _crown := {}                   ## system -> MeshInstance3D (its crown sheet)
var _foam := {}                    ## system -> MeshInstance3D (its foam patch)
var _t0 := {}                      ## system -> msec it was thrown (the crown + foam age)
var _dur := {}                     ## system -> [crown s, foam s]

## ---- HOW BIG (splashlook-1107, Zeke 11-07: size must come from the thing's SIZE AND MASS, grounded in real splash physics)
## The cavity a thing punches into water grows until its potential energy ≈ the impact energy that went in. In the gravity
## regime a hemispherical crater of radius R costs ≈ ρ g π R⁴ / 4 (lifting its water by ~R/2), so
##     E = ½ m v²   →   R = s · (4 E / (π ρ g))^¼     (the ¼-power energy law of Engel 1966 / Leng 2001 for pool craters)
## and the crown + Worthington jet + spray all scale with that R (Truscott, Epps & Belden 2014, "Water entry of
## projectiles", Annu. Rev. Fluid Mech. 46: splash = crown film, cavity, jet). s = the entry face: a FLAT face slams
## (von Kármán 1929: slamming pressure ∝ ρ v² on the wetted flat area) and throws more spray — boxes ×1.15, a hand slap
## ×1.2; round 1.0. R never goes below half the thing's own size (it has to make room for itself).
## Reference points (s = 1): a body 75 kg at 7.5 m/s → R ≈ 0.72 m (full BIG), a 12 kg crate at 4 m/s → 0.38 m (BIG),
## a full can 0.35 kg at 5 m/s → 0.15 m (small), an empty can 0.02 kg → 0.08 m, a hand slap 0.5 kg at 3 m/s → 0.16 m.
## BIG = R ≥ R_BIG; k is 0…1 WITHIN its class (small: R 0.04…R_BIG, big: 0.2…R_FULL) and is capped at 1.
const RHO := 1000.0
const R_BIG := 0.3                 ## m: from here up a splash uses a BIG system (crown sheet + big drops)
const R_FULL := 0.72               ## m: a full-strength big splash (a cannonball)
const BODY_KG := 75.0              ## a player (we don't sync body mass; every avatar is a person)
const HAND_KG := 0.5               ## a hand + forearm's effective mass in a slap
const FALLBACK_DENSITY := 400.0    ## kg/m³ when a caller knows only the size (a mix of wood / hollow things)

## → {r: crater radius m, k: 0…1 in its class, big}
static func strength(mass_kg: float, speed: float, size_m: float, face := 1.0) -> Dictionary:
	var e := 0.5 * maxf(mass_kg, 0.001) * speed * speed
	var r := maxf(face * pow(4.0 * e / (PI * RHO * 9.8), 0.25), 0.5 * size_m)
	var big := r >= R_BIG
	var k := clampf((r - 0.2) / (R_FULL - 0.2), 0.15, 1.0) if big else clampf((r - 0.04) / (R_BIG - 0.04), 0.1, 1.0)
	return {"r": r, "k": k, "big": big}

## a thing's entry face: a box (flat sides) slams, round things don't
static func face_of(body: Node) -> float:
	if body == null: return 1.0
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape:
			return 1.15 if (c as CollisionShape3D).shape is BoxShape3D else 1.0
	return 1.0

## spend one splash from the budget (false = over PER_S this second)
static func take() -> bool:
	var ms := Time.get_ticks_msec()
	tokens = minf(PER_S, tokens + float(ms - tok_ms) * 0.001 * PER_S); tok_ms = ms
	if tokens < 1.0: capped += 1; return false
	tokens -= 1.0
	return true

## throw a splash at world `at`: k 0…1 its strength, big = a body / heavy thing; sweep = horizontal motion (spray leans
## forward). → false if the budget refused it (the caller still rings its water)
static func throw(at: Vector3, k: float, big := false, sweep := Vector3.ZERO, key := "") -> bool:
	if not take(): return false
	thrown += 1
	if big: thrown_big += 1
	last = {"at": at, "k": snappedf(k, 0.01), "big": big, "key": key}
	var h := holder()
	if h and h.is_inside_tree(): h._emit(at, clampf(k, 0.0, 1.0), big, sweep)   # (its first frame: not yet in the tree)
	return true

## the pool (clients only; null on the server / headless)
static func holder() -> Node3D:
	if is_instance_valid(_fx): return _fx
	if DisplayServer.get_name() == "headless": return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return null
	var h: Node3D = load("res://scripts/splash_fx.gd").new(); h.name = "SplashFX"
	h._build()
	# DEFERRED: the first caller is often a water body's _ready inside the world's build (root busy setting up children:
	# a direct add_child fails and the pool never enters the tree — measured: every splash emitted into nothing)
	tree.root.add_child.call_deferred(h)
	_fx = h
	return h

## emit every system once at `points` (world; e.g. a channel bed under murky water): the shaders compile during the load
static var warmed := false
static func prewarm(points: Array) -> void:
	if warmed: return                                          # once per run: the pipelines stay compiled
	var h := holder()
	if h == null or points.is_empty(): return
	warmed = true
	h._warm_pts = points
	if h.is_inside_tree(): h._warm()

var _warm_pts := []
func _ready() -> void:
	if not _warm_pts.is_empty(): _warm()

func _warm() -> void:
	var all: Array = _small + _big
	for i in all.size():
		var p: GPUParticles3D = all[i]
		p.amount_ratio = 0.05; p.global_position = _warm_pts[i % _warm_pts.size()]
		p.visible = true; p.restart(); p.emitting = true
		_set_surf(p, _warm_pts[i % _warm_pts.size()].y)
		_extras(p, _warm_pts[i % _warm_pts.size()], 0.2, i >= _small.size(), true)
		_end[p] = float(Time.get_ticks_msec()) + 1500.0
	_warm_pts = []

func _build() -> void:
	for i in POOL: _small.append(_system(false, i))
	for i in BIG: _big.append(_system(true, i))
	for i in 4:
		var a := AudioStreamPlayer3D.new(); a.stream = load("res://scripts/river.gd")._splash_sound()
		a.unit_size = 4.0 if i == 3 else 2.5; a.max_distance = 45.0 if i == 3 else 30.0
		if AudioServer.get_bus_index("SFX") >= 0: a.bus = "SFX"
		add_child(a)
		if i == 3: _snd_big = a
		else: _snd.append(a)

func _system(big: bool, i: int) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.name = ("Big%d" if big else "Splash%d") % i
	p.amount = BIG_DROPS if big else DROPS; p.lifetime = 1.4 if big else 0.95
	p.one_shot = true; p.explosiveness = 0.85 if big else 0.9; p.emitting = false
	p.local_coords = false; p.visible = false
	p.visibility_aabb = AABB(Vector3(-3, -1.5, -3), Vector3(6, 5, 6)) if big else AABB(Vector3(-1.5, -1.0, -1.5), Vector3(3.0, 2.5, 3.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -9.8, 0); pm.damping_min = 0.2; pm.damping_max = 0.6
	pm.scale_min = 0.5; pm.scale_max = 1.6
	pm.particle_flag_align_y = true                                          # the drop's Y = its velocity (the shader streaks along it)
	var sv := CurveXYZTexture.new()                                         # …and its Y scale grows with speed: 1× at rest → 2.2× at 5 m/s
	var cx := Curve.new(); cx.add_point(Vector2(0, 1)); cx.add_point(Vector2(1, 1))
	var cy := Curve.new(); cy.max_value = 3.0; cy.add_point(Vector2(0, 1)); cy.add_point(Vector2(1, 2.2))
	sv.curve_x = cx; sv.curve_y = cy; sv.curve_z = cx
	pm.scale_over_velocity_min = 0.0; pm.scale_over_velocity_max = 5.0; pm.scale_over_velocity_curve = sv
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP; pm.emission_ring_inner_radius = 0.0; pm.emission_ring_height = 0.0
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT   # a tub's DropsMerge box: drops fall back IN
	p.collision_base_size = 0.01
	var fade := Gradient.new(); fade.set_color(0, Color(1, 1, 1, 1.0)); fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.7, Color(1, 1, 1, 0.95))                               # full until late: they fade as they fall back
	var ft := GradientTexture1D.new(); ft.gradient = fade; pm.color_ramp = ft
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.06, 0.06) if big else Vector2(0.034, 0.034)
	q.material = _mat(_drop_shader(), 3)                                    # (one shader: one pipeline; own material = its surface y)
	p.draw_pass_1 = q
	add_child(p)
	# the crown sheet: an open tube; the shader shapes, flares, tears and fades it
	var cm := CylinderMesh.new(); cm.top_radius = 1.0; cm.bottom_radius = 1.0; cm.height = 1.0
	cm.radial_segments = 20; cm.rings = 3; cm.cap_top = false; cm.cap_bottom = false
	var cr := MeshInstance3D.new(); cr.name = p.name + "Crown"; cr.mesh = cm; cr.visible = false
	cr.material_override = _mat(_crown_shader(), 2); cr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cr.custom_aabb = AABB(Vector3(-2.5, -0.5, -2.5), Vector3(5, 4, 5))
	add_child(cr); _crown[p] = cr
	# the foam patch (+ secondary rings): a flat quad on the surface
	var fm := QuadMesh.new(); fm.size = Vector2(2, 2); fm.orientation = PlaneMesh.FACE_Y
	var fo := MeshInstance3D.new(); fo.name = p.name + "Foam"; fo.mesh = fm; fo.visible = false
	fo.material_override = _mat(_foam_shader(), 1); fo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fo); _foam[p] = fo
	return p

static func _mat(sh: Shader, prio: int) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = sh; m.render_priority = prio
	return m

func _set_surf(p: GPUParticles3D, y: float) -> void:
	((p.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("surf_y", y)

## place + start this system's crown + foam (k 0…1; warm = a quick hidden compile pass)
func _extras(p: GPUParticles3D, at: Vector3, k: float, big: bool, warm := false) -> void:
	var cr: MeshInstance3D = _crown[p]; var fo: MeshInstance3D = _foam[p]
	var crown := big or k >= CROWN_MIN_K or warm
	var r0: float = (0.22 + 0.3 * k) if big else (0.05 + 0.07 * k)            # crown radius at the surface, m
	var hm: float = (0.35 + 0.95 * k) if big else (0.05 + 0.2 * k)            # its top height, m (cannonball ≈ 1.3 m, slap ≈ 0.2 m)
	var dc: float = (0.75 + 0.25 * k) if big else (0.38 + 0.12 * k)           # its life, s
	var df: float = (1.8 + 0.8 * k) if big else (0.8 + 0.6 * k)               # the foam's life, s
	var fr: float = (1.0 + 1.2 * k) if big else (0.18 + 0.45 * k)             # the foam quad's half size, m (secondary rings inside it)
	var seed := randf() * 100.0
	cr.visible = crown
	if crown:
		cr.global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, -0.04, 0))
		var cmt := cr.material_override as ShaderMaterial
		cmt.set_shader_parameter("r0", r0); cmt.set_shader_parameter("hmax", hm); cmt.set_shader_parameter("seed", seed)
		cmt.set_shader_parameter("age", 0.0); cmt.set_shader_parameter("big", 1.0 if big else 0.0)
	fo.visible = true
	fo.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3(fr, 1, fr)), at + Vector3(0, 0.012, 0))
	var fmt := fo.material_override as ShaderMaterial
	fmt.set_shader_parameter("seed", seed); fmt.set_shader_parameter("age", 0.0); fmt.set_shader_parameter("k", k)
	fmt.set_shader_parameter("core", clampf((r0 * 1.6 + 0.04) / fr, 0.1, 0.8)); fmt.set_shader_parameter("rings", 1.0 if big or k > 0.45 else 0.0)
	_t0[p] = Time.get_ticks_msec(); _dur[p] = [0.12 if warm else dc, 0.12 if warm else df]

func _emit(at: Vector3, k: float, big: bool, sweep: Vector3) -> void:
	var p: GPUParticles3D
	if big: p = _big[_nb]; _nb = (_nb + 1) % _big.size()
	else: p = _small[_ns]; _ns = (_ns + 1) % _small.size()
	var pm := p.process_material as ParticleProcessMaterial
	var sw := sweep.normalized() if sweep.length() > 0.3 else Vector3.ZERO      # a slap / throw that sweeps: spray FORWARD
	pm.direction = (Vector3.UP + sw * (0.3 if big else 0.5)).normalized()
	if big:                                                                   # a CROWN of drops off the sheet's rim: up and out
		pm.spread = lerpf(14.0, 22.0, k)
		pm.initial_velocity_min = 1.8 + 2.4 * k; pm.initial_velocity_max = 3.0 + 3.6 * k   # ~0.6 → ~2.6 m of spray
		pm.emission_ring_radius = 0.22 + 0.3 * k
		pm.scale_min = 0.5; pm.scale_max = lerpf(1.5, 2.3, k)                     # a body throws big drops + clumps, not mist
	else:
		pm.spread = lerpf(24.0, 36.0, k)
		pm.initial_velocity_min = 0.9 + 1.4 * k; pm.initial_velocity_max = 1.7 + 3.0 * k   # a hand slap ≈ 0.6 m up, not a geyser
		pm.emission_ring_radius = 0.05 + 0.07 * k
		pm.scale_min = 0.6; pm.scale_max = lerpf(1.6, 2.6, k)
	p.amount_ratio = lerpf(0.4 if big else 0.35, 1.0, k)
	p.global_position = at + Vector3(0, 0.02, 0)
	_set_surf(p, at.y)
	p.visible = true
	p.restart(); p.emitting = true
	_extras(p, at, k, big)
	_end[p] = float(Time.get_ticks_msec()) + maxf(p.lifetime + 0.3, float(_dur[p][1])) * 1000.0
	var a: AudioStreamPlayer3D
	if big: a = _snd_big
	else: a = _snd[_ni % _snd.size()]; _ni += 1
	a.global_position = at
	a.volume_db = linear_to_db(0.25 + 0.75 * k) + (3.0 if big else -2.0)
	a.pitch_scale = randf_range(0.9, 1.1) * (lerpf(0.85, 0.6, k) if big else lerpf(1.2, 0.85, k))   # a body is deep: a "whump"
	a.play()

func _process(_d: float) -> void:
	var ms := float(Time.get_ticks_msec())
	for p in _end:
		if not (p as GPUParticles3D).visible: continue
		if ms > float(_end[p]):
			p.visible = false; p.emitting = false; _crown[p].visible = false; _foam[p].visible = false; continue
		var age := (ms - float(_t0.get(p, ms))) * 0.001
		var cr: MeshInstance3D = _crown[p]; var fo: MeshInstance3D = _foam[p]
		if cr.visible:
			if age > float(_dur[p][0]): cr.visible = false
			else: (cr.material_override as ShaderMaterial).set_shader_parameter("age", age / float(_dur[p][0]))
		if fo.visible:
			if age > float(_dur[p][1]): fo.visible = false
			else: (fo.material_override as ShaderMaterial).set_shader_parameter("age", age / float(_dur[p][1]))

## (tests) systems drawn right now
func live() -> int:
	var n := 0
	for p in _small + _big: if p.visible: n += 1
	return n

## the drops: a velocity-aligned soft billboard (Y = the drop's velocity, its Y scale = its speed), white with a bright core,
## fading over the last few cm above the surface they fell from (soft — no hard clip line where they go back in)
static func _drop_shader() -> Shader:
	if _drop_sh == null:
		_drop_sh = Shader.new(); _drop_sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
global uniform float city_lights;
uniform float surf_y = -1000.0;
varying float wy;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	vec3 ay = MODEL_MATRIX[1].xyz; float sy = length(ay);
	ay = sy > 1e-5 ? ay / sy : vec3(0.0, 1.0, 0.0);
	vec3 toc = normalize(CAMERA_POSITION_WORLD - c);
	vec3 ax = cross(ay, toc); float la = length(ax);
	ax = la > 1e-3 ? ax / la : INV_VIEW_MATRIX[0].xyz;
	vec3 wp = c + ax * VERTEX.x * sx + ay * VERTEX.y * max(sy, sx);
	wy = wp.y;
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(toc, 0.0)).xyz;
}
void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float r = length(d);
	float core = 1.0 - smoothstep(0.0, 0.6, r);
	float lit = mix(1.0, 0.38, clamp(city_lights, 0.0, 1.0));
	ALBEDO = mix(vec3(0.78, 0.86, 0.9), vec3(1.0), core) * lit * COLOR.rgb;
	ALPHA = (1.0 - smoothstep(0.35, 1.0, r)) * (0.5 + 0.5 * core) * COLOR.a * smoothstep(surf_y - 0.05, surf_y + 0.03, wy);
}
"""
	return _drop_sh

## the crown: an open tube (y −0.5…0.5) shaped by `age` 0…1 — rises fast, flares outward, its rim tears into fingers and the
## sheet into holes as it thins, then it falls and fades. Thin = see-through, the rim thicker + brighter.
static func _crown_shader() -> Shader:
	if _crown_sh == null:
		_crown_sh = Shader.new(); _crown_sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
global uniform float city_lights;
uniform float age = 0.0;
uniform float r0 = 0.3;
uniform float hmax = 1.0;
uniform float seed = 0.0;
uniform float big = 1.0;
varying float hn;
varying float ang;
float h1(float x) { return fract(sin(x * 127.1 + seed * 13.7) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h1(i), h1(i + 1.0), f); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 7.3) * 43758.5453); }
float n2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y); }
void vertex() {
	hn = VERTEX.y + 0.5;
	ang = atan(VERTEX.z, VERTEX.x) / 6.2831853 + 0.5;
	float t = age;
	float rise = 1.0 - pow(1.0 - min(t / 0.32, 1.0), 2.0);          // up fast (≈ a third of its life)…
	float fall = smoothstep(0.5, 1.0, t);                             // …then slumps back
	float lump = 0.75 + 0.5 * n1(ang * 9.0);                          // an uneven rim
	float h = hmax * rise * (1.0 - 0.7 * fall) * lump;
	float r = r0 * (1.0 + 0.9 * t) * (1.0 + (0.55 + 0.4 * big) * hn * hn * (0.6 + 0.4 * rise));   // flares out toward the rim
	VERTEX = vec3(VERTEX.x * r, hn * h, VERTEX.z * r);
}
void fragment() {
	float t = age;
	float edge = 1.0 - (0.15 + 0.5 * t) * n1(ang * 31.0 + 3.0);      // the rim tears into fingers, deeper as it ages
	float rim = smoothstep(edge - 0.25, edge, hn) * (1.0 - smoothstep(edge - 0.02, edge, hn));
	float body = 1.0 - smoothstep(edge - 0.02, edge, hn);
	float holes = smoothstep(t * 1.3 - 0.2, t * 1.3, n2(vec2(ang * 22.0, hn * 4.0)));   // the sheet breaks up
	float a = (0.26 * body + 0.6 * rim) * holes * (1.0 - smoothstep(0.65, 1.0, t)) * smoothstep(0.0, 0.08, hn);
	float lit = mix(1.0, 0.38, clamp(city_lights, 0.0, 1.0));
	ALBEDO = mix(vec3(0.8, 0.88, 0.92), vec3(1.0), rim) * lit;
	ALPHA = clamp(a, 0.0, 1.0);
}
"""
	return _crown_sh

## the foam: a quad (−1…1 in its UV disk) on the surface — lacy white foam spreading from the entry (`core` = its radius share)
## and fading over `age` 0…1; + up to 6 small rings where the bigger drops land (rings = 1), born ~0.3–0.6 of the way in
static func _foam_shader() -> Shader:
	if _foam_sh == null:
		_foam_sh = Shader.new(); _foam_sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
global uniform float city_lights;
uniform float age = 0.0;
uniform float k = 1.0;
uniform float seed = 0.0;
uniform float core = 0.4;
uniform float rings = 1.0;
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 7.3) * 43758.5453); }
float n2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y); }
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float t = age;
	float rf = core * (0.7 + 0.6 * sqrt(t));                                         // spreads
	float bl = n2(p * 5.0 / max(core, 0.1)) * 0.6 + n2(p * 13.0 / max(core, 0.1)) * 0.4;  // blotchy + lacy
	float foam = 1.0 - smoothstep(rf * 0.55, rf, r + (bl - 0.5) * rf * 0.6);
	foam *= smoothstep(0.15 + 0.45 * t, 0.45 + 0.4 * t, bl + 0.35 * (1.0 - r / max(rf, 1e-3)));   // tears open as it fades
	float a = foam * pow(1.0 - t, 1.2) * 0.95;
	if (rings > 0.5) {
		for (int i = 0; i < 6; i++) {
			float fi = float(i);
			float bt = 0.18 + 0.22 * h2(vec2(fi, 1.0));
			float ra = t - bt;
			if (ra > 0.0 && ra < 0.3) {
				float an = 6.2831853 * h2(vec2(fi, 2.0)); float dd = mix(core * 1.4, 0.9, h2(vec2(fi, 3.0)));
				vec2 c = vec2(cos(an), sin(an)) * dd;
				float rr = ra / 0.3 * 0.12;
				float w = 0.018;
				a += exp(-pow((length(p - c) - rr) / w, 2.0)) * (1.0 - ra / 0.3) * 0.7;
			}
		}
	}
	float lit = mix(1.0, 0.38, clamp(city_lights, 0.0, 1.0));
	ALBEDO = vec3(0.95, 0.97, 0.98) * lit;
	ALPHA = clamp(a, 0.0, 0.95) * (1.0 - smoothstep(0.85, 1.0, r));
}
"""
	return _foam_sh
