extends SceneTree
## MY VOICE TRAILS OFF instead of a hard cut when I'm hushed (Zeke 10-31: graceful stop, VR + room).
##   godot --headless --path <project> -s <harness>/unit/voice_fade_unit.gd
## Voice.faded_tail(feed, pos, n) keeps the next n samples from pos under a linear ramp to silence.
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var V = load("res://scripts/voice.gd")
	var feed := PackedFloat32Array(); feed.resize(48000)
	for i in feed.size(): feed[i] = 0.5
	var tail: PackedFloat32Array = V.faded_tail(feed, 1000, 19200)     # 400 ms at 48 kHz
	t("F1 the fade keeps exactly fade_ms of what was still to play", tail.size() == 19200, "%d" % tail.size())
	t("F2 it starts at (almost) full level — no click down", absf(tail[0] - 0.5) < 0.001, "%.4f" % tail[0])
	t("F3 it ends in silence", absf(tail[tail.size() - 1]) < 1e-6, "%.6f" % tail[tail.size() - 1])
	var mono := true
	for k in range(1, tail.size()): if absf(tail[k]) > absf(tail[k - 1]) + 1e-7: mono = false
	t("F4 it only ever gets quieter", mono)
	t("F5 half way = half level (linear)", absf(tail[9599] - 0.25) < 0.001, "%.4f" % tail[9599])
	var short: PackedFloat32Array = V.faded_tail(feed, 47900, 19200)
	t("F6 less left than the fade: just what's left, still ending silent", short.size() == 100 and absf(short[99]) < 1e-6, "%d" % short.size())
	var none: PackedFloat32Array = V.faded_tail(feed, 48000, 19200)
	t("F7 nothing left: nothing to play", none.size() == 0)
	t("F8 the original feed is untouched (slice, not in place)", absf(feed[1000] - 0.5) < 1e-6)
	print("voice_fade_unit: %d fail" % fails)
	quit(1 if fails else 0)
