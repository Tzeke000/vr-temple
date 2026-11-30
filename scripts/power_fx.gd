extends RefCounted
## PLACEHOLDER POWER LOOKS (powersfw-1110, list: VR-241) — what a STUB power shows so menus + net can be tested in the
## headset: a small soft coloured puff at the palm when a cast lands, and a charge orb that grows while a hand forms.
## No damage, no physics impulse, no light, no shadow. PHOTOSENSITIVITY (strobe_comfort.gd, WCAG 2.3.1): nothing here
## flashes — the puff fades IN over ≥ OFF_RISE_S and out slower, so one cast is one slow swell, never a flash; and a
## pool cap keeps a spam of casts from becoming a field of pulses.
const StrobeComfort := preload("res://scripts/strobe_comfort.gd")
const MAX_PUFFS := 16                     ## alive at once, everyone's together (perf + "not a strobe field")
const RISE_S := 0.34                      ## ≥ StrobeComfort.OFF_RISE_S (unit checks)
const FADE_S := 0.7
static var _alive: Array = []
static var spawned := 0                  ## tests: puffs asked for + accepted (headless counts, draws nothing)

static func headless() -> bool: return DisplayServer.get_name() == "headless"

## (fix5a-1113) the puff + the charge orb warmed under the loading cover (fx_warm.gd) — a first cast never builds them
static var _warm_reg := false
static func warm_register() -> void:
	if _warm_reg: return
	_warm_reg = true
	FxWarm.register("power_puff", func() -> Node3D:
		var n := Node3D.new()
		for col in [Color(1, 1, 1)]:
			var mi := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.005; sm.height = 0.01; sm.radial_segments = 12; sm.rings = 6
			mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var m := _mat(col); m.albedo_color.a = 0.3; mi.material_override = m; n.add_child(mi)
		return n)

static func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col.r, col.g, col.b, 0.0)
	return m

## a cast landed: a soft puff at `at` (tier 2/4 = bigger, never brighter). Returns the node (null when headless / capped)
static func puff(parent: Node, at: Vector3, col: Color, tier := 1) -> MeshInstance3D:
	_alive = _alive.filter(func(n): return is_instance_valid(n))
	if parent == null or not parent.is_inside_tree() or _alive.size() >= MAX_PUFFS: return null
	spawned += 1
	if headless(): return null
	var mi := MeshInstance3D.new(); mi.name = "PowerPuff"
	var sm := SphereMesh.new(); sm.radius = 0.07 * sqrt(float(maxi(tier, 1))); sm.height = sm.radius * 2.0
	sm.radial_segments = 12; sm.rings = 6
	mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := _mat(col); mi.material_override = m
	parent.add_child(mi); mi.global_position = at; mi.scale = Vector3.ONE * 0.4
	_alive.append(mi)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.55, RISE_S)
	tw.parallel().tween_property(mi, "scale", Vector3.ONE * 1.6, RISE_S + FADE_S)
	tw.tween_property(m, "albedo_color:a", 0.0, FADE_S)
	tw.tween_callback(mi.queue_free)
	return mi

## the charge orb on a forming hand: grows with progress (0..1), soft and steady — no blink when it becomes ready
static func make_orb(parent: Node, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.name = "PowerChargeOrb"
	var sm := SphereMesh.new(); sm.radius = 0.04; sm.height = 0.08; sm.radial_segments = 10; sm.rings = 5
	mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = _mat(col); mi.visible = false
	parent.add_child(mi)
	return mi

static func set_orb(mi: MeshInstance3D, at: Vector3, progress: float, ready: bool) -> void:
	if mi == null or not is_instance_valid(mi): return
	mi.visible = progress > 0.0
	if not mi.visible: return
	mi.global_position = at
	mi.scale = Vector3.ONE * lerpf(0.25, 1.0, progress)
	(mi.material_override as StandardMaterial3D).albedo_color.a = 0.35 + (0.2 if ready else 0.15 * progress)
