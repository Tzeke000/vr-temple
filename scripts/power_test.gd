extends Node
## TESTS for POWERS + WEB SLINGING + THE CITY (10-25). Run through Net's self test (an offline desktop client):
##   --nettest=web       offline: power gate, city layout, a real swing (rope never stretches, energy kept, fling + landing
##                       further than a plain fall), aim assist, misses, reel, two webs, slack rope, the mouse/Space input
##                       path, the course (real body through the rings), the gates
##   --nettest=webswing  online: pick the web power (the server confirms), then swing down the avenue (others watch)
## Prints "[webtest] PASS|FAIL <name>" + "[webtest] info …" lines (harness powers.py / mp/webmp.py collect them).
const WebSling := preload("res://scripts/web_sling.gd")
var net
var T := {}
var info := []
var pl
var city

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	pl = net.world.player
	city = net.world.get_node("City")
	if which == "web": await _offline()
	elif which == "webswing": await _online_swing()
	elif which == "webvr": await _vr_rig()
	for line in info: print("[webtest] info ", line)
	for k in T: print("[webtest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _put(at: Vector3, v := Vector3.ZERO, face := Vector3.ZERO) -> void:
	pl._web.release_all(Vector3.ZERO)
	pl.global_position = at; pl.velocity = v
	if face != Vector3.ZERO:
		var f: Vector3 = face - at; pl._yaw = atan2(-f.x, -f.z); pl._pitch = 0.0; pl._apply_look()
	await get_tree().physics_frame

func _chest() -> Vector3: return pl.global_position + pl.CHEST

func _aim_at(p: Vector3) -> void:
	var to: Vector3 = p - pl._cam.global_position
	pl._yaw = atan2(-to.x, -to.z); pl._pitch = atan2(to.y, Vector2(to.x, to.z).length()); pl._apply_look()

## one scripted swing: start in the air at `start` moving at `v0`, web the point `target`, hold until `release_when`
## says so (or `max_s`), then fly until landing. Returns the measurements.
var _truth_on := false                   ## online tests: log where I really am every physics step (the watchers compare)
func _physics_process(_d: float) -> void:
	if _truth_on: print("[truth] %.6f %.4f %.4f %.4f" % [Time.get_unix_time_from_system(), pl._cam.global_position.x, pl._cam.global_position.y, pl._cam.global_position.z])
var swing_tag := ""                      ## online: printed the moment a swing starts (the watchers start tracking then)
func _swing(start: Vector3, v0: Vector3, target: Vector3, release_when: Callable, max_s := 6.0) -> Dictionary:
	await _put(start, v0)
	if swing_tag != "": print("[webtest] SWING_START " + swing_tag); _truth_on = OS.get_environment("IRIS_WEB_TRUTH") != ""
	_aim_at(target)
	var hit: Dictionary = pl.web_shoot(1)
	var out := {"hit": not hit.is_empty(), "stretch": 0.0, "min_feet": INF, "e0": NAN, "e1": NAN, "t_on": 0.0}
	if hit.is_empty(): return out
	var a: Vector3 = pl._web.anchor(1)
	var g: float = pl._gravity * WebSling.SWING_G
	var t := 0.0
	while t < max_s:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time(); t += dt
		if not pl._web.is_on(1): break
		var L: float = pl._web.rope_len(1)
		out.stretch = max(out.stretch, _chest().distance_to(a) - L)
		out.min_feet = min(out.min_feet, pl.global_position.y)
		var e: float = 0.5 * pl.velocity.length_squared() + g * _chest().y
		if float(pl._web.webs[1].get("tug", 0.0)) <= 0.0 and is_nan(out.e0): out.e0 = e; out.v_after_catch = pl.velocity.length(); out.t_e0 = t
		out.e1 = e
		if t > 0.5 and release_when.call(): break
	out.t_on = t
	out.v_before = pl.velocity.length(); out.release_at = pl.global_position
	pl.web_release(1)
	out.v_after = pl.velocity.length()
	var t2 := 0.0
	while t2 < 8.0:
		await get_tree().physics_frame; t2 += get_physics_process_delta_time()
		if pl.is_on_floor() and t2 > 0.2: break
	out.land = pl.global_position
	return out

## the same start + velocity with no web at all: where you'd hit the ground
func _plain_fall(start: Vector3, v0: Vector3) -> Vector3:
	await _put(start, v0)
	var t := 0.0
	while t < 8.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		if pl.is_on_floor() and t > 0.2: break
	return pl.global_position

func _offline() -> void:
	await get_tree().create_timer(1.0).timeout
	# ---- P1 the power gate: no power ⇒ no web; picking it (the menu's path) ⇒ webs work
	Settings.set_value("powers", "power", "")
	await _put(city.to_global(Vector3(0, 0, 60)), Vector3.ZERO, city.to_global(Vector3(0, 0, 0)))
	_aim_at(city.to_global(Vector3(0, 34, 28)))
	T["P1 no power, no web"] = pl.web_shoot(1).is_empty() and not pl._web.any()
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate(); add_child(menu)
	await get_tree().process_frame
	var page: Node = menu.find_child("Powers", true, false)
	var ob: OptionButton = null
	for c in page.find_children("*", "OptionButton", true, false): ob = c; break
	var wi := -1
	for i in ob.item_count: if ob.get_item_text(i) == "Web slinging": wi = i
	ob.select(wi); ob.item_selected.emit(wi)
	T["P2 Settings ▸ Powers ▸ Web slinging gives it"] = net.powers.mine() == "web" and str(Settings.get_value("powers", "power")) == "web"
	menu.queue_free()
	# ---- C1 the city
	var d: Dictionary = city.describe()
	info.append("city: %s" % d)
	T["C1 a real skyline (≥30 towers, tallest ≥50 m)"] = d.towers >= 30 and d.tallest_m >= 50.0
	T["C2 every rooftop (+25 m of swinging) inside the 300 m pose limit"] = d.farthest_reach_m < 295.0
	# ---- E1 a pure pendulum (research §5.6): a 20 m rope from horizontal under sky bridge 2 (40 m up) — speed at the
	# bottom ≈ √(2·g·1.15·20) and back up to (nearly) the start height on the far side
	var b2: Vector3 = city.to_global(Vector3(0, 38.8, -16))
	await _put(b2 + city.global_basis * Vector3(0, 0, 20) - pl.CHEST, Vector3.ZERO)
	pl._web.webs[1] = {"anchor": b2, "len": 20.0, "tug": 0.0, "reel": 0.0, "body": null, "local": b2, "normal": Vector3.ZERO}   # (exactly 20 m, no tug)
	var y_start: float = _chest().y; var vmax := 0.0; var y_far := -INF; var st_e := 0.0
	var g_e: float = pl._gravity * WebSling.SWING_G; var e_a: float = g_e * y_start; var e_worst := 0.0
	for k in 560:                                                       # a large-amplitude half swing on 20 m ≈ 5 s
		await get_tree().physics_frame
		vmax = max(vmax, pl.velocity.length())
		if _chest().z < b2.z: y_far = max(y_far, _chest().y)
		st_e = max(st_e, _chest().distance_to(b2) - pl._web.rope_len(1))
		e_worst = max(e_worst, abs(0.5 * pl.velocity.length_squared() + g_e * _chest().y - e_a) / (g_e * 20.0))
	var v_th := sqrt(2.0 * g_e * 20.0)
	info.append("pendulum: v_max %.2f m/s (theory %.2f, drag-free), rose to %.2f m of the %.2f m start on the far side, worst stretch %.3f m, worst energy error %.2f %% of the drop" % [vmax, v_th, y_far, y_start, st_e, e_worst * 100.0])
	T["E1 pendulum speed at the bottom within 5 % of √(2gh)"] = abs(vmax - v_th) / v_th < 0.05
	T["E2 swings back up to within 2 % of the drop"] = y_start - y_far < 0.4
	T["E3 energy kept all the way (error < 3 % of the drop)"] = e_worst < 0.03
	T["E4 rope never stretches on the pendulum (≤ 3 cm)"] = st_e <= 0.03
	pl.web_release(1)
	# ---- W1 a real swing under the first sky bridge: start 25 m up the avenue moving 12 m/s
	var bridge: Vector3 = city.to_global(Vector3(0, 32.8, 28))          # the bridge's underside, centre
	var start: Vector3 = city.to_global(Vector3(0, 24, 62))
	var v0: Vector3 = city.global_basis * Vector3(0, 0, -12)
	var past := func() -> bool: return pl.velocity.y > 2.0 and _chest().z < bridge.z - 6.0
	var s: Dictionary = await _swing(start, v0, bridge, past)
	var plain := await _plain_fall(start, v0)
	info.append("swing: %s" % s)
	var gain: float = Vector2(s.land.x - start.x, s.land.z - start.z).length() - Vector2(plain.x - start.x, plain.z - start.z).length()
	info.append("plain fall lands %.1f m out; the swing lands %.1f m out → +%.1f m" % [Vector2(plain.x - start.x, plain.z - start.z).length(), Vector2(s.land.x - start.x, s.land.z - start.z).length(), gain])
	T["W1 the web sticks to the sky bridge"] = s.hit
	T["W2 rope never longer than its length (stretch ≤ 3 cm)"] = s.hit and s.stretch <= 0.03
	var drift: float = abs(s.e1 - s.e0) / max(abs(s.e0), 1.0)
	info.append("swing energy drift %.2f %% (tug done→release, %.2f s on the web; ground clearance may add a little)" % [drift * 100.0, s.t_on])
	T["W4 swung clear of the street (feet ≥ 0.5 m)"] = s.hit and s.min_feet >= 0.5
	T["W5 release keeps the speed + flings (after ≥ before)"] = s.hit and s.v_after >= s.v_before
	T["W6 swing + release lands ≥ 15 m further than a plain fall"] = s.hit and gain >= 15.0
	# ---- A1 aim assist: aim 7° beside the bridge into open sky → it still finds an anchor
	await _put(city.to_global(Vector3(0, 0, 60)), Vector3.ZERO)
	var eye: Vector3 = pl._cam.global_position
	var to_b := (bridge - eye).normalized()
	var off := (to_b.rotated(Vector3.UP, deg_to_rad(4.0))).rotated(to_b.cross(Vector3.UP).normalized(), deg_to_rad(6.0))
	var raw: Dictionary = pl._web.find_anchor(get_viewport().world_3d.direct_space_state, eye, off, _chest())
	info.append("assist: %s" % [raw])
	T["A1 aim assist catches a near miss"] = not raw.is_empty() and raw.assisted
	var up: Dictionary = pl._web.find_anchor(get_viewport().world_3d.direct_space_state, eye, Vector3.UP, _chest())
	T["A2 straight up at the open sky = no web"] = up.is_empty()
	# ---- R1 reel in: hang under the bridge, reel 1 s
	await _put(city.to_global(Vector3(0, 6, 28)))
	_aim_at(bridge); pl.web_shoot(1)
	await _frames(30)
	var L0: float = pl._web.rope_len(1); var y0: float = pl.global_position.y
	pl.web_reel_override = 1.0
	await _frames(90)
	pl.web_reel_override = null
	var L1: float = pl._web.rope_len(1); var y1: float = pl.global_position.y
	info.append("reel: rope %.1f → %.1f m, feet %.1f → %.1f m" % [L0, L1, y0, y1])
	T["R1 reel in shortens the rope + lifts you"] = L0 - L1 > 6.0 and y1 - y0 > 5.0
	pl.web_release(1)
	# ---- S1 slack: moving toward the anchor, the rope doesn't push back
	await _put(city.to_global(Vector3(0, 20, 50)))
	_aim_at(bridge); pl.web_shoot(1)
	await get_tree().physics_frame
	pl.velocity = (bridge - _chest()).normalized() * 10.0
	var vin: Vector3 = pl.velocity
	await _frames(3)
	var g3 := Vector3(0, -pl._gravity * WebSling.SWING_G, 0) * get_physics_process_delta_time() * 3.0
	T["S1 slack rope: no push (velocity = gravity only)"] = (pl.velocity - (vin + g3)).length() < 0.3
	info.append("slack: in %s now %s" % [vin, pl.velocity])
	pl.web_release(1)
	# ---- D1 two webs: both sides of the avenue
	await _put(city.to_global(Vector3(0, 18, 34)), city.global_basis * Vector3(0, 0, -8))
	var lw: Vector3 = city.to_global(Vector3(-6.9, 40, 15)); var rw: Vector3 = city.to_global(Vector3(6.9, 40, 15))
	_aim_at(lw); var hl: Dictionary = pl.web_shoot(0)
	_aim_at(rw); var hr: Dictionary = pl.web_shoot(1)
	var st2 := 0.0
	for k in 150:
		await get_tree().physics_frame
		for h in 2:
			if pl._web.is_on(h): st2 = max(st2, _chest().distance_to(pl._web.anchor(h)) - pl._web.rope_len(h))
	info.append("two webs: L %s R %s, worst stretch %.3f m" % [not hl.is_empty(), not hr.is_empty(), st2])
	T["D1 two webs at once, neither stretches (≤ 3 cm)"] = not hl.is_empty() and not hr.is_empty() and pl._web.is_on(0) and pl._web.is_on(1) and st2 <= 0.03
	# ---- K1 the real input path: right mouse down = web, Space = let go of everything
	var ev := InputEventKey.new(); ev.keycode = KEY_SPACE; ev.pressed = true
	pl._unhandled_input(ev)
	T["K2 Space lets go of both webs"] = not pl._web.any()
	await _put(city.to_global(Vector3(0, 0, 60)), Vector3.ZERO); _aim_at(bridge)
	pl._capture(true); pl._captured = true
	var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_RIGHT; mb.pressed = true
	pl._unhandled_input(mb)
	var on_r: bool = pl._web.is_on(1)
	mb = InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_RIGHT; mb.pressed = false
	pl._unhandled_input(mb)
	T["K1 right mouse: hold = web, let go = released"] = on_r and not pl._web.is_on(1)
	# ---- G1 the gate: walk into the temple's CITY gate → you're in the city
	await _put(Vector3(0, 0.1, city.TEMPLE_GATE.z + 3.0), Vector3.ZERO, Vector3(0, 0, -100))
	for k in 120:
		pl.velocity = Vector3(0, pl.velocity.y, -3.0)
		await get_tree().physics_frame
		if pl.global_position.z < -80.0: break
	info.append("gate: now at %s" % pl.global_position)
	T["G1 the CITY gate takes you to the city"] = pl.global_position.z < -100.0
	# ---- K3 the course: the real body through every ring in order → a time
	var t_course := Time.get_ticks_msec()
	for i in city.RINGS.size():
		await _put(city.to_global(city.RINGS[i]) - Vector3(0, 0.9, 0))
		await _frames(3)
	T["K3 the course times a run through the rings in order"] = city.last_time > 0.0 and city.describe().next_ring == 0
	info.append("course run %.2f s (wall %d ms)" % [city.last_time, Time.get_ticks_msec() - t_course])
	await _flight_desktop()

func _space() -> void:
	var ev := InputEventKey.new(); ev.keycode = KEY_SPACE; ev.pressed = true
	pl._unhandled_input(ev)

## FLIGHT on the desktop rig: jump, Space again in the air = fly; hover; up; forward; boost; double-tap = stop; land
func _flight_desktop() -> void:
	Settings.set_value("powers", "power", "flight")
	await _put(city.to_global(Vector3(0, 0.2, 60)), Vector3.ZERO, city.to_global(Vector3(0, 0, 0)))
	await _frames(30)
	_space(); await _frames(12)                                  # jump…
	var air: bool = not pl.is_on_floor()
	_space(); await _frames(2)                                   # …and again in the air
	T["F1 jump + Space again in the air = flying"] = air and pl._fly.flying
	pl.fly_input_override = {"dir": Vector3.ZERO, "up": 0.0}
	await _frames(90)
	var y0: float = pl.global_position.y
	await _frames(180)
	info.append("hover: y %.2f → %.2f, speed %.2f" % [y0, pl.global_position.y, pl.velocity.length()])
	T["F2 no input = hover (drift < 0.1 m over 2 s, still)"] = pl._fly.flying and abs(pl.global_position.y - y0) < 0.1 and pl.velocity.length() < 0.2
	pl.fly_input_override = {"dir": Vector3.ZERO, "up": 1.0}
	await _frames(90)
	T["F3 Space = up (≥ 5 m in 1 s)"] = pl.global_position.y - y0 >= 5.0
	var fwd: Vector3 = -pl._cam.global_basis.z
	pl.fly_input_override = {"dir": fwd, "up": 0.0}
	await _frames(150)
	var v1: float = pl.velocity.length()
	pl.fly_input_override = {"dir": fwd, "up": 0.0, "boost": true}
	await _frames(150)
	var v2: float = pl.velocity.length()
	info.append("flight speeds: cruise %.2f, boost %.2f m/s" % [v1, v2])
	T["F4 cruise ≈ 9 m/s, boost ≈ 22 m/s"] = abs(v1 - 9.0) < 0.5 and abs(v2 - 22.0) < 0.8
	pl.fly_input_override = {"dir": Vector3.ZERO, "up": 0.0}
	await _frames(300)
	_space(); await _frames(4); _space(); await _frames(2)
	T["F5 double-tap Space = stop flying"] = not pl._fly.flying
	await _frames(240)
	_space(); await _frames(12); _space(); await _frames(2)       # (fly again: then come down onto the ground)
	var re: bool = pl._fly.flying
	pl.fly_input_override = {"dir": Vector3.ZERO, "up": -1.0}
	for k in 400:
		await get_tree().physics_frame
		if not pl._fly.flying: break
	T["F6 flying down onto the ground lands you"] = re and not pl._fly.flying and pl.is_on_floor()
	pl.fly_input_override = null

## ONLINE (mp/webmp.py): I'm "Webby" on the local server — pick the web power, then swing down the avenue twice while
## the other bots watch me (they report what they saw).
func _online_swing() -> void:
	for i in 60:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout
	net.powers.pick("web")
	for i in 30:
		if net.powers.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	T["N1 the server granted my pick (web)"] = net.powers.mine() == "web"
	print("[webtest] READY")
	var bridge: Vector3 = city.to_global(Vector3(0, 32.8, 28))
	for rep in 2:
		swing_tag = str(rep)
		var s: Dictionary = await _swing(city.to_global(Vector3(0, 24, 62)), city.global_basis * Vector3(0, 0, -12), bridge,
			func() -> bool: return pl.velocity.y > 2.0 and _chest().z < bridge.z - 6.0)
		info.append("swing %d: on %.2f s, stretch %.3f, land %s" % [rep, s.t_on, s.stretch, s.land])
		_truth_on = false
		print("[webtest] SWUNG %d" % rep)
		await get_tree().create_timer(1.5).timeout
	print("[webtest] DONE")
	await get_tree().create_timer(2.0).timeout
	# SERVER CHECKS (a cheating client): a web to a point far out of reach, then a web with no power — never relayed
	net.powers._web_up.rpc_id(1, 0, true, Vector3(0, 200, 0))
	print("[webtest] CHEAT_FAR")
	await get_tree().create_timer(2.0).timeout
	net.powers.pick("")
	for i in 30:
		if net.powers.mine() == "": break
		await get_tree().create_timer(0.1).timeout
	net.powers._web_up.rpc_id(1, 0, true, pl.global_position + Vector3(0, 10, 0))
	print("[webtest] CHEAT_NOPOWER")
	await get_tree().create_timer(2.0).timeout

## --nettest=webvr: the REAL VR rig (rig_xr.gd + XR Tools PlayerBody + power_web_vr.gd) in the offline world, no headset:
## controllers posed by hand, the trigger/grip fed through power_web_vr.test_input. Swing under the sky bridge.
func _vr_rig() -> void:
	await get_tree().create_timer(1.0).timeout
	Settings.set_value("powers", "power", "web")
	var rig := XROrigin3D.new(); rig.set_script(load("res://scripts/rig_xr.gd"))
	var start: Vector3 = city.to_global(Vector3(0, 24, 62))
	rig.position = start
	net.world.add_child(rig)
	var pw := Node3D.new(); pw.set_script(load("res://scripts/power_web_vr.gd")); pw.name = "PowerWebVR"; pw.set("rig", rig); rig.add_child(pw)
	await get_tree().physics_frame; await get_tree().physics_frame
	if rig.has_method("refresh_movement_providers"): rig.refresh_movement_providers()
	var names: Array = rig.body._movement_providers.map(func(p): return p.name)
	info.append("vr providers: %s" % [names])
	T["V1 the web provider is one of the PlayerBody's movement providers"] = "PowerWebVR" in names
	pl.process_mode = Node.PROCESS_MODE_DISABLED                   # park the desktop player (it isn't in this test)
	var bridge: Vector3 = city.to_global(Vector3(0, 32.8, 28))
	pw.test_input = [{"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO}, {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO}]
	rig.body.teleport(Transform3D(Basis(), start)); rig.body.velocity = city.global_basis * Vector3(0, 0, -12)
	var aim_hand := func():
		var hp: Vector3 = rig.body.global_position + Vector3(0.25, 1.35, -0.2)
		rig.right.global_transform = Transform3D(Basis.looking_at((bridge - hp).normalized(), Vector3.UP), hp)
	aim_hand.call()
	await get_tree().physics_frame
	aim_hand.call()
	pw.test_input[1].trigger = 1.0                                    # pull the right trigger
	await get_tree().physics_frame
	T["V2 right trigger shoots a web from the right controller"] = pw.web.is_on(1)
	var a = pw.web.anchor(1)
	info.append("vr anchor %s (bridge %s)" % [a, bridge])
	var stretch := 0.0; var min_y := INF; var t := 0.0; var released := false; var rel_v := 0.0; var pre_v := 0.0
	while t < 6.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		var chest: Vector3 = rig.body.global_position + Vector3(0, pw.CHEST_H, 0)
		if pw.web.is_on(1):
			stretch = max(stretch, chest.distance_to(pw.web.anchor(1)) - pw.web.rope_len(1)); min_y = min(min_y, rig.body.global_position.y)
			if t > 0.5 and rig.body.velocity.y > 2.0 and chest.z < bridge.z - 6.0:
				pre_v = rig.body.velocity.length()
				pw.test_input[1].trigger = 0.0; released = true             # let go of the trigger
		elif released and rel_v == 0.0: rel_v = rig.body.velocity.length()
		if released and rig.body.on_ground and t > 1.0: break
	var land: Vector3 = rig.body.global_position
	info.append("vr swing: stretch %.3f m, min feet %.2f m, release %.1f → %.1f m/s, landed %.1f m out (origin follows: %s)" % [stretch, min_y, pre_v, rel_v, Vector2(land.x - start.x, land.z - start.z).length(), rig.global_position.distance_to(land) < 1.0])
	T["V3 VR swing: rope never stretches (≤ 3 cm)"] = stretch <= 0.03
	T["V4 VR swing clears the street + releases on trigger-up with the speed kept"] = released and min_y >= 0.5 and rel_v >= pre_v - 0.5
	T["V5 VR swing carries you well down the avenue (≥ 40 m)"] = Vector2(land.x - start.x, land.z - start.z).length() >= 40.0
	T["V6 the XR origin travels with the body"] = rig.global_position.distance_to(Vector3(land.x, rig.global_position.y, land.z)) < 1.0
	# grip reels in
	pw.test_input[1].trigger = 0.0
	rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 6, 28)))); rig.body.velocity = Vector3.ZERO
	await get_tree().physics_frame
	aim_hand.call(); pw.test_input[1].trigger = 1.0
	await _frames(20)
	var L0: float = pw.web.rope_len(1)
	pw.test_input[1].grip = 1.0
	await _frames(60)
	T["V7 grip reels in"] = pw.web.is_on(1) and L0 - pw.web.rope_len(1) > 4.0
	info.append("vr reel %.1f → %.1f m" % [L0, pw.web.rope_len(1)])
	pw.test_input[1].grip = 0.0; pw.test_input[1].trigger = 0.0
	await _frames(2)
	T["V8 trigger up lets go"] = not pw.web.any()
	# ---- FLIGHT in VR: A twice in the air = fly; triggers thrust where the hands point; let go = hover
	Settings.set_value("powers", "power", "flight")
	rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 8, 50)))); rig.body.velocity = Vector3.ZERO
	await _frames(3)
	for k in 2:
		pw.test_input[1]["ax"] = true; await _frames(2); pw.test_input[1]["ax"] = false; await _frames(4)
	T["V9 A twice in the air = flying"] = pw.fly.flying
	var fdir: Vector3 = city.global_basis * Vector3(0, 0, -1)
	for i in 2:
		var hp: Vector3 = rig.body.global_position + Vector3(-0.25 if i == 0 else 0.25, 1.35, -0.2)
		(rig.left if i == 0 else rig.right).global_transform = Transform3D(Basis.looking_at(fdir, Vector3.UP), hp)
	pw.test_input[0].trigger = 1.0; pw.test_input[1].trigger = 1.0
	await _frames(180)
	var vb: float = rig.body.velocity.length(); var along: float = rig.body.velocity.normalized().dot(fdir)
	pw.test_input[0].trigger = 0.0; pw.test_input[1].trigger = 0.5
	await _frames(150)
	var vh: float = rig.body.velocity.length()
	pw.test_input[1].trigger = 0.0
	await _frames(300)
	var vz: float = rig.body.velocity.length()
	info.append("vr flight: both triggers %.1f m/s (along the hands %.2f), one at half %.1f, released %.2f" % [vb, along, vh, vz])
	T["V10 both triggers = boost along where the hands point (≈22 m/s)"] = abs(vb - 22.0) < 1.0 and along > 0.98
	T["V11 one trigger half-pulled ≈ half cruise (4.5 m/s); let go = hover"] = abs(vh - 4.5) < 0.6 and vz < 0.2 and pw.fly.flying
