extends RefCounted
## DESKTOP COUNTERS — CATCH / RETURN / PARRY / CONTROL (hold) for FIRE and WATER (deskearth8f-1122, DEPLOY 8F, list DK-8F-D).
## Spec: profiles/vr_temple/specs/desktop_8f_2026-11-22.md (IRIS repo) §3.1 rows Catch / Return / Parry / Control, §3.2 row
## "Back / wash / wparry / hold L/R", §7 chain 3 ("Catch & return").
##
## THE ONE RULE (desk_bend.gd): desktop is a new INPUT path, not new mechanics. A desktop counter PLAYS the move's real earth pose on
## the procedural hands (desk_pose.gd, Zeke Q3) and sends the snapshots it struck through the SAME client call the VR rig's
## recogniser makes — fire_casts.bend(move, steps) (the server re-checks the pose; water moves go through it to
## water_casts.bend_water). Zero server changes, zero new RPCs. The pose is the telegraph VR players see.
##
##   (mmb8f-1122 — every key below is WITH THE POWER KEY HELD; slots from DeskBend.POWER_KEYS)
##   Q (slot catch) = catch (fire) / back (water) — earth "ball" set (Base → bow-draw). HELD = ready: it is sent the moment a ball is
##           worth catching (fire_casts.bend_worth / water_casts.bend_worth — the VR send gate: no stray sends burn a cast token)
##   E (slot return) while a caught ball hovers = return (fire) / wash (water) — earth "straight" set, right hand; a CLICK while it
##           hovers = the same with THAT hand
##   a CLICK while Q's catch is still WAITING = take it into that hand instead = CONTROL (fhold_l / fhold_r · hold_l / hold_r): the
##           ball rides that hand while the click is held; letting go = the hand SWINGS toward the crosshair (the server's hand-speed
##           throw, WBend.hold_throw) — "release = throw where you look". (slots hold_left / hold_right still work for a bound key)
##   X     = parry / wparry
##
## WHO USES IT: D2's desk_fire.gd / desk_water.gd own the fire / water stance and delegate these slots:
##     var counter = preload("res://scripts/desk_counter.gd").new()      # in setup(): counter.setup(bend, rig, "fire"|"water")
##     press(slot, a):   if counter.press(slot, a): return               # true = it was a counter slot (eaten)
##     release(slot, a, s): if counter.release(slot, a, s): return
##     locked(slot):     maxf(<own>, counter.locked(slot)) · tick(d): counter.tick(d) · hud(): counter.hud_into(d)
## It is ALSO a complete handler on its own (setup / press / release / locked / tick / hud), so a test (or a missing D2 file) can
## register it directly: bend.register("fire", DeskCounter.new()).
##
## Plus the shared POSE EXTENSION (KeepPose, used by desk_earth.gd too): keep a pose held while a key is down (Hold / Flick /
## Control) and SWING one hand (a hold throw) — on top of D1's DeskPose, which it extends (install() swaps it in once, same API).

const FB := preload("res://scripts/fire_bend.gd")
const WB := preload("res://scripts/water_bend.gd")

## the counter move per element per slot kind (fire_bend.MOVE_OF_SET / water_bend.MOVE_OF_SET, by the earth set they ride)
const MOVES := {
	"fire": {"catch": "catch", "return": "return", "parry": "parry", "hold_left": "fhold_l", "hold_right": "fhold_r"},
	"water": {"catch": "back", "return": "wash", "parry": "wparry", "hold_left": "hold_l", "hold_right": "hold_r"}}
## [Zeke Q3 / spec §3] the throw swing of a released Control: the hand travels SWING_M toward the crosshair in SWING_S
## (≈ 12 m/s — past earth's THROW_HAND_V 4.5 and water's HOLD_THROW_MPS 4.0 even after the server's 50 ms velocity filter)
const SWING_M := 0.6
const SWING_S := 0.05
const CATCH_WAIT_S := 0.35        ## a TAPPED catch keeps waiting for a worth-it ball this long (= FB.CATCH_ARM_S); HELD = until let go

## ---------- the pose extension: keep + swing (shared with desk_earth.gd) ----------
class KeepPose extends DeskPose:
	var kept := ""                         ## the pose id being kept ("" = none)
	var kept_mir := false
	var swing := {}                        ## {side, dir (world), t0, dur, dist} — an offset on that hand on top of the pose
	var swing_t := 0.0
	## keep a pose (after its cast's own play): the hands stay in it at the live head until stop() — never a done() call
	func keep(pid: String, mirrored: bool) -> void:
		play([[pid, mirrored, -LEAD_S], [pid, mirrored, 1.0e6]], Callable())
		kept = pid; kept_mir = mirrored; swing = {}
	func keeping() -> bool: return kept != "" and playing()
	func stop() -> void:
		super.stop(); kept = ""; swing = {}
	## one hand swings dist along dir over dur (a throw) — then the pose stops (the hands go back to rest)
	func swing_hand(side: String, dir: Vector3, dist := 0.6, dur := 0.05) -> void:
		if not playing(): return
		swing = {"side": side, "dir": dir.normalized(), "dist": dist, "dur": dur}; swing_t = 0.0
	func tick(delta: float, head: Transform3D, floor_y: float) -> void:
		super.tick(delta, head, floor_y)
		if not swing.is_empty():
			swing_t += delta
			if swing_t >= float(swing.dur) + HOLD_S: stop()
	func hands(head: Transform3D, floor_y: float, rest_l: Transform3D, rest_r: Transform3D) -> Dictionary:
		var h := super.hands(head, floor_y, rest_l, rest_r)
		if h.is_empty() or swing.is_empty(): return h
		var f := clampf(swing_t / maxf(float(swing.dur), 1e-3), 0.0, 1.0)
		var x: Transform3D = h[swing.side]
		x.origin += (swing.dir as Vector3) * float(swing.dist) * f
		h[swing.side] = x
		return h

## swap the bend's pose player for a KeepPose once (same API, same rec / calibration) — every handler then shares it
static func install(bend) -> KeepPose:
	if bend.pose is KeepPose: return bend.pose
	var kp := KeepPose.new()
	if bend.pose != null:
		kp.rec = bend.pose.rec
	bend.pose = kp
	return kp

## [Zeke Q3] the calibration the pose is built with = the one sent: from the desktop head NOW (a crouch is a shorter body — the
## recogniser's head-height check, e.g. stomp's 0.1 m, fails otherwise). Returns (H, S); the earth / fire senders get the same.
static func calibrate_now(bend, rig) -> Vector2:
	var hs := Vector2(1.62, 1.42)
	if rig != null and rig.has_method("get_pose"):
		var p: Dictionary = rig.get_pose()
		hs = bend.pose.calibrate_from_head(p.head, float(p.get("floor", 0.0)))
	var pw = _powers()
	if pw != null:
		if pw.earth != null: pw.earth.calibrate(hs.x, hs.y)
		if pw.fire != null:
			pw.fire.bend_calib = hs
			if pw.fire.bend_rec != null: pw.fire.bend_rec.calibrate(hs.x, hs.y)
	return hs

static func _powers():
	var ml = Engine.get_main_loop()
	var n = ml.root.get_node_or_null("Net") if ml is SceneTree else null
	return n.get("powers") if n != null else null

## the crosshair direction (camera −Z) — a released Control throws there
static func look_dir(rig) -> Vector3:
	if rig != null and rig.has_method("get_pose"):
		var h: Transform3D = rig.get_pose().head
		return -h.basis.z.normalized()
	return Vector3.FORWARD

## ---------- the counters ----------
var bend
var rig
var element := "fire"
var pose: KeepPose
var log: Array = []                       ## (tests + debug) {ev: sent|wait|skip|throw, move, t}
var _wait := {}                           ## a catch waiting for a worth-it ball: {until, held}
var _hold := ""                           ## the Control side being kept ("left" / "right" / "")
var _hold_t0 := 0.0
var _hold_key := ""                       ## (mmb8f) the bend slot whose key keeps the Control (hold_left / hold_right, or the click)
var _let_go := false                      ## the key is up but the hold is younger than HOLD_MIN_S: throw when it is old enough
const HOLD_MIN_S := 0.2                   ## the server ignores a throw in a hold's first 0.15 s (now_ok_throw / hold_t) — a TAP waits
var _busy_until := 0.0
var _cool := {}                           ## move → the time it may be sent again (the server's cooldown × 1: never refused)

func setup(b, r, el := "") -> void:
	bend = b; rig = r
	if el != "": element = el
	elif b != null and str(b.power) in MOVES: element = str(b.power)
	pose = install(b)

func _now() -> float: return bend.now() if bend != null else Time.get_ticks_msec() / 1000.0
func _fc(): var pw = _powers(); return pw.fire if pw != null else null
func _wc(): var pw = _powers(); return pw.water if pw != null else null
func move_of(kind: String) -> String: return str(MOVES.get(element, MOVES.fire).get(kind, ""))
func handles(slot: String) -> bool: return slot in ["catch", "return", "parry", "hold_left", "hold_right"] or (slot in ["left", "right"] and (holding_caught() or catch_waiting()))
## (mmb8f) a catch (MMB+Q) is waiting for its ball — a click now = TAKE it into that hand instead (Control)
func catch_waiting() -> bool: return not _wait.is_empty() and str(_wait.slot) == "catch"

## I hold a caught / controlled ball (fire) or parcel (water) right now — LMB / RMB = return / wash (the VR "Straight")
func holding_caught() -> bool:
	var me := _me()
	if element == "water":
		var wc = _wc()
		return wc != null and wc.has_method("bend_worth") and wc.bend_worth("wash", _head().origin)
	var fc = _fc()
	if fc == null: return false
	for bid in fc.balls: if int(fc.balls[bid].get("held_by", -1)) == me and fc.balls[bid].has("held"): return true
	return false

func _me() -> int:
	var pw = _powers()
	return int(pw.my_key()) if pw != null else -1
func _head() -> Transform3D:
	return rig.get_pose().head if rig != null and rig.has_method("get_pose") else Transform3D()

## the VR send gate (fire_casts.bend_worth / water_casts.bend_worth): is there something for this move right now?
func worth(move: String) -> bool:
	var h := _head().origin
	if element == "water":
		var wc = _wc()
		return wc != null and wc.has_method("bend_worth") and wc.bend_worth(move, h)
	var fc = _fc()
	return fc != null and fc.bend_worth(move, h)

## the server ARMS a catch / control only for a ball reaching CATCH_R within FB.CATCH_ARM_S of the cast arriving — and the desktop
## pose takes its own time first (the "ball" set ≈ 0.26 s, a one-pose hold ≈ 0.06 s). bend_worth's slack (+0.15 s) is for the VR
## send; a desktop press waits until the nearest incoming ball's ETA − the pose time fits the arm window (or it is already in reach).
func eta_ok(slot: String) -> bool:
	var pose_s := DeskPose.LEAD_S + (DeskPose.POSE_S if slot == "catch" else 0.0)
	var h := _head().origin
	var items: Dictionary = {}
	var who := "id"
	if element == "water":
		var wc = _wc(); who = "owner"
		if wc != null: items = wc.parcels
	else:
		var fc = _fc()
		if fc != null: items = fc.balls
	var me := _me()
	var best := INF
	for k in items:
		var b: Dictionary = items[k]
		if b.has("held") or int(b.get(who, -1)) == me or not (b.get("pos", Vector3.INF) as Vector3).is_finite(): continue
		best = minf(best, FB.catch_eta(b.pos, b.get("vel", Vector3.ZERO), h))
	return best - pose_s <= FB.CATCH_ARM_S - ETA_MARGIN_S
const ETA_MARGIN_S := 0.08                ## [tune] a physics tick or two + the rewind's rounding

## --- handler interface ---
func has_both() -> bool: return false
func locked(slot: String) -> float:
	# (int8f-1122) a left/right press is only a RETURN while a ball is caught — otherwise it is the element's own cast
	# (desk_fire/desk_water ask here first), so the Straight cooldown must not hold back a fresh fireball / water shot.
	if slot in ["left", "right"] and not holding_caught(): return maxf(_busy_until - _now(), 0.0)
	if slot == "return" and not holding_caught(): return 0.0          # (mmb8f) E with nothing caught: nothing to wait for
	var m := move_of("return" if slot in ["left", "right"] else slot)
	var t := maxf(_busy_until - _now(), 0.0)
	if m != "": t = maxf(t, float(_cool.get(m, 0.0)) - _now())
	return maxf(t, 0.0)

func press(slot: String, _action := "") -> bool:
	if slot in ["catch", "hold_left", "hold_right"]:                 # wait (while held / CATCH_WAIT_S) for a ball worth taking
		_wait = {"slot": slot, "until": _now() + CATCH_WAIT_S, "held": true}
		_try_catch()
		return true
	if slot in ["left", "right"] and catch_waiting():                # (mmb8f, spec: "MMB+Q = catch … or MMB+click = take it into
		var hs := "hold_" + slot                                     # that hand") the waiting catch becomes a CONTROL with that hand
		_wait = {"slot": hs, "until": _now() + CATCH_WAIT_S, "held": true, "key": slot}
		_try_catch()
		return true
	if slot in ["left", "right", "return"]:                          # (mmb8f) E = return (right hand); a click = return with that hand
		if not holding_caught(): return slot == "return"
		if _hold != "": _release_hold(false)                     # a Straight on a controlled ball = return it (VR: Straight)
		_send("return", "straight", slot == "left")
		return true
	if slot == "parry":
		_send("parry", "parry", false)
		return true
	return false

func release(slot: String, _action := "", _held_s := 0.0) -> bool:
	if not _wait.is_empty() and str(_wait.get("key", _wait.slot)) == slot: _wait.held = false
	if slot in ["left", "right"] and _hold == slot and _hold_key == slot:   # (mmb8f) the click that took it: let go = throw
		if _now() - _hold_t0 >= HOLD_MIN_S: _release_hold(true)
		else: _let_go = true
		return true
	if slot in ["catch", "return"]: return true
	if slot in ["hold_left", "hold_right"]:
		var side := "left" if slot == "hold_left" else "right"
		if _hold == side:
			if _now() - _hold_t0 >= HOLD_MIN_S: _release_hold(true)
			else: _let_go = true
		return true
	return slot in ["parry"]

func tick(_delta: float) -> void:
	if element == "water": _water_frame()
	if not _wait.is_empty(): _try_catch()
	if _hold != "" and _let_go and _now() - _hold_t0 >= HOLD_MIN_S: _release_hold(true)
	if _hold != "" and not pose.keeping() and pose.swing.is_empty(): _hold = ""     # something else took the hands
	if _hold != "" and not holding_caught() and _now() > _busy_until + 0.3:          # the ball was taken / snuffed: let the pose go
		_hold = ""; pose.stop()

## (the VR rig does this every tick in power_web_vr: wc.set_my_frame(head, look)) the server's offline "where am I" for water —
## the hit scan, the armed take, the held parcel's hover all read it. D2's desk_water.gd may set it too (idempotent).
func _water_frame() -> void:
	var wc = _wc()
	if wc == null or rig == null or not rig.has_method("get_pose"): return
	var h: Transform3D = rig.get_pose().head
	wc.set_my_frame(h.origin, -h.basis.z)

func stance_off() -> void:
	_wait = {}
	if _hold != "": _hold = ""; pose.stop()

func hud() -> Dictionary:
	var d := {}
	hud_into(d)
	return d
func hud_into(d: Dictionary) -> void:
	if holding_caught():
		d["line"] = "%s — %s%s" % ["RETURN" if element == "fire" else "WASH", Keybinds.chord("bend_strike"),
			"  ·  let go = throw" if _hold != "" else ""]
	elif not _wait.is_empty():
		d["line"] = "Ready to %s…" % (("catch  ·  %s / %s = take it into that hand" % [Keybinds.chord("bend_left"), Keybinds.chord("bend_right")]) if str(_wait.slot) == "catch" else "take it into that hand")

## --- internals ---
func _try_catch() -> void:
	if _now() > float(_wait.until) and not bool(_wait.held): _wait = {}; return
	if pose.playing() and not pose.keeping() and pose.snaps.size() < pose.keys.size(): return
	var slot := str(_wait.slot)
	var m := move_of(slot)
	if not worth(m) or not eta_ok(slot): return
	var held := bool(_wait.held)
	var key := str(_wait.get("key", slot))
	_wait = {}
	if slot == "catch": _send("catch", "ball", false); return
	var side := "left" if slot == "hold_left" else "right"            # CONTROL: the ball rides that hand while the key is down
	_send(slot, slot, false, func(): _start_hold(side, key, held))

## play the set's pose (calibrated to the head NOW), then send its struck snapshots to fire_casts.bend (fire AND water moves)
func _send(kind: String, set_id: String, mirror: bool, after := Callable()) -> void:
	var m := move_of(kind)
	if m == "": return
	var fc = _fc()
	if fc == null: return
	calibrate_now(bend, rig)
	var cool := float(pose.rec.def.sets.get(set_id, {}).get("cooldown_s", 0.0))
	_busy_until = _now() + DeskPose.POSE_S + DeskPose.LEAD_S
	if pose.keeping(): pose.stop()
	pose.play_set(set_id, func(steps):
		log.append({"ev": "sent", "move": m, "t": _now()})
		_cool[m] = _now() + cool
		fc.bend(m, steps)
		if after.is_valid(): after.call(), mirror)

func _start_hold(side: String, slot: String, held := true) -> void:
	_hold = side; _hold_key = slot; _hold_t0 = _now(); _let_go = not held or not bend.is_down(slot)
	pose.keep("hold", side == "left")

## let go of a Control: swing that hand toward the crosshair (the server's hand-speed throw) — or, `throw` false, just drop the pose
func _release_hold(throw: bool) -> void:
	var side := _hold
	_hold = ""; _let_go = false
	if throw and pose.keeping():
		log.append({"ev": "throw", "side": side, "t": _now()})
		pose.swing_hand(side, look_dir(rig), SWING_M, SWING_S)
	else: pose.stop()
