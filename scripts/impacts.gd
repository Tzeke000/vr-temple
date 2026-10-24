extends Node
## Impacts — autoload. PHYSICS PASS 2 (Zeke 10-24 "keep doing passes on the physics engine").
##  · IMPACT SOUNDS: every prop that hits something makes the sound of its material, as loud as the hit (Kenney
##    "Impact Sounds", CC0 — assets/sfx/impact). Detected from the body's velocity change each tick (Jolt's contact
##    impulses are estimates and unreliable — research physics_toys §0), so it works the same on the peer that
##    simulates a prop and on everyone who only follows it (observed motion). Weight class from the impulse m·Δv.
##  · HAPTICS: a hit felt through what you're holding (VR) — a knock on the table, a clink of glasses.
##  · ROLLING RESISTANCE + SPIN FRICTION: Jolt has neither (a ball rolls until plain damping stops it, a spun
##    cylinder spins on), so on the peer simulating a round prop that's touching something: a resisting torque
##    M = μr·N·r against its roll, and a small torsional friction against spin about the contact normal.

const SFX := "res://assets/sfx/impact/"
## material -> [light, medium, heavy] sample families
const FAMILY := {
	"wood": ["impactWood_light", "impactWood_medium", "impactWood_heavy"],
	"metal": ["impactMetal_light", "impactMetal_medium", "impactMetal_heavy"],
	"glass": ["impactGlass_light", "impactGlass_medium", "impactGlass_heavy"],
	"ceramic": ["impactPlate_light", "impactPlate_medium", "impactPlate_heavy"],
	"stone": ["impactGeneric_light", "impactMining", "impactMining"],
	"plastic": ["impactGeneric_light", "impactGeneric_light", "impactPlank_medium"],
	"rubber": ["impactSoft_medium", "impactSoft_medium", "impactSoft_heavy"],
	"bouncy": ["impactSoft_medium", "impactSoft_medium", "impactSoft_heavy"],
	"foam": ["impactSoft_medium", "impactSoft_medium", "impactSoft_medium"]}
const QUIET := {"foam": -14.0, "rubber": -4.0, "bouncy": -4.0, "plastic": -2.0}
## rolling-resistance coefficient μr (dimensionless) on a hard floor — rubber/foam deform, steel barely does
const ROLL := {"rubber": 0.02, "bouncy": 0.012, "foam": 0.06, "plastic": 0.008, "wood": 0.006, "stone": 0.005,
	"ceramic": 0.004, "glass": 0.003, "metal": 0.002}
const SPIN_R := 0.012           # contact patch radius for torsional friction (m)
const MIN_DV := 0.55            # m/s of velocity change that counts as a hit
const POOL := 16
const HEAR_M := 30.0

var _streams := {}              # family -> [AudioStream x5]
var _players: Array[AudioStreamPlayer3D] = []
var _next := 0
var _prev_v := {}               # prop id -> Vector3 (velocity last tick)
var _prev_p := {}               # prop id -> Vector3 (position last tick, for followed props)
var _last := {}                 # prop id -> time of the last sound
var _audio := true
var heard: Array = []           ## the last impacts (tests + my body): [{id, mat, dv, kg, cls}]
var count := 0
var _t := 0.0

func _ready() -> void:
	_audio = DisplayServer.get_name() != "headless"
	if not _audio: return                  # headless (the server, bots): still JUDGES hits (breakage) — just no sound
	for mat in FAMILY:
		for fam in FAMILY[mat]:
			if _streams.has(fam): continue
			var arr := []
			for k in 5:
				var path := SFX + "%s_%03d.ogg" % [fam, k]
				if ResourceLoader.exists(path): arr.append(load(path))
			_streams[fam] = arr

## a prop was moved by hand (respawn, reset): its next velocity change is not a hit
func forget(id: String) -> void:
	_prev_v.erase(id); _prev_p.erase(id)

func _player() -> AudioStreamPlayer3D:
	if _players.size() < POOL:
		var p := AudioStreamPlayer3D.new(); p.bus = "SFX"; p.unit_size = 3.0; p.max_distance = HEAR_M
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p); _players.append(p); return p
	var q := _players[_next % POOL]; _next += 1
	return q

func play(at: Vector3, mat: String, dv: float, kg: float, size_m: float) -> void:
	var j := kg * dv
	var cls := 0 if j < 0.35 else (1 if j < 3.0 else 2)
	var fam: String = FAMILY.get(mat, FAMILY.wood)[cls]
	heard.append({"mat": mat, "dv": snappedf(dv, 0.01), "kg": snappedf(kg, 0.01), "cls": cls, "fam": fam})
	if heard.size() > 20: heard.pop_front()
	count += 1
	if not _audio: return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(at) > HEAR_M: return
	var arr: Array = _streams.get(fam, [])
	if arr.is_empty(): return
	var p := _player()
	p.stream = arr[randi() % arr.size()]
	p.global_position = at
	var loud: float = clamp(dv / 3.5, 0.06, 1.0) * clamp(pow(kg / 0.5, 0.25), 0.4, 1.4)
	p.volume_db = linear_to_db(loud) + float(QUIET.get(mat, 0.0))
	p.pitch_scale = clamp(randf_range(0.93, 1.07) * pow(0.25 / max(size_m, 0.03), 0.18), 0.7, 1.6)   # small things ring higher
	p.play()

func _physics_process(delta: float) -> void:
	if delta <= 0.0: return
	_t += delta
	var g := Vector3(0, -9.81, 0) * delta
	for id in Props._props:
		var p = Props._props[id]
		if not is_instance_valid(p): continue
		var pos: Vector3 = p.global_position
		var moving: bool = not p.sleeping
		var v: Vector3
		if p.freeze:                                       # followed (someone else simulates it): observed motion
			var pp: Vector3 = _prev_p.get(id, pos)
			_prev_p[id] = pos
			if pos.distance_to(pp) > 1.0: _prev_v.erase(id); continue        # teleported / reset
			v = (pos - pp) / delta
			moving = v.length_squared() > 1e-4 or _prev_v.has(id)
		else:
			v = p.linear_velocity
			var pp2: Vector3 = _prev_p.get(id, pos)
			_prev_p[id] = pos
			if pos.distance_to(pp2) > max(1.0, v.length() * delta * 3.0): _prev_v.erase(id); continue   # teleported (reset, respawn, out-of-world rescue): not a hit
		if not moving:
			_prev_v.erase(id); continue
		var held: bool = p.is_picked_up() or p.get("desktop_held") == true
		if not p.freeze and not p.contact_monitor:
			p.contact_monitor = true; p.max_contacts_reported = 4
		var pv: Vector3 = _prev_v.get(id, v)
		_prev_v[id] = v
		var dv := ((v - pv) - (g if not held else Vector3.ZERO)).length()
		if dv >= MIN_DV and dv < 40.0 and _t - float(_last.get(id, -1.0)) > 0.08:
			if held and (p.freeze or p.get_contact_count() == 0): pass       # a yank of the hand, not a hit
			else:
				_last[id] = _t
				play(pos, str(p.material_name), dv, p.mass, _size(p))
				_feel(p, dv)
				if not p.freeze or p.is_picked_up(): Breaks.maybe_break(p, dv)      # only the peer simulating it decides
		if not p.freeze and not held and str(p.shape_kind) in ["sphere", "cylinder"] and p.parts.is_empty() and p.get_contact_count() > 0:
			_roll(p, delta)                                # (flat faces already get torsional friction from Jolt's contact points)
	if _prev_v.size() > 400: _prev_v.clear(); _prev_p.clear()

static func _size(p) -> float:
	var s: Vector3 = p.size
	match str(p.shape_kind):
		"sphere": return s.x * 2.0
		"cylinder": return max(s.x * 2.0, s.y)
	return max(s.x, max(s.y, s.z)) if p.parts.is_empty() else 0.4

## rolling resistance + torsional (spin) friction for the round things I simulate
func _roll(p, delta: float) -> void:
	var w: Vector3 = p.angular_velocity
	if w.length_squared() < 0.09 and p.linear_velocity.length_squared() < 0.0025: return   # nearly still: let Jolt put it to sleep (a torque would wake it)
	var kind := str(p.shape_kind)
	var r: float = p.size.x
	var n := Vector3.UP
	var nf: float = p.mass * 9.81                          # resting on something: normal force ≈ weight
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
	if st == null: return
	var inv_i: Basis = st.inverse_inertia_tensor
	if abs(inv_i.determinant()) < 1e-12: return
	var I := inv_i.inverse()
	var tau := Vector3.ZERO
	if kind == "sphere" or kind == "cylinder":
		var w_roll := w - n * w.dot(n)                     # rolling part (axis in the floor plane)
		var mr: float = float(ROLL.get(str(p.material_name), 0.006)) * nf * r
		if w_roll.length() > 1e-3:
			var stop: float = (I * w_roll).length() / delta          # never more than what stops it this tick
			tau -= w_roll.normalized() * min(mr, stop)
	var w_spin := n * w.dot(n)                             # spinning about the contact normal (a top, a coin)
	if w_spin.length() > 1e-3:
		var ms: float = float(PhysicsMaterial3D_friction(p)) * nf * SPIN_R
		var stop2: float = (I * w_spin).length() / delta
		tau -= w_spin.normalized() * min(ms, stop2)
	if tau != Vector3.ZERO: p.apply_torque(tau)

static func PhysicsMaterial3D_friction(p) -> float:
	var pm = p.physics_material_override
	return pm.friction if pm else 0.6

## a hit felt through what I'm holding (VR)
func _feel(p, dv: float) -> void:
	if not p.is_picked_up(): return
	var c = p.get_picked_up_by_controller() if p.has_method("get_picked_up_by_controller") else null
	if c == null: return
	var side := "L" if str(c.tracker).begins_with("left") else "R"
	Haptics.pulse(side, clamp(0.15 + dv / 4.0, 0.15, 1.0), 0.04)
