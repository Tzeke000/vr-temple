extends Node3D
## LUMEN TOWER v2 (tower2-1105, Zeke 11-05 ~12:4x) — the TALLEST building in Lumen and ~25 % taller than any on Earth: the spire
## tip at TOP_Y = 1,035 m (Burj Khalifa: 828 m), on the north grid's block at City-local (18.75, −244) — ~25 m from the middle of
## Lumen's ground (city_big.gd BOUNDS centre (0, −228)); that block's old building is no longer built (city_big._north).
## Replaces v1's 186 m shaft (stage-1105 S2); the EDM stage, the mixer, the screens, the strobe sign and the boards come along.
##
## SHAPE (research: Burj Khalifa's setbacks, Willis Tower's bundled tubes ending at different heights, Shanghai Tower's sky
## lobbies) — a sheer EAST face (+X) that carries the glass ELEVATOR SPINE the whole way up, the other three faces stepping back
## in four tiers (25 → 22.5 → 19.5 → 16.5 m across), every face a curtain wall: recessed glazing with an interior-mapped room
## behind each window (Van Dongen 2008 — a ray against a virtual room box: back wall, side walls, floor, ceiling lamp, lit or
## not by the city's night), mullions + spandrels in the shader, real vertical FINS (0.55 m deep, every 3 m) as geometry,
## lit sky-lobby bands at every setback. On top: the ROOF DECK at ROOF_Y = 855 m (28 × 28 m, cantilevered) with the stage, a
## glass balustrade all round, THREE HELIPADS on arms off the west / north / south edges (city_skylanes lands flying cars on
## them), four crown fins and a 180 m spire with a beacon.
## INSIDE: a corporate LOBBY (the ground floor, 12 m tall: reception desk, security gates, the brand wall, seating, lit art,
## marble, the elevator bank) and the express ELEVATOR (tower_elevator.gd; server-authoritative via the Lift autoload).
## BILLBOARDS: two HOLOGRAPHIC 3D boards on the tower (tower_holo.gd) + the giant music board + Zeke's freestanding boards —
## (city1-1107) every one a HOLOGRAM now (holo_board.gd; Aurelion's are the template's SPECIAL gold volumes), none physical.
## COST: the far tower is drawn by Lumen's skyline stand-in (city_skyline.gd merges the tier MESH — its shader carries the
## stand-in's "core window material" line); up close each tier is its own mesh (visibility per tier), the detail (fins, the
## spine glass, the lobby, the roof) has short draw ranges, and only the tier bodies cast shadows.
const Mix := preload("res://scripts/stage_mix.gd")
const Elevator := preload("res://scripts/tower_elevator.gd")
const Holo := preload("res://scripts/tower_holo.gd")
## ★ THE COMPANY — name TBD (Zeke names it): every sign, the brand wall and the billboards read THIS one constant
const COMPANY_NAME := "AURELION"
const COMPANY_TAG := "SOUND  ·  VISION  ·  BEYOND"
const AT := Vector3(18.75, 0.0, -244.0)       ## City-local base centre (the north grid block NX[2], NZ[4])
const LOT := 25.0                             ## the footprint (the block's 25.5 m sidewalk square)
const LOBBY_Y := 0.12                         ## the lobby floor's top (= the car's floor at the lobby)
const LOBBY_H := 12.0
const NAME_Y := 9.6                           ## (DK-114) the 'AURELION TOWER' name's centre on the lobby face (was 5.6: behind the canopy)
const NAME_W := 14.0                          ## …its width (m) on the 25 m face
const ROOF_Y := 855.0                         ## the roof deck's top (the stage, the helipads)
const TOP_Y := 1035.0                         ## the spire tip: 828 m × 1.25
const SPIRE_H := TOP_Y - ROOF_Y
const PARAPET_H := 1.25                       ## the roof's glass balustrade height
## tiers: [x0, x1, z0, z1, y0, y1] tower-local — the +X face stays at 12.5 (the elevator spine), the rest steps back
const TIERS := [[-12.5, 12.5, -12.5, 12.5, LOBBY_H, 300.0], [-10.0, 12.5, -11.25, 11.25, 300.0, 520.0],
	[-7.0, 12.5, -9.75, 9.75, 520.0, 700.0], [-4.0, 12.5, -8.25, 8.25, 700.0, ROOF_Y - 2.5]]
const DECK := Rect2(-14.0, -14.0, 28.0, 28.0)   ## the roof deck (x, z)
const SHAFT_X := Vector2(8.0, 12.5)            ## the elevator spine's column (x), |z| < SHAFT_Z
const SHAFT_Z := 2.2
const PIT_X0 := 8.28                           ## (DK-116) the lobby slab stops here: the car's column (its floor from x 8.30) is a pit
const PIT_DROP := 0.01                         ## the pit floor sits this far under the lobby floor / the car floor at the lobby
const STAGE_LOCAL := Vector3(-3.0, ROOF_Y, -8.3)        ## the stage's origin on the roof (its crowd side +Z)
const ROOF_ARRIVE := Vector3(6.2, ROOF_Y, 0.0)          ## where you stand stepping out of the car at the roof
const STREET_ARRIVE := Vector3(0.0, 0.0, 15.5)          ## outside the lobby's front door (the +Z street)
const HELIPADS := [Vector3(-23.0, ROOF_Y, 0.0), Vector3(-5.0, ROOF_Y, -23.0), Vector3(-5.0, ROOF_Y, 23.0)]   ## W, N, S
const HELI_R := 6.0
const COOLDOWN := 1.5
const BILLBOARDS := [                                     ## City-local [at, yaw] freestanding boards (clear lots, data-checked)
	[Vector3(-86.0, 0.0, -56.0), PI * 0.5], [Vector3(84.0, 0.0, -66.0), 0.0]]
## (holofix-1107) the freestanding board: floats (no pole) — centre BOARD_Y m up, a SOLID deep-plum panel, the words warm yellow
const BOARD_Y := 8.0
const BOARD_SIZE := Vector3(9.0, 4.0, 0.8)
const BOARD_TINT := Color(1.0, 0.45, 0.85)         ## the hologram light (frame, rim, scan lines, the projector edge)
const BOARD_PANEL := Color(0.3, 0.04, 0.24)       ## the solid panel behind the words
const BOARD_INK := Color(1.0, 0.9, 0.3)            ## the words (contrast vs the panel ≈ 13:1)

var parts := {}                  ## (tests) name -> AABB (City-local)
var who_board: Label3D
var strobe_sign: Node3D
var elevator: Node3D             ## tower_elevator.gd
var holos: Array = []            ## tower_holo.gd
var holo_places: Array = []      ## (holo2-1107) the Looking-Glass emblems (+ any kiosk/ad) built here (holo_places.gd)
var _sign_mode: Label3D
var _sign_chips := {}
var boards: Array = []
var lifts := 0
var _cool := 0.0
var _sb: StaticBody3D
var _geo := {}                   ## "mat|chunk" -> [[centre, size, basis]] boxes to merge
var _mats := {}
var _chunk_vis := {}             ## chunk -> [visibility end, casts shadow]
var divisions: Array = []        ## (lobby-1107) the exhibits on display (data/aurelion_divisions.json, validated)
var lobby_holo: MultiMeshInstance3D   ## the desk's logo + every division's title (+ the holo showpieces): ONE draw
var _lobby_holo_xf: Array = []   ## [Transform3D, Color] per instance, flushed by _lobby_holos()

func _ready() -> void:
	name = "LumenTower"
	add_to_group("lumen_tower")
	position = AT
	set_meta("lod_self", true)        # city.gd: not merged into the skyline stand-in, never hidden — the tier bodies ARE the far LOD
	_sb = StaticBody3D.new(); _sb.name = "TowerBody"; _sb.set_meta("surface", "stone"); add_child(_sb)
	_mats = {"facade": _facade(), "glass": _glass_mat(Color(0.55, 0.75, 0.9, 0.16)), "metal": _mat(Color(0.13, 0.135, 0.15), 0.32, 0.85),
		"bronze": _mat(Color(0.52, 0.36, 0.2), 0.28, 1.0), "stone": _mat(Color(0.82, 0.76, 0.66), 0.45, 0.0), "marble": _marble(),
		"wood": _mat(Color(0.32, 0.18, 0.09), 0.42, 0.0), "leather": _mat(Color(0.07, 0.07, 0.08), 0.55, 0.0),
		"dark": _mat(Color(0.05, 0.05, 0.07), 0.3, 0.4), "deck": _mat(Color(0.2, 0.21, 0.24), 0.7, 0.1),
		"cyan": _glow(Color(0.3, 0.95, 1.0), 2.4), "pink": _glow(Color(1.0, 0.25, 0.75), 2.6), "warm": _glow(Color(1.0, 0.82, 0.55), 2.0),
		"white": _glow(Color(0.95, 0.97, 1.0), 1.6), "red": _glow(Color(1.0, 0.15, 0.1), 3.0), "beacon": _glow(Color(1.0, 0.15, 0.1), 4.0)}
	(_mats["beacon"] as StandardMaterial3D).disable_fog = true      # the spire's warning light reads through Lumen's haze (a landmark)
	_texture_mats()
	_tiers()
	_occluder()
	_lobby()
	_hall()
	_roof()
	_helipads()
	_spire()
	_flush_geo()
	for kl in key_legends:                      # (d7c-aur-1115) the legends are printed ON the glass keyboards (their drawn batch)
		var kb := get_node_or_null("%s_glass" % String((kl as Label3D).get_meta("kb_chunk", "lobby")))
		if kb: TextBoard.mounted(kl, kb)
	_lobby_holos()
	elevator = Node3D.new(); elevator.set_script(Elevator); elevator.name = "Elevator"; add_child(elevator)
	elevator.setup(self)
	parts["car_shaft"] = AABB(AT + Vector3(SHAFT_X.x, LOBBY_Y, -SHAFT_Z), Vector3(SHAFT_X.y - SHAFT_X.x, ROOF_Y - LOBBY_Y + 3.0, 2.0 * SHAFT_Z))
	parts["lift_street_to"] = AABB(AT + ROOF_ARRIVE, Vector3.ZERO)      # (stage1105 G1: the roof arrival)
	parts["lift_roof_to"] = AABB(AT + STREET_ARRIVE, Vector3.ZERO)
	for h in [[Vector3(-2.0, 72.0, 12.5 + Holo.D + 0.7), 0.0, 0], [Vector3(-1.0, 380.0, 11.25 + Holo.D + 0.7), 0.0, 1]]:   # (LED boxes proud of the +Z faces: the temple + the avenue see them)
		var ho := Node3D.new(); ho.set_script(Holo); ho.position = h[0]; ho.rotation.y = h[1]; add_child(ho); ho.setup(int(h[2]), self)
		holos.append(ho)
	_signs()
	_strobe_sign()

## (city1-1107, Zeke 11-06 22:55:04 "only draw what you can SEE") Aurelion is the biggest wall in Lumen and was never an
## occluder (it's lod_self: the skyline stand-in that makes the city's occluders skips it). One ArrayOccluder3D: an inset box
## per tier, from the lobby's ceiling to the tier's top — and never over the elevator SPINE (x ≥ SHAFT_X.x: you ride in it
## and look out of its glass; a camera inside an occluder would hide the world). Used only while occlusion culling is on
## (city.gd: in Lumen). IRIS_NO_LUMEN_OCC=1 = off (the same A/B switch as the city's).
var occluder: OccluderInstance3D
var base_occ: Array = []               ## (int5b-1114, tests) the base's occluder boxes [AABB, tower-local] — AB11
func _occluder() -> void:
	if OS.get_environment("IRIS_NO_LUMEN_OCC") != "": return
	var v := PackedVector3Array(); var idx := PackedInt32Array()
	const IN := 0.4
	for t in TIERS:
		var x0: float = float(t[0]) + IN; var x1: float = minf(float(t[1]), SHAFT_X.x) - IN
		var z0: float = float(t[2]) + IN; var z1: float = float(t[3]) - IN
		var y0: float = maxf(float(t[4]), LOBBY_H + 0.5); var y1: float = float(t[5]) - IN
		var b := v.size()
		for y in [y0, y1]:
			for c in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]: v.append(Vector3(c.x, y, c.y))
		for i in 4:
			var j := (i + 1) % 4
			idx.append_array([b + i, b + j, b + 4 + j, b + i, b + 4 + j, b + 4 + i])
		idx.append_array([b + 4, b + 5, b + 6, b + 4, b + 6, b + 7, b, b + 2, b + 1, b, b + 3, b + 2])
	# (int5b-1114, DK-28) THE 75 m BASE's solid stone: the west / east / back walls + the roof (round the tower, CORE_GAP off it) —
	# lumen_north_street measured 211 > 210 with the base in. Each occluder box sits INSIDE its stone box (0.05 in from every face),
	# so it can only hide what that stone already hides; the street face (glass + the sign band over a glass door) stays open.
	# Guard: aurbase_unit AB11 (every base occluder box inside a stone shell box; the street face + the skylight slot open).
	base_occ = []
	var y := LOBBY_Y; var gt := HALL_H - ROOF_T; const E := 0.05
	for sx in [-1.0, 1.0]:
		base_occ.append(AABB(Vector3(sx * (BH - 0.15) - 0.15 + E, y + E, -BH + E), Vector3(0.3 - 2.0 * E, gt - y - 2.0 * E, BASE_W - 2.0 * E)))
	base_occ.append(AABB(Vector3(-(BASE_W - 0.6) * 0.5 + E, y + E, -BH + E), Vector3(BASE_W - 0.6 - 2.0 * E, gt - y - 2.0 * E, 0.3 - 2.0 * E)))
	for r in _ring_rects(BH, LOT * 0.5 + CORE_GAP):
		var rr: Rect2 = r
		base_occ.append(AABB(Vector3(rr.position.x + E, gt + E, rr.position.y + E), Vector3(rr.size.x - 2.0 * E, ROOF_T - 2.0 * E, rr.size.y - 2.0 * E)))
	for a in base_occ:
		var ab: AABB = a; var b := v.size()
		for yy in [ab.position.y, ab.end.y]:
			for c in [Vector2(ab.position.x, ab.position.z), Vector2(ab.end.x, ab.position.z), Vector2(ab.end.x, ab.end.z), Vector2(ab.position.x, ab.end.z)]: v.append(Vector3(c.x, yy, c.y))
		for i in 4:
			var j := (i + 1) % 4
			idx.append_array([b + i, b + j, b + 4 + j, b + i, b + 4 + j, b + 4 + i])
		idx.append_array([b + 4, b + 5, b + 6, b + 4, b + 6, b + 7, b, b + 2, b + 1, b, b + 3, b + 2])
	var oc := ArrayOccluder3D.new(); oc.set_arrays(v, idx)
	occluder = OccluderInstance3D.new(); occluder.occluder = oc; occluder.name = "TowerOccluder"; add_child(occluder)

## the City's tower entry (world.gd): the flying cars plan round it, describe's tallest, the skyline + pose limits
func tower_entry() -> Dictionary:
	return {"c": AT, "s": Vector3(LOT, ROOF_Y + PARAPET_H, LOT), "col": Color(0.1, 0.12, 0.18), "shape": "signature",
		"district": "lumen_tower", "pent": SPIRE_H, "helipads": HELIPADS.map(func(p): return AT + p), "heli_r": HELI_R}

# ================================================================ geometry helpers
## a box into the merged mesh `mat` of `chunk` (+ a collider when solid)
## (smallfix-1109, tests) set before the tower is built ⇒ every _box is kept in `boxes_dbg` as [centre, size, mat, chunk, rotated]
static var keep_boxes := false
var boxes_dbg: Array = []
func _box(pname: String, c: Vector3, s: Vector3, mat: String, chunk: String, solid := false, b := Basis.IDENTITY) -> void:
	# (aurdesk-1114) [5] = the box's TRUE axis-aligned bounds (a rotated box's [1] is its unrotated size: the desk's stations turned
	# a quarter turn read as 0.5 m across the wrong axis to the overlap guards)
	if keep_boxes: boxes_dbg.append([c, s, mat, chunk, not b.is_equal_approx(Basis.IDENTITY), Transform3D(b, c) * AABB(-s * 0.5, s)])
	var key := mat + "|" + chunk
	if not _geo.has(key): _geo[key] = []
	_geo[key].append([c, s, b])
	if solid: _solid(c, s, b)
	if pname != "":
		var ab := AABB(AT + c - s * 0.5, s)
		parts[pname] = ab if not parts.has(pname) else (parts[pname] as AABB).merge(ab)

func _solid(c: Vector3, s: Vector3, b := Basis.IDENTITY) -> void:
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = s; cs.shape = bs; cs.position = c; cs.basis = b; _sb.add_child(cs)

## chunk → [visibility end (m), shadows]
func _chunk(nm: String, vis: float, shadow := false) -> String:
	_chunk_vis[nm] = [vis, shadow]; return nm

## every merged mesh, its origin at its own centre (a visibility range is measured to the instance)
func _flush_geo() -> void:
	_fold_hall_in()
	var bm := BoxMesh.new()
	for key in _geo:
		var boxes: Array = _geo[key]
		var mat: String = key.get_slice("|", 0); var chunk: String = key.get_slice("|", 1)
		var ab := AABB(boxes[0][0], Vector3.ZERO)
		for bx in boxes: ab = ab.expand(bx[0])
		var o := ab.get_center()
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var custom := false
		for bx in boxes:
			if bx.size() > 3:                 # (lobby-1107) any mesh (_piece: a cylinder, a swept profile …) — it carries its own normals
				st.append_from(bx[3], 0, Transform3D(bx[2], bx[0] - o)); custom = true; continue
			bm.size = bx[1]
			st.append_from(bm, 0, Transform3D((bx[2] as Basis).scaled(Vector3.ONE), bx[0] - o))
		if not custom: st.generate_normals()
		var mi := MeshInstance3D.new(); mi.name = "%s_%s" % [chunk, mat]; mi.mesh = st.commit(); mi.position = o
		mi.material_override = _mats[mat]
		var cv: Array = _chunk_vis.get(chunk, [400.0, false])
		mi.visibility_range_end = 0.0 if cv[0] >= 900.0 else cv[0]; mi.visibility_range_end_margin = 20.0   # (900 = always: the far LOD)
		# (integ5-1108, renderbudget lumen_north_street: the lobby is 96 m across the plaza) a LOBBY batch of nothing but small
		# pieces (< 0.5 m in both smaller dims: trims, strips, rails — aurspacefix's rule) or a division's glow is drawn ≤ 60 m
		if chunk == "lobby" and (mat.begins_with("div_") or (not custom and boxes.all(func(bx): return _small(bx[1])))):
			mi.visibility_range_end = LOBBY_DETAIL_M; mi.visibility_range_end_margin = 5.0
		elif chunk == "hall_in":
			mi.visibility_range_end_margin = 5.0
		elif chunk == "hall" and not custom and boxes.all(func(bx): return _small(bx[1])):   # (aurbase-1114) the base's trims
			mi.visibility_range_end = HALL_TRIM_M; mi.visibility_range_end_margin = 10.0
		elif chunk == "lobby" and mat in LOBBY_INSIDE:      # the furnishing only seen THROUGH the storefront: ≤ 80 m (north street
			mi.visibility_range_end = LOBBY_INSIDE_M; mi.visibility_range_end_margin = 5.0   # is 96 m off: ~2 draws a batch there)
		if not (cv[1] and mat == "facade"): mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); Solid.decor(mi)
	_geo.clear()

## (aurstair-1114, tower 3060 tour: the grand stair stop 109 → 172 draws) THE HALL'S FURNISHING RIDES THE SHELL'S BATCHES
## WHERE IT CAN — as the sky lobbies did in the skyline kit (c76d9e3). A batch is a draw whatever its size, and the shell's
## batches are drawn from 600 m anyway, so a hall_in batch whose material ALSO has a hall batch (the grand stair's marble
## treads, its + the mezzanine's glass rails, the planters' stone, the demo stage's dark, the strips) is folded into that
## shell batch: one draw fewer inside the hall, none more outside — UNLESS it would change the shell batch's range class
## (a trims-only shell batch is drawn ≤ HALL_TRIM_M: a big piece folded in would draw it to 600 m) — then it stays.
## Materials with no shell batch (wood, leather, gold) keep their own ≤ HALL_IN_M batches. Returns the folded keys.
var hall_folded: PackedStringArray = []
func _fold_hall_in() -> PackedStringArray:
	for key in _geo.keys():
		var mat: String = key.get_slice("|", 0)
		if key.get_slice("|", 1) != "hall_in" or not _geo.has(mat + "|hall"): continue
		var shell: Array = _geo[mat + "|hall"]; var furn: Array = _geo[key]
		var trims_only := func(a: Array) -> bool: return a.all(func(bx): return bx.size() <= 3 and _small(bx[1]))
		if trims_only.call(shell) and not trims_only.call(furn): continue     # (would lift a ≤ 150 m trims batch to 600 m)
		shell.append_array(furn); _geo.erase(key); hall_folded.append(mat)
	return hall_folded

const LOBBY_DETAIL_M := 60.0          ## (integ5-1108) the lobby's small-piece + division-glow batches: drawn ≤ this
## (integ5-1108) the lobby batches that are ONLY furnishing inside (desk/banner gold, seats, wood) — never the walls,
## storefront glass, mullions, canopy, ceiling-cove light or the brand wall (those make the tower's base from the street)
const LOBBY_INSIDE := ["gold", "leather", "wood"]   ## (not the marble: it is the floor slab — no hole from afar)
const LOBBY_INSIDE_M := 80.0
static func _small(sz: Vector3) -> bool:
	var d := [absf(sz.x), absf(sz.y), absf(sz.z)]; d.sort()
	return d[1] < 0.5

## (d7c-aur-1115, Zeke 11-14 VR "TEXTURE EVERYTHING — grandiose now, needs sprucing up"; 11-14 decision: warm MATERIALS, NO warm
## lighting) the tower's flat-colour stone / walnut / leather / steel become SCANNED CC0 sets (Poly Haven / ambientCG, already in
## textures/ + CREDITS.txt) on world-space triplanar mapping (pbr.gd: no UVs needed on the merged boxes). The SAME materials, so the
## same batches: no new draw. Stone = travertine (a warm limestone, tinted so AB10's "stone warm" still reads), walnut = dark_wood,
## leather = brown leather (Poly Haven, Rob Tuytel), metal = brushed steel kept dark. IRIS_NO_HALL_TEX=1 = the flat colours (A/B).
const TEX_MATS := {"stone": ["travertine", 3.0, Color(1.0, 0.95, 0.86)], "wood": ["wood", 1.2, Color(1.0, 0.92, 0.85)],
	"leather": ["leather", 0.8, Color(0.75, 0.62, 0.55)], "metal": ["metal_brushed", 1.0, Color(0.32, 0.33, 0.35)]}
var textured: PackedStringArray = []       ## (tests) the materials that got a scanned texture
func _texture_mats() -> void:
	if OS.get_environment("IRIS_NO_HALL_TEX") == "1": return
	for mn in TEX_MATS:
		var spec: Array = TEX_MATS[mn]
		if not ResourceLoader.exists("res://textures/%s/diff.jpg" % spec[0]): continue
		var m: StandardMaterial3D = PBR.mat(spec[0], spec[1], spec[2]).duplicate()
		var old: StandardMaterial3D = _mats[mn]
		m.metallic = old.metallic
		if mn == "metal": m.roughness = 0.6                       # (brushed steel: the scan's roughness map × 0.6)
		_mats[mn] = m; textured.append(mn)

func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; return m

func _glow(c: Color, e: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new(); m.albedo_color = c; m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = e
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; return m

func _glass_mat(c: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new(); m.albedo_color = c; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04; m.metallic = 0.4; m.metallic_specular = 0.9; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# ================================================================ the tiers (curtain wall + fins + sky-lobby bands)
func _tiers() -> void:
	for i in TIERS.size():
		var t: Array = TIERS[i]
		var x0: float = t[0]; var x1: float = t[1]; var z0: float = t[2]; var z1: float = t[3]; var y0: float = t[4]; var y1: float = t[5]
		# (deployfix-1106) the always-drawn chunks (tier bodies, setback bands) are ONE mesh per material for all 4 tiers, and the
		# spine one per material at 650 m (measured to its centre ≈ 430 m up: every vantage that saw spine0/1 still sees it) —
		# was a mesh per tier: 4 facade + 8 band + 12 spine draws, xr/renderbudget RB2 (the tower in view from the temple + the avenue)
		var ch := _chunk("tiers", 900.0, true)
		var h := y1 - y0; var yc := (y0 + y1) * 0.5
		# the body, split round the elevator spine (x SHAFT_X, |z| < SHAFT_Z on the +X face): solid
		_box("tier%d" % i, Vector3((x0 + SHAFT_X.x) * 0.5, yc, (z0 + z1) * 0.5), Vector3(SHAFT_X.x - x0, h, z1 - z0), "facade", ch, true)
		for sz in [-1.0, 1.0]:
			var za: float = SHAFT_Z if sz > 0 else z0; var zb: float = z1 if sz > 0 else -SHAFT_Z
			_box("tier%d" % i, Vector3((SHAFT_X.x + x1) * 0.5, yc, (za + zb) * 0.5), Vector3(x1 - SHAFT_X.x, h, zb - za), "facade", ch, true)
		# fins every 3 m on every face (0.55 m deep, 0.22 m thick), decor
		var fc := _chunk("fins%d" % i, 420.0)
		var nx := int((x1 - x0) / 3.0); var nz := int((z1 - z0) / 3.0)
		for k in range(1, nx):
			var x = x0 + (x1 - x0) * k / nx
			for sz in [-1.0, 1.0]:
				_box("", Vector3(x, yc, (z1 if sz > 0 else z0) + sz * 0.27), Vector3(0.22, h, 0.55), "metal", fc)
		for k in range(1, nz):
			var z = z0 + (z1 - z0) * k / nz
			_box("", Vector3(x0 - 0.27, yc, z), Vector3(0.55, h, 0.22), "metal", fc)
			if absf(z) > SHAFT_Z + 0.4: _box("", Vector3(x1 + 0.27, yc, z), Vector3(0.55, h, 0.22), "metal", fc)
		# chamfered corner columns (lit edge strips: the silhouette reads at night)
		for cx in [x0, x1]:
			for cz in [z0, z1]:
				_box("", Vector3(cx, yc, cz), Vector3(0.7, h, 0.7), "cyan" if i % 2 == 0 else "pink", fc)
		# the setback terrace: a lit sky-lobby band + the terrace's crown cornice
		var bc := _chunk("bands", 900.0)
		# (b2gate-1106) both cut round the express car's column: they used to span it, solid, so a VR rider's body hit all 8
		# of them on the way up/down (popped up to 1.7 m off the car floor at 14 m, 300 m … the roof — xr/elevator)
		_band_cut(Vector3((x0 + x1) * 0.5, y1 - 0.6, (z0 + z1) * 0.5), Vector3(x1 - x0 + 0.5, 1.2, z1 - z0 + 0.5), "pink" if i == TIERS.size() - 1 else "cyan", bc)   # (holes: ledges you can land on are solid)
		_band_cut(Vector3((x0 + x1) * 0.5, y0 + 2.0, (z0 + z1) * 0.5), Vector3(x1 - x0 + 0.3, 0.5, z1 - z0 + 0.3), "white", bc)
		# the spine: glass outside the car's column, a solid band at every setback (you rise past the floors + the city)
		var sc := _chunk("spine", 650.0)
		# (smallfix-1109 DK-56c) 4 mm short of the metal bands (top/bottom) and of the white bands' cut faces (z ±SHAFT_Z): no shared face
		_box("spine_glass", Vector3(SHAFT_X.y + 0.1, yc, 0), Vector3(0.12, h - 4.0 - 0.008, 2.0 * SHAFT_Z - 0.008), "glass", sc)
		_box("", Vector3(SHAFT_X.y + 0.15, y0 + 1.0, 0), Vector3(0.3, 2.0, 2.0 * SHAFT_Z + 0.6), "metal", sc, true)
		_box("", Vector3(SHAFT_X.y + 0.15, y1 - 1.0, 0), Vector3(0.3, 2.0, 2.0 * SHAFT_Z + 0.6), "metal", sc, true)
		for y in range(int(y0 + 4.2), int(y1 - 2.0), 21):          # spine ribs every 5 floors (the speed reads)
			_box("", Vector3(SHAFT_X.y + 0.2, y, 0), Vector3(0.18, 0.35, 2.0 * SHAFT_Z + 0.4), "white", sc, true)
		_solid(Vector3(SHAFT_X.y + 0.1, yc, 0), Vector3(0.2, h, 2.0 * SHAFT_Z))      # (the spine glass is solid: nobody falls out)
	parts["tower"] = AABB(AT + Vector3(-LOT * 0.5, 0, -LOT * 0.5), Vector3(LOT, TOP_Y, LOT))

## (b2gate-1106) a solid slab across a whole tier (c.z = 0), with the express car's column (x SHAFT_X, |z| < SHAFT_Z) left open
## through it — west of the column, either side of it, and the lip outside the spine glass. Same look from outside (the
## pieces merge into the same mesh per material)
func _band_cut(c: Vector3, s: Vector3, mat: String, chunk: String, solid := true) -> void:
	var xa := c.x - s.x * 0.5; var xb := c.x + s.x * 0.5; var za := c.z - s.z * 0.5; var zb := c.z + s.z * 0.5
	_box("", Vector3((xa + SHAFT_X.x) * 0.5, c.y, c.z), Vector3(SHAFT_X.x - xa, s.y, s.z), mat, chunk, solid)
	for sz in [-1.0, 1.0]:
		var zi: float = SHAFT_Z * sz; var zo: float = zb if sz > 0 else za
		_box("", Vector3((SHAFT_X.x + xb) * 0.5, c.y, (zi + zo) * 0.5), Vector3(xb - SHAFT_X.x, s.y, absf(zo - zi)), mat, chunk, solid)
	if xb > SHAFT_X.y: _box("", Vector3((SHAFT_X.y + xb) * 0.5, c.y, 0.0), Vector3(xb - SHAFT_X.y, s.y, 2.0 * SHAFT_Z), mat, chunk, solid)

## the curtain wall: recessed glazing with an INTERIOR-MAPPED room behind every window (Van Dongen 2008), mullions + spandrels,
## lit at night by the city's `city_lights`. (The line `float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;` makes Lumen's skyline
## stand-in take this mesh as a "core window" facade — city_skyline.gd _style.)
func _facade() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;
varying vec3 wpos;
varying vec3 wnrm;
const float FH = 4.2;
const float BW = 1.5;
const float RDEPTH = 5.0;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	float side = step(abs(wnrm.y), 0.5);
	float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
	vec3 ua = abs(wnrm.x) > 0.5 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec2 cf = vec2(u / BW, wpos.y / FH);
	vec2 cell = floor(cf); vec2 f = fract(cf);
	float face = abs(wnrm.x) > 0.5 ? sign(wnrm.x) * 37.0 : sign(wnrm.z) * 71.0;
	float glass = side * step(0.05, f.x) * step(f.x, 0.95) * step(0.2, f.y) * step(f.y, 0.97);
	// the room behind: the view ray in room space (x along the facade, y up, z into the building)
	vec3 V = normalize(wpos - CAMERA_POSITION_WORLD);
	vec3 rd = vec3(dot(V, ua), V.y, -dot(V, wnrm));
	rd.z = max(rd.z, 0.02);
	vec3 ro = vec3(f.x * BW, f.y * FH, 0.12);
	float tx = rd.x > 0.0 ? (BW - ro.x) / rd.x : -ro.x / min(rd.x, -1e-4);
	float ty = rd.y > 0.0 ? (FH - ro.y) / rd.y : -ro.y / min(rd.y, -1e-4);
	float tz = (RDEPTH - ro.z) / rd.z;
	float tm = min(tx, min(ty, tz));
	vec3 hp = ro + rd * tm;
	vec2 id = cell + vec2(face, 0.0);
	float r = h21(id); float r2 = fract(r * 17.31); float r3 = fract(r * 7.77);
	vec3 wallc = mix(vec3(0.75, 0.72, 0.66), vec3(0.55, 0.62, 0.7), r3);
	vec3 room = wallc * 0.55;
	if (tm == ty) { room = rd.y > 0.0 ? vec3(0.85) * (1.2 - 0.4 * length(hp.xz - vec2(BW * 0.5, 2.5)) ) : vec3(0.35, 0.3, 0.27); }
	else if (tm == tx) { room = wallc * 0.45; }
	else { room = wallc * (0.6 + 0.25 * step(0.45, fract(hp.x * 0.9 + r))) ; }
	room *= exp(-hp.z * 0.12);
	float lit = step(mix(0.8, 0.42, city_lights), r);
	vec3 tint = r2 < 0.35 ? vec3(0.55, 0.95, 1.0) : (r2 < 0.6 ? vec3(1.0, 0.55, 0.9) : vec3(1.0, 0.85, 0.6));
	vec3 inside = room * mix(0.06, 1.0, lit) * mix(vec3(1.0), tint, 0.5) * mix(0.35, 1.25, city_lights);
	float fres = pow(1.0 - clamp(-dot(V, wnrm), 0.0, 1.0), 4.0);
	vec3 frame = mix(vec3(0.16, 0.17, 0.2), vec3(0.08, 0.09, 0.12), step(0.2, f.y));
	ALBEDO = mix(frame, vec3(0.03, 0.05, 0.08), glass);
	ROUGHNESS = mix(0.45, 0.04, glass); METALLIC = mix(0.7, 0.9, glass); SPECULAR = 0.6;
	EMISSION = glass * inside * (1.0 - fres * 0.85) + (1.0 - side) * vec3(0.0);
}
"""
	var m = ShaderMaterial.new(); m.shader = sh
	return m

## polished marble (procedural veins), world-space
func _marble() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wp;
uniform bool object_space = false;   // (DK-116) on a MOVING body: the pattern rides with it (world space slid it at 45 m/s)
void vertex() { wp = object_space ? VERTEX : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float n2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5); float b = fract(sin(dot(i + vec2(1, 0), vec2(127.1, 311.7))) * 43758.5);
	float c = fract(sin(dot(i + vec2(0, 1), vec2(127.1, 311.7))) * 43758.5); float d = fract(sin(dot(i + vec2(1, 1), vec2(127.1, 311.7))) * 43758.5);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y); }
void fragment() {
	vec2 p = wp.xz * 0.6 + wp.y * 0.3;
	float t = n2(p) * 0.5 + n2(p * 2.1) * 0.25 + n2(p * 4.3) * 0.125;
	float vein = smoothstep(0.035, 0.0, abs(sin((p.x + p.y * 0.4 + t * 5.0) * 2.2)) * 0.12);
	vec2 tile = fract(wp.xz / 1.2); float grout = step(0.985, max(tile.x, tile.y));
	// (aurdesk-1114, Zeke 11-14 "warmer") a warm cream marble with brown veins (was a cool white 0.9/0.89/0.86 + grey veins, and its
	// 0.7 specular mirrored the blue sky over the whole hall floor)
	ALBEDO = mix(vec3(0.88, 0.81, 0.70), vec3(0.42, 0.31, 0.21), vein * 0.8) * (1.0 - grout * 0.35);
	ROUGHNESS = 0.12 + grout * 0.5; SPECULAR = 0.55;
}
"""
	var m = ShaderMaterial.new(); m.shader = sh
	return m

# ================================================================ THE LOBBY (ground floor, 12 m tall)
## +Z front: a glass storefront with a 4 m open entrance; inside — security gates across the floor, the reception desk, the
## BRAND WALL (the company's lit name) at the back, seating, a lit sculpture, (lobby-1107) the U-shaped RECEPTION DESK and
## AURELION'S DIVISIONS on display along the back wall (data/aurelion_divisions.json), and the ELEVATOR BANK on the east
## wall (the express car + two dressed-up doors either side)
func _lobby() -> void:
	var ch := _chunk("lobby", 140.0)
	var y = LOBBY_Y; var H := LOBBY_H; var hl := LOT * 0.5
	# (flicker3-1113, DK-116 — Zeke 11-12 23:10 "the ground OF THE ELEVATOR" flickers) the slab used to run on under the car's
	# column, its top EXACTLY at the car floor's top whenever the car stood at the lobby (both y = LOBBY_Y): two coplanar floors.
	# Now the slab is cut round the column (x PIT_X0 … the slab's east edge, |z| < SHAFT_Z) and the column gets a PIT floor
	# PIT_DROP lower (solid: nothing falls through; hidden under the car / behind the closed landing doors). zfight Z2.
	var fe := (LOT + 0.5) * 0.5
	_box("lobby_floor", Vector3((-fe + PIT_X0) * 0.5, y - 0.11, 0), Vector3(PIT_X0 + fe, 0.22, LOT + 0.5), "marble", ch, true)
	for sz in [-1.0, 1.0]:
		_box("lobby_floor", Vector3((PIT_X0 + fe) * 0.5, y - 0.11, sz * (SHAFT_Z + fe) * 0.5), Vector3(fe - PIT_X0, 0.22, fe - SHAFT_Z), "marble", ch, true)
	_box("lobby_floor", Vector3((PIT_X0 + fe) * 0.5, y - 0.11 - PIT_DROP, 0), Vector3(fe - PIT_X0, 0.22, 2.0 * SHAFT_Z), "dark", ch, true)
	_box("lobby_ceiling", Vector3((-hl + SHAFT_X.x) * 0.5, H - 0.3, 0), Vector3(SHAFT_X.x + hl, 0.6, LOT), "stone", ch, true)   # (round the spine)
	for sz in [-1.0, 1.0]:
		_box("lobby_ceiling", Vector3((SHAFT_X.x + hl) * 0.5, H - 0.3, sz * (SHAFT_Z + hl) * 0.5), Vector3(hl - SHAFT_X.x, 0.6, hl - SHAFT_Z), "stone", ch, true)
	for x in [-9.0, -4.5, 0.0, 4.5]:                         # ceiling light coves
		_box("", Vector3(x, H - 0.62, 0), Vector3(0.4, 0.05, LOT - 4.0), "white", ch)
	# walls: the back (−Z) + west (−X) are stone, the east (+X) carries the elevator bank, the front (+Z) is glass with the door
	# (aurbase-1114) the back wall opens behind the gates (x BACK_DOOR, the secure side) onto the back hall + the grand stair
	_box("lobby_wall", Vector3((-hl + BACK_DOOR.x) * 0.5, H * 0.5, -hl + 0.15), Vector3(BACK_DOOR.x + hl, H, 0.3), "stone", ch, true)
	_box("lobby_wall", Vector3((BACK_DOOR.y + hl) * 0.5, H * 0.5, -hl + 0.15), Vector3(hl - BACK_DOOR.y, H, 0.3), "stone", ch, true)
	_box("lobby_wall", Vector3((BACK_DOOR.x + BACK_DOOR.y) * 0.5, (BACK_DOOR_H + H) * 0.5, -hl + 0.15), Vector3(BACK_DOOR.y - BACK_DOOR.x, H - BACK_DOOR_H, 0.3), "stone", ch, true)
	_box("lobby_wall", Vector3(-hl + 0.15, H * 0.5, 0), Vector3(0.3, H, LOT), "stone", ch, true)
	# the east wall (x = SHAFT_X.x): stone, the express car's landing door at |z| < 0.75, the spine column behind it
	var ex := SHAFT_X.x
	for sz in [-1.0, 1.0]:
		var za = 0.75 * sz; var zb = hl * sz
		_box("lobby_wall", Vector3(ex + 0.1, H * 0.5, (za + zb) * 0.5), Vector3(0.2, H, absf(zb - za)), "stone", ch, true)
		_box("lobby_wall", Vector3((ex + SHAFT_X.y) * 0.5, H * 0.5, sz * (SHAFT_Z + 0.1)), Vector3(SHAFT_X.y - ex, H, 0.2), "stone", ch, true)
	_box("lobby_wall", Vector3(ex + 0.1, (2.6 + H) * 0.5, 0), Vector3(0.2, H - 2.6, 1.5), "stone", ch, true)    # over the door
	_box("lobby_wall", Vector3(hl - 0.15, H * 0.5, 0), Vector3(0.3, H, LOT), "stone", ch, true)               # the outer east wall
	# the elevator bank's portal: bronze surround + two more (decor) car doors, each with a hall lantern
	for z in [-5.0, 0.0, 5.0]:
		_box("", Vector3(ex - 0.05, 1.35, z - 0.85), Vector3(0.12, 2.7, 0.14), "bronze", ch)
		_box("", Vector3(ex - 0.05, 1.35, z + 0.85), Vector3(0.12, 2.7, 0.14), "bronze", ch)
		_box("", Vector3(ex - 0.05, 2.72, z), Vector3(0.12, 0.14, 1.84), "bronze", ch)
		if z != 0.0:
			_box("", Vector3(ex - 0.02, 1.3, z), Vector3(0.06, 2.6, 1.56), "metal", ch)      # (decor: out of service — one express car)
	_box("", Vector3(ex - 0.2, 6.0, 0), Vector3(0.1, 3.0, 14.0), "dark", ch, true)                  # the bank's dark glass header
	_box("", Vector3(ex - 0.26, 4.9, 0), Vector3(0.04, 0.08, 14.0), "cyan", ch)
	# (d7c-aur-1115, Zeke 11-15 "YES — remove the old tower front inside the hall": aurfix option 1a) the core's old STREET FACE —
	# its glass storefront, mullions, bronze door header and entrance canopy — stood INSIDE the 75 m hall since aurbase wrapped
	# it: a building front inside a building. Gone: the lobby is now the hall's open RECEPTION ALCOVE (its 12 m ceiling, walls,
	# gates and lifts stay). Only a bronze frame marks the alcove's mouth (it rides the lobby's bronze batch: no new draw).
	if not ONE_BUILDING:
		for sx in [-1.0, 1.0]:
			var xa = 2.0 * sx; var xb = hl * sx
			_box("lobby_glass", Vector3((xa + xb) * 0.5, H * 0.5, hl - 0.1), Vector3(absf(xb - xa), H, 0.1), "glass", ch, true)
		_box("canopy", Vector3(0, 4.6, hl + 2.2), Vector3(9.0, 0.25, 4.4), "metal", ch, true)
	else:
		_box("alcove_frame", Vector3(0, H - 0.6 - 0.25, hl - 0.2), Vector3(LOT - 0.6, 0.5, 0.3), "bronze", ch)   # the lintel under the ceiling slab
		for sx in [-1.0, 1.0]:
			_box("alcove_frame", Vector3(sx * (hl - 0.45), (y + H - 1.1) * 0.5, hl - 0.2), Vector3(0.3, H - 1.1 - y, 0.3), "bronze", ch)
	# security gates: a line of 6 speed-gate cabinets across the floor at x = 3, glass flaps open (decor), lanes 1.0 m
	for i in 7:
		var z = -6.0 + i * 2.0
		_box("gates", Vector3(3.0, 0.55 + y, z), Vector3(1.4, 1.1, 0.24), "metal", ch, true)
		_box("", Vector3(3.0, 1.11 + y, z), Vector3(1.4, 0.03, 0.26), "cyan", ch)
		if i < 6:
			for s in [-1.0, 1.0]: _box("", Vector3(3.25, 0.9 + y, z + s * 0.3 + 1.0 - s * 0.0), Vector3(0.5, 0.6, 0.02), "glass", ch)
	for s in [-1.0, 1.0]: _box("gates", Vector3(3.0, 0.55 + y, s * 9.5), Vector3(0.3, 1.1, 5.0), "stone", ch, true)   # rails to the walls
	_reception_desk(ch)
	_divisions(ch)
	# the BRAND WALL (west): a dark stone panel, a lit logo frame (the name + tag are Label3D below)
	_box("brand_wall", Vector3(-hl + 0.45, 6.0, 0), Vector3(0.3, 8.0, 16.0), "dark", ch, true)
	_box("", Vector3(-hl + 0.62, 6.0, 0), Vector3(0.04, 0.08, 15.0), "cyan", ch)
	_box("", Vector3(-hl + 0.62, 2.2, 0), Vector3(0.04, 0.08, 15.0), "cyan", ch)
	_box("", Vector3(-hl + 0.62, 9.8, 0), Vector3(0.04, 0.08, 15.0), "pink", ch)
	# seating: two lounge groups by the windows (low leather sofas + a stone table) + planters
	for g in [Vector3(-6.5, 0, 8.0), Vector3(-6.5, 0, -6.0)]:   # (lobby-1107) the back group forward: the divisions line the back wall
		for s in [-1.0, 1.0]:
			_box("seat", g + Vector3(s * 1.6, 0.22 + y, 0), Vector3(0.9, 0.44, 2.6), "leather", ch, true)
			_box("", g + Vector3(s * 2.0, 0.6 + y, 0), Vector3(0.2, 0.5, 2.6), "leather", ch)
		_box("seat", g + Vector3(0, 0.2 + y, 0), Vector3(1.2, 0.4, 1.4), "marble", ch, true)
	for p in [Vector3(-11.0, 0, 11.0), Vector3(6.5, 0, 11.0), Vector3(-11.3, 0, -9.4)]:   # (aurbase-1114: (6.5, −11) stood in the back door's way)
		_box("planter", p + Vector3(0, 0.45 + y, 0), Vector3(1.2, 0.9, 1.2), "stone", ch, true)
	# (lobby5b-1114, DK-28 — Zeke 11-13 VR) THE CENTERPIECE replaces the sound-bar sculpture on the same spot (on the door →
	# desk sightline, research §2.5): SONIC-1 in a beam of light under hanging rings that ripple (lobby_centerpiece.gd)
	_centerpiece(ch)
	_display_case(ch)
	# lobby labels
	# (DK-116) the brand + tag words stood IN the lit strips' face (x −hl + 0.64), their card 6 mm INSIDE the strips: now the card
	# floats LORE_GAP proud of the strips (zfight Z1)
	var bw := -hl + 0.64 + LORE_GAP + TextBoard.DEPTH
	# (lobby5b-1114) Aurelion's GOLD — research §2.4
	var brand := _label(COMPANY_NAME, 360, Holo.HoloBoard.SPECIAL, 0.012); brand.position = Vector3(bw, 6.9, 0); brand.rotation.y = PI * 0.5
	brand.visibility_range_end = 90.0; brand.outline_size = 0; add_child(brand)
	var tag := _label(COMPANY_TAG, 90, Color(1.0, 0.6, 0.9), 0.012); tag.position = Vector3(bw, 4.4, 0); tag.rotation.y = PI * 0.5
	tag.visibility_range_end = 90.0; tag.outline_size = 0; add_child(tag)
	var lift := _label("EXPRESS  ·  SKY DECK  855 m  ·  ROOF STAGE", 64, Color(0.6, 1.0, 1.0), 0.008); lift.position = Vector3(ex - 0.28, 4.4, 0)
	lift.rotation.y = -PI * 0.5; lift.visibility_range_end = 60.0; add_child(lift)
	# (DK-114, Zeke 11-12 23:07 + 11-13 13:36 "literally just move it ~4 m UP") the name sat at y 5.6 — ~29 m wide on a 25 m face
	# (font 160 × 0.02: it STUCK OUT past the building) with the entrance CANOPY (y 4.6, 4.4 m deep) cutting through its lower
	# half, so from the street the canopy hid it. Now 4 m up, fitted to NAME_W of the face (flush: its backing sits DEPTH behind
	# the words, on the glass), in the group the sight-line guard walks (textui W5: clear line of sight from the street in front).
	# (aurbase-1114) …and since the 75 m BASE wraps the lobby, the name is on the BASE's street face (BH), over its canopy
	var door := _label(COMPANY_NAME + "  TOWER", 320, Color(0.85, 0.97, 1.0), 0.02); door.position = Vector3(0, NAME_Y, BH + 0.06)
	door.name = "TowerName"; door.visibility_range_end = 320.0; door.set_meta("fit_w", BASE_NAME_W); add_child(door); _fit(door)
	door.add_to_group("facade_sign"); door.set_meta("sign_wall", [self, Rect2(-BH, LOBBY_Y, BASE_W, HALL_H)])
	parts["lobby"] = AABB(AT + Vector3(-hl, y, -hl), Vector3(LOT, H - y, LOT))
	parts["lobby_door"] = AABB(AT + Vector3(-2.0, y, hl - 0.3), Vector3(4.0, 4.1, 0.6))

# ---------------------------------------------------------------- (aurbase-1114, DK-24 + DK-28) THE 75 m BASE: THE GRAND HALL
## Zeke 11-07 ("the base about 3× bigger") + 11-13 VR ("a top corporation's HQ") + 11-14 ("can't wait for that 75 m base").
## The space was reserved by aurspace-1107 (city_big AURELION_FUTURE_BASE: 75 × 75 m round AT, its blocks cleared). Research
## research/corporate_lobby_layout_2026-11-13.md §2.0–2.3: the express shaft can't leave the tower's 25 m core, so the core —
## today's lobby, reception desk + 3 crystal stations + gates + lifts + divisions + glass case, all kept — becomes the
## RECEPTION + SECURE LIFT HALL, and the base grows round it:
##   street → a canopy + a LOW VESTIBULE (4.5 m: compression) → the GRAND HALL (24 m: release) with SONIC-1's monument on the
##   door → lobby-door axis → the lobby (desk → gates → lifts) → behind the gates a door in the core's back wall → the BACK HALL
##   (the demo theatre, behind a full-height glass screen: the secure side) → the GRAND STAIR → the MEZZANINE (+8 m, a U along
##   the west / back / east walls looking down on the monument: the client briefing floor).
##   The west wing = the Sky Deck queue + café; the east wing = the client lounge + coffee bar (public, in front of the screen).
## MODULAR (skill modular-city-building): every piece is a _box into the merged material × chunk batches — the shell ("hall",
## always drawn: it IS the tower's base from the city) and the furnishing ("hall_in", ≤ HALL_IN_M) — so the whole base costs
## a draw per material per chunk, whatever its size; the stair's slope is ONE primitive ramp collider under drawn treads.
## (d7c-aur-1115) hall + tower = ONE building (the core's old street face + the doubled brand panel gone). IRIS_AUR_OLD_FRONT=1 = the old.
static var ONE_BUILDING := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const BASE_W := 75.0                  ## = city_big AURELION_FUTURE_BASE (3 × LOT), centred on AT
const BH := BASE_W * 0.5
const HALL_H := 24.0                  ## the grand hall's ceiling (the lobby core: LOBBY_H 12) — research §2.4
const ROOF_T := 0.6
const CORE_GAP := 0.9                 ## the roof stops this far off the tower (its fins 0.55 + corner columns): a skylight slot
const VEST := Vector3(8.0, 4.5, 4.4)  ## the low vestibule inside the street door (w, h, d)
const DOOR_W := 6.0                   ## the street door's opening
const MEZZ_Y := 8.0                   ## the mezzanine floor's top over the hall floor
const MEZZ_D := 7.7                   ## its depth off the walls (a U: west, back, east)
const MEZZ_T := 0.4
const RAIL_H := 1.1
const SCREEN_Z := -12.55              ## the full-height glass screen line between the public hall and the back hall
const BACK_DOOR := Vector2(4.0, 7.0)  ## the core's back-wall door (x), behind the gates (x > 3): the secure side
const BACK_DOOR_H := 3.5
const STAIR_X := Vector2(3.56, 7.44)  ## the grand stair's treads (x); its glass sides at 3.5 / 7.5
const STAIR_N := 50                   ## 50 × (0.16 rise, 0.32 run) = 8 m up over 16 m
const STAIR_RUN := 0.32
const STAIR_Z0 := -13.5               ## the first riser (z); the top tread meets the mezzanine's edge
const BASE_NAME_W := 30.0             ## 'AURELION TOWER' across the base's 75 m street face
const SIGN_BAND := Vector2(6.6, 14.8)  ## (y) the street face's stone band: the name (NAME_Y) + the decks board on it
const HALL_IN_M := 60.0               ## the hall's furnishing: drawn ≤ this
const HALL_SHELL_M := 600.0           ## the base's shell (24 m tall: past this the tower's always-drawn tiers carry the skyline)
const HALL_TRIM_M := 150.0            ## a shell batch of nothing but trims (strips, cornices, mullions): drawn ≤ this
var mezz_rects: Array = []            ## (tests) the mezzanine's slabs [Rect2 x/z, tower-local]
var roof_slot_closed := false          ## (aurfix-1114, tests) the skylight slot round the tower is covered
var stair_ramp: Dictionary = {}       ## (tests) {z0, z1, y0, y1, x0, x1}

## the base: shell, vestibule, the brand panel on the core's face, the screen, the back hall, the stair + mezzanine, the wings
func _hall() -> void:
	var sh := _chunk("hall", HALL_SHELL_M)
	var ins := _chunk("hall_in", HALL_IN_M)
	var y := LOBBY_Y; var hl := LOT * 0.5; var W := BH - 0.3        # W: the inner face of the base's walls
	var top := y + MEZZ_Y
	# FLOOR (round the core, which keeps its own slab + pit) + ROOF (round the tower, CORE_GAP off it)
	for r in _ring_rects(BH, hl + 0.25):             # (the core's slab runs 0.25 past its walls)
		_box("hall_floor", Vector3(r.get_center().x, y - 0.11, r.get_center().y), Vector3(r.size.x, 0.22, r.size.y), "marble", sh, true)
	for r in _ring_rects(BH, hl + CORE_GAP):
		_box("hall_roof", Vector3(r.get_center().x, HALL_H - ROOF_T * 0.5, r.get_center().y), Vector3(r.size.x, ROOF_T, r.size.y), "stone", sh, true)
	# (aurfix-1114, Zeke in VR 11-14 22:30 "a literal hole that goes all the way around" — he fell through the roof) the skylight
	# slot round the tower is CLOSED: a solid cover from the tower's face to the roof's edge (collider only, so it never
	# overlaps the tower's decor fins / corner columns / spine — AB4), and a glass lid over the part past the fins' tips
	for r in _ring_rects(hl + CORE_GAP, hl + 0.01):
		_solid(Vector3(r.get_center().x, HALL_H - ROOF_T * 0.5, r.get_center().y), Vector3(r.size.x, ROOF_T, r.size.y))
	for r in _ring_rects(hl + CORE_GAP - 0.002, hl + 0.57):
		_box("hall_roof_glass", Vector3(r.get_center().x, HALL_H - 0.03, r.get_center().y), Vector3(r.size.x, 0.06, r.size.y), "glass", sh)
	roof_slot_closed = true
	if PITCHED_ROOF: _pitched_roof(sh)
	# (d7c-aur-1115, "looking up must show a REAL ceiling — never an invisible ceiling") between the tower's fins the slot was a
	# collider only (aurfix's cover): from the floor you looked up past the fins at the sky. Now the ceiling's stone runs on to
	# the tower's face, flush with the slab (the fins + corner columns pass through it, like flashing): one custom piece per
	# side so the box-overlap lists don't see a deliberate fin crossing
	if PITCHED_ROOF:
		for r in _ring_rects(hl + 0.57, hl + 0.002):
			var bm := BoxMesh.new(); bm.size = Vector3(r.size.x, ROOF_T, r.size.y)
			_piece(bm, Vector3(r.get_center().x, HALL_H - ROOF_T * 0.5, r.get_center().y), "stone", sh)
	# WALLS: west / east / back stone (a cyan strip at the mezzanine's line, pink at the cornice outside); the street face glass
	for sx in [-1.0, 1.0]:
		_box("hall_wall", Vector3(sx * (BH - 0.15), (y + HALL_H - ROOF_T) * 0.5, 0), Vector3(0.3, HALL_H - ROOF_T - y, BASE_W), "stone", sh, true)
		_box("", Vector3(sx * (BH + 0.03), HALL_H - 1.2, 0), Vector3(0.06, 0.12, BASE_W - 0.2), "pink", sh)
	_box("hall_wall", Vector3(0, (y + HALL_H - ROOF_T) * 0.5, -BH + 0.15), Vector3(BASE_W - 0.6, HALL_H - ROOF_T - y, 0.3), "stone", sh, true)
	_box("", Vector3(0, HALL_H - 1.2, -BH - 0.03), Vector3(BASE_W - 0.2, 0.12, 0.06), "pink", sh)
	var dh := DOOR_W * 0.5
	# the street face: glass under + over a STONE SIGN BAND (SIGN_BAND y) across the whole face — the name + the decks board sit on
	# stone, not on glass (their backing boards read as a dark slab from inside, and the mullions crossed the words)
	var gt := HALL_H - ROOF_T
	if REAL_WALLS: _street_walls(sh, dh, gt)
	else:
		for sx in [-1.0, 1.0]:
			var xa: float = dh * sx; var xb: float = (BH - 0.3) * sx
			for gy in [[y, SIGN_BAND.x], [SIGN_BAND.y, gt]]:
				_box("hall_glass", Vector3((xa + xb) * 0.5, (gy[0] + gy[1]) * 0.5, BH - 0.05), Vector3(absf(xb - xa), gy[1] - gy[0], 0.1), "glass", sh, true)
			for k in range(1, 8):                     # mullions every ~4.6 m (proud of the glass outside), not over the band
				for gy in [[0.0, SIGN_BAND.x], [SIGN_BAND.y, gt]]:
					_box("", Vector3(xa + (xb - xa) * k / 7.4, (gy[0] + gy[1]) * 0.5, BH + 0.06), Vector3(0.14, gy[1] - gy[0], 0.12), "metal", sh)
	_box("hall_glass", Vector3(0, (VEST.y + 0.1 + SIGN_BAND.x) * 0.5, BH - 0.05), Vector3(DOOR_W, SIGN_BAND.x - VEST.y - 0.1, 0.1), "glass", sh, true)
	_box("hall_glass", Vector3(0, (SIGN_BAND.y + gt) * 0.5, BH - 0.05), Vector3(DOOR_W, gt - SIGN_BAND.y, 0.1), "glass", sh, true)
	_box("sign_band", Vector3(0, (SIGN_BAND.x + SIGN_BAND.y) * 0.5, BH - 0.15), Vector3(BASE_W - 0.6, SIGN_BAND.y - SIGN_BAND.x, 0.3), "stone", sh, true)
	_box("", Vector3(0, SIGN_BAND.x + 0.04, BH + 0.02), Vector3(BASE_W - 0.8, 0.08, 0.04), "cyan", sh)
	_box("", Vector3(0, SIGN_BAND.y - 0.04, BH + 0.02), Vector3(BASE_W - 0.8, 0.08, 0.04), "pink", sh)
	_box("", Vector3(0, VEST.y + 0.05, BH + 0.06), Vector3(DOOR_W + 0.3, 0.1, 0.12), "bronze", sh)
	_box("hall_canopy", Vector3(0, 4.6, BH + 2.4), Vector3(14.0, 0.25, 4.4), "metal", sh, true)
	_street_door()
	_box("", Vector3(0, 4.455, BH + 2.4), Vector3(13.6, 0.04, 4.0), "warm", sh)
	# the LOW VESTIBULE: glass sides, a dark soffit (compression), then the 24 m hall opens
	var vz0 := BH - 0.1 - VEST.z
	for sx in [-1.0, 1.0]:
		_box("vestibule", Vector3(sx * VEST.x * 0.5, (y + VEST.y) * 0.5, (vz0 + BH - 0.1) * 0.5), Vector3(0.1, VEST.y - y, VEST.z), "glass", sh, true)
	_box("vestibule", Vector3(0, VEST.y + 0.15, (vz0 + BH - 0.1) * 0.5), Vector3(VEST.x + 0.1, 0.3, VEST.z), "dark", sh, true)
	_box("", Vector3(0, VEST.y - 0.03, (vz0 + BH - 0.1) * 0.5), Vector3(VEST.x - 1.0, 0.04, 0.3), "warm", ins)
	# THE BRAND PANEL on the core's street face, high over the lobby door (research §2.2 #5: the gold name behind reception, 6–10 m+
	# up, seen straight on from the street door): proud of the tower's fins (0.55) + its corner columns, the gold name on it
	var pz := hl + 0.62
	if not ONE_BUILDING: _brand_panel(sh, pz)
	# THE SCREEN: full-height glass from the core's back corners to the side walls (under the mezzanine: to its slab) — the public
	# hall in front, the back hall (demo theatre, the stair) behind; only through the lobby's gates. Clear of the tower's corner
	# column (0.35) above the core's 12 m walls.
	for sx in [-1.0, 1.0]:
		var m0 := W - MEZZ_D
		_box("hall_screen", Vector3(sx * (hl + m0) * 0.5, (y + LOBBY_H - 0.1) * 0.5, SCREEN_Z), Vector3(m0 - hl, LOBBY_H - 0.1 - y, 0.1), "glass", sh, true)
		_box("hall_screen", Vector3(sx * (hl + 0.45 + m0) * 0.5, (LOBBY_H - 0.1 + HALL_H - ROOF_T) * 0.5, SCREEN_Z), Vector3(m0 - hl - 0.45, HALL_H - ROOF_T - LOBBY_H + 0.1, 0.1), "glass", sh, true)
		_box("hall_screen", Vector3(sx * (m0 + W) * 0.5, (y + top - MEZZ_T) * 0.5, SCREEN_Z), Vector3(W - m0, top - MEZZ_T - y, 0.1), "glass", sh, true)
		_box("", Vector3(sx * (hl + W) * 0.5, y + 0.02, SCREEN_Z + 0.13), Vector3(W - hl, 0.04, 0.1), "cyan", ins)    # (public side)
	_mezzanine(sh, ins, W, top)
	_stair(ins, top)
	_wings(ins, W)
	_warmth(ins, W, top)
	if CHANDELIERS: for cp in CHANDELIER_AT: _chandelier(cp)
	parts["hall"] = AABB(AT + Vector3(-BH, y, -BH), Vector3(BASE_W, HALL_H - y, BASE_W))
	parts["hall_door"] = AABB(AT + Vector3(-dh, y, BH - 0.3), Vector3(DOOR_W, VEST.y - 0.1, 0.6))

# ---------------------------------------------------------------- (d7c-aur-1115) REAL WALLS + THE SLIDING DOOR
## Zeke VR 11-14 22:28: "fewer glass panes, ACTUAL WALLS" + "a BIG GRAND SLIDING DOOR that opens automatically when you walk
## up". The street face's side bays were 34 m of floor-to-roof glass each side: now STONE with one tall SLOT WINDOW per bay
## (7 bays a side, under + over the sign band) — glass stays only at the door, its transom, the vestibule and the screen. Each
## bay is ONE module (_wall_bay) repeated 28 times into the shell's stone + glass batches: no new draw.
static var REAL_WALLS := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const BAYS := 7                          ## per side of the door
const SLOT_W := 1.1                      ## a slot window's width
const SLOT_MARGIN := Vector2(0.9, 0.6)   ## (y) its sill over the zone's bottom, its head under the zone's top
var wall_windows: Array = []             ## (tests) [AABB tower-local] every slot window's glass
func _street_walls(sh: String, dh: float, gt: float) -> void:
	var y := LOBBY_Y; var z := BH - 0.15
	var vx := VEST.x * 0.5 + 0.05                # the vestibule's glass sides + soffit run to the face (z BH − 0.1): the bays start past them,
	for sx in [-1.0, 1.0]:                       # the strip between the door and the vestibule is a 0.1 m stone skin under the band (as the glass was)
		_box("hall_wall_front", Vector3(sx * (dh + vx) * 0.5, (y + SIGN_BAND.x) * 0.5, BH - 0.05), Vector3(vx - dh, SIGN_BAND.x - y, 0.1), "stone", sh, true)
		_box("hall_wall_front", Vector3(sx * (dh + vx) * 0.5, (SIGN_BAND.y + gt) * 0.5, z), Vector3(vx - dh, gt - SIGN_BAND.y, 0.3), "stone", sh, true)
		var xa: float = vx; var xb: float = BH - 0.3; var bw := (xb - xa) / BAYS
		for k in BAYS:
			var x0: float = xa + bw * k
			for zone in [Vector2(y, SIGN_BAND.x), Vector2(SIGN_BAND.y, gt)]:
				_wall_bay(sh, sx, x0, bw, zone, z)
func _wall_bay(sh: String, sx: float, x0: float, bw: float, zone: Vector2, z: float) -> void:
	var xc := x0 + bw * 0.5; var w0 := xc - SLOT_W * 0.5; var w1 := xc + SLOT_W * 0.5
	var s0 := zone.x + SLOT_MARGIN.x; var s1 := zone.y - SLOT_MARGIN.y
	var T := 0.3
	_box("hall_wall_front", Vector3(sx * (x0 + w0) * 0.5, (zone.x + zone.y) * 0.5, z), Vector3(w0 - x0, zone.y - zone.x, T), "stone", sh, true)       # pier (door side)
	_box("hall_wall_front", Vector3(sx * (w1 + x0 + bw) * 0.5, (zone.x + zone.y) * 0.5, z), Vector3(x0 + bw - w1, zone.y - zone.x, T), "stone", sh, true)  # pier (outer)
	_box("hall_wall_front", Vector3(sx * xc, (zone.x + s0) * 0.5, z), Vector3(SLOT_W, s0 - zone.x, T), "stone", sh, true)   # under the sill
	_box("hall_wall_front", Vector3(sx * xc, (s1 + zone.y) * 0.5, z), Vector3(SLOT_W, zone.y - s1, T), "stone", sh, true)   # over the head
	_box("hall_glass", Vector3(sx * xc, (s0 + s1) * 0.5, z + 0.1), Vector3(SLOT_W, s1 - s0, 0.1), "glass", sh, true)         # the slot (outer plane)
	_box("", Vector3(sx * xc, s0 - 0.03, BH + 0.04), Vector3(SLOT_W + 0.2, 0.06, 0.08), "bronze", sh)                           # a bronze sill outside
	wall_windows.append(AABB(Vector3(sx * xc - SLOT_W * 0.5, s0, z + 0.05), Vector3(SLOT_W, s1 - s0, 0.1)))

const DoorKit := preload("res://scripts/kit/entrance_door.gd")
const KitC := preload("res://scripts/city_kit.gd")
const STREET_DOOR_Z := 0.2               ## the door line this far OUT of the street face (the leaves slide in front of the stone)
var street_door: Node3D                  ## (tests) entrance_door.gd, "slide": two 3 m leaves, opened by proximity, per client
func _street_door() -> void:
	var dh := VEST.y - 0.1 - LOBBY_Y; var lw := DOOR_W * 0.5
	var fr := Color(0.14, 0.13, 0.12); var lc := Color(0.62, 0.78, 0.86)
	var leaf := [KitC.bx(Vector3(0, dh * 0.5, 0), Vector3(lw - 0.04, dh - 0.04, 0.06), lc),
		KitC.bx(Vector3(0, dh - 0.06, 0), Vector3(lw - 0.04, 0.1, 0.09), fr), KitC.bx(Vector3(0, 0.08, 0), Vector3(lw - 0.04, 0.14, 0.09), fr),
		KitC.bx(Vector3(lw * 0.5 - 0.06, dh * 0.5, 0), Vector3(0.06, dh - 0.04, 0.09), fr), KitC.bx(Vector3(-lw * 0.5 + 0.06, dh * 0.5, 0), Vector3(0.06, dh - 0.04, 0.09), fr),
		KitC.bx(Vector3(0, 1.1, 0.07), Vector3(0.05, 1.4, 0.04), Holo.HoloBoard.SPECIAL)]          # a tall gold pull
	street_door = DoorKit.new(); street_door.name = "HallStreetDoor"
	street_door.transform = Transform3D(Basis(), Vector3(0, LOBBY_Y, BH + STREET_DOOR_Z))
	street_door.setup("slide", DOOR_W, dh, "glass", leaf, [], 220.0)
	add_child(street_door)
	parts["street_door"] = AABB(AT + Vector3(-DOOR_W, LOBBY_Y, BH + STREET_DOOR_Z - 0.1), Vector3(2.0 * DOOR_W, dh, 0.2))

## (kept for IRIS_AUR_OLD_FRONT=1 A/B only) the old gold brand panel on the core's street face — with the core's front gone, the
## AURELION name read twice from the door (this panel + the TowerName / the lobby's brand wall): Zeke's "doubled sign"
func _brand_panel(sh: String, pz: float) -> void:
	_box("brand_panel", Vector3(0, 17.5, pz + 0.15), Vector3(18.0, 6.0, 0.3), "dark", sh)
	_box("", Vector3(0, 14.66, pz + 0.32), Vector3(17.6, 0.08, 0.04), "cyan", sh)
	_box("", Vector3(0, 20.34, pz + 0.32), Vector3(17.6, 0.08, 0.04), "pink", sh)
	var bn := _label(COMPANY_NAME, 330, Holo.HoloBoard.SPECIAL, 0.012); bn.name = "HallBrand"; bn.set_meta("fit_w", 16.0)
	bn.position = Vector3(0, 17.9, pz + 0.3 + LORE_GAP + TextBoard.DEPTH); bn.visibility_range_end = 140.0; bn.outline_size = 0; add_child(bn); _fit(bn)
	var bt := _label(COMPANY_TAG, 90, Color(1.0, 0.6, 0.9), 0.012); bt.name = "HallTag"; bt.set_meta("fit_w", 16.0)
	bt.position = Vector3(0, 15.6, pz + 0.3 + LORE_GAP + TextBoard.DEPTH); bt.visibility_range_end = 140.0; bt.outline_size = 0; add_child(bt); _fit(bt)
	parts["brand_panel"] = AABB(AT + Vector3(-9.0, 14.5, pz), Vector3(18.0, 6.0, 0.3))

## (aurdesk-1114, DK-28 — Zeke 11-14 "sprinkle warmer materials into the very-white hall": wood, stone, gold) research §2.4's
## palette (dark stone, brushed bronze/gold, warm light) + Bloomberg's timber + Salesforce Chicago's oak desk: a WALNUT
## WAINSCOT with a gold reveal along the hall's side + back walls, a walnut SOFFIT under the mezzanine (the U you walk under),
## BRONZE RING inlays round SONIC-1's monument (the ring motif, §2.4), and walnut floor fields under the client lounge + the café.
## Every piece rides a batch the furnishing already has (hall_in wood / bronze / gold): no new draw. The stone itself is a warm
## limestone now (was a cool near-white). Floor pieces are 8 mm
## proud of the slab (DK-116: never coplanar), the wall pieces 3 mm off the stone, nothing touches a column, the screen or a seat.
const WAINSCOT_H := 3.2                 ## the walnut panels' top over the floor (the wayfinding words at 5 m stay on stone)
const INLAY_T := 0.008                  ## the floor inlays' thickness (their top this far over the slab)
const RING_INLAYS := [3.3, 4.5]         ## the bronze rings' radii round the monument (its plinth 2.05; the desk's front at 5.55)
var warm_parts: Array = []              ## (tests) [[name, AABB tower-local]] — every warm piece
func _warmth(ins: String, W: float, top: float) -> void:
	var y := LOBBY_Y
	var wp := func(nm: String, c: Vector3, sz: Vector3, mat: String) -> void:
		_box("", c, sz, mat, ins); warm_parts.append([nm, AABB(c - sz * 0.5, sz)])
	# the wainscot: walnut panels (2.9 m wide, a 0.1 m stone reveal between) 3 mm off the wall, a gold line on top; the side walls
	# break at the screen's glass, the back wall runs behind the back hall
	var pt := 0.04; var wx := W - 0.003 - pt * 0.5
	for sx in [-1.0, 1.0]:
		for seg in [[-W + 0.05, SCREEN_Z - 0.1], [SCREEN_Z + 0.25, BH - 0.4]]:      # (past the screen line's cyan floor strip too)
			var z0: float = seg[0]; var z1: float = seg[1]; var n := maxi(1, int(round((z1 - z0) / 3.0))); var pw := (z1 - z0) / n
			for k in n:
				wp.call("wainscot", Vector3(sx * wx, y + WAINSCOT_H * 0.5, z0 + pw * (k + 0.5)), Vector3(pt, WAINSCOT_H, pw - 0.1), "wood")
			wp.call("wainscot_gold", Vector3(sx * (W - 0.003 - 0.025), y + WAINSCOT_H + 0.025, (z0 + z1) * 0.5), Vector3(0.05, 0.05, z1 - z0), "gold")
	var bz := -W + 0.003 + pt * 0.5
	var n2 := int(round((2.0 * W - 0.1) / 3.0)); var pw2 := (2.0 * W - 0.1) / n2
	for k in n2:
		wp.call("wainscot", Vector3(-W + 0.05 + pw2 * (k + 0.5), y + WAINSCOT_H * 0.5, bz), Vector3(pw2 - 0.1, WAINSCOT_H, pt), "wood")
	wp.call("wainscot_gold", Vector3(0, y + WAINSCOT_H + 0.025, -W + 0.003 + 0.025), Vector3(2.0 * W - 0.1, 0.05, 0.05), "gold")
	# the mezzanine's SOFFIT: walnut boards 3 mm under the slab, inside the column line (the columns stand at its edge), split at
	# the screen's glass (it runs up to the slab)
	var m0 := W - MEZZ_D; var zf := BH - 8.0; var sy := top - MEZZ_T - 0.003 - 0.015
	var cx0 := m0 + 0.35 + 0.35                      # past the columns (0.6 m at m0 + 0.35)
	for sx in [-1.0, 1.0]:
		for seg in [[-W + 0.05, SCREEN_Z - 0.1], [SCREEN_Z + 0.1, zf - 0.05]]:
			var z0: float = seg[0]; var z1: float = seg[1]
			wp.call("soffit", Vector3(sx * (cx0 + W - 0.05) * 0.5, sy, (z0 + z1) * 0.5), Vector3(W - 0.05 - cx0, 0.03, z1 - z0), "wood")
	wp.call("soffit", Vector3(0, sy, (-W + 0.05 - m0 - 0.7) * 0.5), Vector3(2.0 * (cx0 - 0.05), 0.03, (W - 0.05) - (m0 + 0.7)), "wood")
	# the floor: bronze rings round the monument (flattened tori, their top INLAY_T over the slab)
	for r in RING_INLAYS:
		var rr: float = r
		_piece(_torus(rr - 0.05, rr + 0.05), Vector3(CENTER_AT.x, y + INLAY_T * 0.5, CENTER_AT.z), "bronze", ins, Basis.from_scale(Vector3(1.0, INLAY_T / 0.1, 1.0)))
		warm_parts.append(["ring_inlay", AABB(Vector3(CENTER_AT.x - rr - 0.05, y, CENTER_AT.z - rr - 0.05), Vector3(2.0 * rr + 0.1, INLAY_T, 2.0 * rr + 0.1))])
	# walnut floor fields (a parquet "rug", a bronze edge) where people STAND, never under furniture (a seat on an 8 mm inlay is
	# an overlap): the client lounge's middle between its two sofa groups (east), in front of the café bar's stools (west)
	for f in [Rect2(18.6, 18.0, 6.8, 6.0), Rect2(-30.6, 0.6, 4.0, 6.8)]:
		var fr: Rect2 = f
		wp.call("floor_wood", Vector3(fr.get_center().x, y + INLAY_T * 0.5, fr.get_center().y), Vector3(fr.size.x, INLAY_T, fr.size.y), "wood")
		for e in [[Vector2(fr.get_center().x, fr.position.y - 0.03), Vector2(fr.size.x + 0.12, 0.06)], [Vector2(fr.get_center().x, fr.end.y + 0.03), Vector2(fr.size.x + 0.12, 0.06)],
				[Vector2(fr.position.x - 0.03, fr.get_center().y), Vector2(0.06, fr.size.y)], [Vector2(fr.end.x + 0.03, fr.get_center().y), Vector2(0.06, fr.size.y)]]:
			var ec: Vector2 = e[0]; var es: Vector2 = e[1]
			wp.call("floor_bronze", Vector3(ec.x, y + INLAY_T * 0.5, ec.y), Vector3(es.x, INLAY_T, es.y), "bronze")

## a square ring: the rects (x/z) of the square ±outer minus the square ±inner
static func _ring_rects(outer: float, inner: float) -> Array:
	return [Rect2(-outer, -outer, outer * 2.0, outer - inner), Rect2(-outer, inner, outer * 2.0, outer - inner),
		Rect2(-outer, -inner, outer - inner, inner * 2.0), Rect2(inner, -inner, outer - inner, inner * 2.0)]

## the MEZZANINE (+8 m): a U along the west, back and east walls, columns under its edge, a glass rail with a cyan strip on the
## fascia (Zeke: keep the cyan + pink), open at the grand stair's head; the briefing tables + lounges on it
func _mezzanine(sh: String, ins: String, W: float, top: float) -> void:
	var m0 := W - MEZZ_D; var zf := BH - 8.0              # the side arms run forward to zf (over the wings, short of the front)
	mezz_rects = [Rect2(-W, -W, MEZZ_D, zf + W), Rect2(m0, -W, MEZZ_D, zf + W), Rect2(-m0, -W, 2.0 * m0, MEZZ_D)]
	for r in mezz_rects:
		var rr: Rect2 = r
		_box("mezzanine", Vector3(rr.get_center().x, top - MEZZ_T * 0.5, rr.get_center().y), Vector3(rr.size.x, MEZZ_T, rr.size.y), "stone", sh, true)
	# the rail (glass, solid) + a bronze cap; the fascia's cyan strip just under the edge
	var rails := []                  # [centre x/z, size x/z]
	for sx in [-1.0, 1.0]:
		rails.append([Vector2(sx * (m0 + 0.03), (zf - m0) * 0.5), Vector2(0.06, zf + m0)])          # the arm's inner edge
		rails.append([Vector2(sx * (m0 + 0.06 + W) * 0.5, zf - 0.03), Vector2(W - m0 - 0.06, 0.06)])  # the arm's front end
	for seg in [[-m0, STAIR_X.x - 0.06], [STAIR_X.y + 0.06, m0]]:                                    # the back: open at the stair head
		rails.append([Vector2((seg[0] + seg[1]) * 0.5, -m0 - 0.03), Vector2(seg[1] - seg[0], 0.06)])
	for rl in rails:
		var c2: Vector2 = rl[0]; var s2: Vector2 = rl[1]
		if REAL_RAILS: _railing_run(c2, s2, top, sh)
		else:
			_box("mezz_rail", Vector3(c2.x, top + RAIL_H * 0.5, c2.y), Vector3(s2.x, RAIL_H, s2.y), "glass", ins, true)
			_box("", Vector3(c2.x, top + RAIL_H + 0.03, c2.y), Vector3(s2.x, 0.06, s2.y), "bronze", ins)
	for sx in [-1.0, 1.0]:                        # (split at the screen line: the glass runs up past the fascia there)
		for seg in [[-m0 + 0.1, SCREEN_Z - 0.06], [SCREEN_Z + 0.06, zf - 0.1]]:
			_box("", Vector3(sx * (m0 - 0.02), top - 0.2, (seg[0] + seg[1]) * 0.5), Vector3(0.04, 0.08, seg[1] - seg[0]), "cyan", sh)
	for seg in [[-m0 + 0.1, STAIR_X.x - 0.06], [STAIR_X.y + 0.06, m0 - 0.1]]:                      # (not through the stair's top tread)
		_box("", Vector3((seg[0] + seg[1]) * 0.5, top - 0.2, -m0 + 0.02), Vector3(seg[1] - seg[0], 0.08, 0.04), "cyan", sh)
	# columns under the edge (stone, 0.6 m) every ~12 m — the screen line and the stair kept clear
	var cols := []
	for z in [-24.0, 0.0, 12.0, 24.0]:
		for sx in [-1.0, 1.0]: cols.append(Vector2(sx * (m0 + 0.35), z))
	for x in [-24.0, -12.0, 12.0, 24.0]: cols.append(Vector2(x, -m0 - 0.35))
	for sx in [-1.0, 1.0]: cols.append(Vector2(sx * (m0 + 0.35), -m0 - 0.35))
	for cc in cols:
		var c3: Vector2 = cc
		_box("mezz_col", Vector3(c3.x, (LOBBY_Y + top - MEZZ_T) * 0.5, c3.y), Vector3(0.6, top - MEZZ_T - LOBBY_Y, 0.6), "stone", sh, true)
	# the briefing floor (research §2.3): a table + chairs per client type, balcony lounges along the rail
	var briefs := [Vector3(-(m0 + W) * 0.5, 0, -14.0), Vector3(-(m0 + W) * 0.5, 0, 6.0),     # Stage & Shows · Light & Holography (west)
		Vector3((m0 + W) * 0.5, 0, -14.0), Vector3((m0 + W) * 0.5, 0, 6.0),                      # Sound & Acoustics · Defense (east)
		Vector3(-16.0, 0, -(m0 + W) * 0.5), Vector3(18.0, 0, -(m0 + W) * 0.5)]                    # back: two more briefing tables
	for bb in briefs:
		var b3: Vector3 = bb; var c := Vector3(b3.x, top, b3.z)
		var along_z: bool = absf(b3.x) > m0                                                      # the table runs along its strip
		var tl := Vector3(1.2, 0.05, 3.6) if along_z else Vector3(3.6, 0.05, 1.2)
		_box("mezz_table", c + Vector3(0, 0.725, 0), tl, "wood", ins, true)
		_box("", c + Vector3(0, 0.35, 0), Vector3(0.5, 0.7, 0.5), "bronze", ins)
		for k in 3:
			var o := (float(k) - 1.0) * 1.2
			for s in [-1.0, 1.0]:
				var pc := c + (Vector3(s * 1.05, 0, o) if along_z else Vector3(o, 0, s * 1.05))
				_box("mezz_chair", pc + Vector3(0, 0.23, 0), Vector3(0.5, 0.46, 0.5), "leather", ins, true)
	if CUBICLES: _cubicles(W, top)
	for lz in [-26.0, 18.0]:                      # balcony lounges by the rail (low sofas facing the hall)
		for sx in [-1.0, 1.0]:
			_box("mezz_seat", Vector3(sx * (m0 + 0.9), top + 0.22, lz), Vector3(0.9, 0.44, 2.6), "leather", ins, true)   # (a 1.2 m lane behind it)

# ---------------------------------------------------------------- (d7c-aur-1115) THE PITCHED ROOF
## Zeke VR 11-14 22:31 "how would rain fall off" + 11-15 ~10:4x "just ANGLE it": a HIP ROOF over the flat ceiling slab — four
## sloped planes from the eaves (the walls' top, HALL_H) up to the tower (ROOF_RISE higher, CORE_GAP off it), where a stone collar
## + the aurfix closure (a solid cover to the tower's face, a glass lid past the fins) close it: rain runs OUTWARD off every side,
## nothing to fall through. Inside you still look up at the real ceiling (the slab's stone underside). The planes are one custom
## piece in the shell's metal batch (a dark standing-seam steel roof: no new draw); each plane has its own convex collider.
static var PITCHED_ROOF := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const ROOF_RISE := 6.0                   ## m — eave (HALL_H) → the tower collar: atan(6 / 24.1) ≈ 14°
var roof_planes: Array = []              ## (tests) [[eave a, eave b, ridge b, ridge a]] tower-local, per side
func _pitched_roof(sh: String) -> void:
	var hl := LOT * 0.5; var ri := hl + CORE_GAP; var yo := HALL_H; var yi := HALL_H + ROOF_RISE
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		var n := (c - a).cross(b - a)                    # Godot: clockwise = front ⇒ this normal for (a, b, c)
		if n.y < 0.0: var t := b; b = c; c = t; n = -n
		n = n.normalized()
		for v in [a, b, c]: st.set_normal(n); st.add_vertex(v)
	# the corners EXACT (not a rotated copy: Basis-rotated corners differ in the last bits ⇒ a hairline crack along a hip)
	var eav := [Vector3(-BH, yo, BH), Vector3(BH, yo, BH), Vector3(BH, yo, -BH), Vector3(-BH, yo, -BH)]
	var rav := [Vector3(-ri, yi, ri), Vector3(ri, yi, ri), Vector3(ri, yi, -ri), Vector3(-ri, yi, -ri)]
	for k in 4:
		var ea: Vector3 = eav[k]; var eb: Vector3 = eav[(k + 1) % 4]
		var rb: Vector3 = rav[(k + 1) % 4]; var ra: Vector3 = rav[k]
		tri.call(ea, eb, rb); tri.call(ea, rb, ra)
		roof_planes.append([ea, eb, rb, ra])
		var cv := PackedVector3Array([ea, eb, rb, ra, ea - Vector3(0, 0.3, 0), eb - Vector3(0, 0.3, 0), rb - Vector3(0, 0.3, 0), ra - Vector3(0, 0.3, 0)])
		var cs := CollisionShape3D.new(); var cps := ConvexPolygonShape3D.new(); cps.points = cv; cs.shape = cps; _sb.add_child(cs)
	st.index()                 # ★ (as sweep()): append_from() into the BoxMesh batch DROPS a non-indexed mesh's triangles
	_piece(st.commit(), Vector3.ZERO, "metal", sh)
	# the collar's top: a stone ring from the fins' tips to the ridge line, the solid cover under it to the tower's face, the
	# aurfix glass lid between the fins (the same closure as at the slab, ROOF_RISE higher)
	for r in _ring_rects(ri, hl + 0.57):
		_box("hall_roof_collar", Vector3(r.get_center().x, yi - 0.15, r.get_center().y), Vector3(r.size.x, 0.3, r.size.y), "stone", sh, true)
	for r in _ring_rects(hl + 0.57, hl + 0.01):
		_solid(Vector3(r.get_center().x, yi - 0.15, r.get_center().y), Vector3(r.size.x, 0.3, r.size.y))
		var bm := BoxMesh.new(); bm.size = Vector3(r.size.x, 0.3, r.size.y)                  # (seen: stone, not a collider only)
		_piece(bm, Vector3(r.get_center().x, yi - 0.15, r.get_center().y), "stone", sh)
	# the eave: a bronze drip edge all round (where the rain leaves the roof)
	for k in 4:
		var bs := Basis(Vector3.UP, k * PI * 0.5)
		_box("", bs * Vector3(0, yo + 0.04, BH + 0.06), (Vector3(BASE_W + 0.24, 0.08, 0.12) if k % 2 == 0 else Vector3(0.12, 0.08, BASE_W)), "bronze", sh)
	parts["roof_pitched"] = AABB(AT + Vector3(-BH, yo, -BH), Vector3(BASE_W, ROOF_RISE, BASE_W))

# ---------------------------------------------------------------- (d7c-aur-1115) THE WALLED CLIENT LOUNGE
## Zeke VR 11-14: the back "client lounge / briefings" WALLED OFF as its own room. The east wing's lounge (two sofa groups, the
## walnut floor field) gets stone walls to the street face + the east wall, a REAL ceiling (stone slab, notched round the
## mezzanine's columns that stand in it, a cool white cove line — no warm light) and ONE door: a sliding auto door in its west
## wall facing the monument, the room's name over it. Walls + ceiling ride the shell's stone batch (seen from across the hall:
## drawn ≤ 600 m like the walls), no new draw.
static var LOUNGE_ROOM := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const LOUNGE := Rect2(16.5, 11.0, 0.0, 0.0)  ## x0, z0 (the far sides: the hall's east wall + the street face)
const LOUNGE_H := 4.5                      ## its ceiling's underside over the floor
const LOUNGE_DOOR := Vector2(19.75, 22.25)   ## (z) the door in the west wall
const LOUNGE_DOOR_H := 3.0
var lounge_room: Dictionary = {}           ## (tests) {rect: Rect2 x/z, y0, y1, door: Rect2 z/y, door_node}
func _lounge_room() -> void:
	var y := LOBBY_Y; var W := BH - 0.3
	var x0 := LOUNGE.position.x; var z0 := LOUNGE.position.y; var x1 := W - 0.06; var z1 := BH - 0.31
	var T := 0.2; var top := y + LOUNGE_H; var sh := "hall"
	# west wall (the door in it), north wall
	_box("lounge_wall", Vector3(x0, (y + top) * 0.5, (z0 + T * 0.5 + LOUNGE_DOOR.x) * 0.5), Vector3(T, LOUNGE_H, LOUNGE_DOOR.x - z0 - T * 0.5), "stone", sh, true)
	_box("lounge_wall", Vector3(x0, (y + top) * 0.5, (LOUNGE_DOOR.y + z1) * 0.5), Vector3(T, LOUNGE_H, z1 - LOUNGE_DOOR.y), "stone", sh, true)
	_box("lounge_wall", Vector3(x0, (y + LOUNGE_DOOR_H + top) * 0.5, (LOUNGE_DOOR.x + LOUNGE_DOOR.y) * 0.5), Vector3(T, top - y - LOUNGE_DOOR_H, LOUNGE_DOOR.y - LOUNGE_DOOR.x), "stone", sh, true)
	_box("lounge_wall", Vector3((x0 - T * 0.5 + x1) * 0.5, (y + top) * 0.5, z0), Vector3(x1 - x0 + T * 0.5, LOUNGE_H, T), "stone", sh, true)
	# the ceiling: notched round the mezzanine columns standing in the room
	var m0 := W - MEZZ_D; var cx := m0 + 0.35
	var xs := [[x0 + T * 0.5, cx - 0.3], [cx + 0.3, x1]]
	for xr in xs:
		_box("lounge_ceiling", Vector3((xr[0] + xr[1]) * 0.5, top + 0.1, (z0 + T * 0.5 + z1) * 0.5), Vector3(xr[1] - xr[0], 0.2, z1 - z0 - T * 0.5), "stone", sh, true)
	var zc := [z0 + T * 0.5]
	for cz in [12.0, 24.0]:
		zc.append(cz - 0.3); zc.append(cz + 0.3)
	zc.append(z1)
	for i in range(0, zc.size(), 2):
		_box("lounge_ceiling", Vector3(cx, top + 0.1, (zc[i] + zc[i + 1]) * 0.5), Vector3(0.6, 0.2, zc[i + 1] - zc[i]), "stone", sh, true)
	# a cool white cove line round the ceiling (the room reads lit; no warm light) + walnut panels on the inner walls' lower half
	_box("", Vector3((x0 + x1) * 0.5 + 0.05, top - 0.03, z0 + T * 0.5 + 0.08), Vector3(x1 - x0 - 0.3, 0.04, 0.06), "white", "hall_in")
	for seg in [[z0 + T * 0.5 + 0.05, LOUNGE_DOOR.x - 0.15], [LOUNGE_DOOR.y + 0.15, z1 - 0.05]]:
		_box("", Vector3(x0 + T * 0.5 + 0.023, y + 1.2, (seg[0] + seg[1]) * 0.5), Vector3(0.04, 2.2, seg[1] - seg[0]), "wood", "hall_in")
	# the door: entrance_door.gd slide, its outward side toward the hall (−X)
	var dw := LOUNGE_DOOR.y - LOUNGE_DOOR.x; var lw := dw * 0.5; var dh := LOUNGE_DOOR_H - 0.02
	var fr := Color(0.14, 0.13, 0.12); var lc := Color(0.62, 0.78, 0.86)
	var leaf := [KitC.bx(Vector3(0, dh * 0.5, 0), Vector3(lw - 0.04, dh - 0.04, 0.05), lc), KitC.bx(Vector3(0, dh - 0.05, 0), Vector3(lw - 0.04, 0.08, 0.07), fr),
		KitC.bx(Vector3(0, 0.07, 0), Vector3(lw - 0.04, 0.12, 0.07), fr), KitC.bx(Vector3(0, 1.05, 0.05), Vector3(0.04, 0.9, 0.03), Holo.HoloBoard.SPECIAL)]
	var dn := DoorKit.new(); dn.name = "LoungeDoor"
	dn.transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(x0 - T * 0.5 - 0.12, y, (LOUNGE_DOOR.x + LOUNGE_DOOR.y) * 0.5))
	dn.setup("slide", dw, dh, "glass", leaf, [], 120.0)
	add_child(dn)
	var lb := _label("CLIENT LOUNGE  ·  BRIEFINGS", 70, Holo.HoloBoard.SPECIAL, 0.012); lb.name = "LoungeName"
	lb.position = Vector3(x0 - T * 0.5 - LORE_GAP - TextBoard.DEPTH - 0.001, LOUNGE_DOOR_H + 0.75, (LOUNGE_DOOR.x + LOUNGE_DOOR.y) * 0.5)
	lb.rotation.y = -PI * 0.5; lb.visibility_range_end = 70.0; lb.outline_size = 0; lb.set_meta("fit_w", 7.0); add_child(lb); _fit(lb)
	lounge_room = {"rect": Rect2(x0, z0, x1 - x0, z1 - z0), "y0": y, "y1": top, "door": Rect2(LOUNGE_DOOR.x, y, dw, LOUNGE_DOOR_H), "door_node": dn}
	parts["lounge"] = AABB(AT + Vector3(x0, y, z0), Vector3(x1 - x0, LOUNGE_H, z1 - z0))

# ---------------------------------------------------------------- (d7c-aur-1115) MEZZANINE CUBICLES
## Zeke VR 11-14: "CUBICLE OFFICES on the mezzanine". ONE cubicle module (2.4 × 2.4 m: walnut partitions 1.3 m high on three
## sides with a bronze cap, a desk + pedestal, a monitor on a stand, a keyboard, a leather chair) built by _cubicle() and
## REPEATED along the wall side of both arms (between the briefing tables) and the back wall — the open side faces the hall.
## Every piece is axis-aligned (the module turns in quarter turns, its sizes swapped — so AB4's overlap check sees every one),
## merged into the furnishing's existing wood / bronze / dark / cyan / leather batches: no new draw.
static var CUBICLES := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const CUB := 2.4
var cubicles: Array = []                 ## (tests) [{c: Vector3 floor centre, face: Vector3, ab: AABB}] tower-local
func _cubicles(W: float, top: float) -> void:
	for sx in [-1.0, 1.0]:                           # the arms: along the outer wall, open toward the rail
		for z0 in [[-11.0, 5], [9.0, 2], [20.0, 3]]:
			for k in int(z0[1]):
				_cubicle(Vector3(sx * (W - CUB * 0.5 - 0.05), top, float(z0[0]) + CUB * (k + 0.5)), Vector3(-sx, 0, 0))
	for k in 21:                                     # the back: along the back wall, open toward the hall
		_cubicle(Vector3(-24.0 + CUB * k - CUB * 0.5 + 1.2, top, -W + CUB * 0.5 + 0.05), Vector3(0, 0, 1))
func _cubicle(c: Vector3, face: Vector3) -> void:
	var ch := "hall_in"
	var q := 0 if face.z > 0.5 else (2 if face.z < -0.5 else (1 if face.x > 0.5 else 3))     # quarter turns: +Z→face
	var put := func(lc: Vector3, ls: Vector3, mat: String, solid := false) -> void:
		var wc := lc; var ws := ls
		for i in q:                                      # one quarter turn about Y: (x, z) → (z, −x) maps +Z → +X
			wc = Vector3(wc.z, wc.y, -wc.x); ws = Vector3(ws.z, ws.y, ws.x)
		_box("cubicle", c + wc, ws, mat, ch, solid)
	var h := CUB * 0.5
	put.call(Vector3(0, 0.65, -h + 0.03), Vector3(CUB, 1.3, 0.06), "wood", true)                      # back partition
	put.call(Vector3(0, 1.32, -h + 0.03), Vector3(CUB, 0.04, 0.06), "bronze")
	for s in [-1.0, 1.0]:
		put.call(Vector3(s * (h - 0.03), 0.65, (-h + 0.06 + 0.6) * 0.5), Vector3(0.06, 1.3, 0.6 + h - 0.06), "wood", true)   # side partitions
		put.call(Vector3(s * (h - 0.03), 1.32, (-h + 0.06 + 0.6) * 0.5), Vector3(0.06, 0.04, 0.6 + h - 0.06), "bronze")
	put.call(Vector3(0, 0.74, -0.8), Vector3(2.2, 0.04, 0.6), "wood", true)                           # desk top
	put.call(Vector3(0.8, 0.36, -0.8), Vector3(0.4, 0.72, 0.55), "wood", true)                       # pedestal
	put.call(Vector3(0, 0.82, -1.04), Vector3(0.05, 0.12, 0.03), "dark")                             # monitor stand
	put.call(Vector3(0, 1.0, -1.0), Vector3(0.6, 0.36, 0.03), "dark")                                # monitor
	put.call(Vector3(0, 1.0, -0.98), Vector3(0.56, 0.32, 0.006), "cyan")                             # its screen
	put.call(Vector3(-0.1, 0.7675, -0.65), Vector3(0.45, 0.015, 0.15), "dark")                        # keyboard
	put.call(Vector3(0, 0.23, -0.15), Vector3(0.5, 0.46, 0.5), "leather", true)                       # chair
	put.call(Vector3(0, 0.735, 0.13), Vector3(0.5, 0.55, 0.06), "leather", true)
	cubicles.append({"c": c, "face": face, "ab": AABB(c + Vector3(-h, 0, -h), Vector3(CUB, 1.34, CUB))})

# ---------------------------------------------------------------- (d7c-aur-1115) CHANDELIERS
## Zeke VR 11-14 (City Hall + the texture pass): chandeliers that look REAL. Three tiered bronze rings on a rod from a ceiling
## rose, a ring of crystal drops on each (cool white glow — the 11-14 decision: warm MATERIALS, no warm LIGHT; no light node,
## nothing per frame). ONE module, four in the hall over open floor, in the furnishing's bronze + white batches (no new draw).
static var CHANDELIERS := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const CHANDELIER_AT := [Vector3(-18.0, 0, 6.0), Vector3(18.0, 0, 6.0), Vector3(-18.0, 0, 24.0), Vector3(18.0, 0, 24.0)]
const CHAND_TIERS := [[1.8, 17.6, 28], [1.25, 16.8, 20], [0.7, 16.0, 12]]   ## [radius, y, drops] (11-15 stills: the first cut read as dots)
var chandeliers: Array = []              ## (tests) [AABB tower-local]
func _chandelier(at: Vector3) -> void:
	var ch := "hall_in"; var ceil_y := HALL_H - ROOF_T
	_piece(_cyl(0.35, 0.25, 0.12), Vector3(at.x, ceil_y - 0.06, at.z), "bronze", ch)                 # the ceiling rose
	_box("chandelier", Vector3(at.x, (ceil_y - 0.12 + 15.9) * 0.5, at.z), Vector3(0.08, ceil_y - 0.12 - 15.9, 0.08), "bronze", ch)   # the rod
	for t in CHAND_TIERS:
		var r: float = t[0]; var ty: float = t[1]; var n: int = t[2]
		_piece(_torus(r - 0.07, r + 0.07), Vector3(at.x, ty, at.z), "bronze", ch)
		_piece(_torus(r - 0.03, r + 0.03), Vector3(at.x, ty - 0.1, at.z), "white", ch)          # a lit band under the ring
		for k in 3:                                      # spokes from the rod to the ring
			var a := TAU * k / 3.0 + 0.3
			_piece(_cyl(0.012, 0.012, r - 0.06), Vector3(at.x + cos(a) * r * 0.5, ty, at.z + sin(a) * r * 0.5), "bronze", ch, Basis(Vector3(-sin(a), 0, cos(a)), PI * 0.5))
		for k in n:                                      # the crystal drops hanging off the ring
			var a := TAU * k / n
			var dl := 0.32 if k % 2 == 0 else 0.22                 # long + short drops alternating
			_box("chandelier", Vector3(at.x + cos(a) * (r + 0.1), ty - 0.16 - dl * 0.5, at.z + sin(a) * (r + 0.1)), Vector3(0.06, dl, 0.06), "white", ch)
	_piece(_cyl(0.18, 0.05, 0.9), Vector3(at.x, 15.45, at.z), "white", ch)                         # the crystal finial under the rings
	chandeliers.append(AABB(Vector3(at.x - 2.0, 15.0, at.z - 2.0), Vector3(4.0, ceil_y - 15.0, 4.0)))

# ---------------------------------------------------------------- (d7c-aur-1115) REAL RAILINGS
## Zeke VR 11-14: "glass-slab stair RAILINGS → real railings (posts + a handrail)" + 22:49 "the GLASS RAILING did not save me".
## ONE module: square bronze posts ≤ RAIL_SPAN apart, a kick plate, three mid-rails and a handrail on top — every gap ≤ 0.2 m, so
## no body (capsule r ≥ 0.11) passes; each rail level is ONE long solid box per run (the posts are visual), so it stops a body
## exactly where it is drawn. The pieces split at the posts (nothing overlaps: AB4) and ride the shell's bronze trims batch
## (≤ HALL_TRIM_M — the far side of the hall keeps its rails; no new draw). The handrail is a real bar you can put a hand on.
static var REAL_RAILS := OS.get_environment("IRIS_AUR_OLD_FRONT") != "1"
const RAIL_SPAN := 1.5
const RAIL_LEVELS := [Vector2(0.11, 0.12), Vector2(0.35, 0.04), Vector2(0.59, 0.04), Vector2(0.83, 0.04)]   ## (centre over the floor, height)
const HALL_RAIL_CH := "hall"
var rail_runs: Array = []                ## (tests) [{a, b (tower-local floor-line ends), stair}]
func _railing_run(c2: Vector2, s2: Vector2, base_y: float, ch: String) -> void:
	var along_x: bool = s2.x >= s2.y
	var L: float = s2.x if along_x else s2.y; var T: float = s2.y if along_x else s2.x
	var u := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var a := Vector3(c2.x, base_y, c2.y) - u * L * 0.5
	var n := maxi(1, int(ceil(L / RAIL_SPAN)))
	var pw := minf(T, 0.06)
	var posts: Array = []
	for i in n + 1: posts.append(lerpf(pw * 0.5, L - pw * 0.5, float(i) / n))
	var sz := func(l: float, h: float, t: float) -> Vector3: return Vector3(l, h, t) if along_x else Vector3(t, h, l)
	for pd in posts:
		_box("rail_post", a + u * pd + Vector3(0, (RAIL_H - 0.06) * 0.5, 0), sz.call(pw, RAIL_H - 0.06, pw), "bronze", ch)
	for i in n:                                          # the spans between posts (visual)
		var s0: float = posts[i] + pw * 0.5; var s1: float = posts[i + 1] - pw * 0.5
		if s1 - s0 < 0.01: continue
		for lv in RAIL_LEVELS:
			var lvv: Vector2 = lv
			_box("rail_bar", a + u * (s0 + s1) * 0.5 + Vector3(0, lvv.x, 0), sz.call(s1 - s0, lvv.y, T if lvv.y > 0.1 else 0.04), "bronze", ch)
	_box("rail_hand", a + u * L * 0.5 + Vector3(0, RAIL_H - 0.03, 0), sz.call(L, 0.06, T), "bronze", ch, true)   # the handrail, on the posts
	for lv in RAIL_LEVELS:                               # the colliders: one per level, the whole run
		var lvv: Vector2 = lv
		_solid(a + u * L * 0.5 + Vector3(0, lvv.x, 0), sz.call(L, lvv.y, T))
	rail_runs.append({"a": a, "b": a + u * L, "stair": false})

## THE GRAND STAIR behind the gates: 50 drawn treads (one batch) on ONE solid ramp collider through the treads' middles (26.6°,
## the rig's step-up + slope limit both take it), glass sides; from the back door's landing up to the mezzanine's back edge
func _stair(ins: String, top: float) -> void:
	var y := LOBBY_Y; var rise := MEZZ_Y / STAIR_N; var w := STAIR_X.y - STAIR_X.x; var xc := (STAIR_X.x + STAIR_X.y) * 0.5
	for i in STAIR_N:
		var za := STAIR_Z0 - i * STAIR_RUN; var h := rise * (i + 1)
		_box("stair", Vector3(xc, y + h * 0.5, za - STAIR_RUN * 0.5), Vector3(w, h, STAIR_RUN), "marble", ins)
		_box("", Vector3(xc, y + h - 0.03, za + 0.01), Vector3(w - 0.1, 0.04, 0.02), "gold", ins)         # a nosing line on the riser
	var run := STAIR_N * STAIR_RUN
	# the ramp: its top line from the floor half a tread before the first riser (d0) to the mezzanine's top AT its edge (d1 = run:
	# no lip, no gap) — within 8 cm of every tread's middle
	var d0 := -STAIR_RUN * 0.5; var d1 := run; var slope := MEZZ_Y / (d1 - d0); var ang := atan(slope)
	var L := (d1 - d0) / cos(ang); var T := 0.3
	var mid_d := (d0 + d1) * 0.5; var mid_y := y + (mid_d - d0) * slope
	var nrm := Vector3(0, cos(ang), sin(ang))          # the ramp's up-normal (it climbs toward −z)
	var b := Basis(Vector3.RIGHT, ang)
	_solid(Vector3(xc, mid_y, STAIR_Z0 - mid_d) - nrm * T * 0.5, Vector3(w, T, L), b)
	stair_ramp = {"z0": STAIR_Z0 - d0, "z1": STAIR_Z0 - d1, "y0": y, "y1": top, "x0": STAIR_X.x, "x1": STAIR_X.y}
	for sx in [STAIR_X.x - 0.06, STAIR_X.y + 0.06]:    # the sides: 1.0 m over the ramp line, solid
		if not REAL_RAILS:
			_box("stair_rail", Vector3(sx, mid_y + 0.55, STAIR_Z0 - mid_d), Vector3(0.06, 1.0, L), "glass", ins, true, b); continue
		# (d7c-aur-1115) a REAL stair rail: vertical posts on the ramp line, the rails + handrail parallel to the slope
		var n := int(ceil(L / RAIL_SPAN))
		for i in n + 1:
			var dd: float = lerpf(d0 + 0.05, d1 - 0.05, float(i) / n); var ry: float = y + (dd - d0) * slope
			_box("stair_post", Vector3(sx, ry + (RAIL_H - 0.06) * 0.5, STAIR_Z0 - dd), Vector3(0.06, RAIL_H - 0.06, 0.06), "bronze", HALL_RAIL_CH)
		for lv in RAIL_LEVELS:
			var lvv: Vector2 = lv
			_box("stair_rail", Vector3(sx, mid_y + lvv.x, STAIR_Z0 - mid_d), Vector3(0.06 if lvv.y < 0.1 else 0.04, lvv.y, L), "bronze", HALL_RAIL_CH, true, b)
		_box("stair_rail", Vector3(sx, mid_y + RAIL_H - 0.03, STAIR_Z0 - mid_d), Vector3(0.08, 0.06, L), "bronze", HALL_RAIL_CH, true, b)
		rail_runs.append({"a": Vector3(sx, y, STAIR_Z0 - d0), "b": Vector3(sx, top, STAIR_Z0 - d1), "stair": true})
	parts["stair"] = AABB(AT + Vector3(STAIR_X.x - 0.1, y, STAIR_Z0 - run), Vector3(w + 0.2, MEZZ_Y + 1.1, run + 0.2))

## the WINGS (public, in front of the screen): west = the Sky Deck queue (benches) + a café bar; east = the client lounge
## (research §2.2 #11–13) + a coffee bar; the BACK HALL = the demo theatre's stage + seats; planters at the hall's corners
func _wings(ins: String, W: float) -> void:
	var y := LOBBY_Y
	# west: café bar along the wall (wood body, marble top, 4 stools) + three queue benches toward the Sky Deck sign
	for side in [[-1.0, "cafe"], [1.0, "coffee"]]:
		var sx: float = side[0]; var bx := sx * (W - 5.0)
		_box("bar", Vector3(bx, y + 0.53, 4.0), Vector3(0.8, 1.06, 7.0), "wood", ins, true)
		_box("", Vector3(bx, y + 1.08, 4.0), Vector3(1.0, 0.04, 7.2), "marble", ins)
		_box("", Vector3(bx - sx * 0.41, y + 0.95, 4.0), Vector3(0.02, 0.05, 6.8), "cyan" if sx < 0 else "pink", ins)
		for k in 4: _box("stool", Vector3(bx - sx * 1.0, y + 0.38, 1.6 + k * 1.6), Vector3(0.45, 0.76, 0.45), "leather", ins, true)
	for k in 3:                                   # west: the Sky Deck queue's benches (toward the stair-free west wall)
		_box("bench", Vector3(-24.0, y + 0.23, 16.0 + k * 4.0), Vector3(6.0, 0.46, 0.6), "wood", ins, true)
	for g in [Vector3(22.0, 0, 16.0), Vector3(22.0, 0, 26.0)]:   # east: the client lounge (two sofa groups + a stone table)
		for s in [-1.0, 1.0]:
			_box("seat", g + Vector3(s * 1.6, 0.22 + y, 0), Vector3(0.9, 0.44, 2.6), "leather", ins, true)
			_box("", g + Vector3(s * 2.15, 0.47 + y, 0), Vector3(0.2, 0.94, 2.6), "leather", ins)       # the back, behind the seat
		_box("seat", g + Vector3(0, 0.2 + y, 0), Vector3(1.2, 0.4, 1.4), "marble", ins, true)
	# the back hall: the DEMO THEATRE — a stage (dark, solid), speaker stacks, two rows of seats facing it
	_box("demo_stage", Vector3(-14.0, y + 0.4, -23.0), Vector3(16.0, 0.8, 8.0), "dark", ins, true)
	_box("", Vector3(-14.0, y + 0.76, -18.98), Vector3(16.0, 0.04, 0.04), "pink", ins)
	for sx in [-23.0, -5.0]:
		_box("demo_speaker", Vector3(sx, y + 1.6, -23.0), Vector3(1.2, 3.2, 1.2), "dark", ins, true)
	for row in [-16.0, -14.4]:
		_box("demo_seats", Vector3(-14.0, y + 0.23, row), Vector3(12.0, 0.46, 0.6), "leather", ins, true)
	for p in [Vector3(-W + 1.5, 0, BH - 2.5), Vector3(W - 1.5, 0, BH - 2.5), Vector3(-15.5, 0, 14.5), Vector3(15.5, 0, 14.5)]:
		_box("planter", p + Vector3(0, 0.45 + y, 0), Vector3(1.2, 0.9, 1.2), "stone", ins, true)
	# SKY DECK / DEFENSE wayfinding words over the wings (gold = Aurelion, research §2.4), on the side walls
	if LOUNGE_ROOM: _lounge_room()
	for wd in ([[-1.0, "SKY DECK  ·  855 m"]] if LOUNGE_ROOM else [[-1.0, "SKY DECK  ·  855 m"], [1.0, "CLIENT LOUNGE  ·  BRIEFINGS"]]):
		var lb := _label(String(wd[1]), 70, Holo.HoloBoard.SPECIAL, 0.012)
		lb.position = Vector3(float(wd[0]) * (W - LORE_GAP - TextBoard.DEPTH - 0.001), 5.0, 14.0); lb.rotation.y = -PI * 0.5 * float(wd[0])
		lb.visibility_range_end = 70.0; lb.outline_size = 0; add_child(lb)

# ---------------------------------------------------------------- (integ5-1108) THE GLASS DISPLAY CASE (Zeke's lobby rule)
## The glass case is back where main had it, and holds EXACTLY two things: SONIC-1 (Zeke's model, sonic-1108; Meshy,
## CC BY 4.0 — props/sonic_cannon/ASSETS.md) and the PROTOTYPE LASER PISTOL (Zeke's Meshy laser, props/laser_gun),
## labelled "AURELION LASER — FIRST PROTOTYPE". RULE: what's in the case is NOT on the divisions wall and vice versa
## (DEFENSE keeps the lobby branch's own showpiece). The exhibits are display only (no collider, not grabbable), drawn ≤ 25 m.
## (smallfix-1109 DK-50, Zeke 11-08 21:23–21:24 "the glass is a solid object … TEMPERED, anti-theft: nobody can break it") the
## GLASS is solid: its own StaticBody3D (CASE_GLASS_BODY) on the world layer — hands, props and players stop at it — with
## surface "tempered_glass" (the feel/sound) and NO pane_owner (breaks.gd pane_hit only judges bodies that carry one ⇒ it can
## never break). (21:25:27 "no bare floating text") the case's words moved onto a HOLOGRAM KIOSK beside it: holo_content.json
## kiosk "aurelion_case" (content "aurelion_case": both exhibits on one page) — no Label3D on the case any more.
const CASE_GLASS_BODY := "DisplayCaseGlass"
const CASE_GLASS := Vector3(1.5, 0.8, 0.8)      ## the glass box over the plinth (centre CASE_AT + (0, 1.4, 0) above the floor)
const CASE_AT := Vector3(-9.0, 0.0, -2.6)      ## tower-local, on the lobby floor (y added at build)
const CASE_RANGE := 25.0
const CASE_ITEMS := {"SonicCannon": "res://props/sonic_cannon/sonic_cannon.glb", "PrototypeLaser": "res://props/laser_gun/laser_gun.glb"}
func _display_case(ch: String) -> void:
	var y := LOBBY_Y; var c := CASE_AT + Vector3(0, y, 0)
	_box("case", c + Vector3(0, 0.5, 0), Vector3(1.6, 1.0, 0.9), "dark", ch, true)
	_box("", c + Vector3(0, 1.4, 0), CASE_GLASS, "glass", ch)
	_box("", c + Vector3(0, 1.06, 0), Vector3(1.5, 0.02, 0.8), "white", ch)
	var gb := StaticBody3D.new(); gb.name = CASE_GLASS_BODY; gb.collision_layer = _sb.collision_layer; gb.collision_mask = 0
	gb.set_meta("surface", "tempered_glass"); gb.set_meta("unbreakable", true)
	var gcs := CollisionShape3D.new(); var gbs := BoxShape3D.new(); gbs.size = CASE_GLASS; gcs.shape = gbs; gcs.position = c + Vector3(0, 1.4, 0)
	gb.add_child(gcs); add_child(gb)
	# SONIC-1: 0.40 × 0.30 × 0.20 m (sonic-1110 pistol size), origin bottom-centre, barrel along X, the AURELION side to the label (+Z) — at the back
	# the laser: 0.42 m, muzzle −Z → turned along the case (muzzle east), lying in front of the cannon's base
	var xfs := {"SonicCannon": Transform3D(Basis(), c + Vector3(-0.15, 1.07, -0.12)),
		"PrototypeLaser": Transform3D(Basis(Vector3.UP, -PI * 0.5), c + Vector3(0.45, 1.07 + 0.133, 0.24))}
	for nm in CASE_ITEMS:
		var ps = load(CASE_ITEMS[nm]) if ResourceLoader.exists(CASE_ITEMS[nm]) else null
		if not (ps is PackedScene): push_warning("[tower] display case: no %s" % CASE_ITEMS[nm]); continue
		var nd: Node3D = (ps as PackedScene).instantiate()
		nd.name = nm; nd.transform = xfs[nm]; nd.set_meta("display_case", true)
		for mi in nd.find_children("*", "GeometryInstance3D", true, false):
			(mi as GeometryInstance3D).visibility_range_end = CASE_RANGE
			if nm == "PrototypeLaser": (mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # < 0.5 m: no sun shadow (aurspacefix's rule)
		add_child(nd)
	parts["display_case"] = AABB(AT + c + Vector3(-0.8, 0, -0.45), Vector3(1.6, 1.8, 0.9))

# ---------------------------------------------------------------- (lobby-1107) THE RECEPTION DESK + AURELION'S DIVISIONS
## any mesh into the merged batches (no extra draw: it rides the material × chunk mesh), centred at `c`
func _piece(m: Mesh, c: Vector3, mat: String, chunk: String, b := Basis.IDENTITY) -> void:
	var key := mat + "|" + chunk
	if not _geo.has(key): _geo[key] = []
	_geo[key].append([c, Vector3.ONE, b, m])

## a closed convex `profile` (u = across the path, + = the path's right-hand / OUTER side; v = up) swept along a smooth XZ
## `path`: smooth along the path, a hard edge at every profile corner (each profile edge its own strip), flat end caps.
## Front faces are clockwise (Godot) — every triangle is oriented to its own normal, so no hand-wound index can go wrong.
static func sweep(path: PackedVector2Array, profile: PackedVector2Array) -> ArrayMesh:
	var n := path.size(); var np := profile.size()
	var lat: Array = []; var tan: Array = []
	for i in n:
		var a: Vector2 = path[maxi(i - 1, 0)]; var b2: Vector2 = path[mini(i + 1, n - 1)]
		var t2 := (b2 - a).normalized()
		tan.append(Vector3(t2.x, 0, t2.y)); lat.append(Vector3(t2.y, 0, -t2.x))      # right of travel
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(p0: Vector3, p1: Vector3, p2: Vector3, nm: Vector3, ns := []) -> void:
		var ix := [0, 1, 2] if (p1 - p0).cross(p2 - p0).dot(nm) < 0.0 else [0, 2, 1]        # clockwise seen from the front
		var ps := [p0, p1, p2]
		for k in ix:
			st.set_normal(ns[k] if ns.size() == 3 else nm); st.set_uv(Vector2(ps[k].x + ps[k].z, ps[k].y)); st.add_vertex(ps[k])
	var at := func(i: int, q: Vector2) -> Vector3: return Vector3(path[i].x, 0, path[i].y) + (lat[i] as Vector3) * q.x + Vector3.UP * q.y
	var dist := 0.0
	for j in np:
		var q0: Vector2 = profile[j]; var q1: Vector2 = profile[(j + 1) % np]
		var e := q1 - q0; var en := Vector2(e.y, -e.x).normalized()      # the profile edge's outward normal (profile CCW in u,v)
		for i in n - 1:
			var n0: Vector3 = ((lat[i] as Vector3) * en.x + Vector3.UP * en.y).normalized()
			var n1: Vector3 = ((lat[i + 1] as Vector3) * en.x + Vector3.UP * en.y).normalized()
			var a0: Vector3 = at.call(i, q0); var a1: Vector3 = at.call(i, q1); var b0: Vector3 = at.call(i + 1, q0); var b1: Vector3 = at.call(i + 1, q1)
			var nm := (n0 + n1).normalized()
			tri.call(a0, b0, b1, nm, [n0, n1, n1]); tri.call(a0, b1, a1, nm, [n0, n1, n0])      # smooth along the path
	for end in [[0, -1.0], [n - 1, 1.0]]:                 # caps (the profile is convex: a fan)
		var i: int = end[0]; var nm: Vector3 = (tan[i] as Vector3) * float(end[1])
		for j in range(1, np - 1): tri.call(at.call(i, profile[0]), at.call(i, profile[j]), at.call(i, profile[j + 1]), nm)
	st.index()                 # ★ INDEXED: append_from() into a batch of (indexed) BoxMeshes drops a non-indexed mesh's triangles
	MeshTangents.gen(st, "stage_tower.sweep")
	return st.commit()

## a rounded U's centre line (XZ): the BASE at x = `xb` (|z| ≤ `half` − r), r-radius corners, ARMS out to x = `xa` at z = ±half
static func u_path(xb: float, xa: float, half: float, r: float, seg := 8) -> PackedVector2Array:
	var p := PackedVector2Array()
	var cxs := xb - r * signf(xb - xa)                         # the corners' centre x
	p.append(Vector2(xa, -half)); p.append(Vector2(cxs, -half))
	for k in range(1, seg): var a := -PI * 0.5 + PI * 0.5 * k / seg; p.append(Vector2(cxs + cos(a) * r, -(half - r) + sin(a) * r))
	p.append(Vector2(xb, -(half - r))); p.append(Vector2(xb, half - r))
	for k in range(1, seg): var a := PI * 0.5 * k / seg; p.append(Vector2(cxs + cos(a) * r, (half - r) + sin(a) * r))
	p.append(Vector2(cxs, half)); p.append(Vector2(xa, half))
	return p

## a chamfered rectangle profile u0…u1 × v0…v1 (counter-clockwise in u,v), chamfer `c` on the two TOP corners
static func box_profile(u0: float, u1: float, v0: float, v1: float, c := 0.0) -> PackedVector2Array:
	if c <= 0.0: return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])
	return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1 - c), Vector2(u1 - c, v1), Vector2(u0 + c, v1), Vector2(u0, v1 - c)])

const DESK_XB := -4.5          ## (lobby-1107, Zeke 11-06 22:31:25 "ONE U-shaped desk") the U's base (faces the entrance + gates)
const DESK_XA := -6.8          ## its arms run back toward the brand wall; the receptionist stands inside the U
const DESK_HALF := 2.4         ## the arms' centre lines at z = ±2.4
const DESK_R := 0.9            ## the rounded corners' radius (centre line)
const DESK_W := 0.7            ## the body's depth
const DESK_H := 1.04           ## the counter top's height
## ONE clean U-shaped desk: a swept, top-bevelled body on a dark recessed toe-kick (it floats), a dark glass counter top that
## overhangs the visitor side, Aurelion's gold accent strip all round the outside + a gold under-glow, an inner work shelf,
## and a hologram logo panel (the city's template, Aurelion's special gold) over the inside of the U. Colliders follow the path.
func _reception_desk(ch: String) -> void:
	if not _mats.has("gold"): _mats["gold"] = _glow(Holo.HoloBoard.SPECIAL, 2.6)
	var y := LOBBY_Y; var w := DESK_W * 0.5
	var X := desk_xf(); var B := X.basis
	var path := u_path(DESK_XB, DESK_XA, DESK_HALF, DESK_R)
	var o := X.origin + Vector3(0, y, 0)
	# (aurdesk-1114) the body is WALNUT now (Zeke 11-14 "warmer": the Salesforce-Chicago sculptural wood desk, research §1.2)
	_piece(sweep(path, box_profile(-w + 0.06, w - 0.06, 0.0, 0.1)), o, "dark", ch, B)                       # the toe-kick (recessed)
	_piece(sweep(path, box_profile(-w, w, 0.1, DESK_H - 0.04, 0.05)), o, DESK_BODY, ch, B)                    # the body, top edges bevelled
	_piece(sweep(path, box_profile(-w - 0.04, w + 0.1, DESK_H - 0.04, DESK_H + 0.02, 0.02)), o, "dark", ch, B)  # the counter top (overhangs out)
	_piece(sweep(path, box_profile(w, w + 0.012, 0.78, 0.84)), o, "gold", ch, B)                               # the gold accent strip (outside)
	_piece(sweep(path, box_profile(w - 0.07, w - 0.05, 0.02, 0.07)), o, "gold", ch, B)                         # the gold under-glow
	_piece(sweep(path, box_profile(-w - 0.3, -w, 0.74, 0.78)), o, "marble", ch, B)                             # the inner work shelf (stone on the walnut)
	var ab := AABB(Vector3(path[0].x, y, path[0].y), Vector3.ZERO)
	for i in path.size() - 1:
		var a := path[i]; var b2 := path[i + 1]; var d := b2 - a
		var mid := (a + b2) * 0.5; var sl := d.length()
		_solid(X * Vector3(mid.x, y + DESK_H * 0.5, mid.y), Vector3(sl + 0.03, DESK_H + 0.02, DESK_W + 0.1), B * Basis(Vector3.UP, -atan2(d.y, d.x)))
		for q in [a, b2]:
			for s2 in [-1.0, 1.0]: ab = ab.expand(Vector3(q.x, y, q.y) + Vector3(s2, 0, s2) * (w + 0.1))
	ab = ab.expand(ab.position + Vector3(0, DESK_H + 0.02, 0))
	parts["desk"] = _dkab(ab)
	# (lobby5b-1114, DK-28 — Zeke 11-13: "move the 'AURELION RECEPTION — WELCOME' sign off the receptionist's spot"; research
	# §2.5) the logo panel + its pedestal INSIDE the U are gone: the name is on the brand panel behind (gold), and a slim
	# "RECEPTION · WELCOME" hologram strip floats over the desk's FRONT edge (2.6 m, facing the street door, clear of heads)
	_holo(X * Vector3(DESK_XB + 0.1, y + RECEPTION_STRIP_Y, 0), Vector3(3.4, 0.46, 0.1), Holo.HoloBoard.SPECIAL, Holo.HoloBoard.slot("RECEPTION  ·  WELCOME", COMPANY_NAME), B * Basis(Vector3.UP, PI * 0.5))
	parts["desk_logo"] = _dkab(AABB(Vector3(DESK_XB + 0.05, y + RECEPTION_STRIP_Y - 0.23, -1.7), Vector3(0.1, 0.46, 3.4)))
	_desk_stations(ch)

## (aurdesk-1114, DK-28 — Zeke 11-14 "move the reception desk out into the big hall like the research says") the desk + its 3
## stations + the RECEPTION strip are BUILT in the desk's own frame (DESK_XB / DESK_XA / STATION_Z: the U's base on desk-local
## x = DESK_XB facing +x, the arms back to DESK_XA) and PLACED by desk_xf(): a quarter turn so the base faces the STREET DOOR (+Z)
## and the arms run back toward the core's brand panel, the base line at DESK_AT in the grand hall — between SONIC-1's monument
## (0, +25) and the core's lobby door (research §2.2 #4 / §1.2: reception near the entry, ACROSS the walking line, in sight of the
## door, the gates' door and the lounge). The visitor meets the desk's front, then walks round either end to the lobby door
## (a ≥ 3 m lane behind the arms' ends) → the gates. Receptionists stand inside the U facing the street.
const DESK_AT := Vector3(0.0, 0.0, 19.0)         ## tower-local: where the U's base line (desk-local x = DESK_XB) lands
const DESK_BODY := "wood"                        ## the desk body's material (was the white "stone")
static func desk_xf() -> Transform3D:
	var b := Basis(Vector3.UP, -PI * 0.5)        # desk-local +x (the base's outward face) → tower +Z (the street)
	return Transform3D(b, DESK_AT - b * Vector3(DESK_XB, 0.0, 0.0))
## a desk-local AABB → City-local (the parts / stations frame)
func _dkab(a: AABB) -> AABB:
	var w := desk_xf() * a
	return AABB(AT + w.position, w.size)
## (tests) a City-local AABB back into the desk's own frame (the guards written against DESK_XB / STATION_Z read this)
static func desk_local(a: AABB) -> AABB:
	return desk_xf().affine_inverse() * AABB(a.position - AT, a.size)

const RECEPTION_STRIP_Y := 2.6
# ---------------------------------------------------------------- (lobby5b-1114, DK-28) THE RECEPTION STATIONS (Zeke 11-13 13:14–13:21)
## THREE crystal computers UNDER the desk + a hologram MONITOR on top for each, one-to-one ("parent code"), along the FRONT of
## the U — LEFT, MIDDLE, RIGHT. Zeke's lore: the CORE is a CRYSTAL (size + material = its CPU+GPU power) set into a SHOEBOX-sized
## mechanical box (RAM, VRAM, Wi-Fi … + a visible FAN so it reads computer); seated ⇒ the crystal GLOWS softly + a GREEN light.
## MONITOR = a RECTANGULAR projector base (like the kiosk's round one) with a BLACK BAR the screen spawns from, a rectangular
## holo screen over it, a GLASS KEYBOARD under it. HARD LIGHT: the screen + keyboard are SOLID (box colliders; the hand stops).
## Built here as the LOOK + the colliders; the touch/swipe + the seat-the-crystal boot animation are the next step (docket).
const STATION_Z := [-1.35, 0.0, 1.35]            ## left, middle, right (seen from the door: +Z is the visitor's left)
const STATION_NAMES := ["LEFT", "MIDDLE", "RIGHT"]
const PC_BOX := Vector3(0.2, 0.13, 0.33)         ## the shoebox (x deep, y high, z long)
const CRYSTAL := Vector3(0.07, 0.09, 0.07)       ## fist-size, set into the box's top
const SCREEN := Vector2(0.62, 0.36)              ## the holo screen (w × h)
var stations: Array = []                         ## (tests) [{name, monitor: AABB, screen: AABB, keyboard: AABB, pc: AABB, crystal: AABB}]
func _desk_stations(ch: String) -> void:
	if not _mats.has("crystal"): _mats["crystal"] = _glow(Color(0.55, 0.85, 1.0), 2.2)
	if not _mats.has("green"): _mats["green"] = _glow(Color(0.2, 1.0, 0.35), 3.0)
	var y := LOBBY_Y; var top := y + DESK_H + 0.02
	var X := desk_xf(); var B := X.basis          # (aurdesk-1114) built desk-local, placed in the hall
	var xb := DESK_XB - 0.05                        # on the counter, toward the receptionist (the screens face −X: her)
	for i in STATION_Z.size():
		var z: float = STATION_Z[i]
		# the projector base: a flat rectangular slab + the BLACK BAR the screen spawns from (every monitor, Zeke 13:19:35)
		_box("", X * Vector3(xb, top + 0.02, z), Vector3(0.14, 0.04, 0.5), "metal", ch, true, B)
		_box("", X * Vector3(xb, top + 0.055, z), Vector3(0.05, 0.03, SCREEN.x), "dark", ch, false, B)
		_box("", X * Vector3(xb - 0.026, top + 0.055, z), Vector3(0.004, 0.012, SCREEN.x - 0.04), "cyan", ch, false, B)
		# the holo screen (the template, cyan-white), its hard-light collider
		var sc := Vector3(xb, top + 0.07 + 0.04 + SCREEN.y * 0.5, z)
		_holo(X * sc, Vector3(SCREEN.x, SCREEN.y, 0.02), Color(0.55, 0.9, 1.0), Holo.HoloBoard.slot("STATION %d" % (i + 1), COMPANY_NAME + "  ·  " + STATION_NAMES[i]), B * Basis(Vector3.UP, -PI * 0.5))
		_solid(X * sc, Vector3(0.03, SCREEN.y, SCREEN.x), B)
		# the glass keyboard, flat on the counter's inner half (toward her), solid hard light
		var kc := Vector3(DESK_XB - 0.25, top + 0.006, z)
		_box("", X * kc, Vector3(0.16, 0.012, 0.44), "glass", ch, false, B)
		_box("", X * (kc + Vector3(0, 0.007, 0)), Vector3(0.14, 0.002, 0.42), "cyan", ch, false, B)
		_solid(X * kc, Vector3(0.16, 0.012, 0.44), B)
		# the computer UNDER the desk, inside the U on the floor against the desk body: the shoebox, its fan, the crystal + light
		var pc := Vector3(DESK_XB - DESK_W * 0.5 - 0.06 - PC_BOX.x * 0.5, y + PC_BOX.y * 0.5 + 0.01, z)
		_box("", X * pc, PC_BOX, "metal", ch, true, B)
		_pc_fan(X * (pc + Vector3(-PC_BOX.x * 0.5, 0, 0.07)), B, ch)
		_key_legends(X * (kc + Vector3(0, 0.0105, 0)), B, ch)   # (zfight Z1 11-19) 2.5 mm OVER the cyan key slab (top +0.008); 0.0075 sat INSIDE it
		var cr := pc + Vector3(0, PC_BOX.y * 0.5 + CRYSTAL.y * 0.5 - 0.02, -0.06)
		_piece(_crystal_mesh(), X * cr, "crystal", ch, B)
		_box("", X * (pc + Vector3(-PC_BOX.x * 0.5 - 0.002, 0.04, -0.13)), Vector3(0.004, 0.012, 0.012), "green", ch, false, B)
		stations.append({"name": STATION_NAMES[i], "screen": _dkab(AABB(sc - Vector3(0.015, SCREEN.y * 0.5, SCREEN.x * 0.5), Vector3(0.03, SCREEN.y, SCREEN.x))),
			"keyboard": _dkab(AABB(kc - Vector3(0.08, 0.006, 0.22), Vector3(0.16, 0.012, 0.44))),
			"pc": _dkab(AABB(pc - PC_BOX * 0.5, PC_BOX)), "crystal": _dkab(AABB(cr - CRYSTAL * 0.5, CRYSTAL))})
	parts["stations"] = _dkab(AABB(Vector3(DESK_XB - 0.6, y, STATION_Z[0] - 0.4), Vector3(0.7, DESK_H + 0.6, STATION_Z[2] - STATION_Z[0] + 0.8)))

## a fist-size crystal: a hexagonal bipyramid-ish prism (a CylinderMesh, 6 sides, pointed by its radii)
static func _crystal_mesh() -> Mesh:
	var m := CylinderMesh.new(); m.top_radius = 0.012; m.bottom_radius = CRYSTAL.x * 0.5; m.height = CRYSTAL.y; m.radial_segments = 6; m.rings = 1
	return m

# ---------------------------------------------------------------- (lobby5b-1114, DK-28) THE CENTERPIECE's base + node
## (aurbase-1114) in the GRAND HALL on the street door → lobby door axis (research §2.2 #3: (0, +25)), its beam to the hall's
## 24 m ceiling — was (−1, 0, 0) in the 25 m lobby (the old sculpture's spot)
## (d7c-aur-1115, Zeke VR 11-14 "the FAN is a circle in a donut → real blades + a grille; the KEYBOARD needs key legends") the
## computer's fan: a frame ring, a hub, 7 pitched blades and a two-ring grille with a cross on the box's −X face; tiny custom
## pieces (BoxMesh / tori) in the desk's existing batches, so no new draw and nothing in the box-overlap lists
func _pc_fan(face: Vector3, B: Basis, ch: String) -> void:
	var out := B * Vector3(-1, 0, 0)                    # the face's outward normal
	var disc := B * Basis(Vector3.BACK, PI * 0.5)       # a Y-axis mesh (cylinder / torus) turned to the face's normal
	_piece(_torus(0.046, 0.052), face + out * 0.004, "metal", ch, disc)                     # the frame ring
	_piece(_cyl(0.013, 0.013, 0.008), face + out * 0.006, "dark", ch, disc)                 # the hub
	for k in 7:
		var a := TAU * k / 7.0
		var bm := BoxMesh.new(); bm.size = Vector3(0.002, 0.03, 0.013)
		_piece(bm, face + out * 0.006 + B * (Vector3(0, cos(a), sin(a)) * 0.029), "dark", ch, B * Basis(Vector3.RIGHT, a) * Basis(Vector3.UP, 0.55))
	for r in [0.022, 0.038]:                            # the grille, proud of the blades
		_piece(_torus(r - 0.0015, r + 0.0015), face + out * 0.012, "metal", ch, disc)
	for a in [0.0, PI * 0.5]:
		var gb := BoxMesh.new(); gb.size = Vector3(0.002, 0.1, 0.003)
		_piece(gb, face + out * 0.012, "metal", ch, B * Basis(Vector3.RIGHT, a))

const KEY_ROWS := "1 2 3 4 5 6 7 8 9 0\nQ W E R T Y U I O P\nA S D F G H J K L\nZ X C V B N M"
func _key_legends(at: Vector3, B: Basis, ch: String) -> void:
	var lb := Label3D.new(); TextBoard.mounted(lb, self)          # (re-mounted on the keyboard's drawn glass batch after _flush_geo)
	lb.name = "KeyLegends"; lb.text = KEY_ROWS; lb.set_meta("kb_chunk", ch)
	lb.font_size = 32; lb.pixel_size = 0.00095; lb.outline_size = 0; lb.modulate = Color(0.75, 0.97, 1.0)
	lb.shaded = false; lb.double_sided = false; lb.no_depth_test = false; lb.line_spacing = -4.0
	lb.visibility_range_end = 5.0; lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lb.transform = Transform3D(B * Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5), at)   # flat, read from her side
	add_child(lb); key_legends.append(lb)
var key_legends: Array = []              ## (tests)

const CENTER_AT := Vector3(0.0, 0.0, 25.0)
var centerpiece: Node3D
func _centerpiece(ch: String) -> void:
	var CP := preload("res://scripts/lobby_centerpiece.gd")
	var y := LOBBY_Y; var c := CENTER_AT + Vector3(0, y, 0)
	_piece(_cyl(CP.PLINTH_R, CP.PLINTH_R + 0.04, CP.PLINTH_H), c + Vector3(0, CP.PLINTH_H * 0.5, 0), "dark", ch)
	_piece(_torus(CP.BEAM_R - 0.04, CP.BEAM_R + 0.04), c + Vector3(0, CP.PLINTH_H + 0.005, 0), "gold", ch)      # the lens ring
	_piece(_cyl(CP.BEAM_R - 0.05, CP.BEAM_R - 0.05, 0.01), c + Vector3(0, CP.PLINTH_H + 0.004, 0), "warm", ch)
	var ceil_y := HALL_H - 0.6
	_piece(_torus(CP.BEAM_R * 1.25, CP.BEAM_R * 1.25 + 0.12), c + Vector3(0, ceil_y - y - 0.03, 0), "gold", ch)   # the ceiling emitter
	var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = CP.PLINTH_R; sh.height = CP.PLINTH_H
	cs.shape = sh; cs.position = c + Vector3(0, CP.PLINTH_H * 0.5, 0); _sb.add_child(cs)
	parts["art"] = AABB(AT + c - Vector3(CP.PLINTH_R, 0, CP.PLINTH_R), Vector3(CP.PLINTH_R * 2.0, CP.PLINTH_H + CP.GLASS_H, CP.PLINTH_R * 2.0))
	centerpiece = Node3D.new(); centerpiece.set_script(CP); centerpiece.set("ceiling_y", ceil_y - y); centerpiece.position = c
	add_child(centerpiece)

## one hologram-template instance into the lobby's shared MultiMesh (tower-local centre, size, tint, card)
func _holo(c: Vector3, size: Vector3, tint: Color, slot_i: int, b := Basis()) -> void:
	_lobby_holo_xf.append([Transform3D(b * Basis.from_scale(size), c), Holo.HoloBoard.color(tint, slot_i)])

## every lobby hologram (the desk's logo, the division titles, the holo showpieces) = ONE MultiMesh = one draw, Aurelion's
## special material, drawn ≤ 60 m (the lobby's inside), no shadows
func _lobby_holos() -> void:
	if _lobby_holo_xf.is_empty(): return
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = Holo.HoloBoard.unit_box(); mm.instance_count = _lobby_holo_xf.size()
	for i in _lobby_holo_xf.size():
		mm.set_instance_transform(i, _lobby_holo_xf[i][0]); mm.set_instance_color(i, _lobby_holo_xf[i][1])
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = Holo.HoloBoard.material(true); mi.name = "LobbyHolos"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = 60.0; mi.visibility_range_end_margin = 5.0
	mi.set_meta("holo_board", true); add_child(mi); lobby_holo = mi
	_lobby_holo_xf.clear()

## AURELION'S DIVISIONS (Zeke 11-06 22:31:10 "the lobby needs Aurelion DIVISIONS on display — a DEFENSE DIVISION (the SONIC
## one) + one, two, three other things"). Canon (22:13): Aurelion is ENTERTAINMENT first (theater, stage, shows); its weapons
## are a side line of its sound + visual tech. DATA, not code: res://data/aurelion_divisions.json (name, sub, colour, lore,
## showpiece = a built-in model or a res:// scene) — up to 4 alcoves along the back wall, west → east.
const DIVISIONS_PATH := "res://data/aurelion_divisions.json"
const DIV_X := [-9.6, -6.4, -3.2, 0.0]        ## the alcoves' centres (x) on the back wall
const DIV_W := 2.8
const LORE_GAP := 0.003                        ## (DK-116) the lore card floats this far proud of the plinth's front (gold line)
const SHOWPIECES := ["sonic_cannon", "mini_stage", "holo_prism", "speaker_stack", "none"]
static func load_divisions(path := DIVISIONS_PATH) -> Array:
	var out: Array = []
	var txt := FileAccess.get_file_as_string(path)
	var j = JSON.parse_string(txt) if txt != "" else null
	if not (j is Dictionary) or not (j.get("divisions") is Array): push_warning("[tower] %s: no divisions" % path); return out
	for v in j.divisions:
		if not (v is Dictionary) or str(v.get("name", "")) == "": continue
		var col: Array = v.get("color", [1.0, 0.78, 0.35]) if v.get("color") is Array else [1.0, 0.78, 0.35]
		if col.size() < 3: col = [1.0, 0.78, 0.35]
		out.append({"id": str(v.get("id", "div%d" % out.size())), "name": str(v.name), "sub": str(v.get("sub", "")), "lore": str(v.get("lore", "")),
			"color": Color(clampf(float(col[0]), 0, 1), clampf(float(col[1]), 0, 1), clampf(float(col[2]), 0, 1)), "showpiece": str(v.get("showpiece", "none"))})
		if out.size() >= DIV_X.size(): break
	return out

func _divisions(ch: String) -> void:
	divisions = load_divisions()
	var y := LOBBY_Y; var zw := -LOT * 0.5 + 0.3          # the back wall's inner face
	if not divisions.is_empty():                           # the gallery's banner over the alcoves (Aurelion gold)
		var x0: float = DIV_X[0] - DIV_W * 0.5; var x1: float = DIV_X[divisions.size() - 1] + DIV_W * 0.5
		var bx := (x0 + x1) * 0.5
		_box("", Vector3(bx, y + 6.3, zw + 0.04), Vector3(6.6, 2.3, 0.08), "dark", ch)                  # a dark backing: the gold reads on it
		_holo(Vector3(bx, y + 6.3, zw + 0.3), Vector3(5.6, 1.7, 0.2), Holo.HoloBoard.SPECIAL, Holo.HoloBoard.slot("DIVISIONS", COMPANY_NAME + "  ·  ENTERTAINMENT FIRST"))
		_box("", Vector3(bx, y + 5.12, zw + 0.12), Vector3(6.6, 0.05, 0.24), "gold", ch)
	for i in divisions.size():
		var dv: Dictionary = divisions[i]; var xc: float = DIV_X[i]; var col: Color = dv.color
		var gm := "div_%d" % i; _mats[gm] = _glow(col, 2.4)
		# the alcove: a dark back panel between two stone fins under a header, the division's colour up both inner edges
		_box("division_%d" % i, Vector3(xc, y + 2.3, zw + 0.06), Vector3(DIV_W, 4.6, 0.12), "dark", ch, true)
		for s2 in [-1.0, 1.0]:
			_box("division_%d" % i, Vector3(xc + s2 * (DIV_W * 0.5 + 0.08), y + 2.4, zw + 0.35), Vector3(0.16, 4.8, 0.7), "stone", ch, true)
			_box("", Vector3(xc + s2 * (DIV_W * 0.5 - 0.02), y + 2.3, zw + 0.3), Vector3(0.03, 4.4, 0.03), gm, ch)
		_box("", Vector3(xc, y + 4.85, zw + 0.35), Vector3(DIV_W + 0.32, 0.3, 0.7), "stone", ch)
		_box("", Vector3(xc, y + 4.68, zw + 0.5), Vector3(DIV_W, 0.03, 0.03), gm, ch)
		# the plinth: stone, a dark glass top, Aurelion's gold line, the division's colour as an under-glow
		var pz := zw + 0.75
		_box("division_%d" % i, Vector3(xc, y + 0.47, pz), Vector3(1.8, 0.86, 1.0), "stone", ch, true)
		_box("", Vector3(xc, y + 0.92, pz), Vector3(1.88, 0.05, 1.08), "dark", ch)
		_box("", Vector3(xc, y + 0.78, pz + 0.505), Vector3(1.8, 0.03, 0.012), "gold", ch)
		_box("", Vector3(xc, y + 0.02, pz), Vector3(1.7, 0.04, 0.9), gm, ch)
		# the hologram title (the template card: name + sub line), over the showpiece
		_holo(Vector3(xc, y + 3.45, zw + 0.45), Vector3(2.45, 0.95, 0.3), col, Holo.HoloBoard.slot(dv.name, dv.sub))
		# the lore line, on the plinth's face
		if dv.lore != "":
			var lb := _label(dv.lore, 26, Color(0.92, 0.94, 1.0), 0.0032); lb.outline_size = 0
			lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; lb.width = 1.62 / 0.0032
			# (flicker3-1113, DK-116 — Zeke 11-12 23:09 "that little HOLOGRAM SIGN is INSIDE of [the panel] … FLICKERING, almost
			# SEIZURE-ISH" / "a COUPLE MILLIMETERS AWAY … FLOATING ON it") the words stood 6 mm off the plinth face and their
			# TextBoard card sits TextBoard.DEPTH (6 mm) BEHIND the words ⇒ the card was exactly IN the face: z-fight. Now the
			# card floats LORE_GAP clear of the plinth's front-most part (the gold line's face, pz + 0.511): zfight Z1.
			lb.position = Vector3(xc, y + 0.48, pz + 0.511 + LORE_GAP + TextBoard.DEPTH); lb.visibility_range_end = 16.0; lb.visibility_range_end_margin = 2.0
			lb.name = "DivisionLore%d" % i; add_child(lb)
		_showpiece(str(dv.showpiece), Vector3(xc, y + 0.945, pz), gm, col, ch)
		parts["division_%d" % i] = (parts["division_%d" % i] as AABB).merge(AABB(AT + Vector3(xc - 0.75, y + 0.95, pz - 0.45), Vector3(1.5, 1.7, 0.9)))

## a showpiece on a plinth top at `b` (tower-local): a built-in model (cheap: primitives merged into the lobby's batches, the
## division's own glow `gm`) or a res:// scene (.tscn / .glb / .gltf, fitted into 1.4 × 1.6 × 0.8 m)
func _showpiece(kind: String, b: Vector3, gm: String, col: Color, ch: String) -> void:
	if kind.begins_with("res://"):
		var ps = load(kind) if ResourceLoader.exists(kind) else null
		if ps is PackedScene:
			var nd = (ps as PackedScene).instantiate()
			if nd is Node3D:
				var hold := Node3D.new(); hold.name = "Showpiece%d" % get_child_count(); hold.position = b; add_child(hold); hold.add_child(nd)   # (integ5-1108) unique name: SONIC-1 + any other model showpiece
				# (integ5-1108) a model showpiece (e.g. Zeke's SONIC-1, sonic-1108) keeps the lobby's short draw range: display only, 25 m
				for mi in nd.find_children("*", "MeshInstance3D", true, false):
					if (mi as MeshInstance3D).visibility_range_end <= 0.0: (mi as MeshInstance3D).visibility_range_end = 25.0
				var ab := _scene_aabb(nd)
				if ab.size.length() > 0.001:
					var k := minf(minf(1.4 / maxf(ab.size.x, 0.01), 1.6 / maxf(ab.size.y, 0.01)), 0.8 / maxf(ab.size.z, 0.01))
					nd.scale = Vector3.ONE * k; nd.position = -Vector3(ab.get_center().x, ab.position.y, ab.get_center().z) * k
				return
		push_warning("[tower] division showpiece %s: not a 3D scene — a plain hologram instead" % kind); kind = "holo_prism"
	match kind:
		"sonic_cannon":         # SONIC-1 "QUIET THUNDER": a pedestal, a yoke, the barrel with resonator rings, a flared horn
			_piece(_cyl(0.16, 0.2, 0.08), b + Vector3(0, 0.04, 0), "metal", ch)
			_piece(_cyl(0.05, 0.05, 0.5), b + Vector3(0, 0.33, 0), "metal", ch)
			_box("", b + Vector3(0, 0.62, 0), Vector3(0.36, 0.12, 0.2), "bronze", ch)
			var aim := Basis(Vector3.UP, -0.42) * Basis(Vector3.BACK, -PI * 0.5 + 0.1)      # side-on: the barrel along +X, a quarter toward the room, a little up
			var fw: Vector3 = aim * Vector3.UP
			var bc := b + Vector3(0, 0.78, 0) - fw * 0.12
			_box("", bc + Vector3(0, 0.14, 0), Vector3(0.34, 0.08, 0.12), "dark", ch, false, aim * Basis(Vector3.BACK, PI * 0.5))   # the resonance chamber on top
			_box("", bc + Vector3(0, 0.15, 0) + fw * 0.01, Vector3(0.3, 0.012, 0.13), gm, ch, false, aim * Basis(Vector3.BACK, PI * 0.5))
			_piece(_cyl(0.11, 0.11, 0.75), bc, "metal", ch, aim)
			_piece(_cyl(0.13, 0.13, 0.22), bc - fw * 0.3, "dark", ch, aim)                    # the power cell
			for k in 3: _piece(_torus(0.115, 0.15), bc + fw * (-0.05 + k * 0.14), gm, ch, aim)
			_piece(_cyl(0.3, 0.12, 0.3), bc + fw * 0.5, "bronze", ch, aim)                    # the horn, flaring out
			_piece(_cyl(0.27, 0.27, 0.01), bc + fw * 0.64, gm, ch, aim)                        # the emitter face
		"mini_stage":           # a little theater: a lit deck under a proscenium, curtains, a truss with three spots, a performer
			_box("", b + Vector3(0, 0.06, 0), Vector3(1.3, 0.12, 0.7), "dark", ch)
			_box("", b + Vector3(0, 0.15, 0.03), Vector3(1.16, 0.06, 0.56), "wood", ch)
			_box("", b + Vector3(0, 0.125, 0.315), Vector3(1.16, 0.012, 0.012), gm, ch)
			for s2 in [-1.0, 1.0]:
				_box("", b + Vector3(s2 * 0.6, 0.6, -0.2), Vector3(0.08, 0.9, 0.08), "bronze", ch)
				_box("", b + Vector3(s2 * 0.47, 0.6, -0.22), Vector3(0.2, 0.82, 0.03), "pink", ch)       # the curtains, drawn back
			_box("", b + Vector3(0, 1.08, -0.2), Vector3(1.3, 0.1, 0.1), "bronze", ch)
			_box("", b + Vector3(0, 0.6, -0.3), Vector3(1.1, 0.9, 0.02), "dark", ch)                    # the backdrop
			_box("", b + Vector3(0, 1.22, 0.05), Vector3(1.2, 0.04, 0.04), "metal", ch)                  # the truss
			for k in 3:
				var sx := -0.4 + k * 0.4
				_piece(_cyl(0.03, 0.05, 0.1), b + Vector3(sx, 1.15, 0.05), "metal", ch, Basis(Vector3.RIGHT, 0.5))
				_piece(_cyl(0.045, 0.045, 0.005), b + Vector3(sx, 1.105, 0.075), gm, ch, Basis(Vector3.RIGHT, 0.5))
			_piece(_capsule(0.045, 0.24), b + Vector3(0, 0.3, 0.05), "white", ch)                        # the performer, in the light
		"holo_prism":           # a projector puck + a turning volume of light (the template itself as the exhibit)
			_piece(_cyl(0.36, 0.4, 0.12), b + Vector3(0, 0.06, 0), "metal", ch)
			_piece(_torus(0.3, 0.34), b + Vector3(0, 0.125, 0), gm, ch)
			_piece(_cyl(0.06, 0.06, 0.02), b + Vector3(0, 0.13, 0), "white", ch)
			_holo(b + Vector3(0, 0.78, 0), Vector3(0.62, 0.62, 0.62), col, Holo.HoloBoard.slot(""), Basis(Vector3.UP, PI * 0.25) * Basis(Vector3.RIGHT, 0.6))
			var sp := SphereMesh.new(); sp.radius = 0.1; sp.height = 0.2; sp.radial_segments = 12; sp.rings = 6
			_piece(sp, b + Vector3(0, 0.78, 0), gm, ch)
		"speaker_stack":        # two line-array towers + a sub: driver cones ringed in the division's glow
			_box("", b + Vector3(0, 0.16, 0), Vector3(0.7, 0.32, 0.45), "dark", ch)
			_piece(_cyl(0.13, 0.13, 0.02), b + Vector3(0, 0.16, 0.23), "metal", ch, Basis(Vector3.RIGHT, PI * 0.5))
			for s2 in [-1.0, 1.0]:
				var tc := b + Vector3(s2 * 0.5, 0.75, 0)
				_box("", tc, Vector3(0.3, 1.5, 0.32), "dark", ch)
				for k in 4:
					var dc := tc + Vector3(0, -0.52 + k * 0.35, 0.165)
					_piece(_cyl(0.1, 0.1, 0.015), dc, "metal", ch, Basis(Vector3.RIGHT, PI * 0.5))
					_piece(_torus(0.1, 0.118), dc + Vector3(0, 0, 0.004), gm, ch, Basis(Vector3.RIGHT, PI * 0.5))
		_: pass

func _scene_aabb(nd: Node) -> AABB:
	var ab := AABB(); var first := true
	for v in nd.find_children("*", "VisualInstance3D", true, false) + ([nd] if nd is VisualInstance3D else []):
		var a: AABB = (v as Node3D).transform * (v as VisualInstance3D).get_aabb()
		ab = a if first else ab.merge(a); first = false
	return ab

static func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new(); m.top_radius = top; m.bottom_radius = bottom; m.height = h; m.radial_segments = 16; m.rings = 1; return m
static func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new(); m.inner_radius = inner; m.outer_radius = outer; m.rings = 20; m.ring_segments = 6; return m
static func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new(); m.radius = r; m.height = h; m.radial_segments = 8; m.rings = 2; return m

# ================================================================ THE ROOF (deck, balustrade, crown fins)
func _roof() -> void:
	var ch := _chunk("roof", 320.0)
	var R := ROOF_Y; var d := DECK
	var x0 := d.position.x; var x1 := d.end.x; var z0 := d.position.y; var z1 := d.end.y
	# the deck slab, split round the spine column (the car rises through it)
	_box("crown", Vector3((x0 + SHAFT_X.x) * 0.5, R - 1.25, (z0 + z1) * 0.5), Vector3(SHAFT_X.x - x0, 2.5, z1 - z0), "deck", ch, true)
	for sz in [-1.0, 1.0]:
		var za: float = SHAFT_Z if sz > 0 else z0; var zb: float = z1 if sz > 0 else -SHAFT_Z
		_box("crown", Vector3((SHAFT_X.x + x1) * 0.5, R - 1.25, (za + zb) * 0.5), Vector3(x1 - SHAFT_X.x, 2.5, zb - za), "deck", ch, true)
	_box("crown", Vector3((SHAFT_X.y + x1) * 0.5, R - 1.25, 0), Vector3(x1 - SHAFT_X.y, 2.5, 2.0 * SHAFT_Z), "deck", ch, true)
	# (DK-138, Zeke 11-13 13:28 "I can see straight through the tower" at the TOP stop) the deck stopped at the spine (x SHAFT_X.x =
	# 8.0) and the car's floor starts at x 8.30 — a 0.3 m strip under the open doors went straight down the shaft. The SILL runs
	# the deck on to PIT_X0 (8.28, the lobby slab's same edge: a 2 cm gap to the car floor, as in any lift) across the whole
	# column's width, so the car (x ≥ 8.30) still rises past it. Guard: hole_audit H4 (every stop's threshold, every 5 cm).
	_box("roof_sill", Vector3((SHAFT_X.x + PIT_X0) * 0.5, R - 1.25, 0), Vector3(PIT_X0 - SHAFT_X.x, 2.5, 2.0 * SHAFT_Z), "deck", ch, true)
	# the deck's glowing underside edge — (smallfix-1109 DK-56b, Zeke 11-08 21:29 "the PINK square under the elevator at the top: the
	# car went THROUGH it") cut round the car's column like the bands (_band_cut; decor: it never was solid, only drawn across it)
	_band_cut(Vector3(0, R - 2.55, 0), Vector3(28.4, 0.15, 28.4), "pink", ch, false)
	# the elevator's roof house: glass walls round the car's top stop, a lit cap
	# (smallfix-1109 DK-56c, Zeke 11-08 21:28 "the glass GLITCHES at a corner pillar") the side glass ran x SHAFT_X.x … y THROUGH the
	# metal door-side pillars (x SHAFT_X.x … +0.2, z to SHAFT_Z + 0.2) and shared their outer face (z ±2.4) + their x 8.0 face: two
	# coplanar faces = z-fighting. Every roof-house pane now stops GAP short of whatever it meets (pillar, east pane, deck, cap)
	const GAP := 0.004
	var gx0 := SHAFT_X.x + 0.2 + GAP; var gx1 := SHAFT_X.y - GAP
	for sz in [-1.0, 1.0]:
		_box("roof_house", Vector3((gx0 + gx1) * 0.5, R + 1.8, sz * (SHAFT_Z + 0.1)), Vector3(gx1 - gx0, 3.6 - 2.0 * GAP, 0.2 - 2.0 * GAP), "glass", ch, true)
	_box("roof_house", Vector3(SHAFT_X.y + 0.1, R + 1.8, 0), Vector3(0.2 - 2.0 * GAP, 3.6 - 2.0 * GAP, 2.0 * SHAFT_Z + 0.4 - 2.0 * GAP), "glass", ch, true)
	_box("roof_house", Vector3(SHAFT_X.x + 0.1, (2.6 + 3.6) * 0.5 + R, 0), Vector3(0.2, 1.0, 1.5), "metal", ch, true)
	for sz in [-1.0, 1.0]:
		_box("roof_house", Vector3(SHAFT_X.x + 0.1, R + 1.8, sz * (0.75 + (SHAFT_Z + 0.2 - 0.75) * 0.5)), Vector3(0.2, 3.6, SHAFT_Z + 0.2 - 0.75), "metal", ch, true)
	_box("roof_house", Vector3((SHAFT_X.x + SHAFT_X.y) * 0.5, R + 3.75, 0), Vector3(SHAFT_X.y - SHAFT_X.x + 0.4, 0.3, 2.0 * SHAFT_Z + 0.6), "metal", ch, true)
	_box("", Vector3((SHAFT_X.x + SHAFT_X.y) * 0.5, R + 3.93, 0), Vector3(SHAFT_X.y - SHAFT_X.x + 0.2, 0.06, 2.0 * SHAFT_Z + 0.4), "cyan", ch)
	# the balustrade: glass panels 1.25 m on a metal kerb, a lit handrail — all round, open only where a helipad arm meets it
	var gaps := []                                                                            # [axis 'x'|'z', edge, centre, half width]
	for p in HELIPADS:
		var pv: Vector3 = p
		if absf(pv.x) > absf(pv.z): gaps.append(["x", signf(pv.x), pv.z, 1.6])
		else: gaps.append(["z", signf(pv.z), pv.x, 1.6])
	for e in [["z", -1.0], ["z", 1.0], ["x", -1.0], ["x", 1.0]]:
		var along := []                                                                        # segments [a, b] along the edge
		var lo = (x0 if e[0] == "z" else z0); var hi := (x1 if e[0] == "z" else z1)
		var segs := [[lo, hi]]
		for g in gaps:
			if g[0] != e[0] or g[1] != e[1]: continue
			var nxt := []
			for s in segs:
				if g[2] - g[3] > s[0]: nxt.append([s[0], minf(s[1], g[2] - g[3])])
				if g[2] + g[3] < s[1]: nxt.append([maxf(s[0], g[2] + g[3]), s[1]])
			segs = nxt
		for s in segs:
			var m: float = (s[0] + s[1]) * 0.5; var L: float = s[1] - s[0]
			var c = Vector3(m, R, e[1] * (z1 - 0.15)) if e[0] == "z" else Vector3(e[1] * (x1 - 0.15), R, m)
			var sz3 = Vector3(L, 0, 0.3) if e[0] == "z" else Vector3(0.3, 0, L)
			_box("parapet", c + Vector3(0, PARAPET_H * 0.5, 0), sz3 + Vector3(0, PARAPET_H, 0), "glass", ch, true)
			_box("", c + Vector3(0, 0.1, 0), sz3 + Vector3(0, 0.2, 0) + (Vector3(0, 0, 0.05) if e[0] == "z" else Vector3(0.05, 0, 0)), "metal", ch)
			_box("", c + Vector3(0, PARAPET_H + 0.03, 0), sz3 * Vector3(1, 0, 1) + Vector3(0.02, 0.06, 0.02), "cyan", ch)
	# the crown: four 40 m blades rising off the deck corners, leaning out (the silhouette from the city)
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			var b = Basis(Vector3(cz, 0, -cx).normalized(), 0.12)
			_box("crown_fin", Vector3(cx * 13.2, R + 20.0, cz * 13.2), Vector3(0.9, 40.0, 0.9), "metal", ch, false, b)
			_box("", Vector3(cx * 13.75, R + 20.0, cz * 13.75), Vector3(0.25, 40.0, 0.25), "pink", ch, false, b)
	# the stage's floor plate (a raised dance floor read: dark with a lit edge)
	_box("", Vector3(STAGE_LOCAL.x, R + 0.02, STAGE_LOCAL.z + 8.0), Vector3(16.0, 0.04, 10.0), "dark", ch)
	parts["roof"] = AABB(AT + Vector3(x0, R, z0), Vector3(x1 - x0, 0.0, z1 - z0))

# ================================================================ THREE HELIPADS on arms off the roof edge
func _helipads() -> void:
	var ch := _chunk("heli", 420.0)
	var R := ROOF_Y
	for i in HELIPADS.size():
		var p: Vector3 = HELIPADS[i]
		var out = Vector3(signf(p.x), 0, 0) if absf(p.x) > absf(p.z) else Vector3(0, 0, signf(p.z))
		var side = Vector3(out.z, 0, out.x).abs()
		var edge = 14.0; var reach := (p * out).length()                                    # the deck edge → the pad centre
		# the arm (a bridge 3.2 m wide from the deck edge to the pad's rim) + its railings
		var a0 = edge - 0.1; var a1 := reach - HELI_R + 0.6
		var ac = out * ((a0 + a1) * 0.5) + side * (p * side) + Vector3(0, R - 0.4, 0)
		var asz = (out.abs() * (a1 - a0) + side * 3.2) + Vector3(0, 0.8, 0)
		_box("heli_arm", ac, asz, "deck", ch, true)
		for s in [-1.0, 1.0]:
			var rc = ac + side * (s * 1.55) + Vector3(0, 0.4 + PARAPET_H * 0.5, 0)
			_box("heli_rail", rc, out.abs() * (a1 - a0) + side * 0.1 + Vector3(0, PARAPET_H, 0), "glass", ch, true)
			_box("", rc + Vector3(0, PARAPET_H * 0.5 + 0.03, 0), out.abs() * (a1 - a0) + side * 0.12 + Vector3(0, 0.06, 0), "cyan", ch)
		# under-truss (a deep beam back to the tower: it reads as held up, not floating)
		_box("", out * ((edge - 6.0 + a1) * 0.5) + side * (p * side) + Vector3(0, R - 3.2, 0), out.abs() * (a1 - edge + 6.0) + side * 1.2 + Vector3(0, 4.0, 0), "metal", ch)
		# the pad: a 12 m disc (16-gon of boxes: solid, flat), a lit rim, the H, the railing ring (a gap at the arm)
		var segs := 16
		_box("helipad", p + Vector3(0, -0.4, 0), Vector3(HELI_R * 1.42, 0.8, HELI_R * 1.42), "deck", ch, true)
		for k in segs:
			var a := TAU * (k + 0.5) / segs
			var rp = p + Vector3(cos(a), 0, sin(a)) * (HELI_R - 1.3)
			var tb = Basis(Vector3.UP, -a)
			_box("helipad", rp + Vector3(0, -0.4, 0), Vector3(2.6, 0.8, 2.0 * HELI_R * sin(PI / segs) + 0.1), "deck", ch, true, tb)   # (overlaps the core square: no gap between them)
			_box("", p + Vector3(cos(a), 0, sin(a)) * (HELI_R - 0.35) + Vector3(0, 0.02, 0), Vector3(0.16, 0.04, 2.0 * HELI_R * sin(PI / segs) * 0.7), "cyan", ch, false, tb)
			var dir_out = Vector3(cos(a), 0, sin(a))
			if dir_out.dot(-out) > 0.93: continue                                                       # the arm comes in here
			var rail_p = p + dir_out * (HELI_R + 0.25)
			_box("heli_rail", rail_p + Vector3(0, PARAPET_H * 0.5 - 0.0, 0), Vector3(0.1, PARAPET_H, 2.0 * (HELI_R + 0.25) * sin(PI / segs) + 0.12), "glass", ch, true, tb)
			_box("", rail_p + Vector3(0, PARAPET_H + 0.03, 0), Vector3(0.12, 0.06, 2.0 * (HELI_R + 0.25) * sin(PI / segs) + 0.12), "red" if k % 4 == 0 else "cyan", ch, false, tb)
		_box("", p + Vector3(0, 0.02, 0) + side * 1.1, side * 0.35 + out.abs() * 3.2 + Vector3(0, 0.04, 0), "warm", ch)
		_box("", p + Vector3(0, 0.02, 0) - side * 1.1, side * 0.35 + out.abs() * 3.2 + Vector3(0, 0.04, 0), "warm", ch)
		_box("", p + Vector3(0, 0.02, 0), side * 1.9 + out.abs() * 0.35 + Vector3(0, 0.04, 0), "warm", ch)
		parts["helipad%d" % i] = AABB(AT + p - Vector3(HELI_R, 0, HELI_R), Vector3(2 * HELI_R, 0.0, 2 * HELI_R))

# ================================================================ THE SPIRE (180 m) + its beacon
func _spire() -> void:
	var ch := _chunk("spire", 900.0)
	var base := Vector3(8.0, ROOF_Y, -10.5)
	_box("spire", base + Vector3(0, 12.0, 0), Vector3(3.2, 24.0, 3.2), "metal", ch, true)
	_box("spire", base + Vector3(0, 24.0 + 30.0, 0), Vector3(2.2, 60.0, 2.2), "metal", ch, true)
	_box("spire", base + Vector3(0, 84.0 + 40.0, 0), Vector3(1.3, 80.0, 1.3), "metal", ch, true)
	_box("spire", base + Vector3(0, 164.0 + 7.5, 0), Vector3(0.6, 15.0, 0.6), "metal", ch, true)
	for y in [24.0, 84.0, 164.0]: _box("", base + Vector3(0, y, 0), Vector3(3.4 - y / 60.0, 0.5, 3.4 - y / 60.0), "pink", ch)
	_box("beacon", base + Vector3(0, SPIRE_H + 0.6, 0), Vector3(1.2, 1.2, 1.2), "beacon", ch, true)   # (holes: its top is a ledge — solid)

# ---------------------------------------------------------------- labels
func _label(t: String, size: int, col: Color, px := 0.01) -> Label3D:
	var l := Label3D.new(); l.text = t; l.font_size = size; l.pixel_size = px; l.outline_size = 12; l.modulate = col; TextBoard.board(l)
	l.visibility_range_end = 400.0; l.visibility_range_end_margin = 20.0
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l

# ---------------------------------------------------------------- the people near the elevator doors (the light curtain)
## someone stands in the doorway of the car at `floor_i` (0 lobby, 1 roof): the local player / my bot + every remote copy
func doorway_blocked(floor_i: int) -> bool:
	if elevator == null: return false
	return elevator.doorway_blocked(floor_i)

## send the local player to `to` (tower-local): the desktop body / the VR rig through the City's send_player; my bot directly
## (tests + a fallback; the elevator is the real way up)
func send(to: Vector3) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _cool < COOLDOWN: return false
	_cool = now
	var me = Net.world.player if Net.world else null
	if me == null: return false
	var cy = get_parent()
	var at: Vector3 = cy.to_global(AT + to)
	var face: Vector3 = cy.to_global(AT + Vector3(0, to.y, 0))
	# (telesafe-1106) a TEST hop (rig_iris ctl "tower lift"): no pad in the world uses it — the elevator is the way up. It goes
	# through THE teleport, but it registers no spot, so the server treats it as an unexplained hop (the 0.75 s wait) by design
	Teleport.go(me, at, face, "test tower")
	lifts += 1
	print("[tower] lift → %s" % ("the roof" if to.y > 100.0 else "the street"))
	return true

## the stage's transform on the roof (global) — world.gd summons the EDM stage here
func stage_xform() -> Transform3D:
	return get_parent().global_transform * Transform3D(Basis.IDENTITY, AT + STAGE_LOCAL)

# ---------------------------------------------------------------- S8: billboards + the who's-DJing board
## (aurfix-1114, Zeke in VR 11-14 22:33 "the big pink/purple/cyan billboard covers the flying-car lanes" → "make it SMALLER") the
## music board was 23.5 × 14 m (y 143–157) — 7.2 m from the 139 m lane that runs 6 m off this face, its height spanning the
## 129–159 street bands. Now 16 × 8.5 m (y 145.75–154.25): ≥ 8 m from every lane point (unit/structure_overlap_unit SO7)
const FACE_BOARD := Vector2(16.0, 8.5)
func _signs() -> void:
	# the giant LED music board on the +Z face, 140 m up (a landmark you read from the avenue)
	var face := _label(_music_text(), 240, Color(1.0, 0.5, 0.9), 0.05); face.name = "FaceBoard"
	face.position = Vector3(0, 150.0, LOT * 0.5 + 0.65); face.visibility_range_end = 900.0; face.set_meta("fit_w", FACE_BOARD.x - 1.0)
	add_child(face); boards.append(face)
	# (city1-1107) the music board is a hologram too: Aurelion's SPECIAL volume standing off the face behind its words (no LED panel)
	var fv := Holo.HoloBoard.make(self, Vector3(0, 150.0, LOT * 0.5 + 0.3), Vector3(FACE_BOARD.x, FACE_BOARD.y, 0.5), Holo.HoloBoard.SPECIAL, Holo.HoloBoard.slot(""), Basis(), 900.0, true)
	fv.name = "FaceHolo"
	# (holo2-1107, Zeke 11-07 "LOOKING-GLASS style = the HIGH-END holograms, on AURELION") the flat name label at 255 m is
	# now a floating Looking-Glass emblem (holo_glass.gd: 3-D neon letters + turning ring glyphs, no box) — and a smaller one
	# over the front door; where they stand = data/holo_content.json "glass" (anchor "aurelion")
	holo_places = load("res://scripts/holo_places.gd").spawn("aurelion", self, Vector3.ZERO)
	var crown := _label(COMPANY_NAME, 220, Color(1.0, 0.6, 0.9), 0.05); crown.position = Vector3(2.0, 780.0, 8.25 + 0.65)
	crown.visibility_range_end = 900.0; crown.set_meta("fit_w", 14.0); add_child(crown); _fit(crown)
	who_board = _label("", 64, Color(1.0, 0.9, 0.4), 0.012); who_board.name = "WhoBoard"
	# (aurbase-1114) on the BASE's street face over 'AURELION TOWER' (the core's face is inside the grand hall now: SONIC-1's
	# monument stood in its street view — textui W5)
	who_board.position = Vector3(0, 13.6, BH + 0.12); who_board.visibility_range_end = 120.0; who_board.set_meta("fit_w", 12.0); add_child(who_board)
	who_board.add_to_group("facade_sign"); who_board.set_meta("sign_wall", [self, Rect2(-BH, LOBBY_Y, BASE_W, HALL_H)])   # (DK-114: the canopy cut it too)
	for b in BILLBOARDS:
		# (city1-1107, Zeke 11-06 "ALL billboards = HOLOGRAMS") the freestanding board is THE hologram box (holo_board.gd).
		# (holofix-1107, Zeke 11-07 15:2x: "remove the POST — it's a hologram, it doesn't need one") NO pole, NO beam, NO
		# ground puck: the board FLOATS, its only hardware a slim projector EDGE glowing along its own bottom (part of the
		# hologram, light, no collider). Its card is a SOLID panel (BOARD_PANEL) and its live words (the music lines, both
		# faces — the same Label3Ds: `boards`, the fits) are a CONTRASTING colour (BOARD_INK), drawn over the panel.
		var g = Node3D.new(); g.name = "FreeBoard"; g.position = (b[0] as Vector3) - AT; g.rotation.y = b[1]; add_child(g)
		var vol := Holo.HoloBoard.make(g, Vector3(0, BOARD_Y, 0), BOARD_SIZE, BOARD_TINT, Holo.HoloBoard.slot(""), Basis(), 250.0, false,
			Holo.HoloBoard.panel_material(BOARD_PANEL, BOARD_INK))
		vol.name = "HoloBoard"
		var edge := MeshInstance3D.new(); edge.name = "ProjectorEdge"; var em := BoxMesh.new()
		em.size = Vector3(BOARD_SIZE.x * 0.96, 0.07, BOARD_SIZE.z * 0.55); edge.mesh = em
		edge.position.y = BOARD_Y - BOARD_SIZE.y * 0.5 - 0.035 - LORE_GAP;   # (DK-116) its top was IN the hologram's bottom face edge.material_override = _mats["pink"]; edge.visibility_range_end = 250.0
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; g.add_child(edge); Solid.decor(edge)
		for side in [1.0, -1.0]:
			var l := _label(_music_text(), 96, BOARD_INK, 0.012); l.position = Vector3(0, BOARD_Y, side * (BOARD_SIZE.z * 0.5 + 0.02))
			l.outline_modulate = BOARD_PANEL.darkened(0.3); l.outline_size = 10
			l.outline_render_priority = 2; l.render_priority = 3        # over the panel (the board draws at render priority 1)
			l.double_sided = false                                        # the far face's words don't show mirrored through the panel
			if side < 0: l.rotation.y = PI
			l.visibility_range_end = 200.0; l.set_meta("fit_w", BOARD_SIZE.x - 1.8)   # (a margin inside the frame: the measured width runs a little short of the drawn one)
			g.add_child(l); boards.append(l)
		var bb := AABB(b[0] + Vector3(-BOARD_SIZE.x * 0.5, BOARD_Y - BOARD_SIZE.y * 0.5 - 0.07, -BOARD_SIZE.z * 0.5), Vector3(BOARD_SIZE.x, BOARD_SIZE.y + 0.07, BOARD_SIZE.z))
		parts["billboard"] = bb if not parts.has("billboard") else (parts.billboard as AABB).merge(bb)
	for l in boards: _fit(l)
	_refresh_boards()

# ---------------------------------------------------------------- (stage2-1105, Zeke 11-05) the STROBE SIGN at the roof arrival
## (smallfix-1109 DK-55, Zeke 11-08 21:24–21:27) ONLY ONE strobe sign: at the TOP by the EDM stage — moved CLOSER to where you
## step out of the lift (was 4.7 m, on the dance floor's corner) — and a HOLOGRAM like the spleef kiosk: a slim ceramic column
## (the only solid part) with an emitter on top projecting the sign as a see-through light panel. The lobby copy
## (lumenfx-1106 "add one in the LOBBY by the elevator too") is GONE: 21:25:03 "only one … at the top" supersedes it.
const SIGN_AT := Vector3(5.0, ROOF_Y, 2.7)        ## ~3 m from where you step out of the car (x 6.2), beside the walk to the stage, facing it
const SIGN_TINT := Color(1.0, 0.45, 0.85)         ## the hologram light (Aurelion's stage pink)
const SIGN_TABS := ["You", "Online", "Comfort", "Audio", "Graphics"]
const SIGN_MODES := [["off", "Off"], ["gentle", "Gentle"], ["full", "Full show"]]
func _strobe_sign() -> void:
	var sg := _make_strobe_sign("StrobeSign", SIGN_AT, ROOF_ARRIVE)
	strobe_sign = sg.node; _sign_mode = sg.mode; _sign_chips = sg.chips
	parts["strobe_sign"] = AABB(AT + SIGN_AT + Vector3(-0.95, 0, -0.95), Vector3(1.9, 2.45, 1.9))
	_refresh_sign()

## one strobe sign at tower-local `at`, its face turned toward `face_to`: (smallfix-1109) a HOLOGRAM sign — a ceramic column you
## bump into (Solid.box), a gold ring, an emitter bar on top + a faint fan of light up to the panel; the panel itself is light
## (holo_fx.gd see-through mix: reads in the roof's daylight, never solid), the live mode line, the little Settings-menu drawing
## with the live mode lit, and the how-to line — every word single-sided (no mirrored text through the see-through panel)
func _make_strobe_sign(nm: String, at: Vector3, face_to: Vector3) -> Dictionary:
	const HoloFx := preload("res://scripts/holo_fx.gd")
	var g = Node3D.new(); g.name = nm; g.position = at; add_child(g)
	g.rotation.y = atan2(face_to.x - at.x, face_to.z - at.z)
	var chips := {}
	var oval := Basis.from_scale(Vector3(1.6, 1.0, 1.0))
	var col := MeshInstance3D.new(); col.name = "SignColumn"; var cm := CylinderMesh.new(); cm.top_radius = 0.11; cm.bottom_radius = 0.17; cm.height = 0.92
	cm.radial_segments = 32; col.mesh = cm; col.transform = Transform3D(oval, Vector3(0, 0.48, 0))
	var cer := StandardMaterial3D.new(); cer.albedo_color = Color(0.9, 0.9, 0.92); cer.roughness = 0.22; cer.clearcoat_enabled = true; cer.clearcoat = 0.6
	col.material_override = cer; col.visibility_range_end = 80.0; g.add_child(col); Solid.box(col)
	var foot := MeshInstance3D.new(); var fm := CylinderMesh.new(); fm.top_radius = 0.25; fm.bottom_radius = 0.27; fm.height = 0.04; fm.radial_segments = 32
	foot.mesh = fm; foot.transform = Transform3D(oval, Vector3(0, 0.02, 0)); foot.material_override = _mat(Color(0.05, 0.055, 0.06), 0.35, 0.6)
	foot.visibility_range_end = 80.0; g.add_child(foot); Solid.decor(foot)
	var ring := MeshInstance3D.new(); var rm := TorusMesh.new(); rm.inner_radius = 0.105; rm.outer_radius = 0.12; rm.rings = 32
	ring.mesh = rm; ring.transform = Transform3D(oval, Vector3(0, 0.94, 0)); ring.material_override = _mat(Color(1.0, 0.8, 0.45), 0.28, 1.0)
	ring.visibility_range_end = 60.0; g.add_child(ring); Solid.decor(ring)
	var em := MeshInstance3D.new(); em.name = "SignEmitter"; var ebm := BoxMesh.new(); ebm.size = Vector3(0.3, 0.02, 0.05); em.mesh = ebm; em.position.y = 0.95
	var lm := StandardMaterial3D.new(); lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lm.albedo_color = SIGN_TINT; em.material_override = lm
	em.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; em.visibility_range_end = 80.0; g.add_child(em); Solid.decor(em)
	# the projection: a faint additive fan from the emitter to the panel's lower edge
	var fan := ArrayMesh.new(); var fa := []; fa.resize(Mesh.ARRAY_MAX)
	var y0 := 0.96; var y1 := 1.75 - 0.675
	fa[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.15, y0, 0), Vector3(0.15, y0, 0), Vector3(0.95, y1, 0), Vector3(-0.95, y1, 0)])
	fa[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	fa[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	fan.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fa)
	var fmi := MeshInstance3D.new(); fmi.name = "SignBeam"; fmi.mesh = fan; fmi.material_override = HoloFx.material(SIGN_TINT, true, 0.7, 30.0, 0.0, 0.05)
	fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; fmi.visibility_range_end = 60.0; g.add_child(fmi); Solid.decor(fmi)
	var panel := MeshInstance3D.new(); panel.name = "SignPanel"; var bm := BoxMesh.new(); bm.size = Vector3(1.9, 1.35, 0.012); panel.mesh = bm; panel.position.y = 1.75
	panel.material_override = HoloFx.material(SIGN_TINT, false, 0.37, 40.0, 1.3, 0.16, 0.3)
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; panel.visibility_range_end = 80.0; g.add_child(panel); Solid.decor(panel)
	var face := 0.02
	var head := _label("⚠ STAGE STROBES", 64, Color(1.0, 0.85, 0.3), 0.0045); head.position = Vector3(0, 2.28, face); head.visibility_range_end = 60.0; g.add_child(head)
	var mode := _label("", 44, Color(1, 1, 1), 0.0042); mode.position = Vector3(0, 2.1, face); mode.visibility_range_end = 60.0; g.add_child(mode)
	# a deep see-through backing under the words (holofix-1107's rule: the words POP on a dark panel inside the hologram — the
	# white mode line washed out on the bare pink light in the roof's daylight, smallfix-1109 stills); the light shows at the rim
	var back := _quad(g, Vector3(0, 1.75, face - 0.012), Vector2(1.8, 1.25), Color(0.06, 0.015, 0.06, 0.78), 3); back.name = "SignBacking"
	var win := _quad(g, Vector3(0, 1.62, face - 0.008), Vector2(1.6, 0.7), Color(0.16, 0.08, 0.17, 0.6), 4)
	win.name = "SignDiagram"
	var tl := _label("Settings", 34, Color(0.85, 0.9, 1.0), 0.0035); tl.position = Vector3(-0.62, 1.9, face); g.add_child(tl)
	for i in SIGN_TABS.size():
		var x = -0.64 + i * 0.32
		var on: bool = SIGN_TABS[i] == "Comfort"
		_quad(g, Vector3(x, 1.78, face), Vector2(0.29, 0.1), Color(1.0, 0.35, 0.8) if on else Color(0.22, 0.24, 0.3))
		var l := _label(SIGN_TABS[i], 26, Color(1, 1, 1) if on else Color(0.7, 0.75, 0.85), 0.0028); l.position = Vector3(x, 1.78, face + 0.005); l.outline_size = 4; g.add_child(l)
	var row := _label("Stage strobes", 28, Color(1, 1, 1), 0.0031); row.position = Vector3(-0.54, 1.56, face); row.set_meta("fit_w", 0.48); row.outline_size = 4; g.add_child(row); _fit(row)
	for i in SIGN_MODES.size():
		var x = -0.06 + i * 0.28
		var chip := _quad(g, Vector3(x, 1.56, face), Vector2(0.26, 0.1), Color(0.22, 0.24, 0.3)); chips[SIGN_MODES[i][0]] = chip
		var l := _label(SIGN_MODES[i][1], 24, Color(1, 1, 1), 0.0028); l.position = Vector3(x, 1.56, face + 0.005); l.outline_size = 4; g.add_child(l)
	var arrow := _label("▲ pick one", 26, Color(1.0, 0.85, 0.3), 0.003); arrow.position = Vector3(0.22, 1.43, face); arrow.outline_size = 4; g.add_child(arrow)
	var how := _label("Settings ▸ Comfort ▸ Stage strobes\nDesktop: Esc or Tab  ·  VR: ≡ Menu (or hold X)", 30, Color(0.6, 1.0, 1.0), 0.0034)
	how.position = Vector3(0, 1.18, face); how.visibility_range_end = 60.0; how.set_meta("fit_w", 1.8); g.add_child(how); _fit(how)
	head.set_meta("fit_w", 1.8); _fit(head); mode.set_meta("fit_w", 1.8)
	# (avenue-1106) EVERY label on the sign ends at 60 m like its head/mode/how lines: the tab, chip, row and arrow labels kept
	# _label()'s 400 m default — 11 outlined labels (2 draws each) of 3–7 cm text drawn from the street (~310 m: the lobby
	# sign = ~22 of xr/renderbudget lumen_avenue's draws, attribution LobbyStrobeSign 29). Sub-pixel there; same look up close
	for l in g.find_children("*", "Label3D", false, false):
		(l as Label3D).visibility_range_end = minf((l as Label3D).visibility_range_end, 60.0)
		(l as Label3D).visibility_range_end_margin = minf((l as Label3D).visibility_range_end_margin, 4.0)
		(l as Label3D).double_sided = false; (l as Label3D).render_priority = 5      # (smallfix-1109) over the light panel + backing, front only
	return {"node": g, "mode": mode, "chips": chips}

func _quad(g: Node3D, at: Vector3, sz: Vector2, col: Color, prio := 3) -> MeshInstance3D:
	var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = sz; q.mesh = qm; q.position = at
	var m = StandardMaterial3D.new(); m.albedo_color = col; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; q.material_override = m
	if col.a < 1.0: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.render_priority = prio   # (smallfix-1109) the backing + the diagram's window
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; q.visibility_range_end = 60.0; g.add_child(q); Solid.decor(q)
	return q

func _refresh_sign() -> void:
	var m = StrobeComfort.mode()
	var names := {"off": "OFF", "gentle": "GENTLE (≤ 3 flashes/s)", "full": "FULL SHOW — bright, fast flashing lights"}
	for pr in [[_sign_mode, _sign_chips]]:
		var ml: Label3D = pr[0]; var chips: Dictionary = pr[1]
		if ml == null: continue
		ml.text = "Your strobes: " + str(names.get(m, m)); _fit(ml)
		for k in chips:
			(chips[k].material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.35, 0.8) if k == m else Color(0.22, 0.24, 0.3)

## (stage2-1105) a board's text never runs wider than its panel: scale the label's pixel_size down to the "fit_w" metres
func _fit(l: Label3D) -> void:
	if not l.has_meta("fit_w"): return
	if not l.has_meta("px0"): l.set_meta("px0", l.pixel_size)
	var f: Font = l.font if l.font else ThemeDB.fallback_font
	var w := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, -1, l.font_size).x + 2.0 * l.outline_size
	l.pixel_size = minf(float(l.get_meta("px0")), float(l.get_meta("fit_w")) / maxf(w, 1.0))

static func text_w(l: Label3D) -> float:
	var f: Font = l.font if l.font else ThemeDB.fallback_font
	return (f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, -1, l.font_size).x + 2.0 * l.outline_size) * l.pixel_size

static func music_text(teaser: bool) -> String:
	var t := "TZEKE000\nBE MY ONE — OUT NOW"
	if teaser: t += "\nYEAH! — 11.21"
	return t

func _music_text() -> String:
	return music_text(Mix.unreleased_on())

var _t := 0.0
func _process(delta: float) -> void:
	_t += delta
	if _t > 0.5: _t = 0.0; _refresh_boards(); _refresh_sign()

func _refresh_boards() -> void:
	var who: String = DJ.dj_name()
	var sm = get_tree().get_first_node_in_group("stage_mixer")
	var np: Dictionary = sm.now_playing() if sm else {}
	who_board.text = ("NOW ON THE DECKS: %s" % who.to_upper()) if who != "" else "ROOF STAGE — DECKS OPEN"
	if not np.is_empty(): who_board.text += "\n♪ %s — %s" % [np.artist, np.title]
	_fit(who_board)

func _sign_desc(g: Node3D, ml: Label3D, chips: Dictionary) -> Dictionary:
	if g == null: return {}
	var fwd := g.transform.basis.z.normalized()                 # the face's normal, tower-local = City-local axes (labels sit at +Z)
	return {"mode_text": ml.text if ml else "", "lit": chips.keys().filter(func(k): return (chips[k].material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color(1.0, 0.35, 0.8))),
		"texts": g.find_children("*", "Label3D", false, false).map(func(l): return l.text), "at": [AT.x + g.position.x, AT.y + g.position.y, AT.z + g.position.z],
		"face": [snappedf(fwd.x, 0.001), snappedf(fwd.y, 0.001), snappedf(fwd.z, 0.001)], "solid": g.find_children("*", "StaticBody3D", true, false).size()}

func describe() -> Dictionary:
	var d := {"roof_y": ROOF_Y, "spire_top": TOP_Y, "top_y": TOP_Y, "at": [AT.x, AT.z], "lifts": lifts, "who_board": who_board.text if who_board else "",
		"company": COMPANY_NAME, "helipads": HELIPADS.map(func(p): return [AT.x + p.x, p.y, AT.z + p.z]), "heli_r": HELI_R,
		"boards": boards.map(func(l): return l.text), "parts": {},
		"fits": boards.map(func(l): return [snappedf(text_w(l), 0.01), l.get_meta("fit_w", 0.0)]) + [[snappedf(text_w(who_board), 0.01), 12.0]] if who_board else [],
		"holos": holos.map(func(h): return h.describe()),
		"elevator": elevator.describe() if elevator else {},
		"strobe_sign": _sign_desc(strobe_sign, _sign_mode, _sign_chips),
		"strobe_signs": find_children("*StrobeSign*", "", false, false).size(),    # (smallfix-1109 DK-55) ONLY ONE, on the roof
		"divisions": divisions.map(func(v): return {"id": v.get("id", ""), "name": v.get("name", ""), "showpiece": v.get("showpiece", ""), "lore": v.get("lore", "")}),
		"lobby_holos": lobby_holo.multimesh.instance_count if lobby_holo else 0}
	for k in parts: d.parts[k] = [parts[k].position.x, parts[k].position.y, parts[k].position.z, parts[k].end.x, parts[k].end.y, parts[k].end.z]
	# (tests) the tallest OTHER building in Lumen (top incl. its spire/plant room), how far I stand from Lumen's middle
	var others := 0.0; var n := 0
	var cy = get_parent()
	if cy and cy.get("towers") != null:
		for t in cy.towers:
			if t.get("district", "") == "lumen_tower": continue
			others = maxf(others, float(t.c.y) + float(t.s.y) + float(t.get("pent", 0.0))); n += 1
	d["others_tallest"] = snappedf(others, 0.1); d["others_n"] = n
	d["centre_d"] = snappedf(Vector2(AT.x, AT.z).distance_to(Vector2(0.0, -228.0)), 0.1)      # city_big.gd BOUNDS centre
	var sl = load("res://scripts/city_skylanes.gd").current
	if sl and is_instance_valid(sl):
		var heli := -1
		for i in sl.pads.size(): if sl.pads[i].get("heli", false): heli = i
		var parks := []
		if heli >= 0 and sl.lap > 0.0:
			for k in sl.cars.size():
				var t := 0.0
				while t < sl.lap:
					if sl.parked_on(k, t - float(sl.cars[k].off)) == heli: parks.append(sl.cars[k].model); break
					t += 5.0
		d["sky"] = {"tower_pads": sl.tower_pads.map(func(p): return [p.top.x, p.top.y, p.top.z, p.in_tour]), "heli_pad": heli, "cars_parking": parks, "conflicts": sl.conflicts}
	return d
