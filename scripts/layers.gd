class_name Layers
## Physics layer map (bit values). Follows Godot XR Tools' conventions where they exist.
##   WORLD       L1   static world, set pieces, OTHER players' bodies
##   SELF_BODY   L11  MY torso + legs — only MY hands touch it (outside PlayerBody's 1-10 mask,
##                    so my own body capsule never fights my locomotion body)
##   REMOTE_HAND L12  other players' hands — my hands touch them (high-fives), my body doesn't
##   MY_HANDS    L18  my collision hands (XR Tools)
##   PLAYER_BODY L20  my locomotion body (XR Tools PlayerBody)
const WORLD := 1
const PROPS := 1 << 2           ## L3  loose physics objects (XR Tools "pickable" layer)
const HELD := 1 << 16           ## L17 an object while held (XR Tools)
const RIGID_HELD := 1 << 21     ## L22 a held object in RIGID (comfort-off) mode: hands can grab it, nothing collides with it
const SELF_BODY := 1 << 10
const REMOTE_HAND := 1 << 11       ## (also other people's fitted body segments)
const OWN_ARMS := 1 << 12          ## L13 my own arm segments: props bump them, my own hands don't
const SELF_LEGS := 1 << 28         ## L29 (9HF-26) my own thighs/shins/feet: my hands touch them, PROPS DON'T — kinematic = infinite mass, a
                                   ## stride kicked a 3 kg crossbow 0.47 m (leg_shove_unit). Kicks = kick.gd; walking into a prop = push_props
const MY_HANDS := 1 << 17
const PLAYER_BODY := 1 << 19
const PROP_SOLID := 1 << 20     ## L21 (10-31) solid for PROPS only — a button cap a beaker rests on while your hand still sinks into it
const BODY_BLOCK := 1 << 9      ## L10 (10-31) solid for LOCOMOTION bodies only (XR Tools PlayerBody / CharacterBody scan L1-10): Iris's
                                ## eye — walk into it and you stop; hands, props, webs, rays, sight don't see this layer
const CLIMBABLE := 1 << 18      ## L19 XR Tools climbable holds (pickup grab mask includes it)
const UI := 1 << 22             ## L23 pointable menus (XR Tools pointer default mask includes it)
const CLOTH := 1 << 23          ## L24 soft-body cloth (cloth.gd): it scans solids, NOTHING scans it — pushed, never pushes
const SKY_CAR := 1 << 24        ## L25 (11-01) Lumen's FLYING CARS (city_skylanes.gd, kinematic): web strands stick to them + props bounce
                                ## off them; locomotion bodies + hands DON'T collide — a 22 m/s kinematic hull shoving a hanging rider
                                ## launched him at 42 m/s and snapped the strand (16 kN) — so you ride the strand, never the hull
const EARTH_ROCK := 1 << 25     ## L26 earth rocks (server bodies; earth_casts.ROCK). (tf7c-1116) PROPS SCAN IT: a STABLE (frozen) Pillar
                                ## rising under a prop it doesn't scan has zero inverse mass on the prop's side (Jolt's one-way rule) —
                                ## the prop was carried up, then sank THROUGH the risen Pillar (earth_rk7a W4: boulder 2.18 → 1.74 m and
                                ## falling); a moving rock met every crate as an immovable wall. Guard: earth_rk7a G14.
const HAND_SKIN := 1 << 26       ## L27 (proxy8e-1123, DK-8E R3) a gun's / mag's HAND SKIN (hand_skin.gd): its fine, what-you-see colliders on a kinematic
                                ## follower that ONLY my hands scan — the rigid gun keeps coarse boxes for everything else (the armory pile's tick)
const HAND_SKIN_HELD := 1 << 27  ## L28 (proxy8e) the same skin while its gun is HELD — mirrors HELD for hands (rig_xr HOLDING_DROP drops both)
## (proxy8e) what a collision hand stops meeting while it holds something physically (rig_xr._holding_hand_masks) — ONE definition, read by
## rig_xr.HOLDING_DROP and hand_skin.skin_layer_for (a held gun's skin must drop out exactly when the gun would)
const HOLD_DROP := HELD | MY_HANDS | HAND_SKIN_HELD
const NOT_HAND_SKIN := 0xFFFFFFFF & ~(HAND_SKIN | HAND_SKIN_HELD)   ## (proxy8e) an "everything" query that must not see hand skins (only hands meet them)
const HAND_MASK := 262175 | SELF_BODY | SELF_LEGS | REMOTE_HAND | HELD | MY_HANDS | HAND_SKIN | HAND_SKIN_HELD   # XR Tools default (L1-5 + L19) + self + remote hands (+ HAND_SKIN proxy8e)
## + HELD + MY_HANDS (10-26 field test P0): my hands touch things held by my OTHER hand, and each other (prop.gd excepts
## the hand that holds a thing from that thing)
## props bump into: the world, each other, my hands, other people's hands, my body segments.
## NOT my locomotion capsule (PLAYER_BODY): Jolt's one-way rule (a body that doesn't scan the other gets zero inverse
## mass in that contact) means the kinematic capsule no longer PLOWS props with infinite mass — walking into a prop
## pushes it through Strength.push_props (mass-aware, strength-capped) instead (physics pass 5, 10-24).
## + HELD (bug sweep 3 #1): a thing someone holds is a REAL body now (physical holding) — loose props must scan it, or
## (Jolt one-way rule) they become immovable walls to it and a held stick can't knock anything over.
const PROP_MASK := WORLD | PROPS | MY_HANDS | REMOTE_HAND | SELF_BODY | HELD | PROP_SOLID | SKY_CAR | EARTH_ROCK   # (tf7c-1116: + EARTH_ROCK) (10-31: + PROP_SOLID) (10-26: NOT OWN_ARMS — my arm capsules are kinematic = infinite mass: a slap with the forearm sent the 25 kg bag at 3.4 m/s; the mass-aware collision HAND does the pushing now)


## (mp6c-1114, 11-14) PLAYERS ARE ON WORLD (L1, above) — on the dedicated server EVERY player is a remote_avatar capsule there
## (AnimatableBody3D, head → head − 1.7 m). A server-side LINE-OF-SIGHT / reach / cover ray on L1 therefore hit the TARGET'S
## OWN capsule: no blizzard ever touched anyone online (mp/blizmp), a water jet never reached a held fireball or a burning fist
## (mp/steammp H1/H2), a skater's own capsule refused all its ice (mp/skatemp) — every offline suite passed, because offline
## the player is a CharacterBody3D on its own layer. Rays that mean "a wall / ground / ceiling / cover" go through world_ray.
static func player_capsule(o) -> bool:
	if not (o is AnimatableBody3D): return false
	var par := (o as Node).get_parent()
	return par != null and par.get("peer_id") != null

## the first hit from a to b on `mask` that is NOT a player's capsule ({} = clear). exclude: RIDs to skip as well.
static func world_ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, mask := WORLD, exclude: Array[RID] = [], from_inside := false) -> Dictionary:
	if space == null: return {}
	var ex: Array[RID] = exclude.duplicate()
	for _i in 8:
		var q := PhysicsRayQueryParameters3D.create(a, b, mask)
		q.exclude = ex; q.hit_from_inside = from_inside
		var h := space.intersect_ray(q)
		if h.is_empty() or not player_capsule(h.collider): return h
		ex.append(h.rid)
	return {}
