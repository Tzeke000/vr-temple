class_name MotoDrive
extends RefCounted
## (motobody-1126, list Deploy 9C) SWAPPABLE ENGINE CLASSES: an engine + clutch + gearbox from res://data/moto_engines.json (real
## curves + overall ratios per class, sources in profiles/vr_temple/specs/moto_engine_classes_2026-11-26.md). In: the rear wheel's
## spin, throttle, clutch lever, gear. Out: torque at the rear wheel. A bike = its own chassis (MotoSim.SPECS) + one of these.
## Two masses joined by a FRICTION clutch: the crank (crank_i) and the wheel. Locked, the engine's torque passes; slipping, the clutch
## passes its capacity — so a clutch-up (lever in, rev, snap out) hands the crank's spare spin to the wheel for as long as the crank
## inertia lasts: a wheelie in 2nd on an MT-07 EMERGES from the numbers, nothing scripts it.

const EB := 0.12                       ## closed-throttle engine drag = EB × peak torque at the limiter (pumping + friction), less low down
const SLIPPER_NM := 0.35               ## a slipper clutch passes at most this × peak torque backwards (the engine-brake hop)

static var _all := {}
var p: Dictionary
var rpm := 0.0
var w_e := 0.0                         ## crank rad/s
var peak := 0.0
var peak_rpm := 0.0
var locked := false                    ## the clutch is gripping: crank and wheel turn as one (until the lever or the torque breaks it)
var r := 0.0                           ## the overall ratio in use

static func classes() -> Dictionary:
	if _all.is_empty(): _all = JSON.parse_string(FileAccess.get_file_as_string("res://data/moto_engines.json"))
	return _all

func _init(cls: String) -> void:
	p = classes()[cls]
	for pt in p.torque:
		if float(pt[1]) > peak: peak = float(pt[1]); peak_rpm = float(pt[0])
	w_e = float(p.idle) * TAU / 60.0; rpm = float(p.idle)

func ratios() -> Array: return p.ratios if p.has("ratios") else [p.cvt[0]]

## crank torque at r rpm, full throttle (the curve; tapered to 60 % at idle below its first point; 0 at the limiter = the fuel cut)
func torque_at(r: float) -> float:
	var t: Array = p.torque
	if r >= float(p.limiter): return 0.0
	if r <= float(t[0][0]): return float(t[0][1]) * lerpf(0.6, 1.0, clampf((r - float(p.idle)) / maxf(float(t[0][0]) - float(p.idle), 1.0), 0.0, 1.0))
	for i in range(1, t.size()):
		if r <= float(t[i][0]): return lerpf(float(t[i - 1][1]), float(t[i][1]), (r - float(t[i - 1][0])) / (float(t[i][0]) - float(t[i - 1][0])))
	return float(t.back()[1])

## one tick → rear-wheel torque (N·m, + = forward). w_wheel = the rear's spin (rad/s), lever 1 = clutch pulled in, gear 0 = N
func step(dt: float, w_wheel: float, thr: float, lever: float, gear: int) -> float:
	var idle := float(p.idle) * TAU / 60.0
	var w_lim := float(p.limiter) * TAU / 60.0
	var cvt = p.get("cvt")
	var cap: float
	if cvt != null:                    # ideal variator: holds the crank at its shift rpm between the low and high ratios; centrifugal clutch
		var we := float(cvt[2]) * TAU / 60.0; var ws := float(cvt[3]) * TAU / 60.0
		r = clampf(ws / maxf(w_wheel, 0.1), float(cvt[1]), float(cvt[0]))
		cap = float(p.clutch_nm) * clampf((w_e * w_e - we * we) / (ws * ws - we * we), 0.0, 1.0)
	else:
		r = float(p.ratios[gear - 1]) if gear > 0 else 0.0
		cap = float(p.clutch_nm) * (1.0 - clampf(lever, 0.0, 1.0)) if gear > 0 else 0.0
	var t_eng := torque_at(rpm) * maxf(thr, 0.06 if w_e < idle * 1.1 else 0.0)   # the idle governor keeps it running
	var t_drag := EB * peak * clampf(w_e / w_lim, 0.15, 1.0) * (1.0 - clampf(thr / 0.15, 0.0, 1.0))
	var w_lock := w_wheel * r
	var t_c := 0.0                     # crank-side clutch torque
	if cap > 0.0 and cvt == null and w_lock < idle and lever < 0.5:
		# a launch: the rider feeds the clutch so it doesn't stall — the crank sits where the throttle puts it, the clutch passes its torque
		w_e = lerpf(idle, peak_rpm * TAU / 60.0 * 0.55, thr)
		t_c = torque_at(w_e * 60.0 / TAU) * thr
		locked = false
	elif cap > 0.0 and (locked or absf(w_e - w_lock) < 3.0) and absf(t_eng - t_drag) <= cap:
		locked = true; w_e = w_lock; t_c = t_eng - t_drag          # locked: the crank FOLLOWS the wheel (wheelspin revs it)
		if p.slipper and t_c < -SLIPPER_NM * peak: t_c = -SLIPPER_NM * peak
	else:
		t_c = cap * signf(w_e - w_lock) if cap > 0.0 else 0.0     # slipping (or out: cap 0)
		var w1 := w_e + (t_eng - t_drag - t_c) / float(p.crank_i) * dt
		locked = cap > 0.0 and signf(w1 - w_lock) != signf(w_e - w_lock)   # it grabbed this tick
		if locked: w1 = w_lock
		w_e = clampf(w1, idle, w_lim)                             # (no stalls: the idle governor)
	rpm = w_e * 60.0 / TAU
	return t_c * r * float(p.eta)

## the crank's inertia as the rear wheel feels it while the clutch grips (crank_i·r²: more than the wheel's own in the low gears)
func wheel_inertia() -> float: return float(p.crank_i) * r * r if locked else 0.0
