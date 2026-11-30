extends Node3D
## HEALTH POTION (u7a-ui-1115, list: 7A — Zeke 11-15 22:46: "the potion flask looks visually broken and the cork can't come
## off"; he wants a REAL health potion: uncork it, drink it, it heals). Child "Potion" of the relic flask prop (relics.gd).
##
## LOOKS (hypothesis for "visually broken" — not seen in a headset tonight): the Meshy model is ONE mesh (glass + straps + brass
## + the cork baked together) with alphaMode BLEND + doubleSided, and a 0.9-alpha liquid ellipsoid inside it. Two-sided
## alpha-blended glass draws its inside faces in no fixed order against the liquid ⇒ the classic flicker / inside-out look.
## Now: the flask mesh is drawn with potion_glass.gdshader — back faces culled, a depth pre-pass, drawn AFTER the liquid
## (render_priority), and everything above CORK_CUT_Y (the cork, measured on the mesh: the neck narrows to r 2.0 cm at
## y 0.165, the cork is the 0.172–0.200 band) is CLIPPED away; the cork is the same mesh again with the opposite clip, its own
## node — so it can come off.
## UNCORK (VR): hold the flask in one hand, pinch the cork with the OTHER hand's grip and pull it away along the neck
## (PULL_M). The flask refuses a second-hand grab at the cork (prop.gd meta "no_second_within") so that hand isn't taken as a
## two-handed hold. The cork pops off as a small loose body (falls, can be left).
## DESKTOP (w3_boards_1116, list: 7A W8): holding the flask, a CLICK of "use" pops the cork (desktop_use(true) while corked);
## HOLD "use" = player_flat's hold brings the flask to your mouth and tips it (desktop_mouth_xf) — then the SAME drink test
## below (neck at the mouth + tipped) runs, the SAME sips go to the SAME server heal (Damage.heal_request). A potion is never
## thrown by the use click (right-click still sets it down). Let go = it comes back down to where you held it.
## DRINK: the open neck at your MOUTH (MOUTH_R of a point just under and in front of your eyes) and the flask tipped past
## DRINK_TILT_DEG ⇒ it drains at DRINK_L_S into you: HEAL_FULL HP for the whole POTION_L, sent to the server in small
## sips (Damage.heal_request — the server keeps each flask's budget, its reach, and a rate cap). While you drink, the liquid
## doesn't ALSO pour on the floor. Tipped anywhere else, an open flask POURS (liquid.gd) — spilled = gone, no heal.
## BROKEN: breaks.gd shatters + spills it — no heal. A respawn (breaks.gd, or the server refilling an empty one) gives a
## whole, full, CORKED flask back.

const CORK_CUT_Y := 0.172          ## model y: below = flask, above = the cork (radius profile of the mesh, see header)
const CORK_TOP_Y := 0.200
const NECK_XZ := Vector2(-0.0143, -0.0059)   ## the neck's centre in the model (it is 1.4 cm off the origin)
const CORK_GRAB_R := 0.06          ## the other hand within this of the cork, gripping ⇒ it pinches the cork
const GRIP_ON := 0.6
const PULL_M := 0.025              ## pinched and pulled this far out along the neck ⇒ it pops
const MOUTH_R := 0.12              ## the open neck this near my mouth …
const MOUTH_DOWN := 0.09           ## (my mouth = this far below + MOUTH_FWD in front of the eye point)
const MOUTH_FWD := 0.06
const DRINK_TILT_DEG := 60.0       ## … and tipped at least this far from upright ⇒ drinking
const DRINK_L_S := 0.06            ## 60 ml/s: the whole 450 ml in ~7.5 s
const POTION_L := 0.45             ## litres in a full flask (relics.gd fills it to 450 ml)
const HEAL_FULL := 20.0            ## HP for the whole flask (= MAX_HP: a full potion fills you up)
const SIP_S := 0.25                ## heal reports are batched this often
const DESK_TILT_DEG := 100.0       ## desktop drink: the flask is held tipped this far — bottom UP, neck just below level (past DRINK_TILT_DEG) …
const DESK_FWD := 0.02             ## … with its neck this far in front of the mouth point (inside MOUTH_R)

var flask: RigidBody3D
var corked := true
var drinking := false
var drunk_l := 0.0                 ## (tests) litres I drank from this flask since its last respawn
var healed_sent := 0.0             ## (tests) HP asked of the server
var pops := 0                      ## (tests)
var cork_body: RigidBody3D = null
var _glass_mat: ShaderMaterial
var _cork_mi: MeshInstance3D
var _pinch := -1                   ## the hand (0 L, 1 R) pinching the cork, -1 none
var _pinch_from := 0.0             ## its distance along the neck when it pinched
var _sip_acc := 0.0
var _sip_t := 0.0
var _styled := false
var desk_drink := false            ## desktop: "use" is held on a held, open flask ⇒ player_flat brings it to my mouth
var _desk_popped := false          ## desktop: this press popped the cork (it doesn't drink until you press again)

func _ready() -> void:
	name = "Potion"
	flask = get_parent() as RigidBody3D
	if flask:
		flask.set_meta("potion", true)
		flask.set_meta("no_second_within", {"at": Vector3(NECK_XZ.x, (CORK_CUT_Y + CORK_TOP_Y) * 0.5, NECK_XZ.y), "r": CORK_GRAB_R})

func liquid():
	return flask.get_node_or_null("Liquid") if flask else null

## the cork / neck top, world
func neck_top() -> Vector3: return flask.global_transform * Vector3(NECK_XZ.x, CORK_CUT_Y, NECK_XZ.y)
func neck_axis() -> Vector3: return flask.global_basis.y.normalized()

## pure: is this open neck at that mouth, tipped enough? (tests drive it with numbers)
static func drinks(neck: Vector3, up_axis: Vector3, mouth: Vector3) -> bool:
	if neck.distance_to(mouth) > MOUTH_R: return false
	return rad_to_deg(up_axis.normalized().angle_to(Vector3.UP)) >= DRINK_TILT_DEG

static func heal_for(litres: float) -> float: return HEAL_FULL * maxf(litres, 0.0) / POTION_L

func _physics_process(delta: float) -> void:
	if flask == null or not is_instance_valid(flask): return
	if not _styled: _style()
	var lq = liquid()
	if flask.get_meta("broken", false): drinking = false; return
	var desk: bool = flask.get("desktop_held") == true
	var held: bool = (flask.has_method("is_picked_up") and flask.is_picked_up()) or desk   # VR hands OR the desktop hold (W8)
	if not desk: desk_drink = false; _desk_popped = false
	if not held:
		_pinch = -1
		if lq: lq.sealed = corked
		drinking = false
		return
	var pl = Net.world.player if Net.world else null
	if pl == null or not pl.has_method("get_pose"): return
	if corked: _cork_step(pl)
	var mouth := _mouth(pl)
	drinking = not corked and lq != null and float(lq.volume) > 1e-6 and mouth.is_finite() and drinks(neck_top(), neck_axis(), mouth)
	if lq: lq.sealed = corked or drinking              # drinking: it goes into me, not onto the floor
	if drinking:
		var dv := minf(float(lq.volume), DRINK_L_S * 0.001 * delta)
		lq.volume = float(lq.volume) - dv
		drunk_l += dv * 1000.0; _sip_acc += heal_for(dv * 1000.0)
		if pl.has_method("haptic"): pl.haptic("L" if _holding_hand(pl) == 0 else "R", 0.12, 0.03)
	# (rp7a) the clock runs only WHILE drinking: it used to tick idle, so the FIRST sip went out on the first drinking tick —
	# before the server's copy of the flask had synced to my mouth ('not at your mouth', the sip lost; mp/potion7a H2)
	if drinking or _sip_acc > 0.0: _sip_t += delta
	else: _sip_t = 0.0
	if _sip_t >= SIP_S and _sip_acc > 0.0:
		_sip_t = 0.0
		var amt := _sip_acc; _sip_acc = 0.0; healed_sent += amt
		if Net.damage: Net.damage.heal_request(str(flask.prop_id), amt)

## DESKTOP (W8): the "use" button on the flask I hold. Corked: the press pops the cork. Open: held = drink (see desktop_mouth_xf)
func desktop_use(pressed: bool) -> void:
	if flask == null or flask.get_meta("broken", false): desk_drink = false; return
	if not pressed: desk_drink = false; _desk_popped = false; return
	if corked:
		uncork(neck_axis() * 0.4); _desk_popped = true; desk_drink = false
		return
	desk_drink = not _desk_popped

## DESKTOP (W8): where the flask's ORIGIN + basis go so its open neck sits at the mouth of `head` (the camera), tipped
## DESK_TILT_DEG toward the face. Pure maths over the head + the flask's scale (tests feed numbers; player_flat's hold
## spring drives the flask there).
static func mouth_xf(head: Transform3D, scale := Vector3.ONE) -> Transform3D:
	var hb := head.basis.orthonormalized()
	var mouth := head.origin - hb.y * MOUTH_DOWN - hb.z * MOUTH_FWD
	var back := Vector3(hb.z.x, 0.0, hb.z.z)                         # toward the face, level
	back = back.normalized() if back.length() > 1e-4 else Vector3.BACK
	var side := Vector3.UP.cross(back).normalized()
	var up := Vector3.UP.rotated(side, deg_to_rad(DESK_TILT_DEG))      # (side = UP × back ⇒ +angle tips the neck toward the face)
	var y := up.normalized(); var x := side; var z := x.cross(y).normalized()
	var b := Basis(x * scale.x, y * scale.y, z * scale.z)            # local scale (the model's own size)
	var neck := mouth - back * DESK_FWD
	return Transform3D(b, neck - b * Vector3(NECK_XZ.x, CORK_CUT_Y, NECK_XZ.y))

func desktop_mouth_xf(head: Transform3D) -> Transform3D:
	return mouth_xf(head, flask.global_basis.get_scale() if flask else Vector3.ONE)

func _mouth(pl) -> Vector3:
	var h: Transform3D = pl.get_pose()["head"]
	return h.origin + h.basis.y.normalized() * -MOUTH_DOWN + -h.basis.z.normalized() * MOUTH_FWD

func _holding_hand(pl) -> int:
	if flask.has_method("get_picked_up_by_controller"):
		var c = flask.get_picked_up_by_controller()
		if c != null and pl.get("left") == c: return 0
	return 1

## VR: the free hand pinches the cork + pulls it out along the neck
func _cork_step(pl) -> void:
	if pl.get("rig_kind") != "vr" or not pl.has_method("_palm_pose"): return
	var free := 1 - _holding_hand(pl)
	var ctrl = pl.get("left") if free == 0 else pl.get("right")
	var grip: float = ctrl.get_float("grip") if ctrl and ctrl.has_method("get_float") else 0.0
	var hand: Vector3 = (pl._palm_pose(free) as Transform3D).origin
	var top := neck_top(); var ax := neck_axis()
	var along := (hand - top).dot(ax)
	if _pinch < 0:
		if grip >= GRIP_ON and hand.distance_to(top + ax * 0.014) <= CORK_GRAB_R: _pinch = free; _pinch_from = along
		return
	if grip < GRIP_ON * 0.7: _pinch = -1; return
	if along - _pinch_from >= PULL_M:
		var vel: Vector3 = Vector3.ZERO
		var pk = pl._pickup(free) if pl.has_method("_pickup") else null
		if pk and pk.get("_velocity_averager") != null and pk._velocity_averager.has_method("linear_velocity"): vel = pk._velocity_averager.linear_velocity()
		uncork(vel)
		if pl.has_method("haptic"): pl.haptic("L" if free == 0 else "R", 0.6, 0.06)
		_pinch = -1

## the cork comes out (every peer that sees it; the holder starts it). v = the pulling hand's velocity
func uncork(v := Vector3.ZERO) -> void:
	if not corked: return
	corked = false; pops += 1
	var lq = liquid()
	if lq: lq.sealed = false
	if _glass_mat: _glass_mat.set_shader_parameter("cut_y", CORK_CUT_Y)
	if _cork_mi:
		var at := _cork_mi.global_transform
		_cork_mi.get_parent().remove_child(_cork_mi)
		cork_body = RigidBody3D.new(); cork_body.name = "Cork"; cork_body.mass = 0.006
		cork_body.collision_layer = Layers.PROPS
		cork_body.collision_mask = Layers.WORLD | Layers.PROPS
		var cs := CollisionShape3D.new(); var cy := CylinderShape3D.new(); cy.radius = 0.012; cy.height = CORK_TOP_Y - CORK_CUT_Y
		cs.shape = cy; cs.position = Vector3(NECK_XZ.x, (CORK_CUT_Y + CORK_TOP_Y) * 0.5, NECK_XZ.y); cork_body.add_child(cs)
		cork_body.add_child(_cork_mi); _cork_mi.transform = Transform3D(Basis.from_scale(at.basis.get_scale()), Vector3.ZERO)
		cs.position *= at.basis.get_scale()                          # (a rigid body is never scaled — Jolt; the mesh carries it)
		var root: Node = Net.world if Net.world and Net.world.is_inside_tree() else flask.get_parent()
		root.add_child(cork_body)
		if flask is PhysicsBody3D: cork_body.add_collision_exception_with(flask)   # (rp7a) a popped cork never knocks its OWN flask
		cork_body.global_transform = at.orthonormalized()
		cork_body.linear_velocity = PhysSafe.vel(v + neck_axis() * 0.6, "potion.gd:uncork")
		get_tree().create_timer(30.0).timeout.connect(func(): if is_instance_valid(cork_body): cork_body.queue_free())
	_pop_sfx()
	if flask and flask.is_inside_tree() and Net.online() and flask.get("prop_id") != null and Net.damage: Net.damage.potion_uncorked(str(flask.prop_id))

## breaks.gd respawn / the server's refill: whole, full, corked again
func respawned() -> void:
	corked = true; drinking = false; drunk_l = 0.0; _pinch = -1; desk_drink = false; _desk_popped = false
	if cork_body and is_instance_valid(cork_body):
		if _cork_mi and _cork_mi.get_parent() == cork_body: cork_body.remove_child(_cork_mi)
		cork_body.queue_free()
	cork_body = null
	if _cork_mi and _cork_mi.get_parent() == null:
		var inst := _model_mi()
		if inst: inst.get_parent().add_child(_cork_mi); _cork_mi.transform = inst.transform
	if _glass_mat: _glass_mat.set_shader_parameter("cut_y", CORK_CUT_Y)
	var lq = liquid()
	if lq: lq.sealed = true

func _model_mi() -> MeshInstance3D:
	for mi in flask.find_children("*", "MeshInstance3D", true, false):
		if str(mi.name) == "flask": return mi
	return null

## the flask mesh → glass below the cut (culled backs, pre-pass, after the liquid); a second instance = the cork above it
func _style() -> void:
	var mi := _model_mi()
	if mi == null: return
	_styled = true
	var src = mi.get_active_material(0)
	var sh: Shader = load("res://scripts/potion_glass.gdshader")
	_glass_mat = ShaderMaterial.new(); _glass_mat.shader = sh; _glass_mat.render_priority = 2
	var cork_mat := ShaderMaterial.new(); cork_mat.shader = sh
	for m in [_glass_mat, cork_mat]:
		if src is BaseMaterial3D:
			m.set_shader_parameter("albedo_tex", (src as BaseMaterial3D).albedo_texture)
			m.set_shader_parameter("normal_tex", (src as BaseMaterial3D).normal_texture)
			m.set_shader_parameter("orm_tex", (src as BaseMaterial3D).roughness_texture)
	_glass_mat.set_shader_parameter("cut_y", CORK_CUT_Y); _glass_mat.set_shader_parameter("keep_above", false)
	cork_mat.set_shader_parameter("cut_y", CORK_CUT_Y); cork_mat.set_shader_parameter("keep_above", true)
	mi.material_override = _glass_mat
	var lq = liquid()
	if lq:
		for lm in lq.find_children("*", "MeshInstance3D", true, false):
			var mm = (lm as MeshInstance3D).material_override
			if mm is Material: (mm as Material).render_priority = 0
	_cork_mi = MeshInstance3D.new(); _cork_mi.name = "CorkMesh"; _cork_mi.mesh = mi.mesh; _cork_mi.material_override = cork_mat
	_cork_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.get_parent().add_child(_cork_mi); _cork_mi.transform = mi.transform
	Solid.decor(_cork_mi)
	if not corked: uncork()

func _pop_sfx() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree(): return
	var a := AudioStreamPlayer3D.new(); a.stream = load("res://assets/sfx/impact/impactGeneric_light_000.ogg"); a.pitch_scale = 2.2; a.volume_db = -6.0
	a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(a); a.global_position = neck_top(); a.play()
	a.finished.connect(a.queue_free)
