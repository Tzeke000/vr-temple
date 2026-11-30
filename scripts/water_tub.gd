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
var _water_mat: ShaderMaterial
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
	# (props-1105, Zeke 10-29: "looking DOWN INTO the boat it looks like there's water inside it") the water is a box whose top
	# face is the surface — a floating hull sits IN it, so the surface showed through the inside of the boat. Games clip the
	# water surface inside hulls (e.g. Crest's "clip surface" inputs, Sea of Thieves' hull masks): this surface's shader
	# discards itself inside up to 4 floating hulls (group water_clip, meta water_clip = their inside outline), set per frame.
	# Same look as the StandardMaterial3D it replaces (alpha 0.45, glossy, the CC0 normal map drifting); ONE shader per tub,
	# built here at boot (the puddle-lag rule)
	var m := ShaderMaterial.new(); m.shader = _surface_shader()
	m.set_shader_parameter("albedo", Color(0.35, 0.62, 0.85, 0.45))
	if ResourceLoader.exists("res://textures/water_calm/nor.png"):   # (10-26) a real rippling surface (CC0 normal map, drifts)
		m.set_shader_parameter("nor", load("res://textures/water_calm/nor.png")); m.set_shader_parameter("has_nor", 1.0)
	_water.material_override = m
	_water_mat = m
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(_water); Solid.decor(_water)
	# (10-31, Zeke 10-29 "when the water balls fall back they stay BALLS and visibly SINK into the tub"): a splash drop that
	# falls back meets this box (the water's own volume) and is gone — it merges, as a drop does
	if DisplayServer.get_name() != "headless":
		var pc := GPUParticlesCollisionBox3D.new(); pc.name = "DropsMerge"
		pc.size = Vector3(INNER.x, LEVEL, INNER.z); pc.position = Vector3(0, LEVEL * 0.5, 0); add_child(pc)
		FX.prewarm([to_global(Vector3(0, 0.05, 0))])          # (splash2-1107) the shared pool compiles at load, not on a splash
	var sign_ := Label3D.new(); sign_.text = "WILL IT FLOAT?"; sign_.pixel_size = 0.002; sign_.font_size = 40; sign_.outline_size = 8; TextBoard.board(sign_)
	sign_.position = Vector3(0, 0.9, -(INNER.z * 0.5 + 0.1)); add_child(sign_)

func _inside_xz(local: Vector3, margin: float) -> bool:
	return abs(local.x) < INNER.x * 0.5 + margin and abs(local.z) < INNER.z * 0.5 + margin

var _drift := Vector2.ZERO
var _clip_t := 0.0
var _clippers: Array = []
var clip_hulls := 0                ## (tests) hulls the surface is clipped for this frame
func _process(delta: float) -> void:
	_splash_watch(Time.get_ticks_msec() * 0.001)                  # (splash2-1107) the fountain basin has no _water_mat: before the gate
	if _water_mat == null: return
	_drift += Vector2(0.012, 0.007) * delta                      # the surface drifts slowly
	_water_mat.set_shader_parameter("drift", _drift)
	_clip_t -= delta
	if _clip_t <= 0.0: _clip_t = 1.0; _clippers = get_tree().get_nodes_in_group("water_clip")
	var inv := []; var shp := []; var ys := []
	for h in _clippers:
		if not is_instance_valid(h) or not (h as Node3D).is_visible_in_tree() or inv.size() >= 4: continue
		var l: Vector3 = global_transform.affine_inverse() * (h as Node3D).global_position
		if not _inside_xz(l, 0.3) or l.y > LEVEL + 0.3 or l.y < -0.1: continue
		var c: Array = h.get_meta("water_clip")
		inv.append(Projection((h as Node3D).global_transform.affine_inverse()))
		shp.append(Vector4(c[0], c[1], c[2], c[3])); ys.append(Vector2(c[4], c[5]))
	clip_hulls = inv.size()
	while inv.size() < 4: inv.append(Projection()); shp.append(Vector4.ZERO); ys.append(Vector2.ZERO)
	_water_mat.set_shader_parameter("hulls", clip_hulls)
	if clip_hulls > 0:
		_water_mat.set_shader_parameter("hull_inv", inv); _water_mat.set_shader_parameter("hull_shape", shp); _water_mat.set_shader_parameter("hull_y", ys)

## inside a hull's outline? (the same test the surface shader makes — tests check the shader's sums against it)
static func in_hull(local: Vector3, c: Array) -> bool:
	var hz: float = c[3] if local.x < c[1] else c[3] * (c[2] - local.x) / maxf(c[2] - c[1], 1e-4)
	return local.x > c[0] and local.x < c[2] and absf(local.z) < hz and local.y > c[4] and local.y < c[5]

const SURFACE_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;
uniform vec4 albedo : source_color = vec4(0.35, 0.62, 0.85, 0.45);
uniform sampler2D nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float has_nor = 0.0;
uniform vec2 drift = vec2(0.0);
uniform int hulls = 0;
uniform mat4 hull_inv[4];          // world → each hull's frame
uniform vec4 hull_shape[4];        // x_stern, x_taper, x_stem, half_width
uniform vec2 hull_y[4];            // floor, gunwale
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	for (int i = 0; i < 4; i++) {
		if (i >= hulls) break;
		vec3 l = (hull_inv[i] * vec4(wpos, 1.0)).xyz;
		vec4 s = hull_shape[i];
		float hz = l.x < s.y ? s.w : s.w * (s.z - l.x) / max(s.z - s.y, 1e-4);
		if (l.x > s.x && l.x < s.z && abs(l.z) < hz && l.y > hull_y[i].x && l.y < hull_y[i].y) discard;
	}
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
	ROUGHNESS = 0.04;
	SPECULAR = 0.8;
	if (has_nor > 0.5) { NORMAL_MAP = texture(nor, UV * 3.0 + drift).rgb; NORMAL_MAP_DEPTH = 0.6; }
}
"""
static var _surf_shader: Shader
static func _surface_shader() -> Shader:
	if _surf_shader == null: _surf_shader = Shader.new(); _surf_shader.code = SURFACE_SHADER
	return _surf_shader

func _physics_process(delta: float) -> void:
	var surf_y := global_position.y + LEVEL
	for p in Impacts._active.values():                     # awake props only (the impact system keeps that set; #6)
		if not is_instance_valid(p) or p.freeze or p.sleeping: continue   # kinematic copies (someone else simulates it) / asleep
		var l := to_local(p.global_position)
		if not _inside_xz(l, 0.2) or p.global_position.y - 0.5 > surf_y: continue
		var sub := _submerged(p, surf_y)                       # [volume m³, centre]
		if sub[0] <= 0.0: _madd.erase(p.get_instance_id()); continue
		# (splash2-1107) the entry SPLASH moved to _splash_watch (each client, from the motion it sees — a thing someone ELSE
		# simulates splashes too; this loop only runs where the prop is simulated, i.e. mostly the headless server)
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
## (water-1105) `flow` = the water's own velocity there (the river's current): drag works on the speed RELATIVE to the water
func _water_force(p, sub: Array, delta: float, flow := Vector3.ZERO) -> void:
	var vol_o := maxf(_outer_volume(p), 1e-6)
	var vsub: float = sub[0]
	var frac: float = clampf(vsub / vol_o, 0.0, 1.0)
	var r_c: Vector3 = (sub[1] as Vector3) - p.global_position
	var v_rel: Vector3 = p.linear_velocity + p.angular_velocity.cross(r_c) - flow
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
	PhysSafe.force_at(p, m * a - m * g, r_c, "water_tub.gd:_water_force")                         # (the engine still applies m·g itself)
	# (10-27) the water INSIDE an open vessel weighs where it sits (liquid.water_centroid), not at the prop's centre of mass
	# (prop.mass carries it there): the difference is a torque — an inverted glass stays mouth-down on its air, a heeled
	# hull's flood water pulls toward the low side
	for lq in _vessels(p):
		var mw: float = RHO * float(lq.volume)
		if mw < 1e-4: continue
		var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
		var com: Vector3 = p.global_position + (st.center_of_mass if st else Vector3.ZERO)
		PhysSafe.torque(p, (lq.water_centroid() - com).cross(Vector3(0, -mw * G, 0)), "water_tub.gd:_water_force")
	var w: Vector3 = p.angular_velocity
	var l := pow(vol_o, 1.0 / 3.0)
	var tau := -0.08 * RHO * pow(l, 5.0) * w.length() * w * frac
	PhysSafe.torque(p, tau, "water_tub.gd:_water_force")
	p.angular_velocity *= PhysSafe.factor(1.0 - minf(1.0 * frac * delta, 0.3), "water_tub.gd:_water_force")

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
			if k == "prism": pv = load("res://scripts/prop.gd").prism_area(PackedVector2Array(pt.pts)) * s3.y   # (its outline, not its box)
			var xf: Transform3D = p.global_transform * (pt.o as Transform3D)
			var r := _sample_box(xf, e, pv, surf_y, 3) if k == "box" or k == "prism" else _sample(xf, e, pv, surf_y, 3)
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

## (splash2-1107) a hand slap / xr_probe: the shared POOLED splash (splash_fx.gd) — no new particle node per splash (the old
## one built a GPUParticles3D + material + mesh every time: a first-splash shader compile and garbage per slap)
func splash(at: Vector3, speed: float, size: float) -> void:
	var k := clampf(speed * size * 2.0, 0.15, 3.0)            # the ring: speed × size
	var st: Dictionary = FX.strength(FX.HAND_KG, speed, size, 1.2)    # (splashlook-1107) the spray: a flat slap's impact energy
	FX.throw(at + Vector3(0, 0.01, 0), st.k, st.big)
	if DisplayServer.get_name() != "headless": _ripple(at, k, size)

# ================================================================ SPLASHES v2 (splash2-1107, Zeke 11-07 "SPLASHES for ITEMS")
## Anything going IN through this water's surface FAST splashes — a thrown/dropped prop (scaled by its entry speed × its
## size) and a player's BODY jumping or falling in (scaled by the vertical speed: a big crown + a deep "whump" + a big
## ring). A gentle set-down or slowly wading in: nothing (the ripple rings already show it). Each client watches what IT
## sees — its own body, the other players' synced heads, every awake prop's synced motion (Impacts' active set) — so a
## networked thing splashes for everyone with NOTHING new on the wire. Pool + budget = splash_fx.gd (shared with hands).
const FX := preload("res://scripts/splash_fx.gd")
const OBJ_MIN := 1.3                       ## m/s through the surface going in (a hand setting a thing down: ≲ 0.5)
const OBJ_MIN_VY := 0.45                   ## …and at least this much of it DOWNWARD (a thing floating along doesn't splash)
const BODY_MIN := 2.2                      ## m/s DOWN for a body: a jump in from the bank ≈ 3–4, a fall off the bridge ≈ 10+;
                                           ##   walking down the bank's ≤ 40° slope ≈ 0.9, a VR crouch ≈ 1.5
const BODY_DROP := 1.2                     ## the body's splash point: this far under the eyes (the hips — the first bulk to hit)
const BODY_DEPTH := 0.35                   ## m of water needed under that point (no cannonball into an ankle-deep edge)
const XS_DT := 0.04                        ## motion sampled ≥ this far apart (a synced copy moves per network packet)
const XS_GAP := 0.6                        ## s between two splashes of the same thing / body
const XS_NEAR := 40.0                      ## m from my camera: farther things don't splash for me
var obj_splashes := 0                      ## (tests)
var body_splashes := 0                     ## (tests)
var last_xsplash := {}                     ## (tests) {at, speed, k, big, key, body}
var _xs := {}                              ## key -> [local pos, height over the surface, t]
var _xs_last := {}                         ## key -> t of its last splash

## the surface / floor heights in this node's frame (the river overrides: waves + its bed profile)
func surf_local(_l: Vector3, _now: float) -> float:
	return LEVEL
func bed_local(_l: Vector3) -> float:
	return 0.0

## a thing (body=false, size = its cube-root volume, m) or a body point at world `at`: did it just go IN through the
## surface fast? Throws the splash and returns its strength k (0…1), else -1. `now` = seconds (any steady clock).
## (splashlook-1107) `mass` kg (−1 = unknown: FALLBACK_DENSITY × size³) and `face` (FX.face_of) set the splash size: FX.strength
func cross_in(key, at: Vector3, now: float, body: bool, size := 0.2, mass := -1.0, face := 1.0) -> float:
	var l := to_local(at)
	if not _inside_xz(l, 0.0): _xs.erase(key); return -1.0
	var above := l.y - surf_local(l, now)
	var pv = _xs.get(key)
	if pv != null and now >= float(pv[2]) and now - float(pv[2]) < XS_DT: return -1.0   # keep the older sample (a real dt)
	_xs[key] = [l, above, now]
	if pv == null: return -1.0
	var d: Vector3 = l - (pv[0] as Vector3)
	var dt: float = now - float(pv[2])
	if dt <= 0.0 or dt > 0.35 or d.length() > 4.0: return -1.0                       # a hitch / a teleport / a reset
	if not (float(pv[1]) > 0.0 and above <= 0.0): return -1.0                       # only going IN (coming out: hands do that)
	var v := d / dt
	var vy := -v.y; var speed := v.length()
	var k := -1.0; var big := false
	if body:
		if vy < BODY_MIN: return -1.0                                               # wading in / stepping down the bank
		if surf_local(l, now) - bed_local(l) < BODY_DEPTH: return -1.0
		var sb: Dictionary = FX.strength(FX.BODY_KG, vy, 0.45, 1.0)                    # a person: 4 m/s → R 0.53 m, 7.5 m/s → 0.72 (full)
		k = sb.k; big = true                                                        # (a body always gets the big crown)
	else:
		if speed < OBJ_MIN or vy < OBJ_MIN_VY: return -1.0                            # a gentle set-down / floating along
		var m := mass if mass > 0.0 else FX.FALLBACK_DENSITY * size * size * size
		var so: Dictionary = FX.strength(m, speed, size, face)                       # impact energy ½mv² → crater R (¼ power)
		k = so.k; big = so.big
	if now - float(_xs_last.get(key, -100.0)) < XS_GAP: return -1.0
	_xs_last[key] = now
	var f: float = float(pv[1]) / (float(pv[1]) - above)                             # where it went through
	var c: Vector3 = (pv[0] as Vector3).lerp(l, clampf(f, 0.0, 1.0))
	var at_w := to_global(Vector3(c.x, surf_local(c, now), c.z))
	if body: body_splashes += 1
	else: obj_splashes += 1
	last_xsplash = {"at": at_w, "speed": snappedf(vy if body else speed, 0.01), "k": snappedf(k, 0.01), "big": big, "key": key, "body": body}
	_xring(at_w, k, big, size)
	FX.throw(at_w, k, big, global_basis * Vector3(v.x, 0, v.z), str(key))
	return k

## the ring a splash leaves (the tub: a fading torus; the river: one of its shader rings)
func _xring(at: Vector3, k: float, big: bool, size: float) -> void:
	if DisplayServer.get_name() == "headless": return
	_ripple(at, (1.0 + 2.0 * k) if big else (0.3 + 1.2 * k), maxf(size, 0.5 if big else 0.06))

## every frame on a client: me, the other players, the awake props — within XS_NEAR of my camera
func _splash_watch(now: float) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree(): return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var near := cam.global_position
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("get_pose"):
		var head = pl.get_pose().get("head")
		if head is Transform3D: cross_in("me", (head as Transform3D).origin - Vector3(0, BODY_DROP, 0), now, true)
	for id in Net._remotes:
		var r = Net._remotes[id]
		if is_instance_valid(r) and r.get("_head") and (r._head as Node3D).global_position.distance_to(near) < XS_NEAR:
			cross_in("body_%s" % id, (r._head as Node3D).global_position - Vector3(0, BODY_DROP, 0), now, true)
	for p in Impacts._active.values():
		if is_instance_valid(p) and (p as Node3D).global_position.distance_to(near) < XS_NEAR:
			var sz := pow(maxf(_outer_volume(p), 1e-6), 1.0 / 3.0)
			# its BOTTOM (≈ half its size under the centre): a light thing is slowed by the water before its centre gets in
			cross_in(p.get_instance_id(), p.global_position - Vector3(0, 0.5 * sz, 0), now, false, sz, (p as RigidBody3D).mass if p is RigidBody3D else -1.0, _face(p))

var _faces := {}                           ## prop instance id -> its entry face (FX.face_of, looked up once)
func _face(p: Node) -> float:
	var id := p.get_instance_id()
	if not _faces.has(id): _faces[id] = FX.face_of(p)
	return float(_faces[id])

func _ripple(at: Vector3, k: float, size: float) -> void:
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
