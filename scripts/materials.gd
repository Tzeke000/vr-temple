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

## the coarse family the older systems (impact sounds, break thresholds, arrow 'hard' checks) still speak
static func family(id: String) -> String:
	var e := data(id)
	if e.is_empty(): return id
	var cat := str(e.get("category", ""))
	match cat:
		"metal_alloy": return "metal"
		"glass": return "glass"
		"ceramic": return "ceramic"
		"stone": return "stone"
		"wood": return "wood"
		"polymer": return "plastic"
		"elastomer": return "rubber"
		"foam": return "foam"
		"element":
			var v: Dictionary = e.get("visual", {}) if e.get("visual") is Dictionary else {}
			var mt = v.get("metallic")                    # (19 elements — gases etc. — carry metallic: null; int(null) threw, bug pass 3)
			return "metal" if mt != null and int(mt) == 1 else "stone"
	return "stone" if bool(e.get("brittle", false)) else "plastic"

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
