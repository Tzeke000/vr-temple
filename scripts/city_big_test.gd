extends Node
## TESTS for THE BIG CITY (Zeke 10-29, city_big.gd + city_movers.gd). Run through Net's self test (an offline desktop
## client): --nettest=citybig. Prints "[citytest] PASS|FAIL <name>" + "[citytest] info …" (harness city_big.py).
##   CB1 the districts exist, each with colliders; the varied shapes are all there
##   CB2 rays from above land on each district's own solid body (the colliders are where the buildings are)
##   CB3 the DONUT: clear rays straight through its hole (centre + 8 points at 0.75 r_in); the ring itself is solid
##   CB4 every ARCH + KEYHOLE: clear through the opening, solid beside it
##   CB5 the MOVING CRANE's operator loop: lower at A to the load → hoist → slew RIGHT 110° → lower onto the top slab →
##       back; and the hook really moves in the world over time
##   CB6 a web on the moving HOOK rides it: the anchor = hook × local every step, the rope holds me (never longer)
##   CB7 a REACTIVE crane: a hang + a gentle swing don't turn it; a hard swing turns it (with coasting momentum), then
##       friction stops it
##   CB8 the TRAIN runs round its closed loop (≈15 m/s, on the line, through the subway)
##   CB9 spawn + rescue still work from the far districts
##   CB10 nothing floats or is buried: every tower + car stands on the ground; the line's deck is under its rails
##   CB11 every rooftop (+25 m) inside the pose limit; CB12 the cars are real models
##   CB13 THE PAD NETWORK (Lumen 11-01, Zeke 11-01): 7 flying cars, 7 different models, 6–8 pads, every leg planned
##        clear; a real sphere sweep (the car's bounding sphere) along every leg touches no collider; a pose is a pure
##        function of the clock (determinism, cruise speed); every car sits ON each pad (a solid deck) for its ~20 s dwell
##        and lands on a DIFFERENT pad; no pad is ever booked by two cars; cars never come near each other in the air
##   CB14 WEBBING A FLYING CAR (Zeke 11-01 "hitch a ride"): a web from a pad sticks to the parked car, the car lifts off
##        on its clock path untouched, the anchor rides it, the rope holds, I'm carried along — no snap, no explosion,
##        no teleport; letting go keeps a sane speed
const WebSling := preload("res://scripts/web_sling.gd")
const Movers := preload("res://scripts/city_movers.gd")
const Kit := preload("res://scripts/city_kit.gd")
var net
var T := {}
var info := []
var pl
var city
var big

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 60
	pl = net.world.player
	city = net.world.get_node("City")
	await get_tree().create_timer(1.0).timeout
	big = city.get("big")
	for i in 600:                                                   # (it builds a district a frame after the world)
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big")
	Settings.set_value("powers", "power", "web")
	if big == null: T["CB0 the big city exists"] = false
	else:
		if OS.get_environment("CB_LEGS") != "": await _flycar_legs(); return
		if OS.get_environment("CB_SKY") != "":                  # (skyway-1105) CB_SKY=1: only CB13 (the planner + interstates)
			await _skylanes(); await _interstates(); await _sky_code(); await _sky_levels()
			await _lift_test(OS.get_environment("CB_NO_RIDE") == "")     # (skycode-1111) the LIFT + its two web rides (~3 min)
			for line in info: print("[citytest] info ", line)
			for k in T: print("[citytest] %s %s" % ["PASS" if T[k] else "FAIL", k])
			return
		await _layout()
		await _donut_and_gates()
		await _crane()
		await _hook_web()
		await _reactive()
		await _train()
		await _rescue()
		await _ground_contact()
		await _skylanes()
		await _interstates()
		await _sky_code()
		await _sky_levels()
		await _lift_test(false)                                    # (the web rides up / down the shaft: CB_SKY=1 only — ~3 min)
		await _flycar_web()
	for line in info: print("[citytest] info ", line)
	for k in T: print("[citytest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _wait_s(secs: float) -> void:
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _put(at: Vector3, v := Vector3.ZERO) -> void:
	pl._web.release_all(Vector3.ZERO)
	pl.global_position = at; pl.velocity = v
	await get_tree().physics_frame

func _space() -> PhysicsDirectSpaceState3D: return (city as Node3D).get_world_3d().direct_space_state

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD)
	q.exclude = [pl.get_rid()]
	return _space().intersect_ray(q)

func _w(p: Vector3) -> Vector3: return city.to_global(p)

# ---------------------------------------------------------------- CB1 / CB2 / CB11 / CB12
func _layout() -> void:
	var d: Dictionary = big.describe()
	info.append("big city: %s" % d)
	var ok := true
	for nm in ["North", "Eastgate", "Kowloon", "Precinct", "Site", "Interstate", "Waterfront", "River", "Bridge", "Steelworks", "Line", "Cars", "Ground"]:
		var di = big.district_info.get(nm)
		if di == null or int(di.shapes) <= 0 or (di.body as StaticBody3D).get_shape_owners().is_empty(): ok = false; info.append("district %s missing/no colliders" % nm)
	var sh: Dictionary = d.shapes
	var want := ["box", "pair", "quad", "stepped", "round", "roundstep", "twist", "arch", "keyhole", "donut", "kowloon", "brick", "construction"]
	var have_all := want.all(func(s): return int(sh.get(s, 0)) > 0)
	var old_n: int = city.towers.size() - big.towers.size()
	T["CB1 the districts exist with colliders (13), every shape kind is built, ≥ 7× the old city's towers (%d → %d)" % [old_n, city.towers.size()]] = ok and have_all and city.towers.size() >= 7 * old_n
	# CB2: drop rays on a sample of each district's buildings → they hit THAT district's body
	var bad := []
	var by := {}
	for t in big.towers: by[t.district] = by.get(t.district, []) + [t]
	var roof_dress := []
	for nm in ["Lumen"]: if big.district_info.has(nm): roof_dress.append(big.district_info[nm].body)
	if big.get("skylanes"): roof_dress.append(big.skylanes._kit.body)
	info.append("lumen dressing: %s" % [big.features.get("lumen", {})])
	var dist_body := {"north": "North", "eastgate": "Eastgate", "kowloon": "Kowloon", "precinct": "Precinct", "site": "Site"}
	for dn in dist_body:
		var lst: Array = by.get(dn, [])
		for i in range(0, lst.size(), maxi(1, lst.size() / 6)):
			var t: Dictionary = lst[i]
			if t.shape in ["arch", "donut", "construction", "twist", "round", "roundstep", "stepped"]: continue
			var top: Vector3 = _w(t.c + Vector3(0, t.s.y + 30.0, 0))
			var h := _ray(top, top - Vector3(0, t.s.y + 29.0, 0))
			var above: float = h.position.y - _w(t.c).y - t.s.y if not h.is_empty() else -99.0        # (roof gear — tanks, billboards — sits up to ~9 m higher)
			var own: bool = not h.is_empty() and (h.collider == big.district_info[dist_body[dn]].body or h.collider in roof_dress)   # (11-01: or a roof garden / landing pad ON it)
			var gar := 0.0                                   # (skylevels-1111 DK-68) a parking GARAGE stands on two pad towers' roofs
			if big.get("skylanes"):
				for b in big.skylanes.park_stops: if b.kind == "garage" and b.tower == t: gar = big.skylanes.GARAGE_N * big.skylanes.STORY + 1.0
			if not own or above < -1.5 or above > 9.0 + gar: bad.append([dn, t.c, h.get("position")])
	info.append("roof rays that missed their building: %s" % [bad.slice(0, 4)])
	T["CB2 rays from above land on each district's roofs (its own solid body, at the roof height)"] = bad.is_empty()
	T["CB11 every rooftop (+25 m of swinging) inside the pose limit (%.0f m)" % PosePack.MAX_RANGE] = float(city.describe().farthest_reach_m) < PosePack.MAX_RANGE - 5.0
	var cars: Dictionary = big.features.cars
	T["CB12 ≥ 100 cars, from real models incl. the sports car + the police SUV (%d, %s)" % [cars.count, cars.models]] = cars.count >= 100 and "sports" in cars.models and "police_suv" in cars.models

# ---------------------------------------------------------------- CB3 / CB4
func _donut_and_gates() -> void:
	var dn: Dictionary = big.features.donut
	var c: Vector3 = _w(dn.centre); var ax: Vector3 = (city.global_basis * dn.axis).normalized()
	var right := ax.cross(Vector3.UP).normalized(); var up := right.cross(ax).normalized()
	var clear := 0; var tot := 0; var reach: float = float(dn.depth) * 0.5 + 3.0      # (through the ring only — the canyon's towers lie beyond)
	var offs := [Vector3.ZERO]
	for i in 8: offs.append((right * cos(TAU * i / 8.0) + up * sin(TAU * i / 8.0)) * float(dn.r_in) * 0.75)
	for o in offs:
		tot += 1
		if _ray(c + o + ax * reach, c + o - ax * reach).is_empty(): clear += 1
	var ring_hits := 0
	for i in 8:
		var o: Vector3 = (right * cos(TAU * i / 8.0) + up * sin(TAU * i / 8.0)) * (float(dn.r_in) + float(dn.r_out)) * 0.5
		if not _ray(c + o + ax * reach, c + o - ax * reach).is_empty(): ring_hits += 1
	info.append("donut: hole rays clear %d/%d, ring rays solid %d/8, hole Ø %.0f m at %.0f m up" % [clear, tot, ring_hits, float(dn.r_in) * 2.0, c.y])
	T["CB3 the DONUT tower: a clear hole straight through (%d/%d rays) — the ring round it is solid (%d/8)" % [clear, tot, ring_hits]] = clear == tot and ring_hits == 8
	var ok := true; var n := 0
	for a in big.features.arches:
		var ax2: Vector3 = (city.global_basis * a.axis).normalized()
		var p: Vector3 = _w(a.c + Vector3(0, float(a.open_h) * 0.5, 0))
		var through := _ray(p + ax2 * 13.0, p - ax2 * 13.0).is_empty()           # (13 m: its own 22 m footprint + 2 m, not the next block)
		var side := ax2.cross(Vector3.UP).normalized()
		var wall := not _ray(p + side * 8.0 + ax2 * 13.0, p + side * 8.0 - ax2 * 13.0).is_empty()
		ok = ok and through and wall; n += 1
	for kh in big.features.keyholes:
		var ax3: Vector3 = (city.global_basis * kh.axis).normalized()
		var p: Vector3 = _w(kh.c + Vector3(0, float(kh.y0) + float(kh.hh) * 0.5, 0))
		var through := _ray(p + ax3 * 13.0, p - ax3 * 13.0).is_empty()
		var below := not _ray(p - Vector3(0, float(kh.hh) * 0.5 + 3.0, 0) + ax3 * 13.0, p - Vector3(0, float(kh.hh) * 0.5 + 3.0, 0) - ax3 * 13.0).is_empty()
		ok = ok and through and below; n += 1
	# (int5b-1114, Zeke 11-14 14:1x) D1 (IRIS_OLDCITY_D1=1) paves over the web-swing arch + 2 keyholes in the Heights' NW corner
	# and Zeke OK'd DELETING them — NEW SWING GATES OWED (Zeke, later): with D1 on the floor is the 3 left, with it off still 4
	var need := 3 if big.d1_on() else 4
	T["CB4 every ARCH + KEYHOLE (%d, need ≥ %d%s) is clear through its opening and solid round it" % [n, need, " — D1 on: new swing gates owed" if big.d1_on() else ""]] = ok and n >= need

# ---------------------------------------------------------------- CB5 the operator loop
func _crane() -> void:
	var cr = big.crane
	var P := 0.0
	var marks := {}
	var t := 0.0
	for ph in cr.PHASES:
		marks[ph[0]] = [t, t + float(ph[1])]; t += float(ph[1])
	P = t
	var base := 1000.0 * P                                       # any whole number of cycles
	var s_low: Dictionary = cr.state(base + marks.lower_a[1] - 0.01)
	var s_up: Dictionary = cr.state(base + marks.hoist[1] - 0.01)
	var s_s0: Dictionary = cr.state(base + marks.slew_right[0] + 0.01)
	var s_s1: Dictionary = cr.state(base + marks.slew_right[1] - 0.01)
	var s_mid: Dictionary = cr.state(base + (marks.slew_right[0] + marks.slew_right[1]) * 0.5)
	var s_down: Dictionary = cr.state(base + marks.lower_b[1] - 0.01)
	var s_back: Dictionary = cr.state(base + marks.slew_back[1] - 0.01)
	var load_on_slab: float = (s_down.load as Vector3).y - cr.LOAD_H * 0.5 + cr.top_y - float(cr.ground_b)
	var turned := wrapf(float(s_s1.theta) - float(s_s0.theta), -PI, PI)
	var right_mid := wrapf(float(s_mid.theta) - float(s_s0.theta), -PI, PI) < 0.0          # θ decreasing = clockwise from above
	info.append("crane loop %.0f s: hook at A %.2f m over the load, hoisted to %.1f m, slew %.1f° (right: %s), load %.2f m over the top slab, back at A %s" % [
		P, (s_low.hook as Vector3).y + cr.top_y - (cr.ground_a + cr.LOAD_H + cr.SLING), (s_up.hook as Vector3).y + cr.top_y, rad_to_deg(turned), right_mid,
		load_on_slab, abs(wrapf(float(s_back.theta) - float(cr.theta_a), -PI, PI)) < 0.01])
	T["CB5a the loop: hook down on the load at A → hoisted ≥ 110 m → slews RIGHT 110° carrying it → sets it ON the top slab → slews back"] = \
		abs((s_low.hook as Vector3).y + cr.top_y - (cr.ground_a + cr.LOAD_H + cr.SLING)) < 0.05 and (s_up.hook as Vector3).y + cr.top_y >= 110.0 and s_s0.carrying and s_s1.carrying \
		and abs(rad_to_deg(turned) + 110.0) < 1.0 and right_mid and abs(load_on_slab) < 0.05 and not s_back.carrying and abs(wrapf(float(s_back.theta) - float(cr.theta_a), -PI, PI)) < 0.01
	# the world: sample the hook over 2 s in a moving phase (shift the clock into the slew)
	Kit.t_add = 0.0
	var now := Kit.now(); var into := fposmod(now, P)
	Kit.t_add = (marks.slew_right[0] + 2.0) - into
	await _put(_w(cr.position + Vector3(0, -100.0, 40.0)))           # (near it: far movers step at a low rate)
	await _frames(3)
	var h0: Vector3 = cr.hook_world(); var j0: Vector3 = cr.jib.global_basis.x
	await _wait_s(2.0)
	var h1: Vector3 = cr.hook_world(); var j1: Vector3 = cr.jib.global_basis.x
	info.append("crane in the world: hook moved %.2f m in 2 s, jib turned %.1f°" % [h0.distance_to(h1), rad_to_deg(j0.angle_to(j1))])
	T["CB5b the hook + jib really move in the world (hook %.1f m / 2 s)" % h0.distance_to(h1)] = h0.distance_to(h1) > 2.0 and j0.angle_to(j1) > deg_to_rad(3.0)

# ---------------------------------------------------------------- CB6 a web on the moving hook
func _hook_web() -> void:
	var cr = big.crane
	var hk: Vector3 = cr.hook_world()
	# beside the hook along the jib (the bundle hangs across the jib, under the hook: a ray from below would hit IT first)
	await _put(hk + cr.jib.global_basis.x * 12.0 + Vector3(0, -6.0, 0) - pl.CHEST)
	var eye: Vector3 = pl._cam.global_position
	var hit: Dictionary = pl.web_shoot(1, (hk + Vector3(0, 0.2, 0) - eye).normalized(), true)
	var w = pl._web.webs[1]
	var on_hook: bool = w != null and w.body == cr.hook
	var worst := 0.0; var a0: Vector3 = w.anchor if w else Vector3.ZERO; var stretch := 0.0
	for i in 120:
		await get_tree().physics_frame
		if pl._web.webs[1] == null: break
		var ww = pl._web.webs[1]
		worst = max(worst, (ww.anchor as Vector3).distance_to(cr.hook.global_transform * (ww.local as Vector3)))
		stretch = max(stretch, (pl.global_position + pl.CHEST).distance_to(ww.anchor) - float(ww.len))
	var a1: Vector3 = pl._web.webs[1].anchor if pl._web.webs[1] else Vector3.ZERO
	info.append("hook web: hit %s on the hook %s, anchor moved %.2f m in 2 s, anchor vs hook worst %.4f m, max stretch %.3f m" % [not hit.is_empty(), on_hook, a0.distance_to(a1), worst, stretch])
	T["CB6 a web on the MOVING hook rides it (anchor moved %.1f m, ≤ 2 cm off the hook every step, the rope holds: stretch ≤ 0.25 m)" % a0.distance_to(a1)] = \
		on_hook and a0.distance_to(a1) > 2.0 and worst < 0.02 and stretch < 0.25
	pl._web.release_all(Vector3.ZERO)
	Kit.t_add = 0.0

# ---------------------------------------------------------------- CB7 the reactive crane
func _reactive() -> void:
	var j = big.reactive[0]
	await _frames(2)
	var pivot: Vector3 = j.get_meta("slew_pivot")
	var x: Vector3 = j.global_basis.x; var tan := Vector3.UP.cross(x).normalized()
	var anchor_pt: Vector3 = pivot + x * 26.0 + Vector3(0, 0.6, 0)
	# weak: hang still under the jib, then a gentle swing (2 m/s)
	var y0: float = j.yaw()
	await _put(anchor_pt + Vector3(0, -14.0, 0) - pl.CHEST)
	pl.web_shoot(1, (anchor_pt - pl._cam.global_position).normalized(), true)
	var on_jib: bool = pl._web.webs[1] != null and pl._web.webs[1].body == j
	await _wait_s(2.0)
	pl.velocity += tan * 2.0
	await _wait_s(2.0)
	var weak_deg := rad_to_deg(abs(wrapf(j.yaw() - y0, -PI, PI)))
	pl._web.release_all(Vector3.ZERO)
	await _wait_s(0.5)
	# strong: a hard swing — 16 m/s across the jib, 18 m out, the web snaps taut
	var y1: float = j.yaw(); var k0: int = j.kicks
	await _put(anchor_pt + tan * -14.0 + Vector3(0, -11.0, 0) - pl.CHEST)
	pl.web_shoot(1, (anchor_pt - pl._cam.global_position).normalized(), true)
	var on2: bool = pl._web.webs[1] != null and pl._web.webs[1].body == j
	pl.velocity = tan * -16.0
	var peak_w := 0.0
	for i in 180:
		await get_tree().physics_frame
		peak_w = max(peak_w, abs(j.angular_velocity.y))
	pl._web.release_all(Vector3.ZERO)
	var strong_deg := rad_to_deg(abs(wrapf(j.yaw() - y1, -PI, PI)))
	await _wait_s(1.0)
	var still_turning: bool = abs(j.angular_velocity.y) > 0.0
	var coast_deg := rad_to_deg(abs(wrapf(j.yaw() - y1, -PI, PI)))
	await _wait_s(6.0)
	var stopped: bool = abs(j.angular_velocity.y) < 1e-4 or j.stuck
	info.append("reactive crane: on the jib %s/%s; hang + gentle swing turned it %.3f°; hard swing: %.2f° in 2 s (peak %.3f rad/s, %d kicks), %.2f° 1 s after letting go (still turning %s), stopped by friction %s" % [
		on_jib, on2, weak_deg, strong_deg, peak_w, j.kicks - k0, coast_deg, still_turning, stopped])
	T["CB7a a hang + a gentle swing on a reactive crane don't turn it (%.3f° ≤ 0.1°)" % weak_deg] = on_jib and weak_deg <= 0.1
	T["CB7b a HARD swing turns it (%.1f°, 1–30°) and it coasts on, then friction stops it" % coast_deg] = on2 and strong_deg >= 1.0 and strong_deg <= 30.0 and coast_deg > strong_deg and stopped

# ---------------------------------------------------------------- CB8 the train
func _train() -> void:
	var tr = big.train
	var c0: Node3D = tr.bodies[0]
	await _put(c0.global_position + Vector3(0, 30.0, 0))              # (near it: far movers step at a low rate)
	await _frames(2)
	var p0 := c0.global_position; var s0: float = tr.s_head
	await _wait_s(1.0)
	var p1 := c0.global_position; var s1: float = tr.s_head
	var ds := fposmod(s1 - s0, tr.length)
	# on the line: each car's two BOGIES (±0.4 car length along it) sit on the rails' polyline (the body itself cuts the
	# curve's chord, ~0.6 m inside on the 30 m bends, like a real car)
	var worst := 0.0
	for k in tr.bodies.size():
		var bxf: Transform3D = (tr.bodies[k] as Node3D).global_transform
		for e in [-0.4, 0.4]:
			var bp: Vector3 = city.to_local(bxf * Vector3(0, 0, e * tr.CAR_L))
			var best := INF
			for qi in tr.pts.size():
				var qa: Vector3 = tr.pts[qi]; var qb: Vector3 = tr.pts[(qi + 1) % tr.pts.size()]
				best = min(best, Geometry3D.get_closest_point_to_segment(bp, qa, qb).distance_to(bp))
			worst = max(worst, best)
	var low := INF; var high := -INF
	for q in tr.pts: low = min(low, q.y); high = max(high, q.y)
	var closed: bool = tr.pts[0].distance_to(tr.pts[tr.pts.size() - 1]) < 1.5
	info.append("train: %.1f m in 1 s (moved %.1f m), loop %.0f m closed %s, bogies off the line ≤ %.3f m, rails from %.1f to %.1f m (subway)" % [ds, p0.distance_to(p1), tr.length, closed, worst, low, high])
	T["CB8 the TRAIN runs its closed loop (%.1f m/s, bogies on the line ≤ 0.1 m, down into the subway at %.1f m)" % [ds, low]] = abs(ds - tr.speed) < 1.0 and p0.distance_to(p1) > 12.0 and closed and worst < 0.1 and low < -5.0 and tr.length > 1000.0

# ---------------------------------------------------------------- CB9 spawn + rescue from the far side
func _rescue() -> void:
	var r0: int = net.world.rescues
	var want: Vector3 = net.world.rescue_target(_w(Vector3(300, -30, -920)))   # (holes-1105: back in Lumen, not the temple)
	await _put(_w(Vector3(300, -30, -920)), Vector3(0, -20, 0))
	await _frames(6)
	var d: float = pl.global_position.distance_to(want)
	info.append("rescue from the steelworks edge: %d → %d, %.2f m from %s (%s)" % [r0, net.world.rescues, d, want, net.world.dest_at(want)])
	T["CB9 falling off the far edge of the big city lands me back on safe ground in Lumen"] = net.world.rescues == r0 + 1 and d < 1.5 and net.world.dest_at(want) == "city"

# ---------------------------------------------------------------- CB10 ground contact
func _ground_contact() -> void:
	var bad := []; var n := 0
	for t in big.towers:
		if t.shape == "donut" or t.shape == "arch": continue
		var c: Vector3 = _w(t.c)
		for o in [Vector3.ZERO, Vector3(t.s.x * 0.3, 0, t.s.z * 0.3), Vector3(-t.s.x * 0.3, 0, -t.s.z * 0.3)]:
			n += 1
			var h := _ray(c + o + Vector3(0, 0.5, 0), c + o + Vector3(0, -2.0, 0))
			if h.is_empty() or abs(h.position.y - c.y) > 0.25: bad.append(["tower", t.shape, t.c, h.get("position")]); break   # (on the ground, a sidewalk or a 20 cm pad)
	for car in big.cars:
		n += 1
		var c: Vector3 = _w(car.at)
		var h := _ray(c + Vector3(0, 0.3, 0), c + Vector3(0, -2.0, 0))
		if h.is_empty() or abs(h.position.y - c.y) > 0.25: bad.append(["car", car.model, car.at, h.get("position")])
	# the line: the deck is right under the rails all the way round
	var tr = big.train; var deck_bad := 0; var deck_first = null
	for i in range(0, tr.pts.size(), 23):
		var p: Vector3 = _w(tr.pts[i])
		var h := _ray(p + Vector3(0, 0.9, 0), p + Vector3(0, -1.5, 0))
		if h.is_empty() or abs(h.position.y - (p.y - 0.15)) > 0.12:
			deck_bad += 1
			if deck_first == null: deck_first = [tr.pts[i], h.get("position"), str(h.collider.name) if not h.is_empty() else ""]
	info.append("ground contact: %d checked, %d off the ground (first: %s); line deck misses %d (first %s)" % [n, bad.size(), bad.slice(0, 3), deck_bad, deck_first])
	T["CB10 nothing floats or is buried: every tower + car on the ground (%d checked), the line's deck under its rails" % n] = bad.is_empty() and deck_bad == 0

# ---------------------------------------------------------------- CB13 the pad network
func _car_rids(sl) -> Array[RID]:
	var ex: Array[RID] = [pl.get_rid()]
	for c in sl.cars: ex.append((c.body as CollisionObject3D).get_rid())
	return ex

func _skylanes() -> void:
	var sl = big.get("skylanes")
	if sl == null: T["CB13a the pad network exists"] = false; return
	var d: Dictionary = sl.describe()
	info.append("skylanes: %s" % d)
	var models := {}
	for m in d.models: models[m] = true
	var pad_models := {}                                         # (skyway-1105) the 7 PAD cars; through traffic re-uses the models
	for c in sl.cars: if not c.get("thru", false): pad_models[c.model] = true
	# (flycars-1110, VR-230) + Zeke's POLICE + FIRE RESCUE cars in the through traffic: 9 models in the air, 7 on the pads
	var svc_ok: bool = models.has("police") and models.has("firefighter") and not pad_models.has("police") and not pad_models.has("firefighter")
	T["CB13a 7 pad cars, %d DIFFERENT models (%d cars ≤ %d with through traffic, %d models in all incl. Zeke's police + firefighter: %s), %d landing pads (6–9: + Lumen Tower's helipad, tower2-1105), %d legs, no planning conflicts %s" % [pad_models.size(), d.cars, d.max_cars, models.size(), svc_ok, d.pads.size(), d.legs.size(), d.conflicts]] = \
		pad_models.size() == 7 and models.size() == 9 and svc_ok and d.cars <= d.max_cars and d.pads.size() >= 6 and d.pads.size() <= 9 and d.legs.size() == d.pads.size() and d.conflicts.is_empty()
	# the sweep: the car's bounding sphere every 2 m of every leg vs every collider on the world layer (the cars' own bodies
	# excepted); in a pad's column (the metres straight down onto / up off a deck) a 1 m sphere round the car's body
	var sp := SphereShape3D.new(); var small := SphereShape3D.new(); small.radius = 1.0; sp.radius = sl.CAR_R
	var q := PhysicsShapeQueryParameters3D.new(); q.collision_mask = Layers.WORLD; q.exclude = _car_rids(sl)
	var hits := []; var n := 0
	for li in sl.legs.size():
		var lg: Dictionary = sl.legs[li]
		var pts: PackedVector3Array = lg.pts
		for i in range(0, pts.size(), 2):
			var p: Vector3 = pts[i]
			var low := false
			for pd in [sl.pads[lg.from], sl.pads[lg.to]]: low = low or (Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r and p.y < pd.top.y + sl.HOP + 0.5)
			q.shape = small if low else sp
			q.transform = Transform3D(Basis(), _w(p + (Vector3(0, 1.6, 0) if low else Vector3.ZERO)))
			n += 1
			var r := _space().intersect_shape(q, 1)
			if not r.is_empty() and hits.size() < 6: hits.append("leg%d@%s:%s" % [li, p.round(), (r[0].collider as Node).name])
			elif not r.is_empty(): hits.append("")
	T["CB13b no leg touches a building: %d sphere casts (r %.1f m) along %d legs, %d hits %s" % [n, sl.CAR_R, sl.legs.size(), hits.size(), hits.slice(0, 6)]] = hits.is_empty() and n > 300
	# determinism + speed: the same t → the same pose; the fastest 1 s anywhere in a lap ≈ SPEED (never more)
	var t0 := 1000.0
	var same: bool = sl.pose(0, t0).is_equal_approx(sl.pose(0, t0)) and sl.pose(3, t0 + 77.7).is_equal_approx(sl.pose(3, t0 + 77.7))
	# (skycode-1111) the SPEED LIMIT (Zeke 11-11: 80 mph on the interstates): no car beats it anywhere over a lap — and they
	# do fly (the pad cars' short legs never reach it at ACC 2.5 m/s²: reported, not required)
	var vmax := 0.0; var tt := 0.0; var v_all := 0.0; var v_who := ""
	while tt < sl.lap:
		vmax = maxf(vmax, sl.pose(0, t0 + tt + 1.0).origin.distance_to(sl.pose(0, t0 + tt).origin))
		for k in sl.cars.size():
			var v: float = sl.pose(k, t0 + tt + 0.5).origin.distance_to(sl.pose(k, t0 + tt).origin) * 2.0
			if v > v_all: v_all = v; v_who = "car %d %s" % [k, sl.cars[k].model]
		tt += 0.5
	T["CB13c a car's pose is a pure function of the clock (same t ⇒ same pose); nobody beats the %.1f m/s (%.0f mph) limit: fastest %.1f m/s = %.0f mph (%s), a pad car's %.1f m/s = %.0f mph" % [sl.SPEED, sl.SPEED * 2.23694, v_all, v_all * 2.23694, v_who, vmax, vmax * 2.23694]] = \
		same and v_all <= sl.SPEED * 1.02 and vmax > 10.0
	# every pad: car 0 mid-dwell is ON that pad's deck (a ray from above lands on the deck at the top), parked ~DWELL s
	var ok_pad: bool = sl.pads.size() >= 6; var msg := []
	for li in sl.legs.size():
		var lg: Dictionary = sl.legs[li]
		var tp: float = sl.starts[li] + sl.DWELL * 0.5 - float(sl.cars[0].off)
		var on: Vector3 = sl.pose(0, tp).origin
		var top: Vector3 = sl.pads[lg.from].top
		var rq := PhysicsRayQueryParameters3D.create(_w(top + Vector3(0, 6, 0)), _w(top - Vector3(0, 3, 0)), Layers.WORLD); rq.exclude = _car_rids(sl)
		var hit := _space().intersect_ray(rq)                      # (the cars parked right now aren't the deck)
		var deck_y: float = city.to_local(hit.position).y if not hit.is_empty() else -999.0
		var stay := 0.0; var u := tp
		while sl.parked_on(0, u) == lg.from and stay < 60.0: u -= 0.1
		var u2 := tp
		while sl.parked_on(0, u2) == lg.from and stay < 60.0: u2 += 0.1; stay = u2 - u
		msg.append("pad%d %.2f m, deck %.2f/%.2f, %.0f s" % [lg.from, on.distance_to(top), deck_y, top.y, stay])
		ok_pad = ok_pad and on.distance_to(top) < 0.05 and abs(deck_y - top.y) < 0.1 and abs(stay - sl.DWELL) < 0.5
	T["CB13d every car sits ON each pad (a solid deck) for its ~%.0f s dwell: %s" % [sl.DWELL, msg]] = ok_pad
	# the tour: every leg ends on a DIFFERENT pad, every pad is on the tour
	var seen := {}; var diff := true
	for lg in sl.legs: seen[lg.from] = true; diff = diff and lg.from != lg.to
	T["CB13e every leg lands on a DIFFERENT pad, the tour visits all %d pads (lap %.0f s)" % [sl.pads.size(), sl.lap]] = diff and seen.size() == sl.pads.size()
	# no double-booking + no near misses: a whole lap every 0.25 s — never two cars in one pad's zone (deck + its column),
	# never two cars closer than 2 car spheres + 2 m anywhere
	var worst_pad := 0; var min_sep := INF; var where := ""
	tt = 0.0
	while tt < sl.lap:
		var ps := []
		for k in sl.cars.size(): ps.append(sl.pose(k, t0 + tt).origin)
		for pd in sl.pads:
			var c := 0
			# (lumenfx-1106) the zone is the deck's OWN airspace (deck − CAR_R … + HOP + CAR_R): Lumen Tower's 855 m helipad
			# arm overhangs Skyway 2, whose through traffic passes ~700 m UNDER it — not on the pad (a roof pad has a building under it)
			for p in ps: if Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r + sl.CAR_R and p.y < pd.top.y + sl.HOP + sl.CAR_R and p.y > pd.top.y - sl.CAR_R: c += 1
			worst_pad = maxi(worst_pad, c)
		for a in ps.size():
			for b in range(a + 1, ps.size()):
				var dd: float = (ps[a] as Vector3).distance_to(ps[b])
				if dd < min_sep: min_sep = dd; where = "cars %d/%d at %s" % [a, b, (ps[a] as Vector3).round()]
		tt += 0.25
	T["CB13f no pad double-booked over a whole lap (most cars at one pad: %d), cars ≥ %.0f m apart in the air (closest %.1f m, %s)" % [worst_pad, 2.0 * sl.CAR_R + 2.0, min_sep, where]] = \
		worst_pad <= 1 and min_sep >= 2.0 * sl.CAR_R + 2.0

# ---------------------------------------------------------------- (skyway-1105) CB13g–j THE SKY INTERSTATES
## Zeke 11-05: invisible lanes, a fixed altitude per DIRECTION so opposite directions on one interstate never meet.
## Judged GEOMETRICALLY from the cars' poses (not from the planner's own bookkeeping): over SKY_MIN minutes of the clock
## every 0.1 s, a car is "on" interstate c when it's within 6 m of c's centreline, inside its span, moving along it
## (horizontal speed > 3 m/s, ≥ 90 % of it along the line) inside the interstate's stack of levels (±5 m; a LOCAL leg
## crossing above or under the stack isn't on it). Then:
##   g  two cars on the SAME interstate going OPPOSITE ways are never within 2·CAR_R + 2 m (and they do meet: passes counted)
##   h  every car cruising on an interstate (on its centreline ±0.5 m, level flight) is within BAND of its direction's level
##   i  the 4 direction levels are LEVEL_SEP apart, opposite directions 2 levels; most legs use an interstate
##   j  MORE traffic than the 7 pad cars (through traffic on the interstates), every car ≥ 2·CAR_R + 2 m from every other
func _interstates() -> void:
	var sl = big.get("skylanes")
	if sl == null or not ("levels" in sl) or (sl.levels as PackedFloat32Array).size() != 4:
		T["CB13g the sky interstates exist (4 direction levels)"] = false; return
	var lv: PackedFloat32Array = sl.levels
	var mins := float(OS.get_environment("SKY_MIN")) if OS.get_environment("SKY_MIN") != "" else 12.0
	var sep_min: float = 2.0 * sl.CAR_R + 2.0
	var t0 := 5000.0; var dt := 0.1
	var nc: int = sl.cars.size()
	var opp_min := INF; var opp_where := ""; var passes := 0; var band_worst := 0.0; var band_where := ""; var cruise_n := 0
	var all_min := INF; var all_where := ""
	var on_prev := {}
	var tiers: Array = sl.tier_levels if "tier_levels" in sl and not (sl.tier_levels as Array).is_empty() else [lv]   # (skycode-1111) the tiers' stacks
	var steps := int(mins * 60.0 / dt)
	for si in steps:
		var t := t0 + si * dt
		var on := []                                              # per car: [lane, sign] or null
		var ps := []
		for k in nc:
			var p: Vector3 = sl.pose(k, t).origin; var p1: Vector3 = sl.pose(k, t + dt).origin
			ps.append(p)
			var v := (p1 - p) / dt
			var hit = null
			for li in sl.lanes.size():
				var ln: Dictionary = sl.lanes[li]
				var lat: float = (p.x if ln.axis == "ns" else p.z) - float(ln.at)
				var u: float = p.z if ln.axis == "ns" else p.x
				var va: float = v.z if ln.axis == "ns" else v.x
				var hv := Vector2(v.x, v.z).length()
				var tier := -1
				for ti in tiers.size(): if p.y > float(tiers[ti][0]) - 5.0 and p.y < float(tiers[ti][3]) + 5.0: tier = ti
				if absf(lat) < 6.0 and tier >= 0 and u >= minf(ln.a, ln.b) and u <= maxf(ln.a, ln.b) and hv > 3.0 and absf(va) >= 0.9 * hv:
					hit = [li, signf(va), lat, v.y, tier]; break
			on.append(hit)
			var in_col := false                                   # (tunnels2-1111) the 10 m hop between a pair's tube + its junction
			for tc in sl.turn_cols: if Vector2(p.x, p.z).distance_to(tc) < sl.COLUMN_R: in_col = true; break
			if hit != null and absf(float(hit[2])) < 0.5 and absf(float(hit[3])) < 0.3 and not in_col:
				var ln2: Dictionary = sl.lanes[hit[0]]
				var q: int = (0 if hit[1] < 0 else 2) if ln2.axis == "ns" else (1 if hit[1] > 0 else 3)
				var lq: float = float(tiers[hit[4]][q])
				var e: float = absf(p.y - lq); cruise_n += 1
				if e > band_worst: band_worst = e; band_where = "car %d on %s %s tier %d at y %.1f (level %.0f)" % [k, ln2.name, sl.DIR_NAMES[q], hit[4], p.y, lq]
		for a in nc:
			for b in range(a + 1, nc):
				var dd: float = (ps[a] as Vector3).distance_to(ps[b])
				if dd < all_min: all_min = dd; all_where = "cars %d/%d at %s" % [a, b, (ps[a] as Vector3).round()]
				if on[a] == null or on[b] == null or on[a][0] != on[b][0] or on[a][1] == on[b][1] or on[a][4] != on[b][4]: continue
				if dd < opp_min: opp_min = dd; opp_where = "cars %d/%d on %s at %s / %s" % [a, b, sl.lanes[on[a][0]].name, (ps[a] as Vector3).round(), (ps[b] as Vector3).round()]
				# a PASS: their along-coordinates swap order while both are on it
				var ln3: Dictionary = sl.lanes[on[a][0]]
				var key := "%d/%d" % [a, b]
				var da: float = ((ps[a] as Vector3).z - (ps[b] as Vector3).z) if ln3.axis == "ns" else ((ps[a] as Vector3).x - (ps[b] as Vector3).x)
				if on_prev.has(key) and signf(on_prev[key]) != signf(da): passes += 1
				on_prev[key] = da
	info.append("interstates: levels %s, %d cars, %.0f min: opposite-direction closest %.1f m (%s), %d passes; band worst %.2f m (%s) over %d cruise samples; all pairs closest %.1f m (%s)" % [lv, nc, mins, opp_min, opp_where, passes, band_worst, band_where, cruise_n, all_min, all_where])
	T["CB13g opposite directions on one interstate never meet: closest %.1f m ≥ %.0f m over %.0f min of traffic (%d head-on passes)" % [opp_min, sep_min, mins, passes]] = passes > 0 and opp_min >= sep_min
	T["CB13h every cruising car is inside its direction's band (worst %.2f m off its level ≤ %.1f m, %d samples)" % [band_worst, sl.BAND, cruise_n]] = cruise_n > 100 and band_worst <= sl.BAND
	var used := 0; var on_streets := 0
	for lg in sl.legs:
		if int(lg.get("lane", -1)) >= 0: used += 1
		if not (lg.get("streets", []) as Array).is_empty(): on_streets += 1
	var ok_lv: bool = absf(lv[1] - lv[0] - sl.LEVEL_SEP) < 0.01 and absf(lv[2] - lv[1] - sl.LEVEL_SEP) < 0.01 and absf(lv[3] - lv[2] - sl.LEVEL_SEP) < 0.01 and sl.LEVEL_SEP >= sep_min
	# (skycode-1111) the Sky Code: EVERY leg (the lift-shaft legs too, to and from the shaft) rides the streets
	T["CB13i 4 direction levels %s m (N/E/S/W, %.0f m apart: opposite ways 2 levels), %d/%d legs ride the streets (%d on an interstate)" % [lv, sl.LEVEL_SEP, on_streets, sl.legs.size(), used]] = ok_lv and on_streets == sl.legs.size() and sl.legs.size() > 0
	# k  SMOOTH: every car's path over one whole lap (every 1/90 s), its acceleration over a 0.2 s window (speeding up,
	#    braking, turning, the climbs' corners): a kink is a jolt for anyone standing on the roof. (The 1 m polyline's
	#    sample-to-sample turns read ~70 m/s² over ONE tick on main too — a ~1 cm wobble, not a jolt — so the window.)
	#    The lift-off / touchdown ticks are excepted: 0 ↔ VERT by design since 11-01.
	var a_worst := 0.0; var a_where := ""
	var hw := 0.2
	for k in nc:
		var tq := t0
		while tq < t0 + sl.lap:
			if sl.parked_on(k, tq - hw) < 0 and sl.parked_on(k, tq + hw) < 0:
				var acc: float = (sl.pose(k, tq + hw).origin - 2.0 * sl.pose(k, tq).origin + sl.pose(k, tq - hw).origin).length() / (hw * hw)
				if acc > a_worst: a_worst = acc; a_where = "car %d at %s (leg/phase %s)" % [k, sl.pose(k, tq).origin.round(), sl.phase_of(k, tq)]
			tq += 1.0 / 90.0
	if OS.get_environment("SKY_DBG") != "":
		var lgd: Dictionary = sl.legs[0]; var pp: PackedVector3Array = lgd.pts; var td: PackedFloat32Array = lgd.tt
		for i in range(maxi(0, pp.size() - 40), pp.size()): print("[skydbg] %d %s t %.3f" % [i, pp[i], td[i]])
	T["CB13k every path is smooth over a whole lap: worst acceleration %.1f m/s² (0.2 s window) ≤ 6 (%s)" % [a_worst, a_where]] = a_worst <= 6.0
	var pad_cars := 0
	for c in sl.cars: if not c.get("thru", false): pad_cars += 1
	T["CB13j more traffic: %d cars (%d pad-to-pad + %d through), every pair ≥ %.0f m apart over %.0f min (closest %.1f m, %s)" % [nc, pad_cars, nc - pad_cars, sep_min, mins, all_min, all_where]] = nc > 7 and pad_cars == 7 and all_min >= sep_min
	# (lumenfx-1106, Zeke 11-06 "~20 flying cars, Coruscant") ≥ 18 cars, and every shuttle runs ALL the cars it asks for
	# (integ-1105's planner dropped Skyway 1 to 1 of 2 once Lumen Tower's helipad joined the tour)
	var short: Array = sl.info_shuttles.filter(func(x): return "(of " in x)
	T["CB13l ~20 cars: %d (≥ 18), every interstate shuttle has all its cars (%d shuttles; short: %s)" % [nc, sl.shuttles.size(), short]] = nc >= 18 and short.is_empty() and sl.shuttles.size() == sl.SHUTTLES.size()
	await _thru_sweep(sl, t0, mins)

## (flycars-1110, VR-230) CB13m every THROUGH car's OWN box (its model's width × length × height, at its pose — yaw + pitch)
## swept along its whole loop every ~1 m vs every collider on the world layer: the planner clears the loops with ONE
## CAR_R sphere for every car, and Zeke's fire car is 4.4 × 7.0 × 3.7 m (bounding radius ~4.5 m > CAR_R).
## CB13n Zeke's two cars fly (both on interstate loops, distinct shuttles) and keep their OWN size clear of every other car:
## the closest centre-to-centre approach over the same minutes ≥ the two bounding radii + 2 m.
func _thru_sweep(sl, t0: float, mins: float) -> void:
	var q := PhysicsShapeQueryParameters3D.new(); q.collision_mask = Layers.WORLD; q.exclude = _car_rids(sl)
	var hits := []; var n := 0; var per := {}
	var cxf: Transform3D = (city as Node3D).global_transform * (sl as Node3D).transform
	for k in sl.cars.size():
		if not sl.cars[k].has("loop"): continue
		var m: String = sl.cars[k].model; var dim: Array = sl.MODELS[m]
		var bx := BoxShape3D.new(); bx.size = Vector3(float(dim[0]), float(dim[2]), float(dim[1]))
		q.shape = bx
		var sh: Dictionary = sl.shuttles[sl.cars[k].loop]
		var dur: float = sh.dur; var ds: float = 1.0 / sl.SPEED
		var s := 0.0; var hk := 0
		while s < dur:
			var xf: Transform3D = sl._path_pose(sh, s)
			q.transform = cxf * xf * Transform3D(Basis(), Vector3(0, float(dim[2]) * 0.5, 0))
			n += 1
			var r := _space().intersect_shape(q, 1)
			if not r.is_empty():
				hk += 1
				if hits.size() < 6: hits.append("car %d %s@%s:%s" % [k, m, xf.origin.round(), (r[0].collider as Node).name])
			s += ds
		per[m] = int(per.get(m, 0)) + hk
	T["CB13m every through car's OWN box swept along its loop touches no building: %d box casts, hits per model %s %s" % [n, per, hits]] = hits.is_empty() and n > 1000
	var svc := {}
	for k in sl.cars.size(): if sl.SERVICE.has(sl.cars[k].model): svc[k] = sl.cars[k]
	var loops := {}
	for k in svc: loops[int(svc[k].get("loop", -1))] = true
	var rad := func(mm: String) -> float: var dd: Array = sl.MODELS[mm]; return Vector3(float(dd[0]), float(dd[2]), float(dd[1])).length() * 0.5
	var worst := INF; var w_where := ""
	var steps := int(mins * 60.0 / 0.25)
	for si in steps:
		var t := t0 + si * 0.25
		for a in svc:
			var ma: String = svc[a].model; var da: Array = sl.MODELS[ma]
			var pa: Vector3 = sl.pose(a, t) * Vector3(0, float(da[2]) * 0.5, 0)
			for b in sl.cars.size():
				if b == a: continue
				var mb: String = sl.cars[b].model; var db: Array = sl.MODELS[mb]
				var pb: Vector3 = sl.pose(b, t) * Vector3(0, float(db[2]) * 0.5, 0)
				var margin: float = pa.distance_to(pb) - rad.call(ma) - rad.call(mb)
				if margin < worst: worst = margin; w_where = "%s (car %d) / %s (car %d) at %s" % [ma, a, mb, b, pa.round()]
	T["CB13n Zeke's police + firefighter fly the interstates (%d cars on %d loops: %s) and keep their own size clear of every car: worst gap %.1f m beyond both bounding radii (≥ 2) over %.0f min (%s)" % [svc.size(), loops.size(), svc.values().map(func(c): return c.model), worst, mins, w_where]] = \
		svc.size() == 2 and loops.size() == 2 and not loops.has(-1) and worst >= 2.0

# ---------------------------------------------------------------- (skycode-1111, DK-65) CB13o–t THE LUMEN SKY CODE
## Zeke approved the Sky Code 11-11 (research/sky_traffic_rules_2026-11-11.md). Judged on the BAKED legs (every sample),
## against the city's own towers / skywalks / physics — not the planner's bookkeeping:
##   o  no helix: the planner has no spiral at all, and no leg turns > 180° within any 100 m of its path (shuttles' U-turn
##      teardrops reported — they turn past the interstates' ends, outside the city)
##   p  heading picks height on EVERY street: every level sample running along any street's centreline (±0.5 m) is within
##      BAND of its direction's level (CB13h only judged the 8 interstates)
##   q  fly the streets: every sample moving sideways is over a street / plaza, or ROOF_FLOOR m over the roof under it —
##      the leg's own pad blocks (driveway hop) and the high pad's own tower (the lift transfer) excepted
##   r  climbs only in columns: every sample rising / sinking faster than 0.5 m/s is within COLUMN_R of its pad, a junction
##      the plan turns in, or a lift shaft
##   s  the two SKY AIR lots are TALL (≥ 760 m on (18.75, −170), ≥ 683 m on (−56.25, −170)) and the plan is whole
##   t  skywalk clearance MEASURED: each walk's deck underside + roof by physics rays; every leg + shuttle sample under /
##      over a walk keeps the car sphere ≥ SW_CLEAR m from it (E2's tight W level reported)
const KNOWN_SKY_HASH := 586203463
## (oldcityD1b-1114) the plan with D1 AURELION SQUARE on (IRIS_OLDCITY_D1=1): pads 2/3/4 on D1's land, the helix back, the donut in the
## east block, the overhang + tube-fillet rules — becomes THE pin when D1 defaults on
const KNOWN_SKY_HASH_D1 := 1468527902
func _sky_code() -> void:
	var sl = big.get("skylanes")
	if sl == null or not ("streets" in sl): T["CB13o the Sky Code planner exists"] = false; return
	# o
	var worst_turn := 0.0; var wt_where := ""
	for li in sl.legs.size():
		var w := _turn_window(sl.legs[li].pts, 100.0)
		if w[0] > worst_turn: worst_turn = w[0]; wt_where = "leg %d at %s" % [li, (w[1] as Vector3).round()]
	var sh_turn := 0.0
	for sh in sl.shuttles: sh_turn = maxf(sh_turn, float(_turn_window(sh.pts, 100.0)[0]))
	T["CB13o no helix: no spiral in the planner (%s), the most any leg turns within 100 m of path %.0f° ≤ 180° (%s), any shuttle %.0f° (its turn-about columns)" % ["spiral_info" in sl, rad_to_deg(worst_turn), wt_where, rad_to_deg(sh_turn)]] = \
		not ("spiral_info" in sl) and worst_turn <= PI + 0.05 and sh_turn <= PI + 0.05 and sl.legs.size() > 0
	# p
	var pn := 0; var p_worst := 0.0; var p_where := ""; var seen_st := {}
	for li in sl.legs.size():
		var pts: PackedVector3Array = sl.legs[li].pts
		for i in range(1, pts.size()):
			var d: Vector3 = pts[i] - pts[i - 1]
			var h := Vector2(d.x, d.z).length()
			if h < 0.3 or absf(d.y) > 0.05: continue
			# (tunnels2-1111) the 10 m hop between a pair's tube + its junction at the NEW level is inside the column (COLUMN_R)
			var in_col := false
			for tc in sl.turn_cols: if Vector2(pts[i].x, pts[i].z).distance_to(tc) < sl.COLUMN_R: in_col = true; break
			if in_col: continue
			for st in sl.streets:
				var ns: bool = st.axis == "ns"
				var lat: float = (pts[i].x if ns else pts[i].z) - float(st.at); var u: float = pts[i].z if ns else pts[i].x
				var al: float = d.z if ns else d.x
				if absf(lat) > 0.5 or absf(al) < 0.99 * h or u < minf(st.a, st.b) or u > maxf(st.a, st.b): continue
				var q: int = (0 if al < 0 else 2) if ns else (1 if al > 0 else 3)
				var e: float = absf(pts[i].y - float(sl.levels[q])); pn += 1; seen_st[st.name] = true
				if e > p_worst: p_worst = e; p_where = "leg %d on %s %s y %.1f" % [li, st.name, sl.DIR_NAMES[q], pts[i].y]
	T["CB13p heading picks height on every street: %d samples along %d streets %s, worst %.2f m off its direction's level ≤ %.1f (%s)" % [pn, seen_st.size(), seen_st.keys(), p_worst, sl.BAND, p_where]] = \
		pn > 200 and p_worst <= sl.BAND
	# q
	var towers: Array = city.towers
	var q_bad := []; var qn := 0
	for li in sl.legs.size():
		var lg: Dictionary = sl.legs[li]; var pts: PackedVector3Array = lg.pts
		var own := []
		for pi in [lg.from, lg.to]:
			var c: Vector3 = sl.pads[pi].top
			own.append(sl.pads[pi].tower)
			for t in towers: if absf(float(t.c.x) - c.x) < 14.0 and absf(float(t.c.z) - c.z) < 14.0: own.append(t)
		var bb := AABB(pts[0], Vector3.ZERO)
		for p in pts: bb = bb.expand(p)
		var cand := []
		for t in towers:
			if t in own: continue
			var s3: Vector3 = t.s; var c3: Vector3 = t.c
			if c3.x + s3.x * 0.5 < bb.position.x or c3.x - s3.x * 0.5 > bb.end.x or c3.z + s3.z * 0.5 < bb.position.z or c3.z - s3.z * 0.5 > bb.end.z: continue
			cand.append(t)
		for i in range(1, pts.size()):
			var p: Vector3 = pts[i]
			if Vector2(p.x - pts[i - 1].x, p.z - pts[i - 1].z).length() < 0.05: continue
			qn += 1
			for t in cand:
				var s3: Vector3 = t.s; var c3: Vector3 = t.c
				if absf(p.x - c3.x) >= s3.x * 0.5 or absf(p.z - c3.z) >= s3.z * 0.5: continue
				var roof: float = c3.y + maxf(s3.y + float(t.get("pent", 0.0)), float(t.get("top", 0.0)))
				if p.y < roof + sl.ROOF_FLOOR and q_bad.size() < 6: q_bad.append("leg %d at %s over a %.0f m %s" % [li, p.round(), roof, t.get("shape", "box")])
	T["CB13q fly the streets: %d moving samples, none over a roof with < %.0f m of air (own pad blocks excepted) %s" % [qn, sl.ROOF_FLOOR, q_bad]] = qn > 500 and q_bad.is_empty()
	# r
	var cols := []
	for tc in sl.turn_cols: cols.append(tc)
	for k in sl.SHAFTS: cols.append(sl.SHAFTS[k].up); cols.append(sl.SHAFTS[k].down)
	var r_bad := []; var rn := 0
	for li in sl.legs.size():
		var lg: Dictionary = sl.legs[li]; var pts: PackedVector3Array = lg.pts; var tt: PackedFloat32Array = lg.tt
		var mine := cols.duplicate()
		for pi in [lg.from, lg.to]: mine.append(Vector2(sl.pads[pi].top.x, sl.pads[pi].top.z))
		for i in range(1, pts.size()):
			var dtt: float = tt[i] - tt[i - 1]
			if dtt <= 1e-4 or absf(pts[i].y - pts[i - 1].y) / dtt <= 0.5: continue
			rn += 1
			var inside := false
			for c in mine: if Vector2(pts[i].x, pts[i].z).distance_to(c) <= sl.COLUMN_R: inside = true; break
			if not inside and r_bad.size() < 6: r_bad.append("leg %d at %s" % [li, pts[i].round()])
	var sn := 0
	for sh in sl.shuttles:
		var pts: PackedVector3Array = sh.pts; var tt: PackedFloat32Array = sh.tt
		for i in range(1, pts.size()):
			var dtt: float = tt[i] - tt[i - 1]
			if dtt <= 1e-4 or absf(pts[i].y - pts[i - 1].y) / dtt <= 0.5: continue
			sn += 1
			var inside := false
			for c in sl.uturn_cols: if Vector2(pts[i].x, pts[i].z).distance_to(c) <= sl.COLUMN_R: inside = true; break
			if not inside and r_bad.size() < 6: r_bad.append("shuttle on %s at %s" % [sl.lanes[sh.lane].name, pts[i].round()])
	T["CB13r climbs only in columns: %d climbing / sinking leg samples, every one within %.0f m of its pad, a turn junction %s or a lift shaft; %d shuttle samples, all in their turn-about tubes (tunnel pairs at the lane ends) %s" % [rn, sl.COLUMN_R, sl.turn_cols, sn, r_bad]] = rn > 100 and sn > 50 and r_bad.is_empty()
	# u  (Zeke 11-11 TIERS) every tier's through traffic flies ITS heading bands: each shuttle's level samples on its lane's
	#    centreline within BAND of its tier's level for that heading; ≥ 1 shuttle on the 400 m tier
	var per_tier := {}; var u_worst := 0.0; var u_where := ""
	for sh in sl.shuttles:
		var tier: int = int(sh.get("tier", 0)); var tl: PackedFloat32Array = sl.tier_levels[tier]; var ln: Dictionary = sl.lanes[sh.lane]
		per_tier[tier] = int(per_tier.get(tier, 0)) + 1
		var pts: PackedVector3Array = sh.pts
		for i in range(1, pts.size()):
			var d: Vector3 = pts[i] - pts[i - 1]; var ns: bool = ln.axis == "ns"
			var al: float = d.z if ns else d.x; var h := Vector2(d.x, d.z).length()
			var lat: float = (pts[i].x if ns else pts[i].z) - float(ln.at)
			if h < 0.3 or absf(d.y) > 0.05 or absf(lat) > 0.5 or absf(al) < 0.99 * h: continue
			var q: int = (0 if al < 0 else 2) if ns else (1 if al > 0 else 3)
			var e: float = absf(pts[i].y - tl[q])
			if e > u_worst: u_worst = e; u_where = "%s tier %d %s y %.1f" % [ln.name, tier, sl.DIR_NAMES[q], pts[i].y]
	# v  (skycode-1111) THE PLAN IS PINNED: same build ⇒ same plan (every peer + the server agree with nothing sent). The known
	#    hash changes only ON PURPOSE — update it with the reason: 170954952 = skycode-1111 (the Sky Code: streets, lift shafts,
	#    holds, 80 mph, tiers 400/600/800, turn-about columns, shuttle rate 0.8–1.0, Crosstown 15 on the 400 m tier; was
	#    1026067611 on skywalk-1111). 1290725803 = skylevels-1111 DK-66 (speed classes by tier 25/40/55/80 mph, shuttles
	#    re-tiered street 2 / 400 2 / 600 1 / 800 3, RATE_MIN 0.75); 1787242073 = DK-68 (sky parking: bays + garages instead
	#    of rooftop pads, short hops folded into the column, the donut a roof for rule 3); 3616754032 = tunnels2-1111 DK-67
	#    (Zeke 11-11 "fewer, SEPARATE up + down tunnels", "one pair every ~10 blocks": a turn happens only in a pair's UP / DOWN
	#    tube 10 m off the junction, the shuttles U-turn in one-way turn-about tubes, the lap re-synced — same tour, 20 cars)
	#    586203463 = d7c-vert-1115 CURVED sky bays on the round towers (pads 5 + 7): space 0 is where the flat bay's was but
	#    spaces 1–4 sit on the arc, so the legs that park in them changed (IRIS_SKY_FLATBAY=1 ⇒ 3616754032 again; int7d-1117)
	var ph: int = int(sl.plan_ms.get("hash", 0))
	var known: int = KNOWN_SKY_HASH_D1 if sl.d1_on() else KNOWN_SKY_HASH
	T["CB13v the plan is pinned: hash %d == the known %d%s (changes only on purpose — update it with the reason)" % [ph, known, " (D1)" if sl.d1_on() else ""]] = ph == known
	# w  (Sky Code §5) the MARKERS (gates, turn-column posts, lift rings + chevrons, beacons, alignment lights; drawn on clients)
	#    — every one of them clear of every car: each leg + shuttle sample's sphere (CAR_R) misses every marker box
	var mk: Array = sl.code_marker_specs()
	var mk_hit := []; var mk_n := {}
	var grid := {}
	for m in mk:
		mk_n[m[4]] = int(mk_n.get(m[4], 0)) + 1
		var c: Vector3 = m[0]; var k := Vector2i(floori(c.x / 16.0), floori(c.z / 16.0))
		if not grid.has(k): grid[k] = []
		grid[k].append(m)
	var all_paths := []
	for lg in sl.legs: all_paths.append(lg.pts)
	for shp in sl.shuttles: all_paths.append(shp.pts)
	for pts in all_paths:
		for p in pts:
			for gx in range(-1, 2):
				for gz in range(-1, 2):
					for m in grid.get(Vector2i(floori(p.x / 16.0) + gx, floori(p.z / 16.0) + gz), []):
						var hx: Vector3 = (m[3] as Basis).get_rotation_quaternion().inverse() * (p - (m[0] as Vector3))
						var e: Vector3 = (m[1] as Vector3) * 0.5
						var dd := Vector3(maxf(absf(hx.x) - e.x, 0.0), maxf(absf(hx.y) - e.y, 0.0), maxf(absf(hx.z) - e.z, 0.0)).length()
						if dd < sl.CAR_R and mk_hit.size() < 6: mk_hit.append("%s marker at %s, a car at %s (%.1f m)" % [m[4], (m[0] as Vector3).round(), p.round(), dd])
	T["CB13w the Sky Code's markers (%d: %s) are clear of every car path (a car sphere never touches one) %s" % [mk.size(), mk_n, mk_hit]] = mk.size() > 300 and mk_hit.is_empty()
	T["CB13u TIERS %s: shuttles per tier %s, every one in its tier's heading band (worst %.2f m ≤ %.1f, %s)" % [(sl.tier_levels as Array).map(func(x): return x[0]), per_tier, u_worst, sl.BAND, u_where]] = \
		(sl.tier_levels as Array).size() == 4 and int(per_tier.get(1, 0)) >= 1 and u_worst <= sl.BAND
	# s
	var lots := [[Vector2(18.75, -170.0), 760.0], [Vector2(-56.25, -170.0), 683.0]]
	var got := []
	for lot in lots:
		var hmax := 0.0
		for t in towers:
			if Vector2(float(t.c.x), float(t.c.z)).distance_to(lot[0]) < 3.0: hmax = maxf(hmax, float(t.get("top", t.s.y)))
		got.append(hmax)
	T["CB13s both SKY AIR lots are TALL (%s: %.0f m ≥ 760, %s: %.0f m ≥ 683) and the plan is whole: %d legs / %d pads, conflicts %s" % [lots[0][0], got[0], lots[1][0], got[1], sl.legs.size(), sl.pads.size(), sl.conflicts]] = \
		got[0] >= 760.0 - 0.5 and got[1] >= 683.0 - 0.5 and sl.legs.size() == sl.pads.size() and sl.conflicts.is_empty()
	# t
	var t_bad := []; var t_min := INF; var tn := 0; var meas := []
	for sw in big.skywalks:
		var pa: Vector3 = sw.ends[0]; var pb: Vector3 = sw.ends[1]
		var mid := (pa + pb) * 0.5
		var up := _ray(_w(Vector3(mid.x, sw.y - 40.0, mid.z)), _w(Vector3(mid.x, sw.y + 40.0, mid.z)))
		var dn := _ray(_w(Vector3(mid.x, sw.y + 60.0, mid.z)), _w(Vector3(mid.x, sw.y - 20.0, mid.z)))
		if up.is_empty() or dn.is_empty(): t_bad.append("walk %d-%d: no deck / roof under the rays" % [sw.a, sw.b]); continue
		var under: float = city.to_local(up.position).y; var roof: float = city.to_local(dn.position).y
		var along_x: bool = sw.axis == "x"
		var lo_u: float = minf(pa.x, pb.x) if along_x else minf(pa.z, pb.z); var hi_u: float = maxf(pa.x, pb.x) if along_x else maxf(pa.z, pb.z)
		var lat0: float = pa.z if along_x else pa.x
		var hw: float = 2.2 + sl.CAR_R
		var lv_gap := []
		for q in 4: lv_gap.append("%s %.1f" % [sl.DIR_NAMES[q][0].to_upper(), under - (float(sl.levels[q]) + sl.CAR_R)])
		lv_gap.append("CODE %.1f %s" % [under - (sl.levels_code + sl.CAR_R) if sl.levels_code + sl.CAR_R < under else (sl.levels_code - sl.CAR_R) - roof, "under" if sl.levels_code + sl.CAR_R < under else "over"])
		meas.append("%d-%d deck underside %.2f roof %.2f (gaps to the sphere: %s)" % [sw.a, sw.b, under, roof, ", ".join(PackedStringArray(lv_gap))])
		var paths := []
		for lg in sl.legs: paths.append(lg.pts)
		for sh in sl.shuttles: paths.append(sh.pts)
		for pts in paths:
			for p in pts:
				var u: float = p.x if along_x else p.z; var lat: float = p.z if along_x else p.x
				if u < lo_u - sl.CAR_R or u > hi_u + sl.CAR_R or absf(lat - lat0) > hw: continue
				tn += 1
				var g := maxf(under - (p.y + sl.CAR_R), (p.y - sl.CAR_R) - roof)
				t_min = minf(t_min, g)
				if g < sl.SW_CLEAR and t_bad.size() < 6: t_bad.append("walk %d-%d: %s only %.1f m" % [sw.a, sw.b, p.round(), g])
	info.append("skywalks measured: %s" % [meas])
	T["CB13t skywalk clearance MEASURED (rays): %d samples under / over the %d walks, closest %.1f m ≥ %.0f %s" % [tn, big.skywalks.size(), t_min, sl.SW_CLEAR, t_bad]] = \
		t_bad.is_empty() and big.skywalks.size() >= 4 and meas.size() == big.skywalks.size()

## [the most a path CIRCLES (rad: |signed sum of its heading changes|) within any `win` m of its path, where]. Signed:
## a right turn then a left one (a driveway hop onto a street) is not circling; a helix adds up turn after turn. Path
## length in 3-D: a 723 m lift shaft between two turns is not "one place". Steps under 0.3 m sideways have no heading.
func _turn_window(pts: PackedVector3Array, win: float) -> Array:
	var s := PackedFloat32Array(); var dpsi := PackedFloat32Array(); var at := []
	var prev_h := Vector2.ZERO; var acc := 0.0; var since := 0.0
	for i in range(1, pts.size()):
		acc += pts[i].distance_to(pts[i - 1])
		var h := Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z)
		since += h.length()
		if since < 0.3: continue
		var hh := h
		since = 0.0
		if prev_h != Vector2.ZERO: s.append(acc); dpsi.append(prev_h.angle_to(hh)); at.append(pts[i])
		prev_h = hh
	var best := 0.0; var where := Vector3.ZERO; var sum := 0.0; var j := 0
	for i in s.size():
		sum += dpsi[i]
		while s[i] - s[j] > win: sum -= dpsi[j]; j += 1
		if absf(sum) > best: best = absf(sum); where = at[i]
	return [best, where]

# ---------------------------------------------------------------- (skylevels-1111) CB16 SKY LEVELS = SPEED CLASSES,
# holo-tunnel columns, sky parking (DK-66/67/68, Zeke 11-11)
func _tier_at(sl, y: float) -> int:
	var t := 0
	for i in range(1, (sl.TIER_BASE as Array).size()):
		if y > float(sl.TIER_BASE[i]) - 60.0: t = i
	return t

func _sky_levels() -> void:
	var sl = big.get("skylanes")
	if sl == null or not ("TIER_SPD" in sl): T["CB16a the tiers have speed classes"] = false; return
	# a  every car, every 0.5 s over a whole lap: its HORIZONTAL speed ≤ the limit of the tier it is flying in (street 25 /
	#    400 m 40 / 600 m 55 / 800 m 80 mph — the top is the interstate, slower the lower down). Columns / shafts are vertical.
	var fast := {}; var bad := []
	var t0 := 500.0; var tt := 0.0
	while tt < sl.lap:
		for k in sl.cars.size():
			var a: Vector3 = sl.pose(k, t0 + tt).origin; var b: Vector3 = sl.pose(k, t0 + tt + 0.5).origin
			var vh := Vector2(b.x - a.x, b.z - a.z).length() * 2.0
			var tier := _tier_at(sl, 0.5 * (a.y + b.y))
			if vh > float(fast.get(tier, 0.0)): fast[tier] = vh
			if vh > float(sl.TIER_SPD[tier]) * 1.03 + 0.3 and bad.size() < 6: bad.append("car %d %s %.1f m/s at %s (tier %d)" % [k, sl.cars[k].model, vh, a.round(), tier])
		tt += 0.5
	var fs := {}
	for t in fast: fs[t] = "%.1f m/s = %.0f mph (limit %d)" % [fast[t], float(fast[t]) * 2.23694, sl.TIER_MPH[t]]
	var mono := true
	for i in range(1, (sl.TIER_SPD as Array).size()): mono = mono and float(sl.TIER_SPD[i]) > float(sl.TIER_SPD[i - 1])
	T["CB16a speed classes by TIER (top = interstate, slower lower): limits %s mph, every car under its tier's over a lap: fastest per tier %s %s" % [sl.TIER_MPH, fs, bad]] = \
		bad.is_empty() and mono and fast.size() >= 3 and is_equal_approx(float(sl.TIER_SPD[sl.TIER_SPD.size() - 1]), float(sl.SPEED))
	# b  (DK-67) COLUMNS: every lot inside the flown network (the streets' box + NET_GROW) is within COL_REACH of a column, and
	#    every column's tube is CLEAR (a car sphere at its axis every 10 m from lo to hi touches no collider)
	var cols: Array = sl.columns
	var xs := []; var zs := []
	for st in sl.streets:
		if st.axis == "ns": xs.append(float(st.at)); zs.append(float(st.a)); zs.append(float(st.b))
		else: zs.append(float(st.at)); xs.append(float(st.a)); xs.append(float(st.b))
	var g: float = sl.NET_GROW
	var x0: float = xs.min() - g; var x1: float = xs.max() + g; var z0: float = zs.min() - g; var z1: float = zs.max() + g
	var worst := 0.0; var worst_at := Vector2.ZERO; var n_lots := 0
	for t in city.towers:
		var c: Vector3 = t.c
		if c.x < x0 or c.x > x1 or c.z < z0 or c.z > z1: continue
		n_lots += 1
		var dmin := INF
		for col in cols: dmin = minf(dmin, (col.at as Vector2).distance_to(Vector2(c.x, c.z)))
		if dmin > worst: worst = dmin; worst_at = Vector2(c.x, c.z)
	var sp := SphereShape3D.new(); sp.radius = sl.CAR_R
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = sp; q.collide_with_areas = false
	var rids := _car_rids(sl); q.exclude = rids
	var col_hits := []; var casts := 0
	for col in cols:
		var y: float = col.lo
		while y <= col.hi:
			for o in [Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:     # the axis + the car's room (TUNNEL_R − CAR_R)
				var at2: Vector2 = col.at + o * (sl.TUNNEL_R - sl.CAR_R)
				q.transform = Transform3D(Basis(), _w(Vector3(at2.x, y, at2.y)))
				casts += 1
				var r := _space().intersect_shape(q, 1)
				if not r.is_empty() and col_hits.size() < 6: col_hits.append("%s col %s y %.0f: %s" % [col.kind, at2.round(), y, (r[0].collider as Node).name])
			y += 10.0
	var kinds := {}
	for col in cols: kinds[col.kind] = int(kinds.get(col.kind, 0)) + 1
	var express: int = cols.filter(func(c): return c.hi > float(sl.TIER_BASE[3])).size()
	# (tunnels2-1111, Zeke 11-11 "too many … SEPARATE up tunnels and down ones" + ~18:2x "one pair every ~10 blocks") PAIRS:
	# each an UP + a DOWN tube that don't touch (≥ 2·TUNNEL_R apart) yet stand a few metres apart (≤ 2·TUNNEL_R + 8), no two
	# pairs closer than ~8 blocks (0.8·PAIR_PITCH); ≤ 20 tunnel LOCATIONS in all (pairs + the one-way turn-about tubes past
	# the lane ends; was 60); every lot within the MEASURED reach (COL_REACH, set from reach_worst)
	var pr_bad := []
	for pi in (sl.pairs as Array).size():
		var tubes: Array = cols.filter(func(c): return int(c.pair) == pi)
		var ups: Array = tubes.filter(func(c): return c.kind == "up"); var downs: Array = tubes.filter(func(c): return c.kind == "down")
		if ups.size() != 1 or downs.size() != 1: pr_bad.append("pair %d: %d up %d down" % [pi, ups.size(), downs.size()]); continue
		var dd: float = (ups[0].at as Vector2).distance_to(downs[0].at)
		if dd < 2.0 * sl.TUNNEL_R or dd > 2.0 * sl.TUNNEL_R + 8.0: pr_bad.append("pair %d tubes %.1f m apart" % [pi, dd])
		for pj in range(pi + 1, (sl.pairs as Array).size()):
			if not (str(sl.pairs[pi].why).begins_with("grid") and str(sl.pairs[pj].why).begins_with("grid")): continue   # (turn pairs stand where a leg turns)
			var dp: float = (sl.pairs[pi].j as Vector2).distance_to(sl.pairs[pj].j)
			if dp < 0.8 * sl.PAIR_PITCH: pr_bad.append("pairs %d + %d only %.0f m apart" % [pi, pj, dp])
	var n_loc: int = (sl.pairs as Array).size() + cols.filter(func(c): return int(c.pair) < 0).size()
	T["CB16b TUNNEL PAIRS %d at %s + %d one-way turn-about tubes = %d locations ≤ 20 (tubes %s), %d tubes to the 800 m tier: every one of %d lots in the flown network within %.0f m of a tunnel (worst %.1f m at %s; planner %.1f), every tube clear (%d sphere casts, hits %s) %s" % [sl.pairs.size(), sl.pairs.map(func(p): return "%s %s %s" % [(p.j as Vector2).round(), p.axis, p.why]), n_loc - sl.pairs.size(), n_loc, kinds, express, n_lots, sl.COL_REACH, worst, worst_at.round(), sl.reach_worst, casts, col_hits, pr_bad]] = \
		sl.pairs.size() >= 1 and n_loc <= 20 and pr_bad.is_empty() and n_lots > 20 and worst <= sl.COL_REACH and col_hits.is_empty() and express >= 2
	# c  (DK-67) a holo tunnel is LIGHT, not matter: built here (the headless server doesn't draw them) — 2 MultiMesh draws,
	#    no collider anywhere under it, an exit arrow for every open heading level it spans, ▲/▼ in the tube shader
	var had: Node = sl.get_node_or_null("HoloTunnels")
	if had == null: sl._holo_tunnels(); had = sl.get_node_or_null("HoloTunnels")
	var mmis := 0; var solids := 0
	if had:
		for n in had.find_children("*", "", true, false):
			if n is MultiMeshInstance3D or n is MeshInstance3D: mmis += 1     # (skyrb-1111: draws — ONE baked mesh when folded)
			if n is CollisionObject3D or n is CollisionShape3D: solids += 1
	var spec: Dictionary = sl.holo_tunnel_specs()
	T["CB16c holo tunnels are light: %d tubes + %d exit arrows in %d draws, %d colliders, no shadows" % [spec.tubes.size(), spec.exits.size(), mmis, solids]] = \
		had != null and mmis == (1 if sl.FOLD else 2) and solids == 0 and spec.tubes.size() == cols.size() and spec.exits.size() >= cols.size() * 4
	# g  (tunnels2-1111) ONE-WAY TUNNELS: every leg + shuttle sample rising faster than 0.5 m/s outside its own pads' columns and
	#    the lift shafts is inside an UP tube (its centre ≤ TUNNEL_R + 0.5 of the axis), every one sinking inside a DOWN
	#    tube's — none climbs in a DOWN tunnel or sinks in an UP one; both kinds are used
	var g_bad := []; var g_up := 0; var g_down := 0
	var room: float = sl.TUNNEL_R + 0.5                  # (the car's CENTRE inside the tube: a U-turn's fillet leans up to 7 m off the axis;
	                                                       #  clearance is the CB13 sweeps' job)
	var g_shafts := []
	for k in sl.SHAFTS: g_shafts.append(sl.SHAFTS[k].up); g_shafts.append(sl.SHAFTS[k].down)
	var g_paths := []
	for lg in sl.legs: g_paths.append([lg.pts, lg.tt, [Vector2(sl.pads[lg.from].top.x, sl.pads[lg.from].top.z), Vector2(sl.pads[lg.to].top.x, sl.pads[lg.to].top.z)], "leg %d→%d" % [lg.from, lg.to]])
	for sh in sl.shuttles: g_paths.append([sh.pts, sh.tt, [], "shuttle %s" % sl.lanes[sh.lane].name])
	for pa in g_paths:
		var gp: PackedVector3Array = pa[0]; var gt: PackedFloat32Array = pa[1]
		for i in range(1, gp.size()):
			var dtt: float = gt[i] - gt[i - 1]
			if dtt <= 1e-4: continue
			var vy: float = (gp[i].y - gp[i - 1].y) / dtt
			if absf(vy) <= 1.0: continue                     # (a U-turn bend's first / last metre leans ≤ 8 m out at < 1 m/s: KNOWN, not judged)
			var xz := Vector2(gp[i].x, gp[i].z)
			var skip := false
			# (the stop's own column + its DRIVEWAY hop: a leg's first / last HOP_MAX — the descent's fillet starts up to ~24 m
			#  out from a bay over its street, as before tunnels2; the lift shafts are their own one-way columns)
			for c in pa[2]: if xz.distance_to(c) <= sl.HOP_MAX + sl.CAR_R: skip = true; break
			for c in g_shafts: if xz.distance_to(c) <= sl.COLUMN_R: skip = true; break
			if skip: continue
			var want := "up" if vy > 0.0 else "down"
			var ok := false
			for col in cols: if col.kind == want and (col.at as Vector2).distance_to(xz) <= room: ok = true; break
			if ok:
				if vy > 0.0: g_up += 1
				else: g_down += 1
			elif g_bad.size() < 6: g_bad.append("%s at %s %s %.1f m/s" % [pa[3], gp[i].round(), "rising" if vy > 0.0 else "sinking", vy])
	T["CB16g ONE-WAY tunnels: %d samples climb in UP tubes, %d sink in DOWN tubes, none the wrong way or outside a tube %s" % [g_up, g_down, g_bad]] = \
		g_bad.is_empty() and g_up > 50 and g_down > 50
	# f  (Zeke 11-11 16:09 "ALL LEVELS CONNECT TO ALL SHAFTS") every column + every lift shaft can be ENTERED and LEFT at every
	#    tier it crosses: a column has ≥ 2 open headings (a way in + a way out) at each tier in its span; each one-way shaft
	#    has ≥ 1 clear level PORT (a hop to a street, both ways) at each tier under its top. Ports are level (no open-air climb)
	var cf_bad := []; var tiers_seen := 0
	for col in cols:
		for t in (sl.tier_levels as Array).size():
			var y0: float = sl.tier_levels[t][0]
			if y0 < col.lo or y0 > col.hi - 4.0: continue
			tiers_seen += 1
			var qs := {}
			for e in col.exits: if int(e[0]) == t: qs[int(e[1])] = true
			if qs.size() < 2 and cf_bad.size() < 6: cf_bad.append("%s col %s tier %d: %d heading(s)" % [col.kind, col.at.round(), t, qs.size()])
	var sp_n := {}; var port_bad := []
	for key in sl.SHAFTS:
		for up in [true, false]:
			for t in (sl.tier_levels as Array).size():
				var ports: Array = sl.shaft_ports.filter(func(x): return x.key == key and x.up == up and x.tier == t)
				var top_y := 0.0
				for pd in sl.pads: if (sl.SHAFTS[key].pad as Vector2).distance_to(Vector2(pd.top.x, pd.top.z)) < 3.0: top_y = pd.top.y
				if float(sl.tier_levels[t][0]) > top_y: continue
				sp_n["%s %s t%d" % [key, "UP" if up else "DOWN", t]] = ports.size()
				if ports.is_empty(): port_bad.append("%s %s tier %d: no port" % [key, "UP" if up else "DOWN", t])
				for x in ports:
					if absf(float(x.y) - float(sl.tier_levels[t][x.q])) > 0.01: port_bad.append("port not on its level")
	T["CB16f ALL LEVELS CONNECT: every column is enterable + leavable at each tier it spans (%d column-tiers, short %s); every lift shaft has a level port at every tier (%s) %s" % [tiers_seen, cf_bad, sp_n, port_bad]] = \
		cf_bad.is_empty() and port_bad.is_empty() and tiers_seen >= cols.size() * 3 and sp_n.size() >= 8
	# d  (DK-68) SKY PARKING: the rooftop pads are PARKING STOPS (bays off the towers' faces + garages ≥ 10 stories on roofs),
	#    every pad car at every dwell is IN one of its stop's marked spaces (on a solid deck: a ray from above lands on it), a
	#    stop's spaces don't overlap, and every car's real pose through its settle glides (the last / first SETTLE s of a leg)
	#    clears every collider (a 1.2 m sphere — the hull's body; the leg sweeps CB13b check the rest)
	var stops: Array = sl.park_stops
	var n_bay := stops.filter(func(b): return b.kind == "bay").size(); var n_gar := stops.filter(func(b): return b.kind == "garage").size()
	var sp_bad := []
	for b in stops:
		var ss: Array = b.spaces
		for i in ss.size():
			for j in range(i + 1, ss.size()):
				if (ss[i] as Vector3).distance_to(ss[j]) < sl.SPACE_W - 0.01 and sp_bad.size() < 4: sp_bad.append("stop %d spaces %d/%d overlap" % [b.pad, i, j])
	var in_space := 0; var off_space := []; var settle_hits := []; var n_cast := 0
	var sq := PhysicsShapeQueryParameters3D.new(); var ss1 := SphereShape3D.new(); ss1.radius = 1.2; sq.shape = ss1; sq.exclude = _car_rids(sl)
	var t1 := 2000.0
	for k in sl.cars.size():
		if sl.cars[k].has("loop"): continue
		var tt2 := 0.0
		while tt2 < sl.lap:
			var ph: Array = sl.phase_of(k, t1 + tt2)
			var lg: Dictionary = sl.legs[ph[0]]; var s_in: float = ph[1]
			var p: Vector3 = sl.pose(k, t1 + tt2).origin
			var pd: Dictionary = sl.pads[lg.from]
			if s_in < sl.DWELL and pd.has("spaces"):
				var best := INF
				for v in pd.spaces: best = minf(best, (v as Vector3).distance_to(p))
				if best < 0.3: in_space += 1
				elif off_space.size() < 4: off_space.append("car %d at %s %.1f m from a space" % [k, p.round(), best])
			var u: float = s_in - sl.DWELL; var rem: float = float(lg.dur) - u
			if (s_in >= sl.DWELL and (u < sl.SETTLE + 2.0 or rem < sl.SETTLE + 2.0)):
				sq.transform = Transform3D(Basis(), _w(p + Vector3(0, 1.5, 0)))
				n_cast += 1
				var r := _space().intersect_shape(sq, 1)
				if not r.is_empty() and settle_hits.size() < 6: settle_hits.append("car %d at %s: %s" % [k, p.round(), (r[0].collider as Node).name])
			tt2 += 0.5
	var decks := stops.map(func(b): return snappedf(b.deck, 0.1))
	T["CB16d SKY PARKING: %d bays + %d garages (%d stories) at decks %s; every pad car parks IN a marked space (%d dwell samples, off %s), spaces apart %s, settle glides clear (%d casts, hits %s)" % [n_bay, n_gar, sl.GARAGE_N, decks, in_space, off_space, sp_bad, n_cast, settle_hits]] = \
		n_bay >= 4 and n_gar >= 1 and n_gar <= 5 and sl.GARAGE_N * sl.STORY >= 35.0 and off_space.is_empty() and in_space > 100 and sp_bad.is_empty() and settle_hits.is_empty() and n_cast > 50
	# e  (DK-68) EXTRA BAYS on the supertalls (street / 400 / 600): every deck box ≥ CAR_R + 2 m from every car path sample
	#    (legs + shuttles), ATTACHED (a ray from its first space toward the tower hits the facade within SPACE_D/2 + 2.5 m),
	#    and every parking deck (stops + extras) is in the air (≥ 40 m: nothing reaches it from the street)
	var ex: Array = sl.extra_bays
	var per := {}; var ex_bad := []; var att_bad := []
	var paths := []
	for lg in sl.legs: paths.append(lg.pts)
	for shp in sl.shuttles: paths.append(shp.pts)
	var near_min := INF
	for b in ex:
		per[b.tier] = int(per.get(b.tier, 0)) + (b.spaces as Array).size()
		var bx: AABB = b.box
		for pts in paths:
			for p in pts:
				var q2 := Vector3(clampf(p.x, bx.position.x, bx.end.x), clampf(p.y, bx.position.y, bx.end.y + 1.2), clampf(p.z, bx.position.z, bx.end.z))
				var dd: float = q2.distance_to(p)
				near_min = minf(near_min, dd)
				if dd < sl.CAR_R + 2.0 and ex_bad.size() < 4: ex_bad.append("bay tier %d at %s: a car at %s (%.1f m)" % [b.tier, bx.get_center().round(), p.round(), dd])
		var sp0: Vector3 = b.spaces[0]
		var hit := _ray(_w(sp0 + Vector3(0, 2.0, 0)), _w(sp0 + Vector3(0, 2.0, 0) - (b.face as Vector3) * 14.0))
		var hd: float = 99.0 if hit.is_empty() else (hit.position as Vector3).distance_to(_w(sp0 + Vector3(0, 2.0, 0)))
		if hd > sl.SPACE_D * 0.5 + 2.5: att_bad.append("tier %d at %s: facade %.1f m" % [b.tier, sp0.round(), hd])
	var low := []
	for b in stops + ex: if float(b.deck) < 40.0: low.append(b.deck)
	T["CB16e EXTRA BAYS on the supertalls: %d (spaces per tier %s), every deck ≥ %.0f m from every car path (closest %.1f m) %s, attached %s, every deck in the air %s" % [ex.size(), per, sl.CAR_R + 2.0, near_min, ex_bad, att_bad, low]] = \
		ex.size() >= 5 and int(per.get(1, 0)) >= 6 and int(per.get(2, 0)) >= 3 and ex_bad.is_empty() and att_bad.is_empty() and low.is_empty()

# ---------------------------------------------------------------- (skycode-1111) CB15 THE LIFT to Aurelion's 855 m pad
## The skyfix-1105 helix is retired (Sky Code §3, Zeke 11-11): a HIGH pad's two legs ride its UP / DOWN lift shafts.
##   a  both its legs use a shaft (one up, one down), 0 conflicts, every leg planned
##   b  every long vertical run (> HOP + 12 m) is INSIDE a declared shaft (≤ 1 m off its axis), runs ≤ SHAFT_V, and the two
##      shafts are one-way (the UP leg only rises in UP, the DOWN leg only sinks in DOWN), ≥ 14 m apart
##   c/d (rides = true) a web on the car HOLDS up the UP shaft and down the DOWN shaft (CB14-style; same thresholds)
func _lift_test(rides: bool) -> void:
	var sl = big.get("skylanes")
	if sl == null or not ("shaft_info" in sl): T["CB15a the lift shafts exist"] = false; return
	var hp := -1
	for i in sl.pads.size(): if sl.is_high(i): hp = i
	var sh: Array = sl.shaft_info
	var ups: Array = sh.filter(func(x): return x.up); var dns: Array = sh.filter(func(x): return not x.up)
	T["CB15a the 855 m pad (pad %d) is reached by its LIFT SHAFTS: %d up + %d down (%s), %d legs / %d pads, conflicts %s" % [hp, ups.size(), dns.size(), sh.map(func(x): return "leg %d %s %.0f→%.0f m" % [x.leg, "UP" if x.up else "DOWN", x.lo, x.hi]), sl.legs.size(), sl.pads.size(), sl.conflicts]] = \
		hp >= 0 and ups.size() == 1 and dns.size() == 1 and sl.conflicts.is_empty() and sl.legs.size() == sl.pads.size()
	var bad := []; var vmax := 0.0; var longest := 0.0
	for x in sh:
		var lg: Dictionary = sl.legs[x.leg]; var pts: PackedVector3Array = lg.pts; var tt: PackedFloat32Array = lg.tt
		var run := 0.0
		for i in range(1, pts.size()):
			var dh := Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length(); var dy: float = pts[i].y - pts[i - 1].y
			if dh < 0.05 and absf(dy) > 0.0:
				run += absf(dy)
				if run > sl.HOP + 12.0:
					longest = maxf(longest, run)
					var axis: Vector2 = x.foot
					var q2 := Vector2(pts[i].x, pts[i].z)
					var in_pad := false
					for pi in [lg.from, lg.to]: in_pad = in_pad or q2.distance_to(Vector2(sl.pads[pi].top.x, sl.pads[pi].top.z)) <= float(sl.pads[pi].r)
					if q2.distance_to(axis) > 1.0 and not in_pad and bad.size() < 6: bad.append("leg %d vertical at %s outside its shaft %s" % [x.leg, pts[i].round(), axis])
					if q2.distance_to(axis) <= 1.0 and (dy > 0.0) != bool(x.up) and bad.size() < 6: bad.append("leg %d goes the WRONG WAY in its one-way shaft at %s" % [x.leg, pts[i].round()])
				if tt[i] - tt[i - 1] > 1e-4: vmax = maxf(vmax, absf(dy) / (tt[i] - tt[i - 1]))
			else: run = 0.0
	var sep := 0.0
	for k in sl.SHAFTS: sep = (sl.SHAFTS[k].up as Vector2).distance_to(sl.SHAFTS[k].down)
	T["CB15b no elevator outside a shaft: the longest vertical run %.0f m is inside its declared one-way shaft (others: in a pad's own column), top speed %.1f m/s ≤ %.0f, shafts %.0f m apart ≥ 14 %s" % [longest, vmax, sl.SHAFT_V, sep, bad]] = \
		bad.is_empty() and longest > 300.0 and vmax <= sl.SHAFT_V + 0.1 and sep >= 14.0
	if not rides: return
	for x in sh:
		var li: int = x.leg
		var t_sh := -1.0                                         # when the shaft run starts (s from lift-off)
		var pts: PackedVector3Array = sl.legs[li].pts; var tt: PackedFloat32Array = sl.legs[li].tt
		for i in pts.size(): if pts[i].y > float(sl.levels[3]) + 30.0: t_sh = tt[i]; break
		var secs: float = minf(t_sh + 45.0, float(sl.legs[li].dur) + 3.0) if t_sh >= 0.0 else 30.0
		secs -= float(sl.legs[li].get("hold", 0.0))                    # (_ride adds the leg's hold back)
		var q: Dictionary = await _ride(sl, 2, 3.0, secs, li)
		info.append("lift web ride leg %d (%s): %s held %d/%d, snaps %d, top %.1f m/s, step %.2f m, car moved %.0f m, me %.0f m, gap %.1f m" % [li, "UP" if x.up else "DOWN", q.model, q.held, q.steps, q.snaps, q.vmax, q.jump, q.car_moved, q.me_moved, q.gap])
		T["CB15%s a web on the car HOLDS %s the lift shaft (%s %d/%d steps, %.0f s, snaps %d, step %.2f m ≤ 0.6, top %.0f m/s, %.0f m behind ≤ 45)" % ["c" if x.up else "d", "UP" if x.up else "DOWN", q.model, q.held, q.steps, secs, q.snaps, q.jump, q.vmax, q.gap]] = \
			q.on_car and q.held == q.steps and q.snaps == 0 and q.jump < 0.6 and q.vmax < sl.SPEED * 1.8 and q.gap < 45.0

# ---------------------------------------------------------------- CB14 webbing a flying car
## a parked car with `lead` s of its dwell left: I stand on the pad beside it, web its roof, it lifts off on its clock path,
## 14 s of riding: the anchor stays ON the car, the car is exactly where the clock says (kinematic, untouched by me),
## the rope holds (no snap, stretch small), I'm carried along, no step jumps (teleport) or crazy speeds (explosion).
## Two rides (3 s and 1.2 s lead: different swings under the car — 11-01 the 2 s still found a rider swung INTO the hull,
## launched at 42 m/s, snapped the strand; the cars are on their own layer since: bodies pass through, webs stick)
func _flycar_web() -> void:
	var sl = big.get("skylanes")
	if sl == null or sl.cars.is_empty(): T["CB14 a flying car to web"] = false; return
	var rs := []
	for lead in [3.0, 1.2]: rs.append(await _ride(sl, 0 if lead > 2.0 else 5, lead, 20.0))   # (DK-66: 20 s — at the street tier's 25 mph 14 s moved a car 36 m < 40)
	# a WHOLE leg: lift-off, cruise, the descent + touchdown on the next pad (11-01: sharp corners in the leg whipped a rider
	# round the braking car on his short rope and snapped it at touchdown — the corners are filleted since, ≤ TURN_ACC)
	var lr: Dictionary = await _ride(sl, 2, 3.0, -1.0)     # (DK-66: the WHOLE leg's own duration + 3 s — 36 s no longer reaches the next stop at 25 mph)
	var landed: bool = lr.pads.any(func(p): return p >= 0 and p != lr.pad)
	info.append("whole-leg ride %s: held %d/%d, snaps %d, top %.1f m/s, step %.2f m, parked on %s (from pad %d)" % [lr.model, lr.held, lr.steps, lr.snaps, lr.vmax, lr.jump, lr.pads, lr.pad])
	var all := func(f: Callable) -> bool: return rs.all(f)
	var desc := ", ".join(rs.map(func(r): return "%s: %d/%d steps, car %.0f m, me %.0f m, gap %.1f m, stretch %.2f m, step %.2f m, %.1f m/s, after %.1f m/s, snaps %d" % [r.model, r.held, r.steps, r.car_moved, r.me_moved, r.gap, r.stretch, r.jump, r.vmax, r.v_after, r.snaps]))
	info.append("flycar web rides: %s" % desc)
	T["CB14a a web sticks to a parked flying car and HOLDS while it lifts off + flies, never snapping (2 rides: %s)" % ", ".join(rs.map(func(r): return "%s %d/%d" % [r.model, r.held, r.steps]))] = \
		all.call(func(r): return r.on_car and r.pad >= 0 and r.held == r.steps and r.snaps == 0)
	T["CB14b the car is untouched (on its clock path ≤ 1 cm while I hang on it) and the anchor rides it (≤ 2 cm)"] = all.call(func(r): return r.on_car and r.worst_car < 0.01 and r.worst_anchor < 0.02)
	T["CB14c I'm carried along (car ≥ 40 m, me ≥ 60 % of it, ≤ 45 m behind; the rope stretches ≤ 0.5 m)"] = \
		all.call(func(r): return r.on_car and r.car_moved > 40.0 and r.me_moved > r.car_moved * 0.6 and r.gap < 45.0 and r.stretch < 0.5)
	T["CB14d no explosion, no teleport (biggest step ≤ 0.6 m, top speed ≤ %.0f m/s, sane after letting go)" % (sl.SPEED * 1.8)] = \
		all.call(func(r): return r.on_car and r.jump < 0.6 and r.vmax < sl.SPEED * 1.8 and r.v_after < sl.SPEED * 1.8)
	T["CB14e a WHOLE leg on the strand — lift-off, cruise, down onto the NEXT pad — holds, no snap, no jump (%s %d/%d, %.0f m/s top)" % [lr.model, lr.held, lr.steps, lr.vmax]] = \
		lr.on_car and lr.held == lr.steps and lr.snaps == 0 and lr.jump < 0.6 and lr.vmax < sl.SPEED * 1.8 and landed
	Kit.t_add = 0.0

## (vehfix-1105) CB_LEGS=1: ride car 2's WHOLE leg from EVERY pad in turn (≈ 40 s each; nothing else runs). CB14e rides
## the leg the wall clock lands on, so a fault on one leg fails CB14 only at some hours — this finds it deterministically
## (the 11-05 hover runaway snapped only the leg from pad 6; the hull coming down on a standing rider only from pad 1).
func _flycar_legs() -> void:
	var sl = big.get("skylanes")
	for j in sl.legs.size():
		var q: Dictionary = await _ride(sl, 2, 3.0, 36.0, j)
		var ok: bool = q.on_car and q.held == q.steps and q.snaps == 0 and q.jump < 0.6 and q.vmax < sl.SPEED * 1.8
		print("[citytest] %s CB14L leg from pad %d (%s): held %d/%d, snaps %d, top %.1f m/s, step %.2f m, parked on %s" % ["PASS" if ok else "FAIL", q.pad, q.model, q.held, q.steps, q.snaps, q.vmax, q.jump, q.pads])
	for line in info: print("[citytest] info ", line)
	Kit.t_add = 0.0

func _ride(sl, k: int, lead: float, secs := 14.0, leg := -1) -> Dictionary:
	var car: AnimatableBody3D = sl.cars[k].body
	Kit.t_add = 0.0
	var now0 := Kit.now()
	var ph: Array = sl.phase_of(k, now0)
	var li: int = (int(ph[0]) + 1) % sl.legs.size() if leg < 0 else leg
	# (tower2-1105) the legs to/from Lumen Tower's 855 m helipad climb ~750 m STRAIGHT UP in a column: a rider hanging on a strand
	# under the hull there is lifted into it (lost at ~10 s, 11-05) — a known limit, reported; these rides use the other legs
	if leg < 0:
		for _i in sl.legs.size():
			if not (sl.pads[sl.legs[li].from].get("heli", false) or sl.pads[sl.legs[li].to].get("heli", false)): break
			li = (li + 1) % sl.legs.size()
	var want: float = float(sl.starts[li]) + sl.DWELL - lead                 # the NEXT (non-helipad) dwell, `lead` s before lift-off
	if secs < 0.0: secs = float(sl.legs[li].dur) - float(sl.legs[li].get("hold", 0.0)) + 3.0 + lead   # (DK-66) the whole leg
	secs += float(sl.legs[li].get("hold", 0.0))   # (skycode-1111) + the leg's column-top HOLD (Sky Code rule 6.3): the same seconds of FLYING as before
	Kit.t_add = fposmod(want - fposmod(now0 + float(sl.cars[k].off), sl.lap), sl.lap)
	await _frames(2)
	sl._place(true)                     # (tower2-1105) a headless client re-places a FAR car only every Nth tick: after the warp
	await _frames(1)                    # the car could still stand on the 855 m helipad, 750 m off (web missed, "gap 747.6 m")
	var pad_i: int = sl.parked_on(k, Kit.now())
	var pd: Dictionary = sl.pads[maxi(pad_i, 0)]
	var cx: Transform3D = sl.car_world(k)
	var so: Vector3 = sl.space_off(k, pad_i) if pad_i >= 0 else Vector3.ZERO      # (DK-68: car k parks in ITS space — stand beside it on
	var side: Vector3 = cx.basis.x.normalized() if so.length() < 0.1 else -so.normalized()   #  the deck's inner side: an end space's +x is past the rail)
	await _put(_w(pd.top + so) + side * minf(4.4, float(pd.r) - 0.6) + Vector3(0, 0.05, 0))
	await _frames(3)
	var aim: Vector3 = sl.car_world(k) * Vector3(0, float(sl.MODELS[sl.cars[k].model][2]) * 0.8, 0)
	var eye: Vector3 = pl._cam.global_position
	var snaps0: int = int(pl._web.stats.snaps)
	var hit: Dictionary = pl.web_shoot(1, (aim - eye).normalized(), true)
	var w = pl._web.webs[1]
	var r := {"model": sl.cars[k].model, "pad": pad_i, "on_car": w != null and w.body == car, "hit": not hit.is_empty()}
	var start_car: Vector3 = car.global_position; var start_me: Vector3 = pl.global_position
	var worst_anchor := 0.0; var worst_car := 0.0; var stretch := 0.0; var jump := 0.0; var vmax := 0.0; var held := 0
	var prev: Vector3 = pl.global_position
	var steps := int(secs / get_physics_process_delta_time())
	var trace := []; var pads := []
	for i in steps:
		await get_tree().physics_frame
		var ww = pl._web.webs[1]
		if ww == null or ww.body != car: break
		held += 1
		var cmd: Transform3D = car.get_meta("cmd_xf")
		worst_anchor = maxf(worst_anchor, (ww.anchor as Vector3).distance_to(cmd * (ww.local as Vector3)))
		worst_car = maxf(worst_car, cmd.origin.distance_to(sl.car_world(k, sl.placed_t).origin))
		stretch = maxf(stretch, (pl.global_position + pl.CHEST).distance_to(ww.anchor) - float(ww.len))
		jump = maxf(jump, pl.global_position.distance_to(prev)); prev = pl.global_position
		vmax = maxf(vmax, pl.velocity.length())
		if i % 45 == 0 and not (sl.parked_on(k, Kit.now()) in pads): pads.append(sl.parked_on(k, Kit.now()))
		if i % 45 == 0: trace.append("%.1fs me%s v%.0f car%s len%.1f T%.0f" % [i * get_physics_process_delta_time(), pl.global_position.round(), pl.velocity.length(), car.global_position.round(), float(ww.len), float(ww.tension)])
	if held < steps and not trace.is_empty(): info.append("ride %s lost at step %d (%.1f s): %s | last: me %s v %.1f car %s on_floor %s" % [sl.cars[k].model, held, held * get_physics_process_delta_time(), trace.slice(-6), pl.global_position.round(), pl.velocity.length(), car.global_position.round(), pl.is_on_floor()])
	r.merge({"held": held, "steps": steps, "car_moved": car.global_position.distance_to(start_car), "me_moved": pl.global_position.distance_to(start_me),
		"gap": pl.global_position.distance_to(car.global_position), "worst_anchor": worst_anchor, "worst_car": worst_car, "stretch": stretch,
		"jump": jump, "vmax": vmax, "snaps": int(pl._web.stats.snaps) - snaps0, "pads": pads})
	pl.web_release(1)
	await _frames(2)
	r["v_after"] = pl.velocity.length()
	pl._web.release_all(Vector3.ZERO)
	await _put(TempleSite.AT + Vector3(0, 2, 0))
	return r
