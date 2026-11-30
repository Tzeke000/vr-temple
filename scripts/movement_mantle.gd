@tool
extends XRToolsMovementProvider
## MANTLE (field test 10-26 P0 climbing: "no mantle"; research rope_magnets_mirror_shapes §5 — The Climb / Bonelab style).
## While I'm CLIMBING and my head reaches a ledge — there's open space ahead at head height and a walkable top (normal.y > 0.7)
## within reach in front — PUSHING DOWN on the hold (a gripping hand ≥ 30 cm below my eyes, like pressing up onto a counter)
## or simply rising above the edge pulls me UP onto the top: up first until my feet clear the lip, then forward, over ~0.45 s,
## and only if my body capsule fits there (a shape cast — otherwise I just keep hanging). The grips let go; normal walking resumes.
## No authored ledges: any wall top works. Runs before XR Tools' climb (order 14 < 15) and drives the body exclusively while active.

@export var order : int = 14

const AHEAD_STEPS := [0.3, 0.45, 0.6, 0.75, 0.9]   ## where to look for the top, metres ahead of my eyes
const PRESS_BELOW_EYES := 0.45   ## (10-31, Zeke 10-29 "mantling is surprising — make it like B&S: you pull yourself almost ALL
                                 ## the way up before it lifts you over"): the pushing hand at chest level (was 0.30 = chin)
const FLOOR_LEDGE_MIN := 1.0     ## (10-31) standing on the floor, a top lower than this above my feet is a table/bench: walk/step
                                 ## onto it, never mantle (Zeke 10-29 "it's trying to mantle me" at his table)
const UP_S := 0.28
const FWD_S := 0.2

var rig: Node3D
var active := false
var _t := 0.0
var _from := Vector3.ZERO
var _lip := Vector3.ZERO
var _to := Vector3.ZERO
var last := {}                                ## tests: the last mantle {lip, to}
var press_ratio := 0.0                        ## (climb6a-1114, tests) the last press ratio (arms' press-down ÷ the weight to lift)
var _rate := 1.0                              ## (climb6a-1114) the mantle's speed × (press depth × strength to spare)

func _climbing() -> Node:
	for n in rig.find_children("*", "XRToolsMovementClimb", true, false):
		if n.get("_left_handle") != null or n.get("_right_handle") != null: return n
	return null

func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool):
	if rig == null: return
	if active: return _run(delta, player_body)
	if disabled: return
	var climb := _climbing()
	if climb == null: return
	var cam: Transform3D = rig.camera.global_transform
	var f := -cam.basis.z; f.y = 0
	if f.length() < 0.05: return
	f = f.normalized()
	var k: float = float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0   # (avatarscale-1105) a giant's reach
	var space := player_body.get_world_3d().direct_space_state
	var ex: Array[RID] = [player_body.get_rid()]
	# a walkable top in front, between 0.8 m below my eyes and 0.1 m above them — searched at several distances ahead
	# (10-26 test: hanging off the holds my head is ~0.6 m from the wall face, so one probe at 0.45 m only ever saw air),
	# each only while the space at head height is open that far (a wall at eye level = not above the lip yet)
	var top := Vector3.INF
	for ahead in AHEAD_STEPS:
		var q := PhysicsRayQueryParameters3D.create(cam.origin, cam.origin + f * (ahead + 0.15) * k, Layers.WORLD)
		q.exclude = ex
		if not space.intersect_ray(q).is_empty(): return
		var probe: Vector3 = cam.origin + (f * ahead + Vector3.UP * 0.15) * k
		var dq := PhysicsRayQueryParameters3D.create(probe, probe + Vector3.DOWN * 1.0 * k, Layers.WORLD)
		dq.exclude = ex
		var h := space.intersect_ray(dq)
		if not h.is_empty() and (h.normal as Vector3).y >= 0.7: top = h.position; break
	if not top.is_finite(): return
	if top.y < cam.origin.y - 0.8 * k or top.y > cam.origin.y + 0.1 * k: return
	if player_body.on_ground and top.y - player_body.global_position.y < FLOOR_LEDGE_MIN * k: return
	for c in [rig.left, rig.right]:                               # a hand holding a THING (not a hold) isn't climbing up
		var hp = (c as Node).find_child("FunctionPickup", true, false)
		if hp and is_instance_valid(hp.picked_up_object) and not (hp.picked_up_object is XRToolsClimbable): return
	# the press: a gripping hand well below my eyes (pushing up onto it), or I'm already above the lip
	var pressed := false
	var below := 0.0
	for c in [rig.left, rig.right]:
		below = maxf(below, cam.origin.y - (c as Node3D).global_position.y)
		if (c as Node3D).global_position.y < cam.origin.y - PRESS_BELOW_EYES * k: pressed = true
	var above := cam.origin.y >= top.y + 0.2 * k
	if not pressed and not above: return
	# (climb6a-1114, BONELAB ArmMantle / MantleGesture) the ARMS press the body up: only if they CAN (press-down limit × the
	# gripping hands ≥ the weight they'd lift) — a weak avatar hangs at the lip — and as fast as the press is deep (BONELAB
	# normalises the press 0.2 → 1) × how much strength is to spare. Already above the lip (my own pull got me there) = go.
	press_ratio = 9.9
	_rate = 1.0
	if climb.get("phys_active") == true:
		press_ratio = ClimbPhys.press_ratio(climb.caps, Strength.body_kg(rig), float(climb.foot))
		if press_ratio < 1.0 and not above: return
		var depth := clampf(below / (0.75 * k), 0.2, 1.0)
		_rate = clampf(depth * clampf(press_ratio / 1.3, 0.6, 1.5), 0.4, 1.5) if not above else 1.0
	# will I FIT up there? cast my capsule onto the top
	var target := top + f * 0.2 * k + Vector3.UP * 0.02
	var cs := player_body.get("_collision_node") as CollisionShape3D    # (XR Tools builds it in code, unnamed)
	if cs and cs.shape:
		var sq := PhysicsShapeQueryParameters3D.new()
		sq.shape = cs.shape
		var feet_to_centre: float = cs.global_position.y - player_body.global_position.y
		sq.transform = Transform3D(Basis(), target + Vector3.UP * (feet_to_centre + 0.03))
		sq.collision_mask = Layers.WORLD
		sq.exclude = ex
		if not space.intersect_shape(sq, 1).is_empty(): return
	# go: let go of the holds, then up-and-over
	for c in [rig.left, rig.right]:
		var pk = (c as Node).find_child("FunctionPickup", true, false)
		if pk and pk.picked_up_object is XRToolsClimbable: pk.drop_object()
	active = true; _t = 0.0
	_from = player_body.global_position; _last_p = _from
	_lip = Vector3(_from.x, top.y + 0.05, _from.z)
	_to = target
	last = {"lip": top, "to": target, "rate": snappedf(_rate, 0.01), "press": snappedf(press_ratio, 0.01)}
	if rig.has_method("haptic"): rig.haptic("L", 0.3, 0.06); rig.haptic("R", 0.3, 0.06)
	return true

## (bp-rig-1116) the glide ABORTS when something else moved my body since its last tick (a respawn, a server teleport, a seat):
## it teleports along FIXED world points (_from → _lip → _to), so a teleport during its ≤ 1.2 s yanked me back onto the ledge
## I had been teleported away from. Head motion moves the body under the camera by cm a tick — far under TP_ABORT_M.
const TP_ABORT_M := 0.3
var _last_p := Vector3.ZERO
var aborts := 0                               ## (tests) glides abandoned because something else moved me
static func moved_away(last_p: Vector3, now: Vector3) -> bool:
	return last_p.distance_to(now) > TP_ABORT_M

func _run(delta: float, player_body: XRToolsPlayerBody) -> bool:
	if moved_away(_last_p, player_body.global_position):
		active = false; aborts += 1
		return false
	_t += delta * _rate
	var p: Vector3
	if _t < UP_S: p = _from.lerp(_lip, smoothstep(0.0, 1.0, _t / UP_S))
	elif _t < UP_S + FWD_S: p = _lip.lerp(_to, smoothstep(0.0, 1.0, (_t - UP_S) / FWD_S))
	else:
		active = false
		player_body.velocity = Vector3.ZERO
		return false
	player_body.teleport(Transform3D(player_body.global_basis, p))   # tp-guard: locomotion (the mantle glide)
	player_body.velocity = Vector3.ZERO
	_last_p = player_body.global_position
	return true
