extends SceneTree
## HAND JOINT MOVING-FLOOR STATE (night-1103 bug pass; bugpass4's moving-floor gate, prop.gd _hj_mover_t / _hj_on_mover).
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/hj_mover_unit.gd
##  M1 the last hand lets go → the moving-floor timer + rig-frame flag are cleared (a throw from the raft left up to 0.5 s:
##     the NEXT grab on solid ground ran in the rig frame with the rig's carry added — what 154feac gated off)
##  M2 a hold step with a stale timer and NO XR rig (_hj_rig null: a hand not under an XROrigin3D) raises no script error
##     (it read _hj_rig.global_transform on a null every tick until the timer ran out)
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

class Catch extends Logger:
	var lines: Array[String] = []
	var mx := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		mx.lock(); lines.append("%s %s" % [code, rationale]); mx.unlock()
	func _log_message(message: String, error: bool) -> void:
		pass

func _init() -> void:
	await process_frame
	var stage := Node3D.new(); root.add_child(stage)
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = "hj_unit_can"; p.shape_kind = "cylinder"; p.size = Vector3(0.033, 0.119, 0); p.position = Vector3(0, 1, 0)
	stage.add_child(p)
	await physics_frame
	# M1
	p._hj_mover_t = 0.4; p._hj_on_mover = true
	p.let_go(Node3D.new(), Vector3.ZERO, Vector3.ZERO)
	t("M1 let go → moving-floor state cleared", p._hj_mover_t <= 0.0 and not p._hj_on_mover, "timer %.2f on_mover %s" % [p._hj_mover_t, p._hj_on_mover])
	# M2
	var c := Catch.new(); OS.add_logger(c)
	await physics_frame
	p._hj_rig = null; p._hj_mover_t = 0.4
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
	var T := p.global_transform; var com := p.global_position
	p._hj_step(st, T, Vector3.ZERO, com, com, com, Vector3(0, -9.8, 0), 300.0, 15.0, 1.0 / 90.0, null)
	await physics_frame
	OS.remove_logger(c)
	var errs := c.lines.filter(func(l): return "null" in l or "Nil" in l)
	t("M2 a hold step with a stale timer and no XR rig: no null access", errs.is_empty(), "%d: %s" % [errs.size(), errs.slice(0, 1)])
	p._hj_free()
	print("hj_mover_unit: %d fail" % fails)
	quit(1 if fails else 0)
