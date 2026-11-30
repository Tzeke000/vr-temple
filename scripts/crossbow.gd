extends "res://scripts/prop.gd"
## THE CROSSBOW (xb7a-1116, list 7A — gn7a left it off the racks: "a working crossbow needs cocking, a real arrow on the rail and the
## bow's flight"). A real prop like the bow, NOT a firearm.gd gun (no cartridge, no magazine, no server mech): it shoots the BOW'S
## arrows through the BOW'S flight (ShootingRange.fire_arrow → arrow.gd, the B&S-style rigid arrow that sticks and is picked up again
## as the same arrow_item — research/bas_bow_rea_2026-11-15.md).
##  · COCK: hold it by the stock (the trigger hand); the FREE hand grips the STRING where it crosses the rail (a white dot shows there)
##    and pulls it back along the rail. At the NUT (LATCH_Z, 11.4 cm of pull) it CLICKS and stays: cocked. Let go before the nut ⇒ the
##    string slaps back. Buzz every cm, a hard click at the latch.
##  · LOAD: once cocked, bring an ARROW (held by its NOCK grip, like nocking the bow) with its nock to the string at the nut ⇒ it clicks
##    onto the rail; the real arrow is stashed exactly as the bow stashes it (arrow_item.stash_nocked). Only arrow_items load (B&S: only
##    the item that fits the slot). Uncocked: refused (you can't lay an arrow on a slack string — nock_refused counts it).
##  · LOOSE: the TRIGGER (the trigger hand's trigger only — the support hand's trigger does nothing) drops the nut: the string flies home
##    and the arrow leaves along the rail at V_LOOSE. Cocked + empty = a dry loose (twang, no arrow). Uncocked = a dead trigger.
##  · Desktop: click = cock + lay a bolt (no arrow item: like the bow's desktop shot), click again = loose where you look.
## Frame = the Gun class's (firearm.gd): muzzle −Z, up +Y, right +X, metres, origin = the trigger hand's grip on the stock
## (tools/gn7a_guns/cuts.json "crossbow", measured on the cut: props/crossbow).

const MODEL := "res://props/crossbow/crossbow.glb"
const ARROW_MODEL := "res://props/arrow/arrow.glb"
const ARROW_LEN := 0.78                ## arrow_item.LEN (the nock end at the string, the tip ahead)
## (lb7a-1116) the rail takes a BOLT (arrow_item.as_bolt, 0.38 m — the crossbow's own, in its bin) or an ARROW (0.78 m, overhangs)
const BOLT_MODEL := "res://props/bolt/bolt.glb"
const BOLT_LEN := 0.38
const BOLT_LIFT := 0.0025              ## the bolt rides this much higher on the rail than the arrow: its nock (r 8 mm) clears the stock top 0.0565
static func item_len(it) -> float:
	if it != null and is_instance_valid(it) and it.get("length") != null: return float(it.get("length"))
	return BOLT_LEN                        # (desktop: the virtual load is a bolt)
## measured on the cut (cut.py PART/PIVOT + the prep pieces; pre-origin z − 0.12): the string's ends at the prod tips' nocks, the string
## at rest where it crosses the rail, the nut's front face (where a cocked string sits), the rail's top (stock top 0.0565 + shaft r 5 mm)
const TIP_L := Vector3(-0.462, 0.052, -0.222)
const TIP_R := Vector3(0.462, 0.052, -0.222)
const REST_Z := -0.222
const LATCH_Z := -0.108
const DRAW_MAX := LATCH_Z - REST_Z     ## 0.114 m: the power stroke (a medieval hand-spanned crossbow's ~10–15 cm)
const STRING_Y := 0.058
const RAIL_Y := 0.062
const LATCH_SLACK := 0.008             ## the string within this of the nut latches (the hand doesn't have to hit it to the mm)
const DRAW_R := 0.10                   ## a free palm this close to the string's middle grips it (the bow's DRAW_R 0.14; the support grip
                                       ## is 0.14 off the rest string, so a hand going for it is never taken as cocking — guard XB1)
const NOCK_ZONE_M := 0.07              ## an arrow's nock this close to the cocked string's middle (at the nut) loads it (bow NOCK_ZONE_M)
const NOCK_COS := 0.7                  ## …and its tip within ~45° of the rail (the bow has no angle gate — a crossbow's rail does: B&S slot)
## THE SHOT (research/bow_real_physics_2026-10-26.md, the bow's own model: v = √(2·h·E / (m + m̃))): a hand-spanned crossbow stores
## E_FULL at the latch (≈ 700 N mean over the 11.4 cm stroke, a ~150 lb prod), gives back H, m̃ = prod + string virtual mass
## ⇒ ≈ 57 m/s with our 30 g arrow (the bow: ~52 m/s at full draw); under the server's 65 m/s arrow cap (shooting_range._arrow_up).
const E_FULL := 80.0
const H := 0.85
const VMASS := 0.012
const TRIG_DEG := -12.0                ## the tickler squeezed up toward the stock (about its front pivot)
const NUT_DEG := 35.0                  ## the nut rolled forward = open (released)
## authored grips (prop.gd grip_only): the TRIGGER hand round the stock over the tickler (the origin), a SUPPORT hand under the stock
## behind the prod (second hand only), the STRING (a small handle, only while not cocked + another hand holds me: try_draw takes it)
const GRIPS := [{"at": Vector3(0, 0.0, 0.0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.6, -0.8), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
	{"at": Vector3(0, -0.03, -0.33), "curl": Vector2(0.85, 0.8), "axis": Vector3.FORWARD, "reach": 0.12, "second_only": true, "pose": "rifle_fore"}]
## colliders (5 prims, fitted to the cut's stock profile — tools/xb7a: bottom −0.031 → +0.005 from the prod back to the butt, top 0.05 →
## 0.04): the FRONT stock + stirrup (box), the TAPERING rear stock (a capsule whose underside follows the stock's — on the rack peg it
## must not sink into the peg: guard XH1c), the prod as two capsules (centre → each tip), the tickler hanging under the stock (box)
const PRIMS := [{"box": Vector3(0.06, 0.087, 0.474), "at": Vector3(0, 0.0125, -0.287)},
	{"cap": [Vector3(0, 0.016, -0.05), Vector3(0, 0.026, 0.27)], "r": 0.017},
	{"cap": [Vector3(0, 0.03, -0.36), Vector3(-0.47, 0.05, -0.215)], "r": 0.02},
	{"cap": [Vector3(0, 0.03, -0.36), Vector3(0.47, 0.05, -0.215)], "r": 0.02},
	{"box": Vector3(0.03, 0.05, 0.17), "at": Vector3(0, -0.04, -0.004)}]
## the lowest point of my colliders over local z ∈ [z0, z1] near the centre line (tests: the rack peg must sit under it)
static func prims_bottom(z0: float, z1: float) -> float:
	var lo := INF
	for k in 41:
		var z := lerpf(z0, z1, k / 40.0)
		for pr in PRIMS:
			if pr.has("box"):
				var c: Vector3 = pr.at; var h: Vector3 = (pr.box as Vector3) * 0.5
				if z >= c.z - h.z and z <= c.z + h.z: lo = minf(lo, c.y - h.y)
			else:
				var a: Vector3 = pr.cap[0]; var b: Vector3 = pr.cap[1]; var r: float = pr.r
				if absf(a.x) > 0.01 or absf(b.x) > 0.01: continue          # (the prod capsules are out to the sides)
				var t := clampf((z - a.z) / (b.z - a.z), 0.0, 1.0)
				var q := a.lerp(b, t)
				if absf(q.z - z) <= r: lo = minf(lo, q.y - sqrt(maxf(r * r - (q.z - z) * (q.z - z), 0.0)))
	return lo

var cocked := false                    ## the string is on the nut
var loaded := false                    ## an arrow is on the rail (only ever while cocked)
var _item: Node = null                 ## the real arrow_item on the rail (stashed in its home slot until it flies)
var _virtual := false                  ## (desktop) a bolt with no arrow item
var cocking_hand: Node3D = null        ## the palm on the string (VR), pulling it toward the nut
var pull := 0.0                        ## 0 … DRAW_MAX: how far the string is back
var held_by_test := false              ## (headless tests stand in for a hand)
var nock_refused := 0                  ## (tests) arrows offered while not cocked / off the rail line
var shots := []                        ## (tests) {v, dry, item}
var trigger_pulls := 0                 ## (tests)
var _last_cm := 0
var _trig_t := 0.0
var _segs: Array = []
var _string: Node3D
var _nocked: Node3D                    ## the arrow on the rail (a look-only copy; the real one is stashed)
var _rail_cols := {}                   ## (gfenergy-1124) name → the CollisionShape3D of the loaded arrow / bolt (enabled only while loaded)
var _trigger: Node3D
var _trigger_rest := Basis()
var _nut: Node3D
var _nut_rest := Basis()
static var _seg_mesh: CylinderMesh
const STRING_R := 0.0018

func _init() -> void:
	material_name = "wood"
	model_path = MODEL; mass_kg = 3.2
	set("mass_why", "a medieval hand-spanned crossbow, wood stock + steel prod: ~3–4 kg")
	model_collider = "prims"; model_prims = PRIMS

func _ready() -> void:
	super._ready()
	grips = GRIPS.duplicate(true)
	grip_only = true
	second_hand_grab = SecondHandGrab.SECOND
	# (xbow9hf-1128, 9HF-28, Zeke VR 11-28 "the crossbow feels heavy / laggy") two hands held it with prop.gd's B&S SUPPORT SPRING (for
	# blades, planks, crates): a support hand 2 cm off its grip ⇒ full strain rumble standing still, 3–5 cm hold gap, 5 cm / 8° swing lag
	# that never settled. It is gun-shaped (trigger hand + fore support): the guns' BONELAB two-hand hold (the second hand aims) — then
	# strain 0, gap 3 mm, 14 mm / 3.5°, the same as the 3.4 kg rifle. Guard: harness unit/guns9d_unit.gd W1/W2.
	own_two_hand = true
	add_to_group("crossbow")
	set_meta("weapon", true); set_meta("blunt", "gun")
	_trigger = find_child("Trigger", true, false) as Node3D
	if _trigger: _trigger_rest = _trigger.basis
	_nut = find_child("Nut", true, false) as Node3D
	if _nut: _nut_rest = _nut.basis
	var sm := StandardMaterial3D.new(); sm.albedo_color = Color(0.55, 0.42, 0.28); sm.roughness = 0.9
	if _seg_mesh == null:
		_seg_mesh = CylinderMesh.new(); _seg_mesh.top_radius = STRING_R; _seg_mesh.bottom_radius = STRING_R; _seg_mesh.height = 1.0
		_seg_mesh.radial_segments = 4; _seg_mesh.rings = 1; _seg_mesh.cap_top = false; _seg_mesh.cap_bottom = false
	_string = Node3D.new(); _string.name = "String"; add_child(_string)
	for k in 2:
		var seg := MeshInstance3D.new(); seg.mesh = _seg_mesh; seg.material_override = sm; seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_string.add_child(seg); _segs.append(seg)
	_nocked = Node3D.new(); _nocked.name = "RailArrow"; add_child(_nocked); _nocked.visible = false
	for spec in [[ARROW_MODEL, ARROW_LEN, "Arrow"], [BOLT_MODEL, BOLT_LEN, "Bolt"]]:   # (lb7a) both looks; _show picks the loaded one
		var shaft: Node3D = load(str(spec[0])).instantiate()               # nock +Y, tip −Y ⇒ turned so the tip runs −Z
		shaft.name = str(spec[2])
		shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, BOLT_LIFT if spec[2] == "Bolt" else 0.0, -float(spec[1]) * 0.5)
		for c in shaft.find_children("COL_*", "MeshInstance3D", true, false): c.queue_free()
		_nocked.add_child(shaft); Solid.decor(shaft)
	_nocked.transform = Transform3D(Basis(), Vector3(0, RAIL_Y, LATCH_Z))
	# (gfenergy-1124, DK-GF-12 rest — Zeke VR 11-23 22:49 "arrows + bolts pass THROUGH", WHAT YOU SEE IS WHAT IT IS) the arrow/bolt on the
	# rail is a look-only copy (the real item is stashed in its bin), so it had NO collider: an arrow, a bolt or a sword went straight
	# through a loaded bolt. The crossbow now carries the loaded item's shaft as its OWN capsule, enabled exactly while loaded (the
	# holder's hands are excepted from the held crossbow already; it switches off before the flight leaves the rail)
	for spec in [[ARROW_LEN, 0.005, 0.0, "RailArrowCol"], [BOLT_LEN, 0.0065, BOLT_LIFT, "RailBoltCol"]]:
		var cs := CollisionShape3D.new(); cs.name = str(spec[3]); var cap := CapsuleShape3D.new()
		cap.radius = float(spec[1]); cap.height = float(spec[0]) - 0.02; cs.shape = cap
		cs.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3(0, RAIL_Y + float(spec[2]), LATCH_Z - float(spec[0]) * 0.5))
		cs.disabled = true; cs.set_meta("rail_item", true); add_child(cs); _rail_cols[str(spec[3])] = cs
	Solid.decor(_string)
	_show()

## ── pure geometry (tests) ───────────────────────────────────────────────────────────────────────────────────────────────────
static func string_mid(p: float) -> Vector3: return Vector3(0, STRING_Y, REST_Z + clampf(p, 0.0, DRAW_MAX))
## the pull a hand at local point `l` makes: how far back of the rest string it is, along the rail (−Z is forward)
static func pull_for(l: Vector3) -> float: return clampf(l.z - REST_Z, 0.0, DRAW_MAX)
static func latches(p: float) -> bool: return p >= DRAW_MAX - LATCH_SLACK
static func speed() -> float: return sqrt(2.0 * H * E_FULL / (preload("res://scripts/arrow.gd").MASS + VMASS))
## the arrow on the rail, its TIP (the flight's origin: arrow.gd make() takes the tip) and its line, in my frame
static func rail_tip(ln := ARROW_LEN) -> Vector3: return Vector3(0, RAIL_Y, LATCH_Z - ln)
## (lb7a) where the FLIGHT starts for a length-`ln` load: its tip, but never inside my own front (a bolt's tip sits 3.5 cm behind the
## stirrup; the flight's ray excludes me anyway — this keeps xb7a's XB2c rule "the flight starts clear of my colliders" for both)
const FRONT_Z := -0.5236               ## my front face (armory.gd EXT crossbow min z, cut.py PART bounds)
static func flight_from(ln := ARROW_LEN) -> Vector3: return Vector3(0, RAIL_Y, minf(LATCH_Z - ln, FRONT_Z - 0.01))
## would an arrow whose nock is at local `nock_l`, tip along local `fwd_l`, load onto my (cocked) rail?
static func nock_fits(nock_l: Vector3, fwd_l: Vector3) -> bool:
	if nock_l.distance_to(string_mid(DRAW_MAX)) > NOCK_ZONE_M: return false
	return fwd_l.normalized().dot(Vector3.FORWARD) >= NOCK_COS

func _held() -> bool: return is_picked_up() or desktop_held or held_by_test

func string_world() -> Vector3: return global_transform * string_mid(pull)
func nock_world() -> Vector3: return global_transform * string_mid(DRAW_MAX)

## ── VR: the free hand on the string = cocking (rig_xr._try_draw asks every crossbow) ─────────────────────────────────────────
func try_draw(palm: Node3D) -> bool:
	if not _held() or cocked or cocking_hand != null: return false
	if palm.global_position.distance_to(string_world()) > DRAW_R: return false
	_release_body_grab_of(palm)
	cocking_hand = palm; _last_cm = 0
	Haptics.pulse("L", 0.2, 0.02); Haptics.pulse("R", 0.2, 0.02)
	return true

## a bot / test hand on the string (`src` → its world position each tick, null = let go)
var _cock_src := Callable()
func cock_hand(src) -> bool:
	if src == null: _cock_src = Callable(); vr_release(); return true
	if not _held() or cocked or cocking_hand != null: return false
	_cock_src = src; cocking_hand = self; _last_cm = 0
	return true

func vr_release() -> void:
	if cocking_hand == null: return
	cocking_hand = null; _cock_src = Callable()
	if not cocked:                                          # let go short of the nut: the string slaps home
		pull = 0.0; _show()
		Haptics.pulse("L", 0.5, 0.03)

## the hand pulling the string can't also hold the body (as the bow: its pickup may have closed on me as a second hand)
func _release_body_grab_of(palm: Node3D) -> void:
	if _grab_driver == null or _grab_driver.secondary == null: return
	var g = _grab_driver.secondary
	if g.controller and palm is XRController3D and (g.controller as XRController3D).tracker == (palm as XRController3D).tracker:
		var pk = g.by
		if pk and pk.has_method("drop_object"): pk.drop_object()
		else: let_go(pk, Vector3.ZERO, Vector3.ZERO)

## a second hand closing at the string of an UNCOCKED crossbow is a cock, not a hold (as the bow refuses one at its nock)
func can_pick_up(by: Node3D) -> bool:
	if not super.can_pick_up(by): return false
	if not is_picked_up() or not (by is XRToolsFunctionPickup): return true
	if cocking_hand != null: return false
	if not cocked and by.global_position.distance_to(string_world()) <= DRAW_R: return false
	if loaded and _item != null and by.global_position.distance_to(loaded_mid()) <= UNLOAD_R: return false   # (fix9cguns) that hand UNLOADS
	return true

func _cock_step(delta: float) -> void:
	if cocking_hand == null: return
	if not _held(): vr_release(); return
	var at = _cock_src.call() if _cock_src.is_valid() else cocking_hand.global_position
	if not (at is Vector3): vr_release(); return
	var l: Vector3 = global_transform.affine_inverse() * (at as Vector3)
	if absf(l.x) > 0.25 or absf(l.y - STRING_Y) > 0.25: vr_release(); return     # the hand left the string's reach: it slips off
	pull = move_toward(pull, pull_for(l), 2.0 * delta)                           # (a string follows a hand at ≤ 2 m/s)
	var cm := int(pull / 0.01)
	if cm != _last_cm:
		_last_cm = cm; Haptics.pulse("R", 0.15 + 0.6 * pull / DRAW_MAX, 0.012); Haptics.pulse("L", 0.1 + 0.3 * pull / DRAW_MAX, 0.012)
	if latches(pull): _latch()
	_show()

func _latch() -> void:
	cocked = true; pull = DRAW_MAX
	cocking_hand = null; _cock_src = Callable()
	Haptics.pulse("L", 0.9, 0.05); Haptics.pulse("R", 0.9, 0.05)
	_sfx("cock")
	_show()

## (tests / desktop / Iris) cock at once
func cock_now() -> bool:
	if cocked: return false
	_latch(); return true

## ── VR: an arrow in the free hand, its nock at the cocked string ⇒ it lies on the rail (rig_xr._auto_nock asks every crossbow) ──
func try_nock_item(item: Node, _hand: Node3D) -> bool:
	if not _held() or loaded: return false
	var inv := global_transform.affine_inverse()
	var nl: Vector3 = inv * item.nock_point()
	var fl: Vector3 = global_basis.inverse() * item.forward()
	# (gfmisc-1123, DK-GF-12, Zeke 8E 22:49/22:52: "the bolt doesn't slide into the GROOVE … it doesn't fit on the channel and slide up")
	# THE CHANNEL: a bolt/arrow LAID along the rail (any grip — you lay it in, you don't nock it) anywhere ahead of the nut is taken by a
	# cocked crossbow and SLIDES back to the string (the rail copy eases from where it lay to the nut). B&S's crossbow slot is a
	# guided channel too (research/bas_bow_rea_2026-11-15.md); BONELAB has no crossbow (spec 11-24 §0-10).
	if channel_fits(nl, fl, item_len(item)):
		if not cocked: nock_refused += 1; return false
		if load_item(item):
			channel_loads += 1
			if _nocked: _nocked.position.z = clampf(nl.z, LATCH_Z - CHANNEL_LEN, LATCH_Z); create_tween().tween_property(_nocked, "position:z", LATCH_Z, CHANNEL_SLIDE_S)
			return true
		return false
	if item.has_method("held_by_nock") and not item.held_by_nock(): nock_refused += 1; return false
	if not nock_fits(nl, fl): return false
	if not cocked: nock_refused += 1; return false
	return load_item(item)

## (gfmisc-1123) the channel: the item's nock (my frame) lies ON the rail line (± CHANNEL_R sideways/up, not under the stock top) from the
## nut forward CHANNEL_LEN, and it points along the rail (within ~25°)
const CHANNEL_R := 0.025
const CHANNEL_LEN := 0.30
const CHANNEL_COS := 0.9
const CHANNEL_SLIDE_S := 0.15
var channel_loads := 0                 ## (tests)
static func channel_fits(nock_l: Vector3, fwd_l: Vector3, _ln := BOLT_LEN) -> bool:
	if fwd_l.normalized().dot(Vector3.FORWARD) < CHANNEL_COS: return false
	if absf(nock_l.x) > CHANNEL_R or nock_l.y < RAIL_Y - 0.01 or nock_l.y > RAIL_Y + CHANNEL_R: return false
	return nock_l.z <= LATCH_Z + 0.01 and nock_l.z >= LATCH_Z - CHANNEL_LEN

## put `item` on the rail (no geometry check: the bot/tests path; try_nock_item checks first)
func load_item(item: Node) -> bool:
	if loaded or not cocked: return false
	if item != null and is_instance_valid(item):
		if item.has_method("stash_nocked"): item.stash_nocked()
		elif item.has_method("return_home"): item.return_home()
	_item = item; loaded = true; _virtual = item == null
	Haptics.pulse("L", 0.3, 0.03); Haptics.pulse("R", 0.3, 0.03)
	_sfx("load")
	_show()
	return true

## (fix9cguns, Zeke VR 11-26 14:11 "the hand passes through it — we haven't fixed that yet") UNLOAD: a free hand closing within UNLOAD_R of
## the loaded item's middle LIFTS it off the rail (a real crossbow is unloaded by lifting the bolt); the string stays at the nut. → the item
## (rig_xr puts it in that hand) or null. A desktop virtual bolt has no item to take.
const UNLOAD_R := 0.09
func loaded_mid() -> Vector3: return global_transform * Vector3(0, RAIL_Y, LATCH_Z - item_len(_item) * 0.5)
func unload_to(palm: Node3D) -> Node:
	if not loaded or _item == null or not is_instance_valid(_item) or palm.global_position.distance_to(loaded_mid()) > UNLOAD_R: return null
	var it: Node = _item; _item = null; loaded = false
	if it.has_method("unstash"): it.unstash()
	(it as Node3D).global_transform = Transform3D(global_basis, loaded_mid())
	_sfx("load"); _show()
	return it

## ── the trigger: only the TRIGGER hand's (the primary holder) ────────────────────────────────────────────────────────────────
func controller_action(controller: XRController3D) -> void:
	super.controller_action(controller)
	if _grab_driver and _grab_driver.primary and _grab_driver.primary.controller == controller: pull_trigger()

## desktop (player_flat: click = use()): cock + a bolt, then loose where you look
func use() -> void:
	if not cocked: cock_now(); load_item(null); return
	if not loaded: load_item(null); return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	pull_trigger(cam.global_position - cam.global_basis.z * 0.5 if cam else Vector3.INF, -cam.global_basis.z if cam else Vector3.ZERO)

## → "loose" | "dry" | "dead"
func pull_trigger(from := Vector3.INF, dir := Vector3.ZERO) -> String:
	trigger_pulls += 1; _trig_t = 0.15
	if not cocked: _sfx("dead"); return "dead"
	cocked = false; pull = 0.0
	var it: Node = _item; _item = null
	var bolt_look := item_len(it) == BOLT_LEN                     # (bf7a) a bolt item, or desktop's virtual bolt: every peer sees a bolt fly
	var had := loaded; loaded = false
	_show()
	for k in 4:                                                  # the twang: a fading 4-pulse on the trigger hand
		get_tree().create_timer(0.04 * k).timeout.connect(func(): Haptics.pulse("R", 0.95 - k * 0.22, 0.03))
	Haptics.pulse("L", 0.4, 0.03)
	if not had:
		shots.append({"v": 0.0, "dry": true, "item": false}); _sfx("dry"); return "dry"
	var aim: Vector3 = dir.normalized() if dir.length() > 0.5 else (-global_basis.z).normalized()
	var tip: Vector3 = from if from.is_finite() else global_transform * flight_from(item_len(it))
	var v := aim * speed()
	if it != null and (not is_instance_valid(it) or not bool(it.get("stashed"))): it = null    # someone else took it meanwhile: a plain flight
	shots.append({"v": snappedf(v.length(), 0.01), "dry": false, "item": it != null, "t": Time.get_unix_time_from_system()})
	if shots.size() > 16: shots.pop_front()
	_sfx("loose")
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	var ex: Array[RID] = [get_rid()]                             # fire_arrow wants Array[RID] (bow.gd: an untyped literal failed every shot)
	if rg: rg.fire_arrow(tip, v, ex, it, bolt_look)
	elif it != null and it.has_method("unstash"): it.unstash()
	return "loose"

## MY OTHER HAND never shoves the crossbow I'm holding (the bow's rule, bow.gd _rig_hands): while either of my hands holds it, BOTH of my
## collision hands pass through it — the free one reaches over the stock + prod for the string, or lays an arrow on the rail. The world
## still stops it. Un-excepted 0.2 s after the LAST hand lets go (a hand inside the stock then mustn't kick it away).
var _my_hands: Array = []
func _rig_hands(by: Node3D) -> Array:
	var n: Node = by
	while n != null and not (n is XROrigin3D): n = n.get_parent()
	var out := []
	if n == null: return out
	for c in [n.get("left"), n.get("right")]:
		if c is Node and is_instance_valid(c):
			var ch = (c as Node).get_node_or_null("CollisionHand")
			if ch: out.append(ch)
	return out

func pick_up(by: Node3D) -> void:
	super.pick_up(by)
	if phys_hold and is_picked_up() and by is XRToolsFunctionPickup:
		_my_hands = _rig_hands(by)
		for h in _my_hands: _except_hand(h, true)

func _except_hand(hand, on: bool) -> void:
	if not on and is_picked_up() and _my_hands.has(hand): return
	super._except_hand(hand, on)

## dropped / taken away while loaded: the arrow STAYS on the rail (a real crossbow keeps its bolt); while being cocked: the string slips
func let_go(by: Node3D, lv: Vector3, av: Vector3) -> void:
	var hands := _my_hands.duplicate()
	super.let_go(by, lv, av)
	if not is_picked_up():
		if cocking_hand != null: vr_release()
		_my_hands = []
		get_tree().create_timer(0.2).timeout.connect(func():
			if is_instance_valid(self) and not is_picked_up():
				for h in hands: if is_instance_valid(h): _except_hand(h, false))

## ── the look: string, rail arrow, nut, trigger ─────────────────────────────────────────────────────────────────────────────────
func _show() -> void:
	if _segs.size() == 2:
		var mid := string_mid(pull)
		var ends := [TIP_L, TIP_R]
		for k in 2:
			var a: Vector3 = ends[k]; var d: Vector3 = mid - a; var ln := d.length()
			var y := d / ln
			var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized(); var z := x.cross(y)
			(_segs[k] as Node3D).transform = Transform3D(Basis(x, y * ln, z), a + d * 0.5)
	if _nocked:
		_nocked.visible = loaded
		var is_bolt := item_len(_item) < 0.5
		for c in _nocked.get_children(): (c as Node3D).visible = (c.name == "Bolt") == is_bolt
		for k in _rail_cols:                                     # (gfenergy-1124) the loaded item is SOLID (its own capsule), else nothing
			var want_off: bool = not loaded or ((k == "RailBoltCol") != is_bolt)
			if (_rail_cols[k] as CollisionShape3D).disabled != want_off: (_rail_cols[k] as CollisionShape3D).set_deferred("disabled", want_off)
	if _nut: _nut.basis = _nut_rest if cocked else Basis(Vector3.RIGHT, deg_to_rad(-NUT_DEG)) * _nut_rest

func _process(delta: float) -> void:
	_net_report(delta)
	if _remote_seen > 0.0:
		_remote_seen -= delta
		if _remote_seen <= 0.0: show_remote(false, 0.0)
	_cock_step(delta)
	_string_marker()
	if _trigger:
		_trig_t = maxf(0.0, _trig_t - delta)
		_trigger.basis = Basis(Vector3.RIGHT, deg_to_rad(TRIG_DEG) * (1.0 if _trig_t > 0.0 else 0.0)) * _trigger_rest

## the WHITE DOT on the string (prop.gd's grip marker, the same dot): while I'm held uncocked, a free palm near the string's middle shows
## it — dim when near, bright when a close now cocks (DRAW_R). The holder's own palms are found on their XR origin (rig_xr palm_l/_r).
var _smark: MeshInstance3D = null
var string_marker_shows := 0           ## (tests)
func _string_marker() -> void:
	if cocked or cocking_hand != null or not is_picked_up(): return
	var ctl := get_picked_up_by_controller()
	var org: Node = ctl.get_parent() if ctl else null
	if org == null: return
	for nm in ["palm_l", "palm_r"]:
		var palm = org.get(nm)
		if not (palm is Node3D) or not is_instance_valid(palm) or (palm as Node3D).get("tracker") == ctl.tracker: continue
		var d: float = (palm as Node3D).global_position.distance_to(string_world())
		if d > DRAW_R * 1.8: continue
		if _smark == null:
			_smark = MeshInstance3D.new(); _smark.set_script(load("res://scripts/grip_marker.gd")); _smark.name = "StringMarker"; add_child(_smark)
		_smark.position = string_mid(0.0)
		_smark.show_for(d <= DRAW_R); string_marker_shows += 1

## ── what everyone ELSE sees (the bow's channel, no new RPC: ShootingRange.bow_state → show_remote): [arrow on, string pull]. The
## owner reports ~12 Hz while the string moves, 2 Hz while it just sits cocked, +3 trailing "off"s; a remote copy clears itself when
## the reports stop. (A cocked crossbow nobody holds is reported too — its owner keeps it.)
var _net_t := 0.0
var _net_tail := 0
var _remote_seen := 0.0
var _net_last := Vector2(-1, -1)
func _net_report(delta: float) -> void:
	if not Net.online() or owner_peer != Props.my_id(): return
	var on := cocked or loaded or cocking_hand != null
	if on: _net_tail = 3
	elif _net_tail <= 0: return
	_net_t += delta
	var moving := cocking_hand != null or Vector2(float(loaded), pull) != _net_last
	if _net_t < (1.0 / 12.0 if moving else 0.5): return
	_net_t = 0.0
	if not on: _net_tail -= 1
	_net_last = Vector2(float(loaded), pull)
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	if rg: rg.bow_state(prop_id, loaded, pull)

func show_remote(on: bool, d: float) -> void:
	_remote_seen = 1.5 if (on or d > 0.0) else 0.0
	pull = clampf(d, 0.0, DRAW_MAX); cocked = latches(pull) and d > 0.0; loaded = on and cocked
	_show()

## ── sounds (xb7a): a crossbow-own file wins when it exists (res://assets/sfx/crossbow/<event>.ogg — OWED: a twang + latch click, Freesound
## CC0/CC-BY, the fetch is Iris's: helpers hold no keys); until then the nearest gun-bank sound (assets/sfx/guns, Kenney/ CC0 — SOURCES.md)
const SFX := {"cock": "gun_chamber_1", "load": "gun_shell_insert_1", "loose": "gun_dryfire_2", "dry": "gun_dryfire_1", "dead": "gun_switch_click_1"}
const SFX_DB := {"cock": -4.0, "load": -6.0, "loose": 0.0, "dry": -4.0, "dead": -10.0}
var sfx_log: Array = []                ## (tests) the events that asked for a sound
var _snd := {}
func _sfx(ev: String) -> void:
	sfx_log.append(ev)
	if sfx_log.size() > 16: sfx_log.pop_front()
	if DisplayServer.get_name() == "headless" or not is_inside_tree(): return
	var a: AudioStreamPlayer3D = _snd.get(ev)
	if a == null:
		var own := "res://assets/sfx/crossbow/%s.ogg" % ev
		var path := own if ResourceLoader.exists(own) else "res://assets/sfx/guns/%s.ogg" % str(SFX.get(ev, ""))
		if not ResourceLoader.exists(path): return
		a = AudioStreamPlayer3D.new(); a.stream = load(path); a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		a.volume_db = float(SFX_DB.get(ev, -6.0)); a.unit_size = 2.0 if ev == "loose" else 1.0; a.max_distance = 30.0 if ev == "loose" else 10.0
		a.position = Vector3(0, STRING_Y, LATCH_Z); add_child(a); _snd[ev] = a
	a.play()

## ── (tests / Iris, OFFLINE: rig_iris "call") ────────────────────────────────────────────────────────────────────────────────────
func state() -> Dictionary:
	var it := ""
	if _item != null and is_instance_valid(_item): it = str(_item.get("prop_id"))
	var m := _visual_aabb()
	return {"cocked": cocked, "loaded": loaded, "pull": snappedf(pull, 0.001), "cocking": cocking_hand != null, "item": it,
		"virtual": _virtual, "shots": shots, "trigger_pulls": trigger_pulls, "nock_refused": nock_refused, "sfx": sfx_log,
		"docked": docked, "held": _held(), "speed": snappedf(speed(), 0.01), "string_marker_shows": string_marker_shows,
		"string_w": [string_world().x, string_world().y, string_world().z], "nut_open": _nut != null and not _nut.basis.is_equal_approx(_nut_rest),
		"aabb_min": [m.position.x, m.position.y, m.position.z], "aabb_max": [m.end.x, m.end.y, m.end.z]}

## my look's AABB in MY frame (every mesh under me: frame, tickler, nut, string, rail arrow when shown)
func _visual_aabb() -> AABB:
	var out := AABB(); var first := true
	var inv := global_transform.affine_inverse() if is_inside_tree() else Transform3D()
	for mi in find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.mesh == null or not g.is_visible_in_tree() or g.get_script() != null: continue
		var xf: Transform3D = (inv * g.global_transform) if is_inside_tree() else g.transform
		var a: AABB = xf * g.mesh.get_aabb()
		out = a if first else out.merge(a); first = false
	return out

var _test_hand := Vector3.ZERO           ## (test_cock) the virtual hand, in MY frame
func test_hold(on: bool) -> bool:
	held_by_test = on
	if on: freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
	else: freeze = false; sleeping = false
	return true

## a virtual hand takes the string at rest and pulls it back to `frac` of the way to the nut (+2 cm past for frac ≥ 1) over `frames`
## frames, then lets go — the VR path's own _cock_step (pull follows the hand ≤ 2 m/s, latches at the nut, slaps home if short)
func test_cock(frac: float, frames: int) -> bool:
	_test_hand = string_mid(0.0)
	if not cock_hand(func(): return global_transform * _test_hand): return false
	var goal := REST_Z + frac * (DRAW_MAX + (0.02 if frac >= 1.0 else 0.0))
	for k in frames:
		await get_tree().process_frame
		if not is_instance_valid(self): return false
		_test_hand.z = lerpf(REST_Z, goal, float(k + 1) / frames)
	for k in 10: await get_tree().process_frame               # (the string catches up at ≤ 2 m/s)
	cock_hand(null)
	return true

## the arrow prop `pid` held by its NOCK at my cocked string (or `off` m beside it / pointing `back`): the VR nock path (try_nock_item)
func test_load(pid: String, off := 0.0, back := false) -> bool:
	var a = Props._props.get(pid)
	if a == null: return false
	var fwd: Vector3 = -global_basis.z * (-1.0 if back else 1.0)
	var nock: Vector3 = nock_world() + global_basis.x * off
	var yb := -fwd.normalized(); var xb := yb.cross(Vector3.UP if absf(yb.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	# the item's centre is HALF ITS LENGTH AHEAD of its nock (arrow_item.nock_point = centre + basis.y × len/2, basis.y = −forward) —
	# (tf7a-1116) it was "nock − fwd × len/2": once lb7a gave every item its real `length`, the test nock sat a whole arrow behind
	# the string and nock_fits refused it (xb7a_crossbow_unit XB4b/XB4d/XB5a red)
	(a as Node3D).global_transform = Transform3D(Basis(xb, yb, xb.cross(yb)), nock + fwd.normalized() * (item_len(a) * 0.5))
	if a.has_method("nock_point") and (a.nock_point() as Vector3).distance_to(nock) > 0.01: push_error("crossbow.test_load: the nock missed the string by %.3f m" % (a.nock_point() as Vector3).distance_to(nock))
	return try_nock_item(a, self)

## aim me (held by the test) from `at` toward `to` (world), for a shot through the range
## (off its hook first: a docked prop the socket no longer sees as docked is let go — socket._hold_seated)
func test_aim(at: Array, to: Array) -> bool:
	var p := Vector3(at[0], at[1], at[2]); var q := Vector3(to[0], to[1], to[2])
	test_hold(true)
	if docked:
		docked = false
		for k in 3: await get_tree().physics_frame
	test_hold(true)
	global_transform = Transform3D(Basis.looking_at((q - p).normalized(), Vector3.UP), p)
	return true

## (tests) back toward its hook: let go 4 cm in front of the seat, butt first — the hook's socket must catch it (docked)
func test_rehang() -> bool:
	var am = get_parent()
	if am == null or not am.has_method("xb_report"): return false
	var R: Transform3D = am.global_transform * am.racks[am.FRONTIER]
	var hb := Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3(0, 0, -1))
	var seat := Vector3(am.XB_SLOT.x, am.XB_SLOT.y, am.HOOK_GAP + 0.04)
	test_hold(true)
	global_transform = R * Transform3D(hb, seat - hb * (am.xb_plug() as Vector3))
	test_hold(false)
	return true

func test_trigger() -> String: return pull_trigger()
