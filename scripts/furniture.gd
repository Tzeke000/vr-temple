extends RefCounted
## FURNITURE (kitdrip-1109, Zeke 11-09: "build a singular chair you could copy-paste over a couch / other furniture"). DATA-DRIVEN:
## every piece is ONE row of res://data/furniture.json — {model, size, mass_kg, material, collider: [{s, c, m}], grips, credit}
## — built here into an ordinary grabbable prop (prop.gd): the collider = the row's simple BOXES glued into one body (prop.gd
## `parts`: mass split by volume × density, then mass_kg wins; centre of mass from the parts), the look = the row's model
## (prop.gd `vis_model`, physics unchanged). A couch / table / stool is a new row, not new code.
##   var chair: RigidBody3D = Furniture.make("chair_office", "f_chair_0")    (then position it, add_child, Props.register)
const PATH := "res://data/furniture.json"
static var _rows := {}

static func rows() -> Dictionary:
	if _rows.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f == null: return {}
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			for k in d:
				if not str(k).begins_with("_"): _rows[k] = d[k]
	return _rows

static func row(kind: String) -> Dictionary:
	return rows().get(kind, {})

static func _v3(a) -> Vector3: return Vector3(float(a[0]), float(a[1]), float(a[2]))

## the row's collider as prop.gd parts (one glued body)
static func parts_of(r: Dictionary) -> Array:
	var out: Array = []
	for b in r.get("collider", []):
		out.append({"k": "box", "s": _v3(b.s), "c": Color(0.2, 0.2, 0.22), "m": str(b.get("m", r.get("material", "wood"))),
			"o": Transform3D(Basis(), _v3(b.c))})
	return out

## a new (not yet in the tree) furniture prop of `kind` with prop id `id` — null if the row is missing
static func make(kind: String, id: String) -> RigidBody3D:
	var r := row(kind)
	if r.is_empty(): return null
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.name = id
	p.material_name = str(r.get("material", "wood"))
	p.parts = parts_of(r)
	p.mass_kg = float(r.get("mass_kg", 0.0))
	if p.mass_kg > 0.0: p.set("mass_why", "the real product's mass (data/furniture.json): a frame + cushions, not solid %s" % p.material_name)
	p.vis_model = str(r.get("model", ""))
	var gr: Array = []
	for g in r.get("grips", []):
		gr.append({"at": _v3(g.at), "curl": Vector2(float(g.curl[0]), float(g.curl[1])), "reach": float(g.get("reach", 0.12))})
	p.grips = gr
	p.set_meta("furniture", kind)
	return p

## (kitdrip2-1109) SPAWN ANY ROW BY ID (tests + placement): make it, place it at `xf` (its origin = the bottom centre, front +Z),
## add it under `parent` and register it as an ordinary prop. id "" ⇒ "fx_<kind>_<n>". null if the row is missing.
static var _spawned := 0
static func spawn(parent: Node, kind: String, xf: Transform3D, id := "") -> RigidBody3D:
	if id == "":
		id = "fx_%s_%d" % [kind, _spawned]; _spawned += 1
	var p := make(kind, id)
	if p == null: return null
	p.transform = xf
	parent.add_child(p); Props.register(p)
	return p
