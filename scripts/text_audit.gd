extends Node
## THE TEXT AUDIT, WORLD-WIDE (fix5a-1113, DK-135 + DK-114 — Zeke 11-13: words "come off of the screen", a name sign cut by an
## awning). textui_unit W3–W5 judge what a unit can build headless (the tower + the stations); this walks the WHOLE built world
## — every real city, Lumen, the temple — through Net's self test (--nettest=textfit --buildall=1), harness textfit.py:
##   X1 no bare floating text (TextBoard.check: every Label3D board()ed / mounted() / exempt())
##   X2 every mounted label's WORDS fit inside its screen / surface (TextBoard.overflow) — a board()ed label's backing is sized
##      to its words by construction (X1 checks that too)
## Prints "[textfit] PASS|FAIL …" + "[textfit] info …" (the first offenders with their path + why).
var T := {}
var info := []

func run(net, _which: String) -> void:
	var w: Node3D = net.world
	await get_tree().create_timer(1.0).timeout
	var city = w.get_node_or_null("City")
	var big = city.get("big") if city else null
	for i in 900:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big") if city else null
	var dest = w.get_node_or_null("Destinations")
	if dest:
		for id in dest.cities: dest.ensure(id)
	for i in 30: await get_tree().process_frame
	var n := 0; var bare := []; var over := []
	for l in w.find_children("*", "Label3D", true, false):
		n += 1
		var lb := l as Label3D
		if lb.text.strip_edges() == "": continue
		var why := TextBoard.check(lb)
		if why == "": continue
		var row := "%s '%s': %s" % [str(w.get_path_to(lb)).right(70), lb.text.left(28).replace("\n", " "), why]
		if why.begins_with("words overflow"): over.append(row)
		else: bare.append(row)
	for r in bare.slice(0, 20): info.append("BARE " + r)
	for r in over.slice(0, 20): info.append("OVERFLOW " + r)
	info.append("%d Label3Ds in the built world (%s)" % [n, "cities: " + ", ".join(dest.cities.keys()) if dest else "no destinations"])
	T["X1 no bare floating text in the whole world (%d)" % bare.size()] = bare.is_empty()
	T["X2 every mounted label's words fit its screen/surface, world-wide (%d overflow)" % over.size()] = over.is_empty()
	for line in info: print("[textfit] info ", line)
	for k in T: print("[textfit] %s %s" % ["PASS" if T[k] else "FAIL", k])
