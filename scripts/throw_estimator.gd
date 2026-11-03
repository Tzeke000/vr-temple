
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

func _init(count: int = FIT_N) -> void:
	super(max(count, FIT_N))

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

func linear_velocity() -> Vector3:
	var n: int = _time_deltas.size()
	if n == 0: return Vector3.ZERO
	var k: int = _window_n()
	var span := 0.0; var dist := Vector3.ZERO
	for i in range(n - k, n): span += float(_time_deltas[i]); dist += _linear_distances[i]
	var mean: Vector3 = dist / maxf(span, 1e-6)          # the plain mean over the same window
	if k < 4: return mean
	# rebuild positions (relative) + times from the stored steps; the newest sample is at t = 0
	var ts := []; var ps := []
	var t := 0.0; var p := Vector3.ZERO
	ts.push_front(0.0); ps.push_front(Vector3.ZERO)
	for i in range(n - 1, n - 1 - k, -1):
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
		v[ax] = abc.y                      # slope at t = 0 (the newest sample): b + 2c·0
	# safety: never wildly off the plain mean (a glitchy sample)
	var ml: float = mean.length()
	if ml > 0.3:
		var vl: float = v.length()
		if vl > ml * 1.6: v = v * (ml * 1.6 / vl)
		elif vl < ml * 0.5: v = v * (ml * 0.5 / max(vl, 1e-4))
	return v
