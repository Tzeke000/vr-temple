extends SceneTree
## HANDLE GRIPS + MASS MODEL unit suite (10-27, Zeke+Vale spec §7 P1 "sword too light and poorly aligned in grip; dagger grab
## should default to the hilt"). prop.gd axis_grip_basis / mass_props / grip_pose_of / _get_grab_point.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/grip_mass_unit.gd
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _init() -> void:
	await process_frame
	var PR = load("res://scripts/prop.gd")
	# a sword lying flat on a table (blade −Y along world +X, flat up), a fist pointing forward (−Z) with the knuckles up
	var lying := Basis(Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0))   # local Y → world −X ⇒ blade (−Y) → +X (a proper rotation)
	var fist := Vector3(0, 0, -1); var knuckles := Vector3(0, 1, 0)
	var b: Basis = PR.axis_grip_basis(lying, Vector3(0, -1, 0), fist, Vector3(1, 0, 0), knuckles)
	t("H1 the blade ends up along the fist (out of the thumb side)", (b * Vector3(0, -1, 0)).dot(fist) > 0.999)
	t("H2 the true edge faces the knuckles (±)", absf((b * Vector3(1, 0, 0)).dot(knuckles)) > 0.999)
	t("H3 the result is a proper rotation", absf(b.determinant() - 1.0) < 1e-4)
	# taken the other way round (blade pointing back along the forearm) = a reverse / ice-pick grip, not flipped
	var back := Basis(Vector3.RIGHT, -PI * 0.5)          # its blade points +Z (back along the forearm of a fist pointing −Z)
	var rev: Basis = PR.axis_grip_basis(back.rotated(Vector3.UP, 0.3), Vector3(0, -1, 0), Vector3(0, 0, -1))
	t("H4 grabbed blade-backwards it stays a REVERSE grip (blade opposite the fist direction)", (rev * Vector3(0, -1, 0)).dot(Vector3(0, 0, -1)) < -0.999)
	var nr: Basis = PR.axis_grip_basis(lying, Vector3(0, -1, 0), Vector3(1, 0, 0))
	t("H5 already aligned + no edge rule ⇒ unchanged (keeps your roll)", nr.is_equal_approx(lying))
	# MASS MODEL: the sword's real distribution
	var sword := [{"from": Vector3(0, 0.108, 0), "to": Vector3(0, -0.576, 0), "kg": 0.70, "taper": 0.6, "w": 0.020},
		{"at": Vector3(0, 0.123, 0), "kg": 0.17, "w": 0.118}, {"from": Vector3(0, 0.138, 0), "to": Vector3(0, 0.324, 0), "kg": 0.08, "w": 0.015},
		{"at": Vector3(0, 0.349, 0), "kg": 0.25, "w": 0.03}]
	var mp: Dictionary = PR.mass_props(sword)
	var pob: float = 0.123 - (mp.com as Vector3).y
	print("   sword: %.3f kg, balance %.3f m before the cross, I_com %s, I about the hand %.3f" % [mp.kg, pob, mp.inertia, mp.inertia.x + mp.kg * pow(0.231 - mp.com.y, 2)])
	t("M1 1.2 kg arming sword (real 1.1–1.4)", absf(mp.kg - 1.2) < 1e-4)
	t("M2 balance 10–15 cm before the cross", pob > 0.10 and pob < 0.15)
	t("M3 swing inertia ≈ a uniform 0.95 m rod (m·L²/12 = 0.090 ± 20 %) — not the 0.053 uniform density over the hulls gave", absf(mp.inertia.x - 0.090) < 0.018 and absf(mp.inertia.z - 0.090) < 0.018)
	t("M4 twist about the blade is small (< 0.005)", mp.inertia.y < 0.005)
	var pt: Dictionary = PR.mass_props([{"at": Vector3(1, 2, 3), "kg": 2.0}])
	t("M5 a single point mass: its own position, no inertia", (pt.com as Vector3).is_equal_approx(Vector3(1, 2, 3)) and pt.inertia.length() < 1e-6)
	# a real XR rig: the grab goes through _get_grab_point with a tracked GRIP pose → the handle in the fist
	var g := GDScript.new(); g.source_code = "extends XROrigin3D\nvar grip_l: XRController3D\nvar grip_r: XRController3D"; g.reload()
	var rig := XROrigin3D.new(); rig.set_script(g); root.add_child(rig)
	var aim := XRController3D.new(); aim.tracker = "right_hand"; rig.add_child(aim)
	var grabber := Node3D.new(); aim.add_child(grabber)
	var gp := XRController3D.new(); gp.tracker = "right_hand"; gp.pose = "grip"; rig.add_child(gp); rig.grip_r = gp
	t("R1 no tracked grip pose (headless) ⇒ grip_pose_of = null ⇒ the old wrist-kept rule", PR.grip_pose_of(grabber) == null)
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
