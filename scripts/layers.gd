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
const HAND_MASK := 262175 | SELF_BODY | REMOTE_HAND | HELD | MY_HANDS   # XR Tools default (L1-5 + L19) + self + remote hands
## + HELD + MY_HANDS (10-26 field test P0): my hands touch things held by my OTHER hand, and each other (prop.gd excepts
## the hand that holds a thing from that thing)
## props bump into: the world, each other, my hands, other people's hands, my body segments.
## NOT my locomotion capsule (PLAYER_BODY): Jolt's one-way rule (a body that doesn't scan the other gets zero inverse
## mass in that contact) means the kinematic capsule no longer PLOWS props with infinite mass — walking into a prop
## pushes it through Strength.push_props (mass-aware, strength-capped) instead (physics pass 5, 10-24).
## + HELD (bug sweep 3 #1): a thing someone holds is a REAL body now (physical holding) — loose props must scan it, or
## (Jolt one-way rule) they become immovable walls to it and a held stick can't knock anything over.
const PROP_MASK := WORLD | PROPS | MY_HANDS | REMOTE_HAND | SELF_BODY | HELD | PROP_SOLID | SKY_CAR   # (10-31: + PROP_SOLID) (10-26: NOT OWN_ARMS — my arm capsules are kinematic = infinite mass: a slap with the forearm sent the 25 kg bag at 3.4 m/s; the mass-aware collision HAND does the pushing now)
