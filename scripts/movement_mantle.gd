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
	var space := player_body.get_world_3d().direct_space_state
	var ex: Array[RID] = [player_body.get_rid()]
	# a walkable top in front, between 0.8 m below my eyes and 0.1 m above them — searched at several distances ahead
	# (10-26 test: hanging off the holds my head is ~0.6 m from the wall face, so one probe at 0.45 m only ever saw air),
	# each only while the space at head height is open that far (a wall at eye level = not above the lip yet)
	var top := Vector3.INF
	for ahead in AHEAD_STEPS:
		var q := PhysicsRayQueryParameters3D.create(cam.origin, cam.origin + f * (ahead + 0.15), Layers.WORLD)
		q.exclude = ex
		if not space.intersect_ray(q).is_empty(): return
		var probe: Vector3 = cam.origin + f * ahead + Vector3.UP * 0.15
		var dq := PhysicsRayQueryParameters3D.create(probe, probe + Vector3.DOWN * 1.0, Layers.WORLD)
		dq.exclude = ex
		var h := space.intersect_ray(dq)
		if not h.is_empty() and (h.normal as Vector3).y >= 0.7: top = h.position; break
	if not top.is_finite(): return
	if top.y < cam.origin.y - 0.8 or top.y > cam.origin.y + 0.1: return
	if player_body.on_ground and top.y - player_body.global_position.y < FLOOR_LEDGE_MIN: return
	for c in [rig.left, rig.right]:                               # a hand holding a THING (not a hold) isn't climbing up
		var hp = (c as Node).find_child("FunctionPickup", true, false)
		if hp and is_instance_valid(hp.picked_up_object) and not (hp.picked_up_object is XRToolsClimbable): return
	# the press: a gripping hand well below my eyes (pushing up onto it), or I'm already above the lip
	var pressed := false
	for c in [rig.left, rig.right]:
		if (c as Node3D).global_position.y < cam.origin.y - PRESS_BELOW_EYES: pressed = true
	if not pressed and cam.origin.y < top.y + 0.2: return
	# will I FIT up there? cast my capsule onto the top
	var target := top + f * 0.2 + Vector3.UP * 0.02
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
	_from = player_body.global_position
	_lip = Vector3(_from.x, top.y + 0.05, _from.z)
	_to = target
	last = {"lip": top, "to": target}
	if rig.has_method("haptic"): rig.haptic("L", 0.3, 0.06); rig.haptic("R", 0.3, 0.06)
	return true

func _run(delta: float, player_body: XRToolsPlayerBody) -> bool:
	_t += delta
	var p: Vector3
	if _t < UP_S: p = _from.lerp(_lip, smoothstep(0.0, 1.0, _t / UP_S))
	elif _t < UP_S + FWD_S: p = _lip.lerp(_to, smoothstep(0.0, 1.0, (_t - UP_S) / FWD_S))
	else:
		active = false
		player_body.velocity = Vector3.ZERO
		return false
	player_body.teleport(Transform3D(player_body.global_basis, p))
	player_body.velocity = Vector3.ZERO
	return true
