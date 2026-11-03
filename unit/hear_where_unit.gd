extends SceneTree
## WHERE A VOICE CAME FROM (Zeke 11-02: "this person spoke and they were to the left … really close behind me … far behind
## me … through the intercom that me and you have — that way you know where to turn"). iris_hearing.gd's geometry:
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/hear_where_unit.gd
##  W1–W6 bearing/elevation/direction word from MY GAZE (not world axes)   W7 straight-up gaze falls back sanely
##  W8 the intercom switch = my outgoing comm's (~10.2 m at −14 dB)        W9 intercom roster ("*", names, none)
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var H = load("res://scripts/iris_hearing.gd")
	var me := Vector3(0, 1.6, 0)
	var fwd := Vector3.FORWARD                      # looking down −Z
	var w: Dictionary = H.where_from(me, fwd, Vector3(0, 1.6, -3))
	t("W1 straight ahead → bearing 0, front, 3 m", w.bearing_deg == 0.0 and w.dir == "front" and absf(w.dist_now_m - 3.0) < 0.01, str(w))
	w = H.where_from(me, fwd, Vector3(2, 1.6, 0))
	t("W2 +X while looking −Z → my RIGHT (+90)", absf(w.bearing_deg - 90.0) < 0.5 and w.dir == "right", str(w))
	w = H.where_from(me, fwd, Vector3(-2, 1.6, 2))
	t("W3 back-left → −135, behind-left", absf(w.bearing_deg + 135.0) < 0.5 and w.dir == "behind-left", str(w))
	w = H.where_from(me, fwd, Vector3(0, 1.6, 0.8))
	t("W4 close behind → ±180, behind, 0.8 m", absf(absf(w.bearing_deg) - 180.0) < 0.5 and w.dir == "behind" and absf(w.dist_now_m - 0.8) < 0.01, str(w))
	# the same talker, me turned to look at +X: they're now IN FRONT (it's my head that counts, not the world)
	w = H.where_from(me, Vector3.RIGHT, Vector3(2, 1.6, 0))
	var w2: Dictionary = H.where_from(me, Vector3(-1, 0, -1).normalized(), Vector3(-3, 1.6, -0.5))
	t("W5 relative to my gaze: turn to them → front; 45° off → front-left", w.dir == "front" and w2.dir == "front-left", "%s / %s" % [w, w2])
	w = H.where_from(me, fwd, Vector3(0.5, 4.6, -1))
	t("W6 well above me → elevation > 40 → 'above, …'", w.elev_deg > 40.0 and str(w.dir).begins_with("above, front"), str(w))
	w = H.where_from(me, Vector3(0, 1, 0.0001), Vector3(-2, 1.6, 0))
	t("W7 looking straight up: still a finite bearing + a word", is_finite(w.bearing_deg) and str(w.dir) != "", str(w))
	var sw: float = H.intercom_switch_m()
	t("W8 intercom switch = my comm's switch (−14 dB ⇒ ~10.2 m)", absf(sw - 10.2) < 0.4, "%.2f m" % sw)
	var ears = H.new()
	t("W9a default roster = the Zeke↔Iris channel only", ears.on_intercom("Zeke") and not ears.on_intercom("Tester"), str(ears.intercom_to))
	ears.intercom_to = ["*"]
	var any_ok: bool = ears.on_intercom("Tester")
	ears.intercom_to = []
	t("W9b '*' = anyone, [] = nobody", any_ok and not ears.on_intercom("Zeke"))
	ears.free()
	print("hear_where_unit: %d fail" % fails)
	quit(1 if fails else 0)
