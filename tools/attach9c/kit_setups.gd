extends SceneTree
## (attach9c-1124: a copy of tools/b9rails2/kit_setups.gd with the round-2 setups) (b9rails2-1124) LOOK-STILL setups: real guns with attachments seated by the LIVE fit rule (gun_sight.rail_detents: the baked mesh fit +
## overlap with what's already on) — each picked at a detent the rule allows — written as gun-frame transforms for tools/b9rails2/kit_look.py.
##   godot --headless --path <project> -s tools/b9rails2/kit_setups.gd -- OUT.json
const SETUPS := [
	# (attach9c-1124) EVERY round-2 attachment, seated by the live fit rule on the M16A4 + the Desert Eagle (the contact sheet)
	["m16_holo2", "m16a4", [["Rail", "holo_xps", 0.5], ["RailUnder", "grip_vert", 0.5], ["RailLeft", "light_good", 0.5], ["RailRight", "laser_green", 0.5]]],
	["m16_prism", "m16a4", [["Rail", "scope_short", 0.5], ["RailUnder", "grip_afg", 0.5], ["RailLeft", "light_flood", 0.5], ["RailRight", "laser", 0.5]]],
	["m16_scifi", "m16a4", [["Rail", "red_dot_scifi", 0.5], ["RailUnder", "grip_stubby", 0.6], ["RailLeft", "peq2", 0.5], ["RailRight", "laser_blue", 0.5]]],
	["m16_scifi2", "m16a4", [["RailFore", "holo_scifi", 0.6], ["RailLeft", "light_cheap", 0.5]]],
	["deagle_ks", "desert_eagle", [["Rail", "reflex_ks", 0.5], ["RailUnder", "light_good", 0.5]]],
	["deagle_scifi", "desert_eagle", [["Rail", "holo_scifi", 0.5], ["RailUnder", "laser_green", 0.5]]],
	["deagle_flood", "desert_eagle", [["Rail", "red_dot_scifi", 0.5], ["RailUnder", "light_flood", 0.5]]],
	["deagle_grip", "desert_eagle", [["Rail", "holo_xps", 0.5], ["RailUnder", "grip_vert", 0.5]]]]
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
