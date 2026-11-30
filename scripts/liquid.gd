extends Node3D
## LIQUID in a container (Zeke 10-23: "a glass full of water and you can pour it into a different container").
## Child of a container prop (origin = the INSIDE's centre, axis = local Y, inside bottom at y = −height/2). The industry
## pattern (research §1; Half-Life: Alyx / Job Simulator style): a VOLUME per container + a surface shader that stays level and
## wobbles + a stream that is looks + bookkeeping — never a particle fluid.
##  · the inside is a cylinder (`radius`) or a box (`shape = "box"`, `half` = inner half-extents x/z: a toy boat's hull)
##  · how much it can hold at any tilt = the liquid whose level just reaches the LOWEST rim point; anything over pours out
##    there (numerical integration over the cross-section, in columns)
##  · the level the shader shows = the horizontal plane that leaves exactly `volume` below it (bisection, same integral —
##    works upright, tilted, on its side and upside down)
##  · POUR RATE (spec §5 "pour stream looks flat/2D"; 10-27): over the lip like a sharp-crested WEIR, Q = Cd·⅔·√(2g)·b·H^1.5
##    (H = how far the level stands over the lip, b = the wetted lip chord) — so more tilt / a fuller vessel pours faster and
##    a pour tails off as it empties; the jet leaves at Torricelli's √(2gH)
##  · the STREAM: a ballistic arc drawn as a real 3D TUBE whose radius follows continuity (Q = π r² v: it necks down as it
##    falls) and breaks into drops near the end (Plateau–Rayleigh). Where it lands: inside another container's mouth → that
##    one fills; a pool → it joins it; a table/floor → a PUDDLE (puddles.gd); anything else → it runs off
##  · IMMERSION (spec §5 P1 "empty beaker floats like a sealed air ball; it never fills by immersion"; 10-27): when my
##    mouth is under a pool's surface, the water inside and outside share ONE level — I fill (or drain) toward it through
##    the wetted mouth at orifice speed Q = Cd·A·√(2gΔh), air going out the same opening (two-way "glug": half the area
##    each way). Mouth-DOWN under water, the air above the highest rim point is TRAPPED (an inverted glass stays half air
##    and keeps floating; air can't appear from nothing, so a full one stays full). Water inside is part of my MASS, the
##    pool's Archimedes acts on my OUTER envelope — so an open beaker floods and sinks, an inverted one floats on its air
##  · COLOUR (spec §5 "mixing colours should reflect added liquid even for small additions"; 10-27): each liquid carries a
##    DYE (its pure look) and a CONCENTRATION (water = 0). Mixing is volume-weighted on the dye AMOUNT (mass conservation);
##    what you see follows Beer–Lambert (tint = 1 − e^(−k·c), normalised): absorbance is linear in concentration, so a 5 %
##    splash of juice already tints a glass ~20 % of the way — a linear RGB blend showed it as 5 %, i.e. nothing
##  · (for comparison — Blade & Sorcery's liquid containers, studied 10-27, method only: the pour starts past a FILL-dependent
##    tilt angle mapped linearly between two constants, flows at a constant speed, and the stream is a colliding particle
##    effect that receivers catch; contents are a list of liquids by level. We keep the geometric hold + the weir instead:
##    the start angle and the rate then come out of the vessel's real shape and fill, with no per-vessel tuning)
##  · AUTHORITY: the peer that simulates the container works out its pour/fill; volumes are synced through Water (server)

const RHO := 1000.0
const _PP = preload("res://scripts/perf_probe.gd")
const CLEAR := Color(0.55, 0.78, 0.95, 0.5)     ## plain water's look (dye concentration 0)
const DYE_K := 5.0                               ## Beer–Lambert steepness: 5 % of a dye → ~21 % of its tint, 20 % → ~64 %
var shape := "cylinder"                          # "cylinder" (radius) | "box" (half)
var radius := 0.035                  # inner
var half := Vector2(0.04, 0.04)      # box: inner half-extents (x, z)
var height := 0.11                   # inner
var volume := 0.0                    # m³
var dye := CLEAR                     # the colouring liquid's own look
var conc := 0.0                      # its concentration (volume fraction of dyed liquid) — plain water = 0
var _mixing := false
var color := Color(0.55, 0.78, 0.95, 0.55):     # what you see. Assigning it = "this is a pure liquid of that look"
	set(v):
		color = v
		if not _mixing:
			dye = v; conc = 0.0 if _is_clear(v) else 1.0
var shell_kg := 0.2
var infinite := false                # a fountain/tap: never runs dry
var sealed := false                  # stoppered (a corked potion flask): sloshes but never pours — it spills only if it BREAKS
var displaces := false               # (a boat) the prop's colliders don't cover my inside: the pool adds my envelope to its
                                     # displacement (water_tub._submerged) — the hull floats on its air until it floods
var look := ""                      # (10-27, spec §7 P1 "potion liquid looks offset, flat") "ellipsoid": DRAW the liquid as the
var look_radii := Vector3.ZERO       #   round bulb it fills (inner radii) — the volume maths stays the equal-volume cylinder
var id := ""
var prop: RigidBody3D
var _liq: MeshInstance3D
var _mat: ShaderMaterial
var _stream: MeshInstance3D
var _sim: ArrayMesh
var _stream_pts: Array = []          # the stream to draw (physics leaves it here; _process builds the tube once per frame)
var _stream_dirty := false
var _smat: ShaderMaterial
var _wob := Vector2.ZERO             # surface tilt from sloshing (spring)
var _wob_v := Vector2.ZERO
var _prev_v := Vector3.ZERO
var pouring := 0.0                   # m³/s right now (for looks + tests)
var poured_into := ""
var lands := Vector3.ZERO           # where the stream ends (tests + me)
var land_kind := ""                  # vessel | pool | surface | air
var _hit_col: Object = null         # (fire-1104) what the stream's end hit (a burning prop ⇒ Fire.douse_local)
var immersed := false                # my mouth is under a pool's surface right now
var _imm_t := -10.0                  # when I last was (the server checks pool fills against it)
var lip_r := 0.0                     # the stream's radius at the lip (tests)
var _path_v: Array = []
var _hit_n := Vector3.UP
var _hit_static := false

const SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;
uniform vec4 body_color : source_color = vec4(0.55, 0.78, 0.95, 0.55);
uniform vec4 top_color : source_color = vec4(0.75, 0.9, 1.0, 0.75);
uniform vec3 plane_point = vec3(0.0);
uniform vec3 plane_normal = vec3(0.0, 1.0, 0.0);
varying vec3 wpos;
// world-anchored: the liquid's surface is a WORLD plane (it stays level as the glass tilts) — no pattern slides (zfight Z3)
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	if (dot(wpos - plane_point, plane_normal) > 0.0) discard;
	if (FRONT_FACING) { ALBEDO = body_color.rgb; ALPHA = body_color.a; }
	else { ALBEDO = top_color.rgb; ALPHA = top_color.a; NORMAL = normalize((VIEW_MATRIX * vec4(plane_normal, 0.0)).xyz); }
	ROUGHNESS = 0.05; SPECULAR = 0.7;
}
"""
## the stream: a glossy tube; near its end it beads up into drops that run down it (Plateau–Rayleigh breakup, faked by a
## scrolling stripe mask — UV.y runs lip → landing). Cheap: one tube, ~18 rings × 6 sides.
const STREAM_SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque, blend_mix;
uniform vec4 tint : source_color = vec4(0.6, 0.8, 1.0, 0.7);
void fragment() {
	float along = UV.y;
	float beads = sin(along * 90.0 - TIME * 38.0);
	if (along > 0.7 && beads < mix(-1.0, 0.6, (along - 0.7) / 0.3)) discard;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = tint.rgb; ALPHA = clamp(tint.a + fres * 0.35, 0.0, 0.95);
	ROUGHNESS = 0.02; SPECULAR = 0.9;
}
"""

static func _is_clear(c: Color) -> bool:
	return absf(c.r - CLEAR.r) + absf(c.g - CLEAR.g) + absf(c.b - CLEAR.b) < 0.04

func capacity() -> float:
	return 4.0 * half.x * half.y * height if shape == "box" else PI * radius * radius * height

func mouth_area() -> float:
	return 4.0 * half.x * half.y if shape == "box" else PI * radius * radius

## the look from the dye state (Beer–Lambert, see the header)
func _tint() -> void:
	var k := (1.0 - exp(-DYE_K * clampf(conc, 0.0, 1.0))) / (1.0 - exp(-DYE_K))
	_mixing = true; color = CLEAR.lerp(dye, k); _mixing = false

## `add` m³ of a liquid (dye `d`, concentration `c`) poured into me: dye AMOUNT is conserved, its colour mixes
## subtractively (geometric mean = adding absorbances), the look follows
func mix_in(add: float, d: Color, c: float) -> void:
	if add <= 0.0: return
	var a_me := conc * volume; var a_in := c * add
	var tot := volume + add
	if a_me + a_in > 1e-12:
		var f := a_in / (a_me + a_in)
		dye = Color(_gmix(dye.r, d.r, f), _gmix(dye.g, d.g, f), _gmix(dye.b, d.b, f), lerpf(dye.a, d.a, f))
	conc = (a_me + a_in) / maxf(tot, 1e-12)
	volume = tot
	_tint()

static func _gmix(a: float, b: float, f: float) -> float:
	return exp((1.0 - f) * log(maxf(a, 0.01)) + f * log(maxf(b, 0.01)))

## a synced copy of the mix (Water rows)
func set_mix(v: float, d: Color, c: float) -> void:
	volume = v; dye = d; conc = c; _tint()

func _ready() -> void:
	prop = get_parent() as RigidBody3D
	if prop and "prop_id" in prop: id = str(prop.prop_id)
	add_to_group("liquid")
	if not _is_clear(color): conc = 1.0; dye = color     # (set before _ready: initialisers skip the setter)
	var headless := DisplayServer.get_name() == "headless"
	if headless: return
	_liq = MeshInstance3D.new()
	if look == "ellipsoid" and look_radii != Vector3.ZERO:
		var sm := SphereMesh.new(); sm.radius = 1.0; sm.height = 2.0; sm.radial_segments = 28; sm.rings = 14
		_liq.mesh = sm; _liq.scale = look_radii * 0.98                     # (the level shader works in world space: any shape)
	elif shape == "box":
		var bm := BoxMesh.new(); bm.size = Vector3(half.x * 2.0 * 0.97, height * 0.99, half.y * 2.0 * 0.97); _liq.mesh = bm
	else:
		var cm := CylinderMesh.new()
		cm.top_radius = radius * 0.97; cm.bottom_radius = radius * 0.97; cm.height = height * 0.99; cm.radial_segments = 24
		_liq.mesh = cm
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	_liq.material_override = _mat; _liq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_liq); Solid.decor(_liq)
	_sim = ArrayMesh.new(); _stream = MeshInstance3D.new(); _stream.mesh = _sim; _stream.top_level = true
	var ssh := Shader.new(); ssh.code = STREAM_SHADER
	_smat = ShaderMaterial.new(); _smat.shader = ssh; _stream.material_override = _smat
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_stream); Solid.decor(_stream)

## ---------- geometry (container frame: axis Y, inside bottom at y = −height/2) ----------
## The cross-section as COLUMNS: (u, area) with u = the column's offset toward the LOW side of the rim (`lean`). A cylinder is
## symmetric (20 strips, any lean); a box depends on the lean (6×6 columns).
var _ccols := PackedVector2Array()
func _cols(lean: Vector2) -> PackedVector2Array:
	if shape == "box":
		var out := PackedVector2Array(); var n := 6
		var a := 4.0 * half.x * half.y / float(n * n)
		for i in n:
			for j in n:
				var x := -half.x + (i + 0.5) * 2.0 * half.x / n; var z := -half.y + (j + 0.5) * 2.0 * half.y / n
				out.append(Vector2(x * lean.x + z * lean.y, a))
		return out
	if _ccols.is_empty():
		var n := 20; var dx := 2.0 * radius / n
		for i in n:
			var x := -radius + (i + 0.5) * dx
			_ccols.append(Vector2(x, 2.0 * sqrt(maxf(radius * radius - x * x, 0.0)) * dx))
	return _ccols

## how far the rim reaches toward the low side (the lowest rim point's u)
func _rim_u(lean: Vector2) -> float:
	return absf(lean.x) * half.x + absf(lean.y) * half.y if shape == "box" else radius

func _tilt() -> Array:           # [tan(tilt), lean direction in container xz, cos tilt, sin tilt]
	var up_local: Vector3 = (global_transform.basis.inverse() * Vector3.UP).normalized()
	var ct: float = clamp(up_local.y, -1.0, 1.0)
	var lean := Vector2(-up_local.x, -up_local.z)          # the low side of the rim
	var st := sqrt(maxf(1.0 - ct * ct, 0.0))
	var t: float = 0.0 if ct >= 0.9999 else (st / max(ct, 0.02))
	if ct <= 0.02: t = 50.0                                 # on its side or upside down: it can't hold anything
	return [t, lean.normalized() if lean.length() > 1e-4 else Vector2(1, 0), ct, st]

## volume of the inside below a HORIZONTAL plane D metres above the inside-bottom centre (any orientation). A column at
## offset u, axial height s sits at world height s·cosθ − u·sinθ above that point.
func _vol_below(D: float, ct: float, st: float, cols: PackedVector2Array) -> float:
	var v := 0.0
	for col in cols:
		var u := col.x; var a := col.y
		if absf(ct) < 1e-3:
			if -u * st < D: v += a * height
		elif ct > 0.0:
			v += a * clampf((D + u * st) / ct, 0.0, height)
		else:
			v += a * (height - clampf((D + u * st) / ct, 0.0, height))
	return v

func max_hold() -> float:
	var tl := _tilt()
	if tl[2] <= 0.02: return 0.0
	var lean: Vector2 = tl[1]
	return _vol_below((height - _rim_u(lean) * tl[0]) * tl[2], tl[2], tl[3], _cols(lean))

## the level: the plane height D (above the inside-bottom centre) that leaves `volume` below it
func _level_D(tl: Array, cols: PackedVector2Array) -> float:
	var ext: float = height + _rim_u(tl[1]) + 0.01
	var lo := -ext; var hi := ext
	var v: float = minf(volume, capacity())
	for i in 24:
		var mid := (lo + hi) * 0.5
		if _vol_below(mid, tl[2], tl[3], cols) < v: lo = mid
		else: hi = mid
	return (lo + hi) * 0.5

## where the water inside is (world): the centroid of the liquid region (same columns). The pool needs it: the weight of
## what's inside acts THERE, not at the prop's centre — that is what keeps an inverted glass (air pocket up, water at
## its mouth) floating mouth-down like a diving bell, and makes a flooded hull's water slosh to the low side
func water_centroid() -> Vector3:
	var tl := _tilt(); var lean: Vector2 = tl[1]; var cols := _cols(lean); var D := _level_D(tl, cols)
	var ct: float = tl[2]; var st: float = tl[3]
	var su := 0.0; var ss := 0.0; var vt := 0.0
	for col in cols:
		var u := col.x; var lo := 0.0; var hi := height
		if absf(ct) < 1e-3:
			if -u * st >= D: continue
		elif ct > 0.0: hi = clampf((D + u * st) / ct, 0.0, height)
		else: lo = clampf((D + u * st) / ct, 0.0, height)
		var v := col.y * (hi - lo)
		if v <= 0.0: continue
		vt += v; su += u * v; ss += (lo + hi) * 0.5 * v
	if vt <= 0.0: return global_position
	var b := global_transform.basis
	var l3 := (b * Vector3(lean.x, 0, lean.y)).normalized()
	return _bottom() + b.y.normalized() * (ss / vt) + l3 * (su / vt)

func _bottom() -> Vector3:
	return global_transform * Vector3(0, -height * 0.5, 0)

## ---------- simulation ----------
func is_mine() -> bool:
	if prop == null: return true
	return not Net.online() or prop.owner_peer == Props.my_id() or (Net.is_server and prop.owner_peer == 1)

var _last_o := Vector3.INF
var _last_up := Vector3.ZERO
var _last_v := -1.0
var _last_wob := 1.0
func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_tick(delta)
	if _PP.on: _PP.add("liquid", Time.get_ticks_usec() - t0); if pouring > 0.0: _PP.count("pouring")

func _tick(delta: float) -> void:
	_slosh(delta)
	# at rest, nothing to do (bug sweep 10-23: 5 cups did the full integral + shader updates every tick)
	var b: Basis = global_transform.basis
	var o: Vector3 = global_transform.origin
	if pouring == 0.0 and o.is_equal_approx(_last_o) and b.y.is_equal_approx(_last_up) and is_equal_approx(volume, _last_v) and _wob.length() < 0.002 and _last_wob < 0.002: return
	_last_o = o; _last_up = b.y; _last_v = volume; _last_wob = _wob.length()
	pouring = 0.0; poured_into = ""; land_kind = ""; lip_r = 0.0
	var tl := _tilt(); var lean: Vector2 = tl[1]; var cols := _cols(lean)
	var path := []
	if not _immerse(tl, cols, delta) and volume > 1e-7:
		var excess := 0.0 if sealed else volume - max_hold()
		if excess > 1e-7:
			# the weir (header): H = the level over the lip, vertical; b = the wetted chord of the rim
			var ct: float = tl[2]; var st: float = tl[3]
			var rim_low: float = height * ct - _rim_u(lean) * st      # the lip, above the inside-bottom centre
			var H: float = maxf(_level_D(tl, cols) - rim_low, 0.0)
			var d: float = H / maxf(st, 0.1)                           # that depth measured in the rim's own plane
			var rr: float = _rim_u(lean)
			var chord: float = 2.0 * sqrt(maxf(2.0 * rr * d - d * d, 0.0)) if d < rr else 2.0 * rr
			if shape == "box": chord = minf(chord, 2.0 * maxf(half.x, half.y))
			var q: float = 0.6 * (2.0 / 3.0) * sqrt(2.0 * Strength.G) * chord * pow(H, 1.5) + 2e-5   # (+ a 20 mL/s drip floor)
			q = minf(q, 2e-3)
			var dv: float = min(q * delta, excess, volume)
			pouring = dv / delta
			var tp := Time.get_ticks_usec()
			path = _stream_path(H)
			_PP.add("liquid.path", Time.get_ticks_usec() - tp)
			if not path.is_empty(): lands = path.back()
			lip_r = clampf(sqrt(pouring / (PI * maxf(float(_path_v[0]), 0.1))), 0.0015, 0.014)   # continuity: Q = π r² v
			var tc := Time.get_ticks_usec()
			var dst = _catcher(path)
			_PP.add("liquid.catcher", Time.get_ticks_usec() - tc)
			if dst: poured_into = dst.id; land_kind = "vessel"
			if is_mine(): Water.transfer(self, dst, dv)
			# (fire-1104) a stream landing ON a prop that is burning or smoking puts it out (Fire clamps + syncs it)
			if dst == null and land_kind == "surface" and is_mine() and is_instance_valid(_hit_col) and _hit_col.get("prop_id") != null:
				Fire.douse_local(_hit_col, dv * 1000.0)
			# a stream that hits a table / the floor makes a PUDDLE there (every peer draws its own — looks only)
			if dst == null and land_kind == "surface" and _hit_static:
				var ta := Time.get_ticks_usec()
				Water.puddles.add(lands, _hit_n, dv, dye, conc)
				_PP.add("puddles.add", Time.get_ticks_usec() - ta)
	if _sim != null and (not path.is_empty() or not _stream_pts.is_empty()):
		_stream_pts = path if pouring > 0.0 else []; _stream_dirty = true
	_show(tl, cols)
	if prop and is_mine(): prop.mass = shell_kg + RHO * volume; prop.set_meta("shell_kg", shell_kg)

## IMMERSION (header). true = my mouth is under a pool: the pool and I share one level, nothing pours.
func _immerse(tl: Array, cols: PackedVector2Array, delta: float) -> bool:
	immersed = false
	if sealed or prop == null: return false
	var ct: float = tl[2]; var st: float = tl[3]; var ru := _rim_u(tl[1])
	var rim_c: Vector3 = global_transform * Vector3(0, height * 0.5, 0)
	var surf: float = Water.surface_at(rim_c)
	if is_nan(surf): return false
	var bot := _bottom().y
	var rim_low: float = bot + height * ct - ru * st
	var rim_high: float = bot + height * ct + ru * st
	if surf <= rim_low: return false
	immersed = true; _imm_t = Time.get_ticks_msec() / 1000.0
	var full_under := surf >= rim_high
	var v_eq := minf(_vol_below(minf(surf, rim_high) - bot, ct, st, cols), capacity())
	var dv := v_eq - volume
	if full_under and dv < 0.0: dv = 0.0        # a mouth wholly under water lets air OUT, never in: a full inverted glass stays full
	if absf(dv) < 1e-8: return true
	var wet := clampf((surf - rim_low) / maxf(rim_high - rim_low, 0.004), 0.0, 1.0)
	var head := clampf(surf - rim_low, 0.003, 0.3)
	var q := 0.6 * mouth_area() * wet * 0.5 * sqrt(2.0 * Strength.G * head)
	var step := signf(dv) * minf(absf(dv), q * delta)
	if is_mine(): Water.exchange(self, step)
	return true

## where the lowest rim point is, in the world
func _lip() -> Vector3:
	var tl := _tilt(); var d: Vector2 = tl[1]
	if shape == "box":       # an edge's middle when leaning along an axis, a corner when leaning diagonally
		return global_transform * Vector3(clampf(d.x * 3.0, -1.0, 1.0) * half.x, height * 0.5, clampf(d.y * 3.0, -1.0, 1.0) * half.y)
	return global_transform * Vector3(d.x * radius, height * 0.5, d.y * radius)

func _stream_path(head: float) -> Array:
	var lip := _lip()
	var out: Vector3 = (lip - global_transform * Vector3(0, height * 0.5, 0)); out.y = 0
	var s0: float = clamp(sqrt(2.0 * Strength.G * head), 0.15, 1.2)              # Torricelli
	var v0: Vector3 = (out.normalized() if out.length() > 1e-4 else Vector3.FORWARD) * s0
	var pts := [lip]; var p := lip; var v := v0
	_path_v = [s0]; _hit_static = false; _hit_col = null; _hit_n = Vector3.UP; land_kind = "air"
	var space := get_world_3d().direct_space_state
	for i in 18:
		var dt := 0.035
		var np: Vector3 = p + v * dt; v += Vector3(0, -Strength.G, 0) * dt
		var q := PhysicsRayQueryParameters3D.create(p, np, Layers.WORLD | Layers.PROPS | Layers.HELD)
		if prop: q.exclude = [prop.get_rid()]
		var h := space.intersect_ray(q)
		var ws: float = Water.surface_at(np)
		if not is_nan(ws) and np.y < ws and (h.is_empty() or (h.position as Vector3).y < ws):   # into a pool: it joins it
			var f: float = clampf((p.y - ws) / maxf(p.y - np.y, 1e-6), 0.0, 1.0)
			pts.append(p.lerp(np, f)); _path_v.append(v.length()); land_kind = "pool"; return pts
		if not h.is_empty():
			pts.append(h.position); _path_v.append(v.length()); land_kind = "surface"
			_hit_n = h.normal
			var col = h.collider
			_hit_col = col
			_hit_static = col is StaticBody3D or col is CSGShape3D     # puddles only on the world (a table, the floor), never on a prop that may move
			return pts
		pts.append(np); _path_v.append(v.length()); p = np
	return pts

## the container whose mouth the stream falls into (its mouth: the top face)
func _catcher(path: Array):
	if path.size() < 2: return null
	for c in get_tree().get_nodes_in_group("liquid"):
		if c == self: continue
		var mouth: Vector3 = c.global_transform * Vector3(0, c.height * 0.5, 0)
		var upv: Vector3 = c.global_transform.basis.y.normalized()
		if upv.y < 0.5: continue
		for i in range(1, path.size()):
			var a: Vector3 = path[i - 1]; var b: Vector3 = path[i]
			var da: float = (a - mouth).dot(upv); var db: float = (b - mouth).dot(upv)
			if da >= 0.0 and db < 0.003 and da > db:                     # crossed its mouth plane going down (or the ray
				var x: Vector3 = a.lerp(b, clampf(da / (da - db), 0.0, 1.0))  # stopped ON its rim: its collider is solid there)
				if c.shape == "box":
					var lx: Vector3 = c.global_transform.affine_inverse() * x
					if absf(lx.x) < c.half.x * 1.05 and absf(lx.z) < c.half.y * 1.05: return c
				else:
					var r: Vector3 = (x - mouth) - upv * (x - mouth).dot(upv)
					if r.length() < c.radius * 1.1: return c
	return null

func _slosh(delta: float) -> void:
	if prop == null or delta <= 0.0: return
	var v: Vector3 = prop.linear_velocity
	var acc: Vector3 = (v - _prev_v) / delta; _prev_v = v
	var a2 := Vector2(acc.x, acc.z).limit_length(30.0)
	_wob_v += (-_wob * 180.0 - _wob_v * 5.0 - a2 * 0.004) * delta        # a damped spring the motion kicks
	_wob += _wob_v * delta
	_wob = _wob.limit_length(0.35)

func _show(tl: Array, cols: PackedVector2Array) -> void:
	if _mat == null: return
	_liq.visible = volume > 1e-7
	if not _liq.visible: return
	var D := _level_D(tl, cols)                                   # the level, horizontal, at any orientation
	var on_axis: Vector3 = _bottom() + Vector3(0, D, 0)
	var n := Vector3(_wob.x, 1.0, _wob.y).normalized()
	_mat.set_shader_parameter("plane_point", on_axis)
	_mat.set_shader_parameter("plane_normal", n)
	_mat.set_shader_parameter("body_color", color)
	_mat.set_shader_parameter("top_color", Color(color.r * 1.15, color.g * 1.15, color.b * 1.15, min(color.a + 0.2, 0.95)))

## the stream as a TUBE (spec §5 P1 "the pour stream looks flat/2D" — it was a camera-facing ribbon, which reads as a
## flat strip in stereo). Radius from continuity: r = √(Q / (π v)).
## (10-31 puddle lag) built once per DRAWN frame, not every physics tick (a frame that catches up 12 ticks rebuilt it 12×), as
## shared ring vertices + an index list in packed arrays — the same tube, ~1/10 of the per-vertex script calls
const SIDES := 6
func _process(_d: float) -> void:
	if not _stream_dirty: return
	_stream_dirty = false
	var t1 := Time.get_ticks_usec()
	_draw_stream(_stream_pts)
	_PP.add("liquid.stream_mesh", Time.get_ticks_usec() - t1)

func _draw_stream(pts: Array) -> void:
	if _sim == null: return
	_sim.clear_surfaces()
	if pts.size() < 2 or pouring <= 0.0: return
	_smat.set_shader_parameter("tint", Color(color.r, color.g, color.b, clampf(color.a + 0.15, 0.45, 0.9)))
	var n := pts.size(); var row := SIDES + 1                  # (a ring repeats its first vertex: the seam gets u = 1)
	var vs := PackedVector3Array(); vs.resize(n * row)
	var ns := PackedVector3Array(); ns.resize(n * row)
	var uv := PackedVector2Array(); uv.resize(n * row)
	var last := float(n - 1)
	for i in n:
		var p: Vector3 = pts[i]
		var tg: Vector3 = ((pts[min(i + 1, n - 1)] as Vector3) - (pts[max(i - 1, 0)] as Vector3)).normalized()
		if tg.length() < 0.5: tg = Vector3.DOWN
		var sp: float = float(_path_v[i]) if i < _path_v.size() else 1.0
		var r: float = clampf(sqrt(pouring / (PI * maxf(sp, 0.1))), 0.0015, 0.014)
		var ax1 := tg.cross(Vector3.UP if absf(tg.y) < 0.95 else Vector3.RIGHT).normalized()
		var ax2 := tg.cross(ax1).normalized()
		for k in row:
			var a := TAU * k / SIDES
			var nrm := ax1 * cos(a) + ax2 * sin(a)
			vs[i * row + k] = p + nrm * r; ns[i * row + k] = nrm; uv[i * row + k] = Vector2(float(k) / SIDES, float(i) / last)
	var idx := PackedInt32Array(); idx.resize((n - 1) * SIDES * 6)
	var w := 0
	for i in n - 1:
		for k in SIDES:
			var a0 := i * row + k; var b0 := a0 + row
			idx[w] = a0; idx[w + 1] = b0; idx[w + 2] = b0 + 1; idx[w + 3] = a0; idx[w + 4] = b0 + 1; idx[w + 5] = a0 + 1; w += 6
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_NORMAL] = ns; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = idx
	_sim.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
