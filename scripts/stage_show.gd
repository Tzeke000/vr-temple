extends Node3D
## STAGE SHOW (Zeke 10-23: "a huge screen behind me that can display visuals, a semicircle truss over the DJ you can
## attach lights and lasers to, they should move in almost any pattern, and the software so it actually connects to the
## music"). Child of the EDM stage. Local frame = the stage's: audience at +Z, DJ booth around z −0.4.
##  · LED WALL behind the DJ: a shader that draws music-reactive visuals (tunnel / spectrum / kaleidoscope / waves / stars)
##  · ARCH TRUSS (semicircle, r 4.2 m) over the DJ with MOVING HEADS (visible beams, a few real spotlights) and LASERS
##  · ENGINE: beat clock from the music actually playing (DJ.kick onsets → BPM + phase; 120 bpm idle), energy from
##    DJ.level; LOOKS = mover pattern + palette + laser mode + screen mode; auto-advance every 16 beats. The DJ's
##    machine chooses the look (and its buttons: LOOK ▶, LASERS, STROBE) and shares it, so everyone sees the same show;
##    intensity is analysed locally from the music each person hears (in sync with their own audio).

const ARCH_R := 5.9              # Zeke 10-23: the arch must be TALLER + WIDER than the wall so neither hides the other
const LEG_H := 3.2               # straight legs, then the half-circle: inner edge clears the wall's corners (±5, 5.85)
const ARCH_Z := -0.95
const N_MOVERS := 10
const N_LASERS := 4
const SCREEN := Vector2(10.0, 5.6)
const LOOKS := [
	{"name": "circles",   "move": "circle",   "pal": 0, "laser": "fan",    "screen": 0, "beats": 4.0},
	{"name": "sweep",     "move": "sweep",    "pal": 1, "laser": "scan",   "screen": 1, "beats": 2.0},
	{"name": "figure 8",  "move": "figure8",  "pal": 2, "laser": "tunnel", "screen": 2, "beats": 8.0},
	{"name": "fan",       "move": "fan",      "pal": 3, "laser": "fan",    "screen": 3, "beats": 4.0},
	{"name": "crossfire", "move": "cross",    "pal": 4, "laser": "wave",   "screen": 1, "beats": 2.0},
	{"name": "waves",     "move": "wave",     "pal": 5, "laser": "tunnel", "screen": 4, "beats": 4.0},
	{"name": "ballyhoo",  "move": "bally",    "pal": 6, "laser": "scan",   "screen": 0, "beats": 1.0},
	{"name": "spotlight", "move": "down",     "pal": 7, "laser": "off",    "screen": 2, "beats": 8.0}]
const PALETTES := [
	[Color(0.1, 0.9, 1.0), Color(1.0, 0.2, 0.7)], [Color(1.0, 0.25, 0.1), Color(1.0, 0.75, 0.1)],
	[Color(0.6, 0.3, 1.0), Color(0.2, 0.6, 1.0)], [Color(0.2, 1.0, 0.45), Color(0.1, 0.6, 1.0)],
	[Color(1.0, 0.1, 0.25), Color(1.0, 1.0, 1.0)], [Color(0.1, 0.5, 1.0), Color(0.7, 0.2, 1.0)],
	[Color(1.0, 0.85, 0.2), Color(0.2, 1.0, 0.9), Color(1.0, 0.3, 0.8)], [Color(1.0, 0.95, 0.85), Color(1.0, 0.7, 0.4)]]
var movers: Array = []           # {node, head, spot (or null), beam_mat}
var lasers: Array = []           # {node, beams: [MeshInstance3D], mat}
var look := 0
var lasers_on := true
var shared_speed := 1.0          ## the leader's move-speed (builds speed things up) — shared, so everyone's lights stay in phase
var strobe_until := 0.0
var _screen_mat: ShaderMaterial
var _screen_light: OmniLight3D
# beat clock
var bpm := 120.0
var beat := 0.0                  # running beat count (fractional)
var _last_onset := -1.0
var _intervals: Array = []
var _prev_kick := 0.0
var _beats_in_look := 0.0
var _energy := 0.0
var _t := 0.0
var _daylight_k := 1.0

func _ready() -> void:
	add_to_group("stage_show")
	_build_screen()
	_build_arch()
	for i in N_MOVERS:
		var a := lerpf(deg_to_rad(165.0), deg_to_rad(15.0), float(i) / (N_MOVERS - 1))
		movers.append(_mover(Vector3(cos(a) * ARCH_R, LEG_H + sin(a) * ARCH_R - 0.18, ARCH_Z), i % 3 == 0))
	for i in N_LASERS:
		var a: float = [deg_to_rad(120.0), deg_to_rad(60.0), deg_to_rad(150.0), deg_to_rad(30.0)][i]
		lasers.append(_laser(Vector3(cos(a) * ARCH_R, LEG_H + sin(a) * ARCH_R - 0.15, ARCH_Z + 0.12)))
	_build_buttons()

## ---------- building ----------
func _mat(c: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; return m

const SCREEN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float t = 0.0;
uniform float kick = 0.0;
uniform float level = 0.0;
uniform float beat = 0.0;
uniform int mode = 0;
uniform vec4 c1 : source_color = vec4(0.1, 0.9, 1.0, 1.0);
uniform vec4 c2 : source_color = vec4(1.0, 0.2, 0.7, 1.0);
uniform float bands[16];
uniform float flash = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = UV * vec2(1.786, 1.0);                 // keep circles round on the 10 × 5.6 wall
	vec2 p = uv - vec2(0.893, 0.5);
	float r = length(p); float a = atan(p.y, p.x);
	vec3 col = vec3(0.0);
	if (mode == 0) {                                  // TUNNEL: rings rushing out on the beat
		float z = 0.25 / max(r, 0.02) + t * (0.6 + level * 2.0);
		float rings = smoothstep(0.35, 0.5, abs(fract(z) - 0.5) * 2.0);
		float spokes = smoothstep(0.85, 1.0, abs(sin(a * 6.0 + t)));
		col = mix(c1.rgb, c2.rgb, fract(z * 0.5)) * (rings + spokes * 0.4) * (0.4 + kick * 1.2) * smoothstep(0.0, 0.25, r);
	} else if (mode == 1) {                           // SPECTRUM bars, mirrored
		float x = abs(UV.x - 0.5) * 2.0;
		int bi = clamp(int(x * 16.0), 0, 15);
		float h = clamp(bands[bi] * 2.5, 0.0, 1.0);
		float y = abs(UV.y - 0.5) * 2.0;
		float bar = step(y, h) * smoothstep(0.0, 0.04, fract(x * 16.0)) * smoothstep(1.0, 0.96, fract(x * 16.0));
		col = mix(c1.rgb, c2.rgb, y) * bar * (0.7 + kick);
	} else if (mode == 2) {                           // KALEIDOSCOPE
		float k = abs(mod(a + t * 0.2, 1.0472) - 0.5236);
		vec2 q = vec2(cos(k), sin(k)) * r * (3.0 + level * 4.0);
		float v = sin(q.x * 6.0 + t * 2.0) * sin(q.y * 6.0 - t) ;
		col = mix(c1.rgb, c2.rgb, v * 0.5 + 0.5) * (0.35 + kick * 0.9) * smoothstep(0.9, 0.2, r);
	} else if (mode == 3) {                           // WAVES across the wall
		float w = 0.0;
		for (int i = 0; i < 4; i++) {
			float fi = float(i);
			float yy = 0.5 + sin(UV.x * (6.0 + fi * 3.0) + t * (1.0 + fi * 0.6)) * (0.1 + level * 0.25) * (1.0 + kick);
			w += smoothstep(0.03, 0.0, abs(UV.y - yy));
		}
		col = mix(c1.rgb, c2.rgb, UV.x) * w;
	} else {                                          // STARS flying at you
		vec2 g = p * (6.0 + fract(t * 0.3) * 4.0);
		vec2 cell = floor(g); vec2 f = fract(g) - 0.5;
		float s = hash(cell + floor(t * 0.5));
		float star = smoothstep(0.08 + kick * 0.05, 0.0, length(f)) * step(0.85, s);
		col = mix(c1.rgb, c2.rgb, s) * star * (1.0 + kick * 2.0);
	}
	col += vec3(flash);
	ALBEDO = col; EMISSION = col * 1.5;
}
"""

func _build_screen() -> void:
	var frame := MeshInstance3D.new(); var fb := BoxMesh.new(); fb.size = Vector3(SCREEN.x + 0.3, SCREEN.y + 0.3, 0.25)
	frame.mesh = fb; frame.position = Vector3(0, 0.25 + SCREEN.y * 0.5, -2.05); frame.material_override = _mat(Color(0.03, 0.03, 0.035), 0.4, 0.5)
	add_child(frame); Solid.box(frame)
	var scr := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = SCREEN
	scr.mesh = qm; scr.position = Vector3(0, 0.25 + SCREEN.y * 0.5, -1.915)
	var sh := Shader.new(); sh.code = SCREEN_SHADER
	_screen_mat = ShaderMaterial.new(); _screen_mat.shader = sh
	scr.material_override = _screen_mat; scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(scr); Solid.decor(scr)
	_screen_light = OmniLight3D.new(); _screen_light.position = Vector3(0, 3.0, -0.8); _screen_light.omni_range = 9.0
	_screen_light.light_energy = 0.0; add_child(_screen_light)

## the semicircle truss: a box-section ladder (2 chords + rungs) bent along the arc, feet on the ground
var _led_mat: StandardMaterial3D
func _build_arch() -> void:
	var steel := _mat(Color(0.75, 0.76, 0.78), 0.35, 0.9)
	_led_mat = StandardMaterial3D.new(); _led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_led_mat.albedo_color = Color(0.1, 0.9, 1.0)
	# the path: up the left leg, over the half-circle, down the right leg (x, y) — a box-section truss along it
	var path: Array = []
	for k in 5: path.append(Vector2(-ARCH_R, LEG_H * k / 4.0))
	for k in range(1, 33): var a := PI - PI * k / 32.0; path.append(Vector2(cos(a) * ARCH_R, LEG_H + sin(a) * ARCH_R))
	for k in range(1, 5): path.append(Vector2(ARCH_R, LEG_H * (4 - k) / 4.0))
	for i in path.size() - 1:
		var p0: Vector2 = path[i]; var p1: Vector2 = path[i + 1]
		var n0 := _inward(p0) * 0.32; var n1 := _inward(p1) * 0.32                 # second chord, 32 cm toward the inside
		for dz in [-0.18, 0.18]:
			_tube(Vector3(p0.x, p0.y, ARCH_Z + dz), Vector3(p1.x, p1.y, ARCH_Z + dz), 0.05, steel)
			_tube(Vector3(p0.x + n0.x, p0.y + n0.y, ARCH_Z + dz), Vector3(p1.x + n1.x, p1.y + n1.y, ARCH_Z + dz), 0.05, steel)
		var m := (p0 + p1) * 0.5
		_tube(Vector3(m.x, m.y, ARCH_Z - 0.18), Vector3(m.x, m.y, ARCH_Z + 0.18), 0.025, steel)
		var mi := m + _inward(m) * 0.32
		_tube(Vector3(m.x, m.y, ARCH_Z), Vector3(mi.x, mi.y, ARCH_Z), 0.025, steel)
		# the LED strip on the inside edge, facing the crowd
		_tube(Vector3(p0.x + n0.x, p0.y + n0.y, ARCH_Z + 0.24), Vector3(p1.x + n1.x, p1.y + n1.y, ARCH_Z + 0.24), 0.035, _led_mat)
	for sx in [-1.0, 1.0]:                                   # base plates
		var bp := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(0.9, 0.08, 0.9)
		bp.mesh = bb; bp.position = Vector3(sx * (ARCH_R - 0.16), 0.04, ARCH_Z); bp.material_override = steel; add_child(bp); Solid.decor(bp)
		var leg := MeshInstance3D.new(); var lb := BoxMesh.new(); lb.size = Vector3(0.45, LEG_H, 0.45)  # one solid post per leg (you bump it)
		leg.mesh = lb; leg.position = Vector3(sx * (ARCH_R - 0.16), LEG_H * 0.5, ARCH_Z); leg.visible = false; add_child(leg); Solid.box(leg)

## toward the inside of the arch at a path point
func _inward(p: Vector2) -> Vector2:
	if p.y <= LEG_H + 0.001: return Vector2(-sign(p.x), 0.0)
	return -(p - Vector2(0, LEG_H)).normalized()

func _tube(a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = a.distance_to(b); cm.radial_segments = 8
	mi.mesh = cm; mi.material_override = mat
	var dir := (b - a).normalized()
	var x := dir.cross(Vector3.FORWARD if abs(dir.z) < 0.9 else Vector3.RIGHT).normalized()
	mi.transform = Transform3D(Basis(x, dir, x.cross(dir)), (a + b) * 0.5)
	add_child(mi); Solid.decor(mi)

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec4 color : source_color = vec4(1.0);
uniform float power = 1.0;
void fragment() {
	float along = UV.y;                                   // 0 at the lens … 1 at the far end
	float edge = 1.0 - abs(UV.x - 0.5) * 2.0;             // brighter along the middle of the cone
	ALBEDO = color.rgb * power * (1.0 - along) * (0.25 + 0.75 * edge) * 0.35;
}
"""

func _mover(at: Vector3, real_light: bool) -> Dictionary:
	var base := Node3D.new(); base.position = at; add_child(base)
	var yoke := MeshInstance3D.new(); var ym := BoxMesh.new(); ym.size = Vector3(0.28, 0.12, 0.2)
	yoke.mesh = ym; yoke.material_override = _mat(Color(0.08, 0.08, 0.09), 0.4, 0.6); base.add_child(yoke); Solid.decor(yoke)
	var head := Node3D.new(); head.position = Vector3(0, -0.18, 0); base.add_child(head)
	var body := MeshInstance3D.new(); var bm := CylinderMesh.new(); bm.top_radius = 0.1; bm.bottom_radius = 0.12; bm.height = 0.3
	body.mesh = bm; body.rotation_degrees = Vector3(90, 0, 0); body.material_override = _mat(Color(0.06, 0.06, 0.07), 0.4, 0.6); head.add_child(body); Solid.decor(body)
	var lens := MeshInstance3D.new(); var lm := CylinderMesh.new(); lm.top_radius = 0.085; lm.bottom_radius = 0.085; lm.height = 0.02
	lens.mesh = lm; lens.rotation_degrees = Vector3(90, 0, 0); lens.position = Vector3(0, 0, -0.16)
	var lmat := StandardMaterial3D.new(); lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lens.material_override = lmat; head.add_child(lens); Solid.decor(lens)
	var beam := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.06; cm.bottom_radius = 1.5; cm.height = 18.0; cm.radial_segments = 16; cm.cap_top = false; cm.cap_bottom = false
	beam.mesh = cm; beam.rotation_degrees = Vector3(90, 0, 0); beam.position = Vector3(0, 0, -9.17)
	var sh := Shader.new(); sh.code = BEAM_SHADER; var bmat := ShaderMaterial.new(); bmat.shader = sh
	beam.material_override = bmat; beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; head.add_child(beam); Solid.decor(beam)
	var spot: SpotLight3D = null
	if real_light:
		spot = SpotLight3D.new(); spot.spot_range = 22.0; spot.spot_angle = 9.0; spot.light_energy = 0.0; spot.shadow_enabled = false
		head.add_child(spot)
	return {"node": base, "head": head, "spot": spot, "beam_mat": bmat, "lens_mat": lmat, "beam": beam}

const LASER_BEAMS := 8
func _laser(at: Vector3) -> Dictionary:
	var box := MeshInstance3D.new(); var bx := BoxMesh.new(); bx.size = Vector3(0.22, 0.12, 0.26)
	box.mesh = bx; box.position = at; box.material_override = _mat(Color(0.1, 0.1, 0.12), 0.3, 0.7); add_child(box); Solid.decor(box)
	var node := Node3D.new(); node.position = at + Vector3(0, 0, 0.14); add_child(node)
	var sh := Shader.new(); sh.code = BEAM_SHADER; var mat := ShaderMaterial.new(); mat.shader = sh
	var beams := []
	for k in LASER_BEAMS:
		var b := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.004; cm.bottom_radius = 0.02; cm.height = 26.0; cm.radial_segments = 6
		cm.cap_top = false; cm.cap_bottom = false
		b.mesh = cm; b.material_override = mat; b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pivot := Node3D.new(); node.add_child(pivot); pivot.add_child(b)
		b.rotation_degrees = Vector3(90, 0, 0); b.position = Vector3(0, 0, 13.0)        # out toward the crowd (+Z)
		Solid.decor(b); beams.append(pivot)
	return {"node": node, "beams": beams, "mat": mat}

## a little light desk on the booth's right edge (the DJ's — everyone sees the result)
func _build_buttons() -> void:
	var specs := [["LOOK ▶", Color(0.3, 0.7, 1.0), func(): _local_cmd({"look": (look + 1) % LOOKS.size()})],
		["LASERS", Color(0.2, 1.0, 0.4), func(): _local_cmd({"lasers": not lasers_on})],
		["STROBE", Color(1.0, 1.0, 1.0), func(): _local_cmd({"strobe": 2.0})]]
	for i in specs.size():
		var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
		b.cap_r = 0.028; b.color = specs[i][1]; b.position = Vector3(1.05, 1.72, -0.66 + i * 0.16)
		add_child(b); b.pressed.connect(specs[i][2])
		var l := Label3D.new(); l.text = specs[i][0]; l.pixel_size = 0.0008; l.font_size = 28; l.outline_size = 6
		l.position = Vector3(1.05, 1.79, -0.66 + i * 0.16); l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)

## ---------- control (the DJ's machine decides, everyone follows) ----------
func _local_cmd(c: Dictionary) -> void:
	if Net.online() and not Net.is_server and DJ.current_dj != 0 and DJ.current_dj != Props.my_id() and not Net.is_admin:
		var w = Net.world.player if Net.world else null
		if w and w.has_method("show_notice"): w.show_notice("%s is DJing — they run the lights" % str(Net.names.get(DJ.current_dj, "someone")))
		return                                                      # don't change MY lights only (everyone else wouldn't see it)
	apply(c)
	if Net.online(): DJ.share_show(c)

func apply(c: Dictionary) -> void:
	if c.has("look"): look = clamp(int(c.look), 0, LOOKS.size() - 1); _beats_in_look = 0.0
	if c.has("lasers"): lasers_on = bool(c.lasers)
	if c.has("strobe"): strobe_until = _t + clamp(float(c.strobe), 0.0, 5.0)
	if c.has("speed") and is_finite(float(c.speed)): shared_speed = clamp(float(c.speed), 0.25, 4.0)

func state() -> Dictionary:
	return {"artnet": ArtNet.status() if ArtNet.active() else {"listening": ArtNet.listening(), "active": false}, "look": (LOOKS[desk.look - 1] if desk.look > 0 else LOOKS[look]).name, "look_i": look, "bpm": snappedf(bpm, 0.1), "beat": snappedf(beat, 0.01), "energy": snappedf(_energy, 0.01),
		"lasers": lasers_on, "music": DJ.music_playing(), "looks": LOOKS.map(func(l): return l.name),
		"section": section, "energy_fast": snappedf(_e_fast, 0.01), "energy_main": snappedf(_e_main, 0.01),
		"bass_vs_main": snappedf(_b_fast / max(_b_main, 1e-5), 0.01), "desk": desk}

## ---------- the engine ----------
func _process(delta: float) -> void:
	_t += delta
	_beat_clock(delta)
	var day: bool = Net.world != null and Net.world.daynight != null and Net.world.daynight.is_day()
	_daylight_k = lerpf(_daylight_k, 0.45 if day else 1.0, clamp(delta, 0.0, 1.0))     # beams wash out the floor in daylight
	_read_desk()
	_director(delta)
	var L: Dictionary = LOOKS[desk.look - 1] if desk.look > 0 else LOOKS[look]
	var pal: Array = _desk_palette(PALETTES[L.pal])
	var kick: float = (DJ.kick * desk.react if DJ.music_playing() else (0.5 + 0.5 * cos(fract_beat() * TAU)) * 0.35)
	kick = clamp(kick, 0.0, 1.0)
	_energy = lerpf(_energy, clamp(DJ.level * desk.react, 0.0, 1.0) if DJ.music_playing() else 0.25, clamp(delta * 3.0, 0.0, 1.0))
	var strobe: bool = _t < strobe_until or (_energy > 0.75 and kick > 0.85 and DJ.music_playing()) or desk.hit or desk.strobe > 0.0
	var calm: bool = bool(Settings.get_value("comfort", "reduce_flashing"))
	if calm: strobe = false                                            # Comfort ▸ Reduce flashing (default ON): no strobes at all
	var hz: float = lerpf(2.0, 16.0, desk.strobe) if desk.strobe > 0.0 else 12.0
	var flash := 1.0 if strobe and fmod(_t * hz, 1.0) < 0.35 else 0.0
	# pattern phase: one cycle every `beats` beats, × the desk / build speed (the offset keeps it continuous on a change)
	var mult: float = desk.speed if desk.speed > 0.0 else shared_speed      # (a per-player build ramp drifted everyone out of phase)
	if abs(mult - _cur_mult) > 1e-4:
		_ph_off += beat / float(L.beats) * TAU * (_cur_mult - mult); _cur_mult = mult
	var ph := beat / float(L.beats) * TAU * mult + _ph_off
	# ART-NET: real lighting software drives the fixtures (unless its stage "auto engine" channel says let the show run)
	# ch 108 = CONTROL: 128+ = QLC+ drives; below = my engine (and then DMX is ignored entirely) — an idle QLC+
	# sending all zeros must NOT black the stage out (it did, 10-23: the startup scene didn't run headless)
	var dmx_on: bool = ArtNet.active() and ArtNet.ch(108) >= 0.5
	var master: float = ArtNet.ch(105) if dmx_on else desk.dim
	if dmx_on:
		_dmx_fixtures(master)
		_lasers_dmx(master)
		_screen(pal, kick, flash, int(ArtNet.ch(106) * 4.99), ArtNet.ch(107) * master)
		return
	for i in movers.size():
		var m: Dictionary = movers[i]
		var pt := _pattern(L.move, i, movers.size(), ph)
		var base := Vector3(0, -1.0, 1.1).normalized()
		var dir := Basis(Vector3.UP, deg_to_rad(pt.x)) * Basis(Vector3.RIGHT, deg_to_rad(pt.y)) * base
		var hp: Vector3 = (m.head as Node3D).global_position
		(m.head as Node3D).look_at(hp + global_transform.basis * dir, Vector3.UP if abs(dir.y) < 0.98 else Vector3.FORWARD)
		var c: Color = pal[(i + int(beat)) % pal.size()] if L.move in ["cross", "bally", "wave"] else pal[i % pal.size()]
		if strobe: c = Color.WHITE
		var power := (0.35 + _energy * 0.9 + kick * 0.9) * (flash if strobe else 1.0) * _daylight_k * master
		(m.beam_mat as ShaderMaterial).set_shader_parameter("color", c)
		(m.beam_mat as ShaderMaterial).set_shader_parameter("power", power)
		(m.lens_mat as StandardMaterial3D).albedo_color = c * (0.4 + power)
		if m.spot: m.spot.light_color = c; m.spot.light_energy = 4.0 * power
		(m.beam as MeshInstance3D).scale = Vector3.ONE
	_lasers(desk.laser if desk.laser != "" else L.laser, pal, ph, kick)
	_screen(pal, kick, flash, int(L.screen), master)
	_screen_light.light_color = (pal[0] as Color).lerp(pal[1 % pal.size()], 0.5); _screen_light.light_energy = (0.4 + kick * 1.5) * master
	_led_mat.albedo_color = (pal[int(beat) % pal.size()] as Color) * (0.6 + kick * 0.8) * master

func _screen(pal: Array, kick: float, flash: float, mode: int, bright: float) -> void:
	_screen_mat.set_shader_parameter("t", _t); _screen_mat.set_shader_parameter("kick", kick * bright)
	_screen_mat.set_shader_parameter("level", _energy * bright); _screen_mat.set_shader_parameter("beat", beat)
	_screen_mat.set_shader_parameter("mode", mode); _screen_mat.set_shader_parameter("flash", flash * 0.6)
	_screen_mat.set_shader_parameter("c1", (pal[0] as Color) * bright); _screen_mat.set_shader_parameter("c2", (pal[1 % pal.size()] as Color) * bright)
	_screen_mat.set_shader_parameter("bands", DJ.bands16() if DJ.music_playing() else _idle_bands())

## ---------- DMX-driven (QLC+ via ArtNet.gd; patch in artnet.gd) ----------
func _dmx_fixtures(master: float) -> void:
	for i in movers.size():
		var m: Dictionary = movers[i]; var a := 1 + i * 8
		var pan := (ArtNet.ch(a) - 0.5) * 180.0; var tilt := (ArtNet.ch(a + 1) - 0.5) * 120.0
		var base := Vector3(0, -1.0, 1.1).normalized()
		var dir := Basis(Vector3.UP, deg_to_rad(pan)) * Basis(Vector3.RIGHT, deg_to_rad(tilt)) * base
		var hp: Vector3 = (m.head as Node3D).global_position
		(m.head as Node3D).look_at(hp + global_transform.basis * dir, Vector3.UP if abs(dir.y) < 0.98 else Vector3.FORWARD)
		var c := Color(ArtNet.ch(a + 3), ArtNet.ch(a + 4), ArtNet.ch(a + 5))
		var power := ArtNet.ch(a + 2) * master * 2.2 * _daylight_k
		var st := ArtNet.ch(a + 6)
		if st > 0.04 and not bool(Settings.get_value("comfort", "reduce_flashing")) and fmod(_t * lerpf(1.0, 20.0, st), 1.0) > 0.4: power = 0.0   # strobe 1–20 Hz (off with Reduce flashing)
		(m.beam as MeshInstance3D).scale = Vector3.ONE * lerpf(0.4, 1.8, ArtNet.ch(a + 7)) if ArtNet.ch(a + 7) > 0.0 else Vector3.ONE
		(m.beam_mat as ShaderMaterial).set_shader_parameter("color", c)
		(m.beam_mat as ShaderMaterial).set_shader_parameter("power", power)
		(m.lens_mat as StandardMaterial3D).albedo_color = c * (0.3 + power)
		if m.spot: m.spot.light_color = c; m.spot.light_energy = 4.0 * power
	_led_mat.albedo_color = Color(ArtNet.ch(4), ArtNet.ch(5), ArtNet.ch(6)) * master
	_screen_light.light_energy = 0.4 * master

var _laser_ph := [0.0, 0.0, 0.0, 0.0]
func _lasers_dmx(master: float) -> void:
	var modes := ["off", "fan", "scan", "tunnel", "wave"]
	for li in lasers.size():
		var a := 81 + li * 6
		var mode: String = modes[int(ArtNet.ch(a + 1) * 4.99)]
		_laser_ph[li] += get_process_delta_time() * lerpf(0.2, 6.0, ArtNet.ch(a + 5))
		var one: Array = [Color(ArtNet.ch(a + 2), ArtNet.ch(a + 3), ArtNet.ch(a + 4))]
		var keep := lasers_on; lasers_on = ArtNet.ch(a) * master > 0.02
		_laser_one(li, mode, one, _laser_ph[li], ArtNet.ch(a) * master * 2.0)
		lasers_on = keep

## ---------- THE DESK (QLC+ web desk, Zeke 10-23: "strobe, laser patterns, colour picker, an auto mode") ----------
## While QLC+ is on (control < 128 = my engine runs), the stage fixture's extra channels STEER my engine instead of
## replacing it; 0 always means "automatic". Every player gets the same DMX (server broadcast), so all see the same.
const DESK_COLORS := [Color(1, 0.08, 0.08), Color(1, 0.45, 0.05), Color(1, 0.9, 0.1), Color(0.1, 1, 0.25), Color(0.05, 0.95, 1),
	Color(0.1, 0.25, 1), Color(0.6, 0.15, 1), Color(1, 0.2, 0.7), Color(1, 0.97, 0.92)]          # + 10 = rainbow
const DESK_LASERS := ["off", "fan", "scan", "tunnel", "wave"]
var desk := {"look": 0, "color": 0, "hue": -1.0, "strobe": 0.0, "laser": "", "speed": 0.0, "dim": 1.0, "hit": false, "drop": false, "react": 1.0}
var _drop_was := false
func _read_desk() -> void:
	var on: bool = ArtNet.active() and ArtNet.ch(108) < 0.5
	if not on:
		desk = {"look": 0, "color": 0, "hue": -1.0, "strobe": 0.0, "laser": "", "speed": 0.0, "dim": 1.0, "hit": false, "drop": false, "react": 1.0}
		_drop_was = false; return
	var b := func(addr: int) -> int: return ArtNet.dmx[addr - 1]
	var v: int = b.call(109); desk.look = 0 if v < 8 else 1 + clampi((v - 8) / 30, 0, LOOKS.size() - 1)
	v = b.call(110); desk.color = 0 if v < 8 else 1 + clampi((v - 8) / 24, 0, DESK_COLORS.size())
	v = b.call(111); desk.hue = -1.0 if v == 0 else (v - 1) / 254.0
	v = b.call(112); desk.strobe = 0.0 if v == 0 else v / 255.0
	v = b.call(113); desk.laser = "" if v < 8 else DESK_LASERS[clampi((v - 8) / 40, 0, DESK_LASERS.size() - 1)]
	v = b.call(114); desk.speed = 0.0 if v == 0 else pow(4.0, (v - 128) / 127.0)
	v = b.call(115); desk.dim = 1.0 if v == 0 else v / 255.0           # 0 = auto (full) like every desk channel — an idle desk mustn't black out the stage
	desk.hit = b.call(116) >= 128
	var drop: bool = b.call(117) >= 128
	if drop and not _drop_was: _drop_now()                           # the DROP button
	_drop_was = drop
	v = b.call(118); desk.react = 1.0 if v == 0 else lerpf(0.3, 2.5, v / 255.0)

func _desk_palette(pal: Array) -> Array:
	if desk.hue >= 0.0:                                              # the colour picker (hue fader) wins
		var c := Color.from_hsv(desk.hue, 0.95, 1.0)
		return [c, Color.from_hsv(fmod(desk.hue + 0.06, 1.0), 0.8, 1.0)]
	if desk.color == 0: return pal
	if desk.color > DESK_COLORS.size():                              # rainbow: hues march with the beat
		var out := []
		for k in 4: out.append(Color.from_hsv(fmod(beat * 0.125 + k * 0.25, 1.0), 0.9, 1.0))
		return out
	var c2: Color = DESK_COLORS[desk.color - 1]
	return [c2, c2.lerp(Color.WHITE, 0.25)]

## ---------- AUTO DIRECTOR: reads the music like my Blender song analyzer, but live ----------
## It learns the GROOVE's loudness + bass (only while the groove plays, so a breakdown can't drag the reference down):
##   breakdown = well under the groove → calm looks, lasers off · build = loudness climbing (bass pulled) → moves ×2
##   drop = the bass slams back in after ≥4 s of breakdown/build → a hype look, lasers on, a strobe hit · main = groove
## Looks change every phrase (16 beats; 32 in a breakdown), picked from the pool that fits the energy. Every player
## works out the section from what they hear (speed); only the leader (DJ on air / server) changes looks for all.
const POOL := {"idle": [0, 2, 5], "main": [0, 1, 3, 2], "break": [7, 5, 2], "build": [1, 4, 0], "drop": [4, 6, 1]}
var section := "idle"
var _e_fast := 0.0
var _b_fast := 0.0
var _e_main := 0.0               # the groove's loudness / bass — learnt ONLY in main/drop, so a breakdown can't drag it down
var _b_main := 0.0
var _play_t := 0.0
var _quiet_t := 0.0              # how long we've been in a breakdown / build (a drop needs one first)
var _build_t := 0.0
var _trend: Array = []
var _trend_t := 0.0
var _drop_beats := 0.0
var _ph_off := 0.0
var _cur_mult := 1.0
func _director(delta: float) -> void:
	var playing: bool = DJ.music_playing()
	var lv: float = clamp(DJ.level * desk.react, 0.0, 1.0) if playing else 0.0
	_e_fast = lerpf(_e_fast, lv, clamp(delta / 0.6, 0.0, 1.0))
	_b_fast = lerpf(_b_fast, DJ.bass if playing else 0.0, clamp(delta / 0.5, 0.0, 1.0))
	_trend_t += delta
	if _trend_t >= 0.5:
		_trend_t = 0.0; _trend.append(_e_fast)
		if _trend.size() > 8: _trend.pop_front()
	var rising: bool = _trend.size() >= 8 and _trend.back() - _trend.front() > max(0.06, _e_main * 0.2)
	var was := section
	_play_t = _play_t + delta if playing else 0.0
	if not playing or (_e_fast < 0.01 and _play_t > 3.0):
		section = "idle"; _e_main = 0.0; _b_main = 0.0; _quiet_t = 0.0
	elif _play_t < 4.0:                                                 # learning the groove first
		section = "main"
		_e_main = lerpf(_e_main, _e_fast, clamp(delta / 1.0, 0.0, 1.0)); _b_main = lerpf(_b_main, _b_fast, clamp(delta / 1.0, 0.0, 1.0))
	else:
		var bass_back: bool = _b_fast > _b_main * 0.7 and _e_fast > _e_main * 0.7
		match section:
			"break", "build":
				_quiet_t += delta
				if bass_back and _quiet_t > 4.0: section = "drop"                 # the bass slams back in after a breakdown/build
				elif bass_back: section = "main"
				elif rising: section = "build"
			"drop":
				if _drop_beats >= 16.0: section = "main"
			_:
				if _e_fast < _e_main * 0.55: section = "break"; _quiet_t = 0.0
				elif rising and _b_fast < _b_main * 0.5: section = "build"; _quiet_t = 0.0   # a riser over a pulled bass
				else: section = "main"
		if section in ["main", "drop"]:                                  # keep learning the groove (≈ 8 s memory)
			_e_main = lerpf(_e_main, _e_fast, clamp(delta / 8.0, 0.0, 1.0)); _b_main = lerpf(_b_main, _b_fast, clamp(delta / 8.0, 0.0, 1.0))
	_build_t = _build_t + delta if section == "build" else 0.0
	if section == "drop": _drop_beats += bpm / 60.0 * delta
	else: _drop_beats = 0.0
	if not _i_lead(): return
	var want_speed := 1.6 if section == "build" else 1.0
	if want_speed != shared_speed: _local_cmd({"speed": want_speed})          # builds speed the moves up — for everyone
	if desk.look > 0: return                                       # a look picked on the desk overrides the director
	if section != was and (section in ["break", "drop"] or (was == "idle" and section == "main")):
		if section == "drop": _drop_now()
		else: _local_cmd({"look": _pick(section), "lasers": section != "break"})
	elif _beats_in_look >= (32.0 if section == "break" else 16.0):
		_local_cmd({"look": _pick(section), "lasers": section != "break"})

func _pick(sec: String) -> int:
	var pool: Array = POOL.get(sec, POOL.main).filter(func(i): return i != look)
	return pool[randi() % pool.size()] if not pool.is_empty() else (look + 1) % LOOKS.size()

func _drop_now() -> void:
	if not _i_lead(): return
	_local_cmd({"look": _pick("drop"), "lasers": true, "strobe": 1.2})

func fract_beat() -> float:
	return beat - floor(beat)

## pan / tilt in degrees for fixture i of n at phase ph
func _pattern(kind: String, i: int, n: int, ph: float) -> Vector2:
	var u: float = float(i) / max(n - 1, 1) * 2.0 - 1.0          # −1 … +1 across the arch
	match kind:
		"circle": return Vector2(cos(ph + i * 0.6) * 35.0, sin(ph + i * 0.6) * 25.0)
		"sweep": return Vector2(sin(ph) * 55.0, -10.0)
		"figure8": return Vector2(sin(ph) * 40.0, sin(ph * 2.0) * 22.0)
		"fan": return Vector2(u * 60.0 * (0.4 + 0.6 * (0.5 + 0.5 * sin(ph))), 5.0)
		"cross": return Vector2((1.0 if i % 2 == 0 else -1.0) * sin(ph) * 50.0, -5.0)
		"wave": return Vector2(sin(ph + u * 2.5) * 30.0, cos(ph + u * 2.5) * 20.0)
		"bally": return Vector2(sin(ph * 1.3 + i * 2.1) * 45.0 + sin(ph * 2.7 + i) * 15.0, cos(ph * 1.7 + i * 1.3) * 25.0)
		"down": return Vector2(u * 8.0, -35.0)
	return Vector2.ZERO

func _lasers(mode: String, pal: Array, ph: float, kick: float) -> void:
	for li in lasers.size(): _laser_one(li, mode, [(pal[li % pal.size()] as Color).lerp(Color(0.2, 1.0, 0.3), 0.5)], ph, -1.0, kick)

func _laser_one(li: int, mode: String, cols: Array, ph: float, power_override := -1.0, kick := 0.0) -> void:
	if true:
		var L: Dictionary = lasers[li]
		var on := lasers_on and mode != "off"
		(L.mat as ShaderMaterial).set_shader_parameter("color", cols[0])
		(L.mat as ShaderMaterial).set_shader_parameter("power", ((2.5 + kick * 3.0) if power_override < 0.0 else power_override) if on else 0.0)
		for k in LASER_BEAMS:
			var pv: Node3D = L.beams[k]
			pv.visible = on
			if not on: continue
			var v := float(k) / (LASER_BEAMS - 1) * 2.0 - 1.0
			var yaw := 0.0; var pitch := 0.0
			match mode:
				"fan": yaw = v * 35.0 + sin(ph) * 10.0; pitch = 13.0 + sin(ph * 0.5) * 2.5     # from ~9 m up: down to head height ~25 m out
				"scan": yaw = sin(ph * 2.0 + li) * 50.0; pitch = 13.0 + v * 1.5
				"tunnel":
					var a := ph * 0.5 + TAU * k / LASER_BEAMS
					yaw = cos(a) * 18.0; pitch = 12.0 + sin(a) * 5.0
				"wave": yaw = v * 40.0; pitch = 13.0 + sin(ph + v * 3.0) * 3.0
			pv.rotation_degrees = Vector3(pitch, -yaw + (1.0 if li % 2 == 0 else -1.0) * 8.0, 0)   # beams point +Z: a +X rotation tips them DOWN ⇒ pitch > 0 = down

## BPM + beat phase from kick onsets in the music I'm hearing (or 120 bpm when nothing's playing)
func _beat_clock(delta: float) -> void:
	if DJ.music_playing():
		var k: float = DJ.kick
		if k > 0.6 and _prev_kick <= 0.6 and (_last_onset < 0.0 or _t - _last_onset > 0.28):
			if _last_onset > 0.0:
				var iv := _t - _last_onset
				if iv > 0.3 and iv < 1.5:
					_intervals.append(iv)
					if _intervals.size() > 12: _intervals.pop_front()
					var s := _intervals.duplicate(); s.sort()
					var med: float = s[s.size() / 2]
					var b := 60.0 / med
					while b < 90.0: b *= 2.0
					while b > 180.0: b /= 2.0
					bpm = lerpf(bpm, b, 0.3)
			_last_onset = _t
			beat = round(beat)                                       # snap the phase to the kick
		_prev_kick = k
	else:
		bpm = lerpf(bpm, 120.0, clamp(delta * 0.5, 0.0, 1.0))
	var adv := bpm / 60.0 * delta
	beat += adv; _beats_in_look += adv

## who chooses the looks: the DJ on air; offline, me; with nobody on air, the server (shared to everyone)
func _i_lead() -> bool:
	if not Net.online(): return true
	if DJ.on_air: return DJ.current_dj == Props.my_id() or Net.is_server      # (a REFUSED DJ isn't the leader; #9)
	if Net.is_server: return DJ.dj_peer == 0               # the server only leads while nobody's on air
	return false

func _idle_bands() -> Array:
	var out := []
	for i in 16: out.append(0.15 + 0.1 * sin(_t * 2.0 + i * 0.7))
	return out
