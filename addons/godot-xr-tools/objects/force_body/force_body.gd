@tool
class_name XRToolsForceBody
extends AnimatableBody3D


## XRTools Force Body script
##
## This script enhances AnimatableBody3D with move_and_slide and the ability
## to push bodies by emparting forces on them.


## Force Body Collision
class ForceBodyCollision:
	## Collider object
	var collider : Node3D

	## Collision point
	var position : Vector3

	## Collision normal
	var normal : Vector3


## Enables or disables pushing bodies
@export var push_bodies : bool = true

## Control the stiffness of the body
@export var stiffness : float = 10.0

## Control the maximum push force
@export var maximum_force : float = 1.0

## Maximum slides
@export var max_slides : int = 4

## (IRIS TEMPLE PATCH 10-26) the effective mass of a hand + forearm pushing (kg) and the most force it delivers (N)
@export var HAND_KG : float = 2.5
@export var max_push_force : float = 400.0


## Add support for is_xr_class on XRTools classes
func is_xr_class(xr_name:  String) -> bool:
	return xr_name == "XRToolsForceBody"


## This function moves and slides along the [param move] vector. It returns
## information about the last collision, or null if no collision
var hand_velocity := Vector3.INF          ## set by the owner each tick (collision_hand: its controller's velocity)
var _pushed_tick := {}
var _pushed_frame := -1
var last_block := []                      ## (test-only) [physics frame, collider name, collider layer, move length] of the last block
func move_and_slide(move : Vector3) -> ForceBodyCollision:
	# Make sure this is off or weird shit happens...
	sync_to_physics = false
	if _pushed_frame != Engine.get_physics_frames():
		_pushed_frame = Engine.get_physics_frames(); _pushed_tick.clear()

	# Loop performing the movement steps
	var step_move := move
	var ret : ForceBodyCollision = null
	for step in max_slides:
		# Take the next step
		var collision := move_and_collide(step_move)

		# If we didn't collide with anything then we have finished the entire
		# move_and_slide operation
		if not collision:
			break

		# Save relevant collision information
		var collider := collision.get_collider()
		var postion := collision.get_position()
		var normal := collision.get_normal()

		# Save the collision information
		if not ret:
			ret = ForceBodyCollision.new()
		# (wristmenu3-1109, test-only read by xr_probe: what last held this body back — physics frame, collider, its layer, the move)
		last_block = [Engine.get_physics_frames(), str(collider.name) if collider else "", (collider as CollisionObject3D).collision_layer if collider is CollisionObject3D else -1, snappedf(move.length(), 0.001)]

		ret.collider = collider
		ret.position = postion
		ret.normal = normal

		# Calculate the next move
		var next_move := collision.get_remainder().slide(normal)

		# Handle pushing bodies
		# (IRIS TEMPLE PATCH 10-26, field test P0 "a slap moves the 139 kg boulder; a tiny flick sends the punching bag
		# horizontal"): XR Tools pushed with impulse = moved DISTANCE × stiffness, capped — mass-blind, and applied at the
		# hand's origin, not the contact. Now a real momentum transfer from an effective HAND mass (hand + forearm + the arm
		# behind it, ~2.5 kg) at the hand's speed into the contact normal: Δv = (1+e)·m_h/(m_h+m)·(v_hand − v_body)·n, never
		# more per tick than your arm's strength can deliver. A can flies at ~hand speed, the 25 kg bag gets ~0.4 m/s from a
		# 5 m/s slap, the boulder barely notices.
		if push_bodies:
			var body := collider as RigidBody3D
			# (proxy8e-1123) a gun's HAND SKIN (hand_skin.gd: the fine colliders on a kinematic follower) — the push lands on its gun
			if body == null and collider is Object and (collider as Object).has_meta("skin_of"): body = (collider as Object).get_meta("skin_of") as RigidBody3D
			if body and not body.freeze and not _pushed_tick.has(body.get_instance_id()):
				_pushed_tick[body.get_instance_id()] = true           # ONE push per body per tick (the slides of one move
				                                                      # don't see its velocity change — 3× impulses, measured)
				var dt := get_physics_process_delta_time()
				# the hand's REAL speed (the tracked controller's), not move/dt — a hand that lagged behind (held back by a table)
				# and catches up would otherwise count its catch-up as speed (measured 15 m/s from a 5 m/s slap)
				var v_hand: Vector3 = hand_velocity if hand_velocity != Vector3.INF else move / maxf(dt, 1e-4)
				var nn := -normal                                        # into the body
				var v_rel: float = (v_hand - body.linear_velocity).dot(nn)
				if v_rel > 0.0:
					var e := 0.2                                         # a hand is soft
					var dv: float = (1.0 + e) * HAND_KG / (HAND_KG + body.mass) * v_rel
					var j: float = minf(body.mass * dv, max_push_force * dt)
					body.apply_impulse(nn * j, postion - body.global_position)
					if OS.get_environment("IRIS_PUSH_DEBUG") != "": print("[push] f=%d m=%.2f v_hand=%.2f v_body_n=%.2f v_rel=%.2f dv=%.2f j=%.3f n=%s" % [Engine.get_physics_frames(), body.mass, v_hand.length(), body.linear_velocity.dot(nn), v_rel, dv, j, nn])

		# Update the remaining movement
		step_move = next_move

		# Prevent bouncing back along movement path
		if next_move.dot(move) <= 0:
			break

	# Return the last collision data
	return ret


## Attempts to rotate our object until it collides
func rotate_and_collide( \
	target_global_basis : Basis, \
	step_angle : float = deg_to_rad(5.0) \
	) -> ForceBodyCollision:
	# Make sure this is off or weird shit happens...
	sync_to_physics = false

	var ret : ForceBodyCollision = null

	var space = PhysicsServer3D.body_get_space(get_rid())
	var direct_state = PhysicsServer3D.space_get_direct_state(space)

	# We don't seem to have a rotational movement query for collisions,
	# so best we can do is to rotate in steps and test
	var from_quat : Quaternion = Quaternion(global_basis)
	var to_quat : Quaternion = Quaternion(target_global_basis)
	var angle : float = from_quat.angle_to(to_quat)
	var steps : float = ceil(angle / step_angle)

	# Convert collision exceptions to a RID array
	var exception_rids : Array[RID]
	for collision_exception in get_collision_exceptions():
		# It is our responsibility to remove exceptions before freeing the object, but sometimes
		# that is hard.
		if is_instance_valid(collision_exception):
			exception_rids.push_back(collision_exception.get_rid())
		else:
			push_warning("freed object still exists in a collision exception")

	# Prevent collisions with ourselves
	exception_rids.push_back(get_rid())

	# Find our shape ids
	var shape_rids : Array[RID]
	for node in get_children(true):
		if node is CollisionShape3D:
			var col_shape : CollisionShape3D = node
			if not col_shape.disabled:
				shape_rids.push_back(col_shape.shape.get_rid())

	# Our physics query
	var query : PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.collision_mask = collision_mask
	query.exclude = exception_rids

	# Check our collisions
	var step : float = 0.0
	var new_quat : Quaternion = from_quat
	var t = global_transform
	while step < steps and not ret:
		step += 1.0

		var test_quat : Quaternion = from_quat.slerp(to_quat, step / steps)
		t.basis = Basis(test_quat)
		query.transform = t

		for rid in shape_rids:
			query.shape_rid = rid
			var collision = direct_state.get_rest_info(query)
			if not collision.is_empty():
				ret = ForceBodyCollision.new()
				ret.collider = instance_from_id(collision["collider_id"])
				ret.position = collision["point"]
				ret.normal = collision["normal"]

				# TODO May need to see about applying a rotational force
				# if pushbodies is true

				break

		if not ret:
			# No collision, we can rotate this far!
			new_quat = test_quat

	# Update our rotation to our last successful rotation
	global_basis = Basis(new_quat)

	# Return the last collision data
	return ret


func _ready():
	process_physics_priority = -90
