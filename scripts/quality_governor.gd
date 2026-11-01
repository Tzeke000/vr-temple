extends Node
## AUTO QUALITY (client-1031, Zeke 10-31 "client fail-safes: auto quality scaling on low FPS … with hysteresis"). Players only
## (world.gd adds it after the loading cover is off; bots/server draw nothing). Watches the main loop's frame time against the
## headset's budget (1000 / refresh Hz; desktop: 1000 / 60) and steps the cheapest-to-change knobs — never ones that
## recompile pipelines (MSAA, shadows on/off, a material feature = a hitch of its own):
##   1. Viewport.scaling_3d_scale −0.1 per step down to MIN_SCALE (Mobile renderer: bilinear; the XR render target follows)
##   2. then Viewport.mesh_lod_threshold 1 → 4 (coarser LODs), then the positional shadow atlas 4096 → 2048 (no recompile)
## DOWN when ≥ BAD_SHARE of the last WINDOW frames missed the budget by MISS_X (a headset at half rate = every frame ≈ 2×);
## UP one notch (+0.05 scale, or undo the last ladder rung) only after UP_HOLD_S with ≤ 1 % misses — never above the
## player's own Settings render scale. COOLDOWN_S between any two changes: hysteresis (no 72↔36 Hz flapping).
## Settings graphics/auto_quality (default on) turns it off. `level` 0 = full quality; tests read `log`.
const WINDOW := 90
const BAD_SHARE := 0.2
const MISS_X := 1.3
const UP_X := 1.1
const UP_HOLD_S := 5.0
const COOLDOWN_S := 2.0
const MIN_SCALE := 0.7
const STEP_DOWN := 0.1
const STEP_UP := 0.05
const LADDER := ["lod", "shadow_atlas"]          ## after the scale floor, in order

var budget_ms := 1000.0 / 60.0
var user_scale := 1.0                ## the ceiling (Settings graphics/render_scale)
var scale := 1.0
var rung := 0                        ## ladder rungs applied (0..LADDER.size())
var level := 0                       ## 0 = full; +1 per notch down
var log: Array = []                  ## [{t, what, scale, rung, miss_share}]
var _ms: Array = []
var _t := 0.0
var _last_change := -100.0
var _good_since := -1.0
var _last_us := 0
var applied_to: Viewport              ## null in unit tests (pure decisions)

func _settings() -> Node:                 # (the autoload by path: the unit test runs this script without autoloads)
	return get_tree().root.get_node("Settings")

func _ready() -> void:
	process_priority = -1000
	applied_to = get_viewport()
	user_scale = float(_settings().get_value("graphics", "render_scale"))
	scale = applied_to.scaling_3d_scale if applied_to else user_scale
	var xr := XRServer.primary_interface
	var hz := 0.0
	if xr and xr.is_initialized() and xr.has_method("get_display_refresh_rate"): hz = float(xr.get_display_refresh_rate())
	if hz <= 1.0 and applied_to and applied_to.use_xr: hz = float(_settings().get_value("graphics", "vr_hz"))
	budget_ms = 1000.0 / (hz if hz > 1.0 else 60.0)
	print("[quality] auto quality on: budget %.1f ms, render scale %.2f (floor %.2f)" % [budget_ms, scale, MIN_SCALE])

func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_us: feed((now - _last_us) / 1000.0, _d)
	_last_us = now

## one frame's wall time (ms) — the pure decision step (unit-tested without a viewport)
func feed(ms: float, dt: float) -> String:
	_t += dt
	if applied_to and not bool(_settings().get_value("graphics", "auto_quality")): return ""
	_ms.append(ms)
	if _ms.size() > WINDOW: _ms.pop_front()
	if _ms.size() < WINDOW / 3: return ""
	var miss := 0; var near := 0
	for m in _ms:
		if m > budget_ms * MISS_X: miss += 1
		if m > budget_ms * UP_X: near += 1
	var share := float(miss) / _ms.size()
	if share <= 0.01 and float(near) / _ms.size() <= 0.05:
		if _good_since < 0.0: _good_since = _t
	else: _good_since = -1.0
	if _t - _last_change < COOLDOWN_S: return ""
	if share >= BAD_SHARE: return _down(share)
	if _good_since >= 0.0 and _t - _good_since >= UP_HOLD_S and (rung > 0 or scale < user_scale - 0.001): return _up(share)
	return ""

func _down(share: float) -> String:
	var what := ""
	if scale - STEP_DOWN >= MIN_SCALE - 0.001: scale = snappedf(scale - STEP_DOWN, 0.01); what = "scale"
	elif rung < LADDER.size(): rung += 1; what = LADDER[rung - 1]
	else: return ""
	_level()
	return _changed("down " + what, share)

func _up(share: float) -> String:
	var what := ""
	if rung > 0: what = "undo " + LADDER[rung - 1]; rung -= 1
	elif scale < user_scale - 0.001: scale = minf(snappedf(scale + STEP_UP, 0.01), user_scale); what = "scale"
	else: return ""
	_level()
	return _changed("up " + what, share)

## notches below full: ladder rungs + render-scale tenths under the player's own scale
func _level() -> void:
	level = rung + int(ceil((user_scale - scale) / STEP_DOWN - 0.001))

func _changed(what: String, share: float) -> String:
	_last_change = _t; _good_since = -1.0; _ms.clear()                  # judge the new setting on its own frames
	log.append({"t": snappedf(_t, 0.01), "what": what, "scale": scale, "rung": rung, "miss_share": snappedf(share, 0.01)})
	if applied_to:
		applied_to.scaling_3d_scale = scale
		applied_to.mesh_lod_threshold = 4.0 if rung >= 1 else 1.0
		applied_to.positional_shadow_atlas_size = 2048 if rung >= 2 else 4096
		print("[quality] %s → render scale %.2f, ladder %d (%.0f %% of frames over %.1f ms)" % [what, scale, rung, share * 100.0, budget_ms * MISS_X])
	return what
