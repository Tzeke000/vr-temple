class_name Moto
extends CharacterBody3D
## A DRIVABLE MOTORCYCLE (moto9-1123, DK-9-6 — Zeke VR 11-21 20:57 "motorcycles before cars", Deploy 9).
## The physics is MotoSim (pure, unit/moto_sim_unit.gd); this node is the bike in the world: its look (Zeke's futuristic Meshy
## bikes, assets/vehicles/moto/, or a clean primitive stand-in), its collider, the swept move through the city, the seat the rider
## sits on, the holo dash (moto_dash.gd, dash9-1125; MPH · GEAR · RPM, Zeke 21:01), the engine sound, and carrying the rider every physics tick.
##
## WHO SIMULATES (vrgame-multiplayer-architecture §1): the RIDER's machine — like a held prop (Fiedler ownership): the rider's view
## is glued to the bike, so it can't wait for the network. The SERVER owns WHO rides (Motos._mount_up: one rider, in reach, the
## bike free) and clips every streamed state to the bike type's speed cap + a travel budget (Motos._st_up) before relaying it.
## Everyone else plays the stream back 0.1 s behind (the avatar's DELAY), so the rider (their avatar sits on the seat) and the
## bike stay together.
##
## COMFORT (vrgame-interaction-physics §3): the rider's VIEW follows the bike's position and YAW only — never its lean or wheelie
## pitch (no camera roll); the XR Tools vignette (auto mode) narrows the view while moving; accelerations come from the rider's own
## hands (throttle, brakes). The fall-off tumble (Zeke 20:58: realistic by default) is owed — v1 sets the rider down beside the bike.
##
## TUNNELLING: every tick the bike moves with move_and_collide — a SWEPT shape cast (Jolt), so even at the sport bike's 58 m/s
## (0.64 m a tick) it can't pass a wall (moto_world_unit M20). Hitting something above CRASH_V throws the rider off.

const Sim := preload("res://scripts/moto_sim.gd")
const VehicleMirrors := preload("res://scripts/vehicle_mirrors.gd")
const CRASH_V := 9.0                 ## m/s (≈ 20 mph): a head-on hit above this throws the rider off (Zeke 20:57)
const GRIP_R := 0.22                 ## m: a hand this close to a grip + grip pressed = holding the bar
## kind → Zeke's own futuristic Meshy bikes (assets/vehicles/moto/ASSETS.md: decimated to ~38k tris, measured seat + grips, −Z forward,
## wheels on y 0, contacts centred on z 0). (moto9b) + the own-built moped; the primitive stand-in is only the no-file fallback.
const MODELS := {
	"sport":   {"glb": "res://assets/vehicles/moto/neon_rider.glb", "look": "wrap", "len": 2.05, "seat_y": 0.65, "seat_z": 0.28, "peg": [0.17, 0.36, 0.30], "bar_x": 0.25, "bar_y": 0.74, "bar_z": -0.41, "w": 0.63, "dash": [0.865, -0.33, 1.15],
		"rig": {"f": [0.2857, -0.7461, 0.285], "r": [0.2832, 0.7328, 0.284], "rake": 35.2}},
	"cruiser": {"glb": "res://assets/vehicles/moto/ionstorm.glb", "look": "strata", "len": 2.35, "seat_y": 0.84, "seat_z": 0.48, "peg": [0.36, 0.32, -0.45], "bar_x": 0.37, "bar_y": 0.94, "bar_z": -0.07, "w": 0.88, "dash": [1.085, 0.0, 1.0],
		"rig": {"f": [0.3420, -0.8273, 0.343], "r": [0.3550, 0.8246, 0.346], "rake": 28.0, "bars": [0.94, -0.07]}},
	"street":  {"glb": "res://assets/vehicles/moto/cyber_bike.glb", "look": "strata", "len": 2.35, "seat_y": 0.69, "seat_z": 0.40, "peg": [0.2, 0.3, 0.05], "bar_x": 0.24, "bar_y": 0.717, "bar_z": -0.282, "w": 0.66, "dash": [0.875, -0.15, 1.1],
		"mirrors": {"c": [[-0.241, 0.8162, -0.3296], [0.241, 0.8162, -0.3296]], "half": [0.044, 0.021]},
		"rig": {"f": [0.3038, -0.8719, 0.293], "r": [0.3049, 0.8776, 0.308], "rake": 24.0, "bars": [0.717, -0.282]}},
	# (mirrors9b-1124) "mirrors": the glass of each mirror head — its flat REAR face (normal +Z, toward the rider), centre + ellipse
	# half-axes, measured off the exported GLB (Cyber Bike bar_metal heads: flat at z −0.3296, x ±0.197…0.285, y 0.795…0.837; moped
	# moped_body heads: flat at z −0.537, ±0.19…0.29, 1.13…1.18). No "mirrors" = the model has none (sport, cruiser): vehicle_mirrors.gd
	# (moto9b-1124, Zeke 11-24 (b) "no invisible handlebars") the Cyber Bike now has MODELLED clip-on bars, grips, levers + mirrors (grip
	# centres measured off the exported GLB: x ±0.24, was an invisible ±0.22); the moped is a real own-built step-through scooter
	# (ASSETS.md: seat, grips, floorboard feet measured in Blender; wheelbase 1.25 = MotoSim moped wb)
	# (dash9-1125) "dash": [y, z, size k] — the holo dash's centre (model frame) + its size, measured per model so it sits ABOVE the
	# cowling / headset cover (moto_dash_unit DG6: no model triangle between the seated eye and the dash) and reads (DG7); it is
	# turned to face the seated eye (eye_local). moto9's Label3D sat at bar_y + 0.05 — on the Cyber Bike 3 cm INSIDE the cowling.
	"moped":   {"glb": "res://assets/vehicles/moto/moped.glb", "look": "strata", "len": 1.84, "seat_y": 0.786, "seat_z": 0.25, "peg": [0.11, 0.305, -0.12], "bar_x": 0.28, "bar_y": 0.985, "bar_z": -0.519, "w": 0.74, "dash": [1.10, -0.44, 1.0],
		"mirrors": {"c": [[-0.24, 1.155, -0.537], [0.24, 1.155, -0.537]], "half": [0.05, 0.025]},
		"rig": {"f": [0.28, -0.625, 0.28], "r": [0.28, 0.625, 0.28], "rake": 8.6}},
	# (skbikes9b-1125, list Deploy 9B — Zeke's two Sketchfab picks, CC-BY, credits in assets/vehicles/moto/ASSETS.md) data only, the
	# same rig / dash / mirrors as the Meshy bikes; measured off the exported GLBs (scratch_skbikes/bl: classify.py + build.py).
	#  projmx: hubless wheels ⇒ the axles are the TYRES' outer-circle fits (no hub to aim at); hub-centre steering like the Cyber Bike
	#   (rake 24° assumed: no fork tube drawn) — the arm tubes into the front ring + its inner bracket + cables steer with the wheel
	#   (_fork), the clip-ons on their own parallel pivot; its own dash screen was dropped and our STRATA dash sits in its bezel; its
	#   mirror glass (espelho) is on the FAIRING ⇒ "mirrors_on": "body" (the glass doesn't turn with the bars). No pegs modelled:
	#   peg = a sport crouch under the seat. "sfx": the type whose engine recordings it uses (sport / street).
	#  cyberpunk: real bars + bar-end weights (no added bars), no mirrors (Zeke: don't add any); hub-centre steering (its fork arms
	#   reach 0.3 m behind the bar clamp at ~57°: turning them would roll the whole nose sideways), its 44-tri screen dropped for our
	#   WRAP dash; no pegs modelled: peg = mid controls under the seat.
	"projmx":  {"glb": "res://assets/vehicles/moto/projmx.glb", "look": "strata", "sfx": "sport", "len": 2.10, "seat_y": 0.56, "seat_z": 0.25, "peg": [0.17, 0.27, 0.30], "bar_x": 0.225, "bar_y": 0.62, "bar_z": -0.103, "w": 0.61, "dash": [0.84, -0.24, 0.9],
		# (9B, Iris 11-25) working mirrors OFF for now: the fairing mirrors sit low + inboard, so a correctly aimed view is mostly the
		# bike's own tail (mirrorlook L5 0.07 < 0.08). Back in 9C with a clear-view L5 if Zeke wants them: {"c": [[-0.2214, 0.6925, -0.1985],
		# [0.2214, 0.6925, -0.1985]], "half": [0.040, 0.0235]}, "mirrors_on": "body".
		"rig": {"f": [0.2903, -0.7325, 0.2904], "r": [0.3441, 0.7325, 0.3436], "rake": 24.0, "bars": [0.62, -0.103]}},
	"cyberpunk": {"glb": "res://assets/vehicles/moto/cyberpunk.glb", "look": "wrap", "sfx": "street", "len": 2.23, "seat_y": 0.75, "seat_z": 0.38, "peg": [0.20, 0.33, 0.12], "bar_x": 0.263, "bar_y": 0.767, "bar_z": -0.379, "w": 0.65, "dash": [0.88, -0.31, 1.1],
		"rig": {"f": [0.2998, -0.8152, 0.3004], "r": [0.2998, 0.8152, 0.3004], "rake": 24.0, "bars": [0.767, -0.379]}},
	# (bikes9cimp-1126, list Deploy 9C — Zeke's 9C picks, CC-BY, credits in assets/vehicles/moto/ASSETS.md) data only, measured off the
	# exported GLBs (scratch_bikes9cimp/bl2/measure.py: grips = the outer 12 cm of _bars, seat = the dip of the body's centre line).
	# Sizes: the tyres are the anchor (real 17–18" rims: rolling r 0.27–0.32 m); seats are the models' own (CheetaX is a low Batpod-style
	# crouch at 0.49 m — scaling it to a 0.8 m seat would make 0.48 m tyres).
	#  cheetax: F61-CheetaX, its under-belly machine gun cut out (build drop_box); clip-ons on their own pivot; raked fork 30°; WRAP dash
	#   (it has a see-through visor, no screen to sit in).
	#  gorilla: Gorilla Cruiser, hubless both ends ⇒ hub-centre steering, 24° assumed (no fork drawn; the ring's inner bracket steers);
	#   its long nose cowl is body (doesn't turn); 13 materials baked to one atlas.
	#  semyon: "Moto in cyberpunk style", a long-fork chopper: the drawn fork is raked 54° (the rig turns about it); its bars sit
	#   0.2 m behind the fork top ⇒ their own parallel pivot; forward controls.
	"cheetax": {"glb": "res://assets/vehicles/moto/cheetax.glb", "look": "wrap", "sfx": "street", "len": 2.10, "seat_y": 0.49, "seat_z": 0.22, "peg": [0.17, 0.30, 0.30], "bar_x": 0.233, "bar_y": 0.734, "bar_z": -0.257, "w": 0.60, "dash": [0.97, -0.36, 0.85],
		"rig": {"f": [0.2937, -0.7515, 0.2885], "r": [0.3111, 0.7515, 0.3108], "rake": 30.4, "bars": [0.734, -0.257]}},
	"gorilla": {"glb": "res://assets/vehicles/moto/gorilla.glb", "look": "strata", "sfx": "cruiser", "len": 2.40, "seat_y": 0.66, "seat_z": 0.08, "peg": [0.30, 0.30, -0.40], "bar_x": 0.222, "bar_y": 0.795, "bar_z": -0.128, "w": 0.68, "dash": [0.98, -0.40, 1.0],
		"rig": {"f": [0.3217, -0.861, 0.3204], "r": [0.297, 0.861, 0.2965], "rake": 24.0, "bars": [0.795, -0.128]}},
	"semyon": {"glb": "res://assets/vehicles/moto/semyon.glb", "look": "strata", "sfx": "cruiser", "len": 2.50, "seat_y": 0.58, "seat_z": 0.55, "peg": [0.30, 0.30, -0.10], "bar_x": 0.347, "bar_y": 0.73, "bar_z": 0.218, "w": 0.66, "dash": [0.95, 0.0, 1.0],
		"rig": {"f": [0.311, -0.9463, 0.3057], "r": [0.2739, 0.9463, 0.2708], "rake": 54.0, "bars": [0.73, 0.218]}},
	# (bikes9cimp) FLYING (MotoHover: SPECS[kind].lift): no wheels ⇒ no rig. The dash is the strata look WITH the altitude block (MotoDash
	#  forces strata on flyers). alet: "Alet Hoverbike", its 'NEO ARKHAM POLICE' decal repainted LUMEN (build tex_swap); rests on its rings.
	"alet": {"glb": "res://assets/vehicles/moto/alet.glb", "look": "strata", "sfx": "street", "len": 2.40, "seat_y": 0.69, "seat_z": 0.22, "peg": [0.24, 0.24, 0.16], "bar_x": 0.241, "bar_y": 0.906, "bar_z": -0.08, "w": 0.60, "dash": [1.30, -0.55, 0.95], "own_bars": "bar"},
	# cozydino: "Hover Bike" (CozyDino): "spin" = its two ducted-fan rotors [centre x, y, z, axis x, y, z] (the axis = each disc's fitted
	#  normal: the rear duct is tilted 36° forward); 26 materials baked to one atlas. rocket: "The Rocket" (TuppsM): one big turbine at
	#  the front; "flap" = its two tail flaps [hinge x, y, z] (they work as ailerons: tilt with the lean). madracer: "Mad racer"
	#  (Vetech82): 408 k → 200 k tris (collapse after a weld; the bake reads the full source, rust kept), side-bar grips, a racer crouch.
	"cozydino": {"glb": "res://assets/vehicles/moto/cozydino.glb", "look": "strata", "sfx": "street", "len": 2.60, "seat_y": 0.45, "seat_z": 0.30, "peg": [0.18, 0.30, 0.54], "bar_x": 0.25, "bar_y": 0.485, "bar_z": -0.221, "w": 0.50, "dash": [0.72, -0.35, 1.0], "own_bars": "bar",
		"spin": {"_spin1": [0.0, 0.164, -0.925, 0.0, 0.984, -0.176], "_spin2": [0.0, 0.377, 0.983, 0.0, 0.81, -0.586]}},
	"rocket": {"glb": "res://assets/vehicles/moto/rocket.glb", "look": "strata", "sfx": "sport", "len": 2.60, "seat_y": 0.40, "seat_z": 0.55, "peg": [0.17, 0.16, -0.05], "bar_x": 0.32, "bar_y": 0.529, "bar_z": -0.15, "w": 0.55, "dash": [0.85, -0.15, 1.0], "own_bars": "bar",
		"flap": {"_flap1": [-0.289, 0.218, 0.934], "_flap2": [0.289, 0.218, 0.934]}},
	"madracer": {"glb": "res://assets/vehicles/moto/madracer.glb", "look": "strata", "sfx": "sport", "len": 2.80, "seat_y": 1.0, "seat_z": 0.55, "peg": [0.40, 0.51, 0.45], "bar_x": 0.55, "bar_y": 0.97, "bar_z": -0.295, "w": 0.60, "dash": [1.35, -0.15, 1.0], "own_bars": "grips"},
	# (wheels9b-1125, Zeke 11-25 "the wheels actually turning"; spec moto_physics_2026-11-24 §3) "rig": the measured WHEEL + STEERING
	# geometry (model frame). f / r = the front / rear AXLE [y, z, r]: the centre + radius of the TYRE's outer circle (the tread is what
	# rolls on the road, so the wheel turns about its centre without bobbing), least-squares over the farthest point per 5° of LOD0
	# (= harness unit/moto_wheels_unit W2's own measure). The hub rings of the Meshy wheels sit up to 1.1 cm off it (Meshy's wheels are
	# not quite concentric: scratch_wheels9b/bl/axles4.py); r = the rolling radius the spin uses (ω = v / r). rake = the steering axis's tilt back from vertical (°): neon_rider + moped = the line from the front
	# axle through their bar clamp (the fork / stem lies on it); ionstorm = its fork tube (28°); cyber_bike = hub-centre steering (no
	# fork drawn), a sport 24°. "bars" = the bars' OWN pivot [y, z] on a PARALLEL axis when the model's bars sit far behind the steering
	# axis (ionstorm risers 0.5 m back, cyber clip-ons): one δ turns both. The GLBs carry the cut-out parts as their own meshes
	# (assets/vehicles/moto/ASSETS.md wheels9b): <name>_wf / _wr (front / rear wheel), _fork (fork / fender: steers), _bars (steers),
	# _steer (wheeltrim-1125: fork + bars merged into ONE mesh where they share the steering pivot — sport, moped; one draw, not two).
}

var bike_id := ""
var kind := "sport"
var sim: MotoSim
var rider := 0:                      ## peer id riding (0 = parked); 1 = the server's own player / offline
	set(v):
		var was := rider; rider = v; _range_body()
		if v == 0: sim.engine_on = false; sim.rpm = 0.0   # (fix9cbike, Zeke 14:30:48) off the bike — got off, thrown, ejected, claim dropped — = engine OFF
		_key_sync()
		if (v != 0) != (was != 0): _stand_flip(v != 0)
var _body_geo: Array = []            ## (rbmoto-1124) the bike's own meshes (not the dash) — ranged while parked, always drawn while ridden
var mine := false:                   ## the LOCAL player rides it (this machine simulates it)
	set(v): mine = v; _key_sync()
var dims := {"len": 1.9, "seat_y": 0.82, "seat_z": 0.12, "peg": [0.16, 0.25, -0.05], "bar_y": 0.98, "bar_z": -0.55, "bar_x": 0.36, "w": 0.42}   ## (the stand-in; a model brings its own)
var _dash: MotoDash                  ## (dash9-1125) the holographic dash (moto_dash.gd); `.text` = the old summary for probes/tests
var _vis: Node3D                     ## the drawn bike (leans + pitches; the body stays level, the collider follows the drawing)
var _col: CollisionShape3D           ## (fix9cbike) the bike's solid box (what walkers / props hit), posed like the drawn bike
const COL_Y := 0.6                   ## its centre over the road, upright
var _snd: AudioStreamPlayer3D
var _gen: AudioStreamGeneratorPlayback
var _phase := 0.0
var _vy := 0.0
var _buf: Array = []                 ## remote playback: [[t, state Array]…]
var crashed := 0                     ## (tests) crash count
## (wheels9b-1125) the wheel + steering rig (built from MODELS[kind].rig in _rig; null = no rig: the stand-in)
var wheel_rear: Node3D               ## origin = the rear axle; spins about its X
var wheel_front: Node3D              ## origin = the front axle, under steer_head; spins about its X
var steer_head: Node3D               ## origin = the front axle, Y = the steering axis (raked); turns δ about its Y: fork + front wheel
var steer_bars: Node3D               ## = steer_head, or the bars' own parallel pivot (rig.bars); turns δ: bars + grips (+ mirrors)
var _steer_rest := Transform3D()
var _bars_rest := Transform3D()
var spin_f := 0.0                    ## rad the front wheel has ROLLED (forward +, unwrapped) = ∫ v_along_bike / r_f
var spin_r := 0.0
var _spin_at := Vector3.INF          ## where the bike was at the last drawn state (the spin integrates the real motion)
const TELEPORT_M := 3.0              ## a jump this big between two drawn states is a place/teleport, not rolling
var max_v := 0.0                     ## (tests)
## (bike9d-1127, Zeke VR 11-27 16:0x "the steering wheel doesn't actually turn verbatim, I can't tell how much turn I've got") the bar
## angle β the rider's HANDS hold (both on the grips; MotoControls.gate "hands"), rad — the bars + fork are DRAWN at it 1:1, the same β
## the sim steers with, up to the lock (±MAX_STEER). NAN = not both hands on: the sim's steer_vis (stick / body / the watcher's playback).
var hand_bars := NAN

func _init() -> void:
	sim = Sim.new("sport")

## before add_child: who it is (the collider + look are built from the type in _ready)
func setup(id: String, k: String) -> void:
	bike_id = id; kind = k; sim = Sim.new(k)
	var sp: Dictionary = Sim.SPECS.get(k, {})
	if sp.has("engine") and sp.get("engine_physics", true): sim = MotoBody.new(k); sim.host = self
	if sp.has("lift"): sim = MotoHover.new(k)                       # (bikes9cimp) a flying bike: SPECS[kind].lift (N)
	sim.engine_on = false                                           # (fix9cbike) a parked bike is OFF
	name = "Moto_" + id

## in the tree: park it at `at` (world; −Z of `at` = the way it faces)
func place(at: Transform3D) -> void:
	if sim is MotoBody: sim.park()                                  # (motonet) a placed bike starts parked: no riderless body left over
	if sim is MotoHover: sim.vy = 0.0; sim.holding = false        # (bikes9cimp) a placed flyer starts at rest, no hold
	sim.pos = at.origin
	var f := -at.basis.z; sim.yaw = atan2(-f.x, -f.z)
	sim.v = 0.0; sim.lean = 0.0; sim.pitch = 0.0; sim.stoppie = 0.0; sim.fallen = false; sim.steer_vis = 0.0; sim.steer = 0.0; sim.regime = "steer"
	_spin_at = Vector3.INF                                          # (wheels9b) a place is not rolling
	global_transform = level_xf(); _draw_state()

func _ready() -> void:
	add_to_group("motos")
	process_priority = 10                                      # (fix9b) remote playback after the rider avatar's (its _play_t this frame)
	add_to_group("interactable")                               # (int9a, interact9's TODO step 1) desktop E = get on
	collision_layer = Layers.BODY_BLOCK | Layers.SKY_CAR      # solid to walkers + props + webs; not on WORLD (seat rays, floors)
	collision_mask = Layers.WORLD | Layers.SKY_CAR | Layers.EARTH_ROCK
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	if MODELS.has(kind) and ResourceLoader.exists(MODELS[kind].glb): dims = (MODELS[kind] as Dictionary).duplicate()
	sim.bar_x = float(dims.bar_x)                          # (C1) the bar angle ↔ grip push uses this bike's own grip spacing
	var L: float = float(dims.len)
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new()
	# the box starts 0.3 m over the road: a kerb / sidewalk edge passes UNDER it and the wheels climb it (_ground steps ≤ 0.6 m);
	# anything taller (a wall, a car) is what the swept move stops at (moto9 D7 first run: a 0.15 m kerb "crashed" it at 56 m/s)
	bx.size = Vector3(0.5, 0.6, L); cs.shape = bx; cs.position = Vector3(0, COL_Y, 0); add_child(cs); _col = cs
	_vis = Node3D.new(); _vis.name = "Look"; add_child(_vis)
	if not _model(): _standin()
	elif dims.has("mirrors"): _mirrors()
	# (dash9-1125, DK-9B dash) the HOLOGRAPHIC DASH (moto_dash.gd): digital on the Cyber Bike + Neon Shadow Rider, analog on the
	# Ionstorm, the simple CVT dash on the moped — world-locked on the drawn bike above the bars, turned toward the seated eye
	# (strata-1125, Zeke 11-25 "we can use them too on bikes") the dash LOOK is per model: MODELS[kind].look (strata / wrap / ghost)
	_dash = MotoDash.new(); _dash.setup(kind, sim.spec, float(dash_mount()[2]), sim is MotoHover, [], str(dims.get("look", "strata")))
	_dash.transform = dash_xf(); _vis.add_child(_dash)
	# (fix9cbike, Zeke VR 11-26 14:21:15 "a touch button on the dashboard … turns the bike off AND on") the ENGINE KEY: a press_button
	# (finger press from the rider's side + its haptic) right of the dash, its face to the seated eye; part of the dash (hidden parked, no shadow),
	# live only for this machine's own rider; not "pressable" (desktop E / the probe never pick it: desktop + bots start on mount)
	key = Node3D.new(); key.set_script(load("res://scripts/press_button.gd")); key.name = "EngineKey"
	key.bare = true; key.cap_r = 0.02; key.cap_h = 0.012; key.rest_y = 0.006; key.travel = 0.008; key.vis_range = 8.0; key.color = Color(0.1, 0.9, 0.35)
	key.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(_dash.size.x * 0.5 + 0.035, 0.0, 0.0))
	_dash.add_child(key); key.remove_from_group("pressable"); key.pressed.connect(toggle_engine); _key_sync()
	for g in key.find_children("*", "GeometryInstance3D", true, false): (g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ranges(); _kickstand()
	if dims.has("own_bars"): _own_bars()
	if DisplayServer.get_name() != "headless": _sound()

## (rbmoto-1124) draw distance: the 4 city bikes drew in full from the avenue vantage 72 m away (renderbudget RB2 avenue 274 → 292
## draws, swing RB4 worst 319 → 353 with 9A). A PARKED bike body stops drawing past BIKE_RANGE_M (the avenue is 72 m off; a pop at 65 m is a ~2° object), the
## dash is the holo MotoDash (dash9-1125): hidden while parked (0 draws) and ranged by its own MotoDash.VIS_END for watchers, so it is
## left out of the body list here (motoint-1125 merge: rbmoto's 8 m DASH_RANGE_M was for the old always-on Label3D dash).
const BIKE_RANGE_M := 65.0
## (bikehq-1125, Zeke 11-24/25 "blurry/foggy, can't see the words") the three Meshy bikes are now ~250k-tri LOD0s with textures re-baked
## from the full Meshy source (assets/vehicles/moto/ASSETS.md) + a LOD1 (~60k) and LOD2 (~30k) in the same GLB, nodes "<name>_LOD1" /
## "<name>_LOD2". LOD0 is what the rider (eyes ~0.6 m from the tank) and anyone standing by sees; past LOD_M[0] the 60k one, past LOD_M[1] the
## 30k one, which keeps rbmoto's parked BIKE_RANGE_M end (∞ while ridden). Hysteresis margins, no fade (cheapest; a ~2 m bike at 10 m+).
const LOD_M := [10.0, 30.0]
const LOD_MARGIN := 1.0
func _ranges() -> void:
	_body_geo.clear()
	for g in _vis.find_children("*", "GeometryInstance3D", true, false):
		if g == _dash or _dash.is_ancestor_of(g): continue
		_body_geo.append(g)
	_range_body()

## the LOD band of one of the bike's meshes: 0 = the full model (and anything without a LOD suffix, e.g. the Cyber Bike's own bars), 1, 2;
## -1 = a full model that HAS LOD siblings (its range ends at LOD_M[0])
func lod_of(g: Node) -> int:
	var n := String(g.name)
	if n.ends_with("_LOD1"): return 1
	if n.ends_with("_LOD2"): return 2
	if g.get_parent() != null and g.get_parent().has_node(NodePath(n + "_LOD1")): return -1
	return 0

## a RIDDEN bike is drawn at any distance, like its rider (a rider sitting on nothing at 60 m is what you'd see otherwise)
func _range_body() -> void:
	var r: float = 0.0 if rider != 0 else BIKE_RANGE_M
	for g in _body_geo:
		if not is_instance_valid(g): continue
		var gi := g as GeometryInstance3D
		match lod_of(g):
			-1: gi.visibility_range_begin = 0.0; gi.visibility_range_end = LOD_M[0]; gi.visibility_range_end_margin = LOD_MARGIN
			1:
				gi.visibility_range_begin = LOD_M[0]; gi.visibility_range_begin_margin = LOD_MARGIN
				gi.visibility_range_end = LOD_M[1]; gi.visibility_range_end_margin = LOD_MARGIN
			2: gi.visibility_range_begin = LOD_M[1]; gi.visibility_range_begin_margin = LOD_MARGIN; gi.visibility_range_end = r; gi.visibility_range_end_margin = 4.0
			_: gi.visibility_range_end = r; gi.visibility_range_end_margin = 4.0

func _model() -> bool:
	var p: String = MODELS[kind].glb if MODELS.has(kind) else ""
	if p == "" or not ResourceLoader.exists(p): return false
	var ps = load(p)
	if not (ps is PackedScene): return false
	var n: Node3D = ps.instantiate(); _vis.add_child(n)
	for mi in n.find_children("*", "MeshInstance3D", true, false): (mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_rig(n); _movers(n)
	return true

## (wheels9b-1125) the pivots (spec §3.3 step 4): Look → RearWheel; Look → SteerHead (raked) → FrontWheel; Look → SteerBars (if the
## bars have their own parallel pivot). The model's cut-out meshes move under them keeping their place (reparent keeps the global
## transform), so at rest the bike looks exactly as before; LOD siblings stay siblings (lod_of reads the parent).
func _rig(root: Node3D) -> void:
	var rg: Dictionary = MODELS[kind].get("rig", {}) if MODELS.has(kind) else {}
	if rg.is_empty(): return
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(float(rg.rake)))     # local Y → (0, cos ε, sin ε): up and BACK (+Z) = the head tube
	wheel_rear = _pivot("RearWheel", Transform3D(Basis(), Vector3(0, float(rg.r[0]), float(rg.r[1]))), _vis)
	steer_head = _pivot("SteerHead", Transform3D(tilt, Vector3(0, float(rg.f[0]), float(rg.f[1]))), _vis)
	wheel_front = _pivot("FrontWheel", Transform3D(), steer_head)
	steer_bars = steer_head
	if rg.has("bars"): steer_bars = _pivot("SteerBars", Transform3D(tilt, Vector3(0, float(rg.bars[0]), float(rg.bars[1]))), _vis)
	_steer_rest = steer_head.transform; _bars_rest = steer_bars.transform
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var base := String(mi.name).trim_suffix("_LOD1").trim_suffix("_LOD2")
		var to: Node3D = null
		if base.ends_with("_wr"): to = wheel_rear
		elif base.ends_with("_wf"): to = wheel_front
		elif base.ends_with("_fork") or base.ends_with("_steer"): to = steer_head
		elif base.ends_with("_bars"): to = steer_bars
		if to == null: continue
		mi.reparent(to, true)
		# (wheeltrim-1125) the small steering parts cast no shadow at LOD1 (10–30 m: a fork / bars shadow is a few px; the wheels keep
		# theirs — the body's shadow doesn't cover them)
		if to != wheel_rear and to != wheel_front and String(mi.name).ends_with("_LOD1"):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## (bikes9cimp) a flyer's moving parts from MODELS: "spin" rotors turn about their own axis with the engine (rpm is on the wire, so
## watchers see it too); "flap"s hinge across the bike and tilt with the lean (lean is on the wire). The meshes keep their place.
var _mov: Array = []                   ## [pivot, rest basis, "spin" axis | "flap" side]
var _spin_a := 0.0
func _movers(root: Node3D) -> void:
	for k in ["spin", "flap"]:
		var parts: Dictionary = dims.get(k, {})
		for suf in parts:
			var c: Array = parts[suf]
			var pv := _pivot(k + suf, Transform3D(Basis(), Vector3(c[0], c[1], c[2])), _vis)
			for mi in root.find_children("*" + suf + "*", "MeshInstance3D", true, false): mi.reparent(pv, true)
			_mov.append([pv, Vector3(c[3], c[4], c[5]).normalized() if k == "spin" else signf(c[0])])

func _move_parts() -> void:
	_spin_a = fmod(_spin_a + get_physics_process_delta_time() * TAU * (4.0 + 26.0 * clampf(sim.rpm / float(sim.spec.redline), 0.0, 1.0)), TAU)
	for m in _mov:
		(m[0] as Node3D).basis = Basis(m[1], _spin_a) if m[1] is Vector3 else Basis(Vector3.RIGHT, float(m[1]) * sim.lean * 0.8)

## (bike9d-1127, Zeke VR 11-27 "this drone has TINY handlebars") a flyer's bars are baked into its body (they can't turn) and too small for
## a hand (moto_handbars_unit G1: grip tube ≤ 4 cm past the grip point, the CozyDino's 0.38 m apart): OUR bars on a SteerBars pivot
## (upright, between the grips) — real-size grips (GRIP_LEN × GRIP_RAD: a bar grip is 120–130 mm × 30–32 mm) and, "own_bars": "bar",
## the bar joining them. They turn 1:1 with the hands like every bike's bars.
const GRIP_LEN := 0.13
const GRIP_RAD := 0.017
func _own_bars() -> void:
	steer_bars = _pivot("SteerBars", Transform3D(Basis(), Vector3(0, float(dims.bar_y), float(dims.bar_z))), _vis); _bars_rest = steer_bars.transform
	var bx := float(dims.bar_x)
	if str(dims.own_bars) == "bar": _tube(steer_bars, 2.0 * bx + GRIP_LEN * 0.6, 0.011, 0.0, _mat(Color(0.35, 0.36, 0.4), 0.35, 0.9))
	var rub := _mat(Color(0.05, 0.05, 0.06), 0.85, 0.0)
	for sx: float in [-1.0, 1.0]: _tube(steer_bars, GRIP_LEN, GRIP_RAD, sx * bx, rub)

## a tube across the bike (along X) under `parent`, centred at x — our own small parts (flyer bars, the kickstand): no shadow, drawn
## within PART_RANGE only (2–3 cm tubes; not in the body's LOD list, so a ridden bike doesn't draw them to ∞)
const PART_RANGE := 15.0
func _tube(parent: Node3D, length: float, r: float, x: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = length; cm.radial_segments = 12
	mi.mesh = cm; mi.rotation = Vector3(0, 0, PI * 0.5); mi.position = Vector3(x, 0, 0); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = PART_RANGE; parent.add_child(mi); return mi

## (bike9d-1127, moto_body.gd let_go "the kickstand itself is owed") THE KICKSTAND on every wheeled bike: a leg on the left of the frame,
## ahead of the rear tyre, DOWN to the road while parked, flicked UP along the frame on mount — on the same edge as its sound (_stand_flip).
## One mesh (_tube: PART_RANGE, no shadow).
var kickstand: Node3D
var stand_down := true
var _kick_q := [Quaternion(), Quaternion()]   ## [up, down]
func _kickstand() -> void:
	var rg: Dictionary = MODELS[kind].get("rig", {}) if MODELS.has(kind) else {}
	if rg.is_empty(): return
	var piv := Vector3(-0.11, 0.30, float(rg.r[1]) - float(rg.r[2]) - 0.12)
	var foot := piv + Vector3(-0.26, -piv.y, -0.06)
	_kick_q = [Quaternion(Vector3.DOWN, Vector3(-0.15, 0.12, 1.0).normalized()), Quaternion(Vector3.DOWN, (foot - piv).normalized())]
	kickstand = _pivot("Kickstand", Transform3D(Basis(_kick_q[1]), piv), _vis)
	var leg := _tube(kickstand, piv.distance_to(foot), 0.012, 0.0, _mat(Color(0.25, 0.26, 0.28), 0.4, 0.9))
	leg.rotation = Vector3.ZERO; leg.position = Vector3(0, -piv.distance_to(foot) * 0.5, 0)

## mount ⇒ the stand flicks up; getting off a STANDING bike ⇒ it goes down — the kickstand sound plays with it (a crashed bike lies down:
## stand stays up, no sound). Every machine runs it on the rider edge, so a watcher sees + hears it too.
func _stand_flip(on: bool) -> void:
	if on: _event("mount")
	elif _down or sim.fallen or absf(sim.lean) > CRASH_LEAN: return
	_event("kickstand"); stand_down = not on
	if kickstand == null: return
	if is_inside_tree(): create_tween().tween_property(kickstand, "quaternion", _kick_q[int(stand_down)], 0.18)
	else: kickstand.quaternion = _kick_q[int(stand_down)]

func _pivot(nm: String, xf: Transform3D, parent: Node3D) -> Node3D:
	var p := Node3D.new(); p.name = nm; p.transform = xf; parent.add_child(p); return p

## the rolling radius (m) of the front / rear wheel (= its axle height; the stand-in: MotoSim.WHEEL_R)
func wheel_r(front: bool) -> float:
	var rg: Dictionary = MODELS[kind].get("rig", {}) if MODELS.has(kind) else {}
	if rg.is_empty(): return Sim.WHEEL_R
	return float(rg.f[2] if front else rg.r[2])

## the bars' motion away from rest, in the model frame (identity at δ 0 / without a rig): grips + mirrors ride it
func bars_delta() -> Transform3D:
	if steer_bars == null: return Transform3D()
	return steer_bars.transform * _bars_rest.affine_inverse()

## the wheels: rolled by the bike's REAL motion along its own axis since the last drawn state (forward, backward, pushed, played
## back — not the sim's clamped v), ω = v / r per wheel; the steering: the sim's drawn steer (rider) or the played-back one (watcher)
func _wheels() -> void:
	var turn := Basis(Vector3.UP, -(hand_bars if mine and is_finite(hand_bars) else sim.steer_vis))   # + δ = the front turned RIGHT (+X) about the raked axis
	if steer_bars != null and steer_bars != steer_head: steer_bars.basis = _bars_rest.basis * turn
	if wheel_rear == null: return
	var f := Vector3(-sin(sim.yaw), 0.0, -cos(sim.yaw))
	if _spin_at.is_finite():
		var d := sim.pos - _spin_at; d.y = 0.0
		if d.length() < TELEPORT_M:
			var ds := d.dot(f)
			spin_r += ds / wheel_r(false); spin_f += ds / wheel_r(true)
	_spin_at = sim.pos
	wheel_rear.basis = Basis(Vector3.RIGHT, -fmod(spin_r, TAU))      # rolling forward (−Z): the top of the tyre moves forward = −X turn
	wheel_front.basis = Basis(Vector3.RIGHT, -fmod(spin_f, TAU))
	steer_head.basis = _steer_rest.basis * turn

## (mirrors9b-1124) the working mirrors (vehicle_mirrors.gd): glass on the model's mirror heads; a reflection only for this machine's
## own rider (mine), per Settings ▸ Graphics ▸ Vehicle mirrors
var mirrors: Node3D
func _mirrors() -> void:
	mirrors = VehicleMirrors.new(); mirrors.setup(self, dims.mirrors)
	if steer_bars != null and str(dims.get("mirrors_on", "bars")) == "bars":   # (skbikes9b) fairing-mounted glass (projmx) stays on the body                                         # (wheels9b) the mirror heads are on the bars: the glass turns with them
		steer_bars.add_child(mirrors); mirrors.transform = _bars_rest.affine_inverse()
	else: _vis.add_child(mirrors)

## a clean modular stand-in (primitives, own-made): two wheels, a tank/body, a seat, bars — futuristic: emissive strips
func _standin() -> void:
	var wb: float = sim.spec.wb
	var dark := _mat(Color(0.07, 0.07, 0.09), 0.5, 0.3); var body := _mat(_tint(), 0.25, 0.7); var glow := _mat(Color(0.3, 0.9, 1.0), 0.4, 0.0, 3.0)
	var steel := _mat(Color(0.6, 0.62, 0.66), 0.3, 0.9)
	for z: float in [-wb * 0.5, wb * 0.5]:
		var w := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.2; tm.outer_radius = Sim.WHEEL_R
		w.mesh = tm; w.rotation = Vector3(0, 0, PI * 0.5); w.position = Vector3(0, Sim.WHEEL_R, z); w.material_override = dark; _vis.add_child(w)
		var hub := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.2; cm.bottom_radius = 0.2; cm.height = 0.06
		hub.mesh = cm; hub.rotation = Vector3(0, 0, PI * 0.5); hub.position = w.position; hub.material_override = glow; _vis.add_child(hub)
	_box(Vector3(0.3, 0.32, wb * 0.62), Vector3(0, 0.62, -0.05), body)                     # tank + body
	_box(Vector3(0.12, 0.08, wb * 0.75), Vector3(0, 0.42, 0.0), steel)                     # frame spine
	_box(Vector3(0.28, 0.08, 0.5), Vector3(0, dims.seat_y - 0.04, float(dims.seat_z) + 0.1), dark)  # the saddle
	_box(Vector3(0.32, 0.02, 0.04), Vector3(0, 0.79, -0.05), glow)                         # a light strip down each side
	_box(Vector3(dims.bar_x * 2.0, 0.035, 0.035), Vector3(0, dims.bar_y, dims.bar_z), steel)   # the handlebars
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(0.05, 0.05, 0.11), Vector3(sx * dims.bar_x, dims.bar_y, dims.bar_z), dark)   # the grips
	_box(Vector3(0.05, 0.6, 0.05), Vector3(0, 0.65, -wb * 0.5 + 0.12), steel).rotation.x = deg_to_rad(-24)   # the fork
	_box(Vector3(0.2, 0.1, 0.05), Vector3(0, 0.82, -wb * 0.5 - 0.02), glow)                # the headlight

func _tint() -> Color:
	return {"sport": Color(0.85, 0.15, 0.2), "cruiser": Color(0.15, 0.15, 0.18), "street": Color(0.2, 0.45, 0.9), "moped": Color(0.95, 0.75, 0.2),
		"projmx": Color(0.1, 0.1, 0.12), "cyberpunk": Color(0.08, 0.08, 0.08), "cheetax": Color(0.2, 0.2, 0.22), "gorilla": Color(0.08, 0.08, 0.09), "semyon": Color(0.06, 0.06, 0.07), "alet": Color(0.1, 0.1, 0.12), "cozydino": Color(0.1, 0.1, 0.1), "rocket": Color(0.1, 0.1, 0.1), "madracer": Color(0.2, 0.12, 0.08)}.get(kind, Color.GRAY)

func _box(s: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = s; mi.mesh = bm; mi.position = at; mi.material_override = m
	_vis.add_child(mi); return mi

static func _mat(c: Color, r: float, mt: float, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = r; m.metallic = mt
	if e > 0.0: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = e
	return m

var key: Node3D                      ## (fix9cbike) the engine ON/OFF key on the dash
func toggle_engine() -> void:
	sim.engine_on = not sim.engine_on; _event("key")
	print("[moto] %s engine %s" % [bike_id, "ON" if sim.engine_on else "OFF"])
func _key_sync() -> void:
	if key: key.process_mode = Node.PROCESS_MODE_INHERIT if mine and rider != 0 else Node.PROCESS_MODE_DISABLED

# ---------------------------------------------------------------- frames
## the bike's level frame (yaw only — what the rider's VIEW follows)
# ---------------------------------------------------------------- (int9a-1123, DK-9-9) desktop E: the ONE interact key (scripts/interact.gd)
const LABELS := {"sport": "Neon Shadow Rider", "cruiser": "Ionstorm", "street": "Cyber Bike", "moped": "Moped", "projmx": "Project MX", "cyberpunk": "Moto Cyberpunk",
	"cheetax": "F61-CheetaX", "gorilla": "Gorilla Cruiser", "semyon": "Night Chopper", "alet": "Alet Hoverbike", "cozydino": "CozyDino Hover Bike",
	"rocket": "The Rocket", "madracer": "Mad Racer"}
func interact_kind() -> String: return "ride"
func interact_label() -> String: return str(LABELS.get(kind, "Motorbike"))
func interact_point() -> Vector3: return seat_xf().origin
## (int9a) a bike is BIG: standing beside one and looking at it (not exactly at the saddle point) must offer "ride" — the saddle sits
## ~40° under the eye from 1.1 m, past the 18° press cone (moto_test D9 standing beside the street bike: no target at all)
func interact_cone() -> float: return 35.0
func interact_ok(_me) -> bool: return rider == 0 and Motos.riding == null
func interact(me) -> void: Motos.request_mount(me, self)

func level_xf() -> Transform3D: return Transform3D(Basis(Vector3.UP, sim.yaw), sim.pos)
## the seat, Seats-style: origin on the saddle, −Z facing forward (what the rider's avatar sits on)
func seat_xf() -> Transform3D: return level_xf() * Transform3D(Basis(), Vector3(0, dims.seat_y, dims.seat_z))
## the saddle as DRAWN (leaning + pitching with the bike): what the rider's AVATAR sits on — their body leans into the turn with the
## bike (the VIEW never does: the carry uses the level frame)
func seat_drawn() -> Transform3D: return global_transform * _vis.transform * Transform3D(Basis(), Vector3(0, dims.seat_y, dims.seat_z))
## the foot pegs as DRAWN: [left, right] (the riding pose per bike: rear-sets, mid, or a cruiser's forward controls)
func pegs_drawn() -> Array:
	var pg: Array = dims.get("peg", [0.16, 0.3, 0.0])
	var x: Transform3D = global_transform * _vis.transform
	return [x * Vector3(-float(pg[0]), float(pg[1]), float(pg[2])), x * Vector3(float(pg[0]), float(pg[1]), float(pg[2]))]

## (dash9-1125) the dash mount [y, z, k] (the stand-in: just above + ahead of its bars) and its transform in the drawn look's frame:
## centred there, its +Z (the readable face) turned to the seated eye — the tilt is MEASURED from the rider's eye per model
func dash_mount() -> Array: return dims.get("dash", [float(dims.bar_y) + 0.13, float(dims.bar_z) + 0.06, 1.0])
func eye_local() -> Vector3: return Vector3(0, float(dims.seat_y) + 0.72, float(dims.seat_z) - 0.12)
func dash_xf() -> Transform3D:
	var m := dash_mount(); var at := Vector3(0, float(m[0]), float(m[1]))
	if _dash and _dash.look == "ghost":
		# (strata-1125) the GHOST look is a projected HUD: 1.1 m out from the seated eye, 12° under the horizon, over the bike's nose
		at = eye_local() + Vector3(0, -sin(deg_to_rad(12.0)), -cos(deg_to_rad(12.0))) * 1.1
	return Transform3D(Basis.looking_at(at - eye_local(), Vector3.UP), at)

## where the rider's eyes go (seated eye ≈ 0.72 m over the saddle, leaning a little forward)
func head_point() -> Vector3: return level_xf() * eye_local()
## grip i (0 = left, 1 = right) in the world (the drawn, leaning bike)
## (wheels9b) the grips turn with the bars (spec §3.2: ±bar_x·sinδ fore/aft at full lock)
func grip_point(i: int) -> Vector3:
	return global_transform * (_vis.transform * grip_local(i))
## grip i in the bike's LEVEL frame (no lean / pitch), turned with the bars — what MotoControls.on_bar tests the hand against
func grip_local(i: int) -> Vector3:
	return bars_delta() * Vector3((-1.0 if i == 0 else 1.0) * float(dims.bar_x), float(dims.bar_y), float(dims.bar_z))

# ---------------------------------------------------------------- the local simulation (the rider's machine)
## one tick of riding: input → MotoSim → swept move through the world → ground → crash check
func drive(dt: float, inp: Dictionary) -> void:
	hand_bars = clampf(float(inp.get("bars", 0.0)), -Sim.MAX_STEER, Sim.MAX_STEER) if inp.get("hands", false) else NAN
	if sim is MotoBody:                                    # (motobody) Jolt moves it: no sweep, no ground snap, no scripted crash bump
		var v0: float = sim.v
		sim.step(dt, inp); global_transform = level_xf(); max_v = maxf(max_v, sim.v); _draw_state()
		# (motonet) an IMPACT throws the rider off like the swept hit below: > 10 g lost in one tick from above CRASH_V. A wall stop sheds
		# ≥ 9 m/s in 1–2 ticks (≥ 400 m/s²); a hard wheelie LANDING reads up to 41 m/s² (the CG swings) — 3 g threw riders off it (mp MP7)
		if not sim.fallen and v0 > CRASH_V and v0 - sim.v > 10.0 * Sim.G * dt:
			crashed += 1; sim.trip("impact"); sim.fall("hit something at %.1f m/s" % v0)
		return
	var before: Vector3 = sim.pos
	sim.step(dt, inp)
	var want: Vector3 = sim.pos - before
	sim.pos = before
	global_transform = level_xf()
	var col := move_and_collide(want)                      # SWEPT: no tunnelling at any speed
	if col:
		var n := col.get_normal()
		var head_on := -n.dot(sim.fwd())
		if head_on > 0.5 and sim.v > CRASH_V:
			crashed += 1; sim.fall("hit %s at %.1f m/s" % [col.get_collider().name if col.get_collider() else "?", sim.v])
		elif head_on > 0.25:
			sim.v *= 0.2                                     # a bump: stop against it
		# slide along what we touched (the remainder, flattened)
		var rem := col.get_remainder().slide(n); rem.y = 0.0
		move_and_collide(rem)
	sim.pos = global_position
	_ground(dt)
	global_transform = level_xf()
	max_v = maxf(max_v, sim.v)
	_draw_state()

## follow the road: a ray down from the bike's middle; no road under it = it falls (gravity)
func _ground(dt: float) -> void:
	var sp := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(sim.pos + Vector3(0, 0.9, 0), sim.pos + Vector3(0, -1.5, 0), Layers.WORLD)
	q.exclude = [get_rid()]
	var hit := sp.intersect_ray(q)
	var gy: float = hit.position.y if not hit.is_empty() else -INF
	if sim is MotoHover: sim.land(gy); return                       # (bikes9cimp) flies: the ground is only a floor
	if gy > sim.pos.y - 0.35 and gy < sim.pos.y + 0.6:          # on the road (steps up kerbs ≤ 0.6 m — the wheel climbs)
		sim.pos.y = lerpf(sim.pos.y, gy, clampf(dt * 25.0, 0.0, 1.0)) if gy < sim.pos.y else gy; _vy = 0.0
	else:
		_vy -= 9.81 * dt; sim.pos.y += _vy * dt
		if hit.size() > 0 and sim.pos.y < gy: sim.pos.y = gy; _vy = 0.0

func _draw_state() -> void:
	if _vis == null: return
	# lean about the contact line, a wheelie about the REAR contact, (C10) a stoppie (negative draw pitch) about the FRONT contact
	var dp := sim.draw_pitch()
	var piv := Vector3(0, 0, float(sim.spec.wb) * (0.5 if dp >= 0.0 else -0.5))
	var bs := Basis(Vector3(0, 0, -1), sim.lean) * Basis(Vector3(1, 0, 0), dp)
	_vis.transform = Transform3D(bs, piv - bs * piv)
	# (fix9cbike, Zeke VR 11-26 14:24/14:29 "an INVISIBLE WALL … I think it's the BIKE") the collider leans / pitches WITH the drawn bike: a
	# crashed bike lying on its side kept an UPRIGHT box standing 0.5 m above it (hip height, nothing drawn there) — harness unit/moto_collider_unit C1–C2
	var cx := _vis.transform * Transform3D(Basis(), Vector3(0, COL_Y, 0))
	if _col and not _col.transform.is_equal_approx(cx): _col.transform = cx
	_wheels(); _move_parts()
	if _dash: _dash.feed(sim.mph(), sim.rpm, sim.gear, rider != 0)     # stores the values; the dash redraws what changed in its _process
	if _dash: _dash.feed_regime(sim.regime)
	if _dash and sim is MotoHover: _dash.feed_alt(sim.pos.y, sim.vy, sim.holding, sim.hold_alt)   # (bikes9cimp) the altitude block
	_engine()

# ---------------------------------------------------------------- remote playback (everyone but the rider)
const DELAY := 0.1                  ## the avatar's playback delay (remote_avatar DELAY): bike + rider on ONE clock
## ═══ ONE CLOCK FOR THE BIKE AND ITS RIDER (fix9b, list Deploy 9A — mp/motomp MP3 "the watcher sees the rider's head off the saddle",
## p95 0.43 m) ═══ The watcher drew the BIKE at its own ARRIVAL time − DELAY, but the rider's AVATAR at the RIDER's clock (their pose
## stamps, Net.sim_t) eased DELAY behind their newest pose (remote_avatar._play_t). Two clocks for two things that must look attached:
## any difference in their effective delay (relay jitter, a busy frame, the ENet pose throttle) × the bike's speed (8–12 m/s) put the
## head 0.2–0.4 m off the saddle — load-dependent, so it came and went with unrelated merges (the gfgrab merge). Same class as vehicles-1105
## (sky cars) and Fiedler's "held items ride the avatar packet". Now the rider stamps every bike state with the SAME clock as their poses
## (Net.sim_t), the server relays the stamp, and the watcher samples the bike at the rider avatar's own _play_t, in _process AFTER the
## avatar's playback (process_priority) so both use this frame's clock. No avatar clock (not joined yet / no rider) ⇒ the old arrival
## clock. Guard: harness unit/moto_clock_unit.gd (a bunched-arrival stream: the bike sampled at the avatar's clock, not at arrival).
var played_on_rider_clock := false  ## (tests) the last playback used the rider avatar's clock
func push_state(t: float, st: Array, st_t := -1.0) -> void:
	_buf.append([t, st, st_t])
	while _buf.size() > 12: _buf.pop_front()

## [playback time, buffer key (0 = arrival, 2 = the rider's stamp)]
func play_clock() -> Array:
	if rider > 0 and not _buf.is_empty() and float(_buf.back()[2]) >= 0.0:
		var net = get_node_or_null("/root/Net")
		var ra = net._remotes.get(rider) if net != null else null
		if ra != null and is_instance_valid(ra) and float(ra.get("_play_t")) >= 0.0: return [float(ra._play_t), 2]
	return [Time.get_ticks_msec() / 1000.0 - DELAY, 0]

func _physics_process(_dt: float) -> void:
	if mine or _buf.is_empty(): return
	var c := play_clock()
	if int(c[1]) == 0: play_at(float(c[0]), 0)            # (rider-clocked playback runs in _process, after the avatar's)

func _process(_dt: float) -> void:
	if mine or _buf.is_empty(): return
	var c := play_clock()
	if int(c[1]) == 2: play_at(float(c[0]), 2)

func play_at(tp: float, ki: int) -> void:
	played_on_rider_clock = ki == 2
	var buf: Array = _buf if ki == 0 else _buf.filter(func(e): return float(e[2]) >= 0.0)
	if buf.is_empty(): return
	var a = buf[0]; var b = buf[buf.size() - 1]
	for i in buf.size() - 1:
		if float(buf[i][ki]) <= tp and float(buf[i + 1][ki]) >= tp: a = buf[i]; b = buf[i + 1]; break
	var span: float = float(b[ki]) - float(a[ki])
	var k: float = clampf((tp - float(a[ki])) / span, 0.0, 1.0) if span > 1e-4 else 1.0
	if tp > float(b[ki]): k = 1.0
	var sa: Array = a[1]; var sb: Array = b[1]
	sim.pos = (sa[0] as Vector3).lerp(sb[0], k)
	if tp > float(b[ki]):                                        # past the newest: extrapolate briefly (≤ 0.15 s), then hold
		var ex: float = minf(tp - float(b[ki]), 0.15)
		sim.pos = (sb[0] as Vector3) + Vector3(-sin(float(sb[1])), 0, -cos(float(sb[1]))) * float(sb[2]) * ex
	sim.yaw = lerp_angle(float(sa[1]), float(sb[1]), k)
	sim.v = lerpf(float(sa[2]), float(sb[2]), k); sim.lean = lerpf(float(sa[3]), float(sb[3]), k); sim.set_draw_pitch(lerpf(float(sa[4]), float(sb[4]), k))
	sim.gear = int(sb[5]); sim.rpm = lerpf(float(sa[6]), float(sb[6]), k); sim.engine_on = float(sb[6]) > 0.0   # (fix9cbike) off streams rpm 0
	if span > 1e-4:                                              # (wheels9b) no steer on the wire: δ from the yaw rate the stream shows
		sim.steer_vis = Sim.steer_from_yaw(angle_difference(float(sa[1]), float(sb[1])) / span, sim.v, float(sim.spec.wb), sim.steer_vis)
	global_transform = level_xf()
	_draw_state()

# ---------------------------------------------------------------- THE SOUNDS (moto9b-1124, Zeke 11-24 (a): REAL sounds per bike)
## Each bike type has its own two engine LOOPS from real recordings (assets/vehicles/moto/sfx/{kind}_idle.ogg + {kind}_high.ogg,
## licences in assets/vehicles/moto/ASSETS.md): equal-power CROSSFADE idle → high by RPM, each loop pitched by rpm ÷ the rpm it was
## recorded at (sfx.json "rpm"). One-shots, all read from the bike's STATE so a watcher hears exactly what the rider hears (gear,
## rpm, v, lean are in the stream; vrgame-audio-voice §2: inverse distance, vehicles get a long range):
##   shift (the gear changed) · boost (a hard launch: smoothed accel > BOOST_A — the futuristic turbo) · skid (a loop while the
##   rear slides — sim.sliding on the rider's machine, a hard stop on a watcher's) · crash (the bike went down: lean past 60°) ·
##   mount + kickstand up (someone got on) · kickstand down (got off).
## No files ⇒ the moto9 procedural tone (so a missing asset is never silence). Headless: no players, but the EVENTS still log
## (sfx_log, unit/moto_sfx_unit.gd).
const SFX_DIR := "res://assets/vehicles/moto/sfx/"
const KEY_SFX := "res://assets/sfx/guns/gun_switch_click_1.ogg"   ## (fix9cbike) the dash key's click (a real switch recording)
const BOOST_A := 5.5                ## m/s² smoothed: a launch this hard plays the boost (sport 0→60 = 10.7, street 7.9, moped 1.1: never)
const SKID_A := -7.0                ## m/s² (watchers): a stop this hard is a skid
const CRASH_LEAN := deg_to_rad(60.0)
var sfx_log: Array = []             ## (tests) [[event, kind]…] newest last (≤ 32)
var _sfx := {}                      ## name → AudioStreamPlayer3D
var _sfx_ref := {}                  ## sfx.json
var _last_gear := -1
var _last_v := 0.0
var _acc := 0.0
var _sfx_us := 0
var _boost_armed := true
var _down := false
var _skid_on := false
var sfx_dt := -1.0                  ## (tests) ≥ 0 = the step _engine uses instead of the wall clock

## the engine mix at rpm: [idle dB, high dB, idle pitch, high pitch] — equal-power crossfade between the two recorded rpms
static func engine_mix(rpm: float, idle_ref: float, high_ref: float) -> Array:
	var w := clampf((rpm - idle_ref) / maxf(high_ref - idle_ref, 1.0), 0.0, 1.0)
	w = w * w * (3.0 - 2.0 * w)
	var gi := cos(w * PI * 0.5); var gh := sin(w * PI * 0.5)
	return [linear_to_db(maxf(gi, 0.001)), linear_to_db(maxf(gh, 0.001)), clampf(rpm / maxf(idle_ref, 1.0), 0.6, 2.2), clampf(rpm / maxf(high_ref, 1.0), 0.45, 1.7)]

func _sfx_path(n: String) -> String: return SFX_DIR + n + ".ogg"
## (skbikes9b) the type whose engine recordings this bike plays: its own, or MODELS[kind].sfx (the Sketchfab bikes copy sport / street)
func sfx_kind() -> String: return str((MODELS[kind] as Dictionary).get("sfx", kind)) if MODELS.has(kind) else kind
func has_real_engine() -> bool: return ResourceLoader.exists(_sfx_path(sfx_kind() + "_idle")) and ResourceLoader.exists(_sfx_path(sfx_kind() + "_high"))
func _ref_rpm(n: String, d: float) -> float:
	var f: Dictionary = (_sfx_ref.get("files", {}) as Dictionary).get(n + ".ogg", {})
	return float(f.get("rpm", d))

func _sound() -> void:
	if FileAccess.file_exists(SFX_DIR + "sfx.json"):
		var j = JSON.parse_string(FileAccess.get_file_as_string(SFX_DIR + "sfx.json"))
		if j is Dictionary: _sfx_ref = j
	var bus: StringName = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	if not has_real_engine():                                    # (the moto9 procedural tone: never silence)
		_snd = AudioStreamPlayer3D.new(); _snd.name = "Engine"
		var g := AudioStreamGenerator.new(); g.mix_rate = 22050.0; g.buffer_length = 0.1
		_snd.stream = g; _snd.unit_size = 6.0; _snd.max_distance = 120.0; _snd.volume_db = -6.0; _snd.bus = bus
		_snd.position = Vector3(0, 0.45, 0); add_child(_snd)
	for n in ["idle", "high", "skid", "shift", "boost", "crash", "kickstand", "mount", "key"]:
		var file: String = KEY_SFX if n == "key" else _sfx_path((sfx_kind() + "_" + n) if n in ["idle", "high"] else n)
		if not ResourceLoader.exists(file): continue
		var st = load(file)
		if st == null: continue
		if n in ["idle", "high", "skid"] and "loop" in st: st.loop = true
		var p := AudioStreamPlayer3D.new(); p.name = "Sfx_" + n; p.stream = st; p.bus = bus
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = 6.0 if n in ["idle", "high", "boost"] else 4.0
		p.max_distance = 150.0 if n in ["idle", "high", "boost", "crash"] else 70.0
		p.volume_db = {"idle": -4.0, "high": -4.0, "skid": -6.0, "shift": -6.0, "boost": -3.0, "crash": 0.0, "kickstand": -8.0, "mount": -8.0, "key": -10.0}[n]
		p.position = Vector3(0, 0.45 if n != "skid" else 0.1, 0.3 if n == "skid" else 0.0)
		p.set_meta("base_db", p.volume_db)
		add_child(p); _sfx[n] = p

func _event(e: String) -> void:
	sfx_log.append([e, kind])
	while sfx_log.size() > 32: sfx_log.pop_front()
	var p: AudioStreamPlayer3D = _sfx.get(e)
	if p != null: p.play()

## once per drawn state (the rider's drive AND a watcher's playback): engine layers + the one-shot events from the bike's own state
func _engine() -> void:
	var now := Time.get_ticks_usec()
	var dt: float = clampf(float(now - _sfx_us) / 1e6, 0.0, 0.25) if _sfx_us > 0 else 0.0
	if sfx_dt >= 0.0: dt = sfx_dt                               # (tests) a fixed step
	_sfx_us = now
	var on: bool = rider != 0
	if on and _last_gear >= 0 and sim.gear != _last_gear: _event("shift")
	_last_gear = sim.gear
	if dt > 0.0:
		_acc = lerpf(_acc, (sim.v - _last_v) / dt, clampf(dt * 8.0, 0.0, 1.0))
		_last_v = sim.v
	if _acc > BOOST_A and sim.v > 2.0 and _boost_armed and on: _event("boost"); _boost_armed = false
	elif _acc < 2.0: _boost_armed = true
	var down := absf(sim.lean) > CRASH_LEAN
	if down and not _down: _event("crash")
	_down = down
	var skid: bool = on and sim.v > 3.0 and (sim.sliding if mine else _acc < SKID_A)
	if skid != _skid_on:
		_skid_on = skid
		if skid: sfx_log.append(["skid", kind])
		var sp: AudioStreamPlayer3D = _sfx.get("skid")
		if sp != null:
			if skid: sp.play()
			else: sp.stop()
	on = on and sim.engine_on                                    # (fix9cbike) the engine sound = the engine running, not the seat taken
	var li: AudioStreamPlayer3D = _sfx.get("idle"); var hi: AudioStreamPlayer3D = _sfx.get("high")
	if li != null and hi != null:
		if on and not li.playing: li.play(); hi.play()
		elif not on and li.playing: li.stop(); hi.stop()
		if on:
			var sp: Dictionary = sim.spec
			var mx := engine_mix(maxf(sim.rpm, float(sp.idle)), _ref_rpm(sfx_kind() + "_idle", float(sp.idle)), _ref_rpm(sfx_kind() + "_high", float(sp.redline) * 0.68))
			li.volume_db = float(li.get_meta("base_db")) + float(mx[0]); hi.volume_db = float(hi.get_meta("base_db")) + float(mx[1])
			li.pitch_scale = float(mx[2]); hi.pitch_scale = float(mx[3])
		return
	_engine_tone(on)

## (moto9, the fallback) a procedural tone per type when the recordings are missing
func _engine_tone(on: bool) -> void:
	if _snd == null: return
	if on and not _snd.playing: _snd.play(); _gen = _snd.get_stream_playback()
	elif not on and _snd.playing: _snd.stop(); _gen = null
	if _gen == null: return
	# firing frequency: rpm/60 × cylinders/2 (sport 4-cyl smooth, cruiser V-twin lumpy, street twin, moped single)
	var cyl: float = {"sport": 4.0, "cruiser": 2.0, "street": 2.0, "moped": 1.0, "projmx": 4.0, "cyberpunk": 3.0, "cheetax": 4.0, "gorilla": 2.0, "semyon": 2.0, "alet": 2.0, "cozydino": 2.0, "rocket": 4.0, "madracer": 4.0}.get(kind, 2.0)
	var f: float = maxf(sim.rpm, 600.0) / 60.0 * cyl * 0.5
	var lump: float = 0.35 if kind == "cruiser" else 0.08
	var n := _gen.get_frames_available()
	for i in n:
		_phase = fmod(_phase + f / 22050.0, 1.0)
		var s := (1.0 - 2.0 * _phase) * 0.5 + sin(_phase * TAU) * 0.3 + (randf() - 0.5) * 0.08
		s *= 1.0 - lump * (0.5 + 0.5 * sin(_phase * TAU * 0.5))
		_gen.push_frame(Vector2(s, s) * 0.5)
