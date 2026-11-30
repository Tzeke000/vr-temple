extends RefCounted
## FIRE-POWER LOOKS (fire-1112 look pass, list: VR-241; Zeke 11-12 "make it look more realistic") — what fire_casts.gd
## and the rig DRAW for palm fireballs, megas, jets, burning fists and bursts. Looks only: no gameplay reads any of this.
## HOW REAL-TIME FIRE IS DONE (research → state/helpers/firelook_1112.full.md): a fireball/flame = (1) a white-hot CORE you
## can't see into (a mesh with scrolled 3-D noise, edges soft by view angle: fire_core.gdshader), (2) a churning BODY of
## FLIPBOOK particles — frames of a real fluid sim (Unity Labs CC0 Houdini sheets, assets/fx/fire_power/ASSETS.md), frames
## blended, quads facing the HEAD CENTRE (both eyes see one quad: fire_flipbook.gdshaderinc), world-space so a moving
## hand / flying ball leaves a trail, (3) EMBERS (tiny rising sparks), (4) SMOKE where the flame dies (jets, bursts),
## (5) LIGHT on the surroundings (a pool of 2, smooth flicker < 3 Hz). NOT done on purpose: heat-haze / screen distortion
## (a screen-space read per eye: costly on the 3060 and the two eyes disagree), soft-particle depth fade (needs the depth
## texture on Mobile — a per-eye pass we don't pay for; flames live in the air, near_fade covers the palm).
## PHOTOSENSITIVITY (Zeke's rule, StrobeComfort): flame brightness moves in SPACE (noise, frames), never as one global
## pulse; bursts SWELL in over ≥ StrobeComfort.OFF_RISE_S; lights flicker by smooth noise at 1.7 Hz, ±15 % (off in
## Settings ▸ Comfort ▸ Fire flicker).
## THE PUDDLE-LAG RULE (fire_fx.gd): shaders + materials are built ONCE (build()) and drawn once (prewarm()) — per look
## only nodes + process-material COPIES (same shader: no pipeline compile at the first cast).
## BUDGET (3060 PCVR): palm ball 3 draws (core + body + embers) ≤ 20 quads; jet 4 draws ≤ 44+15+18 quads (4 hands);
## burst ≤ 3 draws ≤ 6 big quads (OVERDRAW is the cost: xr/renderbudget temple_fire); everything culls by its visibility AABB; nothing casts shadows.
const StrobeComfort := preload("res://scripts/strobe_comfort.gd")
const SHEET_BALL := "res://assets/fx/fire_power/fireball_8x8.png"
const SHEET_FLAME := "res://assets/fx/fire_power/flame_16x4.png"
const SHEET_BOOM := "res://assets/fx/fire_power/explosion_5x5.png"
const BURST_RISE_S := 0.36                 ## ≥ StrobeComfort.OFF_RISE_S (checked in build())
const LIGHT_FLICKER_HZ := 1.7
const LIGHT_FLICKER_A := 0.15

static var mats := {}                      ## name → Material (built once)
static var pms := {}                       ## name → ParticleProcessMaterial (built once; looks use COPIES)
static var built := false
static var looks_made := 0                 ## tests/perf: looks built since boot

static func _grad(cols: Array, offs: Array) -> GradientTexture1D:
	var g := Gradient.new(); g.offsets = PackedFloat32Array(offs); g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new(); t.gradient = g; t.width = 128
	return t

static func _curve(pts: Array, mx := 2.0) -> CurveTexture:
	var c := Curve.new(); c.max_value = mx
	for v in pts: c.add_point(v)
	var t := CurveTexture.new(); t.curve = c
	return t

static func _flip(sheet: String, frames: Vector2, add := true, upright := false, ramp: GradientTexture1D = null, gain := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/fire_flipbook_add.gdshader" if add else "res://scripts/fire_flipbook_mix.gdshader")
	m.set_shader_parameter("sheet", load(sheet))
	m.set_shader_parameter("frames", frames)
	m.set_shader_parameter("upright", 1.0 if upright else 0.0)
	m.set_shader_parameter("gain", gain)
	if ramp:
		m.set_shader_parameter("ramp", ramp); m.set_shader_parameter("ramp_amt", 1.0)
	return m

static func _core(hot: Color, warm: Color, flow: Vector3, along := false, gain := 1.0, scale := 3.0) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://scripts/fire_core.gdshader")
	m.set_shader_parameter("hot", hot); m.set_shader_parameter("warm", warm); m.set_shader_parameter("flow", flow)
	m.set_shader_parameter("along", 1.0 if along else 0.0); m.set_shader_parameter("gain", gain)
	m.set_shader_parameter("noise_scale", scale)
	return m

## a process material: emission sphere (looks set the radius on their copy), anim over the lifetime, random start frame
static func _pm(dir: Vector3, spread: float, vel: Vector2, grav: Vector3, scl: Vector2, cols: Array, offs: Array, curve: Array,
		damp := Vector2(0.5, 1.0), anim_off := Vector2(0.0, 0.6), anim_speed := Vector2(1.0, 1.0)) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 0.02
	pm.direction = dir; pm.spread = spread; pm.initial_velocity_min = vel.x; pm.initial_velocity_max = vel.y
	pm.gravity = grav; pm.damping_min = damp.x; pm.damping_max = damp.y; pm.scale_min = scl.x; pm.scale_max = scl.y
	pm.angle_min = -180.0; pm.angle_max = 180.0
	pm.anim_offset_min = anim_off.x; pm.anim_offset_max = anim_off.y
	pm.anim_speed_min = anim_speed.x; pm.anim_speed_max = anim_speed.y
	pm.color_ramp = _grad(cols, offs)
	if not curve.is_empty(): pm.scale_curve = _curve(curve)
	return pm

static func build() -> void:
	if built: return
	built = true
	assert(BURST_RISE_S >= StrobeComfort.OFF_RISE_S)
	var blue := _grad([Color(0.05, 0.1, 0.4), Color(0.25, 0.5, 1.0), Color(0.8, 0.92, 1.0)], [0.0, 0.55, 1.0])
	mats.ball = _flip(SHEET_BALL, Vector2(8, 8), true, false, null, 1.25)
	mats.ball_blue = _flip(SHEET_BALL, Vector2(8, 8), true, false, blue, 0.9)
	mats.flame = _flip(SHEET_FLAME, Vector2(16, 4), true, true, null, 1.5)
	mats.jet = _flip(SHEET_BALL, Vector2(8, 8), true, false, null, 1.1)
	mats.boom = _flip(SHEET_BOOM, Vector2(5, 5), false, false, null, 1.0)
	mats.core = _core(Color(1.0, 0.96, 0.82), Color(1.0, 0.5, 0.1), Vector3(0, 1.4, 0))
	mats.core_blue = _core(Color(0.92, 0.97, 1.0), Color(0.3, 0.55, 1.0), Vector3(0, 1.2, 0), false, 0.75)
	mats.ember = load("res://scripts/torch_fire.gd")._additive()       # the torches' soft additive dot (shared)
	mats.smoke = StandardMaterial3D.new()                             # like fire_fx's smoke: soft, thins near the eye
	mats.smoke.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mats.smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats.smoke.vertex_color_use_as_albedo = true
	mats.smoke.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mats.smoke.albedo_texture = load("res://scripts/torch.gd")._soft_dot()
	mats.smoke.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mats.smoke.distance_fade_min_distance = 0.5; mats.smoke.distance_fade_max_distance = 1.5
	mats.smoke.cull_mode = BaseMaterial3D.CULL_DISABLED
	# fireball body: churning puffs that hang round the core, a little lift (a flying ball leaves them behind = its trail)
	pms.ball = _pm(Vector3.UP, 180.0, Vector2(0.05, 0.25), Vector3(0, 0.6, 0), Vector2(0.8, 1.15),
		[Color(1, 1, 1, 0.0), Color(1, 0.95, 0.9, 0.85), Color(1.0, 0.7, 0.45, 0.6), Color(0.6, 0.25, 0.1, 0.0)], [0.0, 0.15, 0.55, 1.0],
		[Vector2(0, 0.7), Vector2(0.3, 1.0), Vector2(1, 0.45)], Vector2(1.0, 2.0))
	pms.ember = _pm(Vector3.UP, 70.0, Vector2(0.2, 0.7), Vector3(0, 0.9, 0), Vector2(0.6, 1.0),
		[Color(1.0, 0.85, 0.5, 1.0), Color(1.0, 0.45, 0.1, 0.9), Color(0.8, 0.15, 0.02, 0.0)], [0.0, 0.5, 1.0], [], Vector2(0.5, 1.2))
	# jet: puffs shot along −Z (the root's forward), growing, white-hot → orange → dark red; smoke appears where they die
	pms.jet = _pm(Vector3(0, 0, -1), 9.0, Vector2(4.0, 5.0), Vector3(0, 0.8, 0), Vector2(0.85, 1.15),
		[Color(1.0, 1.0, 1.0, 0.0), Color(1.0, 0.95, 0.85, 0.9), Color(1.0, 0.65, 0.35, 0.75), Color(0.55, 0.15, 0.05, 0.0)], [0.0, 0.08, 0.5, 1.0],
		[Vector2(0, 0.4), Vector2(0.4, 0.85), Vector2(1, 1.25)], Vector2(2.0, 3.0))
	pms.jet_smoke = _pm(Vector3(0, 0, -1), 10.0, Vector2(3.6, 4.6), Vector3(0, 0.9, 0), Vector2(0.8, 1.2),
		[Color(0.1, 0.09, 0.08, 0.0), Color(0.1, 0.09, 0.08, 0.0), Color(0.13, 0.12, 0.11, 0.28), Color(0.2, 0.2, 0.2, 0.0)], [0.0, 0.45, 0.6, 1.0],
		[Vector2(0, 0.6), Vector2(1, 1.8)], Vector2(2.4, 3.4))
	# fist: standing flame tongues off the knuckles (upright), quick, a few embers
	pms.fist = _pm(Vector3.UP, 25.0, Vector2(0.15, 0.45), Vector3(0, 1.6, 0), Vector2(0.8, 1.2),
		[Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 0.8, 0.6, 0.6), Color(0.6, 0.2, 0.05, 0.0)], [0.0, 0.12, 0.6, 1.0],
		[Vector2(0, 0.6), Vector2(0.35, 1.0), Vector2(1, 0.4)], Vector2(0.8, 1.4), Vector2(0.0, 0.3))
	# burst: the explosion sim (fire → smoke) once over the lifetime; alpha SWELLS in (photosensitivity), then smoke fades
	pms.boom = _pm(Vector3.UP, 180.0, Vector2(0.2, 0.8), Vector3(0, 0.5, 0), Vector2(0.7, 1.1),
		[Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.0)], [0.0, 0.24, 0.6, 1.0],
		[Vector2(0, 0.55), Vector2(0.3, 1.0), Vector2(1, 1.3)], Vector2(1.0, 2.0), Vector2(0.0, 0.08))
	pms.spark = _pm(Vector3.UP, 180.0, Vector2(1.5, 4.0), Vector3(0, -2.0, 0), Vector2(0.6, 1.1),
		[Color(1.0, 0.9, 0.6, 0.0), Color(1.0, 0.85, 0.5, 1.0), Color(1.0, 0.4, 0.08, 0.0)], [0.0, 0.25, 1.0], [], Vector2(0.4, 1.0))

static func _parts(name: String, pm_key: String, mat: Material, quad: Vector2, amount: int, life: float, radius: float, aabb: float) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.name = name; p.amount = maxi(amount, 1); p.lifetime = life
	p.local_coords = false; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm: ParticleProcessMaterial = (pms[pm_key] as ParticleProcessMaterial).duplicate()
	pm.emission_sphere_radius = radius
	p.process_material = pm
	var q := QuadMesh.new(); q.size = quad; q.material = mat
	p.draw_pass_1 = q
	p.visibility_aabb = AABB(-Vector3.ONE * aabb, Vector3.ONE * aabb * 2.0)
	return p

static func _mesh(name: String, m: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.name = name; mi.mesh = m; mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## a fireball (palm, flying, mega, shared): white-hot core + flipbook body + embers. r = radius (m); blue = the mega colour
static func ball(r: float, blue := false) -> Node3D:
	build(); looks_made += 1
	var root := Node3D.new(); root.name = "Fireball"
	var sm := SphereMesh.new(); sm.radius = 1.0; sm.height = 2.0; sm.radial_segments = 16; sm.rings = 8
	root.add_child(_mesh("Core", sm, mats.core_blue if blue else mats.core))
	root.add_child(_parts("Body", "ball", mats.ball_blue if blue else mats.ball, Vector2.ONE, 14, 0.55, 0.3, 2.0))
	root.add_child(_parts("Embers", "ember", mats.ember, Vector2.ONE * 0.025, 6, 0.9, 0.5, 2.5))
	root.set_meta("blue", blue)
	set_ball_r(root, r)
	return root

## resize a ball look (a forming palm ball / a growing mega): every part follows r — particles don't inherit node scale
static func set_ball_r(root: Node3D, r: float) -> void:
	if root == null or not is_instance_valid(root): return
	r = maxf(r, 0.01)
	if absf(float(root.get_meta("r", -1.0)) - r) < r * 0.03: return
	root.set_meta("r", r)
	var core := root.get_node_or_null("Core") as MeshInstance3D
	if core: core.scale = Vector3.ONE * r * 0.62 * (FLY_CORE_K if root.get_meta("flying", false) else 1.0)
	var body := root.get_node_or_null("Body") as GPUParticles3D
	if body:
		(body.draw_pass_1 as QuadMesh).size = Vector2.ONE * r * 2.3
		(body.process_material as ParticleProcessMaterial).emission_sphere_radius = r * 0.35
		body.visibility_aabb = AABB(-Vector3.ONE * (r * 3.0 + 1.0), Vector3.ONE * (r * 6.0 + 2.0))
	var em := root.get_node_or_null("Embers") as GPUParticles3D
	if em:
		(em.process_material as ParticleProcessMaterial).emission_sphere_radius = r * 0.8
		(em.draw_pass_1 as QuadMesh).size = Vector2.ONE * clampf(r * 0.3, 0.015, 0.06)

## (fb8a-1118 §2) a RETURNED (bonus) ball burns DEEPER RED: its core's warm colour, its own copy of the material (looks only)
static func tint_ball(root: Node3D, warm: Color) -> void:
	if root == null or not is_instance_valid(root): return
	var core := root.get_node_or_null("Core") as MeshInstance3D
	if core == null or not (core.material_override is ShaderMaterial): return
	var m := (core.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter("warm", warm); m.set_shader_parameter("hot", Color(1.0, 0.55, 0.35))
	core.material_override = m
	root.set_meta("tint", warm)

## a THROWN ball (8–24 m/s): a dense, short-lived trail — 14 puffs over 0.55 s would sit ~1 m apart at speed (a dotted line).
## ~150 puffs/s ⇒ one every ≤ 0.16 m; fixed puff count, so the cost per ball stays capped (MAX_BALLS × 48 quads worst case)
## (powers8d-1121, DK-8D-0 ★ Zeke 20:28–33 "the visual is behind the actual ball", measured 3–4 ft at 12 m/s) the puffs are
## emitted in WORLD space and peak in size/alpha ~0.05–0.1 s after birth — so the bright mass of a flying ball sat ~v × 0.1 s
## ≈ 1–1.2 m BEHIND the real ball (the tiny 4 cm core was all that was at the true spot, invisible at range). Now the puffs
## INHERIT FLY_INHERIT of the ball's velocity: they ride WITH it and only drift back slowly (the trail stays, shorter), and the
## core of a flying ball is drawn FLY_CORE_K bigger so the ball itself reads at 18 m. Guard: harness unit/powers8d_unit V1.
const FLY_INHERIT := 0.92
const FLY_CORE_K := 1.8
static func set_flying(root: Node3D) -> void:
	if root == null or not is_instance_valid(root): return
	var body := root.get_node_or_null("Body") as GPUParticles3D
	if body:
		body.amount = 48; body.lifetime = 0.32
		(body.process_material as ParticleProcessMaterial).inherit_velocity_ratio = FLY_INHERIT
	var em := root.get_node_or_null("Embers") as GPUParticles3D
	if em:
		em.amount = 12
		(em.process_material as ParticleProcessMaterial).inherit_velocity_ratio = FLY_INHERIT
	var core := root.get_node_or_null("Core") as MeshInstance3D
	if core: core.scale = Vector3.ONE * float(root.get_meta("r", 0.06)) * 0.62 * FLY_CORE_K
	root.set_meta("flying", true)

## the visible-mass lag of a flying ball look (tests, pure): the puffs' alpha × scale weighted mean distance BEHIND the core at
## speed v, from the Body's own process material (lifetime, colour ramp, scale curve, inherit ratio). Sampled over the lifetime.
static func visual_lag_m(root: Node3D, v: float) -> float:
	var body := root.get_node_or_null("Body") as GPUParticles3D
	if body == null: return 0.0
	var pm := body.process_material as ParticleProcessMaterial
	var keep := clampf(pm.inherit_velocity_ratio, 0.0, 1.0)
	var grad := (pm.color_ramp as GradientTexture1D).gradient if pm.color_ramp is GradientTexture1D else null
	var sc := (pm.scale_curve as CurveTexture).curve if pm.scale_curve is CurveTexture else null
	var wsum := 0.0; var lsum := 0.0
	for i in 64:
		var f := (float(i) + 0.5) / 64.0
		var a := grad.sample(f).a if grad else 1.0
		var s := sc.sample(f) if sc else 1.0
		var w := a * s * s                                            # a puff's visible weight ∝ alpha × area
		lsum += w * v * (1.0 - keep) * f * body.lifetime; wsum += w
	return lsum / wsum if wsum > 0.0 else 0.0

## show/hide a ball (a hand that stops forming): hidden = no draw AND no emit (nothing ticks for a hidden palm)
static func set_ball_on(root: Node3D, on: bool) -> void:
	if root == null or not is_instance_valid(root) or root.visible == on: return
	root.visible = on
	for c in root.get_children(): if c is GPUParticles3D: (c as GPUParticles3D).emitting = on

## a flame jet along the root's −Z: a white-hot knot at the palm + flipbook puffs shot down the reach + smoke past its end + embers
static func jet(reach: float, width: float, n: int) -> Node3D:
	build(); looks_made += 1
	var root := Node3D.new(); root.name = "FireFlame"
	# (no solid core cone: in stills it read as a white STICK — the puffs start white-hot at the palm instead)
	var nz := SphereMesh.new(); nz.radius = 1.0; nz.height = 2.0; nz.radial_segments = 12; nz.rings = 6
	var core := _mesh("JetCore", nz, mats.core); core.scale = Vector3.ONE * clampf(width * 0.35, 0.035, 0.12)
	root.add_child(core)
	var life := 0.42
	var speed := reach / (life * 0.62)              # damping slows the puffs: they die about at the reach
	var amount: int = {1: 28, 2: 36, 3: 36, 4: 44}.get(clampi(n, 1, 4), 26)
	var body := _parts("JetBody", "jet", mats.jet, Vector2.ONE * width * 2.1, amount, life, 0.03 * sqrt(float(n)), reach + 1.5)
	var pm: ParticleProcessMaterial = body.process_material
	pm.initial_velocity_min = speed * 0.9; pm.initial_velocity_max = speed * 1.1; pm.damping_min = speed * 0.9; pm.damping_max = speed * 1.2
	root.add_child(body)
	var smoke := _parts("JetSmoke", "jet_smoke", mats.smoke, Vector2.ONE * width * 2.6, int(amount * 0.35), 0.9, 0.03, reach + 3.0)
	var sp: ParticleProcessMaterial = smoke.process_material
	sp.initial_velocity_min = speed * 0.85; sp.initial_velocity_max = speed * 1.0; sp.damping_min = speed * 0.9; sp.damping_max = speed * 1.1
	root.add_child(smoke)
	var em := _parts("Embers", "ember", mats.ember, Vector2.ONE * 0.022, 6 + 3 * n, 0.8, 0.05, reach + 1.5)
	var ep: ParticleProcessMaterial = em.process_material
	ep.direction = Vector3(0, 0, -1); ep.spread = 14.0; ep.initial_velocity_min = speed * 0.5; ep.initial_velocity_max = speed * 0.9
	root.add_child(em)
	return root

## a burning fist: standing flame tongues + a small hot core round the knuckles + embers
static func fist() -> Node3D:
	build(); looks_made += 1
	var root := Node3D.new(); root.name = "FireFlame"
	var sm := SphereMesh.new(); sm.radius = 1.0; sm.height = 2.0; sm.radial_segments = 12; sm.rings = 6
	var core := _mesh("Core", sm, mats.core); core.scale = Vector3(0.05, 0.045, 0.05)
	root.add_child(core)
	root.add_child(_parts("FistFlame", "fist", mats.flame, Vector2(0.11, 0.22), 14, 0.5, 0.05, 1.0))
	root.add_child(_parts("Embers", "ember", mats.ember, Vector2.ONE * 0.018, 6, 0.9, 0.06, 1.5))
	return root

## a burst (hit) or fizzle: the explosion sim swelling in (never a flash) + sparks; frees itself. size = blast radius (m)
static func burst(size: float, tier: int, is_burst: bool) -> Node3D:
	build(); looks_made += 1
	var root := Node3D.new(); root.name = "FireBurst"
	var life := 1.6 if is_burst else 1.1
	var n: int = ({1: 4, 2: 6, 4: 6}.get(tier, 4)) if is_burst else 3     # (perf: the 8 m burst's quads fill the view — overdraw, not draws)
	var q := size * (0.95 if is_burst else 1.6)
	var boom := _parts("Boom", "boom", mats.boom, Vector2.ONE * q, n, life, size * 0.3, size * 2.0 + 1.0)
	boom.one_shot = true; boom.explosiveness = 0.8
	if not is_burst:                                      # a fizzle: only the smoke end of the sim, small + faint
		var pm: ParticleProcessMaterial = boom.process_material
		pm.anim_offset_min = 0.55; pm.anim_offset_max = 0.7; pm.anim_speed_min = 0.3; pm.anim_speed_max = 0.4
	root.add_child(boom)
	if is_burst:
		var sp := _parts("Sparks", "spark", mats.ember, Vector2.ONE * 0.03, 12 + 6 * tier, 1.1, size * 0.15, size * 2.0 + 2.0)
		sp.one_shot = true; sp.explosiveness = 0.85
		var spm: ParticleProcessMaterial = sp.process_material
		spm.initial_velocity_min = 1.5 + size * 0.6; spm.initial_velocity_max = 3.0 + size * 1.2
		root.add_child(sp)
	for c in root.get_children(): (c as GPUParticles3D).emitting = true
	root.set_meta("life", life + 0.4)                     ## fire_casts frees it after this many seconds
	return root

## draw one of everything once (tiny, out of the way) so every pipeline exists before the first cast. Returns the node.
static func prewarm(parent: Node) -> Node3D:
	var pw := prewarm_node()
	parent.add_child(pw)
	return pw

## (fix5a-1113) the same set, unparented — FxWarm's maker (fire_casts registers it): + the FIZZLE burst (its own anim range)
static func prewarm_node() -> Node3D:
	build()
	var pw := Node3D.new(); pw.name = "FirePowerPrewarm"; pw.top_level = true
	for look in [ball(0.01), ball(0.01, true), jet(0.05, 0.01, 1), fist(), burst(0.01, 1, true), burst(0.01, 1, false)]:
		pw.add_child(look)
		for c in (look as Node3D).get_children():
			if c is GPUParticles3D: ((c as GPUParticles3D).draw_pass_1 as QuadMesh).size = Vector2.ONE * 0.002
			elif c is MeshInstance3D: (c as MeshInstance3D).scale = Vector3.ONE * 0.002
	looks_made = 0
	return pw
