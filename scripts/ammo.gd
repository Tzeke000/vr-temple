extends Node
## AMMO (d7c-ammo-1115, DEPLOY 7C part 1) — /root/Net/Ammo (Net.ammo): BONELAB-style hip ammo for EVERY modern gun, server-owned.
## The rules are pure (scripts/ammo_pools.gd); this node is the network around them.
##
##   DRAW: one hand holds a gun, the OTHER closes at either hip ⇒ the client asks (`_draw_up`); the SERVER checks (it owns the gun,
##         ITS view of that hand is at ITS hip spot from ITS view of the head, ≤ 3 draws/s (shells 4), pool > 0 or the cheat) and
##         then SPAWNS a real magazine prop (or ONE shell for the pump gun) whose rounds LEFT the pool (n = min(capacity, pool)) —
##         on every peer (`_spawn_down`), owned by the drawer, who takes it into that hand.
##   POUCH: a drawn mag let go AT THE HIP (anyone's — a friend's mag too, Zeke Q1) ⇒ its rounds go into THAT player's pool (capped;
##         whatever doesn't fit stays in the mag); an emptied mag disappears.
##   NOTHING IS WASTED: a drawn mag lying untouched goes back to the pouch after 20 s (REFUNDS its rounds to whoever drew it); an
##         EMPTY one is deleted after 60 s (magrule-1124, Zeke 11-24 — the LOST-AMMO RULE, ammo_pools.gd lost_verdict);
##         ≤ 4 live drawn mags a player (a 5th draw recycles the oldest one that isn't held or seated, refunded).
##   INFINITE AMMO: a per-player cheat (the menu's Powers tab, beside Invulnerable) — offline always, online hosts only.
##   SESSION: pools are START at every join and forgotten at leave (Zeke Q4: reset each session, for now).
## Counts are never a client's word: the mag's rounds are set by the server at the spawn and kept by firearms.gd (_mag_rounds_down).
## Every refusal goes to `refused` (tests) — like firearms.gd / damage.gd.
const AmmoPools := preload("res://scripts/ammo_pools.gd")
const FirearmMech := preload("res://scripts/firearm_mech.gd")
const MAG_SCRIPT := "res://scripts/firearm_mag.gd"
const SHELL_SCRIPT := "res://scripts/firearm_shell.gd"
const CELL_SCRIPT := "res://scripts/sonic_cell.gd"   ## (kick8c-1121) an energy gun's drawn cell = a real AURELION cell prop
const HELD_R := 0.3               ## server: a remote-owned mag within this of its owner's hand counts as held (no despawn clock)
const TICK_S := 0.5               ## server: the despawn clock's step

signal pools_changed              ## (my pools / my cheat changed — the wrist + gun labels redraw)
signal drawn(id: String, hand: String)   ## a mag I drew arrived: the rig puts it in that hand

var P = AmmoPools.new()           ## SERVER (offline: me): every player's pools
var mine := AmmoPools.START.duplicate()   ## my pools as the server last said
var my_inf := false
var live := {}                    ## SERVER: drawn-mag id -> {"by", "pool", "kind", "idle"}
var _seq := 0
var _draw_ts := {}                ## SERVER: peer -> [sim times of recent draws]
var _t := 0.0
var _tick := 0.0
var refused: Array = []           ## (tests)
var test_idle_s := 0.0            ## (tests) > 0: every drawn mag's idle limit (the real 60 s / 15 s are too long for a suite)
var log_: Array = []              ## (tests) the server's decisions
var _data := {}
var _mag_pool := {}               ## magazine record -> pool (from the guns that use it)

func _ready() -> void:
	var lk := OS.get_environment("IRIS_LOST_K")                     # (magrule-1124, TESTS: mp/magrulemp's private world) the lost-ammo clock ×k
	if lk != "": lost_k = clampf(float(lk), 0.02, 1.0)              #   on the server + bots — never above the real 20 s / 60 s
	_data = FirearmMech.load_data()
	for gid in (_data.get("guns", {}) as Dictionary):
		var sp: Dictionary = AmmoPools.draw_spec(_data, gid)
		if not sp.is_empty(): _mag_pool[str(sp.type)] = str(sp.pool)

func _me() -> int: return Net.self_id() if Net.online() else 1
func _authority() -> bool: return not Net.online() or Net.is_server
func _refuse(why: String) -> bool:
	refused.append(why); if refused.size() > 30: refused.pop_front()
	print("[ammo] refused: " + why)                 # (vrbugs-1121, Zeke 11-21: no ammo line in the log at all) every "no" is visible
	return false
func _log(e: Dictionary) -> void:
	e["t"] = snappedf(_t, 0.001); log_.append(e)
	if log_.size() > 60: log_.pop_front()

## ---------- session ----------
func peer_joined(id: int) -> void:              ## SERVER: a fresh pool for them + every live drawn mag so they can see it
	P.reset(id); _send_pools(id)
	for mid in live:
		var m = Props._props.get(mid)
		if m == null or not is_instance_valid(m): continue
		var L: Dictionary = live[mid]
		_spawn_down.rpc_id(id, mid, str(L.kind), _type_of(m), _rounds_of(m), (m as Node3D).global_transform, int(L.by), "")
	for rid in retired: _retire_down.rpc_id(id, str(rid), true)   # (magrule-1124) a late joiner: the deleted armory mags / bench cells are gone for them too

func peer_left(id: int) -> void:                ## SERVER: forget them; their live mags stay in the world (a friend may use them), no refund
	P.forget(id); _draw_ts.erase(id)
	for mid in live: if int(live[mid].by) == id: live[mid].by = 0

func reset_session() -> void:                   ## a new session on this process (offline restart / tests)
	P.reset_all(); mine = AmmoPools.START.duplicate(); my_inf = false
	for mid in live.keys(): _despawn(mid, false, "session reset")
	pools_changed.emit()

## ---------- the held gun (client) ----------
## the gun in a hand of mine whose OTHER hand is `hand` (VR pick-up / bot / desktop) — null if none, or it draws nothing
func gun_for_draw(hand_gun) -> Node:
	if hand_gun == null or not is_instance_valid(hand_gun) or not "gun_id" in hand_gun: return null
	return hand_gun if not AmmoPools.draw_spec(_data, str(hand_gun.gun_id)).is_empty() else null

func spec_of(g) -> Dictionary: return AmmoPools.draw_spec(_data, str(g.gun_id)) if g and "gun_id" in g else {}
func pool_of_gun(g) -> String: return str(spec_of(g).get("pool", ""))
func my_pool(pool: String) -> int: return int(mine.get(pool, 0))

## ---------- DRAW ----------
## the client: my `hand` ("L"/"R") closed at a hip while the other holds gun `g` (hand_pos / head = my own view, used offline)
func draw(hand: String, g, hand_pos: Vector3, head: Transform3D) -> bool:
	if g == null or not is_instance_valid(g): return false
	_draw_gun_id = str(g.gun_id) if "gun_id" in g else ""; _draw_gun = weakref(g)
	if _authority():
		return server_draw(_me(), str(g.prop_id), hand, hand_pos, head) != ""
	_draw_up.rpc_id(1, str(g.prop_id), hand)
	return true

@rpc("any_peer", "reliable")
func _draw_up(gid: String, hand: String) -> void:
	if not Net.is_server: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by): return _void(_refuse("draw: not welcomed"))
	# (misc8d-1121) EVERY "no" reaches the drawer (the ghost cell in their hand + a dry tick): these three were silent, so a rate /
	# args / pose refusal showed the ghost for GHOST_S and then it just VANISHED — Zeke 20:17's exact words
	if not Net._rate_ok(by, "gun"): return _draw_no(by, hand, "rate")
	if gid.length() > 48 or not hand in ["L", "R"]: return _draw_no(by, "L" if hand != "R" else "R", "bad args")
	var ra = Net._remotes.get(by) if Net.get("_remotes") != null else null
	if ra == null or ra._buf.is_empty(): return _draw_no(by, hand, "no pose for the sender")
	var row: Array = ra._buf.back()                         # the SERVER's newest copy of the sender: [t, head, left, right, …]
	var hxf: Transform3D = row[2] if hand == "L" else row[3]
	server_draw(by, gid, hand, hxf.origin, row[1])

func _void(_x) -> void: pass
func _draw_no(by: int, hand: String, why: String) -> void:
	_refuse("draw: " + why); _log({"ev": "draw", "by": by, "ok": false, "why": why})
	if Net.online() and Net.names.has(by): _refused_down.rpc_id(by, hand, why)

## SERVER (offline: me): decide a draw. hand_pos + head are the SERVER's view. → the spawned mag's id ("" = refused)
func server_draw(by: int, gid: String, hand: String, hand_pos: Vector3, head: Transform3D) -> String:
	var g = Net.firearms.guns.get(gid) if Net.firearms else null
	var holds: bool = g != null and is_instance_valid(g) and (g.owner_peer == by if Net.online() else (g.is_picked_up() or g.desktop_held or int(g.get("bot_hands") if g.get("bot_hands") != null else 0) > 0 or g.bot_trigger_hands > 0))
	var spec: Dictionary = spec_of(g) if holds else {}
	var pool := str(spec.get("pool", ""))
	var inf: bool = P.is_infinite(by)
	var ts: Array = _draw_ts.get(by, [])
	ts = ts.filter(func(x): return _t - float(x) < 1.0)
	_draw_ts[by] = ts
	var why: String = AmmoPools.draw_refusal(holds, spec, AmmoPools.hip_dist(head, hand_pos) if head.origin.is_finite() and hand_pos.is_finite() else INF,
		ts.size(), P.get_n(by, pool) if pool != "" else 0, inf, false)
	if why != "":
		_refuse("draw: " + why); _log({"ev": "draw", "by": by, "gun": gid, "ok": false, "why": why})
		if Net.online() and Net.names.has(by): _refused_down.rpc_id(by, hand, why)
		else: _refused_here(hand, why)
		return ""
	ts.append(_t)
	_recycle(by)
	var n: int = P.take(by, pool, AmmoPools.fill_count(int(spec.cap), P.get_n(by, pool), inf))
	_seq += 1
	var mid := "ammo_%d_%d" % [by, _seq]
	var xf := Transform3D((g as Node3D).global_basis.orthonormalized(), hand_pos)
	live[mid] = {"by": by, "pool": pool, "kind": str(spec.kind), "idle": 0.0}
	_create(mid, str(spec.kind), str(spec.type), n, xf, by, hand)
	if Net.online(): _spawn_down.rpc(mid, str(spec.kind), str(spec.type), n, xf, by, hand)
	_send_pools(by)
	var short := AmmoPools.short_cue_text(n, int(spec.cap), P.get_n(by, pool), inf) if str(spec.kind) == "mag" else ""
	if short != "":                                       # (gfammo-1123) a SHORT mag: the drawing hand is told why (pool low / empty)
		if Net.online() and Net.names.has(by): _short_down.rpc_id(by, hand, short)
		elif not Net.online(): _short_here(hand, short)
	_log({"ev": "draw", "by": by, "gun": gid, "ok": true, "mag": mid, "rounds": n, "pool": pool, "left": P.get_n(by, pool)})
	print("[ammo] p%d drew %s (%d from %s, %d left)" % [by, mid, n, pool, P.get_n(by, pool)])
	return mid

## the 5th live mag: the oldest that is neither held nor seated goes back (refunded)
func _recycle(by: int) -> void:
	var mine_live: Array = []
	for mid in live: if int(live[mid].by) == by: mine_live.append(mid)
	if mine_live.size() < AmmoPools.LIVE_MAX: return
	for mid in mine_live:
		var m = Props._props.get(mid)
		if m == null or not is_instance_valid(m) or (not _held_server(m) and not bool(m.get("docked"))):
			_despawn(mid, true, "recycled: a 5th draw"); return
	_refuse("draw: 4 live mags, all in use — the oldest stays")

@rpc("authority", "reliable")
func _spawn_down(mid: String, kind: String, type: String, n: int, xf: Transform3D, by: int, hand: String) -> void:
	if mid.length() > 32 or not kind in ["mag", "shell", "cell"] or type.length() > 24 or not xf.origin.is_finite(): return
	_create(mid, kind, type, n, xf, by, hand)

## every peer: the drawn mag as a real prop (same id everywhere), owned by its drawer
func _create(mid: String, kind: String, type: String, n: int, xf: Transform3D, by: int, hand: String) -> void:
	if Props._props.has(mid) or Net.world == null: return
	var m := RigidBody3D.new()
	if kind == "shell":
		m.set_script(load(SHELL_SCRIPT)); m.configure(mid, type)
		if type == "speedloader_38": m.rounds = clampi(n, 0, 6)    # (guns8e2) a drawn speed loader carries what the pool gave
	elif kind == "cell":                                # (kick8c-1121) its charges LEFT the energy pool (n = min(cell, pool))
		m.set_script(load(CELL_SCRIPT)); m.configure(mid, type); m.charges = clampi(n, 0, int(m.CELL_MAX))
	else:
		m.set_script(load(MAG_SCRIPT)); m.configure(mid, type, n)
	m.set_meta("ammo_drawn", true); m.set_meta("ammo_by", by)
	m.transform = xf
	(Net.world as Node).add_child(m)
	Props.register(m)
	Props._apply_owner(m, by)
	if hand != "" and by == Props.my_id(): drawn.emit(mid, hand)
	if hand != "":                                   # (7B) a fresh draw (not a late-join resync): the flap + the mag out of the pouch
		sfx("pouch_flap", xf.origin)
		if kind == "mag": sfx("mag_pouch", xf.origin)

## ---------- POUCH (put a drawn mag back at the hip: its rounds → THIS player's pool) ----------
func pouch(m, hand_pos: Vector3, head: Transform3D) -> bool:
	if m == null or not is_instance_valid(m) or not m.has_meta("ammo_drawn"): return false
	if _authority():
		var ok := server_pouch(_me(), str(m.prop_id), hand_pos, head)
		if ok: sfx("mag_pouch", hand_pos)            # (7B) the mag goes back in the pouch
		return ok
	_pouch_up.rpc_id(1, str(m.prop_id))
	sfx("mag_pouch", hand_pos)                       # (7B) the client hears its own pouch at once (the server checks the rounds)
	return true

@rpc("any_peer", "reliable")
func _pouch_up(mid: String) -> void:
	if not Net.is_server: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by) or not Net._rate_ok(by, "gun") or mid.length() > 32: return _void(_refuse("pouch: rate/args"))
	var ra = Net._remotes.get(by) if Net.get("_remotes") != null else null
	if ra == null or ra._buf.is_empty(): return _void(_refuse("pouch: no pose for the sender"))
	var row: Array = ra._buf.back()
	var m = Props._props.get(mid)
	# the mag's own pose on the server (synced from its holder) vs the hip: whichever hand holds it, the MAG has to be at the hip
	var at: Vector3 = (m as Node3D).global_position if m and is_instance_valid(m) else Vector3.INF
	server_pouch(by, mid, at, row[1])

## SERVER (offline: me) → true if rounds moved
func server_pouch(by: int, mid: String, at: Vector3, head: Transform3D) -> bool:
	var m = Props._props.get(mid)
	if m == null or not is_instance_valid(m) or not live.has(mid): return _refuse("pouch: not a drawn mag")
	if Net.online() and m.owner_peer != by: return _refuse("pouch: not holding it")
	if bool(m.get("docked")): return _refuse("pouch: it's in a gun")
	if not at.is_finite() or AmmoPools.hip_dist(head, at) > AmmoPools.HIP_TOL: return _refuse("pouch: not at the hip")
	var pool := _pool_of(m)
	var had := _rounds_of(m)
	var took: int = P.give(by, pool, had)
	_log({"ev": "pouch", "by": by, "mag": mid, "had": had, "took": took, "pool": pool, "now": P.get_n(by, pool)})
	_send_pools(by)
	if had - took <= 0: _despawn(mid, false, "pouched (all of it went back)")
	else: _set_rounds(m, had - took)
	return took > 0 or had == 0

## ---------- the cheat ----------
func set_infinite(on: bool) -> void:
	if Net.online() and not Net.is_server: _inf_up.rpc_id(1, on)
	else: inf_server(_me(), on)

@rpc("any_peer", "reliable")
func _inf_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action"): return
	inf_server(id, on)

func inf_server(id: int, on: bool) -> bool:
	if not P.set_infinite(id, on, Net.online(), Net.admins.has(id) if Net.online() else false):
		_refuse("infinite: not a host")
		if Net.online() and Net.names.has(id): Net.tell.rpc_id(id, "Only hosts can turn on infinite ammo.")
		return false
	print("[ammo] p%d infinite ammo: %s" % [id, on])
	_send_pools(id)
	return true

## ---------- ammo BOXES (pickups: server triggers) ----------
## SERVER: player `by` touched a box of `pool` → +BOX, capped. (World boxes call this from their own trigger; tests call it direct.)
func server_box(by: int, pool: String) -> int:
	if not _authority(): return 0
	var k: int = P.box(by, pool)
	_log({"ev": "box", "by": by, "pool": pool, "took": k, "now": P.get_n(by, pool)})
	_send_pools(by)
	return k

## (tests) SERVER/offline only: set a player's pool (like sonic_station's "reserve" test op)
func test_set(by: int, pool: String, n: int) -> bool:
	if not _authority() or not pool in AmmoPools.POOLS: return false
	P.ensure(by)[pool] = clampi(n, 0, int(AmmoPools.CAP[pool])); _send_pools(by); return true

## ---------- energy cells (the SONIC-1 holster reads its reserve here: E-S/E-M/E-L) ----------
func energy(by: int, pool: String) -> int: return -1 if P.is_infinite(by) else P.get_n(by, pool)
func take_energy(by: int, pool: String, n: int) -> int:
	var k: int = P.take(by, pool, n); _send_pools(by); return k

## ---------- pools to their owner ----------
func _send_pools(id: int) -> void:
	var d: Dictionary = P.ensure(id).duplicate()
	var inf: bool = P.is_infinite(id)
	if id == _me() or not Net.online(): _pools_here(d, inf)
	elif Net.names.has(id): _pools_down.rpc_id(id, d, inf)

@rpc("authority", "reliable")
func _pools_down(d: Dictionary, inf: bool) -> void:
	var clean := {}
	for k in AmmoPools.POOLS: clean[k] = clampi(int(d.get(k, 0)), 0, 9999)
	_pools_here(clean, inf)

func _pools_here(d: Dictionary, inf: bool) -> void:
	mine = d; my_inf = inf; pools_changed.emit()

var last_refusal := ""            ## (client) the server's last "no" to my draw — the rig plays the dry pouch click
signal draw_refused(hand: String, why: String)
## (int8d-1121, DK-8D-0) THE EMPTY-POUCH CUE: every refused draw leaves a cue for the DRAWING hand — {hand, why, text (ammo_pools
## empty_cue_text: "OUT OF LARGE CELLS" …), sfx (the drawn-for gun's own dry click, else gun_dryfire_1), n}. The VR rig renders it
## (rig_xr _ammo_empty_cue: the dry tick at the palm + a short buzz + the hint at the hand); tests read it on the drawer's client.
var last_cue := {}
var cues := 0
var _draw_gun_id := ""            ## (client) the gun TYPE my last draw was for — its spec names what I'm out of
var _draw_gun: WeakRef = null     ## (client) that gun's node — its own dry click (Net.firearms.guns is keyed by PROP id, not gun_id)
const DRY_TICK_SFX := "gun_dryfire_1"
@rpc("authority", "reliable")
func _refused_down(hand: String, why: String) -> void:
	if why.length() < 64: _refused_here(hand, why)
func _refused_here(hand: String, why: String) -> void:
	last_refusal = why
	var spec: Dictionary = AmmoPools.draw_spec(_data, _draw_gun_id) if _draw_gun_id != "" else {}
	var sfx := DRY_TICK_SFX
	var g = _draw_gun.get_ref() if _draw_gun != null else null
	if g != null and is_instance_valid(g) and g.get("L") is Dictionary and str(((g.L as Dictionary).get("sfx", {}) as Dictionary).get("dry", "")) != "":
		sfx = str((g.L.sfx as Dictionary).dry)
	cues += 1
	last_cue = {"hand": hand, "why": why, "text": AmmoPools.empty_cue_text(why, spec), "sfx": sfx, "kind": str(spec.get("kind", "")), "n": cues}
	draw_refused.emit(hand, why)

## (gfammo-1123) THE SHORT-DRAW CUE on the drawer's client: last_short + draw_short (rig_xr _ammo_short_cue: an amber hint at the hand + a light buzz)
signal draw_short(hand: String, text: String)
var last_short := {}
var shorts := 0
@rpc("authority", "reliable")
func _short_down(hand: String, text: String) -> void:
	if text.length() < 48 and hand in ["L", "R", "U", "D"]: _short_here(hand, text)
func _short_here(hand: String, text: String) -> void:
	shorts += 1
	last_short = {"hand": hand, "text": text, "n": shorts}
	print("[ammo] short draw: %s (hand=%s)" % [text, hand])
	draw_short.emit(hand, text)

@rpc("authority", "reliable")
func _cell_down(mid: String, n: int) -> void:
	var m = Props._props.get(mid) if mid.begins_with("ammo_") and mid.length() <= 32 else null
	if m and is_instance_valid(m) and m.has_method("set_charges"): m.set_charges(n)

## ---------- (kick8c-1121, Zeke 11-21 "energy guns draw cells from the hip — yes from hip") a drawn CELL put to an energy gun ----------
## SERVER (offline: me), every tick: a live drawn battery whose surface is within CELL_INSERT_R of an ENERGY gun's cell well (firearm.gd
## cell_port_world), held by the gun's holder ⇒ it CHARGES the gun (server_insert_cell). Only the gun's own battery size fits.
var cell_inserts := 0             ## (tests) top-ups done here
var _cell_refused := {}           ## mid -> the gun it was refused at (refuse once, not every tick)
func _cell_tick() -> void:
	if Net.firearms == null: return
	for mid in live.keys():
		if str(live[mid].kind) != "cell": continue
		var m = Props._props.get(mid)
		if m == null or not is_instance_valid(m): continue
		var xf: Transform3D = (m as Node3D).global_transform
		var sz: Vector3 = m.get("size") if m.get("size") is Vector3 else Vector3(0.05, 0.14, 0)
		for gid in Net.firearms.guns:
			var g = Net.firearms.guns[gid]
			if g == null or not is_instance_valid(g) or not g.has_method("cell_port_world"): continue
			var port: Vector3 = g.cell_port_world()
			if not port.is_finite() or cell_gap(xf, sz.x, sz.y, port) > AmmoPools.CELL_INSERT_R: continue
			if server_insert_cell(mid, str(gid)) >= 0: break

## the gap between a cell (a cylinder: radius r, height h, along its local Y) and a point — its SURFACE, not its centre (MEASURED
## kick8c-1121: the energy cannon's deck stops a large cell's CENTRE 0.137 m from the port while its side touches it)
static func cell_gap(xf: Transform3D, r: float, h: float, p: Vector3) -> float:
	var a: Vector3 = xf * Vector3(0, -h * 0.5, 0); var b: Vector3 = xf * Vector3(0, h * 0.5, 0)
	var ab := b - a
	var u := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return maxf((a + ab * u).distance_to(p) - r, 0.0)

## (fix9cguns, Zeke VR 11-26 14:13 "you put the normal battery up next to the gun and it just kind of CHARGES") the battery tops up the
## gun's BUILT-IN cell (the small piece on the gun: its charge store, never ejected) by what it is missing (AmmoPools.cell_topup); the
## battery keeps the rest, a flat one goes. (8E's seat-like-a-mag + eject, 426264f7, left the LP-1 uncharged once its well was full.)
## → shots added (0: the gun is full or the battery flat), -1 = refused.
func server_insert_cell(mid: String, gid: String) -> int:
	var m = Props._props.get(mid)
	var g = Net.firearms.guns.get(gid) if Net.firearms else null
	if m == null or not is_instance_valid(m) or not live.has(mid) or str(live[mid].kind) != "cell": return -1
	if g == null or not is_instance_valid(g) or g.mech == null or not g.mech.is_energy(): return -1
	if Net.online() and g.owner_peer != m.owner_peer:
		if _cell_refused.get(mid) != gid: _cell_refused[mid] = gid; _refuse("cell: that gun isn't held by the cell's holder")
		return -1
	var spec: Dictionary = AmmoPools.draw_spec(_data, str(g.gun_id))
	if str(spec.get("type", "")) != _type_of(m):
		if _cell_refused.get(mid) != gid: _cell_refused[mid] = gid; _refuse("cell: a %s cell doesn't fit the %s (it takes %s)" % [_type_of(m), g.gun_id, spec.get("type", "none")])
		return -1
	var had := _rounds_of(m)
	var r: Array = AmmoPools.cell_topup(int(g.mech.mag_rounds), int(g.mech.capacity()), had, g.cell_cost())
	if int(r[0]) <= 0: return 0
	Net.firearms.cell_set(g, g.cell_size_of(), int(g.mech.mag_rounds) + int(r[0]), int(g.cell_spare))
	cell_inserts += 1
	_log({"ev": "cell", "by": int(live[mid].by), "cell": mid, "gun": gid, "shots": int(r[0]), "spent": int(r[1]), "gun_now": int(g.mech.mag_rounds), "cell_left": had - int(r[1])})
	print("[ammo] %s charged %s by %d shots (%d charges, %d left)" % [mid, gid, int(r[0]), int(r[1]), had - int(r[1])])
	if g.has_method("_play"): g._play("cell_full")
	if had - int(r[1]) <= 0: _despawn(mid, false, "battery flat in %s" % gid)
	else: _set_rounds(m, had - int(r[1]))
	return int(r[0])

## ---------- the despawn clock (SERVER) ----------
func _physics_process(delta: float) -> void:
	_t += delta
	if not _authority() or live.is_empty(): return
	_cell_tick()
	_tick += delta
	if _tick < TICK_S: return
	var dt := _tick; _tick = 0.0
	for mid in live.keys():
		var m = Props._props.get(mid)
		if m == null or not is_instance_valid(m): live.erase(mid); continue
		if _held_server(m) or bool(m.get("docked")): live[mid].idle = 0.0; continue
		live[mid].idle = float(live[mid].idle) + dt
		if test_idle_s > 0.0:                                         # (tests, d7c) one limit for both
			if float(live[mid].idle) >= test_idle_s: _despawn(mid, true, "idle %.0f s (not held)" % test_idle_s)
			continue
		# (magrule-1124) THE LOST-AMMO RULE: loaded + loose 20 s ⇒ home = back into the drawer's pouch (refunded); empty + loose 60 s ⇒ deleted
		match AmmoPools.lost_verdict(_rounds_of(m), float(live[mid].idle), lost_k):
			"home": _despawn(mid, true, "lost: loose %.0f s, back to the pouch" % (AmmoPools.LOST_RETURN_S * lost_k))
			"delete": _despawn(mid, true, "lost: EMPTY, loose %.0f s, deleted" % (AmmoPools.LOST_EMPTY_S * lost_k))

func _held_server(m) -> bool:
	if m.is_picked_up() or bool(m.get("desktop_held")) or int(m.get("bot_hands") if m.get("bot_hands") != null else 0) > 0: return true
	var hd = Props.holders.get(str(m.prop_id))
	if hd is Dictionary and not (hd as Dictionary).is_empty(): return true
	if Net.online() and Net.is_server and m.owner_peer != _me():
		var ra = Net._remotes.get(m.owner_peer) if Net.get("_remotes") != null else null
		if ra and not ra._buf.is_empty():
			var row: Array = ra._buf.back()
			var p: Vector3 = (m as Node3D).global_position
			if p.distance_to((row[2] as Transform3D).origin) < HELD_R or p.distance_to((row[3] as Transform3D).origin) < HELD_R: return true
	return false

## ═══ (magrule-1124) LOST + EMPTY PERMANENT AMMO IS DELETED: RETIRE ═══
## The armory's rack mags and the SONIC-1 bench cells are built on EVERY peer at boot (fixed ids; world_reset.gd re-seats them by id),
## so "deleted" = RETIRED: out of the world on every peer — hidden, no collision, ungrabbable (Breaks' broken state, which sockets,
## magwells, grabs, magnets, wind and the prop audit already skip) — until the WORLD RESET brings it back (world_reset.gd step 3 →
## unretire_all; its steps 4–5 put it home / back in its gun). Late joiners get the list (peer_joined). SERVER (offline: me) decides.
var retired := {}                 ## permanent ammo prop id -> true (every peer: what the server retired)
var lost_k := 1.0                 ## (tests) scales LOST_RETURN_S / LOST_EMPTY_S everywhere the rule runs (armory, bench, drawn); 1.0 live
func retire(p, why: String) -> bool:
	if not _authority() or p == null or not is_instance_valid(p) or not ("prop_id" in p): return false
	var id := str(p.prop_id)
	if retired.has(id): return false
	print("[ammo] retire %s (%s)" % [id, why])
	_log({"ev": "retire", "mag": id, "why": why})
	_retire_here(id, true)
	if Net.online() and Net.is_server: _retire_down.rpc(id, true)
	return true

## SERVER (offline: me): every retired prop is back in the world (frozen where it was — the world reset then puts it home / in its gun)
func unretire_all() -> int:
	if not _authority(): return 0
	var n := retired.size()
	for id in retired.keys():
		_retire_here(str(id), false)
		if Net.online() and Net.is_server: _retire_down.rpc(str(id), false)
	return n

@rpc("authority", "reliable")
func _retire_down(id: String, on: bool) -> void:
	if id.length() <= 48: _retire_here(id, on)

func _retire_here(id: String, on: bool) -> void:
	if on: retired[id] = true
	else: retired.erase(id)
	var p = Props._props.get(id)
	if p == null or not is_instance_valid(p): return
	if on:
		if p.has_method("is_picked_up") and p.is_picked_up() and p.has_method("drop"): p.drop()
		Breaks._set_whole(p, false); p.set_meta("retired", true)
	elif p.has_meta("retired"):
		p.remove_meta("retired"); Breaks._set_whole(p, true)

## SERVER (offline: me): the admin WORLD RESET (world_reset.gd 7b, int7bc merge 11-18) — every drawn mag gone (no refund: the
## pools refill anyway), every known player's pools back to START, sent to each. The infinite cheat is left as it is. → drawn mags removed
func world_reset() -> int:
	if not _authority(): return 0
	var n := live.size()
	for mid in live.keys(): _despawn(mid, false, "world reset")
	var ids: Array = P.pools.keys()
	if not ids.has(_me()): ids.append(_me())
	for id in ids: P.reset(int(id)); _send_pools(int(id))
	if Net.firearms:                                     # (guns8e2) every energy gun gets a FULL cell of its size back in its well (the armory's
		for gid in Net.firearms.guns:                    #   magazines come back full the same way) — a reset never leaves a gun with no cell
			var g = Net.firearms.guns[gid]
			if g == null or not is_instance_valid(g) or g.mech == null or not g.mech.is_energy() or not g.has_method("cell_load"): continue
			var sp: Array = g.cell_load(SonicCells.capacity(g.cell_size_of()))
			Net.firearms.cell_set(g, g.cell_size_of(), int(sp[0]), int(sp[1]))
	return n

## SERVER: a drawn mag goes away (refund = its rounds back to whoever drew it)
## (misc8d-1121, Zeke 20:17: "the hip cell appears in my hand, a split second later it DISAPPEARS" — not reproduced in the sim
## headset, offline or online) every removal of a drawn mag/cell now prints WHY on the server, and the client prints when one
## leaves its hand (rig_xr _ammo_track) — the next live session's logs name the cause
func _despawn(mid: String, refund: bool, why := "") -> void:
	print("[ammo] despawn %s (%s)%s" % [mid, why if why != "" else "?", " + refund" if refund else ""])
	var L: Dictionary = live.get(mid, {})
	var m = Props._props.get(mid)
	if refund and not L.is_empty() and int(L.by) > 0 and m and is_instance_valid(m):
		var n := _rounds_of(m)
		var back: int = P.give(int(L.by), str(L.pool), n)
		_log({"ev": "despawn", "mag": mid, "by": int(L.by), "refund": back}); _send_pools(int(L.by))
	else: _log({"ev": "despawn", "mag": mid, "refund": 0})
	live.erase(mid)
	_gone(mid)
	if Net.online() and Net.is_server: _gone_down.rpc(mid)

@rpc("authority", "reliable")
func _gone_down(mid: String) -> void:
	if mid.begins_with("ammo_") and mid.length() <= 32:
		print("[ammo] the server removed %s" % mid)               # (misc8d-1121) the client side of _despawn's reason line
		_gone(mid)

func _gone(mid: String) -> void:
	var m = Props._props.get(mid)
	Props.unregister(mid)
	if m and is_instance_valid(m):
		if m.has_method("is_picked_up") and m.is_picked_up() and m.has_method("drop"): m.drop()
		m.queue_free()

## a drawn SHELL went into a tube (firearm_shell.gd go_home): it's spent — gone, no refund (its round is in the gun now)
func shell_spent(s) -> void:
	if s == null or not is_instance_valid(s): return
	var mid := str(s.prop_id)
	if _authority():
		if live.has(mid):
			live.erase(mid); _gone(mid)
			if Net.online(): _gone_down.rpc(mid)
	else:
		(s as Node3D).visible = false
		_spent_up.rpc_id(1, mid)

@rpc("any_peer", "reliable")
func _spent_up(mid: String) -> void:
	if not Net.is_server or mid.length() > 32: return
	var by := multiplayer.get_remote_sender_id()
	var s = Props._props.get(mid)
	if s == null or not live.has(mid) or str(live[mid].kind) != "shell" or s.owner_peer != by: return _void(_refuse("spent: not your drawn shell"))
	_grant_token(by, s)
	live.erase(mid); _gone(mid); _gone_down.rpc(mid)

## ---------- SHELL TOKENS (SERVER): a pump gun's "load" act must be paid for by a real shell ----------
## firearms.gd used to take any client's "load" (≤ 4/s): with counted shells a modded client could fill its tube from nothing.
## Now a load needs a TOKEN: granted when the SAME player's shell — a drawn one (`_spent_up`) or an armory exhibit
## (`_shell_up`) — reaches the server, owned by them, with the server's copy of it near the load port of a pump gun they hold.
## The client sends that BEFORE its "load" act (both reliable on the one ordered channel). Offline: no tokens (I am the server).
const TOKEN_R := 0.6                ## m: the shell's synced pose vs the gun's load port (the pose stream lags a push)
const TOKEN_MAX := 2
var shell_tokens := {}              ## SERVER: peer -> unspent tokens

func shell_used(s) -> void:         ## (client) an armory shell went into my tube: tell the server first (firearm_shell.go_home)
	if s == null or not is_instance_valid(s) or _authority() or s.has_meta("ammo_drawn"): return
	_shell_up.rpc_id(1, str(s.prop_id))

@rpc("any_peer", "reliable")
func _shell_up(sid: String) -> void:
	if not Net.is_server or sid.length() > 32: return
	var by := multiplayer.get_remote_sender_id()
	if not Net.names.has(by) or not Net._rate_ok(by, "gun"): return
	var s = Props._props.get(sid)
	# (guns8c-1121) ANY loose-round tag firearm_shell.gd knows (a .38 for the revolver/Henry, a 40 mm grenade) — it was "shell_*" only,
	# so online an armory .38 / grenade never earned its load token
	if s == null or not is_instance_valid(s) or not round_tag_ok(str(s.get_meta("plug_tag", ""))) or s.owner_peer != by:
		return _void(_refuse("shell: not your shell"))
	_grant_token(by, s)

static func round_tag_ok(tag: String) -> bool: return (load(SHELL_SCRIPT).KINDS as Dictionary).has(tag)

func _grant_token(by: int, s) -> void:
	for gid in (Net.firearms.guns if Net.firearms else {}):
		var g = Net.firearms.guns[gid]
		if not is_instance_valid(g) or g.owner_peer != by: continue
		var lp = g.load_port.global_position if g.load_port != null else (g.ubgl_breech_world() if g.has_method("ubgl_breech_world") else null)   # (b9rails2) a 40 mm's breech
		if lp == null: continue
		if (s as Node3D).global_position.distance_to(lp) <= TOKEN_R:
			if (s as Node).has_meta("speed_loader"):          # (guns8e2) a speed loader: ONE token worth its rounds (+ its pool, for the refund)
				speed_tokens[by] = {"n": clampi(int(s.get("rounds")), 0, 6), "pool": str(live.get(str(s.prop_id), {}).get("pool", ""))}; return
			shell_tokens[by] = mini(int(shell_tokens.get(by, 0)) + 1, TOKEN_MAX); return
	_refuse("shell: not at a load port of a gun you hold")

## (guns8e2) SPEED LOADER tokens: peer -> {"n": rounds it carried, "pool": "" (an armory loader) | the pool a drawn one came from}
var speed_tokens := {}
func take_speed_token(by: int) -> Dictionary:
	var t: Dictionary = speed_tokens.get(by, {}); speed_tokens.erase(by); return t
## the rounds a DRAWN speed loader didn't load go back to its pool (an armory loader's pool is "": nothing to give back)
func speed_refund_to(by: int, pool: String, n: int) -> void:
	if pool == "" or n <= 0: return
	P.give(by, pool, n); _send_pools(by); _log({"ev": "speed_refund", "by": by, "pool": pool, "n": n})
func speed_refund(s, n: int) -> void:       ## offline / the host's own load: s = the loader (before it goes home / is spent)
	if s == null or not is_instance_valid(s) or n <= 0: return
	var L: Dictionary = live.get(str(s.prop_id), {})
	if not L.is_empty(): speed_refund_to(int(L.by), str(L.pool), n)

## firearms.gd's "load" act: spend a token → true (offline / the server's own loads never ask)
func take_shell_token(by: int) -> bool:
	var n := int(shell_tokens.get(by, 0))
	if n <= 0: return false
	shell_tokens[by] = n - 1
	return true

## ---------- helpers ----------
## (guns8c-1121) a drawn ROUND's type is its own tag (round_38 / grenade_40 / shell_12ga) — a late joiner was sent "shell_12ga" for every one
func _type_of(m) -> String:
	if m.get("CELL_MAX") != null: return str(m.get("kind"))          # (kick8c-1121) a cell: its size
	if m.get("mag_type") != null: return str(m.get("mag_type"))
	return str(m.get("tag_kind")) if m.get("tag_kind") != null else "shell_12ga"
func _rounds_of(m) -> int:
	if m.get("CELL_MAX") != null: return int(m.get("charges"))       # (kick8c-1121) a cell counts CHARGES (its pool's unit)
	return int(m.get("rounds")) if m.get("rounds") != null else 1
func _pool_of(m) -> String:
	if live.has(str(m.prop_id)): return str(live[str(m.prop_id)].pool)
	return str(_mag_pool.get(_type_of(m), "l"))
func _set_rounds(m, n: int) -> void:
	if m.get("CELL_MAX") != null:                                      # (kick8c-1121) a cell's charges to every peer
		m.set_charges(n)
		if Net.online() and Net.is_server: _cell_down.rpc(str(m.prop_id), n)
		return
	if m.has_method("set_rounds"): m.set_rounds(n)
	if Net.firearms and Net.firearms.has_method("mag_rounds_changed"): Net.firearms.mag_rounds_changed(m)

func state() -> Dictionary:
	var lv := {}
	for mid in live:
		var m = Props._props.get(mid)
		lv[mid] = {"by": live[mid].by, "pool": live[mid].pool, "kind": live[mid].kind, "idle": snappedf(float(live[mid].idle), 0.01),
			"rounds": _rounds_of(m) if m and is_instance_valid(m) else -1, "owner": m.owner_peer if m and is_instance_valid(m) else -1}
	var known: Array = []
	var cells := {}                  ## (kick8c-1121, tests) THIS peer's copy of every drawn cell: {kind, charges}
	for k in Props._props:
		if not str(k).begins_with("ammo_"): continue
		known.append(str(k))
		var pc = Props._props[k]
		if pc and is_instance_valid(pc) and pc.get("CELL_MAX") != null: cells[str(k)] = {"kind": str(pc.get("kind")), "charges": int(pc.get("charges"))}
	var crates: Array = []
	for cr in get_tree().get_nodes_in_group("ammo_crate"): crates.append(cr.state())
	return {"mine": mine, "inf": my_inf, "known": known, "crates": crates, "admin": Net.is_admin, "pools": P.pools.duplicate(true), "infinite": P.infinite.keys(), "live": lv,
		"refused": refused.slice(-10), "log": log_.slice(-20), "last_refusal": last_refusal, "last_cue": last_cue, "cues": cues, "cell_inserts": cell_inserts, "cells": cells}

## ---------- SOUNDS (d7b-sounds-1115, list: 7B — assets/sfx/real_1115, ASSETS.md there) ----------
## the hip pouch had none: its flap (velcro) + the mag drawn out / pouched back · the crate pad's "box added" rattle
## (ammo_crate.gd calls sfx("box", pad)). Every peer hears a DRAW (_create runs everywhere); a pouch + a box are heard by the one
## doing it (no new RPC). Quiet, small: 1 m unit, ≤ 8 m. Headless: nothing plays, sfx_log records what would (tests).
const SFX_FILES := {"pouch_flap": ["res://assets/sfx/real_1115/velcro_pouch_open.ogg", -16.0],
	"mag_pouch": ["res://assets/sfx/real_1115/mag_pouch.ogg", -12.0], "box": ["res://assets/sfx/real_1115/ammo_box.ogg", -12.0]}
var sfx_log: Array = []           ## (tests) [[name, file], …] last 32
func sfx(nm: String, at: Vector3) -> void:
	if not SFX_FILES.has(nm) or not at.is_finite(): return
	var d: Array = SFX_FILES[nm]
	sfx_log.append([nm, d[0]]); if sfx_log.size() > 32: sfx_log.pop_front()
	if DisplayServer.get_name() == "headless" or Net.world == null: return
	var p := AudioStreamPlayer3D.new(); p.stream = load(str(d[0])); p.volume_db = float(d[1]); p.unit_size = 1.0; p.max_distance = 8.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"; p.pitch_scale = randf_range(0.95, 1.05)
	p.top_level = true; (Net.world as Node).add_child(p); p.global_position = at; p.play()
	get_tree().create_timer(p.stream.get_length() + 0.2 if p.stream else 1.0).timeout.connect(p.queue_free)
