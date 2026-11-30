extends RefCounted
## FIREARM MECHANISM (guns6b-1114, DK-49 / 6B step 1) — the pure state machine + the numbers of ONE gun, no nodes, so the unit
## suite drives it directly (unit/firearm_unit). The design is BONELAB's (research/bonelab_bas_deep_2026-11-13.md §3), LEARNED and
## REWRITTEN as our own code:
##   · ONE gun class; what makes a pistol a pistol is DATA (data/firearms/firearms.json: cartridge, magazine, gun records).
##   · TRIGGER with hysteresis: pulled above 0.5, released below 0.1 (§3.2); SEMI needs a release between shots; the cycle rate
##     caps it (60 / rpm seconds between shots).
##   · CHAMBER is a real state (NONE / LIVE / SPENT). A magazine in does NOT chamber a round: you RACK the slide (§3.1 isCharged).
##   · SLIDE = a 1-D value 0..1 driven by the hand (§3.5 SlideVirtualController): reaching the back (≥ 0.99) ejects what's in the
##     chamber and cocks; going home (≤ 0.01) feeds the next round from the magazine. On the last shot the slide LOCKS back
##     (lock_on_empty); a fresh mag + a short pull (or a full rack) sends it home.
##   · FIRE: LIVE ⇒ shot (the gun cycles itself: eject the case, feed the next, or lock back empty); NONE/SPENT ⇒ the hammer
##     only clicks (dry fire).
##   · RECOIL J = 4 × bullet_kg × v0 × pellets (§3.3) — ONE impulse at the muzzle, straight back along the bore.
##   · BULLETS: stepped rays with gravity, damage × v / v0 (§3.4) — step() / damage_at() here; the server runs them (firearms.gd).
##   · (shotgun6b-1114) PUMP mode (gun.mode "pump"): the same slide value is the FORE-END (§3.5 PumpShotgunVirtualController,
##     thresholds 0.01 / 0.99): a shot leaves the SPENT shell in the chamber (no self-cycling) — pump BACK ejects it, pump FORWARD
##     feeds the next shell from the TUBE. A tube magazine (gun.tube = capacity) is part of the gun: it is always "in" and is
##     filled ONE SHELL AT A TIME (load_shell). PELLETS: a cartridge with pellets > 1 fires that many rays inside cone_deg
##     (BONELAB ProjectileEmitter.Emit: barrel turned by a random point in the unit circle × the angle) — pellet_dirs().
##   · (rifle6b-1114) BOLT mode (gun.mode "bolt", BONELAB fireMode MANUAL): like the pump — a shot leaves the SPENT case in
##     the chamber, the BOLT (the same 1-D slide value, slide_m = its throw) back ejects, forward feeds — but it feeds from a
##     DETACHABLE box magazine (insert_mag / eject_mag work). A FIRE SELECTOR (gun.modes, e.g. ["semi", "auto"]) switches a
##     self-loading rifle between semi and full auto (toggle_selector); fire_mode is what the trigger obeys.
##   · (x7a-1115, list 7A) ENERGY mode (gun.mode "energy": the laser rifle, the rail gun, the energy cannon): no cartridge case, no
##     slide, no magazine — a CELL built into the gun holds gun.cell shots (mag_rounds = the charge left; always "in", chamber always
##     LIVE while there is charge). A shot spends one; after gun.regen_delay s without a shot the cell refills one shot per
##     gun.regen_s (regen(t)). Empty ⇒ the trigger only clicks. No eject events ever (nothing leaves the gun but the bolt of light /
##     the slug). A CHARGE time (gun.charge_s: the rail gun, the cannon) is the HOLDER's gate (firearm.gd): the trigger must be held
##     that long before the break reaches me, so the server's copy (which hears an instant pull) stays the simple truth.
##   · (x7a-1115, list 7A) REVOLVER mode (gun.mode "revolver"): a CYLINDER of gun.cylinder chambers (cyl[i] = NONE/LIVE/SPENT), the
##     one under the hammer = cyl_i. DOUBLE ACTION: a trigger pull turns the cylinder one chamber and drops the hammer on it — LIVE ⇒
##     a shot (the case STAYS in the cylinder, SPENT), else a click. The cylinder SWINGS OUT (open_cylinder / the slide value: a hand
##     on the cylinder pulled out past 0.99 opens it, pushed home past 0.01 closes it — a crane, BONELAB's revolver): open ⇒ the
##     trigger is dead, the EJECTOR (eject_cylinder) dumps every case (spent ones fly; live ones too, like a real ejector rod), and
##     loose rounds go in ONE AT A TIME through load_shell() into the first empty chamber. No self-cycling, no magazine.
enum Chamber { NONE, LIVE, SPENT }
const TRIG_ON := 0.5                 ## [§3.2] analog trigger: pulled above …
const TRIG_OFF := 0.1                ## [§3.2] … released below
const SLIDE_BACK := 0.99             ## [§3.5] the pump's thresholds (0.01 / 0.99) — reaching the back
const SLIDE_HOME := 0.01             ## … home again
const RECOIL_K := 4.0                ## [§3.3] BONELAB: 4 × the projectiles' momentum (gas + feel)
const G := 9.81

var gun := {}                        ## the gun record (+ "cartridge" / "magazine" dicts resolved)
var cart := {}
var mag_spec := {}
var mag_in := false
var mag_rounds := 0                  ## the rounds in the inserted magazine (the MAG prop carries its own count; mirrored here)
var chamber := Chamber.NONE
var slide := 0.0                     ## 0 = home (in battery) … 1 = fully back
var locked := false                  ## slide locked back on empty
var hammer_cocked := false
var _pulled := false                 ## trigger state (hysteresis)
var _was_back := false               ## the slide reached the back on this stroke
var _last_shot_t := -1e9
var _slack := 0.0
var shots := 0
var dry := 0
var fire_mode := ""                  ## (rifle6b) what the trigger obeys now: semi | auto | pump | bolt (the selector moves it)
var cyl: Array = []                  ## (x7a revolver) the cylinder's chambers (Chamber values); cyl_i is under the hammer
var cyl_i := 0
var cyl_open := false                ## (x7a revolver) swung out on its crane
var _regen_acc := 0.0                ## (x7a energy) charge time banked toward the next shot back
var _since_shot := 1e9               ## (x7a energy) seconds since the last shot — my OWN clock (the server's copy is triggered on firearms.gd's)
var events: Array = []               ## (tests/fx) what happened, in order: fire, dry, eject_spent, eject_live, chamber, lock, release, mag_in, mag_out

static func load_data(path := "res://data/firearms/firearms.json") -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}

## a mechanism for gun `id` from the data (or a dict passed in by a test)
static func make(id: String, data := {}):
	var D: Dictionary = data if not data.is_empty() else load_data()
	var m = load("res://scripts/firearm_mech.gd").new()
	var g: Dictionary = (D.get("guns", {}) as Dictionary).get(id, {})
	m.gun = g.duplicate(true)
	m.cart = (D.get("cartridges", {}) as Dictionary).get(str(g.get("cartridge", "")), {}).duplicate(true)
	m.mag_spec = (D.get("magazines", {}) as Dictionary).get(str(g.get("magazine", "")), {}).duplicate(true)
	if m.has_tube(): m.mag_in = true                     # (pump) the tube is always there — empty until shells go in
	if m.is_energy():                                    # (x7a) the cell is part of the gun: in, full, and the "chamber" is the emitter
		m.mag_in = true; m.mag_rounds = m.capacity(); m.chamber = Chamber.LIVE
	if m.is_revolver():                                  # (x7a) an empty cylinder, closed (the armory loads it — armory.gd)
		m.cyl = []; for i in m.capacity(): m.cyl.append(Chamber.NONE)
	m.fire_mode = str(g.get("mode", "semi"))
	return m

# ---------- the numbers ----------
## [§3.3] the recoil impulse (N·s): 4 × Σ m·v of what leaves the barrel
static func recoil_impulse(c: Dictionary) -> float:
	return RECOIL_K * float(c.get("bullet_kg", 0.0)) * float(c.get("v0", 0.0)) * float(maxi(int(c.get("pellets", 1)), 1))

func impulse() -> float: return recoil_impulse(cart)
func is_pump() -> bool: return str(gun.get("mode", "")) == "pump"
func is_bolt() -> bool: return str(gun.get("mode", "")) == "bolt"
## (rifle6b) a MANUAL action (pump or bolt): the gun never cycles itself — your hand works the action between shots
func is_manual() -> bool: return is_pump() or is_bolt() or is_revolver() or is_lever()
## (gn7a-1116) a LEVER action (the Henry): a tube magazine like the pump's, the LEVER = the slide value (down ejects, up feeds)
func is_lever() -> bool: return str(gun.get("mode", "")) == "lever"
## (gn7a-1116) a BREAK action (the double barrel): the revolver family with no turning cylinder — "cylinder" = the barrels' chambers,
## the trigger fires them in turn, "open" = the barrels tip down on their hinge, and opening throws the FIRED cases out (ejectors)
func is_break() -> bool: return str(gun.get("mode", "")) == "break"
func is_energy() -> bool: return str(gun.get("mode", "")) == "energy"          ## (x7a) a cell, no cases
func is_revolver() -> bool: return str(gun.get("mode", "")) in ["revolver", "break"]   ## (x7a) a cylinder, double action (gn7a: + a break action's barrels)
func auto_fire() -> bool: return mode_now() == "auto" or (mode_now() == "burst" and burst_n < BURST_N) or (is_energy() and bool(gun.get("auto", false)))   ## (x7a) held = keeps firing (b9rails: a BURST keeps firing until BURST_N)
## (b9rails-1123, DK-9-3) the M16A4's 3-ROUND BURST: one pull fires up to BURST_N at the cycle rate, then the trigger is dead until let go.
## (A real A4 burst cam does NOT reset — a short pull of 2 leaves the next pull 1 round; ours resets every pull: simpler + predictable [design].)
const BURST_N := 3
var burst_n := 0                     ## shots fired by THIS pull (burst mode)
func charge_s() -> float: return float(gun.get("charge_s", 0.0))               ## (x7a energy) the holder's hold-to-fire time
## (rifle6b) the selector's positions (a gun without one has just its mode)
func modes() -> Array:
	var m = gun.get("modes", [])
	return (m as Array) if m is Array and not (m as Array).is_empty() else [str(gun.get("mode", "semi"))]
## (rifle6b) what the trigger obeys: the selector's position on a gun with one, else the gun's mode
func mode_now() -> String: return fire_mode if gun.has("modes") and fire_mode != "" else str(gun.get("mode", "semi"))
## (rifle6b) the FIRE SELECTOR: the next position (semi → auto → semi …) → the new mode
func toggle_selector() -> String:
	var ms := modes()
	var i := ms.find(fire_mode)
	fire_mode = str(ms[(i + 1) % ms.size()]); _ev("selector")
	return fire_mode
func has_tube() -> bool: return int(gun.get("tube", 0)) > 0
func pellets() -> int: return maxi(int(cart.get("pellets", 1)), 1)
func interval() -> float: return 60.0 / maxf(float(gun.get("rpm", 300.0)), 1.0)
func capacity() -> int:
	if is_energy(): return int(gun.get("cell", 0))
	if is_revolver(): return int(gun.get("cylinder", 6))
	return int(gun.get("tube", 0)) if has_tube() else int(mag_spec.get("rounds", 0))
func platform() -> String: return str(gun.get("platform", mag_spec.get("platform", "")))

## [§3.4] one bullet step under gravity (if it drops): exact for constant g — p += v·dt + ½g·dt², v += g·dt. → [new_pos, new_vel, the segment start]
## (gfmisc-1123, DK-GF-10) drag_k (1/m) = ½ρ·Cd·A / m: quadratic air drag a = −k|v|v (the 40 mm grenade: its published ~400 m
## maximum range at 76 m/s needs k ≈ 0.0011, Cd ≈ 0.33; drag-free it flew 590 m). k = 0 keeps the exact gravity-only step.
static func step(pos: Vector3, vel: Vector3, dt: float, drop := true, drag_k := 0.0) -> Array:
	var g := Vector3(0, -G, 0) if drop else Vector3.ZERO
	if drag_k > 0.0:
		var a0: Vector3 = g - vel * (drag_k * vel.length())
		var v1: Vector3 = vel + a0 * dt
		var a1: Vector3 = g - v1 * (drag_k * v1.length())
		var v2: Vector3 = vel + (a0 + a1) * (0.5 * dt)                 # Heun: 2nd order, stable at 90 Hz
		return [pos + (vel + v2) * (0.5 * dt), v2, pos]
	return [pos + vel * dt + g * (0.5 * dt * dt), vel + g * dt, pos]      # exact under constant gravity (no per-step drift)

## (gfmisc) range of a shot at v0, `deg` above level, landing back at launch height (tests + the data's _src claim)
static func range_at(v0: float, deg: float, drag_k: float, hz := 90.0) -> float:
	var p := Vector3.ZERO; var v := Vector3(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)), 0.0) * v0
	for _i in int(hz * 60.0):
		var s := step(p, v, 1.0 / hz, true, drag_k)
		var np: Vector3 = s[0]; v = s[1]
		if np.y < 0.0 and v.y < 0.0: return lerpf(p.x, np.x, p.y / maxf(p.y - np.y, 1e-6))
		p = np
	return p.x

## the drop (m, below the bore line) after flying `range_m` level at v0 — closed form, no drag (unit check of step())
static func drop_at(range_m: float, v0: float) -> float:
	var t := range_m / maxf(v0, 1e-3)
	return 0.5 * G * t * t

## [§3.4] damage at speed v: the cartridge's damage × v / v0 (a slowed bullet does less)
static func damage_at(c: Dictionary, v: float) -> float:
	var v0 := float(c.get("v0", 1.0))
	return float(c.get("damage", 0.0)) * clampf(v / maxf(v0, 1e-3), 0.0, 1.0)

## [§3.4] penetration: a surface with resistance r < 1 lets it through, costing r × v0 of its speed
static func after_penetration(v: float, v0: float, r: float) -> float:
	if r >= 1.0: return 0.0
	return maxf(0.0, v - r * v0)

## [§3.4 Emit] the pellets' directions: the bore turned by (a random point in the unit circle × cone_deg) each, from `seed`
## (the SERVER picks the seed; every peer that draws tracers gets the same cone). n = 1 or cone ≈ 0 ⇒ straight down the bore.
## (bl7a) BONELAB ProjectileEmitter.Emit [asm, research/bonelab_bullets_guns_2026-11-15.md §1.3]: each pellet turns off the bore by
## Random.Range(0.1 × angle, angle) toward a random point of the circle ⇒ a RING from 10 % to 100 % of the cone (uniform in ANGLE, not
## area: more pellets near the middle than a uniform disc, but none dead centre). u = a uniform draw in [0, 1).
const PELLET_MIN_R := 0.1
static func pellet_r(u: float) -> float: return lerpf(PELLET_MIN_R, 1.0, clampf(u, 0.0, 1.0))

static func pellet_dirs(dir: Vector3, n: int, cone_deg: float, seed_v: int) -> Array:
	var d := dir.normalized()
	if n <= 1 or cone_deg < 1e-5: return [d]
	var rng := RandomNumberGenerator.new(); rng.seed = seed_v
	var side := d.cross(Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT).normalized()
	var up := side.cross(d).normalized()
	var out: Array = []
	for i in n:
		var a := rng.randf() * TAU; var r := pellet_r(rng.randf())         # (bl7a) BONELAB's ring: 10–100 % of the cone, never dead centre
		var off := deg_to_rad(cone_deg) * r
		var ax := (side * cos(a) + up * sin(a)).cross(d).normalized()       # turn the bore by `off` toward that point of the circle
		out.append(d.rotated(ax, -off).normalized() if ax.length() > 0.5 else d)
	return out

# ---------- the state machine ----------
var ev_total := 0                    ## every event ever (the gun reads the new ones by this count)
func _ev(e: String) -> void:
	events.append(e); ev_total += 1
	if events.size() > 40: events.pop_front()

## the trigger's analog value at time t → "fire" | "dry" | "" (nothing new). slack (s, the SERVER's copy only — firearms.gd): a shot
## may arrive up to `slack` early (network jitter bunches a full-auto burst) — the cycle is then counted from where it WAS DUE
## (a virtual shot clock), so the long-run rate still can't beat rpm (rifle6b: 750 rpm shots 89 ms apart arrived 40 ms apart)
func trigger(value: float, t: float, slack := 0.0) -> String:
	_slack = slack
	if _pulled:
		if value < TRIG_OFF: _pulled = false
		if not auto_fire() or not _pulled: return ""
		# full auto: keep firing at the cycle rate while held
		return _break(t) if t - _last_shot_t >= interval() - 1e-6 else ""
	if value <= TRIG_ON: return ""
	_pulled = true; burst_n = 0
	return _break(t)

func _break(t: float) -> String:
	if is_energy(): return _break_energy(t)
	if is_revolver(): return _break_revolver(t)
	if slide > SLIDE_HOME or locked:                 # out of battery: the trigger is dead (no click either)
		return ""
	var due := _last_shot_t + interval()
	if t < due - _slack - 1e-6: return ""
	if chamber != Chamber.LIVE:
		dry += 1; _ev("dry"); hammer_cocked = false
		return "dry"
	_last_shot_t = maxf(t, due) if _slack > 0.0 else t
	shots += 1; burst_n += 1; chamber = Chamber.SPENT; _ev("fire")
	if is_manual():                                  # a pump / bolt gun does NOT cycle itself: the spent case stays until you work it
		hammer_cocked = false
		return "fire"
	# the gun cycles itself (blowback, animated by the fire rate — §3.2): the case out, the next round in, or lock back
	_ev("eject_spent"); chamber = Chamber.NONE
	hammer_cocked = true
	if mag_in and mag_rounds > 0:
		mag_rounds -= 1; chamber = Chamber.LIVE; _ev("chamber")
	elif bool(gun.get("lock_on_empty", true)) and mag_in:
		locked = true; slide = 1.0; _ev("lock")
	elif bool(gun.get("lock_on_empty", true)) and not mag_in:
		locked = true; slide = 1.0; _ev("lock")
	return "fire"

## (x7a energy) one shot from the cell, or a click when it's flat. Never an eject event.
func _break_energy(t: float) -> String:
	var due := _last_shot_t + interval()
	if t < due - _slack - 1e-6: return ""
	if mag_rounds <= 0:
		dry += 1; _ev("dry")
		return "dry"
	_last_shot_t = maxf(t, due) if _slack > 0.0 else t
	mag_rounds -= 1; shots += 1; chamber = Chamber.LIVE; _regen_acc = 0.0; _since_shot = 0.0; _ev("fire")
	if mag_rounds <= 0: _ev("cell_empty")
	return "fire"

## (x7a energy) the cell refills: after regen_delay s without a shot, one shot back per regen_s; dt = this tick
## → how many shots came back this call
## (guns8e-1121, Zeke VR 20:15–20:16: "technically INFINITE AMMO because they reload themselves … YES change it") NO energy gun
## refills by itself any more — only a drawn cell does (ammo.gd). gun.self_recharge = true would bring a slow regen back for one gun.
func regen(dt: float) -> int:
	_since_shot += dt
	if not bool(gun.get("self_recharge", false)): _regen_acc = 0.0; return 0
	if not is_energy() or mag_rounds >= capacity(): _regen_acc = 0.0; return 0
	if _since_shot < float(gun.get("regen_delay", 1.0)): return 0
	_regen_acc += dt
	var per := maxf(float(gun.get("regen_s", 1.0)), 0.01)
	var n := 0
	while _regen_acc >= per and mag_rounds < capacity():
		_regen_acc -= per; mag_rounds += 1; n += 1
	if n > 0: _ev("cell_up")
	return n

## (x7a revolver) double action: the trigger turns the cylinder one chamber, then the hammer falls on the chamber now under it
func _break_revolver(t: float) -> String:
	if cyl_open or cyl.is_empty(): return ""             # swung out: the trigger is dead (no click either)
	var due := _last_shot_t + interval()
	if t < due - _slack - 1e-6: return ""
	cyl_i = (cyl_i + 1) % cyl.size(); _ev("cyl_turn")
	if int(cyl[cyl_i]) != Chamber.LIVE:
		dry += 1; _ev("dry"); hammer_cocked = false
		return "dry"
	_last_shot_t = maxf(t, due) if _slack > 0.0 else t
	cyl[cyl_i] = Chamber.SPENT; shots += 1; _ev("fire")
	chamber = Chamber.SPENT
	return "fire"

## (x7a revolver) the crane: swing the cylinder out (true) or back in (false) → it changed
func open_cylinder(open: bool) -> bool:
	if not is_revolver() or cyl_open == open: return false
	cyl_open = open; slide = 1.0 if open else 0.0; _ev("cyl_open" if open else "cyl_close")   # (break9d) the hand value agrees with the state
	if open and is_break():                              # (gn7a) EJECTORS: breaking it open throws the fired hulls out; live ones stay
		for i in cyl.size():
			if int(cyl[i]) == Chamber.SPENT: cyl[i] = Chamber.NONE; _ev("eject_spent")
	return true

## (w5-netvis 11-16) the cylinder as ONE int for the server's _gun_down (observers' copies swing out / load / empty the same
## chambers — before this only the holder's and the server's copies did): bit 0 open, bits 1-3 cyl_i, then 2 bits per chamber
## (Chamber value) from bit 4. −1 = not a revolver.
const CYL_MAX := 8
func cyl_word() -> int:
	if not is_revolver(): return -1
	var w := (1 if cyl_open else 0) | ((cyl_i & 7) << 1)
	for k in mini(cyl.size(), CYL_MAX): w |= (int(cyl[k]) & 3) << (4 + 2 * k)
	return w
## apply a cyl_word (my copy's chamber count stays; out-of-range values are ignored) → it changed something
func set_cyl_word(w: int) -> bool:
	if not is_revolver() or w < 0 or w >= (1 << (4 + 2 * CYL_MAX)): return false
	var before := cyl_word()
	cyl_open = (w & 1) == 1
	var n := mini(cyl.size(), CYL_MAX)
	if n > 0: cyl_i = ((w >> 1) & 7) % n
	for k in n:
		var c := (w >> (4 + 2 * k)) & 3
		cyl[k] = c if c <= Chamber.SPENT else Chamber.NONE
	return cyl_word() != before

## (x7a revolver) the EJECTOR ROD (cylinder open): every case out → [spent count, live count] (each one flies — firearm.gd)
func eject_cylinder() -> Array:
	if not is_revolver() or not cyl_open: return [0, 0]
	var sp := 0; var lv := 0
	for i in cyl.size():
		if int(cyl[i]) == Chamber.SPENT: sp += 1
		elif int(cyl[i]) == Chamber.LIVE: lv += 1
		cyl[i] = Chamber.NONE
	for k in sp: _ev("eject_spent")
	for k in lv: _ev("eject_live")
	chamber = Chamber.NONE
	return [sp, lv]

## (x7a revolver) live rounds in the cylinder
func cyl_live() -> int: return cyl.filter(func(c): return int(c) == Chamber.LIVE).size()

## the hand drives the slide: pct 0..1 (1 = fully back). Ejects at the back, feeds going home.
func set_slide(pct: float) -> void:
	pct = clampf(pct, 0.0, 1.0)
	if is_energy(): return                                 # (x7a) nothing to work
	if is_revolver():                                      # (x7a) the slide value = the crane: out past 0.99 opens, home past 0.01 closes
		slide = pct
		if pct >= SLIDE_BACK: open_cylinder(true)
		elif pct <= SLIDE_HOME: open_cylinder(false)
		return
	if locked:                                        # held open: a hand pulling it fully back RELEASES it (it then rides home with
		if pct >= SLIDE_BACK: locked = false; _was_back = true; slide = pct   #   the hand, or springs home when let go — and feeds)
		return
	var prev := slide
	slide = pct
	if pct >= SLIDE_BACK and prev < SLIDE_BACK:
		_was_back = true; hammer_cocked = true
		if chamber == Chamber.LIVE: _ev("eject_live")
		elif chamber == Chamber.SPENT: _ev("eject_spent")
		chamber = Chamber.NONE
		# empty magazine on a rack ⇒ the follower holds it open (lock_on_empty)
		if bool(gun.get("lock_on_empty", true)) and mag_in and mag_rounds <= 0: locked = true; slide = 1.0; _ev("lock"); _was_back = false; return
	if pct <= SLIDE_HOME and prev > SLIDE_HOME:
		if is_bolt(): _ev("lock")                          # (fix9cguns, Zeke VR 11-26 14:09) the handle turned DOWN = locked: a click every time
		if _was_back: _feed()
		_was_back = false

## the slide release (a short pull back from locked, or the bot's/desktop's "release" button): it springs home and feeds
func release_slide() -> void:
	if is_revolver(): open_cylinder(false); slide = 0.0; return    # (x7a) desktop/bot "release" = close the cylinder
	if not locked: return
	locked = false; slide = 0.0; _ev("release")
	_feed()
	_was_back = false

func _feed() -> void:
	if chamber == Chamber.NONE and mag_in and mag_rounds > 0:
		mag_rounds -= 1; chamber = Chamber.LIVE; _ev("chamber")
	elif chamber == Chamber.NONE:
		_ev("home")

## (pump) ONE SHELL into the tube (the loading port under the receiver) → false when the tube is full / no tube
func load_shell() -> bool:
	if is_revolver():                                    # (x7a) one round into the first EMPTY chamber of the OPEN cylinder
		if not cyl_open: return false
		for k in cyl.size():
			var i := (cyl_i + 1 + k) % cyl.size()        # the next chamber to come under the hammer fills first
			if int(cyl[i]) == Chamber.NONE: cyl[i] = Chamber.LIVE; _ev("load"); return true
		return false
	if not has_tube() or mag_rounds >= capacity(): return false
	mag_rounds += 1; _ev("load")
	return true

## (guns8e2-1121) the chamber the NEXT loaded round goes into (load_shell's own order) — -1 = none (shut / full / not a cylinder or break action)
func next_load_chamber() -> int:
	if not is_revolver() or not cyl_open: return -1
	for k in cyl.size():
		var i := (cyl_i + 1 + k) % cyl.size()
		if int(cyl[i]) == Chamber.NONE: return i
	return -1

## the magazine goes in (its platform must match) with `rounds`
func insert_mag(rounds: int, platform_tag := "") -> bool:
	if mag_in or is_revolver(): return false
	if platform_tag != "" and platform_tag != platform(): return false
	mag_in = true; mag_rounds = maxi(rounds, 0); _ev("mag_in")
	return true

## the magazine comes out → the rounds it still holds
func eject_mag() -> int:
	if not mag_in or has_tube() or is_energy(): return -1   # a tube magazine / a cell is part of the gun
	mag_in = false; var r := mag_rounds; mag_rounds = 0; _ev("mag_out")
	return r

func rounds_total() -> int:
	if is_energy(): return mag_rounds
	if is_revolver(): return cyl_live()
	return (mag_rounds if mag_in else 0) + (1 if chamber == Chamber.LIVE else 0)

func state() -> Dictionary:
	return {"mag_in": mag_in, "mag_rounds": mag_rounds, "chamber": ["none", "live", "spent"][chamber], "slide": snappedf(slide, 0.001),
		"locked": locked, "cocked": hammer_cocked, "shots": shots, "dry": dry, "events": events.slice(-12), "impulse_ns": snappedf(impulse(), 0.001),
		"rpm": float(gun.get("rpm", 0.0)), "mode": str(gun.get("mode", "")), "fire_mode": fire_mode, "cap": capacity(), "pellets": pellets(),
		"cyl": cyl.map(func(c): return ["none", "live", "spent"][int(c)]), "cyl_i": cyl_i, "cyl_open": cyl_open,
		"slide_m": float(gun.get("slide_m", 0.0))}   # (guns8e3) the stroke a rack must travel (SLIDE_BACK of it) — suites read it, never a constant

## (w12-1116, list 7A) can ONE round go in through my loading port right now? (pure — load_shell's test without loading): the revolver
## needs its cylinder OPEN with an empty chamber, a tube needs room; any other loading mechanism says yes (its own load_shell decides).
## firearm.gd's port dot shows only while this is true.
func can_load() -> bool:
	if is_revolver(): return cyl_open and cyl.has(Chamber.NONE)
	if has_tube(): return mag_rounds < capacity()
	return true

