extends RefCounted
## FIRE POWER — the pure logic + EVERY tuning default in one place (fire-1112, list: VR-241). Spec: Zeke's
## research/zeke_specs/fire_power_spec_2026-11-09.txt. No nodes, no input reading: a unit suite drives it with numbers.
## The charge-up itself (IDLE → FORMING 1.5 s → READY, early release = fizzle, 2-hand merge tiers) is power_cast.gd —
## this layer adds what a READY fire hand can turn into, and the numbers the projectile / jet / flight code use.
##
## Per hand (spec "Single hand controls"; thumb = RESTING on a face button = the runtime's capacitive touch, never a press):
##   READY  + grip held                 → JET   (continuous flame from the palm)
##   READY (or JET) + grip + PRESS upper button (right B / left Y) → FIST (5A toggle: stays on, trigger/grip ignored;
##                                        press again = off + end). The thumb-rest FIST is gone (Zeke 11-13).
##   JET + grip released (trigger still held) → READY  (the formed fire gathers back into a palm ball, no 1.5 s again)
##   JET + trigger released             → ends ("end"): nothing is thrown (default D-END)
##   READY  + trigger released          → a THROW if the hand moves ≥ THROW_MIN_MPS, else the ball STAYS IN THE PALM (REST —
##                                        Zeke 11-12 answer 4: "only a throw launches it"; was D-DROP = it went out)
##   REST   + trigger pressed again     → held again (READY, no recharge) — release it with a throwing motion to launch it
##   REST   + hand LOWERED to your side (palm ≥ DISMISS_DROP_M below the head) for DISMISS_HOLD_S → it goes out ("snuff")
##          (also: the menu, a power switch, grabbing an object with that hand)
## Chatter: grip uses the same PRESS/RELEASE hysteresis as the trigger (power_cast.gd); the thumb has to stay down/up for
## THUMB_HOLD_S before it changes the mode (a thumb brushing a button for one frame doesn't flicker fist ↔ jet).

const PowerCast := preload("res://scripts/power_cast.gd")
const InputArbiter := preload("res://scripts/input_arbiter.gd")   ## (6C W0) grip hysteresis + the face-button press edge live there
const WindSources := preload("res://scripts/wind_sources.gd")

# ---------------------------------------------------------------- defaults (ALL tunable; reported to Zeke for VR testing)
const GRIP_PRESS := InputArbiter.GRIP_PRESS      ## grip ≥ this = held (same as the trigger) — the arbiter's rule (6C W0)
const GRIP_RELEASE := InputArbiter.GRIP_RELEASE  ## grip ≤ this = let go (hysteresis band between)
const THUMB_HOLD_S := 0.06              ## the thumb must rest / lift this long before fist ↔ jet switches
const THROW_MIN_MPS := 1.2              ## a release slower than this is not a throw — the ball STAYS in the palm (REST, Zeke 11-12)
const DISMISS_DROP_M := 0.65            ## REST dismiss: the palm this far below the head = the hand hangs at your side (works seated too)
const DISMISS_HOLD_S := 0.5             ## … held that low this long (a low underhand wind-up never snuffs it)
const THROW_GAIN := 2.2                 ## launch speed = hand speed × this …
const THROW_MIN_SPEED := 8.0            ## … at least this (m/s) for a real throw …
const THROW_MAX_SPEED := 24.0           ## … at most this (also the server's cap, + slack)
const RANGE_M := 27.43                  ## (5A, Zeke 11-13: range ×3) an unimpacted fireball fizzles after ~90 ft of CUMULATIVE travel (was 30 ft)
const RANGE_MEGA := {2: 36.6, 4: 45.7}  ## (5A: "the mega goes FURTHER than the normal ball", number TBD — 120 ft / 150 ft, FLAGGED for Zeke)
const SPAWN_ABOVE_M := 0.02             ## (5A: "spawns just ABOVE the palm, not inside it") the ball's surface sits this far off the palm
const GRAVITY_SCALE := 0.0              ## D-ARC: fireballs fly straight (magic) — 0 = no drop; set 0.3 for a slight arc
const BALL_R := {1: 0.06, 2: 0.25, 4: 0.625}      ## m radius: palm-size · "slightly larger than a beach ball" · 2.5× the 2-hand (diameter)
const BALL_SPEED := {2: 5.0, 4: 4.5}    ## megas travel SLOWLY at a fixed speed in the throw direction (m/s)
const BLAST_R := {1: 0.6, 2: 2.0, 4: 8.0}         ## blast radius (m): mega 4 = 4 × mega 2 (spec: radius, NOT volume)
const BLAST_IMPULSE := {1: 8.0, 2: 60.0, 4: 240.0} ## (5A: "a hit = a mini explosion with REAL outward force"; tier 1 was 3 N·s) N·s at the centre, falls off linearly to 0 at BLAST_R: mega 4 = 4 × mega 2
const DAMAGE_PARAM := {1: 10.0, 2: 40.0, 4: 160.0} ## FUTURE damage only — nothing reads it (no damage system); mega 4 = 4 × mega 2
const IGNITE_R := {1: 0.5, 2: 1.5, 4: 4.0}        ## props within this SURFACE gap of the burst catch at once (line of sight)
const PLAYER_KNOCK := {1: 0.0, 2: 4.0, 4: 16.0}   ## D-KNOCK: m/s a PLAYER at a mega's centre is launched (linear falloff to 0 at
										## BLAST_R; mega 4 = 4 × mega 2). Normal balls don't move players. Immunity NEVER blocks it.
const KNOCK_UP_MIN := 0.35              ## the launch always has at least this fraction of its speed UPWARD (off the ground)
const JET_REACH := {1: 1.68, 2: 3.05, 3: 3.05, 4: 6.10}  ## spec: 5.5 / 10 / 10 / 20 ft by hands combined
const JET_WIDTH := {1: 0.12, 2: 0.22, 3: 0.22, 4: 0.5}   ## m radius at the far end (testing parameter)
const JET_PUSH_N := {1: 40.0, 2: 100.0, 3: 100.0, 4: 300.0}   ## (5A, Zeke 11-13: "EVERY jet pushes, scaled 1 < 2 < 4")  ## (Zeke 11-12: 300 N stays, tune in VR) D-JETPUSH: steady force (N) a jet puts on a loose prop in its cone (full
										## at the palm → 0 at the reach). Spec: only the 4-hand jet "noticeably pushes"; force, not ×
										## particles; mass answers for itself (a 10 kg crate flies, a car barely moves).
const JET_IGNITE_STEP := 0.2            ## flame points along a jet every this many metres (fire.gd igniters = torch-strength)
const FIST_KNOCK_NS := 4.0              ## (5A) a burning-fist punch's EXTRA impulse (N·s) at a 4 m/s punch (damage numbers: later)
const FIST_KNOCK_MIN_MPS := 1.0         ## … only a moving fist (a resting one only burns)
const FIST_KNOCK_COOL_S := 0.5
const FIST_R := 0.14                    ## a burning fist ignites a prop whose surface is within this of the knuckles
const MERGE_DIST_M := 0.254             ## (5A, Zeke 11-13: ~10 in, was 4 in) to begin a merge — also two-hand JETS (data/powers/fire.json merge_dist_m)
# palm-jet FLIGHT (spec "Flame jets and flight")
const THRUST_PER_HAND := 14.0           ## m/s² at throttle 1 per jetting hand (gravity is 9.8 → one hand at ≥ 0.7 lifts)
const THROTTLE_INIT := 0.75             ## the throttle a fresh fire equip starts at (one hand pointing down ≈ hover-plus)
const THROTTLE_MIN := 0.0
const THROTTLE_MAX := 1.0
const THROTTLE_DEAD := 0.3              ## |left stick y| under this changes nothing (noise)
const THROTTLE_RATE := 0.6              ## throttle units / s at full stick (a controlled ramp); persists at centre
const FLY_MAX_SPEED := 18.0             ## m/s cap on jet flight PER JETTING HAND at full throttle (fire5a, Zeke 11-13 in VR: "1 jet =
										## 18 m/s, 2 jets = 36 m/s"; each hand's share scales with the throttle) — fly_cap()
const FLY_CAP_MIN := 4.0                ## m/s: the cap never drops under this while jet-flying (throttle 0 still lets you drift/brake)
const FLY_VIG_FROM := 14.0              ## m/s: COMFORT — above this the vignette starts closing with SPEED (not only acceleration) …
const FLY_VIG_FULL := 36.0              ## … fully at the two-jet top speed
# fire5a (Zeke 11-13): FLAME THRUST = WIND — every jet is a wind source along its axis (wind_sources.gd, the fan's model)
const JET_WIND := {1: 9.0, 2: 13.0, 3: 13.0, 4: 20.0}   ## m/s of air at the palm by hands combined (a big blower is 16)
const JET_WIND_LEN_K := 2.2             ## the wind reaches this × the flame's reach, fading linearly to 0
# fire5a (Zeke 11-13): FLAMETHROWER IGNITES FASTER — a jet's flame points carry a HOTTER flux than a torch (fire.gd Q_FLAME 50):
# t_ignite = ign_e / (q − q_crit) ⇒ cardboard 40/(110−6) ≈ 0.4 s, wood 130/98 ≈ 1.3 s, plastic 160/95 ≈ 1.7 s (a torch: 0.9 / 3.4 / 4.6 s);
# metal / stone / glass have no fire family ⇒ never. Direct-flame contact of a blowtorch/flamethrower is ~100–200 kW/m².
const JET_Q := {1: 110.0, 2: 130.0, 3: 130.0, 4: 160.0}  ## kW/m² inside the jet's flame, by hands combined
# fire5a (Zeke 11-13 14:00): BLAST GOES THROUGH THIN THINGS — an occluder blocks a burst's impulse + heat only if the solid along
# the ray is thicker than this (m) for the tier: a 5 cm table leg or a 2 mm metal sheet never stops it, a 1 m pillar or a wall does
const BLAST_THICK_M := {1: 0.12, 2: 0.2, 4: 0.35}
# fire5a: LIGHT — warm, flickering, scaled by output; ONE shadow-casting light (the strongest) at a time, only if it's this strong
const LIGHT_SHADOW_HEAT := 2.5
const FLASH_HEAT := {1: 4.0, 2: 8.0, 4: 14.0}   ## a burst's light FLASH heat (it still swells in over ≥ BURST_RISE_S — photosensitivity)
const THROW_PLAYER_V_MAX := 40.0        ## server: the most player velocity a throw may inherit (36 m/s two-jet flight + slack)
const JET_FLY_HANDS_SHARE := true       ## (Zeke 11-12 answer 1: CONFIRMED) D-SHARE: a player is thrust ONLY by their own jetting hands — a cross-player combined jet (server, fire_coop.group_jets) adds reach/heat/push, never thrust × contributors

static func defaults() -> Dictionary:
	return {"grip_press": GRIP_PRESS, "grip_release": GRIP_RELEASE, "thumb_hold_s": THUMB_HOLD_S,
		"trigger_press": PowerCast.PRESS, "trigger_release": PowerCast.RELEASE, "trigger_release_hold_s": PowerCast.RELEASE_HOLD_S,
		"throw_min_mps": THROW_MIN_MPS, "throw_gain": THROW_GAIN, "throw_speed": [THROW_MIN_SPEED, THROW_MAX_SPEED],
		"range_m": RANGE_M, "gravity_scale": GRAVITY_SCALE, "ball_r": BALL_R, "mega_speed": BALL_SPEED, "blast_r": BLAST_R,
		"blast_impulse": BLAST_IMPULSE, "damage_param": DAMAGE_PARAM, "ignite_r": IGNITE_R, "jet_reach": JET_REACH,
		"jet_width": JET_WIDTH, "jet_push_n": JET_PUSH_N, "fist_r": FIST_R, "thrust_per_hand": THRUST_PER_HAND, "throttle_init": THROTTLE_INIT,
		"throttle_range": [THROTTLE_MIN, THROTTLE_MAX], "throttle_dead": THROTTLE_DEAD, "throttle_rate": THROTTLE_RATE,
		"fly_max_speed": FLY_MAX_SPEED, "jet_wind": JET_WIND, "jet_q": JET_Q, "blast_thick_m": BLAST_THICK_M, "dismiss_drop_m": DISMISS_DROP_M, "dismiss_hold_s": DISMISS_HOLD_S}

# ---------------------------------------------------------------- per-hand mode (on top of power_cast's READY)
var mode := ["", ""]                    ## "" | "JET" | "FIST"
## (6C W0) the element-neutral input layer: grip held (hysteresis) + the upper face button's PRESS edge come from here.
## Fire's OWN instance, fed only inside step() — exactly when fire read them before (zero behaviour change); no chord
## hold-back for fire (a B/Y press toggles the fist at once, as 5A).
var arb = InputArbiter.new()

func _init() -> void:
	arb.chords = false                  # fire: B (right) and Y (left) are each hand's own fist toggle — never a chord
var _clock := [0.0, 0.0]                ## per-hand step clock fed to the arbiter
var _thumb := [false, false]            ## the capacitive thumb (no longer switches anything — kept for callers)
var rest := [false, false]              ## REST: the READY ball sits in the open palm (trigger let go without a throw)
var _low_t := [0.0, 0.0]                ## how long a resting hand has hung low (dismiss)

func reset(i := -1) -> void:
	for k in ([0, 1] if i < 0 else [i]):
		mode[k] = ""; _thumb[k] = false; rest[k] = false; _low_t[k] = 0.0; _clock[k] = 0.0
	arb.reset(i)

## (6C W0) grip held for hand i (the arbiter's hysteresis) — was the private _grip_on
func grip_on(i: int) -> bool: return bool(arb.grip_on[i])

## a READY ball let go WITHOUT a throwing motion: it stays in the palm (the caller keeps the hand's charge READY)
func start_rest(i: int) -> void:
	rest[i] = true; _low_t[i] = 0.0

## advance a RESTING hand: "regrip" (trigger pressed again — held, READY), "snuff" (hand lowered to your side
## DISMISS_HOLD_S — it goes out; the caller drops the charge) or "". lowered = is_lowered(palm, head).
func rest_step(i: int, dt: float, trigger: float, lowered: bool) -> String:
	if not rest[i]: return ""
	if trigger >= PowerCast.PRESS:
		rest[i] = false; _low_t[i] = 0.0; return "regrip"
	if lowered:
		_low_t[i] += dt
		if _low_t[i] >= DISMISS_HOLD_S:
			rest[i] = false; _low_t[i] = 0.0; return "snuff"
	else:
		_low_t[i] = 0.0
	return ""

## the dismiss pose: the palm hangs at least DISMISS_DROP_M below the head (relative, so it works standing or seated)
static func is_lowered(palm: Vector3, head: Vector3) -> bool:
	return head.y - palm.y >= DISMISS_DROP_M

## advance hand i. cast_state = power_cast's state for this hand; trigger/grip 0..1; btn = the hand's UPPER face button held
## (right B / left Y). Returns "" or events: jet_on · jet_off · fist_on · fist_off · gather (back to a palm ball) · end
## (the caller drops the hand's charge; nothing is thrown).
## BURNING FIST = a TOGGLE (5A, Zeke 11-13 18:0x, confirmed 18:05 — replaces the old thumb-rest FIST): a READY palm ball +
## GRIP held + PRESS the upper face button ⇒ the flame spreads over the whole hand (fist_on). It STAYS ON after grip and
## trigger let go; while it's on trigger + grip do NOTHING; press the button again ⇒ fist_off + end (back to normal: hold the
## trigger for a new palm ball). The thumb (`thumb`, capacitive) no longer switches anything — kept for callers' signature.
## may_enter = false: this hand may not START a jet / fist now (the rig: the grip is grabbing something — objects first).
func step(i: int, dt: float, cast_state: String, trigger: float, grip: float, thumb: bool, may_enter := true, btn := false) -> Array:
	var out: Array = []
	_clock[i] += dt
	var ae: Array = arb.update(i, _clock[i], trigger, grip, btn)       # (6C W0) the arbiter: grip hysteresis + press edge
	_thumb[i] = thumb
	var pressed: bool = "face_press" in ae
	var gripped: bool = arb.grip_on[i]
	var m: String = mode[i]
	if m == "FIST":                                                    # sticky: only the button ends it
		if pressed: out.append("fist_off"); out.append("end"); mode[i] = ""
		return out
	if m == "JET":
		if pressed and gripped and trigger > PowerCast.RELEASE:    # READY ball under the jet + grip + button ⇒ the fist
			out.append("jet_off"); out.append("fist_on"); mode[i] = "FIST"; return out
		if trigger <= PowerCast.RELEASE:
			out.append("jet_off"); out.append("end"); mode[i] = ""; return out
		if not gripped:
			out.append("jet_off"); out.append("gather"); mode[i] = ""; return out
		return out
	if cast_state == "READY" and gripped and may_enter:
		if pressed:
			mode[i] = "FIST"; out.append("fist_on")
		elif trigger > PowerCast.RELEASE:
			mode[i] = "JET"; out.append("jet_on")
	return out

## would the upper face button go to the fire fist right now (READY ball + grip held, or a fist that's on)? — the rig's
## B-tap counter (right B triple-tap = mic) skips a press this consumes (5A: "must not fire the fist or vice versa")
func btn_is_fist(i: int, cast_state: String) -> bool:
	return mode[i] == "FIST" or (cast_state == "READY" and bool(arb.grip_on[i]) and mode[i] in ["", "JET"])

# ---------------------------------------------------------------- throws, jets, flight (pure maths)
## fire5a: jet-flight top speed — each JETTING hand adds FLY_MAX_SPEED × its throttle (1 jet 18, 2 jets 36 m/s at full)
static func fly_cap(jets: int, throttle: float) -> float:
	if jets <= 0: return FLY_CAP_MIN
	return maxf(FLY_MAX_SPEED * float(mini(jets, 2)) * clampf(throttle, 0.0, 1.0), FLY_CAP_MIN)

## fire5a (Zeke 11-13): a throw while moving — the hand's motion RELATIVE to my body decides throw / rest and the throw
## speed (gain + clamp as before), then my own velocity is ADDED (a ball thrown from a 30 m/s flight goes 30 + throw).
static func throw_velocity_moving(hand_world_v: Vector3, body_v: Vector3, tier := 1) -> Vector3:
	if not body_v.is_finite(): body_v = Vector3.ZERO
	var rel := throw_velocity(hand_world_v - body_v, tier)
	if rel == Vector3.ZERO: return Vector3.ZERO
	return rel + body_v.limit_length(THROW_PLAYER_V_MAX)

## fire5a: the SERVER's launch-speed check — plausibility, not a fixed cap: the throw relative to the thrower's own (server-seen)
## velocity must be within the throw cap × slack. player_v = what the server measured (head track), clamped.
static func launch_ok(vel: Vector3, player_v: Vector3, tier: int, slack: float) -> bool:
	var cap: float = THROW_MAX_SPEED if tier < 2 else float(BALL_SPEED[2])
	var pv := player_v.limit_length(THROW_PLAYER_V_MAX) if player_v.is_finite() else Vector3.ZERO
	return (vel - pv).length() <= cap * slack + 1.5          # (+1.5 m/s: the head-track velocity estimate's noise)

## fire5a: a fresh ignition time (s) for a fire family under flux q (kW/m²): ∞ when q ≤ q_crit (never)
static func ignite_s(fam: Dictionary, q: float) -> float:
	var qc := float(fam.get("q_crit", 1e9))
	return INF if q <= qc else float(fam.get("ign_e", 0.0)) / (q - qc)

## fire5a: the wind (m/s, world) a jet blows at pos: along its axis from the palm, the fan's profile (wind_sources.gd)
static func jet_wind_at(at: Vector3, dir: Vector3, n: int, reach: float, pos: Vector3) -> Vector3:
	var w := float(JET_WIND.get(clampi(n, 1, 4), JET_WIND[1]))
	return WindSources.cone_at(at, dir, w, maxf(reach, 0.3) * JET_WIND_LEN_K, float(JET_WIDTH.get(clampi(n, 1, 4), 0.12)) + 0.08, 0.3, pos)

## a READY ball released: the launch velocity, or ZERO = not a throw (it stays in the palm — REST). hand_v = world hand velocity.
static func throw_velocity(hand_v: Vector3, tier := 1) -> Vector3:
	if hand_v.length() < THROW_MIN_MPS or not hand_v.is_finite(): return Vector3.ZERO
	if tier >= 2: return hand_v.normalized() * float(BALL_SPEED.get(4 if tier >= 4 else 2, 5.0))
	return hand_v.normalized() * clampf(hand_v.length() * THROW_GAIN, THROW_MIN_SPEED, THROW_MAX_SPEED)

## (5A) how far a ball of this tier flies before it fizzles
static func range_of(tier: int) -> float:
	var k := tier_key(tier)
	return RANGE_M if k < 2 else float(RANGE_MEGA[k])

## (5A) the per-hand throttle: left stick Y → left hand, right stick Y → right hand; LINKED (default) = both move together
## (the stronger stick drives both). → [left, right]
static func throttles_step(th: Array, sticks_y: Array, dt: float, linked: bool) -> Array:
	if linked:
		var y: float = sticks_y[0] if absf(sticks_y[0]) >= absf(sticks_y[1]) else sticks_y[1]
		var t: float = throttle_step(maxf(th[0], th[1]) if absf(y) >= THROTTLE_DEAD else th[0], y, dt)
		if absf(y) < THROTTLE_DEAD: return [th[0], th[1]]
		return [t, t]
	return [throttle_step(th[0], sticks_y[0], dt), throttle_step(th[1], sticks_y[1], dt)]

## (5A) thrust from each jetting hand at ITS throttle: dirs[i] = null for a hand that isn't jetting
static func jet_thrust_hands(dirs: Array, ths: Array, grounded: bool) -> Vector3:
	if grounded: return Vector3.ZERO
	var a := Vector3.ZERO
	for i in dirs.size():
		if dirs[i] == null: continue
		var v: Vector3 = dirs[i]
		if v.length() > 0.001: a -= v.normalized() * THRUST_PER_HAND * float(ths[i])
	return a

## (5A) top speed from each jetting hand's share: 18 m/s × its throttle (1 jet 18, 2 jets 36 at full)
static func fly_cap_hands(ths_jetting: Array) -> float:
	var c := 0.0
	for t in ths_jetting: c += FLY_MAX_SPEED * clampf(float(t), 0.0, 1.0)
	return maxf(c, FLY_CAP_MIN)

static func tier_key(tier: int) -> int:
	return 4 if tier >= 4 else (2 if tier >= 2 else 1)

static func jet_reach(hands: int) -> float:
	return float(JET_REACH.get(clampi(hands, 1, 4), JET_REACH[1]))

## blast impulse (N·s) on something at distance d from the burst of this tier — linear falloff, 0 at the radius
static func blast_impulse_at(tier: int, d: float) -> float:
	var k := tier_key(tier)
	var r: float = BLAST_R[k]
	if d >= r: return 0.0
	return float(BLAST_IMPULSE[k]) * (1.0 - d / r)

## a player's launch velocity from a burst of this tier at `at`, the player's chest at `c` (ZERO = out of reach / tier 1)
static func player_knock(tier: int, at: Vector3, c: Vector3) -> Vector3:
	var k := tier_key(tier)
	var r: float = BLAST_R[k]
	var d := at.distance_to(c)
	if d >= r or float(PLAYER_KNOCK[k]) <= 0.0: return Vector3.ZERO
	var dir := (c - at).normalized() if d > 0.01 else Vector3.UP
	var v := dir * float(PLAYER_KNOCK[k]) * (1.0 - d / r)
	var h := Vector2(v.x, v.z).length()                          # y / |v| ≥ KNOCK_UP_MIN exactly
	v.y = maxf(v.y, KNOCK_UP_MIN * h / sqrt(1.0 - KNOCK_UP_MIN * KNOCK_UP_MIN))
	return v

## the throttle after one step of left-stick input (only while airborne + jetting): dead zone, ramp, persists, clamped
static func throttle_step(throttle: float, stick_y: float, dt: float) -> float:
	if absf(stick_y) < THROTTLE_DEAD: return throttle
	var s := (absf(stick_y) - THROTTLE_DEAD) / (1.0 - THROTTLE_DEAD) * signf(stick_y)
	return clampf(throttle + s * THROTTLE_RATE * dt, THROTTLE_MIN, THROTTLE_MAX)

## the jets' thrust (m/s², world) — OPPOSITE each jet's emission direction; ZERO on the ground (spec: "while grounded the
## player remains planted"). dirs = emission directions of every jetting hand of THIS player.
static func jet_thrust(dirs: Array, throttle: float, grounded: bool) -> Vector3:
	if grounded: return Vector3.ZERO
	var a := Vector3.ZERO
	for d in dirs:
		var v: Vector3 = d
		if v.length() > 0.001: a -= v.normalized() * THRUST_PER_HAND * throttle
	return a
