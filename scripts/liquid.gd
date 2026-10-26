extends Node3D
## LIQUID in a container (Zeke 10-23: "a glass full of water and you can pour it into a different container").
## Child of a cylinder prop (origin at its centre, axis = local Y). The industry pattern (research §1): a VOLUME per
## container + a surface shader that stays level and wobbles + a stream that is pure looks.
##  · how much a tilted cylinder can hold = the liquid whose level just reaches the LOWEST rim point; anything over that
##    pours out of that point (numerical integration over the cross-section — works at any tilt)
##  · the level the shader shows = the plane height that leaves exactly `volume` below it (bisection, same integral)
##  · the stream: a ballistic arc from the lip; where it lands inside another container's mouth, that one fills (colours mix)
##  · AUTHORITY: the peer that simulates the container works out its pour; volumes are synced through Water (server)

const RHO := 1000.0
var radius := 0.035                  # inner
var height := 0.11                   # inner
var volume := 0.0                    # m³
var color := Color(0.55, 0.78, 0.95, 0.55)
var shell_kg := 0.2
var infinite := false                # a fountain/tap: never runs dry
var sealed := false                  # stoppered (a corked potion flask): sloshes but never pours — it spills only if it BREAKS
var id := ""
var prop: RigidBody3D
var _liq: MeshInstance3D
var _mat: ShaderMaterial
var _stream: MeshInstance3D
var _sim: ImmediateMesh
var _wob := Vector2.ZERO             # surface tilt from sloshing (spring)
var _wob_v := Vector2.ZERO
var _prev_v := Vector3.ZERO
var pouring := 0.0                   # m³/s right now (for looks + tests)
var poured_into := ""
var lands := Vector3.ZERO           # where the stream ends (tests + me)

const SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;
uniform vec4 body_color : source_color = vec4(0.55, 0.78, 0.95, 0.55);
uniform vec4 top_color : source_color = vec4(0.75, 0.9, 1.0, 0.75);
uniform vec3 plane_point = vec3(0.0);
uniform vec3 plane_normal = vec3(0.0, 1.0, 0.0);
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	if (dot(wpos - plane_point, plane_normal) > 0.0) discard;
	if (FRONT_FACING) { ALBEDO = body_color.rgb; ALPHA = body_color.a; }
	else { ALBEDO = top_color.rgb; ALPHA = top_color.a; NORMAL = normalize((VIEW_MATRIX * vec4(plane_normal, 0.0)).xyz); }
	ROUGHNESS = 0.05; SPECULAR = 0.7;
}
"""

func capacity() -> float:
	return PI * radius * radius * height

func _ready() -> void:
	prop = get_parent() as RigidBody3D
	if prop and "prop_id" in prop: id = str(prop.prop_id)
	add_to_group("liquid")
	var headless := DisplayServer.get_name() == "headless"
	if headless: return
	_liq = MeshInstance3D.new(); var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.97; cm.bottom_radius = radius * 0.97; cm.height = height * 0.99; cm.radial_segments = 24
	_liq.mesh = cm
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	_liq.material_override = _mat; _liq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_liq); Solid.decor(_liq)
	_sim = ImmediateMesh.new(); _stream = MeshInstance3D.new(); _stream.mesh = _sim; _stream.top_level = true
	var smat := StandardMaterial3D.new(); smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; smat.roughness = 0.05
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED; _stream.material_override = smat
	add_child(_stream); Solid.decor(_stream)
	# the glass itself: see-through (the prop drew an opaque cylinder)
	if prop:
		for mi in prop.find_children("*", "MeshInstance3D", false, false):
			if mi == _liq: continue
			var g := StandardMaterial3D.new(); g.albedo_color = Color(0.85, 0.92, 1.0, 0.18); g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.roughness = 0.03; g.metallic_specular = 0.9; g.cull_mode = BaseMaterial3D.CULL_BACK
			mi.material_override = g

## ---------- geometry (container frame: axis Y, bottom at y = −height/2, the liquid leans toward +X') ----------
## volume below a plane whose axial height across the cross-section is z(x) = c + x·t  (t = tan tilt), clamped 0..h
func _vol(c: float, t: float) -> float:
	var n := 20; var v := 0.0; var dx := 2.0 * radius / n
	for i in n:
		var x := -radius + (i + 0.5) * dx
		var w := 2.0 * sqrt(max(radius * radius - x * x, 0.0))
		v += w * clamp(c + x * t, 0.0, height) * dx
	return v

func _tilt() -> Array:           # [tan(tilt), lean direction in container xz, cos tilt]
	var up_local: Vector3 = (global_transform.basis.inverse() * Vector3.UP).normalized()
	var ct: float = clamp(up_local.y, -1.0, 1.0)
	var lean := Vector2(-up_local.x, -up_local.z)          # the low side of the rim
	var t: float = 0.0 if ct >= 0.9999 else (sqrt(1.0 - ct * ct) / max(ct, 0.02))
	if ct <= 0.02: t = 50.0                                 # on its side or upside down: it can't hold anything
	return [t, lean.normalized() if lean.length() > 1e-4 else Vector2(1, 0), ct]

func max_hold() -> float:
	var tl := _tilt()
	if tl[2] <= 0.02: return 0.0
	return _vol(height - radius * tl[0], tl[0])

func _level_c(t: float) -> float:   # the plane (axial centre height c) that leaves `volume` below it
	var lo := -radius * t - 0.01; var hi := height + radius * t + 0.01
	for i in 22:
		var mid := (lo + hi) * 0.5
		if _vol(mid, t) < volume: lo = mid
		else: hi = mid
	return (lo + hi) * 0.5

## ---------- simulation ----------
func is_mine() -> bool:
	if prop == null: return true
	return not Net.online() or prop.owner_peer == Props.my_id() or (Net.is_server and prop.owner_peer == 1)

var _last_o := Vector3.INF
var _last_up := Vector3.ZERO
var _last_v := -1.0
var _last_wob := 1.0
func _physics_process(delta: float) -> void:
	_slosh(delta)
	# at rest, nothing to do (bug sweep 10-23: 5 cups did the full integral + shader updates every tick)
	var b: Basis = global_transform.basis
	var o: Vector3 = global_transform.origin
	if pouring == 0.0 and o.is_equal_approx(_last_o) and b.y.is_equal_approx(_last_up) and is_equal_approx(volume, _last_v) and _wob.length() < 0.002 and _last_wob < 0.002: return
	_last_o = o; _last_up = b.y; _last_v = volume; _last_wob = _wob.length()
	pouring = 0.0; poured_into = ""
	if volume <= 1e-7: _draw_stream([]); _show(); return
	var excess := 0.0 if sealed else volume - max_hold()
	var path := []
	if excess > 1e-7:
		var rate: float = min(excess / 0.18 + 2e-5, 6e-4)              # m³/s (≈ 0.6 L/s max)
		var dv: float = min(rate * delta, volume)
		pouring = dv / delta
		path = _stream_path()
		if not path.is_empty(): lands = path.back()
		if is_mine():
			var dst = _catcher(path)
			if dst: poured_into = dst.id
			Water.transfer(self, dst, dv)
	_draw_stream(path)
	_show()
	if prop and is_mine(): prop.mass = shell_kg + RHO * volume; prop.set_meta("shell_kg", shell_kg)

## where the lowest rim point is, in the world
func _lip() -> Vector3:
	var tl := _tilt(); var d: Vector2 = tl[1]
	return global_transform * Vector3(d.x * radius, height * 0.5, d.y * radius)

func _stream_path() -> Array:
	var lip := _lip()
	var out: Vector3 = (_lip() - global_transform * Vector3(0, height * 0.5, 0)); out.y = 0
	var head: float = max(volume - max_hold(), 0.0) / (PI * radius * radius)   # how far the level stands over the lip
	var v0: Vector3 = (out.normalized() if out.length() > 1e-4 else Vector3.FORWARD) * clamp(sqrt(2.0 * Strength.G * head), 0.15, 0.7)
	var pts := [lip]; var p := lip; var v := v0
	var space := get_world_3d().direct_space_state
	for i in 14:
		var dt := 0.035
		var np: Vector3 = p + v * dt; v += Vector3(0, -Strength.G, 0) * dt
		var q := PhysicsRayQueryParameters3D.create(p, np, Layers.WORLD | Layers.PROPS | Layers.HELD)
		if prop: q.exclude = [prop.get_rid()]
		var h := space.intersect_ray(q)
		if not h.is_empty(): pts.append(h.position); return pts
		pts.append(np); p = np
	return pts

## the container whose mouth the stream falls into (its mouth: the top disc)
func _catcher(path: Array):
	if path.size() < 2: return null
	for c in get_tree().get_nodes_in_group("liquid"):
		if c == self: continue
		var mouth: Vector3 = c.global_transform * Vector3(0, c.height * 0.5, 0)
		var upv: Vector3 = c.global_transform.basis.y.normalized()
		if upv.y < 0.5: continue
		for i in range(1, path.size()):
			var a: Vector3 = path[i - 1]; var b: Vector3 = path[i]
			var da: float = (a - mouth).dot(upv); var db: float = (b - mouth).dot(upv)
			if da >= 0.0 and db < 0.0:                                  # crossed its mouth plane going down
				var x: Vector3 = a.lerp(b, da / (da - db))
				var r: Vector3 = (x - mouth) - upv * (x - mouth).dot(upv)
				if r.length() < c.radius * 1.1: return c
	return null

func _slosh(delta: float) -> void:
	if prop == null or delta <= 0.0: return
	var v: Vector3 = prop.linear_velocity
	var acc: Vector3 = (v - _prev_v) / delta; _prev_v = v
	var a2 := Vector2(acc.x, acc.z).limit_length(30.0)
	_wob_v += (-_wob * 180.0 - _wob_v * 5.0 - a2 * 0.004) * delta        # a damped spring the motion kicks
	_wob += _wob_v * delta
	_wob = _wob.limit_length(0.35)

func _show() -> void:
	if _mat == null: return
	_liq.visible = volume > 1e-7
	if not _liq.visible: return
	var tl := _tilt(); var c := _level_c(tl[0])
	var d: Vector2 = tl[1]
	var on_axis: Vector3 = global_transform * Vector3(0, -height * 0.5 + c, 0)   # the plane passes through the axis at c
	if sealed:      # a stoppered vessel can be turned upside down: the liquid sits at whatever end is LOW (fill ≈ linear in height)
		var uy: float = abs(global_transform.basis.y.normalized().y)
		var e: float = uy * height * 0.5 + sqrt(max(1.0 - uy * uy, 0.0)) * radius
		on_axis = global_transform.origin + Vector3(0, -e + 2.0 * e * clamp(volume / capacity(), 0.0, 1.0), 0)
	var n := Vector3(_wob.x, 1.0, _wob.y).normalized()
	_mat.set_shader_parameter("plane_point", on_axis)
	_mat.set_shader_parameter("plane_normal", n)
	_mat.set_shader_parameter("body_color", color)
	_mat.set_shader_parameter("top_color", Color(color.r * 1.15, color.g * 1.15, color.b * 1.15, min(color.a + 0.2, 0.95)))

func _draw_stream(pts: Array) -> void:
	if _sim == null: return
	_sim.clear_surfaces()
	if pts.size() < 2 or pouring <= 0.0: return
	var cam := get_viewport().get_camera_3d()
	var w: float = clamp(sqrt(pouring) * 0.4, 0.003, 0.012)
	(_stream.material_override as StandardMaterial3D).albedo_color = Color(color.r, color.g, color.b, 0.7)
	_sim.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for p in pts:
		var side := Vector3.RIGHT
		if cam: side = (cam.global_position - (p as Vector3)).cross(Vector3.UP).normalized()
		_sim.surface_add_vertex(p - side * w); _sim.surface_add_vertex(p + side * w)
	_sim.surface_end()
