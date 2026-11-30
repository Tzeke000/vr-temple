extends Node
## THE UPDATER LANE, SERVER HALF (updater-1107) — a child of Net on the temple server. It faces the internet, so:
##  · a lane hello is checked against the INVITES (same rules as a join: valid, not revoked; one updater session per invite)
##    BEFORE anything else, and is accepted from ANY game version (an old client must always be able to update itself)
##  · the peer never leaves SceneMultiplayer's auth step: the engine refuses it every RPC / spawn / world packet
##  · only the 4 frozen ops (update_core.gd); only chunk ids the CURRENT signed manifest names (no file reads by path)
##  · caps: MAX_SESSIONS lanes at once, MAX_QUEUE requests queued per lane (more ⇒ dropped as a flood), a byte budget per
##    lane and in total per second (play traffic first), IDLE_S of silence or MAX_SESSION_S total ⇒ dropped
##  · the store is read-only here (/srv/vrtemple/updates, published + SIGNED on iris-home; this box holds no key). The
##    manifest is re-verified with the game's own trusted keys whenever it changes; an unverifiable store = no updates
##    served and no seq gate (the temple never locks everyone out because of a bad publish).
const Core := preload("res://scripts/updater/update_core.gd")

const MAX_SESSIONS := 4
const MAX_QUEUE := 64
## (updfix-1111) IDLE IS TWO WINDOWS. Before its first piece request a client is READING THE QUESTION ("Update now?") and then
## "preparing" (hashing the files it has: 11–25 s on a slow PC) — a friend may take minutes to click Yes, so a lane that hasn't
## asked for a piece yet gets IDLE_ASK_S. Once it downloads, silence is a dead link: IDLE_S. (It was one 30 s window: the
## 8.5 → 11.1 proof lost 2 of 3 tries to "the temple closed the update lane" while the question was on screen.)
const IDLE_ASK_S := 600.0
const IDLE_S := 60.0
## …and while it decides, KEEPALIVE_S of server silence re-sends its WELCOME (an EXISTING op, same bytes — no wire change):
## every client resets its own 30 s "the update lane went quiet" timer on any lane packet, so an 8.5 client that answers
## after a minute finds its lane alive instead of declaring it dead on the first wait.
const KEEPALIVE_S := 10.0
const PROGRESS_LOG_S := 30.0             ## a downloading lane logs its rate + ENet rtt/throttle this often (the journal is the evidence)
const MAX_SESSION_S := 3600.0            ## (was 2700: ~25 min of download at a slow link + up to IDLE_ASK_S of deciding)
const RATE_PER_LANE := 3 << 20          ## bytes/s one lane may take
const RATE_TOTAL := 6 << 20             ## bytes/s every lane together
const RELOAD_S := 5.0
const DEFAULT_STORE := "/srv/vrtemple/updates"

var net: Node
var store := ""
var channel := "stable"
var envelope := PackedByteArray()
var manifest := {}
var seq := 0                             ## the published release seq (0 = nothing published ⇒ no gate)
var version := ""
var _csize := {}                         ## chunk id → its stored (compressed) size — ONLY the current manifest's
var _stamp := ""
var _reload_t := 0.0
var sessions := {}                       ## peer → {code, t0, last, tx, parts, bytes, welcome, queue: Array, tokens}
var _total_tokens := 0.0
var stats := {"sessions": 0, "bytes": 0, "refused": 0, "who": 0}

## (updfix-1111, TEST builds only) --test-update-stall-after=N: the FIRST lane is served N pieces, then its requests go unanswered
## (both sides silent, like the proof's mid-download stall) — mp/updatemp.py U9 checks the client resumes on its own.
var _stall_left := -1
var _stall_id := 0

func setup(n: Node) -> void:
	net = n
	if Core._arg("test-update-stall-after") != "" and Core.test_switches_allowed(): _stall_left = int(Core._arg("test-update-stall-after"))
	store = Core._arg("update-store")
	if store == "" and net._cfg.has_section_key("updates", "store"): store = str(net._cfg.get_value("updates", "store"))
	if store == "" and DirAccess.dir_exists_absolute(DEFAULT_STORE): store = DEFAULT_STORE
	reload(true)

func reload(force := false) -> void:
	if store == "": return
	var p := store.path_join(channel).path_join("manifest.lumen")
	var stamp := "%d:%d" % [FileAccess.get_modified_time(p), FileAccess.get_size(p) if FileAccess.file_exists(p) else -1] if FileAccess.file_exists(p) else "none"
	if stamp == _stamp and not force: return
	_stamp = stamp
	if stamp == "none":
		if seq != 0: print("[update-serve] the store's manifest is gone — no updates served, seq gate OFF")
		_clear(); return
	var blob := FileAccess.get_file_as_bytes(p)
	var r := Core.open_envelope(blob, Core.trusted_pems())
	if r.has("error"):
		print("[update-serve] ERROR: %s does not verify (%s) — no updates served, seq gate OFF" % [p, r.error]); _clear(); return
	var pol := Core.check_policy(r.manifest, 0, channel)
	if pol.has("error"):
		print("[update-serve] ERROR: the published manifest fails policy (%s) — no updates served, seq gate OFF" % pol.error); _clear(); return
	envelope = blob; manifest = r.manifest; seq = int(r.manifest.seq); version = str(r.manifest.version)
	_csize.clear()
	for f in manifest.files:
		for c in f.chunks: _csize[str(c.id)] = int(c.get("csize", c.size))
	print("[update-serve] serving %s seq %d version %s (%d files, %d chunks) from %s" % [channel, seq, version, manifest.files.size(), _csize.size(), store])

func _clear() -> void:
	envelope = PackedByteArray(); manifest = {}; seq = 0; version = ""; _csize.clear()

## THE SEQ GATE (Zeke decision 1: every release is required). "" = may join; else the refusal reason.
## A client is current if its installed release seq is the published one — or, for builds that never came through the
## installer (Iris's bot, the tower's copy, made by the same deploy), its stamped build version IS the published version.
func gate(h: Dictionary) -> String:
	if seq <= 0: return ""
	var rs = h.get("rs", 0)
	if (rs is int or rs is float) and int(rs) == seq: return ""
	var bv := str(h.get("bv", ""))
	if bv != "" and bv != "dev" and bv == version: return ""
	return "update required: the temple runs %s %s" % [Core.Brand.NAME, version]

func has_session(id: int) -> bool:
	return sessions.has(id)

func on_packet(id: int, data: PackedByteArray) -> void:
	if data.size() > 2048 or not Core.is_lane(data): _drop(id, "bad packet"); return
	var op := data[4]
	var pl := data.slice(5)
	if op == Core.OP_WHO and not sessions.has(id): _who(id, pl); return
	if not sessions.has(id):
		if op != Core.OP_HELLO: _drop(id, "no hello"); return
		_hello(id, pl); return
	var s: Dictionary = sessions[id]
	s.last = _now()
	if op == Core.OP_BYE: _drop(id, "bye", true); return
	if op != Core.OP_GET_MANIFEST and op != Core.OP_GET_PART: _drop(id, "unknown op %d" % op); return
	if s.queue.size() >= MAX_QUEUE: _drop(id, "request flood"); return
	if op == Core.OP_GET_MANIFEST:
		if pl.size() != 4: _drop(id, "bad request"); return
		s.queue.append([op, pl.decode_u32(0)])
	else:
		if pl.size() != 36: _drop(id, "bad request"); return
		var cid := pl.slice(0, 32).hex_encode()
		if not _csize.has(cid): _drop(id, "not a chunk of the current release"); return
		s.parts += 1
		s.queue.append([op, cid, pl.decode_u32(32)])

func _hello(id: int, pl: PackedByteArray) -> void:
	var h = JSON.parse_string(pl.get_string_from_utf8()) if pl.size() <= 1024 else null
	if not (h is Dictionary) or not (h.get("code") is String) or str(h.code).length() > 64:
		_drop(id, "bad request"); return
	if store == "" or seq <= 0: _drop(id, "no update is published on this temple"); return
	var code := str(h.code).strip_edges().to_upper()
	var why: String = net.lane_invite_check(code)
	if why != "": stats.refused += 1; print("[update-serve] refuse lane %d: %s" % [id, why]); _drop(id, why); return
	# (updfix-1111) one session per invite — the NEWEST wins: a client whose link died reconnects at once to resume, and its old
	# lane may not be noticed dead for IDLE_S (a stalled link sends no disconnect). It used to be refused ("already downloading").
	for oid in sessions.keys():
		if sessions[oid].code == code: _drop(oid, "replaced by a newer update connection for this invite")
	if sessions.size() >= MAX_SESSIONS: _drop(id, "the temple is busy updating others — try again in a minute"); return
	var w := JSON.stringify({"seq": seq, "version": version, "size": envelope.size()}).to_utf8_buffer()
	sessions[id] = {"code": code, "t0": _now(), "last": _now(), "tx": _now(), "parts": 0, "bytes": 0, "welcome": w, "queue": [],
		"tokens": float(RATE_PER_LANE) / 4.0}
	stats.sessions += 1
	_lane_throttle(id)
	print("[update-serve] lane %d open (invite %s…, has seq %s → %d)" % [id, code.left(4), str(h.get("seq", "?")), seq])
	_send(id, Core.OP_WELCOME, w)

## (presence-1128) WHO'S ONLINE, for the launcher's Friends panel: same door as a lane (a valid, unrevoked invite) but no published
## update needed; answered once, then the connection is closed. Rate: one answered ask per invite per WHO_EVERY_S (the launcher
## polls every 30 s), and at most WHO_BURST asks of ANY kind (bad invites too) per WHO_EVERY_S server-wide — bounds invite guessing
## and the log. The answer is net.presence(): invite names, join time, coarse area — no ids, addresses or keys.
const WHO_EVERY_S := 10.0
const WHO_BURST := 20                 ## ~20 invites × a 30 s poll ≈ 7 asks per 10 s: room for all of them at once
var _who_t := {}                         ## invite → when its last ask was answered
var _who_win := [0.0, 0]                 ## [window start, asks in it] — every asker
func _who(id: int, pl: PackedByteArray) -> void:
	var now := _now()
	if now - float(_who_win[0]) >= WHO_EVERY_S: _who_win = [now, 0]
	_who_win[1] += 1
	if int(_who_win[1]) > WHO_BURST:       # (no log line: a flood must not flood the journal)
		_send(id, Core.OP_ERROR, "the temple is busy — ask again in a few seconds".to_utf8_buffer()); _disconnect_later(id); return
	var h = JSON.parse_string(pl.get_string_from_utf8()) if pl.size() <= 1024 else null
	if not (h is Dictionary) or not (h.get("code") is String) or str(h.code).length() > 64: _drop(id, "bad request"); return
	var code := str(h.code).strip_edges().to_upper()
	var why: String = net.lane_invite_check(code)
	if why != "": stats.refused += 1; _drop(id, why); return
	if now - float(_who_t.get(code, -WHO_EVERY_S)) < WHO_EVERY_S: _drop(id, "asking too often — wait a few seconds"); return
	_who_t[code] = now
	stats.who += 1
	_send(id, Core.OP_ONLINE, JSON.stringify(net.presence(code)).to_utf8_buffer())
	_disconnect_later(id)

## (updfix-1111) THE THROUGHPUT FIX. The lane rides ENet reliable packets, whose bytes in flight are capped at the peer's window
## (64 KB) × its packet throttle (n/32). ENet cuts the throttle whenever a round trip is slower than the last one + 2× variance
## — on a WireGuard link to a PC that services its socket once a (slow) frame, that is most acks, so the throttle sits near
## its floor and the window shrinks to ~1 MTU per round trip: the 8.5 → 11.1 proof downloaded at 0.11 MB/s against a 3 MB/s
## lane cap. A lane peer gets instant recovery and a gentle cut instead; it is still bounded by the window, the per-lane and
## total byte budgets above (play traffic first) and MAX_SESSIONS. Server-side only: the client never sees a difference.
const THROTTLE_ACCEL := 32               ## = ENET_PEER_PACKET_THROTTLE_SCALE: back to a full window on the next fast ack
const THROTTLE_DECEL := 1                ## (ENet default 2 of 32 per slow ack)
func _lane_throttle(id: int) -> void:
	var p := _enet(id)
	if p: p.throttle_configure(5000, THROTTLE_ACCEL, THROTTLE_DECEL)

func _enet(id: int) -> ENetPacketPeer:
	var mp := net.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return mp.get_peer(id) if mp and not _gone.has(id) and mp.has_method("get_peer") else null

func _lane_stats(id: int, s: Dictionary, why: String, live := true, what := "closed") -> void:
	var dt := maxf(_now() - float(s.t0), 0.001)
	var p := _enet(id) if live else null      # (a peer that already disconnected: ENet's get_peer errors on it)
	var rtt := p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) if p else -1.0
	var thr := p.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE) if p else -1.0
	print("[update-serve] lane %d %s (%s): %d piece requests, %.1f MB in %.0f s = %.2f MB/s, rtt %d ms, throttle %d/32" % [
		id, what, why if why != "" else what, int(s.parts), float(s.bytes) / 1048576.0, dt, float(s.bytes) / 1048576.0 / dt, int(rtt), int(thr)])

func _send(id: int, op: int, payload: PackedByteArray) -> void:
	var sm := net.multiplayer as SceneMultiplayer
	if sm.send_auth(id, Core.lane_packet(op, payload)) == OK:
		stats.bytes += payload.size()
		if sessions.has(id): sessions[id].tx = _now(); sessions[id].bytes += payload.size()

func _drop(id: int, why: String, quiet := false) -> void:
	if sessions.has(id): _lane_stats(id, sessions[id], why)
	sessions.erase(id)
	if not quiet and why != "":
		print("[update-serve] drop %d: %s" % [id, why])
		_send(id, Core.OP_ERROR, why.to_utf8_buffer())
	_disconnect_later(id)

var _gone := {}                          ## peers that already disconnected (ENet's get_peer errors on them)
func _disconnect_later(id: int) -> void:
	await get_tree().create_timer(0.3).timeout     # let the reason arrive first
	if _gone.has(id): _gone.erase(id); return
	var mp := net.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp and mp.get_peer(id) and not sessions.has(id): mp.disconnect_peer(id)

func forget(id: int) -> void:
	if sessions.has(id): _lane_stats(id, sessions[id], "the client disconnected", false)
	sessions.erase(id)
	_gone[id] = true
	get_tree().create_timer(5.0).timeout.connect(func(): _gone.erase(id))

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _process(delta: float) -> void:
	_reload_t += delta
	if _reload_t >= RELOAD_S:
		_reload_t = 0.0; reload()
	if sessions.is_empty(): return
	var now := _now()
	_total_tokens = minf(_total_tokens + RATE_TOTAL * delta, float(RATE_TOTAL) / 4.0)
	for id in sessions.keys():
		var s: Dictionary = sessions[id]
		if now - s.last > (IDLE_S if int(s.parts) > 0 else IDLE_ASK_S): _drop(id, "idle"); continue
		if now - s.t0 > MAX_SESSION_S: _drop(id, "update session too long"); continue
		if now - float(s.get("log_t", s.t0)) >= PROGRESS_LOG_S and int(s.parts) > 0:
			s.log_t = now; _lane_stats(id, s, "", true, "progress")
		if int(s.parts) == 0 and s.queue.is_empty() and now - float(s.tx) > KEEPALIVE_S: _send(id, Core.OP_WELCOME, s.welcome)
		if _stall_left == 0 and id == _stall_id: s.queue.clear(); continue      # (test) the link "stalls": requests go unanswered
		s.tokens = minf(s.tokens + RATE_PER_LANE * delta, float(RATE_PER_LANE) / 4.0)
		while not s.queue.is_empty() and s.tokens > 0.0 and _total_tokens > 0.0:
			var q: Array = s.queue.pop_front()
			if _stall_left > 0 and q[0] == Core.OP_GET_PART:
				if _stall_id == 0: _stall_id = id
				if id == _stall_id: _stall_left -= 1
			var n := _serve(id, q)
			if n < 0: break
			s.tokens -= n; _total_tokens -= n

func _serve(id: int, q: Array) -> int:
	if q[0] == Core.OP_GET_MANIFEST:
		var off: int = q[1]
		if off >= envelope.size(): _drop(id, "bad offset"); return -1
		var part := envelope.slice(off, mini(off + Core.PART, envelope.size()))
		var pl := Core.u32(envelope.size()); pl.append_array(Core.u32(off)); pl.append_array(part)
		_send(id, Core.OP_MANIFEST, pl)
		return part.size()
	var cid: String = q[1]
	var part_i: int = q[2]
	var size: int = _csize.get(cid, -1)
	var nparts := maxi(1, ceili(maxi(size, 1) / float(Core.PART)))
	if part_i >= nparts: _drop(id, "bad part"); return -1
	var f := FileAccess.open(store.path_join("chunks").path_join(cid.left(2)).path_join(cid), FileAccess.READ)
	if f == null or f.get_length() != size:
		print("[update-serve] ERROR: chunk %s… missing/wrong size in the store" % cid.left(12)); _drop(id, "the update store is incomplete"); return -1
	f.seek(part_i * Core.PART)
	var bytes := f.get_buffer(mini(Core.PART, size - part_i * Core.PART))
	var pl := cid.hex_decode(); pl.append_array(Core.u32(part_i)); pl.append_array(Core.u32(nparts)); pl.append_array(bytes)
	_send(id, Core.OP_PART, pl)
	return bytes.size() + 48
