extends Node3D
## THE HOLO-PUCK AD (holo2-1107, Zeke 11-07 13:4x: "for now just a SIMPLE hologram AD — a restaurant, 'EAT HERE', one of
## the avatars WAVING — the reacting/pointing person comes later"). Data-driven (data/holo_content.json "ads"): text, sub
## line, avatar id, animation, height, tints, draw range — a new ad is a JSON entry.
##   · the PUCK: a realistic machined projector we model ourselves (the Sketchfab Holo-Puck needs a login to download, so
##     it is a reference only): a graphite anodised foot, a brushed-aluminium body with a machined vent groove, a chamfered
##     top ring, a dark glass lens with a lit emitter ring. Solid (you can stand on it / web it).
##   · the PERSON: a bundled avatar (res://avatars/<id>) drawn as a hologram (holo_fx.gd: additive, fresnel rim, OBJECT-space
##     scan lines, a rare small glitch), standing on the lens, WAVING on a loop: the right arm raised, the forearm swinging
##     side to side 3 times, a short rest with the hand up, again (WAVE_S loop). The left arm rests at the side.
##   · the WORDS: "EAT HERE" in 3-D hologram letters + the sub line (restaurant name), a faint light cone.
## (holofix-1107, Zeke 11-07 15:2x: "its letters stand in the STREET — put the text ABOVE the person's head, make the whole ad
## MUCH BIGGER, on a ROOFTOP") the words float ABOVE the person's head now (clear of the waving hand: TEXT_CLEAR × height),
## centred over the puck, and EVERYTHING scales with height_m (the puck, the cone, the letters: k = height_m / BASE_H) — a
## giant on a roof is the same ad, bigger. Where it stands = data (holo_places.gd: anchor "city" + "roof": the tower top).
## LOD: everything drawn ≤ vis_m (fade); the wave + the skeleton update only within anim_m and on screen; no shadows from light.
const HoloFx := preload("res://scripts/holo_fx.gd")
const WAVE_S := 3.2                  ## s — one loop: 3 swings (2.1 s) + 1.1 s rest
const SWINGS := 3
const SWING_DEG := 26.0              ## the forearm's swing either side (a friendly wave, not a flail)
const ANIM_M := 70.0                 ## (the default; data "anim_m" wins — a giant reads its wave from further off)
const PUCK_R := 0.62                 ## at BASE_H (× k)
const PUCK_H := 0.16
const BASE_H := 2.4                  ## (holofix-1107) the size the puck + letters were drawn for; k = height_m / BASE_H
const TEXT_CLEAR := 0.34             ## × height_m: the gap from the head's top to the words (the raised hand reaches ~0.22 with the wrist; adfix-1107: 0.3 → 0.34 so the backing glow clears it too)
const TITLE_H := 0.36                ## × height_m: the title letters' cell height
const SUB_K := 0.3                   ## the sub line's size / the title's
const PERSON_BODY := 0.4             ## (adfix-1107) the person's face-on glow (was 0.3) …
const PERSON_DAY := 0.55             ## … + this much more by day (a denser core against the noon sky)
const WORD_BODY := 1.25              ## (adfix-1107) the words' glow: > 1 = an HDR core (opaque, tonemapped bright) …
const WORD_DAY := 0.6                ## … + this by day
const BACK_MARGIN := 0.05            ## × height_m: the backing glow's margin round the words
const BACK_SHADE := 0.07             ## the backing's core = the tint × this (near-black, warm)
const BACK_DAY_A := 0.86             ## its opacity by day …
const BACK_NIGHT_A := 0.5            ## … and by night (the night sky is dark already: let the city show through)
var cfg: Dictionary = {}
var title := "EAT HERE"
var sub := ""
var avatar_id := "olivia"
var anim := "wave"
var height_m := 2.4
var tint := Color(1.0, 0.6, 0.29)
var text_tint := Color(1.0, 0.83, 0.42)
var vis_m := 160.0
var anim_m := ANIM_M
var k := 1.0                         ## (holofix-1107) height_m / BASE_H
var title_mi: MeshInstance3D
var sub_mi: MeshInstance3D
var title_back: MeshInstance3D       ## (adfix-1107) the words again on the BACK face, turned so they read from behind too
var sub_back: MeshInstance3D
var backing: MeshInstance3D          ## (adfix-1107) the dark backing glow behind the words (both faces)
var seed := 0.0
var person: Node3D
var skel: Skeleton3D
var anim_t := 0.0
var _bones := {}
var _side := 1.0                     ## skeleton space: +1 ⇒ the right hand is at +X
var _fwd := Vector3.BACK

func setup(c: Dictionary) -> Node3D:
	cfg = c
	title = str(c.get("title", title)); sub = str(c.get("sub", sub)); avatar_id = str(c.get("avatar", avatar_id))
	anim = str(c.get("anim", anim)); height_m = float(c.get("height_m", height_m)); vis_m = float(c.get("vis_m", vis_m))
	anim_m = float(c.get("anim_m", ANIM_M)); k = height_m / BASE_H
	if c.has("tint"): tint = Color(str(c.tint))
	if c.has("text_tint"): text_tint = Color(str(c.text_tint))
	seed = float(absi(hash(str(c.get("id", title)))) % 1000) / 1000.0
	name = "HoloAd_" + str(c.get("id", title))
	return self

func _ready() -> void:
	add_to_group("holo_ad")
	_puck()
	_person()
	_words()

func _vis(g: GeometryInstance3D, light := true) -> void:
	g.visibility_range_end = vis_m; g.visibility_range_end_margin = vis_m * 0.08
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if light: g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _pbr(c: Color, rough: float, metal: float, aniso := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal
	if aniso: m.anisotropy_enabled = true; m.anisotropy = 0.6           # brushed metal: a stretched highlight round the body
	return m

func _merge(nm: String, parts: Array, m: Material) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var S := Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3.ZERO)          # (holofix-1107) scaled into the vertices: the collider stays unscaled
	for p in parts: st.append_from(p[0], 0, S * (p[1] as Transform3D))
	MeshTangents.gen(st, "holo_ad._merge:" + nm)
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = st.commit(); mi.material_override = m
	_vis(mi, false); add_child(mi)
	return mi

static func _cyl(r_top: float, r_bot: float, h: float, seg := 48) -> CylinderMesh:
	var c := CylinderMesh.new(); c.top_radius = r_top; c.bottom_radius = r_bot; c.height = h; c.radial_segments = seg; c.rings = 1
	return c

## the projector: graphite foot → brushed body with a vent groove → chamfer → lens + emitter ring (4 draws)
func _puck() -> void:
	var R := PUCK_R
	var S := Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3.ZERO)         # (holofix-1107) the whole puck × k
	var dark := _merge("PuckFoot", [[_cyl(R * 1.02, R * 1.06, 0.03), Transform3D(Basis(), Vector3(0, 0.015, 0))],
		[_cyl(R * 0.955, R * 0.955, 0.012), Transform3D(Basis(), Vector3(0, 0.085, 0))]],            # the vent groove's shadow band
		_pbr(Color(0.045, 0.047, 0.05), 0.42, 0.7))
	var body := _merge("PuckBody", [[_cyl(R, R, 0.045), Transform3D(Basis(), Vector3(0, 0.0525, 0))],
		[_cyl(R, R, 0.045), Transform3D(Basis(), Vector3(0, 0.1135, 0))],
		[_cyl(R * 0.9, R, 0.024), Transform3D(Basis(), Vector3(0, 0.148, 0))]],                      # the chamfered top ring
		_pbr(Color(0.78, 0.79, 0.8), 0.32, 1.0, true))
	Solid.box(body)
	Solid.decor(dark)
	var glass := _merge("PuckLens", [[_cyl(R * 0.86, R * 0.86, 0.006), Transform3D(Basis(), Vector3(0, PUCK_H + 0.003, 0))]],
		_pbr(Color(0.02, 0.025, 0.03), 0.06, 0.2))
	Solid.decor(glass)
	var ring := TorusMesh.new(); ring.inner_radius = R * 0.8; ring.outer_radius = R * 0.84; ring.rings = 48; ring.ring_segments = 6
	var lm := StandardMaterial3D.new(); lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lm.albedo_color = tint.lerp(Color.WHITE, 0.3)
	var emi := _merge("PuckEmitter", [[ring, Transform3D(Basis.from_scale(Vector3(1, 0.4, 1)), Vector3(0, PUCK_H + 0.006, 0))]], lm)
	emi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; Solid.decor(emi)
	# the light cone from the lens up round the person's feet (faint, additive)
	var cone := _cyl(R * 0.95, R * 0.8, 0.5, 32); cone.cap_top = false; cone.cap_bottom = false
	var cmi := MeshInstance3D.new(); cmi.name = "PuckCone"; cmi.mesh = cone; cmi.transform = S * Transform3D(Basis(), Vector3(0, PUCK_H + 0.25, 0))
	cmi.material_override = HoloFx.material(tint, true, seed + 0.2, 30.0, 0.9, 0.04); _vis(cmi); add_child(cmi); Solid.decor(cmi)

## the hologram person: a bundled avatar, its height = height_m, standing on the lens, drawn with the hologram shader
func _person() -> void:
	var path := AvatarBodyList.bundled_path(avatar_id)
	if path == "": push_warning("[holo_ad] no avatar %s" % avatar_id); return
	var ps: PackedScene = load(path)
	if ps == null: return
	person = Node3D.new(); person.name = "Person"; add_child(person)
	var model := ps.instantiate(); person.add_child(model)
	for n in model.find_children("*", "", true, false):            # a hologram has no spring bones / colliders to tick
		if n is CollisionObject3D or (n.get_script() != null and str((n.get_script() as Script).resource_path).contains("spring")): n.queue_free()
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty(): return
	skel = sks[0]
	for b in ["Hips", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand"]:
		_bones[b] = skel.find_bone(b)
	var rh := skel.get_bone_global_rest(_bones.RightHand).origin if _bones.RightHand >= 0 else Vector3.RIGHT
	var lh := skel.get_bone_global_rest(_bones.LeftHand).origin if _bones.LeftHand >= 0 else Vector3.LEFT
	_side = 1.0 if rh.x > lh.x else -1.0
	_fwd = Vector3(0, 0, -_side)                                     # right at +X ⇒ it faces −Z
	# face the ad's front (+Z) and stand height_m tall on the lens
	var top := skel.get_bone_global_rest(_bones.Head).origin.y if _bones.Head >= 0 else 1.5
	var k := height_m / maxf(top * 1.1, 0.5)
	model.scale = Vector3.ONE * k
	if _fwd.z < 0.0: model.rotation.y = PI
	person.position.y = (PUCK_H + 0.01) * k
	# (holofix-1107) see-through MIX, not additive: a giant on a roof is seen against the daylight SKY from the street, where
	# added light vanishes (white + light = white); mix keeps it a glowing ghost by day and bright by night
	# (adfix-1107) a denser core BY DAY (day_body): from 100 m against a noon sky the 0.3 ghost was nearly invisible; no depth
	# haze on any of the ad (fog_disabled): Lumen's day haze erased it past ~85 m, a lit sign punches through
	HoloFx.apply(model, HoloFx.material(tint, false, seed, 9.0, 2.3, PERSON_BODY, PERSON_DAY, false, true))
	for g in model.find_children("*", "GeometryInstance3D", true, false): _vis(g); Solid.decor(g)     # light: you walk through it
	pose(0.0)

## the words: "EAT HERE" in hologram letters ABOVE the person's head (holofix-1107), centred over the puck, the restaurant
## line under it — both clear of the raised, waving hand.
## (adfix-1107, Zeke 11-07: "make that hologram a lot bigger … people would be able to see it from further") the words are
## FLAT, single-sided and drawn on BOTH faces (the back copy turned 180°: from behind they read, never mirrored — the avenue's
## mouth and the west cross street see the ad's back), BRIGHT by day (body + day_body: an HDR core that tonemaps to a glow),
## over a DARK BACKING GLOW (the solid-panel rule the boards use: bright amber on near-black ≥ 7:1, so the words pop against a
## white noon sky; softer by night, when the sky is dark anyway) with a thin tint rim at its edge.
func _words() -> void:
	var fs := 64
	var px := height_m * TITLE_H / float(fs)
	var bottom := words_bottom()
	var off := 0.05 * k                                              # the words stand this far in front of (behind) the backing
	var sub_h := 0.0
	var sub_w := 0.0
	if sub != "":
		var sm := _text(sub, fs, px * SUB_K)
		sub_h = fs * px * SUB_K; sub_w = sm.get_aabb().size.x
		var sm_mat := HoloFx.material(text_tint.lerp(Color.WHITE, 0.3), false, seed + 0.8, 30.0 / k, 0.0, WORD_BODY, WORD_DAY, true, true)
		sub_mi = _word_mi("Sub", sm, sm_mat, Vector3(0, bottom + sub_h * 0.5, off), false)
		sub_back = _word_mi("SubBack", sm, sm_mat, Vector3(0, bottom + sub_h * 0.5, -off), true)
	var tm := _text(title, fs, px)
	var tmat := HoloFx.material(text_tint, false, seed + 0.5, 12.0 / k, 0.0, WORD_BODY, WORD_DAY, true, true)
	var ty := bottom + sub_h * 1.25 + fs * px * 0.5
	title_mi = _word_mi("Title", tm, tmat, Vector3(0, ty, off), false)
	title_back = _word_mi("TitleBack", tm, tmat, Vector3(0, ty, -off), true)
	# the backing glow: round both lines + a margin, from under the sub line to over the title
	var mg := height_m * BACK_MARGIN
	var w := maxf(tm.get_aabb().size.x, sub_w) + mg * 2.0
	var y0 := bottom - mg; var y1 := ty + fs * px * 0.5 + mg
	var q := QuadMesh.new(); q.size = Vector2(w, y1 - y0)
	backing = MeshInstance3D.new(); backing.name = "Backing"; backing.mesh = q; backing.position = Vector3(0, (y0 + y1) * 0.5, 0)
	backing.material_override = backing_material(tint, q.size, mg)
	_vis(backing); add_child(backing); Solid.decor(backing)

## (adfix-1107) flat text (depth 0: a front face only, so the single-sided material shows it from its front alone)
func _text(t: String, fs: int, px: float) -> TextMesh:
	var m := TextMesh.new(); m.text = t; m.font_size = fs; m.pixel_size = px; m.depth = 0.0; m.curve_step = 1.0
	return m

func _word_mi(nm: String, mesh: Mesh, mat: Material, at: Vector3, back: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = mesh; mi.material_override = mat; mi.position = at
	if back: mi.rotation.y = PI
	_vis(mi); add_child(mi); Solid.decor(mi)
	return mi

## (adfix-1107) the backing: near-black with the ad's tint in it, BACK_DAY_A opaque by day → BACK_NIGHT_A by night, soft
## edges, a thin tint glow just inside the edge (it's still a hologram, not a sign board), both faces, drawn before the words
static func backing_material(t: Color, size: Vector2, edge: float) -> ShaderMaterial:
	var sh := Shader.new(); sh.code = BACK_CODE
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("core_col", Vector3(t.r, t.g, t.b) * BACK_SHADE)
	m.set_shader_parameter("rim_col", Vector3(t.r, t.g, t.b))
	m.set_shader_parameter("size_m", size)
	m.set_shader_parameter("edge_m", edge)
	m.set_shader_parameter("day_a", BACK_DAY_A)
	m.set_shader_parameter("night_a", BACK_NIGHT_A)
	m.render_priority = 1                                       # under the words (2)
	return m

const BACK_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
global uniform float city_lights;                 // 0 noon … 1 night
uniform vec3 core_col = vec3(0.05, 0.03, 0.02);
uniform vec3 rim_col = vec3(1.0, 0.55, 0.2);
uniform vec2 size_m = vec2(10.0, 4.0);
uniform float edge_m = 0.8;
uniform float day_a = 0.86;
uniform float night_a = 0.5;
varying vec2 lp;
void vertex() { lp = VERTEX.xy; }
void fragment() {
	vec2 d = size_m * 0.5 - abs(lp);
	float m = min(d.x, d.y);                                     // metres in from the nearest edge
	float inside = smoothstep(0.0, edge_m, m);
	float band = exp(-pow((m - edge_m * 0.3) / (edge_m * 0.16), 2.0));
	float scan = 0.94 + 0.06 * sin(lp.y * 6.2831 * 1.5 - TIME * 2.0);
	float a = inside * mix(day_a, night_a, city_lights) * scan;
	ALBEDO = mix(core_col, rim_col * 1.4, clamp(band, 0.0, 1.0));
	ALPHA = clamp(max(a, band * 0.75), 0.0, 1.0);
}
"""

## (holofix-1107) where the words start (ad-local y): the head's top (the lens + height_m) + TEXT_CLEAR × height_m
func words_bottom() -> float:
	return (PUCK_H + 0.01) * k + height_m * (1.0 + TEXT_CLEAR)

## the wave at loop time `t` (0 … WAVE_S): the upper arm out + up, the forearm swinging SWINGS times then resting up.
## Pure function of t ⇒ it loops exactly (the tests sample t and t + WAVE_S).
func pose(t: float) -> void:
	if skel == null or anim != "wave": return
	var u := fposmod(t, WAVE_S)
	var swing_t := WAVE_S - 1.1
	var env := 0.0 if u > swing_t else sin(PI * u / swing_t)       # ease the swing in and out (no snap at the loop seam)
	var sw := sin(TAU * float(SWINGS) * u / swing_t) * env if u <= swing_t else 0.0
	var right := Vector3(_side, 0, 0)
	var up := Vector3.UP
	_aim("RightUpperArm", "RightLowerArm", (right * 0.62 + up * 0.55 + _fwd * 0.25).normalized())
	var a := deg_to_rad(SWING_DEG) * sw
	_aim("RightLowerArm", "RightHand", (up * cos(a) + right * sin(a) + _fwd * 0.12).normalized())
	_aim("RightHand", "", Vector3.ZERO)
	_aim("LeftUpperArm", "LeftLowerArm", (-up * 0.96 - right * 0.16 + _fwd * 0.05).normalized())
	_aim("LeftLowerArm", "LeftHand", (-up * 0.95 - right * 0.08 + _fwd * 0.2).normalized())
	_aim("LeftHand", "", Vector3.ZERO)

## turn bone `b` (skeleton space) so its rest direction toward `child` points along `d`; `child` "" ⇒ keep its rest pose
## relative to its (already posed) parent
func _aim(b: String, child: String, d: Vector3) -> void:
	var bi: int = _bones.get(b, -1)
	if bi < 0: return
	if child == "" or _bones.get(child, -1) < 0:
		skel.set_bone_pose_rotation(bi, skel.get_bone_rest(bi).basis.get_rotation_quaternion()); return
	var ci: int = _bones[child]
	var p := skel.get_bone_parent(bi)
	var parent_g := skel.get_bone_global_pose(p) if p >= 0 else Transform3D()
	var rest_g := (parent_g * skel.get_bone_rest(bi))                   # where it would be with its parent posed, at rest
	var rest_dir := (rest_g.basis * skel.get_bone_rest(ci).origin).normalized()
	if rest_dir.length() < 0.5: return
	var q := Quaternion(rest_dir, d)
	var want := Basis(q) * rest_g.basis
	var local := parent_g.basis.inverse() * want
	skel.set_bone_pose_rotation(bi, local.get_rotation_quaternion())

func _process(dt: float) -> void:
	anim_t += dt
	if skel == null: return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam and cam.global_position.distance_to(global_position) > anim_m: return
	pose(anim_t)

## (tests) the right forearm's posed rotation now
func forearm_q() -> Quaternion:
	var bi: int = _bones.get("RightLowerArm", -1)
	return skel.get_bone_pose_rotation(bi) if skel and bi >= 0 else Quaternion()

func describe() -> Dictionary:
	return {"title": title, "sub": sub, "avatar": avatar_id, "anim": anim, "person": person != null, "skel": skel != null, "height_m": height_m, "vis_m": vis_m, "anim_m": anim_m,
		"at": [global_position.x, global_position.y, global_position.z]}
