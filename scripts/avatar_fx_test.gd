extends Node
## TESTS for the Bee warrior avatar + avatar secondary motion (10-24). Run through Net's self test:
##   --nettest=bee        offline: listed + owner, loads + humanoid bones, claws symmetric (mesh data), first-person
##                        routing, springs settle, a grab pulls + springs back (+ the real bone follows the sim), out of
##                        reach stays attached, flutter on air, desktop E grabs, my own body flutters when I jump
##   --nettest=beewear    online, wearing the bee: my OWN antenna gets pulled by Grab + springs back, I never move, I jump
##   --nettest=beegrab    online: sees Bee as the bee, E grabs his antenna, it follows my hand, springs back, sees him flutter
## Prints "[beetest] PASS|FAIL <name>" lines (harness bee.py / mp/beemp.py collect them).
var net
var T := {}
var info := []

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60          # nettests run uncapped (frames of ~2 ms): the scripted moves below assume real 60 Hz frames
	if which == "bee": await _offline()
	elif which == "beewear": await _wear()
	elif which == "beegrab": await _grab()
	for line in info: print("[beetest] info ", line)
	for k in T: print("[beetest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

## the bone's REAL pose this frame (modifier results only exist during the skeleton update — read it there)
func _bone_world(body, bone_name: String) -> Transform3D:
	var sk: Skeleton3D = body.skel
	var out := [Transform3D()]
	var b := sk.find_bone(bone_name)
	var cb := func() -> void: out[0] = sk.global_transform * sk.get_bone_global_pose(b)
	sk.skeleton_updated.connect(cb, CONNECT_ONE_SHOT)
	await get_tree().process_frame
	await get_tree().process_frame
	return out[0]

func _drive(body, head: Transform3D, dt: float) -> void:
	var B := Basis(Vector3.UP, atan2(-(-head.basis.z).x, -(-head.basis.z).z))
	var l := Transform3D(B, head.origin + B * Vector3(-0.25, -0.75, -0.05))
	var r := Transform3D(B, head.origin + B * Vector3(0.25, -0.75, -0.05))
	body.drive(head, l, r, head.origin.y - 1.627, dt)

# ------------------------------------------------------------------------------------------------ offline
func _offline() -> void:
	T["B1 bee_warrior is a bundled avatar anyone can pick, marked as Bee's"] = "bee_warrior" in AvatarBodyList.ids() and AvatarBodyList.owner_of("bee_warrior") == "Bee"
	T["B1b the server accepts it as a look"] = net._clean_look("bee_warrior", 1.8, 0)[0] == "bee_warrior"
	var t0 := Time.get_ticks_msec()
	var ra = net._ensure_remote(971, "Bee")
	ra.set_look("bee_warrior", 1.74)
	ra.set_process(false)
	await _wait(0.3)
	var b = ra.body
	var ok: bool = b != null and b.ready_ok
	T["B2 it loads as an avatar body (IK, physique) in < 3 s"] = ok and Time.get_ticks_msec() - t0 < 3000
	if not ok: return
	var sk: Skeleton3D = b.skel
	var need := ["Hips", "Spine", "Chest", "Neck", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightHand", "LeftUpperLeg", "LeftFoot", "RightFoot"]
	var missing := need.filter(func(n): return sk.find_bone(n) < 0)
	T["B2b Godot humanoid bone names"] = missing.is_empty()
	info.append("bones %d, physique %s" % [sk.get_bone_count(), b.physique.describe() if b.physique.has_method("describe") else str(b.physique.total_mass)])
	var sp = b.springs
	T["B2c springs found: 2 antennae + tail chains, 2 wings"] = sp != null and sp.chains.size() == 3 and sp.wings.size() == 2
	T["B2d physique ignores the floppy bits (60–140 kg, no antenna/tail/wing capsules)"] = b.physique.total_mass > 60 and b.physique.total_mass < 140 \
		and not b.physique._bone_seg.has(sk.find_bone("Tail2")) and not b.physique._bone_seg.has(sk.find_bone("WingL")) and not b.physique._bone_seg.has(sk.find_bone("AntennaL2"))
	# ---- claws symmetric (from the mesh data itself)
	var sym := _claw_symmetry(b)
	info.append("hands: left %d / right %d verts; CLAW verts (> 6 cm past the wrist) exact(<1 mm) %.1f%% of %d; whole hand worst %.4f m (wrist seam); bounds Δ %.4f m" % [sym[0], sym[1], sym[2] * 100.0, sym[5], sym[3], sym[4]])
	T["B3 LEFT claw = exact mirror of the RIGHT (claw verts 100% within 1 mm; wrist seam ≤ 2 cm; bounds within 1 cm)"] = sym[0] > 300 and abs(sym[0] - sym[1]) <= 12 and sym[5] > 200 and sym[2] >= 0.999 and sym[3] <= 0.02 and sym[4] <= 0.01
	var ms := _mouth_symmetry(b)
	info.append("mouth: %d mirror pairs (< 1 mm) beside/under the beak, %.1f%% share the intact left mandible's paint (UVs)" % [ms[0], ms[1] * 100.0])
	T["B3b the clipped-looking RIGHT mandible now wears the LEFT one's geometry + paint (≥ 300 pairs, ≥ 90% same UVs)"] = ms[0] >= 300 and ms[1] >= 0.9
	# ---- first person: my own bee — body visible to my eyes (8) + mirror (2); the head only in mirrors
	var me := Node3D.new(); me.set_script(load("res://scripts/avatar_body.gd")); me.top_level = true; me.is_self = true
	add_child(me)
	var mok: bool = me.setup("bee_warrior", 1.74)
	var lay := {}
	for mi in me.model.find_children("*", "MeshInstance3D", true, false): lay[str(mi.name)] = mi.layers
	info.append("own-body layers %s" % [lay])
	# (regfix-1105) since avatarfix-1104 my EYES get "BeeBody (Headless)" (the body minus the triangles skinned to neck/head — no
	# fur collar / inside of the head when looking down) and the whole BeeBody is mirror-only (2); before, BeeBody was 8|2
	var eyes_body: bool = (lay.get("BeeBody (Headless)", 0) & 8 != 0 and lay.get("BeeBody", 0) == 2) or (lay.get("BeeBody", 0) & 8 != 0 and lay.get("BeeBody", 0) & 2 != 0)
	T["B4 wearing it: I see my bee body (layer 8), my head + antennae only in mirrors (2)"] = mok and eyes_body and lay.get("BeeBody", 0) & 2 != 0 and lay.get("BeeHead", 0) == 2
	me.queue_free()
	# ---- springs: still → settled; a jerk → they bob; then settle again
	var H := Transform3D(Basis(), Vector3(3.0, 1.627, 5.0))
	for i in 90:
		_drive(b, H, 1.0 / 60.0); await get_tree().process_frame
	var ai: int = sp.chain_index("antenna_l"); var ti: int = sp.chain_index("tail")
	var rest_def: float = max(sp.deflection(ai), sp.deflection(ti))
	var peak := 0.0; var peak_t := 0.0
	var H2 := H.translated(Vector3(0.3, 0, 0))
	for i in 165:
		var f: float = clamp(i / 15.0, 0.0, 1.0); f = f * f * (3.0 - 2.0 * f)   # a quick 0.3 m side-step (0.25 s, peak 1.8 m/s)
		_drive(b, Transform3D(Basis(), H.origin.lerp(H2.origin, f)), 1.0 / 60.0); await get_tree().process_frame
		peak = max(peak, sp.deflection(ai)); peak_t = max(peak_t, sp.deflection(ti))
	var end_def: float = max(sp.deflection(ai), sp.deflection(ti))
	info.append("springs: at rest %.4f m; after a quick 0.3 m side-step antenna peak %.3f m, tail peak %.3f m; 2.5 s later %.4f m" % [rest_def, peak, peak_t, end_def])
	T["B5 antenna + tail settle when still (< 3 mm)"] = rest_def < 0.003
	T["B5b a quick side-step makes them bob (antenna + tail > 1.5 cm, but no wild flailing: < 15 cm)"] = peak > 0.015 and peak_t > 0.015 and peak < 0.15 and peak_t < 0.15
	T["B5c and they settle again within 2.5 s (< 3 mm)"] = end_def < 0.003
	# ---- the real bones follow the simulation
	var tipw: Transform3D = await _bone_world(b, "AntennaLEnd")
	var simtip: Vector3 = sp.joints(ai).back()
	T["B5d the drawn antenna tip IS the simulated tip (< 5 mm)"] = tipw.origin.distance_to(simtip) < 0.005
	# ---- grab: another player's hand pulls the antenna, it springs back on release
	var g = net._ensure_remote(972, "Grabber"); g.set_process(false); g.set_physics_process(false)
	var tip0: Vector3 = sp.joints(ai).back()
	var root_t: Vector3 = sp.targets(ai)[0]
	g._hands[1].global_position = tip0
	var body_pos: Vector3 = b.global_position; var cap_pos: Vector3 = ra._body.global_position
	net._apply_tug(972, 971, ai, 1, true)
	var hand_to: Vector3 = tip0 + Vector3(0.0, 0.10, -0.08)
	for i in 50:
		g._hands[1].global_position = tip0.lerp(hand_to, clamp(i / 18.0, 0.0, 1.0))
		_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
	var j: Array = sp.joints(ai)
	var gj: int = sp.chains[ai]["grab_j"]
	var held_err: float = (j[gj] as Vector3).distance_to(hand_to) if gj > 0 else 9.0
	var root_err: float = (j[0] as Vector3).distance_to(sp.targets(ai)[0])
	var pulled: float = sp.deflection(ai)
	var tipg: Transform3D = await _bone_world(b, "AntennaLEnd")
	info.append("grab: held joint %d %.4f m from the hand; root %.5f m off the head; tip pulled %.3f m; bone tip vs sim %.4f m" % [gj, held_err, root_err, pulled, tipg.origin.distance_to(j.back())])
	T["B6 a grabbed antenna follows the hand (held point < 1.5 cm from it)"] = held_err < 0.015 and pulled > 0.08
	T["B6b it stays attached to the head (root < 1 mm) and the drawn bone follows (< 5 mm)"] = root_err < 0.001 and tipg.origin.distance_to(j.back()) < 0.005
	T["B6c the grab never moves the wearer (body + capsule unchanged)"] = b.global_position.distance_to(body_pos) < 0.001 and ra._body.global_position.distance_to(cap_pos) < 0.001
	# out of reach: chain points at the hand, still attached
	var far: Vector3 = sp.targets(ai)[0] + Vector3(1.0, 0.3, 0.0)
	g._hands[1].global_position = far
	for i in 40:
		_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
	j = sp.joints(ai)
	var ang := rad_to_deg(((j.back() as Vector3) - j[0]).angle_to(far - j[0]))
	var len_ok := true
	var gsc: float = sk.global_transform.basis.get_scale().x            # the avatar is scaled to the player's height
	for k in range(1, j.size()): len_ok = len_ok and abs(((j[k] as Vector3) - j[k - 1]).length() - sp.chains[ai]["len"][k - 1] * gsc) < 0.001
	info.append("out of reach: chain points %.1f° off the hand, segment lengths kept %s" % [ang, len_ok])
	T["B7 pulled out of reach it points at the hand (< 10°), never stretches"] = ang < 10.0 and len_ok and (j[0] as Vector3).distance_to(sp.targets(ai)[0]) < 0.001
	net._apply_tug(972, 971, ai, 1, false)
	var back_t := -1.0
	for i in 120:
		_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
		if back_t < 0 and sp.deflection(ai) < 0.005: back_t = i / 60.0
	info.append("released: back within 5 mm after %.2f s, %.4f m at 2 s" % [back_t, sp.deflection(ai)])
	T["B8 let go, it springs back (< 5 mm within 1.5 s)"] = back_t >= 0.0 and back_t < 1.5
	# tail grab too
	var tt: Vector3 = sp.joints(ti).back()
	g._hands[1].global_position = tt
	net._apply_tug(972, 971, ti, 1, true)
	for i in 40:
		g._hands[1].global_position = tt + Vector3(0.12, 0.05, 0.0) * clamp(i / 15.0, 0.0, 1.0)
		_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
	var tj: Array = sp.joints(ti)
	var terr: float = (tj[sp.chains[ti]["grab_j"]] as Vector3).distance_to(tt + Vector3(0.12, 0.05, 0.0))
	net._apply_tug(972, 971, ti, 1, false)
	T["B8b the tail is grabbable too (< 1.5 cm)"] = terr < 0.015
	# ---- wings flutter in the air
	var wl := sk.find_bone("WingL")
	b.set_air(true)
	var maxang := 0.0; var signs := 0; var prev := 0.0
	for i in 40:
		_drive(b, H2, 1.0 / 60.0)
		var wx: Transform3D = await _bone_world(b, "WingL")
		var par: Transform3D = sk.global_transform * sk.get_bone_global_pose(sk.get_bone_parent(wl)) * sk.get_bone_rest(wl)
		maxang = max(maxang, rad_to_deg(wx.basis.orthonormalized().get_rotation_quaternion().angle_to(par.basis.orthonormalized().get_rotation_quaternion())))
		if sign(sp.flap_angle) != sign(prev) and prev != 0.0: signs += 1
		prev = sp.flap_angle
	b.set_air(false)
	for i in 45:
		_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
	var wx2: Transform3D = await _bone_world(b, "WingL")
	var par2: Transform3D = sk.global_transform * sk.get_bone_global_pose(sk.get_bone_parent(wl)) * sk.get_bone_rest(wl)
	var rest_ang := rad_to_deg(wx2.basis.orthonormalized().get_rotation_quaternion().angle_to(par2.basis.orthonormalized().get_rotation_quaternion()))
	info.append("flutter: wing up to %.1f° off rest, %d beat reversals; landed → %.2f°" % [maxang, signs, rest_ang])
	T["B9 airborne ⇒ the wings lift and beat (> 25°, several beats)"] = maxang > 25.0 and signs >= 4
	T["B9b landed ⇒ they fold back (< 2°)"] = rest_ang < 2.0
	# ---- the avatar room shows it with Bee's name
	var room = net.world.get_node_or_null("AvatarRoom") if net.world else null
	T["B10 the avatar room has a WEAR button for it"] = room != null and room._buttons.has("bee_warrior")
	# ---- Bee's first visit puts his bee on (once)
	var keep_av = Settings.get_value("profile", "avatar"); var keep_off = Settings.get_value("profile", "owned_offered")
	Settings.override("profile", "avatar", "kyle"); Settings.override("profile", "owned_offered", false)
	AvatarBodyList.wear_owned("bee")
	var got = Settings.get_value("profile", "avatar")
	Settings.override("profile", "avatar", "kyle"); AvatarBodyList.wear_owned("bee")
	var again = Settings.get_value("profile", "avatar")
	Settings.override("profile", "owned_offered", false); AvatarBodyList.wear_owned("zeke")
	var other = Settings.get_value("profile", "avatar")
	Settings.set_value("profile", "avatar", keep_av); Settings.set_value("profile", "owned_offered", keep_off)
	T["B11 Bee's first visit wears his bee; only once; nobody else's"] = got == "bee_warrior" and again == "kyle" and other == "kyle"
	# ---- desktop E grab (the real path): look at the right antenna's tip from 0.7 m and press E
	var pl = net.world.player
	if pl and pl.has_method("_tug_looked_at"):
		var ri: int = sp.chain_index("antenna_r")
		for i in 30:
			_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
		var tip: Vector3 = sp.joints(ri).back()
		var bee_fwd: Vector3 = -(b.global_transform.basis.z); bee_fwd.y = 0; bee_fwd = bee_fwd.normalized()
		var cam_want: Vector3 = tip + bee_fwd * 0.7
		pl.global_position += cam_want - pl._cam.global_position
		var d: Vector3 = tip - cam_want
		pl._yaw = atan2(-d.x, -d.z); pl._pitch = atan2(d.y, Vector2(d.x, d.z).length()); pl._apply_look()
		await get_tree().process_frame
		pl.global_position += cam_want - pl._cam.global_position
		var got_it: bool = pl._tug_looked_at()
		var key_ok: bool = net.my_tug(1) != null and net.my_tug(1)[1] == 971 and net.my_tug(1)[2] == ri
		for i in 20:
			_drive(b, H2, 1.0 / 60.0); await get_tree().process_frame
		var hand: Vector3 = pl.get_pose()["right"].origin
		var hold_err: float = (sp.joints(ri)[sp.chains[ri]["grab_j"]] as Vector3).distance_to(hand) if sp.chains[ri]["grab_j"] > 0 else 9.0
		pl._tug_release()
		info.append("desktop E: grabbed %s, my hand %.4f m from the held point" % [got_it, hold_err])
		T["B12 desktop: E on an antenna holds it with my right hand; E again lets go"] = got_it and key_ok and hold_err < 0.02 and net.my_tug(1) == null
		# ---- my own bee flutters when I jump
		Settings.override("profile", "avatar", "bee_warrior")
		await _wait(0.5)
		var ob = pl.own_body
		var flew := false
		await _wait(0.6)
		pl._jump_queued = 0.15
		for i in 60:
			await get_tree().process_frame
			if ob and ob.springs and ob.springs.open > 0.5: flew = true
		await _wait(1.2)
		var folded: bool = ob != null and ob.springs != null and ob.springs.open < 0.05 and not ob.airborne
		info.append("my own jump: wings opened %s, folded after landing %s" % [flew, folded])
		T["B13 when I jump in the bee, my own wings flutter and fold on landing"] = flew and folded
		Settings.override("profile", "avatar", keep_av)

## mesh-level check: vertices skinned mostly to LeftHand vs RightHand, mirrored in x. Returns
## [n_left, n_right, share of CLAW verts (> 6 cm past the wrist) with a mirrored right vert < 1 mm away, worst distance
##  over the whole hand (the wrist seam), bounds difference, number of claw verts]
func _claw_symmetry(b) -> Array:
	var L := []; var R := []
	for mi in b.model.find_children("*", "MeshInstance3D", true, false):
		var skin: Skin = mi.skin
		if skin == null or mi.mesh == null: continue
		for si in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(si)
			var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var Bo = a[Mesh.ARRAY_BONES]; var W = a[Mesh.ARRAY_WEIGHTS]
			if Bo == null or W == null: continue
			var per: int = Bo.size() / V.size()
			for i in V.size():
				var bi := 0; var bw := -1.0
				for k in per:
					if W[i * per + k] > bw: bw = W[i * per + k]; bi = Bo[i * per + k]
				var nm := skin.get_bind_name(bi)
				if nm == "": nm = b.skel.get_bone_name(skin.get_bind_bone(bi))
				if nm == "LeftHand": L.append(V[i])
				elif nm == "RightHand": R.append(V[i] * Vector3(-1, 1, 1))
	if L.is_empty() or R.is_empty(): return [L.size(), R.size(), 0.0, 9.0, 9.0]
	var grid := {}
	for p in R: grid.get_or_add(Vector3i((p / 0.01).floor()), []).append(p)
	var exact := 0; var worst := 0.0; var nclaw := 0
	var wrist: Vector3 = b.skel.get_bone_global_rest(b.skel.find_bone("LeftHand")).origin
	for p in L:
		var c := Vector3i((p / 0.01).floor()); var best := 9.0
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for q in grid.get(c + Vector3i(dx, dy, dz), []): best = min(best, p.distance_to(q))
		if best > 0.03:          # nothing in the 3-cell neighbourhood: search all (rare)
			for q in R: best = min(best, p.distance_to(q))
		if p.distance_to(wrist) > 0.06:
			nclaw += 1
			if best < 0.001: exact += 1
		worst = max(worst, best)
	var la := AABB(L[0], Vector3.ZERO); var ra := AABB(R[0], Vector3.ZERO)
	for p in L: la = la.expand(p)
	for p in R: ra = ra.expand(p)
	var bd: float = max((la.position - ra.position).abs().length(), (la.end - ra.end).abs().length())
	return [L.size(), R.size(), float(exact) / max(nclaw, 1), worst, bd, nclaw]

## the mouth (Zeke 10-24): verts beside/under the beak (Head/UpperChest/Chest), left (+x) vs the mirrored right; a pair
## within 1 mm "shares the paint" when both carry the same UV. Returns [pairs, share with the same UV].
func _mouth_symmetry(b) -> Array:
	var L := []; var R := []
	for mi in b.model.find_children("*", "MeshInstance3D", true, false):
		var skin: Skin = mi.skin
		if skin == null or mi.mesh == null: continue
		for si in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(si)
			var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var UVs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
			var Bo = a[Mesh.ARRAY_BONES]; var W = a[Mesh.ARRAY_WEIGHTS]
			if Bo == null or W == null: continue
			var per: int = Bo.size() / V.size()
			for i in V.size():
				var p: Vector3 = V[i]
				if abs(p.x) < 0.012 or abs(p.x) > 0.08 or p.y < 1.44 or p.y > 1.545 or p.z < 0.30 or p.z > 0.41: continue
				var bi := 0; var bw := -1.0
				for k in per:
					if W[i * per + k] > bw: bw = W[i * per + k]; bi = Bo[i * per + k]
				var nm := skin.get_bind_name(bi)
				if nm == "": nm = b.skel.get_bone_name(skin.get_bind_bone(bi))
				if not nm in ["Head", "UpperChest", "Chest"]: continue
				if p.x > 0: L.append([p, UVs[i]])
				else: R.append([p * Vector3(-1, 1, 1), UVs[i]])
	var pairs := 0; var same := 0
	for l in L:                     # (split verts: a point has one vertex per UV-seam corner — any of them may match)
		var near := false; var hit := false
		for r in R:
			if (l[0] as Vector3).distance_to(r[0]) < 0.001:
				near = true
				if (l[1] as Vector2).distance_to(r[1]) < 1e-4: hit = true; break
		if near: pairs += 1
		if hit: same += 1
	return [pairs, float(same) / max(pairs, 1)]

# ------------------------------------------------------------------------------------------------ online
func _find(name_: String):
	for id in net._remotes:
		if str(net._remotes[id].display_name) == name_: return id
	return -1

## I wear the bee. Grab pulls my antenna (I should see it on MY body), I must not move, then I jump.
func _wear() -> void:
	var pl = net.world.player
	var gid := -1
	for i in 300:
		gid = _find("Grab")
		if gid >= 0: break
		await _wait(0.1)
	var ob = pl.own_body
	T["W1 my own body is the bee (springs on)"] = ob != null and ob.ready_ok and ob.avatar_id == "bee_warrior" and ob.springs != null
	if not T["W1 my own body is the bee (springs on)"] or gid < 0: return
	var sp = ob.springs
	var p0: Vector3 = pl.global_position
	var max_def := 0.0; var drift := 0.0; var pulled_seen := false; var flew := false
	var t0 := Time.get_ticks_msec() / 1000.0
	var jumped := false; var def_after := 9.0; var max_air_open := 0.0
	var max_def_t := 0.0; var max_def_where := ""
	# (rest7a2-1117, beemp W3/G4 intermittent on 7A) "sprang back" + the jump are timed from the RELEASE I see, not my clock: Grab's
	# release landed 2.5-6.1 s into this loop (measured, 7A and 7fb1526 alike; it waits for my avatar, walks round, retries E), so a
	# late one was sampled at a fixed 8 s still settling (W3) and my fixed 9 s jump flapped the antenna inside Grab's 1.6 s G4 check.
	# Never pulled ⇒ the old 8 s / 9 s marks (W2 fails anyway).
	var rel_t := -1.0; var t_end := 14.0
	while Time.get_ticks_msec() / 1000.0 - t0 < t_end:
		await get_tree().process_frame
		var t := Time.get_ticks_msec() / 1000.0 - t0
		var dnow := 0.0
		for ci in sp.chains.size(): dnow = max(dnow, sp.deflection(ci))
		if dnow > max_def: max_def = dnow; max_def_t = t; max_def_where = "%s pos %s" % ["PULLED" if not net.pulls_for(net.self_id()).is_empty() else "free", pl.global_position]
		var pulled_now: bool = not net.pulls_for(net.self_id()).is_empty()
		if pulled_now and not pulled_seen: p0 = pl.global_position          # drift is measured WHILE I'm held
		if pulled_now: pulled_seen = true; drift = max(drift, Vector2(pl.global_position.x - p0.x, pl.global_position.z - p0.z).length()); rel_t = -1.0
		elif pulled_seen and rel_t < 0.0: rel_t = t; t_end = maxf(t_end, t + 9.0)
		var t_settle := (rel_t + 1.5) if rel_t >= 0.0 else (8.0 if not pulled_seen else INF)
		if t > t_settle and t < t_settle + 0.5 and def_after > 8.0:
			def_after = 0.0
			for ci in sp.chains.size(): def_after = max(def_after, sp.deflection(ci))
		var t_jump := (rel_t + 3.0) if rel_t >= 0.0 else (9.0 if not pulled_seen else INF)
		if t > t_jump and not jumped: jumped = true; pl._jump_queued = 0.15
		if jumped: max_air_open = max(max_air_open, sp.open)
	info.append("wearer: saw myself pulled %s, max deflection %.3f m (at %.1f s, %s), released at %.1f s, 1.5 s after it %.4f m, drift while held %.4f m, wings opened to %.2f" % [pulled_seen, max_def, max_def_t, max_def_where, rel_t, def_after, drift, max_air_open])
	T["W2 Grab's pull shows on MY OWN antenna (> 6 cm)"] = pulled_seen and max_def > 0.06
	T["W3 after the release it sprang back (< 1 cm)"] = def_after < 0.01
	T["W4 the grab never moved me (< 2 cm while held)"] = pulled_seen and drift < 0.02
	T["W5 I jumped: my wings opened"] = max_air_open > 0.5

## I grab Bee's antenna from in front of him with E, sweep it about, let go, then watch him jump.
func _grab() -> void:
	var pl = net.world.player
	var bid := -1
	for i in 300:
		bid = _find("Bee")
		if bid >= 0 and net._remotes[bid].body != null and net._remotes[bid].body.ready_ok: break
		await _wait(0.1)
	var ra = net._remotes.get(bid)
	T["G1 I see Bee as the bee warrior"] = ra != null and ra.body != null and ra.body.avatar_id == "bee_warrior" and ra.body.springs != null
	if not T["G1 I see Bee as the bee warrior"]: return
	await _wait(1.0)
	var sp = ra.body.springs
	var ai: int = sp.chain_index("antenna_l")
	var bee_fwd: Vector3 = -(ra.body.global_transform.basis.z); bee_fwd.y = 0; bee_fwd = bee_fwd.normalized()
	# walk round to his FRONT without passing through him (a solid player swept through him shoves him), then step in
	for dist in [2.5, 0.75]:
		var tipn: Vector3 = sp.joints(ai).back()
		var cw: Vector3 = tipn + bee_fwd * dist
		pl.global_position += Vector3(cw.x, 0, cw.z) - Vector3(pl._cam.global_position.x, 0, pl._cam.global_position.z)
		await _wait(0.8)
	var got := false
	for attempt in 5:                                         # aim at where his antenna tip is NOW, press E
		var tip: Vector3 = sp.joints(ai).back()
		var d2: Vector3 = tip - pl._cam.global_position
		pl._yaw = atan2(-d2.x, -d2.z); pl._pitch = atan2(d2.y, Vector2(d2.x, d2.z).length()); pl._apply_look()
		await get_tree().process_frame
		got = pl._tug_looked_at()
		await _wait(0.5)
		if got and net.my_tug(1) != null: break
		info.append("grabber: attempt %d got %s (tip %.2f m away)" % [attempt, got, d2.length()])
	T["G2 E on Bee's antenna: the server confirms I hold it"] = got and net.my_tug(1) != null and net.my_tug(1)[1] == bid
	# sweep the hand: turn 14° over 1 s
	var yaw0: float = pl._yaw; var worst := 0.0; var defl := 0.0
	for i in 60:
		pl._yaw = yaw0 + deg_to_rad(14.0) * (i / 60.0); pl._apply_look()
		await get_tree().process_frame
	await _wait(0.4)
	var gj: int = sp.chains[ai]["grab_j"]
	var hand: Vector3 = pl.get_pose()["right"].origin
	worst = (sp.joints(ai)[gj] as Vector3).distance_to(hand) if gj > 0 else 9.0
	defl = sp.deflection(ai)
	info.append("grabber: held point %.4f m from my hand, antenna pulled %.3f m" % [worst, defl])
	T["G3 Bee's antenna follows my hand (held point < 3 cm from it, pulled > 6 cm)"] = worst < 0.03 and defl > 0.06
	pl._tug_release()
	await _wait(1.6)
	info.append("grabber: after release %.4f m, my tug %s" % [sp.deflection(ai), net.my_tug(1)])
	T["G4 let go: it springs back for me too (< 1 cm) and the server dropped the grab"] = sp.deflection(ai) < 0.01 and net.my_tug(1) == null
	# Bee jumps ~3 s after he sees my release (rest7a2-1117: was a fixed 9 s on his clock): watch his wings
	var t0 := Time.get_ticks_msec() / 1000.0; var mx := 0.0
	while Time.get_ticks_msec() / 1000.0 - t0 < 9.0:
		await get_tree().process_frame
		if not is_instance_valid(sp): break          # Bee finished his run and left
		mx = max(mx, sp.open)
	info.append("grabber: Bee's wings opened to %.2f" % mx)
	T["G5 Bee jumped: I saw his wings flutter (synced)"] = mx > 0.5
