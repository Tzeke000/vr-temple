extends Node3D
## CRASH-TEST DUMMY — a RAGDOLL (gap list: ragdolls). Ten rigid parts with human-ish masses (pelvis 10, chest 15, head
## 4.5, thighs 7, shins 4, upper arms 2, forearms 1.5 kg — every neighbour within the ~10:1 ratio Jolt's solver needs,
## research §1.3) joined like a body: cone-twist joints at the neck, spine, shoulders and hips (limited swing + twist),
## hinges at the elbows and knees (they only bend one way). Godot-Jolt supports these limits; their soft-limit params
## only warn, so none are set.
## MULTIPLAYER: one simulation — the server's (offline: mine). It streams every part's pose ~20 Hz while the dummy
## moves; everyone else shows frozen copies gliding to those poses. Players reach it through the server's copies of
## their hands and thrown things (both are real colliders there), arrows stick in it, the laser knocks it.
## It STANDS on a post (pelvis welded to it — a ragdoll has no muscles: unsupported it's a heap). Hit it hard enough
## (any part past BREAK_V) and the weld snaps: it goes down as a real ragdoll. STAND UP (button) re-mounts it.
## (10-27, Zeke+Vale spec §7 P1 "the humanoid dummy LAGS on punches"): the server simulated it and the puncher's hand only
## reached the server's copy — a round trip + the 20 Hz stream + a glide later it moved. Now the dummy is CLAIMED like a
## prop (props.gd collision ownership): a player whose hand comes near it simulates it HERE (optimistically, before the
## fist lands) and streams the poses up; the server relays them and takes it back once it's been still a moment.
## (spec §7 P1 "arms flail too freely; legs oscillate much longer than arms"): passive JOINT DAMPING — a relative angular
## velocity torque at every joint, scaled by the child limb's inertia about the joint so every limb rings down on the same
## time constant (a relaxed human limb is near critically damped, Winters "Biomechanics and Motor Control" ch.10 passive
## joint viscosity; B&S ragdoll parts likewise carry per-part drag). Arms and legs now settle together in about a second.
## (spec §7 P1 "arms/hands/face/neck cannot be grabbed"): grab(key, part, at) / move_handle / release — a hand pulls the
## part at the grabbed point through a force-limited spring (your arm's strength, Strength.gd), so you can lead it by the
## wrist or the head and the rest of the body follows through its joints (B&S HandleRagdoll: a limited joint on the part).

const PARTS := {   # name: [shape, size (box x,y,z | capsule r,len | sphere r), local rest position, kg]
	"pelvis": ["box", Vector3(0.30, 0.18, 0.18), Vector3(0, 0.98, 0), 10.0],
	"chest":  ["box", Vector3(0.36, 0.34, 0.20), Vector3(0, 1.26, 0), 15.0],
	"head":   ["sphere", Vector3(0.11, 0, 0), Vector3(0, 1.60, 0), 4.5],
	"thigh_l": ["capsule", Vector3(0.065, 0.42, 0), Vector3(-0.1, 0.70, 0), 7.0],
	"thigh_r": ["capsule", Vector3(0.065, 0.42, 0), Vector3(0.1, 0.70, 0), 7.0],
	"shin_l": ["capsule", Vector3(0.05, 0.42, 0), Vector3(-0.1, 0.27, 0), 4.0],
	"shin_r": ["capsule", Vector3(0.05, 0.42, 0), Vector3(0.1, 0.27, 0), 4.0],
	"arm_l":  ["capsule", Vector3(0.045, 0.28, 0), Vector3(-0.25, 1.28, 0), 2.0],
	"arm_r":  ["capsule", Vector3(0.045, 0.28, 0), Vector3(0.25, 1.28, 0), 2.0],
	"fore_l": ["capsule", Vector3(0.04, 0.26, 0), Vector3(-0.25, 1.0, 0), 1.5],
	"fore_r": ["capsule", Vector3(0.04, 0.26, 0), Vector3(0.25, 1.0, 0), 1.5]}
const JOINTS := [   # [a, b, kind, anchor (local), swing°, twist°]   cone = ball-and-socket with limits; hinge axis = X
	["chest", "pelvis", "cone", Vector3(0, 1.10, 0), 25.0, 20.0],
	["chest", "head", "cone", Vector3(0, 1.47, 0), 40.0, 50.0],
	["chest", "arm_l", "cone", Vector3(-0.22, 1.42, 0), 80.0, 40.0],
	["chest", "arm_r", "cone", Vector3(0.22, 1.42, 0), 80.0, 40.0],
	["arm_l", "fore_l", "hinge", Vector3(-0.25, 1.14, 0), 0.0, 140.0],
	["arm_r", "fore_r", "hinge", Vector3(0.25, 1.14, 0), 0.0, 140.0],
	["pelvis", "thigh_l", "cone", Vector3(-0.1, 0.91, 0), 60.0, 20.0],
	["pelvis", "thigh_r", "cone", Vector3(0.1, 0.91, 0), 60.0, 20.0],
	["thigh_l", "shin_l", "hinge", Vector3(-0.1, 0.49, 0), 0.0, 130.0],
	["thigh_r", "shin_r", "hinge", Vector3(0.1, 0.49, 0), 0.0, 130.0]]
const SEND_HZ := 30.0
const DAMP_TAU := 0.20      ## s: every joint's passive damping time constant (relative ω decays ~e^(−t/τ))
const DAMP_STEP := 0.5      ## stability cap: one tick of damping may remove at most this share of a part's own spin
const CLAIM_R := 0.35       ## m: my hand this close to a part's surface ⇒ I simulate the dummy (before the punch lands)
const KEEP_R := 0.7         ## …and keep it until my hands are this far away and it's been still STILL_S
const STILL_S := 1.0
const GRAB_R := 0.07        ## m: palm this close to a part's surface grabs it
const GRAB_HZ := 5.0        ## the hand-spring's natural frequency (≈ how quickly a led limb catches up)
const GRAB_FMAX := 200.0    ## N cap when no player strength is known (≈ Strength one hand at 80 kg)
var sim_peer := 1           ## who simulates it: 1 = the server (or offline me); a player id while they're at it
var _claim_t := -10.0       ## when I last asked for it (no re-asking for CLAIM_RETRY s)
const CLAIM_RETRY := 1.0
var _still_t := 0.0
var handles := {}           ## key -> {"part": name, "local": Vector3 (in the part), "target": Vector3, "fmax": N}
var _damp_c := {}           ## joint index -> damping coefficient (N·m·s/rad)
var claims := 0             ## (tests) how many times I took it over
## (damage6a-1114, 6A step 3) FLINCH + STUN instead of one BREAK_J hit: EVERY contact adds stun 0.3 × its impulse (BONELAB's
## NPCs flinch from any touch — research bonelab_hands_blunt A.3), recovering 2/s; past Damage.STUN_KNOCK it comes off its post.
## One contact adds at most 75 % of the line ⇒ it takes BUILT-UP stun (two hard punches inside ~½ s), never one blow.
## (was: BREAK_J 11 N·s of a single hit). HEALTH lives on the server (damage.gd "dummy"); at 0 HP it's knocked off too.
const _Damage = preload("res://scripts/damage.gd")
var stun = _Damage.Stun.new()
var flinches := 0           ## (tests) contacts that raised its stun
var _stun_block_until := 0  ## ms: no stun until then (STAND UP's grace — BONELAB's NPCs block collisions a moment after a reset, doc A.3)
var mounted := true
## ── RAGDOLL MASS FOLLOWS PIN STRENGTH (finish6a-1114, 6A item 10; B&S Ragdoll.Bone.UpdatePartMass, research
## bonelab_bas_physics_internals §1.3 + §4 item 10). Each part's mass = lerp(RAGDOLLED, STANDING, pin) — pin = how hard the
## body is held up (B&S: the animation joint's spring ÷ the full pin spring; here the post's weld: mounted = 1, knocked off = 0;
## an NPC with an animation pin calls set_pin). While ANY hand holds ANY part, every part = HANDLED (B&S counts the ragdoll's
## handlers, not the part's). B&S Creature_HumanMale: standing 65 kg · handled 130 · ragdolled 227.5 ⇒ ×1 / ×2 / ×3.5 of the
## standing (PARTS) masses. ⚠ So a LIMP body gets HEAVIER, not lighter — "a limp NPC is heavy and doesn't fly off a hit, a
## standing one is light enough for its animation to move it, a held one has a fixed, predictable mass". Uniform scale ⇒ the
## part ratios (Jolt's ≤ 10:1) and the joint damping's time constant are unchanged. Switch: IRIS_RAGMASS=0 (always standing).
const MASS_HANDLED_K := 2.0          ## 130 / 65
const MASS_RAGDOLLED_K := 3.5        ## 227.5 / 65
static var ragmass := OS.get_environment("IRIS_RAGMASS") != "0"
var pin := 1.0                       ## 0 limp … 1 fully pinned (mounted on its post)
var mass_k := 1.0                    ## this tick's mass × the standing masses (tests read it)

## the mass multiple for a pin (0..1) and whether someone holds it — pure (unit tests)
static func mass_k_for(p: float, held: bool) -> float:
	if held: return MASS_HANDLED_K
	return lerpf(MASS_RAGDOLLED_K, 1.0, clampf(p, 0.0, 1.0))

func set_pin(p: float) -> void:
	pin = clampf(p, 0.0, 1.0); _mass_step()

func _mass_step() -> void:
	var k: float = mass_k_for(pin, not handles.is_empty()) if ragmass else 1.0
	if absf(k - mass_k) < 1e-4 or bodies.is_empty(): return
	mass_k = k
	for n in bodies: (bodies[n] as RigidBody3D).mass = float(PARTS[n][3]) * k

## the whole body's mass now (kg)
func total_mass() -> float:
	var m := 0.0
	for n in bodies: m += (bodies[n] as RigidBody3D).mass
	return m
var _post: StaticBody3D
var _weld: Generic6DOFJoint3D
var bodies := {}            ## name -> RigidBody3D
var _targets := {}          ## name -> Transform3D (followers)
var _send_t := 0.0
var _rest := {}             ## name -> local rest Transform3D
var _sim := true            ## do I simulate it (server / offline)?
## (npc9d3) an NPC's BODY (npc.gd): no post — "mounted" = PINNED: the parts ride frozen at the capsule's pose (B&S's animated layer,
## pin 1) and stay hidden behind the NPC's own look. A grab goes through the same grab()/handles; lifting a held head / torso / leg
## past LIFT_M (B&S HandleRagdollData liftOffset: neck 0.05 Fall, legs 0.10 Fall; torso 0.08 per the plan — B&S ungrabs there)
## DESTABILIZES it: unpinned, a real ragdoll, the NPC is "down". A grab alone never hurts; a THROWN body hurts on impact (_impacts).
var npc: Node3D = null
const BS_GRIP_N := 3000.0   ## an NPC body is held with B&S's hand (Creature_PlayerDefaultMale forceMaxPosition) — ours (~200 N) can't throw a person
const LIFT_M := {"head": 0.05, "chest": 0.08, "pelvis": 0.08, "thigh_l": 0.10, "thigh_r": 0.10, "shin_l": 0.10, "shin_r": 0.10}

func _ready() -> void:
	add_to_group("npc_rag" if npc else "ragdoll")     # (npc9d3) "ragdoll" alone = THE dummy (damage.gd get_first_node_in_group)
	var skin := StandardMaterial3D.new(); skin.albedo_color = Color(0.55, 0.6, 0.7) if npc else Color(0.95, 0.75, 0.15); skin.roughness = 0.6   # (npc9d3) an NPC's body in its own look's colour
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.15, 0.15, 0.17); dark.roughness = 0.7
	for n in PARTS:
		var d: Array = PARTS[n]
		var b := RigidBody3D.new(); b.name = "Dummy_" + n
		var cs := CollisionShape3D.new(); var mi := MeshInstance3D.new()
		match d[0]:
			"box":
				var sh := BoxShape3D.new(); sh.size = d[1]; cs.shape = sh
				var bm := BoxMesh.new(); bm.size = d[1]; mi.mesh = bm
			"sphere":
				var sp := SphereShape3D.new(); sp.radius = d[1].x; cs.shape = sp
				var sm := SphereMesh.new(); sm.radius = d[1].x; sm.height = d[1].x * 2.0; mi.mesh = sm
			_:
				var cp := CapsuleShape3D.new(); cp.radius = d[1].x; cp.height = d[1].y; cs.shape = cp
				var cm := CapsuleMesh.new(); cm.radius = d[1].x; cm.height = d[1].y; mi.mesh = cm
		mi.material_override = dark if n in ["pelvis"] else skin
		b.add_child(cs); b.add_child(mi); Solid.decor(mi)
		b.mass = d[3]
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.MY_HANDS | Layers.REMOTE_HAND
		b.continuous_cd = true
		b.angular_damp = 0.8
		var pm := PhysicsMaterial.new(); pm.friction = 0.8; pm.bounce = 0.05; b.physics_material_override = pm
		b.set_meta("ragdoll", true); b.set_meta("material", "rubber")
		b.set_meta("pierce_material", "flesh")                   # (melee6b-1114) a blade reads it as flesh (pierce.gd): it can be stabbed/cut
		b.max_contacts_reported = 4                               # (bootspam-1104) no contact_monitor: _touch_step() below
		add_child(b)
		_rest[n] = Transform3D(Basis(), d[2])
		b.transform = _rest[n]
		bodies[n] = b
	for ji in JOINTS.size(): _jnodes[ji] = _join(JOINTS[ji])
	# chest bands (a crash-test dummy look)
	var mark := StandardMaterial3D.new(); mark.albedo_color = Color(0.1, 0.1, 0.1)
	var stripe := MeshInstance3D.new(); var smh := BoxMesh.new(); smh.size = Vector3(0.37, 0.04, 0.21); stripe.mesh = smh
	stripe.material_override = mark; stripe.position = Vector3(0, 0.05, 0); bodies.chest.add_child(stripe); Solid.decor(stripe)
	if npc:
		for n in bodies:
			bodies[n].set_meta("npc", npc.get("key"))                      # hits on a part are the NPC's (damage.gd target_key)
			for m in ["material", "pierce_material"]: bodies[n].set_meta(m, npc.get("stats").material)   # (9HF-4) its flesh | metal, not the dummy's rubber
			for o in [npc] + npc.get("hands"): bodies[n].add_collision_exception_with(o)   # never its own capsule / hands
		_mount(); _sim = _i_sim(); _set_sim(_sim); return
	# the stand: a post behind the pelvis, the pelvis welded to it
	var post_m := StandardMaterial3D.new(); post_m.albedo_color = Color(0.3, 0.3, 0.32); post_m.metallic = 0.6
	var pm2 := MeshInstance3D.new(); var pbm := BoxMesh.new(); pbm.size = Vector3(0.06, 1.0, 0.06); pm2.mesh = pbm
	pm2.material_override = post_m; pm2.position = Vector3(0, 0.5, -0.2); add_child(pm2)
	_post = Solid.box(pm2)
	var base := MeshInstance3D.new(); var bbm := BoxMesh.new(); bbm.size = Vector3(0.5, 0.04, 0.5); base.mesh = bbm
	base.material_override = post_m; base.position = Vector3(0, 0.02, -0.1); add_child(base); Solid.box(base)
	_mount()
	_sim = _i_sim()
	_set_sim(_sim)

func _i_sim() -> bool:
	if not Net.online(): return true
	return sim_peer == multiplayer.get_unique_id()

func _mount() -> void:
	if npc:
		handles.clear(); mounted = true; set_pin(1.0); _set_sim(_sim)          # back on its feet = out of every hand (it breaks free)
		for n in bodies: bodies[n].visible = false
		return
	if _weld and is_instance_valid(_weld): _weld.queue_free()
	_weld = Generic6DOFJoint3D.new()                             # all six axes locked = welded
	_weld.transform = Transform3D(Basis(), PARTS.pelvis[2] + Vector3(0, 0, -0.12))
	add_child(_weld); _weld.node_a = _weld.get_path_to(_post); _weld.node_b = _weld.get_path_to(bodies.pelvis)
	mounted = true
	set_pin(1.0)

## HITS are judged from what hit it (the joints spread a blow through the welded body, so no part's own speed tells
## you how hard it was): a thrown/held prop = its mass × speed, a player's hand = its speed × ~2 kg of arm, an arrow
## (arrow.gd calls hit()). Only the simulator (server/offline) judges; a hard enough hit knocks it off its post.
func _touched(other: Node, part: RigidBody3D) -> void:
	if not _sim or other == null or other.has_meta("ragdoll"): return
	var j := 0.0
	if "prop_id" in other:
		var v: Vector3 = other.linear_velocity if not other.freeze else Impacts._prev_v.get(other.prop_id, Vector3.ZERO)
		j = other.mass * v.length()
	elif other.is_in_group("remote_hand") and other.has_meta("avatar"):
		var av = other.get_meta("avatar")
		j = 2.0 * (av.hand_vel[int(other.get_meta("index"))] as Vector3).length()
		PhysSafe.impulse(part, (av.hand_vel[int(other.get_meta("index"))] as Vector3) * 0.6, "ragdoll.gd:_touched")   # the punch lands
	hit(j, part.global_position)

func hit(impulse: float, at: Vector3) -> void:
	if not _sim: return
	if impulse > 1.0: Impacts.play(at, "rubber", clamp(impulse / 3.0, 0.6, 6.0), 4.0, 0.3)
	if Time.get_ticks_msec() < _stun_block_until: return              # just stood up: its parts snapping home aren't blows
	var before: float = stun.value
	stun.add(_Damage.stun_of(impulse))
	if stun.value > before + 0.05: flinches += 1
	if mounted and stun.knocked(): _knock_off()

## (damage6a-1114) a player's OWN fist met part `col` (damage.gd fists_step on that player's peer): flinch + the push, where
## I'm simulated (the server's copy feels remote hands itself through _touched)
func flinch(col, impulse: float, push: Vector3) -> void:
	if not _sim or not (col is RigidBody3D) or not col.has_meta("ragdoll"): return
	(col as RigidBody3D).sleeping = false
	if push.is_finite(): PhysSafe.impulse((col as RigidBody3D), push.limit_length(12.0), "ragdoll.gd:flinch")
	hit(impulse, (col as Node3D).global_position)

## (melee6b-1114, 6B) B&S PUSH: a medieval weapon's hit (damage.gd) → push level (speed, the class's table) → reaction
## (melee.gd REACT: level × idle/staggered × head-or-leg) → a velocity change on the hit part + stun (REACTION_FX);
## "destabilize" knocks it off its post at once (B&S: L4 always, head/leg from L2) — the one exception to built-up stun,
## for medieval weapons only (fists/props keep damage6a's built-up stun). Staggered = a reaction in the last STAGGER_S.
const _Melee = preload("res://scripts/melee.gd")
var reactions: Array = []   ## (tests) {part, group, table, v, level, staggered, reaction}
var reaction_n := 0         ## (tests) how many reactions ever (the list keeps the last 20)
var _stagger_until := 0     ## ms
func melee_push(part: RigidBody3D, table: String, v: float, dir: Vector3) -> String:
	var nm := str(part.name).trim_prefix("Dummy_")
	var group := str(_Melee.DUMMY_PART.get(nm, "torso"))
	var lvl := _Melee.push_level(table, v)
	var now := Time.get_ticks_msec()
	var staggered := now < _stagger_until
	var r := _Melee.reaction(lvl, staggered, group)
	reaction_n += 1
	reactions.append({"part": nm, "group": group, "table": table, "v": snappedf(v, 0.01), "level": lvl, "staggered": staggered, "reaction": r})
	if reactions.size() > 20: reactions.pop_front()
	if r == "none" or not _sim or now < _stun_block_until: return r
	var fx: Array = _Melee.REACTION_FX[r]
	_stagger_until = now + int(_Melee.STAGGER_S * 1000.0)
	part.sleeping = false
	if dir.is_finite() and dir.length() > 0.5: PhysSafe.impulse(part, dir.normalized() * float(fx[0]) * part.mass, "ragdoll.gd:melee_push")   # a velocity change (B&S: mass-independent)
	if r == "destabilize":
		if mounted: _knock_off()
	else:
		var before: float = stun.value
		stun.add(float(fx[1]))
		if stun.value > before + 0.05: flinches += 1
		if mounted and stun.knocked(): _knock_off()
	return r

## (damage6a-1114) the server's health ran out: off the post (whoever simulates it hears it through the pose stream's mounted flag)
func knock_by_damage() -> void:
	if mounted: _knock_off()

func _knock_off() -> void:
	if _weld and is_instance_valid(_weld): _weld.queue_free()
	_weld = null; mounted = false
	set_pin(0.0)
	if npc:
		_set_sim(_sim); _iv.clear()                                    # a new fall: no samples from the last one
		for n in bodies: bodies[n].visible = npc.get("skin") == null; bodies[n].linear_velocity = Vector3.ZERO; bodies[n].angular_velocity = Vector3.ZERO   # (9HF-1) a skin wears the parts
		npc.knocked()

func _join(j: Array) -> Joint3D:
	var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
	a.add_collision_exception_with(b)
	var at: Vector3 = j[3]
	if j[2] == "hinge":
		var h := HingeJoint3D.new()
		h.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), at)          # axis (local Z) along X: bends forward/back
		add_child(h); h.node_a = h.get_path_to(a); h.node_b = h.get_path_to(b)
		h.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		# knees fold BACK, elbows fold FORWARD (10-27: both used the knee's range, so the forearm bent backwards — measured:
		# a forward lift of the forearm stalled 8 cm short, a backward one reached; the knee bent back as it should)
		if str(j[1]).begins_with("fore"):
			h.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-2.0)); h.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(float(j[5])))
		else:
			h.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-float(j[5]))); h.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(2.0))
		return h
	else:
		var c := ConeTwistJoint3D.new()
		c.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), at)    # twist axis (local X) along the limb (−Y)
		add_child(c); c.node_a = c.get_path_to(a); c.node_b = c.get_path_to(b)
		c.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(float(j[4])))
		c.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(float(j[5])))
		return c
	return null

func _set_sim(on: bool) -> void:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		b.freeze = not on or (npc != null and mounted)

## back on its feet (server / offline; everyone else follows the stream)
func stand_up() -> void:
	if Net.online() and Net.is_server and sim_peer != 1:
		sim_peer = 1; _sim = true; _set_sim(true); _owner_down.rpc(1, _pack(), mounted)   # whoever had it: the server resets it
	handles.clear()
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		b.transform = _rest[n]; b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO; b.sleeping = false
	if npc: _mount()                                                # (npc9d3) frozen NOW: unpinned for a tick it overlapped its capsule
	else: _mount.call_deferred()
	if not severed.is_empty(): _reattach.call_deferred()            # (melee2-1114) every cut-off limb back on
	stun.reset(); _stun_block_until = Time.get_ticks_msec() + 1000
	if Net.damage and npc == null: Net.damage.refill("dummy")       # (damage6a-1114) back up = full health
	if Net.online() and Net.is_server: _poses_down.rpc(_pack(), true, true)

func _pack() -> Array:
	var out := []
	for n in bodies: out.append(bodies[n].global_transform)
	return out

## = body_entered with contact_monitor on (bootspam-1104): a body this part wasn't touching last tick → _touched, once
## per touch, on every peer (_touched itself only judges on the simulator) — contact_monitor's engine bookkeeping logged
## "tree_entered … callable: ''" on every touch that ended in the release builds (impacts.gd reporting(), godot#95512)
var _touching := {}
func _touch_step() -> void:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		var now: Array = Impacts.touching(b)
		var was: Array = _touching.get(n, [])
		for o in now: if not was.has(o): _touched(o, b)
		_touching[n] = now

func _physics_process(delta: float) -> void:
	_touch_step()
	if Net.online() and Net.is_server and sim_peer != 1 and not Net.names.has(sim_peer):
		sim_peer = 1; _owner_down.rpc(1, _pack(), mounted)                # the player who had it left: it's mine again
	var sim_now: bool = _i_sim()
	if sim_now != _sim: _sim = sim_now; _set_sim(_sim)
	if Net.online() and not Net.is_server: _claim_check(delta)
	if npc and mounted:                                              # (npc9d3) pinned: ride the capsule; the NPC stream moves it everywhere
		global_transform = npc.global_transform
		if not (_sim and _lifted()): return
		_knock_off(); _send_t = 1.0
	if npc and not mounted and (not Net.online() or Net.is_server): _impacts(delta)
	if _sim:
		stun.decay(delta)
		if damping: _joint_damping()
		if mounted and not npc: _chest_roll()
		_handles_step(delta)
		if not Net.online(): return
		_send_t += delta
		if _send_t < 1.0 / SEND_HZ: return
		_send_t = 0.0
		var awake := false
		for n in bodies: if not bodies[n].sleeping: awake = true; break
		if awake or _tail > 0:
			_tail = 3 if awake else _tail - 1
			if Net.is_server: _poses_down.rpc(_pack(), false, mounted)
			else: _poses_up.rpc_id(1, _pack(), mounted)
		return
	# follower: glide to the latest poses
	if _targets.is_empty(): return
	var k := 1.0 - exp(-20.0 * delta)
	for n in _targets:
		var b: RigidBody3D = bodies[n]
		b.global_transform = b.global_transform.interpolate_with(_targets[n], k)
var _tail := 0

@rpc("authority", "unreliable_ordered")
func _poses_down(poses: Array, snap: bool, mnt := true) -> void:
	if _sim or poses.size() != bodies.size(): return
	_take_poses(poses, snap, mnt)

## → false (nothing applied) if ANY pose is bad. (bp-net-1116) It used to check while applying: a bad k-th pose (a NaN from a
## client's exploded sim) left the first k bodies snapped to the new poses and the rest where they were — a torn ragdoll on the
## server and, through the relay of the same batch, on every peer.
func _take_poses(poses: Array, snap: bool, mnt: bool) -> bool:
	if poses.size() != bodies.size(): return false
	for xf in poses:
		if not (xf is Transform3D) or not Net._xf_ok(xf): return false
	var i := 0
	for n in bodies:
		var xf: Transform3D = poses[i]; i += 1
		if npc and mnt: bodies[n].transform = _rest[n]; _targets.erase(n); continue   # (npc9dmp) PINNED = at rest on MY capsule: a world pose built where the server's was (the join packet, then a claim's snap) tore it 8.8 m off
		_targets[n] = xf
		if snap: bodies[n].global_transform = xf
	if mnt != mounted:
		if mnt: _mount()
		else: _knock_off()
	return true

## the player simulating it streams its poses up; the server's copy follows them and passes them on
@rpc("any_peer", "unreliable_ordered")
func _poses_up(poses: Array, mnt: bool) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if who != sim_peer or poses.size() != bodies.size() or not Net._rate_ok(who, "ragdoll"): return
	if not _take_poses(poses, false, mnt): return                     # (bp-net-1116) a refused batch isn't relayed either
	for other in Net.names.keys(): if other != who: _poses_down.rpc_id(other, poses, false, mnt)

## CLAIM (client): my hand is near it and someone else simulates it ⇒ simulate it HERE now (optimistic, like props.gd
## claim_now) and ask the server; it confirms, or tells me who has it and I go back to following.
func _claim_check(delta: float) -> void:
	var me := multiplayer.get_unique_id()
	var hands := _my_hands()
	var near := INF
	var pel: Vector3 = bodies.pelvis.global_position
	for h in hands: if (h as Vector3).distance_squared_to(pel) < 9.0: near = minf(near, _dist_to_body(h))   # (3 m cull: cheap when far)
	if sim_peer == me:
		_still_t = _still_t + delta if (near > KEEP_R and handles.is_empty() and _all_still()) else 0.0
		if _still_t > STILL_S:                                       # done with it: back to the server, exactly as it lies
			_still_t = 0.0; sim_peer = 1; _give_up.rpc_id(1, _pack(), mounted)
		return
	if near > CLAIM_R or Time.get_ticks_msec() / 1000.0 - _claim_t < CLAIM_RETRY: return
	if sim_peer != 1: return                                          # another player is at it: theirs (no stealing)
	_claim_t = Time.get_ticks_msec() / 1000.0
	sim_peer = me; claims += 1; _still_t = 0.0
	for n in _targets: bodies[n].global_transform = _targets[n]       # start from the newest pose, not mid-glide
	_claim_up.rpc_id(1)

@rpc("any_peer", "reliable")
func _claim_up() -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "claim"): _owner_down.rpc_id(who, sim_peer, _pack(), mounted); return
	if sim_peer == 1 or sim_peer == who or not Net.names.has(sim_peer):
		sim_peer = who
		_owner_down.rpc(who, _pack(), mounted)
	else:
		_owner_down.rpc_id(who, sim_peer, _pack(), mounted)          # refused: someone else has it — follow from here

@rpc("any_peer", "reliable")
func _give_up(poses: Array, mnt: bool) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if who != sim_peer or poses.size() != bodies.size(): return
	if not _take_poses(poses, true, mnt): poses = _pack(); mnt = mounted     # (bp-net-1116) a bad hand-back: the server's own pose goes out
	sim_peer = 1
	for n in bodies: bodies[n].linear_velocity = Vector3.ZERO; bodies[n].angular_velocity = Vector3.ZERO
	_owner_down.rpc(1, poses, mnt)

@rpc("authority", "reliable")
func _owner_down(peer: int, poses: Array, mnt: bool) -> void:
	var me := multiplayer.get_unique_id()
	if peer == me and sim_peer == me: return                         # confirmed: I already simulate it from here
	sim_peer = peer; _sim = _i_sim(); _set_sim(_sim)                  # (npc9d3) now: a _poses_down in the same frame must not be dropped
	if poses.size() == bodies.size(): _take_poses(poses, peer != me, mnt)

func _my_hands() -> Array:
	var out := []
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("get_pose"):
		var ps: Dictionary = pl.get_pose()
		for k in ["left", "right"]: if ps.get(k) is Transform3D: out.append((ps[k] as Transform3D).origin)
	return out

func _all_still() -> bool:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		if b.linear_velocity.length() > 0.05 or b.angular_velocity.length() > 0.15: return false
	return true

## distance from a world point to the dummy's nearest surface (any part)
func _dist_to_body(p: Vector3) -> float:
	var best := INF
	for n in bodies: best = minf(best, part_dist(n, p))
	return best

## distance from a world point to one part's surface (its real collider: box / sphere / capsule)
func part_dist(n: String, p: Vector3) -> float:
	var d: Array = PARTS[n]
	var l: Vector3 = (bodies[n] as Node3D).global_transform.affine_inverse() * p
	match d[0]:
		"box":
			var h: Vector3 = (d[1] as Vector3) * 0.5
			var q := Vector3(absf(l.x) - h.x, absf(l.y) - h.y, absf(l.z) - h.z)
			return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
		"sphere":
			return l.length() - d[1].x
		_:
			var hl: float = maxf(d[1].y * 0.5 - d[1].x, 0.0)
			return Vector3(l.x, l.y - clampf(l.y, -hl, hl), l.z).length() - d[1].x

## the part a hand at `p` closes on ("" = none within `r` of its surface)
func part_near(pv, r := GRAB_R) -> String:
	var p := _vec(pv)
	if npc and mounted: r += float(npc.get("stats").radius) - 0.1          # (npc9d3) standing, its capsule (r 0.3) is the skin: parts sit ~0.2 m in
	var best := ""; var bd := r
	for n in bodies:
		var dd := part_dist(n, p)
		if dd < bd: bd = dd; best = n
	return best

# ---------- grabbing a limb (hands: rig_xr / rig_iris; key = "vr:0" …) ----------
func grab(key: String, part: String, atv, fmax := GRAB_FMAX) -> bool:
	if not bodies.has(part): return false
	if npc: fmax = maxf(fmax, BS_GRIP_N)
	var at := _vec(atv)
	var b: RigidBody3D = bodies[part]
	var l: Vector3 = b.global_transform.affine_inverse() * at
	if part_dist(part, at) > 0.0: l = b.global_transform.affine_inverse() * _surface_point(part, at)   # hold its SKIN, not the air
	handles[key] = {"part": part, "local": l, "target": at, "fmax": fmax, "y0": at.y}
	_still_t = 0.0
	_mass_step()
	return true

func move_handle(key: String, to) -> void:
	if handles.has(key): handles[key].target = _vec(to)

## (the control socket hands me JSON arrays)
static func _vec(v) -> Vector3:
	return v if v is Vector3 else Vector3(float(v[0]), float(v[1]), float(v[2]))

## (npc9d3) a held part pulled up past its LIFT_M since the grab (in the NPC's frame: its basis is yaw-only ⇒ world y)
func _lifted() -> bool:
	for k in handles:
		var h: Dictionary = handles[k]
		if LIFT_M.has(h.part) and (h.target as Vector3).y - float(h.y0) > float(LIFT_M[h.part]): return true   # (the hand may close on the capsule skin, not the part)
	return false

## (npc9d3, SERVER) a THROWN body's impacts: B&S Damager "Ragdoll" staticVelocityDamageCurve — a part meeting the world at Δv 4 m/s
## does 0, at 12 m/s 12.5 (of B&S's 50 HP; linear, flat beyond) ⇒ × max_hp/50 here. "Thrown" = the trunk moving > THROW_V
## sideways (a grab-and-drop falls straight down: never hurts) within THROW_S. One hit per part per 0.1 s (B&S hitDelayByCollider).
## Measured from what the server SEES (its own sim, or the simulating player's stream) — the thrower is that player.
const THROW_V := 2.0
const THROW_S := 3.0
const IMPACT_V0 := 4.0
const IMPACT_V1 := 12.0
const IMPACT_HP := 12.5
const _IMPACT_PARTS := ["head", "chest", "pelvis"]
var _it := 0.0
var _thrown_until := -1.0
var _iv := {}               ## part -> [pos, t, v, v_before]
var _ihit := {}             ## part -> t of its last impact
var thrower := 0            ## (tests) who threw it last
static func impact_damage(dv: float, max_hp: float) -> float:
	return IMPACT_HP * clampf((dv - IMPACT_V0) / (IMPACT_V1 - IMPACT_V0), 0.0, 1.0) * max_hp / 50.0

func _impacts(delta: float) -> void:
	_it += delta
	var trunk := Vector3.ZERO
	for n in _IMPACT_PARTS:
		var p: Vector3 = (bodies[n] as Node3D).global_position if _sim or not _targets.has(n) else (_targets[n] as Transform3D).origin
		var s: Array = _iv.get(n, [p, _it, Vector3.ZERO, Vector3.ZERO])
		if _it - float(s[1]) < 0.02 or p == s[0]: _iv[n] = s; continue           # no new sample (a follower: ~30 Hz)
		var v: Vector3 = (p - (s[0] as Vector3)) / (_it - float(s[1]))
		var dv: float = maxf((s[2] as Vector3).length(), (s[3] as Vector3).length()) - v.length()   # the speed it lost (a bounce isn't twice)
		_iv[n] = [p, _it, v, s[2]]
		if n != "head": trunk += v * 0.5
		if _it < _thrown_until and dv > IMPACT_V0 and _it - float(_ihit.get(n, -1.0)) > 0.1 and Net.damage:
			_ihit[n] = _it
			var by_k := "p%d" % thrower if thrower > 0 else "impact"
			var row: float = _Melee.PART[_Melee.DUMMY_PART[n]].dmg                # B&S body-part row: the head ×3 (Zeke 01:5x: grab/throw/bash too)
			Net.damage.apply_server(0, str(npc.get("key")), impact_damage(dv, Net.damage.max_hp(str(npc.get("key")))) * row, "blunt", p, by_k)
	if Vector2(trunk.x, trunk.z).length() > THROW_V:
		_thrown_until = _it + THROW_S
		if sim_peer != 1 or not Net.online(): thrower = sim_peer        # the player simulating it (offline: me)

func release(key: String) -> void:
	handles.erase(key)
	_mass_step()

func _surface_point(n: String, p: Vector3) -> Vector3:
	var c: Vector3 = (bodies[n] as Node3D).global_position
	var dd := part_dist(n, p)
	return p + (c - p).normalized() * maxf(dd, 0.0)

## a hand holds a part at a point: a critically-damped spring toward the hand, capped at the arm's force (on the simulator)
func _handles_step(_delta: float) -> void:
	var w := TAU * GRAB_HZ
	for key in handles:
		var h: Dictionary = handles[key]
		var b: RigidBody3D = bodies[h.part]
		var at: Vector3 = b.global_transform * (h.local as Vector3)
		var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
		if st == null: continue
		var v_pt: Vector3 = b.linear_velocity + b.angular_velocity.cross(at - (b.global_position + st.center_of_mass))
		var m_eff: float = maxf(b.mass, 1.0) * 2.0                       # the limb drags its neighbours: ~2× its own mass
		var f: Vector3 = (((h.target as Vector3) - at) * w * w - v_pt * 2.0 * w) * m_eff
		b.sleeping = false
		PhysSafe.force_at(b, f.limit_length(float(h.fmax)), at - b.global_position, "ragdoll.gd:_handles_step")

## (fix9d3-1128) the chest balances on the welded pelvis (a 25° cone, nothing holds it up) and slumps BACK to the cone's rim — the
## pose every dummy test was tuned on — but along the rim nothing held it either, so float rounding picked a sideways roll: at
## the moved temple (z 812) back + 1 cm right, the left forearm wedged on the hip (dummy D7: a kick barely swung it; D9: a grab
## led it 15 cm short). A spring on that ROLL only (about the dummy's forward axis), while it stands on its post.
const ROLL_K := 60.0     ## N·m/rad (≫ the ~17 N·m the slumped chest + head weigh sideways at the rim)
const ROLL_C := 6.0      ## N·m·s/rad
func _chest_roll() -> void:
	var c: RigidBody3D = bodies.chest; var fw := global_transform.basis.z
	var side := c.global_transform.basis.y.dot(global_transform.basis.x)
	PhysSafe.torque(c, fw * (ROLL_K * side - ROLL_C * c.angular_velocity.dot(fw)), "ragdoll.gd:_chest_roll")

## PASSIVE JOINT DAMPING: τ = −c·(ω_child − ω_parent), c = I(everything beyond the joint, about the joint) / DAMP_TAU —
## the WHOLE distal chain (a hip carries thigh + shin), so a long heavy leg is damped as hard, relative to its inertia,
## as a light arm (with the child part alone the leg still rang ~4 s)
func _joint_damping() -> void:
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for ji in JOINTS.size():
		var j: Array = JOINTS[ji]
		if severed.has(j[1]): continue                                   # (melee2) a cut-off limb isn't damped to its stump
		var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
		if a.sleeping and b.sleeping: continue
		if not _damp_c.has(ji): _damp_c[ji] = _chain_inertia(ji) / DAMP_TAU
		var rel: Vector3 = b.angular_velocity - a.angular_velocity
		if rel.length_squared() < 1e-6: continue
		var c: float = _damp_c[ji] * mass_k             # (finish6a) every part × mass_k ⇒ the same time constant
		# A limb SWINGS about its joint: damp that as a force on the child's centre against its swing speed (+ the
		# reaction on the parent at the joint). A pure torque spins a light upper arm about its own centre first and
		# had to be clamped so hard (explicit integration overshoot) that the legs still rang ~4 s.
		var anchor: Vector3 = b.global_transform * (_anchor_b(ji))
		var r: Vector3 = b.global_position - anchor
		var r2: float = maxf(r.length_squared(), 1e-4)
		var m_lim: float = b.mass if (mounted and a == bodies.pelvis) else minf(a.mass, b.mass)
		var c_lin: float = minf(c / r2, DAMP_STEP * m_lim / dt)
		var f: Vector3 = -rel.cross(r) * c_lin
		PhysSafe.force(b, f, "ragdoll.gd:_joint_damping"); PhysSafe.force_at(a, -f, anchor - a.global_position, "ragdoll.gd:_joint_damping")
		# twist about the limb's own axis: a small torque (its inertia about that axis is tiny — clamp it)
		var ax: Vector3 = r / sqrt(r2)
		var tw: float = rel.dot(ax)
		var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
		if st and absf(tw) > 1e-3:
			var inv_i: float = ax.dot(st.inverse_inertia_tensor * ax)
			var c_tw: float = minf(c, DAMP_STEP / maxf(inv_i * dt, 1e-6))
			PhysSafe.torque(b, -ax * tw * c_tw, "ragdoll.gd:_joint_damping"); PhysSafe.torque(a, ax * tw * c_tw, "ragdoll.gd:_joint_damping")

## joint `ji`'s anchor in the child body's frame (from the rest pose)
var _anchors := {}
func _anchor_b(ji: int) -> Vector3:
	if not _anchors.has(ji): _anchors[ji] = (_rest[JOINTS[ji][1]] as Transform3D).affine_inverse() * (JOINTS[ji][3] as Vector3)
	return _anchors[ji]

## the moment of inertia, about joint `ji`'s anchor, of every part on the far side of it from the pelvis (rest pose)
func _chain_inertia(ji: int) -> float:
	var j: Array = JOINTS[ji]
	var depth := {"pelvis": 0}; var frontier := ["pelvis"]
	while not frontier.is_empty():
		var n: String = frontier.pop_front()
		for jj in JOINTS:
			for k in 2:
				var o: String = jj[1 - k]
				if jj[k] == n and not depth.has(o): depth[o] = depth[n] + 1; frontier.append(o)
	var child: String = j[0] if int(depth.get(j[0], 0)) > int(depth.get(j[1], 0)) else j[1]
	var parent: String = j[1] if child == j[0] else j[0]
	var seen := {parent: true, child: true}; var stack := [child]; var total := 0.0
	while not stack.is_empty():
		var n: String = stack.pop_back()
		total += _limb_inertia(n, j[3])
		for jj in JOINTS:
			for k in 2:
				var o: String = jj[1 - k]
				if jj[k] == n and not seen.has(o): seen[o] = true; stack.append(o)
	return total

## one part's moment of inertia about a point (its own tensor's largest axis + m·d² — parallel axes)
func _limb_inertia(n: String, anchor: Vector3) -> float:
	var d: Array = PARTS[n]
	var m: float = d[3]
	var own := 0.0
	match d[0]:
		"box":
			var sz: Vector3 = d[1]
			own = m * (sz.y * sz.y + maxf(sz.x, sz.z) * maxf(sz.x, sz.z)) / 12.0
		"sphere": own = 0.4 * m * d[1].x * d[1].x
		_: own = m * (3.0 * d[1].x * d[1].x + d[1].y * d[1].y) / 12.0
	var r: float = (d[2] as Vector3).distance_to(anchor)
	return own + m * r * r

## (tests) every part's world position
func parts_at() -> Dictionary:
	var out := {}
	for n in bodies:
		var g: Vector3 = bodies[n].global_position
		out[n] = [snappedf(g.x, 0.001), snappedf(g.y, 0.001), snappedf(g.z, 0.001)]
	return out

## (tests, bug pass 5) the hinge bend of a lower limb part ("fore_l", "shin_r", ...) relative to its upper part, in degrees:
## + = its far end swung toward the dummy's FRONT (an elbow folding the anatomical way), − = toward its back (a knee).
## Measured from the two bodies' orientations, about the hinge axis (local X; every rest basis is identity).
func bend(lower: String) -> float:
	for j in JOINTS:
		if j[1] == lower and j[2] == "hinge":
			var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
			var q := Quaternion((a.global_basis.orthonormalized().inverse() * b.global_basis.orthonormalized()))
			var tw := 2.0 * atan2(q.x, q.w)                      # twist about a's X: +θ swings −Y (down) toward −Z (the back)
			return snappedf(-rad_to_deg(wrapf(tw, -PI, PI)), 0.1)
	return NAN

## (tests) A/B the joint damping
var damping := true
func set_damping(on: bool) -> bool:
	damping = on; return damping

## (tests) how much each limb is still moving: part -> |ω| (rad/s)
func motion() -> Dictionary:
	var out := {}
	for n in bodies: out[n] = snappedf(bodies[n].angular_velocity.length(), 0.001)
	return out

## a late joiner: where it is right now
func send_to(peer: int) -> void:
	_owner_down.rpc_id(peer, sim_peer, _pack(), mounted)
	if not severed.is_empty(): _severed_down.rpc_id(peer, severed.keys())

func state() -> Dictionary:
	var h: Vector3 = bodies.head.global_position; var p: Vector3 = bodies.pelvis.global_position
	return {"damp_c": _damp_c.values().map(func(x): return snappedf(x, 0.01)), "mounted": mounted, "head_y": snappedf(h.y, 0.01), "pelvis": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
		"standing": h.y > global_position.y + 1.4, "awake": bodies.values().filter(func(b): return not b.sleeping).size(),
		"stun": snappedf(stun.value, 0.01), "flinches": flinches, "reactions": reactions.slice(-6), "reaction_n": reaction_n, "hp": snappedf(Net.damage.hp_of("dummy"), 0.001) if Net.damage else -1.0,
		"pin": pin, "mass_k": mass_k, "kg": snappedf(total_mass(), 0.1),
		"severed": severed.keys(), "slices": slices.slice(-4), "slice_n": slice_n, "sim_peer": sim_peer, "sim_here": _sim, "claims": claims, "handles": handles.keys(), "parts": parts_at(), "me": multiplayer.get_unique_id() if Net.online() else 1}


# ---------- DISMEMBERMENT (melee2-1114, B&S §7.3 — the training dummy ONLY; avatars stay whole: not decided) ----------
## Our dummy is ten separate rigid parts with their own meshes, so a slice needs no mesh split (B&S's skin-weight rip):
## the joint at the cut goes, a flesh-coloured CAP shows on the stump and on the piece, the piece pops away (melee.gd
## SLICE_*). The cut can only land at a joint (within 4 cm of its plane, B&S sliceWidth). Which joints: every one but the
## spine (neck, shoulders, elbows, hips, knees) — the hit part's OWN joint first (B&S), then the joints of its children
## (a cut just above the elbow lands on the upper arm's collider). STAND UP reattaches everything.
## MULTIPLAYER: whoever's blade bit decides (pierce.gd authority, like every bite); the server keeps the list and tells
## everyone (_severed_down) — late joiners too (send_to); whoever simulates the dummy drops the joint and pops the piece.
var _jnodes := {}           ## joint index -> its Joint3D
var severed := {}           ## cut-off part (a joint's child) -> true
var slices: Array = []      ## (tests) {part, ok, why, v, plane_d, up_dot, fwd_dot}
var slice_n := 0            ## (tests) slices that happened
const NO_SLICE := ["pelvis"] ## the spine joint (chest ↔ pelvis) never parts
const SEVER_REACH_M := 8.0  ## server: a player asking to cut a limb must have their head this close to it (held or thrown blade)

## judge a slash that ENTERED `part` at `at`: up = the blade's line, fwd = the edge's swing normal (both unit), v = |v_rel|.
## → melee.slice_ok's dict + {part (the piece that would come off)}; nothing is cut here
func slice_check(part: RigidBody3D, at: Vector3, up: Vector3, fwd: Vector3, v: float, cls_key: String, entered := true) -> Dictionary:
	var nm := str(part.name).trim_prefix("Dummy_")
	var cands: Array = []
	for ji in JOINTS.size():
		var j: Array = JOINTS[ji]
		if NO_SLICE.has(j[1]) or severed.has(j[1]): continue
		if j[1] == nm: cands.push_front(ji)                         # its own joint first (B&S), then its children's
		elif j[0] == nm: cands.append(ji)
	var best := {"ok": false, "why": "no_joint", "part": ""}
	var best_d := INF
	for ji in cands:
		var child: RigidBody3D = bodies[JOINTS[ji][1]]
		var anchor: Vector3 = child.global_transform * _anchor_b(ji)
		var limb := child.global_position - anchor
		if limb.length() < 1e-3: continue
		limb = limb.normalized()
		var d := (at - anchor).dot(limb)
		var r := _Melee.slice_ok(cls_key, v, entered, d, limb, up, fwd)
		r["part"] = str(JOINTS[ji][1])
		if r.ok: return r
		if absf(d) < best_d: best_d = absf(d); best = r
	return best

## log a judged slice attempt (tests read state().slices)
func note_slice(r: Dictionary, v: float) -> void:
	var e := r.duplicate(); e["v"] = snappedf(v, 0.01)
	slices.append(e); if slices.size() > 20: slices.pop_front()

## cut `child` off here, now (the deciding peer); the server keeps the list and tells everyone
func sever(child: String, dir_hint := Vector3.ZERO) -> bool:
	if not PARTS.has(child) or NO_SLICE.has(child) or severed.has(child): return false
	if Net.online() and not Net.is_server:
		_sever_up.rpc_id(1, child)          # a client only ASKS: the server's list cuts it everywhere (incl. here) — a cut made
		return true                         # here first stayed cut on this peer alone when the server refused it (meleemp M6 run 1)
	_sever_local(child, dir_hint)
	if Net.online(): _severed_down.rpc(severed.keys())
	return true

func _sever_local(child: String, dir_hint := Vector3.ZERO) -> void:
	if severed.has(child): return
	var ji := -1
	for i in JOINTS.size(): if JOINTS[i][1] == child: ji = i
	if ji < 0: return
	severed[child] = true; slice_n += 1
	var jn = _jnodes.get(ji)
	if jn != null and is_instance_valid(jn): (jn as Node).free()       # NOW: one more step and it would yank the piece back
	_jnodes.erase(ji)
	var parent: RigidBody3D = bodies[JOINTS[ji][0]]; var piece: RigidBody3D = bodies[child]
	var anchor: Vector3 = piece.global_transform * _anchor_b(ji)
	var limb := (piece.global_position - anchor)
	limb = limb.normalized() if limb.length() > 1e-3 else Vector3.UP
	_cap(piece, anchor, limb); _cap(parent, anchor, -limb)
	if not _sim: return
	var sep := _Melee.SLICE_SEP_HEAD if child == "head" else _Melee.SLICE_SEP
	var push := limb * sep + (dir_hint.normalized() * 0.5 if dir_hint.length() > 1e-3 else Vector3.ZERO)
	for n in _below(child):                                          # the piece + everything hanging off it
		var b: RigidBody3D = bodies[n]
		b.sleeping = false
		b.linear_velocity = PhysSafe.vel(b.linear_velocity * _Melee.SLICE_VMULT + push, "ragdoll.gd:_sever_local")

## the part and every part beyond it (away from the pelvis)
func _below(child: String) -> Array:
	var out := [child]; var i := 0
	while i < out.size():
		for j in JOINTS: if j[0] == out[i] and not out.has(j[1]) and j[1] != "pelvis": out.append(j[1])
		i += 1
	return out

## the cut face: a flat flesh disc at the joint, on each side
func _cap(b: RigidBody3D, at: Vector3, outward: Vector3) -> void:
	var mi := MeshInstance3D.new(); mi.name = "SliceCap"
	var cm := CylinderMesh.new(); cm.top_radius = 0.045; cm.bottom_radius = 0.045; cm.height = 0.006; cm.radial_segments = 16
	if str(b.name) == "Dummy_head" or str(b.name) == "Dummy_chest": cm.top_radius = 0.05; cm.bottom_radius = 0.05
	mi.mesh = cm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.55, 0.08, 0.08); m.roughness = 0.35
	mi.material_override = m
	b.add_child(mi); Solid.decor(mi)
	var y := -outward.normalized()                                   # the disc's axis along the limb
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	mi.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)
	mi.add_to_group("slice_cap")

## STAND UP: every cut-off limb back on (the parts are already back at rest)
func _reattach() -> void:
	for child in severed.keys():
		for ji in JOINTS.size():
			if JOINTS[ji][1] == child and not _jnodes.has(ji): _jnodes[ji] = _join(JOINTS[ji])
	severed.clear()
	for n in bodies:
		for c in (bodies[n] as Node).get_children(): if c.is_in_group("slice_cap"): c.queue_free()
	if Net.online() and Net.is_server: _severed_down.rpc([])

@rpc("any_peer", "reliable")
func _sever_up(child: String) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "hit") or not PARTS.has(child) or NO_SLICE.has(child): return
	var head := Net._remote_head(who)                                # plausible: the cutter is near it (a thrown axe reaches a few m)
	if not head.is_finite() or head.distance_to((bodies[child] as Node3D).global_position) > SEVER_REACH_M: return
	if not severed.has(child): _sever_local(child)
	_severed_down.rpc(severed.keys())

@rpc("authority", "reliable")
func _severed_down(list: Array) -> void:
	if list.is_empty():
		if not severed.is_empty(): _reattach()
		return
	for c in list: if c is String and PARTS.has(c): _sever_local(c)
