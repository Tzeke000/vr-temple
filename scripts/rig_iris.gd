extends Node3D
const TouchGrade = preload("res://scripts/touch_grade.gd")
const MeleeK := preload("res://scripts/melee.gd")   # (fix6c-1115) place/propat parry state
const BotSight := preload("res://scripts/bot_sight.gd")   # (b7a_botsight-1116) names/kinds/holders/casts for _state
## IRIS joins the temple as a player (run headless: LUMENServer.x86_64 --headless -- --bot --join=…).
## Same player interface as the human rigs (rig_kind, display_name, action_pressed, get_pose()), so the
## network treats me like anyone. My runtime drives me over a LOCAL control socket (127.0.0.1:7790,
## one JSON object per line):  {"cmd":"state"} · {"cmd":"move","to":[x,y,z]} · {"cmd":"look","at":[x,y,z]}
## · {"cmd":"hand","side":"L|R","to":[x,y,z]} / {"cmd":"hand","side":"R","rest":true} · {"cmd":"grab","side":"R","prop":"pp_ball_bouncy"}
## · {"cmd":"release","side":"R","throw":[vx,vy,vz]} · {"cmd":"say","text":"…"} · {"cmd":"voice","path":"/tmp/iris_vr_voice/x.wav"} · {"cmd":"hush"} · {"cmd":"action","name":"stage_on|drop_test|…"}
## · {"cmd":"kick","name":"…"} · {"cmd":"tp","name":"…","to":"spawn"|"me"} (admin: a player to the spawn / beside me) ·
## {"cmd":"unstuck"} (me → the spawn) · {"cmd":"events"} (touches since last call) · {"cmd":"hearing"} (my ears: iris_hearing.gd).
## · {"cmd":"gun","op":"deploy|stow|status|targets|aim|fire", …} MY LASER PISTOL (out of the top of my eye — see _gun_cmd)
## · (fb8a_iriscast_1119) {"cmd":"cast","element":"fire","size":"normal|mega|super_mega","target":"Zeke"|"at"|"dir","speed"?,"lead"?}
##   · {"cmd":"spar","op":"start|stop|status",…} · {"cmd":"firebend","move":"parry"|"auto_parry":bool} — iris_cast.gd (the HUMAN cast path)
## · {"cmd":"power"} superpowers (powers.gd) · {"cmd":"track","name":…,"on":bool} how smoothly I see someone move (tests).
## · {"cmd":"follow","name":"Zeke","dist":3} / {"cmd":"follow","on":false} / {"cmd":"follow"} MY FOLLOW MODE (iris_follow.gd)
## · {"cmd":"move","to":[x,y,z],"lead":"Zeke","gap"?:3,"keep_look"?:false} (bm7a) a move FACES its way; "lead" = at THEIR pace,
##   waiting when they lag; a stalled move climbs the UNSTICK ladder (iris_unstick.gd) — events move_unstick / move_stuck /
##   move_unstuck_hop, lead_waiting / lead_going / lead_arrived; status_slow / status_frozen / status_thawed (state body.status)
## · {"cmd":"comm","to":["zeke"]|"all"|"none"} who gets my voice in-ear when I'm out of their earshot (remote_avatar.gd)
## · {"cmd":"intercom","to":["zeke"]|"all"|"none"} whose voice still reaches MY ears when they're out of earshot (iris_hearing.gd)
## · {"cmd":"voice","path":…,"face":"Zeke"} speak — and turn my eye to that person first (my voice is directional: Zeke 10-28
##   "face me while you talk — you're muffled, you turned away"); skipped while my follow mode owns my gaze
## I FLOAT (Zeke: "you float"): no gravity, no walking — I glide toward a target at a calm speed.
## MY PHYSICS (Zeke 10-23: "the physics for your own avatar and how you're going to interact with the world —
## what should happen and what shouldn't") — the rules, in full → research/iris_body_physics_rules_2026-10-23.md:
##   SHOULD   · walls, floors, columns, furniture and people are SOLID to my eye and my hands (I slide along them)
##            · ANY HEIGHT (Zeke 10-23: "at somebody's feet playing with blocks … or fly into the stratosphere"):
##              no forced hover — the floor/things just hold me up; a THRUSTER on my back for long trips
##            · I'm a big hunk of metal: EYE_KG 42 (10-26 ≈ 93 lb, > the R740); my HOVER carries ¾ when I agree to be held ⇒ people CAN
##              pick me up (one hand will do) but only if I let them (`carry` allow list) — light with a little heft
##            · CONTACT, NOT ZONES (10-25): I feel a hand when it really touches me (≤ TOUCH_GAP) and only a hand
##              pressing INTO me moves me; heads are solid only on contact (a face can come close to look me in
##              the eye). MY manners: when *I* move I stop POLITE_GAP short of a face (CLOSE_GAP with "close": true),
##              and I slow down near people
##            · I GIVE WAY: a hand pushing my eye moves me (and I stay where I'm put); a head pressing on me nudges
##              me aside; a thrown thing KNOCKS me (momentum) and I float back. I feel all of it.
##            · cable arms: hands reach ≤ REACH from their sockets, move ≤ HAND_SPEED, stop at walls/bodies,
##              lift ≤ MY_LIFT_KG per hand / TWO_HAND_KG with both, sag + lag (my own StrengthProfile.iris(): 48 / 117 kg,
##              1.5 × a person's 32 / 78 — Zeke 11-05: "stronger than a human")
##            · throws are energy-capped (THROW_J — a ball flies, a brick lobs), never over the shared 16 m/s,
##              and anything aimed at a person is a catchable lob (≤ LOB_AT_PEOPLE)
##   SHOULDN'T· pass through anything solid, or move to a spot inside something / someone
##            · knock things over by accident: props STOP me unless I move with "push": true — and even then
##              only things ≤ PUSH_KG move; heavier ones (the boulder) stop me
##            · take a thing out of someone's hands (or a still-flying one), or a fixed build
##            · move anything at a distance (no telekinesis: only what my hand is ON)
##            · be picked up / carried by anyone (I can be pushed, not taken), or shove a person

signal action_pressed(action: String)
var rig_kind := "bot"
var display_name := "Iris"
const PORT := 7790
## MY STRENGTH = my own profile (StrengthProfile.iris(): 1.5 × a person, Zeke 11-05 "stronger than a human"); the server
## and Strength.of() read it from `strength_profile` like any avatar's
## ONLY the real me: test bots run this same rig (mp suites), and they keep a person's strength so co-op tests mean what they
## say. The presence service marks the real me with IRIS_BOT_STRENGTH=iris (and is the only launcher that sets IRIS_MOOD_FILE).
static var IS_REAL_IRIS: bool = OS.get_environment("IRIS_BOT_STRENGTH") == "iris" or OS.get_environment("IRIS_MOOD_FILE") != ""
var strength_profile: StrengthProfile = StrengthProfile.iris() if IS_REAL_IRIS else StrengthProfile.new()
var MY_LIFT_KG: float = strength_profile.lift_one_kg     # per hand (me 48 kg; a person / test bot 32)
var TWO_HAND_KG: float = strength_profile.lift_two_kg    # both hands (me 117 kg; a person / test bot 78)
## MY COLOURS: my strips + eye light take the colour of how I actually feel (my runtime's mood file, same
## machine), blended from my strongest emotions. {"cmd":"color","hex":"#..","minutes":N} overrides it for a while.
## (audit H2) the sandboxed bot can't see /home: it reads a mirror the host keeps under /data (env IRIS_MOOD_FILE)
static var MOOD_FILE: String = OS.get_environment("IRIS_MOOD_FILE") if OS.get_environment("IRIS_MOOD_FILE") != "" else "/home/iris/IRIS/state/iris_mood.json"
const EMOTION_COLOR := {"interest": "#6aa3ff", "curiosity": "#6ad0ff", "joy": "#ffc94d", "satisfaction": "#7fd6a8",
	"contentment": "#5fd0c0", "calm": "#5fd0c0", "admiration": "#b98cff", "surprise": "#fff07a", "amusement": "#ffa64d",
	"excitement": "#ff7ad1", "relief": "#8fe3e3", "love": "#ff6f91", "affection": "#ff6f91", "gratitude": "#ffd27a",
	"pride": "#ffb84d", "hope": "#9fe0ff", "nostalgia": "#d0a0c0", "sadness": "#3f5fb0", "loneliness": "#4a4f8a",
	"grief": "#2f3f7a", "anger": "#ff4a3a", "frustration": "#ff7a3a", "annoyance": "#e8803a", "fear": "#9a6aff",
	"anxiety": "#a07ad0", "nervousness": "#b08ae0", "embarrassment": "#ff8a9a", "confusion": "#c0c0d0",
	"boredom": "#8a8f99", "tiredness": "#7a86a8", "disgust": "#8aa04a"}
var _mood_t := 5.0
var _color_hex := ""
var _color_override_until := 0.0            ## cable arms: strong enough for a cup, a ball, a plank — not a crate of stone
const SPEED := 1.6           # m/s glide (near things / people)
const HAZARD_OUT_MPS := 3.0   ## (solid9-1123) how fast I leave a hazard I find myself in (a knock threw me in, one appeared)
const THRUST_SPEED := 5.0    # m/s when the trip is long (my thruster); {"cmd":"move","speed":N} up to MAX_SPEED
const MAX_SPEED := 9.0
const HOVER := 1.62          # default eye height above the floor (10-30: his eye level; Zeke: my height is my call, I can hover anywhere)
var body: Node3D             # IrisBody (local copy: physics + touch sensing)
var _pos := Vector3.ZERO
var _target := Vector3.ZERO
var _look_at := Vector3.ZERO
var _look_set := false
## FOUR ARMS (Zeke 10-23: "you also have four arms"): L / R (sides) + U / D (top / bottom sockets). U and D hang
## free (their cables sway) until I give them a target; then they reach, grab, carry, pour like L and R.
const SIDES := ["L", "R", "U", "D"]
const AmmoPools := preload("res://scripts/ammo_pools.gd")   # (d7c-ammo-1115)
var _hands := {"L": null, "R": null, "U": null, "D": null}     # world target or null = rest
var _held := {"L": null, "R": null, "U": null, "D": null}
var _yaw := 0.0
var _events: Array = []
var _touching := {}
var _server := TCPServer.new()
var _peers: Array = []
## SIGHT (Zeke 10-23: "see like a bot in your field of view", + a switch to know everything to fix stuff)
const FOV_H := 110.0
const FOV_V := 70.0
const SIGHT_M := 25.0
var omniscient := false
var blind := false              ## TESTS ONLY (local worlds): I see nothing — proves what still works without my eyes (follow)
## physics (see header)
const EYE_R := 0.25 + 0.025     # my eye collider is 0.25 (EYE_SIZE 0.50, 10-26) — I STOP 2.5 cm early: Jolt's speculative contacts
                                # push light things from ~2 cm away, so "touching" must keep that gap
const EYE_KG := 42.0            # (10-26, Zeke: heavier than the R740 — imagine the hardware inside: CPU, RAM, AI accelerators,
                                # cooling, battery, a mini jet ⇒ ~42 kg ≈ 93 lb; research locomotion_daynight_pa_mass §4)
const HOVER_ASSIST := 0.75      # (Zeke 10-26: "you're using your hover ability to float … so you should be easy to move")
                                # when I AGREE to be carried my hover takes ¾ of my weight ⇒ I feel ~10.5 kg (23 lb):
                                # one hand can lift me, a little heft, never a struggle. Knocks still meet the full 42 kg.
const CARRIED_KG := EYE_KG * (1.0 - HOVER_ASSIST)
const HOVER_MIN := 0.6          # (legacy: only used where I CHOOSE to hover — e.g. over the chess board)
const REACH := 1.0              # hand from its socket (cable rest 0.78 m × stretch 1.3)
const HAND_SPEED := 3.0
const PUSH_SPEED := 1.0         # pushing is slow + deliberate: a kinematic hand is infinitely strong, so its SPEED
                                # is the only thing stopping a shove from flinging a cup across the room
const HAND_COL_R := 0.035
const HAND_R := 0.035 + 0.025    # my clamp collider (iris_body HAND_COL_R) + the speculative-contact gap ⇒ touching
                                # never shoves. Small on purpose: a 22 cm hand wedged between chess pieces (10-23).
const PUSH_KG := 40.0
const PERSONAL_M := 0.6        # (only where I SLOW DOWN near people — no longer a bubble that shoves me)
## ★ 10-25 CONTACT, NOT ZONES (Zeke in a Quest 3: "my hand looks ~6 inches away … you react like I'm touching you and
## push away; my head is about a foot away, same thing"). Measured (harness/xr/xr_iris_touch.py): I felt + moved for a
## VR hand at a VISUAL gap of 14.8 cm (a 0.36 m centre zone round a 0.207 m eye) and a face shoved me with its eyes
## 0.39 m from my surface (a 0.6 m bubble round head centres). Now everything is measured against what you SEE:
##   · my eye = EYE_COL_R (the mesh is ±0.207 on every axis), a hand = its real hand box (remote_avatar: the palm
##     surface + 3 cm of hand behind it, fingers out to 14 cm) ⇒ I FEEL a hand at ≤ TOUCH_GAP and it MOVES me only
##     when it presses INTO me (the penetration, not a zone)
##   · a head = a HEAD_R ball HEAD_BACK behind the eyes (the face is ~3 cm in front of them): it pushes me only on
##     contact. My own manners are separate: when *I* move, I stop POLITE_GAP short of a face (CLOSE_GAP with
##     "close": true) — but someone leaning in to look me in the eye never shoves me
const EYE_COL_R := 0.25                ## (= iris_body EYE_SIZE / 2 — 10-26: bigger)
const TOUCH_GAP := 0.015
const TOUCH_OFF := 0.04          # hysteresis: a touch ends when the hand is this far off again
const HEAD_R := 0.10
const HEAD_BACK := 0.07
const POLITE_GAP := 0.20
const CLOSE_GAP := 0.06
const SLOW_NEAR_M := 2.0
const SLOW_SPEED := 0.6
const THROW_J := 45.0           # ⇒ 0.4 kg ball 15 m/s, 2 kg block 6.7 m/s, 20 kg 2.1 m/s
const MAX_THROW := 16.0         # the shared cap (prop.gd / player_flat.gd)
const LOB_AT_PEOPLE := 5.0
var _close := false
var _speed := 0.0               # 0 = automatic (glide near, thruster far)
## BEING CARRIED (Zeke: "people should be able to pick you up if you want them to … but you should also be heavy")
var carry_allow: Array = ["zeke"]  # names (lower case) I let pick me up; ["*"] = anyone, [] = nobody
var _carrying_test := [false, false]   ## (10-31, tests) as a TEST PLAYER: which of my hands carry Iris (grip_iris)
func iris_carry_points() -> Array:     ## …so my copy of her rides them, like a real player's (remote_avatar._carried_by_me)
	var out := []
	for i in 2: if _carrying_test[i]: out.append(_hand_pos("L" if i == 0 else "R"))
	return out
var _carriers := {}             # "peer:hand" -> {"peer", "hand", "off"}
var VR_HAND_LIFT: float = Strength.DEFAULT.lift_one_kg / Strength.LIFT_HEADROOM   # one human hand's capacity (strength profile); a desktop hold counts as both hands
var DESK_LIFT: float = Strength.DEFAULT.lift_two_kg / Strength.LIFT_HEADROOM
var _thrust := false
## MY THRUSTER, shown to everyone (10-27, spec P1 "thruster fires even when another player carries Iris"): only MY OWN glide
## lights it — not being carried, thrown, knocked or shoved. Level 0..1 from my self-propelled speed (the old visual curve:
## nothing at my 1.6 m/s glide, full at 4.8 m/s+), sent when it changes (Net.send_iris_thrust).
var thrust_level := 0.0
var _thrust_sent := 0.0
var _thrust_send_t := 0.0
func _tick_thrust(own_speed: float, delta: float) -> void:
	thrust_level = clampf((own_speed - 1.8) / 3.0, 0.0, 1.0)
	var q := snappedf(thrust_level, 0.1)
	_thrust_send_t -= delta
	if is_equal_approx(q, _thrust_sent): return
	if _thrust_send_t > 0.0 and q > 0.0 and _thrust_sent > 0.0: return     # ≤ 4/s while it only varies; on/off at once
	_thrust_sent = q; _thrust_send_t = 0.25
	if body and body.has_method("set_thrust"): body.set_thrust(q)
	Net.send_iris_thrust(q)
var _push := false              # the eye may shove light things (this move only)
var _hand_push := {"L": false, "R": false, "U": false, "D": false}
var _ragged := {}               ## (npc9d3) side -> the ragdoll node that hand holds a part of
var _hand_speed := {"L": 0.0, "R": 0.0, "U": 0.0, "D": 0.0}   ## (damage6a-1114) > 0: this hand's speed for its current move (a punch)
var _fist := {"L": false, "R": false, "U": false, "D": false}  ## (damage6a-1114) a closed hand (damage.gd grip_of: punch vs slap)
const SWING_MAX := 12.0                                        ## m/s: the fastest a "hand … speed" move may go (a hard punch)
## (damage6a-1114) damage.gd's fists: how closed hand i (0 = L, 1 = R) is, and whether it holds something
func grip_of(i: int) -> float: return 1.0 if _fist["L" if i == 0 else "R"] else 0.0
func holding_in(i: int) -> bool: return _held["L" if i == 0 else "R"] != null
var _hand_at := {"L": null, "R": null, "U": null, "D": null}   # where my hands ACTUALLY are (goal → reach → speed → collisions)
var _knock_v := Vector3.ZERO
var _stay_after_knock := false
## (misc8d-1121, Zeke VR 11-21 20:44–20:46: "you POPPED UP in the air" — his rock knocked my floating body ~2.7 m too high and
## NOTHING brought it back: my earth casts spawned at the ground far below me, the spar follow kept the height) KNOCK SETTLE:
## when a power/shove knock begins I note my height over the ground; when it has faded I glide back to THAT height over the
## ground where I came to rest (standing height unless I was flying on purpose — then my flight height). A person who THREW or
## put me somewhere is obeyed instead (I stay where they put me). Every knock path (earth/fire/ice/water/spleef/sonic, the
## "knocktest" cmd) only sets _knock_v + _stay_after_knock, so this one place covers them all.
const SETTLE_TOL := 0.25         ## m: closer than this to my pre-knock height = no settle
const SETTLE_PROBE := 40.0       ## m: how far down I look for the ground (the old 4 m probe missed it from 4 m up)
var _knock_pre_h := NAN          ## my eye's height over the ground when the current knock began
var _knock_was := false
var _knock_by_hand := false      ## the current toss is a person's throw / put-down: no settle
var knock_settles := 0           ## (tests)
## (sonic_gun_1108) a SONIC-1 shockwave hit me: a knock on my glide, like a thrown prop's (sonic_station.gd PLAYER_HIT)
func sonic_shove(v: Vector3) -> void:
	_knock_v = (_knock_v + v).limit_length(8.0); _stay_after_knock = true
var _spl_vy := 0.0                  ## (spleef-1105) my eye's fall speed while a spleef floor gives way under me
var _hand_v := {"L": Vector3.ZERO, "R": Vector3.ZERO, "U": Vector3.ZERO, "D": Vector3.ZERO}
var _hand_ignore := {"L": [], "R": [], "U": [], "D": []}      # bodies a hand may go past (a head I'm patting: their standing capsule)
var _support_on := {}                                          ## (rg7a-1116) side -> the gun whose SUPPORT grip that hand holds: the hand RIDES the grip
var _reaching := {"L": null, "R": null, "U": null, "D": null}
var _slimed := {}                           # side -> slime my clamp is holding
var _held_rot := {"L": null, "R": null, "U": null, "D": null}     # a held thing's wanted orientation (Basis) — e.g. tilted to pour

var _vel := Vector3.ZERO
var follow                      ## IrisFollow (iris_follow.gd) — my follow mode
var casts                       ## (fb8a_iriscast_1119) IrisCast (iris_cast.gd) — my element casts + SPARRING (Zeke 11-19)
## (bm7a_botmove-1116, 7A §8) my GLIDE: unstick ladder (iris_unstick.gd, its A* = an idle IrisFollow), LEAD pacing, my status
var unstick                     ## IrisUnstick — a {"cmd":"move"} that stalls on a wall climbs sidestep → path → rise → hop
var _planner                    ## an idle IrisFollow: only its A* (unstick rung 3)
var _glide_wanted := Vector3.ZERO
var _glide_got := Vector3.ZERO
var _us_said := 0               ## the unstick rung my last move_unstick event named
var _lead := {}                 ## {who, gap, v: Vector3, prev: Vector3, waiting} — a move that LEADS someone at their pace
var _status_seen := {"slow": 0.0, "frozen": false}
var _pre_freeze := {}           ## {hex, until}: my glow + mood-override before an ice block took them
const ICE_HEX := "#bdeeff"      ## my glow while FROZEN (everyone sees it: the look message I already send)
const LEAD_GAP_M := 3.0         ## a lead waits for them when they're farther behind than this (default)
const LEAD_MIN_MPS := 1.2       ## the slowest I lead at (a slow walk), even if they're standing still behind me
var _puppet := []               ## TESTS ONLY (local worlds): a scripted path [[x,y,z,speed], …] I'm dragged along, no physics
var _self_rids: Array[RID] = []
var _eye_shape := SphereShape3D.new()
var _hand_shape := SphereShape3D.new()
var _prop_prev := {}
var _cool := {}
var _last_block := {"what": "", "t": 0.0}
var _block_seen := {}           # what -> last time (each obstacle reported at most every 3 s)

func _ready() -> void:
	_pos = global_position + Vector3(0, HOVER, 0); _target = _pos   # tp-guard: spawn
	body = Node3D.new(); body.set_script(load("res://scripts/iris_body.gd")); add_child(body)
	body.pull_source = func() -> Array: return Net.pulls_for(Net.self_id())         # hands on MY cables (bug pass 2 #2)
	_eye_shape.radius = EYE_R; _hand_shape.radius = HAND_R
	follow = load("res://scripts/iris_follow.gd").new(self)
	casts = load("res://scripts/iris_cast.gd").new(self)
	_planner = load("res://scripts/iris_follow.gd").new(self)
	unstick = load("res://scripts/iris_unstick.gd").new(_glide_free_along, _glide_free_at, _planner)
	Net.carry_event.connect(_on_carry)
	Net.iris_hand_event.connect(_on_hand_hold)
	if Net.ammo: Net.ammo.drawn.connect(_on_ammo_drawn)       # (d7c-ammo-1115) a mag I drew from the hip lands in that hand
	for c in body.find_children("*", "CollisionObject3D", true, false): _self_rids.append(c.get_rid())
	# MY EARS (iris_hearing.gd): every remote talker's voice → per-speaker utterances in a spool → my transcriber
	var ears := Node.new(); ears.set_script(load("res://scripts/iris_hearing.gd")); ears.name = "IrisHearing"
	ears.rig = self; Net.add_child(ears)
	_open_ctl()
	if OS.get_environment("IRIS_BOT_NO_TEXTURES") == "1": _no_textures_start()

## (armwait-1111) the control socket opens only once the world is FULLY built (world.gd until_fully_built: the armory's weapons
## arrive over frames after the world build). "listening on" is what every offline suite waits for (run.sh → bootwait), so a
## suite never starts while props are still appearing and every frame does build work (lanes L2 / settle red 11-11).
func _open_ctl() -> void:
	var w := get_parent()
	if w and w.has_method("until_fully_built"): await w.until_fully_built()
	var port := int(Net.arg("ctl-port")) if Net.arg("ctl-port") != "" else PORT    # tests run beside the live me
	var err := _server.listen(port, "127.0.0.1")
	print("[iris] control socket ", "listening on 127.0.0.1:%d" % port if err == OK else "FAILED %d" % err)

## TEST BOTS ONLY (coop5b-1104, mp/crowd): IRIS_BOT_NO_TEXTURES=1 drops every material's textures in THIS headless process. The
## dummy renderer keeps each texture's Image in RAM — 642 MB of a bot's 1040 MB — and a bot never draws, so a crowd of bots
## fits in a third of the memory. Swept now, again once the deferred builds land, and on every geometry node added later.
## Never set for my real body or any client: anything that reads a texture's pixels after load would read nothing.
var _tex_dropped := 0
func _no_textures_start() -> void:
	_no_textures_sweep(get_tree().root)
	get_tree().node_added.connect(func(n: Node) -> void: if n is GeometryInstance3D: _no_textures_sweep.call_deferred(n))
	for t in [3.0, 10.0, 30.0]:
		get_tree().create_timer(t).timeout.connect(func() -> void:
			_no_textures_sweep(get_tree().root); print("[iris] IRIS_BOT_NO_TEXTURES: %d texture slots dropped" % _tex_dropped))
func _no_textures_sweep(r: Node) -> void:
	if not is_instance_valid(r): return
	var nodes: Array = [r] if r is GeometryInstance3D else []
	nodes.append_array(r.find_children("*", "GeometryInstance3D", true, false))
	for n in nodes:
		var mats := []
		if n.material_override: mats.append(n.material_override)
		if n.material_overlay: mats.append(n.material_overlay)
		if n is MeshInstance3D:
			if n.mesh: for i in n.mesh.get_surface_count(): mats.append(n.mesh.surface_get_material(i))
			for i in n.get_surface_override_material_count(): mats.append(n.get_surface_override_material(i))
		elif n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
			for i in n.multimesh.mesh.get_surface_count(): mats.append(n.multimesh.mesh.surface_get_material(i))
		for m in mats:
			if m is BaseMaterial3D:
				for p in BaseMaterial3D.TEXTURE_MAX:
					if m.get_texture(p): m.set_texture(p, null); _tex_dropped += 1
			elif m is ShaderMaterial and m.shader:
				for u in m.shader.get_shader_uniform_list():
					if m.get_shader_parameter(u.name) is Texture: m.set_shader_parameter(u.name, null); _tex_dropped += 1

func get_pose() -> Dictionary:
	var head := Transform3D(Basis(Vector3.UP, _yaw), _pos)
	if _gaze != Vector3.ZERO: head = Transform3D(Basis.looking_at(_gaze, Vector3.UP if abs(_gaze.y) < 0.999 else Vector3.FORWARD), _pos)
	elif _look_set:
		var d := _look_at - _pos
		if d.length() > 0.05: head = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), _pos)
	return {"head": head, "left": _hand_xf("L", head), "right": _hand_xf("R", head)}

## turn my eye to a person by name (their head) before I talk to them → "Name" when done, else "" + why in the log
func _face_person(name: String) -> String:
	var want := name.strip_edges().to_lower()
	if want == "" or (follow != null and follow.active and follow.look): return ""
	for id in Net._remotes:
		var ra = Net._remotes[id]
		var nm := str(Net.names.get(id, ra.display_name))
		if nm.to_lower() != want or not is_instance_valid(ra) or ra.get("_head") == null: continue
		var hp: Vector3 = ra._head.global_position
		if hp.distance_to(_pos) > Voice.MAX_HEAR_M: return ""        # out of earshot: turning won't carry my voice to them
		_look_at = hp; _look_set = true
		return nm
	return ""

## MY GAZE TURNS, IT DOESN'T SNAP (10-25, Zeke in VR "your arms wiggle a lot"): a look used to jump my whole eye to the
## new direction in one tick — everyone saw a 40° turn in ~33 ms and my cables got flung. Now a quick critically-damped
## saccade (GAZE_K: a 40° turn ≈ 0.3 s, no overshoot). The GUN still snaps (_gun_set_look) so an aimed shot is exact.
var _gaze := Vector3.ZERO
var _gaze_w := 0.0
const GAZE_K := 160.0
func _gaze_want() -> Vector3:
	if _look_set:
		var d := _look_at - _pos
		if d.length() > 0.05: return d.normalized()
	return Basis(Vector3.UP, _yaw) * Vector3.FORWARD

func _tick_gaze(delta: float) -> void:
	var want := _gaze_want()
	if _gaze == Vector3.ZERO: _gaze = want; return
	var ang := _gaze.angle_to(want)
	if ang < 1e-4: _gaze = want; _gaze_w = 0.0; return
	_gaze_w = max(_gaze_w + (GAZE_K * ang - 2.0 * sqrt(GAZE_K) * _gaze_w) * delta, 0.0)
	var tgt := want
	if ang > PI - 0.05:                                          # an exact about-face: slerp between opposite vectors is
		var side := Vector3.UP.cross(_gaze)                      # undefined (10-29: my eye stayed put) — turn via my right
		tgt = (side.normalized() if side.length() > 0.01 else Vector3.RIGHT)
		ang = _gaze.angle_to(tgt)
	_gaze = _gaze.slerp(tgt, clamp(_gaze_w * delta / max(ang, 1e-4), 0.0, 1.0)).normalized()

static func _socket_dir(side: String) -> Vector3:
	return {"L": Vector3.LEFT, "R": Vector3.RIGHT, "U": Vector3.UP, "D": Vector3.DOWN}[side]

func _socket(side: String, head: Transform3D) -> Vector3:
	return head * (_socket_dir(side) * EYE_R * 0.95)

## (telesafe-1106, Teleport.go) my eye just hopped by `d`: my hands (world points) come along at once — Net can send a pose before
## _move_hands runs again, and a hand left 70 m behind was clipped as an impossible reach ("[netsafe] reach" on every hub ride)
func teleported(d: Vector3) -> void:
	if not d.is_finite(): return
	for side in SIDES:
		if _hand_at[side] is Vector3: _hand_at[side] = (_hand_at[side] as Vector3) + d
		if _hands[side] is Vector3: _hands[side] = (_hands[side] as Vector3) + d
	_vel = Vector3.ZERO

## where a hand is (any of the four); a free-hanging U/D cable reports roughly where it dangles
func _hand_pos(side: String) -> Vector3:
	if side == "L": return get_pose()["left"].origin
	if side == "R": return get_pose()["right"].origin
	if _hand_at[side] is Vector3: return _hand_at[side]
	return get_pose()["head"] * (_socket_dir(side) * 0.45 + Vector3(0, -0.2, 0))

func _tip_xf(side: String):
	if not (_hand_at[side] is Vector3): return null
	var p: Vector3 = _hand_at[side]; var head: Transform3D = get_pose()["head"]
	var out := (p - _socket(side, head)).normalized()
	return Transform3D(Basis.looking_at(out, Vector3.FORWARD if abs(out.y) > 0.95 else Vector3.UP), p)

func _hand_xf(side: String, head: Transform3D) -> Transform3D:
	var s := -1.0 if side == "L" else 1.0
	var p: Vector3
	if _hand_at[side] is Vector3: p = _hand_at[side]
	else: p = head * Vector3(s * 0.32, -0.42, -0.12)                 # resting: hanging a little forward
	# palm frame (OpenXR convention): fingers along the reach direction, palm inward
	var fingers := (p - head * Vector3(s * 0.23, -0.06, 0)).normalized()
	var z := -fingers; var palm := (head.basis * Vector3(-s, 0, 0)).normalized()
	var x := (palm if side == "L" else -palm); x = (x - z * x.dot(z)).normalized()
	return Transform3D(Basis(x, z.cross(x), z), p)

func _physics_process(delta: float) -> void:
	if _gt == null and Net.online(): _gteach()             # (gesture teaching: always watching once I'm in a world)
	_tick_mood(delta)
	_tick_gaze(delta)
	if casts != null: casts.tick(delta)                    # (fb8a_iriscast_1119) charging hands, releases, the spar loop
	if not _earth_react.is_empty(): _earth_react_tick()    # (int8b-1120, tests) an earth move the tick a rock comes near
	var space := get_world_3d().direct_space_state
	var before := _pos
	# glide (ease out), slower near people; knocks ride on top and fade; pushes from people's hands move me
	_tick_status()
	# (bm7a) the GLIDE's own way round a wall (follow / puppet / carried / skate / ride have their own motion)
	var glide_aim := _glide_aim(delta)
	var to := glide_aim - _pos
	var near := _nearest_person_m(_pos)
	var trip := (_target - _pos).length()                         # (bm7a) pace + ease by the WHOLE trip, not the detour point I aim at
	var cruise: float = _speed if _speed > 0.0 else (THRUST_SPEED if trip > 6.0 else SPEED)   # (a wall-follow's 3 m hops crawled at 1.6 m/s)
	_thrust = cruise > SPEED + 0.1 and to.length() > 0.5
	if not _lead.is_empty(): cruise = _lead_speed(delta)       # (bm7a) LEADING someone: their pace, and I wait when they lag
	var spd := (PUSH_SPEED * 0.8 if _push else cruise) if near >= SLOW_NEAR_M else lerpf(SLOW_SPEED, SPEED, clamp((near - PERSONAL_M) / (SLOW_NEAR_M - PERSONAL_M), 0.0, 1.0))
	spd *= status_mult()                                         # (6C water W4) slowed / FROZEN (status_fx) · (bm7a) + an earth STUN
	var step: float = min(to.length(), spd * delta * clamp(trip * 2.0, 0.2, 1.0))
	var motion := to.normalized() * step if to.length() > 0.001 else Vector3.ZERO
	var following: bool = follow != null and follow.active and _carriers.is_empty()
	if following: motion = follow.step(delta)                    # FOLLOW MODE: its own pursuit (thruster speeds), not the glide
	# (irisbody-1105) "puppeting" is decided BEFORE the step: its last tick pops the path, and that tick's move used to go
	# through the collision slide (a test hop of 2 km stopped at the first wall) and left the glide's old target set
	var puppeting := not _puppet.is_empty()
	if puppeting: motion = _puppet_step(delta)
	var wanted := motion
	if _carriers.is_empty() and not puppeting: motion = _polite(_pos, motion)       # MY manners: my own glide stops short of faces
	_glide_wanted = motion if not following and not puppeting else Vector3.ZERO      # (bm7a) what the glide asked (unstick's watch)
	_tick_thrust((motion.length() / delta) if delta > 0.0 and _carriers.is_empty() else 0.0, delta)
	if _stay_after_knock and not _knock_was:                        # (misc8d) a knock began: remember my height over the ground
		var g0 = _ground_y(_pos, space, SETTLE_PROBE)
		_knock_pre_h = (_pos.y - float(g0)) if g0 != null else NAN
	_knock_was = _stay_after_knock
	motion += _knock_v * delta
	_knock_v *= exp(-2.5 * delta)
	if _stay_after_knock: _target = _pos + _knock_v * 0.4               # being tossed: where I come to rest is mine
	if _knock_v.length() < 0.03:
		if _stay_after_knock and not _knock_by_hand and _carriers.is_empty() and not puppeting: _knock_settle(space)
		_knock_v = Vector3.ZERO; _stay_after_knock = false; _knock_was = false; _knock_by_hand = false
	var shove := _pushed_by_hands()
	_target += shove; motion += shove
	if not _carriers.is_empty(): motion = _carried_motion(delta)
	# (spleef-1105) a SPLEEF contestant's eye falls for real when the tile under it goes (spleef.gd bot_fall: gravity, into the pit)
	var fvy: float = Net.spleef.bot_fall(self, _pos, _spl_vy, delta, EYE_R) if Net.spleef and _carriers.is_empty() and not puppeting else NAN
	if is_nan(fvy) or fvy >= 0.0: _spl_vy = 0.0
	else: _spl_vy = fvy; motion.y = fvy * delta; _target.y = _pos.y + motion.y
	# (solid9-1123, DK-9-T — Zeke 11-22 22:22: my follow parked me IN the fire gym's great flame) THE HAZARD GUARD: whatever
	# drives me (glide, follow, spar walk, a knock), my step never ENTERS a hazard volume (hazards.gd: flames have no
	# collider, so _slide never stopped me) — I slide round it; already inside one ⇒ straight out at HAZARD_OUT_MPS
	if _carriers.is_empty() and not puppeting: motion = Hazards.guard_step(_pos, motion, EYE_R, HAZARD_OUT_MPS * delta)
	if puppeting: _pos += motion                                # (test puppet: scripted, no collisions)   · tp-guard: locomotion
	else: _pos = _slide(_pos, motion, _eye_shape, space, _push, [], "eye")   # tp-guard: locomotion
	if _carriers.is_empty(): _pos = _keep_bubble(_pos, space)   # tp-guard: locomotion
	else: _target = _pos                                        # wherever they put me is where I stay
	if following or puppeting:
		_target = _pos                                          # the glide never fights the follow
		if following: follow.after_move(wanted, _pos - before, delta)
	if not _skb.is_empty() or _ride: _pos = _tick_6c_move(delta, space)   # tp-guard: locomotion (6C W8 skating rides the trail; a W7 rider stands on what rises under it)
	if not _bliz_list.is_empty() or _bliz_was: _tick_6c_bliz()
	if delta > 0.0: _vel = (_pos - before) / delta
	_glide_got = _pos - before
	if not _look_set and Vector2(to.x, to.z).length() > 0.05: _yaw = lerp_angle(_yaw, atan2(-to.x, -to.z), 1.0 - exp(-4.0 * delta))
	global_position = Vector3(_pos.x, _pos.y - HOVER, _pos.z)   # tp-guard: locomotion
	_move_hands(delta, space)
	var pose := get_pose()
	body.drive(pose["head"], pose["left"], pose["right"], delta, _tip_xf("U"), _tip_xf("D"))
	_feel_cable_grabs()
	for fsd in SIDES:                                   # (guns6b-1114) a magwell took my magazine out of my hand (BONELAB force-detach)
		var fhp = _held[fsd]
		if fhp and is_instance_valid(fhp) and fhp.has_meta("force_drop"):
			fhp.remove_meta("force_drop"); _handle({"cmd": "release", "side": fsd})
	_send_arms(delta)
	# carried props follow my hands (real bodies: they still collide); heavier = laggier; past what the gripping
	# hands can lift (MY_LIFT_KG each, TWO_HAND_KG both) it only DRAGS — gravity keeps it down
	var grips := {}
	for side in SIDES:
		var p = _held[side]
		if p and is_instance_valid(p):
			if not grips.has(p): grips[p] = []
			grips[p].append(_hand_pos(side))
	for p in grips:
		if Props.coop and Props.coop_follower(p): continue          # (coopgrab) held by others too: my hand is the server's input
		var hp := Vector3.ZERO
		for h in grips[p]: hp += h
		hp /= grips[p].size()
		if p.jointed and _grab_off.has(p):
			# a HINGED thing (door, lever, chest lid, gyroscope ring): its origin sits on the hinge, so pulling the origin
			# toward my hand did nothing — pull the point I'm HOLDING instead (an impulse there; the hinge decides the rest)
			var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
			var gp: Vector3 = p.global_transform * (_grab_off[p] as Vector3)
			var com: Vector3 = p.global_position + (st.center_of_mass if st else Vector3.ZERO)
			var vp: Vector3 = p.linear_velocity + p.angular_velocity.cross(gp - com)
			var want: Vector3 = ((hp - gp) * 10.0).limit_length(4.0)
			PhysSafe.impulse_at(p, (want - vp) * p.mass * 0.2, gp - p.global_position, "rig_iris.gd:_physics_process")
			continue
		if Props.coop and not bool(Settings.get_value("comfort", "physics_hold")):
			# (co-op step 6 R5, tests) the RIGID comfort hold, as VR does it (prop.gd): it goes where my hand is, no force limit —
			# on MY copy only while I simulate it; held by others too, it's a follower above (the server's force-limited grip)
			p.linear_velocity = PhysSafe.vel(((hp - p.global_position) / maxf(delta, 1e-3)).limit_length(20.0), "rig_iris.gd:_physics_process"); p.angular_velocity = Vector3.ZERO
			continue
		var cap: float = [0.0, MY_LIFT_KG, TWO_HAND_KG, TWO_HAND_KG * 1.45, TWO_HAND_KG * 1.9][min(grips[p].size(), 4)]   # more arms on it, more lift (old 45 → 65 / 85)
		var v: Vector3 = ((hp - p.global_position) * 14.0 / (1.0 + p.mass / 4.0)).limit_length(6.0)
		if p.mass > cap: v.y = min(v.y, p.linear_velocity.y)
		if Props.coop and p.mass > cap: v *= cap / p.mass   # (coopgrab) alone on a thing too heavy for me: a slow drag, not 0.35 m/s a metre
		p.linear_velocity = PhysSafe.vel(v, "rig_iris.gd:_physics_process")
	for side in SIDES:                                         # turn what I hold toward its wanted orientation
		var hp2 = _held[side]
		if hp2 and is_instance_valid(hp2) and _held_rot[side] is Basis and not (Props.coop and Props.coop_follower(hp2)):
			var q: Quaternion = (Quaternion((_held_rot[side] as Basis).orthonormalized()) * Quaternion(hp2.global_transform.basis.orthonormalized()).inverse()).normalized()
			if q.w < 0.0: q = -q
			var ang := 2.0 * acos(clamp(q.w, -1.0, 1.0))
			var ax := Vector3(q.x, q.y, q.z)
			hp2.angular_velocity = PhysSafe.vel((ax.normalized() * ang * 6.0).limit_length(4.0) if ax.length() > 1e-5 else Vector3.ZERO, "rig_iris.gd:_physics_process")
	_tick_reach()
	for side in _ragged.keys():                                   # (npc9d3) a held ragdoll part follows my hand
		if is_instance_valid(_ragged[side]): _ragged[side].move_handle("iris:" + side, _hand_pos(side))
	for side in _slimed.keys():
		var sl = _slimed[side]
		if not is_instance_valid(sl) or not sl.handles.has("iris:" + side):
			for s2 in get_tree().get_nodes_in_group("slime"):     # a tear can hand my grip to the new piece
				if s2.handles.has("iris:" + side): sl = s2; _slimed[side] = s2
		if is_instance_valid(sl): sl.move_handle("iris:" + side, _hand_pos(side))
		for s2 in get_tree().get_nodes_in_group("slime"):
			if s2 != sl and s2.handles.has("iris:" + side): s2.move_handle("iris:" + side, _hand_pos(side))
	_sense_touch()
	_sense_hits(delta)
	_serve()

# ---------- my physics ----------
## Move a sphere along `motion`, sliding along whatever is solid. Light props (≤ PUSH_KG) only give way when
## `push` is on (I don't knock things about by accident); heavy ones, walls and people always stop me.
static var _SLIDE_TRACE := OS.get_environment("IRIS_COOP_TRACE") == "1"   ## (coop7a-1117, tests)
func _slide(from: Vector3, motion: Vector3, shape: SphereShape3D, space: PhysicsDirectSpaceState3D, push: bool, ignore: Array, part: String) -> Vector3:
	var pos := from
	var rem := motion
	var excl: Array[RID] = _self_rids.duplicate()
	for p in _held.values(): if p and is_instance_valid(p): excl.append(p.get_rid())
	for p in ignore: excl.append(p.get_rid())
	var mask := Layers.WORLD | Layers.PROPS | (Layers.REMOTE_HAND if part != "eye" else 0)
	for i in 8:
		if rem.length() < 1e-5: break
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = shape; q.transform = Transform3D(Basis(), pos); q.motion = rem
		q.collision_mask = mask; q.exclude = excl
		var res := space.cast_motion(q)
		if res.size() < 2 or res[0] >= 1.0: pos += rem; break
		var stuck: bool = res[1] <= 0.0
		pos += rem * res[0]
		var rq := PhysicsShapeQueryParameters3D.new()
		rq.shape = shape; rq.transform = Transform3D(Basis(), pos + rem * (res[1] - res[0]) if not stuck else pos)
		rq.collision_mask = mask; rq.exclude = excl
		var info := space.get_rest_info(rq)
		if info.is_empty(): pos += rem * (res[1] - res[0]); rem *= (1.0 - res[1]); continue
		var col = instance_from_id(info["collider_id"])
		if push and col is Node and ((col as Node).has_meta("iris_eye") or (col as Node).has_meta("iris_hand")):
			excl.append(info["rid"]); continue                         # an eye / clamp like mine gives way by itself (it feels the press)
		if col is RigidBody3D and ("prop_id" in col or (col as Node).has_meta("ragdoll")) and push and col.mass <= PUSH_KG:
			excl.append(info["rid"]); continue                         # light + on purpose: it gives way (a dummy limb too, 10-27)
		var n: Vector3 = info["normal"]
		_note_block(part, col)
		rem *= (1.0 - res[0])
		if stuck: pos += n * 0.004                                     # started inside: ease out, never deeper
		var into := rem.dot(n)
		if into < 0.0: rem -= n * into                                 # slide along the surface
	# (tf7c-1116, mp/m M7) STARTING in contact (pressed on a crate stack, blocked) the guard below is off — "a blocker we weren't
	# in" — and the slide normals came from the stack's EDGES (crate below / above): only their vertical part was removed, so my
	# eye crept 7.6 cm INTO the crate it was blocked on and shoved it (MEASURED: blocked at z 7.615 → 7.691, the crate moved).
	# Never move deeper into what I started touching: the motion into its rest normal is dropped.
	if _blocker_at(from, shape, mask, excl, push):
		var rq0 := PhysicsShapeQueryParameters3D.new()
		rq0.shape = shape; rq0.transform = Transform3D(Basis(), from); rq0.collision_mask = mask; rq0.exclude = excl
		var i0 := get_world_3d().direct_space_state.get_rest_info(rq0)
		if not i0.is_empty():
			var n0: Vector3 = i0["normal"]
			var d0 := (pos - from).dot(n0)
			if d0 < 0.0: pos -= n0 * d0
			if _SLIDE_TRACE and d0 < 0.0 and part.ends_with("hand"):     # (coop7a-1117 diagnostics) what a hand started touching
				var c0 = instance_from_id(i0["collider_id"])
				print("[slidetr] %.4f %s by %s L%d n %s dropped %.4f" % [Time.get_unix_time_from_system(), part, (str(c0.get_parent().name) + "/" + str(c0.name)) if c0 is Node and c0.get_parent() else str(c0),
					(c0 as CollisionObject3D).collision_layer if c0 is CollisionObject3D else -1, n0.snapped(Vector3.ONE * 0.01), -d0]
					+ " held %s reach %s excl %s mot %s" % [c0 in _held.values(), _reaching.get(part.left(1)) != null, (c0 as CollisionObject3D).get_rid() in excl if c0 is CollisionObject3D else false, motion.snapped(Vector3.ONE * 0.001)])
	# Jolt's cast ignores bodies we ALREADY touch ⇒ guard: never end up inside a blocker we weren't in
	if _blocker_at(pos, shape, mask, excl, push) and not _blocker_at(from, shape, mask, excl, push):
		var lo := 0.0; var hi := 1.0
		for k in 6:
			var mid := (lo + hi) * 0.5
			if _blocker_at(from.lerp(pos, mid), shape, mask, excl, push): hi = mid
			else: lo = mid
		pos = from.lerp(pos, lo)
	return pos

func _blocker_at(at: Vector3, shape: SphereShape3D, mask: int, excl: Array[RID], push: bool) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape; q.transform = Transform3D(Basis(), at); q.collision_mask = mask; q.exclude = excl
	for h in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c = h.collider
		if push and c is Node and ((c as Node).has_meta("iris_eye") or (c as Node).has_meta("iris_hand")): continue
		if c is RigidBody3D and "prop_id" in c and push and c.mass <= PUSH_KG: continue
		return true
	return false

## a person's head as a solid: [centre, radius] — a HEAD_R ball HEAD_BACK behind their eyes; another eye like me = my sphere
func _head_ball(ra) -> Array:
	if ra.iris != null or ra.get("_look_iris"): return [ra._head.global_position, EYE_COL_R]
	return [ra._head.global_transform * Vector3(0, 0, HEAD_BACK), HEAD_R]

## MY MANNERS (only my OWN glide): I don't fly into someone's face — the part of my move that would take me inside
## POLITE_GAP of a face is dropped (I stop at the edge). Someone ELSE coming close is never refused (see _keep_bubble).
func _polite(pos: Vector3, motion: Vector3) -> Vector3:
	var gap := CLOSE_GAP if _close else POLITE_GAP
	for id in Net._remotes:
		var hb := _head_ball(Net._remotes[id])
		var hc: Vector3 = hb[0]; var rr: float = float(hb[1]) + EYE_COL_R + gap
		var nxt := pos + motion
		if nxt.distance_to(hc) >= rr or nxt.distance_to(hc) >= pos.distance_to(hc): continue
		if _target.distance_to(hc) < rr: return Vector3.ZERO            # going TO them: I stop at the edge (no orbiting round a face)
		var n := (pos - hc).normalized() if pos.distance_to(hc) > 1e-4 else Vector3.BACK   # passing by: slide round them
		var inward := motion.dot(-n)
		if inward > 0.0: motion += n * inward
	return motion

## people's heads are SOLID (contact, not a bubble): a head pressing into my eye nudges me SIDEWAYS (never up over
## their heads — two bubbles pushing straight up ratcheted both of us to 11 m in the first MP test) and does NOT rewrite
## where I'm going: when they've passed, I drift back.
func _keep_bubble(pos: Vector3, space: PhysicsDirectSpaceState3D) -> Vector3:
	for id in Net._remotes:
		var hb := _head_ball(Net._remotes[id])
		var hp: Vector3 = hb[0]; var r: float = float(hb[1]) + EYE_COL_R
		var d := pos - hp
		if d.length() >= r: continue
		var flat := Vector3(d.x, 0, d.z)
		if flat.length() < 0.05:                       # exactly stacked (e.g. two bots spawned together): split apart by peer id —
			flat = Vector3.RIGHT * (1.0 if Props.my_id() > int(id) else -1.0)   # "back off the way I face" made both drift together
		flat = flat.normalized()
		# the smallest sideways step that gets my eye back to the bubble's edge (vertical offset kept)
		var need: float = sqrt(max(r * r - d.y * d.y, 0.0)) - Vector2(d.x, d.z).length()
		if need <= 0.0: continue
		pos = _slide(pos, flat * min(need, 0.08), _eye_shape, space, false, [], "eye")
	return pos

## ---------- (bm7a_botmove-1116, 7A §8) MY GLIDE: unstick · lead pacing · my status effects ----------
## the glide's aim this tick: the target, or the unstick ladder's detour / path point. A rung that ends in a HOP teleports me
## (Teleport.go, a short "unstuck" hop the server's head check takes as "short"); one that GIVES UP ends the move + says why.
func _glide_aim(delta: float) -> Vector3:
	var gliding: bool = _carriers.is_empty() and _puppet.is_empty() and not (follow != null and follow.active) and _skb.is_empty() and not _ride
	if not gliding or unstick == null:
		if unstick != null and unstick.rung > 0: unstick.reset(false)
		return _target
	var us: Dictionary = unstick.tick(_pos, _target, _glide_wanted, _glide_got, delta)
	var rg := int(us.get("rung", 0))
	if rg == 0: _us_said = 0
	elif rg != _us_said and str(us.act) == "":
		_us_said = rg
		_events.append({"type": "move_unstick", "rung": int(us.rung), "step": unstick.RUNG_NAMES[clampi(int(us.rung), 0, 5)],
			"why": unstick.last_why, "at": _v3(_pos), "to": _v3(_target), "t": Time.get_unix_time_from_system()})
	match str(us.act):
		"hop":
			var from := _pos
			Teleport.go(self, _target - Vector3(0, 1.5, 0), Vector3.INF, "unstuck", {"eye": _target})   # (telesafe) THE teleport
			_events.append({"type": "move_unstuck_hop", "from": _v3(from), "to": _v3(_target), "why": str(us.get("why", "")), "t": Time.get_unix_time_from_system()})
			return _target
		"give_up":
			_events.append({"type": "move_stuck", "at": _v3(_pos), "to": _v3(_target), "why": str(us.get("why", "")), "t": Time.get_unix_time_from_system()})
			_target = _pos; _lead = {}
			return _pos
	return us.aim

## unstick's feelers: how far a ball a hair SLIMMER than my eye (pressed on a wall, a full-size one starts touching it and reads
## every way as blocked — iris_unstick header) can fly from a along u (≤ len) before the world; is p a free spot for my eye
func _glide_free_along(a: Vector3, u: Vector3, len: float) -> float:
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = EYE_R - 0.03
	q.shape = sh; q.transform = Transform3D(Basis(), a); q.motion = u.normalized() * len; q.collision_mask = Layers.WORLD
	q.exclude = _self_rids
	var res := get_world_3d().direct_space_state.cast_motion(q)
	return len if res.size() < 2 else len * float(res[0])
func _glide_free_at(p: Vector3) -> bool:
	return _inside(p) == ""

## LEADING (Zeke 11-15 21:2x: "your move glides far faster than my walk"): {"cmd":"move","to":…,"lead":"Zeke","gap"?} — I go
## at THEIR pace (their speed, ≥ LEAD_MIN_MPS), slow as they fall behind past the gap and WAIT (looking back at them) past
## twice it; their speed from their drawn head, smoothed. Pure pacing math: IrisFollow.lead_speed (unit/follow_slot_unit).
func _lead_speed(delta: float) -> float:
	var ra = null
	for id in Net._remotes:
		if Net.same_name(Net._remotes[id].display_name, _lead.who): ra = Net._remotes[id]; break
	if ra == null or not is_instance_valid(ra):
		if not bool(_lead.get("lost", false)):
			_lead.lost = true; _events.append({"type": "lead_lost", "who": _lead.who, "t": Time.get_unix_time_from_system()})
		return LEAD_MIN_MPS
	_lead.lost = false
	var hp: Vector3 = ra._head.global_position
	if (_lead.prev as Vector3).is_finite() and delta > 0.0:
		var v := (hp - (_lead.prev as Vector3)) / delta
		if v.length() < 40.0: _lead.v = (_lead.v as Vector3).lerp(v, 1.0 - exp(-delta / 0.4))
	_lead.prev = hp
	var behind := Vector2(hp.x - _pos.x, hp.z - _pos.z).length()
	var hv := Vector2((_lead.v as Vector3).x, (_lead.v as Vector3).z).length()
	var sp: float = follow.lead_speed(hv, behind, float(_lead.gap), LEAD_MIN_MPS, MAX_SPEED, bool(_lead.waiting))
	var waiting := sp <= 0.0
	if waiting != bool(_lead.waiting):
		_lead.waiting = waiting
		_events.append({"type": "lead_waiting" if waiting else "lead_going", "who": _lead.who, "behind_m": snappedf(behind, 0.1), "t": Time.get_unix_time_from_system()})
	if waiting or (_target - _pos).length() < 0.4:                      # idle: I look at them; going: I face my way (the yaw)
		_look_at = hp; _look_set = true
	elif _look_set and _look_at.distance_to(hp) < 0.5: _look_set = false
	if (_target - _pos).length() < 0.3:
		_events.append({"type": "lead_arrived", "who": _lead.who, "behind_m": snappedf(behind, 0.1), "t": Time.get_unix_time_from_system()})
		_lead = {}
	return sp

## my locomotion multiplier from status effects (status_fx — the same module and numbers as every player): 0 frozen … 1
func status_mult() -> float:
	if _stunned(): return 0.0
	if Net.powers and Net.powers.get("status") != null: return Net.powers.status.my_mult()
	return 1.0

## an earth knockback's STUN (earth_casts.movement_off — "[hook: no stun path in the rig yet]" there): my glide + follow stop too
func _stunned() -> bool:
	var ea = Net.powers.get("earth") if Net.powers else null
	return ea != null and ea.has_method("movement_off") and bool(ea.movement_off())

## (Zeke 11-15 21:06: "my events show nothing" when he hit me with the blizzard) I FEEL my status: an event on every change
## (a slow starting / growing ≥ 5 points / ending, a freeze, a thaw), it's in my state, and FROZEN shows on me: my glow goes
## to ice (ICE_HEX) through the look message I already send, back to what it was when I thaw (mood colour paused meanwhile).
func _tick_status() -> void:
	var kl := _knock_v.length()                                      # a power / shove KNOCKED me: say so (the rise, not the fade)
	if kl > float(_status_seen.get("knock", 0.0)) + 0.5:
		_events.append({"type": "knocked", "dv": _v3(_knock_v), "mps": snappedf(kl, 0.01), "t": Time.get_unix_time_from_system()})
	_status_seen.knock = kl
	var stn := _stunned()
	if stn != bool(_status_seen.get("stunned", false)):
		_events.append({"type": "status_stunned" if stn else "status_unstunned", "t": Time.get_unix_time_from_system()})
		_status_seen.stunned = stn
	var sfx = Net.powers.status if Net.powers and Net.powers.get("status") != null else null
	if sfx == null: return
	var slow: float = sfx.my_slow(); var fr: bool = sfx.my_frozen()
	var was_slow: float = float(_status_seen.slow); var was_fr: bool = bool(_status_seen.frozen)
	if fr != was_fr:
		_events.append({"type": "status_frozen" if fr else "status_thawed", "slow": snappedf(slow, 0.01), "t": Time.get_unix_time_from_system()})
		if fr:
			# (what to give back: my glow hex + the avatar setting itself — a body whose mood never set a colour has no hex)
			_pre_freeze = {"hex": _color_hex, "until": _color_override_until, "avatar": Settings.get_value("profile", "avatar"),
				"glow": body.light_color if body and "light_color" in body else null}
			_color_override_until = INF; _set_color(ICE_HEX)
		elif not _pre_freeze.is_empty():
			_color_override_until = float(_pre_freeze.until)
			if str(_pre_freeze.hex) != "": _set_color(str(_pre_freeze.hex))
			else:
				_color_hex = ""
				Settings.override("profile", "avatar", _pre_freeze.avatar)
				if body and body.has_method("set_glow") and _pre_freeze.glow is Color: body.set_glow(_pre_freeze.glow)
				Net.send_look()
			_pre_freeze = {}
		_status_seen.frozen = fr
	if absf(slow - was_slow) >= 0.05 or (slow <= 0.0 and was_slow > 0.0) or (slow > 0.0 and was_slow <= 0.0):
		_events.append({"type": "status_slow", "slow": snappedf(slow, 0.01), "was": snappedf(was_slow, 0.01), "frozen": fr, "t": Time.get_unix_time_from_system()})
		_status_seen.slow = slow

## (misc8d-1121) a knock has faded: back to my pre-knock height over the ground under me now (standing unless I was flying)
func _knock_settle(space: PhysicsDirectSpaceState3D) -> void:
	var g = _ground_y(_pos, space, SETTLE_PROBE)
	if g == null: return
	var h: float = _knock_pre_h if is_finite(_knock_pre_h) and _knock_pre_h > EYE_R else HOVER
	var want: float = float(g) + h
	if absf(_pos.y - want) <= SETTLE_TOL: return
	_target = Vector3(_target.x, want, _target.z)
	knock_settles += 1
	_events.append({"type": "knock_settle", "from_y": snappedf(_pos.y, 0.01), "to_y": snappedf(want, 0.01), "ground": snappedf(float(g), 0.01), "t": Time.get_unix_time_from_system()})

## (irisspar9) a spar list option: ["a","b"] or "a,b" → lower-case strings
func _spar_list(v) -> Array:
	var out := []
	var src: Array = v if v is Array else str(v).split(",")
	for e in src: if str(e).strip_edges() != "": out.append(str(e).strip_edges().to_lower())
	return out

## my standing eye height over the ground under `at` (INF = no ground found) — the spar follow keeps me here (iris_cast.gd)
func standing_y(at: Vector3) -> float:
	var g = _ground_y(at, get_world_3d().direct_space_state, SETTLE_PROBE)
	return INF if g == null else float(g) + HOVER

## hover over whatever is under me (floor, dais, table, a head)
func _hover(pos: Vector3, space: PhysicsDirectSpaceState3D) -> Vector3:
	var ground = _ground_y(pos, space)
	if ground == null: return pos
	var want: float = ground + HOVER_MIN
	if pos.y < want:
		var up := _slide(pos, Vector3(0, want - pos.y, 0), _eye_shape, space, false, [], "eye")
		if _target.y < want and Vector2(_target.x - pos.x, _target.z - pos.z).length() < 0.4: _target.y = want
		return up
	return pos

func _ground_y(at: Vector3, space: PhysicsDirectSpaceState3D, depth := 4.0):
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.1, 0), at + Vector3(0, -depth, 0), Layers.WORLD | Layers.PROPS)
	var excl: Array[RID] = _self_rids.duplicate()
	for p in _held.values(): if p and is_instance_valid(p): excl.append(p.get_rid())
	q.exclude = excl
	var hit := space.intersect_ray(q)
	return null if hit.is_empty() else hit.position.y

func _nearest_person_m(at: Vector3) -> float:
	var best := INF
	for id in Net._remotes: best = min(best, at.distance_to(Net._remotes[id]._head.global_position))
	return best

## someone's hand pressing INTO my eye moves me out of its way (a push, not a grab) — by exactly how far it's in
## (a VR controller isn't stopped by my eye on the server or here, so it goes in; a resting hand ON me doesn't move me)
## (10-29, Zeke: "a tap shouldn't really move you at all — it should take a fair amount of effort to move you"): a hand
## has to press IN past PUSH_DEADBAND and KEEP pressing for PUSH_HOLD_S before I give way; only the depth past the
## deadband moves me. Taps, strokes and pats just touch.
const PUSH_DEADBAND := 0.015
const PUSH_HOLD_S := 0.25
var _press_t := 0.0
func _pushed_by_hands() -> Vector3:
	var out := Vector3.ZERO
	var pressing := false
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		if rh.get_meta("avatar") == body: continue
		var c := hand_contact(rh, _pos, EYE_COL_R)
		var depth: float = -float(c[0])
		if depth > PUSH_DEADBAND:
			pressing = true
			out += (c[1] as Vector3) * (depth - PUSH_DEADBAND)
	var dt := get_physics_process_delta_time()
	_press_t = _press_t + dt if pressing else 0.0
	if _press_t < PUSH_HOLD_S: return Vector3.ZERO
	return out.limit_length(0.05)

## [gap, normal]: how far a remote hand's REAL collider (its own shape: a VR/desktop hand box, a clamp sphere) is from
## a sphere (centre c, radius r) — negative = inside; the normal points from the hand toward c
static func hand_contact(rh: Node3D, c: Vector3, r: float) -> Array:
	var cs: CollisionShape3D = null
	for ch in rh.get_children(): if ch is CollisionShape3D: cs = ch; break
	if cs == null or cs.shape == null:
		var d0 := c - rh.global_position
		return [d0.length() - r, d0.normalized() if d0.length() > 1e-5 else Vector3.UP]
	var xf: Transform3D = rh.global_transform * cs.transform
	if cs.shape is SphereShape3D:
		var d := c - xf.origin; var L := d.length()
		return [L - (cs.shape as SphereShape3D).radius - r, d / L if L > 1e-5 else Vector3.UP]
	var he := Vector3.ONE * 0.04
	if cs.shape is BoxShape3D: he = (cs.shape as BoxShape3D).size * 0.5
	var b := xf.basis.orthonormalized()
	var lc := b.inverse() * (c - xf.origin)
	var q := lc.clamp(-he, he)
	var dl := lc - q
	if dl.length() > 1e-6: return [dl.length() - r, (b * dl).normalized()]
	var face := he - lc.abs()                                   # the centre is inside the box: out through the nearest face
	var ax := 0 if face.x <= face.y and face.x <= face.z else (1 if face.y <= face.z else 2)
	var nl := Vector3.ZERO; nl[ax] = 1.0 if lc[ax] >= 0.0 else -1.0
	return [-face[ax] - r, (b * nl).normalized()]

## my cable arms: goal → reach → speed → collisions (walls, people, their hands, things) → line of sight
func _move_hands(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	var head: Transform3D = get_pose()["head"]
	for side in SIDES:
		var s := -1.0 if side == "L" else 1.0
		var socket: Vector3 = _socket(side, head)
		if side in ["U", "D"] and not (_hands[side] is Vector3) and _held[side] == null and not _hand_holds.has(side):
			_hand_at[side] = null; continue                                         # hanging free: the cable sways on its own
		var goal: Vector3 = _hands[side] if _hands[side] is Vector3 else (head * Vector3(s * 0.32, -0.42, -0.12) if side in ["L", "R"] else _hand_pos(side))
		var held = _held[side]
		if held and is_instance_valid(held) and not Props.coop: goal.y -= held.mass * 0.012   # the load pulls my hand down
		# (coopgrab: never — my hand is my intent, and who carries the load is the server's call. A sag by my share sank my hands
		#  0.94 m under a two-player boulder, into the floor, and dragged the ball after them; and a sag that changes when a 2nd
		#  player joins / when the server takes over moved what we hold by it, 5–10 cm (mp/coop4, mp/steal S1))
		# (rg7a-1116) a hand on a gun's SUPPORT grip rides it — a player's support hand goes WITH the gun as it turns. It was parked
		# at the grip's spot from when it took it, so aiming turned the fore-end away, past HARD desync, and tore it off the gun
		# (x7a/gn7a G-* and C2: hands 1, support none after the aim). An explicit `hand` command (rifle DS1's drag) ends the ride.
		if _support_on.has(side):
			var sgun = _support_on[side]
			if sgun == null or not is_instance_valid(sgun) or not sgun.support_src.is_valid() or sgun._support_grip() == null: _support_on.erase(side)
			else: goal = sgun.global_transform * (sgun._support_grip().at as Vector3)
		if goal.distance_to(socket) > REACH: goal = socket + (goal - socket).normalized() * REACH
		var cur: Vector3 = _hand_at[side] if _hand_at[side] is Vector3 else socket    # a fresh hand starts at its socket
		var ign: Array = _hand_ignore[side]
		if cur.distance_to(socket) > REACH:                                   # I moved: it comes along — THROUGH the collision slide
			# (tf7b-1116) it used to be PLACED at the reach edge, and a place inside a crate made Jolt shove the crate out (mp/m M7:
			# my unstick sidestep along a crate stack dragged a trailing hand into the top crate, which slid 9–13 cm off the stack
			# with no 'blocked' on my eye). Slide it there; only if the slide is stopped AND the edge spot is FREE may it snap.
			var edge: Vector3 = socket + (cur - socket).normalized() * REACH
			var slid := _slide(cur, edge - cur, _hand_shape, space, false, ign, side + " hand")
			cur = slid if slid.distance_to(edge) < 0.01 or not _hand_free_at(edge, ign) else edge
		
		var spd: float = PUSH_SPEED if _hand_push[side] else HAND_SPEED
		if float(_hand_speed[side]) > 0.0: spd = float(_hand_speed[side])          # (damage6a-1114) a swing / punch
		var hold = _hand_holds.get(side)
		if hold != null:                                                   # someone is holding this hand: it goes with theirs
			var gx = _holder_xf(hold)
			if gx == null: _hand_release(side, "they're gone"); hold = null
			else:
				goal = (gx as Transform3D) * (hold.off as Vector3)
				if goal.distance_to(socket) > REACH + SLIP_M: _hand_release(side, "pulled out of my reach — I let go"); hold = null
				else:
					if goal.distance_to(socket) > REACH: goal = socket + (goal - socket).normalized() * REACH
					ign = ign + [hold.body]
					_shake_track(side, hold, (gx as Transform3D).origin)
		var now := Time.get_unix_time_from_system()
		if hold == null and now - float(_hand_pushed_t[side]) < 0.6: spd = min(spd, HAND_RETURN_SPEED)   # pushed / let go: ease home
		var step: Vector3 = (goal - cur).limit_length(spd * delta) if hold == null else ((goal - cur) * min(1.0, HOLD_K * delta)).limit_length(HOLD_SPEED * delta)
		var nxt := _slide(cur, step, _hand_shape, space, _hand_push[side], ign, side + " hand")
		# pressed by someone's hand (not the one holding it): my clamp gives way by how far theirs is in — then eases back
		var pushed := Vector3.ZERO
		for rh in get_tree().get_nodes_in_group("remote_hand"):
			if rh.get_meta("avatar") == body or (hold != null and rh == hold.body): continue
			var c := hand_contact(rh, nxt, HAND_COL_R)
			if c[0] < 0.0: pushed += (c[1] as Vector3) * -float(c[0])
		if pushed.length() > 0.0005:
			nxt = _slide(nxt, pushed.limit_length(0.05), _hand_shape, space, false, ign, side + " hand")
			_hand_pushed_t[side] = now
		var q := PhysicsRayQueryParameters3D.create(socket, nxt, Layers.WORLD)       # the cable can't go through a wall
		q.exclude = _self_rids
		var hit := space.intersect_ray(q)
		if not hit.is_empty(): nxt = hit.position + (socket - hit.position).normalized() * HAND_R
		if delta > 0.0 and _hand_at[side] is Vector3: _hand_v[side] = (nxt - (_hand_at[side] as Vector3)) / delta
		_hand_at[side] = nxt

## ---------- HOLDING HANDS (10-25, Zeke: "grab your hands and shake them") ----------
## A VR grip on my clamp / desktop E on it → Net.iris_hand → here. My hand then follows THEIR hand (pinned where it was in
## their palm), springy (HOLD_K) and limited (HOLD_SPEED, my reach); pulled REACH + SLIP_M away, I let go. Shaking it ⇒
## a "handshake" event. My eye doesn't come along — that's carrying (separate, my allow list). Everyone sees it: my
## hands are in my pose.
const HOLD_K := 16.0            # 1/s: how tightly my hand follows the hand holding it (spring)
const HOLD_SPEED := 2.5         # m/s: no faster than this (a limited force — a yank lags)
const SLIP_M := 0.25            # past my reach by this much: my hand slips out of theirs
const SHAKE_M := 0.04           # a shake = their hand reversing up/down by at least this much (10-31: 2.5 → 4 cm …
const SHAKE_GAP_S := 0.7        # … and each reversal within this of the last: PUMPING — Zeke 10-28 23:16, a plain 6.7 s
                                #     hold counted 4 "shakes" from arm drift; a real handshake pumps ±5–10 cm at 1–3 Hz)
const HAND_RETURN_SPEED := 0.8  # m/s: home again after a push / a handshake (eased, not snapped)
var _hand_holds := {}           # side -> {peer, hand, who, t0, off, body, ext, dir, rev, shook}
var _hand_pushed_t := {"L": 0.0, "R": 0.0, "U": 0.0, "D": 0.0}

func _held_by() -> Dictionary:
	var out := {}
	for k in _hand_holds: out[k] = _hand_holds[k].who
	return out

func _holder_xf(hold: Dictionary):
	var ra = Net._remotes.get(hold.peer)
	if ra == null or not is_instance_valid(hold.body): return null
	return (hold.body as Node3D).global_transform

static func _side_name(side: String) -> String:
	return {"L": "left hand", "R": "right hand", "U": "top hand", "D": "bottom hand"}.get(side, "hand")

func _on_hand_hold(by: int, on: bool, hand: int, side: String) -> void:
	var who := str(Net.names.get(by, "someone"))
	if Net._remotes.has(by): who = str(Net._remotes[by].display_name)
	var now := Time.get_unix_time_from_system()
	var mine: String = _side_name(side)
	if not side in SIDES: return
	if side in ["U", "D"] and not (_hand_at[side] is Vector3):       # a free-hanging top/bottom cable: its plug is wherever my
		_hand_at[side] = (body._arms[side].tip as Node3D).global_position if body and body._arms.has(side) else _hand_pos(side)   # cable sim has it
	if not on:
		if _hand_holds.has(side) and int(_hand_holds[side].peer) == by: _hand_release(side, "let go")
		return
	var ra = Net._remotes.get(by)
	if ra == null or hand < 0 or hand > 2: return
	if _held[side] and is_instance_valid(_held[side]):
		_events.append({"type": "hand_grab_ignored", "by": who, "hand": mine, "why": "that hand is holding the " + str(_held[side].prop_id), "t": now}); return
	var hb: Node3D = ra.hand_bodies[1 if hand == 2 else hand]
	var off: Vector3 = hb.global_transform.affine_inverse() * _hand_pos(side)
	if hand == 2 or off.length() > 0.15: off = Vector3(0, 0, -0.05)             # a desktop hold: my clamp in their palm
	_hand_holds[side] = {"peer": by, "hand": hand, "who": who, "t0": now, "off": off.limit_length(0.12), "body": hb,
		"ext": hb.global_position.y, "dir": 0, "rev": 0, "shook": false}
	_events.append({"type": "hand_grabbed", "by": who, "hand": mine, "with": ["their left hand", "their right hand", "desktop"][hand], "t": now})

## someone's hand closed on one of MY CABLES (not the plug — that's hand_grabbed): I feel it start and end (bug pass 2 #2)
var _cable_held := {}            ## "by:hand" -> [key, node]
func _feel_cable_grabs() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var seen := {}
	for k in Net.tugs:
		var t: Array = Net.tugs[k]
		if int(t[1]) != Net.self_id(): continue
		var kn: Array = body.cable_of(int(t[2]))
		if kn.is_empty(): continue
		seen[k] = kn
		if not _cable_held.has(k):
			var ra = Net._remotes.get(int(t[0]))
			_events.append({"type": "cable_grabbed", "by": ra.display_name if ra else "someone", "cable": kn[0], "node": kn[1], "t": now})
	for k in _cable_held:
		if not seen.has(k):
			var ra = Net._remotes.get(int(str(k).get_slice(":", 0)))
			_events.append({"type": "cable_released", "by": ra.display_name if ra else "someone", "cable": _cable_held[k][0], "t": now})
	_cable_held = seen

func _hand_release(side: String, why: String) -> void:
	var h = _hand_holds.get(side)
	if h == null: return
	_hand_holds.erase(side)
	_hand_pushed_t[side] = Time.get_unix_time_from_system()
	_events.append({"type": "hand_released", "by": h.who, "hand": _side_name(side), "why": why,
		"held_s": snappedf(Time.get_unix_time_from_system() - float(h.t0), 0.1), "shakes": int(h.rev) / 2, "t": Time.get_unix_time_from_system()})

## count their hand's up/down reversals (≥ SHAKE_M each); two = one shake ⇒ "handshake" (once per hold)
func _shake_track(side: String, h: Dictionary, p: Vector3) -> void:
	var y := p.y
	if int(h.dir) == 0:
		if y - float(h.ext) > SHAKE_M: h.dir = 1; h.ext = y
		elif float(h.ext) - y > SHAKE_M: h.dir = -1; h.ext = y
	elif int(h.dir) > 0:
		if y > float(h.ext): h.ext = y
		elif float(h.ext) - y > SHAKE_M: h.dir = -1; h.ext = y; _shake_rev(h)
	else:
		if y < float(h.ext): h.ext = y
		elif y - float(h.ext) > SHAKE_M: h.dir = 1; h.ext = y; _shake_rev(h)
	if not bool(h.shook) and int(h.rev) >= 2:
		h.shook = true
		_events.append({"type": "handshake", "by": h.who, "hand": _side_name(side), "t": Time.get_unix_time_from_system()})

func _shake_rev(h: Dictionary) -> void:          # a reversal counts toward a shake only in a quick run of them (pumping)
	var now := Time.get_ticks_msec() / 1000.0
	h.run = 1 if now - float(h.get("rev_t", -10.0)) > SHAKE_GAP_S else int(h.get("run", 0)) + 1
	h.rev_t = now
	if int(h.run) >= 2: h.rev = int(h.rev) + (2 if int(h.run) == 2 else 1)   # a lone slow reversal (drift) never counts

## FEELING things hit me: anything fast arriving at my eye / hands. The eye gets knocked (momentum).
func _sense_hits(delta: float) -> void:
	if delta <= 0.0: return
	if _prop_prev.size() > 300: _prop_prev.clear()
	var now := Time.get_unix_time_from_system()
	var pose := get_pose()
	var parts := {"eye": [pose["head"].origin, EYE_R, _vel], "left hand": [pose["left"].origin, HAND_R, _hand_v["L"]], "right hand": [pose["right"].origin, HAND_R, _hand_v["R"]]}
	for sd in ["U", "D"]: if _hand_at[sd] is Vector3: parts[("top" if sd == "U" else "bottom") + " hand"] = [_hand_at[sd], HAND_R, _hand_v[sd]]
	for pid in Props._props:
		var p = Props._props[pid]
		if p in _held.values(): _prop_prev.erase(pid); continue
		var pp: Vector3 = p.global_position
		if pp.distance_to(_pos) > 2.5: _prop_prev.erase(pid); continue
		var prev = _prop_prev.get(pid); _prop_prev[pid] = pp
		if prev == null: continue
		var pv: Vector3 = (pp - prev) / delta
		if pv.length() < 1.5: continue                                  # only things actually flying at me
		var rp := _prop_radius(p)
		for part in parts:
			var at: Vector3 = parts[part][0]
			var v: Vector3 = pv - parts[part][2]                         # relative to that part (my own push ≈ 0)
			if v.length() < 1.5: continue
			if pp.distance_to(at) > parts[part][1] + rp + 0.06 or v.dot(at - pp) <= 0.0: continue
			var key: String = str(pid) + part
			if now - float(_cool.get(key, 0.0)) < 0.6: continue
			_cool[key] = now
			var who := str(Net.names.get(p.owner_peer, "")) if p.owner_peer != 1 else ""
			_events.append({"type": "hit", "part": part, "by": "%s %s" % [p.material_name, p.shape_kind] + ((" thrown by " + who) if who != "" else ""),
				"kg": snappedf(p.mass, 0.01), "speed_mps": snappedf(v.length(), 0.1), "t": now})
			if part == "eye": _knock_v = (_knock_v + v * p.mass / EYE_KG * 0.6).limit_length(3.0)

## my top + bottom arms → everyone (only my body has them, so it's a small extra message instead of a pose change)
var _arms_t := 0.0
var _arms_was := false
func _send_arms(delta: float) -> void:
	_arms_t += delta
	if _arms_t < 0.1 or not Net.online(): return                       # 10 Hz — its own rate budget on the server
	var u = _hand_at["U"]; var d = _hand_at["D"]
	var active: bool = u is Vector3 or d is Vector3
	if not active and not _arms_was: return                             # both hanging free: nothing to say
	_arms_t = 0.0; _arms_was = active
	Net.iris_arms_up.rpc_id(1, u if u is Vector3 else Vector3.ZERO, u is Vector3, d if d is Vector3 else Vector3.ZERO, d is Vector3)

## ---------- being carried ----------
func _grip_point(c: Dictionary):
	var ra = Net._remotes.get(c.peer)
	if ra == null: return null
	if int(c.hand) == 2: return ra._head.global_transform * Vector3(0, 0, -1.1)      # a desktop hold: 1.1 m ahead
	return ra.hand_bodies[int(c.hand)].global_position

func _on_carry(by: int, on: bool, hand: int, vel: Vector3) -> void:
	var key := "%d:%d" % [by, hand]
	var who := str(Net.names.get(by, "someone"))
	if Net._remotes.has(by): who = str(Net._remotes[by].display_name)
	if on:
		var ok: bool = carry_allow.has("*") or carry_allow.has(who.to_lower())
		if not ok:
			Net.carry_reply.rpc_id(1, by, "Iris would rather not be picked up right now 🙂")
			_events.append({"type": "carry_refused", "by": who, "t": Time.get_unix_time_from_system()}); return
		var c := {"peer": by, "hand": hand, "off": Vector3.ZERO}
		var gp = _grip_point(c)
		if gp == null: return
		c.off = (_pos - gp).limit_length(0.3)
		_carriers[key] = c
		_events.append({"type": "picked_up", "by": who, "hand": ["left", "right", "desktop"][hand], "t": Time.get_unix_time_from_system()})
	elif _carriers.has(key):
		_carriers.erase(key)
		var cap := _carry_capacity()
		_knock_v = (vel * clamp((cap + (VR_HAND_LIFT if hand < 2 else DESK_LIFT)) / CARRIED_KG, 0.2, 1.0)).limit_length(8.0)
		_target = _pos; _stay_after_knock = true; _knock_by_hand = true   # thrown by someone: I stay where I land (no settle)
		_events.append({"type": "put_down" if vel.length() < 1.5 else "thrown", "by": who, "speed_mps": snappedf(_knock_v.length(), 0.1), "t": Time.get_unix_time_from_system()})

func _carry_capacity() -> float:
	var per := {}                                                   # one person: one hand 16, both hands 38 (Strength)
	for k in _carriers:
		var c: Dictionary = _carriers[k]
		per[c.peer] = DESK_LIFT if (int(c.hand) == 2 or per.has(c.peer)) else VR_HAND_LIFT     # 2nd hand of the same person ⇒ both hands' worth
	var cap := 0.0
	for p in per: cap += per[p]
	return cap

## carried: my hover holds ¾ of my 42 kg, so one hand lifts me (10-26); only a weaker-than-10.5 kg grip just drags me
func _carried_motion(delta: float) -> Vector3:
	var pt := Vector3.ZERO; var n := 0
	for k in _carriers.keys():
		var gp = _grip_point(_carriers[k])
		if gp == null: _carriers.erase(k); continue
		pt += gp + _carriers[k].off; n += 1
	if n == 0: return Vector3.ZERO
	pt /= n
	var cap := _carry_capacity()
	var k: float = clamp(cap / CARRIED_KG, 0.15, 1.0)              # heavier than they can manage = I lag (my hover helps: CARRIED_KG)
	var m: Vector3 = (pt - _pos) * min(1.0, 20.0 * delta * k)        # (10-31: 10 → 20/s — half the chase lag everyone else sees)
	if cap < CARRIED_KG: m.y = min(m.y, 0.0)                        # can't lift me — only drag (or lower) me
	return m.limit_length(6.0 * delta)

func _nocktest(at: Vector3, draw: float) -> void:
	var bw = Props._props.get("range_bow_1"); var arrow = Props._props.get("range_arrow_0")
	var hand := Node3D.new(); get_parent().add_child(hand)
	var fwd := (at - _pos).normalized()
	bw.freeze = true; bw.held_by_test = true
	bw.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), _pos + fwd * 0.6)     # bow −Z toward the target
	arrow.freeze = true
	var nk: Vector3 = bw.nock_world()
	arrow.global_transform = Transform3D(Basis.looking_at(Vector3.UP.cross(fwd).normalized(), Vector3.UP).rotated(Vector3.UP.cross(fwd).normalized(), 0.0), nk)
	# shaft along +Y in arrow space with the nock at +Y: point −Y (the tip) along fwd
	var y := -fwd; var x := y.cross(Vector3.UP).normalized(); var z := x.cross(y)
	arrow.global_transform = Transform3D(Basis(x, y, z), nk - y * 0.39 + (-fwd) * 0.0)
	arrow.global_position += (nk - arrow.nock_point())
	hand.global_position = nk
	var ok: bool = bw.try_nock_item(arrow, hand)
	_events.append({"type": "nocktest", "nocked": ok, "arrow_home": arrow.global_position.distance_to(arrow.home.origin) < 0.01})
	if not ok: hand.queue_free(); return
	for k in 30:                                                   # pull back over half a second
		await get_tree().physics_frame
		hand.global_position = nk - fwd * (draw * (k + 1) / 30.0)
	await get_tree().create_timer(0.2).timeout
	bw.vr_release()
	_events.append({"type": "nocktest_fired", "loaded_after": bw.loaded})
	hand.queue_free(); bw.held_by_test = false

## OFFLINE TESTS ONLY: a REAL XR Tools pickup on a stand-in controller grabs a prop (the VR physics-hold path) and
## walks it along a path: [x, y, z, secs] moves the hand; secs = 0 teleports the whole rig (origin) by that offset
func _holdtest(pid: String, path: Array, throw_v: Vector3, two_hands := false, grip := Vector3.INF) -> void:
	var p = Props._props.get(pid)
	var org := XROrigin3D.new(); get_parent().add_child(org)
	var ctl := XRController3D.new(); ctl.tracker = "right_hand"; org.add_child(ctl)
	var pk = preload("res://scripts/prop.gd").stand_in_pickup()   # (fix9a-1124) a real-sized hand, not XR Tools' 0.3 m default
	pk.ranged_enable = false
	ctl.add_child(pk)
	ctl.global_position = p.global_position + Vector3(0, 0.04, 0) if grip == Vector3.INF else grip
	await get_tree().physics_frame
	pk._pick_up_object(p)
	var org2: XROrigin3D = null
	if two_hands:                                                   # a second real pickup grabs it too (two-handed)
		var ctl2 := XRController3D.new(); ctl2.tracker = "left_hand"; org.add_child(ctl2)
		var pk2 = preload("res://scripts/prop.gd").stand_in_pickup()   # (fix9a-1124) a real-sized hand, not XR Tools' 0.3 m default
		pk2.ranged_enable = false; ctl2.add_child(pk2)
		ctl2.global_position = p.global_position + Vector3(0.15, 0.04, 0)
		await get_tree().physics_frame
		pk2._pick_up_object(p)
		ctl2.set_meta("follow", ctl2.global_position - ctl.global_position)
		org2 = org; org.set_meta("ctl2", ctl2)
	_events.append({"type": "holdtest_grab", "two": p._grab_driver != null and p._grab_driver.secondary != null, "held": p.is_picked_up(), "phys": p.get("phys_hold"), "kg": snappedf(p.mass, 0.01), "at": p.global_position})
	for st in path:
		var to := Vector3(st[0], st[1], st[2]); var secs: float = float(st[3])
		if secs <= 0.0:
			org.global_position += to
			await get_tree().physics_frame; await get_tree().physics_frame
			_events.append({"type": "holdtest_jump", "hand": ctl.global_position, "prop": p.global_position, "gap": snappedf(p.hold_gap, 0.001)})
			continue
		var from := ctl.global_position; var n := int(max(1.0, secs * 90.0))
		for k in n:
			await get_tree().physics_frame
			ctl.global_position = from.lerp(to, float(k + 1) / n)
			if org.has_meta("ctl2"): org.get_meta("ctl2").global_position = ctl.global_position + org.get_meta("ctl2").get_meta("follow")
		for k in 40: await get_tree().physics_frame
		_events.append({"type": "holdtest_at", "hand": ctl.global_position, "prop": p.global_position, "gap": snappedf(p.hold_gap, 0.001),
			"strain": snappedf(p.strain, 0.01), "held": p.is_picked_up(), "tilt": snappedf(rad_to_deg(p.global_basis.y.angle_to(Vector3.UP)), 0.1)})
	if org.has_meta("ctl2"):
		var pk2 = org.get_meta("ctl2").get_child(0)
		if p.is_picked_up(): p.let_go(pk2, Vector3.ZERO, Vector3.ZERO)
		pk2.picked_up_object = null
	if p.is_picked_up():
		p.let_go(pk, throw_v, Vector3.ZERO); pk.picked_up_object = null
		await get_tree().physics_frame
		_events.append({"type": "holdtest_throw", "asked": throw_v.length(), "got": snappedf(p.linear_velocity.length(), 0.01), "phys_after": p.get("phys_hold")})
	org.queue_free()

## (bowfix-1114, xr/bow2 B1a "the right hand takes the bow" red since 11-13) a real FunctionPickup on a stand-in right controller,
## the prop floated `dist` in front of its grab sphere exactly as xr_probe "place" does; after a few physics ticks: everything in
## its grab sphere, each one's can_pick_up, and what the pickup would take (_get_closest_grab) → event "pickprobe"
func _pickprobe(pid: String, dist: float, origin: Vector3) -> void:
	var p = Props._props.get(pid)
	if p == null: _events.append({"type": "pickprobe", "error": "no prop " + pid}); return
	var org := XROrigin3D.new(); get_parent().add_child(org); org.global_position = origin
	var ctl := XRController3D.new(); ctl.tracker = "right_hand"; org.add_child(ctl)
	var pk = preload("res://scripts/prop.gd").stand_in_pickup()   # (fix9a-1124) a real-sized hand, not XR Tools' 0.3 m default
	pk.ranged_enable = false; ctl.add_child(pk)
	ctl.position = Vector3(0.2, 1.1, -0.35)
	await get_tree().physics_frame
	var gs: float = p.gravity_scale; p.gravity_scale = 0.0
	p.freeze = false; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	var at: Vector3 = pk.get("_grab_area").global_position if pk.get("_grab_area") else ctl.global_position
	p.global_position = at + ctl.global_basis * Vector3(-dist, 0, 0)
	for k in 6: await get_tree().physics_frame
	var near := []
	for o in pk._object_in_grab_area:
		near.append({"id": str(o.get("prop_id")), "can": o.can_pick_up(pk), "d_origin": snappedf(pk.global_position.distance_to(o.global_position), 0.001),
			"surf": snappedf(o.grab_dist(pk.global_position), 0.001) if o.has_method("grab_dist") else -1.0,
			"ext": (o._extent_sizes() if o.has_method("_extent_sizes") else Vector3.ZERO)})
	var best = pk._get_closest_grab()
	_events.append({"type": "pickprobe", "prop": pid, "at": p.global_position, "pickup": pk.global_position, "near": near,
		"takes": str(best.get("prop_id")) if best else "", "max_d2": pk.MAX_GRAB_DISTANCE2, "grab_r": pk.grab_distance})
	p.gravity_scale = gs
	org.queue_free()

## HELD vs HELD (field test P0 10-26 "two held objects phase through each other"): two real XR Tools pickups each hold a
## prop (physical hold), 0.6 m apart; both hands then move to the SAME point over 1 s. Reports the closest the two props'
## centres got and whether both are still held. Phasing ⇒ ~0; colliding ⇒ ≥ the props' half-sizes summed.
func _heldpair(ida: String, idb: String) -> void:
	var pa = Props._props.get(ida); var pb = Props._props.get(idb)
	var org := XROrigin3D.new(); get_parent().add_child(org)
	var mid: Vector3 = _pos + Vector3(0, 0.6, -1.2)
	var ctls := []
	for k in 2:
		var ctl := XRController3D.new(); ctl.tracker = "left_hand" if k == 0 else "right_hand"; org.add_child(ctl)
		var pk = preload("res://scripts/prop.gd").stand_in_pickup()   # (fix9a-1124) a real-sized hand, not XR Tools' 0.3 m default
		pk.ranged_enable = false; ctl.add_child(pk)
		var p = pa if k == 0 else pb
		var at: Vector3 = mid + Vector3(-0.3 if k == 0 else 0.3, 0, 0)
		p.freeze = false; p.global_position = at; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		ctl.global_position = at + Vector3(0, 0.04, 0)
		await get_tree().physics_frame
		pk._pick_up_object(p)
		ctls.append([ctl, pk, at + Vector3(0, 0.04, 0)])
	for k in 20: await get_tree().physics_frame
	var closest := 9.0
	var n := 90
	for k in n:
		await get_tree().physics_frame
		var f := float(k + 1) / n
		for j in 2: (ctls[j][0] as Node3D).global_position = (ctls[j][2] as Vector3).lerp(mid + Vector3(0, 0.04, 0), f)
		closest = min(closest, pa.global_position.distance_to(pb.global_position))
	for k in 30:
		await get_tree().physics_frame
		closest = min(closest, pa.global_position.distance_to(pb.global_position))
	_events.append({"type": "heldpair", "closest": snappedf(closest, 0.001), "held_a": pa.is_picked_up(), "held_b": pb.is_picked_up(),
		"phys": [pa.get("phys_hold"), pb.get("phys_hold")]})
	for j in 2:
		var p = pa if j == 0 else pb
		if p.is_picked_up(): p.let_go(ctls[j][1], Vector3.ZERO, Vector3.ZERO); ctls[j][1].picked_up_object = null
	org.queue_free()

## a blade's sharp parts (pierce.gd): the point's state at the top level, each edge under its name (tests)
## (bug pass 7) what Jolt actually uses: COM (body-local) + the principal inverse inertia — a tighter collider must not move them
func _mass_props(pq) -> Dictionary:
	var st := PhysicsServer3D.body_get_direct_state(pq.get_rid())
	if st == null: return {}
	var ii: Basis = pq.global_basis.inverse() * st.inverse_inertia_tensor * pq.global_basis
	return {"com_local": _v3(pq.global_basis.inverse() * st.center_of_mass), "inv_inertia_diag": _v3(Vector3(ii.x.x, ii.y.y, ii.z.z)), "mode": pq.center_of_mass_mode, "inertia_prop": _v3(pq.inertia)}

func _pierce_state(p) -> Dictionary:
	var out := {}
	for pn in p.get_children():
		if not pn.is_in_group("pierce"): continue
		if str(pn.name) == "Pierce": out.merge(pn.state())
		else: out[str(pn.name)] = pn.state()
	return out

## something I hold is being deleted (a build piece removed, a prop reset): let go of it in every hand
func release_prop(p) -> void:
	for side in SIDES:
		if _held[side] == p:
			_held[side] = null; _held_rot[side] = null
			_events.append({"type": "released", "side": side, "why": "removed"})
	if is_instance_valid(p) and p.get("desktop_held") == true:
		p.desktop_held = false                                     # (was left set ⇒ my copy stayed a free body forever; #6)
		if Props.coop: Props.local_released(p, -1)
		Props._apply_owner(p, p.owner_peer)

## OFFLINE TESTS ONLY: a stand-in player capsule (layer PLAYER_BODY, like the desktop/VR bodies) walks at `speed`
## into a prop for `secs` using Strength.push_props — reports how fast the prop went and how far
func _pushtest(pid: String, speed: float, secs: float) -> void:
	var p = Props._props.get(pid)
	var cb := CharacterBody3D.new(); cb.collision_layer = Layers.PLAYER_BODY; cb.collision_mask = Layers.WORLD | Layers.PROPS
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.7; cs.shape = cap; cs.position = Vector3(0, 0.85, 0)
	cb.add_child(cs); get_parent().add_child(cb)
	var floor_y: float = p.global_position.y - 0.25
	var start: Vector3 = p.global_position + Vector3(-1.2, 0, 0); start.y = max(floor_y, 0.0)
	cb.global_position = start   # tp-guard: not-player (a test capsule)
	var p0: Vector3 = p.global_position; var vmax := 0.0
	for k in int(secs * 60.0):
		await get_tree().physics_frame
		cb.velocity = Vector3(speed, cb.velocity.y - 9.8 / 60.0, 0)
		var want := cb.velocity
		cb.move_and_slide()
		Strength.push_props(cb, want, 1.0 / 60.0, null)
		vmax = max(vmax, p.linear_velocity.length())
	await get_tree().create_timer(0.8).timeout
	_events.append({"type": "pushtest", "prop": pid, "kg": snappedf(p.mass, 0.01), "vmax": snappedf(vmax, 0.01), "moved": snappedf(p.global_position.distance_to(p0), 0.01), "player_moved": snappedf(cb.global_position.distance_to(start), 0.01)})
	cb.queue_free()

func _bowtest(at: Vector3) -> void:
	var bw = Props._props.get("range_bow_0")
	bw.desktop_held = true; bw.desktop_draw_start()
	await get_tree().create_timer(1.3).timeout
	bw.desktop_fire(_pos, (at - _pos).normalized()); bw.desktop_held = false

## ---------- a head pat ----------
func _pat(ra) -> void:
	_chess_busy = true
	var hp: Vector3 = ra._head.global_position
	var away := Vector3(_pos.x - hp.x, 0, _pos.z - hp.z)
	away = away.normalized() if away.length() > 0.05 else Vector3.BACK
	_close = true; _speed = 0.0
	_target = hp + away * 0.45 + Vector3(0, 0.2, 0)
	_look_at = hp; _look_set = true
	await _wait_until(func(): return _pos.distance_to(_target) < 0.12, 8.0)
	_hand_ignore["R"] = [ra._body]                       # their standing capsule would stop my hand above their hair
	for i in 3:
		hp = ra._head.global_position
		await _hand_to("R", hp + Vector3(0, 0.22, 0), 1.2)
		await _hand_to("R", hp + Vector3(0, 0.15, 0), 0.8)      # resting on top of the head (r ≈ 0.12 + my 0.035 clamp)
	await _hand_to("R", ra._head.global_position + Vector3(0, 0.3, 0), 1.0)
	_hand_ignore["R"] = []; _hands["R"] = null; _close = false; _look_set = false
	_chess_busy = false
	_events.append({"type": "patted", "who": str(ra.display_name), "t": Time.get_unix_time_from_system()})

## ---------- playing chess with my own hands ----------
var _chess_busy := false
func _chess_move(cs, fr: String, to: String) -> void:
	_chess_busy = true
	var why: String = await _chess_steps(cs, fr, to)
	_chess_busy = false
	for side in SIDES: _hands[side] = null
	_speed = 0.0
	_events.append({"type": "chess_done" if why == "" else "chess_failed", "move": fr + "-" + to, "why": why, "t": Time.get_unix_time_from_system()})

func _wait_until(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if cond.call(): return true
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	return false

func _hand_to(side: String, at: Vector3, secs := 2.5) -> void:
	_hands[side] = at; _hand_push[side] = false
	await _wait_until(func(): return _hand_at[side] is Vector3 and (_hand_at[side] as Vector3).distance_to(at) < 0.04, secs)
	var held = _held[side]
	if held and is_instance_valid(held):                 # what I carry lags behind the hand: wait for IT, not just the hand
		await _wait_until(func(): return held.global_position.distance_to(_hand_at[side]) < 0.02 and held.linear_velocity.length() < 0.15, 1.5)
	await get_tree().create_timer(0.15).timeout          # let it settle (a slid/blocked hand stops short — that's fine)

func _chess_steps(cs, fr: String, to: String) -> String:
	var piece = cs._by_id[cs._occ[fr]]
	var victim = cs._by_id[cs._occ[to]] if cs._occ.has(to) else null
	var up := Vector3(0, 0.16, 0)
	var mid: Vector3 = (cs.square_world(fr) + cs.square_world(to)) * 0.5
	_target = mid + Vector3(0, 0.62, 0); _close = false; _push = false
	_look_at = mid; _look_set = true
	await _wait_until(func(): return _pos.distance_to(_target) < 0.1, 10.0)
	if victim:                                         # a capture: lift theirs off and set it beside the board
		if not await _lift(victim, "L"): return "couldn't get hold of the piece on %s" % to
		var spot: Vector3 = cs.graveyard_spot(_pos)
		await _hand_to("L", spot + Vector3(0, 0.16, 0))
		await _hand_to("L", spot + Vector3(0, 0.025, 0))
		_handle({"cmd": "release", "side": "L"}); _hands["L"] = null
		await get_tree().create_timer(0.4).timeout
	if not await _lift(piece, "R"): return "couldn't get hold of my piece on %s" % fr
	await _hand_to("R", cs.square_world(to) + up)
	await _hand_to("R", cs.square_world(to) + Vector3(0, 0.03, 0))
	_handle({"cmd": "release", "side": "R"})
	await get_tree().create_timer(0.5).timeout
	_hands["R"] = cs.square_world(to) + Vector3(0, 0.3, 0)    # hand up and away so it doesn't nudge the piece
	if not await _wait_until(func(): return cs._occ.get(to, "") == piece.prop_id, 4.0):
		return "the piece didn't settle on %s" % to
	return ""

func _lift(p, side: String) -> bool:
	await _hand_to(side, p.global_position + Vector3(0, 0.2, 0), 2.0)       # come down on it from above
	var r := _handle({"cmd": "grab", "side": side, "prop": p.prop_id})
	if not r.get("ok", false): return false
	if not await _wait_until(func(): return _held[side] == p, 3.0): return false
	await _hand_to(side, p.global_position + Vector3(0, 0.16, 0), 1.5)
	return true

## let a released thing collide with my hands again only once they're clear of it
func _unclamp_later(p) -> void:
	await _wait_until(func(): return not is_instance_valid(p) or _held["L"] == p or _held["R"] == p or _clear_of_hands(p), 3.0)
	if not is_instance_valid(p) or _held["L"] == p or _held["R"] == p: return
	for rid in _self_rids: PhysicsServer3D.body_remove_collision_exception(p.get_rid(), rid)

func _clear_of_hands(p) -> bool:
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = HAND_R + 0.02
	q.shape = sh; q.collision_mask = Layers.PROPS | Layers.HELD
	for side in SIDES:
		if not (_hand_at[side] is Vector3): continue
		q.transform = Transform3D(Basis(), _hand_at[side])
		for h in get_world_3d().direct_space_state.intersect_shape(q, 8):
			if h.collider == p: return false
	return true

## why I may not pick this up ("" = I may)
func _cant_grab(p) -> String:
	if p.fixed: return "it's fixed in place (a build) — unfix it first"
	if Net.online() and p.owner_peer != 1 and p.owner_peer != Props.my_id() \
			and not (Props.coop and (not Props.holders.has(p.prop_id) or str(p.share) != "none")):     # (coopgrab) JOIN a shared hold / CATCH a throw
		return "%s has it (in their hands or still flying) — I don't take things from people" % str(Net.names.get(p.owner_peer, "someone"))
	if p.mass > TWO_HAND_KG and not (Props.coop and Net.online()): return "%.1f kg — too heavy even with both hands (I can lift %.0f kg)" % [p.mass, TWO_HAND_KG]
	return ""

func _weight_note(p) -> String:
	if p.mass <= MY_LIFT_KG: return ""
	return "%.0f kg — I need BOTH hands on it to lift it (one hand: I can only drag it)" % p.mass

var _grab_off := {}               ## prop -> the point I'm holding it by (its own frame)
const HAND_IDX := {"L": 0, "R": 1, "U": 2, "D": 3}    ## (coopgrab) my hands as the server's holder set counts them
## (coopgrab) the server took hand `hand` off `p` (pulled out / glue / a broken state)
## (coopgrab step 4) the server's word on a shared lift ("3 of 8 hands' worth — keep pulling")
func coop_notice(p, txt: String) -> void:
	_events.append({"type": "coop_notice", "prop": p.prop_id, "text": txt, "t": Time.get_unix_time_from_system()})
## (co-op step 6 R1) the string I was drawing got away (slipped / the bow dropped / refused)
func coop_string_lost(p, why: String) -> void:
	_events.append({"type": "string_lost", "prop": p.prop_id, "why": why, "t": Time.get_unix_time_from_system()})
var _ranged := {}                 ## (coopgrab tests) side -> true: this hand's next grab goes up as a RANGED one (mp/steal S4)
func coop_grip_lost(p, hand: int, why: String) -> void:
	for side in SIDES:
		if _held[side] == p and HAND_IDX[side] == hand:
			_held[side] = null; _held_rot[side] = null
			_events.append({"type": "grip_lost", "side": side, "prop": p.prop_id, "why": why, "t": Time.get_unix_time_from_system()})
	var still := false
	for side in SIDES: if _held[side] == p: still = true
	if not still and p.get("desktop_held") == true:
		p.desktop_held = false; _unclamp_later(p); Props._apply_owner(p, p.owner_peer)
func _take(side: String, p) -> void:
	p.desktop_held = true; p.freeze = false; Props.local_grabbed(p, HAND_IDX.get(side, 1), _ranged.get(side, false)); _held[side] = p
	_ranged.erase(side)
	_grab_off[p] = p.global_transform.affine_inverse() * _hand_pos(side)     # where I took hold (hinged things are pulled there)
	for rid in _self_rids: PhysicsServer3D.body_add_collision_exception(p.get_rid(), rid)   # held in the clamp, not fighting it
	_hands[side] = _hand_pos(side)                                                          # hold it where I caught it

## a reach in progress: close the hand when it touches; give up after a while (blocked / it moved away)
func _tick_reach() -> void:
	for side in SIDES:
		var rc = _reaching[side]
		if rc == null: continue
		var p = rc.p
		if not is_instance_valid(p): _reaching[side] = null; continue
		var why := _cant_grab(p)
		var hp: Vector3 = _hand_pos(side)
		if why == "" and _hand_on(hp, p):
			_reaching[side] = null; _take(side, p)
			_events.append({"type": "grabbed", "part": side + " hand", "prop": p.prop_id, "kg": snappedf(p.mass, 0.01), "t": Time.get_unix_time_from_system()})
		elif why != "" or Time.get_ticks_msec() > int(rc.until):
			_reaching[side] = null
			# (hm1fix-1114) a timeout says HOW it missed: the hand's gap to the thing + how far the thing moved since the reach began
			# (mp/holdposemp HM1 red 2/3 on a bare "blocked, or it moved" — no way to tell a short arm from a nudged mug)
			# (the hand's distance to the thing's CENTRE — _prop_radius is a flat 0.3 for a prop with parts, a mug's handle) + what the
			# hand sphere overlaps right now (layer:name) — a hand stopped by the table vs by another body vs by nothing
			var gap: float = hp.distance_to(p.global_position)
			var moved: float = p.global_position.distance_to(rc.get("at0", p.global_position))
			var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = HAND_R + 0.06
			q.shape = sh; q.transform = Transform3D(Basis(), hp); q.collision_mask = 0xFFFFFFFF
			var near := []
			for h in get_world_3d().direct_space_state.intersect_shape(q, 8):
				if h.collider is CollisionObject3D: near.append("%d:%s" % [(h.collider as CollisionObject3D).collision_layer, str(h.collider.name)])
			_events.append({"type": "grab_failed", "part": side + " hand", "prop": p.prop_id, "gap": snappedf(gap, 0.01), "moved": snappedf(moved, 0.01),
				"hand": hp, "at": p.global_position, "target": _hands[side], "near": near, "layer": p.collision_layer,
				"why": why if why != "" else "couldn't get my hand on it (blocked, or it moved) — hand %.2f m from its centre, it moved %.2f m, the hand touches %s" % [gap, moved, near], "t": Time.get_unix_time_from_system()})

## my hand is ON a thing = a slightly fat hand sphere touches its collider (works for any shape/size)
func _hand_on(hp: Vector3, p) -> bool:
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = HAND_R + 0.06
	q.shape = sh; q.transform = Transform3D(Basis(), hp); q.collision_mask = Layers.PROPS | Layers.HELD
	for h in get_world_3d().direct_space_state.intersect_shape(q, 16):
		if h.collider == p: return true
	return false

func _prop_radius(p) -> float:
	if not p.parts.is_empty(): return 0.3
	match p.shape_kind:
		"sphere": return p.size.x
		"cylinder": return max(p.size.x, p.size.y * 0.5)
	return p.size.length() * 0.5

func _note_block(part: String, col) -> void:
	var what := "a wall"
	if col is RigidBody3D and "prop_id" in col:
		what = "%s %s (%.1f kg)%s" % [col.material_name, col.shape_kind, col.mass, " — too heavy to shove" if col.mass > PUSH_KG else " — I only move things on purpose (push)"]
	elif col and col.get_parent() and "display_name" in col.get_parent():
		what = str(col.get_parent().display_name) + ("'s hand" if col.is_in_group("remote_hand") else "")
	var now := Time.get_unix_time_from_system()
	_last_block = {"what": what, "t": now, "part": part}
	var key := part + "|" + what
	if now - float(_block_seen.get(key, 0.0)) < 3.0: _block_seen[key] = now; return
	_block_seen[key] = now
	if _block_seen.size() > 64: _block_seen.clear()
	_events.append({"type": "blocked", "part": part, "by": what, "t": now})

## (tf7b-1116) is p a spot my hand's collider fits without touching the world / a prop (a snap there shoves nothing)
func _hand_free_at(p: Vector3, ign: Array = []) -> bool:
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = _hand_shape; q.transform = Transform3D(Basis(), p)
	q.collision_mask = Layers.WORLD | Layers.PROPS
	var excl: Array[RID] = _self_rids.duplicate()
	for x in ign: if x is CollisionObject3D: excl.append((x as CollisionObject3D).get_rid())
	for hp in _held.values(): if hp and is_instance_valid(hp): excl.append(hp.get_rid())
	q.exclude = excl
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _inside(at: Vector3) -> String:
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new(); sh.radius = EYE_R * 0.9
	q.shape = sh; q.transform = Transform3D(Basis(), at); q.collision_mask = Layers.WORLD; q.exclude = _self_rids
	var hits := space.intersect_shape(q, 1)
	if not hits.is_empty():
		var c = hits[0].collider
		return ("inside " + str(c.get_parent().display_name)) if c and c.get_parent() and "display_name" in c.get_parent() else "inside something solid"
	# hollow (trimesh) things — columns, the architrave — are one-sided skins: from outside a ray coming IN
	# hits the skin, from inside a ray going OUT hits nothing. Enclosed that way on ≥3 of 6 sides = inside.
	var enclosed := 0
	for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.UP, Vector3.DOWN]:
		var inq := PhysicsRayQueryParameters3D.create(at + d * 4.0, at, Layers.WORLD); inq.exclude = _self_rids
		var outq := PhysicsRayQueryParameters3D.create(at, at + d * 4.0, Layers.WORLD); outq.exclude = _self_rids
		if not space.intersect_ray(inq).is_empty() and space.intersect_ray(outq).is_empty(): enclosed += 1
	return "inside something solid" if enclosed >= 3 else ""

func _aimed_at(from: Vector3, v: Vector3) -> String:
	if v.length() < 0.1: return ""
	for id in Net._remotes:
		var to: Vector3 = Net._remotes[id]._head.global_position - from
		if to.length() < 15.0 and v.normalized().dot(to.normalized()) > cos(deg_to_rad(20.0)): return str(Net._remotes[id].display_name)
	return ""

## FEELING: someone's hand (or a moving prop) meeting my eye / hands / arms.
func _sense_touch() -> void:
	var parts := {"eye": get_pose()["head"].origin, "left hand": get_pose()["left"].origin, "right hand": get_pose()["right"].origin}
	for sd in ["U", "D"]: if _hand_at[sd] is Vector3: parts[("top" if sd == "U" else "bottom") + " hand"] = _hand_at[sd]
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		if rh.get_meta("avatar") == body: continue
		for part in parts:
			var key := "%d|%s" % [rh.get_instance_id(), part]
			var g: float = float(hand_contact(rh, parts[part], EYE_COL_R if part == "eye" else HAND_COL_R)[0])   # real contact
			# TOUCH GRADES (Zeke 10-26: "if I just tap your hand it shouldn't seem like I'm hurting you"): HOW it arrived —
			# closing speed of their hand, which part of it (their shown gesture), and gentle sliding = a caress
			var who = rh.get_meta("avatar")
			var hv: Vector3 = who.hand_vel[int(rh.get_meta("index", 0))] if who and "hand_vel" in who else Vector3.ZERO
			var nrm: Vector3 = (parts[part] - rh.global_position).normalized()
			var vn: float = hv.dot(nrm); var vt: float = (hv - nrm * vn).length()
			if g < TOUCH_GAP:
				var by: String = str(who.display_name) if who and "display_name" in who else "someone"
				if not _touching.has(key):
					var gest: Array = who.body.gesture if who and who.get("body") and "gesture" in who.body else [0, 0]
					var area: String = TouchGrade.area_of(int(gest[mini(int(rh.get_meta("index", 0)), 1)]))
					var grade: String = TouchGrade.arrival(maxf(vn, 0.0), area)
					_touching[key] = {"t": 0.0, "next": 0.0}
					_events.append({"type": "touch", "grade": grade, "speed": snappedf(maxf(vn, 0.0), 0.01), "with": area, "part": part, "by": by, "gap_m": snappedf(g, 0.001), "t": Time.get_unix_time_from_system()})
				else:
					var c: Dictionary = _touching[key]
					c.t = float(c.t) + 1.0 / Engine.physics_ticks_per_second; c.next = float(c.next) - 1.0 / Engine.physics_ticks_per_second
					if TouchGrade.is_caress(vt, vn, float(c.t)) and float(c.next) <= 0.0:
						c.next = 1.5                                 # one 'caress' per stroke-ish, not a flood
						_events.append({"type": "touch", "grade": "caress", "speed": snappedf(vt, 0.01), "with": "palm", "part": part, "by": by, "gap_m": snappedf(g, 0.001), "t": Time.get_unix_time_from_system()})
			elif _touching.has(key) and g > TOUCH_OFF: _touching.erase(key)   # hysteresis: one touch, not a flicker
	if _events.size() > 50: _events = _events.slice(-50)

# ---------- control socket ----------
func _serve() -> void:
	while _server.is_listening() and _server.is_connection_available():   # (armwait-1111: not listening until fully built)
		var c := _server.take_connection(); c.set_no_delay(true); _peers.append([c, ""])
	for pr in _peers.duplicate():
		var c: StreamPeerTCP = pr[0]; c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED: _peers.erase(pr); continue
		var n := c.get_available_bytes()
		if n > 0: pr[1] += c.get_utf8_string(n)
		while "\n" in pr[1]:
			var line: String = pr[1].get_slice("\n", 0); pr[1] = pr[1].substr(line.length() + 1)
			var req = JSON.parse_string(line)
			var res: Dictionary = _handle(req) if req is Dictionary else {"ok": false, "error": "bad json"}
			c.put_data((JSON.stringify(res) + "\n").to_utf8_buffer())

## (tests, netsafe-1106) stream prop `p`'s state at velocity `v` for `secs` (20 Hz, moving along it) — what a cheating owner sends
func _forge_fling(p: Node, v: Vector3, secs: float) -> void:
	var xf: Transform3D = p.global_transform
	var t0 := Time.get_ticks_msec() / 1000.0
	var t := 0.0
	Props.test_mute[p.prop_id] = true                    # my real copy's stream would interleave with the forged one
	while t < secs and is_instance_valid(p):
		Props.states_up.rpc_id(1, [[p.prop_id, xf, v, Vector3.ZERO, Time.get_ticks_msec() / 1000.0]])
		await get_tree().create_timer(0.05).timeout
		var dt := Time.get_ticks_msec() / 1000.0 - t0 - t
		t += dt; xf.origin += v * dt
	Props.test_mute.erase(p.prop_id)

func _arr(v: Vector3) -> Array: return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

static func _is_vec(a) -> bool:
	if not (a is Array) or a.size() != 3: return false
	for c in a:
		if not (c is float or c is int) or not is_finite(float(c)): return false
	return true

const _REL_DIRS := {"forward": Vector3(0, 0, -1), "ahead": Vector3(0, 0, -1), "fwd": Vector3(0, 0, -1), "back": Vector3(0, 0, 1),
	"backward": Vector3(0, 0, 1), "backwards": Vector3(0, 0, 1), "left": Vector3(-1, 0, 0), "right": Vector3(1, 0, 0),
	"up": Vector3(0, 1, 0), "down": Vector3(0, -1, 0)}
const REL_MAX_M := 50.0
## (solid9-1123, DK-9-T) a move target: [x,y,z] → that point; "back 3" / "forward 2.5 m" / "left 1" / "up 2" (several joined by
## "and"/"," add up) → that step from `me` along my FACING (yaw: forward = (−sin, 0, −cos), the convention _yaw is turned with);
## anything else → a String = the refusal. Pure (harness unit/hazards_unit.gd R1–R4).
static func move_target(to, me: Vector3, yaw: float):
	if _is_vec(to): return Vector3(float(to[0]), float(to[1]), float(to[2]))
	if not (to is String) or str(to).strip_edges() == "":
		return "move needs to=[x,y,z] or a step like \"back 3\" / \"forward 2\" / \"left 1.5\" / \"up 2\", got %s" % str(to)
	var b := Basis(Vector3.UP, yaw)
	var off := Vector3.ZERO
	var parts := str(to).to_lower().replace(" and ", ",").split(",", false)
	var re := RegEx.create_from_string("^\\s*(forward|ahead|fwd|backwards|backward|back|left|right|up|down)\\s+([0-9]*\\.?[0-9]+)\\s*(m|metres?|meters?)?\\s*$")
	for part in parts:
		var m := re.search(part)
		if m == null:
			return "move to=%s: I understand [x,y,z] or steps like \"back 3\", \"forward 2\", \"left 1.5\", \"up 2\" (metres, from where I face)" % str(to)
		var n := float(m.get_string(2))
		if n > REL_MAX_M: return "move to=%s: a relative step is at most %d m" % [str(to), int(REL_MAX_M)]
		off += b * (_REL_DIRS[m.get_string(1)] * n)
	return me + off

func _vec(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() == 3 else Vector3.ZERO

func _save_frame(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img: img.save_jpg(path, 0.85)
	print("[iris] frame saved ", path)

## (bugreport-1105) test inputs for "bugreport": a log of n bytes ending "BUGLOG-END", a 1280×720 picture with detail
static func _test_log(n: int) -> String:
	var line := "[test] filler line for the bug report log cap 0123456789 abcdefghijklmnopqrstuvwxyz\n"
	var end := "BUGLOG-END\n"
	var s := "BUGLOG-START\n" + line.repeat(maxi(0, (n - 24) / line.length()))
	return s + end

static func _test_image() -> Image:
	var img := Image.create(1280, 720, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	for y in 720:
		for x in 1280:
			img.set_pixel(x, y, Color(x / 1280.0, y / 720.0, 0.5 + 0.3 * sin(x * 0.05) * cos(y * 0.07) + rng.randf() * 0.1))
	return img

## (fasttest2-1113) the world reset (test_reset.gd) exists only for the harness's offline bot: started with --bot, the env
## IRIS_TEST_RESET=1 (run.sh sets it; no player build or my live body does), and never while online (a live world refuses)
var _treset = null
func _test_reset_allowed() -> bool:
	return OS.get_environment("IRIS_TEST_RESET") == "1" and Net.arg("bot") != "" and not Net.online()

func _handle(r: Dictionary) -> Dictionary:
	for k in ["to", "at"]:                                             # (fix9d2) OFFLINE (suites): a target at the OLD temple site = a stale test spot
		if not Net.online() and TempleSite.stale(r.get(k)) and not r.get("old_site_ok", false) and r.get("cmd") != "cloth_lab":   # (online = my live body may walk the avenue there; f9dm: the cloth lab's `at` is LAB-frame, not a world spot — textile hung on the refusal)
			return {"ok": false, "error": "%s=%s is the OLD temple site (empty since tmove9d): a temple-frame spot that skipped TempleSite.AT (testkit T()); old_site_ok=true if meant" % [k, r[k]]}
	match str(r.get("cmd", "")):
		"state": return _state()
		"moto": return Motos.ctl(self, r)                              # (moto9-1123) ride a motorcycle: mount | input | dismount | state
		"move":
			# (solid9-1123, DK-9-T — Zeke 11-22 22:22: "to: back 3" glided me to the WORLD ORIGIN: _vec turned the string into
			# 0,0,0) `to` = [x,y,z] OR a step relative to my facing ("back 3", "forward 2.5", "left 1", "up 2"); anything
			# else is REFUSED, never a silent origin
			var mt = move_target(r.get("to"), _pos, _yaw)
			if mt is String: return {"ok": false, "error": mt}
			if follow.active: follow.stop("move")                          # an explicit move ends following
			var to: Vector3 = mt
			var asked := to
			var g = _ground_y(to, get_world_3d().direct_space_state)
			if g != null: to.y = max(to.y, g + EYE_R)              # any height — just not through the floor
			var why := _inside(to)
			var lift := 0.0
			while why != "" and lift < 2.5:                # a spot inside the dais / a table ⇒ float over its top instead
				lift += 0.05; why = _inside(to + Vector3(0, lift, 0))
			if why == "" and lift > 0.0:
				to.y += lift
				var g2 = _ground_y(to, get_world_3d().direct_space_state)
				if g2 != null: to.y = max(to.y, g2 + EYE_R)
				why = _inside(to)
			if why != "": return {"ok": false, "error": "that spot is %s — pick another" % _inside(asked)}
			# (solid9-1123) never park IN a hazard (the great flame, a torch flame — no collider): the nearest spot out of it
			var hz := Hazards.at(to, EYE_R)
			var hz_note := ""
			if not hz.is_empty():
				to = Hazards.push_out(to, EYE_R, _pos); hz_note = "that spot is in %s — I'll stop beside it" % hz.name
			_target = to; _close = bool(r.get("close", false)); _push = bool(r.get("push", false))
			_speed = clamp(float(r.get("speed", 0.0)), 0.0, MAX_SPEED)
			if unstick: unstick.reset(false)
			# (bm7a, Zeke 11-15: "not facing my flight direction") a move FACES where it goes — an old look no longer pins my eye
			# ("keep_look": true keeps it, e.g. backing away while watching someone)
			if not _truthy(r.get("keep_look", false)): _look_set = false
			# (bm7a) LEAD someone there at THEIR pace: {"lead": "Zeke", "gap"?: m (default 3)} — I wait when they lag
			_lead = {}
			if str(r.get("lead", "")) != "":
				_lead = {"who": str(r.lead), "gap": clampf(float(r.get("gap", LEAD_GAP_M)), 1.0, 15.0), "v": Vector3.ZERO, "prev": Vector3.INF, "waiting": false, "lost": false}
			var out_m := {"ok": true, "to": [snappedf(to.x, 0.01), snappedf(to.y, 0.01), snappedf(to.z, 0.01)], "eta_s": snappedf((_target - _pos).length() / SPEED, 0.1), "close": _close, "push": _push}
			if hz_note != "": out_m["hazard"] = hz_note
			if not _lead.is_empty(): out_m["lead"] = {"who": _lead.who, "gap_m": _lead.gap, "note": "at their pace; I wait when they're %.0f m+ behind" % (2.0 * float(_lead.gap))}
			return out_m
		"probe":                              # OFFLINE TESTS ONLY: why is a spot "inside"?
			if Net.online(): return {"ok": false}
			var at := _vec(r.get("at")); var sp := get_world_3d().direct_space_state; var out := []
			var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = EYE_R * 0.9
			q.shape = sh; q.transform = Transform3D(Basis(), at); q.collision_mask = Layers.WORLD; q.exclude = _self_rids
			for h in sp.intersect_shape(q, 4): out.append("shape:" + str(h.collider.name) + "/" + str(h.collider.get_parent().name))
			for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.UP, Vector3.DOWN]:
				var a := sp.intersect_ray(PhysicsRayQueryParameters3D.create(at + d * 4.0, at, Layers.WORLD))
				var b := sp.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + d * 4.0, Layers.WORLD))
				out.append("%s in:%s out:%s" % [d, "-" if a.is_empty() else "%s@%s" % [a.collider.get_parent().name + "/" + a.collider.name, a.position], "-" if b.is_empty() else "%s@%s" % [b.collider.get_parent().name, b.position]])
			return {"ok": true, "probe": out}
		"propat":                             # OFFLINE TESTS ONLY: one prop's position / velocities / sleep
			var pq = Props._props.get(str(r.get("prop", "")))
			if pq == null: return {"ok": false}
			return {"ok": true, "at": _v3(pq.global_position), "v": snappedf(pq.linear_velocity.length(), 0.001), "w": _v3(pq.angular_velocity), "sleeping": pq.sleeping, "parried": MeleeK.parried(pq), "kg": pq.mass, "up": _v3(pq.global_basis.y), "side": _v3(pq.global_basis.x), "pierce": _pierce_state(pq), "freeze": pq.freeze, "docked": pq.get("docked"), "mass_props": _mass_props(pq)}
		"furniture":                          # OFFLINE TESTS ONLY (kitdrip2-1109): spawn a data/furniture.json row by id —
			# {"kind": "couch_teal_lowpoly", "at": [x,y,z], "yaw": rad, "id": opt} → {ok, id, kg, size} · {"list": true} → every row id
			var FU = load("res://scripts/furniture.gd")
			if r.get("list", false): return {"ok": true, "rows": FU.rows().keys()}
			var fr: Dictionary = FU.row(str(r.get("kind", "")))
			if fr.is_empty(): return {"ok": false, "error": "no such row"}
			var fp: RigidBody3D = FU.spawn(Net.world, str(r.kind), Transform3D(Basis(Vector3.UP, float(r.get("yaw", 0.0))), _vec(r.get("at", [0, 0, 0]))), str(r.get("id", "")))
			return {"ok": fp != null, "id": fp.prop_id if fp else "", "kg": fp.mass if fp else 0.0, "size": fr.get("size", [])}
		"forge":                              # tests (netsafe-1106): play a CHEATING client — the server must clip / refuse it
			# {"hand_r": [x,y,z]} / {"body": [x,y,z]} offsets on every pose I send ({"off": true} clears); {"grab": prop} a raw grab
			# request with no local reach check; {"fling": prop, "vel": [x,y,z], "secs": s} stream that prop's state at that velocity
			# (moving it along it) as its owner would; {"hash": "..."} is a join-time arg instead (--test-proto-hash)
			if r.get("off", false): Net.test_forge = {}
			for k in ["hand_r", "body"]:
				if r.has(k): Net.test_forge[k] = _vec(r[k])
			if r.has("climb"): Net.test_forge["climb"] = str(r.climb)            # (w5-netvis) {"climb": "wall"} / {"ice": [l, r, ball]}
			if r.has("ice") and r.ice is Array and (r.ice as Array).size() == 3: Net.test_forge["ice"] = (r.ice as Array).map(func(x): return float(x))
			var fo := {"ok": true, "forge": Net.test_forge.keys(), "proto": Net.proto_hash()}
			if r.has("scale"):                # {"scale": s}: tell the server my body is worn at tracking scale s (a GIANT, avatarscale)
				var hh := float(Settings.get_value("profile", "height_m")); var ey := float(r.scale) * hh * 0.935
				var av := "kyle" if "kyle" in AvatarBodyList.ids() else (AvatarBodyList.ids()[0] if AvatarBodyList.ids().size() > 0 else "")
				# (a bundled public avatar: a bot's own look is iris_eye, which carries no eye height for anyone but Iris)
				Net.update_look.rpc_id(1, av, hh, Net._my_arm_scale(), ey); fo["eye_sent"] = ey; fo["avatar"] = av
			if r.has("grab") and Props._props.has(str(r.grab)):
				var gp = Props._props[str(r.grab)]
				if Props.coop: Props.grab_up.rpc_id(1, gp.prop_id, 1, Transform3D(), 0.0, false)
				else: Props.request_own.rpc_id(1, gp.prop_id)
				fo["grab_sent"] = gp.prop_id
			if r.has("fling") and Props._props.has(str(r.fling)):
				_forge_fling(Props._props[str(r.fling)], _vec(r.get("vel", [0, 0, 0])), float(r.get("secs", 0.6)))
				fo["fling_sent"] = str(r.fling)
			return fo
		"seen":                               # tests (netsafe-1106): every remote body as THIS peer has it (head, hands, newest pose)
			var out := []
			for id in Net._remotes:
				var ra = Net._remotes[id]
				if not is_instance_valid(ra): continue
				var nb: Array = ra._buf.back() if not ra._buf.is_empty() else []
				out.append({"id": id, "name": str(Net.names.get(id, ra.display_name)), "head": _arr(ra._head.global_position),
					"l": _arr(ra._hands[0].global_position), "r": _arr(ra._hands[1].global_position),
					"newest": [_arr((nb[1] as Transform3D).origin), _arr((nb[2] as Transform3D).origin), _arr((nb[3] as Transform3D).origin)] if nb.size() > 3 else [],
					# (holdposes-1114) their hands' grip types as I draw them + the blend weight + the curl bytes I have for them
					"hold": ra.hold.duplicate(), "hold_w": ra.body._hw.duplicate() if ra.body else null,
					"curl": [ra.curl.x, ra.curl.y, ra.curl.z, ra.curl.w],
					"climb": ra.climb_state, "ice": ra.ice_want.duplicate(), "ice_shown": ra.ice_shown.duplicate()})   # (w5-netvis) state byte
			return {"ok": true, "remotes": out, "me": multiplayer.get_unique_id()}
		"rules":                              # tests (coopon-1106): the co-op switch as THIS peer runs it + what the server said at join
			return {"ok": true, "coop": Props.coop, "source": Props.coop_source, "server_rules": Net.server_rules, "auth_v": Net.AUTH_VERSION,
				"online": Net.online()}
		"coop":                               # tests (coopgrab): my view of a prop's holder set; replay=true re-applies the older one
			var cq = Props._props.get(str(r.get("prop", "")))
			if cq == null or not Props.coop: return {"ok": false, "error": "no such prop / IRIS_COOP_GRAB off"}
			var rp := Props.coop_replay_stale(cq.prop_id) if r.get("replay", false) else false
			return {"ok": true, "holders": Props.holders.get(cq.prop_id, []).map(func(h): return [int(h[0]), int(h[1])]), "seq": Props._hseq_rx.get(cq.prop_id, -1),
				"stale": Props.hold_stale, "replayed": rp, "owner": cq.owner_peer, "me": Props.my_id(), "freeze": cq.freeze, "share": str(cq.share),
				"at": _v3(cq.global_position), "v": _v3(cq.linear_velocity), "w": _v3(cq.angular_velocity), "held": cq.get("desktop_held") == true,
				"caps": Props.holders.get(cq.prop_id, []).map(func(h): return [int(h[0]), int(h[1]), float(h[3]) if h.size() > 3 else -1.0]),
				"nlv": _v3(cq._net_lv), "nav": _v3(cq._net_av), "kg": cq.mass, "notes": Props.lift_notes,
				"basis": [_v3(cq.global_basis.x), _v3(cq.global_basis.y), _v3(cq.global_basis.z)], "shape": _box_of(cq),   # (coop5: crowd spots)
				"fast_rx": Props.coop_fast_rx, "strain": snappedf(float(cq.strain), 0.01),
				"weapon": Props.is_weapon(cq), "docked": cq.get("docked") == true,                                      # (step 6)
				"glued": Net.powers != null and Net.powers.glue != null and Net.powers.glue.is_glued(cq),
				"glue_breaks": int(Net.powers.glue.stats.breaks) if Net.powers and Net.powers.glue else -1}
		"cooptrace":                          # tests (coop5-1104, step 5): {"prop", "on": true} … {"on": false} → what THIS peer DREW
			return _cooptrace_cmd(r)          # every physics frame (prop pose, my hands, holders' drawn hands, grip gaps, ε)
		"strength":                           # tests (coopgrab step 4): my Strength setting (profile/strength), not saved to disk
			Settings.override("profile", "strength", clampf(float(r.get("s", 1.0)), 0.1, 100.0))
			return {"ok": true, "s": Settings.get_value("profile", "strength"), "one_hand_n": Strength.max_force(self, 1)}
		"owner_rx_delay":                     # tests (bug pass 5): handle owner_changed {"s"} seconds late here — a slow downlink (mp/claim C4)
			Props._rx_delay = maxf(float(r.get("s", 0.0)), 0.0)
			return {"ok": true, "s": Props._rx_delay}
		"netrx":                              # tests: how many network states each prop received (reset=true zeroes them)
			var out := {}
			for pid in Props._props:
				out[pid] = Props._props[pid].net_rx
				if r.get("reset", false): Props._props[pid].net_rx = 0
			return {"ok": true, "rx": out}
		"kick":                               # OFFLINE TESTS ONLY: an impulse (N·s) on a prop at a world point (a real push)
			if Net.online(): return {"ok": false}
			var pk = Props._props.get(str(r.get("prop", "")))
			if pk == null: return {"ok": false}
			var where: Vector3 = _vec(r.get("at")) if r.has("at") else pk.global_position
			pk.sleeping = false; PhysSafe.impulse_at(pk, _vec(r.get("j")), where - pk.global_position, "rig_iris.gd:_handle")
			return {"ok": true}
		"fields":                             # force fields: fan (lever) state
			var ffs = Net.world.get_node_or_null("ForceFields") if Net.world else null
			return {"ok": ffs != null, "fields": ffs.state() if ffs else {}}
		"throwfit":                           # OFFLINE TESTS ONLY: an accelerating synthetic throw through both estimators
			var acc := _vec(r.get("acc", [0, 10, -40])); var v0 := _vec(r.get("v0", [0, 0, 0])); var hz := float(r.get("hz", 90.0))
			var jit := float(r.get("jitter", 0.0))
			var old := XRToolsVelocityAverager.new(4); var neu = load("res://scripts/throw_estimator.gd").new(7)
			var rng := RandomNumberGenerator.new(); rng.seed = 3
			var dt := 1.0 / hz; var tt := 0.0
			for k in 30:
				tt = k * dt
				var pos := v0 * tt + acc * 0.5 * tt * tt + Vector3(rng.randf_range(-jit, jit), rng.randf_range(-jit, jit), rng.randf_range(-jit, jit))
				var xf := Transform3D(Basis(), pos)
				old.add_transform(dt, xf); neu.add_transform(dt, xf)
			var truth := v0 + acc * tt
			return {"ok": true, "truth": snappedf(truth.length(), 0.01), "old_mean4": snappedf(old.linear_velocity().length(), 0.01), "new_fit": snappedf(neu.linear_velocity().length(), 0.01)}
		"camset":                             # TEST (needs a real display, e.g. xvfb): put a camera somewhere + make it current
			var cam := get_node_or_null("/root/_TestCam") as Camera3D
			if cam == null:
				cam = Camera3D.new(); cam.name = "_TestCam"; get_tree().root.add_child(cam)
			cam.global_position = _vec(r.get("at")); cam.look_at(_vec(r.get("look")))
			cam.current = true
			return {"ok": true}
		"camsave":                            # TEST: save what the current camera sees (after the next drawn frame)
			_save_frame(str(r.get("path", "/tmp/iris_phys/shots/cam.jpg")))
			return {"ok": true, "pending": true}
		"cloth":                              # every cloth (soft body) in the world: points, centre, lowest point
			var out := {}
			for sb in get_tree().root.find_children("*", "SoftBody3D", true, false):
				if sb.has_method("state"): out[str(sb.name)] = sb.state()
				if r.get("debug", false):
					var rid: RID = sb.get_physics_rid()
					out[str(sb.name) + "_dbg"] = {"rid_valid": rid.is_valid(), "srv_p0": str(PhysicsServer3D.soft_body_get_point_global_position(rid, 0)),
						"inside": sb.is_inside_tree(), "mesh": sb.mesh != null, "gpos": str(sb.global_position), "disable_mode": sb.disable_mode,
						"proc": sb.can_process(), "vis": sb.is_visible_in_tree(), "mass": sb.total_mass, "pinned0": sb.is_point_pinned(0)}
			return {"ok": true, "cloth": out}
		"nodexf":                             # TEST: a world node's global transform (origin + basis axes)
			var nd = Net.world.get_node_or_null(str(r.get("path", ""))) if Net.world else null
			if not (nd is Node3D): return {"ok": false}
			var g: Transform3D = nd.global_transform
			return {"ok": true, "o": _v3(g.origin), "x": _v3(g.basis.x), "y": _v3(g.basis.y), "z": _v3(g.basis.z)}
		"griptest":                           # TEST grip points: a fake hand near / far from a prop's grip → point or free grab
			var p = Props._props.get(str(r.get("prop", "")))
			if p == null: return {"ok": false, "error": "no prop"}
			var fake := Node3D.new(); get_tree().root.add_child(fake)
			var out := {"ok": true, "grips": p.grips.size()}
			if not p.grips.is_empty():
				var gw: Vector3 = p.global_transform * (p.grips[0].at as Vector3)
				fake.global_transform = Transform3D(Basis(Vector3.UP, 0.7), gw + Vector3(0.05, 0.02, 0.0))
				var pt = p._get_grab_point(fake, null)
				out["near_point"] = pt != null
				# (rg7a-1116) measured against the grip actually TAKEN: an ORIENTED grip (eb3a61b, the bow riser) snaps to its orient's own
				# `at` (±5 cm along the riser), so the old grips[0].at read 0.05 m "slid" for a perfect snap (grips G1 range_bow_0)
				var tg: Dictionary = p._held_grip.get(fake, p.grips[0])
				if pt: out["slid_to_grip_m"] = snappedf((p.global_transform * pt.transform.origin).distance_to(p.global_transform * (tg.at as Vector3)), 0.001)
				if pt: out["wrist_kept"] = (p.global_transform.basis * pt.transform.basis).is_equal_approx(fake.global_transform.basis)
				out["curl_on_grip"] = p.hand_curl(fake)
				p._held_grip.erase(fake)
				fake.global_position = gw + Vector3(0.4, 0, 0)
				out["far_point"] = p._get_grab_point(fake, null) != null
			out["curl_free"] = p.hand_curl(fake)
			fake.queue_free()
			return out
		"posesweep":                          # (holdposes-1114) TEST: every prop's HAND POSE — a fake hand slid onto each grip (my own
			var out := {}                     # avatar's path: hold_pose) vs the remote path (hold_pose_at the palm), + a free grab
			var only := str(r.get("prefix", ""))
			for id in Props._props:
				var p = Props._props[id]
				if not is_instance_valid(p) or not p.has_method("hold_pose") or (only != "" and not str(id).begins_with(only)): continue
				var row := {"grips": [], "remote": [], "fb": [], "kind": p.shape_kind}   # (hp8d-1121) fb: the grip is a fallback COVER volume (506e70b)
				var fake := Node3D.new(); get_tree().root.add_child(fake)
				for g in p.grips:
					var gw: Vector3 = p.global_transform * (g.at as Vector3)
					# (rifle8e-1123, R4: the AK fore-end swept as "cylinder", the MP5's as "handle_small") a grip with a ROLL WINDOW (gripsB B2)
					# accepts a palm only from its own side — the fixed (+1, +1) cm offset put the fake palm ON TOP of the AK/MP5 handguard,
					# 135° off their under-side window, so the next grip (a cover point / the knob) took it. Sweep from the window's side.
					var off := Vector3(0.01, 0.01, 0.0)
					if g.has("roll") and (g.roll as Dictionary).has("ref"): off = p.global_basis * ((g.roll.ref as Vector3).normalized() * 0.014)
					fake.global_transform = Transform3D(Basis(), gw + off)
					# (rg7a-1116) a SECOND-hand-only grip (81ddd12's pistol cup, a long gun's support) is swept as a second hand: the
					# fake first hand can't take it by design (grip_index_at), which read as "?no-point" (holdposes HP1)
					var second: bool = bool(g.get("second_only", false)) and bool(p.get("grip_only"))
					var pt = null if second else p._get_grab_point(fake, null)
					row.grips.append(HoldPoses.for_grip(g, p.shape_kind, p.size, p._extent_sizes()) if second else (p.hold_pose(fake) if pt != null else "?no-point"))
					row.remote.append(p.hold_pose_at(p.global_transform.affine_inverse() * fake.global_position, second))
					row.fb.append(bool(g.get("fallback", false)))
					p._held_grip.erase(fake)
				row["free"] = p.hold_pose(fake)
				fake.queue_free()
				out[id] = row
			return {"ok": true, "ids": HoldPoses.ids(), "props": out}
		"physdebug":                          # toggle my physics debug overlay (on/off/toggle)
			if r.get("stats", false): return {"ok": true, "stats": PhysDebug.stats()}
			var want = null if not r.has("on") else bool(r.on)
			return {"ok": true, "on": PhysDebug.toggle(want)}
		"perfprobe":                          # OFFLINE TESTS ONLY (10-31 puddle lag): {"on": true} starts the frame probe, {"on": false} returns
			if Net.online(): return {"ok": false}  #   its summary (frame ms p50/p95/max, per-system µs per frame, counters) — perf_probe.gd
			var pp := get_node_or_null("/root/_PerfProbe")
			if pp == null:
				pp = Node.new(); pp.set_script(load("res://scripts/perf_probe.gd")); pp.name = "_PerfProbe"; get_tree().root.add_child(pp)
			if r.has("max_steps"):              # (perfgate-1123) frame-time windows at ONE physics tick per frame (no catch-up spiral)
				var was := Engine.max_physics_steps_per_frame; Engine.max_physics_steps_per_frame = maxi(1, int(r.get("max_steps", 12))); return {"ok": true, "was": was}
			if r.has("plant_ms"): pp.plant_us = int(float(r.get("plant_ms", 0)) * 1000.0); return {"ok": true, "plant_us": pp.plant_us}   # (perfgate-1123) the gate's guard
			if bool(r.get("on", false)): pp.start(); return {"ok": true}
			return {"ok": true, "probe": pp.stop(bool(r.get("frames", false)))}
		"skatefill":                          # (bugs8d-1121 DK-D8-57b) OFFLINE PERF ONLY: {"n", "at", "owners", "puddles", "solid"} lays n skate
			if Net.online(): return {"ok": false}  #   sections of LOOPS per owner at `at` (no checks) + `puddles` ledger puddles on the ground there
			var sn = Net.powers.skate if Net.powers else null
			var wc = Net.powers.water if Net.powers else null
			if sn == null: return {"ok": false, "error": "no IceSkate"}
			var c0 := _vec(r.get("at", [20, 0, 40]))
			var own: Array = r.get("owners", [21, 22, 23])
			if bool(r.get("solid", false)):                          # keep them solid (a Water player near each owner's loops)
				for o in own: sn.test_power[int(o)] = "water"; sn.test_water[int(o)] = c0 + Vector3(float(own.find(o)) * 14.0, 1.7, 0)
			for o in own: sn.perf_fill(int(o), int(r.get("n", 400)), c0 + Vector3(float(own.find(o)) * 14.0, 0.0, 0.0))
			var np := 0
			if wc and wc.has_method("melt_puddle"):
				for i in int(r.get("puddles", 0)):
					if wc.melt_puddle(c0 + Vector3(-6.0 + float(i % 8) * 1.5, 0.5, -6.0 - float(i / 8) * 1.5), 0.6, false) > 0: np += 1
			return {"ok": true, "sections": sn.secs.size(), "puddles": np, "ledger_puddles": wc.ledger.puddles.size() if wc else -1}
		"bugreport":                          # (bugreport-1105) file a bug report like the form does; poll with "bugreport_status".
			# test knobs: log_bytes = a synthetic log of N bytes (its last line "BUGLOG-END") instead of the real one, raw_log = skip
			# the client's 2 MB tail (the server's cap is tested), fake_shot = a 1280×720 test picture (headless has no screen)
			var br = get_node_or_null("/root/Net/BugReport")
			if br == null: return {"ok": false, "error": "no BugReport"}
			var opts := {"raw_log": bool(r.get("raw_log", false))}
			if r.has("log_bytes"): opts["log_text"] = _test_log(int(r.log_bytes))
			if bool(r.get("fake_shot", false)): opts["image"] = _test_image()
			br.last_result = ""
			if bool(r.get("forget_limit", false)): br._sent_times.clear()     # (the SERVER's limit is what's tested)
			br.call("file", str(r.get("text", "")), str(r.get("category", "")), bool(r.get("shot", false)), opts)
			return {"ok": true}
		"bugreport_status":
			var br = get_node_or_null("/root/Net/BugReport")
			if br == null: return {"ok": false, "error": "no BugReport"}
			return {"ok": true, "result": br.last_result, "meta": br.last_meta, "sending": not br._out.is_empty()}
		"perf":                               # frame costs (ms) — physics tick / process, props awake, objects
			var awake := 0
			for pid in Props._props: if not Props._props[pid].sleeping: awake += 1
			return {"ok": true, "physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
				"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01), "fps": Performance.get_monitor(Performance.TIME_FPS),
				"props": Props._props.size(), "awake": awake, "objects": Performance.get_monitor(Performance.OBJECT_COUNT),
				"active_bodies": Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), "pairs": Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
				"systems_us": load("res://scripts/perf_stats.gd").avg, "impacts_active": Impacts._active.size(),
				"props_processing": Props._props.values().filter(func(q): return q.is_physics_processing()).size(),
				"sample_processing": Props._props.values().filter(func(q): return q.is_physics_processing()).slice(0, 6).map(func(q): return [q.prop_id, q.freeze, q._pb.size(), snappedf(q._play_t, 0.01), q.owner_peer])}
		"damage":                             # (damage6a-1114) health as I see it + my reports/strikes; {"reset": true} clears my logs
			var dg = Net.damage
			if dg == null: return {"ok": false}
			if r.get("reset", false): dg.hits.clear(); dg.strikes.clear(); dg.refused.clear(); dg.misses.clear(); dg.blade_hits.clear()
			if r.has("hp_of"): return {"ok": true, "hp": dg.hp_of(str(r.get("hp_of")))}
			return {"ok": true, "me": dg.player_key(dg._my_id()), "view": dg.view, "hp": dg.hp, "hits": dg.hits, "strikes": dg.strikes,
				"refused": dg.refused, "applied": dg.applied, "downed": dg.downed, "misses": dg.misses, "seen": dg.seen, "blade_hits": dg.blade_hits,
				"clashes": dg.clashes, "clash_n": dg.clash_n, "slice_hits": dg.slice_hits, "parried_hits": dg.parried_hits}   # (melee2-1114)
		"pierce_tip":                         # OFFLINE TESTS ONLY (melee6b-1114): set a blade part's contact area {prop, node, mm2} (a rod-sized tip)
			if Net.online(): return {"ok": false}
			var tp = Props._props.get(str(r.get("prop", "")))
			var tn = tp.get_node_or_null(str(r.get("node", "Pierce"))) if tp else null
			if tn == null or not tn.is_in_group("pierce"): return {"ok": false, "error": "no such blade part"}
			tn.tip_mm2 = float(r.get("mm2", -1.0))
			return {"ok": true, "tip_mm2": tn.tip_mm2}
		"npc":                                # (npc9d-1126) every NPC's state as I see it; OFFLINE {id, disposition} sets one (tests)
			var out := {}
			for n in get_tree().get_nodes_in_group("npc"):
				if r.get("id", "") == n.id and r.has("disposition") and not Net.online(): n.disposition = str(r.disposition); n.base_disposition = n.disposition
				out[n.id] = n.info()
			return {"ok": true, "npcs": out}
		"ragdoll":                            # (npc9d3) {side, op grab|release}: grab the dummy's / an NPC's part at my hand (as rig_xr _try_dummy)
			var side := str(r.get("side", "R")); var hk := "iris:" + side
			if str(r.get("op", "grab")) == "release":
				if is_instance_valid(_ragged.get(side)): _ragged[side].release(hk)
				_ragged.erase(side); return {"ok": true}
			for rd in get_tree().get_nodes_in_group("ragdoll") + get_tree().get_nodes_in_group("npc_rag"):
				var part: String = rd.part_near(_hand_pos(side), 0.12)
				if part != "" and rd.grab(hk, part, _hand_pos(side), Strength.max_force(self, 1)):
					_ragged[side] = rd; return {"ok": true, "part": part, "rag": str(rd.name)}
			var hp: Vector3 = _hand_pos(side)
			return {"ok": false, "error": "no ragdoll part at that hand", "hand": [hp.x, hp.y, hp.z]}
		"dummy":                              # the crash-test dummy: state / kick a part (offline) / stand up
			var dm = get_tree().get_first_node_in_group("ragdoll")
			if dm == null: return {"ok": false}
			if r.has("kick") and not Net.online():
				var b: RigidBody3D = dm.bodies.get(str(r.get("part", "chest")))
				if b: b.sleeping = false; PhysSafe.impulse(b, _vec(r.get("kick")), "rig_iris.gd:_handle"); dm.hit(_vec(r.get("kick")).length(), b.global_position)
			if r.has("sever"): return {"ok": dm.sever(str(r.get("sever"))), "dummy": dm.state()}   # (melee2-1114, tests) cut a limb off as a blade would (online: through the server's check)
			return {"ok": true, "dummy": dm.state()}
		"break":                              # OFFLINE TESTS ONLY (fracture2-1105): break a prop NOW as the server's RPC would — {prop, v?, seed?, hl?}
			if Net.online(): return {"ok": false}  # → the break's own main-thread µs + how its shards came (the "call" path can't pass Vector3s)
			var bp = Props._props.get(str(r.get("prop", "")))
			if bp == null: return {"ok": false, "error": "no such prop"}
			var vv: Array = r.get("v", [0, 0, 0]); var hh = r.get("hl")
			var hlv := Vector3(float(hh[0]), float(hh[1]), float(hh[2])) if hh is Array and hh.size() == 3 else Vector3.INF
			if r.has("dir"): hlv = Breaks.Shards.hit_local(bp, _vec(r.get("dir")))   # (a world direction from its centre to the hit)
			var was: int = Breaks.count
			if r.get("dry", false):              # (tests) empty it first: its shards without a puddle
				for lq in bp.get_children(): if lq.has_meta("home_v"): lq.volume = 0.0
			Breaks._do_break(bp.prop_id, bp.global_position, Vector3(float(vv[0]), float(vv[1]), float(vv[2])), int(r.get("seed", 1)), false, hlv)
			var nsh := 0; var offs := []
			for ch in bp.get_parent().get_children():
				if ch.get_meta("shard_of", "") == bp.prop_id:
					nsh += 1
					if offs.size() < 4: offs.append([snappedf((ch as Node3D).global_position.distance_to(bp.global_position), 0.001), (ch as Node3D).is_visible_in_tree()])
			return {"ok": Breaks.count > was, "break_us": Breaks.last_break_us, "mode": Breaks.Shards.last_mode, "shards_now": nsh, "shard_offsets": offs, "pre": Breaks.Shards.last_pre.duplicate(), "parts": Breaks.last_parts.duplicate(), "spawn_us": Breaks.Shards.last_main_wall_us}
		"pickprobe":                          # (bowfix-1114) OFFLINE TESTS ONLY: a REAL XR Tools pickup beside a prop — what would it take?
			if Net.online(): return {"ok": false}
			_pickprobe(str(r.get("prop", "")), float(r.get("dist", 0.065)), _vec(r.get("origin")) if r.has("origin") else _pos + Vector3(0, 0, 3))
			return {"ok": true}
		"call":                               # OFFLINE TESTS ONLY: call a method on a world node or a prop ({"path"|"prop", "method", "args"})
			if Net.online(): return {"ok": false}
			var tgt = Props._props.get(str(r.get("prop", ""))) if r.has("prop") else (Net.world.get_node_or_null(str(r.get("path", ""))) if Net.world else null)
			if tgt == null or not tgt.has_method(str(r.get("method", ""))): return {"ok": false, "error": "no such node/method"}
			var ret = tgt.callv(str(r.method), r.get("args", []))
			return {"ok": true, "ret": ret if (ret is Dictionary or ret is Array or ret is float or ret is int or ret is bool or ret is String) else str(ret)}
		"relics":                             # Zeke's Meshy props: gyroscope rings, chest lid, sockets (cell, torches), torch lights
			var rl = Net.world.get_node_or_null("Relics") if Net.world else null
			var tc = Net.world.get_node_or_null("TrainingCorner") if Net.world else null
			var pc = Net.world.get_node_or_null("PlayCorner") if Net.world else null
			var dc = Net.world.get_node_or_null("TempleDecor") if Net.world else null
			var ra = Net.world.get_node_or_null("RobotArm") if Net.world else null
			var am = Net.world.get_node_or_null("Armory") if Net.world else null      # (armory-1108) the weapons racks
			return {"ok": rl != null, "relics": rl.state() if rl else {}, "training": tc.state() if tc else {}, "play": pc.state() if pc else {},
				"decor": dc.state() if dc else {}, "arm": ra.state() if ra else {}, "armory": am.state() if am else {}}
		"joints":                             # the hinge garden: door / lever (+ lamp) / seesaw / swing
			var jg = Net.world.get_node_or_null("JointGarden") if Net.world else null
			return {"ok": jg != null, "joints": jg.state() if jg else {}}
		"firecasts":                          # (fire5a-1113, OFFLINE perf/tests) the fire POWER's world side: {"op": pick|jet|off|ball|burst|
			if Net.online(): return {"ok": false, "error": "offline only"}   #  shadows|state} — jets need a refresh within 0.5 s
			var fcs = Net.powers.fire
			match str(r.get("op", "state")):
				"pick": Net.powers.set_flight(false); Net.powers.pick("fire")
				"jet": fcs._server_flame(Net.powers.my_key(), int(r.get("hand", 0)), "JET", _vec(r.get("at")), _vec(r.get("dir", [0, 0, -1])), int(r.get("n", 1)))
				"off": for h in 2: fcs._server_flame(Net.powers.my_key(), h, "", Vector3.ZERO, Vector3.FORWARD, 1)
				"ball": fcs._server_spawn(Net.powers.my_key(), 0, _vec(r.get("at")), _vec(r.get("vel", [0, 0, -8])), int(r.get("tier", 1)))
				"burst":
					fcs._seq += 1
					fcs._burst(fcs._seq, {"tier": int(r.get("tier", 1)), "pos": _vec(r.get("at")), "travel": 1.0, "id": 0, "hand": 0}, get_viewport().world_3d.direct_space_state)
				"shadows": fcs.shadows_ok = bool(r.get("on", true))
			return {"ok": true, "state": fcs.describe()}
		"fire":                               # (fire-1104) burn states (fire.gd): {"all": true} = every flammable; {"op": …} = TEST ops
			if r.has("douse_local"):          # (tests, any peer) what my own pour landing on a prop sends: Fire.douse_local → the server
				var dp = Props._props.get(str(r.douse_local))  #   clamps it (rate + reach) exactly as a real stream's (mp/firemp F6b)
				Fire.douse_local(dp, float(r.get("l", 0.3)))
				return {"ok": dp != null}
			if r.has("op"):                   #   (ignite / douse / igniter / pin / unpin / reset / torch / crates) — offline or the server only
				if Net.online() and not Net.is_server: return {"ok": false, "error": "fire test ops: offline / server only"}
				return Fire.test_op(r)
			var fst: Dictionary = Fire.state(bool(r.get("all", false))); fst["ok"] = true
			return fst
		"ignite":                             # (fire-1104) OFFLINE TESTS ONLY: set a flammable prop burning
			if Net.online(): return {"ok": false}
			return Fire.test_op({"op": "ignite", "prop": r.get("prop", "")})
		"douse":                              # (fire-1104) OFFLINE TESTS ONLY: pour {"l"} litres onto a prop
			if Net.online(): return {"ok": false}
			return Fire.test_op({"op": "douse", "prop": r.get("prop", ""), "l": r.get("l", 0.3)})
		"impacts":                            # what I've heard hit something (material, how hard): the impact system
			var out := {"ok": true, "count": Impacts.count, "heard": Impacts.heard.slice(-int(r.get("n", 8))), "broken": Breaks.broken.keys(), "breaks": Breaks.count, "prefracture": Breaks.Shards.pre_stats(), "last_shards": Breaks.last_shards, "last_shard_mode": Breaks.Shards.last_mode, "judged": Breaks.judged.slice(-int(r.get("n", 8))), "rollers": Impacts.rollers_state()}
			if r.get("clear_judged", false): Breaks.judged.clear()          # (bugpass2, tests) the next read = only what came after
			return out
		"blade_sfx":                          # blade sounds heard (bug pass 3, blade_sfx.gd): category, material, intensity, dB, pitch, haptic
			var BS = load("res://scripts/blade_sfx.gd")
			if r.get("clear", false): BS.heard.clear()
			return {"ok": true, "count": BS.count, "heard": BS.heard.slice(-int(r.get("n", 10))), "impacts": Impacts.heard.slice(-4)}
		"cloth_lab":                          # OFFLINE TESTS ONLY (bug pass 4): textile/flag experiments (scripts/cloth_lab.gd ops)
			if Net.online(): return {"ok": false}
			var lab := get_parent().get_node_or_null("ClothLab")
			if lab == null:
				lab = Node3D.new(); lab.set_script(load("res://scripts/cloth_lab.gd")); lab.name = "ClothLab"; get_parent().add_child(lab)
			return lab.op(r)
		"ray":                                # OFFLINE TESTS ONLY (DK-96): what a ray from→to hits — the collider, its material tags,
			if Net.online(): return {"ok": false}  # and what a blade / an impact would call it (materials2-1113: the axe "glass" hunt)
			var q := PhysicsRayQueryParameters3D.create(_vec(r.get("from")), _vec(r.get("to")), Layers.WORLD | Layers.PROPS)
			var hh := get_world_3d().direct_space_state.intersect_ray(q)
			if hh.is_empty(): return {"ok": true, "hit": false}
			var co: Object = hh.collider
			return {"ok": true, "hit": true, "path": str((co as Node).get_path()) if co is Node else "", "class": co.get_class(), "at": [hh.position.x, hh.position.y, hh.position.z],
				"surface": str(co.get_meta("surface")) if co.has_meta("surface") else "", "material": str(co.get_meta("material")) if co.has_meta("material") else "",
				"blade_mat": load("res://scripts/pierce.gd").mat_of(co, hh.position, hh.normal), "impact_other": Impacts.mat_of_other(co)}
		"test_slab":                          # OFFLINE TESTS ONLY (bug pass 3): a static slab of a given material (meta "material") —
			if Net.online(): return {"ok": false}  # a target for blade-sound / pierce tests; same name = moved + re-tagged
			var nm := "TestSlab_" + str(r.get("name", "a"))
			var sb := get_parent().get_node_or_null(NodePath(nm)) as StaticBody3D
			if r.get("remove", false):
				if sb: sb.free()
				return {"ok": true}
			if sb == null:
				sb = StaticBody3D.new(); sb.name = nm; sb.collision_layer = Layers.WORLD; sb.collision_mask = 0
				var cs := CollisionShape3D.new(); cs.shape = BoxShape3D.new(); sb.add_child(cs)
				get_parent().add_child(sb)
			(sb.get_child(0).shape as BoxShape3D).size = _vec(r.get("size", [0.6, 0.6, 0.1]))
			sb.global_transform = Transform3D(Basis.from_euler(_vec(r.get("rot", [0, 0, 0])) * (PI / 180.0)), _vec(r.get("at")))
			sb.set_meta("material", str(r.get("mat", "wood")))
			return {"ok": true, "name": nm}
		"embedded":                           # OFFLINE TESTS ONLY: props whose real-shape collider sits INSIDE the world (spawned into a table…)
			if Net.online(): return {"ok": false}
			var space := get_world_3d().direct_space_state
			var out := {}
			# (fix6alive-1115) "the world" = tables, floors, walls — not other loose props (the arrow bin's 12 arrows lean INTO
			# each other by Zeke's 11-12 ruling; on WORLD too, they were counted as "inside the world"). Frozen props stay in.
			var loose: Array[RID] = []
			for pid in Props._props:
				var lp = Props._props[pid]
				if is_instance_valid(lp) and lp is RigidBody3D and not (lp as RigidBody3D).freeze: loose.append((lp as RigidBody3D).get_rid())
			for pid in Props._props:
				var p = Props._props[pid]
				var worst := 0.0; var what := ""
				var ex: Array[RID] = loose.duplicate()
				if not ex.has(p.get_rid()): ex.append(p.get_rid())
				for cs in p.find_children("*", "CollisionShape3D", false, false):
					if cs.shape == null or cs.disabled: continue
					var q := PhysicsShapeQueryParameters3D.new(); q.shape = cs.shape; q.transform = cs.global_transform
					q.collision_mask = Layers.WORLD; q.margin = 0.0; q.exclude = ex
					var pts := space.collide_shape(q, 16)
					for i in range(0, pts.size() - 1, 2):
						var d: float = (pts[i] as Vector3).distance_to(pts[i + 1])
						if d > worst: worst = d; what = str(cs.name)
				if worst > 0.01: out[pid] = [snappedf(worst, 0.001), what, p.sleeping, p.freeze]
			return {"ok": true, "embedded": out}
		"allprops":                           # OFFLINE TESTS ONLY: every prop's height, uprightness, speed, sleep
			if Net.online(): return {"ok": false}
			var out := {}
			for pid in Props._props:
				var p = Props._props[pid]
				out[pid] = [snappedf(p.global_position.y, 0.001), snappedf(p.global_transform.basis.y.y, 0.01), snappedf(p.linear_velocity.length(), 0.01), p.sleeping]
			return {"ok": true, "props": out}
		"materials_audit":                    # OFFLINE TESTS ONLY (DK-96 guard): every prop + static surface vs the material registry
			if Net.online(): return {"ok": false}
			var MA = load("res://scripts/material_audit.gd")
			var sel := {}
			var only: Array = r.get("props", [])
			for pid in Props._props: if only.is_empty() or pid in only: sel[pid] = Props._props[pid]
			return {"ok": true, "props": MA.props(sel, bool(r.get("volume", true))), "statics": MA.statics(get_tree().root) if bool(r.get("statics", true)) else {}}
		"place":                              # OFFLINE TESTS ONLY: drop a prop at a point
			if Net.online(): return {"ok": false}
			var p = Props._props.get(str(r.get("prop", "")))
			if p == null: return {"ok": false}
			for pn in p.get_children(): if pn.is_in_group("pierce") and pn.stuck(): pn.release("placed")
			p.set_meta("test_hands", int(r.get("hands", 0)))
			# (fix6c-1115) a PLACE is a fresh start: no combat state from before it carries over. On 6C pierce E3 went red 2/2: E2's
			# sword dropped onto the training mace (4.3 m/s = a clash ⇒ parried 0.25 s), the place put it at the bag inside that window
			# and the bag refused the edge ("parried"). Which runs saw that 2nd clash hung on Jolt's contact order (2 climbing holds
			# 10 m away flipped it). {"parry": true} marks it parried AFTER the reset (guard: pierce.py E3p)
			for mk in ["parried_until", "clash_until", "deflect_frame"]: if p.has_meta(mk): p.remove_meta(mk)
			if r.get("parry", false): MeleeK.mark_parried(p)
			if p.freeze and not p.fixed and r.get("unfreeze", false): p.freeze = false; p.docked = false
			if r.has("rot"): var e := _vec(r.rot); p.global_basis = Basis.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))
			p.global_position = _vec(r.get("at")); p.linear_velocity = PhysSafe.vel(_vec(r.get("v", [0, 0, 0])), "rig_iris.gd:_handle"); p.angular_velocity = PhysSafe.vel(_vec(r.get("w", [0, 0, 0])), "rig_iris.gd:_handle"); p.sleeping = false
			Impacts.forget(p.prop_id)
			return {"ok": true, "kg": p.mass}
		"nocktest":                           # OFFLINE TESTS ONLY: the VR path with a stand-in hand — nock a rack arrow, draw, loose
			if Net.online(): return {"ok": false}
			_nocktest(_vec(r.get("at")), float(r.get("draw", 0.55)))
			return {"ok": true, "started": true}
		"holdtest":                           # OFFLINE TESTS ONLY: VR physics-hold with a real XR Tools pickup
			if Net.online() or not Props._props.has(str(r.get("prop", ""))): return {"ok": false}
			_holdtest(str(r.get("prop")), r.get("path", []), _vec(r.get("throw", [0, 0, 0])), bool(r.get("two", false)), _vec(r.get("grip")) if r.has("grip") else Vector3.INF)
			return {"ok": true, "started": true}
		"pushtest":                           # OFFLINE TESTS ONLY: walk a player capsule into a prop
			if Net.online() or not Props._props.has(str(r.get("prop", ""))): return {"ok": false}
			_pushtest(str(r.get("prop")), float(r.get("speed", 1.4)), float(r.get("secs", 1.5)))
			return {"ok": true, "started": true}
		"floorinfo":                          # what's under a point: collider class, surface tag, its physics material
			var at := _vec(r.get("at"))
			var q := PhysicsRayQueryParameters3D.create(at, at + Vector3(0, -5, 0), Layers.WORLD | Layers.PROPS)
			var h := get_world_3d().direct_space_state.intersect_ray(q)
			if h.is_empty(): return {"ok": true, "hit": false}
			var c = h.collider
			var pm = c.get("physics_material_override")
			return {"ok": true, "hit": true, "y": h.position.y, "class": c.get_class(), "name": str(c.name), "path": str(c.get_path()),
				"surface": Surfaces.name_of(c), "bounce": pm.bounce if pm else null, "absorbent": pm.absorbent if pm else null, "friction": pm.friction if pm else null}
		"gesture_learn":                      # TEACH-BY-SHOWING (Zeke 10-26): {who, name, action, secs?, delay?} — watch them do it
			return _gteach().learn(str(r.get("who", "")), str(r.get("name", "")), str(r.get("action", "")), float(r.get("secs", 2.5)), float(r.get("delay", 1.5)))
		"gesture_list":
			return {"ok": true, "templates": _gteach().list()}
		"gesture_forget":
			return _gteach().forget(str(r.get("name", "")))
		"shape_probe":                        # OFFLINE TESTS ONLY (10-26 'collider = the shape'): rays + surface coverage vs ONE prop
			if Net.online(): return {"ok": false}
			return _shape_probe(r)
		"heldpair":                           # OFFLINE TESTS ONLY: two props held by two real pickups, driven into each other
			if Net.online(): return {"ok": false}
			_heldpair(str(r.get("a", "pp_crate_0")), str(r.get("b", "pp_crate_1")))
			return {"ok": true, "started": true}
		"bowtest":                            # OFFLINE TESTS ONLY: draw a bench bow 1.3 s and loose it at a point (the player path)
			if Net.online(): return {"ok": false}
			_bowtest(_vec(r.get("at")))
			return {"ok": true, "started": true}
		"teleports":                          # (telesafe-1106) {} = Teleport.describe() (every source + what I did) · {"ride": name} = take
			if r.has("ride"):                 #   that source exactly as walking into it would (a gate: send_player; a hub pad: ask the server)
				if not _test_world(): return {"ok": false, "error": "riding a source by name is for local test worlds only"}
				var ok := Teleport.ride(str(r.ride))
				return {"ok": ok, "teleport": Teleport.describe(), "me": _v3(_pos)}
			if r.has("claim"):                # (control) a FORGED claim with no teleport behind it: the server must refuse it (tp_refused)
				if not _test_world(): return {"ok": false, "error": "test worlds only"}
				Net.tp_claim(_vec(r.claim), str(r.get("reason", "gate LUMEN")))
				return {"ok": true}
			var d := Teleport.describe(); d["kinds"] = Teleport.KINDS
			var out := {"ok": true, "teleport": d, "lifts": LiftRide.describe(), "me": _v3(_pos)}
			var twr = get_tree().get_first_node_in_group("lumen_tower")
			if twr and twr.get("elevator"):
				var el = twr.elevator
				out["tower"] = {"lobby": _v3(twr.to_global(Vector3(5.0, twr.LOBBY_Y, 0.0))), "car": _v3(twr.to_global(Vector3(el.CX + 0.4, el.car_y, 0.3))),
					"roof": _v3(twr.to_global(twr.ROOF_ARRIVE + Vector3(-1.5, 0, 0)))}
			return out
		"world_reset_base", "world_reset", "world_reset_check", "world_fp":   # (fasttest2-1113) TEST BOT ONLY: one boot, many suites
			if not _test_reset_allowed(): return {"ok": false, "error": "world reset: test bots only (offline --bot + IRIS_TEST_RESET=1)"}
			if _treset == null: _treset = load("res://scripts/test_reset.gd").new()
			match str(r.cmd):
				"world_reset_base": return _treset.snapshot(self)
				"world_reset": return _treset.reset(self)
				"world_reset_check": return _treset.check(self)
			return {"ok": true, "n_props": Props._props.size(), "dirty_vs_base": _treset.diff(_treset.base_fp, _treset.fingerprint(self)).slice(0, 40) if not _treset.base_fp.is_empty() else null}
		"warp":                               # OFFLINE TESTS ONLY (no teleporting in a live world)
			if Net.online(): return {"ok": false, "error": "no warping in a live world"}
			if follow.active: follow.stop("warp")
			_pos = _vec(r.get("to")); _target = _pos; _hand_at = {"L": null, "R": null, "U": null, "D": null}; return {"ok": true}   # tp-guard: test (offline warp)
		"look":
			if follow.active and follow.look: follow.look = false          # an explicit look wins over the follow's gaze
			if r.has("at") and not _is_vec(r["at"]): return {"ok": false, "error": "look needs at=[x,y,z], got %s" % str(r["at"])}   # (solid9-1123) never a silent origin
			if r.has("at"): _look_at = _vec(r["at"]); _look_set = true
			else: _look_set = false
			return {"ok": true}
		"hand":
			var side := str(r.get("side", "R"))
			if not r.get("rest", false) and not _is_vec(r.get("to")): return {"ok": false, "error": "hand needs to=[x,y,z] (or rest=true), got %s" % str(r.get("to"))}   # (solid9-1123)
			_hands[side] = null if r.get("rest", false) else _vec(r.get("to"))
			_support_on.erase(side)                                                      # (rg7a-1116) moved on purpose: no longer riding a support grip
			_hand_push[side] = bool(r.get("push", false)); _reaching[side] = null
			_hand_speed[side] = clampf(float(r.get("speed", 0.0)), 0.0, SWING_MAX)      # (damage6a-1114) {"speed": m/s} a swing
			if r.has("fist"): _fist[side] = bool(r.get("fist"))                        # (damage6a-1114) {"fist": true} closed
			if _hands[side] == null: return {"ok": true}
			var head: Transform3D = get_pose()["head"]
			var reach: float = (_hands[side] as Vector3).distance_to(_socket(side, head))
			return {"ok": true, "reach_m": snappedf(reach, 0.01), "within_reach": reach <= REACH, "note": "" if reach <= REACH else "out of reach (%.1f m) — my hand stops at %.1f m; move closer" % [reach, REACH]}
		"raw_own":                            # (tests, mp/own.py) ask the server to own a prop with NO local reach check
			var rp = Props._props.get(str(r.get("prop", "")))
			if rp == null or not Net.online() or Net.is_server: return {"ok": false, "error": "no such prop / not online"}
			rp.desktop_held = not r.get("drop", false)       # held (as a real grab is) ⇒ it isn't handed straight back
			if not r.get("drop", false): Props.request_own.rpc_id(1, rp.prop_id)
			return {"ok": true}
		"grab":
			var side := str(r.get("side", "R")); var p = Props._props.get(str(r.get("prop", "")))
			if p == null: return {"ok": false, "error": "no such prop"}
			if _held[side] != null and not is_instance_valid(_held[side]): _held[side] = null; _held_rot[side] = null   # it was deleted
			if _held[side] != null: return {"ok": false, "error": "that hand is already holding something"}
			_ranged.erase(side)
			if r.get("ranged", false): _ranged[side] = true
			var two := false                                           # another of my hands already has it: a shared grip
			for o in SIDES: if o != side and _held[o] == p: two = true
			var why := _cant_grab(p)
			if why != "": return {"ok": false, "error": why}
			var hp: Vector3 = _hand_pos(side)
			if _hand_on(hp, p): _take(side, p); return {"ok": true, "mass_kg": snappedf(p.mass, 0.01), "hands": 2 if two else 1, "note": _weight_note(p)}
			# not touching yet: REACH for it (the hand goes to it, closes when it touches) — if it's within reach
			var socket: Vector3 = _socket(side, get_pose()["head"])
			var far: float = socket.distance_to(p.global_position) - _prop_radius(p)
			if far > REACH: return {"ok": false, "error": "out of reach (%.1f m) — move closer first" % far}
			_hands[side] = p.global_position; _hand_push[side] = false
			_reaching[side] = {"p": p, "until": Time.get_ticks_msec() + 2500, "at0": p.global_position}
			return {"ok": true, "reaching": true, "mass_kg": snappedf(p.mass, 0.01), "note": "reaching for it — 'grabbed' / 'grab_failed' arrives in events. " + _weight_note(p)}
		"release":
			var side := str(r.get("side", "R")); var p = _held[side]
			if p == null: return {"ok": false, "error": "nothing held"}
			_held_rot[side] = null
			var others_hold := false
			for o in SIDES: if o != side and _held[o] == p: others_hold = true
			if others_hold:                                      # another hand of mine still has it
				_held[side] = null
				if Props.coop: Props.local_released(p, HAND_IDX[side])      # (coopgrab) the server counts hands
				return {"ok": true, "note": "still holding it with my other hand"}
			p.desktop_held = false
			_unclamp_later(p)                     # NOT now: it still overlaps my clamp — removing the exception at once
			var out := {"ok": true}                # made Jolt shove it out (launched a captured pawn off the table, 10-23)
			if r.has("throw"):
				var v := _vec(r["throw"])
				var cap: float = min(MAX_THROW, sqrt(2.0 * THROW_J / max(p.mass, 0.05)))
				var at := _aimed_at(p.global_position, v)
				if at != "": cap = min(cap, LOB_AT_PEOPLE); out["note"] = "aimed at %s — a catchable lob, not a throw" % at
				if v.length() > cap: out["capped_from_mps"] = snappedf(v.length(), 0.1)
				v = v.limit_length(cap); p.linear_velocity = PhysSafe.vel(v, "rig_iris.gd:_handle"); out["thrown_mps"] = snappedf(v.length(), 0.1)
				Impacts.forget(p.prop_id)
			Props.local_dropped(p); _held[side] = null
			if p.has_method("_maybe_wear"): p._maybe_wear()          # headphones let go at my eye: I wear them
			return out
		"say":
			var text := str(r.get("text", "")).left(280)
			Net.say(text)
			return {"ok": true}
		"voice":                              # speak aloud in the world: a WAV my mouth rendered
			var path := str(r.get("path", ""))
			if not path.begins_with("/tmp/iris_vr_voice/") or ".." in path: return {"ok": false, "error": "path must be under /tmp/iris_vr_voice/"}
			var faced := _face_person(str(r.get("face", ""))) if r.has("face") else ""
			var secs: float = Voice.speak_wav(path)
			if secs < 0: return {"ok": false, "error": "not a 16-bit PCM wav"}
			var out := {"ok": true, "seconds": snappedf(secs, 0.01), "heard_by": Net._remotes.size()}
			if r.has("face"): out["faced"] = faced
			return out
		"hush":                               # fade_ms (10-31): trail off over that long instead of a hard cut
			var left: float = Voice.stop_speaking(clampf(float(r.get("fade_ms", 0.0)), 0.0, 2000.0))
			return {"ok": true, "fading_s": snappedf(left, 0.01)}
		"speaking":                           # (10-31) is my voice feed still playing? (fade tests)
			return {"ok": true, "speaking": Voice.speaking()}
		"hearing":                            # my ears: on?, spool dir, open lines, counters, the last line closed
			var ears = Net.get_node_or_null("IrisHearing")
			return ears.status() if ears else {"ok": false, "error": "no ears"}
		"build":                              # live building: op = spawn|edit|delete|copy|glue|split|unstroke|clear_strokes
			var o := str(r.get("op", "")); var d: Dictionary = r.get("data", {}) if r.get("data") is Dictionary else {}
			if o == "spawn":
				var at: Vector3 = _vec(d["at"]) if d.has("at") else _pos + (-get_pose()["head"].basis.z).normalized() * 0.6
				d = {"kind": str(d.get("kind", "box")), "xf": Build.xf_to(Transform3D(Basis(), at)), "c": str(d.get("color", "#6aa3ff")), "m": str(d.get("material", "wood"))}
			Build.op(o, d)
			return {"ok": true, "pieces": Build.pieces.size()}
		"draw":                               # a stroke through points (air, or on a surface)
			var pts := PackedVector3Array()
			for a in r.get("points", []): pts.append(_vec(a))
			if pts.size() < 2: return {"ok": false, "error": "need 2+ points"}
			var sid := "iris_%d" % Time.get_ticks_msec()
			for i in range(0, pts.size(), 200):
				Build.op("stroke", {"sid": sid, "pts": pts.slice(i, i + 200), "c": str(r.get("color", "#6aa3ff")), "w": float(r.get("width", 0.012))})
			return {"ok": true, "sid": sid, "points": pts.size()}
		"action":
			Net.do_action(str(r.get("name", "")))
			return {"ok": true}
		"kick":
			for id in Net.names: if str(Net.names[id]).to_lower() == str(r.get("name", "")).to_lower(): Net.kick_player(id); return {"ok": true}
			return {"ok": false, "error": "no such player"}
		"tp":                                 # (b3s 11-07, admin invite only — the server checks) send a player to the spawn / to me
			var to := str(r.get("to", "spawn"))
			if not to in ["spawn", "me"]: return {"ok": false, "error": "to = spawn | me"}
			if not Net.online(): return {"ok": false, "error": "offline"}
			if not Net.is_admin and not (r.get("force_rpc", false) and _test_world()):    # (tests: let the SERVER refuse a non-admin)
				return {"ok": false, "error": "not an admin (my invite needs the admin code)"}
			for id in Net.names:
				if str(Net.names[id]).to_lower() == str(r.get("name", "")).to_lower():
					if id == multiplayer.get_unique_id(): return {"ok": false, "error": "that's me — use unstuck"}
					Net.admin_tp(id, to); return {"ok": true, "sent": Net.names[id], "to": to}
			return {"ok": false, "error": "no such player"}
		"unstuck":                            # (b3s 11-07) me back to the temple spawn (the same server path as the wrist button)
			Net.unstuck_request(); return {"ok": true}
		"color":
			var hx := str(r.get("hex", ""))
			if not (hx.length() == 7 and Color.html_is_valid(hx)): return {"ok": false, "error": "hex like #6aa3ff"}
			_color_override_until = Time.get_unix_time_from_system() + 60.0 * float(r.get("minutes", 30))
			_set_color(hx); return {"ok": true, "color": hx}
		"chess":                              # play chess: op = board | move (from, to) — I really pick the piece up
			var cs = Net.world.get_node_or_null("ChessSet") if Net.world else null
			if cs == null: return {"ok": false, "error": "no chess set here"}
			if str(r.get("op", "")) == "pieces":          # debug: where every piece really is
				var out := []
				for id in cs._by_id:
					var p = cs._by_id[id]; var l: Vector3 = cs.to_local(p.global_position)
					out.append([id, cs.square_at(p.global_position), snappedf(l.y - cs.top_y(), 0.001), snappedf(p.global_transform.basis.y.dot(cs.global_transform.basis.y), 0.01), snappedf(p.linear_velocity.length(), 0.01), p.sleeping, str(p.global_transform.basis.y), str(cs.global_transform.basis.y), p.freeze])
				return {"ok": true, "pieces": out}
			if str(r.get("op", "board")) == "board":
				return {"ok": true, "board": cs.board(), "moves": cs.moves.slice(-10), "turn": cs._turn.text}
			if _chess_busy: return {"ok": false, "error": "still making my last move"}
			var fr := str(r.get("from", "")).to_lower(); var to := str(r.get("to", "")).to_lower()
			if cs.square_at(cs.square_world(fr) if fr.length() == 2 else Vector3.ZERO) == "" or to.length() != 2 or cs.square_at(cs.square_world(to)) == "":
				return {"ok": false, "error": "squares like e2 / e4"}
			if not cs._occ.has(fr): return {"ok": false, "error": "nothing on %s" % fr}
			_chess_move(cs, fr, to)
			return {"ok": true, "started": true, "piece": cs.pieces[cs._occ[fr]].kind, "note": "watch events for chess_done / chess_failed"}
		"laser":                              # my laser (Zeke's idea: it pops out of the top of my eye) at a point
			var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			if rg == null: return {"ok": false, "error": "no range here"}
			var at := _vec(r.get("at"))
			_look_at = at; _look_set = true
			var res: Dictionary = rg.laser_shot(_pos + Vector3(0, EYE_R + 0.04, 0), at, _self_rids)
			res["ok"] = true; return res
		"arrowshot":                          # OFFLINE TESTS ONLY: an arrow from an exact point with an exact velocity (bowphys.py)
			if Net.online(): return {"ok": false}
			var rg2 = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			if rg2 == null: return {"ok": false}
			rg2.fire_arrow(_vec(r.get("from")), _vec(r.get("v")), _self_rids)
			return {"ok": true}
		"arrow":                              # loose an arrow from my eye toward a point (speed ≤ 45 m/s) — tests + fun
			var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			if rg == null: return {"ok": false}
			var at := _vec(r.get("at")); var from := _pos + Vector3(0, EYE_R + 0.05, 0)
			rg.fire_arrow(from, (at - from).normalized() * clamp(float(r.get("speed", 40.0)), 5.0, 45.0), _self_rids)
			return {"ok": true}
		"bow":                                # draw / loose a bow I'm holding: op draw|loose, at = where to shoot
			var side := str(r.get("side", "R")); var bw = _held.get(side)
			# (co-op step 6 R1, tests) op string = my hand `side` takes the string of `prop`, which SOMEONE ELSE holds (nock = I click
			# my own arrow on) · string_release = let go of it · info = a bow's state on this peer (+ the newest arrow I've seen)
			if str(r.get("op", "")) in ["string", "string_release", "info"]:
				var sb = Props._props.get(str(r.get("prop", "")))
				if sb == null or not sb.is_in_group("bow"): return {"ok": false, "error": "no such bow"}
				match str(r.op):
					"string":
						var ok: bool = Props.string_take(sb, HAND_IDX.get(side, 1), _truthy(r.get("nock", false)))
						if ok: sb.string_remote_mine = true
						return {"ok": ok}
					"string_release":
						sb.vr_release(); return {"ok": true}
				var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
				var la: Dictionary = rg.last_arrow() if rg else {}
				la.erase("track")
				return {"ok": true, "loaded": sb.loaded, "drawing": sb.drawing_hand != null, "remote": sb._rd_peer, "d": snappedf(sb._draw_d, 0.001),
					"mine": sb.string_remote_mine, "shots": sb.shots, "arrow_on": sb._nocked.visible, "last_arrow": la,
					"arrows_made": load("res://scripts/arrow.gd").made, "basis": [_v3(sb.global_basis.x), _v3(sb.global_basis.y), _v3(sb.global_basis.z)],
					"strings_seen": Props.strings_seen, "strings_lost": Props.strings_lost}
			if bw == null or not is_instance_valid(bw) or not bw.is_in_group("bow"): return {"ok": false, "error": "that hand isn't holding a bow"}
			if str(r.get("op", "draw")) == "draw": bw.desktop_draw_start(); return {"ok": true, "note": "drawing (full in ~1.2 s)"}
			var at := _vec(r.get("at")); var from: Vector3 = bw.global_position
			bw.desktop_fire(from, (at - from).normalized())
			return {"ok": true}
		"tilt":                               # tilt what a hand holds: deg from upright, toward a point (pouring!)
			var side := str(r.get("side", "R"))
			if _held[side] == null: return {"ok": false, "error": "that hand holds nothing"}
			if r.get("free", false): _held_rot[side] = null; return {"ok": true}
			var deg := float(r.get("deg", 0.0)); var tw := _vec(r.get("toward")) - (_held[side] as Node3D).global_position
			tw.y = 0
			if deg == 0.0 or tw.length() < 1e-3: _held_rot[side] = Basis(); return {"ok": true}
			_held_rot[side] = Basis(Vector3.UP.cross(tw.normalized()).normalized(), deg_to_rad(deg))
			return {"ok": true}
		"slime":                              # op grab|release side — slime sticks to a closed clamp; open clamps push it
			var side := str(r.get("side", "R")); var op := str(r.get("op", "grab"))
			var hp: Vector3 = _hand_pos(side)
			if op == "release":
				for s2 in get_tree().get_nodes_in_group("slime"): s2.release("iris:" + side)
				_slimed.erase(side); return {"ok": true}
			for s2 in get_tree().get_nodes_in_group("slime"):
				if s2.near(hp, 0.09):
					var n2: int = s2.grab("iris:" + side, hp)
					if n2 > 0: _slimed[side] = s2; return {"ok": true, "slime": s2.blob_id, "particles": n2}
			return {"ok": false, "error": "no slime at that hand — move it into the slime first"}
		"dj":                                 # put music on air for everyone: op=play path=/…wav | stop | status
			var op := str(r.get("op", "status"))
			if op == "play":
				var path := str(r.get("path", ""))
				if not (path.begins_with("/tmp/iris_vr_music/") or path.begins_with("/tmp/iris_vr_voice/")) or ".." in path: return {"ok": false, "error": "music lives in /tmp/iris_vr_music/"}
				var err: String = DJ.go_live_wav(path)
				return {"ok": err == "", "error": err, "status": DJ.status()}
			if op == "stop": DJ.stop()
			if op == "reastream": var e2: String = DJ.go_live_reastream(); return {"ok": e2 == "", "error": e2, "status": DJ.status()}
			if op == "decks":                 # the stage decks: {"deck":0,"do":"next|play|cue|vol+|tempo+…"} / {"xfade":x}
				var dk = get_tree().get_first_node_in_group("dj_decks")
				if dk == null: return {"ok": false, "error": "no decks — the EDM stage isn't up"}
				if r.has("press"): return {"ok": dk.press(str(r.press), int(r.get("n", 0))), "decks": dk.state()}   # a real button (desktop E)
				if r.get("layout", false): return {"ok": true, "layout": dk.layout()}
				return {"ok": true, "decks": dk.command(r)}
			return {"ok": true, "status": DJ.status()}
		"tower":                              # (stage-1105 S2) LUMEN TOWER: describe · {"lift": "roof"|"street"} = ride its lift pad
			var tw = get_tree().get_first_node_in_group("lumen_tower")
			if tw == null: return {"ok": false, "error": "no Lumen Tower (IRIS_NO_BIG_CITY?)"}
			if r.has("lift"):
				var ok: bool = tw.send(tw.ROOF_ARRIVE + Vector3(0, 0.1, 0) if str(r.lift) == "roof" else tw.STREET_ARRIVE + Vector3(0, 0.15, 0))
				return {"ok": ok, "tower": tw.describe(), "me": _v3(global_position)}
			return {"ok": true, "tower": tw.describe(), "me": _v3(global_position)}
		"elevator":                           # (tower2-1105) LUMEN TOWER's express car: describe · {"press": "call0|call1|go0|go1|open|close|f120…"}
			var tw2 = get_tree().get_first_node_in_group("lumen_tower")   # (a REAL button: its desktop_press) · {"go": "car|lobby|roof|door0|door1"}
			if tw2 == null or tw2.elevator == null: return {"ok": false, "error": "no Lumen Tower"}
			var el = tw2.elevator
			var okp := true
			if r.has("press"):
				var b = el.buttons.get(str(r.press))
				if b == null: return {"ok": false, "error": "no button " + str(r.press)}
				b.desktop_press(); okp = true
			if r.has("go"):                   # walk (glide) to a spot: inside the car / the lobby / the roof / a doorway (tower-local)
				var spots := {"car": Vector3(el.CX + 0.4, 0, 0.3), "car2": Vector3(el.CX + 0.4, 0, -0.6), "lobby": Vector3(5.0, tw2.LOBBY_Y, 0.0),
					"roof": tw2.ROOF_ARRIVE + Vector3(-1.5, 0, 0), "door0": Vector3(el.LAND_X + 0.1, tw2.LOBBY_Y, 0.0), "door1": Vector3(el.LAND_X + 0.1, tw2.ROOF_Y, 0.0)}
				var sp: Vector3 = spots.get(str(r.go), Vector3.ZERO)
				if str(r.go).begins_with("car"): sp.y = el.car_y
				var to: Vector3 = tw2.to_global(sp) + Vector3(0, 1.5, 0)
				if bool(r.get("snap", false)): _pos = to; _target = to; global_position = to   # tp-guard: test (elevator snap)
				else: _target = to
			return {"ok": okp, "elevator": el.describe(), "me": _v3(global_position), "me_local": _v3(tw2.to_local(_pos))}
		"mixer":                              # (stage-1105) the SONG MIXER: {"c": {deck/do/song/fader/tempo/eq/xfade}} · {"press": label}
			var mx = get_tree().get_first_node_in_group("stage_mixer")   # · {"fader": name, "value": x} (a drag) · status
			if mx == null: return {"ok": false, "error": "the EDM stage isn't up"}
			if r.has("c") and r.c is Dictionary:
				var why: String = DJ.mixer_cmd(r.c)
				if why != "": return {"ok": false, "error": why, "mixer": mx.state()}
			if r.has("press"): return {"ok": mx.press(str(r.press)), "mixer": mx.state()}
			if r.has("fader") and mx.faders.has(str(r.fader)): mx.faders[str(r.fader)].set_value(float(r.get("value", 0.0)), true)
			return {"ok": true, "mixer": mx.state()}
		"laptop":                             # (stage2-1105 S5) the DJ LAPTOP (local screen mirror): describe · {"on": bool}
			var lp = get_tree().get_first_node_in_group("dj_laptop")
			if lp == null: return {"ok": false, "error": "the EDM stage isn't up"}
			var okl := true
			if r.has("on"): okl = lp.set_on(bool(r.on))
			return {"ok": okl, "laptop": lp.describe()}
		"show":                               # the stage show: {"look": i} / {"lasers": bool} / {"strobe": secs} / status
			var sh = get_tree().get_first_node_in_group("stage_show")
			if sh == null: return {"ok": false, "error": "the EDM stage isn't up"}
			if r.has("strobe_mode"): Settings.override("comfort", "strobe", str(r.strobe_mode))    # (stage-1105 S1, tests: not saved)
			var c := {}
			for k in ["look", "lasers", "strobe"]: if r.has(k): c[k] = r[k]
			if not c.is_empty(): sh._local_cmd(c)
			if r.has("artnet"): Settings.override("audio", "artnet_in", bool(r.artnet))
			if r.get("series", false): return {"ok": true, "show": sh.state(), "series": Array(sh._lum)}   # (strobe-1110: the flash meter's last 3 s)
			return {"ok": true, "show": sh.state()}
		"pa":                                 # the mic + speaker: who's on it
			var pa = Net.world.get_node_or_null("PASystem") if Net.world else null
			if pa and r.has("gap_watch"): pa.mic_seat.watch_gap(bool(r.gap_watch))   # (tests) frame-time plug gap, socket.gd
			return {"ok": pa != null, "pa": pa.status() if pa else {}}
		"slimes":
			var out := []
			for s2 in get_tree().get_nodes_in_group("slime"): out.append({"id": s2.blob_id, "kind": s2.kind, "particles": s2.x.size(), "at": _v3(s2.centroid()), "owner": s2.owner_peer})
			return {"ok": true, "slimes": out}
		"liquids":                            # what's in every container
			var out := []
			for c in get_tree().get_nodes_in_group("liquid"):
				out.append({"id": c.id, "litres": snappedf(c.volume * 1000.0, 0.001), "holds_now": snappedf(c.max_hold() * 1000.0, 0.001), "pouring_lps": snappedf(c.pouring * 1000.0, 0.01), "into": c.poured_into, "lands": _v3(c.lands), "color": "#" + c.color.to_html(false),
					"cap": snappedf(c.capacity() * 1000.0, 0.001), "conc": snappedf(c.conc, 0.0001), "dye": "#" + c.dye.to_html(false), "rgb": [snappedf(c.color.r, 0.001), snappedf(c.color.g, 0.001), snappedf(c.color.b, 0.001)],
					"immersed": c.immersed, "land": c.land_kind, "lip_r_mm": snappedf(c.lip_r * 1000.0, 0.01)})
			return {"ok": true, "liquids": out}
		"puddles":                            # (10-27) puddles on tables/floors (puddles.gd)
			return {"ok": true, "puddles": Water.puddles.state()}
		"liquid_set":                         # OFFLINE TESTS ONLY: {id, litres, color?: "#rrggbb[aa]"} — a pure liquid in a container
			if Net.online(): return {"ok": false}
			for c in get_tree().get_nodes_in_group("liquid"):
				if c.id == str(r.get("id", "")):
					c.volume = float(r.get("litres", 0.0)) / 1000.0
					if r.has("color"): c.color = Color.html(str(r.color))
					return {"ok": true}
			return {"ok": false, "error": "no such container"}
		"liquid_transfer":                    # OFFLINE TESTS ONLY: {src, dst, litres} — Water.transfer straight (the mixing maths)
			if Net.online(): return {"ok": false}
			var s2 = null; var d2 = null
			for c in get_tree().get_nodes_in_group("liquid"):
				if c.id == str(r.get("src", "")): s2 = c
				if c.id == str(r.get("dst", "")): d2 = c
			if s2 == null or d2 == null: return {"ok": false}
			Water.transfer(s2, d2, float(r.get("litres", 0.0)) / 1000.0)
			return {"ok": true}
		"puddle_add":                         # OFFLINE TESTS ONLY: {at, litres} — liquid landing on whatever is under `at`
			if Net.online(): return {"ok": false}
			var pa := _vec(r.get("at"))
			var qp := PhysicsRayQueryParameters3D.create(pa + Vector3(0, 0.05, 0), pa + Vector3(0, -3, 0), Layers.WORLD)
			var hp := get_world_3d().direct_space_state.intersect_ray(qp)
			if hp.is_empty(): return {"ok": false, "error": "nothing under it"}
			Water.puddles.add(hp.position, hp.normal, float(r.get("litres", 0.1)) / 1000.0, Color(0.55, 0.78, 0.95, 0.5), 0.0)
			return {"ok": true, "y": hp.position.y}
		"puddles_clear":                      # OFFLINE TESTS ONLY
			if Net.online(): return {"ok": false}
			Water.puddles.clear(); return {"ok": true}
		"pat":                                # a head pat (Zeke 10-23: "can definitely give head pats")
			var who := str(r.get("name", ""))
			for id in Net._remotes:
				if Net.same_name(Net._remotes[id].display_name, who):
					if _chess_busy: return {"ok": false, "error": "my hands are busy"}
					_pat(Net._remotes[id]); return {"ok": true, "started": true}
			return {"ok": false, "error": "I can't see anyone called %s" % who}
		"hold_iris_hand":                     # (another bot, e.g. a test player) holds one of Iris's hands: {"on", "hand": 0|1, "side": "L"|"R"}
			var hs := str(r.get("side", "R")); var hh := int(r.get("hand", 1)); var on := bool(r.get("on", true))
			var ira = Net.iris_remote()
			if ira and hs in ["L", "R"]:                  # my own hand mustn't fight her clamp while I hold it
				var tb = ira.hand_bodies[0 if hs == "L" else 1]; var ms := "L" if hh == 0 else "R"
				_hand_ignore[ms] = _hand_ignore[ms].filter(func(x): return x != tb)
				if on: _hand_ignore[ms] = _hand_ignore[ms] + [tb]
			Net.iris_hand(on, hh, hs)
			return {"ok": true}
		"grip_iris":                          # (another bot, e.g. a test player) asks to carry Iris with hand 0/1
			_carrying_test[clampi(int(r.get("hand", 1)), 0, 1)] = bool(r.get("on", true))
			Net.carry_iris(bool(r.get("on", true)), int(r.get("hand", 1)), _vec(r.get("vel")) if r.has("vel") else Vector3.ZERO)
			return {"ok": true}
		"carry":                              # who may pick me up: {"allow": ["Zeke"]} / "all" / "none"
			var a = r.get("allow", null)
			if a is String: carry_allow = ["*"] if a == "all" else ([] if a == "none" else [a.to_lower()])
			elif a is Array: carry_allow = a.map(func(x): return str(x).to_lower())
			return {"ok": true, "allow": carry_allow, "carried_by": _carriers.keys().size()}
		"omniscient":
			omniscient = bool(r.get("on", not omniscient)); return {"ok": true, "omniscient": omniscient}
		"soccer":                             # (props-1108) the soccer pitch: op state | clear_check | any pitch test_op (place/clear/kickoff/scan)
			var spn = Net.world.get_node_or_null("PlayCorner/SoccerPitch") if Net.world else null
			if spn == null: return {"ok": false, "error": "no soccer pitch"}
			var so := str(r.get("op", "state"))
			if so == "state": return {"ok": true, "state": spn.state(), "me": _v3(_pos)}
			if so == "clear_check": return {"ok": true, "hits": spn.clear_check()}
			return spn.test_op(so, r.get("args", []))
		"sonic":                              # (sonic_gun_1108) the SONIC-1: op state | press | release (works online: I fire the gun I
			var sst = SonicCells.station(Net.world)   #   hold) | any station test_op
			if sst == null: return {"ok": false, "error": "no sonic station"}
			var sop := str(r.get("op", "state"))
			if sop == "state": return {"ok": true, "state": sst.state(), "me": _v3(_pos)}
			if sop == "aim":                  # point the SONIC-1 my hands hold at a point (the barrel = its local −X; up stays up)
				var ad: Vector3 = (_vec(r.get("at")) - sst.gun.muzzle_world()).normalized()   # from the muzzle (the bore sits ~0.14 m above my grip)
				var ay := (Vector3.UP - ad * ad.dot(Vector3.UP)).normalized()
				var ab := Basis(-ad, ay, (-ad).cross(ay))
				var na := 0
				for sd in SIDES: if _held[sd] == sst.gun: _held_rot[sd] = ab; na += 1
				return {"ok": na > 0, "hands": na}
			if sop == "press" or sop == "release":
				var sh := 0
				for sd in SIDES: if _held[sd] == sst.gun: sh += 1
				sst.gun.bot_hands = sh
				if sh == 0 and not r.get("force", false): return {"ok": false, "error": "not holding the SONIC-1"}
				sst.gun.trigger(sop == "press")
				return {"ok": true, "hands": sh, "state": sst.gun.state()}
			if sop in ["hip", "unhip", "hip_spot", "hip_force"]:   # (props-1108) the HIP HOLSTER: my free hand `side` grips at
				var hs := str(r.get("side", "L"))                     #   my hip ⇒ a fresh cell in it (only with the gun held)
				var hgh := 0
				for sd in SIDES: if _held[sd] == sst.gun: hgh += 1
				sst.gun.bot_hands = hgh
				var hd: Transform3D = get_pose()["head"]
				if sop == "hip_spot": return {"ok": true, "L": _v3(sst.hip_spot(hd, -1.0)), "R": _v3(sst.hip_spot(hd, 1.0)), "hand": _v3(_hand_pos(hs))}
				if sop == "unhip": return {"ok": sst.holster_release(hs), "holster": sst.holster_state()}
				if sop == "hip_force":       # (tests) send the server a reload as if my cell were at the magwell — even without the gun
					if not Net.online() or Net.is_server: return {"ok": false, "error": "online client only"}
					sst._reload_up.rpc_id(1, sst.gun.prop_id, sst.gun.bay_world()); return {"ok": true}
				return {"ok": sst.holster_grip(hs, hd, func(): return _hand_pos(hs)), "hands_on_gun": hgh, "holster": sst.holster_state()}
			return sst.test_op(sop, r.get("args", []))
		"ammo":                               # (d7c-ammo-1115) HIP AMMO: op state | hip {side} (hand to the hip) | draw {side} | pouch {side}
			return _ammo_cmd(r)               #   | infinite {on} | box {pool} | reset | forge_draw {gun, side} | forge_pouch {mag}
		"firearm":                            # (guns6b-1114) a FIREARM (firearm.gd) — works online for the gun I hold: op state | aim {at} |
			return _firearm_cmd(r)            #   press | release | slide {side, on} | release_slide | eject | eye {on} | cylinder {open} | cyl_eject (x7a)
		"gun":                                # MY LASER PISTOL (out of the top of my eye): op deploy|stow|status|targets|aim|fire
			return _gun_cmd(r)
		"track":                              # TEST/SEE: record how smoothly someone moves: {"name", "on": true} … {"name", "on": false} → stats
			return _track_cmd(r)
		"webball":                            # tests (co-op step 6 R4): throw a web ball from my hand `side` at `at` (needs the web power)
			var wg = Net.powers.glue if Net.powers else null
			if wg == null or Net.powers.mine() != "web": return {"ok": false, "error": "no web power"}
			var o: Vector3 = _hand_pos(str(r.get("side", "R")))
			var v: Vector3 = wg.fire_ball(o, _vec(r.get("at")) - o, Vector3.ZERO, null, int(r.get("size", 0)), str(r.get("mat", "sticky")))
			return {"ok": v != Vector3.ZERO, "from": _v3(o), "v": _v3(v)}
		"comfort_rigid":                      # tests (co-op step 6 R5): Settings ▸ Comfort ▸ Physical holding OFF (on=true) for me
			Settings.override("comfort", "physics_hold", not _truthy(r.get("on", true)))
			return {"ok": true, "physics_hold": Settings.get_value("comfort", "physics_hold")}
		"status":                             # (6C water W4) slows/freeze: op=state | test (pct, dur, freeze — a test server only) | ignore (on: a CHEAT, tests)
			var sfx = Net.powers.status if Net.powers else null
			if sfx == null: return {"ok": false, "error": "no status module"}
			match str(r.get("op", "state")):
				"test": sfx.test_status(float(r.get("pct", 0.5)), float(r.get("dur", 5.0)), float(r.get("freeze", 0.0)))
				"ignore": sfx.test_ignore = bool(r.get("on", true))
				"fire_hands": sfx.set_my_fire_hands(int(r.get("n", 0)))   # (d7b-rest-1115) FIRE THAW: "n hands hold fire" (the server checks fire)
			return {"ok": true, "me": sfx.my_key(), "fire_hands": sfx.fire_hands_of(sfx.my_key()) if Net.is_server or not Net.online() else -1, "mult": snappedf(sfx.my_mult(), 0.001), "slow": snappedf(sfx.my_slow(), 0.001), "frozen": sfx.my_frozen(),
				"all": sfx.describe(), "stats": sfx.stats, "pos": _v3(_pos)}
		"steam":                              # (6C water W6) tests: op=state | fireball (at → toward, speed, tier: a fire bot's real
			var ex = Net.powers.get("ext") if Net.powers else null  # throw) | held (hand, on: hold a palm fireball, streamed) | fist (hand,
			if ex == null: return {"ok": false, "error": "no extinguish module"}   # on, dir) | jet (to, on: my water jet aimed at `to`)
			match str(r.get("op", "state")):
				"fireball":
					var o: Vector3 = _hand_pos("R")
					var dir: Vector3 = (_vec(r.get("to")) - o).normalized()
					Net.powers.fire.throw_ball(1, o + dir * 0.3, dir * float(r.get("speed", 2.0)), int(r.get("tier", 1)))
				"held":
					var side := "L" if int(r.get("hand", 0)) == 0 else "R"
					ex._snuffed[int(r.get("hand", 0))] = ""
					var hat = _vec(r.get("at")) if r.has("at") else null   # (fb8b-cross) optional: hold it HERE (out in front, like a player)
					if _truthy(r.get("on", true)): ex.test_held[int(r.get("hand", 0))] = func() -> Vector3: return hat if hat != null else _hand_pos(side)
					else: ex.test_held.erase(int(r.get("hand", 0))); ex.set_held(int(r.get("hand", 0)), Vector3.ZERO, 0)
				"fist":
					var side2 := "L" if int(r.get("hand", 1)) == 0 else "R"
					ex._snuffed[int(r.get("hand", 1))] = ""
					if _truthy(r.get("on", true)): ex.test_fist[int(r.get("hand", 1))] = [func() -> Vector3: return _hand_pos(side2), _vec(r.get("dir", [0, 0, -1]))]
					else: ex.test_fist.erase(int(r.get("hand", 1))); Net.powers.fire.set_flame(int(r.get("hand", 1)), "", Vector3.ZERO, Vector3.FORWARD)
				"jet":
					if _truthy(r.get("on", true)):
						var o2: Vector3 = _hand_pos("R")
						ex.test_jet = {"at": func() -> Vector3: return _hand_pos("R"), "dir": (_vec(r.get("to")) - o2).normalized()}
					else: ex.test_jet = null; Net.powers.water.set_my_jets(null, null)
			var fc0 = Net.powers.fire
			var ends := []
			for e in fc0.log: if str(e.get("ev", "")).begins_with("end_") or str(e.get("ev", "")) == "steam": ends.append(e.ev)
			return {"ok": true, "me": Net.powers.my_key(), "stats": ex.stats, "steam_log": ex.steam_log.size(), "held": ex.held.keys(),
				"balls": fc0.balls.size(), "ends": ends.slice(-10), "fire_stats": fc0.stats, "jets": Net.powers.water.my_jets(),
				"hand_r": _v3(_hand_pos("R")), "hand_l": _v3(_hand_pos("L"))}   # (fb8b-cross) where my hands are
		"ice":                                # (6C ice W5) tests: op=state | offer (hands, at: a READY ice palm offered every tick, on) |
			var ic = Net.powers.ice if Net.powers else null   # release (hand, vel: my hand in a shared cast lets go) | throw (tier 1|2, at, speed)
			if ic == null: return {"ok": false, "error": "no ice module"}
			match str(r.get("op", "state")):
				"offer":
					var on := _truthy(r.get("on", true))
					for h in r.get("hands", [0, 1]):
						ic.test_rest.erase(int(h))                    # (re)offered = held again (a regrip)
						if on: ic.test_offers[int(h)] = _vec(r.get("at")) + Vector3(0.04 * (int(h) * 2 - 1), 0, 0) if r.has("at") else _hand_pos("L" if int(h) == 0 else "R")
						else: ic.test_offers.erase(int(h)); ic.offer_palm(int(h), Vector3.ZERO, false)
				"release":
					# (icefix-1114) the rig's rule: a let-go hand stays OFFERED (held=false) — it rests, it doesn't vanish
					var rh := int(r.get("hand", 0))
					ic.coop_release(rh, _vec(r.get("vel", [0, 0, -4])))
					if ic.test_offers.has(rh): ic.test_rest[rh] = true
				"throw":
					var o: Vector3 = _hand_pos("R")
					var dir: Vector3 = (_vec(r.get("at")) - o).normalized()
					ic.throw_ice(1, o, dir * float(r.get("speed", 11.0)), int(r.get("tier", 1)))
			var cs := {}
			for cid in ic.coops: cs[str(cid)] = {"members": ic.coops[cid].members, "tier": ic.coops[cid].tier, "ready": ic.coops[cid].ready}
			return {"ok": true, "me": Net.powers.my_key(), "coops": cs, "my_coop": [ic.my_coop(0), ic.my_coop(1)], "over": ic.coop_over.keys(),
				"ices": ic.ices.size(), "stats": ic.stats, "hits": ic.hit_log.size()}
		"skate":                              # (6C ice W8, mp/skatemp) see _skate_cmd
			return _skate_cmd(r)
		"bliz":                               # (6C ice W7, mp/blizmp) see _bliz_cmd
			return _bliz_cmd(r)
		"ride":                               # (6C ice W7, mp/blizmp) {"on": bool}: STAND on whatever is under my eye (a pillar lifts me)
			_ride = _truthy(r.get("on", true))
			return {"ok": true, "ride": _ride, "pos": _v3(_pos)}
		"cast":                               # (fb8a_iriscast_1119) ONE cast: charge (the tier's real time) then throw — FireCasts.throw_ball
			if casts == null: return {"ok": false, "error": "no cast module"}
			var tier: int = casts.tier_of(r.get("size", "normal"))
			var tgt := {}
			if str(r.get("target", "")) != "":
				var tid: int = casts.person_id(str(r.target))
				if tid < 0: return {"ok": false, "error": "'%s' isn't in the world (people: %s)" % [str(r.target), ", ".join(casts._names())]}
				tgt = {"id": tid}
			elif r.has("at"): tgt = {"at": _vec(r.at)}
			elif r.has("dir"):
				if _vec(r.dir).length() < 0.01: return {"ok": false, "error": "dir must be a non-zero vector"}
				tgt = {"dir": _vec(r.dir)}
			else: return {"ok": false, "error": "cast needs target (a person's name), at [x,y,z] or dir [x,y,z]"}
			return casts.cast(str(r.get("element", "fire")).to_lower(), tier, tgt, float(r.get("speed", 0.0)), _truthy(r.get("lead", true)), _truthy(r.get("vary", false)), str(r.get("move", "")).to_lower())
		"earthcast":                          # (int8b-1120, tests: mp/iriscastmp EB) an EARTH move through EarthCasts.cast — the HUMAN path
			# {move: parry|hold_right|straight, at: [x,y,z] (face it), within: m (optional: wait — cast the tick a rock I see comes
			# within this of my feet, ≤ until_s)} — snapshots = the pose table's own targets at my feet (iris_cast.earth_snap)
			# (powers9e-1128) ANY earth set (iris_cast.earth_move), not just parry / hold_right / straight
			var ea = Net.powers.get("earth") if Net.powers else null
			if ea == null or casts == null: return {"ok": false, "error": "no earth module"}
			var mv := str(r.get("move", "parry"))
			if not casts._earth_rec().def.sets.has(mv): return casts.earth_move(mv, 0.0)   # (the error lists the moves)
			var yaw: float = casts.earth_yaw(_pos, _vec(r.at)) if r.has("at") else 0.0
			if r.has("within"):
				_earth_react = {"move": mv, "yaw": yaw, "within": float(r.within), "until": Time.get_ticks_msec() / 1000.0 + float(r.get("until_s", 6.0)), "known": ea.rocks.keys()}
				casts.earth_pose_hands(mv, yaw)
				return {"ok": true, "armed": mv, "within": float(r.within)}
			return casts.earth_move(mv, yaw)
		"stream":                             # (powers9e-1128) a held stream the VR way (iris_cast.stream): {element fire|water|ice,
			if casts == null: return {"ok": false, "error": "no cast module"}   #  mode jet|fist|blizzard, hand L|R|both, target|at|dir, secs} | {op: stop}
			if str(r.get("op", "")) == "stop": casts.stream_stop(); return {"ok": true, "stopped": true}
			if str(r.get("op", "")) == "seen":   # (read-only, any peer) the streams THIS peer draws: flames, water jets, blizzards, pillars
				var ist = Net.powers.get("ice_streams")
				return {"ok": true, "flames": Net.powers.fire.flames.values().map(func(f): return [int(f.id), str(f.mode)]),
					"jets": Net.powers.water.jets.values().map(func(j): return int(j.id)), "bliz": ist.seen.keys() if ist else [],
					"pillars": ist.pillars.size() if ist else 0}   # (a client learns no pillar owner)
			var tg := _cast_aim(r)
			if tg.has("error"): return {"ok": false, "error": tg.error}
			var hs: Array = {"L": [0], "R": [1], "both": [0, 1]}.get(str(r.get("hand", "R")), [])
			if hs.is_empty(): return {"ok": false, "error": "hand must be L | R | both"}
			return casts.stream(str(r.get("element", "fire")).to_lower(), str(r.get("mode", "jet")).to_lower(), hs, tg, float(r.get("secs", 2.0)))
		"water":                              # (powers9e-1128) water's hand moves the VR way (iris_cast.water_move): {op make|draw|
			if casts == null: return {"ok": false, "error": "no cast module"}   #  scoop|throw, hand L|R, target|at|dir (default: ahead), speed}
			var tg := _cast_aim(r) if r.has("target") or r.has("at") or r.has("dir") else {"dir": -get_pose()["head"].basis.z}
			if tg.has("error"): return {"ok": false, "error": tg.error}
			if not str(r.get("hand", "R")) in ["L", "R"]: return {"ok": false, "error": "hand must be L | R"}
			return casts.water_move(str(r.get("op", "")), 0 if str(r.get("hand", "R")) == "L" else 1, tg, float(r.get("speed", casts.SPEED_DEFAULT)))
		"spar":                               # (fb8a_iriscast_1119) SPARRING: op start (target, element fire|water|ice|earth|all, size, every_s|auto, lead, stop_hp_frac, seed, vary, follow, dist, speed, moves, burst, elements) | stop | status
			if casts == null: return {"ok": false, "error": "no cast module"}
			match str(r.get("op", "status")):
				"start":
					if str(r.get("target", "")) == "": return {"ok": false, "error": "spar start needs target (a person's name)"}
					# (irisspar9) no every_s ⇒ the element's HUMAN rhythm (iris_cast.auto_every): fire/ice alternate hands, water bursts
					var ev = r.get("every_s", 0.0)
					if str(ev) == "auto": ev = 0.0
					if not (ev is float or ev is int): return {"ok": false, "error": "every_s must be a number of seconds (or auto)"}
					# (spar2 1119) lead / vary / follow default ON (Zeke: track, predict, vary, follow); seed = a repeatable spar
					return casts.spar_start(str(r.target), str(r.get("element", "fire")).to_lower(), casts.tier_of(r.get("size", "normal")),
						float(ev), _truthy(r.get("lead", true)), float(r.get("stop_hp_frac", 0.0)),
						{"seed": int(r.get("seed", -1)), "vary": _truthy(r.get("vary", true)), "follow": _truthy(r.get("follow", true)),
						"dist": float(r.get("dist", casts.SPAR_DIST_M)), "speed": float(r.get("speed", 0.0)),
						"moves": _spar_list(r.get("moves", casts.EARTH_SPAR_MOVES)), "burst": int(r.get("burst", casts.WATER_BURST)),
						"elements": _spar_list(r.get("elements", casts.SPAR_ALL))})
				"stop": return casts.spar_stop("asked")
				"status": return {"ok": true, "status": casts.status(), "log": casts.log.slice(-12)}
			return {"ok": false, "error": "spar op: start | stop | status"}
		"sight":                              # (spar2 1119, read-only) can my eye SEE these points / people? (iris_cast.sees: walls block)
			if casts == null: return {"ok": false, "error": "no cast module"}
			var pv := []
			for a in r.get("points", []): pv.append(casts.sees_point(_vec(a)))
			var who := {}
			for id in Net._remotes: who[str(Net._remotes[id].display_name)] = casts.sees(int(id))
			return {"ok": true, "points": pv, "people": who, "eye": _arr(_pos)}
		"firebend":                           # (fb8a_iriscast_1119) a fire BEND the VR way (pose snapshots → the server's recogniser):
			if casts == null: return {"ok": false, "error": "no cast module"}   #   {"move":"parry"} now · {"auto_parry":true,"within_k"?} reflex
			if str(r.get("op", "")) == "state":     # (read-only, any peer) what THIS peer saw of fire: ball ends, my sends, burn ticks
				var fc = Net.powers.fire
				var bl := []
				for bid in fc.balls: bl.append({"bid": int(bid), "id": int(fc.balls[bid].id), "tier": int(fc.balls[bid].tier), "pos": _arr(fc.balls[bid].pos)})
				var lg := []
				for e in fc.log: lg.append({"ev": str(e.get("ev", "")), "bid": int(e.get("bid", -1)), "id": int(e.get("id", -1)), "tier": int(e.get("tier", 0)), "why": str(e.get("why", "")), "d_me": float(e.get("d_me", -1.0))})
				var bs := []
				for e in fc.bend_log: bs.append({"ev": str(e.get("ev", "")), "move": str(e.get("move", "")), "why": str(e.get("why", ""))})
				return {"ok": true, "me": Net.powers.my_key(), "power": Net.powers.mine(), "balls": bl, "log": lg.slice(-40), "bend_log": bs.slice(-20),
					"burn_sounds": fc.burn_sounds.slice(-20), "stats": fc.stats, "casts": casts.log.slice(-20), "charges": fc.charge_view().map(func(v): return {"id": v.id, "hand": v.hand, "tier": v.tier, "frac": v.frac, "r": v.r})}
			if r.has("auto_parry"):
				casts.auto_parry = {"within_k": clampf(float(r.get("within_k", 0.8)), 0.2, 1.0)} if _truthy(r.auto_parry) else {}
				return {"ok": true, "auto_parry": casts.auto_parry}
			return casts.bend(str(r.get("move", "parry")))
		"power":                              # superpowers (powers.gd): {"pick": "web"|""} for me, or who has what
			if r.has("pick"): Net.powers.pick(str(r.pick))
			if r.has("flight"): Net.powers.set_flight(_truthy(r.flight))     # (flystack-1110) the flight ADD-ON on/off
			var who := {}; var fl := {}
			for id in Net._remotes:
				who[Net._remotes[id].display_name] = Net.powers.power_of(id); fl[Net._remotes[id].display_name] = Net.powers.flies(id)
			return {"ok": true, "mine": Net.powers.mine(), "flight": Net.powers.flies_mine(), "people": who, "people_flight": fl, "open": Net.powers.open}
		"knocktest":                          # OFFLINE TESTS ONLY (misc8d-1121): a knock through an element's OWN client path
			if Net.online(): return {"ok": false, "error": "offline only"}   #   {"element": earth|fire|ice|water|spleef|sonic, "v": [x,y,z]}
			var kv: Vector3 = _vec(r.get("v", [0, 4, 0])); var el := str(r.get("element", "earth"))
			match el:
				"earth": Net.powers.earth._knock_apply(kv, 0.0, 0.0)
				"fire": Net.powers.fire._knock_apply(kv)
				"ice": Net.powers.ice._knock_apply(kv)
				"water": Net.powers.water._knock_apply(kv)
				"spleef": Net.spleef._knock_apply(kv)
				"sonic":
					var st = SonicCells.station(Net.world)
					if st == null: return {"ok": false, "error": "no sonic station"}
					st.apply_shove(kv)
				_: return {"ok": false, "error": "element?"}
			return {"ok": true, "element": el, "pos": _v3(_pos), "settles": knock_settles}
		"events":
			var ev := _events.duplicate(); _events.clear(); return {"ok": true, "events": ev}
		"spleef":                             # (spleef-1105) {"do":"status"} · {"do":"strike","tile":i} (a desktop click strike — the
			var sp = Net.spleef                #   server judges it like any hit) · {"do":"strike_at","at":[x,y,z]} · {"do":"press","kind"}
			if sp == null: return {"ok": false}
			match str(r.get("do", "status")):
				"strike": sp.strike(int(r.get("tile", -1)))
				"strike_at": sp.strike(sp.test_tile_at(_vec(r.get("at"))))
				"press": sp.press(str(r.get("kind", "")))
				"knock": sp.knock_request(int(r.get("target", 0)), _vec(r.get("v", [0, 2, 0])))   # (what a prop hitting them asks)
			var res := {}
			match str(r.get("do", "status")):                # (spleef2-1105) infinite snowballs: {"do":"throw_at","at":[x,y,z],"speed"?}
				"throw_at":                                  #   = a throw from my eye that lands on that point · {"do":"pocket","hand"?,"vel"}
					var tgt: Vector3 = _vec(r.get("at"))     #   = the VR pocket path (a stand-in palm AT the pocket, grip, release)
					var from: Vector3 = _pos + Vector3(0, 0.1, 0) + (tgt - _pos).normalized() * 0.3
					res["thrown"] = sp.throw_local(from, _ballistic(from, tgt, float(r.get("speed", 12.0))))
				"pocket":
					var hd := Transform3D(Basis(), _pos + Vector3(0, 1.3, 0)); var hand := int(r.get("hand", 1))   # (my eye floats ~0.3 m up; a standing player's head is ~1.6)
					var at: Vector3 = preload("res://scripts/spleef_rules.gd").pocket_spot(hd, -1.0 if hand == 0 else 1.0) + _vec(r.get("off", [0, 0, 0]))
					var vv = r.get("vel", null)
					var vel: Vector3 = _vec(vv) if vv != null else _ballistic(at, _vec(r.get("at")), float(r.get("speed", 12.0)))
					res = sp.test_pocket(hand, [hd.origin.x, hd.origin.y, hd.origin.z], 0.0, [at.x, at.y, at.z], [vel.x, vel.y, vel.z])
			var st: Dictionary = sp.test_status(); st.erase("judged"); st.merge(res)
			if r.get("lobby_info", false): st["lobby_info"] = sp.test_lobby()
			st["me"] = sp.me(); st["tiles"] = sp.test_tiles(); st["fall_vy"] = _spl_vy; st["eye"] = _pos
			return {"ok": true, "spleef": st}
		"follow":                             # MY FOLLOW MODE: {"name","dist"? (1–30 m, alias distance_m),"height"?,"look"?} on · {"on":false} off · {} status
			if r.has("on") and not _truthy(r.on): return follow.stop("asked")
			if not r.has("name"): return {"ok": true, "follow": follow.status()}
			if str(r.name).to_lower() == str(Net.names.get(Net.self_id(), display_name)).to_lower(): return {"ok": false, "error": "I can't follow myself"}
			var dv = r.get("dist", r.get("distance_m", 3.0))     # (follow-1110) distance_m = the IRIS tool's name for dist
			if not (dv is float or dv is int or (dv is String and (dv as String).strip_edges().is_valid_float())):
				return {"ok": false, "error": "follow dist must be a number of metres (got %s)" % str(dv)}
			_lead = {}; if unstick: unstick.reset(false)        # (bm7a) following replaces a lead / an unstick in progress
			return follow.start(str(r.name), float(dv), float(r.get("height", 0.0)), _truthy(r.get("look", true)))
		"comm":                               # who hears me IN-EAR when I'm out of their earshot: to = [names] | "all" | "none"
			var tv = r.get("to", null)
			if tv != null:
				var lst: Array = (["*"] if tv == "all" else ([] if tv == "none" else [tv])) if tv is String else (tv as Array)
				Net.iris_comm_to = Net.clean_comm(lst); Net.send_iris_comm(Net.iris_comm_to)
			return {"ok": true, "comm_to": Net.iris_comm_to, "note": "each listener can also turn it off / set its volume (Settings ▸ Audio)"}
		"intercom":                           # whose voice reaches MY ears out of earshot (via "intercom"): to = [names] | "all" | "none"
			var ears = Net.get_node_or_null("IrisHearing")
			if ears == null: return {"ok": false, "error": "no ears"}
			var tv = r.get("to", null)
			if tv != null:
				var lst: Array = (["*"] if tv == "all" else ([] if tv == "none" else [tv])) if tv is String else (tv as Array)
				ears.intercom_to = Net.clean_comm(lst)
			return {"ok": true, "intercom": ears.intercom_to, "switch_m": snappedf(ears.intercom_switch_m(), 0.1)}
		"blind":                              # TESTS ONLY (local worlds): my sight off — {"on": bool}
			if not _test_world(): return {"ok": false, "error": "blind is for local test worlds only"}
			blind = bool(r.get("on", true)); return {"ok": true, "blind": blind}
		"puppet":                             # TESTS ONLY (offline or a LOCAL test world — never the live temple): drag me along
			if not _test_world(): return {"ok": false, "error": "puppet is for local test worlds only"}
			_puppet = []                      # points [[x,y,z,speed_to_here], …] — scripted motion, no collisions (a stand-in player)
			for p in r.get("path", []): _puppet.append([Vector3(float(p[0]), float(p[1]), float(p[2])), float(p[3]) if p.size() > 3 else 3.0])
			_puppet_acc = float(r.get("accel", 0.0))             # m/s² (0 = instant speed changes)
			if follow.active: follow.stop("puppet")
			return {"ok": true, "points": _puppet.size()}
	return {"ok": false, "error": "unknown cmd"}

## SEEING (semantic): who is where, what's near me, what they're holding, stage state.
func _state() -> Dictionary:
	var me := _pos
	var people := []
	# (b7a_botsight-1116, 7A §8) what people HOLD, per hand, + their live casts — from what this peer already has (bot_sight.gd)
	var hands_of := {}
	var names := {}                            # (every remote, seen or not: a held prop I see names its holder)
	for id in Net._remotes:
		hands_of[int(id)] = [Net._remotes[id]._hands[0].global_position, Net._remotes[id]._hands[1].global_position]
		names[int(id)] = Net._remotes[id].display_name
	var hmap: Dictionary = BotSight.holders_map(Props._props, Props.coop, Props.holders, hands_of)
	var seen_peers := []
	for id in Net._remotes:
		var ra = Net._remotes[id]
		var hp: Vector3 = ra._head.global_position
		if not _can_see(hp): continue
		var row := {"name": ra.display_name, "head": [snappedf(hp.x, 0.01), snappedf(hp.y, 0.01), snappedf(hp.z, 0.01)], "dist_m": snappedf(hp.distance_to(me), 0.01),
			"facing_me": (-ra._head.global_transform.basis.z).dot((me - hp).normalized()) > 0.7, "avatar": Net.looks.get(id, ["?"])[0],
			"hands": [_v3(ra._hands[0].global_position), _v3(ra._hands[1].global_position)],
			"play_t": snappedf(ra._play_t, 0.0001)}      # (bugpass3) the SENDER's clock I'm drawing them at (mp/handshake S4)
		if Net.powers.power_of(id) != "": row["power"] = Net.powers.power_of(id)
		if Net.powers.flies(id): row["flight"] = true
		if ra.get_meta("iris_gun", false): row["gun_out"] = true
		if ra.has_meta("iris_gun_heat"):                     # what I see of Iris's gun gauge (her shots carry their heat)
			var gh: Array = ra.get_meta("iris_gun_heat"); var H := LaserGun.Heat.new()
			H.set_remote(float(gh[0]), bool(gh[1])); H.t0 = float(gh[2]); H.last_shot = float(gh[2]); if bool(gh[1]): H.vent_until = float(gh[2]) + LaserGun.VENT_S
			row["gun_heat"] = H.report()
		var wl: Array = Net.powers.webs_of(id)
		if not wl.is_empty(): row["webs"] = wl.map(func(w): return {"hand": "L" if int(w[0]) == 0 else "R", "anchor": _v3(w[1])})
		row["held"] = BotSight.held_of(int(id), Props._props, hmap)
		if not Props.coop: row["held_guess"] = true             # (co-op off: no holder records — owned + at the hand)
		var cs: Array = BotSight.casts_of(Net.powers, int(id))
		if not cs.is_empty(): row["casts"] = cs
		seen_peers.append(int(id))
		people.append(row)
	# (b7a_botsight-1116) props in SIGHT (was: 4 m of my eye — why Zeke's held item never showed), + anything a visible person
	# holds; each with a name, kind, one-line desc, who holds it. Nearest first, BotSight.PROPS_MAX (= the old cap).
	names[Net.self_id()] = "me"
	var near: Array = BotSight.props_rows(Props._props, me, _can_see, hmap, names, seen_peers, Props.holders if Props.coop else null)
	return {"ok": true, "me": [snappedf(me.x, 0.001), snappedf(me.y, 0.001), snappedf(me.z, 0.001)], "facing": _v3(Basis(Vector3.UP, _yaw) * Vector3.FORWARD), "online": Net.online(), "admin": Net.is_admin,
		"sim_t": snappedf(Net.sim_t, 0.0001),   # (bugpass3) my simulation clock — the stamp my poses carry (mp/handshake S4 judges on it)
		"sight": "everything (omniscient)" if omniscient else "field of view %.0f×%.0f°, %d m, line of sight" % [FOV_H, FOV_V, SIGHT_M],
		"daytime": ("day" if Net.world.daynight.is_day() else "night") if Net.world and Net.world.daynight else "?",
		"people": people, "props_near": near, "my_casts": BotSight.casts_of(Net.powers, Net.powers.my_key()) if Net.powers else [], "depth": depth_view(), "builds_near": _builds_near(me), "water_near": water_near(me), "stage_on": Net.stage_on, "stage_at": _v3(Net.stage_xf.origin) if Net.stage_on else null, "events_pending": _events.size(),
		"iris_thrust_seen": float(Net.iris_remote().get_meta("iris_thrust", 0.0)) if Net.iris_remote() else -1.0,   # (a test player: Iris's thruster as I see it)
		"iris_seen_at": _v3(Net.iris_remote()._head.global_position) if Net.iris_remote() else null,               # (a test player: where I DRAW her)
		"iris_carry_rel": _v3(Net.iris_remote().carry_rel) if Net.iris_remote() and Net.iris_remote().carry_rel is Vector3 else null,   # (…relative to my carrying hands, same frame)
		"follow": follow.status() if follow else {"on": false},
		"body": {"close": _close, "push": _push, "speed_mps": snappedf(_vel.length(), 0.01), "knocked": _knock_v.length() > 0.05,
			"hands": {"L": _v3(_hand_pos("L")), "R": _v3(_hand_pos("R")), "U": _v3(_hand_pos("U")) if _hand_at["U"] is Vector3 else "hanging", "D": _v3(_hand_pos("D")) if _hand_at["D"] is Vector3 else "hanging"},
			"held": {"L": _held["L"].prop_id if _held["L"] else null, "R": _held["R"].prop_id if _held["R"] else null, "U": _held["U"].prop_id if _held["U"] else null, "D": _held["D"].prop_id if _held["D"] else null},
			"held_what": _held_what(),                # (b7a_botsight-1116) the same, described: {hand: {id, name, kind, desc}}
			"carry_allow": carry_allow, "carried": _carriers.size() > 0, "thrust": _thrust, "thrust_level": snappedf(thrust_level, 0.01), "thrust_sent": _thrust_sent,
			"hand_held_by": _held_by(),
			"tips": {"L": _v3(body._arms["L"].tip.global_position), "R": _v3(body._arms["R"].tip.global_position), "U": _v3(body._arms["U"].tip.global_position), "D": _v3(body._arms["D"].tip.global_position)} if body and body._arms.has("D") else {},
			"blocked_by": _last_block.what if Time.get_unix_time_from_system() - float(_last_block.t) < 2.0 else "",
			"status": {"slow": snappedf(float(_status_seen.slow), 0.01), "frozen": bool(_status_seen.frozen), "stunned": bool(_status_seen.get("stunned", false)), "mult": snappedf(status_mult(), 0.01)},   # (bm7a) what powers are doing to me
			"unstick": unstick.status() if unstick else {},
			"gaze": _v3(_gaze if _gaze != Vector3.ZERO else _gaze_want()),   # (bm7a) where my eye points (mp/botmove: faces travel)
			"lead": {"who": _lead.who, "gap_m": _lead.gap, "waiting": _lead.waiting} if not _lead.is_empty() else null}}

## DEPTH SENSE (Zeke 10-29: "a depth sensor for yourself — not one laser, your ENTIRE FOV: you know how far away the
## ground is, that there's a wall in here and which way, if it's an opening, if you're about to run into a person").
## A DEPTH_COLS × DEPTH_ROWS grid of rays across my field of view from my eye (world + props + people's bodies; my own
## body excluded), plus one ray straight down. → grid (metres, SIGHT_M = nothing within range), the nearest return and
## its direction, what's straight ahead, the floor below me, and the OPEN directions at eye level (≥ OPEN_M clear).
const DEPTH_COLS := 11
const DEPTH_ROWS := 7
const OPEN_M := 4.0
func depth_view() -> Dictionary:
	var head: Transform3D = get_pose()["head"]
	var space := get_world_3d().direct_space_state
	var ex := []
	if body: for co in body.find_children("*", "CollisionObject3D", true, false): ex.append((co as CollisionObject3D).get_rid())
	var mask: int = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.REMOTE_HAND | Layers.SELF_BODY
	var grid := []; var yaws := []; var pitches := []
	var nearest := {"m": SIGHT_M, "yaw": 0.0, "pitch": 0.0}
	var open := []
	var ahead_what := ""
	for r in DEPTH_ROWS:
		var pitch: float = FOV_V * 0.5 - FOV_V * r / float(DEPTH_ROWS - 1)
		pitches.append(snappedf(pitch, 0.1))
		var row := []
		for c in DEPTH_COLS:
			var yaw: float = -FOV_H * 0.5 + FOV_H * c / float(DEPTH_COLS - 1)
			if r == 0: yaws.append(snappedf(yaw, 0.1))
			var dir: Vector3 = head.basis * (Basis(Vector3.UP, deg_to_rad(-yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Vector3.FORWARD)
			var q := PhysicsRayQueryParameters3D.create(head.origin, head.origin + dir * SIGHT_M, mask); q.exclude = ex
			var h := space.intersect_ray(q)
			var d: float = SIGHT_M if h.is_empty() else head.origin.distance_to(h.position)
			row.append(snappedf(d, 0.1))
			if d < float(nearest.m): nearest = {"m": snappedf(d, 0.1), "yaw": snappedf(yaw, 0.1), "pitch": snappedf(pitch, 0.1), "what": _what(h.collider) if not h.is_empty() else ""}
			if r == DEPTH_ROWS / 2 and d >= OPEN_M: open.append(snappedf(yaw, 0.1))
			if r == DEPTH_ROWS / 2 and c == DEPTH_COLS / 2 and not h.is_empty(): ahead_what = _what(h.collider)   # (b7a) my GAZE: what's dead ahead
		grid.append(row)
	var qd := PhysicsRayQueryParameters3D.create(head.origin, head.origin + Vector3.DOWN * 60.0, mask); qd.exclude = ex
	var hd := space.intersect_ray(qd)
	var mid: Array = grid[DEPTH_ROWS / 2]
	return {"grid": grid, "yaw_deg": yaws, "pitch_deg": pitches, "ahead_m": mid[DEPTH_COLS / 2], "ahead_what": ahead_what, "nearest": nearest,
		"floor_below_m": snappedf(head.origin.distance_to(hd.position), 0.01) if not hd.is_empty() else null,
		"open_yaw_deg": open, "note": "yaw + = right, pitch + = up; %d m = nothing that way" % int(SIGHT_M)}

## a short name for what a depth ray hit (a person, a prop id, or the world piece's node name)
func _what(n) -> String:
	if n == null: return ""
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra.get("_body") == n or (n is Node and ra.is_ancestor_of(n)): return "person:" + str(ra.display_name)
	if n.get("prop_id") != null: return "prop:%s (%s)" % [str(n.prop_id), BotSight.name_of(n)]   # (b7a) gaze names it: "prop:armory_sword (arming sword)"
	return "world:" + str((n as Node).name)

func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

## In my field of view, in range, and not hidden behind walls/columns (props/people don't block).
func _can_see(at: Vector3) -> bool:
	if blind: return false
	if omniscient: return true
	var head: Transform3D = get_pose()["head"]
	var to := at - head.origin
	var dist := to.length()
	if dist > SIGHT_M: return false
	if dist < 0.6: return true
	var local := head.basis.inverse() * to
	var yaw := rad_to_deg(atan2(local.x, -local.z)); var pitch := rad_to_deg(atan2(local.y, Vector2(local.x, local.z).length()))
	if abs(yaw) > FOV_H * 0.5 or abs(pitch) > FOV_V * 0.5: return false
	var q := PhysicsRayQueryParameters3D.create(head.origin, at, Layers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.position.distance_to(at) < 0.4

## (b7a_botsight-1116) what MY hands hold, described (only the busy hands)
func _held_what() -> Dictionary:
	var out := {}
	for k in ["L", "R", "U", "D"]:
		if _held[k] and is_instance_valid(_held[k]): out[k] = BotSight.describe(_held[k])
	return out

func _builds_near(me: Vector3) -> Array:
	var out := []
	for id in Build._nodes:
		var n = Build._nodes[id]
		if not is_instance_valid(n): continue
		var d: float = n.global_position.distance_to(me)
		if d < 6.0 and (d < 1.0 or _can_see(n.global_position)):
			var spec: Dictionary = Build.pieces.get(id, {})
			out.append({"id": id, "parts": spec.get("parts", []).size(), "fixed": spec.get("fixed", false), "by": spec.get("by", "?"), "kg": snappedf(n.mass, 0.1), "at": [snappedf(n.global_position.x, 0.01), snappedf(n.global_position.y, 0.01), snappedf(n.global_position.z, 0.01)], "dist_m": snappedf(d, 0.01)})
	out.sort_custom(func(a, b): return a.dist_m < b.dist_m)
	return out.slice(0, 16)

func _mood_color() -> String:
	var f := FileAccess.open(MOOD_FILE, FileAccess.READ)
	if f == null: return ""
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or not (d.get("emotion_weights") is Dictionary): return ""
	var w: Dictionary = d.emotion_weights
	var keys := w.keys().filter(func(k): return EMOTION_COLOR.has(k))
	keys.sort_custom(func(a, b): return float(w[a]) > float(w[b]))
	var c := Color(0, 0, 0); var tot := 0.0
	for k in keys.slice(0, 3):
		var x: float = max(float(w[k]), 0.0); c += Color(EMOTION_COLOR[k]) * x; tot += x
	if tot <= 0.0: return ""
	c = c / tot
	c = Color.from_hsv(c.h, clamp(c.s, 0.35, 1.0), max(c.v, 0.8))      # always a living glow
	return "#" + c.to_html(false)

func _set_color(hx: String) -> void:
	if hx == _color_hex: return
	_color_hex = hx
	Settings.override("profile", "avatar", "iris_eye:" + hx)
	if body and body.has_method("set_glow"): body.set_glow(Color(hx))
	Net.send_look()

func _tick_mood(delta: float) -> void:
	_mood_t -= delta
	if _mood_t > 0.0: return
	_mood_t = 20.0
	if Time.get_unix_time_from_system() < _color_override_until: return
	var hx := _mood_color()
	if hx == "": return
	if _color_hex != "":
		var a := Color(hx); var b := Color(_color_hex)
		if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 0.06: return      # no flicker on tiny mood drift
	_set_color(hx)

## ---------- MY LASER PISTOL (Zeke 10-25: "the laser gun model is for you specifically — it deploys out of the top of your
## head and anywhere you face you can shoot targets, so you should know how to angle for the laser") ----------
## {"cmd":"gun","op":"deploy"} / "stow" — it rises out of the top of my eye (everyone sees it: Net.send_iris_gun)
## {"cmd":"gun","op":"targets"}            — what I can shoot: the range's plates (id "range:N"), up/down, where, how far
## {"cmd":"gun","op":"aim","at":[x,y,z] | "target":"range:2", "compensate":bool, "adjust":{"up_deg":…,"right_deg":…}}
##     turns my eye. The gun sits ABOVE my eye's centre (iris_body GUN_MUZZLE) and fires along where I look ⇒ looking
##     straight at a point, the beam lands ~0.3 m HIGH of it. compensate:true angles for me; otherwise I angle myself —
##     the reply PREDICTS where the beam would land + the error (up/right m, degrees) so I can learn the angle.
## {"cmd":"gun","op":"fire", …same aim fields optional} — ONE shot (SEMI-AUTO: ≤ 5/s) along the gun: what it hit (target /
##     prop / building / nothing), where, the energy left at that distance, the AIM ERROR against what I meant to hit,
##     and my HEAT. 10-25 (Zeke): the beam is light — hitscan, NO drop, it spreads + fades and is gone past 69 m; each
##     shot adds 5.7 % heat, spamming overheats on the 18th shot ⇒ locked 10 s while it vents; ≤ 2.5 shots/s never
##     overheats (the math: laser_gun.gd header). Every reply carries "heat": {heat_pct, overheated, shots_before_overheat
##     | vent_s_left, ready_in_s} so I can pace myself.
## SAFETY: the beam never touches people: a shot is REFUSED when anyone is within SAFE_M of its path (or it would hit
## them); people are never targets. Targets + props only (props get the shooting range's small nudge, if I own them).
const LaserGun := preload("res://scripts/laser_gun.gd")
const GUN_RANGE := LaserGun.MAX_RANGE
const SAFE_M := 0.7
var gun_shots := 0
var _gun_last := {}

func _gun_head() -> Transform3D: return get_pose()["head"]

func _gun_target_point(r: Dictionary):
	if r.has("target"):
		var t := str(r.target)
		if t.begins_with("range:"):
			var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			var i := int(t.get_slice(":", 1))
			if rg == null or i < 0 or i >= rg.targets.size(): return null
			return _plate_centre(rg, i)
		if t.begins_with("prop:") and Props._props.has(t.get_slice(":", 1)): return (Props._props[t.get_slice(":", 1)] as Node3D).global_position
		return null
	if r.has("at"): return _vec(r.at)
	return null

func _plate_centre(rg, i: int) -> Vector3:
	var plate: Node3D = rg.targets[i].plate
	for c in plate.get_children(): if c is CollisionShape3D: return c.global_position
	return plate.global_position

## the eye direction that puts the BEAM (from the muzzle above my centre) exactly through `at`
func _gun_solve(at: Vector3) -> Vector3:
	var IrisBody = body.get_script()
	var d := (at - _pos).normalized()
	for _i in 8:
		var B := Basis.looking_at(d, Vector3.UP)
		var m: Vector3 = _pos + B * IrisBody.GUN_MUZZLE
		d = (at - m).normalized()
	return d

func _gun_set_look(d: Vector3) -> void:
	_look_at = _pos + d.normalized() * 20.0; _look_set = true
	_gaze = d.normalized(); _gaze_w = 0.0                  # aiming snaps (the trace + the shot use this exact direction)

## where a beam fired NOW would go: {from, dir, end, hit, what, collider}
func _gun_trace() -> Dictionary:
	var IrisBody = body.get_script()
	var head := _gun_head()
	var from: Vector3 = IrisBody.muzzle_of(head); var dir: Vector3 = IrisBody.gun_dir_of(head)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * GUN_RANGE, Layers.WORLD | Layers.PROPS)
	q.exclude = _self_rids
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	var out := {"from": from, "dir": dir, "end": from + dir * GUN_RANGE, "hit": false, "what": "nothing (open air — the beam dissipates at %.0f m)" % GUN_RANGE, "collider": null}
	if h.is_empty(): return out
	out.end = h.position; out.hit = true; out.collider = h.collider
	var c = h.collider
	if c.has_meta("range_target"):
		var rg = Net.world.get_node_or_null("ShootingRange")
		var i := int(c.get_meta("range_target"))
		out.what = "range:%d" % i; out.target_up = rg.targets[i].up if rg else true
	elif load("res://scripts/web_sling.gd").is_person(c):
		out.what = "PERSON"; out.person = true
		var n: Node = c
		for _k in 6:
			if n == null: break
			if "display_name" in n: out.what = "PERSON (%s)" % n.display_name; out.person_name = str(n.display_name); break
			n = n.get_parent()
	elif c is RigidBody3D and "prop_id" in c: out.what = "prop:" + str(c.prop_id)
	elif c.get_meta("city", false) or (c.get_parent() and c.get_parent().name == "City"): out.what = "a building (the city)"
	else: out.what = "the world (%s)" % str(Surfaces.name_of(c))
	return out

## nobody near the beam's path (their head → feet line within SAFE_M of the beam segment) → "" or who's in the way
func _gun_clear(from: Vector3, end: Vector3) -> String:
	for id in Net._remotes:
		var ra = Net._remotes[id]
		var hp: Vector3 = ra._head.global_position
		var dmin := _seg_seg(from, end, hp, hp - Vector3(0, 1.6, 0))
		if dmin < SAFE_M: return "%s (%.2f m from the beam)" % [ra.display_name, dmin]
	return ""

static func _seg_seg(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var best := INF
	for k in 21:                                   # coarse but plenty: 5 cm steps over a 1.6 m body
		var pt := p2.lerp(q2, k / 20.0)
		var ab := q1 - p1; var t: float = clamp((pt - p1).dot(ab) / max(ab.length_squared(), 1e-6), 0.0, 1.0)
		best = min(best, pt.distance_to(p1 + ab * t))
	return best

## how far off the beam is from what I meant: error at the target in its own terms (up / right / along)
func _gun_error(tr: Dictionary, want: Vector3) -> Dictionary:
	var from: Vector3 = tr.from; var dir: Vector3 = tr.dir
	var t: float = max((want - from).dot(dir), 0.0)
	var closest: Vector3 = from + dir * t
	var off: Vector3 = closest - want
	var right := dir.cross(Vector3.UP).normalized(); if right.length() < 0.5: right = Vector3.RIGHT
	var up := right.cross(dir).normalized()
	var ang := rad_to_deg(dir.angle_to((want - from).normalized()))
	var e := {"miss_by_m": snappedf(off.length(), 0.001), "high_m": snappedf(off.dot(up), 0.001), "right_m": snappedf(off.dot(right), 0.001),
		"angle_off_deg": snappedf(ang, 0.01), "target_dist_m": snappedf(from.distance_to(want), 0.01)}
	if off.length() > 0.01 and t > 0.1:
		e["to_hit"] = {"up_deg": snappedf(-rad_to_deg(atan2(off.dot(up), t)), 0.01), "right_deg": snappedf(-rad_to_deg(atan2(off.dot(right), t)), 0.01)}
	return e

func _gun_aim(r: Dictionary):
	var want = _gun_target_point(r)
	if want == null and (r.has("target") or r.has("at")): return "no such target (try op targets)"
	if want != null:
		var d: Vector3 = _gun_solve(want) if bool(r.get("compensate", false)) else (want - _pos).normalized()
		_gun_set_look(d)
	if r.has("adjust"):                            # nudge the angle myself (degrees: +up, +right)
		var adj: Dictionary = r.adjust
		var d: Vector3 = (_look_at - _pos).normalized() if _look_set else -(get_pose()["head"] as Transform3D).basis.z
		var right: Vector3 = d.cross(Vector3.UP).normalized()
		d = d.rotated(right, deg_to_rad(float(adj.get("up_deg", 0.0)))).rotated(Vector3.UP, -deg_to_rad(float(adj.get("right_deg", 0.0))))
		_gun_set_look(d)
	return want

## (d7c-ammo-1115) the mag the server spawned for my draw: into the hand that drew it (if it's still free)
func _on_ammo_drawn(mid: String, hand: String) -> void:
	var p = Props._props.get(mid)
	if p == null or not hand in SIDES: return
	if _held[hand] != null and is_instance_valid(_held[hand]): return
	p.global_position = _hand_pos(hand)
	_take(hand, p)
	_events.append({"type": "ammo_drawn", "prop": mid, "hand": hand, "rounds": int(p.get("rounds")) if p.get("rounds") != null else 1, "t": Time.get_unix_time_from_system()})

func _ammo_cmd(r: Dictionary) -> Dictionary:
	var am = Net.ammo
	if am == null: return {"ok": false, "error": "no ammo node"}
	var aop := str(r.get("op", "state"))
	var side := str(r.get("side", "L"))
	var other := "R" if side == "L" else "L"
	var head: Transform3D = get_pose()["head"]
	match aop:
		"state":
			var held := {}
			for sd in SIDES: if _held[sd] != null and is_instance_valid(_held[sd]): held[sd] = str(_held[sd].prop_id)
			return {"ok": true, "ammo": am.state(), "held": held, "me": Props.my_id(),
				"hips": [_v3(AmmoPools.hip_spot(head, -1.0)), _v3(AmmoPools.hip_spot(head, 1.0))]}
		"hip":                                # my hand `side` to the nearer hip (the side's own: L → left hip)
			var hp: Vector3 = AmmoPools.hip_spot(head, -1.0 if side == "L" else 1.0)
			_hands[side] = hp; _hand_push[side] = false
			return {"ok": true, "to": _v3(hp)}
		"draw":                               # close hand `side` at the hip while the OTHER hand holds a gun
			if _held[side] != null and is_instance_valid(_held[side]): return {"ok": false, "error": "that hand is holding something"}
			var g = am.gun_for_draw(_held[other])
			if g == null: return {"ok": false, "error": "no gun in my other hand"}
			return {"ok": am.draw(side, g, _hand_pos(side), head), "pool": am.pool_of_gun(g)}
		"pouch":                              # let go of the drawn mag in hand `side` at the hip: its rounds into MY pool
			var m = _held[side]
			if m == null or not is_instance_valid(m) or not m.has_meta("ammo_drawn"): return {"ok": false, "error": "no drawn mag in that hand"}
			var ok: bool = am.pouch(m, m.global_position, head)
			_held_rot[side] = null; m.desktop_held = false; Props.local_dropped(m); _held[side] = null
			return {"ok": ok}
		"infinite": am.set_infinite(bool(r.get("on", true))); return {"ok": true}
		"box":
			if Net.online() and not Net.is_server: return {"ok": false, "error": "server-side trigger (offline / host only)"}
			return {"ok": true, "took": am.server_box(Props.my_id(), str(r.get("pool", "s")))}
		"reset": am.reset_session(); return {"ok": true}
		"idle": am.test_idle_s = float(r.get("s", 0.0)); return {"ok": true}   # (tests) the drawn-mag idle limit (0 = the real 60/15 s)
		"set": return {"ok": am.test_set(Props.my_id(), str(r.get("pool", "s")), int(r.get("n", 0)))}   # (tests) offline/host only
		"forge_draw":                         # (tests, online client) ask the server for a mag for a gun I may NOT hold
			if not Net.online() or Net.is_server: return {"ok": false, "error": "online client only"}
			am._draw_up.rpc_id(1, str(r.get("gun", "armory_pistol")), side); return {"ok": true}
		"forge_pouch":                        # (tests, online client) pouch a mag by id without holding it
			if not Net.online() or Net.is_server: return {"ok": false, "error": "online client only"}
			am._pouch_up.rpc_id(1, str(r.get("mag", ""))); return {"ok": true}
	return {"ok": false, "error": "unknown op"}

func _firearm_cmd(r: Dictionary) -> Dictionary:
	var fa = Net.firearms
	if fa == null: return {"ok": false, "error": "no firearms node"}
	var fop := str(r.get("op", "state"))
	var g = fa.guns.get(str(r.get("gun", "armory_pistol")))
	var support_on: bool = g != null and is_instance_valid(g) and g.support_src.is_valid()
	var mg = Props._props.get(str(r.get("mag", "armory_pistol_mag")))
	if fop == "state":
		return {"ok": g != null, "gun": g.state() if g else {}, "fa": fa.state(), "mag": mg.state() if mg and mg.has_method("state") else {}, "me": _v3(_pos)}
	if g == null or not is_instance_valid(g): return {"ok": false, "error": "no such gun"}
	var fh := 0
	for sd in SIDES: if _held[sd] == g: fh += 1
	g.bot_trigger_hands = fh + (1 if support_on and fh > 0 else 0)     # (rifle6b) a hand on the fore-end holds it too
	match fop:
		"brace":                             # (d7b-rest-1115) tests: my stock in my shoulder (on) — a bot has no head to measure from
			g.bot_braced = bool(r.get("on", true))
			return {"ok": true, "braced": g.bot_braced, "butt": _v3(g.braced_butt()) if g.braced_butt() is Vector3 else null}
		"aim":                               # point the gun my hands hold at a point (its bore = local −Z; up stays up)
			var ad: Vector3 = (_vec(r.get("at")) - g.muzzle_world()).normalized()
			# (gfshoulder-1123, DK-GF-7) the SHOT's direction at the point, not the bore: a gun zeroed to measured sights (the MP5) fires ~10° off
			# its −Z (firearm.fire_dir); identity for every gun without sight points
			var ab := Basis.looking_at(ad, Vector3.UP) * Basis(Quaternion(Vector3.FORWARD, g.zero_dir_local(g.L))).inverse()
			for sd in SIDES: if _held[sd] == g: _held_rot[sd] = ab
			return {"ok": fh > 0, "hands": fh}
		"press", "release":
			if fh == 0 and not r.get("force", false): return {"ok": false, "error": "not holding it"}
			var res: String = g.trigger(1.0 if fop == "press" else 0.0)
			return {"ok": true, "result": res, "hands": fh, "gun": g.state()}
		"slide":                             # my hand `side` takes / lets go of the slide (it drives the slide by its motion)
			var ss := str(r.get("side", "L"))
			if r.get("on", true): g.slide_hand(func(): return _hand_pos(ss))
			else: g.slide_hand(null)
			return {"ok": true, "gun": g.state()}
		"release_slide": g.slide_release(); return {"ok": true, "gun": g.state()}
		"mag_align":                         # (tests) the magazine in my hand `side` turned onto the gun's magwell line
			var ms := str(r.get("side", "L"))
			if _held[ms] == null: return {"ok": false, "error": "nothing in that hand"}
			_held_rot[ms] = (g.global_basis * g.mag_dock_local().basis).orthonormalized()
			return {"ok": true}
		"eject": return {"ok": g.eject_mag(), "gun": g.state()}
		"energy_set":                        # (kick8c-1121, tests, offline/host) an energy gun's built-in cell to n shots, regen held off (as if just fired)
			if Net.online() and not Net.is_server: return {"ok": false, "error": "server-side (offline / host only)"}
			if g.mech == null or not g.mech.is_energy(): return {"ok": false, "error": "not an energy gun"}
			fa.energy_set(g, int(r.get("n", 0))); g.mech._since_shot = 0.0; g.mech._regen_acc = 0.0
			return {"ok": true, "gun": g.state()}
		"shell_align":                       # (tests, shotgun6b) the shell in my hand `side` turned nose-first onto the gun's loading port
			var hs := str(r.get("side", "L"))
			if _held[hs] == null or not g.L.has("load_into"): return {"ok": false, "error": "no shell in that hand / no loading port"}
			var into: Vector3 = (g.global_basis * (g.L.load_into as Vector3)).normalized()
			var sx: Vector3 = g.global_basis.x.normalized()
			_held_rot[hs] = Basis(sx, into, sx.cross(into).normalized()).orthonormalized()     # the shell's +Y (its nose) along the port's in-direction
			return {"ok": true}
		"shell":                             # (tests) a shell's state: {"shell": id}
			var sp = Props._props.get(str(r.get("shell", "armory_shell_0")))
			return {"ok": sp != null, "shell": sp.state() if sp and sp.has_method("state") else {}}
		"forge":                             # (tests, online client) send the server a shot of this gun at `at` WITHOUT holding it — it must refuse
			if not Net.online() or Net.is_server: return {"ok": false, "error": "online client only"}
			fa._shot_up.rpc_id(1, g.prop_id, g.muzzle_world(), (_vec(r.get("at")) - g.muzzle_world()).normalized()); return {"ok": true}
		"forge_act":                         # (tests, d7c-ammo) send the server a raw act (e.g. "load" with NO shell anywhere) — it must refuse
			if not Net.online() or Net.is_server: return {"ok": false, "error": "online client only"}
			fa._act_up.rpc_id(1, g.prop_id, str(r.get("what", "load"))); return {"ok": true}
		"eye":                               # (tests) the sight assist reads my head as the eye
			if r.get("on", true): g.eye_source = func(): return (get_pose()["head"] as Transform3D).origin
			else: g.eye_source = Callable()
			return {"ok": true}
		"selector": return {"ok": true, "mode": g.selector(), "gun": g.state()}     # (rifle6b) the fire selector (B/Y)
		"cylinder": return {"ok": g.cylinder(_truthy(r.get("open", true))), "gun": g.state()}   # (x7a) the revolver's crane: B/Y tap
		"cyl_eject": return {"ok": true, "out": g.cyl_eject(), "gun": g.state()}                # (x7a) the ejector rod: B/Y held, cylinder open
		"support":                           # (rifle6b) my hand `side` takes / lets go of the gun's SUPPORT grip (the fore-end)
			var su := str(r.get("side", "L"))
			if r.get("on", true): g.support_hand(func(): return _hand_pos(su)); g.bot_trigger_hands = maxi(fh, 1) + 1; _support_on[su] = g
			else: g.support_hand(null); _support_on.erase(su)
			return {"ok": true, "gun": g.state()}
		"head":                              # (rifle6b, tests) the gun reads my head (or a given pose) as the player's head: scope gating, shoulder
			if r.has("at"):                   #   {"at": [x,y,z], "look": [x,y,z]} — a fixed head looking at a point
				var hp: Vector3 = _vec(r.get("at")); var lk: Vector3 = _vec(r.get("look", [0, 0, 0]))
				var hx := Transform3D(Basis.looking_at((lk - hp).normalized(), Vector3.UP), hp)
				g.head_source = func(): return hx
			elif r.get("on", true): g.head_source = func(): return get_pose()["head"] as Transform3D
			else: g.head_source = Callable()
			return {"ok": true}
	return {"ok": false, "error": "unknown op"}

func _gun_cmd(r: Dictionary) -> Dictionary:
	var op := str(r.get("op", "status"))
	var IrisBody = body.get_script()
	match op:
		"deploy", "stow":
			var on := op == "deploy"
			body.set_gun(on); Net.send_iris_gun(on)
			return {"ok": true, "deployed": on, "note": "out of the top of my eye in 0.35 s — it fires where I look; the muzzle is %.2f m above my centre" % IrisBody.GUN_MUZZLE.y if on else "stowed"}
		"status":
			var tr := _gun_trace()
			var hr: Dictionary = body.gun_heat.report()
			return {"ok": true, "deployed": body.gun_out, "ready": body.gun_out and body.gun_t > 0.95 and body.gun_heat.blocked() == "", "muzzle": _v3(tr.from), "aim_dir": _v3(tr.dir),
				"would_hit": tr.what, "would_hit_at": _v3(tr.end), "shots": gun_shots, "last": _gun_last, "heat": hr,
				"gun": {"mode": "semi-auto", "max_rate_per_s": LaserGun.MAX_RATE, "heat_per_shot_pct": snappedf(LaserGun.HEAT_PER_SHOT, 0.001),
					"spam_shots_to_overheat": 18, "sustainable_rate_per_s": 2.53, "overheat_lock_s": LaserGun.VENT_S, "range_m": GUN_RANGE,
					"drop_m": 0.0, "note": "light: hitscan, no drop; fades with distance (energy 0.82 at 10 m, 0.37 at 50 m) and is gone past %.0f m" % GUN_RANGE}}
		"targets":
			var out := []
			var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			if rg:
				for i in rg.targets.size():
					var c := _plate_centre(rg, i)
					out.append({"id": "range:%d" % i, "at": _v3(c), "up": rg.targets[i].up, "dist_m": snappedf(c.distance_to(_pos), 0.01), "small": rg.targets[i].small, "can_see": _can_see(c)})
			return {"ok": true, "targets": out, "note": "people are never targets"}
		"aim":
			var want = _gun_aim(r)
			if want is String: return {"ok": false, "error": want}
			# (get_pose() turns my head to _look_at at once — the trace below already uses the new aim)
			var tr := _gun_trace()
			var res := {"ok": true, "would_hit": tr.what, "would_hit_at": _v3(tr.end), "energy_there": snappedf(LaserGun.energy_at(tr.from.distance_to(tr.end)), 0.001) if tr.hit else 0.0}
			if want is Vector3: res["error"] = _gun_error(tr, want)
			return res
		"fire":
			if not body.gun_out: return {"ok": false, "error": "deploy it first ({\"cmd\":\"gun\",\"op\":\"deploy\"})"}
			if body.gun_t < 0.95: return {"ok": false, "error": "still coming out (0.35 s)"}
			var why: String = body.gun_heat.blocked()
			if why != "": return {"ok": false, "error": why, "heat": body.gun_heat.report()}
			var want = _gun_aim(r)
			if want is String: return {"ok": false, "error": want}
			var tr := _gun_trace()
			if tr.get("person", false): return {"ok": false, "refused": "%s is in the line of fire — I never shoot people" % tr.get("person_name", "someone"), "would_hit": tr.what}
			var who := _gun_clear(tr.from, tr.end)
			if who != "": return {"ok": false, "refused": "%s is in the line of fire" % who}
			var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
			if rg == null: return {"ok": false, "error": "no beam here"}
			var was_up: bool = tr.get("target_up", false)
			var over: bool = body.gun_heat.shot()
			var ls: Dictionary = rg.laser_shot(tr.from, tr.from + tr.dir * GUN_RANGE, _self_rids, "iris", body.gun_heat.level(), over)   # the beam everyone sees + effects + my heat
			gun_shots += 1
			var res := {"ok": true, "hit": tr.what, "hit_at": _v3(tr.end), "dist_m": snappedf(tr.from.distance_to(tr.end), 0.01), "from": _v3(tr.from),
				"energy_at_hit": ls.get("energy", 0.0), "spot_radius_mm": ls.get("spot_mm", 0.0), "heat": body.gun_heat.report()}
			if over: res["overheated_now"] = "that shot OVERHEATED it — locked %.0f s while it vents (steam); pace ≤ 2.5 shots/s to never overheat" % LaserGun.VENT_S
			if str(tr.what).begins_with("range:"): res["target_was_up"] = was_up; res["knocked_down"] = was_up
			if want is Vector3:
				res["error"] = _gun_error(tr, want)
				if r.has("target"): res["hit_what_i_meant"] = str(tr.what) == str(r.target)
			_gun_last = res
			return res
	return {"ok": false, "error": "op = deploy | stow | status | targets | aim | fire"}

## ---------- TRACK: how smoothly do I see someone move? (multiplayer tests of swinging) ----------
var _track := {}
func _track_cmd(r: Dictionary) -> Dictionary:
	var nm := str(r.get("name", ""))
	if bool(r.get("on", true)):
		_track = {"name": nm, "s": [], "webs_seen": 0, "web_lines": 0}
		process_priority = 100                     # sample AFTER the remote avatars have moved this frame
		for id in Net._remotes:
			if Net._remotes[id].display_name == nm: Net._remotes[id].log_pushes = true; Net._remotes[id].pushes = []; Net._remotes[id].pushes_dropped = 0
		return {"ok": true, "tracking": nm}
	var S: Array = _track.get("s", [])
	_track = {}
	# (bug pass 6) the poses as RECEIVED: is the sender's stamp the simulation time of each pose? Between consecutive poses at
	# swing speed the apparent speed (Δposition ÷ Δstamp) must change smoothly; frame-bunched wall stamps make it jump.
	var push_jit := -1.0; var push_n := 0; var push_drop := 0; var push_miss := 0
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra.display_name != nm: continue
		ra.log_pushes = false; push_drop = ra.pushes_dropped
		var P: Array = ra.pushes; var rel := []
		var vprev := -1.0
		# (bugpass2) only poses ONE send interval apart: a pair spanning a LOST pose (under load 101 of ~130 pairs arrived)
		# averages two intervals — not a stamping error — and alone pushed p90 to 0.046. Those are counted, not judged
		var gap := 1.0 / Net.SEND_HZ
		for i in range(1, P.size()):
			var dts: float = P[i][0] - P[i - 1][0]
			if dts <= 0.0: continue
			if dts > gap * 1.5: push_miss += 1; vprev = -1.0; continue
			var v: float = (P[i][1] as Vector3).distance_to(P[i - 1][1]) / dts
			if vprev > 10.0 and v > 10.0 and v < 60.0: rel.append(absf(v - vprev) / vprev)
			vprev = v
		push_n = rel.size()
		if not rel.is_empty(): rel.sort(); push_jit = rel[int(rel.size() * 0.9)]
	if r.has("dump") and str(r.dump).begins_with("/tmp/"):      # TEST: the raw samples (t, x, y, z, webs) to a file
		var f := FileAccess.open(str(r.dump), FileAccess.WRITE)
		if f: for x in S: f.store_line("%.6f %.4f %.4f %.4f %d %.4f %.6f %.6f" % [x[0], x[1].x, x[1].y, x[1].z, x[2], x[3], x[4], x[5]])
	if S.size() < 3: return {"ok": false, "error": "no samples (%d)" % S.size()}
	var max_step := 0.0; var max_acc := 0.0; var speeds := []; var path := 0.0; var stalls := 0; var webs := 0
	var sw_speed := 0.0; var sw_acc := 0.0
	for i in range(1, S.size()):
		var dt: float = S[i][0] - S[i - 1][0]
		if dt <= 0.0: continue
		var st: float = (S[i][1] as Vector3).distance_to(S[i - 1][1]); path += st
		max_step = max(max_step, st); speeds.append(st / dt)
		if i >= 2:
			var dt2: float = S[i - 1][0] - S[i - 2][0]
			if dt2 > 0.0:
				var a: Vector3 = ((S[i][1] - S[i - 1][1]) / dt - (S[i - 1][1] - S[i - 2][1]) / dt2) / ((dt + dt2) * 0.5)
				max_acc = max(max_acc, a.length())
		if st < 0.001 and i < S.size() - 1 and speeds.size() > 2 and speeds[-2] > 3.0: stalls += 1
		if S[i][2] > 0: webs += 1
		if i >= 2 and S[i][2] > 0 and S[i - 1][2] > 0 and S[i - 2][2] > 0:          # ON THE WEB (the swing itself)
			sw_speed = max(sw_speed, st / dt)
			var dt3: float = S[i - 1][0] - S[i - 2][0]
			if dt3 > 0.0: sw_acc = max(sw_acc, (((S[i][1] - S[i - 1][1]) / dt - (S[i - 1][1] - S[i - 2][1]) / dt3) / ((dt + dt3) * 0.5)).length())
	speeds.sort()
	return {"ok": true, "samples": S.size(), "secs": snappedf(S[-1][0] - S[0][0], 0.01), "path_m": snappedf(path, 0.01),
		"max_speed": snappedf(speeds[-1], 0.01), "median_speed": snappedf(speeds[speeds.size() / 2], 0.01), "max_step_m": snappedf(max_step, 0.001),
		"max_accel": snappedf(max_acc, 0.1), "stalls_while_fast": stalls, "frames_with_web": webs,
		"swing_max_speed": snappedf(sw_speed, 0.01), "swing_max_accel": snappedf(sw_acc, 0.1),
		"from": _v3(S[0][1]), "to": _v3(S[-1][1]), "push_speed_jitter_p90": snappedf(push_jit, 0.001), "push_pairs": push_n, "pushes_dropped": push_drop, "pushes_missing": push_miss}

var _track_fc := 0.0                       ## (bugpass2) my frame clock (Σ process delta — what playback advances by)
func _process(_delta: float) -> void:
	if _track.is_empty(): return
	_track_fc += _delta
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra.display_name == _track.name:
			_track.s.append([Time.get_unix_time_from_system(), ra._head.global_position, Net.powers.webs_of(id).size(),
				(ra._buf.back()[0] - ra._play_t) if not ra._buf.is_empty() else -1.0,   # (bug pass 6) my playback lag
				ra._play_t, _track_fc])                                                  # (bugpass2) HIS clock I'm drawing + MY frame clock


var _gt: Node
func _gteach() -> Node:
	if _gt == null:
		_gt = Node.new(); _gt.set_script(load("res://scripts/gesture_teach.gd")); _gt.name = "GestureTeach"; _gt.rig = self
		add_child(_gt)
	return _gt

## COLLIDER = THE SHAPE, measured: the prop alone on a private layer; rays ({"rays": [[from, to], …]} world) report where they
## first touch it; `samples` points spread over its DRAWN surface (area-weighted) each check for collision within `r` metres
func _shape_probe(r: Dictionary) -> Dictionary:
	var p = Props._props.get(str(r.get("prop", "")))
	if p == null: return {"ok": false, "error": "no prop"}
	const PROBE_LAYER := 1 << 31
	var keep_l: int = p.collision_layer; var keep_f: bool = p.freeze
	p.freeze = true; p.collision_layer = PROBE_LAYER
	PhysicsServer3D.body_set_state(p.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, p.global_transform)
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var hits := []
	for ray in r.get("rays", []):
		var q := PhysicsRayQueryParameters3D.create(Vector3(ray[0][0], ray[0][1], ray[0][2]), Vector3(ray[1][0], ray[1][1], ray[1][2]), PROBE_LAYER)
		var h := space.intersect_ray(q)
		hits.append([snappedf(h.position.x, 0.0001), snappedf(h.position.y, 0.0001), snappedf(h.position.z, 0.0001)] if not h.is_empty() else null)
	# the drawn surface: the vis "Look" if there is one, else every visible mesh under the prop
	var look: Node = p.get_node_or_null("Look")
	var mis: Array = (look if look else p).find_children("*", "MeshInstance3D", true, false).filter(func(m): return (m as MeshInstance3D).is_visible_in_tree() and (m as MeshInstance3D).mesh != null)
	var tris := []; var areas := []; var tot := 0.0; var tri_mi := []
	for mi in mis:
		var g: Transform3D = (mi as Node3D).global_transform
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var ix = a[Mesh.ARRAY_INDEX]
			var n: int = (ix as PackedInt32Array).size() if ix != null else vs.size()
			for i in range(0, n - 2, 3):
				var t := [g * vs[ix[i] if ix != null else i], g * vs[ix[i + 1] if ix != null else i + 1], g * vs[ix[i + 2] if ix != null else i + 2]]
				var ar: float = 0.5 * ((t[1] - t[0]) as Vector3).cross(t[2] - t[0]).length()
				tris.append(t); tot += ar; areas.append(tot); tri_mi.append(str((mi as Node).name))
	var ns := int(r.get("samples", 0)); var rad := float(r.get("r", 0.005)); var covered := 0; var worst := []
	var rng := RandomNumberGenerator.new(); rng.seed = 26
	var sp := SphereShape3D.new(); sp.radius = rad
	var sq := PhysicsShapeQueryParameters3D.new(); sq.shape = sp; sq.collision_mask = PROBE_LAYER
	var sp2 := SphereShape3D.new(); sp2.radius = 0.003
	var sq2 := PhysicsShapeQueryParameters3D.new(); sq2.shape = sp2; sq2.collision_mask = PROBE_LAYER
	var fat := 0; var fat_eg := []
	# (bug pass 6) EXPOSED-ONLY mode, as tools/eval_hulls.py: a sample counts only if a ray from OUTSIDE reaches it first (a
	# candle sealed in the lantern's glass, a Meshy inner shell can't be touched, so its collider fit is meaningless); its AIR
	# side is known (where the ray came from), so fat = the probe sphere 8 mm out on THAT side touches the collider.
	var exposed_mode := bool(r.get("exposed", false))
	var tri_rid := RID(); var tri_shape: ConcavePolygonShape3D = null
	const TRI_LAYER := 1 << 30
	var dirs := []
	var n_exp := 0; var fat_exp := 0; var cov_exp := 0; var fat_exp_eg := []; var fat_depth := {}; var fat_mesh := {}; var exp_mesh := {}
	if exposed_mode and tot > 0.0:
		var faces := PackedVector3Array()
		for t in tris: faces.append(t[0]); faces.append(t[1]); faces.append(t[2])
		tri_shape = ConcavePolygonShape3D.new(); tri_shape.backface_collision = true; tri_shape.set_faces(faces)
		tri_rid = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(tri_rid, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(tri_rid, tri_shape.get_rid())
		PhysicsServer3D.body_set_collision_layer(tri_rid, TRI_LAYER); PhysicsServer3D.body_set_collision_mask(tri_rid, 0)
		PhysicsServer3D.body_set_space(tri_rid, p.get_world_3d().space)
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				for z in [-1, 0, 1]:
					if x != 0 or y != 0 or z != 0: dirs.append(Vector3(x, y, z).normalized())
	var reach := 1.0
	if exposed_mode:
		var bb := AABB(tris[0][0], Vector3.ZERO) if not tris.is_empty() else AABB()
		for t in tris:
			for q in t: bb = bb.expand(q)
		reach = bb.size.length() + 0.2
	for k in (ns if tot > 0.0 else 0):
		var x := rng.randf() * tot
		var lo := 0; var hi := areas.size() - 1
		while lo < hi:
			var mid := (lo + hi) >> 1
			if areas[mid] < x: lo = mid + 1
			else: hi = mid
		var t: Array = tris[lo]
		var u := rng.randf(); var v := rng.randf()
		if u + v > 1.0: u = 1.0 - u; v = 1.0 - v
		var pt: Vector3 = t[0] + (t[1] - t[0]) * u + (t[2] - t[0]) * v
		sq.transform = Transform3D(Basis(), pt)
		if not space.intersect_shape(sq, 1).is_empty(): covered += 1
		elif worst.size() < 5: worst.append([snappedf(pt.x, 0.001), snappedf(pt.y, 0.001), snappedf(pt.z, 0.001)])
		# FAT check: 8 mm OUT from the surface along the face normal (into a cup's hollow too) nothing may be within 3 mm
		var nrm: Vector3 = ((t[2] - t[0]) as Vector3).cross(t[1] - t[0]).normalized()   # (Godot winds front faces CLOCKWISE)
		# BOTH sides: a correct collider leaves the AIR side free (whichever it is — Meshy meshes have flipped faces); fat = neither
		sq2.transform = Transform3D(Basis(), pt + nrm * float(r.get("out", 0.008)))
		var side_a := not space.intersect_shape(sq2, 1).is_empty()
		sq2.transform = Transform3D(Basis(), pt - nrm * float(r.get("out", 0.008)))
		if side_a and not space.intersect_shape(sq2, 1).is_empty():
			fat += 1
			if fat_eg.size() < 3: fat_eg.append([snappedf(pt.x, 0.001), snappedf(pt.y, 0.001), snappedf(pt.z, 0.001)])
		if tri_rid.is_valid():
			var air := Vector3.ZERO
			# straight down each face normal first, then the other directions squarest-first (a grazing ray, or one through a
			# Meshy seam, can reach a point from the wrong side; the normal ray can't)
			var order: Array = [-nrm, nrm] + dirs.duplicate()
			order.sort_custom(func(a, b): return absf((a as Vector3).dot(nrm)) > absf((b as Vector3).dot(nrm)))
			for d in order:
				var rq := PhysicsRayQueryParameters3D.create(pt - (d as Vector3) * reach, pt + (d as Vector3) * 0.002, TRI_LAYER)
				rq.hit_back_faces = true
				var h := space.intersect_ray(rq)
				if not h.is_empty() and h.rid == tri_rid and (h.position as Vector3).distance_to(pt) < 0.002: air = -(d as Vector3); break
			if air != Vector3.ZERO:
				n_exp += 1; exp_mesh[tri_mi[lo]] = int(exp_mesh.get(tri_mi[lo], 0)) + 1
				sq.transform = Transform3D(Basis(), pt)
				if not space.intersect_shape(sq, 1).is_empty(): cov_exp += 1
				# the probe goes out along the FACE normal, turned to the side the ray came from (along a grazing ray it would sit
				# only 8·sinθ mm off the surface and every convex fit would read fat)
				var na: Vector3 = nrm if nrm.dot(air) >= 0.0 else -nrm
				sq2.transform = Transform3D(Basis(), pt + na * float(r.get("out", 0.008)))
				if not space.intersect_shape(sq2, 1).is_empty():
					fat_exp += 1
					# how far out it still touches (5 mm → 29 mm of collider beyond the drawn surface) and on which mesh
					var depth := 0.005
					for o in [0.012, 0.016, 0.024, 0.032]:
						sq2.transform = Transform3D(Basis(), pt + na * o)
						if space.intersect_shape(sq2, 1).is_empty(): break
						depth = o - 0.003
					var dk := "%d" % int(round(depth * 1000.0)); fat_depth[dk] = int(fat_depth.get(dk, 0)) + 1
					var mn: String = tri_mi[lo]; fat_mesh[mn] = int(fat_mesh.get(mn, 0)) + 1
					if fat_exp_eg.size() < 5: fat_exp_eg.append([snappedf(pt.x, 0.001), snappedf(pt.y, 0.001), snappedf(pt.z, 0.001)])
	if tri_rid.is_valid(): PhysicsServer3D.free_rid(tri_rid)
	p.collision_layer = keep_l; p.freeze = keep_f
	var pieces: int = p.get_children().filter(func(c): return c is CollisionShape3D).size()
	return {"ok": true, "hits": hits, "pieces": pieces, "samples": ns, "covered": covered, "coverage": (float(covered) / ns) if ns > 0 else -1.0,
		"uncovered_eg": worst, "fat": (float(fat) / ns) if ns > 0 else -1.0, "fat_eg": fat_eg, "at": [p.global_position.x, p.global_position.y, p.global_position.z],
		"exposed": n_exp, "coverage_exp": (float(cov_exp) / n_exp) if n_exp > 0 else -1.0, "fat_exp": (float(fat_exp) / n_exp) if n_exp > 0 else -1.0,
		"fat_exp_eg": fat_exp_eg, "fat_depth_mm": fat_depth, "fat_mesh": fat_mesh, "exp_mesh": exp_mesh}


## (tests) is this a local test world? offline, or joined to a server on this machine (the harness's :7801) — never the temple
func _test_world() -> bool:
	return not Net.online() or Net.arg("join").begins_with("127.0.0.1:")

## (tests) the puppet: straight to the next point at that leg's speed (eased by `accel` if given); reported like my own motion
var _puppet_acc := 0.0
var _puppet_v := 0.0
func _puppet_step(delta: float) -> Vector3:
	var left := 0.0
	var at := _pos; var m := Vector3.ZERO
	if not _puppet.is_empty():
		var vw: float = max(float(_puppet[0][1]), 0.01)
		_puppet_v = vw if _puppet_acc <= 0.0 else move_toward(_puppet_v, vw, _puppet_acc * delta)
	while not _puppet.is_empty():
		var p: Vector3 = _puppet[0][0]; var v: float = max(_puppet_v, 0.01)
		var budget: float = v * delta - left
		var d := at.distance_to(p)
		if d > budget:
			m += (p - at).normalized() * budget; break
		m += p - at; at = p; left += d
		_puppet.pop_front()
		if _puppet.is_empty():
			_events.append({"type": "puppet_done", "t": Time.get_unix_time_from_system()}); break
	if Vector2(m.x, m.z).length() > 0.01 and not _look_set: _yaw = atan2(-m.x, -m.z)
	return m

## a tool param that may arrive as a bool, a number or a string ("false" must be false)
static func _truthy(v) -> bool:
	if v is String: return v.strip_edges().to_lower() in ["1", "true", "yes", "on"]
	return bool(v)


## (coop5 tests) a prop's first box collider in its own frame: [centre, size] (crowd spots on the car) — [] if none
func _box_of(p: Node) -> Array:
	for c in p.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D: return [_v3(c.position), _v3((c.shape as BoxShape3D).size)]
	return []

## (coop5-1104, step 5 measurements) THE DRAWN PICTURE, once per physics frame, sampled in _process (after the frame's physics
## steps — what a headset would render): [unix t, physics frame, prop xyz, prop quat xyzw, my L xyz, my R xyz, ε len, my grip
## gap (m, −1 = not holding), [[peer, hand, drawn hand xyz, gap to prop × grip]…] for every OTHER holder's hand, my playback lag s]
## Sampled by a child node that runs LAST in every physics step (a headless bot renders only ~30 frames a second, a headset 72–90:
## _process would see one physics step in three)
var _ctr := {}
var _ctr_node: Node
class _CoopRec extends Node:
	var cb: Callable
	func _physics_process(_d: float) -> void: cb.call()
func _cooptrace_cmd(r: Dictionary) -> Dictionary:
	if r.get("on", true) and r.has("prop"):
		if not Props._props.has(str(r.prop)): return {"ok": false, "error": "no such prop"}
		_ctr = {"prop": str(r.prop), "s": [], "pf": -1}
		if _ctr_node == null:
			_ctr_node = _CoopRec.new(); _ctr_node.cb = _cooptrace_sample; _ctr_node.process_physics_priority = 10000
			get_tree().root.add_child(_ctr_node)
		return {"ok": true}
	var out: Array = _ctr.get("s", []); _ctr = {}
	return {"ok": true, "n": out.size(), "s": out}

func _cooptrace_sample() -> void:
	if _ctr.is_empty(): return
	var pf := Engine.get_physics_frames()
	if pf == int(_ctr.pf): return
	_ctr.pf = pf
	var p = Props._props.get(_ctr.prop)
	if p == null or not is_instance_valid(p): return
	var xf: Transform3D = p.global_transform
	var q := Quaternion(xf.basis.orthonormalized())
	var pose := get_pose()
	var me_ := Props.my_id()
	var mygap := -1.0; var others := []
	for row in Props.holders.get(p.prop_id, []):
		var gx: Transform3D = xf * (row[2] as Transform3D)
		if int(row[0]) == me_:
			var hx: Transform3D = pose["left"] if int(row[1]) == 0 else pose["right"]
			mygap = maxf(mygap, gx.origin.distance_to(hx.origin))
		else:
			var ra = Net._remotes.get(int(row[0]))
			if ra == null or not is_instance_valid(ra) or int(row[1]) > 1: continue
			var hp: Vector3 = ra._hands[int(row[1])].global_position
			others.append([int(row[0]), int(row[1]), snappedf(hp.x, 0.0001), snappedf(hp.y, 0.0001), snappedf(hp.z, 0.0001), snappedf(hp.distance_to(gx.origin), 0.0001)])
	var eps = p.get("_coop_eps")
	var lag := -1.0
	if p.get("_pb") is Array and not p._pb.is_empty() and float(p._play_t) >= 0.0: lag = float(p._pb.back()[0]) - float(p._play_t)
	var l: Vector3 = pose["left"].origin; var rr: Vector3 = pose["right"].origin
	(_ctr.s as Array).append([snappedf(Time.get_unix_time_from_system(), 0.0001), pf,
		snappedf(xf.origin.x, 0.0001), snappedf(xf.origin.y, 0.0001), snappedf(xf.origin.z, 0.0001),
		snappedf(q.x, 0.0001), snappedf(q.y, 0.0001), snappedf(q.z, 0.0001), snappedf(q.w, 0.0001),
		snappedf(l.x, 0.0001), snappedf(l.y, 0.0001), snappedf(l.z, 0.0001), snappedf(rr.x, 0.0001), snappedf(rr.y, 0.0001), snappedf(rr.z, 0.0001),
		snappedf((eps as Vector3).length(), 0.0001) if eps is Vector3 else 0.0, snappedf(mygap, 0.0001), others, snappedf(lag, 0.0001)])


## (spleef2-1105) the launch velocity at `speed` (horizontal) that lands a ball from `a` on `b` (flat-ish throws)
func _ballistic(a: Vector3, b: Vector3, speed: float) -> Vector3:
	var d := b - a; var hz := Vector2(d.x, d.z); var L := hz.length()
	if L < 0.05: return Vector3(0, -speed, 0)
	var t := L / speed
	var vy := (d.y + 0.5 * 9.80665 * t * t) / t
	return Vector3(d.x / L * speed, vy, d.z / L * speed)


# ================================================================ (6C ice W7 + W8, mp6c-1114) the bot's SKATING + BLIZZARD (tests)
## The bot drives the SAME code the VR rig does: skate.gd's skater (gaze heading/pitch + stick → sections) laid through
## Powers/IceSkate (predicted here, validated by the server), and IceStreams.stream() for blizzard streams. I float, so the bot's
## eye simply RIDES the skater's feet (+ HOVER along the ice's up); with "ride" on it stands HOVER above whatever is under it.
const SkateK := preload("res://scripts/skate.gd")
var _skb := {}                         ## {} = not skating · {sk, heading, pitch, stick, loops, refused: [idx], why, hold_t, laid}
var _skb_last := {}                    ## the last run's end (why, refused, laid) — kept after it stops, for the suite
var _ride := false
var _bliz_list: Array = []             ## my live streams [{at, dir, kind}] (re-sent at 10 Hz by IceStreams.stream)
var _bliz_was := false

static func _gaze_of(heading_deg: float, pitch_deg: float) -> Vector3:
	var h := deg_to_rad(heading_deg); var p := deg_to_rad(pitch_deg)
	return Vector3(-sin(h) * cos(p), sin(p), -cos(h) * cos(p)).normalized()

func _now_s() -> float: return Time.get_ticks_msec() / 1000.0

## a cast's aim from a command: target (a person's name) → {id} | at [x,y,z] → {at} | dir [x,y,z] → {dir} | {error}
func _cast_aim(r: Dictionary) -> Dictionary:
	if str(r.get("target", "")) != "":
		var sid: int = casts.person_id(str(r.target))
		return {"id": sid} if sid >= 0 else {"error": "'%s' isn't in the world" % str(r.target)}
	if r.has("at"): return {"at": _vec(r.at)}
	if r.has("dir") and _vec(r.dir).length() >= 0.01: return {"dir": _vec(r.dir)}
	return {"error": "needs target (a person's name), at [x,y,z] or dir [x,y,z]"}

## {"cmd":"skate", "op": …}
##   on    {heading°, pitch°, speed (start m/s), stick (-1..1), loops, lift (feet above the floor under me, m)} — start (the B+Y toggle)
##   steer {heading, pitch, stick}  ·  off — stop (the trail STAYS: persistence is by distance)
##   raw   {secs: [[chain, idx, a, b, n], …], loops, predict} — a CHEATING client: sections sent as-is (predicted locally when
##         predict, the way lay() does), the server must refuse the forged ones
##   state (default) — my skater + every section I hold (by owner, melting), refusals the server told me (not consumed)
func _skate_cmd(r: Dictionary) -> Dictionary:
	var sn = Net.powers.skate if Net.powers else null
	if sn == null: return {"ok": false, "error": "no IceSkate module"}
	match str(r.get("op", "state")):
		"on":
			if sn.has_method("take_melted_off"): sn.take_melted_off()   # (int8b) a melt-off word from BEFORE this run never ends it
			var space := get_world_3d().direct_space_state
			var q := PhysicsRayQueryParameters3D.create(_pos, _pos + Vector3.DOWN * 6.0, 1)   # (the world layer)
			q.exclude = _self_rids
			var hit := space.intersect_ray(q)
			var floor_y: float = hit.position.y if not hit.is_empty() else _pos.y - HOVER
			var feet := Vector3(_pos.x, floor_y + float(r.get("lift", 0.0)), _pos.z)
			var hd := float(r.get("heading", 0.0)); var pt := float(r.get("pitch", 0.0))
			var gz := _gaze_of(hd, pt)
			var loops := _truthy(r.get("loops", true))
			# (7A §5 ★ NEVER BELOW GROUND) my trail gets the same ground guard as a player's (the ray + filter IceSkate's G-GROUND uses)
			var gfn := func(p: Vector3) -> float: return sn.ground_y(get_world_3d().direct_space_state, p, 1.0, 6.0)
			var sk: Dictionary = SkateK.skater_new(feet, Vector3(gz.x, 0.0, gz.z), float(r.get("speed", 0.0)), gz, loops, gfn)
			sk.chain_base = 0
			sn.set_my_head(_pos)
			var ch: int = sn.new_chain()
			_skb = {"sk": sk, "heading": hd, "pitch": pt, "stick": float(r.get("stick", 0.0)), "loops": loops, "refused": [], "why": "",
				"hold_t": -1.0, "laid": (sk.out_new as Array).size(), "chains": [ch]}
			sn.lay(sk.out_new, loops)
		"steer":
			if _skb.is_empty(): return {"ok": false, "error": "not skating"}
			for k in ["heading", "pitch", "stick"]: if r.has(k): _skb[k] = float(r[k])
		"off":
			if not _skb.is_empty(): _skate_end("off")
		"raw":
			var me: int = Net.powers.my_key()
			var batch := []
			for e in r.get("secs", []):
				var a := _vec(e[2]); var b := _vec(e[3]); var n := _vec(e[4])
				if _truthy(r.get("predict", true)): sn._add(me, int(e[0]), int(e[1]), a, b, n)
				batch.append([int(e[0]), int(e[1]), a, b, n])
			if Net.online() and not Net.is_server: sn._sec_up.rpc_id(1, batch, _truthy(r.get("loops", true)))
			return {"ok": true, "sent": batch.size(), "me": me}
	var owners := {}
	for k in sn.secs:
		var s: Dictionary = sn.secs[k]
		var o := str(int(s.owner))
		if not owners.has(o): owners[o] = {"n": 0, "melting": 0, "chains": {}}
		owners[o].n += 1
		if float(s.melt_t) >= 0.0: owners[o].melting += 1
		owners[o].chains[str(int(s.chain))] = int(owners[o].chains.get(str(int(s.chain)), 0)) + 1
	var out := {"ok": true, "me": Net.powers.my_key(), "skating": not _skb.is_empty(), "sections": sn.secs.size(), "owners": owners,
		"refused_at": sn.refused_at.duplicate(), "my_chain": sn.my_chain, "stats": sn.stats.duplicate(), "pos": _v3(_pos),
		"last": _skb_last.duplicate(true)}
	if not _skb.is_empty():
		var sk2: Dictionary = _skb.sk
		out["v"] = snappedf(float(sk2.v), 0.01); out["feet"] = _v3(sk2.feet); out["refused"] = _skb.refused; out["laid"] = _skb.laid
		out["chains"] = _skb.chains
	return out

func _skate_end(why: String) -> void:
	_skb_last = {"why": why, "refused": _skb.get("refused", []), "laid": _skb.get("laid", 0), "chains": _skb.get("chains", []),
		"v": snappedf(float((_skb.sk as Dictionary).get("v", 0.0)), 0.01) if _skb.has("sk") else 0.0}
	_skb = {}

## per physics tick while skating / riding → my new eye position
func _tick_6c_move(delta: float, space: PhysicsDirectSpaceState3D) -> Vector3:
	var p := _pos
	if not _skb.is_empty():
		var sn = Net.powers.skate if Net.powers else null
		var sk: Dictionary = _skb.sk
		if sn == null: _skate_end("no module"); return p
		var now := _now_s()
		var mo: String = sn.take_melted_off() if sn.has_method("take_melted_off") else ""
		if mo != "": _skate_end("melted:" + mo); return p        # (int8b-1120, DK-D8-43) the VR rig's rule (power_web_vr): fire melted my ice ⇒ OFF
		var ri: int = sn.take_refused(sn.my_chain)
		if ri >= 0:                                            # the server refused a section: the trail ends there (the rig's rule)
			SkateK.skater_truncate(sk, int(sk.get("chain_base", 0)) + ri)
			(_skb.refused as Array).append(ri)
			(_skb.chains as Array).append(sn.new_chain()); sk.chain_base = (sk.nodes as Array).size() - 1
			_skb.hold_t = now + 0.2
		sk.hold = now < float(_skb.hold_t)
		var sm: float = Net.powers.status.my_mult() if Net.powers.get("status") != null else 1.0
		var e: String = SkateK.skater_step(sk, _gaze_of(float(_skb.heading), float(_skb.pitch)), float(_skb.stick) * maxf(sm, 0.0), Vector3.ZERO, delta)
		_skb.laid = int(_skb.laid) + (sk.out_new as Array).size()
		sn.lay(sk.out_new, bool(_skb.loops))
		if e != "": _skate_end(e); return p                   # (I float: off the ice I just stop where I am)
		p = (sk.feet as Vector3) + (sk.n as Vector3) * HOVER
		sn.set_my_head(p)
		_target = p
		_yaw = float(_skb.heading) * PI / 180.0
	elif _ride:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.2, p + Vector3.DOWN * (HOVER + 1.0), 1)   # (the world layer: pillars + floors)
		q.exclude = _self_rids
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			p = Vector3(p.x, (hit.position as Vector3).y + HOVER, p.z)
			_target = Vector3(_target.x, p.y, _target.z)
	return p

## {"cmd":"bliz", "op": …}
##   stream {list: [{to: [x,y,z] | dir: [x,y,z], at?: [x,y,z], kind: "one"|"joined"}]} — my live streams (re-sent at 10 Hz until
##          "stop"); at = my mouth (default: 0.5 m from my eye toward `to`)
##   stop   · raw {w: [[at, dir, kind], …]} one forged report straight to the server (a cheating client)
##   state (default) — the streams I see (the server's 10 Hz word), every pillar (its last word + the LENGTH MY COLLIDER is at
##          right now: the client's extrapolation), my slow/frozen
func _bliz_cmd(r: Dictionary) -> Dictionary:
	var ist = Net.powers.get("ice_streams") if Net.powers else null
	if ist == null: return {"ok": false, "error": "no IceStreams module"}
	match str(r.get("op", "state")):
		"stream":
			_bliz_list = []
			for e in r.get("list", []):
				var to := _vec(e.get("to")) if e.has("to") else Vector3.INF
				var at := _vec(e.get("at")) if e.has("at") else (_pos + ((to - _pos).normalized() * 0.5 if to.is_finite() else Vector3.ZERO))
				var dir := _vec(e.get("dir")) if e.has("dir") else (to - at)
				_bliz_list.append({"at": at, "dir": dir.normalized(), "kind": str(e.get("kind", "one"))})
		"stop":
			_bliz_list = []
		"raw":
			var w := []
			for e in r.get("w", []): w.append([_vec(e[0]), _vec(e[1]), str(e[2])])
			if Net.online() and not Net.is_server: ist._bliz_up.rpc_id(1, w)
			return {"ok": true, "sent": w.size()}
	var ps := {}
	for pid in ist.pillars:
		var pp: Dictionary = ist.pillars[pid]
		var row := {"kind": pp.kind, "len": snappedf(float(pp.get("len", 0.0)), 0.001), "rate": snappedf(float(pp.get("rate", 0.0)), 0.001),
			"base": _v3(pp.base), "axis": _v3(pp.axis)}
		if is_instance_valid(pp.get("body")):
			var tip: Vector3 = (pp.body as Node3D).global_transform.origin
			row["tip"] = _v3(tip); row["body_len"] = snappedf((tip - (pp.base as Vector3)).dot((pp.axis as Vector3).normalized()), 0.001)
		ps[str(pid)] = row
	var sn := {}
	for id in ist.seen: sn[str(id)] = (ist.seen[id].list as Array).map(func(x): return [_v3(x[0]), _v3(x[1]), str(x[2])])
	var sfx = Net.powers.status if Net.powers else null
	return {"ok": true, "me": Net.powers.my_key(), "seen": sn, "pillars": ps, "streaming": _bliz_list.size(), "pos": _v3(_pos),
		"slow": snappedf(sfx.my_slow(), 0.001) if sfx else -1.0, "frozen": sfx.my_frozen() if sfx else false,
		"t": snappedf(_now_s(), 0.001)}

func _tick_6c_bliz() -> void:
	var ist = Net.powers.get("ice_streams") if Net.powers else null
	if ist == null: return
	ist.set_my_head(_pos)
	ist.stream(_bliz_list)
	_bliz_was = not _bliz_list.is_empty()


## (7A, Zeke 20:52: water sources should be REAL named objects "my bot can see") every water source within 20 m: open water
## (group water_body — the water temple pool, fountains, tubs), power puddles (the water ledger) and ordinary spills
func water_near(me: Vector3, r := 20.0) -> Array:
	var out := []
	for b in get_tree().get_nodes_in_group("water_body"):
		if not (b is Node3D): continue
		var d := (b as Node3D).global_position.distance_to(me)
		if d <= r: out.append({"what": str(b.get_meta("label", b.name)), "kind": "open water", "at": _v3((b as Node3D).global_position), "dist_m": snappedf(d, 0.01), "infinite": true})
	var wc = Net.powers.water if Net.powers else null
	if wc != null:
		for pid in wc.puddles:
			var at: Vector3 = wc.puddles[pid].at; var d := at.distance_to(me)
			if d <= r: out.append({"what": "water puddle %d" % int(pid), "kind": "puddle", "at": _v3(at), "dist_m": snappedf(d, 0.01), "u": snappedf(float(wc.puddles[pid].u), 0.01)})
	var sp = Water.get("puddles") if Water else null
	if sp != null and is_instance_valid(sp):
		for p in sp.list:
			var d := (p.at as Vector3).distance_to(me)
			if d <= r: out.append({"what": "spill", "kind": "spill", "at": _v3(p.at), "dist_m": snappedf(d, 0.01), "litres": snappedf(float(p.vol) * 1000.0, 0.01)})
	out.sort_custom(func(a, b): return a.dist_m < b.dist_m)
	return out.slice(0, 12)

# ---------------------------------------------------------------- (int8b-1120, tests) a bot's EARTH move — the human cast path
var _earth_react := {}                 ## {move, yaw, within, until, known} — armed by {"cmd":"earthcast","within":m}
var earth_react_log: Array = []        ## {move, rid, d, t}
func _earth_react_tick() -> void:
	var ea = Net.powers.get("earth") if Net.powers else null
	var now := Time.get_ticks_msec() / 1000.0
	if ea == null or now > float(_earth_react.until): _earth_react = {}; return
	var feet: Vector3 = casts._earth_feet()
	for rid in ea.rocks:
		if rid in (_earth_react.known as Array): continue            # only a rock that appeared AFTER I armed (the incoming one)
		var p: Vector3 = ea.rock_pos(int(rid))
		if not p.is_finite(): continue
		var d := Vector2(p.x - feet.x, p.z - feet.z).length()
		if d <= float(_earth_react.within):
			earth_react_log.append({"move": _earth_react.move, "rid": int(rid), "d": snappedf(d, 0.01), "t": snappedf(now, 0.001)})
			var mv := str(_earth_react.move); var yaw := float(_earth_react.yaw)
			_earth_react = {}
			casts.earth_move(mv, yaw)
			return
