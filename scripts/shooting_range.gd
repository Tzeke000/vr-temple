extends Node3D
## SHOOTING RANGE (Zeke 10-23: "a shooting range with targets that react and fall down on a timer before they pop
## back up whenever they're hit with a projectile — you could shoot them with your cool laser, a person could use a
## bow and arrow and have to aim like Blade & Sorcery, or throw a ball hard enough at a target that's close by").
## Local −Z = down range. Firing line at z = 0.
## · KNOCK-DOWN TARGETS: a plate on a hinge along its bottom edge. A hit with impulse ≥ HIT_J (N·s) knocks it flat
##   (away from the shooter); RESET_S later it swings back up. Detection is from the PROJECTILE side (research §5:
##   Jolt contact impulses aren't reliable): arrows/laser call hit(); thrown props cross a thin sensor in front.
## · AUTHORITY: whoever simulates the projectile reports → the server decides (target up? rate ok?) → everyone
##   animates. Scores per name on the board.
## · Iris's LASER: rig_iris "laser" → laser_shot() → hits + a beam everyone sees.
## · A BEANBAG SOFA beside the line (sit with Q / VR B).
## · (zekeanswers-1109, VR-231 — Zeke 11-09: "the same firing range we have for the bow and arrow — it's meant for ALL the
##   ranged weapons") a GLASS BOTTLE STAND down range, left of the target line, 1.2 m short of the backstop: breakables for
##   SONIC-1 (its 5 m blast — sonic_station.gd blast) and anything else. Fire at it from the firing line at x = BOTTLE_STAND.x:
##   the lane down that side clears every target plate. A blast there reaches only the range: the backstop, the left baffle,
##   the 14 m target's post and the column ring behind (all static — nothing is thrown); the bench, the bows and the balls are
##   15 m back (armory.py AR12 measures it).

const HIT_J := 0.4          # N·s: a 70 g ball thrown ~8 m/s+ (measured after its bounce), an arrow, my laser — not a gentle toss
const RESET_S := 3.0
const PLATE := Vector2(0.5, 0.5)
const LONG := [[-0.6, 5.0], [0.7, 8.0], [-0.4, 11.0], [0.5, 14.0]]     # [x, distance] down range
const CLOSE := [[-0.9, 3.0], [0.9, 4.5]]                                # small targets for thrown balls
const BOTTLE_STAND := Vector3(-1.3, 1.0, -15.4)     ## the stand top (my frame), between the left baffle (−1.9) and the 14 m target
const BOTTLE_IDS := ["range_glass_0", "range_glass_1", "range_glass_2"]
const BOTTLE_RANGE := 24.0                          ## m: drawn from the firing line (15.4 m) + margin, not across the temple
var bottles: Array = []
var targets: Array = []              # {pivot, plate, up, dist, small}
var scores := {}
var _board: Label3D

func _ready() -> void:
	_build_lane()
	var i := 0
	for t in LONG: _target(i, Vector3(t[0], 0, -t[1]), false); i += 1
	for t in CLOSE: _target(i, Vector3(t[0], 0, -t[1]), true); i += 1
	_board = Label3D.new(); _board.pixel_size = 0.002; _board.font_size = 44; _board.outline_size = 10; TextBoard.board(_board)
	_board.position = Vector3(1.9, 2.1, 0.4); _board.rotation_degrees = Vector3(0, 0, 0); _board.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(_board); _refresh_board()

func _mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; return m

func _box(size: Vector3, at: Vector3, mat: Material, solid := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b
	mi.position = at; mi.material_override = mat; add_child(mi)
	if solid: Solid.box(mi)
	else: Solid.decor(mi)
	return mi

func _build_lane() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.6, 0.45, 0.32))
	var stone := PBR.mat("sandstone", 2.0, Color(0.8, 0.76, 0.7))
	_box(Vector3(3.6, 0.01, 16.5), Vector3(0, 0.005, -8.0), _mat(Color(0.32, 0.36, 0.3), 0.95), false)    # lane mat
	_box(Vector3(3.6, 0.05, 0.05), Vector3(0, 0.03, 0.0), _mat(Color(0.9, 0.85, 0.2), 0.5), false)        # firing line
	_box(Vector3(5.0, 3.0, 0.6), Vector3(0, 1.5, -16.6), stone)                                           # backstop
	for sx in [-2.0, 2.0]: _box(Vector3(0.2, 1.0, 16.0), Vector3(sx, 0.5, -8.4), stone)                   # side baffles
	_box(Vector3(1.6, 0.06, 0.6), Vector3(-0.9, 0.9, 0.45), wood)                                         # firing bench
	for lx in [-1.6, -0.2]:
		_box(Vector3(0.06, 0.87, 0.5), Vector3(lx, 0.435, 0.45), wood)
	_props_on_bench()
	_bottle_stand(stone)
	_beanbag(Vector3(2.9, 0, 1.4))
	var sign_ := Label3D.new(); sign_.text = "SHOOTING RANGE\nknock 'em down — they pop back up"; sign_.pixel_size = 0.0025; TextBoard.board(sign_)
	sign_.font_size = 48; sign_.outline_size = 10; sign_.position = Vector3(0, 2.9, -16.25); add_child(sign_)

## throwing balls + two bows + a bin of 12 real arrows on the bench (real props, ids stable on every peer)
func _arrow_bin(at: Vector3) -> void:
	var dark := _mat(Color(0.25, 0.18, 0.12), 0.8)
	for spec in [[Vector3(0.24, 0.02, 0.18), Vector3(0, 0.01, 0)], [Vector3(0.24, 0.24, 0.015), Vector3(0, 0.12, -0.09)],
			[Vector3(0.24, 0.24, 0.015), Vector3(0, 0.12, 0.09)], [Vector3(0.015, 0.24, 0.18), Vector3(-0.12, 0.12, 0)], [Vector3(0.015, 0.24, 0.18), Vector3(0.12, 0.12, 0)]]:
		_box(spec[0], at + spec[1], dark)
	for k in 12:
		var a := RigidBody3D.new(); a.set_script(load("res://scripts/arrow_item.gd")); a.prop_id = "range_arrow_%d" % k
		var p := at + Vector3(-0.08 + (k % 4) * 0.053, 0.02 + 0.39 + 0.003, -0.05 + (k / 4) * 0.05)
		a.transform = Transform3D(Basis(), p); a.home = Transform3D(Basis(), to_global(p)) if is_inside_tree() else Transform3D(Basis(), p)
		# arrow_bin: Zeke 11-12 keep as is — the 12 arrows stand on their points in the bin and lean on each other (their fletching
		# colliders are wider than the 5 cm slots); he ruled the bin stays. The prop-settle audit skips them, listed on an info line.
		a.set_meta("propsettle_exempt", "arrow_bin: Zeke 11-12 keep as is")
		add_child(a); Props.register(a)
		a.home = a.global_transform

func _props_on_bench() -> void:
	_arrow_bin(Vector3(-0.95, 0.93, 0.45))
	for i in 2:
		var bw := RigidBody3D.new(); bw.set_script(load("res://scripts/bow.gd")); bw.prop_id = "range_bow_%d" % i
		bw.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5) * Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.55 + i * 0.3, 0.966, 0.45))   # (propguard-1112) +6 mm: 5 mm INTO the bench (PS1)
		add_child(bw); Props.register(bw)
	for i in 4:
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = "range_ball_%d" % i; p.shape_kind = "sphere"; p.material_name = "rubber"
		p.size = Vector3(0.04, 0, 0); p.color = Color.from_hsv(0.08 * i, 0.75, 0.95); p.hollow = 0.25
		p.position = Vector3(-1.5 + i * 0.12, 0.98, 0.4)
		add_child(p); Props.register(p)

## (zekeanswers-1109) the glass bottle stand (the bottles were SONIC-1's, at its station's own lane — that lane is gone)
func _bottle_stand(stone: Material) -> void:
	var st := _box(Vector3(0.9, BOTTLE_STAND.y, 0.3), Vector3(BOTTLE_STAND.x, BOTTLE_STAND.y * 0.5, BOTTLE_STAND.z), stone)
	st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in BOTTLE_IDS.size():
		var b := RigidBody3D.new(); b.set_script(load("res://scripts/prop.gd"))
		b.prop_id = BOTTLE_IDS[i]; b.shape_kind = "cylinder"; b.material_name = "glass"; b.size = Vector3(0.04, 0.26, 0)
		b.color = Color(0.45, 0.75, 0.55, 0.6); b.hollow = 0.12
		b.position = BOTTLE_STAND + Vector3(-0.3 + i * 0.3, 0.131, 0)
		add_child(b); Props.register(b); bottles.append(b)
	var nodes: Array = [st] + bottles
	_bottle_ranges(nodes)
	_bottle_ranges.call_deferred(nodes)         # prop.gd's models land deferred (_apply_vis) — catch those too
	if is_inside_tree(): get_tree().create_timer(1.0).timeout.connect(_bottle_ranges.bind(nodes))

func _bottle_ranges(nodes: Array) -> void:
	for n in nodes:
		if not is_instance_valid(n): continue
		var gs: Array = (n as Node).find_children("*", "GeometryInstance3D", true, false)
		if n is GeometryInstance3D: gs.append(n)
		for g in gs:
			(g as GeometryInstance3D).visibility_range_end = BOTTLE_RANGE; (g as GeometryInstance3D).visibility_range_end_margin = 2.0

## (tests) the bottle stand in WORLD + how many are broken
func bottle_state() -> Dictionary:
	var a := to_global(BOTTLE_STAND)
	return {"stand": [snappedf(a.x, 0.001), snappedf(a.y, 0.001), snappedf(a.z, 0.001)], "ids": BOTTLE_IDS,
		"broken": BOTTLE_IDS.filter(func(id): return Breaks.broken.has(id)).size()}

func _beanbag(at: Vector3) -> void:
	var fabric := _mat(Color(0.55, 0.2, 0.32), 0.95)
	var seat := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.55; sm.height = 0.8
	seat.mesh = sm; seat.scale = Vector3(1.0, 0.62, 0.95); seat.position = at + Vector3(0, 0.25, 0); seat.material_override = fabric
	add_child(seat); Solid.decor(seat)
	var back := MeshInstance3D.new(); var bsm := SphereMesh.new(); bsm.radius = 0.45; bsm.height = 0.9
	back.mesh = bsm; back.scale = Vector3(1.1, 0.9, 0.55); back.position = at + Vector3(0, 0.5, 0.35); back.material_override = fabric
	add_child(back); Solid.decor(back)
	# solid: a soft-looking seat top at 0.42 m (Seats finds it) + the backrest
	var sb := StaticBody3D.new(); sb.position = at
	var c1 := CollisionShape3D.new(); var b1 := BoxShape3D.new(); b1.size = Vector3(0.9, 0.42, 0.8); c1.shape = b1; c1.position = Vector3(0, 0.21, -0.05); sb.add_child(c1)
	var c2 := CollisionShape3D.new(); var b2 := BoxShape3D.new(); b2.size = Vector3(0.9, 0.75, 0.3); c2.shape = b2; c2.position = Vector3(0, 0.45, 0.42); sb.add_child(c2)
	add_child(sb)

func _target(i: int, at: Vector3, small: bool) -> void:
	var size := PLATE * (0.7 if small else 1.0)
	var steel := _mat(Color(0.35, 0.37, 0.4), 0.4); steel.metallic = 0.8
	var post_h := 0.55 if small else 0.95
	_box(Vector3(0.12, post_h, 0.12), at + Vector3(0, post_h * 0.5, 0.18), steel)                         # stand
	var pivot := Node3D.new(); pivot.position = at + Vector3(0, post_h, 0); add_child(pivot)              # hinge = bottom edge
	var plate := AnimatableBody3D.new(); plate.collision_layer = Layers.WORLD; plate.collision_mask = 0
	plate.set_meta("range_target", i)
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(size.x, size.y, 0.04); cs.shape = bs
	cs.position = Vector3(0, size.y * 0.5, 0); plate.add_child(cs); pivot.add_child(plate)
	var face := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(size.x, size.y, 0.04)
	face.mesh = bm; face.position = Vector3(0, size.y * 0.5, 0); face.material_override = _mat(Color(0.92, 0.9, 0.85), 0.6)
	plate.add_child(face); Solid.decor(face)
	for k in 3:                                                 # bullseye rings facing the shooter (+Z)
		var ring := MeshInstance3D.new(); var cyl := CylinderMesh.new()
		cyl.top_radius = size.x * (0.42 - k * 0.13); cyl.bottom_radius = cyl.top_radius; cyl.height = 0.005
		ring.mesh = cyl; ring.rotation_degrees = Vector3(90, 0, 0); ring.position = Vector3(0, size.y * 0.5, 0.021 + k * 0.001)
		ring.material_override = _mat([Color(0.85, 0.12, 0.12), Color(0.95, 0.95, 0.92), Color(0.85, 0.12, 0.12)][k], 0.5)
		plate.add_child(ring); Solid.decor(ring)
	# thrown things: a thin sensor just in front of the plate (it doesn't touch their motion)
	var sensor := Area3D.new(); sensor.collision_layer = 0; sensor.collision_mask = Layers.PROPS | Layers.HELD
	var scs := CollisionShape3D.new(); var sbs := BoxShape3D.new(); sbs.size = Vector3(size.x, size.y, 0.06); scs.shape = sbs
	scs.position = Vector3(0, size.y * 0.5, 0.06); sensor.add_child(scs); plate.add_child(sensor)
	sensor.body_entered.connect(func(b): _on_sensor(i, b))
	targets.append({"pivot": pivot, "plate": plate, "up": true, "dist": -at.z, "small": small})

## a thrown prop crossing the sensor. Only the peer that SIMULATES the prop judges it (its velocity is real there).
func _on_sensor(i: int, b: Node) -> void:
	if OS.get_environment("IRIS_RANGEDBG") != "": print("[rangedbg] sensor %d <- %s v=%s up=%s" % [i, b.name, b.get("linear_velocity"), targets[i].up])
	if not ("prop_id" in b) or not targets[i].up: return
	var mine: bool = not Net.online() or b.owner_peer == Props.my_id() or (Net.is_server and b.owner_peer == 1)
	if not mine: return
	var n: Vector3 = targets[i].plate.global_transform.basis.z           # the face looks back up range (+Z)
	var j: float = b.mass * abs(b.linear_velocity.dot(n))   # the sensor often reports the step AFTER the bounce, when the
	                                                         # velocity has flipped — |v·n| is the same speed either way
	hit(i, j, str(b.prop_id))

## ---------- hits: projectile side → server → everyone ----------
func hit(i: int, impulse: float, what := "") -> void:
	if i < 0 or i >= targets.size() or not targets[i].up or impulse < HIT_J: return
	if Net.online() and not Net.is_server: _hit_up.rpc_id(1, i, impulse); return
	_server_hit(i, impulse, _my_name())

func _my_name() -> String:
	if Net.world and Net.world.player and "display_name" in Net.world.player: return str(Net.world.player.display_name)
	return "me"

@rpc("any_peer", "reliable")
func _hit_up(i: int, impulse: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "shots") or i < 0 or i >= targets.size() or not is_finite(impulse) or impulse < HIT_J: return
	_server_hit(i, impulse, str(Net.names[id]))

func _server_hit(i: int, _impulse: float, who: String) -> void:
	if not targets[i].up: return
	scores[who] = int(scores.get(who, 0)) + 1
	if Net.online() and Net.is_server: _down.rpc(i, who, scores)
	_apply_down(i, who, scores)

@rpc("authority", "reliable")
func _down(i: int, who: String, sc: Dictionary) -> void:
	_apply_down(i, who, sc)

func _apply_down(i: int, who: String, sc: Dictionary) -> void:
	var t: Dictionary = targets[i]
	if not t.up: return
	t.up = false; scores = sc.duplicate(); _refresh_board()
	var tw := create_tween()
	tw.tween_property(t.pivot, "rotation:x", deg_to_rad(-88.0), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(t.pivot, "rotation:x", deg_to_rad(-80.0), 0.08)                     # a little bounce on the ground
	tw.tween_property(t.pivot, "rotation:x", deg_to_rad(-88.0), 0.1)
	tw.tween_interval(RESET_S)
	tw.tween_property(t.pivot, "rotation:x", 0.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): t.up = true)
	print("[range] target %d down (%s)" % [i, who])

func _refresh_board() -> void:
	if scores.is_empty(): _board.text = "RANGE — hits\n(none yet)"; return
	var names := scores.keys(); names.sort_custom(func(a, b): return int(scores[a]) > int(scores[b]))
	var lines := ["RANGE — hits"]
	for n in names.slice(0, 6): lines.append("%s  %d" % [n, scores[n]])
	_board.text = "\n".join(lines)

## ---------- arrows: the shooter flies + judges its own; everyone else flies a copy for the look ----------
## (bf7a-1116, list 7A) `bolt` rides the arrow messages: a crossbow BOLT flies as a bolt on EVERY peer, not only the shooter's
## (before: the others saw an arrow until it stuck). Look only — same flight model. The server keeps the flag only from a peer that
## owns a crossbow (bolt_allowed); a spoofed flag is stripped (the shot still flies, as an arrow), never the shot rejected.
func fire_arrow(from: Vector3, v: Vector3, ex: Array[RID] = [], item: Node = null, bolt := false) -> void:
	if OS.get_environment("IRIS_ARROWDBG") != "": print("[arrowdbg] fire from %s v %s (%.1f m/s)" % [from, v, v.length()])
	bolt = is_bolt(item, bolt)
	var Arrow = load("res://scripts/arrow.gd")
	var a: Node3D = Arrow.make(self, from, v, true, ex, item, bolt)    # (lb7a) a bolt flies as a bolt
	if item != null and is_instance_valid(item): a.item = item          # (bowfix-1114) it sticks as the real, pick-up-able arrow
	if Net.online():
		if Net.is_server: _arrow_down.rpc(from, v, bolt)
		else: _arrow_up.rpc_id(1, from, v, bolt)
	_trim_arrows()

## (bf7a) a bolt item (arrow_item.as_bolt) or the caller says so (the crossbow's desktop virtual bolt has no item)
static func is_bolt(item: Node, bolt := false) -> bool:
	return bolt or (item != null and is_instance_valid(item) and bool(item.get("bolt")))

## (bf7a) the server's check on a client's bolt flag: only a peer that owns (holds / last held) a crossbow shoots bolts
func bolt_allowed(id: int) -> bool:
	if not is_inside_tree(): return false
	for xb in get_tree().get_nodes_in_group("crossbow"):
		if int(xb.get("owner_peer")) == id: return true
	return false

const NO_EX: Array[RID] = []    ## make() wants Array[RID] — an untyped [] literal fails the call (bow.gd's lesson; bf7a's unit caught it)

@rpc("any_peer", "unreliable_ordered")
func _arrow_up(from: Vector3, v: Vector3, bolt: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "shots") or not from.is_finite() or not v.is_finite() or v.length() > 65.0: return
	bolt = bolt and bolt_allowed(id)                                  # (bf7a) no crossbow ⇒ it flies as an arrow
	load("res://scripts/arrow.gd").make(self, from, v, false, NO_EX, null, bolt)   # the server flies it too (no judging)
	for other in Net.names.keys(): if other != id: _arrow_down.rpc_id(other, from, v, bolt)

@rpc("authority", "unreliable_ordered")
func _arrow_down(from: Vector3, v: Vector3, bolt: bool) -> void:
	load("res://scripts/arrow.gd").make(self, from, v, false, NO_EX, null, bolt); _trim_arrows()

## ---------- bow draw, seen by everyone (string pulled back, arrow on it) ----------
## The holder (the bow's owner) reports [loaded, draw metres] ~12 Hz while an arrow is on; the server relays.
func bow_state(bow_id: String, on: bool, draw: float) -> void:
	if not Net.online(): return
	if Net.is_server: _bow_down.rpc(bow_id, on, draw)
	else: _bow_up.rpc_id(1, bow_id, on, draw)

@rpc("any_peer", "unreliable_ordered")
func _bow_up(bow_id: String, on: bool, draw: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "bow") or not is_finite(draw): return
	var b = Props._props.get(bow_id)
	if b == null or not b.has_method("show_remote") or b.owner_peer != id: return
	draw = clamp(draw, 0.0, b.DRAW_MAX)
	for other in Net.names.keys(): if other != id: _bow_down.rpc_id(other, bow_id, on, draw)

@rpc("authority", "unreliable_ordered")
func _bow_down(bow_id: String, on: bool, draw: float) -> void:
	var b = Props._props.get(bow_id)
	if b and b.has_method("show_remote") and b.owner_peer != Props.my_id(): b.show_remote(on, draw)

## OFFLINE TESTS: the newest arrow's state + flight path (bowphys.py checks drop/time/speed against real archery data)
func last_arrow() -> Dictionary:
	var a = load("res://scripts/arrow.gd").newest
	if a == null or not is_instance_valid(a): return {}
	var tr := []
	for q in a.track: tr.append([snappedf(q.x, 0.001), snappedf(q.y, 0.001), snappedf(q.z, 0.001)])
	return {"at": [a.global_position.x, a.global_position.y, a.global_position.z], "v": a.vel.length(), "stuck": a._stuck, "hit": a.last_hit,
		"track": tr, "dt": 1.0 / Engine.physics_ticks_per_second}

func _trim_arrows() -> void:
	var arrows := find_children("*", "Node3D", true, false).filter(func(n): return n.get_script() and str(n.get_script().resource_path).ends_with("arrow.gd"))
	while arrows.size() > 40: arrows.pop_front().queue_free()

## ---------- Iris's laser + the laser guns (physics + heat: laser_gun.gd) ----------
## From `from` toward `at`: the first solid thing it meets within the beam's life (LaserGun.MAX_RANGE — past that the
## pulse has dissipated: no hit). A target plate goes down (2 N·s × the energy left); a prop I own gets the same nudge.
## Everyone sees it; `src` names the gun ("iris" = my pistol, "prop:ID" = a laser-gun prop, "" = my eye-laser) and
## `heat_lv`/`over` its heat right after this shot ⇒ every copy of that gun shows the same gauge.
const LaserGun := preload("res://scripts/laser_gun.gd")
func laser_shot(from: Vector3, at: Vector3, exclude: Array[RID], src := "", heat_lv := -1.0, over := false) -> Dictionary:
	var dir := (at - from).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * LaserGun.MAX_RANGE, Layers.WORLD | Layers.PROPS)
	q.exclude = exclude
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	var end: Vector3 = h.position if not h.is_empty() else from + dir * LaserGun.MAX_RANGE
	var d := from.distance_to(end)
	var e := LaserGun.energy_at(d)
	var hit_i := -1
	if not h.is_empty() and h.collider and h.collider.has_meta("range_target"):
		hit_i = int(h.collider.get_meta("range_target")); hit(hit_i, 2.0 * LaserGun.delivered(d, 0.25), "laser")
	elif not h.is_empty() and h.collider is RigidBody3D and "prop_id" in h.collider and h.collider.owner_peer == Props.my_id():
		PhysSafe.impulse_at(h.collider, dir * 2.0 * e, h.position - h.collider.global_position, "shooting_range.gd:laser_shot")   # it pushes what it hits (if I own it)
	show_beam(from, end, not h.is_empty(), src)
	if Net.online() and not Net.is_server: _beam_up.rpc_id(1, from, end, not h.is_empty(), src, heat_lv, over)
	return {"hit_target": hit_i, "end": [snappedf(end.x, 0.01), snappedf(end.y, 0.01), snappedf(end.z, 0.01)], "dist_m": snappedf(d, 0.1),
		"energy": snappedf(e if not h.is_empty() else 0.0, 0.001), "spot_mm": snappedf(LaserGun.spot_radius(d) * 1000.0, 0.1), "hit_something": not h.is_empty()}

@rpc("any_peer", "unreliable")
func _beam_up(from: Vector3, to: Vector3, struck: bool, src: String, heat_lv: float, over: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "shots") or not from.is_finite() or not to.is_finite() or from.distance_to(to) > LaserGun.MAX_RANGE + 1.0: return
	if src.length() > 48 or not is_finite(heat_lv): return
	if src == "iris" and str(Net.names[id]) != "Iris": return        # only I fire my pistol
	if src.begins_with("prop:"):
		var p = Props._props.get(src.substr(5))
		if p == null or p.owner_peer != id: return                    # only the one holding a gun fires it
	_apply_gun_heat(id, src, heat_lv, over)
	for other in Net.names.keys(): if other != id: _beam_down.rpc_id(other, id, from, to, struck, src, heat_lv, over)

@rpc("authority", "unreliable")
func _beam_down(id: int, from: Vector3, to: Vector3, struck: bool, src: String, heat_lv: float, over: bool) -> void:
	show_beam(from, to, struck, src)
	_apply_gun_heat(id, src, heat_lv, over)

## the shooter's heat → my copy of their gun (my pistol on my remote eye; a prop's own gauge)
func _apply_gun_heat(id: int, src: String, heat_lv: float, over: bool) -> void:
	if heat_lv < 0.0: return
	if src == "iris" and Net._remotes.has(id):
		var ra = Net._remotes[id]
		ra.set_meta("iris_gun_heat", [heat_lv, over, Time.get_ticks_msec() / 1000.0])   # (bots/server: no eye to draw on)
		if ra.iris and ra.iris.has_method("remote_heat"): ra.iris.remote_heat(heat_lv, over)
	elif src.begins_with("prop:"):
		var p = Props._props.get(src.substr(5))
		if p and p.has_method("remote_heat") and p.owner_peer != Props.my_id(): p.remote_heat(heat_lv, over)

func show_beam(from: Vector3, to: Vector3, struck := true, src := "") -> void:
	if from.distance_to(to) < 0.01: return
	# my eye-laser stays rose; the guns are cyan
	LaserGun.beam_fx(self, from, to, struck, Color(1.0, 0.3, 0.4) if src == "" else LaserGun.BEAM_COLOR)


