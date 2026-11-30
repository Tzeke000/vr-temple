extends Node
## THE SELF-UPDATER (updater-1107, Zeke 11-07 "go for it") — autoload `Updater`. Design: IRIS research/updater_design_2026-11-06.md;
## formats: harness tools/lumen_update/FORMAT.md; pure half: update_core.gd; the server half: update_serve.gd.
## Zeke's rules: the update is ALWAYS required to join (every release); ALWAYS ASK ("Update now? Yes / No"), never silent;
## Windows installs only (an install = a folder with installed.json + tools/lumen_launch.exe, made by LUMEN-Setup).
##
## Flow: the temple refuses my hello ("update required" / "version mismatch") → Net calls on_refused() → I open my OWN
## connection (own SceneMultiplayer at /root/Updater, same pinned DTLS cert, same invite) in the frozen UPDATER LANE (auth-step
## packets only: no RPC, no spawn, no world state) → manifest → VERIFY THE SIGNATURE ON THE BYTES → policy → stage into
## <install>/_update/ (per-chunk resume, every chunk + file hash-checked) → swap_plan.txt → ASK "Relaunch now / Later".
## (hub_update-1128, Zeke 11-28 decision 2: the download runs in the background WITHOUT a question; only the restart asks,
## and nothing ever quits by itself.) Relaunch now ⇒ tools/lumen_launch.exe --apply <every running pid> → quit; the stub
## swaps after we exit and starts the #191 Client --play (or the game); the new game calls confirm_boot() at the menu.
## THE #191 CLIENT (the launcher, Brand.LAUNCHER_EXE) runs this same autoload: it checks + downloads at boot (check(),
## start_download()), starts the game through the stub (play()) and is the ONE downloader while it runs — interface:
## IRIS hub9d_look/update_api.md. The two apps find each other by _update/launcher.pid + _update/game.pid.
const Core := preload("res://scripts/updater/update_core.gd")
const Brand := preload("res://scripts/brand.gd")

signal state_changed(text: String)
signal asked(text: String)                   ## a UI (desktop dialog / VR panel) shows it and calls answer(yes)
signal _answered(yes: bool)
signal info_changed(info: Dictionary)        ## the #191 Client's update bar binds to this (info())
signal staged(version: String)               ## downloaded + verified: show "Update ready — Relaunch now / Later"

var install_dir := ""         ## "" = not an updater install (dev run, the server, the tower's hand-copied build)
var installed := {}           ## the verified manifest of the installed release ({} = none)
var installed_seq := 0
var enabled := false
var busy := false
var last_error := ""
var state := "idle"           ## idle | checking | current | available | downloading | staged | failed  ("off" in info() when not enabled)
var progress := 0.0
var available := ""           ## the temple's newer release version, once seen
var got_bytes := 0
var total_bytes := 0
var is_launcher := false      ## this process is the #191 Client (by its exe name), not the game
var _later_seq := -1          ## "Later" was answered for this staged release: don't ask again for it
var _poll_t := 0.0
var _asking := false
var _dialog: ConfirmationDialog

func _ready() -> void:
	install_dir = _find_install()
	if install_dir == "":
		print("[update] not an updater install — self-update off (%s)" % ("editor/dev" if OS.has_feature("editor") else OS.get_name()))
		set_process(false); return
	var r := Core.read_installed(install_dir, Core.trusted_pems())
	if r.has("manifest"):
		installed = r.manifest; installed_seq = int(r.manifest.seq)
	elif r.has("error"):
		print("[update] installed.json REFUSED (%s) — treating this install as seq 0 (a full re-download)" % r.error)
	enabled = true
	is_launcher = OS.get_executable_path().get_file() == Brand.LAUNCHER_EXE or Core._arg("update-as-launcher") != ""
	_write_pid()
	print("[update] install %s: release seq %d (%s)" % [install_dir, installed_seq, str(installed.get("version", "none"))])
	var rb := install_dir.path_join(Core.UPD).path_join("rolled_back.txt")
	if FileAccess.file_exists(rb):
		var why := FileAccess.get_file_as_string(rb).strip_edges().left(200)
		DirAccess.remove_absolute(rb)
		_tell.call_deferred("the last update didn't start (%s), so the previous version was restored" % why)
	DirAccess.remove_absolute(_upd("relaunch.txt"))         # the relaunch that started us is done

## ---------------------------------------------------------------- the two apps (client + game) on one install
func _upd(f: String) -> String: return install_dir.path_join(Core.UPD).path_join(f)
func _pid_file() -> String: return _upd("launcher.pid" if is_launcher else "game.pid")

func _write_pid() -> void:
	DirAccess.make_dir_recursive_absolute(install_dir.path_join(Core.UPD))
	for f in [_pid_file(), _upd("staging.pid")] if state == "downloading" else [_pid_file()]:   # staging.pid: ONE downloader
		Core.write_atomic(f, str(OS.get_process_id()).to_utf8_buffer())

func _exit_tree() -> void:
	if enabled and _read_pid(_pid_file()) == OS.get_process_id(): DirAccess.remove_absolute(_pid_file())

## alive = the file was re-written in the last ALIVE_S (each app re-writes its own every 2 s). Not OS.is_process_running():
## it only knows processes THIS process started (Godot's process map), so the game could never see the client.
const ALIVE_S := 7
static func _read_pid(path: String, alive_s := ALIVE_S) -> int:
	if not FileAccess.file_exists(path) or Time.get_unix_time_from_system() - FileAccess.get_modified_time(path) > alive_s: return 0
	return maxi(0, FileAccess.get_file_as_string(path).strip_edges().to_int())

## the OTHER app's pid (0 = not running): the client asks for the game's, the game for the client's
func other_pid() -> int:
	return _read_pid(_upd("game.pid" if is_launcher else "launcher.pid")) if enabled else 0

## a complete staged plan on disk (by either app) → its seq (0 = none) / its version (FORMAT.md: line 2 seq, line 3 version)
func staged_seq() -> int: return _plan_line(1).trim_prefix("seq ").to_int()
func _plan_line(i: int) -> String:
	var t := FileAccess.get_file_as_string(_upd("swap_plan.txt"))
	return t.get_slice("\n", i) if t.ends_with("\nend\n") and FileAccess.file_exists(_upd("ready.lumen")) else ""

## every 2 s: a relaunch started by the other app ⇒ quit (the stub waits for us); a plan the client staged ⇒ the game asks
func _process(dt: float) -> void:
	if not enabled: return
	_poll_t += dt
	if _poll_t < 2.0: return
	_poll_t = 0.0
	_write_pid()
	var by := _read_pid(_upd("relaunch.txt"), 60)          # (written once by the app that relaunches, then it quits)
	if by > 0 and by != OS.get_process_id():
		print("[update] the other app is relaunching into the update — quitting so the files can be swapped"); _quit(); return
	if busy or state == "staged" or is_launcher: return
	var sq := staged_seq()
	if sq > installed_seq: _on_staged(sq, _plan_line(2).trim_prefix("version "))

func _quit() -> void:
	set_process(false)
	var ex := get_tree().root.get_node_or_null("XrExit")
	if ex: ex.request("update relaunch")
	else: get_tree().quit()

func info() -> Dictionary:
	return {"current": str(installed.get("version", "")), "available": available, "state": state if enabled else "off",
		"progress": progress, "mb": got_bytes / 1048576.0, "mb_total": total_bytes / 1048576.0, "error": last_error}

func _set_state(s: String) -> void:
	state = s; info_changed.emit(info())

func _find_install() -> String:
	var a := Core._arg("update-install")
	if a != "": return a.simplify_path()
	if OS.has_feature("editor") or OS.get_name() != "Windows": return ""
	var d := OS.get_executable_path().get_base_dir()
	return d if is_install(d) else ""

## an install = the stub + installed.json (LUMEN-Setup). (hubsetup-1128) The hub Setup installs only the #191 Client + the stub:
## no game, no installed.json ⇒ an install at seq 0 whose first check downloads the whole release. A hand-copied build (the
## game's exe, no installed.json) stays NOT an install.
static func is_install(d: String) -> bool:
	return FileAccess.file_exists(d.path_join("tools/lumen_launch.exe")) and (FileAccess.file_exists(d.path_join("installed.json"))
		or not FileAccess.file_exists(d.path_join(Brand.CLIENT_EXE)))

## the hub Setup's first start: the game itself isn't on disk yet (the client shows "downloading LUMEN", not "update")
func game_missing() -> bool: return enabled and not FileAccess.file_exists(install_dir.path_join(Brand.CLIENT_EXE))

## what the hello tells the temple (the seq gate: decision 1 — every release is required)
func hello_fields() -> Dictionary:
	return {"rs": installed_seq}

func _tell(t: String) -> void:
	print("[update] ", t)
	state_changed.emit(t)
	var net := get_node_or_null("/root/Net")
	if net and net.has_method("_notice"): net._notice(t)

## ---------------------------------------------------------------- the new game reached the menu
func confirm_boot() -> bool:
	if install_dir == "": return false
	var u := install_dir.path_join(Core.UPD)
	var j := FileAccess.get_file_as_string(u.path_join("journal.txt"))
	if not j.contains("\nstate pending_boot\n"): return false     # (a `swapping` journal is the stub's — never touched here)
	for d in ["backup", "files", "chunks"]: Core.rm_tree(u.path_join(d))
	for f in ["journal.txt", "ready.lumen", "swap_plan.txt"]: DirAccess.remove_absolute(u.path_join(f))
	print("[update] confirmed: release seq %d boots — backup + staging removed" % installed_seq)
	return true

## ---------------------------------------------------------------- Net: the temple said no
func on_refused(reason: String, host: String, port: int) -> void:
	if busy: return
	if not enabled:
		_tell("the temple runs a newer LUMEN — ask Zeke for the new %s" % Brand.SETUP_EXE); return
	if other_pid() > 0:            # ONE downloader: the #191 Client is open, it fetches it; _process asks once it's staged
		_tell("the temple needs the new %s — the %s is downloading it; you'll be asked to relaunch" % [Brand.NAME, Brand.LAUNCHER_NAME]); return
	run_update(LaneSource.new(self, host, port))

## ---------------------------------------------------------------- the #191 Client's calls (update_api.md)
func _lane() -> LaneSource:
	var S := get_node_or_null("/root/Settings")
	return LaneSource.new(self, str(S.get_value("net", "address")) if S else "", int(S.get_value("net", "port")) if S else 0)

## boot + every 30 min: ask the temple; downloads by itself when update/auto_download is on (default)
func check() -> String:
	if not enabled or busy: return state if enabled else "off"
	var S := get_node_or_null("/root/Settings")
	var auto: bool = S == null or S.get_value("update", "auto_download") in [null, true]
	return await run_update(_lane(), auto)

func start_download() -> String:
	if not enabled or busy: return state
	return await run_update(_lane(), true)

## Play: through the stub (its on-launch rollback check), else LUMEN.exe beside us. → pid or -1
func play(args: Array = []) -> int:
	var dir := install_dir if install_dir != "" else OS.get_executable_path().get_base_dir()
	var stub := dir.path_join("tools/lumen_launch.exe")
	return OS.create_process(stub if FileAccess.file_exists(stub) else dir.path_join(Brand.CLIENT_EXE), args)

func wants_play() -> bool: return Core._arg("play") != ""

## the whole client flow over any source (the lane, or DirSource in tests). download=false stops at "available".
## → "current" | "available" | "staged" | "failed"
func run_update(src, download := true) -> String:
	busy = true; last_error = ""; _set_state("checking")
	var res := await _run(src, download)
	if src.has_method("close"): src.close()
	if _read_pid(_upd("staging.pid")) == OS.get_process_id(): DirAccess.remove_absolute(_upd("staging.pid"))
	busy = false
	if res == "staged": await _on_staged(staged_seq(), _plan_line(2).trim_prefix("version "))
	else: _set_state(res)
	return state

func _run(src, download: bool) -> String:
	_tell("checking for an update…")
	var blob: PackedByteArray = await src.manifest()
	if blob.is_empty(): return _fail("couldn't reach the update lane (%s)" % src.err)
	var r := Core.open_envelope(blob, Core.trusted_pems())          # the SIGNATURE first, on the bytes
	if r.has("error"): return _fail("update refused: " + r.error)
	var m: Dictionary = r.manifest
	var pol := Core.check_policy(m, installed_seq)
	if pol.has("error"): return _fail("update refused: " + pol.error)
	if pol.status == "current":
		_tell("this game is the temple's current release (%s)" % str(m.version)); return "current"
	available = str(m.version)
	if staged_seq() == int(m.seq): return "staged"           # already downloaded (by either app)
	var other := _read_pid(_upd("staging.pid"))
	if not download or (other > 0 and other != OS.get_process_id()):
		_tell("%s %s is available%s" % [Brand.NAME, available, " — the other window is downloading it" if download else ""]); return "available"
	_set_state("downloading"); _write_pid()
	if not await stage(src, m, blob): return "failed"
	_tell("update %s downloaded and checked" % available)
	return "staged"

## staged: tell the UI; the GAME asks "Relaunch now / Later" (the client shows its own card + applies before Play)
func _on_staged(seq: int, version: String) -> void:
	progress = 1.0; _set_state("staged"); staged.emit(version)
	if is_launcher or seq == _later_seq: return
	if await ask("%s %s is downloaded. Relaunch now to update? (Later = keep playing; it's applied when you next start)" % [Brand.NAME, version]):
		relaunch_now()
	else:
		_later_seq = seq
		_tell("relaunch later — the update stays ready")

## apply the staged update: the stub waits for this app AND the other one (both hold install files), swaps, then starts the
## #191 Client with --play (or the game, on an install without the client). This process quits; the other quits on sight.
func relaunch_now() -> bool:
	if staged_seq() == 0: return false
	var pids := [str(OS.get_process_id())]
	if other_pid() > 0: pids.append(str(other_pid()))
	var args := ["--apply", ",".join(pids)]
	var client := FileAccess.file_exists(install_dir.path_join(Brand.LAUNCHER_EXE))
	if client: args = ["--start", Brand.LAUNCHER_EXE] + args + ["--play"]
	var stub := install_dir.path_join("tools/lumen_launch.exe")
	if Core._arg("update-stub") != "" and Core.test_switches_allowed(): stub = Core._arg("update-stub")
	relaunch_cmd = [stub] + args
	if (test_no_restart or Core._arg("update-no-restart") != "") and Core.test_switches_allowed():
		print("[update] relaunch skipped (test): %s %s" % [stub, " ".join(args)]); return true
	Core.write_atomic(_upd("relaunch.txt"), str(OS.get_process_id()).to_utf8_buffer())
	var pid := OS.create_process(stub, args)
	if pid <= 0:
		DirAccess.remove_absolute(_upd("relaunch.txt")); _fail("couldn't start the updater (%s)" % stub); return false
	print("[update] swap stub started (pid %d, waits for %s) — quitting so it can swap the files" % [pid, ",".join(pids)])
	_quit()
	return true

func _fail(t: String) -> String:
	last_error = t
	_tell(t + " — you can still ask Zeke for the new %s" % Brand.SETUP_EXE)
	_set_state("failed")
	return "failed"

## ---------------------------------------------------------------- ask (decision 3: ALWAYS ask)
var test_answer := ""          ## unit tests: "yes" / "no" (honoured only in a test build, like --update-yes)
var test_no_restart := false   ## unit tests: stage, don't start the stub / quit
var relaunch_cmd := []         ## the last relaunch_now() command line (stub + args)
func ask(text: String) -> bool:
	if test_answer != "" and Core.test_switches_allowed():
		print("[update] ASK: %s → %s (test)" % [text, test_answer]); return test_answer == "yes"
	if Core._arg("update-yes") != "" and Core.test_switches_allowed():
		var after := float(Core._arg("update-yes-after")) if Core._arg("update-yes-after") != "" else 0.0
		if after > 0.0:                          # (updfix-1111) a friend who reads the question before answering (mp/updatemp U8)
			print("[update] ASK: %s → yes in %.0f s (--update-yes-after, test build)" % [text, after])
			await get_tree().create_timer(after).timeout
		print("[update] ASK: %s → yes (--update-yes, test build)" % text); return true
	if Core._arg("update-no") != "" and Core.test_switches_allowed():
		print("[update] ASK: %s → no (--update-no, test build)" % text); return false
	_asking = true
	_tell(text + " (Relaunch now / Later — in VR: left X / left Y; on the desktop: the dialog or the Y / N keys)")
	asked.emit(text)                             # (after the notice: the VR rig keeps its own question + buttons in view)
	if DisplayServer.get_name() != "headless":
		_dialog = ConfirmationDialog.new()
		_dialog.title = Brand.NAME + " update"; _dialog.dialog_text = text
		_dialog.ok_button_text = "Relaunch now"; _dialog.cancel_button_text = "Later"
		_dialog.confirmed.connect(func(): answer(true))
		_dialog.canceled.connect(func(): answer(false))
		# (updfix-1111) the dialog is its own (exclusive) window: key presses go to IT, never to my _unhandled_key_input — the
		# proof's 116 Y presses did nothing while Enter (its focused Yes button) answered at once. The text promises Y / N.
		_dialog.window_input.connect(_dialog_key)
		add_child(_dialog); _dialog.popup_centered()
	var yes: bool = await _answered
	return yes

func is_asking() -> bool: return _asking

func answer(yes: bool) -> void:
	if not _asking: return
	_asking = false
	if is_instance_valid(_dialog): _dialog.queue_free()
	print("[update] answer: %s" % ("yes" if yes else "no"))
	_answered.emit(yes)

func _unhandled_key_input(e: InputEvent) -> void:
	_dialog_key(e)

func _dialog_key(e: InputEvent) -> void:
	if _asking and e is InputEventKey and e.pressed and not e.echo:
		var k := (e as InputEventKey).keycode
		var pk := (e as InputEventKey).physical_keycode
		if k == KEY_Y or (k == KEY_NONE and pk == KEY_Y): answer(true)
		elif k == KEY_N or (k == KEY_NONE and pk == KEY_N): answer(false)

## ---------------------------------------------------------------- stage (the game runs on meanwhile; ≤ ~8 ms of work a frame)
var _slice := 0
func _yield() -> void:
	if Time.get_ticks_msec() - _slice > 8:
		await get_tree().process_frame
		_slice = Time.get_ticks_msec()

const RETRIES := 5
const RETRY_WAIT_S := [3.0, 10.0, 20.0, 40.0, 60.0]
var retry_wait_scale := 1.0      ## unit tests: 0.01
## a lane error worth a fresh connection (a dead link, an idle/busy temple) — not a refusal (bad invite, a newer release, …)
static func retryable(err: String) -> bool:
	for w in ["went quiet", "closed the update lane", "a piece was lost", "can't open a connection", "said: idle", "busy updating",
			"already downloading", "update session too long", "link dropped"]:
		if w in err: return true
	return false

static func _can_reopen(src) -> bool:
	return src.has_method("reopen") and (not ("can_reopen" in src) or bool(src.can_reopen))

func stage(src, m: Dictionary, blob: PackedByteArray) -> bool:
	var u := install_dir.path_join(Core.UPD)
	var cdir := u.path_join("chunks")
	DirAccess.make_dir_recursive_absolute(cdir)
	DirAccess.remove_absolute(u.path_join("swap_plan.txt"))          # an older plan must never meet newer files
	var d := Core.diff(install_dir, m, installed)
	var have := Core.local_chunks(installed)
	var need := []
	var seen := {}
	_slice = Time.get_ticks_msec()
	_tell("preparing the update (checking the files you have)…")
	for f in d.changed:
		for c in f.chunks:
			if seen.has(c.id): continue
			seen[c.id] = true
			if int(c.size) == 0 or FileAccess.file_exists(cdir.path_join(c.id)): continue   # resume: kept only once verified
			if have.has(c.id):
				var h: Array = have[c.id]
				if Core.read_local_chunk(install_dir.path_join(h[0]), h[1], h[2], c.id).size() == int(c.size): continue
			need.append(c)
			await _yield()
	var total := 0
	var new_bytes := 0
	for c in need: total += int(c.get("csize", c.size))
	total_bytes = total; got_bytes = 0
	for f in d.changed: new_bytes += int(f.size)
	var free := DirAccess.open(install_dir).get_space_left() if DirAccess.open(install_dir) else -1
	if free >= 0 and free < total + new_bytes + (16 << 20):
		_fail("not enough disk space for the update (%d MB needed)" % ((total + new_bytes) >> 20)); return false
	_tell("downloading the update: %d pieces, %.1f MB" % [need.size(), total / 1048576.0])
	if src.has_method("plan"): src.plan(need.map(func(c): return [str(c.id), int(c.get("csize", -1))]))   # (updfix-1111) pipelined
	var done := 0
	var got := 0
	var last_pct := -10
	var t_dl := Time.get_ticks_msec()
	var fails := 0
	for c in need:
		var body: PackedByteArray = await src.chunk(str(c.id), int(c.get("csize", -1)))
		# (updfix-1111) A DEAD OR STALLED LANE IS RETRIED HERE, not at the next restart: the proof's link died while the question
		# was on screen (the old server's 30 s idle) and once mid-download at 75 %. Every verified piece is already on disk, so a
		# fresh connection resumes from the piece that failed. RETRIES in a row (any finished piece resets the count).
		while body.is_empty() and fails < RETRIES and _can_reopen(src) and retryable(src.err):
			fails += 1
			var wait: float = RETRY_WAIT_S[mini(fails - 1, RETRY_WAIT_S.size() - 1)] * retry_wait_scale
			_tell("the download stopped (%s) — reconnecting in %d s (try %d of %d)…" % [src.err, int(wait), fails, RETRIES])
			await get_tree().create_timer(wait).timeout
			if await src.reopen(int(m.seq)):
				print("[update] update lane reopened — resuming at piece %d of %d" % [done + 1, need.size()])
				body = await src.chunk(str(c.id), int(c.get("csize", -1)))
		if body.is_empty(): _fail("the download stopped (%s) — it continues where it left off next time" % src.err); return false
		fails = 0
		if c.has("csize") and body.size() != int(c.csize): _fail("a downloaded piece had the wrong size — refused"); return false
		var dec := Core.decode_chunk(body, str(c.id), int(c.size), str(m.codec))
		if not dec.ok: _fail("a downloaded piece failed its signed hash — refused"); return false
		if not Core.write_atomic(cdir.path_join(c.id), dec.data): _fail("couldn't write the update to disk"); return false
		done += 1; got += body.size()
		progress = float(got) / max(1, total); got_bytes = got
		info_changed.emit(info())
		var pct := int(progress * 100.0)
		if pct >= last_pct + 10:
			last_pct = pct; state_changed.emit("downloading the update: %d%%" % pct); print("[update] %d%% (%d/%d pieces)" % [pct, done, need.size()])
		await _yield()
	var dl_s := maxf((Time.get_ticks_msec() - t_dl) / 1000.0, 0.001)
	print("[update] downloaded %.1f MB in %.0f s = %.2f MB/s" % [got / 1048576.0, dl_s, got / 1048576.0 / dl_s])
	_tell("checking the update…")
	for f in d.changed:
		if not await _assemble(u, f, have): return false
	if not Core.write_atomic(u.path_join("ready.lumen"), blob): _fail("couldn't write the update to disk"); return false
	if not Core.write_atomic(u.path_join("swap_plan.txt"), Core.swap_plan_text(m, d).to_utf8_buffer()):
		_fail("couldn't write the update to disk"); return false
	print("[update] staged seq %d: %d files changed, %d removed, %d pieces downloaded" % [int(m.seq), d.changed.size(), d.removed.size(), need.size()])
	return true

func _assemble(u: String, f: Dictionary, have: Dictionary) -> bool:
	var dst := u.path_join("files").path_join(str(f.path))
	if FileAccess.file_exists(dst) and Core.sha256_file(dst) == str(f.sha256): return true
	DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
	var out := FileAccess.open(dst + ".tmp", FileAccess.WRITE)
	if out == null: _fail("couldn't write the update to disk"); return false
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	for c in f.chunks:
		var data := PackedByteArray()
		var cp := u.path_join("chunks").path_join(str(c.id))
		if int(c.size) == 0: data = PackedByteArray()
		elif FileAccess.file_exists(cp): data = FileAccess.get_file_as_bytes(cp)
		elif have.has(c.id): data = Core.read_local_chunk(install_dir.path_join(have[c.id][0]), have[c.id][1], have[c.id][2], str(c.id))
		if data.size() != int(c.size) or Core.sha256_bytes(data) != str(c.id):
			out.close(); DirAccess.remove_absolute(dst + ".tmp")
			if FileAccess.file_exists(cp): DirAccess.remove_absolute(cp)   # a bad staged piece is dropped, so the retry fetches it again
			_fail("a piece of %s is missing or damaged — try the update again" % str(f.path)); return false
		if data.size() > 0: h.update(data)
		out.store_buffer(data)
		await _yield()
	out.close()
	if h.finish().hex_encode() != str(f.sha256):
		DirAccess.remove_absolute(dst + ".tmp")
		_fail("%s assembled to the wrong hash — refused" % str(f.path)); return false
	if FileAccess.file_exists(dst): DirAccess.remove_absolute(dst)
	return DirAccess.rename_absolute(dst + ".tmp", dst) == OK

## ================================================================ sources
## files on disk (tests; and a future "update from a folder") — <dir>/<channel>/manifest.lumen + <dir>/chunks/xx/<id>
class DirSource extends RefCounted:
	var dir := ""
	var channel := "stable"
	var err := ""
	var fetches := 0
	func _init(d: String) -> void: dir = d
	func manifest() -> PackedByteArray:
		var p := dir.path_join(channel).path_join("manifest.lumen")
		if not FileAccess.file_exists(p): err = "no manifest"; return PackedByteArray()
		return FileAccess.get_file_as_bytes(p)
	var fail_after := -1           ## tests: the link "drops" after this many chunks
	var can_reopen := false        ## tests: true = stage() may reconnect (reopen) after a drop, like the lane
	var reopens := 0               ## tests: reopen() calls (a reopened link no longer drops)
	var reopen_ok := true
	func reopen(_seq: int) -> bool:
		reopens += 1; err = "" if reopen_ok else "link dropped (test)"
		if reopen_ok: fail_after = -1
		return reopen_ok
	func chunk(id: String, _csize: int) -> PackedByteArray:
		if fail_after >= 0 and fetches >= fail_after: err = "link dropped (test)"; return PackedByteArray()
		fetches += 1
		var p := dir.path_join("chunks").path_join(id.left(2)).path_join(id)
		if not FileAccess.file_exists(p): err = "missing chunk"; return PackedByteArray()
		return FileAccess.get_file_as_bytes(p)

## the frozen updater lane on the temple's own DTLS port (update_core.gd OP_*): my own SceneMultiplayer, auth step only
class LaneSource extends RefCounted:
	signal _pkt
	var owner_node: Node
	var host := ""
	var port := 0
	var err := ""
	var mp: SceneMultiplayer
	var welcome := {}
	var mbuf := PackedByteArray()
	var mtotal := -1
	var dead := false
	var last_rx := 0
	## (updfix-1111) PIPELINED ACROSS PIECES. The lane is ENet-reliable: at most its 64 KB window is in flight per round trip,
	## and a round trip includes a FRAME on each side (the socket is serviced once a frame). Fetching piece by piece left
	## the pipe empty for a whole round trip at every piece boundary; now up to WINDOW part requests stay queued at the
	## server ACROSS pieces, in the stage()'s order (plan()). Measured (mp/updatebench.py, 60 fps server): a 4 fps client
	## went 0.13 → see the report; the wire is unchanged (same GET_PART requests, ≤ WINDOW queued < the server's MAX_QUEUE).
	var _plan: Array = []           ## [[id, nparts]] still to return, in order; _plan[0] = the next chunk() answer
	var _bufs := {}                 ## id → {part index: bytes} for requested pieces
	var _req_i := 0                 ## the _plan entry being requested
	var _req_p := 0                 ## its next part
	var _inflight := 0              ## part requests sent, not answered yet
	const WINDOW := 16
	const IDLE_MS := 30000

	func _init(n: Node, h: String, p: int) -> void:
		owner_node = n; host = h; port = p

	func _open() -> bool:
		if mp != null: return not dead
		mp = SceneMultiplayer.new()
		mp.allow_object_decoding = false
		mp.server_relay = false
		mp.auth_timeout = 0                       # the lane stays in the auth step; my own idle timer below
		mp.auth_callback = _on_auth
		mp.peer_authenticating.connect(_on_authenticating)
		mp.peer_authentication_failed.connect(func(_id): dead = true; err = err if err != "" else "the temple closed the update lane"; _pkt.emit())
		mp.server_disconnected.connect(func(): dead = true; err = err if err != "" else "the temple closed the update lane"; _pkt.emit())
		var peer := ENetMultiplayerPeer.new()
		if peer.create_client(host, port) != OK: err = "can't open a connection"; dead = true; return false
		var net := owner_node.get_node_or_null("/root/Net")
		if net == null or net._secure_client(peer) != OK: err = "no pinned temple certificate"; dead = true; return false
		owner_node.get_tree().set_multiplayer(mp, owner_node.get_path())
		mp.multiplayer_peer = peer
		last_rx = Time.get_ticks_msec()
		while welcome.is_empty() and not dead:
			if not await _wait(): return false
		return not dead

	## (updfix-1111) a FRESH connection after the old one died (idle, a stalled link, the temple restarting): the pieces
	## already verified are on disk, so the stage() loop resumes at the piece that failed. false (err set) if it can't
	## connect, or the temple now serves another release than `seq` (that needs a fresh manifest — the next run).
	func reopen(seq: int) -> bool:
		close()
		mp = null; dead = false; err = ""; welcome = {}; mbuf = PackedByteArray(); mtotal = -1
		_bufs = {}; _req_i = 0; _req_p = 0; _inflight = 0
		if not await _open(): return false
		if int(welcome.get("seq", 0)) != seq:
			err = "the temple now serves another release — restart the game to get it"; dead = true; return false
		return true

	func _on_authenticating(id: int) -> void:
		if id != 1: return
		var S := owner_node.get_node_or_null("/root/Settings")
		var hello := {"proto": Core.LANE_PROTO, "seq": owner_node.installed_seq, "version": str(owner_node.installed.get("version", "")),
			"code": str(S.get_value("net", "join_code")) if S else "", "name": str(S.get_value("profile", "name")) if S else ""}
		mp.send_auth(1, Core.lane_packet(Core.OP_HELLO, JSON.stringify(hello).to_utf8_buffer()))

	func _on_auth(id: int, data: PackedByteArray) -> void:
		if id != 1 or not Core.is_lane(data) or data.size() > Core.PART + 64: return
		last_rx = Time.get_ticks_msec()
		var op := data[4]
		var pl := data.slice(5)
		match op:
			Core.OP_WELCOME:
				var w = JSON.parse_string(pl.get_string_from_utf8())
				welcome = w if w is Dictionary else {"seq": 0}
			Core.OP_MANIFEST:
				if pl.size() >= 8:
					mtotal = pl.decode_u32(0)
					if pl.decode_u32(4) == mbuf.size(): mbuf.append_array(pl.slice(8))
			Core.OP_PART:
				if pl.size() >= 40:
					var cid := pl.slice(0, 32).hex_encode()
					var i := pl.decode_u32(32)
					if _bufs.has(cid) and not _bufs[cid].has(i):
						_bufs[cid][i] = pl.slice(40)
						_inflight = maxi(0, _inflight - 1)
						for e in _plan:                       # a piece whose size the manifest didn't say: learn its part count
							if e[0] == cid:
								if int(e[1]) <= 0: e[1] = maxi(1, pl.decode_u32(36))
								break
			Core.OP_ERROR:
				err = "the temple said: " + pl.get_string_from_utf8().left(200); dead = true
		_pkt.emit()

	## wait for the next packet (or a frame); false once the lane is dead / idle too long
	func _wait() -> bool:
		await owner_node.get_tree().process_frame
		if not dead and Time.get_ticks_msec() - last_rx > IDLE_MS: err = "the update lane went quiet"; dead = true
		return not dead

	func manifest() -> PackedByteArray:
		if not await _open(): return PackedByteArray()
		if int(welcome.get("seq", 0)) <= 0: err = "the temple has no update published"; return PackedByteArray()
		var size := int(welcome.get("size", 0))
		if size <= 0 or size > Core.MAX_ENVELOPE: err = "bad manifest size"; return PackedByteArray()
		while mbuf.size() < size:
			var asked_at := mbuf.size()
			mp.send_auth(1, Core.lane_packet(Core.OP_GET_MANIFEST, Core.u32(asked_at)))
			while mbuf.size() == asked_at and not dead:
				if not await _wait(): return PackedByteArray()
			if dead: return PackedByteArray()
		return mbuf.slice(0, size)

	static func _nparts(csize: int) -> int:
		return maxi(1, ceili(maxi(csize, 1) / float(Core.PART))) if csize >= 0 else -1

	## the pieces stage() will ask for, in order ([[id, csize]]) — lets requests run ahead across piece boundaries
	func plan(list: Array) -> void:
		_plan = []
		for e in list: _plan.append([str(e[0]), _nparts(int(e[1]))])
		_bufs = {}; _req_i = 0; _req_p = 0; _inflight = 0

	func _pump() -> void:
		while _inflight < WINDOW and _req_i < _plan.size():
			var e: Array = _plan[_req_i]
			if int(e[1]) > 0 and _req_p >= int(e[1]): _req_i += 1; _req_p = 0; continue
			if int(e[1]) <= 0 and _req_p > 0: break     # (size unknown: part 0 first, the reply says how many)
			if not _bufs.has(e[0]): _bufs[e[0]] = {}
			var p: PackedByteArray = str(e[0]).hex_decode(); p.append_array(Core.u32(_req_p))
			mp.send_auth(1, Core.lane_packet(Core.OP_GET_PART, p))
			_req_p += 1; _inflight += 1
			if int(e[1]) > 0 and _req_p >= int(e[1]): _req_i += 1; _req_p = 0

	func chunk(id: String, csize: int) -> PackedByteArray:
		if dead or mp == null: return PackedByteArray()
		if _plan.is_empty() or _plan[0][0] != id:      # not the planned next piece: fetch just this one
			_plan = [[id, _nparts(csize)]]; _bufs = {}; _req_i = 0; _req_p = 0; _inflight = 0
		if _inflight == 0: last_rx = Time.get_ticks_msec()   # (silence counts from the request, not from the question on screen)
		var e: Array = _plan[0]
		while not dead:
			_pump()
			if int(e[1]) > 0 and _bufs.has(id) and _bufs[id].size() >= int(e[1]): break
			if not await _wait(): return PackedByteArray()
		if dead: return PackedByteArray()
		var got: Dictionary = _bufs[id]
		var out := PackedByteArray()
		for i in int(e[1]):
			if not got.has(i): err = "a piece was lost"; return PackedByteArray()
			out.append_array(got[i])
		_bufs.erase(id); _plan.pop_front(); _req_i = maxi(0, _req_i - 1)
		return out

	func close() -> void:
		if mp and mp.multiplayer_peer:
			if not dead: mp.send_auth(1, Core.lane_packet(Core.OP_BYE))
			mp.multiplayer_peer.close()
			mp.multiplayer_peer = OfflineMultiplayerPeer.new()
