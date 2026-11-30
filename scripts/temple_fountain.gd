extends Node3D
## THE WATER TEMPLE'S CENTREPIECE — a FREEZING FOUNTAIN (fb8b-cross-1120, DK-D8-49, list: none). Iris's pitch, Zeke 11-18: "I like
## that one Iris… let's have that for the water temple": a huge intricate fountain that slowly FREEZES solid, then THAWS and
## flows again, on a loop. No separate ice centerpiece (ice lives in the water temple).
##
## Built MODULAR (skill modular-city-building): one carved BOWL module stamped per tier (a stone bowl + its water surface + a
## falling water SHEET off its rim + a ring of ICICLES under the rim), stacked on a fluted central column, crowned by a spire
## and a rising JET. It stands in the middle of the temple's infinite pool (water_temple._build_pool) — the pool itself stays
## liquid all the time (it is the temple's draw source; only the fountain freezes).
##
## THE LOOP is the world clock (unix time mod CYCLE_S): every peer sees the same phase with no networking at all.
##   FLOW (FLOW_S) → FREEZING (FREEZE_S: the ice creeps DOWN from the jet, tier by tier, the sheets stop, icicles grow) →
##   FROZEN (FROZEN_S: solid ice, everything still) → THAWING (THAW_S: it melts UP from the pool, icicles shrink, water runs).
## cycle_state(t) is the pure maths (unit/temple_fountain_unit); the node only applies it (≤ 10 Hz while anyone is near).
## Cost: the stone is ONE merged mesh + one collider set (the column + the lowest bowl, so nobody walks through it); water
## parts are a handful of MeshInstances that swap between ONE water and ONE ice material (no new shader pipelines).
const FX := preload("res://scripts/water_fx.gd")
const FallShader := preload("res://scripts/water_fall.gdshader")   ## (8C water8c-1121) the running water: sheets fall, the jet rises
const FLOW_SFX := "res://assets/sfx/soundpass/water_powers/water_fountain_loop.ogg"   ## (8C) the running fountain's sound (ASSETS.md)
## (kick8c-1121, Zeke 11-21: "the fountain flowing with SOFT, QUIET sounds") a background TRICKLE, not a roar: was −6 dB, full level
## within 6 m and audible to 45 m (the whole temple). Now ≈ −20 dB heard at the pool's edge (3 m), ≈ −33 dB across the temple (15 m),
## gone past 22 m, and its hiss rolled off (a soft, low-passed burble). GUARD: water8c_flow_unit S4 (a dB ceiling).
const FLOW_SFX_DB := -16.0             ## [tune] the loop's level at full flow, within FLOW_SFX_UNIT
const FLOW_SFX_UNIT := 2.0             ## [tune] full level within this (m) …
const FLOW_SFX_MAX_M := 22.0           ## … gone past this
const FLOW_SFX_LOWPASS_HZ := 2500.0    ## [tune] soft: the high hiss rolled off (Godot's attenuation filter, growing with distance)

const FLOW_S := 40.0                   ## [tune] s flowing
const FREEZE_S := 20.0                 ## [tune] s to freeze solid (top → bottom)
const FROZEN_S := 20.0                 ## [tune] s frozen solid
const THAW_S := 20.0                   ## [tune] s to thaw (bottom → top)
const CYCLE_S := FLOW_S + FREEZE_S + FROZEN_S + THAW_S
const TIERS := [[1.55, 1.15], [1.05, 2.15], [0.62, 3.0]]   ## [tune] the bowls: [radius m, rim height m] bottom → top
const COLUMN_R := 0.32
const BOWL_H := 0.32                   ## a bowl's depth under its rim (stone)
const BOWL_FLOOR := 0.08               ## (temple9) the bowl's stone floor this far under the rim: the water (rim − 0.015) sits OVER it
const LIP_IN := 0.1                    ## (temple9) the lip ring's inner radius = r − this (it hides the water's edge)
const FLUTE_R := 0.05
const FLUTE_TOP := 3.1                 ## the flutes run 0.5 → 3.1 m (a 2.6 m flute centred at 1.8)
const SPIRE_TOP := 4.1                 ## the stone spire's tip
const JET_TOP := 5.2                   ## the water jet's top (above the spire)
const ICICLES_PER := 14                ## icicles round each rim
const ICICLE_LEN := 0.55               ## [tune] a full-grown icicle under the bottom rim (smaller tiers ×0.8 each)
const LOOK_HZ := 10.0
const NEAR_M := 60.0                   ## animate only within this of the local player

var parts := []                        ## [{node, rank (0 = the jet … 1 = the lowest sheet), kind}]
var icicles := []                      ## [{node, rank, len}]
## (rb8d-1121, DK-8D-3) every icicle = an instance of ONE MultiMesh ("Icicles"): the icicle NODES keep their scale/position/
## visibility exactly as before (tests read them) but draw nothing themselves (layers 0); apply() copies them into the batch.
## They were 14 per tier × 3 = up to 42 separate draws at the water gate once the fountain froze.
var icicles_mm: MultiMeshInstance3D
var _ic_mesh: CylinderMesh
const PowerTemple := preload("res://scripts/power_temple.gd")     ## (its static mm_xf: a batch write + the CPU mirror)
var state := {}                        ## the last applied cycle_state
var test_t = null                      ## tests: a fixed cycle time instead of the clock
var _water_m: Material                ## (8C) the running water: a ShaderMaterial on water_fall.gdshader (was a still StandardMaterial3D)
var _ice_m: Material
var flow_sfx: AudioStreamPlayer3D = null   ## (8C) the running water's loop (null headless); its level follows how much is still water
var flow_level := 0.0                  ## (8C, tests) 0 silent (frozen solid) … 1 everything runs
var _acc := 0.0

## the pure cycle: t (s, any) → {state: flow|freezing|frozen|thawing, ice: 0..1 how much of the fountain is ice (1 = solid),
## phase_t: s into the state}
static func cycle_state(t: float) -> Dictionary:
	var c := fposmod(t, CYCLE_S)
	if c < FLOW_S: return {"state": "flow", "ice": 0.0, "phase_t": c}
	c -= FLOW_S
	if c < FREEZE_S: return {"state": "freezing", "ice": c / FREEZE_S, "phase_t": c}
	c -= FREEZE_S
	if c < FROZEN_S: return {"state": "frozen", "ice": 1.0, "phase_t": c}
	c -= FROZEN_S
	return {"state": "thawing", "ice": 1.0 - c / THAW_S, "phase_t": c}

## is a part of this rank ice at coverage `ice`? ONE rule both ways: ice while ice > its rank. Freezing raises `ice` 0 → 1, so the
## TOP (rank 0) turns first and the ice creeps DOWN; thawing lowers it 1 → 0, so the BOTTOM (rank 1) frees first — it melts UP.
static func part_frozen(rank: float, ice: float) -> bool:
	return ice > rank + 1e-6

static func now_t() -> float: return Time.get_unix_time_from_system()

func _ready() -> void:
	name = "FreezingFountain" if name == "" or name.begins_with("@") else name
	var wm := ShaderMaterial.new(); wm.shader = FallShader          # (8C) running water — instance uniforms `flow` + `span` per part
	wm.set_shader_parameter("tint", Color(0.45, 0.72, 0.95, 0.55))
	_water_m = wm
	_ice_m = FX.ice_material()
	if OS.get_environment("SHOT_FOUNTAIN_T") != "": test_t = float(OS.get_environment("SHOT_FOUNTAIN_T"))   # (stills) pin the phase
	_build()
	_build_icicle_batch()
	_make_sound()
	apply(cycle_state(_t()))

## (8C water8c-1121, Zeke VR 11-21: "add FLOWING-WATER SOUNDS") one looping voice at the fountain: full while it flows, fading
## with the freeze (the share of parts still water), silent frozen solid. CC-BY 3.0 "Stream Sounds" by kurt (ASSETS.md).
func _make_sound() -> void:
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(FLOW_SFX): return
	var st = load(FLOW_SFX)
	if st is AudioStreamOggVorbis: (st as AudioStreamOggVorbis).loop = true
	flow_sfx = AudioStreamPlayer3D.new(); flow_sfx.name = "FlowSound"; flow_sfx.stream = st
	flow_sfx.unit_size = FLOW_SFX_UNIT; flow_sfx.max_distance = FLOW_SFX_MAX_M; flow_sfx.volume_db = FLOW_SFX_DB
	flow_sfx.attenuation_filter_cutoff_hz = FLOW_SFX_LOWPASS_HZ   # (kick8c-1121) soft
	flow_sfx.position = Vector3(0, 1.4, 0)
	add_child(flow_sfx)

func _t() -> float: return float(test_t) if test_t != null else now_t()

func _build() -> void:
	var stone := PBR.mat("marble", 1.0, Color(0.78, 0.8, 0.84))
	var meshes := []
	# the fluted column (8 flutes) + base drum, the spire on top
	meshes.append([_cyl(COLUMN_R + 0.12, COLUMN_R + 0.2, 0.5, 16), Transform3D(Basis(), Vector3(0, 0.25, 0))])
	meshes.append([_cyl(COLUMN_R, COLUMN_R, SPIRE_TOP - 0.5, 16), Transform3D(Basis(), Vector3(0, 0.5 + (SPIRE_TOP - 0.5) * 0.5, 0))])
	for i in 8:
		var a := TAU * i / 8.0
		meshes.append([_cyl(0.05, 0.05, 2.6, 6), Transform3D(Basis(), Vector3(cos(a) * COLUMN_R, 1.8, sin(a) * COLUMN_R))])
	meshes.append([_cyl(0.02, COLUMN_R * 0.8, 0.7, 12), Transform3D(Basis(), Vector3(0, SPIRE_TOP + 0.05, 0))])
	var n := TIERS.size()
	for ti in n:
		var r: float = TIERS[ti][0]; var y: float = TIERS[ti][1]
		# (temple9-1123, DK-9-S, Zeke VR 11-22 22:17:34 "from below it looks like water inside, but up there NO water pooling") the
		# bowl was a SOLID cone whose top cap stood at the rim — 3.5 cm ABOVE the water surface: the water was buried in the stone.
		# Now a shallow bowl (its floor BOWL_FLOOR under the rim) + a thick carved lip ring: the pooled water shows from above.
		meshes.append([_cyl(r, r * 0.55, BOWL_H - BOWL_FLOOR, 32), Transform3D(Basis(), Vector3(0, y - BOWL_FLOOR - (BOWL_H - BOWL_FLOOR) * 0.5, 0))])   # the bowl
		meshes.append([_torus(r - LIP_IN, r + 0.04), Transform3D(Basis(), Vector3(0, y - 0.02, 0))])            # its carved lip
		meshes.append([_cyl(r * 0.3, COLUMN_R + 0.06, 0.4, 16), Transform3D(Basis(), Vector3(0, y - 0.5, 0))])   # the bracket under it
		for k in 6:                                                                                              # scroll brackets
			var a := TAU * (k + 0.5) / 6.0
			var b := Basis(Vector3.UP, -a) * Basis(Vector3.RIGHT, deg_to_rad(35))
			meshes.append([_box(Vector3(0.08, 0.5, 0.06)), Transform3D(b, Vector3(cos(a) * r * 0.55, y - 0.38, sin(a) * r * 0.55))])
	var mi := MeshInstance3D.new(); mi.name = "FountainStone"; mi.mesh = _merge(meshes); mi.material_override = stone
	add_child(mi)
	# (int9a-1123) temple9 + solid9 both rebuilt these colliders; kept solid9's hulls FROM THE DRAWN MESHES (look = solid by
	# construction, so temple9's shallower bowls/lip are matched automatically) — guards: temple_fountain_unit L1/L2 + solid_audit.
	# colliders (solid9-1123, DK-9-S, Zeke VR 11-22 22:18: "the thing that stops your hands needs to be MAPPED to what the solid
	# thing is" — the old two cylinders were a column 20 cm FATTER than the stone + a SOLID drum the full rim width under the lowest
	# bowl, which tapers to half that: ~0.3–0.7 m of invisible stone under it; the upper bowls had none). Now every stone piece gets
	# its OWN convex hull from the very mesh drawn (a frustum's hull IS the frustum); the carved lips (tori — a hull would lid the
	# basin) are split into LIP_SLICES hulls round the ring. Built off-tree, added once (Jolt compound: godot-engine-pitfalls §15).
	# GUARD: solid_audit (vr.sh test solid) + fountain_solid_unit.
	var sb := StaticBody3D.new(); sb.name = "FountainBody"; sb.collision_layer = 1; sb.collision_mask = 0
	for e in meshes:
		for pts in hull_pieces(e[0] as Mesh, e[1] as Transform3D):
			var cs := CollisionShape3D.new(); var cv := ConvexPolygonShape3D.new(); cv.points = pts; cs.shape = cv; sb.add_child(cs)
	add_child(sb)
	body = sb
	# water: the jet (rank 0) RISES; at its top it opens into an UMBRELLA of arcs that PEAK and FALL into the top bowl (rank 0, with
	# the jet); each bowl POOLS (its surface) and SPILLS over its lip in ballistic streams that land IN the next bowl down (or the
	# pool) — temples8d-1121, Zeke VR 11-21 21:36: "the top only goes UP, it never arcs back down" + "each layer just looks like flat
	# CURTAINS" (the old full-circle sheet off every rim). Every falling stream is a REAL ballistic path (paths: the tests check it
	# lands inside the basin below, at its surface).
	var jet := _water_part(_cyl(0.06, 0.12, JET_TOP - (SPIRE_TOP + 0.3), 8, true, 8), Vector3(0, (JET_TOP + SPIRE_TOP + 0.3) * 0.5, 0), "Jet", 1.0, JET_TOP - (SPIRE_TOP + 0.3))
	parts.append({"node": jet, "rank": 0.0, "kind": "jet"})
	var top_ti := n - 1
	var top_surf := basin_surface_y(top_ti)
	var arcs := []
	for k in APEX_ARCS:
		var a := TAU * (k + 0.5) / APEX_ARCS
		arcs.append(arc_path(Vector3(cos(a) * APEX_R0, JET_TOP, sin(a) * APEX_R0), Vector3(cos(a), 0, sin(a)) * APEX_VH, APEX_VY, top_surf))
	var apex := _stream_part(arcs, "ApexArcs", 0.03)
	parts.append({"node": apex, "rank": 0.0, "kind": "arc"})
	paths.append({"from": "jet", "to": top_ti, "pts": arcs})
	for j in n:
		var ti := n - 1 - j                                        # top bowl first
		var r: float = TIERS[ti][0]; var y: float = TIERS[ti][1]
		var rank_s := (float(j) + 0.5) / float(n)
		var surf := _water_part(_cyl(r - 0.07, r - 0.07, 0.04, 32), Vector3(0, y - 0.035, 0), "Surface%d" % ti, 0.0, r)
		# (temple9-1123, DK-9-S, Zeke 22:18:04 "the fountain water should use the NORMAL water physics — splash, move it around") each
		# basin IS water: a fountain_water.gd body (group water_body: draw / splash / swim / buoyancy) under its surface while it
		# runs; FROZEN it leaves the water and its ICE is solid (a collider the size of the surface — Zeke 22:17:49 "it should stop
		# my hand")
		var wb := Node3D.new(); wb.set_script(load("res://scripts/fountain_water.gd")); wb.name = "BasinWater%d" % ti
		wb.set("radius", r - LIP_IN); wb.set_meta("label", "fountain basin %d" % ti)
		add_child(wb); wb.position = Vector3(0, basin_surface_y(ti) - 0.32, 0)        # water_tub.LEVEL: the surface 0.32 m above the node
		var isb := StaticBody3D.new(); isb.name = "BasinIce%d" % ti; isb.collision_layer = 1; isb.collision_mask = 0
		var ics := CollisionShape3D.new(); var icy := CylinderShape3D.new(); icy.radius = r - 0.07; icy.height = 0.04; ics.shape = icy
		ics.position = Vector3(0, y - 0.035, 0); ics.disabled = true; isb.add_child(ics); add_child(isb)
		parts.append({"node": surf, "rank": rank_s - 0.25 / n, "kind": "surface", "water": wb, "ice": ics})
		# the spill: SPILLS streams over the lip, landing inside the next basin (a tier or the pool) — never a full curtain
		var land_r: float = (float(TIERS[ti - 1][0]) - 0.22) if ti > 0 else POOL_LAND_R
		var land_y: float = basin_surface_y(ti - 1) if ti > 0 else POOL_SURF_Y
		var start := r + 0.05
		var drop := y - land_y
		var tt := sqrt(2.0 * drop / 9.8)
		var vh := (land_r - start) / tt
		var sp := []
		for k in SPILLS:
			var a := TAU * (k + 0.5 + 0.5 * ti) / SPILLS
			var d := Vector3(cos(a), 0, sin(a))
			sp.append(arc_path(d * start + Vector3(0, y - 0.01, 0), d * vh, 0.15, land_y))
		var spill := _stream_part(sp, "Spill%d" % ti, 0.032, 2.2)
		parts.append({"node": spill, "rank": rank_s + 0.25 / n, "kind": "spill"})
		paths.append({"from": ti, "to": ti - 1, "pts": sp})
		var ilen := ICICLE_LEN * pow(0.8, ti)
		for k in ICICLES_PER:
			var a := TAU * (k + 0.37 * ti) / ICICLES_PER
			var ic := MeshInstance3D.new(); ic.name = "Icicle%d_%d" % [ti, k]
			if _ic_mesh == null:
				_ic_mesh = CylinderMesh.new(); _ic_mesh.top_radius = 0.045; _ic_mesh.bottom_radius = 0.0; _ic_mesh.height = 1.0; _ic_mesh.radial_segments = 6; _ic_mesh.rings = 1
			ic.mesh = _ic_mesh; ic.material_override = _ice_m; ic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ic.layers = 0                  # (rb8d-1121) drawn by the Icicles MultiMesh (1 draw for all 42, was 1 each)
			ic.position = Vector3(cos(a) * (r + 0.03), y - 0.02, sin(a) * (r + 0.03))
			add_child(ic)
			icicles.append({"node": ic, "rank": rank_s, "len": ilen * (0.7 + 0.3 * fposmod(k * 0.618, 1.0)), "top": ic.position.y})

	_build_ice_bodies()

# ---------------------------------------------------------------- (solid9-1123) the ICE is solid, the water is not
## Zeke VR 11-22 22:17: "can't interact with the fountain ICE — it should stop my hand". Every water part gets its own static
## body shaped from ITS mesh (convex pieces: a surface disc, the jet, each stream cut into short hulls); apply() switches its
## layer: frozen ⇒ WORLD (hands, props, bodies stop on it), water ⇒ 0 (you reach into it). A layer switch never rebuilds the
## compound. The water's own non-solid state is marked with meta "non_solid" for the solid audit.
const STREAM_CHUNK := 4                ## path rows per stream hull
func _build_ice_bodies() -> void:
	for p in parts:
		var mi: MeshInstance3D = p.node
		mi.set_meta("non_solid", "flowing water (you reach into it; solid when frozen)")
		if p.has("water"): continue                                # (int9a) a basin's ice is temple9's BasinIce (L3 hits it by name)
		var b := StaticBody3D.new(); b.name = "Ice_" + mi.name; b.collision_layer = 0; b.collision_mask = 0
		var pieces: Array = stream_hulls(mi.mesh, PATH_N + 1) if mi.has_meta("segs") else hull_pieces(mi.mesh, Transform3D())
		for pts in pieces:
			var cs := CollisionShape3D.new(); var cv := ConvexPolygonShape3D.new(); cv.points = pts; cs.shape = cv; b.add_child(cs)
		mi.add_child(b)                                            # (follows the part: its own transform)
		p["body"] = b
		mi.set_meta("non_solid", "flowing water (you reach into it; solid when frozen)")

## convex pieces of a drawn mesh: a torus → LIP_SLICES slices round its ring; anything else → one hull
const LIP_SLICES := 32                ## (a slice's hull bridges its inner chord: 32 ⇒ ≤ 7 mm sag on the 1.55 m lip)
static func hull_pieces(m: Mesh, xf: Transform3D) -> Array:
	var v: PackedVector3Array = (m as PrimitiveMesh).get_mesh_arrays()[Mesh.ARRAY_VERTEX] if m is PrimitiveMesh else m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if not (m is TorusMesh):
		var pts := PackedVector3Array()
		for q in v: pts.append(xf * q)
		return [pts]
	var out := []
	for k in LIP_SLICES:
		var a0 := TAU * k / LIP_SLICES - 0.02; var a1 := TAU * (k + 1) / LIP_SLICES + 0.02
		var pts := PackedVector3Array()
		for q in v:
			var a := fposmod(atan2(q.z, q.x), TAU)
			if (a >= a0 and a <= a1) or (k == 0 and a >= TAU - 0.02) or (k == LIP_SLICES - 1 and a <= 0.02): pts.append(xf * q)
		if pts.size() >= 4: out.append(pts)
	return out

## a _stream_part mesh: per stream `rows` rings of (8 + 1) vertices → a hull per STREAM_CHUNK rows (overlapping by one ring)
static func stream_hulls(m: Mesh, rows: int) -> Array:
	var v: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var ring := 9
	var per := rows * ring
	var out := []
	for s0 in range(0, v.size() - per + 1, per):
		var i := 0
		while i < rows - 1:
			var j := mini(i + STREAM_CHUNK, rows - 1)
			out.append(v.slice(s0 + i * ring, s0 + (j + 1) * ring))
			i = j
	return out

# ---------------------------------------------------------------- (temples8d-1121) the falling water: ballistic streams
const APEX_ARCS := 8                   ## [tune] the umbrella's streams off the jet's top
const APEX_VY := 2.6                   ## [tune] m/s still rising at the jet top ⇒ the arcs PEAK ~0.35 m above it, then fall
const APEX_VH := 0.395                 ## [tune] m/s outward ⇒ ≥ 0.40 m out while level with the column + spire, landing ~0.51 m out in the top bowl
const APEX_R0 := 0.12                  ## the umbrella opens from the jet top's rim
const SPILLS := 8                      ## [tune] spill streams over each bowl's lip
const POOL_LAND_R := 1.9               ## the lowest bowl's spill lands this far out in the temple pool (r 2.2)
const POOL_SURF_Y := 0.11              ## the temple pool's surface, fountain-local (water_temple: CURB_H − 0.05 − the 0.02 lift)
const PATH_N := 24                     ## points along a stream
var paths := []                        ## tests: [{from (tier | "jet"), to (tier, −1 = the pool), pts: [PackedVector3Array]}]

## a tier's pooled surface height (fountain-local)
static func basin_surface_y(ti: int) -> float:
	return float(TIERS[ti][1]) - 0.035 + 0.02

## a ballistic stream: from p0 with horizontal velocity vh + vertical vy, under gravity, until it comes DOWN to y_end
static func arc_path(p0: Vector3, vh: Vector3, vy: float, y_end: float) -> PackedVector3Array:
	var tt := (vy + sqrt(vy * vy + 2.0 * 9.8 * maxf(p0.y - y_end, 0.0))) / 9.8
	var out := PackedVector3Array()
	for i in PATH_N + 1:
		var t := tt * float(i) / PATH_N
		out.append(p0 + vh * t + Vector3(0, vy * t - 4.9 * t * t, 0))
	return out

## ONE mesh for a set of streams (1 draw): a tube along each path, UV.y 0 → 1 from leaving to landing, UV.x round it; flat =
## how much wider than thick (a spill over a lip is a ribbon)
func _stream_part(list: Array, nm: String, r: float, flat := 1.0) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	var span := 0.0
	for pts in list:
		var path: PackedVector3Array = pts
		var L := 0.0
		for i in range(1, path.size()): L += path[i].distance_to(path[i - 1])
		span = maxf(span, L)
		var acc := 0.0
		for i in path.size():
			if i > 0: acc += path[i].distance_to(path[i - 1])
			var tg := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
			var side := tg.cross(Vector3.UP); if side.length() < 0.01: side = Vector3.RIGHT
			side = side.normalized(); var up := side.cross(tg).normalized()
			var rr := r * (1.0 - 0.35 * float(i) / float(path.size() - 1))       # it thins as it falls
			for k in sides + 1:
				var a := TAU * float(k) / sides
				var off := side * cos(a) * rr * flat + up * sin(a) * rr
				st.set_normal((side * cos(a) / flat + up * sin(a)).normalized()); st.set_uv(Vector2(float(k) / sides, acc / maxf(L, 0.001)))
				st.add_vertex(path[i] + off)
	# indices: per stream, rows of (sides + 1)
	var ofs := 0
	for pts in list:
		var cnt: int = (pts as PackedVector3Array).size()
		for i in cnt - 1:
			for k in sides:
				var a0 := ofs + i * (sides + 1) + k; var a1 := a0 + 1; var b0 := a0 + sides + 1; var b1 := b0 + 1
				st.add_index(a0); st.add_index(b0); st.add_index(a1)
				st.add_index(a1); st.add_index(b0); st.add_index(b1)
		ofs += cnt * (sides + 1)
	var p := _water_part(st.commit(), Vector3.ZERO, nm, 2.0, span)
	p.set_meta("segs", PATH_N)
	return p

func _water_part(m: Mesh, at: Vector3, nm: String, flow := -1.0, span := 1.0) -> MeshInstance3D:
	var p := MeshInstance3D.new(); p.name = nm; p.mesh = m; p.position = at
	p.material_override = _water_m; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.set_instance_shader_parameter("flow", flow); p.set_instance_shader_parameter("span", span)   # (8C) which way it runs
	add_child(p)
	return p

## apply a cycle state: every water part is water or ice by its rank; icicles grow with the freeze; flowing water scrolls
func apply(cs: Dictionary) -> void:
	state = cs
	var ice := float(cs.ice)
	var running := 0
	for p in parts:
		var fr := part_frozen(float(p.rank), ice)
		var mi: MeshInstance3D = p.node
		mi.material_override = _ice_m if fr else _water_m
		p.frozen = fr
		if p.has("water"):                                          # (temple9) a basin: water while it runs, solid ice when frozen
			var wn: Node = p.water
			if fr and wn.is_in_group("water_body"): wn.remove_from_group("water_body")
			elif not fr and not wn.is_in_group("water_body"): wn.add_to_group("water_body")
			(p.ice as CollisionShape3D).set_deferred("disabled", not fr)
		if p.has("body"):                                          # (solid9-1123) the ice is solid, the water is not
			(p.body as StaticBody3D).collision_layer = 1 if fr else 0
		if fr: mi.remove_meta("non_solid")                         # (int9a) every part, basins (BasinIce) included
		else: mi.set_meta("non_solid", "flowing water (you reach into it; solid when frozen)")
		if not fr: running += 1
	flow_level = float(running) / float(maxi(parts.size(), 1))         # (8C) the sound follows the water still running
	if flow_sfx != null:
		if flow_level <= 0.01:
			if flow_sfx.playing: flow_sfx.stop()
		else:
			flow_sfx.volume_db = FLOW_SFX_DB + linear_to_db(flow_level)
			if not flow_sfx.playing: flow_sfx.play()
	for ic in icicles:
		var grow := clampf((ice - float(ic.rank) + 0.15) / 0.3, 0.0, 1.0)   # grows as the ice reaches its rim, shrinks as it leaves
		var l := float(ic.len) * grow
		var n: MeshInstance3D = ic.node
		n.visible = l > 0.02
		n.scale = Vector3(1.0, maxf(l, 0.001), 1.0)
		n.position.y = float(ic.top) - l * 0.5
	_sync_icicles()

func _build_icicle_batch() -> void:
	if icicles.is_empty(): return
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = _ic_mesh; mm.instance_count = icicles.size()
	icicles_mm = MultiMeshInstance3D.new(); icicles_mm.multimesh = mm; icicles_mm.name = "Icicles"; icicles_mm.material_override = _ice_m
	icicles_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Solid.non_solid(icicles_mm, "the icicles (≤ 4.5 cm cones that GROW and SHRINK every cycle — no collider yet; open question for Zeke)")
	add_child(icicles_mm)

## the batch = the icicle nodes now (a hidden one = zero scale); the nodes are the fountain's direct children
func _sync_icicles() -> void:
	if icicles_mm == null: return
	for i in icicles.size():
		var n: Node3D = icicles[i].node
		PowerTemple.mm_xf(icicles_mm, i, n.transform if n.visible else Transform3D(Basis.from_scale(Vector3.ZERO), n.position))   # (+ CPU mirror)

## how many water parts are ice right now (tests)
func frozen_count() -> int:
	var c := 0
	for p in parts: if bool(p.get("frozen", false)): c += 1
	return c

func _process(dt: float) -> void:
	_acc += dt
	if _acc < 1.0 / LOOK_HZ: return
	_acc = 0.0
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam != null and cam.global_position.distance_to(global_position) > NEAR_M and test_t == null: return
	apply(cycle_state(_t()))                                       # (8C: the water's motion is the shader's — water_fall.gdshader)

# ---------------------------------------------------------------- (temple9) collider helpers
var body: StaticBody3D = null          ## (tests) the stone's colliders
## a frustum (a CylinderMesh's shape: top radius, bottom radius, height) as an exact convex shape — 24 sides, circumscribed
static func _frustum(top: float, bottom: float, h: float) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	var k := 1.0 / cos(PI / 24.0)
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(Vector3(cos(a) * bottom * k, -h * 0.5, sin(a) * bottom * k)); pts.append(Vector3(cos(a) * top * k, h * 0.5, sin(a) * top * k))
	var c := ConvexPolygonShape3D.new(); c.points = pts; c.margin = 0.001
	return c
func _shape(sb: StaticBody3D, sh: Shape3D, at: Vector3, nm: String) -> void:
	var cs := CollisionShape3D.new(); cs.shape = sh; cs.position = at; cs.name = nm; sb.add_child(cs)

# ---------------------------------------------------------------- mesh helpers
static func _cyl(top: float, bottom: float, h: float, segs: int, caps := true, rings := 1) -> CylinderMesh:
	var m := CylinderMesh.new(); m.top_radius = top; m.bottom_radius = bottom; m.height = h; m.radial_segments = segs; m.rings = rings
	m.cap_top = caps; m.cap_bottom = caps
	return m
static func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new(); m.inner_radius = inner; m.outer_radius = outer; m.rings = 32; m.ring_segments = 8
	return m
static func _box(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new(); m.size = s
	return m
static func _merge(list: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in list: st.append_from(e[0] as Mesh, 0, e[1] as Transform3D)
	return st.commit()
