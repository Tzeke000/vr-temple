class_name Surfaces
## SURFACES (Zeke 10-24: "you need friction for surfaces as well, different things for different surfaces"). Every solid
## surface in the world gets a material — grip (friction), bounce/absorbency, and how much it slows a rolling thing.
##  · grip: Godot-Jolt takes the LOWER of the two frictions in a contact (ice beats rubber), so a slick surface makes
##    anything slide; a grippy one lets each object's own friction show.
##  · bounce: soft surfaces are ABSORBENT (Godot subtracts their bounce): a ball dies on grass/carpet, rings on stone.
##  · rolling: real rolling resistance depends on what you roll ON (a golf ball on a green ≈ 0.05–0.15, a steel ball on
##    steel ≈ 0.001 — research real_physics §1a): the prop's own μr × the surface's multiplier (prop._resist).
## Tagging: PBR textures carry their name (sandstone/travertine/monastery → stone, marble, wood); a material or body can
## carry meta "surface" to say exactly; untagged → stone. Done once after the world builds + for anything built later.

## (10-26 materials.json) a HARD floor carries bounce 0.34 and a moving thing carries (its real e − 0.34) — Godot-Jolt ADDS
## the two — so a ball on stone/tile/metal bounces with its measured coefficient of restitution. Soft floors stay absorbent.
const TABLE := {
	"stone":  {"f": 0.75, "b": 0.34,  "absorb": false, "roll": 1.0},
	"marble": {"f": 0.45, "b": 0.34,  "absorb": false, "roll": 0.6},
	"tile":   {"f": 0.6,  "b": 0.34,  "absorb": false, "roll": 0.9},
	"wood":   {"f": 0.55, "b": 0.3, "absorb": false, "roll": 1.3},
	"metal":  {"f": 0.4,  "b": 0.34,  "absorb": false, "roll": 0.7},
	"glass":  {"f": 0.3,  "b": 0.34,  "absorb": false, "roll": 0.6},
	"rubber": {"f": 1.0,  "b": 0.1,  "absorb": true,  "roll": 3.0},
	"carpet": {"f": 0.95, "b": 0.4,  "absorb": true,  "roll": 3.5},
	"grass":  {"f": 0.85, "b": 0.35, "absorb": true,  "roll": 5.0},
	"sand":   {"f": 0.9,  "b": 0.6,  "absorb": true,  "roll": 15.0},
	"ice":    {"f": 0.03, "b": 0.34,  "absorb": false, "roll": 0.3, "walk": 0.08}}

## WALKING FRICTION (10-27, Zeke+Vale spec §6 "player walks identically on ice and stone even though rolling balls behave
## differently"). A walker's feet need a minimum friction to push off and to stop — the REQUIRED coefficient of friction,
## Fh/Fv at heel strike / push-off, ≈ 0.20 for level walking (Redfern & DiPasquale; Redfern & Andres 1984; Hanson et al.
## 1999 — CDC/NIOSH "RCOF during level walking is predictive of slipping"). A floor that offers MORE than that walks
## normally (XR Tools' comfort acceleration is left alone: stone, wood, grass, carpet, even glass). One that offers LESS
## is traction-limited: the ground can only push you μ·m·g, so you can't speed up, turn or stop faster than μ·g — you
## slide. Shoes on ice: hard ice (−12 °C) 0.18–0.24 (Gao, Abeysekera et al. 2003/2004, Lund "slip resistant properties
## of footwear on ice"), melting/wet ice far lower; the lane is polished wet ice (props use f 0.03), so a shoe gets "walk"
## 0.08 ⇒ 0.78 m/s²: ~2 s to reach a walk, a ~1.5 m slide to stop. Every surface without "walk" uses its own f.
const WALK_RCOF := 0.20

static func walk_mu(collider: Object) -> float:
	if collider == null: return 1.0
	if collider.has_meta("surface"):
		var t: Dictionary = TABLE.get(str(collider.get_meta("surface")), TABLE.stone)
		return float(t.get("walk", t.f))
	if "material_name" in collider:                          # standing on a prop: its material's surface equivalent
		var t2: Dictionary = TABLE.get(PROP_AS.get(str(collider.material_name), "stone"), TABLE.stone)
		return float(t2.get("walk", t2.f))
	return 1.0

## the most horizontal acceleration (m/s²) the ground under you can give your feet; INF = normal walking (not limited)
static func walk_accel_cap(collider: Object, g: float) -> float:
	var mu := walk_mu(collider)
	return INF if mu >= WALK_RCOF else mu * g
## a PROP as the surface (a ball rolling on a crate / the seesaw): its material's equivalent
const PROP_AS := {"wood": "wood", "stone": "stone", "metal": "metal", "glass": "glass", "ceramic": "tile", "plastic": "tile",
	"rubber": "rubber", "bouncy": "rubber", "foam": "carpet"}
const TEXTURE_AS := {"sandstone": "stone", "travertine": "stone", "monastery": "stone", "marble": "marble", "wood": "wood"}
static var _mats := {}

static func material(surf: String) -> PhysicsMaterial:
	if _mats.has(surf): return _mats[surf]
	var t: Dictionary = TABLE.get(surf, TABLE.stone)
	var pm := PhysicsMaterial.new(); pm.friction = t.f; pm.bounce = t.b; pm.absorbent = t.absorb
	pm.resource_name = surf
	_mats[surf] = pm
	return pm

static func tag(sb: StaticBody3D, surf: String) -> void:
	if not TABLE.has(surf): surf = "stone"
	sb.set_meta("surface", surf)
	sb.physics_material_override = material(surf)

## what a static body is made of: its own meta → its mesh's material meta → the PBR texture name → stone
static func infer(sb: StaticBody3D) -> String:
	if sb.has_meta("surface"): return str(sb.get_meta("surface"))
	var mi := sb.get_parent() as MeshInstance3D
	if mi:
		var m: Material = mi.material_override if mi.material_override else (mi.mesh.surface_get_material(0) if mi.mesh and mi.mesh.get_surface_count() > 0 else null)
		if m:
			if m.has_meta("surface"): return str(m.get_meta("surface"))
			if TEXTURE_AS.has(m.resource_name): return TEXTURE_AS[m.resource_name]
	return "stone"

## tag every untagged static body under `root` (the world after it builds; a summoned stage)
static func tag_tree(root: Node) -> int:
	var n := 0
	for sb in root.find_children("*", "StaticBody3D", true, false):
		if sb.physics_material_override and sb.has_meta("surface"): continue
		tag(sb, infer(sb)); n += 1
	return n

## the surface under a rolling prop → multiplier on its rolling resistance (prop._resist)
static func roll_mult(collider: Object) -> float:
	if collider == null: return 1.0
	if collider.has_meta("surface"): return float(TABLE.get(str(collider.get_meta("surface")), TABLE.stone).roll)
	if "material_name" in collider: return float(TABLE.get(PROP_AS.get(str(collider.material_name), "stone"), TABLE.stone).roll)
	return 1.0

static func name_of(collider: Object) -> String:
	if collider == null: return ""
	if collider.has_meta("surface"): return str(collider.get_meta("surface"))
	if "material_name" in collider: return "prop:" + str(collider.material_name)
	return "?"
