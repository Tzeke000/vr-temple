extends SceneTree
## TOUCH GRADES unit suite (Zeke 10-26: "a real difference between caressing, tapping/poking, slapping lightly, hard").
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/touch_grade_unit.gd
const TG = preload("res://scripts/touch_grade.gd")
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _init() -> void:
	t("G1 a hand laid on slowly (0.05 m/s) = touch", TG.arrival(0.05, "palm") == "touch")
	t("G2 a fingertip at 0.5 m/s = poke", TG.arrival(0.5, "tip") == "poke")
	t("G3 a palm at 0.5 m/s = tap", TG.arrival(0.5, "palm") == "tap")
	t("G4 an open hand at 1.8 m/s = light_slap", TG.arrival(1.8, "palm") == "light_slap")
	t("G5 an open hand at 3.5 m/s = slap", TG.arrival(3.5, "palm") == "slap")
	t("G6 any hand at 6 m/s = hit", TG.arrival(6.0, "palm") == "hit" and TG.arrival(6.0, "tip") == "hit")
	t("G7 a fist at 3 m/s = hit (a punch), a palm at 3 m/s is not", TG.arrival(3.0, "fist") == "hit" and TG.arrival(3.0, "palm") != "hit")
	t("C1 stroking 10 cm/s for 0.5 s = caress", TG.is_caress(0.1, 0.0, 0.5))
	t("C2 too brief (0.1 s) or too fast (1 m/s) or pressing in (0.5 m/s) is NOT a caress",
		not TG.is_caress(0.1, 0.0, 0.1) and not TG.is_caress(1.0, 0.0, 0.5) and not TG.is_caress(0.1, 0.5, 0.5))
	var order := ["touch", "caress", "poke", "tap", "light_slap", "slap", "hit"]
	var amps := []; for g in order: amps.append(float(TG.feel(g, 1.0).amp))
	var louds := []; for pair in [["tap", 0.6], ["light_slap", 1.8], ["slap", 3.5], ["hit", 6.0]]: louds.append(float(TG.feel(pair[0], pair[1]).db))
	t("F1 haptics climb tap < light_slap < slap < hit", amps[3] < amps[4] and amps[4] < amps[5] and amps[5] < amps[6])
	t("F2 loudness climbs tap < light_slap < slap < hit (a tap is ≥ 15 dB under a hit)", louds[0] < louds[1] and louds[1] < louds[2] and louds[2] < louds[3] and louds[3] - louds[0] >= 15.0)
	t("F3 a caress is gentle: weakest buzz of anything that makes a sound", float(TG.feel("caress", 0.1).amp) <= amps[2])
	t("A1 gestures: FingerPoint/HandGun = tip, Fist = fist, open = palm", TG.area_of(3) == "tip" and TG.area_of(6) == "tip" and TG.area_of(1) == "fist" and TG.area_of(0) == "palm")
	var s1 = TG.tap_stream(); var s2 = TG.brush_stream()
	t("S1 tap + brush sounds synthesise (non-empty 16-bit)", s1 != null and s1.data.size() > 1000 and s2 != null and s2.data.size() > 1000)
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
