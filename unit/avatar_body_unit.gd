extends SceneTree
## MY AVATAR'S HEAD SHADOW + EYE POINT unit suite (eye point rebuilt 10-30: E1–E6) (Zeke+Vale spec 10-26 P1 "player avatar head casts no shadow"; 10-27).
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/avatar_body_unit.gd
## Zeke's own avatar is a PRIVATE glTF (R_Avatar + SpartanHelmet): no godot-vrm "(Shadow)" copies, so the helmet — routed
## mirror-only — cast no shadow at all. Here a bundled VRM is stripped back to that state (no Headless/Shadow copies, no
## layer annotations, one mesh named like a helmet) and routed again.
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _strip_to_private(ab) -> MeshInstance3D:
	var helmet: MeshInstance3D = null
	for m in ab.model.find_children("*", "MeshInstance3D", true, false):
		var nm := str(m.name)
		if nm.ends_with(" (Shadow)") or nm.ends_with(" (Headless)"): m.get_parent().remove_child(m); m.free(); continue
		m.layers = 1; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if helmet == null: helmet = m
	if helmet: helmet.name = "SpartanHelmet"
	return helmet

func _init() -> void:
	await process_frame
	var ab := Node3D.new(); ab.set_script(load("res://scripts/avatar_body.gd")); ab.is_self = true
	root.add_child(ab)
	t("A0 bundled avatar loads (kyle)", ab.setup("kyle", 1.74))
	var helmet := _strip_to_private(ab)
	ab._route_layers()
	var tw = helmet.get_parent().get_node_or_null(NodePath("SpartanHelmet (Shadow)")) if helmet else null
	t("S1 private avatar: the helmet is mirror-only for me (layer 2, no shadow of its own)", helmet != null and helmet.layers == 2 and helmet.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	t("S2 …and gets a shadow-only twin on my eyes' layer (8) on the same skeleton + skin", tw != null and tw.layers == 8 and tw.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		and tw.skeleton == helmet.skeleton and tw.skin == helmet.skin and tw.mesh == helmet.mesh)
	ab._route_layers()
	var n := 0
	for m in helmet.get_parent().get_children(): if str(m.name).begins_with("SpartanHelmet"): n += 1
	t("S3 routing again doesn't stack a second twin", n == 2, "%d nodes" % n)
	var other := Node3D.new(); other.set_script(load("res://scripts/avatar_body.gd")); other.is_self = false
	root.add_child(other); other.setup("kyle", 1.74)
	var h2 := _strip_to_private(other); other._route_layers()
	t("S4 someone else's avatar: the helmet is just visible + casting (layer 4), no twin", h2.layers == 4 and h2.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		and h2.get_parent().get_node_or_null(NodePath("SpartanHelmet (Shadow)")) == null)
	# EYE POINT (10-30, Zeke in the Bee: "my eyes are inside its NECK"): the camera sits wherever the avatar's eye point
	# lands, and the avatar is scaled by it — the old rule left it AT THE HEAD BONE (the top of the neck) on 9 of 13.
	# References measured OUTSIDE the code under test: Blender renders of the heads in rest pose with a 1 cm ruler
	# (scratch 10-30: kyle's pupils 8.9 cm above the head bone, kate's 15.2, bruno's ~7.4 under the helmet rim; the Bee's
	# compound eye exactly at the LookOffset its build placed at (0, 1.57, fwd 0.36) model m) — model units, at rest.
	var REF := {"kyle": [0.089, 0.015], "kate": [0.152, 0.015], "bruno": [0.074, 0.02], "bee_warrior": [0.043 / 1.0362, 0.01]}
	var bad1 := []; var bad2 := []; var bad3 := []; var bad4 := []; var bad5 := []
	for id in ["anna", "base_male", "bruno", "jennifer", "jimmy", "kate", "kyle", "oldmoustache", "olivia", "seed_san", "sendagaya_shino", "bee_warrior", "vrm1_constraint_twist_sample"]:
		var a := Node3D.new(); a.set_script(load("res://scripts/avatar_body.gd")); a.is_self = true
		root.add_child(a)
		if not a.setup(id, 1.74): bad1.append(id + ":load"); a.queue_free(); continue
		var sk: Skeleton3D = a.skel
		var eye: Vector3 = a._eye_world()
		var hb: Vector3 = sk.global_transform * a._rest_global(a._bone["Head"]).origin
		var f: Vector3 = (a.global_transform.basis * Vector3.FORWARD).normalized()
		if not (str(a.get("eye_source")) in ["lids", "eye_bones", "look_offset", "mouth"]): bad1.append("%s:%s" % [id, a.get("eye_source")])
		if absf(eye.y - 1.74 * 0.935) > 0.01: bad2.append("%s %.3f" % [id, eye.y])
		if eye.y - hb.y < 0.03: bad3.append("%s %.3f" % [id, eye.y - hb.y])
		if not a.has_method("_inside_head") or not a._inside_head(eye, f): bad4.append(id)
		if REF.has(id):
			var up_model: float = (eye.y - hb.y) / a._scale
			if absf(up_model - float(REF[id][0])) > float(REF[id][1]): bad5.append("%s %.3f vs %.3f" % [id, up_model, REF[id][0]])
		a.queue_free()
	t("E1 every bundled avatar's eye point is MEASURED on the model (eyelids / eye bones / its own LookOffset / mouth)", bad1.is_empty(), str(bad1))
	t("E2 …and at rest it sits at the player's eye height (1.74 m × 0.935 ± 1 cm) — avatars no longer come out 9–37 cm tall", bad2.is_empty(), str(bad2))
	t("E3 …at least 3 cm ABOVE the head bone (the old rule put the camera at the top of the neck)", bad3.is_empty(), str(bad3))
	t("E4 …inside the head's own geometry (not in front of the face, not in the collar)", bad4.is_empty(), str(bad4))
	t("E5 …within 1–2 cm of the eyes measured on renders (kyle, kate, bruno, the Bee)", bad5.is_empty(), str(bad5))
	var bee := Node3D.new(); bee.set_script(load("res://scripts/avatar_body.gd")); bee.is_self = true; root.add_child(bee)
	bee.setup("bee_warrior", 1.74)
	var bsk: Skeleton3D = bee.skel
	var beye: Vector3 = bee._eye_world()
	var want: Vector3 = bsk.global_transform * Vector3(0.0, 1.57, 0.36)          # the build's LookOffset (model m, glTF +Z = its front)
	t("E6 the Bee: my camera sits ON its compound eyes (the build's LookOffset), not 8 cm back where the head meets the fur collar",
		str(bee.get("eye_source")) == "look_offset" and beye.distance_to(want) < 0.01, "%s %s vs %s (%.3f m)" % [bee.get("eye_source"), beye, want, beye.distance_to(want)])
	bee.queue_free()
	# CROUCH ON EVERY BODY (kylecrouch-1103): the crouch model was tuned on anna; kyle (the default) put his knees 15–17 cm
	# ahead of the eyes, bruno 18–19. The model's own knee (xr/body C2 measures the IK'd bone ~1 cm off it) at the two
	# xr/body depths for a 1.74 m player, every bundled avatar: ≤ 8 cm ahead, the lean within LEAN_LIMIT.
	var badc := []; var worst := ""
	var wk := -1.0
	for id in ["anna", "base_male", "bruno", "jennifer", "jimmy", "kate", "kyle", "oldmoustache", "olivia", "seed_san", "sendagaya_shino", "bee_warrior", "vrm1_constraint_twist_sample"]:
		var a := Node3D.new(); a.set_script(load("res://scripts/avatar_body.gd")); a.is_self = true
		root.add_child(a)
		if not a.setup(id, 1.74): badc.append(id + ":load"); a.queue_free(); continue
		for eh in [1.15, 0.95]:
			var hd := Transform3D(Basis(), Vector3(0, eh, 0))
			a.drive(hd, hd, hd, 0.0, 0.016)
			var c: Dictionary = a.crouch
			if float(c.knee_x_pred) > 0.08 or float(c.lean_deg) > a.LEAN_LIMIT + 0.1: badc.append("%s@%.2f knee %.3f lean %.0f" % [id, eh, c.knee_x_pred, c.lean_deg])
			if float(c.knee_x_pred) > wk: wk = float(c.knee_x_pred); worst = "%s@%.2f %.3f" % [id, eh, wk]
		a.queue_free()
	t("C1 crouched to 1.15 / 0.95 m, every bundled avatar's knees ≤ 8 cm ahead of its eyes (kyle was 17, bruno 19)", badc.is_empty(), "%s worst %s" % [badc, worst])
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
