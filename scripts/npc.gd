extends CharacterBody3D
## THE NPC BASE (Deploy 9D step 1, npc9d-1126). Spec: IRIS profiles/vr_temple/specs/npc_research_2026-11-26.md §5.00 / §5.1 / §5.4.
## ONE brain + body; every NPC is a row of NPCS (stats + traits + DISPOSITION = data — Zeke: "build the base once, then reskin").
## DISPOSITIONS (Zeke 11-26 20:2x/20:3x, decided):
##   ally      — on your side; NO damage between it and players (damage.gd refuses both ways)
##   pacifist  — never fights; hit ⇒ SCARED: runs away from whoever hit it for SCARED_S
##   neutral   — ignores you; hurt it ⇒ HOSTILE to you and it STAYS hostile until it kills you or you kill it (it respawns neutral)
##   aggressor — hostile to any player it becomes AWARE of (the alert meter, below), after a GRACE_S beat
## SERVER-AUTHORITATIVE like ragdoll.gd: the server (offline: me) runs the brain and the kinematic capsule and streams the root +
## both hands + state at SEND_HZ; clients glide to it. Health lives in damage.gd under the key "n<id>" (its own hp/cooldowns/sync).
## Its hits on players go through damage.gd too (kind "npc", server-only). NPCs are NOT players: their own group "npc", never in
## Net.names — nothing that iterates players sees them.
## Body: a kinematic upright capsule + two hand bodies (B&S's "animated" layer); the active ragdoll is step 2.
## Navigation (9HF-3): routes run on a NAVMESH baked where it stands round The Temple (stairs, ramps, ledges: B&S's baked NavMesh);
## off it, straight at the goal. The NAV_RINGS waypoint graph only picks where to stroll / flee to (_build_nav).
## (npc9d4) They live in THE TEMPLE (world.gd, Zeke 11-27 01:5x): wander between waypoints, look at whoever comes close, keep personal
## space (§5.4), footsteps + robot servos, voice barks (assets/sfx/npc, tools/npc_barks.py), chase anywhere, reload, head hits ×.
## IRIS_NO_NPC=1 leaves every NPC out (A/B).

## (hf9combat, 9HF-4) "material" = THE one body tag: "flesh" (a bio-humanoid) | "metal" (a machine). Hits read it (damage.gd
## material_of): flesh bruises + bleeds, metal sparks + dents; sounds pick by it (impacts / blade_sfx / firearms read the meta).
const NPCS := {   ## [tune] all numbers. skin = an avatar-room avatar id (AvatarBodyList) — worn alive AND as the ragdoll (9HF-1)
	"spar": {"name": "Spar", "disposition": "neutral", "hp": 30.0, "walk": 1.8, "run": 3.6, "reach": 1.1, "hit": 2.0,
		"windup": 0.5, "gap": 2.0, "radius": 0.3, "height": 1.75, "traits": ["competitive", "polite"], "material": "metal", "aim": 0.5,
		"skin": "ai_civilian_female"},                          # (9HF-1) the machine NPC = the AI avatar (avatar room id)
	"master": {"name": "Master", "disposition": "neutral", "hp": 20.0, "walk": 1.4, "run": 3.0, "reach": 1.0, "hit": 1.5,
		"windup": 0.6, "gap": 2.5, "radius": 0.3, "height": 1.75, "traits": ["calm", "teacher"], "material": "flesh", "aim": 1.2,
		"skin": "police_officer"}}                              # (9HF-1) the human NPC = the LUMEN police avatar
const DISPOSITIONS := ["ally", "pacifist", "neutral", "aggressor"]
const Melee = preload("res://scripts/melee.gd")   # (npc9d2) a held melee weapon hits with the B&S model
const STATES := ["idle", "aware", "hostile", "scared", "dead", "weapon", "down"]
# ── perception (§5.1) ──
const FOCUS_DEG := 50.0         ## [tune] ×1 inside ±50°
const PERIPH_DEG := 85.0        ## [tune] falls linearly to ×0.2 at ±85°, blind beyond
const UP_DEG := 50.0            ## [tune] vertical +50° / −70°
const DOWN_DEG := 70.0
const EGG_M := 1.0              ## [tune] anything this close is felt, any angle, no ray (BONELAB's presence sphere)
const ACQUIRE_M := 20.0         ## [tune] start filling within 20 m …
const KEEP_M := 30.0            ## … keep an AWARE target to 30 m
const FILL := 10.0              ## [tune] meter per s at gain 1
const AWARE := 5.0
const METER_CAP := 15.0
const DECAY := 1.0              ## per s, once unseen for DECAY_AFTER
const DECAY_AFTER := 1.0
const GRACE_S := 1.0            ## [tune] AWARE → hostile (aggressor only, Far Cry 6)
const LOS_R := 0.1              ## sphere-cast radius
const FORGET_S := 20.0          ## an aggressor forgets an unseen target (B&S 20 s); a hurt neutral never does
const CHECK_S := 10.0           ## unseen this long ⇒ go and look where the target IS (TLOU 10 s)
## hearing: [loudness, radius m]; heard ⇒ the meter of the nearest player to the sound gains HEAR_K × L (≥ 0.25 counts, B&S)
const HEAR := {"gunshot": [1.0, 60.0], "blast": [1.0, 30.0], "fireball": [0.6, 30.0], "impact": [1.0, 15.0], "land": [0.3, 8.0], "step": [0.0, 0.0]}
const HEAR_K := 6.66
const SUPPRESSED := 0.35        ## a suppressed gunshot's radius ×
const WALL := 0.3               ## a wall between ⇒ loudness ×0.3 (B&S blocks fully; we leak a little)
# ── weapons (npc9d2; spec §5.3): a hostile NPC fetches the nearest unheld floor gun / melee prop and uses it ──
const WEAPON_M := 8.0           ## looks for a weapon this close (Zeke 22:2x)
const TAKE_M := 0.8             ## its hand reaches the grip from here (horizontal)
const FETCH_S := 3.0            ## (npc9dfin) a fetch no 0.1 m closer in this long gives up: that weapon is skipped SKIP_S, fists meanwhile
const SKIP_S := 10.0
const SHOOT_M := 15.0           ## stops and shoots within this, with line of sight (no firing on the move: HL:A)
const SIGMA0 := 6.0             ## [tune] aim error σ(t) = σ_min + (σ0 − σ_min)·e^(−t/τ), t = time on target (Halo 3 blend)
const AIM_TAU := 1.5
const SIGMA_MIN := 1.2          ## [tune] a trained human (civilian 3.0, military 0.8, AI-military 0.5) — per NPC: NPCS[].aim (Zeke 01:5x: the AI aims better)
const HIT_GAP_S := 0.5          ## hit token: ≥ 0.5 s between hit-capable shots on one target across ALL NPCs (×0.5 under 5 m)
const SWING_S := 0.12           ## a melee weapon's strike arc (raised → forward, 108°), after the windup
const LEVER_M := 0.65           ## (npc9d4; fix9d1: not ARM_M — that name means a projectile arm zone to water7a_unit G2) the shoulder → grip lever the arc swings on (+ the weapon's tip): a real blow, not a wrist flick
const RELOAD_S := 2.2           ## (npc9d4) empty ⇒ a mag swap in place (§5.3 [BL] ~2.2 s); infinite ammo (Zeke 01:5x), the gun is never dropped
## (npc9d4) head hits on a STANDING NPC (Zeke 01:5x): × per damage kind — blades/bullets B&S head row ×3 (melee.gd PART), blunt ×2, fists ×1.5
const HEAD_X := {"slash": 3.0, "pierce": 3.0, "bullet": 3.0, "melee": 2.0, "blunt": 2.0, "punch": 1.5}
const HEAD_M := 0.3             ## the top 0.3 m of the capsule is the head
## (npc9d4) ripping its weapon out (Zeke: "yes but NOT easy", B&S-like): a grab on it starts a TUG; it comes out only to a hard yank of
## the gripping hand (≥ YANK_M away within YANK_S) or to both hands on it pulling TWO_PULL_M within TUG_S
const YANK_M := 0.45
const YANK_S := 0.35
const TWO_PULL_M := 0.2
const TUG_S := 1.5
const TUG_NEAR := 0.3           ## a palm this close to the weapon counts as "on it"
const TUG_GRAB_M := 1.0         ## (npc9dyank) no contest unless the grabbing palm is this close (the grab RPC comes before any reach check)
static var _tokens := {}        ## target key -> Time s the next hit-capable shot may fire
# ── body / brain ──
const SCARED_S := 8.0           ## [tune] a pacifist runs this long after its last hit
const RESPAWN_S := 10.0         ## [tune] dead → back on its spot, neutral again
const TURN := 6.0               ## rad/s
const GRAVITY := 9.8
const SEND_HZ := 20.0
const STUCK_S := 0.5            ## < 0.01 m moved in 0.5 s ⇒ re-path (B&S)
const NAV_R := 60.0             ## (9HF-3) the navmesh covers The Temple ±60 m (outer ring 46 m + the Armory); a chase beyond it goes straight
const NAV_HITS := 65536          ## the box query's result cap (the real temple box: 10490 shape hits)
const NAV_CLIMB := 0.3          ## (9HF-3) a route climbs ≤ 0.3 m a step: under the body's StepUp 0.42, so a route never asks for a step it can't take
                                ## (at 0.4 Recast let it onto a flight from the SIDE, by a 0.51 m step)
# ── (npc9d4) THE TEMPLE: home spots + the wander graph (parent-local: world.gd's temple is centred on the dais at the origin) ──
const SPOTS := {"spar": TempleSite.AT + Vector3(-6.0, 0, 2.0), "master": TempleSite.AT + Vector3(6.0, 0, 2.0)}   ## either side of the dais, 7 m from the spawn (world: the temple moved, tmove9d)
const NAV_RINGS := [[7.0, 8, 0.0], [13.0, 12, 15.0], [19.0, 12, 0.0], [25.0, 20, 9.0], [32.0, 26, 0.0], [39.0, 32, 0.0], [46.0, 36, 5.0]]   ## [radius, points, offset°] rings round the dais (columns at r 28)
const WANDER_R := 20.0          ## (fix9d_npc) it strolls / flees on the inner rings only; the outer ones are for a CHASE round the Armory and out of the ring (mp/npcweapmp C1)
const NAV_AVOID := [TempleSite.AT + Vector3(0, 0, 9.0), 4.5]   ## never a waypoint within 4.5 m of the player spawn (world.gd SPAWN): suites work there
const NAV_LINK_M := 8.5         ## waypoints this close are joined when a capsule passes between them
const STROLL := 0.6             ## wandering = walk × 0.6 (~1 m/s)
const PAUSE_S := [3.0, 8.0]     ## [tune] a stop at each waypoint (§5.4 idle life: a look around every 5–10 s)
const LOOK_M := 4.0             ## a NEUTRAL turns to look at a player this close (social zone 3.7 m, Hall); beyond it keeps wandering
const SPACE_M := 0.9            ## §5.4: never steps inside 0.9 m of a player on its own
const CROWD_M := 0.6            ## §5.4: a player < 0.6 m for > 1.5 s ⇒ it steps back 0.3 m once
const CROWD_S := 1.5
# ── (npc9d4) sound: footsteps (the floor's surface, materials.gd) + the AI's servos; barks with cooldowns (§5.4 Voice) ──
const STRIDE_M := 0.75
const BARK_CD := {"greet": 60.0, "hurt": 1.5, "angry": 4.0, "taunt": 8.0, "scared": 4.0, "death": 0.0}   ## greet: per player
const TAUNT_S := [7.0, 14.0]    ## a taunt every 7–14 s while it fights you in sight
const GREET_M := 3.0            ## §5.4: AWARE + within 3 m + facing it ≥ 1 s ⇒ greet
const Mats := preload("res://scripts/materials.gd")

var id := ""
var key := ""                   ## damage.gd key "n<id>"
var stats := {}
var disposition := ""           ## live (a test may set it); base_disposition comes back on respawn
var base_disposition := ""
var state := "idle"
var target := ""                ## the player key it is hostile to / scared of / looking at
var grudge := false             ## a HURT neutral: stays hostile until a death
var meter := {}                 ## player key -> alert 0..METER_CAP
var seen_t := {}                ## player key -> _t last seen
var lkp := {}                   ## player key -> last known position
var aware_t := {}               ## player key -> _t it crossed AWARE
var home := Vector3.ZERO        ## world spot
var hands: Array = []           ## [L, R] AnimatableBody3D
var log_: Array = []            ## (tests) [t, event, detail]
var _t := 0.0
var _think := 0.0
var _scared_until := 0.0
var _dead_until := 0.0
var _strike_at := -1.0          ## _t its windup ends (−1 = not striking)
var _next_strike := 0.0
var _send := 0.0
var _path: PackedVector3Array = []
var _stuck_p := Vector3.ZERO
var _stuck_t := 0.0
var _astar := AStar3D.new()
var _gym: Node3D = null
var _net_xf := Transform3D()
var _net_hands := [Vector3.ZERO, Vector3.ZERO]
var _has_net := false
var _last_think := 0.0
var _face_to = null             ## a point to turn to (a noise)
var weapon: Node = null         ## the prop in my R hand (Props.server_hold), null = fists
var _want: Node = null          ## the weapon I'm walking to
var _fetch := [INF, 0.0]        ## [closest so far, when]
var _skip := {}                 ## prop_id → until (a fetch that stalled)
var _wgl := Transform3D()       ## its grip in its own frame
var _tip := Vector3.ZERO        ## melee: grip → farthest damager point, in its frame
var _los := false               ## the target is in sight (brain cycle)
var _aim_t := 0.0               ## time on target (σ(t))
var _next_shot := 0.0
var _burst := 0
var _bursts := 0
var _shot_pt = null             ## the point the next shot is aimed at (fired the tick after: Props moves the gun with the hand)
var shots := []                 ## (tests) [kind first|hit|miss, point]
var _rng := RandomNumberGenerator.new()
## (npc9d3) the RAGDOLL layer: ragdoll.gd pinned to my pose (a sibling "NpcRag_<id>": same path everywhere). Grab it like the dummy;
## lifted ⇒ destabilized ⇒ "down" (a heap, my capsule off); still GETUP_S ⇒ back up where it lies, and a hurt neutral fights on.
var rag: Node3D = null
var wounds := 0                 ## (npc9d3, tests) wound marks (blood / bruise / dent) shown on me, on this peer (damage.gd _wound_at)
const GETUP_S := 1.5            ## [tune] the body still (< 3 cm) this long, ≥ DOWN_MIN_S after it fell ⇒ it gets up
const DOWN_MIN_S := 2.0
var _down_t := 0.0
var _still_p := Vector3.ZERO
var _still_t := 0.0
# (npc9d4)
var _nav_built := false
var _wander = null              ## the waypoint it strolls to (null = pausing)
var _wander_at := 0.0           ## _t the pause ends
var _crowd_t := 0.0
var _back = null                ## a step-back point (personal space)
var _face_t := 0.0              ## time the AWARE target has stood close + faced
var _greeted := {}              ## player key -> _t greeted
var _bark_t := {}               ## bark kind -> _t it may play again
var _taunt_at := 0.0
var _reload_at := -1.0          ## _t the mag swap ends (−1 = none)
var tug := {}                   ## a rip attempt on my weapon: {pid, t0, d0 (palm → weapon at the start), two}
var _stride := 0.0
var _last_p := Vector3.ZERO
var _steps := 0
var _vox: AudioStreamPlayer3D = null
var _body_sfx: AudioStreamPlayer3D = null
var sfx_log: Array = []         ## (tests) [kind, file] last 32 — every peer logs what it would play (headless plays nothing)

## put NPC `npc_id` on `spot` (parent-local) of `gym` — world.gd calls this for The Temple; server and clients build the same node path
static func spawn(gym: Node3D, npc_id: String, spot: Vector3 = SPOTS.get(npc_id, Vector3.ZERO)) -> Node:
	if OS.get_environment("IRIS_NO_NPC") == "1" or not NPCS.has(npc_id): return null
	var n := CharacterBody3D.new(); n.set_script(load("res://scripts/npc.gd")); n.name = "Npc_" + npc_id
	n.set("id", npc_id); n.position = spot
	gym.add_child(n)
	return n

func _ready() -> void:
	stats = NPCS[id]; key = "n" + id
	base_disposition = str(stats.disposition); disposition = base_disposition
	add_to_group("npc")
	process_physics_priority = -1                                    # (npc9d2) before Props: what I hold follows my hand the same tick
	set_meta("npc", key); set_meta("material", stats.material); set_meta("no_pierce", true)   # (9HF-4) a blade glances off the capsule: damage.gd _bs_hit judges it
	collision_layer = Layers.PROPS; collision_mask = Layers.WORLD   # hit by fists / bullets / props like the dummy; walks on the world
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new()
	cap.radius = float(stats.radius); cap.height = float(stats.height); cs.shape = cap; cs.position.y = cap.height * 0.5
	add_child(cs)
	for i in 2:
		var h := AnimatableBody3D.new(); h.sync_to_physics = false; h.name = "Hand" + ("L" if i == 0 else "R")
		h.collision_layer = Layers.PROPS; h.collision_mask = 0; h.set_meta("npc", key); h.set_meta("material", stats.material); h.set_meta("no_pierce", true)
		var hs := CollisionShape3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.06; hs.shape = sp; h.add_child(hs)
		h.position = _rest_hand(i); add_child(h); add_collision_exception_with(h); hands.append(h)
	home = global_position; _net_xf = global_transform
	_gym = get_parent() as Node3D
	_last_p = global_position; _wander_at = 4.0
	for i in 2:                                                       # (npc9d4) voice + body sounds ride the NPC
		var a := AudioStreamPlayer3D.new(); a.unit_size = 3.0 if i == 0 else 1.5; a.max_distance = 30.0 if i == 0 else 15.0
		a.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"; a.position.y = float(stats.height) - 0.15 if i == 0 else 0.1
		add_child(a)
		if i == 0: _vox = a
		else: _body_sfx = a
	if Net.damage: Net.damage.npcs[key] = self
	rag = Node3D.new(); rag.name = "NpcRag_" + id; rag.set_script(load("res://scripts/ragdoll.gd")); rag.set("npc", self)
	rag.transform = transform
	if _gym: _gym.add_child.call_deferred(rag)
	if SKINS: _build_look.call_deferred()                            # after the deferred add: the skin fits in the tree

func _exit_tree() -> void:
	drop_weapon()
	if is_instance_valid(rag): rag.queue_free()
	if Net.damage and Net.damage.npcs.get(key) == self: Net.damage.npcs.erase(key)

## (npc9d4, server, once the world stands) the wander graph: NAV_RINGS points (a blocked one or one by the spawn is dropped), joined
## where a capsule passes. Built where it stands, so whatever is placed in The Temple later is walked round, not into.
func _build_nav() -> void:
	_nav_built = true
	_bake_nav()
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new(); var cap := CapsuleShape3D.new(); cap.radius = float(stats.radius) + 0.1; cap.height = 1.5
	q.shape = cap; q.collision_mask = Layers.WORLD; q.exclude = [get_rid()] as Array[RID]
	var pts: Array = [home]
	for r in NAV_RINGS:
		for k in int(r[1]):
			var a := deg_to_rad(float(r[2]) + 360.0 * k / int(r[1]))
			var lp := TempleSite.AT + Vector3(float(r[0]) * sin(a), 0.0, float(r[0]) * cos(a))   # round the dais (world: parent = World)
			if lp.distance_to(NAV_AVOID[0]) < float(NAV_AVOID[1]): continue
			var gp: Vector3 = _gym.to_global(lp) if _gym else lp
			q.transform = Transform3D(Basis(), gp + Vector3(0, 1.0, 0)); q.motion = Vector3.ZERO
			if space.intersect_shape(q, 1).is_empty(): pts.append(gp)
	for i in pts.size(): _astar.add_point(i, pts[i])
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			var a: Vector3 = pts[i]; var b: Vector3 = pts[j]
			if a.distance_to(b) > NAV_LINK_M: continue
			q.transform = Transform3D(Basis(), a + Vector3(0, 1.0, 0)); q.motion = b - a
			if space.cast_motion(q)[0] >= 1.0: _astar.connect_points(i, j)

## (9HF-3) bake the walkable surface round The Temple from the static WORLD colliders, once per world: climb NAV_CLIMB
## so every staircase / ramp / dais is walkable and a ledge is not (Recast, the engine's NavigationServer3D)
func _bake_nav() -> void:
	if _gym == null or _gym.has_node("NpcNav"): return                  # one region per world (a node: freed with it), shared by every NPC
	var reg := NavigationRegion3D.new(); reg.name = "NpcNav"; reg.top_level = true; _gym.add_child(reg)
	var m := get_world_3d().navigation_map
	var nm := NavigationMesh.new(); nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Layers.WORLD; nm.cell_size = 0.15; nm.cell_height = 0.1; nm.edge_max_error = 1.0   # 0.25 cells put a stair's side portal 0.5 m up the flight
	nm.agent_radius = float(stats.radius); nm.agent_height = float(stats.height)
	nm.agent_max_climb = NAV_CLIMB; nm.agent_max_slope = 45.0
	nm.filter_baking_aabb = AABB(TempleSite.AT - Vector3(NAV_R, 5.0, NAV_R), Vector3(2.0 * NAV_R, 40.0, 2.0 * NAV_R))
	var src := NavigationMeshSourceGeometryData3D.new(); var t0 := Time.get_ticks_msec()
	var q := PhysicsShapeQueryParameters3D.new(); var bx := BoxShape3D.new(); bx.size = nm.filter_baking_aabb.size; q.shape = bx
	q.transform = Transform3D(Basis(), nm.filter_baking_aabb.get_center()); q.collision_mask = Layers.WORLD
	var hits := get_world_3d().direct_space_state.intersect_shape(q, NAV_HITS)   # one hit per SHAPE: 8192 missed 95 of the temple's 569 bodies
	if hits.size() >= NAV_HITS: push_warning("[npc] navmesh box query hit its %d cap: some bodies left out" % NAV_HITS)
	var found: Array = hits.map(func(h): return h.collider).filter(func(c): return c is StaticBody3D)
	for c in found: c.add_to_group(&"npc_nav_src")                      # parse ONLY the bodies in the box (real world 96 ms once; the whole tree, city and all: 755 ms)
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_EXPLICIT; nm.geometry_source_group_name = &"npc_nav_src"
	NavigationServer3D.parse_source_geometry_data(nm, src, get_tree().root)
	for c in found: c.remove_from_group(&"npc_nav_src")
	var t1 := Time.get_ticks_msec()
	NavigationServer3D.map_set_cell_size(m, nm.cell_size); NavigationServer3D.map_set_cell_height(m, nm.cell_height)
	NavigationServer3D.bake_from_source_geometry_data_async(nm, src, func() -> void: (func() -> void:   # the bake: a worker (real world 692 ms; blocking it was 1.4 s); straight meanwhile
		if not is_instance_valid(reg): return
		reg.navigation_mesh = nm
		print("[npc] navmesh: %d polys, parse %d ms (main) + bake %d ms (worker)" % [nm.get_polygon_count(), t1 - t0, Time.get_ticks_msec() - t1])).call_deferred())

func _rest_hand(i: int) -> Vector3: return Vector3(-0.22 if i == 0 else 0.22, 1.0, -0.12)

## (9HF-1, Zeke 11-28) the NPC WEARS an avatar-room skin (AvatarBody, like a remote player): alive it is driven from my eye + hands (its
## footstep planner walks it), down/dead its bones ride the ragdoll parts (_process). It hangs under the ragdoll node (that one stays
## visible while I'm down — _set_solid hides me); no name tag. Never on the server / headless (a body nobody sees: RemoteAvatar._draws).
static var SKINS := DisplayServer.get_name() != "headless"      ## (tests set it)
var skin: Node3D = null
const RAG_BONES := {"Hips": "pelvis", "Spine": "chest", "Chest": "chest", "UpperChest": "chest", "Neck": "chest", "Head": "head",
	"LeftUpperArm": "arm_l", "LeftLowerArm": "fore_l", "LeftHand": "fore_l", "RightUpperArm": "arm_r", "RightLowerArm": "fore_r",
	"RightHand": "fore_r", "LeftUpperLeg": "thigh_l", "LeftLowerLeg": "shin_l", "LeftFoot": "shin_l", "RightUpperLeg": "thigh_r",
	"RightLowerLeg": "shin_r", "RightFoot": "shin_r"}
const EYE_FWD := 0.10            ## (9HF-2) the skin's eyes this far in front of eye() (the dummy skull's centre, r 0.11) ⇒ drawn face ≈ its front (C5: 9 cm left the police face 3.7 cm off)
var _rag_off := {}              ## bone → [part, part⁻¹ · bone (world) at the moment it fell]

func _build_look() -> void:
	skin = Node3D.new(); skin.set_script(load("res://scripts/avatar_body.gd")); skin.name = "Skin"; skin.top_level = true
	rag.add_child(skin)
	if not skin.setup(str(stats.get("skin", "")), float(stats.height)):
		skin.queue_free(); skin = null; return
	for n in rag.bodies: (rag.bodies[n] as Node3D).visible = false          # the dummy parts stay the invisible physics under the skin
	HandSkin.coarse(self)                                                   # (9HF-2) hands meet the body under the skin, not my 0.3 m capsule
	var ph = skin.get("physique")
	if ph: for n in ph.segs: (ph.segs[n].body as CollisionObject3D).collision_layer = 0   # hands meet MY colliders (parts / hands), once

func _process(delta: float) -> void:
	if skin == null or not skin.ready_ok: return
	var sk: Skeleton3D = skin.skel
	var down: bool = is_instance_valid(rag) and not rag.mounted
	if down != not _rag_off.is_empty():                                       # the moment it falls / gets up
		for m in sk.get_children(): if m is SkeletonModifier3D: (m as SkeletonModifier3D).active = not down
		_rag_off.clear()
		if not down: sk.reset_bone_poses()                                  # up again: no slumped spine left from the ragdoll ride
		else:
			for bn in RAG_BONES:
				var b := sk.find_bone(bn)
				if b >= 0: _rag_off[b] = [rag.bodies[RAG_BONES[bn]], (rag.bodies[RAG_BONES[bn]] as Node3D).global_transform.affine_inverse() * sk.global_transform * sk.get_bone_global_pose(b)]
	if down:
		var inv := sk.global_transform.affine_inverse()
		for b in sk.get_bone_count():                                          # parents first (glTF order): children keep their own pose
			if _rag_off.has(b): sk.set_bone_global_pose(b, inv * (_rag_off[b][0] as Node3D).global_transform * (_rag_off[b][1] as Transform3D))
		return
	var f := fwd(); f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var head := Transform3D(Basis.looking_at(f), eye() + f * EYE_FWD)
	skin.drive(head, (hands[0] as Node3D).global_transform, (hands[1] as Node3D).global_transform, global_position.y, delta)

# ───────────────────────── pure rules (npc_unit) ─────────────────────────
## the field-of-view rate for a target at `to` (from the eye) with the NPC facing `fwd` (horizontal): 1 in focus → 0.2 at the edge → 0
static func view_gain(fwd: Vector3, to: Vector3) -> float:
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length() < 1e-4: return 1.0
	var h := rad_to_deg(Vector3(fwd.x, 0.0, fwd.z).normalized().angle_to(flat.normalized()))
	var v := rad_to_deg(atan2(to.y, flat.length()))
	if v > UP_DEG or v < -DOWN_DEG or h > PERIPH_DEG: return 0.0
	if h <= FOCUS_DEG: return 1.0
	return lerpf(1.0, 0.2, (h - FOCUS_DEG) / (PERIPH_DEG - FOCUS_DEG))

## distance rate: ×1 at the eye → ×0.2 at ACQUIRE_M (linear: it meets the spec's fill table — 0.5 s close, 1–2 s mid, ≥ 5 s at the
## edge at 20 m; B&S's (d/30)² curve is too flat for those), 0 beyond (KEEP_M once AWARE)
static func dist_gain(d: float, aware: bool) -> float:
	if d > (KEEP_M if aware else ACQUIRE_M): return 0.0
	return lerpf(1.0, 0.2, clampf(d / ACQUIRE_M, 0.0, 1.0))

## the meter gain for a target `to` from the eye: the egg, else cone × distance (× line of sight, the caller's)
static func sight_gain(fwd: Vector3, to: Vector3, aware: bool) -> float:
	if to.length() <= EGG_M: return 1.0
	return view_gain(fwd, to) * dist_gain(to.length(), aware)

static func meter_step(m: float, gain: float, dt: float, unseen_s: float) -> float:
	if gain > 0.0: return minf(METER_CAP, m + FILL * gain * dt)
	return maxf(0.0, m - DECAY * dt) if unseen_s >= DECAY_AFTER else m

## what a noise is worth at distance d (0 = not heard): loudness, ×WALL through a wall, ×SUPPRESSED radius, ≥ 0.25 counts
static func hear_gain(kind: String, d: float, walled: bool, suppressed := false) -> float:
	var h: Array = HEAR.get(kind, [0.0, 0.0])
	var r: float = float(h[1]) * (SUPPRESSED if suppressed else 1.0)
	if d > r: return 0.0
	var g: float = float(h[0]) * (WALL if walled else 1.0)
	return g if g >= 0.25 else 0.0

## the DISPOSITION state machine: what it does when HURT by a player / when it becomes AWARE of one ("" = no change)
static func on_hurt(disp: String) -> String:
	return {"pacifist": "scared", "neutral": "hostile", "aggressor": "hostile"}.get(disp, "")
static func on_aware(disp: String) -> String:
	return "hostile" if disp == "aggressor" else "aware"

## the time between brain cycles: 0.1 s close / in a fight → 0.5 s at 20 m, 2 s with nobody within KEEP_M (B&S distance cycle)
static func think_dt(nearest: float, fighting: bool) -> float:
	if fighting: return 0.1
	if nearest > KEEP_M: return 2.0
	return lerpf(0.1, 0.5, clampf((nearest - 2.0) / 18.0, 0.0, 1.0))

## σ(t) in degrees (§5.3)
static func aim_sigma(t_on: float, s_min := SIGMA_MIN) -> float: return s_min + (SIGMA0 - s_min) * exp(-t_on / AIM_TAU)

## `dir` turned by a random error of spread σ (deg) about a random perpendicular axis
static func aim_error(dir: Vector3, sigma_deg: float, rng: RandomNumberGenerator) -> Vector3:
	var side := dir.cross(Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.RIGHT).normalized()
	return dir.rotated(side.rotated(dir.normalized(), rng.randf() * TAU), deg_to_rad(rng.randfn(0.0, sigma_deg)))

## may an NPC take a HIT-capable shot at `who` now (and take the token)? d = distance
static func hit_token(who: String, d: float, now: float) -> bool:
	if now < float(_tokens.get(who, -INF)): return false
	_tokens[who] = now + HIT_GAP_S * (0.5 if d < 5.0 else 1.0)
	return true

## an unheld floor weapon NPCs can use: a self-loading gun with rounds, or a melee prop
static func usable_weapon(p: Node) -> bool:
	if not is_instance_valid(p) or p.owner_peer != 1 or p.get("docked") == true or p.get("fixed") == true or p.get_meta("broken", false): return false
	if p.is_picked_up() or p.get("desktop_held") == true or Props.holders.has(p.prop_id) or Props.npc_held.has(p.prop_id): return false
	if p.has_meta("firearm"): return not p.mech.is_manual() and p.mech.charge_s() <= 0.0 and p.mech.rounds_total() > 0
	return p.has_meta("melee")

# ───────────────────────── server brain ─────────────────────────
func _sim() -> bool: return not Net.online() or Net.is_server

## every player the server knows: key -> {head, chest, l, r} (world)
func _players() -> Dictionary:
	var out := {}
	var dg = Net.damage
	if Net.online():
		for pid in Net.names:
			var h: Vector3 = Net._remote_head(pid)
			if h.is_finite(): out["p%d" % pid] = {"head": h}
	elif Net.world and Net.world.player and Net.world.player.has_method("get_pose"):
		var ps: Dictionary = Net.world.player.get_pose()
		out["p1"] = {"head": (ps.head as Transform3D).origin, "l": (ps.left as Transform3D).origin, "r": (ps.right as Transform3D).origin}
	if dg: for k in dg.test_targets: out[k] = {"head": dg.test_targets[k]}
	for k in out.keys(): if dg and dg.downed.has(k): out.erase(k)
	return out

func eye() -> Vector3: return global_position + Vector3(0, float(stats.height) - 0.1, 0)
func fwd() -> Vector3: return -global_transform.basis.z

## the first of the target's parts a 0.1 m sphere cast reaches (head → chest → R palm → L palm), −1 = hidden
func los_part(p: Dictionary) -> int:
	var space := get_world_3d().direct_space_state
	var parts := [p.head, (p.head as Vector3) - Vector3(0, 0.45, 0), p.get("r", null), p.get("l", null)]
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = LOS_R; q.shape = sp
	q.collision_mask = Layers.WORLD | Layers.PROPS
	var ex: Array[RID] = own_rids()
	if is_instance_valid(weapon):                                       # (npc9d2) not blinded by its own weapon (+ its part bodies)
		for c in [weapon] + weapon.find_children("*", "CollisionObject3D", true, false): ex.append((c as CollisionObject3D).get_rid())
	q.exclude = ex
	var from := eye()
	for i in parts.size():
		if not (parts[i] is Vector3): continue
		q.transform = Transform3D(Basis(), from); q.motion = (parts[i] as Vector3) - from
		if space.cast_motion(q)[0] >= 0.98: return i     # (the last 2 % = the target's own skin)
	return -1

## my capsule + hands + ragdoll parts (never in my own line of sight / my own bullets' way)
func own_rids() -> Array[RID]:
	var ex: Array[RID] = [get_rid(), (hands[0] as CollisionObject3D).get_rid(), (hands[1] as CollisionObject3D).get_rid()]
	if is_instance_valid(rag): for b in rag.bodies.values(): ex.append((b as CollisionObject3D).get_rid())
	return ex

func _note(ev: String, detail := "") -> void:
	log_.append([snappedf(_t, 0.01), ev, detail]); if log_.size() > 40: log_.pop_front()

func set_state(s: String, who := "") -> void:
	if s == state and who == target: return
	state = s; target = who; _path = []; _strike_at = -1.0; _face_to = null
	_note(s, who)

## damage.gd (server): a player (or another source) hurt me
func hurt(by_key: String) -> void:
	if state == "dead": return
	meter[by_key] = METER_CAP; seen_t[by_key] = _t     # touched / hit = instant awareness of the hitter
	var s := on_hurt(disposition)
	bark("angry" if s == "hostile" and not state in ["hostile", "weapon", "down"] else ("scared" if s == "scared" and state != "scared" else "hurt"))
	if s == "": return
	if s == "scared": _scared_until = _t + SCARED_S
	if disposition == "neutral": grudge = true
	_aim_t = 0.0                                                         # (§5.3) hit ⇒ the aim blend starts over
	if state == "down": target = by_key; return                          # (npc9d3) on the floor: it remembers who, and gets up to it
	if s == "hostile" and state in ["hostile", "weapon"] and target != "" and (target == by_key or grudge): return   # keeps its first enemy
	set_state(s, by_key)

## damage.gd (server): 0 HP
func die() -> void:
	set_state("dead"); _dead_until = _t + RESPAWN_S; grudge = false
	bark("death")
	drop_weapon()
	_set_solid(false)
	if is_instance_valid(rag): rag.knock_by_damage()                 # (npc9d3) it drops as a ragdoll

## (npc9d3) ragdoll.gd: destabilized (lifted / knocked) — on the server it falls down; everyone else hears it in the pose stream
func knocked() -> void:
	if not _sim() or state in ["dead", "down"]: return
	drop_weapon(); _strike_at = -1.0
	set_state("down", target); _down_t = _t; _still_t = 0.0; _set_solid(false)

func _down_step(delta: float) -> void:
	var pel: Vector3 = rag.bodies.pelvis.global_position if rag._sim or not rag._targets.has("pelvis") else (rag._targets.pelvis as Transform3D).origin
	global_position = Vector3(pel.x, pel.y - 0.98, pel.z)              # the capsule rides the body (hits + get-up are measured here)
	_still_t = _still_t + delta if pel.distance_to(_still_p) < 0.03 else 0.0
	if _still_t == 0.0: _still_p = pel
	if _still_t < GETUP_S or _t - _down_t < DOWN_MIN_S: return
	var q := PhysicsRayQueryParameters3D.create(pel + Vector3(0, 0.5, 0), pel - Vector3(0, 2.0, 0), Layers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty(): global_position.y = (hit.position as Vector3).y
	_set_solid(true); velocity = Vector3.ZERO
	rag.global_transform = global_transform; rag.stand_up()
	_note("getup", target)
	set_state("hostile" if grudge and target != "" else ("scared" if _t < _scared_until else "idle"), target)

func _respawn() -> void:
	disposition = base_disposition; grudge = false; meter.clear(); seen_t.clear(); lkp.clear(); aware_t.clear()
	global_position = home; velocity = Vector3.ZERO; _set_solid(true); _wander = null; _wander_at = _t + PAUSE_S[0]; _back = null
	if is_instance_valid(rag): rag.global_transform = global_transform; rag.stand_up()
	clean()
	if Net.damage: Net.damage.refill(key)
	set_state("idle")

## (npc9d3; hf9combat: on EVERY peer — clients used to keep the marks forever) respawned clean (B&S: the potion)
func clean() -> void:
	for sp in find_children("BloodSplat*", "", true, false) + (rag.find_children("BloodSplat*", "", true, false) if rag else []): sp.visible = false
	if Net.damage: Net.damage.stop_bleeding(key)

func _set_solid(on: bool) -> void:
	for n in [self] + hands: (n as CollisionObject3D).collision_layer = Layers.PROPS if on else 0
	visible = on

## a noise at `at` (gunshots, blasts …): the player nearest the sound gets the meter; the NPC looks there
static func noise(tree: SceneTree, kind: String, at: Vector3, suppressed := false) -> void:
	for n in tree.get_nodes_in_group("npc"): n.hear(kind, at, suppressed)

func hear(kind: String, at: Vector3, suppressed := false) -> void:
	if not _sim() or state == "dead": return
	var e := eye()
	var walled := not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, e, Layers.WORLD, [get_rid()] as Array[RID])).is_empty()
	var g := hear_gain(kind, at.distance_to(e), walled, suppressed)
	if g <= 0.0: return
	var best := ""; var bd := 4.0
	var ps := _players()
	for k in ps: if (ps[k].head as Vector3).distance_to(at) < bd: bd = (ps[k].head as Vector3).distance_to(at); best = k
	_note("heard", kind)
	if best != "": meter[best] = minf(METER_CAP, float(meter.get(best, 0.0)) + HEAR_K * g); lkp[best] = at
	if state == "idle": _face_to = at

func _physics_process(delta: float) -> void:
	_t += delta
	_step_sounds()
	if not _sim():
		if _has_net:
			var k := 1.0 - exp(-15.0 * delta)
			global_transform = global_transform.interpolate_with(_net_xf, k)
			for i in 2: (hands[i] as Node3D).position = (hands[i] as Node3D).position.lerp(_net_hands[i], k)
		return
	if state == "dead":
		if _t >= _dead_until: _respawn()
		_send_step(delta); return
	if state == "down": _down_step(delta); _send_step(delta); return
	_think -= delta
	if _think <= 0.0: _think = _brain(delta)
	_move(delta)
	_tug_step()
	if _gun(): _gun_step(delta)
	else: _strike_step()
	_send_step(delta)

## one brain cycle: perception → disposition → returns the time to the next cycle
func _brain(_d: float) -> float:
	var dt := clampf(_t - _last_think, 0.05, 2.0); _last_think = _t
	var ps := _players(); var near := INF
	var e := eye(); var f := fwd()
	for k in ps:
		var to: Vector3 = (ps[k].head as Vector3) - e
		near = minf(near, to.length())
		var aware: bool = float(meter.get(k, 0.0)) >= AWARE
		var g := sight_gain(f, to, aware)
		if g > 0.0 and to.length() > EGG_M and los_part(ps[k]) < 0: g = 0.0
		if g > 0.0: seen_t[k] = _t; lkp[k] = ps[k].head
		meter[k] = meter_step(float(meter.get(k, 0.0)), g, dt, _t - float(seen_t.get(k, -INF)))
		if float(meter[k]) >= AWARE and not aware_t.has(k): aware_t[k] = _t; _note("aware", k)
		elif float(meter[k]) < AWARE: aware_t.erase(k)
	for k in meter.keys(): if not ps.has(k): meter.erase(k); aware_t.erase(k)   # left / downed
	_los = ps.has(target) and los_part(ps[target]) >= 0
	if state == "hostile" and weapon == null:
		var w := _find_weapon()
		if w: _want = w; _fetch = [INF, _t]; set_state("weapon", target); _note("fetch", str(w.prop_id))
	if state == "weapon" and not (usable_weapon(_want) and _want.global_position.distance_to(global_position) < WEAPON_M + 2.0): set_state("hostile", target)
	match state:
		"hostile", "weapon":
			if not ps.has(target):                                   # it killed you (downed) or you left ⇒ calm again
				_note("calm", "target gone"); grudge = false; set_state("idle")
			elif not grudge and _t - float(seen_t.get(target, -INF)) > FORGET_S: set_state("idle")
			elif _los and _t >= _taunt_at:
				_taunt_at = _t + _rng.randf_range(TAUNT_S[0], TAUNT_S[1])
				if _bark_t.has("angry"): bark("taunt")                    # (never the opening line: that's "angry")
		"scared":
			if _t >= _scared_until: set_state("idle")
		_:
			var best := ""; var bm := 0.0
			for k in aware_t: if float(meter[k]) > bm: bm = float(meter[k]); best = k
			if best != "":
				var s := on_aware(disposition)
				if s == "hostile" and _t - float(aware_t[best]) < GRACE_S: s = "aware"
				if s == "aware" and ((ps[best].head as Vector3) - e).length() > LOOK_M + 1.5: s = "idle"   # (npc9d4) far: it keeps wandering
				if s != state or best != target: set_state(s, best)
			elif state == "aware": set_state("idle")
			if state == "aware": _greet_step(dt, ps)
	return think_dt(near, state in ["hostile", "weapon", "scared"])

## (npc9d4) §5.4: AWARE + within GREET_M + facing it ≥ 1 s ⇒ greet, once per 60 s per player
func _greet_step(dt: float, ps: Dictionary) -> void:
	if not ps.has(target): return
	var to: Vector3 = (ps[target].head as Vector3) - eye()
	var flat := Vector3(to.x, 0, to.z)
	_face_t = _face_t + dt if flat.length() <= GREET_M and rad_to_deg(fwd().angle_to(flat.normalized())) <= 30.0 else 0.0
	if _face_t >= 1.0 and _t >= float(_greeted.get(target, -INF)):
		_greeted[target] = _t + float(BARK_CD.greet); _face_t = 0.0
		bark("greet", true)

# ───────────────────────── body ─────────────────────────
func _move(delta: float) -> void:
	if not _nav_built: _build_nav()
	var ps := _players()
	var goal = null; var speed := float(stats.walk); var look = _face_to
	match state:
		"hostile":
			var tp: Vector3 = (ps[target].head as Vector3) if ps.has(target) else home
			var at: Vector3 = lkp.get(target, tp) if _t - float(seen_t.get(target, -INF)) < CHECK_S else tp   # unseen 10 s ⇒ go and check where it IS
			look = at; speed = float(stats.run)
			var flat := Vector3(at.x - global_position.x, 0.0, at.z - global_position.z)
			if _gun():                                                         # (npc9d4) no leash: it chases you anywhere (Zeke 01:5x)
				if flat.length() > SHOOT_M or not _los: goal = at; speed = float(stats.walk)   # closes in at a walk, shoots from a stop
			elif flat.length() > _reach() * 0.8: goal = at
			if not _gun() and flat.length() <= _reach() + float(stats.radius) and _strike_at < 0.0 and _t >= _next_strike \
					and rad_to_deg(fwd().angle_to(flat.normalized())) <= 45.0:
				_strike_at = _t + float(stats.windup); _note("windup", target)
		"weapon":
			goal = _want.global_position if is_instance_valid(_want) else home; speed = float(stats.run)
			var dw := Vector2(goal.x - global_position.x, goal.z - global_position.z).length()
			if dw < TAKE_M: _take(_want); set_state("hostile", target)
			elif dw < _fetch[0] - 0.1: _fetch = [dw, _t]
			elif _t - _fetch[1] > FETCH_S and is_instance_valid(_want):   # blocked short of it (a bench, a dummy base): fists, not a statue
				_skip[_want.prop_id] = _t + SKIP_S; _note("giveup", str(_want.prop_id)); _want = null; set_state("hostile", target)
		"scared":
			var th: Vector3 = (ps[target].head as Vector3) if ps.has(target) else global_position
			goal = _flee_point(th); speed = float(stats.run); look = null
		"aware", "idle":                                                   # (npc9d4) look at who's close; else stroll the waypoints
			if state == "aware": look = (ps[target].head as Vector3) if ps.has(target) else null
			elif _wander is Vector3: goal = _wander; speed = float(stats.walk) * STROLL
			elif _t >= _wander_at: _wander = _pick_wander()
			if _wander is Vector3 and Vector2(_wander.x - global_position.x, _wander.z - global_position.z).length() < 0.5:
				_wander = null; _wander_at = _t + _rng.randf_range(PAUSE_S[0], PAUSE_S[1])
			var crowd = _crowd(ps, delta)
			if crowd is Vector3: goal = crowd; speed = float(stats.walk) * STROLL
	var v := Vector3.ZERO
	if goal is Vector3:
		var wp := _next_point(goal as Vector3)
		var d := Vector3(wp.x - global_position.x, 0.0, wp.z - global_position.z)
		if d.length() > 0.08: v = d.normalized() * speed
		if look == null and _back == null: look = wp
	if not state in ["hostile", "weapon", "scared"] and _back == null and _intrudes(ps, v): v = Vector3.ZERO   # (npc9d4) §5.4 never inside 0.9 m — on its own (npc9dmp: a FETCH is a fight, not a stroll)
	if v != Vector3.ZERO and Net.powers and Net.powers.glue and Net.powers.glue.holds(self): v = Vector3.ZERO   # (9HF-19) webbed in place
	walk(v, delta)                                   # (9HF-3) the step-up walk; a glued NPC passes v = 0
	if look is Vector3:
		var to := Vector3((look as Vector3).x - global_position.x, 0.0, (look as Vector3).z - global_position.z)
		if to.length() > 0.05:
			var want := atan2(-to.x, -to.z)
			global_rotation = Vector3(0.0, rotate_toward(global_rotation.y, want, TURN * delta), 0.0)
	if v.length() > 0.1:                                                      # stuck ⇒ re-path
		_stuck_t += delta
		if _stuck_t >= STUCK_S:
			if global_position.distance_to(_stuck_p) < 0.01:
				_path = []; _note("stuck")
			_stuck_t = 0.0; _stuck_p = global_position
	else: _stuck_t = 0.0; _stuck_p = global_position

## (npc9d4) a random waypoint that has a way there (not the one it stands on)
func _pick_wander():
	var ids := Array(_astar.get_point_ids()).filter(func(i): return _astar.get_point_connections(i).size() > 0 \
		and _astar.get_point_position(i).distance_to(global_position) > 2.0 and _inner(_astar.get_point_position(i)))
	if ids.is_empty(): _wander_at = _t + PAUSE_S[1]; return null
	return _astar.get_point_position(ids[_rng.randi() % ids.size()])

## would velocity `v` take me inside SPACE_M of a player?
func _intrudes(ps: Dictionary, v: Vector3) -> bool:
	if v.length() < 0.01: return false
	for k in ps:
		var to := Vector3((ps[k].head as Vector3).x - global_position.x, 0, (ps[k].head as Vector3).z - global_position.z)
		if to.length() < SPACE_M + 0.3 and v.dot(to) > 0.0: return true
	return false

## §5.4: a player < CROWD_M for > CROWD_S ⇒ a step back of 0.3 m, once (the point, while it lasts)
func _crowd(ps: Dictionary, delta: float):
	if _back is Vector3:
		if Vector2(_back.x - global_position.x, _back.z - global_position.z).length() < 0.1: _back = null; _crowd_t = -CROWD_S * 2.0
		return _back
	var near_k := ""; var nd := INF
	for k in ps:
		var d := Vector2((ps[k].head as Vector3).x - global_position.x, (ps[k].head as Vector3).z - global_position.z).length()
		if d < nd: nd = d; near_k = k
	_crowd_t = _crowd_t + delta if nd < CROWD_M else minf(_crowd_t, 0.0)
	if _crowd_t < CROWD_S: return null
	var away := global_position - (ps[near_k].head as Vector3); away.y = 0.0
	_back = global_position + away.normalized() * 0.3; _note("stepback", near_k)
	return _back

## the next point toward `goal`: the navmesh route's next corner, re-planned when the goal moves > 1 m (9HF-3: a straight cast at hip
## height saw a flight of stairs as a wall, and saw nothing at a 3 m drop)
func _next_point(goal: Vector3) -> Vector3:
	if _path.is_empty() or _path[_path.size() - 1].distance_to(goal) > 1.0: _path = path_points(global_position, goal)
	while _path.size() > 1 and Vector2(_path[0].x - global_position.x, _path[0].z - global_position.z).length() < 0.15: _path.remove_at(0)   # (9HF-3) 0.4 cut corners: off a stair side
	return _path[0]

## my body's walk this tick at horizontal `v` (m/s): gravity, a stair / ledge step like every player (StepUp, 9HF-3), the slide
func walk(v: Vector3, delta: float) -> void:
	velocity.x = v.x; velocity.z = v.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	if is_on_floor(): StepUp.step(self, velocity, StepUp.height(Gait.leg_for_height(float(stats.height))), delta)
	move_and_slide()

## the route (world points) from → to over the navmesh, ending at `to`; straight when either end is off it
func path_points(from: Vector3, to: Vector3) -> PackedVector3Array:
	var m := get_world_3d().navigation_map
	var off := func(p: Vector3) -> bool: var c := NavigationServer3D.map_get_closest_point(m, p); return Vector2(c.x - p.x, c.z - p.z).length() > 1.0
	var out := PackedVector3Array() if off.call(from) or off.call(to) else NavigationServer3D.map_get_path(m, from, to, true)
	out.append(to)
	return out

## a pacifist's refuge: the graph node farthest from the threat
func _flee_point(threat: Vector3) -> Vector3:
	var best := home; var bd := -1.0
	for i in _astar.get_point_ids():
		var p := _astar.get_point_position(i)
		if _inner(p) and p.distance_to(threat) > bd: bd = p.distance_to(threat); best = p
	return best

func _inner(p: Vector3) -> bool: return Vector2(p.x - TempleSite.AT.x, p.z - TempleSite.AT.z).length() <= WANDER_R

## the telegraphed strike: the R hand draws back for `windup`, then lands if the target is still in reach (damage.gd, kind "npc").
## With a melee weapon the windup RAISES it and a SWING_S arc brings it down onto the target; the hit is the weapon's own B&S damager
## (Melee.sort / hit_damage) at the arc's speed, only if a damager really reaches the chest [approx: a kinematic hold has no contact Δv].
func _strike_step() -> void:
	var r: Node3D = hands[1]
	var sw := SWING_S if weapon else 0.0
	if _strike_at < 0.0: r.position = r.position.lerp(_rest_hand(1), 0.3); _orient(0.8); return
	if _t < _strike_at: r.position = r.position.lerp(Vector3(0.25, 1.4, 0.15), 0.2); _orient(0.0); return   # drawn back = the tell
	if _t < _strike_at + sw:
		var u := (_t - _strike_at) / sw
		r.position = Vector3(0.25, 1.4, 0.15).lerp(Vector3(0.15, 1.35, -float(stats.reach) * 0.6), u); _orient(u * 1.2); return
	_strike_at = -1.0; _next_strike = _t + float(stats.gap)
	if not weapon: r.position = Vector3(0.1, 1.4, -float(stats.reach))
	var ps := _players()
	if state != "hostile" or not ps.has(target) or Net.damage == null: return
	var h: Vector3 = ps[target].head
	if weapon: _weapon_hit(h); return
	var flat := Vector3(h.x - global_position.x, 0.0, h.z - global_position.z)
	if flat.length() > float(stats.reach) + float(stats.radius) + 0.2: _note("missed", target); return
	_note("strike", target)
	Net.damage.apply_server(0, target, float(stats.hit), "npc", h, key)

## the melee weapon's tip direction: u 0 = raised (up, a little back) → 1 = forward → 1.2 = past it, down; held tip-up-forward at 0.8
func _orient(u: float) -> void:
	if weapon == null or _tip == Vector3.ZERO: return
	var dir := global_basis * Vector3.UP.rotated(Vector3.RIGHT, -u * PI * 0.5)
	(hands[1] as Node3D).global_basis = Basis(Quaternion(_tip.normalized(), dir.normalized())) * _wgl.basis

func _weapon_hit(head: Vector3) -> void:
	var chest := _body_pt(target, head)
	var dm: Array = Net.damage.melee_damagers(weapon)
	var at := chest; var best := INF
	for d in dm:
		var q: Vector3 = Net.damage._nearest_on(d, chest)
		if q.distance_to(chest) < best: best = q.distance_to(chest); at = q
	if best > 0.45: _note("missed", target); return
	var speed := arc_speed(_tip.length(), weapon.mass)
	var v := -global_basis.y * speed                                       # the chop's travel where it lands
	var srt: Dictionary = Melee.sort(dm, at, v, (at - chest).normalized() if at.distance_to(chest) > 1e-3 else global_basis.z)
	if int(srt.i) < 0: srt = {"i": -1, "type": "blunt", "cls": str(weapon.get_meta("melee")), "bad_angle": false}
	var dmg: float = Melee.hit_damage(srt, speed, "torso", false)             # never "entered": NPC blades don't pierce players (§5.3)
	_note("strike", "%s %s %.2f" % [target, srt.type, dmg])
	Net.damage.apply_server(0, target, dmg, "melee" if str(srt.type) == "blunt" else str(srt.type), at, key)

## where to hit player `k`: the chest (§5.3) — an Iris EYE avatar (remote_avatar _look_iris: one 0.25 m sphere, no body) is all head
func _body_pt(k: String, head: Vector3) -> Vector3:
	var ra = Net._remotes.get(int(k.substr(1))) if Net.online() and k.begins_with("p") else null
	return head if ra != null and ra.get("_look_iris") == true else head - Vector3(0, 0.45, 0)

## (npc9d4) the strike's speed where it lands: the arm + the weapon swing 108° (u 0 → 1.2) in SWING_S about the shoulder, × B&S's
## weapon-mass slowdown clamp(1.5 kg / m, 0.7, 1). Was the tip alone about the wrist (~6 m/s ⇒ a mace did 1.0 HP, under a 2 HP fist).
static func arc_speed(tip: float, mass: float) -> float:
	return (LEVER_M + tip) * PI * 0.6 / SWING_S * clampf(1.5 / maxf(mass, 0.1), 0.7, 1.0)

## (npc9d4, damage.gd) the head multiplier of a hit at `at` (1 unless it lands in the top HEAD_M of a STANDING body)
func head_x(kind: String, at: Vector3) -> float:
	if state in ["down", "dead"] or at.y < global_position.y + float(stats.height) - HEAD_M: return 1.0
	return float(HEAD_X.get(kind, 1.0))

## (npc9d4) the rip contest: true = the pull beat its grip
static func rip_ok(two: bool, pull_m: float, dt: float) -> bool:
	return pull_m >= (TWO_PULL_M if two else YANK_M) and dt <= (TUG_S if two else YANK_S)

## (npc9d4, props.gd, server) player `pid` grabbed at my weapon: a refused grab starts the tug (_tug_step judges the pull)
## `hand` = the grabbing hand (0 L, 1 R; else unknown ⇒ the nearer palm)
func tug_start(pid: int, hand := -1) -> void:
	var hs := _palms(pid)
	if hs.is_empty() or not is_instance_valid(weapon) or (not tug.is_empty() and int(tug.pid) != pid): return   # (npc9dyank) my re-grab = a new contest
	var w: Vector3 = weapon.global_position
	var h: int = hand if hand in [0, 1] else -1
	# two hands = my OTHER hand grabbed too (a known hand); unknown ⇒ both palms on it (a free hand resting by it isn't holding)
	var two: bool = (not tug.is_empty() and int(tug.h) >= 0 and h >= 0 and h != int(tug.h)) if h >= 0 else \
		((hs[0] as Vector3).distance_to(w) <= TUG_NEAR and (hs[1] as Vector3).distance_to(w) <= TUG_NEAR)
	var c: int = h if h >= 0 else (0 if (hs[0] as Vector3).distance_to(w) < (hs[1] as Vector3).distance_to(w) else 1)   # the contest hand
	tug = {"pid": pid, "t0": _t, "h": h, "c": c, "two": two, "p0": hs}
	if _tug_d(hs, [w, w]) > TUG_GRAB_M: tug = {}; return
	_note("tug", "p%d %s" % [pid, "two" if tug.two else "one"])

## (npc9dyank) the contest hand's distance to `ref` (per hand): the GRABBING hand's (a free hand resting by the gun pinned min(L, R)
## — mp/npcweapmp G4b; unknown ⇒ the one nearer the weapon at the grab); both hands' smaller one when two-handed
func _tug_d(hs: Array, ref: Array) -> float:
	if tug.two: return minf((hs[0] as Vector3).distance_to(ref[0]), (hs[1] as Vector3).distance_to(ref[1]))
	return (hs[int(tug.c)] as Vector3).distance_to(ref[int(tug.c)])

func _palms(pid: int) -> Array:
	var ra = Net._remotes.get(pid)
	if ra == null or ra._buf.is_empty(): return []
	var b: Array = ra._buf.back()
	return [(b[2] as Transform3D).origin, (b[3] as Transform3D).origin]

func _tug_step() -> void:
	if tug.is_empty(): return
	var hs := _palms(int(tug.pid))
	if not is_instance_valid(weapon) or hs.is_empty() or _t - float(tug.t0) > TUG_S: tug = {}; return
	var w: Vector3 = weapon.global_position
	var two: bool = tug.two or (int(tug.h) < 0 and (hs[0] as Vector3).distance_to(w) <= TUG_NEAR and (hs[1] as Vector3).distance_to(w) <= TUG_NEAR)
	tug.two = two
	var pull := _tug_d(hs, tug.p0)   # (npc9dfin) MY hand's travel since the grab, not the gap: the NPC turning/aiming/reloading moves the weapon (npc_life_unit RP7)
	if not rip_ok(two, pull, _t - float(tug.t0)): return
	var p = weapon
	_note("ripped", "p%d" % int(tug.pid)); tug = {}
	drop_weapon()
	if p is RigidBody3D: (p as RigidBody3D).linear_velocity = PhysSafe.vel(((hs[0] as Vector3).lerp(hs[1], 0.5) - w).normalized() * 2.0, "npc.gd:rip")   # out toward the hand(s)
	bark("angry")

func _gun() -> bool: return weapon != null and weapon.has_meta("firearm")
func _reach() -> float: return float(stats.reach) * 0.6 + _tip.length() * 0.9 if weapon else float(stats.reach)

func _find_weapon() -> Node:
	var best: Node = null; var bd := WEAPON_M
	for id in Props._props:
		var p = Props._props[id]
		if is_instance_valid(p) and (p.has_meta("firearm") or p.has_meta("melee")) and p.global_position.distance_to(global_position) < bd and usable_weapon(p) \
				and _t >= float(_skip.get(p.prop_id, -INF)):
			bd = p.global_position.distance_to(global_position); best = p
	return best

## pick `p` up by its grip (prop.gd grips[0] — the gun's pistol grip / the authored handle), in my R hand
func _take(p: Node) -> void:
	_wgl = Transform3D(Basis(), (p.grips[0].at as Vector3) if not p.grips.is_empty() else Vector3.ZERO)
	_tip = Vector3.ZERO
	if p.has_meta("firearm") and p.mech.chamber != 1: p.mech.set_slide(1.0); p.mech.set_slide(0.0)   # not chambered (1 = Chamber.LIVE) ⇒ it racks it (the real mechanism)
	if not p.has_meta("firearm"):
		var X: Transform3D = (p as Node3D).global_transform.affine_inverse()
		for d in Net.damage.melee_damagers(p):
			for k in ["at", "from", "to"]:
				if d.has(k) and float(d.get("r", 0.0)) < 1.0:
					var q: Vector3 = X * (d[k] as Vector3) - _wgl.origin
					if q.length() > _tip.length(): _tip = q
		if _tip.length() < 0.1: _tip = Vector3.UP * 0.3
	weapon = p; _want = null; _aim_t = 0.0; _next_shot = _t + 0.4 + _rng.randf_range(0.2, 0.4); _shot_pt = null; _bursts = 0; _burst = 0
	Props.server_hold(p, hands[1], _wgl, key)
	_note("took", str(p.prop_id))

func drop_weapon() -> void:
	if weapon and is_instance_valid(weapon): Props.server_drop(weapon); _note("dropped", str(weapon.prop_id))
	weapon = null; _tip = Vector3.ZERO; _reload_at = -1.0; tug = {}

## a gun: aim at the target's chest with σ(t) (§5.3), the FIRST shot of an engagement lands 0.4–0.8 m beside the feet (the telegraph),
## a shot without the hit token misses beside the head; bursts of 2–3, 0.3–0.6 s apart, 1.2 s more after every third; out of rounds ⇒ drop
func _gun_step(delta: float) -> void:
	var r: Node3D = hands[1]
	var ps := _players()
	var hold := global_transform * Vector3(0.15, float(stats.height) - 0.35, -0.45)
	if _reload_at >= 0.0:                                                  # (npc9d4) the mag swap: gun low, the L hand at the mag well
		_aim(r, hold, global_transform * Vector3(0.15, 0.3, -2.0))
		(hands[0] as Node3D).global_position = (hands[0] as Node3D).global_position.lerp(weapon.global_position - weapon.global_basis.y * 0.12, 0.3)
		if _t < _reload_at: return
		_reload_at = -1.0; reload_now(); (hands[0] as Node3D).position = _rest_hand(0)
	var engaged: bool = state == "hostile" and ps.has(target) and _los
	if not engaged:
		_aim_t = 0.0; _shot_pt = null
		_aim(r, hold, global_transform * Vector3(0.15, 0.3, -2.0))         # low ready
		_next_shot = maxf(_next_shot, _t + 0.4 + _rng.randf_range(0.2, 0.4))   # reaction once it sees you again
		return
	_aim_t += delta
	var head: Vector3 = ps[target].head
	var chest := _body_pt(target, head)
	if _shot_pt is Vector3:                                                # aimed last tick ⇒ the gun is there now: fire
		_aim(r, hold, _shot_pt)
		var rc: String = weapon.trigger(1.0); weapon.trigger(0.0)
		_shot_pt = null
		if rc == "dry" or weapon.mech.rounds_total() <= 0:              # (npc9d4) infinite ammo: swap the mag, never drop
			weapon.mech.eject_mag(); _reload_at = _t + RELOAD_S; _burst = 0; _note("reload", str(weapon.prop_id)); return
		_burst -= 1
		if _burst > 0: _next_shot = _t + 0.2
		else:
			_bursts += 1; _burst = _rng.randi_range(2, 3)
			_next_shot = _t + _rng.randf_range(0.3, 0.6) + (1.2 if _bursts % 3 == 0 else 0.0)
		return
	_aim(r, hold, chest)
	if _t < _next_shot or Vector2(velocity.x, velocity.z).length() > 1.0: return
	var mz: Vector3 = weapon.muzzle_world()
	var side := (chest - mz).cross(Vector3.UP).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
	var kind := "hit"
	if shots.is_empty() or shots[-1][2] != target:
		kind = "first"; _shot_pt = Vector3(head.x, head.y - 1.55, head.z) + side * _rng.randf_range(0.4, 0.8)
	elif hit_token(target, mz.distance_to(chest), Time.get_ticks_msec() / 1000.0):
		_shot_pt = mz + aim_error(chest - mz, aim_sigma(_aim_t, float(stats.aim)), _rng)
	else:
		kind = "miss"; _shot_pt = head + side * _rng.randf_range(0.4, 0.8)
	if _burst <= 0: _burst = _rng.randi_range(2, 3)
	shots.append([kind, _shot_pt, target]); if shots.size() > 20: shots.pop_front()
	_aim(r, hold, _shot_pt)

## (npc9d4) a full mag in (an energy cell / a tube refills) and a round chambered — the end of the swap
func reload_now() -> void:
	var m = weapon.mech
	if m.is_energy() or m.has_tube(): m.mag_rounds = m.capacity()
	else: m.insert_mag(m.capacity())
	if m.chamber != 1: m.set_slide(1.0); m.set_slide(0.0)

## the R hand at `at`, turned so the held gun's bore points at `pt` (upright)
func _aim(r: Node3D, at: Vector3, pt: Vector3) -> void:
	var zd: Vector3 = weapon.global_basis.inverse() * weapon.fire_dir()
	var d := pt - at
	if d.length() < 0.1: return
	r.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP) * Basis(Quaternion(zd.normalized(), Vector3.FORWARD)) * _wgl.basis, at)

# ───────────────────────── (npc9d4) sound ─────────────────────────
## footsteps on every peer from the motion it SEES (a stride = STRIDE_M on the floor), the floor's own surface (materials.gd);
## the AI's servos whir every other stride
func _step_sounds() -> void:
	var p := global_position; var d := Vector2(p.x - _last_p.x, p.z - _last_p.z).length(); _last_p = p
	if not visible or d > 1.0: return                                    # (a respawn / a teleport is no stride)
	_stride += d
	if _stride < STRIDE_M: return
	_stride = 0.0; _steps += 1
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.3, 0), p - Vector3(0, 0.4, 0), Layers.WORLD, [get_rid()] as Array[RID]))
	var surf: String = str((hit.collider as Object).get_meta("surface", "stone")) if not hit.is_empty() and hit.collider is Object else "stone"
	_play(_body_sfx, "step", "res://assets/sfx/footsteps/%s_%03d.ogg" % [Mats.footstep(surf), _rng.randi() % 5], -6.0)
	if stats.material == "metal" and _steps % 2 == 0: _play(_vox, "servo", "res://assets/sfx/npc/robot/servo_%d.ogg" % (_rng.randi() % 3), -14.0)

## (server) a voice bark past its cooldown (greet's is per player: the caller owns it ⇒ force)
func bark(kind: String, force := false) -> void:
	if not force and _t < float(_bark_t.get(kind, -INF)): return
	_bark_t[kind] = _t + float(BARK_CD.get(kind, 4.0))
	_emit(kind, _rng.randi() % 3)

func _emit(kind: String, i: int) -> void:
	if Net.online() and Net.is_server: _say.rpc(kind, i)
	elif not Net.online(): _say(kind, i)

@rpc("authority", "call_local", "reliable")
func _say(kind: String, i: int) -> void:
	if not kind in BARK_CD: return
	_play(_vox, kind, "res://assets/sfx/npc/%s/%s_%d.ogg" % [id, kind, clampi(i, 0, 2)], 0.0)

func _play(a: AudioStreamPlayer3D, kind: String, path: String, db: float) -> void:
	sfx_log.append([kind, path]); if sfx_log.size() > 32: sfx_log.pop_front()
	if DisplayServer.get_name() == "headless" or a == null: return
	if kind == "servo" and a.playing: return                             # never over its own voice
	a.stream = load(path); a.volume_db = db; a.pitch_scale = _rng.randf_range(0.95, 1.05) if kind in ["step", "servo"] else 1.0; a.play()

# ───────────────────────── network ─────────────────────────
func _send_step(delta: float) -> void:
	if not (Net.online() and Net.is_server): return
	_send -= delta
	if _send > 0.0: return
	_send = 1.0 / SEND_HZ
	_pose_down.rpc(global_transform, (hands[0] as Node3D).position, (hands[1] as Node3D).position, STATES.find(state), DISPOSITIONS.find(disposition))

@rpc("authority", "unreliable_ordered")
func _pose_down(xf: Transform3D, lh: Vector3, rh: Vector3, st: int, disp: int) -> void:
	if not Net._xf_ok(xf) or not lh.is_finite() or not rh.is_finite() or st < 0 or st >= STATES.size() or disp < 0 or disp >= DISPOSITIONS.size(): return
	if not _has_net: global_transform = xf
	_net_xf = xf; _net_hands = [lh, rh]; _has_net = true
	if state == "dead" and STATES[st] != "dead": clean()
	if STATES[st] != state: state = STATES[st]; _note(state)
	disposition = DISPOSITIONS[disp]
	visible = not state in ["dead", "down"]

## a late joiner: where it is now (its health comes with damage.send_to)
func send_to(peer: int) -> void:
	if is_instance_valid(rag): rag.send_to(peer)
	_pose_down.rpc_id(peer, global_transform, (hands[0] as Node3D).position, (hands[1] as Node3D).position, STATES.find(state), DISPOSITIONS.find(disposition))

## (tests, rig_iris "npc")
func info() -> Dictionary:
	return {"id": id, "key": key, "state": state, "disposition": disposition, "target": target, "grudge": grudge,
		"pos": [global_position.x, global_position.y, global_position.z], "home": [home.x, home.y, home.z],
		"hp": Net.damage.hp_of(key) if Net.damage else -1.0, "meter": meter, "log": log_.slice(-12),
		"weapon": str(weapon.prop_id) if is_instance_valid(weapon) else "", "shots": shots.map(func(x): return x[0]), "wounds": wounds, "sfx": sfx_log.filter(func(x): return not x[0] in ["step", "servo"]).slice(-12).map(func(x): return x[0]), "steps": _steps, "reloading": _reload_at >= 0.0,
		"rag": {"mounted": rag.mounted, "sim_peer": rag.sim_peer, "pelvis": rag.parts_at().pelvis, "thrower": rag.thrower} if is_instance_valid(rag) else {}}
