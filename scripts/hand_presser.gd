extends Node3D
## The pressing volume of a VR hand: a capsule from the palm out past the fingertips (aim pose:
## -Z points forward). press_button.gd reads every node in group "hand_presser".
var radius := 0.045
var controller: XRController3D
var palm: Node3D                         ## the tracked PALM pose (rig_xr palm_l/palm_r): fingers along its −Z
## (field test 10-26 P1 "buttons trigger ~3 in before the fingertip reaches"): the old capsule ran 16.5 cm out from the
## controller's AIM point (−0.12 m + 4.5 cm radius) — a real pointing fingertip is ~9.5 cm from the PALM centre. With a
## palm pose the press volume is now palm centre → fingertip, finger-thick.
const FINGER_M := 0.095
const FINGER_R := 0.016

func _ready() -> void:
	add_to_group("hand_presser")

var finger_box: Node                     ## (fingercol-1114) the hand's FingerBox: the press tip follows the folding finger slab

func get_segment() -> Array:
	if palm and is_instance_valid(palm) and palm.global_transform.origin != Vector3.ZERO:   # (no palm pose on SteamVR: rig_xr
		# keeps palm_l/palm_r posed from the grip — _palm_follow_grip — so it's always valid once tracking starts)
		radius = FINGER_R
		var t: Transform3D = palm.global_transform
		var e := Vector3(0, 0, -FINGER_M + FINGER_R)
		# (7A) no slab but a measured drawn tip: press at THAT tip (the constant 9.5 cm sank the finger to the 2nd knuckle)
		if finger_box and is_instance_valid(finger_box) and float(finger_box.reach) > 0.0 and FingerBox.REACH_ON:
			e = Vector3(0, 0, -float(finger_box.reach) + FINGER_R)
		# (fingercol-1114, DK-48) the tip rides the FOLDING finger slab (finger_box.gd), on the tracked palm as before: open /
		# pointing = exactly the old 9.5 cm fingertip; a fist folds it into the palm, so a fist where a fingertip would press
		# doesn't. (The slab's thickness offset behind the palm is left out: an open hand presses where it always did.)
		if finger_box and is_instance_valid(finger_box) and FingerBox.ENABLED and not (finger_box.cur as Dictionary).is_empty():
			var tp: Vector3 = finger_box.cur.tip; var pv: Vector3 = finger_box.cur.pivot
			e = tp - (tp - pv).normalized() * FINGER_R - Vector3(pv.x, 0, 0)   # (7A) − the press RADIUS (unscaled, = `radius`): the capsule's far face IS the tip
		return [t.origin, t * e]
	radius = 0.03
	return [to_global(Vector3(0, 0, 0.02)), to_global(Vector3(0, 0, -0.05))]

func buzz() -> void:
	var k := float(Settings.get_value("comfort", "haptics"))
	if controller and k > 0.0: controller.trigger_haptic_pulse("haptic", 0.0, clamp(0.6 * k, 0.0, 1.0), 0.08, 0.0)
