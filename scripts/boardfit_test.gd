extends Node
## WORDS INSIDE THEIR HOLOGRAM BOARD — THE WHOLE BUILT WORLD (kiosktext-1114, list: none) — harness boardfit.py runs
## `--nettest=boardfit` (offline, headless, the whole world built). The earth temple's kiosk words ran under their boards'
## glowing frames and read as off the board. Why they escaped every text check: DK-135 (main: TextBoard.overflow/fit + the
## world-wide --nettest=textfit X2) judges MOUNTED labels and takes a board()ed label's backing as "sized to its words by
## construction" — the construction ignored the frame (and, before earthE6, the LEFT anchor); textui W3 builds only a list of
## stations. Once this lands next to DK-135, textfit X1 (TextBoard.check, every city) carries the same board rule; this test
## is the branch's own world-wide proof:
##   TF1 the world is fully built and has its world text (≥ 150 Label3Ds, the earth temple's 17 kiosk boards among them)
##   TF2 EVERY Label3D in the tree passes TextBoard.check(): on a board (the words — glyphs + outline — INSIDE the board's
##       clear inner rect, the board ≥ the text, drawn), mounted on a real surface, or a justified exempt; none bare
## Not covered: labels made later at runtime (displays that change text are refit()-guarded by check()'s size test; city
## districts built only on approach are built here only if the world builds them at boot).
var net
var T := {}
var info := []

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	if w.has_method("until_fully_built"): await w.until_fully_built(150.0)
	for i in 30: await get_tree().process_frame
	var labels: Array = get_tree().root.find_children("*", "Label3D", true, false)
	var kiosks := 0
	var et = w.get_node_or_null("EarthTemple")
	if et != null: for st in et.stations: if st.get("board") is Label3D: kiosks += 1
	T["TF1 the world is built: %d Label3Ds, %d earth-temple kiosk boards" % [labels.size(), kiosks]] = labels.size() >= 150 and kiosks >= 17
	var bad: Array = TextBoard.audit(get_tree().root)
	var boarded := 0; var mounted := 0; var exempt := 0
	for l in labels:
		if l.has_meta("text_board"): boarded += 1
		elif l.has_meta("text_surface"): mounted += 1
		elif l.has_meta("text_exempt"): exempt += 1
	info.append("labels: %d on boards, %d mounted, %d exempt" % [boarded, mounted, exempt])
	for b in bad.slice(0, 12): info.append("TF2 %s '%s': %s" % [b.path, str(b.text).c_escape(), b.why])
	T["TF2 every Label3D passes TextBoard.check (words inside their board's frame / on a surface / exempt): %d bad" % bad.size()] = bad.is_empty()
	_done()

func _done() -> void:
	for l in info: print("[boardfit] info ", l)
	for k in T: print("[boardfit] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[boardfit] DONE")
	get_tree().quit()
