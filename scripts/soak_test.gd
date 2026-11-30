extends Node
## THE SESSION SOAK (7A perf, p7a-perf-1115 — Zeke 11-15: VRAM free 4.6 → 1.7 GB over ~1 h of play, "way better" after a
## restart). --nettest=soak runs SOAK_MIN minutes (default 20) of the things a play session does over and over, through the
## systems' OWN entry points (no gesture tracks — the power suites cover those): skate trails that melt into puddles, water
## spills/melt puddles, ice looks thrown + ended, fire balls + bursts, power puffs, runtime meshes the LOD kit twins, prop
## breaks (prefracture + shards) and their respawns, spent cases from every registered gun. MemTrace (mem_trace.gd) samples
## every SOAK_EVERY_S (30 s); at the end each pool is judged and the session must NOT CLIMB:
##   S1 video memory: no steady climb (MemTrace.climb_of: ≥ 40 MB / 10 min at R² ≥ 0.6 after the 5-min warm-up) — only
##      meaningful on a real GPU (the tower, or the server's V100 under Xvfb); headless reads 0 and passes with a note
##   S2 nodes / S3 resources: no steady climb (≥ 400 / 10 min)
##   S4 puddle looks never over PUDDLE_MAX + CLIENT_PUDDLE_SLACK · S5 LOD primitive twins ≤ TWIN_CACHE_MAX
##   S6 prefracture verts ≤ its budget (+ one model's worth) · S7 orphan nodes don't grow (≤ 50 over the judged window)
##   S8 live shards ≤ Shards.BUDGET
## Prints "[soak] PASS|FAIL <name>" + "[soak] info …" + every sample as "[soak] row …" (harness: soak.py). Runs offline.
const MT := preload("res://scripts/mem_trace.gd")
const W := preload("res://scripts/water_power.gd")
const BASE := TempleSite.AT + Vector3(30.0, 0.0, 30.0)      ## [tune] an open patch near the temple yard; the stages move round it
var net
var T := {}
var info: Array = []
var mt                                     ## MemTrace (untyped: its members are read)
var _k := 0

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 60
	await get_tree().create_timer(2.0).timeout
	var mins := float(OS.get_environment("SOAK_MIN")) if OS.get_environment("SOAK_MIN") != "" else 20.0
	var every := float(OS.get_environment("SOAK_EVERY_S")) if OS.get_environment("SOAK_EVERY_S") != "" else 30.0
	mt = MT.new(); mt.set("path", "user://perf/mem_trace_soak.tsv"); add_child(mt)
	mt.set_process(false)                                 # (the soak samples on its own clock, below)
	var t0 := Time.get_ticks_msec() / 1000.0
	var next_s := t0 + every
	var stages := ["skate", "puddles", "ice", "fire", "puffs", "lodmesh", "breaks", "cases"]
	var max_looks := 0; var max_twins := 0; var max_live := 0; var max_pre := 0
	while Time.get_ticks_msec() / 1000.0 - t0 < mins * 60.0:
		var st: String = stages[_k % stages.size()]; _k += 1
		await call("_" + st)
		await get_tree().create_timer(0.5).timeout
		if Time.get_ticks_msec() / 1000.0 >= next_s:
			next_s += every
			var s: Dictionary = mt.sample(); mt.add(s)
			print("[soak] row ", JSON.stringify(s))
			max_looks = maxi(max_looks, int(s.get("puddle_looks", 0))); max_twins = maxi(max_twins, int(s.get("lod_twins", 0)))
			max_live = maxi(max_live, int(s.get("shards_live", 0))); max_pre = maxi(max_pre, int(s.get("pre_verts", 0)))
	var ring: Array = mt.ring
	var c: Dictionary = MT.climb_of(ring)
	var headless := DisplayServer.get_name() == "headless"
	info.append("%d samples over %.1f min, judged %d (%.0f s): vram %s nodes %s resources %s%s" % [ring.size(), mins, int(c.n), float(c.span_s),
		str(c.get("vram_mb")), str(c.get("nodes")), str(c.get("resources")), " (HEADLESS: video memory reads 0 — run it on a GPU for S1)" if headless else ""])
	T["S1 video memory does not climb (%s)" % str(c.get("vram_mb", {}))] = not ("vram_mb" in c.climbing)
	T["S2 nodes do not climb (%s)" % str(c.get("nodes", {}))] = not ("nodes" in c.climbing)
	T["S3 resources do not climb (%s)" % str(c.get("resources", {}))] = not ("resources" in c.climbing)
	var WC = load("res://scripts/water_casts.gd")
	T["S4 puddle looks peak %d ≤ %d" % [max_looks, W.PUDDLE_MAX + WC.CLIENT_PUDDLE_SLACK]] = max_looks <= W.PUDDLE_MAX + WC.CLIENT_PUDDLE_SLACK
	var LK = load("res://scripts/lod_kit.gd")
	T["S5 LOD primitive twins peak %d ≤ %d" % [max_twins, LK.TWIN_CACHE_MAX]] = max_twins <= LK.TWIN_CACHE_MAX
	var SH = load("res://scripts/shards.gd")
	var cap: int = SH.pre_budget_verts
	T["S6 prefracture verts peak %d within budget %d (+ one model)" % [max_pre, cap]] = cap <= 0 or max_pre <= cap + 200000
	var judged: Array = ring.filter(func(s): return float(s.get("t", 0.0)) >= MT.WARM_S)
	var orph := (int(judged[-1].orphans) - int(judged[0].orphans)) if judged.size() >= 2 else 0
	T["S7 orphan nodes grew %d over the judged window (≤ 50)" % orph] = orph <= 50
	T["S8 live shards peak %d ≤ %d" % [max_live, SH.BUDGET]] = max_live <= SH.BUDGET
	for line in info: print("[soak] info ", line)
	for k in T: print("[soak] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _at(r: float) -> Vector3:
	var a := _k * 0.7
	return BASE + Vector3(cos(a) * r, 0.0, sin(a) * r)

func _ground(p: Vector3) -> Vector3:
	var w = net.world
	if w == null: return p
	var h := (w as Node3D).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 30, 0), p + Vector3(0, -30, 0), Layers.WORLD))
	return h.position if not h.is_empty() else p

## a skate trail: 30 sections in a curve (the skate's own add + caps + melt → puddles)
func _skate() -> void:
	var sk = net.powers.get("skate") if net.powers else null
	if sk == null or not sk.has_method("_add"): return
	var ch: int = sk.new_chain()
	var p := _ground(_at(8.0)) + Vector3(0, 0.3, 0)
	var d := Vector3(cos(_k), 0, sin(_k))
	for i in 30:
		var q := p + d * 1.2
		sk._add(net.powers.my_key(), ch, i, p, q, Vector3.UP)
		p = q; d = d.rotated(Vector3.UP, 0.08)
		if i % 5 == 4: await get_tree().physics_frame

## melt + spill puddles along a line (the server books + every client's looks)
func _puddles() -> void:
	var wc = net.powers.get("water") if net.powers else null
	if wc == null: return
	for i in 12: wc.melt_puddle(_ground(_at(10.0) + Vector3(i * 1.5, 0, 0)), 0.3)

## ice looks thrown and ended (icicle, ball, mega): the LOD kit sees each one
func _ice() -> void:
	var ic = net.powers.get("ice") if net.powers else null
	if ic == null or not ic.has_method("_ice_look"): return
	var looks: Array = []
	for tier in [1, 2, 4, 1, 2, 1]:
		var at := _at(6.0) + Vector3(0, 1.5, 0)
		var mi = ic._ice_look(at, Vector3(0, 0, -10), tier)
		if mi != null: looks.append([mi, tier, at])
	await get_tree().create_timer(0.3).timeout
	for l in looks: ic._end_look({"mi": l[0], "tier": l[1]}, l[2], "lodge" if int(l[1]) == 1 else "shatter")

## fire: two flying balls retired + three bursts
func _fire() -> void:
	var fc = net.powers.get("fire") if net.powers else null
	if fc == null or not fc.has_method("_burst_look"): return
	var balls: Array = []
	for i in 2:
		var b = fc._ball_look(_at(7.0) + Vector3(0, 1.4, i), 0.12)
		if b != null: balls.append(b)
	await get_tree().create_timer(0.4).timeout
	for b in balls: fc._retire(b)
	for i in 3: fc._burst_look(_at(7.0) + Vector3(i, 0.5, 0), 1 + i % 2, true)

func _puffs() -> void:
	var PF = load("res://scripts/power_fx.gd")
	for i in 6: PF.puff(net.world, _at(5.0) + Vector3(0, 1.2, i * 0.3), Color(0.6, 0.8, 1.0), 1 + i % 2)

## runtime code meshes the LOD kit twins (a default 64×32 sphere each — the reference-cycle class) — freed after a moment
func _lodmesh() -> void:
	if net.world == null: return
	var made: Array = []
	for i in 6:
		var mi := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.05 + (_k % 5) * 0.01; mi.mesh = sm
		net.world.add_child(mi); mi.global_position = _at(4.0) + Vector3(0, 1.0 + i * 0.2, 0); made.append(mi)
	await get_tree().create_timer(0.6).timeout
	for mi in made: if is_instance_valid(mi): mi.queue_free()

## break one breakable prop (prefracture + shards + respawn — Breaks' own path, offline = the authority)
func _breaks() -> void:
	var B = get_tree().root.get_node_or_null("Breaks")
	var P = get_tree().root.get_node_or_null("Props")
	if B == null or P == null: return
	var ids: Array = []
	for id in P._props:
		var p = P._props[id]
		if is_instance_valid(p) and B.is_breakable(p) and not B.broken.has(id): ids.append(id)
	if ids.is_empty(): return
	var id = ids[_k % ids.size()]
	var p: Node3D = P._props[id]
	B._do_break_now(str(id), p.global_position, Vector3(0, -3, 2), _k)

## spent cases out of every registered gun (each a RigidBody + the round mesh, freed after 4 s)
func _cases() -> void:
	var F = net.get("firearms")
	if F == null: return
	for g in (F.guns as Dictionary).values():
		if is_instance_valid(g) and g.has_method("_eject_case"): g._eject_case(false)
