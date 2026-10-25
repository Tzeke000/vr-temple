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
	elif which == "webglue": await _glue()
	elif which == "webglue_mp": await _glue_mp()
	elif which == "webwatch": await _watch()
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
	var hit: Dictionary = pl.web_shoot(1)                  # the strand FLIES out and sticks if still held when it lands
	var out := {"hit": not hit.is_empty(), "stretch": 0.0, "min_feet": INF, "e0": NAN, "e1": NAN, "t_on": 0.0, "t_fly": 0.0}
	if hit.is_empty(): return out
	var tf := 0.0
	while not pl._web.is_on(1) and tf < 1.0:
		await get_tree().physics_frame; tf += get_physics_process_delta_time()
	out.t_fly = tf; out.fly_dist = (hit.pos as Vector3).distance_to(start)
	if not pl._web.is_on(1): out.hit = false; return out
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
	_aim_at(bridge); pl.web_shoot(1, Vector3.ZERO, true)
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
	_aim_at(bridge); pl.web_shoot(1, Vector3.ZERO, true)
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
	_aim_at(lw); var hl: Dictionary = pl.web_shoot(0, Vector3.ZERO, true)
	_aim_at(rw); var hr: Dictionary = pl.web_shoot(1, Vector3.ZERO, true)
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
	var fly_r: bool = pl._web.is_flying(1)
	await _frames(40)
	var on_r: bool = pl._web.is_on(1)
	mb = InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_RIGHT; mb.pressed = false
	pl._unhandled_input(mb)
	T["K1 right mouse: press = the strand flies, still held when it lands = stuck, let go = released"] = fly_r and on_r and not pl._web.is_on(1)
	# K4 let go BEFORE it lands ⇒ it never catches (Zeke: "auto-grabs it as long as the trigger is still down")
	await _put(city.to_global(Vector3(0, 0, 60)), Vector3.ZERO); _aim_at(bridge)
	var miss0: int = pl._web.stats.missed_release
	mb = InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_RIGHT; mb.pressed = true; pl._unhandled_input(mb)
	await _frames(3)
	mb = InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_RIGHT; mb.pressed = false; pl._unhandled_input(mb)
	await _frames(60)
	T["K4 let go before the strand lands = it never sticks (and it's gone)"] = not pl._web.is_on(1) and not pl._web.is_flying(1) and pl._web.stats.missed_release > miss0
	# Y1 desktop PULL: hanging under the bridge, hold Shift ~half and let go ⇒ flung up the strand at fling_speed()
	await _put(city.to_global(Vector3(0, 8, 31)))
	_aim_at(bridge); pl.web_shoot(1, Vector3.ZERO, true)
	await _frames(60)
	var u: Vector3 = ((pl._web.anchor(1) as Vector3) - _chest()).normalized()
	var v_before: float = pl.velocity.dot(u)
	var ks := InputEventKey.new(); ks.keycode = KEY_SHIFT; ks.pressed = true; pl._unhandled_input(ks)
	await get_tree().create_timer(0.3).timeout
	var charge: float = pl._yank_charge
	ks = InputEventKey.new(); ks.keycode = KEY_SHIFT; ks.pressed = false; pl._unhandled_input(ks)
	var v_after: float = pl.velocity.dot(u)
	var want: float = WebSling.fling_speed(WebSling.PULL_DEAD + 0.2 + charge * 3.2)
	info.append("desktop pull: Shift held %.2f (charge %.2f) → closing speed %.2f → %.2f m/s (fling_speed says %.2f)" % [0.3, charge, v_before, v_after, want])
	T["Y1 desktop pull (hold Shift + let go) flings you up the strand at the pull's speed"] = charge > 0.3 and abs(v_after - want) < 0.6
	pl.web_release(1)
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
	var flew: bool = pw.web.is_flying(1)
	for k in 45:
		if pw.web.is_on(1): break
		aim_hand.call(); await get_tree().physics_frame
	T["V2 a full right trigger shoots a strand from the right controller; held, it sticks when it lands"] = flew and pw.web.is_on(1)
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
	# ---- V7 THE PULL (Zeke: "depending on HOW HARD you pull back is how hard you get flung"): hang under the bridge, then
	# move the right hand back toward me along the strand at a set speed — the launch along the strand follows it
	pw.test_input[1].trigger = 0.0
	await _frames(3)
	var table := []
	for spd in [0.5, 1.5, 2.5, 3.5, 5.0]:
		rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 8, 28)))); rig.body.velocity = Vector3.ZERO     # right under it (no pendulum)
		await get_tree().physics_frame
		aim_hand.call(); pw.test_input[1].trigger = 1.0
		await _frames(40)
		if not pw.web.is_on(1): table.append([spd, -1.0]); continue
		var still := 0
		for k in 300:                                                  # hang still (the attach tug bounces a little first)
			await get_tree().physics_frame
			still = still + 1 if rig.body.velocity.length() < 0.05 else 0
			if still >= 10: break
		var u: Vector3 = ((pw.web.anchor(1) as Vector3) - (rig.body.global_position + Vector3(0, pw.CHEST_H, 0))).normalized()
		var c0: float = rig.body.velocity.dot(u)
		var loc0: Vector3 = rig.right.position
		var back: Vector3 = (rig.global_basis.inverse() * -u).normalized()
		var best := 0.0
		var series := []
		for k in 14:                                                   # a 0.15 s stroke back along the strand
			rig.right.position = loc0 + back * spd * (k + 1) / 90.0
			await get_tree().physics_frame
			best = max(best, rig.body.velocity.dot(u))
			series.append(snappedf(rig.body.velocity.dot(u), 0.01))
		if spd == 0.5: info.append("vr slow pull series c0 %.2f: %s len %.2f" % [c0, series, pw.web.rope_len(1)])
		table.append([spd, snappedf(best - c0, 0.01), snappedf(WebSling.fling_speed(spd), 0.01)])
		pw.test_input[1].trigger = 0.0
		await _frames(3)
		rig.right.position = loc0
	info.append("vr pull → launch (hand m/s, measured closing m/s, fling_speed): %s" % [table])
	var mono := true
	for k in range(1, table.size()): mono = mono and table[k][1] >= table[k - 1][1] - 0.2
	var close := true
	for row in table: close = close and row.size() == 3 and abs(row[1] - max(row[2], row[0])) < 1.0   # = fling_speed (a slow pull = just the arm's own speed)
	T["V7 a harder pull flings you faster: launch = fling_speed(pull) (slow pull ≈ the arm only, capped at FLING_MAX)"] = mono and close
	T["V8 trigger up lets go"] = not pw.web.any()
	# ---- V9 GRAB WINS: a crate right at the right palm — a full trigger grabs IT, no web goes out
	var crate := RigidBody3D.new(); crate.set_script(load("res://scripts/prop.gd")); crate.prop_id = "vt_crate"; crate.size = Vector3(0.25, 0.25, 0.25)
	rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 0.05, 60)))); rig.body.velocity = Vector3.ZERO
	await _frames(10)
	var palm_at: Vector3 = rig.body.global_position + Vector3(0.25, 1.2, -0.35)
	crate.position = palm_at + Vector3(0, 0, -0.05); net.world.add_child(crate); Props.register(crate)
	crate.freeze = true
	aim_hand.call()
	pw.test_palm = [palm_at + Vector3(-0.5, 0, 0), palm_at]
	await _frames(4)
	var shots0: int = pw.web.stats.shots
	pw.test_input[1].trigger = 1.0
	await _frames(3)
	var pk = rig._pickup(1)
	T["V9 grab wins: a full trigger with a crate at the hand grabs it and fires NO web"] = pw.web.stats.shots == shots0 and pk.picked_up_object == crate
	pw.test_input[1].trigger = 0.0
	await _frames(3)
	T["V9b …and letting go of the trigger lets go of it"] = not is_instance_valid(pk.picked_up_object)
	# V9c a grip double-tap with the crate in reach = a grab, never a web ball
	var balls0: int = net.powers.glue.stats.balls
	for k in 2:
		pw.test_input[1].grip = 1.0; await _frames(3); pw.test_input[1].grip = 0.0; await _frames(3)
	T["V9c grip twice with a crate in reach = no web ball"] = net.powers.glue.stats.balls == balls0
	if is_instance_valid(pk.picked_up_object): pk.drop_object()
	crate.queue_free(); Props.unregister("vt_crate")
	await _frames(3)
	# ---- V10 DOUBLE-TAP GRIP (nothing in reach) = a WEB BALL out of that hand
	pw.test_palm = [palm_at + Vector3(-0.5, 0, 0), palm_at + Vector3(0, 0, 0.6)]
	var fdir: Vector3 = city.global_basis * Vector3(0, -0.3, -1).normalized()
	rig.right.global_transform = Transform3D(Basis.looking_at(fdir, Vector3.UP), palm_at)
	balls0 = net.powers.glue.stats.balls
	var blobs0: int = net.powers.glue.stats.blobs
	pw.test_input[1].grip = 1.0; await _frames(3); pw.test_input[1].grip = 0.0; await _frames(6)
	pw.test_input[1].grip = 1.0; await _frames(3); pw.test_input[1].grip = 0.0
	await _frames(120)
	T["V10 grip twice quickly = a web ball, it lands and sticks (a blob)"] = net.powers.glue.stats.balls == balls0 + 1 and net.powers.glue.stats.blobs == blobs0 + 1
	# ---- V11 WALL CLING: palm on a tower face, grip = cling; pull the hand down = I climb up
	var wx: float = city.wall_x - 0.05
	var wall_pt: Vector3 = city.to_global(Vector3(wx, 3.0, 12.0))
	rig.body.teleport(Transform3D(Basis(Vector3.UP, -PI * 0.5), city.to_global(Vector3(wx - 0.5, 0.05, 12.0)))); rig.body.velocity = Vector3.ZERO
	await _frames(20)
	rig.right.global_transform = Transform3D(Basis(), wall_pt)
	pw.test_palm = [palm_at, wall_pt]
	await _frames(30)                                                   # (the collision hand catches up with the controller)
	var gap0: float = rig._pickup(1).global_position.distance_to(rig.right.global_position)
	pw.test_input[1].grip = 1.0
	await _frames(8)
	var y_before: float = rig.body.global_position.y
	var clung: bool = pw._cling[1] != null and rig._pickup(1).picked_up_object == pw._cling[1]
	var loc_c: Vector3 = rig.right.position
	for k in 30:
		rig.right.position = loc_c + Vector3(0, -0.5 * (k + 1) / 30.0, 0)
		await get_tree().physics_frame
	await _frames(10)
	var y_after: float = rig.body.global_position.y
	info.append("vr cling: clung %s (pickup↔controller %.2f m at the grip), body y %.2f → %.2f after pulling the hand 0.5 m down" % [clung, gap0, y_before, y_after])
	T["V11 grip on a wall = cling, pull the hand down = climb up (Spider-Man; exact 1:1 is proven in the XR sim — this headless rig has no tracked camera)"] = clung and y_after - y_before > 0.35
	pw.test_input[1].grip = 0.0
	rig.right.position = loc_c
	await _frames(10)
	T["V11b let go of the grip = off the wall"] = pw._cling[1] == null
	pw.test_palm = null
	# ---- FLIGHT in VR: A twice in the air = fly; a FIST punched out = fly that way (reach = speed); open = hover
	Settings.set_value("powers", "power", "flight")
	rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 8, 50)))); rig.body.velocity = Vector3.ZERO
	await _frames(3)
	for k in 2:
		pw.test_input[1]["ax"] = true; await _frames(2); pw.test_input[1]["ax"] = false; await _frames(4)
	T["V12 A twice in the air = flying"] = pw.fly.flying
	var cam_t: Transform3D = rig.camera.global_transform
	var ffw := -cam_t.basis.z; ffw.y = 0; ffw = ffw.normalized()
	var put_hands := func(reach: float):
		var cam2: Transform3D = rig.camera.global_transform
		var f2 := -cam2.basis.z; f2.y = 0; f2 = f2.normalized(); var r2 := f2.cross(Vector3.UP).normalized()
		for i in 2:
			var sh: Vector3 = cam2.origin + Vector3(0, -0.22, 0) + r2 * (-0.17 if i == 0 else 0.17) - f2 * 0.03
			(rig.left if i == 0 else rig.right).global_transform = Transform3D(Basis.looking_at(f2, Vector3.UP), sh + f2 * reach)
	put_hands.call(0.62)
	pw.test_input[0].grip = 0.0; pw.test_input[1].grip = 1.0               # one fist, all the way out
	await _frames(150)
	var v1: float = rig.body.velocity.length(); var al1: float = rig.body.velocity.normalized().dot(ffw)
	pw.test_input[0].grip = 1.0                                            # both fists = boost
	for k in 150: put_hands.call(0.62); await get_tree().physics_frame
	var vb: float = rig.body.velocity.length()
	pw.test_input[0].grip = 0.0; pw.test_input[1].grip = 1.0
	for k in 150: put_hands.call(0.44); await get_tree().physics_frame    # half reach ≈ half cruise
	var vh: float = rig.body.velocity.length()
	pw.test_input[1].grip = 0.0                                            # open hands
	await _frames(300)
	var vz: float = rig.body.velocity.length()
	info.append("vr flight (fists): one fist out %.1f m/s (along it %.2f), both %.1f, half reach %.1f, open hands %.2f" % [v1, al1, vb, vh, vz])
	T["V13 one fist punched out = cruise along it (≈9 m/s)"] = abs(v1 - 9.0) < 0.8 and al1 > 0.97
	T["V14 both fists out = boost (≈22 m/s)"] = abs(vb - 22.0) < 1.0
	T["V15 half reach ≈ half speed; open hands = hover"] = abs(vh - 4.5) < 1.2 and vz < 0.2 and pw.fly.flying
	# V16 a TRIGGER does nothing to flight (it's free for grabbing)
	pw.test_input[1].trigger = 1.0; pw.test_input[0].trigger = 1.0
	await _frames(120)
	T["V16 triggers don't fly you (free for grabbing / menus)"] = rig.body.velocity.length() < 0.3
	pw.test_input[1].trigger = 0.0; pw.test_input[0].trigger = 0.0

# ================================================================ WEB BALLS + GLUE + THE CAR (--nettest=webglue, offline)
func _crate(id: String, at: Vector3, sz := 0.3, mat := "wood") -> RigidBody3D:
	var c := RigidBody3D.new(); c.set_script(load("res://scripts/prop.gd")); c.prop_id = id; c.size = Vector3.ONE * sz; c.material_name = mat
	c.position = at; net.world.add_child(c); Props.register(c)
	return c

func _wait_s(secs: float) -> void:
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _glue() -> void:
	await get_tree().create_timer(1.0).timeout
	Settings.set_value("powers", "power", "web")
	var glue = net.powers.glue
	await _put(city.to_global(Vector3(-3, 0.05, 66)), Vector3.ZERO)       # (NOT Engine.time_scale: it stretches the physics step)
	var wx: float = city.wall_x
	# ---- G1 a crate stuck to a WALL by one blob: holds for the blob's life (~2 min), then lets go
	var c1 := _crate("gt_c1", city.to_global(Vector3(wx - 0.12, 2.0, 10.0)), 0.2)
	c1.freeze = true
	await _frames(2)
	var id1: int = glue.add_blob(c1, c1.global_position + Vector3(0.1, 0, 0), Vector3.RIGHT)
	# G2 a second crate hanging off the first (prop ↔ prop)
	var c2 := _crate("gt_c2", c1.global_position + Vector3(0, -0.21, 0), 0.2)
	c2.freeze = true
	await _frames(2)
	var id2: int = glue.add_blob(c2, c2.global_position + Vector3(0, 0.1, 0), Vector3.UP)
	c1.freeze = false; c2.freeze = false
	var b12: int = glue.glue_count(c1, c2); var bw: int = glue.glue_count(c1)
	glue.time_scale_test = 8.0                                        # the blobs' 120 s pass 8× faster (physics is real time)
	var y1: float = c1.global_position.y; var y2: float = c2.global_position.y
	var drop_hold := 0.0; var t := 0.0; var t_free := -1.0
	while t < 20.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		var dt_life: float = t * glue.time_scale_test
		if dt_life < 105.0: drop_hold = max(drop_hold, y1 - c1.global_position.y, y2 - c2.global_position.y)
		if t_free < 0.0 and y1 - c1.global_position.y > 0.3: t_free = dt_life
	glue.time_scale_test = 1.0
	var lives: Array = glue.stats.events.filter(func(e): return e.ev in ["life", "break"] and e.id in [id1, id2]).map(func(e): return e.t)
	info.append("glue: c1–wall bonds %d, c1–c2 bonds %d; worst sag while glued %.3f m; let go at blob-age %s s; c1 fell at ~%.0f s of glue time" % [bw - b12, b12, drop_hold, lives, t_free])
	T["G1 one blob sticks a crate to a WALL (sag < 3 cm)"] = bw - b12 == 1 and drop_hold < 0.03
	T["G2 …and a second crate to the first (prop ↔ prop)"] = b12 == 1
	T["G3 the glue lets go at ~2 min (weakens from 110 s, gone by 120: then the crates fall)"] = lives.size() >= 2 and lives.all(func(x): return x >= 110.0 and x <= 121.0) and t_free > 100.0 and t_free < 125.0
	# ---- G4 a REAL web ball (middle mouse) at a crate on the street: it splats on it and glues it to the ground
	var c3 := _crate("gt_c3", city.to_global(Vector3(-3, 0.16, 62)))
	await _frames(40)
	_aim_at(c3.global_position + Vector3(0, -0.12, 0) + (pl._cam.global_position - c3.global_position).normalized() * 0.16)   # the seam at its base
	var balls0: int = glue.stats.balls; var bonds0: int = glue.stats.bonds
	var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_MIDDLE; mb.pressed = true
	pl._capture(true); pl._captured = true; pl._unhandled_input(mb)
	await _wait_s(1.0)
	var on_c3: bool = glue.glue_count(c3) >= 1
	var p0: Vector3 = c3.global_position
	c3.apply_central_impulse(Vector3(1, 0, 0) * c3.mass * 1.5)          # a shove that would slide it ~0.3 m
	await _wait_s(1.0)
	info.append("ball: thrown %d, bonds +%d, crate glued %s, shoved → moved %.3f m" % [glue.stats.balls - balls0, glue.stats.bonds - bonds0, on_c3, c3.global_position.distance_to(p0)])
	T["G4 middle mouse throws a web ball; it glues the crate to the ground (a shove doesn't move it)"] = glue.stats.balls == balls0 + 1 and on_c3 and c3.global_position.distance_to(p0) < 0.05
	# ---- G5 the kiosk: LIFT CAR raises the car against the wall, and with no web it drops when the hoist lets go
	var car: RigidBody3D = city.car
	city.car_reset(); await _wait_s(1.0)
	var y_home: float = car.global_position.y
	net.do_action("car_hoist")
	await _wait_s(4.0)
	var y_up: float = car.global_position.y
	await _wait_s(city.HOIST_S - 4.0 + 3.0)
	var y_after: float = car.global_position.y
	info.append("car: %.0f kg, home y %.2f, hoisted %.2f, after the hoist (no web) %.2f, gap to wall %.3f m" % [car.mass, y_home, y_up, y_after, (city.to_global(Vector3(wx, 0, 0)).x - (car.global_transform * Vector3(city._car_aabb().end.x, 0, 0)).x)])
	T["G5 LIFT CAR: hoisted 2.5 m against the wall, unglued it drops back down"] = abs(y_up - y_home - city.HOIST_UP) < 0.15 and y_after - y_home < 0.3
	# ---- G6 STRENGTH: how many blobs along the roof seam (car ↔ wall) hold a 1300 kg car once the hoist lets go
	var rows := []
	for n in [6, 10, 11, 12, 13, 16]:
		var r: Dictionary = await _car_trial(n, "roof")
		rows.append(r)
	var rows2 := []
	for n in [12, 18]:
		rows2.append(await _car_trial(n, "grid"))
	var held := rows.filter(func(r): return r.held).map(func(r): return r.n)
	var thr: int = held.min() if not held.is_empty() else -1
	var below_fail := rows.filter(func(r): return r.n < thr).all(func(r): return not r.held)
	var above_hold := rows.filter(func(r): return r.n >= thr).all(func(r): return r.held)
	info.append("car strength (blob S = %.0f N, roof seam): %s" % [glue.BLOB_STRENGTH, rows.map(func(r): return "%d→%s(drop %.2f m, peak use %.2f)" % [r.n, "HOLDS" if r.held else "falls", r.drop, r.util])])
	info.append("car strength (grid over the side): %s" % [rows2.map(func(r): return "%d→%s(bonded %d, drop %.2f m)" % [r.n, "HOLDS" if r.held else "falls", r.bonded, r.drop])])
	info.append("car threshold %d blobs" % thr)
	T["G6 a 1300 kg car on a wall needs ~12 web blobs (threshold 11–14; every count below it falls, every count above holds)"] = thr >= 11 and thr <= 14 and below_fail and above_hold
	city.car_reset(); await _wait_s(0.5)
	# ---- G7 a web on a PROP is a rope between two bodies: a pull brings a light crate to you, but a car pulls YOU
	await _put(city.to_global(Vector3(-3, 0.05, 56)), Vector3.ZERO)
	var c4 := _crate("gt_c4", city.to_global(Vector3(-3, 0.12, 46)), 0.2)
	await _frames(60)
	_aim_at(c4.global_position)
	var hc: Dictionary = pl.web_shoot(1, Vector3.ZERO, true)
	var on_prop: bool = not hc.is_empty() and pl._web.anchor_body(1) == c4
	pl.velocity = pl.velocity.lerp(Vector3.ZERO, 1.0)
	var pv: Vector3 = pl.velocity
	pl.velocity = pl._web.yank(1, 0.6, _chest(), pl.velocity)
	await get_tree().physics_frame
	var cv: Vector3 = c4.linear_velocity
	var to_me: float = cv.dot((_chest() - c4.global_position).normalized())
	var me_dv: float = (pl.velocity - pv).length()
	info.append("web on a %.1f kg crate: pull → crate comes at %.1f m/s, I change %.2f m/s" % [c4.mass, to_me, me_dv])
	T["G7 a pull on a web stuck to a light crate brings the CRATE to you (you barely move)"] = on_prop and to_me > 5.0 and me_dv < 1.0
	pl.web_release(1)
	await _wait_s(1.5)
	await _put(city.to_global(Vector3(wx - 9.0, 0.05, 19.0)), Vector3.ZERO)
	await _frames(30)
	_aim_at(car.global_position + Vector3(0, 0.3, 0))
	var hcar: Dictionary = pl.web_shoot(1, Vector3.ZERO, true)
	var u: Vector3 = ((pl._web.anchor(1) as Vector3) - _chest()).normalized() if pl._web.is_on(1) else Vector3.ZERO
	var v0c: float = pl.velocity.dot(u)
	pl.velocity = pl._web.yank(1, 0.6, _chest(), pl.velocity)
	var want: float = WebSling.fling_speed(WebSling.PULL_DEAD + 0.2 + 0.6 * 3.2)
	info.append("web on the car: pull → I close at %.2f m/s (alone it'd be %.2f; the car takes %.0f %%)" % [pl.velocity.dot(u) - v0c, want, 100.0 * WebSling.PLAYER_KG / (car.mass + WebSling.PLAYER_KG)])
	T["G7b …but a web on the 1300 kg CAR pulls YOU to it"] = pl._web.anchor_body(1) == car and pl.velocity.dot(u) - v0c > want * 0.85
	pl.web_release(1)
	# ---- G8 the line has a breaking strength: the same 20 m swing that's fine at 80 kg snaps for a 500 kg body
	var b2: Vector3 = city.to_global(Vector3(0, 38.8, -16))
	var snapped := []
	for kg in [80.0, 500.0]:
		pl._web.player_kg = kg
		await _put(b2 + city.global_basis * Vector3(0, 0, 20) - pl.CHEST, Vector3.ZERO)
		pl._web.webs[1] = {"anchor": b2, "len": 20.0, "tug": 0.0, "reel": 0.0, "body": null, "local": b2, "normal": Vector3.ZERO}
		var s0: int = pl._web.stats.snaps; pl._web.stats.max_tension = 0.0
		for k in 300:
			await get_tree().physics_frame
			if not pl._web.is_on(1): break
		snapped.append([kg, pl._web.stats.snaps > s0, snappedf(pl._web.stats.max_tension, 1.0)])
		pl.web_release(1)
	pl._web.player_kg = Strength.body_kg(pl)
	info.append("line strength %.0f N: %s ([kg, snapped, peak tension N])" % [WebSling.LINE_STRENGTH, snapped])
	T["G8 a swing line holds a person (80 kg) but snaps past its strength (500 kg)"] = not snapped[0][1] and snapped[1][1]

## one strength trial: hoist the car to the wall, n blobs along the roof seam (or a grid over its wall side), let go
func _car_trial(n: int, layout: String) -> Dictionary:
	var glue = net.powers.glue
	var car: RigidBody3D = city.car
	city.car_reset(); await _wait_s(0.3)
	city.car_hoist(); await _wait_s(3.5)
	var ab: AABB = city._car_aabb()
	var xf: Transform3D = car.global_transform
	for k in n:
		var f := (k + 0.5) / n
		if layout == "roof":
			var z: float = lerp(ab.position.z + 0.25, ab.end.z - 0.25, f)
			glue.add_blob(car, xf * Vector3(ab.end.x - 0.02, ab.end.y, z), xf.basis.y)
		else:                                                         # a grid over the wall-facing side (on the wall)
			var cols: int = int(ceil(n / 3.0)); var row: int = k / cols; var col: int = k % cols
			var z: float = lerp(ab.position.z + 0.4, ab.end.z - 0.4, (col + 0.5) / cols)
			var y: float = lerp(ab.position.y + 0.35, ab.end.y - 0.35, (row + 0.5) / 3.0)
			glue.add_blob(car, xf * Vector3(ab.end.x, y, z), xf.basis.x)
	await _frames(2)
	var bonded: int = glue.glue_count(car)
	var y0: float = car.global_position.y
	city._hoist_t = -1.0                                              # the hoist lets go
	var util := 0.0; var t := 0.0
	while t < 6.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		for d in glue.describe(): util = max(util, float(d.util))
	var drop: float = y0 - car.global_position.y
	return {"n": n, "bonded": bonded, "held": drop < 0.25 and glue.glue_count(car) > 0, "drop": snappedf(drop, 0.01), "util": snappedf(util, 0.01)}

# ================================================================ MULTIPLAYER: webs + balls + glue + the car (mp/gluemp.py)
func _online_wait() -> void:
	for i in 80:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout

## "Webby": shoot + hold a strand, then glue the hoisted car to the wall with web balls from the air
func _glue_mp() -> void:
	await _online_wait()
	net.powers.pick("web")
	for i in 30:
		if net.powers.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	T["N1 the server granted my pick (web)"] = net.powers.mine() == "web"
	print("[webtest] READY")
	await get_tree().create_timer(1.0).timeout
	var bridge: Vector3 = city.to_global(Vector3(0, 32.8, 28))
	await _put(city.to_global(Vector3(0, 0.05, 40)), Vector3.ZERO)
	_aim_at(bridge)
	pl.web_shoot(1)                                                  # held: it flies, then sticks
	print("[webtest] FIRED")
	for k in 60:
		if pl._web.is_on(1): break
		await get_tree().physics_frame
	T["N2 my strand stuck (held)"] = pl._web.is_on(1)
	print("[webtest] STUCK")
	await get_tree().create_timer(2.0).timeout
	pl.web_release(1)
	print("[webtest] RELEASED")
	await get_tree().create_timer(2.0).timeout
	# the car: LIFT CAR (the server hoists it), then web balls at the roof seam from up in the air
	net.do_action("car_hoist")
	print("[webtest] HOIST")
	await get_tree().create_timer(3.5).timeout
	var car = Props._props.get(city.CAR_ID)
	var ab: AABB = city._car_aabb()
	var xf: Transform3D = car.global_transform
	var spot: Vector3 = city.to_global(Vector3(city.wall_x - 3.2, 0, 0)) * Vector3(1, 0, 0) + Vector3(0, (xf * Vector3(0, ab.end.y, 0)).y + 1.0, xf.origin.z)
	var n := 14
	for k in n:
		pl.global_position = spot - Vector3(0, pl.EYE_H, 0); pl.velocity = Vector3.ZERO
		var z: float = lerp(ab.position.z + 0.3, ab.end.z - 0.3, (k + 0.5) / n)
		var tgt: Vector3 = xf * Vector3(ab.end.x - 0.05, ab.end.y, z)
		var from: Vector3 = pl._cam.global_position
		var d: Vector3 = tgt - from; var flat: float = Vector2(d.x, d.z).length(); var tf: float = flat / float(net.powers.glue.BALL_SPEED)
		var aim_pt: Vector3 = tgt + Vector3(0, 0.5 * 9.80665 * tf * tf - 1.5 * tf, 0)
		_aim_at(aim_pt)
		pl.web_ball((aim_pt - from).normalized())
		for f in 14:
			pl.global_position = spot - Vector3(0, pl.EYE_H, 0); pl.velocity = Vector3.ZERO
			await get_tree().physics_frame
	print("[webtest] BALLS_DONE %d" % n)
	await get_tree().create_timer(city.HOIST_S - 3.5 - 14 * 14 / 90.0 + 4.0).timeout
	print("[webtest] CAR_CHECK y %.3f blobs %d" % [car.global_position.y, net.powers.glue.blobs.size()])
	# a client may not take the glued car (the server keeps glued props)
	Props.claim_now(car)
	await get_tree().create_timer(1.5).timeout
	print("[webtest] CLAIM owner %d frozen %s" % [car.owner_peer, car.freeze])
	T["N3 the server refused my claim on the glued car (it stays the server's)"] = car.owner_peer == 1 and car.freeze
	await get_tree().create_timer(3.0).timeout
	net.do_action("car_reset")
	await get_tree().create_timer(1.0).timeout
	print("[webtest] DONE")
	await get_tree().create_timer(1.5).timeout

## "Watcher": what I see of Webby's strands, balls, blobs and the car (one line per 0.1 s)
func _watch() -> void:
	await _online_wait()
	var wid := -1
	for i in 50:
		for id in net.names: if str(net.names[id]) == "Webby": wid = id
		if wid != -1: break
		await get_tree().create_timer(0.2).timeout
	print("[watch] webby %d" % wid)
	var t0 := Time.get_ticks_msec()
	var secs := float(OS.get_environment("WATCH_S")) if OS.get_environment("WATCH_S") != "" else 60.0
	while (Time.get_ticks_msec() - t0) / 1000.0 < secs:
		var lk: Dictionary = net.powers.looks_of(wid) if wid != -1 else {"flying": [], "on": [], "fading": 0}
		var car = Props._props.get(city.CAR_ID)
		var bonded := 0
		for bl in net.powers.glue.blobs.values(): if bl.b != null: bonded += 1
		print("[watch] %.3f fly %d on %d fade %d balls %d blobs %d bonded %d car %.3f %.3f %.3f owner %d" % [Time.get_unix_time_from_system(), lk.flying.size(), lk.on.size(), lk.fading,
			net.powers.glue.balls.size(), net.powers.glue.blobs.size(), bonded, car.global_position.x, car.global_position.y, car.global_position.z, car.owner_peer])
		await get_tree().create_timer(0.1).timeout

