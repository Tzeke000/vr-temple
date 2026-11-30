extends Node3D
## THE ARMORY (armory-1108, Zeke 11-06 22:11: "weapons are kind of scattered" → one weapons area at the BACK of the temple,
## the ROBOT ARM WITH CLAW in the MIDDLE, THREE SECTIONS: MEDIEVAL · MODERN · FUTURISTIC). The world places me at
## world.gd ARMORY_POS and the robot arm on my origin; the TRAINING CORNER (dummy, mace, dagger, hatchet, shield peg, the
## laser-gun mount) stands just in front of the medieval wing.
##
## Layout (my frame, facing +Z = toward the spawn): a U of three wall racks around the arm, open toward the spawn —
##   MEDIEVAL   west rack  (−X), facing +X      sword · dagger · battle axe · flanged mace · round shield
##   MODERN     back rack  (−Z), facing +Z      service pistol · cap-and-ball revolver · assault rifle · SMG · pump shotgun · bolt sniper
##   FUTURISTIC east rack  (+X), facing −X      AURELION (sound + light tech, Zeke 22:13 canon): laser pistol, laser rifle,
##                                              SONIC CANNON (Aurelion Defense Division) · HEAVY ARMS (the unnamed weapons
##                                              corporation, "the big big guns"): rail gun, heavy energy cannon
## Every weapon is an ordinary synced Prop (prop.gd, the real grab/hold/throw system) hung on its rack by a SOCKET (socket.gd,
## the laser-gun mount's way): docked = frozen on every peer until someone takes it; bring it back near any armory hook and it
## snaps on again. Grips: blades/hafts use HANDLE GRIPS (axis + edge — in the fist, edge to the knuckles), guns grip the
## pistol grip (axis up the grip, muzzle toward the knuckles), long guns get a second hand on the fore-end (two-handed).
## No new shooting/damage systems: these are holdable EXHIBITS (the training laser gun keeps firing as before).
## Models: Sketchfab CC0 / CC-BY (credits: props/ASSET_SOURCES.md §ARMORY + CREDITS.txt), normalised by
## world_objects/armory/build_armory.sh — origin = the grip, real sizes, ≤ 15k tris; the sonic cannon is ZEKE's SONIC-1 (props/sonic_cannon,
## integ5-1108 — the Iris-made stand-in in props/armory/sonic_cannon is no longer loaded).
## PERF: the racks are ONE mesh (a surface per section) + box colliders; weapons + their labels have short draw ranges
## (the temple-centre vantage looks straight at this corner — renderbudget temple_centre_n) and cast no sun shadow.
const P := "res://props/armory/"
const RACK_W := 4.4
const RACK_H := 2.2
const RACK_T := 0.08
const WING := 5.0                 ## m: the side racks' distance from the arm
const BACK := 4.6                 ## m: the back rack's distance
const WEAPON_RANGE := 15.0        ## m: weapons drawn within this (the arm is 21 m from the temple centre)
const LABEL_RANGE := 6.0
const SIGN_RANGE := 18.0          ## (the temple centre is 21–26 m off: the signs come in as you walk up)
const HOOK_GAP := 0.012           ## m: weapon back ↔ rack face
const MEDIEVAL := 0
const MODERN := 1
const FUTURE := 2
const FRONTIER := 3               ## (gn7a-1116) the back-LEFT corner rack (between MEDIEVAL and MODERN): the lever rifle + break-action guns
const MODERN2 := 4                ## (gn7a-1116) the back-RIGHT corner rack (between MODERN and FUTURISTIC): AK, MP5, Desert Eagle, pulse pistol
const SECTION_NAMES := ["MEDIEVAL", "MODERN", "FUTURISTIC", "FRONTIER", "MODERN II"]
## (gn7a-1116, list 7A — Zeke 11-16 00:5x "it would be nice to have some other ones as well") TWO CORNER RACKS close the back corners
## of the U: the three racks were full — not by the guns but by their LABELS (measured in-engine: a title ≈ 0.85 m, a subtitle 1.1–1.3 m
## wide at these sizes), so another gun per row would put its words over a neighbour's. Each corner rack is CORNER_W wide, CORNER_AT out
## on both axes, turned 45° to face the arm: its ends stand ≥ 0.3 m off the back rack's posts and ≥ 0.5 m off the wings' (and ~2 m inside
## the ring's columns). Guard: harness unit/gn7a_guns_unit.gd GR* (no gun/label rect overlaps another, everything inside its rack).
const CORNER_W := 2.4
const CORNER_AT := 3.55
const LOOK_OF := [0, 1, 2, 0, 1]   ## each rack's face look (0 wood · 1 brushed steel · 2 Aurelion white)
static func rack_w(s: int) -> float: return RACK_W if s < FRONTIER else CORNER_W
## id, glb, section, slot on the rack (x across, y up — rack frame, origin at the rack's foot centre), kind, kg, material,
## label, maker line. kind: blade | haft | shield | gun1 (one hand) | gun2 (two hands)
## (g7a-1115, list 7A, Zeke 11-15) OFF THE RACKS UNTIL THEY WORK: the SMG, the revolver, the rail gun, the energy cannon and the
## laser rifle (static exhibits that LOOKED usable and did nothing). (x7a-1115, list 7A, Zeke 11-15 #3 "make them WORK in 7") BACK, as
## WORKING guns (firearm.gd: the SMG a 9 mm mag gun, the revolver a 6-shot cylinder, the laser rifle / rail gun / energy cannon ENERGY
## guns with a cell readout ON the gun) — their models cut + re-oriented (tools/x7a_guns/cut_guns.py → props/<id>/). REMOVED is empty:
## the harness GUARD (armory.py AR1, unit/g7a_guns_unit GE) now asserts every rack gun that LOOKS usable IS a firearm (WORKING).
const REMOVED: Array[String] = []
## (x7a) every gun on a rack and its firearm.gd LAYOUT id — a gun row NOT here would be a static exhibit again (GUARD: armory.py AR1)
const FIREARM := {"pistol": "service_pistol", "shotgun": "pump_shotgun", "rifle": "assault_rifle", "sniper": "bolt_sniper",
	"smg": "smg", "revolver": "revolver", "laser_rifle": "laser_rifle", "railgun": "railgun", "heavy_cannon": "heavy_cannon",
	"laser_pistol": "laser_pistol",   # (w12-1116, list 7A) LP-1 FIRES now (energy, a 12-shot cell) — no grip-only exhibit left on a rack
	"ak47": "ak47", "mp5": "mp5", "desert_eagle": "desert_eagle", "pulse_pistol": "pulse_pistol",
	"grenade_launcher": "grenade_launcher", "henry_lever": "henry_lever", "double_barrel": "double_barrel",   # (gn7a-1116)
	"m16a4": "m16a4"}   # (b9rails-1123, DK-9-3) the M16A4 service rifle
const WEAPONS := [
	["sword", "sword", MEDIEVAL, Vector2(-1.75, 0.95), "blade", 1.25, "steel", "ARMING SWORD", "14th-c. style · 95 cm"],
	["dagger", "dagger", MEDIEVAL, Vector2(-0.95, 1.05), "blade", 0.45, "steel", "KAMA DAGGER", "museum scan · 50 cm"],
	["shield", "shield", MEDIEVAL, Vector2(0.0, 1.05), "shield", 4.5, "wood_oak", "ROUND SHIELD", "iron-bound · 70 cm"],
	["axe", "axe", MEDIEVAL, Vector2(0.95, 0.75), "haft", 2.2, "steel", "BATTLE AXE", "museum scan · 85 cm"],
	["mace", "mace", MEDIEVAL, Vector2(1.75, 0.85), "haft", 1.6, "steel", "FLANGED MACE", "68 cm"],
	["rifle", "rifle", MODERN, Vector2(-1.4, 1.62), "gun2", 3.4, "steel", "ASSAULT RIFLE", "5.56 · 30 rounds · semi/auto · LIVE"],   # (rifle6b-1114) a WORKING rifle (firearm.gd)
	["shotgun", "shotgun", MODERN, Vector2(0.15, 1.62), "gun2", 3.2, "steel", "PUMP SHOTGUN", "12 ga · 4 shells · LIVE"],   # (shotgun6b-1114) a WORKING pump gun (firearm.gd)
	["pistol", "pistol", MODERN, Vector2(-0.9, 0.95), "gun1", 0.95, "steel", "SERVICE PISTOL", "9 mm · 8 rounds · LIVE"],   # (guns6b-1114) a WORKING gun (firearm.gd)
	["sniper", "sniper", MODERN, Vector2(0.0, 2.03), "gun2", 4.5, "steel", "BOLT SNIPER", "7.62×54R · 5 rounds · 3.5× scope · LIVE"],   # (rifle6b-1114) a WORKING bolt rifle (firearm.gd), a TOP row (at y 1.22 it sat under the shotgun label + its label hit the pistol/revolver labels — in-engine still)
	["smg", "smg", MODERN, Vector2(1.55, 1.62), "gun2", 3.0, "steel", "SMG", "9 mm · 32 rounds · auto/semi · LIVE"],   # (x7a-1115) a WORKING SMG (firearm.gd)
	["m16a4", "m16a4", MODERN, Vector2(1.45, 2.03), "gun2", 3.99, "steel", "M16A4", "5.56 · 30 rounds · semi/burst · 5 rails · LIVE"],   # (b9rails-1123, DK-9-3) top row, right of the sniper (muzzle x 0.79 … butt 1.80)
	["revolver", "revolver", MODERN, Vector2(0.75, 1.05), "gun1", 1.2, "steel", "REVOLVER", "Colt Python · .38 · 6 rounds · LIVE"],   # (gn7a) its body is a Colt Python now   # (x7a-1115) WORKING (y 1.05: its label clears the lost-mag spots on the lip)
	["laser_pistol", "laser_pistol", FUTURE, Vector2(-1.45, 0.85), "gun1", 1.0, "aluminium", "LP-1", "AURELION · 12-shot cell · LIVE"],   # (g7a-1115) Zeke's name: LP-1, with SONIC-1's grip snap (x7a: back at −1.45 — the laser rifle spans −0.89…0.01 again) (w12-1116: WORKING — firearm.gd LAYOUT laser_pistol)
	["laser_rifle", "laser_rifle", FUTURE, Vector2(-0.1, 0.85), "gun2", 3.2, "aluminium", "LASER RIFLE", "AURELION · 30-shot cell · LIVE"],   # (x7a-1115) WORKING (energy)
	["railgun", "railgun", FUTURE, Vector2(-1.0, 1.66), "gun2", 6.5, "steel", "RAIL GUN", "heavy arms · hold to charge · LIVE"],   # (x7a-1115) WORKING (energy, 0.6 s charge)
	["heavy_cannon", "heavy_cannon", FUTURE, Vector2(1.15, 1.48), "gun2", 9.0, "steel", "ENERGY CANNON", "heavy arms · hold to charge · LIVE"],   # (x7a-1115) WORKING (energy, 1 s charge) — (gn7a) the plasma-rifle body is 0.49 m tall: y 1.48 keeps its top (1.89) under the HEAVY ARMS sign
	# (fix9cguns, Zeke 11-12 22:49 + VR 11-26 13:50) the FIRST laser pistol (laser_gun.gd — his favourite, the chirp) left its training
	# post: AURELION's first prototype, in the gap right of the laser rifle (rack_layout clash guard gn7a GR*; slot pinned: gun_keep L2)
	["proto_laser", "laser_gun", FUTURE, Vector2(0.66, 0.85), "gun1", 1.4, "metal", "PROTOTYPE LASER", "AURELION · first prototype"],
	["sonic_cannon", "sonic_cannon", FUTURE, Vector2(1.45, 0.82), "gun2", 2.0, "aluminium", "SONIC CANNON", "AURELION · defense division"],
	# (gn7a-1116) MODERN II — the back-right corner rack (x −1.2 … 1.2). Rows: A y 2.07, B 1.44, C 0.95, D 0.40 — each row's label block (≈ 0.21 m
	# under the gun's lowest point) clears the gun below it; GR guard in harness unit/gn7a_guns_unit.gd.
	["ak47", "ak47", MODERN2, Vector2(0.173, 2.07), "gun2", 3.9, "steel", "AK-47", "7.62×39 · 30 rounds · semi/auto · LIVE"],
	["mp5", "mp5", MODERN2, Vector2(0.091, 1.44), "gun2", 3.1, "steel", "MP5", "9 mm · 30 rounds · semi/auto · LIVE"],
	["desert_eagle", "desert_eagle", MODERN2, Vector2(-0.55, 0.95), "gun1", 2.0, "steel", "DESERT EAGLE", ".44 Mag · 8 rds · LIVE"],
	["pulse_pistol", "pulse_pistol", MODERN2, Vector2(0.6, 0.95), "gun1", 1.4, "aluminium", "PULSE PISTOL", "AURELION · 12 shots · LIVE"],
	["grenade_launcher", "grenade_launcher", MODERN2, Vector2(0.008, 0.40), "gun2", 2.8, "steel", "GRENADE LAUNCHER", "40 mm · 1 round · explodes · LIVE"],   # row D (knee height: the rack's only free row); 3 grenades on the plinth (GL_ROW)
	# (gn7a-1116) FRONTIER — the back-left corner rack: the lever rifle (row A) + the double (row B); their rounds/shells on its lip (FRONTIER_LIP)
	["henry_lever", "henry_lever", FRONTIER, Vector2(0.229, 2.05), "gun2", 3.6, "steel", "LEVER RIFLE", ".38 · 10-round tube · lever · LIVE"],
	["double_barrel", "double_barrel", FRONTIER, Vector2(0.2185, 1.42), "gun2", 3.3, "steel", "DOUBLE BARREL", "12 ga · 2 shells · break-open · LIVE"],
	# (xb7a-1116) the CROSSBOW (crossbow.gd — cock the string to the nut, lay an arrow, trigger): it can't hang side-on like a gun (its 1.0 m
	# prod would go through the board), so it LIES FLAT on a wall PEG (XB_PEG), butt to the board, muzzle out to the room, prod along the
	# rack — in the free band between the double's label block (bottom 1.05, engine font) and the lip (0.60). Its labels go BESIDE it on
	# the left (XB_LABEL — the band is 0.19 m over it, a title + subtitle block is 0.28); its arrows stand in a bin on the plinth under the
	# prod's right end (XB_BIN). Guard: harness unit/xb7a_crossbow_unit.gd XH* (+ gn7a GN6 rects: XB_LABEL).
	["crossbow", "crossbow", FRONTIER, XB_SLOT, "crossbow", 3.2, "wood", "CROSSBOW", "cock · load a bolt · LIVE"],
]
const XB_SLOT := Vector2(0.55, 0.80)    ## the crossbow's butt plug on the FRONTIER board (rack frame x, y)
const XB_PEG := Vector3(0.05, 0.03, 0.18)   ## the peg under its butt: size (x, y, out from the board) — ends 2.5 cm before the tickler
const XB_BIN := Vector3(1.0, 0.10, 0.22)    ## the arrow bin on the FRONTIER plinth (rack frame: x, plinth top, out), under the prod's right end
const XB_LABEL := Vector2(-0.55, 0.89)  ## the crossbow's TITLE centre (subtitle 7.5 cm lower): block 0.73–1.01, left of it (x ≤ 0.01)
const XB_ARROWS := 4
## (armorymove-1109, VR-231, Zeke 11-08: "the SONIC-1 station + the cell bench + a spot to test the holster go on the WEAPONS
## side") THE WORKING SONIC-1 STATION (sonic_station.gd: pedestal + gun, the cell bench with a dock per size, the holster
## test spot — fix9cworld: now the ammo crate) stands at the armory's FRONT-RIGHT, in front of the FUTURISTIC wing (AURELION's side) — the training corner's
## mirror (world.gd TRAINING_POS is the front-left). NO firing lane in the armory (zekeanswers-1109, Zeke 11-09: "I can always
## use the same firing range we have for the bow and arrow — it's meant for ALL the ranged weapons"; and no mirror at the
## holster spot: "there is already a mirror in the temple"): the glass bottles live on the SHOOTING RANGE (shooting_range.gd
## BOTTLE_STAND). The rack's sonic cannon (above) and the lobby case copy stay DISPLAY props; only this one carries the RPCs
## (SonicCells.STATION_PATH).
const SONIC_AT := Vector3(7.5, 0, 6.0)             ## my frame (world = ARMORY_POS + this = (7.5, 0, −15)); fires down −Z
var props := {}                  ## id → prop
var sockets := {}                ## id → socket
var racks: Array[Transform3D] = []

func _ready() -> void:
	racks = [Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-WING, 0, -0.4)),       # west, facing +X
		Transform3D(Basis(), Vector3(0, 0, -BACK)),                                    # back, facing +Z
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(WING, 0, -0.4)),             # east, facing −X
		Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(-CORNER_AT, 0, -CORNER_AT)), # (gn7a) FRONTIER: the back-left corner, facing the arm
		Transform3D(Basis(Vector3.UP, -PI * 0.25), Vector3(CORNER_AT, 0, -CORNER_AT))] # (gn7a) MODERN II: the back-right corner, facing the arm
	var held := _take_prefetched(_station_models())   # (headless) the station's models, loaded on workers since the build began
	_build_racks()
	_build_signs()
	for w in WEAPONS: _hook(w)
	if OS.get_environment("IRIS_ARMORY_SYNC") == "1":   # (A/B: the pre-armory-1111 boot — every weapon built right here)
		for w in WEAPONS: _hang(w, load(_model_of(w)))
	else:
		_queue = WEAPONS.duplicate(); _t0 = Time.get_ticks_msec()
		for pp in _pre: _asked[pp] = true                  # (headless) the weapons' prefetched loads: collected in _process
		_pre.clear()
		LoadGate.hold("armory", "armory")
		set_process(true)
	_build_optics()                                  # (s7b-1116) the rail sights on their OPTICS shelf
	_build_attachments()                             # (b9rails-1123) scope / laser / light / 40 mm on the ATTACHMENTS shelf
	_build_accessories()                             # (attach9c-1124) grips / more lasers / the light tiers on the ACCESSORIES shelf
	var mt := Timer.new(); mt.name = "MagWatch"; mt.wait_time = 1.0; mt.autostart = true; mt.timeout.connect(_mag_watch); add_child(mt)   # (g7a) lost mags come back
	if OS.get_environment("IRIS_NO_SONIC") != "1":     # the WORKING SONIC-1 (on the rack: _rack_sonic) + its cell bench + ammo crate (armorymove-1109)
		var sonic := Node3D.new(); sonic.set_script(load("res://scripts/sonic_station.gd")); sonic.name = "SonicStation"
		sonic.position = SONIC_AT; add_child(sonic)
		_rack_sonic(sonic.gun)
	held.clear()

## ---------- the racks: ONE mesh (a surface per look) + one static body of boxes ----------
func _build_racks() -> void:
	var looks := [PBR.mat("wood", 1.0, Color(0.5, 0.36, 0.24)), PBR.mat("metal_brushed", 1.0, Color(0.66, 0.68, 0.7)), _white(), _glow()]
	var stone := PBR.mat("sandstone", 1.5, Color(0.72, 0.68, 0.62))
	looks.append(stone)
	var boxes: Array = []          # [size, xf, look]
	for s in racks.size():                                                          # (gn7a) + the two corner racks
		var R: Transform3D = racks[s]
		var face: int = LOOK_OF[s]
		var rw := rack_w(s)
		boxes.append([Vector3(rw, RACK_H, RACK_T), R * Transform3D(Basis(), Vector3(0, RACK_H * 0.5 + 0.1, -RACK_T * 0.5)), face])
		for sx in [-1, 1]:                                                          # two posts
			boxes.append([Vector3(0.14, RACK_H + 0.3, 0.14), R * Transform3D(Basis(), Vector3(sx * (rw * 0.5 + 0.07), (RACK_H + 0.3) * 0.5, -RACK_T * 0.5)), 4 if face == 0 else face])
		boxes.append([Vector3(rw + 0.3, 0.1, 0.5), R * Transform3D(Basis(), Vector3(0, 0.05, 0.1)), 4])   # the plinth
		if s == FUTURE:                                                             # Aurelion's light trim: top + bottom edge
			for y in [RACK_H + 0.12, 0.12]:
				boxes.append([Vector3(RACK_W, 0.025, 0.02), R * Transform3D(Basis(), Vector3(0, y, 0.01)), 3])
		if s == MODERN:                                                             # a dark steel shelf lip under each row
			for y in [1.38, 0.72]:
				boxes.append([Vector3(RACK_W - 0.2, 0.03, 0.06), R * Transform3D(Basis(), Vector3(0, y, 0.03)), 1])
		if s == MODERN:                                                             # (s7b-1116) the OPTICS shelf on the plinth
			boxes.append([OPTICS_SHELF, R * Transform3D(Basis(), optics_shelf_at()), 1])
			boxes.append([ATT_SHELF, R * Transform3D(Basis(), att_shelf_at()), 1])   # (b9rails-1123) the ATTACHMENTS shelf
		if s == MODERN2:                                                            # (attach9c-1124) the ACCESSORIES shelf
			boxes.append([ACC_SHELF, R * Transform3D(Basis(), acc_shelf_at()), 1])
		if s == FRONTIER:                                                           # (gn7a) one low lip: the lever rifle's rounds + the double's shells
			boxes.append([Vector3(CORNER_W - 0.2, 0.03, 0.06), R * Transform3D(Basis(), Vector3(0, FRONTIER_LIP, 0.03)), 1])
			boxes.append([XB_PEG, R * Transform3D(Basis(), xb_peg_at()), 0])                # (xb7a) the crossbow's wall peg (wood)
			for b in xb_bin_boxes(): boxes.append([b[0], R * Transform3D(Basis(), b[1]), 0])   # (xb7a) its arrow bin
	var sts: Array = []
	for i in looks.size():
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); sts.append(st)
	var body := StaticBody3D.new(); body.name = "Racks"; add_child(body)
	body.set_meta("surface", "wood")
	for b in boxes:
		var bm := BoxMesh.new(); bm.size = b[0]
		var arr := bm.get_mesh_arrays()
		var xf: Transform3D = b[1]
		var st: SurfaceTool = sts[b[2]]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]; var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in idx:
			st.set_normal((xf.basis * n[k]).normalized())
			var wv: Vector3 = xf * v[k]
			st.set_uv(Vector2(uv[k].x * (b[0] as Vector3).x, uv[k].y * (b[0] as Vector3).y))
			st.add_vertex(wv)
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = b[0]; cs.shape = sh; cs.transform = xf; body.add_child(cs)
	var mesh := ArrayMesh.new()
	for i in sts.size():
		var st: SurfaceTool = sts[i]
		MeshTangents.gen(st, "armory._build_racks")
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, looks[i])
	var mi := MeshInstance3D.new(); mi.name = "RackMesh"; mi.mesh = mesh; add_child(mi)
	mi.visibility_range_end = 120.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # renderbudget temple_centre_n: 4 splits × 5 surfaces of shadow draws

func _white() -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.86, 0.87, 0.9); m.roughness = 0.35; m.metallic = 0.1
	return m

func _glow() -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.2, 0.8, 1.0); m.emission_enabled = true
	m.emission = Color(0.25, 0.85, 1.0); m.emission_energy_multiplier = 2.5
	return m

## ---------- signs ----------
func _label(text: String, size: int, col: Color, xf: Transform3D, range_end: float, outline := 10, px := 0.004) -> Label3D:
	var l := Label3D.new(); l.text = text; l.font_size = size; l.pixel_size = px; l.outline_size = outline; TextBoard.board(l)
	l.modulate = col; l.transform = xf; l.visibility_range_end = range_end
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(l)
	return l

func _build_signs() -> void:
	var top := RACK_H + 0.45
	_label("ARMORY", 110, Color(1.0, 0.88, 0.6), racks[MODERN] * Transform3D(Basis(), Vector3(0, top + 0.42, 0.05)), SIGN_RANGE, 16)
	_label("MEDIEVAL", 72, Color(1.0, 0.85, 0.55), racks[MEDIEVAL] * Transform3D(Basis(), Vector3(0, top, 0.05)), SIGN_RANGE)
	_label("MODERN", 72, Color(0.9, 0.92, 0.95), racks[MODERN] * Transform3D(Basis(), Vector3(0, top, 0.05)), SIGN_RANGE)
	_label("FUTURISTIC", 72, Color(0.55, 0.92, 1.0), racks[FUTURE] * Transform3D(Basis(), Vector3(0, top, 0.05)), SIGN_RANGE)
	_label("FRONTIER", 56, Color(1.0, 0.85, 0.55), racks[FRONTIER] * Transform3D(Basis(), Vector3(0, top, 0.05)), SIGN_RANGE)   # (gn7a)
	_label("MODERN II", 56, Color(0.9, 0.92, 0.95), racks[MODERN2] * Transform3D(Basis(), Vector3(0, top, 0.05)), SIGN_RANGE)   # (gn7a)
	# the lore Zeke asked for help remembering (22:12–22:13): who makes what
	for b in BOARD_SIGNS:   # (lb7a) the lore signs come from BOARD_SIGNS (rack_layout measures the same)
		var at: Vector2 = b[4]
		_label(str(b[1]), int(b[2]), Color(0.6, 0.95, 1.0) if str(b[1]).begins_with("AURELION") else Color(0.85, 0.85, 0.88), racks[int(b[0])] * Transform3D(Basis(), Vector3(at.x, at.y, 0.05)), LABEL_RANGE * 2.0, int(b[3]), float(b[5]))
	_build_hints()

## ---------- (w12-1116, list 7A — 7A coverage W2b) HINT CARDS: how each gun class WORKS, on its rack ----------
## Zeke's VR test (11-15): reload / rack / "the shotgun spawns loaded" / the AR's knob were not discoverable. One TextBoard card per
## class at the foot of its rack (rack frame: x across, y up — under every weapon, label, lip and shell row; GUARD: unit/w12_gunui_unit
## H2 keeps every card's words clear of every weapon, label and row on its rack, H3 that every card is a board()ed Label3D).
## [section, centre (x, y), text, font size]
const HINTS := [
	[MODERN, Vector2(0.0, 0.33), "RELOAD  hold B / Y = drop the mag (or pull it out)   ·   RACK  pull the slide / knob back\nPUMP SHOTGUN spawns LOADED, nothing chambered: pump it first   ·   ASSAULT RIFLE knob: RIGHT side\nREVOLVER  tap B / Y = swing the cylinder out   ·   hold = eject   ·   rounds go in at its face", 16],
	[FUTURE, Vector2(-1.15, 0.36), "ENERGY GUNS  no regen: cells from the hip\nRAIL GUN / CANNON  HOLD the trigger to charge", 16],
	[MEDIEVAL, Vector2(-0.6, 0.3), "Take a weapon by its HANDLE  ·  two hands slide on a haft", 16],
	# (lb7a-1116, list 7A) the two corner racks had NO card (i7b's find): the lever, the break action, the crossbow and the GL's barrel were
	# undiscoverable. Every fact checked in code: henry slide_dir throw = eject (down) + feed (up), its load_port x +0.016 (RIGHT side);
	# break + GL are revolver-family (_buttons_step: tap = open / close) and the double also breaks by a hand pushing the barrels DOWN
	# (_slide_step is_break); AK/MP5 modes [semi, auto] (tap = selector, hold ≥ EJECT_HOLD_S = the mag), AK bolt grip x +0.026 (RIGHT),
	# MP5's x −0.025 (front LEFT); DE lock_on_empty; pulse = energy (regen); 40x46_he explode.arm_m 0 (gfmisc-1123: it blows on impact, Zeke 11-23). [5] = pixel size (default 0.004).
	[FRONTIER, Vector2(-0.18, 0.33), "LEVER RIFLE  lever DOWN + back UP = eject + feed  ·  .38s in the RIGHT-side gate\nDOUBLE BARREL  tap B / Y or push the barrels down = open  ·  shells in at the breech\nCROSSBOW  pull the string to the nut  ·  lay a bolt or arrow on the rail  ·  trigger", 16, 0.0026],
	[MODERN2, Vector2(-0.77, 0.36), "AK-47 / MP5  tap B / Y = semi ⇄ auto\nhold B / Y = mag out\nrack: AK handle RIGHT, MP5 front LEFT\nDESERT EAGLE  B / Y = mag out\nlocks open when empty: rack it", 16, 0.0024],
	[MODERN2, Vector2(0.77, 0.36), "PULSE PISTOL  no mag:\na cell from the hip\nGRENADE LAUNCHER\ntap B / Y = break it open\nload at its back  ·  blows on impact", 16, 0.0024],
]
var hint_cards: Array = []          ## (tests) the hint Label3Ds
func _build_hints() -> void:
	for h in HINTS:
		var at: Vector2 = h[1]
		hint_cards.append(_label(str(h[2]), int(h[3]), Color(0.92, 0.95, 1.0), racks[int(h[0])] * Transform3D(Basis(), Vector3(at.x, at.y, 0.06 + 0.003 + TextBoard.DEPTH)), LABEL_RANGE, 4, hint_px(h)))

## ---------- THE WEAPONS ARRIVE AFTER THE BUILD (armory-1111) ----------
## Until 11-11 every weapon was built inside _ready: 15 GLB loads (~2 s) + their instantiate/hull/add (~0.9 s) of SYNC world
## build on every client, server and bot ([voice] ready 13.0 → 15.9 s at the armory merge). Now _ready builds the racks,
## signs, hooks and labels (cheap) and the weapons come in over the next frames: each model is a THREADED load through
## LoadGate (its rules: headless = always open, so the server/bots load all 15 at once on worker threads; a client starts ONE
## job client-wide, only once the cover is WARMING and compiles are quiet, never beside a prewarm draw), then ONE weapon per
## frame is built exactly as before (_hang: same prop.gd, ids, grips, plugs, masses, hooks). The cover waits for them
## (LoadGate.hold "armory" — its text says "armory"). A weapon built after a late-join snapshot arrived gets its row then
## (Props.register → Props._late). IRIS_ARMORY_SYNC=1 = the old boot (A/B).
var _queue: Array = []           ## weapons still to build, in WEAPONS order
var _asked := {}                 ## model path → true: its threaded load was requested (by me)
var _res := {}                   ## model path → PackedScene, loaded and waiting to be built
var _bracket := false            ## (client) I hold a LoadGate draw bracket for the weapon built last frame
var _t0 := -1                    ## ticks msec when _ready queued the weapons (-1 = the sync A/B path)
var built_ms := -1               ## (tests/report) ticks msec when the last weapon was built (-1 = not yet)

## (headless: the server + bots) PREFETCH — world.gd calls this as the world build starts, so the armory's models (the 15
## weapons + the SONIC-1 station's gun, docks and cells: ~1 s of the station's own build) load on worker threads during the
## ~10 s of build before me. LoadGate is always open headless; a client's gate is shut while the cover BUILDS (the compile
## storm), so a client loads them the gated way above (weapons) / synchronously (the station, which carries RPCs at its path).
static var _pre: Array = []      ## model paths requested by prefetch() and not yet taken
static func prefetch() -> void:
	if DisplayServer.get_name() != "headless" or OS.get_environment("IRIS_ARMORY_SYNC") == "1" or not _pre.is_empty(): return
	var paths: Array = _station_models()
	for w in WEAPONS: paths.append(_model_of(w))
	for pp in paths:
		var path := str(pp)
		if path == "" or _pre.has(path) or ResourceLoader.has_cached(path) or not ResourceLoader.exists(path): continue
		if LoadGate.request(path, "", false, "armory") == OK: _pre.append(path)

## the SONIC-1 station's model paths (gun, then each bench dock + cell — sonic_station.gd's own lookups)
static func _station_models() -> Array:
	if OS.get_environment("IRIS_NO_SONIC") == "1": return []
	var out: Array = [SONIC1_GLB]
	var bench: Array = (load("res://scripts/sonic_station.gd") as Script).get_script_constant_map().get("BENCH", [])
	for e in bench:
		for m in [str(SonicCells.dock(str(e[0])).get("model", "")), str(SonicCells.spec(str(e[0])).get("model", ""))]:
			if m != "" and not out.has(m): out.append(m)
	return out

## finish the prefetched loads among paths now (blocks only if one is still loading) → the resources (keep them until used)
static func _take_prefetched(paths: Array) -> Array:
	var got: Array = []
	for pp in paths:
		if not _pre.has(pp): continue
		_pre.erase(pp)
		var r = ResourceLoader.load_threaded_get(pp)
		if r: got.append(r)
	return got

static func _model_of(w: Array) -> String:
	return MODEL.get(w[0], P + w[1] + "/" + w[1] + ".glb")

## every weapon is on its hook (tests: the boot state is complete)
func all_built() -> bool: return _queue.is_empty() and props.size() == WEAPONS.size()

func _process(_d: float) -> void:
	var headless := DisplayServer.get_name() == "headless"
	if _bracket: LoadGate.draw_end(); _bracket = false          # (last frame's new weapon has had its first frame)
	if _queue.is_empty():
		set_process(false); LoadGate.release("armory"); built_ms = Time.get_ticks_msec()
		if _t0 >= 0: print("[armory] %d weapons on their hooks %.1f s after the build (%s the cover)" % [props.size(), (built_ms - _t0) / 1000.0, "headless, no" if DisplayServer.get_name() == "headless" else ("under" if LoadGate._cover_up() else "after")])
		return
	# collect what finished
	for path in _asked.keys():
		if _res.has(path): continue
		var st := ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		var ps = ResourceLoader.load_threaded_get(path) if st == ResourceLoader.THREAD_LOAD_LOADED else null
		_res[path] = ps if ps is PackedScene else load(path)     # (a failed threaded load: the plain load, as before)
		_asked.erase(path)
	# build the next weapon in order, if its model is in (one per frame; a client never beside a threaded mesh load)
	var w: Array = _queue[0]
	var mp := _model_of(w)
	if not _res.has(mp) and not _asked.has(mp) and ResourceLoader.has_cached(mp): _res[mp] = load(mp)   # (SONIC-1: preloaded)
	if _res.has(mp) and (headless or LoadGate.draws_allowed()):
		if not headless: LoadGate.draw_begin(); _bracket = true
		_queue.pop_front(); _hang(w, _res[mp]); _res.erase(mp)
		return
	# start loads: headless all at once (worker threads), a client one at a time when the gate opens. Ask open() ONLY while
	# something is still to request (asking = "loads pending" for the cover)
	var todo: Array = []
	for q in _queue:
		var qp := _model_of(q)
		if not _asked.has(qp) and not _res.has(qp) and not ResourceLoader.has_cached(qp) and not todo.has(qp): todo.append(qp)
	if todo.is_empty(): return
	if headless:
		for qp in todo:
			if LoadGate.request(qp, "", false, "armory") == OK: _asked[qp] = true
			else: _res[qp] = load(qp)
	elif not _in_flight() and LoadGate.open():                  # (todo non-empty: asked only with a queue — load_gate_unit L7)
		if LoadGate.request(todo[0], "", false, "armory") == OK: _asked[todo[0]] = true
		else: _res[todo[0]] = load(todo[0])

## a threaded load of mine, or anyone's (one job client-wide), is still in flight
func _in_flight() -> bool: return not _asked.is_empty() or LoadGate.loading()

func _exit_tree() -> void:                     # (freed mid-build: never leave the gate shut / the cover held)
	if _bracket: LoadGate.draw_end(); _bracket = false
	if not _queue.is_empty(): LoadGate.release("armory")

## ---------- one weapon's hook + labels (built at once) ----------
func _hook(w: Array) -> void:
	var id: String = w[0]; var s: int = w[2]; var slot: Vector2 = w[3]; var kind: String = w[4]
	var R: Transform3D = racks[s]
	var seat: Vector3 = R * Vector3(slot.x, slot.y, HOOK_GAP)
	var sk := Node3D.new(); sk.set_script(load("res://scripts/socket.gd")); sk.name = "Hook_" + id
	sk.tag = "armory"; sk.snap_r = 0.14; sk.pull_n = 15.0
	sk.transform = Transform3D(R.basis * Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), seat)
	add_child(sk); sockets[id] = sk
	# (flicker3-1113, DK-116) the words were at z 0.03 — INSIDE the 6 cm hook rails (front z 0.06) where they cross: now in front
	# of the rails with their card 3 mm proud (zfight Z1)
	# (lb7a-1116) WHERE + HOW BIG come from label_specs (one source: the guard rack_layout() measures exactly these)
	for ls in label_specs(w):
		var at: Vector2 = ls[3]
		_label(str(ls[0]), int(ls[1]), Color(1, 0.95, 0.85) if ls[4] == "title" else Color(0.85, 0.85, 0.85), R * Transform3D(Basis(), Vector3(at.x, at.y, 0.06 + 0.003 + TextBoard.DEPTH)), LABEL_RANGE, int(ls[2]), float(ls[5]))

## ---------- (lb7a-1116, list 7A) THE RACK LAYOUT: one source for where every label sits and how big it is ----------
## The 11-16 find (gn7a): 11 overlaps on the old racks — medieval labels over each other, the sword + mace titles off the rack ends,
## the SMG subtitle past MODERN's edge, the shotgun on the sniper's subtitle. They came from placing labels by hand with no
## measurement. Now _hook / _build_hints / the signs place their words from these tables, and rack_layout() turns EVERY thing on
## every rack (weapon, title, subtitle, hint card, sign, lip, ammo row, mag spot, peg, bin) into a rect in its rack's plane with the
## ENGINE font's real board size (TextBoard.text_size + pads = what refit() draws). GUARD: harness unit/lb7a_labels_unit.gd LB1 —
## nothing overlaps anything on any rack, every board stays on its rack board. Never place a label without going through here.
## The weapon labels are drawn at LABEL_PX (was 0.004 — a 30 px title was a 25 cm-tall board, its subtitle's board sat INSIDE the
## title's, and the medieval/MODERN labels ran into each other and off the racks). Same font_size (same glyph raster: sharper, not
## blurrier); a title's capitals are ~4.6 cm, a subtitle's ~3 cm — they read at 1–3 m. The subtitle's board ABUTS its title's (no overlap).
const LABEL_PX := 0.0022
const LABEL_GAP := 0.02                  ## clear gap between a weapon's lowest point and its title's board
## per-weapon title centre (rack frame) where "under the gun" doesn't fit (default: centred under it, LABEL_GAP below its lowest point)
const LABEL_AT := {"crossbow": XB_LABEL,
	"revolver": Vector2(1.36, 1.12)}   # beside it on the RIGHT: under it the lost-mag spots + its own rounds stand on the lip
## per-weapon [title, subtitle] font sizes (default 30, 20) where the gap is too narrow (keep ≥ 16: still reads at 1 m)
const LABEL_FONT := {}
static func label_below(w: Array) -> float:     ## the y (relative to the slot) of the weapon's lowest point
	var id: String = w[0]; var kind: String = w[4]
	var lo: Vector3 = _extent(id)[0]
	match kind:
		"shield": return -0.351
		_ when id == "sonic_cannon": return -SONIC1_HOOK_Y
	return lo.y
## [[text, font size, outline, centre (rack frame x, y), "title" | "sub", pixel size]] — _hook draws exactly these, rack_layout measures them
static func label_specs(w: Array) -> Array:
	var id: String = w[0]; var slot: Vector2 = w[3]
	var fs: Array = LABEL_FONT.get(id, [30, 20])
	var title := str(w[7]); var sub := str(w[8])
	var th: float = board_rect(title, int(fs[0]), 6, Vector2.ZERO, LABEL_PX).size.y
	var sh: float = board_rect(sub, int(fs[1]), 4, Vector2.ZERO, LABEL_PX).size.y
	var at: Vector2 = LABEL_AT.get(id, slot + Vector2(0, label_below(w) - LABEL_GAP - th * 0.5))
	return [[title, int(fs[0]), 6, at, "title", LABEL_PX], [sub, int(fs[1]), 4, at - Vector2(0, (th + sh) * 0.5), "sub", LABEL_PX]]
## a board()ed Label3D's whole board in its rack plane, centred on `at` (centre-aligned, as _label makes them): text + TextBoard pads
static func board_rect(text: String, size: int, outline: int, at: Vector2, px := 0.004) -> Rect2:
	var l := Label3D.new(); TextBoard.exempt(l, "measure"); l.text = text; l.font_size = size; l.pixel_size = px; l.outline_size = outline
	var sz: Vector2 = TextBoard.text_size(l); var full: Vector2 = sz + TextBoard.pads(l, sz) * 2.0
	l.free()
	return Rect2(at - full * 0.5, full)
## the in-board lore signs (on a rack's face, not the section signs over the top): [section, text, size, outline, centre, pixel size]
## (lb7a: at 0.004 the AURELION sign's 26 cm board ran into the sonic cannon's + laser rifle's labels and HEAVY ARMS sat on the cannon's top)
const BOARD_SIGNS := [[FUTURE, "AURELION — sound & light", 34, 6, Vector2(0.95, 0.22), 0.0028], [FUTURE, "HEAVY ARMS — military contract", 34, 6, Vector2(0, 2.02), 0.0028]]
const SHELL_CARD := "12 GA SHELLS — push one up into the port under the gun"
const SHELL_CARD_PX := 0.0028             ## (lb7a) was 0.004: its 2 m board crossed the SERVICE PISTOL's subtitle
static func shell_card_at() -> Vector2: return Vector2(SHELL_ROW.x + SHELL_ROW.y * (SHELLS - 1) * 0.5, SHELL_LIP_TOP - 0.15)
const BOARD_Z := Vector2(0.06, 0.075)     ## a weapon label / card board's depth out of the rack board (its card 3 mm proud of the 6 cm rails)
## EVERYTHING on the racks: [section, name, kind, Rect2 (rack frame: x across, y up), depth (z from, to: out of the board)]. kind: gun ·
## title · sub · card · sign · lip · row (loose ammo / mags standing on a lip) · peg · plinth (stands on the plinth in front of the board:
## no board-bounds check). Two things clash only when their rects AND their depths overlap (the crossbow's prod lies 0.45 m out, the
## arrows in its bin stand 0.13–0.31 m out under it: different places, one picture).
static func rack_layout() -> Array:
	var out: Array = []
	var Sh = load("res://scripts/firearm_shell.gd")
	for w in WEAPONS:
		var id: String = w[0]; var s: int = w[2]; var slot: Vector2 = w[3]; var kind: String = w[4]
		var ext := _extent(id); var lo: Vector3 = ext[0]; var hi: Vector3 = ext[1]
		if kind == "crossbow":   # lies flat, butt on the board: the stock column (full depth) + the prod (out at the muzzle end, full width)
			var dep: float = hi.z - lo.z
			out.append([s, id, "gun", Rect2(slot.x - 0.05, slot.y + lo.y, 0.10, hi.y - lo.y), Vector2(0, dep)])
			out.append([s, id, "gun", Rect2(slot.x + lo.x, slot.y + lo.y, hi.x - lo.x, hi.y - lo.y), Vector2(hi.z - crossbow_prod_back(), dep)])
		elif kind in ["gun1", "gun2"] and id != "sonic_cannon":   # muzzle-left: its z along the rack, its x = depth
			out.append([s, id, "gun", Rect2(slot + Vector2(lo.z, lo.y), Vector2(hi.z - lo.z, hi.y - lo.y)), Vector2(HOOK_GAP, HOOK_GAP + hi.x - lo.x)])
		elif id == "sonic_cannon":
			out.append([s, id, "gun", Rect2(slot + Vector2(lo.x, lo.y - SONIC1_HOOK_Y), Vector2(hi.x - lo.x, hi.y - lo.y)), Vector2(HOOK_GAP, HOOK_GAP + hi.z - lo.z)])
		else:                    # blades / hafts / shield hang tip-up, flat to the board
			out.append([s, id, "gun", Rect2(slot + Vector2(lo.x, lo.y), Vector2(hi.x - lo.x, hi.y - lo.y)), Vector2(HOOK_GAP, HOOK_GAP + hi.z - lo.z)])
		for ls in label_specs(w): out.append([s, id, str(ls[4]), board_rect(str(ls[0]), int(ls[1]), int(ls[2]), ls[3], float(ls[5])), BOARD_Z])
	for h in HINTS: out.append([int(h[0]), "hint " + str(h[2]).substr(0, 12), "card", board_rect(str(h[2]), int(h[3]), 4, h[1], hint_px(h)), BOARD_Z])
	for b in BOARD_SIGNS: out.append([int(b[0]), str(b[1]), "sign", board_rect(str(b[1]), int(b[2]), int(b[3]), b[4], float(b[5])), Vector2(0.04, 0.06)])
	out.append([MODERN, "shell card", "card", board_rect(SHELL_CARD, 22, 6, shell_card_at(), SHELL_CARD_PX), BOARD_Z])
	for y in [1.38, 0.72]: out.append([MODERN, "lip %.2f" % y, "lip", Rect2(-(RACK_W - 0.2) * 0.5, y - 0.015, RACK_W - 0.2, 0.03), Vector2(0, 0.06)])
	out.append([FRONTIER, "lip", "lip", Rect2(-(CORNER_W - 0.2) * 0.5, FRONTIER_LIP - 0.015, CORNER_W - 0.2, 0.03), Vector2(0, 0.06)])
	var sl: float = Sh.LEN
	out.append([MODERN, "shell row", "row", Rect2(SHELL_ROW.x - 0.012, SHELL_LIP_TOP, SHELL_ROW.y * (SHELLS - 1) + 0.024, sl + 0.002), Vector2(0.01, 0.05)])
	out.append([MODERN, "speed loaders", "row", Rect2(LOADER_X - 0.02, SHELL_LIP_TOP, LOADER_STEP * (LOADERS - 1) + 0.04, float(Sh.KINDS["speedloader_38"].len) + 0.002), Vector2(0.01, 0.05)])   # (guns8e2)
	out.append([MODERN, "round row", "row", Rect2(REV_ROW.x - 0.008, SHELL_LIP_TOP, REV_ROW.y * (REV_ROUNDS - 1) + 0.016, float(Sh.KINDS["round_38"].len) + 0.002), Vector2(0.02, 0.04)])
	for m in MAG_SPOTS: out.append([MODERN, str(m), "row", Rect2(float(MAG_SPOTS[m]) - 0.03, SHELL_LIP_TOP, 0.06, 0.2), Vector2(0.01, 0.07)])   # a mag on the lip: ≤ 6 cm long, ≤ 20 cm tall
	for a in [["henry rounds", "round_38", HENRY_ROW, 6, FRONTIER_LIP + 0.015, FRONTIER], ["double shells", "shell_12ga", DBL_ROW, 4, FRONTIER_LIP + 0.015, FRONTIER],
			["grenades", "grenade_40", GL_ROW, 3, 0.1, MODERN2]]:
		var row: Vector3 = a[2]; var ln: float = float(Sh.KINDS[a[1]].len) if Sh.KINDS.has(a[1]) else 0.1
		var pl: bool = row.z > 0.5
		out.append([a[5], a[0], "plinth" if pl else "row", Rect2(row.x - 0.025, float(a[4]), row.y * (int(a[3]) - 1) + 0.05, ln + 0.002), Vector2(0.17, 0.23) if pl else Vector2(0.01, 0.05)])
	# (s7b-1116) the OPTICS shelf on the MODERN plinth + each sight standing on it + its label on the shelf's front edge
	var sa := optics_shelf_at()
	out.append([MODERN, "optics shelf", "plinth", Rect2(sa.x - OPTICS_SHELF.x * 0.5, sa.y - OPTICS_SHELF.y * 0.5, OPTICS_SHELF.x, OPTICS_SHELF.y), Vector2(sa.z - OPTICS_SHELF.z * 0.5, sa.z + OPTICS_SHELF.z * 0.5)])
	var GS = load("res://scripts/gun_sight.gd")
	for k in GS.ORDER.size():
		var b: Array = GS.KINDS[GS.ORDER[k]].body; var at := optics_sight_at(k)
		out.append([MODERN, "sight " + str(GS.ORDER[k]), "plinth", Rect2(at.x + (b[0] as Vector3).x, at.y + (b[0] as Vector3).y, (b[1] as Vector3).x - (b[0] as Vector3).x, (b[1] as Vector3).y - (b[0] as Vector3).y),
			Vector2(at.z + (b[0] as Vector3).z, at.z + (b[1] as Vector3).z)])
	out.append([MODERN, "optics label", "plinth", board_rect(OPTICS_LABEL, 20, 4, Vector2(sa.x, sa.y), OPTICS_LABEL_PX), Vector2(sa.z + OPTICS_SHELF.z * 0.5 + 0.001, sa.z + OPTICS_SHELF.z * 0.5 + 0.004)])
	# (b9rails-1123) the ATTACHMENTS shelf + each attachment + its label
	var ta := att_shelf_at()
	out.append([MODERN, "attachments shelf", "plinth", Rect2(ta.x - ATT_SHELF.x * 0.5, ta.y - ATT_SHELF.y * 0.5, ATT_SHELF.x, ATT_SHELF.y), Vector2(ta.z - ATT_SHELF.z * 0.5, ta.z + ATT_SHELF.z * 0.5)])
	for k in GS.SHELF_B9.size():
		var b: Array = GS.KINDS_B9[GS.SHELF_B9[k]].body; var at := att_at(k)
		out.append([MODERN, "attachment " + str(GS.SHELF_B9[k]), "plinth", Rect2(at.x + (b[0] as Vector3).x, at.y + (b[0] as Vector3).y, (b[1] as Vector3).x - (b[0] as Vector3).x, (b[1] as Vector3).y - (b[0] as Vector3).y),
			Vector2(at.z + (b[0] as Vector3).z, at.z + (b[1] as Vector3).z)])
	# (attach9c-1124) the ACCESSORIES shelf on the MODERN II plinth + each grip / laser / light + its label
	var ca := acc_shelf_at()
	out.append([MODERN2, "accessories shelf", "plinth", Rect2(ca.x - ACC_SHELF.x * 0.5, ca.y - ACC_SHELF.y * 0.5, ACC_SHELF.x, ACC_SHELF.y), Vector2(ca.z - ACC_SHELF.z * 0.5, ca.z + ACC_SHELF.z * 0.5)])
	for k in GS.SHELF_ACC.size():
		var b: Array = GS.KINDS_B9[GS.SHELF_ACC[k]].body; var at := acc_at(k)
		out.append([MODERN2, "accessory " + str(GS.SHELF_ACC[k]), "plinth", Rect2(at.x + (b[0] as Vector3).x, at.y + (b[0] as Vector3).y, (b[1] as Vector3).x - (b[0] as Vector3).x, (b[1] as Vector3).y - (b[0] as Vector3).y),
			Vector2(at.z + (b[0] as Vector3).z, at.z + (b[1] as Vector3).z)])
	out.append([MODERN2, "accessories label", "plinth", board_rect(ACC_LABEL, 20, 4, Vector2(ca.x, ca.y), OPTICS_LABEL_PX), Vector2(ca.z + ACC_SHELF.z * 0.5 + 0.001, ca.z + ACC_SHELF.z * 0.5 + 0.004)])
	out.append([MODERN, "attachments label", "plinth", board_rect(ATT_LABEL, 20, 4, Vector2(ta.x, ta.y), OPTICS_LABEL_PX), Vector2(ta.z + ATT_SHELF.z * 0.5 + 0.001, ta.z + ATT_SHELF.z * 0.5 + 0.004)])
	var pa := xb_peg_at()
	out.append([FRONTIER, "crossbow peg", "peg", Rect2(pa.x - XB_PEG.x * 0.5, pa.y - XB_PEG.y * 0.5, XB_PEG.x, XB_PEG.y), Vector2(0, XB_PEG.z)])
	out.append([FRONTIER, "bolt bin", "plinth", Rect2(XB_BIN.x - 0.12, XB_BIN.y, 0.24, maxf(0.24, 0.02 + XB_BOLT_LEN + 0.003)), Vector2(XB_BIN.z - 0.09, XB_BIN.z + 0.09)])   # the bin + its bolts standing nock-up
	return out
static func crossbow_prod_back() -> float: return -0.18    ## crossbow frame z of the prod's back edge (its tips' nocks at z −0.222, crossbow.gd TIP_L)
static func hint_px(h: Array) -> float: return float(h[4]) if h.size() > 4 else 0.004
## (tests) every clash on the racks: two things overlapping by > 5 mm in the rack plane AND in depth, or a board / weapon off its rack
## board. Allowed by design (named here, nothing else): the crossbow lies ON its peg; ammo/mags stand ON their lip; a label/card board
## may cross IN FRONT of a steel lip (the lip's front is z 0.06, every board is ≥ 3 mm proud of it — the lip is the rack, not a thing on it).
static func layout_clashes(items := []) -> Array:
	if items.is_empty(): items = rack_layout()
	var bad: Array = []
	for i in items.size():
		var a: Array = items[i]; var r: Rect2 = a[3]
		var hw := rack_w(int(a[0])) * 0.5
		if a[2] != "plinth" and (r.position.x < -hw - 0.005 or r.end.x > hw + 0.005 or r.position.y < 0.1 - 0.005 or r.end.y > 0.1 + RACK_H + 0.005):
			bad.append("%s %s off the %s board (x ±%.2f, y 0.10–%.2f): %s" % [a[1], a[2], SECTION_NAMES[a[0]], hw, 0.1 + RACK_H, r])
		for j in range(i + 1, items.size()):
			var b: Array = items[j]
			if a[0] != b[0]: continue
			if a[1] == b[1] and a[2] == "gun" and b[2] == "gun": continue                    # (the crossbow's stock + prod: one body)
			if (a[1] == "crossbow" and b[2] == "peg") or (b[1] == "crossbow" and a[2] == "peg"): continue
			if (a[2] == "row" and b[2] == "lip") or (a[2] == "lip" and b[2] == "row"): continue
			if (a[2] == "lip" and b[2] in ["title", "sub", "card"]) or (b[2] == "lip" and a[2] in ["title", "sub", "card"]): continue
			var da: Vector2 = a[4]; var db: Vector2 = b[4]
			if minf(da.y, db.y) - maxf(da.x, db.x) <= 0.002: continue
			var ov: Rect2 = r.intersection(b[3])
			if ov.size.x > 0.005 and ov.size.y > 0.005: bad.append("%s: %s.%s × %s.%s %.3f×%.3f" % [SECTION_NAMES[a[0]], a[1], a[2], b[1], b[2], ov.size.x, ov.size.y])
	return bad

## (tests: harness armory.py AR-LB) the LIVE check: every board()ed Label3D I built on a rack face, measured from its real transform +
## the engine font, must be one of rack_layout()'s rects (± 2 mm) — the builder can't drift from what the guard measures — and the
## layout must have no clash. → {n, matched, unmatched: [text, rack, rect], clashes}
func label_report() -> Dictionary:
	var items := rack_layout()
	var want: Array = items.filter(func(it): return it[2] in ["title", "sub", "card", "sign"])
	var n := 0; var matched := 0; var unmatched := []
	for l in get_children():
		if not (l is Label3D): continue
		var lb := l as Label3D
		var best := -1
		for s in racks.size():
			var loc: Vector3 = racks[s].affine_inverse() * lb.transform.origin
			if loc.z < 0.0 or loc.z > 0.1 or absf(loc.x) > rack_w(s) * 0.5 + 0.3 or loc.y > RACK_H + 0.2: continue   # (not on this face: the section signs ride over the top)
			best = s
			var sz: Vector2 = TextBoard.text_size(lb); var full: Vector2 = sz + TextBoard.pads(lb, sz) * 2.0
			var r := Rect2(Vector2(loc.x, loc.y) - full * 0.5, full)
			n += 1
			var ok := false
			for it in want:
				if int(it[0]) != s: continue
				var w: Rect2 = it[3]
				if w.position.distance_to(r.position) < 0.002 and w.size.distance_to(r.size) < 0.002: ok = true; break
			if ok: matched += 1
			else: unmatched.append([lb.text.substr(0, 40), SECTION_NAMES[s], r])
			break
	return {"n": n, "want": want.size(), "matched": matched, "unmatched": unmatched, "clashes": layout_clashes(items)}

## (fix9cworld-1126, Zeke VR 11-26 14:14 "remove the SONIC-1 pedestal display — Sonic-1 is already in the armory") the station's
## WORKING SONIC-1 hangs on the FUTURISTIC rack's SONIC slot (no pedestal, no grab-only copy there) — the old copy's plug + pose
func _rack_sonic(g: RigidBody3D) -> void:
	var w: Array = WEAPONS.filter(func(e): return e[0] == "sonic_cannon")[0]
	var R: Transform3D = racks[w[2]]; var slot: Vector2 = w[3]
	var at := Vector3(0, SONIC1_HOOK_Y, (_extent("sonic_cannon")[0] as Vector3).z)
	g.set_meta("plug_tag", "armory"); g.set_meta("plugs", [{"at": at, "dir": Vector3.FORWARD}])
	g.global_transform = global_transform * Transform3D(R.basis, R * Vector3(slot.x, slot.y, HOOK_GAP) - R.basis * at)
	g.set_meta("home", g.global_transform); g.set_meta("sonic_home", g.global_position)   # Props' reset home + the station's "carried away" range
	props["sonic_cannon"] = g
	var sk = sockets.get("sonic_cannon")
	if sk and not (sk._cands as Array).has(g): sk._cands.append(g)

## ---------- one weapon on its hook (ps = its model, already loaded: prop.gd's load() finds it in the cache) ----------
func _hang(w: Array, ps: Resource) -> void:
	var id: String = w[0]; var s: int = w[2]; var slot: Vector2 = w[3]; var kind: String = w[4]
	if id == "sonic_cannon" and OS.get_environment("IRIS_NO_SONIC") != "1": return   # the station's working gun hangs there (_rack_sonic)
	var R: Transform3D = racks[s]
	var p := RigidBody3D.new()
	# (guns6b/shotgun6b/rifle6b-1114, x7a-1115) every WORKING gun is firearm.gd, configured by its LAYOUT id (FIREARM)
	if FIREARM.has(id): p.set_script(load("res://scripts/firearm.gd")); p.configure("armory_" + id, str(FIREARM[id]))
	elif id == "proto_laser": p.set_script(load("res://scripts/laser_gun.gd"))
	elif kind == "crossbow": p.set_script(load("res://scripts/crossbow.gd"))         # (xb7a) its own mechanism, the bow's arrows
	else: p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = "armory_" + id; p.model_path = _model_of(w); p.material_name = w[6]; p.mass_kg = w[5]
	p.set("mass_why", "the real weapon's published mass (armory table) — hollow/thin: its hull and drawn shell wrap air, a solid block of %s would be far heavier" % w[6])
	p.set_meta("model_res", ps)                            # (keeps it cached until prop.gd has instantiated it)
	p.continuous_cd = true
	p.set_meta("weapon", true)
	# (b7a_botsight-1116, 7A §8) what Iris's bot reads (bot_sight.gd): "arming sword" · "14th-c. style · 95 cm" · melee
	p.set_meta("label", str(w[7])); p.set_meta("desc", str(w[8]))
	p.set_meta("sight_kind", {"gun1": "gun", "gun2": "gun", "crossbow": "gun", "shield": "shield"}.get(kind, "melee"))
	# (damage6a-1114) how it hits as a club (damage.gd BLUNT): guns pistol-whip / rifle-butt at BONELAB's gun threshold, the mace
	# is melee ×2, blades/axes hit melee with their blunt side (their stabs/cuts are pierce.gd), the shield bashes
	p.set_meta("blunt", {"gun1": "gun", "gun2": "gun", "crossbow": "gun", "shield": "shield", "blade": "blade"}.get(kind, "mace" if id == "mace" else "haft"))
	# (melee6b-1114) MEDIEVAL hand weapons take B&S MECHANICS (melee.gd): the mace's flanged head is a Mace damager, its haft a
	# Handle. (melee2-1114) the rack's sword, dagger and axe get their REAL damagers (SHARP below: point / edges / bit) + a
	# blunt hilt / haft / poll — they stab and cut instead of hitting as one handle
	if kind in ["blade", "haft"]:
		p.set_meta("melee", "mace" if id == "mace" else ("handle_heavy" if id == "sword" else "handle"))
		if id == "mace": p.set_meta("melee_zones", [{"cls": "mace", "from": Vector3(0, 0.44, 0), "to": Vector3(0, 0.62, 0), "r": 0.09},
			{"cls": "handle", "from": Vector3(0, -0.07, 0), "to": Vector3(0, 0.44, 0), "r": 0.04}])
		if SHARP.has(id): _sharpen(p, id)
	p.set_meta("plug_tag", "armory")
	var hang := Basis()                                     # blades/hafts/shield: tip up, face out (+Z)
	var plug := {"at": Vector3.ZERO, "dir": Vector3.FORWARD}
	var ext := _extent(id)                                  # [aabb min, aabb max] in the weapon's frame (build meta)
	match kind:
		"blade", "haft":
			plug = {"at": Vector3(0, 0, (ext[0] as Vector3).z), "dir": Vector3.FORWARD}
			p.grips = melee_grips(id)                       # (7A) one table for the rack + the tests (melee_grips below)
			p.grip_only = true                              # (w12-1116, 7A) taken ONLY on its handle (blade/head refused); both hands share the line handle (prop.shared_grip)
			if kind == "haft":
				p.com_local = Vector3(0, (ext[1] as Vector3).y * 0.72, 0)            # the head end is the heavy end
			else:
				p.com_local = Vector3(0, 0.12 if id == "sword" else 0.05, 0)         # a blade balances just past the guard
		"shield":
			plug = {"at": Vector3.ZERO, "dir": Vector3.FORWARD}                       # the back rim centre
			p.bounce = 0.0; p.set("material_why", "shield: ZERO bounce (Zeke's training notes 10-24: a shield deadens a blow)")
			p.grips = [{"at": Vector3(0, 0, 0.05), "curl": Vector2(0.95, 0.85), "reach": 0.18}]
		_ when id == "sonic_cannon":                        # (integ5-1108) ZEKE's SONIC-1 (props/sonic_cannon, sonic_gun.gd's frame:
			# origin bottom-centre, the dish = muzzle at −X, the AURELION side +Z) — already muzzle-left with its side to the room,
			# so no turn; its back face plugs onto the hook at mid-height; the working station copy's two grips (sonic_gun.gd, Armory/SonicStation)
			plug = {"at": Vector3(0, SONIC1_HOOK_Y, (ext[0] as Vector3).z), "dir": Vector3.FORWARD}
			p.grips = SONIC1.GRIPS.duplicate(true)
			p.grip_only = true                              # (g7a-1115) the rack copy takes the same grip-only rule as the working one
		"crossbow":                                         # (xb7a) flat on its peg: butt INTO the board (+Z → rack −Z), muzzle out to the
			hang = Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3(0, 0, -1))   # room, up stays up (a 180° turn about Y); plugs by the butt
			plug = {"at": xb_plug(), "dir": Vector3.BACK}
		_ when FIREARM.has(id):                             # (guns6b-1114 / shotgun6b-1114 / x7a-1115) the working guns: hung like the others, THEIR grips (+ slide / pump)
			hang = Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(1, 0, 0))
			plug = {"at": Vector3((ext[1] as Vector3).x, 0, 0), "dir": Vector3.RIGHT}
		_:                                                  # guns: left side faces the room, muzzle to the viewer's left
			hang = Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(1, 0, 0))
			plug = {"at": Vector3((ext[1] as Vector3).x, 0, 0), "dir": Vector3.RIGHT}
			p.grips = [{"at": Vector3.ZERO, "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.94, -0.34).normalized(), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"}]
			p.grip_only = true                              # (g7a-1115) SONIC-1's grip rule: taken ONLY at its grip, snapped into the fist (LP-1)
			if id == "proto_laser": p.grips = load("res://scripts/laser_gun.gd").GRIPS.duplicate(true)
			if kind == "gun2":
				p.grips.append({"at": _fore(id), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "reach": 0.25, "pose": "rifle_fore"})
	p.set_meta("plugs", [plug])
	var seat: Vector3 = R * Vector3(slot.x, slot.y, HOOK_GAP)    # the hook (_hook): a socket on the rack face
	var b: Basis = R.basis * hang
	p.transform = Transform3D(b, seat - b * (plug.at as Vector3))
	add_child(p); Props.register(p); props[id] = p
	p.remove_meta("model_res")
	if id == "pistol": _load_mag(p)
	if id == "rifle": rifle_mag = _seat_mag(p, "armory_rifle_mag", "ar_30")       # (rifle6b) 30 in, NOTHING chambered: charge it first
	if id == "sniper": sniper_mag = _seat_mag(p, "armory_sniper_mag", "bolt_5")   # (rifle6b) 5 in, nothing chambered: work the bolt first
	if id == "shotgun": _load_shells(p)
	if id == "smg": smg_mag = _seat_mag(p, "armory_smg_mag", "smg_32")             # (x7a) 32 in, NOTHING chambered: charge it first
	if id == "revolver": _load_revolver(p)                                         # (x7a) six in the cylinder + six loose rounds on the lip
	if id == "ak47": ak_mag = _seat_mag(p, "armory_ak47_mag", "ak_30")             # (gn7a) loaded, NOTHING chambered: rack it first
	if id == "mp5": mp5_mag = _seat_mag(p, "armory_mp5_mag", "mp5_30")
	if id == "desert_eagle": deagle_mag = _seat_mag(p, "armory_desert_eagle_mag", "deagle_8")
	if id == "m16a4": m16_mag = _seat_mag(p, "armory_m16a4_mag", "m16_30")          # (b9rails) loaded, NOTHING chambered: charge it first
	if id == "henry_lever": _load_henry(p)                                         # (gn7a) a full tube, nothing chambered + 6 loose .38s on the FRONTIER lip
	if id == "double_barrel": _load_break(p, 2, "shell_12ga", "armory_dbl_shell_%d", FRONTIER, DBL_ROW, 4)   # (gn7a) both barrels loaded, closed + 4 shells
	if id == "grenade_launcher": _load_break(p, 1, "grenade_40", "armory_grenade_%d", MODERN2, GL_ROW, 3)   # (gn7a) one in, closed + 3 grenades on the plinth
	if id == "crossbow": _xb_bin()                                                 # (xb7a) uncocked, empty + XB_ARROWS arrows in a bin
	# (armory-1111) its hook sees it on the NEXT physics tick (socket.gd rescans Props only once a second: a weapon built
	# between scans hung free, fell out of snap_r and lay on the floor — armory.py AR1). The sync build registered every weapon
	# before the first scan, so this is the same first-tick snap as before.
	var sk = sockets.get(id)
	if sk and not (sk._cands as Array).has(p): sk._cands.append(p)
	for m in p.find_children("*", "GeometryInstance3D", true, false):
		var g := m as GeometryInstance3D
		g.visibility_range_end = WEAPON_RANGE; g.visibility_range_end_margin = 1.0
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## ---------- (xb7a-1116) the crossbow's peg, plug, labels and arrow bin (rack frame: x across, y up, z out of the board) ----------
const XB_STOCK_UNDER_BUTT := 0.0049     ## the stock's lowest point over the peg's depth (crossbow frame y; measured on props/crossbow)
static func xb_plug() -> Vector3: return Vector3(0, 0, (EXT["crossbow"][1] as Vector3).z)   ## the butt's back face, on the bore line's height
static func xb_peg_at() -> Vector3:     ## the peg's centre: its top 2 mm under the stock (+ 1 mm under its collider), from the board out to XB_PEG.z
	return Vector3(XB_SLOT.x, XB_SLOT.y + XB_STOCK_UNDER_BUTT - 0.002 - XB_PEG.y * 0.5, XB_PEG.z * 0.5)
static func xb_bin_boxes() -> Array:    ## [size, centre]: base + 4 walls (the range's bin, _arrow_bin), on the FRONTIER plinth
	var at := XB_BIN
	return [[Vector3(0.24, 0.02, 0.18), at + Vector3(0, 0.01, 0)], [Vector3(0.24, 0.24, 0.015), at + Vector3(0, 0.12, -0.09)],
		[Vector3(0.24, 0.24, 0.015), at + Vector3(0, 0.12, 0.09)], [Vector3(0.015, 0.24, 0.18), at + Vector3(-0.12, 0.12, 0)],
		[Vector3(0.015, 0.24, 0.18), at + Vector3(0.12, 0.12, 0)]]
static func xb_arrow_at(k: int) -> Vector3:   ## BOLT k (lb7a: the bin holds the crossbow's bolts) standing nock-up in the bin, rack frame
	return XB_BIN + Vector3(-0.08 + (k % 4) * 0.053, 0.02 + XB_BOLT_LEN * 0.5 + 0.003, -0.05 + (k / 4) * 0.05)
const XB_BOLT_LEN := 0.38                ## arrow_item.BOLT_LEN
## (tests: xb7a XH) the crossbow on its peg, in the FRONTIER rack frame: its look's AABB (min/max), the gap to the board face (z), the peg
## top's gap under the stock, and its arrows
func xb_report() -> Dictionary:
	var xb = props.get("crossbow")
	if xb == null: return {"ok": false}
	var R: Transform3D = global_transform * racks[FRONTIER]
	var st: Dictionary = xb.state()
	var mn := Vector3(INF, INF, INF); var mx := -mn
	var lo := Vector3(st.aabb_min[0], st.aabb_min[1], st.aabb_min[2]); var hi := Vector3(st.aabb_max[0], st.aabb_max[1], st.aabb_max[2])
	for k in 8:
		var c := Vector3(hi.x if k & 1 else lo.x, hi.y if k & 2 else lo.y, hi.z if k & 4 else lo.z)
		var r: Vector3 = R.affine_inverse() * (xb.global_transform * c)
		mn = mn.min(r); mx = mx.max(r)
	var arrows := []
	for a in xb_arrows: if is_instance_valid(a): arrows.append({"id": a.prop_id, "stashed": a.stashed, "at": [a.global_position.x, a.global_position.y, a.global_position.z]})
	return {"ok": true, "min": [mn.x, mn.y, mn.z], "max": [mx.x, mx.y, mx.z], "docked": xb.docked, "arrows": arrows,
		"peg_top": xb_peg_at().y + XB_PEG.y * 0.5, "stock_under_butt": XB_SLOT.y + XB_STOCK_UNDER_BUTT}
var xb_arrows: Array = []
func _xb_bin() -> void:
	var R: Transform3D = racks[FRONTIER]
	for k in XB_ARROWS:
		var a := RigidBody3D.new(); a.set_script(load("res://scripts/arrow_item.gd")); a.prop_id = "armory_xb_bolt_%d" % k
		a.as_bolt()                                                     # (lb7a-1116) the crossbow's own short BOLTS (the rail takes arrows too)
		a.transform = R * Transform3D(Basis(), xb_arrow_at(k))
		a.set_meta("propsettle_exempt", "arrow_bin (the range's bin, Zeke 11-12 keep as is): arrows stand on their points and lean")
		add_child(a); Props.register(a)
		a.home = a.global_transform
		xb_arrows.append(a)

## (guns6b-1114) the working pistol comes with its MAGAZINE seated (8 rounds, NOTHING chambered: rack the slide first — BONELAB)
const MAG_ID := "armory_pistol_mag"
var pistol_mag: Node = null
func _load_mag(g) -> void:
	pistol_mag = _seat_mag(g, MAG_ID, "service_8")

## (rifle6b-1114) any working gun's magazine, seated in its magwell (the same path as the pistol's)
var rifle_mag: Node = null
var sniper_mag: Node = null
var smg_mag: Node = null                 ## (x7a)
var ak_mag: Node = null                  ## (gn7a)
var mp5_mag: Node = null                 ## (gn7a)
var deagle_mag: Node = null              ## (gn7a)
var m16_mag: Node = null                 ## (b9rails-1123)

## (x7a-1115) the REVOLVER comes loaded (six .38s in the cylinder, closed — a revolver is always "chambered") + six loose rounds stand
## on the MODERN rack's lower lip (REV_ROW, right of the shells), the shotgun shells' way: a round loaded goes back to its spot.
const REV_ROUNDS := 6
const REV_ROW := Vector2(0.25, 0.035)            ## x of the first round on the MODERN rack face, step (m)
var rev_rounds: Array = []
func _load_revolver(g) -> void:
	g.mech.open_cylinder(true)
	for k in REV_ROUNDS: g.mech.load_shell()
	g.mech.open_cylinder(false); g.mech.events.clear()
	var Sh = load("res://scripts/firearm_shell.gd")
	var R: Transform3D = racks[MODERN]
	var ln: float = float(Sh.KINDS["round_38"].len)
	for k in REV_ROUNDS:
		var s := RigidBody3D.new(); s.set_script(Sh); s.configure("armory_round38_%d" % k, "round_38")
		s.continuous_cd = true
		s.transform = R * Transform3D(Basis(), Vector3(REV_ROW.x + REV_ROW.y * k, SHELL_LIP_TOP + ln * 0.5 + 0.002, 0.03))
		add_child(s); Props.register(s); rev_rounds.append(s)
		s.home = s.global_transform
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
	# (guns8e2-1121, Zeke 11-21 Q7) + two SPEED LOADERS (6 rounds each) on the lip right of the round row: one at the OPEN cylinder fills
	# every empty chamber at once; it goes back to its spot like the rounds (firearm_shell.gd SPEED_LOADER)
	var lr: float = float(Sh.KINDS[Sh.SPEED_LOADER].len)
	for k in LOADERS:
		var q := RigidBody3D.new(); q.set_script(Sh); q.configure("armory_speedloader_%d" % k, Sh.SPEED_LOADER)
		q.continuous_cd = true
		q.transform = R * Transform3D(Basis(), Vector3(LOADER_X + LOADER_STEP * k, SHELL_LIP_TOP + lr * 0.5 + 0.002, 0.03))
		add_child(q); Props.register(q); speed_loaders.append(q)
		q.home = q.global_transform; q.set_meta("home", q.global_transform)
		for gi in q.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
const LOADERS := 2
const LOADER_X := 0.47                           ## (guns8e2) the first speed loader's x on the MODERN lip (the round row ends at 0.433, the pistol mag starts 0.59)
const LOADER_STEP := 0.06
var speed_loaders: Array = []
## ═══ (gn7a-1116) the new guns' boot loads + their LOOSE AMMO (firearm_shell.gd tokens: a loaded one goes back to its spot) ═══
const HENRY_ROW := Vector3(-0.95, 0.035, 0.0)    ## FRONTIER lip: x of the first .38, step, (unused) — 6 rounds
const DBL_ROW := Vector3(0.55, 0.045, 0.0)       ## FRONTIER lip: x of the first 12 ga shell, step — 4 shells
const GL_ROW := Vector3(0.75, 0.10, 1.0)         ## MODERN II plinth: x of the first grenade, step, z flag 1 = on the PLINTH (top y 0.1, 20 cm out)
var ammo_rows := {}                              ## (tests) gun id -> [tokens]
func _load_henry(g) -> void:
	for k in int(g.mech.capacity()): g.mech.load_shell()
	g.mech.events.clear()
	ammo_rows["henry_lever"] = _ammo_row("round_38", "armory_henry_round_%d", FRONTIER, HENRY_ROW, 6)
func _load_break(g, n: int, tag: String, ids: String, rack: int, row: Vector3, count: int) -> void:
	g.mech.open_cylinder(true)
	for k in n: g.mech.load_shell()
	g.mech.open_cylinder(false); g.mech.events.clear()
	ammo_rows[str(g.gun_id)] = _ammo_row(tag, ids, rack, row, count)
## a row of loose tokens standing upright: on the rack's lip (FRONTIER_LIP / the MODERN lip) or, row.z = 1, on the plinth in front
func _ammo_row(tag: String, ids: String, rack: int, row: Vector3, count: int) -> Array:
	var Sh = load("res://scripts/firearm_shell.gd")
	var R: Transform3D = racks[rack]
	var ln: float = float(Sh.KINDS[tag].len)
	var base_y: float = 0.1 if row.z > 0.5 else ((FRONTIER_LIP + 0.015) if rack == FRONTIER else SHELL_LIP_TOP)
	var out: Array = []
	for k in count:
		var s := RigidBody3D.new(); s.set_script(Sh); s.configure(ids % k, tag)
		s.continuous_cd = true
		s.transform = R * Transform3D(Basis(), Vector3(row.x + row.y * k, base_y + ln * 0.5 + 0.002, 0.2 if row.z > 0.5 else 0.03))
		add_child(s); Props.register(s); out.append(s)
		s.home = s.global_transform
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out

## ═══ (s7b-1116, list 7B — Zeke 11-16 "download sights for guns that we can use on guns") THE OPTICS SHELF ═══
## A low steel shelf on the MODERN rack's plinth (left of centre, under the pistol — the plinth was empty there), the four rail sights
## (gun_sight.gd) standing on it eyepiece-out, 17 cm apart; a small label on its front edge. Grab one, bring it to the top of a railed
## gun (ASSAULT RIFLE, SMG, DESERT EAGLE) and let go: it clamps on (rail_socket.gd). In rack_layout() (GUARD layout_clashes).
const OPTICS_SHELF := Vector3(0.74, 0.05, 0.29)     ## size (x along the rack, y, depth out) — (attach9c-1124) 16 → 29 cm deep: TWO rows of four (8 sights)
const OPTICS_X := -1.15                             ## its centre on the MODERN rack (rack frame x)
const OPTICS_STEP := 0.17
const OPTICS_ROWS := [0.145, 0.30]                   ## (attach9c-1124) the two rows' z (rack frame): back row ≥ ATT_BACK off the board for the longest sight (10.5 cm), rows 5 cm apart (s7b A3)
const OPTICS_LABEL := "OPTICS — clamp onto a gun's top rail"
const OPTICS_LABEL_PX := 0.0018
static func optics_shelf_at() -> Vector3: return Vector3(OPTICS_X, 0.1 + OPTICS_SHELF.y * 0.5, 0.2225)
## sight k's origin (the bottom of its clamp) on the shelf, rack frame
static func optics_sight_at(k: int) -> Vector3:
	var sa := optics_shelf_at()
	# (attach9c-1124) 8 sights: the first four (the 7B ones) in the BACK row as before, the next four in the FRONT row, 17 cm apart
	return Vector3(OPTICS_X + (k % 4 - 1.5) * OPTICS_STEP, sa.y + OPTICS_SHELF.y * 0.5 + 0.002, float(OPTICS_ROWS[mini(k / 4, 1)]))
## ═══ (b9rails-1123, DK-9-2) THE ATTACHMENTS SHELF: the 4x scope, the laser module, the weapon light, the 40 mm under-barrel launcher
## (gun_sight.gd ORDER_B9), on a second low shelf on the MODERN plinth, right of the optics shelf. Each stands upright, front (−Z) to the
## board, its body CENTRED over the shelf's depth (the launcher is 27 cm long) and lifted by its clamp lips (no start-up depenetration).
const ATT_SHELF := Vector3(0.70, 0.05, 0.43)        ## (attach9b-1124) 43 cm deep: the M203-class launcher is 38 cm (its real length) + ATT_BACK 8.2 cm off the board (b9rails2: 38 for the 33 cm scope)
const ATT_BACK := 0.082                               ## (b9rails2) no attachment reaches nearer the board than this (the card layer ends 0.075)
const ATT_X := 1.25
const ATT_STEP := 0.085                               ## (attach9b) eight on the 70 cm shelf: 4 scopes, laser, PEQ, light, 40 mm (widest 7.1 cm ⇒ ≥ 1.4 cm apart)
const ATT_LABEL := "ATTACHMENTS — clamp onto a gun's rails (top · sides · under)"
static func att_shelf_at() -> Vector3: return Vector3(ATT_X, 0.1 + ATT_SHELF.y * 0.5, 0.255)   ## (attach9b) back edge stays at 4 cm, the shelf grew 5 cm toward the player
static func att_at(k: int) -> Vector3:
	var GS = load("res://scripts/gun_sight.gd")
	var b: Array = GS.KINDS_B9[GS.SHELF_B9[k]].body
	var ta := att_shelf_at()
	# centred over the shelf's depth, but a LONG one's back end never closer than ATT_BACK to the board (the RELOAD card spans the whole
	# rack at y ≥ 0.165, 6–7.5 cm out: the 33 cm long scope's eyepiece reached into it — s7b A2 / lb7a LB1)
	var zc: float = maxf(ta.z - ((b[0] as Vector3).z + (b[1] as Vector3).z) * 0.5, ATT_BACK - (b[0] as Vector3).z)
	return Vector3(ATT_X + (k - (GS.SHELF_B9.size() - 1) * 0.5) * ATT_STEP, ta.y + ATT_SHELF.y * 0.5 + 0.002 - minf(0.0, (b[0] as Vector3).y), zc)
## ═══ (attach9c-1124, DK-9B round 2) THE ACCESSORIES SHELF: the attachments shelf is full (8 at 8.5 cm on 70 cm), so the round-2 grips,
## the green / blue lasers, the PEQ-2 and the three light tiers (gun_sight.gd SHELF_ACC) stand on a SECOND low shelf on the MODERN II corner
## plinth, LEFT of its grenades (x −1.06..−0.14; the grenades start at x 0.75). On the plinth, so nothing reaches into a walkway; in
## rack_layout() (GUARD layout_clashes). Same visibility range + no shadows as the other shelves.
const ACC_SHELF := Vector3(0.92, 0.05, 0.25)          ## x along the rack, y, depth: the PEQ-2 is 16.5 cm long + ATT_BACK off the board
const ACC_X := -0.6
const ACC_STEP := 0.098                               ## nine; the widest (PEQ-2 8.1 cm) ⇒ ≥ 1.7 cm apart
const ACC_LABEL := "ACCESSORIES — grips go UNDER · lasers · lights"
static func acc_shelf_at() -> Vector3: return Vector3(ACC_X, 0.1 + ACC_SHELF.y * 0.5, 0.078 + ACC_SHELF.z * 0.5)   ## back edge 7.8 cm out: in FRONT of the board's card + label layer (z 0.06–0.075; the grenade launcher's labels reach down to y 0.11)
static func acc_at(k: int) -> Vector3:
	var GS = load("res://scripts/gun_sight.gd")
	var b: Array = GS.KINDS_B9[GS.SHELF_ACC[k]].body
	var ca := acc_shelf_at()
	var zc: float = maxf(ca.z - ((b[0] as Vector3).z + (b[1] as Vector3).z) * 0.5, ATT_BACK - (b[0] as Vector3).z)
	return Vector3(ACC_X + (k - (GS.SHELF_ACC.size() - 1) * 0.5) * ACC_STEP, ca.y + ACC_SHELF.y * 0.5 + 0.002 - minf(0.0, (b[0] as Vector3).y), zc)
func _build_accessories() -> void:
	var GS = load("res://scripts/gun_sight.gd")
	var R: Transform3D = racks[MODERN2]
	var ca := acc_shelf_at()
	_label(ACC_LABEL, 20, Color(0.9, 0.92, 0.95), R * Transform3D(Basis(), Vector3(ca.x, ca.y, ca.z + ACC_SHELF.z * 0.5 + 0.0025)), LABEL_RANGE, 4, OPTICS_LABEL_PX)
	for k in GS.SHELF_ACC.size():
		var s := RigidBody3D.new(); s.set_script(GS); s.configure("armory_att_" + str(GS.SHELF_ACC[k]), str(GS.SHELF_ACC[k]))
		s.transform = R * Transform3D(Basis(), acc_at(k))
		add_child(s); Props.register(s); attachments.append(s)
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
var attachments: Array = []
func _build_attachments() -> void:
	var GS = load("res://scripts/gun_sight.gd")
	var R: Transform3D = racks[MODERN]
	var ta := att_shelf_at()
	_label(ATT_LABEL, 20, Color(0.9, 0.92, 0.95), R * Transform3D(Basis(), Vector3(ta.x, ta.y, ta.z + ATT_SHELF.z * 0.5 + 0.0025)), LABEL_RANGE, 4, OPTICS_LABEL_PX)
	for k in GS.SHELF_B9.size():
		var s := RigidBody3D.new(); s.set_script(GS); s.configure("armory_att_" + str(GS.SHELF_B9[k]), str(GS.SHELF_B9[k]))
		s.transform = R * Transform3D(Basis(), att_at(k))
		add_child(s); Props.register(s); attachments.append(s)
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## (b9rails, TESTS) an attachment of `kind` let go 1 cm OFF rail `rail_name` of gun `gun_id`, at the middle detent (or `z`), still — the
## socket's own scan catches it (the real snap path: plug_of → glide → dock → mount). → {"ok", "z"} (offline / host)
func test_place_att(gun_id: String, kind: String, rail_name: String, z = null) -> Dictionary:
	var g = props.get(gun_id.trim_prefix("armory_"))
	var a = null
	for x in attachments + sights:
		if is_instance_valid(x) and str(x.kind) == kind: a = x
	if g == null or a == null: return {"ok": false, "error": "no gun / attachment"}
	var r = g.get_node_or_null(rail_name)
	if r == null: return {"ok": false, "error": "no rail " + rail_name}
	var ds: Array = a.rail_detents(r)
	if ds.is_empty(): return {"ok": false, "error": kind + " does not fit " + rail_name}
	var zz: float = float(z) if z != null else float(ds[ds.size() / 2])
	if a.is_picked_up(): return {"ok": false, "error": "held"}
	a.freeze = false; a.linear_velocity = Vector3.ZERO; a.angular_velocity = Vector3.ZERO
	a.global_transform = (r as Node3D).global_transform * Transform3D(Basis(), Vector3(0, 0.01, zz))
	return {"ok": true, "z": zz, "detents": ds.size()}

## (b9rails, TESTS) the support hand's pressure switch on gun `gun_id` (what its support-hand trigger edge calls) → how many it toggled
func test_switch(gun_id: String) -> int:
	var g = props.get(gun_id.trim_prefix("armory_"))
	return g.switch_attachments() if g != null else -1

## (b9rails, TESTS) spawn an attachment that isn't on the shelf (the 40 mm: mounts, doesn't fire yet) beside the shelf → its prop id
## (fix9batt-1125) a kind that is ALREADY in the armory (the 40 mm has been on the shelf since b9rails2) returns THAT prop — a second
## "armory_att_<kind>" shared the prop id: Props kept the new one, test_place_att mounted the last, att_state read the first (b9rails M1)
func test_spawn_att(kind: String) -> String:
	for x in attachments + sights:
		if is_instance_valid(x) and str(x.kind) == kind: return str(x.prop_id)
	var GS = load("res://scripts/gun_sight.gd")
	var s := RigidBody3D.new(); s.set_script(GS); s.configure("armory_att_" + kind, kind)
	s.transform = racks[MODERN] * Transform3D(Basis(), att_shelf_at() + Vector3(ATT_SHELF.x * 0.5 + 0.2, 0.1, 0))
	add_child(s); Props.register(s); attachments.append(s)
	return str(s.prop_id)

## (fix9batt-1125, tests) how many live attachments/sights of `kind` the armory holds (b9rails M0 GUARD: exactly one ⇒ one prop id per kind)
func test_att_count(kind: String) -> int:
	var n := 0
	for x in attachments + sights:
		if is_instance_valid(x) and str(x.kind) == kind: n += 1
	return n

func att_state(kind: String) -> Dictionary:
	for x in attachments + sights:
		if is_instance_valid(x) and str(x.kind) == kind: return x.state()
	return {}

var sights: Array = []
func _build_optics() -> void:
	var GS = load("res://scripts/gun_sight.gd")
	var R: Transform3D = racks[MODERN]
	var sa := optics_shelf_at()
	_label(OPTICS_LABEL, 20, Color(0.9, 0.92, 0.95), R * Transform3D(Basis(), Vector3(sa.x, sa.y, sa.z + OPTICS_SHELF.z * 0.5 + 0.0025)), LABEL_RANGE, 4, OPTICS_LABEL_PX)
	for k in GS.ORDER.size():
		var s := RigidBody3D.new(); s.set_script(GS); s.configure("armory_sight_" + str(GS.ORDER[k]), str(GS.ORDER[k]))
		s.transform = R * Transform3D(Basis(), optics_sight_at(k))      # eyepiece (+Z) out to the room, upright
		add_child(s); Props.register(s); sights.append(s)
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _seat_mag(g, mid: String, kind: String) -> Node:
	var m := RigidBody3D.new(); m.set_script(load("res://scripts/firearm_mag.gd")); m.configure(mid, kind)
	m.continuous_cd = true
	m.transform = g.transform * g.mag_dock_local()
	# (tri6b-1115) a SEATED magazine sits inside its gun's grip by design: the gun↔mag collision exception the magwell keeps for a
	# near/seated mag (magwell.gd _ex) goes on NOW, before Props.register — the magwell only adds it on its first physics tick,
	# after the spawn guard had already recorded "spawned inside" both ways (propsettle PS1 red on int6b: pistol/sniper + mags)
	PhysicsServer3D.body_add_collision_exception(g.get_rid(), m.get_rid()); PhysicsServer3D.body_add_collision_exception(m.get_rid(), g.get_rid())
	if g.magwell: g.magwell._ex[m.get_rid()] = true
	add_child(m); Props.register(m)
	for gi in m.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
		(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mw = g.magwell
	if mw and not (mw._cands as Array).has(m): mw._cands.append(m)
	return m

## ═══ (g7a-1115, list 7A) LOST MAGS COME BACK ═══
## Zeke 11-15: a dropped magazine was gone for good (one mag per gun, built once — armory.gd _seat_mag). BONELAB hands you a fresh
## one from the pouch's pool (research/bonelab_bullets_guns_2026-11-15.md §3.5).
## (magrule-1124, Zeke 11-24 08:5x — THE LOST-AMMO RULE, ammo_pools.gd lost_verdict, one rule for every mag + cell) a magazine LOOSE
## (not held — any hand, remote too —, not seated, not docked):
##   · LOADED, loose ≥ LOST_RETURN_S (20 s) or fallen out of the world (y < FELL_Y) ⇒ RETURNED, refilled, to ITS OWN spot on the MODERN
##     rack's lower lip (MAG_SPOTS). NEVER back into its gun: it used to re-seat IN the gun when the gun hung on its hook with no mag
##     ("a gun reset") — Zeke: only a gun/world reset seats a mag (spec §4 snap only by hand; DK-GF-3);
##   · EMPTY, loose ≥ LOST_EMPTY_S (60 s) or fallen ⇒ DELETED (ammo.gd retire: out of the world on every peer; the world reset brings it back).
## The server (or offline me) decides; Props.snap / ammo._retire_down carry it to every peer. mag_returns / mag_deletes count (tests).
const AmmoPools := preload("res://scripts/ammo_pools.gd")
const LOST_S := AmmoPools.LOST_RETURN_S
const FELL_Y := -20.0
const MAG_SPOTS := {"armory_pistol_mag": 0.62, "armory_rifle_mag": 0.95, "armory_sniper_mag": 1.30, "armory_smg_mag": 1.65,   ## x on the MODERN rack face (x7a: + the SMG's)
	"armory_ak47_mag": -1.98, "armory_mp5_mag": -1.75, "armory_desert_eagle_mag": -1.55, "armory_m16a4_mag": 1.95}   # (b9rails) the M16A4's: the lip's free right end   ## (gn7a) the corner rack's guns' mags: the MODERN lip's free left end (clear of the pistol's label, x ≥ −1.4)
var mag_returns := 0
var mag_deletes := 0
var _loose_t := {}                   ## mag id -> seconds loose
func _mag_rows() -> Array:
	return [[props.get("pistol"), pistol_mag], [props.get("rifle"), rifle_mag], [props.get("sniper"), sniper_mag], [props.get("smg"), smg_mag],   # (x7a + the SMG)
		[props.get("ak47"), ak_mag], [props.get("mp5"), mp5_mag], [props.get("desert_eagle"), deagle_mag], [props.get("m16a4"), m16_mag]]   # (gn7a) (b9rails)

func _mag_watch() -> void:
	if Net.online() and not Net.is_server: return
	var A = Net.get("ammo")
	var k: float = float(A.lost_k) if A != null else 1.0
	for row in _mag_rows():
		var g = row[0]; var m = row[1]
		if g == null or m == null or not is_instance_valid(g) or not is_instance_valid(m): continue
		if m.get_meta("retired", false): _loose_t.erase(m.prop_id); continue           # deleted: nothing to watch till the world reset
		var held: bool = m.is_picked_up() or m.get("desktop_held") == true or (A != null and A._held_server(m))   # (magrule) + remote holders
		var seated: bool = g.magwell != null and g.magwell.seated == m
		if held or seated or m.docked: _loose_t.erase(m.prop_id); continue
		var t: float = float(_loose_t.get(m.prop_id, 0.0)) + 1.0; _loose_t[m.prop_id] = t
		var fell: bool = m.global_position.y < FELL_Y
		var at_spot: bool = m.global_position.distance_to(mag_spot(m)) <= 0.3
		match AmmoPools.lost_verdict(int(m.rounds), INF if fell else t, k):
			"home": if fell or not at_spot: return_mag(g, m)
			"delete": delete_mag(m, "armory mag EMPTY, fell" if fell else "armory mag EMPTY, loose %.0f s" % t)

## (magrule-1124) an EMPTY lost mag is deleted (retired on every peer until the world reset). → true = it went
func delete_mag(m, why: String) -> bool:
	var A = Net.get("ammo")
	if A == null or not A.retire(m, why): return false
	_loose_t.erase(m.prop_id); mag_deletes += 1
	return true

## the mag's own spot on the rack lip (world): upright, its bottom on the lip
## (vrbugs-1121, Zeke 11-21 VR: "mags float near the CENTRE OF THE TEMPLE") racks[] are ARMORY-LOCAL — this used racks[MODERN] as
## if it were world space, so every returned mag was parked (FROZEN) 21 m forward of the rack (ARMORY_POS z −21), hanging in the
## air until someone touched it. The Armory's own transform goes first.
func mag_spot(m) -> Vector3:
	var R: Transform3D = global_transform * racks[MODERN]
	var lo := 0.0
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var bb: AABB = (m.global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
		lo = minf(lo, bb.position.y)
	return R * Vector3(float(MAG_SPOTS.get(m.prop_id, 0.62)), SHELL_LIP_TOP + 0.003 - lo, 0.04)

## (vrbugs-1121) OFFLINE TESTS ONLY (harness magreturn): gun `short` (a WEAPONS id: pistol, ak47 …) taken off its hook as if a
## player carried it off, its mag out and dropped 2.5 m in front of the rack from 1.2 m up — and already LOST_S − 1 s loose, so the
## next _mag_watch tick (≤ 1 s) returns it. → {ok, mag, gun}
## (magrule-1124) + `empty` (the mag's rounds → 0), `on_hook` (the gun STAYS on its hook, magless — the old "re-seat it in the gun"
## case), `loose_s` (≥ 0: the seconds it has already lain loose, instead of LOST_S − 1).
func test_lose_mag(short: String, empty := false, on_hook := false, loose_s := -1.0) -> Dictionary:
	if Net.online(): return {"ok": false, "error": "offline only"}
	var g = props.get(short)
	var row = null
	for r in _mag_rows(): if r[0] == g: row = r
	if g == null or row == null or row[1] == null or not is_instance_valid(row[1]): return {"ok": false, "error": "no gun/mag " + short}
	var m = row[1]
	var hook = sockets.get(short)
	if not on_hook:
		if hook and hook.seated == g: hook._undock(g, true)
		g.docked = false; g.freeze = false
	if g.magwell != null and g.magwell.seated == m: g.eject_mag()
	m.docked = false; m.freeze = false
	if empty: m.set_rounds(0)
	m.global_position = (global_transform * racks[MODERN]) * Vector3(float(MAG_SPOTS.get(m.prop_id, 0.0)), 1.2, 2.5)
	m.linear_velocity = Vector3.ZERO; m.angular_velocity = Vector3.ZERO
	_loose_t[m.prop_id] = loose_s if loose_s >= 0.0 else LOST_S - 1.0
	return {"ok": true, "mag": m.prop_id, "gun": g.prop_id, "gun_docked": bool(g.docked), "rounds": int(m.rounds)}

## (magrule-1124, tests) where a gun's armory mag is: {mag, rounds, seated (in its gun), docked, retired, visible, layer, at}
func test_mag_state(short: String) -> Dictionary:
	var g = props.get(short)
	for r in _mag_rows():
		if r[0] != g or r[1] == null or not is_instance_valid(r[1]): continue
		var m = r[1]
		return {"ok": true, "mag": m.prop_id, "rounds": int(m.rounds), "seated": g.magwell != null and g.magwell.seated == m, "gun_mag": g.mag == m,
			"docked": bool(m.docked), "retired": bool(m.get_meta("retired", false)), "visible": m.visible, "layer": m.collision_layer,
			"at": [m.global_position.x, m.global_position.y, m.global_position.z], "spot_d": m.global_position.distance_to(mag_spot(m)),
			"returns": mag_returns, "deletes": mag_deletes}
	return {"ok": false, "error": "no gun/mag " + short}

## (magrule-1124) a lost LOADED mag goes back to ITS RACK SLOT, refilled — ALWAYS the rack, never its gun (the old "gun on its hook with
## no mag ⇒ re-seat it IN the gun" branch is gone: Zeke 11-24, only a gun/world reset seats a mag). `_g` kept for callers.
func return_mag(_g, m) -> void:
	_loose_t.erase(m.prop_id); mag_returns += 1
	m.set_rounds(int(m.capacity))
	if Net.get("firearms") != null and Net.firearms and Net.firearms.has_method("mag_rounds_changed"): Net.firearms.mag_rounds_changed(m)   # every peer sees it full
	m.linear_velocity = Vector3.ZERO; m.angular_velocity = Vector3.ZERO
	m.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; m.freeze = true
	m.global_transform = Transform3D((global_transform * racks[MODERN]).basis.orthonormalized(), mag_spot(m))   # (vrbugs-1121) WORLD basis
	Props.snap(m)
	var q: Vector3 = m.global_position
	print("[armory] lost mag %s back on its rack spot (%.3f, %.3f, %.3f) full %d" % [m.prop_id, q.x, q.y, q.z, int(m.rounds)])   # (magrule) mp/magrulemp reads it

## (shotgun6b-1114) the pump gun comes with its TUBE FULL (4 shells, NOTHING chambered: pump it first) and a row of SHELLS standing
## on the steel shelf lip under it (the lower lip, y 0.72) — loaded ones go back to their spot (firearm_shell.gd go_home), so the row
## never runs out. Each spot is 4 cm apart: nothing spawns touching anything (the 11-12 no-overlap rule).
const SHELLS := 6
const SHELL_ROW := Vector2(-0.10, 0.04)          ## x of the first shell on the MODERN rack face, step (m)
const SHELL_LIP_TOP := 0.735                     ## the lower lip's top (y 0.72 + 0.015)
const FRONTIER_LIP := 0.60                       ## (gn7a) the FRONTIER corner rack's one lip (its top = + 0.015)
var shells: Array = []
func _load_shells(g) -> void:
	for k in 4: g.mech.load_shell()
	g.mech.events.clear()
	var Sh = load("res://scripts/firearm_shell.gd")
	var R: Transform3D = racks[MODERN]
	for k in SHELLS:
		var s := RigidBody3D.new(); s.set_script(Sh); s.configure("armory_shell_%d" % k, str(g.mech.gun.get("shell", "shell_12ga")))
		s.continuous_cd = true
		s.transform = R * Transform3D(Basis(), Vector3(SHELL_ROW.x + SHELL_ROW.y * k, SHELL_LIP_TOP + Sh.LEN * 0.5 + 0.002, 0.03))
		add_child(s); Props.register(s); shells.append(s)
		s.home = s.global_transform
		s.set_meta("home", s.global_transform)
		for gi in s.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = WEAPON_RANGE; (gi as GeometryInstance3D).visibility_range_end_margin = 1.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# (rifle6b-1114) 14 cm under the lip (was 5): its card crossed the SERVICE PISTOL + REVOLVER labels' second lines (in-engine still)
	_label(SHELL_CARD, 22, Color(0.9, 0.92, 0.95), R * Transform3D(Basis(), Vector3(shell_card_at().x, shell_card_at().y, 0.065)), LABEL_RANGE, 6, SHELL_CARD_PX)   # (lb7a) rack_layout measures the same

## (melee2-1114) SHARP PARTS of the rack's blades (pierce.gd points/edges + B&S damager classes, melee.gd), measured on the
## models (weapon frame: grip at the origin, tip UP +Y, edges ±X, flats ±Z — tools: a vertex profile of props/armory/<id>/<id>.glb):
##   sword   blade y 0.126 (guard) → 0.852 (tip), half-width 0.022 at the base → 0.017 at 0.6 ⇒ SwordPierce + SwordSlash1H, a
##           HandleHeavy hilt (guard ±0.09 at y 0.07–0.13 + grip + pommel)
##   dagger  blade y 0.087 → 0.440, half-width 0.016 ⇒ DaggerPierce + DaggerSlash, a Handle hilt
##   axe     a bearded bit on +X (z ≤ 3 mm from x 0.095 out to 0.143, y 0.555–0.748), a thick poll/beak on −X, a haft that
##           runs x 0.11 (butt) → ≈0 (head) ⇒ AxeSlash1H bit (bites ≤ 8 cm, never slides), a Handle haft, a HandleHeavy poll
## Pierce values follow the training dagger / hatchet / relic sword (same B&S damper shapes); masses are the rack's.
const SHARP := {
	"sword": {"point": {"tip_local": Vector3(0, 0.852, 0), "max_depth": 0.72, "short_depth": 0.10, "s_tip": 1.3, "damp_held": Vector2(1000, 500),
			"damp_free": 1250.0, "lock_s": 0.5, "tip_mm2": 2.0, "melee_cls": "sword_pierce"},
		"edge": {"x": 0.02, "y": 0.48, "edge_len": 0.66, "max_depth": 0.02, "s_tip": 2.5, "slide": true, "damp_held": Vector2(10000, 100),
			"damp_free": 100.0, "lock_s": 0.5, "tip_mm2": 8.0, "melee_cls": "sword_slash"},
		"zones": [{"cls": "handle_heavy", "from": Vector3(0, -0.10, 0), "to": Vector3(0, 0.13, 0), "r": 0.07}]},
	"dagger": {"point": {"tip_local": Vector3(0, 0.44, 0), "max_depth": 0.35, "short_depth": 0.03, "s_tip": 1.0, "damp_held": Vector2(500, 250),
			"damp_free": 500.0, "lock_s": 1.0, "tip_mm2": 1.0, "melee_cls": "dagger_pierce"},
		"edge": {"x": 0.016, "y": 0.26, "edge_len": 0.32, "max_depth": 0.01, "s_tip": 2.5, "slide": true, "damp_held": Vector2(10000, 100),
			"damp_free": 100.0, "lock_s": 0.5, "tip_mm2": 4.0, "melee_cls": "dagger_slash"},
		"zones": [{"cls": "handle", "from": Vector3(0, -0.06, 0), "to": Vector3(0, 0.09, 0), "r": 0.03}]},
	"axe": {"bit": {"tip_local": Vector3(0.140, 0.652, 0), "edge_out_local": Vector3(1, 0, 0), "edge_len": 0.17, "max_depth": 0.08, "short_depth": 0.12,
			"s_tip": 3.0, "slide": false, "damp_held": Vector2(0, 10000), "damp_free": 5000.0, "lock_s": 1.0, "tip_mm2": 20.0, "melee_cls": "axe_slash"},
		"zones": [{"cls": "handle", "from": Vector3(0.11, -0.085, 0), "to": Vector3(-0.01, 0.55, 0), "r": 0.035},
			{"cls": "handle_heavy", "at": Vector3(-0.12, 0.62, 0), "r": 0.05}]}}

static func _sharpen(p: RigidBody3D, id: String) -> void:
	var sp: Dictionary = SHARP[id]
	var PC = load("res://scripts/pierce.gd")
	if sp.has("point"):
		var c: Dictionary = (sp.point as Dictionary).duplicate(); c["mode"] = "point"; c["axis_local"] = Vector3(0, 1, 0)
		PC.add(p, c, "Pierce")
	if sp.has("edge"):
		var e: Dictionary = sp.edge
		for side in [["EdgeL", -1.0], ["EdgeR", 1.0]]:
			var c := {"mode": "edge", "tip_local": Vector3(float(e.x) * float(side[1]), float(e.y), 0), "axis_local": Vector3(0, 1, 0),
				"edge_out_local": Vector3(float(side[1]), 0, 0), "short_depth": 0.1}
			for k in e: if not k in ["x", "y"]: c[k] = e[k]
			PC.add(p, c, side[0])
	if sp.has("bit"):
		var b: Dictionary = (sp.bit as Dictionary).duplicate(); b["mode"] = "edge"; b["axis_local"] = Vector3(0, 1, 0)
		PC.add(p, b, "EdgeBit")
	p.set_meta("melee_zones", sp.zones)

## ── 7A (h7a-hands-1115, Zeke 22:34 "the axe handle sits BEHIND my fingers / the hand is off the haft — doesn't feel like holding
## an axe"; 20:42 "the dagger sits in the thumb") THE MELEE GRIPS, B&S style (research/7a_hands_climb_scope_rea_2026-11-15.md §1.1/§1.7
## item 3; B&S Handle: axisLength = a LINE you hold anywhere on, ONE handle for both hands on a short axe):
##   · a HAFT is ONE grip along the whole haft — from 2 cm above the butt to 2 cm under the head — both hands slide on it (6C: a 30 cm
##     grip CENTRED ON THE BUTT, so half of it hung 6.5 cm past the haft's end (axe ext y −0.085, grip −0.15..+0.15): a hand
##     closing low was seated on air below the handle; plus a second 20 cm grip, leaving the top of the haft ungrippable).
##   · "palm_off" = where the handle's AXIS sits off the palm surface (B&S HandPose gripLocalPosition: the haft lies IN the palm,
##     not at the controller's grip-pose centre): ≈ the handle's radius + 3 mm. prop._get_grab_point seats the handle there when
##     the palm pose is tracked (both across AND along the handle — see prop.gd PALM SEAT).
##   · head bottoms [inf from the damagers]: axe bit 0.567 m (SHARP.axe.bit tip 0.652 − edge 0.17 / 2), mace head 0.44 (its zones).
const HAFT_TOP := {"axe": 0.54, "mace": 0.42}
## ── (7A W7, w7_handlook_1116) THE HAND LOOK PER ITEM, MEASURED on the models (Blender headless, edge/plane cross-sections of
## props/armory/<id>/<id>.glb at the grip — scratch handle_radius.py in the w7 report), B&S HandPose per item class:
##   · palm_off = the handle's half-THICKNESS across the palm (the weapon's z: the edge faces the knuckles, so the palm presses a
##     flat) + 3 mm skin. h7a's first cut was "≈ radius + 3 mm" by eye (1.6–2.0 cm); measured: sword grip 3.3 × 2.0 cm (z half
##     0.98 cm), dagger 1.9 × 1.5 cm (0.74), axe haft round r 1.46, mace haft r 1.5 (its pommel 1.9) ⇒ the dagger sat 6 mm and the
##     sword 5 mm too far OUT of the palm.
##   · pose = B&S's class for that thickness (data/hand_poses.json, tools/w7_handlook/bas_item_poses.py): a thin dagger hilt
##     HandleSmall → "handle_small"; sword hilt / axe + mace haft (r 1.0–1.5 cm) HandleDefault → "handle".
##   · HAFT_LINE: the axe's haft is NOT vertical in its model — its centre runs x +0.093 at y 0 → −0.004 at y 0.5 (11° off +Y; melee2's
##     own note: "a haft that runs x 0.11 (butt) → ≈0 (head)"). h7a's grip was the line x = 0 ⇒ a hand low on the haft was seated
##     up to 9 cm BESIDE it (Zeke 22:34 "the hand is off the haft"). The grip now runs ALONG the measured haft line.
const PALM_OFF := {"axe": 0.0175, "mace": 0.018, "sword": 0.013, "dagger": 0.010}
const MELEE_POSE := {"sword": "handle", "dagger": "handle_small", "axe": "handle", "mace": "handle"}
## a haft's centre line (weapon frame): x/z of the centre at y = 0 and its slope per metre of y (measured; absent = on the +Y axis)
const HAFT_LINE := {"axe": {"c0": Vector3(0.0927, 0, 0), "dxdy": Vector3(-0.1942, 0, 0)}}
static func haft_point(id: String, y: float) -> Vector3:
	var hl: Dictionary = HAFT_LINE.get(id, {})
	if hl.is_empty(): return Vector3(0, y, 0)
	return (hl.c0 as Vector3) + (hl.dxdy as Vector3) * y + Vector3(0, y, 0)
static func melee_grips(id: String) -> Array:
	var ext := _extent(id)
	var c := Vector2(0.95, 0.85)
	var po: float = float(PALM_OFF.get(id, 0.015))
	var pose: String = str(MELEE_POSE.get(id, "handle"))
	if HAFT_TOP.has(id):
		var lo: float = (ext[0] as Vector3).y + 0.02; var hi: float = float(HAFT_TOP[id])
		var a := haft_point(id, lo); var b := haft_point(id, hi)
		return [{"at": (a + b) * 0.5, "curl": c, "axis": (b - a).normalized(), "edge": Vector3.RIGHT, "len": a.distance_to(b), "reach": 0.3, "palm_off": po, "pose": pose}]
	var len_: float = 0.07 if id == "dagger" else 0.12
	return [{"at": Vector3.ZERO, "curl": c, "axis": Vector3.UP, "edge": Vector3.RIGHT, "len": len_, "reach": 0.3, "palm_off": po, "pose": pose}]

## the build's measured boxes (world_objects/armory/build_armory.sh output, weapon frame, m) — hooks + labels sit off them
const EXT := {
	"sword": [Vector3(-0.09, -0.098, -0.012), Vector3(0.09, 0.852, 0.012)],
	"dagger": [Vector3(-0.018, -0.06, -0.01), Vector3(0.018, 0.44, 0.013)],
	"axe": [Vector3(-0.143, -0.085, -0.023), Vector3(0.143, 0.765, 0.023)],
	"mace": [Vector3(-0.077, -0.068, -0.077), Vector3(0.077, 0.612, 0.077)],
	"shield": [Vector3(-0.35, -0.351, 0.0), Vector3(0.35, 0.351, 0.154)],
	"pistol": [Vector3(-0.016, -0.050, -0.172), Vector3(0.016, 0.084, 0.050)],   # (guns6b-1114) the service pistol (props/service_pistol)
	"revolver": [Vector3(-0.0238, -0.0453, -0.2559), Vector3(0.0188, 0.0872, 0.0334)],   # (gn7a) props/revolver = the Colt Python (cut.py PART bounds)
	"rifle": [Vector3(-0.032, -0.151, -0.645), Vector3(0.032, 0.154, 0.205)],
	"sniper": [Vector3(-0.0263, -0.0789, -0.9159), Vector3(0.0402, 0.126, 0.3151)],   # (rifle6b-1114) props/bolt_sniper (cut_rifles.py PART bounds)
	"smg": [Vector3(-0.0165, -0.1015, -0.4495), Vector3(0.0223, 0.1616, 0.1705)],   # (x7a) props/smg + its seated mag
	"shotgun": [Vector3(-0.024, -0.111, -0.875), Vector3(0.03, 0.069, 0.125)],
	"laser_pistol": [Vector3(-0.026, -0.087, -0.236), Vector3(0.027, 0.106, 0.034)],
	"proto_laser": [Vector3(-0.0415, -0.1277, -0.2100), Vector3(0.0421, 0.0394, 0.2096)],   # (fix9cguns) props/laser_gun, measured mesh AABB
	"laser_rifle": [Vector3(-0.0373, -0.08, -0.7875), Vector3(0.0323, 0.2521, 0.1125)],   # (x7a) turned 180°, origin at the grip (props/laser_rifle)
	"railgun": [Vector3(-0.0549, -0.0911, -0.86), Vector3(0.1174, 0.2141, 0.34)],         # (x7a) right side up, origin at the grip (props/railgun)
	"heavy_cannon": [Vector3(-0.0687, -0.0808, -0.6017), Vector3(0.0687, 0.4133, 0.3481)], # (gn7a) the plasma-rifle body (props/heavy_cannon, cut.py PART bounds)
	"ak47": [Vector3(-0.029, -0.1216, -0.6131), Vector3(0.0278, 0.1342, 0.2675)],          # (gn7a) props/ak47 + its seated mag (cut.py PART bounds)
	"m16a4": [Vector3(-0.0296, -0.1433, -0.6466), Vector3(0.0377, 0.1175, 0.3564)],      # (m16model-1124) props/m16a4 (D_U cut: tools/m16model MEASURE gun_bounds) + its seated STANAG (bottom −0.1433)
	"mp5": [Vector3(-0.0291, -0.0843, -0.4359), Vector3(0.0291, 0.262, 0.2542)],           # (gn7a) props/mp5 + its seated mag
	"desert_eagle": [Vector3(-0.0245, -0.0541, -0.2114), Vector3(0.0245, 0.1034, 0.0654)], # (gn7a) props/desert_eagle + its seated mag
	"pulse_pistol": [Vector3(-0.0334, -0.0627, -0.2416), Vector3(0.0334, 0.1596, 0.0589)], # (gn7a) props/pulse_pistol
	"grenade_launcher": [Vector3(-0.0231, -0.0432, -0.465), Vector3(0.0231, 0.0909, 0.2734)], # (guns8e5) props/grenade_launcher = the M79 (frame + barrel; was the GL-06)
	"henry_lever": [Vector3(-0.0241, -0.1273, -0.7227), Vector3(0.0357, 0.0689, 0.265)],      # (gn7a) props/henry_lever (frame + lever)
	"double_barrel": [Vector3(-0.0307, -0.1301, -0.7871), Vector3(0.0307, 0.0766, 0.35)],     # (gn7a) props/double_barrel (frame + barrels)
	"crossbow": [Vector3(-0.499, -0.0623, -0.5236), Vector3(0.5006, 0.0634, 0.2889)],        # (xb7a) props/crossbow (frame + tickler, cut.py PART bounds)
	"sonic_cannon": [Vector3(-0.2, 0.0, -0.099), Vector3(0.2, 0.297, 0.099)],   # (sonic-1110) SONIC-1 at PISTOL size, its own frame (measured)
}
## (integ5-1108, Zeke's lobby rule) the armory's sonic cannon IS Zeke's SONIC-1 model (was an Iris-made stand-in, props/armory/
## sonic_cannon) — same rack slot, mass, docking + two-handed grips; a weapon listed here loads that model instead of P/<id>/<id>.glb
const SONIC1_GLB := "res://props/sonic_cannon/sonic_cannon.glb"
const MODEL := {"sonic_cannon": SONIC1_GLB, "proto_laser": "res://props/laser_gun/laser_gun.glb", "pistol": "res://props/service_pistol/service_pistol.glb", "shotgun": "res://props/pump_shotgun/pump_shotgun.glb",
	"rifle": "res://props/assault_rifle/assault_rifle.glb", "sniper": "res://props/bolt_sniper/bolt_sniper.glb",
	"smg": "res://props/smg/smg.glb", "revolver": "res://props/revolver/revolver.glb", "laser_rifle": "res://props/laser_rifle/laser_rifle.glb",
	"railgun": "res://props/railgun/railgun.glb", "heavy_cannon": "res://props/heavy_cannon/heavy_cannon.glb",
	"ak47": "res://props/ak47/ak47.glb", "mp5": "res://props/mp5/mp5.glb", "desert_eagle": "res://props/desert_eagle/desert_eagle.glb",
	"pulse_pistol": "res://props/pulse_pistol/pulse_pistol.glb", "grenade_launcher": "res://props/grenade_launcher/grenade_launcher.glb",
	"henry_lever": "res://props/henry_lever/henry_lever.glb", "double_barrel": "res://props/double_barrel/double_barrel.glb",
	"crossbow": "res://props/crossbow/crossbow.glb", "m16a4": "res://props/m16a4/m16a4.glb"}   # (xb7a-1116)   # (gn7a-1116)   # (x7a-1115) the cut working models   # (rifle6b-1114) the working AR (the same AR-181, cut) + the bolt sniper   # (shotgun6b-1114) the working pump gun (the same M31, cut into frame + pump)   # (guns6b-1114) the working pistol
const SONIC1_HOOK_Y := 0.148      ## m: SONIC-1 hangs from its back face at this height (its 0.30 m spans the slot ± 0.15; sonic-1110 pistol size)
const SONIC1 := preload("res://scripts/sonic_gun.gd")   ## (sonic-1110) ONE set of grips for every SONIC-1
## the second (support) hand of a two-handed gun: on the fore-end, in the weapon's frame
const FORE := {"rifle": Vector3(0, 0.121, -0.39), "shotgun": Vector3(0, -0.02, -0.575), "smg": Vector3(0, 0.0, -0.264),
	"railgun": Vector3(0.008, -0.037, -0.68), "heavy_cannon": Vector3(0, 0.061, -0.5), "laser_rifle": Vector3(0, 0.131, -0.098),
	"sonic_cannon": Vector3(0, -0.0105, -0.1263)}
static func _extent(id: String) -> Array:
	return EXT.get(id, [Vector3(-0.05, -0.05, -0.05), Vector3(0.05, 0.05, 0.05)])
static func _fore(id: String) -> Vector3:
	return FORE.get(id, Vector3(0, 0, -0.3))

## (tests / Iris) what's where: every weapon's id, kg, grips, docked, world position; each hook's state
func state() -> Dictionary:
	var out := {}
	for id in props:
		var p = props[id]
		out[id] = {"id": p.prop_id, "kg": snappedf(p.mass, 0.01), "grips": p.grips.size(), "docked": p.docked,
			"at": [snappedf(p.global_position.x, 0.001), snappedf(p.global_position.y, 0.001), snappedf(p.global_position.z, 0.001)],
			"shapes": p.get_children().filter(func(c): return c is CollisionShape3D).size(), "section": SECTION_NAMES[_section_of(id)]}
	return out

static func _section_of(id: String) -> int:
	for w in WEAPONS:
		if w[0] == id: return w[2]
	return -1
