extends RefCounted
## DESKTOP EARTH — all 16 earth moves + surf / ride on mouse + keyboard (deskearth8f-1122, DEPLOY 8F, list DK-8F-D).
## Spec: profiles/vr_temple/specs/desktop_8f_2026-11-22.md (IRIS repo) §3.3 (the table below), §4 "Earth" row, §7 chain 2 + 5.
##
## THE ONE RULE (desk_bend.gd): a new INPUT path, not new mechanics. Every key PLAYS the set's real pose on the procedural hands
## (desk_pose.gd, Zeke Q3: ~0.2 s, base → finish) and sends the snapshots it struck through earth_casts.cast(move, steps) — the
## call the VR recogniser makes; the server re-checks the pose, the cooldown, the ground, the target (_pick / own_fresh: where you
## LOOK, then PieCastFront). Hold / Flick are KEPT while the key is down (the hands stay in the pose — the server's hold point is the
## streamed hand) and let go through the same release the VR keep tick sends (release_for / _release_up). Zero server changes,
## zero new RPCs.
##
##   (mmb8f-1122, spec specs/desktop_8f_mmb_keymap_2026-11-22.md §EARTH — every key WITH THE POWER KEY (MMB) HELD; the key → slot
##   table is DeskBend.POWER_KEYS["earth"], this file only knows slots)
##   Q (spawn)  a rock of the LAST shape (Ball by default)     1-5  Disc · Ball · Pillar · Cube · Wall (and it becomes Q's shape)
##   E (left)   Straight (the LEFT hand punches; stand on a rock = ride it)    R (right)  Uppercut (the RIGHT hand)
##   F (grip)   Kick (Lift)    Ctrl (catch)  Stomp    X  Parry    Z  Explode
##   hold LMB / RMB (hold_left / hold_right)  Hold left / right — the mouse steers; LET GO = the hand SWINGS = THROW where you look
##           (E / R while a Hold is kept = throw now)
##   hold G (flick)  Flick — the mouse steers; let go or Ctrl (Stomp) = it lets go
##   NO power key needed: Ctrl+Space  Jump (a rock pillar launch)    Shift tap  Dash (where you look, 4 m rail)
##   run (Shift + W, ≥ SURF_ON_V) = SURF (the board under your feet; stop = a real board left)
##
## CHAINING (spec §7): presses during a playing pose or a structure's RISE wait here (one pending press, the newest wins, ≤
## PENDING_S) — Disc → Straight is one fluid tap-tap. Cooldowns are mirrored from earth.json (the server allows × 0.8: never refused
## for timing) and reported through locked(), so desk_bend's 150 ms buffer holds a press through them.

const E := preload("res://scripts/earth_power.gd")
const DC := preload("res://scripts/desk_counter.gd")

const FORM_SET := {"form_1": "disc", "form_2": "ball", "form_3": "pillar", "form_4": "cube", "form_5": "wall"}
## the one-key modifiers: slot → [set, mirrored] (mirrored = the LEFT hand does the pose's "right-hand" part)
const MOD_SET := {"left": ["straight", true], "right": ["uppercut", false], "grip": ["kick", false], "catch": ["stomp", false],
	"parry": ["parry", false], "explode": ["explode", false]}
## (spec §7 earth exception) a modifier pressed while my structure RISES waits for STABLE: own_fresh / _pick skip SUMMONING rocks.
## Only the GROUNDED ones rise (Pillar / Cube / Wall = earth_power.RISE_S); a Disc / Ball is FREE the tick it spawns — its Straight
## must come at once, BEFORE the Disc's own 0.15 s forward push (E.DISC_WAIT_S) flies it out of reach. + RISE_PAD for a server tick.
const RISE_PAD := 0.05
const PENDING_S := 0.6                   ## a press waiting for a pose / a rise expires after this
const NOTICE_S := 1.2

var bend
var rig
var pose                                  ## DC.KeepPose (shared with the counters)
var log: Array = []                       ## (tests + debug) {ev: sent|pending|skip|release|throw|surf, move, t, why}
var _cool := {}                           ## set → time it may be sent again
var _rise_until := 0.0
var _pending := {}                        ## {slot, action, t}
var _kept := {}                           ## "left" / "right" / "flick" → {t0, slot, let_go, throw}
var last_form := "form_2"                 ## (mmb8f) Q's shape: the last 1-5 spawned (Ball by default)
var _notice := ""
var _notice_t := -1e9

func setup(b, r) -> void:
	bend = b; rig = r
	pose = DC.install(b)

func _now() -> float: return bend.now()
func _ec():
	var pw = DC._powers()
	return pw.earth if pw != null else null
func _on_floor() -> bool: return rig == null or not rig.has_method("is_on_floor") or rig.is_on_floor()

## ---------- handler interface (desk_bend.gd) ----------
func has_both() -> bool: return false
func accepts(slot: String) -> bool:
	if slot in ["jump", "dash"]:                                   # airborne Ctrl+Space / Shift: the normal jump / flight / run
		var ec = _ec()
		return _on_floor() and (ec == null or not ec.movement_off())
	return true

func locked(slot: String) -> float:
	var sid := set_of(slot)
	return maxf(float(_cool.get(sid, 0.0)) - _now(), 0.0) if sid != "" else 0.0

func set_of(slot: String) -> String:
	if slot == "spawn": slot = last_form
	if FORM_SET.has(slot): return FORM_SET[slot]
	if MOD_SET.has(slot): return MOD_SET[slot][0]
	if slot in ["hold_left", "hold_right", "flick", "jump", "dash"]: return slot
	return ""

func press(slot: String, action := "") -> void:
	if slot == "spawn": slot = last_form                               # (mmb8f) Q = a rock of the last shape
	elif FORM_SET.has(slot): last_form = slot                          # 1-5 = that shape, and it becomes Q's
	if slot in ["left", "right"] and _throw_kept(slot): return        # a kept Hold + its button = the throw swing
	if slot == "catch" and _kept.has("flick"):                          # Stomp lets a Flick go (and slams the rock)
		_go("catch", action); _release_kept("flick", "stomp"); return
	if _busy(slot):
		_pending = {"slot": slot, "action": action, "t": _now()}
		log.append({"ev": "pending", "move": set_of(slot), "t": _now()})
		return
	_go(slot, action)

func release(slot: String, _action := "", _held_s := 0.0) -> void:
	var k := {"hold_left": "left", "hold_right": "right", "flick": "flick"}.get(slot, "") as String
	if k == "": return
	if _pending.get("slot", "") == slot: _pending.let_go = true; return    # a Hold / Flick tapped while a pose played: cast, then let go
	if not _kept.has(k): return
	if k != "flick": _kept[k].throw = true                             # (mmb8f, spec: "release = throw") a Hold let go is THROWN
	if float(_kept[k].t0) < 0.0: _kept[k].let_go = true; return          # its pose is still playing: let go once it is cast
	if _now() - float(_kept[k].t0) >= DC.HOLD_MIN_S: _let_go_kept(k)
	else: _kept[k].let_go = true

## (mmb8f) a kept Hold whose key is up: throw it (the swing) — or, already swung / no pose to swing, the plain release
func _let_go_kept(k: String) -> void:
	if bool(_kept[k].get("throw", false)) and not bool(_kept[k].get("swung", false)) and _throw_kept(k): return
	_release_kept(k, "let go")

func tick(delta: float) -> void:
	for k in _kept.keys():
		var e: Dictionary = _kept[k]
		if float(e.t0) >= 0.0 and bool(e.let_go) and _now() - float(e.t0) >= DC.HOLD_MIN_S: _let_go_kept(k)
		elif float(e.t0) < 0.0 and _now() - float(e.get("made", _now())) > PENDING_S: _kept.erase(k)
	if not _pending.is_empty():
		if _now() - float(_pending.t) > PENDING_S:
			log.append({"ev": "expired", "move": set_of(_pending.slot), "t": _now()}); _pending = {}
		elif not _busy(_pending.slot) and locked(_pending.slot) <= 0.0:
			var p: Dictionary = _pending; _pending = {}
			_go(p.slot, p.action, bool(p.get("let_go", false)))
	_surf(delta)

func stance_off() -> void:
	for k in _kept.keys(): _release_kept(k, "power mode off")
	_kept.clear(); _pending = {}
	if pose.playing(): pose.stop()
	var ec = _ec()
	if ec != null and ec.surfing and rig != null and rig.has_method("get_pose"):   # the surf ends the VR way (a board is left)
		ec.move_stick = Vector2.ZERO; ec.sprint_f = 0.0
		var p: Dictionary = rig.get_pose()
		ec._surf_tick(E.SURF_OFF_S, p.head, float(p.get("floor", 0.0)), _on_floor())

func hud() -> Dictionary:
	var pips := []
	for f in ["form_1", "form_2", "form_3", "form_4", "form_5"]: pips.append(locked(f) <= 0.0)
	var line := ""
	if _now() - _notice_t < NOTICE_S: line = _notice
	elif _kept.has("left") or _kept.has("right"):
		line = "HOLDING — the mouse steers · let go of %s = THROW where you look" % Keybinds.chord("bend_left" if _kept.has("left") else "bend_right")
	elif _kept.has("flick"): line = "FLICK — the mouse steers · %s or let go: drop" % Keybinds.chord("bend_extra_ctrl")
	else:
		var ec = _ec()
		if ec != null and not (ec.last_refusal as Dictionary).is_empty() and Time.get_ticks_msec() / 1000.0 - float(ec.last_refusal.get("t", -1e9)) < NOTICE_S:
			line = str(ec.last_refusal.get("say", ec.last_refusal.get("why", "")))
	return {"pips": pips, "line": line}

## ---------- casting ----------
## a pose is still STRIKING its snapshots (not a kept one; its finish-display tail doesn't count — the next move may start the
## moment the last one was sent) or my structure is still rising (modifiers only)
func _busy(slot: String) -> bool:
	if pose.playing() and not pose.keeping() and pose.snaps.size() < pose.keys.size(): return true
	var sid := set_of(slot)
	return sid in E.MODIFIERS and _now() < _rise_until

func _go(slot: String, _action := "", let_go := false) -> void:
	var sid := set_of(slot)
	if sid == "": return
	var mirror := false
	if MOD_SET.has(slot): mirror = bool(MOD_SET[slot][1])
	var grounded := bool(pose.rec.def.sets.get(sid, {}).get("grounded_only", false))
	if grounded and not _on_floor():                                     # never a refusal: the HUD says it
		_say("%s: ground only" % sid.capitalize()); log.append({"ev": "skip", "move": sid, "why": "airborne", "t": _now()})
		return
	var ec = _ec()
	if ec == null: return
	if sid in E.MOVEMENT and ec.movement_off():
		_say("knocked — can't %s" % sid); log.append({"ev": "skip", "move": sid, "why": "knocked", "t": _now()})
		return
	if sid in ["hold_left", "hold_right", "flick"]:
		var k := "flick" if sid == "flick" else ("left" if sid == "hold_left" else "right")
		_kept.erase(k)
		_kept[k] = {"t0": -1.0, "slot": slot, "let_go": let_go or not bend.is_down(slot), "made": _now(), "throw": k != "flick"}
	DC.calibrate_now(bend, rig)
	if pose.keeping(): pose.stop()                                       # a new move takes the hands (a kept Hold's server side stays)
	var cool := float(pose.rec.def.sets.get(sid, {}).get("cooldown_s", 0.0))
	_cool[sid] = _now() + cool + DeskPose.POSE_S + DeskPose.LEAD_S       # (the pose time first: no second press of it meanwhile)
	pose.play_set(sid, func(steps): _send(sid, steps, cool), mirror)

func _send(sid: String, steps: Array, cool: float) -> void:
	var ec = _ec()
	if ec == null: return
	_cool[sid] = _now() + cool
	if E.RISE_S.has(sid): _rise_until = _now() + float(E.RISE_S[sid]) + RISE_PAD
	log.append({"ev": "sent", "move": sid, "t": _now()})
	ec.cast(sid, steps, not _on_floor())
	var k := "flick" if sid == "flick" else ("left" if sid == "hold_left" else ("right" if sid == "hold_right" else ""))
	if k != "" and _kept.has(k):                                         # KEEP the pose while the key is down (the hold point)
		_kept[k].t0 = _now()
		pose.keep("hold" if k != "flick" else "flick", k == "left")
	elif k == "": _rekeep()

## another move played over a kept Hold / Flick: once it is sent, the hands go back into the kept pose (the key is still down)
func _rekeep() -> void:
	for kk in ["flick", "left", "right"]:
		if _kept.has(kk) and float(_kept[kk].t0) >= 0.0 and not bool(_kept[kk].get("swung", false)):
			pose.keep("hold" if kk != "flick" else "flick", kk == "left"); return

## LMB / RMB while a Hold is kept: that hand (or the one holding) swings toward the crosshair — the server's hand-speed throw
func _throw_kept(slot: String) -> bool:
	var side := "left" if slot == "left" else "right"
	if not _kept.has(side): side = "right" if side == "left" else "left"
	if not _kept.has(side) or float(_kept[side].t0) < 0.0 or bool(_kept[side].get("swung", false)) or not pose.keeping(): return false
	if _now() - float(_kept[side].t0) < DC.HOLD_MIN_S: return true       # (too fresh: the server ignores it — eaten, not a Straight)
	log.append({"ev": "throw", "side": side, "t": _now()})
	pose.swing_hand(side, DC.look_dir(rig), DC.SWING_M, DC.SWING_S)
	# the server lets go on the hand's SPEED during the swing; a safety release follows (before the hands snap back to rest — a
	# rock still held then would be flung backwards by that snap)
	_kept[side].t0 = _now() - DC.HOLD_MIN_S + DC.SWING_S + 0.08; _kept[side].let_go = true; _kept[side].swung = true
	return true

## let go of a kept Hold / Flick: the hands leave the pose ⇒ the same release the VR keep tick sends
func _release_kept(k: String, why: String) -> void:
	if not _kept.has(k): return
	var was_cast := float(_kept[k].t0) >= 0.0
	_kept.erase(k)
	if pose.keeping() and pose.kept == ("flick" if k == "flick" else "hold"): pose.stop()
	if not was_cast: return
	var ec = _ec()
	if ec == null: return
	log.append({"ev": "release", "which": k, "why": why, "t": _now()})
	if ec._auth(): ec.release_for(DC._powers().my_key(), k)
	else: ec._release_up.rpc_id(1, k)

func _say(t: String) -> void:
	_notice = t; _notice_t = _now()
	if rig != null and rig.has_method("show_notice"): rig.show_notice(t, NOTICE_S)

## ---------- SURF (spec §3.3 Sprint / SURF: automatic) ----------
## The VR rule (earth_casts._surf_tick, E.surf_wants): the stick fully forward + the earth sprint running + moving that way at
## ≥ SURF_ON_V. Desktop: W = the stick forward, Shift (run) = the sprint; the same tick decides on and off and leaves the real
## board behind (its own surf_drop path). Not while a dash rail drives me (the tick checks).
func _surf(delta: float) -> void:
	var ec = _ec()
	if ec == null or rig == null or not rig.has_method("get_pose"): return
	var st := Vector2((1.0 if Keybinds.held("right") else 0.0) - (1.0 if Keybinds.held("left") else 0.0),
		(1.0 if Keybinds.held("forward") else 0.0) - (1.0 if Keybinds.held("back") else 0.0))
	ec.move_stick = st
	ec.sprint_f = 1.0 if (Keybinds.held("run") and st.y > 0.0) else 0.0
	var was: bool = ec.surfing
	var p: Dictionary = rig.get_pose()
	ec._surf_tick(delta, p.head, float(p.get("floor", 0.0)), _on_floor())
	if ec.surfing != was: log.append({"ev": "surf", "on": ec.surfing, "t": _now()})
