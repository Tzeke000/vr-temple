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
const CHEST_H := 1.2
const FIST_GRIP := 0.75
const VIG_INNER := 0.55
const SIZE_NAMES := ["normal", "large", "extra-large"]
const HAPTIC := {"fire": [0.35, 0.025], "attach": [0.7, 0.07], "miss": [0.12, 0.03], "ball": [0.45, 0.04], "cling": [0.3, 0.05],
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
var _tsq_t := [-100.0, -100.0]      ## when this hand's trigger last crossed trig_grab going UP (the squeeze's start)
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
func _palm_ok(i: int) -> bool:
	return test_palm != null or not rig.has_method("palm_valid") or rig.palm_valid(i)

func _input_of(i: int) -> Dictionary:
	if test_input != null: return test_input[i]
	if rig.has_method("input_state"): return rig.input_state(i)
	var c := _ctrl(i)
	return {"trigger": c.get_float("trigger"), "grip": c.get_float("grip"), "stick": c.get_vector2("primary")}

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
	if rig.menu_panel and rig.menu_panel.visible: return true
	if i == 0 and str(Settings.get_value("comfort", "locomotion")) == "teleport": return true
	if i == 1 and Build.pen: return true                # (friends-1103) Build ▸ Pen on: the right trigger DRAWS (rig_xr) — not also a web
	if i == 1 and rig.pointer and is_instance_valid(rig.pointer.get("last_target")) and (rig.pointer.last_target.has_method("point_press") or rig.pointer.last_target.has_signal("pointer_event")): return true
	return false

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
		if trig >= float(T.trig_grab) and _tsq_up[i]: _tsq_t[i] = _ptime; _tsq_up[i] = false
		elif trig < float(T.trig_grab) - 0.1: _tsq_up[i] = true
		# a trigger GRAB is a fresh squeeze onto something, at reaching speed — never a fist that was already closed when
		# it arrived (a punch hits the crate, it doesn't stick to it). Grip grabs are XR Tools' own press-edge already.
		var squeeze_ok: bool = _ptime - float(_tsq_t[i]) <= float(T.tgrab_window_s) and (_hand_vel[i] as Vector3).length() <= float(T.tgrab_max_mps)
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
						var c := _ctrl(i)
						var hit := web.fire(i, space, c.global_position + (-c.global_basis.z) * MUZZLE_M, -c.global_basis.z, chest, player_body.velocity, chest)   # (10-29: the SAME muzzle as the web balls; 10-30: chest = safe_from — a hand in/under the floor still hits it)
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
						web.set_reel_mps(i, T.reel_rate(sy))      # ★ analog reel (spec §4)
			"SPENT":
				if trig < float(T.trig_off): state[i] = "FREE"
		# ---------------- THUMBSTICK CLICK (tie off / dissolve / untie)
		var click: bool = bool(st.get("stick_click", false))
		if click and not _click_was[i]: _on_click(i, chest)
		_click_was[i] = click
		# ---------------- left Y double tap (material); the right B comes from rig_xr (by_press) — it owns "sit"
		var by: bool = bool(st.get("by", false))
		if i == 0 and by and not _by_was[i]: by_press(0)
		if i == 1 and test_input != null and by and not _by_was[i]: by_press(1)
		_by_was[i] = by
		# ---------------- GRIP
		var grip: float = float(st.get("grip", 0.0))
		if not _grip_on[i] and grip >= float(T.grip_on):
			_grip_on[i] = true
			_on_grip(i, player_body, chest)
		elif _grip_on[i] and grip < float(T.grip_off):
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
func by_press(i: int) -> bool:
	if not _powered(): return false
	var now := Time.get_ticks_msec() / 1000.0
	if _by_n[i] > 0 and now - float(_by_t[i]) > float(T.double_tap_s): _by_n[i] = 0
	_by_n[i] += 1; _by_t[i] = now
	return true

func _by_resolve(player_body: XRToolsPlayerBody) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for i in 2:
		if _by_n[i] == 0 or now - float(_by_t[i]) <= float(T.double_tap_s): continue
		var n: int = _by_n[i]; _by_n[i] = 0
		if n == 1 and _powered() and not _holding_object(i):
			_fire_ball(i, player_body)
		if n == 2 and _powered():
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
func _fire_ball(i: int, player_body: XRToolsPlayerBody) -> void:
	var c := _ctrl(i)
	var dir: Vector3 = -c.global_basis.z                         # wrist-forward, no aim assist (spec §5)
	var v: Vector3 = Net.powers.glue.fire_ball(c.global_position + dir * MUZZLE_M, dir, player_body.velocity, player_body, ball_size[i], ball_mat[i])
	_log("ball", i, {"from": _v(c.global_position), "v": _v(v), "size": SIZE_NAMES[ball_size[i]], "mat": ball_mat[i]}); _buzz(i, "ball")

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
	_xr_jump_enabled(false)                                       # A is ALWAYS mine (Zeke 10-26): tap = jump, hold = a bigger jump
	if power == "flight":                                         # … and with flight, A again IN THE AIR = fly
		if _flight(delta, player_body): return true
		if _abilities(delta, player_body, false):
			_comfort(delta, player_body, true); return true
		return false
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
	web.walk_speed = float(Settings.get_value("comfort", "move_speed"))
	v = web.step(chest, v, delta, player_body.gravity, steer, player_body.on_ground)
	player_body.velocity = player_body.move_player(v)
	_comfort(delta, player_body, true)
	return true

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

func _flight(delta: float, player_body: XRToolsPlayerBody) -> bool:
	if web.any():
		for h in web.webs.size():
			if web.is_on(h) and not (h < 2 and _src[h] == "grip"): player_body.velocity = web.release(h, player_body.velocity)
	var ax: bool = bool(_input_of(1).get("ax", false))          # JUMP button = right A (Zeke 10-26, final)
	if ax and not _ax_was:                                         # (on the ground A is the jump — _abilities, tap/hold)
		if fly.flying:                                             # flying: A twice = stop
			if fly.tap(Time.get_ticks_msec() / 1000.0, player_body.on_ground): _log("flight", -1, {"on": fly.flying})
		elif not player_body.on_ground:                            # in the air: A = take off (Zeke 10-26: "jump again in mid air")
			fly.flying = true; _jump_down = false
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
		if want < vg.radius: vg.set_radius(want); vg.fade_delay = 0.4
	elif _vig_saved >= 0.0:
		vg.auto_velocity_limit = _vig_saved; _vig_saved = -1.0

func _process(delta: float) -> void:
	if web and rig: web.draw([_ctrl(0).global_position, _ctrl(1).global_position, rig.camera.global_position + Vector3(0, -0.45, 0)], delta)

# ---------------------------------------------------------------- XR test probe (only with env IRIS_XR_PROBE)
static func _v(p) -> Array:
	if p == null: return []
	return [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]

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
			"holding": _holding_object(i), "held": held, "cling": _cling[i] != null, "cling_kind": _cling_kind[i], "hand": _v(_ctrl(i).global_position),
			"palm": _v(_palm(i)), "hvel": _v(_hand_vel[i]), "fwd": _v(-_ctrl(i).global_basis.z), "size": ball_size[i], "mat": ball_mat[i],
			"reel": snappedf(float(web.webs[i]["reel"]), 0.01) if web.is_on(i) else 0.0, "damage": snappedf(float(web.webs[i].get("damage", 0.0)), 0.001) if web.is_on(i) else 0.0,
			"low": snappedf(float(web.drawn_low[i]), 0.001) if web.is_on(i) and is_finite(float(web.drawn_low[i])) else null,
			"normal": _v(web.webs[i].get("normal", Vector3.ZERO)) if web.is_on(i) else null})
	var climbing := false
	for p in pb._movement_providers: if p is XRToolsMovementClimb and p.is_active: climbing = true
	var gun = Props._props.get("train_laser")
	_probe.store_line(JSON.stringify({"ev": "web", "t": snappedf(Time.get_ticks_msec() / 1000.0, 0.001), "power": Net.powers.mine(),
		"body": {"pos": _v(pb.global_position), "vel": _v(pb.velocity), "on_ground": pb.on_ground}, "climbing": climbing,
		"flying": fly.flying, "hands": hs, "fades": web.fading_count(), "balls": Net.powers.glue.balls.size(), "blobs": Net.powers.glue.describe(),
		"strands": Net.powers.strands.describe(), "ground_dissolved": int(web.stats.get("ground_dissolved", 0)), "snaps": int(web.stats.get("snaps", 0)), "torso": web.is_on(web.TORSO), "wallrun": wallrun, "wall_jumps": _wall_jumps, "jump_down": _jump_down, "last_impact": snappedf(float(Net.powers.glue.stats.get("last_impact", 0.0)), 0.001),
		"yaw": snappedf(rig.global_rotation.y, 0.0001), "origin": _v(rig.global_position), "head": _v(rig.camera.global_position),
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
				pb.teleport(Transform3D(b, Vector3(p[0], p[1], p[2])))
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
					var vv: Array = c.get("vel", [0, 0, 0]); pr.linear_velocity = Vector3(vv[0], vv[1], vv[2]); pr.angular_velocity = Vector3.ZERO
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
			"mark": _log("mark", -1, {"name": str(c.get("name", ""))})
		_log("ack", -1, {"cmd": str(c.get("cmd", ""))})
