extends SceneTree
## AVATAR PARITY (Zeke 10-29: "the avatar I see myself as and the one others see must be the EXACT same thing").
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/avatar_parity_unit.gd
## MY body = an AvatarBody built the way rig_xr builds it (is_self, arm_scale from my T-pose calibration) and driven the way
## rig_xr drives it (headset, palms, floor = my rig origin). THEIR copy of me = a RemoteAvatar fed through the real network
## path: Net._clean_look → Net.apply_look (what the server relays) and PosePack.pack → unpack → push_pose (every pose).
## Then every bone of the two skeletons is compared in WORLD space (read inside skeleton_updated — the IK only exists there).
## Before 10-30: (1) arm_scale never left my PC (looks were [avatar, height]) — others saw default-length arms;
## (2) their copy ray-cast its own floor down from my head: leaning over a table it stood me ON the table, swinging 2 m up
## it stood me on the ground below.
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

var Net_: Node
var PP

func _bones_world(sk: Skeleton3D) -> Array:
	var out := [[]]
	var cb := func() -> void:
		var a := []
		for b in sk.get_bone_count(): a.append(sk.global_transform * sk.get_bone_global_pose(b))
		out[0] = a
	sk.skeleton_updated.connect(cb, CONNECT_ONE_SHOT)
	await process_frame
	await process_frame
	return out[0]

## worst bone-origin distance (m) and worst bone-rotation difference (deg) between two skeletons' world poses
## (springs: the Bee's antennae/tail/wings are SECONDARY MOTION simulated on each PC from the motion it saw — compared on
##  their own, looser line: same rest + same settled pose, not the same ringing)
func _diff(a: Array, b: Array, only := [], skip := []) -> Array:
	if a.size() != b.size() or a.is_empty(): return [INF, INF, -1]
	var dp := 0.0; var da := 0.0; var worst := -1
	for i in a.size():
		if i in skip or (not only.is_empty() and not i in only): continue
		var x: Transform3D = a[i]; var y: Transform3D = b[i]
		var d := x.origin.distance_to(y.origin)
		if d > dp: dp = d; worst = i
		da = maxf(da, rad_to_deg(x.basis.orthonormalized().get_rotation_quaternion().angle_to(y.basis.orthonormalized().get_rotation_quaternion())))
	return [dp, da, worst]

## one scenario: my rig at floor `floor_y`, head `eye_h` above it; `table` = a solid slab under my head (leaning over it)
func _scenario(avatar: String, h: float, arm: float, floor_y: float, eye_h: float, table: bool, send_floor := true) -> Array:
	var slab: StaticBody3D = null
	if table:
		slab = StaticBody3D.new(); var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(1.2, 0.05, 0.8)
		cs.shape = bx; slab.add_child(cs); slab.collision_layer = Layers.WORLD
		root.add_child(slab); slab.global_position = Vector3(0, floor_y + 0.75, -0.25)
	var me := Node3D.new(); me.set_script(load("res://scripts/avatar_body.gd")); me.top_level = true; me.is_self = true
	root.add_child(me)
	me.arm_scale = arm                                            # rig_xr._rebuild_own_body order: arm_scale, then setup
	var ok_me: bool = me.setup(avatar, h)
	var ra := Node3D.new(); ra.set_script(load("res://scripts/remote_avatar.gd")); ra.peer_id = 4242; ra.display_name = "Zeke"
	root.add_child(ra)
	Net_.apply_look(ra, Net_._clean_look(avatar, h, 0, arm))      # exactly what the server stores + relays
	await process_frame
	# a leaning-forward pose: head over the table, hands on it
	var B := Basis(Vector3.UP, 0.4) * Basis(Vector3.RIGHT, -0.35)
	var head := Transform3D(B, Vector3(0.05, floor_y + eye_h, 0.0))
	var Y := Basis(Vector3.UP, 0.4)
	var l := Transform3D(Y * Basis(Vector3.FORWARD, 1.2), head.origin + Y * Vector3(-0.22, -0.55, -0.32))
	var r := Transform3D(Y * Basis(Vector3.FORWARD, -1.2), head.origin + Y * Vector3(0.24, -0.5, -0.3))
	var tt := 10.0
	for i in 180:                                                  # 3 s: my side drives every frame, theirs gets 30 Hz packets
		me.drive(head, l, r, floor_y, 1.0 / 60.0)
		if i % 2 == 0:
			var pk: PackedByteArray = PP.pack(head, l, r, tt, Vector4(0.15, 0.15, 0.15, 0.15), {}, [0, 0], (head.origin.y - floor_y) if send_floor else -1.0)
			var u: Array = PP.unpack(pk)
			ra.push_pose(u[4], u[1], u[2], u[3], u[5], u[6], u[7], u[8] if u.size() > 8 else -1.0)
			tt += 1.0 / 30.0
		await process_frame
	var body = ra.body
	var res := [ok_me, body]
	if body and body.ready_ok and me.ready_ok:
		me.drive(head, l, r, floor_y, 1.0 / 60.0)
		var mine: Array = await _bones_world(me.skel)
		me.drive(head, l, r, floor_y, 1.0 / 60.0)
		var theirs: Array = await _bones_world(body.skel)
		var spr := []
		for i in me.skel.get_bone_count():
			var nm: String = me.skel.get_bone_name(i)
			if nm.begins_with("Antenna") or nm.begins_with("Tail") or nm.begins_with("Wing"): spr.append(i)
		res.append(_diff(mine, theirs, [], spr))
		res.append(_diff(mine, theirs, spr) if not spr.is_empty() else [0.0, 0.0, -1])
		res.append({"id": [me.avatar_id, body.avatar_id], "scale": [me._scale, body._scale], "arm": [me.arm_scale, body.arm_scale],
			"height": [me.user_height, body.user_height], "eye": [me._eye_vec, body._eye_vec],
			"root_y": [me.global_position.y, body.global_position.y], "rests": _rests_equal(me.skel, body.skel)})
		res.append(spr.size())
	ra.queue_free(); me.queue_free()
	if slab: slab.queue_free()
	await process_frame
	return res

func _rests_equal(a: Skeleton3D, b: Skeleton3D) -> bool:
	if a.get_bone_count() != b.get_bone_count(): return false
	for i in a.get_bone_count():
		if not a.get_bone_rest(i).is_equal_approx(b.get_bone_rest(i)): return false
	return true

func _init() -> void:
	await process_frame
	Net_ = root.get_node("/root/Net")
	var ground := StaticBody3D.new(); var gcs := CollisionShape3D.new(); var gb := BoxShape3D.new(); gb.size = Vector3(20, 0.2, 20)
	gcs.shape = gb; ground.add_child(gcs); ground.collision_layer = Layers.WORLD; root.add_child(ground); ground.global_position = Vector3(0, -0.1, 0)
	PP = load("res://scripts/posepack.gd")
	# P1: the look carries everything my body is built from
	var lk: Array = Net_._clean_look("kyle", 1.80, 0, 1.08)
	t("P1 a look carries avatar + height + MY arm calibration (arm_scale)", lk.size() == 3 and lk[0] == "kyle" and is_equal_approx(lk[1], 1.80) and is_equal_approx(lk[2], 1.08), str(lk))
	t("P1b …clamped like the calibration itself (0.85–1.15), junk → 1", is_equal_approx(Net_._clean_look("kyle", 1.8, 0, 9.0)[2], 1.15) and is_equal_approx(Net_._clean_look("kyle", 1.8, 0, NAN)[2], 1.0))
	# P2: the floor rides the pose packet (and old packets without it still parse)
	var hx := Transform3D(Basis(), Vector3(1, 2.9, 3))
	var u: Array = PP.unpack(PP.pack(hx, hx, hx, 1.0, Vector4.ZERO, {}, [0, 0], 1.234))
	var u_old: Array = PP.unpack(PP.pack(hx, hx, hx, 1.0, Vector4.ZERO, {"waist": Transform3D(Basis(), Vector3(1, 2, 3))}, [2, 3]))
	var u_both: Array = PP.unpack(PP.pack(hx, hx, hx, 1.0, Vector4.ZERO, {"waist": Transform3D(Basis(), Vector3(1, 2, 3)), "l_foot": Vector3(1, 1.1, 3)}, [2, 3], 0.5))
	t("P2 the pose packet carries my head's height above MY floor (mm)", u[0] and absf(float(u[8]) - 1.234) < 0.001, str(u.slice(7)))
	t("P2b …alongside gestures + full-body trackers, and a packet without it reads floor = −1 (ray fallback)",
		u_both[0] and absf(float(u_both[8]) - 0.5) < 0.001 and u_both[7] == [2, 3] and u_both[6].has("l_foot") and u_old[0] and float(u_old[8]) < 0.0 and u_old[7] == [2, 3])
	# P3–P5: the whole body, bone by bone
	for sc in [["kyle", 1.74, 1.0, 0.0, 1.62, false, "standing, no calibration"],
			["anna", 1.62, 1.12, 0.0, 1.50, false, "calibrated LONG arms"],
			["bee_warrior", 1.80, 0.9, 0.0, 1.66, false, "the Bee, calibrated SHORT arms"]]:
		var r: Array = await _scenario(sc[0], sc[1], sc[2], sc[3], sc[4], sc[5])
		if r.size() < 6: t("P3 %s: both bodies built" % sc[0], false); continue
		var d: Array = r[2]; var ds: Array = r[3]; var info: Dictionary = r[4]
		var ok: bool = d[0] < 0.002 and d[1] < 1.0 and info.rests and is_equal_approx(info.scale[0], info.scale[1]) and is_equal_approx(info.arm[0], info.arm[1])
		t("P3 %s (%s): same model, scale, arm length, bone rests; every bone within 2 mm / 1°" % [sc[0], sc[6]], ok,
			"worst bone %.4f m / %.2f° (#%d) · scale %s · arm %s · rests %s" % [d[0], d[1], d[2], info.scale, info.arm, info.rests])
		if int(r[5]) > 0:
			t("P3s %s: its %d spring bones (antennae/tail/wings) settle to the same pose (≤ 1 cm / 5°)" % [sc[0], r[5]], ds[0] < 0.01 and ds[1] < 5.0, "%.4f m / %.2f°" % [ds[0], ds[1]])
	var r2: Array = await _scenario("kyle", 1.74, 1.0, 0.0, 1.45, true)
	t("P4 leaning over a TABLE: they still see me standing on MY floor, not crouched on the table (every bone ≤ 2 mm)",
		r2.size() > 5 and r2[2][0] < 0.002 and absf(r2[4].root_y[1] - r2[4].root_y[0]) < 0.002, "worst %.4f m · root y mine/theirs %s" % [r2[2][0], r2[4].root_y] if r2.size() > 5 else "no body")
	var r2o: Array = await _scenario("kyle", 1.74, 1.0, 0.0, 1.45, true, false)
	print("info: the same table WITHOUT the floor in the packet (pre-10-30 receivers' ray): worst bone %.3f m, root y %s" % [r2o[2][0], r2o[4].root_y] if r2o.size() > 5 else "info: no body")
	var r3: Array = await _scenario("kyle", 1.74, 1.0, 2.4, 1.62, false)
	t("P5 AIRBORNE 2.4 m up (web swing / jump): they see me where I am, not standing on the ground below",
		r3.size() > 5 and r3[2][0] < 0.002, "worst %.4f m · root y %s" % [r3[2][0], r3[4].root_y] if r3.size() > 5 else "no body")
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
