extends Node
const WebSling := preload("res://scripts/web_sling.gd")
const WebLook := preload("res://scripts/web_look.gd")
const SkyLanes := preload("res://scripts/city_skylanes.gd")
## POWERS (Zeke 10-25: "superpowers, choosable in the menu … or anyone else that we give that power").
## Lives at /root/Net/Powers (Net makes it) so its RPCs have the same path on every peer.
##   · LIST = the powers that exist. Each player PICKS one (Settings ▸ Powers; saved in Settings powers/power).
##   · the SERVER decides who may: [powers] open = true (default) ⇒ anyone may pick any power; open = false ⇒ only
##     hosts (admins) + people a host GAVE it to (grants by name, saved in server.cfg). Hosts give/take in the menu.
##   · a web on a FLYING CAR (city_skylanes.gd, 11-01) goes up as "car:K" + a car-local point: the server checks it
##     against ITS OWN pose of car K from the shared clock (the point is on that car, the car is within reach of you), and
##     every peer draws the strand to its own pose of the car — they all agree with no car traffic at all
##   · WEB SLINGING (web_sling.gd): the swinger's own client simulates its motion (like all locomotion here) and tells
##     the server when a web sticks / lets go; the server checks (has the power? anchor within reach of where it
##     knows that person is? rate) and relays; everyone draws that person's web lines from their hand to the anchor.
##     Their swinging motion is just their pose stream (remote_avatar.gd interpolates it).
## Offline: picks + webs apply locally (no server).

signal changed(id: int)                ## someone's power changed (id = peer, or my id / 0 offline)
const LIST := {
	"": {"name": "No power", "desc": "Just you."},
	"web": {"name": "Web slinging", "desc": "Desktop: hold right / left mouse = shoot a web from that hand (it sticks if you're still holding when it lands), let go = let go; hold Shift + let go = PULL (longer = harder fling); wheel = reel; middle mouse = a web ball (glues things ~2 min); Space at a wall = cling + climb (W climbs); B = sticky ↔ bouncy balls; Space while webbed = let go of both.\nVR: grabbing always wins (props, holds). Trigger FULLY = shoot a web, keep it held and it sticks; PULL your hand back to fling (harder = faster); let go = it hangs ~10 s (grab it to climb), then dissolves. Click a stick while holding a strand = tie it off. Tap B (right) / Y (left) or grip twice quickly = a web ball (glues things ~2 min); B/Y twice = sticky ↔ bouncy. Grip a wall = cling + climb."},
	"flight": {"name": "Flight", "desc": "Desktop: jump, then Space again in the air = fly. WASD = where you look, Space up, C down, Shift fast, nothing = hover; double-tap Space = stop.\nVR: jump (A — tap, or HOLD for a bigger jump), then A again in the air = fly. Make a FIST and punch out where you want to go (further = faster, both fists = boost); open hands = hover; left stick drifts. A twice = stop."},
}
const WEB_REACH_SLACK := 12.0          ## server: an anchor may be RANGE + this from where it last saw you (latency)
const CAR_STICK_SLACK := 14.0          ## server: a web on a FLYING CAR — the reported stick point may be this far from where the
                                       ## server's own clock puts that point of the car (22 m/s × ~0.5 s of latency + jitter)

var picked := {}                       ## peer id -> power id ("" = none). Offline: key 0.
var webs := {}                         ## peer id -> {hand: anchor Vector3}
var grants := {}                       ## server: lower-case name -> Array of powers a host gave them
var open := true                       ## server: anyone may pick any power
var _lines := {}                       ## "id:hand" -> MeshInstance3D (others' webs, drawn here)
var _headless := DisplayServer.get_name() == "headless"
var _cfg_loaded := false
var glue: Node                         ## web balls + glue (web_glue.gd): /root/Net/Powers/WebGlue
var strands: Node                      ## loose (10 s) + constructed strands (web_strands.gd): /root/Net/Powers/WebStrands
var _flying := {}                      ## "id:hand" -> {to, t, dist} others' strands in flight (looks only)
var _fades := []                       ## others' strands dissolving: {mi, from, to, t}
var _props_of := {}                    ## "id:hand" -> [prop_id, local] others' webs on a moving PROP

func _ready() -> void:
	glue = Node.new(); glue.set_script(load("res://scripts/web_glue.gd")); glue.name = "WebGlue"; add_child(glue)
	strands = Node.new(); strands.set_script(load("res://scripts/web_strands.gd")); strands.name = "WebStrands"; add_child(strands)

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
		for h in webs[pid]:
			_web_down.rpc_id(id, pid, int(h), true, webs[pid][h])
			var pk := "%d:%d" % [pid, h]
			if _props_of.has(pk): _web_prop_down.rpc_id(id, pid, int(h), _props_of[pk][0], _props_of[pk][1])
	glue.send_all_to(id)
	strands.send_all_to(id)

func peer_gone(id: int) -> void:
	picked.erase(id); _clear_webs(id)
	if strands: strands.peer_gone(id)

# ---------------------------------------------------------------- webs
## the local swinger: a web stuck (on) / let go (off). body = what it stuck to (a loose PROP: others draw to the prop)
func web_event(hand: int, on: bool, at: Vector3, body = null) -> void:
	var ref := ""; var loc := Vector3.ZERO
	if on and body is RigidBody3D and "prop_id" in body and is_instance_valid(body):
		ref = str(body.prop_id); loc = body.global_transform.affine_inverse() * at
	elif on and body is Node3D and is_instance_valid(body) and (body as Node).has_meta("flycar"):
		ref = "car:%d" % int(body.get_meta("flycar")); loc = WebSling.body_xf(body).affine_inverse() * at
	if Net.online() and not Net.is_server:
		_web_up.rpc_id(1, hand, on, at)
		if ref != "": _web_prop_up.rpc_id(1, hand, ref, loc)
	else:
		_web_state(my_key(), hand, on, at)
		if ref != "": _web_prop(my_key(), hand, ref, loc)

## the local swinger SHOT a strand (it's flying out to `to`) — everyone else sees it leave the hand
func web_fire(hand: int, _from: Vector3, to: Vector3) -> void:
	if Net.online() and not Net.is_server: _fire_up.rpc_id(1, hand, to)

var _web_seq := {}                     ## server: "id:hand" -> event counter (a deferred check never undoes a newer event)
@rpc("any_peer", "reliable")
func _web_up(hand: int, on: bool, at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "web") or hand < 0 or hand > 2 or not at.is_finite(): return
	var k := "%d:%d" % [id, hand]
	_web_seq[k] = int(_web_seq.get(k, 0)) + 1
	var seq: int = _web_seq[k]
	if on:
		if power_of(id) != "web": return
		if not await _reach_wait(id, at, func(): return int(_web_seq.get(k, 0)) == seq and Net.names.has(id) and power_of(id) == "web"):
			return
	_web_state(id, hand, on, at)
	for other in Net.names.keys(): if other != id: _web_down.rpc_id(other, id, hand, on, at)

@rpc("any_peer", "reliable")
func _web_prop_up(hand: int, ref: String, loc: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or hand < 0 or hand > 2 or not loc.is_finite() or loc.length() > 6.0: return
	if not (webs.has(id) and webs[id].has(hand)): return               # (only for a web the server accepted)
	if ref.begins_with("car:"):
		if not _car_stick_ok(id, ref, loc, webs[id][hand]): return
	elif not Props._props.has(ref): return
	_web_prop(id, hand, ref, loc)
	for other in Net.names.keys(): if other != id: _web_prop_down.rpc_id(other, id, hand, ref, loc)

## server: is a web on flying car "car:K" at car-local `loc` real? The car exists, the point is on it (inside its
## size), where the SERVER's clock puts that point is within reach of the swinger + near the stick point it accepted
func _car_stick_ok(id: int, ref: String, loc: Vector3, at: Vector3) -> bool:
	var sl = SkyLanes.current
	if sl == null or not is_instance_valid(sl): return false
	var k := int(ref.substr(4))
	if not ref.substr(4).is_valid_int() or k < 0 or k >= sl.cars.size(): return false
	var dim: Array = SkyLanes.MODELS[sl.cars[k].model]
	if absf(loc.x) > float(dim[0]) * 0.5 + 0.6 or absf(loc.z) > float(dim[1]) * 0.5 + 0.6 or loc.y < -0.6 or loc.y > float(dim[2]) + 0.6: return false
	var now_at: Vector3 = sl.car_world(k) * loc
	return now_at.distance_to(at) <= CAR_STICK_SLACK and _in_reach(id, now_at)

@rpc("authority", "reliable")
func _web_prop_down(id: int, hand: int, ref: String, loc: Vector3) -> void:
	_web_prop(id, hand, ref, loc)

func _web_prop(id: int, hand: int, ref: String, loc: Vector3) -> void:
	_props_of["%d:%d" % [id, hand]] = [ref, loc]

@rpc("any_peer", "reliable")
func _fire_up(hand: int, to: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "web") or hand < 0 or hand > 1 or not to.is_finite(): return
	if power_of(id) != "web": return
	if not await _reach_wait(id, to, func(): return Net.names.has(id)): return
	for other in Net.names.keys(): if other != id: _fire_down.rpc_id(other, id, hand, to)

@rpc("authority", "reliable")
func _fire_down(id: int, hand: int, to: Vector3) -> void:
	_flying["%d:%d" % [id, hand]] = {"to": to, "t": 0.0}
	if OS.get_environment("GLUE_DEBUG") != "": print("[gluedbg] fire_down %d %d at %d" % [id, hand, Time.get_ticks_msec()])

## just teleported (a gate, the hub)? the pose from there may not be here yet: keep looking at the NEWEST pose for up to
## REACH_WAIT_S (bugpass-1101: the old single look after 0.3 s lost the shot + stick of a player who webbed right after a
## teleport whenever that pose took longer — mp/gluemp G2 7/9 on a busy server; the Watcher saw no strand at all). The rule
## is unchanged — only how long the server waits for proof. still_ok() = the event still stands (no newer one, still here)
const REACH_WAIT_S := 1.5
func _reach_wait(id: int, at: Vector3, still_ok: Callable) -> bool:
	var t0 := Time.get_ticks_msec()
	var r0 = Net._remotes.get(id); var n0: int = r0._buf.size() if r0 else 0; var last := t0; var worst := 0
	var b0: float = float(r0._buf.back()[0]) if r0 and not r0._buf.is_empty() else -1.0
	while not _in_reach(id, at):
		if Time.get_ticks_msec() - t0 >= REACH_WAIT_S * 1000.0:
			print("[powers] web from %d refused: %.1f m from its newest pose (range %.0f)" % [id, _reach_dist(id, at), WebSling.RANGE + WEB_REACH_SLACK])
			return false
		await get_tree().create_timer(0.05).timeout
		worst = max(worst, Time.get_ticks_msec() - last); last = Time.get_ticks_msec()
		if not still_ok.call(): return false
	if Time.get_ticks_msec() > t0:
		var r1 = Net._remotes.get(id)
		print("[powers] web from %d: waited %d ms for its pose from there (server's longest step %d ms; newest pose t %.3f → %.3f, buf %d → %d, dropped %d)" % [id, Time.get_ticks_msec() - t0, worst,
			b0, float(r1._buf.back()[0]) if r1 and not r1._buf.is_empty() else -1.0, n0, r1._buf.size() if r1 else 0, int(r1.pushes_dropped) if r1 else -1])
	return true

func _reach_dist(id: int, at: Vector3) -> float:
	var r = Net._remotes.get(id)
	if r == null: return INF
	return (r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position).distance_to(at)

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
	var k := "%d:%d" % [id, hand]
	if on:
		if not webs.has(id): webs[id] = {}
		webs[id][hand] = at
		_flying.erase(k)
	elif webs.has(id):
		webs[id].erase(hand)
		if webs[id].is_empty(): webs.erase(id)
	if not on:
		_props_of.erase(k)
		if _lines.has(k):                                        # it dissolves (falls slack + fades), not just vanishes
			var mi: MeshInstance3D = _lines[k]; _lines.erase(k)
			if is_instance_valid(mi): _fades.append({"mi": mi, "from": _last_from.get(k, at), "to": _last_to.get(k, at), "t": 0.0})

func _clear_webs(id: int) -> void:
	for h in [0, 1]: if webs.has(id) and webs[id].has(h): _web_state(id, h, false, Vector3.ZERO)
	webs.erase(id)

## the anchor of someone's web right now (it rides a prop it's stuck to)
func _anchor_now(id: int, h: int) -> Vector3:
	var pk = _props_of.get("%d:%d" % [id, h])
	if pk != null and str(pk[0]).begins_with("car:") and SkyLanes.current and is_instance_valid(SkyLanes.current):
		return SkyLanes.current.car_world(int(str(pk[0]).substr(4))) * (pk[1] as Vector3)     # rides MY pose of that car (same clock)
	if pk != null and Props._props.has(pk[0]): return Props._props[pk[0]].global_transform * (pk[1] as Vector3)
	return webs[id][h]

var _last_from := {}
var _last_to := {}
## others' webs: from their (interpolated) hand to the anchor, every frame; strands in flight; dissolving ones
func _process(delta: float) -> void:
	if _headless: return
	for id in webs:
		var r = Net._remotes.get(id)
		if r == null: continue
		for h in webs[id]:
			var k := "%d:%d" % [id, h]
			if not _lines.has(k): _lines[k] = WebLook.make_strand(self)
			var from: Vector3 = _hand_of(r, h); var to := _anchor_now(id, h)
			_last_from[k] = from; _last_to[k] = to
			WebLook.update_strand(_lines[k], from, to, 0.0, 1.0)
	for k in _flying.keys():
		var f: Dictionary = _flying[k]
		var id := int(str(k).get_slice(":", 0)); var h := int(str(k).get_slice(":", 1))
		var r = Net._remotes.get(id)
		f.t = float(f.t) + delta
		if r == null or float(f.t) > 1.2:
			_flying.erase(k)
			if _lines.has(k) and not (webs.has(id) and webs[id].has(h)): _web_state(id, h, false, f.to)
			continue
		if webs.has(id) and webs[id].has(h): _flying.erase(k); continue
		if not _lines.has(k): _lines[k] = WebLook.make_strand(self)
		var from: Vector3 = _hand_of(r, h)
		var to: Vector3 = f.to
		var tip: Vector3 = from + (to - from).normalized() * min(float(f.t) * float(WebSling.WebTuning.get_tuning().web_speed_mps), from.distance_to(to))
		_last_from[k] = from; _last_to[k] = tip
		WebLook.update_strand(_lines[k], from, tip, 0.0, 0.9)
		if float(f.t) * float(WebSling.WebTuning.get_tuning().web_speed_mps) > from.distance_to(to) + 8.0: _flying.erase(k); _web_state(id, h, false, tip)   # no stick came: it missed / let go
	for i in range(_fades.size() - 1, -1, -1):
		var fd: Dictionary = _fades[i]
		fd.t = float(fd.t) + delta
		var kk: float = float(fd.t) / 0.7
		if kk >= 1.0 or not is_instance_valid(fd.mi):
			if is_instance_valid(fd.mi): fd.mi.queue_free()
			_fades.remove_at(i); continue
		WebLook.update_strand(fd.mi, fd.from, (fd.to as Vector3) + Vector3.DOWN * 2.0 * kk * kk, (fd.from as Vector3).distance_to(fd.to) * 0.25 * kk, 0.9 * (1.0 - kk))

## where someone's strand leaves them: a hand, or (slot 2) their torso
static func _hand_of(r, h: int) -> Vector3:
	if h < 2: return r._hands[h].global_position
	return r._head.global_position + Vector3(0, -0.45, 0)

## for tests/bots: what this peer sees of someone's webs  → [[hand, anchor], …]
func webs_of(id: int) -> Array:
	var out := []
	for h in webs.get(id, {}): out.append([h, _anchor_now(id, h)])
	return out

## for tests: strands of others I'm drawing right now (in flight + stuck) and dissolving
func looks_of(id: int) -> Dictionary:
	var fl := []; var on := []
	for k in _flying: if str(k).begins_with("%d:" % id): fl.append(int(str(k).get_slice(":", 1)))
	for h in webs.get(id, {}): on.append(h)
	return {"flying": fl, "on": on, "fading": _fades.size()}
