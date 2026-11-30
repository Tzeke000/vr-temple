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
const Registry := preload("res://scripts/power_registry.gd")   ## (powersfw-1110) every power is data: data/powers/*.json
const PowerFx := preload("res://scripts/power_fx.gd")
## the powers that exist, in menu order: "" + the registry (web + flight first, then the element / utility PREVIEWS).
## Same shape as the old const LIST ({id: {name, desc}}) so the menus didn't change.
var LIST: Dictionary = Registry.as_list()
const WEB_REACH_SLACK := 12.0          ## server: an anchor may be RANGE + this from where it last saw you (latency)
const CAR_STICK_SLACK := 14.0          ## server: a web on a FLYING CAR — the reported stick point may be this far from where the
                                       ## server's own clock puts that point of the car (22 m/s × ~0.5 s of latency + jitter)

var picked := {}                       ## peer id -> MAIN power id ("" = none) — one at a time. Offline: key 0.
## (flystack-1110, Zeke 11-10: "everyone only has one power at a time except flight") FLIGHT is an ADD-ON: it stacks on
## whichever one main power is picked. Its own switch (Settings powers/flight), its own server check (allowed(id, "flight"),
## spleef bans it), its own RPCs (_flight_up / _set_flight). An old save / test with power = "flight" still means
## "flight, no main power" (legacy alias); picking a main power replaces it, exactly as it did when flight was a main pick.
const FLIGHT := "flight"
var flyers := {}                       ## peer id -> true: has the flight add-on ON (the server's word online). Offline: key 0.
var webs := {}                         ## peer id -> {hand: anchor Vector3}
var grants := {}                       ## server: lower-case name -> Array of powers a host gave them
var open := true                       ## server: anyone may pick any power
var _lines := {}                       ## "id:hand" -> MeshInstance3D (others' webs, drawn here)
var _headless := DisplayServer.get_name() == "headless"
var _cfg_loaded := false
var glue: Node                         ## web balls + glue (web_glue.gd): /root/Net/Powers/WebGlue
var strands: Node                      ## loose (10 s) + constructed strands (web_strands.gd): /root/Net/Powers/WebStrands
var fire: Node                         ## (fire-1112, VR-241) the fire power's world side (fire_casts.gd): /root/Net/Powers/FireCasts
var earth: Node                        ## (earthE1-1114) the earth power's world side (earth_casts.gd): /root/Net/Powers/EarthCasts
var status: Node                       ## (6C water W4) slows + freeze for every power (status_fx.gd): /root/Net/Powers/Status
var ice_streams: Node                  ## (6C ice W7) the blizzard + ice pillars (ice_streams.gd): /root/Net/Powers/IceStreams
var skate: Node                        ## (6C ice W8) the skating trail's sections (ice_skate.gd): /root/Net/Powers/IceSkate
var ice: Node                          ## (6C ice W5) icicles, ice balls, the co-op mega ice ball (ice_casts.gd): /root/Net/Powers/IceCasts
var ext: Node                          ## (6C water W6) putting fires out — held fireballs, burning fists, steam (extinguish.gd): /root/Net/Powers/Extinguish
var tentacles: Node                    ## (7A) water tentacle whips (water_tentacles.gd): /root/Net/Powers/WaterTentacles
var water: Node                        ## (6C water W1) the water power's world side (water_casts.gd: the server WATER LEDGER, pools, puddles): /root/Net/Powers/WaterCasts
var _flying := {}                      ## "id:hand" -> {to, t, dist} others' strands in flight (looks only)
var _fades := []                       ## others' strands dissolving: {mi, from, to, t}
var _props_of := {}                    ## "id:hand" -> [prop_id, local] others' webs on a moving PROP
var _my_cars := {}                     ## hand -> flying car index my own webs are on (a client isn't sent its own "car:K")

func _ready() -> void:
	glue = Node.new(); glue.set_script(load("res://scripts/web_glue.gd")); glue.name = "WebGlue"; add_child(glue)
	strands = Node.new(); strands.set_script(load("res://scripts/web_strands.gd")); strands.name = "WebStrands"; add_child(strands)
	fire = Node.new(); fire.set_script(load("res://scripts/fire_casts.gd")); fire.name = "FireCasts"; add_child(fire)   # (fire-1112) fireballs, jets, fists
	water = Node.new(); water.set_script(load("res://scripts/water_casts.gd")); water.name = "WaterCasts"; add_child(water)
	tentacles = Node.new(); tentacles.set_script(load("res://scripts/water_tentacles.gd")); tentacles.name = "WaterTentacles"; add_child(tentacles)   # (7A) water tentacle whips (pool water, server-booked)
	ice = Node.new(); ice.set_script(load("res://scripts/ice_casts.gd")); ice.name = "IceCasts"; add_child(ice)   # (6C ice W5) ice projectiles (server-owned)
	ice_streams = Node.new(); ice_streams.set_script(load("res://scripts/ice_streams.gd")); ice_streams.name = "IceStreams"; add_child(ice_streams)   # (6C ice W7) blizzard + pillars (server-owned; before Status: touches land before the accumulator steps)
	skate = Node.new(); skate.set_script(load("res://scripts/ice_skate.gd")); skate.name = "IceSkate"; add_child(skate)   # (6C ice W8) skating trail sections (server-validated, persistence by distance)
	ext = Node.new(); ext.set_script(load("res://scripts/extinguish.gd")); ext.name = "Extinguish"; add_child(ext)   # (6C water W6) water puts fires out (server-owned)
	status = Node.new(); status.set_script(load("res://scripts/status_fx.gd")); status.name = "Status"; add_child(status)   # (6C water W4) slows + freeze (server-owned)   # (6C water W1) pools + puddles (server ledger)
	PowerFx.warm_register()          # (fix5a-1113) the stub powers' puff/orb warmed under the cover (fx_warm.gd)
	earth = Node.new(); earth.set_script(load("res://scripts/earth_casts.gd")); earth.name = "EarthCasts"; add_child(earth)   # (earthE1-1114) rocks: Disc, Pillar, Straight

func my_key() -> int:
	return multiplayer.get_unique_id() if Net.online() else 0

## my MAIN power right now: online = what the server confirmed; offline = what I picked (it's your game)
func mine() -> String:
	if Net.online() and not Net.is_server: return str(picked.get(multiplayer.get_unique_id(), ""))
	var p := str(Settings.get_value("powers", "power"))
	return "" if p == FLIGHT else p                  # (legacy alias: power = flight = flight on, no main power)

## (flystack-1110) do I have the FLIGHT add-on on? online = what the server confirmed; offline = my switch
func flies_mine() -> bool:
	if Net.online() and not Net.is_server: return flyers.has(multiplayer.get_unique_id())
	if Net.spleef and not Net.spleef.power_ok(0, FLIGHT): return false        # (spleef bans flight in a round, offline too)
	return _flight_setting()

func flies(id: int) -> bool:
	return flyers.has(id)

func _flight_setting() -> bool:
	return bool(Settings.get_value("powers", "flight")) or str(Settings.get_value("powers", "power")) == FLIGHT

## what someone has, for menus/notices: "Web slinging + Flight", "Flight", "No power"
func label_of(id: int) -> String:
	var m := power_of(id)
	if flies(id): return (label(m) + " + " + label(FLIGHT)) if m != "" else label(FLIGHT)
	return label(m)

func power_of(id: int) -> String:
	return str(picked.get(id, ""))

## ---------- NO CASTING DURING CALIBRATION (d7a-calibcast-1115, DEPLOY 7A, Zeke 11-15) ----------
## The client's gate (power_web_vr calib_gate) stops its own casts; the SERVER keeps the same fact per player so a client
## mid-calibration (old build, modded, a cast already in flight) gets nothing through: every server cast entry (earth
## _server_cast, cast_refusal, fire/ice/water/blizzard/web starts) asks cast_lock(id) first. Ends + releases are never locked
## (the client's cancel at the start must reach the server).
var calibrating := {}                  ## peer id -> true while that player calibrates (offline: key 0 = me)
func set_calibrating(on: bool) -> void:
	_calib_set(my_key(), on)
	if Net.online() and not Net.is_server: _calib_up.rpc_id(1, on)

@rpc("any_peer", "reliable")
func _calib_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "calib"): return
	_calib_set(id, on)

func _calib_set(id: int, on: bool) -> void:
	if on: calibrating[id] = true
	else: calibrating.erase(id)

## "" = may cast; else why not (tests + refusal logs read it)
func cast_lock(id: int) -> String:
	return "calibrating" if calibrating.has(id) else ""

## (fire-1112, spec "Immunity") FIRE IMMUNITY exists only while fire is equipped: it would stop BURNING / fire damage —
## never knockback (blasts push everyone). Players don't burn yet (fire.gd MVP) and there's no damage system, so nothing
## reads this today; it's the one place a future burn/damage check asks. id = peer (offline: 0 = me).
## TODO(burning — Zeke 11-12 answer 3, NOT BUILT: players can't burn yet): when a player-burn status exists, EQUIPPING fire
## EXTINGUISHES a burn already on that player (clear it in the same server step that sets picked[id] = "fire"), and taking
## fire OFF again does NOT bring the burn back (nothing is remembered/restored — the burn is simply gone). While fire stays
## equipped, fire_immune() keeps new burns from starting. Never touch knockback here.
func fire_immune(id: int) -> bool:
	return (mine() if id == my_key() else power_of(id)) == "fire"

func label(p: String) -> String:
	return str(LIST.get(p, {}).get("name", p))

## the local player chooses a MAIN power (the menu, or a test) — it REPLACES the main power; flight is untouched (an
## add-on). pick("flight") = turn the flight add-on ON (old callers). Online the server decides; the answer comes back as _set.
func pick(p: String) -> void:
	if not LIST.has(p): return
	if Registry.is_addon(p): set_flight(true); return
	Settings.set_value("powers", "power", p)                  # (an old "power = flight" save is REPLACED, exactly as before)
	if Net.online() and not Net.is_server: _pick_up.rpc_id(1, p)
	elif Net.spleef and not Net.spleef.power_ok(0, p): Net.notice.emit("No powers in this spleef round.")   # (spleef-1105)
	else: _apply(my_key(), p)

## (flystack-1110) the local player switches the FLIGHT add-on on/off — beside whatever main power they have
func set_flight(on: bool) -> void:
	if str(Settings.get_value("powers", "power")) == FLIGHT:   # turning the legacy alias into the real switch
		Settings.set_value("powers", "power", "")
	Settings.set_value("powers", "flight", on)
	if Net.online() and not Net.is_server: _flight_up.rpc_id(1, on)
	elif on and Net.spleef and not Net.spleef.power_ok(0, FLIGHT): Net.notice.emit("No flight in this spleef round.")
	else: _apply_flight(my_key(), on)

## after joining (welcome), re-ask for the power I had picked + the flight add-on
func on_joined() -> void:
	var p := mine()
	if p != "" and LIST.has(p): _pick_up.rpc_id(1, p)
	if _flight_setting(): _flight_up.rpc_id(1, true)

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

## the flight add-on on/off for someone (it never touches their main power)
func _apply_flight(id: int, on: bool) -> void:
	var was := flies(id)
	if on: flyers[id] = true
	else: flyers.erase(id)
	if was == on: return
	changed.emit(id)
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice") and (id == my_key() or (Net.online() and id == multiplayer.get_unique_id())):
		me.show_notice(("Flight on" + (" (with " + label(power_of(id)) + ")" if power_of(id) != "" else "")) if on else "Flight off")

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

## (powersfw-1110) may I pick p, as far as THIS client knows ([powers] open + grants the server sent)? Menus use it to
## offer only what I may have; the server still decides (allowed() + _pick_up).
func may_pick(p: String) -> bool:
	if p == "" or not Net.online() or Net.is_server: return LIST.has(p) or p == ""
	if open or Net.is_admin: return LIST.has(p)
	return p in grants.get(str(Net.names.get(multiplayer.get_unique_id(), "")).to_lower(), [])

func allowed(id: int, p: String) -> bool:
	if p == "": return true
	if not LIST.has(p): return false
	if not Net.is_server: return true                     # offline: it's your game  (flight is checked here too — on its own)
	_load_cfg()
	if open or Net.admins.has(id): return true
	return p in grants.get(str(Net.names.get(id, "")).to_lower(), [])

@rpc("any_peer", "reliable")
func _pick_up(p: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action") or p.length() > 24: return
	if Registry.is_addon(p):                                  # (flystack-1110) flight is never a MAIN power: an old client's
		_flight_set_server(id, true); return                  # pick("flight") = the flight add-on on, main power kept
	if not allowed(id, p):
		Net._notify(id, "You don't have %s — ask a host to give it to you." % label(p)); _set_power.rpc_id(id, id, ""); return
	if Net.spleef and not Net.spleef.power_ok(id, p):        # (spleef-1105) powers are OFF in a spleef round unless its mode names one
		Net._notify(id, "No powers in this spleef round."); _set_power.rpc_id(id, id, power_of(id)); return
	_apply(id, p)
	_set_power.rpc(id, p)

@rpc("authority", "reliable")
func _set_power(id: int, p: String) -> void:
	_apply(id, p)

## (flystack-1110) a client asks for the flight add-on on/off. Its OWN check: [powers] open / host grants for "flight",
## and spleef (no flight in a round). Refused ⇒ that client is told it's off. Never touches the main power.
@rpc("any_peer", "reliable")
func _flight_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action"): return
	_flight_set_server(id, on)

func _flight_set_server(id: int, on: bool) -> void:
	if on and not allowed(id, FLIGHT):
		Net._notify(id, "You don't have %s — ask a host to give it to you." % label(FLIGHT)); _set_flight.rpc_id(id, id, false); return
	if on and Net.spleef and not Net.spleef.power_ok(id, FLIGHT):
		Net._notify(id, "No flight in this spleef round."); _set_flight.rpc_id(id, id, false); return
	_apply_flight(id, on)
	_set_flight.rpc(id, on)

@rpc("authority", "reliable")
func _set_flight(id: int, on: bool) -> void:
	_apply_flight(id, on)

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
	if not on and p == FLIGHT and flies(target_id) and not allowed(target_id, FLIGHT): _apply_flight(target_id, false); _set_flight.rpc(target_id, false)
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
		for pid in flyers.keys():                           # … and so does flight (its own check)
			if not allowed(pid, FLIGHT): _apply_flight(pid, false); _set_flight.rpc(pid, false)
	_policy.rpc(open, grants)

@rpc("authority", "reliable")
func _policy(o: bool, g: Dictionary) -> void:
	open = o; grants = g; changed.emit(-1)

## a late joiner learns who has what + every web that's on right now
func send_all_to(id: int) -> void:
	_load_cfg()
	_policy.rpc_id(id, open, grants)
	for pid in picked: _set_power.rpc_id(id, pid, picked[pid])
	for pid in flyers: _set_flight.rpc_id(id, pid, true)
	for pid in webs:
		for h in webs[pid]:
			_web_down.rpc_id(id, pid, int(h), true, webs[pid][h])
			var pk := "%d:%d" % [pid, h]
			if _props_of.has(pk): _web_prop_down.rpc_id(id, pid, int(h), _props_of[pk][0], _props_of[pk][1])
	glue.send_all_to(id)
	strands.send_all_to(id)
	if earth: earth.send_all_to(id)          # (earthE1-1114) live rocks for a late joiner
	if status: status.send_all_to(id)        # (6C water W4) every live slow / freeze
	if ice_streams: ice_streams.send_all_to(id)   # (6C ice W7) live pillars for a late joiner
	if skate: skate.send_all_to(id)          # (6C ice W8) every live trail section (+ which are melting)
	if water: water.send_all_to(id)          # (6C water W1) every pool + ledger puddle
	if tentacles: tentacles.send_all_to(id)  # (7A) every live water tentacle

func peer_gone(id: int) -> void:
	calibrating.erase(id)                  # (d7a-calibcast-1115)
	if status: status.peer_gone(id)
	if ext: ext.peer_gone(id)                # (6C water W6) their held fireballs go
	if ice: ice.peer_gone(id)                # (6C ice W5) their hands leave any co-op ice cast
	if ice_streams: ice_streams.peer_gone(id)   # (6C ice W7) their streams stop
	if skate: skate.peer_gone(id)            # (6C ice W8) their trail STAYS (persistence is by distance)
	if tentacles: tentacles.peer_gone(id)    # (7A) their tentacles' water back into the pool FIRST (it spills with it)
	if water: water.peer_gone(id)            # (6C water W1) their pool spills as a puddle (before picked is forgotten)
	picked.erase(id); flyers.erase(id); _clear_webs(id)
	for h in [0, 1]: _cast_last.erase("%d:%d" % [id, h])
	for h in WEB_SLOTS:                                          # (bp-net-1116) the server's per-slot web state went on forever
		var wk := "%d:%d" % [id, h]
		_web_seq.erase(wk); _web_wait.erase(wk); _web_prop_pend.erase(wk)
	if strands: strands.peer_gone(id)
	if fire: fire.peer_gone(id)
	if earth: earth.peer_gone(id)

# ---------------------------------------------------------------- casts (powersfw-1110, list: VR-241)
## The SHARED cast path for registry powers with casts (power_cast.gd does the charge; this does the authority). The
## caster's client draws its own placeholder at once (prediction) and asks the server; the server checks it the way it
## checks a web — the sender is here, HAS that power, the hand is a hand, the numbers are finite, the tier is one the power
## has, the palm is within reach of where it last saw them, and it's not too fast for that power's charge — then relays it
## so every other peer draws it. Nothing here does damage or pushes anything (stubs: a coloured puff).
const CAST_REACH := 2.0                ## server: the palm may be this far from that person's newest HEAD pose …
const CAST_REACH_SLACK := 4.0          ## … plus this (latency: they kept moving after they let go)
const CAST_MIN_FRAC := 0.8             ## server: two casts from one hand at least this × the tier's charge time apart (jitter)
var _cast_last := {}                   ## server: "id:hand" -> msec of the last cast it ACCEPTED
var cast_log: Array = []               ## tests: what this peer accepted / refused / drew → {ev, id, hand, p, tier, why}
const CAST_LOG_MAX := 64

func _clog(e: Dictionary) -> void:
	cast_log.append(e)
	if cast_log.size() > CAST_LOG_MAX: cast_log.pop_front()

## the local player released a READY charge (power_cast.gd said "cast"). at = palm, dir = where the palm faces.
func cast(hand: int, at: Vector3, dir: Vector3, tier := 1) -> void:
	var p := mine()
	if not Registry.casts(p): return
	_cast_fx(p, at, tier)
	_clog({"ev": "sent", "id": my_key(), "hand": hand, "p": p, "tier": tier})
	if Net.online() and not Net.is_server: _cast_up.rpc_id(1, hand, p, at, dir, tier)

## server: is this cast real? "" = yes, else why not (tests read the reason)
func cast_refusal(id: int, hand: int, p: String, at: Vector3, dir: Vector3, tier: int) -> String:
	if not Net.names.has(id): return "unknown sender"
	if cast_lock(id) != "": return cast_lock(id)               # (d7a-calibcast-1115)
	if hand < 0 or hand > 1: return "bad hand"
	if not at.is_finite() or not dir.is_finite() or dir.length() > 1.5: return "bad numbers"
	if power_of(id) != p or not Registry.casts(p): return "doesn't have " + p
	if Registry.tier_of(p, tier) != tier: return "no tier %d for %s" % [tier, p]
	var r = Net._remotes.get(id)
	if r == null: return "no pose yet"
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	if hp.distance_to(at) > CAST_REACH + CAST_REACH_SLACK: return "out of reach (%.1f m)" % hp.distance_to(at)
	var k := "%d:%d" % [id, hand]
	var gap := Time.get_ticks_msec() - int(_cast_last.get(k, -1000000))
	if gap < Registry.charge_s(p, tier) * CAST_MIN_FRAC * 1000.0: return "too fast (%d ms)" % gap
	return ""

@rpc("any_peer", "reliable")
func _cast_up(hand: int, p: String, at: Vector3, dir: Vector3, tier: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast") or p.length() > 24: return
	var why := cast_refusal(id, hand, p, at, dir, tier)
	if why != "":
		_clog({"ev": "refused", "id": id, "hand": hand, "p": p, "tier": tier, "why": why})
		print("[powers] cast from %d refused: %s" % [id, why]); return
	_cast_last["%d:%d" % [id, hand]] = Time.get_ticks_msec()
	_clog({"ev": "accepted", "id": id, "hand": hand, "p": p, "tier": tier})
	_cast_fx(p, at, tier)
	for other in Net.names.keys(): if other != id: _cast_down.rpc_id(other, id, hand, p, at, dir, tier)

@rpc("authority", "reliable")
func _cast_down(id: int, hand: int, p: String, at: Vector3, _dir: Vector3, tier: int) -> void:
	if not Registry.casts(p): return
	_clog({"ev": "drawn", "id": id, "hand": hand, "p": p, "tier": tier})
	_cast_fx(p, at, tier)

func _cast_fx(p: String, at: Vector3, tier: int) -> void:
	var c: Array = Registry.def(p).get("color", [1, 1, 1])
	var root: Node = Net.world if Net.world and Net.world.is_inside_tree() else self
	PowerFx.puff(root, at, Color(float(c[0]), float(c[1]), float(c[2])), tier)

# ---------------------------------------------------------------- webs
## the local swinger: a web stuck (on) / let go (off). body = what it stuck to (a loose PROP: others draw to the prop)
func web_event(hand: int, on: bool, at: Vector3, body = null) -> void:
	var ref := ""; var loc := Vector3.ZERO
	if on and body is RigidBody3D and "prop_id" in body and is_instance_valid(body):
		ref = str(body.prop_id); loc = body.global_transform.affine_inverse() * at
	elif on and body is Node3D and is_instance_valid(body) and (body as Node).has_meta("flycar"):
		ref = "car:%d" % int(body.get_meta("flycar")); loc = WebSling.body_xf(body).affine_inverse() * at
	if ref.begins_with("car:"): _my_cars[hand] = int(ref.substr(4))
	else: _my_cars.erase(hand)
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
	_web_prop_pend.erase(k)                                     # (a newer event: a stashed prop link belongs to an older one)
	if on:
		if power_of(id) != "web" or cast_lock(id) != "": return      # (d7a-calibcast-1115) no new web while calibrating
		_web_wait[k] = seq
		var ok: bool = await _reach_wait(id, at, func(): return int(_web_seq.get(k, 0)) == seq and Net.names.has(id) and power_of(id) == "web")
		if int(_web_wait.get(k, -1)) == seq: _web_wait.erase(k)
		if not ok:
			if int(_web_seq.get(k, 0)) == seq: _web_prop_pend.erase(k)
			return
	_web_state(id, hand, on, at)
	for other in Net.names.keys(): if other != id: _web_down.rpc_id(other, id, hand, on, at)
	var pp = _web_prop_pend.get(k)
	if on and pp != null:
		_web_prop_pend.erase(k)
		_web_prop_accept(id, hand, pp[0], pp[1])

## (bp-net-1116) the client sends _web_up then _web_prop_up back to back; when _web_up has to WAIT for the swinger's pose
## (_reach_wait, ~RTT under load) the prop link arrived while the web wasn't accepted yet and was DROPPED: every other peer
## drew that web pinned where it stuck, not riding the prop/car, and cars_webbed() missed the car (its hover-correct ran
## under the rider again, the CB14 runaway). Now the link waits with the web it belongs to (one per slot).
var _web_wait := {}                    ## server: "id:hand" -> the seq of a web-on still in _reach_wait
var _web_prop_pend := {}               ## server: "id:hand" -> [ref, loc] that arrived during that wait

@rpc("any_peer", "reliable")
func _web_prop_up(hand: int, ref: String, loc: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or hand < 0 or hand > 2 or not loc.is_finite() or loc.length() > 6.0 or ref.length() > 64: return
	if _web_wait.has("%d:%d" % [id, hand]):
		_web_prop_pend["%d:%d" % [id, hand]] = [ref, loc]; return
	_web_prop_accept(id, hand, ref, loc)

func _web_prop_accept(id: int, hand: int, ref: String, loc: Vector3) -> void:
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
	# (bp-net-1116) EVERY web slot, the torso tie-off (WebSling.TORSO = 2) too: [0, 1] left a torso strand's line drawn frozen
	# on every peer + its car/prop link (_props_of ⇒ cars_webbed) alive after its owner left or switched power
	for h in WEB_SLOTS: if webs.has(id) and webs[id].has(h): _web_state(id, h, false, Vector3.ZERO)
	webs.erase(id)
	for h in WEB_SLOTS: _props_of.erase("%d:%d" % [id, h]); _flying.erase("%d:%d" % [id, h])
const WEB_SLOTS := [0, 1, WebSling.TORSO]     ## every web slot a peer may have (left, right, torso) — _web_up accepts 0..2

## (vehfix-1105) the flying cars someone hangs on by a web: peer id (others, as the server / every peer has them) or
## "me" (my own webs) → car indices. city_skylanes' hover-correct never runs from them: a car "clearing the head" of
## the rider hanging under it on its own strand only drags them up after it — a runaway (CB14: the hold climbed 3–5 m)
func cars_webbed(who) -> Array:
	var out := []
	if str(who) == "me":
		for h in _my_cars: if not out.has(_my_cars[h]): out.append(_my_cars[h])
		return out
	for h in [0, 1, 2]:
		var pk = _props_of.get("%s:%d" % [str(who), h])
		if pk != null and str(pk[0]).begins_with("car:"):
			var k := int(str(pk[0]).substr(4))
			if not out.has(k): out.append(k)
	return out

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
