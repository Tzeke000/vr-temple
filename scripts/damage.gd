extends Node
## DAMAGE + HEALTH (6A steps 1–3, damage6a-1114). Zeke 11-14 (lumen_docket §Decided): LUMEN physics like BONELAB's; players CAN
## hurt players; ANY object thrown HARD hurts — a mug too (stricter than BONELAB, whose coffee cup is sound-only).
## The design: research/bonelab_hands_blunt_2026-11-13.md (build list #1–#3; A.1 props, A.1b melee, A.2 fists, A.3 stun).
## LEARN + REWRITE: these are our own formulas from the numbers in that doc — no BONELAB code.
##
## ONE "how hard was that" number: impacts.gd's Δv (the prop's own velocity change, per tick, hold spring removed) — the same
## number that already drives impact sounds, haptics and breakage. impacts.gd hands every hit on a body (a player, the dummy)
## to on_prop_hit(); damage is decided from it here, never measured twice.
##   · PROPS AS CLUBS (A.1): dmg = 0.2 · m · (Δv − 10 · min_v); 0.24 s per prop, a STRONGER hit inside the window still counts.
##     Every prop is a club (Zeke 11-14) at min_v 0.6 ⇒ Δv ≥ 6 m/s; guns/shield at BONELAB's own thresholds (BLUNT table).
##   · MELEE WEAPONS (A.1b): dmg = 0.22 · mult · (J − 6 · m · v_thr), J = (m + 1.65 kg per holding hand) · Δv; 0.3 s window.
##     (BONELAB's J is the contact impulse with the arm still pushing through the swing — the hand share is our stand-in.)
##   · FISTS (A.2): my OWN hands' contacts (fists_step, every peer for its own player): closing ≥ 0.5 m/s and the hand moving
##     ≥ 0.8 m/s vs my body; a STRIKE needs > 2 m/s and x = J / m_hand − 1 > 5; grip > 0.82 ⇒ PUNCH (damage), else SLAP /
##     BACKHAND (palm-on vs side-on, no damage — BONELAB's PunchAttack is the punch branch only).
##     punch dmg = min(0.1 · m_hand · (J − 2), Strength-Upper); J = PUNCH_EFF_KG · closing speed (our hands are kinematic —
##     no contact impulse to read; 2.5 kg = the 1.65 kg hand + the arm driving it, [inf], tune in VR).
##   · FLINCH / STUN (A.3) on the dummy: every contact adds 0.3 × impulse, recovering STUN_RECOVERY / s; past STUN_KNOCK it
##     comes off its post — one hit is capped below the line, so it takes BUILT-UP stun (ragdoll.gd uses Stun).
## SERVER-AUTHORITATIVE HEALTH: the peer that simulates the prop / owns the fist sees the hit at once (a predicted bar) and
## asks; the server checks it (sender, rate, range, per-kind cap, its own cooldown), owns hp{} and tells everyone.
## DOWNED (placeholder, out of scope beyond this): a player at 0 HP is "downed" for DOWN_S, then the server sends them to the
## temple spawn (the unstuck hop: Net._order_tp) with full HP. The dummy at 0 HP is knocked off its post; STAND UP refills it.
## (melee6b-1114, 6B) MEDIEVAL WEAPONS (meta "melee" = the weapon's default B&S class: swords, daggers, maces, axes) take the
## B&S path instead of A.1b — scripts/melee.gd: the contact goes to the weapon's DAMAGER (point / edge / head / haft, angle
## sort), impact = curve(speed) × class × body part (× 0.2 for our HP); pierce.gd reports its own bites (impact + a slash's
## entry) and a point's DEEP entry; a sharp hit on a PLAYER deals what would have entered (no joint — avatars are never
## pierced) and every blade/melee hit on a player costs [1, 3] (B&S's player clamp, scaled). kinds: melee (B&S blunt),
## pierce, slash. The dummy also gets the B&S PUSH: push level (speed) → reaction table → ragdoll.gd melee_push.
const Melee = preload("res://scripts/melee.gd")
const FallDamage = preload("res://scripts/fall_damage.gd")     ## (d7c-small-1115) the B&S-shaped landing curve + the fall tracker
const _Mat = preload("res://scripts/materials.gd")
const BladeSfx = preload("res://scripts/blade_sfx.gd")
const GunFx = preload("res://scripts/gun_fx.gd")               ## (npc9d3) blood shares the gun-fx pools
const BLADE_MAX_SERVER := 35.0   ## server: the most one blade hit may claim (a deep head stab = 32: a kill, B&S §7.2)
const MELEE_BITE_FRAMES := 27    ## a bite pierce.gd just reported: on_prop_hit leaves that contact alone this long (0.3 s at 90 Hz)

# ---------- numbers (doc refs in brackets) ----------
const PROP_K := 0.2              ## [A.1] blunt damage per unit impulse above the threshold
const PROP_THR_X := 10.0         ## [A.1] threshold = 10 × min_v on Δv
const DEFAULT_MIN_V := 0.6       ## Zeke 11-14 "a mug thrown hard hurts": any prop ⇒ Δv ≥ 6 m/s (doc A.1 recommendation for crockery)
const PROP_CD := 0.24            ## [A.1] s per prop
const MELEE_K := 0.22            ## [A.1b]
const MELEE_THR_X := 6.0         ## [A.1b] threshold impulse = 6 · m · v_thr
const MELEE_CD := 0.3            ## [A.1b]
const HAND_KG := 1.65            ## [A.2] the reference 75 kg avatar's hand rigidbody (deep §1.2)
const HAND_SHARE_KG := HAND_KG   ## melee J: each holding hand adds its own mass behind the swing [inf]
const PUNCH_EFF_KG := 2.5        ## our fist's effective mass (hand + the arm driving it) [inf; ragdoll.gd used "2 kg of arm"]
const PUNCH_MIN_CLOSE := 0.5     ## [A.2] m/s closing speed for any contact to count
const PUNCH_MIN_CHEST := 0.8     ## [A.2] m/s hand vs body (√0.64)
const STRIKE_V := 2.0            ## [A.2] closing m/s for a strike
const STRIKE_X := 5.0            ## [A.2] x = J / m_hand − 1 must exceed this
const FIST_GRIP := 0.82          ## [A.2] grip above ⇒ a punch
const BACKHAND_DOT := 0.2        ## [A.2] |hand side axis · normal| above ⇒ backhand
const PUNCH_K := 0.1             ## [A.2]
const PUNCH_J0 := 2.0            ## [A.2]
const PUNCH_CD := 0.25           ## [A.2] CollisionCollector window
const STUN_K := 0.3              ## [A.3] stun per unit contact impulse
const STUN_RECOVERY := 2.0       ## [A.3] Omni Hazmat stunRecovery 2 (per s)
const STUN_KNOCK := 6.0          ## stun past this ⇒ the dummy comes off its post (ours; ≈ two hard punches inside ~½ s)
const STUN_ONE_HIT := 0.75       ## one contact adds at most this share of STUN_KNOCK (spec: "built-up stun, not one hit")
## (int6a land, Zeke 11-14) ONE max-health number for players AND the dummy/NPCs: 20 (was 10). Every max/refill/respawn
## reads it through max_hp(); unit/damage_unit U30 asserts it.
const MAX_HP := 20.0             ## ours: 20 clean punches at the 1.0 cap, ~26 pistol-whips, a hard mug ~50
const PLAYER_HP := MAX_HP
const DUMMY_HP := MAX_HP
const DOWN_S := 3.0              ## downed → back at the temple spawn
## (u7a-ui-1115, Zeke 11-15 22:50–51) HEALTH REGEN: after REGEN_DELAY_S with no hit, a player regains REGEN_HP_S HP per second
## up to MAX_HP. SERVER-authoritative like hp{} (the server's clock, the server's number); peers hear it in whole-HP steps
## (and the last step to full) through _hp_down kind "regen" — ≤ 1 message a second per healing player. Players only: the
## dummy refills when it stands up. A downed player doesn't regen (the respawn refills them).
const REGEN_DELAY_S := 30.0
const REGEN_HP_S := 1.0
const PUNCH_MAX_SERVER := 2.5    ## server: the most one punch may claim (Iris 1.5 × a big body's strength factor)
const BLUNT_MAX_SERVER := 15.0   ## server: the most one blunt hit may claim (a sledge stopped dead is ~11)
const BULLET_MAX_SERVER := 6.0  ## (guns6b-1114) server: the most one bullet may do (the 9 mm's 2.5 at the muzzle; room for a magnum)
const EARTH_MAX_SERVER := 7.0   ## (dec6c-1114, Zeke 21:0x "turn it on") the most one earth-rock hit may do (HP 20 ⇒ ≥ 3 hits to down)
const SERVER_CD := 0.2           ## server: per (attacker, source, target) — a stronger hit inside still counts
const HIT_RANGE_M := 2.5         ## server: the hit point vs the target (players: their head; dummy: its pelvis)
const PUNCH_REACH_M := 2.0       ## server: a punch's hit point vs the puncher's own head
const WHIP_MAX_SERVER := 6.0     ## (7A tentacles) server: the most one water-tentacle slap may claim (= tentacle_power.WHIP_MAX_SERVER)
const FIRE_MAX_SERVER := 15.0   ## (fb8a-1118) the most one fireball may do — Zeke 11-19: a direct SUPER MEGA = 10 (only normals are returned: 3 × 1.25)
const WATER_MAX_SERVER := 20.0  ## (8B DK-D8-35; Zeke 11-20 every parcel per u) the most one water PARCEL may do — the hole punch is the biggest (co-op 20 u × 0.5 × four fists × backwash ≈ 15.6)
const BURN_MAX_SERVER := 1.0    ## (fb8a-1118) the most one burn step may do (Zeke 11-19: 0.3 HP/s in 1 s steps = 0.3; the rate never stacks)
const WHIP_REACH_M := 4.0        ## (7A tentacles) server: a slap's hit point vs the caster's head (arm 1 + 2.2 m tentacle + 0.8 slack)

## blunt profiles: meta "blunt" on a prop picks one; no meta ⇒ "default" (every prop is a club at Δv ≥ 6)
const BLUNT := {
	"default": {"path": "prop", "min_v": DEFAULT_MIN_V},
	"gun": {"path": "prop", "min_v": 0.4},                       ## [A.1] every BONELAB gun + magazine: Δv ≥ 4
	"shield": {"path": "prop", "min_v": 0.7},                    ## [A.1] viking shield (shield-bash)
	"mace": {"path": "melee", "v_thr": 0.5, "mult": 2.0},        ## [A.1b] morningstar / spiked club ×2
	"haft": {"path": "melee", "v_thr": 0.5, "mult": 1.0},        ## [A.1b] axe / hammer heads, blunt side (blades: pierce.gd)
	"blade": {"path": "melee", "v_thr": 0.4, "mult": 1.0},       ## [A.1b] swords/knives: the BLUNT part only (flat, pommel)
	"bat": {"path": "melee", "v_thr": 0.6, "mult": 1.5},         ## [A.1b] baseball bat
	"none": {"path": "none"}}

# ---------- pure formulas (unit/damage_unit) ----------
static func prop_damage(kg: float, dv: float, min_v: float) -> float:
	return maxf(0.0, PROP_K * kg * (dv - PROP_THR_X * min_v))

static func melee_j(kg: float, dv: float, hands: int) -> float:
	return (kg + HAND_SHARE_KG * float(hands)) * dv

static func melee_damage(j: float, kg: float, v_thr: float, mult: float) -> float:
	return maxf(0.0, MELEE_K * mult * (j - MELEE_THR_X * kg * v_thr))

static func punch_j(v_close: float) -> float:
	return PUNCH_EFF_KG * maxf(v_close, 0.0)

static func punch_damage(j: float, cap: float) -> float:
	return clampf(PUNCH_K * HAND_KG * (j - PUNCH_J0), 0.0, maxf(cap, 0.0))

static func stun_of(impulse: float) -> float:
	return STUN_K * maxf(impulse, 0.0)

## "" (not a hit) | "touch" (counts as contact, no strike) | "punch" | "slap" | "backhand"
static func strike_class(v_close: float, chest_rel: float, j: float, grip: float, side_dot: float) -> String:
	if v_close < PUNCH_MIN_CLOSE or chest_rel < PUNCH_MIN_CHEST: return ""
	var x := j / HAND_KG - 1.0
	if v_close <= STRIKE_V or x <= STRIKE_X: return "touch"
	if grip > FIST_GRIP: return "punch"
	return "backhand" if absf(side_dot) > BACKHAND_DOT else "slap"

## the blunt profile of a prop (a node, or a dict with mass/blunt for tests)
static func profile_for(p) -> Dictionary:
	var key := "default"
	if p is Dictionary: key = str(p.get("blunt", "default"))
	elif p is Object and p.has_meta("blunt"): key = str(p.get_meta("blunt"))
	return BLUNT.get(key, BLUNT.default)

## server: what one claim may be worth
static func server_clamp(kind: String, dmg: float) -> float:
	if is_nan(dmg) or is_inf(dmg) or dmg <= 0.0: return 0.0
	if kind == "bullet": return minf(dmg, BULLET_MAX_SERVER)
	if kind == "earth": return minf(dmg, EARTH_MAX_SERVER)
	if kind == "fall": return minf(dmg, MAX_HP)
	if kind in ["pierce", "slash"]: return minf(dmg, BLADE_MAX_SERVER)
	if kind == "whip": return minf(dmg, WHIP_MAX_SERVER)         # (7A tentacles) a water-tentacle slap
	if kind == "fire": return minf(dmg, FIRE_MAX_SERVER)         # (fb8a-1118 §8) a fireball's impact + explosion
	if kind == "burn": return minf(dmg, BURN_MAX_SERVER)         # (fb8a-1118 §8 / DK-D8-68) one burn step
	if kind == "water": return minf(dmg, WATER_MAX_SERVER)       # (8B DK-D8-35, Zeke 11-20) any water parcel: 0.5 per u that arrives
	return minf(dmg, PUNCH_MAX_SERVER if kind == "punch" else BLUNT_MAX_SERVER)

## (melee6b) what a claim is worth against THIS target: a player takes every blade/melee hit clamped to [1, 3] (B&S)
static func target_clamp(key: String, kind: String, dmg: float) -> float:
	dmg = server_clamp(kind, dmg)
	if key.begins_with("p") and kind in ["melee", "pierce", "slash"]: return Melee.player_clamp(dmg)
	return dmg

## per-key cooldown: a hit inside the window counts only if it is STRONGER than the one that opened it [A.1 ★new]
## (ha7a-hitauth-1116) PER-ENTRY EXPIRY: an entry whose window has passed is the same as no entry, so only those are pruned —
## the old `> 256 ⇒ clear()` wiped EVERY live window at once (256 junk keys from one cheater flushed everyone's cooldowns).
## Bounded: past CD_CAP the expired go first, then (only if still over) the live window that ends soonest — never a global reset.
const CD_CAP := 512
class Cooldown:
	var last := {}                 ## key -> [t, strength, t_expires]
	var evicted := 0               ## (tests) live windows dropped by the hard cap (expired ones don't count)
	func accept(key, t: float, strength: float, cd: float) -> bool:
		var l = last.get(key)
		if l != null and t - float(l[0]) < cd and strength <= float(l[1]): return false
		last[key] = [t, strength, t + cd]
		if last.size() > CD_CAP: prune(t, key)
		return true
	func prune(t: float, keep = null) -> void:
		for k in last.keys():
			if float(last[k][2]) <= t: last.erase(k)
		while last.size() > CD_CAP:
			var kmin = null; var emin := INF
			for k in last:
				if k != keep and float(last[k][2]) < emin: emin = float(last[k][2]); kmin = k
			if kmin == null: break
			last.erase(kmin); evicted += 1

## the dummy's stun meter [A.3]
class Stun:
	var value := 0.0
	func add(s: float) -> void: value += minf(maxf(s, 0.0), STUN_KNOCK * STUN_ONE_HIT)
	func add_ret(s: float) -> bool: add(s); return knocked()
	func decay(dt: float) -> void: value = maxf(0.0, value - STUN_RECOVERY * dt)
	func knocked() -> bool: return value >= STUN_KNOCK
	func reset() -> void: value = 0.0

# ---------- the node (Net/Damage) ----------
signal hit_shown(target: String, dmg: float, kind: String)        ## (fx/tests) a hit I see — predicted or from the server
signal hp_changed(target: String, hp: float, kind: String)        ## (u7a) every change of a shown HP: hits, regen, respawn, refill, sync
var hp := {}                    ## SERVER (offline: me): target key -> hp
var view := {}                  ## every peer: target key -> the hp I show (server's word; my predicted hits in between)
var downed := {}                ## server: player key -> seconds left down
var last_hit := {}              ## server: player key -> _t of its last applied hit (regen waits REGEN_DELAY_S after it)
var regen_sent := {}            ## server: player key -> the HP last told to the peers by a regen step
var hits: Array = []            ## (tests) the last hits I reported or saw: {target, dmg, kind, src, by, t, ok}
var seen: Array = []            ## (tests) impacts.gd: the last hard hits (> 3 m/s) of props I simulate + what it said they hit
var misses: Array = []          ## (tests) contacts too soft to count: {side, v, chest, target}
var strikes: Array = []         ## (tests) my own fists' contacts: {side, cls, v, j, x, target, dmg}
var applied := 0                ## (tests) server: hits applied
var refused: Array = []         ## (tests) server: [why, ...] last refusals
var _cd := Cooldown.new()       ## my reports (per prop / per fist)
var _scd := Cooldown.new()      ## server
var _pcd := Cooldown.new()      ## (rest7a2) my PREDICTIONS, mirroring the server window (_scd) so I never show a hit it refuses
var _t := 0.0
## (dec6c-1114, Zeke 21:0x: "a cheat for invulnerability added to the menu") player keys whose damage the server ignores.
## SERVER: the truth; every peer: a copy (so a hit I predict on an invulnerable player doesn't drop its bar). Set ONLY through
## set_invulnerable → the server, gated like the other host cheats (net.gd HOST_ONLY make_day/make_night): online = hosts
## (Net.admins) only, offline = always (it's your game). Survives being downed/respawning; cleared when the player leaves.
var invuln := {}
## (d7c-small-1115, Zeke VR 11-14 23:14:44 "fall damage gets an ON/OFF toggle, like the other cheats") player keys whose FALL
## damage is OFF. Default: on for everyone. Same rules as invuln: set through set_fall_damage → the server, hosts only online.
var nofall := {}

static func player_key(peer: int) -> String: return "p%d" % peer

func max_hp(key: String) -> float:
	if npcs.has(key): return float(npcs[key].stats.hp)
	return DUMMY_HP if key == "dummy" else PLAYER_HP

## (npc9d-1126) every NPC (npc.gd) by its key "n<id>" — on every peer; an ALLY and a player never damage each other
var npcs := {}
func _ally_pair(a: String, b: String) -> bool:
	var ally := func(k: String) -> bool: return npcs.has(k) and npcs[k].disposition == "ally"
	return (ally.call(a) and b.begins_with("p")) or (ally.call(b) and a.begins_with("p"))

func hp_of(key: String) -> float:
	if hp.has(key): return float(hp[key])
	return float(view.get(key, max_hp(key)))

func _physics_process(delta: float) -> void:
	_t += delta
	_fists_step(delta)
	if not bleeders.is_empty(): _bleed_step()
	if not Net.online() or Net.is_server: _fall_tick()          # (7A) FALL DAMAGE — server-authoritative (block at the end)
	if (not Net.online() or Net.is_server) and not downed.is_empty():
		for k in downed.keys():
			downed[k] = float(downed[k]) - delta
			if float(downed[k]) <= 0.0: downed.erase(k); _respawn(k)
	if not Net.online() or Net.is_server: regen_step(delta); _potion_refills()

## SERVER (offline: me): REGEN_HP_S per second for every hurt, not-downed PLAYER whose last hit is ≥ REGEN_DELAY_S old
func regen_step(delta: float) -> void:
	for k in hp.keys():
		if not str(k).begins_with("p") or downed.has(k): continue
		var cur := float(hp[k]); var mx := max_hp(k)
		if cur >= mx or cur <= 0.0: continue
		if _t - float(last_hit.get(k, -INF)) < REGEN_DELAY_S: continue
		var nv := minf(mx, cur + REGEN_HP_S * delta)
		hp[k] = nv; view[k] = nv
		var sent := float(regen_sent.get(k, cur))
		if floorf(nv) > floorf(sent) or nv >= mx:                 # whole-HP steps + the last one to full
			regen_sent[k] = nv
			hp_changed.emit(k, nv, "regen")
			if Net.online() and Net.is_server: _hp_down.rpc(k, nv, 0.0, "regen", 0)

## the TARGET a collider belongs to: "dummy", "p<peer>" (another player, or me), or ""
func target_key(o) -> String:
	if o == null or not (o is Object) or not is_instance_valid(o): return ""
	if o.has_meta("npc"): return str(o.get_meta("npc"))               # (npc9d3: before "ragdoll" — an NPC's body parts carry both)
	if o.has_meta("ragdoll"): return "dummy"
	if o is CollisionObject3D and o.has_meta("avatar"): return ""       # a remote HAND: hands meeting hands isn't a hit
	var me = Net.world.player if Net.world else null
	var n = o
	for k in 5:
		if n == null: return ""
		if me != null and n == me: return player_key(_my_id())
		if n.get("peer_id") != null and n.get("display_name") != null and int(n.peer_id) > 0: return player_key(int(n.peer_id))
		n = n.get_parent()
	return ""

func _my_id() -> int: return Net.self_id() if Net.online() else 1

## impacts.gd: prop `p` (which I simulate / hold) hit `o` with velocity change dv (hold spring removed). One place decides.
func on_prop_hit(p, o, dv: float, pv := Vector3.ZERO, pw = null) -> void:
	if is_instance_valid(p) and p.has_meta("melee") and _is_parry_body(o): _clash(p, o, pv, pw); return   # (melee2) blade meets blade/shield
	var key := target_key(o)
	if key == "" or not is_instance_valid(p): return
	var hands := _holding_hands(p)
	if hands > 0 and key == player_key(_my_id()): return                   # my own held thing against my own body: not a blow
	if p.has_meta("melee"): _bs_hit(p, o, key, dv, pv, hands, pw); return     # (melee6b) a medieval weapon: B&S
	var prof := profile_for(p)
	var path := str(prof.get("path", "prop"))
	if path == "none": return
	var kg: float = p.mass
	var dmg := 0.0; var cd := PROP_CD; var strength := 0.0; var kind := "blunt"
	if path == "melee":
		var j := melee_j(kg, dv, hands)
		dmg = melee_damage(j, kg, float(prof.v_thr), float(prof.mult)); cd = MELEE_CD; strength = j; kind = "melee"
	else:
		dmg = prop_damage(kg, dv, float(prof.min_v)); strength = kg * dv
	if dmg <= 0.0: return
	if not _cd.accept("prop:" + str(p.prop_id) + ">" + key, _t, strength, cd): return
	report_hit(key, dmg, kind, p.global_position, str(p.prop_id))

func _holding_hands(p) -> int:
	if p.has_method("is_picked_up") and p.is_picked_up(): return 2 if p.get("second_hand") != null and p.get("second_hand") else 1
	if p.get("desktop_held") == true: return 1
	return 0

## a hit I saw (my prop / my fist): show it NOW, ask the server
func report_hit(key: String, dmg: float, kind: String, at: Vector3, src: String) -> void:
	dmg = target_clamp(key, kind, dmg)
	if dmg <= 0.0 or invuln.has(key) or _ally_pair(player_key(_my_id()), key): return
	# (rest7a2-1117, meleemp M2/M3) never PREDICT a hit the server's own cooldown will refuse: the same key (attacker, verified
	# source, target), strength and SERVER_CD as apply_server. 1be7804 keyed the server window on the source (one 0.2 s window per
	# dagger>target) while B&S contact hits pass a 0.1 s per-COLLIDER window here ⇒ a dagger rattling on Tester showed 5 hits,
	# the server applied 4, my view stayed 1 HP low for good. (A refusal that still slips through — jitter — is resynced: _hit_up.)
	if not _pcd.accept("%d:%s>%s" % [_my_id(), source_key(kind, src), key], _t, dmg, SERVER_CD): return
	view[key] = maxf(0.0, float(view.get(key, max_hp(key))) - dmg)       # predicted: the server's word replaces it
	_log({"target": key, "dmg": snappedf(dmg, 0.001), "kind": kind, "src": src, "by": _my_id(), "t": snappedf(_t, 0.01), "ok": "predicted"})
	hit_shown.emit(key, dmg, kind)
	hp_changed.emit(key, float(view[key]), kind)
	if Net.online() and not Net.is_server: _hit_fx(key, at, dmg, kind)   # (npc9d3) my own hit shows + sounds at once (the server skips me)
	if not Net.online() or Net.is_server: apply_server(_my_id(), key, dmg, kind, at, src)
	else: _hit_up.rpc_id(1, key, dmg, kind, at, src)

## (npc9d3 → hf9combat 9HF-4..7) WOUNDS by the body's MATERIAL (npc.gd "material"; research/bas_9f_study_2026-11-29.md §2, B&S + its
## RealisticBleeding mod). FLESH: a blow BRUISES where it landed (B&S blunt = the bruise channel); a solid one bleeds too (≥ 5 % of its
## health, a FACE blow from 2 %: the nosebleed); a blade / bullet BLEEDS from the entry point and keeps bleeding (bleeders below), a STAB
## spurts. METAL never bleeds or bruises: SPARKS at the hit + a DENT mark. Fire / water / earth / whip leave nothing. Marks clear on
## respawn (npc.gd clean). s = dmg / max_hp × 4 in 0.2..1 sizes the spray + the mark.
const BLOWS := ["blunt", "melee", "punch", "npc"]
const SHARP := ["pierce", "slash", "bullet"]
static func wound(mat: String, kind: String, frac: float, face := false) -> String:
	if not kind in BLOWS and not kind in SHARP: return ""
	if mat == "metal": return "dent"
	if kind in SHARP: return "stab" if kind == "pierce" else "cut"
	return "bash" if frac >= (0.02 if face else 0.05) else "bruise"
static func bleed_s(frac: float) -> float: return clampf(frac * 4.0, 0.2, 1.0)
## THE body tag (9HF-4): an NPC's row; players (and the dummy) are flesh
func material_of(key: String) -> String: return str(npcs[key].stats.material) if npcs.has(key) else "flesh"

func _face(key: String, at: Vector3) -> bool:
	return (npcs[key] as Node3D).to_local(at).y > float(npcs[key].stats.height) - 0.3

## an accepted hit's look + sound on THIS peer: the wound (an NPC) and — a fist or an NPC's blow on ANY humanoid, players too — the
## punch sound AT the contact (9HF-7, Zeke 23:10: "so the one hit KNOWS they got punched"); the target's material picks the bank
## (flesh smack / metal knock), the blow's strength the tier + loudness (B&S punch range 2 → 9 m/s)
func _hit_fx(key: String, at: Vector3, dmg: float, kind: String) -> void:
	var frac := dmg / max_hp(key)
	if kind in ["punch", "npc"]:
		Impacts.play(at, material_of(key), 9.0 * bleed_s(frac), 0.5, 0.1, "flesh", material_of(key))
		if npcs.has(key): npcs[key].sfx_log.append(["hit", Impacts.heard[-1].fam])
	if not npcs.has(key): return
	var w := wound(material_of(key), kind, frac, _face(key, at))
	if w != "": _wound_at(key, (npcs[key] as Node3D).to_local(at), bleed_s(frac), w)

@rpc("authority", "unreliable")
func _hit_fx_down(key: String, l: Vector3, dmg: float, kind: String) -> void:
	if not (npcs.has(key) or key.begins_with("p")) or not (kind in BLOWS or kind in SHARP) or not l.is_finite() or not is_finite(dmg): return
	if npcs.has(key) and l.length() > 3.0: return
	_hit_fx(key, (npcs[key] as Node3D).to_global(l) if npcs.has(key) else l, clampf(dmg, 0.0, max_hp(key)), kind)

var wound_log: Array = []       ## (tests) [key, wound] per mark shown on this peer
## the mark goes on the NPC (standing: on its capsule's skin — a fist's centre sits inside it) or the body part nearest the wound (down);
## its normal points out from the centre line
func _wound_at(key: String, l: Vector3, s: float, w: String) -> void:
	var npc: Node3D = npcs[key]
	var at := npc.to_global(l)
	var on: Node3D = npc
	var rag = npc.get("rag")
	if is_instance_valid(rag) and not rag.mounted: on = rag.bodies.get(rag.part_near(at, 0.4), npc)
	var c := on.global_position if on != npc else npc.global_position + Vector3(0, clampf(l.y, 0.2, 1.6), 0)
	var n := (at - c).normalized() if (at - c).length() > 1e-3 else npc.global_basis.z
	if on == npc: at = c + n * float(npc.stats.radius)
	npc.set("wounds", int(npc.get("wounds")) + 1)
	wound_log.append([key, w]); if wound_log.size() > 30: wound_log.pop_front()
	if w == "dent": GunFx.impact(Net.world, at, n, "metal")             # the hard-surface sparks (no bullet hole: col null)
	if w in ["dent", "bruise", "bash"]: GunFx.mark(Net.world, at, n, s, on, "dent" if w == "dent" else "bruise")
	if w in ["bash", "cut", "stab"]: GunFx.blood(Net.world, at, n, s, on)
	if w in ["cut", "stab"]: _bleeder(key, on, at, n, s, w == "stab", l.y / float(npc.stats.height))

## BLEEDERS (RealisticBleeding, study §2.2): a wound keeps bleeding 3–8 s × (head 2, neck 5, torso 2), a drop every 1–2 s ÷ (1.7, 4, 2);
## a STAB spurts (a full spray, twice as often), a cut drips (a small one); a new wound ≤ 5 cm from a live one feeds it. ≤ 16 live.
const BLEEDERS := 16
const BLEED_MERGE_M := 0.05
var bleeders: Array = []        ## {key, on, l, n (both `on`-local), s, stab, end, next, gap}
var pulses := 0                 ## (tests) bleeder pulses shown
static func bleed_mult(y_frac: float) -> Vector2:                     # (duration ×, frequency ×) by height on the body
	if y_frac > 0.83: return Vector2(2.0, 1.7)                          # head (the top 0.3 m of 1.75)
	if y_frac > 0.75: return Vector2(5.0, 4.0)                          # neck
	return Vector2(2.0, 2.0) if y_frac > 0.5 else Vector2.ONE           # torso / limbs

func _bleeder(key: String, on: Node3D, at: Vector3, n: Vector3, s: float, stab: bool, y_frac: float) -> void:
	var m := bleed_mult(y_frac)
	var end := _t + randf_range(3.0, 8.0) * m.x
	var l := on.to_local(at)
	for b in bleeders:
		if b.on == on and (b.l as Vector3).distance_to(l) <= BLEED_MERGE_M: b.end = maxf(b.end, end); return
	var gap := randf_range(1.0, 2.0) / m.y * (0.5 if stab else 1.0)
	bleeders.append({"key": key, "on": on, "l": l, "n": on.global_basis.inverse() * n, "s": s, "stab": stab, "end": end, "next": _t + gap, "gap": gap})
	if bleeders.size() > BLEEDERS: bleeders.pop_front()

func _bleed_step() -> void:
	for b in bleeders.duplicate():
		if not is_instance_valid(b.on) or _t >= b.end: bleeders.erase(b); continue
		if _t < b.next: continue
		b.next = _t + b.gap; pulses += 1
		var on: Node3D = b.on
		GunFx.blood(Net.world, on.to_global(b.l), on.global_basis * (b.n as Vector3), b.s if b.stab else b.s * 0.4, null, true)

func stop_bleeding(key: String) -> void: bleeders = bleeders.filter(func(b): return b.key != key)

func _log(h: Dictionary) -> void:
	hits.append(h); if hits.size() > 30: hits.pop_front()

@rpc("any_peer", "reliable")
func _hit_up(key: String, dmg: float, kind: String, at: Vector3, src: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "hit"): return
	if key.length() > 12 or src.length() > 48 or kind.length() > 8 or not at.is_finite(): return
	var no := client_kind_refusal(kind)
	if no != "": _refuse(no); return
	if not apply_server(id, key, dmg, kind, at, src) and (key == "dummy" or key.begins_with("p") or npcs.has(key)):
		# (rest7a2-1117) the sender already SHOWED this hit (report_hit predicts) — a refusal must tell it the real number, or its
		# view of the target stays low for good (meleemp M3: 15 vs 16). Not a hit ⇒ "sync": no hit feedback, no hit log.
		_hp_down.rpc_id(id, key, float(hp.get(key, max_hp(key))), 0.0, "sync", 0)

## kinds only the SERVER may apply (it flies the bullets / the rocks itself): a client's _hit_up claiming one is refused
static func client_kind_refusal(kind: String) -> String:
	if kind == "bullet": return "a bullet hit is the server's own (firearms.gd), never a client's word"
	if kind == "npc": return "an NPC's hit is the server's own (npc.gd), never a client's word"   # (npc9d-1126)
	if kind == "earth": return "an earth hit is the server's own (earth_casts.gd), never a client's word"
	if kind == "fall": return "a fall is the server's own (damage.gd _fall_tick), never a client's word"
	if kind == "water": return "a water hit is the server's own (water_casts.gd), never a client's word"   # (8B)
	if kind == "fire" or kind == "burn": return "a fire/burn hit is the server's own (fire_casts.gd), never a client's word"   # (fb8a gate 11-20: hitauth S3 caught it — apply_server skips the range check for these)
	return ""

## (ha7a-hitauth-1116, list 7A — bp_net_1116 HIGH) kinds a CLIENT may claim (_hit_up). Every one goes through claim_refusal
## when it comes from a remote peer: the SOURCE must be real and theirs (a prop they own/hold, their own fist, their live
## tentacle) and plausibly AT the hit — before, blunt/melee/pierce/slash checked only "the hit point is near the target", so a
## client could hit anyone from anywhere, and `src` was free text the cooldown was keyed on (a new src each time = no cooldown).
const CLIENT_KINDS := ["blunt", "melee", "punch", "pierce", "slash", "whip"]
const PROP_KINDS := ["blunt", "melee", "pierce", "slash"]   ## the source is a prop (src = its prop_id, + "#type" for blades)
const PROP_HIT_PAD_M := 1.0      ## server: the prop's server copy vs the hit point: its bound radius + this + its speed × lag
const PROP_LAT_S := 0.3          ## server: the server's copy of a prop / head trails the claim (= props.gd GRAB_LAT_S)
const SWING_PAD_M := 0.5         ## server: a HELD/swung prop vs the attacker's head: their grab reach + the prop's radius + this
const THROW_RANGE_M := 30.0      ## server: a THROWN prop's hit point vs the thrower's head (the throw cap 16 m/s ⇒ ~26 m flat)
const FLIGHT_V := 2.0            ## server: a prop moving at least this on the server's copy (or in props.gd's release window) is in flight

## the cooldown's SOURCE part — derived from what the server checked, never raw client text: a prop id (+ the kind, so a
## blade's slash and its deep stab keep their own windows), a fist side, a tentacle hand, a bullet's server shot id
static func source_key(kind: String, src: String) -> String:
	if kind in PROP_KINDS: return "prop:%s#%s" % [src.get_slice("#", 0), kind]
	if kind == "punch": return "fist:L" if src == "fistL" else "fist:R"
	if kind == "whip": return "tent:" + src.trim_prefix("tent:")
	return "%s:%s" % [kind, src]

## SERVER: does peer `by`'s claim name a real source of theirs, plausibly at `at`? → "" or the refusal
func claim_refusal(by: int, kind: String, at: Vector3, src: String) -> String:
	if kind == "punch":
		return "" if src == "fistL" or src == "fistR" else "unknown fist"
	if kind == "whip":
		var h := src.trim_prefix("tent:")
		if h != "0" and h != "1": return "unknown tentacle"
		var tc = Net.powers.tentacles if Net.get("powers") != null and Net.powers and Net.powers.get("tentacles") != null else null
		if tc == null or not tc.server_k.has("%d:%s" % [by, h]): return "no tentacle"
		return ""
	if not kind in PROP_KINDS: return "kind"
	var p = Props._props.get(src.get_slice("#", 0))
	if p == null or not is_instance_valid(p) or not (p is Node3D): return "no such prop"
	if int(p.owner_peer) != by and not holds(by, str(p.prop_id)): return "not their prop"
	var pv: float = (p as RigidBody3D).linear_velocity.length() if p is RigidBody3D else 0.0
	var br: float = Props.bound_r(p)
	if (p as Node3D).global_position.distance_to(at) > br + PROP_HIT_PAD_M + pv * PROP_LAT_S: return "prop not at the hit"
	var head := Net._remote_head(by)
	if not head.is_finite(): return "no body"
	if head.distance_to((p as Node3D).global_position) <= Props.grab_reach(by) + br + SWING_PAD_M + pv * PROP_LAT_S: return ""   # in hand / swung
	var flying: bool = pv >= FLIGHT_V or Props._rel.has(str(p.prop_id))
	if flying and head.distance_to(at) <= THROW_RANGE_M: return ""                                    # thrown
	return "out of reach"

## SERVER: has `by` a hand on prop `id` (co-op holders: id -> {grab_key: {peer, …}})
func holds(by: int, id: String) -> bool:
	var hs = Props.holders.get(id)
	if not (hs is Dictionary): return false
	for k in hs:
		var r = hs[k]
		if r is Dictionary and int(r.get("peer", -1)) == by: return true
	return false

## SERVER (offline: me) — the one place health changes. → true if applied
## `shot` (ha7a): a projectile's server-known id (firearms.gd: one per bullet/pellet) — its cooldown key instead of the gun
func apply_server(by: int, key: String, dmg: float, kind: String, at: Vector3, src: String, shot := "") -> bool:
	if not kind in ["blunt", "melee", "punch", "pierce", "slash", "bullet", "earth", "whip", "fall", "fire", "burn", "water", "npc"]: return _refuse("kind")
	var atk := src if by == 0 else player_key(by)                        # (npc9d-1126) by 0 = an NPC: its hit names the NPC (src) as the source
	if _ally_pair(atk, key): return _refuse("ally")
	if kind == "fall" and key != player_key(by): return _refuse("a fall is your own")          # (d7c-small-1115) only ever your own
	if kind == "fall" and nofall.has(key): return _refuse("fall damage off")                    # (d7c-small-1115) the Settings toggle
	dmg = target_clamp(key, kind, dmg)
	if dmg <= 0.0: return _refuse("nothing")
	if npcs.has(key): dmg *= npcs[key].head_x(kind, at)                # (npc9d4) a head hit on a standing NPC (npc.gd HEAD_X)
	var tpos := _target_pos(key)
	if not tpos.is_finite(): return _refuse("no target")
	if key == player_key(by) and kind == "punch": return _refuse("own fist")
	if invuln.has(key): return _refuse("invulnerable")
	# (earth: the server found the hit itself — earth_casts' capsule test; a tall rock's centre can sit > 2.5 m from the head)
	if not kind in ["earth", "fall", "fire", "burn", "water"] and at.distance_to(tpos) > HIT_RANGE_M: return _refuse("too far from the target")   # (fb8a: fire_casts found it itself)
	if kind == "punch" and Net.online() and by != _my_id():
		var h := Net._remote_head(by)
		if not h.is_finite() or h.distance_to(at) > PUNCH_REACH_M: return _refuse("out of reach")
	if kind == "whip":                                                 # (7A tentacles) the tip within the caster's reach + a tentacle
		if key == player_key(by): return _refuse("own whip")
		var hw: Vector3 = Net._remote_head(by) if Net.online() and by != _my_id() else _target_pos(player_key(by))
		if not hw.is_finite() or hw.distance_to(at) > WHIP_REACH_M: return _refuse("out of reach")
	if kind in CLIENT_KINDS and Net.online() and by != _my_id() and by > 0:   # (ha7a) a remote claim: the source is real, theirs, AT the hit (by 0: the server's own NPC)
		var no := claim_refusal(by, kind, at, src)
		if no != "": return _refuse(no)
	# (ha7a) keyed on the VERIFIED source (+ attacker + target) — a rotated src text no longer opens a fresh window. A bullet is
	# keyed on its own server shot id (each is its own hit; the gun's cycle rate limits them) — no shot id ⇒ no window, as before.
	if not (kind == "bullet" and shot == "") and not _scd.accept("%d:%s>%s" % [by, source_key(kind, shot if kind == "bullet" else src), key], _t, dmg, SERVER_CD): return _refuse("cooldown")
	if downed.has(key) or (npcs.has(key) and npcs[key].state == "dead"): return _refuse("downed")
	var left := maxf(0.0, float(hp.get(key, max_hp(key))) - dmg)     # the SERVER's own number (never my predicted view)
	hp[key] = left; view[key] = left; applied += 1
	last_hit[key] = _t; regen_sent[key] = left                      # (u7a) regen waits REGEN_DELAY_S from THIS hit
	hp_changed.emit(key, left, kind)
	_log({"target": key, "dmg": snappedf(dmg, 0.001), "kind": kind, "src": src, "by": by, "t": snappedf(_t, 0.01), "ok": "server", "hp": snappedf(left, 0.001)})
	if Net.online() and Net.is_server: _hp_down.rpc(key, left, dmg, kind, by)
	if kind == "whip" and key.begins_with("p"): _whip_wets(int(key.substr(1)))   # (fb8a_dmg_1119) a water tentacle is WATER
	if (kind in BLOWS or kind in SHARP) and (npcs.has(key) or kind in ["punch", "npc"]):   # WOUND + punch sound: here + everyone but a predicting attacker
		_hit_fx(key, at, dmg, kind)
		var l: Vector3 = (npcs[key] as Node3D).to_local(at) if npcs.has(key) else at
		for pid in Net.names if Net.online() and Net.is_server else []:
			if not (pid == by and kind in CLIENT_KINDS): _hit_fx_down.rpc_id(pid, key, l, dmg, kind)
	if npcs.has(key) and atk.begins_with("p"): npcs[key].hurt(atk)   # (npc9d-1126) its disposition reacts (npc.gd on_hurt)
	if left <= 0.0: _down(key)
	return true

## (fb8a_dmg_1119, Zeke 11-19 "the ONLY way to stop burning = GET WET … any water attack") a water-tentacle slap that landed puts
## the player's BURNING out (fire_casts owns the burn; offline the local peer is 1 here, Net.powers.my_key() there)
func _whip_wets(peer: int) -> void:
	var fc = Net.powers.get("fire") if Net.powers else null
	if fc == null or not fc.has_method("extinguish_player"): return
	if not Net.online() and peer == _my_id(): peer = Net.powers.my_key()
	fc.extinguish_player(peer, "whip")

func _refuse(why: String) -> bool:
	refused.append(why); if refused.size() > 20: refused.pop_front()
	return false

var test_targets := {}          ## (tests) key -> a head position the server should take as that target's
func _target_pos(key: String) -> Vector3:
	if test_targets.has(key): return test_targets[key]
	if npcs.has(key): return (npcs[key] as Node3D).global_position + Vector3(0, 1.2, 0)   # (npc9d) its chest
	if key == "dummy":
		var dm = get_tree().get_first_node_in_group("ragdoll")
		return dm.bodies.pelvis.global_position if dm else Vector3.INF
	if not key.begins_with("p"): return Vector3.INF
	var peer := int(key.substr(1))
	if Net.online():
		if peer == _my_id() and Net.world and Net.world.player: return Net.world.player.get_pose()["head"].origin
		return Net._remote_head(peer) if Net.names.has(peer) else Vector3.INF
	return Net.world.player.get_pose()["head"].origin if Net.world and Net.world.player and peer == 1 else Vector3.INF

@rpc("authority", "reliable")
func _hp_down(key: String, left: float, dmg: float, kind: String, by: int) -> void:
	if key.length() > 12 or not is_finite(left): return
	var mine_predicted: bool = by == _my_id() and kind != "bullet"     # (bullets are never predicted: the server flies them)
	view[key] = left
	hp_changed.emit(key, left, kind)
	if dmg <= 0.0 or kind in ["respawn", "refill", "sync", "regen", "heal"]: return   # (u7a) not a hit: no hit feedback, no hit log
	if not mine_predicted:
		_log({"target": key, "dmg": snappedf(dmg, 0.001), "kind": kind, "src": "", "by": by, "t": snappedf(_t, 0.01), "ok": "server", "hp": snappedf(left, 0.001)})
		hit_shown.emit(key, dmg, kind)

## 0 HP: a player is DOWNED (DOWN_S, then the temple spawn), the dummy comes off its post
func _down(key: String) -> void:
	if npcs.has(key): npcs[key].die(); return                        # (npc9d-1126) it respawns itself (npc.gd RESPAWN_S)
	if key == "dummy":
		var dm = get_tree().get_first_node_in_group("ragdoll")
		if dm and dm.has_method("knock_by_damage"): dm.knock_by_damage()
		return
	downed[key] = DOWN_S
	print("[damage] %s is DOWN — back at the temple in %.0f s" % [key, DOWN_S])
	var peer := int(key.substr(1))
	if Net.online() and Net.is_server and Net.names.has(peer): Net.tell.rpc_id(peer, "You're down! Back to the temple in a moment…")

func _respawn(key: String) -> void:
	hp[key] = max_hp(key); view[key] = max_hp(key); regen_sent[key] = max_hp(key)
	hp_changed.emit(key, max_hp(key), "respawn")
	if Net.online() and Net.is_server: _hp_down.rpc(key, max_hp(key), 0.0, "respawn", 0)
	var peer := int(key.substr(1))
	if Net.online():
		if Net.names.has(peer): Net._order_tp(0, peer, "spawn", "downed")
	elif Net.has_method("_tp_apply") and Net.world: Net._tp_apply(Net.spawn_feet(0), Net.world.SPAWN + Vector3(0, 0, -5), "downed")

## the dummy stood up: full health again (server / offline)
func refill(key: String) -> void:
	if Net.online() and not Net.is_server: return
	hp[key] = max_hp(key); view[key] = max_hp(key); downed.erase(key)
	hp_changed.emit(key, max_hp(key), "refill")
	if Net.online(): _hp_down.rpc(key, max_hp(key), 0.0, "refill", 0)

## a late joiner: everyone's health as it is
func send_to(peer: int) -> void:
	for k in hp: _hp_down.rpc_id(peer, k, float(hp[k]), 0.0, "sync", 0)
	for k in invuln: _invuln_down.rpc_id(peer, k, true)
	for k in nofall: _nofall_down.rpc_id(peer, k, true)

func forget_peer(peer: int) -> void:
	hp.erase(player_key(peer)); view.erase(player_key(peer)); downed.erase(player_key(peer))
	last_hit.erase(player_key(peer)); regen_sent.erase(player_key(peer))
	if invuln.erase(player_key(peer)) and Net.online() and Net.is_server: _invuln_down.rpc(player_key(peer), false)
	if nofall.erase(player_key(peer)) and Net.online() and Net.is_server: _nofall_down.rpc(player_key(peer), false)

# ---------- HEALTH POTION (u7a-ui-1115, Zeke 11-15 22:46: "a real health potion — uncork, drink, heals") ----------
## potion.gd on the drinker's peer measures the sips; the SERVER decides: the flask must exist, be a potion, be within
## POTION_REACH_M of the drinker's head, have budget left (each flask holds POTION_HEAL_FULL HP until it respawns), and
## a player heals at most POTION_RATE_MAX HP/s (the drink rate is ~2.7 HP/s). An EMPTY flask is refilled (breaks.gd respawn:
## home, whole, full, corked) after POTION_REFILL_S. Broken or poured out = no heal (nothing drank it).
const POTION_HEAL_FULL := 20.0
const POTION_RATE_MAX := 6.0
const POTION_REACH_M := 0.9
const POTION_REFILL_S := 45.0
var potion_left := {}           ## server: prop id -> HP left in that flask
var potion_empty_t := {}        ## server: prop id -> _t it ran dry
var _heal_t := {}               ## server: player key -> _t of their last heal
var heals: Array = []           ## (tests) {key, amt, prop, ok/why}

func heal_request(prop_id: String, amount: float) -> void:
	if not Net.online() or Net.is_server: heal_server(_my_id(), prop_id, amount)
	elif Net.get("_accepted"): _heal_up.rpc_id(1, prop_id, amount)

@rpc("any_peer", "reliable")
func _heal_up(prop_id: String, amount: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "hit") or prop_id.length() > 48: return
	heal_server(id, prop_id, amount)

## SERVER (offline: me) → HP actually given
func heal_server(by: int, prop_id: String, amount: float) -> float:
	var key := player_key(by)
	var why := ""
	var p = Props._props.get(prop_id) if Props else null
	if not is_finite(amount) or amount <= 0.0: why = "nothing"
	elif p == null or not is_instance_valid(p) or not p.has_meta("potion"): why = "not a potion"
	elif p.get_meta("broken", false): why = "broken"
	elif downed.has(key): why = "downed"
	else:
		var hd := _target_pos(key)
		if not hd.is_finite() or hd.distance_to((p as Node3D).global_position) > POTION_REACH_M: why = "not at your mouth"
	if why != "":
		heals.append({"key": key, "amt": 0.0, "prop": prop_id, "why": why}); if heals.size() > 20: heals.pop_front()
		return 0.0
	var dt := clampf(_t - float(_heal_t.get(key, _t - 0.5)), 0.0, 1.0)
	var room := maxf(POTION_RATE_MAX * maxf(dt, 0.25), 0.0)
	var left := float(potion_left.get(prop_id, POTION_HEAL_FULL))
	var cur := float(hp.get(key, max_hp(key)))
	var give := minf(minf(amount, room), minf(left, max_hp(key) - cur))
	_heal_t[key] = _t
	potion_left[prop_id] = maxf(0.0, left - minf(amount, room))     # what was drunk is gone even if I was already full
	if float(potion_left[prop_id]) <= 0.0 and not potion_empty_t.has(prop_id): potion_empty_t[prop_id] = _t
	heals.append({"key": key, "amt": snappedf(give, 0.001), "prop": prop_id, "why": "ok"}); if heals.size() > 20: heals.pop_front()
	if give <= 0.0: return 0.0
	var nv := cur + give
	hp[key] = nv; view[key] = nv; regen_sent[key] = nv
	hp_changed.emit(key, nv, "heal")
	if Net.online() and Net.is_server: _hp_down.rpc(key, nv, 0.0, "heal", by)
	return give

## server: empty flasks come back full after POTION_REFILL_S (called from regen_step's tick)
func _potion_refills() -> void:
	for pid in potion_empty_t.keys():
		if _t - float(potion_empty_t[pid]) < POTION_REFILL_S: continue
		var p = Props._props.get(pid) if Props else null
		if p and is_instance_valid(p) and p.has_method("is_picked_up") and p.is_picked_up(): continue   # not out of a hand
		potion_empty_t.erase(pid)
		if Breaks and Breaks.has_method("_respawn"):
			Breaks._respawn(pid)
			if Net.online() and Net.is_server: Breaks._respawn_down.rpc(pid)

## breaks.gd respawn: the flask is full again
func potion_reset(prop_id: String) -> void:
	potion_left.erase(prop_id); potion_empty_t.erase(prop_id)

## the holder popped the cork: every other peer's copy pops too
func potion_uncorked(prop_id: String) -> void:
	if Net.is_server: _cork_down.rpc(prop_id)
	elif Net.get("_accepted"): _cork_up.rpc_id(1, prop_id)

@rpc("any_peer", "reliable")
func _cork_up(prop_id: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action") or prop_id.length() > 48: return
	_cork_apply(prop_id)
	for other in Net.names.keys(): if other != id: _cork_down.rpc_id(other, prop_id)

@rpc("authority", "reliable")
func _cork_down(prop_id: String) -> void:
	if prop_id.length() <= 48: _cork_apply(prop_id)

func _cork_apply(prop_id: String) -> void:
	var p = Props._props.get(prop_id) if Props else null
	var pot = p.get_node_or_null("Potion") if p and is_instance_valid(p) else null
	if pot and pot.get("corked") == true: pot.uncork()

# ---------- INVULNERABILITY cheat (dec6c-1114) ----------
func is_invulnerable(peer := -1) -> bool: return invuln.has(player_key(_my_id() if peer < 0 else peer))

## the menu's toggle: ask the server (offline: decided here)
func set_invulnerable(on: bool) -> void:
	if Net.online() and not Net.is_server: _invuln_up.rpc_id(1, on)
	else: invuln_server(_my_id(), on)

@rpc("any_peer", "reliable")
func _invuln_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action"): return
	invuln_server(id, on)

## SERVER (offline: me): the one place the flag changes. Hosts only online (the HOST_ONLY cheat rule). → true if applied
static func cheat_ok(online: bool, is_admin: bool) -> bool: return not online or is_admin
func invuln_server(id: int, on: bool) -> bool:
	if not cheat_ok(Net.online(), Net.admins.has(id)):
		_refuse("invulnerable: not a host")
		if Net.names.has(id): Net.tell.rpc_id(id, "Only hosts can turn on invulnerability.")
		return false
	var key := player_key(id)
	if on: invuln[key] = true
	else: invuln.erase(key)
	print("[damage] %s invulnerable: %s" % [key, on])
	if Net.online() and Net.is_server: _invuln_down.rpc(key, on)
	return true

@rpc("authority", "reliable")
func _invuln_down(key: String, on: bool) -> void:
	if key.length() > 12 or not key.begins_with("p"): return
	if on: invuln[key] = true
	else: invuln.erase(key)

# ---------- FALL DAMAGE (d7c-small-1115): my own landings (every peer, its own player) + its toggle ----------
func fall_damage_on(peer := -1) -> bool: return not nofall.has(player_key(_my_id() if peer < 0 else peer))

## the menu's toggle (Settings ▸ Powers, beside Invulnerable): ask the server (offline: decided here)
func set_fall_damage(on: bool) -> void:
	if Net.online() and not Net.is_server: _nofall_up.rpc_id(1, on)
	else: nofall_server(_my_id(), on)

@rpc("any_peer", "reliable")
func _nofall_up(on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "action"): return
	nofall_server(id, on)

## SERVER (offline: me): the one place the flag changes. Turning fall damage OFF is a cheat ⇒ hosts only online; turning it
## back ON is always allowed. → true if applied
func nofall_server(id: int, on: bool) -> bool:
	if not on and not cheat_ok(Net.online(), Net.admins.has(id)):
		_refuse("fall damage: not a host")
		if Net.names.has(id): Net.tell.rpc_id(id, "Only hosts can turn fall damage off.")
		return false
	var key := player_key(id)
	if on: nofall.erase(key)
	else: nofall[key] = true
	print("[damage] %s fall damage: %s" % [key, on])
	if Net.online() and Net.is_server: _nofall_down.rpc(key, not on)
	return true

@rpc("authority", "reliable")
func _nofall_down(key: String, off: bool) -> void:
	if key.length() > 12 or not key.begins_with("p"): return
	if off: nofall[key] = true
	else: nofall.erase(key)

## (int7d-1117) the d7c-small client-side tracker (_fall_step / fall_state: a B&S curve claimed by each client) is GONE — 7A's
## SERVER-AUTHORITATIVE fall damage (_fall_tick, the 3 m / 6 m-earth rule Zeke set 11-15 23:4x) is THE fall damage. Kept from
## d7c-small: the on/off toggle above (nofall, hosts only online) and its exemptions (spleef round, landing in water) — _fall_saved.

# ---------- FISTS: my own hands' contacts (every peer, its own player only) ----------
const FIST_R := 0.08            ## m: the hand's contact probe — a stopped hand rests 3–6 cm off what it hit (palm box half-depth,
                                ##   the bot clamp's 6 cm stop), so the probe reaches 2 cm past that
var _hprev := {}                ## side -> Vector3 hand position last tick
var _hhist := {}                ## side -> the last 3 ticks' hand velocities
var _head_prev = null
var _body_vel := Vector3.ZERO
var _touching := {}             ## "side>key" -> true while that hand is on that target

func _fists_step(delta: float) -> void:
	if delta <= 0.0 or Net.world == null: return
	var pl = Net.world.player
	if pl == null or not is_instance_valid(pl) or not pl.has_method("get_pose"): return
	if Net.online() and Net.is_server: return
	var ps: Dictionary = pl.get_pose()
	var head: Vector3 = (ps["head"] as Transform3D).origin
	if _head_prev is Vector3:
		var hv: Vector3 = (head - _head_prev) / delta
		_body_vel = _body_vel.lerp(Vector3(hv.x, 0.0, hv.z), 0.5) if (head - _head_prev).length() < 1.0 else Vector3.ZERO
	_head_prev = head
	var space: PhysicsDirectSpaceState3D = pl.get_world_3d().direct_space_state if pl is Node3D else null
	if space == null: return
	for i in 2:
		var side := "L" if i == 0 else "R"
		var xf = ps.get("left" if i == 0 else "right")
		if not (xf is Transform3D): continue
		var hp3: Vector3 = (xf as Transform3D).origin
		var prev = _hprev.get(side)
		_hprev[side] = hp3
		if not (prev is Vector3) or (hp3 - prev).length() > 1.0: continue          # first tick / teleported
		var v: Vector3 = (hp3 - prev) / delta
		var hist: Array = _hhist.get(side, [])
		hist.append(v); if hist.size() > 3: hist.pop_front()
		_hhist[side] = hist
		var holding: bool = pl.has_method("holding_in") and pl.holding_in(i)
		var q := PhysicsShapeQueryParameters3D.new()
		var sh := SphereShape3D.new(); sh.radius = FIST_R; q.shape = sh
		q.transform = Transform3D(Basis(), hp3); q.collision_mask = Layers.WORLD | Layers.PROPS | Layers.REMOTE_HAND   # (REMOTE_HAND: Iris's eye; hands themselves are skipped)
		q.exclude = _own_rids(pl)
		var now := {}
		var hits_: Array = space.intersect_shape(q, 8)
		for hit in hits_:
			var col = hit.get("collider")
			var key := target_key(col)
			if key == "" or key == player_key(_my_id()): continue
			# per PART (a glancing brush of the dummy's arm must not hide the fist that lands on its chest a tick later)
			var tk := side + ">" + str((col as Object).get_instance_id())
			now[tk] = true
			if _touching.has(tk): continue
			if holding: continue                                                    # a held thing hits for me (impacts.gd)
			# the contact NORMAL off that collider's surface (rest info, the others excluded); its centre only as a fallback
			var q2 := PhysicsShapeQueryParameters3D.new(); q2.shape = sh; q2.transform = q.transform; q2.collision_mask = q.collision_mask
			var ex: Array[RID] = []
			for rid in q.exclude: ex.append(rid)
			for h2 in hits_: if h2.get("rid") != hit.get("rid"): ex.append(h2.get("rid"))
			q2.exclude = ex
			var ri: Dictionary = space.get_rest_info(q2)
			var n: Vector3 = -(ri["normal"] as Vector3) if ri.has("normal") and (ri["normal"] as Vector3).length() > 0.5 else ((col as Node3D).global_position - hp3)
			n = n.normalized() if n.length() > 1e-3 else -(xf as Transform3D).basis.z
			# the CLOSING speed is the one it arrived with: the hand that hit is already stopped (blocked) on this tick, so take the
			# fastest of the last 3 ticks along the contact normal (BONELAB reads the pre-impact relative velocity)
			var v_close := 0.0; var chest := 0.0; var v_in := Vector3.ZERO
			for hv in hist:
				if (hv as Vector3).dot(n) > v_close: v_close = (hv as Vector3).dot(n); chest = ((hv as Vector3) - _body_vel).length(); v_in = hv
			var j := punch_j(v_close)
			var grip: float = float(pl.grip_of(i)) if pl.has_method("grip_of") else 0.0
			var side_dot: float = (xf as Transform3D).basis.x.normalized().dot(n)
			var cls := strike_class(v_close, chest, j, grip, side_dot)
			if cls == "":
				misses.append({"side": side, "v": snappedf(v_close, 0.01), "chest": snappedf(chest, 0.01), "target": key}); if misses.size() > 10: misses.pop_front()
				continue
			var x := j / HAND_KG - 1.0
			var dmg := 0.0; var cap := _strength_upper(pl)
			if cls == "punch" and _cd.accept("fist:" + side + ">" + key, _t, j, PUNCH_CD):
				dmg = punch_damage(j, cap)
			strikes.append({"side": side, "cls": cls, "v": snappedf(v_close, 0.01), "j": snappedf(j, 0.01), "x": snappedf(x, 0.01), "target": key, "dmg": snappedf(dmg, 0.001), "grip": snappedf(grip, 0.01), "cap": snappedf(cap, 0.001)})
			if strikes.size() > 30: strikes.pop_front()
			if cls != "touch":   # (int6a merge, finish6a's note) fists use the ONE haptic palette (Haptic_Hit); IRIS_HITHAPTIC=0 = the old pulse
				if Haptics.hit_on: Haptics.hit(side, clampf(0.08 * x, 0.0, 1.0))
				elif pl.has_method("haptic"): pl.haptic(side, clampf(0.08 * x, 0.0, 1.0), 0.04)
			if key == "dummy": _dummy_contact(col, j, v_in * 0.6)
			if dmg > 0.0: report_hit(key, dmg, "punch", hp3 + n * FIST_R, "fist" + side)   # (9HF-5/7) AT the contact: the bruise + the sound
		for tk in _touching.keys(): if tk.begins_with(side + ">") and not now.has(tk): _touching.erase(tk)
		for tk in now: _touching[tk] = true

func _own_rids(pl) -> Array:
	var out: Array = []
	if pl is CollisionObject3D: out.append(pl.get_rid())
	return out

func _strength_upper(pl) -> float:
	return Strength.profile(pl).strength_upper * Strength.fresh_factor(pl)

## my fist met the dummy: it flinches (stun) + takes the push, where it's simulated (its own _touched covers remote hands)
func _dummy_contact(col, j: float, push: Vector3) -> void:
	var dm = get_tree().get_first_node_in_group("ragdoll")
	if dm and dm.has_method("flinch"): dm.flinch(col, j, push)

# ---------- MELEE 6B: B&S mechanics for medieval weapons (melee6b-1114, scripts/melee.gd) ----------
var blade_hits: Array = []      ## (tests) every B&S hit I judged: {target, part, damager, cls, v, dmg, entered, reaction, src}

## the body-part group of a collider ("head", "torso", "arm", "leg") — the dummy's parts by name, a player = torso
func part_group(o) -> String:
	if o is Node and o.has_meta("ragdoll"): return str(Melee.DUMMY_PART.get(str((o as Node).name).trim_prefix("Dummy_"), "torso"))
	return "torso"

## the weapon's damagers in WORLD space: its pierce.gd points/edges + meta "melee_zones" (blunt head / haft, local
## {type, cls, from, to | at, r}); none of either ⇒ the whole thing is one blunt damager of its meta "melee" class
func melee_damagers(p: Node3D) -> Array:
	var X := p.global_transform
	var out: Array = []
	for c in p.get_children():
		if not c.is_in_group("pierce"): continue
		var ax: Vector3 = (X.basis * c.axis_local).normalized()
		if c.mode == "point":
			out.append({"type": "pierce", "cls": c.cls_key(), "at": X * c.tip_local, "r": 0.04, "axis": ax, "node": c})
		else:
			var mid: Vector3 = X * c.tip_local
			out.append({"type": "slash", "cls": c.cls_key(), "from": mid - ax * c.edge_len * 0.5, "to": mid + ax * c.edge_len * 0.5, "r": 0.035,
				"axis": ax, "out": (X.basis * c.edge_out_local).normalized(), "node": c})
	for z in p.get_meta("melee_zones", []):
		var d: Dictionary = (z as Dictionary).duplicate()
		if d.has("from"): d["from"] = X * (d["from"] as Vector3); d["to"] = X * (d["to"] as Vector3)
		if d.has("at"): d["at"] = X * (d["at"] as Vector3)
		d["type"] = "blunt"
		out.append(d)
	if out.is_empty(): out.append({"type": "blunt", "cls": str(p.get_meta("melee")), "at": p.global_position, "r": 100.0})
	return out

## where on the weapon it met `o`: the damager point nearest the target's centre (Jolt doesn't hand impacts.gd a point)
static func _nearest_on(d: Dictionary, c: Vector3) -> Vector3:
	if d.has("from"):
		var a: Vector3 = d.from; var ab: Vector3 = (d.to as Vector3) - a
		return a + ab * clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return d.at if float(d.get("r", 0.05)) < 50.0 else c

func _bs_hit(p, o, key: String, dv: float, pv: Vector3, hands: int, pw = null) -> void:
	if Engine.get_physics_frames() - int(p.get_meta("bite_frame", -9999)) < MELEE_BITE_FRAMES: return   # pierce.gd has this one
	if Melee.parried(p): _parried_hit(p, key, dv); return              # (melee2) no damage through a parry
	var dm := melee_damagers(p)
	var oc: Vector3 = (o as Node3D).global_position if o is Node3D else p.global_position
	var at: Vector3 = p.global_position; var best := INF
	for d in dm:
		var q := _nearest_on(d, oc)
		if q.distance_to(oc) < best: best = q.distance_to(oc); at = q
	var com: Vector3 = p.global_transform * p.center_of_mass
	var w: Vector3 = pw if pw is Vector3 else p.angular_velocity         # the swing BEFORE the hit (after it, it's already spinning off)
	var vp: Vector3 = (pv if pv != Vector3.ZERO else p.linear_velocity) + w.cross(at - com)
	# the TARGET's velocity BEFORE the hit: impacts.gd reports after the solver, when the dummy's part is already knocked away
	# (a 10 m/s mace read 6.45 against the moving head). The dummy stands still between blows ⇒ 0; others as they are [approx]
	var tv: Vector3 = (o as RigidBody3D).linear_velocity if o is RigidBody3D and not (o as Node).has_meta("ragdoll") else Vector3.ZERO
	var v := vp - tv
	var speed := maxf(v.length(), dv)
	var n: Vector3 = (at - oc); n = n.normalized() if n.length() > 1e-3 else -v.normalized()
	# the REAL surface normal where it met (a box's centre direction is wrong at its edges): a short ray along the swing
	# through the contact, accepted only if it finds that same collider
	if v.length() > 0.5 and o is CollisionObject3D and p is Node3D:
		var dir := v.normalized()
		var rq := PhysicsRayQueryParameters3D.create(at - dir * 0.25, at + dir * 0.25, (o as CollisionObject3D).collision_layer)
		rq.exclude = [p.get_rid()]
		var rh := (p as Node3D).get_world_3d().direct_space_state.intersect_ray(rq)
		if not rh.is_empty() and rh.collider == o: n = (rh.normal as Vector3).normalized(); at = rh.position
	var srt := Melee.sort(dm, at, v, n)
	if int(srt.i) < 0: srt = {"i": -1, "type": "blunt", "cls": str(p.get_meta("melee")), "bad_angle": false}
	var group := part_group(o)
	# a sharp hit on a body I may not pierce (a player): would it have entered? (flesh, same gates as pierce.gd) ⇒ its entry damage
	var entered := false; var deep := false
	if str(srt.type) in ["pierce", "slash"] and not srt.get("bad_angle", false) and int(srt.i) >= 0 and key != "dummy":
		var pn = dm[int(srt.i)].get("node")
		if pn != null:
			var m_eff: float = p.mass + 2.5 * float(hands)
			var vn: float = maxf(v.dot((dm[int(srt.i)].axis if srt.type == "pierce" else dm[int(srt.i)].out) as Vector3), 0.0)
			var row: Array = _Mat.pierce_row(material_of(key))                # (9HF-4) a machine is metal: a blade never enters it
			var E := 0.5 * m_eff * vn * vn
			entered = _Mat.pierceable(material_of(key)) and E > float(row[0]) * float(pn.s_tip) and Melee.pressure_enters(m_eff, vn, pn.area_mm2(), _Mat.entry_mpa(material_of(key)))
			if entered and srt.type == "pierce": deep = (E - float(row[0]) * float(pn.s_tip)) / (float(row[1]) * float(pn.s_tip)) >= Melee.deep_depth(group)
	var dmg := Melee.hit_damage(srt, speed, group, entered, hands == 0)
	if deep: dmg += Melee.entry_damage(str(srt.cls), group)
	var kind := "melee" if str(srt.type) == "blunt" else str(srt.type)
	var react := _push_dummy(o, str(srt.cls), speed, v) if key == "dummy" else ""
	blade_hits.append({"target": key, "part": group, "damager": str(srt.type), "cls": str(srt.cls), "bad_angle": srt.get("bad_angle", false), "v": snappedf(speed, 0.01),
		"dmg": snappedf(dmg, 0.001), "entered": entered, "reaction": react, "src": str(p.prop_id), "via": "contact"})
	if blade_hits.size() > 30: blade_hits.pop_front()
	if dmg <= 0.0: return
	if not _cd.accept("bs:%s>%s:%d" % [str(p.prop_id), key, (o as Object).get_instance_id()], _t, speed, 0.1): return   # B&S hitDelayByCollider 0.1 s
	if str(srt.type) != "blunt" and (entered or material_of(key) == "metal"):   # (9HF-7) a blade INTO flesh (stab / slice), ON metal (clang / scrape)
		var src: Node = dm[int(srt.i)].get("node") if int(srt.i) >= 0 and dm[int(srt.i)].get("node") != null else p
		if BladeSfx.hit(src, material_of(key), "glance" if material_of(key) == "metal" else ("stab" if srt.type == "pierce" else "slice"), speed, 0.0, at, p.mass, BladeSfx.holding_sides(p)) != "":
			Impacts.hush(str(p.prop_id), 0.15)                                   # its bounces stay quiet under it
	report_hit(key, dmg, kind, at, str(p.prop_id))

## pierce.gd: blade `p` BIT into `col` (the dummy) — impact (+ a slash's entry, it fires on entry) and the push
func on_blade(p, col, cls_key: String, type: String, speed: float, group: String, entered: bool, thrown: bool, at: Vector3, drive: Vector3) -> void:
	var key := target_key(col)
	if key == "" or not is_instance_valid(p): return
	if Melee.parried(p): _parried_hit(p, key, speed); return
	var srt := {"type": type, "cls": cls_key, "bad_angle": false}
	var dmg := Melee.hit_damage(srt, speed, group, entered, thrown)
	var react := _push_dummy(col, cls_key, speed, drive * speed) if key == "dummy" else ""
	blade_hits.append({"target": key, "part": group, "damager": type, "cls": cls_key, "bad_angle": false, "v": snappedf(speed, 0.01), "dmg": snappedf(dmg, 0.001),
		"entered": entered, "reaction": react, "src": str(p.prop_id), "via": "bite"})
	if blade_hits.size() > 30: blade_hits.pop_front()
	report_hit(key, dmg, type, at, str(p.prop_id) + "#" + type)

## pierce.gd: the point passed the part's DEEP depth — B&S's one-shot deep-entry damage
func on_blade_deep(p, col, cls_key: String, key: String, group: String, at: Vector3) -> void:
	if not is_instance_valid(p): return
	var dmg := Melee.entry_damage(cls_key, group)
	blade_hits.append({"target": key, "part": group, "damager": "pierce", "cls": cls_key, "bad_angle": false, "v": 0.0, "dmg": snappedf(dmg, 0.001),
		"entered": true, "reaction": "", "src": str(p.prop_id), "via": "deep"})
	if blade_hits.size() > 30: blade_hits.pop_front()
	report_hit(key, dmg, "pierce", at, str(p.prop_id) + "#deep")

## the B&S push on the dummy: level from the speed (the class's table) → reaction (ragdoll.gd melee_push)
func _push_dummy(part, cls_key: String, speed: float, v: Vector3) -> String:
	if not (part is RigidBody3D): return ""
	var dm = (part as Node).get_parent()                       # the dummy this part belongs to (there may be more than one)
	if dm == null or not dm.has_method("melee_push"): return ""
	return dm.melee_push(part, Melee.push_table(cls_key), speed, v.normalized() if v.length() > 1e-3 else Vector3.ZERO)

# ---------- melee2-1114: DISMEMBERMENT + CLASH / PARRY ----------
## pierce.gd: blade `p` took the dummy's `part` off (ragdoll.gd sever) — B&S sliceForceKill: the dummy dies (its full health,
## kind slash). The dummy only: avatars are never sliced (pierce.gd never bites an avatar).
var slice_hits := 0             ## (tests)
func on_slice(p, col, cls_key: String, part: String, speed: float, at: Vector3, thrown: bool) -> void:
	var key := target_key(col)
	if key != "dummy" or not is_instance_valid(p): return
	slice_hits += 1
	var dmg := max_hp(key)
	blade_hits.append({"target": key, "part": part, "damager": "slash", "cls": cls_key, "bad_angle": false, "v": snappedf(speed, 0.01), "dmg": snappedf(dmg, 0.001),
		"entered": true, "reaction": "sliced", "src": str(p.prop_id), "via": "slice", "thrown": thrown})
	if blade_hits.size() > 30: blade_hits.pop_front()
	report_hit(key, dmg, "slash", at, str(p.prop_id) + "#slice")

## a parried weapon met a body: logged, no damage (B&S: the parry stopped it)
var parried_hits := 0           ## (tests)
func _parried_hit(p, key: String, v: float) -> void:
	parried_hits += 1
	blade_hits.append({"target": key, "part": "", "damager": "parried", "cls": "", "bad_angle": false, "v": snappedf(v, 0.01), "dmg": 0.0,
		"entered": false, "reaction": "", "src": str(p.prop_id), "via": "parried"})
	if blade_hits.size() > 30: blade_hits.pop_front()

## what parries a medieval weapon: another medieval weapon, or a shield
static func _is_parry_body(o) -> bool:
	if o == null or not (o is RigidBody3D) or not is_instance_valid(o): return false
	return (o as Node).has_meta("melee") or str((o as Node).get_meta("blunt", "")) == "shield"

## CLASH (B&S §7.5 — the parry itself is physics: two held bodies colliding, the capped hold joints decide who wins). Over
## Melee.CLASH_V of relative speed: a metal clang (blade_sfx, relayed to everyone) + a spark + a jolt in the holding hands,
## and BOTH weapons are parried for Melee.PARRY_S — nothing they touch in that moment is hurt, and they can't bite.
var clashes: Array = []         ## (tests) {a, b, v, at, parried}
var clash_n := 0
func _clash(p, o, pv: Vector3, pw) -> void:
	var w: Vector3 = pw if pw is Vector3 else p.angular_velocity
	var ov: Vector3 = Impacts._prev_v.get(o.prop_id, o.linear_velocity) if "prop_id" in o else (o as RigidBody3D).linear_velocity
	var oc: Vector3 = (o as Node3D).global_position
	var at: Vector3 = p.global_position; var best := INF
	for d in melee_damagers(p):
		var q := _nearest_on(d, oc)
		if q.distance_to(oc) < best: best = q.distance_to(oc); at = q
	var com: Vector3 = p.global_transform * p.center_of_mass
	var vrel: float = (((pv if pv != Vector3.ZERO else p.linear_velocity) + w.cross(at - com)) - ov).length()
	_clash_apply(p, o, vrel, at)

## pierce.gd: a blade's point/edge GLANCED off a weapon/shield (steel can't be entered — and its deflection hushes impacts.gd,
## so the clash is called from there): v = the tip's velocity before the contact
func clash_from_tip(p, o, v: Vector3, at: Vector3) -> void:
	if not is_instance_valid(p) or not _is_parry_body(o): return
	var ov: Vector3 = Impacts._prev_v.get(o.prop_id, o.linear_velocity) if "prop_id" in o else (o as RigidBody3D).linear_velocity
	_clash_apply(p, o, (v - ov).length(), at)

func _clash_apply(p, o, vrel: float, at: Vector3) -> void:
	if not Melee.is_clash(vrel): return
	if Time.get_ticks_msec() < int(p.get_meta("clash_until", 0)): return       # one clash per meeting (the solver bounces a few ticks)
	p.set_meta("clash_until", Time.get_ticks_msec() + 120); o.set_meta("clash_until", Time.get_ticks_msec() + 120)
	Melee.mark_parried(p); Melee.mark_parried(o)
	clash_n += 1
	clashes.append({"a": str(p.prop_id), "b": str(o.prop_id) if "prop_id" in o else str(o.name), "v": snappedf(vrel, 0.01), "at": [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]})
	if clashes.size() > 20: clashes.pop_front()
	var src: Node = p
	for c in p.get_children(): if c.is_in_group("pierce"): src = c; break
	BladeSfx.hit(src, "metal", "glance", vrel, 0.0, at, p.mass, BladeSfx.holding_sides(p))
	for side in BladeSfx.holding_sides(o): Haptics.pulse(side, 0.9, 0.06, 0.0)
	Impacts.hush(str(p.prop_id), 0.15)
	if "prop_id" in o: Impacts.hush(str(o.prop_id), 0.15)
	_spark(at, vrel)

## a short burst of hot sparks where steel met steel (local; the sound is what everyone hears)
func _spark(at: Vector3, v: float) -> void:
	var root: Node = get_tree().current_scene if get_tree().current_scene is Node3D else get_tree().root
	if root == null: return
	var sp := CPUParticles3D.new(); sp.name = "ClashSpark"
	sp.one_shot = true; sp.emitting = false; sp.amount = clampi(int(8 + v * 2.0), 8, 40); sp.lifetime = 0.25; sp.explosiveness = 1.0
	sp.direction = Vector3.UP; sp.spread = 180.0; sp.initial_velocity_min = 1.5; sp.initial_velocity_max = 2.0 + v * 0.4
	sp.gravity = Vector3(0, -9.8, 0); sp.scale_amount_min = 0.004; sp.scale_amount_max = 0.008
	var qm := QuadMesh.new(); qm.size = Vector2(1, 1)
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(1.0, 0.75, 0.3)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; m.emission_enabled = true; m.emission = Color(1.0, 0.6, 0.2); m.emission_energy_multiplier = 4.0
	qm.material = m; sp.mesh = qm
	root.add_child(sp); sp.global_position = at; sp.emitting = true
	get_tree().create_timer(0.6, true, true).timeout.connect(func(): if is_instance_valid(sp): sp.queue_free())

# ================================================================ (7A e7a-earth-1115, list: 7A) FALL DAMAGE
## Zeke 11-15 23:4x: "normal players take fall damage only from drops > 3 m; players with the EARTH power selected only from > 6 m
## (double)". None existed (verified: no fall code anywhere in scripts/). SERVER-AUTHORITATIVE like every other hit: the server
## watches each player's HEAD in the pose stream it already keeps (offline: my own head), never a client's word (client_kind_refusal).
## A LANDING = the head was falling ≥ the threshold speed and the next sample has (nearly) stopped; the drop = the highest head since
## it last stood still − the head now. Both must pass: drop ≥ FALL_SAFE_M (3 m; earth 6 m) AND the impact speed ≥ the free-fall speed
## of that drop (√(2 g h): 7.67 m/s; earth 10.85 m/s) — so a slow descent (climbing down, a web, a ridden rock, flight) never hurts,
## and a single noisy sample can't. THE CURVE (fair, linear, said out loud): dmg = FALL_K × (v_impact − v_safe), FALL_K = 1.2 HP per
## m/s over. Normal: 5 m ≈ 2.7 HP, 10 m ≈ 7.6, 20 m ≈ 14.6, ~30 m ≈ 20 (a kill at MAX_HP 20). Earth: 8 m ≈ 2.0, 10 m ≈ 3.8, 20 m ≈ 10.8.
## The earth JUMP launch (+1 m over the 2.87 m jump ⇒ ~3.9 m apex) lands under earth's 6 m: never hurts on flat ground (unit G).
## Teleports / respawns (> 30 m/s between samples) and stream gaps (> 0.3 s) reset the track. [inf: not handled yet — landing in
## WATER still counts as a stop; a seated car ride's head is in the car frame — FALL_EXEMPT hook below for both]
const FALL_SAFE_M := 3.0
const FALL_SAFE_EARTH_M := 6.0
const FALL_K := 1.2
const FALL_STOP_V := 1.5          ## the landing sample: falling slower than this = stopped
const FALL_GAP_S := 0.3
const FALL_TELEPORT_V := 30.0
const FALL_G := 9.81
var falls := {}                    ## SERVER: id -> the track (fall_step's state)
var fall_log: Array = []           ## tests: {id, drop, v, dmg, earth}
var fall_exempt := {}              ## id -> true: never takes fall damage (tests; a future water / car check)

static func fall_safe_v(earth: bool) -> float: return sqrt(2.0 * FALL_G * (FALL_SAFE_EARTH_M if earth else FALL_SAFE_M))
## the damage of a landing at v_impact (m/s, positive down) after a drop of drop_m — 0 under either threshold
static func fall_damage(v_impact: float, drop_m: float, earth: bool) -> float:
	if drop_m < (FALL_SAFE_EARTH_M if earth else FALL_SAFE_M): return 0.0
	var over := v_impact - fall_safe_v(earth)
	return clampf(FALL_K * over, 0.0, MAX_HP) if over > 0.0 else 0.0

## one head sample (y at time t) for one player's track st (a Dictionary kept by the caller) → {} or a landing {drop, v, dmg}
## on_ice (7A sk2): the player's OWN skate trail is under them this sample (ice_skate.on_own_trail) ⇒ the track RE-ANCHORS (top =
## here, speed 0): a dive the ice carried you down is never a "fall", and the first landing after leaving the ice (a deliberate
## skate-off mid-air) counts only the REAL drop from where you left it. Tentacle-swing releases never set it (they still hurt).
static func fall_step(st: Dictionary, y: float, t: float, earth: bool, on_ice := false) -> Dictionary:
	if on_ice and is_finite(y):
		st.t = t; st.y = y; st.top = y; st.v = 0.0; st.v2 = 0.0; return {}
	if not st.has("t") or t - float(st.t) > FALL_GAP_S or not is_finite(y):
		st.t = t; st.y = y; st.top = y; st.v = 0.0; st.v2 = 0.0; return {}
	var dt := t - float(st.t)
	# (tf7b-1116) a NEW sample = a new STAMP, never "a new height": clients send the pose at SEND_HZ whether it changed or not, so a
	# head that LANDS and stays still sends the same y with new stamps — that v = 0 sample IS the landing. The old `y == st.y` skip
	# dropped it, so a still head (desktop player, bot, a VR head held still) never landed: no fall damage at all (fall_damage_unit F3a/F4).
	if dt <= 1e-4: return {}                                             # the same stamp = no new sample (the server ticks faster than SEND_HZ)
	var v := (y - float(st.y)) / dt
	st.t = t; st.y = y
	if absf(v) > FALL_TELEPORT_V: st.top = y; st.v = 0.0; st.v2 = 0.0; return {}   # a teleport / respawn, not a fall
	var prev := float(st.v); var prev2 := float(st.get("v2", 0.0)); st.v2 = prev; st.v = v
	var out := {}
	if prev < -FALL_STOP_V and v > -FALL_STOP_V:                         # the fall just stopped: a landing
		var drop := float(st.top) - y
		# (tf7b-1116) the IMPACT speed = the faster of the last TWO falling intervals: the floor usually lands MID-interval, so the
		# last one averages free fall with standing (a 5 m fall read 2.85 m/s for its ~9.9 — no damage). Two samples (≤ 2/SEND_HZ)
		# is too short for a real brake (a web, flight) to be overcharged.
		var vi := maxf(-prev, -prev2)
		var dmg := fall_damage(vi, drop, earth)
		out = {"drop": drop, "v": vi, "dmg": dmg}
		st.top = y
	elif v >= -FALL_STOP_V:                                              # rising / standing: the top follows the head up …
		st.top = y if absf(v) < FALL_STOP_V else maxf(float(st.top), y)  # … and a stand-still re-anchors it
	return out

func _fall_tick() -> void:
	var heads := {}
	var stamps := {}                    ## (tf7b-1116) id -> the SAMPLE's time (a remote's sender stamp); missing = now (a live read)
	if Net.online():
		for id in Net.names:
			var h: Vector3 = Net._remote_head(id)
			if h.is_finite(): heads[int(id)] = h; stamps[int(id)] = Net._remote_head_t(id)
	elif Net.world and Net.world.player and Net.world.player.has_method("get_pose"):
		heads[_my_id()] = (Net.world.player.get_pose()["head"] as Transform3D).origin
	for id in test_fall_heads: heads[int(id)] = test_fall_heads[id]; stamps.erase(int(id))
	# (tf7b-1116) a live read (my own head offline, a test head) is stamped with the PHYSICS clock (_t, += delta per tick), not the
	# wall clock: ms resolution + headless frames bunched read an 8.85 m fall as 18.3 m/s (√(2gh) = 13.2) in waterpow SK24
	var now := _t
	for id in heads:
		if not falls.has(id): falls[id] = {}
		var earth := false
		if Net.powers != null:
			earth = (Net.powers.power_of(id) if Net.online() else Net.powers.mine()) == "earth"
		# (7A sk2) skating NEVER takes fall damage while the trail is under you: the server's own sections, never a client's word
		var on_ice := false
		if Net.powers != null and Net.powers.get("skate") != null and Net.powers.skate.has_method("on_own_trail"):
			var skid: int = int(id) if Net.online() or int(id) != _my_id() else Net.powers.my_key()   # offline: damage's me = 1, the trail's = 0
			on_ice = Net.powers.skate.on_own_trail(skid, heads[id])
		if test_fall_on_ice.has(id): on_ice = bool(test_fall_on_ice[id])
		var l := fall_step(falls[id], (heads[id] as Vector3).y, float(stamps.get(id, now)), earth, on_ice)
		if l.is_empty() or float(l.dmg) <= 0.0 or fall_exempt.has(id): continue
		if nofall.has(player_key(int(id))) or _fall_saved(int(id), heads[id]): continue   # (int7d-1117, d7c-small) toggle off / spleef / water
		if not _fall_ground(heads[id]): continue       # (9HF-11) the fall stopped in mid-air (a web went taut, flight): not an impact
		fall_log.append({"id": id, "drop": snappedf(float(l.drop), 0.01), "v": snappedf(float(l.v), 0.01), "dmg": snappedf(float(l.dmg), 0.01), "earth": earth})
		if fall_log.size() > 32: fall_log.pop_front()
		print("[damage] FALL %d: %.1f m at %.1f m/s%s ⇒ %.1f HP" % [id, l.drop, l.v, " (earth)" if earth else "", l.dmg])
		apply_server(int(id), player_key(int(id)), float(l.dmg), "fall", heads[id], "fall")
	for id in falls.keys(): if not heads.has(id): falls.erase(id)
## (9HF-11, Zeke VR 11-28 23:00 "fall damage at the BOTTOM of a web swing — my feet never touched the ground") a landing hurts only
## where there IS something under the head to land on (world, props, rocks, cars — never a player capsule): a web snapping taut or a
## flight brake stops the fall just as hard, in mid-air. FALL_GROUND_M = a standing head (≤ 1.9 m) + slack.
const FALL_GROUND_M := 2.5
func _fall_ground(head: Vector3) -> bool:
	var w = Net.world
	if w == null or not (w is Node3D) or not (w as Node3D).is_inside_tree(): return true          # no world to ask (pure tests): as before
	var m := Layers.WORLD | Layers.PROPS | Layers.EARTH_ROCK | Layers.SKY_CAR | Layers.BODY_BLOCK | Layers.PROP_SOLID
	return not Layers.world_ray((w as Node3D).get_world_3d().direct_space_state, head, head + Vector3.DOWN * FALL_GROUND_M, m).is_empty()
var test_fall_heads := {}          ## tests: id -> head position (driven by the test each tick)
var test_fall_on_ice := {}         ## tests: id -> true/false instead of the skate trail query (7A sk2)

## (int7d-1117, from d7c-small-1115) a landing that never hurts: a SPLEEF contestant during a round (falling is that game; the
## pit is foam) or a head landing in the river (swim.gd's water: at most 2.5 m over the surface). Server-side, from the head.
func _fall_saved(id: int, head: Vector3) -> bool:
	var sp = Net.get("spleef")
	if sp != null and is_instance_valid(sp) and sp.get("joined") != null and sp.get("phase") in ["countdown", "play"]:
		var me_id: int = id if Net.online() else (sp.me() if sp.has_method("me") else id)
		if me_id in sp.joined: return true
	var w: Dictionary = FallDamage.water_here(head)
	return not w.is_empty() and head.y < float(w.get("surf", -INF)) + 2.5
