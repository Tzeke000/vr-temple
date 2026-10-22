class_name Layers
## Physics layer map (bit values). Follows Godot XR Tools' conventions where they exist.
##   WORLD       L1   static world, set pieces, OTHER players' bodies
##   SELF_BODY   L11  MY torso + legs — only MY hands touch it (outside PlayerBody's 1-10 mask,
##                    so my own body capsule never fights my locomotion body)
##   REMOTE_HAND L12  other players' hands — my hands touch them (high-fives), my body doesn't
##   MY_HANDS    L18  my collision hands (XR Tools)
##   PLAYER_BODY L20  my locomotion body (XR Tools PlayerBody)
const WORLD := 1
const SELF_BODY := 1 << 10
const REMOTE_HAND := 1 << 11
const MY_HANDS := 1 << 17
const PLAYER_BODY := 1 << 19
const HAND_MASK := 262175 | SELF_BODY | REMOTE_HAND     # XR Tools default (L1-5 + L19) + self + remote hands
