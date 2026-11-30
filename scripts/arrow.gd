extends Node3D
## An ARROW in flight (research §4): flown here, not by Jolt — gravity + quadratic drag, the nose follows the velocity,
## and a ray sweeps the path every physics tick (at 45 m/s that's 0.5 m per tick; a rigid body would tunnel).
## The SHOOTER's copy judges hits (knock-down targets, pushing props it owns); every other peer flies the same arrow
## for the look. Sticks into things when fast enough and it hits roughly point-first; falls/ricochets otherwise.

const G := Vector3(0, -9.80665, 0)   # standard gravity (Earth)
const MASS := 0.03
const K_DRAG := 6.0e-5          # ½·ρ·Cd·A — FREE-FLIGHT measured drag (Meyer arXiv 1511.02250: Cd ≈ 1.94; chronographs lose
                                # ~5 fps per 10 yd). Wind-tunnel 5e-5 read low. research/bow_real_physics_2026-10-26.md §5
const S_TIP := 0.6              # a field point vs the dagger point (research: field point 0.6 in flesh, bodkin 0.5)
const MAX_IN := 0.40            # never deeper than about half the shaft
const Pierce = preload("res://scripts/pierce.gd")
const LEN := 0.72
const STICK_MIN := 8.0
const LIFE_S := 25.0
var vel := Vector3.ZERO
var shooter := 0                # peer id (0 = offline me)
var judge := false              # true on the shooter's copy
var exclude: Array[RID] = []
var _stuck := false
var item: Node = null                   ## (bowfix-1114) the real arrow_item I was shot as (judge copy): it takes my place when I stick
var _age := 0.0
var last_hit := {}              ## (tests) what it struck + how deep
var track := PackedVector3Array()   ## (tests, judge copy only) its flight path, one point per tick, capped

static var newest: Node3D = null        ## (tests) the last arrow loosed — a stuck one rides its target, so it can't be found by parent
static var made := []                    ## (tests, mp/bowshare) [speed] of every arrow made HERE (mine + copies of others'), last 16

static func make(parent: Node, from: Vector3, v: Vector3, judge_hits: bool, ex: Array[RID] = [], as_item: Node = null, as_bolt := false) -> Node3D:
	var a := Node3D.new(); a.set_script(load("res://scripts/arrow.gd"))
	if as_bolt or (as_item != null and is_instance_valid(as_item) and bool(as_item.get("bolt"))): a.bolt = true   # (lb7a/bf7a) look like a BOLT (before _ready builds it)
	if judge_hits: newest = a
	made.append(snappedf(v.length(), 0.01)); if made.size() > 16: made.pop_front()
	a.vel = v; a.judge = judge_hits; a.exclude = ex
	parent.add_child(a); a.global_position = from
	a._face()
	return a

## (lb7a-1116) a crossbow BOLT's flight: the bolt mesh at its own 0.38 m. (bf7a-1116) the other peers' copies know too: the bolt
## flag rides _arrow_up/_arrow_down (from, v, bolt) and make(..., as_bolt). Same flight model either way (MASS, drag): the look only.
var bolt := false
func _ready() -> void:
	# round 3: Zeke's Meshy target arrow (nock +Z here, tip at my origin −Z), scaled to my LEN
	var m: Node3D = load("res://props/bolt/bolt.glb" if bolt else "res://props/arrow/arrow.glb").instantiate()
	for c in m.find_children("COL_*", "MeshInstance3D", true, false): c.queue_free()
	var ln := 0.38 if bolt else LEN
	var k := 1.0 if bolt else LEN / 0.78
	m.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3.ONE * k), Vector3(0, 0, ln * 0.5))
	add_child(m); Solid.decor(m)

func _m(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.6; return m

func _face() -> void:
	if vel.length() > 0.1:
		look_at(global_position + vel, Vector3.UP if abs(vel.normalized().y) < 0.99 else Vector3.RIGHT)

func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LIFE_S: queue_free(); return
	if _stuck: return
	var from := global_position
	if judge and track.size() < 600: track.append(from)
	vel += G * delta - (K_DRAG / MASS) * vel.length() * vel * delta
	var to := from + vel * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.PROPS | Layers.REMOTE_HAND)
	q.exclude = exclude
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty():
		global_position = to; _face(); return
	global_position = h.position
	var spd := vel.length()
	if judge and OS.get_environment("IRIS_ARROWDBG") != "": print("[arrowdbg] hit %s at %s speed %.1f" % [str(h.collider.name if h.collider else "?") + "/" + str(h.collider.get_parent().name if h.collider and h.collider.get_parent() else ""), h.position, spd])
	var col: Object = h.collider
	if judge:
		if col and col.has_meta("range_target"):
			var rg = _range()
			if rg: rg.hit(int(col.get_meta("range_target")), MASS * spd, "arrow")
		elif col is RigidBody3D and "prop_id" in col and (not Net.online() or col.owner_peer == Props.my_id()):
			PhysSafe.impulse_at(col, vel * MASS, h.position - col.global_position, "arrow.gd:_physics_process")
	if col is RigidBody3D and col.has_meta("ragdoll") and (not Net.online() or Net.is_server) and not col.freeze:
		PhysSafe.impulse_at(col, vel * MASS * 2.0, h.position - col.global_position, "arrow.gd:_physics_process")     # the dummy: whoever simulates it (the server)
		var rd = col.get_parent()
		if rd and rd.has_method("hit"): rd.hit(MASS * spd, h.position)
	var n: Vector3 = h.normal
	var head_on: float = -vel.normalized().dot(n)
	# STICK by the same energy model as the blades (pierce.gd): E = ½·m·v² against the material's break-in energy E0 and
	# resistance R, scaled by the point's bluntness; stone / glass / ceramic / ice never take it (10-27, replaces a fixed
	# 8 m/s threshold + made-up depth). A 52 m/s arrow (40 J) ≈ 6 cm into pine, ~15 cm into a soft bag; bounces off stone.
	var row: Array = Pierce.row(Pierce.mat_of(col, h.position, h.get("normal")))
	var E: float = 0.5 * MASS * spd * spd
	var bites: bool = head_on > 0.5 and float(row[0]) >= 0.0 and E > float(row[0]) * S_TIP
	if bites:
		_stuck = true
		var depth: float = clampf((E - float(row[0]) * S_TIP) / (float(row[1]) * S_TIP), 0.005, MAX_IN)
		last_hit = {"mat": Pierce.mat_of(col, h.position, h.get("normal")), "E": snappedf(E, 0.1), "depth": snappedf(depth, 0.001)}
		global_position += vel.normalized() * depth
		if item != null and is_instance_valid(item) and stuck_in_world(col):   # (bowfix-1114) the real arrow takes my place: pick it up
			item.stick_at(global_position, vel); item = null; queue_free(); return
		if col is Node3D: reparent(col, true)                     # rides along (a target falling over carries it)
	else:
		vel = (vel - 2.0 * vel.dot(n) * n) * 0.3                  # a glancing / weak hit: bounce off, weaker
		global_position += n * 0.01
		if vel.length() < REST_V: _rest(col, h.position, n)

## (fix6c-1115) a RICOCHET that has run out of speed has come to rest: the flight is over. Was: it kept "bouncing" on the floor
## at ~0.4 m/s (gravity in, ×0.3 out, every tick) for its whole LIFE_S — 25 s of a jittering arrow nobody can pick up while the
## real one stayed hidden (xr/bow2 B12, the first time B10–B12 ever ran: a shot into the temple's stone floor). B&S: an arrow that
## didn't stick is the arrow, lying where it fell. On the still WORLD the real arrow lies there (as a stuck one: frozen, grabbable,
## STUCK_S ⇒ bin) and this flight hides (every peer's copy too — the item is synced); on anything else the real one is back in the
## bin and this one just lies still. Stays in the tree till LIFE_S (no physics: _stuck) so tests can read its track. Guard:
## unit/bow_fix_unit R1/R2
const REST_V := 1.5             ## m/s: a bounce slower than this = at rest
func _rest(col: Object, at: Vector3, n: Vector3) -> void:
	_stuck = true
	var world := stuck_in_world(col)
	if judge and item != null and is_instance_valid(item):
		if world and item.has_method("lie_at"):
			var f: Vector3 = -global_basis.z
			f = f - n * f.dot(n)
			if f.length() < 0.05: f = n.cross(Vector3.RIGHT if absf(n.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD)
			item.lie_at(at, f.normalized(), n)
		elif item.has_method("unstash"): item.unstash()
		item = null
	vel = Vector3.ZERO
	if world: visible = false

## (bowfix-1114) only the still WORLD keeps a picked-up-able arrow (a wall, a tree, a static target): a moving body (a prop, a
## ragdoll, a falling target) carries the flight arrow as before
static func stuck_in_world(col: Object) -> bool:
	return col is StaticBody3D or col is CSGShape3D

func _exit_tree() -> void:
	if item != null and is_instance_valid(item) and item.has_method("unstash"): item.unstash()   # never stuck: it's in the bin again
	item = null

func _range():
	return Net.world.get_node_or_null("ShootingRange") if Net.world else null
