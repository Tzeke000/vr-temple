extends "res://scripts/prop.gd"
## DJ HEADPHONES (Zeke's Meshy model, 10-24 round 3). A normal prop — grab, carry, throw — that you can WEAR: there's no head
## slot in the avatars, so the HEAD is a socket of its own: let go of them within WEAR_M of your own head and they snap onto
## it (over the ears) and ride there; grab them again to take them off. The wearer simulates them (they stay that player's,
## Props never hands worn things back to the server) and streams the pose, so everyone sees them on that head.
const WEAR_M := 0.28
const ON_HEAD := Transform3D(Basis(), Vector3(0, -0.035, 0.06))   ## the cups' centre from the eyes: a little down + back
var worn := false
var wears := 0                 ## (tests)

func _ready() -> void:
	super._ready()
	dropped.connect(func(_p): _maybe_wear())

func _head():
	var pl = Net.world.player if Net.world else null
	if pl == null or not pl.has_method("get_pose"): return null
	return pl.get_pose()["head"]

## let go of them at my head ⇒ wear them (also called by my desktop/bot release and the tests)
func _maybe_wear() -> void:
	var h = _head()
	if h == null or worn: return
	if (h as Transform3D).origin.distance_to(global_position) > WEAR_M: return
	worn = true; docked = true; wears += 1
	set_physics_process(true)                    # (prop.gd switches its physics tick off while it's idle — I need it to follow)
	collision_layer = Layers.HELD; collision_mask = 0   # worn: they push nothing (on my head they blocked my own body), but hands can still grab them
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	global_transform = (h as Transform3D) * ON_HEAD
	Impacts.play(global_position, "plastic", 0.6, 0.1, 0.05)

func take_off() -> void:
	if not worn: return
	worn = false; docked = false
	collision_layer = original_collision_layer; collision_mask = original_collision_mask
	if is_picked_up(): collision_layer = Layers.HELD
	if not is_picked_up() and not desktop_held: Props._apply_owner(self, owner_peer)

func _physics_process(delta: float) -> void:
	if worn:
		if is_picked_up() or desktop_held: take_off()
		elif Net.online() and owner_peer != Props.my_id(): worn = false        # someone else's (their stream moves them)
		else:
			var h = _head()
			if h != null:
				var want: Transform3D = (h as Transform3D) * ON_HEAD
				if not want.is_equal_approx(global_transform): global_transform = want
			return
	super._physics_process(delta)
