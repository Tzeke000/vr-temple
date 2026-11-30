@tool
extends XRToolsMovementProvider
## AUTO STEP-UP in VR (batch3safety-1107, Zeke 11-06 23:08: "I have to jump onto the station stairs — all stairs must be walkable;
## any small ledge or stair you walk into, you go up automatically, for every avatar, the step scaled to its legs"). XR Tools'
## PlayerBody has no step height: its capsule stopped dead at a 0.30 m riser. On the ground, walking (the stick or arm-swing wrote
## ground_control_velocity, order 10/11) into a step my avatar's legs can take (StepUp.height(leg)), this lifts the body onto
## it BEFORE the PlayerBody's own move — the move then carries me over the top, and PlayerBody moves my origin with the body
## (it measures from position_before_movement, taken before the providers run). Order 12 (with LegCatch, which only acts in
## the air). Not while climbing, flying, swimming, wall-running, on a web, mantling or seated.

@export var order : int = 12

var rig: Node3D
var steps := 0                    ## tests: steps taken
var last := {}                    ## tests: {rise, h, leg}

func _power() -> Node:
	return rig.find_child("PowerWebVR", true, false) if rig else null

func _busy(pb: XRToolsPlayerBody) -> bool:
	for p in pb._movement_providers:
		if p is XRToolsMovementClimb and p.is_active: return true
	if rig.get("mantle") and rig.mantle.active: return true
	if rig.get("legcatch") and rig.legcatch.active: return true
	if rig.get("_sit") != null: return true
	var sw = rig.get("swim")
	if sw and sw.get("swim") and sw.swim.active: return true          # (swimming: the water carries me, not my legs)
	var pw := _power()
	if pw:
		if pw.get("wallrun") == true: return true
		var f = pw.get("fly"); if f and f.flying: return true
		var w = pw.get("web"); if w and w.any(): return true
	return false

## my avatar's leg (hip-joint height, world metres — a giant's is long): the same leg Gait walks with
func leg() -> float:
	return Gait.leg_of(rig.get("own_body"), float(Settings.get_value("profile", "height_m")))

func physics_movement(delta: float, pb: XRToolsPlayerBody, disabled: bool):
	if rig == null or disabled or not pb.on_ground or _busy(pb): return
	var cam: Transform3D = rig.camera.global_transform
	var up: Vector3 = pb.up_gravity if pb.up_gravity.length() > 0.5 else Vector3.UP
	var f := cam.basis.z.slide(up).normalized(); var r := cam.basis.x.slide(up).normalized()
	var gcv: Vector2 = pb.ground_control_velocity
	var wish := (f * -gcv.y + r * gcv.x) * XRServer.world_scale        # where the stick / arm-swing is walking me
	var hv := (pb.velocity - pb.ground_velocity).slide(up)
	var want := wish if wish.length() >= 0.1 else hv                    # (no input: my own momentum, e.g. a run that just let go)
	var lg := leg()
	var rise := StepUp.step(pb, want, StepUp.height(lg), delta, up)
	if rise > 0.0:
		steps += 1
		last = {"rise": snappedf(rise, 0.001), "h": snappedf(StepUp.height(lg), 0.001), "leg": snappedf(lg, 0.001)}
