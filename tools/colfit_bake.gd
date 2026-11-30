extends SceneTree
## (colfit-1123, list DK-8E) BAKE every gun's + magazine's fitted collider rows (firearm.fit_colliders: the best-first volume split of
## each box round the drawn mesh + its visual-hull solid) into data/firearms/colliders_fit.json, so a gun type's FIRST spawn reads a
## table instead of fitting (~0.5 s of GDScript per type). Rerun after ANY gun/mag model or LAYOUT collider change — a stale stamp falls
## back to the live fit with a warning, and harness unit/colfit_unit.gd K5 fails until the table is rebaked.
##   godot --headless --path <project> -s tools/colfit_bake.gd
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd")
	var MG = load("res://scripts/firearm_mag.gd")
	FA._baked = {}                                   # fit LIVE (never read the old table)
	var out := {}
	for gid in FA.LAYOUT:
		var g: RigidBody3D = RigidBody3D.new(); g.set_script(FA); g.configure("bake_%s" % gid, gid); g.freeze = true
		root.add_child(g)
		out[gid] = {"stamp": _stamp_before(FA, gid), "rows": FA.rows_to_json(FA._fit_cache[gid]), "fill": _fill_json(FA._fill_cache.get(gid, []))}
		g.free()
	for mk in MG.KINDS:
		for loaded in [true, false]:
			var m: RigidBody3D = RigidBody3D.new(); m.set_script(MG); m.configure("bake_%s" % mk, mk, -1 if loaded else 0); m.freeze = true
			root.add_child(m)
			for key in MG._fit_cache:
				if not out.has(key): out[key] = {"stamp": str(FA.last_stamp.get(key, "")), "rows": FA.rows_to_json(MG._fit_cache[key])}
			m.free()
	var f := FileAccess.open("res://data/firearms/colliders_fit.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", true, false)); f.close()
	print("colfit_bake: %d entries written" % out.size())
	quit(0)
func _stamp_before(FA, gid: String) -> String:
	return str(FA.last_stamp.get(gid, ""))
func _fill_json(rows: Array) -> Array:
	var o: Array = []
	for r in rows: o.append([snappedf(r[0].x, 1e-5), snappedf(r[0].y, 1e-5), snappedf(r[0].z, 1e-5), snappedf(r[1].x, 1e-5), snappedf(r[1].y, 1e-5), snappedf(r[1].z, 1e-5)])
	return o
