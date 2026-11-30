extends Node
## PHYSICS GUARD (gfhang-1123, DK-GF-14 — temple server hang #5, 11-24 03:34 UTC). CLASS GUARD: no physics body ANYWHERE stays
## non-finite for more than one tick. Hang #5's journal had "[blackbox] NON-FINITE body robo_upper / robo_claw" 26 s before the
## hang, and nothing ever brought them back: a NaN body is NaN forever (Jolt never repairs it, and through a joint it turns its
## partners NaN within 2 ticks — the whole robot arm). This node runs on EVERY peer (server, client, offline):
##   · it tracks EVERY RigidBody3D that enters the tree (SceneTree.node_added) — not a list of props someone has to remember
##   · its _physics_process runs LAST (priority PRIORITY) ⇒ right before PhysicsServer3D.step: a body that went NaN in the last
##     step (or was handed NaN by a script this tick) is PARKED — its last good pose (≤ GOOD_EVERY_S old), zero velocity — before
##     the next step sees it. One "[physguard] NON-FINITE …" line per body per LOG_EVERY_S.
##   · a body that goes NaN again REPEAT_N times within REPEAT_S is QUARANTINED: frozen, collision layer + mask 0, logged — the
##     cause is still feeding it NaN and a park loop would hide that
##   · `parked(body)` lets an owner put a CHAIN back together (robot_arm.gd re-poses all its hinged segments)
## Cost: one finite check per awake, unfrozen body per tick (sleeping + frozen bodies: every SLOW_EVERY ticks) — unit/phys_guard_unit G5.
signal parked(body: RigidBody3D)
const PRIORITY := 100000
const GOOD_EVERY_S := 0.1             ## last-good pose refresh (wall clock is fine: it only bounds how far back a park jumps)
const REPEAT_N := 3
const REPEAT_S := 2.0
const LOG_EVERY_S := 5.0
const SLOW_EVERY := 30                ## sleeping / frozen bodies (a script can still set them NaN): every 30th tick
var parks := 0                        ## (tests) bodies parked
var quarantined := 0                  ## (tests) bodies quarantined
var released_holds := 0               ## (tests, nanguard-1124) held bodies let go before a park / quarantine
var _bodies := {}                     ## instance id → RigidBody3D
var _good := {}                       ## instance id → [Transform3D, t]
var _hist := {}                       ## instance id → [park times]
var _logged := {}                     ## instance id → last log time
var _tick := 0

func _ready() -> void:
	process_physics_priority = PRIORITY
	get_tree().node_added.connect(_on_added)
	get_tree().node_removed.connect(_on_removed)
	_scan(get_tree().root)

func _scan(n: Node) -> void:
	_on_added(n)
	for c in n.get_children(): _scan(c)

func _on_added(n: Node) -> void:
	if n is RigidBody3D: _bodies[n.get_instance_id()] = n

func _on_removed(n: Node) -> void:
	if n is RigidBody3D:
		var k := n.get_instance_id()
		_bodies.erase(k); _good.erase(k); _hist.erase(k); _logged.erase(k)

func tracked() -> int: return _bodies.size()

## one is_finite() on the SUM: a NaN or ±INF in any of the six vectors makes the sum non-finite (INF − INF = NaN too)
static func finite(b: RigidBody3D) -> bool:
	var x := b.global_transform
	return (x.origin + x.basis.x + x.basis.y + x.basis.z + b.linear_velocity + b.angular_velocity).is_finite()

func _physics_process(_delta: float) -> void:
	sweep()

## one pass (tests call it directly for the cost check)
func sweep() -> void:
	_tick += 1
	var slow := _tick % SLOW_EVERY == 0
	var now := Time.get_ticks_msec() / 1000.0
	var dead: Array = []
	for k in _bodies:
		var b: RigidBody3D = _bodies[k]
		if not is_instance_valid(b): dead.append(k); continue
		if not slow and (b.sleeping or b.freeze): continue
		var x := b.global_transform
		if (x.origin + x.basis.x + x.basis.y + x.basis.z + b.linear_velocity + b.angular_velocity).is_finite():   # = finite(b), inlined
			var g = _good.get(k)
			if g == null or now - float(g[1]) >= GOOD_EVERY_S: _good[k] = [x, now, b.linear_velocity, b.angular_velocity]
			continue
		_park(b, k, now)
	for k in dead: _bodies.erase(k); _good.erase(k); _hist.erase(k); _logged.erase(k)

func _park(b: RigidBody3D, k: int, now: float) -> void:
	parks += 1
	var g = _good.get(k)
	var age := now - float(g[1]) if g != null else -1.0
	var xf: Transform3D = g[0] if g != null else Transform3D(Basis(), Vector3.ZERO)
	var h: Array = _hist.get(k, [])
	h = h.filter(func(t0): return now - float(t0) < REPEAT_S); h.append(now); _hist[k] = h
	var quar := h.size() >= REPEAT_N or g == null           # never had a finite pose: nothing good to go back to
	# (nanguard-1124) HELD? let go FIRST — both hands, through the normal drop path (Props._force_drop: XR Tools drop() ⇒ `dropped`
	# ⇒ Props.local_dropped ⇒ the co-op release RPC; desktop/bot release_prop). Parking or quarantining a body that a hand still
	# holds left the hold driving a frozen, collision-less prop (gfhang's known limit) and the next tick's hold push fed it again.
	# The drop's throw velocity is read off the NaN body — the park below overwrites it with zero.
	var released := release_hold(b)
	if released: released_holds += 1
	b.global_transform = xf
	b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	# who + the state BEFORE it went bad (hang #5's NaN source was never found: the next one must name itself)
	var who := "%s (%s, owner %s, %s%s, last good v %.1f m/s w %.1f rad/s)" % [str(b.get("prop_id")) if b.get("prop_id") != null else str(b.name),
		(b.get_script() as Script).resource_path.get_file() if b.get_script() else b.get_class(), str(b.get("owner_peer")),
		"frozen" if b.freeze else "dynamic", ", jointed" if b.get("jointed") == true else "",
		(g[2] as Vector3).length() if g != null and g.size() > 2 else -1.0, (g[3] as Vector3).length() if g != null and g.size() > 3 else -1.0]
	if quar:
		quarantined += 1
		b.set_meta("physguard_quarantined", [b.collision_layer, b.collision_mask])
		b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; b.freeze = true
		b.collision_layer = 0; b.collision_mask = 0
		print("[physguard] NON-FINITE %s %d× in %.0f s → %sQUARANTINED (frozen, no collision) at %s" % [who, h.size(), REPEAT_S, "hold released, " if released else "", xf.origin])
		_logged[k] = now
	elif now - float(_logged.get(k, -1e9)) >= LOG_EVERY_S:
		_logged[k] = now
		print("[physguard] NON-FINITE %s → %sparked at its last good pose %s (%.2f s old)" % [who, "hold released, " if released else "", xf.origin, age])
	parked.emit(b)

## (nanguard-1124) drop every hand on `b` (VR pickups, the desktop / bot hold) the way a lost grip does — true if something held it
static func release_hold(b: RigidBody3D) -> bool:
	var vr_held: bool = b.has_method("is_picked_up") and b.is_picked_up()
	var desk_held: bool = b.get("desktop_held") == true
	if not vr_held and not desk_held: return false
	var ml := Engine.get_main_loop() as SceneTree
	var P = ml.root.get_node_or_null("Props") if ml else null
	if P and P.has_method("_force_drop"): P._force_drop(b)
	if b.has_method("is_picked_up") and b.is_picked_up() and b.has_method("drop"): b.drop()     # (no Props / not my player's hold)
	if b.get("desktop_held") == true:                                                             # another local holder (a bot)
		var pl = Net.world.player if Net.world else null
		if pl and pl.has_method("release_prop"): pl.release_prop(b)
	return true
