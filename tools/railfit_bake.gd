extends SceneTree
## (b9rails2-1124, list DK-9-2) BAKE the rail FIT table (kit/rail_fit.gd — the footprint rule): for every railed gun × rail × attachment
## kind whose faces include that rail's face, the detents where its clamp lies on the rail's free span AND nothing of the gun's model
## is inside its parts → data/firearms/rail_fit.json, under a stamp (model vertex count + rail decls + every kind's footprint/parts).
## Rerun after ANY gun model / LAYOUT rail / attachment footprint change — harness unit/b9rails_unit F2 fails on a stale stamp or a
## table that differs from the live mesh rule.   godot --headless --path <project> -s tools/railfit_bake.gd
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd"); var GS = load("res://scripts/gun_sight.gd"); var RF = load("res://scripts/kit/rail_fit.gd")
	var out := {}
	var ids: Array = FA.LAYOUT.keys(); ids.sort()
	for gid in ids:
		var L: Dictionary = FA.LAYOUT[gid]
		if not (L.has("rail") or L.has("rails")): continue
		var t0 := Time.get_ticks_msec()
		var geo: Dictionary = RF.gun_geometry(L)
		var rails: Dictionary = RF.bake_gun(L, GS)
		out[gid] = {"stamp": RF.stamp(L, GS, (geo.body as PackedVector3Array).size() + (geo.up as PackedVector3Array).size()), "rails": rails}
		var n := 0
		for r in rails: for k in rails[r]: if not (rails[r][k] as Array).is_empty(): n += 1
		print("railfit_bake: %s %d rails, %d rail×kind fits (%d ms)" % [gid, rails.size(), n, Time.get_ticks_msec() - t0])
	var f := FileAccess.open("res://data/firearms/rail_fit.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", true, false)); f.close()
	print("railfit_bake: %d guns written" % out.size())
	quit(0)
