@tool
@icon("res://addons/godot-xr-tools/editor/icons/hand.svg")
class_name XRToolsClimbable
extends Node3D


## XR Tools Climbable Object
##
## This script adds climbing support to any [StaticBody3D].
##
## For climbing to work, the player must have an [XRToolsMovementClimb] node
## configured appropriately.


## If true, the grip control must be held to keep holding the climbable
var press_to_hold : bool = true


## Array of permanent grab points.
var _grab_points : Array[XRToolsGrabPoint] = []

## Dictionary of temporary grabs keyed by the pickup node
var _grab_temps : Dictionary = {}

## Dictionary of active grabs keyed by the pickup node
var _grabs : Dictionary = {}


# Add support for is_xr_class on XRTools classes
func is_xr_class(xr_name:  String) -> bool:
	return xr_name == "XRToolsClimbable"


# Called when the node becomes "ready"
func _ready() -> void:
	# Get all grab points
	for child in get_children():
		var grab_point := child as XRToolsGrabPoint
		if grab_point:
			_grab_points.push_back(grab_point)


# Called by XRToolsFunctionPickup
func is_picked_up() -> bool:
	return false


func can_pick_up(_by: Node3D) -> bool:
	return true


# Called by XRToolsFunctionPickup when user presses the action button while holding this object
func action():
	pass


# Ignore highlighting requests from XRToolsFunctionPickup
func request_highlight(_from, _on) -> void:
	pass


# Called by XRToolsFunctionPickup when this is picked up by a controller
func pick_up(by: Node3D) -> void:
	# Get the best permanent grab-point
	var point := _get_grab_point(by)
	if not point:
		# Get a temporary grab-point for the pickup
		point = _grab_temps.get(by)
		if not point:
			# Create a new temporary grab-point childed to the climbable
			point = Node3D.new()
			add_child(point)
			_grab_temps[by] = point

		# Set the temporary to the current positon
		point.global_transform = by.global_transform
		# (IRIS TEMPLE PATCH 10-26, field test P0 "climbing holds anchor 4–5 in below the hand"): movement_climb pins the
		# CONTROLLER'S AIM point to this handle, but the hand you see is drawn at the PALM, several cm lower and behind ⇒ the
		# palm hung below the hold. Put the handle where the aim point must be for the PALM to sit on the hold's SURFACE
		# (closest surface point to the palm): handle = aim + (contact − palm). The hand snaps onto the hold on grab.
		var adj = _palm_on_surface(by)
		if adj != null: point.global_position = adj

	# Save the grab
	_grabs[by] = point


# Called by XRToolsFunctionPickup when this is let go by a controller
func let_go(by: Node3D, _p_linear_velocity: Vector3, _p_angular_velocity: Vector3) -> void:
	_grabs.erase(by)


# Get the grab handle
func get_grab_handle(by: Node3D) -> Node3D:
	return _grabs.get(by)


## Find the most suitable grab-point for the grabber
func _get_grab_point(by : Node3D) -> Node3D:
	# Find the best grab-point
	var fitness := 0.0
	var point : XRToolsGrabPoint = null
	for p in _grab_points:
		var f := p.can_grab(by, null)
		if f > fitness:
			fitness = f
			point = p

	# Resolve redirection
	while point is XRToolsGrabPointRedirect:
		point = point.target

	# Return the best grab point
	print_verbose("%s> picked grab-point %s" % [name, point])
	return point


## (IRIS TEMPLE PATCH 10-26) where the collision hand's target must be so the PALM rests on this hold's surface; null = keep
func _palm_on_surface(by: Node3D):
	var ctl := XRHelpers.get_xr_controller(by)
	var rig = by.owner
	if ctl == null or rig == null or rig.get("palm_l") == null: return null
	var palm: Node3D = rig.palm_l if ctl.tracker == &"left_hand" else rig.palm_r
	if palm == null: return null
	var pp: Vector3 = palm.global_position
	# the hold's surface point nearest the palm: a ray from outside, along palm → hold centre
	var centre: Vector3 = global_position
	for c in get_children():
		if c is CollisionShape3D: centre = (c as Node3D).global_position; break
	var dir := centre - pp
	if dir.length() < 1e-4: return null
	var from := pp - dir.normalized() * 0.25
	var q := PhysicsRayQueryParameters3D.create(from, centre + dir.normalized() * 0.05)
	var cl = get("collision_layer")
	q.collision_mask = int(cl) if cl != null and int(cl) != 0 else 0xFFFFFFFF
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty() or not (h.collider == self or is_ancestor_of(h.collider)): return null
	var contact: Vector3 = h.position
	if contact.distance_to(pp) > 0.2: return null               # (a grab that far off: leave XR Tools' anchor)
	# (10-30) the handle is where the collision hand's UNBLOCKED target must go — since the physics hand rides the palm
	# (rig_xr.hand_target) that is ≈ the contact itself; on the aim controller it was aim + (contact − palm)
	var base: Node3D = rig.hand_target(0 if ctl.tracker == &"left_hand" else 1) if rig.has_method("hand_target") else ctl
	return base.global_position + (contact - pp)
