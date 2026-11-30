extends Node3D
## INTERSTATE — a REAL interchange (Zeke 10-31: "get INTERSTATES the same way as Manhattan"). The centrelines, lane
## counts, bridges, layers and sign text come from OpenStreetMap (data/highway/<id>.json, made by
## tools/city2/osm_highway.py — map data © OpenStreetMap contributors, ODbL; CREDITS.txt); the deck heights are solved
## there (layer × 7.5 m, grades ≤ 4 % mainline / 6 % ramps, shared nodes share a height). This file only sweeps them.
## Local frame: metres, +X east, +Z south, origin = the square's centre, grass = y 0, asphalt at grade = y 0.06.
## Placed + streamed by destinations.gd (a slot in the real-cities row); scenes/highway_test.tscn shows it alone.
##
## CROSS-SECTION (real, US/AASHTO + MUTCD): lanes 3.66 m (a 1-lane ramp 4.9 m); shoulders 3.0 m right / 1.2 m left
## (ramps 2.4 / 1.2); crossfall 1.5 % toward the right, superelevated up to 6 % on the ramp curves (toward the inside);
## paint 15 cm: solid white right edge, solid yellow left edge, white lane lines 3 m dash / 9 m gap.
## STRUCTURE by height above the grass (y): < 0.5 m at grade · 0.5–4 m on fill between concrete retaining walls with
## a steel W-beam guardrail (rail top 0.79 m, posts every 1.905 m = 6 ft 3 in) · ≥ 4 m a bridge deck (1.8 m of slab +
## girders, a concrete soffit, F-shape barriers 0.81 m tall on both edges) on hammerhead piers (from the JSON, ~30 m).
## Gores (a ramp lying on the mainline): the JSON's per-point flags open the barrier + edge line, and the ramp's first
## metres are sunk under the mainline's asphalt (no z-fight).
##
## RENDER COST (budget ≤ 150 draws, ≤ 200 k tris from any viewpoint): everything merged per 120 m cell into
##   DECK    asphalt + concrete + barriers + piers + gantry frames + sign panels, ONE vertex-coloured material,
##           ≤ DECK_RANGE, the only shadow casters
##   DETAIL  paint + guardrails + posts + light poles, ≤ DETAIL_RANGE (the paint is gone in the fog's haze by then),
##           no shadows
##   + one Label3D per sign panel (≤ 16, ≤ SIGN_RANGE)
## COLLIDERS: ONE StaticBody — the decks (top + walls + soffits + abutments) as a trimesh per cell, barriers + guardrails
## as boxes (≤ 8 m chords), piers (cap box + column cylinders), gantry posts/beams, poles, the ground box.
## Headless (the server): colliders only.
const CELL := 120.0
const DECK := 1.8                              ## slab + girders (a US highway bridge: 0.2 m slab on ~1.5 m girders)
const PIER_MIN := 4.0                          ## a bridge deck from here up; below it, fill between retaining walls
const FILL_MIN := 0.5                          ## below this the ramp is at grade (no walls, no guardrail)
const CF := 0.015                              ## crossfall (osm_highway.py sizes the gore sink with the same)
const E_MAX := 0.06                            ## superelevation cap (AASHTO e_max 6 % for urban ramps)
const PAINT_W := 0.15
const DASH := 3.0
const GAP := 9.0
const PAINT_LIFT := 0.02                       ## (≤ DETAIL_RANGE: no z-fight that close)
const DECK_RANGE := 900.0
const DETAIL_RANGE := 180.0
const SIGN_RANGE := 320.0
const GROUND_MARGIN := 60.0
const ASPHALT := Color(0.16, 0.16, 0.17)
const CONCRETE := Color(0.62, 0.6, 0.56)
const SOFFIT := Color(0.42, 0.41, 0.39)
const STEEL := Color(0.55, 0.57, 0.58)
const WHITE := Color(0.92, 0.92, 0.88)
const YELLOW := Color(0.9, 0.72, 0.15)
const SIGN_GREEN := Color(0.0, 0.42, 0.25)     ## MUTCD guide-sign green (FHWA green ≈ sRGB 0,107,63)
const GRASS := Color(0.33, 0.4, 0.22)
## F-shape barrier profile: (in from the deck edge, up) — 0.81 m tall (32 in), 0.6 m base, the 55° → 84° kink at 0.33 m
const F_SHAPE := [Vector2(0.0, -0.05), Vector2(0.0, 0.81), Vector2(0.2, 0.81), Vector2(0.25, 0.33), Vector2(0.6, 0.075), Vector2(0.6, -0.05)]

var data := {}
var body: StaticBody3D
var built_ms := 0
var counts := {"ways": 0, "lane_km": 0.0, "bridges": 0, "piers": 0, "signs": 0, "gantries": 0, "lights": 0, "shapes": 0,
	"barrier_m": 0.0, "guardrail_m": 0.0, "meshes": 0, "tris": 0, "labels": 0}
var _headless := DisplayServer.get_name() == "headless"
var _st := {}                                  ## "deck|cx|cz" / "detail|cx|cz" → SurfaceTool (vertices relative to the cell centre)
var _col := {}                                 ## Vector2i cell → Array of Vector3 (the deck trimesh, 3 per triangle)
var _hash := 0
static var _mat: StandardMaterial3D

func build(id: String) -> bool:
	var t0 := Time.get_ticks_msec()
	var f := FileAccess.open("res://data/highway/%s.json" % id, FileAccess.READ)
	if f == null: push_warning("highway: no interchange %s" % id); return false
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY: return false
	data = d
	if not data.has("buildings"): data["buildings"] = []
	name = "Highway"
	body = StaticBody3D.new(); body.name = "HighwaySolid"; body.set_meta("surface", "asphalt"); body.set_meta("city", true)   # (into the tree AFTER every shape: Jolt rebuilds a body's compound per added shape)
	_ground()
	var bridges := {}
	for w in data.ways:
		_way(w)
		if w.bridge: bridges[w.id] = true
	counts.bridges = bridges.size()
	for p in data.piers: _pier(p)
	for g in data.gantries: _gantry(g)
	_flush()
	add_child(body)
	built_ms = Time.get_ticks_msec() - t0
	return true

## where the return teleport pad goes: on the grass, ≥ 8 m off every ribbon and pier, under the stack (osm_highway.py)
func pad_spot() -> Vector3:
	var p: Array = data.get("pad", [0, 0])
	return Vector3(p[0], 0.0, p[1])

func describe() -> Dictionary:
	var d := {"name": data.get("name", ""), "credit": data.get("credit", ""), "built_ms": built_ms, "collider_hash": _hash}
	d.merge(counts)
	d.lane_km = snappedf(d.lane_km, 0.01); d.barrier_m = roundf(d.barrier_m); d.guardrail_m = roundf(d.guardrail_m)
	return d

# ---------------------------------------------------------------- ground: grass to the square + 60 m (like city2's Roadway)
func _ground() -> void:
	var S: float = float(data.size) + GROUND_MARGIN
	solid_box(Vector3(0, -0.2, 0), Vector3(S, 0.4, S))
	if _headless: return
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(S, 0.4, S); mi.mesh = bm
	mi.position = Vector3(0, -0.2, 0); mi.name = "Ground"
	var m := StandardMaterial3D.new(); m.albedo_color = GRASS; m.roughness = 0.97; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); Solid.decor(mi)

# ---------------------------------------------------------------- one way: deck ribbon, sides, paint, barriers, lights
func _way(w: Dictionary) -> void:
	var P := PackedVector3Array()
	var raw: Array = w.pts
	var fl: String = w.f
	var F := PackedInt32Array()
	for i in range(0, raw.size(), 3):
		var p := Vector3(raw[i], raw[i + 2], raw[i + 1])
		if P.size() and Vector2(p.x, p.z).distance_to(Vector2(P[-1].x, P[-1].z)) < 0.05: continue   # (a clip point on a node)
		P.append(p); F.append(fl[i / 3].hex_to_int())
	var n := P.size()
	if n < 2: return
	counts.ways += 1
	var hw: float = float(w.w) * 0.5
	var oneway: bool = w.oneway
	# tangents, right vectors, arc length, superelevation (oneway only: + = the right edge low)
	var T: Array[Vector3] = []; var R: Array[Vector3] = []; var S := PackedFloat32Array(); var K := PackedFloat32Array()
	for i in n:
		var a := P[maxi(i - 1, 0)]; var b := P[mini(i + 1, n - 1)]
		var t := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		T.append(t); R.append(Vector3(-t.z, 0, t.x))
		S.append(0.0 if i == 0 else S[i - 1] + Vector2(P[i].x - P[i - 1].x, P[i].z - P[i - 1].z).length())
	for i in n:
		var a := maxi(i - 1, 0); var b := mini(i + 1, n - 1)
		var ds := maxf(S[b] - S[a], 0.1)
		K.append((T[b] - T[a]).dot(R[i]) / ds)                   # signed curvature, + = turning right
	var E := PackedFloat32Array()
	for i in n:
		var k := 0.0; var c := 0
		for j in range(maxi(0, i - 5), mini(n, i + 6)): k += K[j]; c += 1
		E.append(clampf(CF + 2.5 * k / c, -E_MAX, E_MAX) if oneway else CF)
	counts.lane_km += float(w.lanes) * S[n - 1] / 1000.0
	# the deck's cross-section at each point: left edge, centre, right edge (top) + the structure's bottom
	var Lt: Array[Vector3] = []; var Rt: Array[Vector3] = []; var B := PackedFloat32Array()
	for i in n:
		var drop_r: float = hw * E[i]; var drop_l: float = -hw * E[i] if oneway else hw * CF
		Lt.append(P[i] - R[i] * hw - Vector3(0, drop_l, 0)); Rt.append(P[i] + R[i] * hw - Vector3(0, drop_r, 0))
		B.append(P[i].y - DECK if P[i].y >= PIER_MIN else 0.0)
	for i in n - 1:
		var j := i + 1
		var cell := _cell((P[i] + P[j]) * 0.5)
		# top (asphalt); a two-way street: left half + right half (the centre carries the crown)
		if oneway:                                                # (one plane: no seam down the centreline, where H1's rays go)
			_quad_both("deck", cell, [Lt[i], Rt[i], Rt[j], Lt[j]], Vector3.UP, ASPHALT)
		else:
			_quad_both("deck", cell, [Lt[i], P[i], P[j], Lt[j]], Vector3.UP, ASPHALT)
			_quad_both("deck", cell, [P[i], Rt[i], Rt[j], P[j]], Vector3.UP, ASPHALT)
		# sides: retaining wall to the grass (fill) or the deck's fascia (bridge)
		var side_c := CONCRETE if B[i] <= 0.0 else CONCRETE * 0.92
		for sd in [[Lt, -1.0], [Rt, 1.0]]:
			var e: Array = sd[0]; var nn: Vector3 = R[i] * float(sd[1])
			var q := [e[i], e[j], Vector3(e[j].x, B[j], e[j].z), Vector3(e[i].x, B[i], e[i].z)]
			if P[i].y > 0.2 or P[j].y > 0.2: _quad_both("deck", cell, q, nn, side_c)
		if B[i] > 0.0 and B[j] > 0.0:                             # soffit
			_quad_both("deck", cell, [Vector3(Lt[i].x, B[i], Lt[i].z), Vector3(Rt[i].x, B[i], Rt[i].z), Vector3(Rt[j].x, B[j], Rt[j].z), Vector3(Lt[j].x, B[j], Lt[j].z)], Vector3.DOWN, SOFFIT)
		if (B[i] > 0.0) != (B[j] > 0.0):                          # abutment: the fill's end face, under the bridge's first span
			var k := i if B[i] <= 0.0 else j; var o := j if k == i else i
			var dir := (P[o] - P[k]); dir.y = 0; dir = dir.normalized()
			_quad_both("deck", cell, [Lt[k], Rt[k], Vector3(Rt[k].x, 0, Rt[k].z), Vector3(Lt[k].x, 0, Lt[k].z)], dir, CONCRETE * 0.85)
	for k in [0, n - 1]:                                          # end caps (the square's edge / a junction)
		if P[k].y < 0.2: continue
		var cell := _cell(P[k])
		var dir: Vector3 = -T[k] if k == 0 else T[k]
		_quad_both("deck", cell, [Lt[k], Rt[k], Vector3(Rt[k].x, B[k], Rt[k].z), Vector3(Lt[k].x, B[k], Lt[k].z)], dir, CONCRETE * 0.85)
	_paint(w, P, R, S, E, F, hw, oneway)
	_edges(w, P, Lt, Rt, R, T, S, F, hw)

## lane paint: strips 15 cm wide, 2 cm proud of the deck, skipped where the ramp is sunk under the mainline (flag 4) and
## the edge lines skipped where that edge is open (a gore: flags 1 / 2)
func _paint(w: Dictionary, P: PackedVector3Array, R: Array[Vector3], S: PackedFloat32Array, E: PackedFloat32Array, F: PackedInt32Array, hw: float, oneway: bool) -> void:
	if _headless: return
	var lines := []                                               # [offset (+ right), colour, dashed, edge flag]
	var sl: float = w.sl; var sr: float = w.sr; var lanes: int = int(w.lanes)
	if oneway:
		var lw: float = (2.0 * hw - sl - sr) / lanes
		lines.append([-hw + sl, YELLOW, false, 1]); lines.append([hw - sr, WHITE, false, 2])
		for k in range(1, lanes): lines.append([-hw + sl + lw * k, WHITE, true, 0])
	else:
		var lw: float = (2.0 * hw - sl - sr) / lanes
		lines.append([-0.1, YELLOW, false, 0]); lines.append([0.1, YELLOW, false, 0])
		lines.append([-hw + sl, WHITE, false, 1]); lines.append([hw - sr, WHITE, false, 2])
		for k in range(1, lanes / 2): lines.append([-k * lw, WHITE, true, 0]); lines.append([k * lw, WHITE, true, 0])
	for i in P.size() - 1:
		var j := i + 1
		if (F[i] & 4) or (F[j] & 4): continue
		var cell := _cell((P[i] + P[j]) * 0.5)
		for ln in lines:
			var o: float = ln[0]
			if ln[3] and ((F[i] & int(ln[3])) or (F[j] & int(ln[3]))): continue
			var s0 := S[i]; var s1 := S[j]
			var cuts := [[s0, s1]]
			if ln[2]:                                             # dashes: 3 m on, 9 m off, phased by arc length
				cuts = []
				var c0 := floorf(s0 / (DASH + GAP)) * (DASH + GAP)
				while c0 < s1:
					var a := maxf(s0, c0); var b := minf(s1, c0 + DASH)
					if b > a: cuts.append([a, b])
					c0 += DASH + GAP
			for c in cuts:
				var ta: float = (c[0] - s0) / maxf(s1 - s0, 1e-4); var tb: float = (c[1] - s0) / maxf(s1 - s0, 1e-4)
				var pa := _deck_at(P, R, E, i, ta, o, oneway); var pb := _deck_at(P, R, E, i, tb, o, oneway)
				var ra := R[i].lerp(R[j], ta) * PAINT_W * 0.5; var rb := R[i].lerp(R[j], tb) * PAINT_W * 0.5
				var up := Vector3(0, PAINT_LIFT, 0)
				_quad_mesh("detail", cell, [pa - ra + up, pa + ra + up, pb + rb + up, pb - rb + up], Vector3.UP, ln[1])

## a point on the deck's top at offset o (+ right) from the centreline, t of the way from point i to i + 1
func _deck_at(P: PackedVector3Array, R: Array[Vector3], E: PackedFloat32Array, i: int, t: float, o: float, oneway: bool) -> Vector3:
	var c := P[i].lerp(P[i + 1], t); var r := R[i].lerp(R[i + 1], t).normalized(); var e := lerpf(E[i], E[i + 1], t)
	return c + r * o - Vector3(0, o * e if oneway else absf(o) * CF, 0)

## the edges: F-shape concrete barriers on a bridge (both edges), W-beam guardrail on fill, light poles on the mainline
func _edges(w: Dictionary, P: PackedVector3Array, Lt: Array[Vector3], Rt: Array[Vector3], R: Array[Vector3], T: Array[Vector3], S: PackedFloat32Array, F: PackedInt32Array, hw: float) -> void:
	var n := P.size()
	for side in [-1, 1]:
		var e: Array[Vector3] = Lt if side < 0 else Rt
		var flag := 1 if side < 0 else 2
		var inward: Array[Vector3] = []
		for i in n: inward.append(R[i] * -float(side))
		# runs of one kind: 2 = bridge barrier, 1 = guardrail, 0 = none
		var kind := PackedInt32Array()
		for i in n:                                              # (open = this point or a neighbour lies in a gore)
			var k := 0
			var open := F[i] | F[maxi(i - 1, 0)] | F[mini(i + 1, n - 1)]
			if not (open & (flag | 4)):
				if P[i].y >= PIER_MIN - 0.5 or (w.bridge and P[i].y >= 2.0): k = 2
				elif P[i].y >= FILL_MIN: k = 1
			kind.append(k)
		var run_start := 0
		for i in range(1, n + 1):
			if i < n and kind[i] == kind[run_start] and (i - run_start) < 400: continue
			var k := kind[run_start]
			var last := mini(i, n - 1)
			if k > 0 and last > run_start:
				if k == 2: _barrier(e, inward, run_start, last)
				else: _guardrail(e, inward, run_start, last)
			run_start = i
	# light poles: the mainline's right edge every ~70 m (davit arm over the shoulder, 12 m mounting height)
	if w.cls in ["motorway", "trunk"]:
		var nxt := 35.0
		for i in n:
			if S[i] < nxt: continue
			if F[i] & 14: continue                                # (not in a gore, nor on a sunk / fading stretch)
			nxt = S[i] + 70.0
			var base := Rt[i] + R[i] * (0.3 if P[i].y >= FILL_MIN else 1.2) + Vector3(0, 0.8 if P[i].y >= FILL_MIN else 0.0, 0)
			var cell := _cell(base)
			_box_mesh("detail", cell, Transform3D(Basis.from_scale(Vector3(0.22, 12.0, 0.22)), base + Vector3(0, 6.0, 0)), STEEL)
			var arm := base + Vector3(0, 11.9, 0) - R[i] * 1.6
			_box_mesh("detail", cell, Transform3D(Basis(R[i] * 3.2, Vector3.UP * 0.12, T[i] * 0.12), arm), STEEL)
			_box_mesh("detail", cell, Transform3D(Basis(R[i] * 0.8, Vector3.UP * 0.15, T[i] * 0.4), base + Vector3(0, 11.8, 0) - R[i] * 3.1), Color(1.0, 0.9, 0.7))
			solid_box(base + Vector3(0, 6.0, 0), Vector3(0.22, 12.0, 0.22))
			counts.lights += 1

## F-shape concrete barrier swept along an edge (points a..b), boxes ≤ 8 m for the collider
func _barrier(e: Array[Vector3], inward: Array[Vector3], a: int, b: int) -> void:
	for i in range(a, b):
		var j := i + 1
		counts.barrier_m += Vector2(e[j].x - e[i].x, e[j].z - e[i].z).length()
		if _headless: continue
		var cell := _cell((e[i] + e[j]) * 0.5)
		for k in F_SHAPE.size() - 1:
			var p0: Vector2 = F_SHAPE[k]; var p1: Vector2 = F_SHAPE[k + 1]
			var q := [e[i] + inward[i] * p0.x + Vector3(0, p0.y, 0), e[j] + inward[j] * p0.x + Vector3(0, p0.y, 0),
				e[j] + inward[j] * p1.x + Vector3(0, p1.y, 0), e[i] + inward[i] * p1.x + Vector3(0, p1.y, 0)]
			var d := p1 - p0; var n2 := Vector2(d.y, -d.x).normalized()         # the profile edge's normal (in, up)
			if n2.dot(Vector2(0.3, 0.4) - (p0 + p1) * 0.5) > 0.0: n2 = -n2         # (point away from the profile's inside)
			_quad_mesh("deck", cell, q, (inward[i] * n2.x + Vector3(0, n2.y, 0)).normalized(), CONCRETE)
	_chord_boxes(e, inward, a, b, 0.3, 0.86, 0.6)

## W-beam guardrail: the rail (0.31 m deep beam, top 0.79 m) 0.5 m in from the edge on posts every 1.905 m
func _guardrail(e: Array[Vector3], inward: Array[Vector3], a: int, b: int) -> void:
	var acc := 0.0; var next_post := 0.0
	for i in range(a, b):
		var j := i + 1
		var L := Vector2(e[j].x - e[i].x, e[j].z - e[i].z).length()
		counts.guardrail_m += L
		if _headless: continue
		var cell := _cell((e[i] + e[j]) * 0.5)
		var r0 := e[i] + inward[i] * 0.55; var r1 := e[j] + inward[j] * 0.55
		var nn := inward[i]
		_quad_mesh("detail", cell, [r0 + Vector3(0, 0.48, 0), r1 + Vector3(0, 0.48, 0), r1 + Vector3(0, 0.79, 0), r0 + Vector3(0, 0.79, 0)], nn, STEEL)
		_quad_mesh("detail", cell, [r0 + Vector3(0, 0.48, 0), r1 + Vector3(0, 0.48, 0), r1 + Vector3(0, 0.79, 0), r0 + Vector3(0, 0.79, 0)], -nn, STEEL * 0.8)
		while next_post <= acc + L:
			var p := e[i].lerp(e[j], (next_post - acc) / maxf(L, 1e-4)) + inward[i] * 0.35
			_box_mesh("detail", cell, Transform3D(Basis.from_scale(Vector3(0.15, 0.85, 0.15)), p + Vector3(0, 0.38, 0)), STEEL * 0.7)
			next_post += 1.905
		acc += L
	_chord_boxes(e, inward, a, b, 0.55, 0.85, 0.2)

## collider boxes along an edge: chords of ≤ 8 m (≤ 6° of turn), `inset` in from the edge, `h` tall, `thick` wide
func _chord_boxes(e: Array[Vector3], inward: Array[Vector3], a: int, b: int, inset: float, h: float, thick: float) -> void:
	var s := a
	while s < b:
		var t := s + 1
		while t < b and Vector2(e[t + 1].x - e[s].x, e[t + 1].z - e[s].z).length() <= 8.0 \
				and absf(inward[s].signed_angle_to(inward[t + 1], Vector3.UP)) < deg_to_rad(6.0): t += 1
		var p0 := e[s] + inward[s] * inset; var p1 := e[t] + inward[t] * inset
		var z := p1 - p0; var L := z.length()
		if L > 0.05:
			z /= L
			var x := Vector3.UP.cross(z).normalized(); var y := z.cross(x)
			solid_box((p0 + p1) * 0.5 + y * (h * 0.5 - 0.05), Vector3(thick, h, L + 0.3), Basis(x, y, z))
		s = t

# ---------------------------------------------------------------- piers: a cap beam across the deck on 1–3 columns
func _pier(p: Array) -> void:
	var at := Vector3(p[0], p[2], p[1]); var t := Vector3(p[3], 0, p[4]).normalized(); var r := Vector3(-t.z, 0, t.x)
	var L: float = p[5]
	var cap_c := at - Vector3(0, 0.6, 0)
	var basis := Basis(r, Vector3.UP, t)
	solid_box(cap_c, Vector3(L, 1.2, 1.6), basis)
	var ncol := 1 if L < 8.0 else (2 if L < 17.0 else 3)
	var colh: float = at.y - 1.2
	var cell := _cell(at)
	for k in ncol:
		var o := 0.0 if ncol == 1 else (-0.5 + float(k) / (ncol - 1)) * (L - 2.0)
		var c := at + r * o
		if colh > 0.3:
			solid_cyl(Vector3(c.x, colh * 0.5, c.z), 0.6, colh)
			_cyl_mesh("deck", cell, Vector3(c.x, 0, c.z), 0.6, colh, CONCRETE * 0.95)
	_box_mesh("deck", cell, Transform3D(basis.scaled_local(Vector3(L, 1.2, 1.6)), cap_c), CONCRETE * 0.95)
	counts.piers += 1

# ---------------------------------------------------------------- overhead sign gantries (MUTCD: ≥ 5.2 m / 17 ft clear)
func _gantry(g: Dictionary) -> void:
	var c := Vector3(g.x, g.y, g.z); var t := Vector3(g.dx, 0, g.dz).normalized(); var r := Vector3(-t.z, 0, t.x)
	var cell := _cell(c)
	# lay the panels out right → left: the exit sign's right edge over the right lane's edge, the next ones 0.6 m
	# apart to its left; the truss widens if they need more than the road (posts 0.8 m past the outer panels)
	var road: float = float(g.span) * 0.5 - 1.0
	var panels := []
	var right_edge := road - 0.3
	for s in g.signs:
		var txt: String = s.text
		var lines := txt.split("\n")
		var longest := 0
		for l in lines: longest = maxi(longest, l.length())
		var wd: float = maxf(float(s.w), longest * 0.36 + 1.0)       # (16 in / 0.4 m capitals ≈ 0.33 m a letter + 0.5 m borders)
		var ht := lines.size() * 0.62 + 0.7
		panels.append({"txt": txt, "wd": wd, "ht": ht, "o": right_edge - wd * 0.5})
		right_edge -= wd + 0.6
	var lo := minf(-road, right_edge + 0.6 - 0.8); var hi := road + 1.0
	for sd: float in [lo, hi]:
		var p := c + r * sd + Vector3(0, 3.6, 0)
		solid_box(p, Vector3(0.45, 8.0, 0.45))
		_box_mesh("deck", cell, Transform3D(Basis.from_scale(Vector3(0.45, 8.0, 0.45)), p), STEEL)
	var beam := c + r * ((lo + hi) * 0.5) + Vector3(0, 7.0, 0)
	var bb := Basis(r, Vector3.UP, t)
	solid_box(beam, Vector3(hi - lo + 0.5, 1.0, 0.9), bb)
	_box_mesh("deck", cell, Transform3D(bb.scaled_local(Vector3(hi - lo + 0.5, 1.0, 0.9)), beam), STEEL * 0.85)
	counts.gantries += 1
	for pn in panels:
		var ht: float = pn.ht
		var pc := c + r * float(pn.o) + Vector3(0, 5.4 + ht * 0.5, 0) - t * 0.55   # upstream face of the truss, bottom 5.4 m up
		_box_mesh("deck", cell, Transform3D(bb.scaled_local(Vector3(pn.wd, ht, 0.12)), pc), SIGN_GREEN)
		counts.signs += 1
		if _headless: continue
		var lb := Label3D.new(); lb.text = pn.txt; lb.font_size = 64; lb.pixel_size = 0.0085; lb.modulate = Color(0.98, 0.98, 0.98); TextBoard.board(lb)
		lb.outline_size = 0; lb.double_sided = false; lb.shaded = false; lb.line_spacing = 4.0
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.transform = Transform3D(Basis(Vector3.UP.cross(-t).normalized(), Vector3.UP, -t), pc - t * 0.07)   # (faces the oncoming traffic)
		lb.visibility_range_end = SIGN_RANGE; lb.visibility_range_end_margin = 20.0
		lb.name = "Sign%d" % counts.signs
		add_child(lb); Solid.decor(lb); counts.labels += 1

# ---------------------------------------------------------------- batching
func _cell(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))


func _stool(layer: String, cell: Vector2i) -> SurfaceTool:
	var k := "%s|%d|%d" % [layer, cell.x, cell.y]
	if not _st.has(k):
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); _st[k] = st
	return _st[k]

func _origin(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL, 0, (cell.y + 0.5) * CELL)

## a quad both drawn (deck/detail mesh) and solid (the cell's trimesh: an Array — a reference, so it grows in place;
## a PackedVector3Array in a Dictionary would be copied on every append)
func _quad_both(layer: String, cell: Vector2i, q: Array, nn: Vector3, c: Color) -> void:
	_quad_mesh(layer, cell, q, nn, c)
	if not _col.has(cell): _col[cell] = []
	_col[cell].append_array([q[0], q[1], q[2], q[0], q[2], q[3]])

func _quad_mesh(layer: String, cell: Vector2i, q: Array, nn: Vector3, c: Color) -> void:
	if _headless: return
	var st := _stool(layer, cell); var o := _origin(cell)
	_tri(st, q[0] - o, q[1] - o, q[2] - o, nn, c); _tri(st, q[0] - o, q[2] - o, q[3] - o, nn, c)
	counts.tris += 2

## Godot's front faces are CLOCKWISE seen from the front: (b − a) × (c − a) must point AWAY from the normal
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nn: Vector3, col: Color) -> void:
	var t := [a, b, c]
	if (b - a).cross(c - a).dot(nn) > 0.0: t = [a, c, b]
	var lc := col.srgb_to_linear()
	for p in t: st.set_color(lc); st.set_normal(nn); st.add_vertex(p)

func _box_mesh(layer: String, cell: Vector2i, xf: Transform3D, c: Color) -> void:
	if _headless: return
	var X := xf.basis.x * 0.5; var Y := xf.basis.y * 0.5; var Z := xf.basis.z * 0.5; var o := xf.origin
	for f in [[X, Y, Z], [-X, Y, Z], [Y, Z, X], [-Y, Z, X], [Z, X, Y], [-Z, X, Y]]:
		var n: Vector3 = f[0]; var u: Vector3 = f[1]; var v: Vector3 = f[2]
		_quad_mesh(layer, cell, [o + n - u - v, o + n + u - v, o + n + u + v, o + n - u + v], n.normalized(), c)

func _cyl_mesh(layer: String, cell: Vector2i, base: Vector3, r: float, h: float, c: Color) -> void:
	if _headless: return
	var N := 10
	for k in N:
		var a0 := TAU * k / N; var a1 := TAU * (k + 1) / N
		var d0 := Vector3(cos(a0), 0, sin(a0)); var d1 := Vector3(cos(a1), 0, sin(a1))
		_quad_mesh(layer, cell, [base + d0 * r, base + d1 * r, base + d1 * r + Vector3(0, h, 0), base + d0 * r + Vector3(0, h, 0)], (d0 + d1).normalized(), c)

func _flush() -> void:
	var keys := _col.keys(); keys.sort()                          # (sorted: the same shape order every build — H5)
	for k in keys: _concave(PackedVector3Array(_col[k]))
	if _headless: return
	if _mat == null:
		_mat = StandardMaterial3D.new(); _mat.vertex_color_use_as_albedo = true; _mat.roughness = 0.88
	var sk := _st.keys(); sk.sort()
	for k in sk:
		var parts: PackedStringArray = k.split("|")
		var cell := Vector2i(int(parts[1]), int(parts[2]))
		var mi := MeshInstance3D.new(); mi.name = "%s_%s_%s" % [parts[0], parts[1], parts[2]]
		mi.mesh = _st[k].commit(); mi.material_override = _mat; mi.position = _origin(cell)
		if parts[0] == "deck":
			mi.visibility_range_end = DECK_RANGE; mi.visibility_range_end_margin = 60.0
		else:
			mi.visibility_range_end = DETAIL_RANGE; mi.visibility_range_end_margin = 15.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); Solid.decor(mi); counts.meshes += 1
	_st.clear()

# ---------------------------------------------------------------- colliders (all in `body`)
func solid_box(c: Vector3, size: Vector3, rot := Basis()) -> void:
	var s := BoxShape3D.new(); s.size = size
	_shape(s, Transform3D(rot, c))
	_hash = hash([_hash, c.snapped(Vector3.ONE * 0.01), size.snapped(Vector3.ONE * 0.01)])

func solid_cyl(c: Vector3, r: float, h: float) -> void:
	var s := CylinderShape3D.new(); s.radius = r; s.height = h
	_shape(s, Transform3D(Basis(), c))
	_hash = hash([_hash, c.snapped(Vector3.ONE * 0.01), r, h])

func _shape(s: Shape3D, xf: Transform3D) -> void:
	var o := body.create_shape_owner(body)
	body.shape_owner_add_shape(o, s); body.shape_owner_set_transform(o, xf)
	counts.shapes += 1

func _concave(tris: PackedVector3Array) -> void:
	if tris.is_empty(): return
	var s := ConcavePolygonShape3D.new(); s.backface_collision = true; s.set_faces(tris)
	_shape(s, Transform3D())
	var sum := Vector3.ZERO
	for p in tris: sum += p
	_hash = hash([_hash, tris.size(), sum.snapped(Vector3.ONE * 0.01)])
