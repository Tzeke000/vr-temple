extends RefCounted
## SPLEEF RULES (spleef-1105, Zeke's decisions Q7–Q15 in research/spleef_minigame_2026-11-04.md) — the pure part: no nodes,
## no network, so the unit suite (harness/unit/spleef_unit.gd) proves it in milliseconds and the server, the offline game
## and the tests all judge with the SAME numbers.
##   · the floor is a MAX_SIDE × MAX_SIDE grid of 1 m tiles over a visible pit; a round uses the centred side × side square
##     that fits its player count (2–8 players, the arena GROWS as more join — Q11)
##   · a tile has HP 1.0; a hit takes damage from its physical impulse (the same v_eq idea as breaks.gd: a velocity change
##     scaled by the hitter's mass + hardness), CAPPED per hit, and one tile per player per HIT_COOLDOWN at most (a VR
##     flail and a desktop click-spam top out at the same rate — doc §4); cracked past CRACK_AT, gone at 1.0
##   · the floor MATERIAL is picked per round (Q9): it scales how much a hit does
##   · out = your head drops OUT_DROP below the floor top (a real fall into the pit — Q15); last one standing wins

const MAX_SIDE := 16                ## tiles (1 m) — the pit + the deck are built for the 8-player floor
const PER_FLOOR := MAX_SIDE * MAX_SIDE
## STACKED FLOORS (spleef2-1105, Zeke 11-05: "5–10 stacked floors, the death pit under the bottom-most only, more players ⇒
## more floors"). Floor 0 = the BOTTOM one (over the pit); a round uses floors 0..n−1 and starts everyone on the top one.
## A tile index is floor × PER_FLOOR + the cell, so every per-tile path (hits, packing, the colliders' meta) is unchanged.
const MIN_FLOORS := 5
const MAX_FLOORS := 10
const GAP := 3.5                    ## m from one floor's top to the next one's: a 3.25 m clear drop ≈ 0.8 s of falling —
                                    ## long enough to SEE (and to look for the floor below), short enough to keep playing;
                                    ## 3.25 m headroom over a standing head of 1.7 m means a raised shovel never scrapes the
                                    ## floor above (Hypixel-style layers read best with a gap you can look down through)
const N_TILES := PER_FLOOR * MAX_FLOORS
const TILE := 1.0
const THICK := 0.25
const CRACK_AT := 0.7               ## = glass's crack fraction (breaks.gd)
const HIT_COOLDOWN := 0.25          ## s per player between tile hits (doc §4)
const HIT_CAP := 0.75               ## the most ONE hit takes off a whole tile (no one-shot from a lucky 40 m/s glitch)
const REACH_M := 2.2                ## shovel mode: the striker's head must be within this of the tile (melee; arm + shovel)
const THROW_M := 30.0               ## snowball mode: the thrower's head within this (a real throw, the deck to the far edge)
const OUT_DROP := 1.6               ## m under the floor top ⇒ out (the pit is PIT_D deep: a standing head is ~1.6 m up)
const MIN_PLAYERS := 2
## SOLO PRACTICE (spleef-1109, Zeke 11-08/11-09: "Zeke ready 1 of 1" never started — "a way to play as a single player so that
## I or anyone can test it"). One player presses PLAY SOLO on the kiosk: the same countdown, floors, tools, breaking and falls,
## but the round ends when you fall through the bottom floor or after SOLO_S; the score is how long you stayed up + tiles you
## broke. A practice round never touches the leaderboard, and the 2+ multiplayer rules above are unchanged.
const SOLO_S := 120.0
const READY_TIMEOUT_S := 30.0       ## ≥ 2 ready but someone in the lobby isn't: start with the ready ones after this (one AFK
                                    ## must never block everyone — game-minigames-open-world §3)
const RULE_COOLDOWN_S := 1.5        ## a rule board setting can't be flipped again sooner (no flip wars)
const DESKTOP_RELOAD_S := 1.8       ## Zeke 11-05: a desktop snowball reloads this long after a throw (the server enforces it too)
const SNOW_KG := 0.15
const MAX_THROW := 25.0             ## m/s the server accepts for a snowball (a pro pitch ~40, a real snowball throw 10–20)
const MAX_PLAYERS := 8
const LOBBY_S := 10.0               ## auto-start this long after the 2nd player joined (doc §5)
const COUNTDOWN_S := 5.0            ## in the WAITING AREA, after everyone's ready: then the ready players go up
const GRACE_S := 3.0                ## no breaking for the first seconds of play
const SUDDEN_S := 90.0              ## the outer ring crumbles from here, one ring every RING_S (rounds can't stall)
const RING_S := 10.0
const DRAW_S := 0.3                 ## the last two out within this of each other = a draw
const WINNER_S := 6.0               ## the winner's moment before the lobby opens again
const TOOLS := ["shovel", "snowball"]
const HITS := ["off", "on"]         ## Q8: no hitting (classic) | hitting + knockback
## Q9: per-round floor. dmg = damage multiplier (snow breaks easily, wood takes the most), colour, the debris' material
## (data/materials.json ids), the Impacts sound family
const MATERIALS := {
	"snow": {"dmg": 1.0, "col": Color(0.93, 0.95, 1.0), "crack": Color(0.72, 0.78, 0.9), "mat": "snow", "sfx": "foam"},
	"ice": {"dmg": 0.8, "col": Color(0.62, 0.85, 1.0, 1.0), "crack": Color(0.82, 0.93, 1.0), "mat": "ice", "sfx": "glass"},
	"glass": {"dmg": 0.9, "col": Color(0.55, 0.9, 0.85), "crack": Color(0.9, 1.0, 0.95), "mat": "glass", "sfx": "glass"},
	"wood": {"dmg": 0.55, "col": Color(0.62, 0.44, 0.27), "crack": Color(0.4, 0.27, 0.15), "mat": "oak", "sfx": "wood"}}
const MAT_ORDER := ["snow", "ice", "glass", "wood"]
## WHAT EACH FLOOR DOES (spleef-1109, Zeke 11-08: "ICE / GLASS / WOOD / SNOW — what's the difference?"), in plain words for the
## kiosk + the rule board. The feel words are TRUE of the game: ice is the one slippery floor (surfaces.gd walk μ 0.08 < the
## 0.20 a normal step needs — unit U18 checks it), the rest walk normally; the hit counts come from damage() below.
const MAT_FEEL := {"snow": "soft, breaks the easiest", "ice": "SLIPPERY: you slide, walk slowly", "glass": "hard, shatters",
	"wood": "TOUGHEST: takes the most hits"}
## a median hit (spleef.gd STRIKE_DV: a desktop/bot strike) per tool: [dv m/s, kg, hardness]
const MEDIAN_HIT := {"shovel": [6.5, 1.6, 1.0], "snowball": [12.0, 0.15, 0.35]}
## Q12: powers are OFF in a round unless the mode names one (powers.gd LIST ids). (spleef-1109, Zeke 11-08 in the headset:
## "FLIGHT POWER SHOULDN'T EXIST IN SPLEEF — you could float forever") ⇒ flight is NOT a spleef power: not on the POWER board,
## a client asking for it gets "powers off", and power_ok refuses it to a contestant even if a mode somehow named it. WEB
## stays (Zeke named only flight; a web still has to hang off something, and the floors above you break too).
const POWER_MODES := ["", "web"]
const BANNED_POWERS := ["flight"]
const KNOCK_MAX := 4.0              ## m/s — the biggest shove a hit gives in hit mode (a push, not a launch)
const KNOCK_COOLDOWN := 0.5

## 2–8 players → the floor's side in tiles: side ≥ √(32 m² × players), even (8 → 16 × 16 = 32 m² each, doc §6; 2 → 8 × 8)
static func side_for(players: int) -> int:
	return [8, 8, 8, 10, 12, 14, 14, 16, 16][clampi(players, MIN_PLAYERS, MAX_PLAYERS)]   # ≈ 32 m² a player (doc §6), even sides

## players → floors: clamp(players + 2, 5, 10) (2–3 → 5 … 8 → 10, Zeke's examples); a rule-board pick (5..10) overrides it
static func floors_for(players: int, pick := 0) -> int:
	if pick >= MIN_FLOORS and pick <= MAX_FLOORS: return pick
	return clampi(players + 2, MIN_FLOORS, MAX_FLOORS)

## tile index (0 .. N_TILES−1) ↔ grid cell + floor; the arena's local frame: the floors centred on x = z = 0, floor 0's top at
## y = 0 and floor f's top at f × GAP
static func idx(ix: int, iz: int, f := 0) -> int:
	return f * PER_FLOOR + iz * MAX_SIDE + ix

static func cell(i: int) -> Vector2i:
	var k := i % PER_FLOOR
	return Vector2i(k % MAX_SIDE, k / MAX_SIDE)

static func floor_of(i: int) -> int:
	return i / PER_FLOOR

static func centre(i: int) -> Vector3:
	var c := cell(i)
	return Vector3((c.x - MAX_SIDE * 0.5 + 0.5) * TILE, floor_of(i) * GAP, (c.y - MAX_SIDE * 0.5 + 0.5) * TILE)

## the tile under/at a local point: its floor = the nearest floor top at or below (a head 1.6 m up is still "on" it)
static func at(local: Vector3) -> int:
	var ix := int(floor(local.x / TILE + MAX_SIDE * 0.5)); var iz := int(floor(local.z / TILE + MAX_SIDE * 0.5))
	if ix < 0 or iz < 0 or ix >= MAX_SIDE or iz >= MAX_SIDE: return -1
	return idx(ix, iz, clampi(int(floor((local.y + 0.3) / GAP)), 0, MAX_FLOORS - 1))

## is tile i part of a round's floors: the centred side × side square on floors 0..floors−1
static func in_play(i: int, side: int, floors := MAX_FLOORS) -> bool:
	if floor_of(i) >= floors: return false
	var c := cell(i); var lo := (MAX_SIDE - side) / 2
	return c.x >= lo and c.y >= lo and c.x < lo + side and c.y < lo + side

## the ring a tile is on, counted from the outside of a side × side floor (0 = the outer ring) — sudden death
static func ring_of(i: int, side: int) -> int:
	var c := cell(i); var lo := (MAX_SIDE - side) / 2
	return mini(mini(c.x - lo, c.y - lo), mini(lo + side - 1 - c.x, lo + side - 1 - c.y))

## evenly spaced spawn points on a ring facing the centre (local, on the floor top) — players never start next to the edge
static func spawns(n: int, side: int) -> Array:
	var out := []
	var r := maxf(1.5, side * 0.5 - 2.0)
	for k in n:
		var a := TAU * k / maxf(1, n) + PI * 0.25
		out.append(Vector3(cos(a) * r, 0.0, sin(a) * r))
	return out

## a hit's damage to a tile: dv = the hitter's velocity change at the contact (m/s), kg its mass, hard its hardness 0..1.
## Same shape as breaks.gd's equivalent dv: v_eq = dv·√(min(kg, 4)/1 kg)·hard^(5/6); a tile breaks at v_eq ≈ 7 m/s total
## (snow), cracks at ~5. So a good shovel stab (1.6 kg steel at 6+ m/s) cracks snow in one and breaks it in two; a light
## tap (< 2 m/s) does nothing; a snowball (0.15 kg) at a real 12 m/s throw takes about a third.
const BREAK_VEQ := 7.0
const MIN_VEQ := 1.2
static func damage(dv: float, kg: float, hard: float, material: String) -> float:
	var veq := dv * sqrt(clampf(kg, 0.05, 4.0)) * pow(clampf(hard, 0.05, 1.0), 5.0 / 6.0)
	if veq < MIN_VEQ: return 0.0
	var m: Dictionary = MATERIALS.get(material, MATERIALS.snow)
	return minf(HIT_CAP, veq / BREAK_VEQ * float(m.dmg))

## how many median hits of `tool` break one tile of `material`
static func hits_to_break(material: String, tool: String) -> int:
	var h: Array = MEDIAN_HIT.get(tool, MEDIAN_HIT.shovel)
	var d := damage(float(h[0]), float(h[1]), float(h[2]), material)
	return int(ceil(0.999 / d)) if d > 0.0 else 99

## one plain line for a floor: "ICE — SLIPPERY: you slide, walk slowly · 2 stabs / 5 snowballs a tile"
static func floor_line(material: String, hits := true) -> String:
	var m := material if MATERIALS.has(material) else "snow"
	if not hits: return "%s floor: %s" % [m.to_upper(), MAT_FEEL[m]]
	return "%s — %s · %d stabs / %d snowballs a tile" % [m.to_upper(), MAT_FEEL[m], hits_to_break(m, "shovel"), hits_to_break(m, "snowball")]

## the round's state machine, as data (spleef2-1105: the READY gate in the waiting area at the bottom)
## lobby_n = players in the waiting area, ready = how many of them stand on a READY pad, ready_t = how long ≥ 2 have been ready
## idle (nobody waiting) → lobby → countdown (≥ 2 ready AND everyone in the lobby ready — or the AFK timeout) → play (the
## ready players are sent up) → winner → lobby. A countdown drops back to the lobby if fewer than 2 stay ready.
## solo (spleef-1109): a SOLO practice round — 1 player is enough to count down, and the round ends when nobody is left
## standing (you fell) or after SOLO_S, not when one is left
static func next_phase(phase: String, t_in: float, ready: int, alive: int, lobby_n := -1, ready_t := 0.0, solo := false) -> String:
	if lobby_n < 0: lobby_n = ready
	if solo:
		match phase:
			"countdown":
				if ready < 1: return "lobby"
				return "play" if t_in >= COUNTDOWN_S else ""
			"play": return "winner" if alive <= 0 or t_in >= SOLO_S else ""
	match phase:
		"idle": return "lobby" if lobby_n > 0 or ready > 0 else ""
		"lobby":
			if lobby_n == 0 and ready == 0: return "idle"
			if ready >= MIN_PLAYERS and (ready >= lobby_n or ready_t >= READY_TIMEOUT_S): return "countdown"
			return ""
		"countdown":
			if ready < MIN_PLAYERS: return "lobby"
			return "play" if t_in >= COUNTDOWN_S else ""
		"play": return "winner" if alive <= 1 else ""
		"winner": return "lobby" if t_in >= WINNER_S else ""
	return ""

## who won: alive = [peer ids still standing], outs = [[peer, t_out]] in order. → {winner: id | −1 (none), draw: [ids]}
static func decide(alive: Array, outs: Array) -> Dictionary:
	if alive.size() == 1: return {"winner": int(alive[0]), "draw": []}
	if alive.is_empty() and outs.size() >= 2:
		var last: Array = outs[outs.size() - 1]; var prev: Array = outs[outs.size() - 2]
		if float(last[1]) - float(prev[1]) <= DRAW_S: return {"winner": -1, "draw": [int(prev[0]), int(last[0])]}
		return {"winner": int(last[0]), "draw": []}           # (the last to fall outlasted the rest)
	if alive.is_empty() and outs.size() == 1: return {"winner": int(outs[0][0]), "draw": []}
	return {"winner": -1, "draw": []}

## PERSISTENT LEADERBOARD (Q14): {name_lower: {name, wins, rounds, draws, best_s}} — merged per round, sorted by wins
static func board_add(board: Dictionary, names: Array, winner: String, draw: Array, secs: float) -> Dictionary:
	for n in names:
		var k := str(n).to_lower()
		var e: Dictionary = board.get(k, {"name": str(n), "wins": 0, "rounds": 0, "draws": 0, "best_s": 0.0})
		e.name = str(n); e.rounds = int(e.rounds) + 1
		if str(n) == winner:
			e.wins = int(e.wins) + 1
			if float(e.best_s) <= 0.0 or secs < float(e.best_s): e.best_s = snappedf(secs, 0.1)
		if str(n) in draw: e.draws = int(e.draws) + 1
		board[k] = e
	return board

static func board_top(board: Dictionary, n := 8) -> Array:
	var rows: Array = board.values()
	rows.sort_custom(func(a, b): return int(a.wins) > int(b.wins) or (int(a.wins) == int(b.wins) and int(a.rounds) < int(b.rounds)))
	return rows.slice(0, n)

## a round's mode, cleaned (anything a client sends goes through this)
static func clean_mode(m: Dictionary) -> Dictionary:
	var out := {"tool": "shovel", "hits": "off", "material": "snow", "power": "", "floors": 0}
	if str(m.get("tool", "")) in TOOLS: out.tool = str(m.get("tool", ""))
	if str(m.get("hits", "")) in HITS: out.hits = str(m.get("hits", ""))
	if MATERIALS.has(str(m.get("material", ""))): out.material = str(m.get("material", ""))
	if str(m.get("power", "")) in POWER_MODES: out.power = str(m.get("power", ""))
	var fl = m.get("floors", 0)
	if (fl is int or fl is float) and int(fl) in FLOOR_PICKS: out.floors = int(fl)
	return out

const FLOOR_PICKS := [0, 5, 6, 7, 8, 9, 10]   ## the FLOORS board: 0 = auto (by players)

## the hip POCKET (VR, snowball rounds): where a hand reaches to pull a fresh snowball — beside the hip on that side, from the
## head's yaw only (a nod doesn't move your hips). side −1 = left, +1 = right
const POCKET := Vector3(0.2, -0.72, 0.02)
const POCKET_R := 0.22
static func pocket_spot(head: Transform3D, side: float) -> Vector3:
	var f := -head.basis.z; f.y = 0.0
	var yaw := Basis.looking_at(f.normalized() if f.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	return head.origin + yaw * Vector3(POCKET.x * side, POCKET.y, POCKET.z)

## the whole floor's state in 2 bits a tile (0 whole, 1 cracked, 2 gone, 3 not in play) → bytes (64 for 256 tiles)
static func pack(state: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray(); out.resize((state.size() + 3) / 4)
	for i in state.size(): out[i / 4] |= (state[i] & 3) << ((i % 4) * 2)
	return out

static func unpack(pk: PackedByteArray, n: int) -> PackedByteArray:
	var out := PackedByteArray(); out.resize(n)
	for i in n: out[i] = (pk[i / 4] >> ((i % 4) * 2)) & 3 if i / 4 < pk.size() else 3
	return out
