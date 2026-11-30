extends Node
## FIREARMS — the network + the SERVER's bullets (guns6b-1114, 6B step 1; /root/Net/Firearms). The gun itself is firearm.gd
## (a prop); this node is the one place shots, slide racks and magazines are checked and decided.
##
## SERVER-AUTHORITATIVE (BONELAB's bullets are local; ours must be fair between players — research/bonelab_bas_deep §3 "For LUMEN"
## item 3: "the server owns the rays, clients play tracers"):
##   · the holder's copy PREDICTS at once (sound, flash, recoil, slide, tracer) and asks: _shot_up(gun, origin, dir)
##   · the SERVER runs its OWN copy of that gun's mechanism (firearm_mech.gd) — fed only by what the holder told it (racks,
##     slide releases, magazines it saw seated) — so a shot with no round in ITS chamber, too soon for the cycle rate, from a
##     gun the sender doesn't hold, or from a muzzle far from where the server sees the gun is REFUSED
##   · it then flies the bullet itself: a stepped ray per physics tick with gravity (§3.4), damage × v / v0, through
##     thin things (penetration), momentum to whatever it hits; a hit on a player / the dummy goes to damage.gd apply_server
##     ("bullet"), so health stays the one server-owned number
##   · everyone else hears/sees the shot (_shot_down): sound, flash, their copy's slide, a visual tracer of the same flight.
## OFFLINE: I am the server — the same code, no RPC.
## (shotgun6b-1114) A SHOTGUN shot = `pellets` bullets in the cartridge's cone, each its own server-flown ray (→ damage.gd "bullet"
## per pellet). The cone comes from a SEED = shot_seed(gun, the gun's shot count), so the holder's predicted tracers, the server's
## pellets and everyone else's tracers (_shot_down carries the server's seed) are the same pattern. Shells: "load" (one into the
## tube) is an act like "rack" — the server's copy of the gun fills its tube (capacity-capped, ≤ 4 loads a second).
const NpcS := preload("res://scripts/npc.gd")   # (npc9d-1126) gunshots are heard by NPCs
const FirearmMech := preload("res://scripts/firearm_mech.gd")
const GunFx := preload("res://scripts/gun_fx.gd")       ## (g7a-1115) pooled muzzle / impact effects
const Materials := preload("res://scripts/materials.gd")   ## (tri6b-1115) bullet_r lives in the material registry
const MAX_LIFE_S := 2.0              ## a bullet older than this is gone (720 m at 360 m/s)
const MUZZLE_SLACK_M := 1.2          ## server: the claimed muzzle vs where the server sees the gun (network lag + a swing)
const RAY_MASK := Layers.WORLD | Layers.PROPS | Layers.REMOTE_HAND | Layers.HELD | Layers.RIGID_HELD
## [§3.4] penetration resistance r by material family (0 = nothing, 1 = stops it; default 1) = the material registry's
## "bullet_r" (data/material_behaviour.json, Materials.bullet_r) — tri6b-1115: was a private PEN table here (materials M8)
var guns := {}                       ## prop id -> firearm node (every peer)
var bullets: Array = []              ## SERVER (offline: me): live bullets {pos, vel, v0, cart, by, src, t, ex}
var tracers: Array = []              ## every peer: visual-only flights {pos, vel, t, mi}
var log_: Array = []                 ## (tests) the server's shot decisions + bullet hits: {ev, gun, by, …}
var refused: Array = []              ## (tests) server: why shots/acts were refused
var _t := 0.0
var _load_t := {}                    ## server: gun id -> when its last shell went in

const CYCLE_SLACK_S := 0.06          ## (rifle6b) network jitter allowance on the cycle rate (the long-run rate stays capped: firearm_mech)
func register(g) -> void:
	guns[g.prop_id] = g
	if _join_late.has(g.prop_id): join_apply(g, _join_late[g.prop_id]); _join_late.erase(g.prop_id)   # (guns8e3) its join row came first
func unregister(id: String) -> void: guns.erase(id)

func _log(e: Dictionary) -> void:
	e["t"] = snappedf(_t, 0.001); log_.append(e)
	if log_.size() > 60: log_.pop_front()

## (gfammo-1123, DK-GF-1) THE SERVER'S AMMO TRACE: one line per rack / release / eject / mag seat / unseat / refused shot, with the
## server copy's mechanism + what its magwell holds — so a live "my mag came out short / the rack didn't chamber" is answerable from
## the server log (Zeke 11-23 22:10–22:34 had no such line). Server (online) only, or IRIS_GUN_TRACE=1 offline. Acts are rate-limited.
static var trace_on := OS.get_environment("IRIS_GUN_TRACE") == "1"
func trace(g, ev: String, extra := "") -> void:
	if not ((Net.online() and Net.is_server) or trace_on): return
	if g == null or not is_instance_valid(g) or g.mech == null: return
	var m = g.mech; var mw = g.get("magwell")
	var st = mw.seated if mw != null and is_instance_valid(mw) else null
	var sid := str(st.prop_id) if st != null and is_instance_valid(st) else "-"
	var sr := int(st.get("rounds")) if st != null and is_instance_valid(st) and st.get("rounds") != null else -1
	print("[gunammo] t=%.3f %s gun=%s holder=%d mag_in=%s r=%d ch=%d lk=%s seated=%s(%d) %s" % [_t, ev, g.prop_id, int(g.owner_peer), m.mag_in, m.mag_rounds, m.chamber, m.locked, sid, sr, extra])

static func _a3(v: Vector3) -> Array: return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]

func _refuse(why: String) -> bool:
	refused.append(why); if refused.size() > 20: refused.pop_front()
	print("[firearms] refused: " + why)               # (deskguns8f-1123) every "no" visible in the server log, as ammo.gd (mp/deskgunmp counts them)
	return false

## ═══ BUNCHED SHOTS FROM A REMOTE HOLDER (fix9b, list Deploy 9A — mp/deskgunmp K1: "mechanism said no (cycle rate)" on the laser rifle) ═══
## The server judges a remote gun's cycle rate on its OWN arrival clock. Two legit shots the holder fired one interval apart on ITS clock
## (a 480 rpm full-auto held a frame longer: 125 ms) that land in ONE server frame (a hitch on either side, two packets in one poll) were
## refused — the 60 ms jitter slack is shorter than the interval — and the holder was resynced (a lost round, a "dead" trigger).
## The slack is now ONE full interval. Safe for the rate: firearm_mech books an accepted shot at max(t, due) when slack > 0, so its
## schedule moves one interval per shot and a shot is only taken while the schedule is not ahead of the server's clock ⇒ a burst of ≤ 2
## after an idle interval, and over any window ≤ window ÷ interval + 1 shots (the rpm cap holds; a forged stream can't outshoot the gun).
## Guard: harness unit/shot_burst_unit.gd B1 (a bunched pair accepted) · B2 (10 in one frame ⇒ 2) · B3 (a 2× rpm stream ⇒ ≤ the rpm cap).
static func remote_slack(mech) -> float: return maxf(CYCLE_SLACK_S, float(mech.interval()))

func _authority() -> bool: return not Net.online() or Net.is_server

# ---------- from the holder's gun ----------
## my gun fired (predicted). origin/dir = its muzzle + bore at the shot
func shot(g, origin: Vector3, dir: Vector3) -> void:
	if _authority():
		var by := 0 if Props.npc_held.has(g.prop_id) else _me()          # (npc9d2) by 0 = an NPC's hand (its key is the bullet's src)
		_log({"ev": "shot", "gun": g.prop_id, "by": by, "ok": "server", "o": _a3(origin), "d": _a3(dir.normalized())})
		var sd := shot_seed(g.prop_id, int(g.mech.shots))
		_spawn(g, origin, dir, by, sd)
		if Net.online(): _shot_down.rpc(g.prop_id, origin, dir, by, sd)
		if by == 0: NpcS.noise(get_tree(), "gunshot", origin)
	else:
		_shot_up.rpc_id(1, g.prop_id, origin, dir)

## my gun's slide / magazine changed: "rack" (a full stroke back + home), "release" (slide release), "eject" (magazine out)
func act(g, what: String) -> void:
	if _authority():
		if what == "eject" and Net.online(): _mag_out_down.rpc(g.prop_id)
		return
	_act_up.rpc_id(1, g.prop_id, what)

## the pellet pattern's seed for shot number `n` of gun `id` (same on every peer)
static func shot_seed(id: String, n: int) -> int: return absi(hash(id) ^ (n * 7919 + 17))

func _me() -> int: return Net.self_id() if Net.online() else 1

@rpc("any_peer", "reliable")
func _shot_up(id: String, origin: Vector3, dir: Vector3) -> void:
	if not Net.is_server: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by) or not Net._rate_ok(by, "gun"): return
	if id.length() > 48 or not origin.is_finite() or not dir.is_finite() or dir.length() < 0.5: return
	server_shot(by, id, origin, dir.normalized())

## SERVER: a holder says their gun fired → decide (true = it flew)
func server_shot(by: int, id: String, origin: Vector3, dir: Vector3) -> bool:
	var g = guns.get(id)
	if g == null or not is_instance_valid(g): return _refuse("no such gun")
	if Net.online() and g.owner_peer != by: return _refuse("not holding it")
	if origin.distance_to(g.muzzle_world()) > MUZZLE_SLACK_M: return _refuse("muzzle too far from the gun")
	var r: String = g.mech.trigger(1.0, _t, remote_slack(g.mech) if by != _me() else 0.0)   # (rifle6b, fix9b) a remote holder's shots may arrive bunched
	g.mech.trigger(0.0, _t)
	if r != "fire":
		_log({"ev": "shot", "gun": id, "by": by, "ok": "refused", "why": r if r != "" else "cycle/out of battery"})
		trace(g, "shot_refused", "why=" + (r if r != "" else "cycle/battery"))
		_gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word())   # the holder resyncs
		return _refuse("mechanism said " + (r if r != "" else "no (cycle rate / out of battery)"))
	g.server_fired()
	trace(g, "shot")
	_log({"ev": "shot", "gun": id, "by": by, "ok": "server", "rounds": g.mech.rounds_total(), "o": _a3(origin), "d": _a3(dir)})
	var sd := shot_seed(id, int(g.mech.shots))
	_spawn(g, origin, dir, by, sd)
	_shot_down.rpc(id, origin, dir, by, sd)
	NpcS.noise(get_tree(), "gunshot", origin)          # (npc9d-1126) every NPC within earshot hears it (npc.gd HEAR)
	return true

## ---------- (b9rails2-1124, DK-9-2) THE UNDER-BARREL 40 mm (firearm.gd ubgl_fire): the holder fired the launcher on gun g ----------
var ubgl_fired := 0                  ## (tests) server: launches spawned
func ubgl_shot(g, origin: Vector3, dir: Vector3) -> void:
	if _authority():
		_ubgl_spawn(g, origin, dir, _me())
	else:
		tracer(origin, dir.normalized() * float(g.ubgl_cart().get("v0", 76.0)), g.ubgl_cart())   # the holder sees it leave now
		act(g, "ubgl_fire")
func _ubgl_spawn(g, origin: Vector3, dir: Vector3, by: int) -> void:
	var cart: Dictionary = g.ubgl_cart()
	ubgl_fired += 1
	_log({"ev": "ubgl_shot", "gun": g.prop_id, "by": by, "o": _a3(origin), "d": _a3(dir.normalized())})
	_spawn(g, origin, dir.normalized(), by, shot_seed(str(g.prop_id) + "_ubgl", ubgl_fired), cart)
	if Net.online(): _ubgl_down.rpc(str(g.prop_id), origin, dir.normalized(), by)
## every peer but the shooter: the launch (sound at the launcher + the round's flight)
@rpc("authority", "reliable")
func _ubgl_down(id: String, origin: Vector3, dir: Vector3, by: int) -> void:
	if by == _me(): return
	var g = guns.get(id)
	if g == null or not is_instance_valid(g): return
	var u = g.ubgl_mounted()
	if u != null: u.rounds = 0; u.play_sfx("shot")
	tracer(origin, dir * float(g.ubgl_cart().get("v0", 76.0)), g.ubgl_cart())

@rpc("any_peer", "reliable")
func _act_up(id: String, what: String) -> void:
	if not Net.is_server: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by) or not Net._rate_ok(by, "gun") or id.length() > 48 or not what in ["rack", "release", "eject", "load", "selector", "cyl_open", "cyl_close", "cyl_eject", "speedload", "ubgl_load", "ubgl_fire"]: return
	var g = guns.get(id)
	if g == null or not is_instance_valid(g) or g.owner_peer != by: _refuse("act: not holding it"); return
	match what:
		"rack": g.mech.set_slide(1.0); g.mech.set_slide(0.0)
		"release": g.mech.release_slide()
		"selector": g.mech.toggle_selector()           # (rifle6b) the fire selector: the server's copy obeys the same mode
		"cyl_open": g.mech.open_cylinder(true)         # (x7a) the revolver's crane: the server's cylinder opens too (so "load" fills it)
		"cyl_close": g.mech.open_cylinder(false)
		"cyl_eject": g.mech.eject_cylinder()
		"eject": g.server_eject(); _mag_out_down.rpc(id)
		"speedload":                                  # (guns8e2) a speed loader at the open cylinder: every empty chamber, paid by its token
			if _t - float(_load_t.get(id, -1e9)) < 0.2: _refuse("speedload: too fast"); return
			var tok: Dictionary = Net.ammo.take_speed_token(by) if Net.ammo != null and Net.ammo.has_method("take_speed_token") else {}
			if tok.is_empty(): _refuse("speedload: no speed loader reached the port"); _gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word()); return
			_load_t[id] = _t
			var sn := 0
			while sn < int(tok.n) and g.mech.load_shell(): sn += 1
			if int(tok.n) - sn > 0: Net.ammo.speed_refund_to(by, str(tok.get("pool", "")), int(tok.n) - sn)
		"ubgl_load":                                  # (b9rails2) a 40 mm into the under-barrel launcher's breech — paid by a token like every round
			var u = g.ubgl_mounted()
			if u == null or int(u.rounds) >= 1: _refuse("ubgl_load: no empty launcher on that gun"); return
			if Net.ammo == null or not Net.ammo.take_shell_token(by): _refuse("ubgl_load: no round reached the breech"); return
			u.rounds = 1
		"ubgl_fire":                                  # (b9rails2) the server's copy must be loaded; the round flies from ITS pose of the gun
			var u = g.ubgl_mounted()
			if u == null or int(u.rounds) < 1: _refuse("ubgl_fire: launcher empty / none"); return
			if _t - float(_load_t.get(id + "_ubgl", -1e9)) < 60.0 / float(g.UBGL_RPM): _refuse("ubgl_fire: too fast"); return
			_load_t[id + "_ubgl"] = _t
			u.rounds = 0
			var sp: Array = g.ubgl_shot_pose(u)
			_ubgl_spawn(g, sp[0], sp[1], by)
		"load":                                       # (pump) one shell into the tube — capped by the tube + a thumb's pace
			if _t - float(_load_t.get(id, -1e9)) < 0.2: _refuse("load: too fast"); return
			if Net.ammo == null or not Net.ammo.take_shell_token(by): _refuse("load: no shell reached the port"); _gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word()); return   # (fix7c N11: every _gun_down carries the cylinder)   # (d7c-ammo-1115) a load is paid for by a real shell; (d7b-rest-1115) FAIL-CLOSED: no ammo module ⇒ no load (was skipped)
			_load_t[id] = _t
			if not g.mech.load_shell(): _refuse("load: tube full / no tube"); return
	_log({"ev": what, "gun": id, "by": by, "rounds": g.mech.rounds_total(), "chamber": g.mech.chamber, "mode": g.mech.mode_now()})
	trace(g, "act:" + what, "by=%d" % by)
	_gun_down.rpc(id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word())

## ---------- (gfammo-1123, DK-GF-1) THE HOLDER'S HAND SEAT ----------
## The holder's hand inserted (on = true) or pulled out (false) magazine `p` of gun `g` — its copy simulated it. The server seats /
## unseats its own copy by THIS word (not by a 1.2 cm geometric match on lagged copies, which flip-flopped every tick — magwell.gd).
## Reliable on the same channel as _act_up ⇒ it is applied before the rack that follows it.
const SEAT_REACH_M := 0.8            ## server: the mag's copy must be this near the gun's well (lagged copies; a mag across the map is refused)
var seats_by_word := 0               ## (tests) server: seats applied from a holder's word
func mag_seat(g, p, on: bool) -> void:
	if _authority(): return
	_mag_seat_up.rpc_id(1, str(g.prop_id), str(p.prop_id), on)

@rpc("any_peer", "reliable")
func _mag_seat_up(id: String, mag_id: String, on: bool) -> void:
	if not Net.is_server: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by) or not Net._rate_ok(by, "gun") or id.length() > 48 or mag_id.length() > 48: return
	var g = guns.get(id); var p = Props._props.get(mag_id)
	if g == null or not is_instance_valid(g) or g.owner_peer != by: _refuse("seat: not holding the gun"); return
	if p == null or not is_instance_valid(p) or g.magwell == null or str(p.get_meta("plug_tag", "")) != str(g.magwell.tag): _refuse("seat: no such mag / wrong platform"); return
	if on:
		if p.owner_peer != by and p.owner_peer != 1: _refuse("seat: someone else has that mag"); _gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word()); return
		if (p as Node3D).global_position.distance_to((g.magwell as Node3D).global_position) > SEAT_REACH_M: _refuse("seat: mag too far from the well"); _gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word()); return
		for o in guns.values():                                   # seated in another gun on my side: out of that one first
			if o != g and is_instance_valid(o) and o.magwell != null and o.magwell.seated == p: o.magwell.release(p)
		if not g.magwell.remote_seat(p): _refuse("seat: well occupied"); _gun_down.rpc_id(by, id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word()); return
		seats_by_word += 1
	elif g.magwell.seated == p:
		g.magwell.release(p)
	trace(g, "seat_word:" + ("in" if on else "out"), "mag=%s by=%d" % [mag_id, by])
	_gun_down.rpc(id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word())

## ---------- (guns8e3-1121) LATE JOINERS: every gun as it is ----------
## A late joiner built every gun FRESH: every energy gun with a full cell seated, every mag gun at its rack count, nothing chambered —
## a gun someone had ejected the cell from / fired half dry looked full to them (no RPC carried the state until the next change).
## SERVER: one row per gun (rounds, chamber, lock, mag in, cylinder, seated cell kind + spare charges) + every seated mag's rounds.
## PROTOCOL: a new RPC (8E ships as its own deploy anyway: server + every client).
var _join_late := {}                 ## joiner: gun id -> its join row, for a gun built after the row arrived (threaded armory loads)
var join_rows_applied := 0           ## (tests)
func send_all_to(peer: int) -> void:
	if not (Net.online() and Net.is_server): return
	for id in guns:
		var g = guns[id]
		if not is_instance_valid(g) or g.mech == null: continue
		_gun_join_down.rpc_id(peer, join_row(g))
		if g.get("mag") != null and is_instance_valid(g.mag) and g.mag.get("rounds") != null: _mag_rounds_down.rpc_id(peer, str(g.mag.prop_id), int(g.mag.rounds))
static func join_row(g) -> Dictionary:
	var m = g.mech
	return {"id": str(g.prop_id), "r": int(m.mag_rounds), "ch": int(m.chamber), "lk": bool(m.locked), "mi": bool(m.mag_in), "cyl": int(m.cyl_word()),
		"cell": str(g.get("cell_kind")) if m.is_energy() else "-", "sp": int(g.get("cell_spare")) if m.is_energy() else 0}
## everyone (the joiner): apply a row SILENTLY (no latch click / cell_out for state that changed before I came)
func join_apply(g, row: Dictionary) -> void:
	if g == null or not is_instance_valid(g) or g.mech == null: return
	if Net.online() and g.owner_peer == Props.my_id(): return        # never overwrite a gun I already hold
	g.server_state(int(row.get("r", 0)), int(row.get("ch", 0)), bool(row.get("lk", false)), bool(row.get("mi", false)), int(row.get("cyl", -1)))
	var ck := str(row.get("cell", "-"))
	if g.mech.is_energy() and cell_kind_ok(ck): g.cell_apply(ck, clampi(int(row.get("r", 0)), 0, 999), clampi(int(row.get("sp", 0)), 0, 999), true)
	join_rows_applied += 1
@rpc("authority", "reliable")
func _gun_join_down(row: Dictionary) -> void:
	var id := str(row.get("id", ""))
	if id == "" or id.length() > 48: return
	var g = guns.get(id)
	if g and is_instance_valid(g): join_apply(g, row)
	elif _join_late.size() < 256: _join_late[id] = row

## everyone: the server's word on a gun (the holder only listens when it was refused / for magazines)
## (w5-netvis 11-16) + `cyl` = the revolver's cylinder (firearm_mech.cyl_word, −1 = none): everyone ELSE's copy swings it out,
## loads and empties the same chambers (the holder's own prediction is never overwritten by a late echo)
@rpc("authority", "reliable")
func _gun_down(id: String, rounds: int, chamber: int, locked: bool, mag_in: bool, cyl: int) -> void:
	var g = guns.get(id)
	if g and is_instance_valid(g): g.server_state(rounds, chamber, locked, mag_in, cyl)

@rpc("authority", "reliable")
func _mag_out_down(id: String) -> void:
	var g = guns.get(id)
	if g and is_instance_valid(g): g.mag_out_seen()

## everyone else: a shot (sound, flash, slide, tracer)
@rpc("authority", "reliable")
func _shot_down(id: String, origin: Vector3, dir: Vector3, by: int, sd: int) -> void:
	if by == _me(): return
	var g = guns.get(id)
	if g and is_instance_valid(g): g.remote_shot(origin, dir, sd)
	else: tracer(origin, dir * 360.0)

## a magazine's rounds, from the server (every peer's mag copy shows loaded / empty)
@rpc("authority", "reliable")
func _mag_rounds_down(mag_id: String, rounds: int) -> void:
	var m = Props._props.get(mag_id)
	if m and m.has_method("set_rounds"): m.set_rounds(rounds)

func mag_rounds_changed(m) -> void:
	if Net.online() and Net.is_server: _mag_rounds_down.rpc(m.prop_id, int(m.rounds))

## (kick8c-1121) SERVER (offline: me): an energy gun's built-in cell topped up by a drawn cell (ammo.gd) — every peer's copy shows it
func energy_set(g, n: int) -> void:
	if g == null or not is_instance_valid(g) or g.mech == null or not g.mech.is_energy(): return
	g.mech.mag_rounds = clampi(n, 0, int(g.mech.capacity()))
	if Net.online() and Net.is_server: _energy_down.rpc(str(g.prop_id), int(g.mech.mag_rounds))

## (guns8e2-1121) SERVER (offline: me): an energy gun's SEATED CELL changed (seated: kind + shots + spare charges; ejected: kind "")
## — every peer's copy shows it (firearm.gd cell_apply). PROTOCOL: a new RPC (8E ships as its own deploy: server + every client).
func cell_set(g, kind: String, shots: int, spare: int) -> void:
	if g == null or not is_instance_valid(g) or g.mech == null or not g.mech.is_energy(): return
	g.cell_apply(kind, shots, spare)
	if Net.online() and Net.is_server: _cell_state_down.rpc(str(g.prop_id), kind, int(g.mech.mag_rounds), int(g.cell_spare))

## (gfenergy-1124) a seated-cell kind any peer accepts: "" (an empty well) or a hip-drawable kind (ammo_pools CELL_POOL — the ONE table
## that knows every gun cell; was a literal ["", "small", "medium", "large"] in two places, which silently dropped the new pistol /
## rifle cells online: guard unit/gfenergy_unit.gd C2 + guns8e3 J1)
static func cell_kind_ok(k: String) -> bool:
	return k == "" or (preload("res://scripts/ammo_pools.gd").CELL_POOL as Dictionary).has(k)

@rpc("authority", "reliable")
func _cell_state_down(gid: String, kind: String, shots: int, spare: int) -> void:
	if gid.length() > 48 or not cell_kind_ok(kind): return
	var g = guns.get(gid)
	if g and is_instance_valid(g) and g.mech and g.mech.is_energy(): g.cell_apply(kind, clampi(shots, 0, 999), clampi(spare, 0, 999))

@rpc("authority", "reliable")
func _energy_down(gid: String, n: int) -> void:
	var g = guns.get(gid)
	if g and is_instance_valid(g) and g.mech and g.mech.is_energy(): g.mech.mag_rounds = clampi(n, 0, int(g.mech.capacity()))

# ---------- the server's bullets ----------
func _spawn(g, origin: Vector3, dir: Vector3, by: int, sd := 0, cart := {}) -> void:
	var c: Dictionary = cart if not cart.is_empty() else g.mech.cart          # (b9rails2) the under-barrel 40 mm: its own cartridge
	var v0 := float(c.get("v0", 360.0))
	var ex: Array = shot_ex(g)                             # (b9rails) one source with the laser's predict_impact
	# (gfmisc-1123, DK-GF-10, Zeke 11-23 22:30 "your own gun can shoot you") the shooter's own HANDS stay excluded (not a damage target:
	# a lagged server copy would only eat the shot), but their BODY is a target like anyone's once the bullet is SELF_GRACE_M past
	# the muzzle (the first 5 cm: the muzzle can sit inside your own capsule copy). Before: every shooter collider was excluded.
	var self_rids: Array = []
	for pair in _shooter_parts(by):
		if bool(pair[1]): ex.append(pair[0])
		else: self_rids.append(pair[0])
	if by == 0:                                            # (npc9d2) an NPC never shoots its own capsule / hands / (npc9d3) ragdoll parts
		ex.append_array((Props.npc_held[g.prop_id].hand as Node).get_parent().own_rids())
	var dirs: Array = FirearmMech.pellet_dirs(dir, int(c.get("pellets", 1)), float(c.get("cone_deg", 0.0)), sd)
	for k in dirs.size():                                  # one bullet per pellet (a 9 mm: one) — each its own ray, hits and damage
		bullets.append({"pos": origin, "o": origin, "vel": (dirs[k] as Vector3) * v0, "v0": v0, "cart": c, "by": by, "src": g.prop_id if by != 0 else str(Props.npc_held[g.prop_id].key), "t": 0.0,
			"ex": ex.duplicate(), "self": self_rids, "hits": 0, "pellet": k, "shot": sd, "sid": _next_sid()})

## (b9rails-1123, DK-9-2) WHERE A SHOT FROM HERE LANDS: the bullet's own flight (FirearmMech.step — the exact parabola _step_bullets
## flies, the same tick, RAY_MASK and the same exclusions as _spawn: the gun + its seated magazine), stopped at the FIRST surface. The
## LASER attachment (gun_sight.gd) puts its dot here every frame ⇒ the dot is where the shot goes, at any range, drop included.
## → {"hit": bool, "at": Vector3, "n": Vector3, "t": s, "steps": n}; no hit within max_m ⇒ "at" = the point at max_m.
const LASER_MAX_M := 300.0
static func predict_impact(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, cart: Dictionary, ex: Array, max_m := LASER_MAX_M, dt := -1.0) -> Dictionary:
	if dt <= 0.0: dt = 1.0 / float(Engine.physics_ticks_per_second)
	var v0 := float(cart.get("v0", 360.0)); var drop := bool(cart.get("drop", true))
	var pos := origin; var vel := dir.normalized() * v0; var t := 0.0; var n := 0
	var life := float(cart.get("life_s", MAX_LIFE_S))
	while t < life and n < 2000:
		var s: Array = FirearmMech.step(pos, vel, dt, drop)
		var to: Vector3 = s[0]
		n += 1; t += dt
		if space != null:
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, to, RAY_MASK, ex))
			if not h.is_empty(): return {"hit": true, "at": h.position, "n": h.normal, "t": t, "steps": n}
		pos = to; vel = s[1]
		if pos.distance_to(origin) >= max_m: break
	return {"hit": false, "at": pos, "n": Vector3.ZERO, "t": t, "steps": n}

## the exclusions a shot from gun `g` would carry (as _spawn) — the laser uses these
static func shot_ex(g) -> Array:
	var ex: Array = [g.get_rid()]
	if g.get("mag") != null and is_instance_valid(g.mag): ex.append(g.mag.get_rid())
	return ex

## (ha7a-hitauth-1116) every bullet/pellet's own server id: damage.gd keys the hit cooldown on it (one bullet = one hit per target)
var _sid := 0
func _next_sid() -> String:
	_sid += 1
	return "b%d" % _sid

## the shooter's own colliders (on the server: their remote avatar's capsule + hands) as [rid, is_hand] — (gfmisc-1123) hands are
## always skipped, the body only inside SELF_GRACE_M of the muzzle (you CAN shoot yourself: DK-GF-10)
const SELF_GRACE_M := 0.05
func _shooter_parts(by: int) -> Array:
	var out: Array = []
	if not Net.online(): return out
	var ra = Net._remotes.get(by) if Net.get("_remotes") != null else null
	if ra == null or not is_instance_valid(ra): return out
	for n in ra.find_children("*", "CollisionObject3D", true, false): out.append([(n as CollisionObject3D).get_rid(), (n as Node).has_meta("avatar")])
	return out
func _shooter_rids(by: int) -> Array:
	var out: Array = []
	for pair in _shooter_parts(by): out.append(pair[0])
	return out

func _physics_process(delta: float) -> void:
	_t += delta
	if delta <= 0.0: return
	if not bullets.is_empty() and _authority(): _step_bullets(delta)
	if not tracers.is_empty(): _step_tracers(delta)

func _space() -> PhysicsDirectSpaceState3D:
	var w = Net.world
	return (w as Node3D).get_world_3d().direct_space_state if w and w is Node3D else null

func _step_bullets(delta: float) -> void:
	var space := _space()
	if space == null: bullets.clear(); return
	var keep: Array = []
	for b in bullets:
		b.t += delta
		if b.t > float((b.cart as Dictionary).get("life_s", MAX_LIFE_S)): continue   # (gn7a) a lobbed 40 mm grenade flies for seconds (life_s)
		var cd: Dictionary = b.cart
		var s: Array = FirearmMech.step(b.pos, b.vel, delta, bool(cd.get("drop", true)), float(cd.get("drag_k", 0.0)))
		var to: Vector3 = s[0]; b.vel = s[1]
		var alive := true
		var from: Vector3 = b.pos
		# (gfmisc-1123, DK-GF-10) an explosive round bursts where it ENTERS water: the ray stops at the surface crossing
		var wet := water_entry(from, to) if cd.has("explode") else Vector3.INF
		if wet != Vector3.INF: to = wet
		for _k in 6:                                          # up to 4 surfaces in one tick (through a thin thing and on) + own-body grace skips
			var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, b.ex)
			var h := space.intersect_ray(q)
			if h.is_empty(): break
			if (b.get("self", []) as Array).has(h.rid) and (h.position as Vector3).distance_to(b.o) < SELF_GRACE_M:
				b.ex.append(h.rid); continue                  # (gfmisc) the muzzle inside my own capsule copy: not a self-hit
			alive = _hit(b, h, space, to)
			if not alive: break
			from = b.pos; b.ex.append(h.rid)
		if alive and wet != Vector3.INF:
			water_bursts += 1
			_log({"ev": "water", "gun": b.src, "at": _a3(wet)})
			explode(b, wet, space); alive = false
		if alive: b.pos = to; keep.append(b)
	bullets = keep

## (gfmisc-1123, DK-GF-10) where the segment a→b first goes DOWN through a pool/river/fountain surface (every node of group
## water_body, Water.surface_at's rule), or Vector3.INF. Water bodies are Areas/meshes the bullet ray can't see, so it is a height test.
var water_bursts := 0                ## (tests) explosive rounds that burst on water entry
func water_entry(a: Vector3, b: Vector3) -> Vector3:
	if not is_inside_tree(): return Vector3.INF
	for wb in get_tree().get_nodes_in_group("water_body"):
		if not wb.has_method("surface_y") or not wb.has_method("_inside_xz"): continue
		var sy: float = wb.surface_y()
		if a.y < sy or b.y >= sy: continue
		var c: Vector3 = a.lerp(b, (a.y - sy) / maxf(a.y - b.y, 1e-6))
		if wb._inside_xz((wb as Node3D).to_local(c), 0.0): return c
	return Vector3.INF

## (g7a-1115) BONELAB's bullet push [asm Projectile.Update, §1.4]: 2·m·v when it stops in the thing, 2·m·(v − v_after) when it goes through
static func bullet_push(kg: float, v: float, v_after: float) -> float:
	return 2.0 * kg * (v if v_after <= 1.0 else maxf(v - v_after, 0.0))

## (g7a-1115) any bullet that reaches a breakable prop breaks it (BONELAB: a breakable's HP is below one bullet's damage). The
## shards fly with the bullet (dir × min(v·0.02, 6) m/s). → true when it broke (the bullet stops in it: one hit, one break).
var bullet_breaks := 0               ## (tests) breakables a bullet broke
func broke_by_bullet(col, dir: Vector3, speed: float, at: Vector3) -> bool:
	if not (col is RigidBody3D) or not ("prop_id" in col): return false
	if not Breaks.is_breakable(col) or Breaks.broken.has(col.prop_id): return false
	var v3: Vector3 = dir * minf(speed * 0.02, 6.0)
	var sd := randi()
	Breaks._do_break(col.prop_id, (col as Node3D).global_position, v3, sd)
	if Net.online() and Net.is_server: Breaks._break_down.rpc(col.prop_id, (col as Node3D).global_position, v3, sd)
	bullet_breaks += 1
	_log({"ev": "break", "what": str(col.prop_id), "at": [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)]})
	return true

## a bullet met a surface: damage / momentum / penetration → still flying?
func _hit(b: Dictionary, h: Dictionary, space: PhysicsDirectSpaceState3D, to: Vector3) -> bool:
	var col = h.collider
	var at: Vector3 = h.position
	var speed: float = (b.vel as Vector3).length()
	var dir: Vector3 = (b.vel as Vector3).normalized()
	var c: Dictionary = b.cart
	var key := ""
	if Net.damage: key = Net.damage.target_key(col)
	var dmg := FirearmMech.damage_at(c, speed)
	var r := _resistance(col) / maxf(float(c.get("pen_k", 1.0)), 0.01)   # (x7a) a rail slug (pen_k 3) goes through what stops a rifle bullet
	var v_after := FirearmMech.after_penetration(speed, float(b.v0), r)
	var lost := speed - v_after
	var bkg := float(c.get("bullet_kg", 0.008))
	# (gn7a-1116) an EXPLOSIVE round (the 40 mm grenade): past its arming distance it bursts where it lands (explode() below).
	# (gfmisc-1123, DK-GF-10, Zeke 11-23 22:30) arm_m is 0 now (it blows anywhere, on the shooter too) and an explosive round NEVER
	# takes the penetration path: it stops at the first solid it meets (a dud inside arm_m thumps there; it never goes through a wall).
	if c.has("explode"):
		if at.distance_to(b.get("o", at)) >= float((c.explode as Dictionary).get("arm_m", 0.0)):
			explode(b, at, space, col if str((c.explode as Dictionary).get("style", "")) == "energy" else null)
			return false
		v_after = 0.0; lost = speed
	# (g7a-1115, list 7A) a BREAKABLE (glass flask, mug, bottle) takes the bullet as an ATTACK and breaks — BONELAB
	# ObjectDestructible.ReceiveAttack (research/bonelab_bullets_guns_2026-11-15.md §1.5: a mug has 3 HP, a bullet does dmg × 1.5 ⇒ one
	# shot shatters it). Before this a point-blank shotgun shot only "flicked" the potion (Zeke 11-15 20:33): we never called Breaks.
	var broke := broke_by_bullet(col, dir, speed, at)
	if broke: pass
	elif col is RigidBody3D and not (col as RigidBody3D).freeze:     # (g7a) BONELAB's push: 2·m·v at a stop, 2·m·Δv through (§1.4)
		PhysSafe.impulse_at((col as RigidBody3D), dir * bullet_push(bkg, speed, v_after), at - (col as RigidBody3D).global_position, "firearms.gd:_hit")
	elif col is Node and col.has_meta("pane_owner") and Breaks.has_method("pane_hit"):     # (g7a) a fixed window pane: a bullet is a hard, fast hit
		Breaks.pane_hit(col, int(b.by), at, speed, bkg * 40.0, 1.0, "bullet")
	var dm = get_tree().get_first_node_in_group("ragdoll") if key == "dummy" else null
	if dm and dm.has_method("flinch"): dm.flinch(col, float(c.get("bullet_kg", 0.008)) * lost * 4.0, dir * 0.5)
	var applied := false
	if key != "" and Net.damage and dmg > 0.0:
		applied = Net.damage.apply_server(int(b.by), key, dmg, "bullet", at, str(b.src), str(b.get("sid", "")))
	b.hits = int(b.hits) + 1
	_log({"ev": "hit", "gun": b.src, "by": b.by, "target": key, "what": str(col.name) if col is Node else "?", "dmg": snappedf(dmg if key != "" else 0.0, 0.001),
		"applied": applied, "v": snappedf(speed, 0.1), "v_after": snappedf(v_after, 0.1), "at": [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)], "flight_s": snappedf(float(b.t), 0.0001), "pellet": int(b.get("pellet", 0))})
	var ifam := _family(col) + ("~e" if c.has("tracer") else "")      # (bl7a) "~e" = an energy bolt: a scorch, not a bullet hole
	if Net.online() and Net.is_server: _impact_down.rpc(at, h.normal, ifam)
	impact_fx(at, h.normal, ifam, null if (key != "" or broke) else col)
	if key != "" or v_after <= 1.0 or broke: return false
	# through it: find the exit (cast back from ahead against that one collider), carry on from there
	var ahead: Vector3 = at + dir * 1.0
	var q := PhysicsRayQueryParameters3D.create(ahead, at, RAY_MASK)
	var ex := space.intersect_ray(q)
	var out_at: Vector3 = at + dir * 0.02
	if not ex.is_empty() and ex.collider == col: out_at = ex.position + dir * 0.002
	b.pos = out_at; b.vel = dir * v_after
	return true

## ═══ (gn7a-1116, list 7A) THE GRENADE'S BURST — server-owned like every bullet ═══
## cart.explode = {r (m), dmg (HP at the centre), j (N·s push at the centre), arm_m}: everything within r that the blast SEES (a ray
## from the burst to it meets no world geometry first) takes ×(1 − d/r): a BREAKABLE breaks (Breaks, as a bullet would — Zeke 11-16
## "an explosion that calls Breaks"), a free rigid body is pushed away, a damage target (player / dummy) takes dmg × falloff once
## (kind "bullet": a hit only the server makes). Everyone sees the fire burst + hears the boom (_boom_down).
var explosions: Array = []           ## (tests) {at, r, broke, pushed, hit}
const BOOM_R_MAX := 8.0
## (guns8e-1121, Zeke VR 19:57–19:58) E.style "energy" = the ENERGY CANNON's plasma bolt: a SMALL energy blast ("almost like the grenade
## launcher … smaller"), and the thing it struck DIRECTLY (`direct`) takes the bolt's own full damage first (one hit still drops anyone);
## the splash then skips it. Everyone sees/hears an energy-styled burst (the RPC carries −r for energy: no protocol change).
func explode(b: Dictionary, at: Vector3, space: PhysicsDirectSpaceState3D, direct: Object = null) -> Dictionary:
	var E: Dictionary = (b.cart as Dictionary).explode
	var energy := str(E.get("style", "")) == "energy"
	var r: float = minf(float(E.get("r", 4.0)), BOOM_R_MAX); var dmg0 := float(E.get("dmg", 8.0)); var j0 := float(E.get("j", 40.0))
	var rec := {"at": _a3(at), "r": r, "broke": [], "pushed": [], "hit": [], "style": "energy" if energy else "he"}
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r
	q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = RAY_MASK
	var seen := {}; var keys := {}
	if direct != null and Net.damage:
		var dk: String = Net.damage.target_key(direct)
		var dd := float((b.cart as Dictionary).get("damage", 0.0))
		if dk != "" and dd > 0.0:
			keys[dk] = true
			Net.damage.apply_server(int(b.by), dk, dd, "bullet", at, str(b.src), str(b.get("sid", ""))); (rec.hit as Array).append(dk)
	for res in space.intersect_shape(q, 128):          # (static world shapes count too: room for the targets)
		var col = res.collider
		if not (col is Node3D) or seen.has(col): continue
		seen[col] = true
		var p: Vector3 = (col as Node3D).global_position
		var d := p.distance_to(at); var f := clampf(1.0 - d / r, 0.0, 1.0)
		if f <= 0.0: continue
		var lq := PhysicsRayQueryParameters3D.create(at + (p - at).normalized() * 0.05, p, Layers.WORLD, [res.rid])
		if not space.intersect_ray(lq).is_empty(): continue          # behind a wall / the floor: the blast doesn't reach it
		var away: Vector3 = (p - at).normalized() if d > 0.01 else Vector3.UP
		if broke_by_bullet(col, away, 300.0 * f, p): (rec.broke as Array).append(str(col.get("prop_id"))); continue
		if col is RigidBody3D and not (col as RigidBody3D).freeze:
			PhysSafe.impulse((col as RigidBody3D), away * j0 * f, "firearms.gd:_shotgun_push"); (rec.pushed as Array).append(str(col.name))
		var key := ""
		if Net.damage: key = Net.damage.target_key(col)
		if key != "" and not keys.has(key) and dmg0 * f > 0.0:
			keys[key] = true
			Net.damage.apply_server(int(b.by), key, dmg0 * f, "bullet", p, str(b.src)); (rec.hit as Array).append(key)
	explosions.append(rec)
	if explosions.size() > 16: explosions.pop_front()
	_log({"ev": "explode", "gun": b.src, "by": b.by, "at": _a3(at), "r": r, "broke": (rec.broke as Array).size(), "hit": rec.hit})
	if Net.online() and Net.is_server: _boom_down.rpc(at, -r if energy else r)
	else: boom_fx(at, -r if energy else r)
	return rec

@rpc("authority", "reliable")
func _boom_down(at: Vector3, r: float) -> void: boom_fx(at, r)

const FireFx := preload("res://scripts/fire_power_fx.gd")
const SonicSfx := preload("res://scripts/sonic_sfx.gd")
var booms := 0                       ## (tests) bursts shown on this peer
## (sn7c-1116) the 40 mm burst's REAL explosion (tools/soundpass/real_1116c_build.py: the loudest file in the game, -1 dBFS peak):
## on the SFX bus like the shots, attenuated like them but carrying further (a shot is unit 6 m / 120 m)
const BOOM_SFX := "res://assets/sfx/real_1116/grenade_explosion.ogg"
const BOOM_DB := 0.0
const BOOM_UNIT := 12.0
const BOOM_MAX_M := 250.0
var boom_sfx_log: Array = []         ## (tests) the file each burst asked for (headless too)
var boom_at_log: Array = []          ## (guns8e, tests) WHERE each burst's sound was placed (headless too) — the class guard: at the impact
## (guns8e) the ENERGY burst's sound: the grenade's real explosion pitched up + quieter (smaller), layered with a deep energy zap
const EBOOM_PITCH := 1.45
const EBOOM_DB := -7.0
const EBOOM_ZAP := "res://assets/sfx/real_1116/pulse_pistol_zap.ogg"
func boom_fx(at: Vector3, r: float) -> void:
	booms += 1
	var energy := r < 0.0; r = absf(r)
	boom_sfx_log.append("energy_boom" if energy else BOOM_SFX); if boom_sfx_log.size() > 8: boom_sfx_log.pop_front()
	boom_at_log.append({"at": at, "energy": energy}); if boom_at_log.size() > 8: boom_at_log.pop_front()
	if energy: _energy_boom(at, r); return
	var w = Net.world
	if w == null or not (w is Node3D) or DisplayServer.get_name() == "headless": return
	var n: Node3D = FireFx.burst(clampf(r * 0.5, 1.0, 3.0), 2, true); n.top_level = true
	(w as Node3D).add_child(n); n.global_position = at
	var a := AudioStreamPlayer3D.new(); a.stream = load(BOOM_SFX) if ResourceLoader.exists(BOOM_SFX) else SonicSfx.boom()
	a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"; a.volume_db = BOOM_DB; a.unit_size = BOOM_UNIT; a.max_distance = BOOM_MAX_M
	a.pitch_scale = randf_range(0.95, 1.05)
	(w as Node3D).add_child(a); a.global_position = at; a.play()
	var life := float(n.get_meta("life", 2.0))
	get_tree().create_timer(maxf(life, 2.5)).timeout.connect(func():
		if is_instance_valid(n): n.queue_free()
		if is_instance_valid(a): a.queue_free())

func _energy_boom(at: Vector3, r: float) -> void:
	var w = Net.world
	if w == null or not (w is Node3D) or DisplayServer.get_name() == "headless": return
	var root := Node3D.new(); root.name = "EnergyBurst"; root.top_level = true
	(w as Node3D).add_child(root); root.global_position = at
	var ball := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.5; sm.height = 1.0; sm.radial_segments = 24; sm.rings = 12
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.45, 0.8, 1.0, 0.85); m.emission_enabled = true; m.emission = Color(0.35, 0.75, 1.0); m.emission_energy_multiplier = 8.0
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	ball.mesh = sm; ball.material_override = m; ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(ball)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.45; tm.outer_radius = 0.5; ring.mesh = tm
	ring.material_override = m; ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(ring)
	var lt := OmniLight3D.new(); lt.light_color = Color(0.4, 0.75, 1.0); lt.light_energy = 6.0; lt.omni_range = r * 2.5; lt.shadow_enabled = false; root.add_child(lt)
	ball.scale = Vector3.ONE * 0.2; ring.scale = Vector3.ONE * 0.2
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(ball, "scale", Vector3.ONE * r * 1.2, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_property(ring, "scale", Vector3(1, 0.3, 1) * r * 2.0, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.4).set_delay(0.08)
	tw.tween_property(lt, "light_energy", 0.0, 0.35)
	for spec in [[BOOM_SFX, EBOOM_PITCH, EBOOM_DB, 8.0], [EBOOM_ZAP, 0.55, -4.0, 6.0]]:
		var a := AudioStreamPlayer3D.new(); a.stream = load(spec[0]) if ResourceLoader.exists(spec[0]) else SonicSfx.boom()
		a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"; a.volume_db = spec[2]; a.unit_size = spec[3]; a.max_distance = 150.0
		a.pitch_scale = float(spec[1]) * randf_range(0.96, 1.04)
		root.add_child(a); a.play()
	get_tree().create_timer(3.0).timeout.connect(func(): if is_instance_valid(root): root.queue_free())

func _family(col) -> String:
	if col == null or not (col is Object): return "stone"
	if col.has_method("family"): return str(col.family())
	if col.has_meta("npc") and Net.damage: return Net.damage.material_of(str(col.get_meta("npc")))   # (9HF-4) a machine sparks, flesh doesn't chip like stone
	return "stone"

func _resistance(col) -> float:
	if col == null or not (col is Object): return 1.0
	if col.has_meta("pen_r"): return float(col.get_meta("pen_r"))
	if col.has_meta("ragdoll"): return 1.0
	return Materials.bullet_r(_family(col))

# ---------- what everyone sees ----------
@rpc("authority", "unreliable")
func _impact_down(at: Vector3, n: Vector3, fam: String) -> void:
	if at.is_finite() and n.is_finite() and fam.length() < 24: impact_fx(at, n, fam)

## (bl7a) `col` = what was hit (the server / offline knows it); a peer that only heard the RPC finds it with one short ray along the
## normal, so every peer pins its bullet hole on the same thing (a prop carries its holes).
## (sn7a) + a REAL bullet-impact sound layer. bl7a's "~e" suffix marks an energy bolt (a scorch): it gets no bullet ping/chip.
func impact_fx(at: Vector3, n: Vector3, fam: String, col: Object = null) -> void:
	if col == null and DisplayServer.get_name() != "headless": col = _decal_target(at, n)
	GunFx.impact(Net.world, at, n, fam, col)            # (g7a/bl7a) sparks / dust / chips / smoke / flash + light / decal (counts headless too)
	var base := fam.get_slice("~", 0) if fam != "" else "stone"
	var bf := bullet_sfx_file(base) if not fam.ends_with("~e") else ENERGY_HIT_SFX   # (guns8e) an energy bolt's hit is a ZAP (was: no sound of its own)
	if bf != "":
		bullet_sfx_log.append({"fam": base, "file": bf, "at": at})   # (guns8e) + WHERE: the class guard checks it is the hit point
		if bullet_sfx_log.size() > 32: bullet_sfx_log.pop_front()
	if DisplayServer.get_name() == "headless": return
	Impacts.play(at, base, 6.0, 0.05, 0.02)
	if bf != "": _bullet_voice(at, bf, ENERGY_HIT_PITCH if fam.ends_with("~e") else 1.0)

func _decal_target(at: Vector3, n: Vector3) -> Object:
	var space := _space()
	if space == null or not n.is_finite() or n.length() < 0.5: return null
	var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + n * 0.03, at - n * 0.03, Layers.WORLD | Layers.PROPS))
	return null if h.is_empty() else h.collider

# ---------- (sn7a-1116, list 7A) a REAL bullet-impact layer over the generic Impacts hit: metal = a ping, stone-like = a chip ----------
## (mech7a-1117) which file = the material registry (Materials.bullet_sfx, data/material_behaviour.json "bullet_sfx"; materials M8)
const BULLET_SFX_DB := -6.0          ## under the shot (the files sit at an impact's level), over the generic thud
const BULLET_VOICES := 4
var bullet_sfx_log: Array = []       ## (tests) {fam, file} per hit that got the layer (headless too)
var _bullet_pool: Array = []
var _bullet_next := 0
var _bullet_streams := {}
static func bullet_sfx_file(fam: String) -> String:
	var k := Materials.bullet_sfx(fam)
	return "res://assets/sfx/real_1116/" + k + ".ogg" if k != "" else ""
const ENERGY_HIT_SFX := "res://assets/sfx/real_1116/pulse_pistol_zap.ogg"   ## (guns8e) stand-in energy impact: the real zap pitched down
const ENERGY_HIT_PITCH := 0.7
func _bullet_voice(at: Vector3, f: String, pitch := 1.0) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(at) > 40.0: return
	if not _bullet_streams.has(f): _bullet_streams[f] = load(f) if ResourceLoader.exists(f) else null
	if _bullet_streams[f] == null: return
	if _bullet_pool.size() < BULLET_VOICES:
		var np := AudioStreamPlayer3D.new(); np.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		np.unit_size = 3.0; np.max_distance = 40.0; add_child(np); _bullet_pool.append(np)
	var v: AudioStreamPlayer3D = _bullet_pool[_bullet_next % _bullet_pool.size()]; _bullet_next += 1
	v.stop(); v.stream = _bullet_streams[f]; v.volume_db = BULLET_SFX_DB; v.pitch_scale = pitch * randf_range(0.92, 1.08)
	v.global_position = at; v.play()

## a visual-only flight from `origin` at velocity `vel` (no damage): a short bright streak that stops at the first solid
func tracer(origin: Vector3, vel: Vector3, cart := {}) -> void:
	if DisplayServer.get_name() == "headless" or Net.world == null: return
	if _tracer_box == null: _tracer_box = BoxMesh.new(); _tracer_box.size = Vector3(0.004, 0.004, 0.6)
	var mi := _tracer_node()                                                    # (bl7a) POOLED: no MeshInstance3D.new() / queue_free per pellet
	mi.mesh = _tracer_box; mi.material_override = GunFx.tracer_material()      # (g7a) one shared mesh + material
	if cart.has("tracer"):                                                      # (x7a) an ENERGY bolt: its own colour + width (one mesh/material per kind, cached)
		var k := str(cart.tracer) + str(cart.get("tracer_w", 0.008))
		if not _beam.has(k): _beam[k] = beam_look(cart.tracer, float(cart.get("tracer_w", 0.008)))
		mi.mesh = _beam[k][0]; mi.material_override = _beam[k][1]
	mi.visible = false                                                          # shown once it has a direction (first step)
	tracers.append({"pos": origin, "vel": vel, "t": 0.0, "mi": mi, "beam": cart.has("tracer"), "drop": bool(cart.get("drop", true)), "drag": float(cart.get("drag_k", 0.0))})

## (bl7a) the tracer POOL (BONELAB pools its projectiles): ≤ GunFx.TRACER_POOL streaks per world, the oldest reused; a finished one is
## hidden, never freed. Every MeshInstance3D made here is counted (tests: tracer_made stops growing once warm).
var _tr_pool: Array = []
var _tr_k := 0
var _tr_world: Node = null
var tracer_made := 0                  ## (tests)
func _tracer_node() -> MeshInstance3D:
	if _tr_world != Net.world: _tr_pool.clear(); _tr_world = Net.world
	_tr_pool = _tr_pool.filter(func(q): return is_instance_valid(q))
	if _tr_pool.size() < GunFx.TRACER_POOL:
		var mi := MeshInstance3D.new(); mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.add_to_group("decor"); mi.name = "Tracer"
		Net.world.add_child(mi); _tr_pool.append(mi); tracer_made += 1
		return mi
	var mi: MeshInstance3D = _tr_pool[_tr_k % _tr_pool.size()]; _tr_k += 1
	for tr in tracers:                                                          # the reused streak leaves the flight it was drawing
		if tr.mi == mi: tr.mi = null
	return mi

func _process(delta: float) -> void:
	GunFx.tick(delta)                                                           # (bl7a) flashes / rings / impact flashes / lights age per frame

static var _tracer_box: BoxMesh
static var _beam := {}                ## (x7a) "colour|width" -> [BoxMesh, material] for the energy guns' bolts
static func beam_look(rgb: Array, w: float) -> Array:
	var bm := BoxMesh.new(); bm.size = Vector3(w, w, 0.9)
	var c := Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(c.r, c.g, c.b, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = 6.0
	return [bm, m]
## (guns8e) an energy bolt's streak this tick: [centre, z scale of the 0.9 m beam box] covering tail → head (pure; tests)
static func beam_span(tail: Vector3, head: Vector3) -> Array:
	return [(tail + head) * 0.5, maxf(tail.distance_to(head), 0.05) / 0.9]   # (a slow bolt — the 76 m/s grenade — is shorter than the box: never drawn behind the muzzle)
var tracer_min_life := 0.0            ## (tests) the shortest life any tracer had (the GUARD: ≥ GunFx.MIN_TRACER_S)
func _step_tracers(delta: float) -> void:
	var space := _space()
	var keep: Array = []
	for tr in tracers:
		tr.t += delta
		if tr.has("dying"):                                   # (g7a) it stopped — it stays drawn ≥ MIN_TRACER_S (was freed the SAME tick ⇒ a
			if float(tr.t) >= float(tr.dying):                #  point-blank shot showed nothing)
				tracer_min_life = float(tr.t) if tracer_min_life == 0.0 else minf(tracer_min_life, float(tr.t))
				if tr.mi != null and is_instance_valid(tr.mi): (tr.mi as Node3D).visible = false   # (bl7a) back to the pool, not freed
				continue
			keep.append(tr); continue
		var s: Array = FirearmMech.step(tr.pos, tr.vel, delta, bool(tr.get("drop", true)), float(tr.get("drag", 0.0)))   # (guns8e) an energy bolt has no drop (its cart says so)
		var stop := float(tr.t) > 0.6
		var to: Vector3 = s[0]
		if space and not stop:
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(tr.pos, to, Layers.WORLD | Layers.PROPS))
			if not h.is_empty(): to = h.position; stop = true
		var mi: MeshInstance3D = tr.mi if tr.mi != null and is_instance_valid(tr.mi) else null
		if mi:
			var d: Vector3 = to - (tr.pos as Vector3)
			if d.length() > 1e-3:
				mi.visible = true
				var lb := Basis.looking_at(d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.RIGHT)
				if bool(tr.get("beam", false)):                   # (guns8e, Zeke 11-21 20:15) an ENERGY bolt is drawn over its WHOLE tick: from where
					var sp: Array = beam_span(tr.pos, to)          #   it was (the MUZZLE on its first tick) to where it is — a 2500 m/s laser
					mi.global_transform = Transform3D(lb * Basis.from_scale(Vector3(1, 1, float(sp[1]))), sp[0])   #   moves 28 m a tick, its 0.9 m box
				else:                                              #   used to appear 14 m out: no bolt ever left the barrel
					mi.global_transform = Transform3D(lb, (tr.pos as Vector3) + d * 0.5)
		tr.pos = to; tr.vel = s[1]
		if stop:
			tr["dying"] = maxf(float(tr.t), GunFx.MIN_TRACER_S)
			keep.append(tr); continue
		keep.append(tr)
	tracers = keep

func state() -> Dictionary:
	var gs := {}
	for id in guns:
		if is_instance_valid(guns[id]): gs[id] = guns[id].mech.state()
	return {"guns": gs, "bullets": bullets.size(), "log": log_.slice(-20), "refused": refused.slice(-10), "explosions": explosions.slice(-4), "booms": booms}   # (gn7a) + the grenade bursts
