extends Node
## Day / night (Zeke 10-23): a 6-hour cycle — 3 h of daylight, 3 h of night — kept by the SERVER and
## shared with everyone; hosts can cheat it to day or night instantly ("make_day" / "make_night").
## phase 0.00 sunrise → 0.25 noon → 0.50 sunset → 0.75 midnight → 1.0 sunrise.
const CYCLE_S := 6.0 * 3600.0
var phase := 0.12                # start mid-morning
var world: Node
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env: Environment
var sky_mat: Material
var _sync := 0.0

func _process(delta: float) -> void:
	phase = fposmod(phase + delta / CYCLE_S, 1.0)
	if Net.is_server:
		_sync -= delta
		if _sync <= 0.0: _sync = 20.0; Net.daytime.rpc(phase)
	_apply()

func set_phase(p: float) -> void:
	phase = fposmod(p, 1.0); _apply()

func is_day() -> bool:
	return phase < 0.5

func _apply() -> void:
	if not sun: return
	var day := is_day()
	var sun_t: float = phase / 0.5 if day else 0.0                      # 0..1 across the day
	var elev: float = sin(PI * sun_t)                                   # 0 at sunrise/sunset, 1 at noon
	sun.rotation = Vector3(-deg_to_rad(5.0 + 70.0 * elev), deg_to_rad(50.0 + 180.0 * sun_t), 0)
	sun.light_energy = (0.25 + 1.1 * elev) if day else 0.0
	sun.light_color = Color(1.0, 0.62 + 0.3 * elev, 0.42 + 0.45 * elev)
	sun.visible = day
	var night_t: float = 0.0 if day else sin(PI * (phase - 0.5) / 0.5)  # 0 at dusk/dawn, 1 at midnight
	moon.visible = not day
	moon.light_energy = 0.12 + 0.18 * night_t
	var sky_e: float = (0.35 + 0.75 * elev) if day else (0.08 - 0.05 * night_t)
	if sky_mat and "energy_multiplier" in sky_mat: sky_mat.energy_multiplier = sky_e
	env.ambient_light_energy = (0.45 + 0.6 * elev) if day else 0.18
	env.fog_light_color = Color(0.55, 0.38, 0.30).lerp(Color(0.75, 0.72, 0.7), elev) if day else Color(0.07, 0.08, 0.16)
	env.background_energy_multiplier = 1.0 if day else 0.6
