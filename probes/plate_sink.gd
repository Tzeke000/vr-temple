extends SceneTree
# (10-30) Zeke: "the PLATE still sinks a little into the table". The game's dinner plate (Ø27 × 2.5 cm, 33 CoACD hulls,
# margin 2 mm, 0.55 kg) set down on a box tabletop; prints how far its lowest collider point ends up under the top.
# Run with the game's Jolt settings: GAME_PHYS=1 vr.sh probe probes/plate_sink.gd
# env: HULLS=<path to dinner_plate.glb.hulls.json>  MARGIN (hull margin, default 0.002)  TMARGIN (table box margin, Godot
#      default 0.04)  CCD=0|1 (1)  DROP (m above the top, 0.002)  SECS (3)  ONLY=10,19 (hull indices)  MASS (0.55)
#      TILT=deg rolls the plate before the drop
# Measured 10-30: 6.2 mm under (8.4 worst) with the game's settings; ONLY the 6 foot pieces 0.8 mm; speculative distance 2 mm
# (< the 2.4 mm the next underside pieces sit above the foot) 0.8 mm ⇒ those near-bottom pieces' SPECULATIVE contacts win
# Jolt's manifold reduction (≤ 4 points, widest spread) over the foot's real ones ⇒ project speculative distance 2 mm:
# 0.0–2.0 mm in every drop / tilt case (DROP 0.002/0.05/0.3, TILT 8/20). Re-check any new compound prop with it.
var plate: RigidBody3D
var pts_all := []     # [CollisionShape3D, points]
func env(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
func _init() -> void:
	var table := StaticBody3D.new(); var tcs := CollisionShape3D.new(); var tb := BoxShape3D.new(); tb.size = Vector3(1.4, 0.08, 0.8)
	tb.margin = float(env("TMARGIN", "0.04")); tcs.shape = tb; table.add_child(tcs); table.position = Vector3(0, 0.72, 0); root.add_child(table)
	var j = JSON.parse_string(FileAccess.get_file_as_string(env("HULLS", "/data/projects/vr_iris/project/props/dinner_plate/dinner_plate.glb.hulls.json")))
	var hulls: Array = j.meshes.values()[0].hulls
	var only := []
	for s in str(env("ONLY", "")).split(",", false): only.append(int(s))
	plate = RigidBody3D.new(); plate.mass = float(env("MASS", "0.55")); plate.continuous_cd = env("CCD", "1") == "1"
	var pm := PhysicsMaterial.new(); pm.friction = 0.6; pm.bounce = 0.1; plate.physics_material_override = pm
	for i in hulls.size():
		if not only.is_empty() and not i in only: continue
		var h: Array = hulls[i]; var pv := PackedVector3Array()
		for k in range(0, h.size(), 3): pv.append(Vector3(h[k], h[k + 1], h[k + 2]))
		var sh := ConvexPolygonShape3D.new(); sh.points = pv; sh.margin = float(env("MARGIN", "0.002"))
		var cs := CollisionShape3D.new(); cs.shape = sh; plate.add_child(cs); pts_all.append([cs, pv])
	plate.position = Vector3(0, 0.76 + float(env("DROP", "0.002")), 0)
	plate.rotation.x = deg_to_rad(float(env("TILT", "0")))
	root.add_child(plate)
	var secs := float(env("SECS", "3"))
	var t := 0.0; var worst := 0.0
	while t < secs:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		worst = minf(worst, low() - 0.76)
	print("PLATE settled col-0.76 %+.4f m (worst during %+.4f) up=%.4f sleeping=%s hz=%d margin=%s ccd=%s pieces=%d" % [low() - 0.76, worst, plate.global_transform.basis.y.y, plate.sleeping, Engine.physics_ticks_per_second, env("MARGIN", "0.002"), plate.continuous_cd, pts_all.size()])
	quit()
func low() -> float:
	var lo := INF
	for e in pts_all:
		var xf: Transform3D = (e[0] as Node3D).global_transform
		for q in e[1]: lo = minf(lo, (xf * q).y)
	return lo
