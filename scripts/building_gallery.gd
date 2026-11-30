extends Node3D
## THE BUILDING GALLERY (Zeke 11-07 ~18:5x, master plan v3: "a place where he can see every building I make and help improve
## them" — NOT part of the city). A flat lot of its own OUTSIDE Lumen's footprint, north-east on the master-plan map
## (scratch/cityplan/lumen_master3_1107.jpg: City-local x ≈ 700…1160, z ≈ 790…900 — away from the temple, the flight
## routes, the spleef arena and the growth zone). Its first exhibits = the MODULAR BUILDING KIT's demo row
## (building_kit.gd): 8 kit towers of different heights/combos — every base, every roof, every footprint and facade, setbacks,
## and a SKYWALK between two of them — each on its own lot with the Finland sidewalk, a boulevard in front, room to walk round
## each one, and a small label per tower (its spec).
## REACH IT (no player-facing teleport UI yet): IRIS_GALLERY_SPAWN=1 = the local player starts at the arrival plaza (Teleport.go,
## reason "gate gallery"). Deliberately NOT a registered Teleport source/landing spot: the server doesn't wave a hop here through
## (it takes the ordinary head-travel check — a debug door, not a gate), and mp/teleports T1 rides every registered source from
## its trigger spot — a source with none would fail it. A real gate/pad (hub) comes with the player-facing teleport later.
## A child of City (City-local frame) with meta lod_self: Lumen's skyline stand-in never merges or hides it.
const Kit := preload("res://scripts/city_kit.gd")
const BKit := preload("res://scripts/building_kit.gd")
const AT := Vector3(930.0, 0.0, 765.0)          ## City-local centre of the gallery slab (the row stands at z 805, its boulevard + arrival plaza south of it)
const HALF := Vector2(240.0, 85.0)              ## the slab's half extents (x, z): x 690…1170, z 680…850
const SPACING := 56.0                           ## tower centre to centre (a 27 m+ walk between the widest neighbours)
const KERB := 43.0                              ## every exhibit's kerb this far in front of its centre (lots line up)
const FACE := 2                                 ## frontage toward −Z (toward the city: you arrive facing the fronts)
const ROAD := [-KERB - BKit.ROAD_W, -KERB]      ## the gallery boulevard (local z, in front of the row)
## the demo row (the gallery's first exhibits) — A1 is the 23-storey 2×10 + 3×1 showcase
const EXHIBITS := [
	{"name": "A1", "footprint": "square", "floors": 23, "facade": "curtain", "base": "lobby", "roof": "crown", "seed": 1},
	{"name": "A2", "footprint": "rect", "floors": 40, "facade": "banded", "base": "valet", "roof": "holopad", "skywalk_floors": [30], "seed": 2},
	{"name": "A3", "footprint": "chamfer", "floors": 52, "facade": "curtain", "base": "lobby", "roof": "garden", "setbacks": [{"floor": 36, "inset": 3.0}], "skywalk_floors": [30], "seed": 3},
	{"name": "A4", "footprint": "round", "floors": 65, "facade": "ledge", "base": "arcade", "roof": "antenna", "setbacks": [{"floor": 42, "inset": 3.0}], "seed": 4},
	{"name": "A5", "footprint": "square", "floors": 12, "facade": "banded", "base": "arcade", "roof": "terrace", "seed": 5},
	{"name": "A6", "footprint": "rect", "floors": 31, "facade": "ledge", "base": "valet", "roof": "crown", "setbacks": [{"floor": 22, "inset": 2.0}], "seed": 6},
	{"name": "A7", "footprint": "chamfer", "floors": 80, "facade": "curtain", "base": "lobby", "roof": "holopad", "setbacks": [{"floor": 33, "inset": 2.0}, {"floor": 63, "inset": 3.0}], "seed": 7},
	{"name": "A8", "footprint": "round", "floors": 18, "facade": "curtain", "base": "valet", "roof": "garden", "seed": 8},
]
const SKYWALKS := [["A2", "A3", 30]]
## (skydoor-1111, DK-69) the SKY ENTRANCE row: a plain 3-storey kit block south of the arrival plaza, its face toward the plaza,
## one module of EVERY kind side by side at street level (walk up to a door: it opens), + a SKY-BAY DEMO on the block's east end —
## an 11 m parking deck at level 1 (like city_skylanes' bays: 3 marked spaces, rails, a blue "P") with its entrance placed by
## building_kit.at_bay() (the block only cuts the storey: module:false), and a ramp up from the ground so you can walk to it
const ROW_Z := -72.0                            ## the host block's centre (local z): its face at ROW_Z + ROW_D/2 looks at the plaza
const ROW_D := 14.0
const ROW_PITCH := 9.6                          ## module centre to centre (7.6 m modules + 2 m piers)
const ROW_FLOORS := 3

var kit
var bk
var towers: Array = []                          ## [{name, spec, info, at (gallery-local)}]
var skywalks: Array = []
var batches := 0
var extent := Rect2()                           ## (tests) the x/z extent of every batched piece (gallery-local)
var pieces := 0
var built := false
var arrive_feet := Vector3.INF                  ## world feet at the arrival plaza
var entrances: Array = []                       ## (skydoor-1111) the entrance row's modules (sky_entrance.gd infos)
var bay_demo := {}                              ## the at_bay() module on the demo deck

## the row's centre line (local z) — the towers stand behind the kerb, the boulevard + the arrival plaza in front
static func row_z() -> float: return 40.0

static func tower_x(i: int) -> float: return (float(i) - (EXHIBITS.size() - 1) * 0.5) * SPACING

static func spec_label(e: Dictionary) -> String:
	var fl := int(e.floors); var tot: int = fl + int(BKit.BASE_STOREYS[e.base])
	var parts: Array = []
	var d := BKit.decompose(fl)
	var tens := d.count(10); var ones := d.count(1)
	parts.append("%d×10" % tens if tens > 0 else ""); parts.append("%d×1" % ones if ones > 0 else "")
	var dec := " + ".join(parts.filter(func(p): return p != ""))
	var sb := ""
	for s in e.get("setbacks", []): sb += " · step @%d" % int(s.floor)
	var sw := " · skywalk @%d" % int(e.skywalk_floors[0]) if e.has("skywalk_floors") else ""
	return "%s  %s · %d storeys (%s shaft = %s)\n%s base · %s roof · %s facade%s%s" % [e.name, e.footprint.to_upper(), tot, BKit.base_h(e.base) / BKit.FH, dec, e.base, e.roof, e.facade, sb, sw]

func _ready() -> void:
	if not built: build()

func build() -> void:
	built = true
	name = "BuildingGallery"; set_meta("lod_self", true)
	position = AT
	kit = Kit.new(self, "GalleryKit", "concrete", false)
	kit.cell = 600.0; kit.cell_origin = Vector3(-300.0, 0, -300.0); kit.vis_end = 1400.0   # ONE cell: the whole gallery is in view from anywhere in it (per-cell culling buys nothing), so every (mesh, material) is ONE draw
	bk = BKit.new(kit)
	# the lot: one flat slab (top y 0), its own collider; a dark border so it reads as a separate place
	kit.box(Vector3(0, -0.5, 0), Vector3(HALF.x * 2.0, 1.0, HALF.y * 2.0), Color(0.33, 0.33, 0.35, 0.0), "concrete", true, Basis(), false, -1.0)
	for sz in [-1, 1]: kit.box(Vector3(0, 0.03, sz * (HALF.y - 0.6)), Vector3(HALF.x * 2.0, 0.06, 1.2), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 400.0)
	for sx in [-1, 1]: kit.box(Vector3(sx * (HALF.x - 0.6), 0.03, 0), Vector3(1.2, 0.06, HALF.y * 2.0), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 400.0)
	var rz := row_z()
	var by := {}
	for i in EXHIBITS.size():
		var e: Dictionary = EXHIBITS[i]
		var fp: Array = BKit.FOOTPRINTS[e.footprint]
		var spec := e.duplicate(true)
		spec["front"] = KERB - BKit.SIDEWALK_W - fp[1] * 0.5           # every lot's kerb on one line
		var at := Vector3(tower_x(i), 0, rz)
		var info: Dictionary = bk.build(spec, at, FACE)
		var t := {"name": e.name, "spec": spec, "info": info, "at": at}
		towers.append(t); by[e.name] = t
	# the gaps between the lots: the same Finland sidewalk, so the frontage runs unbroken (bk.sidewalk in gallery space)
	var zk := rz - KERB                       # the kerb line (local z): the sidewalk lies between zk and zk + SIDEWALK_W
	var x := -HALF.x + 2.0
	for t in towers:
		var lr: Rect2 = t.info.lot
		var lx0: float = (t.at as Vector3).x - lr.size.x * 0.5
		if lx0 - x > 0.5: bk.sidewalk_strip(Vector2(x, zk + BKit.SIDEWALK_W), lx0 - x, true)
		x = (t.at as Vector3).x + lr.size.x * 0.5
	if HALF.x - 2.0 - x > 0.5: bk.sidewalk_strip(Vector2(x, zk + BKit.SIDEWALK_W), HALF.x - 2.0 - x, true)
	# the boulevard (US markings: a double yellow centre line, white dashed lanes, white edges) + the far sidewalk
	var r0 := zk - BKit.ROAD_W
	kit.box(Vector3(0, 0.02, (r0 + zk) * 0.5), Vector3(HALF.x * 2.0 - 4.0, 0.04, BKit.ROAD_W), Color(0.14, 0.14, 0.15, 0.0), "concrete", false, Basis(), false, -1.0)
	var mid := (r0 + zk) * 0.5
	for dz in [-0.12, 0.12]: kit.box(Vector3(0, 0.045, mid + dz), Vector3(HALF.x * 2.0 - 4.0, 0.01, 0.1), Color(1.0, 0.8, 0.15), "neon", false, Basis(), false, 400.0)
	var dx := -HALF.x + 4.0
	while dx < HALF.x - 6.0:
		for lz in [mid - BKit.ROAD_W * 0.25, mid + BKit.ROAD_W * 0.25]:
			kit.box(Vector3(dx + 1.5, 0.045, lz), Vector3(3.0, 0.01, 0.12), Color(0.92, 0.92, 0.88, 0.0), "concrete", false, Basis(), false, 400.0)
		dx += 12.0
	bk.sidewalk_strip(Vector2(-HALF.x + 2.0, r0 - BKit.SIDEWALK_W), HALF.x * 2.0 - 4.0, false)
	# labels: a plinth + a lit strip + the spec (Label3D, drawn ≤ 90 m) on each lot's plaza, facing the boulevard
	for t in towers:
		var a: Vector3 = t.at
		var lz := zk + BKit.SIDEWALK_W + 2.5
		kit.box(Vector3(a.x, 0.6, lz), Vector3(6.4, 1.2, 0.6), Color(0.14, 0.145, 0.16, 0.0), "steel", true, Basis(), false, 400.0)
		kit.box(Vector3(a.x, 1.23, lz - 0.31), Vector3(6.2, 0.05, 0.03), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 400.0)
		var lb := Label3D.new(); lb.text = spec_label(t.spec); lb.font_size = 44; lb.outline_size = 10; lb.pixel_size = 0.006; TextBoard.board(lb)
		lb.modulate = Color(0.85, 0.97, 1.0); lb.position = Vector3(a.x, 2.4, lz - 0.2); lb.rotation.y = PI
		lb.visibility_range_end = 90.0; lb.name = "Label_" + t.name; add_child(lb)
	# the skywalks (pairs of attach points at one floor that face each other)
	for sw in SKYWALKS:
		var pa = _attach_toward(by[sw[0]], by[sw[1]], int(sw[2])); var pb = _attach_toward(by[sw[1]], by[sw[0]], int(sw[2]))
		if pa == null or pb == null: push_warning("[gallery] skywalk %s ↔ %s @%d: no attach point" % sw); continue
		var r: Dictionary = BKit.skywalk(kit, pa, pb); r["a"] = sw[0]; r["b"] = sw[1]; r["floor"] = sw[2]
		skywalks.append(r)
	# the arrival plaza + the gallery's own sign
	var ap := Vector3(0, 0, r0 - BKit.SIDEWALK_W - 10.0)
	kit.box(ap + Vector3(0, 0.05, 0), Vector3(24.0, 0.1, 14.0), Color(0.72, 0.7, 0.66, 0.0), "concrete", false, Basis(), false, 400.0)
	kit.cyl(ap + Vector3(0, 0.08, 0), 2.0, 0.06, Color(0.3, 0.95, 1.0), "neon", false, false, 400.0)
	var title := Label3D.new(); title.text = "BUILDING GALLERY\nthe modular kit · first exhibits"; title.font_size = 96; title.outline_size = 16; TextBoard.board(title)
	title.pixel_size = 0.012; title.modulate = Color(0.6, 1.0, 1.0); title.position = ap + Vector3(0, 5.0, -6.0); title.rotation.y = PI
	title.visibility_range_end = 220.0; add_child(title)
	_entrance_row()
	kit.attach_body()
	for key in kit._batches:                  # (tests) every piece's centre + its x/z half-size: what the slab must carry
		for xf in kit._batches[key].xf:
			var o: Vector3 = (xf as Transform3D).origin
			var hs := Vector2(absf((xf as Transform3D).basis.x.x) + absf((xf as Transform3D).basis.z.x), absf((xf as Transform3D).basis.x.z) + absf((xf as Transform3D).basis.z.z)) * 0.5
			if key.begins_with("bk_prism"): hs = Vector2.ZERO        # (prisms: unit mesh is the full footprint, not ±0.5 — the lots cover them)
			extent = extent.merge(Rect2(o.x - hs.x, o.z - hs.y, hs.x * 2.0, hs.y * 2.0)) if extent.size != Vector2.ZERO else Rect2(o.x - hs.x, o.z - hs.y, hs.x * 2.0, hs.y * 2.0)
			pieces += 1
	batches = kit.flush()
	for t in towers: BKit.add_occluders(self, t.info)
	var feet := ap + Vector3(0, 0.12, 0)
	if is_inside_tree():
		arrive_feet = global_transform * feet
		var look := global_transform * Vector3(0, 30.0, row_z())
		var city := get_parent()
		if city and city.has_method("send_player"):
			if OS.get_environment("IRIS_GALLERY_SPAWN") == "1": city.call_deferred("send_player", arrive_feet, look, "gate gallery")
	print("[gallery] %d exhibits, %d skywalks, %d batches, %d shapes" % [towers.size(), skywalks.size(), batches, kit.shapes])

## (skydoor-1111) the entrance row + the sky-bay demo (see ROW_Z)
## (rbsky-1112) its two Label3D boards (title + the blue P) draw to 120 m, not 220: from the skywalk (~200 m off) they were
## draws you can't read; the arrival plaza is ~35 m away
func _entrance_row() -> void:
	var SE = BKit.SkyEntrance
	var kinds: Array = SE.kinds()
	var n := kinds.size()
	var w := n * ROW_PITCH + 4.0
	var ents: Array = []
	for i in n: ents.append({"floor": 0, "side": 0, "u": (float(i) - (n - 1) * 0.5) * ROW_PITCH, "kind": kinds[i]})
	ents.append({"floor": 1, "side": 1, "u": 0.0, "module": false})          # the bay demo's storey: cut only, at_bay() places it
	var hb: Dictionary = bk.block(w, ROW_D, ROW_FLOORS, Vector3(0, 0, ROW_Z), 0, ents, "banded")
	for e in hb.entrances:
		if e.module: entrances.append(e)
	var cut: Dictionary = {}
	for e in hb.entrances: if not e.module: cut = e
	var fz := ROW_Z + ROW_D * 0.5
	var title := Label3D.new(); title.text = "SKY ENTRANCES · %d kinds — walk up to a door\n(the doors for the sky-parking bays · DK-69)" % n
	title.font_size = 72; title.outline_size = 12; title.pixel_size = 0.01; TextBoard.board(title); title.modulate = Color(0.6, 1.0, 1.0)
	title.position = Vector3(0, ROW_FLOORS * BKit.FH - 1.6, fz + 0.4); title.visibility_range_end = 120.0; title.name = "EntranceRowTitle"; add_child(title)
	if cut.is_empty(): push_warning("[gallery] bay demo: no cut"); return
	# the demo DECK (city_skylanes _bay_at's shape: 11 m out, 3 spaces 5.5 × 8 m, rails, a blue P), deck top = level 1
	var F: Vector3 = cut.at; var u: Vector3 = cut.normal
	var side := Vector3(-u.z, 0, u.x)
	var L := 3 * 5.5 + 1.0
	var dk := Color(0.16, 0.17, 0.2, 0.0); var blue := Color(0.25, 0.55, 1.0); var white := Color(0.85, 0.9, 1.0)
	kit.box(F + u * 5.5 - Vector3(0, 0.3, 0), (Vector3(11.0, 0.6, L) if absf(u.x) > 0.5 else Vector3(L, 0.6, 11.0)), dk, "concrete", true, Basis(), false, 400.0)   # (rbsky-1112) 400: in the kit's concrete batch (-1 was its own draw)
	for j in 4:
		var a := F + u * 5.5 + side * (float(j) - 1.5) * 5.5 + Vector3(0, 0.02, 0)
		kit.box(a, (Vector3(8.0, 0.04, 0.14) if absf(u.x) > 0.5 else Vector3(0.14, 0.04, 8.0)), white, "neon", false, Basis(), false, 400.0)
	var rail := func(c: Vector3, sz: Vector3) -> void:
		kit.box(c + Vector3(0, 0.55, 0), sz + Vector3(0, 1.1, 0), Color(0.2, 0.22, 0.26, 0.0), "steel", true, Basis(), false, 400.0)
		kit.box(c + Vector3(0, 1.13, 0), Vector3(maxf(sz.x, 0.14), 0.06, maxf(sz.z, 0.14)), blue, "neon", false, Basis(), false, 400.0)
	var ramp_w := 3.0
	rail.call(F + u * 10.94, (Vector3(0.12, 0, L) if absf(u.x) > 0.5 else Vector3(L, 0, 0.12)))            # the outer edge
	rail.call(F + u * 5.5 - side * (L * 0.5 - 0.06), (Vector3(11.0, 0, 0.12) if absf(u.x) > 0.5 else Vector3(0.12, 0, 11.0)))
	var g0 := 0.0; var g1 := 11.0 - ramp_w - 0.1                             # the +side end: a gap for the ramp at the outer end
	rail.call(F + u * (g1 * 0.5) + side * (L * 0.5 - 0.06), (Vector3(g1, 0, 0.12) if absf(u.x) > 0.5 else Vector3(0.12, 0, g1)))
	# the RAMP: from the deck's +side edge down to the lot (rise 4.2 m over 12 m, 19°), its outer edge flush with the deck's
	var run := 12.0; var rise := F.y
	var ang := atan2(rise, run); var len := sqrt(run * run + rise * rise)
	var top := F + u * (11.0 - ramp_w * 0.5) + side * (L * 0.5)
	var bs := Basis(Vector3.UP, atan2(side.x, side.z)) * Basis(Vector3.RIGHT, ang)
	var mid := top + side * (run * 0.5) - Vector3(0, rise * 0.5, 0)
	var ctr := mid - bs.y * 0.15
	kit.box(ctr, Vector3(ramp_w, 0.3, len), dk, "concrete", true, bs, false, 400.0)
	for sx in [-1.0, 1.0]: kit.box(mid + u * (sx * (ramp_w * 0.5 - 0.08)) + bs.y * 0.02, Vector3(0.08, 0.03, len), blue, "neon", false, bs, false, 400.0)
	# the blue P beside the door, on the block's face
	var psign := Label3D.new(); TextBoard.board(psign); psign.text = "P"; psign.font_size = 220; psign.outline_size = 18; psign.pixel_size = 0.01; psign.modulate = blue.lightened(0.3)
	psign.position = F + side * 5.4 + u * 0.35 + Vector3(0, 2.4, 0); psign.rotation.y = atan2(u.x, u.z); psign.visibility_range_end = 120.0; psign.name = "BayP"; add_child(psign)
	bay_demo = BKit.at_bay(kit, {"pos": F, "facing": u}, "hologlass", "SKY BAY · LEVEL 1")
	bay_demo["deck_top"] = F.y

## IN THE GALLERY (the camera within ZONE_M of its slab): the real cities' thinner fog (destinations.gd CITY_FOG — Lumen's 0.008/m
## hides 91 % at 300 m: the row's far towers + tops were grey) and a 1.2 km far plane (the tallest exhibit's tip ~360 m up);
## both put back on the way out. Destinations only restores what IT saved, so the two never fight (the gallery is no city slot).
const GALLERY_FOG := 0.0022
const GALLERY_FAR := 1200.0
const ZONE_M := 350.0                           ## the zone round the slab (the row seen whole from ~330 m off; Lumen is 600 m+ away)
var inside := false
var _fog_saved := -1.0
var _far_saved := -1.0
var _chk := 0.0

func _physics_process(delta: float) -> void:
	_chk -= delta
	if _chk > 0.0: return
	_chk = 0.25
	if DisplayServer.get_name() == "headless": set_physics_process(false); return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var lp := to_local(cam.global_position)
	var now := absf(lp.x) < HALF.x + ZONE_M and absf(lp.z) < HALF.y + ZONE_M
	if now == inside: return
	inside = now
	var w := get_viewport().find_world_3d()
	var env: Environment = w.environment if w else null
	if inside:
		if env and _fog_saved < 0.0: _fog_saved = env.fog_density; env.fog_density = GALLERY_FOG
		if _far_saved < 0.0 and cam.far < GALLERY_FAR: _far_saved = cam.far; cam.far = GALLERY_FAR
	else:
		if env and _fog_saved >= 0.0: env.fog_density = _fog_saved
		if _far_saved > 0.0: cam.far = _far_saved
		_fog_saved = -1.0; _far_saved = -1.0

## the attach point of tower `a` at `floor` facing tower `b`
func _attach_toward(a: Dictionary, b: Dictionary, floor: int) -> Variant:
	var best = null; var bd := -2.0
	var dir: Vector3 = ((b.at as Vector3) - (a.at as Vector3)).normalized()
	for p in a.info.attach:
		if int(p.floor) != floor: continue
		var d: float = (p.normal as Vector3).dot(dir)
		if d > bd: bd = d; best = p
	return best if bd > 0.9 else null

func describe() -> Dictionary:
	var ts: Array = []
	for t in towers: ts.append({"name": t.name, "top": t.info.top_y, "at": t.at, "base": t.spec.base, "roof": t.spec.roof})
	var es: Array = []
	for e in entrances: es.append({"kind": e.kind, "door": e.door_type, "at": e.at})
	return {"towers": ts, "skywalks": skywalks, "batches": batches, "arrive": arrive_feet, "entrances": es, "bay_demo": bay_demo.get("at", null)}
