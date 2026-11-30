extends RefCounted
## WATER + ICE LOOKS (7A §4, w7a-water-1115, list: 7A) — Zeke's 6C VR test 11-15: "jets/blizzard/pillars look like plain
## CYLINDERS", "no visible icicle in the hand … a blob, long 3D oval", "pillars … bamboo shoot". One module of static
## builders, like fire_power_fx.gd: looks only — no gameplay reads any of this, and every builder is cheap (VR, 3060):
##   jet(reach, width, n)      a water stream along the root's −Z: a tapered glassy core + droplet spray + a foam knot at the palm
##   blizzard(reach, width)    snow + ice-crystal spray along −Z (a widening cone of flakes, a faint mist), no solid mesh
##   icicle_mesh()             a tapered, faceted ICICLE (6 sides, tip along −Z, ICICLE_LEN long) — the same in the hand + in flight
##   ice_ball_mesh(r)          a faceted (low-poly) ice sphere — reads as crystal, not a smooth blob
##   ice_material()            translucent blue-white, glossy, a frost-noise roughness/normal — icicles, balls, PILLARS
##   pillar_seg_mesh(r0,r1,h)  one pillar segment: a 6-sided ice prism (tapered) instead of a smooth cylinder
##   draw_stream(parent, from, to, dur)   the VISIBLE DRAW: droplets flowing source → pool along an arc, then gone
## Every builder returns nodes the caller adds + poses; particles are GPUParticles3D (local coords off, so a moving hand
## leaves a real trail), each with a hard `amount` budget (jet ≤ 48, blizzard ≤ 64, stream ≤ 14 meshes).
const W := preload("res://scripts/water_power.gd")

static var _mats := {}
static var looks_made := 0             ## tests/probe: how many looks were built this session (a leak shows up here)

## (lk7a) a SOFT ROUND sprite for every water/ice particle (they were untextured QuadMeshes = hard SQUARES: square snow,
## square mist sheets 0.45 m wide). One 64² radial gradient, shared. `hard` = a crisper droplet/flake edge.
static func soft_dot(hard := false) -> GradientTexture2D:
	var key := "dot_hard" if hard else "dot_soft"
	if _mats.has(key): return _mats[key]
	var g := Gradient.new()
	if hard:
		g.offsets = PackedFloat32Array([0.0, 0.55, 0.8, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	else:
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new(); t.gradient = g; t.width = 64; t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL; t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(1.0, 0.5)
	_mats[key] = t
	return t

static func _mat(key: String) -> Material:
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"water":
			m.albedo_color = Color(0.35, 0.68, 1.0, 0.5); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.03; m.metallic_specular = 0.95; m.rim_enabled = true; m.rim = 0.6; m.rim_tint = 0.2
		"drop":
			m.albedo_color = Color(0.75, 0.9, 1.0, 0.75); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.vertex_color_use_as_albedo = true
		"foam":
			m.albedo_color = Color(0.92, 0.97, 1.0, 0.6); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.vertex_color_use_as_albedo = true
		"snow":
			m.albedo_color = Color(1.0, 1.0, 1.0, 0.9); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.vertex_color_use_as_albedo = true
		"mist":
			m.albedo_color = Color(0.85, 0.93, 1.0, 0.18); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.vertex_color_use_as_albedo = true
		"ice":
			m.albedo_color = Color(0.72, 0.88, 1.0, 0.72); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.12; m.metallic_specular = 0.9; m.rim_enabled = true; m.rim = 0.8; m.rim_tint = 0.5
			m.emission_enabled = true; m.emission = Color(0.25, 0.45, 0.65); m.emission_energy_multiplier = 0.25
			m.cull_mode = BaseMaterial3D.CULL_DISABLED                        # translucent ice reads from both sides (+ winding-proof)
			var n := FastNoiseLite.new(); n.frequency = 0.08; n.fractal_octaves = 3
			var nt := NoiseTexture2D.new(); nt.noise = n; nt.width = 128; nt.height = 128; nt.seamless = true; nt.as_normal_map = true
			m.normal_enabled = true; m.normal_texture = nt; m.normal_scale = 0.6
			m.uv1_triplanar = true; m.uv1_scale = Vector3.ONE * 3.0
	if key in ["drop", "foam", "snow", "mist"]:                       # (lk7a) round, soft-edged sprites, never squares
		m.albedo_texture = soft_dot(key == "drop" or key == "snow")
	_mats[key] = m
	return m

## (lk7a) ICE = scripts/ice.gdshader (frost from the CC0 Ice002 scan, internal parallax cracks, depth tint), ONE shared
## material — icicles, ice balls, pillars, held ice. Falls back to the old StandardMaterial3D "ice" if a texture is missing.
const ICE_SHADER := "res://scripts/ice.gdshader"
static func ice_material() -> Material:
	if _mats.has("ice_sh"): return _mats["ice_sh"]
	var ok := ResourceLoader.exists(ICE_SHADER) and ResourceLoader.exists("res://textures/ice/diff.jpg") and ResourceLoader.exists("res://textures/ice/nor.jpg")
	if not ok: return _mat("ice")
	var sm := ShaderMaterial.new(); sm.shader = load(ICE_SHADER)
	sm.set_shader_parameter("ice_albedo", load("res://textures/ice/diff.jpg"))
	sm.set_shader_parameter("ice_normal", load("res://textures/ice/nor.jpg"))
	_mats["ice_sh"] = sm
	return sm
static func water_material() -> Material: return _mat("water")

## (lk7a) the water temple's INFINITE POOL surface: water_surface.gdshader in deep mode (no rim cut), the CC0 water normal map
static func pool_surface_material() -> Material:
	if _mats.has("pool_sh"): return _mats["pool_sh"]
	if not ResourceLoader.exists("res://scripts/water_surface.gdshader"): return _mat("water")
	var sm := ShaderMaterial.new(); sm.shader = load("res://scripts/water_surface.gdshader")
	sm.set_shader_parameter("tint", Color(0.2, 0.5, 0.75, 0.85)); sm.set_shader_parameter("edge_mode", 0.0); sm.set_shader_parameter("deep", 1.0)
	if ResourceLoader.exists("res://textures/water_calm/nor.png"):
		sm.set_shader_parameter("nor", load("res://textures/water_calm/nor.png")); sm.set_shader_parameter("has_nor", 1.0)
	_mats["pool_sh"] = sm
	return sm

## a GPUParticles3D shooting along −Z
static func _spray(nm: String, mat_key: String, amount: int, life: float, speed: Vector2, spread_deg: float, size: float,
		grav: Vector3, scale_end := 1.6, damping := 0.0) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.name = nm
	p.amount = amount; p.lifetime = life; p.local_coords = false; p.fixed_fps = 0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -4, -8), Vector3(8, 8, 10))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, -1); pm.spread = spread_deg
	pm.initial_velocity_min = speed.x; pm.initial_velocity_max = speed.y
	pm.gravity = grav; pm.damping_min = damping; pm.damping_max = damping * 1.3
	pm.scale_min = 0.7; pm.scale_max = 1.3
	var c := Curve.new(); c.max_value = maxf(scale_end, 1.0) + 0.5   # (a Curve clamps to 0..1 by default)
	c.add_point(Vector2(0, 0.6)); c.add_point(Vector2(1, scale_end))
	var ct := CurveTexture.new(); ct.curve = c; pm.scale_curve = ct
	var g := Gradient.new(); g.set_color(0, Color(1, 1, 1, 1)); g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2.ONE * size; q.material = _mat(mat_key)
	p.draw_pass_1 = q
	return p

## the stream core: a cone from the palm (r0) to the reach (r1) along −Z
## (lk7a) the core is a STREAM, not a pipe: scripts/water_stream.gdshader flows bulges + foam streaks outward along it, so it
## needs rings for the vertex motion (12 × 16 = 384 tris).
const STREAM_SHADER := preload("res://scripts/water_stream.gdshader")
static func stream_material() -> ShaderMaterial:
	if not _mats.has("stream"):
		var sm := ShaderMaterial.new(); sm.shader = STREAM_SHADER
		_mats["stream"] = sm
	return _mats["stream"]

static func _core(r0: float, r1: float, length: float) -> MeshInstance3D:
	var cm := CylinderMesh.new(); cm.top_radius = r0; cm.bottom_radius = r1; cm.height = 1.0; cm.radial_segments = 12; cm.rings = 16
	cm.cap_top = false; cm.cap_bottom = false
	var mi := MeshInstance3D.new(); mi.name = "Core"; mi.mesh = cm; mi.material_override = stream_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = core_xf(length)
	return mi

## the core's local transform for a reach: +Y of the cylinder along −Z, its top (r0) AT the palm, scaled along its OWN axis
## (scaled_local — the 6C jet look used Basis.scaled, which scales WORLD axes: the stream came out sideways, off the hand)
## (lk7a) the basis is written as its COLUMNS (x, y, z): the cylinder's +Y → +Z (back toward the palm), so its TOP (+0.5, r0, the
## thin end) lands at the palm and the bottom (r1, wide) at −reach. The old Basis(RIGHT, −π/2) — by Godot's right-handed
## set_axis_angle — sent +Y to −Z, i.e. the thin top at the REACH and the wide end at the palm (water7a_unit J1 would be red;
## hypothesis from the engine's rotation formula, not a run — lanes paused). Columns leave no sign to get wrong.
static func core_xf(length: float) -> Transform3D:
	var l := maxf(length, 0.02)
	var b := Basis(Vector3(1, 0, 0), Vector3(0, 0, l), Vector3(0, -1, 0))
	return Transform3D(b, Vector3(0, 0, -l * 0.5))

## a water jet along the root's −Z (pose the ROOT at the palm, −Z along the palm-out direction — set_stream_pose)
static func jet(reach: float, width: float, n: int) -> Node3D:
	looks_made += 1
	var root := Node3D.new(); root.name = "WaterJet"
	root.add_child(_core(0.025 * sqrt(float(n)), width * 0.6, reach))
	var spd := reach / 0.35
	root.add_child(_spray("Spray", "drop", 28 + 10 * n, 0.4, Vector2(spd * 0.9, spd * 1.1), 6.0, 0.05 + 0.02 * n, Vector3(0, -6, 0), 1.8))
	root.add_child(_spray("Foam", "foam", 10, 0.25, Vector2(1.0, 2.5), 35.0, 0.07, Vector3.ZERO, 2.0))
	root.set_meta("reach", reach)
	return root

## a jet already built: its core's length follows the live reach (walls cut it)
static func jet_reach(root: Node3D, reach: float) -> void:
	var c := root.get_node_or_null("Core") as MeshInstance3D
	if c: c.transform = core_xf(reach)

## a blizzard along −Z: flakes + mist widening to `width` at `reach` — no solid cone (6C read "just a big cylinder")
static func blizzard(reach: float, width: float) -> Node3D:
	looks_made += 1
	var root := Node3D.new(); root.name = "Blizzard"
	var spread := rad_to_deg(atan2(width, reach))
	var spd := reach / 0.55
	root.add_child(_spray("Flakes", "snow", 64, 0.6, Vector2(spd * 0.8, spd * 1.1), spread, 0.035, Vector3(0, -1.5, 0), 1.2, 1.0))
	root.add_child(_spray("Mist", "mist", 18, 0.7, Vector2(spd * 0.6, spd * 0.9), spread * 0.8, 0.45, Vector3.ZERO, 3.0, 2.0))
	return root

## pose a stream root at the palm aiming along dir (−Z = dir)
static func set_stream_pose(root: Node3D, at: Vector3, dir: Vector3) -> void:
	var d := dir.normalized() if dir.length() > 1e-3 else Vector3.FORWARD
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	root.global_transform = Transform3D(Basis.looking_at(d, up), at)

## an icicle: 6-sided, tapered to a point at −Z, its thick end at +Z (the end the hand holds)
static func icicle_mesh(length := W.ICICLE_LEN, r := W.ICICLE_R * 1.3) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var tip := Vector3(0, 0, -length * 0.5); var back := Vector3(0, 0, length * 0.5)
	var ring := []
	for i in sides:
		var a := TAU * i / sides
		ring.append(Vector3(cos(a) * r, sin(a) * r, length * 0.32))   # the widest ring a third back from the butt
	for i in sides:
		var a: Vector3 = ring[i]; var b: Vector3 = ring[(i + 1) % sides]
		for tri in [[tip, b, a], [back, a, b]]:
			var v0: Vector3 = tri[0]; var v1: Vector3 = tri[1]; var v2: Vector3 = tri[2]
			var nrm := (v1 - v0).cross(v2 - v0).normalized()
			var cen := (v0 + v1 + v2) / 3.0
			if nrm.dot(Vector3(cen.x, cen.y, 0.0)) < 0.0: nrm = -nrm          # lit OUTWARD whatever the winding (the material is 2-sided)
			for v in tri: st.set_normal(nrm); st.set_uv(Vector2((v as Vector3).x, (v as Vector3).z)); st.add_vertex(v)
	return st.commit()

## a faceted ice ball (low segment count = flat facets that catch the light like crystal)
static func ice_ball_mesh(r: float) -> Mesh:
	var sm := SphereMesh.new(); sm.radius = r; sm.height = r * 2.0; sm.radial_segments = 9; sm.rings = 5
	return sm

## one pillar segment: a 6-sided prism (bottom r0, top r1) — flat facets, not a smooth tube
## (lk7a, "pillars must not look like cylinders") a CRYSTAL column, not a lathe: 7 sides, 4 rings, every vertex pulled IN by a
## seeded 0–18 % (never out: the CylinderShape3D collider stays the outer hull, no hand sinks into a visible bump — the earth
## chipped() rule) and its angle jittered, so the facets are irregular; flat normals; capped both ends. ~70 tris.
const PILLAR_SIDES := 7
const PILLAR_RINGS := 4
const PILLAR_IN_MAX := 0.18
static func pillar_seg_mesh(r0: float, r1: float, h: float, seed := 0) -> Mesh:
	var rng := RandomNumberGenerator.new(); rng.seed = 7741 + seed * 131
	var rows := []
	for j in PILLAR_RINGS + 1:
		var t := float(j) / PILLAR_RINGS
		var y := -h * 0.5 + h * t
		var r := lerpf(r0, r1, t)
		var row := []
		for i in PILLAR_SIDES:
			var a := TAU * (float(i) + rng.randf_range(-0.18, 0.18)) / PILLAR_SIDES + t * 0.25
			var k := 1.0 - rng.randf_range(0.0, PILLAR_IN_MAX)
			row.append(Vector3(cos(a) * r * k, y, sin(a) * r * k))
		rows.append(row)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); st.set_smooth_group(-1)
	var tri := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		st.set_uv(Vector2(a.x + a.z, a.y)); st.add_vertex(a)
		st.set_uv(Vector2(b.x + b.z, b.y)); st.add_vertex(b)
		st.set_uv(Vector2(c.x + c.z, c.y)); st.add_vertex(c)
	for j in PILLAR_RINGS:
		var lo: Array = rows[j]; var hi: Array = rows[j + 1]
		for i in PILLAR_SIDES:
			var i2 := (i + 1) % PILLAR_SIDES
			tri.call(lo[i], lo[i2], hi[i]); tri.call(lo[i2], hi[i2], hi[i])   # front face OUTSIDE (Godot Plane(a,b,c) normal points out)
	var top: Array = rows[PILLAR_RINGS]; var bot: Array = rows[0]
	var ct := Vector3(0, h * 0.5, 0); var cb := Vector3(0, -h * 0.5, 0)
	for i in PILLAR_SIDES:
		var i2 := (i + 1) % PILLAR_SIDES
		tri.call(ct, top[i], top[i2]); tri.call(cb, bot[i2], bot[i])
	st.generate_normals()
	return st.commit()

## THE VISIBLE DRAW (Zeke 22:28: "a stream flows from the puddle/source through the air INTO the pool, never just appears"): a
## dozen droplets leave `from` one after another and fly an arc to `to` (lifted in the middle), shrinking as they arrive.
## Self-freeing. Returns the node (tests count it).
static func draw_stream(parent: Node, from: Vector3, to: Vector3, dur := 0.6, drops := 12) -> Node3D:
	looks_made += 1
	var root := Node3D.new(); root.name = "DrawStream"
	parent.add_child(root)
	var sm := SphereMesh.new(); sm.radius = 0.035; sm.height = 0.07; sm.radial_segments = 8; sm.rings = 4
	var lift := Vector3(0, clampf(from.distance_to(to) * 0.25, 0.2, 1.2), 0)
	var mid := (from + to) * 0.5 + lift
	for i in drops:
		var mi := MeshInstance3D.new(); mi.mesh = sm; mi.material_override = _mat("water")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi); mi.global_position = from; mi.scale = Vector3.ONE * 0.01
		var delay := dur * 0.5 * float(i) / float(maxi(drops - 1, 1))
		var tw := mi.create_tween()
		tw.tween_interval(delay)
		tw.tween_property(mi, "scale", Vector3.ONE, 0.05)
		var fly := func(t: float) -> void:
			if is_instance_valid(mi): mi.global_position = bezier(from, mid, to, t)
		tw.parallel().tween_method(fly, 0.0, 1.0, dur * 0.5)
		tw.tween_property(mi, "scale", Vector3.ONE * 0.01, 0.05)
	var done := root.create_tween(); done.tween_interval(dur + 0.15); done.tween_callback(root.queue_free)
	return root

static func bezier(a: Vector3, m: Vector3, b: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return a * u * u + m * 2.0 * u * t + b * t * t
