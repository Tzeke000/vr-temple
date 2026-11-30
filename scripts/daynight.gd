extends Node
## Day / night — kept by the SERVER and shared with everyone; hosts can cheat it to day or night.
## (Zeke 10-26) a 4-HOUR cycle — 2 h day / 2 h night = a real day at 1:6 — and NOTHING EVER STEPS (field test P2: "day/night
## changes instantaneously and is startling"). Every light/sky/fog value is a continuous function of the SUN'S ELEVATION h,
## from the real formula at 42°N on the equinox, so the twilight lengths come out right by themselves: golden hour ≈ 5.5 min,
## sunset → full night ≈ 16 min, the whole transition ≈ 21 game minutes; dawn mirrors it.
## (research locomotion_daynight_pa_mass_2026-10-26 §2: Wikipedia lux values, log-lux → energy mapping)
## phase 0.00 sunrise → 0.25 noon → 0.50 sunset → 0.75 midnight → 1.0 sunrise.
const _ShadowQ := preload("res://scripts/shadow_quality.gd")   ## (shadows-1110)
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
var _target := -1.0                      ## (legacy, tests read it) -1 = no correction pending, else the phase the glide lands on
var _glide_rate := 0.0                   ## phase units per second of the CORRECTION on top of the clock (0 = none)
## (misc8d-1121, Zeke VR 11-21 21:05: "the moons PAUSE at night, then rush"; after the server restart "the whole sky went in ~20 s")
## THE CLOCK NEVER STOPS: phase always advances at 1/CYCLE_S; a resync is a CORRECTION `_corr` (phase units still to apply)
## laid on top of it. The old glide moved toward a FIXED target with the clock stopped (the server's phase kept going ⇒ every
## 20 s resync was a pause + a catch-up; a client ahead of the server ran the sky BACKWARD), and any jump ≥ 0.01 (a server
## restart that came back at morning) crossed the whole sky in CHEAT_S. Now:
##   small drift (|d| < BIG_D): the sky's speed stays within [SLOW_K, FAST_K] × normal until it is absorbed — never stops, never reverses
##   a big jump (a restart): always FORWARD, over RESYNC_S (minutes, not seconds)
##   a host's make_day / make_night (`cheat_to`, or a server phase tagged + CHEAT_TAG): CHEAT_S, as designed (10-26)
const BIG_D := 0.01                      ## ≈ 144 game s: below this a resync is drift
const SLOW_K := 0.5                      ## a client AHEAD of the server runs at half speed until the server catches up (never backward)
const FAST_K := 2.0                      ## a client BEHIND runs at up to twice the speed
const RESYNC_S := 240.0                  ## a big resync (server restart, a long hitch) glides FORWARD over 4 real minutes
const CHEAT_TAG := 4.0                   ## a phase ≥ this on the wire = a host's cheat (old clients fposmod it away: protocol-safe)
const SAVE_PATH := "user://daynight.json"  ## (SERVER) the phase survives a restart (+ the wall time that passed while down)
const SAVE_S := 20.0
var _corr := 0.0                         ## phase still to add on top of the clock (signed)
var _corr_rate := 0.0                    ## its speed, phase/s (big + cheat: fixed; drift: per frame from SLOW_K/FAST_K)
var _corr_mode := ""                     ## "" none · "drift" · "big" · "cheat"
var _loaded := false
var _save_t := 0.0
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
	[30.0, 1.35, Color(1, 0.93, 0.87), 1.0, 1.05, Color(0.66, 0.74, 0.86), 0.0],   # (waterhaze-1107: a bluish day haze, was grey-white)
]

## (waterhaze-1107) THE DAY ATMOSPHERE — the city1 sheet's day frames were a white wall: the skyscrapers gone by ~150 m, the
## sky a wash. MEASURED (scratch_wh A/B, the same two frames, mean RGB): fog off still left the near bank at ~220/255 (the
## whole frame over-exposed: the sunset HDRI brightened ×1.05 as the day sky + sun 1.35 + sky ambient under exposure 0.82),
## fog_sky_affect 1 painted the whole sky the grey fog colour, and exp fog 0.008 = 70 % fog at 150 m. So by DAY (the blend
## `day` 0 → 1 as the sun climbs 4° → 20°; dusk/night, day = 0, keep every old value exactly):
##  · the sky shader blends the panorama into a clear blue sky (world.gd sky_shader below);
##  · fog 0.008 → FOG_DAY (~45 % at 250 m, ~75 % at 550 m: the skyline reads across the city, still a haze, not a wall),
##    aerial perspective on (far things fade toward the SKY's colour = blue, not to grey), the sky itself barely fogged;
##  · exposure 0.82 → EXPOSURE_DAY.
## Fog never culled anything (draws are visibility ranges + occlusion — renderbudget before/after in the waterhaze report).
const FOG_NIGHT := 0.008                 ## the world's fog density (dusk / night — world.gd's value)
const FOG_DAY := 0.0026
const SKY_AFFECT_DAY := 0.3
const AERIAL_DAY := 0.8
const SCATTER_DAY := 0.12
const EXPOSURE_NIGHT := 0.82
const EXPOSURE_DAY := 0.62
var fog_base := FOG_NIGHT                ## (destinations.gd: the real cities' thinner CITY_FOG goes here, not into env)
var day := 0.0                           ## 0 dusk/night … 1 full day (the sky shader's blend)

func _process(delta: float) -> void:
	if Net.is_server and not _loaded: _loaded = true; _load_saved()
	phase = advance(delta)
	if Net.is_server:
		_synced = true
		_sync -= delta
		if _sync <= 0.0: _sync = 20.0; Net.daytime.rpc(phase)
		_save_t -= delta
		if _save_t <= 0.0: _save_t = SAVE_S; _save()
	_apply()

## one tick of the clock + whatever correction is pending → the new phase (pure on the state: units drive it with any delta)
func advance(delta: float) -> float:
	var step := delta / CYCLE_S                               # the clock: ALWAYS runs
	if _corr != 0.0:
		var c := 0.0
		if _corr_mode == "drift":                             # speed within [SLOW_K, FAST_K] × normal
			c = clampf(_corr, (SLOW_K - 1.0) * step, (FAST_K - 1.0) * step)
		else:
			c = clampf(_corr, -_corr_rate * delta, _corr_rate * delta)
		_corr -= c; step += c
		if absf(_corr) < 1e-9: _corr = 0.0; _corr_mode = ""; _target = -1.0; _glide_rate = 0.0
	return fposmod(phase + step, 1.0)

## instant (tests, stills)
func set_phase(p: float) -> void:
	phase = fposmod(p, 1.0); _target = -1.0; _corr = 0.0; _corr_mode = ""; _glide_rate = 0.0; _apply()

## a resync from the server (Net.daytime, every 20 s + on join): drift is absorbed by a gentle speed change, a big jump glides
## FORWARD over RESYNC_S, a host's cheat (tagged + CHEAT_TAG) over CHEAT_S
var _synced := false
func sync_phase(p: float) -> void:
	var cheat := p >= CHEAT_TAG
	if cheat: p -= CHEAT_TAG
	p = fposmod(p, 1.0)
	if not _synced:                                           # the first word from the server (joining): just take it
		_synced = true; set_phase(p); return
	if cheat: return cheat_to(p)
	var d: float = wrapf(p - phase, -0.5, 0.5)
	if _corr_mode in ["big", "cheat"] and _corr > 0.0:          # a glide under way: the resync only re-aims what is LEFT, at the
		var f: float = d if d >= 0.0 else (d + 1.0 if d < -BIG_D else d)   # SAME speed (re-timing it every 20 s never finished: Zeno)
		if f >= 0.0: _corr = f; _target = p; return
	if absf(d) < 1e-4: _corr = 0.0; _corr_mode = ""; _target = -1.0; return   # in step (the clock carries on)
	if absf(d) < BIG_D:
		_corr = d; _corr_mode = "drift"; _glide_rate = 0.0
	else:
		_corr = d if d > 0.0 else d + 1.0                     # never backward: the long way round, forward
		_corr_mode = "big"; _corr_rate = _corr / RESYNC_S; _glide_rate = _corr_rate
	_target = p

## a host's make_day / make_night: glide FORWARD over CHEAT_S (the sky never runs backward)
func cheat_to(p: float) -> void:
	p = fposmod(p, 1.0)
	if not _synced:                                           # (as before) the first word ever (offline, no server yet): just take it
		_synced = true; set_phase(p); return
	var d: float = fposmod(p - phase, 1.0)
	if d < 1e-4: return
	_corr = d; _corr_mode = "cheat"; _corr_rate = d / CHEAT_S; _glide_rate = _corr_rate; _target = p

## (SERVER) the phase + the wall clock → user://daynight.json; on start the saved phase + the time that passed while down
func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify({"phase": phase, "unix": Time.get_unix_time_from_system()}))

func _load_saved() -> void:
	if not FileAccess.file_exists(SAVE_PATH): return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not d is Dictionary or not (d.get("phase") is float) or not (d.get("unix") is float): return
	var p: float = float(d.phase); var gap: float = Time.get_unix_time_from_system() - float(d.unix)
	if not is_finite(p) or not is_finite(gap) or gap < 0.0: return
	set_phase(resume_phase(p, gap))
	print("[daynight] resumed phase %.4f (saved %.4f, %.0f s ago)" % [phase, p, gap])

static func resume_phase(saved: float, gap_s: float) -> float:
	return fposmod(saved + maxf(gap_s, 0.0) / CYCLE_S, 1.0)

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

## (rest5b-1114, DK-140 — Zeke 11-13 in VR) CAELITH'S SKY: THREE MOONS rise at night — VERDAI (green, alive, LARGE), ASH (dead
## grey, MEDIUM), CINDER (ember-dark, SMALL) — all smaller than Caelith; lore: profiles/zeke/experiment_191 canon §ADDENDUM 11-13.
## Each moon keeps a FIXED hour-angle offset from the sun + its own declination ⇒ its sky position AND its phase (the lit
## side faces the real sun direction, so crescents/gibbous come out of the geometry) are a pure function of the SERVER-synced
## `phase`: every client sees the same moons in the same places with the same phases (moons_unit MN2). Drawn IN the sky
## shader (no meshes, no draw calls), skipped in the radiance-cubemap pass (lighting unchanged). By day the sun VEY is a
## SMALL disc (~1/5 the old stylised one — Jupiter distance) — the light it gives is unchanged (gameplay; ask Zeke).
##   [name, angular radius deg, hour-angle offset from the sun deg, declination deg, albedo, kind 0 green / 1 grey / 2 ember]
const MOONS := [
	["Verdai", 3.4, 160.0, 14.0, Color(0.32, 0.62, 0.36), 0],
	["Ash", 2.0, 100.0, 4.0, Color(0.56, 0.55, 0.53), 1],
	["Cinder", 1.15, 232.0, 22.0, Color(0.22, 0.17, 0.15), 2],
]
const VEY_DISC_EXP := 22500.0            ## the sun disc's pow() exponent: 900 × 5² ⇒ 1/5 the old disc's diameter

## moon i at phase p → [elevation deg, unit vector TO the moon (world, like sun_at), illuminated fraction 0 new … 1 full]
static func moon_at(i: int, p: float) -> Array:
	var m: Array = MOONS[i]
	var ha := (p - 0.25) * TAU + deg_to_rad(m[2])
	var dec := deg_to_rad(m[3])
	var east := -cos(dec) * sin(ha)
	var up := sin(LAT) * sin(dec) + cos(LAT) * cos(dec) * cos(ha)
	var north := cos(LAT) * sin(dec) - sin(LAT) * cos(dec) * cos(ha)
	var v := Vector3(east, up, -north).normalized()
	var to_sun: Vector3 = sun_at(p)[1]
	return [rad_to_deg(asin(clamp(v.y, -1.0, 1.0))), v, 0.5 * (1.0 - v.dot(to_sun))]

## how much of the moons shows (0 by day … 1 from civil dusk): they come out as the sky darkens, gone by sun +6°
static func moons_vis(h: float) -> float:
	return 1.0 - smoothstep(-3.0, 6.0, h)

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
	# (perf-1105) a faded-out shadow is still RENDERED (opacity is a shading term): off means off. The moon's map was drawn
	# from sunset (−0.8°) to −4° at opacity 0, the sun's from 0° to −0.8°.
	sun.shadow_enabled = sun.shadow_opacity > 0.01 and _ShadowQ.lights_on()   # (shadows-1110) Settings ▸ Graphics ▸ Shadows off
	# the moon: opposite the sun (a full moon), fades in through civil twilight, shadow from −4° to −8°
	if moon:
		var mv := moon_light_dir(phase, to_sun)   # (DK-140) from where the moons ARE (weighted by size × albedo), continuous
		if mv.y < 0.15: mv = Vector3(mv.x, 0.15, mv.z).normalized()   # (keep a moonlit angle, never from below)
		moon.global_basis = Basis.looking_at(-mv, Vector3.UP)
		moon.light_energy = k[6]
		moon.visible = k[6] > 0.002
		moon.shadow_opacity = smoothstep(-4.0, -8.0, h)
		moon.shadow_enabled = moon.visible and moon.shadow_opacity > 0.01 and _ShadowQ.lights_on()
	if sky_mat is ShaderMaterial:
		var sm := sky_mat as ShaderMaterial
		sm.set_shader_parameter("energy", k[4] * 0.75)
		var mvis := moons_vis(h)
		sm.set_shader_parameter("moon_vis", mvis)
		if mvis > 0.0:
			for i in MOONS.size(): sm.set_shader_parameter("moon%d" % i, moon_at(i, phase)[1])
			sm.set_shader_parameter("moon_sun", to_sun)
	elif sky_mat and "energy_multiplier" in sky_mat: sky_mat.energy_multiplier = k[4] * 0.75
	env.ambient_light_energy = k[3]
	env.fog_light_color = k[5]
	day = smoothstep(4.0, 20.0, h)
	env.fog_density = lerpf(fog_base, minf(fog_base, FOG_DAY), day)   # (a real city's own thinner fog stays as it was)
	env.fog_sky_affect = lerpf(1.0, SKY_AFFECT_DAY, day)
	env.fog_aerial_perspective = lerpf(0.0, AERIAL_DAY, day)
	env.fog_sun_scatter = lerpf(0.3, SCATTER_DAY, day)
	env.tonemap_exposure = lerpf(EXPOSURE_NIGHT, EXPOSURE_DAY, day)
	if sky_mat is ShaderMaterial: (sky_mat as ShaderMaterial).set_shader_parameter("day", day)
	env.background_energy_multiplier = lerpf(0.6, 1.0, smoothstep(-6.0, 3.0, h))
	# (11-01 Lumen) the city's lit windows / neon follow the day: 0 by full day (sun ≥ 8°) … 1 from 4° under the horizon
	city_lights = 1.0 - smoothstep(-4.0, 8.0, h)
	RenderingServer.global_shader_parameter_set("city_lights", city_lights)

## the moonlight's direction: the moons' directions weighted by apparent area × albedo × how lit each is × how far above the
## horizon (a smooth 0 → 1 over −6° … 20°) — continuous over the cycle (no shadow jump when a moon sets); none up ⇒ blends
## smoothly to opposite the sun, as before
static func moon_light_dir(p: float, to_sun: Vector3) -> Vector3:
	var acc := Vector3.ZERO
	for i in MOONS.size():
		var m := moon_at(i, p); var r: float = MOONS[i][1]; var c: Color = MOONS[i][4]
		acc += (m[1] as Vector3) * r * r * c.get_luminance() * (0.15 + 0.85 * float(m[2])) * smoothstep(-6.0, 20.0, float(m[0]))
	acc += -to_sun * 0.02                      # a faint pull to the old anti-sun direction: no moon up ⇒ that, and never a switch
	return acc.normalized() if acc.length() > 1e-6 else Vector3.UP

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

## (waterhaze-1107) the sky: the sunset HDRI (Godot's panorama mapping, SKY_COORDS) blended by `day` into a clear day sky —
## deep blue overhead, a pale blue haze band at the horizon, a sun disc + glow where the real sun is. day = 0 ⇒ exactly the
## old PanoramaSkyMaterial (texture × energy).
const SKY_SHADER := """
shader_type sky;
uniform sampler2D pano : source_color, filter_linear;
uniform float energy = 0.75;
uniform float day = 0.0;
uniform vec3 zenith = vec3(0.13, 0.30, 0.66);
uniform vec3 horizon = vec3(0.62, 0.74, 0.88);
uniform vec3 ground = vec3(0.30, 0.32, 0.34);
uniform float vey_exp = 22500.0;       // (DK-140) the sun VEY: a small disc (Jupiter distance)
// (DK-140) the three moons — directions (unit, TO the moon) + the sun's, set by daynight.gd from the synced phase
uniform float moon_vis = 0.0;
uniform vec3 moon0 = vec3(0.0, 1.0, 0.0);
uniform vec3 moon1 = vec3(0.0, 1.0, 0.0);
uniform vec3 moon2 = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_sun = vec3(0.0, -1.0, 0.0);
float mhash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float mnoise(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(mhash(i), mhash(i + vec3(1,0,0)), f.x), mix(mhash(i + vec3(0,1,0)), mhash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(mhash(i + vec3(0,0,1)), mhash(i + vec3(1,0,1)), f.x), mix(mhash(i + vec3(0,1,1)), mhash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// one moon: the disc where EYEDIR is within `rad` of `m`, shaded as a sphere lit from moon_sun (phases come from the geometry);
// returns rgb + coverage in a
vec4 moon_disc(vec3 eye, vec3 m, float rad, vec3 alb, int kind, float seed) {
	float c = dot(eye, m);
	float cr = cos(rad);
	if (c < cr - 0.0004) return vec4(0.0);
	vec3 off = (eye - m * c) / sin(rad);                  // −1 … 1 across the disc
	float l2 = dot(off, off);
	float a = 1.0 - smoothstep(0.94, 1.0, l2);            // a soft (antialiased) limb
	vec3 n = normalize(off - m * sqrt(max(1.0 - l2, 0.0)));   // the sphere's normal facing us
	// surface: two octaves of noise on the sphere (maria / craters / continents), fixed per moon
	vec3 q = n * (kind == 0 ? 1.7 : 3.0) + vec3(seed);     // Verdai: big continents; Ash/Cinder: finer cratering
	float t = mnoise(q) * 0.55 + mnoise(q * 2.3 + 5.0) * 0.3 + mnoise(q * 5.7 + 9.0) * 0.15;
	vec3 col = alb;
	if (kind == 0) col = mix(vec3(0.07, 0.17, 0.34), alb, smoothstep(0.47, 0.53, t));          // Verdai: green land + deep blue sea
	else if (kind == 1) col = alb * (0.72 + 0.5 * t);                                          // Ash: grey, mottled
	else col = alb * (0.7 + 0.6 * t);                                                          // Cinder: ember-dark rock
	float lit = clamp(dot(n, moon_sun) * 1.4 + 0.08, 0.0, 1.0);
	vec3 rgb = col * lit * 1.05 + col * 0.03;            // + a faint planet-shine on the dark side
	if (kind == 0) rgb += vec3(0.85, 0.9, 1.0) * smoothstep(0.64, 0.74, mnoise(q * 2.6 + 7.0)) * lit * 0.45;   // Verdai's clouds
	if (kind == 2) rgb += vec3(1.0, 0.32, 0.06) * smoothstep(0.80, 0.86, mnoise(q * 4.0 + 3.0)) * 0.55;       // Cinder's ember cracks glow (dark side too)
	return vec4(rgb, a * smoothstep(-0.01, 0.02, eye.y));
}
void sky() {
	vec3 p = texture(pano, SKY_COORDS).rgb * energy;
	if (day <= 0.0) { COLOR = p; }
	else {
		float y = EYEDIR.y;
		vec3 d = y >= 0.0 ? mix(horizon, zenith, pow(clamp(y, 0.0, 1.0), 0.45)) : mix(horizon, ground, smoothstep(0.0, 0.15, -y));
		d *= 1.15;
		if (LIGHT0_ENABLED) {
			float c = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
			d += LIGHT0_COLOR * (pow(c, vey_exp) * 40.0 + pow(c, 60.0) * 0.12 + pow(c, 12.0) * 0.2);   // VEY: a small, dim disc + glow
		}
		COLOR = mix(p, d, day);
	}
	// (DK-140) the moons go out through FOG — Godot mixes it in AFTER the environment's fog (sky.glsl), so the moons shine
	// through the night haze that otherwise IS the sky (fog_sky_affect 1 at night); background pass only, so the radiance
	// map / the lighting stay exactly as before
	if (moon_vis > 0.0 && !AT_CUBEMAP_PASS) {
		vec4 m0 = moon_disc(EYEDIR, moon0, 0.05934, vec3(0.32, 0.62, 0.36), 0, 11.0);   // Verdai 3.4°
		vec4 m1 = moon_disc(EYEDIR, moon1, 0.03491, vec3(0.56, 0.55, 0.53), 1, 23.0);   // Ash 2.0°
		vec4 m2 = moon_disc(EYEDIR, moon2, 0.02007, vec3(0.22, 0.17, 0.15), 2, 37.0);   // Cinder 1.15°
		float k = moon_vis * mix(0.5, 1.0, smoothstep(0.0, 0.35, EYEDIR.y));   // low moons sit deeper in the haze
		vec3 pm = m2.rgb * m2.a; float pa = m2.a;                             // composite far → near (premultiplied)
		pm = m1.rgb * m1.a + pm * (1.0 - m1.a); pa = m1.a + pa * (1.0 - m1.a);
		pm = m0.rgb * m0.a + pm * (1.0 - m0.a); pa = m0.a + pa * (1.0 - m0.a);
		if (pa > 0.0) { FOG = vec4(pm / pa, pa * k); }
	}
}
"""
static var _sky_shd: Shader
static func sky_shader() -> Shader:
	if _sky_shd == null: _sky_shd = Shader.new(); _sky_shd.code = SKY_SHADER
	return _sky_shd
