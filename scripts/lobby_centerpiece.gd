extends Node3D
## THE AURELION LOBBY CENTERPIECE (lobby5b-1114, DK-28 — Zeke 11-13 VR, deploy #5): SONIC-1 suspended in a BEAM OF LIGHT,
## under a field of hanging LIGHT RINGS that RIPPLE when people walk under them (Iris's ideas 2 + 3 combined, Zeke's pick).
## Research (research/corporate_lobby_layout_2026-11-13.md §1.4): the showpiece sits ON the door → reception sightline, never
## in the walking line — paths split round its plinth and meet again at the desk (Comcast's atrium, Apple Park's model).
## One motif for the brand: the RING (a sound wave + a light ring at once).
##
## PIECES (all built here, the tower places this node at the old sound-bar sculpture's spot):
##   PLINTH   a dark stone disc (r PLINTH_R) with a gold lens ring; its collider is a CYLINDER (a primitive: you can't walk
##            into the beam's base — the hard-light glass round SONIC-1 stops hands)
##   BEAM     a soft additive column of warm light from the lens to the ceiling's emitter ring (no collider, no shadow)
##   SONIC-1  Zeke's model (props/sonic_cannon, CC BY 4.0 — ASSETS.md) at SONIC_SCALE, floating in the beam at FLOAT_Y,
##            turning slowly + breathing up/down; display only (no collider; a hard-light glass cylinder round it is solid)
##   RINGS    RING_N concentric gold tori hung from the ceiling over the plinth and the paths round it — ONE mesh (one
##            draw). Ripple: a person whose head is under the ring field starts a WAVE at the ring above them; it runs out
##            and in along the rings (each ring dips + brightens as the wave passes, then settles). Same on every client
##            (driven by everyone's heads, which every client has) — no network messages.
## COST: 1 draw (the rings: one mesh) + the beam (1) + the plinth/emitter (merged into the tower's lobby batches by the tower) +
## SONIC-1's own meshes (drawn ≤ 60 m: a monument, sonicmono-1114). The ripple runs only while the local camera is within ANIM_RANGE.

const PLINTH_R := 2.05                 ## (sonicmono-1114) the monument's footprint: its edge + a body stays clear of the visitor
                                      ## route 2.4 m out (LB4: x −3.4 past the desk front)
const PLINTH_H := 0.2
const GLASS_R := 1.85                 ## the hard-light cylinder round SONIC-1 (solid: hands + props stop at it) — wider than the
                                      ## monument's turning half-diagonal (1.68 m at 7.5×)
const GLASS_H := 3.9                  ## from the plinth top to over the monument's crown (+ its breathing)
const FLOAT_Y := 2.6                  ## SONIC-1's centre above the floor: the monument's underside at ~1.5 m, its top ~3.7 m
const SONIC_SCALE := 7.5              ## ★ (sonicmono-1114, Zeke 11-14) a MONUMENT, not the real 0.4 m pistol: 7.5× = 3.0 m long,
                                      ## 2.25 m tall — picked by eye from stills at the door + the desk (6× read small from the door). DISPLAY ONLY: the playable SONIC-1
                                      ## (props/armory) is its own scene + colliders and is never scaled by this.
const BOB := 0.08                     ## the breathing (m)
const BEAM_R := 1.55                  ## the light column the monument floats in (its top flares 1.25×)
const RING_N := 6
const RING_R0 := 2.4                  ## the innermost ring's radius; each next one RING_DR further out
const RING_DR := 0.75
const RING_Y := 5.8                   ## the rings' rest height: over the monument's crown (~3.8 m), the ceiling at 11.4 m
const RING_DY := 0.2                  ## each outer ring hangs a little lower (a shallow dish of light)
const RING_T := 0.06                  ## tube radius
const RIPPLE_AMP := 0.35              ## how far a ring dips as the wave passes (m)
const RIPPLE_SPEED := 2.6             ## the wave's speed along the rings (rings / s)
const RIPPLE_DECAY := 1.6             ## the wave fades with this rate (1/s)
const ANIM_RANGE := 45.0
const SONIC_PATH := "res://props/sonic_cannon/sonic_cannon.glb"
const GOLD := Color(1.0, 0.78, 0.35)

var ceiling_y := 11.4                 ## set by the tower before add_child (its LOBBY_H − the slab)
var rings: MeshInstance3D
var beam: MeshInstance3D
var sonic: Node3D
var waves: Array = []                 ## [{t0, ring}] the running ripples (tests read it)
var _under := {}                      ## person key -> ring index they're under (a wave starts on ENTERING a ring's band)
var _t := 0.0
var ring_y_now: PackedFloat32Array = PackedFloat32Array()   ## (tests) each ring's height this frame

func _ready() -> void:
	name = "LobbyCenterpiece"
	_build_beam()
	_build_rings()
	_build_sonic()
	_build_glass()
	ring_y_now.resize(RING_N)
	_apply(0.0)

static func ring_radius(i: int) -> float:
	return RING_R0 + i * RING_DR

static func ring_rest_y(i: int) -> float:
	return RING_Y - i * RING_DY

## the ring a point (local x/z) is under, or −1 (the band ± half a step round each ring's radius)
static func ring_at(p: Vector2) -> int:
	var r := p.length()
	for i in RING_N:
		if absf(r - ring_radius(i)) <= RING_DR * 0.5: return i
	return -1

func _mat_glow(c: Color, e: float, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = Color(c.r, c.g, c.b, alpha); m.emission_enabled = true; m.emission = c
	m.emission_energy_multiplier = e; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.no_depth_test = false; m.disable_receive_shadows = true
	return m

func _build_beam() -> void:
	var cm := CylinderMesh.new(); cm.top_radius = BEAM_R * 1.25; cm.bottom_radius = BEAM_R; cm.height = ceiling_y - PLINTH_H
	cm.radial_segments = 24; cm.rings = 1; cm.cap_top = false; cm.cap_bottom = false
	beam = MeshInstance3D.new(); beam.name = "Beam"; beam.mesh = cm; beam.position = Vector3(0, PLINTH_H + cm.height * 0.5, 0)
	beam.material_override = _mat_glow(Color(1.0, 0.86, 0.6), 0.9, 0.16)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; beam.visibility_range_end = 80.0
	add_child(beam)

## the rings: ONE mesh of RING_N true tori (each its own radius, the same thin tube — a MultiMesh scaled one torus by r and
## stretched every tube r× wider: flat bands, wider than their colliders) — one draw; the ripple is a vertex shader (each
## vertex's ring index in UV2.x; `dips[i]` 0…1 moves ring i down by RIPPLE_AMP and brightens it), set per frame in _apply
const RING_SEGS := 72
const TUBE_SEGS := 6
const RING_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float dips[6];
uniform float amp = 0.35;
uniform vec3 gold = vec3(1.0, 0.78, 0.35);
varying float v_dip;
void vertex() {
	int i = clamp(int(UV2.x + 0.5), 0, 5);
	v_dip = dips[i];
	VERTEX.y -= v_dip * amp;
}
void fragment() {
	vec3 c = mix(gold, vec3(1.0, 0.95, 0.85), v_dip) * (1.0 + v_dip * 1.2);
	ALBEDO = c;
}
"""
var ring_mat: ShaderMaterial
static func ring_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in RING_N:
		var R := ring_radius(i); var y := ring_rest_y(i)
		var base := i * RING_SEGS * TUBE_SEGS
		for a in RING_SEGS:
			var th := TAU * a / RING_SEGS
			var dir := Vector3(cos(th), 0, -sin(th))
			for b in TUBE_SEGS:
				var ph := TAU * b / TUBE_SEGS
				var n := dir * cos(ph) + Vector3.UP * sin(ph)
				st.set_normal(n); st.set_uv2(Vector2(i, 0)); st.add_vertex(dir * R + n * RING_T + Vector3(0, y, 0))
		for a in RING_SEGS:
			for b in TUBE_SEGS:
				var a1 := (a + 1) % RING_SEGS; var b1 := (b + 1) % TUBE_SEGS
				var v00 := base + a * TUBE_SEGS + b; var v01 := base + a * TUBE_SEGS + b1
				var v10 := base + a1 * TUBE_SEGS + b; var v11 := base + a1 * TUBE_SEGS + b1
				for k in [v00, v01, v10, v10, v01, v11]: st.add_index(k)
	return st.commit()

func _build_rings() -> void:
	rings = MeshInstance3D.new(); rings.name = "Rings"; rings.mesh = ring_mesh()
	var sh := Shader.new(); sh.code = RING_SHADER
	ring_mat = ShaderMaterial.new(); ring_mat.shader = sh; ring_mat.set_shader_parameter("amp", RIPPLE_AMP)
	ring_mat.set_shader_parameter("gold", Vector3(GOLD.r, GOLD.g, GOLD.b))
	rings.material_override = ring_mat; rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; rings.visibility_range_end = 80.0
	rings.extra_cull_margin = RIPPLE_AMP + 0.1
	add_child(rings)
	_ring_colliders()

## HARD LIGHT (Zeke 11-13: light can be SOLID; holes H2 11-14 found the rings — 4 m up, 0.7 m apart — a 29 m² "floor" with no
## collider under it): each ring is solid at its REST height, a loop of thin primitive boxes (≈ 0.5 m each: the chord sags < the tube). The ripple's dip is
## the light moving INSIDE each box (a box spans rest … the deepest dip); a flyer who lands on a ring stands on its rest line.
const RING_SEG_M := 0.5
var ring_shapes := 0
func _ring_colliders() -> void:
	var sb := StaticBody3D.new(); sb.name = "RingsHardLight"; sb.set_meta("surface", "tempered_glass"); sb.set_meta("unbreakable", true)
	add_child(sb)
	for i in RING_N:
		var r := ring_radius(i); var n := maxi(16, int(ceil(TAU * r / RING_SEG_M)))
		var seg := TAU * r / n * 1.04
		for k in n:
			var a := TAU * (k + 0.5) / n
			# the box spans the ripple's whole travel (rest top … the deepest dip's bottom): the light is inside its collider at
			# every moment (holes H2 11-14 rerun caught a ring mid-dip 0.3 m under a rest-height-only collider), the top = rest
			var hgt := RING_T * 2.0 + RIPPLE_AMP
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(RING_T * 2.0, hgt, seg); cs.shape = bs
			cs.transform = Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * r, ring_rest_y(i) + RING_T - hgt * 0.5, -sin(a) * r))
			sb.add_child(cs); ring_shapes += 1

func _build_sonic() -> void:
	var ps = load(SONIC_PATH) if ResourceLoader.exists(SONIC_PATH) else null
	if not (ps is PackedScene): push_warning("[lobby] centerpiece: no %s" % SONIC_PATH); return
	sonic = (ps as PackedScene).instantiate(); sonic.name = "Sonic1"; sonic.set_meta("display_case", true)
	sonic.scale = Vector3.ONE * SONIC_SCALE
	add_child(sonic)
	for mi in sonic.find_children("*", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).visibility_range_end = 60.0   # (a monument: seen across the 25 m hall)
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# (the model's origin is its bottom-centre, 0.3 m tall at 1: centre it on the beam's axis at FLOAT_Y)
	sonic.position = Vector3(0, FLOAT_Y - 0.15 * SONIC_SCALE, 0)

## the hard-light glass round SONIC-1: a solid CYLINDER (primitive) from the plinth to over the model — hands + props stop at it
func _build_glass() -> void:
	var sb := StaticBody3D.new(); sb.name = "CenterGlass"; sb.set_meta("surface", "tempered_glass"); sb.set_meta("unbreakable", true)
	var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = GLASS_R; sh.height = GLASS_H
	cs.shape = sh; cs.position = Vector3(0, PLINTH_H + GLASS_H * 0.5, 0); sb.add_child(cs); add_child(sb)

## everyone's head (world): the local player + every remote avatar (Iris's bot too). Empty headless / offline-without-player.
func heads() -> Array:
	var out: Array = []
	var net = get_node_or_null("/root/Net")
	var w = net.get("world") if net != null else null
	if w != null and w.get("player") != null and w.player.has_method("get_pose"):
		out.append(["me", (w.player.get_pose()["head"] as Transform3D).origin])
	if net != null and net.get("_remotes") is Dictionary:
		for rid in net._remotes:
			var h: Vector3 = net._remote_head(rid)
			if h.is_finite(): out.append([rid, h])
	return out

## a person stepped under ring i (tests call it directly)
func poke(ring: int) -> void:
	waves.append({"t0": _t, "ring": ring})
	if waves.size() > 8: waves.pop_front()

func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam != null and cam.global_position.distance_to(global_position) > ANIM_RANGE: return
	for h in heads():
		var lp := to_local(h[1])
		var r := ring_at(Vector2(lp.x, lp.z)) if lp.y > -0.5 and lp.y < RING_Y else -1
		if r >= 0 and _under.get(h[0], -1) != r: poke(r)
		_under[h[0]] = r
	_apply(delta)

## the rings this frame: each one's height = rest − the sum of the waves passing it (a travelling Gaussian bump both ways from
## the ring it started at), its brightness up with the dip; SONIC-1 turns + breathes
func _apply(_delta: float) -> void:
	var keep: Array = []
	for wv in waves: if _t - float(wv.t0) < 4.0: keep.append(wv)
	waves = keep
	var dips := PackedFloat32Array(); dips.resize(6)
	for i in RING_N:
		var dip := 0.0
		for wv in waves:
			var age: float = _t - float(wv.t0)
			var front: float = age * RIPPLE_SPEED
			var d: float = absf(float(i - int(wv.ring)))
			dip += exp(-pow(d - front, 2.0) * 1.5) * exp(-age * RIPPLE_DECAY)
		dip = minf(dip, 1.0)
		var y := ring_rest_y(i) - dip * RIPPLE_AMP
		ring_y_now[i] = y
		dips[i] = dip
	ring_mat.set_shader_parameter("dips", dips)
	if sonic != null:
		sonic.rotation.y = fmod(_t * 0.35, TAU)
		sonic.position.y = FLOAT_Y - 0.15 * SONIC_SCALE + sin(_t * 0.9) * BOB

## for tests
func describe() -> Dictionary:
	return {"rings": RING_N, "ring_r": [ring_radius(0), ring_radius(RING_N - 1)], "ring_y": Array(ring_y_now), "waves": waves.size(),
		"sonic": sonic != null, "beam_h": (beam.mesh as CylinderMesh).height if beam else 0.0, "plinth_r": PLINTH_R, "glass_r": GLASS_R}
