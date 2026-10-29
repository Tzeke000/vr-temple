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
## 0.08 ⇒ 0.78 m/s². Every surface without "walk" uses its own f.
## (bug pass 3, research/blade_sounds_ice_moon_2026-10-28.md §2) the 0.08 is now MEASURED: 98 winter boots on the ASTM F2913
## rig averaged 0.08 on WET ice and 0.20 on dry (Hsu et al., Ergonomics 2016); ordinary shoes on wet ice < 0.05 (SATRA).
## Walking needs 0.17–0.20 (Lockhart; Strandberg 1983's 0.20 limit); stopping/turning 0.3–0.6 (Grönqvist 2001 review).
## HOW PEOPLE WALK ON IT: shorter steps, slower, flat-footed, stiff (Fong 2005; Cappellini 2010) — because the friction a step
## needs grows with how far the leg reaches: at a steady cadence the ground force leans by the leg angle, which scales with step
## length, so a walker shortens the step until it needs no more than the ice offers. Speed ∝ step length ⇒ the most you can
## WALK at was modelled as WALK_V·μ/RCOF (wet ice 0.56 m/s — superseded by MEASURED data below, bug pass 7). Faster than that only with momentum you brought (it slides
## off at μ·g), and every change — speeding up, turning, reversing, stopping — is limited to μ·g (walk_accel_cap).
## (A model built from those sources, not a measured ice walking speed — the closest measurement, Fossum & Ryeng 2021, is
## ~15 % slower on real winter sidewalks with mixed ice, where boots get far more than 0.08.)
## (bug pass 7, 10-28) NOW MEASURED — and the linear model was ~40 % too slow. Walkers on known-slippery floors, self-paced:
##   · Cappellini et al., J Neurophysiol 103:746 (2010): oiled polyethylene walkway, operational μ 0.06 ± 0.01 (shear/normal
##     in late stance, measured): 2.8 ± 0.5 km/h vs 4.8 ± 0.9 on a normal floor (n = 6, 13 trials each) = 0.58 of normal;
##     first trial 1.96 km/h (0.41), last 3.15 km/h (0.66) — they got faster with practice. Stride length barely changed
##     (0.83 → 0.78 m); the CYCLE got longer (1.71 s first trial) — they slowed the cadence, not just the step.
##   · Fong, Hong & Li, ISBS 2004 (construction walkways, 12 men): DCOF 0.588 → 1.006 m/s, 0.194 → 0.897, 0.140 → 0.794
##     (0.79 of the slip-resistant pace).
##   · Larsson et al., IJERPH 16:2451 (2019): on rink ice WITH anti-slip devices (DCOF 0.20–0.54) comfortable 1.22–1.40 m/s vs
##     1.39 on concrete — at ≥ 0.20 people walk about normally (= WALK_RCOF: no cap there, as before).
## ⇒ the cap is WALK_V × a piecewise-linear fit of those fractions against the grip as an Earth-equivalent μ (μ·g / g_earth —
## the horizontal acceleration a step needs at a given speed doesn't depend on g, so the Moon maps by the same grip):
## (0, 0) · (0.06, 0.58) · (0.14, 0.79) · (0.194, 0.89) · ≥ 0.20 uncapped. Wet ice 0.08 ⇒ 0.63 × 1.4 = 0.88 m/s; stone on
## the Moon (1.2 m/s² ⇒ 0.122) ⇒ 1.04 m/s. Below 0.06 the line to (0, 0) is an EXTRAPOLATION (no data found).
const WALK_FRAC := [[0.0, 0.0], [0.06, 0.58], [0.14, 0.79], [0.194, 0.89], [0.20, 0.89]]
const WALK_RCOF := 0.20
const WALK_V := 1.4               ## comfortable level walking speed (m/s) — what a step that needs WALK_RCOF carries you at

static func walk_mu(collider: Object) -> float:
	if collider == null: return 1.0
	if collider.has_meta("surface"):
		var t: Dictionary = TABLE.get(str(collider.get_meta("surface")), TABLE.stone)
		return float(t.get("walk", t.f))
	if "material_name" in collider:                          # standing on a prop: its material's surface equivalent
		var t2: Dictionary = TABLE.get(PROP_AS.get(str(collider.material_name), "stone"), TABLE.stone)
		return float(t2.get("walk", t2.f))
	return 1.0

## The GRIP a floor gives your feet is a horizontal ACCELERATION, μ·g — not μ alone (bug pass 3, MOON): a normal walk needs
## WALK_RCOF·g_earth = 1.96 m/s² of it. Stone on Earth gives 7.4 (walks normally); wet ice on Earth 0.78; STONE ON THE MOON
## 0.75·1.62 = 1.2 — the same boots on the same rock can't stop or turn you faster than that, which is why Apollo crews needed
## 2–3 steps to stop and looked 4–5 steps ahead (Aldrin, ALSJ Apollo 11 gaits; research 2026-10-28 §3).
const G_EARTH := 9.81

## the most horizontal acceleration (m/s²) the ground under you can give your feet; INF = normal walking (not limited)
static func walk_accel_cap(collider: Object, g: float) -> float:
	var grip := walk_mu(collider) * g
	return INF if grip >= WALK_RCOF * G_EARTH else grip
## the fastest you can WALK on it (m/s): INF = not limited; below a normal walk's grip, the MEASURED slippery-floor pace
## (WALK_FRAC above: wet ice 0.88 m/s; stone on the Moon 1.04 m/s — suited Apollo walkers broke into a lope near 0.7 m/s,
## Froude 0.36 ± 0.11, Carr & McGee 2009; unsuited parabolic-flight walkers near 1.4, De Witt 2014)
static func walk_speed_cap(collider: Object, g := G_EARTH) -> float:
	return walk_speed_for_grip(walk_mu(collider) * g)
static func walk_speed_for_grip(grip: float) -> float:
	if grip >= WALK_RCOF * G_EARTH: return INF
	var mu_eq := maxf(grip, 0.0) / G_EARTH
	for k in range(1, WALK_FRAC.size()):
		var a: Array = WALK_FRAC[k - 1]; var b: Array = WALK_FRAC[k]
		if mu_eq <= float(b[0]):
			return WALK_V * lerpf(float(a[1]), float(b[1]), (mu_eq - float(a[0])) / (float(b[0]) - float(a[0])))
	return WALK_V * float(WALK_FRAC[-1][1])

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
