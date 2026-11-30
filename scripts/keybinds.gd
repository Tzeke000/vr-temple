class_name Keybinds
## DESKTOP KEYBINDS (deskctl-1111, DK-72 — Bee, our first remote friend, 11-11: "desktop controls aren't conventional ·
## T to grab isn't great · custom keybinds would be great"). Every desktop action player_flat.gd reads goes through here:
## the bindings live in settings.cfg [keys] (action = "E" / "Ctrl,C" / "Mouse1" …, Godot's own key names), Settings ▸
## Controls rebinds them, and the HUD line + the controls sheet print the CURRENT keys (label()). VR never reads this.
##
## THE DEFAULTS (research 11-11, cited in the helper report): WASD · Shift run · Space jump · Ctrl crouch (HL:Alyx NoVR,
## every FPS) · E interact / grab = the right hand (HL:Alyx NoVR "E: interact / pick up", VRChat "E: use") · LEFT CLICK
## use / throw, RIGHT CLICK set down (VRChat desktop: "right click: drop pickup", HL:Alyx NoVR "left click: throw") ·
## wheel = nearer / further · Q = the LEFT hand (the key on W's left for the left hand, E on its right for the right — was
## T, out of the way) · X = sit / stand (World of Warcraft's sit key; was Q) · Delete = delete a built piece (was X).
## Players from before this (settings schema 3) keep CLASSIC (T left hand, Q sit, X delete) — nothing moves under their
## fingers; a one-time notice points at Settings ▸ Controls ▸ "Standard layout".

## [action id, what it does (the Controls page + sheet), group]
const ACTIONS := [
	["forward", "Walk forward", "Moving"], ["back", "Walk back", "Moving"],
	["left", "Step left", "Moving"], ["right", "Step right", "Moving"],
	["run", "Run (hold) · climbing: let go · web: hold + let go = pull", "Moving"],
	["jump", "Jump · climb · stand up · flight: up (twice = take off / stop)", "Moving"],
	["crouch", "Crouch (hold) · flight: down", "Moving"],
	["sit", "Sit down / stand up", "Moving"],
	["turn_left", "Turn left (no mouse)", "Looking"], ["turn_right", "Turn right (no mouse)", "Looking"],
	["look_up", "Look up (no mouse)", "Looking"], ["look_down", "Look down (no mouse)", "Looking"],
	["grab_right", "INTERACT: pick up / let go (RIGHT hand) · press a button / kiosk · ride (interact9-1123)", "Hands"],
	["grab_left", "Grab / let go — LEFT hand", "Hands"],
	["use", "Use / throw what you hold (hold = harder) · press · web: left hand", "Hands"],
	["set_down", "Set it down · web: right hand", "Hands"],
	["rotate_held", "Turn what you hold (hold + move the mouse)", "Hands", "held"],
	# (mmb8f-1122, DK-8F-D — Zeke 11-22 21:2x "middle mouse button becomes the power key") HOLD the power key = every power move
	# below is live; let go = the normal desktop controls above, unchanged. The web ball is power key + Left click (was plain MMB).
	["power_key", "POWER KEY (hold): every power move is this + a key · let go = normal controls", "Powers"],
	["web_ball", "Web ball (with the power key; hold = pick the size)", "Powers", "web"],
	["web_ball_kind", "Web balls: sticky / elastic", "Powers"],
	["talk", "Push-to-talk (hold)", "Other"],
	["free_mouse", "Free / catch the mouse", "Other"],
	["third_person", "Third-person view", "Other"],
	["make_box", "Make a box", "Building"], ["make_plank", "Make a plank", "Building"], ["make_beam", "Make a beam", "Building"],
	["make_panel", "Make a panel", "Building"], ["make_cylinder", "Make a cylinder", "Building"], ["make_ball", "Make a ball", "Building"],
	["pen", "Pen on / off (hold click to draw)", "Building"],
	["build_fix", "Piece: fix in place / unfix", "Building"], ["build_glue", "Piece: glue to the nearest", "Building"],
	["build_copy", "Piece: copy", "Building"], ["build_delete", "Piece: delete", "Building"],
	["build_smaller", "Piece: smaller", "Building"], ["build_bigger", "Piece: bigger", "Building"],
	# (deskcore8f-1122, DK-8F-D) THE 4th COLUMN = the CONTEXT the action is live in ("" / missing = always).
	# (mmb8f-1122) THE TEMPLATE (spec profiles/vr_temple/specs/desktop_8f_mmb_keymap_2026-11-22.md — binding for EVERY power, now and
	# future): these rows are GENERIC keys, live only while the POWER KEY is held. What each one does is per power, in ONE data table:
	# DeskBend.POWER_KEYS (desk_bend.gd) — a new power (wind, energy …) adds a row there + its handler file, never a row here.
	["bend_left", "+ Left click: LEFT hand attack (hold = charge, let go = throw) · earth: Hold left", "Powers (hold the power key)", "stance"],
	["bend_right", "+ Right click: RIGHT hand attack (hold = charge, let go = throw) · earth: Hold right", "Powers (hold the power key)", "stance"],
	["bend_both", "Both hands at once (also: both clicks together) — optional key", "Powers (hold the power key)", "stance"],
	["bend_catch", "Catch / take (water: catch it back) · earth: spawn a rock", "Powers (hold the power key)", "stance"],
	["bend_strike", "Send back (return) · earth: Straight", "Powers (hold the power key)", "stance"],
	["bend_grip", "GRIP (hold): flame jet · water jets · blizzard · scoop · earth Kick", "Powers (hold the power key)", "stance"],
	["bend_parry", "Parry", "Powers (hold the power key)", "stance"],
	["bend_power", "Special: burning fist · ice skating", "Powers (hold the power key)", "stance"],
	["bend_form_1", "Form 1: water · earth Disc", "Powers (hold the power key)", "stance"], ["bend_form_2", "Form 2: ice · earth Ball", "Powers (hold the power key)", "stance"],
	["bend_form_3", "Form 3: tentacles · earth Pillar", "Powers (hold the power key)", "stance"], ["bend_form_4", "Form 4: earth Cube", "Powers (hold the power key)", "stance"],
	["bend_form_5", "Form 5: earth Wall", "Powers (hold the power key)", "stance"],
	["bend_extra_r", "Extra move: earth Uppercut", "Powers (hold the power key)", "stance"],
	["bend_extra_z", "Extra move: earth Explode", "Powers (hold the power key)", "stance"],
	["bend_extra_g", "Extra move: earth Flick (hold; the mouse steers)", "Powers (hold the power key)", "stance"],
	["bend_extra_ctrl", "Extra move: earth Stomp", "Powers (hold the power key)", "stance"],
	["gun_reload", "Reload (tap) · magazine check (hold)", "Guns", "gun"],
	["gun_rack", "Rack / pump / bolt (automatic on desktop — an optional extra key)", "Guns", "gun"],
	["gun_mode", "Fire mode", "Guns", "gun"],
]
## (deskcore8f) the contexts: "" always · "held" a non-gun thing in a hand · "gun" a gun in a hand (gun shadows held) · "empty"
## no non-gun thing held + a hand free · "stance" (mmb8f-1122) the POWER KEY held with fire / water / earth (or any power with a
## handler) equipped and a hand free · "web" the POWER KEY held with web equipped. [Zeke Q5 = YES, 11-22] contexts are PER HAND: a gun
## in one hand + the power key = the gun hand's button shoots, the other hand casts — so "gun" and "stance" CAN be live together
## (the gun keys win: SHADOWS.gun). Two contexts that can be live at the same time (live_together) may NOT share a key — unless one
## context SHADOWS the other's action.
const CONTEXTS := ["", "held", "gun", "empty", "stance", "web"]
## the always-actions a context TAKES OVER while it's live (they act again the moment the power key is let go).
## (mmb8f) "stance" / "web" are only live while the POWER KEY is held — so these keys are normal again without it (Zeke rule 1).
const SHADOWS := {
	"stance": ["use", "set_down", "web_ball_kind", "free_mouse", "sit", "grab_left", "grab_right", "crouch",
		"make_box", "make_plank", "make_beam", "make_panel", "make_cylinder", "build_fix", "build_glue", "build_delete"],
	"web": ["use"],
	"gun": ["rotate_held", "web_ball", "web_ball_kind", "bend_catch", "bend_power", "bend_extra_r"],   # gun + power key: R reload, B fire mode
}
## (mmb8f-1122, Zeke 11-22) the POWER KEY — hold it = the power moves. ONE constant. (The stance toggle T / Mouse4 is GONE, and no
## Mouse4 / Mouse5 is a default anywhere — they stay bindable as optional keys.)
const POWER_KEY := "Mouse3"
## the STANDARD layout (what a new player gets)
const DEFAULTS := {
	"forward": "W", "back": "S", "left": "A", "right": "D", "run": "Shift", "jump": "Space", "crouch": "Ctrl,C", "sit": "X",
	"turn_left": "Left", "turn_right": "Right", "look_up": "Up", "look_down": "Down",
	"grab_right": "E", "grab_left": "Q", "use": "Mouse1", "set_down": "Mouse2", "rotate_held": "R",
	"power_key": POWER_KEY, "web_ball": "Mouse1", "web_ball_kind": "B", "talk": "V", "free_mouse": "F", "third_person": "F5",
	"make_box": "1", "make_plank": "2", "make_beam": "3", "make_panel": "4", "make_cylinder": "5", "make_ball": "6",
	"pen": "P", "build_fix": "Z", "build_glue": "G", "build_copy": "N", "build_delete": "Delete",
	"build_smaller": "BracketLeft", "build_bigger": "BracketRight",
	# (mmb8f-1122) the TEMPLATE keys (each = POWER KEY + this key; what it does per power = DeskBend.POWER_KEYS). bend_both has NO
	# default (both clicks together = both hands; a mouse side button can be bound here by hand).
	"bend_left": "Mouse1", "bend_right": "Mouse2", "bend_both": "", "bend_catch": "Q", "bend_strike": "E", "bend_grip": "F",
	"bend_parry": "X", "bend_power": "B", "bend_form_1": "1", "bend_form_2": "2", "bend_form_3": "3", "bend_form_4": "4", "bend_form_5": "5",
	"bend_extra_r": "R", "bend_extra_z": "Z", "bend_extra_g": "G", "bend_extra_ctrl": "Ctrl",
	# guns: D4 (8E) owns these. (mmb8f, Zeke rule 6) MMB is NOT rack any more (the power key) — rack unbound; auto-chamber comes in D4.
	"gun_reload": "R", "gun_rack": "", "gun_mode": "B",
}
## the layout before 11-11 (only what differs from DEFAULTS) — kept for players who learned it
const CLASSIC := {"grab_left": "T", "sit": "Q", "build_delete": "X"}
## never rebindable: Esc / Tab = the menu, F3 = the physics overlay; the mouse looks + its wheel = nearer / further / reel
const RESERVED := ["Escape", "Tab", "F3"]
const FIXED_ROWS := [["Mouse", "look around"], ["Mouse wheel", "hold it nearer / further · web: reel in / out"],
	["Esc or Tab", "Settings (frees the mouse) — not rebindable"], ["F3", "physics debug overlay"]]

static var _map := {}            ## action → [[kind ("k" key | "m" mouse button), code]…] (the live bindings)
static var _loaded := false

## ---------- parsing ----------
## one token ("E", "Ctrl", "Mouse4", "WheelUp" …) → [kind, code], or [] when it isn't a key
static func parse_token(tok: String) -> Array:
	var t := tok.strip_edges()
	if t == "": return []
	if t.begins_with("Mouse") and t.substr(5).is_valid_int():
		var b := int(t.substr(5))
		return ["m", b] if b in [1, 2, 3, 8, 9] else []          # (4-7 are the wheel: WheelUp / WheelDown)
	if t == "WheelUp": return ["m", MOUSE_BUTTON_WHEEL_UP]
	if t == "WheelDown": return ["m", MOUSE_BUTTON_WHEEL_DOWN]
	var kc := OS.find_keycode_from_string(t)
	return ["k", kc] if kc != KEY_NONE else []

static func parse(s: String) -> Array:
	var out := []
	for tok in s.split(",", false):
		var p := parse_token(tok)
		if not p.is_empty() and not out.has(p): out.append(p)
	return out

## [kind, code] → the token stored in settings.cfg
static func token_of(b: Array) -> String:
	if b[0] == "m":
		if b[1] == MOUSE_BUTTON_WHEEL_UP: return "WheelUp"
		if b[1] == MOUSE_BUTTON_WHEEL_DOWN: return "WheelDown"
		return "Mouse%d" % b[1]
	return OS.get_keycode_string(b[1])

## an input event → its token ("" for things that can't be a binding: motion, Esc/Tab, a modifier-only chord is fine)
static func token_of_event(e: InputEvent) -> String:
	if e is InputEventKey:
		var kc: int = e.keycode if e.keycode != KEY_NONE else e.physical_keycode
		return OS.get_keycode_string(kc) if kc != KEY_NONE else ""
	if e is InputEventMouseButton: return token_of(["m", e.button_index])
	return ""

## ---------- the live bindings ----------
static func _settings() -> Node:
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("Settings") if ml is SceneTree else null

## (re)read every action from Settings [keys] (defaults for what's missing/unparseable) + mirror them into the InputMap
## as "desk_<action>" (other code may use Input.is_action_pressed("desk_jump") etc.)
static func reload() -> void:
	var S := _settings()
	_map = {}
	for a in ACTIONS:
		var id: String = a[0]
		var s: String = str(S.get_value("keys", id)) if S else DEFAULTS[id]
		if S and S.get_value("keys", id) == null: s = DEFAULTS[id]
		var bs := parse(s)
		_map[id] = bs if not bs.is_empty() or s.strip_edges() == "" else parse(DEFAULTS[id])
		var act := "desk_" + id
		if not InputMap.has_action(act): InputMap.add_action(act)
		InputMap.action_erase_events(act)
		for b in _map[id]:
			if b[0] == "k":
				var ev := InputEventKey.new(); ev.keycode = b[1]; InputMap.action_add_event(act, ev)
			else:
				var mb := InputEventMouseButton.new(); mb.button_index = b[1]; InputMap.action_add_event(act, mb)
	_loaded = true

static func bindings(action: String) -> Array:
	if not _loaded: reload()
	return _map.get(action, [])

## the action's keys held right now (polling: walking, running, crouch, climbing, flight, R + mouse)
static func held(action: String) -> bool:
	for b in bindings(action):
		if b[0] == "k" and Input.is_key_pressed(b[1]): return true
		if b[0] == "m" and not b[1] in [4, 5, 6, 7] and Input.is_mouse_button_pressed(b[1]): return true   # (a wheel is never held)
	return false

## this event is one of the action's keys / buttons (pressed OR released — check e.pressed yourself)
static func is_event(action: String, e: InputEvent) -> bool:
	if e is InputEventKey:
		for b in bindings(action):
			if b[0] == "k" and (b[1] == e.keycode or (e.keycode == KEY_NONE and b[1] == e.physical_keycode)): return true
	elif e is InputEventMouseButton:
		for b in bindings(action):
			if b[0] == "m" and b[1] == e.button_index: return true
	return false

## the action this event triggers in context `ctx` ("" = none). ctx "" = only the always-actions (the build keys etc. —
## (deskcore8f) a stance / gun row on the same key must never be what an always-key does).
static func action_of(e: InputEvent, ctx := "") -> String:
	for a in ACTIONS:
		if context_of(a[0]) == ctx and is_event(a[0], e): return a[0]
	return ""

## (deskcore8f) the context an action is live in ("" = always)
static func context_of(action: String) -> String:
	for a in ACTIONS:
		if a[0] == action: return str(a[3]) if a.size() > 3 else ""
	return ""

## every action of a context
static func actions_in(ctx: String) -> Array:
	var out := []
	for a in ACTIONS: if (str(a[3]) if a.size() > 3 else "") == ctx: out.append(a[0])
	return out

## can contexts a and b be live at the same moment? ("" is always live; a gun is a held thing; stance needs empty hands)
static func live_together(a: String, b: String) -> bool:
	if a == "" or b == "" or a == b: return true
	var p := [a, b]; p.sort()
	return p in [["empty", "stance"], ["gun", "held"], ["gun", "stance"], ["empty", "gun"], ["empty", "web"], ["gun", "web"]]

## is an action of context c live while the player is in context ctx? ("" = nothing held, no stance: only always-actions)
static func _live_in(ctx: String, c: String) -> bool:
	return c == "" or c == ctx or (ctx != "" and live_together(ctx, c))

## does `ctx` take `action`'s key over while it's live?
static func shadows(ctx: String, action: String) -> bool:
	return (SHADOWS.get(ctx, []) as Array).has(action)

## ---------- labels (the HUD line, the prompts, the sheet, the Controls page) ----------
const _NICE := {"Mouse1": "Left click", "Mouse2": "Right click", "Mouse3": "Middle click", "Mouse8": "Mouse back", "Mouse9": "Mouse forward",
	"WheelUp": "Wheel up", "WheelDown": "Wheel down", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
	"BracketLeft": "[", "BracketRight": "]", "Escape": "Esc"}
static func nice(tok: String) -> String:
	return _NICE.get(tok, tok)

## "E" · "Ctrl or C" · "(unbound)"
static func label(action: String, joiner := " or ") -> String:
	var parts := []
	for b in bindings(action): parts.append(nice(token_of(b)))
	return joiner.join(parts) if not parts.is_empty() else "(unbound)"

## the first key only (prompts: "E — pick up")
static func key1(action: String) -> String:
	var bs := bindings(action)
	return nice(token_of(bs[0])) if not bs.is_empty() else "?"

## the key line at the top of the screen — the CURRENT bindings (was a hard-coded string: player_flat HUD_KEYS)
static func wasd() -> String:
	var w := "%s%s%s%s" % [key1("forward"), key1("left"), key1("back"), key1("right")]
	return w if w.length() == 4 else "%s %s %s %s" % [key1("forward"), key1("left"), key1("back"), key1("right")]

static func hud_text() -> String:
	return ("%s move · Mouse or %s %s %s %s look · %s run · %s jump · %s crouch · %s sit · %s interact (pick up · press · ride) · %s grab (left hand) · %s push-to-talk · %s 3rd person\n"
		+ "Esc or Tab: menu (frees the mouse · Controls: change any key) · %s: free / catch the mouse · Build: %s, %s pen") % [
		wasd(), key1("turn_left"), key1("turn_right"), key1("look_up"), key1("look_down"), key1("run"), key1("jump"), label("crouch"),
		key1("sit"), key1("grab_right"), key1("grab_left"), key1("talk"), key1("third_person"), key1("free_mouse"),
		"%s-%s" % [key1("make_box"), key1("make_ball")], key1("pen")]

## (deskcore8f, 8F) the stance line + the gun line (spec §6) — the CURRENT keys, so a rebind changes them
## (mmb8f-1122) the POWER KEY's short name for chords ("MMB" for the middle button, else its own label)
static func pkey() -> String:
	var bs := bindings("power_key")
	if bs.is_empty(): return "(power key unbound)"
	var t := token_of(bs[0])
	return "MMB" if t == "Mouse3" else nice(t)

## (mmb8f) "MMB+Q" — a power move's chord (every "stance" / "web" action is the power key + its key); other actions = key1
static func chord(action: String) -> String:
	if bindings(action).is_empty(): return "(unbound)"
	return "%s+%s" % [pkey(), key1(action)] if context_of(action) in ["stance", "web"] else key1(action)

## (deskcore8f → mmb8f) the power line under the HUD keys for the equipped power `el` — the CURRENT keys + what each does for THAT
## power (DeskBend.POWER_KEYS, the template table), so a rebind or a new power changes it with no edit here
static func hud_stance(el := "") -> String:
	var parts := []
	var map: Dictionary = DeskBend.POWER_KEYS.get(el, {})
	for a in ACTIONS:
		var row = map.get(a[0], null)
		if row == null or (row as Array).size() < 2 or bindings(a[0]).is_empty(): continue
		parts.append("%s %s" % [key1(a[0]), row[1]])
	if map.get("wheel", "") != "": parts.append("wheel %s" % map.wheel)
	return "Powers — HOLD %s (let go = normal keys): %s" % [pkey(), " · ".join(parts)]

## (deskcore8f, spec §6 Teaching) fill "%action%" tokens with the action's CURRENT key — the temple `desk` texts, the powers' desc
## lines. (mmb8f) a power move (context stance / web) fills as its CHORD ("MMB+Q"); "%power_key%" = the power key alone.
## Unknown tokens stay as they are.
static func fill(text: String) -> String:
	if not "%" in text: return text
	for a in ACTIONS:
		var tok := "%" + str(a[0]) + "%"
		if tok in text: text = text.replace(tok, pkey() if a[0] == "power_key" else chord(a[0]))
	return text

static func hud_gun() -> String:
	return "Gun: %s fire · %s aim · %s reload (hold: check mag)%s · %s fire mode" % [key1("use"), key1("set_down"), key1("gun_reload"),
		(" · %s rack" % key1("gun_rack")) if not bindings("gun_rack").is_empty() else "", key1("gun_mode")]

## ---------- editing (Settings ▸ Controls) ----------
## a whole layout as {action: "tokens"}: "standard" | "classic"
static func layout(which: String) -> Dictionary:
	var d := DEFAULTS.duplicate()
	if which == "classic": d.merge(CLASSIC, true)
	return d

## every key used by more than one action in `m` ({action: "tokens"}) that can be LIVE AT ONCE → {token: [actions]}. The
## game reads each key for ONE thing per moment. (deskcore8f) Contexts: two actions only clash when their contexts are
## live_together and neither context SHADOWS the other's action (stance R vs rotate-held R never meet; stance LMB takes over
## use; a gun's R takes over rotate-held). `ctx` ≠ "-" = only the clashes that can happen while that context is live.
static func conflicts(m: Dictionary, ctx := "-") -> Dictionary:
	var by := {}
	for a in ACTIONS:
		for b in parse(str(m.get(a[0], DEFAULTS[a[0]]))):
			var t := token_of(b)
			if not by.has(t): by[t] = []
			by[t].append(a[0])
	var out := {}
	for t in by:
		var acts: Array = by[t]
		var bad := {}
		for i in acts.size():
			for j in range(i + 1, acts.size()):
				var x: String = acts[i]; var y: String = acts[j]
				var cx := context_of(x); var cy := context_of(y)
				if not live_together(cx, cy) or shadows(cx, y) or shadows(cy, x): continue
				if ctx != "-" and not (_live_in(ctx, cx) and _live_in(ctx, cy)): continue
				bad[x] = true; bad[y] = true
		if not bad.is_empty():
			out[t] = acts.filter(func(z): return bad.has(z))
	return out

## (deskcore8f) the bindings for actions a saved settings.cfg doesn't have yet (a new build's new rows): each gets its default
## MINUS any key that would clash with what the player already has (a CLASSIC player's T = left hand keeps T; the power mode
## then sits on Mouse4 only). `have` = {action: "tokens"} from the file. All keys clash = "" (unbound, Settings ▸ Controls).
static func fill_missing(have: Dictionary) -> Dictionary:
	var m := have.duplicate()
	var out := {}
	for a in ACTIONS:
		var id: String = a[0]
		if have.has(id): continue
		var keep := []
		for b in parse(DEFAULTS[id]):
			var t := token_of(b)
			var trial := m.duplicate(); trial[id] = ",".join(keep + [t])
			for x in ACTIONS: if not trial.has(x[0]): trial[x[0]] = ""     # (not-yet-filled rows don't count)
			if not (conflicts(trial).get(t, []) as Array).has(id): keep.append(t)
		out[id] = ",".join(keep); m[id] = out[id]
	return out

## the live map as {action: "tokens"} (from Settings)
static func current() -> Dictionary:
	var S := _settings()
	var d := {}
	for a in ACTIONS:
		var v = S.get_value("keys", a[0]) if S else null
		d[a[0]] = str(v) if v != null else DEFAULTS[a[0]]
	return d

## the value an action gets when `tok` is bound to it (alone, or add = true: as one more key); "" = can't be bound.
## (NOTE: the WRITES — Settings.bind_key / Settings.set_keys — live on the Settings node, never in a static func here: a
## static func of this script that calls Settings.set_value re-enters this script (Settings._apply → reload) and Godot
## 4.7's VM breaks on that ("Internal script error! Opcode: 0") — found by desktop_unit K9, deskctl-1111.)
static func bound_value(action: String, tok: String, add := false) -> String:
	if tok == "" or tok in RESERVED or parse_token(tok).is_empty(): return ""
	var t := token_of(parse_token(tok))
	var toks := []
	if add:
		for b in parse(current()[action]): toks.append(token_of(b))
	if not toks.has(t): toks.append(t)
	return ",".join(toks)

## the OTHER actions that share `tok` in the live map
static func sharing(action: String, tok: String) -> Array:
	var p := parse_token(tok)
	if p.is_empty(): return []
	var c := conflicts(current())
	var others := []
	for a in c.get(token_of(p), []): if a != action: others.append(a)
	return others

static func label_of(action: String) -> String:
	for a in ACTIONS: if a[0] == action: return a[1]
	return action
