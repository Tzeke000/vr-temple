extends SceneTree
## MY AVATAR'S HEAD SHADOW + EYE POINT unit suite (Zeke+Vale spec 10-26 P1 "player avatar head casts no shadow"; 10-27).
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
	# EYE POINT sanity (the crouch/standing fix rests on it): every bundled avatar's eyes end up 2–12 cm ahead of its head bone
	var bad := []
	for id in ["anna", "base_male", "bruno", "jennifer", "jimmy", "kate", "kyle", "oldmoustache", "olivia", "seed_san", "sendagaya_shino", "bee_warrior"]:
		var a := Node3D.new(); a.set_script(load("res://scripts/avatar_body.gd")); a.is_self = true
		root.add_child(a)
		if not a.setup(id, 1.74): bad.append(id + ":load"); a.queue_free(); continue
		var sb: Basis = a.skel.global_transform.basis.orthonormalized().inverse()
		var f: Vector3 = (sb * (a.global_transform.basis * Vector3.FORWARD)).normalized()
		var fw: float = (a._eye_vec as Vector3).dot(f) * a._scale
		if fw < 0.02 or fw > 0.12: bad.append("%s %.3f" % [id, fw])
		a.queue_free()
	t("E1 every bundled avatar's eye point is 2–12 cm ahead of its head bone (VRM offsets were 0, −6 cm, +18 cm)", bad.is_empty(), str(bad))
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
