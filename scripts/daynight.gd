extends Node
## Day / night — kept by the SERVER and shared with everyone; hosts can cheat it to day or night.
## (Zeke 10-26) a 4-HOUR cycle — 2 h day / 2 h night = a real day at 1:6 — and NOTHING EVER STEPS (field test P2: "day/night
## changes instantaneously and is startling"). Every light/sky/fog value is a continuous function of the SUN'S ELEVATION h,
## from the real formula at 42°N on the equinox, so the twilight lengths come out right by themselves: golden hour ≈ 5.5 min,
## sunset → full night ≈ 16 min, the whole transition ≈ 21 game minutes; dawn mirrors it.
## (research locomotion_daynight_pa_mass_2026-10-26 §2: Wikipedia lux values, log-lux → energy mapping)
## phase 0.00 sunrise → 0.25 noon → 0.50 sunset → 0.75 midnight → 1.0 sunrise.
const CYCLE_S := 4.0 * 3600.0
const LAT := deg_to_rad(42.0)
const CHEAT_S := 30.0                    ## make_day / make_night glide this long instead of snapping
var phase := 0.12                        # start mid-morning
var world: Node
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env: Environment
var sky_mat: Material
var _sync := 0.0
var _target := -1.0                      ## a phase we're gliding to (server resync / cheat), -1 = none
var _glide_rate := 0.0                   ## phase units per second while gliding
var city_lights := 1.0                   ## the window/neon shaders' global (0 noon … 1 night)
var elev_deg := 0.0                      ## the sun's elevation right now (degrees; < 0 = below the horizon)

# keyframes by sun elevation (deg): [h, sun_energy, sun_rgb, ambient, sky_energy, fog_rgb, moon_energy]
const KEYS := [
	[-18.0, 0.0, Color(1, 0.51, 0), 0.16, 0.05, Color(0.043, 0.055, 0.114), 0.26],
	[-12.0, 0.0, Color(1, 0.51, 0), 0.19, 0.08, Color(0.086, 0.102, 0.188), 0.15],
	[-6.0, 0.0, Color(1, 0.51, 0), 0.26, 0.16, Color(0.227, 0.227, 0.345), 0.05],
	[-0.8, 0.0, Color(1, 0.51, 0), 0.42, 0.32, Color(0.549, 0.416, 0.40), 0.0],
	[3.0, 0.55, Color(1, 0.62, 0.27), 0.55, 0.45, Color(0.753, 0.541, 0.392), 0.0],
	[10.0, 1.0, Color(1, 0.81, 0.65), 0.80, 0.80, Color(0.784, 0.706, 0.604), 0.0],
	[30.0, 1.35, Color(1, 0.93, 0.87), 1.0, 1.05, Color(0.749, 0.784, 0.816), 0.0],
]

func _process(delta: float) -> void:
	if _target >= 0.0:                                        # gliding: move toward the target the short way round
		var d := wrapf(_target - phase, -0.5, 0.5)
		var step := _glide_rate * delta
		if abs(d) <= step: phase = _target; _target = -1.0
		else: phase = fposmod(phase + sign(d) * step, 1.0)
	else:
		phase = fposmod(phase + delta / CYCLE_S, 1.0)
	if Net.is_server:
		_synced = true
		_sync -= delta
		if _sync <= 0.0: _sync = 20.0; Net.daytime.rpc(phase)
	_apply()

## instant (tests, stills)
func set_phase(p: float) -> void:
	phase = fposmod(p, 1.0); _target = -1.0; _apply()

## a resync from the server: small drift glides over 2 s (never a snap); a big jump (a host's make_day/night) over CHEAT_S
var _synced := false
func sync_phase(p: float) -> void:
	if not _synced:                                           # the first word from the server (joining): just take it
		_synced = true; set_phase(p); return
	var d: float = abs(wrapf(fposmod(p, 1.0) - phase, -0.5, 0.5))
	if d < 1e-4: return
	_target = fposmod(p, 1.0)
	_glide_rate = d / (2.0 if d < 0.01 else CHEAT_S)

func is_day() -> bool:
	return elev_deg > -0.8

## the sun's elevation (deg) and its direction (unit vector TO the sun, world: +X east, −Z north) at a phase
static func sun_at(p: float) -> Array:
	var ha := (p - 0.25) * TAU                               # hour angle: 0 at noon
	var east := -sin(ha)
	var up := cos(LAT) * cos(ha)                             # declination 0 (equinox)
	var north := -sin(LAT) * cos(ha)
	var v := Vector3(east, up, -north).normalized()
	return [rad_to_deg(asin(clamp(up, -1.0, 1.0))), v]

static func _sample(h: float) -> Array:
	if h <= KEYS[0][0]: return KEYS[0]
	for i in range(1, KEYS.size()):
		var b: Array = KEYS[i]
		if h <= b[0]:
			var a: Array = KEYS[i - 1]
			var t := smoothstep(0.0, 1.0, (h - a[0]) / (b[0] - a[0]))
			return [h, lerpf(a[1], b[1], t), (a[2] as Color).lerp(b[2], t), lerpf(a[3], b[3], t), lerpf(a[4], b[4], t),
				(a[5] as Color).lerp(b[5], t), lerpf(a[6], b[6], t)]
	return KEYS[KEYS.size() - 1]

func _apply() -> void:
	if not sun: return
	var s := sun_at(phase)
	var h: float = s[0]; var to_sun: Vector3 = s[1]
	elev_deg = h
	var k := _sample(h)
	# the sun: follows its real path; fades out over the last 2° (disc gone at −0.8°), its shadow fades from 4° to 0°
	if to_sun.length() > 0.01 and abs(to_sun.y) < 0.999:
		sun.global_basis = Basis.looking_at(-to_sun, Vector3.UP)
	sun.light_energy = k[1] * smoothstep(-0.8, 1.2, h)
	sun.light_color = k[2]
	sun.visible = h > -0.8
	sun.shadow_opacity = smoothstep(0.0, 4.0, h)
	# the moon: opposite the sun (a full moon), fades in through civil twilight, shadow from −4° to −8°
	if moon:
		var mv := -to_sun
		if mv.y < 0.15: mv = Vector3(mv.x, 0.15, mv.z).normalized()   # (keep a moonlit angle, never from below)
		moon.global_basis = Basis.looking_at(-mv, Vector3.UP)
		moon.light_energy = k[6]
		moon.visible = k[6] > 0.002
		moon.shadow_opacity = smoothstep(-4.0, -8.0, h)
	if sky_mat and "energy_multiplier" in sky_mat: sky_mat.energy_multiplier = k[4] * 0.75
	env.ambient_light_energy = k[3]
	env.fog_light_color = k[5]
	env.background_energy_multiplier = lerpf(0.6, 1.0, smoothstep(-6.0, 3.0, h))
	# (11-01 Lumen) the city's lit windows / neon follow the day: 0 by full day (sun ≥ 8°) … 1 from 4° under the horizon
	city_lights = 1.0 - smoothstep(-4.0, 8.0, h)
	RenderingServer.global_shader_parameter_set("city_lights", city_lights)

## OFFLINE TEST (rig_iris "call" path DayNight): sweep a whole cycle at 1-game-second steps → the largest jump of any
## light value between two seconds (must be tiny: nothing steps) + the twilight lengths in game minutes + noon elevation
func check_curve() -> Dictionary:
	var prev := []; var worst := {"sun": 0.0, "ambient": 0.0, "sky": 0.0, "moon": 0.0, "fog": 0.0}
	var n := int(CYCLE_S); var t_set := -1.0; var t_dark := -1.0; var t_gold := -1.0; var noon := -90.0
	for i in n:
		var p := float(i) / n
		var s := sun_at(p); var h: float = s[0]
		noon = max(noon, h)
		var k := _sample(h)
		var se: float = k[1] * smoothstep(-0.8, 1.2, h)
		var cur := [se, k[3], k[4], k[6], k[5]]
		if not prev.is_empty():
			worst.sun = max(worst.sun, abs(cur[0] - prev[0])); worst.ambient = max(worst.ambient, abs(cur[1] - prev[1]))
			worst.sky = max(worst.sky, abs(cur[2] - prev[2])); worst.moon = max(worst.moon, abs(cur[3] - prev[3]))
			var c0: Color = cur[4]; var c1: Color = prev[4]
			worst.fog = max(worst.fog, abs(c0.r - c1.r) + abs(c0.g - c1.g) + abs(c0.b - c1.b))
		prev = cur
		if p > 0.25 and p < 0.75:                               # the afternoon → evening side
			if t_gold < 0.0 and h <= 6.0: t_gold = i
			if t_set < 0.0 and h <= -0.8: t_set = i
			if t_dark < 0.0 and h <= -18.0: t_dark = i
	return {"worst_step": worst, "golden_min": (t_set - t_gold) / 60.0, "sunset_to_night_min": (t_dark - t_set) / 60.0,
		"noon_elev": noon, "cycle_h": CYCLE_S / 3600.0}
