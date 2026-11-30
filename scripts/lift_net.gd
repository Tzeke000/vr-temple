extends Node
## LIFT (autoload) — the SERVER-AUTHORITATIVE state of Lumen Tower's express elevator (tower2-1105). The pattern is DJ's song
## mixer (dj.gd): the server owns one state (tower_lift.gd rules) and steps it; a button anywhere asks the server (lift_up);
## the server sends the state on every change + a heartbeat (lift_down, with its clock), and every peer derives the car's
## height, speed and doors from state + the server clock — nothing streams during a ride, everyone inside rides the same car.
## Offline (no session) this machine is its own server.
const Rules := preload("res://scripts/tower_lift.gd")

var state: Dictionary = Rules.new_state()
var clock_off := 0.0                 ## server clock − mine (from every state the server sends)
var events: Array = []               ## (tests) the last events, newest last: [server time, name]
var presses := 0                     ## (tests) button presses that did something
signal changed(ev: Array)            ## a new state arrived / the local server stepped (ev = its events, e.g. ["chime"])
var _beat := 0.0
var _hello := false

## the server's clock (s)
func now() -> float:
	var me := Time.get_ticks_usec() / 1e6
	return me if (not Net.online() or Net.is_server) else me + clock_off

func authority() -> bool:
	return not Net.online() or Net.is_server

## a button was pressed here ("call0", "call1", "go0", "go1", "open", "close"). Offline / the server: apply; a client asks the server.
func press(what: String) -> bool:
	if authority(): return _try(what)
	_lift_up.rpc_id(1, what)
	return true

func _try(what: String) -> bool:
	var ok := Rules.press(state, what, now())
	if ok: presses += 1; _log(what); _broadcast(); changed.emit([what])
	return ok

func _tower():
	return get_tree().get_first_node_in_group("lumen_tower")

func _physics_process(delta: float) -> void:
	if not authority():
		if not _hello and Net.online() and _tower() != null: _hello = true; _lift_hello.rpc_id(1)
		return
	var tw = _tower()
	var blocked: bool = tw != null and tw.has_method("doorway_blocked") and tw.doorway_blocked(int(state.floor))
	var ev := Rules.step(state, now(), blocked)
	if not ev.is_empty():
		for e in ev: _log(e)
		_broadcast(); changed.emit(ev)
	_beat += delta
	if _beat > 5.0: _beat = 0.0; _broadcast()

func _log(e: String) -> void:
	events.append([snappedf(now(), 0.001), e])
	if events.size() > 40: events.pop_front()

func _broadcast(to := 0) -> void:
	if not Net.online() or not Net.is_server: return
	if to != 0: _lift_down.rpc_id(to, state, now()); return
	for p in Net.names.keys(): if p != 1: _lift_down.rpc_id(p, state, now())

@rpc("any_peer", "reliable", "call_remote", 1)
func _lift_up(what: String) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "ctrl"): return
	if what.length() > 8: return
	_try(what)

@rpc("any_peer", "reliable", "call_remote", 1)
func _lift_hello() -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if Net.names.has(who) and Net._rate_ok(who, "action"): _broadcast(who)

@rpc("authority", "reliable", "call_remote", 1)
func _lift_down(st: Dictionary, server_now: float) -> void:
	for k in ["floor", "to", "t0", "moving", "door", "dt0", "f0", "want", "hold", "chime", "rev"]:
		if not st.has(k): return
	if int(st.floor) < 0 or int(st.floor) >= Rules.FLOORS.size() or int(st.to) < 0 or int(st.to) >= Rules.FLOORS.size(): return
	clock_off = server_now - Time.get_ticks_usec() / 1e6
	var chimed: bool = int(st.chime) != int(state.chime)
	state = st
	changed.emit(["chime"] if chimed else [])

func describe() -> Dictionary:
	var t := now()
	var d := state.duplicate()
	d["now"] = t; d["door_frac"] = Rules.door_frac(state, t); d["events"] = events.slice(-12); d["presses"] = presses
	d["ride_s"] = Rules.RIDE_S
	return d
