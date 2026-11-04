extends Node
## OPT-IN PERFORMANCE REPORTS (perf-1104, Zeke 11-03: "their PC, their choice — nothing is sent unless yes").
## Until now a friend's specs only went to their LOCAL log ([gpu] line, gpu_profile / client_guard / quality_governor). With
## Settings privacy/perf_reports ON (default OFF; asked on the setup wizard's "Sharing" page, changeable in Settings ▸ Online)
## the client sends the temple server ONE small anonymous report per session over the existing connection:
##   GPU name / vendor / estimated VRAM, CPU threads, RAM, OS + version, renderer, preset (+ the auto-detect pick), render
##   scale, the auto-quality level (now + the lowest it went), avg + 1 %-low FPS over the first SAMPLE_S in the world, load
##   time (first frame drawn, world ready), headset yes/no, how the LAST session ended (ok / crash / hang — client_guard), the
##   app version (build_info).
## NEVER: names, usernames, IPs, file paths, hardware serials, invite keys. Enforced by a KEY WHITELIST (KEYS: type + length +
## allowed characters), on the client before sending AND on the server before storing (a modded client can't add fields).
## The server (rate-limited: one report per connection, MAX_PER_KEY per invite per server run, MAX_PER_DAY in all, MAX_BYTES
## each) appends the cleaned report + the day it arrived to user://perf_reports.jsonl, rotated at MAX_FILE_BYTES (one old file
## kept). harness/tools/perf_table.py turns that file into the "how it runs on what" table.
## Lives at /root/Net/PerfReport on both ends (the RPC path). Players only; a bot sends only with IRIS_PERF_BOT=1 (MP tests).
## IRIS_PERF_SAMPLE_S=N shortens the measuring window (tests).

const VERSION := 1
## what the player is asked + told (the wizard's Sharing page and Settings ▸ Online say exactly this)
const QUESTION := "Share performance info to help improve the game?"
const WHAT := "If yes: once per session the game sends the temple server your graphics card, CPU threads, RAM, OS version, graphics settings, frame rate, loading time, VR or desktop, and whether the last run crashed. Never your name, IP address, files or invite key."
const SAMPLE_S := 120.0                 ## "the first minutes in the world"
const MIN_SAMPLE_S := 3.0               ## (env overrides can't go below this)
const CRASH_SAMPLE_S := 15.0            ## the LAST session crashed/hung: report early — a PC that dies inside 2 min must still tell us
const MAX_BYTES := 1536                 ## a real report is ~600 bytes
const MAX_PER_KEY := 3                  ## per invite per server run (reconnect loops can't fill the file)
const MAX_PER_DAY := 500
const MAX_FILE_BYTES := 1048576         ## then → perf_reports.1.jsonl (the older one dropped)
const MAX_STR := 64
const SESSION_ENDS := ["ok", "crash", "hang"]
const MODES := ["vr", "desktop", "bot"]

## THE WHITELIST: key → type ("s" string ≤ MAX_STR, "i" int, "f" float, "b" bool) [+ lo, hi for numbers]
const KEYS := {
	"v": ["i", 0, 100], "app": ["s"], "mode": ["s"], "headset": ["b"],
	"gpu": ["s"], "gpu_vendor": ["s"], "gpu_type": ["s"], "vram_gb": ["i", 0, 512],
	"cpu_threads": ["i", 0, 1024], "ram_gb": ["f", 0.0, 4096.0], "os": ["s"],
	"renderer": ["s"], "preset": ["s"], "auto_pick": ["s"], "render_scale": ["f", 0.1, 4.0],
	"quality_level": ["i", 0, 50], "quality_level_max": ["i", 0, 50],
	"fps_avg": ["f", 0.0, 1000.0], "fps_p1": ["f", 0.0, 1000.0], "sample_s": ["f", 0.0, 3600.0],
	"first_frame_s": ["f", -1.0, 3600.0], "world_ready_s": ["f", -1.0, 3600.0], "last_session": ["s"],
}
## the server adds this one (the day it arrived — no clock time, no peer)
const SERVER_KEYS := ["day"]

var store_path := "user://perf_reports.jsonl"   ## (vars: the unit test points them at a scratch dir)
var sample_s := SAMPLE_S
var sent := false
var payload := {}                               ## the report as built (the debug panel / tests read it)
var send_fn: Callable                           ## (unit tests capture the bytes instead of the RPC)
var _ft := PackedFloat32Array()                 ## frame times (ms) in the window
var _t0_us := 0                                 ## the world became ready (usec), 0 = not yet
var _last_us := 0
var _world_ready_s := -1.0
var _qmax := 0
var _told_off := false
var _collects := false                          ## collects(), decided once at start (not re-parsing the args every frame)
## server
var _from_peer := {}                            ## peer_id -> true (one report per connection)
var _per_key := {}                              ## invite key -> count (memory only, never written)
var _day := ""
var _day_count := 0
var log_lines: Array = []                       ## server decisions (tests)

func _ready() -> void:
	name = "PerfReport"
	var e := OS.get_environment("IRIS_PERF_SAMPLE_S")
	if e != "": sample_s = maxf(float(e), MIN_SAMPLE_S)
	if is_inside_tree() and not multiplayer.peer_disconnected.is_connected(_gone):
		multiplayer.peer_disconnected.connect(_gone)
	_collects = collects()
	if not _collects: set_process(false)            # the server / a plain bot: no per-frame work at all

func _gone(id: int) -> void:
	_from_peer.erase(id)                        # (a new connection gets a new id anyway; this just keeps the dict small)

static func _settings(tree: SceneTree) -> Node:
	return tree.root.get_node_or_null("Settings") if tree else null

## sharing is ON (the player said yes)
func consent() -> bool:
	var s := _settings(get_tree())
	return s != null and bool(s.get_value("privacy", "perf_reports"))

## this process measures + may send: a player (not the server, not headless) — a bot only with IRIS_PERF_BOT=1
func collects() -> bool:
	var n = get_parent()
	if n == null or n.get("is_server") or n.arg("server") != "": return false
	if n.arg("bot") != "" or DisplayServer.get_name() == "headless": return OS.get_environment("IRIS_PERF_BOT") == "1"
	return true

func _process(_d: float) -> void:
	if sent or not _collects: return
	var now := Time.get_ticks_usec()
	if _t0_us == 0:
		if not _world_ready(): return
		_t0_us = now; _last_us = now; _world_ready_s = now / 1e6
		var g0 := _guard()
		if g0 and str(g0.get("last_session")) in ["crash", "hang"]: sample_s = minf(sample_s, CRASH_SAMPLE_S)
		return
	if (now - _t0_us) / 1e6 < sample_s:
		_ft.append((now - _last_us) / 1000.0); _last_us = now
		var g := _governor()
		if g: _qmax = maxi(_qmax, int(g.level))
		return
	# (past the window nothing more is recorded: the report is about the first minutes, and the list never grows)
	# the window is over: send once we're online (the report waits for a welcome) — only if the player said yes
	if not bool(get_parent().get("_accepted")): return
	if not consent():
		if not _told_off: _told_off = true; print("[perf] report NOT sent — sharing performance info is off (Settings ▸ Online)")
		return                                  # (turned on later this session ⇒ it goes then)
	payload = build(collect())
	var bytes := JSON.stringify(payload).to_utf8_buffer()
	sent = true; set_process(false)
	if send_fn.is_valid(): send_fn.call(bytes)
	else: report_up.rpc_id(1, bytes)
	print("[perf] report sent (%d bytes): %s" % [bytes.size(), ", ".join(payload.keys())])

func _world_ready() -> bool:
	var w = get_parent().get("world")
	if w == null or not is_instance_valid(w): return false
	var ld = w.get("_load")
	return not is_instance_valid(ld) or ld.state == "done"

func _guard() -> Node:
	var w = get_parent().get("world")
	return w.get_node_or_null("ClientGuard") if w and is_instance_valid(w) else null

func _governor() -> Node:
	var g := _guard()
	return g.get("governor") if g else null

## the raw facts on this PC (everything build() may keep — and nothing it wouldn't)
func collect() -> Dictionary:
	var s := _settings(get_tree())
	var gpu: Dictionary = s.gpu if s and not s.gpu.is_empty() else (GpuProfile.adapter() if DisplayServer.get_name() != "headless" else {})
	var sys := GpuProfile.system()
	var xr := XRServer.primary_interface
	var rig := str(get_parent()._rig_kind()) if get_parent().has_method("_rig_kind") else ""
	var headset := rig == "vr" or (xr != null and xr.is_initialized() and get_viewport().use_xr)
	var g := _guard(); var gov := _governor()
	var wd := get_tree().root.get_node_or_null("Watchdog")
	var fps := fps_stats(_ft)
	return {
		"v": VERSION, "app": BuildInfoRef.version(),
		"mode": "bot" if get_parent().arg("bot") != "" else ("vr" if headset else "desktop"), "headset": headset,
		"gpu": str(gpu.get("name", "")), "gpu_vendor": str(gpu.get("vendor_id", "")), "gpu_type": str(gpu.get("type_name", "")),
		"vram_gb": int(gpu.get("vram_gb", 0)), "cpu_threads": int(sys.threads), "ram_gb": float(sys.ram_gb),
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"renderer": RenderingServer.get_current_rendering_driver_name(),
		"preset": str(s.get_value("graphics", "preset")) if s else "", "auto_pick": str(s.get_value("graphics", "auto_pick")) if s else "",
		"render_scale": float(s.get_value("graphics", "render_scale")) if s else 1.0,
		"quality_level": int(gov.level) if gov else 0, "quality_level_max": _qmax,
		"fps_avg": fps[0], "fps_p1": fps[1], "sample_s": snappedf(fps[2], 0.1),
		"first_frame_s": snappedf(float(wd.first_drawn_ms) / 1000.0, 0.01) if wd and int(wd.get("first_drawn_ms")) >= 0 else -1.0,
		"world_ready_s": snappedf(_world_ready_s, 0.01),
		"last_session": str(g.get("last_session")) if g and g.get("last_session") != null else "ok",
	}
const BuildInfoRef := preload("res://scripts/build_info.gd")

## frame times (ms) → [avg fps, 1 %-low fps (the 99th-percentile frame), seconds measured]
static func fps_stats(ft: PackedFloat32Array) -> Array:
	if ft.is_empty(): return [0.0, 0.0, 0.0]
	var total := 0.0
	for x in ft: total += x
	var s := ft.duplicate(); s.sort()
	var p99: float = s[clampi(int(floor(s.size() * 0.99)), 0, s.size() - 1)]     # the frame the slowest 1 % are at or above
	return [snappedf(1000.0 * ft.size() / maxf(total, 0.001), 0.1), snappedf(1000.0 / maxf(p99, 0.001), 0.1), total / 1000.0]

## THE WHITELIST, both ends: only KEYS, each of its type, numbers clamped, strings short + plain (no path separators, no
## '@', ':' — nothing that can carry a path, an address or a handle). Anything else is dropped.
static func build(raw: Dictionary) -> Dictionary:
	var out := {}
	for k in KEYS:
		if not raw.has(k): continue
		var spec: Array = KEYS[k]; var v = raw[k]
		match spec[0]:
			"s":
				if not (v is String or v is StringName): continue
				out[k] = clean_str(str(v))
			"i":
				if not (v is int or v is float): continue
				out[k] = clampi(int(v), spec[1], spec[2])
			"f":
				if not (v is int or v is float) or is_nan(float(v)) or is_inf(float(v)): continue
				out[k] = snappedf(clampf(float(v), spec[1], spec[2]), 0.01)
			"b":
				if not v is bool: continue
				out[k] = v
	if out.has("last_session") and not out.last_session in SESSION_ENDS: out.last_session = "ok"
	if out.has("mode") and not out.mode in MODES: out.erase("mode")
	return out

static func clean_str(s: String) -> String:
	var t := RegEx.create_from_string("[^A-Za-z0-9 .,()+_\\-]").sub(s.strip_edges(), " ", true)
	t = RegEx.create_from_string("\\d{1,3}(\\.\\d{1,3}){3}").sub(t, "", true)       # (an IPv4-looking run: never kept)
	return RegEx.create_from_string(" {2,}").sub(t, " ", true).strip_edges().left(MAX_STR).strip_edges()

## ---------- the server ----------
@rpc("any_peer", "reliable")
func report_up(data: PackedByteArray) -> void:
	var n = get_parent()
	if not n.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not n.names.has(id) or not n._rate_ok(id, "action"): return
	var r := take(id, str(n._peer_key.get(id, "")), data)
	print("[perf] report from peer %d: %s" % [id, r])

## one report → "stored" | why it was refused (pure apart from the file; unit-tested)
func take(id: int, key: String, data: PackedByteArray, today := "") -> String:
	var r := _take(id, key, data, today if today != "" else Time.get_date_string_from_system(true))
	log_lines.append(r)
	if log_lines.size() > 50: log_lines.pop_front()
	return r

func _take(id: int, key: String, data: PackedByteArray, day: String) -> String:
	if data.size() > MAX_BYTES: return "refused: too big (%d > %d bytes)" % [data.size(), MAX_BYTES]
	if _from_peer.has(id): return "refused: already sent one this session"
	if key != "" and int(_per_key.get(key, 0)) >= MAX_PER_KEY: return "refused: %d already from this invite" % MAX_PER_KEY
	if day != _day: _day = day; _day_count = 0
	if _day_count >= MAX_PER_DAY: return "refused: %d today" % MAX_PER_DAY
	var parsed = JSON.parse_string(data.get_string_from_utf8())
	if not parsed is Dictionary: return "refused: not a report"
	var rep := build(parsed)
	if rep.is_empty() or int(rep.get("v", 0)) < 1: return "refused: not a report"
	_from_peer[id] = true
	if key != "": _per_key[key] = int(_per_key.get(key, 0)) + 1
	_day_count += 1
	rep["day"] = day
	append(store_path, JSON.stringify(rep))
	return "stored"

## one line onto the JSONL, rotated at MAX_FILE_BYTES (one older file kept: path minus .jsonl + .1.jsonl)
static func append(path: String, line: String, max_bytes := MAX_FILE_BYTES) -> void:
	var ap := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(ap.get_base_dir())
	if FileAccess.file_exists(path):
		var f0 := FileAccess.open(path, FileAccess.READ)
		var size := f0.get_length() if f0 else 0
		if f0: f0.close()
		if size + line.length() + 1 > max_bytes:
			var old := ap.get_basename() + ".1.jsonl"
			if FileAccess.file_exists(old): DirAccess.remove_absolute(old)
			DirAccess.rename_absolute(ap, old)
	var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	if f == null: push_warning("[perf] can't write %s" % path); return
	f.seek_end(); f.store_line(line); f.close()
