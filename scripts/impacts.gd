extends Node
const _PERF = preload("res://scripts/perf_stats.gd")
## Impacts — autoload. PHYSICS PASS 2 (Zeke 10-24 "keep doing passes on the physics engine").
##  · IMPACT SOUNDS: every prop that hits something makes the sound of its material, as loud as the hit (Kenney
##    "Impact Sounds", CC0 — assets/sfx/impact). Detected from the body's velocity change each tick (Jolt's contact
##    impulses are estimates and unreliable — research physics_toys §0), so it works the same on the peer that
##    simulates a prop and on everyone who only follows it (observed motion). Weight class from the impulse m·Δv.
##  · HAPTICS: a hit felt through what you're holding (VR) — a knock on the table, a clink of glasses.
##  · ROLLING RESISTANCE + SPIN FRICTION: Jolt has neither (a ball rolls until plain damping stops it, a spun
##    cylinder spins on), so on the peer simulating a round prop that's touching something: a resisting torque
##    M = μr·N·r against its roll, and a small torsional friction against spin about the contact normal.

const SFX := "res://assets/sfx/impact/"
const Materials = preload("res://scripts/materials.gd")
## (DK-96) WHICH samples a material makes, how loud, and which side of a contact is heard live in THE material registry
## (data/material_behaviour.json "sound" / "quiet_db" / "sound_rank", Materials.impact_pair): a hit sounds like the PAIR —
## the steel-headed axe into the wooden board thunks like wood, a pistol on a stone floor clangs, glass only rings when glass
## is in it (Zeke 11-12: the axe on the board and the SONIC-1 made "glass-breaking" sounds).
## rolling-resistance coefficient μr (dimensionless) on a hard floor — rubber/foam deform, steel barely does
## (DK-96) per material in the registry now: Materials.roll_mu(id) ("roll"; values moved unchanged)
## a CYLINDER rolling on its side (a knocked-over mug/glass/can): real ones aren't perfect cylinders (handles, tapers,
## rims) — they wobble to a stop in a second or two. An ideal Jolt cylinder with μr 0.004 instead rolled on for metres
## (Jolt's contact settling even fed it ~0.2 mm-worth of energy) — bug pass 10-24, the claim test's cup never settled.
## (DK-96) a cylinder's own rolling resistance per material: the registry's "roll_cyl" (metal 0.012, plastic 0.02, else 0.03)
const SPIN_R := 0.012           # contact patch radius for torsional friction (m)
const SETTLE_DAMP := 6.0
const MIN_DV := 0.55            # m/s of velocity change that counts as a hit
const POOL := 16
const HEAR_M := 30.0

var _streams := {}              # family -> [AudioStream x5]
var _players: Array[AudioStreamPlayer3D] = []
var _next := 0
var _prev_v := {}               # prop id -> Vector3 (velocity last tick)
var _prev_w := {}               ## (melee6b-1114) last tick's ANGULAR velocity per prop (the B&S point speed/angle needs the swing BEFORE the hit)
var _prev_p := {}               # prop id -> Vector3 (position last tick, for followed props)
var _prev2_v := {}              ## prop id -> velocity TWO ticks ago: Jolt spreads a fast hit over ~2 ticks (10-24: two mugs
                                ##   at 9 m/s each measured Δv 3.3 per tick, not the ~4.5 the collision really gave) — breakage
                                ##   judges the 2-tick change
var _last := {}                 # prop id -> time of the last sound
var _rested := {}               ## prop id -> true: it went to sleep AT REST — when it wakes, its last velocity was ZERO
                                ##   (without this, a mug sitting on the table that gets HIT never heard the hit: its first
                                ##   awake tick had no previous velocity, so the jump from 0 didn't count — Zeke 10-24)
var _audio := true
var _active := {}               ## prop id -> prop: the ones worth looking at this tick
var _sweep_t := 0.0
var heard: Array = []           ## the last impacts (tests + my body): [{id, mat, dv, kg, cls}]
var count := 0
var _t := 0.0

## (a7b-1116, list: 7B) A DROPPED / EJECTED MAGAZINE HITTING THE FLOOR: a prop with meta impact_sfx = "mag" (firearm_mag.gd — every
## gun's magazines) plays the MAG CLATTER (real_7b/mag_clatter_1..3: a small metal hit + the floor knock + its bounce, rotated, ±6 %
## pitch) INSTEAD of its generic material hit — on a HARD surface (a mag on a table/floor clacks; one landing in grass/cloth/snow/
## a body keeps the soft generic thud). Loudness follows the hit (the same Δv/mass curve as every impact, so a toss clacks softly and
## an eject at a run clatters); WOOD under it = pitched down 0.88 and 3 dB softer. Once per bounce: MAG_COOLDOWN between clatters
## of one mag (each real bounce is ≥ ~0.15 s apart; the generic 0.08 s gate let a rattle on a step re-trigger). Never while held or
## seated (a seated mag has mask 0 and rides the gun — the GUN's hit is the sound). Works on every peer: Impacts hears observed motion.
const MAG_SFX := ["res://assets/sfx/real_7b/mag_clatter_1.ogg", "res://assets/sfx/real_7b/mag_clatter_2.ogg", "res://assets/sfx/real_7b/mag_clatter_3.ogg"]
const MAG_COOLDOWN := 0.15
const MAG_SOFT := ["rubber", "foam", "leather", "cloth", "paper", "flesh", "food", "snow", "sand", "soil", "grass", "wax", "liquid"]
var _mag_streams: Array = []
var _mag_k := 0
var _mag_last := {}                     ## prop id -> time of its last clatter
var mag_heard: Array = []               ## (tests) the last clatters: [{id, file, dv, other, pitch, db}] — headless too
var mag_count := 0

## the surface class under a mag's hit → "" (no clatter: soft / held / seated / cooling down) or "hard" / "wood"
static func mag_surface(other_mat: String) -> String:
	var c := Materials.family(other_mat) if other_mat != "" else "stone"
	if c in MAG_SOFT: return ""
	return "wood" if c == "wood" else "hard"

## a mag prop's hit: true = the clatter played (the caller skips the generic hit)
func mag_hit(p, at: Vector3, dv: float, other_mat: String) -> bool:
	if str(p.get_meta("impact_sfx", "")) != "mag": return false
	if p.is_picked_up() or p.get("desktop_held") == true or p.collision_mask == 0 or bool(p.get("docked")): return false
	var surf := mag_surface(other_mat)
	if surf == "": return false
	var id := str(p.prop_id)
	if _t - float(_mag_last.get(id, -1e9)) < MAG_COOLDOWN: return true      # inside one bounce: still the mag's sound (no generic on top)
	_mag_last[id] = _t
	var k := _mag_k % MAG_SFX.size(); _mag_k += 1
	var loud: float = clamp(dv / 3.5, 0.06, 1.0) * clamp(pow(p.mass / 0.5, 0.25), 0.4, 1.4)
	var db := linear_to_db(loud) + (-3.0 if surf == "wood" else 0.0)
	var pitch := randf_range(0.94, 1.06) * (0.88 if surf == "wood" else 1.0)
	mag_heard.append({"id": id, "file": MAG_SFX[k], "dv": snappedf(dv, 0.01), "other": other_mat, "surf": surf, "pitch": snappedf(pitch, 0.01), "db": snappedf(db, 0.1)})
	if mag_heard.size() > 20: mag_heard.pop_front()
	mag_count += 1
	if not _audio: return true
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(at) > HEAR_M: return true
	if _mag_streams.is_empty(): for f in MAG_SFX: _mag_streams.append(load(f))
	var a := _player()
	a.stream = _mag_streams[k]; a.global_position = at; a.volume_db = db; a.pitch_scale = pitch
	a.play()
	return true

func _ready() -> void:
	_audio = DisplayServer.get_name() != "headless" or OS.get_environment("IRIS_FORCE_AUDIO") != ""   # (tests: run the sound logic headless)
	if not _audio: return                  # headless (the server, bots): still JUDGES hits (breakage) — just no sound
	_roll_wav = _noise_loop(true); _scrape_wav = _noise_loop(false)
	for c in Materials.classes():
		for fam in Materials.impact_sound(c):
			if _streams.has(fam): continue
			var arr := []
			for k in 5:
				var path := SFX + "%s_%03d.ogg" % [fam, k]
				if ResourceLoader.exists(path): arr.append(load(path))
			_streams[fam] = arr

## a prop woke up / the network moved it: look at it every tick until it's still again
func wake(p) -> void:
	_active[p.prop_id] = p

## (bug pass 3) another system made THIS contact's sound (a blade biting / glancing — blade_sfx.gd): no generic hit for secs
func hush(id: String, secs: float) -> void:
	_last[id] = _t + secs - 0.08

## a prop was moved by hand (respawn, reset): its next velocity change is not a hit
func forget(id: String) -> void:
	_prev_v.erase(id); _prev_p.erase(id); _rested.erase(id); _prev2_v.erase(id); _prev_w.erase(id)

func _player() -> AudioStreamPlayer3D:
	if _players.size() < POOL:
		var p := AudioStreamPlayer3D.new(); p.bus = "SFX"; p.unit_size = 3.0; p.max_distance = HEAR_M
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p); _players.append(p); return p
	var q := _players[_next % POOL]; _next += 1
	return q

## mat = the material (id, alias or class) whose SOUND plays — callers with both sides pass Materials.impact_pair(mine, other)
func play(at: Vector3, mat: String, dv: float, kg: float, size_m: float, mover := "", other := "") -> void:
	var j := kg * dv
	var cls := 0 if j < 0.35 else (1 if j < 3.0 else 2)
	var snd := Materials.family(mat)
	var fam: String = Materials.impact_sound(mat)[cls]
	heard.append({"mat": snd, "dv": snappedf(dv, 0.01), "kg": snappedf(kg, 0.01), "cls": cls, "fam": fam, "mover": mover, "other": other, "at": at})
	if heard.size() > 20: heard.pop_front()
	count += 1
	if not _audio: return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(at) > HEAR_M: return
	var arr: Array = _streams.get(fam, [])
	if arr.is_empty(): return
	var p := _player()
	p.stream = arr[randi() % arr.size()]
	p.global_position = at
	var loud: float = clamp(dv / 3.5, 0.06, 1.0) * clamp(pow(kg / 0.5, 0.25), 0.4, 1.4)
	p.volume_db = linear_to_db(loud) + Materials.quiet_db(mat)
	p.pitch_scale = clamp(randf_range(0.93, 1.07) * pow(0.25 / max(size_m, 0.03), 0.18), 0.7, 1.6)   # small things ring higher
	p.play()

func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_physics_process_body(delta)
	_PERF.add("impacts", Time.get_ticks_usec() - _t0)

func _physics_process_body(delta: float) -> void:
	if delta <= 0.0: return
	_t += delta
	var g := Vector3(0, -Strength.G, 0) * delta
	# ACTIVE SET: only props that are awake / being moved by the network are visited each tick (props report in via
	# wake(); a slow full sweep twice a second catches anything that slipped past). Idle cost ≈ 0 instead of 121 visits.
	_sweep_t -= delta
	if _sweep_t <= 0.0:
		_sweep_t = 0.5
		for sid in Props._props:
			var sp = Props._props[sid]
			if is_instance_valid(sp) and (not sp.sleeping or sp.follow_moved): _active[sid] = sp
	var to_judge: Array = []
	var proxies: Array = []
	var panes: Array = []
	var spleefs: Array = []
	var blows: Array = []                                  # (damage6a-1114) hits on a body (a player, the dummy): damage.gd decides
	for id in _active.keys():
		var p = _active[id]
		if not is_instance_valid(p) or Props._props.get(id) != p: _active.erase(id); continue
		if (p.freeze and not p.follow_moved and not _prev_v.has(id)) or (not p.freeze and p.sleeping and not _prev_v.has(id)):
			_active.erase(id); p._watched = false
			if not p.freeze: _rested[id] = true
			if reporting(p) and p.sleeping: set_reporting(p, false); p.max_contacts_reported = _rest_reports(p)   # asleep: stop paying for contact reports (a resting compound keeps Jolt's: prop.gd rest_reports)
			continue
		# cheap skips first (this loop runs over every prop, every tick): a sleeping body I simulate, or a followed copy
		# that the network playback didn't move this tick, has nothing to hear
		if p.freeze:
			if not p.follow_moved and not _prev_v.has(id): continue
			p.follow_moved = false
		elif p.sleeping:
			if _prev_v.has(id): _prev_v.erase(id); _prev_p.erase(id); _prev2_v.erase(id)
			_rested[id] = true
			continue
		var pos: Vector3 = p.global_position
		var moving: bool = not p.sleeping
		var v: Vector3
		if p.freeze:                                       # followed (someone else simulates it): observed motion
			var pp: Vector3 = _prev_p.get(id, pos)
			_prev_p[id] = pos
			if pos.distance_to(pp) > 1.0: _prev_v.erase(id); _prev2_v.erase(id); continue        # teleported / reset
			v = (pos - pp) / delta
			# moving now — or it JUST stopped (the stop itself can be the hit); a stopped copy then drops out of the set
			moving = v.length_squared() > 1e-4 or (_prev_v.has(id) and (_prev_v[id] as Vector3).length_squared() > 1e-4)
		else:
			v = p.linear_velocity
			var pp2: Vector3 = _prev_p.get(id, pos)
			_prev_p[id] = pos
			if pos.distance_to(pp2) > max(1.0, v.length() * delta * 3.0): _prev_v.erase(id); _prev2_v.erase(id); continue   # teleported (reset, respawn, out-of-world rescue): not a hit
		if not moving:
			_prev_v.erase(id); _prev2_v.erase(id); continue
		var held: bool = p.is_picked_up() or p.get("desktop_held") == true
		# contact reports only while they're needed (held: hits vs hand yanks; fast: claims) — with reports on, Jolt's
		# 1 mm contact cache keeps a SLOW roller rolling forever (bug pass 2, measured); off again once it's slow
		if not p.freeze:
			var need_cm: bool = held or v.length_squared() > Props.CLAIM_SPEED * Props.CLAIM_SPEED
			if need_cm and not reporting(p): set_reporting(p, true); p.max_contacts_reported = 8
			elif not need_cm and reporting(p) and v.length_squared() < Props.CLAIM_SPEED * Props.CLAIM_SPEED * 0.5:
				set_reporting(p, false); p.max_contacts_reported = _rest_reports(p)     # (Jolt keeps reporting while max_contacts_reported > 0)
		var pv: Vector3 = _prev_v.get(id, Vector3.ZERO if (_rested.has(id) and not p.freeze) else v)
		var pv2: Vector3 = _prev2_v.get(id, pv)
		_rested.erase(id)
		_prev2_v[id] = pv
		_prev_v[id] = v
		var pw: Vector3 = _prev_w.get(id, p.angular_velocity)
		_prev_w[id] = p.angular_velocity
		var dvv: Vector3 = (v - pv) - g
		if held and p.get("_hold_dv") != null: dvv -= p._hold_dv           # my own hold spring isn't a hit (#12)
		var dv := dvv.length()
		if dv >= MIN_DV and dv < 40.0 and _t - float(_last.get(id, -1.0)) > 0.08:
			if held and (p.freeze or p.get_contact_count() == 0): pass       # a yank of the hand, not a hit
			else:
				_last[id] = _t
				# (DK-96) WHAT it hit decides the sound too — looked up only where it's HEARD (a client near it, an offline test
				# bot) or where breakage needs it (dv > 2, a breakable): the dedicated server doesn't pay a query per bump
				var o = hit_by(p, dvv) if (dv > 2.0 or Breaks.is_breakable(p) or _wants_pair(pos) or (held and dv > 1.0)) else null
				var mine := _mat(p); var theirs := mat_of_other(o)
				if not mag_hit(p, pos, dv, theirs):                          # (a7b-1116) a magazine on a hard floor: the clatter instead
					play(contact(p, o, pos), Materials.impact_pair(mine, theirs), dv, p.mass, _size(p), mine, theirs)
				_feel(p, dv)
				# (damage6a-1114) THE one "how hard was that" number (Δv, hold spring removed) also decides DAMAGE — only on the
				# peer that simulates / holds the prop (the same rule as breakage), and only against a body (damage.gd target_key)
				if o != null and (not p.freeze or p.is_picked_up()) and Net.damage: blows.append([p, o, dv, pv, pw])   # (melee6b) + the pre-contact velocity (B&S speed/angle)
				if dv > 3.0 and Net.damage and not p.freeze: Net.damage.seen.append([str(p.prop_id), snappedf(dv, 0.01), str(o.name) if o is Node else "null"]); if Net.damage and Net.damage.seen.size() > 12: Net.damage.seen.pop_front()
				if not p.freeze and dv > 2.0:                                        # my prop hit a breakable copy someone ELSE
					                                                                   # simulates: it can't feel it — I judge it
					if o != null and Breaks._is_copy(o) and Breaks.is_breakable(o): proxies.append([o, dv, p])
					if o is CollisionObject3D and o.has_meta("pane_owner"): panes.append([o, p, dvv])   # a WINDOW (subway2: Breaks.pane_hit)
					if o != null and p.has_meta("spleef_tool"): spleefs.append([p, o, dv, dvv, pv.length()])   # (spleef-1105) a tile / a player
				if (not p.freeze or p.is_picked_up()) and Breaks.is_breakable(p):     # only the peer simulating it decides
					var dvv2: Vector3 = (v - pv2) - g * 2.0
					if held and p.get("_hold_dv") != null: dvv2 -= p._hold_dv
					to_judge.append([p, max(dv, dvv2.length()), o, dvv, pv])   # judged AFTER every hit this tick is
					                                                                  # known: a mug that breaks first vanishes,
					                                                                  # and the one it hit would see only the floor
		# (rolling resistance + spin friction now live in prop._integrate_forces, at the velocity level — bug pass 2)
	for bl in blows:                                       # (before breakage: a mug that shatters on a head still landed)
		if is_instance_valid(bl[0]) and is_instance_valid(bl[1]): Net.damage.on_prop_hit(bl[0], bl[1], bl[2], bl[3], bl[4])
	for jb in to_judge:
		if is_instance_valid(jb[0]): Breaks.maybe_break(jb[0], jb[1], jb[2], jb[3], jb[4])
	for px in proxies:
		if is_instance_valid(px[0]) and is_instance_valid(px[2]): Breaks.maybe_break_proxy(px[0], px[1], px[2])
	for pn in panes:                                       # the pane's own judgement: the prop's speed INTO it = the normal part
		var gb = pn[0]; var pp = pn[1]                      #   of the hit's velocity change / (1 + e), e ≈ 0.3 (relative to the
		if not is_instance_valid(gb) or not is_instance_valid(pp): continue      #   car: the change is what the hit did)
		var own = gb.get_meta("pane_owner")
		if not is_instance_valid(own) or not own.has_method("pane_near"): continue
		var pid: int = own.pane_near(gb, pp.global_position)
		if pid < 0: continue
		var nrm: Vector3 = (gb as Node3D).global_transform.basis.x.normalized()
		Breaks.pane_hit(gb, pid, pp.global_position, absf((pn[2] as Vector3).dot(nrm)) / 1.3, pp.mass, Breaks.hardness(pp), str(pp.name))
	for sp in spleefs:                                     # (spleef-1105) the SERVER judges (spleef.gd hit_server / knock_server)
		if is_instance_valid(sp[0]) and is_instance_valid(sp[1]): Net.spleef.on_prop_hit(sp[0], sp[1], sp[2], sp[3], sp[4])
	if _prev_v.size() > 400: _prev_v.clear(); _prev_p.clear(); _prev2_v.clear()
	if _audio: _roll_sounds(delta)

## CONTACT REPORTS WITHOUT contact_monitor (bootspam-1104): RigidBody3D.contact_monitor makes the engine connect
## tree_entered/tree_exiting on EVERY body a prop touches (bound callable_mp) and disconnect them unbound when the touch
## ends — in the official GCC/LTO export templates that disconnect never matches (godot#95512, open in 4.7.2), so every
## touch that ended logged "Attempt to disconnect a nonexistent connection … tree_entered, callable: ''" and the next one
## "already connected" (228 per server boot, more in play; editor builds are clean). Jolt reports contacts whenever
## max_contacts_reported > 0 — contact_monitor only feeds the signals/get_colliding_bodies(), which nothing here needs:
## the "reports on" flag is a meta and the touching bodies are read off the direct state (the same contact list the
## engine's body_map is built from). → never set contact_monitor on a prop.
static func reporting(p: RigidBody3D) -> bool:
	return p.get_meta(&"_reports", false)

static func set_reporting(p: RigidBody3D, on: bool) -> void:
	if on: p.set_meta(&"_reports", true)
	elif p.has_meta(&"_reports"): p.remove_meta(&"_reports")

## = get_colliding_bodies() with contact_monitor on: each body in contact (in the tree), once
static func touching(p: RigidBody3D) -> Array:
	var out: Array = []
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
	if st == null: return out
	for i in st.get_contact_count():
		var o = st.get_contact_collider_object(i)
		if o is Node3D and (o as Node).is_inside_tree() and not out.has(o): out.append(o)
	return out

## WHAT did it hit? (breakage depends on BOTH things — Zeke 10-24). Contacts if they're being reported, else a quick
## overlap query with its own shapes grown 1.5 cm; prefer the body on the side the velocity change came FROM.
## → the other node (a prop, a person's hand/body, a static surface) or null
## (bugpass-1104) the reports a SLOW prop keeps: a compound collider (prop.gd rest_reports) keeps them while it TOUCHES
## something — resting, so Jolt's manifold reduction never comes back on under it (the turned plate rocked, shapes S7c) —
## and drops them in the air like everything else (kept at a bounce's apex, the pint glass's next bounce came back FASTER
## than it went in: 1.2 → ~1.9 m/s, it tipped off the table — breaktest B1)
static func _rest_reports(p) -> int:
	var r := int(p.get("rest_reports") if p.get("rest_reports") != null else 0)
	if r <= 0 or p.max_contacts_reported <= 0: return 0
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
	return r if st != null and st.get_contact_count() > 0 else 0

func hit_by(p, dvv: Vector3) -> Object:
	var cands: Array = []
	if reporting(p): cands = touching(p)
	if cands.is_empty():
		var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
		for cs in p.get_children():
			if not (cs is CollisionShape3D) or cs.shape == null or cs.disabled: continue
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = cs.shape; q.transform = cs.global_transform; q.margin = 0.015
			q.collision_mask = p.collision_mask; q.exclude = [p.get_rid()]
			for hit in space.intersect_shape(q, 6):
				if hit.collider and not cands.has(hit.collider): cands.append(hit.collider)
	var has_body := false
	for c in cands: if c is RigidBody3D: has_body = true
	if not has_body:                                       # what hit it may have JUST shattered (gone from the world already)
		var now := Time.get_ticks_msec()
		for rb in Breaks.recent:
			if is_instance_valid(rb[0]) and rb[0] != p and now - int(rb[1]) < 120 and rb[0].global_position.distance_to(p.global_position) < 0.3:
				return rb[0]
	if cands.is_empty(): return null
	var best = null; var score := -INF
	var push := -dvv.normalized() if dvv.length() > 1e-4 else Vector3.ZERO     # the hit came from where it was pushed AWAY from
	for c in cands:
		if c == p or not (c is Node3D): continue
		var sc: float = (c.global_position - p.global_position).normalized().dot(push)
		if c is RigidBody3D: sc += 0.5                                          # a moving thing beats the floor it rests on
		if sc > score: score = sc; best = c
	return best

## (9HF-7, research/bas_9f_study_2026-11-29.md §4: B&S plays every hit AT the contact) where p touches o: the contact point the engine
## reported (a held / fast prop reports them), else its centre — the far end of a plank no longer sounds from the middle
static func contact(p, o, fallback: Vector3) -> Vector3:
	var st := PhysicsServer3D.body_get_direct_state(p.get_rid()) if o != null else null
	if st != null:
		for i in st.get_contact_count(): if st.get_contact_collider_object(i) == o: return st.get_contact_local_position(i)
	return fallback

static func _size(p) -> float:
	var s: Vector3 = p.size
	match str(p.shape_kind):
		"sphere": return s.x * 2.0
		"cylinder": return max(s.x * 2.0, s.y)
	return max(s.x, max(s.y, s.z)) if p.parts.is_empty() else 0.4

## rolling resistance + torsional (spin) friction for the round things I simulate
static func PhysicsMaterial3D_friction(p) -> float:
	var pm = p.physics_material_override
	return pm.friction if pm else 0.6

## a hit felt through what I'm holding (VR). (finish6a-1114, 6A item 8) BONELAB Haptic_Hit into EVERY hand holding it (a
## two-hand hold buzzes both): a = Δv / the prop's clip speed (Haptics.CLIP_V 4 m/s, or its own clip_v); small → one low
## 155 Hz thump, a ≥ 0.25 → a 0.2 s 200 Hz buzz. (was: the main hand only, 0.15 + Δv/4 for 40 ms) — IRIS_HITHAPTIC=0 = the old pulse
var felt := 0                   ## (tests) hits felt through a held thing
func _feel(p, dv: float) -> void:
	if not p.is_picked_up(): return
	if not Haptics.hit_on:
		var c = p.get_picked_up_by_controller() if p.has_method("get_picked_up_by_controller") else null
		if c == null: return
		Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", clamp(0.15 + dv / 4.0, 0.15, 1.0), 0.04)
		felt += 1; return
	var a := Haptics.hit_amp(dv, Haptics.clip_of(p))
	for side in Haptics.holding_sides(p): Haptics.hit(side, a)
	felt += 1


## ---------- ROLLING + SLIDING SOUNDS (physics pass 8; FoleyAutomatic: a rolling/scraping sound is a texture played
## at a rate ∝ speed, loudness ∝ √(speed·load)). Two loops are synthesised once (no asset): ROLL = brown noise
## low-passed with a slow wobble (a ball on stone), SCRAPE = band-passed grit with stick-slip bursts (a crate dragged).
## A pool of ROLLERS loops goes to the loudest rolling/sliding props near me; pitch + volume follow their speed.
## Works for props I only follow too (observed motion + a short floor ray) — so everyone hears the same thing.
const ROLLERS := 4
var _roll_wav: AudioStreamWAV
var _scrape_wav: AudioStreamWAV
var _rollers: Array = []            # [{player, id, kind}]
var _roll_t := 0.0
## (DK-96) loop volume + pitch per material: the registry's "quiet_roll" / "roll_pitch"

func _noise_loop(roll: bool) -> AudioStreamWAV:
	var rate := 22050; var n := rate                         # 1 s loop
	var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 11 if roll else 29
	var lp := 0.0; var lp2 := 0.0; var hp := 0.0; var prev := 0.0; var burst := 0.0
	var vals := PackedFloat32Array(); vals.resize(n)
	var peak := 1e-6
	for i in n:
		var w := rng.randf_range(-1.0, 1.0)
		var v: float
		if roll:
			lp += 0.02 * (w - lp); lp2 += 0.05 * (lp - lp2)       # brown-ish rumble
			v = lp2 * (0.8 + 0.2 * sin(TAU * 3.0 * i / n))         # a slow wobble (3/s — seamless in 1 s)
		else:
			hp = 0.6 * (hp + w - prev); prev = w                     # high-pass → grit
			lp += 0.35 * (hp - lp)
			if rng.randf() < 0.0015: burst = 1.0                     # stick-slip bursts
			burst *= 0.995
			v = lp * (0.35 + 0.65 * burst)
		vals[i] = v; peak = max(peak, abs(v))
	var fade := 400                                             # crossfade the loop seam
	for i in fade:
		var k := float(i) / fade
		vals[i] = vals[i] * k + vals[n - fade + i] * (1.0 - k)
	for i in n: data.encode_s16(i * 2, int(clamp(vals[i] / peak * 0.9, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new(); wav.format = AudioStreamWAV.FORMAT_16_BITS; wav.mix_rate = rate; wav.stereo = false
	wav.data = data; wav.loop_mode = AudioStreamWAV.LOOP_FORWARD; wav.loop_begin = 0; wav.loop_end = n - fade
	return wav

func _roll_sounds(delta: float) -> void:
	_roll_t += delta
	if _roll_t < 0.05: return
	var dt := _roll_t; _roll_t = 0.0
	if _rollers.is_empty():
		for k in ROLLERS:
			var pl := AudioStreamPlayer3D.new(); pl.bus = "SFX"; pl.unit_size = 2.5; pl.max_distance = 18.0
			add_child(pl); _rollers.append({"player": pl, "id": "", "kind": ""})
	var cam := get_viewport().get_camera_3d()
	var ear = cam if cam else (Net.world.player if Net.world else null)        # headless tests: my body is the ear
	if ear == null: return
	var cp: Vector3 = ear.global_position
	var space := get_viewport().get_world_3d().direct_space_state if get_viewport().get_world_3d() else null
	var cands := []
	for id in Props._props:
		var p = Props._props[id]
		if not is_instance_valid(p) or p.sleeping and not p.freeze: continue
		var pos: Vector3 = p.global_position
		if pos.distance_to(cp) > 15.0: continue
		var v: Vector3 = _prev_v.get(id, Vector3.ZERO)
		var vh := Vector2(v.x, v.z).length()
		if vh < 0.15 or abs(v.y) > 0.6 or p.is_picked_up() or p.get("desktop_held") == true or p.get_meta("broken", false): continue
		var r: float = _size(p) * 0.5
		var touching: bool
		if space:                                          # (a ray for everyone — contact reports are off for slow props)
			var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3(0, -(r + 0.06), 0), Layers.WORLD | Layers.PROPS)
			q.exclude = [p.get_rid()]
			touching = not space.intersect_ray(q).is_empty()
		if not touching: continue
		var round_: bool = str(p.shape_kind) in ["sphere", "cylinder"] and p.parts.is_empty()
		var w: float = (p.angular_velocity.length() if not p.freeze else vh / max(r, 0.02))
		var rolling: bool = round_ and abs(w * r - vh) < 0.35 * vh + 0.1
		cands.append({"id": id, "p": p, "score": vh * sqrt(max(p.mass, 0.05)), "speed": vh, "kind": "roll" if rolling else "scrape"})
	cands.sort_custom(func(a, b): return a.score > b.score)
	cands = cands.slice(0, ROLLERS)
	var taken := {}
	for c in cands: taken[c.id] = c
	# keep players on the props they're already following; free the rest
	for rl in _rollers:
		if rl.id != "" and not taken.has(rl.id):
			rl.player.stop(); rl.id = ""
	for c in cands:
		var slot = null
		for rl in _rollers:
			if rl.id == c.id: slot = rl
		if slot == null:
			for rl in _rollers:
				if rl.id == "": slot = rl; break
		if slot == null: continue
		var pl: AudioStreamPlayer3D = slot.player
		if slot.id != c.id or slot.kind != c.kind:
			slot.id = c.id; slot.kind = c.kind
			pl.stream = _roll_wav if c.kind == "roll" else _scrape_wav
			pl.play(randf() * 0.8)
		var p = c.p
		pl.global_position = p.global_position   # tp-guard: not-player (a rolling-sound player)
		var mat := _mat(p)
		var loud: float = clamp(sqrt(c.speed * clamp(p.mass, 0.05, 20.0)) / 4.0, 0.03, 0.9)
		pl.volume_db = linear_to_db(loud) + Materials.quiet_roll(mat) - (2.0 if c.kind == "roll" else 6.0)
		var base: float = Materials.roll_pitch(mat)
		pl.pitch_scale = clamp(base * (0.5 + c.speed * 0.35), 0.3, 2.5)

func rollers_state() -> Array:
	var out := []
	for rl in _rollers:
		if rl.id != "": out.append({"id": rl.id, "kind": rl.kind, "db": snappedf(rl.player.volume_db, 0.1), "pitch": snappedf(rl.player.pitch_scale, 0.01), "playing": rl.player.playing})
	return out


## the coarse family (metal/glass/wood/…) of a prop's real material — prop.family() maps the 193-material database
## (materials.json) onto the families these tables speak; plain names pass through
static func _fam(p) -> String:
	if p != null and p.has_method("family"): return str(p.family())
	return str(p.get("material_name")) if p != null else ""

func _wants_pair(at: Vector3) -> bool:
	if _audio:
		var cam := get_viewport().get_camera_3d()
		return cam == null or cam.global_position.distance_to(at) <= HEAR_M
	return not Net.online()                                  # headless: only the offline test bot records the pair
## (DK-96) a prop's own material id (the registry resolves it); the OTHER side of a contact: a static surface's meta
## "surface"/"material", a prop's material, a hand/arm/body = flesh, anything unnamed = "" (the mover's sound alone)
static func _mat(p) -> String:
	return str(p.get("material_name")) if p != null and p.get("material_name") != null else ""
static func mat_of_other(o) -> String:
	if o == null or not is_instance_valid(o): return ""
	if o.has_meta("material"): return str(o.get_meta("material"))
	if o.has_meta("surface"): return str(o.get_meta("surface"))
	if o.get("material_name") != null: return str(o.material_name)
	if o is CharacterBody3D: return "flesh"
	if o is CollisionObject3D and (o.collision_layer & (Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.PLAYER_BODY | Layers.SELF_BODY | Layers.SELF_LEGS | Layers.OWN_ARMS)) != 0:
		return "flesh"
	if o is StaticBody3D: return "stone"                     # untagged world = stone (Surfaces.infer's default)
	return ""
