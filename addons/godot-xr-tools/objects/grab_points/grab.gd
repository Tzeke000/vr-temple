class_name Grab
extends Grabber


## Grab Class
##
## This class encodes information about an active grab. Additionally it applies
## hand poses and collision exceptions as appropriate.


## Priority for grip poses
const GRIP_POSE_PRIORITY := 100

## Priority for grip targeting
const GRIP_TARGET_PRIORITY := 100


## Grab target
var what : XRToolsPickable

## Grab point information
var point : XRToolsGrabPoint

## Hand grab point information
var hand_point : XRToolsGrabPointHand

## Grab transform
var transform : Transform3D

## Position drive strength
var drive_position : float = 1.0

## Angle drive strength
var drive_angle : float = 1.0

## Aim drive strength
var drive_aim : float = 0.0

## (LUMEN guns8e5-1122) the aim point in the GRABBING HAND's frame — the grab point's offset from the hand at grab time (a support hand
## that took the gun from its palm reach, hovering under the handguard). ZERO = XR Tools' rule (aim at the hand's own position).
var aim_off : Vector3 = Vector3.ZERO

## Has target arrived at grab point
var _arrived : bool = false

## Collision exceptions we manage
var _collision_exceptions : Array[RID]
var _collision_exception_ids : Array[int]   # (LUMEN dh-hold-1117) the bodies' instance ids, same order


## Initialize the grab
func _init(
	p_grabber : Grabber,
	p_what : XRToolsPickable,
	p_point : XRToolsGrabPoint,
	p_precise : bool) -> void:

	# Copy the grabber information
	by = p_grabber.by
	pickup = p_grabber.pickup
	controller = p_grabber.controller
	hand = p_grabber.hand
	collision_hand = p_grabber.collision_hand

	# Set the point
	what = p_what
	point = p_point
	hand_point = p_point as XRToolsGrabPointHand

	# Calculate the grab transform
	if hand_point:
		# Get our adjusted grab point (palm position)
		transform = hand_point.get_palm_transform()
	elif point:
		transform = point.transform
	elif p_precise:
		transform = p_what.global_transform.affine_inverse() * by.global_transform
	else:
		transform = Transform3D.IDENTITY

	# Set the drive parameters
	if hand_point:
		drive_position = hand_point.drive_position
		drive_angle = hand_point.drive_angle
		drive_aim = hand_point.drive_aim

	# Apply collision exceptions
	if collision_hand:
		collision_hand.max_distance_reached.connect(_on_max_distance_reached)
		_add_collision_exceptions(what)


## Set the target as arrived at the grab-point
func set_arrived() -> void:
	# Ignore if already arrived
	if _arrived:
		return

	# Set arrived and apply any hand pose
	print_verbose("%s> arrived at %s" % [what.name, point])
	_arrived = true
	_set_hand_pose()

	# Report the grab
	print_verbose("%s> grabbed by %s", [what.name, by.name])
	what.grabbed.emit(what, by)


## Set the grab point
func set_grab_point(p_point : XRToolsGrabPoint) -> void:
	# Skip if no change
	if p_point == point:
		return

	# Remove any current pose override
	_clear_hand_pose()

	# Update the grab point
	point = p_point
	hand_point = point as XRToolsGrabPointHand

	# Update the transform
	if point:
		# Get our adjusted grab point (palm position)
		transform = p_point.get_palm_transform()

	# Apply the new hand grab-point settings
	if hand_point:
		drive_position = hand_point.drive_position
		drive_angle = hand_point.drive_angle
		drive_aim = hand_point.drive_aim

	# Apply any pose overrides
	if _arrived:
		_set_hand_pose()

	# Report switch
	print_verbose("%s> switched grab point to %s", [what.name, point.name])
	what.released.emit(what, by)
	what.grabbed.emit(what, by)


## Release the grip
func release() -> void:
	# Clear any hand pose
	_clear_hand_pose()

	# Remove collision exceptions with a small delay
	if is_instance_valid(collision_hand) and not _collision_exceptions.is_empty():
		# Use RIDs instead of the objects directly in case they get freed while
		# we are waiting for the object to fall away
		var copy : Array[RID] = _collision_exceptions.duplicate()
		var ids : Array[int] = _collision_exception_ids.duplicate()
		_collision_exceptions.clear(); _collision_exception_ids.clear()

		# Delay removing our exceptions to give the object time to fall away
		collision_hand.get_tree().create_timer(0.5).timeout \
			.connect(_remove_collision_exceptions \
				.bind(ids) \
				.bind(copy) \
				.bind(collision_hand.get_rid()))

	# Report the release
	print_verbose("%s> released by %s", [what.name, by.name])
	what.released.emit(what, by)


# Hand has moved too far away from object, can no longer hold on to it.
func _on_max_distance_reached() -> void:
	pickup.drop_object()


# Set hand-pose overrides
func _set_hand_pose() -> void:
	# Skip if not hand
	if not is_instance_valid(hand) or not is_instance_valid(hand_point):
		return

	# Apply the hand-pose
	if hand_point.hand_pose:
		hand.add_pose_override(hand_point, GRIP_POSE_PRIORITY, hand_point.hand_pose)

	# Apply hand snapping
	if hand_point.snap_hand:
		hand.add_target_override(hand_point, GRIP_TARGET_PRIORITY)


# Clear any hand-pose overrides
func _clear_hand_pose() -> void:
	# Skip if not hand
	if not is_instance_valid(hand) or not is_instance_valid(hand_point):
		return

	# Remove hand-pose
	hand.remove_pose_override(hand_point)

	# Remove hand snapping
	hand.remove_target_override(hand_point)


# Add collision exceptions for the grabbed object and any of its children
func _add_collision_exceptions(from : Node):
	if not is_instance_valid(collision_hand):
		return

	if not is_instance_valid(from):
		return

	# If this is a physics body, add an exception
	if from is PhysicsBody3D:
		# Make sure we don't collide with what we're holding
		_collision_exceptions.push_back(from.get_rid()); _collision_exception_ids.push_back(from.get_instance_id())
		PhysicsServer3D.body_add_collision_exception(collision_hand.get_rid(), from.get_rid())
		PhysicsServer3D.body_add_collision_exception(from.get_rid(), collision_hand.get_rid())
		# (LUMEN dh-hold-1117, list 7A) release() drops these on a 0.5 s timer — a body FREED before that (dropped/thrown and
		# broken, despawned, freed while held) left a dead body in the HAND's list: get_collision_exceptions() then returns a
		# null entry + an engine "Parameter body is null" ERROR (finger_box.space_clear: 92 'get_rid on null' per dual_hold7a
		# unit). Drop the pairs the moment the body leaves the tree for good. ONE connection per body (is_connected ignores
		# binds — MEASURED: a second hand's bound callable read as already connected) + the hands it was excepted with in meta.
		var hands: Array = from.get_meta(&"_xrt_exc_hands", [])
		if not hands.has(collision_hand.get_instance_id()):
			hands.append(collision_hand.get_instance_id()); from.set_meta(&"_xrt_exc_hands", hands)
		var gone := Grab._on_body_exiting.bind(from)
		if not from.tree_exiting.is_connected(gone): from.tree_exiting.connect(gone)

	# Check all children
	for child in from.get_children():
		_add_collision_exceptions(child)


# Remove the exceptions in our passed array. We call this with a small delay
# to give an object a chance to drop away from the hand before it starts
# colliding.
# It is possible that another object is picked up in the meanwhile
# and we thus fill _collision_exceptions with new content.
# Hence using a copy of this list at the time of dropping the object.
#
# Note, this is static because our grab object gets destroyed before this code gets run.
static func _remove_collision_exceptions( \
	on_collision_hand : RID, \
	exceptions : Array[RID], \
	ids : Array[int] = []):

	# This can be improved by checking if we're still colliding and only
	# removing those objects from our exception list that are not.
	# If any are left, we can restart a new timer.
	# This will also allow us to use a much smaller timer interval

	# For now we'll remove all.

	for k in exceptions.size():
		var body : RID = exceptions[k]
		# (LUMEN dh-hold-1117) a body freed in the meantime: _on_body_exiting already dropped its pairs, and its RID is dead
		# (an engine "Parameter body is null" ERROR) or — worse — REUSED by a new body this hand may be holding
		if k < ids.size() and not is_instance_id_valid(ids[k]): continue
		PhysicsServer3D.body_remove_collision_exception(on_collision_hand, body)
		PhysicsServer3D.body_remove_collision_exception(body, on_collision_hand)


## (LUMEN dh-hold-1117) the body is leaving the tree: freed (queue_free ⇒ queued now; free() ⇒ gone by the deferred check)
## ⇒ remove its exception pairs with every hand now. Reparented (still valid, not queued) ⇒ keep them — it may still be held.
## Jolt keeps exceptions as a MULTISET (MEASURED: add twice + remove once = 1 left): a re-grab inside release()'s 0.5 s delay
## adds a second copy, so remove as many copies as each hand holds.
static func _on_body_exiting(body: Node) -> void:
	var queued := body.is_queued_for_deletion()
	for hid in body.get_meta(&"_xrt_exc_hands", []):
		var hand = instance_from_id(hid)
		if not (is_instance_valid(hand) and hand is PhysicsBody3D and hand.is_inside_tree()): continue
		var n := (hand as PhysicsBody3D).get_collision_exceptions().count(body)
		if n == 0: continue
		if queued: _unexcept(hand, body.get_rid(), hand.get_rid(), n, true)
		else: Grab._exiting_check.call_deferred(body, hand, body.get_rid(), hand.get_rid(), n)

## (fix9b-1126) `hand` is a Variant like `body`: a hand freed before this DEFERRED call arrives as a freed Object, and a typed `Node`
## parameter refuses it ("GDScript::_exiting_check: Cannot convert argument 2 from Object to Object", gfenergy triage 11-25)
static func _exiting_check(body: Variant, hand: Variant, body_rid: RID, hand_rid: RID, n: int) -> void:
	if not is_instance_valid(hand): return                                          # its exception list died with it
	if not is_instance_valid(body): _unexcept(hand, body_rid, hand_rid, n, false)   # its own RID (and list) died with it

static func _unexcept(hand: Node, body_rid: RID, hand_rid: RID, n: int, body_alive: bool) -> void:
	if not is_instance_valid(hand): return
	for k in n:
		PhysicsServer3D.body_remove_collision_exception(hand_rid, body_rid)
		if body_alive: PhysicsServer3D.body_remove_collision_exception(body_rid, hand_rid)
