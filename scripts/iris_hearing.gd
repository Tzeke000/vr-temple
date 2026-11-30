extends Node
## MY EARS IN THE TEMPLE (Zeke 10-25: "make that for yourself so you can understand people … like CHANNELS that tell
## you WHO the user is and at WHAT TIMES they said those words … two or three people talk over each other, you can
## still understand them … too far away for you to hear them, no need to transcribe").
## Lives only in my bot (rig_iris). RemoteAvatar.hear() hands me every voice packet of every remote player AFTER their
## mute/block/header checks, so each talker is a CHANNEL of its own (per-peer streams = overlap-proof by construction:
## nothing is ever mixed). An UTTERANCE = one voice stream (their mic's VOX opens it, ~0.7 s of quiet closes it; a
## lost footer closes it after GAP_CLOSE_S; long talk is cut every MAX_UTT_S). Each is written to a spool dir as the
## raw Opus frames + a sidecar JSON (who, peer, wall-clock start/end, distance, facing, the attenuation I'd hear it
## at); scripts/vr/vr_hear.py (IRIS repo, unit iris-vr-hear) decodes + transcribes them (faster-whisper on the V100).
## Why raw Opus and not PCM: TwoVoIP exposes no standalone decoder to scripts (only the playback stream), and
## capturing a playback through the mixer would carry its jitter-buffer pitch shifts (0.7×/1.4×) into the STT.
## Audibility: the SAME law the listener's AudioStreamPlayer3D uses (remote_avatar.gd: inverse distance, unit 3 m,
## max +6 dB, -9 dB when they face away, their local volume) — and nothing beyond HEAR_RANGE_M is spooled at all.
## On by default ONLY in the bot whose invite name is "Iris" (test bots stay deaf); --hear=on|off overrides;
## spool dir: --hear-dir=… > env IRIS_VR_HEAR_DIR > DEFAULT_DIR.
## WHERE (Zeke 11-02: "this person spoke and they were to the left … really close behind me … far behind me … through
## the intercom that me and you have — that way you know where to turn"): every sidecar also says where the talker is
## from MY HEAD (my gaze, not my travel): bearing_deg (0 = straight ahead, + = to my right, ±180 = behind), elev_deg,
## dir (8-way word), dist_now_m + at — sampled through the line, the LAST sample wins (= where to turn now).
## INTERCOM: the other half of my in-ear comm (remote_avatar.gd). A talker on my intercom roster (default the names in
## DEFAULT_INTERCOM; rig_iris cmd "intercom") who is past where their spatial voice falls to the comm level still
## reaches me, at that fixed comm level, with no range limit ⇒ via "intercom". Anyone else out there stays unheard.
const DEFAULT_DIR := "/tmp/iris_vr_hear"
const HEAR_RANGE_M := 15.0       ## beyond this (at their closest during the line) I don't transcribe it at all
const MAX_UTT_S := 15.0          ## a longer stream is cut into ≤15 s pieces
const MIN_UTT_S := 0.3           ## shorter than this = a click / a cough
const GAP_CLOSE_S := 1.0         ## no packet for this long ⇒ the line is over (footer lost, they left)
const MAX_SPOOL_FILES := 400     ## the transcriber is down ⇒ stop writing instead of filling /tmp
const FRAME_S := 0.02            ## Opus frame (voice.gd: 48 kHz, 20 ms)
const UNIT_M := 3.0              ## remote_avatar.gd voice.unit_size / max_db
const MAX_DB := 6.0
const _RA := preload("res://scripts/remote_avatar.gd")
## (ears8c-1121, 11-21: Zeke talked for 20+ min after a drop and NOTHING reached me — and nothing said so) EARS STATUS: every
## STATUS_EVERY_S I write <spool>/ears_status.state (atomic): online?, ears on?, every player connected to me with WHEN their
## last voice packet ARRIVED (counted before the mute/header checks: arrival ≠ a line) and whether I have them muted/blocked.
## vr_hear.py (IRIS) turns "a player present, no audio for > 3 min" into state/vr_temple/ears_alert.json so I notice.
const STATUS_FILE := "ears_status.state"
const STATUS_EVERY_S := 10.0
const DEFAULT_INTERCOM := ["zeke"]   ## the private Zeke↔Iris channel (lower-case invite names; [] = none, ["*"] = anyone)

var rig: Node3D                  ## rig_iris (my eye = rig._pos)
var dir := DEFAULT_DIR
var _mode := ""                  ## "", "on", "off"
var _open := {}                  ## peer id -> utterance dict
var _seq := 0
var stats := {"written": 0, "dropped_far": 0, "dropped_short": 0, "dropped_spool_full": 0, "cut_long": 0, "write_errors": 0, "intercom": 0}
var last := {}                   ## the last utterance closed (written or not) — for tests / `hearing`
var intercom_to: Array = DEFAULT_INTERCOM.duplicate()
var arrived := {}                ## peer id -> {name, first (unix), last_pkt (unix, 0 = none yet), pkts, gated}
var pkts_total := 0
var _status_at := 0.0
var _was_on := false

func _ready() -> void:
	_mode = Net.arg("hear").to_lower()
	var d := Net.arg("hear-dir")
	if d == "": d = OS.get_environment("IRIS_VR_HEAR_DIR")
	if d != "": dir = d
	print("[hear] ears ready (spool %s, mode %s)" % [dir, _mode if _mode != "" else "auto: on iff my invite name is Iris"])

func enabled() -> bool:
	if _mode == "off": return false
	if _mode == "on": return true
	return Net.online() and str(Net.names.get(multiplayer.get_unique_id(), "")) == "Iris"

## RemoteAvatar.hear → EVERY voice packet that arrived for a remote, before its mute/block/header checks (status only)
func note(ra, gated: bool) -> void:
	var a: Dictionary = arrived.get_or_add(ra.peer_id, {"name": str(Net.names.get(ra.peer_id, ra.display_name)), "first": Time.get_unix_time_from_system(), "last_pkt": 0.0, "pkts": 0, "gated": false})
	a.last_pkt = Time.get_unix_time_from_system(); a.pkts += 1; a.gated = gated
	pkts_total += 1

## who is connected to me right now + when their audio last arrived (pure-ish: the dict written to STATUS_FILE)
func status_doc(now: float) -> Dictionary:
	var players := []
	for id in Net._remotes:
		var ra = Net._remotes[id]
		var a: Dictionary = arrived.get_or_add(int(id), {"name": str(Net.names.get(id, ra.display_name)), "first": now, "last_pkt": 0.0, "pkts": 0, "gated": false})
		players.append({"name": a.name, "peer": int(id), "since": a.first, "last_pkt": a.last_pkt if a.last_pkt > 0.0 else null, "pkts": a.pkts,
			"muted": bool(ra.get("_muted")), "blocked": bool(ra.get("blocked"))})
	for id in arrived.keys():
		if not Net._remotes.has(id): arrived.erase(id)          # left (a rejoin = a new peer id = a fresh entry)
	return {"v": 1, "t": now, "online": Net.online(), "enabled": enabled(), "me_peer": multiplayer.get_unique_id() if Net.online() else 0,
		"players": players, "pkts_total": pkts_total, "lines_written": stats.written}

func write_status() -> void:
	if _mode == "off" or not DirAccess.dir_exists_absolute(dir): return
	var p := dir + "/" + STATUS_FILE
	var f := FileAccess.open(p + ".tmp", FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(status_doc(Time.get_unix_time_from_system()))); f.close()
	DirAccess.rename_absolute(p + ".tmp", p)

## RemoteAvatar.hear → every packet that reached their speaker
func feed(ra, packet: PackedByteArray) -> void:
	if not enabled() or packet.size() < 3: return
	var id: int = ra.peer_id
	var now := Time.get_unix_time_from_system()
	var is_json := packet[0] == 123 and packet[packet.size() - 1] == 125
	if is_json:
		var h = JSON.parse_string(packet.get_string_from_ascii())
		if not (h is Dictionary): return
		if h.has("talkingtimestart"):
			_close(id, "new stream")
			_begin(ra, h, now, int(h.get("opusframecount", 0)))
		elif h.has("talkingtimeend"):
			_close(id, "end of stream")
		return
	var u = _open.get(id)
	if u == null: return                      # audio with no header of ours (we were off / deaf a moment ago)
	if int(u.prefix) == 2:
		if (packet[1] & 128) != u.parity: return       # a frame from another stream
		var fi: int = packet[0] + (packet[1] & 127) * 256
		while fi < u.last_raw - 16000: fi += 32768      # 15-bit counter wraps every ~11 min
		u.last_raw = fi
		if fi - u.base_frame >= int(MAX_UTT_S / FRAME_S):      # long talk: cut here, carry on in a fresh piece
			stats.cut_long += 1
			var h2: Dictionary = u.header
			_close(id, "max length")
			_begin(ra, h2, now, fi)
			u = _open[id]; u.last_raw = fi
		var rel: int = fi - u.base_frame
		if rel < 0: return
		u.buf.put_u32(rel); u.buf.put_u16(packet.size() - 2); u.buf.put_data(packet.slice(2))
		u.frames = max(u.frames, rel + 1)
	else:
		u.buf.put_u32(u.frames); u.buf.put_u16(packet.size()); u.buf.put_data(packet)
		u.frames += 1
	u.packets += 1
	u.last_t = now
	if u.packets % 5 == 1: _sample(u, ra)

func _begin(ra, h: Dictionary, now: float, start_frame: int) -> void:
	_seq += 1
	var u := {"peer": ra.peer_id, "ra": ra, "speaker": str(Net.names.get(ra.peer_id, ra.display_name)), "display": str(ra.display_name),
		"header": h, "prefix": int(h.get("lenchunkprefix", 2)), "parity": (int(h.get("opusstreamcount", 0)) % 2) * 128,
		"rate": int(h.get("opussamplerate", 48000)), "channels": int(h.get("opuschannels", 1)), "frame_size": int(h.get("opusframesize", 960)),
		"base_frame": start_frame, "last_raw": start_frame, "t0": now, "last_t": now, "frames": 0, "packets": 0,
		"buf": StreamPeerBuffer.new(), "best_db": -INF, "best_d": INF, "min_d": INF, "d0": -1.0, "facing_n": 0, "samples": 0, "facing_sum": 0.0, "seq": _seq,
		"where": {}}
	_open[ra.peer_id] = u
	_sample(u, ra)

## where they are / which way they face, seen from my eye
func _sample(u: Dictionary, ra) -> void:
	if not is_instance_valid(ra) or rig == null: return
	var me: Vector3 = rig._pos
	var hp: Vector3 = ra._head.global_position
	var to_me := me - hp
	var d := to_me.length()
	var facing: float = (-ra._head.global_transform.basis.z).dot(to_me.normalized()) if d > 0.05 else 1.0
	var db: float = min(MAX_DB, -20.0 * log(max(d, 0.01) / UNIT_M) / log(10.0)) + lerpf(-9.0, 0.0, (facing + 1.0) * 0.5) + float(ra.vol_db)
	if d > Voice.MAX_HEAR_M: db = -INF
	if u.d0 < 0.0: u.d0 = d
	u.min_d = min(u.min_d, d)
	if db > u.best_db: u.best_db = db; u.best_d = d
	u.samples += 1; u.facing_sum += facing
	if facing > 0.5: u.facing_n += 1
	u.where = where_from(me, gaze(), hp)

## my head's forward = my gaze (it turns smoothly toward what I look at); before the first tick, where it wants to go
func gaze() -> Vector3:
	var g: Vector3 = rig.get("_gaze") if rig else Vector3.ZERO
	if g == Vector3.ZERO and rig and rig.has_method("_gaze_want"): g = rig._gaze_want()
	return g if g != Vector3.ZERO else Vector3.FORWARD

## where `at` is, seen from a head at `me` looking along `fwd`: bearing (+ = right), elevation, distance, 8-way word
static func where_from(me: Vector3, fwd: Vector3, at: Vector3) -> Dictionary:
	var f := Vector3(fwd.x, 0.0, fwd.z)
	if f.length() < 1e-3: f = Vector3.FORWARD          # looking straight up/down: no yaw to speak of
	f = f.normalized()
	var right := f.cross(Vector3.UP)
	var v := at - me
	var flat := Vector3(v.x, 0.0, v.z)
	var b := rad_to_deg(atan2(flat.dot(right), flat.dot(f))) if flat.length() > 0.05 else 0.0
	var e := rad_to_deg(atan2(v.y, flat.length())) if v.length() > 0.05 else 0.0
	return {"bearing_deg": snappedf(b, 1.0), "elev_deg": snappedf(e, 1.0), "dist_now_m": snappedf(v.length(), 0.01),
		"dir": dir_word(b, e), "at": [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]}

static func dir_word(b: float, e: float = 0.0) -> String:
	var a := absf(b)
	var side := "right" if b > 0.0 else "left"
	var w := "front" if a <= 22.5 else ("front-" + side if a <= 67.5 else (side if a <= 112.5 else ("behind-" + side if a <= 157.5 else "behind")))
	if e > 40.0: w = "above, " + w
	elif e < -40.0: w = "below, " + w
	return w

## is this talker on my intercom? (lower-case invite names, "*" = anyone)
func on_intercom(speaker: String) -> bool:
	return "*" in intercom_to or speaker.to_lower() in intercom_to

static func comm_level_db() -> float:
	return clampf(float(Settings.get_value("audio", "iris_comm_db")), -40.0, 0.0)

## the same switch distance my outgoing comm uses (their spatial voice has fallen to the comm level, ~10.2 m at −14 dB):
## closer than that for the whole line ⇒ I heard them through the air
static func intercom_switch_m() -> float:
	return _RA.comm_switch_m()

func _process(_dt: float) -> void:
	var now := Time.get_unix_time_from_system()
	if now >= _status_at:
		_status_at = now + STATUS_EVERY_S
		if enabled(): _was_on = true                  # these are MY ears (test bots never write) — and stay reporting while offline
		if _was_on: write_status()
	if _open.is_empty(): return
	for id in _open.keys():
		var u: Dictionary = _open[id]
		if not is_instance_valid(u.ra) or now - float(u.last_t) > GAP_CLOSE_S: _close(id, "gap")

func _close(id: int, why: String) -> void:
	var u = _open.get(id)
	if u == null: return
	_open.erase(id)
	if is_instance_valid(u.ra): _sample(u, u.ra)       # where they are as the line ENDS (= where I'd turn)
	var secs: float = u.frames * FRAME_S
	# out of earshot but on my intercom ⇒ I still hear them, at the comm's fixed level (no falloff, no range)
	var via := "intercom" if on_intercom(u.speaker) and u.min_d > intercom_switch_m() else "air"
	var atten: float = maxf(u.best_db, comm_level_db()) if via == "intercom" else u.best_db
	var info := {"speaker": u.speaker, "secs": snappedf(secs, 0.01), "min_dist_m": snappedf(u.min_d, 0.01), "why": why, "kept": false,
		"via": via, "dir": u.where.get("dir", "")}
	last = info
	if secs < MIN_UTT_S: stats.dropped_short += 1; info["drop"] = "short"; return
	if u.min_d > HEAR_RANGE_M and via != "intercom": stats.dropped_far += 1; info["drop"] = "far"; return
	if not DirAccess.dir_exists_absolute(dir): DirAccess.make_dir_recursive_absolute(dir)
	var da := DirAccess.open(dir)
	if da == null: stats.write_errors += 1; info["drop"] = "no spool dir"; return
	if da.get_files().size() >= MAX_SPOOL_FILES: stats.dropped_spool_full += 1; info["drop"] = "spool full"; return
	var base := "%s/%d_%d_%d" % [dir, int(u.t0 * 1000.0), u.peer, u.seq]
	var f := FileAccess.open(base + ".opus", FileAccess.WRITE)
	if f == null: stats.write_errors += 1; info["drop"] = "write"; return
	f.store_buffer(u.buf.data_array); f.close()
	var side := {"v": 1, "speaker": u.speaker, "display_name": u.display, "peer": u.peer,
		"t_start": u.t0, "t_end": u.t0 + secs, "secs": secs, "frames": u.frames, "packets": u.packets,
		"opus": {"rate": u.rate, "channels": u.channels, "frame_size": u.frame_size, "frame_s": FRAME_S, "format": "u32 frame, u16 len, bytes (LE)"},
		"dist_m": snappedf(u.best_d, 0.01), "min_dist_m": snappedf(u.min_d, 0.01), "dist_start_m": snappedf(u.d0, 0.01),
		"facing": u.samples > 0 and u.facing_n * 2 >= u.samples, "facing_avg": snappedf(u.facing_sum / max(u.samples, 1), 0.01),
		"atten_db": snappedf(atten, 0.1) if is_finite(atten) else -120.0, "range_m": HEAR_RANGE_M, "closed_by": why, "via": via,
		"me": [snappedf(rig._pos.x, 0.01), snappedf(rig._pos.y, 0.01), snappedf(rig._pos.z, 0.01)] if rig else null}
	var j := FileAccess.open(base + ".json.tmp", FileAccess.WRITE)
	if j == null: stats.write_errors += 1; info["drop"] = "write"; return
	side.merge(u.where)
	j.store_string(JSON.stringify(side)); j.close()
	DirAccess.rename_absolute(base + ".json.tmp", base + ".json")      # the sidecar appearing = the line is complete
	stats.written += 1; info["kept"] = true; info["file"] = base
	if via == "intercom": stats.intercom += 1

func status() -> Dictionary:
	var open := []
	for id in _open: open.append({"speaker": _open[id].speaker, "secs": snappedf(_open[id].frames * FRAME_S, 0.01)})
	return {"ok": true, "enabled": enabled(), "dir": dir, "range_m": HEAR_RANGE_M, "intercom": intercom_to, "open": open, "stats": stats, "last": last}
