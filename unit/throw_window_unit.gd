extends SceneTree
## THROW ESTIMATOR WINDOW (night-1103 bug pass, the xr/throw T1 flake: "a light can swung at ~3.5 m/s leaves at ×0.12–0.33").
## scripts/throw_estimator.gd fits the last 7 RENDER-frame samples — at the sim headset's 13–20 fps that is 350–540 ms,
## reaching back over the swing's backswing, so the throw came out near zero. The window is now ≤ 0.1 s (≥ 2 samples).
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/throw_window_unit.gd
##  W1 15 fps: rest, a 0.3 s backswing (+z), then a 3.5 m/s throw (−z) released 0.15 s in → estimate 0.8–1.2 × 3.5, along −z
##  W2 72 / 90 / 120 Hz: an accelerating throw (the physics-pass-8 case) — the fit still uses all 7 samples (≤ 3 % of truth)
##  W3 a hand at rest (no motion samples) → 0
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var E = load("res://scripts/throw_estimator.gd")
	# W1 — the xr/throw swing on the sim's clock
	var est = E.new(7)
	var dt := 1.0 / 15.0; var tt := 0.0; var p0 := Vector3(0.25, 1.25, -0.25)
	var rest := p0
	while tt < 0.6:                                    # rest (the estimator folds identical frames, like a still controller)
		est.add_transform(dt, Transform3D(Basis(), rest)); tt += dt
	var b0 := tt
	while tt < b0 + 0.3:                               # backswing 0.15 m toward +z (sin ease)
		tt += dt
		est.add_transform(dt, Transform3D(Basis(), p0 + Vector3(0, 0, 0.15 * sin(0.5 * PI * minf((tt - b0) / 0.3, 1.0)))))
	var s0 := p0 + Vector3(0, 0, 0.15); var f0 := tt
	while tt < f0 + 0.15:                              # the throw: 3.5 m/s along −z
		tt += dt
		est.add_transform(dt, Transform3D(Basis(), s0 + Vector3(0, 0, -3.5 * (tt - f0))))
	var v: Vector3 = est.linear_velocity()
	t("W1 15 fps backswing → 3.5 m/s throw: estimate ≈ the throw", v.z < 0.0 and v.length() / 3.5 >= 0.8 and v.length() / 3.5 <= 1.2,
		"v %s (%.2f m/s, ×%.2f)" % [v, v.length(), v.length() / 3.5])
	# W2 — high frame rates: unchanged behaviour (all 7 samples, the quadratic fit's end slope)
	for hz in [72.0, 90.0, 120.0]:
		var e2 = E.new(7); var acc := Vector3(0, 10, -40); var d2: float = 1.0 / hz; var tk := 0.0
		for k in 30:
			tk = k * d2; e2.add_transform(d2, Transform3D(Basis(), acc * 0.5 * tk * tk))
		var truth := (acc * tk).length(); var got: float = e2.linear_velocity().length()
		t("W2 %d Hz accelerating throw: fit on all 7 samples, within 3 %% of truth" % int(hz), (not e2.has_method("_window_n") or e2._window_n() == 7) and absf(got / truth - 1.0) <= 0.03,
			"window %s, got %.2f vs %.2f" % [e2._window_n() if e2.has_method("_window_n") else "-", got, truth])
	var e3 = E.new(7)
	for k in 10: e3.add_transform(1.0 / 90.0, Transform3D(Basis(), p0))
	t("W3 a still hand → 0", e3.linear_velocity().length() < 1e-6, str(e3.linear_velocity()))
	print("throw_window_unit: %d fail" % fails)
	quit(1 if fails else 0)
