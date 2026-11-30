class_name MotoSim
extends RefCounted
## THE MOTORCYCLE'S PHYSICS (moto9-1123, DK-9-6 — Zeke VR 11-21 20:57: "motorcycles before cars"). Pure: no nodes, no scene —
## a state + one step(dt, input) — so the numbers are unit-tested headless (harness unit/moto_sim_unit.gd) and the SAME code runs
## on the rider's machine (the simulator) and in the server's plausibility caps (motos.gd reads SPECS[kind].vmax).
##
## THE MODEL (planar bicycle, simplified — enough to feel right, not a tyre model):
##  • DRIVE: engine torque curve × overall gear ratio × clutch engagement ÷ wheel radius, capped by rear-tyre grip (μ·N_rear).
##    Top speed = the redline in top gear (and the drag/power balance under it). Real street-bike numbers, scaled to the city
##    by a lower redline-in-top cap (SPECS[].vmax): a sport bike 0→100 km/h ≈ 3.2 s like the real thing, top ≈ 180 km/h not 300.
##  • LEAN-TO-TURN: the rider asks for a lean (stick / A-D / body lean); the bike rolls to it with a lag (ROLL_TAU, ≤ ROLL_RATE).
##    A balanced lean φ at speed v turns on R = v² / (g·tanφ) — the real relation — so the turn radius is BOUNDED by lean
##    (φ ≤ MAX_LEAN ⇒ lateral ≤ g·tan(MAX_LEAN)) and by the steering lock (R ≥ wheelbase / tan(MAX_STEER)).
##  • LOW SPEED (≤ LOW_V ≈ 25 mph, Zeke 21:00): the bike STEERS rather than leans (kinematic R = L / tan(steer)); the rider's body
##    leaning the OTHER way to the bike (counter-lean) tightens it by up to COUNTER_GAIN — the real low-speed technique rewarded.
##  • STABLE AT REST: below STAND_V the lean is pulled to 0 (feet down) — never tips over standing still, no tip-over hell.
##  • WHEELIES (Zeke 21:00/21:01): a pitch DOF about the rear contact. Drive force × CG height lifts the front against weight ×
##    the CG's lever behind it; the balance point is atan(b/h); past LOOP_DEG it loops out (fallen = true). The REAR brake pulls
##    the nose down (and in a wheelie it's the only brake that works). A clutch DUMP (clutch in, rev, snap it out) delivers the
##    flywheel's stored spin as a torque spike — the only way a weak bike gets its front up.
##  • MANUAL GEARBOX (Zeke 20:59): N + 1…n, rpm from the wheel when the clutch is out, free-revving with it in (REV while stopped).
##    auto_shift (default for desktop + the comfort preset) shifts at 92 % / 45 % of the redline.
##  • BRAKES: front up to FRONT_G·g, rear REAR_G·g; a hard rear brake at speed LOCKS the rear: it slides (a yaw kick into the
##    lean, Zeke 20:59 "rear brake lets you slide the bike").
## Frames: the bike's yaw ψ turns about +Y; forward = −Z (Godot's convention): fwd = (−sinψ, 0, −cosψ). lean > 0 = to the RIGHT.

const G := 9.81
const MAX_LEAN := deg_to_rad(48.0)        ## a street tyre's real limit is ~45–50°
const MAX_STEER := deg_to_rad(32.0)       ## steering lock
const ROLL_TAU := 0.22                    ## s, the lean's lag behind the ask
const ROLL_RATE := deg_to_rad(110.0)      ## rad/s cap on the lean rate
const STAND_V := 1.2                      ## m/s, below this the rider's feet are down: lean → 0
const LOW_V := 11.176                     ## m/s (= 25 mph, Zeke 21:00): THE one regime constant — below, the bars steer; above, they countersteer
const LEAN_UP_V := LOW_V + 0.447          ## (C2, moto9c) latch to LEAN above 26 mph …
const STEER_DN_V := LOW_V - 1.341         ## … and back to STEER below 22 mph (hysteresis: no flicker at 25)
const LATCH_BARS := deg_to_rad(2.0)       ## the switch happens only with the bars this close to centre …
const LATCH_S := 0.25                     ## … for this long (so it can never make a yaw step)
const STEER_CAP_V := 15.646               ## (C2) 35 mph still latched in STEER ⇒ δ capped at the lean limit (can't flip)
const COUNTER_DEG := 15.0                 ## (C4) full counter-lean adds this much BIKE lean (the CG stays where the turn puts it)
const STAND_V_COUNTER := 0.8              ## (C4) counter-leaning you can creep slower before a foot goes down
const BAR_TRAVEL := 0.12                  ## m of grip push (fore/aft) = full lean in the LEAN regime (β_full = atan(0.12 / 2·bar_x))
const BAR_DEAD := 0.015                   ## m (A1) road buzz / hand tremor dead zone on the bar push
const BODY_CG_DEG := 4.0                  ## (C5) hanging off moves the combined CG ≤ 4° into the turn …
const BODY_HANG_DEG := 6.0                ## … and the BIKE leans up to 6° less for the same turn
const STICK_RATE := deg_to_rad(180.0)     ## (A21) δ rate cap for stick / key steering (hands are physical already)
const RHO_CDA := 0.6 * 1.2 * 0.5          ## ½·ρ·CdA (CdA ≈ 0.6 m² with a rider)
const ROLL_RES := 0.018
const MU := 1.2                          ## tyre grip (dry road)
const FRONT_G := 1.25                     ## (C10) front brake HARDWARE capacity (g of force): above the sport stoppie line (1.17 g)
const REAR_G := 0.75                      ## (C11) rear brake hardware: locks the rear long before it runs out (μ·N_rear ≈ 0.67 g static)
const SLIDE_MU := 0.85                    ## a locked / sliding tyre grips this fraction of a rolling one
const LOOP_DEG := 62.0                    ## the tail strikes the road past this (rear fender / plate) — the rider is off: a FALL detector, not a clamp
const ENDO_DEG := 55.0                    ## (C10) the rear past this over the front contact = an endo (fall detector)
const WHEEL_R := 0.31                     ## the stand-in's wheel (a bike's own rolling radius is spec.wheel_r, A19)
const EB_LO := 0.10                       ## (C13) closed-throttle crank torque = −(EB_LO + EB_HI·rpm/redline)·T_peak
const EB_HI := 0.15
const SLIPPER_G := 0.25                   ## (C13) a slipper clutch (sport) caps the engine-brake decel here
const REV_V := -0.8                       ## (C9) paddling back with your feet: a walk backwards
const REV_MIN := -1.5                     ## (C9) never faster backwards than this (server clamp too)
const REV_ACC := 0.27                     ## m/s² — ~3 s to the paddle speed
const FLY_I := 0.12                       ## kg·m² engine + clutch flywheel (the clutch-dump spike)

## per bike type (Zeke 20:57: SAME controls for every bike, DIFFERENT sounds + acceleration; types: chopper/cruiser, sport,
## street, moped). mass = bike + an 80 kg rider. torque N·m at the crank (peak). Gear spreads are CLOSE (city-scaled: the
## redline in top = vmax, sport 130 mph, so every gear gets used inside the city instead of a governor cutting in at 3rd).
## ratios = OVERALL (primary × gear × final drive), crank → rear wheel. b/h = CG lever behind the front-lift line / CG height (wheelie threshold a = g·b/h). vmax = the city cap (redline in top).
## (motobody-1126) "engine" = its engine class in data/moto_engines.json (MotoDrive). (motonet-1126, Zeke 11-26 "they have to be ON in 9C")
## every bike WITH an engine class rides on MotoBody (the Jolt body, spec option (d)); "engine_physics": false on an entry = back to this
## kinematic sim (the per-bike switch). (fix9cbike, Zeke VR 11-26 14:20: the orange Ionstorm "looks like a STREET bike, not a cruiser") the
## class follows each model's LOOK: Ionstorm (key "cruiser", kept: ids / sounds / tests) = a big-naked STREETFIGHTER ⇒ naked1000 on a
## street chassis (300 kg = ~220 kg wet + the 80 kg rider, CG 0.70 like the other street bikes, the city cap 50 m/s like cyberpunk); the
## other five already match (sport + projmx faired hypersport ⇒ sbk1000rr, street / Cyber Bike middleweight naked ⇒ twin650, cyberpunk
## naked ⇒ naked1000, moped ⇒ moped50). Its kinematic-fallback torque/gears stay the old cruiser's (engine_physics false only).
const SPECS := {
	"sport":   {"mass": 275.0, "torque": 118.0, "peak_rpm": 9500.0, "redline": 13000.0, "idle": 1300.0, "ratios": [10.077, 9.216, 8.428, 7.705, 7.045, 6.440],
		"wb": 1.47, "b": 0.65, "h": 0.70, "vmax": 58.0, "i_pitch": 95.0, "wheel_r": 0.284, "rake": 24.0, "slipper": true, "engine": "sbk1000rr"},
	"cruiser": {"mass": 300.0, "torque": 140.0, "peak_rpm": 3500.0, "redline": 6000.0, "idle": 900.0, "ratios": [10.045, 8.315, 6.965, 5.804, 4.833],
		"wb": 1.65, "b": 0.72, "h": 0.70, "vmax": 50.0, "i_pitch": 170.0, "wheel_r": 0.346, "rake": 30.0, "engine": "naked1000"},
	"street":  {"mass": 235.0, "torque": 62.0, "peak_rpm": 7000.0, "redline": 10500.0, "idle": 1200.0, "ratios": [11.923, 10.929, 10.035, 9.240, 8.475],
		"wb": 1.76, "b": 0.76, "h": 0.78, "vmax": 40.0, "i_pitch": 85.0, "wheel_r": 0.308, "rake": 25.0, "engine": "twin650"},
	"moped":   {"mass": 175.0, "torque": 16.0, "peak_rpm": 6500.0, "redline": 8000.0, "idle": 1500.0, "ratios": [9.394], "cvt_hi": 2.710,
		"wb": 1.25, "b": 0.60, "h": 0.55, "vmax": 14.0, "i_pitch": 60.0, "wheel_r": 0.28, "rake": 26.0, "cvt": true, "engine": "moped50"},
	# (skbikes9b-1125, list Deploy 9B — Zeke: "import all the physics from the other bikes and copy it to the new one, only change
	# weight and power at the gears") the two Sketchfab bikes. Each is a COPY of its closest type (b, h, i_pitch, the gear-spread
	# pattern, every constant above) with ONLY mass, the torque curve (torque, peak_rpm, idle), the gears, the redline and vmax changed;
	# wb is the MODEL's measured wheelbase (geometry: the draw's rear pivot + the steering lock use it), not a tuning knob.
	#  projmx = "Scifi Motorcycle Project_MX" (JonnyMANSON, CC-BY): a hubless hyper-sport ⇒ the SPORT copy, tuned like a 1000 cc
	#    hyper-naked/supersport (Panigale V4 / H2 class): 210 kg wet + 80 kg rider = 290, 135 N·m at 10 500 rpm, 14 000 redline,
	#    6 gears — sport's close spread, a touch taller so the redline in top = vmax 62 m/s (139 mph, sport 58).
	#  cyberpunk = "Moto Cyberpunk" (N1rvast, CC-BY): a sleek naked streetfighter ⇒ the STREET copy, tuned like a 900 cc triple
	#    (MT-09 class): 190 kg wet + 80 = 270, 93 N·m at 7 000, 11 000 redline, 6 gears (street has 5) in the same close pattern,
	#    the redline in top = vmax 50 m/s (112 mph, street 40).
	"projmx":  {"mass": 290.0, "torque": 135.0, "peak_rpm": 10500.0, "redline": 14000.0, "idle": 1300.0, "ratios": [12.492, 11.416, 10.441, 9.543, 8.734, 7.980],
		"wb": 1.465, "b": 0.65, "h": 0.70, "vmax": 62.0, "i_pitch": 95.0, "wheel_r": 0.3436, "rake": 24.0, "slipper": true, "engine": "sbk1000rr"},
	"cyberpunk": {"mass": 270.0, "torque": 93.0, "peak_rpm": 7000.0, "redline": 11000.0, "idle": 1200.0, "ratios": [10.824, 9.904, 9.060, 8.276, 7.568, 6.919],
		"wb": 1.630, "b": 0.76, "h": 0.78, "vmax": 50.0, "i_pitch": 85.0, "wheel_r": 0.3004, "rake": 24.0, "engine": "naked1000"},
	# (bikes9cimp-1126, list Deploy 9C) Zeke 11-26 "a realistic weight and then an engine math for it": each a COPY of its closest type
	# with mass, geometry (wb / wheel_r = the model's measured axles) and the engine class matched to its LOOK; the cruiser copies'
	# gears are the cruiser's × (wheel_r / 0.346): geared for their smaller tyres, the same road speed per rpm (moto_sim_unit M2).
	#  cheetax = F61-CheetaX, an armoured streetfighter on fat tyres ⇒ the Moto Cyberpunk copy (naked1000): 225 kg wet (a 1000 naked
	#    ~200 + its armour panels) + 80 kg rider = 305.
	#  gorilla = Gorilla Cruiser ⇒ the CRUISER copy (twin650, the cruiser character): a long hubless cruiser 320 kg wet + 80 = 400.
	#  semyon = the chopper ⇒ the CRUISER copy (twin650): 300 kg wet (a big-twin chopper) + 80 = 380. Its drawn fork is raked 54°, but
	#    the PHYSICS rake is a real long chopper's 38° (rake feeds the front load / steer law; 54° is the art's exaggeration).
	"cheetax": {"mass": 305.0, "torque": 93.0, "peak_rpm": 7000.0, "redline": 11000.0, "idle": 1200.0, "ratios": [10.824, 9.904, 9.060, 8.276, 7.568, 6.919],
		"wb": 1.503, "b": 0.76, "h": 0.78, "vmax": 50.0, "i_pitch": 85.0, "wheel_r": 0.3108, "rake": 30.4, "engine": "naked1000"},
	"gorilla": {"mass": 400.0, "torque": 140.0, "peak_rpm": 3500.0, "redline": 6000.0, "idle": 900.0, "ratios": [8.608, 7.125, 5.969, 4.974, 4.142],
		"wb": 1.722, "b": 0.72, "h": 0.62, "vmax": 45.0, "i_pitch": 170.0, "wheel_r": 0.2965, "rake": 24.0, "engine": "twin650"},
	"semyon": {"mass": 380.0, "torque": 140.0, "peak_rpm": 3500.0, "redline": 6000.0, "idle": 900.0, "ratios": [7.862, 6.508, 5.451, 4.543, 3.783],
		"wb": 1.893, "b": 0.72, "h": 0.62, "vmax": 45.0, "i_pitch": 170.0, "wheel_r": 0.2708, "rake": 38.0, "engine": "twin650"},
	# (bikes9cimp) FLYING bikes = MotoHover (moto_hover.gd), picked by "lift" (N, the lift fans' full thrust): the STREET copy (the kinematic
	# bike: its engine, gears, lean-turns) + lift. Thrust/weight 1.6 = a manned multirotor / hoverbike class (0.6 g spare to climb).
	#  alet = Alet Hoverbike: 230 kg (a two-seat-size hoverbike: 4 ducted rings + batteries) + 80 = 310; lift 310 × 9.81 × 1.6 = 4866 N.
	"alet": {"mass": 310.0, "torque": 62.0, "peak_rpm": 7000.0, "redline": 10500.0, "idle": 1200.0, "ratios": [11.923, 10.929, 10.035, 9.240, 8.475],
		"wb": 1.60, "b": 0.76, "h": 0.78, "vmax": 40.0, "i_pitch": 85.0, "wheel_r": 0.308, "rake": 25.0, "lift": 4866.0},
	#  cozydino = CozyDino Hover Bike: a light two-rotor bike, 180 kg + 80 = 260; thrust/weight 1.7 ⇒ lift 4336 N; the street copy.
	#  rocket = The Rocket: one front turbine, 200 kg + 80 = 280; a jet's thrust/weight 1.8 ⇒ 4944 N; the SPORT copy (≈ the sbk1000rr class's
	#    114 N·m peak: the kinematic bike reads SPECS, not data/moto_engines.json — an engine class means the tyre body, MotoBody).
	#  madracer = Mad racer: a big rusty racer, 380 kg + 80 = 460; thrust/weight 1.4 (the slowest climber) ⇒ 6318 N; the sport copy.
	#  The sport copies' b / h = 1.2 / 0.4: a hover bike has no rear contact to wheelie about (the sport's 0.65 / 0.70 power-wheelied
	#  The Rocket into a loop-out in the air, moto_hover_unit H7).
	"cozydino": {"mass": 260.0, "torque": 62.0, "peak_rpm": 7000.0, "redline": 10500.0, "idle": 1200.0, "ratios": [11.923, 10.929, 10.035, 9.240, 8.475],
		"wb": 1.60, "b": 0.76, "h": 0.78, "vmax": 40.0, "i_pitch": 85.0, "wheel_r": 0.308, "rake": 25.0, "lift": 4336.0},
	"rocket": {"mass": 280.0, "torque": 118.0, "peak_rpm": 9500.0, "redline": 13000.0, "idle": 1300.0, "ratios": [10.077, 9.216, 8.428, 7.705, 7.045, 6.440],
		"wb": 1.60, "b": 1.20, "h": 0.40, "vmax": 58.0, "i_pitch": 95.0, "wheel_r": 0.284, "rake": 24.0, "lift": 4944.0},
	"madracer": {"mass": 460.0, "torque": 118.0, "peak_rpm": 9500.0, "redline": 13000.0, "idle": 1300.0, "ratios": [10.077, 9.216, 8.428, 7.705, 7.045, 6.440],
		"wb": 1.80, "b": 1.20, "h": 0.40, "vmax": 50.0, "i_pitch": 95.0, "wheel_r": 0.284, "rake": 24.0, "lift": 6318.0},
}

var kind := "sport"
var spec: Dictionary
## state
var pos := Vector3.ZERO                   ## the CONTACTS' MIDPOINT on the ground (y = the road under it); (C7) integrated from the REAR contact
var yaw := 0.0
var v := 0.0                              ## forward speed m/s; (C9) REV_MIN … vmax — backwards only by paddling with your feet
var lean := 0.0                           ## rad, + right — the BIKE's lean (what is drawn + streamed)
var pitch := 0.0                          ## rad, wheelie (front up > 0)
var pitch_w := 0.0
var stoppie := 0.0                        ## (C10) rad, the rear lifted over the front contact (> 0 = a stoppie; streamed as a NEGATIVE pitch)
var stoppie_w := 0.0
var gear := 1                             ## 0 = N
var rpm := 0.0
var fallen := false
var fall_why := ""
var sliding := false                      ## the REAR tyre is locked / over its grip (C11)
var front_locked := false                 ## (C10/C12) the front is over its grip (ABS off)
var yaw_rate := 0.0
var steer := 0.0                          ## (C1) rad, + = the front turned RIGHT: the real steering angle δ in the STEER regime
var steer_vis := 0.0                      ## (wheels9b-1125) rad, + = the front wheel turned RIGHT: the angle the bars + fork + front wheel are DRAWN at
var regime := "steer"                     ## (C2) "steer" (bars steer directly) / "lean" (bars countersteer) — latched with hysteresis
var regime_flips := 0                     ## (tests / the dash + haptic tick) how many times the latch switched
var accel := 0.0                          ## m/s² along the bike, last step (the load transfer uses it next step)
var backing := false                      ## (C9) paddling backwards
var auto_shift := true
## (fix9cbike, Zeke VR 11-26 14:21/14:30/14:31) the ENGINE runs: off = no torque, no idle, rpm 0 (the bike rolls like it's in N). A bare
## sim runs (units); Moto parks every bike OFF, the dash key turns it on/off, and losing the rider turns it off (Moto.rider)
var engine_on := true
## RIDER ASSISTS (Zeke 11-25, the REAL-PHYSICS RULE: wheelies, stoppies and crashes EMERGE — no clamps that fake them). Each assist is
## a PHYSICAL system a real bike has, acting on a real input (engine torque / brake pressure), never on the pitch itself:
var wheelie_control := false              ## an ECU anti-wheelie THROTTLE CUT (see WC_DEG): the engine's torque, not the pitch. OFF by default
var stoppie_control := false              ## an ABS rear-lift mitigation (front brake pressure eased below the lift line). OFF by default
var cornering_abs := true                 ## (C12) front ABS incl. cornering: front brake capped at the friction circle. ON (real bikes have it)
var bar_x := 0.25                         ## m, half the grip spacing (Moto sets it from its model): the bar angle ↔ grip push
var _latch_t := 0.0
var _engine_w := 0.0                      ## engine rad/s (free when the clutch is in)
var _clutch_prev := 0.0
var _dump_t := 0.0
var _dump_tq := 0.0
const DUMP_S := 0.15
const WC_DEG := 3.0                       ## the anti-wheelie throttle cut starts at this predicted pitch (fully shut 8° later)
const CLUTCH_CAP := 1.5                   ## a clutch slips past ~1.5 × the engine's peak torque (it can't pass a bigger dump spike)

func _init(k := "sport") -> void:
	kind = k if SPECS.has(k) else "sport"
	spec = SPECS[kind]
	rpm = float(spec.idle); _engine_w = rpm * TAU / 60.0
	auto_shift = spec.get("cvt", false) or auto_shift

## (A19) this bike's rolling radius (the measured model, moto.gd MODELS[kind].rig r) — the gearing AND the spin use it
func wheel_r() -> float: return float(spec.get("wheel_r", WHEEL_R))

func fwd() -> Vector3: return Vector3(-sin(yaw), 0.0, -cos(yaw))
func gears() -> int: return (spec.ratios as Array).size()
func mph() -> float: return v * 2.23694

## the ground speed at the redline in gear g (clutch out)
func v_at_redline(g: int) -> float:
	if g <= 0: return 0.0
	return float(spec.redline) * TAU / 60.0 * wheel_r() / float(spec.ratios[g - 1])

func torque_at(r: float) -> float:
	## a smooth hump: 60 % at idle, 100 % at peak, 80 % at the redline, 0 past it (the rev limiter)
	var idle: float = spec.idle; var pk: float = spec.peak_rpm; var red: float = spec.redline
	if r >= red: return 0.0
	var k: float
	if r <= pk: k = 0.6 + 0.4 * clampf((r - idle) / maxf(pk - idle, 1.0), 0.0, 1.0)
	else: k = 1.0 - 0.2 * clampf((r - pk) / maxf(red - pk, 1.0), 0.0, 1.0)
	return float(spec.torque) * k

## the foot lever: the REAL sequential pattern 1 – N – 2 – 3 – … – top (Zeke VR 11-26 14:25): N sits between 1st and 2nd, 1st is
## DOWN from N, 2nd…top UP; the ends hold. One click moves one step (from 2nd, down = N, down again = 1st).
func shift(d: int) -> void:
	if gears() == 1: gear = 1; return
	var seq: Array = [1, 0] + range(2, gears() + 1)
	gear = seq[clampi(seq.find(gear) + signi(d), 0, seq.size() - 1)]

func neutral() -> void: gear = 0

## inp: throttle 0..1, front 0..1, rear 0..1,
##      lean −1..1 = the turn the rider ASKS for (desktop A/D, left stick X, bots; + right) — "the way I want to go" in BOTH regimes,
##      bars (rad) = the REAL bar angle β from the hands (C1, moto9c; + = bars turned RIGHT = right grip pulled back; 0 = no hands):
##            STEER regime ⇒ the front wheel points where the bars point; LEAN regime ⇒ countersteer (push right = lean right),
##      body −1..1 = the rider's hip/head offset (+ right; VR: low-passed + dead-zoned by MotoControls.body_filter, C5),
##      clutch 0..1 (1 = lever pulled in = disengaged), back (bool, C9) = paddle backwards with your feet
## ★ ZEKE'S REAL-PHYSICS RULE (11-25): wheelies, stoppies, slides and crashes EMERGE from torque / gear / mass / load transfer / tyre
##   grip. Nothing below clamps the pitch, the lean or the decel to fake a behaviour; the assists act on engine torque / brake force,
##   the way a real ECU / ABS does, and the two that would stop a stunt are OFF by default.
func step(dt: float, inp: Dictionary) -> void:
	if dt <= 0.0 or fallen: return
	var thr := clampf(float(inp.get("throttle", 0.0)), 0.0, 1.0)
	var fb := clampf(float(inp.get("front", 0.0)), 0.0, 1.0)
	var rb := clampf(float(inp.get("rear", 0.0)), 0.0, 1.0)
	var ask := clampf(float(inp.get("lean", 0.0)), -1.0, 1.0)
	var beta := clampf(float(inp.get("bars", 0.0)), -MAX_STEER, MAX_STEER)
	var body := clampf(float(inp.get("body", 0.0)), -1.0, 1.0)
	var clutch_in := clampf(float(inp.get("clutch", 0.0)), 0.0, 1.0)
	var cvt: bool = spec.get("cvt", false)
	var m: float = spec.mass
	var b: float = spec.b; var h: float = spec.h; var L: float = spec.wb
	var r_w := wheel_r()
	var rake := deg_to_rad(float(spec.get("rake", 25.0)))
	# ── (C9) PADDLE BACK: stopped, throttle shut, the rider pushes with their feet ⇒ a walk backwards (brakes off while paddling)
	backing = bool(inp.get("back", false)) and v < 0.5 and thr < 0.05
	if backing: fb = 0.0; rb = 0.0
	# (assist, OFF by default) an ECU anti-wheelie (IMU pitch + pitch RATE, like Ducati DWC / Yamaha LIF): it closes the THROTTLE as
	# the front's predicted pitch (θ + 0.3 s·θ') passes WC_DEG — the engine then brakes the rear like a shut throttle does. Torque only:
	# the pitch is never touched, so a big enough clutch dump still lifts it.
	if wheelie_control: thr *= 1.0 - clampf((pitch + 0.3 * pitch_w - deg_to_rad(WC_DEG)) / deg_to_rad(8.0), 0.0, 1.0)
	if cvt: clutch_in = 1.0 if v < 2.0 and thr < 0.05 else 0.0     # a moped's centrifugal clutch (no lever ⇒ no clutch dump, item 6)
	var ratio: float = float(spec.ratios[gear - 1]) if gear > 0 else 0.0
	if cvt and gear > 0: ratio = lerpf(float(spec.ratios[0]), float(spec.cvt_hi), clampf(v / float(spec.vmax), 0.0, 1.0))
	var engage := (1.0 - clutch_in) if gear > 0 else 0.0
	# ── ENGINE + CLUTCH
	var w_wheel := v / r_w
	var w_locked := w_wheel * ratio
	var idle_w: float = float(spec.idle) * TAU / 60.0
	var red_w: float = float(spec.redline) * TAU / 60.0
	var t_peak: float = float(spec.torque)
	if not engine_on: thr = 0.0; _engine_w = idle_w                  # (fix9cbike) off: nothing turns the crank (it restarts at idle)
	var t_eng := torque_at(_engine_w * 60.0 / TAU) * maxf(thr, 0.08 if _engine_w < idle_w * 1.2 else 0.0) if engine_on else 0.0
	var drive := 0.0                         # N at the rear contact (+ forward; engine braking makes it −)
	if engage > 0.95:
		# clutch fully out: engine locked to the wheel (stall-proof: it can't fall under idle — a slipping launch, simplified)
		# (item 6, moto9c) a CLUTCH DUMP = the lever SNAPPED out (a manual bike only: a CVT's centrifugal clutch has no lever). The flywheel's
		# surplus spin is SHARED with the bike (momentum: the engine drops only by M/(M + I·(ratio/r)²) of the gap — before, it handed the
		# whole gap over, 1.5× too much), and no clutch passes more than CLUTCH_CAP × the engine's peak torque, so it lasts as long as that
		# takes. A snap at idle is a lurch; a snap at 6 000 rpm is a wheelie — from the numbers, not from an rpm rule.
		if not cvt and _clutch_prev > 0.6 and _engine_w > w_locked + 50.0:
			var i_r := FLY_I * pow(ratio / r_w, 2.0)
			var dw := (_engine_w - w_locked) * m / (m + i_r)
			var imp := FLY_I * dw                                       # N·m·s at the crank
			_dump_tq = minf(imp / DUMP_S, CLUTCH_CAP * t_peak); _dump_t = imp / maxf(_dump_tq, 1e-3)
		var dump := _dump_tq if _dump_t > 0.0 else 0.0
		_dump_t -= dt
		_engine_w = maxf(w_locked, idle_w)
		var slip_launch := w_locked < idle_w                       # below idle in gear: the clutch slips, engine at idle..peak
		if slip_launch: _engine_w = lerpf(idle_w, float(spec.peak_rpm) * TAU / 60.0 * 0.55, thr)
		var t_crank := torque_at(_engine_w * 60.0 / TAU) * thr + dump
		drive = t_crank * ratio / r_w
		# (C13) ENGINE BRAKING: throttle shut, in gear, clutch out — the engine's pumping + friction drag the rear wheel
		if not cvt and not slip_launch and v > 0.5:
			var f_eb := (EB_LO + EB_HI * rpm / float(spec.redline)) * t_peak * (1.0 - clampf(thr / 0.15, 0.0, 1.0)) * ratio / r_w
			if spec.get("slipper", false): f_eb = minf(f_eb, SLIPPER_G * m * G)   # the slipper clutch slips past this
			drive -= f_eb
	else:
		# clutch in (or partly): the engine revs free; a partial clutch passes a share of the torque
		var load := engage * ratio
		_engine_w += (t_eng - 0.02 * _engine_w - 8.0 * (1.0 - thr)) / FLY_I * dt
		_engine_w = clampf(_engine_w, idle_w, red_w)
		if engage > 0.0 and gear > 0:
			drive = torque_at(_engine_w * 60.0 / TAU) * thr * engage * ratio / r_w
			_engine_w = lerpf(_engine_w, maxf(w_locked, idle_w), clampf(engage * load * dt * 0.8, 0.0, 1.0))
	if _engine_w >= red_w - 1.0: drive = minf(drive, 0.0)        # the rev limiter
	_clutch_prev = clutch_in
	rpm = _engine_w * 60.0 / TAU if engine_on else 0.0
	# ── LOADS (C10/C11) + GRIP: the static split + the load transfer of THIS tick's net force (N_f = m·g·b/L − m·a·h/L), solved by a
	# 3-pass fixed point (the forces set a, a sets the loads, the loads cap the forces) — a hard front stop unloads the rear, a launch
	# loads it. (C12) THE FRICTION CIRCLE: a leaned tyre spends μ·N·tanφ on cornering; what is left for drive / brakes is N·√(μ² − tan²φ).
	var k_c := sqrt(maxf(MU * MU - pow(tan(absf(lean)), 2.0), 0.0))
	var drive_d := drive
	var f_front_d := fb * FRONT_G * m * G
	var f_rear_d := rb * REAR_G * m * G
	if pitch > 0.02: f_front_d = 0.0                                # the front is in the air
	if stoppie > 0.02: f_rear_d = 0.0; drive_d = 0.0                # the rear is in the air
	var vs := signf(v) if absf(v) > 0.01 else 0.0
	var drag := (RHO_CDA * v * v + ROLL_RES * m * G) * vs
	if stoppie_control and f_front_d > 0.0:                         # (assist, OFF by default) ABS rear-lift mitigation: front pressure eased
		# so the total decel (brakes + drag + engine braking) stays under 0.95 × the lift line, and let off further if the rear lifts anyway
		f_front_d = minf(f_front_d, maxf(0.95 * m * G * (L - b) / h - f_rear_d - drag + drive_d, 0.0))
		if stoppie > 0.002: f_front_d *= 0.5
	var a_est := accel
	var f_front := 0.0; var f_rear := 0.0
	var n_front := 0.0; var n_rear := 0.0; var grip_r := 0.0; var grip_f := 0.0
	for it in 3:
		n_front = clampf(m * G * b / L - m * a_est * h / L, 0.0, m * G)
		n_rear = m * G - n_front
		if pitch > 0.005: n_rear = m * G; n_front = 0.0             # front up: all the weight on the rear
		if stoppie > 0.005: n_front = m * G; n_rear = 0.0           # rear up: all of it on the front
		grip_r = k_c * n_rear; grip_f = k_c * n_front
		drive = minf(drive_d, grip_r)                               # wheelspin: the tyre passes only its grip
		f_front = minf(f_front_d, grip_f)
		# the rear brake and the engine braking pull on the SAME tyre: together they get the rear's grip
		var eb_d := maxf(-drive_d, 0.0); var rr := f_rear_d + eb_d
		var kr := minf(1.0, grip_r / rr) if rr > 0.0 else 1.0
		f_rear = f_rear_d * kr
		if drive_d < 0.0: drive = -eb_d * kr
		a_est = (drive - (f_front + f_rear) * vs) / m
	sliding = false; front_locked = false
	if f_front_d > grip_f:
		if cornering_abs: f_front = grip_f                          # ABS holds the front at its peak grip (incl. leaned: the circle)
		elif v > 1.0:
			front_locked = true; f_front = grip_f * SLIDE_MU
			if absf(lean) > deg_to_rad(10.0): fall("lowside (front locked leaned %.0f°)" % rad_to_deg(absf(lean))); return
	# (C11) the REAR locks when its brake asks more than its DYNAMIC load can give (a hard front stop unloads it). The rear has no ABS
	# here on purpose (a supermoto-style rear: Zeke 20:59 "rear brake lets you slide the bike")
	var rear_d := f_rear_d + maxf(-drive_d, 0.0)
	if rear_d > grip_r and rear_d > 0.0 and v > 1.0:                # locked (brake) or hopping (a big downshift without a slipper)
		f_rear *= SLIDE_MU; sliding = true
		if drive < 0.0: drive *= SLIDE_MU                           # (the engine's drag on a sliding tyre: the same sliding grip)
	var brake := (f_front + f_rear) * vs
	# ── LONGITUDINAL
	var a := (drive - drag - brake) / m
	var v0 := v
	v += a * dt
	if v0 > 0.0 and v < 0.0 and drive <= 0.0: v = 0.0               # brakes + drag stop a bike; they never push it backwards
	if v0 < 0.0 and v > 0.0 and drive <= 0.0: v = 0.0
	if backing: v = move_toward(v0, REV_V, REV_ACC * dt)            # (C9) the feet walk it back (they set the pace, not the rolling drag)
	v = clampf(v, REV_MIN, float(spec.vmax) * 1.02)                 # (the city cap: the redline in top already sits ~here)
	accel = (v - v0) / dt
	# ── AUTO SHIFT
	if auto_shift and gear > 0 and gears() > 1 and not cvt:
		if rpm > float(spec.redline) * 0.92 and gear < gears(): gear += 1
		elif gear > 1 and v_at_redline(gear - 1) * 0.70 > v and rpm < float(spec.redline) * 0.45: gear -= 1
	if auto_shift and gear == 0: gear = 1
	_latch(dt, beta, L)
	# ── LEAN (roll) + YAW (turning)
	var yr := 0.0                                                   # + = turning RIGHT (yaw_rate = −yr)
	var av := absf(v)
	var yr_cap := minf(av / (L / tan(MAX_STEER)), G * tan(MAX_LEAN) / maxf(av, 0.1))   # never tighter than the lock nor the lean limit
	var want := 0.0
	var lean_prev := lean
	if regime == "steer":
		# (C1) the bars steer directly: δ = β (hands) + the asked turn (stick / keys, rate-capped A21); past 35 mph still latched here,
		# δ is capped at the lean limit's angle so it can't flip the bike
		var d_t := steer_ask(ask, beta, L, rake)
		if v > STEER_CAP_V:
			var dcap := atan(L * G * tan(MAX_LEAN) / (v * v)); d_t = clampf(d_t, -dcap, dcap)
		steer = d_t if absf(beta) > 1e-4 else move_toward(steer, d_t, STICK_RATE * dt)
		# the ground steer angle grows with the BIKE's lean (Cossalter ch. 1): Δ = atan(tanδ·cosε / cosφ) — counter-lean tightens ~10 %
		var gd := atan(tan(steer) * cos(rake) / maxf(cos(lean), 0.2))
		yr = clampf(v * tan(gd) / L, -yr_cap, yr_cap)
		# (C3) the lean the turn itself needs: the combined CG balances at tanφ_cg = v·ψ'/g (small at walking pace) …
		var phi_cg := atan(v * yr / G)
		# (C4) … and counter-leaning (body to the OUTSIDE) puts the BIKE up to COUNTER_DEG further in, the CG unchanged
		var turn := signf(steer) if absf(steer) > 0.02 else 0.0
		var c := clampf(-body * turn, 0.0, 1.0)
		var sv := lerpf(STAND_V, STAND_V_COUNTER, c)
		var stand := clampf((v - sv) / 3.0, 0.0, 1.0)              # 0 at rest (feet down) → 1 at a running pace
		want = (phi_cg + turn * c * deg_to_rad(COUNTER_DEG)) * stand
	else:
		var x := bar_lean(beta)
		# (C5) the body: hanging off moves the CG ≤ BODY_CG_DEG in and the bike leans BODY_HANG_DEG less (counted ONCE, here)
		var phi_cg_t := clampf(clampf(ask + x, -1.0, 1.0) * MAX_LEAN + body * deg_to_rad(BODY_CG_DEG), -MAX_LEAN, MAX_LEAN)
		want = clampf(phi_cg_t - body * deg_to_rad(BODY_HANG_DEG), -MAX_LEAN, MAX_LEAN)
		steer = 0.0
	var dl := clampf((want - lean) * dt / ROLL_TAU, -ROLL_RATE * dt, ROLL_RATE * dt)
	lean = clampf(lean + dl, -MAX_LEAN, MAX_LEAN)
	if regime == "lean":
		var phi_cg := lean + (body * deg_to_rad(BODY_HANG_DEG))
		yr = clampf(G * tan(phi_cg) / maxf(av, 0.5), -yr_cap, yr_cap)   # balanced lean: R = v²/(g tanφ_cg)
	if sliding and absf(lean) > deg_to_rad(8.0): yr += signf(lean) * minf(0.6, v * 0.03)    # the rear steps out into the slide
	yaw_rate = -yr                                                 # lean RIGHT ⇒ turn right ⇒ ψ decreases (−Z forward, +Y up)
	# (spec §3.2) the DRAWN steer: STEER = the real δ; LEAN = the steady δ_ss = atan(L·ψ'·cosφ / (v·cosε)) (≈ 1° at speed) + the
	# countersteer flick δ_cs = −k·φ̇ (the front turns the "wrong" way for a moment as the bike rolls in) — visual only (A10)
	if regime == "steer": steer_vis = steer
	else:
		var phid := (lean - lean_prev) / dt
		steer_vis = clampf(atan(L * yr * cos(lean) / (maxf(av, 0.5) * cos(rake))) - 0.02 * phid, -MAX_STEER, MAX_STEER)
	# ── (C7) MOVE: the REAR contact rolls along the heading (no sideslip: a rear tyre doesn't scrub) and the bike hangs off it — the
	# midpoint (pos) then tracks OUTSIDE the rear, as on a real bike in a U-turn. At speed the difference is < 1°.
	var f0 := fwd()
	var pr := pos - f0 * L * 0.5
	yaw += yaw_rate * dt
	pr += f0 * v * dt
	pos = pr + fwd() * L * 0.5
	# ── PITCH (wheelie) about the rear contact (d'Alembert): the NET push at the rear contact (drive − drag − rear brake) acts through the
	# CG height h against the weight's lever b: torque = (drive − drag − f_rear)·h − weight·(b·cosθ − h·sinθ). NO pitch clamp (item 4,
	# moto9c: the old 25° "wheelie control" clamp is gone): past the balance point atan(b/h) (43° sport) the weight helps it over, and
	# only the rear brake (all the weight is on the rear ⇒ it bites hard) or the engine braking of a shut throttle can bring it back.
	# + (a dump) the torque the tyre CAN'T pass spins the rear wheel up; its reaction on the chassis (chain / swingarm) is nose-up — that
	# angular momentum is what gets a long low cruiser's front up on a clutch-up (its b/h 1.16 sits under the tyre's μ 1.2, so the push
	# alone barely lifts it). Only while the dump lasts: steady wheelspin passes no extra torque.
	var spin_up := maxf(drive_d - grip_r, 0.0) * r_w if _dump_t > 0.0 else 0.0
	var lift_t := (drive - drag - f_rear * vs) * h + spin_up - m * G * (b * cos(pitch) - h * sin(pitch))
	if stoppie > 0.0 or (pitch <= 0.0 and lift_t < 0.0): pitch = 0.0; pitch_w = 0.0
	else:
		pitch_w += lift_t / float(spec.i_pitch) * dt
		pitch_w *= exp(-1.5 * dt)
		pitch += pitch_w * dt
		if pitch < 0.0: pitch = 0.0; pitch_w = 0.0
	if pitch > deg_to_rad(LOOP_DEG): fall("looped out"); return
	# ── (C10) STOPPIE about the FRONT contact: the net decelerating force through h against the weight's lever (L − b) in front of the
	# CG: torque = F_dec·h − weight·((L − b)·cosθ − h·sinθ). The rear lifts when decel > g·(L − b)/h (1.17 g sport); past the balance
	# point atan((L − b)/h) it goes over (an endo). Brakes vanish when the bike stops, so a stoppie comes down by itself at 0 mph.
	var f_dec := (f_front + f_rear) * vs + drag - drive
	var stop_t := f_dec * h - m * G * ((L - b) * cos(stoppie) - h * sin(stoppie))
	if pitch > 0.0 or (stoppie <= 0.0 and stop_t < 0.0): stoppie = 0.0; stoppie_w = 0.0
	else:
		stoppie_w += stop_t / float(spec.i_pitch) * dt
		stoppie_w *= exp(-1.5 * dt)
		stoppie += stoppie_w * dt
		if stoppie < 0.0: stoppie = 0.0; stoppie_w = 0.0
	if stoppie > deg_to_rad(ENDO_DEG): fall("endo"); return

## (C2) THE REGIME LATCH: STEER below 22 mph, LEAN above 26 mph — switched only with the bars near centre for LATCH_S, so the
## switch can never make a yaw step (A22). (motobody: shared with MotoBody)
func _latch(dt: float, beta: float, L: float) -> void:
	_latch_t = _latch_t + dt if absf(beta) < LATCH_BARS else 0.0
	var want_reg := regime
	if regime == "steer" and v > LEAN_UP_V: want_reg = "lean"
	elif regime == "lean" and v < STEER_DN_V: want_reg = "steer"
	if want_reg != regime and (_latch_t >= LATCH_S or v < STAND_V + 1.0):
		regime = want_reg; regime_flips += 1
		# (A22) no yaw step: entering STEER, δ starts at the angle of the turn already happening (tanδ = tanΔ·cosφ/cosε, tanΔ = L·ψ'/v)
		# so a held stick turn carries straight through the switch
		if regime == "steer":
			var td := L * -yaw_rate / maxf(absf(v), 0.5) * cos(lean) / cos(deg_to_rad(float(spec.get("rake", 25.0))))
			steer = clampf(atan(td), -MAX_STEER, MAX_STEER)

## (C1) the STEER regime's front-wheel angle: the hands' bar angle β (a real bar angle, adds directly) + the stick / key ask, which
## means the SAME turn in both regimes — "as tight as a lean of ask·MAX_LEAN would turn" (ψ' = g·tan(ask·φmax)/v → tanΔ = L·ψ'/v,
## tanδ = tanΔ·cosφ/cosε): full lock at walking pace, ≈ 9° at 22 mph, so a held stick turn carries through the switch (A22)
func steer_ask(ask: float, beta: float, L: float, rake: float) -> float:
	var tan_d := L * G * tan(absf(ask) * MAX_LEAN) / maxf(v * v, 0.25) * cos(lean) / cos(rake)
	return clampf(beta + signf(ask) * minf(atan(tan_d), MAX_STEER), -MAX_STEER, MAX_STEER)

## (A1/C1) the LEAN regime's countersteer: push the right grip FORWARD (β < 0) = lean right; a BAR_DEAD dead zone + a signed-square
## curve (BONELAB's throttle curve) → −1..1 of MAX_LEAN
func bar_lean(beta: float) -> float:
	var bfull := atan(BAR_TRAVEL / (2.0 * bar_x))
	var x := -beta / bfull
	var dz := atan(BAR_DEAD / (2.0 * bar_x)) / bfull
	var xa := clampf((absf(x) - dz) / (1.0 - dz), 0.0, 1.0)
	return signf(x) * xa * xa

## (wheels9b-1125) a WATCHER's drawn steer (no steer on the wire): the kinematic angle from the played-back yaw rate + speed
## (yr = v·tanδ / L ⇒ δ = atan(L·yr / v), signed — backwards rolling flips it, as on a real bike); nil speed ⇒ keep `prev`
static func steer_from_yaw(yaw_rate_: float, v_: float, wb: float, prev: float) -> float:
	if absf(v_) < 0.3: return prev
	return clampf(atan(wb * -yaw_rate_ / v_), -MAX_STEER, MAX_STEER)

func fall(why: String) -> void:
	fallen = true; fall_why = why

## the bike's full visual transform: yaw, then lean about the forward axis, then the wheelie pitch about the rear axle
func basis() -> Basis:
	var bs := Basis(Vector3.UP, yaw)
	bs = bs * Basis(Vector3(0, 0, -1), lean)      # roll about forward (−Z): lean right = right side down
	bs = bs * Basis(Vector3(1, 0, 0), draw_pitch())   # pitch about +X: front (−Z) up (a stoppie = negative)
	return bs

## (C10) the ONE pitch number that is drawn + streamed: + = a wheelie (about the rear contact), − = a stoppie (about the front)
func draw_pitch() -> float: return pitch - stoppie
## (net) set from a streamed pitch (watchers / the server's copy)
func set_draw_pitch(p: float) -> void:
	if p >= 0.0: pitch = p; stoppie = 0.0
	else: pitch = 0.0; stoppie = -p

## (net) the state the rider streams: [pos, yaw, v, lean, pitch (wheelie + / stoppie −), gear, rpm]
func pack() -> Array: return [pos, yaw, v, lean, draw_pitch(), gear, rpm]
func unpack(a: Array) -> void:
	if a.size() < 7: return
	pos = a[0]; yaw = a[1]; v = a[2]; lean = a[3]; set_draw_pitch(a[4]); gear = a[5]; rpm = a[6]
