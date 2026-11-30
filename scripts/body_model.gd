class_name BodyModel
extends RefCounted
## (d7a-body-1115, DEPLOY 7A part 3) THE PLAYER'S BODY MODEL + BONELAB-STYLE AVATAR MAPPING (research deploy7 plan §4 + §9.3,
## bonelab_ammo_bodyvitals §2). Pure + static: no nodes, unit-testable (unit/body_model_unit).
##
## PLAYER BODY (§9.3): height H (STAND TALL) + weight W (Settings ▸ You) + an optional shirt size (AUTO default, BONELAB-style
## override) ⇒ chest / underbust / waist / hip circumferences (ANSUR II pooled least squares on q = √(W/H)), each turned into an
## ELLIPSE whose size comes from the circumference (closed-form Ramanujan-II inversion) and whose SHAPE (depth/breadth) is the
## real body's median aspect. Heights are ANSUR median fractions of stature. Learned from BONELAB's BodyVitals +
## SetTorsoFromCircumferences (which uses the shirt size only) — rewritten, no decompiled code.
##
## MAPPING (§4): BONELAB's RemapRig extracts the player's pose RELATIVE TO THE PLAYER'S body (direction + arm-extension fraction;
## torso coordinates near the trunk; hand-to-hand separation) and rebuilds it on the AVATAR's body. A hand on your real sternum
## lands on the avatar's sternum however deep its chest; a straight real arm is a straight avatar arm; a clap stays closed on a
## giant. The head is NEVER remapped (comfort: the camera stays the real head × tracking scale).

const SIZES := ["AUTO", "XS", "S", "M", "L", "XL", "XXL"]
## ANSUR II pooled fits (m) on q = √(kg / m): [intercept, slope]  (research/d7study_1114/fit2.py)
const FIT_CHEST := [-0.1037, 0.1660]
const FIT_WAIST := [-0.3453, 0.1858]
const FIT_HIPS := [0.2535, 0.1130]
const Q_MEDIAN := 6.76                  ## the pooled median √(W/H): no weight given
const CLAMP_CHEST := [0.70, 1.45]
const CLAMP_WAIST := [0.60, 1.40]
const CLAMP_HIPS := [0.80, 1.45]
## the picked size alone sets the torso (BONELAB: torso = medium × the shirt modifier). Index = SIZES index − 1.
const SIZE_CHEST := [0.861, 0.933, 1.000, 1.068, 1.137, 1.206]
const SIZE_WAIST_R := [0.892, 0.881, 0.882, 0.898, 0.908, 0.915]
const SIZE_HIPS_R := [1.109, 1.045, 0.995, 0.970, 0.946, 0.930]
const SIZE_BANDS := [0.89, 0.96, 1.03, 1.11, 1.17]   ## chest band upper edges XS|S|M|L|XL (XXL above)
## ellipse shape: depth / breadth (ANSUR medians; BONELAB's chest constant is 0.885) and the front share of the depth
const ASPECT := {"chest": 0.89, "underbust": 0.80, "waist": 0.72, "hips": 0.69}
const FRONT := {"chest": 0.51, "underbust": 0.555, "waist": 0.60, "hips": 0.50}
## heights as a fraction of stature (ANSUR medians)
const F_EYE := 0.935                    ## (= AvatarBody.EYE_OF_HEIGHT)
const F_STERNUM := 0.818
const F_WAIST := 0.602
const F_HIP := 0.514
const F_CROTCH := 0.481
const F_SHOULDER_W := 0.233
const F_UPPER_ARM := 0.206
const F_FOREARM := 0.197
const SPAN_DEFAULT := 1.028
## TORSO STATIONS along the spine, t = 0 at the sternum notch … 1 at the hip joints (BONELAB underbust station 0.35; the chest
## tape sits a little under the notch — our choice 0.15; the waist at ANSUR's (0.818−0.602)/(0.818−0.514)).
const STATIONS := [["chest", 0.15], ["underbust", 0.35], ["waist", 0.7105], ["hips", 1.0]]
## proximity bands (m, in the PLAYER's real size — × the tracking scale in the world)
const TORSO_FAR := 0.15
const TORSO_NEAR := 0.03
const HAND_FAR := 0.20
const HAND_NEAR := 0.08
const WARP_MAX := 0.12                  ## comfort: the remapped hand stays ≤ 12 cm (× scale) from the plain-scaled one CARRIED by the
                                        ## shoulder-to-shoulder offset (the cap is on the RESIDUAL — see remap())

## (d7a-mapfix-1115) the shoulder carry's sanity bound (m × scale): big-headed rigs (jennifer, oldmoustache) measure 30–39 cm;
## past this the shoulders are not believed (a broken skeleton / a bad calibration) and the carry is clamped
const CARRY_MAX := 0.50
## the player's head ellipsoid (m at H = 1.75, scaled by H/1.75) + its centre from the eyes (x right, y up, z back)
const HEAD_R := Vector3(0.077, 0.115, 0.098)
const HEAD_C := Vector3(0.0, 0.02, 0.075)
## the neck pivot from the eyes (head frame) + the spine line's top (sternum-notch height) from the pivot (trunk frame) — at 1.75 m
const NECK_PIVOT := Vector3(0.0, -0.04, 0.08)

## ---------- ellipse (Ramanujan II, closed-form inversion for a fixed aspect k = b/a) ----------
static func ellipse_perimeter(a: float, b: float) -> float:
	var h := pow((a - b) / (a + b), 2.0) if a + b > 0.0 else 0.0
	return PI * (a + b) * (1.0 + 3.0 * h / (10.0 + sqrt(4.0 - 3.0 * h)))

## semi-axes [a (half-breadth), b (half-depth)] of the ellipse of perimeter C and aspect k
static func ellipse_axes(C: float, k: float) -> Vector2:
	var h := pow((1.0 - k) / (1.0 + k), 2.0)
	var a := C / (PI * (1.0 + k) * (1.0 + 3.0 * h / (10.0 + sqrt(4.0 - 3.0 * h))))
	return Vector2(a, k * a)

## ---------- the fit ----------
static func size_index(size: String) -> int:
	var i := SIZES.find(size.to_upper())
	return maxi(i, 0)

## the shirt size a chest circumference falls in ("XS" … "XXL")
static func size_for_chest(chest: float) -> String:
	for i in SIZE_BANDS.size():
		if chest < float(SIZE_BANDS[i]): return SIZES[i + 1]
	return "XXL"

## circumferences (m) {chest, underbust, waist, hips, size (the effective one), auto (bool)} for height H (m), weight W (kg, ≤ 0 =
## unknown), size ("AUTO" | "XS" … "XXL")
static func circumferences(H: float, W: float, size := "AUTO") -> Dictionary:
	H = clampf(H if is_finite(H) else 1.75, 1.0, 2.3)
	var si := size_index(size)
	var c := {}
	if si > 0:
		var ch: float = SIZE_CHEST[si - 1]
		c = {"chest": ch, "waist": ch * float(SIZE_WAIST_R[si - 1]), "hips": ch * float(SIZE_HIPS_R[si - 1]), "size": SIZES[si], "auto": false}
	else:
		var q: float = sqrt(W / H) if is_finite(W) and W > 0.0 else Q_MEDIAN
		var ch: float = clampf(FIT_CHEST[0] + FIT_CHEST[1] * q, CLAMP_CHEST[0], CLAMP_CHEST[1])
		c = {"chest": ch, "waist": clampf(FIT_WAIST[0] + FIT_WAIST[1] * q, CLAMP_WAIST[0], CLAMP_WAIST[1]),
			"hips": clampf(FIT_HIPS[0] + FIT_HIPS[1] * q, CLAMP_HIPS[0], CLAMP_HIPS[1]), "size": size_for_chest(ch), "auto": true}
	c["underbust"] = (float(c["chest"]) + float(c["waist"])) * 0.5       # (no ANSUR measure: the mean — our choice)
	return c

## what a size setting makes, for Settings ▸ You and the wrist's Calib ▸ Size (units "lb" | "kg")
static func size_text(h: float, kg: float, size: String, units: String) -> String:
	var c := circumferences(h, kg, size)
	var wt := "not set (an average build)" if kg <= 0.0 else ("%.0f lb (%.1f kg)" % [kg * 2.20462, kg] if units == "lb" else "%.1f kg (%.0f lb)" % [kg, kg * 2.20462])
	return "weight %s · torso %s: chest %.0f · waist %.0f · hips %.0f cm%s" % [wt, c["size"], float(c["chest"]) * 100.0, float(c["waist"]) * 100.0,
		float(c["hips"]) * 100.0, " (from your height + weight)" if c["auto"] else " (picked size)"]

## THE PLAYER BODY (real metres, floor-up, x right / y up / z back): {H, eye, sternum_h, hip_h, crotch_h, stations: [{name, t, a, bf,
## bb}], shoulder_w, shoulder_drop, shoulder_fwd, arm_len, span, circ, head_r, head_c, neck}. cal = the calibration profile keys
## (stand_eye_m, shoulder_w_m, shoulder_drop_m, shoulder_fwd_m, arm_len_m, wingspan_m; 0/missing = estimated from H).
static func player(H: float, W: float, size := "AUTO", cal := {}) -> Dictionary:
	H = clampf(H if is_finite(H) else 1.75, 1.0, 2.3)
	var c := circumferences(H, W, size)
	var st := []
	for s in STATIONS:
		var ab := ellipse_axes(float(c[s[0]]), float(ASPECT[s[0]]))
		st.append({"name": s[0], "t": float(s[1]), "a": ab.x, "bf": 2.0 * ab.y * float(FRONT[s[0]]), "bb": 2.0 * ab.y * (1.0 - float(FRONT[s[0]]))})
	var k := H / 1.75
	var eye := float(cal.get("stand_eye_m", 0.0)); if eye < 0.8: eye = F_EYE * H
	var span := float(cal.get("wingspan_m", 0.0)); if span < 1.0: span = SPAN_DEFAULT * H
	var sw := float(cal.get("shoulder_w_m", 0.0)); if sw < 0.2: sw = F_SHOULDER_W * H
	var arm := float(cal.get("arm_len_m", 0.0)); if arm < 0.3: arm = (F_UPPER_ARM + F_FOREARM) * H
	var drop := float(cal.get("shoulder_drop_m", 0.0)); if drop < 0.05: drop = eye - 0.820 * H   # (acromion 0.820 H)
	var fwd := float(cal.get("shoulder_fwd_m", 0.0)); if fwd <= 0.0: fwd = 0.07 * k
	# the arm EXTENSION mapping needs the player's real shoulders + arm (calibration v2, ARMS FORWARD): from population averages it
	# adds as much error as it removes (kyle on a 1.74 m player: a 17 cm warp on a straight arm) ⇒ uncalibrated = identity there
	var arm_cal: bool = float(cal.get("arm_len_m", 0.0)) >= 0.3 and float(cal.get("shoulder_w_m", 0.0)) >= 0.2
	return {"arm_cal": arm_cal, "H": H, "eye": eye, "sternum_h": F_STERNUM * H, "hip_h": F_HIP * H, "crotch_h": F_CROTCH * H, "stations": st,
		"shoulder_w": sw, "shoulder_drop": drop, "shoulder_fwd": fwd, "arm_len": arm, "span": span, "circ": c,
		"head_r": HEAD_R * k, "head_c": HEAD_C * k, "neck": NECK_PIVOT * k}

## the ellipse {a, bf, bb} at spine fraction t (linear between stations, constant past the ends)
static func ellipse_at(stations: Array, t: float) -> Dictionary:
	if stations.is_empty(): return {"a": 0.15, "bf": 0.1, "bb": 0.1}
	if t <= float(stations[0]["t"]): return stations[0]
	for i in range(1, stations.size()):
		var s0: Dictionary = stations[i - 1]; var s1: Dictionary = stations[i]
		if t <= float(s1["t"]):
			var u := (t - float(s0["t"])) / maxf(float(s1["t"]) - float(s0["t"]), 1e-6)
			return {"a": lerpf(s0["a"], s1["a"], u), "bf": lerpf(s0["bf"], s1["bf"], u), "bb": lerpf(s0["bb"], s1["bb"], u)}
	return stations[stations.size() - 1]

## the surface point (lateral x, z — z BACK) of ellipse e at angle θ (θ = 0 right, +π/2 BACK, −π/2 front)
static func surface(e: Dictionary, th: float) -> Vector2:
	var b: float = float(e["bb"]) if sin(th) > 0.0 else float(e["bf"])
	return Vector2(float(e["a"]) * cos(th), b * sin(th))

## ---------- the torso frame: a body in the WORLD ----------
## A TORSO = {top: Vector3 (the spine line at sternum-notch height), down: Vector3 (unit, top → hips), right: Vector3 (unit),
## len: float (sternum → hip joints, world m), stations: [...] (world m), scale}. Both bodies share the axes (the avatar's posed
## trunk); only where each spine sits, its length and its cross-sections differ.

## torso coordinates of world point p: {t (spine fraction), th (angle round the ellipse), d (signed distance outside the surface,
## m), r (radial distance from the spine line)}
static func torso_coords(T: Dictionary, p: Vector3) -> Dictionary:
	var down: Vector3 = T["down"]; var right: Vector3 = T["right"]
	var back := right.cross(down).normalized() * -1.0          # x right, y up (−down), z back ⇒ back = right × up = −(right × down)
	var v: Vector3 = p - (T["top"] as Vector3)
	var L: float = maxf(float(T["len"]), 1e-4)
	var t := v.dot(down) / L
	var x := v.dot(right); var z := v.dot(back)
	var th := atan2(z, x)
	var e := ellipse_at(T["stations"], clampf(t, -0.2, 1.2))
	var sp := surface(e, th)
	var r := Vector2(x, z).length()
	return {"t": t, "th": th, "d": r - sp.length(), "r": r}

## the world point at torso coordinates (t, th, d) on torso T
static func torso_point(T: Dictionary, t: float, th: float, d: float) -> Vector3:
	var down: Vector3 = T["down"]; var right: Vector3 = T["right"]
	var back := -(right.cross(down).normalized())
	var e := ellipse_at(T["stations"], clampf(t, -0.2, 1.2))
	var sp := surface(e, th)
	var rr := maxf(sp.length() + d, 0.0)
	var dir := Vector2(cos(th), sin(th))
	return (T["top"] as Vector3) + down * (t * float(T["len"])) + right * (dir.x * rr) + back * (dir.y * rr)

## stations of the player model in the world: × scale s
static func scaled_stations(st: Array, s: float) -> Array:
	var out := []
	for e in st: out.append({"name": e.get("name", ""), "t": e["t"], "a": float(e["a"]) * s, "bf": float(e["bf"]) * s, "bb": float(e["bb"]) * s})
	return out

## THE PLAYER'S TORSO IN THE WORLD for this frame: from the real head (eyes = head.origin), its basis, the trunk axes (the
## avatar's posed spine direction + right) and the tracking scale s.
## TRACKER-READY (Zeke 11-15 03:4x: FBT is part of 7A; BONELAB's PointInTorso likewise takes the player RIG's own c1 / sternum /
## spine / pelvis, wherever they come from): `tracked` = {chest: Vector3 (a chest tracker on the front of the chest), waist: Vector3 |
## Transform3D (a hip/waist tracker on the front of the belt)} — a TRACKED part overrides the estimate from the head: the chest
## tracker places the spine line (its point − the chest station's front depth), chest + waist trackers also set its direction.
## Missing parts fall back to the head estimate. (The avatar side already bends its spine to the chest tracker — avatar_body.)
## `line` (optional) = the AVATAR's spine-line top: with no tracker the player's torso shares the avatar's spine LINE (its horizontal
## place in the body) and keeps only its own heights + cross-sections. (Placing it from the eyes put the ellipse centres on the
## neck pivot's line ~8 cm behind the eyes — a chest's centre is well in front of the spine — and every hand at the sides was
## "touching" with a 10 cm warp: unit/avatar_elbow_unit E2/E3.)
static func player_torso(P: Dictionary, head: Transform3D, down: Vector3, right: Vector3, s: float, tracked := {}, line = null) -> Dictionary:
	var pivot: Vector3 = head.origin + head.basis.orthonormalized() * ((P["neck"] as Vector3) * s)
	var back := -(right.cross(down).normalized())
	var neck_to_notch: float = float(P["eye"]) + float((P["neck"] as Vector3).y) - float(P["sternum_h"])  # pivot → notch height
	var top: Vector3 = pivot + down * (neck_to_notch * s)
	if line is Vector3:                                        # the avatar's spine line, at MY notch height
		top = (line as Vector3) + down * (top - (line as Vector3)).dot(down)
	var L: float = (float(P["sternum_h"]) - float(P["hip_h"])) * s
	var st: Array = scaled_stations(P["stations"], s)
	var src := "head"
	var wv = tracked.get("waist", null)
	if wv is Transform3D: wv = (wv as Transform3D).origin
	var cv = tracked.get("chest", null)
	if cv is Vector3:
		var tc: float = float(STATIONS[0][1])
		var cc: Vector3 = (cv as Vector3) + back * float(ellipse_at(st, tc)["bf"])            # the spine line behind the tracker
		if wv is Vector3:
			var tw: float = float(STATIONS[2][1])
			var cw: Vector3 = (wv as Vector3) + back * float(ellipse_at(st, tw)["bf"])
			if cw.distance_to(cc) > 0.05 * s:
				down = (cw - cc).normalized()
				right = (right - down * right.dot(down)).normalized()
				back = -(right.cross(down).normalized())
				cc = (cv as Vector3) + back * float(ellipse_at(st, tc)["bf"])
				src = "chest+waist"
		top = cc - down * (tc * L)
		if src == "head": src = "chest"
	elif wv is Vector3:
		var tw: float = float(STATIONS[2][1])
		top = (wv as Vector3) + back * float(ellipse_at(st, tw)["bf"]) - down * (tw * L)
		src = "waist"
	return {"top": top, "down": down, "right": right, "len": L, "stations": st, "scale": s, "back": back, "src": src}

## the player's shoulder (side −1 = L, +1 = R) in the world
static func player_shoulder(P: Dictionary, head: Transform3D, down: Vector3, right: Vector3, s: float, side: float) -> Vector3:
	var back := -(right.cross(down).normalized())
	return head.origin + (right * (side * float(P["shoulder_w"]) * 0.5) + down * float(P["shoulder_drop"]) + back * float(P["shoulder_fwd"])) * s

## the avatar arm's extension for the player's: 1:1 up to 0.95, then eased to ≤ 0.995 — a straight real arm is a (visibly)
## straight avatar arm, but never the IK's fully-straight singularity, where the upper arm's roll flips (unit/avatar_arms_unit A5)
const EXT_KNEE := 0.95
const EXT_MAX := 0.995
static func soft_ext(e: float) -> float:
	if e <= EXT_KNEE: return maxf(e, 0.0)
	var span := EXT_MAX - EXT_KNEE
	return EXT_KNEE + span * tanh((e - EXT_KNEE) / span)

static func smooth01(e0: float, e1: float, x: float) -> float:
	if is_equal_approx(e0, e1): return 1.0 if x <= e0 else 0.0
	var u := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)

## (d7a-mapfix-1115) THE ARM BY ITS ELBOW ANGLE, not its extension fraction. The fraction |shoulder→hand| / arm is the same on both
## arms only when the upper-arm : forearm ratio is (player 0.51; bruno 0.45, kate 0.56, oldmoustache 0.43): with the elbow held
## still and the forearm swept, the fraction mapping moved the avatar's elbow 6–8 cm (unit/avatar_elbow_unit E3 mapped). Here the
## player's elbow ANGLE γ (law of cosines on its own segments) is rebuilt on the avatar's, and the shoulder→hand direction is
## turned inside the arm's plane so the UPPER ARM keeps its direction (α = the shoulder's angle between upper arm and hand). The
## plane comes from the same out/down/back elbow pole the avatar's IK starts from; a wrong guess only tilts the small turn
## (|α_p − α_a|, a few degrees). Straight stays straight (γ = 180° ⇒ the avatar's full arm, then soft_ext); past the player's
## reach it is the extension fraction again. v = palm − player shoulder; returns the avatar's shoulder→palm vector.
static var ARM_POLE_OUT := float(OS.get_environment("IRIS_ARM_POLE_OUT")) if OS.get_environment("IRIS_ARM_POLE_OUT") != "" else 0.5
static func elbow_angle_reach(v: Vector3, arm_p: float, up_p: float, arm_a: float, up_a: float, down: Vector3, right: Vector3, side: float) -> Vector3:
	var d := v.length()
	var vh := v / d
	arm_p = maxf(arm_p, 0.05); up_p = clampf(up_p, 0.02, arm_p - 0.02); up_a = clampf(up_a, 0.02, arm_a - 0.02)
	var lo_p := arm_p - up_p; var lo_a := arm_a - up_a
	if d >= arm_p: return vh * (soft_ext(d / arm_p) * arm_a)
	var dc := maxf(d, absf(up_p - lo_p) + 1e-4)
	var cg := clampf((up_p * up_p + lo_p * lo_p - dc * dc) / (2.0 * up_p * lo_p), -1.0, 1.0)       # cos of the elbow angle γ
	var da := sqrt(maxf(up_a * up_a + lo_a * lo_a - 2.0 * up_a * lo_a * cg, 0.0))
	var dsoft := soft_ext(da / arm_a) * arm_a
	var ap := acos(clampf((up_p * up_p + dc * dc - lo_p * lo_p) / (2.0 * up_p * dc), -1.0, 1.0))
	var aa := acos(clampf((up_a * up_a + da * da - lo_a * lo_a) / (2.0 * up_a * maxf(da, 1e-4)), -1.0, 1.0))
	var back := -(right.cross(down)).normalized()
	var pole := (down + right * (ARM_POLE_OUT * side) + back * 0.6)
	var w := pole - vh * pole.dot(vh)
	if w.length() < 1e-3: w = back - vh * back.dot(vh)
	if w.length() < 1e-3: return vh * dsoft
	w = w.normalized()
	var t := ap - aa                                                    # the upper arm at +ap toward w: the hand at ap − aa from it
	# …but only for an arm that HANGS: a tucked elbow (resting at the side, on a hip/table) is the pivot the player feels, so it holds
	# still; a RAISED arm keeps its hand's direction (aim/reach — BONELAB's armRotationInChest + extension): turning a raised
	# zombie arm 6° up-in for bruno's short humerus put the IK's palm-out swivel past its edge (avatar_elbow_unit E1)
	var upper := vh * cos(ap) + w * sin(ap)                             # the player's upper arm, guessed in that plane
	var wt := smooth01(0.55, 0.85, upper.dot(down.normalized()))
	var ext := vh * (soft_ext(d / arm_p) * arm_a)
	return ext.lerp((vh * cos(t) + w * sin(t)) * dsoft, wt)

## ---------- THE REMAP (per frame) ----------
## R = a rig description {head: Transform3D, s (tracking scale), P (player model), PT (player torso, world), AT (avatar torso,
## world), sh_p: [L, R] player shoulders, sh_a: [L, R] avatar shoulders, arm_p (player arm × s), arm_a (avatar arm, world),
## head_p: {c, r} the player's head ellipsoid in world, head_a: {c, r} the avatar's, sh_a_ik (optional Callable(i, palm) → the arm
## IK's real root for that palm: the clavicle-assisted shoulder)}.
## palms = [L, R] world points. Returns {pts: [L, R], w_torso: [..], w_head: [..], w_hh, warp: [m, m] (applied), warp_want (before the cap),
## carry: [m, m] (the shoulder offset the hand was carried by), resid_want: [m, m] (the warp past the carry, before the cap)}.
## (d7a-mapfix-1115) THE ARM IS SHOULDER-RELATIVE (BONELAB ApplyProportions: the avatar hand = the AVATAR's shoulder + a direction ×
## the extension fraction × its arm; no comfort cap on that). The comfort cap used to bite the WHOLE warp, so on a rig whose
## shoulders sit far from a human's for the same eyes (jennifer 22 cm back + 27 cm down, oldmoustache 19 + 12: big heads) the
## 30–39 cm the mapping wants was clipped to 12 cm — a half-mapped hand whose clip changed with the forearm angle, so a still
## elbow SWAYED 10–20 cm (unit/avatar_elbow_unit E3 mapped). Now the hand is first CARRIED by the shoulder-to-shoulder offset
## (the whole arm moves with its shoulder, like the body under it) and the cap bites only the RESIDUAL (extension / torso / hand
## corrections). Near the HEAD the carry fades out with the head weight (the head is never remapped: a hand on my face stays on
## the avatar's face, not 35 cm behind it).
## (floor8b-1120, Zeke 11-20 in VR after a full calibration: "baby arms" · "I'm poking my ELBOW" · "this is NOT where my actual
## hand is") the FAR arm mapping (step 1 below: the reach as a FRACTION of the player's arm put on the avatar's arm + the
## shoulder carry) drew a calibrated player's hand 9–40 cm off the controller on every bundled avatar (harness
## unit/hand_reach_unit R2, measured before the fix: Zeke's saved numbers, a straight arm). OFF by default: away from the body
## the hand is drawn where the real hand is (the arm IK stretches to it — arm_ik REACH_MAX); the torso / head / hand-to-hand
## corrections (2–4) stay. IRIS_ARM_MAP_FAR=1 = the 7A mapping (A/B).
static var ARM_MAP_FAR := OS.get_environment("IRIS_ARM_MAP_FAR") == "1"
static func remap(R: Dictionary, palms: Array) -> Dictionary:
	var s: float = float(R.get("s", 1.0))
	var out := []; var wt := [0.0, 0.0]; var wh := [0.0, 0.0]; var warp := [0.0, 0.0]; var carry := [Vector3.ZERO, Vector3.ZERO]; var root := [null, null]
	for i in 2:
		var p: Vector3 = palms[i]
		# 1 FAR: direction from the shoulder × the extension fraction of the PLAYER's arm, on the AVATAR's arm
		var q := p
		if ARM_MAP_FAR and R.has("sh_p") and R.has("sh_a") and bool((R.get("P", {}) as Dictionary).get("arm_cal", true)):
			carry[i] = ((R["sh_a"][i] as Vector3) - (R["sh_p"][i] as Vector3)).limit_length(CARRY_MAX * s)
			var v: Vector3 = p - (R["sh_p"][i] as Vector3)
			var e := soft_ext(v.length() / maxf(float(R["arm_p"]), 0.05))
			var reach_v: Vector3 = (v.normalized() if v.length() > 1e-5 else Vector3.ZERO) * (e * float(R["arm_a"]))
			if R.has("upper_a") and R.has("AT") and v.length() > 1e-4:
				reach_v = elbow_angle_reach(v, float(R["arm_p"]), float(R["upper_p"]) if R.has("upper_p") else float(R["arm_p"]) * F_UPPER_ARM / (F_UPPER_ARM + F_FOREARM),
					float(R["arm_a"]), float(R["upper_a"][i]), R["AT"]["down"], R["AT"]["right"], -1.0 if i == 0 else 1.0)
			q = (R["sh_a"][i] as Vector3) + reach_v
			# (d7a-mapfix-1115) …hung from the root the arm IK will REALLY bend from (its clavicle assist lifts/protracts the
			# shoulder with the reach): R.sh_a_ik(i, q) → that root; 2 fixed-point passes (the assist is a smooth clamp)
			var fik = R.get("sh_a_ik", null)
			if fik is Callable:
				for it in 2:
					var rt = (fik as Callable).call(i, q)
					if rt is Vector3 and (rt as Vector3).is_finite(): q = (rt as Vector3) + reach_v; root[i] = rt
		# 2 NEAR THE TORSO: the same torso coordinates on the avatar's torso
		if R.has("PT") and R.has("AT"):
			var tc := torso_coords(R["PT"], p)
			var t: float = tc["t"]
			var w := smooth01(TORSO_FAR * s, TORSO_NEAR * s, float(tc["d"]))
			w *= smooth01(-0.35, -0.12, t) * smooth01(1.35, 1.12, t)          # fade out above the notch / below the hips
			if w > 0.0:
				var ratio: float = float(R["AT"]["len"]) / maxf(float(R["PT"]["len"]), 1e-4)
				var tp := torso_point(R["AT"], t, tc["th"], float(tc["d"]) * ratio)
				q = q.lerp(tp, w)
			wt[i] = w
		# 3 NEAR THE HEAD: the same direction + surface distance on the avatar's head ellipsoid
		if R.has("head_p") and R.has("head_a"):
			var hp: Dictionary = R["head_p"]; var ha: Dictionary = R["head_a"]
			var B: Basis = (R["head"] as Transform3D).basis.orthonormalized()
			var lp: Vector3 = B.inverse() * (p - (hp["c"] as Vector3))
			var rp: Vector3 = hp["r"]; var ra: Vector3 = ha["r"]
			var dirn := Vector3(lp.x / rp.x, lp.y / rp.y, lp.z / rp.z)
			var rho := dirn.length()
			if rho > 1e-5:
				var u := dirn / rho
				var surf_p := Vector3(u.x * rp.x, u.y * rp.y, u.z * rp.z)
				var d := lp.length() - surf_p.length()
				var w2 := smooth01(TORSO_FAR * s, TORSO_NEAR * s, d)
				if w2 > 0.0:
					var surf_a := Vector3(u.x * ra.x, u.y * ra.y, u.z * ra.z)
					var k := ra.length() / maxf(rp.length(), 1e-4)
					var la := surf_a.normalized() * (surf_a.length() + d * k)
					q = q.lerp((ha["c"] as Vector3) + B * la, w2)
					wh[i] = w2
		carry[i] = (carry[i] as Vector3) * (1.0 - wh[i])                  # near the head: no carry (the head is never remapped)
		out.append(q)
	# 4 HAND TO HAND: hands within 20 cm (× s) keep the PLAYER's separation (claps + two-handed grips stay closed)
	var sep: Vector3 = (palms[1] as Vector3) - (palms[0] as Vector3)
	var whh := smooth01(HAND_FAR * s, HAND_NEAR * s, sep.length())
	if whh > 0.0:
		var mid: Vector3 = ((out[0] as Vector3) + (out[1] as Vector3)) * 0.5
		out[0] = (out[0] as Vector3).lerp(mid - sep * 0.5, whh)
		out[1] = (out[1] as Vector3).lerp(mid + sep * 0.5, whh)
	# comfort cap: the RESIDUAL past the shoulder carry ≤ WARP_MAX × s (the carried point = the plain-scaled one moved with the shoulder)
	var warp_want := [0.0, 0.0]; var resid_want := [0.0, 0.0]; var carry_m := [0.0, 0.0]
	for i in 2:
		warp_want[i] = ((out[i] as Vector3) - (palms[i] as Vector3)).length()
		var base: Vector3 = (palms[i] as Vector3) + (carry[i] as Vector3)
		var dv: Vector3 = (out[i] as Vector3) - base
		resid_want[i] = dv.length(); carry_m[i] = (carry[i] as Vector3).length()
		var cap := WARP_MAX * s
		if dv.length() > cap: out[i] = base + dv.normalized() * cap
		# …and the capped point still inside the avatar's reach (soft_ext's limit) — a far point the cap pulled back toward the raw
		# palm could sit past it again (the straight-arm singularity)
		if ARM_MAP_FAR and R.has("sh_a") and bool((R.get("P", {}) as Dictionary).get("arm_cal", true)):
			var ra: Vector3 = root[i] if root[i] is Vector3 else R["sh_a"][i]     # (the IK's root when known)
			var va: Vector3 = (out[i] as Vector3) - ra
			var lim: float = EXT_MAX * float(R["arm_a"])
			if va.length() > lim: out[i] = ra + va.normalized() * lim
		warp[i] = ((out[i] as Vector3) - (palms[i] as Vector3)).length()
	return {"pts": out, "w_torso": wt, "w_head": wh, "w_hh": whh, "warp": warp, "warp_want": warp_want, "carry": carry_m, "resid_want": resid_want}
