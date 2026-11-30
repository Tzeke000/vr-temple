extends RefCounted
## RENDER DIET (perf-1105, Zeke 11-04: "kill the head-shake tearing" — 13–14 ms GPU at the temple, target ≈ 8 ms).
## Measured in the simulated headset (harness/xr/xr_renderbudget.py, RB_ATTR=1): at the temple the SUN'S SHADOW PASSES were
## 1,509 of 2,108 draws and 3.6 M of 4.5 M prims at the spawn — every caster drawn into each of 4 splits. Who casts a sun
## shadow (Zeke's rule "small props cast no shadows"):
##   · anything whose world box is under SMALL m on its longest side (cans, glasses, chess men, dice, fruit, tools …)
##   · every Label3D / Sprite3D (a shadow of text on the floor is a bug, not a look)
##   · inside a ROOFED room (avatar room, barracks, gallery): anything under ROOM_SMALL m — the roof already shades it, the
##     sun only reaches it through a door
## Never touched: players (my rig, every Remote_* avatar), skinned meshes, SHADOWS_ONLY casters (deliberate shadow proxies,
## e.g. the avatar's own head shadow), and anything a builder already set. Props registered later (spawns, respawns) go
## through `prop()` from Props.register.
##
## TEMPLE RANGES (`temple_ranges`, Zeke's "only the destination you're in at full detail", the temple's half): the stations'
## pieces with no range of their own end at NEAR_END (≤ NEAR_SIZE m) / MID_END (≤ MID_SIZE m), cross-faded over a 10 %
## margin — from Lumen's streets (120 m+ off, 60 %+ fogged) and the high vantages only the architecture is drawn.
const NEAR_SIZE := 2.0
const NEAR_END := 60.0
const MID_SIZE := 8.0
const MID_END := 120.0
const SMALL := 0.6
const ROOM_SMALL := 2.2
const ROOMS := ["AvatarRoom", "BarracksRoom", "Gallery"]

## the whole built world (world.gd, once at the end of its build) → how many casters were switched off
static func world(w: Node3D) -> int:
	var n := 0
	for ch in w.get_children():
		if _skip(w, ch): continue
		n += walk(ch, ROOM_SMALL if String(ch.name) in ROOMS else SMALL, w)
	return n

## the temple's stations (world.gd children, not Lumen / the real cities / players) → how many pieces got a range
static func temple_ranges(w: Node3D) -> int:
	var n := 0
	for ch in w.get_children():
		if _skip(w, ch) or String(ch.name) in ["City", "Destinations"]: continue
		n += _ranges(ch)
	return n

static func _ranges(n: Node) -> int:
	var c := 0
	if n is GeometryInstance3D:
		var g := n as GeometryInstance3D
		if g.visibility_range_end <= 0.0 and g.visibility_range_begin <= 0.0 and g.is_inside_tree():
			var bb: AABB = g.get_aabb()
			if bb.size != Vector3.ZERO:
				var L := (g.global_transform * bb).get_longest_axis_size()
				var e := NEAR_END if L <= NEAR_SIZE else (MID_END if L <= MID_SIZE else 0.0)
				if e > 0.0:
					g.visibility_range_end = e; g.visibility_range_end_margin = e * 0.1
					g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					c += 1
	for ch in n.get_children(): c += _ranges(ch)
	return c

## one prop (Props.register): same rule
static func prop(p: Node) -> int:
	if not (p is Node3D) or not p.is_inside_tree(): return 0
	return walk(p, SMALL, null)

static func walk(n: Node, small: float, w: Node) -> int:
	var c := 0
	if w != null and _skip(w, n): return 0
	if n is GeometryInstance3D: c += _one(n as GeometryInstance3D, small)
	for ch in n.get_children(): c += walk(ch, small, w)
	return c

static func _skip(w: Node, n: Node) -> bool:
	var pl = w.get("player") if w else null
	if pl != null and n == pl: return true
	var nm := String(n.name)
	return nm.begins_with("Remote_") or n is XROrigin3D or n is Skeleton3D

static func _one(g: GeometryInstance3D, small: float) -> int:
	if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON: return 0
	if g is Label3D or g is SpriteBase3D:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; return 1
	if g is MeshInstance3D and (g as MeshInstance3D).skin != null: return 0
	var bb: AABB = g.get_aabb()
	if bb.size == Vector3.ZERO: return 0
	var gb := g.global_transform * bb if g.is_inside_tree() else bb
	if gb.get_longest_axis_size() < small:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return 1
	return 0
