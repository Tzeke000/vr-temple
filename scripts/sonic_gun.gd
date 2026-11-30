extends "res://scripts/prop.gd"
## AURELION SONIC-1 "Quiet Thunder" — a WORKING sonic cannon (sonic_gun_1108, Zeke 11-08). Zeke's Meshy model
## (props/sonic_cannon, origin bottom-centre; the DISH = the muzzle is at local −X, bore centre y ≈ 0.192).
## PISTOL SIZE (sonic-1110, DK-49, Zeke 11-08: "the size of a PISTOL", grip = a real pistol grip): 0.40 × 0.30 × 0.20 m, scaled so
## the GRIP is a real one — 32 mm wide (Glock 17 frame ~32–34 mm), ~110 mm long (a big-bore grip, Desert Eagle class). Every
## length in this file is the old 0.95 m prep × SIZE_K. The lobby case + armory copies load the same GLB ⇒ all SONIC-1s are identical.
## The lobby case copy (stage_tower.gd) + the armory rack copy stay display-only; this one lives in THE ARMORY (sonic_station.gd, armorymove-1109).
##
## ═══ HOW IT WORKS ═══
## · POWER CELL = the magazine: CELL_MAX = 10 charges, shown on the gun (10 segments on the cell, cyan = left, dark = spent)
##   and on every loose cell (sonic_cell.gd). The SERVER owns the count (sonic_station.gd); my copy predicts.
## · HOLD the trigger: it CHARGES on the SIMULATION clock (physics delta, not wall time) — a rising whine, the emitter ring
##   on the dish spins up and glows. (Zeke's revised spec 11-08, via Iris:) at FULL CHARGE (CHARGE_FULL_S = 1.5 s held) IT
##   FIRES BY ITSELF, still held — there is no partial-charge shot.
## · RELEASE before full ⇒ it POWERS DOWN (a falling whine): NO shot and NO charge spent (decided here: the cell is only
##   drawn when the shockwave actually leaves — a powered-down attempt costs nothing but the 1.5 s). To charge again, pull
##   the trigger again (holding it after a shot does not start the next one).
## · Empty cell: the trigger only clicks. RELOAD (open question to Zeke → default, one constant RELOAD_MODE in
##   sonic_station.gd): CELL SWAP from the rack beside the gun — grab a fuller cell and bring it to the gun's cell bay;
##   the charges trade places (the cell in your hand now holds what the gun had). Cells resting on the rack recharge.
## · THE SHOT: a supersonic shockwave ball (sonic_station.gd ShockBall) — launch 400…680 m/s (Mach 1.2…2.0), quadratic air
##   drag slows it, it is gone when spent / out of range / out of everyone's sight; it hits solids AND players.
## · RECOIL ≈ a Desert Eagle .50 AE in the WRIST ONLY (recoil_profile.gd, data/recoil/deagle_50ae.tres): the gun flips
##   muzzle-up in the hand and recovers; the player's body never moves. A SECOND HAND anywhere except the barrel tip (the
##   dish, x < TIP_X) halves it. The ball carries the same momentum the gun recoils with (momentum conservation).
const MUZZLE := Vector3(-0.2063, 0.1924, 0.0)        ## just in front of the dish, on the bore axis (my frame)
const BAY := Vector3(-0.0244, 0.0737, 0.0)         ## (props-1108) the MAGWELL: the centre of the magazine under the body (Zeke's model has
                                                  ## it built in); a fresh cell is swapped in here. Its 10 charge hoops wrap that magazine
const MAG_BANDS := {"band_y0": -0.0232, "band_y1": 0.0223, "band_r": 0.0370}   ## measured on the model (Ø 0.072 × 0.135 m magazine)
const TIP_X := -0.1263                             ## the barrel tip / dish: x < this ⇒ a second hand may NOT grab there
## the rear (trigger) grip = the pistol grip + the front grip = the magazine (Zeke's model: the cell under the body); the
## armory's rack copy uses these too (armory.gd). reach = how far from the point a hand (its pickup, ON the collision palm)
## still slides onto it — the palm STOPS at the surface, so a reach is the part's own half-thickness (the magazine is Ø 72 mm)
## + the palm's ~3 cm + slack; where reaches overlap the NEAREST grip wins (prop.gd). The pistol grip's point is the MIDDLE of
## the grip (where the palm centres, 30–32 mm wide), not its flared base (sonic-1110).
## (sonic6b-1114, Zeke 11-14: "held like a pistol from BONELAB") the pistol grip carries the SAME handle snap as the 6B service
## pistol (firearm.gd GRIPS[0]): "axis" = up the grip, raked 12° toward the muzzle (measured on the mesh: the grip's mid-line
## runs x 0.141 → 0.130 over y 0.02 → 0.07 = the service pistol's (0, 0.977, −0.211) turned into my muzzle −X frame), "edge" =
## the muzzle ⇒ the grip lies IN the fist along the OpenXR grip pose, the muzzle toward the knuckles, like BONELAB's pistol grip.
const GRIPS := [{"at": Vector3(0.128, 0.072, 0.0), "curl": Vector2(0.95, 0.85), "axis": Vector3(-0.211, 0.977, 0.0), "edge": Vector3(-1, 0, 0), "reach": 0.11, "pose": "pistol"},
	{"at": Vector3(-0.0253, 0.0589, 0.0), "curl": Vector2(0.95, 0.9), "reach": 0.10, "pose": "rifle_fore"}]   # (holdposes-1114) hand poses
var CELL_MAX := 10                                ## = the LOADED cell's capacity (SonicCells, data/sonic/cells.json)
const CHARGE_FULL_S := 1.5
const MIN_CHARGE_S := CHARGE_FULL_S       ## the server's rate check: two shots of one gun are ≥ a full charge apart
const SIZE_K := 0.421                     ## (sonic-1110) this prep ÷ the old 0.95 m one (0.2107 / 0.5004 of Zeke's Meshy file)
const MASS_KG := 2.0                     ## (sonic-1110, DK-49) a Desert Eagle .50 AE: 4 lb 5.8 oz ≈ 1.99 kg empty (Magnum Research) —
                                         ## = the recoil profile's reference gun_kg (data/recoil/deagle_50ae.tres), so the free-recoil math is its own
const RECOIL_RES := "res://data/recoil/deagle_50ae.tres"

var cell := 10                       ## charges left in the loaded cell (server truth, my copy predicts)
var cell_kind := "small"             ## the loaded cell's KIND (SonicCells) — only sizes the bay accepts seat
var adapters: Array = []             ## (hook, Zeke 11-08: later) adapters on the bay — data "adapters": extra sizes it seats
var _cell_look: Node3D
var shots := 0                       ## (tests) shots fired from THIS copy
var dry_clicks := 0
var power_downs := 0                 ## (tests) releases before full charge
var _wind_down := 0.0                ## 1 → 0: the whine falling after a power-down
var last_shot := {}
var recoil: RecoilProfile
var kick := RecoilProfile.State.new()
var sim_t := 0.0                     ## my own simulation clock (sum of physics deltas)
var charging := false
var charge_t := 0.0                  ## sim seconds the trigger has been held (while it can fire)
var remote_charging := false         ## someone else's copy is charging (seen through the station relay)
var bot_hands := 0                   ## (tests: a bot holding me says how many of its hands are on me)
var _shot_seq := 0
## recoil measurement (tests): barrel elevation at the shot + the peak rise after it, sim-time window
var rise_peak_deg := 0.0
var rise_back_deg := 0.0             ## the rise left RECOVER_CHECK_S after the shot
var _rise_t0 := -1.0
var _rise_el0 := 0.0
var _segs: Array = []               ## the loaded cell's 10 glow hoops
var _shown := -1
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _core_mat: StandardMaterial3D
var _whine: AudioStreamPlayer3D
var _charge_snd: AudioStreamPlayer3D        ## (7B) the real charge sound (sonic_sfx.real_charge)
var _click: AudioStreamPlayer3D
var _seat: AudioStreamPlayer3D           ## (a7b-1116) a cell SEATS in the bay (real_7b/energy_cell_seat)
var seats_heard := 0                     ## (tests) seat clicks asked for — headless too (no player there)
var _spin := 0.0

## set me up as the SONIC-1 (call before add_child)
func configure(id := "sonic_1") -> void:
	prop_id = id; model_path = "res://props/sonic_cannon/sonic_cannon.glb"; material_name = "metal"; mass_kg = MASS_KG; mass_why = "Zeke's SONIC-1 spec weight — a hollow device, not solid metal"
	# the rear (trigger) grip + the front grip; anywhere else = a free grab (XR Tools' contact grab), except the dish
	grips = GRIPS.duplicate(true)
	# (sonic6b-1114) two hands = the PISTOL's two-hand hold (firearm.gd, BONELAB VirtualController via the grab driver's aim),
	# NOT 6A's B&S support hand (prop.gd _hold_step) — the same opt-out every 6B gun sets
	own_two_hand = true

func _ready() -> void:
	grip_only = true                             # (g7a-1115) the grab-only-at-a-grip rule, now prop.gd's class (was here: DK-49)
	super._ready()
	set_meta("weapon", true)
	set_meta("blunt", "gun")                     # (damage6a-1114) a pistol-whip club (damage.gd BLUNT)
	process_physics_priority = 100            # the recoil rides ON TOP of whatever the hold (VR spring / bot hand) set this tick
	recoil = load(RECOIL_RES) if ResourceLoader.exists(RECOIL_RES) else RecoilProfile.deagle()
	action_pressed.connect(func(_p): trigger(true))
	action_released.connect(func(_p): trigger(false))
	_build_fx()
	_build_red_dot()

## ---------- (guns8e-1121) THE SIGHT'S RED DOT (Zeke VR 20:14: "it has a rail + a SIGHT already but NO red dot") ----------
## The model's reflex hoop (measured on the mesh: an open window x 0.027–0.058, y 0.26–0.296, z ±0.022, looking down −X) gets the
## firearm's reflex glass (red_dot.gdshader: the dot is drawn along the BORE — collimated, parallax-free, zeroed to where the ball
## flies at range). The glass quad's −Z = my bore (−X): Basis(UP, 90°).
const DOT_AT := Vector3(0.042, 0.278, 0.0)
const DOT_GLASS_M := 0.036
var dot_glass: MeshInstance3D = null      ## (tests)
func _build_red_dot() -> void:
	var gl := MeshInstance3D.new(); gl.name = "DotGlass"
	var q := QuadMesh.new(); q.size = Vector2(DOT_GLASS_M, DOT_GLASS_M); gl.mesh = q
	gl.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), DOT_AT)
	var sm := ShaderMaterial.new(); sm.shader = load("res://scripts/red_dot.gdshader")
	sm.set_shader_parameter("dot_rad", 0.0015)
	gl.material_override = sm; gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gl); dot_glass = gl

## ---------- the trigger ----------
## desktop: player_flat calls use() on mouse-down and use_release() on mouse-up
func use() -> void: trigger(true)
func use_release() -> void: trigger(false)

func trigger(on: bool) -> void:
	if on == charging: return
	if on:
		if cell < shot_cost():
			dry_clicks += 1
			if _click: _click.play()
			return
		charging = true; charge_t = 0.0
		_station_call("charging", [prop_id, true])
	else:
		charging = false                                   # let go before full: POWER DOWN (no shot, nothing spent)
		_station_call("charging", [prop_id, false])
		if charge_t > 0.0: power_downs += 1; _wind_down = 1.0
		charge_t = 0.0

func charge_frac() -> float: return clampf(charge_t / CHARGE_FULL_S, 0.0, 1.0)

func hands() -> int:
	if is_picked_up(): return 2 if (_grab_driver and _grab_driver.secondary) else 1
	return bot_hands

func muzzle_world() -> Vector3: return global_transform * MUZZLE
func barrel_dir() -> Vector3: return (-global_basis.x).normalized()
func bay_world() -> Vector3: return global_transform * BAY

func _fire(power: float) -> void:
	var st = _station()
	if st == null: return
	_shot_seq += 1
	var key := "%d:%d" % [Props.my_id(), _shot_seq]
	cell -= shot_cost()                                # predicted; the server's count comes back in its charges message
	shots += 1
	var h := hands()
	kick.kick(sim_t, recoil, power, h)
	_rise_t0 = sim_t; _rise_el0 = _elev(); rise_peak_deg = 0.0; rise_back_deg = 0.0
	last_shot = {"key": key, "power": snappedf(power, 0.001), "hands": h, "v0": snappedf(st.launch_speed(power), 0.1), "cell_after": cell,
		"sim_t": snappedf(sim_t, 0.0001)}
	st.fire(self, key, muzzle_world(), barrel_dir(), power)
	if is_picked_up():
		var c = get_picked_up_by_controller()
		if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", recoil.haptic * (0.4 + 0.6 * power), recoil.haptic_s)

func _elev() -> float: return rad_to_deg(asin(clampf(barrel_dir().y, -1.0, 1.0)))

## the server's count (or a swap) for my cell
func set_cell(n: int) -> void: cell = clampi(n, 0, CELL_MAX)

## (props-1108, Zeke 11-08) ENERGY: `cell` counts energy UNITS (one SONIC-1 shot = 1 unit; the small cell holds 10). Each
## gun spends its data cost a shot and SEATS only the cell sizes it accepts (SonicCells, data/sonic/cells.json "guns").
func shot_cost() -> int: return SonicCells.cost(prop_id)
func accepts(kind: String) -> bool:
	var ov = get_meta("accept_override", [])                    # (tests) a run's override of the data's sizes
	if ov is Array and not ov.is_empty(): return SonicCells.has(kind) and SonicCells.size_of(kind) in ov
	return SonicCells.fits(prop_id, kind, adapters)

## (a7b-1116, list: 7B) a fresh cell SEATED in my bay (a swap — sonic_station.gd): the knock + the latch, at the bay. The station calls
## it where the swap happens (offline / the host) and on every client from the swap counter in its charges broadcast.
const SEAT_SFX := "res://assets/sfx/real_7b/energy_cell_seat.ogg"
func seat_click() -> void:
	seats_heard += 1
	if _seat: _seat.play()

## (props-1108) load a cell of another KIND (a swap): the capacity + the look under the body follow the data
func set_loaded(k: String, n: int) -> void:
	if k != cell_kind and SonicCells.has(k):
		cell_kind = k; CELL_MAX = SonicCells.capacity(k)
		_shown = -1
	set_cell(n)

## ---------- GRAB ONLY AT THE GRIPS (sonic-1110, DK-49) ----------
## Zeke 11-08: "look at the physics of a GUN so you CAN'T just grab from anywhere on it". A hand closing ON me takes me only
## at one of my GRIPS (the pistol grip; the magazine for the support hand) — the grab points of VR shooters (BONELAB, H3VR,
## Pavlov: a gun has its grip + foregrip points, the rest of the body isn't a handle). Within a grip's reach the hand slides
## onto it (prop.gd _get_grab_point) and takes that grip's hand shape. Unchanged: a pointing (ranged) grab and desktop (by
## is not a hand's pickup), and the dish never takes a second hand.
## (g7a-1115) the rule moved into prop.gd (grip_only + grip_index_at) so EVERY gun, the bow, arrows, mags and shells share it.
func can_pick_up(by: Node3D) -> bool:
	if is_picked_up() and by != null and (global_transform.affine_inverse() * by.global_position).x < TIP_X: return false
	return super.can_pick_up(by)

func _station():
	return SonicCells.station(Net.world) if Net.world else get_parent()

func _station_call(m: String, args: Array) -> void:
	var st = _station()
	if st and st.has_method(m): st.callv(m, args)

## someone else's gun is charging (relay) — my copy whines and spins too
func show_remote_charge(on: bool) -> void:
	remote_charging = on
	if not on: charge_t = 0.0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_physics_processing(): set_physics_process(true)   # (prop.gd parks idle props; my clock + charge must keep running)
	sim_t += delta
	if charging or remote_charging: charge_t += delta
	if charging and charge_t >= CHARGE_FULL_S - 1e-6:      # FULL: it fires by itself, still held
		charging = false
		_station_call("charging", [prop_id, false])
		charge_t = 0.0
		if cell >= shot_cost(): _fire(1.0)
	# RECOIL in the wrist: add this tick's change of the kick (flip about my side axis + slide back along the bore)
	if kick.active(sim_t) and delta > 0.0 and not freeze:
		var da := (kick.angle(sim_t) - kick.angle(sim_t - delta)) / delta
		var db := (kick.back(sim_t) - kick.back(sim_t - delta)) / delta
		angular_velocity += PhysSafe.vel(global_basis.z.normalized() * (-da), "sonic_gun.gd:_physics_process")        # −X (the muzzle) turns toward +Y: a −rotation about +Z
		linear_velocity += PhysSafe.vel(-barrel_dir() * db, "sonic_gun.gd:_physics_process")
	if _rise_t0 >= 0.0:
		var dt := sim_t - _rise_t0
		var rise := _elev() - _rise_el0
		if dt <= 0.4: rise_peak_deg = maxf(rise_peak_deg, rise)
		if dt >= 0.45 and rise_back_deg == 0.0: rise_back_deg = rise; _rise_t0 = -1.0

func _process(delta: float) -> void:
	if _ring == null: return
	_wind_down = maxf(_wind_down - delta * 2.0, 0.0)
	var f := charge_frac() if (charging or remote_charging) else 0.0
	_spin = lerpf(_spin, 4.0 + 60.0 * f if (charging or remote_charging) else 0.0, 1.0 - exp(-3.0 * delta))
	_ring.rotate_object_local(Vector3.UP, _spin * delta)
	_ring_mat.emission_energy_multiplier = 0.2 + 5.0 * f * f
	_core_mat.albedo_color.a = 0.08 + 0.7 * f
	if _shown != cell: _shown = cell; SonicCells.paint(_segs, cell_kind, cell)
	if _charge_snd:                                       # (7B) the real charge, in step with the charge clock (peaks at full)
		var ch := charging or remote_charging
		if ch and not _charge_snd.playing: _charge_snd.play(minf(charge_t, CHARGE_FULL_S))
		if not ch and _charge_snd.playing: _charge_snd.stop()
	if _whine:
		var on := (_charge_snd == null and (charging or remote_charging)) or (_wind_down > 0.0 and not (charging or remote_charging))
		if on and not _whine.playing: _whine.play()
		if not on and _whine.playing: _whine.stop()
		if _whine.playing:
			if charging or remote_charging:
				_whine.pitch_scale = 0.6 + 1.4 * f; _whine.volume_db = lerpf(-22.0, -6.0, f)
			else:                                          # powering down: the whine falls away
				_whine.pitch_scale = 0.35 + 0.6 * _wind_down; _whine.volume_db = lerpf(-40.0, -14.0, _wind_down)

## (props-1108) the LOADED cell = the magazine in Zeke's gun model: its 10 glow hoops show the charge (lit = ceil(n/cap × 10))
## (the cell model itself is NOT drawn here — the gun's own mesh has the magazine; Zeke is reworking SONIC-1's cell)
func _build_cell_look() -> void:
	if _cell_look: _cell_look.queue_free()
	var v := SonicCells.build_visual(cell_kind, true, MAG_BANDS)
	_cell_look = v[0]; _segs = v[1]; _cell_look.position = BAY; _shown = -1
	var fx := get_node_or_null("SonicFx")
	(fx if fx else self).add_child(_cell_look)

## ---------- the look: the loaded cell, the dish's spinning emitter ring + glowing core ----------
func _build_fx() -> void:
	var fx := Node3D.new(); fx.name = "SonicFx"; add_child(fx)
	_build_cell_look()
	# the emitter ring in the dish (spins + glows while charging) with three vanes so the spin reads
	_ring = MeshInstance3D.new(); var rt := TorusMesh.new(); rt.inner_radius = 0.042; rt.outer_radius = 0.0526; _ring.mesh = rt
	_ring.position = MUZZLE + Vector3(0.0126, 0, 0); _ring.rotation_degrees = Vector3(0, 0, 90)
	_ring_mat = StandardMaterial3D.new(); _ring_mat.albedo_color = Color(0.7, 0.75, 0.8); _ring_mat.metallic = 0.9; _ring_mat.roughness = 0.3
	_ring_mat.emission_enabled = true; _ring_mat.emission = Color(0.45, 0.8, 1.0); _ring_mat.emission_energy_multiplier = 0.2
	_ring.material_override = _ring_mat; fx.add_child(_ring); _ring.add_to_group("decor")
	for k in 3:
		var v := MeshInstance3D.new(); var vb := BoxMesh.new(); vb.size = Vector3(0.005, 0.004, 0.084); v.mesh = vb
		v.rotation_degrees = Vector3(0, k * 60.0, 0); v.material_override = _ring_mat; _ring.add_child(v); v.add_to_group("decor")
	var core := MeshInstance3D.new(); var sp := SphereMesh.new(); sp.radius = 0.0295; sp.height = 0.059; core.mesh = sp
	core.position = MUZZLE + Vector3(0.021, 0, 0)
	_core_mat = StandardMaterial3D.new(); _core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_core_mat.albedo_color = Color(0.5, 0.85, 1.0, 0.08); core.material_override = _core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; fx.add_child(core); core.add_to_group("decor")
	if DisplayServer.get_name() != "headless":
		const SFX := preload("res://scripts/sonic_sfx.gd")
		_whine = AudioStreamPlayer3D.new(); _whine.stream = SFX.whine(); _whine.unit_size = 2.0; _whine.max_distance = 25.0
		_whine.bus = load("res://scripts/sfx_duck.gd").loud_bus()   # (d7b-rest-1115)
		_whine.position = MUZZLE; fx.add_child(_whine)   # (7B) was swallowed by the comment above since 1ac442d ⇒ the whine never played
		_charge_snd = AudioStreamPlayer3D.new(); _charge_snd.stream = SFX.real_charge(); _charge_snd.unit_size = 2.0; _charge_snd.max_distance = 25.0
		_charge_snd.volume_db = -6.0; _charge_snd.bus = _whine.bus; _charge_snd.position = MUZZLE; fx.add_child(_charge_snd)   # (7B) the REAL charge
		_click = AudioStreamPlayer3D.new(); _click.stream = SFX.click(); _click.unit_size = 1.0; _click.max_distance = 8.0
		_click.bus = _whine.bus; _click.position = BAY; fx.add_child(_click)
		_seat = AudioStreamPlayer3D.new(); _seat.stream = load(SEAT_SFX); _seat.unit_size = 1.0; _seat.max_distance = 10.0; _seat.volume_db = -4.0   # (a7b) = a gun's mag_in
		_seat.bus = _whine.bus; _seat.position = BAY; fx.add_child(_seat)

## RECOIL IN THE HOLD (sonic-1110, DK-49 — Zeke 11-08: "MORE recoil … it angles your hand UP A LOT", a Deagle on full blast).
## At pistol size (2 kg, 0.40 m) the hold's 15 Hz spring cancelled the per-tick kick velocity (xr/sonic X5: 3.9° one-handed
## vs ≥ 5°; the old 0.95 m gun only flipped because its inertia saturated the arm's strength cap). A real wrist YIELDS:
## the hand's target itself flips muzzle-up about the pistol grip by the profile's angle and slides back along the bore, then
## recovers — the hold follows it (the velocity kick above still gives the snap). Two hands: the profile's two_hand_scale.
func _hold_target(T: Transform3D) -> Transform3D:
	if freeze or not kick.active(sim_t): return T
	var a: float = kick.angle(sim_t); var b: float = kick.back(sim_t)
	var piv: Vector3 = (grips[0].at as Vector3) if not grips.is_empty() else Vector3.ZERO
	var k := Transform3D(Basis(), Vector3(b, 0, 0)) * Transform3D(Basis(), piv) * Transform3D(Basis(Vector3(0, 0, 1), -a), Vector3.ZERO) * Transform3D(Basis(), -piv)
	return T * k

func _grips_world() -> Array:
	var out := []
	for g in grips:
		var w: Vector3 = global_transform * (g.at as Vector3)
		out.append([w.x, w.y, w.z])
	return out

## (tests) everything about me
func state() -> Dictionary:
	return {"cell": cell, "cell_kind": cell_kind, "cap": CELL_MAX, "cost": shot_cost(), "accepts": SonicCells.accepted(prop_id, adapters), "charging": charging, "charge_t": snappedf(charge_t, 0.0001), "charge": snappedf(charge_frac(), 0.001),
		"sim_t": snappedf(sim_t, 0.0001), "shots": shots, "dry_clicks": dry_clicks, "grip_refusals": grip_refusals, "power_downs": power_downs, "hands": hands(), "last_shot": last_shot,
		"rise_peak_deg": snappedf(rise_peak_deg, 0.01), "rise_back_deg": snappedf(rise_back_deg, 0.01), "elev_deg": snappedf(_elev(), 0.01),
		"muzzle": [muzzle_world().x, muzzle_world().y, muzzle_world().z], "dir": [barrel_dir().x, barrel_dir().y, barrel_dir().z],
		"grips_world": _grips_world(),
		"at": [global_position.x, global_position.y, global_position.z],
		"bay": [bay_world().x, bay_world().y, bay_world().z], "owner": owner_peer, "held": is_picked_up() or bot_hands > 0,
		"recoil": {"profile": recoil.name, "rise_deg": recoil.rise_deg, "two_hand_scale": recoil.two_hand_scale, "impulse_ns": recoil.impulse_ns}}
