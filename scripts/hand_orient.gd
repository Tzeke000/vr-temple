extends SkeletonModifier3D
## Runs AFTER TwoBoneIK3D (which only bends upper arm + forearm and leaves the hand at its rest angle
## — broken wrists). Copies each target node's world rotation onto its hand bone, in skeleton space.
var pairs := []      # [bone_idx, Node3D target]

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null: return
	var sinv := sk.global_transform.basis.orthonormalized().inverse()
	for p in pairs:
		if not is_instance_valid(p[1]): continue
		var g := sk.get_bone_global_pose(p[0])
		sk.set_bone_global_pose(p[0], Transform3D(sinv * (p[1] as Node3D).global_transform.basis.orthonormalized(), g.origin))
