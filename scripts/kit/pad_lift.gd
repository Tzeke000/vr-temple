extends Node3D
## PAD LIFT (d7c-look-1115) — the trigger side of a LiftRide (lift_ride.gd) for any lift pad in a built world: rides are given in
## this node's LOCAL space (the builder's frame), registered on EVERY peer in world space when the node enters the tree (the server
## checks a request against the same path), and each physics tick the LOCAL player standing on a pad asks for its ride
## (LiftRide.request: server-authoritative, offline = its own authority). Like spleef_arena.gd's lift_check, generalised.
## First user: the City Hall PENTHOUSE EXPRESS (city_tallcore.gd _voss_lift).
const COOL_S := 1.5

## [{name, pts: [local feet …], r, vmax: [per leg]}]
var rides: Array = []
var _cool := 0.0

## cab (d7c-vert-1115): LiftRide's closed cabin, its door normals a / b in this node's local space ({} = the open disc)
func add(name: String, pts: Array, r: float, vmax: Array = [], cab := {}) -> void:
	rides.append({"name": name, "pts": pts, "r": r, "vmax": vmax, "cab": cab})
	if is_inside_tree(): _register(rides.back())

func _ready() -> void:
	for rd in rides: _register(rd)

func _register(rd: Dictionary) -> void:
	var cab: Dictionary = (rd.get("cab", {}) as Dictionary).duplicate()
	if not cab.is_empty():
		cab.a = (global_basis * (cab.a as Vector3)).normalized(); cab.b = (global_basis * (cab.b as Vector3)).normalized()
	LiftRide.register(rd.name, (rd.pts as Array).map(func(q): return to_global(q)), float(rd.r), 2.0, rd.vmax, cab)

func _physics_process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	if _cool > 0.0 or LiftRide.active != null or Net.world == null: return
	var me = Net.world.player
	if me == null or not me is Node3D: return
	var feet := _feet_of(me)
	for rd in rides:
		if LiftRide.on_start(rd.name, feet):
			_cool = COOL_S; LiftRide.request(rd.name); return

func _feet_of(me) -> Vector3:
	if me.has_method("get_pose"):
		var h: Vector3 = me.get_pose()["head"].origin
		return h - Vector3(0, 1.5, 0)                          # (the eye 1.5 m over the feet — LiftRide._place's bot rule too)
	return me.global_position
