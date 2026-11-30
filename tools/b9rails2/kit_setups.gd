extends SceneTree
## (b9rails2-1124) LOOK-STILL setups: real guns with attachments seated by the LIVE fit rule (gun_sight.rail_detents: the baked mesh fit +
## overlap with what's already on) — each picked at a detent the rule allows — written as gun-frame transforms for tools/b9rails2/kit_look.py.
##   godot --headless --path <project> -s tools/b9rails2/kit_setups.gd -- OUT.json
const SETUPS := [
	["m16_full", "m16a4", [["Rail", "scope4", 0.5], ["RailFore", "peq", 0.75], ["RailLeft", "flashlight", 0.6], ["RailRight", "laser", 0.6], ["RailUnder", "ubgl", 0.5]]],
	["m16_long", "m16a4", [["Rail", "scope_long", 0.5], ["RailFore", "red_dot", 0.9], ["RailLeft", "peq", 0.5]]],
	["m16_short", "m16a4", [["Rail", "scope_short", 0.5], ["RailRight", "flashlight", 0.3], ["RailRight2", "laser", 0.9]]],
	["deagle", "desert_eagle", [["Rail", "reflex_r3", 0.5], ["RailUnder", "laser", 0.5]]],
	["deagle_light", "desert_eagle", [["RailUnder", "flashlight", 0.5]]],
	["ar_scope", "assault_rifle", [["Rail", "scope4", 0.5]]],
	# (attach9b-1124) the downloaded holo + the PEQ / light on a pistol rail
	["m16_holo", "m16a4", [["Rail", "holo", 0.5], ["RailUnder", "flashlight", 0.4], ["RailLeft", "peq", 0.5]]],
	["deagle_peq", "desert_eagle", [["Rail", "red_dot", 0.5], ["RailUnder", "peq", 0.5]]],
	["m16_lpvo", "m16a4", [["RailFore", "scope_lpvo", 0.0], ["RailUnder", "ubgl", 0.5]]]]
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd"); var GS = load("res://scripts/gun_sight.gd")
	var out := []
	for S in SETUPS:
		var g := RigidBody3D.new(); g.set_script(FA); g.configure("look_" + S[0], S[1]); g.freeze = true; g.collision_layer = 0; g.collision_mask = 0
		root.add_child(g); await physics_frame
		var atts := []; var fold := false; var made := []
		for a in S[2]:
			var r = g.find_child(a[0], false, false) if a[0] != "Rail" else g.rail
			var p := RigidBody3D.new(); p.set_script(GS); p.configure("look_%s_%s" % [S[0], a[1]], a[1]); p.freeze = true; p.collision_layer = 0; p.collision_mask = 0
			root.add_child(p); await process_frame; made.append(p)
			var ds: Array = p.rail_detents(r)
			if ds.is_empty(): print("NOFIT ", S[0], " ", a); continue
			var z: float = float(ds[clampi(int(round(float(a[2]) * (ds.size() - 1))), 0, ds.size() - 1)])
			var seat: Transform3D = g.rail_seat(r, z)
			p.global_transform = g.global_transform * seat; r.seated = p; p.docked = true
			if r == g.rail and FA.fold_needed(FA.LAYOUT[S[1]], z, float((p.K.body[1] as Vector3).z)): fold = true
			var b := seat.basis; var o := seat.origin
			atts.append({"glb": ProjectSettings.globalize_path(str(p.K.glb)), "kind": a[1], "rail": a[0], "z": z, "xf": [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, o.x, o.y, o.z]})
			print("SEAT %s %s on %s z %.4f (%d detents allowed)" % [S[0], a[1], a[0], z, ds.size()])
		var L: Dictionary = FA.LAYOUT[S[1]]
		out.append({"name": S[0], "gun": ProjectSettings.globalize_path(str(L.glb)), "atts": atts, "fold": fold, "fold_node": str(L.get("fold", {}).get("node", "")), "fold_deg": float(L.get("fold", {}).get("deg", 0.0))})
		for p in made: p.free()
		g.free()
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE); f.store_string(JSON.stringify(out, " ")); f.close()
	quit(0)
