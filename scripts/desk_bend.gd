class_name DeskBend
extends RefCounted
## DESKTOP POWERS — THE INPUT CORE (deskcore8f-1122, DEPLOY 8F, list DK-8F-D). Spec: profiles/vr_temple/specs/desktop_8f_2026-11-22.md
## (IRIS repo) §2 stance, §6 key map, §7 chaining. Zeke 11-22: "make sure the controls make sense for a human user to play and be
## able to chain attacks".
##
## THE ONE RULE: desktop is a new INPUT path, not new mechanics. This file only turns keys into SLOT presses / releases and hands
## them to the element's handler (desk_fire / desk_water / desk_earth / desk_guns — D2/D3/D4), which make the SAME client calls the
## VR rig makes. It owns no game state that the server checks.
##
## What it does:
##  · (mmb8f-1122, Zeke 11-22 21:2x) HOLD THE POWER KEY (Keybinds power_key, MMB) = the power moves are live ("stance"); LET GO =
##    the normal desktop controls, unchanged. No toggle, no auto-on. "armed" = a power with a handler equipped + the hands allow it
##    (nothing non-gun held, a hand free): the handler ticks while armed; the power keys act only while armed AND the key is held.
##    PER HAND (Zeke Q5 = yes): a gun in one hand keeps it armed — that hand's button shoots, the other casts.
##  · THE TEMPLATE TABLE (POWER_KEYS, below): generic template key (Keybinds bend_* rows) → that power's handler SLOT + a short HUD
##    name. Binding for every power, now and future: wind / energy plug in with one row there + their handler file.
##  · CONTEXTS (Keybinds.context_of): "" always · "held" · "gun" · "empty" · "stance" — per hand (hand_ctx) + the power mode.
##  · PER-HAND INPUT BUFFER (BUFFER_S, Smash's 9 frames): a press while that slot is locked (handler.locked(slot) > 0) is queued
##    and fires on the first free tick; a TAP expires after BUFFER_S; a press still HELD fires whenever the lock ends (hold-through).
##    One queued press per slot; the newest replaces an older one.
##  · TWO-HAND CHORD: LMB + RMB pressed ≤ chord window apart (input/desk_chord_ms, default 120) = ONE "both" press (mega / whole
##    punch / ice ball); further apart = two singles (a deliberate stagger never merges). Only when the handler has_both(); else
##    a single press is sent at once (no added latency for earth). bend_both (no default key; bindable) = both directly.
##
## HANDLER INTERFACE (duck-typed; every method optional except press/release). A handler is `load(HANDLERS[el]).new()`:
##    setup(bend: DeskBend, rig) · press(slot, action) · release(slot, action, held_s: float) · locked(slot) -> float (s left)
##    has_both() -> bool · wheel(dir: int) -> bool · tick(delta) · hud() -> Dictionary (see _draw_hud) · stance_off()
##  SLOTS: "left" "right" "both" (the hands, after the swap setting) · "grip" "catch" "parry" "hold_left" "hold_right" "power"
##  "form_1".."form_5" "explode" "flick" · "jump" (Ctrl+Space) "dash" (Shift tap) · gun: "reload" "rack" "mode".
##  `action` = the Keybinds action id that caused it (bend_left …; "" for jump / dash).

const BUFFER_S := 0.15                  ## [Zeke-default Q-] input buffer per slot (spec §7: Smash 9 frames ≈ 150 ms)
const CHORD_MS_DEFAULT := 120.0         ## the both-hands window (Settings input/desk_chord_ms, 80–250)
const DASH_TAP_S := 0.2                 ## Shift shorter than this = earth Dash (spec §3.3); longer = run, as before
## [Zeke Q4 default] desktop throw speed: READY at 12 m/s, holding past ready ramps to 24 over 0.6 s (inside VR's 8–24 clamp).
## A later "fixed 16" = THROW_V_READY = THROW_V_MAX = 16.0.
const THROW_V_READY := 12.0
const THROW_V_MAX := 24.0
const THROW_RAMP_S := 0.6
## [Zeke Q5 = YES, IN 8F, 11-22 13:4x] contexts are PER HAND: a gun in one hand + the other hand free = the power mode stays
## on; the GUN hand's mouse button shoots it (gun handler slot "trigger"), the FREE hand's button casts; R / MMB / B = the gun's
## reload / rack / fire mode. Needs the gun handler (desk_guns.gd, D4) — without it a gun in hand = the old desktop gun path.
## false = the power mode needs BOTH hands empty.
const GUN_PLUS_POWER := true
## [Zeke Q2 default] the elements that get a stance (web is desktop-native; flight stacks on everything)
const STANCE_ELEMENTS := ["fire", "water", "earth"]
## the handler file per element / context (D2: fire + water(+ice), D3: earth, D4: guns). Missing file = no stance / no gun keys.
const HANDLERS := {"fire": "res://scripts/desk_fire.gd", "water": "res://scripts/desk_water.gd",
	"earth": "res://scripts/desk_earth.gd", "gun": "res://scripts/desk_guns.gd"}
const ELEMENT_COLOR := {"fire": Color(1.0, 0.55, 0.2), "water": Color(0.35, 0.7, 1.0), "earth": Color(0.75, 0.6, 0.4),
	"ice": Color(0.75, 0.95, 1.0), "gun": Color(1, 1, 1)}
## (mmb8f-1122) THE TEMPLATE TABLE — spec profiles/vr_temple/specs/desktop_8f_mmb_keymap_2026-11-22.md §TEMPLATE (binding for EVERY
## power): power → {template key (a Keybinds "stance" action) → [handler slot, short HUD name]} + "wheel" (its HUD name; "" = the
## wheel isn't this power's). bend_left / bend_right go through the swap setting first (input/desk_swap_hands). Slots "left" / "right"
## are HAND slots (chord engine, gun-hand trigger); every other slot is the handler's own vocabulary.
## A NEW POWER (wind, energy …): add its row here + HANDLERS + STANCE_ELEMENTS, following the template: LMB / RMB = that hand's
## attack · both = mega · Q = catch / take · E = send back / main strike · F (hold) = grip move · X = parry · B = special ·
## wheel = switch form / rest · 1–5 = forms · R / Z / G / Ctrl = extra moves. A template key missing from a power's row is EATEN
## while the power key is held (nothing happens; polled movement keys still act — DeskBend.held).
const POWER_KEYS := {
	"fire": {"bend_left": ["left", "left fireball"], "bend_right": ["right", "right fireball"], "bend_both": ["both", "mega"],
		"bend_catch": ["catch", "catch"], "bend_strike": ["return", "return"], "bend_grip": ["grip", "jet (ball ready)"],
		"bend_parry": ["parry", "parry"], "bend_power": ["power", "burning fist"], "wheel": "down = rest / snuff"},
	"water": {"bend_left": ["left", "left water"], "bend_right": ["right", "right water"], "bend_both": ["both", "both hands"],
		"bend_catch": ["catch", "catch"], "bend_strike": ["return", "return"], "bend_grip": ["grip", "scoop / jets / blizzard"],
		"bend_parry": ["parry", "parry"], "bend_power": ["power", "ice skating"], "bend_form_1": ["form_1", "water"],
		"bend_form_2": ["form_2", "ice"], "bend_form_3": ["form_3", "tentacles"], "wheel": "water / ice"},
	"earth": {"bend_left": ["hold_left", "hold left"], "bend_right": ["hold_right", "hold right"], "bend_catch": ["spawn", "rock"],
		"bend_strike": ["left", "Straight"], "bend_extra_r": ["right", "Uppercut"], "bend_grip": ["grip", "Kick"],
		"bend_extra_ctrl": ["catch", "Stomp"], "bend_parry": ["parry", "Parry"], "bend_extra_z": ["explode", "Explode"],
		"bend_extra_g": ["flick", "Flick"], "bend_form_1": ["form_1", "Disc"], "bend_form_2": ["form_2", "Ball"],
		"bend_form_3": ["form_3", "Pillar"], "bend_form_4": ["form_4", "Cube"], "bend_form_5": ["form_5", "Wall"], "wheel": ""},
}
## the gun keys → gun handler slots (D4 owns the gun keys; context "gun")
const SLOT_OF := {"gun_reload": "reload", "gun_rack": "rack", "gun_mode": "mode"}
## (gun handler slots: "reload" "rack" "mode" + "trigger" = the GUN hand's own mouse button while the power mode is on —
##  gun_side() says which hand; with the power mode off the old LMB "use" path fires the gun, as before)

## (spec §6 accessibility, GAG / XAG 107) slots whose HOLD can be a TOGGLE: Settings input/<key> = "toggle" (grip / control /
## flick) or "click" (charge: click starts, click throws). Done HERE, so a handler only ever sees press … release.
const TOGGLE_SET := {"grip": "desk_grip", "hold_left": "desk_control", "hold_right": "desk_control", "flick": "desk_flick",
	"left": "desk_charge", "right": "desk_charge"}

var rig                                  ## player_flat.gd (or a test stub) — hooks: desk_power() · desk_hand_empty(side) ·
                                         ## desk_hand_gun(side) · desk_grab(side) -> bool · show_notice(t, s) (older: desk_hands_empty / desk_gun)
var stance := false                      ## the power moves are live: armed AND the power key held (mmb8f)
var armed := false                       ## a power with a handler is equipped + the hands allow it (the handler ticks)
var power_down := false                  ## the POWER KEY is held (tracked from its press / release events)
var power := ""                          ## the element the stance is for ("" = none)
var handlers := {}                       ## element / "gun" → handler object
var test_now := -1.0                     ## (tests) the clock; < 0 = the real one
var test_settings := {}                  ## (tests) input/<key> overrides
var events: Array = []                   ## (tests + debug) [t, "press"|"release"|"queued"|"expired"|"stance", slot, action]
var pose: DeskPose                       ## the procedural pose player (desk_pose.gd) — handlers play earth / counter poses on it

var queue := {}                          ## slot → {action, t, held, h}
var _down := {}                          ## slot → {action, t, h} (pressed + sent; h = the handler it went to)
var _pending := {}                       ## a hand press waiting for its chord partner: {slot, action, t, released}
var _both_parts := {}                    ## while a chord "both" is down: hand slots still held
var _run_t := -1.0
var _hud: Control

func _init(r = null) -> void:
	rig = r
	pose = DeskPose.new()

func now() -> float:
	return test_now if test_now >= 0.0 else Time.get_ticks_msec() / 1000.0

func setting(key: String, dflt):
	if test_settings.has(key): return test_settings[key]
	var ml = Engine.get_main_loop()
	var S = ml.root.get_node_or_null("Settings") if ml is SceneTree else null
	if S == null: return dflt
	var v = S.get_value("input", key)
	return dflt if v == null else v

func chord_s() -> float: return clampf(float(setting("desk_chord_ms", CHORD_MS_DEFAULT)), 80.0, 250.0) / 1000.0

## [Zeke Q4] the throw speed for a ball held `over_s` past READY (handlers call this; one place to change it)
static func throw_speed(over_s: float) -> float:
	return lerpf(THROW_V_READY, THROW_V_MAX, clampf(over_s / THROW_RAMP_S, 0.0, 1.0))

## is this prop a gun (the "gun" context)? firearm.gd guns (8E adds more firearm layouts; the bow keeps its own click path)
static func is_gun(p) -> bool:
	if p == null or not is_instance_valid(p): return false
	var s = p.get_script()
	return s != null and str(s.resource_path).ends_with("firearm.gd")

## ---------- handlers ----------
func register(key: String, h) -> void:
	handlers[key] = h
	if h != null and h.has_method("setup"): h.setup(self, rig)

func handler(key: String):
	if handlers.has(key): return handlers[key]
	if not HANDLERS.has(key) or not ResourceLoader.exists(HANDLERS[key]): handlers[key] = null; return null
	register(key, load(HANDLERS[key]).new())
	return handlers[key]

## (deskguns8f, D4) the gun handler (desk_guns.gd) while a gun is in a hand, else null
func gun_handler():
	return handler("gun") if gun_side() != "" else null

func _h():
	if armed: return handler(power)
	return handler("gun") if gun_side() != "" else null

## ---------- contexts + stance (PER HAND — Zeke Q5) ----------
## one hand: "empty" · "gun" · "held" (a non-gun thing)
func hand_ctx(side: String) -> String:
	if rig == null: return "empty"
	var gun: bool = bool(rig.desk_hand_gun(side)) if rig.has_method("desk_hand_gun") else (side == "right" and rig.has_method("desk_gun") and rig.desk_gun() != null)
	if gun: return "gun"
	if rig.has_method("desk_hand_empty"): return "empty" if rig.desk_hand_empty(side) else "held"
	return "empty" if (not rig.has_method("desk_hands_empty") or rig.desk_hands_empty()) else "held"
func hand_free(side: String) -> bool: return hand_ctx(side) == "empty"
## the hand holding a gun ("" = none; both = "right")
func gun_side() -> String:
	if hand_ctx("right") == "gun": return "right"
	return "left" if hand_ctx("left") == "gun" else ""
## the hands allow the power mode: nothing non-gun held, a hand free, and a gun only with Q5 + the gun handler
func stance_hands_ok() -> bool:
	var l := hand_ctx("left"); var r := hand_ctx("right")
	if l == "held" or r == "held" or (l != "empty" and r != "empty"): return false
	return gun_side() == "" or (GUN_PLUS_POWER and handler("gun") != null)
## both hands free (the two-hand moves: chord, both)
func both_free() -> bool: return hand_free("left") and hand_free("right")

## the live context: "stance" (the power mode — maybe with a gun in one hand: mixed()) · "gun" · "held" · "empty"
func context() -> String:
	if stance: return "stance"
	if gun_side() != "": return "gun"
	if hand_ctx("left") == "held" or hand_ctx("right") == "held": return "held"
	return "empty"
func mixed() -> bool: return stance and gun_side() != ""

func can_stance(el: String) -> bool:
	return el in STANCE_ELEMENTS and handler(el) != null

## (mmb8f) the power moves are live: armed + the power key held. Going OFF releases every held slot the normal way (a charging
## ball is thrown, a Hold is let go = thrown) — the key was let go — and only a lost ARM (a grab, a new power) calls stance_off.
func set_stance(on: bool, why := "") -> void:
	on = on and armed
	if on == stance: return
	stance = on
	events.append([now(), "stance", "on" if on else "off", why])
	if not on: _release_all()

func set_armed(on: bool, why := "") -> void:
	if on == armed: return
	if not on:
		var was_power := power
		armed = false
		if stance: stance = false; events.append([now(), "stance", "off", why])
		_drop_all(was_power)
	else: armed = true
	events.append([now(), "armed", "on" if on else "off", why])
	set_stance(power_down, why)

## every tick: the equipped power + the hands (grabbing a non-gun thing disarms; letting go re-arms — the key decides the rest)
func update_stance(el: String, ok: bool) -> void:
	if el != power:
		if armed: set_armed(false, "power")
		power = el
	set_armed(can_stance(el) and ok, "hands" if el == power else "equip")

## the power key let go: release what is down (each handler sees a normal release), drop what waits
func _release_all() -> void:
	for s in _down.keys():
		var h = _down[s].h
		if h != null: h.release(s, _down[s].action, now() - float(_down[s].t))
	_down.clear(); queue.clear(); _pending.clear(); _both_parts.clear()

func _drop_all(el := "") -> void:
	_release_all()
	var hp = handler(el if el != "" else power) if (el != "" or power != "") else null
	if hp != null and hp.has_method("stance_off"): hp.stance_off()

## ---------- input ----------
## the hand slot of bend_left / bend_right ([Zeke Q1] LMB = LEFT hand; input/desk_swap_hands = Skyrim's LMB = right)
func hand_slot(action: String) -> String:
	var left := action == "bend_left"
	if bool(setting("desk_swap_hands", false)): left = not left
	return "left" if left else "right"

## (mmb8f) the handler slot a template key means for the current power ("" = not this power's: the key does its normal job).
## bend_left / bend_right: the swap setting first (Skyrim's LMB = right hand).
func slot_for(action: String) -> String:
	var a := action
	if a in ["bend_left", "bend_right"] and bool(setting("desk_swap_hands", false)):
		a = "bend_right" if a == "bend_left" else "bend_left"
	var map: Dictionary = POWER_KEYS.get(power, {})
	var h = handler(power) if power != "" else null
	if h != null and h.has_method("keymap"): map = h.keymap()          # (a future power may carry its own row)
	var row = map.get(a, null)
	return str(row[0]) if row is Array and not (row as Array).is_empty() else ""

## (mmb8f-1122) a POLLED always-action's key held (crouch, run, jump …) — MINUS the keys the power key has taken over for this power.
## Ctrl is crouch AND (with MMB, earth) Stomp: a polled crouch under MMB+Ctrl dropped the head mid-pose and the server refused the
## Stomp ("pose re-check failed"). Every polled always-action in player_flat reads through here. Guard: desk_bend_unit G5.
func held(action: String) -> bool:
	for b in Keybinds.bindings(action):
		var down: bool = Input.is_key_pressed(b[1]) if b[0] == "k" else (not b[1] in [4, 5, 6, 7] and Input.is_mouse_button_pressed(b[1]))
		if down and not (stance and claimed(b)): return true
	return false

## is this key/button one of the current power's mapped template keys (the power key held makes it a power move)?
func claimed(b: Array) -> bool:
	for a in Keybinds.actions_in("stance"):
		if slot_for(a) != "" and Keybinds.bindings(a).has(b): return true
	return false

## the hand a slot belongs to ("" = not a one-hand slot) — the gun-hand trigger + the hand-free check
static func hand_of(slot: String) -> String:
	if slot in ["left", "hold_left"]: return "left"
	if slot in ["right", "hold_right"]: return "right"
	return ""

## player_flat._game_input calls this first (after the menu check). true = the event was a desk power / gun input (eaten).
func input(e: InputEvent) -> bool:
	if not (e is InputEventKey or e is InputEventMouseButton) or (e is InputEventKey and e.is_echo()): return false
	var gs := gun_side()
	var gh = handler("gun") if gs != "" else null
	if gh != null:                                               # a gun in a hand: R / B are the gun's (they win)
		var ga := Keybinds.action_of(e, "gun")
		if ga != "": _slot_event(gh, SLOT_OF[ga], ga, e.pressed); return true
	if Keybinds.is_event("power_key", e):                       # (mmb8f) THE POWER KEY: held = the power moves are live
		power_down = e.pressed
		set_stance(power_down, "key")
		return armed
	if not armed: return false                                   # no power with a handler: the old desktop paths
	var h = handler(power)
	_track_run(e, h)                                             # earth Dash (Shift tap) — spec: no power key needed
	if Keybinds.is_event("jump", e) and e.pressed and Keybinds.held("crouch"):   # Ctrl+Space = earth Jump (Warframe bullet jump)
		if not h.has_method("accepts") or not h.accepts("jump"): return false     # (fire / water: the normal jump)
		_slot_event(h, "jump", "", true); _slot_event(h, "jump", "", false)
		return true
	if not stance: return false                                  # the power key is up: every key does its normal job
	if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if e.pressed and h.has_method("wheel"): return bool(h.wheel(1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1))
		return false
	var a := Keybinds.action_of(e, "stance")
	if a == "": return false
	var sl := slot_for(a)
	# a template key this power doesn't use is EATEN while the power key is held (Keybinds.SHADOWS.stance: MMB+2 with fire must not
	# build a plank). Polled keys still act through DeskBend.held (MMB+Ctrl with fire / water = crouch / jets down). Guard: G6.
	if sl == "": return true
	var side := hand_of(sl)
	if side != "":
		match hand_ctx(side):
			"gun": if gh != null and sl in ["left", "right"]: _slot_event(gh, "trigger", a, e.pressed)   # the GUN hand's button shoots (Q5)
			"empty":
				if sl in ["left", "right"] and not is_toggle(sl): _hand_event(h, sl, a, e.pressed)       # the chord engine
				else:
					var tp := _toggle_filter(sl, e.pressed)
					if tp >= 0: _slot_event(h, sl, a, tp == 1)
		return true
	if sl == "both" and not both_free(): return true             # a two-hand move needs both hands
	var pr := _toggle_filter(sl, e.pressed)
	if pr >= 0: _slot_event(h, sl, a, pr == 1)
	return true

## is this slot's hold a toggle / click right now (the player's setting)?
func is_toggle(slot: String) -> bool:
	var k := str(TOGGLE_SET.get(slot, ""))
	return k != "" and str(setting(k, "hold")) in ["toggle", "click"]

## a key event → 1 press · 0 release · -1 ignore (toggle mode: the key-up is ignored, a key-down flips the slot)
func _toggle_filter(slot: String, pressed: bool) -> int:
	if not is_toggle(slot): return 1 if pressed else 0
	if not pressed: return -1
	return 0 if (_down.has(slot) or queue.has(slot)) else 1

func _track_run(e: InputEvent, h) -> void:      # Shift TAP = earth Dash (input/desk_dash "tap"; "off" = never); Shift stays run
	if not Keybinds.is_event("run", e) or str(setting("desk_dash", "tap")) != "tap": return
	if e.pressed: _run_t = now(); return
	if _run_t >= 0.0 and now() - _run_t < DASH_TAP_S and (not h.has_method("accepts") or h.accepts("dash")):
		_slot_event(h, "dash", "", true); _slot_event(h, "dash", "", false)
	_run_t = -1.0

## a hand button: the chord engine (only with both hands free — a gun in the other hand = no chord, no latency)
func _hand_event(h, slot: String, action: String, pressed: bool) -> void:
	var has_both: bool = h.has_method("has_both") and h.has_both() and both_free()
	if pressed:
		if has_both and not _pending.is_empty() and _pending.slot != slot and now() - float(_pending.t) <= chord_s():
			var first: Dictionary = _pending; _pending = {}
			_both_parts = {first.slot: not first.released, slot: true}
			_slot_event(h, "both", "bend_both", true)
			if first.released: _both_parts.erase(first.slot)
			return
		if has_both and _both_parts.is_empty():
			if not _pending.is_empty(): _flush_pending(h)
			_pending = {"slot": slot, "action": action, "t": now(), "released": false}
			return
		_slot_event(h, slot, action, true)
	else:
		if not _pending.is_empty() and _pending.slot == slot: _pending.released = true; return
		if _both_parts.has(slot):
			_both_parts.erase(slot)
			if _both_parts.is_empty(): _slot_event(h, "both", "bend_both", false)
			return
		_slot_event(h, slot, action, false)

func _flush_pending(h) -> void:
	var p: Dictionary = _pending; _pending = {}
	_slot_event(h, p.slot, p.action, true)
	if p.released: _slot_event(h, p.slot, p.action, false)

## press / release of one slot through the BUFFER (slot names never collide between the power and the gun handler)
func _slot_event(h, slot: String, action: String, pressed: bool) -> void:
	if pressed:
		if _locked(h, slot) > 0.0:
			queue[slot] = {"action": action, "t": now(), "held": true, "h": h}       # the newest press replaces an older one
			events.append([now(), "queued", slot, action])
			return
		_send_press(h, slot, action)
	else:
		if queue.has(slot): queue[slot].held = false; return
		if not _down.has(slot): return
		var d: Dictionary = _down[slot]; _down.erase(slot)
		events.append([now(), "release", slot, action])
		d.h.release(slot, action, now() - float(d.t))

func _send_press(h, slot: String, action: String) -> void:
	_down[slot] = {"action": action, "t": now(), "h": h}
	events.append([now(), "press", slot, action])
	h.press(slot, action)

func _locked(h, slot: String) -> float:
	return float(h.locked(slot)) if h != null and h.has_method("locked") else 0.0

## ---------- tick ----------
## player_flat._physics_process calls this every tick (rig state → stance; the chord timer; the buffer; the handlers)
func tick(delta: float) -> void:
	if rig != null and rig.has_method("desk_power"):
		update_stance(str(rig.desk_power()), stance_hands_ok())
	var hp = handler(power) if armed else null
	var gh = handler("gun") if gun_side() != "" or (handlers.get("gun") != null and not handlers.gun.get("reloading") in [null, ""]) else null   # (9HF-30) a reload whose gun left the hand still ticks: it aborts, frees the off hand
	if hp != null and not _pending.is_empty() and now() - float(_pending.t) > chord_s(): _flush_pending(hp)
	for slot in queue.keys():
		var q: Dictionary = queue[slot]
		var qh = q.h
		var age := now() - float(q.t)
		if _locked(qh, slot) <= 0.0:
			queue.erase(slot)
			if age <= BUFFER_S or q.held:                                  # a tap inside the buffer, or held through the lock
				_send_press(qh, slot, q.action)
				if not q.held: _slot_event(qh, slot, q.action, false)
			else: events.append([now(), "expired", slot, q.action])
		elif age > BUFFER_S and not q.held:
			queue.erase(slot); events.append([now(), "expired", slot, q.action])
	if hp != null and hp.has_method("tick"): hp.tick(delta)
	if gh != null and gh.has_method("tick"): gh.tick(delta)

## (deskfirewater8f, 8F — HOOK ADDED BY D2, flagged) a power that MOVES the body (fire jet flight, water jets, skating): player_flat
## calls this in _physics_process before its own walking; true = the handler moved the body this tick (handler.move(delta)).
func move_step(delta: float) -> bool:
	var hp = handler(power) if armed and power != "" else null
	return hp != null and hp.has_method("move") and bool(hp.move(delta))

## the slot is down right now (handlers: "is LMB still held?")
func is_down(slot: String) -> bool: return _down.has(slot)
func held_s(slot: String) -> float: return now() - float(_down[slot].t) if _down.has(slot) else 0.0

## ---------- HUD (the crosshair ring + charge arcs, spec §6 HUD hints) ----------
## handler.hud() → {"arc_l": 0..1, "arc_r": 0..1, "ready_l": bool, "ready_r": bool, "pips": [bool…], "meter": 0..1 (or -1),
##  "chip": "ice", "line": "RETURN — Left click (3 s bonus)", "color": Color}. A queued press shows a tick on its arc.
func hud_control() -> Control:
	if _hud == null:
		_hud = Control.new(); _hud.name = "DeskBendHud"; _hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud.set_anchors_preset(Control.PRESET_CENTER); _hud.size = Vector2.ZERO
		_hud.draw.connect(func(): _draw_hud(_hud))
		var l := Label.new(); l.name = "StanceLine"; l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.position = Vector2(-220, 44); l.size = Vector2(440, 24)
		l.add_theme_constant_override("outline_size", 4); l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_hud.add_child(l)
	return _hud

func hud_state() -> Dictionary:
	var ctx := context()
	var h = _h()
	var d: Dictionary = h.hud() if h != null and h.has_method("hud") else {}
	d["on"] = armed or (ctx == "gun" and h != null)
	d["context"] = ctx
	d["queued_l"] = queue.has("left"); d["queued_r"] = queue.has("right")
	if not d.has("color"): d["color"] = ELEMENT_COLOR.get(str(d.get("chip", power)), Color.WHITE)
	return d

## called from player_flat._process (cheap: redraw only)
func hud_update() -> void:
	if _hud == null: return
	var d := hud_state()
	_hud.visible = bool(d.on)
	var l := _hud.get_node("StanceLine") as Label
	var line := str(d.get("line", ""))
	if line == "" and armed: line = ("%s — power key held" if stance else "%s · hold %s for the powers") % ([power.capitalize()] if stance else [power.capitalize(), Keybinds.pkey()])
	l.text = line
	l.add_theme_color_override("font_color", d.color)
	_hud.queue_redraw()

func _draw_hud(c: Control) -> void:
	var d := hud_state()
	if not bool(d.on): return
	var col: Color = d.color
	var R := 18.0
	if gun_side() == "": c.draw_arc(Vector2.ZERO, R, 0.0, TAU, 48, Color(col, 0.35), 1.5, true)   # the stance ring — (deskguns8f D4) never with a gun: NO crosshair
	for side in ["l", "r"]:                                                            # L arc left, R arc right
		var f := clampf(float(d.get("arc_" + side, 0.0)), 0.0, 1.0)
		var mid := PI if side == "l" else 0.0
		var a0 := mid - PI * 0.4; var a1 := a0 + PI * 0.8 * f
		if f > 0.0: c.draw_arc(Vector2.ZERO, R + 5.0, a0, a1, 24, Color(col, 1.0 if bool(d.get("ready_" + side, false)) else 0.75), 3.0, true)
		if bool(d.get("queued_" + side, false)):
			var p := Vector2(cos(mid), sin(mid)) * (R + 10.0)
			c.draw_line(p - Vector2(0, 4), p + Vector2(0, 4), Color(1, 1, 1, 0.9), 2.0)   # a buffered press
	var pips: Array = d.get("pips", [])
	for i in pips.size():                                                              # earth cooldown pips
		c.draw_circle(Vector2(-((pips.size() - 1) * 7.0) * 0.5 + i * 7.0, R + 14.0), 2.5, Color(col, 1.0 if pips[i] else 0.25))
	var m := float(d.get("meter", -1.0))
	if m >= 0.0:                                                                       # water pool meter (u / 10)
		c.draw_rect(Rect2(-24, R + 22.0, 48, 4), Color(0, 0, 0, 0.5))
		c.draw_rect(Rect2(-24, R + 22.0, 48.0 * clampf(m, 0.0, 1.0), 4), col)
