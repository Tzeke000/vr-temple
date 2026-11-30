extends Node
class_name FingerBox
## THE FOLDING FINGER COLLIDER, the BONELAB way (6A item 7, DK-48; research bonelab_hands_blunt_2026-11-13 §B.5/§B.8.3 —
## learn + rewrite, our own code and numbers). BONELAB has NO per-finger colliders: each hand is a palm box plus ONE box for
## the four fingers that folds 0 → 90° about the knuckle line as the hand curls — open: a long finger slab out in front of
## the palm; fist: a short block in front of the knuckles. Ours rides XR Tools' collision hand (a CharacterBody3D on the
## palm pose) as a second CollisionShape3D, so it pushes/pokes props with the same mass-aware force the palm does
## (force_body: limited by MY arm strength) and stops at walls with the rest of the hand — it never fights it.
##
## Frame = the collision hand's = the OpenXR palm pose: origin ON the palm, fingers along −Z, +X out of the LEFT palm / into
## the RIGHT one (so the palm FACES +X on the left, −X on the right — the side the fingers fold toward).
## Inputs (finger_map.gd, already eased): index curl (trigger + resting 0.3) and the three grip fingers (1.3·grip − 0.1).
##   fold  = the INDEX curl (the front-most finger decides where the slab ends; a pointing finger keeps it out)
##   width = 4 fingers wide, narrowing to one pointing finger as the grip fingers close while the index stays out
##   length shortens as it folds (BONELAB: (1 + 0.3·(1 − c)²)·W) — a straight slab to the fingertip, a knuckle block in a fist
## The slab is eased (dt × 20, BONELAB) and only re-posed when it changes by > 0.01. OFF while the hand holds something; it
## comes back ONLY when the space it would fill is clear (BONELAB CheckBox), so fingers never pop out through a prop you
## just let go of (no launch on release / regrab). hand_presser.gd follows the slab's tip: a pointing finger presses the
## world's buttons where the old fixed capsule did; a fist's fingertip is folded away and doesn't.
## Unit: harness unit/finger_box_unit.gd. A/B: IRIS_FINGER_BOX=0 = no slab, the presser back on its fixed capsule.

## ---- the ONE config block (unscaled metres; × the hand scale) ----
const CFG := {
	"knuckle_z": -0.040,     ## the knuckle line, along the fingers from the palm centre (palm box front = −0.045)
	"knuckle_x": -0.011,     ## the finger plate's mid-plane, BEHIND the palm surface (× palm-facing sign; palm box spans 0..−0.03)
	"len_open": 0.055,       ## knuckle → fingertip straight: tip at 9.5 cm from the palm centre = hand_presser.FINGER_M (field-tuned 10-26)
	"len_fist": 0.030,       ## folded: the proximal phalanges' block in front of the palm
	"thick": 0.020,          ## a finger is ~2 cm thick (research §6: ≥ 2 cm for CCD at hand speeds)
	"width4": 0.080,         ## four fingers side by side (BONELAB 9 cm prefab; our palm is 8.5)
	"width1": 0.040,         ## one pointing finger, with room for the ±2 cm the index sits off the palm axis (avatars differ)
	"fold_deg": 90.0,        ## full curl folds the slab under the palm (BONELAB curl × 90°)
	"ease_rate": 20.0,       ## per-tick easing factor clamp01(dt × 20) ≈ 50 ms (BONELAB, = finger_map's avatar ease)
	"repose_eps": 0.01,      ## re-pose the shape only when fold/width change by more than this (BONELAB)
}
static var ENABLED := OS.get_environment("IRIS_FINGER_BOX") != "0"
## ── 7A (h7a-hands-1115, Zeke 22:42–22:44: "the finger sinks to the SECOND KNUCKLE before a button reacts", blocks too) ──
## THE TIP IS THE DRAWN TIP. len_open was a constant (9.5 cm from the palm × hand scale); the avatar's own index reaches ~11–12 cm
## (BONELAB's slab front face: 11.0 cm ahead of the palm-box centre, from its avatar's finger length — research
## 7a_hands_climb_scope_rea_2026-11-15.md §3.1/§3.3) ⇒ the visible finger was 1.5–2.5 cm inside a button / block before contact.
## Now rig_xr feeds observe_reach() the drawn open index tip (avatar_body.tip_rel: palm frame, lag-free) whenever the index is
## straight, and the slab's open length runs to it. No avatar drawn (hand boxes) ⇒ the old constant. A/B: IRIS_FINGER_REACH=0.
static var REACH_ON := OS.get_environment("IRIS_FINGER_REACH") != "0"
static var _REACH_TRACE := OS.get_environment("IRIS_SLAP_TRACE") != ""   ## (slap7a-1117, diagnostics only)
const REACH_MIN := 0.07              ## m — a drawn tip nearer than this to the palm centre is not an open finger (ignore)
const REACH_MAX := 0.26              ## m — nor further than this (a bad bone read). (rest7a-1117) was 0.16 — but the bundled
                                     ## big-handed avatars DRAW their open index 0.163 (kate) / 0.194 (oldmoustache) / 0.212 m (bruno)
                                     ## from the palm centre (wrist→tip 0.20–0.28 m, steady over frames and arm reach), so their slab
                                     ## stayed at 9.5 cm and the drawn finger sank 7–12 cm into a button (fingertip7a G1)
const REACH_EASE := 0.15             ## per observation: a new reading moves the reach this far (smooths bone jitter)
const REACH_CONE_DEG := 40.0         ## (slap7a-1117) a drawn-tip reading further than this off the fingers' axis (−Z) is not a finger
## (slap7a-1117, pure) is this palm-frame drawn tip ALONG the fingers (knuckle → tip within REACH_CONE_DEG of −Z)?
static func along_fingers(tip_palm: Vector3, s := 1.0) -> bool:
	var v := tip_palm - Vector3(0.0, 0.0, float(CFG.knuckle_z)) * s
	return v.length() > 1e-4 and v.normalized().dot(Vector3(0, 0, -1)) >= cos(deg_to_rad(REACH_CONE_DEG))
## the slab's open length (unscaled m) for a drawn reach (world m along the fingers from the palm centre) at hand scale `scale`;
## reach < 0 ⇒ CFG.len_open
static func open_len(reach: float, scale := 1.0) -> float:
	if reach <= 0.0 or not REACH_ON: return float(CFG.len_open)
	return clampf(reach / maxf(scale, 0.05) + float(CFG.knuckle_z), float(CFG.len_fist) + 0.01, REACH_MAX + float(CFG.knuckle_z))   # (rest7a) the cap = REACH_MAX's (was 0.12 ⇒ 16 cm)

## THE POSE, pure: the box for (index curl, grip-finger curl) on the left/right hand, in the palm frame, × scale.
## Returns {"xf": Transform3D (box centre + basis: local Z along the fingers' direction, local X the slab's thickness),
##          "size": Vector3, "tip": Vector3 (the centre of the slab's far face), "pivot": Vector3}
## (solid9-1123, Zeke 11-22 22:57: "the back of my hand stops ~4 cm off the SMG mag — hand collision must HUG the visible hand")
## THE DRAWN HAND IS TURNED PALM_TILT (24°) about the palm normal (avatar_body: a relaxed real wrist shows a relaxed avatar wrist)
## while the palm box + finger slab stayed square to the palm pose: the open fingers ran 24° toward the little finger, the
## colliders' index-side corner stood 2–10 cm proud of the skin (harness unit/hand_hug_unit HG1) and 50–80 % of the drawn
## hand had no collider under it (HG2). The colliders now turn WITH the drawn hand: tilt_deg × (1 − pointing) — a pointing
## index is drawn straight down −Z (avatar_body _point_index), so the narrow pointing slab stays square (presser + reach
## unchanged). tilt_deg = 0 ⇒ the old square shapes (no avatar drawn: the controller blocks are square). A/B: IRIS_HAND_TILT=0.
static var TILT_ON := OS.get_environment("IRIS_HAND_TILT") != "0"
static func tilt_basis(index_c: float, grip_c: float, tilt_deg: float) -> Basis:
	if not TILT_ON or tilt_deg == 0.0: return Basis()
	var pointing := clampf(clampf(grip_c, 0.0, 1.0) - clampf(index_c, 0.0, 1.0), 0.0, 1.0)
	return Basis(Vector3.RIGHT, -deg_to_rad(tilt_deg * (1.0 - pointing)))
## the PALM box's transform in the collision hand's frame (rig_xr: built + rescaled through this ONE function)
static func palm_xf(left: bool, scale := 1.0, tilt_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(tilt_deg)) if TILT_ON else Basis(), Vector3(-0.015 if left else 0.015, 0, 0) * scale)
## (solid9-1123) THE PALM BOX FITTED TO THE DRAWN PALM: points = the avatar's palm vertices in the palm frame
## (avatar_body.palm_points × wrist_rel). In the drawn hand's (tilted) frame: the 3rd..97th percentile per axis = the box; never
## thinner than MIN_PALM (CCD at hand speeds, research §6) nor bigger than MAX_PALM (a bad read). Returns {} when there's
## nothing to fit (no avatar / too few points) ⇒ the caller keeps PALM_BOX. "kn" = the finger slab's knuckle line for this
## palm: (mid-plane depth behind the palm surface, unsigned like CFG.knuckle_x; the palm's front face z).
const MIN_PALM := Vector3(0.025, 0.05, 0.05)
const MAX_PALM := Vector3(0.14, 0.16, 0.16)   ## (kyle draws a 13 cm-thick gloved hand)
static var FIT_ON := OS.get_environment("IRIS_HAND_FIT") != "0"
static func fit_palm(pts: PackedVector3Array, left: bool, tilt_deg := 0.0) -> Dictionary:
	if not FIT_ON or pts.size() < 24: return {}
	var tb := Basis(Vector3.RIGHT, -deg_to_rad(tilt_deg)) if TILT_ON else Basis()
	var inv := tb.inverse()
	var lo := Vector3.ZERO; var hi := Vector3.ZERO
	for a in 3:
		var xs := []
		for p in pts: xs.append((inv * p)[a])
		xs.sort()
		lo[a] = xs[int(xs.size() * 0.03)]; hi[a] = xs[mini(int(xs.size() * 0.97), xs.size() - 1)]
	var pd := 1.0 if left else -1.0
	var c_fit := (lo + hi) * 0.5; var sz_fit := (hi - lo).clamp(MIN_PALM, MAX_PALM)   # the drawn palm's own box: the finger slab's knuckle line stays on IT
	# (solid9b-1123) THE PALM-SIDE FACE IS THE GRIP PLANE (x = 0: the palm pose's surface, where a held thing rests). The drawn
	# palm bulges 6 mm (anna) … 73 mm (kyle's glove) in front of it; a box fitted to the bulge stood proud of the plane on BOTH
	# hands, squeezed every held thing between the palms and friction lifted what the arms can't (xr/carry X2 85 kg rose 6.3 cm,
	# xr/strength one-hand ×1.15 rose 8 cm). The face is pinned to the plane; the box grows BACKWARD (into the back of the hand)
	# to MIN/MAX_PALM, never forward. Guard: harness unit/hand_hug_unit HG5.
	# u = pd · x = "out of the palm" (u > 0: in front of the palm, where held things are)
	var u_hi: float = hi.x if left else -lo.x
	var u_lo: float = lo.x if left else -hi.x
	var front := minf(u_hi, 0.0)                                  # the palm-side face: the drawn palm's, never past the plane
	var back := clampf(minf(u_lo, front - MIN_PALM.x), front - MAX_PALM.x, front - MIN_PALM.x)
	if left: lo.x = back; hi.x = front
	else: lo.x = -front; hi.x = -back
	var size := (hi - lo).clamp(MIN_PALM, MAX_PALM)
	size.x = hi.x - lo.x
	var c := (lo + hi) * 0.5
	return {"xf": Transform3D(tb, tb * c), "size": size, "kn": Vector2(pd * c_fit.x, c_fit.z - sz_fit.z * 0.5 + 0.005)}
## (solid9-1123) THE FINGERS' BOX FITTED TO THE DRAWN FINGERS (avatar_body.finger_rel: last frame's drawn fingers in the palm
## frame): the 3rd..97th percentile box in the drawn hand's (tilted) frame — a fist is a block in front of the palm, open fingers a
## thin plate, so it covers the backs of the fingers + the knuckles wherever the avatar draws them (the analytic slab folds at a
## fixed knuckle line and missed 60–80 % of a drawn fist). The pointing index is left to the analytic slab (presser / pokes).
## Returns {} with too few points. Never thinner than MIN_FINGERS on any axis (CCD).
const MIN_FINGERS := Vector3(0.02, 0.02, 0.02)
## ONE BOX PER DRAWN PHALANX (group = finger × 3 + phalanx; finger 0 = index … 3 = little; phalanx 0 = proximal … 2 = distal):
## a box per phalanx row filled a curl's hollow / the staggered fingertips' corners and stood 2.5–5 cm proud; a box along each
## phalanx's own axis (its points' principal direction), its thickness across the palm normal, hugs the finger within ~1 cm.
## In the drawn hand's (tilted) frame. Returns {} with < 8 points.
const FIT_GROUPS := 12
static func fit_fingers(pts: PackedVector3Array, flags: PackedByteArray, with_index: bool, tilt_deg := 0.0, group := 0) -> Dictionary:
	return fit_all(pts, flags, with_index, tilt_deg)[clampi(group, 0, FIT_GROUPS - 1)]
## every phalanx' box in ONE pass over the points (bucketed by flag) — rig_xr calls this when the curls change
static func fit_all(pts: PackedVector3Array, flags: PackedByteArray, with_index: bool, tilt_deg := 0.0) -> Array:
	var out := []
	out.resize(FIT_GROUPS); out.fill({})
	if not FIT_ON or pts.size() < 24: return out
	var tb := Basis(Vector3.RIGHT, -deg_to_rad(tilt_deg)) if TILT_ON else Basis()
	var inv := tb.inverse()
	var buckets := []
	for g in FIT_GROUPS: buckets.append([])               # (plain Arrays: a Packed array read out of an Array is a COPY)
	for k in mini(pts.size(), flags.size()):
		var fl: int = flags[k] & 15
		var fid := fl & 3; var ph := fl >> 2
		if ph > 2 or (fid == 0 and not with_index): continue
		(buckets[fid * 3 + ph] as Array).append(inv * pts[k])
	for g in FIT_GROUPS:
		var f := _fit_box(PackedVector3Array(buckets[g]))
		if not f.is_empty(): f = {"xf": Transform3D(tb, Vector3.ZERO) * (f.xf as Transform3D), "size": f.size}
		out[g] = f
	return out
static func _fit_box(qs: PackedVector3Array) -> Dictionary:
	if qs.size() < 8: return {}
	var m := Vector3.ZERO
	for q in qs: m += q
	m /= qs.size()
	# the phalanx' axis: the covariance's major eigenvector (power iteration from the fingers' rest direction −Z)
	var cxx := 0.0; var cyy := 0.0; var czz := 0.0; var cxy := 0.0; var cxz := 0.0; var cyz := 0.0
	for q in qs:
		var d := q - m
		cxx += d.x * d.x; cyy += d.y * d.y; czz += d.z * d.z; cxy += d.x * d.y; cxz += d.x * d.z; cyz += d.y * d.z
	var u := Vector3(0, 0, -1)
	for it in 12:
		u = Vector3(cxx * u.x + cxy * u.y + cxz * u.z, cxy * u.x + cyy * u.y + cyz * u.z, cxz * u.x + cyz * u.y + czz * u.z)
		if u.length() < 1e-12: u = Vector3(0, 0, -1); break
		u = u.normalized()
	var t := Vector3.RIGHT - u * u.dot(Vector3.RIGHT)        # thickness: the palm normal, square to the axis
	if t.length() < 1e-3: t = Vector3.UP - u * u.dot(Vector3.UP)
	t = t.normalized()
	var w := u.cross(t).normalized()                          # across the finger
	var bl := Basis(t, w, u)
	if bl.determinant() < 0.0: bl = Basis(t, -w, u)
	var lo := Vector3(INF, INF, INF); var hi := -lo
	var c0 := PackedFloat32Array(); var c1 := PackedFloat32Array(); var c2 := PackedFloat32Array()
	for q in qs:
		var d := q - m
		c0.append(d.dot(bl.x)); c1.append(d.dot(bl.y)); c2.append(d.dot(bl.z))
	c0.sort(); c1.sort(); c2.sort()
	var cols := [c0, c1, c2]
	for a in 3:
		var arr: PackedFloat32Array = cols[a]
		lo[a] = arr[int(arr.size() * 0.03)]; hi[a] = arr[mini(int(arr.size() * 0.97), arr.size() - 1)]
	var size := (hi - lo).max(MIN_FINGERS)
	var cl := (lo + hi) * 0.5
	return {"xf": Transform3D(bl, m + bl * cl), "size": size}
static func pose(index_c: float, grip_c: float, left: bool, scale := 1.0, reach := -1.0, tilt_deg := 0.0, kn := Vector2.INF, palm_w := 0.0, three := false) -> Dictionary:
	var ci := clampf(index_c, 0.0, 1.0); var cg := clampf(grip_c, 0.0, 1.0)
	var pointing := clampf(cg - ci, 0.0, 1.0)
	var fc := cg if three else ci                                         # (solid9) the 3-finger slab folds with the GRIP fingers
	var pd := 1.0 if left else -1.0                                      # the palm faces +X on the left, −X on the right
	var th := deg_to_rad(float(CFG.fold_deg)) * fc
	var d := Vector3(pd * sin(th), 0.0, -cos(th))                        # the fingers' direction: −Z (open) → into the palm (fist)
	var k := 1.0 - fc
	var lo := open_len(reach, scale)
	if kn.is_finite() and reach > 0.0 and REACH_ON: lo = clampf((reach + kn.y) / maxf(scale, 0.05), float(CFG.len_fist) + 0.01, REACH_MAX + float(CFG.knuckle_z))   # (solid9) from the FITTED knuckle line to the drawn tip
	var ln := float(CFG.len_fist) + (lo - float(CFG.len_fist)) * k * k   # (7A) open = the drawn tip
	var w := lerpf(float(CFG.width4), float(CFG.width1), pointing)       # grip closed + index out = pointing
	var yoff := 0.0
	var split := palm_w > 0.0 and kn.is_finite()
	if split:
		# (solid9) TWO slabs on a fitted drawn palm: the INDEX (a quarter of the palm's width, on its +Y edge — straight down the
		# middle while pointing, as avatar_body draws a pointing index) and the three GRIP fingers (fold with the grip curl)
		if three: w = palm_w * 0.75 / maxf(scale, 0.05); yoff = -palm_w * 0.125
		else: w = lerpf(palm_w * 0.25 / maxf(scale, 0.05) + 0.004, 0.024 / maxf(scale, 0.05), pointing)   # a drawn index ≈ 2 cm wide; yoff = lerpf(palm_w * 0.375, 0.0, pointing)
	var piv := Vector3(pd * float(CFG.knuckle_x), 0.0, float(CFG.knuckle_z)) * scale
	if kn.is_finite(): piv = Vector3(pd * kn.x, yoff, kn.y)             # (solid9) the knuckle line of the FITTED drawn palm (world m)
	var z := d                                                            # box local Z = along the fingers
	var y := Vector3.UP                                                   # across the knuckles (palm frame Y)
	var x := y.cross(z).normalized()                                      # the slab's thickness
	var c := piv + d * (ln * scale * 0.5)
	var tb := tilt_basis(fc if three else ci, 0.0 if three else cg, tilt_deg)   # (solid9) turned with the drawn hand (3 fingers: never "pointing")
	return {"xf": Transform3D(tb * Basis(x, y, z), tb * c), "size": Vector3(float(CFG.thick), w, ln) * scale,
		"tip": tb * (piv + d * (ln * scale)), "pivot": tb * piv, "fold": fc, "width": w * scale}

## ---- the node: lives on the CollisionHand, owns its "Fingers" CollisionShape3D ----
var hand: CollisionObject3D          ## XR Tools' CollisionHand (CharacterBody3D) — the shape's parent
var left := true
var scale := 1.0
var shape_node: CollisionShape3D
var box := BoxShape3D.new()
var fold := 0.0                      ## eased curls the slab is posed with
var grip := 0.0
var _posed := Vector2(-1, -1)        ## the (fold, grip) the shape was last posed with
var _held := false
var blocked := false                 ## off, waiting for its space to clear (after a release)
var cur := {}                        ## the current pose() — hand_presser reads its tip
var reach := -1.0                    ## (7A) the drawn open index tip's distance along the fingers from the palm centre (world m); −1 = none
var reach_obs := 0                   ## (tests) readings accepted
var _posed_reach := -1.0
var knuckle := Vector2.INF           ## (solid9) the fitted palm's knuckle line (fit_palm "kn"); INF = CFG's
var palm_w := 0.0                    ## (solid9) the fitted palm's width (m); > 0 with a knuckle line ⇒ the index + 3-finger split
var fit_shapes: Array = []           ## (solid9) one fitted box per drawn phalanx (FIT_GROUPS) — CollisionShape3D each
var fit_cur: Array = []              ## their current fit_fingers() ({} = off: no avatar drawn)
func set_knuckle(k: Vector2, w := 0.0) -> void:
	if k == knuckle and w == palm_w: return
	knuckle = k; palm_w = w if k.is_finite() else 0.0; _apply(true)
	_sync3()
func split_on() -> bool:
	return palm_w > 0.0 and knuckle.is_finite()
var _off := false                    ## (solid9) the hand's finger colliders are off (holding / waiting for space / disabled)
func fit_active() -> bool:
	for f in fit_cur: if not (f as Dictionary).is_empty(): return true
	return false
## (solid9) with the drawn fingers fitted, the analytic slab stays on only while POINTING (the fitted boxes ARE the index otherwise);
## pointing = the index out while the grip fingers close (same 0.7 rule rig_xr uses to leave the index out of the fit)
func _sync3() -> void:
	if shape_node:
		var d0 := _off or (fit_active() and clampf(grip - fold, 0.0, 1.0) <= 0.7)
		if shape_node.disabled != d0: shape_node.disabled = d0
	for g in fit_shapes.size():
		var dg := _off or (fit_cur[g] as Dictionary).is_empty()
		if (fit_shapes[g] as CollisionShape3D).disabled != dg: (fit_shapes[g] as CollisionShape3D).disabled = dg
## (solid9) the fitted phalanx-row boxes (fit_fingers per group) — {} = none (no avatar drawn). Re-posed only on a > 3 mm change
## (Jolt rebuilds the hand's compound on every shape change).
## (solid9b-1123) ARE THIS HAND'S FINGERS SOLID? — the ONE reader for "finger collider on" (probes, tests, game code). Since S2 the
## fingers are the analytic slab OR up to 12 fitted phalanx boxes (the slab is off on an open hand with the fit active), so
## `shape_node.disabled` alone read "off" on a released open hand (xr/hold H3f [[False..], [False..]] on solid9-1123).
## Guard: harness hand_hug_unit HG3b/HG6 (nothing outside finger_box.gd reads shape_node.disabled).
func fingers_on() -> bool:
	if _off: return false
	if shape_node and not shape_node.disabled: return true
	return fit_on_count() > 0
func fit_on_count() -> int:
	var n := 0
	for fs in fit_shapes: if not (fs as CollisionShape3D).disabled: n += 1
	return n
var _pending_fit: Array = []         ## (solid9b) a refit that arrived while the fingers were OFF (holding / blocked): applied on the way back
var refits_while_off := 0            ## (tests) shape changes made while off — must stay 0 (HG3c)
func set_fingers_fit(fits: Array) -> void:
	# (solid9b-1123) NEVER re-pose the hand's shapes while it holds: every CollisionShape3D change rebuilds the collision hand's
	# whole Jolt compound (godot-engine-pitfalls §15), under a held crate, up to every 3rd tick (rig_xr refits as the drawn curls
	# move). The disabled boxes have nothing to do until the hand lets go — keep the newest fit and apply it then, BEFORE the
	# CheckBox (space_clear) judges the space. Guard: hand_hug_unit HG3c.
	if _off:
		_pending_fit = fits
		return
	_apply_fit(fits)
func _apply_fit(fits: Array, count := true) -> void:
	var any := false
	for g in mini(fits.size(), fit_shapes.size()):
		var f: Dictionary = fits[g]
		if not _fit_changed(fit_cur[g], f): continue
		any = true; fit_cur[g] = f
		if not f.is_empty():
			((fit_shapes[g] as CollisionShape3D).shape as BoxShape3D).size = f.size
			(fit_shapes[g] as CollisionShape3D).transform = f.xf
			if _off and count: refits_while_off += 1
	if any: _sync3()
static func _fit_changed(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() != b.is_empty(): return true
	if a.is_empty(): return false
	var ds: Vector3 = ((a.size as Vector3) - (b.size as Vector3)).abs()
	return (a.xf as Transform3D).origin.distance_to((b.xf as Transform3D).origin) >= 0.003 or maxf(ds.x, maxf(ds.y, ds.z)) >= 0.003 \
		or not (a.xf as Transform3D).basis.is_equal_approx((b.xf as Transform3D).basis)
var tilt_deg := 0.0                  ## (solid9) the drawn hand's turn about the palm normal (rig_xr: avatar_body.PALM_TILT while drawn)
func set_tilt(d: float) -> void:
	if d == tilt_deg: return
	tilt_deg = d; _apply(true)

## (7A) a reading of the drawn index tip in the palm frame, taken while the index is near-straight (rig_xr: curl < 0.35 — the
## resting index sits at 0.3): the knuckle → drawn-tip CHORD (fold-independent to a few %) + the knuckle's own distance = the
## open reach along the fingers. Eased in; re-poses the slab.
func observe_reach(tip_palm: Vector3) -> void:
	var s := maxf(scale, 0.05)
	var piv := Vector3(0.0, 0.0, float(CFG.knuckle_z)) * s
	# the chord in the x–z plane (x = the fold direction; y = the index's sideways offset, not length) + the knuckle's distance
	var r := Vector3(tip_palm.x, 0.0, tip_palm.z).distance_to(piv) - float(CFG.knuckle_z) * s
	if _REACH_TRACE: print("[reachtr] f=%d %s tip=%s r=%.4f s=%.3f fold=%.2f reach_before=%.4f %s" % [Engine.get_physics_frames(), "L" if left else "R", tip_palm, r, s, fold, reach, "REJECT" if (r < REACH_MIN * s or r > REACH_MAX * s) else "ok"])
	if r < REACH_MIN * s or r > REACH_MAX * s: return
	# (slap7a-1117) the reading must point ALONG the fingers: a drawn hand that isn't on the tracked palm (the avatar's arm can't
	# reach the controller, a lagging/teleported body) gives a "tip" 16–18 cm SIDEWAYS of the palm (measured xr/slap: (0.14, −0.18,
	# −0.04), r 0.177 — inside REACH_MAX since d73d019 widened it for big-handed avatars) and grew anna's 11.6 cm slab to 18 cm,
	# which then hooked the 25 kg bag (xr/slap P2 2.4–2.8 m/s). A real open index sits ≤ ~15° off the fingers' axis (anna at
	# rest: 14°); the knuckle → tip direction must be within REACH_CONE_DEG of −Z or the reading is not a finger length.
	if not along_fingers(tip_palm, s): return
	reach = r if reach < 0.0 else lerpf(reach, r, REACH_EASE)
	reach_obs += 1
	if absf(reach - _posed_reach) > 0.002: _apply(true)

func setup(ch: CollisionObject3D, is_left: bool) -> void:
	hand = ch; left = is_left
	shape_node = CollisionShape3D.new(); shape_node.name = "Fingers"; shape_node.shape = box
	ch.add_child(shape_node)
	for g in FIT_GROUPS:
		var fs := CollisionShape3D.new(); fs.name = "FingersFit%d" % g; fs.shape = BoxShape3D.new(); fs.disabled = true
		ch.add_child(fs); fit_shapes.append(fs); fit_cur.append({})
	_apply(true)
	_off = not ENABLED
	shape_node.disabled = _off
	_sync3()

func set_scale(s: float) -> void:
	scale = s; _apply(true)

## once per physics tick (rig_xr): the hand's live curls + whether it holds anything
func step(dt: float, index_c: float, grip_c: float, holding: bool) -> void:
	var a := clampf(dt * float(CFG.ease_rate), 0.0, 1.0)
	fold = lerpf(fold, clampf(index_c, 0.0, 1.0), a); grip = lerpf(grip, clampf(grip_c, 0.0, 1.0), a)
	_apply(false)
	if not ENABLED or shape_node == null: return
	if fit_active(): _sync3()                                             # (solid9) pointing ⇄ not flips the analytic slab
	if holding:
		_held = true; blocked = false
		_off = true
		_sync3()
		return
	if _held or blocked:                                                  # coming back: only into empty space
		_held = false
		if not _pending_fit.is_empty():                                   # (solid9b) the newest fit, still disabled, so the CheckBox judges IT
			var pf := _pending_fit; _pending_fit = []
			var keep_off := _off; _off = true; _apply_fit(pf, false); _off = keep_off
		blocked = not space_clear()
		_off = blocked
		_sync3()

func _apply(force: bool) -> void:
	if not force and absf(fold - _posed.x) <= float(CFG.repose_eps) and absf(grip - _posed.y) <= float(CFG.repose_eps): return
	_posed = Vector2(fold, grip); _posed_reach = reach
	cur = pose(fold, grip, left, scale, reach, tilt_deg, knuckle, palm_w)
	box.size = cur.size
	if shape_node: shape_node.transform = cur.xf

## BONELAB's CheckBox before re-enabling: would the slab overlap anything the hand collides with?
func space_clear() -> bool:
	if hand == null or not hand.is_inside_tree(): return true
	var ex: Array[RID] = [hand.get_rid()]
	if hand is PhysicsBody3D:
		for e in (hand as PhysicsBody3D).get_collision_exceptions(): if is_instance_valid(e): ex.append(e.get_rid())   # (dh-hold-1117) a freed exception reads null
	for pz in [cur] + fit_cur:
		if (pz as Dictionary).is_empty(): continue                   # (solid9) both slabs must come back into empty space
		var q := PhysicsShapeQueryParameters3D.new()
		var b := BoxShape3D.new(); b.size = (pz.size as Vector3) * 0.96   # a hair smaller: resting flush on a table is not "inside"
		q.shape = b; q.transform = hand.global_transform * (pz.xf as Transform3D)
		q.collision_mask = hand.collision_mask
		q.exclude = ex
		if not hand.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty(): return false
	return true

## the fingertip in WORLD space (the far face's centre) — hand_presser's segment end
func tip_global() -> Vector3:
	return hand.global_transform * (cur.tip as Vector3)
