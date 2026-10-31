extends Node3D
## BUOYANCY TUB (Zeke 10-23: "a toy boat that you put on the water and it doesn't sink, versus a solid metal ball
## that would"). A low tub of water; anything in it gets Archimedes: up-force = ρ·g·(submerged OUTER volume) at the
## centre of the submerged part, plus water drag. Density does the rest — wood floats, a solid steel ball sinks,
## a hollow metal shell floats (research §3: ~546 kg/m³), a glass floats until you pour water into it.
## Applied by whoever SIMULATES the prop (server for things at rest, the holder/thrower otherwise) — no sync needed.

const RHO := 1000.0
const G := 9.80665
const INNER := Vector3(1.1, 0.42, 0.65)      # inner size (x, depth, z); the floor is the ground
const LEVEL := 0.32                          # water surface height above the floor
var _water: MeshInstance3D
var _water_mat: StandardMaterial3D
var _madd := {}                              # instance id -> last tick's added mass (the slamming term needs its rate)

## (10-27) a POOL other systems can find (Water.surface_at): vessels fill from it, streams join it, puddles don't form in it
func _enter_tree() -> void:
	add_to_group("water_body")

func surface_y() -> float:
	return global_position.y + LEVEL

func _ready() -> void:
	var tile := StandardMaterial3D.new(); tile.albedo_color = Color(0.85, 0.9, 0.92); tile.roughness = 0.35
	var t := 0.05
	for spec in [[Vector3(INNER.x + 2 * t, INNER.y, t), Vector3(0, INNER.y * 0.5, -(INNER.z + t) * 0.5)],
			[Vector3(INNER.x + 2 * t, INNER.y, t), Vector3(0, INNER.y * 0.5, (INNER.z + t) * 0.5)],
			[Vector3(t, INNER.y, INNER.z), Vector3(-(INNER.x + t) * 0.5, INNER.y * 0.5, 0)],
			[Vector3(t, INNER.y, INNER.z), Vector3((INNER.x + t) * 0.5, INNER.y * 0.5, 0)]]:
		var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = spec[0]; mi.mesh = b; mi.position = spec[1]
		mi.material_override = tile; add_child(mi); Solid.box(mi)
	_water = MeshInstance3D.new(); var wm := BoxMesh.new(); wm.size = Vector3(INNER.x, LEVEL, INNER.z); _water.mesh = wm
	_water.position = Vector3(0, LEVEL * 0.5, 0)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.35, 0.62, 0.85, 0.45); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04; m.metallic_specular = 0.8; _water.material_override = m
	if ResourceLoader.exists("res://textures/water_calm/nor.png"):   # (10-26) a real rippling surface (CC0 normal map, drifts)
		m.normal_enabled = true; m.normal_texture = load("res://textures/water_calm/nor.png"); m.normal_scale = 0.6
		m.uv1_scale = Vector3(3, 3, 3)
		_water_mat = m
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(_water); Solid.decor(_water)
	# (10-31, Zeke 10-29 "when the water balls fall back they stay BALLS and visibly SINK into the tub"): a splash drop that
	# falls back meets this box (the water's own volume) and is gone — it merges, as a drop does
	if DisplayServer.get_name() != "headless":
		var pc := GPUParticlesCollisionBox3D.new(); pc.name = "DropsMerge"
		pc.size = Vector3(INNER.x, LEVEL, INNER.z); pc.position = Vector3(0, LEVEL * 0.5, 0); add_child(pc)
	var sign_ := Label3D.new(); sign_.text = "WILL IT FLOAT?"; sign_.pixel_size = 0.002; sign_.font_size = 40; sign_.outline_size = 8
	sign_.position = Vector3(0, 0.9, -(INNER.z * 0.5 + 0.1)); add_child(sign_)

func _inside_xz(local: Vector3, margin: float) -> bool:
	return abs(local.x) < INNER.x * 0.5 + margin and abs(local.z) < INNER.z * 0.5 + margin

func _process(delta: float) -> void:
	if _water_mat: _water_mat.uv1_offset += Vector3(0.012, 0.007, 0) * delta     # the surface drifts slowly

func _physics_process(delta: float) -> void:
	var surf_y := global_position.y + LEVEL
	for p in Impacts._active.values():                     # awake props only (the impact system keeps that set; #6)
		if not is_instance_valid(p) or p.freeze or p.sleeping: continue   # kinematic copies (someone else simulates it) / asleep
		var l := to_local(p.global_position)
		if not _inside_xz(l, 0.2) or p.global_position.y - 0.5 > surf_y: continue
		var sub := _submerged(p, surf_y)                       # [volume m³, centre]
		var was_in: bool = _wet.get(p.get_instance_id(), false)
		_wet[p.get_instance_id()] = sub[0] > 0.0
		if sub[0] <= 0.0: _madd.erase(p.get_instance_id()); continue
		if not was_in and p.linear_velocity.y < -0.6:          # it just hit the water: splash + ripple
			splash(Vector3(p.global_position.x, surf_y, p.global_position.z), -p.linear_velocity.y, pow(_outer_volume(p), 1.0 / 3.0))
		_water_force(p, sub, delta)
	_hands_splash(surf_y, delta)

## REAL WATER (field test 10-26 P0 "water is a springboard"; research water_fracture_cutting §1.2, Jolt's
## Body::ApplyBuoyancyImpulse structure): Archimedes at the centre of buoyancy + QUADRATIC drag ½ρC_dA|v|v + ADDED MASS
## (the water around a moving thing must move too: C_a·ρ·V_sub). Measured before: a 50 g beach ball let go under water
## launched 0.8 m above the surface (linear drag ⇒ ~24 m/s terminal); real: ~2 m/s, a small pop.
## Drag never reverses motion in one tick; nothing rises faster than ~g/C_a or sinks faster than g.
## (10-27, spec §5 P1 "yellow low-bounce ball launches out of water"; acceptance "water is not a springboard; an air ball
## floats with physically bounded rebound") ENTRY = SLAMMING: the water a body sets moving as it goes in takes MOMENTUM from
## it — F = −v·dm_a/dt (von Kármán 1929, "The impact on seaplane floats during landing"; Wagner 1932) — the inelastic
## part of hitting water, applied only while the wetted added mass GROWS (exit returns almost none of it: it leaves as a
## wake + waves). Measured before: a 0.22 kg foam ball (Ø24 cm) thrown down at 6 m/s plunged 32 cm to the tub FLOOR —
## the added mass sat in the denominator but nothing took its momentum, and the never-reverse clamp divided by m alone, so
## water could slow it at most ~6 % of its speed per tick — then the stored buoyancy (70 N fully under) fired it back up:
## the springboard. Light things now stop near the surface (penetration ∝ m / ρA, real) and just bob.
func _water_force(p, sub: Array, delta: float) -> void:
	var vol_o := maxf(_outer_volume(p), 1e-6)
	var vsub: float = sub[0]
	var frac: float = clampf(vsub / vol_o, 0.0, 1.0)
	var r_c: Vector3 = (sub[1] as Vector3) - p.global_position
	var v_rel: Vector3 = p.linear_velocity + p.angular_velocity.cross(r_c)
	var cd := 1.05; var ca := 0.65                          # box
	match str(p.get("shape_kind")):
		"sphere": cd = 0.47; ca = 0.5
		"cylinder": cd = 0.9; ca = 0.8
	var area := 1.2 * pow(vol_o, 2.0 / 3.0) * pow(frac, 2.0 / 3.0)    # projected area of the wet part
	var m: float = maxf(p.mass, 0.005)
	var m_add := ca * RHO * vsub
	var M := m + m_add
	var iid: int = p.get_instance_id()
	var dmdt := maxf((m_add - float(_madd.get(iid, 0.0))) / maxf(delta, 1e-4), 0.0)
	_madd[iid] = m_add
	var f_drag := -0.5 * RHO * cd * area * v_rel.length() * v_rel - v_rel * (1.2 * frac * m)   # + a small linear settle term
	f_drag += -v_rel * dmdt                                   # slamming (above)
	var dv := f_drag / M * delta
	if dv.length() > v_rel.length() and dv.length() > 1e-6: f_drag *= v_rel.length() / dv.length()   # never reverse
	var f_b := Vector3(0, RHO * G * vsub, 0)
	var g := Vector3(0, -G, 0)
	var a := (f_b + f_drag + m * g) / M                      # the water's inertia slows every change of speed
	p.apply_force(m * a - m * g, r_c)                         # (the engine still applies m·g itself)
	# (10-27) the water INSIDE an open vessel weighs where it sits (liquid.water_centroid), not at the prop's centre of mass
	# (prop.mass carries it there): the difference is a torque — an inverted glass stays mouth-down on its air, a heeled
	# hull's flood water pulls toward the low side
	for lq in _vessels(p):
		var mw: float = RHO * float(lq.volume)
		if mw < 1e-4: continue
		var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
		var com: Vector3 = p.global_position + (st.center_of_mass if st else Vector3.ZERO)
		p.apply_torque((lq.water_centroid() - com).cross(Vector3(0, -mw * G, 0)))
	var w: Vector3 = p.angular_velocity
	var l := pow(vol_o, 1.0 / 3.0)
	var tau := -0.08 * RHO * pow(l, 5.0) * w.length() * w * frac
	p.apply_torque(tau)
	p.angular_velocity *= 1.0 - minf(1.0 * frac * delta, 0.3)

## outer volume (what displaces water) — NOT the material volume: a hollow ball displaces its whole sphere
static func _outer_volume(p) -> float:
	if p.get("open_shell") == true:                        # an open shell (a helmet) floods: only its metal displaces water
		return p.mass / p.dens_of(p.material_name)
	# (10-27) an OPEN VESSEL's envelope = its inside + its material. Its stand-in cylinder is chunkier than the glass it is
	# (0.54 L outside vs 0.38 L in + 65 mL of glass): that phantom 0.1 L kept a FULL glass neutrally buoyant — real ones sink
	if p.parts.is_empty():
		for lq in _vessels(p):
			return lq.capacity() + float(p.get_meta("shell_kg", p.mass)) / p.dens_of(p.material_name)
	if not p.parts.is_empty():
		var v := 0.0
		for lq in _cavities(p): v += lq.capacity()
		for pt in p.parts:
			var s: Vector3 = pt.s
			match str(pt.k):
				"ball": v += 4.0 / 3.0 * PI * pow(s.x, 3)
				"cylinder": v += PI * s.x * s.x * s.y
				_: v += s.x * s.y * s.z
		return v
	match p.shape_kind:
		"sphere": return 4.0 / 3.0 * PI * pow(p.size.x, 3)
		"cylinder": return PI * p.size.x * p.size.x * p.size.y
	return p.size.x * p.size.y * p.size.z

## submerged volume + its centre: exact for spheres, a 4×4×4 sample grid over the shape's box otherwise
func _submerged(p, surf_y: float) -> Array:
	if p.parts.is_empty() and p.shape_kind == "sphere":
		var r: float = p.size.x; var cy: float = p.global_position.y
		var h: float = clamp(surf_y - (cy - r), 0.0, 2.0 * r)
		var v := PI * h * h * (3.0 * r - h) / 3.0
		return [v, Vector3(p.global_position.x, cy - r + h * 0.5, p.global_position.z)]
	if not p.parts.is_empty():                              # built/compound things: each part on its own (a boat's
		var vtot := 0.0; var ctot := Vector3.ZERO               # mast must not count as submerged hull)
		for pt in p.parts:
			var s3: Vector3 = pt.s; var k := str(pt.k)
			var e := Vector3(s3.x, s3.x, s3.x) if k == "ball" else (Vector3(s3.x, s3.y * 0.5, s3.x) if k == "cylinder" else s3 * 0.5)
			var pv: float = 4.0 / 3.0 * PI * pow(s3.x, 3) if k == "ball" else (PI * s3.x * s3.x * s3.y if k == "cylinder" else s3.x * s3.y * s3.z)
			var xf: Transform3D = p.global_transform * (pt.o as Transform3D)
			var r := _sample_box(xf, e, pv, surf_y, 3) if k == "box" else _sample(xf, e, pv, surf_y, 3)
			vtot += r[0]; ctot += (r[1] as Vector3) * r[0]
		for lq in _cavities(p):                              # a hull's AIR: it displaces until it floods (its water is mass)
			var rc := _sample_box(lq.global_transform, Vector3(lq.half.x, lq.height * 0.5, lq.half.y), lq.capacity(), surf_y, 4)
			vtot += rc[0]; ctot += (rc[1] as Vector3) * rc[0]
		return [vtot, ctot / vtot if vtot > 0.0 else Vector3.ZERO]
	if p.shape_kind == "box": return _sample_box(p.global_transform, p.size * 0.5, _outer_volume(p), surf_y, 4)
	var half: Vector3 = Vector3(p.size.x, p.size.y * 0.5, p.size.x)
	return _sample(p.global_transform, half, _outer_volume(p), surf_y, 4)

static func _vessels(p) -> Array:
	var out := []
	for c in p.get_children(): if c.is_in_group("liquid"): out.append(c)
	return out

## a hull's open inside (liquid.gd with `displaces`): the colliders are only its planks
static func _cavities(p) -> Array:
	var out := []
	for c in p.get_children():
		if c.get("displaces") == true and c.get("shape") == "box": out.append(c)
	return out

## a box's part under the surface, SMOOTHLY (10-27, for the boat): n×n columns across the box's two most horizontal axes,
## each column's wet length exact along the third. The 3×3×3 point grid quantised draft into thirds — a floating hull
## jumped between them (jitter, and no steady righting moment).
func _sample_box(xf: Transform3D, half: Vector3, vol: float, surf_y: float, n := 4) -> Array:
	var axes := [xf.basis.x.normalized(), xf.basis.y.normalized(), xf.basis.z.normalized()]
	var hs := [half.x, half.y, half.z]
	var k := 0; var best := -1.0
	for i in 3:
		var ay := absf((axes[i] as Vector3).y)
		if ay > best: best = ay; k = i
	var i1 := (k + 1) % 3; var i2 := (k + 2) % 3
	var a1: Vector3 = axes[i1]; var a2: Vector3 = axes[i2]; var ak: Vector3 = axes[k]; var hk: float = hs[k]
	var wet := 0.0; var c := Vector3.ZERO
	for i in n:
		for j in n:
			var col: Vector3 = xf.origin + a1 * (((i + 0.5) / n * 2.0 - 1.0) * float(hs[i1])) + a2 * (((j + 0.5) / n * 2.0 - 1.0) * float(hs[i2]))
			if not _inside_xz(to_local(col), 0.0): continue
			var lo := -hk; var hi := hk
			if absf(ak.y) < 1e-4:
				if col.y >= surf_y: continue
			elif ak.y > 0.0: hi = minf(hk, (surf_y - col.y) / ak.y)
			else: lo = maxf(-hk, (surf_y - col.y) / ak.y)
			if hi <= lo: continue
			var fr := (hi - lo) / (2.0 * hk)
			wet += fr; c += (col + ak * ((lo + hi) * 0.5)) * fr
	if wet <= 0.0: return [0.0, Vector3.ZERO]
	return [vol * wet / float(n * n), c / wet]

## the fraction of a box (half-extents `half` in frame `xf`) under the surface, as volume + centre
func _sample(xf: Transform3D, half: Vector3, vol: float, surf_y: float, n: int) -> Array:
	var below := 0; var c := Vector3.ZERO
	for i in n:
		for j in n:
			for k in n:
				var lp := Vector3((i + 0.5) / n * 2.0 - 1.0, (j + 0.5) / n * 2.0 - 1.0, (k + 0.5) / n * 2.0 - 1.0) * half
				var wp: Vector3 = xf * lp
				if wp.y < surf_y and _inside_xz(to_local(wp), 0.0): below += 1; c += wp
	if below == 0: return [0.0, Vector3.ZERO]
	return [vol * float(below) / float(n * n * n), c / below]

## ── SPLASHES + RIPPLES (field test 10-26 P0 "no splash or ripple"): anything entering the water faster than ~0.6 m/s —
## a thrown thing, a dropped thing, MY HANDS — throws droplets (count + height from impact speed and size) and an
## expanding ring that fades. Visual only (each client makes its own from what it sees).
var _wet := {}
var _hand_prev := [Vector3.INF, Vector3.INF]
var _splash_cool := 0.0

func _hands_splash(surf_y: float, delta: float) -> void:
	_splash_cool = maxf(_splash_cool - delta, 0.0)
	if Engine.is_editor_hint() or DisplayServer.get_name() == "headless": return
	var pl = Net.world.player if Net.world else null
	if pl == null or not pl.has_method("get_pose"): return
	var pose: Dictionary = pl.get_pose()
	var hands := [pose.get("left"), pose.get("right")]
	for i in 2:
		if not (hands[i] is Transform3D): continue
		var hp: Vector3 = (hands[i] as Transform3D).origin
		var prev: Vector3 = _hand_prev[i]
		_hand_prev[i] = hp
		if prev == Vector3.INF or delta <= 0.0: continue
		var l := to_local(hp)
		if not _inside_xz(l, 0.0): continue
		var vy := (hp.y - prev.y) / delta
		if prev.y > surf_y and hp.y <= surf_y and vy < -0.6 and _splash_cool <= 0.0:   # a hand slapping in
			splash(Vector3(hp.x, surf_y, hp.z), -vy, 0.09); _splash_cool = 0.12

func splash(at: Vector3, speed: float, size: float) -> void:
	if DisplayServer.get_name() == "headless": return
	var k := clampf(speed * size * 2.0, 0.15, 3.0)            # how big: speed × size
	var drops := GPUParticles3D.new()
	drops.amount = int(clampf(10.0 + 40.0 * k, 12.0, 120.0)); drops.lifetime = 0.5 + 0.25 * k
	drops.one_shot = true; drops.explosiveness = 0.95
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP; pm.spread = 35.0
	pm.initial_velocity_min = 0.6 * sqrt(speed); pm.initial_velocity_max = 1.5 * sqrt(speed)
	pm.gravity = Vector3(0, -9.8, 0); pm.scale_min = 0.6; pm.scale_max = 1.4
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP; pm.emission_ring_radius = maxf(size * 0.5, 0.03); pm.emission_ring_inner_radius = 0.0
	pm.emission_ring_height = 0.0
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT   # (10-31) falls back in = merges (DropsMerge box)
	drops.collision_base_size = 0.01
	drops.process_material = pm
	var q := SphereMesh.new(); q.radius = 0.008 + 0.006 * minf(k, 2.0); q.height = q.radius * 2.0; q.radial_segments = 6; q.rings = 3
	var dm := StandardMaterial3D.new(); dm.albedo_color = Color(0.8, 0.9, 1.0, 0.7); dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.roughness = 0.05; q.material = dm
	drops.draw_pass_1 = q
	drops.global_position = at + Vector3(0, 0.03, 0)              # (born just above the surface, not inside the merge box)
	get_tree().root.add_child(drops)
	drops.emitting = true
	get_tree().create_timer(drops.lifetime + 0.6).timeout.connect(drops.queue_free)
	# the ripple: a thin ring that grows and fades
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new(); tm.inner_radius = 0.9; tm.outer_radius = 1.0; tm.rings = 24; tm.ring_segments = 4
	ring.mesh = tm
	# (10-31, Zeke 10-29 "the RIPPLE RINGS go THROUGH the container walls"): the ring is drawn only on THIS water — its
	# fragments outside the tub's inner rectangle are discarded (a wave stops at the wall; it doesn't run over the tiles)
	var rm := ripple_material(self)
	ring.material_override = rm; ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.global_position = at + Vector3(0, 0.004, 0)
	var r0 := maxf(size * 0.5, 0.03)
	ring.scale = Vector3(r0, 0.02, r0)
	get_tree().root.add_child(ring)
	var tw := ring.create_tween().set_parallel(true)
	var r1 := r0 + 0.25 + 0.35 * k
	tw.tween_property(ring, "scale", Vector3(r1, 0.01, r1), 0.9 + 0.3 * k).set_ease(Tween.EASE_OUT)
	tw.tween_property(rm, "shader_parameter/alpha", 0.0, 0.9 + 0.3 * k)
	tw.chain().tween_callback(ring.queue_free)

const RIPPLE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;
uniform float alpha = 0.5;
uniform mat4 to_water;                 // world → the tub's local frame
uniform vec2 half_inner;               // the water's half size (x, z)
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 l = (to_water * vec4(wpos, 1.0)).xyz;
	if (abs(l.x) > half_inner.x || abs(l.z) > half_inner.y) discard;
	ALBEDO = vec3(0.9, 0.95, 1.0);
	ALPHA = alpha;
}
"""
static var _ripple_shader: Shader
## a ripple ring's material, clipped to `tub`'s inner water rectangle (tests read the uniforms)
static func ripple_material(tub: Node3D) -> ShaderMaterial:
	if _ripple_shader == null: _ripple_shader = Shader.new(); _ripple_shader.code = RIPPLE_SHADER
	var m := ShaderMaterial.new(); m.shader = _ripple_shader
	m.set_shader_parameter("to_water", Projection(tub.global_transform.affine_inverse()))
	m.set_shader_parameter("half_inner", Vector2(INNER.x * 0.5, INNER.z * 0.5))
	m.set_shader_parameter("alpha", 0.5)
	return m
