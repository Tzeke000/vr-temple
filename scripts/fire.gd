extends Node
## FIRE — autoload (fire-1104, Zeke 11-04 "let's try fire physics"; the design is research/fire_physics_research_2026-11-04.md §6).
## A BURN STATE PER PROP that the SERVER owns (offline: me), BotW-style rules, not a fluid sim:
##   COLD → (heated) SMOKING → BURNING → ASH (crumbles, respawns whole at home after RESPAWN_S, never relights before that;
##                                          (props-1105) it waits while anything burns within reach of home — see FRESH_S)
##                                     ↘ OUT_WET (doused / dunked: won't relight for WET_S, then dries back to COLD)
##  · HEAT FLUX (kW/m²) from every burning thing to every flammable one near it, on the server at 10 Hz over a spatial hash:
##        q = q_rad(fam) · grow(age) · L² / (L² + d²)      d = the SURFACE gap (two crates side by side really touch),
##                                                          L = ½·√(the source's footprint) — a panel up close, a point far off
##        × PLUME_X when it sits ABOVE the fire (a 35° cone: flames rise — Far Cry 2's "uphill"), × (1 + WIND_K·cos) downwind,
##        capped at Q_FLAME (in the flame). A torch flame / wall torch = Q_FLAME within TORCH_R of its point.
##    It heats only past q_crit: heat += (q − q_crit)·dt / ign_e; below it the heat drains. heat ≥ 1 ⇒ BURNING.
##    So paper lights at a touch, a crate needs the torch held ~3–4 s, two crates side by side catch in ~10 s, the one
##    STACKED on top in ~4 s — and one 1.5 m away never does (≈ 0.3 kW/m² there, far under wood's 12).
##  · fuel runs down over burn_s (fire.json), char = 1 − fuel; at 0 it is ASH. At most MAX_BURNING at once (the rest wait at
##    heat 0.99). Water: litres poured on it (liquid.gd's stream → douse_local) ≥ douse_l, or its centre under a pool's
##    surface (Water.surface_at) ⇒ OUT_WET. A relic torch dunked goes out; touching any fire relights it.
##  · NET: Breaks-shaped. The server sends reliable state-change ROWS [id, state, age_s, fuel_q, seed] (≈ 30 B, ~4 per prop
##    lifetime), clients extrapolate char from the age; douses go up batched at 10 Hz (clamped by rate + reach); late
##    joiners get every non-COLD row (net.gd, after Breaks.send_all_to). Physics ownership is untouched: the server already
##    has every prop's pose (owners stream them), so it runs fire for a torch someone is waving too.
##  · LOOKS (clients only): fire_fx.gd — flames + sparks + smoke, ONE boot-built char overlay shader with instance uniforms
##    (gate F0: works on the Mobile renderer, 0 new pipelines at ignite), a pool of 4 lights, procedural crackle/whoosh/hiss.
## Nothing here touches the player: avatars don't burn (MVP).
const Wp := preload("res://scripts/water_power.gd")   ## (6C water W6) the water POWER puts props out by size (Q12)
const COLD := 0
const SMOKING := 1
const BURNING := 2
const OUT_WET := 3
const ASH := 4
const NAMES := ["cold", "smoking", "burning", "out_wet", "ash"]
const FIRE_DT := 0.1               ## the fire tick (independent of the 60/90 Hz physics tick)
const HASH := 0.5                  ## spatial hash cell, m
const R_MAX := 0.8                 ## past this surface gap nothing heats anything (wood: 3 kW/m² at 0.6 m, plume or not)
const Q_FLAME := 50.0              ## in-flame flux, kW/m²
const PLUME_X := 3.5
const PLUME_COS := 0.819           ## cos 35°
const WIND_K := 0.3
const GROW_S := 5.0                ## a new fire grows from half to full over this
const TORCH_R := 0.12              ## a torch flame reaches this far from its point (m)
const TORCH_PLUME := 0.35          ## …and heats what is right above it this far up (70 % of in-flame)
const COOL_K := 0.15               ## heat lost per second below q_crit
const DRY_K := 0.002               ## litres of soak boiled off per kJ/m²
const WET_S := 12.0                ## doused: no relight for this long
const RESPAWN_S := 20.0
const SMOKE_AT := 0.6
## (props-1105, Zeke 11-04 in VR: "you should just be able to light it on fire again") respawned whole: it can't catch for
## only this long. It was 45 s — the guard against F5's loop (a crate back from ashes beside one still burning caught again,
## for ever). The loop is now broken where it starts: an ash WAITS to respawn while anything burns within R_MAX of its home
## (_home_clear), so it never comes back next to a fire; this grace just covers the tick it reappears in.
const FRESH_S := 3.0
var max_burning := 24              ## (tests may lower it)
var wind := Vector3(0.4, 0, 0.5).normalized()   ## the world breeze (cloth.gd banners use the same direction)

var fams := {}                     ## family → {q_crit, ign_e, q_rad, burn_s, douse_l}
var mat_fam := {}                  ## material id → family
var E := {}                        ## prop id → entry (see _entry)
var torches := {}                  ## prop id → {p, fire, lit}
var statics: Array = []            ## static flames (wall torches): [Node3D] — their global position is the flame
var igniters: Array = []           ## (tests) [{at: Vector3, until: s}] — a flame point with no prop
var _seen := -1
var _acc := 0.0
var _dirty := {}                   ## id → true: send its row this tick (server)
var _tdirty := {}                  ## torch id → true
var fx: Node = null                ## fire_fx.gd (clients with a screen)
## stats for the gates
var tick_us := 0                   ## the last fire tick, µs
var tick_us_max := 0
var tick_us_sum := 0
var ticks := 0
var sent_rows := 0
var sent_bytes := 0                ## (approx: the var_to_bytes size of each RPC's args)
var rx_rows := 0
var rx_bytes := 0                  ## (a client) the fire rows' payload bytes received
var events: Array = []              ## [[t, id, state]] state changes here (tests: who saw what when)
var peak_burning := 0
var _dbg := OS.get_environment("IRIS_FIRE_LOG") != ""
const _PP = preload("res://scripts/perf_probe.gd")
const Materials = preload("res://scripts/materials.gd")

func _ready() -> void:
	var f := FileAccess.open("res://data/fire.json", FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f else null
	if d is Dictionary:
		fams = d.get("families", {}); mat_fam = d.get("materials", {})
	# (props-1105) IRIS_FIRE_FX=1 builds the looks on a headless bot too (the dummy renderer): tests read what was built
	if (DisplayServer.get_name() != "headless" or OS.get_environment("IRIS_FIRE_FX") == "1") and OS.get_environment("IRIS_NO_FIRE_FX") == "":
		fx = Node.new(); fx.set_script(load("res://scripts/fire_fx.gd")); fx.name = "FireFX"; add_child(fx)

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

## the fire family of a prop ("" = never burns)
func family_of(p) -> String:
	var m := str(p.get("material_name"))
	if mat_fam.has(m): return str(mat_fam[m])
	var r := Materials.resolve(m)
	if mat_fam.has(r): return str(mat_fam[r])
	if r != "" and Materials.category(r) == "wood": return "wood"
	return ""

func _flammable(p) -> bool:
	if p == null or not is_instance_valid(p) or not p.has_meta("home"): return false
	if str(p.prop_id).begins_with("b") or p.get("jointed") == true or (p.get("fixed") == true and not p.has_meta("fire_pin")): return false
	if p.get_node_or_null("Fire") != null: return false             # a torch is a flame, not fuel
	# (MVP) not these wooden things: a chess game in progress would lose its pieces; bows (strings, nocked arrows) and
	# bladed/pointed things (arrows, the hatchet: pierce.gd children, a steel head on a wooden haft) need their own rules
	if p.has_meta("chess") or p.is_in_group("bow") or p.is_in_group("arrow_item") or p.has_meta("no_fire"): return false
	for ch in p.get_children(): if ch.is_in_group("pierce"): return false
	return family_of(p) != ""

func _entry(p, fam: String) -> Dictionary:
	var ab := _local_aabb(p)
	var fp: Dictionary = fams[fam]
	return {"qc": float(fp.q_crit), "ie": float(fp.ign_e), "qr": float(fp.q_rad), "bs": float(fp.burn_s), "dl": float(fp.douse_l),
		"nb": [], "gc": {}, "nb_k": randi() % NB_EVERY, "p": p, "fam": fam, "state": COLD, "heat": 0.0, "fuel": 1.0, "t0": 0.0, "wet_until": 0.0, "soak": 0.0, "ash_t": 0.0,
		"seed": 0, "ab": ab, "L": 0.5 * sqrt(maxf(ab.size.x * ab.size.z, 0.0004)), "rb": ab.size.length() * 0.5, "smoked": false}

## registry: every flammable prop + every relic torch (new props — a respawn, a test crate — are picked up as they appear)
func _scan() -> void:
	if Props._props.size() == _seen: return
	_seen = Props._props.size()
	for id in Props._props:
		if E.has(id) or torches.has(id): continue
		var p = Props._props[id]
		var fl = p.get_node_or_null("Fire")
		if fl != null and fl.get("light") != null: torches[id] = {"p": p, "fire": fl, "lit": true}; continue
		if _flammable(p):
			E[id] = _entry(p, family_of(p)); E[id].id = id
			p.tree_exiting.connect(_on_gone)                     # (freed/removed: the next tick looks — no per-tick sweep)
	for id in E.keys():
		if not Props._props.has(id) or not is_instance_valid(E[id].p): _forget(id)
	if statics.is_empty():
		for sn in get_tree().get_nodes_in_group("fire_static"): statics.append((sn as Node3D).global_position)
	_ids = E.keys()

## a prop's box in its own frame (primitive size, else its COLLIDERS, else its own meshes).
## DK-139 (Zeke 11-13 in VR: "the whole sky above that cube is burning", 4×4 m, ~8 m up at the water bar): this was built from
## EVERY MeshInstance3D under the prop — and the toy boat carries a liquid.gd hull whose pour STREAM is a top_level mesh that
## lives in WORLD space (only on a client: headless liquids build no looks). Merged in, the boat's "box" stretched out to it,
## so a CLIENT drew the boat's fire in the middle of nowhere (the server, without the mesh, burned it in the right place).
## What burns is the BODY: the box comes from its collision shapes now (the same on server + client by construction);
## meshes only as a fallback — never top_level ones, never empty ones. Guard: fire_box_audit() over every flammable prop.
static func _local_aabb(p) -> AABB:
	if p.get("model_path") == "" and (p.get("parts") as Array).is_empty():
		var s: Vector3 = p.size
		match str(p.shape_kind):
			"sphere": return AABB(-Vector3.ONE * s.x, Vector3.ONE * s.x * 2.0)
			"cylinder": return AABB(Vector3(-s.x, -s.y * 0.5, -s.x), Vector3(s.x * 2.0, s.y, s.x * 2.0))
			_: return AABB(-s * 0.5, s)
	var cb = collider_aabb(p)
	if cb != null: return cb
	var out := AABB(); var first := true
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.top_level or not _owned_by(p, mi): continue
		var mab: AABB = mi.mesh.get_aabb()
		if mab.size == Vector3.ZERO: continue
		var xf: Transform3D = p.global_transform.affine_inverse() * mi.global_transform
		var ab: AABB = xf * mab
		out = ab if first else out.merge(ab); first = false
	return out if not first else AABB(-Vector3.ONE * 0.1, Vector3.ONE * 0.2)

## (DK-139) a node under p that MOVES with p: no top_level node between them (a top_level child lives in world space)
static func _owned_by(p: Node, n: Node) -> bool:
	var q := n
	while q != null and q != p:
		if q is Node3D and (q as Node3D).top_level: return false
		q = q.get_parent()
	return q == p

## the union of p's own (enabled, not top_level) collision shapes, in p's frame — null when it has none
static func collider_aabb(p) -> Variant:
	var out := AABB(); var first := true
	for cs in p.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.shape == null or c.disabled or not _owned_by(p, c): continue
		if c.get_parent() != p: continue                          # p's OWN shapes only (not a child body's / an area's)
		var ab := _shape_aabb(c.shape)
		if ab.size == Vector3.ZERO: continue
		var xf: Transform3D = (p.global_transform.affine_inverse() * c.global_transform) if p.is_inside_tree() and c.is_inside_tree() else c.transform
		var w: AABB = xf * ab
		out = w if first else out.merge(w); first = false
	return null if first else out

static func _shape_aabb(sh: Shape3D) -> AABB:
	if sh is BoxShape3D: return AABB(-(sh as BoxShape3D).size * 0.5, (sh as BoxShape3D).size)
	if sh is SphereShape3D: var r: float = (sh as SphereShape3D).radius; return AABB(-Vector3.ONE * r, Vector3.ONE * r * 2.0)
	if sh is CylinderShape3D:
		var c := sh as CylinderShape3D; return AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
	if sh is CapsuleShape3D:
		var k := sh as CapsuleShape3D; return AABB(Vector3(-k.radius, -k.height * 0.5, -k.radius), Vector3(k.radius * 2.0, k.height, k.radius * 2.0))
	if sh is ConvexPolygonShape3D:
		var pts: PackedVector3Array = (sh as ConvexPolygonShape3D).points
		if pts.is_empty(): return AABB()
		var ab := AABB(pts[0], Vector3.ZERO)
		for v in pts: ab = ab.expand(v)
		return ab
	if sh is ConcavePolygonShape3D:
		var fs: PackedVector3Array = (sh as ConcavePolygonShape3D).get_faces()
		if fs.is_empty(): return AABB()
		var ab2 := AABB(fs[0], Vector3.ZERO)
		for v in fs: ab2 = ab2.expand(v)
		return ab2
	return sh.get_debug_mesh().get_aabb() if sh.get_debug_mesh() else AABB()

## (DK-139 guard) EVERY flammable prop: its fire box (where flames are drawn + heat comes from) must lie within its real
## collider's bounds (+ tol m) — a fire can never again be drawn metres away from what is burning. → offenders [{id, why}]
func fire_box_audit(tol := 0.05) -> Array:
	_scan()
	var bad := []
	for id in E:
		var e: Dictionary = E[id]
		if not is_instance_valid(e.p): continue
		var cb = collider_aabb(e.p)
		if cb == null: continue                                    # (no collider: primitive-sized — nothing to drift from)
		var fb: AABB = _local_aabb(e.p)
		var lo: Vector3 = fb.position - (cb as AABB).position; var hi: Vector3 = (cb as AABB).end - fb.end
		if minf(minf(lo.x, lo.y), lo.z) < -tol or minf(minf(hi.x, hi.y), hi.z) < -tol or not (e.ab as AABB).is_equal_approx(fb):
			bad.append({"id": id, "fire_box": [fb.position, fb.size], "collider": [(cb as AABB).position, (cb as AABB).size], "cached": [e.ab.position, e.ab.size]})
	return bad

## the closest point of entry e's box to world point x (its transform is cached per tick: _refresh)
static func _closest(e: Dictionary, x: Vector3) -> Vector3:
	var ab: AABB = e.ab
	return e.xf * (e.ixf * x).clamp(ab.position, ab.end)

## surface gap between two props' boxes (alternating projection: exact for touching/near boxes, ~mm otherwise)
static func gap(a: Dictionary, b: Dictionary) -> float:
	var pa: Vector3 = a.c
	var pb := _closest(b, pa)
	for i in 3:
		pa = _closest(a, pb); pb = _closest(b, pa)
	return pa.distance_to(pb)

static func _centre(e: Dictionary) -> Vector3:
	return e.p.global_transform * e.ab.get_center()

## cache an entry's pose for this tick (+ a version: pair gaps are recomputed only when one of the two moved)
static func _refresh(e: Dictionary) -> void:
	var xf: Transform3D = e.p.global_transform
	if e.has("xf") and xf.is_equal_approx(e.xf): return
	e.xf = xf; e.ixf = xf.affine_inverse(); e.c = xf * e.ab.get_center(); e.ver = int(e.get("ver", 0)) + 1
	e.top = e.c.y + absf(xf.basis.y.y) * e.ab.size.y * 0.5

## grows from half to full over GROW_S, fades in the last 15 % of its fuel
func _grow(e: Dictionary, t := -1.0) -> float:
	var g := clampf(0.5 + 0.5 * ((now() if t < 0.0 else t) - float(e.t0)) / GROW_S, 0.0, 1.0)
	return g * clampf(float(e.fuel) / 0.15, 0.2, 1.0)

## (fb8a-1118 §1 DRAW FROM FIRE SOURCES) every live flame a firebender can draw from, right now: lit relic torches' flames,
## wall torches / fire pits (group "fire_static"), test igniters, and every BURNING prop's centre. Clients know these too (the
## state rows), so the rig's draw and the server's check read the same list.
func flame_points() -> Array:
	var out: Array = []
	for tid in torches:
		var tr: Dictionary = torches[tid]
		if tr.lit and is_instance_valid(tr.p) and tr.p.visible and is_instance_valid(tr.fire): out.append((tr.fire as Node3D).global_position)
	for s2 in statics: out.append(s2)
	var t := now()
	for ig in igniters: if t <= float(ig.until): out.append(ig.at)
	for e in _burning.values():
		if not is_instance_valid(e.p): continue
		_refresh(e); out.append(e.c)
	return out

func is_burning(p) -> bool:
	var e = E.get(str(p.get("prop_id"))) if p != null else null
	return e != null and e.state == BURNING

# ---------------------------------------------------------------------------------------------------------------- the tick
func _physics_process(delta: float) -> void:
	if Net.online() and not Net.is_server: return              # a client: rows come from the server
	if Net.world == null and not Net.is_server: return
	_acc += delta
	if _acc < FIRE_DT: return
	_acc = minf(_acc - FIRE_DT, FIRE_DT)
	var t0 := Time.get_ticks_usec()
	_scan()
	_tick(FIRE_DT)
	tick_us = Time.get_ticks_usec() - t0; tick_us_max = maxi(tick_us_max, tick_us); tick_us_sum += tick_us; ticks += 1
	_PP.add("fire", tick_us)
	_flush()
	if _dbg and ticks % 20 == 0:                                  # IRIS_FIRE_LOG=1: a status line every 2 s (the server has no ctl socket)
		var tl := []
		for tid in torches:
			var fpp: Vector3 = torches[tid].fire.global_position; var best := ""; var bd := 99.0
			for id in E:
				if E[id].has("c") and (E[id].c as Vector3).distance_to(fpp) < bd: bd = (E[id].c as Vector3).distance_to(fpp); best = id
			tl.append("%s %s %s near %s %.2f (cell %s)" % [tid, "lit" if torches[tid].lit else "out", _v(fpp), best, bd, str(E[best].get("cell")) if best != "" else "-"])
		tl.append("hash %d cells, ids %d" % [_hash.size(), _ids.size()])
		print("[fire] status: %d flammable, %d burning, %d active, tick %d µs · %s" % [E.size(), _burning.size(), _active.size(), tick_us, ", ".join(tl)])

var _rr := 0                        ## round-robin: idle entries refresh their pose every IDLE_EVERY ticks
const IDLE_EVERY := 5
const CELL := 1.0                   ## 2D hash cell (x, z), m
var _pools: Array = []
var _ids: Array = []                ## E's keys (rebuilt by _scan) — the round-robin walks a fifth of them per tick
var _hash := {}                     ## Vector2i(x, z) cell → [entries] (persistent; an entry moves bucket when it moves)
var _burning := {}                  ## id → entry
var _ash := {}                      ## id → entry
var _active := {}                   ## id → entry: heating / smoking / wet / doused — needs a look every tick
var _prof := false
var _pt := {}

## every registered prop still alive? A size mismatch or an entry's prop that left the tree = look. (Event-driven: a test can
## free a prop without Props noticing — webglue's wooden sphere, 11-04 — and 8a64400's round-robin slice check missed it.)
var _gone := false
func _on_gone() -> void: _gone = true
func _dead_checked() -> bool:
	if Props._props.size() != _seen: _seen = -1; return false
	return not _gone

func _forget(id: String) -> void:
	var e = E.get(id)
	if e != null: _unplace(e)
	E.erase(id); _active.erase(id); _burning.erase(id); _ash.erase(id); _dirty.erase(id)
	_ids.erase(id)
	if fx: fx.forget(id)

## an entry's pose this tick + its bucket
func _place(e: Dictionary) -> void:
	_refresh(e)
	var k := Vector2i(floori(e.c.x / CELL), floori(e.c.z / CELL))
	if e.get("cell") == k: return
	if e.has("cell"):
		var ob = _hash.get(e.cell)
		if ob != null:
			ob.erase(e)
			if ob.is_empty(): _hash.erase(e.cell)
	e.cell = k
	var b = _hash.get(k)
	if b == null: _hash[k] = [e]
	else: b.append(e)

func _unplace(e: Dictionary) -> void:
	if not e.has("cell"): return
	var ob = _hash.get(e.cell)
	if ob != null:
		ob.erase(e)
		if ob.is_empty(): _hash.erase(e.cell)
	e.erase("cell")

const NB_EVERY := 5                 ## a burning prop re-finds its neighbours every NB_EVERY ticks (or when it moved)
var _tickn := 0

## the flammables within reach of burning entry s (from the hash) → s.nb
func _neighbours(s: Dictionary) -> void:
	var cs: Vector3 = s.c; var rs: float = s.rb
	var r := R_MAX + rs + 0.5                                     # (only the cells that box overlaps: 9–16, not a fixed 5×5)
	var out: Array = []
	for kx in range(floori((cs.x - r) / CELL), floori((cs.x + r) / CELL) + 1):
		for kz in range(floori((cs.z - r) / CELL), floori((cs.z + r) / CELL) + 1):
			var bucket = _hash.get(Vector2i(kx, kz))
			if bucket == null: continue
			for n in bucket:
				if n == s or n.state == ASH or n.state == BURNING: continue      # (a neighbour that is burning already needs no heat)
				if cs.distance_to(n.c) - rs - float(n.rb) > R_MAX + 0.3: continue
				out.append(n)
	s.nb = out; s.nb_ver = s.ver
	if s.gc.size() > out.size() * 2 + 8: s.gc = {}                  # (gaps to neighbours long gone)
	if not s.has("nb_k"): s.nb_k = randi() % NB_EVERY

func _tick(dt: float) -> void:
	if _prof: _pt.s = Time.get_ticks_usec()
	_tickn += 1
	var t := now()
	# a prop freed since the last look (a test sphere, a deleted build): forget it before anything reads it
	if not _dead_checked():
		_gone = false
		for id in E.keys():
			if not is_instance_valid(E[id].p) or not E[id].p.is_inside_tree(): _forget(id)
	# poses: a fifth of everyone (round-robin) + everything heating/burning
	_rr = (_rr + 1) % IDLE_EVERY
	for i in range(_rr, _ids.size(), IDLE_EVERY):
		var e = E.get(_ids[i])
		if e != null and e.state != ASH and e.p.visible: _place(e)
	for id in _active: _place(_active[id])
	for id in _burning:
		var be: Dictionary = _burning[id]
		if not be.has("cell") or ((_tickn + be.nb_k) % 2 == 0 and not be.p.sleeping and not (be.p.freeze and not be.p._has_net_target)): _place(be)
		# (every other tick; asleep, or frozen with no network playback = it hasn't moved — the round-robin still catches it)
	for id in _ash.keys():
		if t - float(_ash[id].ash_t) >= RESPAWN_S and _home_clear(_ash[id]): _respawn(id); _set_state(id, COLD)
	if _prof: _pt.a = Time.get_ticks_usec()
	var burning: Array = _burning.values()
	peak_burning = maxi(peak_burning, burning.size())
	var flux := {}                                               # id → kW/m²
	# burning props heat their neighbours (each source keeps its neighbour list for NB_EVERY ticks — or until it moves)
	for s in burning:
		if s.get("nb_ver", -1) != s.ver or (_tickn + s.nb_k) % NB_EVERY == 0: _neighbours(s)
		if s.nb.is_empty(): continue
		var cs: Vector3 = s.c; var q0: float = s.qr * _grow(s, t)
		var gcs: Dictionary = s.gc; var sv: int = s.ver
		var L2: float = s.L * s.L; var top: float = s.top
		for nb in s.nb:
			var n: Dictionary = nb
			if n.state == BURNING or n.state == ASH or not is_instance_valid(n.p) or not n.p.visible: continue
			var nid: String = n.id
			var gc = gcs.get(nid)                                # pair gap, cached on the source by the neighbour's id
			var d: float
			if gc != null and gc[0] == sv and gc[1] == n.ver: d = gc[2]
			else: d = gap(s, n); gcs[nid] = [sv, n.ver, d]
			if d > R_MAX: continue
			var q: float = q0 * L2 / (L2 + d * d)
			var cn: Vector3 = n.c
			var to: Vector3 = cn - cs
			if cn.y > top - 0.05 and to.normalized().y >= PLUME_COS: q *= PLUME_X     # above the fire: in its plume
			to.y = 0.0
			if to.length() > 0.01: q *= 1.0 + WIND_K * wind.dot(to.normalized())
			flux[nid] = minf(float(flux.get(nid, 0.0)) + minf(q, Q_FLAME), Q_FLAME)
	if _prof: _pt.b = Time.get_ticks_usec()
	# flame points: lit relic torches, wall torches, test igniters
	var flames: Array = []
	for tid in torches:
		var tr: Dictionary = torches[tid]
		if tr.lit and is_instance_valid(tr.p) and tr.p.visible: flames.append(tr.fire.global_position)
	for s2 in statics: flames.append(s2)                         # (cached positions: they never move)
	var fq := []                                                 # (fire5a) per flame point: [q in-flame, reach] — a jet burns hotter
	for i in flames.size(): fq.append(null)
	for i in range(igniters.size() - 1, -1, -1):
		if t > float(igniters[i].until): igniters.remove_at(i); continue
		flames.append(igniters[i].at)
		fq.append([float(igniters[i].get("q", Q_FLAME)), float(igniters[i].get("r", TORCH_R))])
	for fi in flames.size():
		var fp: Vector3 = flames[fi]
		var qf: float = Q_FLAME if fq[fi] == null else float(fq[fi][0])
		var rf: float = TORCH_R if fq[fi] == null else float(fq[fi][1])
		var kx := floori(fp.x / CELL); var kz := floori(fp.z / CELL)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var bucket = _hash.get(Vector2i(kx + dx, kz + dz))
				if bucket == null: continue
				for n in bucket:
					if n.state == BURNING or n.state == ASH: continue
					if (n.c as Vector3).distance_to(fp) - float(n.rb) > maxf(TORCH_PLUME, rf) + 0.3: continue
					_place(n)                                    # (an idle one: its pose may be up to IDLE_EVERY ticks old)
					var cp := _closest(n, fp); var d: float = cp.distance_to(fp)
					var q := 0.0
					if d <= rf: q = qf
					elif cp.y > fp.y and cp.y - fp.y <= TORCH_PLUME and (cp - fp).normalized().y >= PLUME_COS: q = Q_FLAME * 0.7
					if q > 0.0: flux[n.id] = maxf(float(flux.get(n.id, 0.0)), q)
	if _prof: _pt.c = Time.get_ticks_usec()
	# what is heated, heating or wet: heat up, smoke, catch — or cool, dry
	for id in flux: if not _active.has(id) and E.has(id): _active[id] = E[id]
	var n_burn := burning.size()
	for id in _active.keys():
		var e: Dictionary = E[id]
		var st: int = e.state
		if st == BURNING or st == ASH: _active.erase(id); continue
		var q: float = flux.get(id, 0.0)
		var fp: Dictionary = fams[e.fam]
		if st == OUT_WET:
			if t < float(e.wet_until): e.heat = 0.0; continue
			e.soak = 0.0; _set_state(id, COLD); st = COLD
		if q > 0.0 and _submerged(e): e.heat = 0.0; e.soak = float(fp.douse_l); continue
		if t < float(e.get("fresh_until", 0.0)): e.heat = 0.0; _active.erase(id); continue
		if e.soak > 0.0:                                         # water has to boil off first
			e.soak = maxf(0.0, float(e.soak) - q * DRY_K * dt); e.heat = maxf(0.0, float(e.heat) - COOL_K * dt); continue
		if q > float(fp.q_crit): e.heat = float(e.heat) + (q - float(fp.q_crit)) * dt / float(fp.ign_e)
		else: e.heat = maxf(0.0, float(e.heat) - COOL_K * dt)
		if e.heat >= 1.0:
			if n_burn >= max_burning: e.heat = 0.99; continue      # the cap: it waits
			_ignite(id); n_burn += 1; continue
		elif e.heat >= SMOKE_AT and st == COLD: _set_state(id, SMOKING)
		elif e.heat < SMOKE_AT * 0.5 and st == SMOKING: _set_state(id, COLD)
		if e.state == COLD and e.heat == 0.0 and e.soak == 0.0 and q == 0.0: _active.erase(id)   # idle again
	if _prof: _pt.d = Time.get_ticks_usec()
	# burning: fuel runs down; under water ⇒ out
	var check_wet := _tickn % 3 == 0                             # (a dunk is noticed within 0.3 s)
	for s in burning:
		var id: String = s.id
		if check_wet and _submerged(s): _extinguish(id); continue
		if s.soak >= s.dl: _extinguish(id); continue
		s.fuel = s.fuel - dt / s.bs
		if s.fuel <= 0.0:
			s.fuel = 0.0; s.ash_t = t; _crumble(id); _set_state(id, ASH)
	# relic torches: a dunked flame goes out, an unlit one touching any fire relights
	for tid in torches:
		var tr: Dictionary = torches[tid]
		if not is_instance_valid(tr.p): continue
		var fp3: Vector3 = tr.fire.global_position
		if tr.lit:
			if _wet_at(fp3): _torch_set(tid, false)
		else:
			var lit := false
			for s in burning: if _closest(s, fp3).distance_to(fp3) <= TORCH_R: lit = true; break
			if not lit:
				for fp in flames: if fp != fp3 and fp.distance_to(fp3) <= TORCH_R * 1.5: lit = true; break
			if lit: _torch_set(tid, true)
	if _prof: _pt.e = Time.get_ticks_usec()

## under a pool's surface? (pools cached; a quick distance reject first — Water.surface_at walks the group)
func _wet_at(x: Vector3) -> bool:
	if _pools.is_empty(): _pools = get_tree().get_nodes_in_group("water_body")
	for b in _pools:
		if not is_instance_valid(b): _pools.clear(); return false
		var bp: Vector3 = b.global_position
		if absf(x.x - bp.x) > 4.0 or absf(x.z - bp.z) > 4.0: continue
		var ws := Water.surface_at(x)
		return not is_nan(ws) and x.y < ws
	return false

func _submerged(e: Dictionary) -> bool:
	return _wet_at(e.c if e.has("c") else _centre(e))

# ----------------------------------------------------------------------------------------------------------- state changes
func _set_state(id: String, st: int) -> void:
	var e: Dictionary = E[id]
	e.state = st
	if st == BURNING: _burning[id] = e
	else: _burning.erase(id)
	if st == ASH: _ash[id] = e; _unplace(e)
	else: _ash.erase(id)
	if st == SMOKING or st == OUT_WET: _active[id] = e
	events.append([snappedf(now(), 0.01), id, NAMES[st], Time.get_unix_time_from_system()])     # (+ wall clock: MP latency, F6)
	if Net.is_server and st != SMOKING: print("[fire] %s %s @%.3f" % [id, NAMES[st], Time.get_unix_time_from_system()])
	if events.size() > 400: events.pop_front()
	if Net.online() and Net.is_server: _dirty[id] = true
	if fx: fx.on_state(id, e)

func _ignite(id: String) -> void:
	var e: Dictionary = E[id]
	e.t0 = now(); e.heat = 0.0; e.soak = 0.0; e.seed = randi() & 0xffff
	_set_state(id, BURNING)

func _extinguish(id: String) -> void:
	var e: Dictionary = E[id]
	e.wet_until = now() + WET_S; e.heat = 0.0; e.out_l = float(e.soak)     # (tests: the litres that put it out)
	_set_state(id, OUT_WET)

func _torch_set(tid: String, lit: bool) -> void:
	var tr: Dictionary = torches[tid]
	var was: bool = tr.lit
	tr.lit = lit
	tr.fire.visible = lit
	events.append([snappedf(now(), 0.01), tid, "lit" if lit else "unlit", Time.get_unix_time_from_system()])
	if Net.online() and Net.is_server: _tdirty[tid] = true
	if fx: fx.on_torch(tid, lit, was)

# ---------------------------------------------------------------- MAGIC IGNITION (fire-1112, list: VR-241)
## The fire POWER's combustion adapter (spec: "even the normal fireball should ignite combustible objects essentially
## immediately, stronger than an ordinary torch … route this through the existing combustion system so material eligibility
## and subsequent fire spread still apply"). SERVER / offline only. Every FLAMMABLE prop (same eligibility as everything
## else: _flammable) whose SURFACE is within r of `at`, and that `at` can SEE (a WORLD-layer ray to its closest point —
## intact walls block it, spec "cover"), goes straight to BURNING; from there the normal heat-flux spread takes over. Not:
## ASH (gone), OUT_WET still wet (a doused crate stays out), already burning. Relic torches in reach relight.
## Returns the ids it lit (each once — calling it again for the same burst lights nothing new).
var magic_lit := 0                 ## (tests) props lit by the power
## max_t > 0 (fire5a, a burst): cover counts only if it is THICKER than max_t along the ray (blast_sees) — a table leg passes.
func magic_ignite(at: Vector3, r: float, max_t := 0.0) -> Array:
	if Net.online() and not Net.is_server: return []
	if not at.is_finite() or r <= 0.0: return []
	_scan()
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null
	var lit: Array = []
	var t := now()
	for id in E:
		var e: Dictionary = E[id]
		if e.state == BURNING or e.state == ASH or not is_instance_valid(e.p) or not e.p.visible: continue
		if e.state == OUT_WET and t < float(e.wet_until): continue
		_refresh(e)
		var cp := _closest(e, at)
		if cp.distance_to(at) > r: continue
		if space != null and not (blast_sees(space, at, cp, max_t) if max_t > 0.0 else _sees(space, at, cp)): continue
		_ignite(id); lit.append(id)
	for tid in torches:
		var tr: Dictionary = torches[tid]
		if tr.lit or not is_instance_valid(tr.p): continue
		var tp: Vector3 = (tr.fire as Node3D).global_position
		if tp.distance_to(at) <= r and (space == null or (blast_sees(space, at, tp, max_t) if max_t > 0.0 else _sees(space, at, tp))): _torch_set(tid, true); lit.append(tid)
	magic_lit += lit.size()
	return lit

## nothing of the STATIC world (layer 1: walls, floors, set pieces) between a and b — players' server capsules never block it
## (Layers.world_ray, mp6c-1114). exclude = more bodies (RIDs) that can't block it — the OWNER's body for a flame held in his own
## hand (fix6c; with world_ray his capsule is already transparent, the exclude stays for any non-capsule body of his)
static func _sees(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude := []) -> bool:
	if a.distance_to(b) < 0.02: return true
	var ex: Array[RID] = []
	for r in exclude: ex.append(r)
	var h := Layers.world_ray(space, a, b, Layers.WORLD, ex)     # (mp6c-1114) players' server capsules aren't walls · (fix6c) + the owner's exclude
	return h.is_empty() or (h.position as Vector3).distance_to(b) < 0.03

## fire5a (Zeke 11-13 14:00, "blast goes through thin things, not thick ones"): how much SOLID static world (layer 1) lies
## between a and b, along the ray (m, summed over every occluder, stops counting past cap). Per occluder: the forward ray
## finds where it ENTERS; a reverse ray from cap further on (hit_from_inside) finds where it EXITS — starting inside the solid
## (thicker than what is left of cap) reports a hit AT its start ⇒ the full cap. Works for boxes, cylinders, convex + trimesh.
static func cover_thickness(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, cap: float, mask := 1) -> float:
	var total := 0.0
	var p := a
	var dir := b - a
	var L := dir.length()
	if L < 0.02: return 0.0
	dir /= L
	for _i in 8:                                                     # at most 8 occluders between (then: it's solid)
		var left := b.distance_to(p)
		if left < 0.02: break
		var h := Layers.world_ray(space, p, b, mask)                # (mp6c-1114) a player's server capsule is not COVER
		if h.is_empty() or (h.position as Vector3).distance_to(b) < 0.03: break
		var hin: Vector3 = h.position
		var hrid: RID = h.rid
		var room := minf(cap - total + 0.01, b.distance_to(hin))       # look no further than what could still pass
		var far: Vector3 = hin + dir * room
		var t := room
		var st := PhysicsServer3D.body_get_shape(hrid, int(h.shape)) if int(h.shape) >= 0 else RID()
		var concave: bool = st.is_valid() and PhysicsServer3D.shape_get_type(st) in [PhysicsServer3D.SHAPE_CONCAVE_POLYGON, PhysicsServer3D.SHAPE_HEIGHTMAP]
		# a reverse ray from `far` back to the entry (hit_from_inside): STARTING inside a convex solid reports a hit AT its start ⇒
		# thicker than room; else the first face it meets of THIS body is its exit (other bodies on the way back are skipped).
		# A TRIMESH has no inside and its back faces don't collide: inside a closed one the reverse ray meets NOTHING ⇒ thick
		# (an open single-sided trimesh sheet reads as thick too — conservative; thin set pieces are boxes)
		var ex: Array[RID] = []
		for _k in 6:
			var r := PhysicsRayQueryParameters3D.create(far, hin, mask); r.hit_from_inside = true; r.exclude = ex
			var e := space.intersect_ray(r)
			if e.is_empty(): t = room if concave else 0.0; break
			if e.rid != hrid: ex.append(e.rid); continue
			var hout: Vector3 = e.position
			t = room if hout.distance_to(far) < 0.001 else hin.distance_to(hout)
			break
		total += t
		if total > cap: return total
		p = hin + dir * (t + 0.005)
	return total

## the blast / heat of a burst reaches b from a: nothing static THICKER than max_t in between (thin legs + sheets pass)
static func blast_sees(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, max_t: float) -> bool:
	if space == null: return true
	return cover_thickness(space, a, b, max_t) <= max_t

## burnt out: it crumbles (hidden, no collision, can't be grabbed) — Breaks' broken look, our own meta
func _crumble(id: String) -> void:
	var p = E[id].p
	if p.is_picked_up(): p.drop()
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("release_prop"): pl.release_prop(p)
	p.visible = false
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	p.freeze = true; p.collision_layer = 0; p.collision_mask = 0; p.enabled = false
	p.set_meta("broken", true); p.set_meta("ash", true)
	print("[fire] %s burnt out" % id)

## (props-1105) nothing burning within reach of where this ash will come back (its home; a pinned test prop: where it is)
func _home_clear(e: Dictionary) -> bool:
	if _burning.is_empty() or not is_instance_valid(e.p): return true
	var p = e.p
	var at: Vector3
	if p.has_meta("fire_pin"): at = p.global_transform * e.ab.get_center()
	else:
		var h = p.get_meta("home")
		at = (h * e.ab.get_center()) if h is Transform3D else (p.global_transform * e.ab.get_center())
	for id in _burning:
		var s: Dictionary = _burning[id]
		if not s.has("c"): _refresh(s)
		if (s.c as Vector3).distance_to(at) - float(s.rb) - float(e.rb) <= R_MAX: return false
	return true

func _respawn(id: String) -> void:
	var e: Dictionary = E[id]; var p = e.p
	e.fuel = 1.0; e.heat = 0.0; e.soak = 0.0; e.t0 = 0.0
	e.fresh_until = now() + FRESH_S        # (a crate back from ashes next to one still burning would catch again — forever)
	if not is_instance_valid(p): return
	p.remove_meta("ash"); p.set_meta("broken", false)
	if p.has_meta("fire_pin"):                                   # (a test pin) stays pinned where it was
		p.visible = true; p.collision_layer = p.original_collision_layer; p.collision_mask = p.original_collision_mask; p.enabled = true; return
	p.net_reset(p.get_meta("home"))
	p.visible = true; p.collision_layer = p.original_collision_layer; p.collision_mask = p.original_collision_mask; p.enabled = true
	if not Net.online() or Net.is_server:
		Props._apply_owner(p, 1)
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
	else:
		p.freeze = true

# ------------------------------------------------------------------------------------------------------- water + douses
var _douse_pend := {}              ## client: target id → litres not sent yet
var _douse_t := 0.0
var _douse_rx := {}                ## server: "peer|id" → [litres budget, last s]
const DOUSE_LPS := 2.5             ## a pour can't deliver more than this (liquid.gd caps a stream at 2 L/s)

## a stream I simulate (liquid.gd, is_mine) lands on prop p: dv litres
func douse_local(p, litres: float) -> void:
	if p == null or litres <= 0.0: return
	var id := str(p.get("prop_id"))
	if not E.has(id): return
	if Net.online() and not Net.is_server:
		if E[id].state != BURNING and E[id].state != SMOKING: return
		_douse_pend[id] = float(_douse_pend.get(id, 0.0)) + litres; return
	_douse(id, litres)

func _douse(id: String, litres: float) -> void:
	var e: Dictionary = E[id]
	if e.state == ASH: return
	e.soak = float(e.soak) + litres
	_active[id] = e
	if e.state == BURNING and e.soak >= float(fams[e.fam].douse_l): _extinguish(id)
	elif e.state != BURNING: e.heat = 0.0
	if e.state == SMOKING: _set_state(id, COLD)

## (6C water W6, Zeke Q12 "water by prop size + burning area — a cardboard box = 1 shot, not every prop") the water POWER
## (a shot, a dump, a jet, ice) reaching prop p: u shot-units from src (the same src counts once). A BURNING prop takes what
## it still needs — Wp.prop_need_u(its family, its surface, how grown the fire is) within Wp.PROP_WINDOW_S — and goes
## OUT_WET once the window holds that much. The rest of the water goes on (the caller splashes it). A smoking / heating prop
## is only cooled (like a pour; nothing used). SERVER only (offline: me). → u used.
func power_water(p, u: float, src: String) -> float:
	if Net.online() and not Net.is_server: return 0.0
	if p == null or not is_instance_valid(p) or not is_finite(u) or u <= 0.0: return 0.0
	var id := str(p.get("prop_id"))
	if not E.has(id): return 0.0
	var e: Dictionary = E[id]
	if e.state != BURNING:
		if e.state == SMOKING or float(e.heat) > 0.0: _douse(id, minf(u, float(e.dl)))
		return 0.0
	var need := need_u(id)
	if not e.has("pw"): e.pw = []
	var t := now()
	var take := Wp.ext_take(e.pw, t, need, u, Wp.PROP_WINDOW_S)
	if take <= Wp.EPS or not Wp.ext_add(e.pw, t, take, src): return 0.0
	if Wp.ext_sum(e.pw, t, Wp.PROP_WINDOW_S) >= need - Wp.EPS:
		e.soak = maxf(float(e.soak), float(e.dl)); e.pw = []; e.out_u = need
		_extinguish(id)
	return take

## the water (u) burning prop id needs right now (0 = not burning) — Q12: its size + how much of it is burning
func need_u(id: String) -> float:
	var e: Dictionary = E.get(id, {})
	if e.is_empty() or e.state != BURNING: return 0.0
	return Wp.prop_need_u(float(e.dl), Wp.box_surface((e.ab as AABB).size), _grow(e))

func _process(delta: float) -> void:
	if _douse_pend.is_empty() or not Net.online() or Net.is_server: return
	_douse_t += delta
	if _douse_t < FIRE_DT: return
	_douse_t = 0.0
	var rows := []
	for id in _douse_pend: rows.append([id, snappedf(float(_douse_pend[id]), 0.0001)])
	_douse_pend.clear()
	_douse_up.rpc_id(1, rows)

@rpc("any_peer", "unreliable_ordered")
func _douse_up(rows: Array) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if _dbg: print("[fire] douse_up from %d: %s" % [who, str(rows)])
	if not Net.names.has(who) or not Net._rate_ok(who, "water") or rows.size() > 8: return
	for r in rows:
		if not (r is Array) or r.size() < 2: continue
		var id := str(r[0]); var l := float(r[1])
		if not E.has(id) or not is_finite(l) or l <= 0.0: continue
		# reach: the pourer's head or a hand is near the thing (Props' grab rule — a pour lands ≤ ~1.5 m from the glass)
		if not Props.near_enough(who, E[id].p): continue
		var k := "%d|%s" % [who, id]; var t := now()
		var b: Array = _douse_rx.get(k, [0.3, t])
		b[0] = minf(float(b[0]) + (t - float(b[1])) * DOUSE_LPS, 0.6); b[1] = t
		var ok := minf(l, float(b[0])); b[0] = float(b[0]) - ok; _douse_rx[k] = b
		if ok > 0.0: _douse(id, ok)

# ----------------------------------------------------------------------------------------------------------- the network
func _row(id: String) -> Array:
	var e: Dictionary = E[id]
	var age := now() - float(e.t0) if e.state == BURNING else (now() - float(e.ash_t) if e.state == ASH else 0.0)
	return [id, int(e.state), snappedf(age, 0.01), int(clampf(float(e.fuel), 0.0, 1.0) * 255.0), int(e.seed)]

func _flush() -> void:
	if _dirty.is_empty() and _tdirty.is_empty(): return
	var rows := []
	for id in _dirty: if E.has(id): rows.append(_row(id))
	for tid in _tdirty: rows.append([tid, 10 if torches[tid].lit else 11, 0.0, 0, 0])   # torch rows: 10 lit, 11 out
	_dirty.clear(); _tdirty.clear()
	sent_rows += rows.size(); sent_bytes += var_to_bytes(rows).size() * maxi(Net.names.size(), 1)
	_fire_down.rpc(rows)

@rpc("authority", "reliable")
func _fire_down(rows: Array) -> void:
	_scan()
	rx_bytes += var_to_bytes(rows).size()
	for r in rows:
		if not (r is Array) or r.size() < 5: continue
		var id := str(r[0]); var st := int(r[1])
		rx_rows += 1
		if st >= 10:
			if torches.has(id): _torch_set(id, st == 10)
			continue
		if not E.has(id): continue
		var e: Dictionary = E[id]; var was: int = e.state
		e.fuel = float(r[3]) / 255.0; e.seed = int(r[4]); e.fuel_t = now()        # (fire_fx extrapolates the fuel from here)
		if st == BURNING: e.t0 = now() - float(r[2])
		if st == ASH:
			e.ash_t = now() - float(r[2])
			if was != ASH: _crumble(id)
		if st == COLD and was == ASH: _respawn(id)
		if st == OUT_WET: e.wet_until = now() + WET_S
		if st != was or st == BURNING: _set_state(id, st)

## a late joiner: every fire that isn't cold (and every torch that's out)
func send_all_to(peer: int) -> void:
	var rows := []
	for id in E: if E[id].state != COLD: rows.append(_row(id))
	for tid in torches: if not torches[tid].lit: rows.append([tid, 11, 0.0, 0, 0])
	if not rows.is_empty(): _fire_down.rpc_id(peer, rows)

# ----------------------------------------------------------------------------------------------------------- tests + me
## {"cmd":"fire"} on the control socket: every non-cold thing + the counters (+ "all": every flammable)
func state(all := false) -> Dictionary:
	_scan()
	var props := {}
	var counts := {}
	for id in E:
		var e: Dictionary = E[id]
		if not is_instance_valid(e.p): continue
		counts[NAMES[e.state]] = int(counts.get(NAMES[e.state], 0)) + 1
		if all or e.state != COLD or float(e.heat) > 0.0:
			props[id] = {"fam": e.fam, "state": NAMES[e.state], "heat": snappedf(float(e.heat), 0.001), "fuel": snappedf(float(e.fuel), 0.001),
				"soak": snappedf(float(e.soak), 0.001), "out_l": snappedf(float(e.get("out_l", 0.0)), 0.001), "age": snappedf(now() - float(e.t0), 0.01) if e.state == BURNING else 0.0,
				"at": _v(_centre(e)), "visible": e.p.visible}
	var tor := {}
	for tid in torches: tor[tid] = {"lit": torches[tid].lit, "flame": _v(torches[tid].fire.global_position), "at": _v(torches[tid].p.global_position)}
	var pools := []
	for b in get_tree().get_nodes_in_group("water_body"): pools.append({"at": _v(b.global_position), "surface": snappedf(b.surface_y(), 0.001)})
	return {"props": props, "counts": counts, "torches": tor, "statics": statics.size(), "pools": pools, "flammable": E.size(),
		"burning": counts.get("burning", 0), "peak_burning": peak_burning, "max_burning": max_burning,
		"tick_us": tick_us, "tick_us_max": tick_us_max, "tick_us_avg": (tick_us_sum / ticks) if ticks > 0 else 0, "ticks": ticks,
		"sent_rows": sent_rows, "sent_bytes": sent_bytes, "rx_rows": rx_rows, "rx_bytes": rx_bytes, "log": events.slice(-250), "now": snappedf(now(), 0.01),
		"fx": fx.state() if fx else {}}

## test ops (OFFLINE / the server's own tests only — rig_iris.gd refuses them on a client)
func test_op(r: Dictionary) -> Dictionary:
	_scan()
	var op := str(r.get("op", ""))
	var id := str(r.get("prop", ""))
	match op:
		"ignite":
			if not E.has(id): return {"ok": false, "error": "not flammable: " + id}
			_ignite(id); return {"ok": true}
		"douse":
			if not E.has(id): return {"ok": false}
			_douse(id, float(r.get("l", 0.3))); return {"ok": true, "state": NAMES[E[id].state]}
		"igniter":                                               # a bare flame point for N seconds
			igniters.append({"at": _vec(r.get("at")), "until": now() + float(r.get("secs", 10.0))}); return {"ok": true}
		"pin":                                                   # hold a prop still at a pose (a frozen stand-in for a hand)
			var p = Props._props.get(id)
			if p == null: return {"ok": false}
			var rl = Net.world.get_node_or_null("Relics") if Net.world else null
			if rl:
				for s in rl.sockets.values():
					if s.seated == p: s._undock(p, true)
			p.docked = false; p.set_meta("fire_pin", true); p.fixed = true; p.freeze = true
			if r.has("rot"): var e3 := _vec(r.rot); p.global_basis = Basis.from_euler(Vector3(deg_to_rad(e3.x), deg_to_rad(e3.y), deg_to_rad(e3.z)))
			if r.has("at"): p.global_position = _vec(r.at)
			if r.has("flame_at") and torches.has(id):                 # put a TORCH's flame point here
				p.global_position += _vec(r.flame_at) - torches[id].fire.global_position
			p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			if E.has(id): E[id].ab = _local_aabb(p); E[id].erase("xf"); _place(E[id])
			return {"ok": true, "at": _v(p.global_position)}
		"unpin":
			var p = Props._props.get(id)
			if p == null: return {"ok": false}
			p.remove_meta("fire_pin"); p.fixed = false; p.freeze = false; p.sleeping = false
			return {"ok": true}
		"reset":                                                 # everything cold, whole, fuelled; torches lit; counters zeroed
			for k in E:
				var e: Dictionary = E[k]
				if e.state == ASH: _respawn(k)
				e.heat = 0.0; e.fuel = 1.0; e.soak = 0.0; e.wet_until = 0.0; e.fresh_until = 0.0
				if e.state != COLD: _set_state(k, COLD)
			for tid in torches: if not torches[tid].lit: _torch_set(tid, true)
			_active.clear()
			for k in E: E[k].gc = {}
			igniters.clear(); max_burning = int(r.get("max_burning", 24)); peak_burning = 0
			tick_us_max = 0; tick_us_sum = 0; ticks = 0; sent_rows = 0; sent_bytes = 0; rx_rows = 0; rx_bytes = 0; events.clear()
			return {"ok": true}
		"prof":                                                  # (dev) where a tick's time goes
			var out := {}
			var t0 := Time.get_ticks_usec()
			for k in E: _centre(E[k])
			out["centres"] = Time.get_ticks_usec() - t0; t0 = Time.get_ticks_usec()
			for k in E: _submerged(E[k])
			out["submerged"] = Time.get_ticks_usec() - t0; t0 = Time.get_ticks_usec()
			_scan()
			out["scan"] = Time.get_ticks_usec() - t0; t0 = Time.get_ticks_usec()
			_prof = true; _tick(0.0); _prof = false
			out["tick"] = Time.get_ticks_usec() - t0
			out["sections"] = [_pt.a - _pt.s, _pt.b - _pt.a, _pt.c - _pt.b, _pt.d - _pt.c, _pt.e - _pt.d]
			return {"ok": true, "prof": out, "n": E.size()}
		"pburst":                                                # (fix5a-1113, Zeke 12:35 "only the first fire one" hitched) ONE fire-power
			var fc = Net.powers.fire if Net.get("powers") and Net.powers.get("fire") else null   # burst as a client sees it: the
			if fc == null: return {"ok": false, "error": "no FireCasts"}                       # look (glow + flipbook + sparks +
			var pat := _vec(r.get("at")); var ptier := int(r.get("tier", 1))                    # the light pool's swell) + the
			fc._burst_look(pat, ptier, true)                                                   # ignition round it — minus the
			var plit := magic_ignite(pat, float(r.get("r", 1.5)))                              # ball's flight (fxwarm.py A/B)
			return {"ok": true, "lit": plit.size(), "warm": FxWarm.describe()}
		"fx_stats":                                              # (a screen) zero the frame stats → fire state's fx
			if fx: fx.stats_reset()
			return {"ok": fx != null}
		"flicker":                                               # Settings ▸ Comfort ▸ Fire flicker (tests: not saved)
			Settings.override("comfort", "fire_flicker", bool(r.get("on", true))); return {"ok": true}
		"lights":                                                # (tests) the light pool on/off — the compile A/B
			if fx: fx.lights_off = not bool(r.get("on", true))
			return {"ok": fx != null}
		"smoke":                                                 # (tests) hide/show every fire's smoke — the plume A/B
			if fx: fx.set_smoke_visible(bool(r.get("on", true)))
			return {"ok": fx != null}
		"energy":                                                # (tests) pool light 0's energy ÷ base, last N frames
			return {"ok": fx != null, "log": fx.energy_log_read(int(r.get("n", 900))) if fx else []}
		"torch":                                                 # set a relic torch lit/out
			if not torches.has(id): return {"ok": false}
			_torch_set(id, bool(r.get("lit", true))); return {"ok": true}
		"box_audit":                                             # (DK-139) every flammable prop's fire box vs its collider
			var bad := fire_box_audit(float(r.get("tol", 0.05)))
			return {"ok": bad.is_empty(), "n": E.size(), "bad": bad}
		"crates":                                                # N extra wooden test crates in a row (fire_tc_K)
			var n := int(r.get("n", 10)); var at := _vec(r.get("at")); var step := _vec(r.get("step", [0.42, 0, 0]))
			var made := []
			var host: Node = Net.world if Net.world else get_tree().root
			for k in n:
				var cid := str(r.get("prefix", "fire_tc_")) + str(k)
				if Props._props.has(cid): made.append(cid); continue
				var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
				p.prop_id = cid; p.shape_kind = "box"; p.material_name = str(r.get("mat", "wood")); p.size = Vector3.ONE * float(r.get("size", 0.42))
				p.color = Color(0.55, 0.4, 0.25); p.hollow = 0.3; p.position = at + step * k
				host.add_child(p); Props.register(p); made.append(cid)
			return {"ok": true, "made": made}
	return {"ok": false, "error": "ops: ignite douse igniter pin unpin reset torch crates box_audit"}

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

static func _vec(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() >= 3 else Vector3.ZERO
