extends SceneTree
## COLLIDER THICKNESS FLOOR unit suite (bug pass 6, 10-28) — prop.gd MIN_THICK (12 mm) on the offline convex pieces.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/collider_thick_unit.gd
## Measured basis: the floor only ever stopped a BLADE tunnelling (training D3, 25 m/s stab); on a vessel it is pure fat
## (beaker exposed-surface fat 0.027 without it, 0.072 world-axis, 0.201 own-axis), and world axes miss a tilted blade piece.
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

## the thinnest width of a point set over its own principal axes (and the three widths)
func widths(pv: PackedVector3Array, axes: Array) -> Array:
	var out := []
	for a in axes:
		var lo := INF; var hi := -INF
		for q in pv: lo = minf(lo, q.dot(a)); hi = maxf(hi, q.dot(a))
		out.append(hi - lo)
	return out

func raw_hulls(glb: String) -> Array:
	var j = JSON.parse_string(FileAccess.get_file_as_string(glb + ".hulls.json"))
	var arr := []
	for k in j.meshes:
		for h in j.meshes[k].hulls:
			var pv := PackedVector3Array()
			for i in range(0, (h as Array).size() - 2, 3): pv.append(Vector3(h[i], h[i + 1], h[i + 2]))
			if pv.size() >= 4: arr.append(pv)
	return arr

func _init() -> void:
	await process_frame
	var P = load("res://scripts/prop.gd")
	# T1 a 4 mm slab tilted 45° (normal in the XY plane): world axes see ≥ 45 mm everywhere, its own normal sees 4 mm
	var b := Basis(Vector3.BACK, PI * 0.25)
	var slab := PackedVector3Array()
	for x in [-0.03, 0.03]:
		for y in [-0.002, 0.002]:
			for z in [-0.03, 0.03]: slab.append(b * Vector3(x, y, z))
	var n := b * Vector3.UP; var u := b * Vector3.RIGHT
	var src: String = (P as GDScript).source_code
	if not ("func principal_axes" in src and "THIN_GUARD" in src):   # the old world-axis floor: no own-axis code to call
		var gw: PackedVector3Array = P._min_thick(slab.duplicate())
		var w0: Array = widths(gw, [n, u, Vector3.BACK])
		t("T1 a 4 mm blade piece tilted 45° is grown to 12 mm along ITS OWN normal (world axes never saw it thin)", false, "world-axis floor: normal width %.4f m" % w0[0])
		t("T2 …and only there", false, "no own-axis floor"); t("T3 principal_axes", false, "missing")
		t("T4 blades keep the floor on their own axes", false, "no THIN_GUARD")
		t("T5 vessels collide as their TRUE pieces", false, "every model goes through the world-axis floor")
		print("unit collider_thick: %d failed" % fails); quit(1); return
	var g: PackedVector3Array = P._min_thick(slab.duplicate(), "obb")
	var w: Array = widths(g, [n, u, Vector3.BACK])
	t("T1 a 4 mm blade piece tilted 45° is grown to 12 mm along ITS OWN normal (world axes never saw it thin)",
		absf(w[0] - 0.012) < 2e-4, "normal width %.4f m" % w[0])
	t("T2 …and only there: its 60 × 60 mm face is unchanged (no in-plane stretch)", absf(w[1] - 0.06) < 2e-4 and absf(w[2] - 0.06) < 2e-4,
		"in-plane %.4f × %.4f m" % [w[1], w[2]])
	var ax: Array = P.principal_axes(slab)
	var ortho: bool = absf((ax[0] as Vector3).dot(ax[1])) < 1e-4 and absf((ax[0] as Vector3).dot(ax[2])) < 1e-4 and absf((ax[1] as Vector3).dot(ax[2])) < 1e-4
	var found_n := false
	for a in ax: if absf((a as Vector3).dot(n)) > 0.9999: found_n = true
	t("T3 principal_axes is orthonormal and finds the slab normal", ortho and found_n, str(ax))
	# T4 the REAL models: blades keep the floor on their own axes; everything else collides as its true decomposed shape
	var guarded := []; var thin := []
	for glb in P.THIN_GUARD:
		var pcs: Array = []
		for k in (JSON.parse_string(FileAccess.get_file_as_string(glb + ".hulls.json")).meshes as Dictionary): pcs += P.model_hulls(glb, k)
		for pv in pcs:
			guarded.append(glb.get_file())
			var ws: Array = widths(pv, P.principal_axes(pv))
			if (ws.min() as float) < P.MIN_THICK - 2e-4: thin.append("%s %.4f" % [glb.get_file(), ws.min()])
	t("T4 dagger / sword / arrow pieces are ≥ 12 mm thick along their own axes (the anti-tunnel floor, %d pieces)" % guarded.size(),
		guarded.size() > 0 and thin.is_empty(), str(thin.slice(0, 4)))
	var grown := []
	for m in ["beaker/beaker", "mug/mug", "bowl/bowl", "pint_glass/pint_glass", "hanging_lantern/hanging_lantern", "laser_gun/laser_gun", "dinner_plate/dinner_plate"]:
		var glb := "res://props/%s.glb" % m
		var raw := raw_hulls(glb); var got: Array = []
		for k in (JSON.parse_string(FileAccess.get_file_as_string(glb + ".hulls.json")).meshes as Dictionary): got += P.model_hulls(glb, k)
		var diff := 0
		for i in mini(raw.size(), got.size()):
			for k in (raw[i] as PackedVector3Array).size():
				if (raw[i][k] as Vector3).distance_to(got[i][k]) > 1e-6: diff += 1; break
		if diff > 0 or raw.size() != got.size(): grown.append("%s %d/%d" % [m.get_file(), diff, raw.size()])
	t("T5 vessels, tableware, the lantern and the gun collide as their TRUE pieces (none grown: a 3 mm wall stays 3 mm)", grown.is_empty(), str(grown))
	print("unit collider_thick: %d failed" % fails)
	quit(1 if fails > 0 else 0)
