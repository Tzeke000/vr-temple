class_name XrSession
## VR FRAME PACING + SESSION HYGIENE (research 10-23 §0 / §1.4, Godot "A better XR start script"):
##  · ask the headset for its refresh rate (Settings graphics/vr_hz cap) and run PHYSICS at the same rate —
##    a mismatch makes held things and the body judder (physics ticks ≠ frames)
##  · VSync OFF in VR: OpenXR paces frames; a 60 Hz desktop mirror would otherwise throttle the headset
##  · foveated rendering actually ON: Mobile/Forward+ need viewport.vrs_mode = VRS_XR, and glow disables it
##  · headset off / app hidden ⇒ pause my mic (NOT for a system menu — Voice.xr_should_pause); recenter ⇒ re-centre
##    (deferred to headset_watch.gd's re-anchor since 10-30)

static func setup(rig: Node3D) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null or not xr.is_initialized(): return
	var vp := rig.get_viewport()
	vp.vrs_mode = Viewport.VRS_XR
	vp.physics_object_picking = false       # mouse picking can't work in stereo (Godot warned on Zeke's first run 10-25); the laser is XR Tools'
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for we in rig.get_tree().root.find_children("*", "WorldEnvironment", true, false):
		if we.environment: we.environment.glow_enabled = false          # glow turns foveation off
	xr.session_begun.connect(func(): _match_refresh(xr))
	if xr.get_session_state() >= OpenXRInterface.SESSION_STATE_READY: _match_refresh(xr)
	# the mic follows the CURRENT session state (Voice polls it 1 Hz too). Was: session_visible ⇒ suspend, focussed ⇒
	# resume — but OpenXR fires session_visible for FOCUSED→VISIBLE on every dashboard/overlay, cutting lines mid-word
	for sig in ["session_visible", "session_focussed", "session_synchronized", "session_stopping", "session_loss_pending"]:
		xr.connect(sig, func(): Voice.xr_update())
	if xr.has_signal("user_presence_changed"):
		xr.connect("user_presence_changed", func(p: bool): Voice.xr_presence(p))
		if rig.get("headset"): xr.connect("user_presence_changed", func(p: bool): rig.headset.presence(p))
	Voice.watch_xr(xr)
	# recentre ⇒ re-centre — but NOT here and now (10-30, Zeke 10-29 "turned away" after a re-mount): center_on_hmd uses
	# the HMD pose of THIS instant, and a re-mount's recentre arrives with the headset still in his hands. headset_watch
	# applies it once the headset is on his head and still (and restores his view + height).
	if rig.get("headset"): xr.pose_recentered.connect(func(): rig.headset.recentered())
	else: xr.pose_recentered.connect(func(): XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true))
	print("[xr] foveation via VRS_XR, vsync off, glow off; refresh %s" % xr.display_refresh_rate)

static func _match_refresh(xr: OpenXRInterface) -> void:
	var cap := float(Settings.get_value("graphics", "vr_hz"))
	var rates: Array = xr.get_available_display_refresh_rates()
	var best := 0.0
	for r in rates:
		if float(r) <= cap + 0.5 and float(r) > best: best = float(r)
	if best <= 0.0 and not rates.is_empty(): best = float(rates.min())
	if best > 0.0: xr.display_refresh_rate = best
	var hz: float = xr.display_refresh_rate if xr.display_refresh_rate > 1.0 else 90.0
	Engine.physics_ticks_per_second = int(round(hz))
	Engine.max_physics_steps_per_frame = 3
	print("[xr] headset %.0f Hz (offered %s) → physics %d Hz" % [hz, rates, Engine.physics_ticks_per_second])
