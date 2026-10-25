extends XRToolsMovementProvider
## VR WEB SLINGING (powers, 10-25) — an XR Tools movement provider on the VR rig (world.gd attaches it as a child of the
## XROrigin; rig_xr.gd re-collects providers when one joins). The physics is web_sling.gd (same as desktop).
## CONTROLS (research §5.3 — Spider-Man: Far From Home VR / Project Demigod):
##   TRIGGER (per hand)  pull = shoot a web from that hand along where the controller points (aim assist finds the
##                       best anchor in a cone if you just miss); keep it held = swing; let go = release + fling
##   GRIP while webbed   reel in (how hard you squeeze = how fast)
##   YANK the hand back  (toward you, along the web) = a quick zip
##   LEFT STICK          pump / steer gently while swinging
## Both hands work independently (alternate webs). Not while that hand holds something or the menu is open; in
## TELEPORT locomotion the left trigger stays the teleport (web from the right hand).
## COMFORT: the XR Tools vignette closes fully at 10 m/s (it would sit shut all swing) — while webbed (and for the fling
## after) it's driven by ACCELERATION beyond 1 g instead (research §2.7); the camera never rolls or turns by itself.
## Settings ▸ Comfort ▸ Web style "pull" = no pendulum, the web reels you to it (the beginner mode).
## FLIGHT (the other power, flight.gd) lives here too: jump (A), then A again in the air = fly; each TRIGGER thrusts you
## where that hand points (both full = boost), let go = hover; A twice quickly = stop flying; touching down = landed.
const WebSling := preload("res://scripts/web_sling.gd")
const CHEST_H := 1.2
const TRIG_ON := 0.7
const TRIG_OFF := 0.35
const YANK_MPS := 2.5               ## hand speed back along the web that counts as a yank
const VIG_INNER := 0.55             ## the narrowest the swing vignette gets (radius)

@export var order: int = 60         ## after turn (5) / direct (10) / climb (15) / jump (20): snap turn still works mid-swing
var rig: Node                       ## rig_xr.gd
var web: WebSling
var _held := [false, false]
var _yank_cd := [0.0, 0.0]
var _prev_hand := [Vector3.INF, Vector3.INF]
var _v_prev := Vector3.ZERO
var _vig_saved := -1.0
var _flying_t := 0.0
var test_input = null               ## tests: [{trigger, grip, stick, ax}, {…}] instead of the controllers
const FlightPower := preload("res://scripts/flight.gd")
var fly = FlightPower.new()
var _ax_was := false

func _init() -> void:
	add_to_group("movement_providers")

func _ready() -> void:
	super()
	web = WebSling.new(); web.name = "WebSling"; web.rig = rig; add_child(web)
	web.attached.connect(func(h, at):
		Net.powers.web_event(h, true, at); _buzz(h, 0.5, 0.06))
	web.detached.connect(func(h): Net.powers.web_event(h, false, Vector3.ZERO))

func _buzz(h: int, amp: float, secs: float) -> void:
	if rig and rig.has_method("haptic"): rig.haptic("L" if h == 0 else "R", amp, secs)

func _ctrl(i: int) -> XRController3D:
	return rig.left if i == 0 else rig.right

func _input_of(i: int) -> Dictionary:
	if test_input != null: return test_input[i]
	if rig.has_method("input_state"): return rig.input_state(i)
	var c := _ctrl(i)
	return {"trigger": c.get_float("trigger"), "grip": c.get_float("grip"), "stick": c.get_vector2("primary")}

func _hand_busy(i: int) -> bool:
	if rig.menu_panel and rig.menu_panel.visible: return true
	var pk = rig._pickup(i) if rig.has_method("_pickup") else null
	if pk and is_instance_valid(pk.picked_up_object): return true
	if i == 0 and str(Settings.get_value("comfort", "locomotion")) == "teleport": return true
	if i == 1 and rig.pointer and is_instance_valid(rig.pointer.get("last_target")) and (rig.pointer.last_target.has_method("point_press") or rig.pointer.last_target.has_signal("pointer_event")): return true   # pointing at a panel: that trigger clicks it
	return false

## drop every web now (a gate teleport, a power change) — no fling
func drop_all() -> void:
	if web: for h in 2: if web.is_on(h): web.webs[h] = null; web.detached.emit(h)
	_held = [false, false]

func physics_movement(delta: float, player_body: XRToolsPlayerBody, _disabled: bool):
	if web == null or rig == null: return false
	web.exclude = [player_body.get_rid()]
	if Net.powers.mine() == "flight": return _flight(delta, player_body)
	fly.flying = false
	if Net.powers.mine() != "web":
		if web.any(): player_body.velocity = web.release_all(player_body.velocity)
		_comfort(delta, player_body, false)
		return false
	web.pull_mode = str(Settings.get_value("comfort", "web_mode")) == "pull"
	var chest := player_body.global_position + player_body.up_player * CHEST_H
	var space := player_body.get_world_3d().direct_space_state
	for i in 2:
		_yank_cd[i] = max(_yank_cd[i] - delta, 0.0)
		var st := _input_of(i)
		var trig: float = float(st.get("trigger", 0.0))
		var c := _ctrl(i)
		if not _held[i] and trig > TRIG_ON and not _hand_busy(i):
			_held[i] = true
			var hit := web.shoot(i, space, c.global_position, -c.global_basis.z, chest, player_body.velocity)
			if hit.is_empty(): _buzz(i, 0.12, 0.03)                       # a tick: nothing to stick to
		elif _held[i] and trig < TRIG_OFF:
			_held[i] = false
			if web.is_on(i): player_body.velocity = web.release(i, player_body.velocity)
		if web.is_on(i):
			web.set_reel(i, clamp((float(st.get("grip", 0.0)) - 0.25) / 0.6, 0.0, 1.0))
			# YANK: the hand (relative to me) moving back along the web fast ⇒ zip
			var hp: Vector3 = rig.global_transform.affine_inverse() * c.global_position
			if _prev_hand[i] != Vector3.INF and delta > 0.0 and _yank_cd[i] <= 0.0:
				var hv: Vector3 = rig.global_basis * ((hp - _prev_hand[i]) / delta)
				var along: Vector3 = ((web.anchor(i) as Vector3) - c.global_position).normalized()
				if -hv.dot(along) > YANK_MPS:
					player_body.velocity = web.zip(i, chest, player_body.velocity); _yank_cd[i] = 0.5; _buzz(i, 0.7, 0.08)
			_prev_hand[i] = hp
		else: _prev_hand[i] = Vector3.INF
	if not web.any():
		_comfort(delta, player_body, false)
		return false
	# steer / pump with the left stick, relative to where I look (flattened)
	var stick: Vector2 = _input_of(0).get("stick", Vector2.ZERO)
	var cam: Node3D = rig.camera
	var fwd := -cam.global_basis.z; fwd.y = 0.0; var rt := cam.global_basis.x; rt.y = 0.0
	var steer := (rt.normalized() * stick.x + fwd.normalized() * stick.y) if fwd.length() > 0.01 else Vector3.ZERO
	var v := web.step(chest, player_body.velocity, delta, player_body.gravity, steer, player_body.on_ground)
	player_body.velocity = player_body.move_player(v)
	_comfort(delta, player_body, true)
	return true

func _flight(delta: float, player_body: XRToolsPlayerBody) -> bool:
	if web.any(): player_body.velocity = web.release_all(player_body.velocity)
	var ax: bool = bool(_input_of(1).get("ax", false))
	if ax and not _ax_was: fly.tap(Time.get_ticks_msec() / 1000.0, player_body.on_ground)   # (the first press is XR Tools' jump)
	_ax_was = ax
	if not fly.flying:
		_comfort(delta, player_body, false); return false
	var want := Vector3.ZERO; var tmax := 0.0; var both := true
	for i in 2:
		var t: float = 0.0 if (rig.menu_panel and rig.menu_panel.visible) else float(_input_of(i).get("trigger", 0.0))
		if t > 0.1: want += -_ctrl(i).global_basis.z * t; tmax = max(tmax, t)
		both = both and t > 0.9
	if want.length() > 0.01: want = want.normalized() * (FlightPower.BOOST if both else FlightPower.SPEED * tmax)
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

func _process(_delta: float) -> void:
	if web and rig and (web.any() or web._lines[0] != null or web._lines[1] != null):
		web.draw([rig.left.global_position, rig.right.global_position])
