class_name DeskGuns
extends RefCounted
## DESKTOP GUNS — BODYCAM-STYLE (deskguns8f-1123, DEPLOY 8F D4, list DK-8F-D4). The gun handler desk_bend.gd loads for the "gun" context.
## Spec: profiles/vr_temple/specs/bodycam_desktop_guns_study_2026-11-22.md (IRIS repo) + lumen_docket §Decided "8F DESKTOP GUNS =
## BODYCAM-STYLE" (Zeke 11-22 22:0x):
##  · R TAP = RELOAD, R HOLD (≥ CHECK_HOLD_S, Bodycam's one-shot Hold trigger) = MAGAZINE CHECK (no eject key; eject lives inside the reload)
##  · chambering / pump / bolt / lever = AUTOMATIC on desktop (VR stays manual): after every shot of a manual gun and after every reload
##  · shots leave the MUZZLE (firearm._on_fire: muzzle_world + bore_dir — the same call VR makes) and the gun SWAYS on the hold (hold_xf)
##  · RMB = aim down sights: the gun's sight comes to the eye, ADS_EYE_M in front of it; scoped guns keep the 7A desk scope picture
##  · NO crosshair, NO lean, NO camera shake; MMB stays the power key (a gun in one hand + a power in the other: desk_bend Q5)
##
## THE ONE RULE (desk_bend): desktop is a new INPUT path, not new mechanics. Every reload step is the 8E call a VR hand makes:
## the off-hand really travels to the hip (the SERVER checks its own view of it: AmmoPools.HIP_TOL), Net.ammo.draw(...) pays from the
## pool on the server, the drawn mag / cell / shell / speed loader lands in that hand and is CARRIED to the gun's well / port, where the
## 8E magwell / cell well / load port seats it exactly as for a VR hand. Racking is firearm.slide_hand with a scripted hand path (the bot
## path). This file NEVER sets a round count.
##
## Reload per gun class (reload_kind): "mag" (pistols, rifles, SMG, MP5, AK, Deagle, bolt sniper's box) · "cell" (laser / pulse pistol,
## laser rifle, railgun, heavy cannon) · "tube" (pump shotgun, Henry: one shell per trip until full) · "cyl" (revolver: open, eject,
## speed loader, close) · "break" (double barrel, M79: open, eject, a shell per empty chamber, close).
## A TUBE / BREAK reload is cancelled between rounds by LMB (fire) or RMB (aim) — Bodycam's bolt-reload cancel.

const AmmoPools := preload("res://scripts/ammo_pools.gd")
const CHECK_HOLD_S := 0.25            ## [Bodycam IA_Reload Tap 0.25 s / IA_InspectAmmos Hold 0.25 s]
const ADS_EYE_M := 0.135              ## [Zeke: sight to the eye 12–15 cm; Bodycam AimSightDistance AK 12 / R700 15 cm]
const ADS_TIME_S := 0.28              ## the hip → sight blend (Bodycam AdsSpeed 2.3–4 ⇒ ~0.25–0.45 s [inf]; tune by feel)
const HIP_OFF := Vector3(0.17, -0.17, -0.42)   ## the gun's grip at the hip (camera frame: right, down, forward)
## SWAY (Bodycam LookRotationSway, a spring the mouse drags): degrees of lag per degree of look, clamp, spring rate. Magnified scope keeps
## a little more (Bodycam MagnifiedADSScale — "extra sway" on scopes, Zeke).
const SWAY_K := 0.35
const SWAY_MAX_DEG := 4.0
const SWAY_RATE := 9.0                ## 1/s: how fast the lag springs back
const SWAY_ADS := 0.35                ## sway × this while aimed
const SWAY_SCOPE := 0.6               ## sway × this while scoped (more than iron sights: "scopes keep … extra sway")
const BREATH_DEG := 0.18              ## idle wander (deg) — a hand is never a tripod; ×SWAY_ADS aimed, ×1.5 scoped
const STEP_TIMEOUT_S := 3.0           ## a reload step that doesn't happen in this long is abandoned (a notice says why)
const SETTLE_S := 0.25                ## a hand at the hip this long before the draw (the server sees a pose or two)
## the scripted rack stroke per action (s): out and back, as a hand would (BONELAB / Bodycam auto-cycle timings, Mossberg 0.8 s interval)
const RACK_S := {"pump": 0.45, "bolt": 0.8, "lever": 0.55, "semi": 0.35}

var bend                               ## desk_bend.gd
var rig                                ## player_flat.gd (or a test stub) — hooks: desk_gun_in(side) · desk_hand_target(side, xf|null) ·
                                       ## desk_take(side, prop) -> bool · desk_held_in(side) · desk_head() -> Transform3D · show_notice(t, s)
var ads := false                       ## aimed down sights (RMB)
var ads_k := 0.0                       ## 0 hip … 1 aimed (blends over ADS_TIME_S)
var sway := Vector2.ZERO               ## the gun's lag behind the view (deg: x yaw, y pitch)
var reloading := ""                    ## "" or the step: "eject" "open" "to_hip" "draw" "carry" "close" "chamber"
var r_kind := ""                       ## the reload kind in progress
var r_side := ""                       ## the off-hand doing it
var r_item = null                      ## the drawn item in that hand
var _stow_t := 0.0                     ## (fix9d4) when the battery last was NOT at the hip (stow waits a settle there)
var r_t := 0.0                         ## time in the current step
var cancel_req := false
var racking := 0.0                     ## > 0: a scripted stroke is running (its time)
var rack_len := 0.0
var _rack_gun = null
var _rack_base := Vector3.ZERO         ## the stroke's start point in the gun's frame
var _rack_dir := Vector3.BACK          ## along which the hand pulls (gun frame)
var _rack_m := 0.0
var _t := 0.0                          ## my own clock (tick deltas)
var _shots_seen := -1
var _checked := false                  ## the R hold already showed the check this press
var checks := 0                        ## (tests) mag checks shown
var check_text := ""                   ## (tests) what the last check said
var reloads := 0                       ## (tests) reloads finished
var autoracks := 0                     ## (tests) scripted strokes started
var last_fail := ""                    ## (tests) why the last reload stopped short ("" = none)
var log: Array = []                    ## (tests + debug) [t, what]

func setup(b, r) -> void:
	bend = b; rig = r
	var am = _ammo()
	if am != null and am.has_signal("drawn") and not am.drawn.is_connected(_on_drawn): am.drawn.connect(_on_drawn)
	if am != null and am.has_signal("draw_refused") and not am.draw_refused.is_connected(_on_refused): am.draw_refused.connect(_on_refused)

func _ammo():
	var ml = Engine.get_main_loop()
	var N = ml.root.get_node_or_null("Net") if ml is SceneTree else null
	return N.get("ammo") if N != null else null

func _note(what: String) -> void:
	log.append([snappedf(_t, 0.01), what])
	if log.size() > 80: log.pop_front()

## the gun in hand (and its side)
func gun():
	if bend == null: return null
	var s: String = bend.gun_side()
	return rig.desk_gun_in(s) if s != "" and rig != null and rig.has_method("desk_gun_in") else null
func gun_hand() -> String: return bend.gun_side() if bend != null else ""
func off_hand() -> String:
	var g := gun_hand()
	if g == "": return ""
	var o := "left" if g == "right" else "right"
	return o if bend.hand_free(o) or (r_item != null and is_instance_valid(r_item) and _in_hand(o) == r_item) else ""
func _in_hand(side: String):
	return rig.desk_held_in(side) if rig != null and rig.has_method("desk_held_in") else null

## ---------- the handler interface (desk_bend) ----------
func press(slot: String, _action: String) -> void:
	match slot:
		"reload": _checked = false
		"mode":
			var g = gun()
			if g != null and g.mech != null and g.mech.modes().size() > 1:
				var m: String = g.selector(); _say("Fire mode: " + m, 1.2)
		"rack": request_rack(true)                 # (no default key: racking is automatic; a bound key forces a stroke)
		"trigger":
			if reloading != "": cancel()
			var g = gun()
			if g != null: g.use()

func release(slot: String, _action: String, held_s: float) -> void:
	match slot:
		"reload":
			if held_s < CHECK_HOLD_S and not _checked: reload()
		"trigger":
			var g = gun()
			if g != null and g.has_method("use_release"): g.use_release()

func locked(_slot: String) -> float: return 0.0

func tick(delta: float) -> void:
	_t += delta
	if bend != null and bend.is_down("reload") and bend.held_s("reload") >= CHECK_HOLD_S and not _checked:
		_checked = true; mag_check()
	var g = gun()
	ads_k = move_toward(ads_k, 1.0 if (ads and g != null) else 0.0, delta / ADS_TIME_S)
	sway = sway.move_toward(Vector2.ZERO, sway.length() * (1.0 - exp(-SWAY_RATE * delta)) + 1e-4)
	if g == null:
		if reloading != "": _abort("the gun left my hand")
		ads = false; _rack_end(); return
	_reload_step(g, delta)
	_rack_step(delta)
	_auto_rack(g)

func hud() -> Dictionary: return {"line": _hud_line()}
func _hud_line() -> String:
	if reloading != "": return "Reloading…" + ("  (click / right-click: stop)" if r_kind in ["tube", "break"] else "")
	return ""

## ---------- aim (RMB) + sway ----------
## player_flat feeds the mouse look here (the change of its yaw / pitch, deg) — the gun lags behind it (Bodycam LookRotationSway):
## relative to the NEW view it still points a little where the view WAS (sway, in the camera frame: x about up, y about right)
func look(d_yaw_deg: float, d_pitch_deg: float) -> void:
	sway.x = clampf(sway.x - d_yaw_deg * SWAY_K, -SWAY_MAX_DEG, SWAY_MAX_DEG)
	sway.y = clampf(sway.y - d_pitch_deg * SWAY_K, -SWAY_MAX_DEG, SWAY_MAX_DEG)
func set_ads(on: bool) -> void:
	if on and reloading != "": cancel()
	ads = on
func sway_scale(scoped: bool) -> float: return lerpf(1.0, SWAY_SCOPE if scoped else SWAY_ADS, ads_k)

## where the held gun goes this tick (its body origin + basis, world) — player_flat's hold spring follows it. cam = the eye.
## Hip: the grip low-right, the bore along the view. Aimed: the gun's REAR SIGHT on the eye line, ADS_EYE_M in front of the eye.
## The bore always points where the view points, turned by the sway (so a fast flick throws the shot off the view line — no crosshair
## to cheat it back; the muzzle decides).
func hold_xf(g, cam: Transform3D, scoped := false, left := false) -> Transform3D:
	var k := sway_scale(scoped)
	var br := BREATH_DEG * (1.5 if scoped else lerpf(1.0, SWAY_ADS, ads_k))
	var wob := Vector2(sin(_t * 1.3) * br, sin(_t * 0.9 + 1.1) * br * 0.8)
	var sw := sway * k + wob
	var b := cam.basis.orthonormalized() * Basis(Vector3.UP, deg_to_rad(sw.x)) * Basis(Vector3.RIGHT, deg_to_rad(sw.y))
	var hip_o: Vector3 = cam * (HIP_OFF * Vector3(-1.0 if left else 1.0, 1.0, 1.0))
	var rear: Vector3 = sight_local(g)
	var ads_o: Vector3 = cam.origin - cam.basis.z.normalized() * ADS_EYE_M - b * rear
	return Transform3D(b, hip_o.lerp(ads_o, ads_k))

## the gun's rear sight in its own frame (a mounted sight / the scope's eye point if it has one)
static func sight_local(g) -> Vector3:
	if g == null: return Vector3.ZERO
	if g.has_method("sight_rear"):
		var s = g.sight_rear()
		if s is Vector3: return s
	var L = g.get("L")
	return (L as Dictionary).get("rear", Vector3(0, 0.1, 0)) if L is Dictionary else Vector3(0, 0.1, 0)

## ---------- R hold: MAGAZINE CHECK (no eject key — Zeke 22:0x) ----------
func mag_check() -> String:
	var g = gun()
	if g == null: return ""
	check_text = check_line(g); checks += 1
	_say(check_text, 2.0); _note("check " + check_text)
	return check_text

## what the check shows: the rounds you'd feel (mag / tube / cylinder / cell) + the chamber
static func check_line(g) -> String:
	var m = g.mech
	if m == null: return ""
	var ch: bool = int(m.chamber) == 1
	if m.is_energy(): return "Cell: %d / %d shots" % [int(m.mag_rounds), int(m.capacity())] if str(g.get("cell_kind")) != "" else "No cell"
	if m.is_revolver(): return "%d of %d loaded" % [int(m.cyl_live()), (m.cyl as Array).size()]
	if m.has_tube(): return "Tube: %d / %d%s" % [int(m.mag_rounds), int(m.capacity()), " + 1 chambered" if ch else ""]
	if not bool(m.mag_in): return "No magazine" + (" · 1 chambered" if ch else "")
	return "Mag: %d / %d%s" % [int(m.mag_rounds), int(m.capacity()), " + 1 chambered" if ch else ""]

## ---------- R tap: RELOAD ----------
static func reload_kind(g) -> String:
	var m = g.mech if g != null else null
	if m == null: return ""
	if m.is_energy(): return "cell"
	if m.is_break(): return "break"
	if m.is_revolver(): return "cyl"
	if g.get("magwell") != null: return "mag"
	if m.has_tube() or g.get("load_port") != null: return "tube"
	return ""

## is there nothing to do? (full mag + chambered / full tube / every chamber live / full cell)
static func is_full(g) -> bool:
	var m = g.mech
	match reload_kind(g):
		"cell": return str(g.get("cell_kind")) != "" and int(m.mag_rounds) >= int(m.capacity())
		"cyl", "break": return int(m.cyl_live()) >= (m.cyl as Array).size()
		"tube": return not bool(m.can_load())
		"mag": return bool(m.mag_in) and int(m.mag_rounds) >= int(m.capacity()) and int(m.chamber) == 1
	return true

func reload() -> bool:
	var g = gun()
	if g == null or reloading != "": return false
	r_kind = reload_kind(g)
	if r_kind == "": return false
	if is_full(g):
		if int(g.mech.chamber) != 1 and not g.mech.is_revolver() and not g.mech.is_energy(): request_rack(true)
		else: _say(check_line(g), 1.2)
		return false
	r_side = off_hand()
	if r_side == "": _say("A free hand is needed to reload", 1.6); last_fail = "no free hand"; return false
	cancel_req = false; last_fail = ""
	_rack_end()
	_note("reload " + r_kind)
	match r_kind:
		"mag":
			if g.get("mag") != null and is_instance_valid(g.mag): g.eject_mag()      # the old mag drops (Bodycam drops it too)
			_go("to_hip")
		"cell":
			_go("to_hip")
		"cyl", "break":
			g.cylinder(true); _go("open")
		"tube": _go("to_hip")
	return true

func cancel() -> void:
	if reloading == "": return
	if r_kind in ["tube", "break"]: cancel_req = true; _note("cancel requested")

func _go(step: String) -> void:
	reloading = step; r_t = 0.0; _note("step " + step)

func _hip_xf() -> Transform3D:
	var head: Transform3D = rig.desk_head() if rig != null and rig.has_method("desk_head") else Transform3D()
	var side := -1.0 if r_side == "left" else 1.0
	return Transform3D(head.basis, AmmoPools.hip_spot(head, side))

func _reload_step(g, delta: float) -> void:
	if reloading == "": return
	r_t += delta
	match reloading:
		"open":                                              # a cylinder / break action swings open, then the empties fall out
			if r_t >= 0.25:
				if g.has_method("cyl_eject"): g.cyl_eject()
				_go("to_hip")
		"to_hip":
			if cancel_req: return _finish(g, "cancelled")
			rig.desk_hand_target(r_side, _hip_xf())
			if r_t >= SETTLE_S:
				var am = _ammo()
				if am == null: return _abort("no ammo system")
				var head: Transform3D = rig.desk_head()
				r_item = null
				_go("draw")
				if not am.draw("L" if r_side == "left" else "R", g, _hip_xf().origin, head): return _abort("the draw was refused")
		"draw":
			rig.desk_hand_target(r_side, _hip_xf())
			if r_item != null and is_instance_valid(r_item) and _in_hand(r_side) == r_item: _go("carry")
			elif r_t > STEP_TIMEOUT_S: _abort("nothing came from the hip")
		"carry":
			if r_item == null or not is_instance_valid(r_item) or _seated(g):
				if r_kind == "cell" and r_item != null and is_instance_valid(r_item): _go("stow"); return   # (fix9d4) the battery charged it: put it away
				_after_load(g); return
			var tx = carry_target(g, r_item, r_t)
			if tx is Transform3D: rig.desk_hand_target(r_side, tx)
			if r_t > STEP_TIMEOUT_S: _abort("it wouldn't go in")
		"stow":                                              # (fix9d4) a charging battery stays in the hand (fix9cguns: no eject) — back to the
			rig.desk_hand_target(r_side, _hip_xf())          # hip: the pouch takes its leftover charges, else the hand lets go (lost-ammo rule
			var at_hip := is_instance_valid(r_item) and AmmoPools.hip_dist(rig.desk_head(), (r_item as Node3D).global_position) <= AmmoPools.HIP_TOL * 0.5
			if not at_hip: _stow_t = r_t                     # refunds it in 20 s). Either way the off hand is FREE for the next reload.
			if r_t - _stow_t >= SETTLE_S or r_t > STEP_TIMEOUT_S:   # at the hip a settle long enough for the server to see it there
				var am = _ammo()
				if am != null and at_hip: am.pouch(r_item, (r_item as Node3D).global_position, rig.desk_head())
				if is_instance_valid(r_item) and _in_hand(r_side) == r_item: rig.release_prop(r_item)
				_after_load(g)
		"done_tube":
			rig.desk_hand_target(r_side, null); _done(g)
		"close":
			if r_t >= 0.15:
				_close(g); _go("chamber")
		"chamber":
			rig.desk_hand_target(r_side, null)
			_chamber_after_reload(g)
			if r_kind == "tube" and not cancel_req: _go("topoff")   # a tube gun: the rack took a shell from the tube — top it off
			else: _done(g)
		"topoff":                                            # wait for the stroke, then one more trip if the tube has room
			if racking > 0.0: return
			if g.mech.can_load() and not cancel_req and r_t < 8.0: _go("to_hip")
			else: _done(g)

## the item's seat: did the 8E code take it?
func _seated(g) -> bool:
	match r_kind:
		"mag": return g.get("mag") == r_item
		"cell": return int(g.mech.mag_rounds) >= int(g.mech.capacity()) or not is_instance_valid(r_item)   # (fix9cguns) the battery CHARGED it (or went flat)
	return _in_hand(r_side) != r_item                    # a shell / speed loader is used up at the port (go_home) — gone from my hand

func _after_load(g) -> void:
	rig.desk_hand_target(r_side, null)
	r_item = null
	match r_kind:
		"tube":
			if cancel_req or not g.mech.can_load(): _go("chamber" if int(g.mech.chamber) != 1 else "done_tube")
			else: _go("to_hip")                          # one shell per trip, until full (Bodycam's per-round loop)
		"break":
			if cancel_req or int(g.mech.cyl_live()) >= (g.mech.cyl as Array).size(): _go("close")
			else: _go("to_hip")
		"cyl": _go("close")
		_: _go("chamber")

## where the carried item must be (its body origin + basis): first a few cm out from the well / port along its line, then pushed in
static func carry_target(g, item, t: float):
	var push := clampf((t - 0.35) / 0.35, 0.0, 1.0)              # 0.35 s to line up, then ~0.35 s to push home
	if g.mech.is_energy():
		var w: Transform3D = g.cell_well_world()
		var out: Vector3 = g.global_basis.x.normalized() * -1.0  # the well sits on the left flank: come in from the left
		return Transform3D(w.basis.orthonormalized(), w.origin + out * lerpf(0.08, 0.0, push))
	if g.get("magwell") != null and item.has_meta("plugs"):
		var seat: Transform3D = g.global_transform * g.mag_dock_local()
		var outw: Vector3 = (g.magwell as Node3D).global_basis.y.normalized()   # the seat's +Y = out of the gun
		return Transform3D(seat.basis.orthonormalized(), seat.origin + outw * lerpf(0.07, -0.012, push))
	var port = g.get("load_port")
	if port != null and item.has_method("nose_world"):
		var into: Vector3 = (g.global_basis * (g.L.load_into as Vector3)).normalized()
		var sx: Vector3 = g.global_basis.x.normalized()
		var bb := Basis(sx, into, sx.cross(into).normalized()).orthonormalized()   # the round's +Y (its nose) along the port's in-direction
		var nose_local: Vector3 = (item as Node3D).global_transform.affine_inverse() * item.nose_world()
		var at: Vector3 = (port as Node3D).global_position + into * lerpf(-0.06, 0.01, push)
		return Transform3D(bb, at - bb * nose_local)
	return null

## the cylinder / break action shut: the 8E close (firearm._close_by — the call its slap / wrist flick makes; counted as "desk")
func _close(g) -> void:
	if g.has_method("_close_by"): g._close_by("desk")
	else: g.cylinder(false)

func _chamber_after_reload(g) -> void:
	var m = g.mech
	if m.is_energy() or m.is_revolver(): return
	if bool(m.locked): g.slide_release(); _note("slide release"); return
	if int(m.chamber) != 1: request_rack(true, true)

func _done(g) -> void:
	reloads += 1; _note("reloaded")
	reloading = ""; r_kind = ""; r_side = ""; cancel_req = false
	if g != null: _shots_seen = int(g.mech.shots)

func _finish(g, why: String) -> void:
	_note(why)
	if r_kind in ["cyl", "break"] and g != null and g.mech.cyl_open: _close(g)
	rig.desk_hand_target(r_side, null)
	_chamber_after_reload(g)
	_done(g)

func _abort(why: String) -> void:
	last_fail = why; _note("abort: " + why)
	if r_side != "" and rig != null: rig.desk_hand_target(r_side, null)
	var g = gun()
	if g != null and r_kind in ["cyl", "break"] and g.mech.cyl_open: _close(g)
	if r_item != null and is_instance_valid(r_item) and _in_hand(r_side) == r_item: rig.release_prop(r_item)   # (9HF-30) every abort frees the off
	reloading = ""; r_kind = ""; r_item = null; cancel_req = false                                            #   hand (a dropped item refunds: lost-ammo rule)
	_say("Reload stopped: " + why, 1.6)

## the server's drawn item arrived (Net.ammo.drawn): into the drawing hand
func _on_drawn(mid: String, hand: String) -> void:
	if reloading != "draw": return
	var side := "left" if hand == "L" else "right"
	if side != r_side: return
	var ml = Engine.get_main_loop()
	var P = ml.root.get_node_or_null("Props") if ml is SceneTree else null
	var p = P._props.get(mid) if P != null else null
	if p == null: return
	if rig.desk_take(side, p): r_item = p; _note("drew " + mid)

func _on_refused(hand: String, why: String) -> void:
	if reloading != "draw" or ("L" if r_side == "left" else "R") != hand: return
	_abort(why if why != "" else "refused")

## ---------- AUTOMATIC CHAMBERING (desktop only — VR racks by hand) ----------
## after every shot of a manual gun (pump / bolt / lever) and whenever a gun with rounds in it has an empty or spent chamber, the
## off-hand's stroke is played on firearm.slide_hand (the bot / VR path: out along the action, back home). Never while the trigger
## is held (an auto gun cycles itself), never during a reload, never on a revolver / break action / energy gun.
func _auto_rack(g) -> void:
	if reloading != "" or racking > 0.0: return
	var m = g.mech
	if m.is_energy() or m.is_revolver(): return
	if float(g.get("_trig_val")) > 0.1: return
	if int(m.chamber) == 1: return
	if bool(m.locked): return                           # a locked-back empty gun waits for a reload (its release is the reload's)
	if int(m.mag_rounds) <= 0 and int(m.chamber) == 0: return   # nothing to feed and nothing to clear
	request_rack(false)

func request_rack(force: bool, in_reload := false) -> bool:
	var g = gun()
	if g == null or racking > 0.0 or (reloading != "" and not in_reload): return false
	var m = g.mech
	if m.is_energy() or m.is_revolver(): return false
	if not force and int(m.chamber) == 1: return false
	if bool(m.locked): g.slide_release(); _note("slide release"); return true
	var kind: String = "pump" if m.is_pump() else ("bolt" if m.is_bolt() else ("lever" if m.is_lever() else "semi"))
	rack_len = float(RACK_S[kind]); racking = 1e-4; _rack_gun = g
	var L: Dictionary = g.L
	_rack_base = (L.get("slide", Vector3.ZERO) as Vector3) if L.get("slide") is Vector3 else Vector3.ZERO
	_rack_dir = (L.slide_dir as Vector3).normalized() if L.get("slide_dir") is Vector3 else Vector3.BACK
	_rack_m = float(m.gun.get("slide_m", 0.03)) * 1.25 + 0.004      # all the way back (past SLIDE_BACK) and home again
	autoracks += 1; _note("rack " + kind)
	g.slide_hand(_rack_point)                                        # a BOUND method (no lambda capturing the gun: it may be freed first)
	return true

## the scripted hand on the action: out along it, then home (sin: 0 → all the way back → 0)
func _rack_point():
	if _rack_gun == null or not is_instance_valid(_rack_gun): return null
	var s := clampf(racking / maxf(rack_len, 1e-3), 0.0, 1.0)
	# (fix9a-1124) a TURN BOLT (gfmisc-1123: TURN the handle up, THEN throw it — a straight pull while it is down does nothing) is worked
	# along the KNOB's own path: turned up, thrown back, home, turned down (firearm.part_gun_xf — the path the drawn bolt takes). The
	# straight stroke below racked the sniper 5× without ever cycling it (mp/deskgunmp F bolt_sniper on int9a-1123). Guard: deskgunmp F.
	if _rack_gun.has_method("_bolt_turn") and _rack_gun._bolt_turn():
		var p := clampf(sin(s * PI) * 1.15, 0.0, 1.0)                # dwell a moment fully back (the throw must reach SLIDE_BACK)
		var gx: Transform3D = _rack_gun.part_gun_xf(p) * _rack_gun.part_gun_xf(0.0).affine_inverse()
		return (_rack_gun as Node3D).global_transform * (gx * _rack_base)
	var d := sin(s * PI) * _rack_m
	return (_rack_gun as Node3D).global_transform * (_rack_base + _rack_dir * d)

func _rack_step(delta: float) -> void:
	if racking <= 0.0: return
	racking += delta
	if racking >= rack_len + 0.02: _rack_end()

func _rack_end() -> void:
	if racking <= 0.0 and _rack_gun == null: return
	racking = 0.0
	if _rack_gun != null and is_instance_valid(_rack_gun): _rack_gun.slide_hand(null)
	_rack_gun = null

func stance_off() -> void: pass

func _say(t: String, s: float) -> void:
	if rig != null and rig.has_method("show_notice"): rig.show_notice(t, s)
