
extends XRToolsVelocityAverager
## VR THROW SPEED (physics pass 8; research vr_game_best_practices §2.5 "Why throwing in VR sucks"): XR Tools averages
## the last N motion samples — the MEAN velocity over the window, which lags an accelerating throw by half a window
## (testers "throw extra-hard as if underwater"). This fits a QUADRATIC p(t) = a + b·t + c·t² by least squares over
## the last samples (with real timestamps) and takes its slope AT THE RELEASE INSTANT, v = b + 2c·t_end — so the
## acceleration at the moment you let go counts. The fit is clamped against the plain mean (×0.5…×1.6) so a jittery
## tracker sample can't produce a wild throw. Angular velocity stays XR Tools' (mean over the window).
const FIT_N := 7                      # ≈ 75 ms at 90 Hz
## (night-1103, xr/throw T1 flake) a COUNT of samples is a time span that grows as the frame rate drops: 7 frames = 78 ms at
## 90 Hz, 97 ms at 72, but 470 ms at the sim headset's 15 fps (or a stalled headset's) — the window reached back over the
## backswing, so a 3.5 m/s throw left at 0.6 m/s (×0.15). Only samples within the last WINDOW_S count (≥ 2): 72–120 Hz keep
## all 7, a slow frame rate uses its newest steps only.
const WINDOW_S := 0.1

## (fingers6a-1114, 6A item 6, list DK-48) THE BONELAB WINDOW (research bonelab_hands_blunt_2026-11-13 §A.4: release velocity =
## 1.1 × the hand's MEAN velocity over [t − 88.8 ms, t − 22.2 ms] — the last ~22 ms are IGNORED because opening the fingers
## jerks the controller). BLENDED with our fit, not replacing it: the samples newer than SKIP_S are dropped (only when frames
## are shorter than SKIP_S — at the sim headset's 15 fps one frame IS the throw), the quadratic is fitted over the samples in
## [t − WINDOW_END_S, t − SKIP_S], and its slope is taken AT THE RELEASE INSTANT t (extrapolated across the skipped 22 ms —
## exact for a constant-acceleration swing), so the release jerk is gone AND the acceleration still counts. BONELAB's ×1.1
## made up for the plain mean's half-window lag; the end-slope has none, so no boost here (pickup.impulse_factor 1.05 stays).
## MODE (A/B, env IRIS_THROW_MODE): "fit" (DEFAULT — the old end-slope over the newest ≤ 100 ms) · "blend" (the above) ·
## "bonelab" (1.1 × the plain window mean, as BONELAB does it).
## ⚠ (fingers6a-1114 A/B on xr/throw, sim headset) blend FAILED T1 3/3 — the can left at ×1.47 / ×1.41 / ×1.37 the hand's
## speed vs fit ×1.03 / ×1.12 (2/2 pass). Hypothesis (unproven): extrapolating the fit 22 ms past its last kept sample
## amplifies the sim's uneven-frame "staircase" (equal-time steps of unequal length read as acceleration — known_flakes T1).
## Scripted 72–120 Hz tracks (unit/throw_bonelab_unit) say blend is exact and immune to a release jerk where fit is −5–6 %, so
## the real headset may differ — needs Zeke's hands (IRIS_THROW_MODE=blend) before it becomes the default. IRIS_THROW_DEBUG=1
## prints every estimate in all three modes + the raw steps ([throwdbg]).
const SKIP_S := 0.0222
const WINDOW_END_S := 0.0888
const BONELAB_BOOST := 1.1
const BUF_N := 16                     ## enough samples to span 88.8 ms at 144 Hz
static var MODE := OS.get_environment("IRIS_THROW_MODE") if OS.get_environment("IRIS_THROW_MODE") in ["fit", "bonelab", "blend"] else "fit"

func _init(count: int = FIT_N) -> void:
	super(max(count, BUF_N))

## XR Tools samples every RENDER frame; a physically-held body only moves on 90 Hz physics ticks, so on a 120/144 Hz
## headset some samples repeat the same pose — a staircase that makes the fit's end slope noisy (bug sweep 3: 0.68–1.26×
## at 144 Hz). Fold a frame with no motion into the next real sample's time step instead.
var _pending_dt := 0.0
func add_transform(delta: float, transform: Transform3D) -> void:
	if _has_last_transform and transform.origin.is_equal_approx(_last_transform.origin) and transform.basis.is_equal_approx(_last_transform.basis):
		_pending_dt += delta
		return
	super.add_transform(delta + _pending_dt, transform)
	_pending_dt = 0.0

func clear() -> void:
	super.clear(); _pending_dt = 0.0

## how many of the newest steps lie within WINDOW_S (at least 2, at most FIT_N)
func _window_n() -> int:
	var n: int = _time_deltas.size(); var span := 0.0; var k := 0
	for i in range(n - 1, -1, -1):
		span += float(_time_deltas[i])
		if span > WINDOW_S + 1e-6 and k >= 2: break
		k += 1
		if k >= FIT_N: break
	return k

## the newest steps to DROP (younger than SKIP_S) — 0 unless the frames are shorter than SKIP_S
func _skip_n() -> int:
	var n: int = _time_deltas.size()
	if n == 0 or float(_time_deltas[n - 1]) >= SKIP_S: return 0
	var age := 0.0; var k := 0
	for i in range(n - 1, -1, -1):
		if age >= SKIP_S - 1e-4: break
		age += float(_time_deltas[i]); k += 1
	return k if n - k >= 2 else 0

## BONELAB's window [t − WINDOW_END_S, t − SKIP_S]: [first step index, step count, age of the window's newest sample]
func _bonelab_window() -> Array:
	var n: int = _time_deltas.size(); var sk: int = _skip_n()
	var age0 := 0.0
	for i in range(n - sk, n): age0 += float(_time_deltas[i])
	var span := 0.0; var k := 0
	for i in range(n - sk - 1, -1, -1):
		if k >= 2 and age0 + span + float(_time_deltas[i]) > WINDOW_END_S + 1e-4: break
		span += float(_time_deltas[i]); k += 1
	return [n - sk - k, k, age0]

static var DEBUG := OS.get_environment("IRIS_THROW_DEBUG") == "1"
func linear_velocity() -> Vector3:
	if DEBUG:
		var keep: String = MODE; var out := []
		for m in ["fit", "bonelab", "blend"]:
			MODE = m; out.append("%s %.2f" % [m, _linear_velocity().length()])
		MODE = keep
		var ds := []
		for d in _time_deltas: ds.append(int(round(float(d) * 1000.0)))
		var sp := []
		for i in _time_deltas.size(): sp.append(snappedf((_linear_distances[i] as Vector3).length() / maxf(float(_time_deltas[i]), 1e-6), 0.1))
		print("[throwdbg] ", " · ".join(out), " | dt ms ", ds, " | step m/s ", sp, " | skip ", _skip_n(), " win ", _bonelab_window())
	return _linear_velocity()

func _linear_velocity() -> Vector3:
	var n: int = _time_deltas.size()
	if n == 0: return Vector3.ZERO
	var k: int; var i0: int; var age0 := 0.0
	if MODE == "fit":
		k = _window_n(); i0 = n - k
	else:
		var w := _bonelab_window(); i0 = w[0]; k = w[1]; age0 = w[2]
	var span := 0.0; var dist := Vector3.ZERO
	for i in range(i0, i0 + k): span += float(_time_deltas[i]); dist += _linear_distances[i]
	var mean: Vector3 = dist / maxf(span, 1e-6)          # the plain mean over the same window
	if MODE == "bonelab": return mean * BONELAB_BOOST
	if k < 4: return mean
	# rebuild positions (relative) + times from the stored steps; t = 0 is the RELEASE instant (the newest sample), the
	# window's newest kept sample sits at −age0
	var ts := []; var ps := []
	var t := -age0; var p := Vector3.ZERO
	ts.push_front(t); ps.push_front(Vector3.ZERO)
	for i in range(i0 + k - 1, i0 - 1, -1):
		t -= float(_time_deltas[i]); p -= _linear_distances[i]
		ts.push_front(t); ps.push_front(p)
	# least squares for each axis: [Σ1 Σt Σt²; Σt Σt² Σt³; Σt² Σt³ Σt⁴]·[a b c] = [Σp Σpt Σpt²]
	var s0 := 0.0; var s1 := 0.0; var s2 := 0.0; var s3 := 0.0; var s4 := 0.0
	var q0 := Vector3.ZERO; var q1 := Vector3.ZERO; var q2 := Vector3.ZERO
	for i in ts.size():
		var ti: float = ts[i]; var pi: Vector3 = ps[i]
		s0 += 1.0; s1 += ti; s2 += ti * ti; s3 += ti * ti * ti; s4 += ti * ti * ti * ti
		q0 += pi; q1 += pi * ti; q2 += pi * ti * ti
	var m := Basis(Vector3(s0, s1, s2), Vector3(s1, s2, s3), Vector3(s2, s3, s4))   # symmetric: columns = rows
	if abs(m.determinant()) < 1e-18: return mean
	var inv := m.inverse()
	var v := Vector3.ZERO
	for ax in 3:
		var rhs := Vector3(q0[ax], q1[ax], q2[ax])
		var abc: Vector3 = inv * rhs
		v[ax] = abc.y                      # slope at t = 0 (the release instant): b + 2c·0
	# safety: never wildly off the plain mean (a glitchy sample)
	var ml: float = mean.length()
	if ml > 0.3:
		var vl: float = v.length()
		if vl > ml * 1.6: v = v * (ml * 1.6 / vl)
		elif vl < ml * 0.5: v = v * (ml * 0.5 / max(vl, 1e-4))
	return v

## angular velocity: the plain mean over the same window as the linear one (XR Tools averaged its whole buffer — with the
## 16-sample buffer that would reach back ~180 ms)
func angular_velocity() -> Vector3:
	var n: int = _time_deltas.size()
	if n == 0: return Vector3.ZERO
	var i0: int; var k: int
	if MODE == "fit":
		return super.angular_velocity() if n <= FIT_N else _ang_mean(n - FIT_N, FIT_N)    # the old: XR Tools' mean of 7
	var w := _bonelab_window(); i0 = w[0]; k = w[1]
	return _ang_mean(i0, k) * (BONELAB_BOOST if MODE == "bonelab" else 1.0)

func _ang_mean(i0: int, k: int) -> Vector3:
	var span := 0.0; var ang := Vector3.ZERO
	for i in range(i0, i0 + k): span += float(_time_deltas[i]); ang += _angular_distances[i]
	return ang / maxf(span, 1e-6)
