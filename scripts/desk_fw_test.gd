extends Node
## ONLINE TEST — a DESKTOP caster's fire / water / ice through the REAL player_flat + desk_bend + desk_fire / desk_water, joined to a
## real server (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D; spec desktop_8f_2026-11-22.md §8 "MP suites: a desktop bot … every
## desktop cast is accepted (proves the played poses + hand reach pass the real server checks)"). --nettest=firepow_desk (routed by
## fire_power_test.gd). Input = InputEvents through Input (keys + mouse), exactly what a player's hardware produces. Prints
## "[dfwtest] PASS|FAIL <name>" + "CASTER DONE"; the harness (mp/deskfwmp.py) reads the server log for refusals and the Watcher
## (firepow_watch) for what everyone else SAW.
var net
var T := {}
var pl
var pw

func _say(s: String) -> void: print("[dfwtest] " + s)
func _secs(s: float) -> void: await get_tree().create_timer(s).timeout

func send(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var c := Vector2(get_viewport().size) * 0.5; e.position = c; e.global_position = c
	Input.parse_input_event(e); Input.flush_buffered_events()
func mb(btn: int, down: bool) -> void:
	var e := InputEventMouseButton.new(); e.button_index = btn; e.pressed = down; send(e)
func key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down; send(e)

func _pick(p: String) -> bool:
	pw.pick(p)
	for i in 50:
		if pw.mine() == p: break
		await _secs(0.1)
	await _secs(0.4)
	return pw.mine() == p

func run(n) -> void:
	net = n
	pw = net.powers
	for i in 80:
		if net.online(): break
		await _secs(0.2)
	await _secs(1.0)
	pl = net.world.player if net.world else null
	if pl == null or pl.get("_desk") == null: _say("FAIL D0 no desktop player (player_flat with desk_bend)"); _say("CASTER DONE"); return
	pl._capture(true)
	for i in 100:
		if net.names.values().has("Watcher"): break
		await _secs(0.2)
	await _secs(net.HEAD_ACCEPT_S + 2.0)
	var fc = pw.fire; var wc = pw.water; var ic = pw.ice
	# ---- FIRE
	T["D1 the server granted fire and the desktop power layer is armed"] = await _pick("fire") and pl._desk.armed
	# (mmb8f-1122) HOLD MMB = the power key for every power move below (let go = the normal desktop keys)
	T["D1b without the power key the power moves are off"] = not pl._desk.stance
	mb(MOUSE_BUTTON_MIDDLE, true); await _secs(0.1)
	T["D1c MMB held ⇒ the power moves are live"] = pl._desk.stance
	_say("FIREBALL"); mb(MOUSE_BUTTON_LEFT, true); await _secs(1.8); mb(MOUSE_BUTTON_LEFT, false); await _secs(2.0)
	_say("MEGA"); mb(MOUSE_BUTTON_LEFT, true); await _secs(0.03); mb(MOUSE_BUTTON_RIGHT, true); await _secs(3.4)
	mb(MOUSE_BUTTON_LEFT, false); mb(MOUSE_BUTTON_RIGHT, false); await _secs(2.0)
	_say("JET on"); mb(MOUSE_BUTTON_RIGHT, true); await _secs(1.8); key(KEY_F, true); await _secs(1.5)
	_say("JET off"); key(KEY_F, false); await _secs(0.3); mb(MOUSE_BUTTON_RIGHT, false); await _secs(1.5)
	T["D2 my desktop fire sends: 3 throws (ball, mega, the jet hand's ball) + the server echoed balls back"] = fc.log.filter(func(e): return e.ev == "sent").size() == 3 and int(fc.stats.get("drawn", 0)) >= 2
	# ---- WATER
	mb(MOUSE_BUTTON_MIDDLE, false); await _secs(0.1)
	T["D3 the server granted water"] = await _pick("water")
	mb(MOUSE_BUTTON_MIDDLE, true); await _secs(0.1)
	_say("MAKE"); mb(MOUSE_BUTTON_LEFT, true); await _secs(1.5); mb(MOUSE_BUTTON_LEFT, false); await _secs(0.8)
	var u_made: float = wc.my_pool()
	_say("SHOT"); mb(MOUSE_BUTTON_RIGHT, true); await _secs(0.06); mb(MOUSE_BUTTON_RIGHT, false); await _secs(0.8)
	var u_shot: float = wc.my_pool()
	_say("WHOLE"); mb(MOUSE_BUTTON_LEFT, true); await _secs(0.03); mb(MOUSE_BUTTON_RIGHT, true); await _secs(0.06)
	mb(MOUSE_BUTTON_LEFT, false); mb(MOUSE_BUTTON_RIGHT, false); await _secs(0.8)
	var u_dump: float = wc.my_pool()
	T["D4 water through the server: make 2 u (%.2f) → a punch shot takes 1 (%.2f) → the whole punch empties it (%.2f)" % [u_made, u_shot, u_dump]] = u_made >= 1.99 and absf(u_shot - (u_made - 1.0)) < 0.01 and u_dump < 0.01
	# ---- ICE
	_say("ICICLE"); key(KEY_2, true); key(KEY_2, false); await _secs(0.1)
	mb(MOUSE_BUTTON_LEFT, true); await _secs(1.8); mb(MOUSE_BUTTON_LEFT, false); await _secs(1.0)
	T["D5 an icicle sent from the desktop"] = ic.log.filter(func(e): return e.ev == "sent").size() == 1
	mb(MOUSE_BUTTON_MIDDLE, false); await _secs(0.1)
	_say("CASTER DONE")
	for k in T: print("[dfwtest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	await _secs(3.0)
