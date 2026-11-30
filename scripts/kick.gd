extends Node3D
## KICK (Zeke + Vale spec 10-26: "X tap = kick; it should aim relative to GAZE — looking forward = a forward kick, looking
## down = a ball kick. Use a pose-informed virtual foot impulse with limits and correct avatar contact").
## A tap of left X (wrist_menu.gd x_tap) swings a VIRTUAL FOOT from under my hips along my gaze:
##  · looking down (head pitch < −25°): a LOW kick — the foot sweeps ~0.1 → 0.2 m above the floor, 0.15 → 0.65 m ahead
##  · otherwise a FORWARD kick at shin-to-knee height (0.25 → 0.55 m), 0.15 → 0.75 m ahead
## The foot is a sphere (r 0.06) swept over 0.16 s; whatever it meets gets a momentum transfer from a ~4 kg effective foot at ~9 m/s
## (a casual kick; pros reach 20 m/s foot speed): Δv = (1 + e)·m_leg/(m_leg + m)·v_foot along the foot's path, e from the
## material — light balls fly (~13 m/s), a 20 kg stone barely moves, a 139 kg boulder doesn't. People get a shove (capped).
## My avatar's foot follows the swing (it rides the FBT foot slot, so everyone else sees the kick too); a real foot tracker
## wins over the virtual one.

const LEG_KG := 4.0                     ## the kicking foot's EFFECTIVE mass (foot + shank at impact, ~2–5 kg in kick biomechanics):
                                        ## a 0.43 kg football leaves at ~1.3–1.6× foot speed, like a real kick
const FOOT_MPS := 9.0
const FOOT_R := 0.06
const SWING_S := 0.16
const COOLDOWN := 0.45
const Materials = preload("res://scripts/materials.gd")

var rig: Node3D
var _t := -1.0
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _cool := 0.0
var _hit := {}
var foot_target = null                    ## world position of my kicking foot while a kick runs (rig_xr → avatar/FBT)
var last := {}                            ## the last kick: {low, hits:[{id, dv}]} (tests)

func kick() -> void:
	if rig == null or _cool > 0.0 or _t >= 0.0: return
	var cam: Transform3D = rig.camera.global_transform
	var f := -cam.basis.z
	var pitch := rad_to_deg(asin(clampf(f.y, -1.0, 1.0)))
	var flat := Vector3(f.x, 0, f.z)
	flat = flat.normalized() if flat.length() > 0.05 else -rig.global_basis.z
	# the FLOOR under me, by a ray from my head (neither the XR origin nor the PlayerBody's origin sits at the feet — measured
	# 0.40–0.49 m above the floor in the sim)
	var floor_y := _floor_under(cam.origin)
	var base := Vector3(cam.origin.x, floor_y, cam.origin.z)
	var right := flat.cross(Vector3.UP)
	var side := 0.1                                          # (right foot)
	var low := pitch < -25.0
	if low:
		_from = base + right * side + flat * 0.15 + Vector3.UP * 0.10
		_to = base + right * side * 0.4 + flat * 0.80 + Vector3.UP * 0.20
	else:
		_from = base + right * side + flat * 0.15 + Vector3.UP * 0.25
		_to = base + right * side * 0.4 + flat * 0.75 + Vector3.UP * 0.55
	_t = 0.0; _hit.clear(); _cool = COOLDOWN
	var ob = rig.get("own_body")                             # my visible leg swings through things — the foot model hits
	if ob and ob.get("physique") and ob.physique.has_method("ghost"): ob.physique.ghost(["r_thigh", "r_shin", "r_foot"], SWING_S + 0.45)
	last = {"low": low, "hits": [], "pitch": snappedf(pitch, 0.1), "sweeps": [], "floor": snappedf(floor_y, 0.01)}
	if rig.has_method("haptic"): rig.haptic("L", 0.25, 0.04)

func _physics_process(delta: float) -> void:
	_cool = maxf(_cool - delta, 0.0)
	if _t < 0.0: foot_target = null; return
	var t0 := _t
	_t += delta
	var k0 := clampf(t0 / SWING_S, 0.0, 1.0); var k1 := clampf(_t / SWING_S, 0.0, 1.0)
	var a: Vector3 = _from.lerp(_to, _ease(k0)); var b: Vector3 = _from.lerp(_to, _ease(k1))
	foot_target = b
	_sweep(a, b)
	if _t >= SWING_S + 0.12: _t = -1.0                      # (a short follow-through hold, then the leg comes back)

func _floor_under(head: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(head, head + Vector3(0, -3.0, 0), Layers.WORLD)
	var ex: Array[RID] = []
	if rig.get("body"): ex.append(rig.body.get_rid())
	q.exclude = ex
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	return (h.position as Vector3).y if not h.is_empty() else head.y - 1.62

static func _ease(x: float) -> float: return 1.0 - pow(1.0 - x, 2.0)

func _sweep(a: Vector3, b: Vector3) -> void:
	if a.distance_to(b) < 1e-4: return
	var space := get_world_3d().direct_space_state
	var sh := SphereShape3D.new(); sh.radius = FOOT_R
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sh; q.transform = Transform3D(Basis(), a); q.motion = b - a
	q.collision_mask = Layers.PROPS | Layers.HELD | Layers.WORLD | Layers.REMOTE_HAND
	var ex: Array[RID] = []
	if rig.get("body"): ex.append(rig.body.get_rid())
	q.exclude = ex
	var frac := space.cast_motion(q)
	if last.has("sweeps") and last.sweeps.size() < 12: last.sweeps.append([snappedf(a.x, 0.01), snappedf(a.y, 0.01), snappedf(a.z, 0.01), snappedf(b.y, 0.01), snappedf(b.z, 0.01), frac[1] if frac.size() > 1 else -1])
	if frac.size() < 2 or frac[1] >= 1.0: return
	var at := a + (b - a) * frac[1]
	q.transform = Transform3D(Basis(), at + (b - a).normalized() * 0.01)
	q.motion = Vector3.ZERO
	for r in space.intersect_shape(q, 6):
		var c = r.collider
		if c == null or _hit.has(c.get_instance_id()): continue
		_hit[c.get_instance_id()] = true
		_apply(c, (b - a).normalized(), at)

func _apply(c: Object, dir: Vector3, at: Vector3) -> void:
	if c is RigidBody3D and "prop_id" in c:
		var rb := c as RigidBody3D
		if rb.get("fixed") == true or rb.freeze and not Net.online(): return
		if Net.online() and rb.get("owner_peer") != Props.my_id(): Props.claim_now(rb)
		var e: float = Materials.restitution(str(rb.get("material_name"))) if rb.get("material_name") != null else 0.5
		var dv: float = (1.0 + e) * LEG_KG / (LEG_KG + rb.mass) * FOOT_MPS
		dv = minf(dv, 25.0)
		_impulse_next.call_deferred(rb, dir * dv * rb.mass, at)
		last.hits.append({"id": str(rb.prop_id), "dv": snappedf(dv, 0.01), "kg": snappedf(rb.mass, 0.01)})
		if rig.has_method("haptic"): rig.haptic("L", clampf(0.3 + rb.mass * 0.05, 0.3, 1.0), 0.06)
	elif c.has_method("kick_shove"):                         # a person (their own client applies it)
		c.kick_shove(dir * minf(FOOT_MPS * 0.3, 2.5))

func _impulse_next(rb: RigidBody3D, j: Vector3, at: Vector3) -> void:
	await get_tree().physics_frame                           # (a just-claimed copy un-freezes on this tick)
	if is_instance_valid(rb) and not rb.freeze:
		rb.sleeping = false
		PhysSafe.impulse_at(rb, j, at - rb.global_position, "kick.gd:_impulse_next")
