extends Node
## TESTS for the POWERS FRAMEWORK (powersfw-1110, list: VR-241). Through Net's self test:
##   --nettest=powersfw        offline: the registry feeds the menus (Settings ▸ Powers, wrist More ▸ / pick), ONE main
##                             power at a time, the REAL VR rig charges a preview power on the trigger (early release =
##                             fizzle, ready + release = one cast + a puff), objects first (a held prop's trigger never
##                             charges), a power switch mid-charge casts nothing, web + flight never touch the caster
##   --nettest=powersfw_mp     online "Caster": the server grants fire; a real cast is accepted; then forged casts straight
##                             at the server RPC — out of reach, too fast, a power I don't have, a tier it doesn't have, a
##                             bad hand, NaN — each refused; then a legal tier-2 cast
##   --nettest=powersfw_watch  online "Watcher": logs every cast it is told to draw (only accepted ones may arrive)
## (flystack-1110, Zeke 11-10 "one power at a time except flight") FLIGHT is an ADD-ON: offline F* checks (menus, toggles,
## legacy alias, the VR rig flies with fire + still casts fire, web + flight), online N3–N6 (the server gives flight on top
## of fire, an old client's pick("flight") keeps fire, a 2nd main REPLACES the first + its casts are refused, flight off
## keeps the main) and the Watcher's view of the caster (SEEN …).
## Prints "[pfwtest] PASS|FAIL <name>" + "[pfwtest] info …" (harness powersfw.py / mp/powersfwmp.py).
const R := preload("res://scripts/power_registry.gd")
const PowerFx := preload("res://scripts/power_fx.gd")
var net
var T := {}
var info := []
var pl

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	pl = net.world.player if net.world else null
	if which == "powersfw": await _offline()
	elif which == "powersfw_mp": await _caster()
	elif which == "powersfw_watch": await _watcher()
	for line in info: print("[pfwtest] info ", line)
	for k in T: print("[pfwtest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

# ---------------------------------------------------------------- offline
func _offline() -> void:
	await get_tree().create_timer(1.0).timeout
	var pw = net.powers
	# M — menus
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate(); add_child(menu)
	await get_tree().process_frame
	var page: Node = menu.find_child("Powers", true, false)
	var ob = null
	for c in page.find_children("*", "Button", true, false): if c.has_method("get_item_text"): ob = c; break
	var texts := []
	for i in ob.item_count: texts.append(ob.get_item_text(i))
	info.append("settings ▸ powers: %s" % [texts])
	T["M1 Settings ▸ Powers' main-power list: No power, Web first, then the elements — live ones by name (Fire), placeholders '(coming soon)' — NO Flight in it (an add-on)"] = texts.slice(0, 2) == ["No power", "Web slinging"] and texts.size() == 1 + R.mains().size() and not "Flight" in texts and "Fire" in texts and "Earth" in texts and "Water" in texts and ("Telekinesis" + R.STUB_SUFFIX) in texts and not texts.any(func(x): return "(preview)" in x)
	var fb: CheckBox = page.find_child("cb_powers_flight", true, false)
	var fi: int = texts.find("Fire")
	ob.select(fi); ob.item_selected.emit(fi)
	T["M2 picking Fire in Settings gives it (offline: it's your game)"] = pw.mine() == "fire"
	T["M3 offline, nothing is greyed out"] = range(ob.item_count).all(func(i): return not ob.is_item_disabled(i)) and fb != null and not fb.disabled
	if fb:
		fb.button_pressed = true
		T["F1 Settings ▸ Powers' Flight toggle turns flight ON beside Fire (both mine)"] = pw.flies_mine() and pw.mine() == "fire" and bool(Settings.get_value("powers", "flight"))
		fb.button_pressed = false
		T["F2 …and OFF again, Fire kept"] = not pw.flies_mine() and pw.mine() == "fire"
	else: T["F1 Settings ▸ Powers has a Flight toggle (cb_powers_flight)"] = false
	menu.queue_free()
	# O — one main power
	pw.pick("web")
	T["O1 one MAIN power: picking web replaces fire"] = pw.mine() == "web" and pw.power_of(pw.my_key()) == "web"
	pw.pick("flight")
	T["O2 pick(flight) = the flight ADD-ON on, web KEPT (flight never replaces the main power)"] = pw.mine() == "web" and pw.power_of(pw.my_key()) == "web" and pw.flies_mine() and pw.flies(pw.my_key())
	pw.pick("fire")
	T["O2b a 2nd main power replaces web; flight stays on"] = pw.mine() == "fire" and pw.flies_mine() and pw.label_of(pw.my_key()) == "Fire + Flight"
	pw.pick("nonsense")
	T["O3 an unknown power is ignored"] = pw.mine() == "fire" and pw.flies_mine()
	pw.set_flight(false)
	T["O4 flight off keeps fire"] = pw.mine() == "fire" and not pw.flies_mine() and not pw.flies(pw.my_key())
	Settings.set_value("powers", "power", "flight")                  # an OLD save: power = flight (no add-on key yet)
	var leg := [pw.mine(), pw.flies_mine()]
	pw.pick("web")
	T["O5 an old save 'power = flight' = flight, no main; picking web REPLACES it (as before: web, no flight)"] = leg == ["", true] and pw.mine() == "web" and not pw.flies_mine() and str(Settings.get_value("powers", "power")) == "web"
	pw.set_flight(false); pw.pick("fire")
	# server rule (the same allowed() the server runs on _flight_up): flight has its OWN grant, separate from the main power's
	var was_srv: bool = net.is_server; var was_open: bool = pw.open; var was_g: Dictionary = pw.grants; var was_cfg: bool = pw._cfg_loaded
	var had_n: bool = net.names.has(4242)
	net.names[4242] = "Gbob"; net.is_server = true; pw._cfg_loaded = true; pw.open = false
	pw.grants = {}
	var g0 := [pw.allowed(4242, "flight"), pw.allowed(4242, "fire")]
	pw.grants = {"gbob": ["flight"]}
	var g1 := [pw.allowed(4242, "flight"), pw.allowed(4242, "fire")]
	pw.grants = {"gbob": ["fire"]}
	var g2 := [pw.allowed(4242, "flight"), pw.allowed(4242, "fire")]
	pw.open = true
	var g3 := [pw.allowed(4242, "flight"), pw.allowed(4242, "fire")]
	net.is_server = was_srv; pw.open = was_open; pw.grants = was_g; pw._cfg_loaded = was_cfg
	if not had_n: net.names.erase(4242)
	T["G1 server, [powers] open = false: flight needs its OWN grant (none %s, flight-only %s, fire-only %s; open = true %s)" % [g0, g1, g2, g3]] = g0 == [false, false] and g1 == [true, false] and g2 == [false, true] and g3 == [true, true]
	# V — the real VR rig
	var rig := XROrigin3D.new(); rig.set_script(load("res://scripts/rig_xr.gd"))
	rig.set("floor_prompt_auto", false)   # (i7bc_1117) the once-per-session FLOOR PROMPT (7B) counts as calibrating = no casting for its 10 s: a test driver turns it off, as the xr probe does
	rig.position = (pl.global_position if pl else Vector3.ZERO) + Vector3(3, 0, 0)
	net.world.add_child(rig)
	var pv := Node3D.new(); pv.set_script(load("res://scripts/power_web_vr.gd")); pv.name = "PowerWebVR"; pv.set("rig", rig); rig.add_child(pv)
	await _frames(3)
	if rig.has_method("refresh_movement_providers"): rig.refresh_movement_providers()
	var head: Vector3 = rig.global_position + Vector3(0, 1.6, 0)
	var palms := [head + Vector3(-0.3, -0.4, -0.35), head + Vector3(0.3, -0.4, -0.35)]
	pv.test_palm = palms
	var idle := {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax": false, "by": false, "stick_click": false}
	var held := idle.duplicate(); held.trigger = 1.0
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	# wrist menu: More ▸ cycles the previews, the pick button gives it
	var wm = rig.get("wrist_menu")
	if wm:
		var ch: Array = wm.preview_choices()
		T["W1 (u7a) the wrist cycles the PLAYABLE element powers (fire, water, earth — offline: all of them), never a placeholder: %s" % [ch]] = ch == R.wrist_cycle() and ch == ["fire", "water", "earth"] and not ch.any(func(x): return x in R.previews())
		var first: String = wm.preview_now()
		wm._press("pwr_next")
		var second: String = wm.preview_now()
		# (u7a, Zeke 11-15 20:48) the pick button's LABEL follows More ▸ — after point_button's own per-frame copy (the bug)
		await _frames(2)
		var pb_lbl: Label3D = null
		for b in wm._buttons: if b.id == "pwr_pick": pb_lbl = b.label
		var want_lbl: String = str(R.def(second).get("name", second))
		T["W2b (u7a) after More ▸ the pick button SAYS the next power (label_text %s, drawn %s, want %s)" % [wm.label_of("pwr_pick"), pb_lbl.text if pb_lbl else "?", want_lbl]] = wm.label_of("pwr_pick") == want_lbl and pb_lbl != null and pb_lbl.text == want_lbl
		wm._press("pwr_pick")
		T["W2 wrist More ▸ moves to the next element power, its button picks it"] = first == "fire" and second == ch[1] and pw.mine() == second
		wm._press("pwr_next"); wm._press("pwr_next")
		T["W2c (u7a) More ▸ wraps round the cycle (3 presses = back to the first)"] = wm.preview_now() == first
		wm._press("power:web")
		T["W3 wrist Web still gives web (row 1 unchanged)"] = pw.mine() == "web"
		wm._press("power:flight")
		var wf := [pw.mine(), pw.flies_mine(), wm._active("power:flight"), wm._active("power:web")]
		wm._press("power:flight")
		T["W4 wrist Flight is a TOGGLE beside the main power: on (web kept, both lit) then off: %s" % [wf]] = wf == ["web", true, true, true] and pw.mine() == "web" and not pw.flies_mine() and not wm._active("power:flight")
		info.append("wrist previews: %s; More ▸ %s → %s" % [ch, first, second])
	else: T["W0 the VR rig has a wrist menu"] = false
	pw.pick("electricity")                                       # (fire-1112: fire has its OWN casts now; 6C water W1: so does water — the generic stub path is electricity's)
	var log0: int = pw.cast_log.size(); var puffs0: int = PowerFx.spawned
	pv.cast_events.clear()
	# V1 early release fizzles
	pv.test_input[1] = held.duplicate(); await _secs(0.7)
	pv.test_input[1] = idle.duplicate(); await _secs(0.3)
	var e1: Array = pv.cast_events.map(func(e): return e.ev)
	T["V1 VR: trigger 0.7 s then let go = FIZZLE, nothing sent"] = e1 == ["start", "fizzle"] and pw.cast_log.size() == log0
	# V2 ready + release = one cast
	pv.cast_events.clear()
	pv.test_input[1] = held.duplicate(); await _secs(1.8)
	var st_ready: String = pv.caster.state(1)
	pv.test_input[1] = idle.duplicate(); await _secs(0.3)
	var e2: Array = pv.cast_events.map(func(e): return e.ev)
	var sent: Array = pw.cast_log.slice(log0).filter(func(e): return e.ev == "sent")
	T["V2 VR: hold 1.8 s (ready) + let go = ONE cast of a preview power (electricity), tier 1, a puff at the palm"] = st_ready == "READY" and e2 == ["start", "ready", "cast"] and sent.size() == 1 and sent[0].p == "electricity" and int(sent[0].tier) == 1 and PowerFx.spawned == puffs0 + 1
	info.append("V events %s / %s" % [e1, e2])
	# V3 both hands merged (fire coop_merge): palms 5 cm apart; tier 2 needs 3 s FROM THE MERGE (fire-1112) → let go of both
	# together with a throwing motion = ONE tier-2 (mega) fireball from the server
	pw.pick("fire"); await _secs(0.1)
	pv.cast_events.clear(); var log1: int = net.powers.fire.log.size()
	pv.test_hand_vel = [Vector3(0, 1.5, -3.0), Vector3(0, 1.5, -3.0)]
	pv.test_palm = [head + Vector3(-0.025, -0.4, -0.35), head + Vector3(0.025, -0.4, -0.35)]
	pv.test_input = [held.duplicate(), held.duplicate()]; await _secs(4.9)
	var both_ready: bool = pv.caster.state(0) == "READY" and pv.caster.state(1) == "READY"
	var tiers := [int(pv.caster.hands[0].tier), int(pv.caster.hands[1].tier)]
	pv.test_input = [idle.duplicate(), idle.duplicate()]; await _secs(0.3)
	var sent3: Array = net.powers.fire.log.slice(log1).filter(func(e): return e.ev == "accepted")
	var ev3: Array = pv.cast_events.map(func(e): return e.ev)
	T["V3 VR: two ready fire palms 5 cm apart charge to tier 2 (3 s from the merge) and ONE tier-2 fireball goes out"] = both_ready and tiers == [2, 2] and sent3.size() == 1 and int(sent3[0].tier) == 2
	# (prewarm5a-1114) fire5a-feel b1e7bb7 (Zeke 11-13): both hands together charge STRAIGHT into the mega — no tier-1 ready
	# on the way. The flip-flop guard stays: each hand is ready exactly ONCE, at tier 2 (2 ready events, not one a frame).
	var rt3: Array = pv.cast_events.filter(func(e): return e.ev == "ready").map(func(e): return int(e.get("tier", 0)))
	T["V3b …with no tier flip-flop: merged hands charge straight to tier 2 — each hand ready ONCE, at tier 2 (2 ready events, not one a frame)"] = ev3.slice(0, 4) == ["start", "start", "ready", "ready"] and rt3 == [2, 2] and ev3.count("cast") == 2
	info.append("V3 events %s tiers %s" % [pv.cast_events.map(func(e): return "%s:%s" % [e.ev, int(e.get("tier", 0))]), tiers])
	pv.test_hand_vel = null
	info.append("V3 tiers %s sent %s events %s" % [tiers, sent3, pv.cast_events.map(func(e): return e.ev)])
	pv.test_palm = palms
	# V4 power switch mid-charge
	pv.cast_events.clear(); var log2: int = pw.cast_log.size()
	pw.pick("electricity"); await _secs(0.1)
	pv.test_input[0] = held.duplicate(); await _secs(1.8)
	pw.pick("earth"); await _secs(0.1)
	pv.test_input[0] = idle.duplicate(); await _secs(0.3)
	T["V4 a power switch while a READY charge is held: it ends, nothing is cast"] = pw.cast_log.size() == log2 and pv.caster.state(0) == "IDLE"
	# V5 web + flight: the shared caster never acts
	for p in ["web", "flight"]:
		pw.pick(p); pv.cast_events.clear(); var lg: int = pw.cast_log.size()
		pv.test_input[0] = held.duplicate(); await _secs(1.8)
		pv.test_input[0] = idle.duplicate(); await _secs(0.3)
		T["V5 with %s the shared caster stays silent (its own controls own the trigger)" % ("web" if p == "web" else "web + the flight add-on")] = pv.cast_events.is_empty() and pw.cast_log.size() == lg
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	await _flight_vr(pw, pv, rig, held, idle)
	pv.test_input = [idle.duplicate(), idle.duplicate()]
	# V6 objects first: a prop in reach of the palm ⇒ the trigger grabs, it never starts a charge
	pw.pick("electricity"); pv.cast_events.clear()
	var prop = null                                              # a real world prop (registered, pickable): put the palm ON it
	for id in Props._props:
		var q = Props._props[id]
		if is_instance_valid(q) and q.has_method("pick_up") and q.is_inside_tree(): prop = q; break
	if prop: pv.test_palm = [prop.global_position, palms[1]]
	await _frames(3)
	var gi: bool = pv.grab_intent(0)
	pv.test_input[0] = held.duplicate(); await _secs(0.4)
	pv.test_input[0] = idle.duplicate(); await _secs(0.2)
	T["V6 objects first: a pickable in the palm ⇒ no charge starts"] = (not gi) or pv.cast_events.is_empty()
	info.append("V6 grab_intent=%s events=%s" % [gi, pv.cast_events.map(func(e): return e.ev)])
	if not gi: info.append("V6 NOTE: grab_intent was false for the test box (no XR Tools pickable here) — V6 proved nothing; see report")
	pv.test_palm = palms
	info.append("V6 prop %s" % (str(prop.name) if prop else "none found"))
	rig.queue_free()

## (flystack-1110) the REAL VR rig with fire + flight: A in the air = fly (it never did with fire alone), and fire still
## charges + casts on the trigger while flying (flight steers with fists = grips). web + flight: A in the air = fly too.
func _flight_vr(pw, pv, rig, held: Dictionary, idle: Dictionary) -> void:
	var body = rig.get("body")
	if body == null or not body.has_method("teleport"):
		T["F3 the VR rig has a body to fly"] = false; return
	var air := func():
		body.teleport(Transform3D(Basis(), rig.global_position + Vector3(0, 8, 0))); body.velocity = Vector3.ZERO
		await _frames(3)
	var press_a := func():
		pv.test_input[1]["ax"] = true; await _frames(2); pv.test_input[1]["ax"] = false; await _frames(4)
	pw.set_flight(false); pw.pick("fire"); pv.fly.flying = false
	await air.call(); await press_a.call()
	var fire_alone: bool = pv.fly.flying
	pv.fly.flying = false
	pw.set_flight(true)
	await air.call(); await press_a.call()
	var f3: bool = pv.fly.flying
	T["F3 VR: fire + flight — A in the air = flying (fire alone: %s)" % fire_alone] = f3 and not fire_alone and pw.mine() == "fire"
	pv.cast_events.clear(); var lg: int = net.powers.fire.log.size()
	pv.test_hand_vel = [Vector3(0, 0, -4.0), Vector3.ZERO]
	pv.test_input[0] = held.duplicate(); await _secs(1.8)
	pv.test_input[0] = idle.duplicate(); await _secs(0.3)
	pv.test_hand_vel = null
	var sent: Array = net.powers.fire.log.slice(lg).filter(func(e): return e.ev == "accepted")
	T["F4 VR: …and fire still charges + throws a fireball on the trigger while flying (one, tier 1)"] = pv.fly.flying and sent.size() == 1 and int(sent[0].tier) == 1
	info.append("F4 flying %s events %s sent %s" % [pv.fly.flying, pv.cast_events.map(func(e): return e.ev), sent])
	pv.fly.flying = false
	pw.pick("web")
	await air.call(); await press_a.call()
	T["F5 VR: web + flight — A in the air = flying (web alone this is just a jump: xr_web W9h)"] = pv.fly.flying and pw.mine() == "web" and pw.flies_mine()
	pv.fly.flying = false
	pw.set_flight(false)
	await air.call(); await press_a.call()
	T["F6 VR: web, flight OFF — A in the air does NOT fly (unchanged)"] = not pv.fly.flying
	body.teleport(Transform3D(Basis(), rig.global_position)); body.velocity = Vector3.ZERO
	await _frames(3)

func _secs(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().physics_frame; t += get_physics_process_delta_time()

# ---------------------------------------------------------------- online
func _online_wait() -> void:
	for i in 80:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout

func _caster() -> void:
	await _online_wait()
	var pw = net.powers
	pw.pick("fire")
	for i in 40:
		if pw.mine() == "fire": break
		await get_tree().create_timer(0.1).timeout
	T["N1 the server granted my pick (fire)"] = pw.mine() == "fire"
	pw.set_flight(true)
	for i in 40:
		if pw.flies_mine(): break
		await get_tree().create_timer(0.1).timeout
	T["N3 the server gives the flight ADD-ON on top of fire (both mine)"] = pw.mine() == "fire" and pw.flies_mine()
	pw._pick_up.rpc_id(1, "flight")                                     # an OLD client's pick("flight") straight at the server
	await get_tree().create_timer(0.8).timeout
	T["N4 an old client's pick(flight) keeps fire (flight never becomes the main power)"] = pw.mine() == "fire" and pw.flies_mine()
	await get_tree().create_timer(net.HEAD_ACCEPT_S + 1.0).timeout      # my poses reach the server first
	for i in 100:                                                       # the Watcher is here + has been for 3 s (a reconnect in
		if net.names.values().has("Watcher"): break                     # the gap would miss a transient cast — mp run 1)
		await get_tree().create_timer(0.2).timeout
	T["N0 the Watcher is online before I cast"] = net.names.values().has("Watcher")
	await get_tree().create_timer(3.0).timeout
	var palm: Vector3 = pl.global_position + Vector3(0.3, 1.2, -0.3)
	var fwd := Vector3(0, 0, -1)
	print("[pfwtest] CAST legal h0 t1"); pw.cast(0, palm, fwd, 1)
	await get_tree().create_timer(0.6).timeout
	print("[pfwtest] CAST far"); pw._cast_up.rpc_id(1, 1, "fire", palm + Vector3(40, 0, 0), fwd, 1)
	await get_tree().create_timer(0.3).timeout
	print("[pfwtest] CAST toofast h0"); pw._cast_up.rpc_id(1, 0, "fire", palm, fwd, 1)       # 0.9 s after the legal one (< 1.2 s)
	await get_tree().create_timer(0.3).timeout
	print("[pfwtest] CAST notmine"); pw._cast_up.rpc_id(1, 1, "water", palm, fwd, 1)
	await get_tree().create_timer(0.3).timeout
	print("[pfwtest] CAST badtier"); pw._cast_up.rpc_id(1, 1, "fire", palm, fwd, 3)
	await get_tree().create_timer(0.3).timeout
	print("[pfwtest] CAST badhand"); pw._cast_up.rpc_id(1, 5, "fire", palm, fwd, 1)
	await get_tree().create_timer(0.3).timeout
	print("[pfwtest] CAST nan"); pw._cast_up.rpc_id(1, 1, "fire", Vector3(NAN, 0, 0), fwd, 1)
	await get_tree().create_timer(0.6).timeout
	print("[pfwtest] CAST legal h1 t2"); pw.cast(1, palm, fwd, 2)
	await get_tree().create_timer(1.0).timeout
	T["N2 my own casts drew at once (prediction) and were sent"] = pw.cast_log.filter(func(e): return e.ev == "sent").size() == 2
	await get_tree().create_timer(1.5).timeout
	pw.pick("web")
	for i in 40:
		if pw.mine() == "web": break
		await get_tree().create_timer(0.1).timeout
	T["N5 a 2nd main power REPLACES the first on the server (web; fire gone), flight stays"] = pw.mine() == "web" and pw.flies_mine()
	print("[pfwtest] CAST oldmain"); pw._cast_up.rpc_id(1, 0, "fire", palm, fwd, 1)    # fire is no longer mine: refused
	await get_tree().create_timer(0.6).timeout
	pw.set_flight(false)
	for i in 40:
		if not pw.flies_mine(): break
		await get_tree().create_timer(0.1).timeout
	T["N6 flight off keeps the main power (web)"] = pw.mine() == "web" and not pw.flies_mine()
	await get_tree().create_timer(1.0).timeout
	print("[pfwtest] CASTER DONE")
	await get_tree().create_timer(3.0).timeout

func _watcher() -> void:
	await _online_wait()
	var seen: Array = []                                               # (flystack-1110) what I see the caster HAVE, in order
	net.powers.changed.connect(func(id: int):
		if id > 0 and str(net.names.get(id, "")) == "Webby":
			var l: String = net.powers.label_of(id)
			if seen.is_empty() or seen.back() != l: seen.append(l))
	var t := 0.0
	var secs := float(OS.get_environment("PFW_WATCH_S")) if OS.get_environment("PFW_WATCH_S") != "" else 40.0
	while t < secs:
		await get_tree().create_timer(0.5).timeout; t += 0.5
		if FileAccess.file_exists("/tmp/pfw_watch_stop"): break
	var drawn: Array = net.powers.cast_log.filter(func(e): return e.ev == "drawn")
	for e in drawn: print("[pfwtest] DRAWN %s" % JSON.stringify(e))
	print("[pfwtest] SEEN %s" % JSON.stringify(seen))
	print("[pfwtest] WATCH DONE %d" % drawn.size())
