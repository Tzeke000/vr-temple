extends Node
## SHADOWS (shadows-1110, Zeke 11-10: "we should definitely have a choice for shadows in the settings. That way it could help
## the graphics"). Settings ▸ Graphics ▸ Shadows = graphics/shadows: off | low | medium | high, LIVE (no restart). It drives
## the sun's + moon's shadow maps (world.gd _shadow_setup: 2 splits) and WHICH MID-SIZED THINGS CAST:
##   off     no sun/moon shadow at all (daynight.gd asks lights_on() every frame)
##   low     shadow map out to 30 m, a 2048 directional atlas; mid-sized casters only within 8 m of the camera
##   medium  (DEFAULT) out to 60 m, 4096 atlas; mid-sized casters only within 15 m (= the sharp first split, 0.25 × 60 m)
##   high    out to 60 m, 4096 atlas; every caster at any distance (main before 11-10)
## What real VR games expose (research 11-10): a shadow-quality list that moves the directional shadow DISTANCE, the
## CASCADE count and the map RESOLUTION, and drops small/medium objects' shadows with distance (Unity/Unreal "shadow distance
## + cascades + resolution", UE's per-object "shadow cull distance", Valve's VR advice "few cascades, short distance").
## Godot 4 has no per-object shadow distance, so the MID-CASTER CULL does it: a GeometryInstance3D whose world box is SMALL..
## MID_MAX m on its longest side (furniture, crates, stools, a car — not architecture, not small props which cast none at all
## already, render_diet.gd) has its cast_shadow switched OFF while the camera is farther than near_m (hysteresis HYST) and
## back ON when it comes near — a few hundred checks spread over frames (BATCH a frame). Why: the temple lounge's furniture
## (kitdrip2-1109, 21 m from the centre) added 5–7 SHADOW draws at temple_centre_n (156 → 161–163) for shadows that are a
## handful of pixels in the 15–60 m split. Only casters this script switched off are ever switched back on (a builder's own
## OFF / SHADOWS_ONLY proxy is never touched); players, skinned meshes and labels are skipped.
## Presets (gpu_profile.gd): low → low, medium → medium, high → medium, ultra → high.
const RenderDiet := preload("res://scripts/render_diet.gd")
const LEVELS := ["off", "low", "medium", "high"]
const DEFAULT := "medium"
const SPEC := {
	"off": {"on": false, "dist": 60.0, "atlas": 2048, "near_m": 0.0},
	"low": {"on": true, "dist": 30.0, "atlas": 2048, "near_m": 8.0},
	"medium": {"on": true, "dist": 60.0, "atlas": 4096, "near_m": 15.0},
	"high": {"on": true, "dist": 60.0, "atlas": 4096, "near_m": 0.0},     # near_m 0 = no cull
}
const MID_MAX := 5.0            ## m — the longest side of a "mid-sized" caster (a couch 2.4, the sectional 4.4, a car ~4.6)
const HYST := 1.15              ## back on inside near_m, off again only past near_m × HYST (no flicker at the edge)
const BATCH := 192              ## candidates checked a frame
const META := "_sq_culled"      ## set on a caster THIS script switched off

static var level := DEFAULT
static var _lights: Array = []          ## the shadowed directional lights (world.gd: sun + moon)
static var _cands: Array = []           ## GeometryInstance3D (mid-sized casters)
static var _inst: Node = null
var _i := 0

static func spec(l: String) -> Dictionary:
	return SPEC.get(l, SPEC[DEFAULT])

## daynight.gd: may the sun / moon cast at all?
static func lights_on() -> bool:
	return bool(spec(level).on)

## the shadow distance the level puts on a directional light (world.gd _shadow_setup calls this)
static func distance() -> float:
	return float(spec(level).dist)

## world.gd: the sun + moon (their max distance follows the level)
static func add_light(L: DirectionalLight3D) -> void:
	if not _lights.has(L): _lights.append(L)
	L.directional_shadow_max_distance = distance()

## Settings (graphics/shadows) — live
static func set_level(l: String) -> void:
	if not SPEC.has(l): l = DEFAULT
	level = l
	var s := spec(l)
	for L in _lights:
		if is_instance_valid(L):
			L.directional_shadow_max_distance = float(s.dist)
			if not s.on: L.shadow_enabled = false            # daynight.gd turns it back on (per its opacity) when on
	if DisplayServer.get_name() != "headless":
		RenderingServer.directional_shadow_atlas_set_size(int(s.atlas), true)
	if float(s.near_m) <= 0.0: _restore_all()
	print("[shadows] %s: %s, %d m, atlas %d, mid-sized casters %s" % [l, "on" if s.on else "OFF", int(s.dist), int(s.atlas),
		("within %d m" % int(s.near_m)) if float(s.near_m) > 0.0 else "everywhere"])

## is `g` a mid-sized sun-shadow caster this script may cull?
static func is_candidate(g: GeometryInstance3D) -> bool:
	if g is Label3D or g is SpriteBase3D: return false
	if g is MeshInstance3D and (g as MeshInstance3D).skin != null: return false
	if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON: return false
	var bb: AABB = g.get_aabb()
	if bb.size == Vector3.ZERO: return false
	var L := (g.global_transform * bb).get_longest_axis_size() if g.is_inside_tree() else bb.get_longest_axis_size()
	return L >= RenderDiet.SMALL and L <= MID_MAX

## a subtree's mid-sized casters (props on register; the temple's stations at the end of the world build) → how many
static func track(n: Node) -> int:
	var c := 0
	if n is GeometryInstance3D and is_candidate(n) and not _cands.has(n):
		_cands.append(n); c += 1
	for ch in n.get_children(): c += track(ch)
	return c

## the built world: the same scope as render_diet.temple_ranges + every station (not Lumen / the real cities / players)
static func track_world(w: Node) -> int:
	var c := 0
	var pl = w.get("player")
	for ch in w.get_children():
		var nm := String(ch.name)
		if ch == pl or nm.begins_with("Remote_") or ch is XROrigin3D or nm in ["City", "Destinations"]: continue
		c += track(ch)
	return c

## the cast_shadow `g` should have with the camera `d` m away (pure — the unit tests it)
static func want_on(d: float, near_m: float, now_on: bool) -> bool:
	if near_m <= 0.0: return true
	return d <= near_m * (HYST if now_on else 1.0)

static func _restore_all() -> void:
	for g in _cands:
		if is_instance_valid(g) and g.has_meta(META):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON; g.remove_meta(META)

## one candidate against the camera at `cam`
static func update_one(g: GeometryInstance3D, cam: Vector3, near_m: float) -> void:
	var culled := g.has_meta(META)
	if not culled and g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON: return   # someone else turned it off
	var d := (g.global_transform * g.get_aabb()).get_center().distance_to(cam) if g.is_inside_tree() else INF
	var on := want_on(d, near_m, not culled)
	if on and culled:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON; g.remove_meta(META)
	elif not on and not culled:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; g.set_meta(META, true)

## every candidate at once (a teleport / the probe: no stale frames)
static func update_all(cam: Vector3) -> void:
	var nm := float(spec(level).near_m)
	if nm <= 0.0: return
	for g in _cands:
		if is_instance_valid(g): update_one(g, cam, nm)

## counts for the debug panel / probe: {candidates, culled}
static func stats() -> Dictionary:
	var c := 0; var live := 0
	for g in _cands:
		if is_instance_valid(g):
			live += 1
			if g.has_meta(META): c += 1
	return {"level": level, "candidates": live, "culled": c}

func _enter_tree() -> void:
	_inst = self

func _exit_tree() -> void:
	if _inst == self: _inst = null

func _process(_d: float) -> void:
	var nm := float(spec(level).near_m)
	if nm <= 0.0 or _cands.is_empty(): return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var p := cam.global_position
	var n := mini(BATCH, _cands.size())
	for k in n:
		if _i >= _cands.size(): _i = 0
		var g = _cands[_i]
		if not is_instance_valid(g):
			_cands.remove_at(_i); continue
		update_one(g, p, nm)
		_i += 1
