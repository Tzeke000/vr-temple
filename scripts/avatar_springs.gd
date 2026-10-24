extends SkeletonModifier3D
## SECONDARY MOTION for avatars that carry the bones (Zeke 10-24, the Bee warrior — "cool things"):
##  - SPRING CHAINS: AntennaL1.., AntennaR1.., Tail1.. (each ending in a <prefix>End leaf). Every joint is a damped
##    spring toward where the animated pose puts it, simulated in WORLD space — walking, turning, jumping and
##    crouching make them bob and sway; segment lengths stay exact (they bend, never stretch).
##  - GRABS: Net tells us "player X's hand holds chain C" (pulls_for). The joint nearest the hand at grab time is
##    pulled to that hand by a stiff, critically damped spring and the chain bends after it (FABRIK, root stays on
##    the head/hips); let go ⇒ it springs back. VISUAL ONLY: nothing here touches the wearer's colliders,
##    capsule or movement — a grab can't move them.
##  - WINGS: WingL/WingR flutter while the wearer is airborne (set_air, synced by Net.send_air): they lift out from
##    the back and beat; on landing they fold back.
## Added by AvatarBody AFTER the limb IK + hand orientation, so it reads the final posed parents.
## (Godot's SpringBoneSimulator3D does the bobbing but can't pin a chain to someone's hand — hence our own.)

const CHAINS := [["antenna_l", "AntennaL"], ["antenna_r", "AntennaR"], ["tail", "Tail"]]
## stiffness ω (rad/s) and damping ratio ζ per chain (measured by the bee suite at 60 Hz: a quick 0.3 m side-step bobs
## the antennae ~5 cm and the stinger-tail ~6 cm, both settle fully; released from a full pull they're back in ~0.6 s)
const TUNE := {"antenna_l": [18.0, 0.35], "antenna_r": [18.0, 0.35], "tail": [24.0, 0.45]}
const GRAB_W := 30.0                 ## how hard a grabbed joint follows the hand (rad/s, critically damped)
const STEP := 1.0 / 120.0
const FLAP_HZ := 9.0
const FLAP_DEG := 32.0
const SPREAD_DEG := 38.0

var chains := []                     ## [{name, bones, end, len, p, v, tgt, tgt_prev, grab_j, grab_p, grab_v}]
var wings := []                      ## [{bone, flap_axis, spread_axis}] axes in the bone's own rest frame
var pull_source: Callable            ## () -> Array of [chain_index, Vector3 hand_world] (set by AvatarBody)
var air := false
var open := 0.0                      ## 0 folded … 1 fully out (eased)
var flap_angle := 0.0                ## current beat angle (rad), for tests
var _t := 0.0
var _acc := 0.0
var _ready_sim := false

## Finds the chains/wings on this skeleton. Returns false when the avatar has none (then don't add the modifier).
func setup(sk: Skeleton3D) -> bool:
	chains.clear(); wings.clear()
	for c in CHAINS:
		var bones := PackedInt32Array()
		var i := 1
		while sk.find_bone("%s%d" % [c[1], i]) >= 0:
			bones.append(sk.find_bone("%s%d" % [c[1], i])); i += 1
		var end := sk.find_bone(c[1] + "End")
		if bones.is_empty() or end < 0: continue
		var lens := PackedFloat32Array()
		var pts := []
		for b in bones: pts.append(sk.get_bone_global_rest(b).origin)
		pts.append(sk.get_bone_global_rest(end).origin)
		for k in range(1, pts.size()): lens.append((pts[k] - pts[k - 1]).length())
		chains.append({"name": c[0], "bones": bones, "end": end, "len": lens, "p": [], "v": [], "tgt": [], "grab_j": -1,
			"grab_p": Vector3.ZERO, "grab_v": Vector3.ZERO})
	# wings: flap axis ⟂ the wing in the wing's plane-ish (d × back) — the tip swings off the back and in again;
	# spread axis = back (out of the body plane) — the tip swings out sideways, sign chosen so it goes AWAY from the body.
	var up := Vector3.UP; var right := Vector3.RIGHT
	var hb := sk.find_bone("Hips"); var hd := sk.find_bone("Head")
	var lu := sk.find_bone("LeftUpperArm"); var ru := sk.find_bone("RightUpperArm")
	if hb >= 0 and hd >= 0: up = (sk.get_bone_global_rest(hd).origin - sk.get_bone_global_rest(hb).origin).normalized()
	if lu >= 0 and ru >= 0: right = (sk.get_bone_global_rest(ru).origin - sk.get_bone_global_rest(lu).origin).normalized()
	var back := right.cross(up).normalized()
	for side in ["L", "R"]:
		var b := sk.find_bone("Wing" + side); var e := sk.find_bone("Wing%sEnd" % side)
		if b < 0 or e < 0: continue
		var rest := sk.get_bone_global_rest(b)
		var d: Vector3 = (sk.get_bone_global_rest(e).origin - rest.origin).normalized()
		var flap := d.cross(back).normalized()
		var spread := back
		var tip_rel: Vector3 = sk.get_bone_global_rest(e).origin - rest.origin
		var side_dir: Vector3 = right * (-1.0 if side == "L" else 1.0)          # away from the body on this side
		if (Basis(spread, 0.3) * tip_rel).dot(side_dir) < tip_rel.dot(side_dir): spread = -spread
		var inv := rest.basis.orthonormalized().inverse()
		wings.append({"bone": b, "flap_axis": (inv * flap).normalized(), "spread_axis": (inv * spread).normalized()})
	return not chains.is_empty() or not wings.is_empty()

func set_air(on: bool) -> void:
	air = on

## world positions of a chain's joints (+ the tip) as the simulation has them; empty before the first frame
func joints(ci: int) -> Array:
	return chains[ci]["p"] if ci < chains.size() else []

## where the animated pose wants them (world)
func targets(ci: int) -> Array:
	return chains[ci]["tgt"] if ci < chains.size() else []

func chain_index(name_: String) -> int:
	for i in chains.size(): if chains[i]["name"] == name_: return i
	return -1

## tip offset from its pose target (m) — how far a chain is deflected right now
func deflection(ci: int) -> float:
	if ci >= chains.size() or chains[ci]["p"].is_empty(): return 0.0
	return (chains[ci]["p"].back() as Vector3).distance_to(chains[ci]["tgt"].back())

## grabbable points for hands: [chain_index, world point] — mid + tip of every chain
func grab_points() -> Array:
	var out := []
	for i in chains.size():
		var p: Array = chains[i]["p"]
		if p.size() < 2: continue
		for k in range(1, p.size()): out.append([i, p[k]])
	return out

func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null: return
	var G := sk.global_transform
	var Gb := G.basis.orthonormalized()
	var Sinv := Gb.inverse()
	var Ginv := G.affine_inverse()
	delta = clamp(delta, 0.0, 0.1)
	var gs: float = G.basis.get_scale().x                 # the avatar is scaled to the player: rest lengths × this
	_t += delta
	# ---- targets from the current (posed) parents, chain bones at their rest pose locally
	var targ_xf := []
	for c in chains:
		var bones: PackedInt32Array = c["bones"]
		var par := sk.get_bone_parent(bones[0])
		var T: Transform3D = (sk.get_bone_global_pose(par) if par >= 0 else Transform3D()) * sk.get_bone_rest(bones[0])
		var xs := [T]
		for k in range(1, bones.size()):
			T = T * sk.get_bone_rest(bones[k]); xs.append(T)
		var tip: Transform3D = T * sk.get_bone_rest(c["end"])
		var tg := []
		for x in xs: tg.append(G * (x as Transform3D).origin)
		tg.append(G * tip.origin)
		targ_xf.append(xs)
		var prev: Array = c["tgt"]
		c["tgt_prev"] = prev if prev.size() == tg.size() else tg
		c["tgt"] = tg
		# first frame / teleport (root jumped > 1 m): start on the pose, at rest
		if c["p"].size() != tg.size() or (c["p"][0] as Vector3).distance_to(tg[0]) > 1.0:
			c["p"] = tg.duplicate(); c["v"] = []
			for k in tg.size(): c["v"].append(Vector3.ZERO)
	# ---- pulls (who holds what)
	var pulls := {}
	if pull_source.is_valid():
		for pr in pull_source.call():
			if pr[0] < chains.size() and pr[1] is Vector3: pulls[pr[0]] = pr[1]
	# ---- simulate in fixed sub-steps
	# targets move during the frame: each sub-step sees them interpolated (else the whole frame's motion lands in
	# one sub-step as a velocity spike)
	_acc += delta
	var n := int(_acc / STEP)
	if n > 8: n = 8; _acc = 0.0
	else: _acc -= n * STEP
	for ci in chains.size():
		var c: Dictionary = chains[ci]
		var tp: Array = c["tgt_prev"]; var tg: Array = c["tgt"]
		var tv := []
		for j in tg.size(): tv.append(((tg[j] as Vector3) - (tp[j] as Vector3)) / max(delta, 1e-4))
		for i in n:
			var f := float(i + 1) / float(n)
			var ti := []
			for j in tg.size(): ti.append((tp[j] as Vector3).lerp(tg[j], f))
			_step_chain(c, ti, tv, pulls.get(ci, null), STEP, gs)
	# ---- write the chains: each bone turns so it points at its simulated child joint
	for ci in chains.size():
		var c: Dictionary = chains[ci]
		var bones: PackedInt32Array = c["bones"]
		var p: Array = c["p"]; var tg: Array = c["tgt"]
		var xs: Array = targ_xf[ci]
		var acc_rot := Basis()                      # rotation already applied to the ancestors (world)
		for k in bones.size():
			var want_dir: Vector3 = (p[k + 1] - p[k])
			var rest_dir: Vector3 = acc_rot * (tg[k + 1] - tg[k])
			var q := Basis()
			if want_dir.length() > 1e-6 and rest_dir.length() > 1e-6:
				q = Basis(Quaternion(rest_dir.normalized(), want_dir.normalized()))
			acc_rot = q * acc_rot
			var wb: Basis = acc_rot * (Gb * (xs[k] as Transform3D).basis.orthonormalized())
			var scl: Vector3 = (xs[k] as Transform3D).basis.get_scale()
			sk.set_bone_global_pose(bones[k], Transform3D((Sinv * wb).scaled_local(scl), Ginv * (p[k] as Vector3)))
	# ---- wings
	var want_open := 1.0 if air else 0.0
	open = move_toward(open, want_open, delta * (8.0 if air else 3.5))
	var ease_open := open * open * (3.0 - 2.0 * open)
	flap_angle = deg_to_rad(FLAP_DEG) * sin(TAU * FLAP_HZ * _t) * ease_open
	for w in wings:
		var b: int = w["bone"]
		var par := sk.get_bone_parent(b)
		var T: Transform3D = (sk.get_bone_global_pose(par) if par >= 0 else Transform3D()) * sk.get_bone_rest(b)
		if ease_open <= 0.0001:
			sk.set_bone_global_pose(b, T); continue
		var r := Basis(w["spread_axis"], deg_to_rad(SPREAD_DEG) * ease_open) * Basis(w["flap_axis"], flap_angle)
		sk.set_bone_global_pose(b, Transform3D(T.basis * r, T.origin))

## one sub-step of a chain: springs toward the pose (relative damping: a chain carried at constant speed doesn't
## trail), a grabbed joint pulled to the hand, then lengths restored from the root out (+ back from the grab).
func _step_chain(c: Dictionary, tg: Array, tv: Array, hand, dt: float, gs: float) -> void:
	var p: Array = c["p"]; var v: Array = c["v"]
	var lens: PackedFloat32Array = c["len"]
	var tune: Array = TUNE.get(c["name"], [12.0, 0.35])
	var w: float = tune[0]; var k: float = w * w; var damp: float = 2.0 * float(tune[1]) * w
	var old := p.duplicate()
	p[0] = tg[0]; v[0] = Vector3.ZERO                    # the root rides the head / hips
	# grab bookkeeping
	if hand is Vector3 and c["grab_j"] < 0:
		# a grab takes hold only once the hand is actually AT the chain: the "grab" message (reliable) can beat the
		# pose that brings the grabber's hand there — without this the antenna was yanked toward their hip for a
		# moment (mp test: 0.34–0.85 m spikes on the wearer's own view)
		var best := 1; var bd := 1e9
		for j in range(1, p.size()):
			var d: float = (p[j] as Vector3).distance_to(hand)
			if d < bd: bd = d; best = j
		if bd > 0.3 * gs: hand = null
		else: c["grab_j"] = best; c["grab_p"] = p[best]; c["grab_v"] = Vector3.ZERO
	if hand is Vector3:
		# the grip point follows the hand: critically damped spring
		var gp: Vector3 = c["grab_p"]; var gv: Vector3 = c["grab_v"]
		gv += (GRAB_W * GRAB_W * (hand - gp) - 2.0 * GRAB_W * gv) * dt
		gp += gv * dt
		c["grab_p"] = gp; c["grab_v"] = gv
	else:
		c["grab_j"] = -1
	var gj: int = c["grab_j"]
	for j in range(1, p.size()):
		var a: Vector3 = k * (tg[j] - p[j]) - damp * (v[j] - tv[j])
		v[j] += a * dt
		p[j] += v[j] * dt
	# FABRIK when held: grab joint on the hand, back to the root, forward from the root (root fixed, lengths exact)
	for it in (4 if gj > 0 else 1):
		if gj > 0:
			p[gj] = c["grab_p"]
			for j in range(gj - 1, 0, -1):
				var e: Vector3 = (p[j] as Vector3) - p[j + 1]
				p[j] = p[j + 1] + (e.normalized() if e.length() > 1e-6 else Vector3.DOWN) * lens[j] * gs
		for j in range(1, p.size()):
			var d: Vector3 = p[j] - p[j - 1]
			p[j] = p[j - 1] + (d.normalized() if d.length() > 1e-6 else (tg[j] - tg[j - 1]).normalized()) * lens[j - 1] * gs
	for j in range(1, p.size()):
		v[j] = ((p[j] as Vector3) - old[j]) / dt
	c["p"] = p; c["v"] = v
