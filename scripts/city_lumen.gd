extends RefCounted
## LUMEN'S DISTRICTS, "younger cyberpunk" (Zeke 10-31 21:1x; design: research/lumen_1101/DESIGN.md). A DRESSING pass over
## the city that's already there — no tower, collider, course ring or set piece moves. Everything goes through the
## city kit's batching (MultiMesh per mesh × material × cell, detail ranges) so it costs a handful of draw calls:
## (materials: concrete / neon / holo only — every extra material is another draw per cell)
##   LUMEN AVENUE        holo ad panels high on the canyon walls (non-solid: webs pass through to the wall), cyan kerb
##                       glow along the avenue, the LUMEN welcome gantry over the arrival plaza (solid: an anchor)
##   THE SPIRES          lit crown bands on the slim towers
##   GLASSHOUSE HEIGHTS  roof gardens (planters, lawns, a pool, CC0 trees with LODs) on box roofs + the stepped towers'
##                       setbacks; holo panels; (the landing pads + sky lanes: city_skylanes.gd)
##   NEON MARKET         more holo ads over the street faces, shop names at street level
##   every district      a name pylon at its edge
## Lore (Experiment #191, Zeke's universe — Lumen is canon): names only, nothing that states or bends canon.
const Kit := preload("res://scripts/city_kit.gd")
const TreeKit := preload("res://scripts/kit/tree_kit.gd")
const CYAN := Color(0.3, 0.95, 1.0)
const MAGENTA := Color(1.0, 0.3, 0.8)
const LIME := Color(0.55, 1.0, 0.45)
const WARM := Color(1.0, 0.82, 0.5)
const HOLO := [Color(0.3, 0.9, 1.0), Color(1.0, 0.35, 0.8), Color(0.6, 0.45, 1.0), Color(0.5, 1.0, 0.6), Color(1.0, 0.75, 0.3)]
const GREEN := Color(0.24, 0.42, 0.2, 0.0)
const SOIL := Color(0.3, 0.24, 0.18, 0.0)
const SHOPS := ["RESONANCE NOODLES", "ECHO", "PLANET NINE", "HERTZ & DAUGHTERS", "TUNING FORK CAFE", "LUMEN 24H",
	"BAR 191", "NEON DUMPLING", "SKYLINE SUSHI", "CORE GYM", "QUIET HOURS", "KOWLOON SKY"]
const DISTRICTS := [["LUMEN AVENUE", Vector3(-9.0, 0, 70.0)], ["GLASSHOUSE HEIGHTS", Vector3(9.0, 0, -80.0)],
	["NEON MARKET", Vector3(-124.0, 0, -12.0)], ["THE SPIRES", Vector3(78.0, 0, 68.0)], ["PRECINCT ROW", Vector3(157.0, 0, 52.0)],
	["THE WORKS", Vector3(155.0, 0, -30.0)], ["WATERFRONT", Vector3(-12.0, 0, -718.0)]]

var big: Node3D
var core: Node3D
var k: Kit
var rng := RandomNumberGenerator.new()
var trees: Array = []               ## [Vector3] roof-garden trees (City-local)
var tree_sizes: Array = []
var holos := 0
var holo_at: Array = []             ## (tests/stills) every panel's centre
var gardens := 0
var labels := 0

func build(big_city: Node3D) -> void:
	big = big_city; core = big.get_parent()
	rng.seed = 1101
	# (draw calls, 11-01 VR A/B: per-110 m-cell batches × 3 range classes added +33 draws at Kowloon street) — ONE batch per
	# material for the whole city (one cell, no ranges): the dressing is ~300 boxes ≈ 3.6k triangles, cheaper drawn whole
	# than split (every split is a draw call in every view that looks across the city)
	k = Kit.new(big, "Lumen", "concrete"); k.vis_end = 0.0; k.cell = 4000.0; k.cell_origin = Vector3(-2000, 0, -2000)
	_avenue()
	_spires()
	_heights()
	_market()
	_pylons()
	await big._yield("_lumen")                   # (bootchunks-1106) a player's build: the street signs are a chunk (two) of their own
	await _street_signs()
	big._done("Lumen", k)
	if sign_lettering: k.root.add_child(sign_lettering); Solid.decor(sign_lettering)
	if big.get("spread"): _plant_trees_later()       # (bootchunks-1106) a player's build under the cover: see there
	else: _plant_trees()

# ---------------------------------------------------------------- LUMEN AVENUE
func _avenue() -> void:
	var ct: Array = core.towers if core and core.get("towers") != null else []
	for t in ct:
		var c: Vector3 = t.c; var s: Vector3 = t.s
		if abs(abs(c.x) - 18.75) > 2.0 or c.z > 40.0 or s.y < 40.0 or t.has("district"): continue   # the canyon walls only
		var sx := -signf(c.x)                                        # the face toward the avenue
		var fx: float = c.x + sx * s.x * 0.5 + sx * 0.4
		var y: float = rng.randf_range(46.0, minf(s.y - 7.0, 64.0))
		_holo_x(fx, Vector3(0, y, c.z + rng.randf_range(-3.0, 3.0)), Vector2(rng.randf_range(9.0, 14.0), rng.randf_range(6.0, 9.0)))
		if rng.randf() < 0.6: _holo_x(fx, Vector3(0, rng.randf_range(12.0, 22.0), c.z + rng.randf_range(-6.0, 6.0)), Vector2(5.0, 3.2))
	# cyan kerb glow down both avenue kerbs (the core + the Heights), broken at every cross street
	for bz in core.BLOCK_Z + big.NZ:
		for sx in [-1.0, 1.0]:
			if big.FUTURE_PLAZA.has_point(Vector2(sx * 6.02, bz)): continue      # (aurspace-1107) no kerb on Aurelion's plaza
			k.box(Vector3(sx * 6.02, 0.11, bz), Vector3(0.08, 0.03, 24.0), CYAN, "neon", false, Basis(), false, -1.0)
	# the welcome GANTRY over the arrival plaza: two legs + a lit beam, LUMEN on both faces (solid: swing from it)
	var gz := 66.0; var gy := 15.0                          # (between the START ring (z 70) and ring 2: the course line is ~4 m up here; power_test swings from z 62 forward)
	for sx in [-1.0, 1.0]: k.box(Vector3(sx * 6.4, gy * 0.5, gz), Vector3(0.7, gy, 0.7), Color(0.85, 0.87, 0.9, 0.0), "concrete", true, Basis(), false)
	k.box(Vector3(0, gy + 0.6, gz), Vector3(13.6, 1.2, 0.9), Color(0.85, 0.87, 0.9, 0.0), "concrete", true, Basis(), false)
	for s2 in [-1.0, 1.0]: k.box(Vector3(0, gy - 0.05, gz + s2 * 0.47), Vector3(13.0, 0.08, 0.04), CYAN, "neon", false, Basis(), false, -1.0)
	for s2 in [-1.0, 1.0]:
		var lb := _label("L U M E N", Vector3(0, gy + 2.6, gz + s2 * 0.5), CYAN, 0.03, 260.0)
		if s2 < 0.0: lb.rotation.y = PI

## a holo panel on a face at x = fx (normal ±X): centre (fx, at.y, at.z), w along z × h
func _holo_x(fx: float, at: Vector3, wh: Vector2) -> void:
	# (city1-1107) THE hologram box template (holo_board.gd): a 0.6 m deep light volume, the card from the shared atlas;
	# its centre stays where the old panel was (≥ 0.4 m off the wall: the box never pokes into it); no collider: webs pass through
	var col: Color = HOLO[rng.randi() % HOLO.size()]
	k.box(Vector3(fx, at.y, at.z), Vector3(wh.x, wh.y, HOLO_D), Kit.HoloBoard.color(col, _card()), "holobox", false, Basis(Vector3.UP, PI * 0.5), false, -1.0)
	holos += 1; holo_at.append(Vector3(fx, at.y, at.z))

func _holo_z(fz: float, at: Vector3, wh: Vector2) -> void:
	var col: Color = HOLO[rng.randi() % HOLO.size()]
	k.box(Vector3(at.x, at.y, fz), Vector3(wh.x, wh.y, HOLO_D), Kit.HoloBoard.color(col, _card()), "holobox", false, Basis(), false, -1.0)
	holos += 1; holo_at.append(Vector3(at.x, at.y, fz))

## (city1-1107) the next ad card for a city hologram: the shops + Zeke's music + spleef, in a fixed cycle (no rng draw:
## every other piece of Lumen stays where it was)
const HOLO_D := 0.6
func _card() -> int:
	return CARD_CYCLE[holos % CARD_CYCLE.size()]
const CARD_CYCLE := [4, 1, 5, 6, 3, 7, 8, 2, 9, 10, 11, 12, 13, 0, 4, 6, 1, 8, 10, 3]

# ---------------------------------------------------------------- THE SPIRES
func _spires() -> void:
	var dt = core.get("downtown") if core else null
	if dt == null: return
	for t in dt.towers:
		var c: Vector3 = t.c; var s: Vector3 = t.s
		var col: Color = CYAN if rng.randf() < 0.6 else WARM
		for band in [1.2, 3.0]:
			var y: float = s.y - band
			for side in [[Vector3(0, 0, s.z * 0.5 + 0.06), Vector3(s.x + 0.12, 0.25, 0.06)], [Vector3(0, 0, -s.z * 0.5 - 0.06), Vector3(s.x + 0.12, 0.25, 0.06)],
					[Vector3(s.x * 0.5 + 0.06, 0, 0), Vector3(0.06, 0.25, s.z + 0.12)], [Vector3(-s.x * 0.5 - 0.06, 0, 0), Vector3(0.06, 0.25, s.z + 0.12)]]:
				k.box(c + side[0] + Vector3(0, y, 0), side[1], col, "neon", false, Basis(), false, -1.0)

# ---------------------------------------------------------------- GLASSHOUSE HEIGHTS
func _heights() -> void:
	var pad_towers := []
	if big.get("skylanes"): for p in big.skylanes.pads: pad_towers.append(p.tower)
	var n_box := 0
	for t in big.towers:
		if t.district != "north" and t.district != "eastgate": continue
		var c: Vector3 = t.c; var s: Vector3 = t.s
		match String(t.shape):
			"stepped": _setback_garden(c, s.y); gardens += 1
			"box":
				if t in pad_towers or t.has("pent") or n_box >= 9 or rng.randf() < 0.3: pass
				else: _roof_garden(c, s); n_box += 1; gardens += 1
		# holo panels on some Heights faces that look onto a street (never over the avenue's swing line: above 40 m)
		if t.shape in ["box", "pair", "quad", "stepped"] and s.y > 60.0 and rng.randf() < 0.35:
			var y: float = rng.randf_range(40.0, minf(s.y * 0.75, 90.0))
			var w: float = minf(s.x, s.z) * 0.55
			if rng.randf() < 0.5: _holo_x(c.x + (s.x * 0.5 + 0.4) * (1.0 if rng.randf() < 0.5 else -1.0), Vector3(0, y, c.z), Vector2(w, w * 0.6))
			else: _holo_z(c.z + (s.z * 0.5 + 0.4) * (1.0 if rng.randf() < 0.5 else -1.0), Vector3(c.x, y, 0), Vector2(w, w * 0.6))

## a box roof: a lawn, two planters, a pool, a rail of warm light, 3 small trees
func _roof_garden(c: Vector3, s: Vector3) -> void:
	var top := c + Vector3(0, s.y, 0)
	var lw := Vector3(s.x * 0.62, 0.12, s.z * 0.62)
	k.box(top + Vector3(0, 0.06, 0), lw, GREEN, "concrete", false, Basis(), false, -1.0)
	k.box(top + Vector3(s.x * 0.18, 0.13, -s.z * 0.12), Vector3(s.x * 0.24, 0.04, s.z * 0.3), Color(0.08, 0.3, 0.42), "neon", false, Basis(), false, -1.0)
	for sx in [-1.0, 1.0]: k.box(top + Vector3(sx * s.x * 0.4, 0.35, 0), Vector3(1.0, 0.7, s.z * 0.7), SOIL, "concrete", true, Basis(), false, -1.0)
	for sx in [-1.0, 1.0]: k.box(top + Vector3(sx * s.x * 0.4, 0.75, 0), Vector3(0.9, 0.2, s.z * 0.68), GREEN, "concrete", false, Basis(), false, -1.0)
	k.box(top + Vector3(0, 1.05, s.z * 0.5 - 0.1), Vector3(s.x - 0.2, 0.06, 0.06), WARM, "neon", false, Basis(), false, -1.0)
	for p in [Vector3(-s.x * 0.22, 0, s.z * 0.2), Vector3(-s.x * 0.05, 0, -s.z * 0.24), Vector3(s.x * 0.24, 0, s.z * 0.22)]:
		_tree(top + p + Vector3(0, 0.12, 0), 0.55)

## the stepped towers' setbacks (22 → 17 → 12 → 7 m tiers): planter rings + a tree at each corner of the first ledge
func _setback_garden(c: Vector3, h: float) -> void:
	var tiers := [[22.0, 0.42], [17.0, 0.26], [12.0, 0.18], [7.0, 0.14]]
	var y := 0.0
	for i in 3:
		y += h * float(tiers[i][1])
		var w0: float = tiers[i][0]; var w1: float = tiers[i + 1][0]
		var mid: float = (w0 + w1) * 0.25; var ledge: float = (w0 - w1) * 0.5
		for sd in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
			var sz := Vector3(ledge * 0.6, 0.5, w0 * 0.8) if sd.x != 0.0 else Vector3(w0 * 0.8, 0.5, ledge * 0.6)
			k.box(c + sd * mid + Vector3(0, y + 0.25, 0), sz, GREEN, "concrete", false, Basis(), false, -1.0)
		if i == 0:
			for cx in [-1.0, 1.0]:
				for cz in [-1.0, 1.0]: _tree(c + Vector3(cx * mid, y + 0.5, cz * mid), 0.42)

# ---------------------------------------------------------------- NEON MARKET
func _market() -> void:
	var n_lb := 0
	for t in big.towers:
		if t.district != "kowloon" or not t.has("edges"): continue
		var c: Vector3 = t.c; var s: Vector3 = t.s
		for side in ["w", "e", "n", "s"]:
			if not t.edges[side]: continue
			var nrm := {"w": Vector3.LEFT, "e": Vector3.RIGHT, "n": Vector3.FORWARD, "s": Vector3.BACK}[side] as Vector3
			var face: float = (s.x if side in ["w", "e"] else s.z) * 0.5
			var span: float = (s.z if side in ["w", "e"] else s.x)
			if span < 9.0: continue
			if rng.randf() < 0.15 and s.y > 30.0:
				var y := rng.randf_range(12.0, minf(s.y - 6.0, 26.0))
				var wh := Vector2(minf(span * 0.6, 10.0), rng.randf_range(4.0, 6.5))
				if nrm.x != 0.0: _holo_x(c.x + nrm.x * (face + 1.2), Vector3(0, y, c.z), wh)
				else: _holo_z(c.z + nrm.z * (face + 1.2), Vector3(c.x, y, 0), wh)
			if n_lb < 8 and rng.randf() < 0.12:            # a shop name over a door
				var lb := _label(SHOPS[n_lb], c + nrm * (face + 0.12) + Vector3(0, 4.2, 0), HOLO[n_lb % HOLO.size()], 0.012, 60.0, 0)
				lb.basis = Basis(Vector3.UP, atan2(nrm.x, nrm.z))
				n_lb += 1

# ---------------------------------------------------------------- name pylons
## (street-1105 W11, Zeke 11-04 22:34 "looks like a VR test"): the name was a floating, outlined, always-facing-you Label3D
## over the pylon; now it's lettering ON a glass name plate at the pylon's top (both faces), in the street signs' Lumen
## look — and in the signs' one glyph mesh instead of 7 labels × 2 draws (text + outline).
var _sign_items: Array = []
var sign_lettering: MeshInstance3D
var street_signs: Array = []        ## tests: [{p: Vector3 (City-local), names}]
func _pylons() -> void:
	var st: Dictionary = StreetSigns.STYLE.lumen
	for d in DISTRICTS:
		var at: Vector3 = d[1]
		k.box(at + Vector3(0, 3.5, 0), Vector3(0.6, 7.0, 0.6), Color(0.85, 0.87, 0.9, 0.0), "concrete", true, Basis(), false)
		for s2 in [-1.0, 1.0]: k.box(at + Vector3(s2 * 0.31, 3.5, 0), Vector3(0.03, 6.6, 0.12), CYAN, "neon", false, Basis(), false, -1.0)
		var nm := String(d[0]); var cap := 0.32
		var w := StreetSigns.run_width(nm, "lumen", cap, cap * 0.2) + 0.7
		var pc := at + Vector3(0, 7.75, 0)
		k.box(pc, Vector3(w, 0.9, 0.12), Color(st.plate.r, st.plate.g, st.plate.b, 0.0), "concrete", false, Basis(), false)
		for sy in [-1.0, 1.0]: k.box(pc + Vector3(0, sy * 0.46, 0), Vector3(w, 0.03, 0.14), CYAN, "neon", false, Basis(), false, -1.0)
		for f: float in [1.0, -1.0]:
			var fn := Vector3(0, 0, f); var fx := Vector3.UP.cross(fn)
			_sign_items.append({"text": nm, "font": "lumen", "cap": cap, "track": cap * 0.2, "align": 0.5, "col": st.ink,
				"at": Transform3D(Basis(fx, Vector3.UP, fn), pc + fn * 0.064 + Vector3.UP * (-cap * 0.5))})

## LUMEN'S STREET SIGNS (StreetSigns: the grid's corners, two diagonal corners per crossing, Lumen's own look)
func _street_signs() -> void:
	if not StreetSigns.enabled: return
	var t0 := Time.get_ticks_usec()
	var fps: Array = (core.towers if core and core.get("towers") != null else []) + big.towers
	var ticks := {}                                               # the district's colour on its signs' end tick
	var box := func(c: Vector3, size: Vector3, b: Basis, col: Color, part: String) -> void:
		var mat := "neon" if part == "neon" else "concrete"
		var cc := col if part == "neon" else Color(col.r, col.g, col.b, 0.0)
		k.box(c, size, cc, mat, part == "pole", b, false, -1.0)
	for cn in StreetSigns.lumen_corners(fps):
		var p: Vector2 = cn.p
		if big.in_future_base(p): continue                           # (aurspace-1107) the streets there are Aurelion's plaza now
		if big.in_d1(p, Vector2(2.0, 2.0)): continue                 # (oldcityB-1114) D1's corners are the tall-core kind (sidewalk + dressing)
		var base := Vector3(p.x, 0.10, p.y)                          # (the block sidewalk's top: 0.03 + 0.14 / 2)
		var arms := []
		for a in cn.arms: arms.append([a[0], Vector3(a[1].x, 0, a[1].y)])
		var tick: Color = HOLO[int(absf(float(cn.z)) / 37.0) % HOLO.size()]
		_sign_items.append_array(StreetSigns.pole(base, arms, "lumen", box, {"tick": tick}))
		street_signs.append({"p": base, "names": [cn.arms[0][0], cn.arms[1][0]]})
	var t1 := Time.get_ticks_usec()
	var pole_ms := (t1 - t0) / 1000.0
	await big._yield("_lumen")                   # (bootchunks-1106) the poles, then the lettering mesh: ~25 + ~37 ms on the desktop probe
	t1 = Time.get_ticks_usec()
	sign_lettering = StreetSigns.lettering(_sign_items, 1.4)
	print("[lumen] street signs: %d poles, %d lettering runs, %.1f ms (+ lettering %.1f ms)%s" % [street_signs.size(), _sign_items.size(),
		pole_ms, (Time.get_ticks_usec() - t1) / 1000.0, (" first %s" % str(street_signs[0].p)) if not street_signs.is_empty() else ""])

func _label(text: String, at: Vector3, col: Color, px: float, vis: float, outline := 14) -> Label3D:
	var lb := Label3D.new(); lb.text = text; lb.font_size = 96; lb.pixel_size = px; lb.outline_size = outline; TextBoard.board(lb)   # (an outline = a 2nd draw)
	lb.modulate = col; lb.outline_modulate = Color(0.02, 0.03, 0.06); lb.position = at
	lb.visibility_range_end = vis; lb.visibility_range_end_margin = vis * 0.1
	lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	k.root.add_child(lb); labels += 1
	return lb

# ---------------------------------------------------------------- trees (TreeKit LODs; trunks = boxes in the district body)
func _tree(at: Vector3, s: float) -> void:
	trees.append(at); tree_sizes.append(s)
	k.add_box_shape(at + Vector3(0, 1.6 * s, 0), Vector3(0.4, 3.2, 0.4) * s)

## (bootchunks-1106) the roof trees on a PLAYER: TreeKit.species() built on the main thread (every tree model's load + mesh merge)
## was 5.9–6.8 s of ONE boot frame on the desktop probe. Its threaded path (prefetch + warm_species: what city2 uses) only runs
## while LoadGate is open — never under the loading cover (the 11-02 deadlock) — so the trees go in once the cover is off and
## the species table is in. The same trees, a few seconds later; from the temple spawn the full city is hidden anyway (city.gd
## perf-1105), and they're impostors past 200 m. Bots/server/tests: as before (a headless build plants none).
var trees_planted := false
func _plant_trees_later() -> void:
	var tree := big.get_tree() if big and big.is_inside_tree() else null
	if tree == null: _plant_trees(); return
	LoadGate.hold("roof_trees", "rooftop trees")                     # (hitch-1111) …now normally still UNDER the cover: it waits for this
	TreeKit.prefetch()
	await TreeKit.warm_species(tree)
	while not TreeKit.species_ready(): await tree.create_timer(0.25).timeout
	if is_instance_valid(big) and is_instance_valid(k.root):
		var t0 := Time.get_ticks_usec(); _plant_trees()
		print("[city] lumen roof trees planted %s the cover: %d trees, %.1f ms" % ["under" if LoadGate._cover_up() else "after", trees.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	LoadGate.release("roof_trees")

func _plant_trees() -> void:
	trees_planted = true
	if trees.is_empty() or DisplayServer.get_name() == "headless": return     # (a server/bot: the trunk colliders only)
	# ONE species (broadleaf) and impostors only to 200 m: 4 species × LOD/impostor cells added ~16 draws to the views
	# that look across the Heights (11-01 VR A/B); a roof tree past 200 m is a few pixels in the fog
	var tk := Node3D.new(); tk.set_script(TreeKit); tk.name = "RoofTrees"; k.root.add_child(tk)
	var sp: Array = TreeKit.species(); var si := 0
	for i in sp.size(): if String(sp[i].name) == "broadleaf": si = i
	var r := RandomNumberGenerator.new(); r.seed = 1101
	for i in trees.size(): tk._add(si, trees[i], r.randf() * TAU, float(tree_sizes[i]) * r.randf_range(0.9, 1.1), false)
	tk._flush()
	for c in tk.get_children():
		if c is GeometryInstance3D and (c as GeometryInstance3D).visibility_range_end > 200.0: (c as GeometryInstance3D).visibility_range_end = 200.0

func describe() -> Dictionary:
	return {"holos": holos, "first_holos": holo_at.slice(0, 4), "gardens": gardens, "trees": trees.size(), "labels": labels, "pieces": k.pieces, "street_signs": street_signs.size()}
