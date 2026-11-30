extends RefCounted
## WIND SOURCES (fire5a-1113, Zeke 11-13 in VR 13:44: "FLAME THRUST = WIND … one wind system, fans and flames alike").
## ONE model for every blower: a jet of air along an axis from an origin, widening as it goes (radius r0 + k·along) and
## fading linearly to 0 at its length — force_fields.gd's FAN uses cone_at() for its jet, every FLAME JET / flight thrust
## registers itself here each tick (fire_casts.gd), and:
##   · CLOTH (cloth.gd _air) adds wind_at(its anchor) to its own blower (extra_wind) — flags + banners flap in a flame's wash
##   · light PROPS get the fan's aerodynamic drag F = ½ρ·Cd·A·|w − v|(w − v) (ρ 1.2, Cd 1, A its cross-section) — push()
##     (only props THIS peer simulates: not frozen, like the fan). A foam ball tumbles away, a crate barely notices.
## Sources expire on their own (TTL_S) — a jet that stops being refreshed (released, the stream lost) stops blowing.
const TTL_S := 0.3
const RHO_CD_HALF := 0.6                ## ½ · ρ 1.2 kg/m³ · Cd 1
const SCAN_S := 0.1                     ## the props near a jet are re-found at 10 Hz (the force goes on every physics tick)
const PROP_MASK := 1 << 2

static var sources := {}                ## key -> {at, dir, w, len, r0, k, t}
static var pushes := 0                  ## (tests) drag forces applied
static var _bodies: Array = []          ## props inside some jet's reach (cached at SCAN_S)
static var _scan_t := -1.0

## the jet profile: wind (m/s, world) at pos from a blower at o along d (unit): w0 at the mouth, 0 at len, radius r0 + k·along,
## 40 % weaker at its edge than on its axis (the fan's measured model, force_fields.gd 10-26)
static func cone_at(o: Vector3, d: Vector3, w0: float, length: float, r0: float, k: float, pos: Vector3) -> Vector3:
	if d.length() < 0.001 or length <= 0.0 or w0 <= 0.0: return Vector3.ZERO
	var dn := d.normalized()
	var rel := pos - o
	var along := rel.dot(dn)
	if along <= 0.0 or along >= length: return Vector3.ZERO
	var radial := (rel - dn * along).length()
	var spread := r0 + along * k
	if radial >= spread: return Vector3.ZERO
	return dn * w0 * (1.0 - along / length) * (1.0 - radial / spread * 0.6)

static func now() -> float: return Time.get_ticks_msec() / 1000.0

## a blower this tick (refresh it every tick / stream update; it lapses after TTL_S)
static func put(key: String, o: Vector3, d: Vector3, w0: float, length: float, r0: float, k := 0.3) -> void:
	if not o.is_finite() or not d.is_finite() or d.length() < 0.01: return
	sources[key] = {"at": o, "dir": d.normalized(), "w": w0, "len": length, "r0": r0, "k": k, "t": now()}

static func drop(key: String) -> void:
	sources.erase(key)

static func _expire() -> void:
	var t := now()
	for key in sources.keys(): if t - float(sources[key].t) > TTL_S: sources.erase(key)

## the summed wind of every live source at pos (m/s, world)
static func wind_at(pos: Vector3) -> Vector3:
	if sources.is_empty(): return Vector3.ZERO
	_expire()
	var w := Vector3.ZERO
	for key in sources:
		var s: Dictionary = sources[key]
		w += cone_at(s.at, s.dir, float(s.w), float(s.len), float(s.r0), float(s.k), pos)
	return w

## aerodynamic drag on a prop in wind w (N): ½ρCdA·|w − v|(w − v) — 0 outside any wind (no generic air drag here)
static func drag_force(p, w: Vector3) -> Vector3:
	if w.length() < 0.05: return Vector3.ZERO
	var vrel: Vector3 = w - (p.linear_velocity as Vector3)
	return vrel * vrel.length() * RHO_CD_HALF * cross_section(p)

static func cross_section(p) -> float:
	var s: Vector3 = p.size
	match str(p.shape_kind):
		"sphere": return PI * s.x * s.x
		"cylinder": return 2.0 * s.x * s.y
	if not (p.parts as Array).is_empty(): return 0.05
	return (s.x * s.y + s.y * s.z + s.x * s.z) / 3.0

## every physics tick on every peer (fire_casts.gd): the flame jets' wind pushes the loose props this peer simulates
static func push(space: PhysicsDirectSpaceState3D) -> void:
	if sources.is_empty():
		_bodies.clear(); return
	_expire()
	var t := now()
	if space != null and t - _scan_t >= SCAN_S:
		_scan_t = t; _bodies.clear()
		var seen := {}
		for key in sources:
			var s: Dictionary = sources[key]
			var half: float = float(s.len) * 0.5
			var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new()
			sp.radius = half + float(s.r0) + float(s.k) * float(s.len)
			q.shape = sp; q.transform = Transform3D(Basis(), (s.at as Vector3) + (s.dir as Vector3) * half); q.collision_mask = PROP_MASK
			for r in space.intersect_shape(q, 48):
				var b = r.collider
				if b is RigidBody3D and not seen.has(b) and b.get("prop_id") != null: seen[b] = true; _bodies.append(b)
	for b in _bodies:
		if not is_instance_valid(b) or b.freeze or not b.is_inside_tree() or b.get_meta("broken", false): continue
		var f := drag_force(b, wind_at((b as Node3D).global_position))
		if f.length() < 1e-4: continue
		if b.sleeping: b.sleeping = false
		PhysSafe.force(b, f, "wind_sources.gd:push"); pushes += 1
