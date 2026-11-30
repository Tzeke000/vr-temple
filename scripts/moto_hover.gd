class_name MotoHover
extends MotoSim
## (bikes9cimp-1126, list Deploy 9C — Zeke 11-24 / 11-26) THE FLYING BIKES: hover like a helicopter (going up or down needs no forward
## speed), MANUAL up/down by default, a BUTTON holds the CURRENT altitude (any manual up/down releases it), gears + steering like a bike.
## Horizontal = the kinematic bike (MotoSim: engine, gears, shifting, lean-turns) riding an invisible road at its own height.
## Vertical = the cascade VTOL VR's hover autopilot + ArduPilot / PX4 use (research/vtol_vr_hover_althold_2026-11-26.md; Zeke's spec
## moto_dash_design_2026-11-24 §3: hold clamp −2 / +3 m/s, a ±0.15 m dead band so it doesn't hunt):
##   manual  climb-rate target = stick² × CLIMB up / DIVE down; centred stick = hover in place
##   hold    climb-rate target = clamp(KP_ALT · (held − altitude), −HOLD_DN, +HOLD_UP)
##   inner   a = K_V · (target − vy), a ∈ [−0.7 g, (lift / weight − 1) · g]: the SAME lift on a heavier bike climbs slower
## The target moves at most TGT_RATE m/s² (no thrust step when the hold engages or the stick snaps). The sim is kinematic (no wind):
## no integral term is needed for zero steady error. Everything above the sim (net pack, the server's clip, dash, carry) reads the
## same fields; pos.y is the bike's height. SPECS[kind].lift (N) makes a bike a MotoHover (Moto.setup).
## (bike9d-1127, Zeke VR 11-27 16:01 "I don't go up and down fast enough … especially down you should be able to go a lot faster because
## you can just [cut] the hover … and go straight down") CLIMB 6 → 10, DIVE 4 → 25: full stick down CUTS the lift (a ≥ −1 g: a free
## fall to 25 m/s); the climb is the flyer's own spare thrust (lift / weight − 1, SPECS: 0.4–0.7 g). Engine off = no lift = it falls.
## Guard harness unit/moto_hover_unit H11–H13.
const CLIMB := 10.0                   ## m/s full stick up
const DIVE := 25.0                    ## m/s full stick down (reached by falling: the lift is cut)
const DEAD := 0.12                    ## stick dead zone
const HOLD_UP := 3.0                  ## m/s (spec §3; PX4 default 3 up)
const HOLD_DN := 2.0
const KP_ALT := 1.5                   ## /s altitude error → climb rate (VTOL VR uses 2.0 on aircraft)
const ALT_DEAD := 0.15                ## m
const K_V := 4.0                      ## /s climb-rate error → acceleration
const TGT_RATE := 20.0                ## m/s² the climb-rate target's slew (> g: it never slows the fall)

var vy := 0.0                         ## m/s, + up
var holding := false
var hold_alt := 0.0
var grounded := true
var _vt := 0.0
var _hold_prev := false

func step(dt: float, inp: Dictionary) -> void:
	super.step(dt, inp)
	if dt <= 0.0 or fallen: return
	var up := clampf(float(inp.get("up", 0.0)), -1.0, 1.0)
	var press := bool(inp.get("hold", false))
	if press and not _hold_prev: holding = not holding; hold_alt = pos.y
	_hold_prev = press
	if absf(up) > DEAD: holding = false
	var want := 0.0
	if holding:
		var e := hold_alt - pos.y
		if absf(e) > ALT_DEAD: want = clampf(KP_ALT * e, -HOLD_DN, HOLD_UP)
	else:
		var s := signf(up) * pow(maxf(absf(up) - DEAD, 0.0) / (1.0 - DEAD), 2.0)
		want = s * (CLIMB if s > 0.0 else DIVE)
	if not engine_on: holding = false; want = -DIVE; _vt = want     # (int9c, fix9cbike's engine key; bike9d) no engine, no lift: it FALLS
	_vt = move_toward(_vt, want, TGT_RATE * dt)
	if grounded and _vt <= 0.0: vy = 0.0; return
	var a_up := minf(G, (float(spec.lift) / (float(spec.mass) * G) - 1.0) * G)
	vy += clampf(K_V * (_vt - vy), -G, a_up) * dt
	pos.y += vy * dt; grounded = false

## Moto._ground, every tick: the road / roof under the bike (−INF = none in reach) — it can't sink into it and sits on it; off a roof
## edge it is airborne again (hovering where it was)
## (a CLIMBING bike is never held: snapping every bike within 1 cm kept a weak climber's first sub-cm steps on the floor forever, H5)
func land(gy: float) -> void:
	if pos.y < gy: pos.y = gy; vy = maxf(vy, 0.0)
	grounded = pos.y <= gy + 0.01 and vy <= 0.0

## (bike9d-1127, Zeke VR 11-27 16:01 "a little bit difficult to maneuver") a flyer has no tyre to COUNTERSTEER against: its bars turn it the
## way they point at EVERY speed (a road bike's LEAN regime flipped what a bar push meant at 25 mph); the turn is still capped by the
## lean limit (MotoSim: never tighter than g·tan MAX_LEAN / v), and the drawn lean still follows the turn. Guard moto_hover_unit H13.
func _latch(_dt: float, _beta: float, _L: float) -> void: regime = "steer"
