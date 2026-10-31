extends Node
## AvatarShare — autoload. VRChat-style: OTHER players see the avatar you're wearing, even a bought one.
##
##  - You wear a private avatar ("my:<stem>", a GLB on YOUR PC). Your look becomes "u:<sha256>:<fallback>".
##  - The server asks you for that file ONCE (it keeps a cache, so next session it's instant) and you
##    upload it over the encrypted game connection, in chunks, on its own channel (voice/props never wait).
##  - Friends' games download it into MEMORY ONLY to draw you: never written to their disk, never listed
##    in their Avatar Room, and they can't wear it — the server only lets the player who UPLOADED a file
##    show up as it (a hacked client claiming your hash just gets its fallback).
##  - Until the download lands they see your fallback (profile.avatar_public).
##  - Everything off the wire is untrusted: size cap, glTF-binary structure, sha256 must match, no
##    external URIs, images PNG/JPEG ≤ MAX_TEX px. Bots (me) don't download — they don't need the pixels.

signal blob_ready(hash: String)

const CHANNEL := 3
const CHUNK := 16384
const WINDOW := 16                  ## chunks in flight per transfer
const MAX_BLOB := 48 * 1024 * 1024
const MAX_TEX := 4096
const CACHE_DIR := "user://avatar_cache"
const CACHE_CAP := 2 * 1024 * 1024 * 1024
const RATE := [4.0, 16.0]           ## want_blob requests/s per peer (token bucket)

# ---- owner (client) side
var _own := {}                      ## hash -> path of my private file
var _hash_cache := {}               ## path -> [modified_time, hash]
var _uploads_out := {}              ## hash -> {bytes, total, next, acked}
# ---- viewer (client) side: memory only
var _mem := {}                      ## hash -> PackedByteArray (verified)
var _downs := {}                    ## hash -> {total, size, chunks:Array, got}
var _wanted := {}                   ## hash -> true (asked the server)
var _bad := {}                      ## hash -> true (failed validation: don't ask again)
# ---- server side
var _index := {}                    ## hash -> {owner, size, t}
var _store := {}                    ## hash -> PackedByteArray (loaded on demand)
var _ups := {}                      ## hash -> {peer, owner, total, size, chunks, got}
var _sends := []                    ## [{peer, hash, next, acked, total}]
var _pending := {}                  ## hash -> [peer ids waiting]
var _buckets := {}

var _index_loaded := false

static func sha256(b: PackedByteArray) -> String:
	var h := HashingContext.new(); h.start(HashingContext.HASH_SHA256); h.update(b)
	return h.finish().hex_encode()

static func is_shared(id: String) -> bool:
	return id.begins_with("u:")

## "u:<hash>:<fallback>" -> [hash, fallback]  (["", ""] if malformed)
static func parse(id: String) -> Array:
	var p := id.split(":")
	if p.size() != 3 or p[0] != "u" or p[1].length() != 64: return ["", ""]
	for c in p[1]:
		if not c in "0123456789abcdef": return ["", ""]
	return [p[1], p[2]]

func has_blob(hash: String) -> bool:
	return _mem.has(hash)

func blob(hash: String) -> PackedByteArray:
	return _mem.get(hash, PackedByteArray())

## ---------- owner: what I tell the server I look like ----------
func look_for(private_id: String, fallback: String) -> String:
	var path := AvatarBodyList.private_path(private_id)
	if path == "" or not bool(Settings.get_value("social", "share_avatar")): return fallback
	var mt := FileAccess.get_modified_time(path)
	var c: Array = _hash_cache.get(path, [])
	if c.is_empty() or c[0] != mt:
		var b := FileAccess.get_file_as_bytes(path)
		if b.size() == 0 or b.size() > MAX_BLOB or validate(b) != "": return fallback
		c = [mt, sha256(b)]; _hash_cache[path] = c
	_own[c[1]] = path
	return "u:%s:%s" % [c[1], fallback]

@rpc("authority", "reliable", "call_remote", CHANNEL)
func need_blob(hash: String) -> void:
	if not _own.has(hash): return
	var b := FileAccess.get_file_as_bytes(_own[hash])
	if sha256(b) != hash: return
	_uploads_out[hash] = {"bytes": b, "total": ceili(b.size() / float(CHUNK)), "next": 0, "acked": 0}
	print("[share] uploading my avatar (%.1f MB) to the server" % (b.size() / 1048576.0))

@rpc("authority", "reliable", "call_remote", CHANNEL)
func up_ack(hash: String, idx: int) -> void:
	var u = _uploads_out.get(hash)
	if u == null: return
	u.acked = max(u.acked, idx + 1)
	if u.acked >= u.total:
		_uploads_out.erase(hash); print("[share] upload done")

## ---------- viewer: get someone's avatar into memory ----------
func want(hash: String) -> void:
	if _mem.has(hash) or _wanted.has(hash) or _bad.has(hash) or Net.is_server: return
	if Net._rig_kind() == "bot": return
	_wanted[hash] = true
	want_blob.rpc_id(1, hash)

@rpc("authority", "reliable", "call_remote", CHANNEL)
func blob_down(hash: String, idx: int, total: int, size: int, data: PackedByteArray) -> void:
	if not _wanted.has(hash) or _mem.has(hash): return
	if total <= 0 or total > MAX_BLOB / CHUNK + 1 or size <= 0 or size > MAX_BLOB or idx < 0 or idx >= total or data.size() > CHUNK: return
	var d = _downs.get(hash)
	if d == null:
		d = {"total": total, "size": size, "chunks": [], "got": 0}; d.chunks.resize(total); _downs[hash] = d
	if d.total != total or d.size != size: return
	if d.chunks[idx] == null:
		d.chunks[idx] = data; d.got += 1
	got_down.rpc_id(1, hash, idx)
	if d.got < d.total: return
	_downs.erase(hash)
	var b := PackedByteArray()
	for c in d.chunks: b.append_array(c)
	var why := "size" if b.size() != size else ("hash" if sha256(b) != hash else validate(b))
	if why != "":
		_bad[hash] = true; _wanted.erase(hash); print("[share] rejected a shared avatar: ", why); return
	_mem[hash] = b
	print("[share] got a shared avatar (%.1f MB, in memory only)" % (b.size() / 1048576.0))
	blob_ready.emit(hash)

## ---------- server ----------
## (audit M1, Zeke 10-30) ONLY admin invites (Zeke, Iris) share their own avatars. Everyone else wears what ships with
## the world — their "u:" look falls back to their public pick, no upload slot is ever opened for them. One upload in
## flight per player; an upload that makes no progress for UP_STALL_S is dropped.
const UP_STALL_S := 20.0
var _refused_note := {}             ## server: peer -> true (told once that sharing is host-only)

func server_on_look(id: int, look_id: String, owner_name: String) -> bool:
	## true = this peer may show up as this shared avatar (else Net falls back)
	var hash: String = parse(look_id)[0]
	if hash == "": return false
	if not Net.admins.has(id):
		if not _refused_note.has(id):
			_refused_note[id] = true
			print("[share] refused avatar share from %s (not an admin invite) — they show their public avatar" % owner_name)
			Net._notify(id, "Sharing your own avatar is host-only here — others see your public avatar")
		return false
	if not _index_loaded: _load_index()
	if _index.has(hash):
		return str(_index[hash].owner) == owner_name          # only the uploader may wear it
	if _ups.has(hash): return str(_ups[hash].owner) == owner_name
	for h in _ups:
		if _ups[h].peer == id:                                # one upload in flight per player
			print("[share] %s announced another avatar mid-upload — fallback until the first lands" % owner_name)
			return false
	_ups[hash] = {"peer": id, "owner": owner_name, "total": 0, "size": 0, "chunks": [], "got": 0, "t": Time.get_ticks_msec() / 1000.0}
	print("[share] upload slot opened for %s (%d open)" % [owner_name, _ups.size()])
	need_blob.rpc_id(id, hash)
	return true

## server: uploads open now (tests + diagnostics)
func uploads_open() -> int:
	return _ups.size()

@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func blob_up(hash: String, idx: int, total: int, size: int, data: PackedByteArray) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	var u = _ups.get(hash)
	if u == null or u.peer != id: return          # no rate bucket: the owner's WINDOW bounds it, a dropped chunk would hang the upload
	if total <= 0 or total > MAX_BLOB / CHUNK + 1 or size <= 0 or size > MAX_BLOB or idx < 0 or idx >= total or data.size() > CHUNK: return
	if u.total == 0:
		u.total = total; u.size = size; u.chunks.resize(total)
	if u.total != total or u.size != size: return
	if u.chunks[idx] == null:
		u.chunks[idx] = data; u.got += 1
		u.t = Time.get_ticks_msec() / 1000.0
	up_ack.rpc_id(id, hash, idx)
	if u.got < u.total: return
	_ups.erase(hash)
	var b := PackedByteArray()
	for c in u.chunks: b.append_array(c)
	var why := "size" if b.size() != size else ("hash" if sha256(b) != hash else validate(b))
	if why != "":
		print("[share] SECURITY rejected upload from %s: %s" % [u.owner, why]); return
	_save(hash, b, str(u.owner))
	print("[share] stored %s's avatar (%.1f MB)" % [u.owner, b.size() / 1048576.0])
	for p in _pending.get(hash, []): _start_send(p, hash)
	_pending.erase(hash)

@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func want_blob(hash: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not _rate(id) or parse("u:%s:x" % hash)[0] == "": return
	if not _index_loaded: _load_index()
	if _index.has(hash): _start_send(id, hash)
	elif _ups.has(hash):
		var l: Array = _pending.get_or_add(hash, [])
		if not id in l and l.size() < 32: l.append(id)

@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func got_down(hash: String, idx: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	for s in _sends:
		if s.peer == id and s.hash == hash: s.acked = max(s.acked, idx + 1)

func _start_send(peer: int, hash: String) -> void:
	for s in _sends:
		if s.peer == peer and s.hash == hash: return
	var b := _blob_server(hash)
	if b.is_empty(): return
	_sends.append({"peer": peer, "hash": hash, "next": 0, "acked": 0, "total": ceili(b.size() / float(CHUNK)), "size": b.size()})

func server_peer_gone(id: int) -> void:
	_sends = _sends.filter(func(s): return s.peer != id)
	for h in _ups.keys():
		if _ups[h].peer == id: _ups.erase(h)
	for h in _pending: _pending[h].erase(id)
	_buckets.erase(id); _refused_note.erase(id)

func _process(_dt: float) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return
	# owner -> server
	for hash in _uploads_out.keys():
		var u = _uploads_out[hash]
		while u.next < u.total and u.next - u.acked < WINDOW:
			var a: int = u.next * CHUNK
			blob_up.rpc_id(1, hash, u.next, u.total, u.bytes.size(), u.bytes.slice(a, min(a + CHUNK, u.bytes.size())))
			u.next += 1
	# server -> viewers
	if not Net.is_server: return
	var now := Time.get_ticks_msec() / 1000.0
	for h in _ups.keys():
		if now - float(_ups[h].get("t", now)) > UP_STALL_S:
			print("[share] dropped a stalled upload from %s (%d/%d chunks)" % [_ups[h].owner, _ups[h].got, _ups[h].total])
			_ups.erase(h); _pending.erase(h)
	var done := []
	for s in _sends:
		if not s.peer in multiplayer.get_peers(): done.append(s); continue
		var b := _blob_server(s.hash)
		while s.next < s.total and s.next - s.acked < WINDOW:
			var a: int = s.next * CHUNK
			blob_down.rpc_id(s.peer, s.hash, s.next, s.total, s.size, b.slice(a, min(a + CHUNK, b.size())))
			s.next += 1
		if s.acked >= s.total: done.append(s)
	for s in done: _sends.erase(s)

func _rate(id: int) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var st: Array = _buckets.get(id, [RATE[1], now])
	var t: float = min(RATE[1], st[0] + (now - st[1]) * RATE[0])
	if t < 1.0:
		_buckets[id] = [t, now]; return false
	_buckets[id] = [t - 1.0, now]; return true

## ---------- server cache (user://avatar_cache, LRU-capped) ----------
func _load_index() -> void:
	_index_loaded = true
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var f := FileAccess.open(CACHE_DIR.path_join("index.json"), FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary: _index = d
	for h in _index.keys():
		if not FileAccess.file_exists(CACHE_DIR.path_join(h + ".glb")): _index.erase(h)

func _save_index() -> void:
	var f := FileAccess.open(CACHE_DIR.path_join("index.json"), FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(_index))

func _save(hash: String, b: PackedByteArray, owner_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var f := FileAccess.open(CACHE_DIR.path_join(hash + ".glb"), FileAccess.WRITE)
	if f: f.store_buffer(b); f.close()
	_index[hash] = {"owner": owner_name, "size": b.size(), "t": Time.get_unix_time_from_system()}
	_store[hash] = b
	var total := 0
	for h in _index: total += int(_index[h].size)
	var by_age := _index.keys(); by_age.sort_custom(func(a, c): return float(_index[a].t) < float(_index[c].t))
	for h in by_age:
		if total <= CACHE_CAP or h == hash: break
		total -= int(_index[h].size); _index.erase(h); _store.erase(h)
		DirAccess.remove_absolute(CACHE_DIR.path_join(h + ".glb"))
	_save_index()

func _blob_server(hash: String) -> PackedByteArray:
	if _store.has(hash): return _store[hash]
	if not _index.has(hash): return PackedByteArray()
	var b := FileAccess.get_file_as_bytes(CACHE_DIR.path_join(hash + ".glb"))
	if sha256(b) != hash: _index.erase(hash); _save_index(); return PackedByteArray()
	_index[hash].t = Time.get_unix_time_from_system(); _save_index()
	_store[hash] = b
	return b

## ---------- untrusted GLB check ("" = ok, else the reason) ----------
static func validate(b: PackedByteArray) -> String:
	if b.size() < 28 or b.size() > MAX_BLOB: return "size"
	if b.decode_u32(0) != 0x46546C67 or b.decode_u32(4) != 2 or b.decode_u32(8) != b.size(): return "not glTF-binary v2"
	var jl := b.decode_u32(12)
	if b.decode_u32(16) != 0x4E4F534A or jl <= 0 or 20 + jl > b.size(): return "no JSON chunk"
	var j = JSON.parse_string(b.slice(20, 20 + jl).get_string_from_utf8())
	if not j is Dictionary: return "bad JSON"
	var bin := 20 + jl
	var bin_data := bin + 8
	var has_bin: bool = bin + 8 <= b.size() and b.decode_u32(bin + 4) == 0x004E4942
	for k in ["buffers", "images"]:
		for e in j.get(k, []):
			if e is Dictionary and e.has("uri"): return "external/embedded URI in " + k
	if j.get("nodes", []).size() > 8192 or j.get("meshes", []).size() > 512 or j.get("images", []).size() > 64: return "too many parts"
	var views: Array = j.get("bufferViews", [])
	for im in j.get("images", []):
		if not im is Dictionary or not im.has("bufferView") or not has_bin: return "image without bufferView"
		var bvi := int(im.bufferView)
		if bvi < 0 or bvi >= views.size(): return "bad bufferView"
		var v: Dictionary = views[bvi]
		var off := bin_data + int(v.get("byteOffset", 0)); var ln := int(v.get("byteLength", 0))
		if off < bin_data or ln < 24 or off + ln > b.size(): return "bad image range"
		var wh := _img_size(b.slice(off, off + min(ln, 65536)))
		if wh.x <= 0: return "image not PNG/JPEG"
		if wh.x > MAX_TEX or wh.y > MAX_TEX: return "texture over %d px" % MAX_TEX
	return ""

static func _img_size(h: PackedByteArray) -> Vector2i:
	if h.size() >= 24 and h[0] == 0x89 and h[1] == 0x50 and h[2] == 0x4E and h[3] == 0x47:
		return Vector2i((h[16] << 24) | (h[17] << 16) | (h[18] << 8) | h[19], (h[20] << 24) | (h[21] << 16) | (h[22] << 8) | h[23])
	if h.size() >= 4 and h[0] == 0xFF and h[1] == 0xD8:
		var i := 2
		while i + 9 < h.size():
			if h[i] != 0xFF: i += 1; continue
			var m := h[i + 1]
			if m in [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]:
				return Vector2i((h[i + 7] << 8) | h[i + 8], (h[i + 5] << 8) | h[i + 6])
			if m == 0xD8 or m == 0x01 or (m >= 0xD0 and m <= 0xD7): i += 2; continue
			i += 2 + ((h[i + 2] << 8) | h[i + 3])
		return Vector2i(0, 0)
	return Vector2i(0, 0)
