extends Node
## FAR SCENERY LAYER (xrfix-1104, mirror diet): no autoload references, so headless unit suites can load it.
## Every VisualInstance3D that enters the tree under a root registered with far_scenery() — now and later: the cities build
## and stream in over time — goes from the default world layer (1) to VIS_FAR. Things you can pick up (anything under a
## RigidBody3D: the city kart/car) stay on the world layer, so they still show when carried to a mirror. Every camera in the
## game sees VIS_FAR (their masks are 0xFFFFF minus the self/first-person/cover bits) — only mirror.gd's cameras don't.
const VIS_FAR := 1 << 10      ## render layer 11
## THE GROUND IS A WALL (undercull-1112, Zeke 11-12: "anything above ground isn't drawn below ground and vice versa").
## river-1112 moved Lumen's south band inside the real city's 1200 m far plane and its skyline stand-in drew THROUGH THE
## GROUND into 42 St's platform (91 → 107 draws). The class, not the instance: the scenery under a far_scenery() root is
## split by the ground itself —
##  · VIS_UNDER (render layer 13): a piece ENTIRELY below ground (top under GROUND_EPS) inside a registered UNDERGROUND
##    SPACE (underground_space(): the Row Line's tunnels + stations, …) — tunnels, platforms, passages, their lamps + signs,
##    the trains that only run down there;
##  · VIS_FAR: everything else (the streets, Lumen, its skyline stand-in, any piece that STRADDLES the ground: a stair, a
##    street opening's walls, a kiosk — those are the openings and draw from both sides).
## Every frame the active camera picks its ZONE (_process): inside a space and not by one of its openings ⇒ it stops
## drawing VIS_FAR (nothing above ground); outside every space and not within OPEN_SEE_M of an opening ⇒ it stops drawing
## VIS_UNDER (no tunnels under the street); by an opening (a stair's shaft / mouth) it draws both — you see the sky up
## the stair and down into the passage. One cull_mask switch per zone change: Godot's own layer culling, no tree walks.
const VIS_UNDER := 1 << 12    ## render layer 13
## (undercull-1112) render layer 14: ABOVE GROUND but still seen in mirrors — the cities' loose props (re-layered by where
## their body is, every 0.5 s) and the temple + Lumen's text backings (ui/text_batch.gd). Hidden below ground like VIS_FAR.
const VIS_GROUND := 1 << 13
const GROUND_EPS := -0.3      ## a piece whose AABB top is under this is below ground (streets at 0…0.16)
const OPEN_IN_M := 9.0        ## underground: within this of an opening (horizontally) you still see up it (destinations' rule)
const OPEN_SEE_M := 30.0      ## on the street: within this of an opening the tunnels below may show down it
static var _watcher: Node                ## one of these (this script) under the root, listening to SceneTree.node_added
static var spaces: Array = []            ## [{owner: Node3D, inside: Callable(p) -> bool, opening: Callable(p, r) -> bool}]
var roots: Array = []
var zone := 0                            ## the active camera's zone: 0 both, 1 surface (no VIS_UNDER), 2 under (no VIS_FAR)
var _cam: Camera3D
var _cleared := 0                        ## (smokefix-1113) the layers THIS script took off _cam (zone) — all it may give back
var movers := {}                         ## a loose prop's body (RigidBody3D under a root) -> [its VisualInstance3Ds, layer now]
var _mover_t := 0.0

## an UNDERGROUND SPACE: `inside(p)` = p (a camera, world) is down in it · `opening(p, r)` = p is within r (horizontal) of
## one of its openings to the street. Its scenery (under a far_scenery root) goes to VIS_UNDER when wholly below ground;
## things that MOVE inside `owner` (its trains) go to VIS_UNDER too (they never surface).
static func underground_space(owner: Node3D, inside: Callable, opening: Callable) -> void:
	for s in spaces.duplicate():
		if not is_instance_valid(s.owner) or s.owner == owner: spaces.erase(s)
	spaces.append({"owner": owner, "inside": inside, "opening": opening})

## the zone of a world point: 2 = underground (no opening near), 1 = surface (no opening within OPEN_SEE_M), 0 = by an opening
static func zone_at(p: Vector3) -> int:
	var under := false; var open_in := false; var open_see := false
	for s in spaces:
		if not is_instance_valid(s.owner) or not (s.owner as Node3D).is_inside_tree(): continue
		if (s.inside as Callable).call(p):
			under = true
			if (s.opening as Callable).call(p, OPEN_IN_M): open_in = true
		elif (s.opening as Callable).call(p, OPEN_SEE_M): open_see = true
	if under: return 0 if open_in else 2
	return 0 if open_see else 1

## the layers a camera in zone `z` must NOT draw (1 surface: the tunnels · 2 underground: everything above ground)
static func hidden_in(z: int) -> int:
	if z == 1: return VIS_UNDER
	if z == 2: return VIS_FAR | VIS_GROUND
	return 0

## (smokefix-1113) the cull mask a camera with mask `m` uses in `z`, given the bits this script already took off it
## (`cleared`). A ZONE ONLY EVER TAKES LAYERS AWAY: it never adds a layer the camera's owner didn't give it. The 11-12 version
## OR-ed VIS_FAR | VIS_UNDER | VIS_GROUND into whatever camera was current — the LOADING COVER's camera (COVER_LAYER only)
## then drew the whole city behind the cover on its first frame after FarLayer arrived: deploy #3's client smoke HUNG 3/3
## on win101 (software GL: main loop silent 20 s+ compiling + drawing the city). Returns [new mask, bits now cleared].
static func mask_for(m: int, z: int, cleared := 0) -> Array:
	var own := m | cleared                      # the owner's mask before we touched it
	var h := hidden_in(z) & own
	return [own & ~h, h]

## p (world) is down in an underground space (no opening test) — where a loose prop / a text backing belongs
static func below(p: Vector3) -> bool:
	if p.y >= GROUND_EPS: return false
	for s in spaces:
		if is_instance_valid(s.owner) and (s.owner as Node3D).is_inside_tree() and (s.inside as Callable).call(p): return true
	return false

func _process(dt: float) -> void:
	if spaces.is_empty(): return
	_mover_t -= dt
	if _mover_t <= 0.0:
		_mover_t = 0.5
		for b in movers.keys():
			if not is_instance_valid(b): movers.erase(b); continue
			_mover_layer(b)
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam != _cam:                                       # a camera that stops being the eyes gets back what WE took (only that)
		if _cam != null and is_instance_valid(_cam): _cam.cull_mask |= _cleared
		_cam = cam; zone = -1; _cleared = 0
	if cam == null: return
	var z := zone_at(cam.global_position)
	if z != zone or (cam.cull_mask & hidden_in(z)) != 0:   # (its owner may have set a hidden layer back on since)
		zone = z
		var r := mask_for(cam.cull_mask, z, _cleared)
		_cleared = int(r[1])
		if cam.cull_mask != int(r[0]): cam.cull_mask = int(r[0])

static func far_scenery(root: Node) -> void:
	if root == null: return
	if _watcher == null or not is_instance_valid(_watcher):
		_watcher = (load("res://scripts/far_layer.gd") as GDScript).new(); _watcher.name = "FarLayer"
		var tree := root.get_tree() if root.is_inside_tree() else Engine.get_main_loop() as SceneTree
		if tree == null: return
		tree.node_added.connect(_watcher._on_node_added)
		tree.root.add_child.call_deferred(_watcher)
	if _watcher.roots.has(root): return
	_watcher.roots.append(root)
	for n in root.find_children("*", "VisualInstance3D", true, false): _watcher._to_far(n)

func _on_node_added(n: Node) -> void:
	if not n is VisualInstance3D: return
	for r in roots:
		if is_instance_valid(r) and r.is_ancestor_of(n):
			_to_far.call_deferred(n)          # after its own _ready (which may set layers itself)
			return

func _to_far(n: Node) -> void:
	if not is_instance_valid(n) or not n is VisualInstance3D: return
	var vi := n as VisualInstance3D
	if (vi.layers & 1) == 0: return
	var p := vi.get_parent()
	while p != null:
		if p is RigidBody3D:                      # a loose prop: above or below ground by where its BODY is (_process)
			if not movers.has(p): movers[p] = [[], -1]
			if not (movers[p][0] as Array).has(vi): (movers[p][0] as Array).append(vi)
			movers[p][1] = -1
			_mover_layer(p)
			return
		if roots.has(p): break
		p = p.get_parent()
	if vi.layers != 1: return                     # scenery: only the default world layer (keeps any special layer as it is)
	vi.layers = _scenery_layer(vi)

## (undercull-1112) a loose prop's visuals: VIS_UNDER while its body is down in a space, else VIS_GROUND (mirrors still see
## it: "things you can pick up show when carried to a mirror")
func _mover_layer(b: Node) -> void:
	if spaces.is_empty(): return
	var m: Array = movers[b]
	var want := VIS_UNDER if below((b as Node3D).global_position) else VIS_GROUND
	if want == int(m[1]): return
	m[1] = want
	for vi in m[0]:
		# (keeps only the avatar bits 2/4/8; any other "drawn everywhere" bit — the sedan's import put layer 20 on it for a car
		#  reflection probe that no longer exists — would carry it through the ground)
		if is_instance_valid(vi): (vi as VisualInstance3D).layers = ((vi as VisualInstance3D).layers & (2 | 4 | 8)) | want

## the layer of one piece of scenery: VIS_UNDER = wholly below ground inside an underground space (or anything MOVING in a
## space's own tree: its trains never surface) · VIS_FAR | VIS_UNDER = it STRADDLES the ground there (a stair's walls, an
## opening's lining: seen from both sides) · VIS_FAR = everything else
static func _scenery_layer(vi: VisualInstance3D) -> int:
	if spaces.is_empty(): return VIS_FAR
	for s in spaces:
		var o = s.owner
		if not is_instance_valid(o) or not (o as Node).is_ancestor_of(vi): continue
		var p := vi.get_parent()
		while p != null and p != o:
			if p is AnimatableBody3D or (p is PhysicsBody3D and not p is StaticBody3D): return VIS_UNDER   # (AnimatableBody3D IS a StaticBody3D)
			p = p.get_parent()
	var a := vi.global_transform * vi.get_aabb()
	if a.size == Vector3.ZERO: a = AABB(vi.global_position, Vector3.ZERO)     # (a Label3D before its text is shaped: its point)
	if a.position.y >= GROUND_EPS: return VIS_FAR
	var c := a.get_center(); c.y = a.position.y                 # (its bottom: down in the space?)
	for s in spaces:
		if is_instance_valid(s.owner) and (s.inside as Callable).call(c):
			return VIS_UNDER if a.end.y < GROUND_EPS else (VIS_FAR | VIS_UNDER)
	return VIS_FAR
