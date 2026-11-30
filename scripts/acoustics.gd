extends RefCounted
## LOUDSPEAKER PHYSICS (Zeke 10-26: "mic PA range = physics: speaker size/power → max SPL → audible distance — a small table
## speaker ≪ the EDM stage stacks. Do the math"). Research: research/locomotion_daynight_pa_mass_2026-10-26.md §3.
##   level at the listener   L(d) = L1 − 20·log10(d) − α·d        (point source: −6.02 dB per doubling; α = air, ISO 9613-1
##                                                                  2 kHz 20 °C 50 % RH = 9.9 dB/km)
##   audible only while       L > ambient   (the temple ~40 dBA, research §3 masking)
##   masked by music          the EDM stage's own field at the listener raises the floor: a PA voice drowns once
##                            L < N − 3, and is ducked 1.5 dB per dB inside the 0…+10 dB SNR zone (speech needs +10)
##   into the headset         one world reference: a talker's voice 3 m away (58 dB @1 m − 9.5 = 48.5 dB SPL) = game 0 dB,
##                            the same convention the voice players use (unit_size 3). Real SPL above that is COMPRESSED 3:1
##                            and capped at +6 dB (a headset can't play 120 dB, and no game should) — so far range and masking
##                            are exact, and up close "very loud" stays "very loud" without clipping.
## Godot's own attenuation is disabled on these players (its INVERSE_DISTANCE is right, but its max_distance tail is a straight
## line to silence — the old PA halved at 30 m and died at 60). Each client computes its own listener's level every frame.
## Use: const Acoustics = preload("res://scripts/acoustics.gd")

const L_REF := 48.5                 ## dB SPL that plays at game 0 dB
const RATIO := 3.0                  ## compression above L_REF
const CEIL_DB := 6.0
const AIR_DB_PER_M := 0.0099
const AMBIENT_DBA := 40.0
## continuous max SPL at 1 m (dB) — research §3 table (anchor specs; [EST] where a class was estimated)
const CLASSES := {
	"voice": 58.0,                  ## normal speaking voice (ESTA)
	"bt_table": 88.0,               ## Flip-class Bluetooth/table speaker, ~30 W  [EST 88 continuous]
	"bookshelf": 102.0,
	"pa_column": 112.0,             ## Bose L1 Pro8 continuous
	"stage_stack": 130.0,           ## 2×15" + sub class per side (JBL SRX725 136 peak ⇒ ~130 continuous) — the EDM stage stacks
}

static func spl_at(l1: float, d: float) -> float:
	d = maxf(d, 0.25)               # inside a quarter-metre you're at the cone — not a point source
	return l1 - 20.0 * log(d) / log(10.0) - AIR_DB_PER_M * d

## the game dB a real SPL plays at (−80 below the noise floor `floor_db`)
static func game_db(l: float, floor_db := AMBIENT_DBA) -> float:
	if l < floor_db: return -80.0
	var g := (l - L_REF) if l <= L_REF else (l - L_REF) / RATIO
	return minf(g, CEIL_DB)

## extra duck for SPEECH under music (SNR = signal − noise, dB): drowned below −3, 1.5 dB/dB in the 0…+10 zone
static func speech_mask_db(l: float, noise: float) -> float:
	var snr := l - noise
	if snr < -3.0: return -80.0
	if snr < 10.0: return -1.5 * (10.0 - snr)
	return 0.0

## how far a source carries before it falls under the floor (for tests / me)
static func audible_m(l1: float, floor_db := AMBIENT_DBA) -> float:
	var lo := 0.25; var hi := 20000.0
	for _i in 60:
		var mid := sqrt(lo * hi)
		if spl_at(l1, mid) > floor_db: lo = mid
		else: hi = mid
	return lo

## a player whose level this module drives (keeps 3D panning; Godot's distance attenuation off)
static func setup(p: AudioStreamPlayer3D) -> void:
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = 0.0
	p.max_db = CEIL_DB
	p.attenuation_filter_db = 0.0
	p.volume_db = -80.0

## the listener this client hears with (its camera; a headless bot has none → the origin)
static func listener(n: Node) -> Vector3:
	var cam := n.get_viewport().get_camera_3d() if n.is_inside_tree() else null
	if cam: return cam.global_position
	var me = Net.world.player if Net.world else null   # (fix9d2) no camera (Iris's headless body): MY head — the world origin was the old temple
	return (me.get_pose()["head"] as Transform3D).origin if me != null and me.has_method("get_pose") else Vector3.ZERO

## the music sound field at a point: the loudest playing music source there (dB SPL), else the ambient floor
static func noise_at(at: Vector3, sources: Array) -> float:
	var n := AMBIENT_DBA
	for s in sources:
		if not is_instance_valid(s) or not (s is Node3D): continue
		n = maxf(n, spl_at(float(s.get_meta("spl_1m", CLASSES.bt_table)), (s as Node3D).global_position.distance_to(at)))
	return n
