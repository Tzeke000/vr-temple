extends "res://scripts/power_temple.gd"
## THE EARTH MINI TEMPLE (6C step E6, earthE6-1114, list: none — Zeke 11-13: "a MINI TEMPLE per power around the big temple;
## a kiosk explains EVERY move; gesture moves get a shown demo"). Built MODULAR (skill modular-city-building): ONE station
## module — a stone kiosk with a hologram text board, a stone figure whose GREEN GHOST HANDS loop the move, and a green
## "try it" pad — stamped once per move along the inside of three walls; the walls/columns/gate are one repeated bay.
##
## ONE SOURCE (deploy6_plan): the station list, names, effects and how-to text come from data/poses/earth.json (`order`,
## sets[*].name/desc/how — written by harness tools/gen_earth_poses.py); the demo hands are pose_recognizer.target_world() of
## that same file's poses; the pad runs earth_practice.gd (the E0 practice mode) locked to the station's move. A move added
## to earth.json gets a station with no code change (stations() re-derives the slots; the walls grow with them).
##
## THE DEMO faces you and moves like a MIRROR (you copy the figure's left with your right): the figure plays every step of the
## set MIRRORED, so what you copy is the real move — Hold (left) included. Tests (unit/earth_temple_unit) play the figure's
## hands back through the recognizer, mirrored as a visitor copies them, and the station's move must fire, nothing else.
##
## Site: SITE in the yard's SOUTH-EAST, outside the colonnade (between the barracks and the gallery), its gate facing the
## big temple. Nothing of it overlaps the world (nettest earthtemple scans it), and the yard's grass skips its footprint
## (world._build_overgrowth → contains()). Cost: walls/columns/plinths/figures = 4 merged meshes; per station 1 text board
## (TextBatch-batched backing) + 2 ghost-hand meshes (1 draw each), drawn ≤ VIS_M; demos animate only within DEMO_M of me.

## (earthbase-1114) the court, the station module, the layout, the pads' rim logic and the build helpers now live in
## power_temple.gd — the SAME module the water temple uses (water9-1114 extracted it from this file). What stays here is what
## is EARTH: earth.json's stations, the recognizer-driven demo keys (rest → the set's steps, mirrored), the recognizer's ghost
## hand shape, and earth_practice.gd on the pads. Behaviour + tests unchanged (unit/earth_temple_unit, test earthtemple).

const Rec := preload("res://scripts/pose_recognizer.gd")
const Practice := preload("res://scripts/earth_practice.gd")

const SITE := TempleSite.AT + Vector3(34.0, 0.0, 30.0)   ## world centre of the court (the yard's SE; nettest earthtemple proves it clear)
const FLOOR_Y := 0.0                     ## the court's paving top (the yard's top is −0.02: a 2 cm slab, flush on it)
const KIND_ORDER := ["structure", "modifier", "movement"]
const KIND_TINT := {"structure": Color(1.0, 0.72, 0.3), "modifier": Color(0.4, 1.0, 0.55), "movement": Color(0.4, 0.85, 1.0)}
const HOLD_BASE := 0.35                  ## demo timing (s): a held BASE (short: the set's window runs from it)
const HOLD_STEP := 0.8                   ## a held finishing pose
const HOLD_REST := 0.9

var rec = null                           ## the recognizer that owns the pose data (H/S = the figure's)
var practice = null                      ## the earth_practice.gd node while the local player stands on a pad
var practice_move := ""
var practice_hits := {}                  ## move → clean casts on its pad this visit

## the moves in station order: earth.json's order, grouped by kind (structures first — they teach Base)
static func move_list(def: Dictionary) -> Array:
	var out := []
	for k in KIND_ORDER:
		for m in def.get("order", []):
			if str(def.sets[m].get("kind", "modifier")) == k: out.append(m)
	for m in def.get("order", []):
		if not out.has(m): out.append(m)
	return out

## the temple's world transform: at SITE, its gate (local +Z) facing the big temple's centre
static func site_xf() -> Transform3D:
	return site_xf_at(SITE)

## is a world point inside the footprint (+ margin)? (world.gd keeps the yard's grass out of it)
static func contains(p: Vector3, margin := 1.0) -> bool:
	return contains_at(SITE, p, margin)

## the demo keys of a set: [[pose_id, mirrored_for_the_FIGURE, hold_s]] — rest, the set's steps (each MIRRORED: the figure is
## your mirror), rest. Sprint pumps four steps.
static func demo_keys(def: Dictionary, move: String) -> Array:
	var seq: Array = def.sets[move].seq
	var steps := []
	if move == "sprint":
		for i in 4: steps.append([str(seq[0].pose), i % 2 == 1])
	else:
		for st in seq: steps.append([str(st.pose), str(st.match) == "mirrored"])
	var keys := [["rest", false, HOLD_REST]]
	for i in steps.size():
		var hold := HOLD_BASE if str(steps[i][0]) == "base" else (0.3 if move == "sprint" else HOLD_STEP)
		keys.append([steps[i][0], not bool(steps[i][1]), hold])
	return keys

static func demo_length(keys: Array) -> float:
	var t := 0.0
	for k in keys: t += float(k[2]) + MOVE_T
	return t

func _init() -> void:
	rec = Rec.new()
	rec.calibrate(FIG_H, FIG_H * Practice.SPAN_PER_H)

func _ready() -> void:
	name = "EarthTemple"
	super()
	# (fb8b DK-D8-50) the CENTREPIECE: a statue of living rock on the court's ring (power_temple's inlay ring, local (0, 0, 0.5)) —
	# every earth move works on it, and it rebuilds from the ground up when destroyed (EarthCasts.add_statue, server-side)
	statue_at = global_transform * STATUE_LOCAL
	var ec = Net.powers.get("earth") if Net.get("powers") != null else null
	if ec != null and ec.has_method("add_statue"): ec.add_statue(statue_at)
	gym = TempleGym.attach(self, "earth")   # (temples8d-1121, DK-8D-3) the practice gym behind the court: rocks that always come back
const STATUE_LOCAL := Vector3(0.0, 0.0, 0.5)
const TempleGym := preload("res://scripts/temple_gym.gd")
var gym: Node3D = null                     ## (temples8d-1121) the practice gym (temple_gym.gd)
var statue_at := Vector3.INF               ## tests: the statue's world spot

# ---------------------------------------------------------------- the power_temple contract
func element() -> Dictionary:
	return {"id": "earth", "title": "EARTH TEMPLE", "site": SITE, "gym": true, "kinds": KIND_ORDER, "tints": KIND_TINT,
		"ring_mat": PBR.mat("grass", 1.5, Color(0.45, 0.33, 0.22)), "sign_color": Color(1.0, 0.85, 0.6), "welcome_color": Color(1, 0.92, 0.8),
		"board_width": 760.0, "board_align": HORIZONTAL_ALIGNMENT_LEFT,
		"welcome": "EARTH — every move, shown and practised\n\nMost structures start from BASE: both palms UP, fingers " +
			"forward, hands just above your hips.\nEach stone figure loops one move: copy it like a MIRROR.\nStand on a green pad " +
			"to practise (VR): your own ghost hands turn green when you match."}

## (7A, Zeke 21:35 "people need to know what [the base pose] looks like"; 21:39 he didn't know it) a BASE station FIRST: its figure
## holds Base (the mirror), and its pad practises Pillar — whose first step IS Base — so your ghost hands turn GREEN on a good Base.
const BASE_STATION := "base_pose"
## (temple9-1123, DK-9-T, Zeke 11-23 01:2x "drop the earth-temple SPRINT statue" — sprint is a normal thing for everyone now)
## gesture sets the temple does NOT teach (no station, no statue); the gesture itself still works
const NO_STATION := ["sprint"]
func station_defs() -> Array:
	var out := [{"move": BASE_STATION, "kind": "structure", "name": "Base pose - START HERE",
		"desc": "Almost every structure starts from BASE. Hold it until your ghost hands turn GREEN, then do the move.",
		"how": "Both palms UP, fingers pointing forward, hands just above your hips, elbows bent - like carrying a tray.",
		"desk": "Desktop: no Base needed - hold %power_key% (the power key) and each key plays the whole move with your hands."}]   # (deskearth8f; mmb8f)
	for mv in move_list(rec.def):
		if NO_STATION.has(mv): continue
		var s: Dictionary = rec.def.sets[mv]
		out.append({"move": mv, "kind": str(s.get("kind", "modifier")), "name": str(s.get("name", mv.capitalize())),
			"desc": fill(str(s.get("desc", ""))), "how": fill(str(s.get("how", ""))), "desk": fill(str(s.get("desk", "")))})   # (deskearth8f) desk line
	return out

## (7A W3) the numbers a board may name — read from the code, never copied (as water_temple / fire_temple). '%NAME%' → value.
## earth.json's Sprint said "up to 3x faster" long after the sprint changed (it is SPRINT_X of your stick speed, capped at
## SURF_MULT of your best run, and the disc lingers SURF_LINGER_S) — unit/boardnums7a_unit.gd guards every temple board.
const EP := preload("res://scripts/earth_power.gd")
static func constants() -> Dictionary:
	return {"SPRINT_X": (1.0 + EP.SPRINT_MAX) * EP.SURF_SPEED_X, "SURF_MULT": EP.SURF_MULT, "SURF_LINGER_S": EP.SURF_LINGER_S}
static func fill(txt: String) -> String:
	var c := constants()
	for k in c: txt = txt.replace("%" + k + "%", ("%.2f" % c[k]).rstrip("0").rstrip("."))
	return txt

## (7A, Zeke 21:51 "KICK needs a ROCK there first … the station should spawn a rock", 21:57 "I HAVE a rock … Explode still doesn't
## work"): every MODIFIER station gets a PRACTICE ROCK beside its pad (front-right of the player on the pad, inside the pie + easy to
## look at). EarthCasts keeps it alive (server-side: a resting Ball that lives until someone uses it, then the normal 8 s; a new one
## comes 3 s after it's gone or knocked > 3 m away). Every peer builds the temple; only the authority spawns.
const ROCK_SPOT := Vector3(1.1, 0.0, -1.0)   ## pad-local: 1.1 m right, 1.0 m toward the figure (the pad faces the figure, −Z)
var rock_spots: Array = []                    ## world positions (tests)
func _station_extra(st: Dictionary) -> void:
	if str(st.kind) != "modifier": return
	var xf: Transform3D = st.xf
	var spot: Vector3 = global_transform * (xf * Vector3(ROCK_SPOT.x, 0.0, PAD_IN + ROCK_SPOT.z))
	rock_spots.append(spot)
	st.rock_spot = spot
	var ec = Net.powers.get("earth") if Net.get("powers") != null else null
	if ec != null and ec.has_method("add_station_spot"): ec.add_station_spot(spot, str(st.move))

func station_keys(st: Dictionary) -> Array:
	if str(st.move) == BASE_STATION: return [["rest", false, HOLD_REST], ["base", false, 2.2]]
	return demo_keys(rec.def, st.move)
func key_hold(k) -> float: return float(k[2])
func make_hand(side: String) -> Node3D: return Practice.ghost_hand(rec, side, _mat_hand, true)
func board_text(st: Dictionary) -> String:
	var extra := "\n\nNEEDS A ROCK: use the practice rock beside the pad (it comes back), or any rock you LOOK at." if str(st.kind) == "modifier" else ""
	return "%s\n%s · %s\n\nHOW: %s%s\n\nTry it: stand on the green pad." % [str(st.name).to_upper(), str(st.kind).capitalize(), st.desc, how_text(st), extra]   # (deskearth8f) desktop: the desk line

# ---------------------------------------------------------------- the demo (pose data → ghost hands)
## the rest pose's hand transforms (arms hanging) in the figure's frame — not any move's pose (the tests check none fires)
func rest_world(head: Transform3D, floor_y: float) -> Dictionary:
	var f: Dictionary = Rec.yaw_frame(head); var o := Vector3(head.origin.x, floor_y, head.origin.z)
	var out := {}
	for side in ["left", "right"]:
		var sx := -1.0 if side == "left" else 1.0
		var p := Vector3(sx * 0.24, 0.47 * rec.H, 0.02)
		out[side] = Transform3D(rec.basis_for(Rec.to_world(f, Vector3(sx * 0.15, -1, 0.1).normalized()), Rec.to_world(f, Vector3(0, 0, 1)), side),
			o + Rec.to_world(f, p))
	return out

## the figure's hand transforms for key k (world): the recognizer's target for that pose
func key_world(st: Dictionary, k, fi: int) -> Dictionary:
	var head: Transform3D = global_transform * (st.fig_heads[fi] as Transform3D)
	var fy: float = (global_transform * Vector3(0, st.floor_y, 0)).y
	if str(k[0]) == "rest": return rest_world(head, fy)
	return rec.target_world(str(k[0]), bool(k[1]), head, fy)

# ---------------------------------------------------------------- the try-it pads = earth_practice.gd locked to the move
func _pad_enter(st: Dictionary, rig: Node) -> void: start_practice("pillar" if str(st.move) == BASE_STATION else str(st.move), rig)
func _pad_leave(_st: Dictionary) -> void: stop_practice()

func start_practice(move: String, rig: Node) -> void:
	if practice != null and is_instance_valid(practice): practice.queue_free()
	practice = Practice.new(); practice.name = "PadPractice"
	if rig != null and rig.get("camera") != null and rig.get("palm_l") != null: practice.rig = rig     # VR: my real hands
	add_child(practice)
	practice.set_move(move)
	practice_move = move
	practice.move_fired.connect(_on_practice_fired)

func stop_practice() -> void:
	if practice != null and is_instance_valid(practice): practice.queue_free()
	practice = null; practice_move = ""; pad_move = ""

func _on_practice_fired(ev: Dictionary) -> void:
	if str(ev.get("move", "")) != practice_move: return
	practice_hits[practice_move] = int(practice_hits.get(practice_move, 0)) + 1
	Haptics.click()
	for st in stations:
		if st.move == practice_move: pad_flash(st)     # (rb8d-1121) the pads are one MultiMesh: the flash is the instance colour

## (tests / Iris) what's here
func describe() -> Dictionary:
	return {"at": [global_position.x, global_position.y, global_position.z], "w": W, "d": D,
		"stations": stations.map(func(s): return s.move), "practice": practice_move, "hits": practice_hits}
