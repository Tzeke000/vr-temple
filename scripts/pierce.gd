extends Node
const Materials = preload("res://scripts/materials.gd")
const BladeSfx = preload("res://scripts/blade_sfx.gd")
const Melee = preload("res://scripts/melee.gd")
## SHARP THINGS GO IN — POINT and EDGE (Zeke 10-26: "a knife could go in deep, but it doesn't go past the hilt … a dagger could go
## through wood with enough force, a sword easier because it's heavier, a spear even more — check the math" · "the point of a
## dagger is different from its slicing edge"). One of these per sharp part of a blade prop (child of the RigidBody3D, prop.gd).
## Sources: research/blade_penetration_2026-10-26.md (real numbers: Horsfall stab energies, NIJ 0115/HOSDB, Williams on plate)
## + research/bas_damager_code_2026-10-26.md (how Blade & Sorcery's Damager does it — the shape is theirs, the numbers are real).
##
## ENTRY (each physics tick, BEFORE the solver can bounce it — a ray from the tip/edge along its own velocity):
##   POINT  the blade travels within 35° of its own line (guard→tip) and meets the surface ≤ 60° off square
##   EDGE   it moves OUT of the edge within 35° sideways (any amount ALONG the edge is fine — a drawing cut), ≤ 60° off square
##   both:  E = ½·m_eff·v_n² (v_n = the part of the speed that drives it in), m_eff = blade + 2.5 kg of ARM per hand holding it
##          (a held thrust carries the arm: that's where a real stab's ~67 J comes from; a 0.3 kg dagger alone at 6 m/s is 5 J).
##          In if E > E0·s; first depth d0 = (E − E0·s)/(R·s), never past max_depth (POINT: the guard; EDGE: how deep that edge
##          can bite — a sword edge 3 mm in flesh, an axe 8 cm). Otherwise it GLANCES like any blunt thing.
## STUCK  (B&S's joint shape) a Generic6DOFJoint3D at the entry: slides only along the drive axis between "back at the surface"
##        and max_depth; EDGE may also slide along its own length (a sword cut drags; an axe doesn't) and comes out off the end.
##        Wobbles up to 30° while shallow, rigid once deeper than short_depth; never rolls.
##        Resistance is a DAMPER (force ∝ speed, B&S): every steady push drives it deeper, every steady pull draws it out —
##        the material sets how fast. Held/unheld and in/out differ (a held blade comes out easier than it went in).
##        A THROWN blade locks hard for lock_s after it bites (it doesn't wobble out on its own).
## OUT    back at the surface moving out · slid off the end of the edge · target gone · grabbed/placed elsewhere.
## Never: stone, metal, glass, ceramic, ice, tile (bug pass 3, Zeke 10-28: "stone and metal must NOT let the blade in" — the
## 10-26 model let a 175 J blow punch 2 mm mild-steel plate (Williams); a sword is not a plate punch, and no prop here is thin
## plate). People/avatars are never pierced (props + world only).
## SOUND + FEEL (bug pass 3): every bite / cut / drawing slide / pull-out / hard glance → blade_sfx.gd (per-material sound by
## impact speed, haptics on the holding hand). A glance off stone/metal DEFLECTS: the tip can't dig, so the normal part of its
## velocity bounces (e) and the tangential part skids on, minus Coulomb friction — applied as an impulse at the tip.
## (melee6b-1114, 6B — B&S MECHANICS on BONELAB physics, scripts/melee.gd): ENTRY also needs PRESSURE — the contact force
## (m_eff·v_n over one tick) on the TIP AREA (tip_mm2) must beat the material's MPa (registry "mpa"): a needle and a rod with
## the same energy differ here (BONELAB StabSlash). The crash-test DUMMY can be pierced now (its parts read as "flesh",
## meta pierce_material): a bite reports B&S damage through damage.gd (impact + a slash's entry at once; a point's DEEP
## entry once the depth passes the part's deep depth) and pushes it (push level → reaction). AVATARS stay unpierceable
## (Zeke 11-14: a blade INTO an avatar is not decided — damage only, damage.gd).

## (DK-96) the per-material rows [E0 break-in J, R resistance N (dagger point, s = 1), damper ×, edge max depth m (−1 = blade's
## own)] live in THE material registry now (data/material_behaviour.json "pierce", read through Materials.pierce_row): every
## wood takes a blade the same way wherever it is — the training board, the shield, a crate, a door (Zeke 11-12: "everything
## that happens to be wood automatically gets the properties of wood — you can stab through it"). Values moved unchanged.
const ARM_KG := 2.5
const MAX_TRAVEL_DEG := 35.0
const MAX_NORMAL_DEG := 60.0
const WOBBLE_DEG := 0.0
const OUT_EPS := 0.002

@export var mode := "point"                        ## "point" | "edge"
@export var tip_local := Vector3(0, -0.2, 0)      ## POINT: the tip · EDGE: the middle of the edge
@export var axis_local := Vector3(0, -1, 0)       ## POINT: guard → tip · EDGE: along the edge (blade direction)
@export var edge_out_local := Vector3(1, 0, 0)    ## EDGE: the way the edge faces (out of the blade)
@export var edge_len := 0.2                       ## EDGE: its length (it comes out when the cut slides off either end)
@export var max_depth := 0.19                     ## POINT: tip → guard · EDGE: deepest bite (axe 0.08, sword 0.02)
@export var short_depth := 0.03                   ## wobbles until this deep
@export var s_tip := 1.0                          ## bluntness (dagger point 1, bodkin 0.5, spear 0.7, sword point 1.3, sword edge 2.5, axe 3)
@export var slide := false                        ## EDGE: may it drag along its own length while in?
@export var damp_held := Vector2(500, 250)        ## N·s/m going (in, out) while held   (B&S DaggerPierce 500/250, SwordPierce 1000/500)
@export var damp_free := 500.0                    ## N·s/m not held
@export var lock_s := 1.0                         ## a thrown bite locks this long
@export var tip_mm2 := -1.0                       ## (melee6b) contact area of this point/edge in mm² (−1: point 1, edge 6) — pressure entry
@export var melee_cls := ""                       ## (melee6b) its B&S damager class (melee.gd CLASS; "" ⇒ dagger_pierce / dagger_slash)

var blade: RigidBody3D
var joint: Generic6DOFJoint3D
var target: CollisionObject3D
var entry_local := Vector3.ZERO                   ## entry point in the target's frame
var drive_t := Vector3.ZERO                       ## drive direction (into the target) in the target's frame
var along_t := Vector3.ZERO                       ## the blade/edge direction at entry, target frame
var origin_t := Vector3.ZERO                      ## the blade's origin at the bite, target frame
var d_bite := 0.0
var mat_key := ""
var depth := 0.0
var slid := 0.0
var thrown := false
var _lock := 0.0
var _cool := 0.0
var events: Array = []                            ## {type: pierce|glance|out, …} — read by tests / sound / feel
var _bite_v := 0.0                                ## the drive speed of the bite being made (its sound's intensity)
var _out_v := 0.0                                 ## how fast it was coming out, last stuck tick (the pull sound)
var _hit_key := ""                                ## (melee6b) the damage target of this bite ("dummy" …) — "" for wood/world
var _deep_done := false                           ## (melee6b) the point's deep-entry damage fired for this bite
var _bite_part := ""                              ## (melee6b) the body-part group bitten
const SLICE_V := 0.3                              ## m/s along the edge that counts as a drawing cut (sound)

func _ready() -> void:
	add_to_group("pierce")
	blade = get_parent() as RigidBody3D
	axis_local = axis_local.normalized(); edge_out_local = edge_out_local.normalized()

## put a sharp part on a blade: Pierce.add(blade, {"mode": "point", "tip_local": …, …})
static func add(b: RigidBody3D, cfg: Dictionary, name := "Pierce") -> Node:
	var n := Node.new(); n.set_script(load("res://scripts/pierce.gd")); n.name = name
	for k in cfg: n.set(k, cfg[k])
	b.add_child(n)
	return n

## (10-31, Zeke 10-29 "the stab sounds don't match wood vs metal" on the iron-strapped oak chest): a collider can carry a
## per-point SURFACE MAP (meta "surface_map" = a JSON of its triangles in its own frame + an iron flag, from the model's
## baked metallic channel — tools/chest_metal.gd). With the hit point and normal, a short ray in along the normal finds the
## first triangle the blade really meets: iron → "metal" (a clang/scrape, never pierced), else its "surface". (The collider
## box sits at the straps' outer face, ~4 cm proud of the recessed oak: the hit point's NEAREST centroid was often a strap's
## edge, and an oak point picked by centroid could lie behind a strap — vrleft 10-31.) Old maps without "tri": nearest centroid.
static var _smaps := {}
const _SM_OUT := 0.03            # the ray starts this far outside the hit point…
const _SM_IN := 0.12             # …and looks this far in
static func _surface_at(c: Node3D, at: Vector3, n = null) -> String:
	var path := str(c.get_meta("surface_map"))
	if not _smaps.has(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		var pa := PackedVector3Array(); var fl := PackedByteArray()
		var tv := PackedVector3Array(); var tc := PackedVector3Array(); var tr := PackedFloat32Array(); var tf := PackedByteArray()
		if d is Dictionary:
			for q in d.get("pts", []): pa.append(Vector3(q[0], q[1], q[2])); fl.append(int(q[3]))
			for q in d.get("tri", []):
				var a := Vector3(q[0], q[1], q[2]); var b := Vector3(q[3], q[4], q[5]); var e := Vector3(q[6], q[7], q[8])
				var cen := (a + b + e) / 3.0
				tv.append_array([a, b, e]); tc.append(cen); tf.append(int(q[9]))
				tr.append(maxf(cen.distance_to(a), maxf(cen.distance_to(b), cen.distance_to(e))))
		_smaps[path] = [pa, fl, tv, tc, tr, tf]
	var sm: Array = _smaps[path]
	var inv := c.global_transform.affine_inverse()
	var lp := inv * at
	var tc: PackedVector3Array = sm[3]
	if n is Vector3 and (n as Vector3).length() > 0.5 and not tc.is_empty():
		var ln: Vector3 = (inv.basis * (n as Vector3)).normalized()
		var o := lp + ln * _SM_OUT; var dir := -ln
		var mid := o + dir * ((_SM_OUT + _SM_IN) * 0.5); var half := (_SM_OUT + _SM_IN) * 0.5
		var tv: PackedVector3Array = sm[2]; var tr: PackedFloat32Array = sm[4]; var tf: PackedByteArray = sm[5]
		var best := INF; var bi := -1
		for i in tc.size():
			if tc[i].distance_to(mid) > tr[i] + half: continue
			var hit = Geometry3D.ray_intersects_triangle(o, dir, tv[3 * i], tv[3 * i + 1], tv[3 * i + 2])
			if hit != null:
				var dd := o.distance_to(hit)
				if dd < best and dd <= _SM_OUT + _SM_IN: best = dd; bi = i
		return ("metal" if tf[bi] == 1 else "") if bi >= 0 else ""
	var pa: PackedVector3Array = sm[0]; var fl: PackedByteArray = sm[1]
	if pa.is_empty(): return ""
	var best := INF; var bi := 0
	for i in pa.size():
		var dd := lp.distance_squared_to(pa[i])
		if dd < best: best = dd; bi = i
	return "metal" if fl[bi] == 1 else ""

static func mat_of(c: Object, at = null, n = null) -> String:
	if c == null: return "stone"
	if c is Object and c.has_meta("pierce_material"): return str(c.get_meta("pierce_material"))   # (melee6b) the dummy is flesh to a blade
	if at != null and c is Node3D and c.has_meta("surface_map"):
		var sm := _surface_at(c, at, n)
		if sm != "": return sm
	if c.has_meta("material"): return str(c.get_meta("material"))
	if c.has_meta("surface"): return str(c.get_meta("surface"))
	if "material_name" in c: return str(c.material_name)       # (DK-96) the prop's own material id — the registry knows it
	return "stone"

static func row(key: String) -> Array:
	return Materials.pierce_row(key)

## (melee6b) the BONELAB pressure gate: m_eff stopped from v_n in one tick, over tip_mm2, vs the material's MPa
static func pressure_ok(m_eff: float, v_n: float, area_mm2: float, key: String) -> bool:
	return Melee.pressure_enters(m_eff, v_n, area_mm2, Materials.entry_mpa(key))

func area_mm2() -> float: return tip_mm2 if tip_mm2 > 0.0 else (1.0 if mode == "point" else 6.0)
func cls_key() -> String: return melee_cls if melee_cls != "" else ("dagger_pierce" if mode == "point" else "dagger_slash")

func _hands() -> int:
	var h := int(blade.get_meta("test_hands", 0))           # (offline tests: a stand-in arm behind a placed thrust)
	if "_held_grip" in blade: h = maxi(h, (blade._held_grip as Dictionary).size())
	if "desktop_held" in blade and blade.desktop_held: h = maxi(h, 1)
	return mini(h, 2)

func _authority() -> bool:
	if not Net.online(): return true
	return "owner_peer" in blade and blade.owner_peer == Props.my_id()

func stuck() -> bool: return joint != null

var _prev_tip = null                              ## last tick's tip/edge point + its velocity: a blade can reach the target AND be
var _prev_v := Vector3.ZERO                       ## bounced by the solver inside ONE step (a 30 m/s thrust from 0.3 m) — then the
                                                  ## swept segment last-tip → tip is checked with the pre-bounce velocity (B&S uses
                                                  ## last-frame velocity too)

func _physics_process(dt: float) -> void:
	if blade == null: return
	if joint: _while_stuck(dt); return
	if blade.freeze: _prev_tip = null; return
	var B := blade.global_transform
	var a: Vector3 = (B.basis * axis_local).normalized()
	var p: Vector3 = B * tip_local
	var v: Vector3 = blade.linear_velocity + blade.angular_velocity.cross(p - (B * blade.center_of_mass))
	var prev = _prev_tip; var pv := _prev_v
	_prev_tip = p; _prev_v = v
	_cool -= dt
	if _cool > 0.0 or not _authority(): return
	var space := blade.get_world_3d().direct_space_state
	var drive: Vector3 = a if mode == "point" else (B.basis * edge_out_local).normalized()
	# 1) did last step's sweep hit something (and get bounced before I could look)?
	if prev != null and (prev as Vector3).distance_to(p) <= pv.length() * dt * 2.0 + 0.02 and pv.dot(drive) >= 0.8:
		var q0 := PhysicsRayQueryParameters3D.create(prev, (prev as Vector3) + pv * dt * 1.2 + drive * 0.004, Layers.WORLD | Layers.PROPS)
		q0.exclude = [blade.get_rid()]
		var h0 := space.intersect_ray(q0)
		if not h0.is_empty() and _try(h0, a, drive, pv, false): return
	# 2) will this step's sweep hit something?
	if v.dot(drive) < 0.8: return
	var q := PhysicsRayQueryParameters3D.create(p - drive * 0.02, p + v * dt * 1.5 + drive * 0.004, Layers.WORLD | Layers.PROPS)
	q.exclude = [blade.get_rid()]
	var h := space.intersect_ray(q)
	if not h.is_empty(): _try(h, a, drive, v)

## one candidate contact: the angle tests (B&S CheckAngles, in the blade's own frame), the energy gate, then bite or glance
func _try(h: Dictionary, a: Vector3, drive: Vector3, v: Vector3, pre_solver := true) -> bool:
	var col: Object = h.collider
	if col == null or not (col is CollisionObject3D) or col.has_meta("no_pierce") or col.has_meta("avatar"): return false
	if col.has_meta("ragdoll") and not col.has_meta("pierce_material"): return false   # (melee6b) only the dummy's flesh parts
	var vn := v.dot(drive)
	var travel: float
	if mode == "point": travel = rad_to_deg(a.angle_to(v))
	else:
		var vh := v - a * v.dot(a)                     # ignore motion ALONG the edge (a drawing cut is fine)
		travel = rad_to_deg(drive.angle_to(vh)) if vh.length() > 0.05 else 90.0
	var square := rad_to_deg(drive.angle_to(-(h.normal as Vector3)))
	var key := mat_of(col, h.position, h.normal)
	var m := row(key)
	var hands := _hands()
	var E := 0.5 * (blade.mass + ARM_KG * hands) * vn * vn
	var cap := max_depth
	if mode == "edge" and float(m[3]) >= 0.0: cap = minf(cap, float(m[3]))
	var press := pressure_ok(blade.mass + ARM_KG * hands, vn, area_mm2(), key)
	if travel > MAX_TRAVEL_DEG or square > MAX_NORMAL_DEG or float(m[0]) < 0.0 or E <= float(m[0]) * s_tip or cap <= 0.0005 or not press:
		var n: Vector3 = h.normal
		var v_n := maxf(-v.dot(n), 0.0)
		var v_t := (v - n * v.dot(n)).length()
		var ev := {"type": "glance", "mode": mode, "mat": key, "E": snappedf(E, 0.1), "travel": snappedf(travel, 1), "square": snappedf(square, 1), "pressure": press}
		if float(m[0]) < 0.0:                          # a HARD surface: it knocks or skids, and the blade deflects
			ev["sfx"] = BladeSfx.hit(self, key, "glance", v_n, v_t, h.position, blade.mass, BladeSfx.holding_sides(blade))
			ev["deflect"] = _deflect(h.position, n, key, pre_solver)
			_hush()
		events.append(ev)
		_cool = 0.1
		if "damage" in Net and Net.damage and (col.has_meta("melee") or str(col.get_meta("blunt", "")) == "shield"): Net.damage.clash_from_tip(blade, col, v, h.position)   # (melee2) steel on steel: a parry
		return false
	if Melee.parried(blade):                        # (melee2-1114) a parried blade can't bite this moment (B&S: no damage through a parry)
		events.append({"type": "parried", "mode": mode, "mat": key}); _cool = 0.1
		return false
	if mode == "edge" and col.has_meta("ragdoll") and _try_slice(col as RigidBody3D, h.position, a, drive, v, hands == 0, pre_solver): return true
	var d0: float = minf((E - float(m[0]) * s_tip) / (float(m[1]) * s_tip), cap)
	_bite_v = vn
	_embed(col as CollisionObject3D, h.position, drive, a, d0, cap, key, E, hands == 0)
	_on_bite(col as CollisionObject3D, h.position, v, drive, hands == 0)
	return true

## (melee2-1114) DISMEMBERMENT (B&S §7.3, the training dummy only): this edge ENTERED (the gates above passed) — fast enough,
## at a joint, square to the limb? ⇒ the limb comes off (ragdoll.gd sever), the blade does NOT lodge and carries on at its
## pre-contact velocity, no new entry for SLICE_NO_PEN s; damage.gd reports the kill (B&S sliceForceKill). → true if it cut.
var slices := 0                                   ## (tests) limbs this edge took off
func _try_slice(col: RigidBody3D, at: Vector3, a: Vector3, drive: Vector3, v: Vector3, was_thrown: bool, pre_solver := true) -> bool:
	var dm = col.get_parent()
	if dm == null or not dm.has_method("slice_check"): return false
	var tv := col.linear_velocity
	var speed := (v - tv).length()
	var r: Dictionary = dm.slice_check(col, at, a, drive, speed, cls_key(), true)
	dm.note_slice(r, speed)
	events.append({"type": "slice_try", "ok": r.ok, "why": r.why, "part": r.part, "v": snappedf(speed, 0.01)})
	if not r.ok: return false
	var pre_v := blade.linear_velocity; var pre_w := blade.angular_velocity
	if not pre_solver and "prop_id" in blade:                         # the solver already bounced it: its velocity from before
		pre_v = Impacts._prev_v.get(blade.prop_id, pre_v); pre_w = Impacts._prev_w.get(blade.prop_id, pre_w)
	if not dm.sever(str(r.part), v): return false
	blade.linear_velocity = PhysSafe.vel(pre_v, "pierce.gd:_try_slice"); blade.angular_velocity = PhysSafe.vel(pre_w, "pierce.gd:_try_slice")     # it carries on through (B&S: velocity reset to pre-contact)
	var through: Array = [col, dm.bodies.get(str(r.part))]            # …and doesn't bounce off the stump/piece on the way
	for b in through:
		if b is PhysicsBody3D and b != blade: blade.add_collision_exception_with(b)
	blade.get_tree().create_timer(0.3, true, true).timeout.connect(func():
		for b in through:
			if is_instance_valid(blade) and is_instance_valid(b) and b is PhysicsBody3D: blade.remove_collision_exception_with(b))
	slices += 1
	_cool = Melee.SLICE_NO_PEN
	for sib in blade.get_children():                                  # no new entry for any of this blade's sharp parts
		if sib != self and sib.is_in_group("pierce"): sib._cool = maxf(sib._cool, Melee.SLICE_NO_PEN)
	_hush()
	BladeSfx.hit(self, "flesh", "slice", speed, 0.0, at, blade.mass, BladeSfx.holding_sides(blade))
	events.append({"type": "slice", "part": r.part, "v": snappedf(speed, 0.01)})
	if "damage" in Net and Net.damage: Net.damage.on_slice(blade, col, cls_key(), str(r.part), speed, at, was_thrown)
	return true

## (melee6b) a bite into a DAMAGE target (the dummy): B&S impact (+ a slash's entry) now, and the push; the point's deep
## entry fires later (_while_stuck) once it's past the part's deep depth
func _on_bite(col: CollisionObject3D, at: Vector3, v: Vector3, drive: Vector3, was_thrown: bool) -> void:
	_hit_key = ""; _deep_done = false; _bite_part = ""
	var dmg_node = Net.damage if "damage" in Net else null
	if dmg_node == null: return
	var key: String = dmg_node.target_key(col)
	if key == "": return
	_hit_key = key; _bite_part = dmg_node.part_group(col)
	blade.set_meta("bite_frame", Engine.get_physics_frames())          # on_prop_hit leaves this contact to me
	var tv := (col as RigidBody3D).linear_velocity if col is RigidBody3D else Vector3.ZERO
	dmg_node.on_blade(blade, col, cls_key(), "pierce" if mode == "point" else "slash", (v - tv).length(), _bite_part, true, was_thrown, at, drive)

func _embed(col: CollisionObject3D, at: Vector3, drive: Vector3, a: Vector3, d0: float, cap: float, key: String, E: float, was_thrown: bool) -> void:
	target = col; mat_key = key; thrown = was_thrown; _lock = lock_s if was_thrown else 0.0
	var B := blade.global_transform
	blade.global_position += (at + drive * d0) - (B * tip_local)   # the bite: d0 past the surface, energy spent
	var tv := (col as RigidBody3D).linear_velocity if col is RigidBody3D else Vector3.ZERO
	blade.linear_velocity = PhysSafe.vel(tv, "pierce.gd:_embed"); blade.angular_velocity = Vector3.ZERO
	var T := col.global_transform
	entry_local = T.affine_inverse() * at
	drive_t = (T.basis.inverse() * drive).normalized()
	along_t = (T.basis.inverse() * a).normalized()
	depth = d0; d_bite = d0; slid = 0.0
	origin_t = T.affine_inverse() * blade.global_position
	# joint frame: origin at the entry, Z = drive (into the target), Y = along the edge/blade
	var z := drive
	var y := a - z * a.dot(z)
	y = y.normalized() if y.length() > 0.1 else z.cross(Vector3.UP if absf(z.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	var x := y.cross(z).normalized()
	joint = Generic6DOFJoint3D.new(); joint.name = "PierceJoint_" + mode
	blade.get_parent().add_child(joint)
	joint.global_transform = Transform3D(Basis(x, y, z), at)
	joint.exclude_nodes_from_collision = true
	joint.node_a = joint.get_path_to(col); joint.node_b = joint.get_path_to(blade)
	var free_slide := mode == "edge" and slide
	for ax in ["x", "y", "z"]:
		joint.call("set_flag_" + ax, Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.call("set_flag_" + ax, Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, 0.0)
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, 0.0)
	if free_slide:
		joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, -edge_len)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, edge_len)
		joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_MOTOR, true)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_MOTOR_TARGET_VELOCITY, 0.0)
	_set_z_limits(d0, cap)
	joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_MOTOR, true)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_MOTOR_TARGET_VELOCITY, 0.0)
	_wobble(d0)
	_drag(0.0, 0.0)
	set_meta("cap", cap)
	events.append({"type": "pierce", "mode": mode, "mat": key, "E": snappedf(E, 0.1), "depth": snappedf(d0, 0.001), "cap": snappedf(cap, 0.001),
		"target": str(col.name), "thrown": was_thrown})
	if blade.has_method("_on_pierce"): blade.call("_on_pierce", key, d0)
	_hush()
	BladeSfx.hit(self, key, "stab" if mode == "point" else ("slice" if slide else "chop"), _bite_v, 0.0, at, blade.mass, BladeSfx.holding_sides(blade))   # an edge that BITES and stays (an axe) = a chop (blade_sfx CHOP); a dragging sword edge = a slice

## which way +Z of the joint moves B (the blade) relative to A — the test ladder measures it; flip if it reads backwards
static var Z_SIGN := 1.0
func _set_z_limits(d_now: float, cap: float) -> void:
	var lo := -d_now; var hi := cap - d_now
	if Z_SIGN < 0.0:
		var t := lo; lo = -hi; hi = -t
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, lo)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, hi)

## while shallow it can tilt (B&S: lerp(30°, 0, depth/shortDepth)); never rolls about the drive axis
func _wobble(d: float) -> void:
	var w := deg_to_rad(lerpf(WOBBLE_DEG, 0.0, clampf(d / maxf(short_depth, 0.001), 0.0, 1.0)))
	for ax in ["x", "y"]:
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -w)
		joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, w)

## the damper: Jolt ignores joint damping, so the Z motor (target speed 0) is the brake, its force limit = c·|v| (viscous),
## never below what holds the blade's own weight (a stuck dagger doesn't creep out under gravity)
func _drag(v_in: float, v_slide: float) -> void:
	var m := row(mat_key)
	var mult := float(m[2])
	var c: float
	if _lock > 0.0: c = 1e5                                           # a thrown bite: locked for a moment (B&S OnThrow temp damper)
	elif _hands() > 0: c = (damp_held.x if v_in >= 0.0 else damp_held.y)
	else: c = damp_free
	c *= mult
	var f := maxf(c * absf(v_in), blade.mass * 9.81 * 1.5 + 1.0)
	if _lock > 0.0: f = 1e4
	joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_MOTOR_FORCE_LIMIT, f)
	if mode == "edge" and slide: joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_MOTOR_FORCE_LIMIT, maxf(100.0 * absf(v_slide), 1.0))

func _while_stuck(dt: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		release("target_gone"); return
	_lock = maxf(_lock - dt, 0.0)
	var T := target.global_transform
	var at: Vector3 = T * entry_local
	var dv: Vector3 = (T.basis * drive_t).normalized()
	var B := blade.global_transform
	var p: Vector3 = B * tip_local
	var moved: Vector3 = blade.global_position - T * origin_t
	# depth along the blade's CURRENT drive line (a shallow blade tilting about the entry point is not going deeper)
	var dnow: Vector3 = ((B.basis * axis_local) if mode == "point" else (B.basis * edge_out_local)).normalized()
	depth = (p - at).dot(dnow)
	var tv := (target as RigidBody3D).linear_velocity if target is RigidBody3D else Vector3.ZERO
	var rel := blade.linear_velocity - tv
	var ev: Vector3 = (T.basis * along_t).normalized()
	slid = moved.dot(ev)
	_wobble(depth)
	_drag(rel.dot(dv), rel.dot(ev))
	if mode == "point" and _hit_key != "" and not _deep_done and depth >= Melee.deep_depth(_bite_part):
		_deep_done = true
		events.append({"type": "deep", "depth": snappedf(depth, 0.001), "part": _bite_part})
		if "damage" in Net and Net.damage: Net.damage.on_blade_deep(blade, target, cls_key(), _hit_key, _bite_part, blade.global_transform * tip_local)
	_out_v = maxf(-rel.dot(dv), 0.0)
	if mode == "edge" and absf(rel.dot(ev)) > SLICE_V:             # a drawing cut: the edge sliding through it
		BladeSfx.hit(self, mat_key, "slice", 0.0, absf(rel.dot(ev)), B * tip_local, blade.mass, BladeSfx.holding_sides(blade))
	if depth < OUT_EPS and rel.dot(dv) <= 0.0: release("pull_out"); return
	if mode == "edge" and absf(slid) > edge_len * 0.5: release("slid_off")

func release(why: String) -> void:
	if joint:
		joint.free()          # NOW, not queued: a joint that survives one more step yanks a re-placed blade (it flew back spinning)
	joint = null
	events.append({"type": "out", "why": why, "mode": mode, "mat": mat_key})
	if why in ["pull_out", "slid_off"] and mat_key != "":
		BladeSfx.hit(self, mat_key, "pull", _out_v, 0.0, blade.global_transform * tip_local, blade.mass, BladeSfx.holding_sides(blade))
	target = null; depth = 0.0; slid = 0.0; _lock = 0.0; _prev_tip = null; _hit_key = ""; _deep_done = false
	_cool = 0.3 if why in ["pull_out", "slid_off"] else 0.0       # (only a blade just drawn out waits before it can bite again)

func state() -> Dictionary:
	return {"mode": mode, "stuck": joint != null, "depth": snappedf(depth, 0.001), "mat": mat_key, "target": str(target.name) if target else "",
		"max_depth": max_depth, "cap": snappedf(float(get_meta("cap", max_depth)), 0.001), "slid": snappedf(slid, 0.001), "events": events.slice(-6)}

## the generic impact sound (impacts.gd: the blade's own material, "metal heavy" for a dagger) must not ALSO fire for a bite or a
## hard glance — the blade sound is the sound of this contact
func _hush() -> void:
	if "prop_id" in blade: Impacts.hush(str(blade.prop_id), 0.15)

## restitution + friction of a blade tip on a surface it can't enter (steel on stone / steel)
## (DK-96) the glance [e, mu] per material lives in the registry ("deflect", Materials.deflect) — stone [0.3, 0.45], metal [0.45, 0.4]
static var NO_DEFLECT := OS.get_environment("IRIS_BLADE_DEFLECT") == "0"      ## A/B: Jolt's own contact response only
## A glance off a HARD surface DEFLECTS (bug pass 3). Before the solver sees the contact (pre_solver) the tip's velocity is
## resolved like a point collision: normal part reversed ×e, tangential part kept minus Coulomb friction μ·(1+e)·|v_n| —
## applied as ONE impulse at the tip through the blade's effective mass there (so a tip strike also sets it spinning, as a
## real blade jars). Already bounced by the solver (the swept check) → only the sound. → {e, mu, vn_in, vt_in, J}
func _deflect(at: Vector3, n: Vector3, key: String, pre_solver: bool) -> Dictionary:
	if not pre_solver or blade.freeze or NO_DEFLECT: return {}
	if int(blade.get_meta("deflect_frame", -1)) == Engine.get_physics_frames(): return {}      # (the point AND an edge saw it)
	blade.set_meta("deflect_frame", Engine.get_physics_frames())
	# the ray saw the contact up to 1.5 steps ahead: bring the tip TO the surface first (as a bite does), then resolve it
	var tip: Vector3 = blade.global_transform * tip_local
	blade.global_position += (at + n * 0.003) - tip
	at = at + n * 0.003
	var k: Array = Materials.deflect(key)
	var e := float(k[0]); var mu := float(k[1])
	var com: Vector3 = blade.global_transform * blade.center_of_mass
	var r := at - com
	var v: Vector3 = blade.linear_velocity + blade.angular_velocity.cross(r)
	var vn := v.dot(n)
	if vn >= 0.0: return {}
	var vt := v - n * vn
	var vt_len := vt.length()
	var dvt := minf(vt_len, mu * (1.0 + e) * -vn)
	var want := -n * vn * (1.0 + e) - (vt / vt_len * dvt if vt_len > 1e-4 else Vector3.ZERO)   # Δv of the tip
	# effective mass at the tip along that Δv: 1/m + (r×d)·I⁻¹(r×d)
	var d := want.normalized()
	var inv_i: Basis = PhysicsServer3D.body_get_direct_state(blade.get_rid()).inverse_inertia_tensor
	var rxd := r.cross(d)
	var k_eff := 1.0 / blade.mass + rxd.dot(inv_i * rxd)
	var J := d * (want.length() / k_eff)
	PhysSafe.impulse_at(blade, J, r, "pierce.gd:_deflect")
	return {"e": e, "mu": mu, "vn_in": snappedf(-vn, 0.01), "vt_in": snappedf(vt_len, 0.01), "J": snappedf(J.length(), 0.01)}
