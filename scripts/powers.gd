extends Node
const WebSling := preload("res://scripts/web_sling.gd")
## POWERS (Zeke 10-25: "superpowers, choosable in the menu … or anyone else that we give that power").
## Lives at /root/Net/Powers (Net makes it) so its RPCs have the same path on every peer.
##   · LIST = the powers that exist. Each player PICKS one (Settings ▸ Powers; saved in Settings powers/power).
##   · the SERVER decides who may: [powers] open = true (default) ⇒ anyone may pick any power; open = false ⇒ only
##     hosts (admins) + people a host GAVE it to (grants by name, saved in server.cfg). Hosts give/take in the menu.
##   · WEB SLINGING (web_sling.gd): the swinger's own client simulates its motion (like all locomotion here) and tells
##     the server when a web sticks / lets go; the server checks (has the power? anchor within reach of where it
##     knows that person is? rate) and relays; everyone draws that person's web lines from their hand to the anchor.
##     Their swinging motion is just their pose stream (remote_avatar.gd interpolates it).
## Offline: picks + webs apply locally (no server).

signal changed(id: int)                ## someone's power changed (id = peer, or my id / 0 offline)
const LIST := {
	"": {"name": "No power", "desc": "Just you."},
	"web": {"name": "Web slinging", "desc": "Desktop: hold right / left mouse = web from that hand (aim with the crosshair), let go = fling; Shift or wheel = reel in, Space = let go of both.\nVR: trigger = shoot a web from that hand, hold to swing, let go to fling; grip = reel in; yank your hand back = zip."},
	"flight": {"name": "Flight", "desc": "Desktop: jump, then Space again in the air = fly. WASD = where you look, Space up, C down, Shift fast, nothing = hover; double-tap Space = stop.\nVR: jump (A), then A again in the air = fly. Triggers = thrust where that hand points (both full = fast), let go = hover; A twice = stop flying."},
}
const WEB_REACH_SLACK := 12.0          ## server: an anchor may be RANGE + this from where it last saw you (latency)

var picked := {}                       ## peer id -> power id ("" = none). Offline: key 0.
var webs := {}                         ## peer id -> {hand: anchor Vector3}
var grants := {}                       ## server: lower-case name -> Array of powers a host gave them
var open := true                       ## server: anyone may pick any power
var _lines := {}                       ## "id:hand" -> MeshInstance3D (others' webs, drawn here)
var _headless := DisplayServer.get_name() == "headless"
var _cfg_loaded := false

func my_key() -> int:
	return multiplayer.get_unique_id() if Net.online() else 0

## my power right now: online = what the server confirmed; offline = what I picked (it's your game)
func mine() -> String:
	if Net.online() and not Net.is_server: return str(picked.get(multiplayer.get_unique_id(), ""))
	return str(Settings.get_value("powers", "power"))

func power_of(id: int) -> String:
	return str(picked.get(id, ""))

func label(p: String) -> String:
	return str(LIST.get(p, {}).get("name", p))

## the local player chooses a power (the menu, or a test). Online the server decides; the answer comes back as _set.
func pick(p: String) -> void:
	if not LIST.has(p): return
	Settings.set_value("powers", "power", p)
	if Net.online() and not Net.is_server: _pick_up.rpc_id(1, p)
	else: _apply(my_key(), p)

## after joining (welcome), re-ask for the power I had picked
func on_joined() -> void:
	var p := str(Settings.get_value("powers", "power"))
	if p != "" and LIST.has(p): _pick_up.rpc_id(1, p)

func _apply(id: int, p: String) -> void:
	var was := power_of(id)
	if p == "": picked.erase(id)
	else: picked[id] = p
	if was == "web" and p != "web": _clear_webs(id)
	changed.emit(id)
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice") and was != p and (id == my_key() or (Net.online() and id == multiplayer.get_unique_id())):
		var d: PackedStringArray = str(LIST.get(p, {}).get("desc", "")).split("\n")
		me.show_notice(label(p) + " — " + (d[1] if d.size() > 1 and str(me.get("rig_kind")) == "vr" else d[0]).trim_prefix("Desktop: ").trim_prefix("VR: ") if p != "" else "No power")

# ---------------------------------------------------------------- server side
func _load_cfg() -> void:
	if _cfg_loaded: return
	_cfg_loaded = true
	var c := ConfigFile.new()
	if c.load(Net.SERVER_CFG) == OK:
		open = bool(c.get_value("powers", "open", true))
		grants = c.get_value("powers", "grants", {})

func _save_cfg() -> void:
	var c := ConfigFile.new(); c.load(Net.SERVER_CFG)
	c.set_value("powers", "open", open); c.set_value("powers", "grants", grants)
	c.save(Net.SERVER_CFG)

func allowed(id: int, p: String) -> bool:
	if p == "": return true
	if not LIST.has(p): return false
	if not Net.is_server: return true                     # offline: it's your game
	_load_cfg()
	if open or Net.admins.has(id): return true
	return p in grants.get(str(Net.names.get(id, "")).to_lower(), [])

@rpc("any_peer", "reliable")
func _pick_up(p: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action") or p.length() > 24: return
	if not allowed(id, p):
		Net._notify(id, "You don't have %s — ask a host to give it to you." % label(p)); _set_power.rpc_id(id, id, ""); return
	_apply(id, p)
	_set_power.rpc(id, p)

@rpc("authority", "reliable")
func _set_power(id: int, p: String) -> void:
	_apply(id, p)

## a HOST gives / takes a power ("or anyone else that we give that power"); also the open switch
func grant(target_id: int, p: String, on: bool) -> void:
	if Net.online() and not Net.is_server: _grant_up.rpc_id(1, target_id, p, on)

func set_open(on: bool) -> void:
	if Net.online() and not Net.is_server: _open_up.rpc_id(1, on)

@rpc("any_peer", "reliable")
func _grant_up(target_id: int, p: String, on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.admins.has(id) or not Net._rate_ok(id, "action") or not LIST.has(p) or p == "" or not Net.names.has(target_id): return
	_load_cfg()
	var key := str(Net.names[target_id]).to_lower()
	var g: Array = grants.get(key, []).duplicate()
	if on and not p in g: g.append(p)
	if not on: g.erase(p)
	grants[key] = g; _save_cfg()
	Net._notify(target_id, ("%s gave you %s — pick it in Settings ▸ Powers" if on else "%s took %s away") % [Net.names[id], label(p)])
	if not on and power_of(target_id) == p and not allowed(target_id, p): _apply(target_id, ""); _set_power.rpc(target_id, "")
	_policy.rpc(open, grants)

@rpc("any_peer", "reliable")
func _open_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.admins.has(id) or not Net._rate_ok(id, "action"): return
	_load_cfg(); open = on; _save_cfg()
	if not open:                                            # powers people no longer may have drop
		for pid in picked.keys():
			if not allowed(pid, power_of(pid)): _apply(pid, ""); _set_power.rpc(pid, "")
	_policy.rpc(open, grants)

@rpc("authority", "reliable")
func _policy(o: bool, g: Dictionary) -> void:
	open = o; grants = g; changed.emit(-1)

## a late joiner learns who has what + every web that's on right now
func send_all_to(id: int) -> void:
	_load_cfg()
	_policy.rpc_id(id, open, grants)
	for pid in picked: _set_power.rpc_id(id, pid, picked[pid])
	for pid in webs:
		for h in webs[pid]: _web_down.rpc_id(id, pid, int(h), true, webs[pid][h])

func peer_gone(id: int) -> void:
	picked.erase(id); _clear_webs(id)

# ---------------------------------------------------------------- webs
## the local swinger: a web stuck (on) / let go (off)
func web_event(hand: int, on: bool, at: Vector3) -> void:
	if Net.online() and not Net.is_server: _web_up.rpc_id(1, hand, on, at)
	else: _web_state(my_key(), hand, on, at)

var _web_seq := {}                     ## server: "id:hand" -> event counter (a deferred check never undoes a newer event)
@rpc("any_peer", "reliable")
func _web_up(hand: int, on: bool, at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "web") or hand < 0 or hand > 1 or not at.is_finite(): return
	var k := "%d:%d" % [id, hand]
	_web_seq[k] = int(_web_seq.get(k, 0)) + 1
	var seq: int = _web_seq[k]
	if on:
		if power_of(id) != "web": return
		if not _in_reach(id, at):
			# just teleported (a gate)? the pose from there may not be here yet: look again in a moment, once
			await get_tree().create_timer(0.3).timeout
			if int(_web_seq.get(k, 0)) != seq or not Net.names.has(id) or power_of(id) != "web" or not _in_reach(id, at): return
	_web_state(id, hand, on, at)
	for other in Net.names.keys(): if other != id: _web_down.rpc_id(other, id, hand, on, at)

## a web can't reach further than RANGE (+ latency slack) from where I last heard that person was (the NEWEST pose, not
## the 0.1 s-late interpolated copy)
func _in_reach(id: int, at: Vector3) -> bool:
	var r = Net._remotes.get(id)
	if r == null: return false
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	return hp.distance_to(at) <= WebSling.RANGE + WEB_REACH_SLACK

@rpc("authority", "reliable")
func _web_down(id: int, hand: int, on: bool, at: Vector3) -> void:
	_web_state(id, hand, on, at)

func _web_state(id: int, hand: int, on: bool, at: Vector3) -> void:
	if on:
		if not webs.has(id): webs[id] = {}
		webs[id][hand] = at
	elif webs.has(id):
		webs[id].erase(hand)
		if webs[id].is_empty(): webs.erase(id)
	var k := "%d:%d" % [id, hand]
	if not on and _lines.has(k): _lines[k].queue_free(); _lines.erase(k)

func _clear_webs(id: int) -> void:
	for h in [0, 1]: if webs.has(id) and webs[id].has(h): _web_state(id, h, false, Vector3.ZERO)
	webs.erase(id)

## others' webs: from their (interpolated) hand to the anchor, every frame
func _process(_delta: float) -> void:
	if webs.is_empty() or _headless: return
	for id in webs:
		var r = Net._remotes.get(id)
		if r == null: continue
		for h in webs[id]:
			var k := "%d:%d" % [id, h]
			if not _lines.has(k): _lines[k] = WebSling.make_line(self)
			WebSling.place_line(_lines[k], r._hands[h].global_position, webs[id][h])

## for tests/bots: what this peer sees of someone's webs  → [[hand, anchor], …]
func webs_of(id: int) -> Array:
	var out := []
	for h in webs.get(id, {}): out.append([h, webs[id][h]])
	return out
