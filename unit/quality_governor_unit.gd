extends SceneTree
## AUTO QUALITY unit suite (client-1031, scripts/quality_governor.gd — pure decisions, no viewport).
##   godot --headless --path <project> -s <harness>/unit/quality_governor_unit.gd
## Frame times are fed at a 72 Hz headset's budget (13.9 ms); dt = the frame time itself (a late frame = less fps).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func gov() -> Node:
	var g := Node.new(); g.set_script(load("res://scripts/quality_governor.gd"))
	g.budget_ms = 1000.0 / 72.0; g.user_scale = 1.0; g.scale = 1.0
	return g

## feed `secs` of frames: f(i) → ms
func run(g: Node, secs: float, f: Callable) -> void:
	var t_ := 0.0; var i := 0
	while t_ < secs:
		var ms: float = f.call(i); g.feed(ms, ms / 1000.0); t_ += ms / 1000.0; i += 1

func _init() -> void:
	var B := 1000.0 / 72.0
	var g := gov()
	run(g, 20.0, func(_i): return B)
	t("G1 on budget for 20 s: nothing changes", g.log.is_empty() and g.scale == 1.0)
	g = gov()
	run(g, 20.0, func(i): return 100.0 if i % 72 == 0 else B)
	t("G2 one 100 ms hitch a second (1.4 % of frames): no change — a hitch isn't low fps", g.log.is_empty(), str(g.log))
	g = gov()
	run(g, 20.0, func(_i): return B * 1.2)
	t("G3 dead band: every frame 1.2× budget (between up 1.1× and down 1.3×): no change either way", g.log.is_empty(), str(g.log))
	g = gov()
	run(g, 3.0, func(_i): return B * 2.0)
	var first: Dictionary = g.log[0] if not g.log.is_empty() else {}
	t("G4 a headset at half rate (2× budget): first step down within 1.5 s, −0.1 render scale",
		not first.is_empty() and first.t <= 1.5 and is_equal_approx(first.scale, 0.9), str(first))
	run(g, 30.0, func(_i): return B * 2.0)
	var gaps := true
	for k in range(1, g.log.size()): gaps = gaps and g.log[k].t - g.log[k - 1].t >= g.COOLDOWN_S - 0.05
	t("G5 …keeps stepping, never faster than the 2 s cooldown (hysteresis)", gaps and g.log.size() >= 3, str(g.log.map(func(e): return [e.t, e.what])))
	t("G6 …render scale floors at 0.7, then the ladder: coarser LODs, then the smaller shadow atlas — and stops",
		is_equal_approx(g.scale, 0.7) and g.rung == 2 and g.log.size() == 5, "scale %.2f rung %d steps %d" % [g.scale, g.rung, g.log.size()])
	var n: int = g.log.size()
	run(g, 4.0, func(_i): return B * 0.9)
	t("G7 recovery waits: < 5 s of good frames changes nothing", g.log.size() == n)
	run(g, 60.0, func(_i): return B * 0.9)
	var ups: Array = g.log.slice(n)
	t("G8 then it climbs back one notch at a time (ladder undone first, then +0.05 scale) to full, never above the player's 1.0",
		g.rung == 0 and is_equal_approx(g.scale, 1.0) and g.level == 0 and ups.size() >= 8 and ups[0].what == "up undo shadow_atlas",
		"%s" % [ups.map(func(e): return [e.what, e.scale])])
	g = gov(); g.user_scale = 0.8; g.scale = 0.8
	run(g, 3.0, func(_i): return B * 2.0)
	run(g, 60.0, func(_i): return B * 0.5)
	t("G9 a player's own lower render scale (0.8) is the ceiling it climbs back to", is_equal_approx(g.scale, 0.8), "%.2f" % g.scale)
	print("quality_governor_unit: %d fail(s)" % fails)
	quit(1 if fails else 0)
