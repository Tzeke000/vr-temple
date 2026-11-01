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
		await _layout()
		await _donut_and_gates()
		await _crane()
		await _hook_web()
		await _reactive()
		await _train()
		await _rescue()
		await _ground_contact()
		await _skylanes()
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
			if not own or above < -1.5 or above > 9.0: bad.append([dn, t.c, h.get("position")])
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
	T["CB4 every ARCH + KEYHOLE (%d) is clear through its opening and solid round it" % n] = ok and n >= 4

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
	await _put(_w(Vector3(300, -30, -560)), Vector3(0, -20, 0))
	await _frames(6)
	var d: float = pl.global_position.distance_to(net.world.SPAWN)
	info.append("rescue from the steelworks edge: %d → %d, %.2f m from spawn" % [r0, net.world.rescues, d])
	T["CB9 falling off the far edge of the big city still lands me at the temple spawn"] = net.world.rescues == r0 + 1 and d < 1.5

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
	T["CB13a 7 flying cars, %d DIFFERENT models (≤ %d), %d landing pads (6–8), %d legs, no planning conflicts %s" % [models.size(), d.max_cars, d.pads.size(), d.legs.size(), d.conflicts]] = \
		d.cars == 7 and models.size() == 7 and d.cars <= d.max_cars and d.pads.size() >= 6 and d.pads.size() <= 8 and d.legs.size() == d.pads.size() and d.conflicts.is_empty()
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
	var vmax := 0.0; var tt := 0.0
	while tt < sl.lap:
		vmax = maxf(vmax, sl.pose(0, t0 + tt + 1.0).origin.distance_to(sl.pose(0, t0 + tt).origin)); tt += 0.5
	T["CB13c a car's pose is a pure function of the clock (same t ⇒ same pose; top speed %.1f m/s ≈ %.0f)" % [vmax, sl.SPEED]] = same and vmax > sl.SPEED * 0.8 and vmax < sl.SPEED * 1.05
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
			for p in ps: if Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r + sl.CAR_R and p.y < pd.top.y + sl.HOP + sl.CAR_R: c += 1
			worst_pad = maxi(worst_pad, c)
		for a in ps.size():
			for b in range(a + 1, ps.size()):
				var dd: float = (ps[a] as Vector3).distance_to(ps[b])
				if dd < min_sep: min_sep = dd; where = "cars %d/%d at %s" % [a, b, (ps[a] as Vector3).round()]
		tt += 0.25
	T["CB13f no pad double-booked over a whole lap (most cars at one pad: %d), cars ≥ %.0f m apart in the air (closest %.1f m, %s)" % [worst_pad, 2.0 * sl.CAR_R + 2.0, min_sep, where]] = \
		worst_pad <= 1 and min_sep >= 2.0 * sl.CAR_R + 2.0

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
	for lead in [3.0, 1.2]: rs.append(await _ride(sl, 0 if lead > 2.0 else 5, lead))
	# a WHOLE leg: lift-off, cruise, the descent + touchdown on the next pad (11-01: sharp corners in the leg whipped a rider
	# round the braking car on his short rope and snapped it at touchdown — the corners are filleted since, ≤ TURN_ACC)
	var lr: Dictionary = await _ride(sl, 2, 3.0, 36.0)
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

func _ride(sl, k: int, lead: float, secs := 14.0) -> Dictionary:
	var car: AnimatableBody3D = sl.cars[k].body
	Kit.t_add = 0.0
	var now0 := Kit.now()
	var ph: Array = sl.phase_of(k, now0)
	var want: float = float(sl.starts[(int(ph[0]) + 1) % sl.legs.size()]) + sl.DWELL - lead                 # the NEXT dwell, `lead` s before lift-off
	Kit.t_add = fposmod(want - fposmod(now0 + float(sl.cars[k].off), sl.lap), sl.lap)
	await _frames(2)
	var pad_i: int = sl.parked_on(k, Kit.now())
	var pd: Dictionary = sl.pads[maxi(pad_i, 0)]
	var cx: Transform3D = sl.car_world(k)
	await _put(_w(pd.top) + cx.basis.x.normalized() * minf(4.4, float(pd.r) - 0.6) + Vector3(0, 0.05, 0))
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
	await _put(Vector3(0, 2, 0))
	return r
