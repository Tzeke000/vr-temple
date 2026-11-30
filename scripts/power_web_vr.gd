extends XRToolsMovementProvider
## VR SUPERPOWER CONTROLS — an XR Tools movement provider on the VR rig (world.gd attaches it to the XROrigin;
## rig_xr.refresh_movement_providers() picks it up). Physics: web_sling.gd (strands in hand), web_strands.gd (loose +
## constructed strands), web_glue.gd (web balls + glue), flight.gd. Thresholds: web_tuning.gd (data/web_tuning.tres).
## DESIGN CONTRACT: Zeke + Vale's spec 10-25 (research/spider_web_vr_technical_spec_zeke_vale_2026-10-25.txt).
##
## Each hand runs its OWN state machine, behind ONE arbitration rule — ★ OBJECTS FIRST: a held thing's trigger is ITS
## trigger (the laser pistol fires, never a web); anything grabbable in reach (prop, climbing hold, bow string, someone's
## antenna, a slime, Iris, XR Tools' 3 m pointing-grab) takes the grip AND a trigger squeeze; only then powers.
##   FREE · HOLDING_OBJECT · HOLDING_STRAND · GRIPPING_WEB (a constructed strand) · CLIMBING (wall cling) · STUCK · SPENT
##
##  WEB SLINGING (power on)
##    TRIGGER fully pressed      shoot a strand where that hand points (aim assist) — short buzz; still held when it lands =
##                               stuck (firmer buzz), hold to swing
##    let go of the TRIGGER      the strand stays, HANGING from its anchor for 10 s — anyone can grab it (grip), grabbing
##                               pauses the clock, every release restarts 10 s (let go before it lands: it hangs too)
##    PULL the hand back         (relative to your HEAD) — how hard you yank = how hard you're flung along it (capped)
##    THUMBSTICK up / down       reel in / pay out (curved, dead zone: 20 % creeps, 100 % races); centred = holds length
##    THUMBSTICK CLICK           tie the held strand off to what that hand is touching: a wall/floor/ceiling, a loose
##                               prop, or your own TORSO (hands-free) — confirm buzz. Gripping a TIED strand: click
##                               dissolves just that one. Empty hand at your chest: click unties your torso strand.
##    GRIP a hanging/tied strand grab it: hang + swing on a hanging one, climb a tied one hand over hand
##    GRIP twice quickly         a web BALL of this hand's size + material (wrist-forward, straight, no aim assist)
##    GRIP twice + HOLD          cycle the size normal → large → XL (1 / 2 / 3 pulses); letting go only SELECTS it (Zeke)
##    B (right) / Y (left) twice toggle that hand's ball material sticky ↔ elastic (sticky: 2 quick pulses, elastic: 1 long)
##    GRIP on any surface        cling — climb walls hand over hand
##  ANYONE (power or not): grab + swing on hanging strands, climb tied ones. WITHOUT the power, a hand that touches a
##    STICKY blob STICKS (pull it away hard to peel it free); turning the power on frees it.
##  JUMPS + WALL RUNS (web power or none; spec §8)
##    A tap = a small jump; HOLD A = charge (buzzes build), let go = a bigger jump (powered: much bigger); next to a wall
##    it's a WALL JUMP (away + up, keeping your momentum). Fly along a wall fast enough and close enough, roughly
##    PARALLEL (head-on never counts) = WALL RUN: you keep going, sag as you slow, then drop off. No auto-crawl —
##    grab the wall to climb. Humans: a short run, ~2 good wall jumps; powered: chain them as long as you keep moving.
##  FLIGHT (power)               A, A in the air = fly; a FIST punched out = fly that way (reach = speed, both = boost);
##                               open hands = hover; left stick drifts; A, A = stop.
## Not while the menu is open; in TELEPORT locomotion the left trigger stays the teleport.
## COMFORT: while webbed/flying the XR Tools vignette follows ACCELERATION beyond 1 g (not speed); the camera never rolls.
const WebSling := preload("res://scripts/web_sling.gd")
const FlightPower := preload("res://scripts/flight.gd")
const WebTuning := preload("res://scripts/web_tuning.gd")
const PowerCast := preload("res://scripts/power_cast.gd")      ## (powersfw-1110) the shared charge/release for registry powers
const PowerRegistry := preload("res://scripts/power_registry.gd")
const InputArbiter := preload("res://scripts/input_arbiter.gd")   ## (6C W0) the element-neutral button/gesture layer
const PowerFx := preload("res://scripts/power_fx.gd")
const CalibCastGate := preload("res://scripts/calib_cast_gate.gd")   ## (d7a-calibcast-1115) no casting during calibration
const CHEST_H := 1.2
const FIST_GRIP := 0.75
const VIG_INNER := 0.55
const SIZE_NAMES := ["normal", "large", "extra-large"]
const HAPTIC := {"cast_start": [0.15, 0.02], "cast_ready": [0.4, 0.05], "cast": [0.5, 0.05], "fizzle": [0.1, 0.03], "fire": [0.35, 0.025], "attach": [0.7, 0.07], "miss": [0.12, 0.03], "ball": [0.45, 0.04], "cling": [0.3, 0.05],
	"grab": [0.25, 0.04], "catch": [0.6, 0.08], "snap": [1.0, 0.15], "thrust": [0.2, 0.05], "tie": [0.8, 0.1], "size": [0.4, 0.03],
	"sticky": [0.5, 0.03], "elastic": [0.3, 0.25], "strand": [0.35, 0.05], "stuck": [0.6, 0.12], "peel": [0.5, 0.06], "dissolve": [0.4, 0.08],
	"fling": [0.7, 0.06]}

@export var order: int = 60         ## after turn (5) / direct (10) / climb (15) / jump (20): snap turn still works mid-swing
var rig: Node                       ## rig_xr.gd
var web: WebSling
var fly = FlightPower.new()
var T = WebTuning.get_tuning()
var test_input = null               ## tests: [{trigger, grip, stick, ax, by, stick_click}, {…}] instead of the controllers
var test_palm = null                ## tests: [Vector3, Vector3] palm positions instead of the rig's palm poses
var state := ["FREE", "FREE"]       ## per hand (spec §9)
var _src := ["", ""]                ## HOLDING_STRAND / HOLDING_OBJECT: "trigger" | "grip"
var _armed := [true, true]
var _grip_on := [false, false]
var _tsq_t := [-100.0, -100.0]      ## when this hand's trigger last crossed trig_grab going UP (the squeeze's start), physics time
## (deployfix-1106) …and the same edge on the WALL clock (µs). The squeeze's AGE is judged on this one: a hand closes in real
## time, but physics time crawls in a hitch (VR caps 3 steps/frame: at 3 fps 1 s of real time is 0.1 s of _ptime), so a fist
## closed 0.6 s before it landed on a crate read as a 0.06 s "fresh" squeeze and GRABBED (xr/mech P1/P2, engine-1106 4/5 runs
## at 2–4 fps on arriving in Lumen). The stamp is taken in the step that SEES the edge, so a real squeeze ON the thing still
## reads ≈ 0 s old whatever the frame rate.
var _tsq_us := [-100000000, -100000000]
var _tsq_up := [true, true]
var _tlog_t := [-100.0, -100.0]     ## (one strike_no_grab log line per squeeze)         ## the trigger is below trig_grab (the next crossing is a new squeeze)
var _grip_t := [-10.0, -10.0]       ## last empty grip press (double-tap window)
var _dbl := [null, null]            ## the second press of a double grip: {t0, cycled, next}
var ball_size := [0, 0]
var ball_mat := ["sticky", "sticky"]
var _by_t := [-10.0, -10.0]
var _by_pending := [false, false]
var _cling := [null, null]          ## temp XR Tools climbable (wall cling, a tied strand, a stuck hand)
var _cling_kind := ["", ""]         ## "wall" | "built" | "stuck"
var _cling_strand := ["", ""]       ## the constructed strand id a GRIPPING_WEB hand holds
var _cling_t := [0.0, 0.0]          ## (constructed strand: where along it, 0…1)
var _loose_of := {}                 ## hand → the loose strand id it grabbed (grip)
var _hand_vel := [Vector3.ZERO, Vector3.ZERO]
var _click_was := [false, false]
var _by_was := [false, false]
var _thrusting := [false, false]
var _ax_was := false
var _v_prev := Vector3.ZERO
var _vig_saved := -1.0
var _flying_t := 0.0
var vig_want := 1.0                    ## (tests) the vignette radius the comfort pass asked for last
var events: Array = []              ## what happened (tests + the XR probe): {ev, hand, …}
var _probe: FileAccess
var _probe_path := ""
var _probe_n := 0
var _cmd_ofs := 0

func _init() -> void:
	add_to_group("movement_providers")

func _ready() -> void:
	super()
	web = WebSling.new(); web.name = "WebSling"; web.rig = rig; add_child(web)
	tent_sling = WebSling.new(); tent_sling.name = "TentacleSling"; tent_sling.rig = rig; add_child(tent_sling)   # (7A) the tentacle tip's swing: PRIVATE (no strand look, no web net events)
	web.attached.connect(func(h, at):
		if h < 2: _log("attach", h, {"at": _v(at)}); _buzz(h, "attach")
		Net.powers.web_event(h, true, at, web.anchor_body(h)))
	web.detached.connect(func(h): _log("detach", h); Net.powers.web_event(h, false, Vector3.ZERO))
	web.fired.connect(func(h, from, to, will_hit): _log("fire", h, {"to": _v(to), "will_hit": will_hit}); Net.powers.web_fire(h, from, to))
	web.snapped.connect(func(h):
		_log("snap", h)
		if h < 2:
			_buzz(h, "snap"); _loose_of.erase(h)
			if state[h] in ["HOLDING_STRAND", "SPENT"]: state[h] = "FREE"   # (10-26 W16 flake: an OLD strand snapping must never
		)                                                         #  wipe a STUCK/CLIMBING hand's state — it stayed glued, untracked)
	web.flung.connect(func(h, spd):
		_log("fling", h, {"speed": snappedf(spd, 0.01)})
		if h < 2: _buzz(h, "fling", clamp(spd / float(T.fling_max_mps), 0.25, 1.0)))
	web.released.connect(_on_released)
	web.landed_loose.connect(func(h, info): var id: String = Net.powers.strands.add_loose(info); _log("loose", h, {"id": id, "landed": true}))
	if rig: web.player_kg = Strength.body_kg(rig)
	_probe_path = OS.get_environment("IRIS_XR_PROBE")
	if _probe_path != "":
		_probe = FileAccess.open(_probe_path + ".web", FileAccess.WRITE)
		if FileAccess.file_exists(_probe_path + ".web.cmd"): _cmd_ofs = FileAccess.get_file_as_string(_probe_path + ".web.cmd").length()   # never replay an old run

## a strand let go of (trigger up / grip open / untied): it goes on HANGING from its anchor (10 s) — a fresh loose
## strand, or the loose strand this hand had grabbed (its clock restarts)
func _on_released(h: int, info: Dictionary) -> void:
	var st = Net.powers.strands
	if _loose_of.has(h):
		var lid: String = _loose_of[h]; _loose_of.erase(h)
		st.release_loose(lid, info); _log("loose_release", h, {"id": lid})
	else:
		var id: String = st.add_loose(info); _log("loose", h, {"id": id})

func _buzz(h: int, kind: String, scale := 1.0) -> void:
	var hp: Array = HAPTIC.get(kind, [0.3, 0.03])
	_log("buzz", h, {"kind": kind, "amp": snappedf(float(hp[0]) * scale, 0.01), "secs": hp[1]})
	if rig and rig.has_method("haptic"): rig.haptic("L" if h == 0 else "R", clamp(float(hp[0]) * scale, 0.0, 1.0), float(hp[1]))

## n distinct pulses (ball sizes: 1 / 2 / 3) — web_tuning size_pulse_s / size_gap_s / size_amp; a newer train cancels an
## older one on that hand (they never interleave)
var _pulse_gen := [0, 0]
func _pulses(h: int, n: int) -> void:
	_pulse_gen[h] += 1
	var gen: int = _pulse_gen[h]
	var amp: float = float(T.size_amp[clampi(n - 1, 0, T.size_amp.size() - 1)])
	for k in n:
		if _pulse_gen[h] != gen: return
		_log("buzz", h, {"kind": "size", "amp": snappedf(amp, 0.01), "secs": T.size_pulse_s, "n": k + 1, "of": n})
		if rig and rig.has_method("haptic"): rig.haptic("L" if h == 0 else "R", amp, float(T.size_pulse_s))
		if k < n - 1: await get_tree().create_timer(float(T.size_pulse_s) + float(T.size_gap_s)).timeout

func _log(ev: String, h := -1, extra := {}) -> void:
	var d := {"ev": ev, "hand": h, "t": snappedf(Time.get_ticks_msec() / 1000.0, 0.001)}
	d.merge(extra)
	events.append(d)
	if events.size() > 400: events.remove_at(0)
	if _probe: _probe.store_line(JSON.stringify({"ev": "wev", "e": d})); _probe.flush()

func _ctrl(i: int) -> XRController3D:
	return rig.left if i == 0 else rig.right

func _palm(i: int) -> Vector3:
	if test_palm != null: return test_palm[i]
	var p: XRController3D = rig.palm_l if i == 0 else rig.palm_r
	return p.global_position if p else _ctrl(i).global_position

## the palm pose is real (rig_xr.palm_valid): during a slow VR boot an untracked hand sits at the rig origin — at the feet —
## and a trigger grab searched for objects THERE (bug pass 1, 10-27)
var test_untracked = null              ## (tests, 6C ice W5) [bool, bool]: that hand's tracking is LOST (palm_valid false)
func _palm_ok(i: int) -> bool:
	if test_untracked != null and bool(test_untracked[i]): return false
	return test_palm != null or not rig.has_method("palm_valid") or rig.palm_valid(i)

func _input_of(i: int) -> Dictionary:
	if test_input != null: return test_input[i]
	# (moto9b-1124, Zeke 11-24 (c)) a hand ON a bike's grip is the BIKE's (its trigger is the front brake / clutch): the powers see an
	# open, idle hand; a hand OFF the bar is free again (powers, guns). Guard: unit/moto_controls_unit U11.
	if Motos.riding != null and bool(Motos.hand_on[i]): return {"trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO}
	if rig.has_method("input_state"): return rig.input_state(i)
	var c := _ctrl(i)
	return {"trigger": c.get_float("trigger"), "grip": c.get_float("grip"), "stick": c.get_vector2("primary")}

## the grab rule for hand i (see rig_xr "THE ONE GRAB RULE")
func _grab_on(i: int, st: Dictionary) -> bool:
	# the same band on this frame's own input dict (not rig.grab_held: reading the rig's per-_process state shifted the web's
	# grip a frame against flight + the pickup — xr/web W9f/W13c went red)
	return FingerMap.grab_band(bool(_grip_on[i]), FingerMap.solved_from_state(st))

func _pk(i: int):
	return rig._pickup(i) if rig.has_method("_pickup") else null

func _powered() -> bool: return Net.powers.mine() == "web"

## the hand holds an OBJECT (a prop, the pistol …) — not one of my own climbing holds
func _holding_object(i: int) -> bool:
	var pk = _pk(i)
	return pk != null and is_instance_valid(pk.picked_up_object) and pk.picked_up_object != _cling[i]

## something XR Tools could pick up in this hand's reach → that node (else null)
func _grab_target(i: int):
	if not _palm_ok(i): return null
	var pk = _pk(i)
	if pk:
		var g = pk._get_closest_grab()
		if g != null and is_instance_valid(g): return g
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = float(T.grab_guard_m)
	q.shape = sp; q.transform = Transform3D(Basis(), _palm(i)); q.collision_mask = Layers.PROPS | Layers.HELD | Layers.CLIMBABLE
	var best = null; var bd := INF
	for r in rig.get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c = r.collider
		if c == null or not c.has_method("pick_up"): continue
		if c.has_method("can_pick_up") and pk and not c.can_pick_up(pk): continue
		var d: float = (c as Node3D).global_position.distance_to(_palm(i))
		if d < bd: bd = d; best = c
	return best

## XR Tools' own pointing-grab (3 m cone) has something lined up — a grip there is a grab too
func _ranged_target(i: int) -> bool:
	var pk = _pk(i)
	return pk != null and not is_instance_valid(pk.picked_up_object) and is_instance_valid(pk.closest_object) and not (pk.closest_object is XRToolsClimbable)

## the rig's own grab targets (rig_xr.gd grip chain): a bow in the other hand, the quiver, a slime, an antenna, Iris
func _rig_target_near(i: int) -> bool:
	if not _palm_ok(i): return false
	var palm := _palm(i)
	var other: XRController3D = rig.right if i == 0 else rig.left
	for bw in get_tree().get_nodes_in_group("bow"):
		if bw.has_method("is_picked_up") and bw.is_picked_up() and bw.get_picked_up_by_controller() == other: return true
	for s in get_tree().get_nodes_in_group("slime"):
		if s.has_method("near") and s.near(palm, 0.08): return true
	for cl in get_tree().get_nodes_in_group("cloth"):                # a flag / banner under the palm (10-27): the grip holds it
		if cl.has_method("near") and cl.near(palm, 0.07): return true
	for id in Net._remotes:
		var b = Net._remotes[id].body
		if b == null or b.get("springs") == null or not b.visible: continue
		for gp in b.springs.grab_points():
			if palm.distance_to(gp[1]) < 0.12: return true
	var ir = Net.iris_remote()
	if ir != null and palm.distance_to(ir._head.global_position) < 0.36: return true
	if ir != null and ir.iris and ir.iris.plug_at(palm) != "": return true       # one of Iris's four plugs (10-27): the grip takes it
	var head: Transform3D = rig.camera.global_transform
	if palm.distance_to(head * Vector3(0.12 if i == 1 else -0.12, -0.12, 0.2)) < 0.25 and not get_tree().get_nodes_in_group("arrow_item").is_empty(): return true
	return false

## this hand's trigger belongs to something else right now (menu, a panel it points at, teleport)
func _trigger_taken(i: int) -> bool:
	if not calib_gate.hand_ok(i): return true                     # (d7a-calibcast-1115) calibrating, or held through its end
	if rig.menu_panel and rig.menu_panel.visible: return true
	if i == 0 and str(Settings.get_value("comfort", "locomotion")) == "teleport": return true
	if i == 1 and Build.pen: return true                # (friends-1103) Build ▸ Pen on: the right trigger DRAWS (rig_xr) — not also a web
	if i == 1 and rig.pointer and is_instance_valid(rig.pointer.get("last_target")) and (rig.pointer.last_target.has_method("point_press") or rig.pointer.last_target.has_signal("pointer_event")): return true
	return false

# ---------------------------------------------------------------- registry powers (powersfw-1110, list: VR-241)
## A power from data/powers with a cast (fire, water … the PREVIEW stubs): each hand charges on the TRIGGER through
## power_cast.gd. Same arbitration as the web — OBJECTS FIRST: a hand holding / about to grab something never starts a
## charge, and nothing that takes the trigger (menu, teleport, pen, a laser target) starts one either. A hand already
## charging keeps reading its trigger (letting go is how you cast). Two READY palms of a coop_merge power (fire) within
## its merge_dist_m join: they charge to tier 2 and ONE cast goes out (the lower hand leads). No web/flight change: for
## those powers PowerRegistry.casts() is false and this returns at once.
var caster = PowerCast.new()
## (d7a-calibcast-1115, DEPLOY 7A — Zeke 11-15: "No cal first, then when it's done you can cast again") NO CASTING DURING
## CALIBRATION: rig_xr.calibrating() (the wrist Calib page open, or any calibration step running) closes calib_gate — every
## held charge / jet / stream ends as on a power switch (a READY charge does NOT fire), earth's recognizer goes deaf, no web
## shoots, and the server is told (powers.gd set_calibrating ⇒ it refuses casts from me too). At the end a hand still squeezing
## is SPENT till it lets go and the earth recognizer must see every held pose LEFT first — nothing made during it leaks out.
var calib_gate = CalibCastGate.new()
var test_calibrating = null            ## tests: true/false instead of rig.calibrating()
func _calib_tick() -> void:
	var cal: bool = bool(test_calibrating) if test_calibrating != null else (rig != null and rig.has_method("calibrating") and rig.calibrating())
	var held := [0.0, 0.0]
	for i in 2:
		var st := _input_of(i)
		held[i] = maxf(float(st.get("trigger", 0.0)), float(st.get("grip", 0.0)))
	var ev: String = calib_gate.tick(cal, held)
	if ev == "": return
	var pw = Net.powers
	if ev == "start":
		caster.set_power(""); _fire_reset(""); _water_reset()      # (as frozen / a power switch: nothing is cast)
		for o in _orbs: if o and is_instance_valid(o): o.visible = false
	if pw:
		if pw.has_method("set_calibrating"): pw.set_calibrating(ev == "start")
		if pw.get("earth") and pw.earth.has_method("set_hushed"): pw.earth.set_hushed(ev == "start")
	_log("calib_" + ("lock" if ev == "start" else "unlock"), -1, {"spent": calib_gate.spent.duplicate()})
var cast_events: Array = []           ## tests: every charge event {ev, hand, tier, held_s}
var _orbs := [null, null]
func _casts(delta: float) -> void:
	var p: String = Net.powers.mine()
	if p != caster.power:                                         # a power switch: held charges end, nothing is cast
		caster.set_power(p)
		for o in _orbs: if o and is_instance_valid(o): o.queue_free()
		_orbs = [null, null]
		_fire_reset(p)
		_water_reset()
		_thaw_sfx_end()                                            # (d7b-rest-1115) a power switch ends a melt crackle too
	_calib_tick()                                                 # (d7a-calibcast-1115) THE calibration gate, every power, every tick
	if calib_gate.blocked:
		for o in _orbs: if o and is_instance_valid(o): o.visible = false
		return
	if not PowerRegistry.casts(p):
		for o in _orbs: if o and is_instance_valid(o): o.visible = false
		_thaw_tell(0)
		return
	if rig.has_method("status_mult") and rig.status_mult() <= 0.0:   # (6C water W4) FROZEN (Zeke Q8): no casting — every held
		if not _was_frozen:                                           # charge / jet / fist ends (as a power switch), nothing is cast
			_was_frozen = true; caster.set_power(""); _fire_reset(""); _water_reset(); _log("frozen", -1)
		if p == "fire": _thaw_hold(); return                          # (d7b-rest-1115) …except a fire user's MELT: fire in the palms
		for o in _orbs: if o and is_instance_valid(o): o.visible = false
		_thaw_tell(0)
		return
	if _was_frozen: _thaw_sfx_end(); _thaw_free_sfx()              # (d7b-rest-1115) the melt crackle stops the tick I thaw out (+ 7B: the ice pops free)
	_was_frozen = false
	if p == "fire":
		_fire_casts(delta)
		_thaw_tell(fire_hands_lit())                                  # (d7b-rest-1115) fire held while SLOWED melts the slow faster
		return
	_thaw_tell(0)
	if p == "earth": return                                        # (earthE1-1114) earth = POSES, no buttons (Zeke): physics_movement → EarthCasts.local_tick
	if p == "water": _water_casts(delta); return              # (6C water W1) make/draw into the server-owned pool
	var d := PowerRegistry.def(p)
	var groups := [["0"], ["1"]]
	if bool(d.get("coop_merge", false)):
		groups = PowerCast.group_hands([{"key": "0", "pos": _palm(0), "ready": caster.merge_ready(0)},
			{"key": "1", "pos": _palm(1), "ready": caster.merge_ready(1)}], float(d.get("merge_dist_m", 0.1)))
	for i in 2:
		var g: Array = groups.filter(func(x): return str(i) in x)[0]
		var trig := 0.0
		if caster.state(i) != "IDLE": trig = float(_input_of(i).get("trigger", 0.0))
		elif _palm_ok(i) and not _trigger_taken(i) and float(_input_of(i).get("trigger", 0.0)) >= PowerCast.PRESS and not grab_intent(i):
			trig = float(_input_of(i).get("trigger", 0.0))
		var ev: Dictionary = caster.tick(i, delta, trig, g.size())
		if not ev.is_empty():
			if ev.ev == "cast" and g.size() > 1 and str(g[0]) != str(i): ev.ev = "merged"   # the lead hand casts for the group
			cast_events.append(ev); _log("cast_" + str(ev.ev), i, {"tier": ev.tier, "held": snappedf(float(ev.held_s), 0.01)})
			_buzz(i, {"start": "cast_start", "ready": "cast_ready", "cast": "cast", "fizzle": "fizzle"}.get(ev.ev, "cast"))
			if ev.ev == "cast": Net.powers.cast(i, _palm(i), -_ctrl(i).global_transform.basis.z, int(ev.tier))
		if not PowerFx.headless():
			if _orbs[i] == null or not is_instance_valid(_orbs[i]):
				var c: Array = d.get("color", [1, 1, 1]); _orbs[i] = PowerFx.make_orb(self, Color(float(c[0]), float(c[1]), float(c[2])))
			PowerFx.set_orb(_orbs[i], _palm(i), caster.progress(i), caster.state(i) == "READY")

# ---------------------------------------------------------------- FIRE THAW (d7b-rest-1115, list: none)
## Zeke 11-14: a fire user frozen solid or slowed melts out faster with fire in their hands ("two fireballs" = ×3, one = ×2 —
## status_fx.THAW_FIRE_MULT). SLOWED: any hand with fire in it counts (charging / READY / resting ball, fist, jet).
## FROZEN: casting is blocked (Q8) — the one exception: holding a trigger (palm free, trigger not taken by a menu/pointer)
## lights a small flame in that palm that casts NOTHING; it only tells the server "n hands of fire". The server checks the
## power is fire and runs the thaw (status_fx.thaw_step). tests read thaw_hands / thaw_events.
var thaw_hands := 0                    ## tests: what I last told status_fx
var thaw_events: Array = []            ## tests: {ev: thaw_on|thaw_off, n, t}
var test_thaw_trig = null              ## tests: [float, float] trigger values while frozen (no controllers headless)

func fire_hands_lit() -> int:
	var n := 0
	for i in 2:
		if caster.state(i) != "IDLE" or str(fire_hand.mode[i]) != "" or bool(fire_hand.rest[i]): n += 1
	return n

func _thaw_hold() -> void:
	var n := 0
	for i in 2:
		var trig := float(test_thaw_trig[i]) if test_thaw_trig != null else float(_input_of(i).get("trigger", 0.0))
		var lit := trig >= PowerCast.PRESS and (test_thaw_trig != null or (_palm_ok(i) and not _trigger_taken(i)))
		if lit: n += 1
		_thaw_sfx(i, lit)
		if not PowerFx.headless():
			if lit and (_orbs[i] == null or not is_instance_valid(_orbs[i])): _orbs[i] = PowerFx.make_orb(self, Color(1.0, 0.45, 0.1))
			if _orbs[i] and is_instance_valid(_orbs[i]):
				_orbs[i].visible = lit
				if lit: PowerFx.set_orb(_orbs[i], _palm(i), 0.5, false)
	_thaw_melt_sfx(n)
	_thaw_tell(n)

## the melt has a sound: a lit palm crackles (fire_sfx "crackle" — the READY palm ball's loop, Zeke's 1B pick) until it goes
## out or I thaw. Through FireCasts' own voice manager (its caps + levels); a headless bot gets the same bookkeeping.
func _thaw_sfx(i: int, lit: bool) -> void:
	var fc = Net.powers.fire if Net.powers else null
	if fc == null or fc.get("sfx") == null or not fc.sfx_on(): return
	if lit: fc.sfx.loop_set("thaw:%d" % i, "crackle", ball_at(i))
	elif fc.sfx.loop_on("thaw:%d" % i): fc.sfx.loop_end("thaw:%d" % i)

func _thaw_sfx_end() -> void:
	for i in 2: _thaw_sfx(i, false)
	_thaw_melt_sfx(0)

## (d7b-sounds-1115, list: 7B) the MELT itself, over the palm crackle: a sizzle loop while any palm burns, the ice CRACKING every
## THAW_CRACK_S (random in the range) of it, and the "pop free" (ice_break) the tick a freeze ends — any freeze, melted or timed
## out (_thaw_free_sfx). Same voices as the crackle (FireSfx: caps, levels); headless = the mock bookkeeping tests read.
const THAW_CRACK_S := Vector2(0.6, 1.3)
var _thaw_crack_at := -1.0
func _thaw_melt_sfx(n: int) -> void:
	var fc = Net.powers.fire if Net.powers else null
	if fc == null or fc.get("sfx") == null or not fc.sfx_on(): return
	if n <= 0:
		if fc.sfx.loop_on("thaw:sizzle"): fc.sfx.loop_end("thaw:sizzle")
		_thaw_crack_at = -1.0
		return
	var at: Vector3 = (ball_at(0) + ball_at(1)) * 0.5
	fc.sfx.loop_set("thaw:sizzle", "thaw_sizzle", at, 3.0 if n >= 2 else 0.0)
	if _thaw_crack_at < 0.0: _thaw_crack_at = _ptime + randf_range(0.15, 0.4)      # the first crack comes quickly
	elif _ptime >= _thaw_crack_at:
		fc.sfx.play("ice_crack", at, 0.0, randf_range(0.9, 1.1))
		_thaw_crack_at = _ptime + randf_range(THAW_CRACK_S.x, THAW_CRACK_S.y)

func _thaw_free_sfx() -> void:
	var fc = Net.powers.fire if Net.powers else null
	if fc == null or fc.get("sfx") == null or not fc.sfx_on(): return
	fc.sfx.play("ice_break", (ball_at(0) + ball_at(1)) * 0.5, 0.0, randf_range(0.95, 1.05))

func _thaw_tell(n: int) -> void:
	if n != thaw_hands:
		thaw_events.append({"ev": "thaw_on" if n > 0 else "thaw_off", "n": n, "t": snappedf(_ptime, 0.001)})
		if thaw_events.size() > 50: thaw_events.pop_front()
		if n > thaw_hands: for i in 2: _buzz(i, "cast_start")
	thaw_hands = n
	var st = Net.powers.get("status") if Net.powers else null
	if st != null and st.has_method("set_my_fire_hands"): st.set_my_fire_hands(n)

# ---------------------------------------------------------------- WATER (6C water W1, list: none)
## The water power's first layer (plan §W1): per hand, on the shared arbiter's held flags + palm pose —
##   palm UP   + trigger held 0.6 s, no grip  = MAKE 1 u into my floating pool (let go + hold again for the next)
##   palm DOWN + trigger held 0.6 s, no grip  = DRAW 1 u from the water that hand aims at (open water — river, fountain —
##                                              or a reclaimable puddle) within 6 m
## (water_power.hand_step). The pool is the SERVER's (water_casts.gd: ledger, cap 10 = Zeke Q5); this only asks. OBJECTS
## FIRST as everywhere: a hand whose trigger belongs to something else, or that is about to grab, never starts a make/draw.
## The pool is drawn in front of my chest on my body's YAW-smoothed forward (a glance doesn't swing it).
## data/powers/water.json says "face_chord": true ⇒ the power arbiter holds single B/Y presses back for the B+Y chord (C1/C3).
const WaterPower := preload("res://scripts/water_power.gd")
var water_hand := [WaterPower.hand_new(), WaterPower.hand_new()]
var water_events: Array = []           ## tests: {ev: gen|draw|draw_none|full, hand, t, …}
var water_events_dropped := 0          ## (tf7b-1116) tests: events the 200 cap dropped — a test that slices from a saved size()
                                       ## reads NOTHING once the log is full (waterpow SK21–SK23 red only in the full run)
var test_aim = null                    ## tests: [Vector3, Vector3] where each hand points (draw aim) instead of the controllers
var test_head_fwd = null               ## tests: the head's forward instead of the camera's
var _body_fwd := Vector3.ZERO
var _look_fwd := Vector3.FORWARD       ## (7A) the gaze this tick (pitch included): the pool's anchor
var _was_frozen := false               ## (W4) I was frozen last tick (the casts were cut once)

func _water_reset() -> void:
	water_hand = [WaterPower.hand_new(), WaterPower.hand_new()]
	_w_in = [false, false]; _w_pend = [{}, {}]; _w_scoop = [false, false]; _w_grip_was = [false, false]
	_w_jet = [false, false]
	if Net.powers and Net.powers.water: Net.powers.water.set_my_jets(null, null)   # (W3) my streams stop
	ice_hand = [WaterPower.ice_new(), WaterPower.ice_new()]; _ice_pair = {}; _ice_rel_sent = [false, false]   # (W5) held ice ends
	_ice_spent = [false, false]
	if Net.powers and Net.powers.ice: Net.powers.ice.end_mine()
	if Net.powers and Net.powers.ice_streams: Net.powers.ice_streams.stream([])   # (W7) my blizzard stops
	if skating: skating = false; _sk = {}; _wev("skate_off", -1, {"why": "reset"})   # (W8) the power went: no skating (the view settles back)
	_tent_reset()                                                 # (7A) my tentacles go back into the pool, the swing lets go

func _wev(ev: String, i: int, extra := {}) -> void:
	var d := {"ev": ev, "hand": i, "t": snappedf(_arb_t, 0.001)}; d.merge(extra)
	water_events.append(d); if water_events.size() > 200: water_events.pop_front(); water_events_dropped += 1
	_log("water_" + ev, i, extra)

func _water_casts(delta: float) -> void:
	var wc = Net.powers.water
	if wc == null: return
	var head: Vector3 = rig.camera.global_position if test_head == null else test_head
	var hf: Vector3 = -rig.camera.global_basis.z if test_head_fwd == null else test_head_fwd
	_body_fwd = WaterPower.body_yaw_step(_body_fwd, hf, delta)
	_look_fwd = hf
	wc.set_my_frame(head, hf)                                     # (7A) the pool rides the HEAD, pitch included (pool_centre_view)
	wc.set_my_hands(_palm(0), _palm(1), _palm_dir(0), _palm_dir(1))   # (7A) + palm normals: a handful floats ABOVE the palm
	wc.set_my_body_v(_body_vel())
	_water_tentacles(delta, wc)                                   # (7A) tentacle whips: the cast gesture + my chains (reads the REAL buttons)
	var _tm := _tent_mask_arb()                                   # (7A) a tentacle hand's buttons are the tentacle's: nothing below sees them
	_water_shots(wc, head)
	_water_jets(wc)
	_water_ice(head)                                              # (6C ice W5) icicle / ice ball / co-op mega ice ball
	for i in 2:
		var st: Dictionary = water_hand[i]
		var trig: bool = bool(arb.trig_on[i])
		if trig and float(st.t0) < 0.0 and (not _palm_ok(i) or _trigger_taken(i) or grab_intent(i)): trig = false   # objects first
		if trig and (WaterPower.ice_on(ice_hand[i]) or not _ice_pair.is_empty()): trig = false   # (icefix-1114) this hand holds ICE (a regrip of a resting icicle / ice ball is no make)
		var e: String = WaterPower.hand_step(st, _arb_t, trig, bool(arb.grip_on[i]), str(arb.palm[i]), bool(arb.dtap_hold[i]))
		if e == "": continue
		if wc.my_pool() >= WaterPower.POOL_MAX_U - WaterPower.EPS: _wev("full", i); _buzz(i, "miss"); continue
		if e == "gen":
			wc.gen(i); _wev("gen", i); _buzz(i, "cast_ready")
		else:
			var aim: Vector3 = (test_aim[i] as Vector3) if test_aim != null else -_ctrl(i).global_basis.z
			var dirs := [aim]
			var po = _palm_out(i)
			if po != null: dirs.append(po)
			var s: Dictionary = wc.find_source(_palm(i), dirs)
			if s.is_empty(): _wev("draw_none", i); _buzz(i, "miss"); continue
			if int(s.src) == -2: wc.draw_lq(i, str(s.lid))
			else: wc.draw(i, int(s.src), s.at)
			_wev("draw", i, {"src": int(s.src)}); _buzz(i, "cast_ready")
	_water_suck(wc)
	_tent_unmask_arb(_tm)

## (7A, Zeke 20:59: "BOTH palms down + both triggers at a water source = a big continuous SUCK … fills the pool ALL THE WAY TO
## FULL in one hold") both hands held in the draw pose past GEN_HOLD_S ⇒ a draw of SUCK_U every SUCK_STEP_S (server slot
## SUCK_HAND, its own pace) from the source both hands aim at, until full / dry / a trigger lets go. Each step shows the stream.
var _suck := {}
var suck_steps := 0                    ## (tests) suck requests sent this session
func _water_suck(wc) -> void:
	var both := true
	for i in 2:
		var st: Dictionary = water_hand[i]
		if not (bool(arb.trig_on[i]) and not bool(arb.grip_on[i]) and str(st.pose) == "DOWN" and float(st.t0) >= 0.0
				and _arb_t - float(st.t0) >= WaterPower.GEN_HOLD_S - 1e-6 and _palm_ok(i) and not WaterPower.ice_on(ice_hand[i])):
			both = false
	if both and wc.my_pool() >= WaterPower.POOL_MAX_U - WaterPower.EPS:
		if _suck.has("suck_t"): _wev("suck_full", -1); _buzz(0, "cast_ready"); _buzz(1, "cast_ready")
		_suck = {}; return
	if not WaterPower.suck_step(_suck, _arb_t, both): return
	var dirs := []
	for i in 2:
		dirs.append((test_aim[i] as Vector3) if test_aim != null else -_ctrl(i).global_basis.z)
		var po = _palm_out(i)
		if po != null: dirs.append(po)
	var s: Dictionary = wc.find_source((_palm(0) + _palm(1)) * 0.5, dirs)
	if s.is_empty(): _wev("suck_none", -1); return
	if int(s.src) == -2: wc.draw_lq(WaterPower.SUCK_HAND, str(s.lid))
	else: wc.draw(WaterPower.SUCK_HAND, int(s.src), s.at)
	suck_steps += 1; _wev("suck", -1, {"src": int(s.src)})

## (6C water W2) PUNCH SHOTS / DUMP / SCOOP, on the arbiter's flags (plan §3.1):
##   grip THEN trigger (arb.order GRIP_THEN_TRIG) = a FIST. A fist ENTERING my pool moving ≥ PUNCH_MIN_MPS along its
##   knuckles = a SHOT: 1 u (or what's left) launched at punch × SHOT_GAIN — fast punches fly fast (Zeke Q6). Punch again =
##   rapid fire. BOTH fists in within DUMP_SYNC_S = the DUMP (the whole pool, aimed at the sum of the two punches): a fist's
##   punch waits DUMP_SYNC_S for the other only while that other hand is a fist too.
##   grip (no trigger) with the palm INSIDE the pool = SCOOP SCOOP_U into the palm (objects first is waived inside the pool,
##   plan C8); letting the grip go with a throw ≥ SCOOP_THROW_MIN_MPS throws it (fire's throw_velocity_moving), slower = back
##   into the pool if the hand is in it, else it pours out as a puddle.
var test_fist_fwd = null               ## tests: [Vector3, Vector3] each fist's knuckle direction instead of the controllers
var _w_in := [false, false]            ## the fist/palm was inside my pool last tick
var _w_pend := [{}, {}]                ## a punch waiting DUMP_SYNC_S for the other fist: {t, mps, dir, at}
var _w_scoop := [false, false]         ## I asked for a scoop in this hand (till the grip lets go)
var _w_grip_was := [false, false]

func _fist_fwd(i: int) -> Vector3:
	if test_fist_fwd != null: return (test_fist_fwd[i] as Vector3).normalized()
	return -_ctrl(i).global_basis.z

func _water_shots(wc, head: Vector3) -> void:
	var u: float = wc.my_pool()
	var c: Vector3 = WaterPower.pool_centre_view(head, _look_fwd, u)
	var rr: float = WaterPower.punch_radius(u)
	var fist := [false, false]
	for i in 2: fist[i] = bool(arb.trig_on[i]) and bool(arb.grip_on[i]) and str(arb.order[i]) == "GRIP_THEN_TRIG" and calib_gate.hand_ok(i)
	# (7A, Zeke: "punch-shot timing window looser + VISIBLE") the pool GLOWS while a formed fist is within reach of it: the
	# punch is armed — punch it now. (water_casts reads punch_ready for my own pool's look.)
	var armed := false
	for i in 2: if fist[i] and u > WaterPower.EPS and _palm(i).distance_to(c) <= rr + WaterPower.PUNCH_ARMED_M: armed = true
	wc.punch_ready = armed
	var mate_near: bool = u <= WaterPower.EPS and wc.has_method("four_fist_mate_near") and wc.four_fist_mate_near(head)
	for i in 2:
		var at: Vector3 = _palm(i)
		var now_in := at.distance_to(c) <= rr
		var rel_v: Vector3 = _hand_world_vel(i) - _body_vel()          # the pool rides with my body: the punch is relative to it
		if fist[i] and (u > WaterPower.EPS or (mate_near and fist[1 - i])):   # (8B DK-D8-36) empty + a teammate = two of the FOUR fists
			var mps: float = WaterPower.punch_enter(bool(_w_in[i]), now_in, rel_v, _fist_fwd(i))
			if mps > 0.0: _w_pend[i] = {"t": _arb_t, "mps": mps, "dir": _fist_fwd(i), "at": at}
		elif fist[i] and not bool(_w_in[i]) and now_in and WaterPower.punch_mps(rel_v, _fist_fwd(i)) >= WaterPower.PUNCH_MIN_MPS:
			_wev("empty", i); _buzz(i, "miss")
		_w_in[i] = now_in
		# scoop: grip down (no trigger) with the palm in the pool
		var g: bool = bool(arb.grip_on[i]) and calib_gate.hand_ok(i)     # (d7a-calibcast-1115) a grip held through calibration is no scoop
		if g and not bool(_w_grip_was[i]) and not bool(arb.trig_on[i]) and now_in and u > WaterPower.EPS and not bool(_w_scoop[i]):
			_w_scoop[i] = true; wc.scoop(i, at); _wev("scoop", i); _buzz(i, "cast_ready")
		elif bool(_w_scoop[i]) and (not g or bool(arb.trig_on[i])):      # let go (a throw?) — or the trigger made it a FIST: it goes back
			_w_scoop[i] = false
			var hv: Vector3 = _hand_world_vel(i)
			var v: Vector3 = FirePower.throw_velocity_moving(hv, _body_vel(), 1) if not g and (hv - _body_vel()).length() >= WaterPower.SCOOP_THROW_MIN_MPS else Vector3.ZERO
			wc.scoop_release(i, at, v); _wev("throw" if v != Vector3.ZERO else "unscoop", i, {"v": snappedf(v.length(), 0.01)})
		_w_grip_was[i] = g
	# resolve the waiting punches: both within DUMP_SYNC_S = the dump, else each its own shot
	var p0: Dictionary = _w_pend[0]; var p1: Dictionary = _w_pend[1]
	if not p0.is_empty() and not p1.is_empty() and absf(float(p0.t) - float(p1.t)) <= WaterPower.DUMP_SYNC_S:
		var d: Vector3 = WaterPower.dump_dir(p0.dir, p1.dir)
		wc.dump(((p0.at as Vector3) + (p1.at as Vector3)) * 0.5, d, maxf(float(p0.mps), float(p1.mps)))
		_wev("dump", -1, {"mps": snappedf(maxf(float(p0.mps), float(p1.mps)), 0.01)}); _buzz(0, "cast"); _buzz(1, "cast")
		_w_pend = [{}, {}]
		return
	for i in 2:
		var p: Dictionary = _w_pend[i]
		if p.is_empty(): continue
		var waits: bool = fist[1 - i] and _w_pend[1 - i].is_empty() and _arb_t - float(p.t) < WaterPower.DUMP_SYNC_S
		if waits: continue
		if u <= WaterPower.EPS: _w_pend[i] = {}; continue                  # (8B) an empty pool's lone fist sends nothing (only the four-fist dump)
		wc.shoot(i, p.at, p.dir, float(p.mps)); _wev("shot", i, {"mps": snappedf(float(p.mps), 0.01)}); _buzz(i, "cast")
		_w_pend[i] = {}

## (6C ice W5, list: none) ICE PROJECTILES (plan §W5, Zeke's 11-14 answers; numbers + the pure hand machine in water_power.gd):
##   double-tap-and-HOLD the trigger (arb.dtap_hold) = that hand is ICE: the icicle charges from the 2nd press, 1.5 s (fire's
##   charge + ready haptic) · let go READY with a throwing motion = an ICICLE straight along the throw (ice_casts: server-checked;
##   hits slow 25 % for 3 s) · let go before READY = fizzle · tracking lost = cancel. OBJECTS FIRST: a trigger that belongs to
##   something else / a grab never starts ice.
##   my two ICE hands within 0.254 m = the ICE BALL: 3 s from the merge, both let go with a throw = one 18 m/s ball (slow 50 %).
##   CO-OP (online): a READY ice hand is OFFERED to the server (ice_casts.offer_palm, 10 Hz, with my own ball's charge to carry);
##   when it is in a shared cast (my_coop) the SERVER owns it — my trigger release is reported (coop_release) and the server
##   launches the one MEGA only when BOTH casters throw together (ice_coop.gd: 0.25 s, 35°) — a hit freezes 2 s + thaws 4 s.
var ice_hand := [WaterPower.ice_new(), WaterPower.ice_new()]
var _ice_pair := {}
var _ice_rel_sent := [false, false]    ## my hand in a shared ice cast has let go (reported once; a re-grip clears it)
var _ice_t := 0.0
var _ice_spent := [false, false]       ## (W7) this hand's ice was cancelled by the B+Y chord: no new charge till its trigger lets go
var _bliz_n := 0                       ## (W7) how many streams I reported last tick (tests: blizzard_streams events)

func _water_ice(head: Vector3) -> void:
	var ic = Net.powers.ice if Net.powers else null
	if ic == null: return
	ic.set_my_head(head)
	var now := _arb_t
	var trig := [bool(arb.trig_on[0]), bool(arb.trig_on[1])]
	var vels := [_hand_world_vel(0) - _body_vel(), _hand_world_vel(1) - _body_vel()]
	# (6C ice W7, Zeke Q2) the B+Y chord = the SKATING toggle: it cancels every ice charge AND blizzard on both hands (nothing
	# refunded, nothing sprays). The skating itself: W8 (_water_skate below).
	if "chord" in (arb.last_events[0] as Array) or "chord" in (arb.last_events[1] as Array):
		var co: Dictionary = InputArbiter.chord_outcome([str(ice_hand[0].state), str(ice_hand[1].state)])
		for i in (co.cancel as Array):
			ice_hand[i] = WaterPower.ice_new(); ic.offer_palm(i, Vector3.ZERO, false); _wev("ice_cancel_chord", i); _buzz(i, "fizzle")
			_ice_spent[i] = true                                    # spent until its trigger lets go (else the held dtap re-charges)
		if not (co.cancel as Array).is_empty(): _ice_pair = {}
		_wev("skate_toggle", -1, {"cancelled": co.cancel})
		_skate_toggle()                                             # (6C ice W8) the skating itself
	# (7A §5, Zeke 21:18 "why did that pillar spawn right in front of me?") ICE CASTS ARE SUPPRESSED WHILE SKATING: skating is
	# entered from ice + grip on both hands, so a re-charged ice hand + grip = a BLIZZARD, and a blizzard at the ground = an ICE
	# PILLAR — unasked. While skating: no ice charge, no blizzard, no stream (only the B+Y chord above, to stop). The WATER
	# attacks (pool shots / punch) stay on — the spec'd "attacking while skating" (SK14). Guard: water_power_test SK16.
	if skating:
		for i in 2:
			if str(ice_hand[i].state) != "" or WaterPower.ice_on(ice_hand[i]): ice_hand[i] = WaterPower.ice_new(); ic.offer_palm(i, Vector3.ZERO, false)
			_ice_spent[i] = true                                    # nothing re-charges until the trigger lets go after skating
		_ice_pair = {}
		var ist0 = Net.powers.ice_streams if Net.powers else null
		if ist0: ist0.stream([])
		if _bliz_n != 0: _wev("blizzard_streams", -1, {"n": 0, "kinds": [], "why": "skating"}); _bliz_n = 0
		return
	for i in 2:
		var cid: int = ic.my_coop(i)
		if cid != 0:                                                # the SERVER owns this hand's ice now
			var ch: Dictionary = WaterPower.ice_coop_hand(bool(trig[i]), bool(_ice_rel_sent[i]))
			if bool(ch.release): ic.coop_release(i, _hand_world_vel(i)); _wev("ice_coop_release", i, {"cid": cid})
			if bool(ch.regrip): _wev("ice_coop_regrip", i, {"cid": cid})
			_ice_rel_sent[i] = bool(ch.rel_sent)
			# (icefix-1114) a let-go hand is STILL offered (held=false: resting in the open palm) — else the server drops it
			# after PALM_TTL_S and a HELD (misaligned) ball fizzles; fire's rested palms do the same
			ic.offer_palm(i, _palm(i), true, _ice_charge_of(i, now) if bool(ch.held) else 0.0, bool(ch.held))
			ice_hand[i] = WaterPower.ice_new(); _ice_pair = {}
			continue
		_ice_rel_sent[i] = false
		var st: Dictionary = ice_hand[i]
		var dth: bool = bool(arb.dtap_hold[i])
		if not WaterPower.ice_on(st) and dth and (_trigger_taken(i) or grab_intent(i)): dth = false   # objects first
		if bool(_ice_spent[i]):                                     # (W7) cancelled by B+Y: nothing until the trigger is let go
			if not bool(trig[i]): _ice_spent[i] = false
			dth = false
		var grip_i: bool = bool(arb.grip_on[i]) and _ice_pair.is_empty() and calib_gate.hand_ok(i) and (str(st.state) == "BLIZZARD" or not grab_intent(i))   # (W7) objects first
		var e: String = WaterPower.ice_hand_step(st, now, dth, bool(trig[i]), _palm_ok(i), FirePower.is_lowered(_palm(i), head), grip_i)
		if e == "" and str(st.state) == "REST" and _holding_object(i): st.state = ""; e = "melt"   # grabbed something: it goes (fire)
		if e == "": pass
		elif not _ice_pair.is_empty() and e != "cancel": pass       # the pair owns both hands' releases
		elif e == "start": _wev("ice_start", i); _buzz(i, "cast_start"); ic.sfx("forming", _palm(i))   # (7A) the forming sound
		elif e == "ready": _wev("ice_ready", i); _buzz(i, "cast_ready"); ic.sfx("ready", _palm(i))
		elif e == "regrip": _wev("ice_regrip", i); _buzz(i, "cast_ready")
		elif e == "bliz_on": _wev("blizzard_on", i); _buzz(i, "thrust"); ic.offer_palm(i, Vector3.ZERO, false)   # (W7) streaming ≠ an offered ball
		elif e == "bliz_off": _wev("blizzard_off", i)                 # grip let go: the icicle is READY again
		elif e == "bliz_end": _wev("blizzard_end", i); _buzz(i, "fizzle")   # trigger let go while streaming: the ice is spent
		elif e == "fizzle" or e == "cancel" or e == "melt": _wev("ice_" + e, i); _buzz(i, "fizzle"); ic.offer_palm(i, Vector3.ZERO, false)
		elif e == "release":
			var v: Vector3 = WaterPower.ice_velocity(vels[i], 1)       # (Zeke 11-14) only a real THROW launches it — fire's path
			if v != Vector3.ZERO:
				ic.offer_palm(i, Vector3.ZERO, false)
				var vb: Vector3 = v + _body_vel().limit_length(FirePower.THROW_PLAYER_V_MAX)   # fire5a: it inherits my body's velocity
				ic.throw_ice(i, _palm(i), vb, 1, _body_vel()); _wev("icicle", i, {"speed": snappedf(vb.length(), 0.01)}); _buzz(i, "cast")
			else: WaterPower.ice_rest(st); _wev("ice_rest", i)         # no throw: it STAYS in the open palm (fire's REST)
		if str(st.state) in ["READY", "REST"] and _ice_pair.is_empty():   # co-op: offer it (a resting one held=false, as fire)
			ic.offer_palm(i, _palm(i), true, 0.0, str(st.state) == "READY")
	var r: Array = WaterPower.ice_pair_step(_ice_pair, ice_hand, now, _palm(0), _palm(1), trig, vels,
		[FirePower.is_lowered(_palm(0), head), FirePower.is_lowered(_palm(1), head)])
	_ice_pair = r[0]
	match str(r[1]):
		"merge": _wev("ice_merge", -1); _buzz(0, "cast_start"); _buzz(1, "cast_start"); ic.sfx("forming", (_palm(0) + _palm(1)) * 0.5)
		"ready": _wev("iceball_ready", -1); _buzz(0, "cast_ready"); _buzz(1, "cast_ready"); ic.sfx("ready", (_palm(0) + _palm(1)) * 0.5)
		"break": _wev("ice_break", -1)
		"rest": _wev("iceball_rest", -1)                          # (Zeke 11-14, as fire's mega) no throw: it stays between my palms
		"regrip": _wev("iceball_regrip", -1); _buzz(0, "cast_ready"); _buzz(1, "cast_ready")
		"fizzle", "melt":
			_wev("iceball_" + str(r[1]), -1); ice_hand = [WaterPower.ice_new(), WaterPower.ice_new()]
			for i in 2: ic.offer_palm(i, Vector3.ZERO, false)          # my ball is gone: its palms are no longer offered
		"launch":
			for i in 2: ic.offer_palm(i, Vector3.ZERO, false)
			var vb: Vector3 = (r[2] as Vector3) + _body_vel().limit_length(FirePower.THROW_PLAYER_V_MAX)
			ic.throw_ice(0, (_palm(0) + _palm(1)) * 0.5, vb, 2, _body_vel())
			_wev("iceball", -1, {"speed": snappedf(vb.length(), 0.01)}); _buzz(0, "cast"); _buzz(1, "cast")
			ice_hand = [WaterPower.ice_new(), WaterPower.ice_new()]
	if not _ice_pair.is_empty():                                   # co-op: my own charging ball's hands are offered WITH its charge
		for i in 2: if bool(trig[i]): ic.offer_palm(i, _palm(i), true, _ice_charge_of(i, now), true)
	# (6C ice W7) my BLIZZARD streams → the server (ice_streams.gd: slows, pushes, pillars). Two streaming hands together = ONE
	# joined stream. Free (Zeke Q14): no pool water.
	var ist = Net.powers.ice_streams if Net.powers else null
	if ist:
		ist.set_my_head(head)
		var ss: Array = WaterPower.bliz_streams([str(ice_hand[0].state), str(ice_hand[1].state)], _palm(0), _palm(1), _palm_dir(0), _palm_dir(1))
		ist.stream(ss)
		if ss.size() != _bliz_n: _wev("blizzard_streams", -1, {"n": ss.size(), "kinds": ss.map(func(x): return x.kind)}); _bliz_n = ss.size()

## seconds of 2-hand charge my own ice ball already has (the server carries it into a shared cast, capped by what it saw)
func _ice_charge_of(_i: int, now: float) -> float:
	if _ice_pair.is_empty(): return 0.0
	return clampf(now - float(_ice_pair.t0), 0.0, float(WaterPower.ICE_CHARGE_S[2]))

## (6C water W3, list: none) WATER JETS: trigger THEN grip (arb.order TRIG_THEN_GRIP) on a hand = that hand JETS water out of
## its palm (fire's palm direction) — per hand, so one hand can jet while the other works the pool [spec]. OBJECTS FIRST: a
## grip next to something grabbable grabs it (as fire). An ICE double-tap-hold is never a jet. Two jets within MERGE_DIST and
## aimed together = ONE combined 2-hand stream (fire's rule). The streams go to the server (water_casts set_my_jets: push +
## the W6 credit); my FLIGHT is mine (_water_jet_flight).
var _w_jet := [false, false]           ## this hand is jetting

func _water_jets(wc) -> void:
	for i in 2:
		var want: bool = bool(arb.trig_on[i]) and bool(arb.grip_on[i]) and str(arb.order[i]) == "TRIG_THEN_GRIP" and not bool(arb.dtap_hold[i])
		if want and not bool(_w_jet[i]) and (grab_intent(i) or not calib_gate.hand_ok(i)): want = false          # objects first (+ calibration, d7a-calibcast)
		if want != bool(_w_jet[i]):
			_w_jet[i] = want; _wev("jet_on" if want else "jet_off", i)
			if want: _buzz(i, "thrust")
	var l = null; var r = null
	if _w_jet[0] and _w_jet[1] and _palm(0).distance_to(_palm(1)) <= FirePower.MERGE_DIST_M and _palm_dir(0).dot(_palm_dir(1)) >= JET_ALIGN_COS:
		l = {"at": (_palm(0) + _palm(1)) * 0.5, "dir": (_palm_dir(0) + _palm_dir(1)).normalized(), "n": 2}
	else:
		if _w_jet[0]: l = {"at": _palm(0), "dir": _palm_dir(0), "n": 1}
		if _w_jet[1]: r = {"at": _palm(1), "dir": _palm_dir(1), "n": 1}
	wc.set_my_jets(l, r)

## WATER-JET FLIGHT: fire's flight model (thrust opposite each jetting palm × ITS throttle, 18 m/s per jet, the left/right stick
## throttle, the speed vignette) — only once AIRBORNE — plus the CEILING above the LOCAL ground (water_power.gd W3: 8 m one
## hand, 12 m two; 5 down-rays, highest hit, smoothed; the upward surplus fades over the last 1.5 m, horizontal untouched).
## A slow (status_fx) scales thrust + top speed; FROZEN = no flight (Q7/Q8).
var water_ground := NAN                ## (tests) the smoothed ground height under me
var water_h := 0.0                     ## (tests) my height above it
var water_jet_n := 0                   ## (tests) jetting hands this tick
var test_ground_raw = null             ## (tests) a fixed raw ground height instead of the rays
func _ground_raw(pb: XRToolsPlayerBody) -> float:
	if test_ground_raw != null: return float(test_ground_raw)
	return JetFlight.ground_raw(pb.get_world_3d().direct_space_state, pb.global_position, pb.get_rid())   # (deskfirewater8f) shared rays

func _water_jet_flight(delta: float, player_body: XRToolsPlayerBody) -> bool:
	var hd := [null, null]
	water_jet_n = 0
	for i in 2: if bool(_w_jet[i]): hd[i] = _palm_dir(i); water_jet_n += 1
	var sm: float = rig.status_mult() if rig.has_method("status_mult") else 1.0
	if water_jet_n == 0 or sm <= 0.0:
		if jet_flying: _wev("flight_off", -1, {"why": "frozen" if sm <= 0.0 else "no jet"})
		jet_flying = false; water_ground = NAN; return false
	var raw := _ground_raw(player_body)
	water_ground = JetFlight.ground_next(water_ground, raw, player_body.on_ground, delta)
	water_h = player_body.global_position.y - water_ground if not is_nan(water_ground) else 0.0
	if player_body.on_ground:
		if jet_flying: _wev("flight_off", -1, {"why": "ground"})
		jet_flying = false; return false
	if not jet_flying: _wev("flight_on", -1, {"hands": water_jet_n, "h": snappedf(water_h, 0.01)})
	jet_flying = true
	var menu: bool = rig.menu_panel != null and rig.menu_panel.visible
	var sy0: float = 0.0 if menu else float((_input_of(0).get("stick", Vector2.ZERO) as Vector2).y)
	var sy1: float = 0.0 if menu else float((_input_of(1).get("stick", Vector2.ZERO) as Vector2).y)
	throttles = FirePower.throttles_step(throttles, [sy0, sy1], delta, Settings.get_value("fire", "linked_power") != false)
	# (7A) one hand holds a hover; the CEILING — (deskfirewater8f, 8F) SHARED with the desktop rig: jet_flight.gd water_step (verbatim)
	var js: Dictionary = JetFlight.water_step(player_body.velocity, hd, throttles, sm, water_jet_n, water_h, player_body.gravity, delta)
	fly_cap = float(js.cap)
	var v: Vector3 = js.v
	player_body.velocity = player_body.move_player(v)
	_comfort(delta, player_body, true)
	return true

# ---------------------------------------------------------------- (6C ice W8, list: none) ICE SKATING
## Plan §W8 + Zeke's 11-14 answers: Q2 B+Y (W7's chord, above) TOGGLES skating — instant, airborne ok; the first section is
## CENTRED under my feet the same tick (falling = a dive along my fall). Q3 the LEFT stick = skating speed (forward gain, centre
## coast, back brake); my water jets run at the FIXED InputArbiter.SKATE_JET_THROTTLE (their thrust along the ice). Q4 REAL
## LOOPS: the trail follows my gaze (skate.gd: critically damped, κ ≤ 1/4 m, ≤ 120°/s) and the VIEW ROTATES with it (pitch +
## inversion: the trail's UNBANKED up — a banked turn tilts the ice under me but never rolls my head; comfort, H11) — XR
## Tools' own wall-walking path: physics_pre_movement points player_body.gravity at the ice (−view_up), so the player body
## slews the origin to it; view_up itself is eased at ≤ Skate.OMEGA_MAX (never a snap), with a comfort vignette that closes
## with the rotation rate. Too slow for a loop ⇒ pinned below the equator you SLIDE BACK down your own trail; past it the ice
## lets go (the contact rule) and you fall — landing on any trail (mine or someone's) re-attaches you, landing on ground starts
## a new trail. All of it is skate.gd's skater (the headless suites run the same one). The trail's world side: ice_skate.gd.
## SETTINGS (the headset A/B, Zeke H11): water/skate_loops + water/skate_view_roll, both default ON; either off = no loops,
## pitch ±60°, the view never rolls. While I am skating my provider is EXCLUSIVE (it moves the body itself, world gravity).
const Skate := preload("res://scripts/skate.gd")
const IceSkateNode := preload("res://scripts/ice_skate.gd")
const SkateRig := preload("res://scripts/skate_rig.gd")    ## (deskfirewater8f, 8F) the skate world checks shared with the desktop rig
var skating := false                   ## the B+Y toggle
var _sk := {}                          ## the skater (skate.gd skater_new): {} = not started yet
var _skate_start := false
var view_up := Vector3.UP              ## the view's (origin's) up — eased toward the ice's, Skate.view_up_step
var skate_view_rate := 0.0             ## (tests/probe) °/s the view rotated this tick
var skate_vig := 1.0                   ## (tests/probe) the rotation vignette's radius this tick
const SKATE_REFUSE_HOLD_S := 0.2
var _skate_hold_t := -1.0
var test_skate_gaze = null             ## tests: a gaze (world) instead of the camera's forward
var test_skate_stick = null            ## tests: the left stick Y
var test_skate_ground = null           ## tests: a fixed ground height (float) instead of the rays — or a Callable(p) -> float
var test_skate_sprint = null           ## tests: true/false instead of the arm swing / stick click
var _skate_ax := false                 ## (7A) the A button last tick (a jump = its rising edge while on the ice)
var _skate_fails: Array = []           ## (7A) times of my recent blocked / refused / ground-guard falls (the STUCK guard)
var _skate_restart_safe := false       ## (7A) the last fall was a block: the next ground start goes where I LOOK, from rest
const SKATE_STUCK_N := 3               ## (7A §5 "skating never traps you") this many falls …
const SKATE_STUCK_S := 2.5             ## … within this ⇒ skating turns itself OFF (normal walking back), and says so
var skate_stats := {"jumps": 0, "ground_guard": 0, "ground_block": 0, "stuck_off": 0, "sprint_t": 0.0, "min_clear": INF}

func skate_view_roll() -> bool: return Settings.get_value("water", "skate_view_roll") != false
func skate_loops() -> bool: return skate_view_roll() and Settings.get_value("water", "skate_loops") != false

func _skate_toggle() -> void:
	skating = not skating
	_skate_fails = []; _skate_restart_safe = false; _skate_stuck_pending = false
	if skating: _skate_start = true; _sk = {}
	else: _sk = {}
	_wev("skate_on" if skating else "skate_off", -1, {"loops": skate_loops()})
	_buzz(0, "cast_ready"); _buzz(1, "cast_ready")

## the view is still easing back upright after skating (exclusive until it is — a tilted gravity must never push the body)
func _view_settling() -> bool:
	return not skating and view_up.angle_to(Vector3.UP) > deg_to_rad(1.0)

func _skate_view_gravity(pb: XRToolsPlayerBody) -> void:
	if not (skating or _view_settling()) or not skate_view_roll(): return
	var g := pb.gravity.length()
	if g > 0.1: pb.gravity = -view_up * g

func _skate_gaze() -> Vector3:
	if test_skate_gaze != null: return (test_skate_gaze as Vector3).normalized()
	return -rig.camera.global_basis.z

## (7A §5 ★ NEVER BELOW GROUND) the ground height under p for skate.gd's ground_fn: a ray down from 1 m above p, 6 m long, on
## WORLD — skipping the skate ice itself, players' capsules and character bodies (the same filter as IceSkate.blocks_skater).
## NAN = no ground under p (over a void: nothing to clamp to).
func _skate_ground(p: Vector3) -> float:
	if test_skate_ground != null:
		if test_skate_ground is Callable: return float((test_skate_ground as Callable).call(p))
		return float(test_skate_ground)
	if rig == null or rig.get_world_3d() == null: return NAN
	var space: PhysicsDirectSpaceState3D = rig.get_world_3d().direct_space_state
	return IceSkateNode.ground_y(space, p, 1.0, 6.0)          # the SAME ray + filter as the server's G-GROUND

func _skate_begin(pb: XRToolsPlayerBody, sn, feet: Vector3, vel: Vector3, why: String) -> void:
	var gaze := _skate_gaze()
	# (7A) after a block: from rest, where I look — never back INTO it. (sk2) skate.gd's skater_catch is the ONE start: the toggle,
	# a ground start and THE CATCH (ice laid under me whenever I come off it) all go through it — the suites run the same one
	var rest := _skate_restart_safe
	_skate_restart_safe = false
	_sk = Skate.skater_catch(feet, vel, gaze, skate_loops(), Callable(self, "_skate_ground"), rest, -pb.global_basis.z)
	_sk.why = ""
	_sk.chain_base = 0
	_skate_hold_t = -1.0                                          # (sk2) a fresh chain is never born held (it would run off its own end)
	sn.new_chain(); sn.lay(_sk.out_new, skate_loops())
	_wev("skate_start", -1, {"why": why, "v": snappedf(float(_sk.v), 0.01), "pitch": snappedf(rad_to_deg(asin(clampf((_sk.t as Vector3).y, -1, 1))), 0.1)})

## (7A §5 "skating never traps you" — Zeke wedged at a pillar, every restart pointed back into it) a fall from a BLOCK /
## refusal / the ground guard is counted; SKATE_STUCK_N of them within SKATE_STUCK_S ⇒ skating OFF (normal walking returns).
func _skate_fail(why: String, fp := Vector3.INF) -> void:
	_skate_restart_safe = true
	_skate_fails.append(_arb_t)
	while not _skate_fails.is_empty() and _arb_t - float(_skate_fails[0]) > SKATE_STUCK_S: _skate_fails.pop_front()
	if _skate_fails.size() >= SKATE_STUCK_N and skating:
		_skate_fails = []
		# (7A sk2) the STUCK guard ends skating only NEAR THE GROUND: high up, "off" = a free fall from wherever I got wedged (a
		# tower's side at 50 m = a death). In the air I stay on — the catch keeps laying a fresh slab under me at REST (restart_safe),
		# and I look away and skate off. Guard: skate_sk2_unit ST1/ST2 + water_power_test SK23.
		if not fp.is_finite() or Skate.stuck_may_end(fp, _skate_ground(fp)):   # (no feet given = the old rule: off)
			skate_stats.stuck_off = int(skate_stats.stuck_off) + 1
			_wev("skate_stuck", -1, {"why": why})
			_skate_stuck_pending = true                             # → skate_off at the top of the NEXT tick (this one still uses _sk)
		else:
			skate_stats.stuck_air = int(skate_stats.get("stuck_air", 0)) + 1
			_wev("skate_stuck_air", -1, {"why": why})                   # (stays ON: the block holds me at rest on my ice)
var _skate_stuck_pending := false
var _skate_block_t := -100.0           ## (7A sk2) the last block fail counted (one per SKATE_BLOCK_FAIL_S of pushing into a wall)
var _skate_blocked_ev_t := -100.0
const SKATE_BLOCK_FAIL_S := 0.5
const SKATE_UNBLOCK_DEG := 20.0

func _wev_blocked(hit: Dictionary) -> void:
	if _arb_t - _skate_blocked_ev_t < 0.25: return                 # (one event per contact, not one per tick)
	_skate_blocked_ev_t = _arb_t
	_wev("skate_blocked", -1, {"by": str((hit.collider as Node).name) if hit.collider is Node else "?"})

## (7A sk2) blocked: stop ON the ice where I was; count it (rate-limited); re-aim from rest if I look somewhere clear
func _skate_blocked_hold(pb: XRToolsPlayerBody, sn, _hit: Dictionary) -> void:
	var s0 := float(_sk.get("s_prev", _sk.s))
	_sk.s = s0; _sk.v = 0.0
	var at := Skate.trail_at(_sk.nodes, s0)
	if not at.is_empty():
		_sk.feet = at.p; _sk.t = at.t; _sk.n = at.n; _sk.u = at.u
	_sk.vel = Vector3.ZERO
	pb.velocity = Vector3.ZERO                                    # (the body stays where it stands: on the ice)
	if _arb_t - _skate_block_t >= SKATE_BLOCK_FAIL_S:
		_skate_block_t = _arb_t
		_skate_fail("blocked", pb.global_position)
	_skate_restart_safe = false                                   # (the hold already stopped me: a later catch keeps its speed)
	_skate_try_reaim(pb, sn)

## (7A sk2) stopped on my ice (a block, or a refused trail end — skate.gd `stalled`): looking somewhere CLEAR (≥ SKATE_UNBLOCK_DEG
## off my travel, nothing that stops a skater within 1 m that way at chest height) re-lays a trail FROM REST toward the gaze
func _skate_try_reaim(pb: XRToolsPlayerBody, sn) -> void:
	var g := _skate_gaze(); var gl := Vector3(g.x, 0.0, g.z)
	var tl := Vector3((_sk.t as Vector3).x, 0.0, (_sk.t as Vector3).z)
	if gl.length() < 1e-3 or tl.length() < 1e-3 or rad_to_deg(gl.angle_to(tl)) < SKATE_UNBLOCK_DEG: return
	var feet := pb.global_position
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.9, feet + Vector3.UP * 0.9 + gl.normalized() * 1.0, IceSkateNode.GUARD_MASK)
	q.exclude = [pb.get_rid()]
	var h2 := pb.get_world_3d().direct_space_state.intersect_ray(q)
	if not h2.is_empty() and IceSkateNode.blocks_skater(h2.collider): return
	_skate_restart_safe = true
	_skate_begin(pb, sn, feet, Vector3.ZERO, "unblock")
var _skate_catch_t := -100.0           ## (7A sk2) the last CATCH (ice laid under me after I came off it): ≤ 1 per Skate.CATCH_GAP_S

## (7A sk2 ★ "you should never be able to fall off — it should automatically create ice under you", Zeke 11-16 00:5x) off the
## ice while skating (any reason but a live jump-hop) ⇒ a fresh trail centred under my feet THIS tick, along my velocity
func _skate_catch(pb: XRToolsPlayerBody, sn) -> void:
	var why := str(_sk.get("why", ""))
	var vel: Vector3 = _sk.get("vel", pb.velocity)
	_skate_catch_t = _arb_t
	skate_stats.catches = int(skate_stats.get("catches", 0)) + 1
	_skate_begin(pb, sn, pb.global_position, vel, "catch")
	_wev("skate_catch", -1, {"after": why, "v": snappedf(float(_sk.v), 0.01)})

## (7A §5) the feet would end INSIDE a surface: the ground found above the target (but within 0.6 m — a real overhead ceiling
## is not "ground") ⇒ the trail went under it
func _skate_below_surface(target: Vector3) -> bool:
	return SkateRig.below_surface(_skate_ground(target), target)   # (deskfirewater8f) shared with the desktop rig

func _water_skate(delta: float, pb: XRToolsPlayerBody) -> bool:
	var sn = Net.powers.skate if Net.powers else null
	if sn == null: return false
	var head: Vector3 = rig.camera.global_position if test_head == null else test_head
	sn.set_my_head(head)
	var feet := pb.global_position
	var g := Vector3.DOWN * Skate.G
	var want_up := Vector3.UP
	if _skate_stuck_pending:
		_skate_stuck_pending = false
		if skating: _skate_toggle()                                 # (7A) the STUCK guard: off — the view eases back, then I walk
	if sn.has_method("take_melted_off") and sn.take_melted_off() != "" and skating:   # (fb8b-cross DK-D8-43) fire melted my ice: OFF, I fall
		_skate_toggle(); _wev("skate_melted", -1, {})
	if skating:
		var sm: float = rig.status_mult() if rig.has_method("status_mult") else 1.0
		var menu: bool = rig.menu_panel != null and rig.menu_panel.visible
		var sy: float = 0.0 if menu else float((_input_of(0).get("stick", Vector2.ZERO) as Vector2).y)
		if test_skate_stick != null: sy = float(test_skate_stick)
		if sm <= 0.0 and sy > 0.0: sy = 0.0                        # FROZEN (Q8): no push — the ice still carries you
		var jet_a := Vector3.ZERO                                  # Q3: the jets at FIXED power while skating
		var hd := [null, null]; var nj := 0
		for i in 2: if bool(_w_jet[i]): hd[i] = _palm_dir(i); nj += 1
		if nj > 0 and sm > 0.0:
			var thr := InputArbiter.SKATE_JET_THROTTLE
			throttles = [thr, thr]
			jet_a = FirePower.jet_thrust_hands(hd, throttles, false) * sm
		if _skate_start or _sk.is_empty():
			_skate_start = false
			_skate_begin(pb, sn, feet, pb.velocity, "toggle")
		if bool(_sk.attached):
			var ri: int = sn.take_refused(sn.my_chain)
			if ri >= 0:                                            # the server refused a section of mine: the trail ends there
				Skate.skater_truncate(_sk, int(_sk.get("chain_base", 0)) + ri); _wev("skate_refused", -1, {"idx": ri})
				# a refused chain is DEAD on the server (every later section = "gap"): a NEW chain from the trail's new end, after a
				# short hold (no laying for SKATE_REFUSE_HOLD_S) — I can still steer away from what refused it (look up off the
				# floor) or run off the end and fall. (11-14 rig run: 196 "gap" refusals from one floor hit.)
				sn.new_chain(); _sk.chain_base = (_sk.nodes as Array).size() - 1
				_skate_hold_t = _arb_t + SKATE_REFUSE_HOLD_S
				_skate_fail("refused", pb.global_position)                                   # (7A) refusals in a row = stuck too
				# (7A sk2) ONLINE a refusal lands an RTT late: at speed its index is already BEHIND my feet (30 m/s × 0.1 s = 3 m). Nothing
				# ahead of me is known bad (a wall right there = the chest ray's block), so the catch keeps my SPEED — from rest it
				# was a dead stop from 30 m/s in mid-air. A refused end AHEAD of me stays the stall (skate.gd STALL_BACK_M).
				if float(_sk.s) - Skate.trail_len(_sk.nodes) > Skate.STALL_BACK_M: _skate_restart_safe = false
			_sk.hold = _arb_t < _skate_hold_t
			# (7A §5) SPRINT = the run gait's inputs (arm swing OR the left-stick click): a higher top speed
			var run_n = rig.get("run")
			var swing: float = float(run_n.swing) if run_n != null and run_n.get("swing") != null else 0.0
			var click: bool = bool(_input_of(0).get("stick_click", false)) and not menu
			_sk.sprint = bool(test_skate_sprint) if test_skate_sprint != null else Skate.sprint_on(swing, click)
			if bool(_sk.sprint): skate_stats.sprint_t = float(skate_stats.sprint_t) + delta
			_sk.s_prev = float(_sk.s)                               # (sk2) where I was: a BLOCK stops me here, on the ice
			var e: String = Skate.skater_step(_sk, _skate_gaze(), sy * maxf(sm, 0.0), jet_a, delta)
			sn.lay(_sk.out_new, skate_loops())
			if e != "": _wev("skate_" + e, -1, {"v": snappedf(float(_sk.v), 0.01), "nacc": snappedf(float(_sk.nacc), 0.01), "ground_block": bool(_sk.get("ground_block", false))})
			if bool(_sk.get("stalled", false)): _skate_try_reaim(pb, sn)   # (sk2) stopped at a refused end: free when I look clear
			if e == "off_end" and bool(_sk.get("ground_block", false)):
				skate_stats.ground_block = int(skate_stats.ground_block) + 1; _skate_fail("ground_block", pb.global_position)
			# (7A §5 "I should be able to jump off of the ice") JUMP = the A press (right A, the jump button) while on the ice
			var ax: bool = bool(_input_of(1).get("ax", false)) and not menu
			if ax and not _skate_ax and bool(_sk.attached) and Skate.skater_jump(_sk):
				skate_stats.jumps = int(skate_stats.jumps) + 1
				_wev("skate_jump", -1, {"v": snappedf((_sk.vel as Vector3).length(), 0.01)}); _buzz(0, "thrust"); _buzz(1, "thrust")
				# (the FALLING branch below moves the body this same tick, under real physics)
			_skate_ax = ax
		if Skate.catch_due(_sk, _arb_t - _skate_catch_t):           # (7A sk2) off the ice ⇒ ice under me NOW (never a drop)
			_skate_catch(pb, sn)
		if bool(_sk.attached):
			# ON THE ICE the body RIDES the trail (kinematic): a capsule swept with move_and_slide snags on its own ice wherever the
			# view (= the capsule's up) lags the trail's up — inside a loop (the 11-14 rig run: 0.23 m off, detached at 353°). The
			# path itself was cleared of walls / props / players by the server (G-WORLD / G-PLAYER); what moved INTO it since is
			# caught here: a chest-height ray along the step (never the ice) — a hit = blocked, off the ice.
			var target: Vector3 = _sk.feet
			# (bugs8d-1121 DK-D8-53 ★) the chest ray runs down the CENTRE LINE only: a building corner that takes the body's SIDE
			# slipped between ray and skin and the body was SET inside it ⇒ fell into the subway. The BODY is swept too (capsule,
			# player radius, ice up): a corner anywhere on it blocks, at any speed — IceSkate.body_sweep (guard: unit/skate_corner_unit)
			# (deskfirewater8f, 8F) the ray + sweep are SHARED with the desktop rig: skate_rig.gd block_hit (verbatim)
			var rr: float = float(pb.get("player_radius")) if pb.get("player_radius") != null else 0.2
			var hit: Dictionary = SkateRig.block_hit(pb.get_world_3d().direct_space_state, feet, target, _sk.n as Vector3, rr, pb.get_rid())
			# (7A) ONE filter for "what stops a skater" — the server's G-WORLD uses the same (IceSkate.blocks_skater): a thing the
			# server let the trail through but this ray called a wall was a TRAP (11-15: wedged at an ice pillar)
			if not hit.is_empty() and IceSkateNode.blocks_skater(hit.collider):
				# (7A sk2 ★ never a drop) a BLOCK stops me dead ON MY ICE — it used to throw me off (vel × 0.3, free fall): in the air
				# that was a fall, and the catch after it + the next block = a slow slide DOWN the wall. Now: v = 0, the feet stay
				# where they were (s_prev), attached. Looking somewhere CLEAR (≥ 20° off my travel, nothing within 1 m that way)
				# re-lays a trail from rest toward the gaze (_skate_try_reaim) — never trapped. Holding into the wall counts one stuck
				# "fail" per SKATE_BLOCK_FAIL_S (near the ground 3 = skating off as before; in the air I just stay put).
				_skate_blocked_hold(pb, sn, hit)
				_wev_blocked(hit)
				if bool(_sk.get("attached", false)) and _sk.get("u") is Vector3:
					want_up = (_sk.u as Vector3) if skate_loops() else Vector3.UP   # (held in a loop: the view keeps the trail's up)
			elif _skate_below_surface(target):
				# (7A §5 ★ NEVER BELOW GROUND, the rig's backstop) the trail would put my feet INSIDE the ground (skate.gd's
				# ground guard should already have stopped it — the guard on the guard): off the ice onto real physics
				_sk.attached = false; _sk.vel = (_sk.vel as Vector3) * 0.5; _sk.air_t = 0.0
				skate_stats.ground_guard = int(skate_stats.ground_guard) + 1
				_wev("skate_ground_guard", -1, {"at": _v(target)})
				pb.velocity = pb.move_player(_sk.vel)
				_skate_fail("ground_guard", pb.global_position)
			else:
				pb.global_position = target
				pb.velocity = _sk.vel
				var gy := _skate_ground(target)
				if not is_nan(gy): skate_stats.min_clear = minf(float(skate_stats.min_clear), target.y - gy)
				want_up = (_sk.u as Vector3) if skate_loops() else Vector3.UP   # the UNBANKED up: loops turn the view, banks don't roll it
		else:
			# FALLING (skating on): world gravity + the fixed jets, momentum kept; land on any trail, or on ground = a new trail
			_sk.air_t = float(_sk.get("air_t", 0.0)) + delta
			if bool(_sk.get("hop", false)) and float(_sk.air_t) > delta * 1.5:   # (7A) a JUMP: the ice keeps laying straight on under me
				# (not on the jump's own tick: the on-ice step above already advanced it once)
				Skate.skater_step(_sk, _skate_gaze(), 0.0, Vector3.ZERO, delta)
				sn.lay(_sk.out_new, skate_loops())
			var v: Vector3 = (_sk.vel as Vector3) + (g + jet_a) * delta
			pb.velocity = pb.move_player(v)
			_sk.vel = pb.velocity; _sk.feet = pb.global_position
			if float(_sk.air_t) >= Skate.LAND_GRACE_S:
				# land on any trail (mine or anyone's) — (deskfirewater8f) SHARED with the desktop rig: skate_rig.gd land_on_trails
				var lk: String = SkateRig.land_on_trails(_sk, sn, pb.global_position, pb.velocity, delta, skate_loops())
				if lk != "": _wev("skate_land", -1, {"on": lk, "v": snappedf(float(_sk.v), 0.01)})
				if not bool(_sk.attached) and pb.is_on_floor():
					var hv := Vector3(pb.velocity.x, 0.0, pb.velocity.z)
					_skate_begin(pb, sn, pb.global_position, hv, "ground")
	else:
		pb.velocity = pb.move_player(pb.velocity + g * delta)       # settling the view after skating: plain falling / standing
		if pb.is_on_floor(): pb.velocity = Vector3(pb.velocity.x, 0.0, pb.velocity.z) * 0.9
	# the VIEW (Q4): eased at ≤ Ω, a vignette that closes with the rotation rate (comfort, H11)
	if skate_view_roll():
		var nu: Vector3 = Skate.view_up_step(view_up, want_up, delta)
		skate_view_rate = rad_to_deg(view_up.angle_to(nu) / maxf(delta, 1e-4)); view_up = nu
	else:
		view_up = Vector3.UP; skate_view_rate = 0.0
	_comfort(delta, pb, true)
	skate_vig = Skate.view_vignette(deg_to_rad(skate_view_rate))
	var vg = rig.vignette
	if vg != null and vg.visible and skate_vig < vg.radius: vg.set_radius(skate_vig); vg.fade_delay = 0.4
	return true

# ---------------------------------------------------------------- FIRE (fire-1112, list: VR-241)
## The fire power on top of the shared charge (power_cast.gd: 1.5 s, fizzle on early release) — fire_power.gd adds the
## READY hand's JET (+ grip) / FIST (+ grip + thumb RESTING on A/B or X/Y: the capacitive touch, never a press) / gather
## (grip off) / end (trigger off); fire_casts.gd is the server-checked world side (balls, flames). Merging MY two hands:
## two READY palm balls within 0.102 m start a 2-hand mega (3 s from that moment); once merged they STAY merged while the
## palms are within the ball's support distance (surface + 4–6 in, so the hands can open up as it grows) — pulling them
## further apart cancels it and each hand still holding gets its palm ball back. A merged ball launches when BOTH
## triggers have let go — the throwing motion is the average of the releases of the last MEGA_GRACE_S (one launch, the
## mega's slow speed). Zeke 11-12: a READY ball (palm or mega) let go WITHOUT a throwing motion STAYS in the palm(s) —
## REST: press the trigger again to hold it (then throw), or hang the hand at your side for 0.5 s to put it out (snuff).
## Nothing half-formed is ever thrown (a release before ready still fizzles).
const FirePower := preload("res://scripts/fire_power.gd")
const FireCoop := preload("res://scripts/fire_coop.gd")
const FireFx := preload("res://scripts/fire_power_fx.gd")   ## (look pass 11-12) the fire looks
const JetFlight := preload("res://scripts/jet_flight.gd")   ## (deskfirewater8f, 8F) jet-flight maths shared with the desktop rig
const FireBend := preload("res://scripts/fire_bend.gd")     ## (fb8a-1118) firebending: draw from fire sources (§1)
const MEGA_GRACE_S := 0.3              ## D-GRACE: the releases within this of the last one are the merged ball's throwing motion
const SUPPORT_MAX_M := 0.152           ## spec: palms ~4–6 in from the ball's SURFACE — merged stays merged out to this + …
const SUPPORT_SLACK_M := 0.05          ## … this (tracking wobble)
const MEGA_LAG_K := 6.0                ## the merged ball follows the hands' midpoint at this rate (1/s): heavy, lags
const JET_ALIGN_COS := 0.8             ## two jets within 0.102 m AND pointing within ~37° of each other combine (2-hand tier)
var fire_hand = FirePower.new()
var throttles := [FirePower.THROTTLE_INIT, FirePower.THROTTLE_INIT]   ## (5A) per hand: left stick Y = left, right stick Y = right
var throttle: float:                   ## (tests + linked mode) setting it sets BOTH hands; reading = the left hand's
	get: return float(throttles[0])
	set(v): throttles = [v, v]
var fire_events: Array = []            ## tests: {ev, hand, …}
var _merged := false
var _mega_at := Vector3.ZERO
var _mega_orb: Node3D = null
var _mega_rel := {}                    ## merged hands that let go (resting): hand -> {t, vel}
var _rest_cid := [0, 0]                ## a hand resting after letting go of a SHARED cast: that cast (await the server's word)
var _rest_t := [0.0, 0.0]
var test_palm_dir = null               ## tests: [Vector3, Vector3] palm-out directions instead of the controllers

var _doused_up := [false, false]       ## (icefix-1114) water put this hand's fire out: spent until its trigger lets go
var _drawing := [false, false]         ## (fb8a-1118 §1) this hand is drawing from a fire source (its charge runs fast)
var test_flame_points = null           ## tests: an Array of fire points instead of Fire.flame_points()
## (fb8a §1) palm i's charge-rate multiplier from the nearest fire source it aims at (1 = none)
func draw_rate(i: int) -> float:
	var pts: Array = test_flame_points if test_flame_points != null else Fire.flame_points()
	if pts.is_empty(): return 1.0
	return FireBend.draw_rate(_palm(i), _palm_dir(i), pts, PowerRegistry.charge_s("fire", 1))
func _fire_reset(p: String) -> void:
	fire_hand.reset(); _merged = false; _mega_rel = {}; _rest_cid = [0, 0]; _doused_up = [false, false]
	var ext = Net.powers.get("ext") if Net.powers else null
	if ext: for i in 2: ext.set_held(i, Vector3.ZERO, 0)             # (W6) no held fire any more
	if _mega_orb and is_instance_valid(_mega_orb): _mega_orb.queue_free()
	_mega_orb = null
	if Net.powers.fire: Net.powers.fire.end_mine()
	if p in ["fire", "water"]: throttles = [FirePower.THROTTLE_INIT, FirePower.THROTTLE_INIT]   # (W3) water jets share fire's throttle

func _fev(ev: String, i: int, extra := {}) -> void:
	var d := {"ev": ev, "hand": i, "t": snappedf(_ptime, 0.001)}; d.merge(extra)
	fire_events.append(d); if fire_events.size() > 200: fire_events.pop_front()
	_log("fire_" + ev, i, extra)

## the way flame leaves my palm: out of the palm, perpendicular to it (OpenXR grip/aim: +X out of the LEFT palm, −X out of
## the right). ⚠ to verify in the headset.
func _palm_dir(i: int) -> Vector3:
	if test_palm_dir != null: return (test_palm_dir[i] as Vector3).normalized()
	var b: Basis = _ctrl(i).global_basis.orthonormalized()
	return b.x if i == 0 else -b.x

## (5A, Zeke 11-13: "spawns just ABOVE the palm, not inside it") the palm ball's centre: off the palm along its normal by its
## radius + SPAWN_ABOVE_M
func ball_at(i: int, r := -1.0) -> Vector3:
	if r < 0.0: r = float(FirePower.BALL_R[1])
	return _palm(i) + _palm_dir(i) * (r + FirePower.SPAWN_ABOVE_M)

var _body_at_prev := Vector3.ZERO

## (5A: "the held ball must stay LOCKED to your hand — no spring lag when flying fast") the palm orbs + my merged ball are
## re-posed EVERY RENDER FRAME from the controllers (the physics tick alone left them a tick behind a 36 m/s hand)
func _lock_fire_looks() -> void:
	if Net.powers.mine() != "fire": return
	for i in 2:
		var o = _orbs[i] if i < _orbs.size() else null
		if o and is_instance_valid(o) and (o as Node3D).visible and caster.progress(i) > 0.0 and fire_hand.mode[i] == "" and not _merged:
			(o as Node3D).global_position = ball_at(i, FirePower.BALL_R[1] * lerpf(0.35, 1.0, caster.progress(i)))
	if _merged and _mega_orb and is_instance_valid(_mega_orb):
		var body_at: Vector3 = rig.global_position
		_mega_orb.global_position = _mega_at + (body_at - _body_at_prev)

func _thumb_rest(st: Dictionary) -> bool:
	return bool(st.get("ax_touch", false)) or bool(st.get("by_touch", false))

var test_hand_vel = null               ## tests: [Vector3, Vector3] world hand velocities (a throw) instead of tracking
var test_head = null                   ## tests: the head position the REST dismiss pose is measured from (a headless body falls)
## my body's velocity (fire5a: a throw inherits it — the flight speed goes into the ball)
func _body_vel() -> Vector3:
	if test_body_vel != null: return test_body_vel
	if test_hand_vel != null: return Vector3.ZERO           # (tests: scripted hand velocities are the whole throw — no body under them)
	if rig and rig.get("body") and rig.body: return rig.body.velocity
	return Vector3.ZERO
var test_body_vel = null               ## tests: my body's velocity instead of the player body's

func _hand_world_vel(i: int) -> Vector3:
	if test_hand_vel != null: return test_hand_vel[i]
	var v: Vector3 = _hand_vel[i]
	if rig and rig.get("body") and rig.body: v += rig.body.velocity
	return v

func _fire_casts(delta: float) -> void:
	var fires = Net.powers.fire
	var menu: bool = rig.menu_panel != null and rig.menu_panel.visible
	if menu:                                                      # the menu opened: held fire just ENDS — never a throw
		if caster.state(0) != "IDLE" or caster.state(1) != "IDLE" or fire_hand.mode != ["", ""]:
			caster.cancel_all(); fire_hand.reset(); _merged = false; _mega_rel = {}; _rest_cid = [0, 0]; fires.end_mine(); _fev("menu_cancel", -1)
			var ext0 = Net.powers.get("ext")
			if ext0: for i in 2: ext0.set_held(i, Vector3.ZERO, 0)       # (W6) no held fire any more
		for o in _orbs: if o and is_instance_valid(o): o.visible = false
		if _mega_orb and is_instance_valid(_mega_orb): _mega_orb.queue_free(); _mega_orb = null
		return
	var mega_r := 0.0
	var dist := _palm(0).distance_to(_palm(1))
	var in_coop := [fires.my_coop(0), fires.my_coop(1)]           # CO-OP: the server put this hand in a shared cast
	if _merged and (in_coop[0] != 0 or in_coop[1] != 0):            # (my own merge hands over to the shared one)
		_merged = false; _mega_rel = {}; _fev("coop_takeover", -1, {"cid": maxi(in_coop[0], in_coop[1])})
	if _merged:
		mega_r = lerpf(float(FirePower.BALL_R[1]), float(FirePower.BALL_R[2]), caster.progress(0)) if int(caster.hands[0].tier) >= 2 else float(FirePower.BALL_R[1])
		var keep := 2.0 * (mega_r + SUPPORT_MAX_M) + SUPPORT_SLACK_M
		if dist > keep or caster.state(0) == "IDLE" or caster.state(1) == "IDLE" or fire_hand.mode[0] != "" or fire_hand.mode[1] != "":
			_merged = false; _mega_rel = {}; _fev("unmerge", -1, {"dist": snappedf(dist, 0.001), "keep": snappedf(keep, 0.001)})
	elif caster.state(0) in ["READY", "FORMING"] and caster.state(1) in ["READY", "FORMING"] and fire_hand.mode[0] == "" and fire_hand.mode[1] == "" and dist <= FirePower.MERGE_DIST_M and in_coop == [0, 0] \
			and not fire_hand.rest[0] and not fire_hand.rest[1]:      # HELD (Zeke 11-12): balls resting in open palms never merge
		# (5A, Zeke 11-13) both triggers held + hands together = it charges STRAIGHT into a mega (still forming is fine — no
		# release-and-rejoin); the 3 s count starts at this merge
		_merged = true; _mega_at = (_palm(0) + _palm(1)) * 0.5; _fev("merge", -1, {"dist": snappedf(dist, 0.001), "from": [caster.state(0), caster.state(1)]})
	# (6C water W6, Zeke Q10) WATER put out my held fire (the server's word): a palm ball / my 2-hand mega / a burning fist
	# goes out — the charge is spent (like a snuff), a fist needs a new READY ball to light again
	var ext = Net.powers.get("ext")
	for i in 2:
		var sn: String = ext.take_snuff(i) if ext else ""
		if sn == "": continue
		_buzz(i, "fizzle"); fires.fizzle_sfx(ball_at(i))
		if sn == "fist":
			fire_hand.reset(i); caster.drop(i); fires.set_flame(i, "", _palm(i), _palm_dir(i)); _fev("doused", i, {"kind": "fist"})
			_doused_up[i] = true
		elif _merged:
			caster.drop(0); caster.drop(1); fire_hand.rest = [false, false]; _merged = false; _mega_rel = {}; _fev("doused", -1, {"kind": "mega"})
			_doused_up = [true, true]
		else:
			caster.drop(i); fire_hand.rest[i] = false; _mega_rel.erase(i); _fev("doused", i, {"kind": "ball"})
			_doused_up[i] = true
	var joined := 2 if _merged else 1
	var accrue: bool = not (_merged and (fire_hand.rest[0] or fire_hand.rest[1]))   # HELD: a mega charges only while BOTH hold
	var now := _ptime
	var head_at: Vector3 = rig.camera.global_position if test_head == null else test_head
	for i in 2:
		var st := _input_of(i)
		var real_trig: float = float(st.get("trigger", 0.0))
		if bool(_doused_up[i]):                                     # (icefix-1114) DOUSED = the charge is SPENT: a trigger
			if real_trig <= PowerCast.RELEASE: _doused_up[i] = false  # still held never re-forms a ball at once (it went
			else: continue                                          # "doused" → "start" → FORMING, W6 R28) — let go first
		# REST (Zeke 11-12): a ball let go without a throw sits in the open palm — regrip (trigger) or snuff (hand at your side)
		if fire_hand.rest[i] and _rest_cid[i] != 0:                # …after letting go of a SHARED cast: the server's word
			var oc: int = fires.coop_outcome(_rest_cid[i], i)
			if oc == 0 and in_coop[i] == 0 and now - float(_rest_t[i]) > 1.5: oc = -1   # (cast gone, the word lost: spent)
			if oc != 0:
				_fev("coop_over", i, {"cid": _rest_cid[i], "kept": oc > 0}); _rest_cid[i] = 0
				if oc < 0: fire_hand.rest[i] = false; caster.drop(i); continue
		if fire_hand.rest[i] and in_coop[i] != 0 and _rest_cid[i] == 0:   # joined a shared cast while resting (the server
			_rest_cid[i] = in_coop[i]; _rest_t[i] = now                  # counts it as let go) — await that cast's word too
		var rs: String = fire_hand.rest_step(i, delta, real_trig, FirePower.is_lowered(_palm(i), head_at))
		if fire_hand.rest[i] and _holding_object(i): fire_hand.rest[i] = false; rs = "snuff"   # grabbed something: it goes out
		if rs == "snuff":
			caster.drop(i); _mega_rel.erase(i); _rest_cid[i] = 0; _buzz(i, "fizzle"); _fev("snuff", i); fires.fizzle_sfx(ball_at(i)); continue
		if rs == "regrip":
			_mega_rel.erase(i); _rest_cid[i] = 0; _buzz(i, "cast_ready"); _fev("regrip", i)
		# the gesture layer first (it sees the REAL trigger); a hand in JET/FIST keeps its charge READY underneath
		var fe: Array = fire_hand.step(i, delta, caster.state(i), real_trig, float(st.get("grip", 0.0)), _thumb_rest(st),
			fire_hand.mode[i] != "" or (not grab_intent(i) and calib_gate.hand_ok(i)), bool(st.get("by", false)) and not held_owns_face(_pk(i).picked_up_object if _holding_object(i) else null))   # (guns8e) a held gun's B/Y is its mag release, never a fist   # OBJECTS FIRST: a grip next to something grabbable grabs it, no jet
		# (5A) a burning fist that's ON keeps the hand's READY charge underneath, whatever trigger + grip do
		var ended := false
		for e in fe:
			_fev(e, i)
			if e in ["jet_on", "fist_on"]: _buzz(i, "thrust")
			if e == "end": caster.drop(i); ended = true
		if ended: continue
		var trig := 0.0
		if fire_hand.mode[i] != "" or fire_hand.rest[i]: trig = 1.0      # (a resting ball stays READY underneath)
		elif caster.state(i) != "IDLE": trig = real_trig
		elif _palm_ok(i) and not _trigger_taken(i) and real_trig >= PowerCast.PRESS and not grab_intent(i):
			trig = real_trig
		var pre: Dictionary = caster.hands[i].duplicate(true)
		# (fb8a-1118 §1) DRAW FROM A FIRE: a lone palm aimed at a torch / burning prop / fire within 3 m charges far faster
		var rate: float = draw_rate(i) if joined == 1 and fire_hand.mode[i] == "" else 1.0
		if rate > 1.0 and caster.state(i) == "FORMING" and not _drawing[i]: _fev("draw", i, {"rate": snappedf(rate, 0.1)})
		_drawing[i] = rate > 1.0
		var ev: Dictionary = caster.tick(i, delta, trig, joined, accrue, rate)
		if ev.is_empty(): continue
		if str(ev.ev) == "fizzle" and _merged and int(ev.tier) >= 2:  # HELD: a hand let go of MY mega while it was still charging
			if not fire_hand.rest[1 - i]:                             # the other still holds: this hand RESTS, the charge PAUSES
				pre.low_t = 0.0; caster.hands[i] = pre; fire_hand.start_rest(i)
				_fev("rest", i, {"tier": int(ev.tier), "paused": true, "p": snappedf(caster.progress(i), 0.01)})
				accrue = false
				continue
			caster.drop(1 - i); fire_hand.rest[1 - i] = false; _merged = false; _mega_rel = {}   # BOTH let go before ready: fizzle
			cast_events.append(ev); _buzz(i, "fizzle"); _fev("fizzle", -1, {"tier": int(ev.tier), "why": "all let go before ready"})
			fires.fizzle_sfx(_mega_at)                                # (firesfx) the half-charged mega goes out
			continue
		cast_events.append(ev)
		_buzz(i, {"start": "cast_start", "ready": "cast_ready", "cast": "cast", "fizzle": "fizzle"}.get(ev.ev, "cast"))
		_fev(str(ev.ev), i, {"tier": int(ev.tier), "held": snappedf(float(ev.held_s), 0.01)})
		if ev.ev == "fizzle": fires.fizzle_sfx(ball_at(i))         # (firesfx) an early release: the half-formed flame goes out (3C)
		if ev.ev != "cast": continue
		if in_coop[i] != 0:                                       # a hand in a SHARED cast: the server decides (launch / rest)
			fires.coop_release(i, _hand_world_vel(i)); _fev("coop_release", i, {"cid": in_coop[i]})
			caster.restore(i, ev); fire_hand.start_rest(i); _rest_cid[i] = in_coop[i]; _rest_t[i] = now   # resting till its word
			continue
		# a READY ball let go
		if _merged:                                                   # MY merged ball: it goes when BOTH hands have let go
			var mt := maxi(int(ev.tier), 2)
			caster.restore(i, ev); fire_hand.start_rest(i)
			_mega_rel[i] = {"t": now, "vel": _hand_world_vel(i)}
			if _mega_rel.size() < 2: _fev("rest", i, {"tier": mt}); continue
			var avg := Vector3.ZERO; var n := 0                       # the throwing motion = the releases of the last grace
			for h in _mega_rel: if now - float(_mega_rel[h].t) <= MEGA_GRACE_S: avg += _mega_rel[h].vel; n += 1
			var mv: Vector3 = FirePower.throw_velocity_moving(avg / float(maxi(n, 1)), _body_vel(), mt) if n > 0 else Vector3.ZERO
			if mv == Vector3.ZERO: _fev("rest", -1, {"tier": mt}); continue   # no throw: the mega STAYS between my palms
			fires.throw_ball(0, _mega_at, mv, mt, _body_vel()); _fev("throw", -1, {"tier": mt, "v": snappedf(mv.length(), 0.01)})
			caster.drop(0); caster.drop(1); fire_hand.rest = [false, false]; _merged = false; _mega_rel = {}
			continue
		var v: Vector3 = FirePower.throw_velocity_moving(_hand_world_vel(i), _body_vel(), 1)   # (fire5a) + my own velocity
		if v == Vector3.ZERO: caster.restore(i, ev); fire_hand.start_rest(i); _fev("rest", i, {"tier": 1})   # it STAYS in the palm
		else: fires.throw_ball(i, ball_at(i), v, 1, _body_vel()); _fev("throw", i, {"tier": 1, "v": snappedf(v.length(), 0.01)})
	# CO-OP offers: each READY palm ball (also my own merging pair, with its charge so far — CARRY) is offered to the
	# server's coordinator (online only); held=false while it rests in my open palm
	for i in 2:
		var ch := 0.0
		if _merged and int(caster.hands[i].tier) >= 2: ch = caster.progress(i) * float(FireCoop.CHARGE_S[2])
		fires.offer_palm(i, _palm(i), caster.merge_ready(i) and fire_hand.mode[i] == "", ch, not fire_hand.rest[i])
	# the merged ball: follows the hands' midpoint with lag (heavy — the controllers themselves are never moved)
	var body_at: Vector3 = rig.global_position if rig else Vector3.ZERO
	if _merged:
		var mid := (_palm(0) + _palm(1)) * 0.5
		_mega_at += body_at - _body_at_prev                      # (5A) it rides WITH me — the lag is only the hands' own motion
		_mega_at = _mega_at.lerp(mid, clampf(MEGA_LAG_K * delta, 0.0, 1.0))
	_body_at_prev = body_at
	# (6C water W6, Q10) my HELD fireballs go to the server (10 Hz) so water can put them out: a palm ball (forming, READY or
	# resting) per hand, my own 2-hand mega on hand 0. A shared (co-op) ball is the server's already; jets/fists aren't balls.
	if ext:
		for i in 2:
			var ht := 0
			var hat := Vector3.ZERO
			if _merged:
				if i == 0: ht = 2; hat = _mega_at
			elif fire_hand.mode[i] == "" and in_coop[i] == 0 and caster.progress(i) > 0.0:
				ht = 1; hat = ball_at(i)
			ext.set_held(i, hat, ht)
	# flames: two JETs close + aimed together = ONE combined jet (2-hand reach) from between them; else one each
	var modes: Array = fire_hand.mode
	var dirs := [_palm_dir(0), _palm_dir(1)]
	var combo: bool = modes[0] == "JET" and modes[1] == "JET" and dist <= FirePower.MERGE_DIST_M and (dirs[0] as Vector3).dot(dirs[1]) >= JET_ALIGN_COS
	if combo:
		fires.set_flame(0, "JET", (_palm(0) + _palm(1)) * 0.5, ((dirs[0] as Vector3) + (dirs[1] as Vector3)).normalized(), 2)
		fires.set_flame(1, "", _palm(1), dirs[1])
	else:
		for i in 2: fires.set_flame(i, modes[i], _palm(i), dirs[i], 1)
	# (firesfx-1113) MY sounds (bots/tests too — mock voices): palm crackle 1B while a ball forms / is held / rests, the
	# mega charge 4 over the REAL charge (pauses with it), the jets' output = my per-hand throttle
	for i in 2:
		var shown: bool = modes[i] == "" and not _merged and in_coop[i] == 0
		fires.palm_sfx(i, ball_at(i), caster.progress(i) if shown else 0.0)
	var mt0: int = int(caster.hands[0].tier)
	# (fb8a_spar2_1119, Zeke 11-19) everyone else SEES my forming ball: which hand charges what tier where (the server keeps
	# the clock); a merged pair = ONE ball at _mega_at on hand 0. Off once thrown / dropped / jetting / in a shared cast.
	for i in 2:
		var on_i: bool = modes[i] == "" and in_coop[i] == 0 and caster.progress(i) > 0.0 and (not _merged or i == 0)
		fires.set_charge(i, _mega_at if _merged else ball_at(i), maxi(mt0, 2) if _merged else 1, on_i)
	fires.charge_sfx("me", _mega_at, ((caster.progress(0) if mt0 >= 2 else 0.0) if _merged else -1.0), maxi(mt0, 2))
	fires.my_throttle = throttles.duplicate()
	# looks: the palm balls (forming orbs) — hidden while that hand jets / fists; ONE lagging ball while merged
	if PowerFx.headless(): return
	# (look pass 11-12) a REAL palm fireball (fire_power_fx: hot core + flipbook flames + embers) that grows as it forms
	for i in 2:
		if _orbs[i] == null or not is_instance_valid(_orbs[i]): _orbs[i] = fires._ball_look(_palm(i), 0.02)
		var show: bool = modes[i] == "" and not _merged and in_coop[i] == 0   # (a shared ball is drawn by FireCasts)
		var prog: float = caster.progress(i) if show else 0.0
		var orb: Node3D = _orbs[i]
		if orb == null: continue
		FireFx.set_ball_on(orb, prog > 0.0); fires.light_me(orb, prog > 0.0)
		if prog > 0.0:
			orb.global_position = ball_at(i, FirePower.BALL_R[1] * lerpf(0.35, 1.0, prog))
			fires.ball_size(orb, FirePower.BALL_R[1] * lerpf(0.35, 1.0, prog))     # steady once READY — no blink
	if _merged:
		if _mega_orb == null or not is_instance_valid(_mega_orb): _mega_orb = fires._ball_look(_mega_at, 1.0); fires.light_me(_mega_orb, true)
		if _mega_orb: _mega_orb.global_position = _mega_at; fires.ball_size(_mega_orb, maxf(mega_r, 0.04))
	elif _mega_orb and is_instance_valid(_mega_orb):
		fires._retire(_mega_orb); _mega_orb = null

## JET FLIGHT (spec "Continuous thrust"): every jetting hand pushes me OPPOSITE its flame — only once I'm AIRBORNE (on the
## ground the jets don't move me; jump first). Left stick up/down = throttle while jet-flying (dead zone + ramp, it stays
## where you leave it); on the ground the left stick walks as always. Normal collisions (move_player), no camera tricks.
## Returns true when it moved me this tick.
var jet_flying := false
var fly_cap := FirePower.FLY_MAX_SPEED                ## (tests) this tick's jet-flight top speed
func _jet_flight(delta: float, player_body: XRToolsPlayerBody) -> bool:
	if Net.powers.mine() != "fire":
		if jet_flying and Net.powers.fire: Net.powers.fire.flight_sfx(Vector3.ZERO, -1.0)
		jet_flying = false; return false
	var dirs := []
	var hd := [null, null]                                     # (5A) per hand: its jet direction or null
	for i in 2: if fire_hand.mode[i] == "JET": dirs.append(_palm_dir(i)); hd[i] = _palm_dir(i)
	if dirs.is_empty() or player_body.on_ground:
		if jet_flying: _fev("jet_flight", -1, {"on": false, "why": "ground" if player_body.on_ground else "no jet"}); Net.powers.fire.flight_sfx(Vector3.ZERO, -1.0)
		jet_flying = false; return false
	if not jet_flying: _fev("jet_flight", -1, {"on": true, "hands": dirs.size(), "throttle": snappedf(throttle, 0.01)})
	jet_flying = true
	var menu: bool = rig.menu_panel != null and rig.menu_panel.visible
	# (5A) PER-HAND throttle: left stick Y → left hand, right stick Y → right hand (right X still turns); Settings ▸ Fire
	# "Linked hand power" (default ON) moves both together
	var sy0: float = 0.0 if menu else float((_input_of(0).get("stick", Vector2.ZERO) as Vector2).y)
	var sy1: float = 0.0 if menu else float((_input_of(1).get("stick", Vector2.ZERO) as Vector2).y)
	throttles = FirePower.throttles_step(throttles, [sy0, sy1], delta, Settings.get_value("fire", "linked_power") != false)
	var sm: float = rig.status_mult() if rig.has_method("status_mult") else 1.0   # (6C water W4, Zeke Q7) a slow slows jet flight too
	# (deskfirewater8f, 8F) the maths is SHARED with the desktop rig: jet_flight.gd fire_step (extracted verbatim — 18 m/s per
	# jetting hand × ITS throttle; over the cap it eases down at one jet's thrust, never a sudden stop)
	var js: Dictionary = JetFlight.fire_step(player_body.velocity, hd, throttles, sm, player_body.gravity, delta)
	var tj: Array = js.tj
	fly_cap = float(js.cap)
	var v: Vector3 = js.v
	player_body.velocity = player_body.move_player(v)
	var tsum := 0.0
	for x in tj: tsum += float(x)
	Net.powers.fire.flight_sfx(player_body.global_position, tsum / float(maxi(tj.size(), 1)))   # (firesfx) thrust 7 under me
	_comfort(delta, player_body, true)
	return true

## grab intent: holding, or anything grabbable in reach (rule 1 — "if I'm trying to GRAB something I don't sling webs")
func grab_intent(i: int) -> bool:
	return _holding_object(i) or _grab_target(i) != null or _rig_target_near(i) or _ranged_target(i)

## drop every web now (a gate teleport, a power change) — no fling, no loose strand
func drop_all() -> void:
	if web:
		for h in web.webs.size():
			web.shots[h] = null
			if web.is_on(h): web._detach(h)
	_loose_of.clear()
	for i in 2:
		if state[i] in ["HOLDING_STRAND", "SPENT"]: state[i] = "FREE"; _src[i] = ""

# ---------------------------------------------------------------- input (every step, before any movement)
func physics_pre_movement(delta: float, player_body: XRToolsPlayerBody) -> void:
	if web == null or rig == null: return
	web.exclude = [player_body.get_rid()]
	_probe_cmds(player_body)
	var powered := _powered()
	_arb_feed(delta)                                              # (6C W0) the power-level input arbiter sees every tick, every power
	_casts(delta)                                                 # (powersfw-1110) element / utility PREVIEW powers — no-op for web + flight
	_skate_view_gravity(player_body)                             # (6C ice W8) the view rotates with the trail: XR Tools slews the origin to -gravity
	var chest := player_body.global_position + player_body.up_player * CHEST_H
	web.set_body_point(chest)
	_ptime += delta
	for i in 2: _hand_vel[i] = rig.global_basis * _track_hand(i)      # hand velocity relative to my HEAD (spec §2)
	for i in 2: _update_holds(i)
	if not powered:
		for h in web.webs.size():                                    # the power went: MY strands go hanging (a grabbed one stays held)
			web.shots[h] = null
			if web.is_on(h) and not (h < 2 and _src[h] == "grip" and state[h] == "HOLDING_STRAND"):
				player_body.velocity = web.release(h, player_body.velocity, _ctrl(min(h, 1)).global_position)
				if h < 2 and state[h] in ["HOLDING_STRAND", "SPENT"]: state[h] = "FREE"; _src[h] = ""   # (only a strand state — a stuck hand stays STUCK)
	else:
		for i in 2: if _cling_kind[i] == "stuck": _unstick(i, "power")   # power on: sticky web lets go of me (spec §7)
	web.pull_mode = str(Settings.get_value("comfort", "web_mode")) == "pull"
	var space := player_body.get_world_3d().direct_space_state
	for i in 2:
		var st := _input_of(i)
		var trig: float = float(st.get("trigger", 0.0))
		var full: bool = trig >= float(T.trig_fire)             # (NOT the runtime's trigger_click: SteamVR/Monado click Touch at ~0.75)
		if trig < float(T.trig_rearm): _armed[i] = true
		var taken := _trigger_taken(i)
		if trig >= float(T.trig_grab) and _tsq_up[i]: _tsq_t[i] = _ptime; _tsq_us[i] = Time.get_ticks_usec(); _tsq_up[i] = false
		elif trig < float(T.trig_grab) - 0.1: _tsq_up[i] = true
		# a trigger GRAB is a fresh squeeze onto something, at reaching speed — never a fist that was already closed when
		# it arrived (a punch hits the crate, it doesn't stick to it). Grip grabs are XR Tools' own press-edge already.
		var squeeze_ok: bool = float(Time.get_ticks_usec() - int(_tsq_us[i])) * 1e-6 <= float(T.tgrab_window_s) and (_hand_vel[i] as Vector3).length() <= float(T.tgrab_max_mps)
		# ---------------- TRIGGER
		match state[i]:
			"FREE", "CLIMBING", "GRIPPING_WEB":
				if trig >= float(T.trig_grab) and _armed[i] and not taken:
					var g = _grab_target(i) if state[i] == "FREE" else null
					if g != null and not squeeze_ok:               # a closed fist arriving: a strike, no grab — and no web
						if _tlog_t[i] < float(_tsq_t[i]): _tlog_t[i] = _ptime; _log("strike_no_grab", i, {"what": str(g.get("prop_id")) if g.get("prop_id") != null else str(g.name), "v": snappedf((_hand_vel[i] as Vector3).length(), 0.01)})
					elif g != null:                                # ★ objects first: the trigger grabs it
						_armed[i] = false
						var pk = _pk(i)
						if pk:
							if not pk._object_in_grab_area.has(g): pk._object_in_grab_area.append(g)
							pk._pick_up_object(g)
						state[i] = "HOLDING_OBJECT"; _src[i] = "trigger"
						_log("tgrab", i, {"what": str(g.get("prop_id")) if g.get("prop_id") != null else str(g.name)}); _buzz(i, "grab")
					elif state[i] == "FREE" and _rig_target_near(i):
						_armed[i] = false; _log("grab_near", i)
					elif state[i] == "FREE" and full and powered:
						_armed[i] = false
						state[i] = "HOLDING_STRAND"; _src[i] = "trigger"
						var mz := _muzzle(i)       # (grabfix-1108) the wrist web-shooter of the hand I see (rig_xr.web_muzzle)
						var hit := web.fire(i, space, mz[0], mz[1], chest, player_body.velocity, chest)   # (10-29: the SAME muzzle as the web balls; 10-30: chest = safe_from — a hand in/under the floor still hits it)
						_buzz(i, "fire")
						if hit.is_empty(): _log("miss", i)
			"HOLDING_OBJECT":
				if _src[i] == "trigger" and trig < float(T.trig_off):
					var pk = _pk(i)
					if pk and is_instance_valid(pk.picked_up_object) and not _grip_on[i]: pk.drop_object()
					_log("tgrab_release", i)
				if not _holding_object(i): state[i] = "FREE"; _src[i] = ""; _armed[i] = trig < float(T.trig_rearm)
				elif trig >= float(T.trig_grab) and _armed[i] and _src[i] == "grip":
					_armed[i] = false; _log("held_trigger", i, {"what": str(_pk(i).picked_up_object.get("prop_id"))})   # ITS trigger (the pistol fires)
			"HOLDING_STRAND":
				if _src[i] == "trigger":
					web.hold(i, trig >= float(T.trig_off))
					if trig < float(T.trig_off):
						if web.is_on(i): player_body.velocity = web.release(i, player_body.velocity, _ctrl(i).global_position)
						state[i] = "FREE"; _src[i] = ""
				if state[i] == "HOLDING_STRAND" and not web.is_on(i) and not web.is_flying(i):
					state[i] = "FREE" if _src[i] == "grip" else "SPENT"
				elif state[i] == "HOLDING_STRAND" and web.is_on(i):
					_try_catch(i)
					if web.is_on(i):
						var sy: float = (st.get("stick", Vector2.ZERO) as Vector2).y
						web.set_reel_mps(i, T.reel_rate(sy, web.reel_max()))      # ★ analog reel (spec §4; max ∝ body + Strength, VR-243)
			"SPENT":
				if trig < float(T.trig_off): state[i] = "FREE"
		# ---------------- THUMBSTICK CLICK (tie off / dissolve / untie)
		var click: bool = bool(st.get("stick_click", false))
		if click and not _click_was[i]: _on_click(i, chest)
		_click_was[i] = click
		# ---------------- left Y double tap (material); the right B comes from rig_xr (by_press) — it owns "sit"
		var by: bool = bool(st.get("by", false)) and not held_owns_face(_pk(i).picked_up_object if _holding_object(i) else null)   # (guns8e) Y on a held gun = the gun's
		if i == 0 and by and not _by_was[i]: by_press(0)
		if i == 1 and test_input != null and by and not _by_was[i]: by_press(1)
		_by_was[i] = by
		# ---------------- GRIP
		# (grabrule-1114, DK-48) the web's grip is the game's ONE grab rule (BONELAB: full squeeze grabs, ~half lets go) —
		# rig_xr.grab_held in the game, the same band on the raw dict under test inputs (was its own 0.8 / 0.5)
		var gon := _grab_on(i, st)
		if not _grip_on[i] and gon:
			_grip_on[i] = true
			_on_grip(i, player_body, chest)
		elif _grip_on[i] and not gon:
			_grip_on[i] = false
			_on_grip_up(i, player_body)
		if _dbl[i] != null and _grip_on[i]: _size_cycle(i)
		# an UNPOWERED hand touching sticky web sticks (spec §7)
		if not powered and _cling[i] == null and state[i] in ["FREE", "SPENT"] and _ptime > float(_peeled_t[i]) + 0.6:
			var at: Vector3 = Net.powers.glue.sticky_near(_palm(i), 0.04)
			if at.is_finite(): _stick(i, at)
	var hands := [_ctrl(0).global_position, _ctrl(1).global_position, chest]
	web.step_shots(delta, hands, chest)
	_web_probe(player_body)

## B (right) / Y (left): a double tap toggles that hand's ball material; a single right B keeps meaning "sit" (after the
## window). Returns true when the press is taken (rig_xr then doesn't sit at once).
## B / Y taps are COUNTED and resolved once the taps stop (double_tap_s after the last one): exactly 1 = SHOOT a web ball
## from that hand (Zeke 10-26, his option 2: a short wait so a double/triple never throws a stray ball; double-GRIP still
## shoots too — he'll compare), exactly 2 = sticky ↔ elastic.
## (Zeke 10-26: triple-tap right B = mic on/off EVEN with the web power — rig_xr counts the same taps; waiting for the
##  taps to end is what keeps a triple tap from also flipping the balls.)
var _by_n := [0, 0]
## (5A) the upper face button goes to the fire FIST now (READY ball + grip, or a fist that's on) — the rig skips its B taps
func fire_takes_by(i: int) -> bool:
	return Net.powers.mine() == "fire" and fire_hand.btn_is_fist(i, caster.state(i))

## (6C W0, plan C3) THE one question the rig asks before counting a right-B mic tap: does the equipped POWER take this
## upper-button press? fire: its fist rule (unchanged, 5A); a power whose def has "face_chord": true (water) — the arbiter
## holds every single B/Y back for the B+Y chord, so a consumed press never counts toward the mic triple-tap; web /
## flight / none: false (G8b — an empty hand's B still taps the mic, web B taps count for both, Zeke 10-26).
func power_takes_by(i: int) -> bool:
	if Net.powers.mine() == "fire": return fire_takes_by(i)
	return arb.takes_face(i)

# ---------------------------------------------------------------- (6C W0) the power-level input arbiter
## ONE InputArbiter for the equipped power (fire keeps its own inside fire_power.gd, fed by its step — zero change): fed every
## physics tick with both hands' real input, so the wrist-menu gate (C5) and the mic guard (C3) can read it for any power.
## hold_back + chords only for a power whose data/powers def says "face_chord": true (water, W1+) — never for fire/web.
const WRIST_TRIG_GRACE_S := 0.3        ## (C5) the wrist menu's dwell stays off this long after the left trigger lets go
var arb = InputArbiter.new()
var _arb_t := 0.0
var _arb_power := "-"
var _hand_axes := InputArbiter.load_axes()
var test_arb_block = null              ## tests: force chord_block (the updater asking) instead of /root/Updater

func _arb_feed(delta: float) -> void:
	if not is_in_group("power_vr"): add_to_group("power_vr")       # the F9 debug panel's "input:" line finds me here
	var p: String = Net.powers.mine()
	if p != _arb_power:                                           # a power switch resets it (as power_cast.set_power)
		_arb_power = p; arb.reset()
		arb.hold_back = bool(PowerRegistry.def(p).get("face_chord", false)) if p != "" else false
		arb.chords = arb.hold_back
	var upd := get_node_or_null("/root/Updater")
	arb.chord_block = bool(test_arb_block) if test_arb_block != null else (upd != null and upd.has_method("is_asking") and upd.is_asking())   # (C4)
	_arb_t += delta
	for i in 2:
		var st := _input_of(i)
		var face := bool(st.get("by", false)) and not held_owns_face(_pk(i).picked_up_object if _holding_object(i) else null)   # (int6c) a gun's selector is not a power press
		arb.update(i, _arb_t, float(st.get("trigger", 0.0)), float(st.get("grip", 0.0)), face, _palm_out(i))

## (int6c-1114, 6B × 6C) a held thing that OWNS this hand's upper face button: a gun with a fire SELECTOR (firearm.gd reads
## B/Y of the holding hand straight off the controller: one click per press, rifle6b). Its press must not reach the power
## arbiter — a rifle's selector click on one hand + the other hand's B/Y within CHORD_S = the water B+Y chord = skating
## toggled (and every ice charge cancelled) by a gun click. Same test rig_xr uses to keep selector clicks off the mic tap.
static func held_owns_face(held) -> bool:
	if held == null or not is_instance_valid(held): return false
	if held.has_method("owns_face_button"): return held.owns_face_button()   # (guns8e-1121) B/Y = the gun's MAG RELEASE / cylinder, never a power
	var m = held.get("mech")
	return m != null and m.has_method("modes") and (m.modes() as Array).size() > 1

## the palm-out direction (world) through earth E0's hand_axes.json (⚠ headset_checked=false, H1) — null without a pose
func _palm_out(i: int):
	if test_palm_dir != null: return (test_palm_dir[i] as Vector3).normalized()
	if rig == null: return null
	var p: Node3D = rig.palm_l if i == 0 else rig.palm_r
	if p == null: p = _ctrl(i)
	if p == null: return null
	return InputArbiter.palm_out(p.global_basis, "left" if i == 0 else "right", _hand_axes)

## (6C W0, plan C5) the wrist menu must not pop up over a power the LEFT hand is casting: palm up/toward the face while
## charging (fire's palm ball, water's palm-up increments). True while a casting power's left trigger is held (or let go
## < WRIST_TRIG_GRACE_S ago), the left hand is FORMING/READY under a held trigger, or fire's left hand is in JET/FIST.
## A ball RESTING in the open palm (trigger let go) does not block it.
func wrist_menu_blocked() -> bool:
	var p: String = Net.powers.mine()
	if p == "" or not PowerRegistry.casts(p): return false
	if bool(arb.trig_on[0]) or _arb_t - float(arb.t_trig_up[0]) <= WRIST_TRIG_GRACE_S: return true
	if p == "fire" and str(fire_hand.mode[0]) != "": return true
	return caster.state(0) != "IDLE" and not (p == "fire" and bool(fire_hand.rest[0]))

## the debug panel line (spec: "display mode feedback so accidental switches are visible")
func arb_describe() -> String:
	var f := " · fire %s/%s" % [fire_hand.mode[0], fire_hand.mode[1]] if Net.powers.mine() == "fire" else ""
	if Net.powers.mine() == "water" and Net.powers.water: f = " · pool %.1f/%d u" % [float(Net.powers.water.my_pool()), int(WaterPower.POOL_MAX_U)]   # (6C water W1)
	return "L[%s] R[%s]%s" % [arb.describe(0), arb.describe(1), f]

func by_press(i: int) -> bool:
	if not _powered(): return false
	var now := Time.get_ticks_msec() / 1000.0
	if _by_n[i] > 0 and now - float(_by_t[i]) > float(T.double_tap_s): _by_n[i] = 0
	_by_n[i] += 1; _by_t[i] = now
	return true

## (bp-rig-1116) B taps → the web verb: 1 tap = a web BALL (empty hand only), 2 taps = the ball MATERIAL — but NOT while this hand holds
## a GUN: B on a held gun is the GUN's (the fire selector tap / the eject hold — rig_xr._on_button keeps it off the mic), and a
## semi→auto→semi double-click also flipped the web ball material (+ its buzz). → "ball" | "material" | ""
static func by_tap_verb(n: int, holding: bool, holding_gun: bool) -> String:
	if n == 1 and not holding: return "ball"
	if n == 2 and not holding_gun: return "material"
	return ""
func _holding_gun(i: int) -> bool:
	var pk = _pk(i)
	return pk != null and is_instance_valid(pk.picked_up_object) and pk.picked_up_object.get("mech") != null

func _by_resolve(player_body: XRToolsPlayerBody) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for i in 2:
		if _by_n[i] == 0 or now - float(_by_t[i]) <= float(T.double_tap_s): continue
		var n: int = _by_n[i]; _by_n[i] = 0
		if not _powered(): continue
		var verb := by_tap_verb(n, _holding_object(i), _holding_gun(i))
		if verb == "ball":
			_fire_ball(i, player_body)
		if verb == "material":
			ball_mat[i] = "elastic" if ball_mat[i] == "sticky" else "sticky"
			_log("material", i, {"mat": ball_mat[i]}); _buzz(i, ball_mat[i])
			if ball_mat[i] == "sticky": _later_buzz(i, "sticky", 0.09)

func _later_buzz(i: int, kind: String, after: float) -> void:
	await get_tree().create_timer(after).timeout
	_buzz(i, kind)

## a light prop reeled all the way in on my web (trigger still down): catch it
func _try_catch(i: int) -> void:
	var b = web.anchor_body(i)
	if b is RigidBody3D and is_instance_valid(b) and not b.freeze and b.global_position.distance_to(_palm(i)) < float(T.catch_r_m) and _pk(i):
		web._detach(i)
		var pk = _pk(i)
		if not pk._object_in_grab_area.has(b): pk._object_in_grab_area.append(b)
		pk._pick_up_object(b)
		state[i] = "HOLDING_OBJECT"; _src[i] = "trigger"; _log("catch", i, {"what": str(b.get("prop_id"))}); _buzz(i, "catch")

func _on_grip(i: int, player_body: XRToolsPlayerBody, chest: Vector3) -> void:
	if rig.menu_panel and rig.menu_panel.visible: return
	if state[i] == "STUCK": return
	if grab_intent(i):                                            # ★ objects first (XR Tools / the rig grab it)
		_log("grip_grab", i)
		if not _holding_object(i): _await_object(i)
		elif state[i] == "FREE": state[i] = "HOLDING_OBJECT"; _src[i] = "grip"
		return
	if state[i] == "HOLDING_STRAND": return                      # (a trigger strand: the grip is free — nothing to do)
	var near: Dictionary = Net.powers.strands.nearest(_palm(i), float(T.strand_grab_r_m))
	if not near.is_empty():                                       # a strand: anyone may grab it (spec §7)
		if near.kind == "loose":
			var got: Dictionary = Net.powers.strands.grab_loose(near.id, _palm(i))
			if not got.is_empty():
				_loose_of[i] = near.id
				web.attach_existing(i, got.anchor, got.body, got.local, chest, 0, float(got.damage))
				state[i] = "HOLDING_STRAND"; _src[i] = "grip"
				_log("strand_grab", i, {"id": near.id}); _buzz(i, "strand")
				return
		elif _hold_point(i, near.point, "built"):
			_cling_strand[i] = near.id; _cling_t[i] = float(near.get("t", 0.5))
			state[i] = "GRIPPING_WEB"; _log("built_grab", i, {"id": near.id}); _buzz(i, "strand")
			return
	if not _powered(): return
	if _try_cling(i): return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_grip_t[i]) < float(T.double_tap_s):           # the SECOND press: fire on a quick release, or hold = sizes
		_grip_t[i] = -10.0
		_dbl[i] = {"t0": now, "cycled": false, "next": now + float(T.size_cycle_s)}
		_log("grip_double", i)
	else:
		_grip_t[i] = now; _log("grip_tap", i)

## XR Tools grabs on ITS grip handling (the same frame or the next): mark the hand as holding when it does
func _await_object(i: int) -> void:
	for k in 4:
		await get_tree().physics_frame
		if _holding_object(i):
			if state[i] == "FREE": state[i] = "HOLDING_OBJECT"; _src[i] = "grip"
			return

func _on_grip_up(i: int, player_body: XRToolsPlayerBody) -> void:
	if _dbl[i] != null:                                           # the second press of a double tap let go
		var d: Dictionary = _dbl[i]; _dbl[i] = null
		if not d.cycled: _fire_ball(i, player_body)               # quick double click = shoot the selected size
		else: _log("size_selected", i, {"size": SIZE_NAMES[ball_size[i]]})   # held = it only SELECTS (Zeke 10-25)
	if state[i] == "HOLDING_STRAND" and _src[i] == "grip":        # let go of a grabbed hanging strand: it hangs again, fresh 10 s
		player_body.velocity = web.release(i, player_body.velocity, _ctrl(i).global_position)
		state[i] = "FREE"; _src[i] = ""
	elif _cling[i] != null and _cling_kind[i] in ["wall", "built"]:
		_drop_hold(i)
	elif state[i] == "HOLDING_OBJECT" and _src[i] == "grip":
		_release_object_later(i)

func _release_object_later(i: int) -> void:
	await get_tree().physics_frame
	if not _holding_object(i) and state[i] == "HOLDING_OBJECT": state[i] = "FREE"; _src[i] = ""

func _size_cycle(i: int) -> void:
	var d: Dictionary = _dbl[i]
	var now := Time.get_ticks_msec() / 1000.0
	if now >= float(d.next):
		d.cycled = true; d.next = float(d.next) + float(T.size_cycle_s)
		ball_size[i] = (ball_size[i] + 1) % 3
		_log("size", i, {"size": SIZE_NAMES[ball_size[i]], "pulses": ball_size[i] + 1})
		_pulses(i, ball_size[i] + 1)

## (Zeke 10-29) strands AND web balls leave from ONE muzzle point, along the same wrist-forward line
const MUZZLE_M := 0.08
## (grabfix-1108, Zeke 11-08) strands + balls leave from the UNDERSIDE OF THE WRIST of the hand I see, along its middle-finger
## line (rig_xr.web_muzzle). Before: the controller's AIM pose + 8 cm — ~30° off the visible hand. Fallback (no rig fn): the old.
func _muzzle(i: int) -> Array:
	if rig and rig.has_method("web_muzzle"):
		var m: Array = rig.web_muzzle(i)
		if m.size() == 2 and (m[0] as Vector3).is_finite() and (m[1] as Vector3).is_finite() and (m[1] as Vector3).length() > 0.5: return m
	var c := _ctrl(i)
	return [c.global_position + (-c.global_basis.z) * MUZZLE_M, -c.global_basis.z]

func _fire_ball(i: int, player_body: XRToolsPlayerBody) -> void:
	var mz := _muzzle(i)
	var dir: Vector3 = mz[1]                                     # along the hand, no aim assist (spec §5)
	var v: Vector3 = Net.powers.glue.fire_ball(mz[0], dir, player_body.velocity, player_body, ball_size[i], ball_mat[i])
	_log("ball", i, {"from": _v(mz[0]), "v": _v(v), "size": SIZE_NAMES[ball_size[i]], "mat": ball_mat[i]}); _buzz(i, "ball")

## THUMBSTICK CLICK: tie the held strand off to what the hand touches (surface / prop / my torso); gripping a tied strand:
## dissolve it; an empty hand at my chest: untie my torso strand (it hangs loose)
func _on_click(i: int, chest: Vector3) -> void:
	var palm := _palm(i)
	if state[i] == "GRIPPING_WEB" and _cling_strand[i] != "":
		var id: String = _cling_strand[i]
		_drop_hold(i)
		Net.powers.strands.dissolve(id); _log("dissolve", i, {"id": id}); _buzz(i, "dissolve")
		return
	if state[i] == "HOLDING_STRAND" and web.is_on(i):
		var w = web.webs[i]
		if palm.distance_to(chest) < float(T.tie_r_m) + 0.1:           # my own torso: hands-free
			if web.is_on(web.TORSO): return
			web.webs[web.TORSO] = w; web.webs[i] = null
			_loose_of.erase(i)
			state[i] = "FREE"; _src[i] = ""
			Net.powers.web_event(i, false, Vector3.ZERO); Net.powers.web_event(web.TORSO, true, w["anchor"], w["body"])
			_log("tie", i, {"to": "torso"}); _buzz(i, "tie")
			return
		var tgt := _tie_target(palm)
		if tgt.is_empty(): _log("tie_none", i); return
		var a = w["body"] if w["body"] != null and is_instance_valid(w["body"]) else null
		if Net.powers.strands.tie(a, w["anchor"], tgt.body, tgt.point, float(w.get("damage", 0.0))):
			web.webs[i] = null; _loose_of.erase(i)
			Net.powers.web_event(i, false, Vector3.ZERO)
			state[i] = "FREE"; _src[i] = ""
			_log("tie", i, {"to": str(tgt.body.name) if tgt.body else "world", "point": _v(tgt.point)}); _buzz(i, "tie")
		return
	if state[i] == "FREE" and web.is_on(web.TORSO) and palm.distance_to(chest) < float(T.tie_r_m) + 0.1:
		web.release(web.TORSO, Vector3.ZERO, chest); _log("untie", i); _buzz(i, "tie")

## what a hand at `palm` could tie a strand to: the nearest loose prop, else a solid surface (never a person)
func _tie_target(palm: Vector3) -> Dictionary:
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = float(T.tie_r_m)
	q.shape = sp; q.transform = Transform3D(Basis(), palm); q.collision_mask = Layers.PROPS
	var space: PhysicsDirectSpaceState3D = rig.get_world_3d().direct_space_state
	var info: Dictionary = space.get_rest_info(q)
	if not info.is_empty():
		var c = instance_from_id(int(info.collider_id))
		if c is RigidBody3D and "prop_id" in c: return {"body": c, "point": info.point}
	q.collision_mask = Layers.WORLD
	info = space.get_rest_info(q)
	if not info.is_empty():
		var c = instance_from_id(int(info.collider_id))
		if (c is StaticBody3D or c is CSGShape3D) and not WebSling.is_person(c): return {"body": c if c is StaticBody3D else null, "point": info.point}
	return {}

## WALL CLING: a temporary XR Tools climbing hold where the palm meets the surface ⇒ movement_climb does the rest
func _try_cling(i: int) -> bool:
	var palm := _palm(i)
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = float(T.cling_r_m)
	q.shape = sp; q.transform = Transform3D(Basis(), palm); q.collision_mask = Layers.WORLD
	var info: Dictionary = rig.get_world_3d().direct_space_state.get_rest_info(q)
	if info.is_empty(): return false
	var col = instance_from_id(int(info.collider_id))
	if col == null or not (col is StaticBody3D or col is CSGShape3D) or WebSling.is_person(col): return false
	# (10-30, Zeke 10-29 "peeling it [a web] off the ground is ALL STICKY"): a grip on the FLOOR I'm standing on clung to it
	# like a wall — a climbing hold at my feet, so the hand reaching down to peel a web dragged me by the floor. A floor
	# isn't a wall: no cling on an upward-facing surface within knee height of my feet while I stand (ledges still cling)
	var nrm: Vector3 = info.get("normal", Vector3.ZERO)
	if rig.body.on_ground and nrm.y > 0.7 and (info.point as Vector3).y - rig.body.global_position.y < 0.35:
		return false
	# (10-31, Zeke 10-29 "reaching to grab the small beaker on my table grabbed the TABLE and MANTLED me"): nor is a TABLE.
	# Standing, a grip over an upward-facing top below my shoulders is a hand reaching for something ON it — it clung, the
	# cling counted as climbing, and the mantle lifted me onto the table (harness xr/tablecling: 0.805 m on the old code).
	# Ledges above my shoulders still cling (start a climb), and in the air every surface still does.
	if rig.body.on_ground and nrm.y > 0.7 and (info.point as Vector3).y < rig.camera.global_position.y - 0.35:
		return false
	if not _hold_point(i, info.point, "wall", col): return false
	state[i] = "CLIMBING"
	_log("cling", i, {"at": _v(info.point), "on": str(col.name)}); _buzz(i, "cling")
	return true

## a temporary XR Tools climbing hold at `at` held by hand i (the hold sits where the CONTROLLER is — movement_climb
## measures from it; the collision hand may lag: a 1.5 m jump, measured)
func _hold_point(i: int, at: Vector3, kind: String, parent: Node = null) -> bool:
	var pk = _pk(i)
	if pk == null: return false
	var cl := Node3D.new(); cl.set_script(load("res://addons/godot-xr-tools/objects/climbable.gd")); cl.name = "WebHold%d" % i
	cl.set_meta("climb_kinematic", true)      # (climb6a-1114) a web cling is the POWER's grip: XR Tools' kinematic hold, not muscle
	if kind == "stuck": cl.press_to_hold = false
	if parent: parent.add_child(cl)
	else: add_child(cl); cl.top_level = true
	cl.global_position = at
	_cling[i] = cl; _cling_kind[i] = kind                      # (before the pickup: _holding_object must not count it)
	pk._pick_up_object(cl)
	if pk.picked_up_object != cl: cl.queue_free(); _cling[i] = null; _cling_kind[i] = ""; return false
	var gh = cl.get_grab_handle(pk)
	if gh: gh.global_position = _ctrl(i).global_position
	return true

func _drop_hold(i: int) -> void:
	var cl = _cling[i]
	_cling[i] = null
	if cl != null and _pk(i) and _pk(i).picked_up_object == cl: _pk(i).drop_object()
	if cl != null and is_instance_valid(cl): cl.queue_free()
	_cling_kind[i] = ""; _cling_strand[i] = ""
	if state[i] in ["CLIMBING", "GRIPPING_WEB", "STUCK"]: state[i] = "FREE"

## per step: holds follow what they're on (a tied strand that sags/moves), a stuck hand peels when pulled away hard enough,
## holds XR Tools dropped are cleaned up
func _update_holds(i: int) -> void:
	if _cling[i] == null: return
	var pk = _pk(i)
	if pk == null or pk.picked_up_object != _cling[i]:
		if _cling_kind[i] == "stuck" and pk and is_instance_valid(_cling[i]):   # the grip let go: glue doesn't care — stuck until PEELED
			pk._pick_up_object(_cling[i])
			var gh0 = _cling[i].get_grab_handle(pk)
			if gh0: gh0.global_position = _cling[i].global_position
			return
		_log("unclinged", i); _drop_hold(i); return
	if _cling_kind[i] == "built":
		var B = Net.powers.strands.built.get(_cling_strand[i])
		if B == null: _log("strand_gone", i); _drop_hold(i); return
		var ends: Array = Net.powers.strands._ends(B)
		if not ends.is_empty(): (_cling[i] as Node3D).global_position = (ends[0] as Vector3).lerp(ends[1], _cling_t[i])
	if _cling_kind[i] == "stuck":
		var gh = _cling[i].get_grab_handle(pk)
		var off: float = _ctrl(i).global_position.distance_to(gh.global_position) if gh else 0.0
		# (yank it off fast enough) — a PULL: only the speed taking the hand back OUT the way it came in counts. It used |v|, so
		# the very slap that stuck a hand (≥ 1.8 m/s INTO the web, still in the 90 ms velocity window) peeled it again the next
		# tick: "stuck" then "unstuck: peel" within 0.3 s with no pull at all (xr/web W16, 1 in 5 runs — bug pass 2)
		var out_dir: Vector3 = _stuck_out[i]
		var pull: float = _hand_vel[i].dot(out_dir) if out_dir != Vector3.ZERO else _hand_vel[i].length()
		if off > float(T.peel_m) or pull > float(T.peel_mps): _unstick(i, "peel")

var _stuck_out := [Vector3.ZERO, Vector3.ZERO]         ## per hand: the way OUT of the web (against the hand's approach when it stuck)
func _stick(i: int, at: Vector3) -> void:
	var v_in: Vector3 = _hand_vel[i]
	var head_out: Vector3 = (rig.camera.global_position - at)                  # (a hand that drifted in slowly: out = toward me)
	if _hold_point(i, at, "stuck"):
		state[i] = "STUCK"
		_stuck_out[i] = -v_in.normalized() if v_in.length() > 0.3 else (head_out.normalized() if head_out.length() > 0.01 else Vector3.ZERO)
		_log("stuck", i, {"at": _v(at)}); _buzz(i, "stuck")

var _peeled_t := [-10.0, -10.0]
var _peeled_at := [Vector3.INF, Vector3.INF]
func _unstick(i: int, why: String) -> void:
	_log("unstuck", i, {"why": why}); _buzz(i, "peel")
	_peeled_t[i] = _ptime                                     # (a freshly peeled hand doesn't re-stick to the same spot at once)
	if _cling[i] != null and is_instance_valid(_cling[i]): _peeled_at[i] = (_cling[i] as Node3D).global_position
	_drop_hold(i)

## HAND VELOCITY relative to my HEAD (spec §2: "backward pull relative to headset"), over a ~45 ms window of REAL pose
## changes: physics (90 Hz) runs faster than poses arrive (one per rendered frame) ⇒ a per-tick difference reads 0, 0,
## then a spike — a pull would read 2–3× too hard (measured in the XR sim). Samples are kept only when the pose changed.
const VEL_WINDOW_US := 90000       ## ≥ 2–3 rendered frames even at 30 fps (one-frame windows read 2× on a late frame — measured)
var _hist := [[], []]
var _ptime := 0.0                   ## physics time (the clock for hand velocity: deterministic, not wall time)
var vel_source := ["", ""]          ## "runtime" | "window" (tests/probe)
func _track_hand(i: int) -> Vector3:
	var inv: Transform3D = rig.global_transform.affine_inverse()
	var hp: Vector3 = inv * _ctrl(i).global_position - inv * rig.camera.global_position
	var now := int(_ptime * 1e6)
	var h: Array = _hist[i]
	if h.is_empty() or (h.back()[1] as Vector3).distance_squared_to(hp) > 1e-12: h.append([now, hp])
	while h.size() > 3 and now - int(h[1][0]) > VEL_WINDOW_US: h.pop_front()
	# the RUNTIME's own controller velocity (SteamVR/Meta report it, IMU-based, prediction-aware) minus the head's —
	# both in tracking space = relative to my body already
	if test_input == null:
		var ct = XRServer.get_tracker(_ctrl(i).tracker); var ht = XRServer.get_tracker("head")
		var cp = ct.get_pose("aim") if ct else null
		if cp and cp.linear_velocity.length() > 0.001:
			var hv := Vector3.ZERO
			var hpz = ht.get_pose("default") if ht else null
			if hpz: hv = hpz.linear_velocity
			vel_source[i] = "runtime"
			return cp.linear_velocity - hv
	vel_source[i] = "window"
	if h.size() < 3 or now - int(h.back()[0]) > 150000: return Vector3.ZERO
	var dt := float(int(h.back()[0]) - int(h[0][0])) / 1e6
	return ((h.back()[1] as Vector3) - (h[0][1] as Vector3)) / dt if dt > 0.004 else Vector3.ZERO

# ---------------------------------------------------------------- movement
func physics_movement(delta: float, player_body: XRToolsPlayerBody, _disabled: bool):
	if web == null or rig == null: return false
	_by_resolve(player_body)
	var power: String = Net.powers.mine()
	if power == "earth" and Net.powers.earth and rig.palm_l and rig.palm_r and rig.camera:   # (earthE1-1114) the pose recognizer, every tick
		Net.powers.earth.set_move_body(player_body)                         # (earthE4-1114) Jump/Dash move THIS body
		Net.powers.earth.move_stick = _input_of(0).get("stick", Vector2.ZERO)   # (fb8b DK-D8-8) surf needs the stick FORWARD
		# (solid9-1123 DK-9-S) …and a SPRINT INPUT (stick click / arm-swing sprint), never a speed — tests set rig.run.sprint_input
		var rn = rig.get("run")
		Net.powers.earth.sprint_input = bool(rn.get("sprint_input")) if rn != null and rn.get("sprint_input") != null else false
		Net.powers.earth.local_tick(rig.camera.global_transform, rig.palm_l.global_transform, rig.palm_r.global_transform,
			player_body.global_position.y, player_body.on_ground)
		if _earth_move(delta, player_body): return true                      # (earthE4-1114) a Dash rail drives the body
	if power in ["fire", "water"] and Net.powers.fire and rig.palm_l and rig.palm_r and rig.camera and not calib_gate.blocked \
			and not (rig.menu_panel and rig.menu_panel.visible):           # (fb8a-1118 §0) FIREBENDING: earth's recogniser, fire's moves (8B: + WATER's — backwash / parry / holds, spec §9)
		Net.powers.fire.bend_tick(rig.camera.global_transform, rig.palm_l.global_transform, rig.palm_r.global_transform, player_body.global_position.y)
	_xr_jump_enabled(false)                                       # A is ALWAYS mine (Zeke 10-26): tap = jump, hold = a bigger jump
	if power == "fire" and _jet_flight(delta, player_body): return true   # (fire-1112) palm-jet flight (airborne + a jet on)
	if (skating and power == "water") or _view_settling(): # (6C ice W8) skating (and the view easing back upright after it)
		if _water_skate(delta, player_body): return true
	if power == "water" and _water_jet_flight(delta, player_body): return true   # (6C water W3) water-jet flight under the ground-following ceiling
	if _tent_swing(delta, player_body): return true                # (7A) a tentacle tip on the world: swing from it (web_sling's pendulum)
	if Net.powers.flies_mine():                                   # … and with the flight ADD-ON (any main power), A again IN THE AIR = fly
		if _flight(delta, player_body, power == "web"): return true
		if power != "web" or not web.any():                       # (flystack-1110) not flying + no web on: walk/jump as that main power
			if _abilities(delta, player_body, power == "web"):
				_comfort(delta, player_body, true); return true
			return false
		# web + flight, not flying, a web on: swing exactly as web alone (below)
	else:
		fly.flying = false
	if not web.any():
		if _abilities(delta, player_body, power == "web"):
			_comfort(delta, player_body, true); return true
		_comfort(delta, player_body, false)
		return false
	wallrun = false
	if player_body.on_ground: _abilities(delta, player_body, power == "web")   # A still JUMPS on the ground with a web attached (Zeke 10-29)
	wallrun = false
	var chest := player_body.global_position + player_body.up_player * CHEST_H
	var v := player_body.velocity
	for i in 2:                                                   # the hand on the rope: hand-over-hand + (powered) the pull-fling
		if web.is_on(i):
			var hv: Vector3 = _hand_vel[i] if power == "web" else _hand_vel[i].limit_length(float(T.pull_dead_mps) * 0.99)   # (no enhanced yank unpowered)
			v = web.pull(i, _ctrl(i).global_position, hv, chest, v)
	var stick: Vector2 = _input_of(0).get("stick", Vector2.ZERO) if not web.is_on(0) else Vector2.ZERO   # (a strand hand's stick reels)
	var cam: Node3D = rig.camera
	var fwd := -cam.global_basis.z; fwd.y = 0.0; var rt := cam.global_basis.x; rt.y = 0.0
	var steer := (rt.normalized() * stick.x + fwd.normalized() * stick.y) if fwd.length() > 0.01 else Vector3.ZERO
	web.walk_speed = rig.gait_speeds().x if rig and rig.has_method("gait_speeds") else Gait.WALK_REF   # (stride-1105) my avatar's walk, world m/s
	v = web.step(chest, v, delta, player_body.gravity, steer, player_body.on_ground)
	player_body.velocity = WebSling.hull_slide(player_body, v, player_body.move_player(v))   # (vehfix-1105) relative to a flying car's hull
	_comfort(delta, player_body, true)
	return true

## (earthE4-1114) EARTH MOVEMENT on the XR body: a Dash rail drives the body exclusively (level along the rail at its speed, the
## stick off — RUMBLE's DisablePIDControllerWhenRailed; gravity + the floor stay mine: LUMEN keeps the feet on the ground), and
## Sprint multiplies the stick's ground-control velocity (RUMBLE: "multiplies the stick velocity"), capped at my avatar's own
## sprint (Gait — LUMEN's comfort ceiling). Jump is a Δv EarthCasts adds to player_body.velocity (like the A jump). → true = drove.
var earth_sprint_applied := 1.0         ## tests: the last sprint multiplier put on the stick
func _earth_move(delta: float, pb: XRToolsPlayerBody) -> bool:
	var ec = Net.powers.earth
	var rv = ec.rail_velocity(pb, delta)
	if rv != null:
		var up: Vector3 = pb.up_player
		var v: Vector3 = (rv as Vector3) + up * pb.velocity.dot(up)
		if not pb.on_ground: v += pb.gravity * delta
		elif v.dot(up) < 0.0: v -= up * v.dot(up)
		pb.ground_control_velocity = Vector2.ZERO
		pb.velocity = pb.move_player(v)
		_comfort(delta, pb, true)
		return true
	if not ec.riding.is_empty(): _comfort(delta, pb, true)               # (earthE5-1114) riding a rock: the >1 g vignette (as webs/flight)
	var m: float = ec.sprint_mult()
	earth_sprint_applied = 1.0
	if test_input != null and pb.ground_control_velocity.length() < 0.1:     # tests: the scripted stick walks (as movement_direct would)
		var st: Vector2 = _input_of(0).get("stick", Vector2.ZERO)
		var kk: float = float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0
		pb.ground_control_velocity = st * (rig.gait_speeds().x if rig.has_method("gait_speeds") else Gait.WALK_REF) / maxf(kk, 0.01)
	if m > 1.0 and pb.ground_control_velocity.length() > 0.1:
		var k: float = float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0
		var cap: float = (rig.gait_speeds().y if rig.has_method("gait_speeds") else Gait.SPRINT_REF) / maxf(k, 0.01)
		cap *= float(ec.surf_cap_mult()) if ec.has_method("surf_cap_mult") else 1.0   # (7A) the earth sprint/surf is FASTER than the
		var g0: Vector2 = pb.ground_control_velocity                                  # plain run — the old cap made them identical (22:07)
		pb.ground_control_velocity = (g0 * m).limit_length(maxf(cap, g0.length()))
		earth_sprint_applied = pb.ground_control_velocity.length() / g0.length()
	return false

# ---------------------------------------------------------------- JUMPS + WALL RUNNING (spec §8) — MovementAbilities
var wallrun := false
var _wr_n := Vector3.ZERO
var _wr_t := 0.0
var _wr_speed0 := 0.0
var _wr_up := false
var _wr_cool := 0.0
var _wall_jumps := 0
var _jump_down := false
var _jump_t0 := 0.0
var _jump_tick := 0.0
var jump_stats := {"jumps": [], "wall_jumps": [], "runs": 0}
var _xr_jump: Node

func _xr_jump_enabled(on: bool) -> void:
	if _xr_jump == null:
		for p in get_tree().get_nodes_in_group("movement_providers"):
			if p is XRToolsMovementJump and rig.is_ancestor_of(p): _xr_jump = p
	if _xr_jump and _xr_jump.enabled != on: _xr_jump.enabled = on

## the wall beside me (left or right of where I'm going, or ahead): {n, point, dist} or {}
func _wall_near(pb: XRToolsPlayerBody, dir: Vector3, reach: float) -> Dictionary:
	var space := pb.get_world_3d().direct_space_state
	var from := pb.global_position + Vector3.UP * 1.0
	var side := dir.cross(Vector3.UP).normalized() if dir.length() > 0.1 else Vector3.RIGHT
	var best := {}
	for d in [side, -side, dir.normalized() if dir.length() > 0.1 else Vector3.FORWARD]:
		var q := PhysicsRayQueryParameters3D.create(from, from + d * (reach + 0.3), Layers.WORLD)
		q.exclude = [pb.get_rid()]
		var h := space.intersect_ray(q)
		if h.is_empty() or abs(h.normal.y) > 0.35 or WebSling.is_person(h.collider): continue
		var dist: float = from.distance_to(h.position) - 0.3
		if best.is_empty() or dist < float(best.dist): best = {"n": Vector3(h.normal.x, 0, h.normal.z).normalized(), "point": h.position, "dist": dist}
	return best

## → true when it drove the body exclusively this step (a wall run)
func _abilities(delta: float, pb: XRToolsPlayerBody, powered: bool) -> bool:
	var ax: bool = bool(_input_of(1).get("ax", false))          # JUMP button = right A (Zeke 10-26, final)
	var g: float = pb.gravity.length()
	if pb.on_ground: _wall_jumps = 0
	_wr_cool = max(_wr_cool - delta, 0.0)
	# ---- the charged jump: press = charge (buzzes), release = jump
	if ax and not _jump_down:
		_jump_down = true; _jump_t0 = _ptime; _jump_tick = 0.0
	var charge: float = clamp((_ptime - _jump_t0) / float(T.jump_charge_s), 0.0, 1.0) if _jump_down else 0.0
	if _jump_down and ax and _ptime - _jump_t0 > float(T.jump_tap_s):
		_jump_tick -= delta
		if _jump_tick <= 0.0:
			_jump_tick = 0.15
			if rig and rig.has_method("haptic"): rig.haptic("R", 0.12 + 0.45 * charge, 0.03)
			_log("jump_charge", 1, {"charge": snappedf(charge, 0.01)})
	if _jump_down and not ax:
		_jump_down = false
		var held: float = _ptime - _jump_t0
		var vmax: float = float(T.jump_powered_mps) if powered else float(T.jump_human_mps)
		var vj: float = float(T.jump_tap_mps) if held < float(T.jump_tap_s) else lerp(float(T.jump_tap_mps), vmax, charge)
		# (avatarscale-1105) a body ×s tall jumps ×s as high (rig_xr TRACKING SCALE): height = v²/2g ⇒ take-off ×√s
		var ts = rig.get("tracking_scale") if rig else null
		if ts != null: vj *= sqrt(clampf(float(ts), 0.25, 4.0))
		var wall := {}
		if not pb.on_ground:
			wall = {"n": _wr_n} if wallrun else _wall_near(pb, Vector3(pb.velocity.x, 0, pb.velocity.z), 0.6)
		if not wall.is_empty():                                   # WALL JUMP: away + up, keeping the momentum along the wall
			var fade: float = 1.0 if powered or _wall_jumps < int(T.human_wall_jumps) else float(T.human_wall_jump_fade)
			var n: Vector3 = wall.n
			var vh := Vector3(pb.velocity.x, 0, pb.velocity.z); var tang := vh - n * vh.dot(n)
			pb.velocity = tang + n * float(T.wall_jump_out_mps) * fade + Vector3.UP * vj * fade
			_wall_jumps += 1; wallrun = false; _wr_cool = 0.25
			jump_stats.wall_jumps.append(snappedf(vj * fade, 0.01))
			_log("wall_jump", 1, {"n": _v(n), "up": snappedf(vj * fade, 0.01), "count": _wall_jumps, "fade": fade}); _buzz(1, "fling", 0.6 + 0.4 * charge)
			return false
		if pb.on_ground:
			pb.velocity += pb.up_player * vj
			jump_stats.jumps.append(snappedf(vj, 0.01))
			_log("jump", 1, {"v": snappedf(vj, 0.01), "held": snappedf(held, 0.01), "charge": snappedf(charge, 0.01)}); _buzz(1, "fling", 0.4 + 0.6 * charge)
	# ---- the wall run
	var vh := Vector3(pb.velocity.x, 0, pb.velocity.z)
	if not wallrun:
		if pb.on_ground or _wr_cool > 0.0 or vh.length() < 1.0: return false
		var w := _wall_near(pb, vh, float(T.wr_dist_m))
		if w.is_empty() or float(w.dist) > float(T.wr_dist_m): return false
		var n: Vector3 = w.n
		var tang := vh - n * vh.dot(n)
		var into: float = max(-vh.dot(n), 0.0)
		var ang: float = rad_to_deg(atan2(into, tang.length()))
		var need: float = float(T.wr_min_powered_mps) if powered else float(T.wr_min_mps)
		if tang.length() < need or ang > float(T.wr_max_angle_deg):
			if into > 1.0 and ang > float(T.wr_max_angle_deg) and not _headon_logged: _headon_logged = true; _log("wallrun_refused", -1, {"angle": snappedf(ang, 0.1), "speed": snappedf(tang.length(), 0.01)})
			return false
		wallrun = true; _wr_n = n; _wr_t = 0.0; _wr_speed0 = tang.length()
		_wr_up = powered and pb.velocity.y > 1.0 and _wr_speed0 >= float(T.wr_up_powered_mps)
		jump_stats.runs += 1
		_log("wallrun", -1, {"speed": snappedf(_wr_speed0, 0.01), "angle": snappedf(ang, 0.1), "up": _wr_up}); _buzz(0, "cling"); _buzz(1, "cling")
	_headon_logged = false
	_wr_t += delta
	var still := _wall_near(pb, vh if vh.length() > 0.5 else -_wr_n.cross(Vector3.UP), float(T.wr_dist_m) + 0.2)
	if not still.is_empty(): _wr_n = still.n
	var t_dir := (vh - _wr_n * vh.dot(_wr_n))
	var speed: float = t_dir.length()
	t_dir = t_dir.normalized() if speed > 0.01 else Vector3.ZERO
	speed = max(speed - (float(T.wr_decay_powered) if powered else float(T.wr_decay)) * delta, 0.0)
	var frac: float = clamp(speed / max(_wr_speed0, 0.1), 0.0, 1.0)
	var vy: float = pb.velocity.y
	if _wr_up and speed >= float(T.wr_up_powered_mps) * 0.6: vy = move_toward(vy, 0.0, g * 0.3 * delta)       # powered: running UP the wall
	else: vy = move_toward(vy, -float(T.wr_sag_mps) * (1.0 - frac), g * 0.5 * delta)                          # sag as it slows
	var done: bool = still.is_empty() or pb.on_ground or speed < float(T.wr_exit_mps) or (not powered and _wr_t > float(T.wr_time_human_s))
	if done:
		wallrun = false; _wr_cool = 0.3
		_log("wallrun_end", -1, {"t": snappedf(_wr_t, 0.01), "speed": snappedf(speed, 0.01), "vy": snappedf(vy, 0.01)})
		return false
	pb.velocity = pb.move_player(t_dir * speed + Vector3.UP * vy - _wr_n * 0.5)
	return true
var _headon_logged := false

func _non_grip_web() -> bool:
	for h in web.webs.size():
		if web.is_on(h) and not (h < 2 and _src[h] == "grip"): return true
	return false

func _cut_webs(player_body: XRToolsPlayerBody) -> void:
	for h in web.webs.size():
		if web.is_on(h) and not (h < 2 and _src[h] == "grip"): player_body.velocity = web.release(h, player_body.velocity)

## web_main (flystack-1110: flight is an ADD-ON, so web + flight can both be on): with web as the main power a web is
## only cut when you TAKE OFF; a web that sticks while flying ends the flight (swing out of it). Without web as the main
## power webs are cut as before (flight alone = unchanged).
func _flight(delta: float, player_body: XRToolsPlayerBody, web_main := false) -> bool:
	if web_main and fly.flying and _non_grip_web():                # a web stuck mid-flight: the swing takes over
		fly.flying = false; _log("flight", -1, {"on": false, "why": "web"})
	if web.any() and not web_main:
		_cut_webs(player_body)
	var ax: bool = bool(_input_of(1).get("ax", false))          # JUMP button = right A (Zeke 10-26, final)
	if ax and not _ax_was:                                         # (on the ground A is the jump — _abilities, tap/hold)
		if fly.flying:                                             # flying: A twice = stop
			if fly.tap(Time.get_ticks_msec() / 1000.0, player_body.on_ground): _log("flight", -1, {"on": fly.flying})
		elif not player_body.on_ground:                            # in the air: A = take off (Zeke 10-26: "jump again in mid air")
			fly.flying = true; _jump_down = false
			if web_main and web.any(): _cut_webs(player_body)      # (web + flight) taking off lets go of the webs
			_log("flight", -1, {"on": true})
	_ax_was = ax
	if not fly.flying:
		_thrusting = [false, false]
		_comfort(delta, player_body, false); return false
	var menu: bool = rig.menu_panel != null and rig.menu_panel.visible
	var cam: Transform3D = rig.camera.global_transform
	var f := -cam.basis.z; f.y = 0.0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var right := f.cross(Vector3.UP).normalized()
	var fists := [false, false]; var shoulders := [Vector3.ZERO, Vector3.ZERO]; var hands := [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		fists[i] = not menu and float(_input_of(i).get("grip", 0.0)) >= FIST_GRIP and not grab_intent(i) and _cling[i] == null
		shoulders[i] = cam.origin + Vector3(0, -0.22, 0) + right * (-0.17 if i == 0 else 0.17) - f * 0.03
		hands[i] = _ctrl(i).global_position
	var r: Dictionary = FlightPower.fist_want(fists, shoulders, hands)
	for i in 2:
		var on: bool = r.reach[i] > 0.05
		if on and not _thrusting[i]: _buzz(i, "thrust"); _log("thrust", i)
		_thrusting[i] = on
	var want: Vector3 = r.want
	var stick: Vector2 = Vector2.ZERO if menu else _input_of(0).get("stick", Vector2.ZERO)
	if stick.length() > 0.15: want += (cam.basis.x * stick.x - cam.basis.z * stick.y) * FlightPower.DRIFT
	player_body.velocity = player_body.move_player(fly.step(player_body.velocity, want, delta))
	fly.check_land(player_body.is_on_floor(), player_body.velocity)
	_comfort(delta, player_body, true)
	return true

## the swing vignette: acceleration beyond 1 g closes it a little (rope catches, the bottom of an arc), never speed
func _comfort(delta: float, player_body: XRToolsPlayerBody, swinging: bool) -> void:
	var vg = rig.vignette
	var v := player_body.velocity
	var acc: Vector3 = (v - _v_prev) / maxf(delta, 0.001); _v_prev = v
	if swinging: _flying_t = 1.5
	else: _flying_t = max(_flying_t - delta, 0.0) if v.length() < 8.0 or player_body.on_ground else _flying_t
	if vg == null or not vg.visible: return
	if _flying_t > 0.0:
		if _vig_saved < 0.0: _vig_saved = vg.auto_velocity_limit; vg.auto_velocity_limit = 0.0
		var extra: float = max((acc - player_body.gravity).length() - 9.8, 0.0)
		var want: float = 1.0 - clamp(extra / 20.0, 0.0, 1.0) * (1.0 - VIG_INNER)
		if jet_flying:                                   # (fire5a) fast jet flight (up to 36 m/s): the vignette closes with SPEED too
			var sp: float = clamp((v.length() - FirePower.FLY_VIG_FROM) / (FirePower.FLY_VIG_FULL - FirePower.FLY_VIG_FROM), 0.0, 1.0)
			want = minf(want, 1.0 - sp * (1.0 - VIG_INNER))
		vig_want = want
		if want < vg.radius: vg.set_radius(want); vg.fade_delay = 0.4
	elif _vig_saved >= 0.0:
		vg.auto_velocity_limit = _vig_saved; _vig_saved = -1.0

func _process(delta: float) -> void:
	if rig and Net.powers and Net.powers.fire: _lock_fire_looks()
	if rig and Net.powers and Net.powers.water: _lock_water_looks()   # (7A) jets, held water + ice re-posed every RENDER frame
	if web and rig: web.draw([_ctrl(0).global_position, _ctrl(1).global_position, rig.camera.global_position + Vector3(0, -0.45, 0)], delta)

# ---------------------------------------------------------------- XR test probe (only with env IRIS_XR_PROBE)
static func _v(p) -> Array:
	if p == null: return []
	return [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]

## (tests, grabfix-1108) the hand I SEE, from its skeleton: wrist → middle knuckle (world, unit) — [] without an avatar.
## Read INSIDE skeleton_updated: outside it get_bone_global_pose is the pose BEFORE the arm IK modifiers (a rest-ish arm).
var _mid_sk: Skeleton3D = null
var _mid := [[], []]
func _vis_mid(i: int) -> Array:
	var ob = rig.get("own_body") if rig else null
	if ob == null or not is_instance_valid(ob) or not ob.get("ready_ok") or ob.get("skel") == null: return []
	var sk: Skeleton3D = ob.skel
	if sk != _mid_sk:
		_mid_sk = sk; _mid = [[], []]
		sk.skeleton_updated.connect(func() -> void:
			if not is_instance_valid(sk): return
			for k in 2:
				var pre := "Left" if k == 0 else "Right"
				var h := sk.find_bone(pre + "Hand"); var m := sk.find_bone(pre + "MiddleProximal")
				if h < 0 or m < 0: continue
				var d: Vector3 = (sk.global_transform * sk.get_bone_global_pose(m)).origin - (sk.global_transform * sk.get_bone_global_pose(h)).origin
				_mid[k] = _v(d.normalized()) if d.length() > 1e-4 else [])
	return _mid[i]

func _web_probe(pb: XRToolsPlayerBody) -> void:
	if _probe == null: return
	_probe_n += 1
	if _probe_n % 3 != 0: return
	var hs := []
	for i in 2:
		var st := _input_of(i)
		var held := ""
		if _holding_object(i) and _pk(i).picked_up_object.get("prop_id") != null: held = str(_pk(i).picked_up_object.get("prop_id"))
		hs.append({"state": state[i], "on": web.is_on(i), "flying": web.is_flying(i), "anchor": _v(web.anchor(i)) if web.is_on(i) else null,
			"len": snappedf(web.rope_len(i), 0.001), "trig": snappedf(float(st.get("trigger", 0.0)), 0.01), "grip": snappedf(float(st.get("grip", 0.0)), 0.01),
			"holding": _holding_object(i), "held": held, "cling": _cling[i] != null, "cling_kind": _cling_kind[i], "hand": _v(_muzzle(i)[0]), "ctl": _v(_ctrl(i).global_position),
			"palm": _v(_palm(i)), "hvel": _v(_hand_vel[i]), "fwd": _v(_muzzle(i)[1]), "ctl_fwd": _v(-_ctrl(i).global_basis.z), "mid": _vis_mid(i), "size": ball_size[i], "mat": ball_mat[i],
			"reel": snappedf(float(web.webs[i]["reel"]), 0.01) if web.is_on(i) else 0.0, "damage": snappedf(float(web.webs[i].get("damage", 0.0)), 0.001) if web.is_on(i) else 0.0,
			"low": snappedf(float(web.drawn_low[i]), 0.001) if web.is_on(i) and is_finite(float(web.drawn_low[i])) else null,
			"normal": _v(web.webs[i].get("normal", Vector3.ZERO)) if web.is_on(i) else null})
	var climbing := false
	for p in pb._movement_providers: if p is XRToolsMovementClimb and p.is_active: climbing = true
	var gun = Props._props.get("armory_proto_laser")
	_probe.store_line(JSON.stringify({"ev": "web", "t": snappedf(Time.get_ticks_msec() / 1000.0, 0.001), "power": Net.powers.mine(),
		"body": {"pos": _v(pb.global_position), "vel": _v(pb.velocity), "on_ground": pb.on_ground}, "climbing": climbing,
		"flying": fly.flying, "hands": hs, "fades": web.fading_count(), "balls": Net.powers.glue.balls.size(), "blobs": Net.powers.glue.describe(),
		"strands": Net.powers.strands.describe(), "ground_dissolved": int(web.stats.get("ground_dissolved", 0)), "snaps": int(web.stats.get("snaps", 0)), "torso": web.is_on(web.TORSO), "wallrun": wallrun, "wall_jumps": _wall_jumps, "jump_down": _jump_down, "last_impact": snappedf(float(Net.powers.glue.stats.get("last_impact", 0.0)), 0.001),
		"yaw": snappedf(rig.global_rotation.y, 0.0001), "pt": snappedf(float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second), 0.0001),
		"body_kg": snappedf(Strength.body_kg(rig), 0.01), "reel_max": snappedf(web.reel_max(), 0.001), "origin": _v(rig.global_position), "head": _v(rig.camera.global_position),
		"car": _v(Props._props["city_car"].global_position) if Props._props.has("city_car") else null, "xt": _xt_props(),
		"gun": {"shots": int(gun.get("shots")), "at": _v(gun.global_position), "held": gun.is_picked_up()} if gun != null and gun.get("shots") != null else null}))
	_probe.flush()

func _xt_props() -> Dictionary:
	var o := {}
	for id in Props._props:
		if str(id).begins_with("xt_"):
			var p = Props._props[id]
			o[id] = {"at": _v(p.global_position), "vel": _v(p.linear_velocity), "frozen": p.freeze, "held": p.is_picked_up(), "d_palm_r": snappedf(p.global_position.distance_to(_palm(1)), 0.001)}
	return o

## commands for the XR suite (file <probe>.web.cmd, one JSON per line):
##   {"cmd":"body","pos":[x,y,z],"vel":[x,y,z],"yaw":rad}   put my PlayerBody there (drops webs)
##   {"cmd":"prop","id":"t1","at":[x,y,z],"size":[x,y,z],"mat":"wood","shape":"box|sphere"}  a test prop (Props)
##   {"cmd":"prop_to","id":"t1","at":[x,y,z],"vel":[..]}       move one (and set its velocity)
##   {"cmd":"blob","prop":"t1","at":[..],"n":[..],"mat":"sticky"}   a web blob straight onto a prop
##   {"cmd":"tune","key":"loose_life_s","value":10.0}          change a tuning value
##   {"cmd":"mark","name":"x"}
##   {"cmd":"weight","kg":50.0,"strength":1.0}                the test body's weight (0 = physique) + Strength (in-memory override)
func _probe_cmds(pb: XRToolsPlayerBody) -> void:
	if _probe == null: return
	var cp := _probe_path + ".web.cmd"
	if not FileAccess.file_exists(cp): return
	var txt := FileAccess.get_file_as_string(cp)
	if txt.length() < _cmd_ofs: _cmd_ofs = 0
	if txt.length() <= _cmd_ofs: return
	var new := txt.substr(_cmd_ofs); var nl := new.rfind("\n")
	if nl < 0: return
	_cmd_ofs += nl + 1
	for ln in new.substr(0, nl).split("\n", false):
		var c = JSON.parse_string(ln)
		if typeof(c) != TYPE_DICTIONARY: continue
		match str(c.get("cmd", "")):
			"body":
				drop_all()
				var p: Array = c.pos
				var b := Basis(Vector3.UP, float(c.get("yaw", rig.global_rotation.y)))
				pb.teleport(Transform3D(b, Vector3(p[0], p[1], p[2])))   # tp-guard: test (the power_test cmd channel)
				var vv: Array = c.get("vel", [0, 0, 0]); pb.velocity = Vector3(vv[0], vv[1], vv[2])
			"prop":
				var pr := RigidBody3D.new(); pr.set_script(load("res://scripts/prop.gd"))
				pr.prop_id = str(c.id); pr.material_name = str(c.get("mat", "wood")); pr.shape_kind = str(c.get("shape", "box"))
				var sz: Array = c.get("size", [0.2, 0.2, 0.2]); pr.size = Vector3(sz[0], sz[1], sz[2])
				var at: Array = c.at; pr.position = Vector3(at[0], at[1], at[2])
				Net.world.add_child(pr); Props.register(pr)
			"prop_to":
				var pr = Props._props.get(str(c.id))
				if pr:
					var at: Array = c.at; pr.global_position = Vector3(at[0], at[1], at[2])
					var vv: Array = c.get("vel", [0, 0, 0]); pr.linear_velocity = PhysSafe.vel(Vector3(vv[0], vv[1], vv[2]), "power_web_vr.gd:_probe_cmds"); pr.angular_velocity = Vector3.ZERO
			"blob":
				var pr = Props._props.get(str(c.prop))
				if pr:
					var at: Array = c.at; var n: Array = c.n
					Net.powers.glue.add_blob(pr, Vector3(at[0], at[1], at[2]), Vector3(n[0], n[1], n[2]), -1.0, str(c.get("mat", "sticky")))
			"blob_at":                                        # a web blob on whatever is at a world point (a wall …)
				var at: Array = c.at; var n: Array = c.n
				var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.05
				q.shape = sp; q.transform = Transform3D(Basis(), Vector3(at[0], at[1], at[2])); q.collision_mask = Layers.WORLD | Layers.PROPS
				var hits: Array = rig.get_world_3d().direct_space_state.intersect_shape(q, 4)
				for h in hits:
					if h.collider is StaticBody3D or h.collider is RigidBody3D:
						Net.powers.glue.add_blob(h.collider, Vector3(at[0], at[1], at[2]), Vector3(n[0], n[1], n[2]), -1.0, str(c.get("mat", "sticky"))); break
			"tune": T.set(str(c.key), c.value)
			"weight":                                         # (VR-243) the test body: kg (0 = the avatar's physique) + Strength — in-memory only
				if c.has("kg"): Settings.override("profile", "weight_kg", float(c.kg))
				if c.has("strength"): Settings.override("profile", "strength", float(c.strength))
			"mark": _log("mark", -1, {"name": str(c.get("name", ""))})
		_log("ack", -1, {"cmd": str(c.get("cmd", ""))})


# ---------------------------------------------------------------- (7A §4, w7a-water-1115, list: 7A) WATER/ICE LOOKS LOCKED TO THE HANDS
## Zeke 11-15: "the jet is NOT CONNECTED to the hands" (21:00) · "no visible ice spawns in the hand" (20:52, 21:03 — the mega
## FIREBALL does show: use that as the reference). Like fire's _lock_fire_looks, every RENDER frame: my water jets are posed at
## my palms along the palm-out direction (water_casts.lock_my_jets), and my HELD ICE is drawn — an icicle growing in each charging
## hand (tip along the hand's forward, just above the palm) and the two-hand ice ball growing between my palms, both with the
## SAME mesh + material the thrown ones use (water_fx.gd). The rig never drew a held icicle/ice ball before (only co-op balls).
const WaterFx := preload("res://scripts/water_fx.gd")
var _held_ice := [null, null, null]    ## MeshInstance3D: hand 0, hand 1, the two-hand ball
var held_ice_scale := [0.0, 0.0, 0.0]  ## (tests/probe) the drawn size fraction of each held ice look (0 = hidden)
const HELD_ICE_MIN := 0.25             ## a just-started icicle is drawn at this fraction of its full size (visible from the start)

func _lock_water_looks() -> void:
	var wc = Net.powers.water
	if Net.powers.mine() != "water":
		wc.set_my_hands(_palm(0), _palm(1), _palm_dir(0), _palm_dir(1))   # ANY hand ripples a pool — no power needed (Zeke 22:38)
		_held_ice_hide(); return
	var ats := [_palm(0), _palm(1)]; var dirs := [_palm_dir(0), _palm_dir(1)]
	if wc.has_method("lock_my_jets"): wc.lock_my_jets(ats, dirs)
	var tc = _tents()
	if tc: tc.set_live_roots(ats)                                 # (7A tentacles) the base sits ON the palm every render frame
	_draw_held_ice()

func _held_ice_hide() -> void:
	for k in 3:
		if _held_ice[k] != null and is_instance_valid(_held_ice[k]): (_held_ice[k] as Node3D).visible = false
		held_ice_scale[k] = 0.0

func _held_ice_mi(k: int) -> MeshInstance3D:
	if _held_ice[k] == null or not is_instance_valid(_held_ice[k]):
		var mi := MeshInstance3D.new(); mi.name = "HeldIce%d" % k
		mi.mesh = WaterFx.icicle_mesh() if k < 2 else WaterFx.ice_ball_mesh(float(WaterPower.ICE_BALL_R[2]))
		mi.material_override = WaterFx.ice_material(); mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); _held_ice[k] = mi
	return _held_ice[k]

## the size fraction a held ice look is drawn at: FORMING grows HELD_ICE_MIN → 1 over its charge, READY/REST = 1, else 0
static func held_ice_frac(state: String, since: float, charge_s: float) -> float:
	match state:
		"FORMING": return lerpf(HELD_ICE_MIN, 1.0, clampf(since / maxf(charge_s, 0.01), 0.0, 1.0))
		"READY", "REST": return 1.0
	return 0.0

## [left, right, two-hand ball] — the size each held ice look is drawn at (0 = none). The ONE source for my own drawing and for
## the pose packet's ice byte (w5-netvis 11-16: everyone else draws the same icicle / ice ball on my avatar). Not water ⇒ zeros.
func held_ice_fracs() -> Array:
	if not (Net.powers and Net.powers.water and Net.powers.mine() == "water"): return [0.0, 0.0, 0.0]
	var now := _arb_t
	var out := [0.0, 0.0, 0.0]
	if not _ice_pair.is_empty():
		out[2] = lerpf(HELD_ICE_MIN, 1.0, clampf((now - float(_ice_pair.get("t0", now))) / float(WaterPower.ICE_CHARGE_S[2]), 0.0, 1.0))
		return out
	for i in 2:
		var st: Dictionary = ice_hand[i]
		out[i] = held_ice_frac(str(st.state), now - float(st.get("t0", now)), float(WaterPower.ICE_CHARGE_S[1]))
	return out

func _draw_held_ice() -> void:
	if DisplayServer.get_name() == "headless" and not test_draw_held: return
	var fr := held_ice_fracs()
	for i in 2:
		var f: float = fr[i]
		held_ice_scale[i] = f
		if f <= 0.0:
			if _held_ice[i] != null and is_instance_valid(_held_ice[i]): (_held_ice[i] as Node3D).visible = false
			continue
		var mi := _held_ice_mi(i)
		var fw: Vector3 = -_ctrl(i).global_basis.z if test_palm_dir == null else Vector3.FORWARD
		var up := Vector3.UP if absf(fw.normalized().dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var at: Vector3 = _palm(i) + _palm_dir(i) * (WaterPower.ICICLE_R * 1.3 + 0.025)    # just ABOVE the palm, never inside it
		mi.global_transform = Transform3D(Basis.looking_at(fw, up).scaled_local(Vector3.ONE * f), at)
		mi.visible = true
	var fb: float = fr[2]
	held_ice_scale[2] = fb
	if fb <= 0.0:
		if _held_ice[2] != null and is_instance_valid(_held_ice[2]): (_held_ice[2] as Node3D).visible = false
		return
	var bm := _held_ice_mi(2)
	bm.global_transform = Transform3D(Basis().scaled(Vector3.ONE * fb), (_palm(0) + _palm(1)) * 0.5)
	bm.visible = true
var test_draw_held := false            ## tests: compute the held-ice looks headless too

# ---------------------------------------------------------------- (7A NEW, t7a-tentacles-1115, list: 7A) WATER TENTACLE WHIPS
## Zeke 11-15 22:25–22:28 (scratch/helpers/vrtest_6c_1115.md); numbers + the hand machine: tentacle_power.gd, the world side:
## water_tentacles.gd. PER HAND (one or both): base stance + HOLD GRIP → lift that hand up (the earth Wall's raised hand —
## data/poses/earth.json, read one hand at a time) → LET GO of the grip = ask the server for a tentacle (FREE — Zeke 23:4x).
## While it is out that hand's buttons are the TENTACLE's (_tent_mask_arb: no make/draw/fist/scoop/jet/ice; the XR Tools
## pickup off): TRIGGER held = the tip latches onto the first thing it touches (a prop: carried; the world: I SWING from it
## through tent_sling — web_sling.gd's pendulum, hand-over-hand, release fling); trigger up = fling it / let go. A FRESH grip
## held DISMISS_S = the buzz + it flows back into the pool. A power switch / freeze returns it (_tent_reset).
const TentPower := preload("res://scripts/tentacle_power.gd")
const TentRec := preload("res://scripts/pose_recognizer.gd")
var tent_hand := [TentPower.hand_new(), TentPower.hand_new()]
var tent_sling: WebSling
var tent_events: Array = []            ## tests: {ev: arm|raise|cancel|cast|dry|dismiss|grab|anchor|fling|unanchor|drop|slap, hand, t}
var test_tent_pose = null              ## tests: [[at_base, at_raised], [..]] instead of the pose check
var test_tent_aim = null               ## tests: [Vector3, Vector3] each hand's aim (the tentacle's root direction)
var _tent_rec = null
var _tent_auto_h := 0.0                ## the tallest head height seen (the auto calibration, earth's rule)
var _tent_pk_off := [false, false]     ## I switched that hand's XR Tools pickup off (only mine get switched back on)
var _tent_unanchor := [false, false]   ## the tip let go of the world: the swing lets go next movement tick

func _tev(ev: String, i: int, extra := {}) -> void:
	var d := {"ev": ev, "hand": i, "t": snappedf(_arb_t, 0.001)}; d.merge(extra)
	tent_events.append(d); if tent_events.size() > 200: tent_events.pop_front()
	_log("tent_" + ev, i, extra)

func _tents():
	return Net.powers.tentacles if Net.powers else null

## the tentacle owns this hand's buttons (out, or the server is deciding)
func _tent_busy(i: int) -> bool:
	var tc = _tents()
	return tc != null and (tc.mine(i) or tc.pending(i))

## [at_base, at_raised] per hand (one pose read per tick for both hands)
func _tent_poses() -> Array:
	if test_tent_pose != null: return test_tent_pose
	if rig == null or rig.camera == null or rig.palm_l == null or rig.palm_r == null: return [[false, false], [false, false]]
	if _tent_rec == null: _tent_rec = TentRec.new()
	var floor_y: float = rig.body.global_position.y if rig.get("body") and rig.body else 0.0
	var ec = Net.powers.earth if Net.powers else null
	if ec != null and ec.get("calib") != null and ec.calib != Vector2.ZERO: _tent_rec.calibrate(ec.calib.x, ec.calib.y)
	else:                                                          # earth's own auto rule until a T-pose: H = my standing head height, S = 0.875 H
		var h: float = rig.camera.global_position.y - floor_y
		if h > 0.8 and h > _tent_auto_h + 0.01: _tent_auto_h = h; _tent_rec.calibrate(h, h * 0.875)
	var rd: Dictionary = _tent_rec.read(rig.camera.global_transform, rig.palm_l.global_transform, rig.palm_r.global_transform, floor_y)
	var out := []
	for side in ["left", "right"]:
		out.append([_tent_rec.hand_matches(rd, TentPower.POSE_BASE, side), _tent_rec.hand_matches(rd, TentPower.POSE_RAISED, side, TentPower.RAISE_R_K)])
	return out

func _tent_aim(i: int) -> Vector3:
	if test_tent_aim != null: return (test_tent_aim[i] as Vector3).normalized()
	return -_ctrl(i).global_basis.z

func _water_tentacles(delta: float, _wc) -> void:
	var tc = _tents()
	if tc == null: return
	var poses := _tent_poses()
	for i in 2:
		var st: Dictionary = tent_hand[i]
		TentPower.set_out(st, tc.mine(i))                              # the server's word decides OUT
		var grip: bool = bool(arb.grip_on[i]); var trig: bool = bool(arb.trig_on[i])
		var blocked: bool = not _palm_ok(i) or WaterPower.ice_on(ice_hand[i]) or bool(_w_jet[i]) or bool(_w_scoop[i])
		if str(st.st) == "IDLE" and (grab_intent(i) or _trigger_taken(i)): blocked = true    # objects first (only before it arms)
		if str(st.st) == "OUT": blocked = false
		var ev: String = TentPower.hand_step(st, _arb_t, grip, trig, bool(poses[i][0]), bool(poses[i][1]), blocked)
		match ev:
			"arm": _tev("arm", i); _buzz(i, "cast_start")
			"raise": _tev("raise", i); _buzz(i, "cast_ready")
			"cancel": _tev("cancel", i)
			"cast":                                                    # FREE (Zeke 23:4x): no pool needed
				if not (tc.mine(i) or tc.pending(i)): tc.ask(i, true); _tev("cast", i); _buzz(i, "cast")
			"dismiss":
				tc.ask(i, false); _tev("dismiss", i)
				if rig and rig.has_method("haptic"): rig.haptic("L" if i == 0 else "R", float(TentPower.DISMISS_BUZZ[0]), float(TentPower.DISMISS_BUZZ[1]))
		_tent_pickup(i, tc.mine(i))
	# my chains: physics, the tip grab (TRIGGER), the slap
	if not (tc.mine(0) or tc.mine(1) or not tc.tents.is_empty()): return
	var g: Vector3 = rig.body.gravity if rig.get("body") and rig.body and rig.body.get("gravity") != null else Vector3(0, -9.8, 0)
	var trig := [bool(arb.trig_on[0]) and tc.mine(0), bool(arb.trig_on[1]) and tc.mine(1)]
	var evs: Array = tc.step_mine(delta, [_palm(0), _palm(1)], [_tent_aim(0), _tent_aim(1)], trig, g, web.exclude if web else ([] as Array[RID]))
	for e in evs:
		var i := int(e.hand)
		var ex: Dictionary = (e as Dictionary).duplicate(); ex.erase("body"); ex.erase("ev"); ex.erase("hand")
		_tev(str(e.ev), i, ex)
		match str(e.ev):
			"grab": _buzz(i, "grab")
			"anchor":
				_buzz(i, "attach")
				var chest: Vector3 = (rig.body.global_position + Vector3.UP * CHEST_H) if rig.get("body") and rig.body else _palm(i)
				var b = e.get("body")
				var bn: Node3D = b if b is Node3D else null
				var local: Vector3 = bn.global_transform.affine_inverse() * (e.at as Vector3) if bn else Vector3.ZERO
				tent_sling.exclude = web.exclude
				tent_sling.attach_existing(i, e.at, bn, local, chest)
			"fling": _buzz(i, "fling")
			"unanchor": _tent_unanchor[i] = true
			"drop": _buzz(i, "miss")
			"slap": _buzz(i, "catch")
	for i in 2:
		if tent_sling and tent_sling.is_on(i) and tc.anchor[i] == null: _tent_unanchor[i] = true   # dismissed / gone: the swing lets go

## the XR Tools pickup is OFF on a tentacle hand (its grip is the dismiss, its trigger the tip) — and back on after
func _tent_pickup(i: int, out: bool) -> void:
	var pk = _pk(i)
	if pk == null or pk.get("enabled") == null: return
	if out and not bool(_tent_pk_off[i]) and pk.enabled: pk.enabled = false; _tent_pk_off[i] = true
	elif not out and bool(_tent_pk_off[i]): pk.enabled = true; _tent_pk_off[i] = false

## a tentacle hand's buttons are hidden from every other water cast this tick (restored by _tent_unmask_arb)
func _tent_mask_arb() -> Array:
	var saved := []
	for i in 2:
		if _tent_busy(i) or str(tent_hand[i].st) in ["ARMED", "RAISED"] and bool(arb.grip_on[i]) and not bool(arb.trig_on[i]):
			saved.append([i, arb.trig_on[i], arb.grip_on[i], arb.dtap_hold[i]])
			arb.trig_on[i] = false; arb.grip_on[i] = false; arb.dtap_hold[i] = false
	return saved

func _tent_unmask_arb(saved: Array) -> void:
	for s in saved:
		var i := int(s[0])
		arb.trig_on[i] = s[1]; arb.grip_on[i] = s[2]; arb.dtap_hold[i] = s[3]

## a power switch / freeze: every tentacle of mine goes back into the pool, the swing lets go, the pickups come back
func _tent_reset() -> void:
	var tc = _tents()
	for i in 2:
		if tc and tc.mine(i): tc.ask(i, false)
		if tc and (tc.hold[i] != null or tc.anchor[i] != null): tc._let_go(i, false)
		if tent_sling and tent_sling.is_on(i): tent_sling._detach(i)
		_tent_unanchor[i] = false
		_tent_pickup(i, false)
	tent_hand = [TentPower.hand_new(), TentPower.hand_new()]

## the swing (movement): the tip on the world = a rope from my chest to it — web_sling.gd's pendulum + hand-over-hand pull
## (no powered yank: that is the web's) + its release fling. → true = drove the body this tick.
func _tent_swing(delta: float, pb: XRToolsPlayerBody) -> bool:
	if tent_sling == null: return false
	for i in 2:
		if bool(_tent_unanchor[i]):
			_tent_unanchor[i] = false
			if tent_sling.is_on(i): pb.velocity = tent_sling.release(i, pb.velocity, _palm(i)); _tev("swing_off", i)
	if not tent_sling.any(): return false
	tent_sling.exclude = [pb.get_rid()]
	var chest := pb.global_position + pb.up_player * CHEST_H
	tent_sling.set_body_point(chest)
	var v := pb.velocity
	for i in 2:
		if tent_sling.is_on(i): v = tent_sling.pull(i, _ctrl(i).global_position, _hand_vel[i].limit_length(float(T.pull_dead_mps) * 0.99), chest, v)
	var cam: Node3D = rig.camera
	var stick: Vector2 = _input_of(0).get("stick", Vector2.ZERO)
	var fwd := -cam.global_basis.z; fwd.y = 0.0; var rt := cam.global_basis.x; rt.y = 0.0
	var steer := (rt.normalized() * stick.x + fwd.normalized() * stick.y) if fwd.length() > 0.01 else Vector3.ZERO
	tent_sling.walk_speed = rig.gait_speeds().x if rig and rig.has_method("gait_speeds") else Gait.WALK_REF
	v = tent_sling.step(chest, v, delta, pb.gravity, steer, pb.on_ground)
	pb.velocity = WebSling.hull_slide(pb, v, pb.move_player(v))
	_comfort(delta, pb, true)
	return true
