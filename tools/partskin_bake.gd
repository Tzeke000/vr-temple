extends SceneTree
## (fix9a4-1124, Deploy 9A) BAKE every gun type's part skin (firearm._plan_part_skin + the part's leaf fit: ~0.2–0.8 s of GDScript per type,
## all of it at boot in the armory) into data/firearms/part_skin.json, under firearm.part_stamp() of their inputs. Rerun after ANY gun model,
## LAYOUT collider/grip, hand-skin or part-fit change — a stale stamp falls back to the live fit with a warning, and harness
## unit/partskin_bake_unit.gd B1/B2 fail until the table is rebaked.
##   godot --headless --path <project> -s tools/partskin_bake.gd
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd")
	FA._part_baked = {}                              # fit LIVE (never read the old table)
	var out := {}
	for gid in FA.LAYOUT:
		var g: RigidBody3D = RigidBody3D.new(); g.set_script(FA); g.configure("bake_%s" % gid, gid); g.freeze = true
		root.add_child(g)
		if FA._part_plan_cache.has(gid):
			out[gid] = {"stamp": str(FA.part_last_stamp.get(gid, "")), "plan": var_to_str(FA._part_plan_cache[gid]), "fit": var_to_str(FA._part_fit_cache.get(gid, []))}
		g.free()
	var f := FileAccess.open("res://data/firearms/part_skin.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", true, false)); f.close()
	print("partskin_bake: %d entries written" % out.size())
	quit(0)
