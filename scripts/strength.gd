class_name Strength
## STRENGTH + WEIGHT (Zeke 10-23: "you also need a strength and weight and all that kind of stuff").
## BONELAB-lite: how much you can lift comes from YOUR BODY — the fitted physique's mass (avatar_physique.gd)
## — scaled the way muscle force scales (∝ mass^⅔), times a personal Strength setting (You tab).
## (carry-1105, Zeke 11-05: "one person could hold about 155 lbs (~70 kg) but you'd be very slow and couldn't hold it for
## long") — EVERY number is in ONE per-avatar StrengthProfile (strength_profile.gd; DEFAULT = a human); this file is the maths.
##   one hand lifts ≈ 32 kg × factor   two hands ≈ 78 kg × factor   (an 80 kg body at Strength 1.0; it was 16 / 38 × 1.3)
##   · heavier than one hand can manage ⇒ needs both hands (VR) — desktop holds count as two hands
##   · heavier than both ⇒ you can't lift it: you can still drag / push it (force-limited, gravity wins)
##   · what you carry slows you down (near the limit: a crawl), heavy things lag behind your hands, throws are weaker
##   · holding something heavy TIRES you (endurance, Rohmert's curve): a 70 kg lift lasts seconds, a can forever; spent ⇒
##     it drops, and you're weaker for a while
##   · co-op: everyone's lifts add up (props.gd's lift gate) — each player tires on their own share
##   · YOUR weight presses on what you stand on (seesaws tip, a plank on a ball rolls) — the server applies it
const G := 9.80665           ## standard gravity, Earth (= project default_gravity)
## capacity × LIFT_HEADROOM = the lift (the heaviest thing those hands get off the ground) — the force limit is exactly that
## weight (max_force), and props.gd's co-op lift gate is Σ capacity × the same 1.3. capacity stays the unit the rest of the
## game (and the co-op wire's per-hand kg) has always used.
const LIFT_HEADROOM := 1.3
static var DEFAULT := StrengthProfile.new()

## the strength profile of a player / remote avatar / bot: its own (`strength_profile` on it, or on its avatar body), else a human
static func profile(player) -> StrengthProfile:
	if player == null or not is_instance_valid(player): return DEFAULT
	var sp = player.get("strength_profile")
	if sp is StrengthProfile: return sp
	for k in ["own_body", "body"]:
		var b = player.get(k)
		if b is Object and is_instance_valid(b):
			sp = b.get("strength_profile")
			if sp is StrengthProfile: return sp
	return DEFAULT

static func body_kg(player) -> float:
	# (10-31, Zeke 10-29 at the scale: "it reads my avatar at 220 lb — I'm 155 in real life … let me SET my real weight")
	# — your own player: the weight you entered (You tab) wins over the avatar's fitted physique; 0 = use the physique
	if player and player.get("rig_kind") != "bot":
		var wk := float(Settings.get_value("profile", "weight_kg") if Settings.get_value("profile", "weight_kg") != null else 0.0)
		if wk > 1.0: return wk
	var ob = player.get("own_body") if player else null
	if ob and is_instance_valid(ob) and ob.get("physique") and ob.physique.total_mass > 1.0: return ob.physique.total_mass
	return 75.0 * pow(float(Settings.get_value("profile", "height_m")) / 1.75, 3.0)

## your strength vs the profile's reference body (body mass^⅔ × the Strength setting), before tiredness
static func fresh_factor(player) -> float:
	return pow(body_kg(player) / profile(player).body_kg, 2.0 / 3.0) * float(Settings.get_value("profile", "strength"))

static func factor(player) -> float:
	return fresh_factor(player) * fatigue_k(player)

## the most those hands can LIFT (kg) — past it, it stays on the ground
static func lift_kg(player, hands: int) -> float:
	var sp := profile(player)
	return (sp.lift_one_kg if hands <= 1 else sp.lift_two_kg) * factor(player)

static func capacity(player, hands: int) -> float:
	return lift_kg(player, hands) / LIFT_HEADROOM

## the most force your arms can put on a held thing (N) — the weight of your lift: at the limit you can just about hold it
## up, and past it, it sinks to the floor
static func max_force(player, hands: int) -> float:
	return capacity(player, hands) * G * LIFT_HEADROOM

## how much what you carry slows you (1 = not at all; near your two-hand lift: profile.walk_min)
## the most your legs + body push with (N) — Strength.push_props and the server's body-proof pushes
static func push_force(player) -> float:
	var sp := profile(player)
	return sp.push_kg * pow(body_kg(player) / sp.body_kg, 2.0 / 3.0) * float(Settings.get_value("profile", "strength")) * G

static func carry_slow(player, held_kg: float) -> float:
	return profile(player).walk_at(held_kg / maxf(lift_kg(player, 2), 1.0))

## how stiffly a held `kg` follows those hands (1 = crisp; profile.lag_min at their lift) — × the hold's catch-up rates
static func lag_k(player, kg: float, hands: int) -> float:
	return profile(player).lag_at(kg / maxf(lift_kg(player, hands), 0.1))

## ── ENDURANCE (carry-1105) ── one budget per player (0..1). Every hold tick reports the weight it actually CARRIES (exert);
## a physics frame's reports add up (two things in two hands tire you as their sum), and the frame's total drains the budget at
## 1 / profile.endure_s(total / your fresh two-hand lift) per second. Time with nothing reported (or below endure_free)
## refills it. Tests drive the clock: Strength.test_now (seconds, ≥ 0) + test_frame.
static var _endure := {}               ## player instance id → {e, t, fr, load, dt, spent}
static var test_now := -1.0
static var test_frame := -1
## the PHYSICS clock, not the wall clock: ticks run in bursts (a 20 fps render frame runs 4–5 of them back to back), and with
## the wall clock the gaps between bursts counted as rest — a 70 kg hold in the sim headset drained at ¼ speed (xr/carry X5)
static func _now() -> float:
	return test_now if test_now >= 0.0 else float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
static func _frame() -> int:
	return test_frame if test_frame >= 0 else Engine.get_physics_frames()

static func _st(player) -> Dictionary:
	var id: int = player.get_instance_id() if player is Object and is_instance_valid(player) else 0
	var s = _endure.get(id)
	if s == null:
		if _endure.size() > 64: _endure.clear()
		s = {"e": 1.0, "t": _now(), "fr": _frame(), "load": 0.0, "dt": 0.0, "spent": false}
		_endure[id] = s
	var fr := _frame()
	if fr != int(s.fr):                                  # close the last frame: its load for its tick, then rest until now
		var now := _now()
		var gap: float = clampf(now - float(s.t), 0.0, 3600.0)
		var busy: float = minf(float(s.dt), gap)
		var sp := profile(player)
		var lift: float = maxf(sp.lift_two_kg * fresh_factor(player), 1.0)
		var f: float = float(s.load) / lift
		var e: float = float(s.e)
		if f > sp.endure_free: e -= busy / sp.endure_s(f)
		else: e += busy * (1.0 - f / sp.endure_free) / sp.recover_s
		e += (gap - busy) / sp.recover_s
		s.e = clampf(e, 0.0, 1.0)
		if float(s.e) <= 0.0: s.spent = true
		elif bool(s.spent) and float(s.e) >= sp.spent_until: s.spent = false
		s.load = 0.0; s.dt = 0.0; s.fr = fr; s.t = now
	return s

## a hold tick: `kg` = the weight this hold actually carries (not what the floor holds up). → the budget left (0 = it just ran
## out: drop it). Only an EMPTY budget drops things — while still "spent" (weaker) you can grab again at once (xr/carry X6: a
## "spent ⇒ 0" here dropped every new grab, even a can, for the ~15 s until the budget was back past spent_until)
static func exert(player, kg: float, delta: float) -> float:
	var s := _st(player)
	s.load = float(s.load) + maxf(kg, 0.0); s.dt = maxf(float(s.dt), delta)
	return float(s.e)

## the budget left (0..1), refilled up to now
static func endurance(player) -> float:
	return float(_st(player).e)

static func is_spent(player) -> bool:
	return bool(_st(player).spent)

## tiredness on your strength: 1, except after giving out — profile.spent_strength rising back as the budget refills
static func fatigue_k(player) -> float:
	var s = _endure.get(player.get_instance_id() if player is Object and is_instance_valid(player) else 0)
	if s == null or not bool(s.spent): return 1.0
	var sp := profile(player)
	return lerpf(sp.spent_strength, 1.0, clampf(float(s.e) / maxf(sp.spent_until, 0.01), 0.0, 1.0))

## (tests) a fresh budget
static func endure_reset(player = null) -> void:
	if player == null: _endure.clear()
	else: _endure.erase(player.get_instance_id())

## the weight a held body is carried with THIS tick: its weight minus what its contacts hold up (the floor under a boulder
## you're gripping, the table a crate rests on) — the last step's contact impulses. Needs contact reporting on (Impacts).
static func carried_kg(rb: RigidBody3D, st: PhysicsDirectBodyState3D, delta: float) -> float:
	if rb == null or st == null or delta <= 0.0: return 0.0
	var g: Vector3 = st.total_gravity
	var gl := g.length()
	if gl < 1e-3: return 0.0                              # floating (no gravity on it): nothing to carry
	var up := -g / gl
	var support := 0.0
	for i in st.get_contact_count(): support += st.get_contact_impulse(i).dot(up)
	return clampf(rb.mass - maxf(support, 0.0) / delta / gl, 0.0, rb.mass)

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
	var fmax: float = push_force(player) if player else 450.0      # (carry-1105: the profile's push, not the 78 kg lift)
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
		for sc in stand: PhysSafe.force_at((sc[0] as RigidBody3D), Vector3(0, -w_each, 0), (sc[1] as Vector3) - (sc[0] as RigidBody3D).global_position, "strength.gd:push_props")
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
		PhysSafe.impulse_at(rb, w, c.get_position() - rb.global_position, "strength.gd:push_props")
