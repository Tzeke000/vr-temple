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
## (avatarfix-1104, research/vr_avatar_ik_2026-11-04.md Issue 3, measured by harness/unit/avatar_arms_unit.gd A1–A5):
##  - the upper arm's ROLL now costs: it was set by the elbow plane alone, so a swivel that kept the wrist straight could buy
##    it with 150–159° of humeral rotation (bruno, kate, oldmoustache, seed_san, jennifer). Twist vs the swing-only neutral
##    outside HUM_IR / HUM_ER (real ~70° IR / ~90° ER) is heavily penalised.
##  - the WRIST is an ellipse, not a cone: flexion/extension 70/60°, radial/ulnar deviation 20/30° (goniometry of 120
##    adults, via Physiotutors / PMC3016043) — read on the hand's MEASURED palm frame — and the hand is clamped to it
##    (it was 60–84° sideways: 3× anatomy). Outside it the swivel turns deviation into flexion, as a real elbow does.
##  - ALL pronation/supination is in the forearm (a real wrist can't twist; FOREARM_SHARE was 0.55 — the other 45 % showed
##    as a candy-wrapper at the wrist). BoneTwistDisperser3D (Godot 4.6+) can only spread twist over bones that exist, and
##    VRMs have no forearm twist bones, so it would do exactly this; real twist bones (skin re-weighting) are a follow-up.
##  - near full reach the swivel is smoothed harder (the elbow circle shrinks to a point and the plane can swing fast).
##  - A-POSE / BENT-ELBOW RIGS (the Bee: arms 58° down, rest elbow bent 31° about a non-hinge axis): the hinge is the upper
##    arm × body forward and the forearm is mapped from a virtually STRAIGHTENED rest arm, so its bend is the anatomical one.
const FOREARM_SHARE := 0.5             ## (armik-1105) twist split forearm/wrist like Unity Humanoid's default + VRArmIK; 1.0 wrung the elbow
const W_BEND := 1.5
const W_TWIST := 1.5              # (radians², like W_BEND) — twist is SPLIT forearm/wrist, bend is not: bend weighs more
const BEND_FREE := deg_to_rad(20.0)
const TWIST_FREE := deg_to_rad(70.0)
const W_UP := 3.0
const W_IN := 3.0
## (headsetfix1-1106) the in-range "comfort" pulls (thumb-up mid-range, wrist centre, small bend, humeral roll) — they made
## EVERY wrist roll/flex swing the elbow, well inside the joints' range (Zeke: "wrist bend ALSO rotates the elbows"). 0 = the
## swivel answers to the hand's orientation only past a joint's real range (the walls); IRIS_ARM_SOFT=1 = old
static var SWIVEL_OPEN := deg_to_rad(float(OS.get_environment("IRIS_SWIVEL_OPEN")) if OS.get_environment("IRIS_SWIVEL_OPEN") != "" else 180.0)   ## (batch3body-1107: ON, opened by the WRIST ELLIPSE only — see OPEN_TW; 0 = off)
var _c_ex := 0.0        ## (headsetfix1-1106) _cost's out-of-range total (wrist ellipse excess + twist/humeral excess, rad)
var _c_wex := 0.0       ## (batch3body-1107) …the wrist ellipse's share alone
var _c_tex := 0.0       ## (batch3body-1107) …the forearm twist's share alone
static func _envf(k: String, dflt: float) -> float: return float(OS.get_environment(k)) if OS.get_environment(k) != "" else dflt
## (batch3body-1107) what opens the adaptive window: the wrist ellipse (deviation a real wrist can't make — the elbow must
## swing: hand flat pointing left, pointing at your own head) weighs 1; forearm twist / humeral excess weigh these (a rolled
## hand with the elbow tucked is the FOREARM's job — Zeke's real elbow stays put)
static var OPEN_TW := _envf("IRIS_SWIVEL_OPEN_TW", 0.0)
static var OPEN_HUM := _envf("IRIS_SWIVEL_OPEN_HUM", 0.0)
static var OPEN_EX0 := _envf("IRIS_SWIVEL_OPEN_EX0", 0.3)    ## excess (rad) below which the window stays shut
static var OPEN_EXN := _envf("IRIS_SWIVEL_OPEN_EXN", 0.5)    ## excess (rad) past EX0 at which it's fully open
static var TWIST_W := _envf("IRIS_SWIVEL_TWW", 0.0)          ## inside the window: the twist excess's weight on the swivel
static var SOFT := float(OS.get_environment("IRIS_ARM_SOFT")) if OS.get_environment("IRIS_ARM_SOFT") != "" else 1.0
static var W_POLE := float(OS.get_environment("IRIS_W_POLE")) if OS.get_environment("IRIS_W_POLE") != "" else 0.35
const W_SMOOTH := 1.5
const ROLL_MAX := deg_to_rad(90.0)     # (armik-1105: half the forearm's ~170°, the other half shows at the wrist; avatarfix-1104 had 178°)
const HUM_IR := deg_to_rad(70.0)        # humeral internal rotation that's free (AAOS 70°; armik-1105: was 48)…
const HUM_ER := deg_to_rad(90.0)        # …and external (AAOS 90°; was 70) — past them it costs W_HUM
const W_HUM := 50.0
const WR_FLEX := deg_to_rad(70.0)       # wrist ellipse: flexion (toward the palm)…
const WR_EXT := deg_to_rad(60.0)        # …extension…
const WR_RAD := deg_to_rad(20.0)        # …radial (toward the thumb)…
const WR_ULN := deg_to_rad(30.0)        # …ulnar deviation
const W_WRIST := 4.0
const SUP_FREE := deg_to_rad(165.0)     # forearm twist from the T-pose's palm-down that's free: supination up to ~170° (palm up)…
const PRO_FREE := deg_to_rad(20.0)      # …but pronation only ~20° (palm-down is already near full pronation; ROM ~80–90° each way
                                        # from thumb-up neutral) — the old cost was ±70° about palm-down, i.e. centred on a limit
const STRETCH := 0.15
const REACH_MAX := 1.6                  ## (floor8b-1120) the arm stretches to put the hand ON the controller up to ×1.6 of the avatar's own arm
static var HAND_ON_CONTROLLER := OS.get_environment("IRIS_HAND_SHORT") != "1"   ## A/B: IRIS_HAND_SHORT=1 ⇒ the old soft-capped (short) arm
const CLAV_UP := 20.0
const CLAV_FWD := 14.0
## (headsetfix1-1106) how far (rad) the hand's orientation may swing the elbow off its position pole; IRIS_SWIVEL_DEV=deg
## (≥ 180 = the old free circle)
static var SWIVEL_DEV := deg_to_rad(float(OS.get_environment("IRIS_SWIVEL_DEV")) if OS.get_environment("IRIS_SWIVEL_DEV") != "" else 6.0)

var arms := []          ## [{side "L"/"R", target Node3D, pole Node3D}] — set by avatar_body
var body: Node3D        ## avatar_body (its basis = the body's facing)
var _st := {}           ## per side: bones, rest data, last swivel / twist
var _last_us := 0
var _dbg := OS.get_environment("IRIS_ARMIK_DEBUG") != ""
static var WRIST_CLAMP := OS.get_environment("IRIS_WRIST_CLAMP") == "1"   ## A/B: =0 ⇒ the hand always exactly on the controller

func setup(sk: Skeleton3D) -> bool:
	_st.clear()
	for a in arms:
		var pre := "Left" if a.side == "L" else "Right"
		var d := {"cl": sk.find_bone(pre + "Shoulder"), "ua": sk.find_bone(pre + "UpperArm"), "la": sk.find_bone(pre + "LowerArm"),
			"hd": sk.find_bone(pre + "Hand"), "phi": NAN, "tau": 0.0, "side_r": a.side == "R"}
		if d.ua < 0 or d.la < 0 or d.hd < 0: return false
		var ru := sk.get_bone_global_rest(d.ua); var rl := sk.get_bone_global_rest(d.la); var rh := sk.get_bone_global_rest(d.hd)
		d["a"] = ru.origin.distance_to(rl.origin); d["b"] = rl.origin.distance_to(rh.origin)
		d["ru"] = ru.basis.orthonormalized(); d["rl"] = rl.basis.orthonormalized(); d["rh"] = rh.basis.orthonormalized()
		d["rel_fh"] = d.rl.inverse() * d.rh                             # hand in forearm frame at rest
		d["ua_local"] = sk.get_bone_rest(d.ua).origin                  # upper arm root in the clavicle's frame
		d["up_dir"] = (rl.origin - ru.origin).normalized(); d["fore_dir"] = (rh.origin - rl.origin).normalized()
		d["par"] = sk.get_bone_parent(d.ua)                            # the humeral twist is measured against this bone
		d["rel_pu"] = (sk.get_bone_global_rest(d.par).basis.orthonormalized().inverse() * d.ru) if d.par >= 0 else d.ru
		# the hand's own palm frame (hand rest-local): fingers, palm normal, radial (thumb-side) — measured from its bones
		var mp := sk.find_bone(pre + "MiddleProximal"); var ip := sk.find_bone(pre + "IndexProximal"); var lp := sk.find_bone(pre + "LittleProximal")
		var fdir: Vector3; var pn: Vector3; var rad: Vector3
		if mp >= 0 and ip >= 0 and lp >= 0:
			fdir = (sk.get_bone_global_rest(mp).origin - rh.origin).normalized()
			var across := sk.get_bone_global_rest(ip).origin - sk.get_bone_global_rest(lp).origin
			pn = ((1.0 if a.side == "L" else -1.0) * fdir.cross(across)).normalized()
			rad = (across - fdir * across.dot(fdir)).normalized()
		else:
			# NO FINGERS (the Bee) — (armik2-1106) the humanoid hand convention every fingered rig here follows (measured on
			# all 11: fingers ≈ hand +Y, palm normal = hand +Z, radial = +X right / −X left, within ~10°), with the fingers
			# along the rest FOREARM (what avatar_body._calibrate_hands maps the controller's fingers onto). It was "palm =
			# skeleton DOWN, fingers = the bone's +Y": the Bee rests in the ANATOMICAL position (arms down, palms FORWARD),
			# so that frame was 90° off about the fingers (flexion read as deviation) and 27° off along them
			fdir = (rh.origin - rl.origin).normalized()
			var pz: Vector3 = rh.basis.orthonormalized() * Vector3.BACK
			pn = (pz - fdir * pz.dot(fdir)).normalized()
			rad = (fdir.cross(pn) if a.side == "R" else pn.cross(fdir)).normalized()
		var inv: Basis = d.rh.inverse()
		d["fdir_l"] = (inv * fdir).normalized(); d["pn_l"] = (inv * pn).normalized(); d["rad_l"] = (inv * rad) if rad != Vector3.ZERO else Vector3.ZERO
		# which way about the finger axis is SUPINATION (the thumb rolling up from the T-pose's palm-down), hand-local
		# (armik2-1106) from the palm frame: supination rolls the thumb toward the BACK of the hand (palm-down ⇒ thumb up).
		# It tested "thumb toward skeleton UP" — the same on a palm-down T-pose, degenerate on a palms-forward rest
		d["sup"] = 1.0 if (d.fdir_l as Vector3).cross(d.rad_l).dot(-(d.pn_l as Vector3)) >= 0.0 else -1.0
		d["rho"] = 0.0
		_st[a.side] = d
	return true

## (d7a-mapfix-1115) WHERE THIS ARM'S ROOT WILL BE for a hand-bone target W (world): the UpperArm after the clavicle assist below
## (lift + protraction), from the clavicle's pose as it is BEFORE this frame's solve — the same numbers _solve uses. The body
## mapping (avatar_body._remap_palms → BodyModel.remap) hangs the arm from it, so an extension fraction lands on the arm the IK
## really bends: from the neutral shoulder a reaching arm came out 2–4 cm short (a straight real arm bent; palm-out on the
## zombie flipped the elbow — unit/avatar_elbow_unit E1 mapped).
func assisted_root(side: String, W_world: Vector3) -> Vector3:
	var sk := get_skeleton()
	if sk == null or body == null or not _st.has(side): return W_world * NAN
	var d: Dictionary = _st[side]
	if d.cl < 0: return sk.global_transform * sk.get_bone_global_pose(d.ua).origin
	var sinv := sk.global_transform.affine_inverse()
	var sb := sk.global_transform.basis.orthonormalized().inverse()
	var up_s: Vector3 = (sb * Vector3.UP).normalized()
	var fwd_s: Vector3 = (sb * (body.global_transform.basis * Vector3.FORWARD)).normalized()
	var right_s: Vector3 = (sb * (body.global_transform.basis * Vector3.RIGHT)).normalized()
	var out_s: Vector3 = right_s if side == "R" else -right_s
	var cg := sk.get_bone_global_pose(d.cl)
	var S0: Vector3 = (cg * Transform3D(Basis(), d.ua_local)).origin
	var r := _clav_rot(d, sinv * W_world, S0, up_s, fwd_s, out_s)
	return sk.global_transform * (cg.origin + r * (S0 - cg.origin))

static func _clav_rot(d: Dictionary, W: Vector3, S0: Vector3, up_s: Vector3, fwd_s: Vector3, out_s: Vector3) -> Basis:
	var v: Vector3 = (W - S0) / maxf(d.a + d.b, 0.01)
	var lift: float = clamp((v.dot(up_s) - 0.1) / 0.8, 0.0, 1.0)
	var reach: float = clamp((v.dot(fwd_s) - 0.45) / 0.45, 0.0, 1.0) + clamp(-v.dot(out_s) / 0.5, 0.0, 1.0) * 0.6
	return Basis(fwd_s, deg_to_rad(CLAV_UP * lift) * (-1.0 if d.side_r else 1.0)) \
		* Basis(up_s, deg_to_rad(CLAV_FWD * clamp(reach, 0.0, 1.0)) * (1.0 if d.side_r else -1.0))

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
			var r := _clav_rot(d, W, S0, up_s, fwd_s, out_s)          # (d7a-mapfix-1115: shared with assisted_root)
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
		# (floor8b-1120, Zeke 11-20 in VR: "this is NOT where my actual hand is" · "I'm poking my ELBOW, not my wrist" · "baby
		# arms" · his hand stopped ~15 cm above the floor) THE DRAWN HAND IS ON THE CONTROLLER: the soft +15 % above left a real
		# straight arm 4–25 cm short on every bundled avatar (harness unit/hand_reach_unit R1, measured before the fix) — the
		# rest of the gap is stretched too, up to REACH_MAX (past that the target is not a hand: a lost controller, a teleport).
		if HAND_ON_CONTROLLER and need > 0.9995: kst = maxf(kst, minf(need / 0.9995, REACH_MAX))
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
			# (avatarfix-1104) the UPPER arm's rest direction, and the forearm mapped from a virtually straightened rest arm (a
			# bent-elbow rest — the Bee's 31° — no longer tilts the hinge); identical to before on a straight T-pose
			var ad: Vector3 = d.up_dir
			d["hinge_s"] = ad.cross(fwd_s).normalized()
			var straighten := Basis(Quaternion(d.fore_dir, ad)) if (d.fore_dir as Vector3).angle_to(ad) > 1e-4 else Basis()
			d["mu"] = _frame(ad, d.hinge_s).inverse() * d.ru        # rest hinge frame → bone (constant)
			d["ml"] = _frame(ad, d.hinge_s).inverse() * (straighten * d.rl)
			d["mlh"] = (d.ml * d.rel_fh)
			# (armik2-1106) REST FOREARM ROTATION: the twist cost's anatomical range is centred on the T-pose's palm-down
			# (thumb forward on a neutral humerus — palm toward the thigh with the arm hanging), i.e. palm normal = −hinge
			# (right) / +hinge (left). A rig whose rest palm faces elsewhere — the Bee: palms FORWARD, 90° supinated — had
			# its zero there instead, so a palm-down hand cost as 90° of pronation past the free 20°. rho = the rest hand's
			# own forearm rotation, measured on the straightened rest arm: ~0 on T-pose rigs
			var fs: Vector3 = (straighten * (d.rh * d.fdir_l)).normalized()
			var ps: Vector3 = straighten * (d.rh * d.pn_l); ps = (ps - fs * ps.dot(fs)).normalized()
			var pr: Vector3 = (-1.0 if d.side_r else 1.0) * (d.hinge_s as Vector3); pr = (pr - fs * pr.dot(fs)).normalized()
			var al := atan2(fs.dot(ps.cross(pr)), ps.dot(pr))       # rest palm → neutral, about the fingers
			d.rho = -al * float(d.sup)
			if _dbg: print("[armik] %s rest forearm rotation %.0f° (supination +)" % [a.side, rad_to_deg(d.rho)])
		var best := 0.0; var best_c := INF
		var prev: float = d.phi
		d["inv_pu"] = ((sk.get_bone_global_pose(d.par).basis.orthonormalized() if d.par >= 0 else Basis()) * d.rel_pu).inverse()
		var straight: float = smoothstep(0.88, 0.995, need)               # near full reach: the elbow circle shrinks to a point
		# (this arm's constants for _cost, in typed members: dictionary lookups in the 14-candidate loop cost ~40 %)
		_c_ws = W_SMOOTH * (1.0 + 2.0 * straight); _c_mlh = d.mlh; _c_mu = d.mu; _c_inv_pu = d.inv_pu
		_c_fl = d.fdir_l; _c_pn = d.pn_l; _c_rad = d.rad_l; _c_sgn = 1.0 if d.side_r else -1.0; _c_sup = d.sup; _c_rho = d.rho
		# 8-way scan of the whole circle every frame (a local search around last frame's swivel got stuck in local
		# minima — left/right differed 24° on one pose, measured), then 3 refinement passes (15° → 5° → 1.7°)
		if SCAN_ENV and a.side == "R" and FileAccess.file_exists("/tmp/armik_scan_now"):   # (harness armik_replay debug)
			DirAccess.remove_absolute("/tmp/armik_scan_now"); _scan = true
			for k in 12: _cost(d, k * TAU / 12.0, S, C, rad, e1, e2, Wc, u, Hb, hand_y, pole_dir, up_s, out_s, NAN)
			_scan = false
		var cands := []
		var step0 := TAU / 8.0
		# (headsetfix1-1106) THE ELBOW STAYS NEAR WHERE THE ARM'S POSITION PUTS IT: the hand's ORIENTATION (twist, wrist
		# ellipse, bend) may only fine-tune the swivel within ±SWIVEL_DEV of the position pole — the forearm/wrist take the
		# rest. Free over the whole circle, a palm turned out flipped the elbow 180° (zombie), a wrist roll/flex with the hand
		# still moved the elbow up to 41 cm, a hand roll with the elbow tucked at the hip swung it 15–18 cm to the other side
		# (Zeke deploy 1, 21:44–21:49; unit/avatar_elbow_unit E1–E3). A real elbow's swivel follows the shoulder + hand
		# POSITION; pronation/supination is the forearm's.
		var phi_pole := atan2(pole_dir.dot(e2), pole_dir.dot(e1))
		var dev: float = SWIVEL_DEV
		# ADAPTIVE: the window stays SWIVEL_DEV while the wrist + forearm + humerus are inside their real range with the elbow
		# AT the pole, and opens (≤ SWIVEL_OPEN) only as far as they're past it — the elbow helps only when the joints can't
		if dev < PI and SWIVEL_OPEN > dev:
			_c_ex = 0.0; _c_wex = 0.0; _c_tex = 0.0
			_cost(d, phi_pole, S, C, rad, e1, e2, Wc, u, Hb, hand_y, pole_dir, up_s, out_s, NAN)
			var ex := _c_wex + OPEN_TW * _c_tex + OPEN_HUM * (_c_ex - _c_wex - _c_tex)
			dev = lerpf(dev, SWIVEL_OPEN, clampf((ex - OPEN_EX0) / OPEN_EXN, 0.0, 1.0))
		if dev < PI:
			step0 = dev / 3.0
			for k in 7: cands.append(phi_pole + (k - 3) * step0)
		else:
			for k in 8: cands.append(k * step0)
		for pass_ in 3:
			for phi in cands:
				if dev < PI and absf(wrapf(phi - phi_pole, -PI, PI)) > dev + 1e-4: continue
				var c := _cost(d, phi, S, C, rad, e1, e2, Wc, u, Hb, hand_y, pole_dir, up_s, out_s, prev)
				if c < best_c: best_c = c; best = phi
			var step := step0 / pow(3.0, pass_ + 1)
			cands = [best - step, best + step]
		# temporal smoothing of the swivel (frame-rate independent), then the bones
		var phi_s: float = best if is_nan(prev) else lerp_angle(prev, best, 1.0 - exp(-dt / (0.06 + 0.08 * straight)))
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
		if abs(tau) > ROLL_MAX: tau = wrapf(tau, -PI, PI)   # …but past the forearm's roll take the short way (±178° look alike)
		d.tau = tau
		if _dbg and a.side == "R" and Engine.get_process_frames() % 30 == 0:
			print("[armik] phi %.0f tau_raw %.1f tau %.1f roll %.1f |W-S| %.3f reach %.3f" % [rad_to_deg(phi_s), rad_to_deg(_twist(d, fl, Hb)), rad_to_deg(tau), rad_to_deg(tau * FOREARM_SHARE), to.length(), A + B])
		var roll: float = clamp(tau * FOREARM_SHARE, -ROLL_MAX, ROLL_MAX)
		var fl_r := Basis((Wc - E).normalized(), roll) * fl   # radius over ulna
		# (avatarfix-1104) with the wrist bent, a roll about the FOREARM leaves a little twist about the HAND's axis: two
		# corrections take it out (the hand's twist is measured where the skin would show it)
		for it in 2:
			var res := _twist(d, fl_r, Hb)
			if absf(res) < deg_to_rad(0.5): break
			roll = clampf(roll + res * FOREARM_SHARE, -ROLL_MAX, ROLL_MAX)
			fl_r = Basis((Wc - E).normalized(), roll) * fl
		sk.set_bone_global_pose(d.ua, Transform3D(fu, S))
		sk.set_bone_global_pose(d.la, Transform3D(fl_r, E))
		# 5. hand: the controller's orientation, at the end of the forearm — clamped to the wrist's ellipse (avatarfix-1104)
		sk.set_bone_global_pose(d.hd, Transform3D(_wrist_clamp(d, fl_r * d.rel_fh, Hb), Wc))

## hand twist about the forearm axis, relative to the rest relation (radians)
func _twist(d: Dictionary, fl: Basis, Hb: Basis) -> float:
	var q := Quaternion(((fl * d.rel_fh).inverse() * Hb).orthonormalized())
	return wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(d.fdir_l), q.w), -PI, PI)     # (about the hand's measured finger axis)

## the hand's swing vs the forearm (q = rest-relative hand rotation, hand-local) read on the measured palm frame:
## Vector2(flexion + toward the palm, deviation + toward the thumb), radians
static func _wrist_angles(d: Dictionary, q: Quaternion) -> Vector2:
	var a: Vector3 = d.fdir_l
	var f: Vector3 = q * a                              # (= the swing's: the twist about the finger axis leaves it alone)
	f = Quaternion(a, -2.0 * atan2(Vector3(q.x, q.y, q.z).dot(a), q.w)) * f   # …read on the radius (armik2-1106, see _cost)
	return Vector2(asin(clampf(f.dot(d.pn_l), -1.0, 1.0)), asin(clampf(f.dot(d.rad_l), -1.0, 1.0)))

## how far outside the wrist's ellipse (0 = on/inside it; 1 = twice its size)
static func _wrist_excess(w: Vector2) -> float:
	var fx: float = w.x / (WR_FLEX if w.x > 0.0 else WR_EXT); var dx: float = w.y / (WR_RAD if w.y > 0.0 else WR_ULN)
	return maxf(sqrt(fx * fx + dx * dx) - 1.0, 0.0)

## the hand basis, its swing vs the forearm (F = the forearm-implied rest hand) pulled back onto the wrist's ellipse; the
## twist is the forearm's — the hand matches the controller everywhere a real wrist could
func _wrist_clamp(d: Dictionary, F: Basis, Hb: Basis) -> Basis:
	var q := Quaternion((F.inverse() * Hb).orthonormalized())
	var w := _wrist_angles(d, q)
	var ex := _wrist_excess(w)
	if ex <= 0.0 or not WRIST_CLAMP: return Hb
	var a: Vector3 = d.fdir_l
	var qv := Vector3(q.x, q.y, q.z)
	var tw := Quaternion(a.x * qv.dot(a), a.y * qv.dot(a), a.z * qv.dot(a), q.w)
	tw = tw.normalized() if tw.length() > 1e-6 else Quaternion()
	var sw := q * tw.inverse()
	var sc: float = 1.0 / (1.0 + ex)                              # the same direction of bend, scaled onto the ellipse
	for it in 3:                                                  # (asin isn't linear: settle onto the boundary)
		var e2 := _wrist_excess(_wrist_angles(d, Quaternion().slerp(sw, sc) * tw))
		if e2 <= 0.002: break
		sc /= (1.0 + e2)
	return (F * Basis(Quaternion().slerp(sw, sc) * tw)).orthonormalized()

var _c_ws := W_SMOOTH
var _c_mlh := Basis(); var _c_mu := Basis(); var _c_inv_pu := Basis()
var _c_fl := Vector3.UP; var _c_pn := Vector3.DOWN; var _c_rad := Vector3.FORWARD; var _c_sgn := 1.0; var _c_sup := 1.0; var _c_rho := 0.0
func _cost(d: Dictionary, phi: float, S: Vector3, C: Vector3, rad: float, e1: Vector3, e2: Vector3, Wc: Vector3, u: Vector3,
		Hb: Basis, hand_y: Vector3, pole_dir: Vector3, up_s: Vector3, out_s: Vector3, prev: float) -> float:
	var o := e1 * cos(phi) + e2 * sin(phi)
	var E := C + o * rad
	var fore := (Wc - E).normalized()
	var bend := fore.angle_to(hand_y)
	var ex := maxf(bend - BEND_FREE, 0.0)
	var c := W_BEND * 0.2 * (ex * ex + 0.2 * bend * bend * SOFT)     # (a little of the old cone: the ellipse below does the work)
	var up := o.dot(up_s); var inward := -o.dot(out_s)
	var above: float = clamp(u.dot(up_s) * 2.5, 0.0, 1.0)          # reaching up: elbows go out/up like real ones
	if up > 0.0: c += W_UP * (1.0 - 0.9 * above) * up * up
	if inward > 0.2: c += W_IN * (inward - 0.2) * (inward - 0.2)
	if inward > 0.55: c += 400.0 * (inward - 0.55) * (inward - 0.55)   # (avatarfix-1104) a wall: an elbow INTO the torso clips
	c += W_POLE * (1.0 - o.dot(pole_dir))
	if not is_nan(prev):
		var dp := wrapf(phi - prev, -PI, PI) / PI
		c += _c_ws * dp * dp
	if W_TWIST > 0.0 and rad > 1e-4:
		var n := (E - S).cross(Wc - E)
		if n.length() > 1e-6:
			var F0 := _frame(Wc - E, n) * _c_mlh
			var q := Quaternion(F0.inverse() * Hb)   # = _twist, inlined (all orthonormal)
			var fl: Vector3 = _c_fl
			var t_raw := wrapf(2.0 * atan2(q.x * fl.x + q.y * fl.y + q.z * fl.z, q.w), -PI, PI)
			# (avatarfix-1104) cost it on the forearm's ANATOMICAL range (supination +)
			var t := t_raw * _c_sup + _c_rho                                  # (+ the rest's own rotation, armik2-1106)
			# (armik-1105) the wrist is read AFTER the forearm's roll (as _solve builds it): read on the un-rolled forearm, a
			# pronated/supinated hand's flexion showed up as sideways deviation (rolled 90° they swap) — "it thinks my wrist
			# can't bend": the swivel fought a deviation that was really an ordinary flexion
			q = Quaternion((Basis((Wc - E).normalized(), clampf(t_raw * FOREARM_SHARE, -ROLL_MAX, ROLL_MAX)) * F0).inverse() * Hb)
			var tx := maxf(t - SUP_FREE, 0.0) + maxf(-PRO_FREE - t, 0.0)
			_c_ex = tx; _c_tex = tx
			var tm := t - 0.5 * (SUP_FREE - PRO_FREE)                         # (mid-range ≈ thumb up)
			c += W_TWIST * (4.0 * tx * tx * (TWIST_W if SWIVEL_DEV < PI else 1.0) + 0.1 * tm * tm * SOFT)
			# WRIST ELLIPSE (avatarfix-1104): flexion is cheap, sideways deviation is not
			var f: Vector3 = q * fl
			# (armik2-1106) read on the RADIUS: the wrist's flex/deviation axes ride on the radius, which carries ALL the
			# pronation; the forearm bone carries FOREARM_SHARE of it, so the rest (up to ~45°) is undone first — read on the
			# half-rolled bone, a pronated hand's flexion still leaked into deviation (overhead palm-out: −40° "ulnar")
			var tr := 2.0 * atan2(q.x * fl.x + q.y * fl.y + q.z * fl.z, q.w)
			f = Quaternion(fl, -tr) * f
			var wf := asin(clampf(f.dot(_c_pn), -1.0, 1.0)); var wd := asin(clampf(f.dot(_c_rad), -1.0, 1.0))
			var fx: float = wf / (WR_FLEX if wf > 0.0 else WR_EXT); var dx: float = wd / (WR_RAD if wd > 0.0 else WR_ULN)
			var we := maxf(sqrt(fx * fx + dx * dx) - 1.0, 0.0)
			_c_ex += we; _c_wex = we
			c += W_WRIST * (we * we * 4.0 + 0.15 * SOFT * (wf * wf / (WR_FLEX * WR_FLEX) + wd * wd / (WR_RAD * WR_RAD)))
			# HUMERAL ROTATION (avatarfix-1104): the upper arm's twist vs its swing-only neutral (rest relative to its parent)
			var qu := Quaternion(_c_inv_pu * (_frame(E - S, n) * _c_mu))
			var hum := wrapf(2.0 * atan2(qu.y, qu.w), -PI, PI) * _c_sgn     # + = external rotation
			var hx := maxf(hum - HUM_ER, 0.0) + maxf(-HUM_IR - hum, 0.0)
			_c_ex += hx
			var hw := maxf(hx - deg_to_rad(20.0), 0.0)                          # …and a wall 20° past them (anatomy's real end)
			c += W_HUM * hx * hx + 0.05 * SOFT * hum * hum + 2000.0 * hw * hw
			if _scan: print("[scan] phi %4.0f up %.2f in %.2f twist %5.0f wf %4.0f wd %4.0f hum %5.0f total %.2f" % [rad_to_deg(phi), up, inward, rad_to_deg(t), rad_to_deg(wf), rad_to_deg(wd), rad_to_deg(hum), c])
	return c
var _scan := false
static var SCAN_ENV := OS.get_environment("IRIS_ARMIK_SCAN") != ""   ## (armik-1105) harness: dump the swivel cost terms once
