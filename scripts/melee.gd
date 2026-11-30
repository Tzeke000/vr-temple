extends RefCounted
## MELEE 6B (melee6b-1114) — MEDIEVAL WEAPONS: Blade & Sorcery's MECHANICS on BONELAB-style physics (Zeke 11-13/14: swords,
## maces, daggers keep B&S's stab / slice / blunt, but the bodies, joints and hands are our physics). LEARN + REWRITE:
## our own code from the numbers in /data/projects/vr_iris/research/bonelab_bas_deep_2026-11-13.md §7 (B&S melee) and
## bonelab_bas_physics_internals_2026-11-13.md §1.6 / §2.6 (pressure entry) — no game code.
##
## 1. WHICH DAMAGER (B&S §7.1): a weapon carries several damagers, each tied to a part of it — the POINT (pierce), the EDGE
##    (slash), the HEAD / the HAFT (blunt). A contact goes to the damagers whose zone it touched, sorted Pierce → Slash →
##    Blunt, each with its own angle test in the weapon's frame:
##      pierce  travel within 35° of the blade's line (guard → tip) and the surface ≤ 60° off square
##      slash   moving OUT of the edge within 35° (any motion along the edge is fine — a drawing cut), ≤ 60° off square
##      blunt   NO direction test: any hit within 60° of square ("a mace head works from every side")
##    nothing passes ⇒ a BAD-ANGLE hit: blunt with a small flat damage (B&S badAngleDamage) — a blade's flat slap.
## 2. ENTRY = PRESSURE (BONELAB StabSlash §2.6): the contact force (impulse / one physics tick, BONELAB's Collision.impulse /
##    fixedDeltaTime) spread over the TIP AREA, against the material's strength in MPa (N/mm² = MPa). A needle and a rod with
##    the SAME energy differ only here. pierce.gd keeps its energy gate (E > E0·s) and its damper joint (B&S) — the pressure
##    test is the extra gate that makes a blunt thing never go in.
## 3. DAMAGE (B&S §7.2, three events; scaled to our health — B&S human 50 HP, ours 10 ⇒ × HP_SCALE):
##      impact  curve(|v_rel|) × class × body part (× thrown) — ONCE per hit, every damager
##      entry   pierce: when the depth passes the part's deep depth → penetrationDamage × the part's deep ×
##              slash:  as soon as the edge is in             → penetrationDamage × the part's slash ×
##      (skewer is not built: the dummy's parts are thin boxes/capsules — see the report)
##    Our curve SHAPES (smoothstep, ease-out for the sword point) through B&S's endpoints, not their keys.
## 4. STAGGER (B&S §7.4 + §7.7): a PUSH LEVEL from the speed (per damager kind; heavy weapons get the "massive" table) →
##    a reaction from (level × state × body part): none / light / medium / full stagger / destabilize (off its post).
## PvP (Zeke 11-14): blades hurt players, but a blade is NEVER jointed INTO an avatar (not decided): the hit that would enter
## deals its impact + entry damage and the blade does not stick. B&S clamps every hit on the PLAYER to [5, 15] of 50 ⇒ ours
## [1, 3] of 10 for blade/melee hits (damage.gd server_clamp).

const HP_SCALE := 0.2                  ## B&S human health 50 → ours 10 (set when HP was 10; int6b: HP is 20 (damage.gd MAX_HP) and this was NOT rescaled — blade fights take 2× the hits, like punches; Zeke decides)
const MAX_TRAVEL_DEG := 35.0           ## [B&S CheckAngles] pierce/slash travel cone (pierce.gd shares these)
const MAX_NORMAL_DEG := 60.0           ## [B&S maxNormalAngle] off-square limit (blunt too)
const BAD_ANGLE_DMG := 0.5             ## [B&S badAngleDamage, inf] a flat/glancing slap with a blade, B&S units (× HP_SCALE)
const CONTACT_DT := 1.0 / 90.0         ## the impulse is spread over one tick at the headset rate (project physics 90 Hz)
const PLAYER_MIN := 1.0                ## [B&S playerMinDamage 5 × HP_SCALE] a blade/melee hit on a player costs at least…
const PLAYER_MAX := 3.0                ## […playerMaxDamage 15 × HP_SCALE] …and at most this
const STAGGER_S := 1.0                 ## a staggered target counts as "staggered" (the table's state) this long [inf: B&S anim]

## damager classes — B&S tier-2 rows (§7.2 table). curve = [v0, dmg0, v1, dmg1] (m/s → B&S damage); rise "fast" = the sword
## point's steep early tangents (ease-out), else a flat-tangent S (smoothstep); mult = tier-2 ×; pen = penetrationDamage;
## thrown = throwedMultiplier; push = which push-level table (§7.4); dismember = min |v| for a cut (not built: dummy only, later)
const CLASS := {
	"dagger_pierce": {"type": "pierce", "curve": [0.0, 1.0, 20.0, 5.0], "mult": 1.0, "pen": 7.5, "thrown": 3.0, "push": "pierce"},
	"sword_pierce": {"type": "pierce", "curve": [0.0, 1.0, 20.0, 10.0], "rise": "fast", "mult": 1.0, "pen": 5.0, "thrown": 1.5, "push": "pierce"},
	"sword_slash": {"type": "slash", "curve": [2.0, 1.0, 20.0, 2.0], "mult": 0.9, "pen": 15.0, "thrown": 1.0, "push": "slash", "dismember": 12.0},
	"dagger_slash": {"type": "slash", "curve": [2.0, 1.0, 20.0, 2.0], "mult": 0.5, "pen": 5.0, "thrown": 1.0, "push": "slash", "dismember": 13.0},
	"axe_slash": {"type": "slash", "curve": [2.0, 1.0, 20.0, 3.0], "mult": 0.9, "pen": 25.0, "thrown": 1.0, "push": "slash", "dismember": 9.0},
	"mace": {"type": "blunt", "curve": [2.0, 1.0, 20.0, 5.0], "mult": 2.4, "pen": 0.0, "thrown": 1.0, "push": "blunt"},
	"mace_heavy": {"type": "blunt", "curve": [2.0, 1.0, 20.0, 5.0], "mult": 2.7, "pen": 0.0, "thrown": 1.0, "push": "blunt_massive"},
	"handle": {"type": "blunt", "curve": [2.0, 1.0, 20.0, 2.0], "mult": 1.0, "pen": 0.0, "thrown": 2.3, "push": "blunt"},
	"handle_heavy": {"type": "blunt", "curve": [2.0, 1.0, 20.0, 5.0], "mult": 1.0, "pen": 0.0, "thrown": 2.0, "push": "blunt"}}

## body-part rows — B&S Creature_HumanMale (§7.2): dmg × (impact), deep_d = pierce deep depth (m), deep × , slash ×
const PART := {
	"head": {"dmg": 3.0, "deep_d": 0.04, "deep": 32.0, "slash": 2.0},
	"torso": {"dmg": 1.0, "deep_d": 0.10, "deep": 2.0, "slash": 1.0},
	"arm": {"dmg": 0.5, "deep_d": 0.10, "deep": 0.5, "slash": 0.5},
	"leg": {"dmg": 0.5, "deep_d": 0.10, "deep": 0.5, "slash": 0.5},          ## (B&S legs share the limb row)
	"hand": {"dmg": 0.25, "deep_d": 0.04, "deep": 0.25, "slash": 0.25}}
## the crash-test dummy's parts (ragdoll.gd PARTS) → a body-part row; a player is hit as "torso" (no parts: test bots are eyes)
const DUMMY_PART := {"head": "head", "chest": "torso", "pelvis": "torso", "arm_l": "arm", "arm_r": "arm", "fore_l": "arm", "fore_r": "arm",
	"thigh_l": "leg", "thigh_r": "leg", "shin_l": "leg", "shin_r": "leg"}

## push levels vs flesh (§7.4): the HIGHEST level whose speed is exceeded (0-based: none below the first = -1)
const PUSH := {"blunt": [4.0, 7.5, 9.0, 12.0, 24.0], "blunt_massive": [3.0, 3.75, 4.5, 6.0, 12.0], "pierce": [6.0, 15.0], "slash": [3.0, 8.0]}
## reaction table (§7.7 melee pushHitBehaviors, the dummy's two states): [level][state][group] — state 0 idle / 1 staggered,
## group 0 other / 1 head-or-leg
const REACT := [
	[["light", "light"], ["none", "none"]],                        ## L0
	[["medium", "full"], ["light", "full"]],                       ## L1  head/leg ⇒ full
	[["full", "destabilize"], ["medium", "destabilize"]],          ## L2  head/leg ⇒ off its post
	[["full", "destabilize"], ["medium", "destabilize"]],          ## L3
	[["destabilize", "destabilize"], ["destabilize", "destabilize"]]]   ## L4  always
## what a reaction does to the dummy (ragdoll.gd stagger): push speed (m/s, a velocity change on the hit part, mass-
## independent like B&S's Acceleration-mode burst) + stun added (damage.gd Stun units; STUN_KNOCK 6) [ours, inf]
const REACTION_FX := {"none": [0.0, 0.0], "light": [0.6, 0.5], "medium": [1.2, 1.5], "full": [2.0, 3.0], "destabilize": [3.0, 99.0]}

# ---------- curves + damage ----------
static func curve(cls: Dictionary, v: float) -> float:
	var c: Array = cls.curve
	var t := clampf((v - float(c[0])) / maxf(float(c[2]) - float(c[0]), 1e-3), 0.0, 1.0)
	var s := (1.0 - pow(1.0 - t, 3.0)) if str(cls.get("rise", "")) == "fast" else t * t * (3.0 - 2.0 * t)
	return lerpf(float(c[1]), float(c[3]), s)

static func cls_of(key: String) -> Dictionary: return CLASS.get(key, CLASS.handle)
static func part_of(group: String) -> Dictionary: return PART.get(group, PART.torso)

## the slowest contact that is a HIT at all: where the class's curve starts (blunt/slash 2 m/s), never under MIN_HIT_V
## (B&S's curve floors at 1 — without a floor a mace RESTING on the dummy would keep hurting it) [ours]
const MIN_HIT_V := 1.0
static func min_hit_v(cls_key: String) -> float: return maxf(float(cls_of(cls_key).curve[0]), MIN_HIT_V)

## impact damage (event 1), ours (× HP_SCALE); 0 below min_hit_v
static func impact_damage(cls_key: String, v: float, group: String, thrown := false) -> float:
	var cls := cls_of(cls_key)
	if v < min_hit_v(cls_key): return 0.0
	var d := curve(cls, v) * float(cls.mult) * float(part_of(group).dmg)
	if thrown: d *= float(cls.get("thrown", 1.0))
	return d * HP_SCALE

## entry damage (event 2), ours: pierce at the deep depth, slash on entry
static func entry_damage(cls_key: String, group: String) -> float:
	var cls := cls_of(cls_key); var p := part_of(group)
	match str(cls.type):
		"pierce": return float(cls.pen) * float(p.deep) * HP_SCALE
		"slash": return float(cls.pen) * float(p.slash) * HP_SCALE
	return 0.0

static func deep_depth(group: String) -> float: return float(part_of(group).deep_d)

## B&S player clamp (scaled): every blade/melee hit on a player costs [PLAYER_MIN, PLAYER_MAX]
static func player_clamp(dmg: float) -> float:
	return 0.0 if dmg <= 0.0 else clampf(dmg, PLAYER_MIN, PLAYER_MAX)

# ---------- entry: pressure (BONELAB) ----------
## contact pressure in MPa (N/mm²): an effective mass m_eff stopped from v_n in one tick, over tip_mm2
static func pressure_mpa(m_eff: float, v_n: float, tip_mm2: float) -> float:
	return (m_eff * maxf(v_n, 0.0) / CONTACT_DT) / maxf(tip_mm2, 1e-3)

static func pressure_enters(m_eff: float, v_n: float, tip_mm2: float, mpa: float) -> bool:
	return mpa >= 0.0 and pressure_mpa(m_eff, v_n, tip_mm2) > mpa

# ---------- which damager (B&S angle sort) ----------
## damagers: [{type: pierce|slash|blunt, cls, at, axis (pierce: guard→tip; slash: along the edge), out (slash: edge normal),
## r (zone radius) | from/to (a segment zone)}], all in WORLD (or all in one frame); v = the weapon's velocity at the contact
## (relative to the target), n = the target's surface normal (out of the target), at = the contact point.
## → {i, type, cls, bad_angle, travel, square}  (i = -1: no damager zone at that point)
static func sort(damagers: Array, at: Vector3, v: Vector3, n: Vector3) -> Dictionary:
	var order := {"pierce": 0, "slash": 1, "blunt": 2}
	var idx := []
	for i in damagers.size():
		if in_zone(damagers[i], at): idx.append(i)
	idx.sort_custom(func(a, b): return order.get(str(damagers[a].type), 3) < order.get(str(damagers[b].type), 3))
	if idx.is_empty(): return {"i": -1, "type": "", "cls": "", "bad_angle": false}
	var vl := v.length()
	var square_v := rad_to_deg(v.angle_to(-n)) if vl > 1e-3 else 90.0          # the travel vs the surface
	for i in idx:
		var d: Dictionary = damagers[i]
		var ty := str(d.type)
		var ok := false; var travel := 0.0; var square := 0.0
		match ty:
			"pierce":
				var a: Vector3 = (d.axis as Vector3).normalized()
				travel = rad_to_deg(a.angle_to(v)) if vl > 1e-3 else 90.0
				square = rad_to_deg(a.angle_to(-n))
				ok = travel <= MAX_TRAVEL_DEG and square <= MAX_NORMAL_DEG
			"slash":
				var e: Vector3 = (d.axis as Vector3).normalized(); var o: Vector3 = (d.out as Vector3).normalized()
				var vh := v - e * v.dot(e)                                          # motion along the edge doesn't count
				travel = rad_to_deg(o.angle_to(vh)) if vh.length() > 0.05 else 90.0
				square = rad_to_deg(o.angle_to(-n))
				ok = travel <= MAX_TRAVEL_DEG and square <= MAX_NORMAL_DEG
			_:
				square = square_v
				ok = square <= MAX_NORMAL_DEG
		if ok: return {"i": i, "type": ty, "cls": str(d.cls), "bad_angle": false, "travel": snappedf(travel, 1), "square": snappedf(square, 1)}
	# nothing passed: the first BLUNT damager in reach takes it as a bad-angle hit; with none, the weapon's flat (handle)
	for i in idx:
		if str(damagers[i].type) == "blunt": return {"i": i, "type": "blunt", "cls": str(damagers[i].cls), "bad_angle": true}
	return {"i": idx[0], "type": "blunt", "cls": "handle", "bad_angle": true}

static func in_zone(d: Dictionary, at: Vector3) -> bool:
	var r := float(d.get("r", 0.05))
	if d.has("from"):
		var a: Vector3 = d.from; var b: Vector3 = d.to
		var ab := b - a
		var t := clampf((at - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		return (a + ab * t).distance_to(at) <= r
	return (d.at as Vector3).distance_to(at) <= r

## the damage a SORTED hit does (impact, + entry if it entered); bad angle ⇒ the flat badAngleDamage, blunt
static func hit_damage(s: Dictionary, v: float, group: String, entered: bool, thrown := false) -> float:
	if s.get("bad_angle", false): return BAD_ANGLE_DMG * float(part_of(group).dmg) * HP_SCALE if v >= min_hit_v(str(s.get("cls", "handle"))) else 0.0
	var d := impact_damage(str(s.cls), v, group, thrown)
	if entered and str(s.type) == "slash": d += entry_damage(str(s.cls), group)       # a slash's entry fires on entry
	return d

# ---------- push + reaction ----------
static func push_level(table: String, v: float) -> int:
	var lv := -1
	var t: Array = PUSH.get(table, PUSH.blunt)
	for i in t.size():
		if v > float(t[i]): lv = i
	return lv

static func reaction(level: int, staggered: bool, group: String) -> String:
	if level < 0: return "none"
	var row: Array = REACT[mini(level, REACT.size() - 1)]
	return str(row[1 if staggered else 0][1 if group in ["head", "leg"] else 0])

## the push table of a damager class (a heavy weapon's blunt = the massive table)
static func push_table(cls_key: String) -> String: return str(cls_of(cls_key).get("push", "blunt"))

# ---------- DISMEMBERMENT (melee2-1114) — B&S §7.3, the TRAINING DUMMY only (avatars: not decided, Zeke) ----------
## The gate, all of it must hold (B&S Damager.TryHit / CheckSlice / RagdollPart.TrySlice):
##   the damager may dismember (slash classes: sword / dagger / axe; never pierce or blunt)
##   THIS hit qualified to enter (pierce.gd's energy + pressure gates passed — armour that blocks the cut blocks the slice)
##   |v| > the class's dismember speed (sword 12, dagger 13, axe 9 m/s — tier-2)
##   the contact lies within SLICE_WIDTH (4 cm) of the joint's cut plane, measured along the limb
##   the blade is near SQUARE to the limb: |L·blade-up| < V/90 and |L·swing| < H/90 (B&S's cheap dot-vs-angle/90 test)
## On success: the joint goes, the cut piece's velocity × SLICE_VMULT + SLICE_SEP m/s along the limb (it pops away), the blade
## does NOT lodge (it carries on at its pre-contact velocity) and can't enter again for SLICE_NO_PEN s; the dummy dies
## (B&S sliceForceKill: every human part). STAND UP reattaches every limb.
const SLICE_WIDTH := 0.04              ## m [B&S sliceWidth default]
const SLICE_VMULT := 0.5               ## [B&S sliceVelocityMultiplier]
const SLICE_SEP := 3.0                 ## m/s [B&S sliceSeparationForce, VelocityChange]
const SLICE_SEP_HEAD := 3.5
const SLICE_NO_PEN := 1.0              ## s [B&S dismembermentNoPenetrationDuration]
const SLICE_ANGLES := {"sword_slash": [90.0, 35.0], "dagger_slash": [60.0, 35.0], "axe_slash": [80.0, 45.0]}   ## [V, H] degrees

static func can_dismember(cls_key: String) -> bool: return cls_of(cls_key).has("dismember") and CLASS.has(cls_key)
static func dismember_v(cls_key: String) -> float: return float(cls_of(cls_key).get("dismember", INF))

## limb = the limb axis (unit, joint → the cut-off piece), plane_d = the contact's distance from the cut plane along it,
## up = the blade's line (unit), fwd = the edge's swing normal (unit). → {ok, why, v_need, up_dot, fwd_dot}
static func slice_ok(cls_key: String, v: float, entered: bool, plane_d: float, limb: Vector3, up: Vector3, fwd: Vector3) -> Dictionary:
	var out := {"ok": false, "why": "", "v_need": dismember_v(cls_key), "up_dot": snappedf(absf(limb.dot(up)), 0.01), "fwd_dot": snappedf(absf(limb.dot(fwd)), 0.01),
		"plane_d": snappedf(plane_d, 0.001)}
	var ang: Array = SLICE_ANGLES.get(cls_key, [90.0, 35.0])
	if not can_dismember(cls_key): out.why = "class"
	elif not entered: out.why = "no_entry"
	elif v <= dismember_v(cls_key): out.why = "speed"
	elif absf(plane_d) > SLICE_WIDTH: out.why = "not_at_joint"
	elif absf(limb.dot(up)) >= float(ang[0]) / 90.0 or absf(limb.dot(fwd)) >= float(ang[1]) / 90.0: out.why = "angle"
	else: out.ok = true
	return out

# ---------- CLASH / PARRY (melee2-1114) — B&S §7.5: the player's parry is plain physics; we add the FEEL + the rule ----------
## Blade-on-blade (or blade-on-shield) contact faster than CLASH_V: a metal clang + spark + haptics, and BOTH weapons are
## PARRIED for PARRY_S — no damage goes through them (a blade stopped by a blade doesn't also cut the body behind it in the
## same breath), and they can't bite. The slower weapon's holder gets the knock (the physics already moves it).
const CLASH_V := 3.0                   ## m/s relative [the doc's §For LUMEN 5: ≈3 m/s]
const PARRY_S := 0.25                  ## s [ours: one solver bounce + the follow-through]
static func is_clash(v_rel: float) -> bool: return v_rel > CLASH_V

## a weapon is parried until its meta "parried_until" (ms)
static func parried(w: Object) -> bool:
	return w != null and is_instance_valid(w) and Time.get_ticks_msec() < int(w.get_meta("parried_until", 0))
static func mark_parried(w: Object) -> void:
	if w != null and is_instance_valid(w): w.set_meta("parried_until", Time.get_ticks_msec() + int(PARRY_S * 1000.0))
