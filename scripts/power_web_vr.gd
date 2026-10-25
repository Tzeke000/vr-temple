extends XRToolsMovementProvider
## VR SUPERPOWER CONTROLS (powers, 10-25 — Zeke's second pass) — an XR Tools movement provider on the VR rig (world.gd
## attaches it as a child of the XROrigin; rig_xr.refresh_movement_providers() picks it up). Physics: web_sling.gd
## (strands), web_glue.gd (web balls + glue), flight.gd. Same rules on both hands.
##
##  ★ GRAB WINS. A hand that's holding something, or has anything grabbable in reach (a prop, a climbing hold, a bow
##    string, someone's antenna, a slime, Iris), never shoots a web or a web ball — grip grabs it as always, and a
##    TRIGGER squeeze grabs it too (let go of the trigger = let go of it). A trigger on a menu panel still clicks it.
##  WEB SLINGING
##    TRIGGER fully pressed      shoot a strand from that hand where it points (aim assist) — a short buzz as it leaves
##    …still held when it lands  it sticks (a firmer buzz) — hold to swing. Let go before it lands = it never catches.
##    PULL the hand back         the strand is in your hand: pulling it back shortens it, and HOW HARD you yank sets how
##                               hard you're flung along it (a web on a light PROP brings the prop to you instead — keep
##                               the trigger down and you catch it). Bigger yank = bigger buzz.
##    let go of the TRIGGER      the strand comes off and dissipates
##    GRIP twice, quickly        throw a BALL of web (sticks things together / to walls / the ground for ~2 min)
##    GRIP on any surface        cling to it — climb walls hand over hand (only with the web power, nothing grabbable near)
##    LEFT STICK                 pump / steer gently while swinging
##  FLIGHT
##    A, then A again in the air take off (A twice more = stop; touching down lands you)
##    make a FIST + punch out    fly that way — how far you reach = how fast; both fists out = boost; open hands = hover
##    LEFT STICK                 gentle drift where you look
## Not while the menu is open; in TELEPORT locomotion the left trigger stays the teleport.
## COMFORT: the XR Tools vignette closes fully at 10 m/s (it would sit shut all swing) — while webbed/flying it's driven by
## ACCELERATION beyond 1 g instead (research §2.7); the camera never rolls or turns by itself. Settings ▸ Comfort ▸ Web
## style "pull" = no pendulum, the web reels you to it.
const WebSling := preload("res://scripts/web_sling.gd")
const FlightPower := preload("res://scripts/flight.gd")
const CHEST_H := 1.2
const TRIG_FIRE := 0.95             ## "trigger fully pressed" (Zeke) — the analog value; Touch triggers read 1.0 at the stop
const TRIG_REARM := 0.5             ## …and it must come back below this before the next shot (a resting finger can't spam)
const TRIG_OFF := 0.35              ## below this = let go
const TRIG_GRAB := 0.7              ## a trigger squeeze with something grabbable in reach grabs it
const GRIP_ON := 0.8
const GRIP_OFF := 0.5
const DOUBLE_TAP := 0.4             ## s between the two grip presses of a web ball
const GRAB_GUARD := 0.16            ## m — anything grabbable this close to the palm = you're grabbing, not webbing
const CLING_R := 0.13               ## m — palm this close to a solid surface: grip clings to it
const CATCH_R := 0.4                ## m — a prop reeled in on a web this close to the palm (trigger down) = caught
const FIST_GRIP := 0.75
const VIG_INNER := 0.55
const BALL_UP := 1.5                ## m/s — a web ball leaves a touch upward of where the hand points (an underarm toss)
const HAPTIC := {"fire": [0.35, 0.025], "attach": [0.7, 0.07], "miss": [0.12, 0.03], "ball": [0.45, 0.04], "cling": [0.3, 0.05],
	"grab": [0.25, 0.04], "catch": [0.6, 0.08], "snap": [1.0, 0.15], "thrust": [0.2, 0.05]}

@export var order: int = 60         ## after turn (5) / direct (10) / climb (15) / jump (20): snap turn still works mid-swing
var rig: Node                       ## rig_xr.gd
var web: WebSling
var fly = FlightPower.new()
var test_input = null               ## tests: [{trigger, grip, stick, ax, trigger_click}, {…}] instead of the controllers
var test_palm = null                ## tests: [Vector3, Vector3] palm positions instead of the rig's palm poses
var _state := ["idle", "idle"]      ## per hand: idle | web (a strand of mine, fired/stuck) | grab (trigger-grab) | spent
var _armed := [true, true]
var _grip_on := [false, false]
var _grip_t := [-10.0, -10.0]
var _cling := [null, null]
var _prev_hand := [Vector3.INF, Vector3.INF]
var _hand_vel := [Vector3.ZERO, Vector3.ZERO]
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
		_log("attach", h, {"at": _v(at)}); _buzz(h, "attach")
		var b = web.anchor_body(h)
		Net.powers.web_event(h, true, at, b))
	web.detached.connect(func(h): _log("detach", h); Net.powers.web_event(h, false, Vector3.ZERO))
	web.fired.connect(func(h, from, to, will_hit): _log("fire", h, {"to": _v(to), "will_hit": will_hit}); Net.powers.web_fire(h, from, to))
	web.snapped.connect(func(h): _log("snap", h); _buzz(h, "snap"))
	web.flung.connect(func(h, spd): _log("fling", h, {"speed": snappedf(spd, 0.01)}))
	if rig: web.player_kg = Strength.body_kg(rig)
	_probe_path = OS.get_environment("IRIS_XR_PROBE")
	if _probe_path != "":
		_probe = FileAccess.open(_probe_path + ".web", FileAccess.WRITE)
		if FileAccess.file_exists(_probe_path + ".web.cmd"): _cmd_ofs = FileAccess.get_file_as_string(_probe_path + ".web.cmd").length()   # never replay an old run

func _buzz(h: int, kind: String, scale := 1.0) -> void:
	var hp: Array = HAPTIC.get(kind, [0.3, 0.03])
	_log("buzz", h, {"kind": kind, "amp": snappedf(float(hp[0]) * scale, 0.01), "secs": hp[1]})
	if rig and rig.has_method("haptic"): rig.haptic("L" if h == 0 else "R", clamp(float(hp[0]) * scale, 0.0, 1.0), float(hp[1]))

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

func _input_of(i: int) -> Dictionary:
	if test_input != null: return test_input[i]
	if rig.has_method("input_state"): return rig.input_state(i)
	var c := _ctrl(i)
	return {"trigger": c.get_float("trigger"), "grip": c.get_float("grip"), "stick": c.get_vector2("primary")}

func _pk(i: int):
	return rig._pickup(i) if rig.has_method("_pickup") else null

## the hand holds something (a prop, a climbing hold, a wall I'm clinging to)
func _holding(i: int) -> bool:
	var pk = _pk(i)
	return pk != null and is_instance_valid(pk.picked_up_object)

## something XR Tools could pick up in this hand's reach → that node (else null)
func _grab_target(i: int):
	var pk = _pk(i)
	if pk:
		var g = pk._get_closest_grab()
		if g != null and is_instance_valid(g): return g
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = GRAB_GUARD
	q.shape = sp; q.transform = Transform3D(Basis(), _palm(i)); q.collision_mask = Layers.PROPS | Layers.HELD | Layers.CLIMBABLE
	q.collide_with_areas = false
	var best = null; var bd := INF
	for r in rig.get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c = r.collider
		if c == null or not c.has_method("pick_up"): continue
		if c.has_method("can_pick_up") and pk and not c.can_pick_up(pk): continue
		var d: float = (c as Node3D).global_position.distance_to(_palm(i))
		if d < bd: bd = d; best = c
	return best

## the rig's own grab targets (rig_xr.gd _on_button grip chain): a bow in the other hand, the quiver, a slime, someone's
## antenna/tail, Iris — any of these near the hand = it's a grab, not a web
func _rig_target_near(i: int) -> bool:
	var palm := _palm(i)
	var other: XRController3D = rig.right if i == 0 else rig.left
	for bw in get_tree().get_nodes_in_group("bow"):
		if bw.has_method("is_picked_up") and bw.is_picked_up() and bw.get_picked_up_by_controller() == other: return true
	for s in get_tree().get_nodes_in_group("slime"):
		if s.has_method("near") and s.near(palm, 0.08): return true
	for id in Net._remotes:
		var b = Net._remotes[id].body
		if b == null or b.get("springs") == null or not b.visible: continue
		for gp in b.springs.grab_points():
			if palm.distance_to(gp[1]) < 0.12: return true
	var ir = Net.iris_remote()
	if ir != null and palm.distance_to(ir._head.global_position) < 0.36: return true
	var head: Transform3D = rig.camera.global_transform
	if palm.distance_to(head * Vector3(0.12 if i == 1 else -0.12, -0.12, 0.2)) < 0.25 and not get_tree().get_nodes_in_group("arrow_item").is_empty(): return true
	return false

## this hand's trigger belongs to something else right now (menu, a panel it points at, teleport)
func _trigger_taken(i: int) -> bool:
	if rig.menu_panel and rig.menu_panel.visible: return true
	if i == 0 and str(Settings.get_value("comfort", "locomotion")) == "teleport": return true
	if i == 1 and rig.pointer and is_instance_valid(rig.pointer.get("last_target")) and (rig.pointer.last_target.has_method("point_press") or rig.pointer.last_target.has_signal("pointer_event")): return true
	return false

## grab intent: holding, or anything grabbable in reach (rule 1 — "if I'm trying to GRAB something I don't sling webs")
func grab_intent(i: int) -> bool:
	return _holding(i) or _grab_target(i) != null or _rig_target_near(i)

## drop every web now (a gate teleport, a power change) — no fling
func drop_all() -> void:
	if web:
		for h in 2:
			web.shots[h] = null
			if web.is_on(h): web._detach(h)
	_state = ["idle", "idle"]

# ---------------------------------------------------------------- input (every step, before any movement)
func physics_pre_movement(delta: float, player_body: XRToolsPlayerBody) -> void:
	if web == null or rig == null: return
	web.exclude = [player_body.get_rid()]
	_probe_cmds(player_body)
	var power: String = Net.powers.mine()
	var chest := player_body.global_position + player_body.up_player * CHEST_H
	web.set_body_point(chest)
	for i in 2: _hand_vel[i] = rig.global_basis * _track_hand(i)      # the hands' velocity relative to MY body
	for i in 2:
		if _cling[i] != null and (_pk(i) == null or _pk(i).picked_up_object != _cling[i]):
			if is_instance_valid(_cling[i]): _cling[i].queue_free()
			_cling[i] = null; _log("unclinged", i)
	if power != "web":
		if web.any() or web.is_flying(0) or web.is_flying(1):
			player_body.velocity = web.release_all(player_body.velocity)
		_state = ["idle", "idle"]
		_web_probe(player_body)
		return
	web.pull_mode = str(Settings.get_value("comfort", "web_mode")) == "pull"
	var space := player_body.get_world_3d().direct_space_state
	for i in 2:
		var st := _input_of(i)
		var trig: float = float(st.get("trigger", 0.0))
		var full: bool = trig >= TRIG_FIRE          # (NOT the runtime's trigger_click: SteamVR/Monado click Touch at ~0.75 — measured)
		if trig < TRIG_REARM: _armed[i] = true
		var taken := _trigger_taken(i)
		match _state[i]:
			"idle":
				if trig >= TRIG_GRAB and _armed[i] and not taken and not _holding(i):
					var g = _grab_target(i)
					if g != null:                                  # ★ grab wins: the trigger grabs it
						_armed[i] = false
						var pk = _pk(i)
						if pk:
							if not pk._object_in_grab_area.has(g): pk._object_in_grab_area.append(g)
							pk._pick_up_object(g)
						_state[i] = "grab"; _log("tgrab", i, {"what": str(g.get("prop_id")) if g.get("prop_id") != null else str(g.name)}); _buzz(i, "grab")
					elif _rig_target_near(i):
						_armed[i] = false; _log("grab_near", i)     # the rig's own grab (bow string, slime …): no web
					elif full:
						_armed[i] = false
						_state[i] = "web"
						var c := _ctrl(i)
						var hit := web.fire(i, space, c.global_position, -c.global_basis.z, chest, player_body.velocity)
						_buzz(i, "fire")
						if hit.is_empty(): _log("miss", i)
				elif trig >= TRIG_GRAB and _armed[i] and _holding(i):
					_armed[i] = false; _log("held_no_web", i)     # a held thing's trigger is ITS trigger (a gun) — no web
			"web":
				web.hold(i, trig >= TRIG_OFF)
				if trig < TRIG_OFF:
					if web.is_on(i): player_body.velocity = web.release(i, player_body.velocity)
					_state[i] = "idle"
				elif not web.is_on(i) and not web.is_flying(i):
					_state[i] = "spent"                            # it missed / snapped: wait for the trigger to come up
				elif web.is_on(i):
					var b = web.anchor_body(i)                         # reeled a prop all the way in: catch it
					if b is RigidBody3D and is_instance_valid(b) and not b.freeze and b.global_position.distance_to(_palm(i)) < CATCH_R and _pk(i):
						web._detach(i)
						var pk = _pk(i)
						if not pk._object_in_grab_area.has(b): pk._object_in_grab_area.append(b)
						pk._pick_up_object(b)
						_state[i] = "grab"; _log("catch", i, {"what": str(b.get("prop_id"))}); _buzz(i, "catch")
			"spent":
				if trig < TRIG_OFF: _state[i] = "idle"
			"grab":
				if trig < TRIG_OFF:
					var pk = _pk(i)
					if pk and is_instance_valid(pk.picked_up_object) and not _grip_on[i]: pk.drop_object()
					_state[i] = "idle"; _log("tgrab_release", i)
		# GRIP: cling to a surface, or two quick presses = a web ball (only when the grip isn't grabbing anything)
		var grip: float = float(st.get("grip", 0.0))
		if not _grip_on[i] and grip >= GRIP_ON:
			_grip_on[i] = true
			_on_grip(i, player_body)
		elif _grip_on[i] and grip < GRIP_OFF:
			_grip_on[i] = false
			if _cling[i] != null and _pk(i) and _pk(i).picked_up_object == _cling[i]: _pk(i).drop_object()   # off the wall
	var hands := [_ctrl(0).global_position, _ctrl(1).global_position]
	web.step_shots(delta, hands, chest)
	_web_probe(player_body)

## HAND VELOCITY relative to the rig, over a ~45 ms window of REAL pose changes: physics (90 Hz) runs faster than poses
## arrive (one per rendered frame) ⇒ a per-tick difference reads 0, 0, then a spike — a pull would read 2–3× too hard
## (measured in the XR sim: a 1.5 m/s pull flung like 3.5). Samples are kept only when the pose actually changed.
const VEL_WINDOW_US := 45000
var _hist := [[], []]
func _track_hand(i: int) -> Vector3:
	var hp: Vector3 = rig.global_transform.affine_inverse() * _ctrl(i).global_position
	var now := Time.get_ticks_usec()
	var h: Array = _hist[i]
	if h.is_empty() or (h.back()[1] as Vector3).distance_squared_to(hp) > 1e-12: h.append([now, hp])
	while h.size() > 2 and now - int(h[1][0]) > VEL_WINDOW_US: h.pop_front()
	if h.size() < 2 or now - int(h.back()[0]) > 150000: return Vector3.ZERO      # (not moving / no new pose for a while)
	var dt := float(int(h.back()[0]) - int(h[0][0])) / 1e6
	return ((h.back()[1] as Vector3) - (h[0][1] as Vector3)) / dt if dt > 0.004 else Vector3.ZERO

func _on_grip(i: int, player_body: XRToolsPlayerBody) -> void:
	if rig.menu_panel and rig.menu_panel.visible: return
	if grab_intent(i): _log("grip_grab", i); return               # XR Tools / the rig grab it
	if _try_cling(i): return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_grip_t[i]) < DOUBLE_TAP:
		_grip_t[i] = -10.0
		var c := _ctrl(i)
		var v: Vector3 = -c.global_basis.z * Net.powers.glue.BALL_SPEED + Vector3.UP * BALL_UP + player_body.velocity
		Net.powers.glue.fire_ball(c.global_position - c.global_basis.z * 0.08, v, player_body)
		_log("ball", i, {"from": _v(c.global_position), "v": _v(v)}); _buzz(i, "ball")
	else:
		_grip_t[i] = now; _log("grip_tap", i)

## WALL CLING: a temporary XR Tools climbing hold where the palm meets the surface ⇒ movement_climb does the rest
func _try_cling(i: int) -> bool:
	var palm := _palm(i)
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = CLING_R
	q.shape = sp; q.transform = Transform3D(Basis(), palm); q.collision_mask = Layers.WORLD
	var info: Dictionary = rig.get_world_3d().direct_space_state.get_rest_info(q)
	if info.is_empty(): return false
	var col = instance_from_id(int(info.collider_id))
	if col == null or not (col is StaticBody3D or col is CSGShape3D) or WebSling.is_person(col): return false
	var pk = _pk(i)
	if pk == null: return false
	var cl := Node3D.new(); cl.set_script(load("res://addons/godot-xr-tools/objects/climbable.gd")); cl.name = "WebCling%d" % i
	(col as Node3D).add_child(cl)
	cl.global_position = info.point
	pk._pick_up_object(cl)
	if pk.picked_up_object != cl: cl.queue_free(); return false
	var gh = cl.get_grab_handle(pk)                          # the hold sits where the CONTROLLER is (movement_climb measures
	if gh: gh.global_position = _ctrl(i).global_position     # from it) — not the collision hand, which may lag (a 1.5 m jump, measured)
	_cling[i] = cl
	_log("cling", i, {"at": _v(info.point), "on": str(col.name)}); _buzz(i, "cling")
	return true

# ---------------------------------------------------------------- movement
func physics_movement(delta: float, player_body: XRToolsPlayerBody, _disabled: bool):
	if web == null or rig == null: return false
	var power: String = Net.powers.mine()
	if power == "flight": return _flight(delta, player_body)
	fly.flying = false
	if power != "web" or not web.any():
		_comfort(delta, player_body, false)
		return false
	var chest := player_body.global_position + player_body.up_player * CHEST_H
	var v := player_body.velocity
	for i in 2:                                                   # the hand on the rope: hand-over-hand + the pull-fling
		if web.is_on(i): v = web.pull(i, _ctrl(i).global_position, _hand_vel[i], chest, v)
	# steer / pump with the left stick, relative to where I look (flattened)
	var stick: Vector2 = _input_of(0).get("stick", Vector2.ZERO)
	var cam: Node3D = rig.camera
	var fwd := -cam.global_basis.z; fwd.y = 0.0; var rt := cam.global_basis.x; rt.y = 0.0
	var steer := (rt.normalized() * stick.x + fwd.normalized() * stick.y) if fwd.length() > 0.01 else Vector3.ZERO
	v = web.step(chest, v, delta, player_body.gravity, steer, player_body.on_ground)
	player_body.velocity = player_body.move_player(v)
	_comfort(delta, player_body, true)
	return true

func _flight(delta: float, player_body: XRToolsPlayerBody) -> bool:
	if web.any(): player_body.velocity = web.release_all(player_body.velocity)
	var ax: bool = bool(_input_of(1).get("ax", false))
	if ax and not _ax_was:                                         # (the first press is XR Tools' jump)
		if fly.tap(Time.get_ticks_msec() / 1000.0, player_body.on_ground): _log("flight", -1, {"on": fly.flying})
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
		fists[i] = not menu and float(_input_of(i).get("grip", 0.0)) >= FIST_GRIP and not grab_intent(i)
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
		if _vig_saved < 0.0: _vig_saved = vg.auto_velocity_limit; vg.auto_velocity_limit = 0.0      # off: speed alone won't shut it
		var extra: float = max((acc - player_body.gravity).length() - 9.8, 0.0)
		var want: float = 1.0 - clamp(extra / 20.0, 0.0, 1.0) * (1.0 - VIG_INNER)
		if want < vg.radius: vg.set_radius(want); vg.fade_delay = 0.4
	elif _vig_saved >= 0.0:
		vg.auto_velocity_limit = _vig_saved; _vig_saved = -1.0

func _process(delta: float) -> void:
	if web and rig: web.draw([_ctrl(0).global_position, _ctrl(1).global_position], delta)

# ---------------------------------------------------------------- XR test probe (only with env IRIS_XR_PROBE)
static func _v(p: Vector3) -> Array: return [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]

func _web_probe(pb: XRToolsPlayerBody) -> void:
	if _probe == null: return
	_probe_n += 1
	if _probe_n % 3 != 0: return
	var hs := []
	for i in 2:
		var st := _input_of(i)
		hs.append({"state": _state[i], "on": web.is_on(i), "flying": web.is_flying(i), "anchor": _v(web.anchor(i)) if web.is_on(i) else null,
			"len": snappedf(web.rope_len(i), 0.001), "trig": snappedf(float(st.get("trigger", 0.0)), 0.01), "grip": snappedf(float(st.get("grip", 0.0)), 0.01),
			"holding": _holding(i), "held": str(_pk(i).picked_up_object.get("prop_id")) if _holding(i) and _pk(i).picked_up_object.get("prop_id") != null else "",
			"cling": _cling[i] != null, "hand": _v(_ctrl(i).global_position), "palm": _v(_palm(i)), "hvel": _v(_hand_vel[i]),
			"fwd": _v(-_ctrl(i).global_basis.z), "up": _v(_ctrl(i).global_basis.y)})
	var climbing := false
	for p in pb._movement_providers: if p is XRToolsMovementClimb and p.is_active: climbing = true
	_probe.store_line(JSON.stringify({"ev": "web", "t": snappedf(Time.get_ticks_msec() / 1000.0, 0.001), "power": Net.powers.mine(),
		"body": {"pos": _v(pb.global_position), "vel": _v(pb.velocity), "on_ground": pb.on_ground}, "climbing": climbing,
		"flying": fly.flying, "hands": hs, "fades": web.fading_count(), "balls": Net.powers.glue.balls.size(), "blobs": Net.powers.glue.describe(),
		"yaw": snappedf(rig.global_rotation.y, 0.0001), "origin": _v(rig.global_position), "head": _v(rig.camera.global_position),
		"car": _v(Props._props["city_car"].global_position) if Props._props.has("city_car") else null, "xt": _xt_props()}))
	_probe.flush()

func _xt_props() -> Dictionary:
	var o := {}
	for id in Props._props:
		if str(id).begins_with("xt_"):
			var p = Props._props[id]
			o[id] = {"at": _v(p.global_position), "frozen": p.freeze, "held": p.is_picked_up(), "d_palm_r": snappedf(p.global_position.distance_to(_palm(1)), 0.001)}
	return o

## commands for the XR suite (file <probe>.web.cmd, one JSON per line):
##   {"cmd":"body","pos":[x,y,z],"vel":[x,y,z],"yaw":rad}   put my PlayerBody there (+ velocity, facing)
##   {"cmd":"prop","id":"t1","at":[x,y,z],"size":[x,y,z],"mat":"wood"}  a test crate (registered with Props)
##   {"cmd":"prop_to","id":"t1","at":[x,y,z]}                        move one (stopped)
##   {"cmd":"blob","prop":"t1","at":[..],"n":[..]}                   a web blob straight onto a prop (glue tests)
##   {"cmd":"mark","name":"x"}
func _probe_cmds(pb: XRToolsPlayerBody) -> void:
	if _probe == null: return
	var cp := _probe_path + ".web.cmd"
	if not FileAccess.file_exists(cp): return
	var txt := FileAccess.get_file_as_string(cp)
	if txt.length() < _cmd_ofs: _cmd_ofs = 0                  # (the suite started a new command file)
	if txt.length() <= _cmd_ofs: return
	var new := txt.substr(_cmd_ofs); var nl := new.rfind("\n")
	if nl < 0: return
	_cmd_ofs += nl + 1
	for ln in new.substr(0, nl).split("\n", false):
		var c = JSON.parse_string(ln)
		if typeof(c) != TYPE_DICTIONARY: continue
		match str(c.get("cmd", "")):
			"body":
				drop_all()                                        # (a teleport drops webs, like the gates)
				var p: Array = c.pos
				var b := Basis(Vector3.UP, float(c.get("yaw", rig.global_rotation.y)))
				pb.teleport(Transform3D(b, Vector3(p[0], p[1], p[2])))
				var vv: Array = c.get("vel", [0, 0, 0]); pb.velocity = Vector3(vv[0], vv[1], vv[2])
			"prop":
				var pr := RigidBody3D.new(); pr.set_script(load("res://scripts/prop.gd"))
				pr.prop_id = str(c.id); pr.material_name = str(c.get("mat", "wood"))
				var sz: Array = c.get("size", [0.2, 0.2, 0.2]); pr.size = Vector3(sz[0], sz[1], sz[2])
				var at: Array = c.at; pr.position = Vector3(at[0], at[1], at[2])
				Net.world.add_child(pr); Props.register(pr)
			"prop_to":
				var pr = Props._props.get(str(c.id))
				if pr:
					var at: Array = c.at; pr.global_position = Vector3(at[0], at[1], at[2]); pr.linear_velocity = Vector3.ZERO; pr.angular_velocity = Vector3.ZERO
			"blob":
				var pr = Props._props.get(str(c.prop))
				if pr:
					var at: Array = c.at; var n: Array = c.n
					Net.powers.glue.add_blob(pr, Vector3(at[0], at[1], at[2]), Vector3(n[0], n[1], n[2]))
			"mark": _log("mark", -1, {"name": str(c.get("name", ""))})
		_log("ack", -1, {"cmd": str(c.get("cmd", ""))})
