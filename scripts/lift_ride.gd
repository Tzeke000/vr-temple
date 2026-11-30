class_name LiftRide
extends Node
## A LIFT IS A RIDE, NOT A TELEPORT (telesafe-1106, Zeke 11-06 12:3x: "you're just moving from one place to another fast. It's
## still measured. It's not instant"). A lift pad (the Spleef lift: the street pad by the tower ↔ the roof deck) carries the
## local player along a fixed path — up the face, over the parapet, down onto the landing — moved EVERY PHYSICS TICK, never a
## jump. Each leg eases in and out with a raised cosine (speed starts and ends at zero, no step in acceleration — the elevator's
## S-curve, tower_lift.gd), at most VMAX on its fastest leg, so the server's head-travel budget (Net.HEAD_V_MAX 150 m/s) measures
## it like any motion: no pass, no exemption, no [netsafe] line. A glowing disc rides under your feet (a floor to look at in VR).
##
## SERVER-AUTHORITATIVE: stepping on the pad asks the server (Net.lift_ride_up); it checks its own copy of you stands on that pad and
## sends the ride back (Net.lift_ride_go); offline you are the authority. Webs are dropped and velocity zeroed at the start (the old
## lift's behaviour); collisions are off for the rider while it rides (the path runs 0.9 m off the tower face and over the
## parapet — a ride must not snag), restored at the end.
##
## Lifts register by name on every peer as the world builds (register()); mp/teleports rides every one end to end.

const VMAX := 25.0                   ## m/s, the fastest any leg may go (peak of its raised cosine)
const LEG_MIN_S := 1.0               ## a short leg still takes this long (comfort: no flick)
const COOL_S := 1.5                  ## after arriving, the pads ignore you this long

## name -> {pts: [Vector3 world feet …], r: trigger radius (m, around pts[0], x/z), dy: trigger height tolerance}
static var rides := {}
static var done := 0                 ## (tests) rides finished by the local player
static var max_speed := 0.0          ## (tests) the fastest the local player was carried (m/s)
static var max_step := 0.0           ## (tests) the largest per-tick step (m)
static var active: LiftRide = null
static var last_end := -100.0

## (integ3-1106) EXIT: drop the static node ref + registry before GDScript teardown (see Teleport.reset; called by Net._exit_tree)
static func reset() -> void:
	rides.clear(); active = null

## `vmax` (d7c-look-1115, the City Hall penthouse lift): an optional per-LEG peak speed (m/s, one per leg; missing = VMAX) — a
## 755 m shaft leg at 48 m/s (≈ the Lumen Tower express car's 45 m/s cruise) and slow 4 m/s glides in through the glass. Every
## peak stays under Net.HEAD_V_MAX (150 m/s): the server's head-travel budget measures it like any motion.
## `cab` (d7c-vert-1115, the skywalk towers' PUBLIC LIFTS — Zeke 11-14 VR: "Street · Public Lift · Ground Floor acts like a
## TELEPORT" → a real elevator ride): {a: the door's outward normal at the start, b: …at the end, until: the index of the pt where
## the cabin STOPS (the rider then walks out through door b on the last legs)}. The rider rides inside a CLOSED CABIN (floor, walls,
## ceiling light, sliding doors) that moves with them: door a closes during the first dwell (a zero-length leg = LEG_MIN_S), door b
## opens during the dwell before `until`. Light, not matter (no collider: the rider's collisions are off while riding anyway).
static func register(name: String, pts: Array, r: float, dy := 2.0, vmax: Array = [], cab := {}) -> void:
	for p in pts: if not (p as Vector3).is_finite(): return
	rides[name] = {"pts": pts, "r": r, "dy": dy, "v": vmax, "cab": cab}

## seconds into ride `name` when the rider reaches pts[i]
static func t_at(name: String, i: int) -> float:
	var r = rides.get(name)
	if r == null: return 0.0
	var t := 0.0
	for j in mini(i, r.pts.size() - 1): t += leg_s((r.pts[j] as Vector3).distance_to(r.pts[j + 1]), leg_v(r, j))
	return t

## seconds a leg of `d` metres takes (peak speed v)
static func leg_s(d: float, v := VMAX) -> float:
	return maxf(LEG_MIN_S, PI * d / (2.0 * v))

## leg i's peak speed on ride r
static func leg_v(r: Dictionary, i: int) -> float:
	var vs: Array = r.get("v", [])
	return float(vs[i]) if i < vs.size() and float(vs[i]) > 0.0 else VMAX

static func total_s(name: String) -> float:
	var r = rides.get(name)
	if r == null: return 0.0
	var t := 0.0
	for i in r.pts.size() - 1: t += leg_s((r.pts[i] as Vector3).distance_to(r.pts[i + 1]), leg_v(r, i))
	return t

## where the rider's feet are `t` s into the ride (and false once it's over)
static func at(name: String, t: float) -> Array:
	var r = rides.get(name)
	if r == null: return [Vector3.INF, false]
	var pts: Array = r.pts
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]; var b: Vector3 = pts[i + 1]
		var ls := leg_s(a.distance_to(b), leg_v(r, i))
		if t < ls: return [a.lerp(b, 0.5 * (1.0 - cos(PI * t / ls))), true]
		t -= ls
	return [pts.back(), false]

## is the local player standing at the start of `name`? (feet)
static func on_start(name: String, feet: Vector3) -> bool:
	var r = rides.get(name)
	if r == null or not feet.is_finite(): return false
	var s: Vector3 = r.pts[0]
	return Vector2(feet.x - s.x, feet.z - s.z).length() < float(r.r) and absf(feet.y - s.y) < float(r.dy)

## the local player stepped on a pad: ask the authority
static func request(name: String) -> void:
	if active != null or Time.get_ticks_msec() / 1000.0 - last_end < COOL_S: return
	if Net.online() and not Net.is_server: Net.lift_request(name)
	else: start(name)

## (server) may peer `id` (its head at `head`) start `name`?
static func allowed(name: String, head: Vector3) -> bool:
	return on_start(name, head - Vector3(0, 1.5, 0)) or on_start(name, head - Vector3(0, 0.3, 0))

## the authority said go: carry the local player
static func start(name: String) -> void:
	if active != null or not rides.has(name) or Net.world == null or Net.world.player == null: return
	var n := LiftRide.new(); n.ride = name; n.name = "LiftRide"
	Net.world.add_child(n)
	active = n

var ride := ""
var t := 0.0
var _me = null
var _masks := []
var _disc: MeshInstance3D
var _prev := Vector3.INF

func _ready() -> void:
	process_physics_priority = -60              # before the players (and the elevator, −50) step
	_me = Net.world.player
	var me = _me
	print("[lift] ride %s (%.1f s)" % [ride, total_s(ride)])
	# the old lift's behaviour: webs dropped, flight off, velocity zeroed
	if me is CharacterBody3D:
		if me.get("_web") and me._web.any(): me._web.release_all(Vector3.ZERO)
		var fl = me.get("_fly")
		if fl != null: fl.flying = false
	elif me.get("body") != null:
		var pw = me.find_child("PowerWebVR", true, false)
		if pw and pw.has_method("drop_all"): pw.drop_all()
		if pw and pw.get("fly") != null: pw.fly.flying = false
	if me.get("_puppet") is Array: me._puppet.clear()          # (my bot: a ride ends any scripted motion)
	for cb in _bodies():
		_masks.append([cb, cb.collision_mask]); cb.collision_mask = 0; cb.velocity = Vector3.ZERO
	_disc = MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.7; cm.bottom_radius = 0.75; cm.height = 0.05
	_disc.mesh = cm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.5, 0.2, 0.45); m.emission_enabled = true; m.emission = Color(1.0, 0.4, 0.9)
	m.emission_energy_multiplier = 1.4; _disc.material_override = m; _disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.top_level = true; add_child(_disc)
	var cab: Dictionary = rides[ride].get("cab", {})
	if not cab.is_empty():
		_cab = _build_cab(cab); add_child(_cab)
		_cab_end = t_at(ride, int(cab.until))
		_disc.visible = false                                   # (the cabin's floor is the floor to look at)
		cab_seen = {}; _cab_step()

func _bodies() -> Array:
	var out := []
	if _me is CharacterBody3D: out.append(_me)
	elif _me != null and _me.get("body") is CharacterBody3D: out.append(_me.body)
	return out

func _physics_process(dt: float) -> void:
	if _me == null or not is_instance_valid(_me): _end(); return
	t += dt
	var r := at(ride, t)
	var p: Vector3 = r[0]
	_place(p)
	if _prev.is_finite() and dt > 0.0:
		var st := p.distance_to(_prev)
		max_step = maxf(max_step, st); max_speed = maxf(max_speed, st / dt)
	_prev = p
	_disc.global_position = p - Vector3(0, 0.03, 0)
	if _cab != null: _cab_step()
	if not r[1]: _end(); done += 1

## ★ the carry (per-tick locomotion, not a teleport: the teleport guard allowlists this function)
func _place(p: Vector3) -> void:
	var me = _me
	if "_pos" in me and "_target" in me:                     # my bot: its eye rides 1.5 m over the disc
		me._pos = p + Vector3(0, 1.5, 0); me._target = me._pos   # tp-guard: ride
	elif me is CharacterBody3D:
		me.velocity = Vector3.ZERO; me.global_position = p   # tp-guard: ride
	elif me.get("body") is CharacterBody3D:
		me.body.velocity = Vector3.ZERO
		me.body.teleport(Transform3D(me.body.global_basis, p))   # tp-guard: ride (XR Tools' own move; < 2 m/tick: never claimed)

func _end() -> void:
	for mk in _masks: if is_instance_valid(mk[0]): mk[0].collision_mask = mk[1]; mk[0].velocity = Vector3.ZERO
	_masks.clear()
	if active == self: active = null
	last_end = Time.get_ticks_msec() / 1000.0
	print("[lift] arrived %s" % ride)
	queue_free()

# ---------------------------------------------------------------- (d7c-vert-1115) THE CABIN
const CAB_IN := Vector2(2.0, 2.5)        ## m — the cabin's inside: width (square), height
const CAB_T := 0.06                      ## its walls
const DOOR_S := 0.9                      ## s a door takes to slide (inside the 1 s dwell)
static var cab_seen := {}                ## (tests) the last cabin's state: {door_a, door_b, at, max_off}
var _cab: Node3D = null
var _cab_end := 0.0
var _leaves := {}                        ## "a" | "b" → [[leaf, closed local x, open local x]]
func _build_cab(cab: Dictionary) -> Node3D:
	var n := Node3D.new(); n.name = "Cabin"; n.top_level = true
	var W := CAB_IN.x; var H := CAB_IN.y; var hw := W * 0.5 + CAB_T * 0.5
	var wall := _cab_mat(Color(0.62, 0.64, 0.68), 0.35, 0.6); var trim := _cab_mat(Color(0.75, 0.62, 0.35), 0.3, 0.9)
	var lit := _cab_mat(Color(1.0, 0.92, 0.78), 0.5, 0.0, 2.2); var floor_m := _cab_mat(Color(0.2, 0.2, 0.22), 0.6, 0.1)
	_cab_box(n, Vector3(0, -0.035, 0), Vector3(W + 2.0 * CAB_T, 0.05, W + 2.0 * CAB_T), floor_m)    # the floor (top 1 cm under the feet)
	_cab_box(n, Vector3(0, H + CAB_T * 0.5, 0), Vector3(W + 2.0 * CAB_T, CAB_T, W + 2.0 * CAB_T), wall)   # the ceiling
	_cab_box(n, Vector3(0, H - 0.02, 0), Vector3(W * 0.6, 0.03, W * 0.6), lit)                      # its light panel
	var a: Vector3 = cab.a; var b: Vector3 = cab.b
	for d: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var tn := Vector3(absf(d.z), 0, absf(d.x))
		var side := "a" if d.dot(a) > 0.9 else ("b" if d.dot(b) > 0.9 else "")
		var c := d * hw + Vector3(0, H * 0.5, 0)
		var sz := Vector3(absf(d.x), 0, absf(d.z)) * CAB_T + tn * (W + 2.0 * CAB_T * (1.0 if absf(d.x) > 0.5 else 0.0)) + Vector3(0, H, 0)
		if side == "":
			_cab_box(n, c, sz, wall)
			_cab_box(n, c - d * (CAB_T * 0.5 + 0.005) + Vector3(0, -H * 0.5 + 0.95, 0), Vector3(absf(d.x), 0, absf(d.z)) * 0.03 + tn * W * 0.9 + Vector3(0, 0.05, 0), trim)   # a handrail line
			continue
		if not _leaves.has(side): _leaves[side] = []
		for sd: float in [-1.0, 1.0]:                           # two leaves meeting in the middle, sliding apart along the face
			var lf := _cab_box(n, c + tn * sd * W * 0.25, Vector3(absf(d.x), 0, absf(d.z)) * CAB_T * 0.8 + tn * W * 0.5 + Vector3(0, H, 0), trim if sd > 0.0 else wall)
			_leaves[side].append([lf, c + tn * sd * W * 0.25, c + tn * sd * W * 0.75])
		if a.dot(b) > 0.9 and side == "a": _leaves["b"] = _leaves["a"]    # one door both ends
	return n

func _cab_box(parent: Node3D, c: Vector3, s: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = s; mi.mesh = bm; mi.material_override = m
	mi.position = c; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; parent.add_child(mi)
	return mi

static func _cab_mat(col: Color, rough: float, metal: float, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.roughness = rough; m.metallic = metal
	if emit > 0.0: m.emission_enabled = true; m.emission = col; m.emission_energy_multiplier = emit
	return m

## the cabin follows the rider until `until`, then waits there (the rider walks out); door a closes over the first dwell, door b
## opens over the dwell before `until`
func _cab_step() -> void:
	var tc := minf(t, _cab_end)
	var at_r: Array = at(ride, tc)
	_cab.global_position = at_r[0]
	var oa := 1.0 - clampf(t / DOOR_S, 0.0, 1.0)
	var ob := clampf((t - (_cab_end - LEG_MIN_S + 0.05)) / DOOR_S, 0.0, 1.0)
	var open := {"a": oa, "b": ob}
	if _leaves.get("a") == _leaves.get("b"): open["a"] = maxf(oa, ob); open["b"] = open["a"]
	for side in _leaves:
		var o: float = open[side]; o = o * o * (3.0 - 2.0 * o)
		for lf in _leaves[side]: (lf[0] as Node3D).position = (lf[1] as Vector3).lerp(lf[2], o)
	var me_p: Vector3 = at(ride, t)[0]
	var off := Vector2(me_p.x - _cab.global_position.x, me_p.z - _cab.global_position.z).length() if t < _cab_end else 0.0
	cab_seen = {"door_a": float(open.a), "door_b": float(open.b), "at": _cab.global_position, "max_off": maxf(float(cab_seen.get("max_off", 0.0)), off),
		"ride": ride, "t": t, "end": _cab_end}

static func describe() -> Dictionary:
	var out := {}
	for n in rides: out[n] = {"s": snappedf(total_s(n), 0.01), "from": _v(rides[n].pts[0]), "to": _v(rides[n].pts.back())}
	return {"rides": out, "done": done, "max_speed": snappedf(max_speed, 0.01), "max_step": snappedf(max_step, 0.001), "riding": active != null}

static func _v(p: Vector3) -> Array:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]
