class_name BuildingPrefab
extends RefCounted
## BUILDING PREFABS (Zeke 10-31: "pick a random building that fits and modify it, instead of building from scratch —
## buildings usable as props"). Every REAL building we imported (data/city2/*.json: real footprints + heights + OSM type)
## is a prefab in one CATALOGUE. Ask for a lot and a height: you get the best-fitting real building, turned so its
## longest wall faces the street (+Z), stretched onto the lot, set to the height, restyled — then dressed by the same
## seeded generator (city2_gen.gd: window bays, shopfronts, cornices, fire escapes, colliders = the real shape).
##
##   var b := BuildingPrefab.pick("residential", Vector2(18, 24), 30.0, 7)          # a fitted building dict (local, origin = lot centre)
##   var node := BuildingPrefab.make("office", Vector2(30, 30), 120.0, 3, {"mat": "glass"})   # a standalone Node3D (own colliders)
##   # many at once, batched into ONE builder (a block of the custom City = a handful of draw calls, not one set each):
##   var c := City2.new(); add_child(c); c.begin(seed)
##   for lot in lots: c.gen.build(BuildingPrefab.place(BuildingPrefab.pick(...), lot.at, lot.yaw))
##   c.finish()
##
## opts (all optional):
##   mat     "glass" | "brick" | "concrete" | "stone" | "metal" | "wood" — the facade (OSM building:material semantics)
##   col     "#rrggbb" — the wall colour (not glass)
##   kind    override the type the generator dresses it as (doors/shopfronts/balconies follow the type)
##   party   ["left", "right", "back"] — sides with a neighbour against them (blank lot-line walls, no windows)
##   street  ["front", …] — sides that face a street (doors + shopfronts only go there); default ["front"]
##   exact   true = keep the source's proportions (fit inside the lot, no stretch)
##   look    "same" = the source building's exact look; default a new look from the seed
const Gen := preload("res://scripts/city2_gen.gd")
const KINDS := ["office", "residential", "commercial", "industrial", "civic", "house"]
const SIDE_N := {"front": Vector2(0, 1), "back": Vector2(0, -1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}
static var _cat: Array = []

## every whole building (no upper building:parts) of every imported district: {src, district, kind, w, d, h, yaw, ring}
## (ring = the footprint in its own frame: longest edge along X, bbox centred on the origin, w along X, d along Z)
static func catalogue() -> Array:
	if not _cat.is_empty(): return _cat
	var dir := DirAccess.open("res://data/city2")
	if dir == null: return _cat
	for fn in dir.get_files():
		if not fn.ends_with(".json"): continue
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/city2/" + fn))
		if typeof(d) != TYPE_DICTIONARY: continue
		for b in d.get("buildings", []):
			if float(b.get("min_h", 0.0)) > 0.5 or b.p.size() < 3 or b.p.size() > 40: continue
			var ring := PackedVector2Array()
			for p in b.p: ring.append(Vector2(p[0], p[1]))
			var yaw := Gen._yaw(ring)
			var rot := Transform2D(yaw, Vector2.ZERO)
			var lo := Vector2(INF, INF); var hi := -lo
			var rr := PackedVector2Array()
			for p in ring: var q: Vector2 = rot * p; rr.append(q); lo = lo.min(q); hi = hi.max(q)
			var c := (lo + hi) * 0.5
			for i in rr.size(): rr[i] -= c
			var sz := hi - lo
			if sz.x < 4.0 or sz.y < 4.0: continue
			if absf(Gen._area(rr)) < 0.55 * sz.x * sz.y: continue        # (L/odd shapes past this read badly when stretched)
			_cat.append({"src": b, "district": fn.get_basename(), "kind": str(b.get("kind", "residential")), "w": sz.x, "d": sz.y,
				"h": float(b.h), "ring": rr})
	return _cat

## the best few real buildings for (kind, lot w×d, height), one picked by `seed`, fitted + restyled. {} if none.
static func pick(kind: String, lot: Vector2, h: float, seed: int, opts := {}) -> Dictionary:
	var scored := []
	for e in catalogue():
		var s: float = (0.0 if e.kind == kind else (0.6 if kind in ["commercial", "office"] and e.kind in ["commercial", "office"] else 1.5))
		var a := absf(log(e.w / lot.x)) + absf(log(e.d / lot.y))
		var b := absf(log(e.d / lot.x)) + absf(log(e.w / lot.y))                 # (turned 90°: its short side on the street)
		s += minf(a, b) + 0.7 * absf(log(maxf(e.h, 3.0) / maxf(h, 3.0)))
		scored.append([s, e, b < a])
	if scored.is_empty(): return {}
	scored.sort_custom(func(x, y): return x[0] < y[0])
	var rng := RandomNumberGenerator.new(); rng.seed = hash([seed, kind, int(lot.x * 10), int(lot.y * 10), int(h)])
	var top := scored.slice(0, mini(6, scored.size()))
	var pickd: Array = top[mini(int(rng.randf() * rng.randf() * top.size()), top.size() - 1)]   # favours the best fits
	return fit(pickd[1], lot, h, seed, opts, pickd[2])

## one catalogue entry onto a lot (centred at the origin, the street = +Z), at height h
static func fit(e: Dictionary, lot: Vector2, h: float, seed := 0, opts := {}, turn := false) -> Dictionary:
	var src: Dictionary = e.src
	var ring := PackedVector2Array(e.ring)
	var w: float = e.w; var d: float = e.d
	if turn:
		for i in ring.size(): ring[i] = Vector2(-ring[i].y, ring[i].x)
		var t := w; w = d; d = t
	var sx := lot.x / w; var sz := lot.y / d
	if opts.get("exact", false): sx = minf(sx, sz); sz = sx
	for i in ring.size(): ring[i] = Vector2(ring[i].x * sx, ring[i].y * sz)
	if Gen._area(ring) < 0.0: ring.reverse()                      # (keep one winding; the generator finds outward normals itself)
	var party: Array = opts.get("party", [])
	var street: Array = opts.get("street", ["front"])
	var edges := []
	for i in ring.size():
		var a := ring[i]; var c := ring[(i + 1) % ring.size()]
		var t := (c - a).normalized(); var n := Vector2(t.y, -t.x)
		if Geometry2D.is_point_in_polygon((a + c) * 0.5 + n * 0.05, ring): n = -n
		var nb := 0.0; var st := 0
		for s in party: if n.dot(SIDE_N[s]) > 0.7: nb = h
		for s in street: if n.dot(SIDE_N[s]) > 0.7: st = 1
		edges.append([nb, st])
	var out := {"id": int(src.id) if opts.get("look", "") == "same" else hash([int(src.id), seed]) & 0x7fffffff,
		"p": [], "h": h, "min_h": 0.0, "kind": str(opts.get("kind", src.get("kind", "residential"))), "roof": "flat", "e": edges,
		"src": {"district": e.district, "osm_id": src.id, "w": e.w, "d": e.d, "h": e.h}}
	for p in ring: out.p.append([p.x, p.y])
	var lv := float(src.get("levels", 0.0))
	if lv > 0.0 and float(src.h) > 0.0: out["levels"] = maxf(1.0, round(h / (float(src.h) / lv)))
	if opts.has("mat"): out["mat"] = opts.mat
	elif src.has("mat"): out["mat"] = src.mat
	if opts.has("col"): out["col"] = opts.col
	return out

## a fitted building moved into a builder's frame: lot centre `at` (x, z), turned `yaw` (radians, the street side +Z → yaw)
static func place(b: Dictionary, at: Vector2, yaw := 0.0) -> Dictionary:
	var o := b.duplicate(true)
	var xf := Transform2D(-yaw, at)                                 # (Godot's yaw turns +Z toward +X; in x/z that's −yaw)
	o.p = []
	for p in b.p: var q: Vector2 = xf * Vector2(p[0], p[1]); o.p.append([q.x, q.y])
	return o

## a STANDALONE prefab node (its own batches + colliders) — a prop / a one-off. For a whole block use one builder (above).
static func make(kind: String, lot: Vector2, h: float, seed: int, opts := {}) -> Node3D:
	var b := pick(kind, lot, h, seed, opts)
	if b.is_empty(): return null
	var c := Node3D.new(); c.set_script(load("res://scripts/city2.gd"))
	c.begin(seed); c.gen.build(b); c.finish()
	c.name = "Prefab_%s_%d" % [kind, seed]
	c.set_meta("prefab", b)
	return c
