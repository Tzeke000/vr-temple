extends Node
## SPLEEF — the round authority (spleef-1105; Zeke Q7–Q15, research/spleef_minigame_2026-11-04.md). /root/Net/Spleef on every
## peer. The SERVER (or this game offline) decides everything: who is in, when a round starts, every tile that cracks or goes,
## who is out, who won. Clients only ASK (a tile hit, a knock, a mode button) and draw what they're told.
## | thing        | simulated by                  | arbiter | validation                                                  |
## | tile HP/state| server                        | server  | phase=play past grace · sender alive · per-player cooldown · reach (shovel melee / snowball throw range) · the round's tool · damage capped, computed HERE from the tool's real mass |
## | who is out   | server (its copy of the poses) | server  | head under the floor by OUT_DROP, off the floor, or gone   |
## | knockback    | the hit player's own rig       | server  | hits mode "on" · both alive · range · cooldown · capped     |
## | modes        | server                        | server  | lobby only · a lobby player or a host                       |
## Round: idle → lobby (stand on the JOIN pad) → countdown (floor reset, players placed, powers per mode) → play (grace, then
## breaking; sudden death rings after 90 s) → winner (leaderboard saved) → lobby. Out = a REAL fall into the pit, then you
## respawn on the deck to watch. Iris is the REFEREE: every call is an event (`announced`, + her bot's event queue) that her
## body can speak — she never joins.
## Network cost: a tile change = 2 ints; a whole floor = 64 bytes (2 bits/tile); state ≈ 10 small messages a round.
## spleef2-1105 (Zeke 11-05): STACKED FLOORS (Rules.floors_for: clamp(players + 2, 5, 10), or the FLOORS board), the whole
## stack = 640 bytes · a WAITING AREA at street level: presence in its box = "in the lobby", a READY pad = ready; the round
## starts when ≥ 2 are ready and nobody in the lobby isn't (or READY_TIMEOUT_S with ≥ 2 ready), a 5 s countdown there, then
## the ready players are sent up to the top floor · rule boards anyone in the waiting area may change (server-side, a
## RULE_COOLDOWN_S per setting, "changed by X" on the board; locked from the countdown) · INFINITE SNOWBALLS: a VR hand at
## the hip pocket pulls one (pocket_grip/pocket_release), desktop left click throws with a DESKTOP_RELOAD_S reload; a throw
## is a light projectile every peer simulates (spleef_snowball.gd), the thrower's copy asks for the tile, the server checks
## the throw was ACCEPTED (one hit per accepted throw, desktop ≥ 1.8 s apart, anyone ≥ 0.25 s) · the referee's calls go
## out as MEGAPHONE events (data.pa = true) + the captions on both boards; spleef_megaphone.gd carries her real voice.
const Rules := preload("res://scripts/spleef_rules.gd")
const BOARD_PATH := "user://spleef_leaderboard.json"
const TICK_S := 0.1
const LOBBY_LEAVE_M := 30.0
const RESPAWN_S := 2.5          ## after you're judged out (1.6 m down, mid-fall): you land, lie in the pit, then you're on the deck watching
const TOOL_REHIT_S := 0.6       ## one contact episode per tool: a shovel's bounce / a snowball's second skip isn't a second hit

signal announced(kind: String, text: String, data: Dictionary)
signal changed()

var arena: Node3D = null        ## spleef_arena.gd (the City's child) — registered by it
var megaphone: Node3D = null    ## spleef_megaphone.gd (spleef2-1105): Iris's voice at the PA horns + her megaphone prop
var pa_calls := 0               ## (tests) announcements this peer got as MEGAPHONE calls
var pa_heard: Array = []        ## (tests) [kind, spl at my ears] of the last calls
var phase := "idle"
var t_in := 0.0
var mode := Rules.clean_mode({})
var joined: Array = []          ## peer ids (0 = the local player offline), join order
var alive: Array = []
var outs: Array = []            ## [[peer, round_t]]
var side := Rules.MAX_SIDE
var floors := Rules.MAX_FLOORS  ## the round's floors (0..floors−1); between rounds the whole stack shows
var lobby: Array = []           ## peer ids in the waiting area (authority, every tick)
var readied: Array = []         ## peer ids standing on a READY pad (≤ 8, order = when they stepped on)
var ready_pads: Array = []      ## pad indices in use (the pads glow)
var ready_t := 0.0              ## how long ≥ 2 have been readied (the AFK timeout)
var rule_by := ""               ## "material → ice, changed by Bee" (the rule board)
var _rule_t := {}               ## setting -> Time ms of its last change (the cooldown)
var rule_n := 0                 ## (tests) accepted rule changes
var _fakes: Array = []          ## (tests, offline) rule-only stand-ins that are always in the lobby + readied
var round_t := 0.0
var hp := PackedFloat32Array()
var tiles := PackedByteArray()  ## authority: 0 whole · 1 cracked · 2 gone · 3 not in play
var ring_done := 0
var board := {}                 ## the persistent leaderboard (authority); clients get board_top
var top: Array = []
var last_call := ""             ## the announcer's last line (all peers)
var calls: Array = []           ## (tests) every announcement on this peer: [kind, text]
var hits_judged: Array = []     ## (tests, authority) [{peer, tile, tool, dv, dmg, ok, why}]
var _last_hit := {}
var _last_knock := {}
var _acc := 0.0
var _out_t := {}                ## peer -> when they went out (ticks ms: the respawn timer runs on across the round's end)
var _tool_t := {}               ## tool prop id -> round_t of its last counted hit
var _prev_power := {}           ## peer -> power they had before the round (given back after)
var _prev_flight := {}          ## peer -> had the flight add-on on before the round (server; offline flies_mine() asks power_ok)
var _names_local := {}          ## offline: 0 -> my name
var solo := false               ## (spleef-1109) this round is a SOLO practice (one player; no leaderboard)
var solo_tiles := 0             ## tiles the solo player broke this round
var result := ""                ## the last round's result line (the kiosk shows it on the winner screen)
var note := ""                  ## (spleef-1109) the last rule-board refusal / tip — on the KIOSK for everyone, not personal text
var _st_ms := 0                 ## when the last state arrived (clients: the countdown clock runs on from the synced t_in)
const NOTE_S := 10.0            ## a refusal stays on the kiosk this long, then the board shows the last change again
var _note_seen := ["", 0]       ## [note, when this peer first saw it]

func _ready() -> void:
	hp.resize(Rules.N_TILES); tiles.resize(hp.size()); _whole_floor()
	_load_board()

func authority() -> bool:
	return not Net.online() or Net.is_server

func me() -> int:
	return Net.self_id() if Net.online() else 0

func _name(id: int) -> String:
	if id == 0:                                              # offline: my profile name (the leaderboard is per name)
		var nm := str(Settings.get_value("profile", "name")) if Settings.get_value("profile", "name") != null else ""
		return nm if nm.strip_edges() != "" and nm != "<null>" else str(_names_local.get(0, "Player"))
	return str(Net.names.get(id, "player %d" % id))

## the server's copy of a player's head (offline: the local player)
func head_of(id: int) -> Vector3:
	if not Net.online() and id != 0: return Vector3.INF              # (offline test stand-ins: no body)
	if id == 0:
		var p = Net.world.player if Net.world else null
		if p == null: return Vector3.INF
		if p.has_method("get_pose"): return p.get_pose()["head"].origin
		return (p as Node3D).global_position
	return Net._remote_head(id)

## between rounds the whole 16 × 16 floor is there to stand on (the lobby, spectators walking about) — a round then uses its
## own centred square (11-05: the lobby used to sync "not in play" everywhere ⇒ the floor vanished when someone joined)
func _whole_floor() -> void:
	side = Rules.MAX_SIDE; floors = Rules.MAX_FLOORS; tiles.fill(0); hp.fill(0.0)

## (r4land-1106) how many floors' tile bodies are in the physics space: the round's floors while it plays (and on the
## winner screen, the broken floors as they were), the bottom floor alone between rounds (the stack still shows whole)
func _solid_floors() -> int:
	return floors if phase == "play" or phase == "winner" else 1

func register_arena(a: Node3D) -> void:
	arena = a
	if arena:
		megaphone = Node3D.new(); megaphone.set_script(load("res://scripts/spleef_megaphone.gd")); megaphone.setup(arena)
		arena.add_child(megaphone)
		arena.set_floor(tiles, mode.material, side, floors, _solid_floors())
	_show()

# ================================================================ AUTHORITY
func _physics_process(delta: float) -> void:
	if arena == null or not authority(): return
	_acc += delta
	if _acc < TICK_S: return
	var dt := _acc; _acc = 0.0
	t_in += dt
	if phase == "play": round_t += dt
	_pads(dt)
	if phase == "play": _judge_falls()
	_respawns()
	if phase == "play": _sudden_death()
	if phase == "play": _tool_watch(dt)
	var nx := Rules.next_phase(phase, t_in, (joined.size() if solo else readied.size()) if phase != "play" else joined.size(), alive.size(), lobby.size(), ready_t, solo)
	if nx != "": _enter(nx)

func _peers() -> Array:
	if not Net.online(): return [0]
	return Net.names.keys()

## THE WAITING AREA (every tick, the server's copy of the heads): in its box ⇒ in the lobby; on a READY pad ⇒ ready (outside
## a round — in a round the roster is locked). Iris never readies (the referee). A contestant who leaves the world is out.
const HOLD_MS := 600            ## presence hysteresis: a pose sample that's missing / a step at the pad's rim doesn't un-ready you
var _seen_lobby := {}           ## peer -> ms last seen in the waiting area
var _seen_pad := {}             ## peer -> [ms, pad] last seen on a READY pad
var _said_ready := {}           ## peer -> ms of their last "is ready" call (throttle: one per 6 s)
func _pads(dt: float) -> void:
	var lb: Array = []; var rd: Array = []; var pads: Array = []
	var was_ready := readied.duplicate()
	var now := Time.get_ticks_msec()
	for id in _peers():
		if Net.online() and (id == Net.iris_peer() or not Net.names.has(id)): continue
		var h := head_of(id)
		if h.is_finite():
			var l: Vector3 = arena.to_local(h)
			if arena.lobby_box.has_point(l):
				_seen_lobby[id] = now
				var k0: int = arena.ready_pad_at(l)
				if k0 >= 0: _seen_pad[id] = [now, k0]
				elif _seen_pad.has(id) and now - int(_seen_pad[id][0]) > 150: _seen_pad.erase(id)   # (off the pad: let go soon, a missing sample keeps it)
			else:
				_seen_lobby.erase(id); _seen_pad.erase(id)
		if now - int(_seen_lobby.get(id, -100000)) > HOLD_MS: continue
		lb.append(id)
		var sp_: Array = _seen_pad.get(id, [-100000, -1])
		var k: int = int(sp_[1]) if now - int(sp_[0]) <= HOLD_MS else -1
		if k >= 0 and not k in pads and rd.size() < Rules.MAX_PLAYERS: rd.append(id); pads.append(k)
	for f in _fakes:
		lb.append(f); rd.append(f)
	if phase != "play":
		var order: Array = was_ready.filter(func(i): return i in rd)   # keep the order people readied in
		for i in rd:
			if not i in order: order.append(i)
		var changed_ := order != readied or lb != lobby or pads != ready_pads
		lobby = lb; readied = order; ready_pads = pads
		if phase in ["lobby", "countdown"] and not solo: joined = readied.duplicate()   # (a solo round's roster = its one player)
		ready_t = (ready_t + dt) if readied.size() >= Rules.MIN_PLAYERS and phase == "lobby" else 0.0   # (the AFK clock runs in the lobby only)
		for i in readied:
			if not i in was_ready and now - int(_said_ready.get(i, -100000)) > 6000:
				_said_ready[i] = now
				_say("ready", "%s is ready (%d of %d in the waiting area)." % [_name(i), readied.size(), lobby.size()], {"peer": i, "name": _name(i), "ready": readied.size(), "lobby": lobby.size()})
		if changed_: _sync_all()
	else:
		lobby = lb
	for id in joined.duplicate():
		if Net.online() and not Net.names.has(id) and not id in _fakes: leave(id, "left the world")

func join(id: int) -> bool:
	if not authority() or id in joined: return false
	if Net.online() and (id == Net.iris_peer() or not Net.names.has(id)):
		if id == Net.iris_peer(): _tell(id, "You're the referee, Iris — you call the rounds.")    # (Q13: Iris never plays)
		return false
	if joined.size() >= Rules.MAX_PLAYERS:
		_tell(id, "The round is full (8 players) — watch this one."); return false
	if not phase in ["idle", "lobby", "winner"]:
		_tell(id, "A round is on — you're spectating until it ends."); return false
	joined.append(id)
	if phase == "lobby" and joined.size() == Rules.MIN_PLAYERS: t_in = 0.0     # the auto-start timer runs from the 2nd player
	_say("join", "%s joins the spleef (%d of 8)." % [_name(id), joined.size()], {"peer": id, "name": _name(id), "players": joined.size(), "side": Rules.side_for(joined.size())})
	_sync_all()
	return true

func leave(id: int, why := "") -> void:
	if not id in joined: return
	joined.erase(id); readied.erase(id)
	if id in alive and phase in ["countdown", "play"]: _out(id, why if why != "" else "left")
	_sync_all()

## the RULE BOARD (spleef2-1105): anyone IN THE WAITING AREA (or a host) cycles a setting; the server checks the phase (rules
## lock at the countdown), the presser's place, and a RULE_COOLDOWN_S per setting; the board says who changed it
func press_server(id: int, kind: String) -> bool:
	if not authority(): return false
	if not kind in ["tool", "hits", "material", "power", "floors", "start", "solo"]: return false
	if not phase in ["idle", "lobby", "winner"]:
		_tell(id, "Rules are locked until this round ends.", true); return false
	var admin := Net.online() and Net.admins.has(id)
	if not (id in lobby or (admin and kind == "start") or (not Net.online() and id == 0 and _in_lobby_local())):   # (the board is IN the waiting area — no remote rule changes, admins included)
		_tell(id, "Come down to the waiting area to change the rules."); return false
	if kind == "start":                                     # a host override (the ready gate is the normal way)
		if not admin and Net.online(): return false
		if readied.size() < Rules.MIN_PLAYERS: _tell(id, "Need 2 ready players — or PLAY SOLO.", true); return false
		_enter("countdown"); return true
	if kind == "solo":                                      # (spleef-1109) SOLO PRACTICE: one player, nobody else ready
		var others: Array = readied.filter(func(i): return i != id)
		if not others.is_empty():
			_tell(id, "Someone else is ready — stand on a READY pad for a real round.", true); return false
		solo = true; solo_tiles = 0; joined = [id]; note = ""
		_say("solo", "%s starts a SOLO practice round." % _name(id), {"peer": id, "name": _name(id)})
		_enter("countdown"); return true
	var now := Time.get_ticks_msec()
	if now - int(_rule_t.get(kind, -100000)) < Rules.RULE_COOLDOWN_S * 1000.0:
		return false                                        # (spleef-1109) a press inside the cooldown is just ignored — no "wait a moment" spam
	_rule_t[kind] = now; note = ""; rule_n += 1
	match kind:
		"tool": mode.tool = _cycle(Rules.TOOLS, mode.tool)
		"hits": mode.hits = _cycle(Rules.HITS, mode.hits)
		"material": mode.material = _cycle(Rules.MAT_ORDER, mode.material)
		"power": mode.power = _cycle(Rules.POWER_MODES, mode.power)
		"floors": mode.floors = _cycle(Rules.FLOOR_PICKS, int(mode.floors))
	var val = mode.get(kind, "")
	rule_by = "%s → %s, changed by %s" % [{"tool": "mode", "material": "floor"}.get(kind, kind), ("auto" if kind == "floors" and int(val) == 0 else str(val) if str(val) != "" else "none"), _name(id)]
	_say("mode", "Next round: %s (%s)." % [mode_text(mode), rule_by], {"mode": mode, "by": _name(id), "setting": kind})
	_sync_all()
	return true

func _in_lobby_local() -> bool:
	var h := head_of(0)
	return arena != null and h.is_finite() and arena.lobby_box.has_point(arena.to_local(h))

static func _cycle(arr: Array, cur) -> Variant:
	return arr[(arr.find(cur) + 1) % arr.size()]

static func mode_text(m: Dictionary) -> String:
	return "%s · %s · %s floor%s · %s" % ["SHOVELS" if m.tool == "shovel" else "SNOWBALLS", "hitting ON" if m.hits == "on" else "no hitting",
		str(m.material), (" · %s power" % m.power) if m.power != "" else " · powers off",
		("%d floors" % int(m.get("floors", 0))) if int(m.get("floors", 0)) > 0 else "floors: auto"]

func _enter(nx: String) -> void:
	print("[spleef] %s → %s (joined %s, alive %s)" % [phase, nx, joined, alive])
	phase = nx; t_in = 0.0; note = ""
	match nx:
		"idle", "lobby":
			_whole_floor(); solo = false
			if nx == "lobby": _say("lobby", "The waiting area is open — stand on a READY pad. The round starts when everyone here is ready.", {"players": readied.size()})
		"countdown":                                        # everyone's READY: 5 s in the waiting area, then up
			var nf := Rules.floors_for(joined.size(), int(mode.get("floors", 0)))
			if solo: _say("countdown", "Solo practice! %d floors. %s. Going up in five… four… three… two… one…" % [nf, mode_text(mode)],
				{"players": 1, "floors": nf, "side": Rules.side_for(1), "mode": mode, "names": joined.map(func(i): return _name(i)), "solo": true})
			else: _say("countdown", "Everyone's ready! %d players, %d floors. %s. Going up in five… four… three… two… one…" % [joined.size(), nf, mode_text(mode)],
				{"players": joined.size(), "floors": nf, "side": Rules.side_for(joined.size()), "mode": mode, "names": joined.map(func(i): return _name(i))})
		"play":                                             # the roster locks; the stack is reset; the ready players go UP
			side = Rules.side_for(joined.size()); floors = Rules.floors_for(joined.size(), int(mode.get("floors", 0)))
			alive = joined.duplicate(); outs.clear(); round_t = 0.0; solo_tiles = 0; result = ""; ring_done = 0; _out_t.clear(); _last_hit.clear(); _tool_t.clear()
			_throws.clear(); _throw_t.clear()
			for i in tiles.size():
				tiles[i] = 0 if Rules.in_play(i, side, floors) else 3; hp[i] = 0.0
			_return_tools()
			var sp := Rules.spawns(alive.size(), side)
			var top_y: float = arena.FLOOR_Y + (floors - 1) * Rules.GAP
			for k in alive.size():
				var at: Vector3 = arena.to_global(sp[k] + Vector3(0, top_y + 0.05, 0))
				_place(alive[k], at, arena.to_global(Vector3(0, top_y, 0)))
			_powers_for_round(true)
			_say("go", "Go! %d floors — break the floor under them, last one standing wins." % floors, {"grace_s": Rules.GRACE_S, "floors": floors, "side": side})
		"winner" when solo:                                  # (spleef-1109) a practice round: a score, no leaderboard
			var nm0 := _name(int(joined[0])) if not joined.is_empty() else "You"
			result = "%s stayed up %.0f s and broke %d tile%s." % [nm0, round_t, solo_tiles, "" if solo_tiles == 1 else "s"]
			_say("solo_end", ("Time! " if alive.size() > 0 else "Practice over — ") + result, {"secs": snappedf(round_t, 0.1), "tiles": solo_tiles, "solo": true})
			_powers_for_round(false)
			alive.clear(); readied.clear(); ready_pads.clear()
		"winner":
			var r := Rules.decide(alive, outs)
			var nm: Array = joined.map(func(i): return _name(i))
			var wn := _name(int(r.winner)) if int(r.winner) >= 0 and r.draw.is_empty() else ""
			board = Rules.board_add(board, nm, wn, r.draw.map(func(i): return _name(int(i))), round_t)
			_save_board(); top = Rules.board_top(board)
			result = ("%s wins! %.0f s" % [wn, round_t]) if wn != "" else (("Draw: %s and %s" % [_name(int(r.draw[0])), _name(int(r.draw[1]))]) if r.draw.size() > 0 else "Nobody left standing")
			if wn != "": _say("winner", "%s wins! %.0f seconds." % [wn, round_t], {"winner": wn, "secs": snappedf(round_t, 0.1), "board": top})
			elif r.draw.size() > 0: _say("draw", "A draw — %s and %s fell together." % [_name(int(r.draw[0])), _name(int(r.draw[1]))], {"draw": r.draw.map(func(i): return _name(int(i)))})
			else: _say("winner", "Round over — nobody left standing.", {})
			_powers_for_round(false)
			alive.clear(); readied.clear(); ready_pads.clear()
	_sync_all()

func _judge_falls() -> void:
	var top_y: float = arena.floor_top_world()
	for id in alive.duplicate():
		var h := head_of(id)
		if not h.is_finite(): continue
		var l: Vector3 = arena.to_local(h)
		var half := side * 0.5
		if h.y < top_y - Rules.OUT_DROP:                    # under the BOTTOM floor only: falling to the next floor is still in
			_out(id, "fell")
		elif phase == "play" and (absf(l.x) > half + 0.9 or absf(l.z) > half + 0.9) and h.y > top_y - 0.5:
			print("[spleef] %d off the floor at local %s (half %.1f)" % [id, l, half])
			_out(id, "left the floor")

func _out(id: int, why: String) -> void:
	if not id in alive: return
	alive.erase(id); outs.append([id, round_t]); _out_t[id] = Time.get_ticks_msec()
	print("[spleef] out %d (%s) at %.1f s: %s" % [id, _name(id), round_t, why])
	var left := alive.size()
	_say("out", "%s is out%s! %d left." % [_name(id), "" if why == "fell" else " (%s)" % why, left], {"peer": id, "name": _name(id), "why": why, "left": left})
	_sync_all()

func _respawns() -> void:
	var top_y: float = arena.floor_top_world()
	for id in _peers():                                   # anyone else down in the pit (a spectator jumped in, a lobby fall)
		if id in alive or _out_t.has(id): continue
		var h := head_of(id)
		if not h.is_finite(): continue
		var l: Vector3 = arena.to_local(h)
		if absf(l.x) < arena.HALF and absf(l.z) < arena.HALF and h.y < top_y - Rules.OUT_DROP and l.y > -1.0: _out_t[id] = Time.get_ticks_msec()
	for id in _out_t.keys():
		if (Time.get_ticks_msec() - int(_out_t[id])) / 1000.0 >= RESPAWN_S:
			_out_t.erase(id)
			var k := joined.find(id)
			_place(id, arena.spectate_spot(maxi(k, 0)), arena.to_global(Vector3(0, arena.FLOOR_Y, 0)))

func _sudden_death() -> void:
	if round_t < Rules.SUDDEN_S: return
	var want := int((round_t - Rules.SUDDEN_S) / Rules.RING_S) + 1
	if want <= ring_done or ring_done >= side / 2 - 1: return
	var ch := PackedInt32Array()
	for i in tiles.size():                                  # (every floor's outer ring at once)
		if tiles[i] <= 1 and Rules.in_play(i, side, floors) and Rules.ring_of(i, side) == ring_done:
			tiles[i] = 2; ch.append(i); ch.append(2)
	ring_done += 1
	if ring_done == 1: _say("sudden", "Sudden death — the floor is crumbling from the edge!", {"ring": ring_done})
	_tiles_out(ch)

## ---------- a tile hit (client asks; authority judges) ----------
## kind = the tool's prop id ("spleef_shovel_3" / "spleef_snow_7") or "strike:shovel" / "strike:snowball" (a desktop or bot
## strike: the doc §4 fixed impulse = a median real hit, through the same checks)
const STRIKE_DV := {"shovel": 6.5, "snowball": 12.0}
func hit_server(id: int, tile: int, kind: String, dv: float) -> bool:
	var j := {"peer": id, "tile": tile, "tool": kind, "dv": snappedf(dv, 0.01), "ok": false, "why": ""}
	hits_judged.append(j)
	if hits_judged.size() > 60: hits_judged.pop_front()
	if Net.is_server: _log_hit.call_deferred(j)
	var tool := ""; var kg := 0.0; var hard := 1.0
	if kind.begins_with("strike:"):
		tool = kind.trim_prefix("strike:"); dv = float(STRIKE_DV.get(tool, 0.0))
	elif kind == "throw":                                   # a pocket / desktop snowball: its real impact speed, capped
		tool = "snowball"; dv = minf(dv, Rules.MAX_THROW)
	elif arena:
		for p in arena.tool_props():
			if p.prop_id == kind: tool = str(p.get_meta("spleef_tool", ""))
	kg = 1.6 if tool == "shovel" else 0.15
	hard = 1.0 if tool == "shovel" else 0.35
	if phase != "play": j.why = "no round"; return false
	if t_in < Rules.GRACE_S: j.why = "grace"; return false
	if not id in alive: j.why = "not playing"; return false
	if tool != mode.tool: j.why = "this round is %s" % mode.tool; return false
	if tile < 0 or tile >= tiles.size() or tiles[tile] >= 2: j.why = "no tile"; return false
	var now := round_t
	if now - float(_last_hit.get(id, -10.0)) < Rules.HIT_COOLDOWN: j.why = "cooldown"; return false
	var h := head_of(id)
	var reach := Rules.REACH_M if tool == "shovel" else Rules.THROW_M
	if not h.is_finite() or h.distance_to(arena.tile_world(tile)) > reach: j.why = "out of reach"; return false
	if not is_finite(dv) or dv <= 0.0: j.why = "bad hit"; return false
	if kind == "throw" and not _spend_throw(id): j.why = "no throw"; return false     # one tile per ACCEPTED throw
	dv = minf(dv, 25.0)
	var dmg := Rules.damage(dv, kg, hard, mode.material)
	j.dmg = snappedf(dmg, 0.001)
	if dmg <= 0.0: j.why = "too soft"; return false
	if not kind.begins_with("strike:") and now - float(_tool_t.get(kind, -10.0)) < TOOL_REHIT_S: j.why = "same strike (bounce)"; return false
	_last_hit[id] = now
	if kind != "throw": _tool_t[kind] = now
	hp[tile] = minf(1.0, hp[tile] + dmg)
	var s := 2 if hp[tile] >= 0.999 else (1 if hp[tile] >= Rules.CRACK_AT else 0)
	j.ok = true; j.state = s
	if s != tiles[tile]:
		tiles[tile] = s
		_tiles_out(PackedInt32Array([tile, s]))
		if s == 2 and solo: solo_tiles += 1; _sync_all()     # (the kiosk's count on every peer — a solo tile is rare: ≤ 4 a second)
	return true

## ---------- INFINITE SNOWBALLS (Zeke 11-05) ----------
## a throw: the thrower's peer asks; the server accepts it if the thrower is alive in a snowball round, the ball leaves their
## hand (≤ 2.5 m from their head), it's not faster than MAX_THROW, and it's not too soon (desktop DESKTOP_RELOAD_S, VR/bots
## HIT_COOLDOWN). Accepted throws are counted (each may break ONE tile, within THROW_LIFE_S) and everyone else is told so
## they draw the same ball.
const THROW_LIFE_S := 5.0
var _throws := {}               ## peer -> [round_t of accepted throws not yet spent]
var _throw_t := {}              ## peer -> Time ms of the last accepted throw
var throws_judged: Array = []   ## (tests) [{peer, ok, why}]
var kind_override := ""         ## (tests, offline) pretend the local player is this rig kind ("desktop")
var balls_made := 0             ## (tests) snowballs spawned on this peer
func rig_kind(id: int) -> String:
	if not Net.online() or id == me(): return kind_override if kind_override != "" else str(Net._rig_kind()) if Net.has_method("_rig_kind") else "desktop"
	return str(Net.kinds.get(id, "vr"))

func throw_gap(id: int) -> float:
	return Rules.DESKTOP_RELOAD_S if rig_kind(id) == "desktop" else Rules.HIT_COOLDOWN

func throw_server(id: int, from: Vector3, vel: Vector3) -> bool:
	var j := {"peer": id, "ok": false, "why": ""}
	throws_judged.append(j)
	if throws_judged.size() > 60: throws_judged.pop_front()
	if phase != "play": j.why = "no round"; return false
	if mode.tool != "snowball": j.why = "this round is %s" % mode.tool; return false
	if not id in alive: j.why = "not playing"; return false
	if not from.is_finite() or not vel.is_finite(): j.why = "bad throw"; return false
	var h := head_of(id)
	if not h.is_finite() or h.distance_to(from) > 2.5: j.why = "not from your hand"; return false
	if vel.length() > Rules.MAX_THROW * 1.05: j.why = "too fast"; return false
	var now := Time.get_ticks_msec()
	if now - int(_throw_t.get(id, -100000)) < throw_gap(id) * 1000.0 - 30.0: j.why = "reloading"; return false
	_throw_t[id] = now
	var q: Array = _throws.get(id, []); q.append(round_t); _throws[id] = q.slice(maxi(0, q.size() - 12))
	j.ok = true
	if Net.online() and Net.is_server:
		for pid in Net.names.keys():
			if pid != id: _ball_down.rpc_id(pid, id, from, vel)
	return true

func _spend_throw(id: int) -> bool:
	var q: Array = _throws.get(id, [])
	while not q.is_empty() and round_t - float(q[0]) > THROW_LIFE_S: q.pop_front()
	if q.is_empty(): return false
	q.pop_front(); _throws[id] = q
	return true

## the LOCAL player throws a snowball from `from` at `vel`: my ball flies now (I report its hit), the server is asked
var _my_last_throw := -100000
func throw_local(from: Vector3, vel: Vector3) -> bool:
	if not can_throw(): return false
	_my_last_throw = Time.get_ticks_msec()
	vel = vel.limit_length(Rules.MAX_THROW)
	_spawn_ball(me(), from, vel, true)
	if authority(): throw_server(me(), from, vel)
	else: _throw_up.rpc_id(1, from, vel)
	return true

## am I a contestant in a snowball round (the pocket exists, the desktop click throws)?
func snow_round_mine() -> bool:
	return phase == "play" and mode.tool == "snowball" and me() in alive

func can_throw() -> bool:
	return snow_round_mine() and Time.get_ticks_msec() - _my_last_throw >= throw_gap(me()) * 1000.0

## 0..1 of the desktop reload (1 = ready) — the HUD ring
func reload_frac() -> float:
	return clampf((Time.get_ticks_msec() - _my_last_throw) / (throw_gap(me()) * 1000.0), 0.0, 1.0)

## DESKTOP: left click with free hands in a snowball round = a throw where you look (a firm 14 m/s, a little lift)
const DESKTOP_THROW_V := 14.0
func desktop_throw(cam_pos: Vector3, cam_dir: Vector3) -> bool:
	var d := cam_dir.normalized()
	return throw_local(cam_pos + d * 0.45 - Vector3(0, 0.12, 0), (d + Vector3(0, 0.08, 0)).normalized() * DESKTOP_THROW_V)

## VR: the hand at the hip POCKET with grip → a fresh snowball in that hand (every time, no limit); release → it's thrown
## with the hand's velocity. hand 0 = left, 1 = right. The rig owns the visual (`ball` is parented to its palm).
var pocket_held := [null, null]
var pocket_pulls := 0           ## (tests) snowballs pulled from the pocket on this peer
func pocket_grip(hand: int, head: Transform3D, palm: Node3D) -> bool:
	if not snow_round_mine() or pocket_held[hand] != null or palm == null: return false
	if palm.global_position.distance_to(Rules.pocket_spot(head, -1.0 if hand == 0 else 1.0)) > Rules.POCKET_R: return false
	var b := MeshInstance3D.new(); b.name = "PocketSnowball"
	if DisplayServer.get_name() != "headless":
		var sm := SphereMesh.new(); sm.radius = 0.045; sm.height = 0.09; sm.radial_segments = 12; sm.rings = 6; b.mesh = sm
		b.material_override = _snow_mat()
	palm.add_child(b); b.position = Vector3(0, 0, -0.04)
	pocket_held[hand] = b; pocket_pulls += 1
	return true

func pocket_release(hand: int, vel: Vector3) -> bool:
	var b = pocket_held[hand]
	if b == null: return false
	pocket_held[hand] = null
	var at: Vector3 = b.global_position if is_instance_valid(b) else Vector3.INF
	if is_instance_valid(b): b.queue_free()
	if not at.is_finite(): return false
	if vel.length() < 1.0: return false                     # let go without throwing: it just melts away (no pile-up)
	return throw_local(at, vel)

var _snow_m: StandardMaterial3D
func _snow_mat() -> StandardMaterial3D:
	if _snow_m == null:
		_snow_m = StandardMaterial3D.new(); _snow_m.albedo_color = Color(0.95, 0.97, 1.0); _snow_m.roughness = 0.9
	return _snow_m

const MAX_BALLS := 40           ## live snowballs on one peer — the oldest goes first (no pile-up, the draw budget holds)
var _balls: Array = []
func _spawn_ball(id: int, from: Vector3, vel: Vector3, mine: bool) -> void:
	if arena == null: return
	var b := Node3D.new(); b.set_script(load("res://scripts/spleef_snowball.gd"))
	b.thrower = id; b.mine = mine; b.vel = vel; b.mat = _snow_mat()
	if mine:
		var p = Net.world.player if Net.world else null
		if p is CollisionObject3D: b.exclude = [p.get_rid()]
	arena.add_child(b); b.global_position = from
	_balls.append(b); balls_made += 1
	_balls = _balls.filter(func(x): return is_instance_valid(x))
	while _balls.size() > MAX_BALLS: (_balls.pop_front() as Node).queue_free()

## a snowball I threw hit something (spleef_snowball.gd): a tile → ask; a contestant in a hitting round → a knock
func ball_hit(o: Object, speed: float, vel: Vector3) -> void:
	if o is CollisionObject3D and o.has_meta("spleef_tile"):
		tile_hit_local(int(o.get_meta("spleef_tile")), "throw", speed); return
	var target := _peer_of(o)
	if target >= 0 and mode.hits == "on":
		var v := vel.normalized() * minf(speed * Rules.SNOW_KG, Rules.KNOCK_MAX); v.y = maxf(v.y, 0.8)
		knock_request(target, v)

func _log_hit(j: Dictionary) -> void:            # (server log, after the judgement filled it in: tile changes + real refusals —
	if str(j.why) in ["cooldown", "same strike (bounce)", "too soft"] or (j.ok and not j.has("state")): return   # not the flail noise)
	print("[spleef] hit %s" % JSON.stringify(j))

## ---------- knockback (hits mode "on") ----------
func knock_server(id: int, target: int, v: Vector3) -> bool:
	if mode.hits != "on" or phase != "play" or not id in alive or not target in alive or id == target: return false
	if not v.is_finite(): return false
	if round_t - float(_last_knock.get(id, -10.0)) < Rules.KNOCK_COOLDOWN: return false
	var a := head_of(id); var b := head_of(target)
	if not a.is_finite() or not b.is_finite() or a.distance_to(b) > Rules.THROW_M: return false
	_last_knock[id] = round_t
	v = v.limit_length(Rules.KNOCK_MAX)
	if target == 0 or not Net.online(): _knock_apply(v)
	else: _knock_down.rpc_id(target, v)
	_say("knock", "%s knocks %s!" % [_name(id), _name(target)], {"by": _name(id), "target": _name(target)})
	return true

func power_ok(id: int, p: String) -> bool:     ## powers.gd asks before a pick-up: in a round only the mode's power
	if not phase in ["countdown", "play"] or not id in alive: return true
	if p in Rules.BANNED_POWERS: return false                 # (spleef-1109) never flight in a round, whatever the mode says
	return p == "" or p == mode.power

func _powers_for_round(start: bool) -> void:
	var pw = Net.powers
	if pw == null or not pw.has_method("_apply"): return
	for id in joined:
		if Net.online() and not Net.names.has(id) or not Net.online() and id != 0: continue
		var key: int = id if Net.online() else pw.my_key()
		if start: _prev_power[id] = pw.power_of(key)
		if pw.has_method("_apply_flight") and Net.online() and Net.is_server:   # (flystack-1110) the flight ADD-ON is off for the
			if start: _prev_flight[id] = pw.flies(key)                          # round (never a spleef power) and comes back after
			var fl: bool = false if start else (bool(_prev_flight.get(id, false)) and pw.allowed(key, "flight"))
			if pw.flies(key) != fl: pw._apply_flight(key, fl); pw._set_flight.rpc(key, fl)
		var give: String = mode.power if start else str(_prev_power.get(id, ""))
		if pw.power_of(key) == give: continue
		pw._apply(key, give)
		if Net.online() and Net.is_server: pw._set_power.rpc(key, give)

func _return_tools() -> void:
	if arena == null: return
	for p in arena.tool_props():
		if p.is_picked_up(): continue
		var h = p.get_meta("home", null)
		if h is Transform3D:
			p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			if Net.online() and p.owner_peer != 1: continue           # someone's throw in flight: theirs till it settles
			p.global_transform = h; Props.snap(p)

## (d7c-small-1115, Zeke VR 11-14 23:06: solo round, he grabbed a shovel in the countdown, it VANISHED from his hand, and in a
## shovel round with no shovel there's no way to break a tile = a SOFT-LOCK — the hip pocket only works in snowball rounds,
## spleef_rules.gd) THE TOOL WATCH: in a shovel round every contestant ALWAYS has a shovel within reach. No shovel within
## TOOL_NEAR_M of their head for TOOL_LOST_S ⇒ the server lays a FREE one (server-owned, nobody else's, farthest from every
## other player — in a solo round that's one off the rack down at street level) on their floor in front of them, and says so.
## Whatever made it vanish, a round can never be left with zero tools again. (tests: tool_restocks, harness spleefkiosk TL)
const TOOL_NEAR_M := 2.5
const TOOL_LOST_S := 4.0
const TOOL_AGAIN_S := 6.0                ## after a restock, the next one waits this much longer (a thrown-away shovel isn't spammed back)
var _no_tool_t := {}                     ## peer -> seconds without a shovel within reach (negative = the post-restock wait)
var tool_restocks: Array = []            ## (tests) [{peer, prop, at}]
func _tool_watch(dt: float) -> void:
	if arena == null or str(mode.get("tool", "")) != "shovel": _no_tool_t.clear(); return
	for id in alive:
		if not needs_tool_prop(id): _no_tool_t.erase(id); continue
		var h := head_of(id)
		if not h.is_finite(): continue
		if _tool_near(h):
			_no_tool_t[id] = minf(float(_no_tool_t.get(id, 0.0)), 0.0); continue
		_no_tool_t[id] = float(_no_tool_t.get(id, 0.0)) + dt
		if _no_tool_t[id] >= TOOL_LOST_S:
			_no_tool_t[id] = -TOOL_AGAIN_S
			_restock(id, h)
	for k in _no_tool_t.keys():
		if not k in alive: _no_tool_t.erase(k)

## (sp7d-1117) only a VR hand needs a shovel PROP to break a tile: a desktop click and a bot strike are the fixed-impulse
## strike (STRIKE_DV, strike()) with no prop at all, so they can never be soft-locked — and a shovel laid at a bot's feet held it
## up over the hole it broke (spleef SF1–SS8 red on int7d: the round never ended). Stand-ins (no body) need nothing either.
func needs_tool_prop(id: int) -> bool:
	return rig_kind(id) == "vr"

## (sp7d-1117) WHERE a restock lies: flat, its long axis ACROSS the way to the contestant, its middle RESTOCK_OFF_M out — so no
## part of it is under their body (the 11-17 bug: laid lengthwise 0.6 m out, its near end was 0.1 m from their centre, they
## stood on it, broke their tile, and the shovel BRIDGED the hole). Both ends + the middle over tiles still standing (≤ 1),
## never the contestant's own tile. → [at, long axis] or [] when no spot is clear. Guard: test_restock_spot + harness TL4.
const RESTOCK_OFF_M := 1.0
const SHOVEL_HALF_M := 0.5
func restock_spot(h: Vector3, top: float) -> Array:
	var c: Vector3 = arena.global_position; c.y = h.y    # (toward the arena's middle: away from the parapet/edge)
	var fwd := c - h; fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.3 else Vector3.FORWARD
	var side_ := fwd.cross(Vector3.UP).normalized()
	var base := Vector3(h.x, top + 0.12, h.z)
	var mine := Rules.at(arena.to_local(Vector3(h.x, top - 0.05, h.z)) - Vector3(0, arena.FLOOR_Y, 0))
	for d in [fwd, side_, -side_, -fwd, (fwd + side_).normalized(), (fwd - side_).normalized()]:
		for r in [RESTOCK_OFF_M, RESTOCK_OFF_M + 0.5]:
			var mid: Vector3 = base + d * r
			var ax: Vector3 = d.cross(Vector3.UP).normalized()
			var ok := true
			for q in [mid, mid + ax * SHOVEL_HALF_M, mid - ax * SHOVEL_HALF_M]:
				var ti := Rules.at(arena.to_local(q) - Vector3(0, arena.FLOOR_Y, 0))
				if ti < 0 or ti >= tiles.size() or tiles[ti] > 1 or ti == mine: ok = false; break
			if ok: return [mid, ax]
	return []

func _tool_near(h: Vector3) -> bool:
	for p in arena.tool_props():
		if is_instance_valid(p) and p.is_inside_tree() and p.global_position.distance_to(h) < TOOL_NEAR_M: return true
	return false

func _restock(id: int, h: Vector3) -> void:
	var best = null; var best_d := -1.0
	for p in arena.tool_props():
		if not is_instance_valid(p) or not p.is_inside_tree() or p.is_picked_up(): continue
		if Net.online() and p.owner_peer != 1 and p.owner_peer != id and Net.names.has(p.owner_peer): continue   # someone else's
		var dmin := INF
		for o in alive:
			if o == id: continue
			var ho := head_of(o)
			if ho.is_finite(): dmin = minf(dmin, p.global_position.distance_to(ho))
		if dmin < TOOL_NEAR_M: continue                     # (in another player's reach: theirs)
		if dmin > best_d: best_d = dmin; best = p
	if best == null:
		print("[spleef] tool watch: %s has no shovel and none is free" % _name(id)); return
	# ON THEIR FLOOR (the top under their head — not "head − 1.6 m": a short body / my bot's eye is 0.3 m up)
	var top := -INF
	for fl in floors:
		var ty: float = arena.floor_top_of(fl)
		if ty <= h.y + 0.05: top = maxf(top, ty)
	if top == -INF: top = arena.floor_top_world()
	var spot := restock_spot(h, top)
	if spot.is_empty():
		print("[spleef] tool watch: no clear tile beside %s for a shovel" % _name(id)); return
	var at: Vector3 = spot[0]; var ax: Vector3 = spot[1]
	best.linear_velocity = Vector3.ZERO; best.angular_velocity = Vector3.ZERO
	var bx := ax.cross(Vector3.UP).normalized()
	best.global_transform = Transform3D(Basis(bx, ax, bx.cross(ax)).orthonormalized(), at)   # lying flat, across the way to them
	Props.snap(best)
	tool_restocks.append({"peer": id, "prop": best.prop_id, "at": at, "axis": ax, "head": h})
	_say("tool", "%s — here's a shovel, right beside you." % _name(id), {"peer": id, "prop": best.prop_id})

func _place(id: int, at: Vector3, face: Vector3) -> void:
	if not Net.online():
		if id == 0: _place_local(at, face)                  # (offline stand-ins 1001+ have no body: placing one moved ME)
	elif id == Net.self_id(): _place_local(at, face)
	else:
		Teleport.grant(id, at, "spleef place")                 # (telesafe-1106) a hop the server ORDERED: no 0.75 s wait
		_place_down.rpc_id(id, at, face)

var _told := {}                 ## peer -> [text, ms]: a refusal for someone STANDING on the pad is told once, not every tick
## board = true (spleef-1109, Zeke 11-08: "status messages ON THE KIOSK for everybody, not personal yellow text"): a rule-board
## answer goes on the kiosk's status board for everyone (synced) instead of a personal notice
func _tell(id: int, text: String, board := false) -> void:
	if board:
		if note != text: note = text; _sync_all()
		return
	var now := Time.get_ticks_msec(); var last: Array = _told.get(id, ["", -100000])
	if last[0] == text and now - int(last[1]) < 8000: return
	_told[id] = [text, now]
	if Net.online(): Net._notify(id, text)
	else: _call_local("info", text, {})

func _say(kind: String, text: String, data: Dictionary) -> void:
	if Net.online() and Net.is_server: _announce.rpc(kind, text, data)
	_call_local(kind, text, data)

func _tiles_out(ch: PackedInt32Array) -> void:
	if ch.is_empty(): return
	if Net.online() and Net.is_server: _tiles_down.rpc(ch)
	_apply_tiles(ch)

func _sync_all() -> void:
	var st := _state_dict()
	if Net.online() and Net.is_server: _state_down.rpc(st)
	_apply_state(st)

func _state_dict() -> Dictionary:
	return {"phase": phase, "mode": mode, "joined": joined, "alive": alive, "side": side, "floors": floors, "top": top, "call": last_call,
		"tiles": Rules.pack(tiles), "names": joined.map(func(i): return _name(i)), "lobby": lobby.map(func(i): return _name(i)),
		"readied": readied.map(func(i): return _name(i)), "pads": ready_pads, "rule_by": rule_by, "n_ready": readied.size(), "n_lobby": lobby.size(),
		"lobby_ids": lobby, "ready_ids": readied, "solo": solo, "result": result, "note": note, "t_in": t_in, "solo_tiles": solo_tiles}

## a late joiner (net.gd _admit): the round as it is, the floor as it is — they watch until the next round
func send_all_to(id: int) -> void:
	top = Rules.board_top(board)
	_state_down.rpc_id(id, _state_dict())

func _load_board() -> void:
	if not FileAccess.file_exists(BOARD_PATH): return
	var d = JSON.parse_string(FileAccess.get_file_as_string(BOARD_PATH))
	if d is Dictionary: board = d; top = Rules.board_top(board)

func _save_board() -> void:
	var f := FileAccess.open(BOARD_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(board, " ")); f.close()

# ================================================================ CLIENT side (every peer)
var _st := {}
func _apply_state(st: Dictionary) -> void:
	_st = st
	if not authority():
		phase = str(st.get("phase", "idle")); mode = Rules.clean_mode(st.get("mode", {})); joined = st.get("joined", [])
		alive = st.get("alive", []); side = int(st.get("side", Rules.MAX_SIDE)); top = st.get("top", [])
		floors = int(st.get("floors", Rules.MAX_FLOORS)); rule_by = str(st.get("rule_by", ""))
		ready_pads = st.get("pads", []); lobby = st.get("lobby_ids", []); readied = st.get("ready_ids", [])
		tiles = Rules.unpack(st.get("tiles", PackedByteArray()), Rules.N_TILES)
		solo = bool(st.get("solo", false)); result = str(st.get("result", "")); note = str(st.get("note", ""))
		t_in = float(st.get("t_in", 0.0)); solo_tiles = int(st.get("solo_tiles", 0))
	_st_ms = Time.get_ticks_msec()
	if arena:
		arena.set_floor(tiles, mode.material, side, floors, _solid_floors())
		arena.show_ready(ready_pads)
	_show(); changed.emit()

func _apply_tiles(ch: PackedInt32Array) -> void:
	for k in range(0, ch.size() - 1, 2):
		var i := ch[k]; var s := ch[k + 1]
		if i < 0 or i >= tiles.size() or s < 0 or s > 3: continue
		tiles[i] = s
		if arena: arena.set_tile(i, s)
	changed.emit()

## every call is a MEGAPHONE call (spleef2-1105): data.pa = true; the board captions it; anyone near the horns gets the
## caption as a notice; Iris's bot gets it as an event to SPEAK ("megaphone": true only while a ROUND is on — then her voice goes
## out of the horns; lobby calls are her normal voice, b3s 11-07)
const ROUND_CALLS := ["countdown", "go", "out", "winner", "draw", "sudden", "knock"]   ## (b3s) a round's calls (the phase sync may land after the call)
const PA_KINDS := ["countdown", "go", "out", "winner", "draw", "sudden", "info", "ready", "mode", "lobby", "knock", "solo", "solo_end", "tool"]
## (spleef-1109) the waiting-area calls go on the KIOSK's status board for everyone, not a personal notice (the round's calls —
## countdown, go, out, winner — still reach the players up on the floors, far from the kiosk)
const BOARD_KINDS := ["ready", "mode", "lobby", "solo"]
func _call_local(kind: String, text: String, data: Dictionary) -> void:
	last_call = text; calls.append([kind, text])
	if calls.size() > 50: calls.pop_front()
	data = data.duplicate(); data["pa"] = true
	announced.emit(kind, text, data)
	var p = Net.world.player if Net.world else null
	var e: Vector3 = (megaphone.ear() if megaphone else Vector3.INF)
	if p and "_pos" in p: e = p._pos
	if megaphone and e.is_finite():
		pa_calls += 1; pa_heard.append([kind, snappedf(megaphone.spl_at(e), 0.1)])
		if pa_heard.size() > 30: pa_heard.pop_front()
	if p and "_events" in p:                                    # my bot (Iris the referee): an event her body can SPEAK
		p._events.append({"type": "spleef", "kind": kind, "say": text, "data": data, "megaphone": megaphone != null and (megaphone.live() or kind in ROUND_CALLS), "t": Time.get_unix_time_from_system()})
	elif p and p.has_method("show_notice") and kind in PA_KINDS and not (kind in BOARD_KINDS and not _live_kiosks().is_empty()) \
			and (kind == "info" or megaphone == null or not e.is_finite() or megaphone.near(e)):
		p.show_notice("📣 SPLEEF: " + text)
	_show()

func _show() -> void:
	if arena == null: return
	var nr := int(_st.get("n_ready", readied.size())) if not authority() else readied.size()
	var nl := int(_st.get("n_lobby", lobby.size())) if not authority() else lobby.size()
	var head: String = {"idle": "SPLEEF — come down to the waiting area", "lobby": "SPLEEF — %d of %d ready" % [nr, nl], "countdown": "GOING UP…",
		"play": "SPLEEF — %d standing · %d floors" % [alive.size(), floors], "winner": "ROUND OVER"}.get(phase, "SPLEEF")
	var lines := ["LEADERBOARD"]
	for k in top.size(): lines.append("%d. %s — %d wins / %d" % [k + 1, str(top[k].name), int(top[k].wins), int(top[k].rounds)])
	var rd: Array = _st.get("readied", []) if not authority() else readied.map(func(i): return _name(i))
	var lb: Array = _st.get("lobby", []) if not authority() else lobby.map(func(i): return _name(i))
	var roster := []
	for n in lb:
		roster.append(("✔ " if n in rd else "· ") + str(n))
	var rules := "%s\nNEXT: %s\n%s\n%s\nREADY: %s\n%s" % [head, mode_text(mode), Rules.floor_line(str(mode.material), false), ("(" + rule_by + ")") if rule_by != "" else "anyone here can change the rules (buttons)",
		"  ".join(roster) if not roster.is_empty() else "nobody yet — stand on a READY pad", ("📣 " + last_call) if last_call != "" else ""]
	arena.show_text(head + ("\n📣 " + last_call if last_call != "" else ""), "next: " + mode_text(mode), "\n".join(lines), rules)
	_live_update()

## ---------- THE KIOSK'S LIVE STATUS BOARD (spleef-1109) ----------
## the same words on every peer (built from synced state): the headline, what's needed / the countdown / the result, the next
## round's settings, what the chosen floor does, the last change (or the last refusal)
func _live_kiosks() -> Array:
	if arena == null or not "holo_places" in arena or arena.holo_places == null: return []
	return (arena.holo_places as Array).filter(func(n): return is_instance_valid(n) and n.get("live_lbl") != null)

func t_now() -> float:          ## the phase clock here (a client runs it on from the last synced t_in)
	return t_in + (0.0 if authority() else (Time.get_ticks_msec() - _st_ms) / 1000.0)

func live_lines() -> Array:
	var nr := readied.size(); var nl := lobby.size()
	if not authority(): nr = int(_st.get("n_ready", nr)); nl = int(_st.get("n_lobby", nl))
	var head := ""; var sub := ""
	match phase:
		"idle", "lobby":
			if nr == 0: head = "SPLEEF — stand on a READY pad"; sub = "Alone? Press PLAY SOLO below"
			elif nr < Rules.MIN_PLAYERS:
				head = "%d READY — NEED %d MORE PLAYER%s" % [nr, Rules.MIN_PLAYERS - nr, "" if Rules.MIN_PLAYERS - nr == 1 else "S"]
				sub = "…or press PLAY SOLO to practise"
			elif nr < nl: head = "%d of %d READY" % [nr, nl]; sub = "Waiting for everyone here to stand on a pad"
			else: head = "%d READY" % nr
		"countdown":
			head = ("SOLO — " if solo else "") + "STARTING IN %d" % maxi(1, int(ceil(Rules.COUNTDOWN_S - t_now())))
			sub = ", ".join(joined.map(func(i): return _name(i))) if authority() else ", ".join(_st.get("names", []))
		"play":
			if solo:
				head = "SOLO PRACTICE — %d s" % int(t_now())
				sub = "%d tile%s broken · ends at %d s or when you fall" % [solo_tiles, "" if solo_tiles == 1 else "s", int(Rules.SOLO_S)]
			else: head = "ROUND ON — %d STANDING" % alive.size()
		"winner":
			head = "PRACTICE OVER" if solo else "ROUND OVER"; sub = result
	if note != _note_seen[0]: _note_seen = [note, Time.get_ticks_msec()]
	var fresh := note != "" and Time.get_ticks_msec() - int(_note_seen[1]) < NOTE_S * 1000.0
	return [head, sub, "NEXT: " + mode_text(mode).to_upper(), Rules.floor_line(str(mode.material), false), note if fresh else rule_by]

func _live_update() -> void:
	var ks := _live_kiosks()
	if ks.is_empty(): return
	var lines := live_lines()
	for k in ks: k.set_live(lines)

var _live_acc := 0.0
func _process(delta: float) -> void:      # (the countdown / the solo clock / a fresh note tick on the board: 4 Hz, only then)
	if arena == null or not (phase in ["countdown", "play"] or (note != "" and Time.get_ticks_msec() - int(_note_seen[1]) < NOTE_S * 1000.0 + 500)): return
	_live_acc += delta
	if _live_acc < 0.25: return
	_live_acc = 0.0; _live_update()

## the local player's hit on a tile (Impacts saw a prop I simulate hit a tile body, or a desktop/bot strike)
func tile_hit_local(tile: int, kind: String, dv: float) -> void:
	if arena: arena.set_meta("last_local_hit", tile)
	if authority(): hit_server(me(), tile, kind, dv)
	else: _hit_up.rpc_id(1, tile, kind, dv)

## Impacts: a prop I simulate just hit `o` with this velocity change
## A SNOWBALL splats: its damage is its speed INTO the hit (it stops dead — a glancing snowball's Δv is only the normal part),
## and it's gone (back in the bin). A shovel is judged on its velocity change at the blade (a stab stops it).
func on_prop_hit(p, o, dv: float, dvv: Vector3, speed := 0.0) -> void:
	if arena == null or not p.has_meta("spleef_tool"): return
	var snow: bool = str(p.get_meta("spleef_tool")) == "snowball"
	if o is CollisionObject3D and o.has_meta("spleef_tile"):
		tile_hit_local(int(o.get_meta("spleef_tile")), str(p.prop_id), maxf(dv, speed) if snow else dv)
		if snow: _splat.call_deferred(p)
		return
	var target := _peer_of(o)
	if target >= 0 and mode.hits == "on":
		var v := -dvv.normalized() * minf(dv * p.mass, Rules.KNOCK_MAX) if dvv.length() > 0.01 else Vector3.ZERO
		v.y = maxf(v.y, 0.8)
		knock_request(target, v)

func _splat(p) -> void:                       # (the peer simulating it puts it back in the bin; Props.snap tells everyone)
	if not is_instance_valid(p) or p.is_picked_up(): return
	var h = p.get_meta("home", null)
	if not h is Transform3D: return
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.global_transform = h; Props.snap(p)

func _peer_of(o) -> int:
	var n = o
	for k in 4:
		if n == null: return -1
		if n.get("peer_id") != null and n.get("display_name") != null: return int(n.peer_id)
		n = n.get_parent()
	return -1

## a tool I simulate hit player `target` (or my bot asks the same): the server decides (hits mode, range, cooldown, cap)
func knock_request(target: int, v: Vector3) -> void:
	if authority(): knock_server(me(), target, v)
	else: _knock_up.rpc_id(1, target, v)

## DESKTOP: holding a shovel, a click stabs the tile you're looking at if it's within reach (one ray, the tile bodies)
func desktop_strike(from: Vector3, dir: Vector3, exclude: Array = []) -> bool:
	if arena == null: return false
	var q := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * Rules.REACH_M); q.exclude = exclude
	var hit: Dictionary = arena.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit.collider as Object).has_meta("spleef_tile"): return false
	strike(int(hit.collider.get_meta("spleef_tile"))); return true

## desktop click / my bot: a strike on the tile in front within reach (fixed impulse, doc §4)
func strike(tile: int) -> void:
	tile_hit_local(tile, "strike:" + str(mode.tool), 0.0)

func press(kind: String) -> void:
	if authority(): press_server(me(), kind)
	else: _press_up.rpc_id(1, kind)

func _place_local(at: Vector3, face: Vector3) -> void:
	if arena == null: return
	var me_ = Net.world.player if Net.world else null
	if me_ == null: return
	arena._send(me_, at, face, arena.get_parent(), "spleef place")

func _knock_apply(v: Vector3) -> void:
	var p = Net.world.player if Net.world else null
	if p == null: return
	if "_knock_v" in p: p._knock_v += v; p._stay_after_knock = true            # my bot's eye
	elif p is CharacterBody3D: p.velocity += v
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity += v
	calls.append(["knocked", "knocked %s" % v]); announced.emit("knocked", "knocked", {"v": v})

## my BOT's eye has no gravity of its own: a contestant's eye FALLS when the floor under it goes (rig_iris asks every tick).
## → the fall speed to use this tick, or NAN (not mine to move)
func bot_fall(bot: Node3D, pos: Vector3, vy: float, delta: float, eye_r: float) -> float:
	if arena == null or not me() in joined: return NAN          # (a contestant — out or not: you fall all the way down)
	var l: Vector3 = arena.to_local(pos)
	if absf(l.x) > arena.HALF or absf(l.z) > arena.HALF or l.y > arena.SHAFT_TOP or l.y < 0.0: return NAN
	var q := PhysicsRayQueryParameters3D.create(pos, pos - Vector3(0, eye_r + 0.06 - minf(vy, 0.0) * delta, 0))
	q.exclude = [bot.get_rid()] if bot is CollisionObject3D else []
	var hit := bot.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty(): return 0.0
	return vy - 9.80665 * delta

# ================================================================ RPCs
@rpc("any_peer", "reliable")
func _hit_up(tile: int, kind: String, dv: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "blade") or kind.length() > 32: return
	hit_server(id, tile, kind, dv)

@rpc("any_peer", "reliable")
func _throw_up(from: Vector3, vel: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "blade"): return
	throw_server(id, from, vel)

@rpc("authority", "reliable")
func _ball_down(id: int, from: Vector3, vel: Vector3) -> void:
	if from.is_finite() and vel.is_finite(): _spawn_ball(id, from, vel.limit_length(Rules.MAX_THROW), false)

@rpc("any_peer", "reliable")
func _knock_up(target: int, v: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "blade"): return
	knock_server(id, target, v)

@rpc("any_peer", "reliable")
func _press_up(kind: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action") or kind.length() > 12: return
	press_server(id, kind)

@rpc("authority", "reliable")
func _tiles_down(ch: PackedInt32Array) -> void:
	_apply_tiles(ch)

@rpc("authority", "reliable")
func _state_down(st: Dictionary) -> void:
	_apply_state(st)

@rpc("authority", "reliable")
func _announce(kind: String, text: String, data: Dictionary) -> void:
	_call_local(kind, text, data)

@rpc("authority", "reliable")
func _place_down(at: Vector3, face: Vector3) -> void:
	if at.is_finite(): _place_local(at, face)

@rpc("authority", "reliable")
func _knock_down(v: Vector3) -> void:
	if v.is_finite(): _knock_apply(v.limit_length(Rules.KNOCK_MAX))

# ================================================================ tests (offline only)
func test_status() -> Dictionary:
	var gone := 0; var cracked := 0; var play := 0
	for s in tiles:
		if s == 2: gone += 1
		elif s == 1: cracked += 1
		if s <= 2: play += 1
	var per_floor := []
	for f in Rules.MAX_FLOORS:
		var n := 0
		for k in Rules.PER_FLOOR:
			if tiles[f * Rules.PER_FLOOR + k] <= 2: n += 1
		per_floor.append(n)
	return {"phase": phase, "t_in": t_in, "mode": mode, "joined": joined, "alive": alive, "outs": outs, "side": side, "gone": gone,
		"floors": floors, "per_floor": per_floor, "lobby": lobby, "readied": readied, "pads": ready_pads, "rule_by": rule_by, "ready_t": ready_t,
		"throws": throws_judged.duplicate(), "balls": balls_made, "balls_alive": _balls.filter(func(x): return is_instance_valid(x)).size(), "pulls": pocket_pulls, "reload": reload_frac(),
		"floors_shown": arena.floors_shown if arena else -1, "pa_calls": pa_calls, "pa_heard": pa_heard.duplicate(),
		"megaphone": megaphone.status() if megaphone else {}, "build_ms": arena.build_ms if arena else -1.0,
		"cracked": cracked, "in_play": play, "calls": calls.duplicate(), "judged": hits_judged.duplicate(), "top": top,
		"debris": arena.debris_made if arena else -1, "arena_at": arena.global_position if arena else null,
		"floor_y": arena.floor_top_world() if arena else null,
		"live": str(_live_kiosks()[0].live_text) if not _live_kiosks().is_empty() else "", "solo": solo}

func test_tool_watch() -> Dictionary:       ## (tests, d7c-small-1115) the tool watch's view
	var near := {}
	for id in alive:
		var h := head_of(id); near[str(id)] = _tool_near(h) if h.is_finite() else false
	var needs := {}
	for id in alive: needs[str(id)] = needs_tool_prop(id)
	return {"restocks": tool_restocks.duplicate(), "no_tool_t": _no_tool_t.duplicate(), "near": near, "tool": mode.get("tool", ""), "needs": needs}

func test_tiles() -> Array:
	var out := []
	for s in tiles: out.append(int(s))
	return out

func test_tile_world(i: int) -> Vector3:
	return arena.tile_world(i) if arena else Vector3.INF

func test_tile_at(p) -> int:
	if p is Array: p = Vector3(float(p[0]), float(p[1]), float(p[2]))
	return Rules.at(arena.to_local(p) - Vector3(0, arena.FLOOR_Y, 0)) if arena else -1

func test_set(key: String, val) -> void:     ## e.g. ("t_in", 99.0) to skip the grace / the lobby timer
	set(key, val)

func test_fake_players(n: int) -> void:      ## offline: n extra contestants (ids 1001..), always in the lobby + READY (rules only)
	_fakes.clear()
	for k in n: _fakes.append(1001 + k)

func test_floor_top(f: int) -> float:
	return arena.floor_top_of(f) if arena else NAN

func test_lobby() -> Dictionary:
	if arena == null: return {}
	var pads := []
	for p in arena.ready_pads: pads.append(arena.to_global(p))
	var b: Dictionary = {}
	for k in arena.buttons: b[k] = arena.buttons[k].global_position
	return {"centre": arena.to_global(arena.lobby_at), "pads": pads, "buttons": b, "rules_text": arena.rules_lbl.text if arena.rules_lbl else ""}

## (tests) the VR pocket without a headset: a stand-in palm at `palm` (world), my head transform from the bot → grip, then
## release with `vel`
func test_pocket(hand: int, head_o: Array, yaw_deg: float, palm_at: Array, vel: Array) -> Dictionary:
	var head := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(head_o[0], head_o[1], head_o[2]))
	var palm := Node3D.new(); arena.add_child(palm); palm.global_position = Vector3(palm_at[0], palm_at[1], palm_at[2])
	var got := pocket_grip(hand, head, palm)
	var thrown := pocket_release(hand, Vector3(vel[0], vel[1], vel[2])) if got else false
	palm.queue_free()
	return {"pulled": got, "thrown": thrown}

func test_out(id: int) -> void:
	_out(id, "test")

func test_board_path() -> String:
	return ProjectSettings.globalize_path(BOARD_PATH)

func test_desktop_strike(f: Array, d: Array) -> bool:
	return desktop_strike(Vector3(f[0], f[1], f[2]), Vector3(d[0], d[1], d[2]))

func test_desktop_throw(f: Array, d: Array) -> bool:
	return desktop_throw(Vector3(f[0], f[1], f[2]), Vector3(d[0], d[1], d[2]))

func test_throw_server(id: int, f: Array, v: Array) -> bool:
	return throw_server(id, Vector3(f[0], f[1], f[2]), Vector3(v[0], v[1], v[2]))

func test_throw_hits() -> Array:            ## (tests) what the throws' hits were judged
	return hits_judged.filter(func(j): return j.tool == "throw")

## (tests, spleef-1109) the kiosk's live board as every peer draws it + the solo state
func test_live() -> Dictionary:
	var ks := _live_kiosks()
	return {"lines": live_lines(), "kiosks": ks.size(), "text": str(ks[0].live_text) if not ks.is_empty() else "",
		"solo": solo, "solo_tiles": solo_tiles, "result": result, "note": note, "rule_n": rule_n,
		"kiosk_at": ks[0].button_world("act:solo") if not ks.is_empty() else Vector3.INF}

func test_kiosk_press(id: String) -> bool:   ## (tests) the PLAY SOLO button on the first live kiosk, as a click
	var ks := _live_kiosks()
	if ks.is_empty(): return false
	for b in ks[0].buttons:
		if b.id == id: b.node.point_press(); return true
	return false

## (tests, spleef-1109) the shovels' real physics: mass, centre of mass (prop frame), inertia, the handle grip
func test_tools() -> Array:
	var out := []
	if arena == null: return out
	for p in arena.tool_props():
		var g: Array = p.grips
		out.append({"id": p.prop_id, "kg": snappedf(p.mass, 0.001), "com": p.center_of_mass, "inertia": p.inertia, "grips": g.size(),
			"grip_len": float(g[0].get("len", 0.0)) if not g.is_empty() else 0.0, "ccd": p.continuous_cd,
			"probe_top": p.grip_probe(p.global_transform * Vector3(0, 0.25, 0.03)), "probe_mid": p.grip_probe(p.global_transform * Vector3(0, -0.1, 0.03)),
			"probe_d": p.grip_probe(p.global_transform * Vector3(0, 0.475, 0.03)),
			"probe_blade": p.grip_probe(p.global_transform * Vector3(0.09, -0.42, 0.0)), "look": p.get_node_or_null("Look") != null,
			"vis_model": str(p.vis_model)})
	return out
