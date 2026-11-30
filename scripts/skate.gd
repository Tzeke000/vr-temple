extends RefCounted
## ICE SKATING — the pure maths (6C ice W8, list: none). No nodes: ice_skate.gd (the trail node: server-validated sections,
## persistence, melt) and power_web_vr.gd (the rig: toggle, the movement, the view) call these; unit/skate_unit.gd pins them.
## THE plan research/water_ice_plan_2026-11-14.md §W8; Zeke's 11-14 answers OVERRIDE it (research/zeke_specs/water_ice_
## decisions_2026-11-14.txt): Q2 B+Y toggles skating (W7's chord) · Q3 the LEFT stick = skating speed, jets at FIXED power ·
## Q4 REAL upside-down LOOPS with the VIEW rotating with the traversal; too slow ⇒ you slide / roll back and try again.
##
## THE MODEL. A skater rides a TRAIL: a polyline of nodes {p, t, n} every SEC_LEN (p = the ice's top surface under the feet,
## t = the travel direction, n = the ice's up, banked). Between two nodes = one SECTION (a box SEC_W × SEC_H × SEC_LEN, its top
## face through the nodes). Moving forward past the trail's end lays new sections; moving backward follows the trail back.
##   STEERING — the head's gaze, through a CRITICALLY DAMPED vector filter (GAZE_TAU_S), is the direction the trail bends
##     toward. The bend rate is capped by the curvature limit (κ ≤ K_MAX, a radius ≥ 4 m) AND an angular-rate cap
##     (OMEGA_MAX — the view rotates with the trail, so this IS the max view pitch/yaw rate). The frame is PARALLEL-TRANSPORTED
##     (rotated about t × d), so looking "up" in your own (rolling) view keeps bending the trail up: hold it and you loop.
##     A gentle RIGHTING (RIGHT_RATE) rolls the frame back into the vertical plane — toward upright OR toward fully inverted,
##     whichever is nearer — so a loop stays a loop and mixed turns don't leave you skewed.
##   BANKING — b = atan(v²κ_lat / g), clamped to BANK_MAX, approached at ≤ BANK_RATE (no snaps).
##   CONTACT (loops) — the ice can only PUSH: N/m = v²(κ⃗·n) + g·n_y. You stay on while N/m ≥ STICK_MARGIN; below it you
##     DETACH and fall (momentum kept). Below the loop's equator gravity pins you, so a slow skater instead runs out of speed,
##     the speed goes NEGATIVE and you SLIDE BACK down your own trail — Zeke's "slide or roll backward and try again".
##   SPEED — the left stick (Q3): forward = +ACC (up to V_STICK_MAX), centre = coast (ice friction MU·N), back = BRAKE; plus
##     gravity along the slope and the jets' fixed thrust along t; hard cap V_HARD_MAX.
##   LOOPS OFF (setting water.skate_loops=false, or view roll off) — the pitch is clamped to ±PITCH_MAX_NOLOOP and the frame
##     is kept upright (no inversion, no camera roll): the plan's original comfort fallback, for the A/B.
const G := 9.8
const SEC_LEN := 0.5                   ## m, one section's length [tune]
const SEC_W := 1.1                     ## m [tune] (7A §5: was 0.7 — wide enough that ANY avatar's feet are on it in a bank, and a
                                       ## landing (try_land) finds it; the body still rides the centreline)
const SEC_H := 0.12                    ## m, the slab's thickness (its TOP face is the skating surface)
const ACC := 3.5                       ## m/s², full left stick forward [tune] (7A: was 3.0)
const MU := 0.015                      ## ice friction coefficient (× the normal force) [tune] (7A §5 Zeke "low but REAL ice
                                       ## friction": was 0.03. Real steel-on-ice blades measure ~0.003–0.007 (+ ploughing); neither
                                       ## BONELAB nor B&S has skating — research/ has no number to copy — so 0.015 = "slippery, you
                                       ## still slow down": coasting from 10 m/s runs ~340 m)
const BRAKE := 6.0                     ## m/s², full left stick back [tune]
const V_STICK_MAX := 16.0              ## the stick accelerates you up to this [tune] (7A §5 "higher top speed": was 14)
const V_SPRINT_MAX := 24.0             ## SPRINT (arm swing OR the left-stick click — the run gait's own two inputs): the stick
                                       ## accelerates you up to this instead, at ACC_SPRINT [tune; Zeke 11-15 21:16]
const ACC_SPRINT := 6.0                ## m/s² while sprinting [tune]
const SPRINT_SWING_MS := 1.0           ## hand speed (movement_armswing.swing, m/s smoothed) that counts as an arm-swing sprint
const V_HARD_MAX := 30.0               ## descents / jets / sprint may go past V_STICK_MAX, never past this (was 22)
const STICK_DEAD := 0.2                ## |stick y| below this = coast
const GAZE_TAU_S := 0.45               ## the critically damped gaze filter's time constant [tune; H12]
const STEER_K := 4.0                   ## 1/s: how fast the trail turns toward the FILTERED gaze (before the caps)
const K_MAX := 0.25                    ## 1/m: curvature cap (radius ≥ 4 m) [tune]
const OMEGA_MAX := deg_to_rad(120.0)   ## rad/s: the trail's (and so the VIEW's) max turn rate — the comfort cap [tune; H11]
const BANK_MAX := deg_to_rad(30.0)     ## [tune] (7A §5: was 50° — the BODY never banks (comfort, the view stays upright) so a
                                       ## steep slab tilted away from the feet: "the ice banks on its own", hard banks threw him off)
const BANK_RATE := deg_to_rad(60.0)    ## rad/s: banking (and the view's roll from it) changes no faster than this
const RIGHT_RATE := deg_to_rad(30.0)   ## rad/s: the righting roll back into the vertical plane
const PITCH_MAX_NOLOOP := deg_to_rad(60.0)   ## loops OFF: |pitch| ≤ this (the plan's ±60°)
const STICK_MARGIN := 0.5              ## m/s²: the TOLERANCE of the contact rule — you leave the ice only when it would have to PULL
                                       ## harder than this (N/m < −0.5): zero push (a straight vertical dive, a wall ride) keeps you on;
                                       ## the tolerance absorbs section-seam noise. A loop's top: v²κ ≥ g − 0.5 (loop_top_min_speed)
const GAZE_GLANCE_MAX_DEG := 10.0      ## (tests) a 0.2 s glance moves the heading less than this
## DEAD ZONES (7A §5, Zeke 11-15 21:19 "a dead zone on looking up/down so small head nods keep the trail LEVEL"): the gaze's
## elevation / azimuth IN THE HEAD FRAME (z = travel) inside these angles = no bend at all; outside, only the EXCESS bends (soft:
## no jump at the edge). Pitch wide (a nod), yaw narrow (he said no smoothing for steering — this only eats jitter).
const PITCH_DEAD := deg_to_rad(14.0)
const YAW_DEAD := deg_to_rad(4.0)
## NEVER BELOW GROUND (7A §5 ★, Zeke fell through the world 6+ times: looking down drove the trail — and the body that rides it
## kinematically — through the floor). ground_fn (rig: a ray down; tests: a lambda) gives the ground height under a point
## (NAN = none). The ice's TOP stays ≥ ground + GROUND_CLEAR; a dive pulls out in time (the pull-out height at the steepest
## bend the server accepts); terrain rising faster than that bend ⇒ the trail ENDS (ground_block) and you come off onto
## real physics (move_and_slide, never through anything) — a new trail starts from the ground.
const GROUND_CLEAR := 0.04
const GROUND_TURN := 0.3               ## rad/m: the bend used to clear the ground (≤ K_MAX × TURN_SLACK — section_refusal's "too sharp")
const PULL_MARGIN := 0.35              ## m: the pull-out starts this much higher than geometry needs (filter lag, ground noise)
## JUMP on the ice (7A §5: "A does nothing on the ice"): off the ice along its up at this speed; the trail stays, you land back
## on it (LAND_GRACE_S) or on the ground (a new trail)
const JUMP_V := 4.5
const HOP_MAX_S := 2.0                 ## a jump is a HOP: the trail keeps laying STRAIGHT under me (no mid-air steering) at my speed
                                       ## along it for up to this long, so I land back on my own ice (at speed I'd land past its end)
# ---- server validation slack
const JOIN_TOL_M := 0.05               ## a section starts within this of the previous one's end
const LEN_TOL_M := 0.06
const FIRST_REACH_M := 2.5             ## a chain's first section within this of the skater's last known feet
const TURN_SLACK := 1.3                ## × the per-section turn the caps allow
const BANK_SLACK := deg_to_rad(5.0)
const RATE_BURST := 40.0               ## sections allowed in a burst above the speed budget (7A sk2: was 8 — but the client SENDS in
                                       ## batches of up to 16 (ice_skate lay: every 0.1 s or 16) and the server cuts a batch at 32: at
                                       ## 30 m/s one 0.2 s hitch / two jittered batches arriving together = 12–32 sections at once ⇒
                                       ## "too fast" ⇒ the trail ended under a LEGAL skater = a drop. 40 ≥ one full 32 batch + slack;
                                       ## the long-run budget (per_s, 75/s = 37.5 m/s) still catches a forged speed)
const RATE_SLACK := 1.25               ## × V_HARD_MAX / SEC_LEN per second
# ---- persistence (spec: by DISTANCE to a Water-equipped player, never by path age)
const TRAIL_R := 8.0                   ## m [tune; the spec's 10 m was an example]
const TRAIL_MELT_DELAY_S := 3.0
const TRAIL_MELT_S := 5.0
const MAX_SEC_PLAYER := 400
const MAX_SEC_WORLD := 1200
const SEC_WATER_U := 0.02              ## water units per section (what it melts into; free ice, Q14) (7A: was 0.05 — fewer puddles)
const PERSIST_HZ := 5.0

# ================================================================ steering
## a new gaze filter state (f = the filtered direction, fv = its rate), primed on `dir`
static func gaze_new(dir: Vector3) -> Dictionary:
	return {"f": dir.normalized(), "fv": Vector3.ZERO}

## the critically damped filter: f'' = ω0²(g − f) − 2ω0 f', ω0 = 1/τ (semi-implicit Euler; stable at any VR dt)
## ASYMMETRIC (in the head frame, z = travel): a gaze moving AWAY from the travel direction (a turn starting — or a glance) is
## smoothed with τ = GAZE_TAU_S; a gaze coming BACK toward it (the turn ending) with GAZE_TAU_REL_S. A glance is rejected
## twice over (slow onset, fast return) and a loop / a turn stops where you look instead of overshooting by the filter's lag.
const GAZE_TAU_REL_S := 0.1
static func gaze_step(st: Dictionary, gaze: Vector3, dt: float, tau := GAZE_TAU_S) -> Vector3:
	var f: Vector3 = st.f; var fv: Vector3 = st.fv
	if gaze.normalized().z > f.normalized().z + 1e-4: tau = minf(tau, GAZE_TAU_REL_S)   # coming back toward travel
	var w0 := 1.0 / maxf(tau, 0.01)
	var steps := maxi(1, ceili(dt / 0.011))                    # sub-step so a long frame never overshoots
	var h := dt / steps
	for k in steps:
		fv += (w0 * w0 * (gaze.normalized() - f) - 2.0 * w0 * fv) * h
		f += fv * h
	st.f = f; st.fv = fv
	return f.normalized() if f.length() > 1e-4 else gaze.normalized()

## the base frame (unbanked): t = travel, u = up. Returns the turn applied {t, u, omega, k_vec}.
## d = the filtered gaze. v = the signed speed (the caps use |v|). loops=false ⇒ the plan's ±60° pitch clamp, kept upright.
static func steer(t: Vector3, u: Vector3, d: Vector3, v: float, dt: float, loops := true) -> Dictionary:
	t = t.normalized(); u = (u - u.dot(t) * t).normalized()
	var ang := t.angle_to(d)
	var axis := t.cross(d)
	var om := 0.0
	if ang > 1e-4 and axis.length() > 1e-6:
		om = minf(ang * STEER_K, minf(K_MAX * absf(v), OMEGA_MAX))
		om = minf(om, ang / maxf(dt, 1e-4))                      # never past the target in one tick
		var bend: Vector3 = axis.normalized().cross(t)             # where the travel bends toward
		var c := bend.dot(u)
		if c < -0.05: om = minf(om, crest_k_max(v, u) * absf(v) / -c)   # a crest: no faster than gravity can follow
		var q := Quaternion(axis.normalized(), om * dt)
		t = (q * t).normalized(); u = (q * u).normalized()
	else:
		axis = Vector3.ZERO
	if loops:
		u = righting(t, u, dt)
	else:
		var pitch := asin(clampf(t.y, -1.0, 1.0))
		if absf(pitch) > PITCH_MAX_NOLOOP:
			var flat := Vector3(t.x, 0.0, t.z)
			if flat.length() < 1e-4: flat = Vector3(u.x, 0.0, u.z) * -signf(t.y)
			flat = flat.normalized()
			t = (flat * cos(PITCH_MAX_NOLOOP) + Vector3.UP * sin(PITCH_MAX_NOLOOP) * signf(t.y)).normalized()
		u = upright(t)
	var kv := Vector3.ZERO
	# curvature vector of the travel direction: dt/ds = ω (axis × t) / |v|
	if om > 0.0 and absf(v) > 1e-3: kv = (axis.normalized().cross(t)) * (om / absf(v))
	return {"t": t, "u": u, "omega": om, "k_vec": kv}

## the upright up for a travel direction (loops off / a fresh trail): the world up with t's component removed
static func upright(t: Vector3) -> Vector3:
	var u := Vector3.UP - Vector3.UP.dot(t) * t
	if u.length() < 1e-3: u = Vector3.FORWARD - Vector3.FORWARD.dot(t) * t   # straight up/down: any perpendicular
	return u.normalized()

## the righting roll: rotate u about t toward the vertical plane through t — upright OR inverted, whichever is nearer — at
## ≤ RIGHT_RATE. A clean loop lives in that plane already (no change); a skewed frame after mixed turns settles back.
static func righting(t: Vector3, u: Vector3, dt: float) -> Vector3:
	if absf(t.y) > 0.97: return u                              # going (near) straight up/down: the plane is undefined
	var up_p := upright(t)
	var tgt := up_p if u.dot(up_p) >= 0.0 else -up_p
	var a := u.signed_angle_to(tgt, t)
	var step := clampf(a, -RIGHT_RATE * dt, RIGHT_RATE * dt)
	return (Quaternion(t, step) * u).normalized()

# ================================================================ banking
## the bank target for a lateral curvature κ_lat (signed: + = turning toward the base frame's LEFT, i.e. about +u)
static func bank_target(v: float, k_lat: float) -> float:
	return clampf(atan(v * v * k_lat / G), -BANK_MAX, BANK_MAX)

## eased toward the target at ≤ BANK_RATE (no snaps; back to level as κ → 0)
static func bank_step(b: float, target: float, dt: float) -> float:
	return b + clampf(target - b, -BANK_RATE * dt, BANK_RATE * dt)

## the banked up: the base up rolled about t by b (positive b rolls the up toward the turn's inside)
static func banked_up(t: Vector3, u: Vector3, b: float) -> Vector3:
	return (Quaternion(t, -b) * u).normalized()

## the lateral curvature from a k_vec in the base frame (+ = turning left, toward t × ... the left = u × t)
static func lateral_k(k_vec: Vector3, t: Vector3, u: Vector3) -> float:
	return k_vec.dot(u.cross(t).normalized())

# ================================================================ contact + speed
## the ice's push per kg on a skater: N/m = (a − g⃗)·n = v²(κ⃗·n) + g·n_y. The ice can only push.
static func normal_accel(v: float, k_vec: Vector3, n: Vector3) -> float:
	return v * v * k_vec.dot(n) + G * n.y

## do you stay on the ice? The ice can only PUSH: you leave it when it would have to pull (N/m < −STICK_MARGIN)
static func in_contact(v: float, k_vec: Vector3, n: Vector3) -> bool:
	return normal_accel(v, k_vec, n) >= -STICK_MARGIN

## the minimum speed at the TOP of a loop of curvature κ to keep contact (v² κ − g ≥ −STICK_MARGIN)
static func loop_top_min_speed(k := K_MAX) -> float:
	return sqrt((G - STICK_MARGIN) / k)

## STEERING never throws you off: bending AWAY from the ice (over a crest, or "down" while upside down) is capped at the
## curvature gravity can still hold you to — κ_away ≤ 0.9·g·u_y / v² (N stays ≥ 0 with 10 % to spare; the contact tolerance
## is for seam noise, never spent by steering). Only SPEED LOSS in a loop makes you leave.
const CREST_SPARE := 0.9
static func crest_k_max(v: float, u: Vector3) -> float:
	return maxf(CREST_SPARE * G * u.y / maxf(v * v, 1e-3), 0.0)

## one speed step along the trail. stick_y: the left stick (Q3). jet_a: the jets' fixed thrust (m/s², world) — only its
## component along t counts. Returns the new signed speed.
## sprint (7A §5): the stick's top speed is V_SPRINT_MAX at ACC_SPRINT instead of V_STICK_MAX at ACC
static func speed_step(v: float, t: Vector3, n_acc: float, stick_y: float, jet_a: Vector3, dt: float, sprint := false) -> float:
	var a := -G * t.y + jet_a.dot(t)                            # gravity along the slope (+ the jets): downhill speeds you up
	var vmax := V_SPRINT_MAX if sprint else V_STICK_MAX
	if stick_y > STICK_DEAD and v < vmax and v >= -0.5: a += (ACC_SPRINT if sprint else ACC) * stick_y
	var fr := MU * maxf(n_acc, 0.0)                             # ice friction ∝ the normal force
	var nv := v + a * dt
	if stick_y < -STICK_DEAD: fr += BRAKE * -stick_y            # the brake: like friction, never reverses you
	if absf(nv) <= fr * dt: nv = 0.0 if absf(a) <= fr else nv - signf(nv) * fr * dt
	else: nv -= signf(nv) * fr * dt
	return clampf(nv, -V_HARD_MAX, V_HARD_MAX)

## coasting from v0 on flat ice: the distance until stopped (μ g) — and braking (μ g + BRAKE). For the report + tests.
static func coast_dist(v0: float) -> float: return v0 * v0 / (2.0 * MU * G)
static func brake_dist(v0: float) -> float: return v0 * v0 / (2.0 * (MU * G + BRAKE))

# ================================================================ sections
## the section box between two nodes: Transform3D (x = across, y = the ice's up, z = along) at the slab's centre, + its size
static func section_xf(a: Vector3, b: Vector3, n: Vector3) -> Transform3D:
	var z := (b - a); var L := z.length()
	z = z / maxf(L, 1e-5)
	var y := (n - n.dot(z) * z).normalized()
	var x := y.cross(z).normalized()
	return Transform3D(Basis(x, y, z), (a + b) * 0.5 - y * (SEC_H * 0.5))

static func section_size(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(SEC_W, SEC_H, a.distance_to(b))

## SERVER: is this new section legal? prev = the previous accepted section in the same chain ({a, b, n}) or {} for a chain's
## first; feet = the skater's last known feet (INF = unknown); loops = the skater's setting. "" = ok.
## Never trusted from the client: continuity, length, the turn per section (κ + the ω cap at the claimed rate), bank, the
## up ⟂ travel, finite numbers. (The RATE, the caps and PropGuard are checked by the node with its own clocks + the world.)
static func section_refusal(sec: Dictionary, prev: Dictionary, feet: Vector3, loops := true) -> String:
	for k in ["a", "b", "n"]:
		if not (sec.get(k) is Vector3) or not (sec[k] as Vector3).is_finite(): return "bad numbers"
	var a: Vector3 = sec.a; var b: Vector3 = sec.b; var n: Vector3 = sec.n
	if absf(n.length() - 1.0) > 0.05: return "bad up"
	var L := a.distance_to(b)
	if absf(L - SEC_LEN) > LEN_TOL_M: return "bad length"
	var t := (b - a) / L
	if absf(n.dot(t)) > 0.1: return "up not across"
	if prev.is_empty():
		if feet.is_finite() and a.distance_to(feet) > FIRST_REACH_M: return "out of reach"
	else:
		if a.distance_to(prev.b) > JOIN_TOL_M: return "gap"
		var pt: Vector3 = ((prev.b as Vector3) - (prev.a as Vector3)).normalized()
		var turn := pt.angle_to(t)
		if turn > maxf(K_MAX * SEC_LEN, 1e-3) * TURN_SLACK + deg_to_rad(1.0): return "too sharp"
		var pn: Vector3 = prev.n
		if pn.angle_to(n) > turn + BANK_RATE * (SEC_LEN / 1.0) + BANK_SLACK + deg_to_rad(1.0): return "bank jump"
	# the bank: the angle between n and the frame's unbanked up — upright (loops off) or the vertical plane (loops on)
	# the absolute bank (loops OFF: the frame is kept upright, so n vs the upright up IS the bank). With loops ON the frame is
	# parallel-transported (a turn while climbing twists it, the righting unwinds it) — only the twist RATE (bank jump) is held.
	if not loops and absf(t.y) < 0.97:
		if n.angle_to(upright(t)) > BANK_MAX + BANK_SLACK: return "too banked"
	if not loops:
		if absf(asin(clampf(t.y, -1.0, 1.0))) > PITCH_MAX_NOLOOP + deg_to_rad(2.0): return "too steep"
		if n.y < -0.01: return "upside down"
	return ""

## the rate budget: a token bucket {tok, t}. Returns true if a section may be accepted now (and spends one).
static func rate_ok(bucket: Dictionary, now: float) -> bool:
	var per_s := V_HARD_MAX / SEC_LEN * RATE_SLACK
	var tok := minf(float(bucket.get("tok", RATE_BURST)) + (now - float(bucket.get("t", now))) * per_s, RATE_BURST)
	bucket.t = now
	if tok < 1.0: bucket.tok = tok; return false
	bucket.tok = tok - 1.0
	return true

# ================================================================ persistence (by distance, a spatial hash)
static func cell_of(p: Vector3, size := TRAIL_R) -> Vector3i:
	return Vector3i(floori(p.x / size), floori(p.y / size), floori(p.z / size))

## the section ids (from `hash`: cell → [ids], `centres`: id → Vector3) within TRAIL_R of any of `players` (Vector3 list)
## (the hash's cells are TRAIL_R wide — cell_of's default; r may be larger: the search widens by the extra cells it needs)
static func near_sections(hash: Dictionary, centres: Dictionary, players: Array, r := TRAIL_R) -> Dictionary:
	var out := {}
	var span := ceili(r / TRAIL_R)
	for pp in players:
		var p: Vector3 = pp
		if not p.is_finite(): continue
		var c := cell_of(p)
		for dx in range(-span, span + 1): for dy in range(-span, span + 1): for dz in range(-span, span + 1):
			for id in hash.get(c + Vector3i(dx, dy, dz), []):
				if not out.has(id) and (centres[id] as Vector3).distance_to(p) <= r: out[id] = true
	return out

## a section's state from the last time a Water player was near: "solid" | "melting" (scale 1 → 0) | "gone"
static func persist_state(since_near: float) -> String:
	if since_near <= TRAIL_MELT_DELAY_S: return "solid"
	if since_near <= TRAIL_MELT_DELAY_S + TRAIL_MELT_S: return "melting"
	return "gone"

static func melt_scale(since_near: float) -> float:
	return clampf(1.0 - (since_near - TRAIL_MELT_DELAY_S) / TRAIL_MELT_S, 0.0, 1.0)

# ================================================================ the view (Q4: it rotates with the traversal)
## the view's up eased toward the trail's (banked) up: critically smooth (no snaps) and ≤ max_rate rad/s. Returns the new up.
## The trail itself already turns at ≤ OMEGA_MAX, so the view keeps up exactly in steady loops; this only rounds the corners
## (entering / leaving a loop, landing, a detach) — a view NEVER jumps.
static func view_up_step(cur: Vector3, want: Vector3, dt: float, max_rate := OMEGA_MAX) -> Vector3:
	var a := cur.angle_to(want)
	if a < 1e-5: return want.normalized()
	var ax := cur.cross(want)
	if ax.length() < 1e-6: ax = cur.cross(Vector3.RIGHT if absf(cur.x) < 0.9 else Vector3.FORWARD)   # exactly opposite
	var step := minf(a * (1.0 - exp(-dt / 0.12)), max_rate * dt)   # exponential approach (τ 0.12 s), rate-capped
	step = maxf(step, minf(a, deg_to_rad(2.0) * dt))               # always arrives
	return (Quaternion(ax.normalized(), step) * cur).normalized()

## the comfort vignette while the view is rotating: 1 = open … VIG_MIN at OMEGA_MAX
const VIG_MIN := 0.55
static func view_vignette(rate: float) -> float:
	return 1.0 - clampf(rate / OMEGA_MAX, 0.0, 1.0) * (1.0 - VIG_MIN)

# ================================================================ the trail polyline (client)
## nodes: [{p, t, n}] every SEC_LEN. Position at arc length s (0 … (N−1)·SEC_LEN): {p, t, n, i}
static func trail_at(nodes: Array, s: float) -> Dictionary:
	if nodes.is_empty(): return {}
	if nodes.size() == 1: return {"p": nodes[0].p, "t": nodes[0].t, "n": nodes[0].n, "i": 0, "u": nodes[0].get("u", nodes[0].n)}
	var L := (nodes.size() - 1) * SEC_LEN
	s = clampf(s, 0.0, L)
	var i := mini(int(floor(s / SEC_LEN)), nodes.size() - 2)
	var u := (s - i * SEC_LEN) / SEC_LEN
	var a: Dictionary = nodes[i]; var b: Dictionary = nodes[i + 1]
	var t: Vector3 = ((b.p as Vector3) - (a.p as Vector3)).normalized()
	var n: Vector3 = (a.n as Vector3).slerp(b.n, u)
	var ua: Vector3 = a.get("u", a.n); var ub: Vector3 = b.get("u", b.n)
	var vu: Vector3 = ua.slerp(ub, u)
	return {"p": (a.p as Vector3).lerp(b.p, u), "t": t, "n": (n - n.dot(t) * t).normalized(), "i": i, "u": (vu - vu.dot(t) * t).normalized()}

static func trail_len(nodes: Array) -> float: return maxf(nodes.size() - 1, 0) * SEC_LEN

## the curvature vector of the trail at s (from the neighbouring sections' directions)
static func trail_k(nodes: Array, s: float) -> Vector3:
	if nodes.size() < 3: return Vector3.ZERO
	var i := clampi(int(round(s / SEC_LEN)), 1, nodes.size() - 2)
	var t0: Vector3 = ((nodes[i].p as Vector3) - (nodes[i - 1].p as Vector3)).normalized()
	var t1: Vector3 = ((nodes[i + 1].p as Vector3) - (nodes[i].p as Vector3)).normalized()
	return (t1 - t0) / SEC_LEN

# ================================================================ 7A §5: dead zones, sprint, the ground
## the gaze in the HEAD frame (x right, y up, z travel) with the dead zones taken out: elevation and azimuth each shrink by
## their dead angle (soft). A gaze behind you (z < 0) is left alone (a deliberate look round).
static func gaze_dead_zone(g: Vector3, pitch_dead := PITCH_DEAD, yaw_dead := YAW_DEAD) -> Vector3:
	g = g.normalized()
	if g.z <= 0.0: return g
	var el := atan2(g.y, Vector2(g.x, g.z).length())
	var az := atan2(g.x, g.z)
	el = signf(el) * maxf(absf(el) - pitch_dead, 0.0)
	az = signf(az) * maxf(absf(az) - yaw_dead, 0.0)
	return Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()

## (tf7b-1116) the gaze through the dead zones, in the head frame. UPRIGHT (the trail's up within ~45° of world up: not in a
## loop) the PITCH dead zone is measured from WORLD LEVEL — Zeke's "small head nods keep the trail LEVEL": a nod inside it aims
## the trail level, wherever its pitch is now. Measured from the trail's own pitch (the old way) a trail left 4° nose-down after
## a loop / a dive could never be levelled by looking level (+4° relative = inside the zone): it sank ~1.5 m/s for good
## (waterpow SK9: the loop stuck at 354°). In a loop (up tilted past 45°) the head-frame zone stays, as before.
const LEVEL_UP_Y := 0.7
static func dead_zoned_gaze(hb: Basis, hu: Vector3, gaze: Vector3) -> Vector3:
	var gl := gaze.normalized()
	if hu.y < LEVEL_UP_Y: return gaze_dead_zone(hb.transposed() * gl)
	var hz := Vector3(gl.x, 0.0, gl.z)
	if hz.length() < 1e-4: return gaze_dead_zone(hb.transposed() * gl)
	var el := asin(clampf(gl.y, -1.0, 1.0))
	el = signf(el) * maxf(absf(el) - PITCH_DEAD, 0.0)
	var gw := (hz.normalized() * cos(el) + Vector3.UP * sin(el)).normalized()
	return gaze_dead_zone(hb.transposed() * gw, 0.0)              # the yaw dead zone only (the pitch one is already taken out)

## sprint = the run gait's own inputs: an arm swing (hand speed ≥ SPRINT_SWING_MS) OR the left-stick click
static func sprint_on(swing_ms: float, stick_click: bool) -> bool:
	return stick_click or swing_ms >= SPRINT_SWING_MS

## the ground under p (NAN = none / no ground_fn)
static func _ground(sk: Dictionary, p: Vector3) -> float:
	var gf = sk.get("ground_fn")
	if gf == null or not (gf is Callable) or not (gf as Callable).is_valid(): return NAN
	var y = (gf as Callable).call(p)
	return float(y) if (y is float or y is int) else NAN

## rotate t (and u with it) up toward world UP by ang (u's bend axis when t is vertical)
static func _pitch_up(t: Vector3, u: Vector3, ang: float) -> Array:
	var toward := Vector3.UP - Vector3.UP.dot(t) * t
	if toward.length() < 1e-3: toward = u - u.dot(t) * t
	if toward.length() < 1e-6 or ang <= 0.0: return [t, u]
	var ax := t.cross(toward.normalized()).normalized()
	var q := Quaternion(ax, ang)
	return [(q * t).normalized(), (q * u).normalized()]

## NEVER BELOW GROUND — the next section from p_last along t: pulled up so its end (the ice's top) stays ≥ ground +
## GROUND_CLEAR, starting a dive's pull-out early enough at GROUND_TURN; the per-section turn from t0 (the direction BEFORE this
## section's steering) never exceeds GROUND_TURN × SEC_LEN (inside section_refusal's "too sharp" + its slack). Pitch outranks
## yaw: if both don't fit, this section only pitches. Returns {t, u, pulled, block} — block = even the max bend can't clear the
## ground here (a wall-steep rise): the trail must END.
static func ground_guard(sk: Dictionary, p_last: Vector3, t0: Vector3, u0: Vector3, t: Vector3, u: Vector3) -> Dictionary:
	var out := {"t": t, "u": u, "pulled": false, "block": false}
	var end := p_last + t * SEC_LEN
	var g_end := _ground(sk, end)
	var g_here := _ground(sk, p_last)
	if is_nan(g_end) and is_nan(g_here): return out
	if is_nan(g_end): g_end = g_here
	if is_nan(g_here): g_here = g_end
	var max_turn := GROUND_TURN * SEC_LEN
	var th := asin(clampf(t.y, -1.0, 1.0))
	var th_t := th
	if th < 0.0:                                                   # diving: pull out in time
		var R := 1.0 / GROUND_TURN
		var h := p_last.y - g_here
		var h_need := R * (1.0 - cos(th)) + GROUND_CLEAR + PULL_MARGIN + SEC_LEN * sin(-th)
		if h < h_need: th_t = 0.0
	var rise := (g_end + GROUND_CLEAR - p_last.y) / SEC_LEN       # the climb the ground under the end needs
	if rise > sin(th_t): th_t = asin(clampf(rise, -1.0, 1.0))
	if th_t > th + 1e-5:
		var r1: Array = _pitch_up(t, u, th_t - th)
		var th0 := asin(clampf(t0.y, -1.0, 1.0))
		if t0.angle_to(r1[0]) > max_turn + 1e-5:                     # too much: this section only pitches, from t0
			r1 = _pitch_up(t0, u0, clampf(th_t - th0, 0.0, max_turn))
			if asin(clampf((r1[0] as Vector3).y, -1.0, 1.0)) < th_t - 1e-4 and th_t <= th0:
				r1 = [t0, u0]                                          # t0 already climbs enough: keep it
		out.t = r1[0]; out.u = r1[1]; out.pulled = true
	var e2: Vector3 = p_last + (out.t as Vector3) * SEC_LEN
	var g2 := _ground(sk, e2)
	if not is_nan(g2) and e2.y < g2 + GROUND_CLEAR * 0.5: out.block = true
	return out

## JUMP (7A §5): off the ice along its up; momentum kept. The rig + the suites call it on the A press while attached.
## (7A sk2) along the UNBANKED up (sk.u — the view's), never the banked n: in a 30° bank n points 0.5 sideways, so a 4.5 m/s
## jump drifted ~2 m across in its 0.9 s of air — past the 1.1 m slab's edge: you jumped OFF the ice and dropped (unit J3).
static func skater_jump(sk: Dictionary, jv := JUMP_V) -> bool:
	if not bool(sk.get("attached", false)): return false
	sk.attached = false; sk.why = "jump"; sk.air_t = 0.0
	var up: Vector3 = sk.get("u", sk.n)
	if not up.is_finite() or up.length() < 0.5: up = sk.n
	sk.vel = (sk.vel as Vector3) + up.normalized() * jv
	# (sk2) the hop's straight ice runs along MY travel (sk.t at the feet), not the head's (sk.ht, up to κ·AHEAD_M round a curve):
	# in a hard turn the old line split from the body's by ~0.12 rad ⇒ ~1.7 m apart after a 0.9 s hop at 16 m/s = landed beside it
	var tf: Vector3 = sk.get("t", sk.ht)
	if tf.is_finite() and tf.length() > 0.5:
		tf = tf.normalized()
		var hu: Vector3 = (sk.hu as Vector3) - (sk.hu as Vector3).dot(tf) * tf
		if hu.length() > 1e-3: sk.ht = tf; sk.hu = hu.normalized()
	sk.hop = true; sk.hop_v = maxf(float(sk.v), 0.0)
	return true

# ================================================================ THE SKATER (client prediction; the rig + the headless tests)
## One skater on its own trail. The rig calls skater_step every physics tick and puts the feet at `feet`; the trail node
## (ice_skate.gd) gets `out_new` (the sections laid this tick) to predict + send. A pure state machine so the headless suite
## drives EXACTLY the rig's skating.
const AHEAD_M := SEC_LEN               ## ice is always laid this far in front of the feet
## start (the toggle, or a landing): the first section is CENTRED under the feet — never a tick without ice under you.
## dir: the travel direction (the body's velocity when moving ≥ 1 m/s — a falling toggle starts a DIVE; else the gaze, level)
## the head frame as a Basis: x = right, y = up, z = travel
static func frame_basis(t: Vector3, u: Vector3) -> Basis:
	return Basis(u.cross(t).normalized() * -1.0, u, t)

## ground_fn (7A §5): Callable(p: Vector3) -> float, the ground height under p (NAN none) — the feet start ≥ it + GROUND_CLEAR
static func skater_new(feet: Vector3, dir: Vector3, v0: float, gaze: Vector3, loops := true, ground_fn = null) -> Dictionary:
	var t := dir.normalized()
	if ground_fn is Callable and (ground_fn as Callable).is_valid():
		# the first section is centred under the feet and LEVEL-ish: on a SLOPE its uphill end would be under the ground (G-GROUND
		# refuses it ⇒ an instant fall) — lift it so the feet AND both ends clear the ground (a few cm on a ramp)
		var hz := Vector3(t.x, 0.0, t.z).normalized() if Vector3(t.x, 0.0, t.z).length() > 1e-3 else Vector3.ZERO
		var need := -INF
		for p in [feet, feet + hz * SEC_LEN * 0.5, feet - hz * SEC_LEN * 0.5]:
			var gy = (ground_fn as Callable).call(p)
			if (gy is float or gy is int) and not is_nan(float(gy)): need = maxf(need, float(gy) + GROUND_CLEAR + absf(t.y) * SEC_LEN * 0.5)
		if feet.y < need: feet.y = need
	if not loops and absf(asin(clampf(t.y, -1.0, 1.0))) > PITCH_MAX_NOLOOP:
		var fl := Vector3(t.x, 0, t.z); if fl.length() < 1e-3: fl = Vector3(gaze.x, 0, gaze.z)
		if fl.length() < 1e-3: fl = Vector3.FORWARD
		t = (fl.normalized() * cos(PITCH_MAX_NOLOOP) + Vector3.UP * sin(PITCH_MAX_NOLOOP) * signf(dir.y)).normalized()
	var u := upright(t)
	var a := feet - t * SEC_LEN * 0.5
	var nodes := [{"p": a, "t": t, "n": u, "u": u}, {"p": a + t * SEC_LEN, "t": t, "n": u, "u": u}]
	var sk := {"nodes": nodes, "s": SEC_LEN * 0.5, "v": v0, "ht": t, "hu": u, "b": 0.0, "gz": gaze_new(frame_basis(t, u).transposed() * gaze.normalized()),
		"attached": true, "loops": loops, "out_new": [{"a": nodes[0].p, "b": nodes[1].p, "n": u}], "pitch_turned": 0.0,
		"why": "", "nacc": G, "feet": feet, "t": t, "n": u, "u": u, "vel": t * v0, "ground_fn": ground_fn, "ground_block": false,
		"pulled_n": 0, "sprint": false}
	_skater_lay(sk)
	return sk

## lay sections until there is AHEAD_M of ice in front of the feet (moving forward)
## f = the filtered gaze (world) or null (no steering: the toggle). Steering is integrated PER SECTION (dt = SEC_LEN / |v|), so
## each section turns exactly ω·SEC_LEN/v — κ = ω/v holds section by section, never quantised by how many ticks a section spans.
static func _skater_lay(sk: Dictionary, f = null) -> void:
	if bool(sk.get("hold", false)): return                     # (the rig: a refusal just ended the trail — wait, then a new chain)
	if bool(sk.get("ground_block", false)): return             # (7A) the ground rose too steeply: this trail is over
	var nodes: Array = sk.nodes
	while trail_len(nodes) < float(sk.s) + AHEAD_M:
		var last: Dictionary = nodes.back()
		var gt0: Vector3 = sk.ht; var gu0: Vector3 = sk.hu
		if f != null:
			var v := maxf(absf(float(sk.v)), 0.5)
			var dts := SEC_LEN / v
			var ht0: Vector3 = sk.ht; var hu0: Vector3 = sk.hu
			var r := steer(sk.ht, sk.hu, f, v, dts, bool(sk.loops))
			sk.ht = r.t; sk.hu = r.u
			sk.b = bank_step(float(sk.b), bank_target(v, lateral_k(r.k_vec, r.t, r.u)), dts)
			sk.pitch_turned = float(sk.pitch_turned) + atan2((r.t as Vector3).dot(hu0), (r.t as Vector3).dot(ht0))   # + = toward my up
		# 7A §5 ★ NEVER BELOW GROUND: the section is pulled up / the trail ends before the ice could go under the ground
		var gg := ground_guard(sk, last.p, gt0, gu0, sk.ht, sk.hu)
		if bool(gg.block): sk.ground_block = true; return
		if bool(gg.pulled):
			var tb: Vector3 = sk.ht
			sk.ht = gg.t; sk.hu = (gg.u as Vector3 - (gg.u as Vector3).dot(gg.t) * (gg.t as Vector3)).normalized()
			sk.pitch_turned = float(sk.pitch_turned) + atan2((sk.ht as Vector3).dot(gu0), (sk.ht as Vector3).dot(gt0)) - atan2(tb.dot(gu0), tb.dot(gt0))
			sk.pulled_n = int(sk.get("pulled_n", 0)) + 1
		var ht: Vector3 = sk.ht
		var n := banked_up(ht, sk.hu, float(sk.b))
		var nd := {"p": (last.p as Vector3) + ht * SEC_LEN, "t": ht, "n": n, "u": sk.hu}   # u = the UNBANKED up (the view's)
		(sk.out_new as Array).append({"a": last.p, "b": nd.p, "n": n})
		nodes.append(nd)

## one tick. gaze = the head's forward (world). stick_y = the left stick (Q3). jet_a = the jets' fixed thrust (world m/s²).
## Returns "" | "detach" (contact lost: fall with sk.vel) | "off_end" (rolled back off the trail's start / past a refused end).
## 7A: the head-frame gaze goes through the DEAD ZONES; sk.sprint (the rig sets it: sprint_on) raises the stick's top speed.
static func skater_step(sk: Dictionary, gaze: Vector3, stick_y: float, jet_a: Vector3, dt: float) -> String:
	sk.out_new = []
	sk.stalled = false
	# the gaze is filtered IN THE HEAD FRAME (right, up, travel): the view rotates with the trail, so "look 45° up" stays 45°
	# up in it while you loop — filtered in world space the target would run away from the filter and a loop never closes
	var hb := frame_basis(sk.ht, sk.hu)
	var f: Vector3 = hb * gaze_step(sk.gz, dead_zoned_gaze(hb, sk.hu, gaze), dt)
	if not bool(sk.attached):
		if bool(sk.get("hop", false)):                             # (7A) a jump: the ice runs on straight under me
			sk.s = float(sk.s) + float(sk.hop_v) * dt
			_skater_lay(sk)
			if float(sk.get("air_t", 0.0)) > HOP_MAX_S: sk.hop = false
		return ""
	var nodes: Array = sk.nodes
	var here := trail_at(nodes, float(sk.s))
	var kv := trail_k(nodes, float(sk.s))
	var v := float(sk.v)
	var nacc := normal_accel(v, kv, here.n)
	sk.nacc = nacc
	if nacc < -STICK_MARGIN:                                   # the ice would have to PULL: you fall, momentum kept
		sk.attached = false; sk.why = "detach"; sk.vel = (here.t as Vector3) * v; sk.air_t = 0.0
		return "detach"
	v = speed_step(v, here.t, nacc, stick_y, jet_a, dt, bool(sk.get("sprint", false)))
	sk.v = v
	var s := float(sk.s) + v * dt
	sk.s = s
	if v > 0.0: _skater_lay(sk, f)                             # at the head: steer + lay (per section)
	if s < 0.0:
		sk.attached = false; sk.why = "off_end"; sk.vel = (here.t as Vector3) * v; return "off_end"
	if s > trail_len(nodes) and bool(sk.get("hold", false)) and s - trail_len(nodes) <= STALL_BACK_M:
		# (7A sk2 ★ never a drop) the server REFUSED the trail ahead (a wall, a player) and laying is held: I STOP AT ITS END, on
		# the ice (it used to throw me off the end: a fall, then a catch into the same wall = a step down it). The rig re-aims
		# from rest when I look somewhere clear (power_web_vr _skate_try_reaim). A refusal far BEHIND my feet (lag) is not this:
		# off_end, and the catch lays fresh ice where I am.
		s = trail_len(nodes); sk.s = s; v = 0.0; sk.v = 0.0; sk.stalled = true
	if s > trail_len(nodes):
		sk.attached = false; sk.why = "off_end"; sk.vel = (here.t as Vector3) * v; return "off_end"
	var at := trail_at(nodes, s)
	sk.feet = at.p; sk.t = at.t; sk.n = at.n; sk.u = at.u; sk.vel = (at.t as Vector3) * v
	return ""

## the server refused section index i of this trail (ice_skate.gd): the trail ends before it
static func skater_truncate(sk: Dictionary, i: int) -> void:
	var nodes: Array = sk.nodes
	if i + 1 < nodes.size(): nodes.resize(maxi(i + 1, 1))

## DETACHED (falling): does a body at `feet` moving `vel` land on this trail this tick? A landing = it crossed the TOP face of
## a section from above (the ice's own up), within the section's width. The rig calls it while the body falls under normal
## physics; the headless suite with its ballistic body. Returns {} or {s, v} — v = the velocity along the trail (the part into
## the ice is lost: a landing, not a bounce).
static func try_land(nodes: Array, feet: Vector3, vel: Vector3, dt: float) -> Dictionary:
	var best := {}
	var prev := feet - vel * dt
	for i in range(nodes.size() - 1):
		var a: Vector3 = nodes[i].p; var b: Vector3 = nodes[i + 1].p
		var mid := (a + b) * 0.5
		if mid.distance_to(feet) > SEC_LEN + 1.0 + vel.length() * dt: continue
		var t := (b - a).normalized()
		var n: Vector3 = ((nodes[i].n as Vector3) - (nodes[i].n as Vector3).dot(t) * t).normalized()
		var h0 := (prev - a).dot(n); var h1 := (feet - a).dot(n)
		if not (h0 >= -0.02 and h1 <= 0.03) or vel.dot(n) > 0.0: continue
		var along := (feet - a).dot(t)
		if along < -0.05 or along > SEC_LEN + 0.05: continue
		if absf((feet - a).dot(n.cross(t))) > SEC_W * 0.5: continue
		best = {"s": i * SEC_LEN + clampf(along, 0.0, SEC_LEN), "v": vel.dot(t), "i": i}
	return best

## re-attach after a landing (the trail keeps its head where it was: forward past it lays on from there)
static func skater_land(sk: Dictionary, land: Dictionary) -> void:
	sk.attached = true; sk.why = ""; sk.s = float(land.s); sk.v = float(land.v); sk.air_t = 0.0; sk.ground_block = false; sk.hop = false
	var at := trail_at(sk.nodes, float(sk.s))
	sk.feet = at.p; sk.t = at.t; sk.n = at.n; sk.u = at.u; sk.vel = (at.t as Vector3) * float(sk.v)

## the ballistic body the headless suite uses while detached (the rig uses its real player_body instead)
const LAND_GRACE_S := 0.2              ## a body that just left the ice can't land back on it for this long (no detach/land chatter)
static func ballistic_step(sk: Dictionary, dt: float) -> String:
	var vel: Vector3 = (sk.vel as Vector3) + Vector3.DOWN * G * dt
	var feet: Vector3 = (sk.feet as Vector3) + vel * dt
	sk.vel = vel; sk.feet = feet
	sk.air_t = float(sk.get("air_t", 0.0)) + dt
	if float(sk.air_t) < LAND_GRACE_S: return ""
	var l := try_land(sk.nodes, feet, vel, dt)
	if not l.is_empty(): skater_land(sk, l); return "land"
	return ""

# ================================================================ (7A sk2, list: 7A) THE CATCH — skating can NEVER drop you
## Zeke 11-16 00:5x: "if it's done right … you should never be able to fall off, because it should automatically create ice
## under you." Every way the trail used to END under a skating body — a loop's top too slow (detach), sliding back off the
## trail's start / running past a refused or held end (off_end), the ground rising wall-steep (ground_block), a server refusal
## (lag, a wall), the chest ray's block, the below-surface backstop — left the body in FREE FALL until it hit something. Now
## ANY time skating is on and the body is off the ice (except a live jump-hop, which lays its own ice and lands back on it),
## a fresh trail is laid CENTRED UNDER THE FEET at once (skater_new: along the body's velocity, so a fall becomes a dive the
## ground guard pulls out of; from rest after a block/refusal, toward the gaze). CATCH_GAP_S bounds it: a catch whose new
## trail is refused again at once (FROZEN, a wall all round) re-catches at ≤ 1/CATCH_GAP_S Hz — worst case a "parachute"
## of ≤ 0.44 m steps (½ g CATCH_GAP_S²), never a free fall. Turning skating OFF (B+Y) = normal physics again (no catch).
const CATCH_GAP_S := 0.3
const STALL_BACK_M := 0.6              ## a held (refused) trail end within this behind my feet = I stop AT it; farther = a lag refusal
const HOP_MISS_M := 0.3                ## a hop whose body is this far UNDER its own ice (along the ice's up) missed it ⇒ catch
const STUCK_GROUND_M := 1.5            ## the STUCK guard may end skating only with the ground within this under the feet
                                       ## (in the air it keeps you on a fresh slab at rest instead — never a drop from height)

## is a catch due? sk = the skater (detached), since_catch = seconds since the last catch
static func catch_due(sk: Dictionary, since_catch: float) -> bool:
	if sk.is_empty() or bool(sk.get("attached", false)): return false
	if since_catch < CATCH_GAP_S: return false
	if bool(sk.get("hop", false)) and float(sk.get("air_t", 0.0)) <= HOP_MAX_S:
		var nodes: Array = sk.get("nodes", [])
		if nodes.size() < 2: return true
		var at := trail_at(nodes, float(sk.s))
		var feet: Vector3 = sk.get("feet", at.p)
		var vel: Vector3 = sk.get("vel", Vector3.ZERO)
		return (feet - (at.p as Vector3)).dot(at.n) < -HOP_MISS_M and vel.dot(at.n) < 0.0   # fell past it: catch now
	return true

## the catch: a fresh skater under `feet` (the rig's _skate_begin and the suites share it). from_rest (after a block / refusal /
## stuck): v = 0, along the level gaze — never back INTO what stopped you. fallback = a direction when there is no other.
static func skater_catch(feet: Vector3, vel: Vector3, gaze: Vector3, loops: bool, ground_fn = null, from_rest := false, fallback := Vector3.FORWARD) -> Dictionary:
	if from_rest: vel = Vector3.ZERO
	var moving := vel.length() >= 1.0
	var dir: Vector3 = vel if moving else Vector3(gaze.x, 0.0, gaze.z)
	if dir.length() < 1e-3: dir = fallback
	var sk := skater_new(feet, dir, vel.length() if moving else 0.0, gaze, loops, ground_fn)
	sk.why = "catch"
	return sk

## the STUCK guard may turn skating off only near the ground (feet − ground ≤ STUCK_GROUND_M); over a void / high up it may not
static func stuck_may_end(feet: Vector3, ground: float) -> bool:
	return not is_nan(ground) and feet.y - ground <= STUCK_GROUND_M
