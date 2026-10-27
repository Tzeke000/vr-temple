extends SceneTree
## GRAB + MECHANISMS unit suite (10-27, Zeke+Vale spec §1/§6): Iris's plug grab zone, walking friction per surface.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/grab_mech_unit.gd
var IB   ## iris_body.gd, loaded once the autoloads it uses (Net …) exist
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _init() -> void:
	await process_frame
	IB = load("res://scripts/iris_body.gd")
	# a plug pointing along world −Z at the origin (its tip frame: pins toward −z)
	var tip := Transform3D(Basis(), Vector3.ZERO)
	t("G1 a palm closed round the connector (3 cm off its axis) is ON the plug", IB.plug_grab_dist(tip, Vector3(0.03, 0, -0.03)) < IB.PLUG_GRAB_R)
	t("G2 a palm on the pins (8 cm out, 2 cm off) is on the plug too", IB.plug_grab_dist(tip, Vector3(0, 0.02, -0.08)) < IB.PLUG_GRAB_R)
	t("G3 10 cm to the side of the plug is NOT (the old 10 cm ball round the tip would have grabbed at 9.9 cm)", IB.plug_grab_dist(tip, Vector3(0.099, 0, 0)) > IB.PLUG_GRAB_R)
	t("G4 12 cm beyond the pin tips is NOT", IB.plug_grab_dist(tip, Vector3(0, 0, -0.20)) > IB.PLUG_GRAB_R)
	var turned := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(1, 2, 3))     # the zone turns + moves with the plug
	t("G5 the zone follows the plug's pose (a point 6 cm along its pins, turned 90°)", IB.plug_grab_dist(turned, turned * Vector3(0, 0, -0.06)) < 0.001)
	# walking friction (Surfaces): below the walking RCOF (0.20) the floor limits your acceleration to μ·g
	var ice := StaticBody3D.new(); Surfaces.tag(ice, "ice")
	var stone := StaticBody3D.new(); Surfaces.tag(stone, "stone")
	var glass := StaticBody3D.new(); Surfaces.tag(glass, "glass")
	t("W1 ice is traction-limited: μ_walk 0.08 ⇒ 0.785 m/s² at 9.81", absf(Surfaces.walk_accel_cap(ice, 9.81) - 0.785) < 0.01)
	t("W2 stone / glass (μ ≥ 0.20) walk normally (no cap)", Surfaces.walk_accel_cap(stone, 9.81) == INF and Surfaces.walk_accel_cap(glass, 9.81) == INF)
	t("W3 ice on the Moon is even slipperier (μ·1.62)", absf(Surfaces.walk_accel_cap(ice, 1.62) - 0.08 * 1.62) < 0.001)
	t("W4 nothing under you = no cap (null collider)", Surfaces.walk_accel_cap(null, 9.81) == INF)
	ice.free(); stone.free(); glass.free()
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
