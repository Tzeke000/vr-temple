extends Node3D
## AMMO CRATE (d7c-ammo-1115, DEPLOY 7C part 1) — the pickup: a crate on a plinth with FOUR touch pads on its lid: S · M · L · E.
## Touch a pad with either hand ⇒ the SERVER adds one box of that pool to YOUR pool (ammo_pools.gd BOX: S +40 · M +60 · L +15 ·
## E-S +20, capped at CAP), then that pad rests for you for COOLDOWN_S. BONELAB's pickups are boxes you touch; ours stay put (a
## shared crate in a sandbox room — nothing to respawn, nothing to fight over). The server reads hands from ITS OWN copy of each
## player (remote avatar poses) — a client never claims a pickup. Offline: my own hands, I am the server.
## The first one stands at the SONIC-1 station in the armory (sonic_station.gd CRATE_AT); arena modes will place their own later.
const AmmoPools := preload("res://scripts/ammo_pools.gd")
const PADS := [["s", "S", Color(0.95, 0.8, 0.3)], ["m", "M", Color(0.4, 0.85, 0.4)], ["l", "L", Color(0.9, 0.35, 0.3)], ["es", "E", Color(0.35, 0.85, 1.0)]]
const SIZE := Vector3(0.56, 0.78, 0.36)      ## the crate on its plinth (m): lid at waist height
const PAD := Vector3(0.11, 0.02, 0.14)
const PAD_R := 0.11                         ## a hand within this of a pad's top = touching it
const COOLDOWN_S := 3.0
var _t := 0.0
var _tick := 0.0
var _cd := {}                                ## "peer:pool" -> sim time it's ready again
var gives: Array = []                        ## (tests) [{by, pool, took}]

func _ready() -> void:
	add_to_group("ammo_crate")
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = SIZE; mi.mesh = bm; mi.name = "Crate"
	mi.position = Vector3(0, SIZE.y * 0.5, 0)
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.28, 0.3, 0.24); mat.roughness = 0.8; mi.material_override = mat
	add_child(mi); Solid.box(mi)
	for k in PADS.size():
		var p := MeshInstance3D.new(); var pb := BoxMesh.new(); pb.size = PAD; p.mesh = pb; p.name = "Pad_" + str(PADS[k][1])
		p.position = pad_local(k) - Vector3(0, PAD.y * 0.5, 0)
		var pm := StandardMaterial3D.new(); pm.albedo_color = PADS[k][2]; pm.emission_enabled = true; pm.emission = PADS[k][2]
		pm.emission_energy_multiplier = 0.6; p.material_override = pm; add_child(p)
		var l := Label3D.new(); l.text = "%s\n+%d" % [PADS[k][1], int(AmmoPools.BOX[PADS[k][0]])]; l.font_size = 28; l.pixel_size = 0.0012
		l.outline_size = 6; TextBoard.board(l, PADS[k][2])   # (no bare floating words: a holo board behind each pad's label)
		l.position = pad_local(k) + Vector3(0, 0.06, 0); l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)
	var sign := Label3D.new(); sign.text = "AMMO · touch a pad"; sign.font_size = 26; sign.pixel_size = 0.0015; sign.outline_size = 6
	TextBoard.mounted(sign, mi); sign.position = Vector3(0, SIZE.y * 0.55, SIZE.z * 0.5 + 0.005); add_child(sign)   # printed on the crate's front

## a pad's top centre (my frame): four in a row along X on the lid
func pad_local(k: int) -> Vector3:
	return Vector3((k - 1.5) * (SIZE.x / 4.0), SIZE.y + PAD.y, 0)
func pad_world(k: int) -> Vector3: return global_transform * pad_local(k)

func _physics_process(delta: float) -> void:
	_t += delta
	_my_box_sfx()
	if Net.ammo == null or (Net.online() and not Net.is_server): return
	_tick += delta
	if _tick < 0.1: return
	_tick = 0.0
	if global_position.distance_to(_any_near()) > 6.0: return            # nobody near the crate: nothing to check
	for row in _hands():
		for k in PADS.size():
			var pw := pad_world(k)
			if (row[1] as Vector3).distance_to(pw) > PAD_R and (row[2] as Vector3).distance_to(pw) > PAD_R: continue
			var key := "%d:%s" % [int(row[0]), PADS[k][0]]
			if _t < float(_cd.get(key, -1.0)): continue
			_cd[key] = _t + COOLDOWN_S
			var took: int = Net.ammo.server_box(int(row[0]), str(PADS[k][0]))
			gives.append({"by": int(row[0]), "pool": PADS[k][0], "took": took}); if gives.size() > 20: gives.pop_front()

## (d7b-sounds-1115, list: 7B) the "box added" rattle (ammo.gd sfx "box") when MY hand touches a pad — predicted here on my own
## client (offline / host / client alike, the same pad radius + cooldown as the server's give) so it is instant and needs no RPC
var _my_cd := {}
var box_sfx_n := 0                           ## (tests) rattles played for my hands
func _my_box_sfx() -> void:
	if Net.ammo == null or not Net.ammo.has_method("sfx") or Net.world == null: return
	var me = Net.world.get("player")
	if me == null or not is_instance_valid(me) or not me.has_method("get_pose"): return
	var ps: Dictionary = me.get_pose()
	var hl: Vector3 = (ps.left as Transform3D).origin; var hr: Vector3 = (ps.right as Transform3D).origin
	if hl.distance_to(global_position) > 2.0 and hr.distance_to(global_position) > 2.0: return
	for k in PADS.size():
		var pw := pad_world(k)
		if hl.distance_to(pw) > PAD_R and hr.distance_to(pw) > PAD_R: continue
		if _t < float(_my_cd.get(k, -1.0)): continue
		_my_cd[k] = _t + COOLDOWN_S
		box_sfx_n += 1; Net.ammo.sfx("box", pw)

## [peer, left hand, right hand] for everyone the SERVER can see (offline: me)
func _hands() -> Array:
	var out: Array = []
	var me = Net.world.player if Net.world and Net.world.get("player") != null else null
	if me and is_instance_valid(me) and me.has_method("get_pose"):
		var ps: Dictionary = me.get_pose()
		out.append([Props.my_id(), (ps.left as Transform3D).origin, (ps.right as Transform3D).origin])
	if Net.online() and Net.get("_remotes") != null:
		for id in Net._remotes:
			var ra = Net._remotes[id]
			if ra == null or ra._buf.is_empty(): continue
			var b: Array = ra._buf.back()
			out.append([int(id), (b[2] as Transform3D).origin, (b[3] as Transform3D).origin])
	return out

func _any_near() -> Vector3:
	var best := Vector3.INF
	for row in _hands():
		var p: Vector3 = row[1]
		if best == Vector3.INF or p.distance_to(global_position) < best.distance_to(global_position): best = p
	return best if best != Vector3.INF else global_position + Vector3(1e6, 0, 0)

## (tests, the no-overlap guard) world colliders my crate box overlaps (other than my own) — must be []
func overlaps() -> Array:
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new(); var bs := BoxShape3D.new(); bs.size = SIZE - Vector3(0.02, 0.02, 0.02); q.shape = bs
	q.transform = Transform3D(global_basis, global_transform * Vector3(0, SIZE.y * 0.5 + 0.011, 0)); q.collision_mask = Layers.WORLD | Layers.PROPS
	var mine: Array = []
	for n in find_children("*", "CollisionObject3D", true, false): mine.append((n as CollisionObject3D).get_rid())
	q.exclude = mine
	var out: Array = []
	for h in space.intersect_shape(q, 8): out.append(str((h.collider as Node).get_path()) if h.collider is Node else "?")
	return out

func state() -> Dictionary:
	var pads := []
	for k in PADS.size(): pads.append({"pool": PADS[k][0], "at": [snappedf(pad_world(k).x, 0.001), snappedf(pad_world(k).y, 0.001), snappedf(pad_world(k).z, 0.001)]})
	return {"path": str(get_path()), "pads": pads, "gives": gives.slice(-6), "overlaps": overlaps()}
