extends RefCounted
## RIFLE HOLD + SCOPE MATH (rifle6b-1114, DK-49 / 6B) — pure functions, no nodes, so unit/firearm_unit drives them directly.
## BONELAB's design (research/bonelab_bas_deep_2026-11-13.md §3.6 VirtualController / RifleVirtualController, §4.2 ScopeManager),
## LEARNED and REWRITTEN as our own code:
##   · TWO-HAND POSE: with a hand on the trigger grip and one on the support grip, the gun follows the LINE BETWEEN THE HANDS
##     (look rotation primary → secondary), its roll from the primary hand — line_pose(). That is why a long gun held in two
##     hands is steady: no single wrist steers it.
##   · DESYNC: soft 0.18 arm lengths / 16°, hard 0.58 arm lengths / 142° (§3.6 class constants). Past HARD the support hand is
##     torn off the gun (force-detach + a tap) — desync().
##   · SHOULDER: the butt-stock point (0.06 m along the stock) is pulled toward the shoulder point when it is within maxDistance —
##     a SOFT constraint on the hold target (rotate about the primary grip, eased ~10/s), not a collision — shoulder_turn().
##   · SCOPE: render only when the head is within 1.0 m of the scope AND looking down it (dot > 0.85); render every (skip+1)
##     frames; between renders, rotate the stale picture by how far the scope has turned since — scope_live(), scope_delta().
const ARM_M := 0.65                  ## [inf] one arm length (shoulder → grip) for an average adult — BONELAB measures it per avatar
const SOFT_ARM := 0.18               ## [§3.6] soft desync, arm lengths …
const SOFT_DEG := 16.0               ## … and degrees
const HARD_ARM := 0.58               ## [§3.6] hard desync ⇒ the hand is force-detached
const HARD_DEG := 142.0
const STOCK_OFF := 0.06              ## [§3.6] the butt-stock point sits 0.06 m along the stock from its end
const SHOULDER_RATE := 10.0          ## [§3.6] Lerp at ~10 × the tick (eased toward the shoulder)
const SCOPE_NEAR_M := 1.0            ## [§4.2] the head within this of the scope …
const SCOPE_DOT := 0.85              ## … and looking down it (dot(head fwd, scope fwd) > this, ~32°) ⇒ the scope camera renders

## the gun's pose from two hands: the PRIMARY hand's grip transform T1 (where the gun would be from that hand alone), the
## SECONDARY hand's world position h2, and the support grip in the gun's frame `sec_local` → the gun turned about the primary
## grip `prim_local` so its support grip lies on the line toward h2 (roll kept from T1 — the hands' line fixes only 2 axes).
static func line_pose(T1: Transform3D, prim_local: Vector3, sec_local: Vector3, h2: Vector3) -> Transform3D:
	var piv: Vector3 = T1 * prim_local
	var from: Vector3 = (T1 * sec_local) - piv
	var to: Vector3 = h2 - piv
	if from.length() < 1e-4 or to.length() < 1e-4: return T1
	var q := Quaternion(from.normalized(), to.normalized())
	var R := Basis(q)
	return Transform3D(R * T1.basis, piv + R * (T1.origin - piv))

## how far the support hand is from where the gun says it should be: dist (m) between the hand and its grip, and the angle
## (deg) between the hand's forward and the grip's → "ok" | "soft" | "hard" (+ the numbers)
static func desync(hand_pos: Vector3, grip_pos: Vector3, hand_fwd: Vector3, grip_fwd: Vector3, arm_m := ARM_M) -> Dictionary:
	var d := hand_pos.distance_to(grip_pos)
	var a := rad_to_deg(hand_fwd.normalized().angle_to(grip_fwd.normalized())) if hand_fwd.length() > 1e-4 and grip_fwd.length() > 1e-4 else 0.0
	var lvl := "ok"
	if d > HARD_ARM * arm_m or a > HARD_DEG: lvl = "hard"
	elif d > SOFT_ARM * arm_m or a > SOFT_DEG: lvl = "soft"
	return {"level": lvl, "dist_m": d, "deg": a, "dist_arm": d / maxf(arm_m, 1e-3)}

## the shoulder: the rotation (about the primary grip `piv`) that turns the stock point `stock` toward `shoulder`, scaled by
## the ease weight w (0..1). Only when the stock is within max_m of the shoulder (outside ⇒ identity: hip / one-hand carry).
static func shoulder_turn(piv: Vector3, stock: Vector3, shoulder: Vector3, max_m: float, w: float) -> Basis:
	if max_m <= 0.0 or stock.distance_to(shoulder) > max_m: return Basis()
	var a := stock - piv; var b := shoulder - piv
	if a.length() < 1e-3 or b.length() < 1e-3: return Basis()
	return Basis(Quaternion().slerp(Quaternion(a.normalized(), b.normalized()), clampf(w, 0.0, 1.0)))

## the eased weight for one tick (Lerp at rate/s, BONELAB's 10 × fixedDeltaTime)
static func ease_w(rate: float, dt: float) -> float: return clampf(rate * dt, 0.0, 1.0)

## the shoulder point from the head: a shoulder sits ~0.17 m to the side, 0.22 m below and a little behind the eyes
## (adult anthropometry: biacromial breadth ~0.38 m, eye → acromion ~0.22 m) — on the side of the trigger hand
static func shoulder_from_head(head: Transform3D, right_side: bool) -> Vector3:
	return head * Vector3(0.17 if right_side else -0.17, -0.22, 0.06)

## (rifle6b) where the STOCK point wants to be for a cheek weld: the eye sits over the comb, so the stock rides `drop` below the
## eye (= the gun's sight height above its stock point: then the sight line passes through the eye), a little to the trigger side
## (the butt in the shoulder pocket, ~5 cm out from the eye) and ~10 cm behind it. [inf — no body tracking; a headset feel check]
static func stock_spot(head: Transform3D, right_side: bool, drop: float) -> Vector3:
	return head * Vector3(0.05 if right_side else -0.05, -clampf(drop, 0.03, 0.2), 0.10)

## (guns8e4-1122, DK-8E G4 — Zeke VR 11-22 22:57/22:59: "pointing the gun UP shouldn't take it off your SHOULDER"; aiming at the sky
## "glitches it off the shoulder ring") the cheek-weld spot hangs off the TORSO, not the head. Root cause: stock_spot is in the HEAD's
## frame, so every head PITCH swings it about the eye — looking up at the sky (head ~60–85° up) carried "drop below + 10 cm behind the
## eye" forward/up by 2·r·sin(pitch/2) (r = √(drop² + 0.1²): 0.14–0.2 m) ⇒ 0.19–0.27 m off a butt that never left the shoulder,
## past shoulder_m (0.2) ⇒ the soft pull let go. A shoulder doesn't pitch with the head: BONELAB's RifleVirtualController takes the
## shoulder from the BODY. Ours (no body tracking): the head's position + its YAW only (the forward that the face points, flattened;
## looking straight up/down it comes from the head's up), so pitching the head or swinging the muzzle up about the shoulder leaves the
## spot where the butt is. Level head = stock_spot exactly. Guard: harness unit/guns8e4_unit.gd S1 (every stock gun, muzzle −30°…+85°
## about the shoulder with the head looking along it ⇒ stays shouldered) + S2 (level head: the same spot as before).
static func yaw_basis(head: Basis) -> Basis:
	var fz: Vector3 = -head.z; var fy: Vector3 = -head.y
	var f := Vector3(fz.x, 0.0, fz.z) + Vector3(fy.x, 0.0, fy.z) * signf(fz.y)
	if f.length() < 1e-4: f = Vector3.FORWARD
	return Basis.looking_at(f.normalized(), Vector3.UP)
static func stock_spot_body(head: Transform3D, right_side: bool, drop: float) -> Vector3:
	return head.origin + yaw_basis(head.basis.orthonormalized()) * Vector3(0.05 if right_side else -0.05, -clampf(drop, 0.03, 0.2), 0.10)

## ── (gfshoulder-1123, DK-GF-4 — Zeke VR 11-23 22:18 "can't aim up", 22:22 "lift my LEFT hand, the gun won't follow", 22:40 bolt sniper "I
## cannot aim down the sight") THE SHOULDER IS A CHEST PATCH, NOT A POINT. Root cause: the pull aimed the stock at ONE point (stock_spot_body:
## 5 cm out, `drop` below and 10 cm behind the eyes) and turned the gun about the grip toward it (×0.5) — so every aim that put the butt
## anywhere ELSE on the body (a real shoulder pocket is ~13 cm out and ~20 cm down; a pitched gun's butt slides down the chest; the bolt
## sniper's butt sits 23 cm behind the eye when the eye is at the eyepiece) was pulled back toward that point: 5–35° off the hands
## (harness unit/gfshoulder_unit P1/P2/A1/A2, red on main 9cb518af).
## BONELAB [asm RifleVirtualController.OnVirtualControllerSolve + ShoulderPoint 0x2489DC0 + CalcShoulder 0x2488CE0, specs/bonelab_gun_complete
## §6]: the contact is the butt's projection on the patch P(t) = lerp(L, R, t.x) + (sacrum − mid(L,R)) × t.y (t clamped 0..1; L/R/sacrum lifted
## 0.06 along the chest's up); the gap C − butt LOSES its into-the-chest component (one-sided: a butt inside the body is pushed out by a
## translation, never turned); d = |gap|, w = (maxDistance − d)/maxDistance, rotation = Lerp(I, FromTo(pivot→butt, pivot→contact), w × 0.75);
## t eases at (1 + 15·max(0, 1 − 10·gap_in))·dt. ⇒ a butt anywhere ON the chest gets NO correction: the gun pitches/yaws with the hands.
## OURS (no tracked chest — the patch comes from the head, so it carries the head's error):
##   · the shoulder line 0.16 m below the eyes (0.22 acromion − BONELAB's 0.06 lift), ±0.18 m out (climb_phys.SHOULDER_*), its FRONT plane
##     AT the eyes' plane (acromion 7 cm behind the eyes — body_model shoulder_fwd — minus deltoid + chest ≈ the eye plane) [inf]: a 3 cm-behind
##     plane put a real right pocket "in front of the chest" as soon as the head turned 20° off the torso (gfshoulder P1 at yaw −20°);
##     the sacrum 0.50 m below the shoulder line (0.30 H) [inf];
##   · ABOVE the shoulder line is free too (one-sided, like the depth): the only way a VR butt gets up there is a cheek weld (the eye down
##     on the sights, a scope at the eye) — and a head-made shoulder line can't tell how far the player bent his neck;
##   · inside depth past PATCH_DEEP_M counts as off (a "shouldered" butt 30+ cm inside the chest is a gun held beside/behind you);
##   · no positionMult push: BONELAB pushes a butt that is INSIDE its (tracked) chest out — ours would shove the sniper's eyepiece off the eye.
const PATCH_SH_DOWN := 0.16          ## m below the eyes: the shoulder line (lifted 0.06 as BONELAB)
const PATCH_SH_SIDE := 0.18          ## m out to each side
const PATCH_FRONT := 0.0             ## m behind the eyes: the chest/shoulder front plane
const PATCH_SACRUM := 0.50           ## m below the shoulder line
const PATCH_DEEP_M := 0.30           ## m behind the front plane: deeper than this is not "on the shoulder"
const SHOULDER_ROT := 0.75           ## [bundle MP5 rotationMult] the share of the correction (the hands always keep ≥ 25 %)
## (gfpolish-1124, gfshoulder owed #4) THE PLAYER'S OWN SHOULDERS: with the player body P (body_model.player — the CALIBRATED shoulder width,
## drop below the eyes and depth behind them; population estimates from the height when uncalibrated) the patch is built from them × the
## tracking scale s (BONELAB CalcShoulder takes the avatar rig's real L/R shoulders + sacrum): side = shoulder_w/2, the line = shoulder_drop −
## PATCH_LIFT (BONELAB's 0.06 lift), the front plane = shoulder_fwd − PATCH_CHEST (deltoid + chest in front of the acromion: the old 0.0 front
## for the default 0.07), the sacrum = the shoulder height − hip_h. No P ⇒ the head-based constants above.
const PATCH_LIFT := 0.06             ## m: BONELAB lifts the contact line above the acromion
const PATCH_CHEST := 0.07            ## m: deltoid + chest in front of the acromion
static func patch_dims(P: Dictionary, s: float) -> Vector4:      ## (side, down, front, sacrum) m
	if P.is_empty() or not P.has("shoulder_w"): return Vector4(PATCH_SH_SIDE, PATCH_SH_DOWN, PATCH_FRONT, PATCH_SACRUM)
	var sc: float = s if is_finite(s) and s > 0.0 else 1.0
	var drop: float = float(P.shoulder_drop)
	var sac: float = (float(P.eye) - drop) - float(P.hip_h) if P.has("eye") and P.has("hip_h") else PATCH_SACRUM
	return Vector4(float(P.shoulder_w) * 0.5, maxf(drop - PATCH_LIFT, 0.05), float(P.shoulder_fwd) - PATCH_CHEST, clampf(sac, 0.25, 0.8)) * sc
## the patch for a head transform (yaw-only body frame): {L, R, S (sacrum), fwd (out of the chest), up}
static func shoulder_patch(head: Transform3D, P := {}, s := 1.0) -> Dictionary:
	var B := yaw_basis(head.basis.orthonormalized())
	var o := head.origin
	var dm := patch_dims(P, s)
	var Lp: Vector3 = o + B * Vector3(-dm.x, -dm.y, dm.z)
	var Rp: Vector3 = o + B * Vector3(dm.x, -dm.y, dm.z)
	return {"L": Lp, "R": Rp, "S": (Lp + Rp) * 0.5 + B * Vector3(0, -dm.w, 0), "fwd": B * Vector3.FORWARD, "up": B * Vector3.UP}
## BONELAB ShoulderPoint: the 2-D patch coordinate of point p (t.x along L→R, t.y from the shoulder line toward the sacrum), UNclamped
static func patch_t(pa: Dictionary, p: Vector3) -> Vector2:
	var u: Vector3 = (pa.R as Vector3) - (pa.L as Vector3); var ul := u.length()
	var v: Vector3 = (pa.S as Vector3) - ((pa.L as Vector3) + (pa.R as Vector3)) * 0.5; var vl := v.length()
	var x := (p - (pa.L as Vector3)).dot(u / ul)
	var rest := p - ((pa.L as Vector3) + u / ul * x)
	return Vector2(x / ul, rest.dot(v / vl) / vl)
static func patch_point(pa: Dictionary, t: Vector2) -> Vector3:     ## BONELAB CalcShoulder
	var mid: Vector3 = ((pa.L as Vector3) + (pa.R as Vector3)) * 0.5
	return (pa.L as Vector3).lerp(pa.R as Vector3, t.x) + ((pa.S as Vector3) - mid) * t.y
## the contact for butt point p: → {t (clamped; t.y < 0 kept = above the line, free), c (contact), gap (c − p with the free parts removed),
## d (|gap|), gap_in (signed: > 0 = p is INSIDE the chest by that much, < 0 = in front of it)}
static func shoulder_contact(pa: Dictionary, p: Vector3) -> Dictionary:
	var tr := patch_t(pa, p)
	var t := Vector2(clampf(tr.x, 0.0, 1.0), clampf(tr.y, minf(tr.y, 0.0), 1.0))   # above the shoulder line: stays (cheek weld)
	var c := patch_point(pa, t)
	var f: Vector3 = pa.fwd
	var gap := c - p
	var g_in := gap.dot(f)                                      # > 0 ⇒ the contact is in FRONT of the butt ⇒ the butt is inside the chest
	if g_in > 0.0: gap -= f * minf(g_in, PATCH_DEEP_M)          # one-sided (BONELAB) — but only so deep
	return {"t": t, "c": c, "gap": gap, "d": gap.length(), "gap_in": g_in}
## BONELAB's weight: linear to 0 at max_m, × rotationMult
static func shoulder_weight(d: float, max_m: float) -> float:
	if max_m <= 0.0: return 0.0
	return clampf((max_m - d) / max_m, 0.0, 1.0) * SHOULDER_ROT
## BONELAB's t ease rate for one tick: (1 + 15·max(0, 1 − 10·gap_in))·dt (gap_in signed) — 16/s on the chest, 1/s once 10 cm inside
static func patch_ease(gap_in: float, dt: float) -> float: return clampf((1.0 + 15.0 * maxf(0.0, 1.0 - 10.0 * gap_in)) * dt, 0.0, 1.0)

## [§4.2] trick 1: does anyone need this scope's picture this frame?
static func scope_live(head_pos: Vector3, head_fwd: Vector3, scope_pos: Vector3, scope_fwd: Vector3) -> bool:
	if head_pos.distance_to(scope_pos) > SCOPE_NEAR_M: return false
	return head_fwd.normalized().dot(scope_fwd.normalized()) > SCOPE_DOT

## (scopefix-1114, tower 3060 A/B in research tower6b_1114) THE SCOPE VIEW DRAWS LIKE THE MAIN VIEW. It used to be MSAA OFF while the main
## view ran 2× ⇒ every material seen through it needed its OWN pipeline variant: the first look at a new place built 12–28 of them
## (worst frame 19–30 ms). At the main view's MSAA the same looks built 0–2 (worst 8–11 ms); steady cost unchanged (512² at 2×).
## → the scope SubViewport's msaa_3d = the MAIN viewport's (the root: in VR the root carries the XR AA), re-read every render
## so a Settings change follows at once.
static func scope_msaa(main_msaa: int) -> int: return main_msaa
## the scope's far plane: at 3.5× / 6.5° fov nothing worth seeing is past 600 m (was 1500 — the far city + skyline through it)
const SCOPE_FAR_M := 600.0
## what the scope camera must never draw: my own avatar (2, mirror-only) + my first-person body (8, my eyes only). The rest = the
## MAIN camera's mask, re-read every render — so far_layer's zones hold through the scope too (on the street it was drawing the
## tunnels under the ground: its mask was the default 0xFFFFF)
const SCOPE_HIDE := 2 | 8
static func scope_cull(main_mask: int) -> int: return main_mask & ~SCOPE_HIDE

## [§4.2] trick 2: render on frame k only every (skip + 1) frames
static func scope_render_now(frame_k: int, skip: int) -> bool: return frame_k % maxi(skip + 1, 1) == 0

## [§4.2] trick 3: how far the scope has turned since its last render, in the SCOPE's frame — the lens shader turns the stale
## picture's view direction by this (inverse(old) × now). Identity right after a render.
static func scope_delta(basis_at_render: Basis, basis_now: Basis) -> Basis:
	return (basis_at_render.orthonormalized().inverse() * basis_now.orthonormalized()).orthonormalized()

## the scope camera's fov for a magnification `zoom` when its picture fills a lens that subtends `apparent_deg` at the eye
## (tan-correct). NOT the eye's whole fov: that made a "3.5×" scope show the world SMALLER than the naked eye (in-engine still)
static func scope_fov(eye_fov_deg: float, zoom: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(eye_fov_deg) * 0.5) / maxf(zoom, 1.0)))

## [§4 ours] eye relief: the scope's picture is clear only with the eye on the lens axis at ~relief_m behind it. → 0..1 how
## much of the picture is shadowed (0 = clear, 1 = black), from the eye's offset off the axis (box_m = the eye box radius)
static func eye_box_shadow(eye: Vector3, lens: Vector3, axis_back: Vector3, relief_m := 0.08, box_m := 0.02) -> float:
	var r := eye - lens
	var along := r.dot(axis_back.normalized())
	if along <= 0.0: return 1.0                                    # in front of the eyepiece: nothing
	var off := (r - axis_back.normalized() * along).length()
	var depth_err := absf(along - relief_m)
	return clampf((maxf(off / box_m, depth_err / (relief_m * 1.5)) - 0.25) / 0.75, 0.0, 1.0)   # ≤ a quarter of the box: clear

## ── 7A (h7a-hands-1115) THE EYE, NOT THE HEAD. Zeke 22:32: the scope only worked with his right eye shifted LEFT — every check took
## the XRCamera3D origin = the MIDPOINT between the eyes, ~3.2 cm (half an IPD, 63–64 mm adult mean) off the eye that's actually
## behind the eyepiece. Now: the DOMINANT eye (Settings ▸ Comfort ▸ Dominant eye, default right) for the CPU gate + the sight
## assist, and the lens shader computes the eye box PER EYE (scope_lens.gdshader).
const HALF_IPD := 0.032              ## m — the fallback eye offset when the XR runtime can't give the view transforms
const DOMINANT_DEFAULT := "right"
## the dominant eye's world position: XR view transforms when there are two views, else head ± HALF_IPD along the head's right.
## `views`: [left_eye_world, right_eye_world] or [] (the caller asks the XR interface). dominant: "left" | "right"
static func eye_pos(head: Transform3D, dominant: String, views := []) -> Vector3:
	var i := 0 if dominant == "left" else 1
	if views.size() == 2 and views[i] is Vector3: return views[i]
	return head * Vector3(-HALF_IPD if i == 0 else HALF_IPD, 0.0, 0.0)
## 7A eye box (the CPU twin of the shader's, for the render gate + tests + the bot's state): clear ≤ BOX_CLEAR off the axis, dark by
## BOX_BLACK; depth relief ± RELIEF_TOL then fading over RELIEF_TOL. A real 3.5× PU's exit pupil is ~8 mm (was a 5 mm clear zone,
## black at 2 cm, from the head centre).
const BOX_CLEAR := 0.008
const BOX_BLACK := 0.020
const RELIEF_TOL := 0.04
static func eye_box_shadow_7a(eye: Vector3, lens: Vector3, axis_back: Vector3, relief_m := 0.08) -> float:
	var ab := axis_back.normalized()
	var r := eye - lens
	var along := r.dot(ab)
	if along <= 0.0: return 1.0
	var off := (r - ab * along).length()
	var s_off := clampf((off - BOX_CLEAR) / (BOX_BLACK - BOX_CLEAR), 0.0, 1.0)
	var s_dep := clampf((absf(along - relief_m) - RELIEF_TOL) / RELIEF_TOL, 0.0, 1.0)
	return maxf(s_off, s_dep)
## the lens shader's image coordinate for an eye at `e` and a lens point `f` (both in the LENS frame, +z back toward the eye):
## −0.5..0.5 across the field. Pure twin of scope_lens.gdshader's infinite-parallax mapping (unit/scope7a_unit tests it).
static func lens_image_coord(e: Vector3, f: Vector3, app_tan: float) -> Vector2:
	var ray := f - e
	var rz := minf(ray.z, -1e-4)
	return Vector2(ray.x, ray.y) / -rz / (2.0 * app_tan)

## the red dot's place on the glass: the BORE direction (not the eye) projected through the glass plane — parallax-free.
## glass_pos/glass_normal (toward the eye) → the dot's point on the glass along the bore from the eye's side: it is the
## point where the line from the EYE parallel to the bore crosses the glass.
static func red_dot_point(eye: Vector3, bore: Vector3, glass_pos: Vector3, glass_normal: Vector3):
	var n := glass_normal.normalized(); var dirv := bore.normalized()
	var den := dirv.dot(n)
	if absf(den) < 1e-4: return null
	var t := (glass_pos - eye).dot(n) / den
	return eye + dirv * t if t > 0.0 else null
