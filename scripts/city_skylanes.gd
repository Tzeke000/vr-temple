extends Node3D
## SKY LANES — the PAD NETWORK (Lumen 11-01; Zeke 10-31 "flying cars exist but are RARE — for the rich", 11-01 "7 flying
## cars, different models, web-able, on a LOOP like the crane/train: land on a pad, sit ~20 s, fly over Lumen, land on a
## DIFFERENT pad"). A child of BigCity (City-local frame: +Z toward the temple, +X east).
##   PADS     8 landing pads on rich rooftops (Glasshouse Heights boxes + glass rounds, one on Lumen Avenue's core)
##   ROUTE    one closed tour pad 0 → 1 → … → 7 → 0. Each LEG: straight up off the pad, a climbing transition out to a
##            cruise height FITTED clear of every tower / bridge / the donut ring (+ CAR_R), straight over the city,
##            descend, straight down onto the next pad. Legs cruise on 3 altitude layers (crossing legs never share one).
##   CARS     7, each a DIFFERENT CC-BY model (props/flycars, SOURCES.md), all on the same tour, spaced lap/7 apart in time:
##            sit DWELL s on a pad, fly the leg, sit on the next pad… ⇒ a pad is never booked by two cars (the gap between
##            two cars at one pad is lap/7 − DWELL − the vertical legs ≥ MIN_GAP — planned + checked here and in CB13e)
## DETERMINISTIC + SERVER-AUTHORITATIVE WITH NO TRAFFIC: a car's pose is a pure function of the shared mover clock
## (CityKit.now() — the cranes/wheel/train use the same one), so every peer + the server agree and nothing is sent.
## WEB-ABLE (Zeke 11-01 "hitch a ride"): each car is an AnimatableBody3D (SKY_CAR layer, two boxes) moved by kin_move every
## physics step BEFORE the players' rigs (priority −50) — a web sticks to it and RIDES it (web_sling._follow_anchors,
## w.avel: the rope works relative to the car, so it carries you like the crane hook / the train). The car is kinematic:
## (until vehicles-1105 people's bodies passed through it: "you ride the STRAND, never the hull" — see below). Online the stick is sent as "car:K" + a car-local point (powers.gd): the server checks
## it against ITS OWN clock pose of car K (reach + the point is on that car), every peer draws the strand to its own pose.
## (vehicles-1105, Zeke 11-04: "flying cars should be PHYSICAL — real mass, stand on them and ride them like Star Wars")
## The hull is SOLID to people now (BODY_BLOCK: locomotion bodies only — your capsule stands on it and rides it as a moving
## floor; webs/props as before). Its FLIGHT PLAN stays the clock path; on top of it rides a LOAD RESPONSE the SERVER owns
## (_load_step): each model's real mass (MASS) on a hover spring — riders' weight sags it (SAG_PER_KG), where they stand
## pitches/rolls it, landing on it bobs it — and a HOVER-CORRECT: the hull never comes down on a person (someone on the next
## pad, on a roof under a leg): it holds CLEAR above their head, looking LOOK_S ahead on its plan. The server sends the
## offsets ~10 Hz (Net.skycars_down, only while any is non-zero); every peer adds them to the clock pose (car_world/offset),
## and a client also applies its OWN hover-correct for its own player at once (latency never lets a hull touch you).
## RENDER (clients only — the headless server builds the bodies, no visuals): NEAR (≤ NEAR_END m) the real PBR model
## (≤ 14k tris, auto LODs), FAR (to VIS m) a 1-surface vertex-colour copy (~1.2k tris), nothing beyond; no shadows.
const Kit := preload("res://scripts/city_kit.gd")
const MAX_CARS := 22                ## (skyway-1105) 7 pad cars + the interstates' through traffic (lumenfx-1106: ~20)
## (skycode-1111) THE SPEED LIMITS — Zeke 11-11 thinks in mph and may tune these; all in one place (m/s):
const SPEED := 35.8                 ## sky INTERSTATE cruise: 80 mph (Zeke 11-11; was 22 = 49 mph). With ACC 2.5 m/s² a car needs
                                    ## ~255 m from a column's 6 m/s to reach it — Lumen's interstates are 220–355 m long
## (skylevels-1111, DK-66 — Zeke 11-11: "the TOP-most level is always considered the interstate, and you get slower the lower
## down you are") SPEED CLASSES BY TIER, not by street: street tier (levels ~130–160) 25 mph · 400 m 40 · 600 m 55 · 800 m
## (the interstate) 80. One table, tier index = TIER_BASE's. SPEED (the top) stays the planner's global cap.
const TIER_SPD := [11.2, 17.9, 24.6, 35.8]   ## m/s: 25 / 40 / 55 / 80 mph
const TIER_MPH := [25, 40, 55, 80]           ## (boot line, tests: what Zeke reads)
## SPD_STREET (= TIER_SPD[0], every street at the street tier) · SPD_COLUMN 6 (13 mph) · SHAFT_V 12 (27 mph) · SPD_CODE 44.7
## (100 mph, police / fire on a call) are with the Sky Code below. No acceleration change (Zeke 11-11: "roads get longer as
## the city grows")
const VERT := 2.5                   ## m/s at touchdown / lift-off
const VERT_MAX := 6.0               ## m/s the fastest straight up / down
const ACC := 2.5                    ## m/s² — slows into a pad, speeds up out of it
const DWELL := 20.0                 ## s parked on a pad (Zeke: "sit ~20 s")
const HOP := 8.0                    ## m straight up off / down onto a pad before the transition
const SLOPE := 0.6                  ## climb / descent transition (rise per metre)
const CAR_R := 3.0                  ## m — the car's bounding sphere (CB13 sweeps this along every leg)
const MIN_GAP := 6.0                ## s — a pad is empty at least this long between two cars
const VIS := 300.0                  ## m — nothing drawn further out (a 5 m car is ~2 px there in the headset)
const NEAR_END := 70.0              ## m — the real model nearer than this, the vertex-colour copy beyond
const STEP := 1.0                   ## m between baked leg samples
const TURN_ACC := 3.0               ## m/s² — the most a corner of a leg turns the car's velocity (fillet radius v²/a): a sharp
                                    ## corner swung a webbed rider round the car on his short rope and snapped it (11-01)
## the fleet: model (props/flycars/<m>.glb + <m>_far.glb) → [width, length, height] m (world_objects/flycars/build_flycars.py)
const MODELS := {"skyliner": [3.03, 5.6, 1.56], "airspeeder": [3.88, 4.6, 1.03], "atra": [1.88, 5.4, 1.57], "glider": [2.6, 5.2, 1.12],
	"raven": [1.94, 4.9, 1.13], "wedge": [2.89, 4.6, 1.36], "davis": [2.63, 5.0, 1.7],
	"firefighter": [4.4, 7.0, 3.72], "police": [3.97, 5.0, 1.21]}
const FLEET := ["skyliner", "airspeeder", "atra", "glider", "raven", "wedge", "davis"]   ## the 7 PAD cars, one each
## (flycars-1110, VR-230) ZEKE'S OWN two (Meshy, 11-08): a POLICE car and a FIRE RESCUE car fly as THROUGH traffic — the
## first car of the first two interstate shuttles (Skyway 1, then the next) wears them; every other through car keeps its
## fleet model. The car COUNT, the plan and every pose are unchanged (models don't enter the planner). Own speeds (fire
## slower/heavy, police fast) and the fire car reaching high floors (DK-40) are later: a shuttle's cars share its timing.
const SERVICE := ["police", "firefighter"]
## (flycarsfx-1110, VR-230 — Zeke 11-10 "siren sounds and flashes for when they are in an emergency call") lamps, lightbar
## + siren: flycar_fx.gd (a child of each service car's body, clients). on_call: is car k on an emergency call at clock t —
## a pure function of (car, shared clock) in FlycarFX.call_at (tests: FX.force_call[k], env IRIS_FLYCAR_CALL=all|none).
const FX := preload("res://scripts/flycar_fx.gd")
var _call_env := OS.get_environment("IRIS_FLYCAR_CALL")
func on_call(k: int, t: float) -> bool:
	return k >= 0 and k < cars.size() and FX.call_at(k, str(cars[k].model), t, _call_env)
const ROSTER := ["skyliner", "airspeeder", "atra", "glider", "raven", "wedge", "davis", "police", "firefighter"]   ## FLEET + SERVICE
## (vehicles-1105) each model's mass, kg (a hover car ≈ a car + its lift fans; the airspeeder is an open racer)
const MASS := {"skyliner": 2600.0, "airspeeder": 1100.0, "atra": 1900.0, "glider": 1500.0, "raven": 1400.0, "wedge": 1800.0, "davis": 2200.0,
	"police": 1700.0, "firefighter": 6500.0}       ## (flycars-1110) the 7 m fire car carries pumps + water: the heaviest
const SAG_PER_KG := 0.0006          ## m of sag per kg standing on it (80 kg → 4.8 cm; the spring K = g / this ≈ 16 kN/m)
const ZETA := 0.35                  ## the hover spring's damping ratio (a landing rider bobs it ~2 times)
const TILT_MAX := 0.10              ## rad — the most riders' weight tips it (≈ 6°)
const DY_MAX := 0.6                 ## m — the most a load sags it / a landing kicks it
const CLEAR := 0.5                  ## m kept between the hull's underside and the top of a person's head under it
const HEAD := 1.9                   ## m — a person's height for that (feet + this)
const LOOK_S := [0.0, 0.3, 0.6, 1.0]   ## s ahead on its plan the hover-correct looks (the server's offsets reach clients late)
const HOLD_UP := 8.0                ## m/s — the most the hover-correct lifts it; it sinks back at HOLD_DOWN
const HOLD_DOWN := 1.5
const HOLD_ACC := 6.0               ## m/s² — the hold eases in/out (riders on top are carried, never jolted)
const SEND_HZ := 10.0
## the pads, in TOUR order (wanted rooftop centres, City-local x/z; the nearest suitable tower is used): Lumen Avenue's
## core → the Heights east → far north-east → far north → west → centre → west → east (every leg ≥ ~80 m)
## (aurspace-1107) the far-north pad (−18.75, −281) moved out of Aurelion's future base to the west row (−90, −244), the centre pad
## (18.75, −170) one block west to (−18.75, −170) — so the tour still rides the interstates (city_big.gd WEST_ROW / MOVED_BLOCKS)
const PAD_WANT := [Vector2(-18.75, 15.0), Vector2(56.25, -133.0), Vector2(93.75, -244.0), Vector2(-90.0, -244.0),
	Vector2(-56.25, -207.0), Vector2(-18.75, -170.0), Vector2(-56.25, -133.0), Vector2(93.75, -133.0)]
## (oldcityD1b-1114) with D1 AURELION SQUARE on (IRIS_OLDCITY_D1=1) pads 2 / 3 / 4 stand on D1's land (city_big.gd D1B_PADS: two on
## the square's west strip, the garage in the east block) — the tour's order + kinds are the same, only those three places move
const PAD_WANT_D1 := [Vector2(-18.75, 15.0), Vector2(56.25, -133.0), Vector2(109.5, -280.0), Vector2(-47.5, -275.0),
	Vector2(-47.5, -216.5), Vector2(-18.75, -170.0), Vector2(-56.25, -133.0), Vector2(93.75, -133.0)]
## (city_big.gd d1_on — copied, not preloaded: city_big preloads this script)
static func d1_on() -> bool: return OS.get_environment("IRIS_OLDCITY_D1") == "1" and OS.get_environment("IRIS_NO_TALLCORE") != "1"
static func pad_want() -> Array: return PAD_WANT_D1 if d1_on() else PAD_WANT
var _d1 := d1_on()
const PAD_SHAPES := ["box", "round"]   ## flat roofs (a round's lit crown is the deck's base)

static var current: Node3D          ## the live network (powers.gd: a web on "car:K" is checked / drawn against it)

var pads: Array = []                ## [{top (City-local), r, tower}]
var legs: Array = []                ## [{from, to, pts, tt (s from the leg's lift-off), dur, yaw, cruise_y, pitch, len}]
var lap := 0.0                      ## s — one whole tour (every pad's dwell + every leg)
var starts := PackedFloat32Array()  ## s into the lap when the dwell on legs[i].from begins
var cars: Array = []                ## [{model, off (s), body}]
var conflicts: Array = []           ## planning misses (tests)
var hold_t := -1.0                  ## ≥ 0: every car frozen at this clock time (stills)
var _obs: Array = []                ## AABBs (City-local)
var _donut := {}
var _kit: Kit
var _tick := 0
var placed_t := 0.0                 ## the clock time the cars were last placed at (tests: kinematic = exactly the clock pose)
var carry_t := -1.0                 ## (skyfix-1105) the clock time of the car pose a rider's carried body matches now (Net.send_ride)
var load_st: Array = []             ## (vehicles-1105) per car {dy, vy, pitch, vp, roll, vr, hold, kg, riders, rv}: the server's / offline
var off_tgt := PackedFloat32Array() ## per car [dy, pitch, roll]: what the server says (clients) / computes (server, offline)
var off_now := PackedFloat32Array() ## the same, smoothed: what is applied on top of the clock pose
var _send_t := 0.0
var _sent_zero := true

## (lumenfx-1106) threaded = the PLAN (levels, tour, legs, timetable, through traffic: ~100 ms of pure arithmetic over
## this node's own arrays — no scene tree, no Kit, no Settings) runs on a WorkerThreadPool task while the city goes on
## building (city_big starts it before _cars' ~450 ms of model loads); finish() — city_big's last step — waits for it and
## builds the car bodies on the main thread. Same plan either way (IRIS_SKY_SYNC=1 / the test high pad: in line).
var _plan_task := -1
var planned := false                ## (tests) the plan is in + the cars are built
func build(big: Node3D, all_towers: Array, threaded := false) -> void:
	current = self
	process_physics_priority = -50                        # move BEFORE the players' rigs step their webs (as the crane)
	set_physics_process(false)                            # (nothing to move until finish())
	_obstacles(big, all_towers)
	_kit = Kit.new(self, "SkyPads", "metal"); _kit.vis_end = 300.0
	if PARKING: _kit.cell = 2000.0; _kit.cell_origin = Vector3(-1000, 0, -1000); _kit.vis_end = 0.0   # (skylevels-1111: ALL parking = one batch per material — 2 draws; RB2)     # (per-pad cells: a pad on a 120 m roof isn't drawn from across the city — 11-01 Kowloon street A/B)
	var used := []
	var tp := Time.get_ticks_usec()
	var pw := pad_want()
	for i in pw.size():
		_pick_pad(all_towers, pw[i], used)
		if i == HELI_AFTER: _tower_pads(all_towers)
	if PARKING: _extra_bays(all_towers)
	if FOLD and PARKING and _markers_on(): _kit_open = true      # (skyrb-1111) flushed in finish() WITH the markers in its neon batch
	else: _kit.flush()
	plan_ms["pads"] = (Time.get_ticks_usec() - tp) / 1000
	# (skycode-1111) IRIS_SKY_TEST_HIGH (skyfix-1105's synthetic helix tower) is retired with the helix: the real 855 m pad +
	# its lift shafts are in every plan, and CB15 tests them
	if threaded and OS.get_environment("IRIS_SKY_SYNC") != "1":
		_plan_t0 = Time.get_ticks_usec()
		_plan_task = WorkerThreadPool.add_task(_plan, false, "sky lanes plan")
	else:
		_plan(); finish()

var _plan_t0 := 0
## (skyrb-1111, RB2 — the render budget: lumen_north_street + lumen_tower_gallery were 7–9 draws over) FOLD the sky's dressing
## into as few draws as there are materials: on clients every Sky Code marker (the 4 cells of gates, the lift rings + beacons)
## joins the parking kit's ONE always-drawn neon batch, the holo tunnels + the 4 lift signs are ONE baked mesh (tubes, exit
## arrows, sign glyphs: one shader; the 4 Label3Ds + outlines were up to 8 draws, the tunnels 2) ⇒ sky = 3 draws. IRIS_SKY_NOFOLD=1: the old separate batches
## (the A/B — numbers in the commit)
var FOLD := OS.get_environment("IRIS_SKY_NOFOLD") != "1"
var _kit_open := false              ## the parking kit waits for the markers (flushed in finish())
func _markers_on() -> bool: return DisplayServer.get_name() != "headless" and OS.get_environment("IRIS_SKY_NO_MARKERS") != "1"
func _plan() -> void:
	var t00 := Time.get_ticks_usec()
	if pads.size() >= 2:
		var t0 := Time.get_ticks_usec()
		if levels.is_empty(): _fit_levels()
		_pairs()                                        # (tunnels2-1111) the UP / DOWN tunnel pairs: the legs turn + the shuttles U-turn in them
		plan_ms["levels"] = (Time.get_ticks_usec() - t0) / 1000; t0 = Time.get_ticks_usec()
		# (aurspace-1107) the tour picks its order from distances + interstate FITS (a lane geometrically long enough) only; a pair
		# it picks can still have no clear leg (a 700 m supertall across it) or no clear ride on its lane. A pair with no clear leg
		# is BANNED; while fewer than 3/4 of the pad legs ride an interstate (CB13i), a pair whose ride failed counts as no fit.
		# The tour + legs are planned again (≤ 4 more times) and the best plan kept (no failed leg, then the most rides; a tie
		# keeps the earlier). A plan that needs none of this is the first attempt's, unchanged (same order, legs, hash).
		var banned := {}; var unfit := {}
		# (tunnels2-1111) with a level change only in a tunnel pair (one every ~10 blocks), a pad pair with no shared street
		# and no turn at a pair has NO route: banned up front, so the tour never picks it (it used to fail + re-plan)
		banned = _route_bans()
		plan_ms["no_route"] = banned.size()
		var c_keep := conflicts.size()
		var best_order := PackedInt32Array(); var best_score := -INF; var last_order := PackedInt32Array()
		for attempt in 5:
			var order := _tour(banned, unfit)
			plan_ms["tour"] = int(plan_ms.get("tour", 0)) + (Time.get_ticks_usec() - t0) / 1000; t0 = Time.get_ticks_usec()
			var res := _plan_order(order, c_keep)
			last_order = order
			var failed: Array = res.failed; var no_ride: Array = res.no_ride
			var score: float = float(res.rides) - 1000.0 * failed.size()
			if score > best_score: best_score = score; best_order = order
			plan_ms["replans"] = attempt
			var want_more: bool = res.rides * 4 < res.flat * 3
			var news := false
			for f in failed:
				if not banned.has(f): news = true
				banned[f] = true; banned[Vector2i(f.y, f.x)] = true; replan_bans.append(f)
			if failed.is_empty() and want_more:
				for f in no_ride:
					if not unfit.has(f): news = true
					unfit[f] = true; unfit[Vector2i(f.y, f.x)] = true
			if (failed.is_empty() and not want_more) or not news: break
		if last_order != best_order: _plan_order(best_order, c_keep)        # (deterministic: the best attempt's legs again)
		plan_ms["legs"] = (Time.get_ticks_usec() - t0) / 1000
	var t1 := Time.get_ticks_usec()
	_schedule()
	plan_ms["schedule"] = (Time.get_ticks_usec() - t1) / 1000
	var t2 := Time.get_ticks_usec()
	if pairs.is_empty() and not levels.is_empty(): _pairs()
	_pair_tubes()                                     # (tunnels2-1111: + the turn pairs the final legs built)
	_shaft_ports()
	plan_ms["columns"] = (Time.get_ticks_usec() - t2) / 1000
	plan_ms["plan"] = (Time.get_ticks_usec() - t00) / 1000

## (aurspace-1107) plan every leg of one tour order: {failed: pairs with no clear leg, no_ride: interstate-fit pairs that went
## local, rides: legs on an interstate, flat: legs that could (not a high pad's helix)}
func _plan_order(order: PackedInt32Array, c_keep: int) -> Dictionary:
	legs.clear(); leg_ms.clear(); conflicts.resize(c_keep); turn_cols.clear(); shaft_info.clear()
	pairs = pairs.filter(func(p): return p.why != "turn")         # (tunnels2-1111: the turn pairs come back with the legs that need them)
	var failed := []; var no_ride := []; var rides := 0; var flat := 0
	for j in order.size():
		var a: int = order[j]; var b: int = order[(j + 1) % order.size()]
		var tl := Time.get_ticks_usec()
		var nc := conflicts.size()
		# (skycode-1111, DK-65) THE SKY CODE: every leg flies the STREETS at its heading's level, changes level only in a
		# column (its pad's, a junction's turn column, a lift shaft); a high pad's legs ride its LIFT SHAFT (no helix)
		if is_high(a) or is_high(b): _shaft_leg(a, b)
		else:
			flat += 1
			if _code_leg(a, b):
				if int(legs[legs.size() - 1].lane) >= 0: rides += 1
				elif not _lane_cands(pads[a].top, pads[b].top).is_empty(): no_ride.append(Vector2i(a, b))
		if conflicts.size() > nc: failed.append(Vector2i(a, b)); plan_ms["first_fail"] = plan_ms.get("first_fail", conflicts[conflicts.size() - 1])
		leg_ms.append((Time.get_ticks_usec() - tl) / 1000)
	return {"failed": failed, "no_ride": no_ride, "rides": rides, "flat": flat}

## the plan is in (waits for the worker if it's still going): build the cars, print the plan line
## (bootchunks-1106) the plan's worker is done (finish() won't block)
func plan_ready() -> bool:
	return _plan_task < 0 or WorkerThreadPool.is_task_completed(_plan_task)

func finish() -> void:
	if planned: return
	if _plan_task >= 0:
		var tw := Time.get_ticks_usec()
		WorkerThreadPool.wait_for_task_completion(_plan_task); _plan_task = -1
		plan_ms["waited"] = (Time.get_ticks_usec() - tw) / 1000                      # main-thread ms spent waiting at the end
		plan_ms["thread_wall"] = (Time.get_ticks_usec() - _plan_t0) / 1000
	var t1 := Time.get_ticks_usec()
	_build_cars()
	plan_ms["cars"] = (Time.get_ticks_usec() - t1) / 1000
	var ph := 0
	for lg in legs: ph = hash([ph, lg.pts, lg.tt])
	for c in cars: ph = hash([ph, c.model, c.off, c.get("ph", 0.0)])
	plan_ms["hash"] = ph
	print("[sky] tour %s · plan ms %s legs %s · %d cars (%d through) · %s" % [legs.map(func(lg): return lg.from), plan_ms, leg_ms, cars.size(), cars.filter(func(c): return c.get("thru", false)).size(), info_shuttles])
	if DisplayServer.get_name() != "headless" and (bool(Settings.get_value("graphics", "sky_lane_lights")) or OS.get_environment("IRIS_SKY_LANE_LIGHTS") == "1"): _lane_lights()
	if _markers_on():     # (skycode-1111: the Sky Code's markers, on by default)
		var tm := Time.get_ticks_usec()
		_code_markers()
		print("[sky] code markers: %d in %d ms (main thread)" % [code_markers, (Time.get_ticks_usec() - tm) / 1000])
		tm = Time.get_ticks_usec()
		_holo_tunnels()
		print("[sky] holo tunnels: %d pairs, %d tubes (%d to the 800 m tier), %d exit arrows in %d ms; dropped %s" % [pairs.size(), columns.size(), columns.filter(func(c): return c.hi > float(TIER_BASE[3])).size(), holo_exits, (Time.get_ticks_usec() - tm) / 1000, columns_dropped])
	if _kit_open: _kit.flush(); _kit_open = false                # (skyrb-1111) parking + every Sky Code marker: ONE neon + ONE concrete batch
	set_physics_process(true)
	planned = true

func _exit_tree() -> void:
	if _plan_task >= 0: WorkerThreadPool.wait_for_task_completion(_plan_task); _plan_task = -1

# ---------------------------------------------------------------- obstacles
func _obstacles(big: Node3D, all_towers: Array) -> void:
	for t in all_towers:
		var c: Vector3 = t.c; var s: Vector3 = t.s
		var shape: String = t.get("shape", "box")
		if shape == "donut": continue                                     # the ring is checked as a ring (below)
		var extra := 2.0 + (14.5 if shape == "stepped" else 0.0) + float(t.get("pent", 0.0))   # spires / plant rooms / crowns
		_obs.append({"box": AABB(Vector3(c.x - s.x * 0.5, c.y, c.z - s.z * 0.5), Vector3(s.x, s.y + extra, s.z)), "t": t})
	for b in big.bridges:
		var bx := AABB(b.at - b.size * 0.5, b.size)
		# (skycode-1111, Sky Code rule 10) a SKYWALK keeps SW_CLEAR m between the car sphere and its deck underside / roof:
		# its box grows that much up and down (a street level that can't keep it is CLOSED on that street: _fit_levels)
		if b.get("skywalk", false): bx = AABB(bx.position - Vector3(0, SW_CLEAR, 0), bx.size + Vector3(0, 2.0 * SW_CLEAR, 0))
		_obs.append({"box": bx, "t": null, "sw": b.get("skywalk", false)})
	var core = big.get_parent()
	if core and "SKY_BRIDGES" in core:
		for sb in core.SKY_BRIDGES: _obs.append({"box": AABB(Vector3(-10.75, sb[1] - 1.2, sb[0] - 1.6), Vector3(21.5, 2.4, 3.2)), "t": null})
	var dn: Dictionary = big.features.get("donut", {})
	if not dn.is_empty():
		var at: Vector3 = Vector3(dn.centre.x, 0, dn.centre.z)
		_obs.append({"box": AABB(at - Vector3(13, 0, 13), Vector3(26, dn.base_h + 1.0, 26)), "t": null})
		_donut = dn

## is a sphere of radius r at p (City-local) clear of every planned obstacle? (skip = towers / pad indices to ignore;
## obs = a pre-filtered list, default all)
func clear_at(p: Vector3, r: float, skip := [], obs = null) -> bool:
	for o in (_obs if obs == null else obs):
		if _skipped(o, skip): continue
		if (o.box as AABB).grow(r).has_point(p): return false
	return not _donut_hit(p, r)

static func _skipped(o: Dictionary, skip: Array) -> bool:
	return (o.t != null and o.t in skip) or (o.has("pad") and o.pad in skip)

func _donut_hit(p: Vector3, r := CAR_R) -> bool:
	if _donut.is_empty(): return false
	var d: Vector3 = p - _donut.centre
	if abs(d.z) >= _donut.depth * 0.5 + r: return false
	var q := Vector2(d.x, d.y).length()
	return q > _donut.r_in - r and q < _donut.r_out + r

# ---------------------------------------------------------------- pads
## the flat-roofed tower (box without a plant room / glass round; roof 50–130 m, ≥ 16 m across) nearest `want`
func _pick_pad(all_towers: Array, want: Vector2, used: Array) -> void:
	var best = null; var bd := INF
	for t in all_towers:
		if not (String(t.get("shape", "box")) in PAD_SHAPES) or t.has("pent") or t in used: continue
		if t.s.y < 50.0 or t.s.y > 130.0 or minf(t.s.x, t.s.z) < 16.0: continue
		var d := Vector2(t.c.x, t.c.z).distance_to(want)
		if d < bd: bd = d; best = t
	if best == null or bd > 40.0: conflicts.append("no pad tower near %s" % want); return
	used.append(best)
	if PARKING and _park_stop(best, PARK_KIND[pads.size() if pads.size() < PARK_KIND.size() else 0]): return
	var top: Vector3 = best.c + Vector3(0, best.s.y + 0.5, 0)
	var r := minf(6.0, minf(best.s.x, best.s.z) * 0.5 - 1.5)
	pads.append({"top": top, "r": r, "tower": best})
	# its AIRSPACE (a parked car + the column it lands down) is an obstacle for every other leg — 11-01 CB13f: a leg cruised
	# 5 m over a deck, through the car parked there (legs to / from this pad skip it with its tower)
	# (… and tall enough — deck + HOP + 14 m — that a leg crossing over it passes above the cars coming down onto it: 11-01 two
	#  cars 7.8 m apart over pad 1, a through-leg on the same altitude layer as the descent)
	_obs.append({"box": AABB(top - Vector3(r + 1.0, 0.5, r + 1.0), Vector3(2.0 * r + 2.0, HOP + 14.0, 2.0 * r + 2.0)), "t": null, "pad": pads.size() - 1})
	_kit.cyl(top - Vector3(0, 0.25, 0), r, 0.5, Color(0.2, 0.22, 0.26, 0.0), "concrete", true, false, -1.0)          # the deck (you can land on it; dark so the lit rim + H read)
	var segs := 24
	for i in segs:                                                                              # the lit rim
		var a := TAU * (i + 0.5) / segs
		_kit.box(top + Vector3(cos(a) * (r - 0.25), 0.03, sin(a) * (r - 0.25)), Vector3(0.18, 0.06, 2.0 * r * sin(PI / segs) * 0.7),
			PAD_GREEN, "neon", false, Basis(Vector3.UP, -a), false, -1.0)     # (skycode-1111: aviation green, was cyan)
	for s in [-1.0, 1.0]: _kit.box(top + Vector3(s * 1.1, 0.02, 0), Vector3(0.35, 0.04, 3.2), Color(1.0, 0.85, 0.35), "neon", false, Basis(), false, -1.0)   # the H
	_kit.box(top + Vector3(0, 0.02, 0), Vector3(1.9, 0.04, 0.35), Color(1.0, 0.85, 0.35), "neon", false, Basis(), false, -1.0)
	for k in 4:                                                                                 # corner beacons
		var a := TAU * (k + 0.5) / 4.0
		_kit.box(top + Vector3(cos(a) * (r + 0.3), 0.35, sin(a) * (r + 0.3)), Vector3(0.25, 0.7, 0.25), Color(1.0, 0.2, 0.25), "neon", false, Basis(), false, -1.0)

## (tower2-1105) LUMEN TOWER's three HELIPADS (855 m, on arms off its roof deck — stage_tower.gd draws + collides them). The
## WEST one joins the tour after pad HELI_AFTER (the far-north pad → the tower → the west pad: both on its west side, so no
## leg crosses the tower); the north + south ones are landable (same deck, clear airspace) but off the tour. A leg that climbs
## from a ~100 m roof to 855 m does the climb in a column HALFWAY between the pads (_climb_corners), never in a pad's column
## (a pad stays free for the next car — the MIN_GAP rule).
const HELI_AFTER := 3
var tower_pads: Array = []          ## [{top, r, in_tour}] all three
func _tower_pads(all_towers: Array) -> void:
	for t in all_towers:
		if not t.has("helipads"): continue
		var r: float = t.get("heli_r", 6.0)
		for i in (t.helipads as Array).size():
			var top: Vector3 = t.helipads[i]
			tower_pads.append({"top": top, "r": r, "in_tour": i == 0})
			if i == 0:
				pads.append({"top": top, "r": r, "tower": t, "heli": true})
				_obs.append({"box": AABB(top - Vector3(r + 1.0, 0.5, r + 1.0), Vector3(2.0 * r + 2.0, HOP + 14.0, 2.0 * r + 2.0)), "t": null, "pad": pads.size() - 1})
			else:
				_obs.append({"box": AABB(top - Vector3(r + 1.0, 1.0, r + 1.0), Vector3(2.0 * r + 2.0, 3.0, 2.0 * r + 2.0)), "t": t})
		return

# ---------------------------------------------------------------- legs
## (skyway-1105) a leg's samples → its timetable: speed, time, heading + pitch per sample; appended to `legs`
func _finish_leg(a: int, b: int, pts: PackedVector3Array, Y: float, extra: Dictionary, caps := PackedFloat32Array()) -> void:
	var lg := _timed(pts, false, caps)
	lg.merge({"from": a, "to": b, "yaw": lg.yaws[0], "yaw_end": lg.yaws[pts.size() - 1], "cruise_y": Y})
	lg.merge(extra)
	if int(lg.lane) >= 0: _cruise_window(lg)
	legs.append(lg)

## samples → {pts, tt (s), dur, pitch, yaws, len}: speed per sample (_speeds), time along it, nose-down while speeding up /
## nose-up while slowing (a few degrees: it reads as thrust, not as a drawn line), heading along the travel.
## closed = a loop (the shuttles): no slow ends
func _timed(pts: PackedVector3Array, closed: bool, caps := PackedFloat32Array()) -> Dictionary:
	var n := pts.size()
	var dist := PackedFloat32Array(); dist.resize(n); dist[0] = 0.0
	for i in range(1, n): dist[i] = dist[i - 1] + pts[i].distance_to(pts[i - 1])
	var vel := _speeds(pts, dist, closed, caps)
	var tt := PackedFloat32Array(); tt.resize(n); tt[0] = 0.0
	for i in range(1, n): tt[i] = tt[i - 1] + (dist[i] - dist[i - 1]) / maxf(0.5 * (vel[i] + vel[i - 1]), 0.3)
	var pitch := PackedFloat32Array(); pitch.resize(n)
	for i in n:
		var j := mini(i + 2, n - 1); var k := maxi(i - 2, 0)
		var dv := (vel[j] - vel[k]) / maxf(tt[j] - tt[k], 1e-3)
		var horiz := Vector2(pts[j].x - pts[k].x, pts[j].z - pts[k].z).length() > 0.1
		pitch[i] = clampf(-dv * 0.035, -0.09, 0.09) if horiz else 0.0
	return {"pts": pts, "tt": tt, "dur": tt[n - 1], "pitch": pitch, "yaws": _headings(pts), "len": dist[n - 1]}

## corners → samples every STEP m with every corner ROUNDED (a quadratic Bézier fillet of radius v²/TURN_ACC at the speed
## the car has there, ≤ 45 % of either side) — the velocity never turns abruptly, so a rider on a web isn't whipped round
static func _smooth(corners: Array) -> PackedVector3Array:
	var n := corners.size()
	var dist := [0.0]
	for i in range(1, n): dist.append(float(dist[i - 1]) + (corners[i] as Vector3).distance_to(corners[i - 1]))
	var L: float = dist[n - 1]
	var out := PackedVector3Array(); out.append(corners[0])
	var cur: Vector3 = corners[0]
	for i in range(1, n - 1):
		var a: Vector3 = corners[i - 1]; var v: Vector3 = corners[i]; var b: Vector3 = corners[i + 1]
		var din := v - a; var dout := b - v
		if din.length() < 0.01 or dout.length() < 0.01: continue
		var d_end := minf(float(dist[i]), L - float(dist[i]))
		var spd := minf(SPEED, sqrt(VERT * VERT + 2.0 * ACC * d_end))
		var r := minf(spd * spd / TURN_ACC, minf(din.length(), dout.length()) * 0.45)
		r = _tube_fillet(r, din, dout)
		var p0 := v - din.normalized() * r; var p2 := v + dout.normalized() * r
		_line_to(out, cur, p0)
		var k := int(ceil(r * 1.6 / STEP))
		for j in range(1, k + 1):
			var u := float(j) / k
			out.append(p0.lerp(v, u).lerp(v.lerp(p2, u), u))
		cur = p2
	_line_to(out, cur, corners[n - 1])
	return out

static func _line_to(out: PackedVector3Array, from: Vector3, to: Vector3) -> void:
	var k := int(ceil(from.distance_to(to) / STEP))
	for j in range(1, k + 1): out.append(from.lerp(to, float(j) / k))

## corners → samples every STEP m (straight segments)
static func _polyline(corners: Array) -> PackedVector3Array:
	var out := PackedVector3Array(); out.append(corners[0])
	for i in range(1, corners.size()):
		var p0: Vector3 = corners[i - 1]; var p1: Vector3 = corners[i]
		var k := int(ceil(p0.distance_to(p1) / STEP))
		for j in range(1, k + 1): out.append(p0.lerp(p1, float(j) / k))
	return out

## samples of a leg inside an obstacle (+ CAR_R). The two pads' own towers only count away from their pad column
## (the car sits ON those roofs at the ends)
## (triage-1106) first = stop at the first blocked sample (every caller but the tests only compares with 0). A leg's `near`
## obstacles go into a 32 m x/z grid ONCE (boxes grown by CAR_R, the larger radius) and each sample only asks its cell's —
## the exact test is still clear_at. Lumen Tower's high helipads (stage-1105) made the spiral search sweep ~190 helices of
## ~3,000 samples against every nearby obstacle: _skylanes went 35 → 1,240 ms, one frozen boot frame.
const NEAR_CELL := 32.0
var _near_of: Array = []                ## the `near` list the grid below was built for
var _near_grid := {}
func _near_cells(near: Array) -> Dictionary:
	if is_same(near, _near_of): return _near_grid
	_near_of = near; _near_grid = {}
	for o in near:
		var g: AABB = (o.box as AABB).grow(CAR_R)
		for gx in range(floori(g.position.x / NEAR_CELL), floori(g.end.x / NEAR_CELL) + 1):
			for gz in range(floori(g.position.z / NEAR_CELL), floori(g.end.z / NEAR_CELL) + 1):
				var k := Vector2i(gx, gz)
				if not _near_grid.has(k): _near_grid[k] = []
				_near_grid[k].append(o)
	return _near_grid

func _leg_bad(pts: PackedVector3Array, a: int, b: int, near: Array, first := false) -> int:
	# (lumenfx-1106) the same test as before (a sample inside a pad's column under its HOP skips that pad's tower and
	# shrinks to a 0.5 m sphere, every other sample is a CAR_R sphere vs its 32 m cell's obstacles + the donut) with the
	# per-sample allocations hoisted: ~4.5 → ~1.5 µs a sample (a high pad's helix legs are ~3,100 samples)
	var bad := 0
	var grid := _near_cells(near)
	var none := []
	var A: Vector3 = pads[a].top; var ar: float = pads[a].r; var ay: float = A.y + HOP + 0.5
	var B: Vector3 = pads[b].top; var br: float = pads[b].r; var by: float = B.y + HOP + 0.5
	var sk_a := [pads[a].tower]; var sk_b := [pads[b].tower]; var sk_ab := [pads[a].tower, pads[b].tower]
	for p in pts:
		var in_a := p.y < ay and Vector2(p.x - A.x, p.z - A.z).length() < ar
		var in_b := p.y < by and Vector2(p.x - B.x, p.z - B.z).length() < br
		var cell: Array = grid.get(Vector2i(floori(p.x / NEAR_CELL), floori(p.z / NEAR_CELL)), none)
		var hit := false
		if not (in_a or in_b):
			for o in cell:
				if (o.box as AABB).grow(CAR_R).has_point(p): hit = true; break
			if not hit: hit = _donut_hit(p, CAR_R)
		else:
			hit = not clear_at(p, 0.5, sk_ab if (in_a and in_b) else (sk_a if in_a else sk_b), cell)
		if hit:
			bad += 1
			if first: return bad
	return bad

## the lowest cruise height in [lo, hi] (2 m steps) at which a level path through these (x, z) samples clears every
## obstacle by CAR_R: each sample's blocked height intervals are gathered ONCE (the obstacles over it), then the
## candidate heights are tested against them (≈ 1 ms, not a sphere test per height). −1 = none.
func _fit_height(pts: PackedVector3Array, lo: float, hi: float, skip: Array) -> float:
	var ivs := _blocked_ivs(pts, skip)
	var y := ceilf(lo)
	while y <= hi:
		if _height_ok(pts, ivs, y): return y
		y += 2.0
	return -1.0

## the blocked height intervals [lo, hi] over any of these (x, z) samples (every obstacle grown by CAR_R) — independent of
## the height tried, so (lumenfx-1106) _fit_levels gathers them ONCE per corridor instead of per try × level
func _blocked_ivs(pts: PackedVector3Array, skip: Array, no_sw := false) -> Array:
	var ivs := []
	var area := AABB(pts[0], Vector3.ZERO)
	for p in pts: area = area.expand(p)
	area = area.grow(CAR_R + 1.0); area.position.y = -10.0; area.size.y = 1000.0
	for o in _obs:
		if _skipped(o, skip) or (no_sw and o.get("sw", false)): continue
		if not (o.box as AABB).intersects(area): continue
		var g: AABB = (o.box as AABB).grow(CAR_R)
		for p in pts:
			if p.x > g.position.x and p.x < g.end.x and p.z > g.position.z and p.z < g.end.z: ivs.append(Vector2(g.position.y, g.end.y)); break
	return ivs

func _height_ok(pts: PackedVector3Array, ivs: Array, y: float) -> bool:
	for iv in ivs:
		if y > iv.x and y < iv.y: return false
	if not _donut.is_empty():
		for p in pts:
			if _donut_hit(Vector3(p.x, y, p.z)): return false
	return true

# ---------------------------------------------------------------- HIGH PADS (Lumen Tower's 855 m roof helipad)
## (skycode-1111, DK-65) a pad far above the lane stack is reached by a LIFT SHAFT (SHAFTS, below) — the skyfix-1105 helix
## is RETIRED (Zeke approved the Sky Code 11-11: "they don't spiral up").
const HIGH_PAD := 180.0             ## m (City-local) — a pad deck above this is HIGH (Lumen's pad roofs are 50–130 m)
func is_high(i: int) -> bool: return i >= 0 and i < pads.size() and float(pads[i].top.y) > HIGH_PAD

# ---------------------------------------------------------------- (skyway-1105) THE SKY INTERSTATES
## Zeke 11-05: "invisible lanes — a flying-car INTERSTATE where they fly at a certain altitude in a specific direction so
## cars on the same interstate going opposite directions don't hit each other — like Coruscant."
## The FAA's hemispherical rule (14 CFR 91.159: eastbound courses odd thousands, westbound even) made QUADRANTAL here —
## our interstates run N/S or E/W, so each of the 4 DIRECTIONS owns one altitude LEVEL over all of Lumen:
##   north (−Z) LEVELS[0] · east (+X) [1] · south (+Z) [2] · west (−X) [3]   (LEVEL_SEP apart)
## ⇒ opposite directions on one interstate are 2 levels (2·LEVEL_SEP) apart; where two interstates cross, ≥ 1 level.
## Like 91.159's exemption for climbs and turns, the CLIMB / DESCENT happens OFF the corridor: a car lifts straight up off
## its pad and climbs (beside the corridor, ≥ RAMP_LAT m out — never through another level over the centreline) to its
## direction's level, then MERGES onto the centreline at a shallow angle, cruises, DIVERGES off at its level, descends
## beside the corridor and lands. The lanes are INVISIBLE (no geometry); a leg that can't use any interstate (too short
## along every one) keeps its old straight pad-to-pad path ("local", lane −1).
## (cited sources: /data/projects/vr_iris/research/skyway_interstates_2026-11-05.md)
const INTERSTATES := [                       ## [name, axis ("ns" runs along Z, "ew" along X), its line (x for ns / z for ew), from, to]
	["Skyway 1", "ns", -37.5, 45.0, -310.0], ["Skyway 3", "ns", 37.5, 45.0, -310.0], ["Skyway 5", "ns", 75.0, 45.0, -310.0],
	["Crosstown 11", "ew", -112.5, -95.0, 125.0], ["Crosstown 15", "ew", -151.0, -95.0, 125.0], ["Crosstown 26", "ew", -262.5, -95.0, 125.0],
	["Skyway 2", "ns", 0.0, 45.0, -310.0], ["Crosstown 22", "ew", -225.0, -95.0, 125.0]]
const DIR_NAMES := ["north", "east", "south", "west"]
const LEVEL_SEP := 10.0             ## m between the 4 direction levels (≥ 2·CAR_R + 2: two cars' spheres + 2 m)
const BAND := 1.0                   ## m — a cruising car is within this of its level (tests: CB13h)
const RAMP_LAT := 14.0              ## m — climbs/descents stay at least this far out from the corridor's centreline
const RAMP_RUN := 25.0              ## m along the corridor the climb takes (the rest of the height is straight up off the pad)
const RAMP_SLOPE := 0.8             ## the climb's slope (rise per metre)
const CRUISE_MIN := 12.0
const MERGE_MAX := deg_to_rad(32.0) ## the steepest merge onto / diverge off an interstate (from its centreline)            ## m of straight cruise a leg must get on an interstate to use it
var levels := PackedFloat32Array()  ## the 4 direction levels (City-local y), fitted at build
var lanes: Array = []               ## [{name, axis, at, a, b}] (City-local)

## the 4 levels: the lowest y that clears every obstacle along every corridor (its centreline + RAMP_LAT each side) by
## CAR_R, above every pad's airspace — then the other 3 levels above it, every one re-checked
func _fit_levels() -> void:
	var lo := 0.0                                         # (pads sit ≥ 18 m off every corridor: their airspace isn't in the way)
	for pd in pads: if float(pd.top.y) <= HIGH_PAD: lo = maxf(lo, float(pd.top.y) + HOP)   # (a HIGH pad's legs spiral down to the stack)
	for it in INTERSTATES: lanes.append({"name": it[0], "axis": it[1], "at": float(it[2]), "a": float(it[3]), "b": float(it[4])})
	var y0 := ceilf(lo)
	var lines := []; var ivs_of := []                     # (lumenfx-1106) each corridor's samples + blocked heights, once
	for ln in lanes:
		var line := PackedVector3Array()
		var d: float = absf(ln.b - ln.a); var nn := int(ceil(d / 2.0))
		for i in nn + 1:
			var u: float = lerpf(ln.a, ln.b, float(i) / nn)
			line.append(Vector3(ln.at, 0, u) if ln.axis == "ns" else Vector3(u, 0, ln.at))   # (the ramps beside it are swept per leg: _leg_bad)
		lines.append(line); ivs_of.append(_blocked_ivs(line, [], true))
	for tries in 40:
		var ok := true
		for li in lanes.size():
			for q in 4:
				if not _height_ok(lines[li], ivs_of[li], ceilf(y0 + q * LEVEL_SEP)): ok = false; break
			if not ok: break
		if ok: break
		y0 += 2.0
	levels.resize(4)
	for q in 4: levels[q] = y0 + q * LEVEL_SEP
	levels_code = levels[3] + CODE_UP
	tier_levels = [levels]
	for t in range(1, TIER_BASE.size()):
		var tl := PackedFloat32Array()
		for q in 4: tl.append(float(TIER_BASE[t]) + q * LEVEL_SEP)
		tier_levels.append(tl)
	_fit_streets()

## a point on lane ln at along-coordinate u (z for ns, x for ew), lateral offset `lat` (+x for ns, +z for ew), height y
static func _on(ln: Dictionary, u: float, lat: float, y: float) -> Vector3:
	return Vector3(ln.at + lat, y, u) if ln.axis == "ns" else Vector3(u, y, ln.at + lat)

static func _along(ln: Dictionary, p: Vector3) -> float: return p.z if ln.axis == "ns" else p.x
static func _lat(ln: Dictionary, p: Vector3) -> float: return (p.x if ln.axis == "ns" else p.z) - float(ln.at)

## the direction index (0 N, 1 E, 2 S, 3 W) of travel along lane ln in the sign sg of its along-coordinate
static func _dir_of(ln: Dictionary, sg: float) -> int:
	if ln.axis == "ns": return 0 if sg < 0.0 else 2      # north = −Z
	return 1 if sg > 0.0 else 3

## every interstate pad A → pad B could ride (along it far enough for climb + merge + CRUISE_MIN + diverge + descent,
## merges no steeper than MERGE_MAX): [cost, lane, sign, sa, sb, oa, ob, run, ma, mb]
func _lane_cands(A: Vector3, B: Vector3) -> Array:
	var cands := []
	for li in lanes.size():
		var ln: Dictionary = lanes[li]
		var sa := _along(ln, A); var sb := _along(ln, B)
		var sg := signf(sb - sa)
		var la := _lat(ln, A); var lb := _lat(ln, B)
		for scale in [1.0, 0.7, 0.5, 0.35]:
			var oa: float = (signf(la) if absf(la) > 0.5 else 1.0) * maxf(absf(la), RAMP_LAT)
			var ob: float = (signf(lb) if absf(lb) > 0.5 else 1.0) * maxf(absf(lb), RAMP_LAT)
			var run: float = RAMP_RUN * scale
			# the merge's run: ≥ |offset| / tan(MERGE_MAX) — a steeper "merge" is a CROSSING, and one nearly square to its
			# interstate flew ALONG the next one over at the wrong level (11-05 first run: a Crosstown 15 car at 140 m
			# down Skyway 1's centreline, whose southbound level is 150)
			var ma: float = maxf(absf(oa) / tan(MERGE_MAX), 15.0 + 25.0 * scale); var mb: float = maxf(absf(ob) / tan(MERGE_MAX), 15.0 + 25.0 * scale)
			var need: float = run + ma + CRUISE_MIN + mb + run
			if absf(sb - sa) < need: continue
			var e_in: float = sa + sg * (run + ma); var e_out: float = sb - sg * (run + mb)
			if minf(e_in, e_out) < minf(ln.a, ln.b) or maxf(e_in, e_out) > maxf(ln.a, ln.b): continue
			var cost: float = absf(sb - sa) + absf(la) + absf(lb) + (absf(oa - la) + absf(ob - lb)) * 2.0
			cands.append([cost, li, sg, sa, sb, oa, ob, run, ma, mb])
			break
	return cands

# ---------------------------------------------------------------- (skycode-1111, DK-65) THE LUMEN SKY CODE
## Zeke 11-11 ("they don't spiral up … we need traffic rules for 3D") approved the Sky Code
## (research/sky_traffic_rules_2026-11-11.md). The planner's share of it:
##   1 HEADING PICKS HEIGHT over EVERY street (not only the interstates): N levels[0] · E [1] · S [2] · W [3]
##   2 FLY THE STREETS: a leg is pad column → a short level "driveway" hop over its own block → street centrelines (one
##     street, or two through ONE junction) → a hop → the next pad's column. No straight pad-to-pad legs over the blocks.
##   3 ROOF FLOOR: anywhere else over a roof the car keeps ROOF_FLOOR m (its own pad's block excepted) — _overfly_bad
##   4 LEVEL CHANGES ONLY IN COLUMNS: the pad's own column (straight up / down), a junction's TURN COLUMN (stop, rise or
##     sink to the new heading's level, go), or a LIFT SHAFT (SHAFTS). Nobody climbs over a street or ramps over the lots.
##   5 no turn > 180° in one place (no spirals) — a leg turns at most once (90°) on the streets
##   7 SPEED LIMITS (DK-66): by TIER — TIER_SPD street 11.2 / 400 m 17.9 / 600 m 24.6 / 800 m 35.8 · columns / hops SPD_COLUMN (6) · shaft SHAFT_V (12)
##   9 the CODE band (levels_code = levels[3] + CODE_UP) is reserved for police / fire ON A CALL (DK-40 dispatches; today
##     they stay in their shuttles) — wired as data only
##  10 SKYWALKS: SW_CLEAR m between the car sphere and a walk (their boxes grow by it; a level that can't keep it is CLOSED
##     on that street — _fit_streets)
## Right-of-way (rule 6) is TIMING: the plan is a pure function of the clock, so "giving way" is the schedule (pads booked
## MIN_GAP apart, shuttles phased PLAN_SEP clear of every pad car) — checked by CB13f/j.
const ROOF_FLOOR := 60.0            ## m over any roof that isn't the leg's own pad block (14 CFR 91.119(b) in spirit)
const SPD_STREET := 11.2            ## m/s — EVERY street at the street tier, interstates included (DK-66: 25 mph; was 15 / 22–35.8)
const SPD_COLUMN := 6.0             ## m/s in a column / on a driveway hop (= VERT_MAX)
var SHAFT_V := float(OS.get_environment("IRIS_SKY_SHAFT_V")) if OS.get_environment("IRIS_SKY_SHAFT_V") != "" else 12.0   ## m/s up / down a lift shaft (6 = the cautious A/B)
const SPD_CODE := 44.7              ## m/s police / fire ON A CALL in the CODE band: 100 mph (Zeke 11-11; DK-40 dispatches)
const CODE_UP := 30.0               ## m the CODE band sits over the top direction level (≈ 190 m today)
const SW_CLEAR := 10.0              ## m between a car sphere and a skywalk (rule 10 — Zeke 11-11: 10 m, "you wouldn't want people
                                    ## getting scared"; the spec's 4 m left 4.6 m under E2, which moved up instead)
const HOP_MAX := 26.0               ## m — the longest driveway hop (pad / shaft foot → a street centreline): over its own block only
const COLUMN_R := 14.0              ## m — a column's radius (pad / turn / shaft): every level change happens inside one (CB13r)
const TURN_S := 20.0                ## s — the router's cost of a turn (a stop + a level change)
const STOP_FINE := 5.0              ## m each side of a column-top standstill sampled every 0.1 m (smooth in and out of the hold)
const SEG_MIN := 15.0               ## m — the least run along a street between a join and a turn / leave
## the plain streets the code flies besides the 8 interstates (city_roads.gd's centre lines): [name, axis, at, from, to]
const PLAIN_STREETS := [
	["Heights 7th", "ew", -188.5, -81.0, 106.5], ["Heights 1st", "ew", -77.5, -81.0, 106.5], ["North Street", "ew", -299.75, -81.0, 60.0],
	["West Street", "ns", -75.0, -299.75, 64.75], ["Core A", "ew", 33.5, -69.0, 69.0], ["Core B", "ew", -3.5, -69.0, 69.0], ["Core C", "ew", -40.5, -69.0, 69.0]]
## (Sky Code §3) the LIFT SHAFTS of a high pad, keyed by its helipad (x, z): UP (arrivals climb it) + DOWN (departures sink
## it), one-way, 14 m apart; in_y / out_y: the level transfer's height over the deck (arrivals HOP, departures HOP + 10 —
## the two transfers never meet)
const SHAFTS := {"aurelion_w": {"pad": Vector2(-4.0, -244.0), "up": Vector2(-22.0, -251.0), "down": Vector2(-22.0, -237.0), "in_y": HOP, "out_y": HOP + 10.0}}
var levels_code := 0.0              ## the CODE band (City-local y)
## (skycode-1111, Zeke 11-11) TIERS: the street bands (tier 0: N/E/S/W fitted ~130–160) + three higher tiers repeating the 4
## heading bands LEVEL_SEP apart — ~400, ~600, ~800 m. Low tier = pads + local trips; higher tiers = express (through)
## traffic. A car never climbs between tiers in the open: only in a column or a lift shaft (the shuttles keep their tier).
const TIER_BASE := [0.0, 400.0, 600.0, 800.0]   ## (tier 0's base is the fitted levels[0])
var tier_levels: Array = []         ## [PackedFloat32Array(4)] per tier (tier 0 = levels)
var streets: Array = []             ## [{name, axis, at, a, b, li (interstate index or −1), closed: [4 bools]}]
var turn_cols: Array = []           ## (tests) [Vector2] every tunnel-pair TUBE a leg turns in (tunnels2-1111; was the junction)
var shaft_info: Array = []          ## (tests) [{leg, key, up (an arrival), foot (Vector2), lo, hi}]

## every street the code flies (the interstates first, same index as `lanes`) + which of its 4 levels are CLOSED (an
## obstacle — a skywalk's rule-10 box, a roof — within CAR_R of the level along its centreline)
func _fit_streets() -> void:
	streets.clear()
	for li in lanes.size():
		var ln: Dictionary = lanes[li]
		streets.append({"name": ln.name, "axis": ln.axis, "at": ln.at, "a": ln.a, "b": ln.b, "li": li})
	for ps in PLAIN_STREETS: streets.append({"name": ps[0], "axis": ps[1], "at": float(ps[2]), "a": float(ps[3]), "b": float(ps[4]), "li": -1})
	for st in streets:
		var line := PackedVector3Array()
		var d: float = absf(st.b - st.a); var nn := int(ceil(d / 2.0))
		for i in nn + 1:
			var u: float = lerpf(st.a, st.b, float(i) / nn)
			line.append(Vector3(st.at, 0, u) if st.axis == "ns" else Vector3(u, 0, st.at))
		var ivs := _blocked_ivs(line, [])
		var cl := []
		for q in 4: cl.append(not _height_ok(line, ivs, levels[q]))
		st["closed"] = cl
		var ct := []
		for tl in tier_levels:
			var c2 := []
			for q in 4: c2.append(not _height_ok(line, ivs, tl[q]))
			ct.append(c2)
		st["closed_tiers"] = ct

## street candidates from P to Q (x / z only): [time cost, corners P@Y1 … Q@Yn, per-segment caps, meta] — one street (both
## within HOP_MAX of it) or two through their junction (a turn column). Every level open on its street.
func _street_cands(P: Vector3, Q: Vector3) -> Array:
	var out := []
	for si in streets.size():
		var st: Dictionary = streets[si]
		var la := absf(_lat(st, P)); var lb := absf(_lat(st, Q))
		var ua := _along(st, P); var ub := _along(st, Q)
		if la > HOP_MAX or lb > HOP_MAX or not _in_span(st, ua) or not _in_span(st, ub) or absf(ub - ua) < SEG_MIN: continue
		var q := _dir_of(st, signf(ub - ua))
		if st.closed[q]: continue
		var Y: float = levels[q]; var v := _st_v(st)
		out.append([(la + lb) / SPD_COLUMN + absf(ub - ua) / v, [Vector3(P.x, Y, P.z), _on(st, ua, 0.0, Y), _on(st, ub, 0.0, Y), Vector3(Q.x, Y, Q.z)],
			[SPD_COLUMN, v, SPD_COLUMN], {"streets": [si], "dirs": [q], "turn": null}])
	for s1 in streets.size():
		var A1: Dictionary = streets[s1]
		var la := absf(_lat(A1, P)); var ua := _along(A1, P)
		if la > HOP_MAX or not _in_span(A1, ua): continue
		for s2 in streets.size():
			var A2: Dictionary = streets[s2]
			if A2.axis == A1.axis: continue
			var lb := absf(_lat(A2, Q)); var ub := _along(A2, Q)
			if lb > HOP_MAX or not _in_span(A2, ub): continue
			var J := Vector3(A1.at, 0, A2.at) if A1.axis == "ns" else Vector3(A2.at, 0, A1.at)
			var j1 := _along(A1, J); var j2 := _along(A2, J)
			if not _in_span(A1, j1) or not _in_span(A2, j2) or absf(j1 - ua) < SEG_MIN or absf(ub - j2) < SEG_MIN: continue
			var q1 := _dir_of(A1, signf(j1 - ua)); var q2 := _dir_of(A2, signf(ub - j2))
			if A1.closed[q1] or A2.closed[q2]: continue
			var Y1: float = levels[q1]; var Y2: float = levels[q2]; var v1 := _st_v(A1); var v2 := _st_v(A2)
			# (tunnels2-1111) the level change only in the pair's UP / DOWN tube, and only when that tube is on the car's
			# side: on A1 before the junction (rise / sink, then on to the junction at the new level and turn) or on A2
			# after it (turn at the old level, then into the tube) — never a reversal
			var tb := pair_tube(Vector2(J.x, J.z), Y1, Y2)
			var new_pair := {}
			if tb.is_empty():
				# (no pair here: a TURN PAIR may be built for this leg — the variant whose needed tube is on its side; it costs
				#  TURN_PAIR_S more, so a route through an existing pair wins)
				new_pair = _turn_pair(Vector2(J.x, J.z), A1, A2, ua, ub, j1, j2, Y2 > Y1)
				if new_pair.is_empty(): continue
				tb = {"at": new_pair.up if Y2 > Y1 else new_pair.down, "axis": new_pair.axis}
			var T: Vector2 = tb.at; var T3 := Vector3(T.x, 0, T.y)
			var mid: Array
			if tb.axis == A1.axis:
				var ut := _along(A1, T3)
				if signf(ut - j1) != signf(ua - j1) or absf(ut - ua) < SEG_MIN: continue
				mid = [_on(A1, ua, 0.0, Y1), Vector3(T.x, Y1, T.y), Vector3(T.x, Y2, T.y), Vector3(J.x, Y2, J.z), _on(A2, ub, 0.0, Y2)]
			else:
				var ut := _along(A2, T3)
				if signf(ut - j2) != signf(ub - j2) or absf(ub - ut) < SEG_MIN: continue
				mid = [_on(A1, ua, 0.0, Y1), Vector3(J.x, Y1, J.z), Vector3(T.x, Y1, T.y), Vector3(T.x, Y2, T.y), _on(A2, ub, 0.0, Y2)]
			var cs := [Vector3(P.x, Y1, P.z)]; cs.append_array(mid); cs.append(Vector3(Q.x, Y2, Q.z))
			var cps := [SPD_COLUMN, v1, SPD_COLUMN, SPD_COLUMN, v2, SPD_COLUMN]      # (the hop between tube + junction: column speed)
			out.append([(la + lb) / SPD_COLUMN + absf(j1 - ua) / v1 + absf(ub - j2) / v2 + TURN_S + (absf(Y2 - Y1) + 2.0 * PAIR_OFF) / SPD_COLUMN + (TURN_PAIR_S if not new_pair.is_empty() else 0.0),
				cs, cps, {"streets": [s1, s2], "dirs": [q1, q2], "turn": T, "new_pair": new_pair}])
	out.sort_custom(func(x, y): return x[0] < y[0])
	return out

## (DK-68) a candidate's corners + caps with a too-short driveway hop folded into the column: a parking bay hangs over its
## street (Lumen's 37.5 m blocks), so its space can sit 1–4 m off the centreline — a hop that short made a standstill, a
## 2 m sidestep and a 90° turn within ~4 m (CB13k 9.6 m/s²; CB13p: a sidestep along another street). Under HOP_MIN the
## column top IS the street point: the climb leans ≤ HOP_MIN sideways inside its column (COLUMN_R, CB13r) and the hold
## (rule 6.3) waits there. start / end: fold at the leg's start (corner 0 → 1) / its end (the last two)
const HOP_MIN := 6.0
static func _short_hops(c: Array, start: bool, end: bool) -> Array:
	var cs: Array = (c[1] as Array).duplicate(); var cp: Array = (c[2] as Array).duplicate()
	if start and cs.size() >= 3 and Vector2(cs[0].x - cs[1].x, cs[0].z - cs[1].z).length() < HOP_MIN:
		cs.remove_at(0); cp.remove_at(0)
	if end and cs.size() >= 3 and Vector2(cs[cs.size() - 1].x - cs[cs.size() - 2].x, cs[cs.size() - 1].z - cs[cs.size() - 2].z).length() < HOP_MIN:
		cs.remove_at(cs.size() - 1); cp.remove_at(cp.size() - 1)
	return [cs, cp]

static func _in_span(st: Dictionary, u: float) -> bool: return u >= minf(st.a, st.b) and u <= maxf(st.a, st.b)
func _st_v(_st: Dictionary) -> float: return SPD_STREET     # (DK-66: speed is the TIER's — pad legs all fly the street tier)

## (DK-66) per-sample limits for a loop flown at tier t: its tier's speed along the street, VERT_MAX straight up / down (a
## turn-about column) — _speeds' caps (they replace its SPEED / VERT_MAX default)
static func _tier_caps(pts: PackedVector3Array, t: int) -> PackedFloat32Array:
	var caps := PackedFloat32Array(); caps.resize(pts.size())
	var v: float = TIER_SPD[clampi(t, 0, TIER_SPD.size() - 1)]
	for i in pts.size():
		var j := maxi(i, 1)
		caps[i] = VERT_MAX if Vector2(pts[j].x - pts[j - 1].x, pts[j].z - pts[j - 1].z).length() < 0.05 else v
	return caps

## pad a → pad b by the Sky Code: up its own column to the first street's level, hop to the street, the street(s), hop
## off over the next pad's block, straight down. The cheapest candidate whose every sample clears every obstacle (CAR_R)
## and keeps the Roof Floor wins. false (+ a conflict) = none.
func _code_leg(a: int, b: int) -> bool:
	var A: Vector3 = pads[a].top; var B: Vector3 = pads[b].top
	var near := _near_obs(a, b, AABB(A, Vector3.ZERO).expand(B).grow(80.0))
	for c in _street_cands(A, B):
		var cc: Array = _short_hops(c, true, true)
		var corners := [A]; corners.append_array(cc[0]); corners.append(B)
		var caps := [SPD_COLUMN]; caps.append_array(cc[1]); caps.append(SPD_COLUMN)
		if _try_leg(a, b, corners, caps, near, c[3], ""): return true
	conflicts.append("leg %d→%d: no clear street route (Sky Code)" % [a, b])
	return false

func _near_obs(a: int, b: int, area: AABB) -> Array:
	area.size.y = 2000.0; area.position.y = -10.0
	var near := []
	for o in _obs: if (o.box as AABB).intersects(area) and not (o.has("pad") and (o.pad == a or o.pad == b)): near.append(o)
	return near

func _try_leg(a: int, b: int, corners: Array, caps: Array, near: Array, meta: Dictionary, shaft: String, stop := 1) -> bool:
	plan_ms["cands"] = int(plan_ms.get("cands", 0)) + 1
	var sm := _smooth_caps(corners, caps, stop)
	var pts: PackedVector3Array = sm[0]
	var box := AABB(corners[0], Vector3.ZERO)
	for p in corners: box = box.expand(p)
	box = box.grow(CAR_R + 1.0)
	var nb := []
	for o in near: if (o.box as AABB).intersects(box): nb.append(o)
	if _leg_bad(pts, a, b, nb, true) != 0 or _overfly_bad(pts, a, b) >= 0: return false
	var sts: Array = meta.streets; var dirs: Array = meta.dirs
	var lane := -1; var dir := -1; var level := 0.0
	for k in sts.size():
		if int(streets[sts[k]].li) >= 0: lane = int(streets[sts[k]].li); dir = int(dirs[k]); level = levels[dir]; break
	var Y: float = levels[dirs[0]]
	_finish_leg(a, b, pts, Y, {"lane": lane, "dir": dir, "level": level, "streets": sts.map(func(i): return streets[i].name),
		"dirs": dirs, "turn": meta.turn, "shaft": shaft, "stop": sm[2], "hold": 0.0}, sm[1])
	if meta.turn != null and not turn_cols.has(meta.turn): turn_cols.append(meta.turn)
	if not (meta.get("new_pair", {}) as Dictionary).is_empty() and pair_at(meta.new_pair.j).is_empty(): pairs.append(meta.new_pair)
	return true

## a leg to / from a HIGH pad: its LIFT SHAFT (SHAFTS). Arriving: the streets to the UP shaft's foot, straight up it to
## in_y over the deck, a level transfer straight in over the pad, HOP down. Leaving: HOP + 10 up, the transfer to the DOWN
## shaft's top, straight down it to the first street's level, the streets on. Both high = no route (none today).
func _shaft_leg(a: int, b: int) -> bool:
	if is_high(a) and is_high(b): conflicts.append("leg %d→%d: high pad to high pad" % [a, b]); return false
	var h := b if is_high(b) else a
	var P: Vector3 = pads[h].top
	var key := ""
	for k in SHAFTS: if (SHAFTS[k].pad as Vector2).distance_to(Vector2(P.x, P.z)) < 3.0: key = k
	if key == "": conflicts.append("leg %d→%d: high pad %d has no lift shaft" % [a, b, h]); return false
	var sh: Dictionary = SHAFTS[key]
	var near := _near_obs(a, b, AABB(pads[a].top, Vector3.ZERO).expand(pads[b].top).grow(80.0))
	if h == b:
		var F: Vector2 = sh.up; var yt: float = P.y + float(sh.in_y); var A: Vector3 = pads[a].top
		for c0 in _street_cands(A, Vector3(F.x, 0, F.y)):
			var c: Array = c0.duplicate(); var cs: Array = _short_hops(c0, true, false); c[1] = cs[0]; c[2] = cs[1]
			var corners := [A]; corners.append_array(c[1]); corners.append_array([Vector3(F.x, yt, F.y), Vector3(P.x, yt, P.z), P])
			var caps := [SPD_COLUMN]; caps.append_array(c[2]); caps.append_array([SHAFT_V, SPD_COLUMN, SPD_COLUMN])
			if _try_leg(a, b, corners, caps, near, c[3], key):
				shaft_info.append({"leg": legs.size() - 1, "key": key, "up": true, "foot": F, "lo": float(c[1][c[1].size() - 1].y), "hi": yt})
				return true
	else:
		var D: Vector2 = sh.down; var yt2: float = P.y + float(sh.out_y); var B: Vector3 = pads[b].top
		for c0 in _street_cands(Vector3(D.x, 0, D.y), B):
			var c: Array = c0.duplicate(); var cs: Array = _short_hops(c0, false, true); c[1] = cs[0]; c[2] = cs[1]
			var corners := [P, Vector3(P.x, yt2, P.z), Vector3(D.x, yt2, D.y)]; corners.append_array(c[1]); corners.append(B)
			var caps := [SPD_COLUMN, SPD_COLUMN, SHAFT_V]; caps.append_array(c[2]); caps.append(SPD_COLUMN)
			if _try_leg(a, b, corners, caps, near, c[3], key, 3):     # (the hold: at the DOWN shaft's foot, before the street)
				shaft_info.append({"leg": legs.size() - 1, "key": key, "up": false, "foot": D, "lo": float(c[1][0].y), "hi": yt2})
				return true
	conflicts.append("leg %d→%d: no clear street route to the lift shaft %s" % [a, b, key])
	return false

## _smooth + per sample the speed limit of the segment it lies on (a fillet: the lower of its two segments')
## stop = a corner index where the car comes to a STANDSTILL (no fillet; the sample is doubled so a HOLD — rule 8, a
## hover — can be put between the two: _schedule). Returns [pts, caps, index of the doubled sample (−1 = none)].
## (oldcityD1b-1114) a corner into / out of a VERTICAL run (a tube, a column) is filleted INSIDE it: r ≤ TUNNEL_R − 1, so the curve's
## horizontal reach stays in the tube (D1's tour has a 3-level drop, 159 → 129 m: r 13.5 m left a leg sinking 10 m past its DOWN
## tube — CB16g). Gated on D1: the shipped plan stays byte-identical (CB13v) until D1 defaults on
static func _tube_fillet(r: float, din: Vector3, dout: Vector3) -> float:
	if not d1_on(): return r
	if Vector2(din.x, din.z).length() < 0.05 * din.length() or Vector2(dout.x, dout.z).length() < 0.05 * dout.length(): return minf(r, TUNNEL_R - 1.0)
	return r
static func _smooth_caps(corners: Array, segcap: Array, stop := -1) -> Array:
	var n := corners.size()
	var dist := [0.0]
	for i in range(1, n): dist.append(float(dist[i - 1]) + (corners[i] as Vector3).distance_to(corners[i - 1]))
	var L: float = dist[n - 1]
	var out := PackedVector3Array(); out.append(corners[0])
	var caps := PackedFloat32Array(); caps.append(float(segcap[0]))
	var cur: Vector3 = corners[0]
	var pend := float(segcap[0])                          # the cap of the run from `cur` (a skipped corner merges two)
	var stop_i := -1
	for i in range(1, n - 1):
		var a: Vector3 = corners[i - 1]; var v: Vector3 = corners[i]; var b: Vector3 = corners[i + 1]
		var din := v - a; var dout := b - v
		if i == stop:
			# (0.1 m samples for FINE m each side of the standstill: a leg's pose is linear between samples, so the 1 m
			# samples' first metre out of a stop (avg 1.1 m/s, then 2.7 …) read as a 7.9 m/s² kink in CB13k's window)
			var m0 := out.size()
			var fin := minf(STOP_FINE, din.length() * 0.5)
			_line_to(out, cur, v - din.normalized() * fin)
			for j in out.size() - m0: caps.append(pend)
			var kf := int(ceil(fin / 0.1))
			for j in range(1, kf + 1): out.append(v - din.normalized() * fin * (1.0 - float(j) / kf)); caps.append(pend)
			caps[caps.size() - 1] = 0.0                    # (speed 0 here: _speeds ramps down to it + away from it at ACC)
			out.append(v); caps.append(0.0); stop_i = out.size() - 1
			var fo := minf(STOP_FINE, dout.length() * 0.5)
			var ko := int(ceil(fo / 0.1))
			for j in range(1, ko + 1): out.append(v + dout.normalized() * fo * float(j) / ko); caps.append(float(segcap[i]))
			cur = out[out.size() - 1]; pend = float(segcap[i]); continue
		if din.length() < 0.01 or dout.length() < 0.01:
			pend = minf(pend, float(segcap[i])); continue
		var d_end := minf(float(dist[i]), L - float(dist[i]))
		var spd := minf(SPEED, sqrt(VERT * VERT + 2.0 * ACC * d_end))
		var r := minf(spd * spd / TURN_ACC, minf(din.length(), dout.length()) * 0.45)
		r = _tube_fillet(r, din, dout)
		var p0 := v - din.normalized() * r; var p2 := v + dout.normalized() * r
		var n0 := out.size()
		_line_to(out, cur, p0)
		for j in out.size() - n0: caps.append(pend)
		var k := int(ceil(r * 1.6 / STEP))
		var fc := minf(float(segcap[i - 1]), float(segcap[i]))
		for j in range(1, k + 1):
			var u := float(j) / k
			out.append(p0.lerp(v, u).lerp(v.lerp(p2, u), u)); caps.append(fc)
		cur = p2; pend = float(segcap[i])
	var n1 := out.size()
	_line_to(out, cur, corners[n - 1])
	for j in out.size() - n1: caps.append(pend)
	return [out, caps, stop_i]

## (Sky Code rule 3) the first sample over a roof with less than ROOF_FLOOR m of air (−1 = none). The leg's own pads'
## blocks are exempt (the column + the driveway hop: any tower whose centre is within 14 m of the pad), and every high
## pad's tower (the lift transfer is over its own roof).
var _roofs: Array = []
var _roof_grid := {}                ## 32 m x/z cell → the roofs over it (built once)
func _overfly_bad(pts: PackedVector3Array, a: int, b: int) -> int:
	if _roofs.is_empty():
		for o in _obs:
			if o.t is Dictionary and (o.t as Dictionary).has("c"):
				_roofs.append(o)
				var g: AABB = o.box
				for gx in range(floori(g.position.x / NEAR_CELL), floori(g.end.x / NEAR_CELL) + 1):
					for gz in range(floori(g.position.z / NEAR_CELL), floori(g.end.z / NEAR_CELL) + 1):
						var k := Vector2i(gx, gz)
						if not _roof_grid.has(k): _roof_grid[k] = []
						_roof_grid[k].append(o)
	var own := []
	for i in [a, b]:
		own.append(pads[i].tower)
		var c: Vector3 = pads[i].top
		for o in _roofs: if absf(float(o.t.c.x) - c.x) < 14.0 and absf(float(o.t.c.z) - c.z) < 14.0: own.append(o.t)
	var none := []
	var dn_top: float = (float(_donut.centre.y) + float(_donut.r_out)) if not _donut.is_empty() else -INF
	for i in pts.size():
		var p := pts[i]
		# (DK-68) the DONUT counts as a roof too (CB13q measures it: a bay beside Skyway 2 routed a leg 24 m over its 125 m top)
		# (oldcityD1b-1114) along its AXIS: the ring is depth/2 thick that way, r_out across (D1 turns it to face ±X)
		if dn_top > -INF and p.y < dn_top + ROOF_FLOOR:
			var ax_x: bool = absf(float((_donut.get("axis", Vector3(0, 0, 1)) as Vector3).x)) > 0.5
			var hx: float = float(_donut.depth) * 0.5 if ax_x else float(_donut.r_out); var hz: float = float(_donut.r_out) if ax_x else float(_donut.depth) * 0.5
			if absf(p.x - float(_donut.centre.x)) < hx and absf(p.z - float(_donut.centre.z)) < hz: return i
		for o in _roof_grid.get(Vector2i(floori(p.x / NEAR_CELL), floori(p.z / NEAR_CELL)), none):
			var bx: AABB = o.box
			if p.x <= bx.position.x or p.x >= bx.end.x or p.z <= bx.position.z or p.z >= bx.end.z: continue
			if p.y >= bx.end.y + ROOF_FLOOR or o.t in own: continue
			# (oldcityD1b-1114) an OVERHANG far above is not a roof under the car: Aurelion's south helipad arm (854 m) over Crosstown 26
			# (139 m) banned every leg along it — clearance from the overhang is _leg_bad's sweep (CAR_R), the Roof Floor is for roofs BELOW
			# (gated on D1 so the shipped city's plan stays byte-identical — CB13v; it becomes the rule when D1 defaults on)
			if _d1 and p.y < bx.position.y - ROOF_FLOOR: continue
			return i
	return -1

## (skyway-1105) the TOUR order: the closed tour through every pad (pad 0 first) on which the most legs can ride an
## interstate (then the shortest); every leg ≥ 80 m. The pads keep their indices (PAD_WANT order); legs[j].from/to name them.
func _tour(banned := {}, unfit := {}) -> PackedInt32Array:
	var n := pads.size()
	var fit := []; var dd := []
	for a in n:
		var fr := []; var dr := []
		for b in n:
			var A: Vector3 = pads[a].top; var B: Vector3 = pads[b].top
			fr.append(1 if a != b and not is_high(a) and not is_high(b) and not unfit.has(Vector2i(a, b)) and not _lane_cands(A, B).is_empty() else 0)
			dr.append(0.0 if banned.has(Vector2i(a, b)) else Vector2(A.x - B.x, A.z - B.z).length())   # (aurspace-1107) 0 m = never picked
		fit.append(fr); dd.append(dr)
	# (lumenfx-1106) an exact branch-and-bound over the SAME orders in the SAME (lexicographic) sequence as the brute force
	# (_perms: 8! = 40,320 arrays for 9 pads, ~210 ms of the boot frame): a partial tour is dropped once even every
	# remaining leg riding an interstate at zero length can't BEAT (strictly) the best so far — so the first-best order the
	# brute force kept is the one kept here, with the same float sums (legs added in tour order). IRIS_SKY_TOUR_BRUTE=1: the old way.
	var best := PackedInt32Array(); for i in n: best.append(i)
	if OS.get_environment("IRIS_SKY_TOUR_BRUTE") == "1": return _tour_brute(n, fit, dd, best)
	var st := {"best": best, "score": -INF}
	var order := PackedInt32Array(); order.resize(n); order[0] = 0
	var used := PackedByteArray(); used.resize(n); used[0] = 1
	_tour_dfs(1, n, order, used, 0, 0.0, fit, dd, st)
	return st.best

func _tour_dfs(depth: int, n: int, order: PackedInt32Array, used: PackedByteArray, f: int, L: float, fit: Array, dd: Array, st: Dictionary) -> void:
	var prev: int = order[depth - 1]
	if depth == n:                                            # close the tour back to pad 0
		var d0: float = dd[prev][0]
		if d0 < 80.0: return
		var score := (f + int(fit[prev][0])) * 10000.0 - (L + d0)
		if score > st.score: st.score = score; st.best = order.duplicate()
		return
	for b in range(1, n):
		if used[b]: continue
		var d: float = dd[prev][b]
		if d < 80.0: continue
		var f2: int = f + int(fit[prev][b]); var L2: float = L + d
		if (f2 + n - depth) * 10000.0 - L2 <= st.score: continue    # even all n − depth legs left fitting at 0 m can't beat it
		order[depth] = b; used[b] = 1
		_tour_dfs(depth + 1, n, order, used, f2, L2, fit, dd, st)
		used[b] = 0

func _tour_brute(n: int, fit: Array, dd: Array, best: PackedInt32Array) -> PackedInt32Array:
	var best_score := -INF
	var rest := []
	for i in range(1, n): rest.append(i)
	var perm := _perms(rest)
	for pm in perm:
		var order := [0]; order.append_array(pm)
		var f := 0; var L := 0.0; var ok := true
		for j in n:
			var a: int = order[j]; var b: int = order[(j + 1) % n]
			if float(dd[a][b]) < 80.0: ok = false; break
			f += int(fit[a][b]); L += float(dd[a][b])
		if not ok: continue
		var score := f * 10000.0 - L
		if score > best_score: best_score = score; best = PackedInt32Array(order)
	return best

static func _perms(a: Array) -> Array:
	if a.size() <= 1: return [a.duplicate()]
	var out := []
	for i in a.size():
		var r := a.duplicate(); var x = r.pop_at(i)
		for p in _perms(r): p.push_front(x); out.append(p)
	return out

## per-sample speed: ≤ SPEED, ≤ √(TURN_ACC / curvature) through every bend (the merge, the diverge, the climb's corners —
## a webbed rider is never swung harder than TURN_ACC), ≤ VERT_MAX straight up/down, VERT at both ends, and ±ACC between
## (skycode-1111) caps (optional, per sample): the Sky Code's speed limit of the airspace the sample is in (street 15,
## interstate 22, column 6, lift shaft SHAFT_V) — it replaces SPEED / VERT_MAX there (a shaft runs faster than VERT_MAX)
func _speeds(pts: PackedVector3Array, dist: PackedFloat32Array, closed := false, caps := PackedFloat32Array()) -> PackedFloat32Array:
	var n := pts.size()
	var v := PackedFloat32Array(); v.resize(n)
	var has_caps := caps.size() == n
	for i in n:
		var cap := SPEED
		var j := maxi(i, 1)
		if has_caps:
			cap = caps[i]
			if cap <= 0.0: v[i] = 0.0; continue
		elif Vector2(pts[j].x - pts[j - 1].x, pts[j].z - pts[j - 1].z).length() < 0.05: cap = VERT_MAX
		var i0 := maxi(i - 3, 0); var i1 := mini(i + 3, n - 1)
		if i0 < i and i1 > i:
			var d0 := pts[i] - pts[i0]; var d1 := pts[i1] - pts[i]
			if d0.length() > 0.01 and d1.length() > 0.01:
				var ang := d0.angle_to(d1); var arc := 0.5 * (d0.length() + d1.length())
				if ang > 1e-4: cap = minf(cap, maxf(sqrt(TURN_ACC * arc / ang), 1.0))
		v[i] = cap
	if not closed: v[0] = minf(v[0], VERT); v[n - 1] = minf(v[n - 1], VERT)
	for i in range(1, n): v[i] = minf(v[i], sqrt(v[i - 1] * v[i - 1] + 2.0 * ACC * (dist[i] - dist[i - 1])))
	for i in range(n - 2, -1, -1): v[i] = minf(v[i], sqrt(v[i + 1] * v[i + 1] + 2.0 * ACC * (dist[i + 1] - dist[i])))
	return v

## per-sample heading (yaw, nose = −Z) along the horizontal direction of travel; straight up/down keeps the nearest one
static func _headings(pts: PackedVector3Array) -> PackedFloat32Array:
	var n := pts.size()
	var y := PackedFloat32Array(); y.resize(n)
	var have := PackedByteArray(); have.resize(n)
	for i in n:
		var a := pts[maxi(i - 1, 0)]; var b := pts[mini(i + 1, n - 1)]
		var h := Vector2(b.x - a.x, b.z - a.z)
		if h.length() > 0.1: y[i] = atan2(-h.x, -h.y); have[i] = 1
	# (skycode-1111) straight up / down between two headings TURNS the car round smoothly over the column (a junction's 90°,
	# a shuttle's 180° turn-about past an interstate's end) — it held the old heading and snapped at the top before
	var last := -1
	for i in n:
		if have[i]:
			if last >= 0 and i - last > 1:
				for j in range(last + 1, i): y[j] = lerp_angle(y[last], y[i], float(j - last) / float(i - last))
			last = i
		elif last >= 0: y[i] = y[last]
	var first := -1
	for i in n: if have[i]: first = i; break
	for i in range(0, maxi(first, 0)): y[i] = y[first] if first >= 0 else 0.0
	return y

## an interstate leg's CRUISE: the samples on the centreline at its level → [t_in, t_out] s after lift-off
func _cruise_window(lg: Dictionary) -> void:
	var ln: Dictionary = lanes[lg.lane]; var pts: PackedVector3Array = lg.pts; var tt: PackedFloat32Array = lg.tt
	var i0 := -1; var i1 := -1
	for i in pts.size():
		if absf(_lat(ln, pts[i])) < 0.25 and absf(pts[i].y - float(lg.level)) < 0.1:
			if i0 < 0: i0 = i
			i1 = i
	lg["t_in"] = tt[i0] if i0 >= 0 else 0.0; lg["t_out"] = tt[i1] if i1 >= 0 else 0.0

## (tests, cues) what car k is doing at clock t: {lane (−1 = none/local), dir, level, cruise (on the centreline at its
## level), leg}
func lane_of(k: int, t: float) -> Dictionary:
	if cars[k].has("loop"): return {"lane": int(shuttles[cars[k].loop].lane), "dir": -1, "level": 0.0, "cruise": false, "leg": -1}
	var at: Array = _lap_at(fposmod(t + float(cars[k].off), lap)); var i: int = at[0]; var s: float = float(at[1]) - DWELL
	var lg: Dictionary = legs[i]
	if s < 0.0 or int(lg.get("lane", -1)) < 0: return {"lane": -1, "dir": -1, "level": 0.0, "cruise": false, "leg": i}
	return {"lane": int(lg.lane), "dir": int(lg.dir), "level": float(lg.level), "cruise": s >= float(lg.t_in) and s <= float(lg.t_out), "leg": i}

# ---------------------------------------------------------------- (skyway-1105) THROUGH TRAFFIC — the shuttles
## "more traffic than today": cars that never land, running an interstate end to end — out at their direction's level,
## round a teardrop U-turn beyond the end (it changes level there, past every crossing, like 91.159's exempt turns),
## back at the OPPOSITE direction's level straight over the outbound ones (2 levels = 2·LEVEL_SEP up/down), U-turn, …
## That's Zeke's picture exactly: one interstate, two directions, two altitudes. Each shuttle's loop is time-scaled to run
## a WHOLE number of times per tour lap, so the whole sky repeats every `lap` s — the planner checks one lap (closest
## approach between 0.5 s samples, not just the samples) and picks each shuttle's phase that keeps it furthest from every
## other car. Same clock, same build ⇒ every peer + the server agree, nothing is sent.
## (skycode-1111, Zeke 11-11 TIERS) [interstate index, cars, tier]: the through traffic is the EXPRESS trips — Skyways 3 + 2
## and Crosstowns 11 + 15 fly the 400 m tier, Crosstown 26 the 600 m, Crosstown 22 the 800 m; the police (Skyway 1) + fire
## (Skyway 5) shuttles stay on the street tier with the pad cars (DK-40 takes the service cars to CODE). (Crosstown 15 — three
## pad legs ride it — found no clear phase on the street tier once the holds shrank to ~10 s)
const SHUTTLES := [[0, 2, 0], [2, 2, 0], [3, 1, 1], [4, 2, 1], [1, 2, 2], [6, 2, 3], [5, 1, 3], [7, 1, 3]]   ## — (lumenfx-1106,
	## Zeke 11-06 "~20 flying cars, Coruscant") every interstate carries through traffic now: Skyways 1/5/3/2 + Crosstown 15 two
	## cars each, Crosstowns 11/26/22 one — 13 through + the 7 pad cars = 20
const PLAN_DT := 1.0                ## s between the planner's samples (closest approach between them is exact for straight
                                    ## motion; a U-turn's chord is ≤ 0.3 m off its arc at 1 s) — 0.5 s cost 0.85 s of build
const PLAN_SEP := 10.0              ## m — the planned closest approach of a shuttle car to any other car (≥ 2·CAR_R + 2 + margin)
var shuttles: Array = []            ## [{lane, pts, tt, dur, pitch, yaws, len, rate (loop-s per clock-s)}]

func _shuttles() -> void:
	if levels.is_empty() or lap <= 0.0: return
	var u0 := Time.get_ticks_usec()
	var near := []
	for o in _obs: near.append(o)
	var fleet_i := 0
	# 1. every shuttle's loop + how many times it runs per lap (m)
	var built := []
	var shapes := {}                                       # loop shape key → [pts, its lane's line, timed]
	var L := maxi(cars.size(), 1)                          # the lap sampling must divide by every track's period (below)
	for sd in SHUTTLES:
		var li: int = sd[0]; var nc: int = sd[1]
		if li >= lanes.size(): continue
		var ln: Dictionary = lanes[li]
		var sg := signf(float(ln.b) - float(ln.a))
		var tier: int = int(sd[2]) if sd.size() > 2 else 0
		var tl: PackedFloat32Array = tier_levels[tier] if tier < tier_levels.size() else levels
		var y1: float = tl[_dir_of(ln, sg)]; var y2: float = tl[_dir_of(ln, -sg)]
		# (lumenfx-1106) parallel interstates with the same span + levels share ONE loop shape: built + timed
		# once, the others are that loop moved sideways (8 shuttles → 3 shapes; _smooth + _timed were ~3 ms a loop)
		if not shuttle_ends.has(li): continue                 # (no turn-about pairs on its lane: a conflict from _pairs)
		var skey := "%s|%s|%s|%s|%s|%s" % [ln.axis, ln.a, ln.b, y1, y2, shuttle_ends[li]]
		var pts: PackedVector3Array
		var shared = shapes.get(skey)
		var shift := Vector3.ZERO
		if shared != null:
			shift = (Vector3(float(ln.at) - float(shared[1]), 0, 0) if ln.axis == "ns" else Vector3(0, 0, float(ln.at) - float(shared[1])))
			pts = (shared[0] as PackedVector3Array).duplicate()
			for i in pts.size(): pts[i] += shift
		else:
			pts = _smooth(_loop_corners(ln, y1, y2, li))
		var ue := _uturn_at(ln, li)
		for e in ue:                                        # (its two turn-about tubes: tunnels2-1111, in its end pairs)
			var c := _on(ln, e, 0.0, 0.0)
			if not uturn_cols.has(Vector2(c.x, c.z)): uturn_cols.append(Vector2(c.x, c.z))
		var area := AABB(pts[0], Vector3.ZERO)
		for p in pts: area = area.expand(p)
		area = area.grow(CAR_R + 1.0)
		var nb_obs := []                                   # (only what's near its loop: all ~400 obstacles × ~900 samples cost ~0.5 s)
		for o in near: if (o.box as AABB).intersects(area): nb_obs.append(o)
		var bad := 0                                       # (= clear_at(p, CAR_R, [], nb_obs), its boxes grown once: ~3 → ~0.5 ms a loop)
		var grown := []
		for o in nb_obs: grown.append((o.box as AABB).grow(CAR_R))
		for p in pts:
			var hit := false
			for g in grown:
				if (g as AABB).has_point(p): hit = true; break
			if hit or _donut_hit(p, CAR_R): bad += 1
		if bad > 0: conflicts.append("shuttle on %s: %d samples blocked" % [ln.name, bad]); continue
		var sh: Dictionary
		if shared != null:
			sh = (shared[2] as Dictionary).duplicate(); sh["pts"] = pts
		else:
			sh = _timed(pts, true, _tier_caps(pts, tier)); shapes[skey] = [pts, float(ln.at), sh]
		# (lumenfx-1106) runs per lap: the whole number nearest lap/dur, or one either side when that keeps the lap's common
		# sampling period (lcm) small — 8 loops' raw counts (11…14) would need a 12,012-sample lap; the rate stays ≤ ±10 %
		var m0 := maxi(1, roundi(lap / float(sh.dur)))
		var m := m0; var best_l := INF
		for mm in [m0, m0 - 1, m0 + 1, m0 - 2, m0 + 2]:    # (skycode-1111: ±2 — the synced lap's multiple of n can sit 2 off)
			var rate: float = mm * float(sh.dur) / lap
			if mm < 1 or rate < RATE_MIN or rate > RATE_MAX: continue
			var l2: int = L * mm / _gcd(L, mm)
			if l2 < best_l: best_l = l2; m = mm
		L = L * m / _gcd(L, m)
		sh["rate"] = m * float(sh.dur) / lap; sh["lane"] = li; sh["tier"] = tier
		built.append([sh, nc, m])
	# 2. ONE sampling of the lap that every track divides: ns a multiple of the pad cars' count (car k = car 0 shifted by
	# k·ns/n samples) and of every shuttle's m (its loop = ns/m samples, a car's phase = an index shift). Then nothing
	# but car 0 is ever posed (the first cut posed every car at every sample: ~0.9 s of the city build)
	plan_ms["sh_loops"] = (Time.get_ticks_usec() - u0) / 1000; u0 = Time.get_ticks_usec()
	var n_pad := cars.size()
	var ns := L * maxi(1, int(ceil(lap / PLAN_DT / L)))
	if ns > 4000: ns = L * maxi(1, int(ceil(lap / 2.0 / L)))	   # (an awkward lcm: coarser, still exact closest approach)
	var dt := lap / ns
	var base := PackedVector3Array(); base.resize(ns)
	for i in ns: base[i] = pose(0, i * dt).origin if n_pad > 0 else Vector3.ZERO
	var tracks := []									 # [samples, shift]: position at lap sample i = samples[(i + shift) % size]
	for k in n_pad: tracks.append([base, roundi(float(cars[k].off) / dt) % ns, 1000])   # (1000: the pad cars share one match list)
	# 3. (lumenfx-1106) each shuttle car gets its OWN phase (integ-1105 spaced a shuttle's cars evenly and, when no even
	# spacing kept PLAN_SEP, dropped one — Skyway 1 ran 1 of its 2 once Lumen Tower's helipad joined the tour). Car by car,
	# the phase whose closest planned approach to every car already placed (pad cars, earlier shuttles, its own siblings)
	# is the LARGEST; a car with no phase ≥ PLAN_SEP isn't added. The closest approaches come from a 70 m grid over the
	# loop's samples, matched ONCE per distinct track array (the 7 pad cars share car 0's), not per phase × sample.
	for bt in built:
		var sh: Dictionary = bt[0]; var nc: int = bt[1]; var m: int = bt[2]
		var ln: Dictionary = lanes[sh.lane]
		var nl := ns / m
		var loop := PackedVector3Array(); loop.resize(nl)
		for i in nl: loop[i] = _path_pose(sh, float(sh.dur) * i / nl).origin
		var grid := {}                                      # 70 m cell → loop indices within one cell of it (3 × 3 inserted)
		for j in nl:
			var kx := floori(loop[j].x / MATCH_R); var kz := floori(loop[j].z / MATCH_R)
			for dx in 3:
				for dz in 3:
					var key := Vector2i(kx + dx - 1, kz + dz - 1)
					if not grid.has(key): grid[key] = PackedInt32Array()
					grid[key].append(j)
		var worst := PackedFloat32Array(); worst.resize(nl); worst.fill(INF)
		var memo := {}                                      # track array id → its per-residue closest approaches
		for tr in tracks:
			var arr: PackedVector3Array = tr[0]; var shf: int = tr[1]; var sz := arr.size()
			# sample t of this track is where the car is at lap samples i ≡ t − shf (mod sz) ⇒ this loop's phases c ≡ j − i
			# (mod nl): over a lap those are every c ≡ j − t + shf (mod g = gcd(sz, nl)). So a track's pairs reduce to one
			# minimum per residue r = j − t (mod g), then each of its cars is a shift of that (pad cars share car 0's samples)
			var g := _gcd(sz, nl)
			var key = tr[2] if tr.size() > 2 else -1
			var wr: PackedFloat32Array
			if key is int and key >= 0 and memo.has(key): wr = memo[key]
			else:
				wr = _match_min(arr, loop, grid, g)
				if key is int and key >= 0: memo[key] = wr
			for r in g:
				var d: float = wr[r]
				if d == INF: continue
				var c := posmod(r + shf, g)
				while c < nl:
					if d < worst[c]: worst[c] = d
					c += g
		var sib := PackedFloat32Array(); sib.resize(nl); sib.fill(INF)   # its own cars: closest approach at phase difference δ
		if nc > 1: sib = _match_min(loop, loop, grid, nl)
		var placed := []; var closest := INF
		for jn in nc:
			var best := -INF; var best_c := 0
			for c in nl:
				var w: float = worst[c]
				for c1 in placed: w = minf(w, sib[posmod(c - int(c1), nl)])
				if w > best: best = w; best_c = c
			if best < PLAN_SEP: break
			placed.append(best_c); closest = minf(closest, best)
		if placed.is_empty(): conflicts.append("shuttle on %s: no phase ≥ %.0f m clear" % [ln.name, PLAN_SEP]); continue
		shuttles.append(sh)
		for cj in placed:
			var model: String = FLEET[fleet_i % FLEET.size()]
			if cj == placed[0] and shuttles.size() - 1 < SERVICE.size(): model = SERVICE[shuttles.size() - 1]   # (flycars-1110)
			cars.append({"model": model, "off": 0.0, "body": null, "loop": shuttles.size() - 1, "ph": float(sh.dur) * int(cj) / nl, "thru": true})
			fleet_i += 3								  # (a different model for each shuttle car)
			tracks.append([loop, int(cj), shuttles.size() - 1])
		info_shuttles.append("%s: %d cars%s, loop %.0f m / %.0f s (×%d per lap), closest planned %.1f m" % [ln.name, placed.size(), (" (of %d)" % nc) if placed.size() < nc else "", sh.len, sh.dur, m, closest])
	plan_ms["ns"] = ns; plan_ms["sh_phase"] = (Time.get_ticks_usec() - u0) / 1000

## (lumenfx-1106) every pair (arr sample t → t+1, loop sample j → j+1) whose starts are ≤ 70 m apart: the closest approach
## of the two straight moves between them (exact for linear motion), kept as the minimum per residue (j − t) mod g. 70 m:
## two cars at ≤ 2 × 22 m/s can't close to PLAN_SEP from further in PLAN_DT. (skycode-1111: MATCH_R = 2·SPEED·PLAN_DT +
## PLAN_SEP + 2 — at 80 mph two cars close 72 m in PLAN_DT, past the old 70 m cell)
const MATCH_R := 2.0 * SPEED * PLAN_DT + PLAN_SEP + 2.0
func _match_min(arr: PackedVector3Array, loop: PackedVector3Array, grid: Dictionary, g: int) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(g); out.fill(INF)
	var sz := arr.size(); var nl := loop.size()
	var empty := PackedInt32Array()
	for t in sz:
		var q := arr[t]
		var js: PackedInt32Array = grid.get(Vector2i(floori(q.x / MATCH_R), floori(q.z / MATCH_R)), empty)
		if js.is_empty(): continue
		var qn := arr[(t + 1) % sz]
		for j in js:
			var p := loop[j] - q
			if p.length_squared() > MATCH_R * MATCH_R: continue
			var v := (loop[(j + 1) % nl] - qn) - p
			var u := clampf(-p.dot(v) / maxf(v.length_squared(), 1e-6), 0.0, 1.0)
			var d := (p + v * u).length()
			var r := posmod(j - t, g)
			if d < out[r]: out[r] = d
	return out

static func _gcd(a: int, b: int) -> int:
	while b != 0: var t := b; b = a % b; a = t
	return a

var info_shuttles: Array = []
var leg_ms: Array = []             ## (tests, boot line) each leg's planning ms, in tour order
var plan_ms := {}                   ## (tests) the planner's cost per stage
var replan_bans: Array = []         ## (aurspace-1107, tests) the pad pairs a re-plan banned (their leg had no clear way) [Vector2i]

## closest approach of two cars sampled at the same times (between samples: linear motion, exact closest point)
static func _closest(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var best := INF
	for i in a.size() - 1:
		var p := a[i] - b[i]
		if p.length_squared() > 2500.0 * (SPEED / 22.0) * (SPEED / 22.0): continue          # (> 50 m apart at 22 m/s: can't close to < 12 m in 0.5 s; scaled with SPEED)
		var v := (a[i + 1] - b[i + 1]) - p
		var u := clampf(-p.dot(v) / maxf(v.length_squared(), 1e-6), 0.0, 1.0)
		best = minf(best, (p + v * u).length())
	return best

## (skyway-1105) OPTIONAL lane cue, OFF by default (Settings ▸ graphics "sky_lane_lights", or IRIS_SKY_LANE_LIGHTS=1): faint
## marker lights every LIGHT_STEP m down each interstate's centreline at both of its levels, one colour per direction
## (N cyan · E green · S amber · W magenta), drawn only within LIGHT_VIS m — you see a lane when you're near it, never the
## whole grid. Nothing to collide with; the lanes themselves stay invisible.
const LIGHT_STEP := 30.0
const LIGHT_VIS := 70.0
const DIR_COLS := [Color(0.3, 0.9, 1.0), Color(0.4, 1.0, 0.5), Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.9)]
var lane_lights := 0                ## (tests) markers placed
func _lane_lights() -> void:
	var lk := Kit.new(self, "LaneLights", "metal"); lk.cell = 40.0; lk.vis_end = LIGHT_VIS
	for ln in lanes:
		var a: float = ln.a; var b: float = ln.b
		for sg in [-1.0, 1.0]:
			var q := _dir_of(ln, sg)
			var u := minf(a, b) + LIGHT_STEP * 0.5
			while u < maxf(a, b):
				var p := _on(ln, u, 0.0, levels[q] - 1.6)          # (just under the cars' path: you fly over the beads)
				lk.box(p, Vector3(0.35, 0.12, 0.35), DIR_COLS[q], "neon", false, Basis(), false, -1.0)
				lane_lights += 1
				u += LIGHT_STEP
	lk.flush()

## (skycode-1111, Sky Code §5 — "so players SEE the rules") the CODE MARKERS, ON by default on clients (IRIS_SKY_NO_MARKERS=1:
## off — the perf A/B), non-solid neon, no shadows, in two Kit batches with view ranges:
##   GATES      at every interstate junction, a thin holo frame per direction level in its colour (N cyan · E green · S amber
##              · W magenta), GATE_OFF m upstream of the junction (you fly THROUGH your heading's gate), a chevron on its top
##              bar pointing the travel direction — from a rooftop: four stacked coloured gates per junction
##   TURN COLUMNS  four white posts round every junction the plan turns in, from under the lowest level to over the highest
##   LIFT SHAFTS   a square ring every SHAFT_RING m up each shaft (UP green, DOWN amber) with a chevron pointing the way, a
##              beacon + "AURELION LIFT ▲ / ▼" sign at each foot, a row of green flight-path alignment lights (FAA EB 87) along
##              the arrivals' transfer to the pad
## (pads: their lit rim is aviation GREEN now — real heliport perimeter lights, AC 150/5390-2D / EB 87)
const GATE_W := 9.0                 ## m between a gate's posts (a car sphere is 6 m across: 1.5 m each side)
const GATE_H := 9.0                 ## (top bar 4.5 m over the level: 1.5 m over a car sphere; stacked gates 1 m apart)
const GATE_OFF := 9.0               ## m upstream of the junction centre
const GATE_BAR := 0.14
const SHAFT_RING := 20.0            ## m between a lift shaft's rings
const SHAFT_HALF := 5.5             ## m — the ring's half-size (car sphere 3 + 2.5)
const GATE_VIS := 260.0
const LIFT_VIS := 1500.0
const PAD_GREEN := Color(0.25, 1.0, 0.4)
## (d7c-vert-1115, DK-113) the Aurelion lift's FOOT = a flat holographic YELLOW pad (Zeke: "just a yellow square that's
## holographic") — no beacon post, no arrows: light, not matter ("pad" markers are never solid; hole_audit NON_SOLID)
const LIFT_PAD_Y := 0.03            ## m over the plaza (flush: a 4 cm strip)
const LIFT_PAD_COL := Color(1.0, 0.82, 0.18)
const LIFT_PAD_STRIP := 0.3         ## m — the frame's strips (the grid's: a third)
static func lift_pad_specs(c: Vector3) -> Array:
	var out := []
	var L := 2.0 * SHAFT_HALF
	for sd: float in [-1.0, 1.0]:                           # the frame: 4 strips, the E/W ones between the N/S (no overlap)
		out.append([c + Vector3(0, 0, sd * (SHAFT_HALF - LIFT_PAD_STRIP * 0.5)), Vector3(L, 0.04, LIFT_PAD_STRIP), LIFT_PAD_COL, Basis(), "pad"])
		out.append([c + Vector3(sd * (SHAFT_HALF - LIFT_PAD_STRIP * 0.5), 0, 0), Vector3(LIFT_PAD_STRIP, 0.04, L - 2.0 * LIFT_PAD_STRIP), LIFT_PAD_COL, Basis(), "pad"])
		var g := sd * L / 6.0                               # the 3 × 3 grid's two lines each way (thin, dimmer; under the frame's height)
		out.append([c + Vector3(g, -0.005, 0), Vector3(LIFT_PAD_STRIP / 3.0, 0.03, L - 2.0 * LIFT_PAD_STRIP), LIFT_PAD_COL * 0.6, Basis(), "pad"])
		out.append([c + Vector3(0, -0.006, g), Vector3(L - 2.0 * LIFT_PAD_STRIP, 0.028, LIFT_PAD_STRIP / 3.0), LIFT_PAD_COL * 0.6, Basis(), "pad"])
	return out
## the sign over a shaft's foot (no arrows: DK-113)
static func lift_sign(up: bool) -> String:
	return "AURELION LIFT · %s" % ("UP" if up else "DOWN")
var code_markers := 0               ## (tests) markers drawn
## every marker as [centre, size, colour, basis, batch ("gate" | "lift")] — pure (tests sweep the cars against it)
func code_marker_specs() -> Array:
	var out := []
	if levels.is_empty(): return out
	var ns := lanes.filter(func(l): return l.axis == "ns"); var ew := lanes.filter(func(l): return l.axis == "ew")
	for a in ns:
		for b in ew:
			var J := Vector3(float(a.at), 0, float(b.at))
			if not (_in_span(a, J.z) and _in_span(b, J.x)): continue
			for q in 4:
				var y: float = levels[q]
				var fwd := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)][q] as Vector3
				var at: Vector3 = J - fwd * GATE_OFF + Vector3(0, y, 0)
				var side := Vector3(-fwd.z, 0, fwd.x)
				var col: Color = DIR_COLS[q]
				var fr := []
				for sd in [-1.0, 1.0]:
					fr.append([at + side * sd * GATE_W * 0.5, Vector3(GATE_BAR, GATE_H, GATE_BAR), col, Basis(), "gate"])
				var bar := Vector3(GATE_W + GATE_BAR, GATE_BAR, GATE_BAR) if absf(side.x) > 0.5 else Vector3(GATE_BAR, GATE_BAR, GATE_W + GATE_BAR)
				fr.append([at + Vector3(0, GATE_H * 0.5, 0), bar, col, Basis(), "gate"])
				var yaw := atan2(-fwd.x, -fwd.z)
				for sd in [-1.0, 1.0]:               # the chevron: two strokes on the top bar meeting at the front
					fr.append([at + Vector3(0, GATE_H * 0.5 + 0.2, 0) + side * sd * 0.45 - fwd * 0.4, Vector3(0.12, 0.08, 1.3), col, Basis(Vector3.UP, yaw + sd * 0.6), "gate"])
				# a gate a car would CLIP (a pad car joining / leaving the street right by the junction — the DOWN shaft's
				# cars join Skyway 1 12 m from Crosstown 22) is not drawn
				if not _frame_hit(at, GATE_W * 0.5 + 1.0, fr): out.append_array(fr)
	# (tunnels2-1111: the turn-column posts are gone — a turn happens in a tunnel pair's UP / DOWN tube, which marks itself)
	for key in SHAFTS:
		var sh: Dictionary = SHAFTS[key]
		var top := -1.0
		for pd in pads: if (sh.pad as Vector2).distance_to(Vector2(pd.top.x, pd.top.z)) < 3.0: top = float(pd.top.y)
		if top < 0.0: continue
		for up in [true, false]:
			var f: Vector2 = sh.up if up else sh.down
			var col := Color(0.3, 1.0, 0.45) if up else Color(1.0, 0.72, 0.25)
			var y := levels[0] - 6.0
			var y_hi: float = top + float(sh.in_y if up else sh.out_y) - 6.0
			while y <= y_hi:
				for k in 4:
					var o := [Vector3(SHAFT_HALF, 0, 0), Vector3(-SHAFT_HALF, 0, 0), Vector3(0, 0, SHAFT_HALF), Vector3(0, 0, -SHAFT_HALF)][k] as Vector3
					var sz := Vector3(0.14, 0.14, 2.0 * SHAFT_HALF) if k < 2 else Vector3(2.0 * SHAFT_HALF, 0.14, 0.14)
					out.append([Vector3(f.x, y, f.y) + o, sz, col, Basis(), "lift"])
				var dy := 0.6 if up else -0.6                    # the chevron: ▲ in UP, ▼ in DOWN (on the ring's west side)
				for sd in [-1.0, 1.0]:
					out.append([Vector3(f.x - SHAFT_HALF, y + dy * 0.5, f.y + sd * 0.45), Vector3(0.1, 1.2, 0.1), col, Basis(Vector3.RIGHT, sd * 0.6 * signf(dy)), "lift"])
				y += SHAFT_RING
			# (d7c-vert-1115, DK-113 — Zeke 11-12 23:07 + 11-14 VR: the 12 m solid beacon post was "a yellow thing I can actually
			# CLIMB ON … it should just be a YELLOW SQUARE that's HOLOGRAPHIC; flying cars would use it, no normal car") the shaft's
			# foot is a FLAT HOLO PAD on the plaza: a lit square frame the size of the shaft's rings + a 3 × 3 grid, flush, no collider
			out.append_array(lift_pad_specs(Vector3(f.x, LIFT_PAD_Y, f.y)))
		var t0: Vector2 = sh.up; var P := Vector3(float(sh.pad.x), top + float(sh.in_y) - 5.0, float(sh.pad.y))
		for k in 4:                                          # the flight-path alignment lights UNDER the arrivals' transfer (2 m
			var p := Vector3(t0.x, P.y, t0.y).lerp(P, 0.3 + 0.15 * k)    # under a car's sphere; clear of the shaft's / pad's bends)
			out.append([p, Vector3(0.35, 0.18, 0.35), Color(0.3, 1.0, 0.45), Basis(), "lift"])
	return out

## does any leg's car sphere touch any box of a marker frame centred near `at` (within `reach` + CAR_R)?
func _frame_hit(at: Vector3, reach: float, fr: Array) -> bool:
	var paths := legs.map(func(lg): return lg.pts)
	for sh in shuttles: paths.append(sh.pts)         # (tunnels2-1111: a shuttle's U-turn now rises in a pair tube 10 m off a junction)
	for pp in paths:
		for p in (pp as PackedVector3Array):
			if absf(p.x - at.x) > reach + CAR_R or absf(p.z - at.z) > reach + CAR_R or absf(p.y - at.y) > GATE_H: continue
			for m in fr:
				var h: Vector3 = (m[3] as Basis).get_rotation_quaternion().inverse() * (p - (m[0] as Vector3))
				var e: Vector3 = (m[1] as Vector3) * 0.5
				if Vector3(maxf(absf(h.x) - e.x, 0.0), maxf(absf(h.y) - e.y, 0.0), maxf(absf(h.z) - e.z, 0.0)).length() < CAR_R + 0.5: return true
	return false

func _code_markers() -> void:
	var specs := code_marker_specs()
	var fold := _kit_open                                   # (skyrb-1111) into the parking kit's one neon batch (0 extra draws)
	var kg: Kit = _kit if fold else Kit.new(self, "SkyCodeGates", "metal")
	var kl: Kit = _kit if fold else Kit.new(self, "SkyCodeLift", "metal")
	if not fold:
		kg.cell = 200.0; kg.vis_end = GATE_VIS     # (200 m cells: ~4 draws for the gates, not ~15)
		kl.cell = 2000.0; kl.vis_end = LIFT_VIS
	for m in specs:
		(kg if m[4] == "gate" else kl).box(m[0], m[1], m[2], "neon", false, m[3], false, -1.0)   # (d7c-vert: no solid beacon any more)
		code_markers += 1
	if fold: return                                         # (the signs ride in the holo-tunnel mesh: _holo_baked)
	kg.flush(); kl.flush()
	for key in SHAFTS:                                      # the signs at the feet
		for up in [true, false]:
			var f: Vector2 = SHAFTS[key].up if up else SHAFTS[key].down
			var lb := Label3D.new(); TextBoard.board(lb); lb.text = lift_sign(up)   # (textui W2: no bare floating words)
			lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; lb.font_size = 96; lb.pixel_size = 0.02; lb.no_depth_test = false
			lb.modulate = Color(0.3, 1.0, 0.45) if up else Color(1.0, 0.72, 0.25); lb.position = Vector3(f.x, 15.5, f.y)
			lb.visibility_range_end = 400.0
			add_child(lb)

## (skyrb-1111) the "AURELION LIFT ▲ / ▼" signs at the shafts' feet as TRIANGLES for the one holo-tunnel mesh (0 extra draws;
## the 4 Label3Ds + their outlines were up to 8): each text's FRONT triangles once, every vertex AT the sign's anchor with its
## glyph-local x/y in UV — the shader turns it to the camera (a FIXED_Y billboard, as the Label3D) → [verts, colours, indices, uvs]
func _sign_tris() -> Array:
	var V := PackedVector3Array(); var C := PackedColorArray(); var I := PackedInt32Array(); var UVs := PackedVector2Array()
	for key in SHAFTS:
		for up in [true, false]:
			var f: Vector2 = SHAFTS[key].up if up else SHAFTS[key].down
			var tm := TextMesh.new(); tm.text = lift_sign(up)
			tm.font_size = 96; tm.pixel_size = 0.02; tm.depth = 0.0; tm.curve_step = 2.0     # (coarser curves: ~2 m glyphs)
			var arr: Array = tm.get_mesh_arrays()
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null: continue
			var tv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ti0: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(tv.size()))
			var ti := PackedInt32Array()                   # the FRONT (+Z) triangles only: a depth-0 TextMesh still has its
			for t in range(0, ti0.size() - 2, 3):          # mirrored back face, which the back-to-back copy showed through
				if (tv[ti0[t + 1]] - tv[ti0[t]]).cross(tv[ti0[t + 2]] - tv[ti0[t]]).z < 0.0: ti.append_array([ti0[t], ti0[t + 1], ti0[t + 2]])
			var col := Color(0.3, 1.0, 0.45) if up else Color(1.0, 0.72, 0.25)
			var base := V.size()
			for v in tv: V.append(Vector3(f.x, 15.5, f.y)); UVs.append(Vector2(v.x, v.y)); C.append(col)
			for i in ti: I.append(base + i)
	return [V, C, I, UVs]

# ---------------------------------------------------------------- (skylevels-1111, DK-68) SKY PARKING
## Zeke 11-11: "change the landing pads into regular car PARKING SPACES up in the air, reachable only by flying cars — a lot
## at the lower 2 levels (street + 400), some at the 3rd (600), attached to buildings, plus a PARKING GARAGE or up to 5,
## ~10 stories tall". Every rooftop pad of the tour becomes a PARKING STOP (PARK_KIND per PAD_WANT):
##   BAY     a cantilevered deck off the pad tower's face toward its nearest flown street, BAY_DROP under its roof: BAY_N
##           marked spaces side by side along the face, a low solid rail round the open sides, steel brackets under, a "P"
##           sign. The car comes down its column into the bay and SETTLES into its own space (car k → space k mod BAY_N).
##   GARAGE  a GARAGE_N-story open parking structure ON the pad tower's roof (a flat box roof ≤ GARAGE_ROOF_MAX m, so the top
##           deck stays under the street tier): slabs every STORY m, pillars, solid parapets on 3 sides, the ENTRY face
##           (toward its street, a column within COL_REACH) open with green IN / red OUT lane strips on every deck, amber entry
##           beacons on the roof deck, spaces marked on every deck. Tour cars park on the ROOF deck's spaces.
## Plus EXTRA BAYS (not on the tour): on the supertalls' faces away from every traffic lane — at the street tier, 400 and
## (two) 600 m — each kept CAR_R + 2 m from every car path (CB16e). Nothing connects any of them to the street: no stairs,
## no walkways — you get there by air (a ride on a flying car that parks there, a web, flight).
## The tour, its legs and the hold sync are unchanged in kind: a stop's `top` is its first space; the obstacle model grows
## (a garage raises its tower's box; a bay's airspace box covers the deck). IRIS_SKY_PADS=1: the old rooftop pads (A/B).
var PARKING := OS.get_environment("IRIS_SKY_PADS") != "1"
const PARK_KIND := ["bay", "bay", "garage", "bay", "bay", "bay", "bay", "bay", "garage"]   ## per pads index (PAD_WANT order;
                                    ## index 4 is Lumen Tower's helipad, never a stop — _tower_pads)
const BAY_N := 3                    ## spaces in a bay
const SPACE_W := 5.5                ## m — a space's width (a 3.9 m-wide airspeeder + 0.8 each side)
const SPACE_D := 8.0                ## m — its depth
const BAY_D := 11.0                 ## m the bay sticks out from the face
const BAY_DROP := 6.0               ## m under the roof
const BAY_MAX_Y := 104.0            ## m — the highest street-tier bay deck (its airspace box tops out ≤ 126 m: the levels fit at 130)
const BAY_REACH := 31.0             ## m — the farthest street centreline from the face (the space ≤ HOP_MAX from it)
const GARAGE_N := 10                ## stories
const STORY := 3.8                  ## m slab to slab
const GARAGE_ROOF_MAX := 85.0       ## m — the pad tower's roof (its top deck ≤ 123 m: under the street tier)
const SETTLE := 5.0                 ## s — the glide into / out of a car's own space
const PARK_BLUE := Color(0.25, 0.55, 1.0)
const LINE_WHITE := Color(0.85, 0.9, 1.0)
var park_stops: Array = []          ## (tests, dump) [{kind, pad, deck (y), spaces: [Vector3], face: Vector3, tower, box: AABB, entry?}]
var extra_bays: Array = []          ## (tests, dump) [{tier, deck, spaces, face, box}]

## car k's offset from stop `pi`'s first space to its own (zero for a plain pad / the helipads / car 0)
func space_off(k: int, pi: int) -> Vector3:
	if pi < 0 or pi >= pads.size() or k >= cars.size() or cars[k].has("loop"): return Vector3.ZERO
	var sp = pads[pi].get("spaces")
	if sp == null or (sp as Array).size() < 2: return Vector3.ZERO
	return (sp[k % (sp as Array).size()] as Vector3) - (pads[pi].top as Vector3)

## the face of tower t nearest a flown street line parallel to it: [outward unit, distance face → street centreline] or []
static func _street_face(t: Dictionary, skip_dirs := []) -> Array:
	var c: Vector3 = t.c; var hx: float = t.s.x * 0.5; var hz: float = t.s.z * 0.5
	var best := []; var bd := INF
	var lines := []
	for it in INTERSTATES: lines.append([it[1], float(it[2]), float(it[3]), float(it[4])])
	for ps in PLAIN_STREETS: lines.append([ps[1], float(ps[2]), float(ps[3]), float(ps[4])])
	for ln in lines:
		var ns: bool = ln[0] == "ns"
		var along: float = c.z if ns else c.x
		if along < minf(ln[2], ln[3]) or along > maxf(ln[2], ln[3]): continue
		var off: float = float(ln[1]) - (c.x if ns else c.z)
		var half: float = hx if ns else hz
		var d := absf(off) - half
		if d < BAY_D + 4.0 or d > BAY_REACH: continue        # (the deck + its airspace stay off the street's centreline: the levels fit there)
		var u := (Vector3(signf(off), 0, 0) if ns else Vector3(0, 0, signf(off)))
		if u in skip_dirs: continue
		if d < bd: bd = d; best = [u, d]
	return best

## tower t's faces that can take a bay, best first: its first space within HOP_MAX − 1 of a flown street's centreline (the
## driveway hop). (Lumen's blocks are 37.5 m: every bay hangs over a street — its deck stays ≤ BAY_MAX_Y so its airspace
## (deck + HOP + 14) stays under the street tier the levels are fitted at)
static func _bay_faces(t: Dictionary) -> Array:
	var c: Vector3 = t.c
	var lines := []
	for it in INTERSTATES: lines.append([it[1], float(it[2]), float(it[3]), float(it[4])])
	for ps in PLAIN_STREETS: lines.append([ps[1], float(ps[2]), float(ps[3]), float(ps[4])])
	var got := []
	for u in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var half: float = (t.s.x if absf(u.x) > 0.5 else t.s.z) * 0.5
		var P: Vector3 = c + u * (half + SPACE_D * 0.5 + 1.5)
		var near := INF
		for ln in lines:
			var ns: bool = ln[0] == "ns"
			var along: float = P.z if ns else P.x
			if along < minf(ln[2], ln[3]) - 12.0 or along > maxf(ln[2], ln[3]) + 12.0: continue
			var d := absf(float(ln[1]) - (P.x if ns else P.z))
			if d < 1.5: near = INF; break                     # (ON a centreline: its hop would run ALONG that street — CB13p)
			if along >= minf(ln[2], ln[3]) and along <= maxf(ln[2], ln[3]): near = minf(near, d)
		if near <= HOP_MAX - 1.0: got.append([near, u])
	got.sort_custom(func(a, b): return a[0] < b[0])
	return got.map(func(x): return x[1])

## a box of tower t's footprint grown past its face u by `out` m, at [y0, y1] — clear of every OTHER tower / obstacle?
func _clear_box(bx: AABB, skip_t) -> bool:
	for o in _obs:
		if o.t != null and o.t == skip_t: continue
		if (o.box as AABB).intersects(bx): return false
	return not _donut_hit(bx.get_center(), maxf(bx.size.x, bx.size.z) * 0.5)

## the parking stop on the picked tower: true = built + appended to pads (false = fall back to a rooftop pad)
func _park_stop(t: Dictionary, kind: String) -> bool:
	if kind == "garage" and String(t.get("shape", "box")) == "box" and float(t.s.y) <= GARAGE_ROOF_MAX and minf(t.s.x, t.s.z) >= 16.0:
		return _garage(t)
	var deck: float = minf(float(t.c.y) + float(t.s.y) - BAY_DROP, BAY_MAX_Y)
	var b := {}
	for u in _bay_faces(t):
		b = _bay_at(t, u, deck, true)
		if not b.is_empty(): break
	if b.is_empty(): return false
	var idx := pads.size()
	pads.append({"top": b.spaces[0], "r": BAY_N * SPACE_W * 0.5, "tower": t, "spaces": b.spaces, "park": "bay"})
	var r: float = BAY_N * SPACE_W * 0.5
	_obs.append({"box": AABB(b.spaces[0] - Vector3(r + 1.0, 0.8, r + 1.0), Vector3(2.0 * r + 2.0, HOP + 14.0, 2.0 * r + 2.0)), "t": null, "pad": idx})
	b["kind"] = "bay"; b["pad"] = idx
	park_stops.append(b)
	return true

## a bay on tower t's face u, deck top at y: geometry (solid deck + rails, brackets, lines, sign) → {deck, spaces, face, box}
## ({} if it would hit another tower). check: test the deck's box against the obstacles first
func _bay_at(t: Dictionary, u: Vector3, y: float, check: bool, kit = null, half_ov := -1.0) -> Dictionary:
	if CURVED_BAYS and half_ov < 0.0 and String(t.get("shape", "box")) in ROUND_SHAPES and absf(t.s.x - t.s.z) < 0.01: return _bay_round(t, u, y, check, kit)
	var c: Vector3 = t.c
	var half: float = (t.s.x if absf(u.x) > 0.5 else t.s.z) * 0.5 if half_ov < 0.0 else half_ov
	var w := Vector3(-u.z, 0, u.x)
	var F := Vector3(c.x, y, c.z) + u * half
	var L: float = BAY_N * SPACE_W + 1.0
	var D := F + u * (BAY_D * 0.5) - Vector3(0, 0.3, 0)
	var size := (Vector3(BAY_D, 0.6, L) if absf(u.x) > 0.5 else Vector3(L, 0.6, BAY_D))
	var box := AABB(D - size * 0.5, size)
	if check and not _clear_box(box.grow(1.0), t): return {}
	var k = _kit if kit == null else kit
	k.box(D, size, Color(0.16, 0.17, 0.2), "concrete", true, Basis(), false, -1.0)
	var spaces := []
	var order := [0.0, -1.0, 1.0, -2.0, 2.0]
	for j in BAY_N: spaces.append(F + u * (SPACE_D * 0.5 + 1.5) + w * float(order[j]) * SPACE_W + Vector3(0, 0.0, 0))
	for j in BAY_N + 1:                                   # the lines between the spaces (white neon, flush)
		var a := F + u * (SPACE_D * 0.5 + 1.5) + w * (float(j) - BAY_N * 0.5) * SPACE_W + Vector3(0, 0.02, 0)
		k.box(a, (Vector3(SPACE_D, 0.04, 0.14) if absf(u.x) > 0.5 else Vector3(0.14, 0.04, SPACE_D)), LINE_WHITE, "neon", false, Basis(), false, -1.0)
	var O := F + u * BAY_D                               # the outer rail + two side rails (solid, 1.1 m) with a blue strip
	k.box(O + Vector3(0, 0.55, 0) - u * 0.1, (Vector3(0.2, 1.1, L) if absf(u.x) > 0.5 else Vector3(L, 1.1, 0.2)), Color(0.3, 0.32, 0.36), "concrete", true, Basis(), false, -1.0)
	k.box(O + Vector3(0, 1.12, 0) - u * 0.1, (Vector3(0.22, 0.06, L) if absf(u.x) > 0.5 else Vector3(L, 0.06, 0.22)), PARK_BLUE, "neon", false, Basis(), false, -1.0)
	for sd in [-1.0, 1.0]:
		var S: Vector3 = F + u * (BAY_D * 0.5) + w * float(sd) * (L * 0.5 - 0.1) + Vector3(0, 0.55, 0)
		k.box(S, (Vector3(BAY_D, 1.1, 0.2) if absf(u.x) > 0.5 else Vector3(0.2, 1.1, BAY_D)), Color(0.3, 0.32, 0.36), "concrete", true, Basis(), false, -1.0)
		k.beam(F + w * sd * (L * 0.5 - 1.0) - Vector3(0, 6.0, 0), O + w * sd * (L * 0.5 - 1.0) - Vector3(0, 0.6, 0), 0.35, Color(0.4, 0.42, 0.46), "concrete", false, false, -1.0)   # (concrete: the deck's batch — no extra draw)
	k.box(F + u * 0.12 + Vector3(0, 3.2, 0), (Vector3(0.1, 2.2, 2.2) if absf(u.x) > 0.5 else Vector3(2.2, 2.2, 0.1)), PARK_BLUE, "neon", false, Basis(), false, -1.0)   # the P sign's lit panel
	var tier_n := 1 if y < 300.0 else (2 if y < 500.0 else 3)
	_p_sign(k, F + u * 0.17 + Vector3(0, 3.2, 0), u, tier_n)
	return {"deck": y, "spaces": spaces, "face": u, "tower": t, "box": box, "sign": F + u * 0.25 + Vector3(0, 3.2, 0)}

## (d7c-vert-1115, Zeke 11-14 22:35 VR: "on CYLINDER towers the garage is CURVED to fit; rectangular stays") a bay on a ROUND tower
## hugs its wall: an ANNULAR SECTOR deck (R … R + BAY_D, centred on the face direction u, ROUND_SEG wedge boxes whose inner edges
## sink ROUND_SINK m into the wall — no gap at the wall, every corner inside it), the BAY_N spaces ON AN ARC at the old row's radius
## (space 0 exactly where the flat bay's was: the plan, its hash and every leg are unchanged), radial bay lines between them, a
## curved outer rail (+ blue strip) of chord pieces, straight radial side rails, brackets under each end, the P sign on the wall.
## Kit boxes in the parking kit's batches (concrete / neon): 0 new draws.
const ROUND_SHAPES := ["round", "roundstep"]
var CURVED_BAYS := OS.get_environment("IRIS_SKY_FLATBAY") != "1"   ## IRIS_SKY_FLATBAY=1: the old flat bays on round towers (A/B)
const ROUND_SEG := 10               ## wedge pieces in a curved deck / rail
const ROUND_SINK := 0.35            ## m the deck's inner edge runs inside the tower's wall
func _bay_round(t: Dictionary, u: Vector3, y: float, check: bool, kit = null) -> Dictionary:
	var c: Vector3 = t.c
	var R: float = t.s.x * 0.5
	var Rs: float = R + SPACE_D * 0.5 + 1.5                 # the spaces' arc (space 0 = the flat bay's)
	var R1: float = R + BAY_D                                 # the outer edge
	var th0 := atan2(u.z, u.x)
	var step: float = 2.0 * asin((SPACE_W + 0.02) / (2.0 * Rs))   # one space's angle: neighbours a full SPACE_W apart (chord, CB16d)
	var span: float = BAY_N * step + 1.0 / Rs                 # the sector's angle (the flat bay's length, along the spaces' arc)
	var dir := func(a: float) -> Vector3: return Vector3(cos(a), 0, sin(a))
	# its AABB (the 4 corners + the arc's mid): for the obstacle model + the clear check
	var lo := Vector3(INF, y - 0.6, INF); var hi := Vector3(-INF, y, -INF)
	for k in ROUND_SEG + 1:
		var a := th0 - span * 0.5 + span * k / ROUND_SEG
		for rr: float in [R, R1]:
			var q: Vector3 = c + dir.call(a) * rr
			lo.x = minf(lo.x, q.x); lo.z = minf(lo.z, q.z); hi.x = maxf(hi.x, q.x); hi.z = maxf(hi.z, q.z)
	var box := AABB(lo, hi - lo)
	# the CLEAR check is the flat bay's (the same box, the same rule): a curved deck never moves a bay to another face — the
	# tour, its legs and the pinned plan hash stay what they were (its own wider AABB goes to park_stops for the tests)
	var L0: float = BAY_N * SPACE_W + 1.0
	var D0 := Vector3(c.x, y, c.z) + u * (R + BAY_D * 0.5) - Vector3(0, 0.3, 0)
	var sz0 := (Vector3(BAY_D, 0.6, L0) if absf(u.x) > 0.5 else Vector3(L0, 0.6, BAY_D))
	if check and not _clear_box(AABB(D0 - sz0 * 0.5, sz0).grow(1.0), t): return {}
	var k2 = _kit if kit == null else kit
	var dA: float = span / ROUND_SEG
	var Ri: float = R - ROUND_SINK
	var deck_col := Color(0.16, 0.17, 0.2); var rail_col := Color(0.3, 0.32, 0.36)
	for k in ROUND_SEG:                                       # the deck: wedges (chord boxes) from inside the wall to the rim
		var a := th0 - span * 0.5 + dA * (k + 0.5)
		var wd: float = 2.0 * R1 * tan(dA * 0.5) + 0.04       # its outer chord (+ a hair: no seam between wedges)
		var mid: float = (Ri + R1) * 0.5
		var B := Basis(Vector3.UP, -a)                        # (local +X along the radius)
		var lip := 0.0 if k % 2 == 0 else 0.02                # (neighbours overlap toward the wall: every other one 2 cm lower — no coplanar faces)
		k2.box(Vector3(c.x, y - 0.3 - lip, c.z) + dir.call(a) * mid, Vector3(R1 - Ri, 0.6, wd), deck_col, "concrete", true, B, false, -1.0)
		# the outer rail: one chord piece a wedge (solid 1.1 m) + its blue strip
		var ro: Vector3 = Vector3(c.x, y, c.z) + dir.call(a) * (R1 - 0.1) * cos(dA * 0.5)
		var ch: float = 2.0 * (R1 - 0.1) * sin(dA * 0.5) + 0.05
		k2.box(ro + Vector3(0, 0.55, 0), Vector3(0.2, 1.1, ch), rail_col, "concrete", true, B, false, -1.0)
		k2.box(ro + Vector3(0, 1.12, 0), Vector3(0.22, 0.06, ch), PARK_BLUE, "neon", false, B, false, -1.0)
	for sd: float in [-1.0, 1.0]:                             # the side rails (radial, R … R1) + a bracket under each
		var a := th0 + sd * (span * 0.5 - 0.1 / Rs)
		var B := Basis(Vector3.UP, -a)
		k2.box(Vector3(c.x, y + 0.55, c.z) + dir.call(a) * ((R + R1) * 0.5), Vector3(R1 - R, 1.1, 0.2), rail_col, "concrete", true, B, false, -1.0)
		var ab := th0 + sd * (span * 0.5 - 1.0 / Rs)
		k2.beam(Vector3(c.x, y - 6.0, c.z) + dir.call(ab) * R, Vector3(c.x, y - 0.6, c.z) + dir.call(ab) * (R1 - 0.6), 0.35, Color(0.4, 0.42, 0.46), "concrete", false, false, -1.0)
	var spaces := []
	var order := [0.0, -1.0, 1.0, -2.0, 2.0]
	for j in BAY_N: spaces.append(Vector3(c.x, y, c.z) + dir.call(th0 + float(order[j]) * step) * Rs)
	for j in BAY_N + 1:                                       # radial lines between the spaces (white neon, flush)
		var a := th0 + (float(j) - BAY_N * 0.5) * step
		k2.box(Vector3(c.x, y + 0.02, c.z) + dir.call(a) * Rs, Vector3(SPACE_D, 0.04, 0.14), LINE_WHITE, "neon", false, Basis(Vector3.UP, -a), false, -1.0)
	var F: Vector3 = Vector3(c.x, y, c.z) + u * R
	k2.box(F + u * 0.12 + Vector3(0, 3.2, 0), (Vector3(0.1, 2.2, 2.2) if absf(u.x) > 0.5 else Vector3(2.2, 2.2, 0.1)), PARK_BLUE, "neon", false, Basis(), false, -1.0)   # the P sign's lit panel (on the wall)
	var tier_n := 1 if y < 300.0 else (2 if y < 500.0 else 3)
	_p_sign(k2, F + u * 0.17 + Vector3(0, 3.2, 0), u, tier_n)
	return {"deck": y, "spaces": spaces, "face": u, "tower": t, "box": box, "sign": F + u * 0.25 + Vector3(0, 3.2, 0), "curved": true, "r": [R, R1], "span": span}

## a lit "P" + `ticks` level bars on a face (normal u) centred at S — neon boxes in the kit's own neon batch (no Label3D:
## 15 signs were up to 15 draws; RB2 had no room — Iris 11-11 16:36)
func _p_sign(k, S: Vector3, u: Vector3, ticks: int, col := Color(0.92, 0.96, 1.0)) -> void:
	var w := Vector3(-u.z, 0, u.x)
	var sz := func(sw: float, su: float) -> Vector3: return Vector3(absf(w.x) * sw + absf(u.x) * 0.12, su, absf(w.z) * sw + absf(u.z) * 0.12)
	var P0 := S + u * 0.1 - w * 0.5
	k.box(P0 + w * -0.35, sz.call(0.28, 2.0), col, "neon", false, Basis(), false, -1.0)                       # the stem
	k.box(P0 + w * 0.1 + Vector3(0, 0.86, 0), sz.call(0.9, 0.28), col, "neon", false, Basis(), false, -1.0)   # the top
	k.box(P0 + w * 0.1 + Vector3(0, 0.04, 0), sz.call(0.9, 0.28), col, "neon", false, Basis(), false, -1.0)   # the waist
	k.box(P0 + w * 0.45 + Vector3(0, 0.45, 0), sz.call(0.28, 1.1), col, "neon", false, Basis(), false, -1.0)  # the bowl
	for i in ticks:                                                      # the level: 1 bar = street, 2 = 400, 3 = 600 · a garage: one per level
		k.box(S + u * 0.1 + w * 0.75 + Vector3(0, -0.9 + i * (1.9 / maxf(ticks, 1)), 0), sz.call(0.45, 0.09), Color(0.3, 1.0, 0.45), "neon", false, Basis(), false, -1.0)

## a GARAGE_N-story garage on tower t's roof (the tour parks on its roof deck)
func _garage(t: Dictionary) -> bool:
	var c: Vector3 = t.c; var R: float = float(c.y) + float(t.s.y)
	var fcs := _bay_faces(t)
	var u: Vector3 = fcs[0] if not fcs.is_empty() else Vector3(1, 0, 0)
	var w := Vector3(-u.z, 0, u.x)
	var Lu: float = (t.s.x if absf(u.x) > 0.5 else t.s.z) - 0.6       # depth (toward the entry)
	var Lw: float = (t.s.z if absf(u.x) > 0.5 else t.s.x) - 0.6       # width along the entry face
	var H: float = GARAGE_N * STORY
	var gbox := AABB(Vector3(c.x - t.s.x * 0.5, R, c.z - t.s.z * 0.5), Vector3(t.s.x, H + 1.5, t.s.z))
	if not _clear_box(gbox.grow(1.0), t): return false
	for o in _obs:                                       # its tower's obstacle box grows by the garage (roof floor + every leg's clearance)
		if o.t != null and o.t == t: (o.box as AABB).size.y = maxf((o.box as AABB).end.y, R + H + 2.0) - (o.box as AABB).position.y
	var sz := func(au: float, aw: float, h: float) -> Vector3: return Vector3(au, h, aw) if absf(u.x) > 0.5 else Vector3(aw, h, au)
	var nw := maxi(1, int(floor(Lw / SPACE_W)))
	var spaces := []
	for k in GARAGE_N:
		var y: float = R + (k + 1) * STORY
		_kit.box(Vector3(c.x, y - 0.2, c.z), sz.call(Lu, Lw, 0.4), Color(0.2, 0.21, 0.24), "concrete", true, Basis(), false, -1.0)
		for side in [-1.0, 1.0]:                          # parapets: the back + both sides (the entry face is open)
			_kit.box(Vector3(c.x, y + 0.5, c.z) + w * side * (Lw * 0.5 - 0.1), sz.call(Lu, 0.2, 1.0), Color(0.32, 0.33, 0.37), "concrete", true, Basis(), false, -1.0)
		_kit.box(Vector3(c.x, y + 0.5, c.z) - u * (Lu * 0.5 - 0.1), sz.call(0.2, Lw, 1.0), Color(0.32, 0.33, 0.37), "concrete", true, Basis(), false, -1.0)
		_kit.box(Vector3(c.x, y + 1.02, c.z) - u * (Lu * 0.5 - 0.1), sz.call(0.22, Lw, 0.05), PARK_BLUE, "neon", false, Basis(), false, -1.0)
		# entry / exit lanes at the open face: IN (green) on the +w half, OUT (red) on the −w half
		for side in [-1.0, 1.0]:
			_kit.box(Vector3(c.x, y + 0.03, c.z) + u * (Lu * 0.5 - 0.4) + w * side * Lw * 0.25, sz.call(0.25, Lw * 0.45, 0.04),
				Color(0.3, 1.0, 0.45) if side > 0 else Color(1.0, 0.3, 0.3), "neon", false, Basis(), false, -1.0)
		# spaces: two rows (back + front) along the width
		for row in [-1.0, 1.0]:
			var rc: Vector3 = Vector3(c.x, y, c.z) + u * float(row) * (Lu * 0.25)
			for j in nw + 1:
				var a: Vector3 = rc + w * (float(j) - nw * 0.5) * SPACE_W + Vector3(0, 0.02, 0)
				_kit.box(a, sz.call(minf(SPACE_D, Lu * 0.45), 0.14, 0.04), LINE_WHITE, "neon", false, Basis(), false, -1.0)
			if k == GARAGE_N - 1:
				for j in nw: spaces.append(rc + w * (float(j) - (nw - 1) * 0.5) * SPACE_W)
	for px in [-1.0, 1.0]:                               # corner pillars, full height
		for pz in [-1.0, 1.0]:
			_kit.box(Vector3(c.x + px * (t.s.x * 0.5 - 0.5), R + H * 0.5, c.z + pz * (t.s.z * 0.5 - 0.5)), Vector3(0.7, H, 0.7), Color(0.28, 0.29, 0.33), "concrete", true, Basis(), false, -1.0)
	var top_y: float = R + H
	var GS := Vector3(c.x, top_y - 2.0, c.z) + u * (Lu * 0.5 + 0.35)   # the sign on the entry face's top story pillar line
	_kit.box(GS + Vector3(0, 0, 0) - u * 0.05, sz.call(0.1, 2.6, 2.4), PARK_BLUE, "neon", false, Basis(), false, -1.0)
	_p_sign(_kit, GS, u, GARAGE_N)
	for side in [-1.0, 1.0]:                             # the entry beacons (amber) on the roof deck's open corners
		_kit.box(Vector3(c.x, top_y + 1.2, c.z) + u * (Lu * 0.5 - 0.4) + w * side * (Lw * 0.5 - 0.4), Vector3(0.3, 2.4, 0.3), Color(1.0, 0.7, 0.2), "neon", false, Basis(), false, -1.0)
	# the tour's space order: the one nearest the deck's centre first
	spaces.sort_custom(func(a, b): return Vector2(a.x - c.x, a.z - c.z).length() < Vector2(b.x - c.x, b.z - c.z).length())
	var idx := pads.size()
	pads.append({"top": spaces[0], "r": minf(Lu, Lw) * 0.5, "tower": t, "spaces": spaces, "park": "garage"})
	var r: float = minf(Lu, Lw) * 0.5
	_obs.append({"box": AABB(Vector3(c.x - r - 1.0, top_y - 0.5, c.z - r - 1.0), Vector3(2.0 * r + 2.0, HOP + 14.0, 2.0 * r + 2.0)), "t": null, "pad": idx})
	park_stops.append({"kind": "garage", "pad": idx, "deck": top_y, "spaces": spaces, "face": u, "tower": t, "box": gbox, "levels": GARAGE_N,
		"sign": Vector3(c.x, top_y + 3.0, c.z) + u * (Lu * 0.5)})
	return true

## EXTRA BAYS on the supertalls (not on the tour — reached by air): [tower centre, face, tier]. East faces of the x = 93.75
## row: away from every lane (Skyway 5 runs west of them, the 400 m Crosstowns cross north of −151, the 600 m Skyway 3 at
## x = 37.5). Decks: street tier BAY_MAX_Y, else the tier's base − 6 m (under its north band). CB16e keeps every one ≥ CAR_R
## + 2 m off every car path and flush with its tower's setback tier at that height.
const EXTRA_BAYS := [[Vector2(93.75, -170.0), Vector3(1, 0, 0), 0], [Vector2(93.75, -281.0), Vector3(1, 0, 0), 0],
	[Vector2(93.75, -170.0), Vector3(1, 0, 0), 1], [Vector2(93.75, -207.0), Vector3(1, 0, 0), 1], [Vector2(93.75, -281.0), Vector3(1, 0, 0), 1],
	[Vector2(93.75, -207.0), Vector3(1, 0, 0), 2], [Vector2(93.75, -281.0), Vector3(1, 0, 0), 2]]
## (city_big.gd's supertall_half — copied, not preloaded: city_big preloads this script) the half-width of a supertall's
## setback tier at height y (SKY_SPIRE 0.07)
static func _st_half(t: Dictionary, y: float) -> float:
	var w: float = t.s.x; var body: float = float(t.top) * (1.0 - 0.07)
	return w * 0.5 if y < body * 0.5 else (w * 0.4 if y < body * 0.8 else w * 0.3)
## (oldcityD1b-1114) with D1 on, the x 93.75 row's 724 m towers at z −207 / −281 are gone (D1's x 75 street): their 5 bays move to
## the 818 m HELIX's WEST face (−50, −244 — away from Skyway 1, over the x −75 street) at 400 + 600 m, and the 683 m at (93.75, −170) at 600 m
const EXTRA_BAYS_D1 := [[Vector2(93.75, -170.0), Vector3(1, 0, 0), 0], [Vector2(93.75, -170.0), Vector3(1, 0, 0), 1], [Vector2(93.75, -170.0), Vector3(1, 0, 0), 2],
	[Vector2(-50.0, -244.0), Vector3(-1, 0, 0), 1], [Vector2(-50.0, -244.0), Vector3(-1, 0, 0), 2]]   # (the helix's street-tier bay would touch pad 3's airspace)
static func extra_bays_list() -> Array: return EXTRA_BAYS_D1 if d1_on() else EXTRA_BAYS
func _extra_bays(all_towers: Array) -> void:
	for eb in extra_bays_list():
		var at: Vector2 = eb[0]; var tier: int = eb[2]
		var tw = null
		for t in all_towers: if Vector2(t.c.x, t.c.z).distance_to(at) < 1.0 and t.has("top"): tw = t
		if tw == null: conflicts.append("extra bay: no supertall at %s" % at); continue
		var y: float = BAY_MAX_Y if tier == 0 else float(TIER_BASE[tier]) - 6.0
		var b := _bay_at(tw, eb[1], y, true, null, _st_half(tw, y))
		if b.is_empty(): conflicts.append("extra bay at %s tier %d blocked" % [at, tier]); continue
		b["tier"] = tier; b["kind"] = "extra"
		_obs.append({"box": (b.box as AABB).grow(0.5) if tier == 0 else AABB((b.box as AABB).position - Vector3(0.5, 0.5, 0.5), (b.box as AABB).size + Vector3(1.0, 4.0, 1.0)), "t": null})
		extra_bays.append(b)

## (tests, dump) the parking as plain data
func parking_dump() -> Dictionary:
	var f := func(b): return {"kind": b.get("kind", "extra"), "deck": b.deck, "tier": b.get("tier", 0), "spaces": (b.spaces as Array).map(func(v): return [v.x, v.y, v.z]), "pad": b.get("pad", -1)}
	return {"stops": park_stops.map(f), "extra": extra_bays.map(f)}

# ---------------------------------------------------------------- (tunnels2-1111, DK-67) UP + DOWN TUNNEL PAIRS
## Zeke 11-11 ~18:1x (after the holo_tunnels still): "too many up and down tunnels, and there need to be SEPARATE up tunnels
## and down ones." So a level change happens in a TUNNEL PAIR (like Aurelion's UP / DOWN lift shafts): at a junction, an UP
## tunnel and a DOWN tunnel PAIR_OFF m either side of its centre along ONE of its two streets (2·PAIR_OFF − 2·TUNNEL_R m of
## air between the tubes), ONE-WAY each — cars climb only in an UP tunnel, sink only in a DOWN one (CB16g). Far fewer: the
## pairs are placed (Zeke 11-11 ~18:2x via Iris) ONE PAIR EVERY ~10 BLOCKS — PAIR_PITCH on Lumen's 37.5 m block grid, spread
## over the flown network and snapped to the nearest junction a pair can stand at; the reach that gives is MEASURED
## (reach_worst ≤ COL_REACH, CB16b), not forced with more pairs. Interstate shuttles' TURN-ABOUTS fold into a pair on their
## own lane near its end (the shuttle runs into the UP / DOWN tube its U-turn needs, rises / sinks, turns about in place and
## runs back); a lane with no pair near an end keeps a ONE-WAY turn-about tube 25 m past that end (UP at one end, DOWN at
## the other — a split pair, outside the city).
## A pad leg that turns from one street onto another turns only at a pair, through the tube its level change needs, and only
## when that tube is on its side of the junction (on the street it arrives by, before the junction, or on the one it leaves
## by, after it): no reversal. Every tube runs from the street tier to the first obstacle over it (an EXPRESS pair reaches
## the 800 m tier); every heading level of every street through its junction is an exit (CB16f).
## Drawn (clients) as HOLO TUNNELS: a near-invisible glass tube that LIGHTS UP round each tier's bands — an UP tube green
## with ▲ chevrons streaming up all round, a DOWN tube amber with ▼ streaming down — and an EXIT ARROW at every heading level
## it spans (N cyan · E green · S amber · W magenta). Light, not matter: no collider (hole_audit NON_SOLID
## "skylanes/holotunnels"), no shadows, 2 MultiMesh draws in all.
const PAIR_OFF := 10.0              ## m from the junction's centre to each tube's axis (tubes 20 m apart: 6 m of air between)
const PAIR_PITCH := 375.0           ## m — ONE PAIR EVERY ~10 BLOCKS (Zeke 11-11 ~18:2x; Lumen's lots are 37.5 m apart)
const SNAP_MAX := 75.0              ## m — a grid point snaps to a junction at most 2 blocks away
const FOLD_MAX := 75.0              ## m — a shuttle's U-turn folds into a pair on its lane within 2 blocks of the lane's end
const COL_REACH := 110.0            ## m — the worst lot's distance to a tunnel that spacing gives (MEASURED 11-11: 99.3 m, reach_worst / CB16b)
const NET_GROW := 40.0              ## m the network's box grows for "a lot in the network"
const TUNNEL_R := 7.0               ## m — the tube's radius (a car sphere 3 m + 4)
const TUNNEL_VIS := 500.0           ## m — the tubes fade out by here (shader; 900 blanketed the skyline in the 11-11 still)
const UP_COL := Color(0.3, 1.0, 0.45)
const DOWN_COL := Color(1.0, 0.72, 0.25)
var pairs: Array = []               ## [{j: Vector2 (junction), axis ("ns" | "ew": the street the tubes sit on), up, down: Vector2, why}]
var columns: Array = []             ## the TUBES: [{at: Vector2, kind ("up" | "down"), pair, lo, hi, exits: [[tier, q]]}]
var holo_exits := 0
var columns_dropped: Array = []    ## (boot line, tests) [at, why] candidate pairs that got no tunnels
var shuttle_ends := {}              ## lane index → [along of its b-end tube, along of its a-end tube] (its U-turns)
var reach_worst := 0.0              ## (tests, boot line) m — the furthest lot in the flown network from a tunnel

## a tube at `at`: [lo, hi, why-not ("" = fine)] — from the street tier up to the first obstacle over the car's room (a sphere
## anywhere within TUNNEL_R − CAR_R of the axis clears every obstacle; _blocked_ivs grows them by CAR_R)
func _tube_span(at: Vector2) -> Array:
	var lo: float = levels[0] - 8.0
	var hi: float = float(tier_levels[tier_levels.size() - 1][3]) + 10.0
	var ring := PackedVector3Array([Vector3(at.x, 0, at.y)])
	for k in 8: ring.append(Vector3(at.x + cos(TAU * k / 8.0) * (TUNNEL_R - CAR_R), 0, at.y + sin(TAU * k / 8.0) * (TUNNEL_R - CAR_R)))
	for iv in _blocked_ivs(ring, []):
		if iv.x <= lo and iv.y >= lo: return [lo, lo, "blocked at the street tier"]
		if iv.x > lo: hi = minf(hi, iv.x - 2.0)
	if not _donut.is_empty():
		var y := lo
		while y < hi:
			if _donut_hit(Vector3(at.x, y, at.y), TUNNEL_R): hi = y - 2.0; break
			y += 4.0
	if hi < levels[3] + 6.0: return [lo, hi, "capped at %.0f m" % hi]
	return [lo, hi, ""]

## every junction of two streets the code flies: [J, ns street index, ew street index]
func _junctions() -> Array:
	var out := []
	for s1 in streets.size():
		var A: Dictionary = streets[s1]
		if A.axis != "ns": continue
		for s2 in streets.size():
			var B: Dictionary = streets[s2]
			if B.axis != "ew": continue
			if _in_span(A, float(B.at)) and _in_span(B, float(A.at)): out.append([Vector2(A.at, B.at), s1, s2])
	return out

func pair_at(j: Vector2) -> Dictionary:
	for p in pairs: if (p.j as Vector2).distance_to(j) < 0.5: return p
	return {}

## a pair at junction j with its tubes along `axis`, both tubes clear to `need_y` (+ 4) — {} when it can't stand there
func _try_pair(j: Vector2, axis: String, need_y: float, why: String, flip := false) -> Dictionary:
	var off := (Vector2(0, PAIR_OFF) if axis == "ns" else Vector2(PAIR_OFF, 0)) * (-1.0 if flip else 1.0)   # (flip: UP on the −x / −z side)
	var res := {"j": j, "axis": axis, "up": j + off, "down": j - off, "why": why}
	for k in ["up", "down"]:
		var sp := _tube_span(res[k])
		if sp[2] != "" or float(sp[1]) < need_y + 4.0:
			columns_dropped.append([res[k], "%s pair %s: %s" % [axis, why, sp[2] if sp[2] != "" else "capped at %.0f m" % sp[1]]]); return {}
		res[k + "_span"] = sp
	return res

## (tunnels2-1111) the pad pairs with NO street route under the current pairs (no shared street, no turn at a pair): {Vector2i: true}
func _route_bans() -> Dictionary:
	var banned := {}
	for a in pads.size():
		for b in pads.size():
			if a == b or (is_high(a) and is_high(b)): continue
			var A: Vector3 = pads[a].top; var B: Vector3 = pads[b].top
			if is_high(a) or is_high(b):
				var H: Vector3 = B if is_high(b) else A
				var sh = null
				for k in SHAFTS: if (SHAFTS[k].pad as Vector2).distance_to(Vector2(H.x, H.z)) < 3.0: sh = SHAFTS[k]
				if sh == null: continue
				var F: Vector2 = sh.up if is_high(b) else sh.down
				if is_high(b): B = Vector3(F.x, 0, F.y)
				else: A = Vector3(F.x, 0, F.y)
			if _street_cands(A, B).is_empty(): banned[Vector2i(a, b)] = true
	return banned

## does a whole pad tour exist with every leg clear under the current pairs? (the same ban + re-plan _plan runs, ≤ 5 tours)
func _tour_ok() -> bool:
	if pads.size() < 2: return true
	var bans := _route_bans()
	var nc := conflicts.size()
	var ok := false
	for attempt in 5:
		var order := _tour(bans)
		var bad := false
		for j in order.size():
			if bans.has(Vector2i(order[j], order[(j + 1) % order.size()])): bad = true
		if bad: break                                      # (no tour avoids the banned pairs)
		var res := _plan_order(order, nc)
		if (res.failed as Array).is_empty(): ok = true; break
		for f in res.failed: bans[f] = true; bans[Vector2i(f.y, f.x)] = true
	conflicts.resize(nc)
	return ok

## (tunnels2-1111) a TURN PAIR at junction J for a leg arriving on A1 (at ua) and leaving on A2 (to ub): the first variant (axis ×
## which side UP is on) whose needed tube stands on the leg's side — on A1 before J, or on A2 after it — with SEG_MIN of
## street before / after it, both tubes clear to the street tier's top. Cached per junction + need.
const TURN_PAIR_S := 60.0           ## s — the router's extra cost of a NEW pair (an existing one is used first)
var _tp_cache := {}
func _turn_pair(J: Vector2, A1: Dictionary, A2: Dictionary, ua: float, ub: float, j1: float, j2: float, up: bool) -> Dictionary:
	var key := "%s|%s|%s|%s|%s|%s" % [J, A1.name, signf(ua - j1), A2.name, signf(ub - j2), up]
	if _tp_cache.has(key): return _tp_cache[key]
	var got := {}
	for ax in [A1.axis, A2.axis]:
		for fl in [false, true]:
			var off := (Vector2(0, PAIR_OFF) if ax == "ns" else Vector2(PAIR_OFF, 0)) * (-1.0 if fl else 1.0)
			var T: Vector2 = J + off if up else J - off
			var T3 := Vector3(T.x, 0, T.y)
			if ax == A1.axis:
				var ut := _along(A1, T3)
				if signf(ut - j1) != signf(ua - j1) or absf(ut - ua) < SEG_MIN: continue
			else:
				var ut := _along(A2, T3)
				if signf(ut - j2) != signf(ub - j2) or absf(ub - ut) < SEG_MIN: continue
			var nd := columns_dropped.size()
			got = _try_pair(J, ax, levels[3], "turn", fl)
			columns_dropped.resize(nd)
			if not got.is_empty(): break
		if not got.is_empty(): break
	_tp_cache[key] = got
	return got

func _pairs() -> void:
	pairs.clear(); columns.clear(); columns_dropped.clear(); shuttle_ends.clear(); reach_worst = 0.0
	if levels.is_empty(): return
	var js := _junctions()
	var top_y: float = float(tier_levels[tier_levels.size() - 1][3])
	# 1. (Zeke 11-11 ~18:2x via Iris) ONE PAIR EVERY ~10 BLOCKS: per axis n = round(extent / PAIR_PITCH) (≥ 1) grid points spread
	#    end to end over the flown network (one = its middle; Lumen's network is ~6 × 9.5 blocks ⇒ ONE pair), each snapped to
	#    the nearest junction (≤ SNAP_MAX) where both tubes are clear to the 800 m tier AND the pad tour still routes
	var xs := []; var zs := []
	for st in streets:
		if st.axis == "ns": xs.append(float(st.at)); zs.append(float(st.a)); zs.append(float(st.b))
		else: zs.append(float(st.at)); xs.append(float(st.a)); xs.append(float(st.b))
	var gx := _grid_1d(xs.min(), xs.max()); var gz := _grid_1d(zs.min(), zs.max())
	var shuttle_lane := {}                                 # the lanes whose shuttles could fold their U-turn into a pair on them
	for sd in SHUTTLES: if int(sd[0]) < lanes.size(): shuttle_lane[int(sd[0])] = true
	for z in gz:
		for x in gx:
			var g := Vector2(x, z)
			var order := js.duplicate()
			order.sort_custom(func(p1, p2): return (p1[0] as Vector2).distance_to(g) < (p2[0] as Vector2).distance_to(g))
			for jj in order:
				var J: Vector2 = jj[0]
				if not pair_at(J).is_empty(): break
				var axes := []                                   # a lane with a shuttle through J first (its U-turn folds in)
				for li in shuttle_lane:
					var ln: Dictionary = lanes[li]
					if absf(_lat(ln, Vector3(J.x, 0, J.y))) < 0.5 and not axes.has(ln.axis): axes.append(ln.axis)
				for ax in ["ns", "ew"]: if not axes.has(ax): axes.append(ax)
				var got := {}
				for ax in axes:
					got = _try_pair(J, ax, levels[3], "grid (%.0f, %.0f)" % [g.x, g.y])   # (the pad legs fly the street tier: needn't be express)
					if not got.is_empty(): break
				if not got.is_empty(): pairs.append(got); break
	# 2. the shuttles' TURN-ABOUTS: folded into a pair on the lane's own line within FOLD_MAX of its end (the tube its U-turn
	#    needs); otherwise a ONE-WAY TURN-ABOUT TUBE UTURN_PAST m past the end — only the kind that end needs (the lane's UP
	#    tube at one end, its DOWN tube at the other: a split pair, outside the city)
	for sd in SHUTTLES:
		var li: int = sd[0]
		if li >= lanes.size() or shuttle_ends.has(li): continue
		var ln: Dictionary = lanes[li]
		var tier: int = int(sd[2]) if sd.size() > 2 else 0
		var tl: PackedFloat32Array = tier_levels[tier] if tier < tier_levels.size() else levels
		var need: float = maxf(tl[0], maxf(tl[1], maxf(tl[2], tl[3])))
		var sg := signf(float(ln.b) - float(ln.a))
		var y1: float = tl[_dir_of(ln, sg)]; var y2: float = tl[_dir_of(ln, -sg)]
		var ends := []
		for e in [[float(ln.b), sg, y2 > y1], [float(ln.a), -sg, y1 > y2]]:     # [end, outward sign, needs UP]
			var got = null
			for pi in pairs.size():
				var p: Dictionary = pairs[pi]
				var J3 := Vector3(p.j.x, 0, p.j.y)
				if p.axis != ln.axis or absf(_lat(ln, J3)) > 0.5 or absf(_along(ln, J3) - float(e[0])) > FOLD_MAX: continue
				var T: Vector2 = p.up if e[2] else p.down
				got = _along(ln, Vector3(T.x, 0, T.y)); break
			if got == null:
				var u: float = float(e[0]) + float(e[1]) * UTURN_PAST
				var c := _on(ln, u, 0.0, 0.0); var at := Vector2(c.x, c.z)
				var sp := _tube_span(at)
				if sp[2] != "" or float(sp[1]) < need + 4.0:
					columns_dropped.append([at, "turn-about %s: %s" % [ln.name, sp[2] if sp[2] != "" else "capped at %.0f m" % sp[1]]])
				else:
					var dup := false
					for col in columns: if (col.at as Vector2).distance_to(at) < 0.5: dup = true
					if not dup: columns.append({"at": at, "kind": "up" if e[2] else "down", "pair": -1, "lo": sp[0], "hi": sp[1], "exits": _tube_exits(at, sp[0], sp[1], UTURN_PAST + 1.0)})
					got = u
			ends.append(got)
		if ends[0] == null or ends[1] == null: conflicts.append("shuttle on %s: no turn-about tunnel" % ln.name); continue
		shuttle_ends[li] = ends
	_pair_tubes()

## the tubes of every pair (grid + the TURN pairs the legs built) ahead of the turn-about tubes, and the reach they give
## (Zeke: "coverage = whatever that spacing gives" — measured, not forced). Exits: every heading level of every street
## through the junction, open at that tier
func _pair_tubes() -> void:
	var rest := columns.filter(func(c): return int(c.pair) < 0)
	columns.clear()
	for pi in pairs.size():
		var p: Dictionary = pairs[pi]
		for k in ["up", "down"]:
			var sp: Array = p[k + "_span"]
			columns.append({"at": p[k], "kind": k, "pair": pi, "lo": sp[0], "hi": sp[1], "exits": _tube_exits(p.j, sp[0], sp[1], 0.0)})
	columns.append_array(rest)
	reach_worst = 0.0
	for c in _net_lots():
		var d := INF
		for col in columns: d = minf(d, (col.at as Vector2).distance_to(c))
		reach_worst = maxf(reach_worst, d)
	if reach_worst > COL_REACH: conflicts.append("tunnels: the worst lot is %.0f m from one > COL_REACH %.0f" % [reach_worst, COL_REACH])

## grid points along one axis of the flown network: n = round(extent / PAIR_PITCH) (≥ 1), spread end to end (one = the middle)
func _grid_1d(a: float, b: float) -> Array:
	var n := maxi(1, roundi((b - a) / PAIR_PITCH))
	if n <= 1: return [0.5 * (a + b)]
	var out := []
	for i in n: out.append(lerpf(a, b, float(i) / (n - 1)))
	return out

## a tube's exits: every heading level of every street through `at` (an interstate reaches `reach` past its ends) open at that tier
func _tube_exits(at: Vector2, lo: float, hi: float, reach: float) -> Array:
	var exits := []
	for t in tier_levels.size():
		for q in 4:
			var y: float = tier_levels[t][q]
			if y < lo or y > hi - 4.0: continue
			for st in streets:
				if (st.axis == "ns") != (q % 2 == 0): continue
				var ua := _along(st, Vector3(at.x, 0, at.y))
				var r: float = reach if int(st.li) >= 0 else 0.0
				if absf(_lat(st, Vector3(at.x, 0, at.y))) > 1.0 or ua < minf(st.a, st.b) - r or ua > maxf(st.a, st.b) + r: continue
				var cl: Array = st.get("closed_tiers", [])
				if t < cl.size() and bool(cl[t][q]): continue
				exits.append([t, q]); break
	return exits

## the building lots inside the flown network (the streets' box + NET_GROW): their centres (x, z)
func _net_lots() -> Array:
	var xs := []; var zs := []
	for st in streets:
		if st.axis == "ns": xs.append(float(st.at)); zs.append(float(st.a)); zs.append(float(st.b))
		else: zs.append(float(st.at)); xs.append(float(st.a)); xs.append(float(st.b))
	var out := []
	if xs.is_empty(): return out
	var x0: float = xs.min() - NET_GROW; var x1: float = xs.max() + NET_GROW; var z0: float = zs.min() - NET_GROW; var z1: float = zs.max() + NET_GROW
	var seen := {}
	for o in _obs:
		if not (o.t is Dictionary and (o.t as Dictionary).has("c")): continue
		var c: Vector3 = o.t.c
		if c.x < x0 or c.x > x1 or c.z < z0 or c.z > z1: continue
		var key := Vector2(c.x, c.z)
		if seen.has(key): continue
		seen[key] = true; out.append(key)
	return out

## the tube a level change Y1 → Y2 at junction J needs: {} when J has no pair
func pair_tube(J: Vector2, Y1: float, Y2: float) -> Dictionary:
	var p := pair_at(J)
	if p.is_empty(): return {}
	return {"at": p.up if Y2 > Y1 else p.down, "axis": p.axis}

## (Zeke 11-11 via Iris, 16:09 — "ALL LEVELS CONNECT TO ALL SHAFTS") every lift SHAFT is enterable + exitable at EVERY tier
## it crosses, not only at the street tier: at each tier, each heading level whose street (interstate or plain) runs within
## HOP_MAX of the shaft and is OPEN at that tier gets a PORT — a level hop between the shaft and that street's centreline
## at that height (entry: street → shaft, exit: shaft → street; the shaft stays one-way up / down). A port is kept only if
## the hop is clear (every obstacle grown CAR_R). Climbs stay inside the shaft (rule 4) — a port is level. Columns get the
## same at every tier through their exits (CB16f). Drawn: an exit arrow at the shaft's wall pointing along the hop.
var shaft_ports: Array = []         ## [{key, up, tier, q, y, at (shaft xz), to (street xz), street}]
func _shaft_ports() -> void:
	shaft_ports.clear()
	for key in SHAFTS:
		var sh: Dictionary = SHAFTS[key]
		var top := -1.0
		for pd in pads: if (sh.pad as Vector2).distance_to(Vector2(pd.top.x, pd.top.z)) < 3.0: top = float(pd.top.y)
		if top < 0.0: continue
		for up in [true, false]:
			var f: Vector2 = sh.up if up else sh.down
			var hi: float = top + float(sh.in_y if up else sh.out_y)
			for t in tier_levels.size():
				for q in 4:
					var y: float = tier_levels[t][q]
					if y > hi - 4.0: continue
					var best = null; var bd := INF
					for st in streets:
						if (st.axis == "ns") != (q % 2 == 0): continue
						var P := Vector3(f.x, 0, f.y)
						var la := absf(_lat(st, P)); var ua := _along(st, P)
						if la > HOP_MAX or not _in_span(st, ua): continue
						var cl: Array = st.get("closed_tiers", [])
						if t < cl.size() and bool(cl[t][q]): continue
						if la < bd: bd = la; best = [st, _on(st, ua, 0.0, y)]
					if best == null: continue
					var line := PackedVector3Array()
					var to: Vector3 = best[1]
					for i in 9: line.append(Vector3(f.x, 0, f.y).lerp(Vector3(to.x, 0, to.z), i / 8.0))
					if not _height_ok(line, _blocked_ivs(line, []), y): continue
					shaft_ports.append({"key": key, "up": up, "tier": t, "q": q, "y": y, "at": f, "to": Vector2(to.x, to.z), "street": best[0].name})

## the tubes + exit arrows as pure data (tests): {tubes: [[centre, height, kind ("up" | "down")]], exits: [[pos, fwd, colour]]}
func holo_tunnel_specs() -> Dictionary:
	var tubes := []; var ex := []
	var fwds := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
	for c in columns:
		var at: Vector2 = c.at
		tubes.append([Vector3(at.x, 0.5 * (c.lo + c.hi), at.y), c.hi - c.lo, c.kind])
		for e in c.exits:
			var f: Vector3 = fwds[e[1]]
			ex.append([Vector3(at.x, float(tier_levels[e[0]][e[1]]), at.y) + f * (TUNNEL_R - 0.3), f, DIR_COLS[e[1]]])
	for sp in shaft_ports:                                   # the shafts' ports: an arrow on the shaft's wall along the hop
		var at: Vector2 = sp.at; var to: Vector2 = sp.to
		var d := Vector3(to.x - at.x, 0, to.y - at.y)
		if d.length() < 0.5: continue
		d = d.normalized()
		ex.append([Vector3(at.x, float(sp.y), at.y) + d * (SHAFT_HALF + 0.5), d, DIR_COLS[sp.q]])
	return {"tubes": tubes, "exits": ex}

const _TUBE_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float vis = 500.0;
uniform vec4 tiers = vec4(130.0, 400.0, 600.0, 800.0);   // each tier's lowest band: the tube LIGHTS UP round the tiers only
varying vec3 wpos;
varying float circ;
varying vec3 tcol;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; circ = length((MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz) * 6.2832; tcol = COLOR.rgb; }
float band(float y, float b) { return smoothstep(b - 14.0, b - 6.0, y) * (1.0 - smoothstep(b + 36.0, b + 44.0, y)); }
void fragment() {
	// (tunnels2-1111) ONE-WAY tubes: the instance colour says which — UP green (chevrons ▲ streaming up all round), DOWN amber (▼ down)
	float dir = tcol.g > tcol.r ? 1.0 : -1.0;
	float side = abs(fract(UV.x * 4.0) - 0.5) * circ * 0.25;          // m from the nearest of 4 chevron lines round the tube
	float y = wpos.y;
	float lit = max(max(band(y, tiers.x), band(y, tiers.y)), max(band(y, tiers.z), band(y, tiers.w)));
	float t = y * dir - side * 0.9 - TIME * 5.0;
	float chev = smoothstep(0.8, 0.92, fract(t / 7.0)) * (1.0 - smoothstep(1.6, 2.2, side)) * lit;
	float ring = smoothstep(0.94, 1.0, abs(fract(y / 10.0) * 2.0 - 1.0)) * lit;
	float d = length(wpos - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(vis * 0.5, vis, d);
	float near = smoothstep(4.0, 14.0, d);             // inside / against the tube: barely there (no screen-filling glare)
	ALBEDO = mix(mix(vec3(0.35, 0.75, 1.0), tcol, 0.6), tcol, clamp(chev, 0.0, 1.0));
	ALPHA = (0.012 + 0.03 * lit + 0.45 * chev + 0.18 * ring) * fade * mix(0.2, 1.0, near);
	ALBEDO *= ALPHA;
}"""
const _EXIT_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;                         // the arrow points +V (the instance's forward)
	float a = abs(p.x) * 0.9 + p.y;
	float chev = step(-0.15, a) * step(a, 0.35) * step(abs(p.x), 0.95);
	ALBEDO = COLOR.rgb * chev * 1.6;
	ALPHA = chev;
}"""
## (skyrb-1111) the tube + the exit-arrow shader in ONE (UV2.x = 1 on an arrow's vertices, 2 on a lift sign's glyph): the
## whole holo-tunnel set + the lift signs are ONE baked mesh = 1 draw (the two MultiMeshes were 2). The tube half is _TUBE_SHADER's with its MODEL_MATRIX circumference
## (x-scale 1 ⇒ 2π) as a constant; the arrow half is _EXIT_SHADER's
const _HOLO_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float vis = 500.0;
uniform vec4 tiers = vec4(130.0, 400.0, 600.0, 800.0);
varying vec3 wpos;
varying vec3 tcol;
varying float arrow;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; tcol = COLOR.rgb; arrow = UV2.x;
	if (UV2.x > 1.5) {                               // a lift sign's glyph: VERTEX = the sign's anchor, UV = the glyph's text-local
		vec3 f = CAMERA_POSITION_WORLD - wpos; f.y = 0.0;   //   x/y ⇒ a FIXED_Y billboard (the Label3D it replaces)
		f = length(f) > 0.001 ? normalize(f) : vec3(0.0, 0.0, 1.0);
		wpos += vec3(f.z, 0.0, -f.x) * UV.x + vec3(0.0, UV.y, 0.0);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(wpos, 1.0)).xyz;
	}
}
float band(float y, float b) { return smoothstep(b - 14.0, b - 6.0, y) * (1.0 - smoothstep(b + 36.0, b + 44.0, y)); }
void fragment() {
	if (arrow > 1.5) {                               // a lift sign's glyph (billboarded: front faces only)
		if (!FRONT_FACING) discard;
		ALBEDO = tcol * 1.3;
		ALPHA = 1.0;
	} else if (arrow > 0.5) {
		vec2 p = UV * 2.0 - 1.0;
		float a = abs(p.x) * 0.9 + p.y;
		float chev = step(-0.15, a) * step(a, 0.35) * step(abs(p.x), 0.95);
		ALBEDO = tcol * chev * 1.6;
		ALPHA = chev;
	} else {
		float circ = 6.2832;
		float dir = tcol.g > tcol.r ? 1.0 : -1.0;
		float side = abs(fract(UV.x * 4.0) - 0.5) * circ * 0.25;
		float y = wpos.y;
		float lit = max(max(band(y, tiers.x), band(y, tiers.y)), max(band(y, tiers.z), band(y, tiers.w)));
		float t = y * dir - side * 0.9 - TIME * 5.0;
		float chev = smoothstep(0.8, 0.92, fract(t / 7.0)) * (1.0 - smoothstep(1.6, 2.2, side)) * lit;
		float ring = smoothstep(0.94, 1.0, abs(fract(y / 10.0) * 2.0 - 1.0)) * lit;
		float d = length(wpos - CAMERA_POSITION_WORLD);
		float fade = 1.0 - smoothstep(vis * 0.5, vis, d);
		float near = smoothstep(4.0, 14.0, d);
		ALBEDO = mix(mix(vec3(0.35, 0.75, 1.0), tcol, 0.6), tcol, clamp(chev, 0.0, 1.0));
		ALPHA = (0.012 + 0.03 * lit + 0.45 * chev + 0.18 * ring) * fade * mix(0.2, 1.0, near);
		ALBEDO *= ALPHA;
	}
}"""
func _holo_baked(sp: Dictionary, root: Node3D) -> void:
	var V := PackedVector3Array(); var UV := PackedVector2Array(); var UV2 := PackedVector2Array(); var C := PackedColorArray(); var I := PackedInt32Array()
	var add := func(arr: Array, xf: Transform3D, col: Color, flag: float) -> void:
		var tv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var tu: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ti: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var base := V.size()
		for j in tv.size(): V.append(xf * tv[j]); UV.append(tu[j]); UV2.append(Vector2(flag, 0.0)); C.append(col)
		for i in ti: I.append(base + i)
	var tm := CylinderMesh.new(); tm.top_radius = TUNNEL_R; tm.bottom_radius = TUNNEL_R; tm.height = 1.0
	tm.cap_top = false; tm.cap_bottom = false; tm.radial_segments = 20; tm.rings = 1
	var ta: Array = tm.get_mesh_arrays()
	for tb in sp.tubes:
		add.call(ta, Transform3D(Basis().scaled(Vector3(1.0, float(tb[1]), 1.0)), tb[0]), UP_COL if tb[2] == "up" else DOWN_COL, 0.0)
	var qm := QuadMesh.new(); qm.size = Vector2(4.0, 4.0); qm.orientation = PlaneMesh.FACE_Y
	var qa: Array = qm.get_mesh_arrays()
	for e in sp.exits:
		var f: Vector3 = e[1]
		var b := Basis(Vector3.UP, atan2(-f.x, -f.z))     # (as the MultiMesh: flat + upright along f, the arrow's +V along f)
		add.call(qa, Transform3D(b, e[0]), e[2], 1.0)
		add.call(qa, Transform3D(b * Basis(Vector3.BACK, PI * 0.5), e[0]), e[2], 1.0)
	var sg: Array = _sign_tris()                      # the lift signs (UV2.x = 2)
	var sv: PackedVector3Array = sg[0]; var sc: PackedColorArray = sg[1]; var si: PackedInt32Array = sg[2]
	var sb := V.size()
	var su: PackedVector2Array = sg[3]
	for j in sv.size(): V.append(sv[j]); UV.append(su[j]); UV2.append(Vector2(2.0, 0.0)); C.append(sc[j])
	for i in si: I.append(sb + i)
	if V.is_empty(): return
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V; a[Mesh.ARRAY_TEX_UV] = UV; a[Mesh.ARRAY_TEX_UV2] = UV2; a[Mesh.ARRAY_COLOR] = C; a[Mesh.ARRAY_INDEX] = I
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mt := ShaderMaterial.new(); var sh := Shader.new(); sh.code = _HOLO_SHADER; mt.shader = sh
	mt.set_shader_parameter("vis", TUNNEL_VIS); mt.set_shader_parameter("tiers", Vector4(levels[0], TIER_BASE[1], TIER_BASE[2], TIER_BASE[3]))
	var mi := MeshInstance3D.new(); mi.name = "Holo"; mi.mesh = am; mi.material_override = mt
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)

func _holo_tunnels() -> void:
	var sp := holo_tunnel_specs()
	var root := Node3D.new(); root.name = "HoloTunnels"; add_child(root)
	if FOLD:
		_holo_baked(sp, root); holo_exits = sp.exits.size()
		return
	var tm := CylinderMesh.new(); tm.top_radius = TUNNEL_R; tm.bottom_radius = TUNNEL_R; tm.height = 1.0
	tm.cap_top = false; tm.cap_bottom = false; tm.radial_segments = 20; tm.rings = 1
	var mt := ShaderMaterial.new(); var sh := Shader.new(); sh.code = _TUBE_SHADER; mt.shader = sh; mt.set_shader_parameter("vis", TUNNEL_VIS); mt.set_shader_parameter("tiers", Vector4(levels[0], TIER_BASE[1], TIER_BASE[2], TIER_BASE[3]))
	tm.material = mt
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = tm; mm.instance_count = sp.tubes.size()
	for i in sp.tubes.size():
		var tb: Array = sp.tubes[i]
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(1.0, float(tb[1]), 1.0)), tb[0]))
		mm.set_instance_color(i, UP_COL if tb[2] == "up" else DOWN_COL)
	var mi := MultiMeshInstance3D.new(); mi.name = "Tubes"; mi.multimesh = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var qm := QuadMesh.new(); qm.size = Vector2(4.0, 4.0); qm.orientation = PlaneMesh.FACE_Y
	var me := ShaderMaterial.new(); var sh2 := Shader.new(); sh2.code = _EXIT_SHADER; me.shader = sh2; qm.material = me
	var em := MultiMesh.new(); em.transform_format = MultiMesh.TRANSFORM_3D; em.use_colors = true; em.mesh = qm; em.instance_count = sp.exits.size() * 2
	for i in sp.exits.size():
		var e: Array = sp.exits[i]
		var f: Vector3 = e[1]
		# QuadMesh FACE_Y: its UV.y runs toward −Z ⇒ yaw so the arrow's +V points along f (outward = the way out). Two crossed
		# quads: flat (read from above / below) + upright along f (read from the level, beside it)
		var b := Basis(Vector3.UP, atan2(-f.x, -f.z))
		em.set_instance_transform(2 * i, Transform3D(b, e[0]))
		em.set_instance_transform(2 * i + 1, Transform3D(b * Basis(Vector3.BACK, PI * 0.5), e[0]))
		em.set_instance_color(2 * i, e[2]); em.set_instance_color(2 * i + 1, e[2])
	var me2 := MultiMeshInstance3D.new(); me2.name = "Exits"; me2.multimesh = em; me2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(me2)
	holo_exits = sp.exits.size()

# ---------------------------------------------------------------- the timetable
## one lap = Σ (DWELL on pad i + leg i). Car k runs the same lap shifted by k·lap/N — so two cars meet a pad lap/N apart:
## the pad's busy window (the dwell + the straight-down/up columns) must be ≥ MIN_GAP shorter than that
func _schedule() -> void:
	starts.resize(legs.size()); lap = 0.0
	for i in legs.size():
		starts[i] = lap; lap += DWELL + float(legs[i].dur)
	if legs.size() != pads.size(): return
	var n := mini(FLEET.size(), MAX_CARS)
	_sync_holds(n)
	for k in n: cars.append({"model": FLEET[k], "off": float(k) * lap / n, "body": null})
	var worst := INF
	for i in legs.size():
		var busy := DWELL + column_s(i, true) + column_s((i - 1 + legs.size()) % legs.size(), false)
		worst = minf(worst, lap / n - busy)
	if worst < MIN_GAP: conflicts.append("pads double-booked: gap %.1f s < %.1f s" % [worst, MIN_GAP])
	_shuttles()

## (skycode-1111, Sky Code rule 6.3 + 8) THE JOINING CAR WAITS. Every pad leg stops at the top of its column (or the
## foot of the DOWN shaft) before it pulls out onto the street; here each gets the same HOLD (a hover) so that lap / n is a
## whole number of every interstate shuttle's loops (m a multiple of n, rate within ±10 %). Then the n pad cars meet the
## through traffic in the SAME place of every shuttle's loop — they ask the phase search for one window per join / leave /
## turn instead of n (with the legs on the streets, 5 of 8 shuttles found no phase ≥ PLAN_SEP clear: 11-11 first run).
## IRIS_SKY_NO_SYNC=1: no holds (the A/B).
var hold_s := 0.0                   ## (tests, boot line) the hold every pad leg waits at its column top
func _sync_holds(n: int) -> void:
	if OS.get_environment("IRIS_SKY_NO_SYNC") == "1" or levels.is_empty(): return
	var durs := _shuttle_durs()
	if durs.is_empty(): return
	var target := -1.0
	var L := ceilf(lap)
	while L < lap + 900.0:
		var ok := true
		for d in durs:
			var any := false
			var j := 1
			while j * n * d <= RATE_MAX * L:
				if j * n * d >= RATE_MIN * L: any = true; break
				j += 1
			if not any: ok = false; break
		if ok: target = L; break
		L += 0.5
	if target < 0.0: conflicts.append("no lap ≤ %.0f s lines the pad cars up with the shuttles" % (lap + 900.0)); return
	hold_s = (target - lap) / legs.size()
	# the pad cars against EACH OTHER (the shuttles are phased against them afterwards): every car runs the same lap shifted
	# by lap/n, so two of them can meet in a turn column / on a street (11-11: 7.8 m at Skyway 1 × Crosstown 15). The total
	# hold is fixed (the sync); how it is shared between the legs is searched (deterministic: a fixed seed) for the
	# split that keeps every pair of pad cars furthest apart, stopping at the first ≥ PLAN_SEP — rule 6.3, "the joining car
	# waits": a pair is separated by one of them hovering longer in its column.
	var base := []
	for lg in legs: base.append([PackedFloat32Array(lg.tt), float(lg.get("t_in", 0.0)), float(lg.get("t_out", 0.0))])
	var rng := RandomNumberGenerator.new(); rng.seed = 1111
	var best := []; var best_d := -INF
	for attempt in HOLD_TRIES:
		var hs := []
		var tot := hold_s * legs.size()
		if attempt == 0:
			for i in legs.size(): hs.append(hold_s)
		else:
			var w := []; var sw := 0.0
			for i in legs.size(): var x := rng.randf_range(0.15, 1.85); w.append(x); sw += x
			for i in legs.size(): hs.append(tot * float(w[i]) / sw)
		_apply_holds(hs, base)
		var d := _pad_sep(n)
		if d > best_d: best_d = d; best = hs
		plan_ms["hold_tries"] = attempt + 1
		if d >= PLAN_SEP: break
	_apply_holds(best, base)
	pad_sep = best_d
	if best_d < 2.0 * CAR_R + 2.0: conflicts.append("pad cars %.1f m apart (no hold split keeps %.0f m)" % [best_d, 2.0 * CAR_R + 2.0])

const HOLD_TRIES := 60
## (skycode-1111) a shuttle's loop runs at rate m·dur/lap: ≤ 1 so a through car never beats the speed limit (lumenfx-1106 let
## it run 10 % fast: 88 mph on an 80 mph interstate), ≥ 0.85
const RATE_MIN := 0.75               ## (0.85 forced a 1,185 s lap — 61 s of hover a leg — once the turn-about loops ran 52 / 42 s;
                                     ## DK-66: at 0.8 the per-tier speeds' 82 s street-tier loops forced 57 s holds — 0.75 gives ~6 s.
                                     ## A rate < 1 is a car flying UNDER its limit, never over)
const RATE_MAX := 1.0
var pad_sep := INF                  ## (tests, boot line) the closest two pad cars come over a lap (the hold split's result)
func _apply_holds(hs: Array, base: Array) -> void:
	lap = 0.0
	for i in legs.size():
		var lg: Dictionary = legs[i]; var si: int = int(lg.get("stop", -1))
		var h: float = hs[i] if si > 0 else 0.0
		var tt: PackedFloat32Array = (base[i][0] as PackedFloat32Array).duplicate()
		if si > 0:
			for j in range(si, tt.size()): tt[j] += h
		lg.tt = tt; lg.dur = tt[tt.size() - 1]; lg.hold = h
		if lg.has("t_in"): lg.t_in = float(base[i][1]) + h; lg.t_out = float(base[i][2]) + h
		starts[i] = lap; lap += DWELL + float(lg.dur)

## the closest approach of any two of the n pad cars over one lap (car k = car 0 shifted by k·lap/n): car 0's lap sampled
## every ~0.25 s (n·m samples), the pairs as index shifts d = 1 … n/2, closest point between samples (linear motion)
func _pad_sep(n: int) -> float:
	var ns := n * maxi(1, int(ceil(lap / 0.25 / n)))
	var dt := lap / ns
	var tr := PackedVector3Array(); tr.resize(ns)
	var save := cars.duplicate()
	cars.clear(); cars.append({"model": FLEET[0], "off": 0.0, "body": null})
	for i in ns: tr[i] = pose(0, i * dt).origin
	cars = save
	var best := INF
	var sh := ns / n
	for d in range(1, n / 2 + 1):
		for i in ns:
			var a := tr[i]; var b := tr[(i + d * sh) % ns]
			var p := b - a
			if p.length_squared() > 3600.0: continue
			var v := (tr[(i + 1 + d * sh) % ns] - tr[(i + 1) % ns]) - p
			var u := clampf(-p.dot(v) / maxf(v.length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, (p + v * u).length())
	return best

## (skycode-1111, Sky Code rules 4 + 5) a shuttle's loop: out along its interstate at its direction's level, UTURN_PAST m
## past the end into a TURN COLUMN (it slows into the bend up, rises / sinks straight to the other way's level, turning
## about in place — _headings — and leaves the other way), back over the whole interstate, the same at the other end. It
## replaces lumenfx-1106's teardrop BULB, which climbed in the open and turned ~260° within 100 m.
const UTURN_PAST := 25.0
var uturn_cols: Array = []          ## (tests) [Vector2] the shuttles' turn columns
## (tunnels2-1111) the turn-abouts are folded into the TUNNEL PAIRS nearest the lane's ends (_pairs: the tube its U-turn needs —
## UP or DOWN — on the lane's own line); UTURN_PAST is kept only for a lane _pairs gave no ends (the old columns past the ends)
func _uturn_at(ln: Dictionary, li: int) -> Array:
	if shuttle_ends.has(li): return shuttle_ends[li]
	var sg := signf(float(ln.b) - float(ln.a))
	return [float(ln.b) + sg * UTURN_PAST, float(ln.a) - sg * UTURN_PAST]
func _loop_corners(ln: Dictionary, y1: float, y2: float, li: int) -> Array:
	var ue := _uturn_at(ln, li)
	var eb: float = ue[0]; var ea: float = ue[1]
	var mid := 0.5 * (eb + ea)
	return [_on(ln, mid, 0.0, y1), _on(ln, eb, 0.0, y1), _on(ln, eb, 0.0, y2), _on(ln, ea, 0.0, y2), _on(ln, ea, 0.0, y1), _on(ln, mid, 0.0, y1)]

## each SHUTTLES loop's duration at rate 1 (the shapes _shuttles builds, untimed by obstacles)
func _shuttle_durs() -> Array:
	var out := []
	var seen := {}
	for sd in SHUTTLES:
		var li: int = sd[0]
		if li >= lanes.size(): continue
		var ln: Dictionary = lanes[li]
		var sg := signf(float(ln.b) - float(ln.a))
		var tier: int = int(sd[2]) if sd.size() > 2 else 0          # (DK-66: the loop at ITS tier's levels + speed, as _shuttles times it)
		var tl: PackedFloat32Array = tier_levels[tier] if tier < tier_levels.size() else levels
		var y1: float = tl[_dir_of(ln, sg)]; var y2: float = tl[_dir_of(ln, -sg)]
		if not shuttle_ends.has(li): continue
		var key := "%s|%s|%s|%d|%s" % [ln.axis, ln.a, ln.b, tier, shuttle_ends[li]]
		if seen.has(key): continue
		seen[key] = true
		var lp := _smooth(_loop_corners(ln, y1, y2, li))
		out.append(float(_timed(lp, true, _tier_caps(lp, tier)).dur))
	return out

## seconds a leg spends in a pad's column (inside the pad radius + CAR_R, under top + HOP + CAR_R): out = after lift-off
## from its pad, else before landing on its next one
func column_s(li: int, out: bool) -> float:
	var lg: Dictionary = legs[li]; var pts: PackedVector3Array = lg.pts; var tt: PackedFloat32Array = lg.tt
	var pd: Dictionary = pads[lg.from if out else lg.to]
	var s := 0.0
	for i in range(1, pts.size()):
		var p := pts[i]
		if Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r + CAR_R and p.y < pd.top.y + HOP + CAR_R: s += tt[i] - tt[i - 1]
	return s

## where in the lap → [leg i, s since its dwell began]
func _lap_at(u: float) -> Array:
	var lo := 0; var hi := legs.size()
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if starts[m] <= u: lo = m
		else: hi = m
	return [lo, u - starts[lo]]

# ---------------------------------------------------------------- poses
## car k's pose at clock t (City-local): parked on pad legs[i].from for DWELL s (turning to the next heading), then leg i
func pose(k: int, t: float) -> Transform3D:
	if legs.is_empty() or k >= cars.size(): return Transform3D()
	if cars[k].has("loop"):                                # (skyway-1105) a through car: its shuttle, m laps per tour lap
		var sh: Dictionary = shuttles[cars[k].loop]
		return _path_pose(sh, fposmod(t * float(sh.rate) + float(cars[k].ph), float(sh.dur)))
	var at: Array = _lap_at(fposmod(t + float(cars[k].off), lap)); var i: int = at[0]; var s: float = at[1]
	var lg: Dictionary = legs[i]
	if s < DWELL:
		var y_in: float = legs[(i - 1 + legs.size()) % legs.size()].yaw_end
		return Transform3D(Basis(Vector3.UP, lerp_angle(y_in, lg.yaw, smoothstep(0.25, 0.75, s / DWELL))), pads[lg.from].top + space_off(k, int(lg.from)))
	var xf := leg_pose(i, s - DWELL)
	# (DK-68) SETTLE into / out of its own parking space: the leg flies to the stop's first space; this car's space slides in
	# over the last SETTLE s of the descent (and out over the first SETTLE s of the climb) — a smooth sideways glide
	var u: float = s - DWELL; var rem: float = float(lg.dur) - u
	if u < SETTLE: xf.origin += space_off(k, int(lg.from)) * (1.0 - smoothstep(0.0, SETTLE, u))
	if rem < SETTLE: xf.origin += space_off(k, int(lg.to)) * (1.0 - smoothstep(0.0, SETTLE, rem))
	return xf

## the pose s seconds after lift-off on leg i
func leg_pose(i: int, s: float) -> Transform3D:
	return _path_pose(legs[i], s)

## the pose s seconds along a timed path (a leg: held at its end; a loop: s already wrapped)
static func _path_pose(lg: Dictionary, s: float) -> Transform3D:
	var tt: PackedFloat32Array = lg.tt; var pts: PackedVector3Array = lg.pts
	var n := pts.size()
	var yaws: PackedFloat32Array = lg.yaws
	if s >= tt[n - 1]: return Transform3D(Basis(Vector3.UP, yaws[n - 1]), pts[n - 1])
	var lo := 0; var hi := n - 1
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if tt[m] <= s: lo = m
		else: hi = m
	var f := clampf((s - tt[lo]) / maxf(tt[lo + 1] - tt[lo], 1e-4), 0.0, 1.0)
	var pitch: PackedFloat32Array = lg.pitch
	return Transform3D(Basis(Vector3.UP, lerp_angle(yaws[lo], yaws[lo + 1], f)) * Basis(Vector3.RIGHT, lerpf(pitch[lo], pitch[lo + 1], f)), pts[lo].lerp(pts[lo + 1], f))

## (powers.gd) car k's world transform at clock t (default now) — what the server checks a web stick against, what peers draw to
func car_world(k: int, t := INF) -> Transform3D:
	return global_transform * pose(k, Kit.now() if t == INF else t) * offset(k)

## (vehicles-1105) car k's load response now (car-local): sag/bob/hover-hold up, pitch about its width, roll about its length
func offset(k: int) -> Transform3D:
	if off_now.size() < (k + 1) * 3: return Transform3D()
	return Transform3D(Basis(Vector3.RIGHT, off_now[k * 3 + 1]) * Basis(Vector3.BACK, off_now[k * 3 + 2]), Vector3(0, off_now[k * 3], 0))

## which pad car k is parked on at clock t (−1 = in the air) — tests, stills
func parked_on(k: int, t: float) -> int:
	if cars[k].has("loop"): return -1
	var at: Array = _lap_at(fposmod(t + float(cars[k].off), lap))
	return int(legs[at[0]].from) if float(at[1]) < DWELL else -1

## seconds into car k's lap at clock t → [leg, s since its dwell began] — tests, stills
func phase_of(k: int, t: float) -> Array:
	if cars[k].has("loop"): return [0, -1e9]                 # (skyway-1105) a through car is never on a pad leg
	return _lap_at(fposmod(t + float(cars[k].off), lap))

# ---------------------------------------------------------------- the cars (bodies everywhere, visuals on clients)
func _build_cars() -> void:
	var headless := DisplayServer.get_name() == "headless"
	for k in cars.size():
		var m: String = cars[k].model; var dim: Array = MODELS[m]
		var w: float = dim[0]; var L: float = dim[1]; var h: float = dim[2]
		var b := AnimatableBody3D.new(); b.name = "FlyCar%d_%s" % [k, m]; b.sync_to_physics = true
		b.collision_layer = Layers.SKY_CAR | Layers.BODY_BLOCK; b.collision_mask = 0   # webs + props hit it; (vehicles-1105) people stand on it
		b.set_meta("surface", "metal"); b.set_meta("city", true); b.set_meta("mover", true); b.set_meta("flycar", k)
		add_child(b)
		Kit.body_box(b, Vector3(0, h * 0.32, 0), Vector3(w * 0.8, h * 0.5, L * 0.92))           # the hull
		Kit.body_box(b, Vector3(0, h * 0.72, L * 0.04), Vector3(minf(w * 0.6, 1.6), h * 0.5, L * 0.5))   # the cabin
		cars[k].body = b
		b.set_meta("mass", float(MASS.get(m, 1800.0)))
		load_st.append({"dy": 0.0, "vy": 0.0, "pitch": 0.0, "vp": 0.0, "roll": 0.0, "vr": 0.0, "hold": 0.0, "hv": 0.0, "kg": 0.0, "riders": {}, "rv": {}, "feet": {}})
		if headless: continue
		for p in ["res://props/flycars/%s.glb" % m, "res://props/flycars/%s_far.glb" % m]:
			if ResourceLoader.exists(p) and not _loading.has(p):
				_loading[p] = false                          # queued: _process requests them ONE at a time
	off_tgt.resize(cars.size() * 3); off_now.resize(cars.size() * 3)
	_far_mat = Kit.mat("car") if not headless else null
	set_process(not _loading.is_empty())
	_place(true)

## the models load on a worker thread (14 GLBs: no hitch at the city build — the bodies, which webs need, exist at once);
## each car gets its looks when its two files are in. ONE load in flight at a time, started only while LoadGate is open
## (client-watchdog-1102: 14 at once during the first frame's pipeline compiles — the 11-02 boot deadlock, load_gate.gd)
var _loading := {}                  ## res path → true while loading, false while queued
var _far_mat: Material
func _process(_d: float) -> void:
	for p in _loading.keys():
		if not _loading[p]: continue
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS: _far_update(); return
		_loading.erase(p)
		if st != ResourceLoader.THREAD_LOAD_LOADED: continue
		var ps := ResourceLoader.load_threaded_get(p) as PackedScene
		if ps == null: continue
		var far: bool = str(p).ends_with("_far.glb")
		for c in cars:
			if str(p).get_file().get_basename() != (c.model + ("_far" if far else "")): continue
			_dress(c.body, ps, far, c.model)
	if not _loading.is_empty() and LoadGate.open():          # (hitch-1111: ask only with a queue — asking = "loads pending" for the cover)
		for p in _loading.keys():
			if not _loading[p]: LoadGate.request(p, "", false, "flying cars"); _loading[p] = true; break
	_far_update()
	if _loading.is_empty() and _far_mm.is_empty(): set_process(false)

## a car's looks: NEAR the real PBR model (≤ NEAR_END m), FAR the vertex-colour copy (to VIS m); no shadows
func _dress(b: Node3D, ps: PackedScene, far: bool, model := "") -> void:
	if not far:
		var inst: Node3D = ps.instantiate()
		inst.name = "Near"; b.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var g := mi as MeshInstance3D
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.visibility_range_end = NEAR_END; g.visibility_range_end_margin = 4.0; g.visible = not FAR_ONLY
			Solid.decor(g)
		if FX.LAMPS.has(model) and b.has_meta("flycar"):             # (flycarsfx-1110) head/tail lamps, lightbar, siren
			var fx := FX.new(); b.add_child(fx); fx.setup(model, int(b.get_meta("flycar")), self)
		return
	var fs: Node = ps.instantiate()
	var fm: Mesh = null
	for mi in fs.find_children("*", "MeshInstance3D", true, false): fm = (mi as MeshInstance3D).mesh; break
	fs.free()
	if fm == null: return
	if FAR_BATCH and OS.get_environment("IRIS_FLYCAR_FAR_MM") != "0":
		_far_add(b, fm, model); return
	var f := MeshInstance3D.new(); f.mesh = fm; f.material_override = _far_mat; f.name = "Far"
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.visibility_range_begin = NEAR_END if not FAR_ONLY else 0.0; f.visibility_range_begin_margin = 4.0
	f.visibility_range_end = VIS; f.visibility_range_end_margin = 10.0
	b.add_child(f); Solid.decor(f)

## (lumenfx-1106 → integ3-1106) FAR copies BATCHED into ONE MultiMesh for the whole fleet: with ~20 cars a MeshInstance per
## car cost ~2 draws a visible far car (depth pre-pass + colour; xr/renderbudget lumen_avenue +27 over the 11-car city), and a
## MultiMesh per model still cost 2 per model in view (5–7 of 7 at the avenue — measured: no gain there). Now the 7 far models
## are merged into ONE mesh, every vertex tagged with its model's index (UV2.x); each instance carries the model it shows
## (INSTANCE_CUSTOM.r) and the shader collapses the other models' vertices to a point (degenerate triangles: never rasterised).
## Each frame the instances = the cars in the far band (NEAR_END … VIS m from the camera — the band the per-car visibility range
## drew) ⇒ 2 draws for every far car in view. The far models are tiny (vertex-colour copies), so 7 models' vertices per
## instance is nothing. IRIS_FLYCAR_FAR_MM=0: the per-car MeshInstances again (A/B).
const FAR_BATCH := true
## (look-checks only) IRIS_FLYCAR_FAR_ONLY=1: the FAR copy at every distance, no near model — to photograph it up close (A/B)
var FAR_ONLY := OS.get_environment("IRIS_FLYCAR_FAR_ONLY") == "1"
var _far_meshes := {}               ## model index (ROSTER) → its far Mesh (as loaded)
var _far_bodies: Array = []         ## [[body, model index]]
var _far_mm := {}                   ## {mmi, mm, n} once the first far model is in (a dict: the old per-model API's shape for far_counts)
const _FAR_SHADER := """shader_type spatial;
render_mode cull_back;
uniform float roughness = 0.35;
uniform float metallic = 0.25;
void vertex() {
	if (abs(UV2.x - INSTANCE_CUSTOM.r) > 0.5) { VERTEX = vec3(0.0); }
}
void fragment() { ALBEDO = COLOR.rgb; ROUGHNESS = roughness; METALLIC = metallic; }
"""
func _far_add(b: Node3D, fm: Mesh, model: String) -> void:
	var mi := ROSTER.find(model)
	if mi < 0: mi = ROSTER.size() + _far_meshes.size()
	if not _far_meshes.has(mi):
		_far_meshes[mi] = fm
		_far_rebuild()
	_far_bodies.append([b, mi])
	(_far_mm.mm as MultiMesh).instance_count = _far_bodies.size()
	set_process(true)

## the shared mesh = every far model loaded so far, each vertex's UV2.x = its model index (rebuilt as each model arrives; ≤ 7×)
func _far_rebuild() -> void:
	var V := PackedVector3Array(); var N := PackedVector3Array(); var C := PackedColorArray(); var U2 := PackedVector2Array()
	var I := PackedInt32Array()
	for mi in _far_meshes:
		var m: Mesh = _far_meshes[mi]
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			if m.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var base := V.size()
			V.append_array(v)
			var n = arr[Mesh.ARRAY_NORMAL]
			if n is PackedVector3Array and n.size() == v.size(): N.append_array(n)
			else:
				for k in v.size(): N.append(Vector3.UP)
			var c = arr[Mesh.ARRAY_COLOR]
			if c is PackedColorArray and c.size() == v.size(): C.append_array(c)
			else:
				for k in v.size(): C.append(Color.WHITE)
			for k in v.size(): U2.append(Vector2(float(mi), 0.0))
			var ix = arr[Mesh.ARRAY_INDEX]
			if ix is PackedInt32Array and ix.size() > 0:
				for k in ix: I.append(base + k)
			else:
				for k in v.size(): I.append(base + k)
	var am := ArrayMesh.new(); var arrs := []; arrs.resize(Mesh.ARRAY_MAX)
	arrs[Mesh.ARRAY_VERTEX] = V; arrs[Mesh.ARRAY_NORMAL] = N; arrs[Mesh.ARRAY_COLOR] = C; arrs[Mesh.ARRAY_TEX_UV2] = U2; arrs[Mesh.ARRAY_INDEX] = I
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	if _far_mm.is_empty():
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.name = "FarCars"
		var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = _FAR_SHADER; sm.shader = sh
		mmi.material_override = sm; mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mmi.visible = false
		add_child(mmi); Solid.decor(mmi)
		_far_mm = {"mmi": mmi, "mm": mm, "n": 0}
	var keep := (_far_mm.mm as MultiMesh).instance_count
	(_far_mm.mm as MultiMesh).instance_count = 0       # (a MultiMesh's mesh can't change under live instances' buffer cleanly)
	(_far_mm.mm as MultiMesh).mesh = am
	(_far_mm.mm as MultiMesh).instance_count = keep

## each frame (clients): the instances = the cars now NEAR_END–VIS m from the camera, in the cars' frame (mine)
func _far_update() -> void:
	if _far_mm.is_empty(): return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null: return
	var eye := to_local(cam.global_position)
	var mm: MultiMesh = _far_mm.mm; var n := 0; var box := AABB()
	var per := []; per.resize(_far_meshes.size() + ROSTER.size()); per.fill(0)
	for e in _far_bodies:
		var xf: Transform3D = (e[0] as Node3D).transform
		var d := xf.origin.distance_to(eye)
		if (d < NEAR_END and not FAR_ONLY) or d > VIS: continue
		mm.set_instance_transform(n, xf); mm.set_instance_custom_data(n, Color(float(e[1]), 0, 0, 0))
		box = AABB(xf.origin, Vector3.ZERO) if n == 0 else box.expand(xf.origin)
		per[int(e[1])] += 1
		n += 1
	mm.visible_instance_count = n
	(_far_mm.mmi as MultiMeshInstance3D).visible = n > 0
	if n > 0: (_far_mm.mmi as MultiMeshInstance3D).custom_aabb = box.grow(6.0)
	_far_mm["n"] = n; _far_per = per.slice(0, ROSTER.size())
	var now := Time.get_ticks_msec()
	if now - _far_log >= 60000 or (dressed() and not _far_logged):   # (a line a minute in the client log: proof they're drawn)
		_far_logged = _far_logged or dressed(); _far_log = now
		print("[sky] far cars drawn (ONE MultiMesh, %d models in its mesh) per model: %s (of %d cars)" % [_far_meshes.size(), _far_per, cars.size()])
var _far_log := -60000
var _far_logged := false
var _far_per: Array = []

## (tests) far instances drawn now, per model (ROSTER order)
func far_counts() -> Array:
	return _far_per

## (stills / tests) every car's looks are in
func dressed() -> bool: return _loading.is_empty()

func _physics_process(d: float) -> void:
	_tick += 1
	_clock(d)
	_load_step(d)
	if not Kit.frozen or hold_t >= 0.0: _place(false)

## every car to its pose now — EVERY tick on a client (7 two-box bodies: next to nothing; 11-01 a car stepped every 6th/30th
## tick by camera distance — Kit.mover_every — jerked a rider's anchor 1 m at a time and snapped the strand); the headless
## server's copies (nobody rides them; webs on cars are checked against the clock pose) only every few ticks
var _headless := DisplayServer.get_name() == "headless"
## (vehicles-1105) a CLIENT's car clock: the wall clock (every peer agrees), but stepped by the physics tick and eased onto the
## wall clock (time constant ~0.5 s). Placed straight from the wall clock, a car moved in uneven jerks whenever physics
## steps bunched up (a loaded frame runs 2–4 steps at one instant): 0 m one tick, 0.6 m the next — a rider standing on it
## was carried a tick late by a jerk, lifted off the roof and flung (vehride, 3 clients + a server on one box). The
## server keeps the wall clock as is (nobody stands on its copies; webs are checked against it with a tolerance).
## (vehfix-1105) It's the clock's RATE that follows the wall clock, smoothly and capped — not its position. Easing the
## position (+= the error × 2·dt) let a loaded client — the sim running at 75–85 % of wall time, 9–12 physics steps a
## frame — step a car up to 2.5× dt in one tick and 0.9× the next: the car surged to 2.5× its speed in the rider's
## time and whipped a webbed rider round the hull until the strand snapped (CB14 under load, main AND branch; on main the
## cars took the raw wall clock: worse). Now: rate → 1 + error/CLK_TAU, low-passed over CLK_LP, within CLK_RATE —
## a damped loop (ζ ≈ 0.87) that rides out the per-frame bunching and keeps a slow client ≤ ~0.4 s behind.
const CLK_TAU := 1.5                ## s — the error that asks for +100 % rate
const CLK_LP := 0.5                 ## s — the rate's low-pass
const CLK_RATE := Vector2(0.75, 1.35)   ## the rate's bounds (car-clock s per physics s)
## It SNAPS to the wall clock only when that JUMPS (> 2 s in one tick: a test's t_add, a long hitch, a clock change) or the
## drift passes 10 s — a slow client drifting 2 s behind was snapped by the old 2 s rule: a 2 s teleport of every car
## (a webbed rider's strand snapped at once).
var _ct := -1.0
var _crate := 1.0
var _wall := -1.0
func _clock(dt: float) -> void:
	var now := Kit.now()
	var jumped := _wall >= 0.0 and absf(now - _wall - dt) > 2.0
	_wall = now
	if (Net.online() and Net.is_server) or _ct < 0.0 or jumped or absf(now - _ct) > 10.0: _ct = now; _crate = 1.0; return
	_crate = clampf(lerpf(_crate, 1.0 + (now - _ct) / CLK_TAU, minf(1.0, dt / CLK_LP)), CLK_RATE.x, CLK_RATE.y)
	_ct += dt * _crate
func clock_now() -> float:
	return _ct if _ct >= 0.0 else Kit.now()

func _place(all: bool) -> void:
	var t := clock_now() if hold_t < 0.0 else hold_t
	carry_t = placed_t                                     # (skyfix-1105) my body is carried to the LAST command (_carry)
	placed_t = t
	_carry(_riding())                                      # my desktop body rides the move the car's BODY made last step
	for k in cars.size():
		var b: AnimatableBody3D = cars[k].body
		if not all and hold_t < 0.0 and _headless and _tick % Kit.mover_every(b) != 0 and absf(off_now[k * 3]) < 0.001: continue
		if not (Net.online() and Net.is_server): b.set_meta("prev_cmd", _cmd(b))
		Kit.kin_move(b, pose(k, t) * offset(k))

## (vehicles-1105) RIDING, desktop body: the car is moved by the clock, so its physics velocity is whatever the last tick's
## wall-clock step was — Godot's moving-platform carry (velocity × the step) spiked to 1.5× the car's and a rider drifted
## off its roof under load (vehride, first runs: 2.1 m). So the engine's platform logic is off for cars and I carry my
## own body EXACTLY with the car's transform change each tick (yaw too), and leaving it (jump, step off) hands me its
## velocity once. (VR: XR Tools' patched ground tracking already carries by the ground point's real displacement.)
var _ride_v := Vector3.ZERO            ## the car's velocity under me last tick (handed over when I leave it)
var _rode := false
var riding_k := -1                     ## (tests) the car my body is carried by (−1 = none)
var _off_ticks := 0
func _riding() -> Array:
	var me = Net.world.player if Net.world else null
	if (Net.online() and Net.is_server) or me == null or not is_instance_valid(me): return []
	var cb: CharacterBody3D = me if me is CharacterBody3D else (me.get("body") if me.get("body") is CharacterBody3D else null)
	if cb == null: return []
	if cb == me: cb.platform_floor_layers &= ~(Layers.SKY_CAR | Layers.BODY_BLOCK)
	# what's under my feet: a short ray down onto the cars' layer (an idle body's slide-collision list can be empty);
	# riding, it reaches further and I leave only after 3 ticks off it (a jump, stepping off — not one late tick)
	if cb.velocity.y < 2.0 and is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(cb.global_position + Vector3(0, 0.25, 0), cb.global_position + Vector3(0, -0.45 if _rode else -0.2, 0), Layers.SKY_CAR)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		var o = hit.get("collider")
		if o is Node and (o as Node).has_meta("flycar") and (o as Node).get_parent() == self and (hit.normal as Vector3).dot(Vector3.UP) > 0.5:
			_off_ticks = 0
			return [int((o as Node).get_meta("flycar")), cb]
	if _rode and riding_k >= 0:
		_off_ticks += 1
		if _off_ticks < 3: return [riding_k, cb]
	return [] if not _rode else [-1, cb]

## the car's COMMANDED world transform (Kit.kin_move): with sync_to_physics, global_transform read right after a move is
## still the last physics state (a delta from it was identity — the car turned under its rider). The body reaches a
## command DURING the next physics step, so when my body moves this tick the car's body stands at last tick's command:
## carrying me by (last command × the one before)⁻¹ keeps me exactly on it (carrying by this tick's put me one step
## ahead — a drop of v·dt onto a pitched roof each tick, and I slid downhill 1.5 m over a leg)
func _cmd(b: Node3D) -> Transform3D:
	return b.get_meta("cmd_xf") if b.has_meta("cmd_xf") else b.global_transform

var _ride_tell := 0.0
func _carry(ride: Array) -> void:
	# tell everyone which car I stand on (Net.send_ride: they play my poses back on it) — on change, and every 2 s
	_ride_tell -= get_physics_process_delta_time()
	var on_k: int = int(ride[0]) if not ride.is_empty() else -1
	if on_k != riding_k or (on_k >= 0 and _ride_tell <= 0.0):
		_ride_tell = 2.0; Net.send_ride(on_k)
	if ride.is_empty(): riding_k = -1; return
	var cb := ride[1] as CharacterBody3D
	if cb != Net.world.player:                          # VR: XR Tools' ground tracking carries the body (rig_xr) — just report
		riding_k = on_k; return
	if int(ride[0]) < 0:                                   # I just left the car: its velocity goes with me
		cb.velocity += _ride_v.limit_length(SPEED * 1.3); _rode = false; _ride_v = Vector3.ZERO; riding_k = -1; _off_ticks = 0; return
	var b: Node3D = cars[ride[0]].body
	if not b.has_meta("prev_cmd"): return
	var d: Transform3D = _cmd(b) * (b.get_meta("prev_cmd") as Transform3D).affine_inverse()
	var at: Vector3 = cb.global_position
	cb.global_position = d * at   # tp-guard: ride (a flying car carries its rider)
	var dyaw: float = atan2(d.basis.z.x, d.basis.z.z)
	if absf(dyaw) > 1e-6 and "_yaw" in cb: cb._yaw += dyaw; cb._apply_look()
	# the car's velocity at my feet, from its PLAN (0.1 s) — handed over when I leave it (one tick's step can be anything)
	var t1 := clock_now()
	var k1: int = ride[0]
	var p1: Vector3 = global_transform * pose(k1, t1) * offset(k1) * ((global_transform * pose(k1, t1) * offset(k1)).affine_inverse() * cb.global_position)
	var p0: Vector3 = global_transform * pose(k1, t1 - 0.1) * offset(k1) * ((global_transform * pose(k1, t1) * offset(k1)).affine_inverse() * cb.global_position)
	_ride_v = (p1 - p0) / 0.1
	_rode = true; riding_k = int(ride[0])

## for tests: pads, legs, cars, planning conflicts
func describe() -> Dictionary:
	var ls := []
	for lg in legs: ls.append({"from": lg.from, "to": lg.to, "len_m": snappedf(lg.len, 0.1), "fly_s": snappedf(lg.dur, 0.1), "cruise_y": lg.cruise_y,
		"lane": lanes[lg.lane].name + " " + DIR_NAMES[lg.dir] if int(lg.get("lane", -1)) >= 0 else "local",
		"streets": " → ".join(PackedStringArray(Array(lg.get("streets", [])).map(func(x): return str(x)))) + ((" + shaft " + str(lg.shaft)) if str(lg.get("shaft", "")) != "" else ""), "cruise_s": snappedf(float(lg.get("t_out", 0.0)) - float(lg.get("t_in", 0.0)), 0.1)})
	var ps := []
	for p in pads: ps.append({"top": (p.top as Vector3).round(), "r": p.r, "shape": p.tower.get("shape", "box")})
	var ms := []
	for c in cars: ms.append(c.model)
	return {"tower_pads": tower_pads.map(func(p): return {"top": (p.top as Vector3).round(), "r": p.r, "in_tour": p.in_tour}), "legs": ls, "levels": levels, "lanes": lanes.map(func(l): return [l.name, l.axis, l.at]), "levels_code": levels_code, "closed": streets.filter(func(st): return st.closed.has(true)).map(func(st): return [st.name, st.closed]), "turn_cols": turn_cols, "pads": ps, "cars": cars.size(), "models": ms, "max_cars": MAX_CARS, "lap_s": snappedf(lap, 0.1), "conflicts": conflicts, "shuttles": info_shuttles, "plan_ms": plan_ms}

# ---------------------------------------------------------------- (vehicles-1105) the load response + hover-correct
func _authority() -> bool:
	return not Net.online() or Net.is_server

## who could stand on / be under a car: [key, feet (world), kg, is_mine] — every remote player (feet under their head, as
## remote_avatar's capsule), and offline / on a client my own player too
func _people() -> Array:
	var out := []
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if not is_instance_valid(ra) or ra.get("iris") != null: continue
		var hd = ra.get("_head")
		if not (hd is Node3D): continue
		var hp: Vector3 = (hd as Node3D).global_position
		out.append([str(id), Vector3(hp.x, hp.y - 1.7, hp.z), Strength.avatar_kg(ra), false, Net.powers.cars_webbed(id) if Net.powers else []])
	var me = Net.world.player if Net.world else null
	if me and is_instance_valid(me) and not (Net.online() and Net.is_server):
		out.append(["me", (me as Node3D).global_position, Strength.body_kg(me), true, Net.powers.cars_webbed("me") if Net.powers else []])
	return out

func _load_step(dt: float) -> void:
	if cars.is_empty() or legs.is_empty() or load_st.size() != cars.size() or off_now.size() != cars.size() * 3: return
	var t := clock_now() if hold_t < 0.0 else hold_t
	var auth := _authority()
	var ppl := _people()
	var gx := global_transform
	for k in cars.size():
		var m: String = cars[k].model; var dim: Array = MODELS[m]
		var w: float = dim[0]; var L: float = dim[1]; var h: float = dim[2]
		var plan: Transform3D = gx * pose(k, t)
		var st: Dictionary = load_st[k]
		var near := false                                  # nobody within 30 m and settled: exactly on its clock path
		for pp in ppl:
			if (pp[1] as Vector3).distance_to(plan.origin) < 30.0: near = true; break
		if not near and absf(st.dy) < 0.001 and absf(st.vy) < 0.001 and absf(st.hold) < 0.001 and absf(st.hv) < 0.001 and absf(st.pitch) < 0.0005 and absf(st.roll) < 0.0005:
			if auth:
				st.dy = 0.0; st.vy = 0.0; st.hold = 0.0; st.hv = 0.0; st.pitch = 0.0; st.roll = 0.0; st.vp = 0.0; st.vr = 0.0; st.kg = 0.0; st.riders = {}
				off_tgt[k * 3] = 0.0; off_tgt[k * 3 + 1] = 0.0; off_tgt[k * 3 + 2] = 0.0
			_off_ease(k, dt, auth); continue
		var cur: Transform3D = plan * offset(k)
		var vy_plan: float = (plan.origin.y - (gx * pose(k, t - 0.1)).origin.y) / 0.1
		var need := 0.0                                    # hover-correct: how far up the hull must be to clear every head under it
		var kg := 0.0; var mx := 0.0; var mz := 0.0; var riders := {}
		for pp in ppl:
			if not auth and not bool(pp[3]): continue       # a client corrects only for its own player (the server does the rest)
			var key: String = pp[0]
			var feet: Vector3 = pp[1]
			var lc: Vector3 = cur.affine_inverse() * feet
			# STICKY: someone already riding stays a rider while over its footprint, down to how far the car moves in ~0.4 s —
			# the server sees them 0.1–0.3 s late, and at lift-off (up to VERT_MAX m/s) that lag put a rider's feet "under" the
			# car: it kicked itself 2.4 m up under them and slid one off (vehride, first run)
			var was: bool = auth and st.riders.has(key)
			var lo_y: float = h * 0.45 - ((absf(vy_plan) * 0.4 + 0.3) if was else 0.0)
			if absf(lc.x) < w * 0.5 + (0.5 if was else 0.2) and absf(lc.z) < L * 0.5 + (0.5 if was else 0.2) and lc.y > lo_y and lc.y < h + (1.0 if was else 0.45):
				if auth:                                    # standing on it (the hull's top .. the cabin roof)
					riders[key] = true; kg += float(pp[2]); mx += float(pp[2]) * lc.x; mz += float(pp[2]) * lc.z
					if not st.riders.has(key) and st.rv.has(key):   # just landed on it: their downward speed → the car's (momentum)
						st.vy += clampf(float(pp[2]) * minf(0.0, float(st.rv[key])) / float(MASS.get(m, 1800.0)), -1.5, 0.0)
				continue
			if (pp[4] as Array).has(k) and not _grounded(feet): continue   # (vehfix-1105) HANGING on this car by a web: it carries them, never runs from them
			for la in LOOK_S:                               # under it (now or on its plan within LOOK_S): CLEAR over their head
				var pl_t: Transform3D = gx * pose(k, t + float(la))
				var lp: Vector3 = pl_t.affine_inverse() * feet
				if absf(lp.x) < w * 0.5 + 0.4 and absf(lp.z) < L * 0.5 + 0.4 and lp.y < h * 0.45 and lp.y > -HEAD - CLEAR - 4.0:
					need = maxf(need, lp.y + HEAD + CLEAR)   # the hull's underside is its origin (car-local y 0)
		if auth:
			for pp in ppl:                                  # everyone's vertical speed (the landing kick next step)
				var key2: String = pp[0]; var fy: float = (pp[1] as Vector3).y
				if st.feet.has(key2): st.rv[key2] = (fy - float(st.feet[key2])) / maxf(dt, 1e-3)
				st.feet[key2] = fy
			st.riders = riders; st.kg = kg
			var M: float = float(MASS.get(m, 1800.0))
			var om: float = sqrt(Strength.G / SAG_PER_KG / M); var c: float = 2.0 * ZETA * om
			st.vy += (om * om * (-kg * SAG_PER_KG - st.dy) - c * st.vy) * dt
			st.dy = clampf(st.dy + st.vy * dt, -DY_MAX, DY_MAX)
			# tilt: weight off-centre sags that end more — an end's extra sag over its half-length (same spring)
			var p_eq: float = clampf(-(mz * SAG_PER_KG) / maxf(L * 0.25, 0.5), -TILT_MAX, TILT_MAX)
			var r_eq: float = clampf((mx * SAG_PER_KG) / maxf(w * 0.25, 0.4), -TILT_MAX, TILT_MAX)
			st.vp += (om * om * (p_eq - st.pitch) - c * st.vp) * dt; st.pitch += st.vp * dt
			st.vr += (om * om * (r_eq - st.roll) - c * st.vr) * dt; st.roll += st.vr * dt
			# the hold eases toward `need` (rate ≤ HOLD_UP up / HOLD_DOWN down, accel ≤ HOLD_ACC); LOOK_S ahead gives it the time.
			# Behind by > 0.3 m (someone stepped under it): straight up at HOLD_UP — clearance first
			var want_v: float = clampf((need - st.hold) * 4.0, -HOLD_DOWN, HOLD_UP)
			st.hv = move_toward(float(st.hv), want_v, HOLD_ACC * dt)
			if need - st.hold > 0.3: st.hv = maxf(st.hv, minf(HOLD_UP, (need - st.hold) * 4.0))
			st.hold = maxf(0.0, st.hold + st.hv * dt)
			if st.hold == 0.0 and st.hv < 0.0: st.hv = 0.0
			off_tgt[k * 3] = st.dy + st.hold; off_tgt[k * 3 + 1] = st.pitch; off_tgt[k * 3 + 2] = st.roll
		_off_ease(k, dt, auth, need)
	if auth and Net.online() and Net.is_server: _send(dt)

## (vehfix-1105) is there ground (the WORLD: a pad, a roof, the street) right under these feet? Someone webbed to a car
## and HANGING under it must not be "cleared" — the car would climb away from them and drag them up after it (the CB14
## runaway: the hold climbed 3–5 m, the strand snapped). Someone webbed to it but STANDING (on the pad it's landing on)
## is still a head it must not come down on (the CB14e leg pad 1 → 2: the hull settled onto a rider at the pad's edge
## and shoved him 0.63 m in one tick).
func _grounded(feet: Vector3) -> bool:
	if not is_inside_tree(): return false
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.3, 0), feet + Vector3(0, -0.4, 0), Layers.WORLD)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## off_now ← off_tgt: the server / offline applies its own state as is; a client eases toward the server's ~10 Hz samples,
## and its own player's hover-correct (need) wins at once
func _off_ease(k: int, dt: float, auth: bool, need := 0.0) -> void:
	for j in 3:
		if auth: off_now[k * 3 + j] = off_tgt[k * 3 + j]
		else: off_now[k * 3 + j] = lerpf(off_now[k * 3 + j], off_tgt[k * 3 + j], 1.0 - exp(-12.0 * dt))
	if not auth and need > 0.0 and need > off_now[k * 3]: off_now[k * 3] = minf(need, off_now[k * 3] + HOLD_UP * dt)

func _send(dt: float) -> void:
	_send_t -= dt
	if _send_t > 0.0: return
	_send_t = 1.0 / SEND_HZ
	var zero := true
	for v in off_tgt:
		if absf(v) > 0.0005: zero = false; break
	if zero and _sent_zero: return
	_sent_zero = zero
	Net.skycars_down.rpc(off_tgt)

## (clients) the server's offsets
func offsets_in(o: PackedFloat32Array) -> void:
	if o.size() == off_tgt.size(): off_tgt = o

## (tests) car k's load as this peer has it: kg + riders (server / offline), the applied offset
func load_of(k: int) -> Dictionary:
	if k >= load_st.size(): return {}
	var st: Dictionary = load_st[k]
	return {"kg": st.kg, "riders": st.riders.size(), "dy": st.dy, "hold": st.hold, "off": off_now[k * 3], "pitch": off_now[k * 3 + 1], "roll": off_now[k * 3 + 2]}
