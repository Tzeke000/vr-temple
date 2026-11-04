extends SceneTree
## FIRST-LAUNCH SETUP unit suite (friends-1103): the wizard's state machine (scripts/setup_flow.gd), username + invite key
## validation, the server's display-name rule (net.gd clean_nick), Settings' first-launch bookkeeping (fresh install /
## a player from before the wizard / finish / closed half-way), the controls sheet vs the code, and the wizard UI itself
## headless: every page builds, the button row never moves, Next is refused on a bad name, choices apply.
##   godot --headless --path <project> -s <harness>/unit/setup_unit.gd
## Works in user://test_setup/ (never the real settings.cfg).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_setup"

func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(D))
	var d := DirAccess.open(D)
	if d: for f in d.get_files(): d.remove(f)

func settings(cfg_text := "") -> Node:
	if cfg_text != "":
		var f := FileAccess.open(D + "/settings.cfg", FileAccess.WRITE); f.store_string(cfg_text); f.close()
	var s := Node.new(); s.set_script(load("res://scripts/settings_manager.gd"))
	s.save_path = D + "/settings.cfg"; s.calib_path = D + "/calib.cfg"; s.renderer_override_path = D + "/renderer_override.cfg"
	root.add_child(s)
	return s

## a well-formed invite key built at runtime from the game's own alphabet (no literal key in this file)
func a_key(seed_: int) -> String:
	var abc := SetupFlow.KEY_ABC; var out := ""
	for g in 3:
		if g > 0: out += "-"
		for k in 6: out += abc[(seed_ * 7 + g * 11 + k * 5) % abc.length()]
	return out

func _init() -> void:
	await process_frame
	flow_tests()
	name_tests()
	key_tests()
	nick_tests()
	await settings_tests()
	controls_tests()
	await ui_tests()
	print("setup unit: %s" % ("ALL PASS" if fails == 0 else "%d FAIL" % fails))
	quit(1 if fails else 0)

## every Label's text under a node, joined (page wording checks)
func _texts(n: Node) -> String:
	var out := PackedStringArray()
	for l in n.find_children("*", "Label", true, false): out.append(l.text)
	return " | ".join(out)

func flow_tests() -> void:
	var f := SetupFlow.new(true, "")
	t("F1 starts on welcome, Back off, no progress text", f.step() == "welcome" and not f.can_back() and f.progress() == "")
	f.back()
	t("F1b Back on the first page does nothing", f.step() == "welcome" and f.trail.is_empty())
	t("F2 Next → name, Step 1 of 6", f.next() == "name" and f.progress() == "Step 1 of 6", f.progress())
	t("F3 an empty name: Next refused, says why", f.next() == "name" and f.trail.back() == "refused:name" and f.block_reason() != "", f.block_reason())
	f.name_text = "Iris"
	t("F3b a reserved name is refused", f.next() == "name" and "reserved" in f.block_reason())
	f.name_text = "  Tess  "
	t("F4 a good name → avatar", f.next() == "avatar")
	t("F4b no Skip-this-step on avatar", not f.can_skip_step())
	t("F5 Back → name (kept), Next → avatar", f.back() == "name" and f.name_text == "  Tess  " and f.next() == "avatar")
	t("F6 → body: Skip this step offered", f.next() == "body" and f.can_skip_step())
	t("F7 skip body → comfort, recorded", f.skip_step() == "comfort" and f.skipped_steps == ["body"])
	t("F8 → controls → share → done (Step 5 of 6 on controls, 6 of 6 on share)", f.next() == "controls" and f.progress() == "Step 5 of 6" and f.next() == "share" and f.progress() == "Step 6 of 6" and not f.can_skip_step() and f.next() == "done")
	t("F8b no Back on the last page", not f.can_back())
	f.next()
	t("F9 Next on done finishes", f.done and not f.skipped and f.trail.back() == "finish")
	t("F9b nothing moves after the end", f.next() == "done" and f.back() == "done" and f.skip_step() == "done")
	var g := SetupFlow.new(false, "Kim")
	g.next(); g.next(); g.skip_all()
	t("F10 Skip setup mid-way ends it, marked skipped", g.done and g.skipped and g.step() == "avatar")
	var h := SetupFlow.new(false, "Kim")
	h.next(); h.next(); h.next()
	t("F11 go() only backwards", h.go("controls") == "body" and h.go("name") == "name")
	t("F12 steps: the seven pages + done, desktop = VR (perf-1104: + share)", SetupFlow.STEPS.size() == 8 and SetupFlow.STEPS[0] == "welcome" and SetupFlow.STEPS[-2] == "share" and SetupFlow.STEPS[-1] == "done")

func name_tests() -> void:
	var good := ["Tess", "Jo", "bee_warrior", "Mr Fox", "x-23", "ABCDEFGHIJKLMNOP"]
	var bad := ["", " ", "a", "ABCDEFGHIJKLMNOPQ", "-bob", "_bob", "bob!", "Zoë", "b  b", "Iris", "ADMIN", "server", "tab\there", "new\nline"]
	var ok_all := true; var why := ""
	for n in good:
		if SetupFlow.name_error(n) != "": ok_all = false; why += "%s→%s " % [n, SetupFlow.name_error(n)]
	t("N1 good names pass", ok_all, why)
	ok_all = true; why = ""
	for n in bad:
		if SetupFlow.name_error(n) == "": ok_all = false; why += JSON.stringify(n) + " "
	t("N2 bad names refused (short, long, symbols, non-ASCII, double space, reserved, control chars)", ok_all, why)
	t("N3 surrounding spaces are trimmed, not refused", SetupFlow.name_error("  Tess ") == "" and SetupFlow.clean_name("  Tess ") == "Tess")

func key_tests() -> void:
	var k := a_key(3)
	t("K1 a key in the game's format passes", SetupFlow.key_error(k) == "", k.left(4) + "…")
	t("K2 lower case / spaces / no dashes normalise to the same key", SetupFlow.normalize_key(k.to_lower()) == k
		and SetupFlow.normalize_key(k.replace("-", " ")) == k and SetupFlow.normalize_key(k.replace("-", "")) == k)
	t("K3 empty → asked to paste", "Paste" in SetupFlow.key_error("  "))
	t("K4 wrong length refused", SetupFlow.key_error(k.left(17)) != "" and SetupFlow.key_error(k + "A") != "")
	var with0 := "0" + k.substr(1)
	var withI := k.left(7) + "I" + k.substr(8)
	t("K5 0/O/1/I (never in a key) refused with a reason", "can't be in a key" in SetupFlow.key_error(with0) and "can't be in a key" in SetupFlow.key_error(withI))
	t("K6 symbols refused", SetupFlow.key_error(k.left(5) + "!" + k.substr(6)) != "")
	# the server makes them: net.gd make_invite = _new_code ×3 joined by "-" from the SAME alphabet (no drift)
	var src := FileAccess.get_file_as_string("res://scripts/net.gd")
	t("K7 net.gd's key alphabet + shape = SetupFlow's", ("var abc := \"%s\"" % SetupFlow.KEY_ABC) in src and "_new_code() + \"-\" + _new_code() + \"-\" + _new_code()" in src
		and "generate_random_bytes(6)" in src)

func nick_tests() -> void:
	var N = load("res://scripts/net.gd")
	t("D1 a free, good name is shown", N.clean_nick("Buzz", "Bee", ["Tester"], ["Zeke"]) == "Buzz")
	t("D2 = my own invite name → nothing extra (any case, (remote) too)", N.clean_nick("bee", "Bee", [], []) == "" and N.clean_nick("Zeke", "Zeke (remote)", [], []) == "")
	t("D3 someone online's name (any case) is refused", N.clean_nick("tester", "Bee", ["Tester"], []) == "")
	t("D4 an owner / another invite's name is refused", N.clean_nick("ZEKE", "Bee", [], ["Zeke"]) == "" and N.clean_nick("Kim", "Bee", [], ["Kim"]) == "")
	t("D5 Iris / a bad name is refused", N.clean_nick("Iris", "Bee", [], []) == "" and N.clean_nick("b!", "Bee", [], []) == "" and N.clean_nick("", "Bee", [], []) == "")
	t("D6 trimmed", N.clean_nick("  Buzz ", "Bee", [], []) == "Buzz")

func settings_tests() -> void:
	wipe()
	var s := settings()
	await process_frame
	t("S1 no settings.cfg = a fresh install: setup not done", s.fresh_install and not bool(s.get_value("setup", "done")))
	OS.set_environment("IRIS_SETUP", "1")
	t("S2 headless never shows it (bots / server)", not s.setup_due())
	s.queue_free(); await process_frame
	wipe()
	var s2 := settings("[profile]\n\nname=\"Zeke\"\n")
	await process_frame
	t("S3 a player from before the wizard (settings.cfg, no [setup]) is already set up", not s2.fresh_install and bool(s2.get_value("setup", "done"))
		and int(s2.get_value("setup", "version")) == SetupFlow.VERSION)
	s2.queue_free(); await process_frame
	wipe()
	var s3 := settings("[setup]\n\ndone=false\nversion=0\n")
	await process_frame
	var got := []
	s3.setup_released.connect(func(): got.append("released"))
	s3.setup_finished.connect(func(): got.append("finished"))
	s3.setup_paused()
	t("S4 closed half-way: the join is released, setup still not done", got == ["released"] and not bool(s3.get_value("setup", "done")))
	s3.finish_setup(true)
	var c := ConfigFile.new(); c.load(D + "/settings.cfg")
	t("S5 finish (skipped): done + version + skipped saved, both signals", got == ["released", "finished", "released"] and c.get_value("setup", "done", false) == true
		and c.get_value("setup", "skipped", false) == true and c.get_value("setup", "version", 0) == SetupFlow.VERSION, str(got))
	s3.queue_free(); await process_frame
	OS.set_environment("IRIS_SETUP", "")
	var smoke := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../wt_fr_harness/client/smoke/smoke_settings.cfg"))
	if smoke == "": smoke = FileAccess.get_file_as_string("/data/projects/vr_iris/harness/client/smoke/smoke_settings.cfg")
	t("S6 the client smoke fixture says setup done (the smoke joins at once)", "[setup]" in smoke and "done=true" in smoke)

func controls_tests() -> void:
	t("C1 profiles → sheets", SetupControls.kind_for("/interaction_profiles/oculus/touch_controller") == "touch"
		and SetupControls.kind_for("/interaction_profiles/meta/touch_controller_plus") == "touch"
		and SetupControls.kind_for("/interaction_profiles/valve/index_controller") == "index"
		and SetupControls.kind_for("/interaction_profiles/khr/generic_controller") == "generic" and SetupControls.kind_for("") == "touch")
	var touch := JSON.stringify(SetupControls.sheet("touch")); var index := JSON.stringify(SetupControls.sheet("index"))
	var desk := JSON.stringify(SetupControls.sheet("desktop"))
	t("C2 Touch: X kick, ≡ menu; Index: left A, no menu button claimed", "X (tap)" in touch and "≡" in touch and "left A (tap)" in index and not "≡" in index
		and "no menu button" in index)
	var wm := FileAccess.get_file_as_string("res://scripts/wrist_menu.gd")
	t("C3 'hold for 3 s' = wrist_menu HOLD_MENU", "const HOLD_MENU := 3.0" in wm and "for 3 s" in touch)
	var rx := FileAccess.get_file_as_string("res://scripts/rig_xr.gd")
	t("C4 the triple-tap B mic + the left ≡ menu are in the rig", "if n == 3:" in rx and "b == \"menu_button\" and hand == \"left\"" in rx)
	var pf := FileAccess.get_file_as_string("res://scripts/player_flat.gd")
	t("C5 desktop keys on the sheet are the code's (Q sit, V talk, T left hand, Tab menu, F5, C crouch)", "k == KEY_Q" in pf and "KEY_V" in pf and "KEY_T and not e.echo" in pf
		and "KEY_TAB" in pf and "KEY_F5" in pf and "is_key_pressed(KEY_C)" in pf and "\"Q\"" in desk and "\"V (hold)\"" in desk)
	t("C6 no desktop key does two things: C is crouch only (Build copy = N)", not "KEY_C: Build.op" in pf and "KEY_N: Build.op(\"copy\"" in pf)
	t("C7 no 'B to stand' (B never stood you up)", not "B to stand" in rx)
	t("C8 web help matches the code: let go = it hangs", not "let go = it dissolves" in FileAccess.get_file_as_string("res://scripts/powers.gd"))

func ui_tests() -> void:
	wipe()
	var S = root.get_node("/root/Settings")
	S.save_path = D + "/ui_settings.cfg"; S.calib_path = D + "/ui_calib.cfg"
	S.set_value("profile", "avatar", "kyle")
	var N = root.get_node("/root/Net")
	var jf0: String = N.join_file
	for vr in [false, true]:
		var tag := "VR" if vr else "desktop"
		N.join_file = "127.0.0.1:7777"           # (desktop-1103) a friend's install: join.txt ⇒ the join waits for the wizard
		S.set_value("profile", "avatar", "kyle"); S.set_value("profile", "name", "")
		S.set_value("privacy", "perf_reports", false); S.set_value("privacy", "perf_reports_asked", false)   # each walk = a fresh install
		var menu: Control = load("res://scenes/settings_menu.tscn").instantiate()
		menu.size = Vector2(600, 428)
		root.add_child(menu)
		await process_frame
		var ended := []
		menu.wizard_ended.connect(func(sk): ended.append(sk))
		menu.start_wizard(vr)
		await process_frame; await process_frame
		var w: Control = menu.wizard
		t("U1 %s: the wizard replaces the tabs" % tag, w != null and not menu.tabs.is_visible_in_tree() and w.is_visible_in_tree())
		var rows := {}; var pages := []; var hinted := []
		var stuck := false
		while not w.flow.done and pages.size() < 12:
			await process_frame; await process_frame
			var st: String = w.flow.step(); pages.append(st)
			if w.join_hint and w.join_hint.is_visible_in_tree() and "Finish setup (or Skip setup) to join" in w.join_hint.text: hinted.append(st)
			rows[st] = [w._back.get_global_rect().position, w._next.get_global_rect().end, w._back.disabled, w._next.disabled, w._next.text]
			if st == "name":
				t("U2 %s: Next disabled with no name; Back enabled" % tag, w._next.disabled and not w._back.disabled)
				w._name_edit.text = "x!"; w._name_edit.text_changed.emit("x!")
				t("U3 %s: a bad name shows why, Next stays off" % tag, w._next.disabled and w._hint.text != "", w._hint.text)
				w._name_edit.text = "Tess"; w._name_edit.text_changed.emit("Tess")
				t("U4 %s: a good name → Next on, hint gone" % tag, not w._next.disabled and w._hint.text == "")
			if st == "avatar":
				var b := w.find_child("wiz_av_anna", true, false) as Button
				t("U5 %s: avatar choices listed (bundled, no test rig), the current one pressed" % tag, b != null and w.find_child("wiz_av_kyle", true, false).button_pressed
					and w.find_child("wiz_av_vrm1_constraint_twist_sample", true, false) == null)
				if b: b.button_pressed = true; b.pressed.emit()
				await process_frame
				t("U6 %s: picking one applies it (+ what others see)" % tag, S.get_value("profile", "avatar") == "anna" and S.get_value("profile", "avatar_public") == "anna")
			if st == "body":
				t("U7 %s: Skip this step shown on the body page only" % tag, w._skip_step.visible)
				t("U7b %s: measure buttons only in VR" % tag, (w.find_child("wiz_measure", true, false) != null) == vr)
				var sl := w.find_child("wiz_height", true, false) as HSlider
				sl.value = 1.81
				t("U8 %s: the height slider sets the height" % tag, is_equal_approx(float(S.get_value("profile", "height_m")), 1.81))
			else:
				if st != "done": t("U7c %s: no Skip this step on %s" % [tag, st], not w._skip_step.visible)
			if st == "comfort" and vr:
				var sm := w.find_child("wiz_turn_smooth", true, false) as Button
				sm.button_pressed = true; sm.pressed.emit()
				t("U9 VR: turning choice applies", S.get_value("comfort", "turn_mode") == "smooth")
				var sn := w.find_child("wiz_turn_snap", true, false) as Button
				sn.button_pressed = true; sn.pressed.emit()
			if st == "controls":
				var grid := w.find_child("wiz_controls", true, false)
				t("U10 %s: the controls sheet is drawn" % tag, grid != null and grid.find_children("*", "Label", true, false).size() >= 24)
			if st == "share":
				# (perf-1104, Zeke 11-04) FIRST ask: "Yes, share" pre-picked + the setting ON (friends just click Next); No turns it off
				var no := w.find_child("wiz_share_false", true, false) as Button; var yes := w.find_child("wiz_share_true", true, false) as Button
				t("U19 %s: Sharing page — the question, what is sent, 'Yes, share' pre-picked on the first ask, sharing ON" % tag, no != null and yes != null and yes.button_pressed
					and not no.button_pressed and bool(S.get_value("privacy", "perf_reports")) and bool(S.get_value("privacy", "perf_reports_asked"))
					and "Share performance info" in _texts(w) and "Never your name, IP address" in _texts(w), _texts(w).left(160))
				yes.button_pressed = true; yes.pressed.emit()
				var on_ok := bool(S.get_value("privacy", "perf_reports"))
				no.button_pressed = true; no.pressed.emit()
				t("U20 %s: Yes turns sharing on, No back off (applies at once, like every choice)" % tag, on_ok and not bool(S.get_value("privacy", "perf_reports")))
			if st == "done": t("U11 %s: last page says Finish, no Skip setup" % tag, w._next.text == "Finish" and not w._skip_all.visible)
			if w._next.disabled: stuck = true; break
			w._next.pressed.emit()
		t("U12 %s: walked every page in order" % tag, pages == SetupFlow.STEPS and not stuck, str(pages))
		t("U17 %s: \"not in the temple yet — Finish setup (or Skip setup) to join it\" on EVERY page while a join waits" % tag, hinted == pages and pages.size() == SetupFlow.STEPS.size(), str(hinted))
		var xs := {}; var ys := {}
		for st in rows: xs[str(rows[st][0].x) + "," + str(rows[st][1].x)] = 1; ys[str(rows[st][0].y)] = 1
		var per := {}
		for st in rows: per[st] = rows[st][1].x
		t("U13 %s: Back + Next in the SAME place on every page (the panel never grows past its layout)" % tag, xs.size() == 1 and ys.size() == 1, "%s %s %s" % [xs.keys(), ys.keys(), per])
		t("U14 %s: Back off only on the first + last page" % tag, rows["welcome"][2] and rows["done"][2] and not rows["avatar"][2])
		await process_frame
		t("U15 %s: Finish ends it: tabs back, setup done, name saved" % tag, ended == [false] and menu.wizard == null and menu.tabs.is_visible_in_tree()
			and bool(S.get_value("setup", "done")) and S.get_value("profile", "name") == "Tess")
		# Skip setup on page 2
		S.set_value("setup", "done", false)
		menu.start_wizard(vr); await process_frame
		menu.wizard._next.pressed.emit(); await process_frame
		menu.wizard._skip_all.pressed.emit(); await process_frame
		t("U16 %s: Skip setup ends it at once, marked skipped" % tag, ended == [false, true] and bool(S.get_value("setup", "done")) and bool(S.get_value("setup", "skipped")))
		N.join_file = ""
		menu.start_wizard(vr); await process_frame
		t("U18 %s: no join waiting (no join.txt, no --join) ⇒ no join line" % tag, menu.wizard != null and not menu.wizard.join_hint.visible)
		menu.wizard._skip_all.pressed.emit(); await process_frame
		menu.queue_free(); await process_frame
	N.join_file = jf0
