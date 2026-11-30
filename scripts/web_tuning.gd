extends Resource
## WEB TUNING (Zeke + Vale's spec 10-25 §11: "expose thresholds as tuning resources, not magic constants").
## Every threshold the web powers use lives here. The game loads res://data/web_tuning.tres if it exists (edit it in the
## Godot inspector or as text), else these defaults. One shared instance: `WebTuning.get_tuning()` (preload the script).
## (no class_name: new global classes need an editor re-import — preload this file)

# ---------------------------------------------------------------- input (spec §2)
@export_group("Input")
@export var trig_fire := 0.95            ## trigger value that counts as "fully pressed" (analog; runtimes click Touch at ~0.75)
@export var trig_rearm := 0.5            ## …must come back below this before the next shot
@export var trig_off := 0.35             ## below = let go
@export var trig_grab := 0.7             ## a trigger squeeze with something grabbable in reach grabs it
## (10-27, spec §3 "trigger held while punching auto-grabs any object"): a trigger grab is a SQUEEZE ONTO a thing — the
## squeeze must start with it already in reach (or reach it within this window: sloppy timing still grabs), and the hand
## must be slower than a punch. A fist that was ALREADY clenched when it arrived hits, it never grabs.
@export var tgrab_window_s := 0.25
@export var tgrab_max_mps := 1.5         ## palm speed (relative to my head) above this = a strike, not a grab (a reach-and-grab is < ~1 m/s)
@export var grip_on := 0.8               ## (grabrule-1114) UNUSED by the web now — its grip is the game's one grab rule
@export var grip_off := 0.5              ##   (FingerMap.grab_band / rig_xr.grab_held); kept for old tuning files
@export var double_tap_s := 0.4          ## the window for grip / B / Y double taps
@export var size_cycle_s := 0.8          ## double-grip-and-HOLD: normal → large → XL every this long (release = select only)
## SIZE BUZZES (Zeke 10-29: "too quick to tell apart"): normal / large / XL = 1 / 2 / 3 pulses. They were 30 ms buzzes 60 ms
## apart — under ~100 ms the controller's buzzes run together into one "brrt". Now each pulse is long enough to feel
## (60 ms), the gaps clearly empty (120 ms), each size a step stronger, and the hold cycle 0.8 s so an XL train (0.42 s)
## is followed by ≥ 3 gaps' worth of silence before the next size starts — the trains never read as one.
@export var size_pulse_s := 0.06
@export var size_gap_s := 0.12
@export var size_amp: Array[float] = [0.45, 0.6, 0.8]
@export var grab_guard_m := 0.16         ## anything grabbable this close to the palm = you're grabbing (no web, no ball)
@export var cling_r_m := 0.13            ## palm this close to a solid surface: grip clings
@export var tie_r_m := 0.3               ## thumbstick click ties the held strand to a target this close to the hand
@export var strand_grab_r_m := 0.14      ## grip this close to a hanging / constructed strand grabs it
@export var catch_r_m := 0.4             ## a prop reeled in on a web this close to the palm (trigger down) = caught

# ---------------------------------------------------------------- reel + yank (spec §4)
@export_group("Reel and yank")
@export var reel_deadzone := 0.12        ## thumbstick Y below this = hold the length
@export var reel_curve := 1.6            ## response exponent (20 % stick ≈ 0.2 m/s, 100 % = reel_max)
## FULL-STICK REEL SCALES WITH YOUR BODY (Zeke 11-09, VR-243): "~8 m/s at a 70 kg body (150 lb) = the AVERAGE, not a ceiling;
## lighter reels faster, heavier slower, stronger reels a heavy body faster". reel_max_for(kg, strength):
##   reel_avg × (reel_ref_kg / kg)  ← the load: the same pull moves a heavier body slower (a = F / m)
##            × (kg / reel_ref_kg)^⅔ × strength  ← the pull: muscle force ∝ mass^⅔ × the Strength setting — the SAME law
##              strength.gd uses for lifting, normalised to the 70 kg average so the average body at Strength 1 gets exactly 8
##   = reel_avg × (reel_ref_kg / kg)^⅓ × strength, clamped to [reel_floor_mps, reel_cap_mps]. Tiredness (Strength.fatigue_k)
##   comes in through `strength`. 50 kg ≈ 8.9 · 80 kg ≈ 7.65 · 120 kg ≈ 6.7 m/s at Strength 1. The stick CURVE is unchanged.
@export var reel_avg_mps := 8.0          ## full stick at the reference body, Strength 1
@export var reel_ref_kg := 70.0          ## the average body (150 lb)
@export var reel_cap_mps := 10.8         ## never faster: = web_sling MAX_PULL_IN (12) × 0.9, the most the rope shortens per step
                                         ## (web_sling clamps len ≥ distance − MAX_PULL_IN·dt·0.9) — past it the reel would ask
                                         ## for speed the rope never delivers (the rope just sits stretched)
@export var reel_floor_mps := 2.5        ## a very heavy / weak body still reels — slowly (≈ a brisk climb)
@export var pull_dead_mps := 0.8         ## hand speed back along the strand (relative to the HEADSET) below this = just your arm
@export var pull_gain := 7.0             ## every 1 m/s of pull above the dead zone = this many m/s of launch…
@export var fling_max_mps := 22.0        ## …capped (Project Demigod's zip tops out ~15 m/s, ×1.25 in slow-mo)
@export var pull_end_mps := 0.4          ## the stroke ends when the hand slows below this
@export var pull_cooldown_s := 0.25      ## a new stroke can't start until this long after the last one ended (noise)

# ---------------------------------------------------------------- strands (spec §3, §4, §6)
@export_group("Strands")
@export var web_speed_mps := 120.0       ## a strand's tip in flight
@export var loose_life_s := 10.0         ## a released swing strand hangs from its anchor this long (grabbing pauses it)
@export var line_strength_n := 12000.0   ## one strand's breaking tension (≈ 3.7 mm of dragline silk at 1.1 GPa)
@export var line_tau_s := 0.3            ## tension is smoothed over this (silk stretches ~27 % before it fails)
@export var fray_start := 0.6            ## tension above this fraction of the (remaining) strength frays the strand…
@export var fray_rate := 0.35            ## …losing this fraction of its strength per second at full overload (never heals)
@export var compliance_m_per_kn := 0.002 ## constructed strands stretch this much per kN (near-inextensible)
@export var max_constructed := 120

# ---------------------------------------------------------------- web balls (spec §5)
@export_group("Web balls")
@export var ball_arrive_s := 0.35        ## launch speed = aim-ray distance / this (consistent arrival time)…
@export var ball_min_mps := 12.0         ## …clamped to these
@export var ball_max_mps := 60.0
@export var ball_kg := 0.05              ## a normal ball (large ×2.5, XL ×5 material)
@export var impact_cap_ns := 2.0         ## the most impulse a normal ball delivers on impact (×size material, ≤ 3×)
@export var ball_life_s := 3.0
@export var size_material := [1.0, 2.5, 9.0]   ## material per size: normal, large, extra-large (10-29: the XL NET carries ~2× the old XL)
@export var size_radius_m := [0.08, 0.13, 0.45] ## patch reach per size (10-29 Zeke: the XL one "should almost be like a NET" — 0.45 m)
@export var size_links := [1, 3, 9]      ## adhesive contact links per size (each carries one blob's strength × material/links)

# ---------------------------------------------------------------- glue (spec §5, §7)
@export_group("Glue")
@export var blob_strength_n := 1550.0    ## one normal blob (≈ 1.4 mm² of silk at 1.1 GPa; a car on a wall by its roof seam needs 12)
@export var blob_lever_m := 0.06         ## twist strength = strength × this
@export var sticky_stretch_m := 0.02     ## sticky: stretches this much at full strength (stiff)
@export var elastic_stretch_m := 0.12    ## elastic: much more stretch + rebound…
@export var elastic_strength := 0.6      ## …and less adhesion (× blob strength)
@export var glue_life_s := 120.0         ## Zeke: "about 2 minutes"
@export var glue_fade_s := 10.0          ## weakening over the last this many seconds
@export var residue_s := 8.0             ## torn glue leaves residue on both sides this long
@export var peel_mps := 1.8              ## an UNPOWERED hand stuck in sticky web peels free when pulled away this fast…
@export var peel_m := 0.22               ## …or this far from where it stuck

# ---------------------------------------------------------------- jumps + wall running (spec §8)
@export_group("Jumps and wall running")
@export var jump_tap_mps := 2.9          ## a tap (≈ the old XR Tools jump: ~0.45 m)
@export var jump_human_mps := 4.2        ## held fully, no power (~0.9 m)
@export var jump_powered_mps := 9.0      ## held fully, web power (~4 m)
@export var jump_charge_s := 0.8         ## hold this long for the full jump
@export var jump_tap_s := 0.15           ## shorter than this = a tap
@export var wr_dist_m := 0.75            ## a wall this close (beside me) can be run on
@export var wr_min_mps := 5.0            ## tangential speed needed to start (no power)
@export var wr_min_powered_mps := 4.0    ## …with the web power
@export var wr_max_angle_deg := 35.0     ## approach angle into the wall: steeper (head-on) never starts a wall run
@export var wr_decay := 2.5              ## m/s² speed lost along the wall (no power)…
@export var wr_decay_powered := 0.6      ## …with the power
@export var wr_exit_mps := 2.5           ## slower than this = off the wall
@export var wr_sag_mps := 5.0            ## the downward slide speed it sags toward as the run slows
@export var wr_time_human_s := 1.2       ## a human wall run is brief
@export var wr_up_powered_mps := 6.0     ## powered + this fast + moving up at entry = run UP the wall
@export var wall_jump_out_mps := 4.5     ## a wall jump pushes away from the wall this fast (plus up, keeping momentum)
@export var human_wall_jumps := 2        ## a human gets ~2 good wall jumps…
@export var human_wall_jump_fade := 0.4  ## …then they're this much as strong (powered: no fatigue)

static var _t: Resource
static func get_tuning() -> Resource:
	if _t == null:
		if ResourceLoader.exists("res://data/web_tuning.tres"): _t = load("res://data/web_tuning.tres")
		if _t == null: _t = load("res://scripts/web_tuning.gd").new()
	return _t

## full-stick reel speed (m/s) for a body of `kg` at `strength` (the Strength setting × tiredness) — see reel_avg_mps
func reel_max_for(kg: float, strength: float) -> float:
	var m: float = maxf(kg, 1.0)
	return clampf(reel_avg_mps * (reel_ref_kg / m) * pow(m / reel_ref_kg, 2.0 / 3.0) * maxf(strength, 0.0), reel_floor_mps, reel_cap_mps)

## the curved analog reel: thumbstick y (−1 … 1) → m/s (+ = reel IN); `max_mps` = this body's full stick (reel_max_for)
func reel_rate(y: float, max_mps: float = -1.0) -> float:
	var a: float = abs(y)
	if a < reel_deadzone: return 0.0
	if max_mps < 0.0: max_mps = reel_avg_mps
	return sign(y) * pow((a - reel_deadzone) / (1.0 - reel_deadzone), reel_curve) * max_mps

func fling_speed(pull_mps: float) -> float:
	return clamp((pull_mps - pull_dead_mps) * pull_gain, 0.0, fling_max_mps)
