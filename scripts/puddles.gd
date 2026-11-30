extends Node3D
## PUDDLES (Zeke+Vale spec §5 P1, 10-27: "poured water should pool on table/floor, flow off slopes and cubes, and collect in
## lower containers" · "puddles should shrink away gradually after 10 seconds without disturbance; disturbance/addition
## resets timer" · "release fluid simulation resources on fade"). Child of the Water autoload (Water.puddles).
## The cheap, standard game approach (research: no shallow-water solver — a VOLUME per puddle, like the containers):
##  · a puddle is a thin FILM: on a flat surface water spreads until gravity balances surface tension, at a depth
##    h = 2·l_c·sin(θ/2), l_c = √(γ/ρg) ≈ 2.7 mm (de Gennes, Brochard-Wyart & Quéré, "Capillarity and Wetting Phenomena",
##    §2.1 "puddles"); θ ≈ 70° for water on wood/stone ⇒ ~3 mm. So its radius follows its volume: r = √(V / (π·h)) — a
##    glassful (0.25 L) spreads ~16 cm; it grows outward at a finite speed (~0.3 s time constant), never pops to size
##  · it can't be bigger than what it sits on: rays round its rim find the EDGE (a table's), and whatever won't fit runs
##    off that edge and makes (or feeds) a puddle on whatever is below — the floor, a lower table
##  · a stream landing in or right next to a puddle FEEDS it (dye mixes like a container's); two that grow into each other
##    MERGE (volume-weighted centre)
##  · IDLE 10 s with nothing added and nothing moving through it ⇒ it shrinks away over FADE s and its mesh is freed
##  · steep faces (normal.y < 0.7) hold no puddle: the water runs off
##  · looks only (each peer makes its own from the streams it sees) — no network traffic, capped at MAX puddles
##  · COST (10-31, Zeke 10-28/29 "pouring into a puddle lags the WHOLE game", worst = a full glass thrown + broken): every new
##    puddle made its OWN Shader — a ~50 ms compile on the main thread each, and a thrown glass asks for ~30 (pour in flight +
##    spill; the 12-cap churns) ⇒ 0.4–0.6 s frames (perf probe, harness puddlelag.py). Now ONE shader compiled at boot, the quad
##    shared, the MeshInstances pooled; a stream landing inside the area its water has already spread to (not just the drawn
##    radius, which lags SPREAD_T behind) feeds that puddle instead of starting a new one beside it
const FILM := 0.003
const IDLE := 10.0
const FADE := 6.0
const MAX := 12
const SPREAD_T := 0.3
const FAR_M := 40.0               ## (7A perf) a puddle (≤ ~1 m, a transparent layer) isn't drawn past this — it lives under the Water
                                  ##   autoload, outside the LOD kit's watched world, so it had no far range at all
const _PP = preload("res://scripts/perf_probe.gd")
var list: Array = []             # {at, n, vol, vol0, r, r_ok, edge, dye, conc, idle, fading, mi, mat}
var _t := 0.0
var _shader: Shader              # one for every puddle (compiled once, at boot)
var _quad: QuadMesh
var _pool: Array = []            # freed puddles' [MeshInstance3D, ShaderMaterial], hidden, for the next one

const SURFACE_SHADER := "res://scripts/water_surface.gdshader"
static var _nor_tex: Texture2D = load("res://textures/water_calm/nor.png") if ResourceLoader.exists("res://textures/water_calm/nor.png") else null
const SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, blend_mix;
uniform vec4 tint : source_color = vec4(0.55, 0.78, 0.95, 0.5);
uniform float seed = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = atan(p.y, p.x);
	float edge = 0.86 + 0.06 * sin(a * 3.0 + seed) + 0.04 * sin(a * 7.0 + seed * 2.3);   // an irregular, not-quite-round rim
	float d = length(p) / edge;
	if (d > 1.0) discard;
	ALBEDO = tint.rgb * 0.9;
	ALPHA = tint.a * (0.55 + 0.45 * smoothstep(1.0, 0.75, d));
	ROUGHNESS = 0.03; SPECULAR = 0.9; METALLIC = 0.0;
}
"""

func _vol_cap(r: float) -> float:
	return PI * r * r * FILM

func _ready() -> void:
	if DisplayServer.get_name() == "headless": return
	# (lk7a look pass) the shared flat-water shader (scripts/water_surface.gdshader: drifting CC0 normal map, fresnel, wet rim,
	# meniscus) — still ONE shader for every puddle, made here at boot; the inline SHADER below is the fallback
	if ResourceLoader.exists(SURFACE_SHADER): _shader = load(SURFACE_SHADER)
	else: _shader = Shader.new(); _shader.code = SHADER
	_quad = QuadMesh.new(); _quad.size = Vector2(2, 2); _quad.orientation = PlaneMesh.FACE_Y
	_pool.append(_make_mi())                   # (made at boot: its material's first use isn't mid-pour)

func _make_mi() -> Array:
	var mi := MeshInstance3D.new(); mi.mesh = _quad; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = FAR_M; mi.visibility_range_end_margin = FAR_M * 0.1   # (7A perf, Zeke "far puddles never drawn")
	var m := ShaderMaterial.new(); m.shader = _shader; mi.material_override = m
	if _nor_tex != null: m.set_shader_parameter("nor", _nor_tex); m.set_shader_parameter("has_nor", 1.0)
	add_child(mi); Solid.decor(mi)
	mi.visible = false
	return [mi, m]

## how far a puddle's water has spread by now (its drawn radius catches up over SPREAD_T)
func _reach(p: Dictionary) -> float:
	return maxf(float(p.r), minf(sqrt(float(p.vol) / (PI * FILM)), float(p.edge)))

## liquid landing at `at` on a surface with normal `n`
func add(at: Vector3, n: Vector3, dv: float, dye: Color, conc: float, _depth := 0) -> void:
	if dv <= 0.0: return
	if n.y < 0.7:                                # a steep face holds no puddle: it runs down off it (it used to just vanish)
		if _depth < 3: _fall(at + n.normalized() * 0.03, dv, dye, conc, _depth + 1)
		return
	for p in list:
		if absf((p.at as Vector3).y - at.y) < 0.03 and Vector2(p.at.x - at.x, p.at.z - at.z).length() < _reach(p) + 0.02:
			_feed(p, dv, dye, conc); return
	_PP.count("puddles.new")
	if list.size() >= MAX:                       # full: the oldest one goes (its resources with it)
		_free(list[0]); list.remove_at(0)
	var p := {"at": at, "n": n.normalized(), "vol": 0.0, "vol0": 0.0, "r": 0.0, "r_ok": 0.0, "edge": INF, "dye": dye, "conc": 0.0,
		"idle": 0.0, "fading": false, "mi": null, "mat": null, "spill": Vector3.INF, "spill_n": Vector3.UP}
	list.append(p)
	_feed(p, dv, dye, conc)

## a broken vessel's contents: straight down from where it broke
## water leaving a surface at `from`: straight down onto whatever static surface is below (not into open water)
func _fall(from: Vector3, v: float, dye: Color, conc: float, depth: int) -> void:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -3.0, 0), Layers.WORLD)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty() or not (h.collider is StaticBody3D or h.collider is CSGShape3D) or not is_nan(Water.surface_at(h.position)): return
	add(h.position, h.normal, v, dye, conc, depth)

func spill(at: Vector3, v: float, dye: Color, conc: float) -> void:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.05, 0), at + Vector3(0, -3.0, 0), Layers.WORLD)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty() or not (h.collider is StaticBody3D or h.collider is CSGShape3D): return
	if not is_nan(Water.surface_at(h.position)): return
	add(h.position, h.normal, v, dye, conc)

func _feed(p: Dictionary, dv: float, dye: Color, conc: float) -> void:
	var a_me: float = p.conc * p.vol; var a_in := conc * dv
	if a_me + a_in > 1e-12:
		var f := a_in / (a_me + a_in); var d0: Color = p.dye
		p.dye = Color(lerpf(d0.r, dye.r, f), lerpf(d0.g, dye.g, f), lerpf(d0.b, dye.b, f), lerpf(d0.a, dye.a, f))
	p.vol = float(p.vol) + dv
	p.conc = (a_me + a_in) / maxf(p.vol, 1e-12)
	p.idle = 0.0; p.fading = false               # addition resets the clock (spec)

func _free(p: Dictionary) -> void:
	if p.mi and is_instance_valid(p.mi):
		if _pool.size() < MAX: (p.mi as Node3D).visible = false; _pool.append([p.mi, p.mat])
		else: (p.mi as Node).queue_free()
	p.mi = null; p.mat = null

## (7A, Zeke 22:29: "ANY ordinary water is a source … spilled-glass puddles, a knocked-over cup") the spill nearest `at`
## within `near` m that still holds water: the dict | {}
func nearest(at: Vector3, near: float) -> Dictionary:
	var best := {}; var bd := near
	for p in list:
		if float(p.vol) <= 2e-7: continue
		var d := (p.at as Vector3).distance_to(at)
		if d <= bd: bd = d; best = p
	return best

## take up to v m³ out of spill p (a water-power draw): → what was taken; an emptied spill is freed on the next tick
func take(p: Dictionary, v: float) -> float:
	var g := clampf(v, 0.0, float(p.vol))
	p.vol = float(p.vol) - g; p.idle = 0.0; p.fading = false
	return g

func disturb(p: Dictionary) -> void:
	p.idle = 0.0; p.fading = false

func _physics_process(delta: float) -> void:
	if list.is_empty(): return
	var t0 := Time.get_ticks_usec()
	_tick(delta)
	_PP.add("puddles", Time.get_ticks_usec() - t0)

func _tick(delta: float) -> void:
	_t += delta
	var slow := _t >= 0.25                         # disturbance + merging checks at 4 Hz
	if slow: _t = 0.0
	var dead := []
	var runs := []
	for p in list:
		p.idle = float(p.idle) + delta
		if slow: _disturbed(p)
		if p.idle > IDLE:
			if not p.fading: p.fading = true; p.vol0 = p.vol
			p.vol = maxf(float(p.vol) - float(p.vol0) * delta / FADE, 0.0)
		if p.vol <= 2e-7: dead.append(p); continue
		if not p.fading and _flow(p, delta, runs): dead.append(p); continue
		var target := sqrt(float(p.vol) / (PI * FILM))
		if target > float(p.r_ok) + 0.01 and target < float(p.edge): _probe(p, minf(target, float(p.r_ok) + 0.05))   # outward, 5 cm a tick
		if target > float(p.edge):                 # it reached the edge: the rest runs off
			var over: float = float(p.vol) - _vol_cap(p.edge)
			target = p.edge
			if over > 1e-7:
				p.vol = _vol_cap(p.edge)
				if p.spill != Vector3.INF: runs.append([p.spill, over, p])
		if target > float(p.r): p.r = lerpf(float(p.r), target, minf(delta / SPREAD_T, 1.0))
		else: p.r = target                          # shrinking follows the volume at once
		_draw(p)
	for p in dead: _free(p); list.erase(p)
	for r in runs:                                  # (after the loop: adding may reshuffle the list)
		if r.size() > 3: _fall(r[0], r[1], r[2].dye, r[2].conc, 1)    # a puddle that ran off the end of its slope
		else: _runoff(r[0], r[1], r[2])
	if slow: _merge()

## rays round the rim at radius r: does the surface carry on? (an edge = a ray that misses, or lands > 2 cm below the
## puddle's plane; a surface that RISES is a wall it laps against — its volume used to vanish there, bug pass 1). The
## edge is then the last radius that was all surface
func _probe(p: Dictionary, r: float) -> void:
	_PP.count("puddles.probe")
	var space := get_world_3d().direct_space_state
	var at: Vector3 = p.at
	for k in 8:
		var a := TAU * k / 8.0
		var o := at + Vector3(cos(a), 0, sin(a)) * r
		var q := PhysicsRayQueryParameters3D.create(o + Vector3(0, 0.04, 0), o + Vector3(0, -0.04, 0), Layers.WORLD)
		var h := space.intersect_ray(q)
		var rise: float = (p.n as Vector3).dot((h.position as Vector3) - at) if not h.is_empty() else -1.0
		if rise > 0.02: continue                   # the surface RISES there (the foot of a ramp, a wall): it laps against it, not off it
		if h.is_empty() or rise < -0.02:            # (vs the puddle's own plane: a sloped puddle's downhill side isn't an edge)
			p.edge = maxf(float(p.r_ok), 0.02)
			# where it runs off to: just past the edge, straight down
			var past := at + Vector3(cos(a), 0, sin(a)) * (r + 0.02)      # just past the probe that found no surface
			var q2 := PhysicsRayQueryParameters3D.create(past + Vector3(0, 0.02, 0), past + Vector3(0, -3.0, 0), Layers.WORLD)
			var h2 := space.intersect_ray(q2)
			if not h2.is_empty() and (h2.position as Vector3).y < at.y - 0.02 and is_nan(Water.surface_at(h2.position)):
				p["spill"] = h2.position; p["spill_n"] = h2.normal
			return
	p.r_ok = r

## FLOW (bug pass 1, 10-27 — spec §5 "poured water should … flow off slopes"): a puddle was a disc wherever it landed, so
## water poured on the dais ramp or the tilted seesaw just sat there. Physics: a drop/film stays pinned on an incline only
## while ρ·g·V·sinα < γ·w·(cosθr − cosθa) (Furmidge 1962; contact-angle hysteresis ~0.3 for water on wood/stone ⇒
## ~0.02 N/m of rim) — for a 3 mm film any slope over ~1° wins, so it RUNS (a rivulet). Games do the same cheap thing
## (decal/blob puddles that slide along the surface gradient rather than a shallow-water solve): the puddle's centre
## moves down the slope (gravity projected on the surface) at a rivulet's pace, re-finds the surface under it each tick,
## and when the surface ends it falls to what's below — where it pools, merges, or flows on. Returns true = it left.
const SLIP_SIN := 0.035          ## sin 2°: flatter than this it stays (floors/tables are never perfectly level in a mesh)
const FLOW_K := 1.5              ## m/s per unit sinα — ~0.3 m/s down the 11° dais ramp
const FLOW_MAX := 0.5
func _flow(p: Dictionary, delta: float, runs: Array) -> bool:
	var n: Vector3 = p.n
	var sa := sqrt(maxf(0.0, 1.0 - n.y * n.y))
	if sa < SLIP_SIN: return false
	var down := (Vector3.DOWN - n * n.dot(Vector3.DOWN)).normalized()      # gravity along the surface
	var at: Vector3 = p.at
	var to := at + down * minf(FLOW_K * sa, FLOW_MAX) * delta
	p.idle = 0.0                                                          # still running: not "idle"
	var q := PhysicsRayQueryParameters3D.create(to + n * 0.04, to - n * 0.04, Layers.WORLD)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty() or not is_nan(Water.surface_at(h.position)) or (h.normal as Vector3).y < 0.7:
		runs.append([to + down * 0.02 + Vector3(0, 0.02, 0), p.vol, p, true])   # off the end of the slope (into water: it joins it)
		return true
	p.at = h.position; p.n = (h.normal as Vector3).normalized()
	p.r_ok = 0.0; p.edge = INF                                            # a new place: find its rim again
	return false

func _runoff(to: Vector3, v: float, from: Dictionary) -> void:
	add(to, from.get("spill_n", Vector3.UP), v, from.dye, from.conc)

## something moving through a puddle (a rolling ball, a dragged box, a foot-high prop) is a disturbance (spec)
func _disturbed(p: Dictionary) -> void:
	for b in Impacts._active.values():
		if not is_instance_valid(b) or b.sleeping or b.linear_velocity.length() < 0.25: continue
		var bp: Vector3 = b.global_position
		if absf(bp.y - (p.at as Vector3).y) < 0.25 and Vector2(bp.x - p.at.x, bp.z - p.at.z).length() < float(p.r) + 0.05:
			disturb(p); return

func _merge() -> void:
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a: Dictionary = list[i]; var b: Dictionary = list[j]
			if absf((a.at as Vector3).y - (b.at as Vector3).y) > 0.03: continue
			if Vector2(a.at.x - b.at.x, a.at.z - b.at.z).length() < float(a.r) + float(b.r):
				var tot: float = float(a.vol) + float(b.vol)
				a.at = (a.at as Vector3).lerp(b.at, float(b.vol) / maxf(tot, 1e-12))
				_feed(a, b.vol, b.dye, b.conc)
				a.r = maxf(float(a.r), float(b.r)); a.r_ok = 0.0; a.edge = INF    # a new centre: find its edge again
				_free(b); list.remove_at(j)
				return                                   # one merge per pass (indices moved)

func _draw(p: Dictionary) -> void:
	if DisplayServer.get_name() == "headless": return
	if p.mi == null:
		_PP.count("puddles.new_mesh")
		var e: Array = _pool.pop_back() if not _pool.is_empty() else _make_mi()
		(e[1] as ShaderMaterial).set_shader_parameter("seed", randf() * 10.0)
		(e[0] as Node3D).visible = true
		p.mi = e[0]; p.mat = e[1]
	var n: Vector3 = p.n
	var x := n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized(); var z := x.cross(n).normalized()
	var r: float = maxf(float(p.r), 0.005)
	(p.mi as MeshInstance3D).global_transform = Transform3D(Basis(x * r, n, z * r), (p.at as Vector3) + n * 0.0015)
	var k := (1.0 - exp(-5.0 * clampf(float(p.conc), 0.0, 1.0))) / (1.0 - exp(-5.0))
	var col: Color = Color(0.55, 0.78, 0.95, 0.5).lerp(p.dye, k)
	(p.mat as ShaderMaterial).set_shader_parameter("tint", Color(col.r, col.g, col.b, clampf(col.a, 0.35, 0.8)))

## for tests + me
func state() -> Array:
	var out := []
	for p in list:
		out.append({"at": [snappedf(p.at.x, 0.001), snappedf(p.at.y, 0.001), snappedf(p.at.z, 0.001)], "litres": snappedf(float(p.vol) * 1000.0, 0.0001),
			"r": snappedf(float(p.r), 0.001), "idle": snappedf(float(p.idle), 0.01), "fading": p.fading, "edge": -1.0 if p.edge == INF else snappedf(float(p.edge), 0.001)})
	return out

func clear() -> void:
	for p in list: _free(p)
	list.clear()
