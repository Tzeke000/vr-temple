extends Node
## TESTS for the WATER POWER (6C water W1, list: none) — the REAL VR rig (rig_xr + power_web_vr) with SCRIPTED controller
## tracks (test_input / test_palm / test_palm_dir / test_aim / test_head), offline + headless, through Net's self test:
##   --nettest=waterpow        make (palm UP hold) ×3, short hold / trigger→grip / flat palm grant nothing, the 10-shot cap
##                             (Zeke Q5), draw (palm DOWN aimed) from OPEN water (a tub) and from a ledger PUDDLE, nothing
##                             to draw from, the pool's body frame (yaw-smoothed), the wrist-menu gate (C5) + the B/Y hold-back
##                             (C1/C3: face_chord on), a forged make without the power refused, a puddle drying away (Q9),
##                             the ledger balanced throughout.
##                             + W3 (J1-J6, F1-F5): water JETS (trigger THEN grip) per hand, jet + make at once, the stream
##                             pushes a loose crate + credits it (W6), a wall cuts it; JET FLIGHT tops out at 8 m (one hand) /
##                             12 m (two) above the LOCAL ground, rises with a 5 m roof, comes back down off it.
##                             + W4 (S1-S7): a slow (status_fx) makes my walk 0.75× and my jet top speed 0.75×; strongest only;
##                             FROZEN = no walk / jet / make, gravity still pulls me; the thaw fades.
##                             + 7A TENTACLES (TN1-TN8, t7a-tentacles-1115): base + grip → raise → let go = a tentacle on THAT hand
##                             (free), its buttons hidden from the other casts (no jet), both hands, the tip on a wall + trigger =
##                             the private swing (no web strand), trigger up lets go, a fresh grip held 1 s = the dismiss buzz +
##                             gone + the pickup back, a power switch ends it.
##   --nettest=waterpow_mp     (mp/watermp) "Aqua": picks water, 3 legal makes, a forged 20 Hz make burst, forged draws
##   --nettest=waterpow_watch  (mp/watermp) "Watcher" / "Late": print every pool the server tells them about
##   --nettest=waterpow_tent_mp / _tent_watch  (mp/tentmp, 7A) "Aqua" casts + whips a tentacle, forges; "Watcher" sees it
## Test layouts float at BASE. Prints "[wptest] PASS|FAIL <name>" + "[wptest] info …".
const W := preload("res://scripts/water_power.gd")
const BASE := TempleSite.AT + Vector3(-14.0, 20.0, 9.0)
var net
var T := {}
var info := []
var pw
var pv
var rig
var wc
var tub
var idle := {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax": false, "by": false, "stick_click": false, "ax_touch": false, "by_touch": false}

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	await get_tree().create_timer(1.0).timeout
	pw = net.powers; wc = pw.water
	if which == "waterpow_mp": await _mp_caster(); return
	if which == "waterpow_watch": await _mp_watcher(); return
	if which == "waterpow_shot_mp": await _mp_shooter(); return          # (W2) mp/watershotmp
	if which == "waterpow_shot_watch": await _mp_shot_watcher(); return
	if which == "waterpow_8b_a": await _mp8b_a(); return                # (8B) mp/water8bmp: co-op pool + BACKWASH / parry over the net
	if which == "waterpow_8b_b": await _mp8b_b(); return
	if which == "waterpow_tent_mp": await _mp_tentacler(); return        # (7A tentacles) mp/tentmp
	if which == "waterpow_tent_watch": await _mp_tent_watcher(); return
	pw.set_flight(false); pw.pick("water")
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
	pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	pv.test_aim = [Vector3.FORWARD, Vector3.FORWARD]
	pv.test_head = BASE + Vector3(0, 0.5, 0.3)
	pv.test_head_fwd = Vector3.FORWARD
	tub = Node3D.new(); tub.set_script(load("res://scripts/water_tub.gd")); tub.name = "WaterPowTub"
	net.world.add_child(tub); tub.global_position = BASE + Vector3(0, -1.2, 0)
	await _frames(3)
	# WP_STAGES=ice,steam (env) runs only those stages — for a quick look at one stage; the suite runs them all
	var only: PackedStringArray = OS.get_environment("WP_STAGES").split(",", false)
	for sname in ["make", "draw", "frame_and_gates", "dry", "shots", "jets", "flight", "status", "ice", "steam", "blizzard", "skate", "tentacles"]:
		if not only.is_empty() and not (sname in only): continue
		print("[wptest] info stage _%s t=%d" % [sname, Time.get_ticks_msec()])
		# (tf7b-1116) every stage starts with an EMPTY event log: the log is capped at 200, and a stage's `e0 = water_events.size()`
		# saturated at 200 in the full run ⇒ every _evs(e0) slice was [] (SK21–SK23 red only there). GUARD: no stage may fill it.
		pv.water_events.clear(); var drop0: int = int(pv.water_events_dropped)
		await call("_" + sname)
		T["XE the event log never filled during stage %s (dropped %d) — slices from a saved size() stay valid" % [sname, int(pv.water_events_dropped) - drop0]] = int(pv.water_events_dropped) == drop0
	for line in info: print("[wptest] info ", line)
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	# (tf7a-1116) the rig may already be gone (a stage swaps/frees it — t7a's tentacles): freeing a freed instance raised a SCRIPT
	# ERROR after every result and the process aborted (rc 134) on its way out
	for nd in [tub, rig]: if is_instance_valid(nd): nd.queue_free()

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _inp(i: int, d: Dictionary) -> void:
	var x: Dictionary = idle.duplicate(); x.merge(d, true); pv.test_input[i] = x

func _evs(from: int) -> Array: return pv.water_events.slice(from).map(func(e): return e.ev)
func _me() -> int: return pw.my_key()
func _empty_pool() -> void:
	wc.ledger.consume_pool(_me(), 100.0); wc._send_pool(_me()); wc.ledger._last.clear()

## one trigger hold on hand i for `s` seconds (+ optional grip from `grip_at`), then let go
func _hold(i: int, s: float, grip_at := -1.0) -> void:
	var t := 0.0
	while t < s:
		_inp(i, {"trigger": 1.0, "grip": 1.0 if grip_at >= 0.0 and t >= grip_at else 0.0})
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	_inp(i, {}); await _secs(0.15)

func _make() -> void:
	T["R0 water picked; the power arbiter holds B/Y back for the chord (face_chord)"] = pw.mine() == "water" and pv.arb.hold_back and pv.arb.chords
	_empty_pool()
	var e0: int = pv.water_events.size()
	for k in 3: await _hold(0, 0.9)
	T["R1 palm UP + hold 0.9 s, three times = 3 u in MY pool (the server's word), 3 'gen' events"] = is_equal_approx(wc.my_pool(), 3.0) and _evs(e0).count("gen") == 3
	info.append("R1 pool %.2f events %s" % [wc.my_pool(), str(_evs(e0))])
	e0 = pv.water_events.size()
	await _hold(1, 0.4)
	await _hold(1, 1.0, 0.2)                                     # trigger → grip = a JET hold (C7)
	pv.test_palm_dir = [Vector3.UP, Vector3.RIGHT]                # a flat (sideways) palm
	await _hold(1, 1.0)
	pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	var ev2: Array = _evs(e0)                                      # (W3) the trigger→grip hold IS a jet now: jet_on/off, never a make
	T["R2 a 0.4 s hold, a trigger→grip hold (= a JET since W3) and a flat palm grant nothing (still 3 u) %s" % str(ev2)] = is_equal_approx(wc.my_pool(), 3.0) \
		and ev2.filter(func(e): return not (e in ["jet_on", "jet_off", "flight_on", "flight_off"])).is_empty() and ev2.has("jet_on")
	for k in 5:
		await _hold(0, 0.7); await _hold(1, 0.7)
	T["R3 the pool stops at 10 u (Zeke Q5: a full pool = 10 shots); a make into a full pool = 'full', no ask"] = is_equal_approx(wc.my_pool(), 10.0) and _evs(e0).count("full") >= 2 and _evs(e0).count("gen") == 7
	info.append("R3 pool %.2f events %s" % [wc.my_pool(), str(_evs(e0))])
	T["R4 the ledger balances (held == generated + drawn − sinks)"] = wc.ledger.balanced()

func _draw() -> void:
	_empty_pool()
	pv.test_palm_dir = [Vector3.DOWN, Vector3.DOWN]
	pv.test_aim = [Vector3(0, -1, -0.2).normalized(), Vector3(0, -1, -0.2).normalized()]
	var e0: int = pv.water_events.size()
	var g0: int = wc.log.size()
	await _hold(0, 0.9)
	var gr: Array = wc.log.slice(g0).filter(func(e): return e.ev == "granted" and e.kind == "draw")
	T["D1 palm DOWN aimed at the tub below + hold = DRAW 1 u from OPEN water (src −1)"] = is_equal_approx(wc.my_pool(), 1.0) and _evs(e0) == ["draw"] and gr.size() == 1 and int(gr[0].src) == -1
	info.append("D1 pool %.2f events %s log %s" % [wc.my_pool(), str(_evs(e0)), str(wc.log.slice(g0))])
	e0 = pv.water_events.size()
	var keep: Array = pv.test_palm.duplicate()
	pv.test_palm = [BASE + Vector3(8, 0, 0), keep[1]]            # nowhere near any water
	await _hold(0, 0.9)
	T["D2 aimed at nothing = 'draw_none', the pool unchanged"] = _evs(e0) == ["draw_none"] and is_equal_approx(wc.my_pool(), 1.0)
	pv.test_palm = keep
	# a ledger puddle 2 m out on the right
	var pud_at := BASE + Vector3(2.3, -1.0, 0)
	for k in 3: wc.ledger.generate(_me())
	var pid: int = wc.spill_pool(_me(), 3.0, pud_at)
	pv.test_palm = [keep[0], BASE + Vector3(0.3, 0, 0)]
	pv.test_aim = [Vector3.FORWARD, (pud_at - pv.test_palm[1]).normalized()]
	pv.test_palm_dir = [Vector3.DOWN, Vector3(0.3, -1, 0).normalized()]
	e0 = pv.water_events.size(); g0 = wc.log.size()
	var before: float = wc.my_pool()
	await _hold(1, 0.9)
	gr = wc.log.slice(g0).filter(func(e): return e.ev == "granted" and e.kind == "draw")
	T["D3 aimed at a PUDDLE = draw 1 u FROM it (it drops 3 → 2; my pool +1)"] = pid > 0 and gr.size() == 1 and int(gr[0].src) == pid and is_equal_approx(wc.my_pool(), before + 1.0) and is_equal_approx(float(wc.puddles[pid].u), 2.0)
	info.append("D3 pid %d pool %.2f→%.2f puddle %s events %s" % [pid, before, wc.my_pool(), str(wc.puddles.get(pid)), str(_evs(e0))])
	# forged asks straight into the server path
	var r0: int = wc.stats.refused
	wc._server_draw(_me(), 0, -1, BASE + Vector3(40, 0, 0))
	wc._server_draw(_me(), 0, -1, BASE + Vector3(2, 0, 0))
	wc._server_draw(_me(), 0, 999, BASE)
	var whys: Array = wc.log.slice(-3).map(func(e): return str(e.get("why", "")))
	T["D4 forged draws are refused: out of reach, no water there, no such puddle"] = wc.stats.refused - r0 == 3 and whys[0].begins_with("out of reach") and whys[1] == "no water there" and whys[2] == "no such puddle"
	info.append("D4 %s" % str(whys))
	T["D5 the ledger still balances"] = wc.ledger.balanced()
	# a CONTAINER (liquid.gd) on the left: a frozen 4 L bucket
	var body := RigidBody3D.new(); body.freeze = true; body.gravity_scale = 0.0; body.name = "WaterPowBucket"
	net.world.add_child(body); body.global_position = BASE + Vector3(-1.8, -0.8, 0)
	var lq := Node3D.new(); lq.set_script(load("res://scripts/liquid.gd")); lq.set("radius", 0.15); lq.set("height", 0.3); body.add_child(lq)
	await _frames(2)
	lq.id = "wtest_bucket"; lq.volume = 0.004
	pv.test_palm = keep
	pv.test_aim = [((body.global_position - keep[0]) as Vector3).normalized(), Vector3.FORWARD]
	pv.test_palm_dir = [Vector3.DOWN, Vector3.UP]
	before = wc.my_pool(); e0 = pv.water_events.size(); g0 = wc.log.size()
	await _hold(0, 0.9)
	gr = wc.log.slice(g0).filter(func(e): return e.ev == "granted" and e.kind == "draw")
	T["D6 aimed at a CONTAINER (a 4 L bucket) = 1 u out of it through Water (bucket 4 → 3 L, pool +1)"] = gr.size() == 1 and int(gr[0].src) == -2 and absf(float(lq.volume) - 0.003) < 1e-6 and is_equal_approx(wc.my_pool(), before + 1.0)
	info.append("D6 bucket %.4f m3 pool %.2f→%.2f log %s" % [float(lq.volume), before, wc.my_pool(), str(wc.log.slice(g0))])
	lq.volume = 0.0004                                             # 0.4 L left: a draw takes just that
	before = wc.my_pool(); wc.ledger._last.clear()
	await _hold(0, 0.9)
	T["D7 a nearly-empty container gives what it has (0.4 u), then it's empty (no source there any more)"] = absf(wc.my_pool() - before - 0.4) < 1e-4 and float(lq.volume) <= 1e-9
	lq.sealed = true; lq.volume = 0.002
	var r1: int = wc.stats.refused
	wc._server_draw_lq(_me(), 0, "wtest_bucket")
	T["D8 a SEALED container is refused"] = wc.stats.refused == r1 + 1 and str(wc.log.back().get("why", "")) == "sealed"
	body.queue_free()
	T["D9 the ledger balances with container draws booked as outside water"] = wc.ledger.balanced()
	pv.test_palm = keep; pv.test_palm_dir = [Vector3.UP, Vector3.UP]; pv.test_aim = [Vector3.FORWARD, Vector3.FORWARD]

func _frame_and_gates() -> void:
	pv.test_head_fwd = Vector3.FORWARD
	await _secs(1.5)
	var f0: Vector3 = wc._my_frame.fwd
	pv.test_head_fwd = Vector3.RIGHT
	await _frames(3)
	var f1: Vector3 = wc._my_frame.fwd
	await _secs(2.0)
	var f2: Vector3 = wc._my_frame.fwd
	pv.test_head_fwd = Vector3.FORWARD
	# (tf7b-1116) 7A (add3ff4, plan: "Floating pool: anchored to the head incl. pitch (low in view, HUD-like)"): the pool's FRAME
	# is the HEAD, every tick — only its drawn LOOK lags/sloshes (pool_centre_view + the spring follower). Pre-7A it followed the
	# BODY yaw, where a 3-tick glance barely swung it; that was F1's old check.
	T["F1 the pool's frame is MY HEAD (7A): a 3-tick glance turns it with the head (%.1f°), it stays round (%.1f°)" % [rad_to_deg(f1.angle_to(Vector3.RIGHT)), rad_to_deg(f2.angle_to(Vector3.RIGHT))]] = (wc._my_frame.head as Vector3).is_equal_approx(pv.test_head) and rad_to_deg(f0.angle_to(Vector3.FORWARD)) < 2.0 and rad_to_deg(f1.angle_to(Vector3.RIGHT)) < 3.0 and rad_to_deg(f2.angle_to(Vector3.RIGHT)) < 3.0
	info.append("F1 %s %s %s" % [str(f0), str(f1), str(f2)])
	_inp(0, {"trigger": 1.0}); await _frames(4)
	var blocked: bool = pv.wrist_menu_blocked()
	_inp(0, {}); await _secs(0.6)
	T["F2 (C5) the wrist menu's dwell is blocked while the left trigger is held for water, free again after"] = blocked and not pv.wrist_menu_blocked()
	_inp(1, {"by": true}); await _frames(2)
	var held: bool = pv.power_takes_by(1)
	_inp(1, {}); await _secs(0.2)
	T["F3 (C1/C3) a single B under water is held back for the chord (the mic triple-tap never counts it)"] = held
	_inp(0, {"by": true}); _inp(1, {"by": true}); await _frames(3)
	var chord_now: bool = pv.arb.chord_lock
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	T["F4 B + Y together under water = the CHORD (W8's skating toggle hooks here)"] = chord_now
	info.append("F4 chord_lock %s" % str(chord_now))
	# a forged make without the power
	pw.pick("fire"); await _frames(3)
	var r0: int = wc.stats.refused
	wc._server_gen(_me(), 0)
	T["F5 a make asked for without the water power is refused ('doesn't have water')"] = wc.stats.refused == r0 + 1 and str(wc.log.back().get("why", "")) == "doesn't have water"
	pw.pick("water"); await _frames(3)

func _dry() -> void:
	var pid: int = -1
	for k in 2: wc.ledger.generate(_me())
	pid = wc.spill_pool(_me(), 2.0, BASE + Vector3(-3, -1, 0))
	var d0: int = wc.stats.dried
	var p: Dictionary = wc.ledger.puddles[pid]
	p.idle = W.PUDDLE_DRY_S + 1.0; p.drying = true; p.u0 = 2.0 * W.PUDDLE_DRY_FADE_S   # well past its time: gone in ~1 s
	await _secs(2.0)
	T["Y1 (Q9) an unclaimed puddle dries away: gone from the ledger AND from my copy, the dried water booked"] = not wc.ledger.puddles.has(pid) and not wc.puddles.has(pid) and wc.stats.dried > d0 and wc.ledger.balanced()
	info.append("Y1 ledger %s" % str(wc.describe().ledger))

# ---------------------------------------------------------------- W2: punch shots, dump, scoop (6C water W2)
func _set_pool(u: float) -> void:
	wc.ledger.consume_pool(_me(), 100.0); wc.ledger.generate(_me(), u); wc._send_pool(_me())

func _pc() -> Vector3: return W.pool_centre_view(pv.test_head, pv._look_fwd, wc.my_pool())   # (7A) head-anchored, pitch included

## make hand i a FIST: grip first, then the trigger (arb order GRIP_THEN_TRIG), the palm held at `away` (outside the pool)
func _fist(i: int, away: Vector3) -> void:
	var pal: Array = pv.test_palm; pal[i] = away; pv.test_palm = pal
	_inp(i, {"grip": 1.0}); await _frames(3)
	_inp(i, {"grip": 1.0, "trigger": 1.0}); await _frames(4)

func _unfist(i: int) -> void:
	_inp(i, {}); await _secs(0.2)

## one punch of fist(s) `hands` INTO the pool at `mps` along `fwd`: one frame outside, then inside (the entering frame), then out
func _punch(hands: Array, mps: float, fwd := Vector3.FORWARD) -> void:
	var c := _pc()
	var pal: Array = pv.test_palm; var hv := [Vector3.ZERO, Vector3.ZERO]; var ff := [fwd, fwd]
	for i in hands: pal[i] = c + Vector3(0.0 if hands.size() == 1 else (-0.03 if i == 0 else 0.03), 0, 0.5); hv[i] = fwd.normalized() * mps
	pv.test_palm = pal; pv.test_hand_vel = hv; pv.test_fist_fwd = ff
	await _frames(2)
	pal = pv.test_palm.duplicate()
	for i in hands: pal[i] = c + Vector3(0.0 if hands.size() == 1 else (-0.03 if i == 0 else 0.03), 0, 0)
	pv.test_palm = pal
	await _frames(2)
	pal = pv.test_palm.duplicate()
	for i in hands: pal[i] = c + Vector3(0, 0, 0.5)
	pv.test_palm = pal; pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	await _frames(2)

func _granted(kind: String, from: int) -> Array:
	return wc.log.slice(from).filter(func(e): return e.ev == "granted" and e.kind == kind)

func _wait_landed(s := 3.0) -> void:
	var t := 0.0
	while t < s and not wc.parcels.is_empty():
		await get_tree().physics_frame; t += get_physics_process_delta_time()

func _shots() -> void:
	# a floor ahead + below (the layouts float): splashes land on it as puddles
	var floor := StaticBody3D.new(); floor.collision_layer = 1
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(40, 0.2, 60); cs.shape = bx; floor.add_child(cs)
	net.world.add_child(floor); floor.global_position = BASE + Vector3(0, -1.7, -25)
	tub.queue_free(); await _frames(3)
	pv.test_palm_dir = [Vector3.RIGHT, Vector3.RIGHT]          # flat palms: no make/draw pose in the way
	_set_pool(10.0)
	var l0: int = wc.log.size()
	var away := _pc() + Vector3(0, 0, 0.5)
	await _fist(1, away)
	T["R5a grip THEN trigger = a FIST (arb order GRIP_THEN_TRIG)"] = str(pv.arb.order[1]) == "GRIP_THEN_TRIG"
	await _punch([1], 5.0)
	await _frames(2)
	var g := _granted("shot", l0)
	T["R5 one fist punched INTO the pool at 5 m/s = ONE shot of 1 u at 20 m/s (punch × 4); pool 10 → 9"] = g.size() == 1 and is_equal_approx(float(g[0].u), 1.0) and absf(float(g[0].speed) - 20.0) < 0.05 and is_equal_approx(wc.my_pool(), 9.0)
	info.append("R5 granted %s pool %.2f" % [str(g), wc.my_pool()])
	# the arc: the flying parcel against ½gt²
	var worst := -1.0
	for i in 20:
		await get_tree().physics_frame
		for k in wc.parcels:
			var b: Dictionary = wc.parcels[k]
			worst = maxf(worst, (b.pos as Vector3).distance_to(W.arc_pos(b.p0, b.v0, float(b.t))))
	T["R5b (Q6) the shot ARCS: its flight matches p0 + v0·t + ½gt² (≤ 2 mm)"] = worst >= 0.0 and worst < 0.002
	info.append("R5b worst %.5f m" % worst)
	await _wait_landed()
	var spl: Array = wc.log.slice(l0).filter(func(e): return e.ev == "splash")
	T["R5c it splashes ON the floor into a reclaimable 1 u puddle; the ledger balances"] = spl.size() == 1 and is_equal_approx(float(spl[0].u), 1.0) and wc.ledger.puddles.has(int(spl[0].pid)) and absf((spl[0].at as Vector3).y - (BASE.y - 1.6)) < 0.05 and wc.ledger.balanced()
	info.append("R5c %s" % str(spl))
	var first_pid: int = int(spl[0].pid) if spl.size() > 0 else -1
	# a FAST punch: fast shot (no slow cap)
	l0 = wc.log.size()
	await _punch([1], 10.0)
	g = _granted("shot", l0)
	T["R6 (Q6) a FAST punch (10 m/s) launches FAST: 40 m/s"] = g.size() == 1 and absf(float(g[0].speed) - 40.0) < 0.05
	await _wait_landed()
	# rapid fire: 5 punches in 1 s
	_set_pool(10.0); wc._shot_last.clear()
	l0 = wc.log.size()
	var t0 := Time.get_ticks_msec()
	for k in 5:
		await _punch([1], 4.0)
		await _secs(0.1)
	var dt := (Time.get_ticks_msec() - t0) / 1000.0
	g = _granted("shot", l0)
	T["R7 rapid fire: 5 punches in ~1 s = 5 shots; pool 10 → 5"] = g.size() == 5 and is_equal_approx(wc.my_pool(), 5.0)
	info.append("R7 %d shots in %.2f s pool %.2f" % [g.size(), dt, wc.my_pool()])
	await _wait_landed()
	# the partial last shot
	_set_pool(0.4)
	l0 = wc.log.size()
	await _secs(0.2)
	await _punch([1], 4.0)
	await _secs(0.2)
	var e0: int = pv.water_events.size()
	await _punch([1], 4.0)
	g = _granted("shot", l0)
	T["R8 a partial last shot takes the 0.4 u left; the pool is EMPTY; the next punch = 'empty', no ask"] = g.size() == 1 and is_equal_approx(float(g[0].u), 0.4) and wc.my_pool() == 0.0 and _evs(e0).has("empty")
	info.append("R8 %s events %s" % [str(g), str(_evs(e0))])
	await _unfist(1); await _wait_landed()
	# the DUMP: both fists in together
	_set_pool(8.0); wc._shot_last.clear()
	var pud_before: float = _pud_total()
	l0 = wc.log.size()
	await _fist(0, _pc() + Vector3(-0.1, 0, 0.5)); await _fist(1, _pc() + Vector3(0.1, 0, 0.5))
	await _punch([0, 1], 4.0, Vector3(0, -0.4, -1))
	await _frames(2)
	var dmp := _granted("dump", l0)
	T["R9 both fists in together = ONE dump of the WHOLE pool (8 u), no single shots; pool → 0"] = dmp.size() == 1 and is_equal_approx(float(dmp[0].u), 8.0) and _granted("shot", l0).is_empty() and wc.my_pool() == 0.0
	await _wait_landed()
	T["R9b the missed dump's whole 8 u is in puddles; the ledger balances"] = absf(_pud_total() - pud_before - 8.0) < 1e-3 and wc.ledger.balanced()
	info.append("R9 %s puddles +%.3f" % [str(dmp), _pud_total() - pud_before])
	await _unfist(0); await _unfist(1)
	# SCOOP + throw
	_set_pool(3.0); wc.ledger._last.clear()
	l0 = wc.log.size()
	var pal: Array = pv.test_palm; pal[0] = _pc(); pv.test_palm = pal
	await _frames(2)
	_inp(0, {"grip": 1.0}); await _frames(4)
	T["R10 grip with the palm IN the pool = a scoop: 0.5 u in my palm, pool 3 → 2.5"] = is_equal_approx(wc.my_palm(0), 0.5) and is_equal_approx(wc.my_pool(), 2.5)
	pv.test_hand_vel = [Vector3(0, 2.0, -5.0), Vector3.ZERO]
	_inp(0, {}); await _frames(3)
	pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	var th := _granted("throw", l0)
	T["R10b letting go WITH a throw = a thrown parcel of 0.5 u; the palm is empty"] = th.size() == 1 and is_equal_approx(float(th[0].u), 0.5) and wc.my_palm(0) == 0.0
	await _wait_landed()
	var sp2: Array = wc.log.slice(l0).filter(func(e): return e.ev == "splash")
	T["R10c the thrown scoop lands as a puddle; balanced"] = sp2.size() == 1 and wc.ledger.puddles.has(int(sp2[0].pid)) and wc.ledger.balanced()
	# a scoop let go slowly in the pool goes back
	l0 = wc.log.size()
	pal = pv.test_palm; pal[0] = _pc(); pv.test_palm = pal
	await _secs(0.6)
	_inp(0, {"grip": 1.0}); await _frames(4)
	var mid: float = wc.my_pool()
	_inp(0, {}); await _frames(4)
	T["R11 a scoop let go slowly inside the pool goes BACK (2.0 while held → 2.5)"] = is_equal_approx(mid, 2.0) and is_equal_approx(wc.my_pool(), 2.5) and wc.log.slice(l0).any(func(e): return e.ev == "returned")
	# redraw from the first shot's puddle (palm DOWN aimed at it)
	if sp2.size() > 0: first_pid = int(sp2[0].pid)
	if wc.ledger.puddles.has(first_pid):
		var head0 = pv.test_head
		pv.test_head = (wc.ledger.puddles[first_pid].at as Vector3) + Vector3(0, 1.7, 1.8)   # walk up to it (draw reach 6 m)
		var hand_at: Vector3 = wc.ledger.puddles[first_pid].at + Vector3(0, 1.1, 1.3)
		pal = pv.test_palm; pal[1] = hand_at; pv.test_palm = pal
		pv.test_palm_dir = [Vector3.RIGHT, Vector3.DOWN]
		pv.test_aim = [Vector3.FORWARD, ((wc.ledger.puddles[first_pid].at as Vector3) - hand_at).normalized()]
		var before: float = wc.my_pool()
		var pt0 := _pud_total()
		wc.ledger._last.clear()
		await _hold(1, 0.9)
		T["R12 redraw: palm DOWN aimed at a shot's puddle draws it back into my pool"] = wc.my_pool() > before + 0.4 and absf((pt0 - _pud_total()) - (wc.my_pool() - before)) < 1e-3 and wc.log.slice(-4).any(func(e): return e.ev == "granted" and e.kind == "draw" and int(e.src) >= 0)
		info.append("R12 pool %.2f → %.2f evs %s log %s" % [before, wc.my_pool(), str(_evs(maxi(pv.water_events.size() - 3, 0))), str(wc.log.slice(-3))])
		pv.test_head = head0; await _frames(2)
		pv.test_palm_dir = [Vector3.RIGHT, Vector3.RIGHT]; pv.test_aim = [Vector3.FORWARD, Vector3.FORWARD]
	else: T["R12 redraw: palm DOWN aimed at a shot's puddle draws it back into my pool"] = false
	# a shot hitting a loose crate pushes it with the shot's momentum
	_set_pool(5.0); wc._shot_last.clear()
	var crate := RigidBody3D.new(); crate.collision_layer = 1 << 2; crate.mass = 3.0; crate.gravity_scale = 0.0
	var cc := CollisionShape3D.new(); var cb := BoxShape3D.new(); cb.size = Vector3(0.4, 0.4, 0.4); cc.shape = cb; crate.add_child(cc)
	net.world.add_child(crate); crate.global_position = _pc() + Vector3(0, 0, -2.5)
	await _frames(3)
	l0 = wc.log.size()
	await _fist(1, _pc() + Vector3(0, 0, 0.5))
	await _punch([1], 5.0)
	await _secs(0.4)
	var ph: Array = wc.log.slice(l0).filter(func(e): return e.ev == "prop_hit")
	T["R13 a 1 u shot at 20 m/s hits a 3 kg crate: 20 N·s ⇒ it moves off at ~6.7 m/s"] = ph.size() == 1 and crate.linear_velocity.length() > 4.0 and crate.linear_velocity.length() < 8.0
	info.append("R13 %s crate v %.2f" % [str(ph), crate.linear_velocity.length()])
	await _unfist(1); await _wait_landed()
	T["R14 the ledger balances after every shot, dump, scoop, splash and redraw"] = wc.ledger.balanced()
	info.append("R14 %s" % str(wc.describe().ledger))
	crate.queue_free(); floor.queue_free()

func _pud_total() -> float:
	var s := 0.0
	for pid in wc.ledger.puddles: s += float(wc.ledger.puddles[pid].u)
	return s

# ---------------------------------------------------------------- multiplayer (mp/watermp)
func _online_wait() -> void:
	for i in 80:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout

func _say(tag: String) -> void: print("[wptest] " + tag)

func _mp_caster() -> void:
	await _online_wait()
	pw.pick("water")
	for i in 40:
		if pw.mine() == "water": break
		await get_tree().create_timer(0.1).timeout
	T["P1 the server granted water"] = pw.mine() == "water"
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(2.0).timeout
	_say("MAKE legal x3")
	for k in 3:
		wc.gen(0); await get_tree().create_timer(0.8).timeout
	await get_tree().create_timer(1.0).timeout
	T["P2 my pool (the server's word, sent back) = 3 u after 3 legal makes"] = is_equal_approx(wc.my_pool(), 3.0)
	_say("MAKE forged 20 Hz x40")
	for k in 40:
		wc._gen_up.rpc_id(1, 1); await get_tree().create_timer(0.05).timeout
	await get_tree().create_timer(1.0).timeout
	var after_burst: float = wc.my_pool()
	T["P3 a forged 20 Hz make burst for 2 s adds at most 5 u (pacing), never 40"] = after_burst <= 3.0 + 5.0 + 1e-3 and after_burst >= 3.0
	_say("DRAW forged far"); wc.draw(0, -1, Vector3(400, 0, 400))
	await get_tree().create_timer(0.8).timeout
	_say("DRAW forged puddle"); wc.draw(0, 777, Vector3.ZERO)
	await get_tree().create_timer(0.8).timeout
	_say("SWITCH web"); pw.pick("web")
	for i in 40:
		if pw.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.6).timeout
	wc._gen_up.rpc_id(1, 0)                                      # a forged make after the switch: refused
	await get_tree().create_timer(1.5).timeout
	T["P4 my pool did not change after the forged draws / the forged make without the power"] = is_equal_approx(wc.my_pool(), after_burst)
	_say("POOL %.3f" % wc.my_pool())
	_say("CASTER DONE")
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for i in 1200:                                               # stay online till the watchers sampled my pool (then I LEAVE:
		if FileAccess.file_exists("/tmp/wp_caster_stop"): break  #  the server spills it as a puddle — W5)
		await get_tree().create_timer(0.1).timeout
	_say("CASTER LEAVING")

func _mp_watcher() -> void:
	await _online_wait()
	var t := 0.0
	var secs := float(OS.get_environment("WP_WATCH_S")) if OS.get_environment("WP_WATCH_S") != "" else 60.0
	var last := 0
	var said := false
	while t < secs and not FileAccess.file_exists("/tmp/wp_watch_stop"):
		await get_tree().create_timer(0.1).timeout; t += 0.1
		for e in wc.log.slice(last):
			if e.ev == "pool": print("[wptest] SEEN ", JSON.stringify({"who": str(net.names.get(int(e.id), "")), "u": float(e.u)}))
		last = wc.log.size()
		if not said and FileAccess.file_exists("/tmp/wp_final"):
			said = true
			for id in wc.pools: print("[wptest] FINAL ", JSON.stringify({"who": str(net.names.get(int(id), "")), "u": snappedf(float(wc.pools[id]), 0.001)}))
			print("[wptest] FINAL_DONE")
	var pud := []
	for pid in wc.puddles: pud.append(snappedf(float(wc.puddles[pid].u), 0.001))
	print("[wptest] END ", JSON.stringify({"pools": wc.pools.size(), "puddles": pud}))
	print("[wptest] WATCH DONE")

# ---------------------------------------------------------------- (W2) mp/watershotmp: "Aqua" shoots, "Watcher" sees + is hit
func _mypose() -> Dictionary:
	var p = net.world.player if net.world else null
	return p.get_pose() if p and p.has_method("get_pose") else {}

func _wait_pool(u: float, s := 3.0) -> bool:
	var t := 0.0
	while t < s:
		if absf(wc.my_pool() - u) < 1e-3: return true
		await get_tree().create_timer(0.1).timeout; t += 0.1
	return false

func _mp_shooter() -> void:
	await _online_wait()
	pw.pick("water")
	for i in 40:
		if pw.mine() == "water": break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	var wid := -1
	for i in 100:
		for id in net.names: if str(net.names[id]) == "Watcher": wid = int(id)
		if wid >= 0: break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.5).timeout
	for k in 4:
		wc.gen(0); await get_tree().create_timer(0.8).timeout
	T["M0 4 legal makes = 4 u"] = await _wait_pool(4.0)
	var pose := _mypose()
	var head: Transform3D = pose.get("head", Transform3D())
	var hand: Vector3 = (pose.get("right", Transform3D()) as Transform3D).origin
	var fwd := -head.basis.z; fwd.y = 0.0; fwd = fwd.normalized() if fwd.length() > 1e-3 else Vector3.FORWARD
	_say("POSE head %s hand %s pool_c %s" % [str(head.origin), str(hand), str(W.pool_centre(head.origin, fwd, 4.0))])
	_say("SHOT forged far"); wc.shoot(1, hand + Vector3(30, 0, 0), fwd, 4.0)
	await get_tree().create_timer(0.4).timeout
	_say("SHOT forged too fast"); wc.shoot(1, hand, fwd, 60.0)
	await get_tree().create_timer(0.4).timeout
	T["M1a the forged shots (far away / a 60 m/s punch) took nothing"] = absf(wc.my_pool() - 4.0) < 1e-3
	# a LEGAL shot, aimed down ahead so it lands close
	var l0: int = wc.log.size()
	_say("SHOT legal")
	wc.shoot(1, hand, (fwd + Vector3(0, -0.8, 0)).normalized(), 2.0)
	T["M1 a legal shot: my pool 4 → 3 (the server's word)"] = await _wait_pool(3.0)
	var pid := -1
	for i in 40:
		await get_tree().create_timer(0.1).timeout
		for e in wc.log.slice(l0): if e.ev == "puddle" and float(e.u) > 0.0: pid = int(e.pid)
		if pid >= 0: break
	_say("PUDDLE %d %s" % [pid, str(wc.puddles.get(pid, {}))])
	var ad: Array = wc.log.slice(l0).filter(func(e): return e.ev == "adopted")
	_say("ADOPTED %s" % str(ad))
	T["M5 'the client shows it instantly': my shot flew on MY screen at once (predicted) and the server's parcel ADOPTED it on its arc (≤ 5 cm off)"] = wc.log.slice(l0).any(func(e): return e.ev == "predicted") and ad.size() == 1 and float(ad[0].off) <= 0.05
	T["M1b I saw my parcel fly (adopted) and land (parcel_end) and its 1 u puddle"] = wc.log.slice(l0).any(func(e): return e.ev == "adopted") and wc.log.slice(l0).any(func(e): return e.ev == "parcel_end") and pid >= 0 and is_equal_approx(float(wc.puddles.get(pid, {}).get("u", 0.0)), 1.0)
	await get_tree().create_timer(1.5).timeout          # the Watcher samples it
	T["M5b the refused forgeries' predictions vanished (2 dropped, none adopted)"] = int(wc.stats.pred_dropped) == 2 and int(wc.stats.adopted) == 1
	_say("RECLAIM")
	if pid >= 0: wc.draw(0, pid, wc.puddles[pid].at)
	T["M2 the shooter RECLAIMS the puddle: pool 3 → 4, the puddle is gone"] = (await _wait_pool(4.0)) and not wc.puddles.has(pid)
	await get_tree().create_timer(1.0).timeout
	# a shot AT the Watcher
	var r = net._remotes.get(wid)
	if r != null and not r._buf.is_empty():
		pose = _mypose(); hand = (pose.get("right", Transform3D()) as Transform3D).origin
		var wh: Vector3 = (r._buf.back()[1] as Transform3D).origin + Vector3(0, -0.5, 0)
		_say("SHOT at watcher %s dist %.2f" % [str(wh), hand.distance_to(wh)])
		wc._shot_last.clear()
		wc.shoot(1, hand, (wh - hand).normalized() + Vector3(0, 0.02 * hand.distance_to(wh), 0), 6.0)
		await get_tree().create_timer(1.5).timeout
	else: _say("NO WATCHER POSE")
	# a missed DUMP of everything (down ahead)
	await get_tree().create_timer(0.5).timeout
	pose = _mypose(); hand = (pose.get("right", Transform3D()) as Transform3D).origin
	var before := _pud_sum_c()
	var u0: float = wc.my_pool()
	_say("DUMP %.3f" % u0)
	wc.dump(hand, (fwd + Vector3(0, -0.8, 0)).normalized(), 2.0)
	await _wait_pool(0.0)
	await get_tree().create_timer(2.0).timeout
	T["M3 a missed DUMP: my pool → 0 and EVERY unit of it is in puddles (%.3f)" % u0] = wc.my_pool() == 0.0 and absf(_pud_sum_c() - before - u0) < 1e-3
	_say("SHOT forged empty"); wc.shoot(1, hand, fwd, 4.0)
	await get_tree().create_timer(1.0).timeout
	T["M4 a forged shot with an EMPTY pool makes nothing (no parcel, no puddle)"] = wc.my_pool() == 0.0 and absf(_pud_sum_c() - before - u0) < 1e-3
	_say("SHOOTER DONE")
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for i in 300:
		if FileAccess.file_exists("/tmp/wp_caster_stop"): break
		await get_tree().create_timer(0.1).timeout

func _pud_sum_c() -> float:
	var s := 0.0
	for pid in wc.puddles: s += float(wc.puddles[pid].u)
	return s

func _mp_shot_watcher() -> void:
	await _online_wait()
	var t := 0.0
	var secs := float(OS.get_environment("WP_WATCH_S")) if OS.get_environment("WP_WATCH_S") != "" else 90.0
	var last := 0
	while t < secs and not FileAccess.file_exists("/tmp/wp_watch_stop"):
		await get_tree().create_timer(0.1).timeout; t += 0.1
		for e in wc.log.slice(last):
			if e.ev in ["parcel_drawn", "parcel_end", "puddle"]: print("[wptest] SEEN ", JSON.stringify(e))
		last = wc.log.size()
	print("[wptest] END ", JSON.stringify({"knocked": wc.knocked, "puddle_u": snappedf(_pud_sum_c(), 0.001), "parcels": wc.parcels.size()}))
	print("[wptest] WATCH DONE")


# ================================================================ W3 (6C water W3): water JETS on the real rig
func _box(at: Vector3, size: Vector3, layer := 1) -> StaticBody3D:
	var w := StaticBody3D.new(); w.collision_layer = layer; w.collision_mask = 0
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size; cs.shape = bs; w.add_child(cs)
	net.world.add_child(w); w.global_position = at
	return w

func _crate3(at: Vector3, kg := 3.0) -> RigidBody3D:
	var c := RigidBody3D.new(); c.collision_layer = 1 << 2; c.mass = kg; c.gravity_scale = 0.0
	var cc := CollisionShape3D.new(); var cb := BoxShape3D.new(); cb.size = Vector3(0.4, 0.4, 0.4); cc.shape = cb; c.add_child(cc)
	net.world.add_child(c); c.global_position = at
	return c

func _jet_on(i: int) -> void:                   # trigger THEN grip (0.15 s apart, inside ORDER_WIN_S)
	var o := {"trigger": 1.0}; _inp(i, o); await _secs(0.15)
	o["grip"] = 1.0; _inp(i, o); await _secs(0.15)

func _jets() -> void:
	_empty_pool()
	var J := BASE + Vector3(0, 0, -40)                              # out of the way of every earlier layout
	pv.test_palm = [J + Vector3(-0.3, 0, 0), J + Vector3(0.3, 0, 0)]
	pv.test_palm_dir = [Vector3.UP, Vector3.FORWARD]              # left palm UP (a make), right palm faces forward (the stream)
	pv.test_head = J + Vector3(0, 0.5, 0.3)
	await _frames(3)
	var e0: int = pv.water_events.size()
	await _jet_on(1)
	var me := "%d:1" % _me()
	T["J1 trigger THEN grip on the right hand = a water JET (event + the server's stream)"] = _evs(e0).has("jet_on") and wc.jets.has(me) and pv._w_jet[1]
	var p0: float = wc.my_pool()
	await _hold(0, 0.9)                                               # … while the left hand MAKES water (palm UP hold)
	T["J2 [spec] one hand jets while the other works the pool: a make grants 1 u (%.1f → %.1f), the jet stays on" % [p0, wc.my_pool()]] = is_equal_approx(wc.my_pool(), p0 + 1.0) and wc.jets.has(me)
	T["J3 [spec] jets are generated water: the pool is NOT drained by jetting (still %.1f u after %.1f s)" % [wc.my_pool(), 1.0]] = is_equal_approx(wc.my_pool(), p0 + 1.0)
	# the stream pushes a loose crate in front of it (+ credits it for W6)
	var crate := _crate3(pv.test_palm[1] + Vector3(0, 0, -1.5))
	await _frames(2)
	var c0 := crate.global_position
	await _secs(0.8)
	var mv := crate.global_position - c0
	var cred := float(wc.jet_delivered.get("o:%d" % crate.get_instance_id(), 0.0))
	T["J4 the stream PUSHES a loose 3 kg crate 1.5 m ahead along it (moved %s) and credits it %.2f u (≈ JET_Q_U × t)" % [str(mv.snapped(Vector3.ONE * 0.01)), cred]] = mv.z < -0.05 and absf(mv.x) < 0.1 and cred > 0.5 and cred < 2.0
	crate.global_position = pv.test_palm[1] + Vector3(0, 0, -2.0); crate.linear_velocity = Vector3.ZERO
	var wall := _box(pv.test_palm[1] + Vector3(0, 0, -0.8), Vector3(1.5, 1.5, 0.1))
	await _frames(3)
	c0 = crate.global_position
	var cred0 := float(wc.jet_delivered.get("o:%d" % crate.get_instance_id(), 0.0))
	await _secs(0.6)
	var r_: float = float(wc.jets.get(me, {}).get("reach", -1.0))
	T["J5 a wall cuts the stream (reach %.2f m): the crate behind it doesn't move (%.3f m) or get wet" % [r_, crate.global_position.distance_to(c0)]] = r_ < 1.0 and crate.global_position.distance_to(c0) < 0.02 and is_equal_approx(float(wc.jet_delivered.get("o:%d" % crate.get_instance_id(), 0.0)), cred0)
	wall.queue_free(); crate.queue_free()
	e0 = pv.water_events.size()
	_inp(1, {}); await _secs(0.3)
	T["J6 letting go ends the jet everywhere (event + the server's stream gone); grip THEN trigger is a FIST, never a jet"] = _evs(e0).has("jet_off") and not wc.jets.has(me)
	_inp(1, {"grip": 1.0}); await _secs(0.15); _inp(1, {"grip": 1.0, "trigger": 1.0}); await _secs(0.3)
	var fist_not_jet: bool = not pv._w_jet[1] and not wc.jets.has(me)
	_inp(1, {}); await _secs(0.2)
	T["J6b grip THEN trigger = FIST, not a jet"] = fist_not_jet

## the body hovers: palms down at full throttle from 2 m over a floor; → [height above the floor, highest]
func _hover_h(body, floor_top: float, s: float) -> Array:
	var t := 0.0; var top := -INF
	while t < s:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		top = maxf(top, body.global_position.y - floor_top)
	return [body.global_position.y - floor_top, top]

func _flight() -> void:
	var body = rig.get("body")
	if body == null or not body.has_method("teleport"):
		T["F0 the VR rig has a body"] = false; return
	var O := BASE + Vector3(0, -2.0, 400)                            # a floor of our own, far from everything
	var floor := _box(O, Vector3(160, 0.4, 40))
	var floor_top := O.y + 0.2
	var roof := _box(O + Vector3(40, 2.7, 0), Vector3(30, 5.0, 30))   # a 5 m block (top 5 m above the floor), x 25..55
	pv.test_palm = [O + Vector3(-0.3, 30, 0), O + Vector3(0.3, 30, 0)]
	pv.test_palm_dir = [Vector3.DOWN, Vector3.DOWN]
	pv.throttle = 1.0
	await _jet_on(0)
	body.teleport(Transform3D(Basis(), O + Vector3(-30, 2.2, 0))); body.velocity = Vector3.ZERO
	await _frames(3)
	var r1 := await _hover_h(body, floor_top, 7.0)
	info.append("F1 one hand: h %.2f top %.2f ground %.2f flying %s n %d" % [r1[0], r1[1], pv.water_ground, pv.jet_flying, pv.water_jet_n])
	T["F1 [spec] ONE water jet, full throttle, over flat ground: tops out at 8 ± 0.3 m (now %.2f, highest %.2f)" % [r1[0], r1[1]]] = pv.jet_flying and absf(float(r1[0]) - 8.0) <= 0.3 and float(r1[1]) <= 8.3
	await _jet_on(1)
	var r2 := await _hover_h(body, floor_top, 7.0)
	T["F2 [spec] TWO jets: 12 ± 0.3 m (now %.2f, highest %.2f)" % [r2[0], r2[1]]] = pv.water_jet_n == 2 and absf(float(r2[0]) - 12.0) <= 0.3 and float(r2[1]) <= 12.3
	_inp(1, {}); await _secs(4.0)
	var r3 := await _hover_h(body, floor_top, 3.0)
	T["F3 back to one jet: sinks back to ~8 m gently (now %.2f)" % r3[0]] = absf(float(r3[0]) - 8.0) <= 0.5
	# fly over the 5 m roof: a sideways drift (+x 4 m/s) — the ceiling rides the roof
	var t := 0.0; var over_h := []; var x0: float = body.global_position.x
	while t < 14.0:
		var v: Vector3 = body.velocity; v.x = 6.0; body.velocity = v
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		var x: float = body.global_position.x - O.x
		if x > 33.0 and x < 52.0: over_h.append(body.global_position.y - (floor_top + 5.0))
	var hover_over: float = over_h.back() if not over_h.is_empty() else -1.0
	info.append("F4 over the roof: %d samples, last %.2f m above the roof (body x %.1f)" % [over_h.size(), hover_over, body.global_position.x - O.x])
	T["F4 [spec] flying over a 5 m roof the ceiling RISES with it: %.2f m above the roof (8 ± 0.4)" % hover_over] = over_h.size() > 30 and absf(hover_over - 8.0) <= 0.4
	t = 0.0
	while t < 6.0:
		var v2: Vector3 = body.velocity; v2.x = 0.0; body.velocity = v2
		if body.global_position.x - O.x < 62.0: v2.x = 6.0; body.velocity = v2
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	var past: float = body.global_position.y - floor_top
	T["F5 off the far edge the ceiling comes back DOWN with the ground (%.2f m above the floor at x %.0f)" % [past, body.global_position.x - O.x]] = absf(past - 8.0) <= 0.5
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	body.teleport(Transform3D(Basis(), O + Vector3(-30, 0.3, 0))); body.velocity = Vector3.ZERO; await _secs(0.5)
	roof.queue_free(); floor.queue_free()
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.UP, Vector3.UP]; pv.test_head = BASE + Vector3(0, 0.5, 0.3)

# ================================================================ W4 (6C water W4): slows + freeze on the real rig
func _status() -> void:
	var sx = pw.status
	var body = rig.get("body")
	if sx == null or body == null:
		T["S0 the status module + the rig body exist"] = false; return
	var O := BASE + Vector3(0, -2.0, 480)
	var floor := _box(O, Vector3(60, 0.4, 60))
	body.teleport(Transform3D(Basis(), O + Vector3(0, 0.3, 0))); body.velocity = Vector3.ZERO
	await _secs(0.5)
	var full: float = rig.move.max_speed
	sx.test_status(0.25, 3.0)
	await _frames(3)
	var slow: float = rig.move.max_speed
	T["S1 [spec] slowed 25 %%: my walk speed is 0.75× (%.3f → %.3f m/s)" % [full, slow]] = absf(slow / maxf(full, 0.001) - 0.75) < 0.01
	sx.add_slow_to(_me(), "icicle_b", 0.25, 3.0); await _frames(2)
	var s2: float = rig.move.max_speed
	sx.add_slow_to(_me(), "mega", 0.5, 1.0); await _frames(2)
	var s3: float = rig.move.max_speed
	await _secs(1.2)
	var s4: float = rig.move.max_speed
	T["S2 [spec] on the rig: 25 + 25 = 25 (%.3f), 25 + 50 = 50 (%.3f), the 50 ends ⇒ 25 again (%.3f)" % [s2 / full, s3 / full, s4 / full]] = absf(s2 / full - 0.75) < 0.01 and absf(s3 / full - 0.5) < 0.01 and absf(s4 / full - 0.75) < 0.01
	# jet flight top speed × (1 − slow): fly sideways with one jet down+back, slowed 25 %
	pv.test_palm_dir = [Vector3(0, -0.45, 1).normalized(), Vector3.UP]
	pv.throttle = 1.0
	sx.add_slow_to(_me(), "test", 0.25, 30.0)
	await _jet_on(0)
	body.teleport(Transform3D(Basis(), O + Vector3(0, 7.0, 0))); body.velocity = Vector3.ZERO   # (at the 8 m ceiling: level flight)
	var t := 0.0; var top := 0.0; var top3 := 0.0
	while t < 3.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		top = maxf(top, Vector2(body.velocity.x, body.velocity.z).length()); top3 = maxf(top3, body.velocity.length())
	T["S3 [Q7] slowed 25 %%: jet-flight top speed 0.75 × 18 = 13.5 m/s (cap %.2f, reached %.2f, %.2f flat)" % [pv.fly_cap, top3, top]] = is_equal_approx(pv.fly_cap, 13.5) and top3 <= 13.55 and top > 11.0
	# FROZEN: no walk, the jet is cut, no make; gravity still pulls me
	var e0: int = pv.water_events.size()
	pv.test_palm_dir = [Vector3.DOWN, Vector3.UP]                    # hover on the jet 5 m up, THEN freeze (in the air)
	body.teleport(Transform3D(Basis(), O + Vector3(0, 5.0, 0))); body.velocity = Vector3.ZERO
	await _secs(0.4)
	var flew_before: bool = pv.jet_flying
	sx.freeze_target(_me(), 2.0, 0.5, 4.0)
	await _frames(3)
	var y0: float = body.global_position.y
	var fz_speed: float = rig.move.max_speed
	await _secs(0.5)
	var fell: float = y0 - body.global_position.y
	info.append("S4 frozen: y0 %.2f → %.2f (floor %.2f) on_ground %s vel %s flying %s mult %.2f" % [y0, body.global_position.y, O.y + 0.2, body.on_ground, str(body.velocity.snapped(Vector3.ONE * 0.01)), pv.jet_flying, rig.status_mult()])
	T["S4 [Q8] FROZEN: walk speed 0 (%.3f), my jet is CUT (stream gone, flight off), and gravity still pulls me (fell %.2f m)" % [fz_speed, fell]] = fz_speed == 0.0 and not wc.jets.has("%d:0" % _me()) and flew_before and not pv.jet_flying and fell > 0.5
	body.teleport(Transform3D(Basis(), O + Vector3(0, 0.3, 0))); body.velocity = Vector3.ZERO
	_inp(0, {}); await _frames(2)
	pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	var p0: float = wc.my_pool()
	await _hold(0, 0.9)
	T["S5 [Q8] FROZEN: a palm-UP make hold casts nothing (pool %.1f → %.1f)" % [p0, wc.my_pool()]] = is_equal_approx(wc.my_pool(), p0) and not _evs(e0).has("gen")
	# a knock still moves a frozen player (an ice block, not an anchor)
	var x0: float = body.global_position.x
	body.velocity += Vector3(3, 1.5, 0)
	await _secs(0.3)
	T["S6 [Q8] a frozen player can still be KNOCKED around (moved %.2f m)" % (body.global_position.x - x0)] = sx.my_frozen() and body.global_position.x - x0 > 0.2
	sx.remove_slow(_me(), "test")
	await _secs(1.5)
	var th1: float = sx.my_slow()
	await _secs(2.0)
	var th2: float = sx.my_slow()
	await _hold(0, 0.9)
	T["S7 [Q1] the freeze ends into a THAW that fades (%.2f then %.2f), and I can make water again (pool %.1f)" % [th1, th2, wc.my_pool()]] = not sx.my_frozen() and th1 > th2 and th2 > 0.0 and th1 < 0.5 and wc.my_pool() > p0
	sx.targets.erase(_me()); sx.known.erase(_me())
	# a FROZEN PROP stays physical (Q8): heavily damped, still knocked by an impulse; it comes back when the freeze ends
	var crate := _crate3(O + Vector3(3, 1.5, 0))
	var ld0: float = crate.linear_damp
	sx.freeze_prop(crate, 1.0)
	await _frames(2)
	crate.apply_central_impulse(Vector3(6, 0, 0))
	await _secs(0.3)
	var moved: float = crate.global_position.x - (O.x + 3.0)
	var ld_frozen: float = crate.linear_damp
	await _secs(1.2)
	T["S8 [Q8] a FROZEN prop stays physical: damped (%.1f → %.1f) yet a knock still moves it (%.2f m); unfrozen after (%.1f)" % [ld0, ld_frozen, moved, crate.linear_damp]] = ld_frozen > ld0 + 5.0 and moved > 0.05 and is_equal_approx(crate.linear_damp, ld0) and not crate.freeze
	crate.queue_free()
	floor.queue_free()

# ---------------------------------------------------------------- (6C ice W5) ICE PROJECTILES on the real rig
## a double-tap-and-HOLD on hand i (tap 0.08 s, gap 0.12 s, then hold `hold` s), then let go with hand velocity `rel_v`
func _dtap_hold(hands: Array, hold: float, rel_v := Vector3.ZERO) -> void:
	for i in hands: _inp(i, {"trigger": 1.0})
	await _secs(0.08)
	for i in hands: _inp(i, {})
	await _secs(0.12)
	for i in hands: _inp(i, {"trigger": 1.0})
	await _secs(hold)
	pv.test_hand_vel = [rel_v, rel_v]
	await _frames(1)
	await _let_go(hands)
	pv.test_hand_vel = null

const IA := preload("res://scripts/input_arbiter.gd")
## (icefix-1114) LET GO and WAIT until the rig has SEEN it: the arbiter confirms a trigger release only after
## TRIG_RELEASE_HOLD_S (0.05 s ≈ 5 ticks at 90 Hz — one noisy dip never fizzles a charge), and only THEN does the ice hand
## release/fizzle and read the throw velocity. W5's R13–R17 read the events (and dropped test_hand_vel) 2 ticks after
## letting go: every release landed outside its window. This fails LOUDLY if a release isn't seen within 0.3 s.
var _late_releases := 0
func _let_go(hands: Array) -> void:
	for i in hands: _inp(i, {})
	var t := 0.0
	while t < 0.3 and hands.any(func(i): return bool(pv.arb.trig_on[i])):
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	if hands.any(func(i): return bool(pv.arb.trig_on[i])): _late_releases += 1
	await _frames(2)                                                     # the casts run after the arbiter: one more tick

func _ice_pair_empty() -> bool: return (pv._ice_pair as Dictionary).is_empty()

func _ice() -> void:
	var ic = pw.ice; var sx = pw.status
	if ic == null or sx == null:
		T["I0 IceCasts + Status exist"] = false; return
	var body = rig.get("body")
	var O := BASE + Vector3(0, -2.0, 540)                                # a floor of my own, far from the other stages
	var floor := _box(O, Vector3(20, 0.4, 20))
	if body: body.teleport(Transform3D(Basis(), O + Vector3(0, 0.3, 0))); body.velocity = Vector3.ZERO
	await _secs(0.4)                                                     # standing still: my throws are relative to a still body
	pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	var A := 4242; var B := 4343                                         # fake targets (offline: ice_casts.test_targets)
	ic.test_targets = {A: BASE + Vector3(-0.3, 0.6, -6.0)}
	# R13 icicle: double-tap-hold 1.7 s → READY at 1.5 s, a 6 m/s throw → 13.2 m/s icicle → the target is slowed 25 % for 3 s
	var e0: int = pv.water_events.size()
	await _dtap_hold([0], 1.7, Vector3(0, 0, -6))
	var evs := _evs(e0)
	await _secs(1.0)
	T["R13 [spec] ICE (double-tap-hold): start → READY (1.5 s) → let go with a throw = an ICICLE (%s)" % str(evs)] = evs.has("ice_start") and evs.has("ice_ready") and evs.has("icicle")
	T["R13b [Q1] the icicle hit the target: slow 25 %% (%.2f), lodged, no knock" % sx.slow_of(A)] = is_equal_approx(sx.slow_of(A), 0.25) and int(ic.stats.lodged) >= 1 and ic.hit_log.size() >= 1 and (ic.hit_log.back().dv as Vector3) == Vector3.ZERO
	# R14 let go before READY = fizzle, nothing flies
	e0 = pv.water_events.size(); var sp0: int = int(ic.stats.spawned)
	await _dtap_hold([0], 0.8, Vector3(0, 0, -6))
	T["R14 let go BEFORE ready (0.8 s) = fizzle, nothing launched (%s)" % str(_evs(e0))] = _evs(e0).has("ice_fizzle") and int(ic.stats.spawned) == sp0
	# R14b–d (icefix-1114, Zeke 11-14: ice works THE SAME AS FIRE — only a real THROW of a READY icicle launches it)
	e0 = pv.water_events.size(); sp0 = int(ic.stats.spawned)
	await _dtap_hold([0], 1.7, Vector3.ZERO)                             # READY, let go with NO throwing motion
	await _secs(0.3)
	T["R14b [Zeke 11-14] READY + let go with NO throw = it RESTS in the palm, nothing launched (%s, state %s)" % [str(_evs(e0)), str(pv.ice_hand[0].state)]] = _evs(e0).has("ice_rest") and not _evs(e0).has("icicle") and str(pv.ice_hand[0].state) == "REST" and int(ic.stats.spawned) == sp0
	_inp(0, {"trigger": 1.0}); await _secs(0.2)                          # regrip (a single press), then throw it
	pv.test_hand_vel = [Vector3(0, 0, -6), Vector3(0, 0, -6)]; await _frames(1)
	await _let_go([0]); pv.test_hand_vel = null
	T["R14c …press again = REGRIP, let go WITH a throw = the icicle flies (%s, spawned %d → %d)" % [str(_evs(e0)), sp0, int(ic.stats.spawned)]] = _evs(e0).has("ice_regrip") and _evs(e0).count("icicle") == 1 and int(ic.stats.spawned) == sp0 + 1
	await _secs(0.4)                                                      # (R14c's 0.2 s regrip press was a TAP: let DT_GAP_S pass)
	e0 = pv.water_events.size(); sp0 = int(ic.stats.spawned)
	await _dtap_hold([0], 1.7, Vector3.ZERO)
	pv.test_palm = [BASE + Vector3(-0.3, -0.8, 0), BASE + Vector3(0.3, 0, 0)]   # the hand hangs at my side (0.8 m below the head's 0.5)
	await _secs(0.8)
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	T["R14d a RESTING icicle MELTS when the hand hangs low 0.5 s (fire's dismiss) — nothing launched (%s)" % str(_evs(e0))] = _evs(e0).has("ice_rest") and _evs(e0).has("ice_melt") and not pv.ice_hand[0].state and int(ic.stats.spawned) == sp0
	# R15 tracking lost while charging = cancel
	e0 = pv.water_events.size()
	_inp(0, {"trigger": 1.0}); await _secs(0.08); _inp(0, {}); await _secs(0.12); _inp(0, {"trigger": 1.0}); await _secs(0.5)
	pv.test_untracked = [true, false]; await _frames(3)
	pv.test_untracked = null; await _let_go([0])
	T["R15 [plan] tracking LOST while charging = cancel, nothing launched (%s)" % str(_evs(e0))] = _evs(e0).has("ice_cancel") and int(ic.stats.spawned) == sp0
	# R16 my two ICE hands together (0.15 m) = the ICE BALL: 3 s, both let go with a throw → 18 m/s, slow 50 % + a knock;
	#     a 2nd target 1.2 m to the side is NOT touched (no explosion radius [spec])
	sx.targets.erase(A); sx.known.erase(A)
	ic.test_targets = {A: BASE + Vector3(0, 0.6, -6.0), B: BASE + Vector3(1.2, 0.6, -6.0)}
	pv.test_palm = [BASE + Vector3(-0.075, 0, 0), BASE + Vector3(0.075, 0, 0)]
	e0 = pv.water_events.size(); var h0: int = ic.hit_log.size()
	await _dtap_hold([0, 1], 3.3, Vector3(0, 0, -5))
	evs = _evs(e0)
	await _secs(0.8)
	var hits: Array = ic.hit_log.slice(h0)
	T["R16 [spec] both ICE hands together = ONE ice ball: merge → READY (3 s) → one throw, no icicles (%s)" % str(evs)] = evs.has("ice_merge") and evs.has("iceball_ready") and evs.count("iceball") == 1 and not evs.has("icicle")
	T["R16b [spec] the ice ball hit A: slow 50 %% (%.2f) + a knock (%s); B beside it untouched (%.2f) — no blast radius" % [sx.slow_of(A), str(hits.map(func(h): return h.dv)), sx.slow_of(B)]] = is_equal_approx(sx.slow_of(A), 0.5) and hits.size() == 1 and int(hits[0].to) == A and (hits[0].dv as Vector3).length() > 0.05 and sx.slow_of(B) == 0.0
	# R16c (icefix-1114, Zeke 11-14: as fire's mega) a READY ice ball let go with NO throw RESTS between my palms; both
	#      triggers again = regrip, let go WITH a throw = the ice ball flies
	await _secs(0.4)
	e0 = pv.water_events.size(); sp0 = int(ic.stats.spawned)
	await _dtap_hold([0, 1], 3.3, Vector3.ZERO)
	await _secs(0.3)
	var rested: bool = _evs(e0).has("iceball_rest") and not _ice_pair_empty() and int(ic.stats.spawned) == sp0
	_inp(0, {"trigger": 1.0}); _inp(1, {"trigger": 1.0}); await _secs(0.3)
	pv.test_hand_vel = [Vector3(0, 0, -5), Vector3(0, 0, -5)]; await _frames(1)
	await _let_go([0, 1]); pv.test_hand_vel = null
	T["R16c [Zeke 11-14] a READY ice ball let go with NO throw RESTS (%s), regrip + throw = it flies (%s, spawned %d → %d)" % [str(rested), str(_evs(e0)), sp0, int(ic.stats.spawned)]] = \
		rested and _evs(e0).has("iceball_regrip") and _evs(e0).count("iceball") == 1 and int(ic.stats.spawned) == sp0 + 1
	await _secs(0.8)
	# R17 an icicle into a crate LODGES (its look stays), pushes it (0.3 kg × v) and slows it (damping)
	ic.test_targets = {}
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	var crate := _crate3(BASE + Vector3(-0.3, 0, -4.0))
	var ld0: float = crate.linear_damp; var l0: int = int(ic.stats.lodged)
	await _dtap_hold([0], 1.7, Vector3(0, 0, -6))
	await _secs(0.8)
	T["R17 an icicle LODGES in a crate (lodged %d → %d), pushes it (v %.2f m/s) and slows it (damp %.2f → %.2f)" % [l0, int(ic.stats.lodged), crate.linear_velocity.length(), ld0, crate.linear_damp]] = int(ic.stats.lodged) == l0 + 1 and int(ic.stats.hit_prop) >= 1 and crate.linear_damp > ld0
	crate.queue_free()
	sx.targets.erase(A); sx.known.erase(A); sx.targets.erase(B); sx.known.erase(B)
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]
	# R17b (icefix-1114) a real player WALKING (3 m/s sideways) while holding a READY icicle still throws it: the throw is
	#      relative to the body (hand world v − body v), the icicle inherits the body's velocity (fire5a), the server takes it
	pv.test_body_vel = Vector3(3, 0, 0)
	e0 = pv.water_events.size(); sp0 = int(ic.stats.spawned)
	await _dtap_hold([0], 1.7, Vector3(3, 0, -6))                      # hand world v = body 3 m/s + a 6 m/s throw
	pv.test_body_vel = null
	var ws: Array = pv.water_events.slice(e0).filter(func(e): return e.ev == "icicle")
	var wsp: float = float(ws[0].speed) if not ws.is_empty() else -1.0
	# (tf7b-1116) the icicle's own speed comes from W.ice_velocity (7A: ICICLE_GAIN 2.2 → 3.0, MIN 8 → 16, Zeke 20:52 "doesn't fly as
	# fast as it should"): a 6 m/s throw = 18 m/s, ⊕ the 3 m/s walk = 18.25 — the 13.2 literal was the pre-7A gain
	var wthr: float = W.ice_velocity(Vector3(0, 0, -6), 1).length()
	var wwant: float = Vector3(3, 0, -wthr).length()
	T["R17b WALKING (3 m/s) while holding a READY icicle, then a throw = an icicle (%s, %.2f m/s ≈ %.1f ⊕ 3 = %.2f), the server took it (spawned %d → %d)" % [str(_evs(e0)), wsp, wthr, wwant, sp0, int(ic.stats.spawned)]] = ws.size() == 1 and absf(wsp - wwant) < 0.1 and int(ic.stats.spawned) == sp0 + 1
	T["R17z [guard] every scripted let-go was SEEN by the rig's arbiter before its events were read (%d late; release hold %.2f s)" % [_late_releases, IA.TRIG_RELEASE_HOLD_S]] = _late_releases == 0
	floor.queue_free()

# ---------------------------------------------------------------- (6C water W6) PUTTING FIRES OUT on the real rig
## R25 a PUNCHED shot puts a flying (server) fireball out — steam, no burst · R26 [Q12] one punched shot puts a burning
## CARDBOARD box out · R27 [Q12] a 0.5 m WOODEN crate needs more than one shot (still burning after 1, out after 3) ·
## R28 [Q10] my own HELD palm fireball (fire power) is put out by water: the rig drops it ("doused"), the server forgets it ·
## R29 [Q10] my BURNING FIST is put out: the fist ends on the rig + the server
func _parcel_at(to: Vector3, owner := 5) -> void:              # a server parcel (another player's shot) arriving at `to` in 0.3 s
	if wc.ledger.pool(0) < 1.0: wc.ledger.generate(0, 10.0)
	var at := to + Vector3(0, 0, 4.0)
	var k: int = wc.ledger.pool_to_parcel(0, 1.0)
	wc._launch(k, owner, 0, at, (to - at) / 0.3 + Vector3.UP * 0.5 * W.G * W.SHOT_GRAVITY * 0.3, 1.0, "shot")

func _steam() -> void:
	var fc = pw.fire; var ext = pw.get("ext")
	if ext == null:
		T["E0 Powers/Extinguish exists"] = false; return
	pw.pick("water"); await _frames(3)
	pv.test_palm_dir = [Vector3.RIGHT, Vector3.RIGHT]
	_set_pool(10.0); wc._shot_last.clear()
	var c := _pc()
	var drop := func(d: float) -> float: var tt := d / 20.0; return 0.5 * W.G * W.SHOT_GRAVITY * tt * tt
	# R25 a flying fireball 4 m ahead on the shot's arc
	fc._server_spawn(77, 0, c + Vector3(0, -drop.call(4.0), -4.0), Vector3(0, 0, 0.001), 1)
	var bid: int = fc.balls.keys().back(); var bu0: int = int(fc.stats.burst); var st0: int = int(fc.stats.steamed)
	await _fist(1, c + Vector3(0, 0, 0.5)); await _punch([1], 5.0); await _secs(0.5)
	T["R25 [spec] a PUNCHED 1 u shot puts a flying fireball OUT as steam (gone %s, steamed %d → %d, no burst)" % [str(not fc.balls.has(bid)), st0, int(fc.stats.steamed)]] = \
		not fc.balls.has(bid) and int(fc.stats.steamed) == st0 + 1 and int(fc.stats.burst) == bu0
	if fc.balls.has(bid): fc._end_ball(bid, "fizzle")
	# R26 / R27 burning props by size
	var cbid: String = Fire.test_op({"op": "crates", "n": 1, "at": [c.x, c.y - drop.call(3.5), c.z - 3.5], "prefix": "w6_rcb_", "size": 0.36, "mat": "cardboard"}).made[0]
	Fire.test_op({"op": "pin", "prop": cbid, "at": [c.x, c.y - drop.call(3.5), c.z - 3.5]})
	var wdid: String = Fire.test_op({"op": "crates", "n": 1, "at": [c.x + 1.5, c.y - drop.call(3.5), c.z - 3.5], "prefix": "w6_rwd_", "size": 0.5, "mat": "wood"}).made[0]
	Fire.test_op({"op": "pin", "prop": wdid, "at": [c.x + 1.5, c.y - drop.call(3.5), c.z - 3.5]})
	Fire._seen = -1; Fire._scan()
	Fire.test_op({"op": "ignite", "prop": cbid}); Fire.test_op({"op": "ignite", "prop": wdid})
	await _secs(Fire.GROW_S + 0.3)
	await _punch([1], 5.0); await _secs(0.5)
	T["R26 [Q12] ONE punched shot puts a burning CARDBOARD box out (%s)" % Fire.NAMES[Fire.E[cbid].state]] = Fire.E[cbid].state == Fire.OUT_WET
	await _punch([1], 5.0, Vector3(1.5, 0, -3.5).normalized()); await _secs(0.5)
	var after1: int = Fire.E[wdid].state
	for i in 3:
		wc._shot_last.clear(); await _punch([1], 5.0, Vector3(1.5, 0, -3.5).normalized()); await _secs(0.35)
	T["R27 [Q12] a 0.5 m WOODEN crate is NOT out after one shot (%s, needs %.2f u), out after more (%s)" % [Fire.NAMES[after1], Fire.need_u(wdid) if after1 == Fire.BURNING else -1.0, Fire.NAMES[Fire.E[wdid].state]]] = \
		after1 == Fire.BURNING and Fire.E[wdid].state == Fire.OUT_WET
	await _unfist(1)
	# R28 my own HELD palm fireball (FIRE power) under water
	pw.pick("fire"); await _frames(5)
	pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	_inp(0, {"trigger": 1.0}); await _secs(1.7)
	var held_ok: bool = ext.held.has("%d:0" % _me())
	var e0: int = pv.fire_events.size()
	_parcel_at(pv.ball_at(0))
	await _secs(0.6)
	var fev: Array = pv.fire_events.slice(e0).map(func(e): return e.ev)
	T["R28 [Q10] my HELD palm fireball (streamed: %s) is put out by water: the rig drops it (%s), the charge is spent (%s)" % [str(held_ok), str(fev), pv.caster.state(0)]] = \
		held_ok and fev.has("doused") and pv.caster.state(0) == "IDLE" and not ext.held.has("%d:0" % _me())
	_inp(0, {}); await _secs(0.3)
	_inp(0, {"trigger": 1.0}); await _secs(0.4)                    # (icefix-1114) the doused latch lets go with the trigger
	T["R28b …let go, press again ⇒ a NEW ball charges (%s) — doused is spent until the trigger lets go, never stuck" % pv.caster.state(0)] = pv.caster.state(0) == "FORMING"
	_inp(0, {}); await _secs(0.3)
	# R29 my BURNING FIST (READY ball + grip + B = the fist toggle)
	_inp(1, {"trigger": 1.0}); await _secs(1.7)
	_inp(1, {"trigger": 1.0, "grip": 1.0}); await _frames(4)
	_inp(1, {"trigger": 1.0, "grip": 1.0, "by": true}); await _frames(4)
	_inp(1, {"trigger": 1.0, "grip": 1.0}); await _frames(6)
	var fist_on: bool = pv.fire_hand.mode[1] == "FIST" and fc.flames.has("%d:1" % _me())
	e0 = pv.fire_events.size()
	_parcel_at(pv._palm(1))
	await _secs(0.6)
	fev = pv.fire_events.slice(e0).map(func(e): return e.ev)
	T["R29 [Q10] my BURNING FIST (on: %s) is put out by water: the fist ends on the rig (%s) and on the server" % [str(fist_on), str(fev)]] = \
		fist_on and fev.has("doused") and pv.fire_hand.mode[1] == "" and not fc.flames.has("%d:1" % _me())
	_inp(1, {}); await _secs(0.3)
	T["R30 the steam was drawn + heard on my peer, the ledger balances"] = int(ext.stats.steam) >= 4 and ext.sfx_log.size() >= 4 and wc.ledger.balanced()
	pw.pick("water"); await _frames(3)


# ---------------------------------------------------------------- (6C ice W7) BLIZZARD + ICE PILLARS on the real rig
## the icicle charge on `hands` (double tap, then the trigger HELD `hold` s — never let go here)
func _ice_hold(hands: Array, hold: float, extra := {}) -> void:
	for i in hands: _inp(i, {"trigger": 1.0})
	await _secs(0.08)
	for i in hands: _inp(i, {})
	await _secs(0.12)
	var d := {"trigger": 1.0}; d.merge(extra, true)
	for i in hands: _inp(i, d)
	await _secs(hold)

func _blizzard() -> void:
	var ist = pw.ice_streams; var sx = pw.status
	if ist == null or sx == null:
		T["BZ0 IceStreams + Status exist"] = false; return
	var body = rig.get("body")
	var O := BASE + Vector3(0, -2.0, 620)                                # a floor of my own, far from the other stages
	var floor := _box(O, Vector3(30, 0.4, 30))
	var top := O.y + 0.2
	if body: body.teleport(Transform3D(Basis(), O + Vector3(0, 0.3, 0))); body.velocity = Vector3.ZERO
	await _secs(0.4)
	info.append("BZ body layer %s (stream rays use the WORLD layer 1 only)" % str(body.collision_layer if body else -1))
	_empty_pool(); wc.ledger.generate(_me(), 3.0); wc._send_pool(_me()); await _frames(2)
	var pool0: float = wc.my_pool()
	var hp := O + Vector3(0, 1.4, -0.3)
	pv.test_head = O + Vector3(0, 1.7, 0); pv.test_head_fwd = Vector3.FORWARD
	pv.test_palm = [hp + Vector3(-0.3, 0, 0), hp + Vector3(0.3, 0, 0)]
	pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]               # horizontal: no ground in reach → no pillar
	var A := 5151
	ist.test_targets = {A: O + Vector3(-0.3, 1.9, -3.5)}
	# BZ1 [Q2] a grip while the icicle is still FORMING streams nothing; the stream starts the moment it is READY
	var e0: int = pv.water_events.size()
	await _ice_hold([0], 0.6)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); await _secs(0.4)
	var early: bool = _evs(e0).has("blizzard_on") or ist.streams.has(_me())
	await _secs(0.8)
	var evs := _evs(e0)
	T["BZ1 [Q2] grip while FORMING = no blizzard (%s); READY + grip = the stream starts (%s, server streams %s)" % [str(early), str(evs), str(ist.streams.get(_me(), {}).get("list", []).map(func(x): return x.kind))]] = not early and evs.has("ice_ready") and evs.has("blizzard_on") and evs.find("ice_ready") < evs.find("blizzard_on") and ist.streams.has(_me()) and (ist.streams[_me()].list as Array).size() == 1 and str(ist.streams[_me()].list[0].kind) == "one"
	await _secs(2.0)
	T["BZ2 [spec] the stream slows a target in its path (5 pp/s: %.3f after ~2 s), no pillar (no ground in reach)" % sx.slow_of(A)] = sx.slow_of(A) > 0.06 and sx.slow_of(A) <= 0.25 and ist.pillars.is_empty()
	e0 = pv.water_events.size()
	_inp(0, {"trigger": 1.0}); await _secs(0.3)
	T["BZ3 grip let go = the stream stops (%s), the icicle is READY again (%s), the server drops it" % [str(_evs(e0)), str(pv.ice_hand[0].state)]] = _evs(e0).has("blizzard_off") and str(pv.ice_hand[0].state) == "READY" and not ist.streams.has(_me())
	# BZ4 both hands streaming, brought together = ONE joined stream (never an ice ball)
	await _ice_hold([1], 1.7)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.3)
	var two: int = (ist.streams.get(_me(), {}).get("list", []) as Array).size()
	pv.test_palm = [hp + Vector3(-0.08, 0, 0), hp + Vector3(0.08, 0, 0)]; await _secs(0.3)
	var lst: Array = ist.streams.get(_me(), {}).get("list", [])
	T["BZ4 two streaming hands apart = 2 streams (%d); brought together = ONE joined stream (%s), no ice-ball pair" % [two, str(lst.map(func(x): return x.kind))]] = two == 2 and lst.size() == 1 and str(lst[0].kind) == "joined" and _ice_pair_empty()
	# BZ5 [Q2] B+Y = the skating toggle: cancels the blizzard on both hands; holding the triggers does NOT re-charge
	e0 = pv.water_events.size()
	_inp(0, {"trigger": 1.0, "grip": 1.0, "by": true}); _inp(1, {"trigger": 1.0, "grip": 1.0, "by": true}); await _secs(0.3)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.6)
	evs = _evs(e0)
	T["BZ5 [Q2] B+Y while streaming = skate_toggle + BOTH hands cancelled (%s), streams gone, no re-charge while the triggers stay down (%s/%s)" % [str(evs), str(pv.ice_hand[0].state), str(pv.ice_hand[1].state)]] = evs.has("skate_toggle") and evs.count("ice_cancel_chord") == 2 and not ist.streams.has(_me()) and str(pv.ice_hand[0].state) == "" and str(pv.ice_hand[1].state) == "" and not evs.has("ice_start")
	_inp(0, {}); _inp(1, {}); await _secs(0.4)
	# (W8) that chord turned SKATING on — B+Y again turns it off before the pillar checks (they need me standing)
	var sk_on: bool = pv.skating
	_inp(0, {"by": true}); _inp(1, {"by": true}); await _secs(0.3); _inp(0, {}); _inp(1, {}); await _secs(0.3)
	T["BZ5b [W8] that chord turned skating ON (%s); B+Y again = OFF (%s)" % [str(sk_on), str(pv.skating)]] = sk_on and not pv.skating
	# BZ6–BZ8 a stream aimed DOWN at my own feet grows a pillar that LIFTS ME (Zeke Q13) — my hands ride up with me
	var off := Vector3(0.0, 1.25, 0.0)
	var feet: Vector3 = body.global_position if body else O
	pv.test_palm = [feet + off, feet + off + Vector3(0.6, 0, 0)]
	pv.test_palm_dir = [Vector3.DOWN, Vector3.FORWARD]
	await _ice_hold([0], 1.7)
	_inp(0, {"trigger": 1.0, "grip": 1.0})
	var t := 0.0; var sink := 0.0; var jump := 0.0; var py: float = body.global_position.y if body else 0.0; var pid := -1
	while t < 4.8:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		if body == null: break
		var bp: Vector3 = body.global_position
		pv.test_palm = [bp + off, bp + off + Vector3(0.6, 0, 0)]; pv.test_head = bp + Vector3(0, 1.7, 0)
		if pid < 0 and not ist.pillars.is_empty(): pid = int(ist.pillars.keys()[0])
		if pid >= 0 and ist.pillars.has(pid):
			sink = maxf(sink, top + float(ist.pillars[pid].len) - bp.y)
			jump = maxf(jump, absf(bp.y - py))
		py = bp.y
	var plen: float = float(ist.pillars[pid].len) if pid >= 0 and ist.pillars.has(pid) else -1.0
	var rise: float = (body.global_position.y - top) if body else -1.0
	T["BZ6 [spec] a stream down at the ground grows a vertical pillar to 3 m (%.2f m) — FREE: the pool is untouched (%.1f → %.1f u)" % [plen, pool0, wc.my_pool()]] = absf(plen - 3.0) < 0.05 and is_equal_approx(wc.my_pool(), pool0)
	T["BZ7 [Q13] it LIFTED my real rig body: %.2f m up (on top of the 3 m pillar)" % rise] = absf(rise - 3.0) < 0.12
	T["BZ8 no tunnelling / no pops: worst sink into the tip %.3f m, largest one-tick move %.3f m" % [sink, jump]] = sink < 0.05 and jump < 0.06
	# BZ9 melt (test times: solid 0.5 s, melt 1.5 s — bliz_unit P8 pins the real 10 + 20 s): the TRIGGER let go while the
	# grip still holds = the ice is spent (bliz_end); the pillar sinks and carries me DOWN, then leaves a puddle of its water.
	# (Letting go of BOTH at once: the grip's release is seen first — the trigger's is debounced 0.05 s — so the stream
	# stops and the READY icicle RESTS in the palm, fire's rule; BZ11 pins that.)
	e0 = pv.water_events.size()
	ist.solid_s = 0.5; ist.melt_s = 1.5
	var pud0: int = wc.ledger.puddles.size()
	_inp(0, {"grip": 1.0})
	var tl := 0.0
	while tl < 0.3 and bool(pv.arb.trig_on[0]):
		await get_tree().physics_frame; tl += get_physics_process_delta_time()
	await _frames(2)
	_inp(0, {})
	t = 0.0; var low := 1e9
	while t < 2.6:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
		if body: low = minf(low, body.global_position.y - top)
	evs = _evs(e0)
	T["BZ9 [spec] trigger let go while streaming = spent (%s); the pillar melts away (%d left) under me — I ride down to the floor (%.3f m, never below it: lowest %.3f) — into a puddle (+%d)" % [str(evs), ist.pillars.size(), (body.global_position.y - top) if body else -1.0, low, wc.ledger.puddles.size() - pud0]] = evs.has("blizzard_end") and ist.pillars.is_empty() and body != null and absf(body.global_position.y - top) < 0.06 and low > -0.06 and wc.ledger.puddles.size() > pud0 and wc.ledger.balanced()
	T["BZ10 the rig's arbiter saw every release (late %d)" % _late_releases] = _late_releases == 0
	# BZ11 stream, then let go of trigger AND grip together = the stream stops and the icicle RESTS in the palm (fire's rule)
	pv.test_palm = [hp + Vector3(-0.3, 0, 0), hp + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.FORWARD, Vector3.FORWARD]
	await _secs(0.4)
	e0 = pv.water_events.size()
	await _ice_hold([0], 1.7, {"grip": 1.0})
	await _let_go([0]); await _secs(0.2)
	evs = _evs(e0)
	T["BZ11 stream + let go of BOTH = the stream stops, the READY icicle RESTS in the palm, nothing flies (%s, %s)" % [str(evs), str(pv.ice_hand[0].state)]] = evs.has("blizzard_on") and evs.has("blizzard_off") and evs.has("ice_rest") and not evs.has("icicle") and not ist.streams.has(_me())
	_inp(0, {"trigger": 1.0}); await _secs(0.1); pv.test_palm = [hp + Vector3(-0.3, -0.9, 0), hp + Vector3(0.3, 0, 0)]
	_inp(0, {}); await _secs(0.9)                                         # (melt the rested one: hand hanging low)
	ist.solid_s = W.PILLAR_SOLID_S; ist.melt_s = W.PILLAR_MELT_S; ist.test_targets = {}
	_inp(0, {}); _inp(1, {})
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	pv.test_head = BASE + Vector3(0, 0.5, 0.3)
	_empty_pool()
	floor.queue_free()

# ---------------------------------------------------------------- (6C ice W8) ICE SKATING on the REAL rig (plan §W8, Zeke Q2–Q4)
## SK1 B+Y = skating ON, a section under the feet the same tick · SK2 the left stick pushes (fixed jets untouched) · SK3 coast
## (μ) + brake distance · SK4 a smooth banked 90° turn by gaze, the view NOT rolled by the bank · SK5 a descent past the stick's
## top speed · SK6 toggle while FALLING = a dive caught by the ice within 1 tick, then pulled out level · SK7 off = the path is
## still solid at +1 s · SK8 the chord HELD 3 s = ONE toggle · SK9–SK10 [Q4] a LOOP at 20 m/s on the real body: 360°, the
## body on the ice every tick, the VIEW inverted at the top, ≤ 120°/s, the vignette closing · SK11 at 8 m/s it fails and I
## slide back to the start, the view upright again · SK12 loops OFF (the A/B switch): pitch ≤ 60°, the view never rolls
const SK := preload("res://scripts/skate.gd")
func _chord(hold := 0.25) -> void:
	_inp(0, {"by": true}); _inp(1, {"by": true}); await _secs(hold); _inp(0, {}); _inp(1, {}); await _secs(0.15)

func _sk_floor_reset(body, at: Vector3) -> void:
	if pv.skating: await _chord()
	pv.test_skate_stick = 0.0; pv.test_skate_gaze = Vector3.FORWARD
	pv.test_skate_sprint = false                                       # (7A) deterministic: no arm-swing sprint from the test hands
	await _secs(0.1)
	body.teleport(Transform3D(Basis(), at)); body.velocity = Vector3.ZERO
	pv.test_head = at + Vector3.UP * 1.7                               # (the camera: a stale head = a refused first section)
	await _secs(0.4)
	pv.test_head = body.global_position + Vector3.UP * 1.7

func _skate() -> void:
	var sn = pw.skate
	var body = rig.get("body")
	if sn == null or body == null:
		T["SK0 IceSkate + the rig body exist"] = false; return
	var O := BASE + Vector3(0, -2.0, 1240)
	var floor := _box(O, Vector3(400, 0.4, 400))
	var top := O.y + 0.2
	var start := Vector3(O.x, top + 0.02, O.z + 150)
	pv.test_skate_stick = 0.0; pv.test_skate_gaze = Vector3.FORWARD
	await _sk_floor_reset(body, start)
	var ref0 := int(sn.stats.refused)                                   # (BZ5's chord skated at the blizzard floor: its own count)
	var follow := func(): pv.test_head = body.global_position + (pv.view_up as Vector3) * 1.7
	# SK1 toggle on
	var e0: int = pv.water_events.size()
	_inp(0, {"by": true}); _inp(1, {"by": true})
	var ice_tick := -1
	for k in 6:
		await get_tree().physics_frame; follow.call()
		if ice_tick < 0 and sn.ice_under(body.global_position + Vector3.UP * 0.02, 0.4) != "": ice_tick = k
	_inp(0, {}); _inp(1, {}); await _secs(0.1)
	var evs := _evs(e0)
	info.append("SK1 log: %s" % str(sn.log.slice(-4)))
	T["SK1 [Q2] B+Y = skating ON (%s) and a section under my feet within ONE tick of the toggle being seen (tick %d)" % [str(evs), ice_tick]] = pv.skating and evs.has("skate_on") and evs.has("skate_start") and ice_tick >= 0 and ice_tick <= 2
	# SK2 the left stick pushes
	pv.test_skate_stick = 1.0
	var t := 0.0
	while t < 3.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	var v3: float = float(pv._sk.get("v", 0.0))
	var hv: Vector3 = body.velocity
	var v3_want: float = (SK.ACC - SK.MU * SK.G) * 3.0                 # (7A: ACC 3.5, μ 0.015 ⇒ ~10.1)
	T["SK2 [Q3] the LEFT stick forward pushes: %.2f m/s after 3 s (theory %.1f), the body moves with it (%.2f m/s, forward %.2f), %d sections accepted, %d refused" % [v3, v3_want, hv.length(), -hv.z, int(sn.stats.accepted), int(sn.stats.refused) - ref0]] = absf(v3 - v3_want) < 0.8 and absf(hv.length() - v3) < 0.5 and -hv.z > 8.0 and int(sn.stats.refused) == ref0
	# SK3 coast + brake
	pv.test_skate_stick = 0.0
	var vc0: float = float(pv._sk.v); t = 0.0
	while t < 1.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	var vc1: float = float(pv._sk.v)
	pv.test_skate_stick = -1.0
	var x0: Vector3 = body.global_position; var vb0: float = float(pv._sk.v); t = 0.0
	while t < 4.0 and float(pv._sk.v) > 0.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	var bd: float = body.global_position.distance_to(x0)
	T["SK3 coasting 1 s loses %.2f m/s (μg = %.3f); full brake from %.1f m/s stops in %.2f m (theory %.2f)" % [vc0 - vc1, SK.MU * SK.G, vb0, bd, SK.brake_dist(vb0)]] = absf((vc0 - vc1) - SK.MU * SK.G) < 0.06 and absf(bd - SK.brake_dist(vb0)) < 0.4 and float(pv._sk.v) == 0.0
	# SK4 a banked 90° turn by gaze
	pv.test_skate_stick = 1.0; t = 0.0
	while t < 2.5:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	pv.test_skate_stick = 0.3
	pv.test_skate_gaze = Vector3.LEFT
	var maxb := 0.0; var maxroll := 0.0; var yaw := 0.0; t = 0.0
	while t < 4.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		maxb = maxf(maxb, absf(float(pv._sk.b))); maxroll = maxf(maxroll, (pv.view_up as Vector3).angle_to(Vector3.UP))
		var ht: Vector3 = pv._sk.t; yaw = rad_to_deg(atan2(-ht.x, -ht.z))
	info.append("SK4 events %s · refusals %s" % [str(pv.water_events.slice(-12).map(func(e): return "%s%s" % [e.ev, str(e.get("why", e.get("idx", "")))])), str(sn.log.filter(func(e): return str(e.ev) == "refused").slice(0, 4))])
	T["SK4 a gaze 90° left = a smooth banked 90° turn (heading %.0f°, bank up to %.0f°) and the VIEW is not rolled by the bank (%.1f°)" % [yaw, rad_to_deg(maxb), rad_to_deg(maxroll)]] = absf(yaw - 90.0) < 6.0 and rad_to_deg(maxb) > 15.0 and rad_to_deg(maxroll) < 2.0 and bool(pv._sk.attached)
	# SK5 a DESCENT: speed up (2 s), climb (look 35° up, 2 s), then look 35° down with the stick at CENTRE — gravity along the slope
	pv.test_skate_stick = 1.0; pv.test_skate_gaze = Vector3.LEFT; t = 0.0
	while t < 2.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	t = 0.0
	var vtop := 0.0; var vend := 0.0; var sk5tr := []          # (tf7b-1116) trace: t, speed, trail pitch, height
	while t < 4.6:                                                      # (tf7b-1116) 7A's 16 m/s climb tops out later: 1.6 s down the slope
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		var up_k := 0.7 if t < 2.0 else -0.7
		if t >= 2.0: pv.test_skate_stick = 0.0
		pv.test_skate_gaze = (Vector3.LEFT + Vector3.UP * up_k).normalized()
		if t >= 2.0 and (vtop == 0.0 or float(pv._sk.v) < vtop): vtop = float(pv._sk.v)   # (tf7b-1116) the TOP = the slowest point
		vend = float(pv._sk.v)                                                              # once I look down (7A's speeds: ~3.0 s, not 2.6)
		if sk5tr.size() < 20 and fmod(t, 0.25) < get_physics_process_delta_time(): sk5tr.append("%.2f v%.1f p%.0f y%.1f" % [t, float(pv._sk.v), rad_to_deg(asin(clampf((pv._sk.t as Vector3).y, -1, 1))), body.global_position.y])
		if not bool(pv._sk.attached): break
	info.append("SK5 trace %s" % str(sk5tr))
	T["SK5 a climb then a DESCENT with the stick at centre: gravity along the slope speeds me up %.1f → %.1f m/s (attached %s)" % [vtop, vend, str(pv._sk.attached)]] = vend > vtop + 3.0 and bool(pv._sk.attached)
	# SK6 toggle while FALLING
	await _sk_floor_reset(body, start + Vector3(40, 25, 0))
	t = 0.0
	while t < 0.6:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); pv.test_head = body.global_position + Vector3.UP * 1.7
	var vfall: Vector3 = body.velocity
	e0 = pv.water_events.size()
	_inp(0, {"by": true}); _inp(1, {"by": true})
	ice_tick = -1
	var start_ev := {}
	for k in 6:
		await get_tree().physics_frame; follow.call()
		for ev in pv.water_events.slice(e0): if str(ev.ev) == "skate_start": start_ev = ev
		if ice_tick < 0 and not start_ev.is_empty() and sn.ice_under(body.global_position + (pv._sk.n as Vector3) * 0.02, 0.4) != "": ice_tick = k
	_inp(0, {}); _inp(1, {})
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 0.0
	t = 0.0; var min_y := 1e9
	while t < 3.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		min_y = minf(min_y, body.global_position.y - top)
	info.append("SK6 log: %s / events %s" % [str(sn.log.slice(-3)), str(_evs(e0).slice(0, 12))])
	T["SK6 toggled while FALLING (%.1f m/s down): ice under my feet within 1 tick (tick %d), a DIVE (pitch %s°), then the gaze pulls me out level ABOVE the floor (lowest %.2f m, attached %s, pitch now %.0f°)" % [-vfall.y, ice_tick, str(start_ev.get("pitch")), min_y, str(pv._sk.get("attached")), rad_to_deg(asin(clampf((pv._sk.t as Vector3).y, -1, 1)))]] = ice_tick >= 0 and ice_tick <= 2 and float(start_ev.get("pitch", 0.0)) < -45.0 and min_y > 0.3 and bool(pv._sk.attached) and absf((pv._sk.t as Vector3).y) < 0.2
	# SK7 off = still solid at +1 s
	var mark: Vector3 = body.global_position
	var near_n := func() -> int:                                        # (the far, older trail melts by DISTANCE meanwhile — spec)
		var c := 0
		for k in sn.secs: if (sn.secs[k].c as Vector3).distance_to(mark) <= SK.TRAIL_R - 1.0: c += 1
		return c
	var n_before: int = near_n.call()
	await _chord()
	await _secs(1.0)
	T["SK7 [spec] toggling OFF keeps the path: +1 s later all %d sections near me remain (%d) and the ice is still under where I was" % [n_before, near_n.call()]] = not pv.skating and n_before > 5 and near_n.call() >= n_before and sn.ice_under(mark + Vector3.UP * 0.02, 1.0) != ""
	# SK8 the chord HELD 3 s = ONE toggle
	await _sk_floor_reset(body, start + Vector3(-40, 0, 0))
	e0 = pv.water_events.size()
	await _chord(3.0)
	var ons: int = _evs(e0).count("skate_on") + _evs(e0).count("skate_off")
	T["SK8 the B+Y chord HELD 3 s = ONE toggle (%d)" % ons] = ons == 1 and pv.skating
	# SK9–SK10 a LOOP at 20 m/s on the real body
	await _sk_floor_reset(body, start + Vector3(-80, 0, 0))
	await _chord()
	pv._sk.v = 20.0                                                     # (the dive / jets that get you there are SK5 / SK6)
	var vmin_up := 1.0; var worst_off := 0.0; var max_rate := 0.0; var min_vig := 1.0; var looped := false; t = 0.0; var sk9tr := []
	while t < 6.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		var st: Vector3 = pv._sk.get("t", Vector3.FORWARD); var su: Vector3 = pv._sk.get("u", Vector3.UP)
		pv.test_skate_gaze = (st + su).normalized() if float(pv._sk.get("pitch_turned", 0.0)) < deg_to_rad(270.0) else Vector3.FORWARD
		if not bool(pv._sk.get("attached", false)): break
		worst_off = maxf(worst_off, body.global_position.distance_to(pv._sk.feet))
		vmin_up = minf(vmin_up, (pv.view_up as Vector3).y); max_rate = maxf(max_rate, float(pv.skate_view_rate)); min_vig = minf(min_vig, float(pv.skate_vig))
		if float(pv._sk.pitch_turned) >= TAU: looped = true
		if looped and float(pv._sk.pitch_turned) >= TAU + 0.3: break
		if sk9tr.size() < 30 and fmod(t, 0.2) < get_physics_process_delta_time(): sk9tr.append("%.1f pt%.0f v%.1f y%.1f" % [t, rad_to_deg(float(pv._sk.pitch_turned)), float(pv._sk.v), body.global_position.y])
	info.append("SK9 trace %s" % str(sk9tr))
	T["SK9 [Q4] a 20 m/s LOOP on the real rig: 360° (%.0f°) on the ice the whole way (attached %s), the body ON the trail every tick (worst %.3f m)" % [rad_to_deg(float(pv._sk.pitch_turned)), str(pv._sk.attached), worst_off]] = looped and bool(pv._sk.attached) and worst_off < 0.05
	T["SK10 [Q4] the VIEW rotated with it — upside down at the top (view up y %.2f), never faster than %.0f°/s (max %.0f°/s), the comfort vignette closing to %.2f" % [vmin_up, rad_to_deg(SK.OMEGA_MAX), max_rate, min_vig]] = vmin_up < -0.9 and max_rate <= rad_to_deg(SK.OMEGA_MAX) * 1.02 and min_vig < 0.8
	info.append("SK loop: %d sections, refused %d %s" % [sn.count_of(_me()), int(sn.stats.refused), str(sn.stats.get("why", {}))])
	# SK11 too slow: slide back
	await _sk_floor_reset(body, start + Vector3(-120, 0, 0))
	await _chord()
	pv._sk.v = 8.0
	var went_back := false; var ended := ""; t = 0.0
	while t < 9.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		var st2: Vector3 = pv._sk.get("t", Vector3.FORWARD); var su2: Vector3 = pv._sk.get("u", Vector3.UP)
		pv.test_skate_gaze = (st2 + su2).normalized()
		if float(pv._sk.get("v", 0.0)) < -0.5: went_back = true
		if went_back and absf(body.global_position.y - top) < 0.1: ended = "back on the floor"; break
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = -1.0      # (then: look level + brake, let the view settle)
	t = 0.0
	while t < 2.5:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	T["SK11 [Q4] at 8 m/s the loop fails: I SLIDE BACK down my trail (%s) to the floor (%s, y %.2f) — the view upright again (%.2f)" % [str(went_back), ended, body.global_position.y - top, (pv.view_up as Vector3).y]] = went_back and absf(body.global_position.y - top) < 0.15 and (pv.view_up as Vector3).y > 0.99
	# SK13 [Q3] a water JET while skating runs at the FIXED power: one jet, palm facing back, stick centre, the right stick pulled
	# fully back (which would throttle a jet down when not skating) — the thrust along the ice is 14 × 0.75 = 10.5 m/s²
	await _sk_floor_reset(body, start + Vector3(-200, 0, 0))
	await _chord()
	var hp2: Vector3 = body.global_position + Vector3(0, 1.3, 0)
	pv.test_palm = [hp2 + Vector3(-0.3, 0, 0.2), hp2 + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.BACK, Vector3.UP]
	await _jet_on(0)
	_inp(1, {"stick": Vector2(0, -1.0)})
	var vj0: float = float(pv._sk.v); t = 0.0
	while t < 1.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		var bp2: Vector3 = body.global_position + Vector3(0, 1.3, 0)
		pv.test_palm = [bp2 + Vector3(-0.3, 0, 0.2), bp2 + Vector3(0.3, 0, 0)]
	var vj1: float = float(pv._sk.v)
	T["SK13 [Q3] a jet while skating = FIXED power: +%.1f m/s in 1 s (10.5 m/s² − friction), throttles %s (the right stick pulled back changed nothing)" % [vj1 - vj0, str(pv.throttles)]] = vj1 - vj0 > 9.0 and vj1 - vj0 < 11.0 and is_equal_approx(float(pv.throttles[0]), 0.75) and is_equal_approx(float(pv.throttles[1]), 0.75)
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	pv.test_palm = [BASE + Vector3(-0.3, 0, 0), BASE + Vector3(0.3, 0, 0)]; pv.test_palm_dir = [Vector3.UP, Vector3.UP]
	# SK14 [spec] attacking WHILE skating: the hands are free — a punch into the pool fires a shot while I glide (0.6 m/s, so the
	# scripted fist stays in the riding pool; the punch is given relative to my moving body as the rig measures it)
	await _sk_floor_reset(body, start + Vector3(-240, 0, 0))
	await _chord()
	_set_pool(3.0); await _frames(3)
	pv._sk.v = 0.6
	var e14: int = pv.water_events.size()
	follow.call()
	await _fist(0, _pc() + Vector3(0, 0, 0.5))
	follow.call()
	var bv: Vector3 = body.velocity
	var c14 := _pc()
	var pal14: Array = pv.test_palm; pal14[0] = c14 + Vector3(0, 0, 0.5); pv.test_palm = pal14
	pv.test_hand_vel = [Vector3.FORWARD * 4.0 + bv, Vector3.ZERO]; pv.test_fist_fwd = [Vector3.FORWARD, Vector3.FORWARD]
	await _frames(2); follow.call()
	pal14 = pv.test_palm.duplicate(); pal14[0] = _pc(); pv.test_palm = pal14
	await _frames(2); follow.call()
	pal14 = pv.test_palm.duplicate(); pal14[0] = _pc() + Vector3(0, 0, 0.5); pv.test_palm = pal14; pv.test_hand_vel = [Vector3.ZERO, Vector3.ZERO]
	await _frames(4)
	await _unfist(0)
	var ev14 := _evs(e14)
	T["SK14 [spec] attacking while skating: a punch into my pool fires a shot (%s) and I am still skating on the ice (%s, attached %s)" % [str(ev14.filter(func(x): return x in ["shot", "empty", "dump"])), str(pv.skating), str(pv._sk.get("attached"))]] = ev14.has("shot") and pv.skating and bool(pv._sk.get("attached", false))
	_empty_pool()
	# SK12 loops OFF (the A/B switch)
	await _sk_floor_reset(body, start + Vector3(-160, 0, 0))
	Settings.set_value("water", "skate_loops", false)
	await _chord()
	pv._sk.v = 20.0
	var pmax := 0.0; var vu_min := 1.0; t = 0.0
	while t < 2.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		pv.test_skate_gaze = Vector3.UP
		pmax = maxf(pmax, rad_to_deg(asin(clampf((pv._sk.t as Vector3).y, -1, 1)))); vu_min = minf(vu_min, (pv.view_up as Vector3).y)
	T["SK12 loops OFF (water/skate_loops=false): looking straight up climbs at most 60° (%.1f°) and the view never rolls (%.3f)" % [pmax, vu_min]] = pmax <= 60.5 and vu_min > 0.999
	Settings.set_value("water", "skate_loops", true)
	# ================================================================ 7A §5 (s7a-skate-1115) — every root cause gets a guard
	# SK15 ★★ [guard] NEVER BELOW GROUND: full speed, then LOOK 60° DOWN for 5 s (Zeke 11-15 21:10: "if I look down I can ice
	# skate THROUGH THE WORLD", 6+ falls) — the feet never go under the floor's top, the ice never under it, still skating
	await _sk_floor_reset(body, start + Vector3(80, 0, 0))
	await _chord()
	pv.test_skate_stick = 1.0; t = 0.0
	while t < 2.5:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	var down60 := (Vector3.FORWARD * cos(deg_to_rad(60.0)) + Vector3.DOWN * sin(deg_to_rad(60.0))).normalized()
	var miny15 := 1e9; t = 0.0; pv.skate_stats.min_clear = INF
	var keys15 := {}
	for k in sn.secs: keys15[k] = true                                 # (only the sections laid during the look-down count)
	var e15: int = pv.water_events.size()
	while t < 5.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		pv.test_skate_gaze = down60
		miny15 = minf(miny15, body.global_position.y - top)
	var ice_low := 1e9
	for k in sn.secs:
		if not keys15.has(k): ice_low = minf(ice_low, minf((sn.secs[k].a as Vector3).y, (sn.secs[k].b as Vector3).y) - top)
	T["SK15 ★ [guard] looking 60° DOWN at speed for 5 s: the feet never go below the floor (lowest %.3f m), the ice's top never under it (lowest %.3f), still skating (%s), events %s" % [miny15, ice_low, str(pv.skating), str(_evs(e15).filter(func(x): return str(x).begins_with("skate_")).slice(0, 8))]] = miny15 > -0.02 and ice_low > -0.005 and pv.skating
	# SK16 [guard] the unasked PILLAR: while skating, an ice double-tap-hold + grip on both hands starts NO ice, NO blizzard,
	# NO stream (Zeke 21:18 "why did that pillar spawn right in front of me?")
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 0.0   # (coast: the floor is 350 m long)
	var e16: int = pv.water_events.size()
	var ist16 = pw.ice_streams
	await _dtap_hold([0, 1], 2.0)
	_inp(0, {"trigger": 1.0, "grip": 1.0}); _inp(1, {"trigger": 1.0, "grip": 1.0})
	await _secs(1.5)
	_inp(0, {}); _inp(1, {}); await _secs(0.2)
	var ev16 := _evs(e16)
	T["SK16 [guard] ice casts are OFF while skating: dtap-hold + grip both hands ⇒ no ice / blizzard / stream (%s)" % str(ev16.filter(func(x): return str(x).begins_with("ice") or str(x).begins_with("blizzard")))] = not ev16.has("ice_start") and not ev16.has("blizzard_on") and not (ist16 != null and ist16.streams.has(_me())) and pv.skating
	# SK17 [guard] JUMP on the ice (right A): off the ice upward, then back on (a landing on my trail or a new trail), still skating
	# (tf7b-1116) a CLEAN start, like every other SK: SK16 left me where the trail is refused near the ground — 3 refusals in the
	# 0.5 s settle ⇒ the stuck guard turned skating OFF before the A press (skate_stuck:refused, skate_off), so SK17 never jumped
	await _sk_floor_reset(body, start + Vector3(-180, 0, -100))      # (ON the 400 m floor: it ends at x ±200, z start −350…+50)
	await _chord()
	info.append("SK17 before: skating %s attached %s keys %s" % [str(pv.skating), str(pv._sk.get("attached")), str(pv._sk.keys().slice(0, 6))])   # (tf7b-1116)
	var e17a: int = pv.water_events.size()
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 0.5
	await _secs(0.5)
	info.append("SK17 settle: skating %s, events %s, inputs %s / %s" % [str(pv.skating), str(pv.water_events.slice(e17a).map(func(e): return "%s:%s" % [e.ev, str(e.get("why", ""))])), str(pv.test_input[0]), str(pv.test_input[1])])
	var e17: int = pv.water_events.size(); var y17: float = body.global_position.y; var hmax17 := 0.0
	_inp(1, {"ax": true}); await _frames(2); _inp(1, {})
	info.append("SK17 after A: skating %s attached %s hop %s ax_seen %s jumps %s ev %s" % [str(pv.skating), str(pv._sk.get("attached")), str(pv._sk.get("hop")), str(pv.get("_skate_ax")), str(pv.skate_stats.get("jumps")), str(_evs(e17))])   # (tf7b-1116)
	t = 0.0
	while t < 2.5:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		hmax17 = maxf(hmax17, body.global_position.y - y17)
	var ev17 := _evs(e17)
	T["SK17 [guard] A = a JUMP on the ice (%s): up %.2f m, then back on the ice (attached %s, %s)" % [str(ev17.slice(0, 6)), hmax17, str(pv._sk.get("attached")), str(ev17.filter(func(x): return x in ["skate_land", "skate_start"]))]] = ev17.has("skate_jump") and hmax17 > 0.5 and bool(pv._sk.get("attached", false)) and pv.skating and body.global_position.y - top > -0.02
	# SK18 [guard] SPRINT (arm swing / stick click): the stick tops out above V_STICK_MAX, never above V_SPRINT_MAX
	await _sk_floor_reset(body, start + Vector3(-100, 0, 0))
	await _chord()
	pv.test_skate_gaze = Vector3.FORWARD
	pv.test_skate_sprint = true; pv.test_skate_stick = 1.0; t = 0.0; var vmax18 := 0.0
	while t < 5.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		vmax18 = maxf(vmax18, float(pv._sk.get("v", 0.0)))
	pv.test_skate_sprint = false
	T["SK18 sprint: %.1f m/s in 5 s (> stick max %.0f, ≤ sprint max %.0f)" % [vmax18, SK.V_STICK_MAX, SK.V_SPRINT_MAX]] = vmax18 > SK.V_STICK_MAX + 2.0 and vmax18 <= SK.V_SPRINT_MAX + 0.3
	# SK19 [guard] a HARD BANK at speed (gaze 90° right, held 3 s): never off the ice (no detach / off_end / blocked / refusal)
	var e19: int = pv.water_events.size(); var ref19 := int(sn.stats.refused); var miny19 := 1e9
	pv.test_skate_stick = 1.0; t = 0.0
	while t < 3.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		pv.test_skate_gaze = (pv._sk.ht as Vector3).cross(Vector3.UP).normalized() if (pv._sk.get("ht") is Vector3) else Vector3.RIGHT
		miny19 = minf(miny19, body.global_position.y - top)
	var ev19 := _evs(e19)
	T["SK19 [guard] a hard banked turn at %.1f m/s for 3 s stays ON the ice (%s, refusals %d, lowest %.3f)" % [float(pv._sk.get("v", 0.0)), str(ev19.filter(func(x): return x in ["skate_detach", "skate_off_end", "skate_blocked", "skate_refused", "skate_ground_guard"])), int(sn.stats.refused) - ref19, miny19]] = bool(pv._sk.get("attached", false)) and not ev19.has("skate_detach") and not ev19.has("skate_off_end") and not ev19.has("skate_blocked") and int(sn.stats.refused) == ref19 and miny19 > -0.02
	# SK20 [guard] a RAMP: the trail climbs a 12° ramp ahead, never under its surface (ground clearance ≥ 0)
	await _sk_floor_reset(body, start + Vector3(120, 0, 0))
	var rp := _box(Vector3(start.x + 120, top, start.z - 30), Vector3(6, 0.4, 40))
	rp.rotation = Vector3(deg_to_rad(12.0), 0, 0)                      # (rises toward −z: the way I skate)
	await _frames(2)
	await _chord()
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 1.0; pv.skate_stats.min_clear = INF
	t = 0.0
	while t < 5.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
	T["SK20 [guard] skating up a 12° ramp: lowest clearance over the ground %.3f m (≥ 0), still skating (%s)" % [float(pv.skate_stats.min_clear), str(pv.skating)]] = float(pv.skate_stats.min_clear) >= -0.01 and pv.skating
	rp.queue_free()
	# SK21 [guard] NEVER TRAPPED: skate at a WALL with the gaze held at it — I never pass through it, and within 5 s skating
	# has turned itself off (skate_stuck) or I am free; then walking works (skating off)
	await _sk_floor_reset(body, start + Vector3(160, 0, 0))
	var wall := _box(Vector3(start.x + 160, top + 2.0, start.z - 12), Vector3(8, 4, 0.6))
	await _frames(2)
	await _chord()
	var e21: int = pv.water_events.size(); var zmin21 := 1e9
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 1.0; t = 0.0
	while t < 6.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		zmin21 = minf(zmin21, body.global_position.z)
	var ev21 := _evs(e21)
	T["SK21 [guard] skating into a WALL: never through it (closest z %.2f vs the wall's face %.2f) and never trapped — skating turned itself off (%s)" % [zmin21, start.z - 12 + 0.3, str(ev21.filter(func(x): return x in ["skate_blocked", "skate_refused", "skate_stuck", "skate_off"]))]] = zmin21 > start.z - 12 + 0.3 - 0.05 and ev21.has("skate_stuck") and not pv.skating
	wall.queue_free()
	# ================================================================ 7A sk2 (sk7a-skate2-1116) — skating can NEVER drop you
	# Zeke 11-16 00:5x: "you should never be able to fall off, because it should automatically create ice under you."
	# SK22 ★★ [guard] a too-slow LOOP 20 m up (12 m/s: past the equator, short of the top, look 60° up in my own frame until the top throws me off): THE CATCH lays
	# ice under me that same tick — no free fall longer than CATCH_GAP_S + 2 frames, and I never sink below where I started
	var hi := top + 20.0
	var pads: Array = []                                             # small pads 20 m (8 m) up to start from — the rest is air
	for px in [200.0, 240.0, 280.0]: pads.append(_box(Vector3(start.x + px, hi - 0.2, start.z), Vector3(3, 0.4, 3)))
	pads.append(_box(Vector3(start.x + 320, top + 8.0 - 0.2, start.z), Vector3(3, 0.4, 3)))
	await _frames(2)
	await _sk_floor_reset(body, start + Vector3(200, 20.0, 0))
	await _chord()
	pv._sk.v = 12.0; pv.test_skate_stick = 0.0
	var e22: int = pv.water_events.size(); var air22 := 0.0; var maxair22 := 0.0; var miny22 := 1e9; t = 0.0
	while t < 6.0:
		await get_tree().physics_frame; var dt22 := get_physics_process_delta_time(); t += dt22; follow.call()
		if pv._sk.get("t") is Vector3 and pv._sk.get("n") is Vector3:
			pv.test_skate_gaze = ((pv._sk.t as Vector3) * cos(deg_to_rad(60.0)) + (pv._sk.n as Vector3) * sin(deg_to_rad(60.0))).normalized() if t < 3.0 else (pv._sk.t as Vector3)
		if not bool(pv._sk.get("attached", false)) and not bool(pv._sk.get("hop", false)): air22 += dt22
		else: air22 = 0.0
		maxair22 = maxf(maxair22, air22); miny22 = minf(miny22, body.global_position.y - hi)
	var ev22 := _evs(e22)
	T["SK22 ★ [guard] a too-slow LOOP 20 m up: thrown off at the top (%s) and CAUGHT (%s): longest free fall %.3f s (≤ %.2f), lowest %.2f m vs the start, still skating (%s)" % [str(ev22.has("skate_detach")), str(ev22.has("skate_catch")), maxair22, SK.CATCH_GAP_S + 2.0 / 90.0, miny22, str(pv.skating)]] = \
		ev22.has("skate_catch") and maxair22 <= SK.CATCH_GAP_S + 2.5 / 90.0 and miny22 > -1.0 and pv.skating
	# SK23 ★ [guard] STUCK IN THE AIR never drops me: a wall 20 m up, stick + gaze into it — a block now STOPS me on my ice (it threw
	# me off: in the air a fall, then catch + block again = a slide down the wall); skating stays ON (never skate_stuck up here),
	# I don't sink; then looking 90° away re-lays a trail from rest and I skate free (skate_start why=unblock)
	await _sk_floor_reset(body, start + Vector3(240, 20.0, 0))
	var wall23 := _box(Vector3(start.x + 240, hi + 2.0, start.z - 8), Vector3(8, 6, 0.6))
	await _frames(2)
	await _chord()
	var e23: int = pv.water_events.size(); var miny23 := 1e9
	pv.test_skate_gaze = Vector3.FORWARD; pv.test_skate_stick = 1.0; t = 0.0
	while t < 5.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		miny23 = minf(miny23, body.global_position.y - hi)
	var ev23 := _evs(e23)
	info.append("SK23 events: %s" % str(pv.water_events.slice(e23).slice(0, 10).map(func(e): return "%s:%s" % [e.ev, str(e.get("why", e.get("by", "")))])))   # (tf7b-1116)
	var x23: float = body.global_position.x
	pv.test_skate_gaze = Vector3.RIGHT; t = 0.0
	while t < 2.0:
		await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
		miny23 = minf(miny23, body.global_position.y - hi)
	var freed23: bool = body.global_position.x - x23 > 1.0
	T["SK23 ★ [guard] wedged at a wall 20 m UP: blocked (%s), never turned off in the air (%s), still skating (%s), lowest %.2f m (≥ −0.1); looking away frees me (moved %.1f m right)" % [str(ev23.has("skate_blocked")), str(ev23.filter(func(x): return x in ["skate_stuck", "skate_stuck_air", "skate_off"])), str(pv.skating), miny23, body.global_position.x - x23]] = \
		(ev23.has("skate_blocked") or ev23.has("skate_stuck_air")) and not ev23.has("skate_stuck") and pv.skating and miny23 > -0.1 and freed23   # (tf7b-1116) the server refuses the trail INTO the wall first: a refused-end stall stops me on my ice like a block (443b714)
	wall23.queue_free()
	# SK24 ★ [guard] FALL DAMAGE: a skate DIVE from 20 m down to the floor (look 45° down at 12 m/s, the ground guard pulls me out)
	# never hurts — the SERVER's track fed my real head (damage.test_fall_heads) — while a deliberate skate-OFF 8 m up DOES
	# count the real ~8 m drop after (Zeke: skating never hurts while the trail is under you; falls after it do)
	var dmg24 = net.get_node_or_null("Damage")
	if dmg24 != null:
		var me24: int = dmg24._my_id()
		await _sk_floor_reset(body, start + Vector3(180, 20.0, -100))   # (tf7b-1116) over the FLOOR: at +280 there was no ground (the floor ends at ±200) — the dive could never land
		await _chord()
		pv._sk.v = 12.0; pv.test_skate_stick = 0.5
		dmg24.falls.clear(); var log0: int = dmg24.fall_log.size(); var hp0: float = dmg24.hp_of(dmg24.player_key(me24))
		var dn45 := (Vector3.FORWARD + Vector3.DOWN).normalized(); t = 0.0
		while t < 5.0:
			await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
			pv.test_skate_gaze = dn45 if t < 3.0 else Vector3.FORWARD
			dmg24.test_fall_heads = {me24: body.global_position + (pv.view_up as Vector3) * 1.7}
		var dive_logs: int = dmg24.fall_log.size() - log0
		var hp_dive: float = dmg24.hp_of(dmg24.player_key(me24))
		# … then up on a level trail 8 m over the floor, skating OFF (B+Y) mid-air: a normal fall
		await _sk_floor_reset(body, start + Vector3(170, 8.0, -250))    # (tf7b-1116) over the floor (+320 was past its edge: a fall to −∞)
		await _chord()
		pv._sk.v = 3.0; pv.test_skate_stick = 0.0; pv.test_skate_gaze = Vector3.FORWARD
		t = 0.0
		while t < 1.0:
			await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
			dmg24.test_fall_heads = {me24: body.global_position + (pv.view_up as Vector3) * 1.7}
		var log1: int = dmg24.fall_log.size()
		await _chord()                                                   # skating OFF, 8 m up
		# (tf7b-1116) skating OFF keeps the path (SK7 [spec]): I STAND on my ice 8 m up — no fall. Step off its side (2.5 m) = a
		# real 8 m fall, which counts (the trail is no longer under me)
		await _frames(3)
		var y_before: float = body.global_position.y
		# (tf7b-1116) MEASURED: the "8 m up" reset is mid-air, and skating ON while falling is a DIVE (SK6) — I level out ~5 m lower,
		# feet ~2.9 m over the floor: under FALL_SAFE_M (3 m) ⇒ correctly no damage. Step off the ice to feet 9 m over the floor
		# (a teleport re-anchors the fall track) ⇒ a real 9 m drop, which must count
		var off24: Vector3 = body.global_position + Vector3(2.5, 0, 0); off24.y = top + 9.0
		body.teleport(Transform3D(Basis(), off24)); body.velocity = Vector3.ZERO   # (the rig re-syncs a bare position write)
		pv.test_head = body.global_position + Vector3.UP * 1.7
		var tk24 := ["before %.2f after %.2f" % [y_before, body.global_position.y]]
		t = 0.0; var tr24 := []
		while t < 3.0:
			await get_tree().physics_frame; t += get_physics_process_delta_time(); follow.call()
			dmg24.test_fall_heads = {me24: body.global_position + (pv.view_up as Vector3) * 1.7}
			if tk24.size() < 30: tk24.append("%.3f %.2f vu%.2f" % [t, body.global_position.y, (pv.view_up as Vector3).y])
			if tr24.size() < 12 and fmod(t, 0.25) < get_physics_process_delta_time(): tr24.append("%.2f y%.2f sk%s ice%s" % [t, body.global_position.y, str(pv.skating), str(Net.powers.skate.on_own_trail(Net.powers.my_key(), dmg24.test_fall_heads[me24]) if Net.powers and Net.powers.get("skate") else "?")])
		info.append("SK24 skate-off trace: %s · track %s · log %s" % [str(tr24), str(dmg24.falls.get(me24, {})), str(dmg24.fall_log.slice(-3))])   # (tf7b-1116)
		info.append("SK24 ticks: %s" % str(tk24))
		dmg24.test_fall_heads = {}
		var off_logs: Array = dmg24.fall_log.slice(log1)
		T["SK24 ★ [guard] FALL DAMAGE: a 20 m skate dive down my own trail ⇒ %d falls logged, HP %.1f → %.1f (none); a skate-OFF 8 m up ⇒ a real fall counted (%s)" % [dive_logs, hp0, hp_dive, str(off_logs)]] = \
			dive_logs == 0 and is_equal_approx(hp0, hp_dive) and off_logs.size() == 1 and float(off_logs[0].drop) > 6.0
		if pv.skating: await _chord()
	else:
		T["SK24 the Damage node exists"] = false
	for pd in pads: (pd as Node).queue_free()
	pv.test_skate_stick = 0.0
	await _sk_floor_reset(body, start)
	info.append("SK end: refused %d %s · %s" % [int(sn.stats.refused), str(sn.stats.get("why", {})), str(sn.log.filter(func(e): return str(e.ev) == "refused").slice(-5))])
	pv.test_skate_gaze = null; pv.test_skate_stick = null
	pv.test_head = BASE + Vector3(0, 0.5, 0.3)
	floor.queue_free()

# ---------------------------------------------------------------- (7A NEW, t7a-tentacles-1115, list: 7A) WATER TENTACLES
func _tev_names(from: int) -> Array: return pv.tent_events.slice(from).map(func(e): return e.ev)
func _tent_cast(i: int) -> void:
	var poses := [[false, false], [false, false]]
	poses[i] = [true, false]; pv.test_tent_pose = poses.duplicate(true)
	_inp(i, {"grip": 1.0}); await _secs(0.2)                          # base stance + HOLD GRIP
	poses[i] = [false, true]; pv.test_tent_pose = poses.duplicate(true)
	await _secs(0.25)                                                 # lift the hand (the Wall's raised hand)
	_inp(i, {}); await _secs(0.3)                                     # let go of the grip
	pv.test_tent_pose = [[false, false], [false, false]]

func _tentacles() -> void:
	var tc = pw.tentacles
	_empty_pool()
	pv.test_tent_aim = [Vector3.FORWARD, Vector3.FORWARD]
	var e0: int = pv.tent_events.size()
	await _tent_cast(1)
	T["TN1 [spec 22:25] base + grip → raise → let go = a tentacle on THAT hand only, FREE (pool %.1f) %s" % [wc.my_pool(), str(_tev_names(e0))]] = tc.mine(1) and not tc.mine(0) \
		and _tev_names(e0).has("arm") and _tev_names(e0).has("raise") and _tev_names(e0).has("cast") and wc.my_pool() < 1e-6
	var pk = pv._pk(1)
	T["TN2 the XR Tools pickup is OFF on the tentacle hand (its grip is the dismiss), on for the other"] = pk != null and not pk.enabled and pv._pk(0).enabled
	var w0: int = pv.water_events.size()
	_inp(1, {"trigger": 1.0}); await _secs(0.15); _inp(1, {"trigger": 1.0, "grip": 1.0}); await _secs(0.3); _inp(1, {}); await _secs(0.2)
	T["TN3 [GUARD: the button mask] trigger THEN grip on the tentacle hand is NOT a jet (water events %s) and doesn't dismiss" % str(_evs(w0))] = not _evs(w0).has("jet_on") and tc.mine(1)
	await _tent_cast(0)
	T["TN4 [spec: one OR both] the other hand casts its own: both out"] = tc.mine(0) and tc.mine(1)
	# the swing: a wall where hand 1's tip rests, trigger held
	var wall := _box(BASE + Vector3(0.3, -0.2, -2.3), Vector3(1.2, 1.2, 0.3))
	await _secs(1.0)
	e0 = pv.tent_events.size()
	_inp(1, {"trigger": 1.0}); await _secs(0.3)
	T["TN5 [spec: swing] the tip on a wall + TRIGGER = it holds the world: my PRIVATE sling is on (no web strand: the web sling is off) %s" % str(_tev_names(e0))] = \
		_tev_names(e0).has("anchor") and pv.tent_sling.is_on(1) and not pv.web.is_on(1)
	_inp(1, {}); await _secs(0.2)
	T["TN6 trigger up = it lets go (the swing ends)"] = not pv.tent_sling.is_on(1) and tc.anchor[1] == null
	wall.queue_free()
	# the dismiss: a fresh grip held ~1 s
	e0 = pv.tent_events.size()
	_inp(1, {"grip": 1.0}); await _secs(0.6)
	var still: bool = tc.mine(1)
	await _secs(0.6); _inp(1, {}); await _secs(0.3)
	T["TN7 [spec 22:28] a grip held ~1 s (not 0.6) = the dismiss buzz → it goes back; the pickup comes back %s" % str(_tev_names(e0))] = still and _tev_names(e0).has("dismiss") \
		and not tc.mine(1) and pv._pk(1).enabled
	pw.pick("fire"); await _secs(1.0)
	T["TN8 [GUARD] a power switch ends the other one (server + mine), its pickup back on"] = not tc.mine(0) and pv._pk(0).enabled and not tc.server_k.has(tc.key_of(_me(), 0))
	pw.pick("water"); await _secs(0.3)
	pv.test_tent_aim = null

# ---------------------------------------------------------------- (7A tentacles) mp/tentmp: "Aqua" whips, "Watcher" sees it
func _mp_tentacler() -> void:
	var tc = pw.tentacles
	await _online_wait()
	pw.pick("water")
	for i in 40:
		if pw.mine() == "water": break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout
	for i in 100:
		if net.names.values().has("Watcher"): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.5).timeout
	_say("TENT ask")
	tc.ask(1, true)
	for i in 30:
		if tc.mine(1): break
		await get_tree().create_timer(0.1).timeout
	T["Q1 the server granted my tentacle (FREE: pool %.1f)" % wc.my_pool()] = tc.mine(1)
	# whip it for 3 s from where my body is (a desktop bot: the palm off its head pose), streaming the shape
	var t := 0.0
	var sent0: int = int(tc.stats.shapes_tx)
	while t < 3.0:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time(); t += dt
		var pose := _mypose()
		var hx: Transform3D = pose.get("right", pose.get("head", Transform3D()))
		var ang := sin(t * 4.0) * 1.2
		var aim := Vector3(sin(ang), 0, -cos(ang))
		tc.step_mine(dt, [hx.origin, hx.origin], [aim, aim], [false, false], Vector3(0, -9.8, 0))
	var sent: int = int(tc.stats.shapes_tx) - sent0
	T["Q2 the shape went out at ~15 Hz for 3 s (%d packets, want 30-54)" % sent] = sent >= 30 and sent <= 54
	_say("TIP %s" % str((tc.my_chain(1).p as PackedVector3Array)[11]))
	_say("FORGE far shape")
	for k in 3: tc._shape_up.rpc_id(1, 1, Vector3(0, 30, 0), Vector3(0, 30, -40), 0); await get_tree().create_timer(0.1).timeout
	_say("FORGE bad hand"); tc._tent_up.rpc_id(1, 5, true)
	await get_tree().create_timer(0.5).timeout
	_say("TENT dismiss"); tc.ask(1, false)
	for i in 30:
		if not tc.mine(1): break
		await get_tree().create_timer(0.1).timeout
	T["Q3 the dismiss: gone (the server's word)"] = not tc.mine(1)
	_say("SWITCH web"); pw.pick("web")
	for i in 40:
		if pw.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.6).timeout
	tc._tent_up.rpc_id(1, 0, true)                                    # forged: no water any more
	await get_tree().create_timer(1.0).timeout
	T["Q4 a forged tentacle without the water power never appears"] = not tc.mine(0)
	_say("TENTACLER DONE")
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for i in 600:
		if FileAccess.file_exists("/tmp/wp_caster_stop"): break
		await get_tree().create_timer(0.1).timeout

func _mp_tent_watcher() -> void:
	var tc = pw.tentacles
	tc.step_others = true                                             # (a headless bot: draw nothing, but DO follow the shape)
	await _online_wait()
	var t := 0.0
	var secs := float(OS.get_environment("WP_WATCH_S")) if OS.get_environment("WP_WATCH_S") != "" else 60.0
	var was := {}
	var dev_max := 0.0; var dev_n := 0
	while t < secs and not FileAccess.file_exists("/tmp/wp_watch_stop"):
		await get_tree().create_timer(0.1).timeout; t += 0.1
		var now := {}
		for key in tc.tents:
			var e: Dictionary = tc.tents[key]
			if bool(e.gone): continue
			now[key] = true
			if e.ch != null and e.tip_t != null and int(e.mode) != 3:
				dev_max = maxf(dev_max, (e.ch.p[e.ch.p.size() - 1] as Vector3).distance_to(e.tip_t)); dev_n += 1
		for key in now: if not was.has(key): print("[wptest] TENT_SEEN ", JSON.stringify({"who": str(net.names.get(int(str(key).get_slice(":", 0)), "")), "hand": int(str(key).get_slice(":", 1)), "on": true}))
		for key in was: if not now.has(key): print("[wptest] TENT_SEEN ", JSON.stringify({"who": str(net.names.get(int(str(key).get_slice(":", 0)), "")), "hand": int(str(key).get_slice(":", 1)), "on": false}))
		was = now
	print("[wptest] END ", JSON.stringify({"shapes_rx": int(tc.stats.shapes_rx), "dev_max": snappedf(dev_max, 0.001), "dev_n": dev_n, "live": tc.tents.size()}))
	print("[wptest] WATCH DONE")


# ---------------------------------------------------------------- (8B fb8b-water-1120) mp/water8bmp — "Aqua" (a) + "Brook" (b)
## a: makes a FULL pool; b: makes 3 u and walks up beside a ⇒ the server LINKS the pools (each 6.5 u, both peers see it) · b walks
## 4 m away ⇒ unlinked, still 6.5 each · a shoots at b ⇒ b BACKs it (earth's base → ball, sent as a real bend), then WASHes it
## inside 2 s ⇒ both peers see it held and redirected at × 1.25 · a shoots again ⇒ b PARRIES it ⇒ a puddle on both peers.
func _id_of(nm: String) -> int:
	for id in net.names: if str(net.names[id]) == nm: return int(id)
	return -1

func _flag(f: String) -> void: var h := FileAccess.open("/tmp/w8b_" + f, FileAccess.WRITE); h.store_string("1")
func _wait_flag(f: String, s := 60.0) -> bool:
	var t := 0.0
	while t < s:
		if FileAccess.file_exists("/tmp/w8b_" + f): return true
		await get_tree().create_timer(0.1).timeout; t += 0.1
	return false

func _make8b(u: float) -> void:
	var h := 0
	for i in 60:
		if wc.my_pool() >= u - 1e-3: return
		wc.gen(h); h = 1 - h
		await get_tree().create_timer(0.3).timeout

func _pools_seen(a: int, b: int, u: float) -> bool:
	return absf(float(wc.pools.get(a, 0.0)) - u) < 1e-2 and absf(float(wc.pools.get(b, 0.0)) - u) < 1e-2

func _mp8b_start() -> void:
	await _online_wait()
	pw.pick("water")
	for i in 40:
		if pw.mine() == "water": break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout

func _mp8b_a() -> void:
	await _mp8b_start()
	var bid := -1
	for i in 600:                                                      # (a client boots in ~30 s: wait for Brook to JOIN)
		bid = _id_of("Brook")
		if bid >= 0 and net._remotes.get(bid) != null and not net._remotes[bid]._buf.is_empty(): break
		await get_tree().create_timer(0.2).timeout
	_say("BROOK ID %d" % bid)
	await _wait_flag("b_apart", 90.0)                                   # Brook stands 5 m off first (the spawns are ~1 m apart)
	await _make8b(10.0)
	T["A0 a full pool (10 u, the server's word)"] = await _wait_pool(10.0)
	_flag("a_full")
	await _wait_flag("b_near", 60.0)
	var me: int = pw.my_key()
	var linked := false
	for i in 60:
		if _pools_seen(me, bid, 6.5): linked = true; break
		await get_tree().create_timer(0.1).timeout
	T["A1 DK-D8-33 beside a teammate with water: LINKED — both books 6.5 u on MY screen (%.2f / %.2f)" % [float(wc.pools.get(me, 0.0)), float(wc.pools.get(bid, 0.0))]] = linked
	_flag("a_linked")
	await _wait_flag("b_away", 60.0)
	await get_tree().create_timer(1.5).timeout
	T["A2 walked apart: each keeps 6.5 u (%.2f / %.2f)" % [float(wc.pools.get(me, 0.0)), float(wc.pools.get(bid, 0.0))]] = _pools_seen(me, bid, 6.5)
	# shots at Brook (b BACKs / WASHes the first, PARRIES the second)
	for round_ in ["back", "parry"]:
		await _wait_flag("b_ready_" + round_, 60.0)
		var r = net._remotes.get(bid)
		var pose := _mypose()
		var hand: Vector3 = (pose.get("right", Transform3D()) as Transform3D).origin
		if r != null and not r._buf.is_empty():
			var bh: Vector3 = (r._buf.back()[1] as Transform3D).origin
			wc._shot_last.clear()
			var d := bh - hand
			_say("SHOT %s at Brook dist %.2f" % [round_, d.length()])
			wc.shoot(1, hand, (d.normalized() + Vector3(0, 0.02 * d.length(), 0)).normalized(), 4.0)   # 16 m/s: ~0.3 s, it arrives near head height
		else: _say("NO BROOK POSE")
		_flag("a_shot_" + round_)
		await get_tree().create_timer(3.0).timeout
	var hs: Array = wc.wbend_log.filter(func(e): return str(e.ev) == "hold_seen")
	var rs: Array = wc.wbend_log.filter(func(e): return str(e.ev) == "redir_seen")
	T["A3 I SAW Brook catch my shot (hold_seen %d) and send it back × 1.25 (redir_seen %s)" % [hs.size(), str(rs)]] = hs.size() >= 1 and rs.size() >= 1 and absf(float(rs[0].u) - 1.25) < 1e-3
	_say("A DONE")
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for i in 300:
		if FileAccess.file_exists("/tmp/w8b_stop"): break
		await get_tree().create_timer(0.1).timeout

func _bend_steps_at(rows: Array, feet: Vector3, face: Vector3) -> Array:
	var rec = load("res://scripts/pose_recognizer.gd").new()
	var yaw := atan2(-face.x, -face.z)
	var out := []
	for row in rows:
		var h := Transform3D(Basis(Vector3.UP, yaw), Vector3(feet.x, feet.y + rec.target_head_y(str(row[1])), feet.z))
		var w: Dictionary = rec.target_world(str(row[1]), false, h, feet.y)
		out.append([float(row[0]), h, w.left, w.right, feet.y])
	return out

func _mp8b_b() -> void:
	await _mp8b_start()
	var aid := -1
	for i in 600:
		aid = _id_of("Aqua")
		if aid >= 0 and net._remotes.get(aid) != null and not net._remotes[aid]._buf.is_empty(): break
		await get_tree().create_timer(0.2).timeout
	var pl0 = net.world.player
	var ar0 = net._remotes.get(aid)
	var ah0: Vector3 = (ar0._buf.back()[1] as Transform3D).origin if ar0 != null and not ar0._buf.is_empty() else pl0.global_position
	pl0.global_position = Vector3(ah0.x + 5.0, pl0.global_position.y, ah0.z)   # 5 m off BEFORE any water (spawns are ~1 m apart)
	await get_tree().create_timer(1.5).timeout
	_flag("b_apart")
	await _make8b(3.0)
	T["B0 3 u (the server's word)"] = await _wait_pool(3.0)
	await _wait_flag("a_full", 90.0)
	var pl = net.world.player
	var ar = net._remotes.get(aid)
	var ah: Vector3 = (ar._buf.back()[1] as Transform3D).origin if ar != null and not ar._buf.is_empty() else Vector3.INF
	_say("AQUA HEAD %s ME %s" % [str(ah), str(pl.global_position)])
	if ah.is_finite(): pl.global_position = Vector3(ah.x + 1.0, pl.global_position.y, ah.z)
	await get_tree().create_timer(1.0).timeout
	_flag("b_near")
	var me: int = pw.my_key()
	var linked := false
	for i in 60:
		if _pools_seen(aid, me, 6.5): linked = true; break
		await get_tree().create_timer(0.1).timeout
	T["B1 DK-D8-33 beside Aqua: LINKED, ¼ + full ⇒ each 6.5 u on MY screen (%.2f / %.2f)" % [float(wc.pools.get(aid, 0.0)), float(wc.pools.get(me, 0.0))]] = linked
	await _wait_flag("a_linked", 30.0)
	pl.global_position = Vector3(ah.x + 5.0, pl.global_position.y, ah.z)
	await get_tree().create_timer(1.5).timeout
	_flag("b_away")
	T["B2 walked apart: each keeps 6.5 u (%.2f / %.2f)" % [float(wc.pools.get(aid, 0.0)), float(wc.pools.get(me, 0.0))]] = _pools_seen(aid, me, 6.5)
	for round_ in ["back", "parry"]:
		_flag("b_ready_" + round_)
		await _wait_flag("a_shot_" + round_, 30.0)
		var feet: Vector3 = pl.global_position
		var face := Vector3(ah.x - feet.x, 0, ah.z - feet.z).normalized()
		var sent := false
		var t := 0.0
		while t < 3.0 and not sent:
			await get_tree().physics_frame; t += get_physics_process_delta_time()
			var myh: Vector3 = feet + Vector3(0, 1.6, 0)
			for k in wc.parcels:
				var pb: Dictionary = wc.parcels[k]
				if int(pb.owner) != aid or pb.has("held"): continue
				var dd: float = (pb.pos as Vector3).distance_to(myh)
				if dd > 1.45: continue
				if round_ == "back":
					net.powers.fire.bend("back", _bend_steps_at([[-0.5, "base"], [0.0, "ball"]], feet, face))
					_say("SENT back at %.2f m" % dd)
					await get_tree().create_timer(0.6).timeout
					net.powers.fire.bend("wash", _bend_steps_at([[0.0, "straight"]], feet, face))
					_say("SENT wash")
				else:
					net.powers.fire.bend("wparry", _bend_steps_at([[0.0, "parry"]], feet, face))
					_say("SENT wparry at %.2f m" % dd)
				sent = true; break
		T["B3 %s: Aqua's shot came within reach and I sent the move" % round_] = sent
		await get_tree().create_timer(2.0).timeout
	var hs: Array = wc.wbend_log.filter(func(e): return str(e.ev) == "hold_seen")
	var rs: Array = wc.wbend_log.filter(func(e): return str(e.ev) == "redir_seen")
	T["B4 my BACK held it on my screen (hold_seen %d) and my WASH sent it × 1.25 (redir_seen %s)" % [hs.size(), str(rs)]] = hs.size() >= 1 and rs.size() >= 1 and absf(float(rs[0].u) - 1.25) < 1e-3
	_say("B DONE")
	for k in T: print("[wptest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for i in 300:
		if FileAccess.file_exists("/tmp/w8b_stop"): break
		await get_tree().create_timer(0.1).timeout
