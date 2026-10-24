extends Node
## Slimes — autoload. Slime blobs across the network (like Props, but particles): the toucher owns + simulates a blob
## and streams its particles (20 Hz); when it has settled it goes back to the server. Splits (tears) are broadcast so
## every peer splits the same blob the same way, and late joiners get every blob.
var _blobs := {}               # id -> slime node

func _ready() -> void:
	pass

func spawn(parent: Node, id: String, kind: String, at: Vector3, pts := PackedVector3Array()) -> Node3D:
	var s := Node3D.new(); s.set_script(load("res://scripts/slime.gd"))
	s.setup(id, kind, at, pts)
	parent.add_child(s); _blobs[id] = s
	return s

func _parent() -> Node:
	return Net.world.get_node_or_null("SlimeTray") if Net.world else null

## a local grab: I simulate it now (optimistic; the server may give it to someone else who got there first)
func take(s) -> void:
	if not Net.online() or s.owner_peer == Props.my_id(): return
	if Net.is_server: s.owner_peer = 1; return
	s.owner_peer = Props.my_id()
	_own_up.rpc_id(1, s.blob_id)

func stream(s) -> void:
	if Net.is_server: _state_down.rpc(s.blob_id, s.x)
	else: _state_up.rpc_id(1, s.blob_id, s.x)

func settled(s) -> void:
	if Net.online() and not Net.is_server and s.owner_peer == Props.my_id():
		_state_up.rpc_id(1, s.blob_id, s.x); _give_back.rpc_id(1, s.blob_id)

## a player left: blobs they were holding / simulating come back to the server
func reclaim_from(peer: int) -> void:
	for id in _blobs:
		var s = _blobs[id]
		if s.owner_peer == peer:
			s.owner_peer = 1; s.handles.clear(); s._awake = 2.0
			_owner_down.rpc(id, 1)

func split(s, mask: PackedByteArray, new_id: String) -> void:
	_apply_split(s.blob_id, mask, new_id)
	if Net.online():
		if Net.is_server: _split_down.rpc(s.blob_id, mask, new_id)
		else: _split_up.rpc_id(1, s.blob_id, mask, new_id)

func _apply_split(id: String, mask: PackedByteArray, new_id: String) -> void:
	var s = _blobs.get(id)
	if s == null or _blobs.has(new_id) or mask.size() != s.x.size(): return
	var keep := PackedVector3Array(); var go := PackedVector3Array()
	var remap := {}
	for i in s.x.size():
		if mask[i] == 1: go.append(s.x[i])
		else: remap[i] = keep.size(); keep.append(s.x[i])
	var b := spawn(s.get_parent(), new_id, s.kind, Vector3.ZERO, go)
	b.owner_peer = s.owner_peer
	# hands holding particles that left go with the new blob
	for hid in s.handles.keys():
		var h: Dictionary = s.handles[hid]
		var mine_idx := PackedInt32Array(); var mine_off := PackedVector3Array()
		var their := 0
		for k in h.idx.size():
			if remap.has(h.idx[k]): mine_idx.append(remap[h.idx[k]]); mine_off.append(h.off[k])
			else: their += 1
		if their > mine_idx.size():
			s.handles.erase(hid); b.grab(hid, h.pos)
		else:
			h.idx = mine_idx; h.off = mine_off
	s.x = keep; s.v = PackedVector3Array(); s.v.resize(keep.size()); s._reset_rest(); s._net_target = keep.duplicate()
	print("[slime] %s tore → %s (%d + %d)" % [id, new_id, keep.size(), go.size()])

# ---------- RPCs ----------
@rpc("any_peer", "reliable")
func _own_up(id: String) -> void:
	if not Net.is_server or not _blobs.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "action"): return
	var s = _blobs[id]
	if s.owner_peer == 1 or s.owner_peer == who or not Net.names.has(s.owner_peer):
		s.owner_peer = who
	_owner_down.rpc(id, s.owner_peer)

@rpc("authority", "reliable")
func _owner_down(id: String, peer: int) -> void:
	if _blobs.has(id):
		var s = _blobs[id]
		if peer != Props.my_id(): s.handles.clear()           # lost it to someone else
		s.owner_peer = peer

@rpc("any_peer", "reliable")
func _give_back(id: String) -> void:
	if not Net.is_server or not _blobs.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if _blobs[id].owner_peer == who: _blobs[id].owner_peer = 1; _owner_down.rpc(id, 1)

@rpc("any_peer", "unreliable_ordered")
func _state_up(id: String, pts: PackedVector3Array) -> void:
	if not Net.is_server or not _blobs.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var s = _blobs[id]
	if s.owner_peer != who or pts.size() != s.x.size() or not Net._rate_ok(who, "slime"): return
	for p in pts: if not p.is_finite() or p.distance_to(s.x[0]) > 3.0: return
	s._net_target = pts; s.x = pts.duplicate()
	for other in Net.names.keys(): if other != who: _state_down.rpc_id(other, id, pts)

@rpc("authority", "unreliable_ordered")
func _state_down(id: String, pts: PackedVector3Array) -> void:
	var s = _blobs.get(id)
	if s == null or s.is_mine() or pts.size() != s.x.size(): return
	s._net_target = pts

@rpc("any_peer", "reliable")
func _split_up(id: String, mask: PackedByteArray, new_id: String) -> void:
	if not Net.is_server or not _blobs.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if _blobs[id].owner_peer != who or _blobs.size() > 40 or not new_id.begins_with(id + "."): return
	_apply_split(id, mask, new_id)
	for other in Net.names.keys(): if other != who: _split_down.rpc_id(other, id, mask, new_id)

@rpc("authority", "reliable")
func _split_down(id: String, mask: PackedByteArray, new_id: String) -> void:
	_apply_split(id, mask, new_id)

## late joiner: every blob that exists now (torn pieces too) with its particles
func send_all_to(peer: int) -> void:
	var rows := []
	for id in _blobs: rows.append([id, _blobs[id].kind, _blobs[id].x])
	_all_down.rpc_id(peer, rows)

@rpc("authority", "reliable")
func _all_down(rows: Array) -> void:
	for r in rows:
		if _blobs.has(r[0]):
			var s = _blobs[r[0]]
			s.x = r[2]; s.v = PackedVector3Array(); s.v.resize(r[2].size()); s._net_target = r[2].duplicate()
			if s.q.size() != r[2].size(): s._reset_rest()          # it was torn before I joined
		elif _parent():
			spawn(_parent(), r[0], r[1], Vector3.ZERO, r[2])

func reset_rpc() -> void:
	_reset_down.rpc()

@rpc("authority", "reliable")
func _reset_down() -> void:
	var t = _parent()
	if t: t._reset_local()

## RESET (authority): the torn pieces go, the originals come back whole
func reset_all(tray: Node3D, homes: Dictionary) -> void:
	for id in _blobs.keys():
		if not homes.has(id): _blobs[id].queue_free(); _blobs.erase(id)
	for id in homes:
		var s = _blobs.get(id)
		if s: s.setup(id, s.kind, tray.to_global(homes[id])); s.owner_peer = 1; s.handles.clear(); s._awake = 2.0
