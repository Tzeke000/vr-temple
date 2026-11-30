extends RefCounted
## CITY v2 — THE BUILDING GENERATOR (Zeke 10-29/10-31: "modular building parts → a random building generator → model
## after REAL cities and roads"). The REAL footprint + height (OpenStreetMap, data/city2/*.json) decide the massing; this
## decides how each building LOOKS, deterministically from (seed, OSM id) — same input, same city, on every peer.
##
## A building = its SHELL (the real footprint prism: walls + roof, merged per cell, ONE draw call, windows drawn by the
## facade shader in exactly the bays the modules use) + FACADE MODULES placed per edge × floor × bay:
##   window frames + sills (per style) · shopfronts · doors (ground floor, street side only) · curtain-wall mullions +
##   transoms (glass) · belt-course ledges · cornice · parapet · balconies · NYC fire escapes · corner pilasters ·
##   roof: stair/lift bulkhead, water tank on legs, AC units
## Rules: floors are one height per building (ground floor taller for shops/lobbies), bays tile each edge exactly
## (bay = edge / round(edge / target)), doors only at ground level on street-facing edges, PARTY WALLS (an edge a
## neighbour stands against — the OSM edge analysis in tools/city2/osm_district.py) get no windows: hidden below the
## neighbour's height, a blank lot-line wall above it (as in Manhattan).
## Materials by type (OSM building=* / height): office → glass curtain wall or concrete · residential → brick or
## concrete · commercial → stone/concrete + shopfronts · industrial → brick/metal + ribbon windows · civic → stone ·
## house → wood siding. OSM building:material / building:colour override.
## Modules are "9-slice" meshes (scripts/city2.gd MOD): authored in METRES around anchors on a unit bay, so one mesh
## stretches to any bay width / floor height while its frame bars keep their real thickness.
## COLLIDERS = the real shape: the shell as one trimesh per cell (exact footprint prism + roof), every module that sticks
## out enough to hang/stand on (cornice, ledges, parapet, balconies, fire escapes, canopies, roof units) as a BOX —
## merged along the edge where they run continuously.

# facade styles (the shell shader's CUSTOM0.x) — keep in step with city2.gd FACADE_SHADER
const S_CONCRETE := 0
const S_GLASS := 1
const S_BRICK := 2
const S_WOOD := 3
const S_METAL := 4
const S_STONE := 5
const STYLE_NAMES := ["concrete", "glass", "brick", "wood", "metal", "stone"]
## per style: window width (fraction of the bay), sill + head (fraction of the floor), bay target (m), floor height (m)
const WIN := {
	S_CONCRETE: {"fw": 0.56, "sill": 0.28, "head": 0.82, "bay": 3.0, "fh": 3.5},
	S_GLASS: {"fw": 0.94, "sill": 0.06, "head": 0.94, "bay": 1.6, "fh": 3.9},
	S_BRICK: {"fw": 0.46, "sill": 0.3, "head": 0.8, "bay": 2.6, "fh": 3.2},
	S_WOOD: {"fw": 0.4, "sill": 0.32, "head": 0.78, "bay": 2.8, "fh": 2.9},
	S_METAL: {"fw": 0.9, "sill": 0.55, "head": 0.85, "bay": 4.0, "fh": 5.0},
	S_STONE: {"fw": 0.42, "sill": 0.25, "head": 0.85, "bay": 3.4, "fh": 4.4},
}
const BRICK_COLS := [Color(0.62, 0.24, 0.15), Color(0.7, 0.32, 0.2), Color(0.52, 0.2, 0.14), Color(0.8, 0.6, 0.4), Color(0.86, 0.78, 0.62), Color(0.48, 0.27, 0.19)]
const CONCRETE_COLS := [Color(0.62, 0.61, 0.58), Color(0.72, 0.7, 0.66), Color(0.52, 0.52, 0.52), Color(0.68, 0.64, 0.57)]
const STONE_COLS := [Color(0.76, 0.72, 0.64), Color(0.82, 0.79, 0.72), Color(0.66, 0.63, 0.58)]
const GLASS_COLS := [Color(0.22, 0.3, 0.38), Color(0.2, 0.26, 0.3), Color(0.32, 0.38, 0.42), Color(0.24, 0.32, 0.3)]
const WOOD_COLS := [Color(0.62, 0.5, 0.36), Color(0.75, 0.73, 0.68), Color(0.45, 0.52, 0.55), Color(0.58, 0.32, 0.25)]
const METAL_COLS := [Color(0.5, 0.52, 0.54), Color(0.38, 0.42, 0.45), Color(0.6, 0.6, 0.58)]
const TRIM_DARK := Color(0.16, 0.16, 0.17)
const TRIM_WHITE := Color(0.86, 0.85, 0.82)
const AWNING_COLS := [Color(0.55, 0.12, 0.12), Color(0.12, 0.3, 0.2), Color(0.12, 0.18, 0.4), Color(0.2, 0.2, 0.2), Color(0.7, 0.5, 0.15)]

var city                             ## the city2.gd builder: add(kind, mat, xf, col, tier), solid_box(c, size, basis), shell arrays
var seed := 1031
## PER-CITY FLAVOUR (11-01: Tokyo had NYC fire escapes + water tanks, Dubai read as brick). The district JSON's "region"
## (osm_district.py --region; default nyc). nyc keeps its exact rng sequence (Midtown unchanged); the others re-weight:
##   brick   chance a brick pick stays brick (else concrete / pale stone) · glass_h/glass_p: office + residential above
##   glass_h go glass with glass_p · fe / tank: × the NYC fire-escape / water-tank odds · balc: × balcony odds
const REGIONS := {
	"nyc": {"brick": 1.0, "glass_h": INF, "glass_p": 0.0, "fe": 1.0, "tank": 1.0, "balc": 1.0},
	"chicago": {"brick": 0.8, "glass_h": 90.0, "glass_p": 0.3, "fe": 0.4, "tank": 0.15, "balc": 1.0},
	"gulf": {"brick": 0.0, "glass_h": 35.0, "glass_p": 0.75, "fe": 0.0, "tank": 0.0, "balc": 1.4},
	"japan": {"brick": 0.15, "glass_h": 60.0, "glass_p": 0.6, "fe": 0.0, "tank": 0.0, "balc": 1.6},
}
var region := "nyc"
var stats := {"buildings": 0, "modules": 0, "styles": {}, "kinds": {}, "doors": 0, "balconies": 0, "fire_escapes": 0, "tanks": 0}

## the style + numbers for one building (also what tests / Iris read back: describe())
func plan(b: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new(); rng.seed = hash([seed, int(b.id)])
	var kind: String = b.get("kind", "residential"); var h: float = b.h
	var style := S_CONCRETE
	match kind:
		"office": style = S_GLASS if (h > 55.0 and rng.randf() < 0.72) or rng.randf() < 0.25 else (S_STONE if rng.randf() < 0.35 else S_CONCRETE)
		"residential": style = S_BRICK if rng.randf() < 0.68 else S_CONCRETE
		"commercial": style = [S_STONE, S_CONCRETE, S_BRICK][rng.randi() % 3]
		"industrial": style = S_BRICK if rng.randf() < 0.5 else S_METAL
		"civic": style = S_STONE
		"house": style = S_WOOD
	var R: Dictionary = REGIONS.get(region, REGIONS.nyc)
	if region != "nyc":                                     # (no extra rng draws for NYC: Midtown stays as it was)
		if style == S_BRICK and rng.randf() >= R.brick: style = S_CONCRETE if rng.randf() < 0.6 else S_STONE
		if kind in ["office", "residential"] and h > R.glass_h and rng.randf() < R.glass_p: style = S_GLASS
	var m: String = str(b.get("mat", "")).to_lower()
	if m in ["glass", "mirror"]: style = S_GLASS
	elif m in ["brick"]: style = S_BRICK
	elif m in ["concrete", "plaster", "cement_block"]: style = S_CONCRETE
	elif m in ["wood", "timber_framing"]: style = S_WOOD
	elif m in ["stone", "sandstone", "limestone", "granite", "marble"]: style = S_STONE
	elif m in ["metal", "steel"]: style = S_METAL
	var w: Dictionary = WIN[style]
	var fh: float = w.fh * rng.randf_range(0.96, 1.05)
	var lv: float = float(b.get("levels", 0.0))
	if lv >= 2.0 and h / lv > 2.6 and h / lv < 6.0: fh = clampf((h - 1.2) / lv, 2.8, 5.5)   # OSM levels decide when they're sane
	var shop: bool = kind == "commercial" or (kind == "office" and rng.randf() < 0.6) or (kind == "residential" and h > 12.0 and rng.randf() < 0.55)
	var ground_h: float = fh
	if shop or kind == "office": ground_h = maxf(fh, rng.randf_range(4.4, 5.6))
	if kind == "house": ground_h = fh
	var col: Color
	match style:
		S_BRICK: col = BRICK_COLS[rng.randi() % BRICK_COLS.size()]
		S_GLASS: col = GLASS_COLS[rng.randi() % GLASS_COLS.size()]
		S_STONE: col = STONE_COLS[rng.randi() % STONE_COLS.size()]
		S_WOOD: col = WOOD_COLS[rng.randi() % WOOD_COLS.size()]
		S_METAL: col = METAL_COLS[rng.randi() % METAL_COLS.size()]
		_: col = CONCRETE_COLS[rng.randi() % CONCRETE_COLS.size()]
	if b.has("col"):
		var c := Color.from_string(str(b.col), Color(-1, 0, 0))
		if c.r >= 0.0 and style != S_GLASS: col = c
	col = col * rng.randf_range(0.92, 1.06); col.a = 1.0
	var parapet: float = 0.0 if kind == "house" else (1.1 if h > 10.0 else 0.8)
	var crown: float = 0.0
	if style in [S_STONE, S_BRICK, S_CONCRETE] and h > 14.0: crown = rng.randf_range(0.6, 1.6)   # the band above the top windows (cornice sits on it)
	var top: float = h - parapet - crown
	var nf: int = maxi(0, int(floor((top - ground_h) / fh + 0.15)))
	return {"style": style, "kind": kind, "fh": fh, "ground_h": ground_h, "shop": shop, "col": col, "nf": nf,
		"top_win": ground_h + nf * fh, "parapet": parapet, "crown": crown,
		"belt": (0 if style == S_GLASS or style == S_METAL else [0, 0, 3, 4, 5, 6][rng.randi() % 6]),
		"balcony": kind == "residential" and style == S_CONCRETE and rng.randf() < 0.55 * R.balc,
		"fire_escape": kind == "residential" and style == S_BRICK and h < 40.0 and rng.randf() < 0.6 * R.fe,
		"pilaster": style in [S_BRICK, S_STONE] and rng.randf() < 0.6,
		"trim": TRIM_WHITE if (style == S_BRICK and rng.randf() < 0.4) or style == S_WOOD else (col * 0.8 if style != S_GLASS else TRIM_DARK),
		"rng": rng}

## build one building: shell into the cell arrays, modules into the batches, colliders
func build(b: Dictionary) -> void:
	var P := plan(b)
	var rng: RandomNumberGenerator = P.rng
	var ring := PackedVector2Array()
	for p in b.p: ring.append(Vector2(p[0], p[1]))
	if ring.size() < 3: return
	var h: float = b.h; var h0: float = b.get("min_h", 0.0)
	var edges: Array = b.get("e", [])
	var cen := Vector2.ZERO
	for p in ring: cen += p
	cen /= ring.size()
	var cell: Vector3i = city.cell_of(Vector3(cen.x, 0, cen.y))
	var style: int = P.style
	var w: Dictionary = WIN[style]
	stats.buildings += 1
	stats.styles[STYLE_NAMES[style]] = stats.styles.get(STYLE_NAMES[style], 0) + 1
	stats.kinds[P.kind] = stats.kinds.get(P.kind, 0) + 1
	# ---- shell (walls + roof [+ the underside of a part that starts above the ground])
	var n := ring.size()
	var top_h: float = h if P.parapet == 0.0 else h - 0.02
	var door_done := false
	var tank_ok: bool = P.kind in ["residential", "commercial"] and h > 14.0 and h < 90.0
	for i in n:
		var a: Vector2 = ring[i]; var c: Vector2 = ring[(i + 1) % n]
		var L := a.distance_to(c)
		if L < 0.05: continue
		var t := (c - a) / L
		var nrm := Vector2(t.y, -t.x)
		if Geometry2D.is_point_in_polygon((a + c) * 0.5 + nrm * 0.05, ring): nrm = -nrm
		var nb: float = 0.0; var street := false
		if i < edges.size(): nb = float(edges[i][0]); street = int(edges[i][1]) == 1
		var y0: float = maxf(h0, nb if nb > 0.0 else h0)
		if y0 >= h - 0.05: continue                                       # wholly inside the neighbour
		var blank := nb > 0.0
		var nb_bays := 0 if (blank or L < 1.6) else maxi(1, int(round(L / float(w.bay))))
		var bay: float = L / nb_bays if nb_bays > 0 else 0.0
		city.shell_wall(cell, a, c, nrm, y0, top_h, P, bay)
		if blank: continue
		_edge_modules(b, P, rng, a, c, t, nrm, L, nb_bays, bay, h0, h, street, cell)
		if street and h0 < 1.0 and not door_done and L >= 4.0:
			door_done = true
	city.shell_roof(cell, ring, top_h, P)
	city.shell_floor(cell, ring, h0, P)                                 # (holes-1105: every shell closed underneath, not only a raised part)
	city.shell_collider(cell, ring, h0, h)
	# ---- parapet + cornice (all exposed edges) → colliders merged per edge
	# ---- roof parts
	_roof(b, P, rng, ring, cen, h, tank_ok)

func _edge_modules(b: Dictionary, P: Dictionary, rng: RandomNumberGenerator, a: Vector2, c: Vector2, t: Vector2, nrm: Vector2,
		L: float, nb: int, bay: float, h0: float, h: float, street: bool, cell: Vector3i) -> void:
	var style: int = P.style
	var w: Dictionary = WIN[style]
	var fh: float = P.fh; var gh: float = P.ground_h
	var right := Vector3(t.x, 0, t.y); var out := Vector3(nrm.x, 0, nrm.y)
	var basis_bay := Basis(right * bay, Vector3.UP * fh, out)
	var mid := (a + c) * 0.5
	var trim: Color = P.trim
	var col: Color = P.col
	# parapet: on the roof edge, a little inside the wall; a collider
	if P.parapet > 0.0:
		var pc := Vector3(mid.x, h - P.parapet * 0.5, mid.y) - out * 0.15
		city.add("box", "trim", Transform3D(Basis(right * (L + 0.3), Vector3.UP * P.parapet, out * 0.3), pc), col * 0.92, 1)
		city.solid_box(pc, Vector3(L + 0.3, P.parapet, 0.3), Basis(right, Vector3.UP, out))
	# cornice (masonry styles): the swingable ledge round the top
	if P.crown > 0.0:
		var cc := Vector3(mid.x, P.top_win + P.crown * 0.55, mid.y) + out * 0.3
		var cs := Vector3(L + 0.9, 0.45, 0.6)
		city.add("box", "trim", Transform3D(Basis(right * cs.x, Vector3.UP * cs.y, out * cs.z), cc), trim, 1)
		city.solid_box(cc, cs, Basis(right, Vector3.UP, out))
	if nb == 0: return
	# floors with windows: from the ground floor (floor 0 = ground) to nf; skip floors under a part's base
	var nf: int = P.nf
	var y_first := gh
	var mod: String = "frame_" + STYLE_NAMES[style]
	# belt courses (masonry): a ledge every `belt` floors, also over the ground floor (the shop cornice)
	var belts: Array = []
	if P.belt > 0:
		var k: int = P.belt
		while k < nf:
			belts.append(gh + k * fh); k += P.belt
	if P.shop or style != S_GLASS: belts.append(gh)
	for by in belts:
		if by < h0 + 0.5 or by > h - 2.0: continue
		var bc := Vector3(mid.x, by, mid.y) + out * 0.14
		var bs := Vector3(L + 0.28, 0.24 if by != gh else 0.5, 0.28 if by != gh else 0.45)
		city.add("box", "trim", Transform3D(Basis(right * bs.x, Vector3.UP * bs.y, out * bs.z), bc), trim, 1)
		city.solid_box(bc, bs, Basis(right, Vector3.UP, out))
	# glass curtain wall: a mullion on every bay line (full height) + a transom per floor — real depth, few instances
	if style == S_GLASS:
		var yb: float = maxf(gh if P.shop else 0.0, h0); var yt: float = P.top_win
		if yt - yb > 1.0:
			for k in nb + 1:
				var p := a + t * (k * bay)
				city.add("box", "metal", Transform3D(Basis(right * 0.09, Vector3.UP * (yt - yb), out * 0.16), Vector3(p.x, (yb + yt) * 0.5, p.y) + out * 0.08), TRIM_DARK, 2)
			var f := 0
			while gh + f * fh < yt - 0.1:
				var fy: float = gh + f * fh
				if fy >= yb:
					city.add("box", "metal", Transform3D(Basis(right * L, Vector3.UP * 0.12, out * 0.12), Vector3(mid.x, fy, mid.y) + out * 0.06), TRIM_DARK, 2)
				f += 1
	else:
		# punched windows: a frame module per bay per floor (9-slice: bars keep their size)
		for f in range(-1, nf):
			var fy: float = gh + f * fh if f >= 0 else 0.0
			var this_fh: float = fh if f >= 0 else gh
			if fy < h0 - 0.01 or fy + this_fh > P.top_win + 0.01: continue
			if f == -1 and (P.shop or h0 > 0.5): continue                 # ground floor: shopfronts / doors below
			var fb := Basis(right * bay, Vector3.UP * this_fh, out)
			for k in nb:
				var p := a + t * ((k + 0.5) * bay)
				city.add(mod, "trim", Transform3D(fb, Vector3(p.x, fy, p.y)), trim, 0)
				stats.modules += 1
	# ground floor on the street: shopfronts (+ awnings / sign band) or a door + stoop
	if h0 < 1.0 and street:
		var door_k: int = nb / 2
		for k in nb:
			var p := a + t * ((k + 0.5) * bay)
			var gb := Basis(right * bay, Vector3.UP * gh, out)
			if k == door_k or (P.shop and nb > 6 and k % 5 == 2):
				city.add("door", "trim", Transform3D(gb, Vector3(p.x, 0, p.y)), TRIM_DARK if P.shop else trim, 0)
				stats.doors += 1
				if not P.shop:
					var sc := Vector3(p.x, 0.09, p.y) + out * 0.45                   # a step out to the sidewalk
					city.add("box", "trim", Transform3D(Basis(right * minf(bay, 2.2), Vector3.UP * 0.18, out * 0.9), sc), col * 0.8, 1)
				var cy: float = minf(gh - 0.35, 3.3)
				var cc := Vector3(p.x, cy, p.y) + out * 0.7                         # entrance canopy (hangable)
				city.add("box", "metal", Transform3D(Basis(right * minf(bay, 2.6), Vector3.UP * 0.15, out * 1.4), cc), TRIM_DARK, 1)
				city.solid_box(cc, Vector3(minf(bay, 2.6), 0.15, 1.4), Basis(right, Vector3.UP, out))
			elif P.shop:
				city.add("shop", "trim", Transform3D(gb, Vector3(p.x, 0, p.y)), TRIM_DARK, 0)
				if P.kind == "commercial" and rng.randf() < 0.35:                    # awning
					var ac := Vector3(p.x, minf(gh - 0.6, 3.2), p.y) + out * 0.65
					var tilt := Basis(right, deg_to_rad(-18.0))
					city.add("box", "awning", Transform3D(tilt * Basis(right * bay * 0.92, Vector3.UP * 0.06, out * 1.3), ac), AWNING_COLS[rng.randi() % AWNING_COLS.size()], 1)
					city.solid_box(ac, Vector3(bay * 0.92, 0.06, 1.3), tilt * Basis(right, Vector3.UP, out))   # (holes-1105: you stood on it + fell 3 m)
			else:
				city.add(mod, "trim", Transform3D(gb, Vector3(p.x, 0, p.y)), trim, 0)
		if P.shop:                                                               # the sign band above the shops
			var sc := Vector3(mid.x, gh - 0.45, mid.y) + out * 0.1
			city.add("box", "sign", Transform3D(Basis(right * L * 0.98, Vector3.UP * 0.7, out * 0.2), sc), AWNING_COLS[rng.randi() % AWNING_COLS.size()] * 0.8, 2)
	# balconies (concrete residential): every bay or every other, floors 1 … nf−1; colliders merged along a run
	if P.balcony and nb >= 2 and h0 < 1.0:
		var every: int = 1 if rng.randf() < 0.5 else 2
		for f in range(1, nf):
			var fy: float = gh + f * fh
			var k := 0
			while k < nb:
				if k % every == 0:
					var p := a + t * ((k + 0.5) * bay)
					var bw := bay * (0.86 if every == 2 else 1.0)
					var sc := Vector3(p.x, fy - 0.1, p.y) + out * 0.65
					city.add("box", "trim", Transform3D(Basis(right * bw, Vector3.UP * 0.2, out * 1.3), sc), P.col * 0.9, 1)
					city.add("rail", "metal", Transform3D(Basis(right * bw, Vector3.UP * 1.0, out), Vector3(p.x, fy, p.y) + out * 1.25), TRIM_DARK, 0)
					if every == 2: city.solid_box(sc, Vector3(bw, 0.2, 1.3), Basis(right, Vector3.UP, out))
					stats.balconies += 1
				k += 1
			if every == 1:
				city.solid_box(Vector3(mid.x, fy - 0.1, mid.y) + out * 0.65, Vector3(L, 0.2, 1.3), Basis(right, Vector3.UP, out))
	# NYC fire escape (brick walk-ups, one street edge): a steel platform per floor + a ladder between them
	if P.fire_escape and street and nb >= 3 and h0 < 1.0 and not P.get("fe_done", false):
		P.fe_done = true; stats.fire_escapes += 1
		var span: float = minf(L - 1.0, bay * 3.0)
		var fc := mid
		for f in range(1, nf):
			var fy: float = gh + (f - 1) * fh + fh * 0.0
			var pc := Vector3(fc.x, fy, fc.y) + out * 0.6
			city.add("box", "metal", Transform3D(Basis(right * span, Vector3.UP * 0.08, out * 1.2), pc), TRIM_DARK, 1)
			city.add("rail", "metal", Transform3D(Basis(right * span, Vector3.UP * 0.95, out), Vector3(fc.x, fy, fc.y) + out * 1.18), TRIM_DARK, 0)
			city.solid_box(pc, Vector3(span, 0.08, 1.2), Basis(right, Vector3.UP, out))
			if f < nf - 1:                                                       # the stair to the next platform
				var s0 := Vector3(fc.x, fy, fc.y) + out * 0.6 - right * span * 0.35
				var s1 := Vector3(fc.x, fy + fh, fc.y) + out * 0.6 + right * span * 0.15
				var d := s1 - s0; var len := d.length(); var z := d / len
				var x := out.cross(z).normalized()
				city.add("box", "metal", Transform3D(Basis(out * 0.7, x * 0.06, z * len), (s0 + s1) * 0.5), TRIM_DARK, 0)
	# corner pilasters (masonry): at this edge's start, full height
	if P.pilaster and h0 < 1.0:
		var pc := Vector3(a.x, h * 0.5 - 0.3, a.y) + out * 0.06 + right * 0.25
		city.add("box", "trim", Transform3D(Basis(right * 0.6, Vector3.UP * (h - 0.6), out * 0.24), pc), P.col * 0.86, 2)

func _roof(b: Dictionary, P: Dictionary, rng: RandomNumberGenerator, ring: PackedVector2Array, cen: Vector2, h: float, tank_ok: bool) -> void:
	if P.kind == "house" or h < 8.0: return
	var area := absf(_area(ring))
	if area < 60.0: return
	var spots := _inside_points(ring, rng, 6, 2.5)
	if spots.is_empty(): return
	# stair / lift bulkhead
	var bk: Vector2 = spots[0]
	var bs := Vector3(rng.randf_range(3.0, 5.0), rng.randf_range(2.6, 3.6), rng.randf_range(3.0, 5.0))
	var yaw := _yaw(ring)
	var rb := Basis(Vector3.UP, yaw)
	var bc := Vector3(bk.x, h + bs.y * 0.5, bk.y)
	city.add("box", "trim", Transform3D(rb * Basis.from_scale(bs), bc), P.col * 0.85 if P.style != S_GLASS else Color(0.35, 0.36, 0.38), 1)
	city.solid_box(bc, bs, rb)
	# a wooden NYC water tank on a steel stand
	if tank_ok and spots.size() > 1 and rng.randf() < 0.6 * float(REGIONS.get(region, REGIONS.nyc).tank):
		var tp: Vector2 = spots[1]
		var r := rng.randf_range(1.6, 2.4); var th := rng.randf_range(3.5, 5.0); var leg := 2.6
		var tc := Vector3(tp.x, h + leg + th * 0.5, tp.y)
		city.add("cyl", "wood", Transform3D(Basis.from_scale(Vector3(r * 2, th, r * 2)), tc), Color(0.42, 0.32, 0.24), 1)
		city.add("cone", "metal", Transform3D(Basis.from_scale(Vector3(r * 2.1, 1.3, r * 2.1)), tc + Vector3(0, th * 0.5 + 0.65, 0)), Color(0.2, 0.2, 0.21), 1)
		for lx in [-1.0, 1.0]:
			for lz in [-1.0, 1.0]:
				city.add("box", "metal", Transform3D(Basis.from_scale(Vector3(0.2, leg, 0.2)), Vector3(tp.x + lx * r * 0.6, h + leg * 0.5, tp.y + lz * r * 0.6)), TRIM_DARK, 0)
		city.solid_cyl(tc, r, th)
		city.solid_box(Vector3(tp.x, h + leg * 0.5, tp.y), Vector3(r * 1.3, leg, r * 1.3))
		stats.tanks += 1
	# AC units
	for i in range(2, spots.size()):
		if rng.randf() < 0.45: continue
		var s: Vector2 = spots[i]
		var us := Vector3(rng.randf_range(1.4, 2.8), rng.randf_range(1.0, 1.6), rng.randf_range(1.2, 2.0))
		var uc := Vector3(s.x, h + us.y * 0.5, s.y)
		city.add("box", "metal", Transform3D(rb * Basis.from_scale(us), uc), Color(0.62, 0.63, 0.62), 0)
		city.solid_box(uc, us, rb)

static func _area(r: PackedVector2Array) -> float:
	var s := 0.0
	for i in r.size(): s += r[i].x * r[(i + 1) % r.size()].y - r[(i + 1) % r.size()].x * r[i].y
	return s * 0.5

## the longest edge's direction (roof units line up with the building)
static func _yaw(r: PackedVector2Array) -> float:
	var best := 0.0; var yaw := 0.0
	for i in r.size():
		var d: Vector2 = r[(i + 1) % r.size()] - r[i]
		if d.length() > best: best = d.length(); yaw = -atan2(d.y, d.x)
	return yaw

## up to n seeded points inside the footprint, each ≥ margin from every edge
static func _inside_points(r: PackedVector2Array, rng: RandomNumberGenerator, n: int, margin: float) -> Array:
	var lo := Vector2(INF, INF); var hi := -lo
	for p in r: lo = lo.min(p); hi = hi.max(p)
	var out := []
	for tries in n * 8:
		if out.size() >= n: break
		var p := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		if not Geometry2D.is_point_in_polygon(p, r): continue
		var ok := true
		for i in r.size():
			if Geometry2D.get_closest_point_to_segment(p, r[i], r[(i + 1) % r.size()]).distance_to(p) < margin: ok = false; break
		for q in out:
			if (q as Vector2).distance_to(p) < margin * 1.6: ok = false; break
		if ok: out.append(p)
	return out
