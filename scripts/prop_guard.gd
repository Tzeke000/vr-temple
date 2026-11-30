extends RefCounted
## PROP GUARD (propguard-1112, Zeke 11-12: "no object ever is bouncing on a knife edge").
## The incident: furniture F5's chair spawned INSIDE the soccer goal post for 3 days; Jolt's depenetration kick decided whether it
## stood or fell, and a change elsewhere (more bodies ⇒ new solve order) made it fall. The CLASS of bug is "a dynamic body is
## created overlapping something solid". Guarded here, at the one door every loose prop comes through (Props.register):
##   · overlaps(b, xf)        — the solids the body's shapes would sit INSIDE (deeper than TOL) at xf (its shapes shrunk by TOL, so
##                              resting flush on a floor / a shelf / its neighbour in a stack is NOT an overlap)
##   · nearest_clear(b, xf)   — the closest pose (same height + rotation, rings outward ≤ MAX_R) where it overlaps nothing
##   · guard_spawn(b)         — Props.register calls it: overlapping ⇒ moved to the nearest clear spot (printed), none ⇒ left + a
##                              ✗ line. Server/offline only (clients follow the server's poses — server-authoritative in MP).
##   · support(b)             — its resting support polygon vs its centre of mass ⇒ the TIP MARGIN as an angle (a knife edge = small)
## The audit over the whole world + every model's drop test is prop_settle_audit.gd (--nettest=propsettle, harness propsettle.py).
## A body that is MEANT to sit in something (a gun in its holster ring, a sword in a rack slot) sets meta "propguard_nest" = true.
const TOL := 0.006            ## an overlap deeper than 6 mm is a spawn INTO something (flush contact is not)
const MAX_R := 3.0            ## search radius for a clear spot
const STEP := 0.2
const LIFT_MAX := 0.06       ## a spawn this far into the surface under it is lifted flush (a 6 cm drop is harmless)
static var off := false       ## --propguard=off: report only (the audit's raw view of the world)
static var events: Array = [] ## every spawn overlap seen: {id, at, by:[…], moved_to (Vector3 or null)}
static var _init_done := false
const _Hull := preload("res://scripts/hull_check.gd")
static var degenerate_skipped := 0  ## (hullfix-1113) convex pieces too thin to shrink by TOL (not queried — see shrunk())
static var spawned := {}     ## audit only (--nettest=propsettle): instance id -> {node, xf, hit, ms} as each RigidBody3D entered the tree

static func _init_flags() -> void:
	if _init_done: return
	_init_done = true
	for a in OS.get_cmdline_user_args():
		if a == "--propguard=off": off = true

## shapes of b as [[shape, local xf]] (direct CollisionShape3D children, enabled)
static func shapes_of(b: CollisionObject3D) -> Array:
	var out: Array = []
	for c in b.get_children():
		if c is CollisionShape3D and not c.disabled and c.shape != null:
			out.append([c.shape, (c as CollisionShape3D).transform])
	return out

## a copy of s shrunk by t on every side (null if the shape kind can't be shrunk — then it isn't queried)
static func shrunk(s: Shape3D, t: float) -> Shape3D:
	if s is BoxShape3D:
		var o := BoxShape3D.new(); o.size = ((s as BoxShape3D).size - Vector3.ONE * 2.0 * t).max(Vector3.ONE * 0.002); return o
	if s is SphereShape3D:
		var o := SphereShape3D.new(); o.radius = maxf(0.002, s.radius - t); return o
	if s is CapsuleShape3D:
		var o := CapsuleShape3D.new(); o.radius = maxf(0.002, s.radius - t); o.height = maxf(o.radius * 2.0 + 0.001, s.height - 2.0 * t); return o
	if s is CylinderShape3D:
		var o := CylinderShape3D.new(); o.radius = maxf(0.002, s.radius - t); o.height = maxf(0.002, s.height - 2.0 * t); return o
	if s is ConvexPolygonShape3D:
		var pts: PackedVector3Array = (s as ConvexPolygonShape3D).points
		if pts.is_empty(): return null
		var c := Vector3.ZERO
		for p in pts: c += p
		c /= pts.size()
		var o := ConvexPolygonShape3D.new(); var q := PackedVector3Array()
		for p in pts:
			var d := p - c; var l := d.length()
			q.append(c + d * (maxf(0.0, l - t) / l) if l > 0.0 else p)
		# (hullfix-1113) a piece thinner than 2·t (t_bowl's 1–10 mm rim pieces) collapses toward its centroid into a hull Jolt
		# can't build ("initial triangle … area too small" + "jolt_shape is null" at every boot, the query blind anyway): such a
		# piece has no inside deeper than t, so it isn't queried — the same as before, without the engine errors
		if not _Hull.ok(q):
			degenerate_skipped += 1; return null
		o.points = q; return o
	return null

static func _layers_meet(a: CollisionObject3D, o: Object) -> bool:
	if not (o is CollisionObject3D): return false
	var ob := o as CollisionObject3D
	return (a.collision_mask & ob.collision_layer) != 0 or (ob.collision_mask & a.collision_layer) != 0

## what b would be INSIDE at world pose xf: [{name, path, kind}] — statics, other bodies; never itself, its exceptions,
## a body it's jointed to, Areas, or bodies on layers it never meets. statics_only ⇒ dynamic bodies ignored.
static func overlaps(b: CollisionObject3D, xf: Transform3D, statics_only := false, tol := TOL) -> Array:
	if not b.is_inside_tree(): return []
	var space := b.get_world_3d().direct_space_state
	var ex: Array[RID] = [b.get_rid()]
	if b is PhysicsBody3D:
		for e in (b as PhysicsBody3D).get_collision_exceptions(): if is_instance_valid(e): ex.append(e.get_rid())   # (dh-hold-1117) a freed exception reads null
	for j in b.get_meta("propguard_joined", []):
		if is_instance_valid(j): ex.append(j.get_rid())
	var seen := {}; var out: Array = []
	for sh in shapes_of(b):
		var s := shrunk(sh[0], tol)
		if s == null: continue
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = s; q.transform = xf * (sh[1] as Transform3D); q.collision_mask = 0xFFFFFFFF; q.exclude = ex; q.margin = 0.0
		for r in space.intersect_shape(q, 16):
			var o = r.collider
			if o == null or seen.has(o.get_instance_id()) or not _layers_meet(b, o): continue
			if o is PhysicsBody3D and b in (o as PhysicsBody3D).get_collision_exceptions(): continue   # an exception either way (the mic in its stand's clip)
			if statics_only and o is RigidBody3D and not (o as RigidBody3D).freeze: continue
			if _player_part(o): continue   # a player standing there moves (and a thing put at his hand stays there)
			seen[o.get_instance_id()] = true
			out.append({"name": str(o.name), "path": str((o as Node).get_path()) if o is Node else "?", "kind": o.get_class(),
				"at": (o as Node3D).global_position if o is Node3D else Vector3.ZERO})
	return out

## a collider that is part of a PLAYER, not of the world: his locomotion body, a remote avatar's capsule (an AnimatableBody3D on
## WORLD under World/Remote_N — cooptriage2-1113: the guard moved 2 of 3 cubes Iris built beside the Tester 0.2 m out of it,
## mp/share6c A1 3/3 red), remote hands + fitted segments, my own body/arms/hands, Iris's body block. Players move; a prop
## spawned where one stands (a build at your hand, a cube at your feet) belongs there.
const _PLAYER_LAYERS := Layers.BODY_BLOCK | Layers.SELF_BODY | Layers.SELF_LEGS | Layers.REMOTE_HAND | Layers.OWN_ARMS | Layers.MY_HANDS | Layers.PLAYER_BODY
static func _player_part(o: Object) -> bool:
	if o is Node and (o as Node).has_meta("earth_rock"): return false   # (earthE5-1114) an offline earth rock is BODY_BLOCK (you stand on
	                                                                     # it) — it is still a ROCK: ground, an obstacle, never a player
	if o is CharacterBody3D: return true
	if o is CollisionObject3D and ((o as CollisionObject3D).collision_layer & _PLAYER_LAYERS) != 0: return true
	if not (o is Node): return false
	var n := o as Node
	if n.has_meta("avatar"): return true
	while n != null:
		if n.is_in_group("player") or n.is_in_group("remote_hand") or n is XROrigin3D or str(n.name).begins_with("Remote_"): return true
		n = n.get_parent()
	return false

## the nearest pose to xf (same height + rotation, rings outward on the floor plane) where b overlaps nothing; null if none
static func nearest_clear(b: CollisionObject3D, xf: Transform3D, max_r := MAX_R):
	var r := STEP
	while r <= max_r + 0.001:
		var n := maxi(8, int(TAU * r / STEP))
		for i in n:
			var a := TAU * i / n
			var t := xf; t.origin += Vector3(cos(a) * r, 0.0, sin(a) * r)
			if overlaps(b, t).is_empty() and supported(b, t, xf): return t
		r += STEP
	return null

## at pose t, is b held up the way it was at xf? Rays straight down from its lowest hull points (the 4 lowest) must find a surface
## within 3 cm wherever they did at xf — a canvas leaning on its easel moved 20 cm off the ledge would FALL (11-12 run 3: it fell
## 1.1 m), a chair moved along the floor still stands. (A body that floated at xf is judged the same way: no worse than before.)
static func supported(b: CollisionObject3D, t: Transform3D, xf: Transform3D) -> bool:
	return _support_hits(b, t) >= _support_hits(b, xf)

static func _support_hits(b: CollisionObject3D, t: Transform3D) -> int:
	var pts: Array = []
	for sh in shapes_of(b):
		var s: Shape3D = sh[0]; var lt: Transform3D = t * (sh[1] as Transform3D)
		if s is BoxShape3D:
			var h: Vector3 = (s as BoxShape3D).size * 0.5
			for i in 8: pts.append(lt * Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1)))
		elif s is ConvexPolygonShape3D:
			for p in (s as ConvexPolygonShape3D).points: pts.append(lt * p)
		elif s is CylinderShape3D or s is SphereShape3D or s is CapsuleShape3D:
			pts.append(lt.origin - Vector3.UP * (s.height * 0.5 if s is CylinderShape3D else (s.height * 0.5 if s is CapsuleShape3D else s.radius)))
	pts.sort_custom(func(a, c): return a.y < c.y)
	var space := b.get_world_3d().direct_space_state
	var n := 0
	for p in pts.slice(0, 4):
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.01, p - Vector3.UP * 0.03, Layers.NOT_HAND_SKIN, [b.get_rid()])   # (proxy8e) a hand skin holds nothing up
		if not space.intersect_ray(q).is_empty(): n += 1
	return n

## Props.register calls this for every prop as it enters the world (world build, a spawn command, a respawn).
## Returns true if it had to move (or couldn't place) the prop.
static func guard_spawn(b) -> bool:
	_init_flags()
	if not is_instance_valid(b) or not (b is Node): return false     # (deferred: it may be gone already)
	return _guard(b as Node)

static func _guard(b: Node) -> bool:
	if not (b is RigidBody3D) or not b.is_inside_tree() or b.get_meta("propguard_nest", false): return false
	var rb := b as RigidBody3D
	if rb.get_meta("broken", false) or rb.freeze or _jointed(rb): return false     # docked / on a hinge or rope: placed by design
	for c in rb.get_children():          # it carries a SOCKET: something docks in it frozen at its exact pose (the mic in the stand's clip —
		var sc = c.get_script()          # lifting the stand 5 mm opened the plug gap past 3 mm: stations MC1/MC2) — the audit reports it
		if sc and str(sc.resource_path).ends_with("socket.gd"): return false
	var mp := b.multiplayer.multiplayer_peer if b.multiplayer else null
	if mp != null and mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not b.multiplayer.is_server(): return false
	var xf := rb.global_transform
	var hit := overlaps(rb, xf)
	if hit.is_empty(): return false
	var ev := {"id": str(b.get("prop_id") if b.get("prop_id") != null else b.name), "at": xf.origin, "by": hit, "moved_to": null, "lift": 0.0}
	# 1) sunk a little INTO the solid under it (a model's size guessed: the football 1 cm into its table): lift it to rest flush —
	#    only when every blocker is static (never out of another prop: a quiver, a clip) and ≤ LIFT_MAX clears it
	if hit.all(func(h): return h.kind.begins_with("Static") or h.kind.begins_with("CSG")):
		var up := 0.005
		while up <= LIFT_MAX + 0.0001:
			var t := xf; t.origin.y += up
			if overlaps(rb, t).is_empty():
				ev.lift = up; ev.moved_to = t.origin
				if not off:
					rb.global_transform = t; rb.set_meta("propguard_from", xf.origin)
					if rb.has_meta("home"): rb.set_meta("home", t)
					print("[propguard] %s spawned %.0f mm INTO %s at %s — lifted to rest on it" % [ev.id, up * 1000.0, _names(hit), _v(xf.origin)])
				events.append(ev)
				return true
			up += 0.005
	# a station's OWN nesting (a quiver's arrows, the arm's links on their base, a lid in its chest — joints made after this) is
	# authored and is the propsettle audit's to report; what the guard moves is a prop inside geometry it doesn't belong with:
	# a test/command spawn into the world (parent = the world), or one station's prop inside ANOTHER station's solid
	var home := _station(rb)
	if home != null: hit = hit.filter(func(h): var o := rb.get_node_or_null(NodePath(h.path)); return o == null or not home.is_ancestor_of(o))
	if hit.is_empty(): return false
	ev.by = hit
	if not off:
		var t = nearest_clear(rb, xf)
		if t != null:
			rb.global_transform = t; rb.linear_velocity = Vector3.ZERO; rb.angular_velocity = Vector3.ZERO
			ev.moved_to = (t as Transform3D).origin; rb.set_meta("propguard_from", xf.origin)
			if rb.has_meta("home"): rb.set_meta("home", t)
			print("[propguard] %s spawned INSIDE %s at %s — moved %.2f m to %s" % [ev.id, _names(hit), _v(xf.origin), (t.origin - xf.origin).length(), _v(t.origin)])
		else:
			print("[propguard] ✗ %s spawned INSIDE %s at %s — no clear spot within %.1f m, left there" % [ev.id, _names(hit), _v(xf.origin), MAX_R])
	events.append(ev)
	return true

## a joint or rope in b's own station holds it (a hinge's lid, an arm's link, a punching bag) — those are built where they belong
static func _jointed(b: Node) -> bool:
	var st := _station(b)
	if st == null: return false
	for j in st.find_children("*", "Joint3D", true, false):
		for np in [j.node_a, j.node_b]:
			if np != NodePath("") and j.get_node_or_null(np) == b: return true
	for x in st.find_children("*", "Node3D", true, false):
		if x.get("end_body") == b or x.get("anchor_body") == b: return true
	return false

## the station that built b (its parent) — null when b was dropped straight into the world / the scene root (a spawn command, a test)
static func _station(b: Node) -> Node:
	var par := b.get_parent()
	if par == null or par.get_parent() == null or par == b.get_tree().current_scene or par is Window: return null
	var w = Engine.get_main_loop().root.get_node_or_null("Net")
	if w and w.get("world") == par: return null
	return par

static func _names(hit: Array) -> String:
	var s: PackedStringArray = []
	for h in hit:
		var pp: PackedStringArray = str(h.path).split("/")
		s.append("%s(%s)" % ["/".join(pp.slice(maxi(0, pp.size() - 3))), h.kind])
	return ", ".join(s)

static func _v(p: Vector3) -> String: return "(%.2f, %.2f, %.2f)" % [p.x, p.y, p.z]

## world-space sample points of b's shapes at its current pose; round = only spheres/capsules (it rolls by design)
static func hull_points(b: CollisionObject3D) -> Dictionary:
	var pts := PackedVector3Array(); var round := true
	var bx := b.global_transform
	for sh in shapes_of(b):
		var s: Shape3D = sh[0]; var t: Transform3D = bx * (sh[1] as Transform3D)
		if s is BoxShape3D:
			round = false
			var h: Vector3 = (s as BoxShape3D).size * 0.5
			for i in 8: pts.append(t * Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1)))
		elif s is CylinderShape3D:
			round = false
			for k in 24:
				var a := TAU * k / 24.0
				for y in [-0.5, 0.5]: pts.append(t * Vector3(cos(a) * s.radius, y * s.height, sin(a) * s.radius))
		elif s is ConvexPolygonShape3D:
			round = false
			for p in (s as ConvexPolygonShape3D).points: pts.append(t * p)
		elif s is SphereShape3D:
			pts.append(t.origin - Vector3.UP * s.radius)
		elif s is CapsuleShape3D:
			var hh: float = s.height * 0.5 - s.radius
			for y in [-hh, hh]: pts.append(t * Vector3(0, y, 0) - Vector3.UP * s.radius)
	return {"pts": pts, "round": round}

## the TIP MARGIN of b as it rests now, as a STABILITY test (exact for a rigid body on flat floor): tilt its hull about its centre of
## mass toward 16 directions, 1° at a time; the CoM height above the hull's lowest point rises while it would fall back and peaks
## at the tip-over angle. deg = the smallest tip-over angle (capped 30), dir = that direction. A direction where the height
## stays flat over 20° ROLLS (a ball, a can on its side, a football): not a knife edge (rolls = true; round = it rolls every way).
## deg 0 = it can't stand alone like this: it leans on / hangs from something.
static func support(b: RigidBody3D) -> Dictionary:
	var hp := hull_points(b)
	var all: PackedVector3Array = hp.pts
	if all.is_empty(): return {"deg": 0.0, "rolls": true, "round": true, "h": 0.0, "dir": Vector3.ZERO}
	var pts := PackedVector3Array(); var stride := maxi(1, all.size() / 96)
	for i in range(0, all.size(), stride): pts.append(all[i])
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	var com: Vector3 = b.global_position + (st.center_of_mass if st else Vector3.ZERO)
	var rel := PackedVector3Array()
	for p in pts: rel.append(p - com)
	var h0 := INF
	for p in rel: h0 = minf(h0, p.y)
	h0 = -h0
	var best := 30.0; var bdir := Vector3.ZERO; var rolls := false; var nroll := 0
	for k in 16:
		var a := TAU * k / 16.0
		var dir := Vector3(cos(a), 0, sin(a)); var ax := Vector3.UP.cross(dir).normalized()
		var hmax := h0; var at := 0; var dev := 0.0; var peak := -1
		for d in range(1, 31):
			var R := Basis(ax, -deg_to_rad(d))         # tips the top toward dir (about the lowest point on that side)
			var mn := INF
			for p in rel: mn = minf(mn, (R * p).y)
			var h := -mn
			if d <= 20: dev = maxf(dev, absf(h - h0))
			if h > hmax: hmax = h; at = d
			elif h < hmax - 0.0005: peak = at; break
		if dev < 0.002 + 0.01 * h0 and (peak < 0 or peak >= 20): rolls = true; nroll += 1; continue
		var tip := float(peak) if peak >= 0 else 30.0
		if tip < best: best = tip; bdir = dir
	return {"deg": best, "rolls": rolls, "round": nroll == 16 or hp.round, "h": h0, "dir": bdir}

## BASE KIND (Zeke 11-12 ruling: "round things rolling/tipping is fine; FLAT-based things tipping is the problem — chairs, tables,
## plates, anything meant to stand on a flat base"). Purely from the collider at the pose it is designed to rest in (xf, its
## spawn pose): the hull points within BASE_TOL of its lowest point are its CONTACT PATCH; flat-based ⇔ that patch is a real
## polygon — at least 3 points whose 2-D convex hull is ≥ BASE_MIN_W wide in its narrowest direction. A point (an arrow tip, a
## flask's round bottom), a line (a mace on its flange edge, a blade on its edge) or spheres/capsules only ⇒ round/irregular.
## It does NOT look at the tip angle: a flat base that is too narrow for its height (a knife edge) is still flat-based, so the
## tip checks still judge it. Where geometry can't tell, a prop sets meta "prop_base" = "flat" | "round" (+ a comment why).
const BASE_TOL := 0.002      ## 2 mm: what still touches a flat floor under the lowest point (a modelled foot ring is flat to < 1 mm;
                             ## a height-scaled tolerance swept a round bulb's whole curved bottom into its "patch")
const BASE_MIN_W := 0.015    ## a contact patch narrower than 1.5 cm is a line, not a base
static func base_kind(b: CollisionObject3D, xf: Transform3D) -> Dictionary:
	var tag: String = str(b.get_meta("prop_base", ""))
	if tag == "flat" or tag == "round": return {"flat": tag == "flat", "why": "tagged " + tag, "w": 0.0, "n": 0}
	var hp := hull_points(b)                    # at its current pose, carried to xf (the body itself is not moved)
	if hp.round or hp.pts.is_empty(): return {"flat": false, "why": "spheres/capsules only", "w": 0.0, "n": 0}
	var to_xf: Transform3D = xf * b.global_transform.affine_inverse()
	var pts := PackedVector3Array()
	for p in hp.pts: pts.append(to_xf * p)
	var lo := INF
	for p in pts: lo = minf(lo, p.y)
	var tol := BASE_TOL
	var pat := PackedVector2Array()
	for p in pts:
		if p.y <= lo + tol: pat.append(Vector2(p.x, p.z))
	var w := min_width(pat)
	var flat := pat.size() >= 3 and w >= BASE_MIN_W
	return {"flat": flat, "why": "contact patch %d pts, %.0f mm wide" % [pat.size(), w * 1000.0], "w": w, "n": pat.size()}

## the narrowest width of a 2-D point set (its convex hull's smallest edge-to-far-point distance; 0 for a point or a line)
static func min_width(pts: PackedVector2Array) -> float:
	if pts.size() < 3: return 0.0
	var h := Geometry2D.convex_hull(pts)        # closed: last == first
	if h.size() < 4: return 0.0
	var best := INF
	for i in h.size() - 1:
		var a := h[i]; var e := h[i + 1] - a
		if e.length() < 1e-6: continue
		var nrm := Vector2(-e.y, e.x).normalized(); var far := 0.0
		for q in h: far = maxf(far, absf((q - a).dot(nrm)))
		best = minf(best, far)
	return 0.0 if best == INF else best
