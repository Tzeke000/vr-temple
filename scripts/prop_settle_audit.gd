extends Node
## THE PROP-SETTLE AUDIT (propguard-1112, Zeke 11-12: "no object ever is bouncing on a knife edge"). Run through Net's self test:
## an offline desktop client, the whole world built: --nettest=propsettle [--propguard=off] [--ps-settle=S] [--ps-trials=N]
## Prints "[propsettle] PASS|FAIL <check> …", "[propsettle] OFF <what> <id> at (x,y,z) — detail" (one per offender) and
## "[propsettle] info …" (harness propsettle.py).
## For EVERY dynamic body the world creates (props.gd's recorder captures each RigidBody3D's pose + overlaps the moment it enters
## the tree, before any physics step):
##   PS1 SPAWN CLEAR   nothing spawned inside a solid (shapes shrunk 6 mm, so flush contact is fine): at its spawn pose, vs what
##                     was there then AND vs the static world now (a static built AFTER it); + every Props.register move the
##                     runtime guard made (PropGuard.events — a world placement that needs fixing at its source)
##   PS2 NOT KICKED    after settling it is within 5 cm / 5° of where it was spawned (a depenetration kick or a fall moves it)
##   PS3 AT REST       still (v < 5 cm/s, ω < 0.2 rad/s) on something: not falling, not below the world
##   PS4 TIP MARGIN    its centre of mass sits ≥ TIP_MIN_DEG inside its resting support polygon (round bodies roll by design: info)
## and for every distinct MODEL (each unique collider set + mass + centre of mass in the world, and every data/furniture.json row):
##   PS5 DROP TEST     SET DOWN on the world's stone floor TRIALS× (24) with a random yaw, ±6° tilt and 0.5–5 cm of fall it settles back on its base
##                     (designed up within 8°) in ≥ 7/8 of them (a knife edge falls ~half), and its tip margin on clean floor ≥ TIP_MIN_DEG
##                     (pgmat-1113) the floor is TAGGED stone here (f .75, b .34 — the real temple floor; before DK-96 the bare drop floor
##                     had no material = f 1, b 0, and materials' Surfaces.tag_late then silently made it stone). Falls are judged
##                     on a SET-DOWN (< 5 cm ⇒ < 1 m/s, under Jolt's bounce threshold): the base geometry, which is the knife-edge
##                     question. A 5–10 cm DROP rebounds with the material's full e (glass 0.85 on stone) and is reported on an
##                     "info drop 5–10 cm" line per model — that is a restitution question (registry), not a base-geometry one.
## Bodies on a joint (doors, pendulums, chains, cranes) and frozen/kinematic ones are only checked by PS1.
## FLAT-BASED ONLY (Zeke 11-12: "round things rolling/tipping is fine — FLAT-based things tipping is the problem"): PS2/PS4/PS5/PS6
## judge only bodies whose collider stands on a real contact polygon at their designed pose (PropGuard.base_kind — geometry, not
## names, and not the tip angle, so a too-narrow flat base is still judged). Round/irregular bodies are listed on an
## "info not-flat" line each (PS1 + PS3 still apply to them). A body with meta "propsettle_exempt" (an explicit, commented ruling
## at its spawn — the arrow bin) is skipped by every check but PS8 (never resting INSIDE a static) and listed on an "info exempt" line.
const PG := preload("res://scripts/prop_guard.gd")
const Furn := preload("res://scripts/furniture.gd")
const TIP_MIN_DEG := 5.0
const EXEMPT_DEPTH := 0.01      ## (fix6alive-1115, PS8) m — an exempt body deeper than this inside a STATIC is embedded, ruling or not
const KICK_M := 0.05
const KICK_DEG := 5.0
const DROP_AT := Vector3(5000, 4000, 5000)
const DROP_LAYER := 1 << 30
const NUDGE_DEG := 5.0
var net
var fails := {}            ## check -> [lines]
var counts := {}

func _off(check: String, what: String, id: String, at: Vector3, detail: String) -> void:
	var l := "%s %s at (%.2f, %.2f, %.2f) — %s" % [what, id, at.x, at.y, at.z, detail]
	print("[propsettle] OFF %s %s" % [check, l])
	if not fails.has(check): fails[check] = []
	fails[check].append(id)

func _id(b: Node) -> String:
	var pid = b.get("prop_id")
	if pid != null and str(pid) != "": return str(pid)
	return str(b.get_path()).replace("/root/", "")

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	var settle := float(Net.arg("ps-settle")) if Net.arg("ps-settle") != "" else 8.0
	var trials := int(Net.arg("ps-trials")) if Net.arg("ps-trials") != "" else 24
	if w.has_method("until_fully_built"): await w.until_fully_built(120.0)
	var pl = w.player
	if pl and pl is Node3D:
		pl.set_physics_process(false)
		(pl as Node3D).global_position = Vector3(0, 3000, 0)   # tp-guard: test (--nettest)
	print("[propsettle] info world built; guard %s; %d bodies recorded at spawn; %d guard moves; settling %.0f s" % ["OFF (report only)" if PG.off else "ON", PG.spawned.size(), PG.events.size(), settle])
	for i in int(settle * Engine.physics_ticks_per_second): await get_tree().physics_frame
	# ── the bodies ──
	var jointed := {}
	for j in _all(get_tree().root, "Joint3D"):
		for np in [j.node_a, j.node_b]:
			var o = j.get_node_or_null(np) if np != NodePath("") else null
			if o: jointed[o.get_instance_id()] = true
	for x in _all(get_tree().root, "Node3D"):             # ropes (rope_chain.gd: a swing seat, the punching bag) hang bodies too
		for k in ["end_body", "anchor_body"]:
			var o = x.get(k)
			if o is RigidBody3D: jointed[o.get_instance_id()] = true
	var bodies: Array = []
	for b in _all(get_tree().root, "RigidBody3D"):
		if b == pl or (pl and (pl as Node).is_ancestor_of(b)): continue
		if (b as Node3D).global_position.distance_to(DROP_AT) < 2000: continue
		bodies.append(b)
	# sample velocity twice, 0.5 s apart (one sample can catch a wobble)
	var vmax := {}
	for k in 2:
		for b in bodies:
			if is_instance_valid(b):
				var v: float = maxf(b.linear_velocity.length(), b.angular_velocity.length() * 0.25)
				vmax[b.get_instance_id()] = maxf(vmax.get(b.get_instance_id(), 0.0), v)
		for i in int(0.5 * Engine.physics_ticks_per_second): await get_tree().physics_frame
	var n_exempt := 0; var n_notflat := 0
	var n_chk := 0; var n_joint := 0; var n_frozen := 0; var n_round := 0; var n_lean := 0; var tips: Array = []
	var leaners := {}; var free: Array = []
	for ev in PG.events:
		var evb = Props._props.get(ev.id) if Props.get("_props") != null else null
		if evb != null and is_instance_valid(evb) and evb.has_meta("propsettle_exempt"):
			print("[propsettle] info exempt guard event %s at (%.2f, %.2f, %.2f) — %s" % [ev.id, ev.at.x, ev.at.y, ev.at.z, evb.get_meta("propsettle_exempt")])
			continue
		if ev.lift > 0.0:
			_off("PS1", "sunk", ev.id, ev.at, "spawned %.0f mm into %s%s" % [ev.lift * 1000.0, PG._names(ev.by), " (the guard would lift it)" if PG.off else " — the guard lifted it flush"])
			continue
		_off("PS1", ("guard-would-move" if PG.off else "guard-moved") if ev.moved_to != null else "guard-STUCK", ev.id, ev.at, "spawned inside %s%s" % [PG._names(ev.by), (" → moved to (%.2f, %.2f, %.2f)" % [ev.moved_to.x, ev.moved_to.y, ev.moved_to.z]) if ev.moved_to != null else " — no clear spot"])
	for b in bodies:
		if not is_instance_valid(b): continue
		var rb := b as RigidBody3D
		var id := _id(rb); var iid := rb.get_instance_id()
		if rb.has_meta("propsettle_exempt"):
			n_exempt += 1
			print("[propsettle] info exempt %s at (%.2f, %.2f, %.2f) — %s" % [id, rb.global_position.x, rb.global_position.y, rb.global_position.z, rb.get_meta("propsettle_exempt")])
			# (fix6alive-1115) PS8: the ruling lets them LEAN on each other, never rest INSIDE a static (the bin's walls/floor)
			var sd: Array = _static_depth(rb, bodies)
			if float(sd[0]) > EXEMPT_DEPTH:
				_off("PS8", "embedded", id, rb.global_position, "rests %.0f mm inside %s (sleeping %s)" % [float(sd[0]) * 1000.0, sd[1], rb.sleeping])
			continue
		var rec = PG.spawned.get(iid)
		var sxf: Transform3D = rec.xf if rec else rb.get_meta("home", rb.global_transform)
		var hit: Array = rec.hit.duplicate() if rec else []
		var later := PG.overlaps(rb, sxf, true)
		for h in later:
			if not hit.any(func(x): return x.path == h.path): hit.append(h)
		var joint: bool = jointed.has(iid) or rb.get_meta("propguard_joined", []).size() > 0
		if joint:                            # a body on a joint is meant to touch its partner: only statics count
			hit = hit.filter(func(x): return x.kind.begins_with("Static") or x.kind.begins_with("CSG"))
		if not hit.is_empty() and not rb.get_meta("propguard_nest", false):
			_off("PS1", "overlap", id, sxf.origin, "spawned inside " + PG._names(hit))
		if joint: n_joint += 1; continue
		if rb.freeze: n_frozen += 1; continue
		var bk: Dictionary = PG.base_kind(rb, sxf)
		if not bk.flat:
			n_notflat += 1
			var vv: float = vmax.get(iid, 0.0)
			if vv > 0.05 or rb.global_position.y < -20.0:
				_off("PS3", "moving", id, rb.global_position, "speed %.2f m/s (or ω/4) after %.0f s — now v %s ω %s, euler° %s, sleeping %s" % [vv, settle, rb.linear_velocity.snappedf(0.01), rb.angular_velocity.snappedf(0.01), str((rb.global_basis.get_euler() * (180.0 / PI)).snappedf(0.1)), rb.sleeping])
			print("[propsettle] info not-flat %s at (%.2f, %.2f, %.2f) — %s: rolling/tipping is fine (Zeke 11-12), PS2/PS4/PS6 skip it" % [id, sxf.origin.x, sxf.origin.y, sxf.origin.z, bk.why])
			continue
		n_chk += 1
		var now := rb.global_transform
		var dpos := now.origin.distance_to(sxf.origin)
		var up_s: Vector3 = sxf.basis.y.normalized(); var up_n: Vector3 = now.basis.y.normalized()
		var dang := rad_to_deg(up_s.angle_to(up_n))
		var com_now := _com(rb); var com_sp: Vector3 = sxf * _com_local(rb)
		var dcom := com_now.y - com_sp.y
		if dpos > KICK_M or (dang > KICK_DEG and absf(dcom) > 0.015):     # a tilt that keeps the CoM's height = rolling in place (fruit)
			_off("PS2", "tipped" if dang > 30.0 else "kicked", id, sxf.origin, "moved %.2f m, tilted %.0f° (CoM %+.0f mm) since spawn → now (%.3f, %.3f, %.3f) euler° %s" % [dpos, dang, dcom * 1000.0, now.origin.x, now.origin.y, now.origin.z, str((now.basis.get_euler() * (180.0 / PI)).snappedf(0.1))])
		var v: float = vmax.get(iid, 0.0)
		if v > 0.05 or now.origin.y < -20.0:
			_off("PS3", "moving", id, now.origin, "speed %.2f m/s (or ω/4) after %.0f s" % [v, settle])
		var s: Dictionary = PG.support(rb)
		if s.round: n_round += 1
		elif s.deg <= 0.0:
			n_lean += 1; leaners[iid] = true      # can't stand alone like this: it rests against / hangs on something (PS6 nudges it)
			print("[propsettle] info leans %s at (%.2f, %.2f, %.2f) — rests against something (in-place nudge PS6 judges it)" % [id, now.origin.x, now.origin.y, now.origin.z])
		else:
			tips.append(s.deg)
			if s.deg < TIP_MIN_DEG:
				_off("PS4", "knife-edge", id, now.origin, "tips over at %.0f° toward (%.1f, %.1f) — CoM %.0f mm up, local CoM %s, shapes %s%s" % [s.deg, s.dir.x, s.dir.z, s.h * 1000.0, str(_com_local(rb).snappedf(0.001)), _shapes_txt(rb), " (rolls the other way)" if s.rolls else ""])
		free.append(rb)
	tips.sort()
	print("[propsettle] info %d flat-based bodies checked (+%d jointed, %d frozen — PS1 only; %d not flat-based — PS1+PS3 only; %d exempt; %d round, %d leaning); tip angle min %.0f° median %.0f° (capped 30)" % [n_chk, n_joint, n_frozen, n_notflat, n_exempt, n_round, n_lean, tips[0] if tips.size() else 0.0, tips[tips.size() / 2] if tips.size() else 0.0])
	await _nudge(free)
	await _drop_tests(free.filter(func(b): return not leaners.has(b.get_instance_id())), trials)
	await _incident(w)
	for c in ["PS1", "PS2", "PS3", "PS4", "PS5", "PS6", "PS7", "PS8"]:
		var f: Array = fails.get(c, [])
		var label: String = {"PS1": "spawn clear (nothing spawned inside a solid)", "PS2": "not kicked (≤5 cm / 5° from spawn after settling)",
			"PS3": "at rest (still, on something)", "PS4": "tip margin ≥ %.0f° where it rests" % TIP_MIN_DEG,
			"PS5": "drop test: every flat-based model settles back on its base in ≥ 7/8 of %d drops (CoM height ±1.5 cm / 10%%) + tips at ≥ %.0f° on flat floor" % [trials, TIP_MIN_DEG],
			"PS8": "exempt bodies (the arrow bin) lean on each other but none rests > %.0f mm inside a static (the bin's walls/floor)" % (EXEMPT_DEPTH * 1000.0),
			"PS7": "THE INCIDENT (11-12): a chair spawned INSIDE the soccer goal (10, 0, 22) is moved clear by the guard and stands upright, still",
			"PS6": "in place, tilted %.0f° and let go, everything comes back (CoM height ±1.5 cm, no slide > 10 cm)" % NUDGE_DEG}[c]
		print("[propsettle] %s %s %s" % ["PASS" if f.is_empty() else "FAIL", c, label + ("" if f.is_empty() else " — %d: %s" % [f.size(), ", ".join(PackedStringArray(f.slice(0, 12).map(func(x): return str(x))))])])
	print("[propsettle] DONE")

func _all(root: Node, cls: String) -> Array:
	var out: Array = []; var st: Array = [root]
	while not st.is_empty():
		var x: Node = st.pop_back()
		if x.is_class(cls): out.append(x)
		st.append_array(x.get_children())
	return out

## a model's signature: its shapes (kind + size + local pose), mass, centre of mass, rounded
func _sig(b: RigidBody3D) -> String:
	var parts: PackedStringArray = []
	for sh in PG.shapes_of(b):
		var s: Shape3D = sh[0]; var t: Transform3D = sh[1]
		var dims := ""
		if s is BoxShape3D: dims = str((s as BoxShape3D).size.snappedf(0.005))
		elif s is SphereShape3D or s is CapsuleShape3D or s is CylinderShape3D: dims = "%.3f/%.3f" % [s.radius, s.get("height") if s.get("height") != null else 0.0]
		elif s is ConvexPolygonShape3D: dims = "cv%d" % (s as ConvexPolygonShape3D).points.size() + str((s as ConvexPolygonShape3D).points[0].snappedf(0.005))
		parts.append("%s%s@%s" % [s.get_class(), dims, str(t.origin.snappedf(0.005))])
	parts.sort()
	return "%s|%.1f|%s" % [",".join(parts), b.mass, str(_com_local(b).snappedf(0.005))]

func _com_local(b: RigidBody3D) -> Vector3:
	if b.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM: return b.center_of_mass
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	return b.global_basis.inverse() * st.center_of_mass if st else Vector3.ZERO

## a physics twin of b: same shapes, mass, centre of mass, inertia, material — alone on the drop floor's layer
func _twin(b: RigidBody3D) -> RigidBody3D:
	var t := RigidBody3D.new()
	for sh in PG.shapes_of(b):
		var cs := CollisionShape3D.new(); cs.shape = sh[0]; cs.transform = sh[1]; t.add_child(cs)
	t.mass = b.mass
	t.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; t.center_of_mass = _com_local(b)
	t.inertia = b.inertia
	t.physics_material_override = b.physics_material_override
	t.linear_damp = b.linear_damp; t.angular_damp = b.angular_damp
	t.collision_layer = DROP_LAYER; t.collision_mask = DROP_LAYER
	return t

func _drop_tests(bodies: Array, trials: int) -> void:
	# the models: one per signature (first body seen names it) + every furniture.json row
	var models := {}       ## sig -> {name, src (a RigidBody3D to twin), up_basis (its designed rest orientation, no yaw)}
	var temp: Array = []
	for k in Furn.rows():
		var f := Furn.make(k, "ps_" + k)
		if f == null: continue
		f.global_position = DROP_AT + Vector3(-300, 0, -300); f.freeze = true
		f.collision_layer = 0; f.collision_mask = 0
		add_child(f); temp.append(f)
		models[_sig(f) + "|furn"] = {"name": "furniture:" + k, "src": f, "up": Basis()}
	for b in bodies:
		if not is_instance_valid(b) or b.freeze or PG.shapes_of(b).is_empty(): continue
		var rec = PG.spawned.get(b.get_instance_id())
		var sb: Basis = (rec.xf as Transform3D).basis if rec else b.global_basis
		var sig := _sig(b)
		if not models.has(sig): models[sig] = {"name": _id(b), "src": b, "up": sb.orthonormalized()}
	await get_tree().physics_frame
	var floor := StaticBody3D.new(); var fc := CollisionShape3D.new(); var fb := BoxShape3D.new()
	var per_row := int(ceil(sqrt(models.size() * trials * 2)))
	var cell := 4.0                                   # every twin gets a cell its own size can't reach out of (a 3 m sectional)
	for sig in models:
		for sh in PG.shapes_of(models[sig].src):
			var ext: float = (sh[1] as Transform3D).origin.length() + (sh[0] as Shape3D).get_debug_mesh().get_aabb().size.length() * 0.5
			cell = maxf(cell, 2.0 * ext + 1.0)
	fb.size = Vector3(per_row * cell + 20, 1, per_row * cell + 20); fc.shape = fb; floor.add_child(fc)
	floor.collision_layer = DROP_LAYER; floor.collision_mask = 0
	Surfaces.tag(floor, "stone")                   # explicit: the world's floor material, not whatever a late-tag hook infers
	add_child(floor); floor.global_position = DROP_AT + Vector3(per_row * cell * 0.5, -0.5, per_row * cell * 0.5)
	var rng := RandomNumberGenerator.new(); rng.seed = 1112
	var runs: Array = []; var i := 0; var notflat: PackedStringArray = []
	for sig in models:
		var m: Dictionary = models[sig]
		var src: RigidBody3D = m.src
		var bk: Dictionary = PG.base_kind(src, Transform3D(m.up, src.global_position))
		if not bk.flat: notflat.append("%s (%s)" % [m.name, bk.why]); continue
		var big := 0.0
		for sh in PG.shapes_of(src): big = maxf(big, (sh[1] as Transform3D).origin.length() + 1.0)
		rng.seed = hash(str(m.name)) ^ 1112           # each model's trials from ITS OWN name: one shared rng in model order meant adding
		for k in trials * 2:                          # any prop anywhere re-rolled every later model's drops (p2 3/8 → 0/8 → 3/8 between runs)
			var t := _twin(src)
			var yaw := rng.randf() * TAU; var ax := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
			var tilt := deg_to_rad(rng.randf_range(-6.0, 6.0)) if k > 0 else 0.0
			var bas: Basis = Basis(Vector3.UP, yaw) * Basis(ax if ax.length() > 0.1 else Vector3.RIGHT, tilt) * (m.up as Basis)
			var at := DROP_AT + Vector3((i % per_row + 0.5) * cell, 0, (i / per_row + 0.5) * cell)
			add_child(t); t.global_transform = Transform3D(bas, at)
			var miny := INF
			for p in PG.hull_points(t).pts: miny = minf(miny, p.y)
			var dh := rng.randf_range(0.005, 0.05) if k > 0 else 0.002      # SET DOWN (judged)
			if k >= trials: dh = rng.randf_range(0.05, 0.10)                # DROPPED 5–10 cm (info: restitution)
			t.global_position += Vector3(0, DROP_AT.y - miny + dh, 0)
			runs.append({"m": m, "t": t, "k": k}); i += 1
	for f in temp: f.queue_free()
	for j in int(4.0 * Engine.physics_ticks_per_second): await get_tree().physics_frame
	var bad := {}; var minm := {}; var h_des := {}; var dropped := {}
	for r in runs:
		if r.k == 0: h_des[r.m.name] = _com_h(r.t)
	for r in runs:
		var t: RigidBody3D = r.t; var m: Dictionary = r.m
		var h := _com_h(t); var hd: float = h_des.get(m.name, h)
		var still := t.linear_velocity.length() < 0.05 and t.angular_velocity.length() < 0.2
		if r.k >= trials:
			if absf(h - hd) > maxf(0.015, 0.1 * hd) or not still: dropped[m.name] = int(dropped.get(m.name, 0)) + 1
			continue
		if absf(h - hd) > maxf(0.015, 0.1 * hd) or not still:
			if not bad.has(m.name): bad[m.name] = []
			bad[m.name].append("trial %d: %s CoM %.0f mm up (stands at %.0f)" % [r.k, "ended" if still else "STILL MOVING,", h * 1000, hd * 1000])
		if r.k == 0:
			minm[m.name] = PG.support(t)
	var nf := 0
	for nm in minm:
		var s: Dictionary = minm[nm]
		if bad.has(nm) and (bad[nm] as Array).size() <= trials / 8:
			# A RATE, not 8/8 (measured 11-12, 32 drops each): a stable tall thing dropped 10 cm with a 6° lean falls ~1 in 32 (the
			# wine bottle with its base ring, the water pitcher, a water glass, the old wooden chair) — 8/8 flagged a random few of
			# them every run. A KNIFE EDGE falls about half its drops (the bottle on its 3-point base: 4/8). Over 1/8 fails.
			print("[propsettle] info drop test %s fell %d/%d (≤ 1/8 allowed): %s" % [nm, bad[nm].size(), trials, "; ".join(PackedStringArray(bad[nm].slice(0, 2)))])
		elif bad.has(nm):
			_off("PS5", "falls-over", nm, DROP_AT, "%d/%d trials off its base: %s" % [bad[nm].size(), trials, "; ".join(PackedStringArray(bad[nm].slice(0, 3)))])
		elif not s.round and s.deg < TIP_MIN_DEG:
			_off("PS5", "knife-edge", nm, DROP_AT, "on flat floor it tips over at %.0f° (CoM %.0f mm up)" % [s.deg, s.h * 1000.0])
		nf += 1
	var dl: PackedStringArray = []
	for nm in dropped: dl.append("%s %d/%d" % [nm, dropped[nm], trials])
	print("[propsettle] info drop 5–10 cm on stone (restitution, NOT judged — a registry question): fell %s" % [", ".join(dl) if dl else "none"])
	print("[propsettle] info drop test: %d flat-based models × %d trials; %d not flat-based skipped (rolling/tipping is fine, Zeke 11-12): %s" % [nf, trials, notflat.size(), ", ".join(notflat)])
	for r in runs: r.t.queue_free()
	floor.queue_free()

## CoM height above the drop floor
func _com_h(t: RigidBody3D) -> float:
	var st := PhysicsServer3D.body_get_direct_state(t.get_rid())
	return (t.global_position + (st.center_of_mass if st else Vector3.ZERO)).y - DROP_AT.y

## PS6 — THE IN-PLACE KNIFE-EDGE TEST: every free body where it rests, tilted NUDGE_DEG about its centre of mass toward a random
## horizontal direction (lifted just enough to clear what it stood on) and let go from rest; after 3 s it must be back: CoM height
## within 1.5 cm of before, not slid away. In 4 rounds — neighbours (1.5 m grid cells, (cx + 2·cz) mod 4) are never nudged together.
func _nudge(free: Array) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 6
	for round in 4:
		var batch: Array = []
		for b in free:
			if not is_instance_valid(b): continue
			var p: Vector3 = b.global_position
			if posmod(int(floor(p.x / 1.5)) + 2 * int(floor(p.z / 1.5)), 4) != round: continue
			var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
			var com: Vector3 = b.global_position + (st.center_of_mass if st else Vector3.ZERO)
			var miny := INF
			for q in PG.hull_points(b).pts: miny = minf(miny, q.y)
			var a := rng.randf() * TAU; var ax := Vector3(cos(a), 0, sin(a))
			var R := Basis(ax, deg_to_rad(NUDGE_DEG))
			var xf: Transform3D = b.global_transform
			var nx := Transform3D(R * xf.basis, com + R * (xf.origin - com))
			batch.append({"b": b, "xf": xf, "h": com.y - miny, "com": com})
			b.global_transform = nx
			var m2 := INF
			for q in PG.hull_points(b).pts: m2 = minf(m2, q.y)
			if m2 < miny: b.global_position += Vector3(0, miny - m2 + 0.001, 0)
			b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO; b.sleeping = false
		for i in int(3.0 * Engine.physics_ticks_per_second): await get_tree().physics_frame
		for e in batch:
			var b: RigidBody3D = e.b
			if not is_instance_valid(b): continue
			var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
			var com: Vector3 = b.global_position + (st.center_of_mass if st else Vector3.ZERO)
			var dh: float = com.y - (e.com as Vector3).y
			var slide := Vector2(com.x - e.com.x, com.z - e.com.z).length()
			if absf(dh) > 0.015 or slide > 0.10:
				_off("PS6", "falls-when-nudged", _id(b), (e.xf as Transform3D).origin, "tilted %.0f° and let go: CoM %+.0f mm, slid %.0f mm → now (%.2f, %.2f, %.2f)" % [NUDGE_DEG, dh * 1000, slide * 1000, b.global_position.x, b.global_position.y, b.global_position.z])

func _com(b: RigidBody3D) -> Vector3:
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	return b.global_position + (st.center_of_mass if st else Vector3.ZERO)

func _shapes_txt(b: RigidBody3D) -> String:
	var o: PackedStringArray = []
	for sh in PG.shapes_of(b):
		var sp: Shape3D = sh[0]; var t: Transform3D = sh[1]
		var d := str((sp as BoxShape3D).size) if sp is BoxShape3D else ("r%.3f h%.3f" % [sp.radius, sp.height] if sp is CylinderShape3D or sp is CapsuleShape3D else ("hull%d" % (sp as ConvexPolygonShape3D).points.size() if sp is ConvexPolygonShape3D else sp.get_class()))
		o.append("%s@%s m%.4f" % [d, str(t.origin.snappedf(0.001)), sp.margin])
	return "[" + "; ".join(o.slice(0, 4)) + ("…" if o.size() > 4 else "") + "]"

## PS7 — the 11-12 incident as a regression: furniture F5 spawned chair_dining at (10, 0, 22), inside the soccer pitch's goal post,
## and Jolt's depenetration kick decided whether it stood. Spawned there now through the same door (Furniture.spawn → Props.register)
## the guard must move it out (its meta propguard_from), to a spot it overlaps nothing, and it must stand: up > 0.97, still.
func _incident(w: Node3D) -> void:
	var ch: RigidBody3D = Furn.spawn(w, "chair_dining", Transform3D(Basis(), TempleSite.AT + Vector3(10, 0, 22)), "ps_incident_chair")
	if ch == null:
		_off("PS7", "missing", "chair_dining", TempleSite.AT + Vector3(10, 0, 22), "no furniture row"); return
	for i in int(3.0 * Engine.physics_ticks_per_second): await get_tree().physics_frame
	var moved: bool = ch.has_meta("propguard_from")
	var clear := PG.overlaps(ch, ch.global_transform).is_empty()
	var up := ch.global_basis.y.normalized().dot(Vector3.UP)
	var v := ch.linear_velocity.length()
	print("[propsettle] info PS7 chair at (10,0,22): guard moved it %s → (%.2f, %.2f, %.2f), clear %s, up %.3f, v %.3f" % [moved, ch.global_position.x, ch.global_position.y, ch.global_position.z, clear, up, v])
	if not (moved and clear and up > 0.97 and v < 0.05):
		_off("PS7", "incident", "ps_incident_chair", ch.global_position, "moved %s clear %s up %.3f v %.3f" % [moved, clear, up, v])
	Props.unregister(ch.prop_id); ch.queue_free()

## (fix6alive-1115, PS8) how deep a body's colliders sit inside STATIC world geometry (other props excluded — leaning on them is
## the arrow bin's ruling): [depth m, what]
func _static_depth(rb: RigidBody3D, bodies: Array) -> Array:
	var space := rb.get_world_3d().direct_space_state
	var ex: Array[RID] = []
	for b in bodies:
		if is_instance_valid(b) and b is RigidBody3D and not (b as RigidBody3D).freeze: ex.append((b as RigidBody3D).get_rid())
	var worst := 0.0; var what := ""
	for cs in rb.find_children("*", "CollisionShape3D", false, false):
		if cs.shape == null or cs.disabled: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = cs.shape; q.transform = cs.global_transform
		q.collision_mask = Layers.WORLD; q.margin = 0.0; q.exclude = ex
		var pts := space.collide_shape(q, 16)
		for i in range(0, pts.size() - 1, 2):
			var d: float = (pts[i] as Vector3).distance_to(pts[i + 1])
			if d > worst: worst = d; what = str(cs.name)
		if worst > 0.0 and what == str(cs.name):
			for r in space.intersect_shape(q, 4):
				if r.collider: what = "%s (vs %s)" % [cs.name, (r.collider as Node).name]; break
	return [worst, what]
