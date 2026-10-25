extends SkeletonModifier3D
## ANATOMICAL ARM IK (10-25, Zeke: "the relation between head tracking and hand tracking so the joints don't look
## twisted"). Replaces TwoBoneIK3D + HandOrient for the arms. Measured with harness/xr/xr_ik.py (120-pose sweep):
## the old chain bent the elbow about whatever axis made the swing shortest (hinge error p95 55°), placed the elbow from
## the hand POSITION only (wrist bent up to ~175°), and twisted the wrist up to 90°.
## Per arm, every frame, in skeleton space:
##  1. CLAVICLE ASSIST — the Shoulder bone lifts (≤ 20°) when the hand goes above the shoulder and protracts (≤ 14°)
##     when it reaches forward/across, so the upper arm isn't forced to its limit (VRIK-style shoulder rotation).
##  2. ELBOW SWIVEL — the elbow lies on the circle fixed by shoulder, wrist and bone lengths; the swivel angle is CHOSEN
##     by cost over 12 + refinement samples: wrist bend (forearm vs hand direction), wrist twist, elbow up / into the
##     torso, distance from the avatar_body pole heuristic (elbow out/down/back, flares overhead), and change since
##     last frame (no flips). This is what makes the elbow follow the hand's ORIENTATION, not just its position.
##  3. PURE HINGE ELBOW — upper arm and forearm are built so the elbow bends about the anatomical hinge (T-pose arm ×
##     body forward), never sideways.
##  4. TWIST SPLIT — the hand's twist about the forearm (pronation/supination) goes FOREARM_SHARE into the forearm
##     bone's roll and the rest stays at the wrist; unwrapped against last frame so a hand turning past 180° doesn't flip.
##  5. HAND — exactly the controller's palm orientation (avatar_body put the target there), at the end of the forearm.
const FOREARM_SHARE := 0.55
const W_BEND := 1.5
const W_TWIST := 1.5              # (radians², like W_BEND) — twist is SPLIT forearm/wrist, bend is not: bend weighs more
const BEND_FREE := deg_to_rad(20.0)
const TWIST_FREE := deg_to_rad(70.0)
const W_UP := 3.0
const W_IN := 3.0
const W_POLE := 0.35
const W_SMOOTH := 1.5
const ROLL_MAX := deg_to_rad(85.0)
const STRETCH := 0.15
const CLAV_UP := 20.0
const CLAV_FWD := 14.0

var arms := []          ## [{side "L"/"R", target Node3D, pole Node3D}] — set by avatar_body
var body: Node3D        ## avatar_body (its basis = the body's facing)
var _st := {}           ## per side: bones, rest data, last swivel / twist
var _last_us := 0
var _dbg := OS.get_environment("IRIS_ARMIK_DEBUG") != ""

func setup(sk: Skeleton3D) -> bool:
	_st.clear()
	for a in arms:
		var pre := "Left" if a.side == "L" else "Right"
		var d := {"cl": sk.find_bone(pre + "Shoulder"), "ua": sk.find_bone(pre + "UpperArm"), "la": sk.find_bone(pre + "LowerArm"),
			"hd": sk.find_bone(pre + "Hand"), "phi": NAN, "tau": 0.0}
		if d.ua < 0 or d.la < 0 or d.hd < 0: return false
		var ru := sk.get_bone_global_rest(d.ua); var rl := sk.get_bone_global_rest(d.la); var rh := sk.get_bone_global_rest(d.hd)
		d["a"] = ru.origin.distance_to(rl.origin); d["b"] = rl.origin.distance_to(rh.origin)
		d["ru"] = ru.basis.orthonormalized(); d["rl"] = rl.basis.orthonormalized(); d["rh"] = rh.basis.orthonormalized()
		d["rel_fh"] = d.rl.inverse() * d.rh                             # hand in forearm frame at rest
		d["ua_local"] = sk.get_bone_rest(d.ua).origin                  # upper arm root in the clavicle's frame
		_st[a.side] = d
	return true

static func _frame(y: Vector3, n: Vector3) -> Basis:              # columns: n⊥, y, n⊥×y — for basis matching
	y = y.normalized(); n = (n - y * n.dot(y)).normalized()
	return Basis(n, y, n.cross(y))

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or body == null or _st.is_empty(): return
	var now := Time.get_ticks_usec(); var dt: float = clamp((now - _last_us) / 1e6, 0.0, 0.1) if _last_us > 0 else 0.016
	_last_us = now
	var t_us := Time.get_ticks_usec()
	_solve(sk, dt)
	if _dbg:
		_cost_us += Time.get_ticks_usec() - t_us; _cost_n += 1
		if _cost_n == 200: print("[armik] solve %.0f µs/frame (both arms)" % (_cost_us / 200.0)); _cost_us = 0; _cost_n = 0

var _cost_us := 0
var _cost_n := 0
func _solve(sk: Skeleton3D, dt: float) -> void:
	var sinv := sk.global_transform.affine_inverse()
	var sb := sk.global_transform.basis.orthonormalized().inverse()
	var up_s: Vector3 = (sb * Vector3.UP).normalized()
	var fwd_s: Vector3 = (sb * (body.global_transform.basis * Vector3.FORWARD)).normalized()
	var right_s: Vector3 = (sb * (body.global_transform.basis * Vector3.RIGHT)).normalized()
	for a in arms:
		if not is_instance_valid(a.target): continue
		var d: Dictionary = _st[a.side]
		var out_s: Vector3 = right_s if a.side == "R" else -right_s
		var H: Transform3D = sinv * (a.target as Node3D).global_transform     # wanted hand bone pose (scale stays in sinv)
		var Hb := H.basis.orthonormalized()
		var W := H.origin
		# 1. clavicle assist
		if d.cl >= 0:
			var cg := sk.get_bone_global_pose(d.cl)
			var S0: Vector3 = (cg * Transform3D(Basis(), d.ua_local)).origin
			var v: Vector3 = (W - S0) / maxf(d.a + d.b, 0.01)
			var lift: float = clamp((v.dot(up_s) - 0.1) / 0.8, 0.0, 1.0)
			var reach: float = clamp((v.dot(fwd_s) - 0.45) / 0.45, 0.0, 1.0) + clamp(-v.dot(out_s) / 0.5, 0.0, 1.0) * 0.6
			var r := Basis(fwd_s, deg_to_rad(CLAV_UP * lift) * (-1.0 if a.side == "R" else 1.0)) \
				* Basis(up_s, deg_to_rad(CLAV_FWD * clamp(reach, 0.0, 1.0)) * (1.0 if a.side == "R" else -1.0))
			sk.set_bone_global_pose(d.cl, Transform3D(r * cg.basis, cg.origin))
		var ug := sk.get_bone_global_pose(d.ua)
		var S := ug.origin
		# 2. elbow circle
		var A: float = d.a; var B: float = d.b
		var to := W - S
		# SOFT STRETCH: avatars are scaled by HEIGHT, and many have shorter arms than the player (kyle ≈ 0.45 m shoulder→
		# wrist vs ≈ 0.58 m for a 1.74 m human) ⇒ the hand hung off the controller in first person. Past 97 % of reach
		# the bones' spacing eases out up to +STRETCH (skin stretches a little at elbow/wrist; the hand stays on).
		var need := to.length() / maxf(A + B, 1e-4)
		var kst := 1.0
		if need > 0.97: kst = 1.0 + STRETCH * (1.0 - exp(-(need - 0.97) / STRETCH))
		A *= kst; B *= kst
		var dist: float = clamp(to.length(), abs(A - B) + 0.001, (A + B) * 0.9995)
		var u := to.normalized() if to.length() > 1e-5 else -up_s
		var ca: float = clamp((A * A + dist * dist - B * B) / (2.0 * A * dist), -1.0, 1.0)
		var C := S + u * (A * ca)
		var rad := A * sqrt(max(0.0, 1.0 - ca * ca))
		var e1 := (up_s - u * up_s.dot(u)); if e1.length() < 1e-3: e1 = fwd_s - u * fwd_s.dot(u)
		e1 = -e1.normalized()                                         # φ = 0 ⇒ elbow DOWN
		var e2 := u.cross(e1).normalized()
		var Wc := S + u * dist                                       # reachable wrist
		var pole_dir := (sinv * (a.pole as Node3D).global_position - C); pole_dir = (pole_dir - u * pole_dir.dot(u)).normalized()
		var hand_y := Hb.y.normalized()
		if not d.has("hinge_s"):        # T-pose arm × body forward, skeleton space (constant per rig: cache once in-tree)
			d["hinge_s"] = (d.rl * Vector3.UP).normalized().cross(fwd_s).normalized()
			d["mu"] = _frame(d.ru * Vector3.UP, d.hinge_s).inverse() * d.ru        # rest hinge frame → bone (constant)
			d["ml"] = _frame(d.rl * Vector3.UP, d.hinge_s).inverse() * d.rl
			d["mlh"] = (d.ml * d.rel_fh)
		var best := 0.0; var best_c := INF
		var prev: float = d.phi
		# 8-way scan of the whole circle every frame (a local search around last frame's swivel got stuck in local
		# minima — left/right differed 24° on one pose, measured), then 3 refinement passes (15° → 5° → 1.7°)
		var cands := []
		var step0 := TAU / 8.0
		for k in 8: cands.append(k * step0)
		for pass_ in 3:
			for phi in cands:
				var c := _cost(d, phi, S, C, rad, e1, e2, Wc, u, Hb, hand_y, pole_dir, up_s, out_s, prev)
				if c < best_c: best_c = c; best = phi
			var step := step0 / pow(3.0, pass_ + 1)
			cands = [best - step, best + step]
		# temporal smoothing of the swivel (frame-rate independent), then the bones
		var phi_s: float = best if is_nan(prev) else lerp_angle(prev, best, 1.0 - exp(-dt / 0.06))
		d.phi = phi_s
		var E := C + rad * (e1 * cos(phi_s) + e2 * sin(phi_s))
		# 3. pure hinge: bend normal n = (E−S) × (W−E); the bones' rest hinge axes go onto it
		var n := (E - S).cross(Wc - E)
		if n.length() < 1e-6: n = pole_dir.cross(u)
		n = n.normalized()
		var fu: Basis = _frame(E - S, n) * d.mu
		var fl: Basis = _frame(Wc - E, n) * d.ml
		# 4. twist split (unwrapped against last frame)
		var tau := _twist(d, fl, Hb)
		tau = d.tau + wrapf(tau - d.tau, -PI, PI)          # continuous through ±180° (a hand turning on doesn't flip)…
		if abs(tau) > PI + deg_to_rad(35.0): tau = wrapf(tau, -PI, PI)   # …but no arm turns 215°: take the short way
		d.tau = tau
		if _dbg and a.side == "R" and Engine.get_process_frames() % 30 == 0:
			print("[armik] phi %.0f tau_raw %.1f tau %.1f roll %.1f |W-S| %.3f reach %.3f" % [rad_to_deg(phi_s), rad_to_deg(_twist(d, fl, Hb)), rad_to_deg(tau), rad_to_deg(tau * FOREARM_SHARE), to.length(), A + B])
		var fl_r := Basis((Wc - E).normalized(), clamp(tau * FOREARM_SHARE, -ROLL_MAX, ROLL_MAX)) * fl   # radius over ulna: ≤ ~85°
		sk.set_bone_global_pose(d.ua, Transform3D(fu, S))
		sk.set_bone_global_pose(d.la, Transform3D(fl_r, E))
		# 5. hand: the controller's orientation, at the end of the forearm
		sk.set_bone_global_pose(d.hd, Transform3D(Hb, Wc))

## hand twist about the forearm axis, relative to the rest relation (radians)
func _twist(d: Dictionary, fl: Basis, Hb: Basis) -> float:
	var q := Quaternion(((fl * d.rel_fh).inverse() * Hb).orthonormalized())
	return wrapf(2.0 * atan2(q.y, q.w), -PI, PI)

func _cost(d: Dictionary, phi: float, S: Vector3, C: Vector3, rad: float, e1: Vector3, e2: Vector3, Wc: Vector3, u: Vector3,
		Hb: Basis, hand_y: Vector3, pole_dir: Vector3, up_s: Vector3, out_s: Vector3, prev: float) -> float:
	var o := e1 * cos(phi) + e2 * sin(phi)
	var E := C + o * rad
	var fore := (Wc - E).normalized()
	var bend := fore.angle_to(hand_y)
	var ex := maxf(bend - BEND_FREE, 0.0)
	var c := W_BEND * (ex * ex + 0.2 * bend * bend)           # a real wrist bends ~25° for free, then it costs
	var up := o.dot(up_s); var inward := -o.dot(out_s)
	var above: float = clamp(u.dot(up_s) * 2.5, 0.0, 1.0)          # reaching up: elbows go out/up like real ones
	if up > 0.0: c += W_UP * (1.0 - 0.9 * above) * up * up
	if inward > 0.2: c += W_IN * (inward - 0.2) * (inward - 0.2)
	c += W_POLE * (1.0 - o.dot(pole_dir))
	if not is_nan(prev):
		var dp := wrapf(phi - prev, -PI, PI) / PI
		c += W_SMOOTH * dp * dp
	if W_TWIST > 0.0 and rad > 1e-4:
		var n := (E - S).cross(Wc - E)
		if n.length() > 1e-6:
			var q := Quaternion(((_frame(Wc - E, n) * d.mlh).inverse() * Hb).orthonormalized())   # = _twist, inlined
			var t := absf(wrapf(2.0 * atan2(q.y, q.w), -PI, PI))
			var tx := maxf(t - TWIST_FREE, 0.0)
			c += W_TWIST * (tx * tx + 0.1 * t * t)            # ±70° of pronation/supination (split ~55/45) is comfortable
	return c
