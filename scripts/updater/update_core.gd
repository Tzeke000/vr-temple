## THE UPDATER'S PURE HALF (updater-1107) — no nodes, no network: open + verify a signed manifest, policy, plan, chunk decode,
## the swap plan the stub reads. Reference = harness tools/lumen_update/{manifest,client}.py (same rules, same formats:
## harness tools/lumen_update/FORMAT.md). Use as: const UpdateCore := preload("res://scripts/updater/update_core.gd")
## ★ ORDER IS THE SECURITY: the signature is checked on the BYTES before any JSON is parsed; policy runs on the parsed result;
##   every chunk is checked against its signed id and every assembled file against its signed sha256 before any swap.
extends RefCounted

const Keys := preload("res://scripts/updater/update_keys.gd")
const Brand := preload("res://scripts/brand.gd")

const MAGIC := "LUMEN-MANIFEST-1\n"
const SCHEMA := 1
const MAX_ENVELOPE := 8 << 20          ## a manifest bigger than this is refused unread (endless-data attack)
const MAX_CHUNK := 4 << 20             ## one chunk's signed size can't exceed this (decompression bomb bound)
const MAX_FILES := 20000
const UPD := "_update"
## never written, moved or deleted by an update — the friend's own files beside the exe (FORMAT.md KEEP)
const KEEP := ["invite.txt", "join.txt", "tunnel.txt", "installed.json", "Uninstall.exe"]
const KEEP_PREFIX := ["MyAvatars/", "tools/wg_", "_update/"]

## ── THE FROZEN LANE (wire format of the updater connection — NEVER change an op; a new feature = a new op number) ──
## Every lane packet rides SceneMultiplayer's AUTH step (send_auth), so the engine itself guarantees an updater peer can
## call no RPC, gets no spawn and no world state. packet = "LUP1" + op (1 byte) + payload.
const LANE_MAGIC := "LUP1"
const OP_HELLO := 0x00          ## c→s  utf8 JSON {"code","name","seq","version","proto":1}
const OP_GET_MANIFEST := 0x01   ## c→s  u32 offset
const OP_GET_PART := 0x02       ## c→s  32-byte chunk id + u32 part
const OP_BYE := 0x03            ## c→s
const OP_WHO := 0x04            ## c→s  utf8 JSON {"code","proto":1} — who's online (presence-1128), one ask per connection
const OP_WELCOME := 0x80        ## s→c  utf8 JSON {"seq","version","size"} (size = manifest envelope bytes)
const OP_MANIFEST := 0x81       ## s→c  u32 total + u32 offset + bytes (≤ PART)
const OP_PART := 0x82           ## s→c  32-byte id + u32 part + u32 nparts + bytes (≤ PART)
const OP_ONLINE := 0x83         ## s→c  utf8 JSON {"you","now","players":[{"name","since","where"}]} (then the server drops the peer)
const OP_ERROR := 0xFF          ## s→c  utf8 reason (then the server drops the peer)
const PART := 16384             ## bytes per lane data packet (avatar_share's number)
const LANE_PROTO := 1

static func lane_packet(op: int, payload := PackedByteArray()) -> PackedByteArray:
	var b := LANE_MAGIC.to_ascii_buffer()
	b.append(op)
	b.append_array(payload)
	return b

static func is_lane(b: PackedByteArray) -> bool:
	return b.size() >= 5 and b[0] == 0x4C and b[1] == 0x55 and b[2] == 0x50 and b[3] == 0x31

static func u32(v: int) -> PackedByteArray:
	var b := PackedByteArray(); b.resize(4); b.encode_u32(0, v); return b

## ---------------------------------------------------------------- keys
## the trusted public keys: the committed pair (update_keys.gd). Tests may override with --update-keys=FILE (a file of one or
## more PEM blocks) — ONLY while the committed keys are not the release keys (a friend's build can't be pointed elsewhere).
static var test_pems: Array = []      ## unit tests set this (honoured only while the keys aren't the release keys)
static func trusted_pems() -> Array:
	if not test_pems.is_empty() and Keys.STATUS != "release": return test_pems
	var over := _arg("update-keys")
	if over != "" and Keys.STATUS != "release":
		return split_pems(FileAccess.get_file_as_string(over))
	return [Keys.RELEASE_PEM, Keys.RECOVERY_PEM]

static func split_pems(s: String) -> Array:
	var out := []
	var i := s.find("-----BEGIN PUBLIC KEY-----")
	while i >= 0:
		var e := s.find("-----END PUBLIC KEY-----", i)
		if e < 0: break
		out.append(s.substr(i, e + 24 - i))
		i = s.find("-----BEGIN PUBLIC KEY-----", e)
	return out

## a test-only switch (--update-yes, --update-keys) is honoured only while the build trusts non-release keys
static func test_switches_allowed() -> bool:
	return Keys.STATUS != "release"

## key id = first 16 hex of sha256(DER SubjectPublicKeyInfo) — the PEM body IS that DER (same as manifest.py key_id)
static func key_id(pem: String) -> String:
	var body := ""
	for line in pem.strip_edges().split("\n"):
		if not line.begins_with("-----"): body += line.strip_edges()
	var der := Marshalls.base64_to_raw(body)
	return sha256_bytes(der).left(16)

## ---------------------------------------------------------------- envelope
## → {"manifest": Dictionary, "key_id": String} or {"error": String}. Signature on the bytes FIRST, JSON after.
static func open_envelope(blob: PackedByteArray, pems: Array) -> Dictionary:
	var magic := MAGIC.to_ascii_buffer()
	if blob.size() > MAX_ENVELOPE or blob.size() < magic.size() or blob.slice(0, magic.size()) != magic:
		return {"error": "not a LUMEN manifest"}
	var rest := blob.slice(magic.size())
	var nl := rest.find(10)
	if nl <= 0 or nl > 200:
		return {"error": "truncated manifest"}
	var sig_txt := rest.slice(0, nl).get_string_from_ascii()
	var re := RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")
	if not re.search(sig_txt):
		return {"error": "bad signature encoding"}
	var sig := Marshalls.base64_to_raw(sig_txt)
	var body := rest.slice(nl + 1)
	var digest := sha256_raw(body)
	var crypto := Crypto.new()
	for pem in pems:
		var key := CryptoKey.new()
		if key.load_from_string(str(pem), true) != OK: continue
		if not crypto.verify(HashingContext.HASH_SHA256, digest, sig, key): continue
		for c in body:                                  # canonical JSON is pure ASCII
			if c > 127: return {"error": "manifest body is not ASCII"}
		var m = JSON.parse_string(body.get_string_from_ascii())   # parsed ONLY after the signature checked out
		if not (m is Dictionary): return {"error": "manifest body is not an object"}
		if str(m.get("key_id", "")) != key_id(str(pem)): return {"error": "key_id does not match the key that signed it"}
		return {"manifest": m, "key_id": key_id(str(pem))}
	return {"error": "manifest signature is not valid for any trusted key"}

## ---------------------------------------------------------------- policy
static func safe_path(p: String) -> bool:
	if p == "" or p.length() > 400 or p.begins_with("/") or p.contains("\\") or p.contains(":"): return false
	for i in p.length():
		var c := p.unicode_at(i)
		if c < 32 or c == 127 or "<>\"|?*".contains(p[i]): return false
	for part in p.split("/"):
		if part == "" or part == "." or part == ".." or part.rstrip(" .") != part: return false
	if p in KEEP: return false
	for k in KEEP_PREFIX:
		if p.begins_with(k): return false
	return true

## "2027-11-07T15:00:00Z" → unix seconds (−1 if malformed)
static func iso_unix(s: String) -> int:
	var re := RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$")
	if not re.search(s): return -1
	return int(Time.get_unix_time_from_datetime_string(s.trim_suffix("Z")))

## → {"status": "update" | "current"} or {"error"}. installed_seq = the seq of the verified installed.json (0 = none).
static func check_policy(m: Dictionary, installed_seq: int, channel := "stable", now_unix := -1) -> Dictionary:
	if now_unix < 0: now_unix = int(Time.get_unix_time_from_system())
	if not (m.get("schema") is float or m.get("schema") is int) or int(m.schema) != SCHEMA:
		return {"error": "unknown manifest schema"}
	if str(m.get("product", "")) != Brand.NAME or str(m.get("channel", "")) != channel:
		return {"error": "manifest is for another product/channel"}
	var exp := iso_unix(str(m.get("expires", "")))
	if exp < 0 or exp < now_unix:
		return {"error": "manifest expired (can't verify updates)"}
	if not (m.get("seq") is float or m.get("seq") is int): return {"error": "bad seq"}
	var seq := int(m.seq)
	if seq < installed_seq:
		return {"error": "rollback refused: manifest seq %d < installed %d" % [seq, installed_seq]}
	if not (m.get("files") is Array) or m.files.size() > MAX_FILES: return {"error": "bad file list"}
	if not (str(m.get("codec", "")) in ["zlib", "raw"]): return {"error": "unknown codec"}
	var seen := {}
	var hexre := RegEx.create_from_string("^[0-9a-f]{64}$")
	for f in m.files:
		if not (f is Dictionary): return {"error": "bad file entry"}
		var p := str(f.get("path", ""))
		if not safe_path(p) or seen.has(p.to_lower()):
			return {"error": "unsafe or duplicate path in manifest: %s" % p.c_escape()}
		seen[p.to_lower()] = true
		if not hexre.search(str(f.get("sha256", ""))) or not (f.get("chunks") is Array): return {"error": "bad file entry %s" % p}
		var total := 0
		for c in f.chunks:
			if not (c is Dictionary) or not hexre.search(str(c.get("id", ""))): return {"error": "bad chunk entry in %s" % p}
			var sz := int(c.get("size", -1))
			if sz < 0 or sz > MAX_CHUNK or int(c.get("csize", 0)) < 0 or int(c.get("csize", 0)) > MAX_CHUNK + 4096:
				return {"error": "bad chunk size in %s" % p}
			total += sz
		if total != int(f.get("size", -1)): return {"error": "chunk sizes do not add up for %s" % p}
	if not seen.has(str(m.get("launch", "")).to_lower()): return {"error": "launch target missing"}
	return {"status": "current" if seq == installed_seq else "update"}

## ---------------------------------------------------------------- hashing / chunks
static func sha256_raw(b: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if b.size() > 0: h.update(b)
	return h.finish()

static func sha256_bytes(b: PackedByteArray) -> String:
	return sha256_raw(b).hex_encode()

## sha256 of a whole file on disk ("" if unreadable)
static func sha256_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		h.update(f.get_buffer(1 << 20))
	return h.finish().hex_encode()

## decompress a chunk body (bounded by its SIGNED size) and check it against its id → {"ok": bool, "data"}
static func decode_chunk(body: PackedByteArray, id: String, size: int, codec := "zlib") -> Dictionary:
	if size < 0 or size > MAX_CHUNK: return {"ok": false}
	var data := PackedByteArray()
	if codec == "raw": data = body
	elif size > 0: data = body.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if data.size() != size or sha256_bytes(data) != id: return {"ok": false}
	return {"ok": true, "data": data}

## read `size` bytes at `off` of a local file; the bytes count only if they hash to `id` (never assumed good)
static func read_local_chunk(path: String, off: int, size: int, id: String) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < off + size: return PackedByteArray()
	f.seek(off)
	var d := f.get_buffer(size)
	return d if d.size() == size and sha256_bytes(d) == id else PackedByteArray()

## id → [path, offset, size] for every chunk of the INSTALLED release
static func local_chunks(cur: Dictionary) -> Dictionary:
	var out := {}
	for f in cur.get("files", []):
		var off := 0
		for c in f.chunks:
			if not out.has(c.id): out[c.id] = [str(f.path), off, int(c.size)]
			off += int(c.size)
	return out

## the files that differ from what's installed + which paths go away. (Chunk needs are decided by the stager, which
## re-hashes local chunks a few per frame.)
static func diff(install: String, m: Dictionary, cur: Dictionary) -> Dictionary:
	var cur_files := {}
	for f in cur.get("files", []): cur_files[str(f.path)] = f
	var changed := []
	var new_paths := {}
	for f in m.files:
		new_paths[str(f.path)] = true
		var old = cur_files.get(str(f.path))
		if old == null or str(old.sha256) != str(f.sha256) or not FileAccess.file_exists(install.path_join(str(f.path))):
			changed.append(f)
	var removed := []
	for p in cur_files:
		if not new_paths.has(p): removed.append(p)
	removed.sort()
	return {"changed": changed, "removed": removed}

## ---------------------------------------------------------------- files
static func write_atomic(path: String, data: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return false
	f.store_buffer(data)
	f.flush()
	f.close()
	if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp, path) == OK

static func rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): DirAccess.remove_absolute(path.path_join(f))
	for sub in d.get_directories(): rm_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)

## the swap plan the stub follows (FORMAT.md) — written LAST, atomically: its presence = staging is complete
static func swap_plan_text(m: Dictionary, d: Dictionary) -> String:
	var lines := PackedStringArray(["LUMEN-SWAP-1", "seq %d" % int(m.seq), "version %s" % str(m.version).replace("\n", " "),
		"launch %s" % str(m.launch)])
	for f in d.changed: lines.append("change %s %s" % [str(f.sha256), str(f.path)])
	for p in d.removed: lines.append("remove %s" % p)
	lines.append("end")
	return "\n".join(lines) + "\n"

## the installed release: installed.json beside the exe, re-verified on every read → {"manifest"} | {"error"} | {} (none)
static func read_installed(install: String, pems: Array) -> Dictionary:
	var p := install.path_join("installed.json")
	if not FileAccess.file_exists(p): return {}
	return open_envelope(FileAccess.get_file_as_bytes(p), pems)

static func _arg(name_: String) -> String:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a == "--" + name_: return "1"
		if a.begins_with("--" + name_ + "="): return a.split("=", true, 1)[1]
	return ""
