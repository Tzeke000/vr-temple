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
		return ["Keyboard + mouse. Esc or Tab opens Settings; the line at the top of the screen lists the keys too.", [
			["#", "Moving"],
			["W A S D", "walk · Shift = run"],
			["Mouse", "look around (click into the game if it doesn't)"],
			["← → ↑ ↓", "turn + look without the mouse (Settings ▸ Comfort: smooth or snap). A laptop touchpad goes quiet while keys are held (Windows palm rejection) — turn with the arrows"],
			["Space", "jump"],
			["C or Ctrl (hold)", "crouch"],
			["Q", "sit down / stand up"],
			["#", "Hands"],
			["E", "grab / let go (right hand) · press the button you look at"],
			["T", "grab / let go (left hand)"],
			["Left click", "use what you hold · hold + release = throw harder"],
			["Right click", "set it down"],
			["Mouse wheel", "hold it nearer / further"],
			["R + mouse", "turn what you hold (your view stays put)"],
			["Shift (climbing)", "let go of the wall"],
			# (bugpass-1104) the sheet listed only half of what player_flat.gd does: powers + building were missing
			["#", "Powers (Settings ▸ Powers)"],
			["Web: hold right / left click", "a web from that hand where you aim · let go of the button = let go · wheel = reel in / out · Space = let go of both"],
			["Web: hold Shift, let go", "PULL yourself along the web (longer = harder)"],
			["Web: middle click", "a web ball (hold it = pick the size) · B = sticky / elastic balls"],
			["Flight: Space in the air", "take off · WASD = where you look · Space up · C down · Shift fast · Space twice = stop"],
			["#", "Building"],
			["1 – 6", "make a box, plank, beam, panel, cylinder, ball"],
			["P", "pen on / off (hold click to draw)"],
			["A piece grabbed (E)", "Z fix in place · G glue to the nearest · N copy · X delete · [ ] smaller / bigger"],
			["#", "Everything else"],
			["V (hold)", "push-to-talk (Settings ▸ Audio ▸ Talk mode)"],
			["Esc or Tab", "Settings (frees the mouse) · press again to close it"],
			["F", "free / catch the mouse"],
			["F5", "third-person view"]]]
	var x := "X"; var y := "Y"; var a := "A"; var b := "B"
	if kind == "index": x = "left A"; y = "left B"; a = "right A"; b = "right B"
	elif kind == "generic": x = "left primary button"; y = "left secondary"; a = "right primary button"; b = "right secondary"
	var menu := "≡ Menu button (left) — or hold %s for 3 s" % x if kind == "touch" else "hold %s for 3 s (no menu button on this controller)" % x
	return ["Point with your RIGHT controller + TRIGGER to press any button in a menu.", [
		["#", "Both hands"],
		["Grip (squeeze)", "grab, pick up, climb — let go to drop or throw"],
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
