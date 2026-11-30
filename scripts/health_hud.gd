extends Node3D
## HEALTH DISPLAY + HIT FEEDBACK (u7a-ui-1115, list: 7A — Zeke 11-15 22:49: earth hurt him and he could not see his HP; damage.gd
## emitted hit_shown and kept view{} but NOTHING listened — there was no health UI at all).
##
## What it shows (one script, the VR rig and the desktop player both add it):
##   · VR: a small WATCH FACE on the BACK of the LEFT wrist (the quick menu square is on the INSIDE — the two never overlap):
##     a bar + "14 / 20". Glance at the back of your hand like a watch. Placed every frame from the drawn wrist
##     (wrist_menu._wrist — the same pose the hand is drawn at, so it never slides off the arm).
##   · DESKTOP: the same bar + numbers bottom-left.
##   · LOW HEALTH: a red VIGNETTE closing in from the edges below LOW_FRAC (40 %) of max HP — BONELAB/B&S-style "you are hurt"
##     read without looking anywhere (centre of the view stays clear: it never blocks aiming).
##   · A HIT on me: a short red edge FLASH (softer with Settings ▸ comfort ▸ reduce_flashing) + a haptic thump on both hands
##     scaled by the damage.
##   · 0 HP: "DOWN — back to the temple…" until the respawn (damage.gd DOWN_S) fills it again.
## The numbers come only from Damage (Net.damage): hp_changed (server's word, my predicted hits, regen, respawn) + hit_shown.
## Design choices are ours (no BONELAB numbers used): vignette start 40 %, flash 0.35 s.

const LOW_FRAC := 0.4                     ## below this share of max HP the red vignette starts
const VIG_MAX := 0.9                      ## vignette strength at 0 HP
const FLASH_S := 0.35                     ## hit flash decay time
const FLASH_SOFT := 0.35                  ## reduce_flashing: the flash never goes above this
const WATCH := Vector2(0.056, 0.009)      ## the wrist bar (m)
const WRIST_DEPTH := 0.052                ## inside-of-wrist skin → back-of-wrist skin (× my scale)

var damage: Node = null
var key_fixed := ""                       ## tests: watch this key; "" = my own player key (changes when I join a server)
var shown_hp := 20.0
var max_hp := 20.0
var flash := 0.0                          ## 0 … 1, the hit flash right now
var vignette := 0.0                       ## 0 … VIG_MAX, the low-health vignette right now
var hits_felt := 0                        ## (tests) hits on me the HUD reacted to

var rig: Node3D = null                    ## VR: the XR rig (rig_xr.gd)
var _watch: Node3D
var _fill: MeshInstance3D
var _fill_mat: StandardMaterial3D
var _wlabel: Label3D
var _vig_mi: MeshInstance3D
var _vig_mat: ShaderMaterial
var _desk_layer: CanvasLayer
var _desk_fill: ColorRect
var _desk_label: Label
var _desk_vig: ColorRect

## pure: the vignette strength for a share of max HP (0 at/above LOW_FRAC … VIG_MAX at 0)
static func vignette_for(frac: float) -> float:
	if frac >= LOW_FRAC: return 0.0
	return VIG_MAX * clampf(1.0 - frac / LOW_FRAC, 0.0, 1.0)

## pure: the bar colour — green full, amber half, red low
static func color_for(frac: float) -> Color:
	var g := Color(0.25, 0.85, 0.35); var a := Color(0.95, 0.7, 0.15); var r := Color(0.95, 0.15, 0.12)
	if frac >= 0.6: return g
	if frac >= 0.3: return a.lerp(g, (frac - 0.3) / 0.3)
	return r.lerp(a, clampf(frac / 0.3, 0.0, 1.0))

func _ready() -> void:
	name = "HealthHud"
	if damage == null and Net.get("damage") != null: bind(Net.damage, "")

func bind(d: Node, key := "") -> void:
	if damage and damage.hp_changed.is_connected(_on_hp): damage.hp_changed.disconnect(_on_hp); damage.hit_shown.disconnect(_on_hit)
	damage = d; key_fixed = key
	if d == null: return
	d.hp_changed.connect(_on_hp); d.hit_shown.connect(_on_hit)
	max_hp = float(d.max_hp(my_key())); shown_hp = float(d.hp_of(my_key()))

func my_key() -> String:
	if key_fixed != "": return key_fixed
	if damage == null: return ""
	return damage.player_key(damage._my_id())

func text_now() -> String:
	if shown_hp <= 0.0: return "DOWN — back to the temple…"
	return "%d / %d" % [int(ceilf(shown_hp)), int(max_hp)]

func _on_hp(k: String, hp: float, _kind: String) -> void:
	if k != my_key(): return
	shown_hp = clampf(hp, 0.0, max_hp)
	vignette = vignette_for(shown_hp / max_hp)
	_redraw()

func _on_hit(k: String, dmg: float, _kind: String) -> void:
	if k != my_key() or dmg <= 0.0: return
	hits_felt += 1
	var soft: bool = Settings.get_value("comfort", "reduce_flashing") != false
	flash = minf(FLASH_SOFT if soft else 1.0, 0.45 + dmg / 10.0)
	if rig and rig.has_method("haptic"):
		var amp := clampf(0.35 + dmg / 8.0, 0.35, 1.0)
		rig.haptic("L", amp, 0.08); rig.haptic("R", amp, 0.08)
	_redraw()

func _process(delta: float) -> void:
	if damage == null: return
	if key_fixed == "":                                               # my key changes when I join / leave a server
		var h := float(damage.hp_of(my_key()))
		if not is_equal_approx(h, shown_hp): _on_hp(my_key(), h, "poll")
	if flash > 0.0: flash = maxf(0.0, flash - delta / FLASH_S)
	if rig: _place_watch()
	_redraw()

# ---------------- VR ----------------
func attach_vr(r: Node3D) -> void:
	rig = r
	_watch = Node3D.new(); _watch.name = "HealthWatch"; add_child(_watch)
	var back := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(WATCH.x + 0.006, WATCH.y + 0.016, 0.002)
	back.mesh = bm; back.position = Vector3(0, 0.003, -0.0015)
	var m0 := StandardMaterial3D.new(); m0.albedo_color = Color(0.04, 0.05, 0.08, 0.85)
	m0.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m0.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	back.material_override = m0; _watch.add_child(back)
	_fill = MeshInstance3D.new(); var fm := BoxMesh.new(); fm.size = Vector3(WATCH.x, WATCH.y, 0.002)
	_fill.mesh = fm
	_fill_mat = StandardMaterial3D.new(); _fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill.material_override = _fill_mat; _watch.add_child(_fill)
	_wlabel = Label3D.new(); _wlabel.font_size = 30; _wlabel.pixel_size = 0.0004; _wlabel.outline_size = 6
	_wlabel.position = Vector3(0, WATCH.y * 0.5 + 0.007, 0.001); _wlabel.no_depth_test = false
	TextBoard.exempt(_wlabel, "hud"); _watch.add_child(_wlabel)
	for n in _watch.find_children("*", "MeshInstance3D", true, false): Solid.decor(n)
	# the vignette: a quad just in front of the eyes, child of the camera (both eyes see it; centre transparent)
	var cam = r.get("camera")
	if cam is Node3D:
		_vig_mi = MeshInstance3D.new(); _vig_mi.name = "HealthVignette"
		var q := QuadMesh.new(); q.size = Vector2(0.9, 0.9); _vig_mi.mesh = q
		_vig_mi.position = Vector3(0, 0, -0.14)
		_vig_mat = ShaderMaterial.new(); _vig_mat.shader = _vig_shader_3d(); _vig_mat.render_priority = 100
		_vig_mi.material_override = _vig_mat
		_vig_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vig_mi.visible = false
		(cam as Node3D).add_child(_vig_mi)

func _place_watch() -> void:
	var wm = rig.get("wrist_menu")
	if _watch == null or wm == null or not wm.has_method("_wrist"): return
	var w: Array = wm._wrist()
	var at: Vector3 = w[0]; var pn: Vector3 = w[1]; var fingers: Vector3 = w[2]
	var k: float = wm._k() if wm.has_method("_k") else 1.0
	var out := -pn                                                    # the BACK of the wrist faces away from the palm
	var up := (fingers - out * fingers.dot(out)).normalized()
	if up.length() < 0.5: up = Vector3.UP
	var sx := up.cross(out).normalized()
	_watch.global_transform = Transform3D(Basis(sx, up, out).scaled_local(Vector3.ONE * k), at + out * (WRIST_DEPTH + 0.004) * k)

# ---------------- DESKTOP ----------------
func attach_desktop(parent: Node) -> void:
	_desk_layer = CanvasLayer.new(); _desk_layer.name = "HealthLayer"; _desk_layer.layer = 5; parent.add_child(_desk_layer)
	_desk_vig = ColorRect.new(); _desk_vig.set_anchors_preset(Control.PRESET_FULL_RECT); _desk_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new(); sm.shader = _vig_shader_2d(); _desk_vig.material = sm; _desk_vig.visible = false
	_desk_layer.add_child(_desk_vig)
	var box := Control.new(); box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT); box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.offset_left = 18; box.offset_top = -56; box.offset_right = 238; box.offset_bottom = -18
	_desk_layer.add_child(box)
	var bg := ColorRect.new(); bg.color = Color(0.04, 0.05, 0.08, 0.7); bg.position = Vector2(0, 22); bg.size = Vector2(200, 12)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE; box.add_child(bg)
	_desk_fill = ColorRect.new(); _desk_fill.position = Vector2(0, 22); _desk_fill.size = Vector2(200, 12); _desk_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_desk_fill)
	_desk_label = Label.new(); _desk_label.position = Vector2(0, 0); _desk_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desk_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9)); _desk_label.add_theme_constant_override("outline_size", 4)
	_desk_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8)); box.add_child(_desk_label)

# ---------------- drawing ----------------
func _redraw() -> void:
	var frac := clampf(shown_hp / maxf(max_hp, 0.001), 0.0, 1.0)
	var col := color_for(frac)
	var edge := maxf(vignette, flash)
	if _fill:
		_fill.scale = Vector3(maxf(frac, 0.001), 1, 1); _fill.position.x = -WATCH.x * 0.5 * (1.0 - frac)
		_fill_mat.albedo_color = col
		_wlabel.text = ("♥ " if shown_hp > 0.0 else "") + text_now(); _wlabel.modulate = col.lightened(0.3)
	if _vig_mi:
		_vig_mi.visible = edge > 0.01
		_vig_mat.set_shader_parameter("strength", edge)
	if _desk_fill:
		_desk_fill.size.x = 200.0 * frac; _desk_fill.color = col
		_desk_label.text = "Health " + text_now()
		_desk_vig.visible = edge > 0.01
		(_desk_vig.material as ShaderMaterial).set_shader_parameter("strength", edge)

static func _vig_shader_3d() -> Shader:
	var s := Shader.new()
	s.code = """shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, cull_disabled, shadows_disabled;
uniform float strength = 0.0;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.75, 0.02, 0.02);
	ALPHA = clamp(smoothstep(0.45, 1.05, r) * strength, 0.0, 1.0);
}
"""
	return s

static func _vig_shader_2d() -> Shader:
	var s := Shader.new()
	s.code = """shader_type canvas_item;
uniform float strength = 0.0;
void fragment() {
	float r = length(UV * 2.0 - 1.0) * 0.8;
	COLOR = vec4(0.75, 0.02, 0.02, clamp(smoothstep(0.45, 1.05, r) * strength, 0.0, 1.0));
}
"""
	return s
