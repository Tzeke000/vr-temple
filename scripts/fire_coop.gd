extends "res://scripts/coop_cast.gd"
## FIRE CO-OP MERGE (fire-1112, list: VR-241) — since 6C ice W5 the coordinator itself is ELEMENT-NEUTRAL (coop_cast.gd, every
## rule unchanged); this file names FIRE's part: its ball sizes (fire_power BALL_R) and its throw (fire_power.throw_velocity),
## and keeps the cross-player JET grouping (fire only). Release agreement knobs stay OFF (fire's behaviour is exactly as before).

const F := preload("res://scripts/fire_power.gd")

func _ball_r(tier: int) -> float: return float(F.BALL_R[F.tier_key(tier)])
func _throw_v(hand_v: Vector3, tier: int) -> Vector3: return F.throw_velocity(hand_v, tier)

# ---------------------------------------------------------------- jets across players (spec "Flame jets": "wider and
## longer combined flame, including across players"; 3 hands keep the 2-hand reach; 4 = 20 ft + a strong push)
const JET_MERGE_M := 0.254              ## D-JETMERGE: two jets' palms within this (≈ 6 in; same as the own-hands combine) …
const JET_ALIGN_COS := 0.8              ## … AND aimed within ~37° of each other combine. Pulling apart = independent again.

## flames: "id:hand" -> {id, mode, at, dir, n} (fire_casts.flames). Returns the JET groups: [{keys, n, at, dir}] — one per
## combined jet (a lone jet is a group of one). n = hands (a player's own combined jet already counts its 2). Deterministic
## (sorted keys, union of every close + aligned pair).
static func group_jets(flames: Dictionary) -> Array:
	var ks: Array = []
	for k in flames: if str(flames[k].get("mode", "")) == "JET": ks.append(k)
	ks.sort()
	var root := {}
	for k in ks: root[k] = k
	var find := func(x):
		while root[x] != x: x = root[x]
		return x
	for a in ks.size():
		for b in range(a + 1, ks.size()):
			var fa: Dictionary = flames[ks[a]]; var fb: Dictionary = flames[ks[b]]
			if (fa.at as Vector3).distance_to(fb.at) > JET_MERGE_M: continue
			if (fa.dir as Vector3).normalized().dot((fb.dir as Vector3).normalized()) < JET_ALIGN_COS: continue
			var ra = find.call(ks[a]); var rb = find.call(ks[b])
			if ra != rb: root[rb] = ra
	var groups := {}
	for k in ks:
		var r = find.call(k)
		if not groups.has(r): groups[r] = []
		groups[r].append(k)
	var out: Array = []
	for r in groups:
		var g: Array = groups[r]
		var n := 0; var at := Vector3.ZERO; var dir := Vector3.ZERO
		for k in g: n += int(flames[k].get("n", 1)); at += flames[k].at; dir += (flames[k].dir as Vector3).normalized()
		out.append({"keys": g, "n": mini(n, 4), "at": at / float(g.size()), "dir": dir.normalized() if dir.length() > 0.01 else (flames[g[0]].dir as Vector3)})
	return out
