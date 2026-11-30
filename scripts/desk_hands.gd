extends RefCounted
## DESKTOP HANDS — what desk_fire.gd / desk_water.gd share (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D). Spec
## profiles/vr_temple/specs/desktop_8f_2026-11-22.md §3: "the desktop player's procedural hands REALLY MOVE (to the palm-merge
## point, the hip …) so the streamed hand pose matches what the server checks, and VR players SEE what the desktop player does".
##
## HOOK USED (flagged in the D2 report): player_flat.test_hands — {"left"/"right": Vector3 offset from the head in the yaw frame,
## x right, y up, z back}; get_pose() already streams an arm placed there (earthE3-1114 added it for tests; it is the only
## "place this hand" seam player_flat has, and D1's hooks-only rule keeps me out of player_flat). Only the keys THIS object set
## are ever cleared, so a test that places an arm itself keeps it. Rigs without it (unit stubs) simply don't move.

var rig
var _mine := {}                          ## side → true: the test_hands entries I placed

func _init(r = null) -> void: rig = r

const SIDES := ["left", "right"]
static func side_of(i: int) -> String: return "left" if i == 0 else "right"
static func idx_of(slot: String) -> int: return 0 if slot == "left" else 1

## place hand i at a yaw-frame offset from the head (null = back to the rig's own rest / held arms)
func place(i: int, off) -> void:
	if rig == null or not ("test_hands" in rig): return
	_pose_f = -1                                                   # a moved hand: the cached pose is stale
	var s := side_of(i)
	if off == null:
		if _mine.has(s): rig.test_hands.erase(s); _mine.erase(s)
		return
	rig.test_hands[s] = off
	_mine[s] = true

## place hand i AT a world point (converted to the yaw-frame offset get_pose streams)
func place_world(i: int, world: Vector3) -> void:
	var yaw = rig.get("_yaw") if rig != null else null
	var body := Transform3D(Basis(Vector3.UP, float(yaw if yaw != null else 0.0)), head().origin)
	place(i, body.affine_inverse() * world)

func clear() -> void:
	for i in 2: place(i, null)

## where hand i is right now (world) — what get_pose streams; a stub rig without get_pose: in front of the head
var _pose := {}                           ## get_pose() cached for one physics frame (a handler asks for the palms many times a tick)
var _pose_f := -1
func palm(i: int) -> Vector3:
	if rig != null and rig.has_method("get_pose"):
		var f := Engine.get_physics_frames()
		if f != _pose_f or _pose.is_empty(): _pose = rig.get_pose(); _pose_f = f
		return (_pose[side_of(i)] as Transform3D).origin
	return head().origin + look() * 0.45 + Vector3(-0.2 if i == 0 else 0.2, -0.3, 0.0)

func head() -> Transform3D:
	var c = rig.get("_cam") if rig != null else null
	if c != null and is_instance_valid(c): return (c as Node3D).global_transform
	if rig is Node3D: return Transform3D(Basis(), (rig as Node3D).global_position + Vector3(0, 1.6, 0))
	return Transform3D(Basis(), Vector3(0, 1.6, 0))

## where I look (the crosshair line)
func look() -> Vector3: return -head().basis.z.normalized()

func body_v() -> Vector3:
	if rig != null and "velocity" in rig: return rig.velocity
	return Vector3.ZERO

func on_floor() -> bool:
	return rig == null or not rig.has_method("is_on_floor") or rig.is_on_floor()

## WASD as a horizontal world direction (the rig's yaw), ZERO = none
func wish() -> Vector3:
	if rig == null or not (rig is Node3D): return Vector3.ZERO
	var b: Basis = (rig as Node3D).global_transform.basis
	var d := Vector3.ZERO
	if Keybinds.held("forward"): d -= b.z
	if Keybinds.held("back"): d += b.z
	if Keybinds.held("left"): d -= b.x
	if Keybinds.held("right"): d += b.x
	d.y = 0.0
	return d.normalized() if d.length() > 1e-3 else Vector3.ZERO

func gravity() -> Vector3:
	var g = rig.get("_gravity") if rig != null else null
	return Vector3(0, -float(g if g != null else 9.8), 0)

func status_mult() -> float:
	if rig != null and rig.has_method("status_mult"): return float(rig.status_mult())
	if Net.powers and Net.powers.get("status") != null and Net.powers.status.has_method("my_mult"): return float(Net.powers.status.my_mult())
	return 1.0

## the D3 COUNTERS (catch / return / parry / control for fire + water — spec §8 row D3; D3's scripts/desk_counter.gd, its API per
## deskearth8f's note 11-22 15:03: new() · setup(bend, rig, element) · press(slot, action) -> bool (true = it was a counter: eaten)
## · release(slot, action, held_s) -> bool · tick(delta) · locked(slot) · stance_off() · hud_into(d)). No file yet = null (inert).
const COUNTER_PATH := "res://scripts/desk_counter.gd"
static func make_counter(bend, rig, element: String):
	if not ResourceLoader.exists(COUNTER_PATH): return null
	var c = load(COUNTER_PATH).new()
	if c.has_method("setup"): c.setup(bend, rig, element)
	return c
