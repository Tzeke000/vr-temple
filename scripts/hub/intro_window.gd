extends Node3D
## THE COLD-START INTRO IN VR, IN A WINDOW (hubvr-1128, Zeke decision 8). The #191 Client passes `--intro` on the first Play
## after its own cold start; in VR the loading cover (client_load.gd) shows THIS before the world build, then the load goes on.
## Comfort (research §4, Meta): the window is world-locked where the head looked when it opened and never follows the head;
## the camera is never moved; the zoom lives INSIDE the window. Around it a still, dark starfield. No post glow (it turns
## foveation off): the rim is a texture term. hub_intro's scene renders into a SubViewport at headset density (~23 px/deg).
## Contract with the intro scene (any Node; a Control fills the viewport): signal `finished`; optional `skip()` (its audio duck).
signal done

const SCENE := "res://scenes/hub/intro.tscn"   ## hub_intro's deliverable
const RADIUS := 12.0                            ## m, a cylinder section centred on the head (Zeke 11-28 21:3x: IMAX, 2.5× the 62° window)
const ARC_DEG := 155.0                          ## horizontal wrap; the height keeps 16:9 on the unrolled arc ⇒ ~75° tall (< 85°: no letterbox)
const DROP := 0.6                               ## m below the eyes (~3°): top +35°, bottom −41°, all inside the 96° eye FOV, no craning
const PX := Vector2i(2800, 1575)                ## 2800 px / 155° ≈ 18 px/deg, even across the arc (UV by angle)
const SEGS := 96                                ## 1.6° per facet: chord sag 1.2 mm at 12 m
const LOCK_S := 1.0                             ## input ignored this long (a stray press can't skip)
const FADE_S := 0.4                             ## skip/finish fade, never instant
const CAP_S := 24.0                             ## a scene that never says `finished` still ends
const IN_S := 0.5                               ## the window fades up

const WIN_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled;
uniform sampler2D pic : source_color, filter_linear;
uniform vec2 size_m = vec2(2.6, 1.46);
uniform float radius_m = 0.06;
uniform float alpha = 1.0;
void fragment() {
	vec2 p = (UV - 0.5) * size_m;
	vec2 q = abs(p) - (size_m * 0.5 - radius_m);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius_m;      // rounded-rect SDF, m (<0 inside)
	float aa = max(fwidth(d), 1e-4);
	float inside = 1.0 - smoothstep(-aa, aa, d);
	float rim = (1.0 - smoothstep(0.0, 2.0 * aa, abs(d + 0.006))) * 0.35;     // hairline, white/35
	float halo = exp(max(d, 0.0) * -40.0) * step(0.0, d) * 0.10;             // soft emissive halo outside (texture, not bloom)
	vec2 dx = dFdx(UV) * 0.35, dy = dFdy(UV) * 0.35;                       // 4 taps over the pixel's footprint: a viewport
	vec3 pc = 0.25 * (texture(pic, UV + dx + dy).rgb + texture(pic, UV - dx - dy).rgb  // texture has no mips, so seen small or
		+ texture(pic, UV + dx - dy).rgb + texture(pic, UV - dx + dy).rgb);             // obliquely it would moiré (stills 11-28)
	vec3 c = pc * inside + vec3(0.75, 0.85, 1.0) * (rim + halo);
	ALBEDO = c; ALPHA = alpha * clamp(inside + rim + halo, 0.0, 1.0);
}"""

## still stars: one per 3-D cell of the view direction, kept off the cell borders so one lookup suffices; each star is an
## angular disc ≥ 1.5 headset px (no sub-pixel sparkle, vrgame-graphics-lookdev §1); a faint horizon band = a still reference
const SKY_SHADER := """shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled;
uniform float alpha = 1.0;
varying vec3 dir;
vec3 h33(vec3 p) { uvec3 q = uvec3(ivec3(floor(p)) + 4096) * uvec3(1597334673u, 3812015801u, 2798796415u);
	q = (q.x ^ q.y ^ q.z) * uvec3(1597334673u, 3812015801u, 2798796415u); return vec3(q) / 4294967295.0; }
void vertex() { dir = VERTEX; }
void fragment() {
	vec3 d = normalize(dir);
	vec3 c = vec3(0.006, 0.008, 0.016) + vec3(0.012, 0.016, 0.03) * exp(-abs(d.y) * 18.0);
	for (int l = 0; l < 2; l++) {
		float sc = l == 0 ? 38.0 : 90.0;
		vec3 cell = floor(d * sc), r = h33(cell + float(l) * 517.0);
		if (r.z > (l == 0 ? 0.90 : 0.93)) {
			vec3 s = normalize(cell + 0.25 + 0.5 * h33(cell + 91.0));
			float ang = acos(clamp(dot(d, s), -1.0, 1.0)) * 57.2958;                      // degrees from the star
			float rad = 0.07 + 0.06 * r.x;
			vec3 tint = mix(vec3(1.0, 0.82, 0.66), vec3(0.72, 0.84, 1.0), r.y);
			c += tint * (l == 0 ? 1.0 : 0.45) * r.x * smoothstep(rad, rad * 0.35, ang);
		}
	}
	ALBEDO = c; ALPHA = alpha;
}"""

var head: Node3D                 ## the XRCamera3D (or a stand-in camera): only read ONCE, to place the window
var layers := 1                  ## render layers for my meshes (the cover's camera sees only COVER_LAYER)
var content: Node                ## the intro scene instance (tests may set it before _ready)
var _vp: SubViewport
var _win: MeshInstance3D
var _sky: MeshInstance3D
var _t0 := 0
var _end := -1.0                 ## seconds (wall) when the fade-out began
var _placed := false
var _armed := false

static func available() -> bool:
	return ResourceLoader.exists(SCENE)

func _ready() -> void:
	name = "IntroWindow"
	top_level = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_vp = SubViewport.new(); _vp.size = PX; _vp.own_world_3d = true; _vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; add_child(_vp)
	if content == null: content = (load(SCENE) as PackedScene).instantiate()
	_vp.add_child(content)
	if content.has_signal("finished"): content.connect("finished", _finish)
	var w := deg_to_rad(ARC_DEG) * RADIUS; var sz := Vector2(w, w * PX.y / PX.x)   # unrolled arc length × height, m
	_win = _mesh(_arc(sz.y), WIN_SHADER, 1)
	_win.material_override.set_shader_parameter("pic", _vp.get_texture())
	_win.material_override.set_shader_parameter("size_m", sz)
	var sm := SphereMesh.new(); sm.radius = 40.0; sm.height = 80.0; sm.radial_segments = 48; sm.rings = 24
	_sky = _mesh(sm, SKY_SHADER, 0)
	_t0 = Time.get_ticks_msec()

## the screen: a cylinder section around the local origin, centred on −Z; U is linear in ANGLE (even px/deg, no edge stretch)
static func _arc(h: float) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in SEGS + 1:
		var u := float(i) / SEGS; var a := deg_to_rad(ARC_DEG) * (u - 0.5)
		for v in [0.0, 1.0]:
			st.set_uv(Vector2(u, v)); st.add_vertex(Vector3(sin(a) * RADIUS, (0.5 - v) * h, -cos(a) * RADIUS))
	return st.commit()

func _mesh(m: Mesh, code: String, prio: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.layers = layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.extra_cull_margin = 16384.0
	var mat := ShaderMaterial.new(); mat.shader = Shader.new(); mat.shader.code = code
	mat.render_priority = Material.RENDER_PRIORITY_MAX - 2 + prio; mi.material_override = mat   # over the cover's dusk (MAX-3)
	add_child(mi); return mi

## world-locked: ahead of where the head looks at the first tracked frame (yaw only), a little below eye height; never again
func _place() -> void:
	var at := head.global_transform if head and head.is_inside_tree() else Transform3D(Basis(), Vector3(0, 1.6, 0))
	_placed = at.origin != Vector3.ZERO or t() > 0.5         # an untracked head reads exactly zero: wait for a pose
	var f := -at.basis.z; f.y = 0.0; f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	_sky.global_position = at.origin
	_win.global_position = at.origin + Vector3(0, -DROP, 0)  # the arc's axis through the head; centre ~3° below the eyes
	_win.look_at(_win.global_position + f, Vector3.UP)      # local −Z (the arc's middle) = where the head looked; +X right ⇒ U unmirrored

func t() -> float:
	return (Time.get_ticks_msec() - _t0) / 1000.0           # wall clock: the intro is timed in real seconds

func skip() -> void:
	if t() < LOCK_S or _end >= 0.0: return
	if content.has_method("skip"): content.call("skip")
	_finish()

func _finish() -> void:
	if _end < 0.0: _end = t()

func _pressed() -> bool:
	for h in ["left_hand", "right_hand"]:
		var tr := XRServer.get_tracker(h) as XRControllerTracker
		if tr and (tr.get_input("trigger_click") or tr.get_input("ax_button")): return true
	return false

func _process(_dt: float) -> void:
	var s := t()
	if not _placed: _place()
	var p := _pressed()
	if s >= CAP_S: _finish()
	elif p and _armed: skip()                                 # a fresh press (a trigger held since launch doesn't count)
	_armed = not p
	var a := clampf(s / IN_S, 0.0, 1.0)
	if _end >= 0.0: a = minf(a, 1.0 - (s - _end) / FADE_S)
	a = smoothstep(0.0, 1.0, a)
	_win.material_override.set_shader_parameter("alpha", a)
	_sky.material_override.set_shader_parameter("alpha", a)
	if _end >= 0.0 and s - _end >= FADE_S:
		set_process(false); done.emit(); queue_free()
