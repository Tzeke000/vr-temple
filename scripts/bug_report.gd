extends Node
## REPORT A BUG (bugreport-1105, Zeke 11-05: "a REPORT A BUG button for when friends play").
## Settings ▸ Report a bug (the same panel in VR — wrist menu + the VR keyboard — and on desktop — Esc) → a short form:
## what happened (free text), a category, "include a screenshot" (default ON). Send bundles, on THIS client only:
##   the game version, OS + GPU + renderer + preset, desktop/VR, the destination you're in + your position, frame-time stats of
##   the last ~10 s, the last MAX_LOG bytes of this game's own log (invite/admin codes blanked), and (if ticked) a screenshot
##   of your view downscaled to ≤ MAX_SHOT bytes.
## NEVER: other players' data, mic audio, files outside the game's own log, IP addresses, invite keys. The form shows WHAT.
## It goes to the server over the existing authenticated connection (the player must be welcomed), in CHUNK-byte pieces on its
## own ENet channel (CHANNEL — voice and world state never wait behind it). The server checks everything again (the meta
## WHITELIST, sizes, the PNG header), rate-limits PER_HOUR per invite, keeps the log's TAIL if it's over MAX_LOG, and writes
##   user://bug_reports/<UTC stamp>_<player>_<peer>/report.json + log.txt [+ shot.png]
## on the server (temple: /srv/vrtemple/home/.local/share/godot/app_userdata/<config/name>/bug_reports/ — harness
## `vr.sh bugreports` lists / fetches them). Lives at /root/Net/BugReport on both ends (the RPC path).

signal result(text: String)                 ## client: what happened to my report (the form shows it)

const VERSION := 1
const MAX_TEXT := 1000                      ## characters of "what happened"
const MAX_LOG := 2097152                    ## the log's last 2 MiB
const HARD_MAX_LOG := MAX_LOG + 524288      ## server: a declared log bigger than this is refused outright (over MAX_LOG: tail kept)
const MAX_SHOT := 204800                    ## ≤ 200 KB PNG
const SHOT_MAX_W := 960                     ## the screenshot starts at ≤ this width, then shrinks until it fits MAX_SHOT
const SHOT_MAX_DIM := 4096                  ## server: a PNG header claiming more than this is dropped
const MAX_META := 8192                      ## bytes of report JSON
const CHUNK := 32768                        ## bytes per piece
const CHUNKS_PER_FRAME := 2                 ## ~64 KB a frame: 2 MB in ~1 s at 60 fps, never one huge packet
const CHANNEL := 2                          ## ENet channel (0 = world, 1 = voice)
const PER_HOUR := 3                         ## reports per invite (or connection) per rolling hour
const WINDOW_S := 3600.0
const PENDING_S := 120.0                    ## server: an upload not finished by then is dropped
const MAX_STORED := 500                     ## server: report dirs kept before new ones are refused (Iris collects them)
const FRAMES := 600                         ## frame-time ring (~10 s at 60 fps)
const CATEGORIES := ["Something else", "Crash or freeze", "Graphics", "Grabbing or physics", "Moving or comfort",
	"Multiplayer or other players", "Sound or voice", "Menus or controls"]
## what the player is told (the form shows exactly this)
const WHAT := "Sending a report gives the server: what you typed, the category, the game version, your OS, graphics card and graphics settings, VR or desktop, which place you're in and your position, your recent frame rate, the last 2 MB of this game's log (invite codes removed), your player name, and — only if ticked — a small screenshot of your view. Never other players' data, never microphone audio, never any other files. Limit: %d reports an hour." % PER_HOUR

## THE META WHITELIST, both ends: key → type ("s" plain string ≤ 80, "t" the free text, "i"/"f" [lo, hi], "b" bool, "v3" position)
const KEYS := {
	"v": ["i", 0, 100], "app": ["s"], "category": ["s"], "text": ["t"], "os": ["s"], "gpu": ["s"], "renderer": ["s"],
	"preset": ["s"], "mode": ["s"], "dest": ["s"], "pos": ["v3"], "uptime_s": ["f", 0.0, 1e7],
	"fps_avg": ["f", 0.0, 1000.0], "fps_p1": ["f", 0.0, 1000.0], "ms_worst": ["f", 0.0, 60000.0], "frames": ["i", 0, 100000],
	"shot": ["b"], "log_bytes": ["i", 0, HARD_MAX_LOG], "shot_bytes": ["i", 0, MAX_SHOT],
}
const MODES := ["vr", "desktop", "bot"]

## ---- client
var send_fn: Callable                       ## (unit tests capture [kind, args] instead of the RPC)
var _ft := PackedFloat32Array()             ## the frame-time ring (ms)
var _fi := 0
var _last_us := 0
var _out := {}                              ## the upload in flight: {log, shot, part, off} — empty = none
var _sent_times: Array = []                 ## my own sends (client-side early warning; the server decides)
var last_result := ""
var last_meta := {}                         ## the report as built (tests / the form read it)
var _collects := false
## ---- server
var store_dir := "user://bug_reports"       ## (var: the unit test points it at a scratch dir)
var _pending := {}                          ## peer -> {meta, log_size, shot_size, log, shot, t, who}
var _times := {}                            ## rate key -> [unix times of accepted reports] (memory only)
var log_lines: Array = []                   ## server decisions (tests)

func _ready() -> void:
	name = "BugReport"
	var n = get_parent()
	_collects = n != null and not n.get("is_server") and n.has_method("arg") and n.arg("server") == ""
	if is_inside_tree() and not multiplayer.peer_disconnected.is_connected(_gone): multiplayer.peer_disconnected.connect(_gone)

func _gone(id: int) -> void:
	_pending.erase(id)

func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _collects:
		if _last_us != 0: record_frame((now - _last_us) / 1000.0)
		_last_us = now
	if not _out.is_empty():
		if Time.get_ticks_msec() - int(_out.t) > int(PENDING_S * 1000.0): _out = {}; _done("Not sent: the server didn't answer — try again later.")
		else: _pump()
	if not _pending.is_empty():
		var t := Time.get_unix_time_from_system()
		for id in _pending.keys():
			if t - float(_pending[id].t) > PENDING_S: _pending.erase(id); _log("dropped peer %d's upload: not finished in %d s" % [id, int(PENDING_S)])

func record_frame(ms: float) -> void:
	if _ft.size() < FRAMES: _ft.append(ms)
	else: _ft[_fi] = ms
	_fi = (_fi + 1) % FRAMES

## [avg fps, 1 %-low fps, worst frame ms, frames]
func frame_stats() -> Array:
	var s: Array = preload("res://scripts/perf_report.gd").fps_stats(_ft)
	var worst := 0.0
	for x in _ft: worst = maxf(worst, x)
	return [s[0], s[1], snappedf(worst, 0.1), _ft.size()]

## ---------- the client: build + send ----------
## file a report. opts (bots/tests only): log_text (instead of the real log), raw_log (skip the client's MAX_LOG tail — the
## server's own cap is then what's tested), image (an Image instead of the screen grab). → "" if sending, else why not.
func file(text: String, category: String, with_shot: bool, opts := {}) -> String:
	var n = get_parent()
	if not _out.is_empty(): return _done("Still sending the last report — one moment.")
	if n == null or not bool(n.get("_accepted")): return _done("Not sent: you're not connected to a server.")
	if text.strip_edges().length() < 3: return _done("Not sent: please say what happened (a few words).")
	if recent(_sent_times, Time.get_unix_time_from_system()) >= PER_HOUR: return _done("Not sent: %d reports an hour at most — please wait a while." % PER_HOUR)
	var img: Image = opts.get("image")
	if with_shot and img == null: img = await _grab_screen()
	var shot := downscale_png(img) if with_shot and img != null else PackedByteArray()
	var lg: PackedByteArray = (str(opts.log_text) if opts.has("log_text") else read_log_tail()).to_utf8_buffer()
	if not bool(opts.get("raw_log", false)): lg = tail_bytes(ClientDebug._scrub(lg.get_string_from_utf8()).to_utf8_buffer(), MAX_LOG)
	var meta := clean_meta(collect(text, category, not shot.is_empty(), lg.size(), shot.size()))
	last_meta = meta
	var mb := JSON.stringify(meta).to_utf8_buffer()
	if mb.size() > MAX_META: return _done("Not sent: the report is too long — please shorten it.")
	_sent_times.append(Time.get_unix_time_from_system())
	_out = {"log": lg, "shot": shot, "part": -1, "off": 0, "t": Time.get_ticks_msec()}
	_send("begin", [mb, lg.size(), shot.size()])
	result.emit("Sending…")
	print("[bugreport] sending: %d B meta, %d B log, %d B screenshot" % [mb.size(), lg.size(), shot.size()])
	return ""

func _done(t: String) -> String:
	last_result = t; result.emit(t); print("[bugreport] ", t)
	return t

func _send(kind: String, args: Array) -> void:
	if send_fn.is_valid(): send_fn.call(kind, args); return
	match kind:
		"begin": begin_up.rpc_id(1, args[0], args[1], args[2])
		"chunk": chunk_up.rpc_id(1, args[0], args[1])

## pieces go out only after the server said "go" (part >= 0); CHUNKS_PER_FRAME a frame, log first then the screenshot
func _pump() -> void:
	if int(_out.part) < 0: return
	for i in CHUNKS_PER_FRAME:
		var buf: PackedByteArray = _out.log if int(_out.part) == 0 else _out.shot
		if int(_out.off) >= buf.size():
			if int(_out.part) == 0: _out.part = 1; _out.off = 0; continue
			_out.part = 2; return                   # all sent — waiting for the server's verdict
		var piece := buf.slice(int(_out.off), mini(int(_out.off) + CHUNK, buf.size()))
		_send("chunk", [int(_out.part), piece])
		_out.off = int(_out.off) + piece.size()

## the facts (this player, this PC — nothing about anyone else)
func collect(text: String, category: String, shot: bool, log_bytes: int, shot_bytes: int) -> Dictionary:
	var n = get_parent()
	var st := get_tree().root.get_node_or_null("Settings") if is_inside_tree() else null
	var g: Dictionary = st.gpu if st and not st.gpu.is_empty() else {}
	var w = n.get("world") if n else null
	var pos := Vector3.ZERO; var dest := ""
	if w and is_instance_valid(w) and w.get("player") and is_instance_valid(w.player):
		pos = (w.player as Node3D).global_position
		var d = w.get_node_or_null("Destinations")
		dest = d.dest_at(pos) if d and d.has_method("dest_at") else ""
	var fs := frame_stats()
	var rig := str(n._rig_kind()) if n and n.has_method("_rig_kind") else ""
	return {"v": VERSION, "app": preload("res://scripts/build_info.gd").version(), "category": category, "text": text,
		"os": "%s %s" % [OS.get_name(), OS.get_version()], "gpu": str(g.get("name", "")),
		"renderer": "%s %s" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method()],
		"preset": str(st.get_value("graphics", "preset")) if st else "",
		"mode": "bot" if n and n.arg("bot") != "" else ("vr" if rig == "vr" else "desktop"),
		"dest": dest, "pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)],
		"uptime_s": snappedf(Time.get_ticks_msec() / 1000.0, 0.1),
		"fps_avg": fs[0], "fps_p1": fs[1], "ms_worst": fs[2], "frames": fs[3],
		"shot": shot, "log_bytes": log_bytes, "shot_bytes": shot_bytes}

## this game's own log, its last MAX_LOG bytes (the file can be bigger)
static func read_log_tail(path := "user://logs/godot.log") -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return ""
	var size := f.get_length()
	if size > MAX_LOG: f.seek(size - MAX_LOG)
	var b := f.get_buffer(mini(size, MAX_LOG)); f.close()
	return b.get_string_from_utf8()

## the last `cap` bytes, starting on a whole line where one starts near the cut (never mid-character)
static func tail_bytes(b: PackedByteArray, cap: int) -> PackedByteArray:
	if b.size() <= cap: return b
	var t := b.slice(b.size() - cap)
	var nl := t.find(10)
	if nl >= 0 and nl < 4096: t = t.slice(nl + 1)
	else:
		var i := 0
		while i < t.size() and i < 4 and (t[i] & 0xC0) == 0x80: i += 1       # skip UTF-8 continuation bytes
		t = t.slice(i)
	return t

## the frame as I see it (desktop: the menu hidden for that frame). null if there's no picture (headless)
func _grab_screen() -> Image:
	if DisplayServer.get_name() == "headless": return null
	var hidden := []
	for c in get_tree().get_nodes_in_group("hide_for_bug_shot"):
		if c is CanvasItem and c.visible: c.visible = false; hidden.append(c)
		elif c is CanvasLayer and c.visible: c.visible = false; hidden.append(c)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image() if get_viewport().get_texture() else null
	for c in hidden: if is_instance_valid(c): c.visible = true
	return img if img != null and not img.is_empty() else null

## ≤ SHOT_MAX_W wide, RGB, PNG; shrunk by 0.7× until it fits max_bytes (empty if it never does above 64 px)
static func downscale_png(src: Image, max_w := SHOT_MAX_W, max_bytes := MAX_SHOT) -> PackedByteArray:
	if src == null or src.is_empty(): return PackedByteArray()
	var img := src.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.convert(Image.FORMAT_RGB8)
	var w := mini(img.get_width(), max_w)
	while w >= 64:
		var h := maxi(1, int(round(float(img.get_height()) * w / img.get_width())))
		var s := img.duplicate() as Image
		if w != img.get_width(): s.resize(w, h, Image.INTERPOLATE_BILINEAR)
		var png := s.save_png_to_buffer()
		if png.size() <= max_bytes: return png
		w = int(w * 0.7)
	return PackedByteArray()

## ---------- the whitelist (both ends) ----------
static func clean_meta(raw: Dictionary) -> Dictionary:
	var out := {}
	for k in KEYS:
		if not raw.has(k): continue
		var spec: Array = KEYS[k]; var v = raw[k]
		match spec[0]:
			"s":
				if v is String or v is StringName: out[k] = plain(str(v), 80)
			"t":
				if v is String: out[k] = clean_text(v)
			"i":
				if v is int or v is float: out[k] = clampi(int(v), spec[1], spec[2])
			"f":
				if (v is int or v is float) and not is_nan(float(v)) and not is_inf(float(v)): out[k] = snappedf(clampf(float(v), spec[1], spec[2]), 0.01)
			"b":
				if v is bool: out[k] = v
			"v3":
				if v is Array and v.size() == 3:
					var ok := true
					for x in v: ok = ok and (x is int or x is float) and is_finite(float(x))
					if ok: out[k] = [clampf(float(v[0]), -1e6, 1e6), clampf(float(v[1]), -1e6, 1e6), clampf(float(v[2]), -1e6, 1e6)]
	if out.has("category") and not out.category in CATEGORIES: out.category = CATEGORIES[0]
	if out.has("mode") and not out.mode in MODES: out.erase("mode")
	return out

## one line of plain characters (no path separators / '@' / ':'), ≤ n
static func plain(s: String, n: int) -> String:
	var t := RegEx.create_from_string("[^A-Za-z0-9 .,()+_\\-]").sub(s.strip_edges(), " ", true)
	return RegEx.create_from_string(" {2,}").sub(t, " ", true).strip_edges().left(n).strip_edges()

## the free text: no control characters but newlines/tabs, codes blanked, ≤ MAX_TEXT
static func clean_text(s: String) -> String:
	var t := RegEx.create_from_string("[\\x00-\\x08\\x0B-\\x1F\\x7F]").sub(s, "", true)
	return ClientDebug._scrub(t).strip_edges().left(MAX_TEXT)

## how many of `times` fall in the last WINDOW_S before `now`
static func recent(times: Array, now: float) -> int:
	var c := 0
	for t in times: if now - float(t) < WINDOW_S: c += 1
	return c

## ---------- the server ----------
@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func begin_up(meta: PackedByteArray, log_size: int, shot_size: int) -> void:
	var n = get_parent()
	if not n.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not n.names.has(id) or not n._rate_ok(id, "action"): return
	var r := begin(id, str(n._peer_key.get(id, "")), str(n.names[id]), meta, log_size, shot_size)
	answer_down.rpc_id(id, "go" if r == "ok" else r)

@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func chunk_up(part: int, data: PackedByteArray) -> void:
	var n = get_parent()
	if not n.is_server: return
	var id := multiplayer.get_remote_sender_id()
	var r := chunk(id, part, data)
	if r != "": answer_down.rpc_id(id, r)

@rpc("authority", "reliable", "call_remote", CHANNEL)
func answer_down(text: String) -> void:
	got_answer(text)

## client: the server's word — "go" (send the pieces), "stored …" (done) or why not
func got_answer(text: String) -> void:
	if text == "go":
		if not _out.is_empty(): _out.part = 0; _out.off = 0
		return
	_out = {}
	if text.begins_with("stored"): _done("Report sent — thank you! (%s)" % text.get_slice(" ", 1))
	else:
		if text.begins_with("refused: limit"): _sent_times.append(Time.get_unix_time_from_system())
		_done("Not sent — the server said: " + text.trim_prefix("refused: "))

func _log(t: String) -> String:
	log_lines.append(t); print("[bugreport] ", t)
	if log_lines.size() > 50: log_lines.pop_front()
	return t

## a report starts → "ok" | why not (rate key = the invite, else the connection). Pure apart from the clock; unit-tested.
func begin(id: int, key: String, who: String, meta: PackedByteArray, log_size: int, shot_size: int, now := -1.0) -> String:
	if now < 0.0: now = Time.get_unix_time_from_system()
	if _pending.has(id): return _log("refused: already sending one")
	if meta.size() > MAX_META: return _log("refused: report too big (%d > %d bytes)" % [meta.size(), MAX_META])
	if log_size < 0 or log_size > HARD_MAX_LOG: return _log("refused: log too big (%d bytes)" % log_size)
	if shot_size < 0 or shot_size > MAX_SHOT: return _log("refused: screenshot too big (%d bytes)" % shot_size)
	var parsed = JSON.parse_string(meta.get_string_from_utf8())
	if not parsed is Dictionary: return _log("refused: not a report")
	var m := clean_meta(parsed)
	if int(m.get("v", 0)) < 1 or str(m.get("text", "")).length() < 3: return _log("refused: not a report")
	var rk := key if key != "" else "peer:%d" % id
	var ts: Array = _times.get(rk, []).filter(func(t): return now - float(t) < WINDOW_S)
	if ts.size() >= PER_HOUR: _times[rk] = ts; return _log("refused: limit %d reports an hour — try again later" % PER_HOUR)
	if _stored_count() >= MAX_STORED: return _log("refused: the server's report box is full")
	ts.append(now); _times[rk] = ts
	_pending[id] = {"meta": m, "log_size": log_size, "shot_size": shot_size, "log": [], "shot": [], "log_got": 0, "shot_got": 0,
		"t": now, "who": who}
	if log_size == 0 and shot_size == 0: return _finish(id)       # nothing to upload: stored now
	return "ok"

## a piece → "" (more to come) | "stored <id>" | why it failed
func chunk(id: int, part: int, data: PackedByteArray) -> String:
	if not _pending.has(id): return ""                        # nothing open: dropped quietly
	var p: Dictionary = _pending[id]
	var k := "log" if part == 0 else ("shot" if part == 1 else "")
	if k == "" or data.size() > CHUNK: _pending.erase(id); return _log("refused: bad piece")
	var want: int = p.log_size if part == 0 else p.shot_size
	if int(p[k + "_got"]) + data.size() > want: _pending.erase(id); return _log("refused: more data than announced")
	(p[k] as Array).append(data)                              # (pieces kept as a list: a PackedByteArray in a Dictionary is a COPY)
	p[k + "_got"] = int(p[k + "_got"]) + data.size()
	if int(p.log_got) < int(p.log_size) or int(p.shot_got) < int(p.shot_size): return ""
	return _finish(id)

## everything arrived → the report's folder. → "stored <dir name>"
func _finish(id: int) -> String:
	var p: Dictionary = _pending[id]; _pending.erase(id)
	var m: Dictionary = p.meta
	var full := _join(p.log)
	var lg := tail_bytes(full, MAX_LOG)
	var shot := _join(p.shot)
	var shot_ok := png_ok(shot)
	m["shot"] = shot_ok
	m["log_bytes"] = lg.size(); m["log_truncated"] = lg.size() < full.size()
	m["shot_bytes"] = shot.size() if shot_ok else 0
	m["player"] = plain(str(p.who), 40)
	m["received_utc"] = Time.get_datetime_string_from_system(true)
	var dir_name := "%s_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":", "").replace("-", ""),
		RegEx.create_from_string("[^A-Za-z0-9_-]+").sub(plain(str(p.who), 24).replace(" ", "_"), "", true), id]
	var d := store_dir + "/" + dir_name
	var k := 2
	while DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(d)):     # (two in one second: never overwrite one)
		d = "%s/%s_%d" % [store_dir, dir_name, k]; k += 1
	dir_name = d.get_file()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	var f := FileAccess.open(d + "/report.json", FileAccess.WRITE)
	if f == null: return _log("refused: the server can't write reports")
	f.store_string(JSON.stringify(m, "  ")); f.close()
	f = FileAccess.open(d + "/log.txt", FileAccess.WRITE)
	if f: f.store_buffer(lg); f.close()
	if shot_ok:
		f = FileAccess.open(d + "/shot.png", FileAccess.WRITE)
		if f: f.store_buffer(shot); f.close()
	_log("stored %s from %s (%d B log%s, %d B screenshot)" % [dir_name, p.who, lg.size(), " TRUNCATED" if m.log_truncated else "", m.shot_bytes])
	return "stored " + dir_name

## a PNG we keep: the magic, an IHDR, dimensions ≤ SHOT_MAX_DIM, ≤ MAX_SHOT bytes (never decoded on the server)
static func png_ok(b: PackedByteArray) -> bool:
	if b.size() < 33 or b.size() > MAX_SHOT: return false
	if b.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]) or b.slice(12, 16).get_string_from_ascii() != "IHDR": return false
	var w := (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19]
	var h := (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23]
	return w > 0 and h > 0 and w <= SHOT_MAX_DIM and h <= SHOT_MAX_DIM

static func _join(parts: Array) -> PackedByteArray:
	var out := PackedByteArray()
	for b in parts: out.append_array(b)
	return out

func _stored_count() -> int:
	var dd := DirAccess.open(store_dir)
	return dd.get_directories().size() if dd else 0
