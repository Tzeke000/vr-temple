extends XRToolsMovementTurn
## ── 7A (h7a-hands-1115, Zeke 22:41 "right-stick DOWN = crouch like BONELAB") THE RIGHT STICK, BONELAB's gating ──
## research/7a_hands_climb_scope_rea_2026-11-15.md §2.4 (decoded OpenControllerRig.ProcessSecondaryThumbstick, learn + rewrite):
##   · SNAP turn fires once when |x| ≥ SNAP_ON (0.65) AND |y| < SNAP_Y_MAX (0.5); it re-arms only when |x| < SNAP_REARM (0.4)
##     ⇒ pushing the stick down (or diagonally down) never snap-turns. One snap per flick (BONELAB), no auto-repeat.
##   · SMOOTH turn: dead zone 0.4 on x, remapped 0..1 (× the Settings smooth speed, our units — BONELAB's own speed is 60 + 48 ×
##     setting °/s), only while |y| < SNAP_Y_MAX too, so a crouch doesn't drift you round.
##   · CROUCH: with |x| < SNAP_ON and y < −CROUCH_DEAD (0.2): t = clamp01((|y| − 0.2) / 0.8); smoothed (SmoothDamp-like, 0.08 s)
##     ⇒ the body really lowers: XR Tools' height override "stick_crouch" = my natural height × (1 − CROUCH_DROP × t), never
##     TALLER than I already am (a real crouch + the stick = the lower of the two). The avatar's legs bend from the eye height.
##     CROUCH_DROP 0.45 ⇒ full deflection = 55 % of standing height (BONELAB's minCrouchMeters is avatar-derived, not read [inf]).
##   · Settings ▸ Comfort ▸ "Crouch on the right stick" (comfort.stick_crouch, default on).
## Same node name / group / exported knobs as XR Tools' MovementTurn (rig_xr sets turn_mode, step_turn_angle, smooth_turn_speed
## and `enabled` for the menu-scroll block) — a drop-in.
const SNAP_ON := 0.65
const SNAP_REARM := 0.4
const SNAP_Y_MAX := 0.5
const SMOOTH_DEAD := 0.4
const CROUCH_DEAD := 0.2
const CROUCH_DROP := 0.45
const CROUCH_SMOOTH_S := 0.08
static var crouch_on := OS.get_environment("IRIS_STICK_CROUCH") != "0"   ## A/B switch (+ the Setting)

var crouch_enabled := true          ## Settings comfort.stick_crouch (rig_xr keeps it current)
var crouch_blocked := false         ## (int7a-1116) rig_xr: true while jet-flying — the right stick's Y is the right hand's THROTTLE then
var _armed := true
var crouch_t := 0.0                 ## (tests) the smoothed crouch amount 0..1
var crouch_want := 0.0              ## (tests) the stick's raw crouch target
var snaps := 0                      ## (tests) snap turns fired
var test_stick = null               ## (tests) a Vector2 instead of the controller

## the pure gate: → {"snap": -1/0/+1, "smooth": −1..1, "crouch": 0..1, "armed": bool} for a stick + whether a snap is armed
static func gate(st: Vector2, armed: bool, snap_mode: bool) -> Dictionary:
	var ax := absf(st.x); var ay := absf(st.y)
	var out := {"snap": 0, "smooth": 0.0, "crouch": 0.0, "armed": armed}
	if snap_mode:
		if armed and ax >= SNAP_ON and ay < SNAP_Y_MAX:
			out.snap = int(signf(st.x)); out.armed = false
		elif ax < SNAP_REARM:
			out.armed = true
	elif ax > SMOOTH_DEAD + 1e-5 and ay < SNAP_Y_MAX:   # (rp7a) +ε: a stick is float32 — 0.4 reads 0.40000000596 > 0.4 (S4)
		out.smooth = signf(st.x) * (ax - SMOOTH_DEAD) / (1.0 - SMOOTH_DEAD)
	if ax < SNAP_ON and st.y < -CROUCH_DEAD:
		out.crouch = clampf((ay - CROUCH_DEAD) / (1.0 - CROUCH_DEAD), 0.0, 1.0)
	return out

## the body height the crouch asks for: natural × (1 − DROP × t), never above natural
static func crouch_height(natural: float, t: float) -> float:
	return minf(natural, natural * (1.0 - CROUCH_DROP * clampf(t, 0.0, 1.0)))

func physics_movement(delta: float, player_body: XRToolsPlayerBody, _disabled: bool):
	var st: Vector2 = test_stick if test_stick is Vector2 else (_controller.get_vector2(input_action) if _controller and _controller.get_is_active() else Vector2.ZERO)
	if not enabled: st = Vector2.ZERO
	var g := gate(st, _armed, _snap_turning())
	_armed = bool(g.armed)
	if int(g.snap) != 0:
		snaps += 1
		player_body.rotate_player(deg_to_rad(step_turn_angle) * float(g.snap))
	elif float(g.smooth) != 0.0:
		player_body.rotate_player(smooth_turn_speed * delta * float(g.smooth))
	# the crouch
	crouch_want = float(g.crouch) if crouch_enabled and crouch_on and not crouch_blocked else 0.0
	crouch_t = lerpf(crouch_t, crouch_want, clampf(delta / CROUCH_SMOOTH_S, 0.0, 1.0))
	if crouch_t < 0.005 and crouch_want == 0.0:
		crouch_t = 0.0
		player_body.override_player_height(self, -1.0)
		return
	var ws := XRServer.world_scale
	var natural: float = player_body.camera_node.transform.origin.y + player_body.player_head_height * ws + player_body.player_height_offset * ws
	player_body.override_player_height(self, crouch_height(natural, crouch_t))

## the menu-scroll block (rig_xr._menu_stick) turns me off: stand back up at once (a disabled provider isn't ticked)
func release_crouch() -> void:
	crouch_t = 0.0; crouch_want = 0.0
	var pb := XRToolsPlayerBody.find_instance(self) if is_inside_tree() else null
	if pb: pb.override_player_height(self, -1.0)

func _exit_tree():
	var pb := XRToolsPlayerBody.find_instance(self) if is_inside_tree() else null
	if pb: pb.override_player_height(self, -1.0)
	super()
