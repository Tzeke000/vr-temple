extends RefCounted
## DESKTOP WATER + ICE (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D). Spec profiles/vr_temple/specs/desktop_8f_2026-11-22.md (IRIS
## repo) §3.2 + §4 (water jets) + §7 chain 4. A desk_bend.gd handler (D1). THE ONE RULE: a new INPUT path — every move is the SAME
## water_casts / ice_casts / ice_streams call the VR rig makes (gen · draw · draw_lq · shoot · dump · scoop · scoop_release ·
## set_my_jets · throw_ice · offer_palm · stream), each tick the same set_my_frame / set_my_hands / set_my_body_v, so the server's
## pool check, pace, shot rate and damage are VR's. The hands really move (desk_hands.gd): a punch carries the fist INTO the pool.
##
## FORMS: 1 = water (default) · 2 = ice · wheel toggles water ↔ ice · 3 = tentacles (VR-only for now — see the D2 report).
## WATER: hold LMB / RMB = gather: crosshair on water ≤ 6 m = DRAW, else MAKE (+1 u every GEN_HOLD_S 0.6 s) · tap (< 0.2 s) = a
##   PUNCH SHOT (the fist punches into the pool at ~3 m/s → a ~12 m/s parcel) · tap BOTH (chord / Mouse5) = the WHOLE PUNCH (dump) ·
##   hold BOTH at water = SUCK till full · F then tap = SCOOP 0.5 u + lob it · hold LMB / RMB then F within 0.3 s = that hand's JET
##   (airborne = water-jet flight: jet_flight.water_step, ceiling 8 / 12 m; Space / Ctrl throttle, WASD tilts)
## ICE (form 2): hold LMB / RMB 1.5 s → release = ICICLE (12 → 24 m/s throw ramp, ice_velocity's 16 m/s floor) · both = ICE BALL
##   (3 s, 18 m/s) · icicle READY + hold F = BLIZZARD from that palm along the crosshair (on the ground = an ice pillar, the
##   server's) · catch / return / parry / control → D3's desk_counter.gd (DeskHands.make_counter)

const W := preload("res://scripts/water_power.gd")
const FirePower := preload("res://scripts/fire_power.gd")
const JetFlight := preload("res://scripts/jet_flight.gd")
const DeskHands := preload("res://scripts/desk_hands.gd")
const Skate := preload("res://scripts/skate.gd")
const SkateRig := preload("res://scripts/skate_rig.gd")
const IceSkateNode := preload("res://scripts/ice_skate.gd")
const InputArbiter := preload("res://scripts/input_arbiter.gd")

const WHIP_S := 0.3                      ## a tentacle whip: the arm sweeps WHIP_DEG across in this long (tip ≫ SLAP_MIN_MPS 6)
const WHIP_DEG := 120.0
const TAP_S := 0.2                       ## [spec] a press shorter than this = a punch shot (longer = gather)
const PUNCH_S := 0.1                     ## the fist's travel into the pool (the server checks the STREAMED hand is there)
const PUNCH_MPS := 3.0                   ## [spec] ~3 m/s punch → × SHOT_GAIN 4 = ~12 m/s parcel
const JET_GRIP_S := 0.3                  ## [spec] hand then F within this = a jet (VR "trigger then grip")
const OFF_GATHER := [Vector3(-0.22, -0.4, -0.45), Vector3(0.22, -0.4, -0.45)]
const OFF_READY := [Vector3(-0.2, -0.32, -0.42), Vector3(0.2, -0.32, -0.42)]
const OFF_PAIR := [Vector3(-0.08, -0.3, -0.45), Vector3(0.08, -0.3, -0.45)]     ## ice ball: palms ≤ ICE_MERGE_M
const OFF_JETFLY := [Vector3(-0.28, -0.6, 0.05), Vector3(0.28, -0.6, 0.05)]

var bend
var rig
var hands: DeskHands
var form := "water"
var mode := ["", ""]                     ## water: "" HOLD GATHER PUNCH SCOOP JET SPENT · ice: FORM READY BLIZ
var t0 := [0.0, 0.0]                     ## press time (water) / charge start / ready time (ice)
var next_t := [0.0, 0.0]                 ## gather: the next make / draw
var prog := [0.0, 0.0]
var both := ""                           ## "" · HOLD2 (water both held) · SUCK · DUMP · PAIR (ice ball forming) · PAIR_READY
var both_t := 0.0
var grip := false
var grip_t := -1.0
var flying := false
var throttles := [FirePower.THROTTLE_INIT, FirePower.THROTTLE_INIT]
var fly_cap := FirePower.FLY_MAX_SPEED
var water_ground := NAN
var water_h := 0.0
var counter                              ## D3's desk_counter.gd (catch / return / parry / control), null = none
var evlog: Array = []
var skating := false                     ## (§4 "ice form: B toggles skating") skate.gd's skater on the shared skate_rig.gd checks
var _sk := {}
var _sk_catch_t := -100.0
var _sk_jump_was := false

func setup(b, r) -> void:
	bend = b; rig = r
	hands = DeskHands.new(r)
	counter = DeskHands.make_counter(b, r, "water")

func wc(): return Net.powers.get("water") if Net.powers else null
func ic(): return Net.powers.get("ice") if Net.powers else null
func ist(): return Net.powers.get("ice_streams") if Net.powers else null
func tc(): return Net.powers.get("tentacles") if Net.powers else null
func _now() -> float: return bend.now() if bend else Time.get_ticks_msec() / 1000.0
func _ev(ev: String, i := -1, x := {}) -> void: evlog.append([_now(), ev, i, x])

func has_both() -> bool: return form != "tent" and mode[0] == "" and mode[1] == "" and both == ""
func accepts(slot: String) -> bool: return not (slot in ["jump", "dash"])

func pool() -> float: return float(wc().my_pool()) if wc() else 0.0
func pool_centre() -> Vector3: return W.pool_centre_view(hands.head().origin, hands.look(), pool())

# ---------------------------------------------------------------- input
func locked(slot: String) -> float:
	var c := float(counter.locked(slot)) if counter != null and counter.has_method("locked") else 0.0
	if c > 0.0: return c
	if slot in ["left", "right"] and mode[DeskHands.idx_of(slot)] == "PUNCH":
		return maxf(PUNCH_S + 0.05 - (_now() - float(t0[DeskHands.idx_of(slot)])), 0.001)
	return 0.0

func press(slot: String, action: String) -> void:
	if slot in ["catch", "return", "parry", "hold_left", "hold_right"]:   # (mmb8f: + E = return)
		if counter != null: counter.press(slot, action)
		return
	match slot:
		"left", "right":
			var i := DeskHands.idx_of(slot)
			if counter != null and counter.press(slot, action): return      # WASH a caught parcel (D3)
			if form == "tent":                                                   # tap = WHIP · hold = the tip GRABS
				if mode[i] == "": mode[i] = "TENT"; t0[i] = _now()
				return
			if form == "ice":
				if mode[i] == "" and not skating: mode[i] = "FORM"; t0[i] = _now(); prog[i] = 0.0; _ev("ice_start", i)   # (VR 7A §5) no ice casts while skating
				return
			if mode[i] != "": return
			# D1's chord engine holds a hand press up to chord_s() waiting for the other button: an F that came INSIDE that wait
			# was pressed AFTER the hand (VR "trigger then grip") = a JET, not a scoop
			if grip and _now() - grip_t <= (bend.chord_s() if bend.has_method("chord_s") else 0.12) + 0.02:
				mode[i] = "HOLD"; t0[i] = _now(); next_t[i] = _now() + W.GEN_HOLD_S; _jet(i, true); return
			if grip and pool() > W.EPS:                                          # F then the hand = SCOOP
				mode[i] = "SCOOP"; var at := pool_centre(); hands.place_world(i, at)
				var w = wc()
				if w: w.scoop(i, at)
				_ev("scoop", i); return
			mode[i] = "HOLD"; t0[i] = _now(); next_t[i] = _now() + W.GEN_HOLD_S
		"both":
			both_t = _now()
			if form == "ice":
				if skating: return
				both = "PAIR"; mode = ["FORM", "FORM"]; prog = [0.0, 0.0]; _ev("ice_merge"); return
			both = "HOLD2"; next_t = [_now() + W.GEN_HOLD_S, _now() + W.GEN_HOLD_S]
		"grip":
			grip = true; grip_t = _now()
			for i in 2:
				if form == "water" and mode[i] in ["HOLD", "GATHER"] and _now() - float(t0[i]) <= JET_GRIP_S: _jet(i, true)
				elif form == "ice" and mode[i] == "READY" and bend.is_down(DeskHands.side_of(i)): mode[i] = "BLIZ"; _ev("blizzard_on", i)
		"form_1": set_form("water")
		"form_2": set_form("ice")
		"form_3": set_form("water" if form == "tent" else "tent")     # 3 = both hands grow tentacles · 3 again = back into the pool
		"power": if form == "ice" or skating: _skate_toggle()

func release(slot: String, action: String, held_s: float) -> void:
	if slot in ["catch", "return", "parry", "hold_left", "hold_right"]:   # (mmb8f: + E = return)
		if counter != null: counter.release(slot, action, held_s)
		return
	match slot:
		"left", "right":
			var i := DeskHands.idx_of(slot)
			if counter != null and counter.release(slot, action, held_s): return
			if form == "tent":
				if mode[i] == "TENT" and held_s < TAP_S: mode[i] = "WHIP"; t0[i] = _now(); tent_tip_v[i] = 0.0; _ev("whip", i)
				elif mode[i] == "TENT": mode[i] = ""; _ev("tent_let_go", i)
				return
			match str(mode[i]):
				"HOLD":
					if held_s < TAP_S and pool() > W.EPS: mode[i] = "PUNCH"; t0[i] = _now(); _ev("punch", i)
					else: _end(i)
				"GATHER": _end(i)
				"SCOOP":
					var w = wc()
					var bv := hands.body_v()
					var v: Vector3 = FirePower.throw_velocity_moving(hands.look() * 4.0 + bv + Vector3.UP * 1.5, bv, 1)   # a lob (≈ 9 m/s)
					if w: w.scoop_release(i, hands.palm(i), v)
					_ev("scoop_throw", i); _end(i)
				"JET": _jet(i, false); _end(i)
				"FORM": _ice_fizzle(i)
				"READY": _icicle(i)
				"BLIZ": _ev("blizzard_end", i); _ice_gone(i)                    # trigger let go while streaming: spent (VR)
				_: _end(i)
		"both":
			match both:
				"HOLD2", "SUCK":
					if both == "HOLD2" and _now() - both_t < TAP_S and pool() > W.EPS: both = "DUMP"; both_t = _now(); _ev("whole_punch")
					else: both = ""; _end(0); _end(1)
				"PAIR": _ev("iceball_fizzle"); both = ""; _ice_gone(0); _ice_gone(1)
				"PAIR_READY": _iceball()
		"grip":
			grip = false
			for i in 2:
				if mode[i] == "JET": _jet(i, false); mode[i] = "SPENT"
				elif mode[i] == "BLIZ": mode[i] = "READY"; _ev("blizzard_off", i)

## wheel: water ↔ ice (spec §3.2 "1 = water form, 2 = ice form, wheel toggles")
func wheel(_dir: int) -> bool:
	set_form("ice" if form == "water" else "water")
	return true

func set_form(f: String) -> void:
	if f == form: return
	for i in 2: if mode[i] in ["FORM", "READY", "BLIZ"]: _ice_gone(i)
	if both in ["PAIR", "PAIR_READY"]: both = ""
	var tc = tc()
	if tc != null and (f == "tent" or form == "tent"):                      # the SAME ask the VR rig makes (free, server-booked)
		for i in 2:
			mode[i] = ""
			if f == "tent" and not (tc.mine(i) or tc.pending(i)): tc.ask(i, true)
			elif f != "tent" and tc.mine(i): tc.ask(i, false)
	form = f; _ev("form", -1, {"form": f})

func stance_off() -> void:
	if counter != null and counter.has_method("stance_off"): counter.stance_off()
	var w = wc()
	if w: w.set_my_jets(null, null)
	var c = ic()
	if c: c.end_mine()
	var s = ist()
	if s: s.stream([])
	var t = tc()
	if t != null:
		for i in 2: if t.mine(i): t.ask(i, false)
	if form == "tent": form = "water"
	mode = ["", ""]; both = ""; grip = false; flying = false
	if skating: skating = false; _sk = {}; _ev("skate_off", -1, {"why": "stance"})
	if hands: hands.clear()

# ---------------------------------------------------------------- moves
func _end(i: int) -> void:
	mode[i] = ""; prog[i] = 0.0; hands.place(i, null)

func _jet(i: int, on: bool) -> void:
	if on: mode[i] = "JET"; _ev("jet_on", i)
	else: _ev("jet_off", i)

func _ice_fizzle(i: int) -> void:
	_ev("ice_fizzle", i); _ice_gone(i)

func _ice_gone(i: int) -> void:
	var c = ic()
	if c: c.offer_palm(i, Vector3.ZERO, false)
	_end(i)

func _icicle(i: int) -> void:
	var c = ic()
	var bv := hands.body_v()
	var spd := DeskBend.throw_speed(_now() - float(t0[i]))
	var v: Vector3 = W.ice_velocity(hands.look() * (spd / W.ICICLE_GAIN), 1) + bv.limit_length(FirePower.THROW_PLAYER_V_MAX)
	if c: c.offer_palm(i, Vector3.ZERO, false); c.throw_ice(i, hands.palm(i), v, 1, bv)
	_ev("icicle", i, {"speed": snappedf(v.length(), 0.01)}); _end(i)

func _iceball() -> void:
	var c = ic()
	var bv := hands.body_v()
	var v: Vector3 = W.ice_velocity(hands.look() * 4.0, 2) + bv.limit_length(FirePower.THROW_PLAYER_V_MAX)
	if c:
		for i in 2: c.offer_palm(i, Vector3.ZERO, false)
		c.throw_ice(0, (hands.palm(0) + hands.palm(1)) * 0.5, v, 2, bv)
	_ev("iceball", -1, {"speed": snappedf(v.length(), 0.01)})
	both = ""; _end(0); _end(1)

## gather (make / draw) one step for hand i (or the two-hand SUCK, i = W.SUCK_HAND)
func _gather(i: int, from: Vector3) -> void:
	var w = wc()
	if w == null: return
	if pool() >= W.POOL_MAX_U - W.EPS: _ev("full", i); return
	var s: Dictionary = w.find_source(from, [hands.look()])
	if s.is_empty():
		if i == W.SUCK_HAND: w.gen(0); w.gen(1); _ev("gen", -1); return
		w.gen(i); _ev("gen", i); return
	if int(s.src) == -2: w.draw_lq(i, str(s.lid))
	else: w.draw(i, int(s.src), s.at)
	_ev("suck" if i == W.SUCK_HAND else "draw", i, {"src": int(s.src)})

# ---------------------------------------------------------------- every tick
func tick(delta: float) -> void:
	if counter != null: counter.tick(delta)
	var w = wc()
	var now := _now()
	var head: Vector3 = hands.head().origin
	if w:                                                    # the SAME per-tick frame the VR rig sends (the pool rides the head)
		w.set_my_frame(head, hands.look())
		w.set_my_hands(hands.palm(0), hands.palm(1), hands.look(), hands.look())
		w.set_my_body_v(hands.body_v())
	var c = ic()
	if c: c.set_my_head(head)
	for i in 2:
		match str(mode[i]):
			"HOLD":
				if now - float(t0[i]) >= TAP_S: mode[i] = "GATHER"
			"GATHER":
				hands.place(i, OFF_GATHER[i])
				if now >= float(next_t[i]): next_t[i] = now + W.GEN_HOLD_S; _gather(i, hands.palm(i))
			"PUNCH":                                          # the fist travels INTO the pool, the shot leaves on arrival
				var k := now - float(t0[i])
				hands.place_world(i, pool_centre())
				if k >= PUNCH_S and not bool(prog[i] > 0.0):
					prog[i] = 1.0
					if w: w.shoot(i, pool_centre(), hands.look(), PUNCH_MPS)
					_ev("shot", i)
				if k >= PUNCH_S + 0.05: _end(i)
			"SCOOP": hands.place_world(i, pool_centre())
			"FORM":
				var tier := 2 if both == "PAIR" else 1
				prog[i] = clampf(prog[i] + delta / float(W.ICE_CHARGE_S[tier]), 0.0, 1.0)
				hands.place(i, OFF_PAIR[i] if tier == 2 else OFF_READY[i])
				if prog[i] >= 1.0:
					if tier == 2:
						if i == 1: both = "PAIR_READY"; _ev("iceball_ready")
						mode[i] = "READY"
					else: mode[i] = "READY"; t0[i] = now; _ev("ice_ready", i)
			"READY":
				if both != "PAIR_READY":
					hands.place(i, OFF_READY[i])
					if c: c.offer_palm(i, hands.palm(i), true, 0.0, true)
					if grip and bend.is_down(DeskHands.side_of(i)): mode[i] = "BLIZ"; _ev("blizzard_on", i)
			"BLIZ": hands.place(i, OFF_READY[i])
			"JET": hands.place(i, OFF_JETFLY[i] if flying else OFF_READY[i])
	# the two-hand moves
	match both:
		"HOLD2", "SUCK":
			if now - both_t >= TAP_S:
				for i in 2: hands.place(i, OFF_PAIR[i])
				if now >= float(next_t[0]):
					var s: Dictionary = w.find_source((hands.palm(0) + hands.palm(1)) * 0.5, [hands.look()]) if w else {}
					both = "SUCK" if not s.is_empty() else "HOLD2"
					next_t[0] = now + (W.SUCK_STEP_S if both == "SUCK" else W.GEN_HOLD_S)
					_gather(W.SUCK_HAND, (hands.palm(0) + hands.palm(1)) * 0.5)
		"DUMP":
			for i in 2: hands.place_world(i, pool_centre())
			if now - both_t >= PUNCH_S:
				if w: w.dump(pool_centre(), hands.look(), PUNCH_MPS)
				_ev("dump"); both = ""; _end(0); _end(1)
	_tentacles(delta, now)
	# water jets → the server (set_my_jets), the VR shape: {at, dir, n}
	if w:
		var jl = null; var jr = null
		var dir := hands.look() if not flying else JetFlight.desk_jet_dir(hands.wish())
		if mode[0] == "JET": jl = {"at": hands.palm(0), "dir": dir, "n": 1}
		if mode[1] == "JET": jr = {"at": hands.palm(1), "dir": dir, "n": 1}
		w.set_my_jets(jl, jr)
	# blizzard streams → ice_streams (the VR bliz_streams shape)
	var s2 = ist()
	if s2:
		s2.set_my_head(head)
		s2.stream(W.bliz_streams(["BLIZZARD" if mode[0] == "BLIZ" else "", "BLIZZARD" if mode[1] == "BLIZ" else ""],
			hands.palm(0), hands.palm(1), hands.look(), hands.look()))

# ---------------------------------------------------------------- TENTACLES (§3.2 row "Tentacles") — water_tentacles.step_mine, as VR
## the chains follow the procedural hands (root = palm, dir = the arm's aim); a WHIP sweeps the arm WHIP_DEG inward over WHIP_S
## (the tip swings ≫ SLAP_MIN_MPS — the server's slap rule decides a hit), a HOLD = the trigger (the tip latches the first thing it
## touches; let go = fling). Swinging FROM the world (VR tent_sling) is not on desktop yet.
var tent_tip_v := [0.0, 0.0]                ## (tests) the fastest tip speed of the last whip per hand
func _tentacles(delta: float, now: float) -> void:
	var t = tc()
	if t == null or not (t.mine(0) or t.mine(1) or not t.tents.is_empty()): return
	var look := hands.look()
	var base := look.rotated(look.cross(Vector3.UP).normalized() if absf(look.y) < 0.99 else Vector3.RIGHT, -deg_to_rad(15.0))
	var dirs := [base, base]
	var trig := [false, false]
	for i in 2:
		match str(mode[i]):
			"TENT":
				if now - float(t0[i]) >= TAP_S: trig[i] = t.mine(i)
				hands.place(i, OFF_READY[i])
			"WHIP":
				var k := clampf((now - float(t0[i])) / WHIP_S, 0.0, 1.0)
				var a := deg_to_rad(WHIP_DEG) * (0.5 - k) * (-1.0 if i == 0 else 1.0)     # the left arm sweeps left → right, the right mirrored
				dirs[i] = base.rotated(Vector3.UP, a)
				hands.place(i, (OFF_READY[i] as Vector3) + Vector3(sin(a) * 0.35, 0.0, 0.0))
				if k >= 1.0: mode[i] = ""
			_: hands.place(i, OFF_READY[i] if t.mine(i) else null)
	var ex: Array[RID] = []
	if rig is CollisionObject3D: ex.append((rig as CollisionObject3D).get_rid())
	var evs: Array = t.step_mine(delta, [hands.palm(0), hands.palm(1)], dirs, trig, hands.gravity(), ex)
	for i in 2:
		var e = t.tents.get(t.key_of(t._me(), i)) if t.has_method("key_of") else null
		if e != null and e.ch != null and mode[i] == "WHIP": tent_tip_v[i] = maxf(float(tent_tip_v[i]), (e.ch.tip_v as Vector3).length())
	for e in evs: _ev("tent_" + str(e.ev), int(e.hand))

# ---------------------------------------------------------------- WATER-JET FLIGHT (§4) — desk_bend.move_step → here
func move(delta: float) -> bool:
	if skating: return _skate(delta)
	var jet := [mode[0] == "JET", mode[1] == "JET"]
	var n := (1 if jet[0] else 0) + (1 if jet[1] else 0)
	var sm := hands.status_mult()
	if n == 0 or sm <= 0.0 or Net.powers.mine() != "water":
		if flying: _ev("flight_off", -1, {"why": "no jet"})
		flying = false; water_ground = NAN; return false
	var raw := JetFlight.ground_raw((rig as Node3D).get_world_3d().direct_space_state, (rig as Node3D).global_position, (rig as CollisionObject3D).get_rid())
	water_ground = JetFlight.ground_next(water_ground, raw, hands.on_floor(), delta)
	water_h = (rig as Node3D).global_position.y - water_ground if not is_nan(water_ground) else 0.0
	if hands.on_floor():
		if flying: _ev("flight_off", -1, {"why": "ground"})
		flying = false; return false
	if not flying: _ev("flight_on", -1, {"hands": n, "h": snappedf(water_h, 0.01)})
	flying = true
	throttles = JetFlight.keys_throttle(throttles, Keybinds.held("jump"), Keybinds.held("crouch"), delta,
		Settings.get_value("fire", "linked_power") != false)
	var d := JetFlight.desk_jet_dir(hands.wish())
	var hd := [d if jet[0] else null, d if jet[1] else null]
	var js: Dictionary = JetFlight.water_step(hands.body_v(), hd, throttles, sm, n, water_h, hands.gravity(), delta)
	fly_cap = float(js.cap)
	rig.velocity = js.v
	rig.move_and_slide()
	return true

# ---------------------------------------------------------------- ICE SKATING (§4) — skate.gd's skater + skate_rig.gd's checks
## Desktop: the MOUSE is the gaze (the VR head), W = accelerate / S = brake / nothing = coast (VR left stick), Shift = sprint (VR
## arm swing / stick click), Space = jump off the ice (VR A). Water jets add the FIXED SKATE_JET_THROTTLE thrust (VR Q3). The view
## does NOT roll on desktop (no camera roll path in player_flat) — loops follow Settings water/skate_loops like VR.
func _skate_toggle() -> void:
	skating = not skating
	_sk = {}
	_ev("skate_on" if skating else "skate_off", -1)
	if skating:
		for i in 2: if mode[i] in ["FORM", "READY", "BLIZ"]: _ice_gone(i)   # (VR) skating suppresses the ice casts
		if both in ["PAIR", "PAIR_READY"]: both = ""

func _loops() -> bool: return Settings.get_value("water", "skate_view_roll") != false and Settings.get_value("water", "skate_loops") != false

func _skate_ground(p: Vector3) -> float:
	if rig == null or not (rig is Node3D) or (rig as Node3D).get_world_3d() == null: return NAN
	return IceSkateNode.ground_y((rig as Node3D).get_world_3d().direct_space_state, p, 1.0, 6.0)   # the server's G-GROUND ray

func _skate_begin(sn, feet: Vector3, vel: Vector3, why: String) -> void:
	_sk = Skate.skater_catch(feet, vel, hands.look(), _loops(), Callable(self, "_skate_ground"), false, -(rig as Node3D).global_basis.z)
	_sk.why = ""; _sk.chain_base = 0
	sn.new_chain(); sn.lay(_sk.out_new, _loops())
	_ev("skate_start", -1, {"why": why, "v": snappedf(float(_sk.v), 0.01)})

func _skate(delta: float) -> bool:
	var sn = Net.powers.get("skate") if Net.powers else null
	if sn == null or not (rig is CharacterBody3D): return false
	var pb: CharacterBody3D = rig
	var now := _now()
	sn.set_my_head(hands.head().origin)
	if sn.has_method("take_melted_off") and sn.take_melted_off() != "":    # fire melted my ice: OFF, I fall (VR DK-D8-43)
		skating = false; _sk = {}; _ev("skate_melted"); return false
	var loops := _loops()
	var feet := pb.global_position
	var sm := hands.status_mult()
	var sy := (1.0 if Keybinds.held("forward") else 0.0) - (1.0 if Keybinds.held("back") else 0.0)
	if sm <= 0.0 and sy > 0.0: sy = 0.0                                   # FROZEN: no push — the ice still carries you
	var jet_a := Vector3.ZERO
	var hd := [null, null]; var nj := 0
	for i in 2: if mode[i] == "JET": hd[i] = hands.look(); nj += 1
	if nj > 0 and sm > 0.0:
		var thr := InputArbiter.SKATE_JET_THROTTLE
		throttles = [thr, thr]
		jet_a = FirePower.jet_thrust_hands(hd, throttles, false) * sm
	if _sk.is_empty(): _skate_begin(sn, feet, pb.velocity, "toggle")
	if bool(_sk.attached):
		var ri: int = sn.take_refused(sn.my_chain)
		if ri >= 0:                                                       # the server refused a section: the trail ends there
			Skate.skater_truncate(_sk, int(_sk.get("chain_base", 0)) + ri); _ev("skate_refused", -1, {"idx": ri})
			sn.new_chain(); _sk.chain_base = (_sk.nodes as Array).size() - 1
		_sk.hold = false
		_sk.sprint = Keybinds.held("run")
		_sk.s_prev = float(_sk.s)
		var e: String = Skate.skater_step(_sk, hands.look(), sy * maxf(sm, 0.0), jet_a, delta)
		sn.lay(_sk.out_new, loops)
		if e != "": _ev("skate_" + e, -1, {"v": snappedf(float(_sk.v), 0.01)})
		var jp := Keybinds.held("jump")
		if jp and not _sk_jump_was and bool(_sk.attached) and Skate.skater_jump(_sk): _ev("skate_jump")
		_sk_jump_was = jp
	if Skate.catch_due(_sk, now - _sk_catch_t):                           # off the ice ⇒ ice under me NOW (never a drop)
		_sk_catch_t = now
		_skate_begin(sn, pb.global_position, _sk.get("vel", pb.velocity), "catch")
	if bool(_sk.attached):
		var target: Vector3 = _sk.feet
		var hit: Dictionary = SkateRig.block_hit(pb.get_world_3d().direct_space_state, feet, target, _sk.n as Vector3, 0.3, pb.get_rid())
		if not hit.is_empty() and IceSkateNode.blocks_skater(hit.collider):
			_sk.v = 0.0; _sk.vel = Vector3.ZERO; _sk.s = float(_sk.get("s_prev", _sk.s))   # a block stops me ON my ice (VR sk2)
			pb.velocity = Vector3.ZERO
			_ev("skate_blocked")
		elif SkateRig.below_surface(_skate_ground(target), target):
			_sk.attached = false; _sk.vel = (_sk.vel as Vector3) * 0.5; _sk.air_t = 0.0
			pb.velocity = _sk.vel; pb.move_and_slide(); _ev("skate_ground_guard")
		else:
			pb.global_position = target
			pb.velocity = _sk.vel
	else:
		_sk.air_t = float(_sk.get("air_t", 0.0)) + delta
		if bool(_sk.get("hop", false)) and float(_sk.air_t) > delta * 1.5:
			Skate.skater_step(_sk, hands.look(), 0.0, Vector3.ZERO, delta)
			sn.lay(_sk.out_new, loops)
		pb.velocity = (_sk.vel as Vector3) + (Vector3.DOWN * Skate.G + jet_a) * delta
		pb.move_and_slide()
		_sk.vel = pb.velocity; _sk.feet = pb.global_position
		if float(_sk.air_t) >= Skate.LAND_GRACE_S:
			var lk := SkateRig.land_on_trails(_sk, sn, pb.global_position, pb.velocity, delta, loops)
			if lk != "": _ev("skate_land", -1, {"on": lk})
			if not bool(_sk.attached) and pb.is_on_floor():
				_skate_begin(sn, pb.global_position, Vector3(pb.velocity.x, 0.0, pb.velocity.z), "ground")
	return true

# ---------------------------------------------------------------- HUD
func hud() -> Dictionary:
	var d := _hud()
	if counter != null and counter.has_method("hud_into"): counter.hud_into(d)
	return d
func _hud() -> Dictionary:
	return {"arc_l": prog[0] if form == "ice" else 0.0, "arc_r": prog[1] if form == "ice" else 0.0,
		"ready_l": mode[0] in ["READY", "BLIZ"], "ready_r": mode[1] in ["READY", "BLIZ"], "meter": pool() / W.POOL_MAX_U}
