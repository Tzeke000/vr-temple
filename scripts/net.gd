extends Node
## Net — autoload. ENet multiplayer for the temple.
##   Dedicated server:  LUMENServer.x86_64 --headless -- --server [--port=7777]          (headless on iris-home, no local player)
##   Client:            LUMEN.exe --join=HOST[:PORT] [--code=XXXX] (or the Multiplayer tab in Settings)
## Model: every client is authoritative over its OWN rig. Clients send get_pose() ~20 Hz to the
## server; the server relays to everyone else; peers draw a RemoteAvatar per player and interpolate.
## Shared world state (EDM stage on/off) is server-authoritative: clients REQUEST, server decides.
## Access: server holds user://server.cfg {join_code, allowed_names}. Wrong code / not on the
## list ⇒ rejected + disconnected. Empty allowed_names = anyone with the code.
## Iris joins later as just another (headless) client — same path as everyone.

signal status_changed(text: String)
signal roster_changed()
signal notice(text: String)     ## short message for the local player's HUD
signal player_arrived(id: int)  ## another player appeared (joined after me)
signal welcomed(my_name: String) ## the server accepted me, under this (invite) name

const _DayNightS := preload("res://scripts/daynight.gd")   ## (misc8d-1121) its CHEAT_TAG (make_day/night on the wire)
const DEFAULT_PORT := 7777
const MAX_PEERS := 16          ## players in the temple at once
const ENET_SLOTS := 32         ## connections ENet holds (audit M2: half-open ones can't fill the 16 player places)
const SEND_HZ := 30.0          ## hands carry the social signal (research §4.2: 30 Hz)
const SERVER_CFG := "user://server.cfg"
## Encryption: DTLS with a PINNED self-signed cert. The cert (public) ships in every build at
## CERT_PATH; the private key lives ONLY on the server at KEY_PATH (never in the project/build).
## A client only completes the handshake with a server holding that key ⇒ no impostor server,
## no sniffing of invite keys. CN must equal TLS_NAME.
const CERT_PATH := "res://net/temple_server.crt"
const KEY_PATH := "user://temple_server.key"
const TLS_NAME := "iris-temple"
const AUTH_TIMEOUT_S := 3.0    ## (audit M2) no valid hello in the auth step by then ⇒ the engine drops the peer
## (audit H1, Zeke 10-30) OWNER names — invites whose holder Iris treats as the owner (full tools) — only ARE themselves
## when they connect from the home network: server.cfg [access] home_nets = ["CIDR", ..] (the CT's config ONLY, never
## in the repo). From anywhere else (or with no home_nets set) the server names them "<name> (remote)", non-admin, so a
## leaked/copied invite is just a guest. [access] owner_names overrides the list. Iris's own invite is not an owner name.
const OWNER_NAMES_DEFAULT := ["Zeke"]
const REMOTE_SUFFIX := " (remote)"
## (rp7a, CLASS) is the player SHOWN as `shown` the one ASKED for by name? An owner joining from outside the home nets is shown
## "zeke (remote)" — Iris's follow / lead / pat looked for an EXACT display name, so "follow zeke" found nobody (mp/botstatus
## T2-T4: follow mode 'gone'). Case-insensitive, the remote suffix ignored on either side. EVERY name lookup goes through this.
static func same_name(shown, asked) -> bool:
	var a := str(shown).strip_edges().to_lower().trim_suffix(REMOTE_SUFFIX)
	var b := str(asked).strip_edges().to_lower().trim_suffix(REMOTE_SUFFIX)
	return a != "" and a == b
const IN_USE := "invite already in use"   ## (audit M3) one live session per invite; the client keeps retrying (stale drop)
const ALLOWED_ACTIONS := ["stage_on", "stage_off", "drop_test", "reset_cans", "make_day", "make_night", "chess_reset", "water_refill", "slime_reset", "prop_storm", "lanes_test", "ragdoll_reset", "car_hoist", "car_reset", "world_reset"]   # (wreset-1117) + the admin WORLD RESET (hosts only, below)
const HOST_ONLY := ["make_day", "make_night", "prop_storm", "world_reset"]
const WorldReset = preload("res://scripts/world_reset.gd")
var wreset = WorldReset.new()   ## (wreset-1117) the admin world reset: boot state + the reset itself (world_reset.gd)
var wreset_refused := 0          ## (tests) world_reset asks refused (not a host)
const ALLOWED_KINDS := ["vr", "desktop", "bot", "none"]
## token buckets: kind -> [per_second, burst]. Sustained flooding past these = kicked.
const RATES := {"pose": [40.0, 60.0], "voice": [90.0, 140.0], "ctrl": [12.0, 24.0], "action": [4.0, 8.0], "hello": [0.5, 3.0], "kick": [1.0, 3.0], "stroke": [30.0, 60.0], "arms": [15.0, 30.0],
	"props": [25.0, 50.0], "slime": [80.0, 160.0], "water": [12.0, 24.0], "music": [70.0, 120.0], "grab": [10.0, 20.0],
	"dmx": [30.0, 60.0], "shots": [10.0, 20.0], "claim": [12.0, 24.0], "bow": [20.0, 40.0], "fx": [8.0, 16.0],
	"web": [10.0, 20.0], "gun": [8.0, 16.0], "thrust": [8.0, 16.0], "ragdoll": [40.0, 70.0], "blade": [10.0, 20.0], "cast": [4.0, 8.0], "flame": [24.0, 48.0], "palm": [24.0, 48.0], "charge": [24.0, 48.0], "hit": [12.0, 24.0], "held": [24.0, 48.0], "tent": [32.0, 64.0], "calib": [2.0, 6.0]}     ## (6C water W6) "held" = held fireballs (extinguish _held_up, 2 hands × 10 Hz) — its OWN budget, never fire's co-op "palm" offers · (spar2 1119) "charge" = forming-ball state (fire_casts._charge_up, 2 hands × 10 Hz) · ## props/slime used to share "pose" (30 Hz) ⇒ carrying anything for ~20 s got you KICKED (10-23)
var _buckets := {}              ## server: peer_id -> {kind: [tokens, last_ts]}
var _strikes := {}              ## server: peer_id -> flood strikes

var world: Node                 ## set by world.gd
var powers: Node                ## POWERS (powers.gd, 10-25): /root/Net/Powers — superpower picks, grants, web sync
var kinds := {}                 ## (spleef2-1105) server: peer -> its rig kind from hello ("vr" / "desktop" / "bot") — Spleef's desktop reload
var spleef: Node                ## (spleef-1105) SPLEEF's round authority (spleef.gd): /root/Net/Spleef
var ammo: Node                  ## (d7c-ammo-1115) hip ammo: S/M/L + energy pools, drawn mags, pouch, infinite cheat (ammo.gd): /root/Net/Ammo
var firearms: Node              ## (guns6b-1114) guns: shots, slide racks, magazines + the SERVER's bullets (firearms.gd): /root/Net/Firearms
var damage: Node                ## (damage6a-1114) HEALTH + blunt/melee/punch damage, server-authoritative (damage.gd): /root/Net/Damage
var is_server := false
var status := "offline"
var names := {}                 ## peer_id -> display name (accepted players only)
var joined_at := {}             ## server: peer_id -> unix seconds it was admitted (presence-1128: the launcher's "on for 25 min")
var looks := {}                 ## peer_id -> [avatar_id, height_m, arm_scale]  (what everyone sees of them — the SAME body
                                ## they see themselves in: arm_scale = their T-pose arm calibration, 10-30 parity)
var sits := {}                  ## peer_id -> seat Transform3D (who is sitting where)
var stage_on := false
var stage_xf := Transform3D()
var _remotes := {}              ## peer_id -> RemoteAvatar
var _send_accum := 0.0
var _cfg := ConfigFile.new()
var _join_code := ""
var _accepted := false          ## client: server said welcome
var is_admin := false           ## client: server accepted our admin code (can kick)
var admins := {}                ## server: peer_id -> true
var _peer_key := {}             ## server: peer_id -> invite key (one live session per invite, audit M3)
var _last_seen := {}            ## server: peer_id -> last pose time (s) — a session STALE_S quiet can be replaced
const STALE_S := 4.0
var muted := {}                 ## client-local: peer_id -> true (persists across their reconnects by name)
var _admin_code := ""
# reconnect (step 5): keep trying with backoff after a drop, unless we left or were refused
var _want_online := false
var _refused := false
var _last_host := ""
var _last_port := DEFAULT_PORT
var _retry_delay := 2.0
var _retry_pending := false
## (client-1031) a DEAD server (crash, power cut — no goodbye packet) used to go unnoticed for up to ENet's default 30 s per
## peer timeout: the server peer is dropped after 2.5–6 s of unacknowledged traffic instead (ENet pings every 0.5 s, so a live
## but slow link never comes close). [limit, min ms, max ms] — ENetPacketPeer.set_timeout
const SERVER_TIMEOUT := [32, 2500, 6000]
var _dropped := false            ## lost the server while online — the next welcome says "back online"

func _ready() -> void:
	powers = Node.new(); powers.set_script(load("res://scripts/powers.gd")); powers.name = "Powers"; add_child(powers)
	spleef = Node.new(); spleef.set_script(load("res://scripts/spleef.gd")); spleef.name = "Spleef"; add_child(spleef)
	damage = Node.new(); damage.set_script(load("res://scripts/damage.gd")); damage.name = "Damage"; add_child(damage)
	firearms = Node.new(); firearms.set_script(load("res://scripts/firearms.gd")); firearms.name = "Firearms"; add_child(firearms)
	ammo = Node.new(); ammo.set_script(load("res://scripts/ammo.gd")); ammo.name = "Ammo"; add_child(ammo)   # (d7c-ammo-1115)
	var pr := Node.new(); pr.set_script(load("res://scripts/perf_report.gd")); pr.name = "PerfReport"; add_child(pr)   # (perf-1104) opt-in reports
	var br := Node.new(); br.set_script(load("res://scripts/bug_report.gd")); br.name = "BugReport"; add_child(br)   # (bugreport-1105) REPORT A BUG
	_load_social()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	if arg("nettest") != "": _self_test.call_deferred()
	if arg("make-cert") != "":
		make_cert(); get_tree().quit.call_deferred(); return
	if arg("make-invite") != "":
		make_invite(arg("make-invite"), arg("admin") != ""); get_tree().quit.call_deferred(); return
	if arg("revoke-invite") != "":
		revoke_invite(arg("revoke-invite")); get_tree().quit.call_deferred(); return
	# a friend's PRIVATE zip ships invite.txt (their key) + join.txt (the temple's HOST:PORT) next to the game: use them
	# (in memory, never re-saved). The public build carries neither — no address, no key (Zeke 10-30: public client on
	# GitHub, friends get the two files privately). join.txt ⇒ the game joins on its own at start (world._auto_join).
	var dir := OS.get_executable_path().get_base_dir()
	var inv_path := dir.path_join("invite.txt")
	if FileAccess.file_exists(inv_path):
		var k := FileAccess.get_file_as_string(inv_path).strip_edges().get_slice("\n", 0).strip_edges()
		if k != "": Settings.override.call_deferred("net", "join_code", k)
	var join_path := dir.path_join("join.txt")
	if FileAccess.file_exists(join_path):
		join_file = clean_join(FileAccess.get_file_as_string(join_path))
		if join_file != "":
			Settings.override.call_deferred("net", "address", join_file.rsplit(":", true, 1)[0] if join_file.count(":") == 1 else join_file)
			if join_file.count(":") == 1: Settings.override.call_deferred("net", "port", int(join_file.get_slice(":", 1)))
		else: push_warning("[net] join.txt: not a HOST[:PORT] line — ignored")
	var tun_path := dir.path_join("tunnel.txt")
	if FileAccess.file_exists(tun_path): tunnel_pub = read_tunnel(FileAccess.get_file_as_string(tun_path))

## ---------- THE PRIVATE NETWORK (friends2-1103) ----------
## The installer made this PC's WireGuard keypair and wrote tunnel.txt next to the game ("tunnel=…", "pubkey=<the PUBLIC
## key>"). Until Zeke adds that key on the server (wg_add_pubkey.sh) the tunnel can't handshake, and a connect just times
## out — which must read "waiting for Zeke to approve your key", not a bare "couldn't reach the server". We can't ask
## WireGuard (its pipe is admin-only), so: a key the temple has never let us in with = not approved yet; once welcomed
## through it (Settings net/tunnel_ok) a failure means the temple itself isn't answering.
const CODE_FILE: String = preload("res://scripts/brand.gd").CODE_FILE   ## (lumen-rename-1107) = installer's CODE_FILE
var tunnel_pub := ""

## tunnel.txt → the public key ("" = not one)
static func read_tunnel(t: String) -> String:
	for l in t.split("\n"):
		var kv := l.strip_edges()
		if kv.begins_with("pubkey="):
			var k := kv.substr(7).strip_edges()
			if RegEx.create_from_string("^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$").search(k): return k
	return ""

## what an unreachable server means. pub = this PC's tunnel key ("" = no tunnel), ok_tag = Settings net/tunnel_ok
static func unreachable_text(pub: String, ok_tag: String, reached := false) -> String:
	if pub == "": return "couldn't reach the server"
	if reached: return "the temple answered but the join didn't finish (it timed out) — the private network is fine"
	if ok_tag != tunnel_tag(pub):
		return "waiting for Zeke to approve your key — send Zeke the code in \"%s\" on your desktop (it starts %s…)" % [CODE_FILE, pub.left(6)]
	return "the private network is set up, but the temple isn't answering (it may be offline)"

static func tunnel_tag(pub: String) -> String:
	return pub.sha256_text().left(16)               # (not the key itself: settings.cfg gets copied into bug reports)

func _unreachable() -> String:
	# (updfix-1111) the temple ANSWERED this run (the encrypted connection came up through the tunnel ⇒ the key IS approved), but
	# the join didn't finish — the 8.5 → 11.1 proof showed "waiting for Zeke to approve your key" for an approved key here.
	return unreachable_text(tunnel_pub, str(Settings.get_value("net", "tunnel_ok")), _reached)
var _reached := false                ## client: the temple's DTLS connection came up at least once this run

## join.txt's first line → "host[:port]" ("" if it isn't one: letters, digits, . - only, port 1-65535)
var join_file := ""
static func clean_join(t: String) -> String:
	var l := t.strip_edges().get_slice("\n", 0).strip_edges()
	var rx := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$")
	if rx.search(l) == null: return ""
	if ":" in l and (int(l.get_slice(":", 1)) < 1 or int(l.get_slice(":", 1)) > 65535): return ""
	return l

## (zfight-perf 11-19) a --nettest script that fails to PARSE used to hang the client until the suite's timeout (zfight:
## "Nonexistent function 'run' in base 'Node'", 10 min, reported as a TIMEOUT). Now: say so and quit at once (rc 3).
func _test_node(path: String) -> Node:
	var sc = load(path)
	if sc == null or not (sc is Script) or not (sc as Script).can_instantiate():
		print("[nettest] FAIL test script did not load (parse error?): %s" % path)
		printerr("[nettest] FAIL test script did not load (parse error?): %s" % path)
		get_tree().quit(3); return null                   # (the caller then errors on null.run — harmless: the quit is queued)
	var n := Node.new(); n.set_script(sc); add_child(n)
	return n

## --nettest: headless smoke test for a client. Reports what it sees, toggles the stage, quits.
func _self_test() -> void:
	await get_tree().create_timer(3.0).timeout
	for id in _remotes: print("[nettest] sees %s at %s as %s (body ready %s)" % [_remotes[id].display_name, _remotes[id]._head.global_position, looks.get(id, ["?"])[0], _remotes[id].body != null and _remotes[id].body.ready_ok])
	if arg("nettest").begins_with("bee"):     # the Bee warrior avatar + secondary motion (avatar_fx_test.gd)
		var bt := _test_node("res://scripts/avatar_fx_test.gd")
		await bt.run(self, arg("nettest"))
	if arg("nettest") == "citybig":          # THE BIG CITY (10-29): districts, donut, cranes, train (city_big_test.gd)
		var ct := _test_node("res://scripts/city_big_test.gd")
		await ct.run(self, arg("nettest"))
	if arg("nettest") == "firetemple":       # (f7a-firetemple-1116, list: 7A) THE FIRE MINI TEMPLE in the built world: site clear, walk in, pads, targets (fire_temple_test.gd)
		var ftt := _test_node("res://scripts/fire_temple_test.gd")
		await ftt.run(self, arg("nettest"))
	if arg("nettest") == "templegym":        # (temples8d-1121, DK-8D-3) THE TEMPLE GYMS in the built world: clear, reachable, stocked (temple_gym_test.gd)
		var tgt := _test_node("res://scripts/temple_gym_test.gd")
		await tgt.run(self, arg("nettest"))
	if arg("nettest") == "watertemple":      # (water9-1114) THE WATER MINI TEMPLE in the built world: site clear, walk in, pads (water_temple_test.gd)
		var wtt := _test_node("res://scripts/water_temple_test.gd")
		await wtt.run(self, arg("nettest"))
	if arg("nettest") == "templeroad":       # (tmove9d-1127, DK-127) THE MOVED TEMPLE: spawn in it, site clear, Temple Avenue walked (temple_road_test.gd)
		await _test_node("res://scripts/temple_road_test.gd").run(self, arg("nettest"))
	if arg("nettest") == "solid":            # (solid9-1123, DK-9-S) THE SOLIDITY AUDIT: looks solid ⇔ is solid, no invisible walls (solid_audit.gd)
		var sa := _test_node("res://scripts/solid_audit.gd")
		await sa.run(self, arg("nettest"))
	if arg("nettest") == "holes":            # (holes-1105) THE HOLE AUDIT: a floor collider under everything you can stand on
		var ha := _test_node("res://scripts/hole_audit.gd")
		await ha.run(self, arg("nettest"))
	if arg("nettest") == "textfit":          # (fix5a-1113, DK-135/DK-114) every Label3D in the WHOLE built world: on a board/surface, words fit
		var tf := _test_node("res://scripts/text_audit.gd")
		await tf.run(self, arg("nettest"))
	if arg("nettest") == "earthtemple":      # (earthE6-1114) THE EARTH MINI TEMPLE in the built world: site clear, walk in, pads (earth_temple_test.gd)
		var ett := _test_node("res://scripts/earth_temple_test.gd")
		await ett.run(self, arg("nettest"))
	if arg("nettest") == "statues":          # (statues8d-1121, DK-8D-1) THE TEACHING STATUES in the built world: site clear, floor, gate lane (teaching_statues_test.gd)
		var tst := _test_node("res://scripts/teaching_statues_test.gd")
		await tst.run(self, arg("nettest"))
	if arg("nettest") == "boardfit":         # (kiosktext-1114) every Label3D in the BUILT world: words inside their board's frame (boardfit_test.gd)
		var tft := _test_node("res://scripts/boardfit_test.gd")
		await tft.run(self, arg("nettest"))
	if arg("nettest") == "propsettle":       # (propguard-1112) every dynamic body: spawn clear, not kicked, at rest, tip margin + drop tests
		var pa := _test_node("res://scripts/prop_settle_audit.gd")
		await pa.run(self, arg("nettest"))
	if arg("nettest") == "zfight":           # (flicker3-1113, DK-116) THE Z-FIGHT AUDIT: overlays float, lift cars, moving patterns
		var zf := _test_node("res://scripts/zfight_audit.gd")
		await zf.run(self, arg("nettest"))
	if arg("nettest") == "river":            # (water-1105) THE RIVER: float, swim, dive, walk out, props float/sink (river_test.gd)
		var rt := _test_node("res://scripts/river_test.gd")
		await rt.run(self, arg("nettest"))
	if arg("nettest") == "splashlook":       # (splashlook-1107) the splash LOOK: same stills day/dusk + the 8-at-once cost
		var sl := _test_node("res://scripts/splashlook_test.gd")
		await sl.run(self, arg("nettest"))
	if arg("nettest").begins_with("firepow"):          # (fire-1112, VR-241) the FIRE POWER on the real VR rig (fire_power_test.gd)
		var fpt := _test_node("res://scripts/fire_power_test.gd")
		await fpt.run(self, arg("nettest"))
	if arg("nettest") in ["mp7a_srv", "mp7a_cli"]:   # (mt7a-mpsuites-1116, list: 7A) the 3 owed 7A MP suites' driver: rock lift / web on a car / desktop potion — server AND clients (mp7a_test.gd; test-only, no RPC)
		var m7 := _test_node("res://scripts/mp7a_test.gd")
		await m7.run(self, arg("nettest"))
	if arg("nettest") == "deskgunmp":   # (deskguns8f-1123, 8F D4) a DESKTOP player fires + reloads EVERY armory gun online from real keys (desk_gun_test.gd)
		var dgt := _test_node("res://scripts/desk_gun_test.gd")
		await dgt.run(self)
	if arg("nettest") in ["deskearthmp", "deskpitch"]:   # (deskearth8f-1122, 8F) DESKTOP earth + fire counters online from real keys (desk_earth_test.gd)
		var det := _test_node("res://scripts/desk_earth_test.gd")
		await det.run(self, arg("nettest"))
	if arg("nettest") in ["earthpow", "earthmp", "earthmp_watch", "earth2mp", "earth3mp", "earth3mp_watch", "earth4mp", "earth4mp_watch", "earth5mp", "earth5mp_watch"]:     # (earthE1-1114; earth2mp = E2, earthE2-1114; earth3mp* = E3, earthE3-1114) EARTH E1 offline on the real VR rig + online: casts re-checked by the server, rocks drawn by all (earth_power_test.gd)
		var ept := _test_node("res://scripts/earth_power_test.gd")
		await ept.run(self, arg("nettest"))
	if arg("nettest").begins_with("waterpow"):         # (6C water W1) the WATER POWER on the real VR rig + its mp halves (water_power_test.gd)
		var wpt := _test_node("res://scripts/water_power_test.gd")
		await wpt.run(self, arg("nettest"))
	if arg("nettest").begins_with("powersfw"):   # (powersfw-1110) the POWERS FRAMEWORK: registry, menus, charge/cast, server checks
		var pft := _test_node("res://scripts/powers_fw_test.gd")
		await pft.run(self, arg("nettest"))
	if arg("nettest").begins_with("web"):     # POWERS: web slinging + the city (power_test.gd)
		var wt := _test_node("res://scripts/power_test.gd")
		await wt.run(self, arg("nettest"))
	if arg("nettest") == "moto":             # (moto9-1123) the motorcycles: parked, mount, ride, lean, brake, off, no tunnelling (moto_test.gd)
		var mt := _test_node("res://scripts/moto_test.gd")
		await mt.run(self, arg("nettest"))
	if arg("nettest").begins_with("veh"):     # (vehicles-1105) the body vs heavy cars, riding flying cars, street-car tiers
		var vt := _test_node("res://scripts/vehicles_test.gd")
		await vt.run(self, arg("nettest"))
	if arg("nettest") == "soak":             # (7A perf, p7a-perf-1115) THE SESSION SOAK: SOAK_MIN min of skate/puddles/ice/fire/breaks/cases, no climb (soak_test.gd)
		var sk := _test_node("res://scripts/soak_test.gd")
		await sk.run(self, arg("nettest"))
	if arg("nettest") == "comm":             # (10-30) Iris's in-ear comm: levels at a list of spots (comm_test.gd, mp/comm.py)
		var ctn := _test_node("res://scripts/comm_test.gd")
		await ctn.run(self)
	if arg("nettest") == "listen":
		if arg("at") != "":
			var a := arg("at").split(","); world.player.global_position = Vector3(float(a[0]), float(a[1]), float(a[2]))   # tp-guard: test (--nettest)
			world.player._yaw = float(arg("yaw")) if arg("yaw") != "" else 0.0; world.player._apply_look()
		for id in _remotes:
			if arg("block") != "" and str(names.get(id, "")) == arg("block"): set_blocked(id, true)
			if arg("mute") != "" and str(names.get(id, "")) == arg("mute"): set_muted(id, true)
			if arg("vol") != "" and str(names.get(id, "")) == arg("vol").get_slice(":", 0): set_volume(id, float(arg("vol").get_slice(":", 1)))
		var vb := AudioServer.get_bus_index(arg("bus") if arg("bus") != "" else "Voice")
		var cap := AudioEffectCapture.new(); cap.buffer_length = 3.0; AudioServer.add_bus_effect(vb, cap)
		await get_tree().create_timer(2.5).timeout
		var fr := cap.get_buffer(cap.get_frames_available())
		var peak := 0.0; var zc := 0; var prev := 0.0
		var rl := 0.0; var rr := 0.0
		for f in fr: rl += f.x * f.x; rr += f.y * f.y
		print("[nettest] VOICE RMS left %.4f right %.4f" % [sqrt(rl / max(fr.size(), 1)), sqrt(rr / max(fr.size(), 1))])
		var shw = get_tree().get_first_node_in_group("stage_show")
		if shw: print("[nettest] SHOW ", shw.state())
		for f in fr:
			peak = max(peak, abs(f.x))
			if (f.x > 0.0) != (prev > 0.0): zc += 1
			prev = f.x
		var secs := fr.size() / AudioServer.get_mix_rate()
		print("[nettest] VOICE BUS: %.2fs captured, peak %.3f, ~%.0f Hz" % [secs, peak, (zc / 2.0) / max(secs, 0.001)])
		for i in 30:
			await get_tree().create_timer(0.1).timeout
			for id in _remotes:
				var pb = _remotes[id]._speaker.audio_stream_playback_opus if _remotes[id]._speaker else null
				if pb and pb.queue_length_frames() > 0:
					print("[nettest] HEARD %s: %d frames queued, peak %.2f" % [_remotes[id].display_name, pb.queue_length_frames(), pb.get_chunk_max()])
					break
	if arg("nettest") == "shared":         # wait for someone's streamed avatar to land + build
		var found := false
		for i in 300:
			await get_tree().create_timer(0.1).timeout
			for id in _remotes:
				var b = _remotes[id].body
				if b and AvatarShare.is_shared(b.avatar_id) and b.ready_ok:
					print("[nettest] SHARED avatar of %s built after %.1fs (look %s…)" % [_remotes[id].display_name, i / 10.0, b.avatar_id.left(14)])
					found = true
			if found: break
		for id in _remotes: print("[nettest] final look of %s: %s body=%s" % [_remotes[id].display_name, looks.get(id, ["?"])[0].left(14), _remotes[id].body.avatar_id.left(14) if _remotes[id].body else "none"])
	if arg("nettest") == "build":          # make, recolour, glue, fix, draw — then report
		var at := Transform3D(Basis(), TempleSite.AT + Vector3(3, 1.2, 4))
		Build.spawn("plank", at); Build.spawn("beam", at.translated(Vector3(0.2, -0.3, 0)))
		await get_tree().create_timer(1.0).timeout
		var ids := Build.pieces.keys(); ids.sort()
		print("[nettest] BUILD made %s" % [ids])
		if ids.size() >= 2:
			Build.op("edit", {"id": ids[0], "c": "#2e9bd6", "m": "metal"})
			await get_tree().create_timer(0.5).timeout
			Build.op("glue", {"a": ids[0], "b": ids[1]})
			await get_tree().create_timer(0.5).timeout
			Build.op("edit", {"id": ids[0], "fixed": true})
		Build.pen_down()
		for i in 40: Build.pen_move(Vector3(2 + i * 0.02, 1.5 + sin(i * 0.3) * 0.1, 4)); await get_tree().process_frame
		Build.pen_up()
		await get_tree().create_timer(1.0).timeout
	if arg("nettest") == "buildwatch":
		await get_tree().create_timer(float(arg("nettest-time")) if arg("nettest-time") != "" else 3.0).timeout
	if arg("nettest") in ["build", "buildwatch"]:
		for id in Build.pieces:
			var sp: Dictionary = Build.pieces[id]; var n = Build._nodes.get(id)
			print("[nettest] BUILD piece %s parts=%d fixed=%s colour=%s mat=%s kg=%.2f node=%s at %s" % [id, sp.parts.size(), sp.fixed, sp.parts[0].c, sp.parts[0].m, n.mass if n else -1.0, n != null, n.global_position if n else Vector3.ZERO])
		for sid in Build.strokes: print("[nettest] BUILD stroke %s by %s pts=%d" % [sid.left(20), Build.strokes[sid].by, Build.strokes[sid].pts.size()])
	if arg("nettest") == "strength":       # my lift capacity, the scale, a crate vs the boulder
		var pl = world.player
		print("[nettest] STRENGTH body %.1f kg factor %.2f one-hand %.1f kg two-hand %.1f kg" % [Strength.body_kg(pl), Strength.factor(pl), Strength.capacity(pl, 1), Strength.capacity(pl, 2)])
		var sc = world.get_node("PhysicsPlayground").find_child("*", false, false)
		for c in world.get_node("PhysicsPlayground").get_children():
			if c.has_method("total_kg"): sc = c
		pl.global_position = sc.global_position + Vector3(0, 0.15, 0)   # tp-guard: test (--nettest)
		await get_tree().create_timer(1.5).timeout
		print("[nettest] STRENGTH scale reads %.1f kg with me on it (feet y %.2f)" % [sc.total_kg(), pl.global_position.y])
		pl.global_position = sc.global_position + Vector3(0, 0.1, 2.5)   # tp-guard: test (--nettest)
		for pid in ["pp_crate_0", "pp_boulder"]:
			var p = Props._props[pid]
			pl.global_position = p.global_position + Vector3(0, 0.2, 1.2); pl._yaw = 0.0; pl._pitch = -0.3; pl._apply_look()   # tp-guard: test (--nettest)
			await get_tree().create_timer(0.3).timeout
			pl._held = p; pl._heavy_told = false; p.desktop_held = true; p.freeze = false; Props.local_grabbed(p)
			var y0: float = p.global_position.y
			await get_tree().create_timer(2.0).timeout
			var target: Vector3 = pl._cam.global_position - pl._cam.global_transform.basis.z * pl.HOLD_DIST
			print("[nettest] STRENGTH held %s (%.1f kg): rose %.2f m, %.2f m from where my hands want it" % [pid, p.mass, p.global_position.y - y0, p.global_position.distance_to(target)])
			pl.desktop_release(false)
			await get_tree().create_timer(0.5).timeout
	if arg("nettest") == "sit":            # make a box seat, look at it, sit, report the pose
		var pl = world.player
		Build.spawn("box", Transform3D(Basis(), TempleSite.AT + Vector3(3, 0.2, 4)))
		await get_tree().create_timer(0.6).timeout
		var bid: String = Build.pieces.keys().back()
		Build.op("edit", {"id": bid, "fixed": true, "scale": Vector3(1.6, 1.4, 1.6)})
		await get_tree().create_timer(1.5).timeout
		var seat_top: float = Build._nodes[bid].global_position.y + 0.21
		pl.global_position = TempleSite.AT + Vector3(3, 0.0, 5.0); pl._yaw = 0.0; pl._pitch = -0.95; pl._apply_look()   # tp-guard: test (--nettest)
		await get_tree().create_timer(0.6).timeout
		pl.toggle_sit()
		await get_tree().create_timer(1.5).timeout
		var hips_y := -1.0
		if pl.own_body and pl.own_body.ready_ok: hips_y = (pl.own_body.skel.global_transform * pl.own_body.skel.get_bone_global_pose(pl.own_body._bone["Hips"])).origin.y
		print("[nettest] SIT sitting=%s seat_top~%.2f eye_y %.2f hips_y %.2f yaw %.2f" % [pl._sit != null, seat_top, pl._cam.global_position.y, hips_y, pl._yaw])
		await get_tree().create_timer(3.0).timeout
		pl.toggle_sit()
		print("[nettest] SIT stood up at %s" % pl.global_position)
	if arg("nettest") == "sitwatch":
		for i in 80:
			await get_tree().create_timer(0.1).timeout
			for id in _remotes:
				var b = _remotes[id].body
				if b and b.seat != null and b.ready_ok:
					var hy: float = (b.skel.global_transform * b.skel.get_bone_global_pose(b._bone["Hips"])).origin.y
					print("[nettest] SIT I see %s sitting, their hips at y %.2f, seat y %.2f" % [_remotes[id].display_name, hy, b.seat.origin.y]); return
			if i >= 999: break
	if arg("nettest") == "propfit":        # (10-29) every prop: visible shape vs collision shape
		await get_tree().create_timer(4.0).timeout
		if world and world.has_method("until_fully_built"): await world.until_fully_built(120.0)   # (q7a-props-1115) EVERY prop, the city's too
		var rows: Array = load("res://scripts/prop_audit.gd").audit()
		var bad := rows.filter(func(r): return r.misfit)
		for r in bad: print("[propfit] MISFIT %s (%s %s) centre %.3f m size ×(%.2f, %.2f, %.2f)" % [r.id, r.kind, r.model.get_file(), r.centre_m, r.ratio.x, r.ratio.y, r.ratio.z])
		print("[propfit] %s F1 every prop's visible shape = its collision shape — %d checked, %d misfits" % ["PASS" if bad.is_empty() else "FAIL", rows.size(), bad.size()])
		var sh: Array = load("res://scripts/prop_audit.gd").audit_shards()
		var sbad := sh.filter(func(r): return r.bad)
		for r in sbad: print("[propfit] SHARDBOX %s (%s) %.2f× its collider" % [r.id, r.model.get_file(), r.ratio])
		print("[propfit] %s F2 a breakable's shard box never exceeds its collider (no giant shards) — %d breakables, %d too big" % ["PASS" if sbad.is_empty() else "FAIL", sh.size(), sbad.size()])
		# (q7a-props-1115, list: 7A — Zeke 11-15 #7 the fan lever moved with his hand 15–18 cm away) PER-SHAPE overshoot, world metres
		var PA = load("res://scripts/prop_audit.gd")
		var ov: Array = PA.audit_overshoot()
		ov.sort_custom(func(x, y): return x.over_m > y.over_m)
		for r in ov:
			print("[propfit] ROW %s\t%s\t%s\tover %.1f cm\tshapes %d pieces %d\t%s%s" % [r.id, r.kind, r.path, r.over_m * 100.0, r.shapes, r.pieces, r.shape, "\tMISSING" if r.missing else ""])
		var obad := ov.filter(func(r): return r.over_m > PA.OVERSHOOT_M)
		var miss := ov.filter(func(r): return r.missing)
		for r in obad: print("[propfit] OVERSHOOT %s (%s) %s pokes %.1f cm past its mesh — %s" % [r.id, r.kind, r.shape, r.over_m * 100.0, r.path])
		for r in miss: print("[propfit] NOCOLLIDER %s (%s) has a visible mesh and no enabled collider — %s" % [r.id, r.kind, r.path])
		print("[propfit] %s F3 no prop/lever/button collider pokes > %.0f cm past its visible mesh (per shape, world metres) — %d bodies, %d over" % ["PASS" if obad.is_empty() else "FAIL", PA.OVERSHOOT_M * 100.0, ov.size(), obad.size()])
		print("[propfit] %s F4 every prop/lever/button with a visible mesh has a collider — %d missing" % ["PASS" if miss.is_empty() else "FAIL", miss.size()])
		# (q7a-props-1115) F5: the hinged-grab gate (prop.gd JOINT_GRAB_R) reads the `jointed` flag — a prop on a Joint3D without it
		# would be taken from the full 12 cm palm sphere and swing to the hand (the fan lever, Zeke 11-15 #7)
		var unflag := ov.filter(func(r): return r.get("on_joint", false) and not r.get("flag", false))
		for r in unflag: print("[propfit] UNFLAGGED %s is on a Joint3D but not jointed=true — %s" % [r.id, r.path])
		print("[propfit] %s F5 every prop on a Joint3D is flagged jointed (the hinged-grab gate sees it) — %d unflagged" % ["PASS" if unflag.is_empty() else "FAIL", unflag.size()])
		for g in PA.grip_reaches(): print("[propfit] info grip %s reach %.2f m, reach sphere up to %.1f cm past the mesh" % [g.id, g.reach, g.past_mesh_m * 100.0])
		get_tree().quit(); return
	if arg("nettest") == "climb":          # walk to the wall, climb to the top
		var pl = world.player; var pg = world.get_node("PhysicsPlayground")
		var wall: Vector3 = pg.to_global(Vector3(-0.5, 0, -4.2) + Vector3(0, 0, 1.0))
		var face: Vector3 = pg.to_global(Vector3(-0.5, 0, -4.2)) - wall
		pl.global_position = wall; pl._yaw = atan2(-face.x, -face.z); pl._apply_look()   # tp-guard: test (--nettest)
		await get_tree().create_timer(1.0).timeout
		Input.action_press("ui_accept")
		var ev := InputEventKey.new(); ev.keycode = KEY_W; ev.physical_keycode = KEY_W; ev.pressed = true; Input.parse_input_event(ev)
		var top := 0.0
		var ledge_t := 0.0
		for i in 120:
			await get_tree().create_timer(0.1).timeout
			top = max(top, pl.global_position.y)
			if pl.global_position.y > 4.4 and pl.is_on_floor():
				ledge_t += 0.1
				if ledge_t > 0.3: break
		print("[nettest] CLIMB standing on the ledge: %s (y %.2f)" % [ledge_t > 0.3, pl.global_position.y])
		var ev2 := InputEventKey.new(); ev2.keycode = KEY_W; ev2.physical_keycode = KEY_W; ev2.pressed = false; Input.parse_input_event(ev2)
		await get_tree().create_timer(1.0).timeout
		print("[nettest] CLIMB highest feet y %.2f, now at y %.2f (wall top 4.5), climbing=%s" % [top, pl.global_position.y, pl._climbing])
	if arg("nettest") == "face":           # mouth follows talk level; eyes blink
		for aid in ["kyle", "base_male", "seed_san", "anna"]:
			var ra = _ensure_remote(990 + ["kyle", "base_male", "seed_san", "anna"].find(aid), aid); ra.set_look(aid, 1.74)
			ra.set_process(false)
			await get_tree().create_timer(0.5).timeout
			var b = ra.body
			if b == null or not b.ready_ok: print("[nettest] FACE %s: no body" % aid); continue
			b.talk_level = 0.3
			await get_tree().create_timer(0.4).timeout
			var mv := -1.0
			if not b._mouth.is_empty(): mv = b._mouth[0][0].get_blend_shape_value(b._mouth[0][1])
			var blinks := 0; var prev := 0.0
			for i in 350:
				await get_tree().create_timer(0.02).timeout
				if not b._blink.is_empty():
					var v: float = b._blink[0][0].get_blend_shape_value(b._blink[0][1])
					if v > 0.5 and prev <= 0.5: blinks += 1
					prev = v
			print("[nettest] FACE %s: mouth shapes %d (open %.2f at talk 0.3), blink shapes %d, blinks seen %d" % [aid, b._mouth.size(), mv, b._blink.size(), blinks])
	if arg("nettest") == "mover":          # walk a smooth sine for the watcher
		var pl = world.player; var t0 := Time.get_ticks_msec() / 1000.0
		while Time.get_ticks_msec() / 1000.0 - t0 < 20.0:
			await get_tree().physics_frame
			var t := Time.get_ticks_msec() / 1000.0 - t0
			pl.global_position = TempleSite.AT + Vector3(3.0 + 1.5 * sin(t * 1.3), 0.0, 6.0)   # tp-guard: test (--nettest)
	if arg("nettest") == "watchmove":      # how smooth does that look from here? (residual from the best-fit sine)
		await get_tree().create_timer(4.5).timeout      # past the walker's jump onto its path
		var id: int = _remotes.keys()[0] if not _remotes.is_empty() else -1
		if id >= 0:
			var xs := []; var ts := []; var dbg := []
			var t0 := Time.get_ticks_usec()
			while Time.get_ticks_usec() - t0 < 4000000:
				await get_tree().process_frame
				xs.append(_remotes[id]._head.global_position.x); ts.append((Time.get_ticks_usec() - t0) / 1e6)
				var ra = _remotes[id]
				dbg.append([ts.back(), xs.back(), ra._play_t, ra._buf.back()[0] if not ra._buf.is_empty() else -1.0, ra._buf.size()])
			# least squares x = c + s·sin(wt) + k·cos(wt), w = 1.3
			var M := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]; var Y := [0.0, 0.0, 0.0]
			for i in xs.size():
				var f := [1.0, sin(1.3 * ts[i]), cos(1.3 * ts[i])]
				for r in 3:
					Y[r] += f[r] * xs[i]
					for c in 3: M[r][c] += f[r] * f[c]
			var B := Basis(Vector3(M[0][0], M[1][0], M[2][0]), Vector3(M[0][1], M[1][1], M[2][1]), Vector3(M[0][2], M[1][2], M[2][2]))
			var coef: Vector3 = B.inverse() * Vector3(Y[0], Y[1], Y[2])
			var res := 0.0; var step := 0.0
			for i in xs.size():
				var fit: float = coef.x + coef.y * sin(1.3 * ts[i]) + coef.z * cos(1.3 * ts[i])
				res += pow(xs[i] - fit, 2)
			var smp: Array = _remotes[id].samples
			var gaps := []
			for i in range(1, min(smp.size(), 40)): gaps.append(snappedf((smp[i][0] - smp[i - 1][0]) * 1000.0, 1.0))
			print("[nettest] MOVE sender-time gaps (ms): %s" % [gaps])
			var rg := []
			for i in range(1, min(smp.size(), 40)): rg.append(snappedf((smp[i][2] - smp[i - 1][2]) * 1000.0, 1.0))
			print("[nettest] MOVE arrival gaps (ms): %s" % [rg])
			var fdbg := FileAccess.open("/tmp/move_dbg.json", FileAccess.WRITE); fdbg.store_string(JSON.stringify(dbg)); fdbg.close()
			print("[nettest] MOVE %d frames, amplitude %.2f m (true 1.50), residual from a smooth sine %.1f mm RMS" % [xs.size(), Vector2(coef.y, coef.z).length(), sqrt(res / xs.size()) * 1000.0])
	if arg("nettest") == "fingers":        # open vs closed hand: fingertips should come in toward the palm (below it)
		for aid in ["kyle", "base_male", "seed_san"]:
			var ra = _ensure_remote(980 + ["kyle", "base_male", "seed_san"].find(aid), aid); ra.set_look(aid, 1.74)
			ra.set_process(false)
			await get_tree().create_timer(0.5).timeout
			var b = ra.body
			if b == null or not b.ready_ok: continue
			var res := []
			for cv in [0.0, 1.0]:
				b.curl = Vector4(cv, cv, cv, cv)
				await get_tree().create_timer(0.2).timeout
				var g: Transform3D = b.skel.global_transform
				var hand: Transform3D = g * b.skel.get_bone_global_pose(b.skel.find_bone("RightHand"))
				var tip: Vector3 = (g * b.skel.get_bone_global_pose(b.skel.find_bone("RightMiddleDistal"))).origin
				var palm_down: Vector3 = (g.basis * b.skel.get_bone_global_rest(b.skel.find_bone("RightHand")).basis.orthonormalized().inverse().inverse() * Vector3.DOWN)
				res.append([snappedf(tip.distance_to(hand.origin), 0.001)])
			print("[nettest] FINGERS %s: fingers %d bones, tip→wrist open %.3f m, closed %.3f m" % [aid, b._fingers.size(), res[0][0], res[1][0]])
	if arg("nettest") == "load":           # a player wandering about (load test)
		var pl = world.player; var rng := RandomNumberGenerator.new(); rng.randomize()
		var t0 := Time.get_ticks_msec() / 1000.0; var tgt: Vector3 = pl.global_position
		var host = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).host
		host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA); host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		var dur := float(arg("nettest-time")) if arg("nettest-time") != "" else 30.0
		while Time.get_ticks_msec() / 1000.0 - t0 < dur:
			await get_tree().physics_frame
			if pl.global_position.distance_to(tgt) < 0.5: tgt = TempleSite.AT + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-6, 16))
			var d: Vector3 = (tgt - pl.global_position); d.y = 0
			pl.global_position += d.normalized() * 3.0 / 90.0   # tp-guard: test (--nettest)
			pl._yaw = atan2(-d.x, -d.z); pl._apply_look()
		var secs: float = Time.get_ticks_msec() / 1000.0 - t0
		print("[nettest] LOAD client down %.1f KB/s up %.1f KB/s, sees %d players" % [host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) / 1024.0 / secs, host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / 1024.0 / secs, _remotes.size()])
	if arg("nettest") == "toggle": do_action("stage_on")
	if arg("nettest") == "grab":           # carry the first cup 1.5 m to the side, drop it
		var cup = Props._props["p0"]
		print("[nettest] grabbing p0 at %s (owner %d)" % [cup.global_position, cup.owner_peer])
		cup.desktop_held = true; cup.freeze = false; Props.local_grabbed(cup)
		var from: Vector3 = cup.global_position
		for i in 60:
			await get_tree().physics_frame
			cup.global_position = from.lerp(from + Vector3(1.5, 0.3, 0), i / 59.0)
			cup.linear_velocity = Vector3.ZERO
		print("[nettest] carried p0 to %s (owner %d, me %d)" % [cup.global_position, cup.owner_peer, multiplayer.get_unique_id()])
		cup.desktop_held = false; Props.local_dropped(cup)
	if arg("nettest") == "twohands":        # desktop: E-grab one thing, T-grab another, carry both
		var pl = world.player
		var aim := func(at: Vector3):
			var to: Vector3 = at - pl._cam.global_position
			pl._yaw = atan2(-to.x, -to.z); pl._pitch = atan2(to.y, Vector2(to.x, to.z).length()); pl._apply_look()
		pl.global_position = world.TABLE_POS + Vector3(-0.3, 0, -1.0)   # tp-guard: test (--nettest)
		await get_tree().create_timer(0.5).timeout
		aim.call(Props._props["p0"].global_position); await get_tree().physics_frame
		print("[nettest] E grab:", pl._grab_looked_at(), " right=", pl._held.prop_id if pl._held else "-")
		aim.call(Props._props["p4"].global_position); await get_tree().physics_frame
		if arg("onlye") == "": pl._grab_left()
		print("[nettest] T grab: left=", pl._held_l.prop_id if pl._held_l else "-")
		aim.call(pl._cam.global_position + Vector3(0, 0, -5))
		for k in 10:
			await get_tree().create_timer(0.15).timeout
			print("[nettest] t%d right=%s left=%s cam=%s p0=%s p4=%s" % [k, pl._held != null, pl._held_l != null, pl._cam.global_position, Props._props["p0"].global_position, Props._props["p4"].global_position])
		var c: Vector3 = pl._cam.global_position
		print("[nettest] TWOHANDS right %s %.2f m from eye, left %s %.2f m" % [pl._held.prop_id if pl._held else "-", pl._held.global_position.distance_to(c) if pl._held else -1.0, pl._held_l.prop_id if pl._held_l else "-", pl._held_l.global_position.distance_to(c) if pl._held_l else -1.0])
	if arg("nettest") == "drop":
		do_action("drop_test")
		print("[nettest] asked server for drop_test")
	if arg("nettest") == "watch":
		var cup = Props._props[arg("watch-id") if arg("watch-id") != "" else "p0"]
		var seen: Vector3 = cup.global_position
		for i in 60:
			await get_tree().create_timer(0.1).timeout
			if cup.global_position.distance_to(seen) > 0.2:
				print("[nettest] SAW p0 move to %s (owner %d)" % [cup.global_position, cup.owner_peer]); seen = cup.global_position
	if arg("nettest") == "sec":            # (10-30 security batch, mp/secmp.py) who the server says I am + avatar-share announces
		for i in 50:
			if _accepted or _refused or status.contains("in use"): break
			await get_tree().create_timer(0.2).timeout
		print("[sectest] me=%s admin=%s status=%s roster=%s" % [str(names.get(multiplayer.get_unique_id(), "")), is_admin, status, names.values()])
		for i in int(arg("avspam")):         # a modded client announcing a new "shared avatar" over and over (audit M1)
			var h := ("avspam-%d-%d" % [i, Time.get_ticks_usec()]).sha256_text()
			update_look.rpc_id(1, "u:%s:base_male" % h, 1.74, 1.0)
			await get_tree().create_timer(0.3).timeout
	if arg("nettest") == "kick":
		for id in names.keys():
			if id != multiplayer.get_unique_id(): print("[nettest] admin=%s kicking %s" % [is_admin, names[id]]); kick_player(id); break
	var extra := float(arg("nettest-time")) if arg("nettest-time") != "" else 0.0
	if extra > 0.0: await get_tree().create_timer(extra).timeout
	await get_tree().create_timer(2.0).timeout
	print("[nettest] stage_on=%s names=%s remotes=%d" % [stage_on, names.values(), _remotes.size()])
	get_tree().quit()

## (integ3-1106) shutdown: the static teleport/lift registries hold lambdas + a node bound to the world's nodes — clear them
## while the scripts still exist (Teleport.reset). Net is an autoload: it leaves the tree only when the game quits.
func _exit_tree() -> void:
	Teleport.reset(); LiftRide.reset()

## ---------- CLI ----------
static func arg(name_: String) -> String:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a == "--" + name_: return "1"
		if a.begins_with("--" + name_ + "="): return a.split("=", true, 1)[1]
	return ""

## ---------- server ----------
func start_server(port := DEFAULT_PORT) -> int:
	proto_hash()                    # (netsafe-1106) logged once at start: "[net] protocol hash …"
	if _cfg.load(SERVER_CFG) != OK or not _cfg.has_section_key("access", "join_code"):
		_cfg.set_value("access", "join_code", _new_code())
		_cfg.set_value("access", "allowed_names", PackedStringArray())
		_cfg.save(SERVER_CFG)
	if not _cfg.has_section_key("access", "admin_code"):
		_cfg.set_value("access", "admin_code", _new_code() + _new_code())
		_cfg.save(SERVER_CFG)
	_join_code = str(_cfg.get_value("access", "join_code"))
	_admin_code = str(_cfg.get_value("access", "admin_code"))
	# (coopon-1106) the SERVER's co-op grab switch — written out once so it's there to flip (restart the server after)
	if not _cfg.has_section_key("game", "coop_grab"):
		_cfg.set_value("game", "coop_grab", true); _cfg.save(SERVER_CFG)
	Props.set_coop(_cfg_bool("game", "coop_grab", true), "server.cfg")
	print("[net] co-op grab: %s (%s)" % ["ON" if Props.coop else "OFF", "IRIS_COOP_GRAB override" if Props.coop_source == "env" else "server.cfg [game] coop_grab"])
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, ENET_SLOTS)
	if err != OK:
		_set_status("server failed to start on port %d (error %d)" % [port, err]); return err
	var key := CryptoKey.new()
	if key.load(KEY_PATH) != OK or not ResourceLoader.exists(CERT_PATH):
		_set_status("REFUSING to start: no TLS key at %s or cert at %s (run --make-cert)" % [ProjectSettings.globalize_path(KEY_PATH), CERT_PATH])
		peer.close(); return ERR_UNAUTHORIZED
	var cert: X509Certificate = load(CERT_PATH)
	err = peer.host.dtls_server_setup(TLSOptions.server(key, cert))
	if err != OK:
		_set_status("DTLS setup failed (%d)" % err); peer.close(); return err
	multiplayer.multiplayer_peer = peer
	is_server = true                # (updater-1107: before the lock-down — it picks the server's auth-timeout mode)
	_lock_down_multiplayer()
	_start_update_serve()
	if arg("loadstats") != "": _loadstats.call_deferred()
	_watch_cfg.call_deferred()
	_wreset_capture_soon()
	_set_status("server up on UDP %d — join code %s — config %s" % [port, _join_code, ProjectSettings.globalize_path(SERVER_CFG)])
	return OK

## SceneMultiplayer hardening (both ends): never decode Objects from the wire (that's how a
## crafted packet would instantiate arbitrary classes), and no client-to-client relay — every
## message goes through the server's checks.
## --loadstats: every 5 s print the server's network + frame cost (load testing)
func _loadstats() -> void:
	var host = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).host
	while true:
		await get_tree().create_timer(5.0).timeout
		var rx: float = host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) / 1024.0 / 5.0
		var tx: float = host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / 1024.0 / 5.0
		print("[load] players %d  in %.1f KB/s  out %.1f KB/s  process %.2f ms  physics %.2f ms  bodies %d" % [names.size(), rx, tx,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)])

func _lock_down_multiplayer() -> void:
	var sm := multiplayer as SceneMultiplayer
	if sm:
		sm.allow_object_decoding = false
		sm.server_relay = false
		# (--nettest=noauth: a CLIENT that skips the auth step — the hostile/old client of mp/authgate.py)
		sm.auth_callback = _on_auth if not (arg("nettest") == "noauth" and not is_server) else Callable()   # (audit M2) the hello is the auth step: no RPC before it's accepted
		# (updater-1107) the SERVER enforces AUTH_TIMEOUT_S itself (_drop_stale_pending): the updater lane lives in the auth
		# step for minutes, the engine's timeout is one number for every peer. Clients keep the engine's timeout.
		sm.auth_timeout = 0.0 if is_server else AUTH_TIMEOUT_S
		if not sm.peer_authenticating.is_connected(_on_peer_authenticating):
			sm.peer_authenticating.connect(_on_peer_authenticating)
			sm.peer_authentication_failed.connect(_on_peer_auth_failed)

## Token bucket per peer per message kind. Returns false (and counts a strike) when flooding;
## 3 strikes inside a session = kicked.
## RATE LIMITING (Zeke 10-23: "if you do something for too long you get kicked — fix that entirely"). The way games do
## it: a token bucket per kind of message SMOOTHS traffic — anything over budget is quietly DROPPED (the next update
## replaces it anyway), it never counts against the player. Only a real FLOOD — over 5× a kind's budget, sustained for
## FLOOD_SECS straight seconds — disconnects (a cheat / broken client sending thousands of packets). Nothing a person
## can do in-game comes anywhere near that, however long they do it.
const FLOOD_X := 5.0
const FLOOD_SECS := 6
var _flood := {}            # id -> {kind: [second, count, flood_seconds]}
func _rate_ok(id: int, kind: String) -> bool:
	var spec: Array = RATES[kind]
	var now := Time.get_ticks_msec() / 1000.0
	# flood detector: messages per whole second, compared to FLOOD_X × the budget
	var fd: Dictionary = _flood.get_or_add(id, {})
	var f: Array = fd.get(kind, [int(now), 0, 0])
	if int(now) != f[0]:
		f[2] = (f[2] + 1) if f[1] > spec[0] * FLOOD_X else 0
		f[0] = int(now); f[1] = 0
		if f[2] >= FLOOD_SECS:
			print("[net] SECURITY kick %d: flooding %s (%d+ s over %dx budget)" % [id, kind, FLOOD_SECS, int(FLOOD_X)])
			fd.erase(kind)
			rejected.rpc_id(id, "flooding"); _drop_later(id)
			return false
	f[1] += 1; fd[kind] = f
	# the smoother: over budget ⇒ drop this one, no penalty
	var b: Dictionary = _buckets.get_or_add(id, {})
	var st: Array = b.get(kind, [spec[1], now])
	var tokens: float = min(spec[1], st[0] + (now - st[1]) * spec[0])
	if tokens < 1.0:
		b[kind] = [tokens, now]
		return false
	b[kind] = [tokens - 1.0, now]
	return true

static func _xf_ok(t: Transform3D) -> bool:
	return t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite() \
		and t.origin.length() < PosePack.MAX_RANGE and abs(t.basis.determinant()) > 0.01

## --make-cert: create the server key (user://, server-only) + the public cert (res://net/).
func make_cert() -> void:
	var c := Crypto.new()
	var key := c.generate_rsa(2048)
	var cert := c.generate_self_signed_certificate(key, "CN=%s,O=Iris,C=US" % TLS_NAME, "20261022000000", "20361022000000")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://net"))
	key.save(KEY_PATH); cert.save(CERT_PATH)
	print("[net] cert -> %s ; PRIVATE key -> %s (server only, never ship)" % [ProjectSettings.globalize_path(CERT_PATH), ProjectSettings.globalize_path(KEY_PATH)])

## --make-invite=NAME [--admin]: a personal, revocable key bound to NAME. Identity comes from the
## invite (a guest can't claim to be someone else). Writes invite.txt (owner-only) for their zip; prints only the
## path + the key's first 4 characters (audit M3: full keys never go to stdout ⇒ never into logs/transcripts).
const INVITE_NAME_RE := "^[A-Za-z0-9 _-]{1,24}$"     ## (audit L3) names go into a root ssh command + a file path
static func valid_invite_name(name_: String) -> bool:
	var re := RegEx.new(); re.compile(INVITE_NAME_RE.replace("$", "\\z"))   # (\z: PCRE's $ also matches before a final newline)
	return re.search(name_) != null and name_.strip_edges() != ""

func make_invite(name_: String, admin: bool) -> String:
	if not valid_invite_name(name_):
		print("[net] REFUSED invite name %s: must match %s" % [JSON.stringify(name_.left(40)), INVITE_NAME_RE]); return ""
	name_ = name_.strip_edges()
	_cfg.load(SERVER_CFG)
	var key := _new_code() + "-" + _new_code() + "-" + _new_code()
	_cfg.set_value("invites", key, {"name": name_, "admin": admin, "revoked": false, "made": Time.get_datetime_string_from_system()})
	_cfg.save(SERVER_CFG)
	var out := ProjectSettings.globalize_path("user://invites/%s/invite.txt" % name_.to_lower().replace(" ", "_"))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	FileAccess.set_unix_permissions(out.get_base_dir(), FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER)
	var f := FileAccess.open(out, FileAccess.WRITE); f.store_line(key); f.close()
	FileAccess.set_unix_permissions(out, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
	print("[net] invite for %s%s: key %s… -> %s" % [name_, " (host)" if admin else "", key.left(4), out])
	return key

## --revoke-invite=NAME (audit M3): every invite of NAME → revoked=true in server.cfg. The RUNNING server watches
## server.cfg (_watch_cfg) and drops a live session on a revoked key within ~1 s. Writing server.cfg needs the
## server's own account (vrtemple / root on the CT) — that is the admin-only path.
func revoke_invite(name_: String) -> int:
	if not valid_invite_name(name_):
		print("[net] REFUSED revoke: name must match %s" % INVITE_NAME_RE); return 0
	_cfg.load(SERVER_CFG)
	var n := 0
	if _cfg.has_section("invites"):
		for k in _cfg.get_section_keys("invites"):
			var inv = _cfg.get_value("invites", k)
			if inv is Dictionary and str(inv.get("name", "")).to_lower() == name_.strip_edges().to_lower() and not inv.get("revoked", false):
				inv["revoked"] = true; inv["revoked_at"] = Time.get_datetime_string_from_system()
				_cfg.set_value("invites", k, inv); n += 1
				print("[net] revoked invite %s… (%s)" % [str(k).left(4), name_])
	if n > 0: _cfg.save(SERVER_CFG)
	print("[net] revoke %s: %d invite(s) revoked" % [name_, n])
	return n

## server: re-read server.cfg when it changes (and every 10 s anyway) — a live session whose invite is now revoked
## or gone is dropped at once (audit M3: revoking used to wait for a server restart)
var _cfg_mtime := 0
func _watch_cfg() -> void:
	var tick := 0
	while is_server:
		await get_tree().create_timer(0.5).timeout
		tick += 1
		var mt := FileAccess.get_modified_time(SERVER_CFG)
		if mt == _cfg_mtime and tick % 20 != 0: continue
		_cfg_mtime = mt
		sweep_revoked()

func sweep_revoked() -> int:
	var c := ConfigFile.new()
	if c.load(SERVER_CFG) != OK or not c.has_section("invites"): return 0
	var n := 0
	for id in _peer_key.keys():
		var k: String = _peer_key[id]
		var inv = c.get_value("invites", k, null) if c.has_section_key("invites", k) else null
		if inv is Dictionary and not inv.get("revoked", false): continue
		print("[net] SECURITY invite %s… revoked — dropping %d (%s)" % [k.left(4), id, names.get(id, "?")])
		_peer_key.erase(id); n += 1
		if names.has(id): rejected.rpc_id(id, "invite revoked"); _drop_later(id)
		else: _authed.erase(id); (multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
	return n

## (audit L2) invite/join codes from the OS's cryptographic RNG, not the game RNG. 32 symbols ⇒ 5 bits each, unbiased
func _new_code() -> String:
	var abc := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no 0/O/1/I confusion
	var c := ""
	for b in Crypto.new().generate_random_bytes(6): c += abc[b % abc.length()]   # 256 % 32 == 0: no modulo bias
	return c

func _allowed(name_: String) -> bool:
	_cfg.load(SERVER_CFG)   # re-read so Zeke/I can edit the list live
	var allow: PackedStringArray = _cfg.get_value("access", "allowed_names", PackedStringArray())
	if allow.is_empty(): return true
	for a in allow:
		if a.to_lower() == name_.to_lower(): return true
	return false

func _owner_names() -> Array:
	return Array(_cfg.get_value("access", "owner_names", OWNER_NAMES_DEFAULT))

static func is_owner_name(name_: String, owners: Array) -> bool:
	for o in owners:
		if str(o).strip_edges().to_lower() == name_.strip_edges().to_lower(): return true
	return false

## the source address the server sees for a peer ("" offline). (IPv4-mapped IPv6 → plain IPv4)
func peer_ip(id: int) -> String:
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp == null: return ""
	var pc := mp.get_peer(id)
	return pc.get_remote_address() if pc else ""

## true when ip (v4 or v6) is inside any of nets ("a.b.c.d/n", "x::/n", or a bare address = /32 · /128)
static func ip_in_nets(ip: String, nets: Array) -> bool:
	var a := _ip_bytes(ip)
	if a.is_empty(): return false
	for n in nets:
		var parts := str(n).strip_edges().split("/")
		var b := _ip_bytes(parts[0])
		if b.is_empty() or b.size() != a.size(): continue
		var bits := a.size() * 8
		if parts.size() > 1:
			if not parts[1].is_valid_int(): continue
			bits = int(parts[1])
			if bits < 0 or bits > a.size() * 8: continue
		var ok := true
		for i in a.size():
			var m := 0xFF if bits >= (i + 1) * 8 else (0 if bits <= i * 8 else (0xFF << (8 - (bits - i * 8))) & 0xFF)
			if (a[i] & m) != (b[i] & m): ok = false; break
		if ok: return true
	return false

## "a.b.c.d" → 4 bytes, IPv6 → 16 bytes ("::ffff:a.b.c.d" → the 4 IPv4 bytes), anything else → []
static func _ip_bytes(ip: String) -> PackedByteArray:
	ip = ip.strip_edges()
	if ip.to_lower().begins_with("::ffff:") and ip.count(".") == 3: ip = ip.substr(7)
	var out := PackedByteArray()
	if ip.count(".") == 3 and not ":" in ip:
		for q in ip.split("."):
			if not q.is_valid_int() or int(q) < 0 or int(q) > 255: return PackedByteArray()
			out.append(int(q))
		return out
	if not ":" in ip or ip.count("::") > 1: return PackedByteArray()
	var halves := ip.split("::")
	var head := halves[0].split(":", false) if halves[0] != "" else PackedStringArray()
	var tail := halves[1].split(":", false) if halves.size() > 1 and halves[1] != "" else PackedStringArray()
	var groups := head.size() + tail.size()
	if groups > 8 or (halves.size() == 1 and groups != 8): return PackedByteArray()
	var all := Array(head)
	for i in 8 - groups: all.append("0")
	all.append_array(Array(tail))
	for g in all:
		if str(g).length() > 4 or not str(g).is_valid_hex_number(): return PackedByteArray()
		var v: int = str(g).hex_to_int(); out.append(v >> 8); out.append(v & 0xFF)
	return out

## Server-side kick by display name (host tool; also used for rejects).
func kick(name_or_id) -> bool:
	for id in names.keys():
		if id == name_or_id or str(names[id]).to_lower() == str(name_or_id).to_lower():
			rejected.rpc_id(id, "removed by the host")
			_drop_later(id)
			return true
	return false

func _drop_later(id: int) -> void:
	await get_tree().create_timer(0.5).timeout   # let the reason arrive first
	if multiplayer.multiplayer_peer and id in multiplayer.get_peers():
		multiplayer.multiplayer_peer.disconnect_peer(id)

## ---------- client ----------
func join(host: String, port := DEFAULT_PORT) -> int:
	leave()
	_want_online = true; _refused = false
	_last_host = host; _last_port = port
	var peer := ENetMultiplayerPeer.new()
	_reached = false
	var err := peer.create_client(host, port)
	if err == OK: err = _secure_client(peer)
	if err != OK:
		_set_status("couldn't start connecting (error %d)" % err); return err
	multiplayer.multiplayer_peer = peer
	_lock_down_multiplayer()
	var sp := peer.get_peer(1)
	if sp: sp.set_timeout(SERVER_TIMEOUT[0], SERVER_TIMEOUT[1], SERVER_TIMEOUT[2])
	_set_status("connecting to %s:%d%s…" % [host, port, " through the private network" if tunnel_pub != "" else ""])
	return OK

## Pin the server: handshake succeeds only against the holder of the temple key (CN iris-temple).
func _secure_client(peer: ENetMultiplayerPeer) -> int:
	if not ResourceLoader.exists(CERT_PATH):
		push_error("no pinned server cert in this build"); return ERR_UNAUTHORIZED
	var cert: X509Certificate = load(CERT_PATH)
	return peer.host.dtls_client_setup(TLS_NAME, TLSOptions.client(cert))

func leave() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_want_online = false
	_accepted = false
	is_admin = false
	is_server = false
	server_rules = {}
	Props.set_coop(false, "default")    # (coopon-1106) offline: the single-holder rules; the next server says again
	for id in _remotes.keys(): _remove_remote(id)
	names.clear()
	roster_changed.emit()
	_set_status("offline")

func online() -> bool:
	return _accepted or is_server

## (bugpass2 11-01) ENet's PACKET THROTTLE off for unreliable traffic. ENet drops unreliable packets AT THE SENDER while its
## throttle is below 32 — and it lowers the throttle whenever the round trip rises above its recent mean + 2 variances, which
## a link serviced once a frame does all the time (loopback test worlds: RTT 24–29 ms, throttle 18–20 ⇒ ~40 % of poses never
## sent; ENet's loss figure doesn't count them). A pose sent right after a teleport was routinely dropped: the server checked
## a web against the OLD place for 0.1–1 s (mp/gluemp G2) and watchers saw the jump late (mp/webmp swing 0). Congestion
## control buys nothing here (poses 30 Hz × ~0.2 kB, voice ~2 kB/s per player): deceleration 0 ⇒ the throttle stays at 32.
static func no_throttle(pp: ENetPacketPeer) -> void:
	if pp: pp.throttle_configure(5000, 2, 0)            # (ENet's default interval + acceleration; never decelerate)

func _on_connected() -> void:      # (after the auth step: the hello went in _on_peer_authenticating)
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer: no_throttle((multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(1))
	_set_status("handshake done — waiting for the welcome…")
	if arg("nettest") == "noauth": _noauth_spam()

## --nettest=noauth (mp/authgate.py): never authenticate, fire game RPCs at the server for 2.5 s — every one must be
## dropped by the engine (no handler runs: nothing said, no action) and the peer dropped at AUTH_TIMEOUT_S
func _noauth_spam() -> void:
	var t0 := Time.get_ticks_msec(); var n := 0
	print("[nettest] noauth: connected without auth — firing RPCs")
	while Time.get_ticks_msec() - t0 < 2500 and multiplayer.multiplayer_peer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		say_up.rpc_id(1, "NOAUTH-PROBE-%d" % n); request_action.rpc_id(1, "make_day", {}); request_kick.rpc_id(1, 0)
		n += 3; print("[nettest] noauth: sent %d rpcs" % n)   # (authfix-1112) a running count: since construct-1111 the server can drop us
		await get_tree().create_timer(0.1).timeout            #  (or we quit on that drop) before the loop ends, and the end line never printed
	print("[nettest] noauth: sent %d rpcs" % n)

var _approval_told := false
func _on_connect_failed() -> void:
	_set_status(_unreachable())
	if tunnel_pub != "" and not _approval_told and _unreachable().begins_with("waiting"):
		_approval_told = true                         # (once a run: the status line keeps saying it while it retries)
		_notice(_unreachable() + " — you can play offline meanwhile; the game keeps trying on its own")
	_schedule_retry()

func _schedule_retry() -> void:
	if not _want_online or _refused or _retry_pending or _last_host == "": return
	_retry_pending = true
	var wait := _retry_delay * randf_range(0.8, 1.2)   # ±20 % jitter: every friend's client doesn't knock on the same tick
	_retry_delay = min(_retry_delay * 2.0, 15.0)              # (client-1031) 30 → 15 s: back within ~15 s of the server
	_set_status(("%s — retrying in %ds…" % [_unreachable(), int(wait)]) if tunnel_pub != "" and not _accepted else "connection lost - retrying in %ds…" % int(wait))
	await get_tree().create_timer(wait).timeout
	_retry_pending = false
	if not _want_online or _refused: return
	var peer := ENetMultiplayerPeer.new()
	_reached = false
	if peer.create_client(_last_host, _last_port) == OK and _secure_client(peer) == OK:
		multiplayer.multiplayer_peer = peer
		_lock_down_multiplayer()
	else:
		_schedule_retry()

func _on_server_gone() -> void:
	_hb_last = -1.0                                   # (re-armed by the next server's first heartbeat)
	tugs.clear()
	for id in _remotes.keys(): _remove_remote(id)
	names.clear(); nicks.clear(); _accepted = false; is_admin = false
	Props.reset_owners()
	roster_changed.emit()
	_set_status("disconnected from the server")
	if _want_online and not _refused:
		_dropped = true
		_notice("lost the temple server — you're in your own copy of the temple; reconnecting…")
	_schedule_retry()

## ---------- SERVER HEARTBEAT (bugpass-1101, mp/reconnect D1) ----------
## ENet only checks its timeout when a retransmit falls due, and the retransmit timer DOUBLES from the measured round trip
## (+ 4× its variance) — so a silent server is noticed anywhere from ~3 s to past 9 s depending on the RTO when it went
## quiet (D1 missed 9 s 1 of 2 under load). The server says hb() to every player once a second; a client that has heard
## one and then hears none for HB_DEAD_S drops the link itself (≤ HB_DEAD_S + 1 frame). Armed by the FIRST heartbeat (an
## older server never sends one: no false drops), and a long frame of my own (a load, a hitch) restarts the clock — the
## heartbeats that queued meanwhile are still in the socket, not lost.
const HB_EVERY_S := 1.0
const HB_DEAD_S := 4.5
const HB_OWN_GAP_S := 1.0          ## a frame of mine longer than this ⇒ not the server's silence
var _hb_sent := 0.0                ## server: when the last round went out (s)
var _hb_last := -1.0               ## client: when the last heartbeat arrived (s); −1 = not armed
var _hb_frame := 0.0               ## client: when my last _process ran (s)

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if is_server:
		_drop_stale_pending(now)
		if now - _hb_sent < HB_EVERY_S: return
		_hb_sent = now
		for id in names.keys():
			if id != multiplayer.get_unique_id(): hb.rpc_id(id)
		return
	if not _accepted or _hb_last < 0.0:
		_hb_frame = now; return
	if now - _hb_frame > HB_OWN_GAP_S: _hb_last = now
	_hb_frame = now
	if now - _hb_last > HB_DEAD_S: _hb_lost(now)

## (vehicles-1105) I stand on flying car k (−1 = off it): every peer plays my poses back on ITS copy of that car
## (remote_avatar.set_ride). off = the CAR CLOCK my body matches − my pose stamps (sim_t), so they can tell where the car
## was when I sent one.
## (skyfix-1105) It was wall clock − sim_t, taken in city_skylanes' tick — wrong twice over, and wrong by v × the error on a
## peer's screen: (1) a loaded client's cars run on the eased car clock, behind the wall; (2) my carried body matches the
## car's PREVIOUS command (city_skylanes._carry), and my pose went out in Net's tick before the carry ran — the head I sent
## stood where the car was ~2 ticks before the time it was paired with. At the 20+ m/s the longer interstate legs reach
## (skyway-1105) that drew me 0.5–0.65 m back along the roof, my solid capsule shoved the rider standing behind me
## ±0.13 m a tick (vehride R2 failed every other run). Now: city_skylanes.carry_t (the clock time my body matches) and
## sim_t are paired AT the pose send (_ride_check), and the drift of that pair (the car clock's eased rate) re-sends it.
var _ride_sent := [-2, 0.0]
var _ride_want := -1
var _ride_at := 0.0
func send_ride(k: int) -> void:
	if k == _ride_want and k == int(_ride_sent[0]): return      # (the pairing's drift is re-sent at the pose send)
	_ride_want = k
	_ride_check(true)

func _ride_off() -> float:
	var sl = load("res://scripts/city_skylanes.gd").current
	if sl and is_instance_valid(sl) and float(sl.carry_t) >= 0.0: return float(sl.carry_t) - sim_t
	return Time.get_unix_time_from_system() + float(load("res://scripts/city_kit.gd").t_add) - sim_t

## at a pose send (and when the car I stand on changes): tell them again if the pairing drifted ≥ 5 ms (≤ 3× a second)
func _ride_check(changed := false) -> void:
	if not _accepted or (_ride_want < 0 and int(_ride_sent[0]) < 0): return
	var off := _ride_off()
	var now := Time.get_ticks_msec() / 1000.0
	if _ride_want == int(_ride_sent[0]) and (absf(off - float(_ride_sent[1])) < 0.005 or (not changed and now - _ride_at < 0.33)): return
	_ride_sent = [_ride_want, off]; _ride_at = now
	ride_up.rpc_id(1, _ride_want, off)

@rpc("any_peer", "reliable")
func ride_up(k: int, off: float) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or k < -1 or k > 16 or not is_finite(off) or not _rate_ok(id, "fx"): return
	if _remotes.has(id): _remotes[id].set_ride(k, off)
	for other in names.keys():
		if other != id: peer_ride.rpc_id(other, id, k, off)

@rpc("authority", "reliable")
func peer_ride(id: int, k: int, off: float) -> void:
	if _remotes.has(id): _remotes[id].set_ride(k, off)

## (vehicles-1105) the flying cars' load response + hover-correct offsets from the server (city_skylanes.gd _load_step)
@rpc("authority", "unreliable_ordered")
func skycars_down(o: PackedFloat32Array) -> void:
	var sl = load("res://scripts/city_skylanes.gd").current
	if sl and is_instance_valid(sl): sl.offsets_in(o)

@rpc("authority", "unreliable")
func hb() -> void:
	_hb_last = Time.get_ticks_msec() / 1000.0

func _hb_lost(now: float) -> void:
	print("[net] no heartbeat from the server for %.1f s — dropping the link" % (now - _hb_last))
	_hb_last = -1.0
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()      # (the dead peer's signals can't fire a second drop)
	_on_server_gone()

func _rig_kind() -> String:
	return world.player.rig_kind if world and world.player else "none"

## ---------- RPCs ----------
## ---------- join handshake (audit M2, 10-31) ----------
## The hello rides SceneMultiplayer's AUTH step, not an RPC: until the server calls complete_auth() the engine drops
## every packet from that peer except auth packets ⇒ an unauthenticated peer can call NO RPC (and nothing it sends is
## decoded), and one that never authenticates is dropped after AUTH_TIMEOUT_S. Both ends must run this protocol
## (an older client/server just times out: update the server + every client together).
## Client → server: var_to_bytes({v, name, code, kind, admin_code, avatar, h, arm}) then complete_auth(1).
## Server → client on refusal: var_to_bytes(["rejected", reason]), then the drop.
## AUTH_VERSION 2 (coopon-1106): the server sends ["rules", {coop_grab}] in the handshake and clients follow it — a v1
## client can't, and would hold props by the single-holder rules against a co-op server (a desync), so it's turned away
const AUTH_VERSION := 2
var server_rules := {}          ## client: the rules the server told me at join (game_rules())
## ── PROTOCOL HASH (netsafe-1106, docket M10) ── AUTH_VERSION was bumped by hand, so a build that changed an RPC (a new one, a
## new argument, another channel) but not the number joined and desynced quietly. The hello now carries proto_hash(): a hash of
## THE RPC TABLE — every @rpc method of every script below, with its mode / transfer / channel / call_local and its argument
## names — plus the packet schema (AUTH_VERSION, the PosePack layout). Server ≠ client ⇒ refused with the same friendly
## "update the game" as a version mismatch, no hand bump needed. Built from the LOADED scripts (Script.get_rpc_config + the
## method list), so an exported build hashes what it really runs. RPC_SCRIPTS must name every script with an @rpc — the
## harness's unit suite (unit/proto_hash_unit.gd) reads the tree and fails when one is missing.
const RPC_SCRIPTS := [
	"res://scripts/artnet.gd",
	"res://scripts/avatar_share.gd",
	"res://scripts/breaks.gd",
	"res://scripts/bug_report.gd",
	"res://scripts/build.gd",
	"res://scripts/chess_set.gd",
	"res://scripts/damage.gd",                  # (damage6a-1114) _hit_up / _hp_down
	"res://scripts/ammo.gd",                    # (d7c-ammo-1115) _draw_up / _spawn_down / _pouch_up / _inf_up / _pools_down / _gone_down / _spent_up / _refused_down
	"res://scripts/firearms.gd",                # (guns6b-1114) _shot_up / _act_up / _shot_down / _gun_down / _mag_out_down / _mag_rounds_down / _impact_down
	"res://scripts/dj.gd",
	"res://scripts/earth_casts.gd",           # (earthE1-1114) earth casts + rock stream + hit markers + recoil
	"res://scripts/fire.gd",
	"res://scripts/fire_casts.gd",            # (firemech-1112) the fire powers: balls, flames, co-op palms + _coop_over_down
	"res://scripts/ice_skate.gd",             # (6C ice W8; added mp6c-1114 — missed by W8) the skating trail: _sec_up/_sec_down/_sec_refused/_sec_melt/_sec_gone
	"res://scripts/ice_streams.gd",           # (6C ice W7; added mp6c-1114 — missed by W7) blizzard + pillars: _bliz_up/_bliz_down/_pillar_down/_pillar_gone
	"res://scripts/lift_net.gd",
	"res://scripts/motos.gd",                   # (moto9-1123) motorcycles: _mount_up/_mount_down/_dismount_up/_st_up/_st_down/_snap_up
	"res://scripts/net.gd",
	"res://scripts/npc.gd",                     # (npc9d-1126) the NPC base: _pose_down (server → all)
	"res://scripts/perf_report.gd",
	"res://scripts/powers.gd",
	"res://scripts/props.gd",
	"res://scripts/ragdoll.gd",
	"res://scripts/robot_arm.gd",
	"res://scripts/shooting_range.gd",
	"res://scripts/slimes.gd",
	"res://scripts/sonic_station.gd",           # (sonic_gun_1108) the SONIC-1 fire/blast/charges RPCs
	"res://scripts/soccer_pitch.gd",            # (props-1108) the soccer pitch's score
	"res://scripts/spleef.gd",
	"res://scripts/status_fx.gd",             # (6C water W4) slows + freeze: _status_down (server → all), _test_status_up (test servers only)
	"res://scripts/water.gd",
	"res://scripts/ice_casts.gd",             # (6C ice W5) icicles / ice balls / co-op mega: _ice_up, _ice_down, _ice_end, _ice_palm_up, _ice_rel_up, _ice_coop_down, _ice_coop_over_down, _knock_down
	"res://scripts/extinguish.gd",            # (6C water W6) putting fires out: _held_up (held fireballs), _snuff_down, _steam_down
	"res://scripts/water_tentacles.gd",       # (7A t7a; added int7a-1116 — missed by t7a) water tentacles: _tent_up/_tent_down/_shape_up/_shape_down
	"res://scripts/water_casts.gd",           # (6C water W1) the water power: _gen_up/_draw_up asks, _pool_down/_puddle_down (server ledger)
	"res://scripts/web_glue.gd",
	"res://scripts/web_strands.gd"]
const PROTO_SCHEMA := 3         ## bump only for a wire change the RPC table can't see (a packed-bytes layout inside an argument)
                                ## 2 (11-16 w5-netvis): PosePack's STATE byte (climb legs + held ice) after the gesture byte
                                ## 2 (11-15 d7a-fbt, a SEPARATE bump to the same number): foot rotation + fade weight in the FBT block
                                ## 3 (11-17 int7bc): BOTH layouts together — each branch alone said 2, so a 7A-only peer would
                                ##   have read a 7B FBT block as garbage under an equal hash (i7bc_1117)
var _proto := ""
func proto_hash() -> String:
	if _proto != "": return _proto
	var parts := proto_lines()
	_proto = "\n".join(parts).sha256_text().left(16)
	print("[net] protocol hash %s (%d rpc lines)" % [_proto, parts.size() - 1])
	return _proto

## what proto_hash() hashes: the schema line, then one line per @rpc method ("net.gd:pose(pk) m1 t1 l0 c0")
func proto_lines() -> PackedStringArray:
	var parts := PackedStringArray(["schema %d auth %d pose %d fbt %s" % [PROTO_SCHEMA, AUTH_VERSION, PosePack.SIZE, ",".join(PosePack.FBT_KEYS)]])
	for path in RPC_SCRIPTS:
		var sc = load(path)
		if not (sc is Script): parts.append(path + " MISSING"); continue
		var cfg = (sc as Script).get_rpc_config()
		var args := {}
		for m in (sc as Script).get_script_method_list():
			var names_ := PackedStringArray()
			for a in m.get("args", []): names_.append(str(a.get("name", "")))
			args[str(m.name)] = ",".join(names_)
		var ms: Array = (cfg as Dictionary).keys() if cfg is Dictionary else []
		ms = ms.map(func(x): return str(x)); ms.sort()
		for mn in ms:
			var c: Dictionary = cfg[StringName(mn)] if cfg.has(StringName(mn)) else cfg.get(mn, {})
			parts.append("%s:%s(%s) m%d t%d l%d c%d" % [path.get_file(), mn, args.get(mn, "?"), int(c.get("rpc_mode", 0)), int(c.get("transfer_mode", 0)),
				int(bool(c.get("call_local", false))), int(c.get("channel", 0))])
	return parts

const VERSION_MISMATCH := "version mismatch"
const AUTH_MAX_BYTES := 2048
var _authed := {}               ## server: peer_id -> the accepted hello, waiting for the engine to admit the peer
var _auth_done := {}            ## server: peer_id -> true once its hello was decided (accepted or refused)

func _hello_payload() -> PackedByteArray:
	var v := int(arg("test-auth-v")) if arg("test-auth-v") != "" else AUTH_VERSION    # (tests, mp/coopon: play an older game)
	return var_to_bytes({"v": v, "ph": arg("test-proto-hash") if arg("test-proto-hash") != "" else proto_hash(), "name": str(Settings.get_value("profile", "name")), "code": str(Settings.get_value("net", "join_code")),
		"kind": _rig_kind(), "admin_code": str(Settings.get_value("net", "admin_code")), "avatar": _public_avatar(),
		"h": float(Settings.get_value("profile", "height_m")), "arm": _my_arm_scale(), "eye": my_true_eye(),
		"rs": int(arg("test-release-seq")) if arg("test-release-seq") != "" else _release_seq(), "bv": BuildInfo.version()})   # (updater-1107) the seq gate

func _on_peer_authenticating(id: int) -> void:
	var sm := multiplayer as SceneMultiplayer
	if is_server:
		_pending_t[id] = Time.get_ticks_msec() / 1000.0
		print("[net] peer %d connecting (authenticating, %.0fs to say hello)" % [id, AUTH_TIMEOUT_S]); return
	if id != 1: return
	_reached = true
	_set_status("connected — saying hello…")
	sm.send_auth(1, _hello_payload())
	sm.complete_auth(1)             # (the server is already proven by the pinned DTLS cert)

func _on_peer_auth_failed(id: int) -> void:
	if is_server:
		if _lane_ids.has(id):
			if _lane_ids[id]: print("[net] updater lane %d closed" % id)    # (a who's-online ask closes silently: every 30 s per friend)
		elif not _auth_done.has(id): print("[net] SECURITY drop %d: no hello within %.0fs" % [id, AUTH_TIMEOUT_S])
		_lane_ids.erase(id)
		_forget_pending(id)
	elif id == 1 and not _refused:
		_set_status("the server didn't finish the handshake (older/newer version?)")

func _forget_pending(id: int) -> void:
	_authed.erase(id); _auth_done.erase(id); _pending_t.erase(id)
	if _upd: _upd.forget(id)
	if not names.has(id):
		_peer_key.erase(id); _last_seen.erase(id); _buckets.erase(id); _flood.erase(id); _strikes.erase(id)

## server.cfg bool that tolerates a hand edit ("false", 0, "off")
func _cfg_bool(sec: String, key: String, dflt: bool) -> bool:
	var v = _cfg.get_value(sec, key, dflt)
	if v is bool: return v
	if v is int or v is float: return v != 0
	return not (str(v).strip_edges().to_lower() in ["false", "0", "off", "no", ""])

## (coopon-1106) the server's GAME RULES, told to a peer in the handshake (an auth packet before complete_auth ⇒ it lands
## before the welcome). A dictionary so a later switch adds a key, not a protocol. The client follows them (_on_auth).
func game_rules() -> Dictionary:
	return {"coop_grab": Props.coop}

## the engine's auth callback: client = the server's answer; server = the hello itself (decided ONCE per peer)
func _on_auth(id: int, data: PackedByteArray) -> void:
	var sm := multiplayer as SceneMultiplayer
	if not is_server:
		if id != 1 or data.size() > AUTH_MAX_BYTES: return
		var r = bytes_to_var(data)
		if r is Array and r.size() == 2 and str(r[0]) == "rejected": rejected(str(r[1]))
		elif r is Array and r.size() == 2 and str(r[0]) == "rules" and r[1] is Dictionary:
			server_rules = r[1]
			Props.set_coop(r[1].get("coop_grab") == true, "server")
		return
	if UpdateCore.is_lane(data) and not _auth_done.has(id):   # (updater-1107) THE FROZEN UPDATER LANE — any game version
		_lane_ids[id] = data[4] != UpdateCore.OP_WHO
		if _upd: _upd.on_packet(id, data)
		else: _auth_reject(id, "no updates on this server")
		return
	if _upd and _upd.has_session(id): return               # (a lane peer never becomes a player on the same connection)
	if _auth_done.has(id): return
	_auth_done[id] = true
	var h = bytes_to_var(data) if data.size() <= AUTH_MAX_BYTES else null    # (never with objects)
	if h is Dictionary and h.get("v") is int and int(h.v) != AUTH_VERSION:   # (client-1031) an older/newer game: say so
		print("[net] reject %d: version %d (this server speaks %d)" % [id, int(h.v), AUTH_VERSION])
		_auth_reject(id, "%s: the temple runs v%d" % [VERSION_MISMATCH, AUTH_VERSION]); return
	if h is Dictionary and str(h.get("ph", "")) != proto_hash():   # (netsafe-1106) another build's RPC table: say so, never desync
		print("[net] reject %d: protocol %s (this server runs %s)" % [id, str(h.get("ph", "none")).left(24), proto_hash()])
		_auth_reject(id, "%s: the temple runs build %s" % [VERSION_MISMATCH, proto_hash().left(8)]); return
	var ok: bool = h is Dictionary and int(h.get("v", 0)) == AUTH_VERSION
	for k in ["name", "code", "kind", "admin_code", "avatar"]: ok = ok and h.get(k) is String
	for k in ["h", "arm"]: ok = ok and (h.get(k) is float or h.get(k) is int)
	if not ok:
		print("[net] SECURITY reject %d: malformed hello (%d bytes)" % [id, data.size()])
		_auth_reject(id, "bad request"); return
	var gate_why: String = _upd.gate(h) if _upd else ""      # (updater-1107, Zeke decision 1) EVERY release is required
	if gate_why != "":
		print("[net] reject %d: release seq %s / build %s — %s" % [id, str(h.get("rs", "none")), str(h.get("bv", "?")), gate_why])
		_auth_reject(id, "%s: %s" % [VERSION_MISMATCH, gate_why]); return
	var res := _check_hello(id, h.name, h.code, h.kind, h.admin_code, h.avatar, float(h.h), float(h.arm))
	if res.has("why"): _auth_reject(id, res.why); return
	var he = h.get("eye", 0.0)                             # (avatarscale-1105) optional: an older client sends none
	res["eye"] = float(he) if (he is float or he is int) else 0.0
	_authed[id] = res
	sm.send_auth(id, var_to_bytes(["rules", game_rules()]))     # (coopon-1106) the rules first, then the admit
	sm.complete_auth(id)            # the engine admits the peer → _on_peer_connected → _admit

func _auth_reject(id: int, reason: String) -> void:
	var sm := multiplayer as SceneMultiplayer
	sm.send_auth(id, var_to_bytes(["rejected", reason]))
	await get_tree().create_timer(0.5).timeout   # let the reason arrive first
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp and not names.has(id) and mp.get_peer(id): mp.disconnect_peer(id)

## ---------- THE SELF-UPDATER (updater-1107) ----------
const UpdateCore := preload("res://scripts/updater/update_core.gd")
const UpdateServe := preload("res://scripts/updater/update_serve.gd")
const BuildInfo := preload("res://scripts/build_info.gd")
var _upd: Node = null            ## server: the updater lane + the seq gate (update_serve.gd)
var _pending_t := {}             ## server: peer → when it started authenticating (AUTH_TIMEOUT_S, enforced here)
var _lane_ids := {}              ## server: peers that spoke the updater lane (for the log)

func _start_update_serve() -> void:
	if _upd: return
	_upd = UpdateServe.new(); _upd.name = "UpdateServe"
	add_child(_upd); _upd.setup(self)

## the engine's auth timeout, per peer: a peer still authenticating after AUTH_TIMEOUT_S is dropped — unless it is an
## open updater lane (update_serve.gd has its own idle / length limits)
func _drop_stale_pending(now: float) -> void:
	for id in _pending_t.keys():
		if now - float(_pending_t[id]) < AUTH_TIMEOUT_S or (_upd and _upd.has_session(id)): continue
		_pending_t.erase(id)
		if _authed.has(id) or names.has(id): continue
		var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if mp and mp.get_peer(id): mp.disconnect_peer(id)

## the updater lane's door check: the same invites as a join (valid, not revoked), or the shared join code when the server
## has no invites. "" = ok, else the reason. (No name/allowed-list/owner logic: the lane only hands out signed bytes.)
func lane_invite_check(code: String) -> String:
	_cfg.load(SERVER_CFG)
	if _cfg.has_section("invites"):
		var inv = _cfg.get_value("invites", code, null) if _cfg.has_section_key("invites", code) else null
		if inv == null or not inv is Dictionary or inv.get("revoked", false): return "invite not valid"
		return ""
	return "" if code != "" and code == _join_code else "wrong join code"

func _release_seq() -> int:
	var u := get_node_or_null("/root/Updater")
	return int(u.installed_seq) if u else 0

## (presence-1128) who's on, for the launcher (update_serve _who; hub9d_look/presence_api.md): invite names only — no peer ids,
## addresses, keys or looks. since = unix seconds they joined; where = the play area (world.gd play_areas(), same order) the
## server's own copy of their head is in, "" = elsewhere / no pose yet. you = the asking invite's name.
const WHERE := ["temple", "Lumen", "avenue"]
func presence(code: String) -> Dictionary:
	var inv = _cfg.get_value("invites", code, {}) if _cfg.has_section_key("invites", code) else {}
	var areas: Array = world.play_areas() if world else []
	var out := []
	for id in names:
		var hd := _remote_head(id)
		var where := ""
		for i in areas.size():
			if hd.is_finite() and (areas[i] as Rect2).has_point(Vector2(hd.x, hd.z)): where = WHERE[i]; break
		out.append({"name": str(names[id]), "since": int(joined_at.get(id, 0)), "where": where})
	return {"you": str(inv.get("name", "")) if inv is Dictionary else "", "now": int(Time.get_unix_time_from_system()), "players": out}

## every hello check (invite, revoked, one session per invite, allowed list, owner/home network) → {"why": reason}
## or the accepted identity. Runs during auth: the peer is not admitted yet, so nothing is sent to it from here.
func _check_hello(id: int, name_: String, code: String, kind: String, admin_code: String, avatar: String, height_m: float, arm := 1.0) -> Dictionary:
	if code.length() > 64 or name_.length() > 64 or admin_code.length() > 64 or avatar.length() > 128 or not kind in ALLOWED_KINDS \
			or not is_finite(height_m) or not is_finite(arm):
		print("[net] SECURITY reject %d: malformed hello" % id)
		return {"why": "bad request"}
	if names.size() + _authed.size() >= MAX_PEERS:
		print("[net] reject %d: temple full (%d)" % [id, MAX_PEERS])
		return {"why": "the temple is full"}
	name_ = name_.strip_edges().left(24)
	var asked := name_                                # (friends-1103) the name the player picked — a display name at most
	code = code.strip_edges().to_upper()
	# Personal invites (preferred): once any exist, the shared join code stops working.
	_cfg.load(SERVER_CFG)
	var invite_admin := false
	var key_id := ""
	if _cfg.has_section("invites"):
		var inv = _cfg.get_value("invites", code, null) if _cfg.has_section_key("invites", code) else null
		if inv == null or not inv is Dictionary or inv.get("revoked", false):
			print("[net] reject %d (%s): invalid/revoked invite" % [id, name_])
			return {"why": "invite not valid"}
		name_ = str(inv.get("name", name_))          # identity comes from the invite, not the client
		invite_admin = bool(inv.get("admin", false))
		key_id = code.left(4)                         # log/forensics only — never the whole key
		var old_id: int = _peer_key.find_key(code) if code in _peer_key.values() else 0
		if old_id != 0:                               # (audit M3) a copied invite can't be a second person at once…
			var quiet := Time.get_ticks_msec() / 1000.0 - float(_last_seen.get(old_id, 0.0))
			if quiet < STALE_S or not names.has(old_id):   # (…nor two hellos racing in the same auth window)
				print("[net] reject %d (%s): invite %s… already in use" % [id, name_, key_id])
				return {"why": IN_USE}
			# …but a session that crashed / lost its link (server never told) mustn't lock its owner out for ENet's timeout:
			# every joined client streams poses at 30 Hz, so STALE_S of silence = gone ⇒ the rejoin replaces it
			print("[net] invite %s…: session %d silent %.1fs — replaced by %d" % [key_id, old_id, quiet, id])
			_on_peer_disconnected(old_id)
			if old_id in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(old_id, true)
	elif code != _join_code:
		print("[net] reject %d (%s): wrong join code" % [id, name_])
		return {"why": "wrong join code"}
	if not _allowed(name_):
		print("[net] reject %d (%s): not on the allowed list" % [id, name_])
		return {"why": "not on the allowed list"}
	# (audit H1) an owner name away from home is a guest: "<name> (remote)", never admin (invite or admin code)
	var owner_remote := false
	if is_owner_name(name_, _owner_names()):
		var nets = _cfg.get_value("access", "home_nets", null) if _cfg.has_section_key("access", "home_nets") else null
		if nets == null:
			push_warning("[net] WARNING: server.cfg has no [access] home_nets — owner '%s' is treated as REMOTE (guest)" % name_)
			print("[net] WARNING: server.cfg has no [access] home_nets — owner '%s' is treated as REMOTE (guest)" % name_)
		var ip := peer_ip(id)
		var nl: Array = [] if nets == null else (Array(nets) if (nets is Array or nets is PackedStringArray) else [str(nets)])
		owner_remote = nets == null or not ip_in_nets(ip, nl)
		# (the address only with [access] log_owner_ip=true — a one-off, to see what the CT sees from the tower when filling home_nets)
		var shown: String = (" from " + ip) if bool(_cfg.get_value("access", "log_owner_ip", false)) else ""
		print("[net] owner check %d (%s)%s: %s" % [id, name_, shown, "REMOTE → guest" if owner_remote else "home network"])
		if owner_remote: name_ = name_ + REMOTE_SUFFIX
	if key_id != "": _peer_key[id] = code              # reserved from now (a racing second hello is IN_USE)
	_last_seen[id] = Time.get_ticks_msec() / 1000.0
	var admin := not owner_remote and (invite_admin or (admin_code.strip_edges() != "" and admin_code.strip_edges().to_upper() == _admin_code))
	return {"name": name_, "kind": kind, "admin": admin, "key_id": key_id, "avatar": avatar, "h": height_m, "arm": arm, "asked": asked}

## the engine admitted an authenticated peer: it joins the temple
func _admit(id: int, a: Dictionary) -> void:
	var name_: String = a.name
	if name_ == "" or name_.to_lower() in names.values().map(func(n): return str(n).to_lower()):
		name_ = "%s (%d)" % [name_ if name_ != "" else "guest", id % 1000]
	names[id] = name_
	joined_at[id] = int(Time.get_unix_time_from_system())
	kinds[id] = str(a.get("kind", ""))
	_last_seen[id] = Time.get_ticks_msec() / 1000.0
	var admin: bool = a.admin
	if admin: admins[id] = true                       # (before the look: only admins may share an avatar, audit M1)
	var nk := clean_nick(str(a.get("asked", "")), name_, _taken_names(id), _owner_names() + _invite_names(name_))
	if nk != "": nicks[id] = nk
	looks[id] = _with_nick(id, _clean_look(a.avatar, a.h, id, a.arm, float(a.get("eye", 0.0))))
	print("[net] welcome %d = %s (%s)%s%s%s" % [id, name_, a.kind, " [admin]" if admin else "", (" key %s…" % a.key_id) if a.key_id != "" else "",
		(" shown as \"%s\"" % nk) if nk != "" else ""])
	welcome.rpc_id(id, names, stage_on, stage_xf, admin, looks)
	if world and world.daynight: daytime.rpc_id(id, world.daynight.phase)
	for sid in sits: peer_sit.rpc_id(id, sid, true, sits[sid])
	Build.send_all_to(id)              # built pieces must exist before the props snapshot names them
	Water.send_all_to(id)
	Breaks.send_all_to(id)
	Fire.send_all_to(id)                # (fire-1104) what is burning / ash / doused right now, torches that are out
	DJ._dj_is.rpc_id(id, DJ.dj_peer)
	var shw = get_tree().get_first_node_in_group("stage_show")
	if shw: DJ._show_down.rpc_id(id, {"look": shw.look, "lasers": shw.lasers_on, "speed": shw.shared_speed})   # (+ build speed, sweep 4 #12)
	Slimes.send_all_to(id)
	for rd in get_tree().get_nodes_in_group("ragdoll"): rd.send_to(id)
	for np in get_tree().get_nodes_in_group("npc"): np.send_to(id)      # (npc9d-1126) where every NPC is + its state
	Props.send_snapshot_to(id)
	if firearms: firearms.send_all_to(id)   # (guns8e3-1121) every gun's rounds / chamber / seated cell (a joiner saw every gun FULL)
	for key in tugs: tug_down.rpc_id(id, tugs[key][0], tugs[key][1], tugs[key][2], int(str(key).get_slice(":", 1)), true)
	for aid in _air_on: if aid != id: air_down.rpc_id(id, aid, true)     # (bp-net-1116) who is in the air pose right now
	# (bp-net-1116) who rides which flying car, with its clock pairing: a rider re-sends ride_up only on a change / clock drift,
	# so a late joiner drew a steady rider in the WORLD frame (behind the car at 20 m/s) until something changed
	for rid in _remotes:
		if rid != id and names.has(rid) and int(_remotes[rid].ride_k) >= 0: peer_ride.rpc_id(id, rid, int(_remotes[rid].ride_k), float(_remotes[rid].ride_off))
	powers.send_all_to(id)             # who has which superpower + webs that are on right now (powers.gd)
	spleef.send_all_to(id)             # (spleef-1105) the round as it is + the floor: a late joiner spectates till the next one
	damage.send_to(id)                 # (damage6a-1114) everyone's health as it is
	if ammo: ammo.peer_joined(id)      # (d7c-ammo-1115) a fresh pool (reset each session) + the drawn mags lying about
	if iris_gun_on: iris_gun_down.rpc_id(id, iris_peer(), true)
	if iris_thrust > 0.0: iris_thrust_down.rpc_id(id, iris_peer(), iris_thrust)
	if iris_comm_to != ["*"]: iris_comm_down.rpc_id(id, iris_comm_to)
	for other in names.keys():
		if other != id: player_joined.rpc_id(other, id, name_, looks[id])
	roster_changed.emit()

@rpc("authority", "reliable")
func welcome(roster: Dictionary, stage: bool, sxf: Transform3D, admin: bool, roster_looks: Dictionary) -> void:
	looks = roster_looks
	_accepted = true
	is_admin = admin
	Props.reset_owners()
	_retry_delay = 2.0
	if tunnel_pub != "": Settings.set_value("net", "tunnel_ok", tunnel_tag(tunnel_pub))   # approved: in through the tunnel once
	if _dropped: _dropped = false; _notice("back online — the temple is synced again")
	names = roster
	nicks.clear()
	for id in roster_looks: _nick_from_look(int(id), roster_looks[id])
	tugs.clear()
	AvatarBodyList.wear_owned(str(roster.get(multiplayer.get_unique_id(), "")))   # e.g. Bee's first visit ⇒ his bee
	for id in roster.keys():
		if id != multiplayer.get_unique_id(): _ensure_remote(id, roster[id])
	_apply_stage(stage, sxf)
	powers.on_joined.call_deferred()   # re-ask for the superpower I'd picked
	roster_changed.emit()
	_set_status("online — %d here" % roster.size())
	welcomed.emit(str(roster.get(multiplayer.get_unique_id(), "")))

@rpc("authority", "reliable")
func rejected(reason: String) -> void:
	_refused = reason != IN_USE   # don't auto-reconnect into a door that just closed (in use = my old session hasn't timed out yet: retry)
	_set_status("the server said no: " + reason)
	if reason.begins_with(VERSION_MISMATCH) and get_node_or_null("/root/Updater") and get_node("/root/Updater").enabled:
		get_node("/root/Updater").on_refused(reason, _last_host, _last_port)   # (updater-1107) the self-updater takes it from here
	elif reason.begins_with(VERSION_MISMATCH):              # (client-1031) say what to DO
		_notice("this game (v%d) doesn't match the temple (%s) — update the game to join" % [AUTH_VERSION, reason.trim_prefix(VERSION_MISMATCH).strip_edges(true, false).trim_prefix(":").strip_edges()])

@rpc("authority", "reliable")
func player_joined(id: int, name_: String, look: Array) -> void:
	names[id] = name_
	looks[id] = look
	_nick_from_look(id, look)
	_ensure_remote(id, name_)
	player_arrived.emit(id)
	roster_changed.emit()
	_set_status("online — %d here" % names.size())

@rpc("authority", "reliable")
func player_left(id: int) -> void:
	names.erase(id); nicks.erase(id)
	powers.peer_gone(id)
	_drop_tugs_of(id, false)
	_remove_remote(id)
	roster_changed.emit()
	_set_status("online — %d here" % names.size())

## (bugpass2, TESTS: IRIS_POSE_TRACE=1) every pose I send: my sim stamp, wall time, where, and my link to the server as ENet
## sees it (unreliable packets are dropped at the SENDER when its packet throttle is below 32) — and on the server every pose
## that arrives / is refused by the rate bucket. To find where a pose sent right after a teleport spends its 0.5–1 s.
var _pose_trace := OS.get_environment("IRIS_POSE_TRACE") != ""
func _trace_send(at: Vector3) -> void:
	var sp = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(1) if multiplayer.multiplayer_peer is ENetMultiplayerPeer else null
	print("[posesend] %.4f %.4f %.1f %.1f %.1f thr %d rtt %d loss %d" % [sim_t, Time.get_unix_time_from_system(), at.x, at.y, at.z,
		int(sp.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)) if sp else -1, int(sp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if sp else -1,
		int(sp.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS)) if sp else -1])

## ── POSE PLAUSIBILITY (netsafe-1106, docket M5) ─────────────────────────────────────────────────────────────────────────────
## The server used to take every pose as given: a client could put its hand 6 m from its head (and grab with it: Props.near_enough
## measures from the hands) or hop its head anywhere (the web / grab / carry reach checks all measure from the server's copy).
## Now, per pose packet (never a kick — a sample is clipped or held back, and the log line is rate-limited):
##   REACH  every hand ≤ hand_reach(id) of the head, every full-body tracker ≤ fbt_reach(id): clipped IN THE PACKET (direction
##          kept), so the server's copy and every peer see the same body. hand_reach = s × 0.75 × max(height, 2.0 m) + 0.35 × max(s, 1)
##          (s = the tracking scale the wearer's game uses: avatar eye / own eye, look[4] — a 4× giant reaches 4× as far); a
##          non-VR rig (desktop holds a thing up to 2.0 m out on the crosshair, the bot's cable arms) at least 2.6 × max(s, 1) + 0.35.
##          A real 1.75 m arm span reaches ~1.0 m from the eyes: 1.85 m is +80 % of slack for calibration, controller offsets,
##          frame skew between head and hand samples at speed.
##   HEAD   the head travels on a budget: HEAD_V_MAX m/s of credit, banked up to HEAD_BURST_M (a lag spike's catch-up burst spends
##          what the silence banked). Faster than anything the game moves a body (free fall from the 828 m Burj ≈ 127 m/s, flycars
##          22, web flings 22) ⇒ an IMPLAUSIBLE HOP: it is still forwarded (everyone sees where they claim to be — a cosmetic
##          lie), but the SERVER's copy — the one every reach check reads — stays at the last plausible place until the new
##          place holds steady for HEAD_ACCEPT_S (then it's taken as a teleport the server wasn't told about: a respawn, a ride).
##          Hops through the ONE teleport API are free (telesafe-1106, scripts/teleport.gd): server-ordered ones (teleport_go,
##          Spleef placements, sitting down) via Teleport.grant, client ones via Teleport.go's checked claim (tp_up).
##   The hand SPEED is not checked separately: the hands ride the head (relative, clipped), so a hand can't outrun its arm.
const HAND_REACH_K := 0.75
const HAND_REACH_H_MIN := 2.0
const HAND_REACH_PAD := 0.35
const NONVR_REACH_M := 2.6
const HEAD_V_MAX := 150.0
const HEAD_BURST_M := 40.0
const HEAD_ACCEPT_S := 0.75
const HEAD_PASS_M := 6.0
const HEAD_PASS_S := 5.0
const SAFE_LOG_S := 2.0
var _pv := {}                   ## server: peer -> {ok: last plausible head, cr: credit m, t, q: quarantine start (−1 none), qp, qt, pass}
var safe_counts := {}           ## server: what the plausibility checks did, by kind (tests + the log)
var _safe_log := {}             ## server: "peer:kind" -> [last print time, samples since]
var test_forge := {}            ## (TESTS, bots only) {"hand_r": Vector3 offset, "body": Vector3 offset} applied to every pose I send
                                ## (+ w5-netvis: "climb": String, "ice": [l, r, ball] fractions — the pose's state byte)

## the tracking scale peer `id`'s own game runs at (look[4] = its body's eye height when worn at the avatar's own size)
func track_scale(id: int) -> float:
	var lk: Array = looks.get(id, [])
	var h: float = clampf(float(lk[1]) if lk.size() > 1 and (lk[1] is float or lk[1] is int) else 1.7, 1.0, 2.3)
	var eye: float = float(lk[4]) if lk.size() > 4 and (lk[4] is float or lk[4] is int) else 0.0
	return clampf(eye / (h * 0.935), 0.25, 4.0) if eye > 0.0 else 1.0

func hand_reach(id: int) -> float:
	var s := track_scale(id)
	var r := arm_reach(id)
	if str(kinds.get(id, "")) != "vr": r = maxf(r, NONVR_REACH_M * maxf(s, 1.0) + HAND_REACH_PAD)
	return r
## a real ARM at that body's size (no non-VR floor) — (9HF-10) the most a desktop/bot hand may stretch for an earth power
func arm_reach(id: int) -> float:
	var lk: Array = looks.get(id, [])
	var h: float = clampf(float(lk[1]) if lk.size() > 1 and (lk[1] is float or lk[1] is int) else 1.7, 1.0, 2.3)
	var s := track_scale(id)
	return s * HAND_REACH_K * maxf(h, HAND_REACH_H_MIN) + HAND_REACH_PAD * maxf(s, 1.0)

func fbt_reach(id: int) -> float:
	var lk: Array = looks.get(id, [])
	var h: float = clampf(float(lk[1]) if lk.size() > 1 and (lk[1] is float or lk[1] is int) else 1.7, 1.0, 2.3)
	var s := track_scale(id)
	return s * maxf(h, HAND_REACH_H_MIN) + HAND_REACH_PAD * maxf(s, 1.0)

## FIXED TELEPORT SPOTS (every peer registers them as its world builds through Teleport.register — city gates' arrivals): those
## teleports happen on the CLIENT alone (walk into the gate area ⇒ City.send_player ⇒ Teleport.go), so the server never orders them.
## A Teleport claim (tp_up) that lands within HEAD_PASS_M of one is let through — if the spot has a trigger place (`from`, the
## gate itself), only while the server's copy of you stands within TP_FROM_M of it (no hop to a gate's arrival from across the map).
const TP_FROM_M := 12.0
var tp_spots: Array = []           ## [head Vector3, from Vector3 (INF = anywhere)]
func add_tp_spot(feet: Vector3, from := Vector3.INF) -> void:
	if feet.is_finite(): tp_spots.append([feet + Vector3(0, 1.5, 0), from])

## server: a hop to `at` that the server itself caused / knows about is free for HEAD_PASS_S. (Called through Teleport.grant /
## a checked Teleport.go claim — telesafe-1106: never call it from a teleport site directly.) A hop already being held back that
## lands where the pass says is let through at once (the claim / order and the pose race each other).
func head_pass(id: int, at: Vector3, reason := "", ttl := HEAD_PASS_S) -> void:
	var v = _pv.get(id)
	if v == null or not at.is_finite(): return
	var now := Time.get_ticks_msec() / 1000.0
	if float(v.q) >= 0.0 and at.distance_to(v.qp) <= HEAD_PASS_M:
		var d: float = at.distance_to(v.ok)
		v.ok = v.qp; v.q = -1.0
		_safe_note(id, "hop_known", "a %.0f m hop through Teleport (%s, the claim came after the pose)" % [d, reason]); return
	v.pass.append([at, now + ttl, reason])

## ── THE TELEPORT CLAIM (telesafe-1106, scripts/teleport.gd) ──────────────────────────────────────────────────────────────────
## Teleport.go() tells the server where the head is about to land and why. The server lets the hop through (a head pass) only if
## the claim is one the game could make: onto a registered teleport spot (a gate's arrival, a hub pad's spots, the Spleef lift,
## Lumen Tower's lift ends); "rescue" while its copy of you is falling out of the world, back to a place it saw you stand (or a
## registered spot); "follow" to beside another player; or a hop the travel budget covers anyway. Anything else is refused
## ("tp_refused") — the hop then goes through the ordinary check (the server's copy waits HEAD_ACCEPT_S): a forged claim is no
## free pass.
const TP_FOLLOW_M := 10.0          ## a follow lands within this of the followed player's head
const TP_HIST_N := 256             ## places the server saw your head (rescue targets), ≥ TP_HIST_STEP apart
const TP_HIST_STEP := 4.0
const TP_RESCUE_Y := -15.0         ## the server's copy of your head is below this ⇒ you're falling out of the world (world.gd RESCUE_Y −25)
var _hist := {}                    ## server: peer -> [Vector3 head …] newest last
var tp_claims := {}                ## (tests) server: why -> claims accepted
func tp_claim(head_at: Vector3, reason: String) -> void:
	if not head_at.is_finite(): return
	if is_server or not _accepted: return                  # (offline / the server's own player: nothing to tell)
	tp_up.rpc_id(1, head_at, reason.left(24))

@rpc("any_peer", "reliable")
func tp_up(head_at: Vector3, reason: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or not head_at.is_finite() or reason.length() > 24: return
	var why := _tp_claim_ok(id, head_at, reason)
	if why == "": _safe_note(id, "tp_refused", "a teleport claim (%s) to %s the game can't make" % [reason, head_at.snapped(Vector3.ONE * 0.1)]); return
	tp_claims[why] = int(tp_claims.get(why, 0)) + 1
	if why == "short" or why == "first pose": return
	head_pass(id, head_at, reason + ": " + why)

## ── LIFT RIDES (telesafe-1106, scripts/lift_ride.gd) — a lift is a RIDE the server starts, not a teleport ─────────────────────
func lift_request(name: String) -> void:
	if _accepted: lift_ride_up.rpc_id(1, name.left(40))

@rpc("any_peer", "reliable")
func lift_ride_up(name: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or name.length() > 40 or not LiftRide.rides.has(name): return
	var v = _pv.get(id)
	var head: Vector3 = v.ok if v != null else _remote_head(id)
	if not LiftRide.allowed(name, head): print("[net] ride %d -> %s refused (not on its pad)" % [id, name]); return
	print("[net] ride %d -> %s" % [id, name])
	lift_ride_go.rpc_id(id, name)

@rpc("authority", "reliable")
func lift_ride_go(name: String) -> void:
	LiftRide.start(name)

## "" = refused, else why it's fine ("short" = the travel budget covers it: no pass needed)
func _tp_claim_ok(id: int, at: Vector3, reason: String) -> String:
	var v = _pv.get(id)
	if v == null: return "first pose"
	var now := Time.get_ticks_msec() / 1000.0
	for ps in v.pass:
		if float(ps[1]) >= now and at.distance_to(ps[0]) <= HEAD_PASS_M: return "ordered"
	var me_at: Vector3 = v.ok
	for sp in tp_spots:
		if at.distance_to(sp[0]) <= HEAD_PASS_M and (not (sp[1] as Vector3).is_finite() or me_at.distance_to(sp[1]) <= TP_FROM_M + 1.5):
			return "a teleport spot"
	if at.distance_to(me_at) <= minf(float(v.cr) + 2.0, HEAD_BURST_M): return "short"
	match reason:
		"rescue":
			if me_at.y < TP_RESCUE_Y or (v.q >= 0.0 and (v.qp as Vector3).y < TP_RESCUE_Y):
				for h in _hist.get(id, []):
					if at.distance_to(h) <= HEAD_PASS_M: return "back where you stood"
				for sp in tp_spots:
					if at.distance_to(sp[0]) <= HEAD_PASS_M: return "back on a teleport spot"
				# (no spot you stood on in that destination: world.rescue_target falls back to the destination's fixed safe spot)
				var feet := at - Vector3(0, 1.5, 0)
				var ds = world.get_node_or_null("Destinations") if world else null
				var fb = ds.safe_fallback(ds.dest_at(feet), feet) if ds and ds.has_method("safe_fallback") else null
				if fb is Vector3 and feet.distance_to(fb) <= HEAD_PASS_M: return "the destination's safe spot"
				if world and feet.distance_to(world.SPAWN) <= HEAD_PASS_M: return "the temple spawn"
		"follow":                                        # Iris's follow teleport-with (only the peer whose invite is Iris)
			if str(names.get(id, "")) == "Iris":
				for rid in _remotes:
					if rid != id and at.distance_to(_remote_head(rid)) <= TP_FOLLOW_M: return "beside a player"
	return ""

func _tp_hist(id: int, at: Vector3) -> void:
	var hl: Array = _hist.get(id, [])
	if not hl.is_empty() and (hl.back() as Vector3).distance_to(at) < TP_HIST_STEP: return
	if at.y < TP_RESCUE_Y: return
	hl.append(at)
	if hl.size() > TP_HIST_N: hl.pop_front()
	_hist[id] = hl

## server: may the server's copy of `id` move its head to `at`? (see POSE PLAUSIBILITY)
func _head_ok(id: int, at: Vector3) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var v = _pv.get(id)
	if v == null:
		_pv[id] = {"ok": at, "cr": HEAD_BURST_M, "t": now, "q": -1.0, "qp": at, "qt": now, "pass": []}; return true
	v.cr = minf(HEAD_BURST_M, float(v.cr) + HEAD_V_MAX * maxf(now - float(v.t), 0.0)); v.t = now
	var d: float = at.distance_to(v.ok)
	if d <= float(v.cr):
		v.cr = float(v.cr) - d; v.ok = at; v.q = -1.0; _tp_hist(id, at); return true
	for ps in v.pass.duplicate():
		if float(ps[1]) < now: v.pass.erase(ps)
		elif at.distance_to(ps[0]) <= HEAD_PASS_M:
			v.pass.erase(ps); v.ok = at; v.q = -1.0              # (the travel credit is NOT refilled: a pass is no speed boost)
			_safe_note(id, "hop_known", "a %.0f m hop through Teleport (%s)" % [d, str(ps[2]) if ps.size() > 2 else "ordered"]); return true
	# (telesafe-1106) a fixed teleport spot is no longer free by itself: the hop must come with a Teleport claim (tp_up)
	if float(v.q) >= 0.0 and at.distance_to(v.qp) <= HEAD_V_MAX * maxf(now - float(v.qt), 0.0) + 2.0:
		v.qp = at; v.qt = now                                   # holding steady (or moving plausibly) at the new place
		if now - float(v.q) >= HEAD_ACCEPT_S:
			v.ok = at; v.cr = HEAD_BURST_M; v.q = -1.0
			_safe_note(id, "hop_accepted", "a hop held steady %.2f s — taken as a teleport" % HEAD_ACCEPT_S); return true
		return false
	v.q = now; v.qp = at; v.qt = now
	_safe_note(id, "hop", "implausible head hop %.1f m (credit %.1f m) — the server's copy waits" % [d, float(v.cr)])
	return false

## server: count + a rate-limited log line ("[netsafe] …": never more than one per peer + kind every SAFE_LOG_S)
func _safe_note(id: int, kind: String, text: String) -> void:
	safe_counts[kind] = int(safe_counts.get(kind, 0)) + 1
	var k := "%d:%s" % [id, kind]
	var now := Time.get_ticks_msec() / 1000.0
	var e: Array = _safe_log.get(k, [-INF, 0])
	e[1] = int(e[1]) + 1
	if now - float(e[0]) >= SAFE_LOG_S:
		print("[netsafe] %d (%s) %s: %s ×%d" % [id, str(names.get(id, "?")), kind, text, int(e[1])])
		e = [now, 0]
	_safe_log[k] = e

## (TESTS) the pose a cheating client would send: offsets from test_forge (set by the bot ctl "forge")
func _forged(p: Dictionary) -> Dictionary:
	var q := p.duplicate()
	var body: Vector3 = test_forge.get("body", Vector3.ZERO)
	for k in ["head", "left", "right"]:
		var x: Transform3D = q[k]; x.origin += body; q[k] = x
	if test_forge.has("hand_r"):
		var r: Transform3D = q["right"]; r.origin += test_forge["hand_r"]; q["right"] = r
	if test_forge.has("climb"): q["climb"] = str(test_forge["climb"])   # (w5-netvis) a bot claims a climb / held ice (what others see)
	if test_forge.has("ice"): q["ice"] = test_forge["ice"]
	return q

@rpc("any_peer", "unreliable_ordered")
func pose(pk: PackedByteArray) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id): return
	_last_seen[id] = Time.get_ticks_msec() / 1000.0
	if not _rate_ok(id, "pose"):
		if _pose_trace: print("[poserecv] %d RATE-DROPPED %.4f" % [id, Time.get_unix_time_from_system()])
		return
	var u := PosePack.unpack(pk)
	if _pose_trace and u[0]: print("[poserecv] %d %.4f %.4f %.1f %.1f %.1f" % [id, u[4], Time.get_unix_time_from_system(), u[1].origin.x, u[1].origin.y, u[1].origin.z])
	if not u[0] or not (_xf_ok(u[1]) and _xf_ok(u[2]) and _xf_ok(u[3])): return
	# (netsafe-1106, M5) the body must be one a person could have: hands (and trackers) within reach of the head — clipped in
	# the packet itself, so the server's copy AND every peer get the clipped one — and the head moving no faster than anything
	# in the game moves it (an implausible hop: the server's own copy waits until it proves to be a real teleport, see _head_ok)
	var nclip := PosePack.clip_reach(pk, hand_reach(id), fbt_reach(id))
	if nclip > 0:
		_safe_note(id, "reach", "hand/tracker clipped to %.2f m of the head" % hand_reach(id))
		u = PosePack.unpack(pk)
		if not u[0]: return
	if _head_ok(id, (u[1] as Transform3D).origin):
		_ensure_remote(id, names[id]).push_pose(u[4], u[1], u[2], u[3], u[5], u[6], u[7], u[8], u[9], u[10])   # the server keeps a copy too
	for other in names.keys():
		if other != id: peer_pose.rpc_id(other, id, pk)

@rpc("authority", "unreliable_ordered")
func peer_pose(id: int, pk: PackedByteArray) -> void:
	if not _remotes.has(id): return
	var u := PosePack.unpack(pk)
	if u[0]: _remotes[id].push_pose(u[4], u[1], u[2], u[3], u[5], u[6], u[7], u[8], u[9], u[10])

@rpc("any_peer", "reliable")
func request_action(action: String, data: Dictionary) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	if not action in ALLOWED_ACTIONS or data.size() > 1: return
	if data.has("head") and not (data["head"] is Transform3D and _xf_ok(data["head"])): return
	# (bp-net-1116) the head a client names (stage_on places the stage in front of it) must be where the server last accepted it
	if data.has("head") and not head_near(id, (data["head"] as Transform3D).origin, SIT_REACH_M):
		_safe_note(id, "action_far", "%s with a head far from its own — refused" % action); return
	_server_do(action, data, id)

@rpc("authority", "reliable")
func set_stage(on: bool, sxf: Transform3D) -> void:
	_apply_stage(on, sxf)

@rpc("authority", "reliable")
func tell(text: String) -> void:
	notice.emit(text)

## ---------- world actions ----------
## Called for local player actions. Online => ask the server; offline/host => decide here.
func do_action(action: String) -> void:
	if action.begins_with("tp:"): teleport_request(action.trim_prefix("tp:")); return     # (a pad, or a bot's "action")
	var data := {}
	if world and world.player: data["head"] = world.player.get_pose()["head"]
	if _accepted: request_action.rpc_id(1, action, data)
	else: _server_do(action, data, 0)

## The authority's decision (dedicated server, or this game when offline). sender 0 = local.
func _server_do(action: String, data: Dictionary, sender: int) -> void:
	match action:
		"stage_on":
			if stage_on or not world or not data.has("head"): return
			await get_tree().physics_frame          # space queries are only safe in a physics step
			if stage_on: return
			var xf = world.find_stage_spot(data["head"])
			if xf == null:
				_notify(sender, "No room for the stage there - face a more open area and press again.")
				return
			_apply_stage(true, xf)
			if is_server: set_stage.rpc(true, xf)
		"stage_off":
			if not stage_on: return
			if sender != 0 and DJ.dj_peer != 0 and sender != DJ.dj_peer and not admins.has(sender):
				_notify(sender, "%s is DJing — only they (or a host) can end the stage" % str(names.get(DJ.dj_peer, "someone"))); return
			_apply_stage(false, stage_xf)
			if is_server: set_stage.rpc(false, stage_xf)
		"make_day", "make_night":
			if sender != 0 and not admins.has(sender):
				_notify(sender, "Only hosts can change the time of day."); return
			if world and world.daynight:
				var tgt := 0.12 if action == "make_day" else 0.62
				world.daynight.cheat_to(tgt)                         # glides ~30 s (10-26: nothing snaps)
				if is_server: daytime.rpc(tgt + _DayNightS.CHEAT_TAG)   # (misc8d-1121) tagged: a cheat glides CHEAT_S, a resync doesn't
		"world_reset":                     # (wreset-1117, Zeke 11-17) a HOST puts the world back (world_reset.gd); everyone else refused
			if sender != 0 and not admins.has(sender):
				wreset_refused += 1
				_notify(sender, "Only hosts can reset the world."); return
			if not world: return
			if not wreset.captured: wreset.capture(world)          # (asked before the settle timer fired: today's state is the baseline)
			var r: Dictionary = await wreset.reset(world, str(names.get(sender, "local")) if sender != 0 else "local")
			if r.ok and is_server:
				for pid in names: if pid != 1: tell.rpc_id(pid, "%s reset the world." % (str(names.get(sender, "A host")) if sender != 0 else "A host"))
			elif not r.ok: _notify(sender, "World reset: " + str(r.get("error", "failed")))
		"drop_test", "reset_cans", "lanes_test", "ragdoll_reset":
			var ps = world.get_node_or_null("PhysicsPlayground") if world else null
			if ps: ps.call(action)
		"prop_storm":                      # host diagnostics: every server-owned prop hops at once (sync stress test)
			for id in Props._props:
				var sp = Props._props[id]
				if sp.owner_peer == 1 and not sp.freeze and not sp.get_meta("broken", false) and sp.mass < 60.0:
					PhysSafe.impulse(sp, Vector3(randf_range(-0.5, 0.5), 3.5, randf_range(-0.5, 0.5)) * sp.mass, "net.gd:_server_do")
		"chess_reset":
			var cs = world.get_node_or_null("ChessSet") if world else null
			if cs: cs.reset()
		"water_refill":
			var ws = world.get_node_or_null("WaterBar") if world else null
			if ws: ws.refill()
		"slime_reset":
			var st = world.get_node_or_null("SlimeTray") if world else null
			if st: st.reset()
		"car_hoist", "car_reset":           # POWERS: the city car (web glue strength test, city.gd)
			var cy = world.get_node_or_null("City") if world else null
			if cy: cy.call(action)

## ---------- TELEPORT HUB (10-31, destinations.gd): a pad asks; the AUTHORITY decides + sends only the asker ----------
func teleport_request(to: String) -> void:
	if _accepted: teleport_up.rpc_id(1, to)
	else: _teleport_decide(0, to)

@rpc("any_peer", "reliable")
func teleport_up(to: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or to.length() > 40: return
	_teleport_decide(id, to)

func _teleport_decide(sender: int, to: String) -> void:
	var ds = world.get_node_or_null("Destinations") if world else null
	if ds == null: return
	var head := Vector3.INF
	var others := []
	if sender == 0:
		if world.player: head = world.player.get_pose()["head"].origin
		for rid in _remotes: others.append(_remote_head(rid))
	else:
		head = _remote_head(sender)
		for rid in _remotes:
			if rid != sender: others.append(_remote_head(rid))
	if not head.is_finite(): return
	var r: Dictionary = ds.decide(sender, to, head, others, sits.has(sender) if sender != 0 else false)
	print("[net] teleport %d -> %s: %s" % [sender, to, "ok" if r.ok else r.why])
	if not r.ok: _notify(sender, "Teleport: " + r.why); return
	if sender == 0: ds.go(to, r.at, r.face)
	else:
		Teleport.grant(sender, r.at, "hub " + to)         # (telesafe-1106) the hop the server ordered is not a cheat
		teleport_go.rpc_id(sender, to, r.at, r.face)

@rpc("authority", "reliable")
func teleport_go(to: String, at: Vector3, face: Vector3) -> void:
	if not at.is_finite() or at.length() > PosePack.MAX_RANGE: return
	var ds = world.get_node_or_null("Destinations") if world else null
	if ds: ds.go(to, at, face)

## ---------- UNSTUCK / BACK TO SPAWN + ADMIN TELEPORT (batch3safety-1107) ----------
## Zeke 11-06 22:32–22:33: fell through the tower elevator into a sealed shaft, webs couldn't get him out, "teleport me to the
## temple" — and there was no way: no button, and Iris's bot had kick but no teleport. Now:
##  · UNSTUCK (wrist menu ▸ Spawn, any player, any time): the client ASKS; the server decides (a cooldown, standing up from a
##    seat first, leaving a Spleef round) and ORDERS the hop like a hub pad — Teleport.grant (a pass for that one spot) then
##    tp_order → the client lands through Teleport.go(…, "unstuck"), whose claim finds the pass ("ordered"). netsafe never
##    sees an implausible hop, and a client can't claim "unstuck" to anywhere but the spawn the SERVER chose.
##  · ADMIN TELEPORT (an admin-invite player — Iris's bot — only): {target peer, "spawn" | "me"} → the same grant + order, the
##    target lands at the spawn or ~1.5 m from the admin's head (on the admin's floor, facing them). Refused for non-admins.
const UNSTUCK_COOL_S := 5.0
const ADMIN_TP_M := 1.5            ## "to me": land this far from the admin's head, on their floor
var _unstuck_t := {}               ## server: peer -> last unstuck (s)
var tp_orders: Array = []          ## (tests) server: [who, target, to, why] every ordered unstuck / admin hop (last 20)
signal tp_ordered(reason: String, at: Vector3)    ## (tests, client) an unstuck / admin hop landed here

## the temple spawn spot for a peer (spread on the same arc world.gd spawns on, so two unstuck players don't stack); FEET
func spawn_feet(id: int) -> Vector3:
	var sp: Vector3 = world.SPAWN if world else TempleSite.AT + Vector3(0, 0, 9.0)
	var a := (float(posmod(id * 37, 11)) / 10.0) * 2.0 - 1.0
	return sp + Vector3(sin(a) * 1.2, 0.05, (1.0 - cos(a)) * 0.6)

## the local player asks to go back to the spawn (wrist menu ▸ Spawn). Offline: just go.
func unstuck_request() -> void:
	if _accepted: unstuck_up.rpc_id(1)
	elif not online(): _tp_apply(spawn_feet(0), (world.SPAWN if world else TempleSite.AT + Vector3(0, 0, 9)) + Vector3(0, 0, -5), "unstuck")

@rpc("any_peer", "reliable")
func unstuck_up() -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_unstuck_t.get(id, -99.0)) < UNSTUCK_COOL_S: tell.rpc_id(id, "Back to spawn: one moment…"); return
	_unstuck_t[id] = now
	_order_tp(id, id, "spawn", "unstuck")

## an admin (Iris's bot) sends a named player to the spawn ("spawn") or to themself ("me")
func admin_tp(target: int, to: String) -> void:
	if is_server: _order_tp(0, target, to, "admin")
	elif _accepted: admin_tp_up.rpc_id(1, target, to.left(8))

@rpc("any_peer", "reliable")
func admin_tp_up(target: int, to: String) -> void:
	if not is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not names.has(who) or not _rate_ok(who, "kick"): return
	if not admins.has(who):
		print("[net] admin_tp refused: %s is not an admin" % names.get(who, who))
		tell.rpc_id(who, "Only the host can move people."); return
	if not names.has(target) or not to in ["spawn", "me"]: tell.rpc_id(who, "Teleport: no such player / place"); return
	_order_tp(who, target, to, "admin")

## server: decide where `target` lands, grant that one spot, order the client there
func _order_tp(who: int, target: int, to: String, why: String) -> void:
	if not why in TP_ORDER_WHYS: push_error("[net] _order_tp: '%s' is not in TP_ORDER_WHYS — the client would drop it" % why); return
	var feet := spawn_feet(target)
	var face: Vector3 = (world.SPAWN if world else TempleSite.AT + Vector3(0, 0, 9)) + Vector3(0, 0, -5)    # facing the dais
	if to == "me":
		var h := _remote_head(who)
		var th := _remote_head(target)
		if not h.is_finite(): tell.rpc_id(who, "Teleport: I can't see where you are"); return
		var dir := (th - h) * Vector3(1, 0, 1) if th.is_finite() else Vector3.ZERO
		if dir.length() < 0.2: dir = Vector3(0, 0, 1)
		var ft = _floor_under(h + dir.normalized() * ADMIN_TP_M)
		feet = ft if ft is Vector3 else h + dir.normalized() * ADMIN_TP_M - Vector3(0, 1.5, 0)
		face = h
	if sits.has(target): sits.erase(target)                        # (a seat is server state: the client stands up on its side)
	if spleef and spleef.has_method("leave"): spleef.leave(target, why)          # out of a Spleef round (no free escape-and-return)
	Teleport.grant(target, feet, why)
	tp_orders.append([who, target, to, why]); if tp_orders.size() > 20: tp_orders.pop_front()
	print("[net] %s: %s -> %s (%s) by %s" % [why, names.get(target, target), to, feet.snapped(Vector3.ONE * 0.1), names.get(who, who)])
	tp_order.rpc_id(target, feet, face, why)
	if who != target and who > 1: tell.rpc_id(who, "Sent %s to %s." % [names.get(target, "them"), "the spawn" if to == "spawn" else "you"])

## server: the floor under a point (a ray down ≤ 4 m), FEET, or null
func _floor_under(p: Vector3):
	if world == null or not world.is_inside_tree(): return null
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p - Vector3(0, 4.0, 0), Layers.WORLD)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position as Vector3) + Vector3(0, 0.05, 0) if not hit.is_empty() else null

## (u7a-ui-1115, Zeke 11-15 22:50: "it says I'll respawn at the temple but it never moves me") EVERY reason the server
## passes to _order_tp. The client's tp_order used to accept only ["unstuck", "admin"] — damage.gd's "downed" hop was dropped
## on the floor by the very client it was sent to (the server granted the pass, the banner promised the temple, nothing moved).
## ONE list, read by both sides; the guard (unit/health7a_unit) checks every _order_tp call in the tree names a reason in it.
const TP_ORDER_WHYS := ["unstuck", "admin", "downed"]

@rpc("authority", "reliable")
func tp_order(feet: Vector3, face: Vector3, why: String) -> void:
	if not feet.is_finite() or feet.length() > PosePack.MAX_RANGE or not why in TP_ORDER_WHYS: return
	_tp_apply(feet, face, why)

func _tp_apply(feet: Vector3, face: Vector3, why: String) -> void:
	var me = world.player if world else null
	if me == null: return
	if me.get("_sit") != null and me.has_method("toggle_sit"): me.toggle_sit()     # stand up first (the seat is left behind)
	if LiftRide.active != null and is_instance_valid(LiftRide.active): LiftRide.active._end()     # (a ride in progress ends here)
	Teleport.go(me, feet, face, why, {"stop_fly": true})
	notice.emit({"unstuck": "Back at the temple spawn", "downed": "Back at the temple — health full"}.get(why, "A host moved you"))
	tp_ordered.emit(why, feet)

## the server's (newest) copy of a peer's head — what it believes, not what the peer claims now
func _remote_head(id: int) -> Vector3:
	var ra = _remotes.get(id)
	if ra == null or ra._buf.is_empty(): return Vector3.INF
	return (ra._buf.back()[1] as Transform3D).origin
## (tf7b-1116) the stamp (the sender's sim_t) of that latest head sample — fall damage tells a NEW still sample from a re-read
func _remote_head_t(id: int) -> float:
	var ra = _remotes.get(id)
	if ra == null or ra._buf.is_empty(): return -1.0
	return float(ra._buf.back()[0])

func _notify(sender: int, text: String) -> void:
	print("[net] notice -> %d: %s" % [sender, text])
	if sender == 0: notice.emit(text)
	elif is_server: tell.rpc_id(sender, text)

func _apply_stage(on: bool, sxf: Transform3D) -> void:
	stage_on = on
	stage_xf = sxf
	if world: world.set_stage(on, sxf)

## ---------- carrying Iris (Zeke 10-23: "people should be able to pick you up if you want them to") ----------
## A player grips Iris's eye (VR grip near it / desktop E on it) → server → Iris's own body decides (her allow
## list) and follows the hands holding her; if she says no, the server tells the player. hand: 0 L, 1 R, 2 desktop.
signal carry_event(by: int, on: bool, hand: int, vel: Vector3)

func iris_peer() -> int:
	for id in names: if str(names[id]) == "Iris": return id
	return 0

func carry_iris(on: bool, hand: int, vel := Vector3.ZERO) -> void:
	if not _accepted: return
	carry_up.rpc_id(1, on, hand, vel)

@rpc("any_peer", "reliable")
func carry_up(on: bool, hand: int, vel: Vector3) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	if hand < 0 or hand > 2 or not vel.is_finite() or vel.length() > 30.0: return
	var ip := iris_peer()
	if ip == 0 or ip == id: return
	carry_down.rpc_id(ip, id, on, hand, vel)

@rpc("authority", "reliable")
func carry_down(by: int, on: bool, hand: int, vel: Vector3) -> void:
	carry_event.emit(by, on, hand, vel)

@rpc("any_peer", "reliable")
func carry_reply(to: int, text: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if str(names.get(id, "")) != "Iris" or not names.has(to) or not _rate_ok(id, "action"): return
	tell.rpc_id(to, text.left(160))
	carry_refused.rpc_id(to)

@rpc("authority", "reliable")
func carry_refused() -> void:
	if world and world.player:
		if "_carrying_iris" in world.player: world.player._carrying_iris = false
		if "_carrying" in world.player: world.player._carrying = [false, false]

## ---------- holding Iris's HAND (10-25, Zeke: "grab your hands and shake them") ----------
## A player grips one of her clamps (VR grip on it / desktop E looking at it) → server (they're near it) → Iris's own
## body: her hand follows theirs (springy, limited, her reach) until they let go — a handshake. Her hand is in her
## pose, so everyone sees it shake. Not a carry: her eye stays where it is. hand: 0 L, 1 R, 2 desktop; side "L"/"R".
signal iris_hand_event(by: int, on: bool, hand: int, side: String)

func iris_hand(on: bool, hand: int, side: String) -> void:
	if not _accepted: return
	iris_hand_up.rpc_id(1, on, hand, side)

@rpc("any_peer", "reliable")
func iris_hand_up(on: bool, hand: int, side: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	if hand < 0 or hand > 2 or not side in ["L", "R", "U", "D"]: return   # (10-27: her top + bottom plugs too)
	var ip := iris_peer()
	if ip == 0 or ip == id: return
	if on and _remotes.has(id) and _remotes.has(ip):              # only from close by (her clamp ↔ their hand / their eyes)
		var ra = _remotes[ip]
		var her: Vector3; var slack := 0.0
		if side in ["L", "R"]: her = ra._hands[0 if side == "L" else 1].global_position
		else:                                                    # top/bottom: where she aims it, or (hanging free, each peer's
			var aim = ra._arm_u if side == "U" else ra._arm_d     # cable sways its own way) anywhere it can hang: ≤ a cable from her eye
			if aim is Vector3: her = aim
			else: her = ra._head.global_position; slack = 0.78
		var theirs: Vector3 = ra_hand(id, hand)
		if her.distance_to(theirs) > (0.4 if hand < 2 else 2.8) + slack: return
	iris_hand_down.rpc_id(ip, id, on, hand, side)

func ra_hand(id: int, hand: int) -> Vector3:
	return _remotes[id]._hands[hand].global_position if hand < 2 else _remotes[id]._head.global_position

@rpc("authority", "reliable")
func iris_hand_down(by: int, on: bool, hand: int, side: String) -> void:
	iris_hand_event.emit(by, on, hand, side)

## Iris's top + bottom arms (only her body has them): she sends their tip targets ~15 Hz, everyone's copy follows
@rpc("any_peer", "unreliable_ordered")
func iris_arms_up(u: Vector3, hu: bool, d: Vector3, hd: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if str(names.get(id, "")) != "Iris" or not _rate_ok(id, "arms") or not u.is_finite() or not d.is_finite(): return
	if _remotes.has(id): _remotes[id].set_iris_arms(u, hu, d, hd)
	for other in names.keys(): if other != id: iris_arms_down.rpc_id(other, id, u, hu, d, hd)

@rpc("authority", "unreliable_ordered")
func iris_arms_down(id: int, u: Vector3, hu: bool, d: Vector3, hd: bool) -> void:
	if _remotes.has(id): _remotes[id].set_iris_arms(u, hu, d, hd)

## IRIS'S LASER PISTOL (Zeke 10-25: "it deploys out of the top of your head"): only her body has it. She tells the
## server when it's out / stowed; everyone's copy of her raises / lowers it. It points where her eye faces (her pose).
var iris_gun_on := false
func send_iris_gun(on: bool) -> void:
	if _accepted: iris_gun_up.rpc_id(1, on)

@rpc("any_peer", "reliable")
func iris_gun_up(on: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if str(names.get(id, "")) != "Iris" or not _rate_ok(id, "gun"): return
	iris_gun_on = on
	_show_iris_gun(id, on)
	for other in names.keys(): if other != id: iris_gun_down.rpc_id(other, id, on)

@rpc("authority", "reliable")
func iris_gun_down(id: int, on: bool) -> void:
	_show_iris_gun(id, on)

func _show_iris_gun(id: int, on: bool) -> void:       # (bots + the server draw no eye: the state rides the remote as meta)
	if not _remotes.has(id): return
	_remotes[id].set_meta("iris_gun", on)
	if _remotes[id].iris: _remotes[id].iris.set_gun(on)

## ---------- Iris's THRUSTER (10-27, spec P1: lit by her OWN propulsion only — not by being carried/thrown) ----------
## Her bot sends a 0..1 level when it changes (on/off at once, ≤ 4/s otherwise); everyone's copy of her draws + plays it.
var iris_thrust := 0.0
func send_iris_thrust(level: float) -> void:
	if _accepted: iris_thrust_up.rpc_id(1, level)

@rpc("any_peer", "reliable")
func iris_thrust_up(level: float) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if str(names.get(id, "")) != "Iris" or not _rate_ok(id, "thrust") or not is_finite(level): return
	iris_thrust = clampf(level, 0.0, 1.0)
	_show_iris_thrust(id, iris_thrust)
	for other in names.keys(): if other != id: iris_thrust_down.rpc_id(other, id, iris_thrust)

@rpc("authority", "reliable")
func iris_thrust_down(id: int, level: float) -> void:
	_show_iris_thrust(id, clampf(level, 0.0, 1.0))

func _show_iris_thrust(id: int, level: float) -> void:      # (bots + the server draw no eye: the level rides the remote as meta)
	if not _remotes.has(id): return
	_remotes[id].set_meta("iris_thrust", level)
	if _remotes[id].iris: _remotes[id].iris.set_thrust(level)

## ---------- Iris's IN-EAR COMM (10-30, Zeke: "a radio … not too loud") ----------
## Each listener's client turns her voice into a quiet non-spatial in-ear line once she's out of earshot (remote_avatar.gd
## comm mode, Settings ▸ Audio). Her bot can narrow WHO gets it: names (lower case) or ["*"] = everyone (the default; reset
## when her body leaves). Server-checked: only the peer whose invite is "Iris" may set it.
var iris_comm_to: Array = ["*"]
func send_iris_comm(to: Array) -> void:
	if _accepted: iris_comm_up.rpc_id(1, to)

@rpc("any_peer", "reliable")
func iris_comm_up(to: Array) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if str(names.get(id, "")) != "Iris" or not _rate_ok(id, "thrust") or to.size() > 32: return
	iris_comm_to = clean_comm(to)
	for other in names.keys(): if other != id: iris_comm_down.rpc_id(other, iris_comm_to)

@rpc("authority", "reliable")
func iris_comm_down(to: Array) -> void:
	iris_comm_to = clean_comm(to)

static func clean_comm(to: Array) -> Array:
	var out := []
	for x in to.slice(0, 32): out.append(str(x).to_lower().strip_edges().left(32))
	return out

## does MY copy of Iris's voice go in-ear when she's far? (the listener side of the roster)
func iris_comm_for_me() -> bool:
	if "*" in iris_comm_to: return true
	return str(names.get(self_id(), "")).to_lower() in iris_comm_to

## the Iris remote nearest a point (clients: to grab her)
func iris_remote():
	for id in _remotes:
		if _remotes[id].iris != null or _remotes[id].get("_look_iris"): return _remotes[id]
	return null

## ---------- voice ----------
## Voice rides channel 1 so a burst of audio never delays world state on channel 0.
@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func voice_up(packet: PackedByteArray) -> void:
	_relay_voice(packet, false)

@rpc("any_peer", "reliable", "call_remote", 1)
func voice_ctrl(packet: PackedByteArray) -> void:
	_relay_voice(packet, true)

func _relay_voice(packet: PackedByteArray, reliable: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or packet.size() > (900 if reliable else 1500): return
	if not _rate_ok(id, "ctrl" if reliable else "voice"): return
	for other in names.keys():
		if other == id: continue
		if reliable: peer_voice_ctrl.rpc_id(other, id, packet)
		else: peer_voice.rpc_id(other, id, packet)

@rpc("any_peer", "reliable", "call_remote", 1)
func voice_ctrl_to(target: int, packet: PackedByteArray) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if names.has(id) and names.has(target) and packet.size() < 900 and _rate_ok(id, "ctrl"):
		peer_voice_ctrl.rpc_id(target, id, packet)

@rpc("authority", "unreliable_ordered", "call_remote", 1)
func peer_voice(id: int, packet: PackedByteArray) -> void:
	if _remotes.has(id): _remotes[id].hear(packet)

@rpc("authority", "reliable", "call_remote", 1)
func peer_voice_ctrl(id: int, packet: PackedByteArray) -> void:
	if _remotes.has(id): _remotes[id].hear(packet)

## ---------- looks (avatar + height) ----------
## [avatar, h, arm] + (avatarscale-1105) ["", eye] when the wearer shows the avatar at its OWN size: eye = their body's
## standing eye height (m) — every remote builds it exactly that tall (AvatarBody.true_eye). [3] is the display name slot
## (_with_nick fills it); an older client reads [0..3] only and shows the old resize-to-the-player look.
const LOOK_EYE_MIN := 1.5 * 0.935            ## = avatar_body.gd EYE_MIN / EYE_MAX (1.5–5 m tall)
const LOOK_EYE_MAX := 5.0 * 0.935
func _clean_look(avatar: String, h: float, id := 0, arm := 1.0, eye := 0.0) -> Array:
	# "iris_eye" is MY body — only the peer whose INVITE name is Iris may wear it
	if avatar.begins_with("iris_eye"):
		var me_ok: bool = id != 0 and str(names.get(id, "")) == "Iris"
		var col := avatar.trim_prefix("iris_eye").trim_prefix(":")
		if col != "" and not (col.length() == 7 and col.begins_with("#") and Color.html_is_valid(col)): col = ""
		return [("iris_eye" + (":" + col if col != "" else "")) if me_ok else "", 1.7, 1.0]
	h = clamp(h if is_finite(h) else 1.7, 1.0, 2.3)
	arm = clampf(arm if is_finite(arm) else 1.0, 0.85, 1.15)          # = AvatarBody.arm_scale_for's range
	var tail: Array = ["", clampf(eye, LOOK_EYE_MIN, LOOK_EYE_MAX)] if is_finite(eye) and eye > 0.0 else []
	if AvatarShare.is_shared(avatar):
		# someone's own avatar, shared VRChat-style (avatar_share.gd): only its uploader may wear it
		var pr := AvatarShare.parse(avatar)
		var fb: String = pr[1] if pr[1] in AvatarBodyList.ids() else ""
		if pr[0] == "": return [fb, h, arm] + tail
		if is_server and id != 0 and not AvatarShare.server_on_look(id, avatar, str(names.get(id, ""))): return [fb, h, arm] + tail
		return ["u:%s:%s" % [pr[0], fb], h, arm] + tail
	var ok := avatar in AvatarBodyList.ids()
	return [avatar if ok else "", h, arm] + tail

## Changed avatar/height in Settings while online.
## (avatarscale-1105) deferred + coalesced: the rig rebuilds my body on the same Settings change, and the eye height sent
## must be the NEW body's
var _look_due := false
func send_look() -> void:
	if _look_due: return
	_look_due = true
	_send_look_now.call_deferred()
func _send_look_now() -> void:
	_look_due = false
	if _accepted: update_look.rpc_id(1, _public_avatar(), float(Settings.get_value("profile", "height_m")), _my_arm_scale(), my_true_eye())

## my body's standing eye height when I wear the avatar at its OWN size (0 = "Match my height", or no avatar body)
func my_true_eye() -> float:
	if bool(Settings.get_value("profile", "match_height")): return 0.0
	var me = world.player if world else null
	var ob = me.get("own_body") if me else null
	if ob == null or not is_instance_valid(ob) or not ob.ready_ok or not ob.real_size: return 0.0
	# (others see my PUBLIC avatar: when that's a different avatar from mine, it's built at its own size on their side —
	# the eye height still says how tall I am, so the public body matches the one in my mirror)
	return float(ob.eye_height())

func _my_arm_scale() -> float:
	var v = Settings.get_value("profile", "arm_scale")
	return float(v) if v != null else 1.0

## a look onto a remote ([avatar, height] from an older server, [avatar, height, arm_scale] now)
static func apply_look(ra: Node, look: Array) -> void:
	ra.set_look(look[0], look[1], float(look[2]) if look.size() > 2 else 1.0, float(look[4]) if look.size() > 4 and (look[4] is float or look[4] is int) else 0.0)
	if look.size() > 3 and look[3] is String and str(look[3]) != "" and ra.has_method("set_shown_name"): ra.set_shown_name(str(look[3]))

## ---------- DISPLAY NAMES (friends-1103: the setup wizard's "make a username") ----------
## WHO you are stays the invite's name (names[id]: permissions, Iris's checks, kicks, the calibration store — audit H1).
## The name you picked in the wizard (sent as the hello's "name") is only what people SEE (your tag, the roster) and only
## if it's safe: a good name (SetupFlow.name_error), not someone else's — an owner, another invite holder, anyone online
## (their invite name or the name they show) — and different from your invite name. Refused ⇒ you show as your invite name.
## Rides the look ([avatar, h, arm, nick]): no new RPC, an older client ignores the 4th element.
var nicks := {}                 ## server + clients: peer_id -> the display name shown for them (absent = names[id])

static func clean_nick(asked: String, own: String, taken: Array, reserved: Array) -> String:
	var n := asked.strip_edges()
	if n == "" or SetupFlow.name_error(n) != "": return ""
	var low := n.to_lower()
	if low == own.strip_edges().to_lower(): return ""               # = my invite name: nothing to show differently
	if low == own.trim_suffix(REMOTE_SUFFIX).strip_edges().to_lower(): return ""
	for t in taken + reserved:
		if str(t).strip_edges().to_lower() == low: return ""
	return n

## what to call a player in the UI (their display name, else their identity)
func shown_name(id: int) -> String:
	return str(nicks.get(id, names.get(id, "?")))

func _with_nick(id: int, look: Array) -> Array:
	if not nicks.has(id): return look
	if look.size() > 3:
		var o := look.duplicate(); o[3] = str(nicks[id])
		return o
	return look + [str(nicks[id])]

## every name already in use for someone OTHER than `id`: identities + display names (case kept; compared lower)
func _taken_names(id: int) -> Array:
	var out := []
	for k in names: if k != id: out.append(str(names[k]).trim_suffix(REMOTE_SUFFIX))
	for k in nicks: if k != id: out.append(str(nicks[k]))
	return out

## every invite holder's name but `own`'s (server.cfg) — nobody wears a friend's name while they're offline either
func _invite_names(own: String) -> Array:
	var out := []
	if not _cfg.has_section("invites"): return out
	for k in _cfg.get_section_keys("invites"):
		var inv = _cfg.get_value("invites", k)
		if inv is Dictionary and str(inv.get("name", "")).to_lower() != own.trim_suffix(REMOTE_SUFFIX).to_lower(): out.append(str(inv.get("name", "")))
	return out

## Private (bought) avatars: shared VRChat-style through the server (memory-only on friends' PCs,
## see avatar_share.gd) unless social/share_avatar is off — then others get my public fallback.
func _public_avatar() -> String:
	var mine := str(Settings.get_value("profile", "avatar")); var fb := str(Settings.get_value("profile", "avatar_public"))
	if AvatarBodyList.is_private(mine): return AvatarShare.look_for(mine, fb)
	return AvatarBodyList.public_for(mine, fb)

@rpc("any_peer", "reliable")
func update_look(avatar: String, height_m: float, arm := 1.0, eye := 0.0) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or avatar.length() > 128: return
	looks[id] = _with_nick(id, _clean_look(avatar, height_m, id, arm, eye))
	if _remotes.has(id): apply_look(_remotes[id], looks[id])
	for other in names.keys():
		if other != id: look_changed.rpc_id(other, id, looks[id])

@rpc("authority", "reliable")
func look_changed(id: int, look: Array) -> void:
	looks[id] = look
	_nick_from_look(id, look)
	if _remotes.has(id): apply_look(_remotes[id], look)

## ---------- sitting (seats.gd) ----------
func send_sit(on: bool, xf: Transform3D) -> void:
	if _accepted: sit_up.rpc_id(1, on, xf)

@rpc("any_peer", "reliable")
func sit_up(on: bool, xf: Transform3D) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or not _xf_ok(xf): return
	if on and not head_near(id, xf.origin, SIT_REACH_M):                          # (bp-net-1116) a seat is found by a 2.4 m ray from the eye
		_safe_note(id, "sit_far", "a sit %.0f m from its head — refused (no seat pass)" % _remote_head(id).distance_to(xf.origin))
		return
	if on: sits[id] = xf; Teleport.grant(id, xf.origin - Vector3(0, 1.5, 0), "seat")   # (telesafe-1106) sitting down hops the head onto the seat
	else: sits.erase(id)
	if _remotes.has(id): _remotes[id].set_seat(on, xf)
	for other in names.keys():
		if other != id: peer_sit.rpc_id(other, id, on, xf)

## server: is a seat at `at` one this player could have sat on? Seats.find looks ≤ 2.4 m from the eye, so the seat is that close
## to the head the server last ACCEPTED — plus latency slack. Before this ANY transform was taken
## and handed a 90 s head pass (Teleport.grant "seat"): sit_up(true, far away) + a pose there = a teleport anywhere, past the
## telesafe hop check, and every peer drew the avatar sitting there.
const SIT_REACH_M := 8.0
func head_near(id: int, at: Vector3, m: float) -> bool:
	var heads: Array = [_remote_head(id)]                          # (the server's copy only takes ACCEPTED heads)
	var v = _pv.get(id)
	if v != null: heads.append(v.ok)                               # NOT a hop it's holding back (v.qp): a forged far pose + a sit
	var known := false
	for h in heads:
		if not (h as Vector3).is_finite(): continue
		known = true
		if (h as Vector3).distance_to(at) <= m: return true
	return not known      # no accepted head yet (just joined): the FIRST pose is taken anywhere anyway (_head_ok) — nothing to hold it to

@rpc("authority", "reliable")
func peer_sit(id: int, on: bool, xf: Transform3D) -> void:
	if on: sits[id] = xf; Teleport.grant(id, xf.origin - Vector3(0, 1.5, 0), "seat")   # (telesafe-1106) sitting down hops the head onto the seat
	else: sits.erase(id)
	if _remotes.has(id): _remotes[id].set_seat(on, xf)

## ---------- speech bubbles / subtitles ----------
## Anyone (me especially): a short line shown above the speaker's head for a few seconds.
func say(text: String) -> void:
	text = text.strip_edges().left(280)
	if text == "": return
	if _accepted: say_up.rpc_id(1, text)
	elif is_server: _say_out(1, text)

@rpc("any_peer", "reliable")
func say_up(text: String) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	_say_out(id, text.strip_edges().left(280))

func _say_out(id: int, text: String) -> void:
	if _remotes.has(id): _remotes[id].show_bubble(text)
	for other in names.keys():
		if other != id: said.rpc_id(other, id, text)

@rpc("authority", "reliable")
func said(id: int, text: String) -> void:
	if _remotes.has(id): _remotes[id].show_bubble(text)

@rpc("authority", "unreliable_ordered")
func daytime(phase: float) -> void:
	if world and world.daynight: world.daynight.sync_phase(phase)

## ---------- moderation ----------
## Client: ask the server to remove a player (only works if we joined with the admin code).
func kick_player(id: int) -> void:
	if is_server: kick(id)
	elif _accepted: request_kick.rpc_id(1, id)

@rpc("any_peer", "reliable")
func request_kick(target: int) -> void:
	if not is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not names.has(who) or not _rate_ok(who, "kick"): return
	if not admins.has(who):
		tell.rpc_id(who, "Only the host can remove people."); return
	print("[net] %s kicked %s" % [names.get(who, who), names.get(target, target)])
	kick(target)

## Client-local mute (their voice on our end). Remembered by NAME so it survives their reconnect.
func set_muted(id: int, on: bool) -> void:
	var key := str(names.get(id, id)).to_lower()
	if on: muted[key] = true
	else: muted.erase(key)
	if _remotes.has(id): _remotes[id].set_muted(on)
	_save_social(); roster_changed.emit()

func is_muted(id: int) -> bool:
	return muted.has(str(names.get(id, id)).to_lower())

## ---------- safety (research 10-23 §3.1): per-person volume + BLOCK, client-local, remembered by name ----------
## Saved to user://social.cfg so they survive restarts (mute too).
var volumes := {}               ## name -> dB
var blocked := {}               ## name -> true
const SOCIAL_CFG := "user://social.cfg"
func _key(id: int) -> String: return str(names.get(id, id)).to_lower()

func set_volume(id: int, db: float) -> void:
	volumes[_key(id)] = clamp(db, -30.0, 8.0)
	if _remotes.has(id): _remotes[id].vol_db = volumes[_key(id)]
	_save_social()

func get_volume(id: int) -> float: return float(volumes.get(_key(id), 0.0))

func set_blocked(id: int, on: bool) -> void:
	if on: blocked[_key(id)] = true
	else: blocked.erase(_key(id))
	if _remotes.has(id): _remotes[id].set_blocked(on)
	_save_social(); roster_changed.emit()

func is_blocked(id: int) -> bool: return blocked.has(_key(id))

func _save_social() -> void:
	var c := ConfigFile.new()
	c.set_value("social", "muted", muted.keys()); c.set_value("social", "blocked", blocked.keys()); c.set_value("social", "volumes", volumes)
	c.save(SOCIAL_CFG)

func _load_social() -> void:
	var c := ConfigFile.new()
	if c.load(SOCIAL_CFG) != OK: return
	for k in c.get_value("social", "muted", []): muted[str(k)] = true
	for k in c.get_value("social", "blocked", []): blocked[str(k)] = true
	var v = c.get_value("social", "volumes", {})
	if v is Dictionary: volumes = v

## ---------- peers ----------
func _on_peer_connected(id: int) -> void:   # (server: only ever an AUTHENTICATED peer — the engine holds the rest back)
	if not is_server: return
	var a = _authed.get(id)
	_authed.erase(id); _auth_done.erase(id)
	if a == null:
		print("[net] SECURITY drop %d: admitted without an accepted hello" % id)
		multiplayer.multiplayer_peer.disconnect_peer(id); return
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer: no_throttle((multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(id))
	_admit(id, a)

func _on_peer_disconnected(id: int) -> void:
	_pending_t.erase(id)
	if _upd: _upd.forget(id)
	if is_server and names.has(id):
		print("[net] %s left" % names[id])
		if str(names[id]) == "Iris":
			iris_gun_on = false
			iris_thrust = 0.0      # (bp-net-1116) else a late joiner after her NEXT body joins sees its thruster lit (_admit sends it)
			if iris_comm_to != ["*"]: iris_comm_to = ["*"]; iris_comm_down.rpc(iris_comm_to)   # her next body starts open again
		names.erase(id); joined_at.erase(id)
		looks.erase(id); nicks.erase(id)
		admins.erase(id); _pv.erase(id)
		sits.erase(id)
		if damage: damage.forget_peer(id)
		if ammo: ammo.peer_left(id)        # (d7c-ammo-1115)
		Props.reclaim_from(id)
		Slimes.reclaim_from(id)
		if DJ.dj_peer == id: DJ.dj_peer = 0; DJ.current_dj = 0; DJ._dj_is.rpc(0)
		_drop_tugs_of(id, true)
		powers.peer_gone(id)
		_remove_remote(id)
		player_left.rpc(id)
		roster_changed.emit()
	_buckets.erase(id); _strikes.erase(id); _flood.erase(id); _peer_key.erase(id); _last_seen.erase(id); _authed.erase(id); _auth_done.erase(id)
	# (bp-net-1116) the rest of the server's per-peer state goes too: kinds / the rescue history (≤ 256 heads) / the unstuck
	# cooldown / the netsafe log keys used to outlive the peer forever — every join of a long-running server left them behind
	kinds.erase(id); _hist.erase(id); _unstuck_t.erase(id); _air_on.erase(id)
	var pre := "%d:" % id
	for k in _safe_log.keys(): if str(k).begins_with(pre): _safe_log.erase(k)
	if is_server: AvatarShare.server_peer_gone(id)

func _nick_from_look(id: int, look) -> void:
	if look is Array and look.size() > 3 and look[3] is String and str(look[3]) != "": nicks[id] = str(look[3])
	else: nicks.erase(id)

func _ensure_remote(id: int, name_: String) -> Node3D:
	if _remotes.has(id): return _remotes[id]
	var a := Node3D.new()
	a.set_script(load("res://scripts/remote_avatar.gd"))
	a.name = "Remote_%d" % id
	a.display_name = name_
	a.peer_id = id
	(world if world else self).add_child(a)
	_remotes[id] = a
	if looks.has(id): apply_look(a, looks[id])
	if sits.has(id): a.set_seat(true, sits[id])
	if is_muted(id): a.set_muted(true)
	a.vol_db = get_volume(id)
	if is_blocked(id): a.set_blocked(true)
	return a

func _remove_remote(id: int) -> void:
	if _remotes.has(id):
		_remotes[id].queue_free()
		_remotes.erase(id)

## (bug pass 6) the SIMULATION clock: physics time stepped so far (sum of fixed ticks). A pose's stamp must be WHEN IN THE
## SIMULATION it happened, not when the frame that ran that tick began: Godot runs catch-up ticks back-to-back at a frame's
## start (90 Hz physics on a 60 fps client = every other frame runs 2), so wall-clock stamps on two ticks 11 ms apart in the
## sim came out 1–2 ms apart — at web-swing speed (18 m/s) 0.2 m of travel the receiver's interpolation squeezed into 1 ms,
## then stretched over the next gap: a 0.1–0.2 m jerk every other frame, 0.3–0.9 m under load (3–4 ticks per frame; mp/webmp
## W3d). Snapshot interpolation plays back on the sender's TICK time (Fiedler "Snapshot Interpolation"; Source's tick count).
## Same magnitude as the old uptime stamp (both start at process start) ⇒ old and new peers still order each other's poses.
var sim_t := 0.0
func _physics_process(delta: float) -> void:
	sim_t += delta
	if not tugs.is_empty(): _tug_watch()
	if not _accepted or not world or not world.player: return
	_send_accum += delta
	if _send_accum < 1.0 / SEND_HZ: return
	_send_accum = 0.0
	var p: Dictionary = world.player.get_pose()
	if not test_forge.is_empty(): p = _forged(p)          # (netsafe-1106, TESTS: a bot playing a cheating client)
	if _pose_trace: _trace_send(p["head"].origin)
	pose.rpc_id(1, PosePack.pack(p["head"], p["left"], p["right"], sim_t, p.get("curl", Vector4(0.15, 0.15, 0.15, 0.15)), p.get("fbt", {}), p.get("gest", [0, 0]),
		(p["head"].origin.y - float(p["floor"])) if p.has("floor") else -1.0, str(p.get("climb", "")), p.get("ice", [])))
	_ride_check()                                  # (skyfix-1105) the ride's clock pairing, taken with THIS pose

## a message the local player SEES (both rigs' HUD/wrist notice) — logged as "[notice] …" (tests read it)
func _notice(t: String) -> void:
	print("[notice] ", t)
	notice.emit(t)

func _set_status(t: String) -> void:
	status = t
	print("[net] ", t)
	status_changed.emit(t)

## ---------- AVATAR TUGS + WING FLUTTER (Zeke 10-24, the Bee warrior) ----------
## A hand grabs a spring chain on someone's avatar (antenna / tail — AvatarSprings): grabber → tug_up → the server
## checks (they're there, within reach, not themselves) → tug_down to EVERYONE (late joiners get the live ones in
## hello). Each client then pulls that chain toward the grabber's hand AS IT SEES IT (the normal pose stream) —
## nothing extra is sent while holding. Visual only: the wearer's body, capsule and movement are never touched.
## hand: 0 left / 1 right (desktop = 1, its right hand goes to the grip point).
## Airborne (wings flutter): the wearer's rig → send_air → air_up → air_down to the others.
var tugs := {}                  ## "by:hand" -> [by, target, chain]  (server: authoritative; clients: as told)
var _air_sent := false

func self_id() -> int:
	# (night-1103) once an ENet peer is DISCONNECTED (dropped / closed, before a rejoin) get_unique_id() errors "The multiplayer
	# instance isn't currently active" and returns 0 — my body's cable pull asks every tick: ~2–4k log lines per MP run. Same 0,
	# quietly. (A CONNECTING client already has its id: unchanged.)
	var mp := multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer and mp.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED: return 0
	return multiplayer.get_unique_id()

func tug(target: int, chain: int, hand: int, on: bool) -> void:
	if _accepted: tug_up.rpc_id(1, target, chain, hand, on)
	else: _apply_tug(self_id(), target, chain, hand, on)            # offline (tests): just me

@rpc("any_peer", "reliable")
func tug_up(target: int, chain: int, hand: int, on: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	# chains 0..7 = avatar springs (antennae/tail); 100.. = Iris's cable nodes (iris_body.cable_chain, bug pass 2 #2)
	if not names.has(id) or hand < 0 or hand > 1 or chain < 0 or (chain > 7 and (chain < 100 or chain >= 100 + 4 * 32)): return
	var key := "%d:%d" % [id, hand]
	if on:
		if not _rate_ok(id, "fx") or not names.has(target) or target == id: return     # (a release is never rate-dropped)
		var a = _remotes.get(id); var b = _remotes.get(target)
		if a and b and (a._hands[hand] as Node3D).global_position.distance_to((b._head as Node3D).global_position) > 2.2: return
		if tugs.has(key) and tugs[key][1] == target and tugs[key][2] == chain: return
		tugs[key] = [id, target, chain]
	else:
		if not tugs.has(key): return
		target = tugs[key][1]; chain = tugs[key][2]
		tugs.erase(key)
	for other in names.keys(): tug_down.rpc_id(other, id, target, chain, hand, on)

@rpc("authority", "reliable")
func tug_down(by: int, target: int, chain: int, hand: int, on: bool) -> void:
	_apply_tug(by, target, chain, hand, on)

func _apply_tug(by: int, target: int, chain: int, hand: int, on: bool) -> void:
	var key := "%d:%d" % [by, hand]
	if on: tugs[key] = [by, target, chain]
	else: tugs.erase(key)

## someone left: their grabs end, and grabs on them end (server tells the rest)
func _drop_tugs_of(id: int, tell: bool) -> void:
	for key in tugs.keys():
		var t: Array = tugs[key]
		if t[0] != id and t[1] != id: continue
		tugs.erase(key)
		if tell:
			for other in names.keys(): tug_down.rpc_id(other, t[0], t[1], t[2], int(str(key).get_slice(":", 1)), false)

## [[chain, hand_world], …] — who is pulling on the avatar of peer `target` right now (AvatarSprings.pull_source)
func pulls_for(target: int) -> Array:
	var out := []
	for key in tugs:
		var t: Array = tugs[key]
		if t[1] != target: continue
		var h = hand_pos(t[0], int(str(key).get_slice(":", 1)))
		if h is Vector3: out.append([t[2], h])
	return out

## a player's hand as THIS client sees it (my own = my rig's pose, others = their drawn hands)
func hand_pos(by: int, hand: int):
	if by == self_id():
		if world and world.player and world.player.has_method("get_pose"):
			return (world.player.get_pose()["left" if hand == 0 else "right"] as Transform3D).origin
		return null
	if _remotes.has(by): return (_remotes[by]._hands[clamp(hand, 0, 1)] as Node3D).global_position
	return null

## the grabber lets go by itself when its hand ends up far beyond the chain's reach (walked away, teleported)
func _tug_watch() -> void:
	for key in tugs.keys():
		var t: Array = tugs[key]
		if t[0] != self_id() or not _remotes.has(t[1]): continue
		var b = _remotes[t[1]].body
		var h = hand_pos(t[0], int(str(key).get_slice(":", 1)))
		if int(t[2]) >= 100:                                   # one of IRIS'S CABLES (bug pass 2 #2): she has no springs body
			var ir = _remotes[t[1]].iris
			if ir == null or not (h is Vector3) or (_remotes[t[1]]._head as Node3D).global_position.distance_to(h) > 1.6:
				tug(t[1], t[2], int(str(key).get_slice(":", 1)), false)
			continue
		if b == null or b.springs == null or not (h is Vector3):
			tug(t[1], t[2], int(str(key).get_slice(":", 1)), false); continue
		var j: Array = b.springs.joints(t[2])
		if not j.is_empty() and (j[0] as Vector3).distance_to(h) > 1.6:
			tug(t[1], t[2], int(str(key).get_slice(":", 1)), false)

## is anyone (me) holding a bit of `target`'s avatar with this hand?
func my_tug(hand: int):
	return tugs.get("%d:%d" % [self_id(), hand], null)

func send_air(on: bool) -> void:
	if not _accepted or on == _air_sent: return
	_air_sent = on
	air_up.rpc_id(1, on)

var _air_on := {}                  ## server: peer -> true while its body is in the air pose (air_up relays changes only)
@rpc("any_peer", "reliable")
func air_up(on: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or (on and not _rate_ok(id, "fx")): return
	# (bp-net-1116) relay CHANGES only: an "off" is never rate-dropped (it mustn't be lost), so a client repeating it was relayed
	# to every peer each time, uncounted — unbounded amplification that never tripped the flood kick. A real client sends
	# changes only (send_air), so this drops nothing it sends.
	if on == _air_on.has(id): return
	if on: _air_on[id] = true
	else: _air_on.erase(id)
	if _remotes.has(id): _remotes[id].set_air(on)
	for other in names.keys():
		if other != id: air_down.rpc_id(other, id, on)

@rpc("authority", "reliable")
func air_down(id: int, on: bool) -> void:
	if _remotes.has(id): _remotes[id].set_air(on)

## (wreset-1117) the world reset's BOOT baseline (which hook held which gun, each gun's load): once the world is built and has
## settled — the armory builds over several frames, so wait until it says so, then 10 s more. Server only (offline: on first use).
func _wreset_capture_soon() -> void:
	for i in 120:                                   # ≤ 10 min
		await get_tree().create_timer(5.0).timeout
		if wreset.captured: return
		var ar = world.get_node_or_null("Armory") if world else null
		if world and (ar == null or not ar.has_method("all_built") or ar.all_built()):
			await get_tree().create_timer(10.0).timeout
			if not wreset.captured and world: wreset.capture(world)
			return
