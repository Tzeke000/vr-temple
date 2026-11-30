class_name FxWarm
extends Node
## EVERY EFFECT IS WARM BEFORE ITS FIRST USE (fix5a-1113 — Zeke 11-13 12:35 in VR: "there was a lag for that fireball … right
## when it exploded … it was only the first fire one"). A first use that has to build a pipeline (a new shader × mesh format ×
## render pass × light variant) stalls that frame; later uses don't. Each effect system used to roll its own one-shot prewarm
## (fire_fx, fire_casts, subway, shards) — each drawn whenever its owner happened to be made, not all of them under the cover,
## not all through LoadGate, and the burst's own glow dome + its light on the world were never in one.
##
## THE ONE REGISTRY: an effect system calls FxWarm.register(id, maker) once (maker() → a Node3D holding one of each of its
## looks — tiny, its own materials, emitting). A runner (made on the first register, under the SceneTree root, never on a
## headless peer) then, as soon as
##   · the loading cover is WARMING (the world is built and its camera is the one that draws — the final render target, so the
##     pipelines built are the ones play uses) — or the cover is gone (a system registered late: warmed at once, tiny), and
##   · LoadGate.draws_allowed() (bootlock-1106: never beside a threaded mesh load; draw_begin/draw_end bracket it),
## draws every pending look AT ONCE, 0.6 m in front of the camera, for WARM_S, with two dim warm-up OmniLights among them, one
## shadowed (so the world materials in view also get their lit-by-an-omni variant + the omni shadow pass — a burst's light pool
## lights the floor, and on fire5a its strongest light casts shadows), and HOLDS the
## cover (LoadGate.hold "fxwarm") until it has. New systems (the fire5a fire lights, the next power) just register — nothing
## else to remember. Tests: done_ids, warm_ms, compiles_in_warm, describe().
const WARM_S := 1.0
const AHEAD := 0.6
## NEVER SEEN (prewarmfix-1125, Zeke: "a weird low-poly flame spurting out" of the Cyber Bike in the first second of the render
## clips). A warm draw only has to REACH the renderer — a pipeline is built when a surface is put in a draw list, whatever its
## size on screen — so nobody should ever see one. Before: the makers' looks were top_level (fire / water / earth looks at the
## WORLD ORIGIN, not 0.6 m ahead — at boot that is where the render clips park their bikes) and their particles world-space
## (trails left wherever the camera had been); fire_fx drew its own full-size prewarm at the origin until a camera existed.
## Now every look hangs under ONE holder that (1) rides the camera 0.6 m ahead, (2) is scaled to TINY (a 2 m look ⇒ < 1 mm ⇒
## ≤ 1 px at 0.6 m on a 1280-px desktop or a ~20 px/deg headset), (3) has every top_level node pinned to it and every particle
## system in local coords (nothing left behind at the origin or along the camera's path), (4) draws only on the
## first-person layer (mirror.gd VIS_FIRST_PERSON: the eye camera yes; temple mirrors, bike mirrors and scope views never).
## The world-lighting warm lights stay unscaled but dim (≤ 0.002). Guard: harness prewarmlook (Xvfb + the real renderer).
const TINY := 0.0003
const WARM_LAYER := 8                  ## mirror.gd VIS_FIRST_PERSON — "my eyes only, never mirrors" (scope_cull hides it too)
const MAX_LIGHT_E := 0.01              ## (guard) a warm light brighter than this would visibly light the world
static var _makers := {}               ## id -> Callable() -> Node3D
static var done_ids := PackedStringArray()
static var _runner: FxWarm = null
static var warm_ms := 0               ## (tests) how long the last warm draw was up
static var compiles_in_warm := 0      ## (tests) pipelines built while it was up (the ones play would otherwise build)
## WARM MEANS STAYING WARM (clothjet-1114, measured on the tower's RTX 3060): Godot's BaseMaterial3D builds ONE shader per
## feature set and frees it when the LAST material using it goes. The warm draw's materials died with its tree, so the next
## look with that feature set (a burst's glow dome — unshaded + alpha + additive + no cull, used by nothing else) rebuilt the
## shader ON THE MAIN THREAD when its material was first assigned: `mi.material_override = m` = 13.0–13.2 ms, every burst
## whose previous dome had already faded (5A's ×3 ball range made that every ball: one ~21 ms frame per ball end, first and
## second cast alike — fps5a-1114 first blamed the jet's wind on cloth, because the ball's end landed in the jet's window).
## So every material in a warmed look is KEPT for the session (a few dozen tiny resources): its shader never lapses.
static var kept: Array = []            ## materials kept alive for their shaders' sake (see above)

## register an effect system's looks; idempotent per id (a re-register after warming re-warms it: a new look set)
static func register(id: String, maker: Callable) -> void:
	if DisplayServer.get_name() == "headless": return
	_makers[id] = maker
	var i := done_ids.find(id)
	if i >= 0: done_ids.remove_at(i)
	if _runner == null or not is_instance_valid(_runner):
		var ml := Engine.get_main_loop()
		if not (ml is SceneTree): return
		_runner = FxWarm.new(); _runner.name = "FxWarm"
		(ml as SceneTree).root.add_child.call_deferred(_runner)

static func pending() -> PackedStringArray:
	var out := PackedStringArray()
	for id in _makers: if not (id in done_ids): out.append(id)
	return out

var _root: Node3D = null
var _t0 := 0
var _c0 := 0
var _ids := PackedStringArray()

## where a warm draw sits: AHEAD m in front of the camera, facing it (scale s: TINY for looks, 1.0 for the warm lights' holder)
static func warm_xform(cam: Camera3D, s := 1.0) -> Transform3D:
	return Transform3D(Basis(cam.global_basis.get_rotation_quaternion()).scaled(Vector3.ONE * s), cam.global_position - cam.global_basis.z * AHEAD)

## the render layer warm draws use: first-person only, or (a camera that doesn't draw it, e.g. a third-person view) its lowest layer
static func warm_layer(cam: Camera3D) -> int:
	if cam == null or (cam.cull_mask & WARM_LAYER) != 0: return WARM_LAYER
	return cam.cull_mask & -cam.cull_mask

## make a warm tree follow its holder and stay off every camera but the eye's: top_level off (a look's own top_level root or
## children would otherwise draw where they were made — the origin), particles in local coords (no world-space trail), every
## VisualInstance3D on `layer`. Returns how many nodes it changed (tests).
static func pin(root: Node, layer: int = WARM_LAYER) -> int:
	var n_changed := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		if n is Node3D and (n as Node3D).top_level and n != root: (n as Node3D).top_level = false; n_changed += 1
		if n is GPUParticles3D:
			var gp := n as GPUParticles3D
			gp.local_coords = true
			if gp.process_material is ParticleProcessMaterial: gp.process_material = shrink_process(gp.process_material as ParticleProcessMaterial, TINY)
			for i in gp.draw_passes: gp.set_draw_pass_mesh(i, shrink_mesh(gp.get_draw_pass_mesh(i), TINY))
		elif n is CPUParticles3D:
			var cp := n as CPUParticles3D
			cp.local_coords = true
			cp.mesh = shrink_mesh(cp.mesh, TINY)
			cp.scale_amount_min *= TINY; cp.scale_amount_max *= TINY
			cp.initial_velocity_min *= TINY; cp.initial_velocity_max *= TINY; cp.gravity *= TINY
			cp.emission_box_extents *= TINY; cp.emission_sphere_radius *= TINY
		elif n is MeshInstance3D: (n as MeshInstance3D).mesh = shrink_mesh((n as MeshInstance3D).mesh, TINY)   # (a BILLBOARD_ENABLED quad drops the node's scale too: gun_fx's muzzle core, impact flare)
		if n is VisualInstance3D: (n as VisualInstance3D).layers = layer
	return n_changed

## a particle system's size does NOT follow its node's scale (the particle billboard rebuilds the basis from the camera; measured:
## a fire_fx flame under the TINY holder still drew ~1000 px) — so a warm particle system gets a COPY of its process material
## with the quad scale, speeds, gravity and emission shape × s. Same features ⇒ the same process shader; the draw pass (the
## pipeline that matters) is untouched.
static func shrink_process(pm: ParticleProcessMaterial, s: float) -> ParticleProcessMaterial:
	var c: ParticleProcessMaterial = pm.duplicate()
	c.scale_min *= s; c.scale_max *= s
	c.initial_velocity_min *= s; c.initial_velocity_max *= s
	c.gravity *= s
	c.emission_box_extents *= s; c.emission_sphere_radius *= s
	c.emission_ring_radius *= s; c.emission_ring_inner_radius *= s; c.emission_ring_height *= s
	return c

## …and the quad itself: a BILLBOARD_PARTICLES material without billboard_keep_scale rebuilds the basis from the camera and drops
## EVERY scale (node and particle alike), so a particle draws at its draw-pass mesh's own size (fire_fx: 2 cm ⇒ ~30 px at 0.6 m).
## A primitive mesh (quad, plane, box, sphere, …) is COPIED and its size × s — same vertex format ⇒ the same pipeline. An
## ArrayMesh pass is left as it is (none today; the prewarmlook guard measures every look's pixels). MeshInstance3D primitives too.
const _SIZE_PROPS := ["size", "radius", "height", "top_radius", "bottom_radius", "section_length", "inner_radius", "outer_radius"]
static func shrink_mesh(m: Mesh, s: float) -> Mesh:
	if not (m is PrimitiveMesh): return m
	var c: PrimitiveMesh = m.duplicate()
	for k in _SIZE_PROPS:
		var v = c.get(k)
		if v is float: c.set(k, v * s)
		elif v is Vector2 or v is Vector3: c.set(k, v * s)
	return c

var _tiny: Node3D = null

func _process(_dt: float) -> void:
	if _root != null:
		var cam := get_viewport().get_camera_3d()
		if cam: _root.global_transform = warm_xform(cam)
		if Time.get_ticks_msec() - _t0 >= int(WARM_S * 1000.0): _finish()
		return
	var todo := pending()
	if todo.is_empty(): return
	var cover_up := LoadGate._cover_up()
	if cover_up: LoadGate.hold("fxwarm", "warming effects")
	if cover_up and not (is_instance_valid(LoadGate.cover) and LoadGate.cover.get("state") == "warming"): return
	var cam := get_viewport().get_camera_3d()
	if cam == null or not LoadGate.draws_allowed(): return
	_start(todo, cam)

func _start(todo: PackedStringArray, cam: Camera3D) -> void:
	_root = Node3D.new(); _root.name = "FxWarmDraw"; _root.top_level = true
	_root.transform = warm_xform(cam)                   # (placed BEFORE it enters the tree: never a frame at the origin)
	add_child(_root)
	_tiny = Node3D.new(); _tiny.name = "Tiny"; _tiny.scale = Vector3.ONE * TINY; _root.add_child(_tiny)
	_ids = todo
	var lay := warm_layer(cam)
	for id in todo:
		var mk: Callable = _makers[id]
		if not mk.is_valid(): continue                  # (its owner was freed before the warm: nothing to draw)
		var n = mk.call()
		if n is Node3D:
			(n as Node3D).name = "Warm_" + id.validate_node_name()
			(n as Node3D).top_level = false; (n as Node3D).transform = Transform3D()
			pin(n, lay)
			_tiny.add_child(n)
		elif n is Node: (n as Node).free()
	var l := OmniLight3D.new(); l.name = "WarmLight"; l.omni_range = 3.0; l.light_energy = 0.002; l.shadow_enabled = false
	_root.add_child(l)
	# …and a SHADOWED one (fire5a: the strongest pool light casts shadows ≥ LIGHT_SHADOW_HEAT — its first switch-on builds the
	# omni shadow pass for every caster in range; built here instead, under the cover)
	var ls := OmniLight3D.new(); ls.name = "WarmShadowLight"; ls.omni_range = 3.0; ls.light_energy = 0.002; ls.shadow_enabled = true
	ls.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID      # (rbfire-1114) the same mode as fire_casts' pool lights (DP pipeline warmed)
	ls.position = Vector3(0.3, 0.2, 0.0); _root.add_child(ls)
	var ss := SpotLight3D.new(); ss.name = "WarmShadowSpot"; ss.spot_range = 3.0; ss.light_energy = 0.002; ss.shadow_enabled = true   # (9HF-31) the
	ss.position = Vector3(-0.3, 0.2, 0.0); _root.add_child(ss)                                                                    #  weapon light's shadow pass
	_c0 = _compiles(); _t0 = Time.get_ticks_msec()
	LoadGate.draw_begin()

func _finish() -> void:
	warm_ms = Time.get_ticks_msec() - _t0
	compiles_in_warm = _compiles() - _c0
	keep_materials(_root)
	_root.queue_free(); _root = null; _tiny = null
	LoadGate.draw_end()
	for id in _ids: if not (id in done_ids): done_ids.append(id)
	if pending().is_empty(): LoadGate.release("fxwarm")

## every material a warm tree draws with (overrides, overlays, mesh surfaces, particle process + draw passes) → kept (+ its
## shader built now if it wasn't). Returns how many new ones were kept.
static func keep_materials(root: Node) -> int:
	var found: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var meshes: Array = []
		if n is GeometryInstance3D:
			found.append((n as GeometryInstance3D).material_override); found.append((n as GeometryInstance3D).material_overlay)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			for i in mi.get_surface_override_material_count(): found.append(mi.get_surface_override_material(i))
			meshes.append(mi.mesh)
		if n is GPUParticles3D:
			var gp := n as GPUParticles3D
			found.append(gp.process_material)
			for i in gp.draw_passes: meshes.append(gp.get_draw_pass_mesh(i))
		if n is CPUParticles3D: meshes.append((n as CPUParticles3D).mesh)
		for m in meshes:
			if m is Mesh:
				for i in (m as Mesh).get_surface_count(): found.append((m as Mesh).surface_get_material(i))
				if m is PrimitiveMesh: found.append((m as PrimitiveMesh).material)
	var added := 0
	for mat in found:
		if mat is Material and not kept.has(mat):
			(mat as Material).get_rid()                    # (a BaseMaterial3D builds its shader here if it hadn't yet)
			kept.append(mat); added += 1
	return added

static func _compiles() -> int:
	var n := 0
	for k in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += RenderingServer.get_rendering_info(k)
	return n

static func describe() -> Dictionary:
	return {"registered": _makers.keys(), "done": Array(done_ids), "pending": Array(pending()), "warm_ms": warm_ms, "compiles_in_warm": compiles_in_warm, "kept": kept.size()}
