extends SceneTree
## SCALE unit suite (10-27, Zeke+Vale spec §7 P1 "reads 0 at the right edge but ~100.2 kg near the centre"; "support kg/lb,
## default pounds"). A VR player is judged by their BODY (XR Tools PlayerBody, under the headset) and footprint, not the
## XR origin (the play-space centre, which room-scale walking leaves behind).
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/scale_unit.gd
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _fake(src: String) -> Node3D:
	var g := GDScript.new(); g.source_code = src; g.reload()
	var n := Node3D.new(); n.set_script(g); return n
func _init() -> void:
	await process_frame
	var S = load("res://scripts/weigh_scale.gd")
	var sc: Node3D = Node3D.new(); sc.set_script(S); root.add_child(sc)
	await process_frame
	# a VR rig: origin = play-space centre 1.0 m off the plate; the PlayerBody (the person) stands on the plate's RIGHT EDGE
	var rig := _fake("extends Node3D\nvar body: Node3D\nvar rig_kind := \"xr\"")
	root.add_child(rig); rig.global_position = Vector3(1.0, 0, 0)
	var pb := _fake("extends Node3D\nvar ground_node = null\nvar on_ground := true")
	root.add_child(pb); rig.body = pb
	pb.global_position = Vector3(0.38, 0.06, 0.0)
	t("S1 feet = the PlayerBody, not the XR origin", S.feet_of(rig).distance_to(Vector3(0.38, 0.06, 0)) < 1e-4)
	t("S2 standing at the right edge (body 2 cm inside it) counts (the origin, 1 m away, read 0)", sc.player_on(rig))
	pb.global_position = Vector3(0.48, 0.06, 0.0)
	t("S3 heels on the edge (body 8 cm past it, footprint over the plate) still counts", sc.player_on(rig))
	pb.global_position = Vector3(0.62, 0.06, 0.0)
	t("S4 standing beside it (body 22 cm past the edge) does not", not sc.player_on(rig))
	pb.global_position = Vector3(0.0, 0.0, 0.0)
	t("S5 under/through it at floor height does not (feet must be at plate height)", not sc.player_on(rig))
	pb.ground_node = sc.plate_body; pb.global_position = Vector3(0.75, 0.06, 0.0)
	t("S6 the PlayerBody's floor IS the plate ⇒ on it, whatever the footprint guess", sc.player_on(rig))
	pb.on_ground = false
	t("S7 …but not while airborne (a jump off reads zero)", not sc.player_on(rig))
	var flat := _fake("extends Node3D\nvar rig_kind := \"flat\"")
	root.add_child(flat); flat.global_position = Vector3(-0.35, 0.06, 0.3)
	t("S8 a desktop player (no PlayerBody) is judged by its own position", S.feet_of(flat).distance_to(flat.global_position) < 1e-4 and sc.player_on(flat))
	var a: Array = S.fmt(30.7, "lb"); var b: Array = S.fmt(30.7, "kg")
	t("S9 lb default: 30.7 kg reads 67.7 lb (kg underneath)", a[0] == "67.7 lb" and a[1] == "30.7 kg")
	t("S10 kg setting: 30.7 kg (lb underneath)", b[0] == "30.7 kg" and b[1] == "67.7 lb")
	t("S11 the setting defaults to lb", str(Settings.DEFAULTS.profile.get("units", "")) == "lb")
	# (10-31, Zeke 10-29: "it reads my avatar at 220 lb but I'm 155") — YOUR weight setting wins over the avatar physique
	var St = load("res://scripts/strength.gd")
	var heavy := _fake("extends Node3D\nvar rig_kind := \"vr\"\nvar own_body = null")
	root.add_child(heavy)
	var phys := _fake("extends Node3D\nvar physique = null")
	var ph := _fake("extends Node3D\nvar total_mass := 100.0")
	phys.physique = ph; heavy.own_body = phys
	var SM = root.get_node("Settings")
	var prev = SM.get_value("profile", "weight_kg")
	SM.set_value("profile", "weight_kg", 0.0)
	t("S12 weight 0 (default) = the avatar's physique (100 kg)", absf(St.body_kg(heavy) - 100.0) < 1e-3 and float(SM.DEFAULTS.profile.get("weight_kg", -1.0)) == 0.0)
	SM.set_value("profile", "weight_kg", 70.3)
	t("S13 Your weight 70.3 kg wins: body 70.3 kg — the scale reads %s" % S.fmt(St.body_kg(heavy), "lb")[0], absf(St.body_kg(heavy) - 70.3) < 1e-3 and S.fmt(St.body_kg(heavy), "lb")[0] == "155.0 lb")
	var bot := _fake("extends Node3D\nvar rig_kind := \"bot\"\nvar own_body = null")
	root.add_child(bot); bot.own_body = phys
	t("S14 …only for YOU: a bot keeps its own mass", absf(St.body_kg(bot) - 100.0) < 1e-3)
	SM.set_value("profile", "weight_kg", prev if prev != null else 0.0)
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
