extends RefCounted
## MATERIALS (Zeke 10-26: "the physics engine does all the work of how objects react — not special cases. Every element on
## the periodic table plus ceramics, glass, alloys, plastics … rough or smooth … and visual materials too").
## One source of truth: res://data/materials.json (193 real materials — all 118 elements + engineering materials — every
## number tagged measured / reference / derived / class_estimate; built by tools/build_materials.py; research
## research/materials_database_2026-10-26.md). Use:  const Materials = preload("res://scripts/materials.gd")
##
## Godot 4.7's Jolt combines a contact's friction as the LOWER of the two (|min|) and its bounce as the SUM (clamped) — so:
##  · friction = the material's SELF-MATED value (mean of static + kinetic); a pair is then governed by the slicker partner
##    (ice, PTFE, oily steel win) — exact for same-on-same, right in kind for mixed pairs
##  · bounce: a moving thing carries e − 0.34, hard floors carry 0.34 (surfaces.gd) ⇒ a ball on a hard floor bounces with its
##    real coefficient of restitution e; soft floors subtract (absorbent)
##  · a FINISH (polished/smooth/matte/rough/sandblasted/wet/oily/icy) scales friction + bounce and sets visual roughness
## Legacy short names ("wood", "metal", "stone", "glass", "plastic", "rubber", "foam", "ceramic", "bouncy") resolve through the
## database's aliases, so every existing prop keeps working.

const PATH := "res://data/materials.json"
const HARD_FLOOR_BOUNCE := 0.34
static var _db := {}
static var _phys := {}
static var _vis := {}
static var _beh := {}
static var _rows := {}
const BEHAVIOUR_PATH := "res://data/material_behaviour.json"

static func _load() -> void:
	if not _db.is_empty(): return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null: push_error("materials.json missing"); _db = {"materials": {}, "aliases": {}, "finishes": {}}; return
	var d = JSON.parse_string(f.get_as_text())
	_db = d if d is Dictionary else {"materials": {}, "aliases": {}, "finishes": {}}
	var fx := FileAccess.open("res://data/materials_extra.json", FileAccess.READ)   # game additions (foods …), same fields
	if fx:
		var x = JSON.parse_string(fx.get_as_text())
		if x is Dictionary and x.get("materials") is Dictionary:
			for k in x.materials: _db.materials[k] = x.materials[k]
	# (DK-96) the GAME BEHAVIOUR layer: per-class blade/sound/surface/break rows + per-material overrides, its extra
	# materials and aliases — same registry, one file per concern (material_behaviour.json)
	var fb := FileAccess.open(BEHAVIOUR_PATH, FileAccess.READ)
	var b = JSON.parse_string(fb.get_as_text()) if fb else null
	_beh = b if b is Dictionary else {"classes": {}, "materials": {}}
	if not _beh.has("classes"): push_error("material_behaviour.json missing/invalid")
	for k in _beh.get("extra_materials", {}): _db.materials[k] = _beh.extra_materials[k]
	if not _db.has("aliases"): _db["aliases"] = {}
	for k in _beh.get("aliases", {}): _db.aliases[k] = _beh.aliases[k]

## the canonical id for a name (an id, or a legacy/alias name); "" when unknown
static func resolve(id: String) -> String:
	_load()
	var m: Dictionary = _db.get("materials", {})
	if m.has(id): return id
	var a: Dictionary = _db.get("aliases", {})
	if a.has(id) and m.has(str(a[id])): return str(a[id])
	return ""

static func has(id: String) -> bool: return resolve(id) != ""

static func data(id: String) -> Dictionary:
	_load()
	var r := resolve(id)
	return _db.materials[r] if r != "" else {}

static func ids() -> Array:
	_load(); return _db.get("materials", {}).keys()

static func _num(e: Dictionary, k: String, dflt: float) -> float:
	var v = e.get(k)
	return float(v) if v != null else dflt

static func density(id: String, dflt := 1000.0) -> float:
	return _num(data(id), "density_kg_m3", dflt)

static func _finish(finish: String) -> Dictionary:
	_load()
	var fd = _db.get("finishes", {}).get(finish)
	return fd if fd is Dictionary else {}

## the friction this material should carry in Godot-Jolt (self-mated; finish applied)
static func friction(id: String, finish := "smooth", grip := false) -> float:
	var e := data(id)
	if e.is_empty(): return 0.6
	var fs := _num(e, "friction_static", -1.0); var fk := _num(e, "friction_kinetic", -1.0)
	var mu := 0.6
	if fs >= 0.0 and fk >= 0.0: mu = fs if grip else 0.5 * (fs + fk)
	elif fs >= 0.0: mu = fs
	elif e.get("jolt") is Dictionary: mu = float(e.jolt.get("friction", 0.6))
	var fd := _finish(finish)
	if fd.has("friction_static_override") and fd.friction_static_override != null:
		mu = float(fd.friction_static_override) if grip else 0.5 * (float(fd.friction_static_override) + float(fd.get("friction_kinetic_override", fd.friction_static_override)))
	else:
		mu *= float(fd.get("friction_static_mult" if grip else "friction_kinetic_mult", 1.0) if fd.get("friction_static_mult" if grip else "friction_kinetic_mult") != null else 1.0)
	return clampf(mu, 0.0, 2.0)

## coefficient of restitution (a ball of it on a rigid flat, ~2 m/s), finish applied
static func restitution(id: String, finish := "smooth") -> float:
	var e := _num(data(id), "restitution", 0.4)
	var fd := _finish(finish)
	return clampf(e * float(fd.get("restitution_mult", 1.0) if fd.get("restitution_mult") != null else 1.0), 0.0, 0.98)

## a moving body's PhysicsMaterial (cached per id+finish)
static func physics_material(id: String, finish := "smooth") -> PhysicsMaterial:
	var key := id + "|" + finish
	if _phys.has(key): return _phys[key]
	var pm := PhysicsMaterial.new()
	pm.friction = friction(id, finish)
	var b := restitution(id, finish) - HARD_FLOOR_BOUNCE
	pm.absorbent = b < 0.0
	pm.bounce = absf(b)
	var j = data(id).get("jolt")
	if j is Dictionary and bool(j.get("absorbent", false)) and b >= 0.0: pm.absorbent = true
	_phys[key] = pm
	return pm

static func brittle(id: String) -> bool: return bool(data(id).get("brittle", false))
static func ferromagnetic(id: String) -> bool: return str(data(id).get("magnetic", "")) == "ferromagnetic"
static func category(id: String) -> String: return str(data(id).get("category", ""))

## ---------------------------------------------------------------- DK-96: THE MATERIAL CLASS + its behaviour
## Zeke 11-12/13: "everything that happens to be wood automatically gets the properties of wood — you can stab through it,
## cut it, throw it, and the SIZE decides the WEIGHT"; "every material: asphalt gets asphalt's, concrete gets concrete's".
## Every material id belongs to ONE class (wood, metal, glass, ceramic, stone, brick, concrete, asphalt, plastic, composite,
## rubber, foam, leather, cloth, paper, flesh, food, ice, snow, sand, soil, grass, bone, wax, liquid); the class carries the
## game behaviour (data/material_behaviour.json), a material may override single fields (oak bites harder than pine).
## Anything that needs a material's behaviour asks HERE — no per-system material tables (pierce/blade/impact/surface/break).

## the class of an id / alias / class name ("" = unknown)
static func cls(key: String) -> String:
	_load()
	var r := resolve(key)
	if r == "":
		return key if _beh.get("classes", {}).has(key) else ""
	var mo = _beh.get("materials", {}).get(r)
	if mo is Dictionary and mo.has("class"): return str(mo["class"])
	var e: Dictionary = _db.materials[r]
	var cat := str(e.get("category", ""))
	var m: Dictionary = _beh.get("class_of_category", {})
	if m.has(cat): return str(m[cat])
	if cat == "element":
		var v: Dictionary = e.get("visual", {}) if e.get("visual") is Dictionary else {}
		var mt = v.get("metallic")                    # (19 elements — gases etc. — carry metallic: null; int(null) threw, bug pass 3)
		return "metal" if mt != null and int(mt) == 1 else "stone"
	return "stone" if bool(e.get("brittle", false)) else "plastic"

## a known material (id, alias) or a class name
static func known(key: String) -> bool: return cls(key) != ""

## the behaviour row of a material: its class's fields with the material's own overrides on top (cached)
static func row(key: String) -> Dictionary:
	_load()
	if _rows.has(key): return _rows[key]
	var c := cls(key)
	var out: Dictionary = (_beh.get("classes", {}).get(c if c != "" else "stone", {}) as Dictionary).duplicate(true)
	out["class"] = c if c != "" else "stone"
	var r := resolve(key)
	var mo = _beh.get("materials", {}).get(r) if r != "" else null
	if mo is Dictionary:
		for k in mo: if k != "class" and not str(k).begins_with("_"): out[k] = mo[k]
	out["id"] = r if r != "" else key
	_rows[key] = out
	return out

## the coarse family older systems speak = the CLASS (kept as the name every caller already uses)
static func family(id: String) -> String:
	var c := cls(id)
	return c if c != "" else id

static func pierce_row(key: String) -> Array: return row(key).get("pierce", [-1.0, 0.0, 0.0, 0.0])
static func pierceable(key: String) -> bool: return float(pierce_row(key)[0]) >= 0.0
## (melee6b-1114) ENTRY strength in MPa (N/mm²) — melee.gd pressure test (BONELAB surface megaPascal); −1 = never (not pierceable)
static func entry_mpa(key: String) -> float: return float(row(key).get("mpa", 5.0)) if pierceable(key) else -1.0
## (guns6b-1114, tri6b-1115) a BULLET's penetration resistance through it: 0 = nothing … 1 = stops it (absent / unknown = 1). Was
## firearms.gd's own PEN table — materials M8 (one registry).
static func bullet_r(key: String) -> float: return float(row(key).get("bullet_r", 1.0)) if known(key) else 1.0
static func blade_sound(key: String) -> Array: return row(key).get("blade", ["stone", 1.0, 0.0])
static func impact_sound(key: String) -> Array: return row(key).get("sound", ["impactGeneric_light", "impactMining", "impactMining"])
static func quiet_db(key: String) -> float: return float(row(key).get("quiet_db", 0.0))
static func hardness(key: String, dflt := 1.0) -> float: return float(row(key).get("hard", dflt)) if known(key) else dflt
static func break_limit(key: String) -> float:
	var b = row(key).get("break")
	return float(b) if b != null else -1.0
static func roll_mu(key: String) -> float: return float(row(key).get("roll", 0.006))
static func surface(key: String) -> Dictionary: return row(key).get("surface", {"f": 0.75, "b": 0.34, "absorb": false, "roll": 1.0})
static func deflect(key: String) -> Array: return row(key).get("deflect", [0.3, 0.45])
static func roll_cyl(key: String) -> float: return float(row(key).get("roll_cyl", 0.03))
static func quiet_roll(key: String) -> float: return float(row(key).get("quiet_roll", 0.0))
static func roll_pitch(key: String) -> float: return float(row(key).get("roll_pitch", 0.9))
static func footstep(key: String) -> String: return str(row(key).get("footstep", "footstep_concrete"))
## (mech7a-1117) the real bullet-impact file a BULLET hit on it layers over the generic thud ("" = none) — was firearms.gd's own
## BULLET_SFX table (materials M8: one registry). An unknown key has none (row() would fall back to stone).
static func bullet_sfx(key: String) -> String: return str(row(key).get("bullet_sfx", "")) if known(key) else ""
const IMPACT_FX_DEFAULT := {"sparks": false, "chips": false, "dust": true, "light": false, "dust_col": [0.55, 0.52, 0.48]}
## (mech7a-1117) what a bullet impact on it SHOWS: {sparks, chips, dust, light, dust_col: Color} — was gun_fx.gd's own SPARKY / CHIPPY /
## DUST_COL tables (materials M8). An unknown key = the defaults (no sparks/chips, grey dust).
static func impact_fx(key: String) -> Dictionary:
	var out := IMPACT_FX_DEFAULT.duplicate(true)
	if known(key):
		var x = row(key).get("impact_fx")
		if x is Dictionary: for k in x: out[k] = x[k]
	var dc: Array = out.dust_col
	out.dust_col = Color(float(dc[0]), float(dc[1]), float(dc[2]))
	for k in ["sparks", "chips", "dust", "light"]: out[k] = bool(out[k])
	return out
static func classes() -> Array: _load(); return _beh.get("classes", {}).keys()

## WHICH SOUND a contact between two materials makes (DK-96, Zeke 11-12: the axe into the wooden board "gives the GLASS-
## BREAKING sound almost"; the SONIC-1 on the floor too): the PAIR decides, not the moving thing alone — soft things deaden
## (rank 100), glass rings (90), porcelain clinks (80), wood thunks even under a steel axe (70), metal clangs on stone (60) …
## the higher sound_rank of the two plays; a tie, or an unknown other side, plays the mover's. Returns the CLASS whose sound plays.
static func impact_pair(mover: String, other: String) -> String:
	var a := row(mover); var ca := str(a["class"])
	if other == "" or not known(other): return ca
	var b := row(other)
	return str(b["class"]) if int(b.get("sound_rank", 0)) > int(a.get("sound_rank", 0)) else ca

## a PBR material for it (cached): measured albedo, metallic, roughness by finish, glass/clear plastics transmissive
static func visual(id: String, finish := "smooth", tint := Color.WHITE) -> StandardMaterial3D:
	var key := id + "|" + finish + "|" + str(tint)
	if _vis.has(key): return _vis[key]
	var e := data(id)
	var v: Dictionary = e.get("visual", {}) if e.get("visual") is Dictionary else {}
	var m := StandardMaterial3D.new()
	var a = v.get("albedo_srgb")
	m.albedo_color = (Color(a[0], a[1], a[2]) if a is Array and a.size() >= 3 else Color(0.7, 0.7, 0.7)) * tint
	m.metallic = float(v.get("metallic", 0))
	var rough = _finish(finish).get("roughness")
	m.roughness = float(rough) if rough != null else float(v.get("roughness_smooth", 0.5) if v.get("roughness_smooth") != null else 0.5)
	var tr := float(v.get("transmission", 0.0) if v.get("transmission") != null else 0.0)
	if tr > 0.3:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = clampf(1.0 - tr * 0.85, 0.12, 1.0)
		m.metallic_specular = 0.9
	_vis[key] = m
	return m
