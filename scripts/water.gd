extends Node
## Water — autoload. Liquid volumes across the network (research §1: sync VOLUMES, never particles).
##  · the peer that simulates a pouring container calls transfer(src, dst, dV) every tick; offline/server apply it at
##    once, a client applies it locally (so it looks instant) and batches the same moves to the server ~10 Hz
##  · the server clamps (can't pour what isn't there), applies, and broadcasts volumes (+colour) of what changed
##  · late joiners get every volume in a snapshot
##  · (10-27) a row carries the DYE + CONCENTRATION (liquid.gd: Beer–Lambert colour mixing), not just a colour
##  · (10-27) POOLS (water_tub.gd, the fountain basin — group "water_body"): surface_at(p) says whether a point is over one +
##    its surface height; a vessel dunked in one fills from / drains into it through exchange() (the pool is "@pool": an
##    endless source of clear water — a tub's level doesn't measurably move for a glassful)
##  · (10-27) PUDDLES (puddles.gd, my child `puddles`): where a stream lands on a table or the floor
var _pending := {}         # "src|dst" -> dV  (client → server batch)
var _changed := {}         # id -> true      (server → clients)
var _t := 0.0
var puddles: Node

class PoolSrc:
	var id := "@pool"
	var infinite := true
	var volume := 1.0
	var dye := Color(0.55, 0.78, 0.95, 0.5)
	var conc := 0.0
	var prop = null
var POOL := PoolSrc.new()

func _ready() -> void:
	puddles = Node3D.new(); puddles.set_script(load("res://scripts/puddles.gd")); puddles.name = "Puddles"
	add_child(puddles)

func _by_id(id: String):
	if id == "@pool": return POOL
	for c in get_tree().get_nodes_in_group("liquid"):
		if c.id == id: return c
	return null

## the surface height of the pool under/around point p, NAN when p isn't over one (or is far above it)
func surface_at(p: Vector3) -> float:
	for b in get_tree().get_nodes_in_group("water_body"):
		var sy: float = b.surface_y()
		if p.y < sy + 0.6 and p.y > b.global_position.y - 0.05 and b._inside_xz(b.to_local(p), 0.0): return sy
	return NAN

## a dunked vessel and its pool: dv > 0 fills it from the pool (clear water), dv < 0 lets it out into the pool
func exchange(lq, dv: float) -> void:
	if dv > 0.0: transfer(POOL, lq, dv)
	elif dv < 0.0: transfer(lq, null, -dv)

func transfer(src, dst, dv: float) -> void:
	var moved := _apply(src, dst, dv)
	if moved <= 0.0: return
	if Net.online() and not Net.is_server:
		var k: String = src.id + "|" + (dst.id if dst else "")
		_pending[k] = float(_pending.get(k, 0.0)) + moved
	elif Net.online():
		_changed[src.id] = true
		if dst: _changed[dst.id] = true

func _apply(src, dst, dv: float) -> float:
	var moved: float = dv if src.infinite else min(dv, src.volume)
	if moved <= 0.0: return 0.0
	if not src.infinite: src.volume -= moved
	if dst and not dst.infinite:
		var room: float = max(dst.capacity() * 1.05 - dst.volume, 0.0)     # overflow just spills (its own pour handles it)
		var add: float = min(moved, room)
		if add > 0.0: dst.mix_in(add, src.dye, src.conc)          # volume-weighted dye amount, Beer–Lambert look (liquid.gd)
	return moved

func _physics_process(delta: float) -> void:
	if not Net.online(): return
	_t += delta
	if _t < 0.1: return
	_t = 0.0
	if not Net.is_server and not _pending.is_empty():
		var rows := []
		for k in _pending: rows.append([k.get_slice("|", 0), k.get_slice("|", 1), _pending[k]])
		_pending.clear()
		_moves_up.rpc_id(1, rows)
	if Net.is_server and not _changed.is_empty():
		var rows := []
		for id in _changed:
			var c = _by_id(id)
			if c and c != POOL: rows.append([id, c.volume, c.dye, c.conc])
		_changed.clear()
		_volumes_down.rpc(rows)

@rpc("any_peer", "unreliable_ordered")
func _moves_up(rows: Array) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "water") or rows.size() > 16: return
	for r in rows:
		if not (r is Array and r.size() == 3 and r[0] is String and r[1] is String and (r[2] is float)): continue
		var src = _by_id(r[0]); var dst = _by_id(r[1]) if r[1] != "" else null
		if src == null or not is_finite(r[2]) or r[2] <= 0.0 or r[2] > 0.002: continue
		if src.prop and src.prop.owner_peer != who: continue                # only the one holding it pours it
		if src == POOL:                                                     # a pool fill: only into their own vessel, and only
			if dst == null or (dst.prop and dst.prop.owner_peer != who): continue   # one the server ALSO sees dunked (last 1 s)
			if Time.get_ticks_msec() / 1000.0 - float(dst._imm_t) > 1.0: continue
		_apply(src, dst, r[2])
		_changed[src.id] = true
		if dst: _changed[dst.id] = true

@rpc("authority", "unreliable_ordered")
func _volumes_down(rows: Array) -> void:
	for r in rows:
		var c = _by_id(r[0])
		if c == null: continue
		if c.is_mine() and Net.online() and not Net.is_server and (c.pouring > 0.0 or c.immersed): continue   # mine, mid-pour/fill: trust my own
		if r.size() >= 4: c.set_mix(r[1], r[2], r[3])

func send_all_to(peer: int) -> void:
	var rows := []
	for c in get_tree().get_nodes_in_group("liquid"): rows.append([c.id, c.volume, c.dye, c.conc])
	_volumes_snapshot.rpc_id(peer, rows)

@rpc("authority", "reliable")
func _volumes_snapshot(rows: Array) -> void:                  # the late-joiner copy must arrive (reliable)
	for r in rows:
		var c = _by_id(r[0])
		if c and r.size() >= 4: c.set_mix(r[1], r[2], r[3])
