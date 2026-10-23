class_name Haptics
## A small haptic VOCABULARY (research 10-23 §2.4) — VR only, scaled by Settings ▸ Comfort ▸ Haptics:
##   grab (heavier = stronger + longer) · release · menu click · build action (fix / glue / make)
##   · climbing hold grab · the clap already lives in rig_xr. Desktop rigs ignore all of it.

static func _rig():
	var w = Net.world
	return w.player if w and w.player and w.player.has_method("haptic") else null

static func pulse(side: String, amp: float, secs: float, freq := 0.0) -> void:
	var r = _rig()
	if r: r.haptic(side, amp, secs, freq)

static func grab(side: String, kg: float) -> void:
	pulse(side, clamp(0.25 + kg / 25.0, 0.25, 1.0), clamp(0.03 + kg / 400.0, 0.03, 0.12))

static func release(side: String) -> void:
	pulse(side, 0.15, 0.025)

static func click() -> void:
	pulse("R", 0.3, 0.02)

static func build() -> void:
	pulse("R", 0.55, 0.06); pulse("L", 0.35, 0.04)
