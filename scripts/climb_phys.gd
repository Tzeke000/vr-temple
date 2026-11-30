class_name ClimbPhys extends RefCounted
## ── 6A PHYSICS CLIMBING THE BONELAB / B&S WAY (climb6a-1114) ── the pure maths + the one integrator the game and the tests share.
## Source: research/bonelab_bas_physics_internals_2026-11-13.md §1.4 (B&S RagdollHandClimb), §2.1–2.2 (BONELAB PhysHand muscles),
## §4 item 1 ("who moves whom"), item 7 (grab affordance haptic); bonelab_bas_deep_2026-11-13.md §2 (dangle, mantle, load).
##
## WHO MOVES WHOM: holding something STATIC (a hold, a ledge, a bar) the hand can't move the world, so the hold drives the BODY to
## the grip instead (B&S's second joint: body → grip, target = the controller in the body frame). XR Tools' climb did that
## KINEMATICALLY (the body teleported 1:1 to the hand, any weight, forever). Now it's a FORCE, through the SAME muscles a held prop
## uses (hand_phys.gd: BONELAB's directional limits, × your Strength):
##   · per hand: a spring-damper toward "controller back on the grip" (ω, ζ) + its share of your weight, the force the HAND puts on
##     the grip clamped per component in the shoulder frame (pulling DOWN on a bar = press-down 1.33× lift; pulling yourself in =
##     pull 4×) ⇒ the body follows your pull only as fast as your arms can lift it.
##   · ⇒ HANGING holds a normal body (2 hands × 1.33 × half the two-hand lift ≈ 1020 N > 785 N for 80 kg); a PULL-UP succeeds for a
##     normal avatar and fails for a weak one (Strength 0.75 ⇒ < body weight: you hang, you can't rise). One arm can't pull you up.
##   · ARM LENGTH: the shoulder never gets further than ARM_LEN from the grip (B&S: linear limit = arm length from the shoulder) — a
##     hard limit like a rope: what the muscles can't hold, the straight arm does. You hang at arm length.
##   · ONE pinned grip in the AIR can't push the body SIDEWAYS (a point grip only lengthens/shortens the arm; the wrist gives
##     ≤ WRIST_N) ⇒ the body SWINGS like a pendulum and a swing CARRIES MOMENTUM; letting go keeps the velocity (no XR Tools fling
##     multiplier or forward push). Two grips can push sideways only along the line between them. Feet on the ground / on a wall
##     give the full 3-D follow (the body has something to push against).
##   · FEET: on the ground = 1 (the legs carry you), smearing on a wall face = WALL_FOOT (the legs carry half) — what's left is the
##     hands' share. DANGLE (BONELAB CheckDangle): hands' support > 0.8 and feet < 0.2 ⇒ the legs hang limp (no step-up / leg
##     catch — they already stand down while climbing) and each hand carries its share of your body kg.
##   · ENDURANCE: hanging costs Strength's Rohmert budget: the hands' carried kg ÷ DOWN_K (the strong direction) through
##     Strength.exert ⇒ an 80 kg body hangs two-handed ≈ 26 s fresh. Empty ⇒ the grip gives out.
## ── 7A (h7a-hands-1115, Zeke 11-15 22:40 "one hand MUST hold full weight") ── SUPPORT vs MOTION, like BONELAB / B&S:
##   · the hand's share of my WEIGHT is SUPPORT: it is NOT clamped by the muscles (BONELAB PhysHand.ApplyForce adds the load term
##     back AFTER MuscleClamp; B&S climbing grip cap 2000 N per hand = 2.5× an 80 kg body) ⇒ ONE hand holds the whole body,
##     forever (neither game has a climbing stamina/fatigue — research/7a_hands_climb_scope_rea_2026-11-15.md §2.1).
##     SUPPORT_MAX × body weight per hand is the only ceiling (B&S margin 2.5).
##   · only the MOTION (the spring toward "controller back on the grip" + its damper) goes through the directional muscles ×
##     Strength ⇒ Strength sets HOW FAST you pull up (a weak avatar rises slower), never whether you hang.
##   · ⇒ hand-over-hand works: let go with one hand, reach, grab — the other hand holds you meanwhile.
##   · ENDURANCE no longer drains while hanging (hang_endurance = false; IRIS_CLIMB_ENDURE=1 turns the old Rohmert hang timer back
##     on, e.g. for a temple challenge). The arm-length rope stays, but with the weight held it should rarely engage.
## Off-switch (client env, for headset A/B): IRIS_CLIMBPHYS=0 ⇒ XR Tools' kinematic climb.

static var enabled := OS.get_environment("IRIS_CLIMBPHYS") != "0"
static var haptic_on := OS.get_environment("IRIS_CLIMBHAPTIC") != "0"

const OMEGA := 22.0             ## rad/s the body follows the hand at (≈ 3.5 Hz; crisp — it was 1:1 kinematic). Force-capped anyway.
const ZETA := 1.0
const ARM_LEN := 0.72           ## m, shoulder → palm at full stretch (× tracking scale). A little over a real 0.62–0.68 arm:
                                ## the shoulder is estimated from the head, and a too-short limit would yank the body up into a
                                ## player whose real reach is longer.
const SHOULDER_DOWN := 0.22     ## m below the eyes
const SHOULDER_SIDE := 0.18     ## m left/right of the eyes
const WRIST_N := 25.0           ## N sideways a single pinned grip can push the body with: BONELAB's wrist torque cap 30 (N·m)
                                ## over a ~1.2 m grip→hips lever. (10 vs 30 N: the same swing decay in unit S2 — a swing loses its
                                ## speed to the ARMS' radial damping + the straight-arm catch at the bottom, where the arms can't
                                ## hold mg + mv²/L, not to the wrist.)
const CORE_C := 3.0             ## 1/s — the CORE steadies a small sway: sideways velocity damping (hips/trunk tension) …
const CORE_N := 40.0            ## … ≤ this N per hand …
const CORE_SLOW := 0.5          ## … full below this sideways speed (m/s), fading to nothing at CORE_FAST: a sway I didn't make
const CORE_FAST := 1.2          ## settles in ~1 s (comfort), a swing I BUILT keeps its momentum. (Without it the real rig hung off a
                                ## grab 15 cm in front of the shoulders swayed ±11 cm forever — unit climb6a_rig R2b.)
const WALL_FOOT := 0.5          ## the share of your weight your feet carry smearing on a wall face
const DANGLE_HANDS := 0.8       ## BONELAB CheckDangle: hands' support above this …
const DANGLE_FEET := 0.2        ## … and feet below this ⇒ dangling
const FALL_MAX := 6.0           ## m/s — while gripping, the body never moves faster than this (comfort: no snap)
const SUPPORT_MAX := 2.5        ## × body weight: the most WEIGHT one gripping hand can carry (B&S climbingForceMaxPosition 2000 N
                                ## ÷ 785 N for 80 kg). (7A) Weight support is outside the muscle clamp — see the header.
static var hang_endurance := OS.get_environment("IRIS_CLIMB_ENDURE") == "1"   ## (7A) off: hanging never tires you (BONELAB/B&S)
static var support_unclamped := OS.get_environment("IRIS_CLIMB_SUPPORT") != "0"  ## (7A) 0 ⇒ the 6A all-clamped model (A/B only)

## the shoulder points for a head transform (yaw only): [left, right]
static func shoulders(eye: Vector3, fwd: Vector3, scale := 1.0) -> Array:
	var f := Vector3(fwd.x, 0.0, fwd.z)
	if f.length() < 1e-4: f = Vector3.FORWARD
	var r := f.normalized().cross(Vector3.UP).normalized()
	var c := eye + Vector3.DOWN * SHOULDER_DOWN * scale
	return [c - r * SHOULDER_SIDE * scale, c + r * SHOULDER_SIDE * scale]

## the core damper's weight at a sideways speed: 1 below CORE_SLOW → 0 at CORE_FAST
static func core_k(vt: float) -> float:
	return clampf(1.0 - (vt - CORE_SLOW) / (CORE_FAST - CORE_SLOW), 0.0, 1.0)

## the per-hand lift limit (N) of a player gripping with `n` hands: one hand = its one-hand lift; two = half the two-hand lift
## each (the same split body6a's support hand uses)
## (finish6a-1114) × the player's joint-force multiplier stack (HandPhys.jf_mult — B&S: the force cap scales with the position M)
static func hand_cap(player, n: int) -> float:
	var base: float = Strength.max_force(player, 1) if n <= 1 else Strength.max_force(player, 2) * 0.5
	return base * HandPhys.jf_mult(player).x

## THE FORCES. hands: Array of {grip, ctrl, shoulder, cap, vh} (world; vh = the grip's own velocity). v = the body's velocity,
## M = body kg, fwd = facing, foot = 0..1 of the weight the legs carry, g = gravity magnitude.
## → {f: [per-hand force ON THE BODY], total, support: [per-hand share of the body weight it carries], hang_kg, dangle}
static func forces(hands: Array, v: Vector3, M: float, fwd: Vector3, foot: float, g := 9.80665) -> Dictionary:
	var n := hands.size()
	var mb := HandPhys.muscle_basis(fwd)
	var out := []; var sup := []; var total := Vector3.ZERO
	var share: float = (1.0 - clampf(foot, 0.0, 1.0)) / float(maxi(n, 1))
	var free := foot <= DANGLE_FEET
	for i in n:
		var h: Dictionary = hands[i]
		var d: Vector3 = h.grip - h.ctrl                                    # how far the BODY must move to put the hand back on the grip
		if free:
			# a pinned grip in the air: the arm only changes its LENGTH, so the radial error is the arm length I'm holding
			# (shoulder → controller) vs the one I have (shoulder → grip) — NOT the radial share of the hand's offset: a
			# constant sideways palm-vs-controller offset (the pickup sits on the palm, 5 cm off the controller) projected
			# onto a slanted arm pumped the body UP forever on the real rig (unit climb6a_rig R2b: +1.49 m in 2 s)
			var rin: Vector3 = (h.grip as Vector3) - (h.shoulder as Vector3)
			if rin.length() > 1e-3:
				var l_now := rin.length()
				rin = rin / l_now
				var l_want := ((h.ctrl as Vector3) - (h.shoulder as Vector3)).length()
				d = (d - rin * d.dot(rin)) + rin * (l_now - l_want)
		var vh: Vector3 = h.get("vh", Vector3.ZERO)
		var fs: Vector3 = (M / float(n)) * (OMEGA * OMEGA * d) + Vector3.UP * (M * g * share)     # spring + my weight share
		var fd: Vector3 = -(M / float(n)) * (2.0 * ZETA * OMEGA * (v - vh))                       # damper
		var fw: Vector3 = fs + fd
		if free:                                                            # a pinned grip in the air: radial + the wrist + the core
			var r: Vector3 = (h.shoulder as Vector3) - (h.grip as Vector3)
			if r.length() > 1e-3:
				r = r.normalized()
				var rad := r * fw.dot(r)
				var keep := Vector3.ZERO
				var e := Vector3.ZERO
				if n == 2:                                                  # two grips: sideways along the line between them
					e = ((hands[1 - i].grip as Vector3) - (h.grip as Vector3))
					e = e - r * e.dot(r)
					e = e.normalized() if e.length() > 0.05 else Vector3.ZERO
					keep = e * fw.dot(e)
				var ts: Vector3 = fs - r * fs.dot(r) - e * fs.dot(e)
				var vt: Vector3 = (v - vh) - r * (v - vh).dot(r) - e * (v - vh).dot(e)
				var core: Vector3 = -(M / float(n)) * CORE_C * core_k(vt.length()) * vt
				fw = rad + keep + ts.limit_length(WRIST_N) + core.limit_length(CORE_N)
		# (7A) the weight share this hand carries, as it appears in fw (in the air only along the arm / the bar line — the
		# sideways part of gravity is the pendulum's, the wrist's WRIST_N handles it)
		var wsup := Vector3.UP * (M * g * share)
		if free:
			var ra: Vector3 = (h.shoulder as Vector3) - (h.grip as Vector3)
			if ra.length() > 1e-3:
				ra = ra.normalized()
				var ea := Vector3.ZERO
				if n == 2:
					ea = ((hands[1 - i].grip as Vector3) - (h.grip as Vector3))
					ea = ea - ra * ea.dot(ra)
					ea = ea.normalized() if ea.length() > 0.05 else Vector3.ZERO
				wsup = ra * wsup.dot(ra) + ea * wsup.dot(ea)
		if not support_unclamped: wsup = Vector3.ZERO
		var fh := -fw                                                       # what the hand puts on the grip
		var fm := fh + wsup                                                 # … minus the weight it carries = the MOTION part
		var fcm: Vector3 = HandPhys.muscle_clamp(fm, mb, float(h.cap)) if HandPhys.dirstr else fm.limit_length(float(h.cap))
		var fc := (fcm - wsup).limit_length(SUPPORT_MAX * M * g + float(h.cap))
		var fb := -fc
		out.append(fb); total += fb
		sup.append(maxf(fb.y, 0.0) / maxf(M * g, 1e-3))
	# the LEGS: smearing on a wall face they carry their share (on the ground the floor's collision does it, not a force)
	var legs := Vector3.UP * (M * g * foot) if foot > 0.0 and foot < 1.0 else Vector3.ZERO
	total += legs
	var hs := 0.0
	for s in sup: hs += float(s)
	return {"f": out, "legs": legs, "total": total, "support": sup, "hang_kg": hs * M, "dangle": hs > DANGLE_HANDS and foot < DANGLE_FEET}

## the body's velocity after a tick of those forces + gravity (the climb is exclusive: XR Tools' gravity is off while it runs)
static func accel(v: Vector3, total: Vector3, M: float, dt: float, g := 9.80665) -> Vector3:
	var nv := v + (total / maxf(M, 1.0) + Vector3.DOWN * g) * dt
	return nv.limit_length(FALL_MAX)

static var last_hit: Object = null      ## (tests) what the climbing body last bumped into
## move a CharacterBody3D by v·dt, sliding on what it hits. → the velocity left after the slides
static func move(body: CharacterBody3D, v: Vector3, dt: float) -> Vector3:
	var motion := v * dt
	for _k in 3:
		if motion.length() < 1e-6: break
		var col := body.move_and_collide(motion)
		if col == null: break
		last_hit = col.get_collider()
		var nrm := col.get_normal()
		if v.dot(nrm) < 0.0: v = v.slide(nrm)
		motion = col.get_remainder().slide(nrm)
	return v

## ARM LENGTH: pull the body back so no shoulder is further than `arm` from its grip; the outward velocity is removed (a straight
## arm is a rope). shoulders/grips: per hand. → [velocity, how far the body was pulled]
static func arm_limit(body: CharacterBody3D, v: Vector3, shoulders_: Array, grips: Array, arm: float) -> Array:
	var moved := Vector3.ZERO
	for i in grips.size():
		var s: Vector3 = (shoulders_[i] as Vector3) + moved
		var gp: Vector3 = grips[i]
		var off := s - gp
		if off.length() <= arm: continue
		var u := off.normalized()
		var corr := (gp + u * arm) - s
		var col := body.move_and_collide(corr)
		moved += corr if col == null else corr - col.get_remainder()
		var vo := v.dot(u)
		if vo > 0.0: v -= u * vo
	return [v, moved]

## the mantle's press ratio: what the gripping arms can press down with ÷ the weight they'd have to lift (≥ 1 ⇒ you can push
## yourself up onto the ledge; < 1 ⇒ a weak avatar hangs there)
static func press_ratio(caps: Array, M: float, foot: float, g := 9.80665) -> float:
	var f := 0.0
	for c in caps: f += float(c) * HandPhys.DOWN_K
	return f / maxf((1.0 - clampf(foot, 0.0, 0.95)) * M * g, 1.0)

## endurance: the kg Strength.exert should see for a hang (hands' carried kg in the STRONG direction: ÷ press-down)
static func endure_kg(hang_kg: float) -> float:
	return hang_kg / HandPhys.DOWN_K

## … per hand: the WEAKEST hand sets the pace — its load (÷ press-down) against what that hand can hold (half the two-hand
## lift when both grip, the one-hand lift alone) — returned as the kg on Strength.exert's scale (× the fresh two-hand lift).
## Two hands sharing a hang = endure_kg(total) exactly; ONE arm carrying it all tires in seconds (Rohmert at ≥ 100 %).
## kgs: per gripping hand; lift1 / lift2 = the fresh one- / two-hand lift (kg)
static func endure_kg_hands(kgs: Array, lift1: float, lift2: float) -> float:
	var n := kgs.size()
	if n == 0: return 0.0
	var cap: float = lift1 if n == 1 else lift2 * 0.5
	var f := 0.0
	for k in kgs: f = maxf(f, float(k) / HandPhys.DOWN_K / maxf(cap, 1.0))
	return f * lift2

## ── item 7: the grab-affordance loop (B&S: 0.5 intensity, 0.5 s period for a grab grip, 0.2 s for a pinch). → pulse now?
const AFFORD_AMP := 0.5
const AFFORD_PERIOD := 0.5
const AFFORD_PINCH_PERIOD := 0.2
const AFFORD_REACH := 0.08      ## m — a climbable within this of the palm = "you could hold on here"
static func afford_tick(timer: float, available: bool, dt: float, period := AFFORD_PERIOD) -> Array:
	if not available: return [0.0, false]
	var t := timer - dt
	if t <= 0.0: return [period, true]
	return [t, false]
