extends Node
## TESTS for POWERS + WEB SLINGING + THE CITY (10-25). Run through Net's self test (an offline desktop client):
##   --nettest=web       offline: power gate, city layout, a real swing (rope never stretches, energy kept, fling + landing
##                       further than a plain fall), aim assist, misses, reel, two webs, slack rope, the mouse/Space input
##                       path, the course (real body through the rings), the gates
##   --nettest=webswing  online: pick the web power (the server confirms), then swing down the avenue (others watch)
##   --nettest=webmany   offline (DK-60, Zeke VR 11-08 "lag after shooting many webs"): fire 200 web balls + 200 loose strands
##                       at a wall and crates → per-player caps, bounded nodes, the webs' own CPU per frame stops growing past
##                       the caps (after 60 vs after 200), everything freed
##                       after they dissolve (harness webmany.py)
##   --nettest=webflycar online (11-01): wait for a flying car parked on its pad, stand beside it, web it and ride it off
##                       ([cartruth] lines = my anchor every step); then a cheat: a web claimed on a car far out of reach
## Prints "[webtest] PASS|FAIL <name>" + "[webtest] info …" lines (harness powers.py / mp/webmp.py collect them).
const WebSling := preload("res://scripts/web_sling.gd")
var TUNE = preload("res://scripts/web_tuning.gd").get_tuning()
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
	if which == "web": await _offline(); await _rescue_desktop(); await _ground_no_tug(); await _downtown_tests()
	elif which == "webswing": await _online_swing()
	elif which == "webflycar": await _online_flycar()
	elif which == "webvr": await _vr_rig()
	elif which == "webglue": await _glue()
	elif which == "webglue_mp": await _glue_mp()
	elif which == "webmany": await _many()
	elif which == "webwatch": await _watch()
	for line in info: print("[webtest] info ", line)
	for k in T: print("[webtest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _put(at: Vector3, v := Vector3.ZERO, face := Vector3.ZERO) -> void:
	pl._web.release_all(Vector3.ZERO)
	pl.global_position = at; pl.velocity = v
	if net._pose_trace: print("[webtest] PUT %.4f %.4f %.1f %.1f %.1f" % [net.sim_t, Time.get_unix_time_from_system(), at.x, at.y, at.z])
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
var _truth_w0 := -1.0; var _truth_s0 := 0.0
func _physics_process(_d: float) -> void:
	if not _truth_on: return
	# (bug pass 6) stamped on the SIMULATION clock (Net.sim_t, the same one my poses carry), anchored to the wall clock at the
	# first line: a frame that runs 2–4 catch-up ticks used to stamp them all with ~one wall time (pairs 1 ms apart, 0.2 m apart)
	if _truth_w0 < 0.0: _truth_w0 = Time.get_unix_time_from_system(); _truth_s0 = Net.sim_t
	print("[truth] %.6f %.4f %.4f %.4f %.6f" % [_truth_w0 + (Net.sim_t - _truth_s0), pl._cam.global_position.x, pl._cam.global_position.y, pl._cam.global_position.z, Net.sim_t])   # (bugpass2) + my raw sim clock
var swing_tag := ""                      ## online: printed the moment a swing starts (the watchers start tracking then)
func _swing(start: Vector3, v0: Vector3, target: Vector3, release_when: Callable, max_s := 6.0) -> Dictionary:
	await _put(start, v0)
	if swing_tag != "": print("[webtest] SWING_START " + swing_tag); _truth_on = OS.get_environment("IRIS_WEB_TRUTH") != ""; _truth_w0 = -1.0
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
	var ob = null                                                 # (10-29) the menu's in-panel Dropdown (was an OptionButton)
	for c in page.find_children("*", "Button", true, false): if c.has_method("get_item_text"): ob = c; break
	var wi := -1
	for i in ob.item_count: if ob.get_item_text(i) == "Web slinging": wi = i
	ob.select(wi); ob.item_selected.emit(wi)
	T["P2 Settings ▸ Powers ▸ Web slinging gives it"] = net.powers.mine() == "web" and str(Settings.get_value("powers", "power")) == "web"
	menu.queue_free()
	# ---- C1 the city
	var d: Dictionary = city.describe()
	info.append("city: %s" % d)
	T["C1 a real skyline (≥30 towers, tallest ≥50 m)"] = d.towers >= 30 and d.tallest_m >= 50.0
	T["C2 every rooftop (+25 m of swinging) inside the pose limit (PosePack.MAX_RANGE %.0f m)" % PosePack.MAX_RANGE] = d.farthest_reach_m < PosePack.MAX_RANGE - 5.0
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
	var want: float = WebSling.fling_speed(float(TUNE.pull_dead_mps) + 0.2 + charge * 3.2)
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

## --nettest=webflycar (11-01, Zeke "hitch a ride"): the REAL shared clock (no t_add — every peer + the server must agree)
func _online_flycar() -> void:
	const Kit := preload("res://scripts/city_kit.gd")
	for i in 60:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout
	net.powers.pick("web")
	for i in 30:
		if net.powers.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	T["F0 the server granted my pick (web)"] = net.powers.mine() == "web"
	var big = city.get("big")
	for i in 900:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big")
	var sl = big.get("skylanes") if big else null
	if sl == null: T["F0 the pad network exists here"] = false; print("[webtest] DONE"); return
	print("[webtest] READY")
	# a car parked with 4–7 s of its dwell left (one comes along every ~lap/7 s) — so the 16 s ride is mostly FLYING
	var k := -1
	for i in 600:
		for c in sl.cars.size():
			var ph: Array = sl.phase_of(c, Kit.now())
			if float(ph[1]) > sl.DWELL - 7.0 and float(ph[1]) < sl.DWELL - 4.0: k = c; break
		if k >= 0: break
		await get_tree().create_timer(0.2).timeout
	if k < 0: T["F0 a car parked within 2 min"] = false; print("[webtest] DONE"); return
	var pd: Dictionary = sl.pads[sl.parked_on(k, Kit.now())]
	var cx: Transform3D = sl.car_world(k)
	await _put(city.to_global(pd.top) + cx.basis.x.normalized() * minf(4.4, float(pd.r) - 0.6) + Vector3(0, 0.05, 0))
	await get_tree().create_timer(1.0).timeout                      # (the server hears where I am now)
	var aim: Vector3 = sl.car_world(k) * Vector3(0, float(sl.MODELS[sl.cars[k].model][2]) * 0.8, 0) - pl._cam.global_position
	pl.web_shoot(1, aim.normalized(), true)
	var w = pl._web.webs[1]
	T["F0 my web stuck to the parked car"] = w != null and w.body == sl.cars[k].body
	print("[webtest] CAR_WEB %d %s" % [k, sl.cars[k].model])
	# (skycode-1111) + the leg's column-top HOLD (Sky Code rule 6.3: the car hovers there before it joins the street) — 16 s of FLYING as before
	var hold_ms := int(1000.0 * float(sl.legs[int(sl.phase_of(k, Kit.now())[0])].get("hold", 0.0)))
	var t_end := Time.get_ticks_msec() + 16000 + hold_ms
	while Time.get_ticks_msec() < t_end:
		await get_tree().physics_frame
		var ww = pl._web.webs[1]
		if ww == null: break
		var a: Vector3 = ww.anchor
		print("[cartruth] %.4f %.3f %.3f %.3f" % [Time.get_unix_time_from_system(), a.x, a.y, a.z])
	T["F0 my web held the whole ride (16 s)"] = pl._web.webs[1] != null
	print("[webtest] CAR_RIDDEN")
	pl.web_release(1)
	await get_tree().create_timer(1.5).timeout
	# CHEAT: a web the server accepts as a point (in reach), then claimed to be ON a car that is far from me
	var far_k := -1
	for c in sl.cars.size():
		if sl.car_world(c).origin.distance_to(pl.global_position) > 120.0: far_k = c; break
	var here: Vector3 = pl.global_position + Vector3(0, 8, 0)
	net.powers._web_up.rpc_id(1, 0, true, here)
	net.powers._web_prop_up.rpc_id(1, 0, "car:%d" % far_k, Vector3(0, 0.5, 0))
	print("[webtest] CHEAT_CAR %d %.3f %.3f %.3f" % [far_k, here.x, here.y, here.z])
	await get_tree().create_timer(3.0).timeout
	net.powers._web_up.rpc_id(1, 0, false, Vector3.ZERO)
	print("[webtest] DONE")
	await get_tree().create_timer(1.0).timeout

## --nettest=webvr: the REAL VR rig (rig_xr.gd + XR Tools PlayerBody + power_web_vr.gd) in the offline world, no headset:
## controllers posed by hand, the trigger/grip fed through power_web_vr.test_input. Swing under the sky bridge.
func _vr_rig() -> void:
	await get_tree().create_timer(1.0).timeout
	Settings.set_value("powers", "power", "web")
	var rig := XROrigin3D.new(); rig.set_script(load("res://scripts/rig_xr.gd"))
	rig.set("floor_prompt_auto", false)   # (i7bc_1117) the once-per-session FLOOR PROMPT (7B) counts as calibrating = no casting for its 10 s: a test driver turns it off, as the xr probe does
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
		# (grabfix-1108) the web leaves along the VISIBLE hand (palm · R_x(-PALM_TILT)) — no palm tracking here, so give the rig
		# the palm whose muzzle points at the bridge (undo the tilt), else the muzzle sits on the rest palm and ignores this aim
		rig.test_palm[1] = Transform3D(Basis.looking_at((bridge - hp).normalized(), Vector3.UP) * Basis(Vector3.RIGHT, deg_to_rad(preload("res://scripts/avatar_body.gd").PALM_TILT)), hp)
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
	# ---- FLIGHT in VR: A in the air (jump = right A) = fly; a FIST punched out = fly that way (reach = speed); open = hover
	Settings.set_value("powers", "power", "flight")
	rig.body.teleport(Transform3D(Basis(), city.to_global(Vector3(0, 8, 50)))); rig.body.velocity = Vector3.ZERO
	await _frames(3)
	pw.test_input[1]["ax"] = true; await _frames(2); pw.test_input[1]["ax"] = false; await _frames(4)   # ONE press in the air (Zeke 10-26)
	T["V12 A in the air = flying"] = pw.fly.flying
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
	await _rescue_vr(rig)
	await _grab_memory_vr(rig)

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
	var to_cam: Vector3 = pl._cam.global_position - c3.global_position; to_cam.y = 0.0
	_aim_at(c3.global_position + Vector3(0, -0.135, 0) + to_cam.normalized() * 0.15)   # the seam at its base (a ball flies straight now)
	var balls0: int = glue.stats.balls; var bonds0: int = glue.stats.bonds
	# (fixland9a-1124) the web ball is the POWER KEY held + the web_ball key (mmb8f-1122, Zeke "web ball → MMB + click"); this
	# check sent a bare middle click — after mmb8f that only presses/releases the power key ⇒ "thrown 0". Drive the BINDINGS
	# (Keybinds), never a hard-coded button, so a rebind can't stale it again.
	pl._capture(true); pl._captured = true
	var pk := _bind_event("power_key", true); var wb := _bind_event("web_ball", true)
	var chord_ok := pk != null and wb != null and Keybinds.is_event("power_key", pk) and Keybinds.is_event("web_ball", wb)
	if chord_ok:
		pl._unhandled_input(pk)                                           # hold the power key…
		pl._unhandled_input(wb); pl._unhandled_input(_bind_event("web_ball", false))   # …click the ball key (fires on release)
		pl._unhandled_input(_bind_event("power_key", false))
	await _wait_s(1.0)
	var on_c3: bool = glue.glue_count(c3) >= 1
	var p0: Vector3 = c3.global_position
	c3.apply_central_impulse(Vector3(1, 0, 0) * c3.mass * 1.5)          # a shove that would slide it ~0.3 m
	await _wait_s(1.0)
	info.append("ball (%s+%s, chord %s): thrown %d, bonds +%d, crate glued %s, shoved → moved %.3f m" % [Keybinds.pkey(), Keybinds.key1("web_ball"), chord_ok, glue.stats.balls - balls0, glue.stats.bonds - bonds0, on_c3, c3.global_position.distance_to(p0)])
	T["G4 the power key + the web-ball key (MMB + click) throws a web ball; it glues the crate to the ground (a shove doesn't move it)"] = chord_ok and glue.stats.balls == balls0 + 1 and on_c3 and c3.global_position.distance_to(p0) < 0.05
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
	for n in [6, 8, 9, 10, 11, 12, 13, 16]:
		var r: Dictionary = await _car_trial(n, "roof")
		rows.append(r)
	var rows2 := []
	for n in [12, 18]:
		rows2.append(await _car_trial(n, "grid"))
	var held := rows.filter(func(r): return r.held).map(func(r): return r.n)
	var thr: int = held.min() if not held.is_empty() else -1
	var below_fail := rows.filter(func(r): return r.n < thr).all(func(r): return not r.held)
	var above_hold := rows.filter(func(r): return r.n >= thr).all(func(r): return r.held)
	info.append("car strength (blob S = %.0f N, roof seam): %s" % [float(TUNE.blob_strength_n), rows.map(func(r): return "%d→%s(drop %.2f m, peak use %.2f)" % [r.n, "HOLDS" if r.held else "falls", r.drop, r.util])])
	info.append("car strength (grid over the side): %s" % [rows2.map(func(r): return "%d→%s(bonded %d, drop %.2f m)" % [r.n, "HOLDS" if r.held else "falls", r.bonded, r.drop])])
	info.append("car threshold %d blobs" % thr)
	# (bugpass-1101) the band comes from THIS car's statics, not a fixed 11–14 (that was the toy car's): _car_statics() predicts
	# each count's blob use from the box, the COM, the gap and the glue's spring law; the measured threshold must be the
	# model's n* (±1: a count within ~5 % of the line is a coin flip on a dynamic release), clear counts must agree
	var cm: Dictionary = _car_statics(car, rows[0].gap)
	var nstar: int = -1
	for n in range(1, 41):
		if _car_use(cm, n) <= 1.0: nstar = n; break
	var clear_ok := rows.all(func(r): return (r.held if _car_use(cm, r.n) < 0.95 else (not r.held if _car_use(cm, r.n) > 1.05 else true)))
	var agree := rows.filter(func(r): return r.held).all(func(r): return abs(r.util - _car_use(cm, r.n)) <= 0.08)
	info.append("car statics: box %.2f × %.2f m, COM %.2f m in from the wall side, gap %.3f m, μ %.2f (car %.2f, wall %s %.2f) ⇒ model use %s ⇒ n* %d (measured %d)" % [cm.w, cm.h, cm.d, cm.gap, cm.mu, cm.mu_car, cm.wall, cm.mu_wall,
		rows.map(func(r): return "%d:%.2f" % [r.n, _car_use(cm, r.n)]), nstar, thr])
	T["G6 a 1300 kg car on a wall: the threshold is the statics model's n* for this car (±1), clear counts fall/hold as it says, held counts' blob use within 0.08 of it"] = \
		thr > 0 and nstar > 0 and abs(thr - nstar) <= 1 and below_fail and above_hold and clear_ok and agree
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
	var want: float = WebSling.fling_speed(float(TUNE.pull_dead_mps) + 0.2 + 0.6 * 3.2)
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
	info.append("line strength %.0f N: %s ([kg, snapped, peak tension N])" % [float(TUNE.line_strength_n), snapped])
	T["G8 a swing line holds a person (80 kg) but snaps past its strength (500 kg)"] = not snapped[0][1] and snapped[1][1]
	await _spec_tests()

## ---- SPEC 10-25 (Zeke + Vale) authority-side checks: constructed strands, fraying, reinforcement, the 10 s loose strand,
## ball flight, sizes, tear + residue, flails
func _spec_tests() -> void:
	var glue = net.powers.glue; var st = net.powers.strands
	var bridge_body: Node3D = null
	var space := get_viewport().world_3d.direct_space_state
	var under: Vector3 = city.to_global(Vector3(-3, 30, 28))
	var hq := space.intersect_ray(PhysicsRayQueryParameters3D.create(under, under + Vector3.UP * 8.0, Layers.WORLD))
	var top: Vector3 = hq.position if not hq.is_empty() else under + Vector3.UP * 2.8
	bridge_body = hq.collider if not hq.is_empty() else null
	await _put(city.to_global(Vector3(-3, 0.05, 60)), Vector3.ZERO)
	# S1 a tied strand from the sky bridge holds a crate: tension = its weight, near-inextensible
	var c := _crate("st_c1", top + Vector3(0, -6.0, 0), 0.3)
	await _frames(3)
	st.tie(bridge_body, top, c, c.global_position + Vector3(0, 0.15, 0))
	await _wait_s(4.0)
	var B = st.built.values()[0] if st.built.size() > 0 else null
	var w: float = c.mass * Strength.G
	var stretch: float = top.distance_to(c.global_position + Vector3(0, 0.15, 0)) - float(B.rest) if B else -1.0
	info.append("tied strand: %.1f kg crate hangs, tension %.0f N (weight %.0f N), stretch %.3f m, damage %.3f" % [c.mass, float(B.tension) if B else -1.0, w, stretch, float(B.damage) if B else -1.0])
	T["S1 a strand tied from the bridge to a crate holds it: tension ≈ its weight (±10 %), stretch < 3 cm, no damage"] = B != null and abs(float(B.tension) - w) < w * 0.1 and stretch < 0.03 and float(B.damage) == 0.0
	for id in st.built.keys(): st._remove_built(id, "dissolved")
	c.queue_free(); Props.unregister("st_c1")
	# S2 overload FRAYS a strand for good, then it SNAPS (and the crate falls); S3 two strands share it and hold
	var heavy_kg := 0.8 * float(TUNE.line_strength_n) / Strength.G          # 80 % of one strand's strength
	for n in [1, 2]:
		var hc := _crate("st_h%d" % n, top + Vector3(0, -6.0, 0), 0.3, "stone")
		await _frames(2)
		hc.mass = heavy_kg
		for k in n: st.tie(bridge_body, top + Vector3(0.1 * k - 0.05 * (n - 1), 0, 0), hc, hc.global_position + Vector3(0.1 * k - 0.05 * (n - 1), 0.15, 0))
		var snaps0: int = st.stats.snaps; var dmg := []; var y0: float = hc.global_position.y
		for k in 8:
			await _wait_s(0.5)
			var dm := 0.0
			for B2 in st.built.values(): dm = max(dm, float(B2.damage))
			dmg.append(snappedf(dm, 0.001))
		var fell: bool = y0 - hc.global_position.y > 1.0
		info.append("%d strand(s) under %.0f kg (80 %% of one strand): damage over 4 s %s, snapped %d, fell %s" % [n, heavy_kg, dmg, st.stats.snaps - snaps0, fell])
		if n == 1: T["S2 one strand at 80 % of its strength FRAYS (damage only grows) and then SNAPS — the load falls"] = dmg[0] > 0.0 and st.stats.snaps > snaps0 and fell
		else: T["S3 two strands share the same load: no fraying, it holds (reinforcing distributes load)"] = st.stats.snaps == snaps0 and not fell and dmg.max() == 0.0
		for id in st.built.keys(): st._remove_built(id, "dissolved")
		hc.queue_free(); Props.unregister("st_h%d" % n)
	# S4 the LOOSE strand: hangs 10 s; grabbed at 9 s = the clock pauses; released = a fresh 10 s
	var a_pt: Vector3 = top
	var lid: String = st.add_loose({"anchor": a_pt, "body": bridge_body, "local": a_pt, "len": 20.0, "from": a_pt + Vector3(5, -5, 0), "vel": Vector3.ZERO})
	await _wait_s(9.0)
	var alive9: bool = st.loose.has(lid)
	st.grab_loose(lid, a_pt)
	await _wait_s(3.0)
	var paused: bool = st.loose.has(lid) and float(st.loose[lid].t_left) > 0.5
	st.release_loose(lid, {"len": 20.0, "from": a_pt + Vector3(0, -20, 0)})
	var fresh: float = float(st.loose[lid].t_left) if st.loose.has(lid) else -1.0
	await _wait_s(9.5)
	var alive_after: bool = st.loose.has(lid)
	await _wait_s(1.0)
	var gone: bool = not st.loose.has(lid)
	var end_y: float = -1.0
	info.append("loose strand: alive at 9 s %s, held 3 s → still there %s, released → %.1f s left, alive 9.5 s later %s, gone at 10.5 s %s" % [alive9, paused, fresh, alive_after, gone])
	T["S4 a let-go strand hangs 10 s; grabbing pauses it; each release restarts a full 10 s; then it's gone"] = alive9 and paused and abs(fresh - float(TUNE.loose_life_s)) < 0.05 and alive_after and gone
	# S5 web BALLS fly straight (no drop), speed from the aim distance, they carry my velocity, their impact is capped
	var wall_pt: Vector3 = city.to_global(Vector3(city.wall_x, 2.0, 10.0))
	var res := []
	for dist in [8.0, 24.0]:
		var org: Vector3 = wall_pt - Vector3(dist, 0, 0)
		var n0: int = glue.blobs.size()
		var v: Vector3 = glue.fire_ball(org, Vector3.RIGHT, Vector3.ZERO, null)
		await _wait_s(dist / max(v.length(), 1.0) + 0.3)
		var hit_y := -99.0
		for bl in glue.blobs.values():
			if bl.residue or not is_instance_valid(bl.a): continue
			var at: Vector3 = bl.a.global_transform * (bl.a_local as Vector3)
			if abs(at.x - wall_pt.x) < 0.05 and abs(at.z - wall_pt.z) < 0.5: hit_y = at.y
		res.append([dist, snappedf(v.length(), 0.1), snappedf(hit_y - wall_pt.y, 0.001)])
		for id in glue.blobs.keys(): glue._remove(id, "test")
	var vs: Vector3 = glue.fire_ball(wall_pt - Vector3(12, 0, 0), Vector3.RIGHT, Vector3(0, 0, 5.0), null)
	info.append("balls: [dist m, launch m/s, drop at the wall m] %s; with me moving 5 m/s sideways the ball's velocity %s" % [res, vs])
	T["S5 balls fly STRAIGHT (no drop) and faster for farther aims (consistent arrival)"] = abs(res[0][2]) < 0.02 and abs(res[1][2]) < 0.02 and res[1][1] > res[0][1] * 1.8
	T["S5b a ball carries my own velocity (swing drift)"] = abs(vs.z - 5.0) < 0.01
	await _put(city.to_global(Vector3(-5.5, 0.05, 80)), Vector3.ZERO)       # (out of the shot's path)
	var lc := _crate("st_light", city.to_global(Vector3(-4.6, 0.12, 40)), 0.2)   # (a lane clear of the earlier crates)
	await _wait_s(1.0)
	var imp_hits := []
	for dist in [6.0, 30.0]:
		lc.global_position = city.to_global(Vector3(-4.6, 0.11, 40)); lc.linear_velocity = Vector3.ZERO; lc.angular_velocity = Vector3.ZERO
		await _wait_s(0.5)
		glue.stats.last_impact = 0.0
		glue.fire_ball(lc.global_position + city.global_basis * Vector3(0, 0, dist), city.global_basis * Vector3(0, 0, -1), Vector3.ZERO, null)   # down the clear avenue
		await _wait_s(1.2)
		imp_hits.append([dist, snappedf(float(glue.stats.get("last_impact", 0.0)), 0.001)])
		for id in glue.blobs.keys(): glue._remove(id, "test")
	info.append("impact impulse on a crate [dist, N·s]: %s (cap %.1f)" % [imp_hits, float(TUNE.impact_cap_ns)])
	T["S5c a far (60 m/s) shot hits no harder than the impact cap (a near one is below it)"] = abs(imp_hits[1][1] - float(TUNE.impact_cap_ns)) < 0.01 and imp_hits[0][1] < float(TUNE.impact_cap_ns)
	lc.queue_free(); Props.unregister("st_light")
	# S6 SIZES: a large / XL ball = more material spread over more contact links (more total strength)
	var sizes := []
	for sz in [0, 1, 2]:
		var gc := _crate("st_sz%d" % sz, city.to_global(Vector3(-6 - sz * 2.0, 0.26, 30)), 0.5)
		await _wait_s(1.0)
		var b0: int = glue.stats.blobs
		glue._splat(gc, gc.global_position + Vector3(0, -0.24, 0.25), Vector3(0, 0, 1), Vector3.ZERO, sz, "sticky")
		await _frames(3)
		var cap := 0.0; var links := 0
		for bl in glue.blobs.values():
			if bl.b != null and (bl.a == gc or bl.b == gc) and not bl.residue: cap += float(bl.strength); links += 1
		sizes.append([sz, glue.stats.blobs - b0, links, snappedf(cap, 1.0)])
	info.append("ball sizes [size, blobs, bonded links, total N]: %s" % [sizes])
	T["S6 larger balls = more contact links + more total capacity (normal < large < XL)"] = sizes[0][3] < sizes[1][3] and sizes[1][3] < sizes[2][3] and sizes[2][2] > sizes[0][2]
	for sz in [0, 1, 2]: Props._props["st_sz%d" % sz].queue_free(); Props.unregister("st_sz%d" % sz)
	for id in glue.blobs.keys(): glue._remove(id, "test")
	# S7 sticky glue binds two touching spheres; pulling them apart TEARS it and leaves residue on BOTH
	var s1 := RigidBody3D.new(); s1.set_script(load("res://scripts/prop.gd")); s1.prop_id = "st_s1"; s1.shape_kind = "sphere"; s1.size = Vector3(0.15, 0, 0)
	s1.position = city.to_global(Vector3(-3, 0.12, 48)); net.world.add_child(s1); Props.register(s1)
	var s2 := RigidBody3D.new(); s2.set_script(load("res://scripts/prop.gd")); s2.prop_id = "st_s2"; s2.shape_kind = "sphere"; s2.size = Vector3(0.15, 0, 0)
	s2.position = city.to_global(Vector3(-2.695, 0.12, 48)); net.world.add_child(s2); Props.register(s2)
	await _wait_s(1.0)
	glue.add_blob(s1, s1.global_position + (s2.global_position - s1.global_position).normalized() * 0.15, (s2.global_position - s1.global_position).normalized())
	await _frames(2)
	var bound: int = glue.glue_count(s1, s2)
	s2.apply_central_impulse(Vector3(1, 0, 0) * s2.mass * 0.8)            # a gentle tug: still bound
	await _wait_s(0.6)
	var still: int = glue.glue_count(s1, s2)
	var r0: int = int(glue.stats.get("residues", 0))
	s2.apply_central_impulse(Vector3(1, 0.3, 0) * s2.mass * 40.0)          # a hard yank: tears
	await _wait_s(0.6)
	var torn: bool = glue.glue_count(s1, s2) == 0
	var resid: int = int(glue.stats.get("residues", 0)) - r0
	info.append("spheres: bound %d, after a tug %d, after a yank torn %s, residues %d" % [bound, still, torn, resid])
	T["S7 sticky web binds two touching spheres; a hard pull TEARS it, leaving residue on both"] = bound == 1 and still == 1 and torn and resid == 2
	s1.queue_free(); s2.queue_free(); Props.unregister("st_s1"); Props.unregister("st_s2")
	# S8 the same web on a WOODEN vs a METAL sphere: same pull, very different motion (mass); let go = it flies on (tangent)
	var flail := []
	for m in ["wood", "metal"]:
		var sp := RigidBody3D.new(); sp.set_script(load("res://scripts/prop.gd")); sp.prop_id = "st_f_" + m; sp.shape_kind = "sphere"; sp.size = Vector3(0.15, 0, 0); sp.material_name = m
		sp.position = city.to_global(Vector3(-3, 0.16, 50)); net.world.add_child(sp); Props.register(sp)
		await _put(city.to_global(Vector3(-3, 0.05, 56)), Vector3.ZERO)
		await _wait_s(0.8)
		_aim_at(sp.global_position)
		pl.web_shoot(1, Vector3.ZERO, true)
		var on: bool = pl._web.anchor_body(1) == sp
		pl.velocity = pl._web.yank(1, 0.5, _chest(), pl.velocity)
		await get_tree().physics_frame
		var sv: float = sp.linear_velocity.length()
		pl.web_release(1)
		await _wait_s(0.1)
		flail.append([m, snappedf(sp.mass, 0.01), on, snappedf(sv, 0.01), snappedf(sp.linear_velocity.length(), 0.01)])
		sp.queue_free(); Props.unregister("st_f_" + m)
		await _wait_s(0.3)
	info.append("flail [material, kg, webbed, speed after the pull, 0.1 s after letting go]: %s" % [flail])
	T["S8 same web logic, different mass: the wooden sphere comes much faster than the metal one; let go = it keeps flying"] = flail[0][2] and flail[1][2] and flail[0][3] > flail[1][3] * 2.0 and flail[0][4] > 1.0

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
	var gap: float = city.to_global(Vector3(city.wall_x, 0, 0)).x - (car.global_transform * Vector3(ab.end.x, 0, 0)).x   # (as G5 measures it)
	city._hoist_t = -1.0                                              # the hoist lets go
	var util := 0.0; var t := 0.0
	while t < 6.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		for d in glue.describe(): util = max(util, float(d.util))
	var drop: float = y0 - car.global_position.y
	return {"n": n, "bonded": bonded, "held": drop < 0.25 and glue.glue_count(car) > 0, "drop": snappedf(drop, 0.01), "util": snappedf(util, 0.01), "gap": gap}

## (bugpass-1101) THE CAR ON THE WALL BY ITS ROOF SEAM — quasi-static, small angles, a frictionless wall (the conservative
## case: friction at the foot would only take load off the glue). n blobs at the roof seam, inset e from the wall side, each a
## spring (linear k = S/s, twist k_θ = S·L/θ_T — web_glue.gd). Let go, the car's foot closes the gap g and it leans out by θ
## about that foot (the pivot P): the blobs stretch X = θ·h − g sideways + δ down, and all twist by θ. The foot presses the
## wall with N = n·k·X and SLIDES down it as the glue stretches ⇒ wall friction μN carries part of the weight (μ = √(μ_car·μ_wall),
## Jolt's combine; a frictionless wall — μ 0 — would put ~0.3 more use on every blob, measured 11-01).
##   moments about P:  m·g·d = n·(k·h·X + k·e·δ + k_θ·θ)      (d = COM in from the wall side, h = seam height above P; e·δ ≈ 0)
##   ⇒ with W = mg/(nS):  X·(h/s + L/(θ_T·h)) = W·(d − e) − g·L/(θ_T·h);   down: δ/s = W − μ·X/s
##   one blob's use (web_glue's break law)  u = √((X/s)² + (δ/s)²) + θ/θ_T,  θ = (X + g)/h  — it holds while u ≤ 1
## The gap term g/(θ_T·h) is a FLOOR every count pays (the twist of the lean) — why 3 cm pried the real sedan off (10-31).
func _car_statics(car: RigidBody3D, gap: float) -> Dictionary:
	var ab: AABB = city._car_aabb()
	var st := PhysicsServer3D.body_get_direct_state(car.get_rid())
	var com_local: Vector3 = car.global_basis.inverse() * st.center_of_mass
	var glue = net.powers.glue
	var q := PhysicsRayQueryParameters3D.create(car.global_transform * ab.get_center(), car.global_transform * (ab.get_center() + Vector3(ab.size.x * 0.5 + 0.3, 0, 0)))
	q.exclude = [car.get_rid()]
	var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
	var mw: float = hit.collider.physics_material_override.friction if not hit.is_empty() and hit.collider is StaticBody3D and hit.collider.physics_material_override else 1.0
	var mc: float = car.physics_material_override.friction if car.physics_material_override else 1.0
	return {"m": car.mass, "S": float(TUNE.blob_strength_n), "s": float(TUNE.sticky_stretch_m), "L": glue.BLOB_LEVER, "tt": glue.TWIST_AT_T,
		"w": ab.size.x, "h": ab.size.y, "d": ab.end.x - com_local.x, "e": 0.02, "gap": max(gap, 0.0), "mu": sqrt(mw * mc), "mu_car": mc, "mu_wall": mw,
		"wall": str(hit.collider.name) if not hit.is_empty() else "none"}

func _car_use(c: Dictionary, n: int) -> float:
	var W: float = c.m * Strength.G / (n * c.S)
	var X: float = (W * (c.d - c.e) - c.gap * c.L / (c.tt * c.h)) / (c.h / c.s + c.L / (c.tt * c.h))
	X = max(X, -c.gap)                                                  # (never leans INTO the wall)
	var V: float = max(W - c.mu * max(X, 0.0) / c.s, 0.0)
	return sqrt(pow(X / c.s, 2) + V * V) + (X + c.gap) / c.h / c.tt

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
	var gaps := [Time.get_ticks_msec(), 0, 0]                          # (bugpass-1101) [last frame, longest gap ms, its offset ms]
	var t_put := Time.get_ticks_msec()
	var watch_gap := func():
		var now := Time.get_ticks_msec()
		if now - gaps[0] > gaps[1]: gaps[1] = now - gaps[0]; gaps[2] = gaps[0] - t_put
		gaps[0] = now
	get_tree().process_frame.connect(watch_gap)
	await _put(city.to_global(Vector3(0, 0.05, 40)), Vector3.ZERO)
	# (netsafe-1106, M5) _put is a teleport the SERVER didn't order (a test hop): the server trusts my new place only after it held
	# steady Net.HEAD_ACCEPT_S — a web fired before that waits on the server and flies late on everyone else's screen (G2 saw
	# no flight). Real teleports (Destinations, seats) are passed at once; this G2 is about the strand, so let the hop be trusted.
	if net.online(): await get_tree().create_timer(net.HEAD_ACCEPT_S + 0.3).timeout
	_aim_at(bridge)
	pl.web_shoot(1)                                                  # held: it flies, then sticks
	print("[webtest] FIRED")
	get_tree().create_timer(2.0).timeout.connect(func():
		get_tree().process_frame.disconnect(watch_gap)
		print("[webtest] info after the teleport into the city: longest frame %d ms, starting %d ms after the put" % [gaps[1], gaps[2]]))
	for k in 60:
		if pl._web.is_on(1): break
		await get_tree().physics_frame
	T["N2 my strand stuck (held)"] = pl._web.is_on(1)
	print("[webtest] STUCK")
	await get_tree().create_timer(2.0).timeout
	pl.web_release(1)
	print("[webtest] RELEASED")
	await get_tree().create_timer(2.0).timeout
	var st = net.powers.strands                                       # a TIED strand: asked of the server, everyone sees it
	st.tie(null, bridge, null, city.to_global(Vector3(2, 0.0, 28)))
	for k in 30:
		if st.built.size() > 0: break
		await get_tree().create_timer(0.1).timeout
	print("[webtest] TIED %d" % st.built.size())
	await get_tree().create_timer(1.5).timeout
	for id in st.built.keys(): st.dissolve(id)
	await get_tree().create_timer(1.0).timeout
	print("[webtest] UNTIED %d" % st.built.size())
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
		var tgt: Vector3 = xf * Vector3(ab.end.x - 0.025, ab.end.y, z)
		var from: Vector3 = pl._cam.global_position
		_aim_at(tgt)                                               # (balls fly straight: aim right at it)
		pl.web_ball((tgt - from).normalized())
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
	await get_tree().create_timer(14.0).timeout                        # (a late joiner arrives meanwhile: it must get the glue)
	# (mp7a-1117) …and the glue stays on until it HAS arrived (+4 s to watch it): a headless client now boots in ~42 s (main-thread
	# loads under the dummy renderer, ridrace ee54147) — the fixed 14 s reset the car at +26 s, so 'Late' joined 16 s after the glue
	# was gone and mp/gluemp G6 read 0 blobs (red on every regress since 11-14). Glue lives ~2 min; give up waiting after 60 s.
	# +12 s after its name appears: with +4 s the reset landed 0.3 s BEFORE its first watch row (measured).
	var lw := 0.0
	while lw < 60.0 and not net.names.values().has("Late"):
		await get_tree().create_timer(0.5).timeout; lw += 0.5
	print("[webtest] LATE %s after %.1f s more" % ["online" if net.names.values().has("Late") else "NOT online", lw])
	await get_tree().create_timer(12.0).timeout                       # its name shows at admit; its 8 s watch starts ~4 s later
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
		print("[watch] %.3f fly %d on %d fade %d balls %d blobs %d bonded %d car %.3f %.3f %.3f owner %d loose %d built %d" % [Time.get_unix_time_from_system(), lk.flying.size(), lk.on.size(), lk.fading,
			net.powers.glue.balls.size(), net.powers.glue.blobs.size(), bonded, car.global_position.x, car.global_position.y, car.global_position.z, car.owner_peer,
			net.powers.strands.loose.size(), net.powers.strands.built.size()])
		await get_tree().create_timer(0.1).timeout


func _rescue_desktop() -> void:
	var r0: int = net.world.rescues
	var want: Vector3 = net.world.rescue_target(TempleSite.AT + Vector3(30, -40, 30))       # (holes-1105: where I last stood in the temple)
	await _put(TempleSite.AT + Vector3(30, -40, 30), Vector3(0, -30, 0))
	await _frames(6)
	var d: float = pl.global_position.distance_to(want)
	info.append("rescue desktop: rescues %d → %d, now %.2f m from %s (%s), v %.1f" % [r0, net.world.rescues, d, want, net.world.dest_at(want), pl.velocity.length()])
	T["RS1 falling below the world puts the desktop player back on safe ground in the temple"] = net.world.rescues == r0 + 1 and d < 1.5 and net.world.dest_at(want) == "temple"
	# (regfix-1105) the last stood spot right in front of the LUMEN gate (where G1's walk leaves it) is never a rescue spot:
	# landing there walked you through the gate to the city (regress 11-05: rescued 72.64 m away, at the city's arrival)
	var gs: Vector3 = city.TEMPLE_GATE + Vector3(0, 0.03, 0.64)
	net.world.safe_spots.append({"p": gs, "dest": "temple"})
	var w2: Vector3 = net.world.rescue_target(TempleSite.AT + Vector3(30, -40, 30))
	net.world.safe_spots.pop_back()
	info.append("rescue by the gate: spot %s → target %s" % [gs, w2])
	T["RS1b a last spot at the City gate's trigger is skipped (never rescued through the gate)"] = w2.distance_to(gs) > 1.0 and absf(w2.z - city.TEMPLE_GATE.z) > 1.5 and net.world.dest_at(w2) == "temple"

func _rescue_vr(rig) -> void:
	var keep = net.world.player; net.world.player = rig
	var r0: int = net.world.rescues
	var want: Vector3 = net.world.rescue_target(Vector3(0, -40, -120))      # (holes-1105: Lumen's — my last Lumen spot or its gate)
	rig.body.teleport(Transform3D(Basis(), Vector3(0, -40, -120))); rig.body.velocity = Vector3(0, -30, 0)
	await _frames(8)
	var d: float = rig.body.global_position.distance_to(want)
	info.append("rescue vr: rescues %d → %d, body %.2f m from %s (%s)" % [r0, net.world.rescues, d, want, net.world.dest_at(want)])
	T["RS2 falling below Lumen puts the VR rig back on safe ground IN Lumen (webs cut)"] = net.world.rescues == r0 + 1 and d < 1.5 and net.world.dest_at(want) == "city"
	net.world.player = keep

## GM: the left-hand "grab memory" (10-29) — an object APPENDED to XR Tools' grab list without entering its area (quiver /
## trigger-grab / web-catch paths) must not stay grabbable from across the world
func _grab_memory_vr(rig) -> void:
	await _frames(4)
	var far := _crate("gm_crate", rig.body.global_position + Vector3(6, 1, 6))
	await _frames(3)
	var pk = rig._pickup(0)
	pk._object_in_grab_area.append(far)
	await _frames(3)
	var stale: bool = pk._object_in_grab_area.has(far)
	info.append("grab memory: far crate still listed %s, pruned %d" % [stale, rig.grab_memory_pruned])
	T["GM1 a far object pushed into the left hand's grab list is forgotten (no grab-from-across-the-world)"] = not stale and rig.grab_memory_pruned > 0
	far.queue_free(); Props.unregister("gm_crate")

## NT (Zeke 10-29 "standing on the ground the web pendulum wants to pull you in"): a strand shot FROM THE GROUND attaches
## straight at the exact distance — it must not drag a standing player toward the anchor
func _ground_no_tug() -> void:
	Settings.set_value("powers", "power", "web")
	await _put(net.world.SPAWN + Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(0, 2.8, 0))
	await _wait_s(0.6)
	var p0: Vector3 = pl.global_position
	var hit: Dictionary = pl.web_shoot(1, (Vector3(0, 2.8, 0) - _cam_pos()).normalized(), true)
	await _wait_s(1.2)
	var moved: float = Vector2(pl.global_position.x - p0.x, pl.global_position.z - p0.z).length()
	var w = pl._web.webs[1]
	info.append("ground strand: hit %s, attached %s, tug %s, moved %.3f m" % [not hit.is_empty(), w != null, (w.get("tug") if w else null), moved])
	T["NT1 a strand shot while standing attaches with NO tug and doesn't drag me (<0.15 m in 1.2 s)"] = not hit.is_empty() and w != null and float(w.get("tug", 0.0)) == 0.0 and moved < 0.15
	pl._web.release_all(Vector3.ZERO)

func _cam_pos() -> Vector3:
	var c = pl.get("_cam")
	return (c as Node3D).global_position if c else pl.global_position + Vector3(0, 1.6, 0)

## DT (10-29): downtown — narrow alleys between the slim towers, three tunnels you can fly straight through (clear along
## the axis, solid across the walls), all rooftops inside the pose limit (C2 covers the joined list)
func _downtown_tests() -> void:
	var dt = city.get("downtown")
	if dt == null: T["DT0 downtown exists"] = false; return
	await _frames(4)
	var gaps := []
	for i in dt.towers.size():
		for j in range(i + 1, dt.towers.size()):
			var a: Dictionary = dt.towers[i]; var b: Dictionary = dt.towers[j]
			var dx: float = abs(a.c.x - b.c.x) - (a.s.x + b.s.x) * 0.5; var dz: float = abs(a.c.z - b.c.z) - (a.s.z + b.s.z) * 0.5
			if (abs(a.c.z - b.c.z) < 0.5 and dx > 0.0 and dx < 6.0) or (abs(a.c.x - b.c.x) < 0.5 and dz > 0.0 and dz < 6.0): gaps.append(snappedf(max(dx, dz), 0.1))
	var tallest := 0.0
	for tw in dt.towers: tallest = max(tallest, float(tw.s.y))
	info.append("downtown: %d towers, tallest %.0f m, alley widths %s" % [dt.towers.size(), tallest, gaps.slice(0, 6)])
	T["DT1 downtown: ≥15 slim towers with NARROW ALLEYS (2.5–4 m) between them, tallest ≥ 120 m"] = dt.towers.size() >= 15 and not gaps.is_empty() and gaps.all(func(g): return g >= 2.5 and g <= 4.0) and tallest >= 120.0
	var space: PhysicsDirectSpaceState3D = (city as Node3D).get_world_3d().direct_space_state
	var ok_all := true
	for tn in dt.tunnels:
		var b: Basis = tn.basis; var c: Vector3 = city.to_global(tn.centre)
		var ax: Vector3 = (city.global_basis * b.z).normalized(); var side: Vector3 = (city.global_basis * b.x).normalized()
		var half: float = float(tn.length) * 0.5 + 1.0
		var q := PhysicsRayQueryParameters3D.create(c + ax * half, c - ax * half, Layers.WORLD)
		var through: bool = space.intersect_ray(q).is_empty()
		var q2 := PhysicsRayQueryParameters3D.create(c + side * 6.0, c, Layers.WORLD)
		var wall: bool = not space.intersect_ray(q2).is_empty()
		info.append("tunnel %s: clear along its axis %s, solid wall %s" % [tn.name, through, wall])
		ok_all = ok_all and through and wall
	T["DT2 three tunnels (straight, climbing, yawed+dipping): clear end to end along the axis, solid walls"] = dt.tunnels.size() == 3 and ok_all


# ---------------------------------------------------------------- (DK-60) MANY WEBS
## the webs' own per-frame cost is timed by driving WebGlue + WebStrands by hand (engine processing off for them): physics +
## the strand looks, µs per frame. Visuals forced ON in headless (the meshes/joints are real nodes the cap must bound + free).
var _parts := [0, 0, 0, 0]                 ## µs summed: glue physics, strands physics, strands looks, frames
func _web_cost(glue, strands, n: int) -> Array:   # → [median µs, p95 µs, max µs]
	var xs := []
	for i in n:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		var t0 := Time.get_ticks_usec()
		glue._physics_process(dt)
		var t1 := Time.get_ticks_usec()
		strands._physics_process(dt)
		var t2 := Time.get_ticks_usec()
		strands._process(dt)
		var t3 := Time.get_ticks_usec()
		xs.append(t3 - t0); _parts[0] += t1 - t0; _parts[1] += t2 - t1; _parts[2] += t3 - t2; _parts[3] += 1
	xs.sort()
	return [xs[xs.size() / 2], xs[int(xs.size() * 0.95)], xs.back()]

func _web_nodes(glue, strands) -> Array:          # → [meshes, joints, total children]
	var mi := 0; var j := 0
	for c in glue.get_children() + strands.get_children():
		if c is MeshInstance3D: mi += 1
		elif c is Joint3D: j += 1
	return [mi, j, glue.get_child_count() + strands.get_child_count()]

func _many() -> void:
	await get_tree().create_timer(1.0).timeout
	Settings.set_value("powers", "power", "web")
	var glue = net.powers.glue; var strands = net.powers.strands
	glue._headless = false; strands._headless = false
	await _put(city.to_global(Vector3(-3, 0.05, 66)), Vector3.ZERO)
	var wx: float = city.wall_x
	var crates := []
	for k in 6: crates.append(_crate("wm_c%d" % k, city.to_global(Vector3(wx - 0.8, 0.2, 58.0 + k * 3.0)), 0.3))
	await _wait_s(1.5)
	glue.set_physics_process(false); strands.set_physics_process(false); strands.set_process(false)
	var base_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var c0: Array = await _web_cost(glue, strands, 90)
	var me: int = net.powers.my_key()
	var N := 200
	var fire_cost := []
	var c60 := [0, 0, 0]
	var first_patch := -1
	for i in N:
		var size := 2 if i % 10 == 9 else (1 if i % 5 == 4 else 0)
		var tgt: Vector3
		if i % 8 == 0: var c: Node3D = crates[(i / 8) % 6]; tgt = c.global_position + Vector3(0.0, -0.12, 0.0) + Vector3(-0.2, 0, 0)
		else: tgt = city.to_global(Vector3(wx, 1.0 + (i % 6) * 0.9, 50.0 + (i % 31)))
		var o: Vector3 = _chest()
		if first_patch < 0: first_patch = glue._next
		glue.fire_ball(o, tgt - o, Vector3.ZERO, pl, size, "sticky")
		var an: Vector3 = city.to_global(Vector3(wx, 4.0 + (i % 5), 50.0 + (i % 29)))
		strands.add_loose({"anchor": an, "body": null, "local": an, "len": 3.0 + (i % 6), "from": an + Vector3(-1.5, -2.0, 0.0), "vel": Vector3(0, 0, 2.0)})
		var r: Array = await _web_cost(glue, strands, 2)
		fire_cost.append(r[2])
		if i == 59:                                              # (both caps are already full here: 60 balls > 48 patches, 60 strands > 16)
			await _web_cost(glue, strands, int(4.0 * Engine.physics_ticks_per_second))
			c60 = await _web_cost(glue, strands, 180)
	_parts = [0, 0, 0, 0]
	var c1: Array = await _web_cost(glue, strands, 90)          # the first second: balls still landing, strands swinging
	var p1 := _parts.duplicate()
	await _web_cost(glue, strands, int(3.0 * Engine.physics_ticks_per_second))   # (the strands' swing dies down: damped 1.5/s)
	_parts = [0, 0, 0, 0]
	var c2: Array = await _web_cost(glue, strands, 180)
	info.append("mean µs per frame — landing: glue %d · strands %d · strand looks %d | settled: glue %d · strands %d · looks %d" % [p1[0] / maxi(p1[3], 1), p1[1] / maxi(p1[3], 1), p1[2] / maxi(p1[3], 1), _parts[0] / maxi(_parts[3], 1), _parts[1] / maxi(_parts[3], 1), _parts[2] / maxi(_parts[3], 1)])
	fire_cost.sort()
	var nodes_up := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var nd: Array = _web_nodes(glue, strands)
	var patches := {}; var mine_loose := []
	for id in glue.blobs:
		var bl = glue.blobs[id]
		if int(bl.get("owner", me)) == me and not bl.residue: patches[int(bl.patch)] = true
	for k in strands.loose: mine_loose.append(k)
	var oldest_patch: int = patches.keys().min() if not patches.is_empty() else -1
	info.append("many webs: %d balls fired (%d stuck as blobs: %d now, %d patches of mine, oldest patch id %d, first fired id %d), %d loose strands made, %d hanging now; capped %s patches / %s strands" % [
		glue.stats.balls, glue.stats.blobs, glue.blobs.size(), patches.size(), oldest_patch, first_patch, strands.stats.loose_made, strands.loose.size(), glue.stats.get("capped", "-"), strands.stats.get("loose_capped", "-")])
	info.append("web CPU per frame (µs, median/p95/max): none %d/%d/%d · while firing max-of-2 p50 %d p95 %d · landing (0–1 s) %d/%d/%d · settled (4–6 s) %d/%d/%d" % [
		c0[0], c0[1], c0[2], fire_cost[fire_cost.size() / 2], fire_cost[int(fire_cost.size() * 0.95)], c1[0], c1[1], c1[2], c2[0], c2[1], c2[2]])
	info.append("nodes: %d before → %d with the webs up (+%d; web meshes %d, glue joints %d, web children %d)" % [base_nodes, nodes_up, nodes_up - base_nodes, nd[0], nd[1], nd[2]])
	T["W1 per-player caps: ≤ 48 web-ball patches and ≤ 16 loose strands of mine, the OLDEST went first"] = patches.size() <= 48 and mine_loose.size() <= 16 and patches.size() >= 40 and oldest_patch > first_patch + 100
	T["W2 nodes stay bounded with 200 webs fired (≤ +120 nodes: 48 blob looks + 16 strands + joints + 6 crates)"] = nodes_up - base_nodes <= 120
	info.append("web CPU settled after 60 fired %d/%d/%d µs vs after 200 %d/%d/%d (median/p95/max) · target ≤ 500 µs p95 settled: %s" % [c60[0], c60[1], c60[2], c2[0], c2[1], c2[2], "met" if c2[1] <= 500 else "NOT met"])
	# (bounded = the caps make the cost stop growing with how many webs were fired; main grows ~linearly: 200 hanging strands)
	T["W3 the webs' CPU stays BOUNDED: settled after 200 webs ≤ 1.3 × settled after 60 (+0.1 ms), median"] = c2[0] <= 1.3 * c60[0] + 100
	# ---- everything dissolves: glue life ×60, every strand's 10 s ends now; then nothing of them is left
	glue.time_scale_test = 60.0
	for k in strands.loose: strands.loose[k].t_left = 0.3
	await _web_cost(glue, strands, int(3.0 * Engine.physics_ticks_per_second))
	glue.time_scale_test = 1.0
	await _wait_s(1.5)                                           # strand fade tweens (0.8 s) + queue_free
	var nd2: Array = _web_nodes(glue, strands)
	var nodes_end := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	info.append("after they dissolve: blobs %d, loose %d, web meshes %d, joints %d, web children %d; nodes %d (before %d, +6 crates)" % [glue.blobs.size(), strands.loose.size(), nd2[0], nd2[1], nd2[2], nodes_end, base_nodes])
	T["W4 dissolved webs FREE their nodes: no blobs, strands, meshes or glue joints left; node count back to before (± 4)"] = glue.blobs.is_empty() and strands.loose.is_empty() and nd2[2] == 0 and absi(nodes_end - base_nodes) <= 4
	glue.set_physics_process(true); strands.set_physics_process(true); strands.set_process(true)

## (fixland9a-1124) the input event of an action's FIRST binding (Keybinds), pressed or released — tests drive bindings, not buttons
func _bind_event(action: String, pressed: bool) -> InputEvent:
	var bs: Array = Keybinds.bindings(action)
	if bs.is_empty(): return null
	var b: Array = bs[0]
	if b[0] == "m":
		var m := InputEventMouseButton.new(); m.button_index = b[1]; m.pressed = pressed; return m
	var k := InputEventKey.new(); k.keycode = b[1]; k.pressed = pressed; return k
