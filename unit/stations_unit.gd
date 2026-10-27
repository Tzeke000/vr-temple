extends SceneTree
## STATIONS unit suite (10-27, Zeke+Vale spec §7): the laser's sounds, the quivers' placement.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/stations_unit.gd
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _init() -> void:
	await process_frame
	var LG = load("res://scripts/laser_gun.gd")
	var n := Node3D.new(); root.add_child(n)
	var near: Array = LG.shot_sfx(n, Vector3.ZERO, Vector3(0, 0, -5), true)
	var far: Array = LG.shot_sfx(n, Vector3.ZERO, Vector3(0, 0, -60), true)
	var miss: Array = LG.shot_sfx(n, Vector3.ZERO, Vector3(0, 0, -69), false)
	t("L1 every shot has a muzzle sound (a falling chirp, 3D, ~0.2 s)", near[0] is AudioStreamPlayer3D and near[0].stream != null and absf(near[0].stream.get_length() - 0.2) < 0.02)
	t("L2 a hit cracks AT the target", near[1] is AudioStreamPlayer3D and (near[1] as Node3D).global_position.distance_to(Vector3(0, 0, -5)) < 1e-3)
	t("L3 the crack follows the energy that arrived: a 5 m hit is louder than a 60 m one (by ≥ 4 dB)", near[1].volume_db - far[1].volume_db >= 4.0)
	t("L4 no hit (faded out) ⇒ no crack", miss[1] == null)
	print("   crack 5 m %.1f dB, 60 m %.1f dB" % [near[1].volume_db, far[1].volume_db])
	# quivers: their mouths sit exactly where the arrow grab is measured from, behind each shoulder, upright-ish
	var RX = load("res://scripts/rig_xr.gd")
	var head := Transform3D(Basis(Vector3.UP, 0.7), Vector3(1, 1.6, 2))
	for side in [-1.0, 1.0]:
		var q: Transform3D = RX.quiver_xf(head, side)
		var grab_at: Vector3 = head * Vector3(side * 0.12, -0.12, 0.2)
		t("Q%s the %s quiver's mouth is at the arrow-grab spot (< 3 cm)" % ["1" if side < 0 else "2", "left" if side < 0 else "right"], q.origin.distance_to(grab_at) < 0.03)
		t("Q%s …it hangs DOWN the back (mouth up)" % ["3" if side < 0 else "4"], q.basis.y.normalized().dot(Vector3.UP) > 0.8)
	var nod := Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, -0.6), Vector3(1, 1.6, 2))
	t("Q5 looking down doesn't swing the quiver up over your head (yaw only)", RX.quiver_xf(nod, 1.0).basis.y.normalized().dot(Vector3.UP) > 0.8)
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
