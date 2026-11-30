extends Node3D
## THE TEMPLE GYMS (8D, temples8d-1121, list: DK-8D-3 + DK-D8-51) — Zeke 11-21 12:5x/13:0x + VR 21:32–21:38: the element temples
## "~4× BIGGER so players can actually PRACTICE in them", MULTI-LEVEL and PLAYGROUND-ish: things to SWING from, ledges to JUMP onto,
## targets (fire's bullseyes, which he likes, + more in every temple), and each temple STOCKED with its element: FIRE = torches
## everywhere you can draw fire from + a GREAT BIG FLAME centrepiece; EARTH = boulders + walls already placed that ALWAYS RESPAWN;
## WATER = pools on several levels. NO new mechanics: wall-running already exists everywhere, fire flight = the existing jets.
##
## ONE module for every element (skill modular-city-building: make each piece once, stamp it): the gym is a walled practice hall
## stuck to the BACK of each mini temple's court (court-local −Z, away from the big temple), a GAP-wide lane between them, two
## entrances at the front corners (walk round the court's sides). Court (≈ 22 × 20 m) + gym (44 × 34 m) ≈ 4.4× the old footprint.
## The pieces, each built ONCE and stamped:
##   · BLOCK  — a stone box (walls, decks, steps, islands, posts) — all of them go into ONE merged mesh + one static body (1 draw)
##   · BAR    — a climbable round bar (XR Tools climbable on Layers.CLIMBABLE: hang + swing with ClimbPhys) — merged look (1 draw)
##   · TARGET — a bullseye (fire_temple's look, one merged vertex-colour mesh = 1 draw each), SOLID: a disc collider each (solid9-1123)
##   · STOCK  — per element: TORCH (torch.gd: its FlamePoint is a fire_static ⇒ fire draws from it) · ROCK SPOT (EarthCasts
##              add_stock: a rock that lives forever on its spot and RISES AGAIN when broken / knocked away) · POOL (a curbed
##              fountain_water.gd surface = group water_body = an infinite draw source, like the water temple's pool)
## The levels: FLOOR 0 · stepping blocks every STEP (0.9 m — the flat player's jump clears 1.17 m) · SIDE DECKS at SIDE_TOP along
## both side walls · ISLANDS at SIDE_TOP in the middle, joined to the side decks by MONKEY BARS · the UPPER DECK at UPPER_TOP along
## the back wall · a ring of JUMP PILLARS round the centre · AIR TARGETS on tall posts (fly / jump / wall-run + throw at them).
## RESERVED (left clear, a test proves nothing solid is in them): the MASTER DAIS at the front centre (the central statue = the
## temple's master carved in stone) with two NPC SPOTS either side (Deploy 9: an AI sparring partner + the temple master), and the
## TEACHING ROW along the front wall's inside (another helper's teaching statues).
## NOTHING here is networked except the earth stock (the server's EarthCasts owns those rocks, like the court's statue).
## IRIS_NO_TEMPLE_GYM=1 leaves every gym out (A/B).

const TorchFire := preload("res://scripts/torch_fire.gd")
const FountainWater := preload("res://scripts/fountain_water.gd")
const PoolFx := preload("res://scripts/water_fx.gd")
const EarthPow := preload("res://scripts/earth_power.gd")

const GW := 44.0                    ## gym inner width (court-local x)
const GD := 34.0                    ## gym inner depth (z)
const WALL_H := 10.0                ## wall-run height (temple9: 10 m — a THIRD storey under it)
const WT := 0.6                     ## wall thickness
const COURT_HALF := 12.0            ## the court's half-depth incl. its wall is ≤ this (TG1 checks every court)
const GAP := 3.0                    ## the lane between the court's back wall and the gym's front wall
const GYM_Z := -(COURT_HALF + GAP + WT + GD * 0.5)   ## the gym centre, court-local
const ENTRY_X := [14.0, 20.0]       ## each front entrance spans |x| in this range (outside the court's width)
const STEP := 0.9                   ## one jumpable rise
const SIDE_TOP := 2.7               ## side decks + islands (3 steps)
const SIDE_D := 4.0
const SIDE_Z := [-GD * 0.5 + 5.0, GD * 0.5 - 8.0]   ## the side decks' z span (front 8 m kept clear: entrances + teaching row)
const UPPER_TOP := 4.5              ## the upper deck along the back wall (5 steps)
const UPPER_D := 5.0
const ISLAND := Vector3(3.0, SIDE_TOP, 3.0)
const ISLAND_X := 9.5
const BAR_Z := -8.0                 ## the monkey-bar runs + islands sit on this z line
const BAR_Y := SIDE_TOP + 1.9       ## a bar you reach up to from a deck; hanging, your feet clear the floor
const BAR_R := 0.035
const BAR_LEN := 1.7                 ## the bar's ends sit 3 cm into the rails (no visible gap)
const BAR_GAP := 0.9                ## between two monkey bars
const RING_C := Vector3(0, 0, -2.0) ## the jump-pillar ring's centre (+ the centrepiece's)
const RING_R := 7.0
const RING_N := 10                  ## 10 round ⇒ ~1.7 m gaps: a running jump
const PILLAR_TOP := 2.6             ## a jump pillar's top side (square)
const DAIS := Vector3(0, 0, 9.0)    ## RESERVED: the central statue (the master in stone) …   # temple-frame: gym-local
const DAIS_R := 2.2
const NPC_SPOTS := [Vector3(-4.5, 0, 9.0), Vector3(4.5, 0, 9.0)]   ## … RESERVED: [sparring partner, temple master] (Deploy 9)
const NPC_R := 1.0
const TEACH_ROW := [Vector3(-12.0, 0, GD * 0.5 - 2.2), Vector3(12.0, 0, GD * 0.5 - 2.2)]   ## RESERVED: the teaching-statue row (a line, statues face −Z)
const TEACH_HALF_D := 1.2
## (int8dw-1121, DK-8D-1) RESERVED: the teaching statues' SECOND row (a full element has 18-19 moves; one 24 m row holds ~17),
## a band in front of the first, clear of the master dais (ends z 6.8 + 4.4 = 11.2) and the NPC spots
const TEACH_ROW2_Z := 12.5
const TEACH2_HALF_D := 1.05
const TARGET_R := 0.6               ## the standard bullseye (Zeke likes the SHAPE: kept); T_SIZES adds smaller + bigger
## (temple9-1123, DK-9-S, Zeke VR 11-22 22:13:18 "more variety, smaller and bigger targets", 22:27:21 "it should be an actual SOLID
## object", 22:27:49 "when hit it BREAKS APART, then respawns ~3 s later", 22:27:14 a HELD fireball near it lit it up) — every
## target is SOLID (a disc collider = its look), a hit = a THROWN projectile (never one held / caught / charging) whose ball
## actually TOUCHES the disc, and a hit BREAKS it (pieces fly, the disc + its collider gone) until it RESPAWNS T_RESPAWN_S later.
const T_SIZES := {"s": 0.35, "m": 0.6, "l": 0.95}
const T_THICK := 0.06               ## the disc's (and its collider's) thickness, out from its wall
const PROJ_R := 0.15                ## a projectile's touch radius (a tier-1 fireball ≈ 0.12, a water parcel ≈ 0.15)
const T_RESPAWN_S := 3.0
const T_PIECES := 8
const AIR_POSTS := [[Vector3(-5.5, 0, -9.9), 6.5], [Vector3(5.5, 0, -9.9), 6.5], [Vector3(-15.5, 0, 5.5), 8.0], [Vector3(15.5, 0, 5.5), 8.0]]   ## [foot, disc height]
const VIS_M := 60.0
const NEAR_M := 45.0                ## hit polling only while the local player is this close

## per element: tint, stock, centrepiece
const LOOKS := {
	"fire":  {"stone": "sandstone", "tint": Color(0.72, 0.46, 0.34), "ring": Color(0.62, 0.2, 0.08), "title": "FIRE GYM"},
	"water": {"stone": "marble", "tint": Color(0.62, 0.7, 0.78), "ring": Color(0.12, 0.38, 0.62), "title": "WATER + ICE GYM"},
	"earth": {"stone": "travertine", "tint": Color(0.6, 0.5, 0.36), "ring": Color(0.32, 0.42, 0.18), "title": "EARTH GYM"},
}

var element := "fire"
var wall_mat: Material = null        ## (temple9, tests) the gym's wall + floor materials
var floor_mat: Material = null
var court_w := 0.0                  ## (temple9) the court's W / D when the two are one temple (0 = a closed gym)
var court_d := 0.0
var blocks: Array = []              ## [[size, centre]] gym-local (tests: the solids)
var bars: Array = []                ## [StaticBody3D] climbable
var rungs: Array = []               ## (temple9) [StaticBody3D] the ladders' climbable rungs
var ramps: Array = []               ## (temple9) [size, centre, basis] the ramps
var targets: Array = []             ## [{node, at (gym-local), hits, kind}]
var target_hits := 0
var torches: Array = []             ## fire: torch nodes
var flame: Node3D = null            ## fire: the great flame
var flame_points: Array = []        ## fire: the great flame's fire_static points
var pools: Array = []               ## water: [{body, at, r}]
var rock_spots: Array = []          ## earth: [{at (world), kind, yaw}]
var _prev := {}                     ## projectile key -> last world pos (swept hit test)
var _poll := 0.0
var _flash_m: StandardMaterial3D

## a gym for `temple` (a power_temple court): a child of the court, behind it
static func attach(temple: Node3D, el: String) -> Node3D:
	if OS.get_environment("IRIS_NO_TEMPLE_GYM") == "1": return null
	var g := Node3D.new(); g.set_script(load("res://scripts/temple_gym.gd")); g.name = "Gym"
	g.set("element", el)
	g.position = Vector3(0, 0, GYM_Z)
	temple.add_child(g)
	return g

## the gym's world transform for a court at `site` (power_temple.site_xf_at)
static func xf_at(site: Vector3) -> Transform3D:
	var l := TempleSite.local(site)   # (tmove9d-1127) faces the big temple's centre, as power_temple.site_xf_at
	return Transform3D(Basis(Vector3.UP, atan2(-l.x, -l.z)), site) * Transform3D(Basis(), Vector3(0, 0, GYM_Z))

## is world point p inside the gym at a court `site` (walls + margin)? — world.gd keeps the yard's grass out of every gym
static func contains_at(site: Vector3, p: Vector3, margin := 1.0) -> bool:
	var l := xf_at(site).affine_inverse() * p
	if absf(l.x) < COURT_HALF and l.z > 0.0 and l.z < GD * 0.5 + WT + GAP + margin + 0.5: return true   # (temple9) + the passage
	return absf(l.x) < GW * 0.5 + WT + margin and absf(l.z) < GD * 0.5 + WT + margin

const SITES := [TempleSite.AT + Vector3(34.0, 0.0, -30.0), TempleSite.AT + Vector3(-34.0, 0.0, 30.0), TempleSite.AT + Vector3(34.0, 0.0, 30.0)]   ## fire, water, earth court sites (TG1 checks them against the temples)
static func in_any(p: Vector3, margin := 1.0) -> bool:
	for s in SITES: if contains_at(s, p, margin): return true
	return false

# ---------------------------------------------------------------- the layout (pure: tests read it without building)
## every stone block [size, centre] (gym-local) — the walls, decks, steps, islands, pillars, posts
static func layout_blocks(cw := 0.0, cd := 0.0) -> Array:
	var out := []
	var hw := GW * 0.5 + WT * 0.5; var hd := GD * 0.5 + WT * 0.5
	out.append([Vector3(GW + 2.0 * WT, WALL_H, WT), Vector3(0, WALL_H * 0.5, -hd)])           # back
	out.append([Vector3(WT, WALL_H, GD), Vector3(-hw, WALL_H * 0.5, 0)])                       # left
	out.append([Vector3(WT, WALL_H, GD), Vector3(hw, WALL_H * 0.5, 0)])                        # right
	var mid_w := ENTRY_X[0] * 2.0
	if cw > 0.0:
		# (temple9-1123, DK-9-T) ONE combined temple: the front wall opens onto the PASSAGE from the court (its back doorways), the
		# passage walled on both sides in line with the court's side walls (court-high), its floor laid by _build_passage
		var oh := passage_half(cw)
		for sx: float in [-1.0, 1.0]:
			out.append([Vector3(ENTRY_X[0] - oh, WALL_H, WT), Vector3(sx * (oh + (ENTRY_X[0] - oh) * 0.5), WALL_H * 0.5, hd)])
		var z0 := GD * 0.5 + WT; var z1 := passage_end(cd)
		for sx: float in [-1.0, 1.0]:
			out.append([Vector3(PT_WALL_T, PT_WALL_H, z1 - z0), Vector3(sx * (cw * 0.5 + PT_WALL_T * 0.5), PT_WALL_H * 0.5, (z0 + z1) * 0.5)])
	else:
		out.append([Vector3(mid_w, WALL_H, WT), Vector3(0, WALL_H * 0.5, hd)])                     # front, between the entrances
	for sx: float in [-1.0, 1.0]:
		var pw := GW * 0.5 + WT - ENTRY_X[1]
		out.append([Vector3(pw, WALL_H, WT), Vector3(sx * (ENTRY_X[1] + pw * 0.5), WALL_H * 0.5, hd)])   # the corner piers
		out.append([Vector3(ENTRY_X[1] - ENTRY_X[0], 1.0, WT), Vector3(sx * (ENTRY_X[0] + ENTRY_X[1]) * 0.5, WALL_H - 0.5, hd)])   # lintel
	# the UPPER DECK along the back wall
	out.append([Vector3(GW, UPPER_TOP, UPPER_D), Vector3(0, UPPER_TOP * 0.5, -GD * 0.5 + UPPER_D * 0.5)])
	# SIDE DECKS along both side walls
	var sl: float = SIDE_Z[1] - SIDE_Z[0]
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(SIDE_D, SIDE_TOP, sl), Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), SIDE_TOP * 0.5, (SIDE_Z[0] + SIDE_Z[1]) * 0.5)])
		# steps up to the side deck at its FRONT end (floor → 0.9 → 1.8 → deck), 2 × 2 m, 0.5 m apart
		for i in 2:
			var h := STEP * (i + 1)
			out.append([Vector3(2.0, h, 2.0), Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), h * 0.5, SIDE_Z[1] + 0.5 + 1.0 + (1 - i) * 2.5)])
		# a step ON the side deck at its back end (deck → 3.6) up to the upper deck (4.5)
		out.append([Vector3(2.0, STEP, 2.0), Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), SIDE_TOP + STEP * 0.5, SIDE_Z[0] + 1.0)])
		# the ISLAND the monkey bars lead to
		out.append([ISLAND, Vector3(sx * ISLAND_X, ISLAND.y * 0.5, BAR_Z)])
		# the monkey-bar RAILS (two stone beams) on POSTS: deck edge → island
		var x0 := GW * 0.5 - SIDE_D; var x1 := ISLAND_X + ISLAND.x * 0.5
		for sz: float in [-1.0, 1.0]:
			var z := BAR_Z + sz * (BAR_LEN * 0.5 + 0.1)
			out.append([Vector3(x0 - x1 + 0.4, 0.16, 0.16), Vector3(sx * (x0 + x1) * 0.5, BAR_Y + 0.02, z)])
			for px: float in [x0 + 0.1, x1 - 0.1]:
				out.append([Vector3(0.18, BAR_Y - SIDE_TOP - 0.06, 0.18), Vector3(sx * px, SIDE_TOP + (BAR_Y - SIDE_TOP - 0.06) * 0.5, z)])
	# the ring of JUMP PILLARS round the centre: heights 0.9 / 1.8 alternating
	for i in RING_N:
		var a := TAU * (i + 0.5) / RING_N
		var h := STEP * (1 + (i % 2))
		out.append([Vector3(PILLAR_TOP, h, PILLAR_TOP), RING_C + Vector3(sin(a) * RING_R, h * 0.5, cos(a) * RING_R)])
	# AIR TARGET posts
	for k in AIR_POSTS.size():
		var ap: Array = AIR_POSTS[k]
		var top: float = float(ap[1]) - float(T_SIZES["s" if k < 2 else "m"]) + 0.03   # (temple9) the post reaches INTO the disc: no floating gap
		out.append([Vector3(0.3, top, 0.3), (ap[0] as Vector3) + Vector3(0, top * 0.5, 0)])
	out.append_array(layout_fight())                       # (temple9) the 3rd storey, cover, parapets, wall-run walls
	for ld in layout_ladders(): out.append_array(ladder_rails(ld))
	# FREE SWING BARS (two high bars in the front-right quadrant): their posts
	for b in swing_bars():
		for e: float in [-1.0, 1.0]:
			var p: Vector3 = (b[0] as Vector3) + Vector3(e * (float(b[1]) * 0.5 + 0.09), 0, 0)
			out.append([Vector3(0.18, p.y + 0.12, 0.18), Vector3(p.x, (p.y + 0.12) * 0.5, p.z)])
			var sp: Vector3 = (b[0] as Vector3) + Vector3(e * (float(b[1]) * 0.5 - MOUNT_STEP.x * 0.5 - 0.02), 0, 0)
			out.append([MOUNT_STEP, Vector3(sp.x, MOUNT_STEP.y * 0.5, sp.z)])      # (swing9) the mount step
	return out

# ---------------------------------------------------------------- (temple9-1123, DK-9-T) STOREYS YOU CAN FIGHT ON
## Zeke VR 11-22 22:20:37–22:21:17 + 22:25:53: "slopes/ramps, not only jump platforms", "walls/cover to HIDE behind", "a real SECOND
## floor you can actually FIGHT on … maybe even a THIRD", "places to WALL-RUN between things", "LADDERS to climb", MONKEY BARS (22:28:42).
## Storeys: FLOOR 0 · the 2nd = side decks + islands (SIDE_TOP) + the upper deck (UPPER_TOP) · the 3rd = the TOP DECK on the upper
## deck along the back wall (TOP_TOP). Reached by: steps + RAMPS (floor → islands) + LADDERS (floor → upper deck, upper → top).
const TOP_TOP := 6.9
const TOP_D := 2.5
const TOP_HALF_X := 10.0
const RAMP_W := 1.4
const RAMP_X := 9.5                  ## the ramps run up to the islands' front faces (|x|)
const RAMP_LEN := 7.5                ## horizontal run ⇒ a 20° slope
const RAMP_T := 0.3
const COVER_H := 1.25                ## a cover wall: crouch behind it, shoot over it
const PARAPET_H := 1.0
const RUN_WALL_H := 3.2              ## the wall-run lanes: two tall walls, a gap you cross on the wall
const RUN_GAP := 3.0
const RUN_Z := [-6.5, -1.5]
const RUN_X := 13.4                  ## the inner wall's centre |x| (the outer one is RUN_GAP + its thickness further out)
const LADDER_W := 0.55
const RUNG_DY := 0.3
const RUNG_OFF := 0.14               ## a rung's centre this far off its face

## the ramps [x, z_hi, z_lo, width] (gym-local): a WEDGE on the floor — its high end flush on an island's front face at SIDE_TOP,
## its foot on the floor RAMP_LEN out (nothing below the floor, nothing inside the island: one exact convex collider)
static func layout_ramps() -> Array:
	var out := []
	var z_hi := BAR_Z + ISLAND.z * 0.5
	for sx: float in [-1.0, 1.0]: out.append([sx * RAMP_X, z_hi, z_hi + RAMP_LEN, RAMP_W])
	return out

## a ramp's 6 corners (gym-local)
static func ramp_points(r: Array) -> PackedVector3Array:
	var x := float(r[0]); var w := float(r[3]) * 0.5; var zh := float(r[1]); var zl := float(r[2])
	return PackedVector3Array([Vector3(x - w, 0, zh), Vector3(x + w, 0, zh), Vector3(x - w, SIDE_TOP, zh), Vector3(x + w, SIDE_TOP, zh),
		Vector3(x - w, 0, zl), Vector3(x + w, 0, zl)])

## the cover walls, parapets, the top deck and the wall-run walls [size, centre] (gym-local) — part of the stone
static func layout_fight() -> Array:
	var out := []
	out.append([Vector3(TOP_HALF_X * 2.0, TOP_TOP - UPPER_TOP, TOP_D), Vector3(0, UPPER_TOP + (TOP_TOP - UPPER_TOP) * 0.5, -GD * 0.5 + TOP_D * 0.5)])   # the 3rd storey
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(2.4, COVER_H, 0.4), Vector3(sx * 6.0, COVER_H * 0.5, 7.0)])                                     # floor cover
		out.append([Vector3(0.3, PARAPET_H, 3.0), Vector3(sx * (GW * 0.5 - SIDE_D + 0.15), SIDE_TOP + PARAPET_H * 0.5, -1.5)])   # side-deck parapet
		out.append([Vector3(5.0, PARAPET_H, 0.3), Vector3(sx * 5.5, UPPER_TOP + PARAPET_H * 0.5, -GD * 0.5 + UPPER_D - 0.15)])   # upper-deck parapet
		for w in [RUN_X, RUN_X + RUN_GAP + 0.4]:                                                                             # the wall-run lane
			out.append([Vector3(0.4, RUN_WALL_H, RUN_Z[1] - RUN_Z[0]), Vector3(sx * w, RUN_WALL_H * 0.5, (RUN_Z[0] + RUN_Z[1]) * 0.5)])
	return out

## the ladders [foot (gym-local, on the floor/deck below), facing normal (out of the face), top y] — rungs every RUNG_DY
static func layout_ladders() -> Array:
	var out := []
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(sx * 1.6, 0.0, -GD * 0.5 + UPPER_D), Vector3(0, 0, 1), UPPER_TOP])          # floor → upper deck (its front face)
		out.append([Vector3(sx * 3.5, UPPER_TOP, -GD * 0.5 + TOP_D), Vector3(0, 0, 1), TOP_TOP])         # upper deck → the top deck
	return out

## every rung [centre, length] (gym-local, along x) + the two rails [size, centre] per ladder
static func ladder_rungs(ld: Array) -> Array:
	var foot: Vector3 = ld[0]; var n: Vector3 = ld[1]; var top := float(ld[2])
	var out := []
	var y := foot.y + RUNG_DY
	while y <= top + 0.35:                                # the last rungs stand OVER the edge: a hand-hold to step off onto the deck
		out.append(foot + n * RUNG_OFF + Vector3(0, y - foot.y, 0)); y += RUNG_DY
	return out
static func ladder_rails(ld: Array) -> Array:
	var foot: Vector3 = ld[0]; var n: Vector3 = ld[1]; var top := float(ld[2])
	var h := top + 0.45 - foot.y
	var out := []
	for e: float in [-1.0, 1.0]:
		out.append([Vector3(0.05, h, 0.05), foot + n * RUNG_OFF + Vector3(e * (LADDER_W * 0.5 + 0.025), h * 0.5, 0)])
	return out

## (temple9) the passage: the court's wall numbers (power_temple WALL_T / WALL_H — preloading it here would cycle) + its extent
const PT_WALL_T := 0.4
const PT_WALL_H := 2.4
static func passage_half(cw: float) -> float: return cw * 0.5 + PT_WALL_T
## the passage's court end, gym-local z: the court's back corner pillars' outer face (court-local −(D/2 + WALL_T/2 + 0.35))
static func passage_end(cd: float) -> float: return -(cd * 0.5 + PT_WALL_T * 0.5 + 0.35) - GYM_Z
## … and where its floor meets the court's floor (court-local −(D/2 + WALL_T))
static func passage_floor_end(cd: float) -> float: return -(cd * 0.5 + PT_WALL_T) - GYM_Z

## the free-standing high bars [centre, length] (gym-local; bar along x)
static func swing_bars() -> Array:
	# (swing9-1123) 2.5 → HIGH_BAR_Y: a real high bar's height (2.75 m; FIG 2.8 from the mat). A hanging body's feet clear the floor by
	# ≈ 0.6 m instead of ≈ 0.4 (legs swinging through the bottom of a big swing, TG17). A MOUNT STEP under each bar's end: step up, grab.
	return [[Vector3(-12.0, HIGH_BAR_Y, -1.0), 3.0], [Vector3(-12.0, HIGH_BAR_Y, 2.2), 3.0], [Vector3(12.0, HIGH_BAR_Y, -1.0), 3.0], [Vector3(12.0, HIGH_BAR_Y, 2.2), 3.0]]
const HIGH_BAR_Y := 2.75
const MOUNT_STEP := Vector3(0.6, 0.45, 0.6)   ## (swing9) a step under each free bar's ends, beside the post: stand on it, grab the bar

## every climbable bar [centre, axis, length] (gym-local)
static func layout_bars() -> Array:
	var out := []
	for sx: float in [-1.0, 1.0]:
		var x0 := GW * 0.5 - SIDE_D - 0.6; var x1 := ISLAND_X + ISLAND.x * 0.5 + 0.6
		var n := int(floor((x0 - x1) / BAR_GAP)) + 1
		for i in n:
			out.append([Vector3(sx * (x0 - i * (x0 - x1) / float(n - 1)), BAR_Y, BAR_Z), Vector3(0, 0, 1), BAR_LEN])
	for b in swing_bars(): out.append([b[0], Vector3(1, 0, 0), b[1]])
	return out

## the targets [centre, facing (unit normal, gym-local), kind, radius] — wall bullseyes at several heights + the air targets, in
## three sizes (s / m / l)
static func layout_targets() -> Array:
	var out := []
	var by := UPPER_TOP + 1.7
	var bsz := ["l", "m", "s"]
	for i in 3: out.append([Vector3([-14.0, 0.0, 14.0][i], TOP_TOP + 1.7 if i == 1 else by, -GD * 0.5 + 0.004), Vector3(0, 0, 1), "wall", T_SIZES[bsz[i]]])      # back wall, over the upper deck (the middle one over the top deck)
	for sx: float in [-1.0, 1.0]:
		for z: float in [-2.0, 6.0]: out.append([Vector3(sx * (GW * 0.5 - 0.004), SIDE_TOP + 2.2, z), Vector3(-sx, 0, 0), "wall", T_SIZES["s" if z < 0.0 else "m"]])   # side walls over the decks
		out.append([Vector3(sx * 12.4, 4.6, GD * 0.5 - 0.004), Vector3(0, 0, -1), "wall", T_SIZES.l])      # front wall, high (beside the passage opening): shoot back from the upper deck
	for k in AIR_POSTS.size():
		var ap: Array = AIR_POSTS[k]
		var f: Vector3 = (ap[0] as Vector3)
		var to_c := (RING_C - Vector3(f.x, 0, f.z)); to_c.y = 0.0
		out.append([f + Vector3(0, float(ap[1]), 0), to_c.normalized() if to_c.length() > 0.01 else Vector3(0, 0, 1), "air", T_SIZES["s" if k < 2 else "m"]])
	# (temple9) low practice targets on the floor-level faces: a big one to start on + a small one, either side
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(sx * 6.0, 1.5, -GD * 0.5 + UPPER_D + 0.004), Vector3(0, 0, 1), "wall", T_SIZES.l if sx < 0.0 else T_SIZES.s])
	return out

## the element's stock spots (gym-local): fire torches [at, facing], earth rock spots [at, kind, yaw], water pools [at (floor of the
## pool's level), r]
static func layout_torches() -> Array:
	var out := []
	for sx: float in [-1.0, 1.0]:
		var wx: float = sx * (GW * 0.5 - 0.06)
		out.append([Vector3(wx, UPPER_TOP + 1.6, -14.5), Vector3(-sx, 0, 0)])          # over the upper deck
		for z: float in [-4.0, 5.0]: out.append([Vector3(wx, SIDE_TOP + 1.6, z), Vector3(-sx, 0, 0)])   # over the side deck
		out.append([Vector3(wx, 2.4, 13.0), Vector3(-sx, 0, 0)])                       # by the steps up (floor level)
	for x: float in [-18.0, -6.0, 6.0, 18.0]: out.append([Vector3(x, (TOP_TOP if absf(x) < TOP_HALF_X else UPPER_TOP) + 1.6, -GD * 0.5 + 0.06), Vector3(0, 0, 1)])   # back wall (over the top deck where it stands)
	for x: float in [-6.0, 6.0]: out.append([Vector3(x, 2.4, -GD * 0.5 + UPPER_D + 0.06), Vector3(0, 0, 1)])   # the upper deck's front face (floor level)
	for sx: float in [-1.0, 1.0]: out.append([Vector3(sx * 12.6, 2.6, GD * 0.5 - 0.06), Vector3(0, 0, -1)])   # front wall (temple9: beside the passage opening)
	# on the islands' front faces (reach one from the floor, or down from the island mid-route)
	for sx: float in [-1.0, 1.0]: out.append([Vector3(sx * (ISLAND_X - ISLAND.x * 0.5 - 0.06), SIDE_TOP - 0.5, BAR_Z), Vector3(-sx, 0, 0)])   # (temple9) the inner side (a ramp lands on the front)
	return out

static func layout_rocks() -> Array:
	var out := []
	var kinds := ["cube", "ball", "wall", "ball", "cube", "pillar", "wall", "pillar"]
	for i in kinds.size():
		var a := TAU * i / kinds.size()
		out.append([RING_C + Vector3(sin(a) * 3.6, 0, cos(a) * 3.6), kinds[i], a])
	# the upper deck: two cubes + a wall to throw from up high
	for x: float in [-6.0, 6.0]: out.append([Vector3(x, UPPER_TOP, -GD * 0.5 + TOP_D + 1.2), "cube", 0.0])   # (temple9) in front of the top deck
	out.append([Vector3(0, UPPER_TOP, -GD * 0.5 + TOP_D + 1.2), "wall", 0.0])
	# each side deck: a ball + a cube
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), SIDE_TOP, 4.0), "ball", 0.0])
		out.append([Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), SIDE_TOP, -4.0), "cube", 0.0])
	out.append_array(layout_native())
	return out

## (temple9-1123, DK-9-T) the NATIVE rocks (earth_power ROCKS marked native — shapes nobody can cast): boulders by the back, a slab +
## a block mid-floor, two tall columns, a CONJOINED wall cluster (two ramparts touching end to end) each side of the centre, a slab on
## the top deck. [at, kind, yaw]
static func layout_native() -> Array:
	var out := []
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(sx * 3.6, 0, -11.0), "boulder", 0.0])
		out.append([Vector3(sx * 12.0, 0, 7.0), "column", 0.0])
		for k in 2: out.append([Vector3(sx * (8.9 + k * 2.6), 0, 4.6), "rampart", 0.0])   # end to end along x: one 5.2 m wall to hide behind
	out.append([Vector3(-9.5, 0, 7.6), "slab", 0.0])
	out.append([Vector3(9.5, 0, 7.6), "block", 0.0])
	out.append([Vector3(6.0, TOP_TOP, -GD * 0.5 + TOP_D * 0.5), "slab", 0.0])
	return out

const POOL_CURB_W := 0.3
const POOL_CURB_H := 0.18
static func layout_pools() -> Array:
	var out := [[RING_C, 3.0]]                                                         # the floor: the big pool in the ring
	for sx: float in [-1.0, 1.0]: out.append([Vector3(sx * (GW * 0.5 - SIDE_D * 0.5), SIDE_TOP, 2.5), 1.3])   # each side deck
	for x: float in [-16.0, 16.0]: out.append([Vector3(x, UPPER_TOP, -GD * 0.5 + 2.6), 1.4])   # the upper deck (temple9: beside the top deck)
	for sx: float in [-1.0, 1.0]: out.append([Vector3(sx * ISLAND_X, SIDE_TOP, BAR_Z - 0.2), 0.8])  # the islands (land from the bars into water; temple9: clear of the ramp's landing)
	return out

## the RESERVED areas (gym-local) as boxes [size, centre] — nothing solid may stand in them (TG4)
static func reserved_boxes() -> Array:
	var out := [[Vector3(DAIS_R * 2.0, 3.0, DAIS_R * 2.0), DAIS + Vector3(0, 1.5, 0)]]
	for s in NPC_SPOTS: out.append([Vector3(NPC_R * 2.0, 2.2, NPC_R * 2.0), (s as Vector3) + Vector3(0, 1.1, 0)])
	var a: Vector3 = TEACH_ROW[0]; var b: Vector3 = TEACH_ROW[1]
	out.append([Vector3(b.x - a.x + 2.0, 2.4, TEACH_HALF_D * 2.0), (a + b) * 0.5 + Vector3(0, 1.2, 0)])
	out.append([Vector3(b.x - a.x + 2.0, 2.4, TEACH2_HALF_D * 2.0), Vector3((a.x + b.x) * 0.5, 1.2, TEACH_ROW2_Z)])   # (int8dw) row 2
	return out

# ---------------------------------------------------------------- build
func _ready() -> void:
	var lk: Dictionary = LOOKS.get(element, LOOKS.fire)
	var em: Dictionary = load("res://scripts/element_mats.gd").mats(element)   # (temple9) the element's materials, the court's too
	var stone: Material = em.wall
	var floor_m: Material = em.floor
	wall_mat = stone; floor_mat = floor_m
	var fl := MeshInstance3D.new(); var fb := BoxMesh.new(); fb.size = Vector3(GW + 2.0 * WT, 0.02, GD + 2.0 * WT); fl.mesh = fb
	fl.position = Vector3(0, -0.01, 0); fl.material_override = floor_m; fl.name = "GymFloor"
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(fl); Solid.box(fl)
	var tp := get_parent()
	if tp != null and tp.has_method("merged_gym") and tp.merged_gym():
		court_w = float(tp.get("W")); court_d = float(tp.get("D"))
	blocks = layout_blocks(court_w, court_d)
	_merge_solid("GymStone", blocks, stone)
	if court_w > 0.0: _build_passage(floor_m)
	ramps = layout_ramps()
	_build_ramps(stone)
	_build_bars()
	_build_targets(lk)
	_build_reserved(lk)
	_build_signs(lk)
	match element:
		"fire": _build_torches(); _build_flame()
		"water": _build_pools(); _build_river()
		"earth": _build_rocks()

## (temple9) the ramps: one wedge mesh (1 draw) + one convex collider each (its exact shape)
func _build_ramps(m: Material) -> void:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb := StaticBody3D.new(); sb.name = "GymRampsBody"
	for r in ramps:
		var P := ramp_points(r)
		# faces: slope, back (island side), two sides (the floor side is hidden). Godot's front faces are CLOCKWISE seen from outside
		# (fix9cworld-1126: these were wound inward ⇒ culled from outside, "no top, you can see through it" — guard face_orient F1)
		var tris := [[2, 3, 4], [3, 5, 4], [0, 1, 2], [1, 3, 2], [0, 2, 4], [1, 5, 3]]
		for t in tris:
			var a: Vector3 = P[t[0]]; var b: Vector3 = P[t[1]]; var c: Vector3 = P[t[2]]
			var n := (c - a).cross(b - a).normalized()
			for v in [a, b, c]: stl.set_normal(n); stl.set_uv(Vector2(v.x + v.z, v.y)); stl.add_vertex(v)
		var cs := CollisionShape3D.new(); var sh := ConvexPolygonShape3D.new(); sh.points = P; cs.shape = sh; sb.add_child(cs)
	MeshTangents.gen(stl, "temple_gym._build_ramps")
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = m; mi.name = "GymRamps"
	add_child(mi); mi.add_child(sb)

## (temple9) the passage floor: gym front wall → the court's floor (no seam, no grass)
func _build_passage(floor_m: Material) -> void:
	var oh := passage_half(court_w); var z0 := GD * 0.5 + WT; var z1 := passage_floor_end(court_d)   # from the gym floor's edge
	var fl := MeshInstance3D.new(); var fb := BoxMesh.new(); fb.size = Vector3(2.0 * oh, 0.02, z1 - z0); fl.mesh = fb
	fl.position = Vector3(0, -0.01, (z0 + z1) * 0.5); fl.material_override = floor_m; fl.name = "PassageFloor"
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(fl); Solid.box(fl)

func _merge_solid(nm: String, parts: Array, m: Material) -> MeshInstance3D:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb := StaticBody3D.new(); sb.name = nm + "Body"
	for p in parts:
		var b := BoxMesh.new(); b.size = p[0]
		var bas: Basis = p[2] if (p as Array).size() > 2 else Basis()
		stl.append_from(b, 0, Transform3D(bas, p[1]))
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = p[0]; cs.shape = sh
		cs.transform = Transform3D(bas, p[1]); sb.add_child(cs)
	MeshTangents.gen(stl, "temple_gym._merge_solid:" + nm)
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = m; mi.name = nm
	add_child(mi); mi.add_child(sb)
	return mi

func _build_bars() -> void:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var i := 0
	for b in layout_bars():
		var axis: Vector3 = b[1]; var len := float(b[2]); var at: Vector3 = b[0]
		var bas := Basis(Vector3.RIGHT, PI * 0.5) if axis.z != 0.0 else Basis(Vector3.BACK, PI * 0.5)   # a cylinder's y → the bar's axis
		var cm := CylinderMesh.new(); cm.top_radius = BAR_R; cm.bottom_radius = BAR_R; cm.height = len; cm.radial_segments = 10; cm.rings = 1
		stl.append_from(cm, 0, Transform3D(bas, at))
		var sb := StaticBody3D.new(); sb.set_script(load("res://addons/godot-xr-tools/objects/climbable.gd"))
		sb.name = "Bar_%d" % i; i += 1
		sb.collision_layer = Layers.WORLD | Layers.CLIMBABLE
		var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = BAR_R; sh.height = len; cs.shape = sh
		cs.transform = Transform3D(bas, Vector3.ZERO); sb.add_child(cs)
		sb.position = at
		# (swing9-1123) a SWING BAR: the bar pendulum (movement_climb_phys / bar_swing.gd) reads its axis, half length, radius
		sb.set_meta("bar_axis", axis); sb.set_meta("bar_half", len * 0.5); sb.set_meta("bar_r", BAR_R); sb.add_to_group("swing_bar")
		add_child(sb); bars.append(sb)
	# (temple9) the LADDERS' rungs: the same climbable bar, across each ladder (not in `bars`: nobody hangs under a rung)
	for ld in layout_ladders():
		for at in ladder_rungs(ld):
			var bas := Basis(Vector3.BACK, PI * 0.5)
			var cm := CylinderMesh.new(); cm.top_radius = 0.02; cm.bottom_radius = 0.02; cm.height = LADDER_W + 0.05; cm.radial_segments = 8; cm.rings = 1
			stl.append_from(cm, 0, Transform3D(bas, at))
			var sb := StaticBody3D.new(); sb.set_script(load("res://addons/godot-xr-tools/objects/climbable.gd"))
			sb.name = "Rung_%d" % rungs.size(); sb.collision_layer = Layers.WORLD | Layers.CLIMBABLE
			var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = 0.02; sh.height = LADDER_W + 0.05; cs.shape = sh
			cs.transform = Transform3D(bas, Vector3.ZERO); sb.add_child(cs); sb.position = at
			add_child(sb); rungs.append(sb)
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.name = "Bars"
	mi.material_override = PBR.mat("metal_brushed", 0.5, Color(0.55, 0.5, 0.45))
	mi.visibility_range_end = VIS_M
	add_child(mi); Solid.decor(mi)

# ---------------------------------------------------------------- targets
## ONE unit bullseye (radius 1, rings by vertex colour), every target an INSTANCE of one MultiMesh scaled to its radius (1 draw for
## the gym); a broken target's instance is collapsed until it respawns. Each target: an anchor node (+Y = its face) carrying its
## disc COLLIDER (a StaticBody3D on Layers.WORLD: projectiles stop / explode on it, hands can't pass it).
static var _tmat: StandardMaterial3D
static func target_material() -> StandardMaterial3D:
	if _tmat: return _tmat
	_tmat = PBR.mat("sandstone", 0.6, Color.WHITE).duplicate()
	_tmat.vertex_color_use_as_albedo = true
	return _tmat

## the unit bullseye: a solid disc T_THICK deep (base at y 0, face at y T_THICK) with the rings on its face
func _target_mesh(ring: Color) -> ArrayMesh:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [[1.0, Color(0.85, 0.8, 0.72), T_THICK], [0.68, ring, 0.003], [0.36, Color(0.85, 0.8, 0.72), 0.003], [0.14, ring, 0.003]]
	var y := 0.0
	for i in rings.size():
		var cm := CylinderMesh.new(); cm.top_radius = rings[i][0]; cm.bottom_radius = rings[i][0]; cm.height = rings[i][2]; cm.radial_segments = 32; cm.rings = 1
		var arr := cm.get_mesh_arrays()
		var cols := PackedColorArray(); cols.resize((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()); cols.fill(rings[i][1])
		arr[Mesh.ARRAY_COLOR] = cols
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var c := (T_THICK * 0.5) if i == 0 else (T_THICK + 0.0015 + 0.0005 * i)
		stl.append_from(am, 0, Transform3D(Basis(), Vector3(0, c, 0)))
	return stl.commit()

var targets_mm: MultiMeshInstance3D = null
func _build_targets(lk: Dictionary) -> void:
	var lay := layout_targets()
	var n2 := 0
	for t in lay: n2 += 2 if str(t[2]) == "air" else 1
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = _target_mesh(lk.ring); mm.instance_count = n2
	var bodies := StaticBody3D.new(); bodies.name = "TargetBodies"; bodies.collision_layer = Layers.WORLD; bodies.collision_mask = 0
	add_child(bodies)
	var k := 0
	for t in lay:
		var at: Vector3 = t[0]; var n: Vector3 = (t[1] as Vector3).normalized(); var r := float(t[3])
		var root := Node3D.new(); root.name = "GymTarget_%d" % targets.size()
		var x := n.cross(Vector3.UP); if x.length() < 0.01: x = Vector3.RIGHT
		x = x.normalized(); var z := x.cross(n).normalized()
		root.transform = Transform3D(Basis(x, n, z), at); add_child(root)              # the disc's +Y (its face) along n
		var air := str(t[2]) == "air"
		# an air target: a disc centred on its post's top (both faces); a wall target: its back flush on the wall
		var base := -T_THICK * 0.5 if air else 0.0
		var inst := [root.transform * Transform3D(Basis().scaled(Vector3(r, 1.0, r)), Vector3(0, base, 0))]
		if air: inst.append(root.transform * Transform3D(Basis(Vector3.RIGHT, PI).scaled(Vector3(r, 1.0, r)), Vector3(0, -base, 0)))
		var ids := []
		for ix in inst: mm.set_instance_transform(k, ix); ids.append(k); k += 1
		var cs := CollisionShape3D.new(); cs.name = "TargetShape_%d" % targets.size()
		var sh := CylinderShape3D.new(); sh.radius = r; sh.height = T_THICK; cs.shape = sh
		cs.transform = root.transform * Transform3D(Basis(), Vector3(0, base + T_THICK * 0.5, 0))
		bodies.add_child(cs)
		targets.append({"node": root, "at": at, "n": n, "r": r, "hits": 0, "kind": str(t[2]), "mm": ids, "xf": inst, "shape": cs,
			"broken": false, "back_t": 0.0, "face": base + T_THICK})
	targets_mm = MultiMeshInstance3D.new(); targets_mm.multimesh = mm; targets_mm.material_override = target_material(); targets_mm.name = "Bullseyes"
	targets_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; targets_mm.visibility_range_end = VIS_M
	add_child(targets_mm)

## (tests + live) the target a world point TOUCHES (a ball of PROJ_R on its disc), or −1
func target_at(p: Vector3) -> int:
	for i in targets.size():
		if not targets[i].broken and _touches(i, p): return i
	return -1

## does a ball of PROJ_R at world point p touch target i's disc (its solid: radius r, T_THICK deep)?
func _touches(i: int, p: Vector3) -> bool:
	var tg: Dictionary = targets[i]
	var l: Vector3 = (tg.node as Node3D).global_transform.affine_inverse() * p     # +Y = out of the face
	var y0: float = float(tg.face) - T_THICK; var y1: float = float(tg.face)
	var dy := 0.0
	if l.y > y1: dy = l.y - y1
	elif l.y < y0: dy = y0 - l.y
	var rad := Vector2(l.x, l.z).length()
	var dr := maxf(0.0, rad - float(tg.r))
	return dy * dy + dr * dr <= PROJ_R * PROJ_R

## the target a world SEGMENT a→b touches (sampled every ≤ 5 cm — a projectile never skips a disc), or −1
func target_on_segment(a: Vector3, b: Vector3) -> int:
	var n := maxi(1, int(ceil(a.distance_to(b) / 0.05)))
	for i in targets.size():
		if targets[i].broken: continue
		var c := to_global(targets[i].at)
		if Geometry3D.get_closest_point_to_segment(c, a, b).distance_to(c) > float(targets[i].r) + PROJ_R + T_THICK: continue
		for k in n + 1:
			if _touches(i, a.lerp(b, float(k) / n)): return i
	return -1

func target_hit(i: int) -> void:
	var tg: Dictionary = targets[i]
	if tg.broken: return
	tg.hits = int(tg.hits) + 1; target_hits += 1
	tg.broken = true; tg.back_t = T_RESPAWN_S
	for id in tg.mm: targets_mm.multimesh.set_instance_transform(int(id), Transform3D(Basis().scaled(Vector3.ONE * 0.0001), (tg.node as Node3D).position))
	(tg.shape as CollisionShape3D).set_deferred("disabled", true)
	if is_inside_tree() and DisplayServer.get_name() != "headless": _shatter(tg)
	set_process(true)

## the target comes back (its disc + its collider)
func target_respawn(i: int) -> void:
	var tg: Dictionary = targets[i]
	if not tg.broken: return
	tg.broken = false
	for j in (tg.mm as Array).size(): targets_mm.multimesh.set_instance_transform(int(tg.mm[j]), tg.xf[j])
	(tg.shape as CollisionShape3D).set_deferred("disabled", false)

func targets_tick(dt: float) -> void:
	for i in targets.size():
		var tg: Dictionary = targets[i]
		if not tg.broken: continue
		tg.back_t = float(tg.back_t) - dt
		if tg.back_t <= 0.0: target_respawn(i)

## the break: T_PIECES wedges of the disc fly off its face and fall (looks only: decor, gone in ~1.4 s)
var _piece_mesh: ArrayMesh = null
func _shatter(tg: Dictionary) -> void:
	if _piece_mesh == null:
		var cm := CylinderMesh.new(); cm.top_radius = 1.0; cm.bottom_radius = 1.0; cm.height = T_THICK; cm.radial_segments = T_PIECES; cm.rings = 1
		var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
		# one wedge = the disc's 1/T_PIECES sector: a thin box placed half-way out, sized to the sector
		var bm := BoxMesh.new(); bm.size = Vector3(TAU / T_PIECES * 0.5, T_THICK, 0.5)
		stl.append_from(bm, 0, Transform3D(Basis(), Vector3(0, 0, 0.5)))
		_piece_mesh = stl.commit()
	var root: Node3D = tg.node
	var r := float(tg.r)
	for k in T_PIECES:
		var a := TAU * k / T_PIECES
		var mi := MeshInstance3D.new(); mi.mesh = _piece_mesh; mi.material_override = target_material(); mi.name = "TargetPiece"
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; Solid.decor(mi)
		add_child(mi)
		mi.transform = root.transform * Transform3D(Basis(Vector3.UP, a).scaled(Vector3(r, 1.0, r)), Vector3(0, float(tg.face) - T_THICK * 0.5, 0))
		var out: Vector3 = (root.basis * Basis(Vector3.UP, a) * Vector3(0, 0, 1)).normalized()
		var v: Vector3 = out * randf_range(1.5, 3.0) + (root.basis.y.normalized()) * randf_range(1.0, 2.5)
		var tw := create_tween(); tw.set_parallel(true)
		var p0 := mi.position
		tw.tween_method(func(u: float): mi.position = p0 + v * u + Vector3.DOWN * 4.9 * u * u, 0.0, 1.4, 1.4)
		tw.tween_property(mi, "rotation", mi.rotation + Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6)), 1.4)
		tw.chain().tween_callback(mi.queue_free)

## every live projectile of every power (world positions), keyed: fire balls, ice balls, water parcels, moving earth rocks
func projectiles() -> Dictionary:
	var out := {}
	var pw = Net.get("powers") if Net else null
	if pw == null: return out
	var fc = pw.get("fire")
	if fc != null and fc.get("balls") is Dictionary:
		for k in fc.balls: if fc.balls[k].get("pos") is Vector3 and not thrown_skip(fc.balls[k]): out["f%s" % k] = fc.balls[k].pos
	var ic = pw.get("ice")
	if ic != null and ic.get("ices") is Dictionary:
		for k in ic.ices: if ic.ices[k].get("pos") is Vector3 and not thrown_skip(ic.ices[k]): out["i%s" % k] = ic.ices[k].pos
	var wc = pw.get("water")
	if wc != null and wc.get("parcels") is Dictionary:
		for k in wc.parcels: if wc.parcels[k].get("pos") is Vector3 and not thrown_skip(wc.parcels[k]): out["w%s" % k] = wc.parcels[k].pos
	var ec = pw.get("earth")
	if ec != null and ec.get("rocks") is Dictionary:
		for k in ec.rocks:
			var b = ec.rocks[k].get("body")
			if b is RigidBody3D and is_instance_valid(b) and (b as RigidBody3D).linear_velocity.length() > 4.0 and not thrown_skip(ec.rocks[k]): out["e%s" % k] = (b as Node3D).global_position
	return out

## (temple9) a projectile that is NOT thrown: caught / held / hovering by a hand (fire + water "held"), an earth rock under a Hold
## or a Flick, anything still charging — never a hit
static func thrown_skip(d: Dictionary) -> bool:
	if d.has("held") or d.has("held_by") or d.has("charging"): return true
	if not (d.get("holds", {}) as Dictionary).is_empty() or d.has("flick"): return true
	return false

## one hit-poll step over a projectile snapshot (tests call it with plain dicts): a projectile that crossed a target since its
## last sample counts ONE hit, then it's spent for that target until it leaves (no double count while it sits there)
var _spent := {}
func hit_step(now: Dictionary) -> int:
	var n := 0
	for k in now:
		var p: Vector3 = now[k]
		var a: Vector3 = _prev.get(k, p)
		var i := target_on_segment(a, p)
		if i >= 0 and _spent.get(k, -1) != i: target_hit(i); _spent[k] = i; n += 1
		elif i < 0: _spent.erase(k)
	# (temple9) a projectile that VANISHED since the last poll burst on something — on a SOLID target it bursts on the disc, so it
	# is gone before a poll sees it there: its last leg, carried on along its last step (×2), counts if it reaches a disc
	for k in _prev:
		if now.has(k) or not _prev2.has(k): continue
		var a: Vector3 = _prev[k]; var d: Vector3 = a - (_prev2[k] as Vector3)
		var i := target_on_segment(a, a + d * 2.0)
		if i >= 0 and _spent.get(k, -1) != i: target_hit(i); n += 1
	_prev2 = _prev
	_prev = now.duplicate()
	for k in _spent.keys(): if not now.has(k): _spent.erase(k)
	return n
var _prev2 := {}

func _process(dt: float) -> void:
	targets_tick(dt)
	if not rock_spots.is_empty():
		_vis_acc -= dt
		if _vis_acc <= 0.0: _vis_acc = 0.5; stock_vis_step()
	_poll -= dt
	if _poll > 0.0: return
	_poll = 1.0 / 30.0
	var w = Net.world if Net else null
	var me = w.get("player") if w else null
	if not (me is Node3D) or not is_instance_valid(me) or (me as Node3D).global_position.distance_to(global_position) > NEAR_M:
		if not _prev.is_empty(): _prev = {}; _prev2 = {}
		return
	hit_step(projectiles())

# ---------------------------------------------------------------- reserved spots + signs
func _build_reserved(lk: Dictionary) -> void:
	# a flush inlay so the spots read as places (decor, no collider): the dais ring + two NPC circles + the teaching row's strip
	var m := StandardMaterial3D.new(); m.albedo_color = (lk.ring as Color).darkened(0.1); m.roughness = 0.7
	var parts := [[DAIS, DAIS_R, 48]]
	for s in NPC_SPOTS: parts.append([s, NPC_R, 24])
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		var cm := CylinderMesh.new(); cm.top_radius = p[1]; cm.bottom_radius = p[1]; cm.height = 0.008; cm.radial_segments = p[2]; cm.rings = 1
		stl.append_from(cm, 0, Transform3D(Basis(), (p[0] as Vector3) + Vector3(0, 0.004, 0)))
	var a: Vector3 = TEACH_ROW[0]; var b: Vector3 = TEACH_ROW[1]
	var bm := BoxMesh.new(); bm.size = Vector3(b.x - a.x + 2.0, 0.008, 0.25)
	stl.append_from(bm, 0, Transform3D(Basis(), (a + b) * 0.5 + Vector3(0, 0.004, TEACH_HALF_D)))
	stl.append_from(bm, 0, Transform3D(Basis(), Vector3((a.x + b.x) * 0.5, 0.004, TEACH_ROW2_Z + TEACH2_HALF_D)))   # (int8dw) row 2's strip
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = m; mi.name = "ReservedInlay"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS_M
	add_child(mi)                                                                   # (solid9-1123: no longer decor — solid)

func _build_signs(lk: Dictionary) -> void:
	for sx: float in [-1.0, 1.0]:
		var l := Label3D.new(); l.name = "GymSign_%s" % ("L" if sx < 0 else "R")
		l.text = "%s\nclimb · swing · jump · hit the targets" % str(lk.title)
		l.font_size = 64; l.pixel_size = 0.003; l.outline_size = 8; l.outline_modulate = Color(0, 0, 0, 0.8)
		l.modulate = Color(1, 0.95, 0.85); l.double_sided = false; l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.visibility_range_end = VIS_M
		var lint := get_node("GymStone")
		l.position = Vector3(sx * (ENTRY_X[0] + ENTRY_X[1]) * 0.5, WALL_H - 0.5, GD * 0.5 + WT + 0.01)
		TextBoard.mounted(l, lint)
		add_child(l)

# ---------------------------------------------------------------- FIRE: torches + the GREAT FLAME (DK-D8-51)
## (perf, temples8d: 18 torch.gd torches measured ≈ +80 draws at the fire gate) the gym's torches are ONE module stamped 18× the
## cheap way: every iron bracket in ONE mesh (1 draw), every flame from ONE particle system emitting at all the flame points
## (1 draw), a warm light on every TORCH_LIGHT_EVERY-th (Forward Mobile lights ≤ 8 per mesh: the merged walls see them all).
## Each torch keeps an anchor node with its FlamePoint (group fire_static ⇒ Fire draws from it, lights what's held in it).
const TORCH_FLAME := Vector3(0, 0.5, 0.27)   ## the flame, torch-local (torch.gd's)
const TORCH_LIGHT_EVERY := 3
const TORCH_STICK_IN := 0.16        ## (temple9) the stick's foot inside the bracket: its collider starts above it
var _torch_lights: Array = []
func _build_torches() -> void:
	# (temple9-1123, DK-9-T, Zeke VR 11-22 22:22:53 "we already have normal torches … just copy and paste them, why a new style")
	# every torch IS torch.gd's torch: its own parts (bracket + wooden stick + cup, torch.gd.parts()) stamped per torch, merged per
	# material (2 draws for the gym), solid where torch.gd is solid (bracket + stick)
	var TorchS = load("res://scripts/torch.gd")
	var parts: Array = TorchS.parts()
	var stl := {}
	for k in ["iron", "wood"]: stl[k] = SurfaceTool.new(); (stl[k] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb := StaticBody3D.new(); sb.name = "TorchBodies"
	var pts := PackedVector3Array()
	var i := 0
	for t in layout_torches():
		var n: Vector3 = t[1]
		var tn := Node3D.new(); tn.name = "GymTorch_%d" % i
		tn.position = t[0]; tn.rotation.y = atan2(n.x, n.z)                 # the torch's +Z (its bracket's front) along n
		add_child(tn); torches.append(tn)
		var xf := tn.transform
		for p in parts:
			(stl[str(p[2])] as SurfaceTool).append_from(p[0], 0, xf * (p[1] as Transform3D))
			if bool(p[3]):
				# the part's box; the stick's starts where it leaves the bracket (its foot sits IN the bracket: one solid, no
				# self-overlap — PropGuard's 6 mm rule)
				var ab: AABB = (p[0] as Mesh).get_aabb()
				if str(p[2]) == "wood": ab = AABB(ab.position + Vector3(0, TORCH_STICK_IN, 0), ab.size - Vector3(0, TORCH_STICK_IN, 0))
				var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = ab.size; cs.shape = bs
				cs.transform = xf * (p[1] as Transform3D) * Transform3D(Basis(), ab.get_center()); sb.add_child(cs)
		var fp := Node3D.new(); fp.name = "FlamePoint"; fp.position = TorchS.FLAME_AT; fp.add_to_group("fire_static")
		tn.add_child(fp)
		pts.append(xf * TorchS.FLAME_AT)
		if i % TORCH_LIGHT_EVERY == 0:
			var l := OmniLight3D.new(); l.name = "TorchLight"; l.light_color = Color(1.0, 0.58, 0.28); l.omni_range = 9.0; l.omni_attenuation = 1.3
			l.light_energy = 1.8; l.shadow_enabled = false; l.position = TorchS.FLAME_AT + Vector3(0, 0.1, 0.05)
			l.distance_fade_enabled = true; l.distance_fade_begin = 40.0; l.distance_fade_length = 10.0
			tn.add_child(l); _torch_lights.append(l)
		i += 1
	for k in ["iron", "wood"]:
		var mi := MeshInstance3D.new(); mi.mesh = (stl[k] as SurfaceTool).commit(); mi.name = "Torch_" + k
		mi.material_override = TorchS.iron_material() if k == "iron" else TorchS.wood_material()
		mi.visibility_range_end = VIS_M; Solid.decor(mi); add_child(mi)
	add_child(sb)
	if DisplayServer.get_name() == "headless": return
	add_child(_torch_flames(pts))

## all the torches' flames from ONE GPUParticles3D (EMISSION_SHAPE_POINTS over every flame point; torch_fire's look + material)
func _torch_flames(pts: PackedVector3Array) -> GPUParticles3D:
	var img := Image.create(pts.size(), 1, false, Image.FORMAT_RGBF)
	for k in pts.size(): img.set_pixel(k, 0, Color(pts[k].x, pts[k].y, pts[k].z))
	var p := GPUParticles3D.new(); p.name = "TorchFlames"; p.amount = 26 * pts.size(); p.lifetime = 0.55; p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-GW * 0.5 - 1.0, 0, -GD * 0.5 - 1.0), Vector3(GW + 2.0, WALL_H + 2.0, GD + 2.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS; pm.emission_point_texture = ImageTexture.create_from_image(img)
	pm.emission_point_count = pts.size()
	pm.direction = Vector3.UP; pm.spread = 10.0; pm.initial_velocity_min = 0.3; pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0, 1.4, 0); pm.damping_min = 0.6; pm.damping_max = 1.2; pm.scale_min = 0.9; pm.scale_max = 1.5
	var sc := Curve.new(); sc.add_point(Vector2(0, 0.6)); sc.add_point(Vector2(0.25, 1.0)); sc.add_point(Vector2(1, 0.1))
	var sct := CurveTexture.new(); sct.curve = sc; pm.scale_curve = sct
	var g := Gradient.new(); g.set_color(0, Color(1.0, 0.95, 0.7, 1.0)); g.set_color(1, Color(0.8, 0.12, 0.02, 0.0)); g.add_point(0.3, Color(1.0, 0.6, 0.15, 0.9))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.14, 0.2); q.material = TorchFire._additive()
	p.draw_pass_1 = q; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; p.visibility_range_end = VIS_M
	return p

const FLAME_BOWL_R := 2.1
const FLAME_BOWL_H := 1.1
const FLAME_H := 9.0                 ## [tune] how tall the great flame licks (the tongues fade out ~2/3 of the way)
func _build_flame() -> void:
	var root := Node3D.new(); root.name = "GreatFlame"; root.position = RING_C; add_child(root)
	flame = root
	# (solid9-1123, DK-9-T) the flame column is a HAZARD (no collider — you can reach into it): bodies never park in it
	Hazards.mark(root, FLAME_BOWL_R + 0.2, 0.0, FLAME_BOWL_H + FLAME_H * 0.7, "the great flame")
	# the brazier: a stone drum + an iron rim (one collider: the drum)
	var drum := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = FLAME_BOWL_R; cm.bottom_radius = FLAME_BOWL_R * 0.8
	cm.height = FLAME_BOWL_H; cm.radial_segments = 40; drum.mesh = cm; drum.position = Vector3(0, FLAME_BOWL_H * 0.5, 0)
	drum.material_override = load("res://scripts/element_mats.gd").mats("fire").trim; drum.name = "Brazier"   # (temple9) skyrite, not sandstone
	root.add_child(drum)
	# (solid9-1123, DK-9-S) the collider = the drawn drum (a convex hull of its mesh): the old straight CylinderShape of the TOP radius
	# stood up to 0.42 m proud of the tapered foot — an invisible wall round the great flame (solid_audit S2)
	var sb := Solid.hull(drum); sb.name = "BrazierBody"
	var coals := MeshInstance3D.new(); var cc := CylinderMesh.new(); cc.top_radius = FLAME_BOWL_R * 0.9; cc.bottom_radius = FLAME_BOWL_R * 0.9
	cc.height = 0.02; cc.radial_segments = 40; coals.mesh = cc; coals.position = Vector3(0, FLAME_BOWL_H + 0.01, 0); coals.name = "Coals"
	var cmat := StandardMaterial3D.new(); cmat.albedo_color = Color(0.25, 0.06, 0.02); cmat.emission_enabled = true
	cmat.emission = Color(1.0, 0.35, 0.08); cmat.emission_energy_multiplier = 2.5; coals.material_override = cmat
	coals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; Solid.decor(coals); root.add_child(coals)
	# fire_static points up the flame's column: drawing fire, igniting what's held in it — the flame IS a fire source
	for h: float in [0.4, 1.6, 3.0]:
		for off in ([Vector3.ZERO] if h > 1.0 else [Vector3(0.9, 0, 0), Vector3(-0.9, 0, 0), Vector3(0, 0, 0.9), Vector3(0, 0, -0.9)]):
			var fp := Node3D.new(); fp.name = "FlamePoint_%d" % flame_points.size(); fp.position = Vector3(0, FLAME_BOWL_H + h, 0) + off
			fp.add_to_group("fire_static"); root.add_child(fp); flame_points.append(fp)
	var light := OmniLight3D.new(); light.name = "FlameLight"; light.light_color = Color(1.0, 0.55, 0.25); light.omni_range = 22.0
	light.omni_attenuation = 1.2; light.light_energy = 4.0; light.shadow_enabled = false; light.position = Vector3(0, FLAME_BOWL_H + 2.0, 0)
	light.distance_fade_enabled = true; light.distance_fade_begin = 50.0; light.distance_fade_length = 10.0
	root.add_child(light)
	_flame_light = light
	if DisplayServer.get_name() == "headless": return
	# (temples8d) the fire power's OWN upright flame flipbook (fire_power_fx mats.flame — the burning fist's tongues, already
	# compiled/prewarmed: no new pipeline), scaled to a bonfire: big tongues over a hotter inner ring. Additive dots read as a
	# white ball in daylight (stills 11-22) — the flipbook reads as FLAME.
	root.add_child(_flame_tongues("GreatFlameTongues", Vector2(2.4, 4.8), 34, 1.3, 1.3, Vector2(2.6, 4.2)))
	root.add_child(_flame_tongues("GreatFlameCore", Vector2(1.5, 3.0), 26, 1.0, 0.6, Vector2(2.0, 3.0)))
	root.add_child(_embers(Vector3(0, FLAME_BOWL_H + 0.5, 0)))

var _flame_light: OmniLight3D
var _ft := 0.0
var _noise := FastNoiseLite.new()
func _physics_process(dt: float) -> void:
	if _flame_light == null: set_physics_process(false); return
	_ft += dt
	_flame_light.light_energy = 4.0 + _noise.get_noise_1d(_ft * 60.0) * 1.4
	for k in _torch_lights.size(): (_torch_lights[k] as OmniLight3D).light_energy = 1.8 + _noise.get_noise_1d(_ft * 90.0 + k * 37.0) * 0.8

func _flame_tongues(nm: String, quad: Vector2, n: int, life: float, r: float, vel: Vector2) -> GPUParticles3D:
	var FPX = load("res://scripts/fire_power_fx.gd")
	FPX.build()
	var p: GPUParticles3D = FPX._parts(nm, "fist", FPX.mats.flame, quad, n, life, r, FLAME_H + 2.0)
	var pm: ParticleProcessMaterial = p.process_material
	pm.direction = Vector3.UP; pm.spread = 6.0; pm.initial_velocity_min = vel.x; pm.initial_velocity_max = vel.y
	pm.gravity = Vector3(0, 1.2, 0); pm.damping_min = 0.2; pm.damping_max = 0.6
	p.position = Vector3(0, FLAME_BOWL_H + quad.y * 0.35, 0); p.preprocess = life
	p.visibility_range_end = VIS_M + 30.0
	return p

func _embers(at: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.position = at; p.amount = 40; p.lifetime = 3.0; p.local_coords = false; p.name = "Embers"
	p.visibility_aabb = AABB(Vector3(-5, -1, -5), Vector3(10, 14, 10))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 1.2
	pm.direction = Vector3.UP; pm.spread = 30.0; pm.initial_velocity_min = 1.5; pm.initial_velocity_max = 3.5
	pm.gravity = Vector3(0, 0.6, 0); pm.scale_min = 0.6; pm.scale_max = 1.2
	pm.turbulence_enabled = true; pm.turbulence_noise_strength = 1.0
	var g := Gradient.new(); g.set_color(0, Color(1.0, 0.8, 0.4, 1.0)); g.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.06, 0.06); q.material = TorchFire._additive()
	p.draw_pass_1 = q; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = VIS_M
	return p

# ---------------------------------------------------------------- WATER: pools on every level
func _build_pools() -> void:
	var stone := PBR.mat("marble", 1.5, Color(0.7, 0.74, 0.8))
	var curbs := []
	var i := 0
	var wst := SurfaceTool.new(); wst.begin(Mesh.PRIMITIVE_TRIANGLES)     # (perf) every pool's water in ONE mesh (1 draw)
	for pl in layout_pools():
		var at: Vector3 = pl[0]; var r := float(pl[1])
		var segs := maxi(12, int(r * 8.0))
		for s in segs:
			var a := TAU * (s + 0.5) / segs
			var c := Vector3(cos(a), 0, sin(a)) * (r + POOL_CURB_W * 0.5)
			var len := TAU * (r + POOL_CURB_W) / segs + 0.02
			curbs.append([Vector3(POOL_CURB_W, POOL_CURB_H, len), at + c + Vector3(0, POOL_CURB_H * 0.5, 0), Basis(Vector3.UP, -a)])
		var fw := Node3D.new(); fw.set_script(FountainWater); fw.name = "GymPool_%d" % i
		fw.set_meta("label", "water gym pool %d (infinite water source)" % i)
		fw.set("radius", r)
		add_child(fw)
		fw.position = at + Vector3(0, POOL_CURB_H - 0.05 - FountainWater.LEVEL, 0)
		var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = POOL_CURB_H - 0.05; cm.radial_segments = 40
		wst.append_from(cm, 0, Transform3D(Basis(), at + Vector3(0, (POOL_CURB_H - 0.05) * 0.5, 0)))
		pools.append({"body": fw, "at": at, "r": r})
		i += 1
	var water := MeshInstance3D.new(); water.name = "GymPoolWater"; water.mesh = wst.commit(); water.material_override = PoolFx.pool_surface_material()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; water.visibility_range_end = VIS_M
	Solid.decor(water); add_child(water)
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb := StaticBody3D.new(); sb.name = "PoolCurbsBody"
	for p in curbs:
		var b := BoxMesh.new(); b.size = p[0]; stl.append_from(b, 0, Transform3D(p[2], p[1]))
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = p[0]; cs.shape = sh
		cs.transform = Transform3D(p[2], p[1]); sb.add_child(cs)
	MeshTangents.gen(stl, "temple_gym.pool_curbs")
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = stone; mi.name = "PoolCurbs"
	add_child(mi); mi.add_child(sb)

# ---------------------------------------------------------------- (temple9) WATER: the RIVER + the WATERFALL
## the river: a curbed channel across the floor along the upper deck's foot (gym-local), and the waterfall pouring off the upper
## deck's edge into it — both open water (gym_water_rect.gd: draw / splash / float), the fall drawable along its whole height
const RIVER_Z := -11.0
const RIVER_W := 0.8
const RIVER_X := 17.4               ## its ends |x| (the side decks start at GW/2 − SIDE_D)
const FALL_X := -11.3               ## the waterfall's centre x (clear of the ladders, parapets and targets)
const FALL_W := 1.4
const FALL_LIP_Z := RIVER_Z - 0.05  ## the spout's front edge (over the river's middle)
var river: Node3D = null
var waterfall: Node3D = null
static func river_curbs() -> Array:
	var out := []
	for sz: float in [-1.0, 1.0]:
		out.append([Vector3(RIVER_X * 2.0 + 2.0 * POOL_CURB_W, POOL_CURB_H, POOL_CURB_W), Vector3(0, POOL_CURB_H * 0.5, RIVER_Z + sz * (RIVER_W * 0.5 + POOL_CURB_W * 0.5))])
	for sx: float in [-1.0, 1.0]:
		out.append([Vector3(POOL_CURB_W, POOL_CURB_H, RIVER_W), Vector3(sx * (RIVER_X + POOL_CURB_W * 0.5), POOL_CURB_H * 0.5, RIVER_Z)])
	return out

func _build_river() -> void:
	var GWR = load("res://scripts/gym_water_rect.gd")
	var lvl: float = POOL_CURB_H - 0.05
	var rv := Node3D.new(); rv.set_script(GWR); rv.name = "GymRiver"; rv.set_meta("label", "water gym river (open water)")
	rv.set("half_x", RIVER_X); rv.set("half_z", RIVER_W * 0.5); rv.set("top", lvl)
	add_child(rv); rv.position = Vector3(0, 0, RIVER_Z); river = rv
	var wst := SurfaceTool.new(); wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bm := BoxMesh.new(); bm.size = Vector3(RIVER_X * 2.0, lvl, RIVER_W); wst.append_from(bm, 0, Transform3D(Basis(), Vector3(0, lvl * 0.5, RIVER_Z)))
	# the waterfall: a sheet off the upper deck's edge (a stone spout lip over it), landing in the river — drawn with the fountain's
	# own FALLING water (water_fall.gdshader: the pattern runs down, foam at the foot; one shared pipeline)
	var fz := FALL_LIP_Z - 0.05                                  # the sheet drops off the spout's front edge, into the river
	var fh: float = UPPER_TOP + 0.1 - lvl
	var sheet := BoxMesh.new(); sheet.size = Vector3(FALL_W, fh, 0.08)
	var fall := MeshInstance3D.new(); fall.name = "GymWaterfallSheet"; fall.mesh = sheet
	var fm := ShaderMaterial.new(); fm.shader = load("res://scripts/water_fall.gdshader"); fm.set_shader_parameter("tint", Color(0.45, 0.72, 0.95, 0.55))
	fall.material_override = fm; fall.set_instance_shader_parameter("flow", -1.0); fall.set_instance_shader_parameter("span", fh)
	fall.position = Vector3(FALL_X, lvl + fh * 0.5, fz); fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; fall.visibility_range_end = VIS_M
	Solid.decor(fall); add_child(fall)
	var water := MeshInstance3D.new(); water.name = "GymRiverWater"; water.mesh = wst.commit(); water.material_override = PoolFx.pool_surface_material()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; water.visibility_range_end = VIS_M
	Solid.decor(water); add_child(water)
	var wf := Node3D.new(); wf.set_script(GWR); wf.name = "GymWaterfall"; wf.set_meta("label", "water gym waterfall (draw from it)")
	wf.set("half_x", FALL_W * 0.5); wf.set("half_z", 0.2); wf.set("top", UPPER_TOP + 0.1)
	add_child(wf); wf.position = Vector3(FALL_X, 0, fz); waterfall = wf
	var parts := river_curbs()
	var z0 := -GD * 0.5 + UPPER_D - 0.5                                                                             # the spout: on the deck, jutting out over the river
	parts.append([Vector3(FALL_W + 0.3, 0.2, FALL_LIP_Z - z0), Vector3(FALL_X, UPPER_TOP + 0.1, (z0 + FALL_LIP_Z) * 0.5)])
	_merge_solid("RiverStone", parts, PBR.mat("marble", 1.5, Color(0.7, 0.74, 0.8)))
	pools.append({"body": rv, "at": Vector3(0, 0, RIVER_Z), "r": RIVER_W * 0.5})

# ---------------------------------------------------------------- EARTH: rocks that always come back
func _build_rocks() -> void:
	var ec = Net.powers.get("earth") if Net.get("powers") != null else null
	for r in layout_rocks():
		var at := to_global(r[0] as Vector3)
		var yaw := float(r[2]) + global_rotation.y
		rock_spots.append({"at": at, "kind": str(r[1]), "yaw": yaw})
		if ec != null and ec.has_method("add_stock"): ec.add_stock(at, str(r[1]), yaw)

## (perf, temples8d: the 15 stock rocks measured ≈ +20 draws at the earth court's gate, through two walls — Mobile has no
## occlusion culling) a rock SITTING ON its stock spot is drawn only within STOCK_VIS_M (from inside the gym every one shows);
## knocked off its spot it's an ordinary rock again (range cleared). Client-local looks only: nothing networked changes.
const STOCK_VIS_M := 40.0
var _vis_acc := 0.0
func stock_vis_step() -> int:
	var ec = Net.powers.get("earth") if Net and Net.get("powers") != null else null
	if ec == null or not (ec.get("rocks") is Dictionary): return 0
	var n := 0
	for rid in ec.rocks:
		var b = ec.rocks[rid].get("body")
		if not (b is Node3D) or not is_instance_valid(b): continue
		var p: Vector3 = (b as Node3D).global_position
		var on := false
		for sp in rock_spots:
			var d: Vector3 = p - (sp.at as Vector3)
			# (temple9) up to its OWN half-height (a 3 m native column's centre stands 1.5 m up)
			if Vector2(d.x, d.z).length() < 0.6 and d.y > -0.2 and d.y < EarthPow.half_h(str(sp.kind)) + 0.3: on = true; break
		if not on and not (b as Node).has_meta("gym_vis"): continue
		var want := STOCK_VIS_M if on else 0.0
		for c in (b as Node).get_children():
			if c is GeometryInstance3D: (c as GeometryInstance3D).visibility_range_end = want
		if on: (b as Node).set_meta("gym_vis", true); n += 1
		else: (b as Node).remove_meta("gym_vis")
	return n

func describe() -> Dictionary:
	return {"element": element, "at": [global_position.x, global_position.y, global_position.z], "blocks": blocks.size(),
		"bars": bars.size(), "rungs": rungs.size(), "ramps": ramps.size(), "targets": targets.map(func(t): return t.hits), "torches": torches.size(), "pools": pools.size(),
		"rocks": rock_spots.size(), "flame": flame != null}
