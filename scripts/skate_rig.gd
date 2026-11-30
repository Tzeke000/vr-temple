extends RefCounted
## SKATING — THE SHARED RIG PIECES (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D). Spec profiles/vr_temple/specs/desktop_8f_2026-11-22.md
## §8 row D2 ("extract the … skate rig maths from power_web_vr.gd into pure shared helpers that BOTH rigs call"). The skater itself
## is already shared (skate.gd: skater_catch / skater_step / try_land …); these are the rig-side WORLD checks that lived inline in
## power_web_vr._water_skate, moved here VERBATIM (same queries, same order ⇒ the VR rig behaves bit-identically) so the desktop
## rig (desk_water.gd through player_flat) skates by the same rules: what blocks a skater, how a falling skater lands on a trail,
## what counts as "below ground".

const Skate := preload("res://scripts/skate.gd")
const IceSkateNode := preload("res://scripts/ice_skate.gd")

## (7A + bugs8d-1121 DK-D8-53) what is in the way of a skater riding from `feet` to `target` on ice whose up is `n`: a chest-height
## ray along the step (never the ice), then the BODY swept (capsule of radius rr, ice up) — {} = clear, else the hit. A hit stops
## the skater only when IceSkate.blocks_skater(hit.collider) (the caller checks: the server's G-WORLD uses the same filter).
static func block_hit(space: PhysicsDirectSpaceState3D, feet: Vector3, target: Vector3, n: Vector3, rr: float, self_rid: RID) -> Dictionary:
	var up_c: Vector3 = n * 0.9
	var q := PhysicsRayQueryParameters3D.create(feet + up_c, target + up_c + ((target - feet).normalized() * 0.3 if target != feet else Vector3.ZERO), IceSkateNode.GUARD_MASK)
	q.exclude = [self_rid]
	var hit := space.intersect_ray(q)
	if hit.is_empty() or not IceSkateNode.blocks_skater(hit.collider):
		var sw: Dictionary = IceSkateNode.body_sweep(space, feet, target, n, rr, [self_rid])
		if not sw.is_empty(): hit = sw
	return hit

## a FALLING skater at `pos` moving `vel`: land on any trail within 3 m (mine or anyone's) ⇒ the skater rides it (a new chain of
## mine starts past its end). → the landed chain's key, "" = no landing.
static func land_on_trails(sk: Dictionary, sn, pos: Vector3, vel: Vector3, delta: float, loops: bool) -> String:
	for c in sn.chains_near(pos, 3.0):
		var l: Dictionary = Skate.try_land(c.nodes, pos, vel, delta)
		if l.is_empty(): continue
		var nodes: Array = (c.nodes as Array).duplicate()
		sk.nodes = nodes
		var last: Dictionary = nodes.back()
		sk.ht = last.t; sk.hu = Skate.upright(last.t) if not loops else (last.n as Vector3); sk.b = 0.0
		Skate.skater_land(sk, l)
		sn.new_chain(); sk.chain_base = nodes.size() - 1    # forward past its end lays MY new chain
		return str(c.key)
	return ""

## (7A §5 ★ NEVER BELOW GROUND) the feet would end INSIDE a surface: ground g found above the target (within 0.6 m — a real
## overhead ceiling is not "ground") ⇒ the trail went under it
static func below_surface(g: float, target: Vector3) -> bool:
	if is_nan(g): return false
	return g > target.y + 0.03 and g < target.y + 0.6
