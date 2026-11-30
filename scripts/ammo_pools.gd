extends RefCounted
## AMMO POOLS (d7c-ammo-1115, DEPLOY 7C part 1) — the PURE rules: no nodes, no network, unit-tested (harness unit/ammo_pools_unit).
## Design: research/deploy7_body_tracking_plan_2026-11-14.md §10 + research/bonelab_ammo_bodyvitals_2026-11-14.md §1; Zeke's answers
## (lumen_docket "D7 ammo" 11-14 22:1x): rounds MOVE INTO the mag when it is drawn · a mag can be HANDED to a friend, who can put it
## in THEIR pouch to ADD its rounds to their pool · pools RESET each session · INFINITE AMMO = a menu TOGGLE beside Invulnerable,
## gated like the host cheats (offline always, online hosts only).
##
## BONELAB keeps three per-player pools (light / medium / heavy) and spends them a round per shot; the pouch hands out a mag of the
## HELD gun's type. LUMEN (learn + rewrite) keeps the S / M / L split for modern rounds and adds three ENERGY pools for the
## futuristic guns' cells — but the rounds LEAVE the pool when you draw (n = min(capacity, pool)), so a mag is honest about what
## it holds and can change hands. Nothing is wasted: a mag put back in the pouch, or one that despawns untouched, refunds.
## Units: modern pools count ROUNDS; energy pools count CHARGES (data/sonic/cells.json: 1 small-cell unit = 10 charges).
## (kick8c-1121) the five ENERGY firearms (laser/pulse pistol, laser rifle, railgun, energy cannon) draw a CELL of their size
## (firearms.json cell_size) from the matching energy pool; held to the gun's cell port it tops up the built-in cell (cell_topup).
const POOLS := ["s", "m", "l", "es", "em", "el"]
## §10.2's table: what you start the session with, what an ammo box adds, the most you can carry
const START := {"s": 40, "m": 60, "l": 15, "es": 30, "em": 40, "el": 40}
const BOX := {"s": 40, "m": 60, "l": 15, "es": 20, "em": 40, "el": 40}
const CAP := {"s": 120, "m": 180, "l": 45, "es": 60, "em": 120, "el": 160}
const LABEL := {"s": "S", "m": "M", "l": "L", "es": "E-S", "em": "E-M", "el": "E-L"}
const CELL_POOL := {"small": "es", "medium": "em", "large": "el", "pistol": "es", "rifle": "em"}     ## a cell size → its energy pool (XL: dock/bench only, never the hip); (gfenergy-1124) the GUN cells (pistol = a small's energy, rifle = a medium's) share those pools
const CARTRIDGE_POOL := {"9x19": "s", "556x45": "m", "12ga_00buck": "l", "762x54R": "l", "762x39": "m", "44mag": "l", "38spl": "s", "40x46_he": "l"}   ## fallback when the data has no "pool" (vrbugs-1121: +7.62×39 = M like BONELAB's AKM; guns8c-1121, Zeke 11-21: .44 = L like BONELAB's magnums, +.38 = S, +40 mm = L)
const CELL_CHARGES := {"small": 10, "medium": 20, "large": 40, "pistol": 10, "rifle": 20}   ## (kick8c-1121) a FULL cell's charges = data/sonic/cells.json energy × charges_per_unit (guard: ammo_pools_unit)
## (fix9cguns, Zeke VR 11-26 14:13 "leave the normal batteries the way they are") a gun's built-in charge PIECE (gfenergy's pistol /
## rifle cell, drawn on the gun) → the ORIGINAL battery the hip hands you for it; held at the gun's well it CHARGES the piece (ammo.gd)
const BATTERY := {"pistol": "small", "rifle": "medium"}
const CELL_INSERT_R := 0.08        ## (kick8c-1121) SERVER: a drawn cell whose SURFACE is this close to an energy gun's cell port (its readout spot) tops the gun up (ammo.gd cell_gap)
const LIVE_MAX := 4                ## live drawn mags per player (a 5th draw despawns the oldest unheld one, refunded)
const DRAWS_PER_S := 3             ## the hip may hand out ≤ 3 mags a second (shells: ≤ 4 — the tube's load cap)
const SHELLS_PER_S := 4
const HIP_TOL := 0.45              ## SERVER: its view of the drawing hand vs the hip spot it computes from its view of the head
## ═══ (magrule-1124, DK-GF-3 follow-up; Zeke Discord 11-24 08:5x) THE LOST-AMMO RULE — ONE rule for EVERY magazine + energy cell ═══
## "a magazine loose > 20 s returns to its RACK slot (NOT back into its gun — only a gun/world reset seats a mag), an EMPTY mag loose
## for > 1 min is DELETED". Loose = not held (any hand, desktop, bot, a remote holder), not seated in a gun, not docked. Applied by the
## SERVER (offline: me) to: the armory's rack mags (armory.gd _mag_watch → its rack-lip slot, never its gun), the hip-drawn mags + cells
## (ammo.gd: home = the pouch it came from, refunded), the SONIC-1 bench cells (sonic_station.gd: home = a free dock of their size).
## An EMPTY permanent one (armory mag, bench cell) is RETIRED: out of the world on every peer until a world reset (ammo.gd retire).
const LOST_RETURN_S := 20.0        ## a LOADED (rounds/charges > 0) loose mag/cell goes HOME after this
const LOST_EMPTY_S := 60.0         ## an EMPTY loose mag/cell is DELETED after this (it never goes home: home is for loaded ones)
const DROP_DESPAWN_S := LOST_RETURN_S   ## (d7c names, kept for readers) a drawn mag: back to the pouch, refunded
const EMPTY_DESPAWN_S := LOST_EMPTY_S   ## …an EMPTY one: deleted (was 15 s — Zeke 11-24: a full minute)

## the verdict for one loose mag/cell: "" (leave it), "home" (loaded + loose ≥ LOST_RETURN_S·k), "delete" (empty + loose ≥ LOST_EMPTY_S·k).
## k scales both limits (tests only; 1.0 live). Guard: harness unit/gfammo_unit L1–L6.
static func lost_verdict(rounds: int, loose_s: float, k := 1.0) -> String:
	if rounds > 0: return "home" if loose_s >= LOST_RETURN_S * k else ""
	return "delete" if loose_s >= LOST_EMPTY_S * k else ""

var pools := {}                    ## peer -> {pool: n}
var infinite := {}                 ## peer -> true (the cheat)

func _init() -> void: pass

## the session starts (or a player joins): everyone's pools back to START — Zeke 11-14 22:15 "reset each session (for now)"
func reset_all() -> void: pools.clear(); infinite.clear()
func reset(peer: int) -> void: pools[peer] = START.duplicate()
func forget(peer: int) -> void: pools.erase(peer); infinite.erase(peer)

func ensure(peer: int) -> Dictionary:
	if not pools.has(peer): reset(peer)
	return pools[peer]

func get_n(peer: int, pool: String) -> int: return int(ensure(peer).get(pool, 0))
func is_infinite(peer: int) -> bool: return infinite.has(peer)

## take up to `want` from a pool → how many came out (infinite: all of it, the pool unchanged)
func take(peer: int, pool: String, want: int) -> int:
	if want <= 0 or not pool in POOLS: return 0
	if is_infinite(peer): return want
	var p := ensure(peer)
	var n := mini(want, int(p.get(pool, 0)))
	p[pool] = int(p.get(pool, 0)) - n
	return n

## put up to `n` back into a pool, capped at CAP → how many went in (the rest is LEFT OVER: the caller keeps it in the mag)
## (infinite: the pool doesn't change, but the rounds count as taken so nothing piles up)
func give(peer: int, pool: String, n: int) -> int:
	if n <= 0 or not pool in POOLS: return 0
	if is_infinite(peer): return n
	var p := ensure(peer)
	var room: int = maxi(0, int(CAP[pool]) - int(p.get(pool, 0)))
	var k := mini(n, room)
	p[pool] = int(p.get(pool, 0)) + k
	return k

## an ammo box: + BOX[pool], capped → how many went in
func box(peer: int, pool: String) -> int: return give(peer, pool, int(BOX.get(pool, 0)))

## the cheat: offline always (it's your game), online hosts only — the same rule as damage.gd's invulnerability (cheat_ok)
static func cheat_ok(online: bool, is_admin: bool) -> bool: return not online or is_admin
func set_infinite(peer: int, on: bool, online: bool, is_admin: bool) -> bool:
	if not cheat_ok(online, is_admin): return false
	if on: infinite[peer] = true
	else: infinite.erase(peer)
	return true

## ---------- what a gun draws (from DATA) ----------
## the pool a modern gun's rounds come from: its cartridge's "pool" (data/firearms/firearms.json), else the table above
static func pool_for_gun(data: Dictionary, gun_id: String) -> String:
	var g: Dictionary = (data.get("guns", {}) as Dictionary).get(gun_id, {})
	if g.is_empty(): return ""
	var cid := str(g.get("cartridge", ""))
	var c: Dictionary = (data.get("cartridges", {}) as Dictionary).get(cid, {})
	if c.has("pool"): return str(c.pool)
	return str(CARTRIDGE_POOL.get(cid, ""))

## what the hip hands you for a gun: {"kind": "mag"|"shell", "type": magazine record / shell tag, "cap": rounds it holds, "pool"}
## (a pump gun's draw is ONE shell — BONELAB's shell is a 1-round "mag"). {} = this gun takes nothing from the hip.
## (guns8c-1121, Zeke 11-21 "per shell, like BONELAB") EVERY gun with no detachable magazine that loads loose rounds (its "shell"
## tag: the pump's tube, the Henry's tube, the revolver's cylinder, the double's barrels, the grenade launcher's one chamber) draws
## ONE of ITS OWN round — the Henry a .38, never a 12 ga (was: only pump/tube guns, and only if the cartridge had a pool — the
## revolver, Henry, double barrel and grenade launcher drew nothing).
static func draw_spec(data: Dictionary, gun_id: String) -> Dictionary:
	var g: Dictionary = (data.get("guns", {}) as Dictionary).get(gun_id, {})
	if g.is_empty(): return {}
	if str(g.get("mode", "")) == "energy":                   # (kick8c-1121) an energy gun: ONE AURELION cell of ITS size, from that size's pool
		var cs := str(g.get("cell_size", "")); cs = BATTERY.get(cs, cs)
		if not CELL_POOL.has(cs): return {}
		return {"kind": "cell", "type": cs, "cap": int(CELL_CHARGES[cs]), "pool": str(CELL_POOL[cs]), "cost": maxi(int(g.get("cell_cost", 1)), 1)}
	var pool := pool_for_gun(data, gun_id)
	if pool == "": return {}
	if str(g.get("mode", "")) == "revolver" and str(g.get("shell", "")) == "round_38":   # (guns8e2, Zeke 11-21 Q7) the revolver: a SPEED LOADER of 6
		return {"kind": "shell", "type": "speedloader_38", "cap": 6, "pool": pool}
	if str(g.get("magazine", "")) == "" and str(g.get("shell", "")) != "":
		return {"kind": "shell", "type": str(g.shell), "cap": 1, "pool": pool}
	if str(g.get("mode", "")) == "pump" or int(g.get("tube", 0)) > 0:
		return {"kind": "shell", "type": str(g.get("shell", "shell_12ga")), "cap": 1, "pool": pool}
	var mid := str(g.get("magazine", ""))
	var m: Dictionary = (data.get("magazines", {}) as Dictionary).get(mid, {})
	if m.is_empty(): return {}
	return {"kind": "mag", "type": mid, "cap": int(m.get("rounds", 0)), "pool": pool}

## (int8d-1121, DK-8D-0 EMPTY-POUCH CUE) the words a refused hip draw shows at the drawing hand: "pouch empty" ⇒ OUT OF <what that gun
## draws> (cells by size, mags/shells with their pool's wrist label so it matches the wrist line); any other "no" ⇒ its reason, short;
## "" = nothing to show (an unknown why). ASCII only (Label3D's fallback font).
static func empty_cue_text(why: String, spec: Dictionary) -> String:
	if why == "pouch empty":
		var k := str(spec.get("kind", ""))
		var lb := str(LABEL.get(str(spec.get("pool", "")), ""))
		if k == "cell": return "OUT OF %s CELLS" % str(spec.get("type", "")).to_upper() if str(spec.get("type", "")) != "" else "OUT OF CELLS"
		if k == "shell": return "OUT OF SHELLS" + (" (%s)" % lb if lb != "" else "")
		return "OUT OF MAGS" + (" (%s)" % lb if lb != "" else "")
	if why == "drawing too fast" or why == "rate": return "TOO FAST"
	if why == "": return ""
	return why.to_upper().left(28)

## (gfammo-1123, Zeke VR 11-23 22:10–22:17: pocket mags came out 6, 5, 4, 2 of 8 with NO sign why) THE SHORT-DRAW CUE: a drawn mag with
## fewer than its capacity (the pool ran low) says so at the drawing hand — "SHORT MAG 5/8 - POUCH LOW" (or "- POUCH EMPTY" when that
## draw took the last rounds). "" = a full draw (nothing to show). ASCII only (Label3D's fallback font). Guard: unit/gfammo_unit P1–P3.
static func short_cue_text(n: int, cap: int, left: int, inf := false) -> String:
	if inf or cap <= 0 or n >= cap: return ""
	return "SHORT MAG %d/%d - POUCH %s" % [maxi(n, 0), cap, "EMPTY" if left <= 0 else "LOW"]

## the rounds that MOVE into a fresh mag: min(capacity, pool) — a short mag when the pool runs low (BONELAB would show a full one)
static func fill_count(capacity: int, pool_n: int, inf := false) -> int:
	if capacity <= 0: return 0
	return capacity if inf else clampi(pool_n, 0, capacity)

## the energy pool + cell size a futuristic gun draws: the LOADED cell's size if its pool has charge, else the first accepted
## size (cells.json accepts + any adapters' adds) whose pool has charge → [size, pool] ([] = nothing to draw)
static func cell_choice(accepts: Array, loaded_kind: String, have: Callable) -> Array:
	if loaded_kind in accepts and CELL_POOL.has(loaded_kind) and int(have.call(CELL_POOL[loaded_kind])) != 0:
		return [loaded_kind, CELL_POOL[loaded_kind]]
	for k in accepts:
		if CELL_POOL.has(k) and int(have.call(CELL_POOL[k])) != 0: return [k, CELL_POOL[k]]
	return []

## (kick8c-1121, Zeke 11-21 "energy guns draw cells from the hip — yes from hip") a drawn cell put to an ENERGY gun's port: the gun's
## built-in cell (counted in SHOTS) takes what it is missing, each shot costing `cost` charges of the cell → [shots in, charges spent]
## (never more than the cell holds, never past the gun's capacity; a cell too flat for one shot gives nothing)
static func cell_topup(gun_shots: int, gun_cap: int, cell_charges: int, cost: int) -> Array:
	var need := maxi(gun_cap - gun_shots, 0)
	var k := mini(need, int(maxi(cell_charges, 0) / maxi(cost, 1)))
	return [k, k * maxi(cost, 1)]

## ---------- the SERVER's checks on a draw (pure: every input is the server's own view) ----------
## → "" = allowed, else why not (goes to the refusal log)
static func draw_refusal(holds_gun: bool, spec: Dictionary, hand_to_hip_m: float, recent_draws: int, pool_n: int, inf: bool, hand_busy: bool) -> String:
	if not holds_gun: return "not holding a gun"
	if spec.is_empty(): return "this gun takes nothing from the hip"
	if hand_busy: return "that hand is holding something"
	if not is_finite(hand_to_hip_m) or hand_to_hip_m > HIP_TOL: return "hand not at the hip"
	var cap := SHELLS_PER_S if str(spec.get("kind", "")) == "shell" else DRAWS_PER_S
	if recent_draws >= cap: return "drawing too fast"
	if not inf and pool_n <= 0: return "pouch empty"
	return ""

## the hip spot (either side) from a head transform — the SONIC holster's slot (sonic_station.gd HOLSTER), one place for both
const HIP := Vector3(0.2, -0.72, 0.02)
static func hip_spot(head: Transform3D, side: float) -> Vector3:
	var f := -head.basis.z; f.y = 0.0
	var yaw := Basis.looking_at(f.normalized() if f.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	return head.origin + yaw * Vector3(HIP.x * side, HIP.y, HIP.z)
## (gfenergy-1124, DK-GF-11 "no energy cells from the hip", Zeke VR 11-23 22:23) THE HIP ZONE is a BAND, not a point. Zeke's own client
## log (tower godot.log, 22:18–22:28): every hip try in the energy-gun minutes closed 0.23–0.31 m from the old point (the 0.22 m sphere
## refused ~35 tries CLIENT-side ⇒ the server's journal shows no draw at all), and even his good mag draws landed at 0.14–0.22 m — the
## edge. The point sat 0.72 m under the HEAD on the HEAD's yaw: looking down at the hip or at the gun moves it. BONELAB's pouch is a
## slot VOLUME on the belt (InventoryAmmoReceiver, a hover candidate), so ours is now a segment per side from the BELT (HIP) down to the
## front trouser POCKET (HIP_LOW, where Zeke reaches: "out of my pocket"), on the head yaw ± HIP_YAW_DEG (the body lags the head),
## within HIP_R. ONE zone for the client draw, the client pouch and the server's check (HIP_TOL slack on top).
const HIP_LOW := Vector3(0.19, -0.90, -0.06)   ## the pocket end of the band (head-yaw frame: x out, y down from the eyes, −z forward)
const HIP_R := 0.24                            ## CLIENT: a hand this close to either band = "at the hip" (rig_xr AMMO_HIP_R)
const HIP_YAW_DEG := 20.0                      ## the band also counts at head yaw ± this (looking at the gun while reaching)
static func hip_dist(head: Transform3D, p: Vector3) -> float:
	var f := -head.basis.z; f.y = 0.0
	var yaw := Basis.looking_at(f.normalized() if f.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	var best := INF
	for dy in [0.0, deg_to_rad(HIP_YAW_DEG), -deg_to_rad(HIP_YAW_DEG)]:
		var b: Basis = yaw.rotated(Vector3.UP, dy) if dy != 0.0 else yaw
		for side in [-1.0, 1.0]:
			var a: Vector3 = head.origin + b * Vector3(HIP.x * side, HIP.y, HIP.z)
			var c: Vector3 = head.origin + b * Vector3(HIP_LOW.x * side, HIP_LOW.y, HIP_LOW.z)
			best = minf(best, p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, c)))
	return best

## the wrist line: "S 32 · M 60 · L 15 | E-S 30 …" (∞ when the cheat is on)
func wrist_text(peer: int) -> String:
	if is_infinite(peer): return "AMMO ∞"
	var p := ensure(peer)
	var a: Array = []; var b: Array = []
	for k in ["s", "m", "l"]: a.append("%s %d" % [LABEL[k], int(p.get(k, 0))])
	for k in ["es", "em", "el"]: b.append("%s %d" % [LABEL[k], int(p.get(k, 0))])
	return " · ".join(a) + "\n" + " · ".join(b)

## a held gun's count: magazine + chamber and the pool — "8+1 · 32" (the mod survey's lesson: count the chamber)
static func gun_text(mag_rounds: int, chambered: bool, pool_n: int, inf: bool) -> String:
	return "%d%s · %s" % [mag_rounds, "+1" if chambered else "", "∞" if inf else str(pool_n)]
