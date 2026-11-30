extends AnimatableBody3D
class_name HandSkin
## ═══ HAND SKIN (proxy8e-1123, DK-8E R3 — the 8E ship blocker = PERFORMANCE) ═══
## colfit-1123 fitted every gun + mag collider to its DRAWN shape (Zeke VR 11-22: "what's visually on the gun is what you should actually
## INTERACT with") by splitting each box into up to 40 tight leaves. Right for HANDS, ruinous for the SOLVER: the real armory pile's physics
## tick went 20.6 → 31.5 ms (lag8d A1) and the pile stayed awake 4× longer (rifle8e R3), because Jolt meets every leaf against every leaf.
## Godot's layers are per BODY, not per shape ⇒ the fine set and the coarse set need two bodies:
##   · the RigidBody (the gun itself: world, other props, rays, areas, the network — EVERYTHING that isn't my hand) keeps ONE box per authored
##     box = the union of that box's split leaves (= the G3 single-box fit) + the MuzzleTip + only the Fill boxes the union doesn't already hold;
##   · this HandSkin — a kinematic, TOP-LEVEL follower — carries the fine leaves on Layers.HAND_SKIN (L27), which only HAND_MASK scans, and
##     scans nothing itself (it never touches a prop, the world, or the gun);
##   · my own collision hands are collision-EXCEPTED from every skinned rigid body (register_hand), so a hand sweep meets the skin, never the
##     coarse box (guard: harness unit/proxy8e_unit.gd S1). A hand's push on the skin lands on the gun (force_body.gd: skin_of).
## The CLASS rule for every layer swap (prop pick-up/HELD, rigid-hold RIGID_HELD, the magwell fold, XR Tools' picked_up_layer, any added
## later): the skin is solid to hands EXACTLY when its body would be — every tick, from the body's own collision_layer (follow()), so no
## swap site has to remember the skin (guard S3). Other people's hands (REMOTE_HAND) still meet the coarse body — a delayed nudge, and
## their kinematic proxies could not push a kinematic skin anyway.
## A/B: IRIS_GUN_SKIN=0 → no skin, the fine leaves stay on the rigid body (colfit-1123 behaviour). No skin when the split is off (IRIS_GUN_SPLIT=0:
## the rigid body is already coarse).
static var on := OS.get_environment("IRIS_GUN_SKIN") != "0"
static var _hands: Array = []            ## my collision hands (rig_xr) — weakly pruned
static var _bodies: Array = []           ## skinned rigid bodies — weakly pruned
static var built := 0                    ## (tests) skins built
const COARSE_FILL_GAP := 0.008           ## = firearm.FILL_GAP_M
const G3_EXTRA_PAD := 0.002              ## firearm.FIT_PAD_M − LEAF_PAD_M
var body: RigidBody3D
var _last := Transform3D()
var _tags := {}                          ## tag → [CollisionShape3D] added after the build (a seated mag's fine boxes)


## a hand (my own collision hand) never meets a skinned body's coarse box — only its skin
static func register_hand(h: PhysicsBody3D) -> void:
	if h == null or _hands.has(h): return
	_hands.append(h)
	for b in _live(_bodies): (b as PhysicsBody3D).add_collision_exception_with(h)

## my hands never meet `b` (a COARSE body whose fitted skin is elsewhere: a skinned gun, a person's standing capsule — hf9npc-1129 9HF-2:
## the 0.25 m capsule stopped a hand ~20 cm in front of every face; the fitted avatar segments are what hands meet)
static func coarse(b: PhysicsBody3D) -> void:
	_bodies.append(b)
	for h in _live(_hands): b.add_collision_exception_with(h)

static func is_hand(h) -> bool:
	return h != null and _hands.has(h)

static func _live(a: Array) -> Array:
	var out: Array = []
	for o in a:
		if is_instance_valid(o): out.append(o)
	a.assign(out)
	return out

## the colliders a HAND meets on `b` (its skin's shapes if skinned, else its own direct shapes) — grab_dist, colfit_unit's K-family
static func hand_shapes(b: Node) -> Array:
	var src: Node = b
	var s = b.get("hand_skin")
	if s != null and is_instance_valid(s): src = s
	var out: Array = []
	for c in src.get_children():
		if c is CollisionShape3D and not (c as CollisionShape3D).disabled and (c as CollisionShape3D).shape != null: out.append(c)
	return out

## split `b`'s fine colliders onto a new skin and coarsen `b` itself. Call AFTER all of b's colliders are built (fit + fill + muzzle tip).
static func build(b: RigidBody3D) -> HandSkin:
	if not on or b == null: return null
	var FA = load("res://scripts/firearm.gd")
	if not FA.split_on: return null
	var fine: Array = []
	for c in b.get_children():
		if c is CollisionShape3D and not (c as CollisionShape3D).disabled and (c as CollisionShape3D).shape != null: fine.append(c)
	if fine.is_empty(): return null
	var s := HandSkin.new(); s.name = "HandSkin"; s.body = b
	s.top_level = true; s.sync_to_physics = false
	s.collision_layer = skin_layer_for(b.collision_layer); s.collision_mask = 0
	s.process_priority = -100            # placed before any hand moves this tick (rig self segments use the same slot)
	s.process_physics_priority = -100
	s.set_meta("skin_of", b)
	for c in fine:
		var cs := CollisionShape3D.new(); cs.name = c.name; cs.shape = (c as CollisionShape3D).shape; cs.transform = (c as CollisionShape3D).transform
		s.add_child(cs)                  # off-tree: one compound build when the skin enters (godot-engine-pitfalls §15)
	coarsen(b)
	b.add_child(s)
	s.global_transform = b.global_transform; s._last = b.global_transform
	b.set("hand_skin", s)
	coarse(b)
	built += 1
	return s

## ONE box per authored box (the union of its split leaves, in its own frame) + drop the Fill boxes that union already holds
static func coarsen(b: Node3D) -> void:
	if b.get("g3_rows") is Array and not (b.get("g3_rows") as Array).is_empty():
		_coarsen_g3(b); return
	var groups := {}                     # base box → [its extra split leaves] (firearm.fit_colliders tags each leaf "leaf_of")
	for c in b.get_children():
		if not (c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D and c.has_meta("leaf_of")): continue
		var bc = c.get_meta("leaf_of")
		if not (bc is CollisionShape3D) or not is_instance_valid(bc) or (bc as Node).get_parent() != b: continue
		if not (bc as CollisionShape3D).transform.basis.is_equal_approx((c as CollisionShape3D).transform.basis): continue
		if not groups.has(bc): groups[bc] = []
		groups[bc].append(c)
	var coarse: Array = []               # [CollisionShape3D, inverse transform, half extents] to test fills against
	for bc0 in groups:
		var bc := bc0 as CollisionShape3D
		var bas: Basis = bc.transform.basis
		var inv := bas.inverse()
		var bb := _leaf_aabb(bc, inv)
		for ec in groups[bc0]: bb = bb.merge(_leaf_aabb(ec, inv))
		for ec in groups[bc0]:
			b.remove_child(ec); (ec as Node).free()
		bb = bb.grow(G3_EXTRA_PAD)        # leaves are padded LEAF_PAD_M (1 mm), the G3 box FIT_PAD_M (3 mm): the split-off build's exact box
		var bx := BoxShape3D.new(); bx.size = bb.size; bx.margin = (bc.shape as BoxShape3D).margin
		bc.shape = bx; bc.transform = Transform3D(bas, bas * bb.get_center())
	for c in b.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D and not str(c.name).begins_with("Fill"):
			coarse.append([(c as CollisionShape3D).transform.affine_inverse(), ((c as CollisionShape3D).shape as BoxShape3D).size * 0.5 + Vector3.ONE * 0.001])
	for c in b.get_children():
		if not (c is CollisionShape3D and str(c.name).begins_with("Fill") and (c as CollisionShape3D).shape is BoxShape3D): continue
		var fc := c as CollisionShape3D; var fh: Vector3 = (fc.shape as BoxShape3D).size * 0.5
		for r in coarse:                 # a Fill box wholly inside a coarse box adds nothing for the SOLVER (the hand still meets it on the skin);
			# …nor one whose CENTRE is within the fill gap of it: the split-off (G3) build never makes those (its fill skips samples within
			# FILL_GAP_M of a box), and they straddle the union's faces — a bumpy contact surface that kept the pile awake (lag8d A2)
			var lc: Vector3 = (r[0] as Transform3D) * fc.transform.origin; var hg: Vector3 = (r[1] as Vector3) + Vector3.ONE * COARSE_FILL_GAP
			if absf(lc.x) <= hg.x and absf(lc.y) <= hg.y and absf(lc.z) <= hg.z:
				b.remove_child(fc); fc.free(); break
			var inside := true
			for q in 8:
				var corner := Vector3(fh.x if q & 1 else -fh.x, fh.y if q & 2 else -fh.y, fh.z if q & 4 else -fh.z)
				var l: Vector3 = (r[0] as Transform3D) * (fc.transform * corner)
				var he: Vector3 = r[1]
				if absf(l.x) > he.x or absf(l.y) > he.y or absf(l.z) > he.z: inside = false; break
			if inside:
				b.remove_child(fc); fc.free(); break

## a firearm: EXACTLY the split-off (G3) build — its G3 boxes (firearm._g3_fit), the G3 fill against them, the muzzle-tip rule re-decided
static func _coarsen_g3(b: Node3D) -> void:
	for c in b.get_children():
		if c is CollisionShape3D and (c.has_meta("leaf_of") or str(c.name).begins_with("Fill") or str(c.name) == "MuzzleTip"):
			b.remove_child(c); c.free()
	for r in b.get("g3_rows"):
		var c = r[0]
		if not is_instance_valid(c) or not (c is CollisionShape3D): continue
		var bx := BoxShape3D.new(); bx.size = r[1]; bx.margin = ((c as CollisionShape3D).shape as BoxShape3D).margin if (c as CollisionShape3D).shape is BoxShape3D else 0.04
		(c as CollisionShape3D).shape = bx; (c as CollisionShape3D).position = r[2]
	var i := 0
	for r in b.coarse_fill_rows():
		var cs := CollisionShape3D.new(); cs.name = "Fill%d" % i; i += 1
		var fb := BoxShape3D.new(); fb.size = r[0]; fb.margin = 0.002; cs.shape = fb; cs.position = r[1]
		b.add_child(cs)
	if b.has_method("_muzzle_tip_collider"): b._muzzle_tip_collider()

static func _leaf_aabb(c: CollisionShape3D, inv: Basis) -> AABB:
	var h: Vector3 = (c.shape as BoxShape3D).size * 0.5
	var lb: Basis = inv * c.transform.basis                         # identity for a leaf of the same box (kept general)
	var ctr: Vector3 = inv * c.transform.origin
	var e := Vector3(absf(lb.x.x) * h.x + absf(lb.y.x) * h.y + absf(lb.z.x) * h.z,
		absf(lb.x.y) * h.x + absf(lb.y.y) * h.y + absf(lb.z.y) * h.z,
		absf(lb.x.z) * h.x + absf(lb.y.z) * h.y + absf(lb.z.z) * h.z)
	return AABB(ctr - e, e * 2.0)

## extra fine shapes riding on the skin under a tag (a seated mag's leaves, in the BODY's frame); [] removes the tag
func set_tag(tag: String, rows: Array) -> void:
	for c in _tags.get(tag, []):
		if is_instance_valid(c): remove_child(c); (c as Node).queue_free()
	_tags.erase(tag)
	if rows.is_empty(): return
	var made: Array = []
	for r in rows:
		var cs := CollisionShape3D.new(); cs.name = "%s_%d" % [tag, made.size()]; cs.shape = r[0]; cs.transform = r[1]
		add_child(cs); made.append(cs)
	_tags[tag] = made

func _physics_process(_d: float) -> void:
	follow()

## a skin exists for HANDS only: with none of my hands within NEAR_M of its gun (always on the dedicated server, and for every gun across the
## world) it PARKS — off every layer, not moved — so a pile of guns nobody is touching costs nothing extra (lag8d A2). It wakes onto its gun
## in the tick a hand comes near, before any hand moves (process priority −100). Hands move ≤ 0.2 m a tick (15 m/s cap at 72 Hz).
const NEAR_M := 2.0
static var always := OS.get_environment("IRIS_SKIN_ALWAYS") == "1"   ## A/B + perf: every skin follows as if a hand stood at its gun
var parked := false
## carry the skin onto the body + mirror its hand-solidity (the CLASS rule for every layer swap)
func follow() -> void:
	if not is_instance_valid(body): return
	var t := body.global_transform
	if not always and not _near_hand(t.origin):
		if not parked: parked = true; collision_layer = 0
		return
	if parked or not t.is_equal_approx(_last):
		global_transform = t; _last = t
	parked = false
	var want := skin_layer_for(body.collision_layer)
	if collision_layer != want: collision_layer = want

static func _near_hand(p: Vector3) -> bool:
	for h in _hands:
		if is_instance_valid(h) and (h as Node3D).is_inside_tree() and (h as Node3D).global_position.distance_squared_to(p) < NEAR_M * NEAR_M: return true
	return false

const _SKINS := Layers.HAND_SKIN | Layers.HAND_SKIN_HELD
## the skin's layer for a body on `layer`: solid to exactly the hand masks that would meet the body — a bit a HOLDING hand drops (HELD, MY_HANDS:
## Layers.HOLD_DROP) ⇒ HAND_SKIN_HELD (dropped with them), any other hand-scanned bit (PROPS …) ⇒ HAND_SKIN, none (RIGID_HELD, the magwell
## fold, 0) ⇒ 0. Guard: harness unit/proxy8e_unit.gd S3 (every layer bit × empty / holding hand).
static func skin_layer_for(layer: int) -> int:
	var out := 0
	if layer & Layers.HOLD_DROP & ~_SKINS: out |= Layers.HAND_SKIN_HELD
	if layer & Layers.HAND_MASK & ~Layers.HOLD_DROP & ~_SKINS: out |= Layers.HAND_SKIN
	return out
