class_name Strength
## STRENGTH + WEIGHT (Zeke 10-23: "you also need a strength and weight and all that kind of stuff").
## BONELAB-lite: how much you can lift comes from YOUR BODY — the fitted physique's mass (avatar_physique.gd)
## — scaled the way muscle force scales (∝ mass^⅔), times a personal Strength setting (You tab).
##   one hand  ≈ 16 kg × factor   two hands ≈ 38 kg × factor   (an 80 kg body at Strength 1.0)
##   · heavier than one hand can manage ⇒ needs both hands (VR) — desktop holds count as two hands
##   · heavier than both ⇒ you can't lift it: you can still drag / push it (force-limited, gravity wins)
##   · what you carry slows you down, heavy things lag behind your hands, throws are weaker
##   · YOUR weight presses on what you stand on (seesaws tip, a plank on a ball rolls) — the server applies it
const ONE_HAND_KG := 16.0
const TWO_HAND_KG := 38.0
const G := 9.80665           ## standard gravity, Earth (= project default_gravity)

static func body_kg(player) -> float:
	# (10-31, Zeke 10-29 at the scale: "it reads my avatar at 220 lb — I'm 155 in real life … let me SET my real weight")
	# — your own player: the weight you entered (You tab) wins over the avatar's fitted physique; 0 = use the physique
	if player and player.get("rig_kind") != "bot":
		var wk := float(Settings.get_value("profile", "weight_kg") if Settings.get_value("profile", "weight_kg") != null else 0.0)
		if wk > 1.0: return wk
	var ob = player.get("own_body") if player else null
	if ob and is_instance_valid(ob) and ob.get("physique") and ob.physique.total_mass > 1.0: return ob.physique.total_mass
	return 75.0 * pow(float(Settings.get_value("profile", "height_m")) / 1.75, 3.0)

static func factor(player) -> float:
	return pow(body_kg(player) / 80.0, 2.0 / 3.0) * float(Settings.get_value("profile", "strength"))

static func capacity(player, hands: int) -> float:
	return (ONE_HAND_KG if hands <= 1 else TWO_HAND_KG) * factor(player)

## the most force your arms can put on a held thing (N) — a bit over its weight at capacity, so at the
## limit you can just about hold it up, and past it, it sinks to the floor
static func max_force(player, hands: int) -> float:
	return capacity(player, hands) * G * 1.3

## how much what you carry slows you (1 = not at all)
static func carry_slow(player, held_kg: float) -> float:
	return clamp(1.0 - held_kg / (capacity(player, 2) * 1.6), 0.35, 1.0)

## the weight of someone in the world (server: remote players; any peer: the scale)
static func avatar_kg(remote) -> float:
	var b = remote.get("body") if remote else null
	if b and is_instance_valid(b) and b.get("physique") and b.physique.total_mass > 1.0: return b.physique.total_mass
	return 75.0

## PUSHING THINGS WITH YOUR BODY (physics pass 5; port of Jolt CharacterVirtual's push, MIT — jrouwe):
## the impulse that would bring the contact point up to your walking speed along the contact normal, through the
## prop's EFFECTIVE mass at that point (so a cup is nudged along at your pace, not launched; a crate takes a shove;
## a boulder barely rolls), capped at what your legs can push (max_force, both hands' worth) this tick, and never
## driving it down into the floor. `want` = the velocity you were trying to move at (BEFORE the slide).
## Props someone else simulates are claimed first (Props.claim_now) — then pushed for everyone.
static var _weighed := {}                ## body instance id → the physics frame its weight was last applied
static var weight_contacts := 0          ## (tests) how many standing contacts shared the last weight
static func push_props(cb: CharacterBody3D, want: Vector3, delta: float, player = null, skip: Array = []) -> void:
	if player == null and Net.world: player = Net.world.player
	var fmax: float = max_force(player, 2) if player else 450.0
	# YOUR WEIGHT is ONE force, m·g, per physics step (10-27, spec §6 seesaw): it used to go on at FULL weight for every
	# standing slide contact of every move_and_slide this step (XR Tools moves the body more than once a step; a plank
	# under a capsule gives several contacts) ⇒ 2–4× the player's weight on the seesaw, which forced its hinge off-axis.
	# Now: the standing contacts of this step share m·g (split evenly), and only once per body per physics frame.
	var stand := []
	for i in cb.get_slide_collision_count():
		var c0 := cb.get_slide_collision(i)
		var rb0 := c0.get_collider() as RigidBody3D
		if rb0 == null or rb0 in skip or not ("prop_id" in rb0) or rb0.get_meta("broken", false) or rb0.freeze: continue
		if c0.get_normal().dot(Vector3.UP) > 0.7: stand.append([rb0, c0.get_position()])
	var fr := Engine.get_physics_frames()
	var cid := cb.get_instance_id()
	if not stand.is_empty() and int(_weighed.get(cid, -1)) != fr:
		_weighed[cid] = fr
		if _weighed.size() > 64: _weighed.clear()
		var w_each: float = body_kg(player) * G / float(stand.size())
		weight_contacts = stand.size()
		for sc in stand: (sc[0] as RigidBody3D).apply_force(Vector3(0, -w_each, 0), (sc[1] as Vector3) - (sc[0] as RigidBody3D).global_position)
	for i in cb.get_slide_collision_count():
		var c := cb.get_slide_collision(i)
		var rb := c.get_collider() as RigidBody3D
		if rb == null or rb in skip or not ("prop_id" in rb) or rb.get_meta("broken", false): continue
		if rb.is_picked_up() or rb.get("desktop_held") == true: continue
		var n := c.get_normal()                                     # from the prop toward me
		if n.dot(Vector3.UP) > 0.7:                                 # I'm STANDING on it, not pushing it (bug sweep 3 #2):
			continue                                                # my weight presses on it (above, once per step; the server does that for its own props)
		if rb.freeze:
			if Net.online(): Props.claim_now(rb)                     # someone else's copy: make it mine, push next tick
			continue
		var st := PhysicsServer3D.body_get_direct_state(rb.get_rid())
		if st == null: continue
		var r := c.get_position() - (rb.global_position + st.center_of_mass)
		var v_contact := rb.linear_velocity + rb.angular_velocity.cross(r)
		var dv := -(want - v_contact).dot(n) * 0.9
		if dv <= 0.0: continue                                      # moving apart
		var j := r.cross(n)
		var inv_eff: float = (st.inverse_inertia_tensor * j).dot(j) + 1.0 / max(rb.mass, 0.01)
		var imp: float = min(dv / inv_eff, fmax * delta)
		var w := -n * imp
		var down := w.dot(Vector3.UP)
		if down < 0.0: w -= down * Vector3.UP                       # don't shove it into the floor
		rb.apply_impulse(w, c.get_position() - rb.global_position)
