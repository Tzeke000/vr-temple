extends Node
## Breaks — autoload. PHYSICS PASS 3: BREAKABLE GLASS + CERAMIC (real glass/china fails on impact, not on weight).
##  · Whoever SIMULATES a prop (offline me, the server for props at rest, the owner while held/thrown) judges its hits
##    (Impacts → maybe_break). A hit with a velocity change over the material's limit shatters it — a 1 m drop onto
##    the table survives, a throw at a wall or a slam doesn't (glass ≈ 4.6 m/s, ceramic ≈ 5.2 m/s).
##  · The server makes it official for everyone: the prop vanishes (no collision), each player spawns the same burst of
##    shards locally (seeded, cosmetic, they fall and fade) + a shatter sound, and a glass spills what it held.
##  · It comes back whole at its home spot after RESPAWN_S (the server decides; late joiners just see it whole).
const LIMIT := {"glass": 4.6, "ceramic": 5.2}
const RESPAWN_S := 12.0
const SHARDS := 10
const SHARD_LIFE := 5.0
var broken := {}                 ## prop id -> time it broke (server/offline: when it respawns)
var count := 0

func is_breakable(p) -> bool:
	return LIMIT.has(str(p.material_name)) and not str(p.prop_id).begins_with("b") and p.has_meta("home")

## called by Impacts on the peer that simulates the prop
func maybe_break(p, dv: float) -> void:
	if not is_breakable(p) or broken.has(p.prop_id) or dv < float(LIMIT[str(p.material_name)]): return
	if p.freeze and not p.is_picked_up(): return                      # a followed copy: its simulator decides
	var v: Vector3 = p.linear_velocity
	if not Net.online(): _do_break(p.prop_id, p.global_position, v, randi()); return
	if Net.is_server: _do_break(p.prop_id, p.global_position, v, randi()); _break_down.rpc(p.prop_id, p.global_position, v, randi()); return
	_break_up.rpc_id(1, p.prop_id, p.global_position, v)

@rpc("any_peer", "reliable")
func _break_up(id: String, at: Vector3, v: Vector3) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	var p = Props._props.get(id)
	if p == null or not Net.names.has(who) or not Net._rate_ok(who, "grab") or broken.has(id): return
	# the server's copy plays back 150 ms+ behind a fast throw (3–4 m at 12–16 m/s): check against the NEWEST state it has
	var ref: Vector3 = p._net_target.origin if p._has_net_target else p.global_position
	if p.owner_peer != who or not at.is_finite() or not v.is_finite() or at.distance_to(ref) > 3.0 + v.length() * 0.25: return
	var seed := randi()
	_do_break(id, at, v, seed)
	_break_down.rpc(id, at, v, seed)

@rpc("authority", "reliable")
func _break_down(id: String, at: Vector3, v: Vector3, seed: int, silent := false) -> void:
	_do_break(id, at, v, seed, silent)

func _do_break(id: String, at: Vector3, v: Vector3, seed: int, silent := false) -> void:
	var p = Props._props.get(id)
	if p == null or broken.has(id): return
	broken[id] = Time.get_ticks_msec() / 1000.0
	count += 1
	# let go of it wherever it is held
	if p.is_picked_up(): p.drop()
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("release_prop"): pl.release_prop(p)
	# a glass spills what it held (the simulator moves the volume; everyone else gets it through Water)
	for lq in p.get_children():
		if lq.has_meta("home_v") and lq.volume > 0.0 and lq.is_mine(): Water.transfer(lq, null, lq.volume)
	_set_whole(p, false)
	if silent: return                                              # a late joiner: it's just already broken
	_shards(p, at, v, seed)
	Impacts.play(at, str(p.material_name), 6.0, 2.0, 0.3)          # the heavy smash
	Impacts.play(at + Vector3(0, 0.05, 0), str(p.material_name), 3.0, 0.4, 0.1)   # + the tinkle
	print("[breaks] %s shattered" % id)

func _set_whole(p, whole: bool) -> void:
	p.visible = whole
	if whole:
		p.collision_layer = p.original_collision_layer; p.collision_mask = p.original_collision_mask
		p.enabled = true
	else:
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		p.freeze = true; p.collision_layer = 0; p.collision_mask = 0
		p.enabled = false                                          # can't be grabbed while it's shards
	p.set_meta("broken", not whole)

## cosmetic shards (local only, seeded so everyone sees the same burst): thin pieces that fall, skitter and fade
func _shards(p, at: Vector3, v: Vector3, seed: int) -> void:
	if DisplayServer.get_name() == "headless": return
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var col: Color = p.color
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(col.r, col.g, col.b, 0.55 if str(p.material_name) == "glass" else 1.0)
	mat.roughness = 0.1; mat.metallic_specular = 0.9
	if str(p.material_name) == "glass": mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var root: Node = Net.world if Net.world else get_tree().current_scene
	for k in SHARDS:
		var b := RigidBody3D.new()
		var sz := Vector3(rng.randf_range(0.015, 0.05), rng.randf_range(0.004, 0.008), rng.randf_range(0.015, 0.045))
		var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = sz; mi.mesh = bm; mi.material_override = mat
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = sz; bs.margin = 0.001; cs.shape = bs
		b.add_child(mi); b.add_child(cs)
		b.collision_layer = 0; b.collision_mask = Layers.WORLD | Layers.PROPS
		b.mass = 0.01; b.continuous_cd = true
		root.add_child(b)
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.0), rng.randf_range(-1, 1)).normalized()
		b.global_transform = Transform3D(Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)), at + dir * 0.03)
		b.linear_velocity = v * 0.3 + dir * rng.randf_range(0.8, 2.2)
		b.angular_velocity = Vector3(rng.randf_range(-15, 15), rng.randf_range(-15, 15), rng.randf_range(-15, 15))
		var tw := b.create_tween()
		tw.tween_interval(SHARD_LIFE - 1.0)
		tw.tween_property(mi, "scale", Vector3.ONE * 0.01, 1.0)
		tw.tween_callback(b.queue_free)

func _physics_process(_delta: float) -> void:
	if broken.is_empty() or (Net.online() and not Net.is_server): return
	var now := Time.get_ticks_msec() / 1000.0
	for id in broken.keys():
		if now - float(broken[id]) < RESPAWN_S: continue
		_respawn(id)
		if Net.online(): _respawn_down.rpc(id)

@rpc("authority", "reliable")
func _respawn_down(id: String) -> void:
	_respawn(id)

func _respawn(id: String) -> void:
	broken.erase(id)
	var p = Props._props.get(id)
	if p == null: return
	p.net_reset(p.get_meta("home"))                                # snap home, drop the old playback (no blink at the wall)
	Impacts.forget(id)
	_set_whole(p, true)
	Props._apply_owner(p, 1)                                     # whole again, back at home, the server's
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
	for lq in p.get_children():
		if lq.has_meta("home_v"):
			lq.volume = lq.get_meta("home_v"); lq.color = lq.get_meta("home_c")
			if Net.online() and Net.is_server: Water._changed[lq.id] = true     # everyone gets the refill

## a late joiner: what's broken right now (so they don't see a whole one that isn't there)
func send_all_to(peer: int) -> void:
	for id in broken: _break_down.rpc_id(peer, id, Props._props[id].global_position if Props._props.has(id) else Vector3.ZERO, Vector3.ZERO, 0, true)
