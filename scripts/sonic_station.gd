extends Node3D
## SONIC-1 STATION (sonic_gun_1108, Zeke 11-08) — in THE ARMORY since armorymove-1109 (VR-231, Zeke 11-08: the station, the
## cell bench and a holster test spot belong on the WEAPONS side, not the playground). armory.gd adds me as "SonicStation"
## (SonicCells.STATION_PATH — every caller resolves me through SonicCells.station(); every peer has me at the same path ⇒ I
## carry the gun's RPCs). The SONIC-1 (sonic_gun.gd), the CELL BENCH beside it (sonic_cell.gd + a dock per
## size) and the AMMO CRATE (fix9cworld-1126: the holster test ring + the pedestal are gone — the gun hangs on the FUTURISTIC rack, armory.gd _rack_sonic). NO firing lane here
## (zekeanswers-1109, Zeke 11-09: "I can always use the same firing range we have for the bow and arrow — it's meant for ALL
## the ranged weapons"): take SONIC-1 to the SHOOTING RANGE (shooting_range.gd) — its GLASS BOTTLE STAND (breakables) is down
## that range; bottles_broken / layout() read it from there.
##
## ═══ THE SHOCKWAVE BALL (ShockBall below) ═══
##   launch speed  v0 = V_MIN + (V_MAX − V_MIN)·(p − P_MIN)/(1 − P_MIN)   400 m/s (p = 0.2) … 680 m/s (p = 1)  — Mach 1.2 … 2.0
##   quadratic air drag  dv/dt = −K·v²  (K = 0.05 /m)  ⇒  v(x) = v0·e^(−K·x): it loses the same FRACTION per metre;
##                       exact per tick: v ← v / (1 + K·v·dt)
##   it is GONE when it is spent (v < V_DIE = 40 m/s — 56.7 m from a full shot, 46 m from the weakest), when it has flown
##   MAX_RANGE (60 m) or MAX_AGE (1.5 s), or when it is OUT OF EVERYONE'S SIGHT: farther than SIGHT_M (50 m) from every
##   player's head (a distance test, not a view-frustum one — a ball behind you but 10 m away still counts as seen).
##   It COLLIDES with world solids, props (and held props) and PLAYERS (a capsule from each head down 1.3 m, r 0.3 m) —
##   a swept sphere (r 0.12 m) per physics tick, so 7.5 m/tick at 680 m/s can't tunnel.
##   MOMENTUM: the ball carries what the gun recoils with — J = recoil.impulse_ns (11.6 N·s, the Deagle's) × p at launch,
##   and the drag bleeds it like the speed: J(hit) = J0 · v/v0.
##   · ON HIT (anything — wall, prop, player) it DETONATES: a FORCE EXPLOSION, R_BLAST 5 m — see blast() below (bodies
##     thrown, breakables broken, players blown back; PLAYER_HIT = KNOCKBACK | NONE). No health, no damage yet.
## ═══ AUTHORITY (like the laser/arrows, but the SERVER flies the real ball) ═══
##   holder → server  _fire_up(gun, key, from, dir, p)   server checks: the sender holds (owns) that gun, it has a charge,
##                    the muzzle is at the gun, p in range, ≥ MIN_CHARGE_S since its last shot, the shots rate limit
##   server: spends the charge, flies the JUDGED ball (props at rest are its own; a prop someone else simulates gets the
##           impulse by RPC to its owner; breaks go through Breaks; players get _shove_down)
##   server → others  _fire_down (a cosmetic ball + the boom) · → everyone _charges_down (gun + cell counts) · _end_down
##   (where the ball ended — cosmetic copies stop there). The shooter's own copy flies a cosmetic ball at once (no wait).
##   Offline (no network) I am the server.
## ═══ RELOAD (RELOAD_MODE, one constant — Zeke hasn't decided): CELL_SWAP (default) = bring a FULLER cell to the gun's bay
##   (≤ SWAP_R): the charges trade places; cells resting on the rack recharge 1 per RACK_RECHARGE_S. RECHARGE = the gun
##   refills itself 1 per GUN_RECHARGE_S while not charging (no cells needed).
enum PlayerHit { KNOCKBACK, NONE }
enum Reload { CELL_SWAP, RECHARGE }
const PLAYER_HIT := PlayerHit.KNOCKBACK
const RELOAD_MODE := Reload.CELL_SWAP
const V_MIN := 400.0
const V_MAX := 680.0
const P_MIN := 0.2                       ## = MIN_CHARGE_S / CHARGE_FULL_S
const K_DRAG := 0.05
const V_DIE := 40.0
const MAX_RANGE := 60.0
const MAX_AGE := 1.5
const SIGHT_M := 50.0
const BALL_R := 0.12
const PLAYER_R := 0.3
const PLAYER_H := 1.3
const SWAP_R := 0.22                     ## (props-1108) Zeke's cell is Ø 0.17 m: its centre can't get nearer the magwell than ~0.17
const SWAP_COOLDOWN := 1.0
const RACK_RECHARGE_S := 2.0             ## (kept for RELOAD_MODE docs; the DOCKS' rate is data: cells.json docks.charge_s)
const GUN_RECHARGE_S := 3.0
const RACK_R := 0.35
const GUN_ID := "sonic_1"
const CELL_IDS := ["sonic_cell_0", "sonic_cell_1", "sonic_cell_2", "sonic_cell_3", "sonic_cell_4"]
## (props-1108, Zeke 11-08) the CHARGING BENCH: one dock per cell — each dock is its own charger and seats ONLY its size
## (socket.gd tag "cell_<size>"); SONIC-1 takes the SMALL ones, the others show the family (medium/large/XL for later guns)
const BENCH := [["small", "sonic_cell_0"], ["small", "sonic_cell_1"], ["medium", "sonic_cell_2"], ["large", "sonic_cell_3"], ["xl", "sonic_cell_4"]]
const BENCH_AT := Vector3(0.40, 0.75, 0)            ## the bench top's near end (my frame); docks run along +X
const DOCK_GAP := 0.06
const RACK_AT := Vector3(0.75, 0.75, 0)              ## (≈ the bench's first docks — tests' old name)
const CRATE_AT := Vector3(-1.4, 0, 1.35)            ## (d7c-ammo-1115) the AMMO CRATE (its touch pad) — where the holster test ring's back was
const CARRIED_RANGE := 50.0                         ## m: a station prop carried away gets prop.gd's own draw range back
const AWAY_M := 1.5                                  ## m from its build spot = "carried away"
const VIS_RANGE := 13.0                              ## m: my meshes draw within this (renderbudget temple_centre_n/temple_spawn
                                                     ## look at the armory's front-right from 17 / 25 m — I add nothing there)
const MASK := Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.RIGID_HELD
const SFX := preload("res://scripts/sonic_sfx.gd")
const AmmoPools := preload("res://scripts/ammo_pools.gd")   ## (magrule-1124) the lost-ammo rule

var gun: RigidBody3D
var cells: Array = []
var docks: Array = []                    ## (props-1108) [{size, socket, cell (its own cell's id), charge_s, t}]
var sim_t := 0.0
var hits: Array = []                     ## (tests) the judged balls' hits/ends: {key, kind, what, at, v, dist, J}
var last_track: Array = []               ## (tests) the newest JUDGED ball: [[t, dist, speed], …] every tick
var last_shove := Vector3.ZERO           ## (tests) the last shove MY player got
var shoves := 0
var seen := 0                            ## (tests) other players' shots I was shown (cosmetic balls)
var served := 0                          ## (tests, server/offline) shots accepted
var refused := {}                        ## (tests) why shots were refused
var _last_fire_t := {}                   ## gun id -> server sim time of its last shot
var _swap_cd := {}
var _misfit_t := {}
var swaps := 0                           ## (a7b-1116) cells seated by a swap (server/offline count; rides the charges broadcast as "_swaps")
var _swaps_seen := -1                    ## (a7b-1116, clients) the last "_swaps" heard: a rise = a cell seated ⇒ the gun's seat click
var misfits := 0                         ## (tests) wrong-size cells held to the magwell (they don't seat)
var accept_override: Array = []          ## (tests) the gun's accepted sizes for this run ([] = the data's)
var _rack_t := 0.0
var _range_t := 0.0
var _gun_t := 0.0
var _bcast_t := 0.0
var _dock_dirty := false

func _ready() -> void:
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.16, 0.17, 0.2); dark.metallic = 0.6; dark.roughness = 0.4
	var bench_w := 0.0
	for e in BENCH: bench_w += float(SonicCells.dock(e[0]).get("w", 0.3)) + DOCK_GAP
	var bench_d := 0.0
	for e in BENCH: bench_d = maxf(bench_d, float(SonicCells.dock(e[0]).get("d", 0.3)))
	_block(Vector3(bench_w + 0.04, BENCH_AT.y, bench_d + 0.06), Vector3(BENCH_AT.x + bench_w * 0.5, BENCH_AT.y * 0.5, 0), dark)
	var sign := Label3D.new(); sign.text = "SONIC-1\nhold trigger 1.5 s · release to fire\nreload: reach to your hip · cells charge in their docks →"; TextBoard.board(sign)
	sign.font_size = 40; sign.pixel_size = 0.0025; sign.outline_size = 10; sign.modulate = Color(0.6, 0.9, 1.0)
	sign.position = Vector3(0.3, 1.75, 0.05); sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign)
	# (fix9cworld-1126) no pedestal: the gun hangs on the armory's FUTURISTIC rack (armory.gd _rack_sonic places it)
	gun = RigidBody3D.new(); gun.set_script(load("res://scripts/sonic_gun.gd")); gun.configure(GUN_ID)
	add_child(gun); Props.register(gun)
	var x := BENCH_AT.x
	for e in BENCH:                                  # a dock (model + its solid base + a socket at the seat) with its cell in it
		var ds := SonicCells.dock(e[0]); var w := float(ds.get("w", 0.3)); var bh := float(ds.get("base_h", 0.1))
		var at := Vector3(x + DOCK_GAP * 0.5 + w * 0.5, BENCH_AT.y, 0)
		if ResourceLoader.exists(str(ds.get("model", ""))):
			var dm: Node3D = (load(str(ds.model)) as PackedScene).instantiate(); dm.position = at; add_child(dm); Solid.decor(dm)
		_block_invisible(Vector3(w * 0.8, bh, float(ds.get("d", 0.3)) * 0.8), at + Vector3(0, bh * 0.5, 0))
		var so := Node3D.new(); so.set_script(load("res://scripts/socket.gd")); so.name = "Dock_%s" % e[1]
		so.tag = "cell_" + str(e[0]); so.snap_r = 0.12; so.pull_n = 8.0; so.position = at + Vector3(0, bh, 0)
		var ring := MeshInstance3D.new(); var rt := TorusMesh.new(); var cr := float(SonicCells.spec(SonicCells.kinds().filter(func(k): return SonicCells.size_of(str(k)) == str(e[0]))[0]).get("radius", 0.05))
		rt.inner_radius = cr * 1.25; rt.outer_radius = cr * 1.25 + 0.008; rt.rings = 24; rt.ring_segments = 6; ring.mesh = rt
		var rm := StandardMaterial3D.new(); rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; rm.emission_enabled = true
		rm.albedo_color = Color(0.35, 0.9, 1.0); rm.emission = Color(0.35, 0.9, 1.0); ring.material_override = rm
		ring.position = at + Vector3(0, bh + 0.004, 0); ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(ring); Solid.decor(ring)
		add_child(so); docks.append({"size": e[0], "socket": so, "cell": e[1], "full_s": float(ds.get("full_s", 2.5)), "t": 0.0, "at": at, "ring": rm})
		var c := RigidBody3D.new(); c.set_script(load("res://scripts/sonic_cell.gd")); c.configure(e[1], e[0])
		c.position = so.position + Vector3(0, c.size.y * 0.5 + 0.002, 0)
		add_child(c); Props.register(c); cells.append(c)
		x += w + DOCK_GAP
	_build_ammo_crate()
	_draw_range(self)
	_draw_range.call_deferred(self)          # the props' models land deferred (prop.gd _apply_vis) — catch those too
	if is_inside_tree(): get_tree().create_timer(1.0).timeout.connect(_draw_range.bind(self))   # + glb/look swaps a beat later

## (armorymove-1109) my meshes + labels draw only up close, no sun shadow from the small parts (the armory's weapons' rule)
## The PROPS (gun, cells) share VIS_RANGE while they sit at the station; once one is carried AWAY (> AWAY_M from
## where it was built — on EVERY peer, so a gun someone else carries counts too) it gets prop.gd's own 50 m back, so a held
## SONIC-1 stays visible from across the room (_prop_ranges, every 0.5 s while rendering). A 24 m range for resting props
## cost temple_centre_n +29 draws (384 > its 360 ceiling) — the vantage is 17 m from the pedestal.
func _draw_range(n: Node) -> void:
	if not is_instance_valid(n): return
	for ch in n.get_children():
		if ch is ShockBall: continue
		if ch is RigidBody3D:
			if not ch.has_meta("sonic_home"): ch.set_meta("sonic_home", ch.global_position)
			ch.set_meta("sonic_far", false)
		_set_range(ch, VIS_RANGE, 1.0)

static func _set_range(n: Node, r: float, margin: float) -> void:
	var gs: Array = n.find_children("*", "GeometryInstance3D", true, false)
	if n is GeometryInstance3D: gs.append(n)
	for m in gs:
		var g := m as GeometryInstance3D
		g.visibility_range_end = r; g.visibility_range_end_margin = margin

func _prop_ranges() -> void:
	for p in [gun] + cells:
		if not is_instance_valid(p) or not p.has_meta("sonic_home"): continue
		var far: bool = (p as Node3D).global_position.distance_to(p.get_meta("sonic_home")) > AWAY_M
		if far == bool(p.get_meta("sonic_far", false)): continue
		p.set_meta("sonic_far", far)
		if far: _set_range(p, CARRIED_RANGE, 5.0)
		else: _set_range(p, VIS_RANGE, 1.0)

## (d7c-ammo-1115) the first AMMO CRATE (ammo_crate.gd) — touch a pad, +1 box. (fix9cworld-1126, Zeke VR 11-26 14:13 "remove the
## HOLSTER TEST circle … keep the AMMO touch pad") the holster test ring + its post + sign are gone; the hip draw works anywhere.
func _build_ammo_crate() -> void:
	var cr := Node3D.new(); cr.set_script(load("res://scripts/ammo_crate.gd")); cr.name = "AmmoCrate"
	cr.position = CRATE_AT; add_child(cr)

func _block_invisible(size: Vector3, at: Vector3) -> void:
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size
	cs.shape = bs; sb.add_child(cs); sb.position = at; sb.collision_layer = Layers.WORLD; add_child(sb)

func _block(size: Vector3, at: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m; add_child(mi); Solid.box(mi)

func _authority() -> bool: return not Net.online() or Net.is_server

static func launch_speed(p: float) -> float:
	return V_MIN + (V_MAX - V_MIN) * clampf((p - P_MIN) / (1.0 - P_MIN), 0.0, 1.0)

## the holder's gun fired (sonic_gun._fire, already counted on its copy)
func fire(g, key: String, from: Vector3, dir: Vector3, p: float) -> void:
	_muzzle_at(from)                                             # (guns8e) the release THUMP here — the blast clip plays only at the impact
	if not Net.online():
		_spawn(key, from, dir, p, true, Props.my_id(), [g.get_rid()]); served += 1; _last_fire_t[g.prop_id] = sim_t
		return
	if Net.is_server: return                                     # (a headless server holds no guns)
	_spawn(key, from, dir, p, false, Props.my_id(), [g.get_rid()])   # my own copy flies at once (cosmetic)
	_fire_up.rpc_id(1, g.prop_id, key, from, dir, p)

func _refuse(why: String) -> void: refused[why] = int(refused.get(why, 0)) + 1

@rpc("any_peer", "reliable")
func _fire_up(gid: String, key: String, from: Vector3, dir: Vector3, p: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "shots"): _refuse("rate"); return
	var g = Props._props.get(gid)
	if g == null or not g.has_method("set_cell"): _refuse("no gun"); return
	if g.owner_peer != id: _refuse("not holding it"); return
	if not from.is_finite() or not dir.is_finite() or dir.length() < 0.5 or key.length() > 32: _refuse("bad"); return
	if from.distance_to(g.muzzle_world()) > 1.5: _refuse("muzzle not at the gun"); return
	if absf(p - 1.0) > 0.01: _refuse("power"); return               # (revised spec) only a FULL charge ever fires
	if int(g.cell) < int(g.shot_cost()): _refuse("empty"); return
	if sim_t - float(_last_fire_t.get(gid, -1e9)) < g.MIN_CHARGE_S - 0.05: _refuse("too fast"); return
	_last_fire_t[gid] = sim_t
	g.set_cell(int(g.cell) - int(g.shot_cost())); served += 1
	_spawn(key, from, dir.normalized(), p, true, id, [g.get_rid()])
	for other in Net.names.keys(): if other != id: _fire_down.rpc_id(other, key, from, dir.normalized(), p, id)
	_broadcast_charges()

@rpc("authority", "reliable")
func _fire_down(key: String, from: Vector3, dir: Vector3, p: float, shooter: int) -> void:
	seen += 1
	_muzzle_at(from)
	_spawn(key, from, dir, p, false, shooter, [])

func _spawn(key: String, from: Vector3, dir: Vector3, p: float, judge: bool, shooter: int, ex: Array) -> void:
	var b := ShockBall.new(); b.name = "Shock_" + key.replace(":", "_")
	b.station = self; b.key = key; b.judge = judge; b.shooter = shooter; b.power = p
	b.v0 = launch_speed(p); b.speed = b.v0; b.dir = dir.normalized(); b.J0 = _impulse0(p)
	for r in ex: b.exclude.append(r)
	var sra = Net._remotes.get(shooter) if Net.online() else null       # never the shooter's own body (server view)
	if sra and is_instance_valid(sra) and sra.get("_body") is CollisionObject3D: b.exclude.append((sra._body as CollisionObject3D).get_rid())
	add_child(b); b.global_position = from
	if judge: last_track = []; b.track = last_track

func _impulse0(p: float) -> float:
	var rp = gun.get("recoil") if gun else null
	return (float(rp.impulse_ns) if rp else 11.6) * p

## ---------- what a judged ball did (server / offline): it DETONATES — a FORCE EXPLOSION (Zeke's revised spec 11-08) ----------
## Whatever it touches (a wall, a prop, a player) the shockwave lets go there as a blast — pure force, no fire, no damage:
##   radius R_BLAST = 5 m ("pretty decent size, not huge"), falloff f(r) = (1 − r/R)² (a pressure wave thins with the area
##   it covers; zero at the edge, smooth), measured to each thing's centre:
##   · a rigid body gets the impulse J_BLAST·f(r) pushing straight away from the blast (+ a little lift), Δv capped at
##     DV_CAP (a 90 g can doesn't leave at 400 m/s) — 40 N·s at the centre: a 9 kg crate 1 m away leaves at ≈ 2.8 m/s
##   · a breakable (glass/ceramic) inside the radius whose Δv would pass its break limit BREAKS (Breaks)
##   · a PLAYER (PLAYER_HIT = KNOCKBACK) gets a shove of KNOCK_MAX·f(r) m/s away from the blast with a strong upward share
##     (UP_SHARE) — next to it (≲ 1.5 m) that's ≥ 4 m/s, off their feet; at 4 m it's a nudge. No health, no damage yet:
##     the HOOK for the coming damage + fall-damage system is the `knocked` signal (peer, shove) on the server and
##     `knock_impact(speed)` on the knocked player's own machine when their body hits something hard during the flight.
const R_BLAST := 5.0
const SPLASH_DMG := 5.0               ## (guns8e) HP at the centre of a full blast (× blast_f: 2.5 m ⇒ 1.25); a 10 HP player takes two point-blank blasts
const J_BLAST := 40.0
const DV_CAP := 18.0
const KNOCK_MAX := 9.0
const UP_SHARE := 0.45
signal knocked(peer: int, v: Vector3)            ## (server/offline) a player was blown back — the damage system's hook
signal knock_impact(speed: float)                ## (the knocked player's machine) their body struck something at `speed` m/s
var last_impact := -1.0                          ## (tests) the last knock_impact speed

static func blast_f(r: float) -> float:
	if r >= R_BLAST: return 0.0
	var x := 1.0 - r / R_BLAST
	return x * x

func _away(c: Vector3, at: Vector3) -> Vector3:
	var d := c - at
	if d.length() < 0.05: d = Vector3.UP
	return d.normalized()

func judge_hit(b, col: Object, at: Vector3, kind: String) -> void:
	var rec := {"key": b.key, "kind": kind, "what": "", "at": [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)],
		"v": snappedf(b.speed, 0.1), "dist": snappedf(b.dist, 0.01), "t": snappedf(sim_t, 0.001), "bodies": [], "players": [], "broke": [], "dmg": [], "by": int(b.shooter)}
	if kind == "player": rec.what = "peer:%d" % (int(col.get_meta("peer")) if col != null and col.has_meta("peer") else 0)
	elif col != null: rec.what = str(col.prop_id) if "prop_id" in col else str(col.name)
	blast(at, rec)
	hits.append(rec)
	if hits.size() > 40: hits.pop_front()
	if Net.online() and Net.is_server:
		print("[sonic] ", JSON.stringify(rec), " heads ", player_heads().size())
		_end_down.rpc(b.key, at, "blast")

## the blast at `at` (authority): bodies, breakables, players
func blast(at: Vector3, rec: Dictionary) -> void:
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = R_BLAST
	q.shape = sh; q.transform = Transform3D(Basis(), at); q.collision_mask = Layers.PROPS | Layers.HELD | Layers.RIGID_HELD | Layers.WORLD
	var seen_ids := {}
	for h in get_world_3d().direct_space_state.intersect_shape(q, 256):
		var o = h.get("collider")
		if not (o is RigidBody3D) or seen_ids.has(o.get_instance_id()): continue
		seen_ids[o.get_instance_id()] = true
		var rb: RigidBody3D = o
		var r := rb.global_position.distance_to(at)
		var f := blast_f(r)
		if f <= 0.0: continue
		var dirv := (_away(rb.global_position, at) + Vector3(0, 0.15, 0)).normalized()
		var J: float = minf(J_BLAST * f, DV_CAP * rb.mass)
		var pid := str(rb.prop_id) if "prop_id" in rb else str(rb.name)
		if "prop_id" in rb and Breaks.is_breakable(rb) and not Breaks.broken.has(rb.prop_id) and J / maxf(rb.mass, 0.01) >= Breaks.limit_of(rb):
			var v3: Vector3 = dirv * minf(J / maxf(rb.mass, 0.01), 12.0)
			if not Net.online(): Breaks._do_break(rb.prop_id, rb.global_position, v3, randi())
			else: var sd := randi(); Breaks._do_break(rb.prop_id, rb.global_position, v3, sd); Breaks._break_down.rpc(rb.prop_id, rb.global_position, v3, sd)
			rec.broke.append(pid); continue
		if rb.freeze and not ("prop_id" in rb and rb.get("docked") == true): continue      # a kinematic/frozen thing (not a docked prop) stays
		if "prop_id" in rb and rb.get("docked") == true: continue                          # docked (the gun on its rest, a cell in a socket) holds
		var imp := dirv * J
		var owner_p := int(rb.get("owner_peer")) if "owner_peer" in rb else 1
		if not Net.online() or owner_p == 1 or not Net.names.has(owner_p):
			rb.sleeping = false; PhysSafe.impulse(rb, imp, "sonic_station.gd:blast")
		else: _impulse_down.rpc_id(owner_p, pid, imp, rb.global_position)
		rec.bodies.append({"id": pid, "r": snappedf(r, 0.01), "J": snappedf(J, 0.01), "dv": snappedf(J / maxf(rb.mass, 0.01), 0.01)})
	if PLAYER_HIT != PlayerHit.KNOCKBACK: return
	for ph in player_heads():
		var peer := int(ph[0]); var head: Vector3 = ph[1]
		var c := Geometry3D.get_closest_point_to_segment(at, head - Vector3(0, PLAYER_H, 0), head)   # the nearest point of their body
		var r := c.distance_to(at)
		var f := blast_f(r)
		if f <= 0.0: continue
		var horiz := _away(c, at); horiz.y = maxf(horiz.y, 0.0)
		var v := (horiz.normalized() * (1.0 - UP_SHARE) + Vector3.UP * UP_SHARE).normalized() * KNOCK_MAX * f
		rec.players.append({"peer": peer, "r": snappedf(r, 0.01), "shove": snappedf(v.length(), 0.01), "up": snappedf(v.y, 0.01)})
		knocked.emit(peer, v)
		var sd := SPLASH_DMG * f                                    # (guns8e, Zeke 20:13: 'should do some actual DAMAGE' + shot his own feet)
		if Net.damage and sd >= 0.05:                               #   SPLASH: everyone inside R_BLAST, the shooter too, × the same falloff
			var ok: bool = Net.damage.apply_server(int(rec.get("by", 0)), Net.damage.player_key(peer), sd, "bullet", c, "sonic")
			if rec.has("dmg"): (rec.dmg as Array).append({"peer": peer, "dmg": snappedf(sd, 0.01), "ok": ok})
		if not Net.online() or peer == Props.my_id(): apply_shove(v)
		else: _shove_down.rpc_id(peer, v)

func judge_end(b, why: String) -> void:
	hits.append({"key": b.key, "kind": "gone", "what": why, "v": snappedf(b.speed, 0.1), "dist": snappedf(b.dist, 0.01),
		"age": snappedf(b.age, 0.001), "t": snappedf(sim_t, 0.001)})
	if hits.size() > 40: hits.pop_front()
	if Net.online() and Net.is_server:
		print("[sonic] gone ", why, " ", b.key, " dist ", snappedf(b.dist, 0.01), " heads ", player_heads().size())
		_end_down.rpc(b.key, b.global_position, "gone")

@rpc("authority", "reliable")
func _impulse_down(pid: String, imp: Vector3, at: Vector3) -> void:
	var p = Props._props.get(pid)
	if p and p is RigidBody3D and imp.is_finite() and imp.length() < 50.0:
		p.sleeping = false; PhysSafe.impulse_at(p, imp, at - p.global_position, "sonic_station.gd:_impulse_down")

@rpc("authority", "reliable")
func _end_down(key: String, at: Vector3, kind: String) -> void:
	var b = get_node_or_null("Shock_" + key.replace(":", "_"))
	if b: b.end_at(at, kind != "gone")

@rpc("authority", "reliable")
func _shove_down(v: Vector3) -> void:
	if not v.is_finite() or v.length() > KNOCK_MAX + 0.5: return
	apply_shove(v)

## a shockwave hit ME: shove my locomotion body (never my head directly — the body carries the camera like any push)
func apply_shove(v: Vector3) -> void:
	last_shove = v; shoves += 1; _watch_t = 3.0; _watch_v = -1.0
	var pl = Net.world.player if Net.world else null
	if pl == null: return
	if pl.has_method("sonic_shove"): pl.sonic_shove(v)
	elif pl is CharacterBody3D: pl.velocity += v
	elif pl.get("body") != null and "velocity" in pl.body: pl.body.velocity += v

## ---------- charging seen by everyone ----------
func charging(gid: String, on: bool) -> void:
	if not Net.online() or Net.is_server: return
	_charge_up.rpc_id(1, gid, on)

@rpc("any_peer", "reliable")
func _charge_up(gid: String, on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	var g = Props._props.get(gid)
	if not Net.names.has(id) or not Net._rate_ok(id, "fx") or g == null or g.owner_peer != id: return
	for other in Net.names.keys(): if other != id: _charge_down.rpc_id(other, gid, on)

@rpc("authority", "reliable")
func _charge_down(gid: String, on: bool) -> void:
	var g = Props._props.get(gid)
	if g and g.has_method("show_remote_charge"): g.show_remote_charge(on)

## ---------- charges: the server's counts → everyone ----------
func charges() -> Dictionary:
	var d := {GUN_ID: int(gun.cell) if gun else 0}
	for c in cells: if is_instance_valid(c): d[c.prop_id] = int(c.charges)
	return d

## (props-1108) the kinds that go with charges() (a swap can move a bigger cell into the gun)
func kinds() -> Dictionary:
	var d := {GUN_ID: gun.cell_kind if gun else "small"}
	for c in cells: if is_instance_valid(c): d[c.prop_id] = c.kind
	return d

func _broadcast_charges() -> void:
	if Net.online() and Net.is_server:
		var d := charges(); d["_kinds"] = kinds(); d["_swaps"] = swaps; _charges_down.rpc(d)   # (a7b-1116) + the swap counter

@rpc("authority", "reliable")
func _charges_down(d: Dictionary) -> void:
	var kd = d.get("_kinds", {})
	var sw := int(d.get("_swaps", -1))                                # (a7b-1116) a swap happened since the last broadcast: the cell clicked in
	if sw >= 0:                                                       #   (the first one heard — a late join — only sets the mark)
		if _swaps_seen >= 0 and sw > _swaps_seen and gun != null and gun.has_method("seat_click"): gun.seat_click()
		_swaps_seen = sw
	for k in d:
		var p = Props._props.get(str(k))
		if p == null: continue
		if kd is Dictionary and kd.has(k):                              # the kind first: it sets the capacity
			if p.has_method("set_loaded") and not p.charging: p.set_loaded(str(kd[k]), int(d[k])); continue
			if p.has_method("set_kind"): p.set_kind(str(kd[k]), int(d[k])); continue
		if p.has_method("set_cell") and not p.charging: p.set_cell(int(d[k]))
		elif p.has_method("set_charges"): p.set_charges(int(d[k]))

## a peer joined late: tell it the counts (world.gd/net.gd don't know me — I re-broadcast every 5 s instead; cheap: 4 ints)
var _watch_t := 0.0
var _watch_v := -1.0
## my body's speed (whatever kind of player I am)
func _my_speed() -> float:
	var pl = Net.world.player if Net.world else null
	if pl == null: return 0.0
	if pl is CharacterBody3D: return (pl as CharacterBody3D).velocity.length()
	if pl.get("body") != null and "velocity" in pl.body: return (pl.body.velocity as Vector3).length()
	if pl.get("_vel") is Vector3: return (pl._vel as Vector3).length()
	return 0.0

func _physics_process(delta: float) -> void:
	sim_t += delta
	if _watch_t > 0.0:                                   # knocked back: did my body slam into something? (the damage hook)
		_watch_t -= delta
		var sp := _my_speed()
		if _watch_v >= 0.0 and _watch_v - sp > 3.0:      # lost > 3 m/s in one tick = an impact, not drag/friction
			last_impact = _watch_v; knock_impact.emit(_watch_v); _watch_t = 0.0
		_watch_v = sp
	_holster_tick()
	if not _authority() or gun == null: return
	_lost_tick += delta
	if _lost_tick >= 1.0: _cell_watch(_lost_tick); _lost_tick = 0.0
	var changed := false
	var dock_changed := false                    # (docks charge up to 8 charges/s: those counts go out at most every 0.5 s)
	if gun.docked and not _gun_docked and _reserves.has(gun.owner_peer):   # set back on its rest ⇒ its last holder restocks
		var cur := _reserve_of(gun.owner_peer)
		_set_reserve(gun.owner_peer, cur if cur < 0 else maxi(RESERVE, cur))   # (d7c-ammo-1115) restock to ≥ RESERVE, never take a box's extra away
	_gun_docked = gun.docked
	if RELOAD_MODE == Reload.CELL_SWAP:
		var bay: Vector3 = gun.bay_world()
		for c in cells:
			if not is_instance_valid(c) or c.docked: continue
			if float(_swap_cd.get(c.prop_id, -1e9)) > sim_t: continue
			if c.global_position.distance_to(bay) <= SWAP_R and not gun.accepts(c.kind):   # (Zeke 11-08) wrong SIZE: it doesn't seat
				if float(_misfit_t.get(c.prop_id, -1e9)) + SWAP_COOLDOWN < sim_t:
					_misfit_t[c.prop_id] = sim_t; misfits += 1
					hits.append({"kind": "misfit", "what": c.prop_id, "cell": c.kind, "t": snappedf(sim_t, 0.001)})
				continue
			if c.global_position.distance_to(bay) <= SWAP_R and int(c.charges) > int(gun.cell):
				var had := int(gun.cell); var had_k: String = gun.cell_kind
				gun.set_loaded(c.kind, int(c.charges)); c.set_kind(had_k, had)
				_swap_cd[c.prop_id] = sim_t + SWAP_COOLDOWN; changed = true
				swaps += 1; gun.seat_click()                                   # (a7b-1116) the cell clicks in (here: offline / the host)
				hits.append({"kind": "swap", "what": c.prop_id, "gun": int(gun.cell), "cell": had, "t": snappedf(sim_t, 0.001)})
		for d in docks:                              # each DOCK charges the cell of ITS size sitting in it
			var c = _in_dock(d)
			if c == null or int(c.charges) >= int(c.CELL_MAX): d.t = 0.0; continue
			d.t += delta
			var per := float(d.full_s) / float(maxi(int(c.CELL_MAX), 1))          # empty → full in full_s: one charge every full_s / cap
			while d.t >= per and int(c.charges) < int(c.CELL_MAX): d.t -= per; c.set_charges(int(c.charges) + 1); dock_changed = true
	else:
		_gun_t = 0.0 if gun.charging else _gun_t + delta
		if _gun_t >= GUN_RECHARGE_S and int(gun.cell) < gun.CELL_MAX:
			_gun_t = 0.0; gun.set_cell(int(gun.cell) + 1); changed = true
	_bcast_t += delta
	if dock_changed: _dock_dirty = true
	if changed or (_dock_dirty and _bcast_t > 0.5) or (Net.online() and _bcast_t > 5.0):
		_dock_dirty = false
		_bcast_t = 0.0; _broadcast_charges()

## ═══ (magrule-1124, Zeke 11-24 — THE LOST-AMMO RULE, ammo_pools.gd lost_verdict: the same rule as every magazine) ═══
## a bench cell LOOSE (not held — any hand, remote too —, not docked, not resting on a dock): PART/FULL-charged ≥ LOST_RETURN_S (20 s)
## ⇒ back on the bench in a FREE dock of its (current — swaps trade kinds) size, where it charges; EMPTY ≥ LOST_EMPTY_S (60 s) ⇒ DELETED
## (ammo.gd retire, every peer, until the world reset). Fallen out of the world (y < FELL_Y) counts as the full time. SERVER (offline: me).
const FELL_Y := -20.0
var cell_returns := 0                    ## (tests)
var cell_deletes := 0
var _cell_loose := {}                    ## cell id -> seconds loose
var _lost_tick := 0.0
func _cell_watch(dt: float) -> void:
	var A = Net.get("ammo")
	var k: float = float(A.lost_k) if A != null else 1.0
	for c in cells:
		if not is_instance_valid(c) or c.get_meta("retired", false): continue
		var held: bool = c.is_picked_up() or c.get("desktop_held") == true or (A != null and A._held_server(c))
		var on_dock := false
		for d in docks: if _in_dock(d) == c: on_dock = true
		if held or c.docked or on_dock: _cell_loose.erase(c.prop_id); continue
		var t: float = float(_cell_loose.get(c.prop_id, 0.0)) + dt; _cell_loose[c.prop_id] = t
		var fell: bool = (c as Node3D).global_position.y < FELL_Y
		match AmmoPools.lost_verdict(int(c.charges), INF if fell else t, k):
			"home": if cell_home(c): _cell_loose.erase(c.prop_id)
			"delete":
				if A != null and A.retire(c, "bench cell EMPTY, %s" % ("fell" if fell else "loose %.0f s" % t)): _cell_loose.erase(c.prop_id); cell_deletes += 1

## (magrule-1124) OFFLINE TESTS ONLY (harness magreturn MR5): bench cell `i` out of its dock, `charges` left, dropped 0.8 m in front of
## the bench from 1 m up, already `loose_s` loose. → {ok, cell}
func test_lose_cell(i: int, charges: int, loose_s: float) -> Dictionary:
	if Net.online() or i < 0 or i >= cells.size() or not is_instance_valid(cells[i]): return {"ok": false, "error": "offline only / no cell"}
	var c = cells[i]
	for d in docks: if d.socket.seated == c: d.socket._undock(c, true)
	c.docked = false; c.freeze = false; c.set_charges(charges)
	c.global_position = global_transform * (BENCH_AT + Vector3(0.3, 1.0, 0.8))
	c.linear_velocity = Vector3.ZERO; c.angular_velocity = Vector3.ZERO
	_cell_loose[c.prop_id] = loose_s
	return {"ok": true, "cell": c.prop_id, "charges": int(c.charges)}
func test_cell_state(i: int) -> Dictionary:
	var c = cells[i]
	var on_dock := false
	for d in docks: if _in_dock(d) == c or d.socket.seated == c: on_dock = true
	return {"ok": true, "cell": c.prop_id, "charges": int(c.charges), "on_dock": on_dock, "docked": bool(c.docked), "retired": bool(c.get_meta("retired", false)),
		"visible": c.visible, "layer": c.collision_layer, "returns": cell_returns, "deletes": cell_deletes}

## put cell `c` into a free dock of its size (seated by that dock's socket, like the boot / the world reset). → false = no free dock
func cell_home(c) -> bool:
	for d in docks:
		var so = d.socket
		if SonicCells.size_of(c.kind) != str(d.size) or (is_instance_valid(so.seated) and so.seated != c) or _in_dock(d) != null: continue
		c.linear_velocity = Vector3.ZERO; c.angular_velocity = Vector3.ZERO
		c.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; c.freeze = true
		c.global_transform = Transform3D((so as Node3D).global_basis.orthonormalized(), (so as Node3D).global_position)
		var pb: Array = so.plug_of(c)
		if pb[1] != null: c.global_transform = so.seat_pose(c, pb[1])
		(so._rearm as Dictionary).erase(str(c.prop_id))
		so._dock(c, true); so._attach(c)
		Props.snap(c); cell_returns += 1
		print("[sonic] lost cell %s back in a %s dock (%d charges)" % [c.prop_id, d.size, int(c.charges)])
		return true
	return false

## the cell sitting in a dock (seated by its socket, or resting on its seat, still, not held) — only a cell of the dock's size
func _in_dock(d: Dictionary):
	var so: Node3D = d.socket
	var c = so.seated if is_instance_valid(so.seated) else null
	if c == null:
		for cc in cells:
			if not is_instance_valid(cc) or cc.is_picked_up() or cc.linear_velocity.length() > 0.1: continue
			if (cc.global_transform * Vector3(0, -cc.size.y * 0.5, 0)).distance_to(so.global_position) < 0.05: c = cc; break
	if c == null or not ("kind" in c) or SonicCells.size_of(c.kind) != str(d.size): return null
	return c

## (Zeke 11-08) the DOCK shows it too: its ring PULSES while it charges the cell in it, glows STEADY when that cell is full,
## dim when it's empty of a cell
func dock_light(d: Dictionary) -> String:
	var c = _in_dock(d)
	if c == null: return "none"
	if int(c.charges) >= int(c.CELL_MAX): return "full"
	return "charging" if c.is_charging() else "idle"

func _paint_docks() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for d in docks:
		var m: StandardMaterial3D = d.ring
		match dock_light(d):
			"charging": m.emission_energy_multiplier = 0.6 + 2.2 * (0.5 + 0.5 * sin(t * 7.0)); m.albedo_color = Color(0.35, 0.9, 1.0)
			"full": m.emission_energy_multiplier = 2.4; m.albedo_color = Color(0.35, 0.9, 1.0)
			"idle": m.emission_energy_multiplier = 0.5; m.albedo_color = Color(0.9, 0.6, 0.2)
			_: m.emission_energy_multiplier = 0.15; m.albedo_color = Color(0.2, 0.25, 0.3)

func docks_state() -> Array:
	var out := []
	for d in docks:
		var c = _in_dock(d); var sp: Vector3 = (d.socket as Node3D).global_position
		out.append({"size": d.size, "seat": _v(sp), "home": d.cell, "in": c.prop_id if c else "", "full_s": d.full_s, "light": dock_light(d), "look": c.look_state() if c else {}, "seated": (d.socket.seated.prop_id if is_instance_valid(d.socket.seated) else "")})
	return out

## a collider that is a PLAYER's body (a remote avatar's solid capsule) → that peer, else 0
func peer_of(col: Object) -> int:
	if col == null or not Net.online(): return 0
	for id in Net._remotes.keys():
		var ra = Net._remotes[id]
		if is_instance_valid(ra) and (ra.get("_body") == col or (col is Node and ra.is_ancestor_of(col))): return int(id)
	return 0

## ---------- the player heads (sight + hits) ----------
## [[peer, head position]] — on the server every remote player; offline/client: me (+ the remotes I draw)
func player_heads() -> Array:
	var out := []
	if Net.online():
		for id in Net._remotes.keys():
			var ra = Net._remotes[id]
			if is_instance_valid(ra) and ra.get("_head") != null: out.append([int(id), (ra._head as Node3D).global_position])
	if not (Net.online() and Net.is_server) and Net.world and Net.world.player:
		var pl = Net.world.player
		var hp: Vector3 = pl.get_pose()["head"].origin if pl.has_method("get_pose") else pl.global_position + Vector3(0, 1.6, 0)
		out.append([Props.my_id(), hp])
	return out

## (guns8e-1121, Zeke VR 20:13: "the HIT sound always plays HERE even when the shot hits something far away") — fire() played the
## BLAST clip (real_boom, the impact's own sound, on the loud bus) at the MUZZLE on every shot, so the shooter always heard the "hit"
## at his own hands, and the real one at the impact point (unit 5 m, 30 m away ≈ −16 dB) under it. Now: the muzzle gets a quiet
## release thump; the blast clip is ONLY ever placed at the impact (end_at). boom_log = every blast clip's position (headless too: tests).
var boom_log: Array = []
const MUZZLE_THUMP_DB := -6.0
func _muzzle_at(at: Vector3) -> void:
	boom_log.append({"at": at, "clip": "thud", "why": "muzzle"}); if boom_log.size() > 16: boom_log.pop_front()
	if DisplayServer.get_name() == "headless": return
	var p := AudioStreamPlayer3D.new(); p.stream = SFX.thud(); p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	p.unit_size = 3.0; p.max_distance = 40.0; p.volume_db = MUZZLE_THUMP_DB; p.top_level = true; add_child(p); p.global_position = at; p.play()
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)
func _boom_at(at: Vector3) -> void:
	boom_log.append({"at": at, "clip": "boom", "why": "impact"}); if boom_log.size() > 16: boom_log.pop_front()
	if DisplayServer.get_name() == "headless": return
	var p := AudioStreamPlayer3D.new(); p.stream = SFX.real_boom(); p.bus = load("res://scripts/sfx_duck.gd").loud_bus()   # (d7b-rest-1115) a boom is LOUD
	p.unit_size = 6.0; p.max_distance = 80.0; p.volume_db = 2.0; p.top_level = true; add_child(p); p.global_position = at; p.play()
	get_tree().create_timer(3.5).timeout.connect(p.queue_free)   # (7B) the real blast is 3.4 s

## (tests, armorymove-1109) where I stand: my path, the station / holster spot in WORLD, down range; the bottles = the
## SHOOTING RANGE's (zekeanswers-1109): its stand, its firing line + down range ("range": {} when there is no range)
func layout() -> Dictionary:
	var w := func(v: Vector3) -> Array: return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
	var dr := -global_transform.basis.z
	var rg := {}
	var r = _range()
	if r:
		var bs: Dictionary = r.bottle_state()
		rg = {"path": str(r.get_path()), "firing_line": w.call(r.global_position), "down_range": w.call(-r.global_transform.basis.z),
			"right": w.call(r.global_transform.basis.x), "bottle_stand": bs.stand, "bottle_ids": bs.ids}
	return {"path": str(get_path()), "at": w.call(global_position), "down_range": w.call(dr),
		"ammo_crate": w.call(to_global(CRATE_AT)), "range": rg, "vis_range": VIS_RANGE, "carried_range": CARRIED_RANGE,
		"gun_range": _range_of(gun), "gun_spot": _gun_spot(w)}

## (tests, fix9cworld-1126) where a body stands to take the gun off its rack hook: 0.55 m out from the hook, head height
func _gun_spot(w: Callable) -> Variant:
	var hk = get_parent().get("sockets").get("sonic_cannon") if get_parent().get("sockets") is Dictionary else null
	return w.call(hk.global_position + hk.global_basis.y * 0.55 + Vector3(0, 0.6, 0)) if hk else null

func _range() -> Node:
	var r = Net.world.get_node_or_null("ShootingRange") if is_instance_valid(Net.world) else null
	return r if r != null and r.has_method("bottle_state") else null

func _bottles_broken() -> int:
	var r = _range()
	return int(r.bottle_state().broken) if r else 0

static func _range_of(n: Node) -> float:
	if not is_instance_valid(n): return -1.0
	var gs: Array = n.find_children("*", "GeometryInstance3D", true, false)
	return (gs[0] as GeometryInstance3D).visibility_range_end if gs.size() > 0 else -1.0

## (tests) everything
func state() -> Dictionary:
	var live := []
	for b in get_children(): if b is ShockBall: live.append({"key": b.key, "judge": b.judge, "v": snappedf(b.speed, 0.1), "dist": snappedf(b.dist, 0.01)})
	return {"gun": gun.state() if gun else {}, "charges": charges(), "hits": hits, "track": last_track, "balls": live,
		"last_shove": [last_shove.x, last_shove.y, last_shove.z], "shoves": shoves, "served": served, "seen": seen, "refused": refused,
		"kinds": kinds(), "holster": holster_state(), "docks": docks_state(), "layout": layout(),
		"sim_t": snappedf(sim_t, 0.0001), "bottles_broken": _bottles_broken(),
		"consts": {"v_min": V_MIN, "v_max": V_MAX, "k": K_DRAG, "v_die": V_DIE, "max_range": MAX_RANGE, "sight_m": SIGHT_M,
			"player_hit": "KNOCKBACK" if PLAYER_HIT == PlayerHit.KNOCKBACK else "NONE", "reload": "CELL_SWAP" if RELOAD_MODE == Reload.CELL_SWAP else "RECHARGE"}}

## (tests, offline/server only) move a cell / set counts / fire a straight test ball from a point
func test_op(op: String, args: Array = []) -> Dictionary:
	if Net.online() and not Net.is_server: return {"ok": false, "error": "authority only"}
	match op:
		"set_cell": gun.set_cell(int(args[0])); _broadcast_charges()
		"set_cells": for c in cells: c.set_charges(int(args[0]))
		"set_kind":                              # (props-1108) cell args[0] (index, or -1 = the gun) becomes kind args[1] with args[2] charges
			var ki := int(args[0]); var kk := str(args[1]); var kn := int(args[2]) if args.size() > 2 else SonicCells.capacity(kk)
			if ki < 0: gun.set_loaded(kk, kn)
			else: cells[ki].set_kind(kk, kn)
			_broadcast_charges()
		"accept":                                # (props-1108 tests) the gun's bay accepts these sizes this run ([] = the data's)
			accept_override = args.duplicate(); gun.set_meta("accept_override", accept_override)
		"reserve":                               # (props-1108) set a peer's hip reserve: args [peer (0 = me), n]
			var rp := int(args[0]) if int(args[0]) != 0 else Props.my_id()
			_set_reserve(rp, int(args[1]))       # (d7c-ammo-1115) → the player's E-S pool too
		"clear": hits.clear(); refused.clear()
		"ball":                                  # a judged ball from args[0..2] along args[3..5], power args[6]
			_spawn("t:%d" % Time.get_ticks_usec(), Vector3(args[0], args[1], args[2]), Vector3(args[3], args[4], args[5]), float(args[6]), true, 0, [])
	return {"ok": true, "state": state()}

## ═══ THE BALL ═══
class ShockBall extends Node3D:
	var station
	var key := ""
	var judge := false
	var shooter := 0
	var power := 1.0
	var v0 := 680.0
	var speed := 680.0
	var dir := Vector3.FORWARD
	var J0 := 11.6
	var dist := 0.0
	var age := 0.0
	var exclude: Array[RID] = []
	var track = null
	var _done := false
	var _shape := SphereShape3D.new()
	var _mats: Array = []
	var _ring: MeshInstance3D
	var _fade := -1.0
	var _blast_fx := false
	const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.035;
uniform float glow = 0.5;
uniform float fade = 1.0;
void fragment() {
	float rim = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	vec2 off = NORMAL.xy * strength * (1.0 - rim) * fade;      // air distortion: the middle bends what's behind it
	vec3 bg = textureLod(screen_tex, SCREEN_UV - off, 0.0).rgb;
	ALBEDO = bg + vec3(0.55, 0.85, 1.0) * glow * pow(rim, 2.5) * fade;
	ALPHA = 1.0;
}
"""
	static var _shader: Shader

	func _ready() -> void:
		top_level = true
		_shape.radius = BALL_R
		if DisplayServer.get_name() == "headless": return
		if _shader == null: _shader = Shader.new(); _shader.code = SHADER
		var s := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = BALL_R * 1.6; sm.height = BALL_R * 3.2
		sm.radial_segments = 16; sm.rings = 8; s.mesh = sm
		var m := ShaderMaterial.new(); m.shader = _shader; s.material_override = m; _mats.append(m)
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(s)
		_ring = MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = BALL_R * 1.5; tm.outer_radius = BALL_R * 1.9
		tm.rings = 16; tm.ring_segments = 6; _ring.mesh = tm
		var rm := StandardMaterial3D.new(); rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; rm.albedo_color = Color(0.6, 0.9, 1.0, 0.7); _ring.material_override = rm
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(_ring)
		var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		_ring.global_basis = Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, PI * 0.5)    # the ring faces along the flight

	func _physics_process(delta: float) -> void:
		if _done: return
		if _fade >= 0.0: return
		age += delta
		var v1 := speed / (1.0 + K_DRAG * speed * delta)               # exact for dv/dt = −K v² over the tick
		var step := log(1.0 + K_DRAG * speed * delta) / K_DRAG          # the distance flown over the same tick
		var from := global_position
		var motion := dir * step
		var hit_kind := ""; var hit_col: Object = null; var hit_at := Vector3.ZERO; var hit_frac := 2.0
		var space := get_world_3d().direct_space_state
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = _shape; q.transform = Transform3D(Basis(), from)
		q.motion = motion; q.collision_mask = MASK; q.exclude = exclude
		var cm := space.cast_motion(q)
		if cm.size() == 2 and cm[1] < 1.0:
			var at := from + motion * cm[1]
			q.transform = Transform3D(Basis(), at); q.motion = Vector3.ZERO
			var info := space.get_rest_info(q)
			hit_frac = cm[1]; hit_at = info.get("point", at); hit_kind = "solid"
			hit_col = instance_from_id(int(info.get("collider_id", 0))) if info.has("collider_id") else null
			var pp: int = station.peer_of(hit_col)
			if pp != 0:                                                 # a player's solid body: a PLAYER hit
				hit_kind = "player"
				if pp == shooter: hit_kind = ""; hit_frac = 2.0
				else: var tg := Node.new(); tg.set_meta("peer", pp); hit_col = tg
		if judge:                                                       # players: a capsule from each head down
			for ph in station.player_heads():
				if int(ph[0]) == shooter: continue
				var head: Vector3 = ph[1]
				var f := _seg_capsule(from, from + motion, head - Vector3(0, PLAYER_H, 0), head, PLAYER_R + BALL_R)
				if f >= 0.0 and f < hit_frac:
					hit_frac = f; hit_at = from + motion * f; hit_kind = "player"
					var tag := Node.new(); tag.set_meta("peer", int(ph[0])); hit_col = tag
		if hit_kind != "":
			dist += step * hit_frac; speed = v1
			global_position = from + motion * hit_frac
			if judge: station.judge_hit(self, hit_col, hit_at, hit_kind)
			if hit_col is Node and not (hit_col as Node).is_inside_tree(): (hit_col as Node).free()
			end_at(global_position, true); return
		global_position = from + motion; dist += step; speed = v1
		if track is Array: (track as Array).append([snappedf(age, 0.0001), snappedf(dist, 0.001), snappedf(speed, 0.01)])
		var why := ""
		if speed < V_DIE: why = "spent"
		elif dist >= MAX_RANGE: why = "range"
		elif age >= MAX_AGE: why = "age"
		elif _unseen(): why = "unseen"
		if why != "":
			if judge: station.judge_end(self, why)
			end_at(global_position, false)

	func _unseen() -> bool:
		var heads: Array = station.player_heads()
		if heads.is_empty(): return false
		for ph in heads: if (ph[1] as Vector3).distance_to(global_position) <= SIGHT_M: return false
		return true

	## first contact fraction (0..1) of segment a→b with a capsule p→q of radius r, or −1
	static func _seg_capsule(a: Vector3, b: Vector3, p: Vector3, q: Vector3, r: float) -> float:
		var n := 24
		for i in n + 1:                                  # sampled (the segment is ≤ 7.5 m, samples every ≤ 0.31 m < 2r)
			var f := float(i) / n
			var x := a.lerp(b, f)
			var c := Geometry3D.get_closest_point_to_segment(x, p, q)
			if x.distance_to(c) <= r: return f
		return -1.0

	func end_at(at: Vector3, struck: bool) -> void:
		if _done: return
		_done = true; global_position = at
		if struck and station != null: station.boom_log.append({"at": at, "clip": "boom", "why": "impact"})   # (guns8e) the blast clip: HERE only
		if DisplayServer.get_name() == "headless" or _mats.is_empty(): queue_free(); return
		_blast_fx = struck
		if struck:                                                      # the DETONATION: a boom + the wave balloons to ~the blast radius
			var p := AudioStreamPlayer3D.new(); p.stream = SFX.real_boom(); p.unit_size = 5.0; p.max_distance = 70.0; p.volume_db = 0.0
			p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
			# (7B) the real blast is 3.4 s — it outlives this wave (freed ~0.5 s from now): it goes on my parent, freed by its own timer
			var host: Node = get_parent() if get_parent() else self
			p.top_level = true; host.add_child(p); p.global_position = at; p.play()
			p.get_tree().create_timer(3.5).timeout.connect(p.queue_free)
			var t := AudioStreamPlayer3D.new(); t.stream = SFX.thud(); t.unit_size = 3.0; t.max_distance = 40.0
			t.bus = p.bus; add_child(t); t.play()
		_fade = 0.0
		set_process(true)

	func _process(delta: float) -> void:
		if not _done:
			if _ring: _ring.scale = Vector3.ONE * (1.0 + 0.25 * sin(age * 60.0))
			return
		_fade += delta
		var life := 0.5 if _blast_fx else 0.35
		var f := clampf(1.0 - _fade / life, 0.0, 1.0)
		for m in _mats: (m as ShaderMaterial).set_shader_parameter("fade", f)
		var grow := (R_BLAST * 0.8) / (BALL_R * 1.6) - 1.0 if _blast_fx else 3.0
		scale = Vector3.ONE * (1.0 + grow * (1.0 - f * f))              # a blast swells to ~the blast radius; a spent wave just puffs
		if _ring: _ring.visible = not _blast_fx
		if f <= 0.0: queue_free()


## ═══ THE HIP HOLSTER (props-1108, VR-221 — BONELAB-style ammo, Zeke 11-08) ═══
## BONELAB: no pouch to open — reach to your hip/belt with the free hand, close it, and a magazine for the gun you HOLD
## appears in it (its "infinite ammo" default; its campaign mode counts from an ammo pool per type). Here: while one hand
## holds the SONIC-1, the OTHER hand gripping at either HIP (the snowball pocket's body slot, from the head's yaw: works
## for left- and right-handers alike — whichever hip the free hand is nearer) pulls a FRESH cell of the gun's kind into
## that hand. Bring it to the gun's magwell (≤ SWAP_R) ⇒ it RELOADS: the gun tops up to full from my RESERVE (counted
## in charges, like BONELAB's ammo pool — nothing is wasted: 3 left in the gun + a reload takes 7). Let go anywhere else
## ⇒ the cell goes back to the hip (costs nothing). The RESERVE is shown on the gun ("cell · +reserve"), and refills when
## the gun is set back on its rest. ONE constant: RESERVE (-1 = infinite, BONELAB's default).
## AUTHORITY: drawing is my own look; the RELOAD is the server's (`_reload_up`): the sender must own (hold) the gun, the
## cell must be at the gun's magwell (INSERT_TOL — its synced pose lags), the gun not full, reserve left, ≥ RELOAD_MIN_S
## apart. The server's reserve comes back in `_reserve_down`, the counts in `_charges_down`.
const RESERVE := 30                      ## charges per player in the hip holster (3 small cells); -1 = INFINITE
const HOLSTER := Vector3(0.2, -0.72, 0.02)   ## beside the hip, from the head (same slot as the spleef snowball pocket)
const HOLSTER_R := 0.22
const INSERT_TOL := 0.45
const RELOAD_MIN_S := 0.4
var reserve := RESERVE                   ## MY reserve (the server's word wins)
var _reserves := {}                      ## (server/offline) peer -> charges left (absent = RESERVE)
var _last_reload_t := {}
var _gun_docked := true
var holster_held := {}                   ## hand key -> {"node": the cell look, "pos": Callable → the hand's position}
var draws := 0                           ## (tests) cells pulled from the hip on this peer
var reloads := 0                         ## (tests, authority) reloads accepted
var _label: Label3D
const READOUT_AT := Vector3(0.17, 0.247, 0.0)    ## (g7a) the count's spot ON the gun (its frame): rear-top. (guns8c-1121) MEASURED top at x 0.16..0.18 is y 0.235 (0.297 is the hump at x 0.04): it hovered 7 cm over the rear — now 1.2 cm (its 2.5 cm letters clear the deck)

static func hip_spot(head: Transform3D, side: float) -> Vector3:
	var f := -head.basis.z; f.y = 0.0
	var yaw := Basis.looking_at(f.normalized() if f.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	return head.origin + yaw * Vector3(HOLSTER.x * side, HOLSTER.y, HOLSTER.z)

## is the SONIC-1 in one of MY hands (VR pick-up, desktop hold, or a bot's hand)?
func gun_in_my_hand() -> bool:
	if gun == null: return false
	if Net.online() and gun.owner_peer != Props.my_id(): return false
	return gun.is_picked_up() or gun.bot_hands > 0 or bool(gun.get("desktop_held"))

## a hand (key "L"/"R") closes at `pos_fn`'s point: at a hip, holding the gun in the other ⇒ a fresh cell in it
func holster_grip(hand: String, head: Transform3D, pos_fn: Callable, parent: Node3D = null) -> bool:
	if holster_held.has(hand) or not gun_in_my_hand() or my_reserve() == 0: return false
	var p: Vector3 = pos_fn.call()
	if minf(p.distance_to(hip_spot(head, -1.0)), p.distance_to(hip_spot(head, 1.0))) > HOLSTER_R: return false
	var hk: String = gun.cell_kind                                      # a cell the gun's bay SEATS (Zeke 11-08: by size)
	if not gun.accepts(hk): hk = SonicCells.holster_kind(gun.prop_id, hk)
	var v := SonicCells.build_visual(hk)
	var node: Node3D = v[0]; node.name = "HolsterCell_" + hand
	SonicCells.paint(v[1], hk, SonicCells.capacity(hk))
	if parent: parent.add_child(node); node.position = Vector3(0, 0, -0.06)
	else: add_child(node); node.top_level = true; node.global_position = p
	holster_held[hand] = {"node": node, "pos": pos_fn, "parented": parent != null}
	draws += 1
	return true

## the hand let go without reaching the magwell: the cell goes back (nothing spent)
func holster_release(hand: String) -> bool:
	var h = holster_held.get(hand)
	if h == null: return false
	holster_held.erase(hand)
	if is_instance_valid(h.node): h.node.queue_free()
	return true

func _holster_tick() -> void:
	if holster_held.is_empty(): return
	for hand in holster_held.keys():
		var h: Dictionary = holster_held[hand]
		if not is_instance_valid(h.node): holster_held.erase(hand); continue
		var p: Vector3 = (h.node as Node3D).global_position if h.parented else h.pos.call()
		if not h.parented: (h.node as Node3D).global_position = p
		if gun == null or not gun_in_my_hand(): holster_release(hand); continue     # dropped the gun: the cell goes back
		if p.distance_to(gun.bay_world()) <= SWAP_R:
			holster_release(hand)
			if not Net.online(): _do_reload(Props.my_id(), p)
			elif not Net.is_server: _reload_up.rpc_id(1, gun.prop_id, p)

@rpc("any_peer", "reliable")
func _reload_up(gid: String, at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "fx"): _refuse("reload rate"); return
	if gun == null or gid != gun.prop_id: _refuse("reload no gun"); return
	_do_reload(id, at)

func _do_reload(id: int, at: Vector3) -> void:
	if Net.online() and gun.owner_peer != id: _refuse("reload not holding it"); return
	if not at.is_finite() or at.distance_to(gun.bay_world()) > INSERT_TOL: _refuse("reload not at the magwell"); return
	if sim_t - float(_last_reload_t.get(id, -1e9)) < RELOAD_MIN_S: _refuse("reload too fast"); return
	var r := _reserve_of(id)
	if r == 0: _refuse("reload reserve empty"); return
	var need: int = int(gun.CELL_MAX) - int(gun.cell)          # energy units (the gun's loaded kind's capacity)
	if need <= 0: _refuse("reload full"); return
	var take := need if r < 0 else mini(need, r)
	_last_reload_t[id] = sim_t
	gun.set_cell(int(gun.cell) + take); reloads += 1
	hits.append({"kind": "reload", "by": id, "took": take, "gun": int(gun.cell), "t": snappedf(sim_t, 0.001)})
	_set_reserve(id, r if r < 0 else r - take)
	_broadcast_charges()

## (d7c-ammo-1115) the reserve IS the player's E-S energy pool (ammo.gd) — boxes, the infinite cheat and the session reset reach the
## SONIC-1 too. -1 = infinite (the cheat, or a test's "reserve -1"). Without an Ammo node (old tests) the local table, as before.
func _reserve_of(id: int) -> int:
	if int(_reserves.get(id, 0)) < 0: return -1
	if Net.ammo: return int(Net.ammo.energy(id, "es"))
	return int(_reserves.get(id, RESERVE))

func my_reserve() -> int:
	if reserve < 0 or (Net.ammo and Net.ammo.my_inf): return -1
	return Net.ammo.my_pool("es") if Net.ammo else reserve

func _set_reserve(id: int, n: int) -> void:
	_reserves[id] = n
	if Net.ammo and n >= 0 and (not Net.online() or Net.is_server): Net.ammo.test_set(id, "es", n)
	if id == Props.my_id() or not Net.online(): reserve = n
	elif Net.names.has(id): _reserve_down.rpc_id(id, n)

@rpc("authority", "reliable")
func _reserve_down(n: int) -> void: reserve = n

func holster_state() -> Dictionary:
	var held := {}
	for k in holster_held: if is_instance_valid(holster_held[k].node): held[k] = _v((holster_held[k].node as Node3D).global_position)
	return {"reserve": reserve, "reserves": _reserves.duplicate(), "draws": draws, "reloads": reloads, "held": held, "misfits": misfits,
		"const": {"reserve": RESERVE, "holster": _v(HOLSTER), "r": HOLSTER_R, "insert_tol": INSERT_TOL}}

static func _v(p: Vector3) -> Array: return [snappedf(p.x, 0.0001), snappedf(p.y, 0.0001), snappedf(p.z, 0.0001)]

## the count on the gun for whoever holds it: "cell · +reserve" (∞ when RESERVE = -1)
func _process(_d: float) -> void:
	if gun == null or DisplayServer.get_name() == "headless": return
	_range_t -= _d
	if _range_t <= 0.0: _range_t = 0.5; _prop_ranges()
	_paint_docks()
	if _label == null:
		# (g7a-1115, list 7A) the blue count sits ON the gun — a rear-top display just proud of the top face (SONIC-1 at pistol size:
		# x −0.2 (dish) … +0.2 (rear), top y 0.297; armory.gd EXT), facing the holder (+X), tilted up to the eye. It FLOATED at
		# (0.36, 0.62) — 16 cm behind and 32 cm above the gun (Zeke 11-15: "the floating blue readout").
		_label = Label3D.new(); _label.font_size = 28; _label.pixel_size = 0.0009; _label.outline_size = 8; TextBoard.mounted(_label, gun)
		_label.modulate = Color(0.55, 0.95, 1.0); _label.position = READOUT_AT; _label.rotation_degrees = Vector3(-35, 90, 0)
		_label.no_depth_test = false; gun.add_child(_label)
	_label.visible = gun_in_my_hand()
	if _label.visible:
		var rv := my_reserve()
		_label.text = "%d · +%s" % [int(gun.cell), "∞" if rv < 0 else str(rv)]
