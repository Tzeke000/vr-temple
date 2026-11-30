extends Node
## CLEAN VR EXIT (exitcrash-1106, Zeke 11-05: "exiting the game crashes SteamVR — 'quit or restart SteamVR?'").
## Evidence on the tower (vrserver.previous.txt + the Application event log, 11-04/11-05):
##  A) a quit FROM THE GAME (window close / Alt-F4 / get_tree().quit) went straight into Godot's shutdown: OpenXR's
##     destroy_session() runs while the session is still FOCUSED/VISIBLE ("TODO … we could be pulling the rug from under
##     rendering", openxr_api.cpp) — xrEndSession outside STOPPING, swapchains freed, the D3D12 device torn down right
##     after. 21:06:03.821 "Transition from VRApplication_OpenXRScene to …Instance" → 21:06:04.924 vrserver "Exception
##     c0000005" (nvwgf2umx.dll, the NVIDIA D3D driver INSIDE vrserver) → VRIris itself dies in ntdll 5 s later; the next
##     SteamVR start "Not loading driver slimevr/gamepad because it was blocked by a previous safe mode event".
##  B) a quit FROM STEAMVR (dashboard / "quit all"): 21:39:28 "Sending Quit event to process VRIris" → 21:39:33 "Kill
##     process VRIris because it didn't quit in time". Godot ends the session on STOPPING but never quits on EXITING
##     (it only emits instance_exiting) and ignores INSTANCE_LOSS_PENDING — the game sat there until SteamVR killed it.
## So every way out goes through request():
##   1. stop rendering into the headset (main viewport use_xr = false) and let the in-flight frames drain
##      (≥ 3 frame_post_draw: the renderer is done with every swapchain image)
##   2. shut OpenXR down OURSELVES (XRInterface.uninitialize → xrEndSession / xrDestroySwapchain / xrDestroySession /
##      xrDestroyInstance) while the renderer and its device are still fully alive — not in the engine's teardown order
##   3. a couple more frames, close the network peer, then END THE PROCESS (FAST_EXIT — the engine teardown after
##      quit() corrupts the heap, see step 3 below; IRIS_EXIT_TEARDOWN=1 ⇒ get_tree().quit(code) as before)
## A watchdog THREAD hard-exits after HARD_S if any OpenXR call hangs (e.g. vrserver already gone) — SteamVR kills an app
## that doesn't quit within 5 s, so a stuck exit must end itself first.
## Godot can't call xrRequestExitSession from script (not bound in 4.7); with it the runtime would walk the session
## through STOPPING first. If SteamVR still crashes after this, that native call (a small GDExtension) is the next step.
const DRAIN_FRAMES := 3
const AFTER_FRAMES := 2
const HARD_S := 3.5                  ## < SteamVR's 5 s "didn't quit in time" kill
const FAST_EXIT := true              ## end the process after the clean OpenXR shutdown (see request() step 3)
var on_quit: Callable                ## (unit test) called with the exit code INSTEAD of quitting / ending the process
var exiting := false
var reason := ""
var xr: XRInterface = null
var _hard: Thread = null
var _hard_stop := false

func _ready() -> void:
	name = "XrExit"
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false            # a window close comes to me first (NOTIFICATION_WM_CLOSE_REQUEST)
	xr = XRServer.find_interface("OpenXR")
	if xr and xr.has_signal("instance_exiting"):
		xr.connect("instance_exiting", func(): request("runtime: session EXITING"))
		xr.connect("session_loss_pending", func(): request("runtime: session LOSS_PENDING"))
		xr.connect("session_stopping", func(): print("[exit] runtime: session STOPPING (Godot ends the session; waiting for EXITING or READY)"))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST: request("window close")

## THE way to quit the game in VR (anything that used get_tree().quit() in a player build should call this)
func request(why: String, code := 0) -> void:
	if exiting: return
	exiting = true; reason = why
	var st := _state()
	print("[exit] requested by %s — session state %d; clean OpenXR shutdown before quitting" % [why, st])
	_hard = Thread.new(); _hard.start(_hard_exit.bind(code))
	var g := get_tree().root.find_child("ClientGuard", true, false)
	if g and g.has_method("clean_exit"): g.clean_exit()     # this was a quit, not a crash (session.lock)
	var vp := get_tree().root
	if vp.use_xr:
		vp.use_xr = false                      # 1. no more frames into the swapchains
		for i in DRAIN_FRAMES: await RenderingServer.frame_post_draw
		print("[exit] headset rendering stopped, %d frames drained" % DRAIN_FRAMES)
	if xr and xr.is_initialized():
		xr.uninitialize()                      # 2. OpenXR down while the renderer is alive
		print("[exit] OpenXR shut down (session + swapchains + instance destroyed)")
	for i in AFTER_FRAMES: await get_tree().process_frame
	var mp := get_tree().get_multiplayer().multiplayer_peer
	if mp and not (mp is OfflineMultiplayerPeer): mp.close()   # tell the server we left (a kill sends nothing)
	_hard_stop = true
	if on_quit.is_valid(): on_quit.call(code); return
	if OS.get_environment("IRIS_EXIT_TEARDOWN") == "1" or not FAST_EXIT:
		print("[exit] quitting (code %d, full engine teardown)" % code)
		get_tree().quit(code)                   # 3. (the engine's own teardown — see FAST_EXIT)
		return
	# 3. FAST EXIT. The engine's teardown after quit() CORRUPTS THE HEAP in this project (exitcrash-1106, every exit,
	#    desktop too, no XR needed: Linux/Vulkan aborts "corrupted size vs. prev_size" / "double free" right after the
	#    ObjectDB cleanup, rc 134 — a bare project on the same binary quit clean 3/3, this one aborted 9/9; Windows = the VRIris.exe ntdll
	#    0xc0000005 @ 0x2faad on EVERY exit since 10-28). Everything that matters is already done: settings are saved on
	#    every change, session.lock removed, the OpenXR session + instance destroyed above. So end the process here.
	#    Windows: OS.kill(self) = TerminateProcess(self, 0) ⇒ exit code 0, no crash report. Linux: SIGKILL (rc 137).
	#    A WORKAROUND, not the fix — the corruption's source is still open (IRIS_EXIT_TEARDOWN=1 = the old teardown).
	printerr("[exit] quitting (code %d) — fast exit, engine teardown skipped" % code)   # printerr: flushes the log file
	OS.kill(OS.get_process_id())

func _state() -> int:
	return xr.get_session_state() if xr and xr.has_method("get_session_state") else -1

func _hard_exit(code: int) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(HARD_S * 1000.0):
		if _hard_stop: return
		OS.delay_msec(50)
	if _hard_stop: return
	printerr("[exit] clean exit stuck %.1f s (%s) — hard exit" % [HARD_S, reason])
	OS.kill(OS.get_process_id())

func _exit_tree() -> void:
	_hard_stop = true
	if _hard and _hard.is_started(): _hard.wait_to_finish()
