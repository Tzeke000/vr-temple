extends SceneTree
## WALKING ON SLIPPERY GROUND unit suite (bug pass 7, 10-28) — Surfaces.walk_speed_cap against MEASURED gait data
## (research/bugpass7/ice_walk_speed_2026-10-28.md). The pass-3 linear model (1.4·μ/0.20) fails W1–W3.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/walk_speed_unit.gd
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var S = load("res://scripts/surfaces.gd")
	var g := 9.81
	var has_fit := false
	for m in (S as Script).get_script_method_list(): if m.name == "walk_speed_for_grip": has_fit = true
	var cap := func(grip: float) -> float:
		if has_fit: return S.walk_speed_for_grip(grip)
		return INF if grip >= 0.2 * 9.81 else 1.4 * grip / (0.2 * 9.81)          # the pass-3 linear model (old code)
	var v06: float = cap.call(0.06 * g); var v14: float = cap.call(0.14 * g)
	var v19: float = cap.call(0.194 * g)
	# Cappellini 2010: μ 0.06 → 2.8 ± 0.5 km/h vs 4.8 normal (0.58); Fong 2004: 0.140 → 0.794 / 1.006 m/s, 0.194 → 0.897 / 1.006
	t("W1 μ 0.06 (oiled walkway, Cappellini 2010): 0.58 of a normal walk (±0.03)", absf(v06 / 1.4 - 0.58) <= 0.03, "%.2f m/s = %.2f" % [v06, v06 / 1.4])
	t("W2 μ 0.14 / 0.194 (Fong 2004 slippery / unsure walkways): 0.79 / 0.89 of normal (±0.03)",
		absf(v14 / 1.4 - 0.79) <= 0.03 and absf(v19 / 1.4 - 0.89) <= 0.03, "%.2f / %.2f" % [v14 / 1.4, v19 / 1.4])
	var ice := StaticBody3D.new(); ice.set_meta("surface", "ice")
	var vi: float = S.walk_speed_cap(ice)
	t("W3 the wet-ice lane (boots μ 0.08) walks at 0.82–0.94 m/s — between the μ 0.06 and 0.14 measurements, not a 0.56 shuffle", vi >= 0.82 and vi <= 0.94, "%.2f m/s" % vi)
	var st := StaticBody3D.new(); st.set_meta("surface", "stone")
	t("W4 stone on Earth (and anything ≥ 0.20 — Larsson 2019: devices 0.20–0.54 walk ~normally on ice) is not capped",
		S.walk_speed_cap(st) == INF and cap.call(0.20 * g) == INF, "stone %s" % S.walk_speed_cap(st))
	var vm: float = S.walk_speed_cap(st, 1.62)
	t("W5 stone on the Moon maps by its grip (μ·g = 1.2 m/s² ⇒ μ_eq 0.122): 0.95–1.1 m/s", vm >= 0.95 and vm <= 1.1, "%.2f m/s" % vm)
	var prev := 0.0; var mono := true
	for k in 200:
		var v: float = cap.call(k * 0.001 * g)
		if v < prev - 1e-6: mono = false
		prev = v
	t("W6 the cap never falls as the grip rises (0 → 0.2)", mono)
	ice.free(); st.free()
	print("%d fail" % fails)
	quit(1 if fails else 0)
