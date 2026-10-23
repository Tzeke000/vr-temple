extends SkeletonModifier3D
## Runs AFTER TwoBoneIK3D (which only bends upper arm + forearm and leaves the hand at its rest angle
## — broken wrists). Copies each target node's world rotation onto its hand bone, in skeleton space,
## then SPREADS the twist: real forearms pronate/supinate, so FOREARM_SHARE of the hand's twist about
## the forearm axis goes into the forearm (no candy-wrapper pinch at the wrist), the rest stays at the
## wrist. The hand's final world rotation is unchanged.
const FOREARM_SHARE := 0.5
var pairs := []      # [hand_bone_idx, Node3D target]

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null: return
	var sinv := sk.global_transform.basis.orthonormalized().inverse()
	for p in pairs:
		if not is_instance_valid(p[1]): continue
		var hand: int = p[0]
		var fore := sk.get_bone_parent(hand)
		var want: Basis = sinv * (p[1] as Node3D).global_transform.basis.orthonormalized()     # hand, skeleton space
		var hg := sk.get_bone_global_pose(hand)
		if fore >= 0:
			var fg := sk.get_bone_global_pose(fore)
			# hand relative to forearm, vs rest → twist about the hand's own axis (+Y)
			var rel := fg.basis.orthonormalized().inverse() * want
			var d := Quaternion(sk.get_bone_rest(hand).basis.orthonormalized().inverse() * rel)
			var twist := 2.0 * atan2(d.y, d.w)
			twist = wrapf(twist, -PI, PI)
			# rotate the forearm about its own long axis by a share of that twist
			var axis := (fg.basis.orthonormalized() * Vector3.UP).normalized()
			var fb := Basis(axis, twist * FOREARM_SHARE) * fg.basis.orthonormalized()
			sk.set_bone_global_pose(fore, Transform3D(fb, fg.origin))
		sk.set_bone_global_pose(hand, Transform3D(want, hg.origin))
