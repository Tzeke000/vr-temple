extends RefCounted
## THE VISIBLE SHOT — BONELAB-style pooled effects. g7a-1115 built it; bl7a-1116 rebuilt it against a fresh REA pass of BONELAB's own
## prefabs: research/bonelab_bullets_muzzle_rea_2026-11-16.md (§ numbers below), extending research/bonelab_bullets_guns_2026-11-15.md.
## Zeke 11-16 00:5x: "did we do the bullets the way BONELAB is … the way bullets work and the gunfire from the muzzle".
##
## · MUZZLE (BONELAB muzzleflareshotgun, §M; pool of 2, reuse-oldest):
##     FLASH   — TWO bursts like BONELAB's (`VFX_Gun_MuzzleFlare` at 0 ms + `Flares` at 15 ms, each 20–30 ms): flame PETALS along the
##               bore (3 crossed quads, a procedural flame texture — not a flat-colour blink) + a face-on STAR, re-rolled (angle, length)
##               at the second burst, then gone by ~45 ms. A HOT CORE (BONELAB `flare_center`, 50 ms, 0.2–0.5 m) cools blue-white →
##               white → orange.
##     SPARKS  — streaks aligned to their velocity (BONELAB MainSparks/InnerSparks: 4 + ≤ 20, 5–20 m/s, 10–80 ms, cone 8–25°).
##     SMOKE   — BONELAB `Smoker Poof`: one soft puff out of the bore at 0.5–4 m/s with heavy DRAG (stops in ~0.2 s), fills fast,
##               fades by 0.4–0.6 s. ON TOP (ours, not BONELAB — Zeke wants smoke that LINGERS + drifts): every powder gun has its own
##               BARREL WISP (barrel_fx) that keeps curling off the muzzle while the barrel is hot (heat builds per shot, cools 1/s),
##               rising slowly and drifting with a per-gun breeze for 1.6–2.6 s.
##     LIGHT   — the gun's own OmniLight (firearm.gd), BONELAB 4 m range, now DECAYS (quadratic over 60 ms) instead of an on/off box.
##     ENERGY  — (tint) no powder ⇒ no smoke and no petals of fire: a beam-coloured core + star, an expanding EMITTER RING, and the barrel
##               glows (beam-coloured motes rise off it while it is hot) instead of the wisp.
## · IMPACT (BONELAB hardsurfacesparks / impact_smoke_hardsurface / Decal-SurfacePolicy, §I; pool of 12, reuse-oldest):
##     hard (metal/stone/glass/…) — 12–26 streak sparks 5–20 m/s inside 57°, 1 g, ≤ 0.2 s + a 50 ms hot flash + a 4 m light (pool 2)
##                                  + a small grey smoke puff; stone/concrete/glass also throw chips.
##     soft (wood/earth/fabric/…) — a dust puff in the surface's colour + chips (splinters / clods) that fall.
##     DECAL — a bullet hole (energy: a scorch) pinned to what was hit (moves with a prop), pool of 30, none within 2 cm of another
##             (BONELAB Decal-SurfacePolicy: 30, 0.02 m). Never on people / the dummy / a thing that broke.
## · TRACER — a shared unshaded material + a POOLED streak (firearms.gd: tracer_node/tracer_free — no MeshInstance3D.new()/queue_free per
##   pellet; BONELAB pools its projectiles, each with a TrailRenderer).
## · NO RICOCHET: BONELAB has none (fresh REA: no ricochet/bounce member in any SLZ assembly; Projectile.Update stops on r ≥ 1).
## Everything is pooled per World node: nothing is created per shot after warm-up, nothing is freed the tick it is used, no per-shot
## material/mesh (the GUARDs in unit/bl7a_fx_unit.gd). Timing runs from tick() (firearms.gd _process) — no SceneTreeTimer per shot.
## Headless: nothing is built, but the COUNTERS still count (tests read them).

const Materials := preload("res://scripts/materials.gd")   ## (mech7a-1117) impact looks live in the material registry
const MUZZLE_POOL := 2                 ## [§M] BONELAB MuzzleFlarePolicyData max 2, REUSEOLDEST
const IMPACT_POOL := 12
const DECAL_POOL := 30                 ## [§I] BONELAB Decal-SurfacePolicyData max 30 …
const DECAL_SPACING := 0.02            ## … none within 0.02 m of another
const LIGHT_POOL := 2
const TRACER_POOL := 48                ## 4 shotgun volleys of 9 pellets + spare, reuse-oldest
const FLASH_S := 0.045                 ## [§M] burst 1 (0–30 ms) + burst 2 (15–45 ms)
const BURST2_S := 0.015                ## [§M] BONELAB `Flares` burst time
const CORE_S := 0.05                   ## [§M] `flare_center` life
const SMOKE_S := 0.5                   ## [§M] `Smoker Poof` 0.4–0.6 s
const RING_S := 0.12                   ## energy emitter ring (ours)
const IMPACT_FLASH_S := 0.05           ## [§I] the impact's flare_center
const LIGHT_S := 0.06                  ## light decay (both)
const MIN_TRACER_S := 0.05             ## a tracer that stops at once still lives ≥ 3 ticks (was: freed the same tick ⇒ invisible)
const WISP_LIFE := Vector2(1.6, 2.6)   ## (ours) the lingering barrel smoke
const HEAT_PER_SHOT := 0.35            ## barrel heat per shot (a shotgun/rifle shot: × 2); cools HEAT_COOL / s; the wisp shows above WISP_HEAT
const HEAT_MAX := 3.0
const HEAT_COOL := 1.0
const WISP_HEAT := 0.2

static var muzzles_shown := 0          ## (tests) counters — they count headless too
static var impacts_shown := 0
static var smokes_shown := 0
static var decals_shown := 0
static var debris_shown := 0
static var rings_shown := 0
static var made := {}                  ## (tests, GUARD) what was CREATED, by kind — must stop growing once the pools are warm
static var _muz: Array = []
static var _imp: Array = []
static var _dec: Array = []            ## [{mi, at}]
static var _lit: Array = []            ## [{light, t}]
static var _mk := 0
static var _ik := 0
static var _dk := 0
static var _lk := 0
static var _tracer_mat: StandardMaterial3D
static var _owner: Node = null
static var _tex := {}                  ## procedural textures, made ONCE

static var build_headless := false     ## (tests) build the real nodes headless too, so the pool / no-allocation GUARDs can count them
static func headless() -> bool: return DisplayServer.get_name() == "headless" and not build_headless
static func _made(kind: String) -> void: made[kind] = int(made.get(kind, 0)) + 1

static func tracer_material() -> StandardMaterial3D:
	if _tracer_mat: return _tracer_mat
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.albedo_color = Color(1.0, 0.85, 0.5, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.emission_enabled = true; mat.emission = Color(1.0, 0.8, 0.4); mat.emission_energy_multiplier = 3.0
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_tracer_mat = mat; _made("material")
	return mat

static func pool_sizes() -> Dictionary:
	return {"muzzle": _muz.size(), "impact": _imp.size(), "decal": _dec.size(), "light": _lit.size(), "blood": _bl.size(), "splat": _sp.size()}

static func _ensure(world: Node) -> bool:
	if world == null or not is_instance_valid(world): return false
	if _owner != world:                                           # a new world (scene change): the old pools died with it
		_owner = world; _muz.clear(); _imp.clear(); _dec.clear(); _lit.clear(); _bl.clear(); _sp.clear()
	return true

# ---------- textures (procedural, once) ----------
## pure + testable: the flame petal's brightness at uv (u across 0..1, v along the bore 0 = at the muzzle, 1 = the tip)
static func petal_value(u: float, v: float, n: float) -> float:
	var w := lerpf(0.5, 0.06, pow(v, 0.7)) * (0.85 + 0.3 * n)    # wide at the root, a ragged point at the tip
	var x := absf(u - 0.5)
	var body := clampf(1.0 - x / maxf(w, 0.01), 0.0, 1.0)
	return clampf(pow(body, 1.6) * (1.0 - smoothstep(0.55, 1.0, v)) * (0.75 + 0.5 * n), 0.0, 1.0)

static func _noise() -> FastNoiseLite:
	var f := FastNoiseLite.new(); f.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; f.seed = 1116; f.frequency = 0.09
	f.fractal_type = FastNoiseLite.FRACTAL_FBM; f.fractal_octaves = 3
	return f

static func texture(kind: String) -> Texture2D:
	if _tex.has(kind): return _tex[kind]
	var S := 64; var img := Image.create(S, S, false, Image.FORMAT_RGBA8); var nz := _noise()
	for y in S:
		for x in S:
			var u := (x + 0.5) / S; var v := (y + 0.5) / S
			var n := nz.get_noise_2d(x, y) * 0.5 + 0.5
			var dx := u - 0.5; var dy := v - 0.5; var r := sqrt(dx * dx + dy * dy) * 2.0
			var c := Color(0, 0, 0, 0)
			match kind:
				"petal":                                        # white-hot root → yellow → orange tip, ragged edges
					var a := petal_value(u, 1.0 - v, n)
					c = Color(1.0, lerpf(0.55, 0.95, a), lerpf(0.2, 0.8, a * a), a)
				"star":                                         # the flash seen down the bore: 5 ragged spikes + a hot centre
					var ang := atan2(dy, dx)
					var spike := pow(absf(cos(ang * 2.5)), 6.0) * (0.7 + 0.6 * n)
					var a := clampf((1.0 - r) * 1.6, 0.0, 1.0) * (0.35 + 0.65 * spike) + clampf(1.0 - r * 3.0, 0.0, 1.0)
					a = clampf(a * (1.0 - smoothstep(0.8, 1.0, r)), 0.0, 1.0)
					c = Color(1.0, lerpf(0.6, 1.0, a), lerpf(0.3, 0.9, a), a)
				"core":                                         # a soft round hot spot (tinted by vertex/albedo colour)
					var a := pow(clampf(1.0 - r, 0.0, 1.0), 2.2)
					c = Color(1, 1, 1, a)
				"smoke":                                        # a soft, lumpy puff (alpha only — the colour comes from the ramp)
					var a := clampf(1.0 - r, 0.0, 1.0); a = a * a * (0.55 + 0.9 * n)
					c = Color(1, 1, 1, clampf(a, 0.0, 1.0))
				"ring":                                         # the energy emitter ring
					var a := clampf(1.0 - absf(r - 0.75) / 0.12, 0.0, 1.0); a = a * a * (0.8 + 0.4 * n)
					c = Color(1, 1, 1, a)
				"hole":                                         # a bullet hole: black core, torn dark rim, a faint grey powder ring
					var rr := r * (0.9 + 0.25 * n)
					var a := 0.0; var k := 0.0
					if rr < 0.32: a = 1.0; k = 0.02
					elif rr < 0.5: a = 0.9; k = 0.12 + 0.1 * n
					elif rr < 1.0: a = 0.45 * (1.0 - (rr - 0.5) / 0.5) * n; k = 0.25
					c = Color(k, k, k, a)
				"blood":                                        # (npc9d3) a ragged wet splat: dark core, lumpy rim, a few satellite drops
					var rr := r * (0.75 + 0.5 * n)
					var a := clampf((1.0 - rr) * 3.0, 0.0, 1.0) + (1.0 if n > 0.78 and r < 0.95 else 0.0)
					c = Color(1, 1, 1, clampf(a, 0.0, 1.0) * 0.95)
				"scorch":                                       # an energy hit: a soft black burn, a glassy centre
					var rr := r * (0.85 + 0.35 * n)
					var a := clampf(1.0 - rr, 0.0, 1.0); a = pow(a, 0.8)
					var k := 0.05 + 0.1 * clampf(1.0 - rr * 3.0, 0.0, 1.0)
					c = Color(k, k, k, a * 0.9)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex[kind] = t; _made("texture")
	return t

# ---------- materials / meshes (made per POOL ENTRY, never per shot) ----------
static func _mat(tex: String, c: Color, add := true, billboard := BaseMaterial3D.BILLBOARD_DISABLED, e := 4.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.albedo_color = c; m.vertex_color_use_as_albedo = true
	m.billboard_mode = billboard; m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.disable_receive_shadows = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if not headless(): m.albedo_texture = texture(tex)
	if add: m.emission_enabled = false
	m.albedo_color = Color(c.r * (e / 4.0), c.g * (e / 4.0), c.b * (e / 4.0), c.a) if add else c
	_made("material")
	return m

## a gradient from SORTED offsets + colours in one go (Gradient.add_point appends unsorted, so set_color(last) can hit the wrong point)
static func grad(offs: Array, cols: Array) -> Gradient:
	var g := Gradient.new(); g.offsets = PackedFloat32Array(offs); g.colors = PackedColorArray(cols)
	return g

## (bl7a) WARM BEFORE THE FIRST SHOT (fx_warm.gd, the fix5a-1113 class "only the first one lagged"): one of every look — muzzle (powder +
## energy), impact, barrel wisp + glow, both decals — drawn under the loading cover, so the textures are built and every material feature
## set compiled before anyone fires. Registered once by the first gun built (firearm.gd _build_fx).
static var _warm_reg := false
static func register_warm() -> void:
	if _warm_reg or DisplayServer.get_name() == "headless": return
	_warm_reg = true
	for k in ["petal", "star", "core", "smoke", "ring", "hole", "scorch"]: texture(k)
	FxWarm.register("gun_fx", warm_look)

static func warm_look() -> Node3D:
	var root := Node3D.new(); root.name = "GunFxWarm"
	var m := _make_muzzle(root); (m.flash as Node3D).visible = true; (m.ring as Node3D).visible = true
	(m.sparks as CPUParticles3D).restart(); (m.smoke as CPUParticles3D).restart()
	var i := _make_impact(root); (i.flare as Node3D).visible = true
	for k in ["sparks", "dust", "smoke", "chips"]: (i[k] as CPUParticles3D).restart()
	var w := barrel_fx(false); w.emitting = true; root.add_child(w)
	var gl := barrel_fx(true, Color(0.35, 0.85, 1.0)); gl.emitting = true; root.add_child(gl)
	for sc in [false, true]: root.add_child(_quad(0.03, 0.03, _decal_mat(sc)))
	return root

static var _streak_mesh: ArrayMesh
## two crossed quads along +Y (a spark streak that reads from any side when Y is aligned to its velocity)
static func streak_mesh() -> ArrayMesh:
	if _streak_mesh: return _streak_mesh
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.0025; var h := 0.05
	for ax in [Vector3.RIGHT, Vector3.BACK]:
		var a: Vector3 = ax * w
		var q := [-a + Vector3(0, -h * 0.5, 0), a + Vector3(0, -h * 0.5, 0), a + Vector3(0, h * 0.5, 0), -a + Vector3(0, h * 0.5, 0)]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i in [0, 1, 2, 0, 2, 3]: st.set_uv(uv[i]); st.add_vertex(q[i])
	_streak_mesh = st.commit(); _made("mesh")
	return _streak_mesh

static func _streaks(n: int, life: Vector2, speed: Vector2, spread: float, col: Color, grav := 9.8) -> CPUParticles3D:
	var p := CPUParticles3D.new(); p.emitting = false; p.one_shot = true; p.amount = n; p.lifetime = life.y; p.explosiveness = 1.0
	p.lifetime_randomness = clampf(1.0 - life.x / life.y, 0.0, 1.0)
	p.direction = Vector3(0, 0, -1); p.spread = spread; p.initial_velocity_min = speed.x; p.initial_velocity_max = speed.y
	p.gravity = Vector3(0, -grav, 0); p.damping_min = 2.0; p.damping_max = 6.0                 # BONELAB ClampVelocity dampen 0.5
	p.particle_flag_align_y = true; p.scale_amount_min = 0.5; p.scale_amount_max = 1.2
	p.color_ramp = grad([0.0, 0.25, 1.0], [Color(1, 1, 1, 1), Color(1.0, 0.85, 0.6, 1.0), Color(0.7, 0.25, 0.15, 0.0)])   # [§M] white → 0.98/0.71/0.35 → dark red
	p.mesh = streak_mesh(); p.material_override = _mat("core", col, true, BaseMaterial3D.BILLBOARD_DISABLED, 7.0)
	p.local_coords = false; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_made("particles")
	return p

static func _puffs(n: int, life: Vector2, size: float, grow: float, col: Color, alpha: float) -> CPUParticles3D:
	var p := CPUParticles3D.new(); p.emitting = false; p.one_shot = true; p.amount = n; p.lifetime = life.y; p.explosiveness = 0.95
	p.lifetime_randomness = clampf(1.0 - life.x / life.y, 0.0, 1.0)
	p.direction = Vector3(0, 0, -1); p.spread = 18.0; p.initial_velocity_min = 0.5; p.initial_velocity_max = 4.0   # [§M] 0.5–4 m/s …
	p.damping_min = 8.0; p.damping_max = 12.0                                                    # … with BONELAB's drag 0–10: stops in ~0.2 s
	p.gravity = Vector3(0, 0.25, 0); p.angle_min = -180.0; p.angle_max = 180.0
	p.scale_amount_min = 0.8; p.scale_amount_max = 1.25
	var c := Curve.new(); c.max_value = grow; c.add_point(Vector2(0, 0.45)); c.add_point(Vector2(0.35, grow * 0.75)); c.add_point(Vector2(1, grow)); p.scale_amount_curve = c
	p.color_ramp = grad([0.0, 0.03, 0.4, 1.0], [Color(col.r, col.g, col.b, 0.0), Color(col.r, col.g, col.b, alpha), Color(col.r, col.g, col.b, alpha * 0.85),
		Color(col.r, col.g, col.b, 0.0)])                                                           # [§M] alpha 0 → 1 at 3 % → 1 at 40 % → 0
	var q := QuadMesh.new(); q.size = Vector2(size, size); p.mesh = q
	p.material_override = _mat("smoke", Color(1, 1, 1, 1), false, BaseMaterial3D.BILLBOARD_PARTICLES)
	p.local_coords = false; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_made("particles")
	return p

static func _quad(w: float, h: float, mat: Material, off := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(w, h); q.center_offset = off
	mi.mesh = q; mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_made("mesh")
	return mi

# ---------- muzzle ----------
const FLARE := Color(1.0, 0.72, 0.32, 0.9)
const CORE_HOT := Color(0.75, 0.8, 1.0)        ## [§M] flare_center: blue-white → white → (1, 0.76, 0.46)
const CORE_COOL := Color(1.0, 0.76, 0.46)

static func _make_muzzle(world: Node) -> Dictionary:
	var root := Node3D.new(); root.name = "MuzzleFx"; root.add_to_group("decor")
	var flash := Node3D.new(); flash.name = "Flash"; root.add_child(flash)
	var pm := _mat("petal", FLARE, true, BaseMaterial3D.BILLBOARD_DISABLED, 8.0)
	var petals: Array = []
	for i in 3:                                                   # three crossed flame petals along the bore (a 6-point star from the side)
		var mi := _quad(0.07, 0.24, pm, Vector3(0, 0.12, 0))
		mi.basis = Basis(Vector3.FORWARD, PI / 3.0 * i) * Basis(Vector3.RIGHT, -PI * 0.5)   # long side along −Z (out of the muzzle)
		flash.add_child(mi); petals.append(mi)
	var sm := _mat("star", FLARE, true, BaseMaterial3D.BILLBOARD_DISABLED, 8.0)
	var star := _quad(0.16, 0.16, sm); flash.add_child(star)       # the face-on star (seen down the bore)
	var cm := _mat("core", Color(CORE_HOT.r, CORE_HOT.g, CORE_HOT.b, 1.0), true, BaseMaterial3D.BILLBOARD_ENABLED, 10.0)
	var core := _quad(0.12, 0.12, cm); core.position = Vector3(0, 0, -0.02); flash.add_child(core)
	var rm := _mat("ring", FLARE, true, BaseMaterial3D.BILLBOARD_DISABLED, 6.0)
	var ring := _quad(0.2, 0.2, rm); ring.visible = false; root.add_child(ring)
	flash.visible = false
	var sp := _streaks(14, Vector2(0.01, 0.08), Vector2(5.0, 20.0), 18.0, Color(1.0, 0.8, 0.45))   # [§M] 4 + ≤ 20, 5–20 m/s, 10–80 ms
	root.add_child(sp)
	var smk := _puffs(3, Vector2(0.4, 0.6), 0.16, 2.6, Color(0.78, 0.77, 0.75), 0.42); root.add_child(smk)
	world.add_child(root)
	return {"root": root, "flash": flash, "petals": petals, "star": star, "core": core, "ring": ring, "sparks": sp, "smoke": smk,
		"pm": pm, "sm": sm, "cm": cm, "rm": rm, "t": -1.0, "big": 1.0, "energy": false, "tint": FLARE}

## a shot left the muzzle at `at` along `dir` (world): flash + sparks + smoke. `big` = shotgun/rifle (a bigger flare).
## `tint` (alpha > 0) = an ENERGY gun's shot: beam colour, an emitter ring, NO smoke and no fire petals (no powder burned)
static func muzzle(world: Node, at: Vector3, dir: Vector3, big := false, tint := Color(0, 0, 0, 0)) -> void:
	muzzles_shown += 1
	var energy := tint.a > 0.0
	if energy: rings_shown += 1
	else: smokes_shown += 1
	if headless() or not _ensure(world): return
	if _muz.size() < MUZZLE_POOL: _muz.append(_make_muzzle(world))
	var e: Dictionary = _muz[_mk % _muz.size()]; _mk += 1
	if not is_instance_valid(e.root): _muz.clear(); return
	var d := dir.normalized()
	var up := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	(e.root as Node3D).global_transform = Transform3D(Basis.looking_at(d, up), at)
	e.t = 0.0; e.big = 1.4 if big else 1.0; e.energy = energy; e.b2 = false
	var col: Color = Color(tint.r, tint.g, tint.b, FLARE.a) if energy else FLARE
	if e.tint != col:                                             # only when a pool entry switches gun kind (not per shot)
		e.tint = col
		for k in ["pm", "sm", "rm"]: (e[k] as StandardMaterial3D).albedo_color = Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, col.a)
	for p in e.petals: (p as Node3D).visible = not energy
	_roll_flash(e, 1.0)
	(e.flash as Node3D).visible = true
	(e.ring as Node3D).visible = energy
	(e.sparks as CPUParticles3D).restart()
	if not energy: (e.smoke as CPUParticles3D).restart()

static func _roll_flash(e: Dictionary, k: float) -> void:
	var b: float = e.big
	var f: Node3D = e.flash
	f.rotation.z = randf() * TAU
	f.scale = Vector3(b * k * randf_range(0.85, 1.15), b * k * randf_range(0.85, 1.15), b * k * randf_range(0.8, 1.3))  # petal length varies

## pure + testable: the flash's visibility/scale at age t (burst 1, burst 2 at 15 ms, gone at FLASH_S) and the core's colour mix (0 hot … 1 cool)
static func flash_phase(t: float) -> Dictionary:
	return {"on": t >= 0.0 and t < FLASH_S, "burst": 2 if t >= BURST2_S else 1, "core_mix": clampf(t / CORE_S, 0.0, 1.0),
		"core_on": t >= 0.0 and t < CORE_S}

## pure: the light's energy fraction at age t (1 at the shot, quadratic to 0 at LIGHT_S)
static func light_frac(t: float) -> float:
	if t < 0.0 or t >= LIGHT_S: return 0.0
	var u := 1.0 - t / LIGHT_S
	return u * u

## per FRAME (firearms.gd _process): ages every live flash / ring / impact flash / light. No allocation.
static func tick(delta: float) -> void:
	for e in _muz:
		if float(e.t) < 0.0 or not is_instance_valid(e.root): continue
		e.t = float(e.t) + delta
		var ph := flash_phase(float(e.t))
		if ph.burst == 2 and not bool(e.get("b2", false)): e.b2 = true; _roll_flash(e, randf_range(0.75, 1.0))   # [§M] the 15 ms re-burst
		(e.flash as Node3D).visible = ph.on or ph.core_on
		for p in e.petals: (p as Node3D).visible = ph.on and not bool(e.energy)
		(e.star as Node3D).visible = ph.on
		(e.core as Node3D).visible = ph.core_on
		if ph.core_on:
			var c: Color = CORE_HOT.lerp(CORE_COOL, ph.core_mix) if not bool(e.energy) else (e.tint as Color).lerp(Color.WHITE, 0.4 * (1.0 - ph.core_mix))
			(e.cm as StandardMaterial3D).albedo_color = Color(c.r * 2.5, c.g * 2.5, c.b * 2.5, 1.0 - 0.6 * ph.core_mix)
		if bool(e.energy):
			var r: float = clampf(float(e.t) / RING_S, 0.0, 1.0)
			(e.ring as Node3D).visible = r < 1.0
			(e.ring as Node3D).scale = Vector3.ONE * lerpf(0.4, 1.6, r) * float(e.big)
			var tc: Color = e.tint
			(e.rm as StandardMaterial3D).albedo_color = Color(tc.r * 2.0, tc.g * 2.0, tc.b * 2.0, 1.0 - r)
		if not ph.on and not ph.core_on and float(e.t) >= RING_S: e.t = -1.0; (e.flash as Node3D).visible = false; (e.ring as Node3D).visible = false
	for e in _imp:
		if float(e.get("ft", -1.0)) < 0.0 or not is_instance_valid(e.root): continue
		e.ft = float(e.ft) + delta
		var on: bool = float(e.ft) < IMPACT_FLASH_S
		(e.flare as Node3D).visible = on
		if on: (e.flare as Node3D).scale = Vector3.ONE * lerpf(1.0, 0.4, float(e.ft) / IMPACT_FLASH_S)
		else: e.ft = -1.0
	for e in _sp:                                                    # (npc9d3) floor drops fade out over DROP_S (B&S DropBlood)
		if float(e.t) < 0.0 or not is_instance_valid(e.mi): continue
		e.t = float(e.t) + delta
		(e.mat as StandardMaterial3D).albedo_color.a = clampf(1.0 - float(e.t) / DROP_S, 0.0, 1.0)
		if float(e.t) >= DROP_S: e.t = -1.0; (e.mi as Node3D).visible = false
	for l in _lit:
		if float(l.t) < 0.0 or not is_instance_valid(l.light): continue
		l.t = float(l.t) + delta
		var f := light_frac(float(l.t))
		(l.light as OmniLight3D).light_energy = 3.0 * f
		(l.light as OmniLight3D).visible = f > 0.0
		if f <= 0.0: l.t = -1.0

# ---------- barrel smoke / energy glow (one per GUN, made once in firearm.gd _build_fx) ----------
## the LINGERING smoke (ours; BONELAB stops at its 0.6 s poof): a slow wisp curling off the muzzle while the barrel is hot, drifting on
## a gentle per-gun breeze. Energy guns: beam-coloured motes rising off a hot emitter instead.
static func barrel_fx(energy := false, tint := Color.WHITE) -> CPUParticles3D:
	var p := CPUParticles3D.new(); p.name = "BarrelFx"; p.emitting = false; p.one_shot = false; p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; p.add_to_group("decor")
	if energy:
		p.amount = 10; p.lifetime = 0.6; p.direction = Vector3.UP; p.spread = 35.0
		p.initial_velocity_min = 0.05; p.initial_velocity_max = 0.2; p.gravity = Vector3(0, 0.15, 0); p.damping_min = 0.2; p.damping_max = 0.4
		p.color_ramp = grad([0.0, 1.0], [Color(tint.r, tint.g, tint.b, 0.9), Color(tint.r, tint.g, tint.b, 0.0)])
		var q := QuadMesh.new(); q.size = Vector2(0.008, 0.008); p.mesh = q
		p.material_override = _mat("core", Color(tint.r, tint.g, tint.b, 1.0), true, BaseMaterial3D.BILLBOARD_PARTICLES, 6.0)
	else:
		p.amount = 22; p.lifetime = WISP_LIFE.y; p.lifetime_randomness = 1.0 - WISP_LIFE.x / WISP_LIFE.y
		p.direction = Vector3.UP; p.spread = 22.0; p.initial_velocity_min = 0.04; p.initial_velocity_max = 0.14
		var wind := Vector2.from_angle(randf() * TAU) * randf_range(0.03, 0.08)                     # a per-gun breeze: the wisp DRIFTS
		p.gravity = Vector3(wind.x, 0.1, wind.y); p.damping_min = 0.02; p.damping_max = 0.06
		p.angle_min = -180.0; p.angle_max = 180.0; p.angular_velocity_min = -25.0; p.angular_velocity_max = 25.0
		var c := Curve.new(); c.max_value = 4.0; c.add_point(Vector2(0, 0.35)); c.add_point(Vector2(1, 3.6)); p.scale_amount_curve = c
		p.color_ramp = grad([0.0, 0.08, 1.0], [Color(0.8, 0.8, 0.8, 0.0), Color(0.78, 0.78, 0.78, 0.2), Color(0.7, 0.7, 0.7, 0.0)])
		var q := QuadMesh.new(); q.size = Vector2(0.05, 0.05); p.mesh = q
		p.material_override = _mat("smoke", Color(1, 1, 1, 1), false, BaseMaterial3D.BILLBOARD_PARTICLES)
	_made("barrel")
	return p

## pure: barrel heat after a shot (h → h') and after `dt` of cooling; the wisp shows while heat > WISP_HEAT
static func heat_after_shot(h: float, big := false) -> float: return minf(h + HEAT_PER_SHOT * (2.0 if big else 1.0), HEAT_MAX)
static func heat_cool(h: float, dt: float) -> float: return maxf(h - HEAT_COOL * dt, 0.0)
static func wisp_on(h: float) -> bool: return h > WISP_HEAT

# ---------- impacts ----------
## (mech7a-1117) WHICH surfaces spark / chip / dust and the dust colour = the material registry (Materials.impact_fx, data/
## material_behaviour.json "impact_fx"; was SPARKY / CHIPPY / DUST_COL here — materials M8: one registry)
## pure + testable: what an impact on family `fam` shows
static func impact_kind(fam: String) -> Dictionary:
	var x := Materials.impact_fx(fam.get_slice("~", 0))
	var sparky: bool = x.sparks
	return {"sparks": sparky, "flash": sparky, "light": bool(x.light), "dust": bool(x.dust), "chips": bool(x.chips), "smoke": sparky,
		"dust_col": x.dust_col, "energy": fam.ends_with("~e")}

static func _make_impact(world: Node) -> Dictionary:
	var root := Node3D.new(); root.name = "ImpactFx"; root.add_to_group("decor")
	var sp := _streaks(20, Vector2(0.04, 0.2), Vector2(5.0, 16.0), 57.0, Color(1.0, 0.78, 0.4))   # [§I] 12–26, 0.04–0.2 s, 5–20 m/s, 57°, 1 g
	var du := _puffs(5, Vector2(0.5, 0.9), 0.07, 2.4, Color(0.55, 0.5, 0.45), 0.5)
	du.direction = Vector3(0, 0, -1); du.spread = 45.0; du.initial_velocity_min = 0.3; du.initial_velocity_max = 1.6
	var smk := _puffs(2, Vector2(0.5, 0.8), 0.06, 2.0, Color(0.7, 0.7, 0.7), 0.35)              # [§I] impact_smoke_hardsurface
	smk.initial_velocity_min = 0.2; smk.initial_velocity_max = 0.8
	var ch := CPUParticles3D.new(); ch.emitting = false; ch.one_shot = true; ch.amount = 8; ch.lifetime = 0.8; ch.explosiveness = 1.0
	ch.direction = Vector3(0, 0, -1); ch.spread = 50.0; ch.initial_velocity_min = 1.2; ch.initial_velocity_max = 4.0; ch.gravity = Vector3(0, -9.8, 0)
	ch.angle_min = -180.0; ch.angle_max = 180.0; ch.angular_velocity_min = -720.0; ch.angular_velocity_max = 720.0
	ch.scale_amount_min = 0.4; ch.scale_amount_max = 1.1; ch.local_coords = false; ch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := BoxMesh.new(); bm.size = Vector3(0.008, 0.005, 0.006); ch.mesh = bm; _made("mesh"); _made("particles")
	var chm := StandardMaterial3D.new(); chm.vertex_color_use_as_albedo = true; chm.roughness = 0.9; _made("material")
	ch.material_override = chm
	var fm := _mat("core", Color(1.0, 0.85, 0.6, 1.0), true, BaseMaterial3D.BILLBOARD_ENABLED, 10.0)
	var flare := _quad(0.2, 0.2, fm); flare.visible = false
	for n in [sp, du, smk, ch, flare]: root.add_child(n)
	world.add_child(root)
	return {"root": root, "sparks": sp, "dust": du, "smoke": smk, "chips": ch, "flare": flare, "ft": -1.0, "chip_col": Color.WHITE}

## a bullet struck a surface at `at` with normal `n` (family `fam`, "~e" suffix = an energy bolt): sparks / dust / chips / smoke / a
## flash + light (hard), and a DECAL on `col` (null: the world). `col` must be the thing hit (a decal moves with a prop).
static func impact(world: Node, at: Vector3, n: Vector3, fam: String, col: Object = null) -> void:
	impacts_shown += 1
	var k := impact_kind(fam)
	if bool(k.chips): debris_shown += 1
	if headless() or not _ensure(world): return
	if _imp.size() < IMPACT_POOL: _imp.append(_make_impact(world))
	var e: Dictionary = _imp[_ik % _imp.size()]; _ik += 1
	if not is_instance_valid(e.root): _imp.clear(); return
	var nn := n.normalized() if n.length() > 1e-3 else Vector3.UP
	var up := Vector3.UP if absf(nn.y) < 0.99 else Vector3.RIGHT
	(e.root as Node3D).global_transform = Transform3D(Basis.looking_at(nn, up), at + nn * 0.005)   # −Z along the normal (out of the surface)
	if bool(k.sparks): (e.sparks as CPUParticles3D).restart()
	if bool(k.dust):
		var dc: Color = k.dust_col
		var du: CPUParticles3D = e.dust
		if du.color != dc: du.color = dc                          # the ramp's alpha × this colour (no new material)
		du.restart()
	if bool(k.smoke): (e.smoke as CPUParticles3D).restart()
	if bool(k.chips):
		var cc: Color = Color(0.85, 0.95, 1.0) if fam.begins_with("glass") else (k.dust_col as Color).darkened(0.15)
		var ch: CPUParticles3D = e.chips
		if ch.color != cc: ch.color = cc
		ch.restart()
	if bool(k.flash): e.ft = 0.0; (e.flare as Node3D).visible = true
	if bool(k.light): _light_at(world, at + nn * 0.05)
	if col != null: decal(world, at, nn, col, bool(k.energy))

static func _light_at(world: Node, at: Vector3) -> void:
	if _lit.size() < LIGHT_POOL:
		var l := OmniLight3D.new(); l.name = "ImpactLight"; l.omni_range = 4.0; l.light_color = Color(1.0, 0.75, 0.45); l.shadow_enabled = false
		l.visible = false; l.add_to_group("decor"); world.add_child(l); _lit.append({"light": l, "t": -1.0}); _made("light")   # [§I] a 4 m point light
	var e: Dictionary = _lit[_lk % _lit.size()]; _lk += 1
	if not is_instance_valid(e.light): _lit.clear(); return
	(e.light as Node3D).global_position = at; e.t = 0.0; (e.light as OmniLight3D).visible = true; (e.light as OmniLight3D).light_energy = 3.0

## pure + testable: may a new decal go at `at`, given the live decals' positions? (BONELAB: none within DECAL_SPACING of another)
static func decal_room(at: Vector3, live: Array) -> bool:
	for p in live:
		if (p as Vector3).distance_to(at) < DECAL_SPACING: return false
	return true

## may a decal sit on `col`? Never on people (an NPC's body yes: npc9d2), the dummy, ragdolls, guns/held things, or decor
static func decal_target_ok(col: Object) -> bool:
	if col == null or not is_instance_valid(col) or not (col is Node3D): return false   # validity FIRST (`is` on a freed object errors)
	var nd := col as Node
	if (nd is CharacterBody3D and not nd.has_meta("npc")) or nd.has_meta("ragdoll") or nd.has_meta("firearm") or nd.is_in_group("decor") or nd.is_in_group("ragdoll"): return false
	if nd is RigidBody3D and (nd as RigidBody3D).collision_layer & (Layers.HELD | Layers.RIGID_HELD) != 0: return false
	return nd is StaticBody3D or nd is RigidBody3D or nd is AnimatableBody3D or nd.has_meta("npc")

static func decal(world: Node, at: Vector3, n: Vector3, col: Object, energy := false) -> void:
	if not decal_target_ok(col): return
	var live: Array = []
	for d in _dec:
		if not is_instance_valid(d.mi) or not (d.mi as Node3D).visible: continue
		var par := (d.mi as Node).get_parent()
		if par != null and bool(par.get_meta("broken", false)): (d.mi as Node3D).visible = false; continue   # its prop broke: a respawned prop is clean
		live.append((d.mi as Node3D).global_position)
	if not decal_room(at, live): return
	decals_shown += 1
	_dec = _dec.filter(func(d): return is_instance_valid(d.mi))   # a decal on a prop that broke went with it
	var e: Dictionary
	if _dec.size() < DECAL_POOL:
		var hm := _decal_mat(false); var sm := _decal_mat(true)
		var mi := _quad(0.022, 0.022, hm); mi.name = "BulletHole%d" % _dec.size(); mi.add_to_group("decor"); mi.add_to_group("bullet_hole")   # (rg7a-1116) a UNIQUE name: a 2nd "BulletHole" under one parent was renamed @MeshInstance3D@N, so find-by-name saw ≤ 1 hole (bl7a_fx GX5)
		e = {"mi": mi, "hole": hm, "scorch": sm}; _dec.append(e)
		world.add_child(mi)
	else:
		e = _dec[_dk % _dec.size()]; _dk += 1
	var mi: MeshInstance3D = e.mi
	mi.material_override = e.scorch if energy else e.hole
	mi.scale = Vector3.ONE * (1.8 if energy else randf_range(0.85, 1.15))
	var nd := col as Node
	if mi.get_parent() != nd: mi.reparent(nd, false)             # pinned to what was hit (a prop carries its holes)
	var up := Vector3.UP if absf(n.y) < 0.99 else Vector3.RIGHT
	var b := Basis.looking_at(-n, up).rotated(n, randf() * TAU)  # the quad's +Z faces out of the surface
	mi.global_transform = Transform3D(b.scaled(mi.scale), at + n * 0.0015)
	mi.visible = true

# ---------- blood (npc9d3 — B&S + its gore mods: research/npc_bleeding_plan_2026-11-26.md step 1 + 2) ----------
## A hit that draws blood (damage.gd _blood_down) at strength s (0..1): a spray of drops along the wound's normal, a SPLAT pinned on what
## was hit (it stays: the wound mark, until the NPC respawns) and a DROP on the floor below (flat ground only, fades in DROP_S). Pooled
## like the decals: nothing is made per hit once warm; the oldest splat is reused.
const BLOOD_POOL := 6                  ## spray emitters (≤ 6 bleeding hits on screen at once)
const SPLAT_POOL := 24                 ## splats on bodies + floor drops (B&S pools its reveal stamps the same way: poolingRevealCount)
const SPLAT_M := Vector2(0.06, 0.18)   ## splat size by strength: B&S HitBladeDecalFlesh pierce 0.06 … slash/blunt 0.18 m
const DROP_S := 30.0                   ## B&S DropBlood baseLifeTime 30 s
const BLOOD := Color(0.30, 0.015, 0.02) ## [tune, headset] dark, not cartoon red
## (hf9combat 9HF-5/6) the same pooled marks wear other looks: [texture, colour] — a soft round BRUISE on flesh, a dark scuffed DENT on
## metal (B&S Plate's scratch stamp; a real vertex dent is v2, study §2.4). [tune, headset]
const LOOKS := {"blood": ["blood", BLOOD], "bruise": ["core", Color(0.24, 0.08, 0.20, 0.75)], "dent": ["scorch", Color(0.35, 0.35, 0.38, 1.0)]}
static var bloods_shown := 0           ## (tests) bleeding hits shown (headless too)
static var splats_shown := 0           ## (tests) splats placed (built nodes only)
static var _bl: Array = []             ## spray CPUParticles3D
static var _sp: Array = []             ## [{mi, mat, t}] t = a floor drop's age (−1 = a body splat: stays)
static var _bk := 0
static var _sk := 0

static func blood_size(s: float) -> float: return lerpf(SPLAT_M.x, SPLAT_M.y, clampf(s, 0.0, 1.0))

## pulse (a bleeder, damage.gd): the spray only — the wound's mark and floor drop are already there
static func blood(world: Node, at: Vector3, n: Vector3, s: float, on: Node3D, pulse := false) -> void:
	bloods_shown += 1
	if headless() or not _ensure(world): return
	_bl = _bl.filter(func(x): return is_instance_valid(x)); _sp = _sp.filter(func(e): return is_instance_valid(e.mi))
	if _bl.size() < BLOOD_POOL:
		var p := CPUParticles3D.new(); p.emitting = false; p.one_shot = true; p.amount = 20; p.lifetime = 0.6; p.explosiveness = 0.9
		p.direction = Vector3(0, 0, -1); p.spread = 40.0; p.initial_velocity_min = 1.5; p.initial_velocity_max = 4.5; p.gravity = Vector3(0, -9.8, 0)
		p.scale_amount_min = 0.5; p.scale_amount_max = 1.6; p.local_coords = false; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var q := QuadMesh.new(); q.size = Vector2(0.022, 0.022); p.mesh = q; _made("mesh"); _made("particles")
		p.material_override = _mat("blood", BLOOD.lightened(0.15), false, BaseMaterial3D.BILLBOARD_PARTICLES)   # (a drop in flight catches light)
		p.add_to_group("decor"); world.add_child(p); _bl.append(p)
	var p: CPUParticles3D = _bl[_bk % _bl.size()]; _bk += 1
	var nn := n.normalized() if n.length() > 1e-3 else Vector3.UP
	p.global_transform = Transform3D(Basis.looking_at(nn, Vector3.UP if absf(nn.y) < 0.99 else Vector3.RIGHT), at)
	p.initial_velocity_max = lerpf(2.5, 5.0, s); p.restart()
	if pulse: return
	_splat(world, at, nn, blood_size(s), on, -1.0)
	var fl := (world as Node3D).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, at - Vector3(0, 3.0, 0), Layers.WORLD))
	if not fl.is_empty() and (fl.normal as Vector3).y > 0.7: _splat(world, fl.position, fl.normal, blood_size(s) * 1.5, null, 0.0)   # ≤ 45° (B&S collisionMaxGroundAngle)

## a BRUISE / DENT mark (LOOKS) pinned on `on`, sized like a splat of strength s; it stays until the NPC respawns
static func mark(world: Node, at: Vector3, n: Vector3, s: float, on: Node3D, look: String) -> void:
	if headless() or not _ensure(world): return
	_sp = _sp.filter(func(e): return is_instance_valid(e.mi))
	_splat(world, at, n.normalized() if n.length() > 1e-3 else Vector3.UP, blood_size(s), on, -1.0, look)

static func _splat(world: Node, at: Vector3, n: Vector3, size: float, on: Node3D, t: float, look := "blood") -> void:
	splats_shown += 1
	var e: Dictionary
	if _sp.size() < SPLAT_POOL:
		var m := _mat("blood", BLOOD, false); m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY; m.render_priority = 1
		var mi := _quad(1.0, 1.0, m); mi.name = "BloodSplat%d" % _sp.size(); mi.add_to_group("decor"); mi.add_to_group("blood_splat")
		e = {"mi": mi, "mat": m, "t": -1.0}; _sp.append(e); world.add_child(mi)
	else:
		e = _sp[_sk % _sp.size()]; _sk += 1
	var mi: MeshInstance3D = e.mi
	var par: Node = on if on != null else world
	if mi.get_parent() != par: mi.reparent(par, false)
	e.t = t; (e.mat as StandardMaterial3D).albedo_color = LOOKS[look][1]
	if not headless(): (e.mat as StandardMaterial3D).albedo_texture = texture(LOOKS[look][0])
	var b := Basis.looking_at(-n, Vector3.UP if absf(n.y) < 0.99 else Vector3.RIGHT).rotated(n, randf() * TAU)
	mi.global_transform = Transform3D(b.scaled(Vector3.ONE * size), at + n * 0.002)
	mi.visible = true

static func _decal_mat(scorch: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.roughness = 1.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL; m.cull_mode = BaseMaterial3D.CULL_BACK; m.disable_receive_shadows = false
	if not headless(): m.albedo_texture = texture("scorch" if scorch else "hole")
	m.render_priority = 1; _made("material")
	return m
