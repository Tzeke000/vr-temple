extends "res://scripts/prop.gd"
## A MAGAZINE (guns6b-1114) — a physical token with a round COUNT (BONELAB §3.5: "the mag is a physical token; the round count is a
## number"). It fits a gun whose magwell has the same PLATFORM (data/firearms/firearms.json magazines.*.platform). Its look follows
## the count: the loaded model (rounds showing at the lips) or the empty one. The SERVER owns the count (firearms.gd); a gun with
## me seated spends from it.
const GLB := "res://props/service_pistol/service_pistol_mag.glb"
## (rifle6b-1114) each magazine type's model + its plug (the top of the body, along its +Y) + a grip under it + whether it wears the
## pistol's shared material (the rifles' magazines carry their own textures)
const KINDS := {"service_8": {"glb": GLB, "top": 0.048, "grip": Vector3(0, -0.02, 0), "paint": true, "what": "a loaded single-stack 9 mm magazine"},
	"ar_30": {"glb": "res://props/assault_rifle/assault_rifle_mag.glb", "top": 0.0914, "grip": Vector3(0, -0.03, 0), "paint": false, "what": "a loaded 30-round 5.56 STANAG magazine"},
	"m16_30": {"glb": "res://props/m16a4/m16a4_mag.glb", "top": 0.091, "grip": Vector3(0, -0.03, 0), "paint": false, "what": "a loaded 30-round 5.56 STANAG magazine (the M16A4's own: D_U's model, CC BY 4.0)"},   # (m16model-1124) platform stanag_556 = the ar_30's: either fits either rifle
	"bolt_5": {"glb": "res://props/bolt_sniper/bolt_sniper_mag.glb", "top": 0.0259, "grip": Vector3(0, -0.005, 0), "paint": false, "what": "a loaded 5-round 7.62×54R box"},
	"smg_32": {"glb": "res://props/smg/smg_mag.glb", "top": 0.0752, "grip": Vector3(0, -0.035, -0.01), "paint": false, "what": "a loaded 32-round 9 mm SMG magazine"},   # (x7a-1115) the SMG-M32's own magazine (tools/x7a_guns/cut_guns.py)
	# (gn7a-1116) the new guns' own magazines, cut from their models (tools/gn7a_guns/cut.py — centred on their middle, in the gun's orientation)
	"deagle_8": {"glb": "res://props/desert_eagle/desert_eagle_mag.glb", "top": 0.0635, "grip": Vector3(0, -0.035, 0), "paint": false, "what": "a loaded 8-round .44 Magnum Desert Eagle magazine"},
	"ak_30": {"glb": "res://props/ak47/ak47_mag.glb", "top": 0.0993, "grip": Vector3(0, -0.05, -0.02), "paint": false, "what": "a loaded 30-round 7.62×39 AK magazine"},
	"mp5_30": {"glb": "res://props/mp5/mp5_mag.glb", "top": 0.093, "grip": Vector3(0, -0.05, -0.02), "paint": false, "what": "a loaded 30-round 9 mm MP5 magazine"}}
const FirearmMech := preload("res://scripts/firearm_mech.gd")
var mag_type := "service_8"
var rounds := 8
var capacity := 8
var _loaded: Node3D
var _empty: Node3D
var _shown := -1
static var _fit_cache := {}              ## (colfit-1123) "mag:<kind>:loaded|empty" → fitted box rows

func configure(id: String, kind := "service_8", n := -1) -> void:
	var K: Dictionary = KINDS.get(kind, KINDS["service_8"])
	prop_id = id; mag_type = kind; model_path = str(K.glb); material_name = "steel"
	var m: Dictionary = (FirearmMech.load_data().get("magazines", {}) as Dictionary).get(kind, {})
	capacity = int(m.get("rounds", 8)); rounds = capacity if n < 0 else clampi(n, 0, capacity)
	mass_kg = float(m.get("kg", 0.1)); mass_why = str(K.what) + " (data/firearms/firearms.json)"
	set_meta("platform", str(m.get("platform", ""))); set_meta("plug_tag", "mag_" + str(m.get("platform", "")))
	set_meta("plugs", [{"at": Vector3(0, float(K.top), 0), "dir": Vector3.UP}])
	grips = [{"at": K.grip, "curl": Vector2(0.9, 0.85), "reach": 0.08}]
	grip_only = true                     # (g7a-1115) taken only at its grip (prop.gd) — the snap, like every gun
	model_collider = "boxes"             # (g7a-1115 perf) a box per piece (BONELAB mags: 1–3 primitives)

func _ready() -> void:
	super._ready()
	set_meta("blunt", "gun")
	set_meta("impact_sfx", "mag")        # (a7b-1116, list: 7B) dropped / ejected on a hard floor: the mag clatter (impacts.gd mag_hit)
	if bool(KINDS.get(mag_type, {}).get("paint", true)): load("res://scripts/firearm.gd").paint(self)   # the pistol's material (one set of textures)
	_loaded = find_child("Mag", true, false) as Node3D
	_empty = find_child("MagEmpty", true, false) as Node3D
	show_rounds(rounds)
	# (colfit-1123, DK-8E C1) my boxes fitted to my DRAWN shape like every gun's (firearm.fit_colliders: a curved AK/MP5 mag in one
	# box hung its corners 1–2 cm into air) — keyed by which model shows (loaded / empty). Guard: harness unit/colfit_unit.gd K1/K2.
	var FA = load("res://scripts/firearm.gd")
	if FA.fit_on:
		var key := "mag:%s:%s" % [mag_type, "empty" if (_empty != null and rounds <= 0) else "loaded"]
		FA.fit_colliders(self, key, _fit_cache, func(): return FA.surface_samples(self, 4000))
		HandSkin.build(self)      # (proxy8e-1123) fine boxes on a hand-only skin, coarse on me (hand_skin.gd)

## ═══ (colfit-1123, DK-8E C3 — gripsB B6 leftover; BONELAB GripCapsule "GlockMagPalmed", study finding 9 + §1: the trigger-guard /
## mag-base proxy on EVERY gun — a hand there takes the SEATED mag) ═══ ours: a seated mag is already grabbable (magwell._fold: RIGID_HELD,
## the hand's grab area sees it); while SEATED my one grip becomes the BASE palm (pose mag_palmed, palm under the floorplate, on my drawn
## bottom), and back to my loose grip when I leave the well. Same index on every peer (both seat it). Guard: harness unit/colfit_unit.gd M1.
static var _base_cache := {}             ## kind → the drawn floorplate centre (my frame)
var _loose_grip := {}
var seated_grip := false                 ## (tests)
func base_point() -> Vector3:
	if not _base_cache.has(mag_type):
		var v: PackedVector3Array = load("res://scripts/firearm.gd").visible_vertices(self)
		var lo := INF
		for q in v: lo = minf(lo, q.y)
		var c := Vector3.ZERO; var n := 0
		for q in v:
			if q.y < lo + 0.006: c += q; n += 1
		_base_cache[mag_type] = Vector3(c.x / maxi(n, 1), lo, c.z / maxi(n, 1)) if n > 0 else Vector3(0, -0.05, 0)
	return _base_cache[mag_type]
func set_seated(on: bool) -> void:
	if grips.is_empty() or on == seated_grip: return
	if on:
		if str((grips[0] as Dictionary).get("part_name", "")) != "mag_base": _loose_grip = (grips[0] as Dictionary).duplicate(true)
		grips[0] = {"at": base_point() - Vector3(0, 0.003, 0), "curl": Vector2(0.9, 0.8), "reach": 0.08, "axis": Vector3.FORWARD, "edge": Vector3.DOWN, "pose": "mag_palmed", "part_name": "mag_base"}
		if SIDE_GRIP_KINDS.has(mag_type) and grips.size() == 1: grips.append(side_grip())
	elif is_picked_up() or desktop_held:                        # pulled out BY the base grip: keep it till the hand lets go (a
		if not dropped.is_connected(_restore_loose): dropped.connect(_restore_loose, CONNECT_ONE_SHOT)   # hold never re-anchors mid-hold)
	else:
		grips[0] = _loose_grip
		_drop_side()
	seated_grip = on
func _restore_loose(_p = null) -> void:
	if not seated_grip and not _loose_grip.is_empty(): grips[0] = _loose_grip; _drop_side()
func _drop_side() -> void:
	while grips.size() > 1 and str((grips[grips.size() - 1] as Dictionary).get("part_name", "")) == "mag_side": grips.remove_at(grips.size() - 1)
## ═══ (gfgrab-1123, DK-GF-13 — Zeke VR 11-23 22:43:52: "to pull the AK mag out you must grab its BOTTOM; real AK mags are gripped from the
## SIDE (rock it out)") ═══ BONELAB (hands study §1 grip catalogue: AK mag = RifleMag pose, r 0.018, rotation 180+20 — any side) — a SEATED
## AK mag also takes a hand round its exposed BODY from either side: a LINE grip up the mag's lower half (its real thickness as "r"), the
## fist round it ("handle": our pose set has no RifleMag yet — owed). The pull-out itself is magwell.gd's (unchanged). Guard: gfgrab_unit M1.
const SIDE_GRIP_KINDS := ["ak_30"]
static var _side_cache := {}
func side_grip() -> Dictionary:
	if not _side_cache.has(mag_type):
		var v: PackedVector3Array = load("res://scripts/firearm.gd").visible_vertices(self)
		var lo := INF; var hi := -INF
		for q in v: lo = minf(lo, q.y); hi = maxf(hi, q.y)
		var y0 := lo + 0.015; var y1 := lo + (hi - lo) * 0.5      # the exposed lower half, above the base plate
		var xb := 0.0; var zc := 0.0; var n := 0
		for q in v:
			if q.y >= y0 and q.y <= y1: xb = maxf(xb, absf(q.x)); zc += q.z; n += 1
		_side_cache[mag_type] = {"at": Vector3(0, (y0 + y1) * 0.5, zc / maxf(n, 1)), "len": y1 - y0, "r": xb}
	var c: Dictionary = _side_cache[mag_type]
	return {"at": c.at, "axis": Vector3.UP, "len": c.len, "r": c.r, "curl": Vector2(0.9, 0.85), "reach": 0.07, "pose": "handle", "part_name": "mag_side"}

func set_rounds(n: int) -> void:
	rounds = clampi(n, 0, capacity); show_rounds(rounds)

func show_rounds(n: int) -> void:
	if n == _shown: return
	_shown = n
	if _loaded: _loaded.visible = n > 0 or _empty == null       # (a magazine with no empty model just stays drawn)
	if _empty: _empty.visible = n <= 0

func state() -> Dictionary:
	return {"id": prop_id, "rounds": rounds, "cap": capacity, "docked": docked, "held": is_picked_up() or desktop_held,
		"at": [global_position.x, global_position.y, global_position.z],
		"retired": bool(get_meta("retired", false)), "visible": visible, "layer": collision_layer}   # (magrule-1124) deleted = out of the world here too

## (g7a-1115) THE GUIDE ZONE: held near a free magwell of my platform, my hold target is bent onto its line (socket.gd guide —
## BONELAB 0.25 m / 45° / perc²). The nearest free well within GUIDE_R wins.
const Socket := preload("res://scripts/socket.gd")
var guide_w := 0.0                   ## (tests) the guide's weight this tick (0 = outside every zone)
## (guns8e-1121, spec §4.6 — BONELAB: the seated mag's proxy grip + a ConfigurableJoint that lets it slide ONLY along the well axis):
## a mag pulled out of its well BY HAND rides a RAIL — exact seat orientation, plug on the well's axis — until it has travelled
## RAIL_M out (≈ BONELAB endDistance, MP5 0.063); past that, or yanked > RAIL_ESCAPE_M sideways, it is free. Was: free at once (a pop).
const RAIL_M := 0.06
const RAIL_ESCAPE_M := 0.15
var rail_well: Node3D = null             ## the well I'm sliding out of (null = free)
var rail_s := 0.0                        ## (tests) how far out along the axis
func set_rail(well: Node3D) -> void: rail_well = well; rail_s = 0.0
func _rail(T: Transform3D):
	if rail_well == null or not is_instance_valid(rail_well) or not (is_picked_up() or desktop_held): rail_well = null; return null
	var pl: Array = get_meta("plugs", [])
	if pl.is_empty(): rail_well = null; return null
	var out: Vector3 = rail_well.global_basis.y.normalized(); var seat: Vector3 = rail_well.global_position
	var tip: Vector3 = T * (pl[0].at as Vector3)
	var s := (tip - seat).dot(out)
	var lat := ((tip - seat) - out * s).length()
	if s >= RAIL_M or lat > RAIL_ESCAPE_M: rail_well = null; return null
	rail_s = maxf(s, 0.0)
	var g = rail_well.get_parent()
	var B: Basis = (g.global_basis * rail_well.dock_local.basis) if g is Node3D else T.basis
	return Transform3D(B, seat + out * rail_s - B * (pl[0].at as Vector3))
func _hold_target(T: Transform3D) -> Transform3D:
	guide_w = 0.0
	var rt = _rail(T)
	if rt is Transform3D: return rt
	if Net.get("firearms") == null or Net.firearms == null: return T
	var pl: Array = get_meta("plugs", [])
	if pl.is_empty(): return T
	var tag := str(get_meta("plug_tag", "")); var tip: Vector3 = T * (pl[0].at as Vector3)
	var best = null; var bd := Socket.GUIDE_R
	for g in Net.firearms.guns.values():
		if not is_instance_valid(g) or g.magwell == null or g.magwell.tag != tag or g.magwell.seated != null: continue
		var dd: float = (g.magwell as Node3D).global_position.distance_to(tip)
		if dd < bd: bd = dd; best = g.magwell
	if best == null: return T
	var r: Array = Socket.guide(T, pl[0].at, pl[0].dir, (best as Node3D).global_position, -(best as Node3D).global_basis.y)
	guide_w = r[1]
	return r[0]
