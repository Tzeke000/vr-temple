@tool
extends XRToolsMovementProvider
## LEDGES in VR (street-1105, docket P3 — Zeke 11-04 22:43): XR Tools gives no control in the air (ground_control
## ON_GROUND) and keeps the run-up's momentum, so a jump at a ledge used to hit the face, lose the push into it and fall
## back down. Now my legs catch it (LegCatch): airborne, moving into a face — or pushing the stick at one my shins touch —
## whose top is within a leg's reach of my feet, the leg steps me up and onto it, momentum kept. Order 12: after the stick
## (10) and arm-swing (11) wrote ground_control_velocity, before the mantle (14) and the powers (60). Drives the body
## exclusively for the ~0.2–0.4 s the step takes. Not while climbing, flying, wall-running or on a web.

@export var order : int = 12

var rig: Node3D
var active := false
var catches := 0
var last := {}                                ## tests: {rise, top, fwd}
var _st := {}
var _run_up := Vector3.ZERO                   ## my horizontal velocity the last tick I was on the ground (the run-up)

## my body's size ÷ a reference body's (rig_xr TRACKING SCALE): the leg's reach + speeds scale with it (LegCatch § SIZE)
func _scale() -> float:
	var ts = rig.get("tracking_scale") if rig else null
	return float(ts) if ts != null else XRServer.world_scale

func _power() -> Node:
	return rig.find_child("PowerWebVR", true, false) if rig else null

func _busy(pb: XRToolsPlayerBody) -> bool:
	for p in pb._movement_providers:
		if p is XRToolsMovementClimb and p.is_active: return true
	if rig and rig.get("mantle") and rig.mantle.active: return true
	var pw := _power()
	if pw:
		if pw.get("wallrun") == true: return true
		var f = pw.get("fly"); if f and f.flying: return true
		var w = pw.get("web"); if w and w.any(): return true
	return false

func physics_movement(delta: float, pb: XRToolsPlayerBody, disabled: bool):
	if rig == null: return
	if active:
		var v := LegCatch.step_velocity(pb, _st, delta)
		if v == Vector3.INF:
			active = false; pb.velocity.y = minf(pb.velocity.y, 0.0)
			return false
		pb.velocity = pb.move_player(v)
		return true
	if pb.on_ground: _run_up = Vector3(pb.velocity.x, 0, pb.velocity.z)
	var s := _scale()
	if disabled or pb.on_ground or pb.velocity.y < -LegCatch.max_fall(s) or _busy(pb): return
	var cam: Transform3D = rig.camera.global_transform
	var f := cam.basis.z.slide(Vector3.UP).normalized(); var r := cam.basis.x.slide(Vector3.UP).normalized()
	var gcv: Vector2 = pb.ground_control_velocity
	var wish := f * -gcv.y + r * gcv.x
	var hv := Vector3(pb.velocity.x, 0, pb.velocity.z)
	var it: Array = LegCatch.intent(hv, wish, delta, s, _run_up)
	if (it[0] as Vector3) == Vector3.ZERO: return
	var c := LegCatch.find(pb, it[0], it[1], s)
	if c.is_empty(): return
	_st = LegCatch.start(pb, c, hv, s, _run_up); active = true; catches += 1
	last = {"rise": snappedf(float(c.rise), 0.01), "top": c.top, "fwd": snappedf(float(_st.fwd), 0.01), "s": snappedf(s, 0.001),
		"run_up": snappedf(_run_up.length(), 0.01)}
	print("[legcatch] vr rise %.2f m, on at %.2f m/s" % [float(c.rise), float(_st.fwd)])
	if rig.has_method("haptic"): rig.haptic("L", 0.15, 0.03); rig.haptic("R", 0.15, 0.03)
	var v := LegCatch.step_velocity(pb, _st, delta)
	if v != Vector3.INF: pb.velocity = pb.move_player(v)
	return true
