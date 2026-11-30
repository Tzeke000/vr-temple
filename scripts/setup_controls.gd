class_name SetupControls
## The CONTROLS sheet (friends-1103) — what the setup wizard's last page shows, per controller. Every row is what the
## code does (inventory 11-03: rig_xr.gd, wrist_menu.gd, power_web_vr.gd, movement_armswing.gd, player_flat.gd and the
## bindings in openxr_action_map.tres / harness xr/gen_action_map.py). Change a binding ⇒ change its row here
## (harness unit/setup_unit.gd checks a few against the code's constants).
## sheet(kind) → [intro line, [[button, what it does] | ["#", heading]…]]

## "touch" (Quest / Rift / Pico: X Y A B + ≡), "index" (A B on both hands, no menu button), "generic", or "desktop"
static func kind_now() -> String:
	var t = XRServer.get_tracker("left_hand")
	var prof := str(t.get("profile")) if t != null else ""
	return kind_for(prof)

static func kind_for(profile_path: String) -> String:
	var p := profile_path.to_lower()
	if "index" in p: return "index"
	if "touch" in p or "pico" in p or p == "": return "touch"          # (no profile yet = the Quest family, by far the most common)
	return "generic"

static func sheet(kind: String) -> Array:
	if kind == "desktop":
		# (deskctl-1111) every key here is the CURRENT binding (Keybinds; Settings ▸ Controls changes them)
		var K := func(a: String) -> String: return Keybinds.label(a)
		return ["Keyboard + mouse. Esc or Tab opens Settings (Controls: change any key); the line at the top of the screen lists the keys too.", [
			["#", "Moving"],
			[Keybinds.wasd(), "walk · %s = run" % K.call("run")],
			["Mouse", "look around (click into the game if it doesn't)"],
			["%s %s %s %s" % [K.call("turn_left"), K.call("turn_right"), K.call("look_up"), K.call("look_down")], "turn + look without the mouse (Settings ▸ Comfort: smooth or snap). A laptop touchpad goes quiet while keys are held (Windows palm rejection) — turn with the arrows"],
			[K.call("jump"), "jump"],
			["%s (hold)" % K.call("crouch"), "crouch"],
			[K.call("sit"), "sit down / stand up"],
			["Air strafe (Settings ▸ Controls)", "steer a little in the air with %s (off by default)" % Keybinds.wasd()],
			["#", "Hands"],
			[K.call("grab_right"), "grab / let go (right hand) · press the button you look at"],
			[K.call("grab_left"), "grab / let go (left hand)"],
			["%s / %s on what a friend holds" % [K.call("grab_right"), K.call("grab_left")], "hold it TOGETHER (lift heavy things as a team) · pull hard or far and one grip gives"],   # (coopon-1106: co-op grab on)
			[K.call("use"), "use what you hold · hold + release = throw harder"],
			[K.call("set_down"), "set it down"],
			["Mouse wheel", "hold it nearer / further"],
			["%s + mouse" % K.call("rotate_held"), "turn what you hold (your view stays put)"],
			["%s (climbing)" % K.call("run"), "let go of the wall"],
			# (bugpass-1104) the sheet listed only half of what player_flat.gd does: powers + building were missing
			["#", "Powers (Settings ▸ Powers)"],
			["Web: hold %s / %s" % [K.call("set_down"), K.call("use")], "a web from that hand (right / left) where you aim · let go of the button = let go · wheel = reel in / out · %s = let go of both" % K.call("jump")],
			["Web: hold %s, let go" % K.call("run"), "PULL yourself along the web (longer = harder)"],
			["Web: hold %s + %s" % [K.call("power_key"), K.call("web_ball")], "a web ball (hold it = pick the size) · %s = sticky / elastic balls" % K.call("web_ball_kind")],
			["Flight: %s in the air" % K.call("jump"), "take off · %s = where you look · %s up · %s down · %s fast · %s twice = stop" % [Keybinds.wasd(), K.call("jump"), K.call("crouch"), K.call("run"), K.call("jump")]],
			# (mmb8f-1122, Zeke 11-22: "middle mouse button becomes the power key") every row below = HOLD the power key + that key;
			# let go of it = every key above does its normal job. What a key does per power = DeskBend.POWER_KEYS (one table).
			["#", "Powers: HOLD %s + a key (fire / water / earth)" % K.call("power_key")],
			["%s / %s" % [K.call("bend_left"), K.call("bend_right")], "that hand's attack: hold = charge, let go = throw · water: make / draw · earth: Hold the rock (the mouse steers, let go = throw)"],
			["both clicks" + ((" or %s" % K.call("bend_both")) if not Keybinds.bindings("bend_both").is_empty() else ""), "both hands: mega fireball · whole punch · ice ball"],
			[K.call("bend_catch"), "catch (then a click = take it into that hand) · earth: a rock (the last shape)"],
			[K.call("bend_strike"), "send it back (return) · earth Straight (on your rock = ride it)"],
			["%s (hold)" % K.call("bend_grip"), "grip: flame jet · water jets · blizzard · scoop · earth Kick"],
			[K.call("bend_parry"), "parry"],
			[K.call("bend_power"), "burning fist · ice skating"],
			[" ".join(["bend_form_1", "bend_form_2", "bend_form_3", "bend_form_4", "bend_form_5"].map(func(x): return K.call(x))), "water: water · ice · tentacles · earth: Disc · Ball · Pillar · Cube · Wall"],
			["wheel", "fire: down = rest / put out · water: water ↔ ice"],
			["%s · %s · %s (hold) · %s" % [K.call("bend_extra_r"), K.call("bend_extra_z"), K.call("bend_extra_g"), K.call("bend_extra_ctrl")], "earth Uppercut · Explode · Flick · Stomp"],
			["#", "Earth without the power key"],
			["%s + %s · tap %s" % [K.call("crouch"), K.call("jump"), K.call("run")], "earth Jump · earth Dash"],
			["#", "Guns"],
			[K.call("gun_reload"), "reload (tap) · magazine check (hold)"],
			[K.call("set_down"), "aim down sights (a scope: look through it)"],
			[K.call("gun_rack"), "rack / pump / bolt — automatic on desktop"],
			[K.call("gun_mode"), "fire mode"],
			["#", "Building"],
			[" ".join(["make_box", "make_plank", "make_beam", "make_panel", "make_cylinder", "make_ball"].map(func(x): return K.call(x))), "make a box, plank, beam, panel, cylinder, ball"],
			[K.call("pen"), "pen on / off (hold click to draw)"],
			["A piece grabbed (%s)" % K.call("grab_right"), "%s fix in place · %s glue to the nearest · %s copy · %s delete · %s %s smaller / bigger" % [K.call("build_fix"), K.call("build_glue"), K.call("build_copy"), K.call("build_delete"), K.call("build_smaller"), K.call("build_bigger")]],
			["#", "Everything else"],
			["%s (hold)" % K.call("talk"), "push-to-talk (Settings ▸ Audio ▸ Talk mode)"],
			["Esc or Tab", "Settings (frees the mouse) · press again to close it"],
			[K.call("free_mouse"), "free / catch the mouse"],
			[K.call("third_person"), "third-person view"]]]
	var x := "X"; var y := "Y"; var a := "A"; var b := "B"
	if kind == "index": x = "left A"; y = "left B"; a = "right A"; b = "right B"
	elif kind == "generic": x = "left primary button"; y = "left secondary"; a = "right primary button"; b = "right secondary"
	var menu := "≡ Menu button (left) — or hold %s for 3 s" % x if kind == "touch" else "hold %s for 3 s (no menu button on this controller)" % x
	return ["Point with your RIGHT controller + TRIGGER to press any button in a menu.", [
		["#", "Both hands"],
		["Grip (squeeze)", "grab, pick up, climb — let go to drop or throw"],
		["Grip on what a friend holds", "hold it TOGETHER (lift heavy things as a team) · pull hard or far and one grip gives"],   # (coopon-1106)
		["Right trigger", "press menu buttons (laser) · use a held tool"],
		["#", "Left hand"],
		["Left stick", "walk (Comfort ▸ Teleport: aim with the stick, left trigger to jump there)"],
		["Left stick click (hold)", "sprint while walking"],
		["%s (tap)" % x, "kick"],
		["Settings", menu],
		["Left palm to your face", "wrist menu: powers · Sit · Mic · Calib · Menu"],
		["#", "Right hand"],
		["Right stick", "turn (snap or smooth) · up/down scrolls a menu you point at"],
		["%s" % a, "jump — tap, or hold and let go for a bigger jump"],
		["%s × 3 quickly" % b, "microphone on / off"],
		["#", "Powers (wrist menu ▸ Web / Flight)"],
		["Trigger fully", "Web: shoot a web · %s / %s = web ball" % [b, y]],
		["Fist + punch", "Flight: fly that way (%s in the air takes off)" % a]]]
