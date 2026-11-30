extends Node
## TESTS for the FIRE POWER (fire-1112, list: VR-241) — the REAL VR rig (rig_xr + power_web_vr) with SCRIPTED controller
## tracks (test_input / test_palm / test_palm_dir / test_hand_vel), offline, headless, through Net's self test:
##   --nettest=firepow     gestures (1.5 s gate, fizzle, JET / the FIST TOGGLE (5A: grip + Y/B press, sticky) / gather / end), a thrown ball bursts ONCE
##                         on a crate and LIGHTS it through the combustion system, a ball into open air fizzles at 9.14 m,
##                         a wall blocks ignition behind it, the blast pushes a loose crate (and skips a pinned one), a jet
##                         lights a crate within its reach and is CUT by a wall, a burning fist lights what it touches,
##                         palm-jet flight (grounded: planted; airborne: one jet lifts, two lift more, throttle persists),
##                         a power switch ends held flames (a launched ball keeps going), immunity only while equipped.
## Test layouts float at BASE (nothing else flammable there). Prints "[fptest] PASS|FAIL <name>" + "[fptest] info …".
const F := preload("res://scripts/fire_power.gd")
const BASE := TempleSite.AT + Vector3(12.0, 20.0, 6.0)
var net
var T := {}
var info := []
var pw
var pv
var rig
var fc
var idle := {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax": false, "by": false, "stick_click": false, "ax_touch": false, "by_touch": false}

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	await get_tree().create_timer(1.0).timeout
	pw = net.powers; fc = pw.fire
	if which == "firepow_mp": await _mp_caster(); return
	if which == "firepow_watch": await _mp_watcher(); return
	if which == "firepow_desk":                       # (deskfirewater8f, 8F) a DESKTOP caster through player_flat + desk_bend (desk_fw_test.gd)
		var dn := Node.new(); dn.set_script(load("res://scripts/desk_fw_test.gd")); add_child(dn); await dn.run(net); return
	if which in ["firepow_coop_a", "firepow_coop_b"]: await _mp_coop(which == "firepow_coop_a"); return
	pw.set_flight(false); pw.pick("fire")
	var pl = net.world.player if net.world else null
	rig = XROrigin3D.new(); rig.set_script(load("res://scripts/rig_xr.gd"))
	rig.set("floor_prompt_auto", false)   # (i7bc_1117) the once-per-session FLOOR PROMPT (7B) counts as calibrating = no casting for its 10 s: a test driver turns it off, as the xr probe does
	rig.position = (pl.global_position if pl else Vector3.ZERO) + Vector3(3, 0, 0)
	net.world.add_child(rig)
	pv = Node3D.new(); pv.set_script(load("res://scripts/power_web_vr.gd")); pv.name = "PowerWebVR"; pv.set("rig", rig); rig.add_child(pv)
	await _frames(5)
	if rig.has_method("refresh_movement_providers"): rig.refresh_movement_providers()
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	Fire.test_op({"op": "reset"})
	if which == "firepow_5a":                                       # (fire5a-1113) the 5a bundle by physics outcomes
		await _fire5a()
		await _fire5a_feel()
		for line in info: print("[fptest] info ", line)
		for k in T: print("[fptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
		rig.queue_free(); return
	await _gestures()
	await _w0()
	await _throws()
	await _jets_fists()
	await _flight()
	await _switch()
	for line in info: print("[fptest] info ", line)
	for k in T: print("[fptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	rig.queue_free()

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _inp(i: int, d: Dictionary) -> void:
	var x: Dictionary = idle.duplicate(); x.merge(d, true); pv.test_input[i] = x

func _evs(from: int) -> Array: return pv.fire_events.slice(from).map(func(e): return e.ev)

## a pinned wooden crate (frozen, flammable) at `at`; returns its id
func _crate(name: String, at: Vector3, pin := true, size := 0.42) -> String:
	var r: Dictionary = Fire.test_op({"op": "crates", "n": 1, "at": [at.x, at.y, at.z], "prefix": name, "size": size})
	var id: String = r.made[0]
	if pin: Fire.test_op({"op": "pin", "prop": id, "at": [at.x, at.y, at.z]})
	else:
		var p = Props._props[id]; p.global_position = at; p.gravity_scale = 0.0; p.linear_velocity = Vector3.ZERO
	Fire._seen = -1; Fire._scan()
	return id

func _state(id: String) -> String:
	return str(Fire.NAMES[Fire.E[id].state]) if Fire.E.has(id) else "?"

func _wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var w := StaticBody3D.new(); w.collision_layer = 1; w.collision_mask = 0
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size; cs.shape = bs; w.add_child(cs)
	net.world.add_child(w); w.global_position = at
	return w

## hold the left hand ready (1.6 s), optional
func _ready_hand(i := 0) -> void:
	_inp(i, {"trigger": 1.0}); await _secs(1.6)

# ---------------------------------------------------------------- W0 (6C): the input arbiter's guards on the real rig
## C3: the rig's right-B mic tap asks pv.power_takes_by (fire's fist rule, unchanged) — a fist-bound B is never a mic tap,
## an empty hand's B still is. C5: the wrist menu's dwell is gated while the LEFT hand casts (trigger held / just let go /
## charging / jet / fist) and free again when idle or a ball only RESTS in the open palm.
func _w0() -> void:
	_inp(0, {}); _inp(1, {}); await _secs(0.5)
	rig._b_n = 0                                                  # (no stale tap count from anything before)
	var n0: int = rig._b_n
	rig._on_button("right", "by_button")
	T["W0a C3 VR: an EMPTY right hand's B still counts toward the mic triple-tap (power_takes_by false)"] = rig._b_n == n0 + 1 and not pv.power_takes_by(1)
	rig._b_n = 0
	await _ready_hand(1); _inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.1)
	var took: bool = pv.power_takes_by(1)
	rig._on_button("right", "by_button")
	T["W0b C3 VR: a READY right ball + grip — B is the fist's (power_takes_by = fire_takes_by = %s), the mic count stays %d" % [took, rig._b_n]] = took and pv.fire_takes_by(1) and rig._b_n == 0
	_inp(1, {}); await _secs(0.3)
	pv.caster.drop(1); pv.fire_hand.reset(1); pv.fire_hand.rest[1] = false; await _secs(0.2)
	var wm = rig.get("wrist_menu")
	T["W0c C5 VR: idle hands — the wrist menu may show (not blocked)"] = not pv.wrist_menu_blocked() and wm != null and not wm.power_blocks()
	_inp(0, {"trigger": 1.0}); await _secs(0.5)
	T["W0d C5 VR: left trigger held, FORMING — the wrist menu's dwell is OFF (palm up while charging never pops it)"] = pv.wrist_menu_blocked() and wm.power_blocks() and pv.caster.state(0) == "FORMING"
	_inp(0, {}); await _secs(0.15)
	var grace: bool = pv.wrist_menu_blocked()
	await _secs(0.4)
	T["W0e C5 VR: still off just after letting go (0.3 s grace: %s), free again after" % grace] = grace and not pv.wrist_menu_blocked()
	T["W0f the arbiter saw it all (power-level, fed every tick): %s" % pv.arb_describe()] = not pv.arb.trig_on[0] and pv.arb.t_trig_up[0] > 0.0
	_inp(0, {}); _inp(1, {}); await _secs(0.3)

# ---------------------------------------------------------------- G: the 1.5 s gate + gestures through the real rig
func _gestures() -> void:
	var k: int = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); await _secs(0.8)
	var prog: float = pv.caster.progress(0)
	_inp(0, {}); await _secs(0.2)
	T["G1 VR: trigger 0.8 s (growing %.2f) then let go = FIZZLE, no ball" % prog] = _evs(k) == ["start", "fizzle"] and prog > 0.4 and fc.stats.spawned == 0
	k = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); await _secs(1.6)
	T["G2 VR: READY after 1.5 s, held"] = _evs(k) == ["start", "ready"] and pv.caster.state(0) == "READY"
	_inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.2)
	T["G3 VR: + grip (thumb up) = JET, and the server has my jet"] = pv.fire_hand.mode[0] == "JET" and fc.flames.has("0:0") and fc.flames["0:0"].mode == "JET"
	_inp(0, {"trigger": 1.0, "grip": 1.0, "ax_touch": true, "by_touch": true}); await _secs(0.2)
	T["G4 VR (5A): a thumb RESTING on a button no longer switches anything — still JET"] = pv.fire_hand.mode[0] == "JET"
	var mic_taken: bool = pv.fire_takes_by(0)
	_inp(0, {"trigger": 1.0, "grip": 1.0, "by": true}); await _secs(0.1)
	T["G5 VR (5A toggle): READY ball + grip + PRESS the upper button (left Y) = BURNING FIST, the server has it; that press is the fist's, not a B-tap (%s)" % mic_taken] = pv.fire_hand.mode[0] == "FIST" and fc.flames.has("0:0") and fc.flames["0:0"].mode == "FIST" and mic_taken
	_inp(0, {}); await _secs(0.4)
	T["G6 VR (5A): it STAYS ON with trigger + grip let go (they do nothing while it's on), the charge kept underneath"] = pv.fire_hand.mode[0] == "FIST" and fc.flames.has("0:0") and pv.caster.state(0) == "READY"
	_inp(0, {"grip": 1.0}); await _secs(0.2)
	T["G7 VR (5A): grip alone while it's on = nothing (still FIST, no jet)"] = pv.fire_hand.mode[0] == "FIST"
	_inp(0, {"by": true}); await _secs(0.1)
	T["G8 VR (5A): press the button again = the flame leaves the hand: back to normal (hand idle, no ball thrown, flame gone)"] = pv.fire_hand.mode[0] == "" and pv.caster.state(0) == "IDLE" and fc.stats.spawned == 0 and not fc.flames.has("0:0")
	T["G8b an EMPTY hand's upper button stays the rig's (B triple-tap = mic still works)"] = not pv.fire_takes_by(0) and not pv.fire_takes_by(1)
	_inp(0, {}); await _secs(0.1)
	k = pv.fire_events.size()
	pv.test_hand_vel = [Vector3(0.3, 0, 0), Vector3.ZERO]
	await _ready_hand(0); _inp(0, {}); await _secs(0.2)
	T["G9 VR: a READY ball let go with no throwing motion STAYS IN THE PALM (REST, Zeke 11-12), no ball"] = "rest" in _evs(k) and not ("drop" in _evs(k)) and fc.stats.spawned == 0 and pv.fire_hand.rest[0] and pv.caster.state(0) == "READY"
	await _secs(1.0)
	T["G9b …and it's still there 1 s later with the trigger open (no timeout, no fizzle)"] = pv.fire_hand.rest[0] and pv.caster.state(0) == "READY" and fc.stats.spawned == 0
	var sp0: int = fc.stats.spawned
	k = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); await _secs(0.1)
	T["G9c trigger pressed again = REGRIP: held + READY at once (no 1.5 s again)"] = "regrip" in _evs(k) and not ("start" in _evs(k)) and pv.caster.state(0) == "READY" and not pv.fire_hand.rest[0]
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	_inp(0, {}); await _secs(0.2)
	T["G9d …then let go WITH a throwing motion = it LAUNCHES (only a throw launches it)"] = "throw" in _evs(k) and fc.stats.spawned == sp0 + 1 and pv.caster.state(0) == "IDLE"
	await _secs(2.5)
	pv.test_hand_vel = [Vector3(0.3, 0, 0), Vector3.ZERO]
	var keep_palm = pv.test_palm
	k = pv.fire_events.size()
	await _ready_hand(0); _inp(0, {}); await _secs(0.2)
	var was_resting: bool = pv.fire_hand.rest[0]
	var head_y: float = BASE.y + 0.5                              # (the headless body falls: pin the head the pose is read from)
	pv.test_head = Vector3(BASE.x, head_y, BASE.z)
	await _secs(0.3)
	var up_ok: bool = pv.fire_hand.rest[0]                         # palm at BASE = 0.5 m below the head: NOT the dismiss pose
	pv.test_palm = [Vector3(BASE.x, head_y - 0.9, BASE.z), keep_palm[1] if keep_palm != null else BASE]
	var mid_low := false
	for f in 14:
		await _secs(0.05)
		if f == 5: mid_low = pv.fire_hand.rest[0]                  # 0.3 s low: still resting
	T["G9e DISMISS: the resting hand hung at my side (0.9 m below my head) for 0.5 s = SNUFF, it goes out (not at 0.3 s; a palm 0.5 m below the head keeps it)"] = was_resting and up_ok and mid_low and "snuff" in _evs(k) and not pv.fire_hand.rest[0] and pv.caster.state(0) == "IDLE" and fc.stats.spawned == sp0 + 1
	pv.test_palm = keep_palm; pv.test_head = null
	# G10: the menu opens while a READY ball is held + the hand is MOVING (a throw-speed swing) — it ends, never a throw
	if rig.get("menu_panel") != null:
		pv.test_hand_vel = [Vector3(0, 0, -5.0), Vector3.ZERO]
		k = pv.fire_events.size()
		await _ready_hand(0)
		rig.menu_panel.visible = true; await _secs(0.2)
		_inp(0, {}); await _secs(0.2)
		rig.menu_panel.visible = false; await _secs(0.1)
		T["G10 the menu opening with a READY ball in a swinging hand ENDS it (no throw, hand idle)"] = "menu_cancel" in _evs(k) and fc.stats.spawned == sp0 + 1 and pv.caster.state(0) == "IDLE"
	else: info.append("G10 skipped: no menu_panel on the rig in this build")
	pv.test_hand_vel = null

# ---------------------------------------------------------------- B: throws, bursts, range, cover, push
func _throws() -> void:
	var palm: Vector3 = pv.test_palm[0]
	var a := _crate("fp_hit_", palm + Vector3(0, 0, -4.0))
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	var b0: int = fc.stats.burst; var l0: int = fc.log.size()
	await _ready_hand(0); _inp(0, {}); await _secs(1.0)
	var bursts: Array = fc.log.slice(l0).filter(func(e): return e.ev == "burst")
	T["B1 a thrown ball (4 m/s hand → %.1f m/s) bursts ONCE on the crate 4 m away" % F.throw_velocity(Vector3(0, 0, -4)).length()] = fc.stats.burst == b0 + 1 and bursts.size() == 1 and fc.balls.is_empty()
	T["B2 …and the crate is BURNING at once (through Fire: magic_ignite), state %s" % _state(a)] = _state(a) == "burning" and bursts.size() == 1 and a in bursts[0].lit
	info.append("B burst %s" % [bursts])
	# range: straight up into open sky
	pv.test_palm[0] = BASE + Vector3(0, 30, 0)
	pv.test_hand_vel = [Vector3(0, 4.0, 0), Vector3.ZERO]
	l0 = fc.log.size()
	await _ready_hand(0); _inp(0, {}); await _secs(3.8)                # (5A: range ×3 — 27.43 m at 8.8 m/s ≈ 3.1 s)
	var fz: Array = fc.log.slice(l0).filter(func(e): return e.ev == "fizzle")
	T["B3 a ball into open air FIZZLES after %.2f m of travel (no burst)" % F.RANGE_M] = fz.size() == 1 and absf(float(fz[0].travel) - F.RANGE_M) < 0.05 and fc.log.slice(l0).filter(func(e): return e.ev == "burst").is_empty()
	info.append("B3 %s" % [fz])
	# cover: a wall 2 m ahead, a crate right behind it
	pv.test_palm[0] = BASE + Vector3(-0.3, 0, 8)
	var wall := _wall(pv.test_palm[0] + Vector3(0, 0, -2.0), Vector3(3, 3, 0.2))
	var c := _crate("fp_cover_", pv.test_palm[0] + Vector3(0, 0, -2.4))
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	l0 = fc.log.size()
	await _ready_hand(0); _inp(0, {}); await _secs(1.0)
	var cb: Array = fc.log.slice(l0).filter(func(e): return e.ev == "burst")
	var gap: float = Fire._closest(Fire.E[c], cb[0].at).distance_to(cb[0].at) if cb.size() == 1 else -1.0
	T["B4 a WALL stops the ball and blocks ignition behind it (crate %.2f m from the burst, within %.1f m, stays %s)" % [gap, F.IGNITE_R[1], _state(c)]] = cb.size() == 1 and _state(c) == "cold" and gap >= 0.0 and gap < F.IGNITE_R[1]
	wall.queue_free()
	# push: a LOOSE crate (gravity off) is pushed away, a PINNED one beside it is skipped (not mine to simulate)
	pv.test_palm[0] = BASE + Vector3(-0.3, 0, 16)
	var loose := _crate("fp_loose_", pv.test_palm[0] + Vector3(0, 0, -3.0), false, 0.3)
	var pinned := _crate("fp_pin_", pv.test_palm[0] + Vector3(0.5, 0, -3.0))
	await _frames(2)
	var lp = Props._props[loose]
	var sk0: int = fc.stats.skipped_owned
	l0 = fc.log.size()
	await _ready_hand(0); _inp(0, {}); await _secs(0.8)
	var pb: Array = fc.log.slice(l0).filter(func(e): return e.ev == "burst")
	var lv: Vector3 = lp.linear_velocity
	T["B5 the blast PUSHES a loose crate away (%.2f m/s, -z) and skips a pinned one" % lv.length()] = pb.size() == 1 and loose in pb[0].pushed and lv.z < -0.1 and fc.stats.skipped_owned > sk0
	info.append("B5 %s v %s" % [pb, lv])
	# 2-hand mega: palms 5 cm apart, held 1.5 + 3 s, both let go together with a forward swing → ONE tier-2 ball, slow
	pv.test_palm = [BASE + Vector3(-0.025, 0, 26), BASE + Vector3(0.025, 0, 26)]
	pv.test_hand_vel = [Vector3(0, 0, -3.0), Vector3(0, 0, -3.0)]
	var k: int = pv.fire_events.size(); l0 = fc.log.size()
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(2.5)   # (5A: hands together while charging = STRAIGHT into a mega)
	var early: String = pv.caster.state(0)
	await _secs(0.7)
	var ready: bool = pv.caster.state(0) == "READY" and int(pv.caster.hands[0].tier) == 2
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	var acc: Array = fc.log.slice(l0).filter(func(e): return e.ev == "accepted")
	var spd: float = (fc.balls.values()[0].vel as Vector3).length() if fc.balls.size() == 1 else -1.0
	T["M1 2-hand mega (5A: both triggers held, hands together ⇒ charges straight in): merged at once, NOT ready at 2.5 s (%s), READY at 3.2 s, one tier-2 ball at %.1f m/s" % [early, spd]] = "merge" in _evs(k) and early == "FORMING" and ready and acc.size() == 1 and int(acc[0].tier) == 2 and is_equal_approx(spd, F.BALL_SPEED[2])
	await _secs(2.2)
	# mega (Zeke 11-12): one hand lets go with no throw = it RESTS, the mega stays; the other lets go 0.6 s later WITH a
	# throw = ONE tier-2 ball (the recent release is the throwing motion; no grace fizzle any more)
	k = pv.fire_events.size(); l0 = fc.log.size()
	pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(4.7)
	_inp(0, {}); await _secs(0.6)
	var held_state: String = pv.caster.state(0)
	var still_merged: bool = pv._merged and pv.fire_hand.rest[0]
	pv.test_hand_vel = [Vector3.ZERO, Vector3(0, 0, -3.0)]
	_inp(1, {}); await _secs(0.2)
	var acc2: Array = fc.log.slice(l0).filter(func(e): return e.ev == "accepted" and int(e.tier) >= 2)
	T["M2 merged ball: one hand lets go (no throw) = it RESTS, still merged (%s); the other lets go 0.6 s later WITH a throw = ONE tier-2 ball" % held_state] = still_merged and held_state == "READY" and not ("mega_fizzle" in _evs(k)) and acc2.size() == 1
	await _secs(2.2)
	# mega: BOTH let go with no throwing motion = the mega STAYS between my palms; regrip both + throw = it launches
	k = pv.fire_events.size(); l0 = fc.log.size()
	pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(4.7)
	_inp(0, {}); _inp(1, {}); await _secs(0.8)
	var m2b: bool = pv._merged and pv.fire_hand.rest == [true, true] and fc.log.slice(l0).filter(func(e): return e.ev == "accepted").is_empty()
	T["M2b both let go with NO throwing motion: the mega STAYS (merged, both palms resting, nothing launched) 0.8 s later"] = m2b
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(0.2)
	pv.test_hand_vel = [Vector3(0, 0, -3.0), Vector3(0, 0, -3.0)]
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	acc2 = fc.log.slice(l0).filter(func(e): return e.ev == "accepted" and int(e.tier) >= 2)
	T["M2c …regrip both + let go with a throw = ONE tier-2 mega (it kept its charge: no new 3 s)"] = "regrip" in _evs(k) and acc2.size() == 1
	pv.test_hand_vel = [Vector3(0, 0, -3.0), Vector3(0, 0, -3.0)]
	# pull-apart cancel during formation: palms go 0.9 m apart ⇒ unmerged, each READY palm ball back
	k = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(2.5)
	pv.test_palm = [BASE + Vector3(-0.45, 0, 26), BASE + Vector3(0.45, 0, 26)]; await _secs(0.2)
	T["M3 pulling the hands well apart cancels the merge; both palms hold READY balls again"] = "unmerge" in _evs(k) and pv.caster.state(0) == "READY" and pv.caster.state(1) == "READY" and int(pv.caster.hands[0].tier) == 1
	# growth doesn't cancel: palms open to the support distance of the growing ball (surface + 4–6 in) — stays merged
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	pv.test_palm = [BASE + Vector3(-0.025, 0, 26), BASE + Vector3(0.025, 0, 26)]
	k = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(1.7)
	for s in 20:
		var r: float = lerpf(F.BALL_R[1], F.BALL_R[2], pv.caster.progress(0)) + 0.13
		pv.test_palm = [BASE + Vector3(-r, 0, 26), BASE + Vector3(r, 0, 26)]; await _secs(0.15)
	T["M4 hands opening with the growing ball (palms ~5 in off its surface) never cancel it; ready at tier 2"] = not ("unmerge" in _evs(k)) and pv.caster.state(0) == "READY" and int(pv.caster.hands[0].tier) == 2
	_inp(0, {}); _inp(1, {}); pv.test_hand_vel = null; await _secs(0.3)
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	await _held_only()
	# K: a MEGA bursting 1 m from ME launches me (up + away) — even though fire (immunity) is equipped; a normal ball doesn't
	var me = net.world.player
	if me != null:
		var head: Vector3 = me.get_pose()["head"].origin if me.has_method("get_pose") else (me as Node3D).global_position + Vector3(0, 1.6, 0)
		var kn0: int = fc.knocked; var l1: int = fc.log.size()
		fc.throw_ball(0, head + Vector3(1.0, 0.4, 0), Vector3(0, -5.0, 0), 1)
		await _secs(1.0)
		var after_normal: int = fc.knocked
		fc.throw_ball(1, head + Vector3(1.0, 0.4, 0), Vector3(0, -5.0, 0), 2)
		await _secs(1.2)
		var kl: Array = fc.log.slice(l1).filter(func(e): return e.ev == "knock")
		T["K1 a 2-hand MEGA bursting ~1 m from me LAUNCHES me (up %.2f m/s) though fire immunity is on; a normal ball doesn't" % (float(kl[0].v.y) if kl.size() > 0 else 0.0)] = after_normal == kn0 and fc.knocked == kn0 + 1 and kl.size() == 1 and float(kl[0].v.y) > 0.5 and bool(kl[0].immune)
		info.append("K %s" % [kl])
	else: info.append("K skipped: no world player")

# ---------------------------------------------------------------- H: a mega charges ONLY while the trigger is held (Zeke 11-12)
func _held_only() -> void:
	pv._fire_reset("fire"); pv.caster.cancel_all()
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	pv.test_head = BASE + Vector3(0, 0.3, 26)                    # (the headless body falls: pin the head — no dismiss pose)
	var apart := [BASE + Vector3(-0.3, 0, 26), BASE + Vector3(0.3, 0, 26)]
	var close := [BASE + Vector3(-0.025, 0, 26), BASE + Vector3(0.025, 0, 26)]
	# H1: two READY palm balls let go (resting in open palms), THEN brought together: no merge, no mega charge
	pv.test_palm = apart.duplicate()
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(1.7)
	_inp(0, {}); _inp(1, {}); await _secs(0.3)
	var both_rest: bool = pv.fire_hand.rest == [true, true]
	var k: int = pv.fire_events.size(); var l0: int = fc.log.size()
	pv.test_palm = close.duplicate(); await _secs(3.5)
	var t2: bool = int(pv.caster.hands[0].tier) >= 2 or int(pv.caster.hands[1].tier) >= 2
	T["H1 two RESTING palm balls (triggers let go) brought together: NO merge, no mega charge 3.5 s later (rest %s, merged %s, tier2 %s)" % [both_rest, pv._merged, t2]] = both_rest and not pv._merged and not ("merge" in _evs(k)) and not t2 and pv.fire_hand.rest == [true, true] and fc.log.slice(l0).filter(func(e): return e.ev == "accepted").is_empty()
	# H2: one hand regrips (held), the other still rests: still no merge; the second regrips: NOW it merges
	k = pv.fire_events.size()
	_inp(1, {"trigger": 1.0}); await _secs(1.0)
	var mixed_ok: bool = not pv._merged and not ("merge" in _evs(k)) and pv.fire_hand.rest == [true, false]
	_inp(0, {"trigger": 1.0}); await _secs(0.3)
	T["H2 one held + one resting: no merge; both held: merged (mixed %s)" % mixed_ok] = mixed_ok and pv._merged and "merge" in _evs(k)
	# H3: merged + charging, one hand lets go: it RESTS and the charge PAUSES (no fizzle, same size, still merged)
	await _secs(1.2)
	var p0: float = pv.caster.progress(0)
	k = pv.fire_events.size()
	_inp(0, {}); await _secs(2.0)
	var p1: float = pv.caster.progress(0); var p1b: float = pv.caster.progress(1)
	T["H3 one hand lets go of a CHARGING mega: it rests, the charge PAUSES (%.2f → %.2f/%.2f after 2 s), still merged, no fizzle" % [p0, p1, p1b]] = p0 > 0.3 and p0 < 0.7 and pv._merged and pv.fire_hand.rest[0] and absf(p1 - p0) < 0.04 and absf(p1b - p0) < 0.04 and pv.caster.state(0) == "FORMING" and not ("fizzle" in _evs(k))
	# H3b: regrip: the charge resumes where it paused — ready after the REMAINING time, not a new 3 s
	k = pv.fire_events.size()
	_inp(0, {"trigger": 1.0}); await _secs((1.0 - p1) * 3.0 - 0.3)
	var early: String = pv.caster.state(0)
	await _secs(0.6)
	T["H3b regrip: charge resumes from the pause — READY tier 2 after the remaining %.1f s (not before: %s)" % [(1.0 - p1) * 3.0, early]] = "regrip" in _evs(k) and early == "FORMING" and pv._merged and pv.caster.state(0) == "READY" and int(pv.caster.hands[0].tier) == 2
	# H4: a CHARGING mega, both hands let go before ready = it fizzles (never a half-formed launch, nothing stays)
	pv._fire_reset("fire"); pv.caster.cancel_all(); _inp(0, {}); _inp(1, {}); await _secs(0.2)
	pv.test_palm = close.duplicate()
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(2.5)
	k = pv.fire_events.size(); l0 = fc.log.size()
	_inp(0, {}); await _secs(0.3); _inp(1, {}); await _secs(0.3)
	T["H4 both hands let go of a mega still charging: it FIZZLES (nothing launched, both palms empty)"] = "fizzle" in _evs(k) and not pv._merged and pv.caster.state(0) == "IDLE" and pv.caster.state(1) == "IDLE" and pv.fire_hand.rest == [false, false] and fc.log.slice(l0).filter(func(e): return e.ev == "accepted").is_empty()
	pv._fire_reset("fire"); pv.caster.cancel_all(); _inp(0, {}); _inp(1, {}); pv.test_hand_vel = null; pv.test_head = null; await _secs(0.3)
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]

# ---------------------------------------------------------------- J: jets + fists
func _jets_fists() -> void:
	Fire.test_op({"op": "reset"})
	pv.test_palm = [BASE + Vector3(-0.3, 0, 40), BASE + Vector3(3.0, 0, 40)]
	var a := _crate("fp_jet_", pv.test_palm[0] + Vector3(0, 0, -1.0))
	pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	await _ready_hand(0)
	_inp(0, {"trigger": 1.0, "grip": 1.0})
	var t := 0.0
	while t < 8.0 and _state(a) != "burning":
		await _secs(0.25); t += 0.25
	T["J1 a 1-hand JET (reach %.2f m) lights a wood crate 1 m off in %.2f s (torch-strength flame points)" % [F.jet_reach(1), t]] = _state(a) == "burning" and t < 8.0
	var w := _wall(pv.test_palm[0] + Vector3(0, 0, -0.5), Vector3(2, 2, 0.1))
	await _secs(0.4)
	var reach: float = float(fc.describe().flames.get("0:0", {}).get("reach", -1.0))
	T["J2 a WALL cuts the jet (reach %.2f m < 0.5 m)" % reach] = reach > 0.0 and reach < 0.5
	w.queue_free()
	# fist: knuckles 5 cm from a crate face
	_inp(0, {"trigger": 1.0, "grip": 1.0, "by": true}); await _secs(0.1)   # (5A) the fist is a TOGGLE: grip + press Y
	_inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.05)
	var b := _crate("fp_fist_", pv.test_palm[0] + Vector3(0, 0, -0.26))
	t = 0.0
	while t < 2.0 and _state(b) != "burning":
		await _secs(0.1); t += 0.1
	T["J3 a BURNING FIST lights the crate it touches in %.1f s" % t] = _state(b) == "burning" and pv.fire_hand.mode[0] == "FIST"
	var lit_rows: Array = fc.log.filter(func(e): return e.ev == "fist_lit" and e.id == b)
	await _secs(1.0)
	T["J4 …once (no ignition/impact every tick while in contact)"] = fc.log.filter(func(e): return e.ev == "fist_lit" and e.id == b).size() == 1 and lit_rows.size() == 1
	# two jets close + aimed together = one combined jet of the 2-hand reach
	_inp(0, {"by": true}); await _secs(0.1); _inp(0, {}); await _secs(0.1)   # (5A) the fist off again
	pv.test_palm = [BASE + Vector3(-0.5, 0, 50), BASE + Vector3(0.5, 0, 50)]   # (5A: hands together while CHARGING merge into a
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(1.6)        #  mega — ready them apart, jet, then bring together)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.2)
	pv.test_palm = [BASE + Vector3(-0.03, 0, 50), BASE + Vector3(0.03, 0, 50)]; await _secs(0.4)
	var fl: Dictionary = fc.describe().flames
	T["J5 two jets 6 cm apart, aimed the same way = ONE jet, %.2f m reach (2-hand tier) %s" % [F.jet_reach(2), fl]] = fl.size() == 1 and fl.has("0:0") and int(fl["0:0"].n) == 2 and absf(float(fl["0:0"].reach) - F.jet_reach(2)) < 0.01
	pv.test_palm = [BASE + Vector3(-0.5, 0, 50), BASE + Vector3(0.5, 0, 50)]; await _secs(0.3)
	fl = fc.describe().flames
	T["J6 pulled apart = two independent 1-hand jets again"] = fl.size() == 2 and int(fl["0:0"].n) == 1 and int(fl["0:1"].n) == 1
	_inp(0, {}); _inp(1, {}); await _secs(0.3)

# ---------------------------------------------------------------- F: palm-jet flight on the real body
func _flight() -> void:
	var body = rig.get("body")
	if body == null or not body.has_method("teleport"):
		T["F0 the VR rig has a body"] = false; return
	pv.test_palm = [BASE + Vector3(-0.3, 0, 70), BASE + Vector3(0.3, 0, 70)]   # (the flames sit out at BASE; the BODY flies)
	pv.test_palm_dir = [Vector3.DOWN, Vector3.DOWN]
	var pad := _wall(BASE + Vector3(0, -2.0, 90), Vector3(6, 0.4, 6))     # a floor of our own (the spawn area may have none here)
	var ground := Transform3D(Basis(), BASE + Vector3(0, -1.8, 90))
	body.teleport(ground); body.velocity = Vector3.ZERO; await _secs(0.6)
	var settled: bool = body.on_ground
	await _ready_hand(0); _inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.3)
	var y0: float = body.global_position.y
	await _secs(1.0)
	T["F1 grounded (on_ground %s): a jet pointing down at throttle %.2f does NOT move me (Δy %.3f m) — jump first" % [settled, pv.throttle, body.global_position.y - y0]] = settled and absf(body.global_position.y - y0) < 0.05 and not pv.jet_flying and pv.fire_hand.mode[0] == "JET"
	# airborne, one jet down at full throttle: lifts (faster than gravity)
	pv.throttle = 1.0
	body.teleport(Transform3D(Basis(), ground.origin + Vector3(0, 8, 0))); body.velocity = Vector3.ZERO
	await _frames(3); var y1: float = body.global_position.y
	await _secs(0.6)
	var up1: float = body.global_position.y - y1
	T["F2 airborne: ONE jet pointing down at throttle 1 LIFTS me (+%.2f m in 0.6 s) — jet flight on" % up1] = pv.jet_flying and up1 > 0.1
	# no jet: falls
	_inp(0, {"trigger": 1.0}); body.teleport(Transform3D(Basis(), ground.origin + Vector3(0, 8, 0))); body.velocity = Vector3.ZERO
	await _frames(3); y1 = body.global_position.y; await _secs(0.6)
	var fall: float = body.global_position.y - y1
	# two jets: more lift than one
	await _ready_hand(1)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0})
	body.teleport(Transform3D(Basis(), ground.origin + Vector3(0, 8, 0))); body.velocity = Vector3.ZERO
	await _frames(3); y1 = body.global_position.y; await _secs(0.6)
	var up2: float = body.global_position.y - y1
	T["F3 two jets lift MORE than one (+%.2f vs +%.2f m); no jet = fall (%.2f m)" % [up2, up1, fall]] = up2 > up1 + 0.1 and fall < -0.5
	# throttle: left stick down for 1 s while jet-flying lowers it at the ramp; centred it stays
	var th0: float = pv.throttle
	var st := {"trigger": 1.0, "grip": 1.0, "stick": Vector2(0, -1.0)}
	_inp(0, st); await _secs(1.0)
	var th1: float = pv.throttle
	_inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.5)
	T["F4 left stick down lowers the throttle (%.2f → %.2f, ramp %.1f/s) and it STAYS when centred (%.2f)" % [th0, th1, F.THROTTLE_RATE, pv.throttle]] = th1 < th0 - 0.4 and th1 > th0 - 0.75 and is_equal_approx(pv.throttle, th1)
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	body.teleport(ground); body.velocity = Vector3.ZERO; await _frames(5)
	pad.queue_free()
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]

# ---------------------------------------------------------------- fire5a (Zeke 11-13 in VR) — --nettest=firepow_5a
## a light loose ball prop: a solid EPS foam ball (~0.1 kg; well past the flame, so it never heats), gravity off (it floats where it's put)
func _ball_prop(id: String, at: Vector3, r := 0.11, hollow := 0.0) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.shape_kind = "sphere"; p.material_name = "eps_foam"; p.size = Vector3(r, 0, 0); p.color = Color(0.9, 0.9, 0.9); p.hollow = hollow
	net.world.add_child(p); Props.register(p); p.global_position = at
	await _frames(2)
	p.gravity_scale = 0.0; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.linear_damp = 0.0
	return p

func _fire5a() -> void:
	var WS = load("res://scripts/wind_sources.gd")
	# ---- 1. LIGHT: a thrown ball carries its light with it; a burst FLASHES
	var palm := BASE + Vector3(-0.3, 0, 120)
	pv.test_palm = [palm, BASE + Vector3(0.3, 0, 120)]; pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	await _ready_hand(0); _inp(0, {})
	for f in 30:
		await _frames(1)
		if not fc.balls.is_empty(): break
	for f in 10:                                                    # (the plan is made in _process: physics 90 Hz > frames 60 Hz)
		await _frames(1)
		if not fc.light_plan_last.is_empty(): break
	var lp0: Array = fc.light_plan_last.duplicate(); var bp0: Vector3 = fc.balls.values()[0].pos if not fc.balls.is_empty() else Vector3.INF
	await _secs(0.25)
	var lp1: Array = fc.light_plan_last.duplicate(); var bp1: Vector3 = fc.balls.values()[0].pos if not fc.balls.is_empty() else Vector3.INF
	# (the plan is made in _process from the ball's data — at most one physics step behind its newest position)
	var step_m: float = F.THROW_MAX_SPEED * get_physics_process_delta_time() * 1.5
	var on_ball0: bool = lp0.size() > 0 and lp0[0].kind == "ball" and (lp0[0].at as Vector3).distance_to(bp0) <= step_m
	var on_ball1: bool = lp1.size() > 0 and lp1[0].kind == "ball" and (lp1[0].at as Vector3).distance_to(bp1) <= step_m
	T["L1 a flying fireball's light is AT the ball and TRAVELS with it (%.2f m in 0.25 s, light on the ball both times)" % bp0.distance_to(bp1)] = on_ball0 and on_ball1 and bp0.distance_to(bp1) > 1.0
	info.append("L1 plan %s → %s" % [lp0, lp1])
	await _secs(2.5)
	# a burst: a crate 2 m ahead
	var fl0: int = fc.stats.flashes
	_crate("f5_flash_", palm + Vector3(0, 0, -2.0))
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	await _ready_hand(0); _inp(0, {})
	var peak := 0.0; var t := 0.0; var flash_first := false; var max_sh := 0; var first_t := -1.0; var peak_t := 0.0
	while t < 1.5:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		var lp: Array = fc.light_plan_last
		max_sh = maxi(max_sh, lp.filter(func(l): return l.shadow).size())
		for l in lp:
			if l.kind == "flash":
				if first_t < 0.0: first_t = t
				if float(l.heat) > peak: peak = float(l.heat); peak_t = t
		if lp.size() > 0 and lp[0].kind == "flash" and lp[0].shadow: flash_first = true
	T["L2 every burst FLASHES (flashes +%d, peak heat %.1f > 2× a ball's 1.0)" % [fc.stats.flashes - fl0, peak]] = fc.stats.flashes == fl0 + 1 and peak > 2.0
	T["L3 the flash SWELLS in (peak %.2f s after it starts ≥ %.2f s — photosensitivity, never a strobe)" % [peak_t - first_t, fc.BURST_RISE_S * 0.8]] = first_t >= 0.0 and peak_t - first_t >= fc.BURST_RISE_S * 0.8
	T["L4 the flash is the strongest light + the ONE that casts shadows (at most %d shadowed at once)" % max_sh] = flash_first and max_sh <= 1
	await _secs(1.0)
	# a jet lights its surroundings: the plan holds a jet light, 40 % down the flame, while it's on
	await _ready_hand(0); _inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.3)
	var jl: Array = fc.light_plan_last.filter(func(l): return l.kind == "jet")
	var want_at: Vector3 = palm + Vector3.FORWARD * F.jet_reach(1) * 0.4
	T["L5 a flame jet lights its surroundings (a jet light %s m down the flame)" % [snappedf((jl[0].at as Vector3).distance_to(palm), 0.01) if jl.size() > 0 else -1.0]] = jl.size() == 1 and (jl[0].at as Vector3).distance_to(want_at) < 0.3
	# ---- 3. FLAME THRUST = WIND: a light ball 2.6 m down a jet (past the flame, inside its wash) is blown away; cloth gets it too
	var bw := await _ball_prop("f5_windball", palm + Vector3(0, 0, -2.6))
	var bw0: Vector3 = bw.global_position
	await _secs(1.0)
	var moved: Vector3 = bw.global_position - bw0
	var ww: Vector3 = WS.wind_at(palm + Vector3(0, 0, -2.6))
	T["W1 a jet BLOWS a light ball down its axis (%.2f m in 1 s, wind there %.1f m/s, pushes %d)" % [moved.dot(Vector3.FORWARD), ww.length(), WS.pushes]] = moved.dot(Vector3.FORWARD) > 0.1 and absf(moved.x) < 0.1 and ww.length() > 1.0
	_inp(0, {"trigger": 1.0}); await _secs(0.5)
	var w_off: Vector3 = WS.wind_at(palm + Vector3(0, 0, -2.6))
	T["W2 the wind STOPS when the jet stops (%.2f m/s)" % w_off.length()] = w_off.length() < 0.01
	Props.unregister(bw.prop_id); bw.queue_free()
	var flag = null
	for n in get_tree().get_nodes_in_group("cloth"): if str(n.name) == "Flag": flag = n
	if flag:
		var anchor: Vector3 = flag.get("_anchor")
		var i0: int = flag.impulses; var ms: Array = []
		pv.test_palm[0] = anchor + Vector3(0, 0, 1.2); pv.test_palm_dir[0] = Vector3.FORWARD
		await _ready_hand(0); _inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(1.0)
		var we: Vector3 = WS.wind_at(anchor)
		T["W3 CLOTH: the pole flag in a jet's wash feels it (wind %.1f m/s at its anchor, air impulses +%d, mean point speed %.3f m/s)" % [we.length(), flag.impulses - i0, flag.mean_speed]] = we.length() > 2.0 and flag.impulses > i0
		_inp(0, {"trigger": 1.0}); await _secs(0.3)
	else: info.append("W3 skipped: no pole flag in this world")
	pv.test_palm = [palm, BASE + Vector3(0.3, 0, 120)]; pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	# ---- 4. FLAMETHROWER IGNITES FASTER, by material: cardboard first, then wood; metal never
	Fire.max_burning = 24
	var lane := func(mat: String, x: float) -> String:
		var r: Dictionary = Fire.test_op({"op": "crates", "n": 1, "at": [palm.x + x, palm.y, palm.z - 1.0], "prefix": "f5_ig_" + mat + "_", "size": 0.3, "mat": mat})
		var id: String = r.made[0]
		Fire.test_op({"op": "pin", "prop": id, "at": [palm.x + x, palm.y, palm.z - 1.0]})
		Fire._seen = -1; Fire._scan()
		return id
	var ids := {"cardboard": lane.call("cardboard", 0.0), "wood": lane.call("wood", 3.0), "steel": lane.call("steel", 6.0)}
	pv.test_palm = [palm, palm + Vector3(3.0, 0, 0)]
	var lit_t := {}
	await _ready_hand(0); await _ready_hand(1)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0})
	t = 0.0
	while t < 5.0 and lit_t.size() < 2:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		for m in ["cardboard", "wood"]: if not lit_t.has(m) and _state(ids[m]) == "burning": lit_t[m] = t
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(0.2)
	var steel_fl: bool = Fire.E.has(ids.steel)
	pv.test_palm = [palm + Vector3(6.0, 0, 0), palm + Vector3(0.3, 0, 0)]
	_inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(3.0); _inp(0, {"trigger": 1.0}); await _secs(0.2)
	T["I1 a jet lights CARDBOARD fast (%.2f s) and WOOD slower (%.2f s; a torch needs ~3.4 s)" % [float(lit_t.get("cardboard", -1.0)), float(lit_t.get("wood", -1.0))]] = lit_t.has("cardboard") and lit_t.has("wood") and float(lit_t.cardboard) < 0.9 and float(lit_t.cardboard) < float(lit_t.wood) and float(lit_t.wood) < 3.0
	T["I2 STEEL never burns (not even fuel: %s), after 3 s in a jet" % [steel_fl]] = not steel_fl and not Fire.E.has(ids.steel)
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	pv.test_palm = [palm, BASE + Vector3(0.3, 0, 120)]
	# ---- 2. BLAST passes a THIN leg, not a thick pillar: two lanes, a tier-2 burst each, a loose wooden crate 1.2 m behind
	var space: PhysicsDirectSpaceState3D = net.world.get_world_3d().direct_space_state
	var res := {}
	for kind in ["leg", "pillar"]:
		var o: Vector3 = BASE + Vector3(30 if kind == "leg" else 40, 0, 120)
		var occ := _wall(o + Vector3(0, 0, -0.6), Vector3(0.05, 2.0, 0.05) if kind == "leg" else Vector3(1.0, 2.0, 1.0))
		var cid := _crate("f5_blast_" + kind + "_", o + Vector3(0, 0, -1.2), false, 0.3)
		var cr = Props._props[cid]
		await _frames(3)
		var c0: Vector3 = cr.global_position
		fc._burst(9000 + res.size(), {"tier": 2, "pos": o, "travel": 1.0, "id": 0, "hand": 0}, space)
		await _secs(0.3)
		res[kind] = {"moved": cr.global_position.distance_to(c0), "state": _state(cid)}
		occ.queue_free()
	T["B1 a tier-2 burst PASSES a 5 cm leg: the crate behind it is thrown (%.2f m) and lit (%s)" % [res.leg.moved, res.leg.state]] = res.leg.moved > 0.1 and res.leg.state == "burning"
	T["B2 a 1 m pillar BLOCKS it: the crate behind stays put (%.3f m) and %s" % [res.pillar.moved, res.pillar.state]] = res.pillar.moved < 0.02 and res.pillar.state == "cold"
	# ---- DK-139: a fire is never drawn away from what burns — every flammable prop's fire box within its collider; the toy boat
	# (whose liquid hull has a top_level pour-stream mesh in WORLD space on clients) — simulated here: a far top_level mesh on it
	var aud: Dictionary = Fire.test_op({"op": "box_audit"})
	T["D1 DK-139 guard: every flammable prop's fire box lies within its collider (%d props, offenders %s)" % [int(aud.n), str((aud.bad as Array).map(func(b): return b.id))]] = bool(aud.ok) and int(aud.n) > 5
	var boat = Props._props.get("float_boat")
	if boat:
		# EXACTLY what a client's liquid.gd builds on the hull: an EMPTY ArrayMesh in a top_level MeshInstance3D at the world origin
		var ghost := MeshInstance3D.new(); ghost.mesh = ArrayMesh.new(); ghost.top_level = true
		boat.get_node("Hull").add_child(ghost); ghost.global_transform = Transform3D.IDENTITY
		var old := AABB(); var first := true                          # the pre-fix rule: every MeshInstance3D merged
		for mi in boat.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null: continue
			var oab: AABB = (boat.global_transform.affine_inverse() * mi.global_transform) * mi.mesh.get_aabb()
			old = oab if first else old.merge(oab); first = false
		var ab: AABB = Fire._local_aabb(boat)
		var cen: Vector3 = boat.global_transform * ab.get_center()
		var ocen: Vector3 = boat.global_transform * old.get_center()
		for ax in [boat.global_basis.x, boat.global_basis.z]:           # (the "8 m ABOVE" question: the box is cached in the boat's
			for sg in [1.0, -1.0]:                                        #  frame — a blast that TIPS the boat rotates the offset with it)
				var xf: Transform3D = boat.global_transform; xf.basis = Basis(ax.normalized(), sg * PI * 0.5) * xf.basis
				info.append("D2 pre-fix, boat tipped 90° about %s: fire drawn %.1f m %s the boat" % ["its length" if ax == boat.global_basis.x else "its beam", absf((xf * old.get_center()).y - boat.global_position.y), "ABOVE" if (xf * old.get_center()).y > boat.global_position.y else "below"])
		info.append("D2 the pre-fix fire box of the boat on a CLIENT: size %s m, centre %.2f m from the boat at %s (world origin pulled in)" % [str(old.size.snapped(Vector3.ONE * 0.1)), ocen.distance_to(boat.global_position), str(ocen.snapped(Vector3.ONE * 0.1))])
		T["D2 DK-139: the toy boat's fire box ignores its hull's top_level stream mesh (box %s m, centre %.2f m from the boat; the old rule: %.1f m away)" % [str(ab.size.snapped(Vector3.ONE * 0.01)), cen.distance_to(boat.global_position), ocen.distance_to(boat.global_position)]] = ab.size.length() < 0.5 and cen.distance_to(boat.global_position) < 0.3
		ghost.queue_free()
	else: T["D2 DK-139: the toy boat is in the world"] = false
	# ---- 5 + 6. FLIGHT top speed per hand + a throw inherits it
	var body = rig.get("body")
	if body == null or not body.has_method("teleport"):
		T["F0 the VR rig has a body"] = false; return
	var sky := Transform3D(Basis(), BASE + Vector3(0, 10, 200))
	pv.test_palm = [BASE + Vector3(-0.3, 0, 260), BASE + Vector3(0.3, 0, 260)]
	var back := Vector3(0, -0.45, 1).normalized()                   # jets down + back: lift + forward thrust (−Z)
	pv.test_palm_dir = [back, back]
	pv.throttle = 1.0
	await _ready_hand(0)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {})
	body.teleport(sky); body.velocity = Vector3.ZERO; await _frames(2)
	var top1 := 0.0; t = 0.0
	while t < 5.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); top1 = maxf(top1, body.velocity.length())
	var cap1: float = pv.fly_cap
	await _ready_hand(1)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0})
	body.teleport(sky); body.velocity = Vector3.ZERO; await _frames(2)
	var top2 := 0.0; t = 0.0; var vig := 1.0
	while t < 4.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); top2 = maxf(top2, body.velocity.length()); vig = minf(vig, pv.vig_want)
	T["F1 ONE jet at full throttle tops out at 18 m/s (cap %.1f, reached %.1f m/s)" % [cap1, top1]] = is_equal_approx(cap1, 18.0) and top1 <= 18.05 and top1 > 15.0
	T["F2 TWO jets top out at 36 m/s (cap %.1f, reached %.1f m/s)" % [pv.fly_cap, top2]] = is_equal_approx(pv.fly_cap, 36.0) and top2 <= 36.05 and top2 > 30.0
	var vg = rig.get("vignette")
	if vg != null and vg.visible: T["F3 comfort: the vignette closes at high speed (radius asked %.2f < 0.7)" % vig] = vig < 0.7
	else: info.append("F3 vignette not visible on this rig (headless) — asked radius %.2f" % vig)
	# a throw while flying: the ball goes my speed + the throw, the server accepts it
	var bv: Vector3 = body.velocity
	pv.test_body_vel = bv
	pv.test_hand_vel = [Vector3.ZERO, bv + Vector3(0, 0, -4.0)]
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0})               # hand 1 gathers back to a READY ball
	await _secs(0.2)
	var s0: int = fc.stats.spawned; var r0: int = fc.stats.refused
	_inp(1, {})
	var sp := -1.0
	for f in 30:
		await _frames(1)
		if fc.stats.spawned > s0 or fc.stats.refused > r0:
			var bs: Array = fc.balls.values()
			sp = (bs[-1].vel as Vector3).length() if bs.size() > 0 else -2.0
			break
	info.append("V1 log %s" % [fc.log.slice(maxi(fc.log.size() - 4, 0))])
	var exp_v: Vector3 = F.throw_velocity_moving(bv + Vector3(0, 0, -4.0), bv, 1)
	T["V1 a ball thrown while flying %.1f m/s goes %.1f m/s (= throw + flight %.1f), accepted by the server" % [bv.length(), sp, exp_v.length()]] = fc.stats.spawned == s0 + 1 and fc.stats.refused == r0 and absf(sp - exp_v.length()) < 0.05 and sp > F.THROW_MAX_SPEED
	pv.test_body_vel = null
	_inp(0, {}); _inp(1, {}); await _secs(0.3)
	body.teleport(Transform3D(Basis(), BASE + Vector3(0, -1.8, 90))); body.velocity = Vector3.ZERO

## (fire5a-feel, Zeke 11-13 in VR + Discord) the controls/feel half of 5A
func _fire5a_feel() -> void:
	pv.test_body_vel = null
	var base := BASE + Vector3(20, 0, 130)          # (props past ~z 300 count as "fell out of the world")
	pv.test_palm = [base + Vector3(-0.5, 0, 0), base + Vector3(0.5, 0, 0)]; pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	_inp(0, {}); _inp(1, {}); await _secs(0.3)
	# ---- ball spawns just ABOVE the palm (palm up: above = +y by the ball's radius + 2 cm)
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	var l0: int = fc.log.size()
	await _ready_hand(0); _inp(0, {}); await _secs(0.3)
	var acc: Array = fc.log.slice(l0).filter(func(e): return e.ev == "accepted")
	var want: Vector3 = pv.test_palm[0] + Vector3.UP * (F.BALL_R[1] + F.SPAWN_ABOVE_M)
	T["A1 a fireball starts just ABOVE the palm (%.3f m off the palm, want %.3f)" % [((acc[0].at as Vector3) - pv.test_palm[0]).length() if acc.size() > 0 else -1.0, F.BALL_R[1] + F.SPAWN_ABOVE_M]] = acc.size() == 1 and (acc[0].at as Vector3).distance_to(want) < 0.005
	await _secs(3.6)
	var fz: Array = fc.log.slice(l0).filter(func(e): return e.ev == "fizzle")
	T["A2 range ×3: a ball into open air fizzles after %.2f m (%s)" % [F.RANGE_M, str(fz.map(func(e): return e.travel))]] = fz.size() == 1 and absf(float(fz[0].travel) - F.RANGE_M) < 0.05
	# ---- a DIRECT hit = a real outward push: a loose 0.3 m crate 2 m ahead, gravity off
	pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	var cid := _crate("f5f_direct_", pv.test_palm[0] + Vector3(0, 0.08, -2.0), false, 0.3)
	var cr = Props._props[cid]; await _frames(3)
	var d0: int = fc.stats.direct
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	await _ready_hand(0); _inp(0, {}); await _secs(0.6)
	var cv: Vector3 = cr.linear_velocity
	T["A3 a DIRECT hit throws the crate AWAY along the ball's flight (%.2f m/s, −z %.2f, mass %.1f kg; direct hits +%d)" % [cv.length(), -cv.z, cr.mass, fc.stats.direct - d0]] = fc.stats.direct == d0 + 1 and -cv.z > 1.0 and absf(cv.x) < absf(cv.z)
	# ---- merge at 10 in: two READY palms 0.2 m apart merge (was 4 in)
	pv.test_palm = [base + Vector3(-0.6, 0, 6), base + Vector3(0.6, 0, 6)]
	var k: int = pv.fire_events.size()
	await _ready_hand(0); await _ready_hand(1)
	pv.test_palm = [base + Vector3(-0.1, 0, 6), base + Vector3(0.1, 0, 6)]; await _secs(0.2)
	T["A4 two READY palms 0.20 m apart MERGE (10 in = %.3f m)" % F.MERGE_DIST_M] = "merge" in _evs(k)
	_inp(0, {}); _inp(1, {}); pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]; await _secs(0.3)
	# snuff whatever rests
	pv.test_palm = [base + Vector3(-0.6, -2.0, 6), base + Vector3(0.6, -2.0, 6)]; pv.test_head = base + Vector3(0, 0.5, 6); await _secs(0.8)
	pv.test_head = null
	# ---- every jet pushes: a ONE-hand jet moves a loose crate in its cone
	pv.test_palm = [base + Vector3(-0.3, 0, 12), base + Vector3(0.5, 0, 12)]; pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	var jc := _crate("f5f_jetpush_", pv.test_palm[0] + Vector3(0, 0, -1.0), false, 0.3)
	Fire.E.erase(jc)                                                   # (push only — don't let it burn away mid-test)
	var jb = Props._props[jc]; await _frames(3)
	var p0: Vector3 = jb.global_position; var jp0: int = fc.stats.jet_pushed
	await _ready_hand(0); _inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(1.5)
	T["A5 a ONE-hand jet pushes a loose crate (%.2f m along it, pushes +%d; 1 < 2 < 4 hands: %s N)" % [(jb.global_position - p0).dot(Vector3.FORWARD), fc.stats.jet_pushed - jp0, str(F.JET_PUSH_N)]] = fc.stats.jet_pushed > jp0 and (jb.global_position - p0).dot(Vector3.FORWARD) > 0.02
	# ---- the burning FIST punch knocks harder: the fist swung into a loose crate at ~4 m/s
	_inp(0, {"trigger": 1.0, "grip": 1.0, "by": true}); await _secs(0.1); _inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.1)
	var fk := _crate("f5f_fist_", base + Vector3(-0.3, 0, 16.0), false, 0.3)
	Fire.E.erase(fk)
	var fb = Props._props[fk]; await _frames(3)
	var fk0: int = fc.stats.fist_knock
	var start: Vector3 = base + Vector3(-0.3, 0, 16.8)
	var t := 0.0
	while t < 0.5:
		pv.test_palm[0] = start + Vector3(0, 0, -4.0 * t)
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	await _secs(0.2)
	T["A6 a burning-fist punch adds a knock (+%d, crate %.2f m/s)" % [fc.stats.fist_knock - fk0, fb.linear_velocity.length()]] = fc.stats.fist_knock > fk0 and fb.linear_velocity.length() > 0.3
	_inp(0, {"by": true}); await _secs(0.1); _inp(0, {}); await _secs(0.2)
	T["A7 …and the fist toggles off again (hand idle)"] = pv.fire_hand.mode[0] == "" and pv.caster.state(0) == "IDLE"

# ---------------------------------------------------------------- S: power switch + immunity
func _switch() -> void:
	T["I1 fire IMMUNITY while fire is equipped"] = pw.fire_immune(pw.my_key())
	pv.test_palm = [BASE + Vector3(-0.3, 0, 60), BASE + Vector3(0.3, 0, 60)]
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(1.6)
	_inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.2)
	var had_jet: bool = fc.flames.has("0:1")
	_inp(0, {}); await _secs(0.1)
	var flying: int = fc.balls.size()
	pw.pick("water"); await _secs(0.2)
	T["S1 switching power ends my held jet (server + rig) but the LAUNCHED ball keeps flying (%d → %d)" % [flying, fc.balls.size()]] = had_jet and not fc.flames.has("0:1") and pv.fire_hand.mode[1] == "" and flying == 1 and fc.balls.size() == 1
	T["I2 …and immunity is gone with fire"] = not pw.fire_immune(pw.my_key())
	await _secs(2.5)
	T["S2 …the launched ball still ends by range/impact on its own"] = fc.balls.is_empty()
	pv.test_hand_vel = null; _inp(0, {}); _inp(1, {})

# ---------------------------------------------------------------- online (mp/firepowmp.py)
## "Pyro" (--nettest=firepow_mp): picks fire, throws ONE legal ball, two forged throws (out of reach, too fast), streams a
## JET for 1.5 s then turns it off, starts a FIST then switches to web (the server must end the flame itself).
## "Watcher" (--nettest=firepow_watch) prints every ball / flame the server makes it draw: [fptest] SEEN {json}.
func _online_wait() -> void:
	for i in 80:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout

func _say(tag: String) -> void: print("[fptest] " + tag)

func _mp_caster() -> void:
	await _online_wait()
	var pl = net.world.player if net.world else null
	pw.pick("fire")
	for i in 40:
		if pw.mine() == "fire": break
		await get_tree().create_timer(0.1).timeout
	T["P1 the server granted fire"] = pw.mine() == "fire"
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(3.0).timeout
	var palm: Vector3 = pl.global_position + Vector3(0.3, 1.2, -0.3)
	var fwd := Vector3(0, 0.15, -1).normalized()
	_say("THROW legal"); fc.throw_ball(0, palm, fwd * 8.8, 1)
	await get_tree().create_timer(2.0).timeout
	_say("THROW far"); fc.throw_ball(1, palm + Vector3(40, 0, 0), fwd * 8.8, 1)
	await get_tree().create_timer(2.0).timeout
	_say("THROW toofast"); fc.throw_ball(1, palm, fwd * 60.0, 1)
	await get_tree().create_timer(1.0).timeout
	_say("JET on")
	for k in 15:
		fc.set_flame(1, "JET", palm, fwd, 1); await get_tree().create_timer(0.1).timeout
	_say("JET off"); fc.set_flame(1, "", palm, fwd)
	await get_tree().create_timer(1.0).timeout
	_say("FIST on")
	for k in 8:
		fc.set_flame(0, "FIST", palm, fwd, 1); await get_tree().create_timer(0.1).timeout
	_say("SWITCH web"); pw.pick("web")
	for i in 40:
		if pw.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	fc.mine[0] = "FIST"; fc._send_t[0] = 0.0
	fc._flame_up.rpc_id(1, 0, "FIST", palm, fwd, 1)                  # a forged flame after the switch: refused
	await get_tree().create_timer(1.5).timeout
	T["P2 my own throw was sent and the server echoed it back (drawn here too)"] = fc.log.filter(func(e): return e.ev == "sent").size() == 3 and fc.stats.drawn >= 1
	_say("CASTER DONE")
	for k in T: print("[fptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	await get_tree().create_timer(3.0).timeout

func _mp_watcher() -> void:
	await _online_wait()
	var t := 0.0
	var secs := float(OS.get_environment("FP_WATCH_S")) if OS.get_environment("FP_WATCH_S") != "" else 60.0
	var last := 0
	var seen_flames := {}
	while t < secs and not FileAccess.file_exists("/tmp/fp_watch_stop"):
		await get_tree().create_timer(0.1).timeout; t += 0.1
		for e in fc.log.slice(last):
			if e.ev in ["drawn", "end_burst", "end_fizzle", "flame_drawn", "coop_drawn", "coop_gone", "coop_state"]:
				var d := {"ev": e.ev, "bid": int(e.get("bid", -1)), "tier": int(e.get("tier", 0)), "mode": str(e.get("mode", "")), "who": str(net.names.get(int(e.get("id", -1)), "")),
					"cid": int(e.get("cid", 0)), "n": (e.get("members", []) as Array).size() if e.has("members") else int(e.get("n", 0)), "ready": bool(e.get("ready", false))}
				print("[fptest] SEEN ", JSON.stringify(d))
		last = fc.log.size()
		for k in fc.flames.keys():
			if not seen_flames.has(k): seen_flames[k] = true
		for k in seen_flames.keys():
			if not fc.flames.has(k): print("[fptest] SEEN ", JSON.stringify({"ev": "flame_gone", "key": k})); seen_flames.erase(k)
	print("[fptest] WATCH DONE balls_left=%d flames_left=%d" % [fc.balls.size(), fc.flames.size()])

# ---------------------------------------------------------------- CO-OP online (mp/firecoopmp.py)
## "Ann" (--nettest=firepow_coop_a) + "Bo" (--nettest=firepow_coop_b), both fire, meet at one point by the spawn and, in lockstep
## (file barriers /tmp/fcoop_*): R1 one hand each, 3.6 s, coordinated release → ONE tier-2 mega · R2 release at 1 s → fizzle,
## nothing thrown · R3 both hands each (4) for 5.9 s → ONE tier-4 mega · R4 jets side by side, aimed together → the server
## combines them · R5 Bo switches to web mid-formation → the shared cast fizzles, Ann's palm is hers again.
const COOP_P := TempleSite.AT + Vector3(0.0, 1.3, 8.0)       ## the meeting point (by the spawn: both heads well inside the 6 m cast reach)
var _coop_me := ""
func _barrier(tag: String, offers: Array) -> bool:
	var other := "b" if _coop_me == "a" else "a"
	FileAccess.open("/tmp/fcoop_%s_%s" % [_coop_me, tag], FileAccess.WRITE).store_string("1")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 90000:
		if FileAccess.file_exists("/tmp/fcoop_%s_%s" % [other, tag]): return true
		_offer_all(offers)
		await get_tree().physics_frame
	print("[fptest] info barrier %s timed out" % tag); T["CB barrier %s reached" % tag] = false
	return false

## offers: [hand, at] or [hand, at, charge (s of own-hands 2-hand charge, CARRY), held (false = resting in the open palm)]
func _offer_all(offers: Array) -> void:
	for o in offers: fc.offer_palm(int(o[0]), o[1], true, float(o[2]) if o.size() > 2 else 0.0, bool(o[3]) if o.size() > 3 else true)

## keep offering these palms for secs (every physics frame — offer_palm sends at 10 Hz)
func _offer_for(offers: Array, secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		_offer_all(offers)
		await get_tree().physics_frame

func _mp_coop(a: bool) -> void:
	_coop_me = "a" if a else "b"
	await _online_wait()
	pw.pick("fire")
	for i in 40:
		if pw.mine() == "fire": break
		await get_tree().create_timer(0.1).timeout
	T["C0 the server granted fire"] = pw.mine() == "fire"
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	var pl = net.world.player if net.world else null
	print("[fptest] info %s at %s" % [_coop_me, str(pl.global_position if pl else Vector3.ZERO)])
	var sx := -1.0 if a else 1.0
	var h0 := COOP_P + Vector3(0.04 * sx, 0, 0)
	var h1 := COOP_P + Vector3(0.04 * sx, 0.1, 0)
	var throw := Vector3(0, 2.0, -3.0)
	await _barrier("start", [])
	# R1 — two players, one hand each → ONE tier-2 mega
	_say("R1 offer")
	await _offer_for([[0, h0]], 1.0)
	T["C1 my hand is IN a shared cast (the server's word)"] = fc.my_coop(0) != 0
	var c1: Dictionary = fc.coops.get(fc.my_coop(0), {})
	T["C2 …with the other player's hand (2 members, tier 2)"] = c1.get("members", []).size() == 2 and int(c1.get("tier", 0)) == 2
	await _offer_for([[0, h0]], 2.6)
	var cr: Dictionary = fc.coops.get(fc.my_coop(0), {})
	T["C3 READY after the 3 s gate"] = bool(cr.get("ready", false))
	await _barrier("rel1", [[0, h0]])
	if not a: await get_tree().create_timer(0.1).timeout        # staggered by 0.1 s (inside the 0.3 s grace)
	fc.coop_release(0, throw)
	await get_tree().create_timer(2.5).timeout
	T["C4 the shared mega came back to me as ONE server ball (tier 2)"] = fc.log.filter(func(e): return e.ev == "drawn" and int(e.tier) == 2).size() == 1
	# R2 — released at 1 s: fizzles, nothing thrown
	await _barrier("r2", [])
	_say("R2 offer")
	await _offer_for([[0, h0]], 1.0)
	T["C5 R2 shared again"] = fc.my_coop(0) != 0
	await _barrier("rel2", [[0, h0]])
	fc.coop_release(0, throw)
	await get_tree().create_timer(2.0).timeout
	T["C6 an early (1 s) release threw NOTHING"] = fc.log.filter(func(e): return e.ev == "drawn").size() == 1 and fc.coops.is_empty()
	# R3 — four hands → ONE tier-4 mega after 5.5 s from the fourth
	await _barrier("r3", [])
	_say("R3 offer")
	await _offer_for([[0, h0], [1, h1]], 1.0)
	var c3: Dictionary = fc.coops.get(fc.my_coop(0), {})
	T["C7 four hands (both of mine + both of theirs) in ONE cast, tier 4"] = c3.get("members", []).size() == 4 and int(c3.get("tier", 0)) == 4 and fc.my_coop(0) == fc.my_coop(1)
	await _offer_for([[0, h0], [1, h1]], 3.0)
	c3 = fc.coops.get(fc.my_coop(0), {})
	T["C8 NOT ready at 4 s (the 3 s gate doesn't count for 4 hands)"] = not bool(c3.get("ready", true))
	await _offer_for([[0, h0], [1, h1]], 1.9)
	c3 = fc.coops.get(fc.my_coop(0), {})
	T["C9 READY after 5.5 s"] = bool(c3.get("ready", false))
	await _barrier("rel3", [[0, h0], [1, h1]])
	fc.coop_release(0, throw); fc.coop_release(1, throw)
	await get_tree().create_timer(2.5).timeout
	T["C10 ONE tier-4 mega launched"] = fc.log.filter(func(e): return e.ev == "drawn" and int(e.tier) == 4).size() == 1
	# R4 — jets side by side, aimed together: the server combines them
	await _barrier("r4", [])
	_say("R4 jets")
	for k in 15:
		fc.set_flame(0, "JET", COOP_P + Vector3(0.05 * sx, -0.2, 0), Vector3(0, 0, -1), 1); await get_tree().create_timer(0.1).timeout
	fc.set_flame(0, "", COOP_P, Vector3(0, 0, -1))
	await get_tree().create_timer(0.5).timeout
	# R6 — STAY IN THE PALM (Zeke 11-12): both let go with NO throwing motion → nothing launched, the shared ball stays; Ann
	# re-grips + throws → ONE tier-2 ball; both resting hands hear "spent"
	await _barrier("r6", [])
	_say("R6 offer")
	await _offer_for([[0, h0]], 3.6)
	await _barrier("rel6", [[0, h0]])
	if not a: await get_tree().create_timer(0.1).timeout
	var cid6: int = fc.my_coop(0)
	fc.coop_release(0, Vector3.ZERO)
	await _offer_for([[0, h0, 0.0, false]], 1.2)
	var d6: int = fc.log.filter(func(e): return e.ev == "drawn").size()
	T["C13 R6 both let go with no throwing motion: the shared ball STAYS (still in the cast, nothing drawn, no word of an end)"] = cid6 != 0 and fc.my_coop(0) == cid6 and d6 == 2 and fc.coop_outcome(cid6, 0) == 0
	await _barrier("g6", [[0, h0, 0.0, false]])
	if a:
		await _offer_for([[0, h0, 0.0, true]], 0.3)               # REGRIP (held again) …
		fc.coop_release(0, throw)                                 # … and let go WITH a throw
	await _offer_for([[0, h0, 0.0, false]], 2.0)
	T["C14 R6 one regrip + throw launched it: ONE more tier-2 ball, and my resting hand heard 'spent' (%d)" % fc.coop_outcome(cid6, 0)] = fc.log.filter(func(e): return e.ev == "drawn" and int(e.tier) == 2).size() == 2 and fc.coop_outcome(cid6, 0) == -1 and fc.my_coop(0) == 0
	fc.offer_palm(0, h0, false)
	# R7 — CARRY (Zeke 11-12): Ann's own 2-hand mega is 2 s in when Bo's hand joins at its SURFACE → the shared ball keeps the
	# 2 s (ready ~1 s later, not 3 s) · 3 hands = tier 2 (the 2-hand size until a 4th)
	var rr: float = lerpf(F.BALL_R[1], F.BALL_R[2], 2.0 / 3.0)
	var pa0 := COOP_P + Vector3(-(rr + 0.1), 0, 0); var pa1 := COOP_P + Vector3(rr + 0.1, 0, 0)
	var pb := COOP_P + Vector3(0, 0, -(rr + 0.12))
	await _barrier("r7", [])
	_say("R7 carry")
	if a:
		var t7 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t7 < 2000:
			var ch: float = (Time.get_ticks_msec() - t7) / 1000.0
			_offer_all([[0, pa0, ch], [1, pa1, ch]]); await get_tree().physics_frame
		await _barrier("r7b", [[0, pa0, 2.0], [1, pa1, 2.0]])
		await _offer_for([[0, pa0, 2.0], [1, pa1, 2.0]], 0.5)
	else:
		await _barrier("r7b", [])
		await _offer_for([[0, pb]], 0.5)
	var mine7: Array = [[0, pa0, 2.0], [1, pa1, 2.0]] if a else [[0, pb]]
	var c7: Dictionary = fc.coops.get(fc.my_coop(0), {})
	T["C15 R7 the friend's hand at my 2 s mega's SURFACE: ONE cast of 3 hands, tier 2 (not 4), NOT ready yet 0.5 s in"] = c7.get("members", []).size() == 3 and int(c7.get("tier", 0)) == 2 and not bool(c7.get("ready", true))
	await _offer_for(mine7, 0.9)
	c7 = fc.coops.get(fc.my_coop(0), {})
	T["C16 R7 READY ~1 s after the join (2 s carried + 1 s; fresh would need 3 s)"] = bool(c7.get("ready", false)) and int(c7.get("tier", 0)) == 2
	await _barrier("rel7", mine7)
	fc.coop_release(0, throw)
	if a: fc.coop_release(1, throw)
	await get_tree().create_timer(2.5).timeout
	T["C17 R7 ONE tier-2 ball launched by the 3 hands"] = fc.log.filter(func(e): return e.ev == "drawn" and int(e.tier) == 2).size() == 3
	for o in mine7: fc.offer_palm(int(o[0]), o[1], false)
	# R8 — HELD ONLY (Zeke 11-12): a mega charges only while every hand holds its trigger. Both palms RESTING (held=false)
	# touching: no cast · Ann holds, Bo still rests: no cast · both hold: it forms · Bo lets go 1.5 s in: the charge PAUSES
	# (not ready 3.6 s after forming) · Bo regrips: it resumes (ready ~1.5 s later)
	await _barrier("r8", [])
	_say("R8 held only")
	await _offer_for([[0, h0, 0.0, false]], 2.0)
	T["C18 R8 both palms RESTING (triggers let go) and touching for 2 s: NO shared cast"] = fc.my_coop(0) == 0 and fc.coops.is_empty()
	await _barrier("r8b", [[0, h0, 0.0, false]])
	await _offer_for([[0, h0, 0.0, a]], 1.0)                   # Ann holds, Bo rests
	T["C19 R8 one held + one resting: still NO shared cast"] = fc.my_coop(0) == 0 and fc.coops.is_empty()
	await _barrier("r8c", [[0, h0, 0.0, a]])
	await _offer_for([[0, h0]], 1.6)                            # both hold: it forms
	var cid8: int = fc.my_coop(0)
	T["C20 R8 both HELD: the shared cast forms"] = cid8 != 0
	await _barrier("r8d", [[0, h0]])
	if not a: fc.coop_release(0, Vector3.ZERO)                  # Bo lets go (no throw) 1.5 s in: it RESTS
	await _offer_for([[0, h0, 0.0, a]], 2.2)
	var c8: Dictionary = fc.coops.get(cid8, {})
	T["C21 R8 one member resting for 2.2 s: the charge PAUSED — the shared ball is NOT ready (%s)" % str(c8.get("ready", "gone"))] = not c8.is_empty() and not bool(c8.get("ready", true))
	await _barrier("r8e", [[0, h0, 0.0, a]])
	await _offer_for([[0, h0]], 2.0)                            # Bo regrips: it resumes
	c8 = fc.coops.get(cid8, {})
	T["C22 R8 regrip: the charge RESUMES — ready ~1.5 s later"] = bool(c8.get("ready", false))
	await _barrier("r8f", [[0, h0]])
	fc.offer_palm(0, h0, false)
	await get_tree().create_timer(0.8).timeout
	# R5 — Bo switches to web mid-formation: the cast fizzles, Ann's palm is hers again
	await _barrier("r5", [])
	_say("R5 offer")
	await _offer_for([[0, h0]], 1.0)
	T["C11 R5 shared"] = fc.my_coop(0) != 0
	if not a:
		pw.pick("web")
		await get_tree().create_timer(1.5).timeout
	else:
		await _offer_for([[0, h0]], 1.5)
		T["C12 the other player switched to web → the shared cast is GONE and my palm is mine (not in a cast)"] = fc.my_coop(0) == 0 and fc.coops.is_empty()
		fc.offer_palm(0, h0, false)
	await _barrier("end", [])
	_say("COOP DONE")
	for k in T: print("[fptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	await get_tree().create_timer(3.0).timeout
