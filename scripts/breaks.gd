extends Node
## Breaks — autoload. PHYSICS PASS 3: BREAKABLE GLASS + CERAMIC (real glass/china fails on impact, not on weight).
##  · Whoever SIMULATES a prop (offline me, the server for props at rest, the owner while held/thrown) judges its hits
##    (Impacts → maybe_break). A hit with a velocity change over the material's limit shatters it — a 1 m drop onto
##    the table survives, a throw at a wall or a slam doesn't (glass ≈ 4.6 m/s, ceramic ≈ 5.2 m/s).
##  · The server makes it official for everyone: the prop vanishes (no collision), each player spawns the same burst of
##    shards locally (seeded, cosmetic, they fall and fade) + a shatter sound, and a glass spills what it held.
##  · It comes back whole at its home spot after RESPAWN_S (the server decides; late joiners just see it whole).
## (DK-96) the break limit (the velocity change that breaks it against something HARD and HEAVY, a wall) and the hardness of
## the other side live in THE material registry (material_behaviour.json "break" / "hard", Materials.break_limit/hardness):
## every glass breaks like glass, every porcelain like porcelain. Values moved unchanged: glass 4.6, ceramic 5.2, tempered 11.2.
const Materials = preload("res://scripts/materials.gd")
## (subway2 11-01) TEMPERED glass (materials.json glass_tempered: EN 12150 120 MPa vs annealed 41 MPa in bending): a plate's
## peak bending stress ∝ the Hertz contact force ∝ v^1.2, so v_crit × (120/41)^(1/1.2) = × 2.44 → 11.2 m/s against a wall.
## BOTH THINGS DECIDE (Zeke 10-24: "a ceramic mug thrown at another ceramic mug — they both break; a plastic bottle thrown
## at a big ceramic mug — neither breaks, the bottle bounces off … apply that to everything"). What cracks a mug is the
## PEAK FORCE of the contact. Hertz contact: F ∝ m_eff^(3/5)·v^(6/5) (m_eff = m₁m₂/(m₁+m₂)), and a soft partner
## stretches the contact out (lower peak). Calibrated so a hit on a wall keeps the old limits, a hit by something else
## is judged as the equivalent wall hit:
##     v_eq = Δv · √((m_self + m_other)/m_other) · hardness(other)^(5/6)
##  · two equal mugs: a real THROW (12 m/s) breaks BOTH; a 5–9 m/s toss doesn't (measured 10-24: a thrown mug lands
##    off-centre and spins, so each only gets Δv ≈ 3.3 at 9 m/s, ≈ 4+ at 12)
##  · a 40 g plastic bottle into a 330 g mug: the mug's Δv is tiny and plastic is soft → no break; the bottle bounces
##  · a mug dropped 2 m onto carpet survives (soft), onto stone it doesn't; a hand slap needs ~10 m/s to break a glass
const HARD_NOT_MATERIAL := {"slime": 0.05, "flesh": 0.4}   ## things that aren't registry materials (a slime puddle, a body)
var judged: Array = []           ## the last judgements (tests): [{id, dv, eff, other, kg_other, hard}]
var recent: Array = []           ## [[prop, msec]] what broke in the last moments — the thing it hit may only NOTICE the hit
                                 ##   a tick later, when this one is already gone (Impacts.hit_by looks here)
const RESPAWN_S := 12.0
const _PP = preload("res://scripts/perf_probe.gd")
const CRACK_AT := 0.7                  ## (10-29) a glass hit above 70 % of its break limit cracks it (see maybe_break) — below that a tap or a small drop is harmless (fullbreak F1, breaktest B1)
const SHARDS := 10
const SHARD_LIFE := 5.0
var broken := {}                 ## prop id -> time it broke (server/offline: when it respawns)
var count := 0

func is_breakable(p) -> bool:
	return Materials.break_limit(str(p.get("material_name"))) > 0.0 and not str(p.prop_id).begins_with("b") and p.has_meta("home")

## how hard (unyielding) a thing is, 0..1
static func hardness(o) -> float:
	if o == null or not is_instance_valid(o): return 1.0
	if o.has_meta("surface"):
		var sf := str(o.get_meta("surface"))
		return Materials.hardness(sf) if Materials.known(sf) else float(HARD_NOT_MATERIAL.get(sf, 1.0))
	if o.get("material_name") != null: return Materials.hardness(str(o.material_name), 0.8)
	if o is CollisionObject3D and (o.collision_layer & (Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.PLAYER_BODY | Layers.SELF_BODY | Layers.SELF_LEGS | Layers.OWN_ARMS)) != 0:
		return float(HARD_NOT_MATERIAL.flesh)                     # a hand, an arm, a body
	if o is CharacterBody3D: return float(HARD_NOT_MATERIAL.flesh)
	return 1.0

## the break limit for THIS prop: a FULL vessel breaks at a lower speed (research water_fracture §3.2 — equal peak contact
## force, Hertz F ∝ m^0.6·v^1.2 ⇒ v_crit ∝ m^−½): LIMIT × √(m_empty / m_total). A 0.2 kg beaker + 0.25 kg water: 4.6 → 3.1 m/s
static func limit_of(p) -> float:
	var lim := Materials.break_limit(str(p.get("material_name")))
	if p.has_meta("shell_kg") and p.mass > 0.001: lim *= sqrt(clampf(float(p.get_meta("shell_kg")) / p.mass, 0.05, 1.0))
	return lim

## the equivalent hit-a-wall velocity change (see LIMIT)
static func equivalent_dv(p, dv: float, other) -> float:
	var ratio := 1.0
	if other is RigidBody3D and is_instance_valid(other) and not other.get("jointed"):
		var mb: float = max(other.mass, 0.001)
		if _is_copy(other): ratio = sqrt(mb / (p.mass + mb))     # it hit a FROZEN copy (someone else simulates it): it bounced off
		else: ratio = sqrt((p.mass + mb) / mb)                    # it like a wall — the free collision would have given it less
	return dv * ratio * pow(hardness(other), 5.0 / 6.0)

## a followed copy: frozen here because another peer simulates it (it can't feel a hit on THIS peer)
static func _is_copy(o) -> bool:
	if not (o is RigidBody3D) or o.get("prop_id") == null or o.get_meta("broken", false): return false
	if o.freeze and not o.is_picked_up(): return true
	return o.has_meta("claimed_at") and Time.get_ticks_msec() - int(o.get_meta("claimed_at")) < 150   # claimed BY this hit

## PROXY JUDGEMENT (10-24, MP test): my fast prop hits a breakable prop that another peer simulates — here it's a frozen
## copy, so it never feels the hit and its own simulator never sees it. I judge it for them from momentum: in the free
## collision it would have got Δv_B ≈ Δv_A·m_A/(m_A+m_B) (Δv_A measured against the frozen copy ≈ the wall-like change),
## then the usual equivalent-wall rule; the server checks my hitter is really there before it breaks it.
func maybe_break_proxy(victim, dv_hitter: float, hitter) -> void:
	if not is_breakable(victim) or broken.has(victim.prop_id) or not is_instance_valid(hitter): return
	var ma: float = max(hitter.mass, 0.001); var mb: float = max(victim.mass, 0.001)
	var dvb := dv_hitter * ma / (ma + mb)
	var eff := dvb * sqrt((ma + mb) / ma) * pow(hardness(hitter), 5.0 / 6.0)
	judged.append({"id": victim.prop_id, "dv": snappedf(dvb, 0.01), "eff": snappedf(eff, 0.01), "other": str(hitter.name), "kg_other": snappedf(ma, 0.001), "hard": snappedf(hardness(hitter), 0.01), "proxy": true})
	if judged.size() > 30: judged.pop_front()
	if eff < limit_of(victim): return
	var v: Vector3 = hitter.linear_velocity * (ma / (ma + mb))
	var hl := Shards.hit_local(victim, hitter.global_position - victim.global_position)   # (fracture2) where it was hit, its frame
	if not Net.online(): _do_break(victim.prop_id, victim.global_position, v, randi(), false, hl); return
	if Net.is_server: var sd := randi(); _do_break(victim.prop_id, victim.global_position, v, sd, false, hl); _break_down.rpc(victim.prop_id, victim.global_position, v, sd, false, hl); return
	_break_hit_up.rpc_id(1, victim.prop_id, hitter.prop_id, victim.global_position, v, hl)

@rpc("any_peer", "reliable")
func _break_hit_up(id: String, hitter_id: String, at: Vector3, v: Vector3, hl := Vector3.INF) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	var p = Props._props.get(id); var h = Props._props.get(hitter_id)
	if p == null or h == null or not Net.names.has(who) or not Net._rate_ok(who, "grab") or broken.has(id): return
	if h.owner_peer != who or not at.is_finite() or not v.is_finite() or v.length() > 40.0: return
	var href: Vector3 = h._net_target.origin if h._has_net_target else h.global_position
	if p.global_position.distance_to(at) > 1.0 or href.distance_to(at) > 2.0 + v.length() * 0.25: return   # really next to it
	hl = _hl_ok(hl)
	var seed := randi()
	_do_break(id, at, v, seed, false, hl)
	_break_down.rpc(id, at, v, seed, false, hl)

## called by Impacts on the peer that simulates the prop; `other` = what it hit (null = unknown → judged like a wall)
## PER-CONTACT BREAK LOG (10-31, Zeke+Vale spec §3 P1: "log collision relative speed, impulse, material and break threshold
## per contact; check whether horizontal velocity contributes to impact severity"). Every judged hit lands in `judged` (the
## bot's `impacts` command returns it) and, with env IRIS_BREAK_LOG=1 or Settings debug ▸ break_log, as one console line.
## The ANSWER to the horizontal question: severity is |Δv| — the CHANGE of velocity across the hit (gravity's own tick
## removed), not the speed. Horizontal speed counts exactly as much as the hit takes away: a glass sliding 5 m/s across a
## table and grazing a wall loses little (small Δv, survives); thrown flat into the refill pillar it loses all of it
## (Δv ≈ 5 m/s, all horizontal). The log shows the split (dv_h / dv_v) and the speed it came in with (v_in).
static var _log_on := OS.get_environment("IRIS_BREAK_LOG") != ""
func maybe_break(p, dv: float, other = null, dvv := Vector3.ZERO, v_in := Vector3.ZERO) -> void:
	if not is_breakable(p) or broken.has(p.prop_id): return
	var eff := equivalent_dv(p, dv, other)
	var lim := limit_of(p)
	var j := {"id": p.prop_id, "mat": _cls(p), "kg": snappedf(p.mass, 0.001), "dv": snappedf(dv, 0.01), "eff": snappedf(eff, 0.01), "lim": snappedf(lim, 0.01),
		"dv_h": snappedf(Vector2(dvv.x, dvv.z).length(), 0.01), "dv_v": snappedf(dvv.y, 0.01), "v_in": snappedf(v_in.length(), 0.01),
		"v_in_h": snappedf(Vector2(v_in.x, v_in.z).length(), 0.01), "impulse_ns": snappedf(p.mass * dv, 0.001),
		"other": str(other.name) if other else "", "other_mat": _other_mat(other),
		"kg_other": snappedf(other.mass, 0.001) if other is RigidBody3D else -1.0, "hard": snappedf(hardness(other), 0.01), "outcome": "survived"}
	judged.append(j)
	if judged.size() > 30: judged.pop_front()
	_judge_log(j)
	if eff < lim:
		# GLASS HAS LOW HEALTH (Zeke 10-29: "the beaker bounced and was thrown in the air and never broke — if it doesn't break on
		# the first bounce it definitely does on the second", "a moderate hit should be a CHANCE"): a glass hit above
		# CRACK_AT of its limit CRACKS it (kept until it respawns); the next such hit on cracked glass BREAKS it. At or above
		# the limit it breaks at once (a hard throw always does). Ceramic keeps its single limit (mug tests).
		if _fam(p) != "glass" or eff < lim * CRACK_AT: return             # (tempered glass too: its family is glass)
		var k: float = eff / lim
		var now_ms := Time.get_ticks_msec()
		if now_ms - int(p.get_meta("crack_ms", -100000)) < 250: return        # one IMPACT, not every contact tick of it
		p.set_meta("crack_ms", now_ms)
		var cracked: bool = p.has_meta("crack")
		p.set_meta("crack", float(p.get_meta("crack", 0.0)) + k * k)
		if not cracked: j.outcome = "cracked"; _judge_log(j, true); return   # the FIRST hard hit only cracks it…
		# …a second hard hit on cracked glass breaks it (Zeke: "if it doesn't break from the first bounce it definitely does
		# from the second") — fullbreak F1's single 4.1 m/s-equivalent slam on an EMPTY glass still survives
	if p.freeze and not p.is_picked_up(): j.outcome = "copy"; return  # a followed copy: its simulator decides
	j.outcome = "broke"; _judge_log(j, true)
	var v: Vector3 = p.linear_velocity
	# (fracture2-1105) WHERE it was hit, in its own frame: the hit pushed it along Δv, so the contact is on the side
	# facing −Δv. It travels in the break RPC so every client centres the SAME pattern on the same spot
	var hl := Shards.hit_local(p, -dvv) if dvv.length() > 1e-3 else Vector3.INF
	if not Net.online(): _do_break(p.prop_id, p.global_position, v, randi(), false, hl); return
	if Net.is_server: var sd := randi(); _do_break(p.prop_id, p.global_position, v, sd, false, hl); _break_down.rpc(p.prop_id, p.global_position, v, sd, false, hl); return
	_break_up.rpc_id(1, p.prop_id, p.global_position, v, hl)

static func _other_mat(o) -> String:
	if o == null or not is_instance_valid(o): return ""
	if o.has_meta("surface"): return str(o.get_meta("surface"))
	if o.get("material_name") != null: return str(o.material_name)
	if o is CollisionObject3D and (o.collision_layer & (Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.PLAYER_BODY | Layers.SELF_BODY | Layers.SELF_LEGS | Layers.OWN_ARMS)) != 0: return "flesh"
	return "?"

func _judge_log(j: Dictionary, update := false) -> void:
	if not (_log_on or Settings.get_value("debug", "break_log") == true): return
	print("[breaks] %s%s %s %.3f kg: dv %.2f (h %.2f, v %.2f) from %.2f m/s (h %.2f) · %.3f N·s vs %s %s (%.2f, %s kg) → eff %.2f / limit %.2f ⇒ %s" % [
		"  " if update else "", j.id, j.mat, j.kg, j.dv, j.dv_h, j.dv_v, j.v_in, j.v_in_h, j.impulse_ns, j.other, j.other_mat, j.hard, j.kg_other, j.eff, j.lim, j.outcome])

@rpc("any_peer", "reliable")
func _break_up(id: String, at: Vector3, v: Vector3, hl := Vector3.INF) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	var p = Props._props.get(id)
	if p == null or not Net.names.has(who) or not Net._rate_ok(who, "grab") or broken.has(id): return
	# the server's copy plays back 150 ms+ behind a fast throw (3–4 m at 12–16 m/s): check against the NEWEST state it has
	var ref: Vector3 = p._net_target.origin if p._has_net_target else p.global_position
	if p.owner_peer != who or not at.is_finite() or not v.is_finite() or at.distance_to(ref) > 3.0 + v.length() * 0.25: return
	hl = _hl_ok(hl)
	var seed := randi()
	_do_break(id, at, v, seed, false, hl)
	_break_down.rpc(id, at, v, seed, false, hl)

@rpc("authority", "reliable")
func _break_down(id: String, at: Vector3, v: Vector3, seed: int, silent := false, hl := Vector3.INF) -> void:
	_do_break(id, at, v, seed, silent, _hl_ok(hl))

## a hit point from the wire: in the prop's frame, finite, within 2 m of its origin — else none (INF)
static func _hl_ok(hl: Vector3) -> Vector3:
	return hl if hl.is_finite() and hl.length() < 2.0 else Vector3.INF

var last_break_us := 0           ## (tests) main-thread µs of the last break (prop hidden + shards spawned + sounds)
var last_parts := {}             ## (tests) …split: release, spill, hide, shards, sound (µs)
var _t_break := 0
func _do_break(id: String, at: Vector3, v: Vector3, seed: int, silent := false, hl := Vector3.INF) -> void:
	var t0 := Time.get_ticks_usec(); _t_break = t0
	_do_break_now(id, at, v, seed, silent, hl)
	last_break_us = Time.get_ticks_usec() - t0
	_PP.add("break", last_break_us)

func _do_break_now(id: String, at: Vector3, v: Vector3, seed: int, silent := false, hl := Vector3.INF) -> void:
	var p = Props._props.get(id)
	if p == null or broken.has(id): return
	_PP.count("break")
	broken[id] = Time.get_ticks_msec() / 1000.0
	count += 1
	recent.append([p, Time.get_ticks_msec()])
	if recent.size() > 8: recent.pop_front()
	# let go of it wherever it is held
	if p.is_picked_up(): p.drop()
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("release_prop"): pl.release_prop(p)
	var tq := Time.get_ticks_usec(); last_parts = {"release": tq - _t_break}
	# a glass spills what it held (the simulator moves the volume; everyone else gets it through Water)
	for lq in p.get_children():
		if lq.has_meta("home_v") and lq.volume > 0.0:
			Water.puddles.spill(at, lq.volume, lq.dye, lq.conc)        # (10-27) it lands as a puddle (every peer draws its own)
			if lq.is_mine(): Water.transfer(lq, null, lq.volume)
	last_parts.spill = Time.get_ticks_usec() - tq; tq = Time.get_ticks_usec()
	_set_whole(p, false)
	last_parts.hide = Time.get_ticks_usec() - tq; tq = Time.get_ticks_usec()
	if silent: return                                              # a late joiner: it's just already broken
	_shards(p, at, v, seed, hl)
	last_parts.shards = Time.get_ticks_usec() - tq; tq = Time.get_ticks_usec()
	# the smash on the NEXT frame, the tinkle the one after (fracture2-1105): a play() is ~0.75 ms on the main thread (two were
	# half of a break's frame, measured) — and sound needs ~10 ms to cross a room (3.4 m at 343 m/s), about one frame anyway
	_sound_q.append([at, _fam(p), 6.0, 2.0, 0.3])                 # the heavy smash
	_sound_q.append([at + Vector3(0, 0.05, 0), _fam(p), 3.0, 0.4, 0.1])   # + the tinkle
	last_parts.sound = Time.get_ticks_usec() - tq
	print("[breaks] %s shattered" % id)

func _set_whole(p, whole: bool) -> void:
	p.visible = whole
	if whole:
		p.collision_layer = p.original_collision_layer; p.collision_mask = p.original_collision_mask
		p.enabled = true
	else:
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		p.freeze = true; p.collision_layer = 0; p.collision_mask = 0
		p.enabled = false                                          # can't be grabbed while it's shards
	p.set_meta("broken", not whole)

## REAL FRAGMENTS (field test 10-26 P0): the object's own volume + mass split into rigid convex pieces you can pick up, that
## knock things, float or sink by density — shards.gd. Local to each client, seeded so everyone sees the same burst.
const Shards = preload("res://scripts/shards.gd")
var shards_headless := false     ## (tests) spawn shards on a headless peer too (a server never draws them)
func _shards(p, at: Vector3, v: Vector3, seed: int, hl := Vector3.INF) -> void:
	if DisplayServer.get_name() == "headless" and not shards_headless: return
	var pre = Shards.spawn_pre(p, at, v * 0.6, seed, hl)          # (fracture2-1105) pre-fractured: no fallback look to build
	if pre != null:
		last_shards = (pre as Array).size(); _PP.count("shards", last_shards); _PP.count("shards.pre")
		return
	var col: Color = p.color
	var mat: StandardMaterial3D
	if Materials.has(str(p.material_name)): mat = Materials.visual(str(p.material_name), str(p.get("finish") if p.get("finish") else "smooth"), col).duplicate()
	else: mat = StandardMaterial3D.new(); mat.albedo_color = col
	if _fam(p) == "glass":
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color.a = minf(mat.albedo_color.a, 0.55)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED                 # (a shard's hull seen from any side)
	var ts := Time.get_ticks_usec()
	# (fracture2-1105) PRE-FRACTURED: a set made at idle is placed on the hit — the pieces exist THIS frame, as the real
	# crack (≈ 1,500 m/s in glass) has them. Not built yet ⇒ the old worker cut, a few frames late (shards.gd spawn_async)
	var done := func(made: Array):
		last_shards = made.size(); _PP.count("shards", made.size())
		if Shards.last_mode == "pre": _PP.count("shards.pre")
		if Shards.last_mode == "mesh": _PP.add("shards.cut_thread", int(Shards.last_ms * 1000.0))
	Shards.spawn_async(p, at, v * 0.6, seed, _fam(p), mat, done, hl)   # (v × 0.6: part of the speed went into the hit)
	_PP.add("shards.spawn", Time.get_ticks_usec() - ts)

var last_shards := 0

## PRE-FRACTURE AT IDLE (fracture2-1105): every breakable prop's model gets its shard sets built in the background —
## one prop's surfaces read per PREWARM_EVERY_S (a few ms of mesh reading), the cuts on a worker, meshes + hulls in
## ≤ 1.5 ms slices (shards.gd prewarm). A headless server never draws shards, so it never builds them.
const PREWARM_AFTER_S := 2.0
const PREWARM_EVERY_S := 0.25
static var _pre_off := OS.get_environment("IRIS_PREFRACTURE") == "0"
var _pre_done := {}              ## prop id -> its instance (seen: queued, or not breakable)
var _pre_t := 0.0
var _pre_next := PREWARM_AFTER_S
var _sound_q: Array = []
func _process(delta: float) -> void:
	if not _sound_q.is_empty():
		var sq: Array = _sound_q.pop_front()
		Impacts.play(sq[0], sq[1], sq[2], sq[3], sq[4])
	_pre_t += delta
	if _pre_t < _pre_next: return
	_pre_next = _pre_t + PREWARM_EVERY_S
	if DisplayServer.get_name() == "headless" and not shards_headless: return
	if _pre_off: return                                            # (IRIS_PREFRACTURE=0: the old late cut, for A/B + a kill switch)
	for id in Props._props:
		var p = Props._props[id]
		if _pre_done.get(id) == p and not (is_instance_valid(p) and Shards.pre_wanted_again(p)): continue   # (7A perf) evicted + near: again
		if not is_instance_valid(p): continue
		if not is_breakable(p):
			if p.has_meta("home"): _pre_done[id] = p          # (decided: not breakable)
			continue
		if broken.has(id): continue
		Shards.prewarm(p)
		if Shards._pre_sig.has(p.get_instance_id()): _pre_done[id] = p
		return                                                     # one prop's surfaces per step

func _physics_process(_delta: float) -> void:
	if broken.is_empty() or (Net.online() and not Net.is_server): return
	var now := Time.get_ticks_msec() / 1000.0
	for id in broken.keys():
		if now - float(broken[id]) < RESPAWN_S: continue
		_respawn(id)
		if Net.online(): _respawn_down.rpc(id)

@rpc("authority", "reliable")
func _respawn_down(id: String) -> void:
	_respawn(id)

func _respawn(id: String) -> void:
	broken.erase(id)
	var p = Props._props.get(id)
	if p == null: return
	p.net_reset(p.get_meta("home"))                                # snap home, drop the old playback (no blink at the wall)
	p.remove_meta("crack")                                         # (10-29) a respawned glass is whole again
	Impacts.forget(id)
	_set_whole(p, true)
	Props._apply_owner(p, 1)                                     # whole again, back at home, the server's
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
	for lq in p.get_children():
		if lq.has_meta("home_v"):
			lq.volume = lq.get_meta("home_v"); lq.color = lq.get_meta("home_c")
			if Net.online() and Net.is_server: Water._changed[lq.id] = true     # everyone gets the refill
		if lq.has_method("respawned"): lq.respawned()                       # (u7a) the potion: corked + full again
	if Net.damage and Net.damage.has_method("potion_reset"): Net.damage.potion_reset(id)

## a late joiner: what's broken right now (so they don't see a whole one that isn't there)
func send_all_to(peer: int) -> void:
	for id in broken: _break_down.rpc_id(peer, id, Props._props[id].global_position if Props._props.has(id) else Vector3.ZERO, Vector3.ZERO, 0, true)


## the coarse family (metal/glass/wood/…) of a prop's real material — prop.family() maps the 193-material database
## (materials.json) onto the families these tables speak; plain names pass through
static func _fam(p) -> String:
	if p != null and p.has_method("family"): return str(p.family())
	return str(p.get("material_name")) if p != null else ""

## the BREAK CLASS: the family, except tempered glass (the glass family, but its own limits)
static func _cls(p) -> String:
	if p != null and str(p.get("material_name")) in ["glass_tempered", "tempered_glass"]: return "tempered_glass"
	return _fam(p)

# ---------------------------------------------------------------- FIXED PANES (subway2 11-01: the Row Line's windows)
## Zeke 11-01: train windows "you can see out of = TEMPERED GLASS material (hard to break — can't break by hand, like real
## subway glass)". A pane is part of a CollisionObject3D with metas pane_class ("tempered_glass" | "glass" = an ordinary
## annealed pane) and pane_owner (a node with pane_break(body, pid, at)) — subway.gd's window bodies. It is FIXED in a
## heavy frame, so what breaks it is the hitter alone: the Hertz peak-force index (as equivalent_dv's model)
##     I = m^0.6 · v^1.2 · hardness^(5/6)        (m = the hitter's mass, kg; v = its speed INTO the pane, m/s)
## against the pane's limit:
##  · "glass" (4 mm annealed float): a 227 g steel ball dropped 1 m (4.43 m/s) breaks it — the classic ball-drop test →
##    0.227^0.6 · 4.43^1.2 = 2.45.
##  · "tempered_glass" (a train's side glazing): must pass EN 12600's human-impact pendulum (a 50 kg twin-tyre bag, rubber,
##    from 1200 mm = 4.85 m/s → I = 21.9) with a 2× margin → 44 (≈ 18× the annealed pane: 2.9× the bending strength
##    (materials.json 120 vs 41 MPa) × (6/4 mm)² thickness × the stiffer, dicing tempered plate). So: a punch (PUNCH_KG of
##    fist + forearm, flesh) holds up to ~28 m/s, a 1 kg steel prop to ~23 m/s, a 5 kg one to ~13 m/s — only extreme hits.
## A hit is judged by whoever simulates the hitter (my hand, my prop); the SERVER makes a break official for everyone.
## (DK-96) a fixed PANE's limit is the registry's "pane" field of its pane_class material (glass 2.45, tempered 44.0 — moved unchanged)
static func pane_limit(cls: String) -> float:
	return float(Materials.row(cls if Materials.known(cls) else "glass").get("pane", 2.45))
const PUNCH_KG := 2.5                ## a punch's effective mass (fist + forearm, boxing studies 1.5–3 kg)
var panes_broken := 0

static func pane_index(kg: float, v: float, hard: float) -> float:
	return pow(maxf(kg, 0.001), 0.6) * pow(maxf(v, 0.0), 1.2) * pow(clampf(hard, 0.0, 1.0), 5.0 / 6.0)

## a hit on pane `pid` of `pane` at `at` by something of `kg` at `v` (into the pane) with hardness `hard`. → broke?
func pane_hit(pane: Node, pid: int, at: Vector3, v: float, kg: float, hard: float, who := "") -> bool:
	if pane == null or not is_instance_valid(pane) or not pane.has_meta("pane_owner"): return false
	var cls := str(pane.get_meta("pane_class", "glass"))
	var idx := pane_index(kg, v, hard)
	var lim := pane_limit(cls)
	var j := {"id": "%s#%d" % [pane.name, pid], "mat": cls, "kg": snappedf(kg, 0.001), "dv": snappedf(v, 0.01), "eff": snappedf(idx, 0.01),
		"lim": lim, "other": who, "hard": snappedf(hard, 0.01), "pane": true, "outcome": "held" if idx < lim else "broke"}
	judged.append(j)
	if judged.size() > 30: judged.pop_front()
	if _log_on or Settings.get_value("debug", "break_log") == true:
		print("[breaks] pane %s %s: %s %.2f kg at %.2f m/s (hard %.2f) → index %.2f / limit %.2f ⇒ %s" % [j.id, cls, who, kg, v, hard, idx, lim, j.outcome])
	if idx < lim: return false
	var path := str(pane.get_path())
	if not Net.online(): _pane_do(path, pid, at)
	elif Net.is_server: _pane_do(path, pid, at); _pane_down.rpc(path, pid, at)
	else: _pane_up.rpc_id(1, path, pid, at, kg, v, hard)
	return true

## my hand punched a pane (subway.gd tracks my collision hands against the windows)
func pane_punch(pane: Node, pid: int, at: Vector3, v: float) -> bool:
	return pane_hit(pane, pid, at, v, PUNCH_KG, float(HARD_NOT_MATERIAL.flesh), "hand")

@rpc("any_peer", "reliable")
func _pane_up(path: String, pid: int, at: Vector3, kg: float, v: float, hard: float) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "grab"): return
	var pane := get_node_or_null(path)
	if pane == null or not pane.has_meta("pane_owner") or not at.is_finite() or kg > 200.0 or v > 60.0: return
	if (pane as Node3D).global_position.distance_to(at) > 12.0: return            # (on that car)
	if pane_index(kg, v, hard) < pane_limit(str(pane.get_meta("pane_class", "glass"))): return   # its own claim must break it
	_pane_do(path, pid, at)
	_pane_down.rpc(path, pid, at)

@rpc("authority", "reliable")
func _pane_down(path: String, pid: int, at: Vector3) -> void:
	_pane_do(path, pid, at)

func _pane_do(path: String, pid: int, at: Vector3) -> void:
	var pane := get_node_or_null(path)
	if pane == null or not pane.has_meta("pane_owner"): return
	var own = pane.get_meta("pane_owner")
	if is_instance_valid(own): own.pane_break(pane, pid, at); panes_broken += 1
