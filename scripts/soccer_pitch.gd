extends Node3D
## SOCCER (props-1108, VR-154, Zeke 11-08) — a small pitch beside the play corner: a real SIZE-5 FOOTBALL (Ø 0.22 m, 0.43 kg,
## FIFA Quality: 410–450 g, 68–70 cm round; typhomnt's CC BY model, props/soccer_ball/ASSETS.md), two small goals, low wooden
## kickboards round the touchlines, a goal counter and a scoreboard.
##
## BOUNCE (Materials/Surfaces: Godot-Jolt ADDS the two bounces; a moving thing carries e − 0.34, a hard surface 0.34): the
## ball carries BALL_E − 0.34, the pitch is TURF tagged as a hard-playing surface (Surfaces "turf": b 0.34, grippy, high rolling
## drag like real turf) ⇒ the ball comes off the pitch with e = 0.75; off the WOODEN kickboards (wood b 0.30) a little less
## (0.71); on real lawn grass (absorbent) it dies, as a real ball does on long grass.
## AIR: an inflated shell (prop.inflated: the enclosed air + the air it shoves) with the sphere drag + Magnus a model sphere gets.
## KICK: any body that hits it — a VR player's feet/legs, a hand, a thrown thing; it's a normal grabbable prop too.
##
## GOALS: the AUTHORITY (server / offline) judges: the ball's CENTRE wholly past the goal line (|x| > HALF_L + BALL_R) inside
## the mouth (|z| < GOAL_W/2, y < GOAL_H) = a goal, counted ONCE (latched until the ball is back in play, |x| < HALF_L − 0.3).
## A goal in the +X goal scores for HOME (they attack +X), in the −X goal for AWAY. GOAL_RESET_S later the ball goes back to the
## centre spot (unless someone holds it). Score → everyone by `_score_down` (on change + every 5 s for late joiners).
const HALF_L := 3.0                     ## goal line at local x = ±3 (a 6 × 4 m pitch)
const HALF_W := 2.0
const GOAL_W := 1.2                     ## mini-goal mouth (a 4 × 2 ft garden goal is 1.2 × 0.6; a bit taller here)
const GOAL_H := 0.8
const GOAL_D := 0.55
const BOARD_H := 0.18                   ## kickboards
const BALL_R := 0.11
const BALL_KG := 0.43
const BALL_E := 0.75
const GOAL_RESET_S := 3.0
const BALL_ID := "soccer_ball"
const Mats := preload("res://scripts/materials.gd")
var ball: RigidBody3D
var score := [0, 0]                     ## [HOME, AWAY]
var goals: Array = []                   ## (tests) {"side", "t", "at"} every goal counted here
var sim_t := 0.0
var _latched := false
var _reset_at := -1.0
var _bcast_t := 0.0
var _board: Label3D
var _own_bodies: Array = []

func _ready() -> void:
	var turf := StandardMaterial3D.new(); turf.albedo_color = Color(0.2, 0.48, 0.2); turf.roughness = 0.95
	var line := StandardMaterial3D.new(); line.albedo_color = Color(0.93, 0.95, 0.92); line.roughness = 0.9
	var wood := PBR.mat("wood", 1.0, Color(0.55, 0.42, 0.3))
	var white := StandardMaterial3D.new(); white.albedo_color = Color(0.95, 0.95, 0.95); white.metallic = 0.3; white.roughness = 0.4
	var net := StandardMaterial3D.new(); net.albedo_color = Color(1, 1, 1, 0.28); net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net.cull_mode = BaseMaterial3D.CULL_DISABLED; net.roughness = 1.0
	# (renderbudget RB2/RB3: ~26 separate boxes cost ~26 colour + 26 shadow draws from the temple centre) — ALL the pitch's
	# boxes are BATCHED into one mesh per material (turf, lines, wood, white, net = 5 draws; only wood + white cast shadows);
	# each box keeps its own collider (a bare StaticBody3D, surface-tagged)
	_box("turf", turf, false, Vector3(HALF_L * 2.0 + 0.3, 0.015, HALF_W * 2.0 + 0.3), Vector3(0, 0.0075, 0), "turf")
	for z in [-HALF_W, HALF_W]: _box("line", line, false, Vector3(HALF_L * 2.0, 0.002, 0.05), Vector3(0, 0.016, z), "")
	for x in [-HALF_L, 0.0, HALF_L]: _box("line", line, false, Vector3(0.05, 0.002, HALF_W * 2.0), Vector3(x, 0.016, 0), "")
	var tm := TorusMesh.new(); tm.inner_radius = 0.58; tm.outer_radius = 0.62; tm.rings = 32; tm.ring_segments = 4
	_batch("line", line, false).st.append_from(tm, 0, Transform3D(Basis().scaled(Vector3(1, 0.02, 1)), Vector3(0, 0.016, 0)))
	# kickboards (wood) round the pitch, open at the goal mouths
	for z in [-HALF_W - 0.08, HALF_W + 0.08]: _box("wood", wood, true, Vector3(HALF_L * 2.0 + 0.3, BOARD_H, 0.04), Vector3(0, BOARD_H * 0.5, z), "wood")
	for sx in [-1.0, 1.0]:
		var seg: float = (HALF_W * 2.0 - GOAL_W) * 0.5
		for sz in [-1.0, 1.0]:
			_box("wood", wood, true, Vector3(0.04, BOARD_H, seg + 0.12), Vector3(sx * (HALF_L + 0.15), BOARD_H * 0.5, sz * (GOAL_W * 0.5 + seg * 0.5 + 0.02)), "wood")
	# the two goals: posts + crossbar (white), net sides/back/roof (solid, see-through)
	for sx in [-1.0, 1.0]:
		var gx: float = sx * HALF_L
		for sz in [-1.0, 1.0]: _box("white", white, true, Vector3(0.05, GOAL_H, 0.05), Vector3(gx, GOAL_H * 0.5, sz * (GOAL_W * 0.5 + 0.025)), "metal")
		_box("white", white, true, Vector3(0.05, 0.05, GOAL_W + 0.1), Vector3(gx, GOAL_H + 0.025, 0), "metal")
		_box("net", net, false, Vector3(0.02, GOAL_H, GOAL_W), Vector3(gx + sx * GOAL_D, GOAL_H * 0.5, 0), "carpet")          # back net
		for sz in [-1.0, 1.0]: _box("net", net, false, Vector3(GOAL_D, GOAL_H, 0.02), Vector3(gx + sx * GOAL_D * 0.5, GOAL_H * 0.5, sz * GOAL_W * 0.5), "carpet")
		_box("net", net, false, Vector3(GOAL_D, 0.02, GOAL_W), Vector3(gx + sx * GOAL_D * 0.5, GOAL_H, 0), "carpet")          # roof net
	_box("white", white, true, Vector3(0.08, 1.6, 0.08), Vector3(0, 0.8, -HALF_W - 0.3), "metal")           # the scoreboard's post
	for k in _batches:
		var b: Dictionary = _batches[k]
		var mi := MeshInstance3D.new(); mi.name = "Batch_" + str(k); mi.mesh = (b.st as SurfaceTool).commit(); mi.material_override = b.mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if b.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); Solid.decor(mi)
	# the scoreboard
	_board = Label3D.new(); _board.font_size = 64; _board.pixel_size = 0.004; _board.outline_size = 12; TextBoard.board(_board)
	_board.modulate = Color(1.0, 0.9, 0.55); _board.position = Vector3(0, 1.9, -HALF_W - 0.3); _board.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(_board); _show()
	# the ball (typhomnt's model, a SPHERE collider)
	ball = RigidBody3D.new(); ball.set_script(load("res://scripts/prop.gd"))
	ball.prop_id = BALL_ID; ball.model_path = "res://props/soccer_ball/soccer_ball.glb"; ball.material_name = "rubber"
	ball.mass_kg = BALL_KG; ball.model_collider = "sphere"; ball.bounce = BALL_E - Mats.HARD_FLOOR_BOUNCE
	ball.set("mass_why", "a FIFA size-5 ball (410–450 g): an inflated shell"); ball.set("material_why", "an inflated ball bounces by its air pressure (FIFA rebound spec), not its rubber")
	ball.hollow = 0.03                                                     # a thin shell: I ≈ ⅔·m·r²
	ball.inflated = 4.0 / 3.0 * PI * pow(BALL_R, 3)
	ball.position = Vector3(0, 0.015 + BALL_R + 0.002, 0)
	add_child(ball); Props.register(ball)

var _batches := {}
func _batch(key: String, m: Material, shadow: bool) -> Dictionary:
	if not _batches.has(key):
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {"st": st, "mat": m, "shadow": shadow}
	return _batches[key]

## a box: drawn into its material's batch; solid (surface-tagged) unless surf == ""
func _box(key: String, m: Material, shadow: bool, size: Vector3, at: Vector3, surf: String) -> void:
	var bm := BoxMesh.new(); bm.size = size
	(_batch(key, m, shadow).st as SurfaceTool).append_from(bm, 0, Transform3D(Basis(), at))
	if surf == "": return
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size
	cs.shape = bs; sb.add_child(cs); sb.position = at; add_child(sb); Surfaces.tag(sb, surf); _own_bodies.append(sb)

func _authority() -> bool: return not Net.online() or Net.is_server

func _physics_process(delta: float) -> void:
	sim_t += delta
	if not _authority() or ball == null or not is_instance_valid(ball): return
	var p := to_local(ball.global_position)
	if not _latched and absf(p.x) > HALF_L + BALL_R and absf(p.z) < GOAL_W * 0.5 and p.y < GOAL_H and absf(p.x) < HALF_L + GOAL_D + 0.2:
		_latched = true
		var side := 0 if p.x > 0.0 else 1                   # +X goal ⇒ HOME scored
		score[side] += 1
		goals.append({"side": side, "t": snappedf(sim_t, 0.001), "at": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]})
		_reset_at = sim_t + GOAL_RESET_S
		_show(); _broadcast()
	elif _latched and absf(p.x) < HALF_L - 0.3:
		_latched = false; _reset_at = -1.0
	if _reset_at > 0.0 and sim_t >= _reset_at:
		_reset_at = -1.0
		if not (ball.is_picked_up() or ball.get("desktop_held") == true): kickoff()
	_bcast_t += delta
	if Net.online() and _bcast_t > 5.0: _broadcast()

## (authority) the ball back to the centre spot, still
func kickoff() -> void:
	if not _authority(): return
	Props.take_back(ball)
	ball.global_transform = Transform3D(Basis(), to_global(Vector3(0, 0.015 + BALL_R + 0.002, 0)))
	ball.linear_velocity = Vector3.ZERO; ball.angular_velocity = Vector3.ZERO; ball.sleeping = false
	Props.snap(ball)
	_latched = false

func _broadcast() -> void:
	_bcast_t = 0.0
	if Net.online() and Net.is_server: _score_down.rpc(score[0], score[1], goals.size())

@rpc("authority", "reliable")
func _score_down(home: int, away: int, n: int) -> void:
	score = [home, away]; seen_goals = n; _show()
var seen_goals := 0                     ## (tests, clients) the server's goal count as last told

func _show() -> void:
	if _board: _board.text = "HOME  %d : %d  AWAY" % [score[0], score[1]]

## (tests) everything + anything solid on the pitch area that isn't mine (a clear-floor check for the placement)
func state() -> Dictionary:
	var p := to_local(ball.global_position) if ball else Vector3.ZERO
	return {"score": score, "goals": goals, "seen_goals": seen_goals, "latched": _latched, "sim_t": snappedf(sim_t, 0.0001),
		"ball": {"local": [p.x, p.y, p.z], "world": [ball.global_position.x, ball.global_position.y, ball.global_position.z],
			"v": [ball.linear_velocity.x, ball.linear_velocity.y, ball.linear_velocity.z], "mass": ball.mass,
			"bounce": ball.physics_material_override.bounce if ball.physics_material_override else -1.0, "owner": ball.owner_peer},
		"consts": {"half_l": HALF_L, "half_w": HALF_W, "goal_w": GOAL_W, "goal_h": GOAL_H, "goal_d": GOAL_D, "ball_r": BALL_R, "ball_e": BALL_E}}

func clear_check(xf = null) -> Array:
	var q := PhysicsShapeQueryParameters3D.new(); var bs := BoxShape3D.new()
	bs.size = Vector3(HALF_L * 2.0 + 2.0 * GOAL_D + 0.6, 2.2, HALF_W * 2.0 + 0.8)
	q.shape = bs; q.collide_with_areas = false
	q.transform = Transform3D(global_basis, to_global(Vector3(0, 1.2, 0))) if xf == null else (xf as Transform3D) * Transform3D(Basis(), Vector3(0, 1.2, 0))
	q.collision_mask = Layers.WORLD | Layers.PROPS
	var ex := []
	for b in _own_bodies: ex.append(b.get_rid())
	if ball: ex.append(ball.get_rid())
	q.exclude = ex
	var out := []
	for h in get_world_3d().direct_space_state.intersect_shape(q, 32):
		var col = h.get("collider")
		out.append(str(col.get_path()) if col is Node else str(col))
	return out

## (tests, authority) place the ball / clear the score
func test_op(op: String, args: Array = []) -> Dictionary:
	if Net.online() and not Net.is_server: return {"ok": false, "error": "authority only"}
	match op:
		"place":                                 # args: local x, y, z, vx, vy, vz (local frame)
			Props.take_back(ball)
			ball.global_transform = Transform3D(Basis(), to_global(Vector3(args[0], args[1], args[2])))
			ball.linear_velocity = PhysSafe.vel(global_basis * Vector3(args[3], args[4], args[5]) if args.size() >= 6 else Vector3.ZERO, "soccer_pitch.gd:test_op")
			ball.angular_velocity = Vector3.ZERO; ball.sleeping = false; Props.snap(ball)
		"clear": score = [0, 0]; goals.clear(); _latched = false; _reset_at = -1.0; _show(); _broadcast()
		"kickoff": kickoff()
		"scan":                                  # (placement) args: [[x, z, yaw_deg], …] world spots → what's solid there
			var res := []
			for a in args: res.append({"at": a, "hits": clear_check(Transform3D(Basis(Vector3.UP, deg_to_rad(float(a[2]))), Vector3(a[0], 0, a[1])))})
			return {"ok": true, "scan": res}
	return {"ok": true, "state": state()}
