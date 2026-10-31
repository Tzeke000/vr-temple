extends SceneTree
## NET CODES unit suite (audit L2/L3, 10-31): invite names are validated before they reach a file path or a root shell
## command; invite/join codes come from the crypto RNG over the 32-symbol no-confusion alphabet.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/net_codes_unit.gd
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _init() -> void:
	await process_frame
	var N = load("res://scripts/net.gd")
	for good in ["Bee", "Zeke", "Iris", "Miss Gonzalez", "bee_2", "A-b c_9", "x".repeat(24)]:
		t("N1 a real name passes: %s" % good, N.valid_invite_name(good))
	for bad in ["x'; touch /tmp/pwn #", "a$(id)", "a`id`", "../etc", "a/b", "bee\n", "bee\nroot", "", "   ", "x".repeat(25), "é", "a\"b", "a;b", "a\tb"]:
		t("N2 a hostile/odd name is refused: %s" % JSON.stringify(bad), not N.valid_invite_name(bad))
	var n: Node = N.new()
	var seen := {}; var ok_alpha := true; var counts := {}
	for i in 2000:
		var c: String = n._new_code()
		ok_alpha = ok_alpha and c.length() == 6 and RegEx.create_from_string("^[A-HJ-NP-Z2-9]{6}$").search(c) != null
		seen[c] = true
		for ch in c: counts[ch] = counts.get(ch, 0) + 1
	t("L1 codes are 6 symbols of the no-confusion alphabet (no 0/O/1/I)", ok_alpha)
	t("L2 2000 codes, no repeats (30 bits each)", seen.size() == 2000)
	var lo: int = counts.values().min(); var hi: int = counts.values().max()
	t("L3 every one of the 32 symbols is used, roughly evenly (12 000 draws: %d..%d, expect ~375)" % [lo, hi], counts.size() == 32 and lo > 280 and hi < 470)
	var src := FileAccess.get_file_as_string("res://scripts/net.gd")
	var body := src.substr(src.find("func _new_code"), 400)
	t("L4 _new_code draws from Crypto.generate_random_bytes (not RandomNumberGenerator)", "generate_random_bytes" in body and not "RandomNumberGenerator" in body)
	n.free()
	print("net_codes: %d fail" % fails)
	quit()
