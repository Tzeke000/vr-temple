extends SceneTree
## BLADE SOUNDS PER MATERIAL unit suite (bug pass 3, 10-28) — scripts/blade_sfx.gd + the never-pierce rows of pierce.gd.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/blade_sfx_unit.gd
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var B = load("res://scripts/blade_sfx.gd")
	var P = load("res://scripts/pierce.gd")
	var M = load("res://scripts/materials.gd")
	var have: Dictionary = B.check_all()
	var empty := []
	for c in have: if int(have[c]) < 1: empty.append(c)
	t("B0 every blade sound category has a sound that loads (%d categories)" % have.size(), empty.is_empty() and have.size() == B.CATS.size(), "empty: %s" % [empty])
	# the right category per material + phase
	var want := {["wood", "stab"]: "wood_stab", ["wood_oak", "slice"]: "wood_slice", ["wood", "pull"]: "wood_pull",
		["leather", "stab"]: "leather_stab", ["leather", "slice"]: "leather_slice", ["leather", "pull"]: "leather_pull",
		["flesh", "stab"]: "flesh_stab", ["gel", "slice"]: "flesh_slice", ["skin", "pull"]: "flesh_pull",
		["rubber", "stab"]: "rubber_stab", ["bouncy", "slice"]: "rubber_slice", ["rubber", "pull"]: "rubber_pull",
		["cloth", "stab"]: "cloth_stab", ["fabric", "slice"]: "cloth_slice", ["carpet", "pull"]: "cloth_pull"}
	var bad := []
	for k in want:
		var got: String = B.category(k[0], k[1], 4.0, 0.5)
		if got != want[k]: bad.append("%s/%s→%s" % [k[0], k[1], got])
	t("B1 soft materials: stab / slice / pull pick that material's own sound (wood, leather, flesh, rubber, cloth)", bad.is_empty(), str(bad))
	# hard: fast + square = clang; glancing or slow = scrape; never a stab sound
	var hard_ok := true; var hd := []
	for m in ["stone", "marble", "tile", "metal", "glass", "ceramic", "ice"]:
		var fam: String = "metal" if m == "metal" else "stone"
		var sq: String = B.category(m, "glance", 6.0, 1.0); var ob: String = B.category(m, "glance", 1.0, 6.0); var slow: String = B.category(m, "glance", 0.8, 0.2)
		hd.append("%s:%s/%s/%s" % [m, sq, ob, slow])
		hard_ok = hard_ok and sq == fam + "_clang" and ob == fam + "_scrape" and slow == fam + "_scrape"
	t("B2 stone + metal (and glass, ceramic, ice, tile) never stab: a fast square hit CLANGS, a glancing or slow one SCRAPES", hard_ok, " ".join(hd))
	t("B3 a soft glance (not enough to go in) adds no blade sound (the ordinary impact covers it)", B.category("wood", "glance", 3.0, 1.0) == "" and B.category("flesh", "glance", 3.0, 1.0) == "")
	# intensity like B&S velocityRange (1, 12)
	t("B4 intensity = speed over B&S's velocityRange 1 → 12 m/s (0 at ≤1, 0.5 at 6.5, 1 at ≥12)",
		B.intensity(0.5) == 0.0 and absf(B.intensity(6.5) - 0.5) < 1e-6 and B.intensity(20.0) == 1.0)
	# never-pierce rows: stone + metal families of the WHOLE materials database
	var pierced := []; var n := 0
	for id in M.ids():
		var fam: String = M.family(id)
		if fam in ["metal", "stone", "glass", "ceramic"]:
			n += 1
			if float(P.row(id)[0]) >= 0.0: pierced.append(id)
	for k in ["stone", "metal", "marble", "glass", "ceramic", "ice", "tile"]: if float(P.row(k)[0]) >= 0.0: pierced.append(k)
	t("B5 no stone / metal / glass / ceramic material in the database (%d) can be pierced (E0 < 0)" % n, pierced.is_empty() and n > 20, str(pierced.slice(0, 8)))
	var soft_ok := true
	for k in ["wood", "leather", "flesh", "rubber", "cloth"]: soft_ok = soft_ok and float(P.row(k)[0]) > 0.0
	t("B6 wood / leather / flesh / rubber / cloth can be pierced (a finite break-in energy)", soft_ok)
	print("RESULTS %d fail" % fails)
	quit(1 if fails else 0)
