extends RefCounted
## DESKTOP FIRE (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D). Spec profiles/vr_temple/specs/desktop_8f_2026-11-22.md (IRIS repo)
## §3.1 (every fire row) + §4 (jet flight) + §7 (chains). A desk_bend.gd handler (D1): `load(...).new()`, setup(bend, rig),
## press / release per SLOT. THE ONE RULE: a new INPUT path, not new mechanics — every move ends in the SAME fire_casts call the
## VR rig makes (set_charge · throw_ball · set_flame · offer_palm · coop_release), so the server's checks, cooldowns, damage and
## physics are VR's. The procedural hands really move (desk_hands.gd): the palm the server checks is where everyone sees it.
##
##  hold LMB / RMB ≥ charge_s (1.5 s; faster with the crosshair on a fire ≤ 3 m = DRAW) → READY → release = THROW at the
##    crosshair, 12 → 24 m/s over 0.6 s of holding past READY (DeskBend.throw_speed, Zeke Q4), + my body velocity (5A)
##  release before READY = fizzle (VR rule) · both buttons / Mouse5 = MEGA (tier 2, 3 s, palms together) → release = push (5 m/s)
##  ball READY + hold F = JET from that hand (let go of F = palm ball again; let go of the button = the jet ends) ·
##    airborne = JET FLIGHT (§4): jets point down, WASD tilts them 30°, Space / Ctrl = throttle, the SHARED jet_flight.gd maths
##  ball READY/JET + F + B = BURNING FIST toggle; a fist hand's button = a JAB (the hand punches 0.45 m at ~6 m/s)
##  wheel down: READY → REST (hand lowers, ball on the palm) → SNUFF (hand at the side 0.5 s); LMB/RMB on a resting ball = lift it
##  catch / return / parry / control → D3's desk_counter.gd (DeskHands.make_counter)

const FirePower := preload("res://scripts/fire_power.gd")
const FireBend := preload("res://scripts/fire_bend.gd")
const JetFlight := preload("res://scripts/jet_flight.gd")
const DeskHands := preload("res://scripts/desk_hands.gd")
const PowerRegistry := preload("res://scripts/power_registry.gd")

## hand offsets from the head (yaw frame: x right, y up, z back) — [left, right]
const OFF_FORM := [Vector3(-0.2, -0.32, -0.42), Vector3(0.2, -0.32, -0.42)]
const OFF_MEGA := [Vector3(-0.07, -0.3, -0.45), Vector3(0.07, -0.3, -0.45)]    ## 0.14 m apart < MERGE_DIST_M 0.254
const OFF_REST := [Vector3(-0.22, -0.55, -0.3), Vector3(0.22, -0.55, -0.3)]
const OFF_LOW := [Vector3(-0.3, -0.9, 0.0), Vector3(0.3, -0.9, 0.0)]           ## ≥ DISMISS_DROP_M below the head = snuff
const OFF_JETFLY := [Vector3(-0.28, -0.6, 0.05), Vector3(0.28, -0.6, 0.05)]    ## arms down at the sides, palms down
const JAB_M := 0.45                     ## spec: the procedural fist punches 0.45 m …
const JAB_MPS := 6.0                    ## … at ~6 m/s
const JAB_COOL_S := 0.25                ## FIST PUNCH_COOL_S
const SNUFF_S := FirePower.DISMISS_HOLD_S

var bend
var rig
var hands: DeskHands
var st := ["", ""]                       ## per hand: "" · FORM · READY · REST · JET · FIST · SNUFF · MEGA (both hands)
var t0 := [0.0, 0.0]                     ## FORM: charge start (scaled clock) · READY: ready time · SNUFF/JAB: start
var prog := [0.0, 0.0]                   ## charge progress 0..1
var held := [false, false]               ## the hand's button is down
var grip := false
var jab_t := [-1.0, -1.0]
var mega := false                        ## a two-hand ball forming / ready (both st = "MEGA")
var mega_ready_t := -1.0
var flying := false
var _offered := [false, false]           ## (fix9a3-1124) this hand has a co-op palm offer of MINE out — only those are withdrawn
var throttles := [FirePower.THROTTLE_INIT, FirePower.THROTTLE_INIT]
var fly_cap := FirePower.FLY_MAX_SPEED
var _orbs := [null, null]
var _flame_own := [false, false]         ## (int8f-1122) the flame on hand i was lit by me (only then may idle clear it)
var counter                              ## D3's desk_counter.gd (catch / return / parry / control), null = none
var evlog: Array = []                    ## (tests + debug) [t, ev, hand, extra]

func setup(b, r) -> void:
	bend = b; rig = r
	hands = DeskHands.new(r)
	counter = DeskHands.make_counter(b, r, "fire")

func fc():
	return Net.powers.get("fire") if Net.powers else null

func _now() -> float: return bend.now() if bend else Time.get_ticks_msec() / 1000.0
func _ev(ev: String, i := -1, x := {}) -> void: evlog.append([_now(), ev, i, x])

## the both-hands chord only from free hands: with a ball / jet / fist already up a mega can't start, so a click goes out at once
## (no 120 ms chord wait on a JAB or a lift)
func has_both() -> bool: return st[0] == "" and st[1] == ""
func accepts(slot: String) -> bool: return not (slot in ["jump", "dash"])   # Ctrl+Space / Shift-tap stay jump / run for fire

func ball_at(i: int, r := -1.0) -> Vector3:
	if r < 0.0: r = float(FirePower.BALL_R[1])
	return hands.palm(i) + hands.look() * (r + FirePower.SPAWN_ABOVE_M)
func mega_at() -> Vector3: return (hands.palm(0) + hands.palm(1)) * 0.5 + hands.look() * (float(FirePower.BALL_R[2]) * 0.5)

func charge_s(tier := 1) -> float: return float(PowerRegistry.charge_s("fire", tier))

## (§3.1 "Draw from a fire") the crosshair line on a fire ≤ 3 m while charging = a faster charge (VR's FireBend.draw_rate)
func draw_rate(i: int) -> float:
	var pts: Array = Fire.flame_points() if Fire and Fire.has_method("flame_points") else []
	return FireBend.draw_rate(hands.palm(i), hands.look(), pts, charge_s(1)) if not pts.is_empty() else 1.0

# ---------------------------------------------------------------- input (desk_bend)
func locked(slot: String) -> float:
	var c := float(counter.locked(slot)) if counter != null and counter.has_method("locked") else 0.0
	if c > 0.0: return c
	if slot in ["left", "right"]:
		var i := DeskHands.idx_of(slot)
		if st[i] == "SNUFF": return maxf(SNUFF_S - (_now() - float(t0[i])), 0.001)
		if st[i] == "FIST" and jab_t[i] >= 0.0: return maxf(JAB_COOL_S - (_now() - float(jab_t[i])), 0.0)
	return 0.0

func press(slot: String, action: String) -> void:
	if slot in ["catch", "return", "parry", "hold_left", "hold_right"]:   # (mmb8f: + E = return)
		if counter != null: counter.press(slot, action)
		return
	match slot:
		"left", "right":
			var i := DeskHands.idx_of(slot)
			if counter != null and counter.press(slot, action): return      # RETURN a caught ball (D3)
			held[i] = true
			match str(st[i]):
				"": _form(i)
				"REST": st[i] = "READY"; t0[i] = _now(); _ev("lift", i)              # lift a resting ball: no recharge
				"FIST": _jab(i)
		"both":
			if st[0] == "" and st[1] == "":
				held = [true, true]; mega = true; st = ["MEGA", "MEGA"]; t0 = [_now(), _now()]; prog = [0.0, 0.0]; mega_ready_t = -1.0
				_ev("form", -1, {"tier": 2})
		"grip":
			grip = true
			for i in 2: if st[i] == "READY" and held[i]: _jet(i, true)
		"power":                                                                # B: burning fist (READY/JET + F), or off
			var any := false
			for i in 2:
				if st[i] == "FIST": _fist(i, false); any = true
			if not any and grip:
				for i in 2: if st[i] in ["READY", "JET"]: _fist(i, true)

func release(slot: String, action: String, held_s: float) -> void:
	if slot in ["catch", "return", "parry", "hold_left", "hold_right"]:   # (mmb8f: + E = return)
		if counter != null: counter.release(slot, action, held_s)
		return
	match slot:
		"left", "right":
			var i := DeskHands.idx_of(slot)
			if counter != null and counter.release(slot, action, held_s): return
			held[i] = false
			match str(st[i]):
				"FORM": _fizzle(i)
				"READY": _throw(i)
				"JET": _jet(i, false); _end(i, "jet_end")                            # D-END: nothing is thrown
		"both":
			held = [false, false]
			if mega:
				var f = fc()
				if f and (f.my_coop(0) != 0 or f.my_coop(1) != 0):          # (§3.4) in a SHARED cast: the server decides (VR rule)
					for k in 2: f.coop_release(k, hands.look() * 4.0 + hands.body_v())
					_ev("coop_release", -1); _end_mega(); return
				if mega_ready_t >= 0.0: _throw_mega()
				else: _fizzle_mega()
		"grip":
			grip = false
			for i in 2: if st[i] == "JET": _jet(i, false)                            # JET → READY (gathers back, no recharge)

## wheel down = rest → snuff (spec §3.1 "Rest + snuff"); up = lift a resting ball. false = not mine (the old wheel meaning)
func wheel(dir: int) -> bool:
	var did := false
	for i in 2:
		if dir < 0 and st[i] == "READY": st[i] = "REST"; _ev("rest", i); did = true
		elif dir < 0 and st[i] == "REST": st[i] = "SNUFF"; t0[i] = _now(); _ev("snuff_start", i); did = true
		elif dir > 0 and st[i] == "REST": st[i] = "READY"; t0[i] = _now(); _ev("lift", i); did = true
	return did

func stance_off() -> void:
	if counter != null and counter.has_method("stance_off"): counter.stance_off()
	var f = fc()
	if f: f.end_mine()
	for i in 2: _orb(i, false)
	st = ["", ""]; held = [false, false]; mega = false; grip = false; flying = false; prog = [0.0, 0.0]
	if hands: hands.clear()

# ---------------------------------------------------------------- moves (each = the VR call)
func _form(i: int) -> void:
	st[i] = "FORM"; t0[i] = _now(); prog[i] = 0.0; _ev("form", i, {"tier": 1})

func _fizzle(i: int) -> void:
	var f = fc()
	if f: f.set_charge(i, ball_at(i), 1, false); f.fizzle_sfx(ball_at(i))
	_end(i, "fizzle")

func _throw(i: int) -> void:
	var f = fc()
	var over := _now() - float(t0[i])
	var spd := DeskBend.throw_speed(over)
	var at := ball_at(i)
	var bv := hands.body_v()
	if f and f.my_coop(i) != 0:                       # a hand in a SHARED (co-op) cast: the server decides (VR rule)
		f.coop_release(i, hands.look() * spd + bv); _ev("coop_release", i); _end(i, "coop"); return
	# VR's own function: the "hand speed" whose × THROW_GAIN is exactly the desktop speed, + my body (5A)
	var v: Vector3 = FirePower.throw_velocity_moving(hands.look() * (spd / FirePower.THROW_GAIN) + bv, bv, 1)
	if f: f.throw_ball(i, at, v, 1, bv)
	_ev("throw", i, {"tier": 1, "v": snappedf(v.length(), 0.01)})
	_end(i, "")

func _throw_mega() -> void:
	var f = fc()
	var bv := hands.body_v()
	var v: Vector3 = FirePower.throw_velocity_moving(hands.look() * 4.0 + bv, bv, 2)
	if f: f.throw_ball(0, mega_at(), v, 2, bv)
	_ev("throw", -1, {"tier": 2, "v": snappedf(v.length(), 0.01)})
	_end_mega()

func _fizzle_mega() -> void:
	var f = fc()
	if f: f.set_charge(0, mega_at(), 2, false); f.fizzle_sfx(mega_at())
	_ev("fizzle", -1, {"tier": 2}); _end_mega()

func _end_mega() -> void:
	mega = false; mega_ready_t = -1.0
	for i in 2: _end(i, "")

func _end(i: int, ev: String) -> void:
	if ev != "": _ev(ev, i)
	st[i] = ""; prog[i] = 0.0; jab_t[i] = -1.0
	var f = fc()
	if f:
		f.set_charge(i, Vector3.ZERO, 1, false)
		if _offered[i]: f.offer_palm(i, hands.palm(i), false); _offered[i] = false
		if f.mine[i] != "": f.set_flame(i, "", hands.palm(i), hands.look())
	_orb(i, false)
	hands.place(i, null)

func _jet(i: int, on: bool) -> void:
	if on: st[i] = "JET"; _ev("jet", i)
	else:
		if st[i] == "JET": st[i] = "READY"; _ev("jet_off", i)
		var f = fc()
		if f: f.set_flame(i, "", hands.palm(i), hands.look())

func _fist(i: int, on: bool) -> void:
	var f = fc()
	if on: st[i] = "FIST"; jab_t[i] = -1.0; _ev("fist", i, {"on": true})
	else:
		if f: f.set_flame(i, "", hands.palm(i), hands.look())
		_end(i, "fist_off")

func _jab(i: int) -> void:
	jab_t[i] = _now(); _ev("jab", i)

# ---------------------------------------------------------------- every tick
func tick(delta: float) -> void:
	if counter != null: counter.tick(delta)
	var f = fc()
	var now := _now()
	for i in 2:
		match str(st[i]):
			"FORM":
				prog[i] = clampf(prog[i] + delta * draw_rate(i) / maxf(charge_s(1), 0.05), 0.0, 1.0)
				if prog[i] >= 1.0: st[i] = "READY"; t0[i] = now; _ev("ready", i)
			"MEGA":
				prog[i] = clampf(prog[i] + delta / maxf(charge_s(2), 0.05), 0.0, 1.0)
				if prog[i] >= 1.0 and mega_ready_t < 0.0 and i == 1: mega_ready_t = now; _ev("ready", -1, {"tier": 2})
			"SNUFF":
				if now - float(t0[i]) >= SNUFF_S: _end(i, "snuff")
		if st[i] == "READY" and grip and held[i]: _jet(i, true)                    # F already down when the ball got READY
	_pose_hands(now)
	if f == null: return
	# the SAME per-tick sends as the VR rig: the visible charge, the co-op palm offers, the flames
	for i in 2:
		var s: String = st[i]
		if mega: f.set_charge(i, mega_at(), 2, i == 0)
		else: f.set_charge(i, ball_at(i), 1, s == "FORM" or s == "READY" or s == "REST")
		# co-op offers (online only): a READY / resting palm ball, and my forming MEGA's palms WITH its charge so far (CARRY — VR rule)
		# (fix9a3-1124) the idle tick withdraws only an offer IT made (33a0ddbf's flame rule): an idle desk tick sent ready=false every tick
		# and withdrew every palm another caller offered (mp/firecoopmp: every co-op cast "fizzle: fewer than two hands (withdrawn)")
		var offering: bool = s == "READY" or s == "REST" or s == "MEGA"
		if offering or _offered[i]:
			f.offer_palm(i, hands.palm(i), offering, prog[i] * charge_s(2) if s == "MEGA" else 0.0, s == "READY" or s == "MEGA")
			_offered[i] = offering
		match s:
			"JET":
				var dir := hands.look() if not flying else JetFlight.desk_jet_dir(hands.wish())
				f.set_flame(i, "JET", hands.palm(i), dir, 1); _flame_own[i] = true
			"FIST": f.set_flame(i, "FIST", hands.palm(i), hands.look(), 1); _flame_own[i] = true
			_:
				# (int8f-1122) end only a flame THIS handler lit — never one another driver set (it erased test-driven jets/fists)
				if f.mine[i] != "" and _flame_own[i]: f.set_flame(i, "", hands.palm(i), hands.look())
				_flame_own[i] = false
		var shown := s in ["FORM", "READY", "REST"] or (mega and i == 0)
		f.palm_sfx(i, ball_at(i), (prog[i] if s != "REST" else 1.0) if shown else 0.0)
		_orb(i, shown, (mega_at() if mega else ball_at(i)), _orb_r(i))

func _orb_r(i: int) -> float:
	if mega: return lerpf(float(FirePower.BALL_R[1]), float(FirePower.BALL_R[2]), prog[0])
	return float(FirePower.BALL_R[1]) * lerpf(0.35, 1.0, prog[i])

## my own palm orb (the server never draws MY forming ball — fire_casts.charge_view skips me; the VR rig draws its own)
func _orb(i: int, on: bool, at := Vector3.ZERO, r := 0.06) -> void:
	var f = fc()
	if mega and i == 1: on = false
	if not on or f == null:
		if _orbs[i] != null and is_instance_valid(_orbs[i]) and f: f._retire(_orbs[i])
		_orbs[i] = null; return
	if _orbs[i] == null or not is_instance_valid(_orbs[i]):
		_orbs[i] = f._ball_look(at, r)
		if _orbs[i]: f.light_me(_orbs[i], true)
	if _orbs[i]:
		(_orbs[i] as Node3D).global_position = at
		f.ball_size(_orbs[i], r)

## the procedural hands (streamed: what the server checks + what VR players see)
func _pose_hands(now: float) -> void:
	for i in 2:
		var s: String = st[i]
		var off = null
		match s:
			"FORM", "READY": off = OFF_FORM[i]
			"MEGA":
				off = OFF_MEGA[i]
				var pm = partner_mid()                                   # (§3.4 the REACH rule) a partner ≤ 1.2 m in my crosshair:
				if pm != null:                                           # both palms go to the midpoint (4 palms within MERGE_DIST_M)
					hands.place_world(i, (pm as Vector3) + hands.head().basis.x * (-0.05 if i == 0 else 0.05)); continue
			"REST": off = OFF_REST[i]
			"SNUFF": off = OFF_LOW[i]
			"JET": off = OFF_JETFLY[i] if flying else OFF_FORM[i]
			"FIST":
				off = OFF_FORM[i]
				if jab_t[i] >= 0.0:                                             # out 0.45 m at 6 m/s, then back
					var out_s := JAB_M / JAB_MPS
					var k := now - float(jab_t[i])
					var f := clampf(k / out_s, 0.0, 1.0) if k <= out_s else clampf(1.0 - (k - out_s) / out_s, 0.0, 1.0)
					off = (OFF_FORM[i] as Vector3) + Vector3(0, 0, -JAB_M * f)
		hands.place(i, off)

## (§3.4 CO-OP on desktop — the reach rule) the midpoint between me and a partner whose head is ≤ COOP_REACH_M from mine and in
## my crosshair (cone 35°), a little below the heads (where the palms meet) — null = none / offline. A VR partner brings their palms
## to my visible hands; two desktop players both reach here.
const COOP_REACH_M := 1.2
func partner_mid():
	if not Net.online(): return null
	var me := hands.head().origin; var lk := hands.look()
	var best = null; var bd := COOP_REACH_M
	for id in Net._remotes:
		var r = Net._remotes[id]
		if r == null or not is_instance_valid(r) or (r.get("_buf") as Array).is_empty(): continue
		var h: Vector3 = ((r._buf as Array).back()[1] as Transform3D).origin
		var d := me.distance_to(h)
		if d <= bd and d > 0.05 and lk.dot((h - me).normalized()) >= cos(deg_to_rad(35.0)): bd = d; best = (me + h) * 0.5 + Vector3(0, -0.3, 0)
	return best

# ---------------------------------------------------------------- JET FLIGHT (§4) — the hook player_flat calls (desk_bend.move_step)
## true = I moved the body this tick (player_flat skips its own walking / gravity)
func move(delta: float) -> bool:
	var jet := [st[0] == "JET", st[1] == "JET"]
	if not (jet[0] or jet[1]) or hands.on_floor() or Net.powers.mine() != "fire":
		if flying:
			flying = false; _ev("jet_flight", -1, {"on": false})
			var f0 = fc()
			if f0: f0.flight_sfx(Vector3.ZERO, -1.0)
		return false
	if not flying: _ev("jet_flight", -1, {"on": true, "throttle": snappedf(float(throttles[0]), 0.01)})
	flying = true
	throttles = JetFlight.keys_throttle(throttles, Keybinds.held("jump"), Keybinds.held("crouch"), delta,
		Settings.get_value("fire", "linked_power") != false)
	var d := JetFlight.desk_jet_dir(hands.wish())
	var hd := [d if jet[0] else null, d if jet[1] else null]
	var js: Dictionary = JetFlight.fire_step(hands.body_v(), hd, throttles, hands.status_mult(), hands.gravity(), delta)
	fly_cap = float(js.cap)
	rig.velocity = js.v
	rig.move_and_slide()
	var tsum := 0.0
	for x in js.tj: tsum += float(x)
	var f = fc()
	if f: f.flight_sfx((rig as Node3D).global_position, tsum / float(maxi((js.tj as Array).size(), 1)))
	return true

# ---------------------------------------------------------------- HUD (desk_bend._draw_hud)
func hud() -> Dictionary:
	var d := _hud()
	if counter != null and counter.has_method("hud_into"): counter.hud_into(d)
	return d
func _hud() -> Dictionary:
	return {"arc_l": prog[0], "arc_r": prog[1], "ready_l": st[0] in ["READY", "REST", "JET", "FIST"] or (mega and mega_ready_t >= 0.0),
		"ready_r": st[1] in ["READY", "REST", "JET", "FIST"] or (mega and mega_ready_t >= 0.0), "meter": -1.0}
