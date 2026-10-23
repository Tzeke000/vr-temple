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
const SELF_BODY := 1 << 10
const REMOTE_HAND := 1 << 11       ## (also other people's fitted body segments)
const OWN_ARMS := 1 << 12          ## L13 my own arm segments: props bump them, my own hands don't
const MY_HANDS := 1 << 17
const PLAYER_BODY := 1 << 19
const CLIMBABLE := 1 << 18      ## L19 XR Tools climbable holds (pickup grab mask includes it)
const UI := 1 << 22             ## L23 pointable menus (XR Tools pointer default mask includes it)
const HAND_MASK := 262175 | SELF_BODY | REMOTE_HAND     # XR Tools default (L1-5 + L19) + self + remote hands
## props bump into: the world, each other, players' locomotion bodies, my hands, other people's hands
const PROP_MASK := WORLD | PROPS | PLAYER_BODY | MY_HANDS | REMOTE_HAND | SELF_BODY | OWN_ARMS
