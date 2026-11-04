extends Node
## Net — autoload. ENet multiplayer for the temple.
##   Dedicated server:  VRIris --server [--port=7777]          (headless on iris-home, no local player)
##   Client:            VRIris --join=HOST[:PORT] [--code=XXXX] (or the Multiplayer tab in Settings)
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
const IN_USE := "invite already in use"   ## (audit M3) one live session per invite; the client keeps retrying (stale drop)
const ALLOWED_ACTIONS := ["stage_on", "stage_off", "drop_test", "reset_cans", "make_day", "make_night", "chess_reset", "water_refill", "slime_reset", "prop_storm", "lanes_test", "ragdoll_reset", "car_hoist", "car_reset"]
const HOST_ONLY := ["make_day", "make_night", "prop_storm"]
const ALLOWED_KINDS := ["vr", "desktop", "bot", "none"]
## token buckets: kind -> [per_second, burst]. Sustained flooding past these = kicked.
const RATES := {"pose": [40.0, 60.0], "voice": [90.0, 140.0], "ctrl": [12.0, 24.0], "action": [4.0, 8.0], "hello": [0.5, 3.0], "kick": [1.0, 3.0], "stroke": [30.0, 60.0], "arms": [15.0, 30.0],
	"props": [25.0, 50.0], "slime": [80.0, 160.0], "water": [12.0, 24.0], "music": [70.0, 120.0], "grab": [10.0, 20.0],
	"dmx": [30.0, 60.0], "shots": [10.0, 20.0], "claim": [12.0, 24.0], "bow": [20.0, 40.0], "fx": [8.0, 16.0],
	"web": [10.0, 20.0], "gun": [8.0, 16.0], "thrust": [8.0, 16.0], "ragdoll": [40.0, 70.0], "blade": [10.0, 20.0]}     ## props/slime used to share "pose" (30 Hz) ⇒ carrying anything for ~20 s got you KICKED (10-23)
var _buckets := {}              ## server: peer_id -> {kind: [tokens, last_ts]}
var _strikes := {}              ## server: peer_id -> flood strikes

var world: Node                 ## set by world.gd
var powers: Node                ## POWERS (powers.gd, 10-25): /root/Net/Powers — superpower picks, grants, web sync
var is_server := false
var status := "offline"
var names := {}                 ## peer_id -> display name (accepted players only)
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
	var pr := Node.new(); pr.set_script(load("res://scripts/perf_report.gd")); pr.name = "PerfReport"; add_child(pr)   # (perf-1104) opt-in reports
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
const CODE_FILE := "VR Iris - send this code to Zeke.txt"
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
static func unreachable_text(pub: String, ok_tag: String) -> String:
	if pub == "": return "couldn't reach the server"
	if ok_tag != tunnel_tag(pub):
		return "waiting for Zeke to approve your key — send Zeke the code in \"%s\" on your desktop (it starts %s…)" % [CODE_FILE, pub.left(6)]
	return "the private network is set up, but the temple isn't answering (it may be offline)"

static func tunnel_tag(pub: String) -> String:
	return pub.sha256_text().left(16)               # (not the key itself: settings.cfg gets copied into bug reports)

func _unreachable() -> String:
	return unreachable_text(tunnel_pub, str(Settings.get_value("net", "tunnel_ok")))

## join.txt's first line → "host[:port]" ("" if it isn't one: letters, digits, . - only, port 1-65535)
var join_file := ""
static func clean_join(t: String) -> String:
	var l := t.strip_edges().get_slice("\n", 0).strip_edges()
	var rx := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$")
	if rx.search(l) == null: return ""
	if ":" in l and (int(l.get_slice(":", 1)) < 1 or int(l.get_slice(":", 1)) > 65535): return ""
	return l

## --nettest: headless smoke test for a client. Reports what it sees, toggles the stage, quits.
func _self_test() -> void:
	await get_tree().create_timer(3.0).timeout
	for id in _remotes: print("[nettest] sees %s at %s as %s (body ready %s)" % [_remotes[id].display_name, _remotes[id]._head.global_position, looks.get(id, ["?"])[0], _remotes[id].body != null and _remotes[id].body.ready_ok])
	if arg("nettest").begins_with("bee"):     # the Bee warrior avatar + secondary motion (avatar_fx_test.gd)
		var bt := Node.new(); bt.set_script(load("res://scripts/avatar_fx_test.gd")); add_child(bt)
		await bt.run(self, arg("nettest"))
	if arg("nettest") == "citybig":          # THE BIG CITY (10-29): districts, donut, cranes, train (city_big_test.gd)
		var ct := Node.new(); ct.set_script(load("res://scripts/city_big_test.gd")); add_child(ct)
		await ct.run(self, arg("nettest"))
	if arg("nettest").begins_with("web"):     # POWERS: web slinging + the city (power_test.gd)
		var wt := Node.new(); wt.set_script(load("res://scripts/power_test.gd")); add_child(wt)
		await wt.run(self, arg("nettest"))
	if arg("nettest") == "comm":             # (10-30) Iris's in-ear comm: levels at a list of spots (comm_test.gd, mp/comm.py)
		var ctn := Node.new(); ctn.set_script(load("res://scripts/comm_test.gd")); add_child(ctn)
		await ctn.run(self)
	if arg("nettest") == "listen":
		if arg("at") != "":
			var a := arg("at").split(","); world.player.global_position = Vector3(float(a[0]), float(a[1]), float(a[2]))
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
		var at := Transform3D(Basis(), Vector3(3, 1.2, 4))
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
		pl.global_position = sc.global_position + Vector3(0, 0.15, 0)
		await get_tree().create_timer(1.5).timeout
		print("[nettest] STRENGTH scale reads %.1f kg with me on it (feet y %.2f)" % [sc.total_kg(), pl.global_position.y])
		pl.global_position = sc.global_position + Vector3(0, 0.1, 2.5)
		for pid in ["pp_crate_0", "pp_boulder"]:
			var p = Props._props[pid]
			pl.global_position = p.global_position + Vector3(0, 0.2, 1.2); pl._yaw = 0.0; pl._pitch = -0.3; pl._apply_look()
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
		Build.spawn("box", Transform3D(Basis(), Vector3(3, 0.2, 4)))
		await get_tree().create_timer(0.6).timeout
		var bid: String = Build.pieces.keys().back()
		Build.op("edit", {"id": bid, "fixed": true, "scale": Vector3(1.6, 1.4, 1.6)})
		await get_tree().create_timer(1.5).timeout
		var seat_top: float = Build._nodes[bid].global_position.y + 0.21
		pl.global_position = Vector3(3, 0.0, 5.0); pl._yaw = 0.0; pl._pitch = -0.95; pl._apply_look()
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
		var rows: Array = load("res://scripts/prop_audit.gd").audit()
		var bad := rows.filter(func(r): return r.misfit)
		for r in bad: print("[propfit] MISFIT %s (%s %s) centre %.3f m size ×(%.2f, %.2f, %.2f)" % [r.id, r.kind, r.model.get_file(), r.centre_m, r.ratio.x, r.ratio.y, r.ratio.z])
		print("[propfit] %s F1 every prop's visible shape = its collision shape — %d checked, %d misfits" % ["PASS" if bad.is_empty() else "FAIL", rows.size(), bad.size()])
		var sh: Array = load("res://scripts/prop_audit.gd").audit_shards()
		var sbad := sh.filter(func(r): return r.bad)
		for r in sbad: print("[propfit] SHARDBOX %s (%s) %.2f× its collider" % [r.id, r.model.get_file(), r.ratio])
		print("[propfit] %s F2 a breakable's shard box never exceeds its collider (no giant shards) — %d breakables, %d too big" % ["PASS" if sbad.is_empty() else "FAIL", sh.size(), sbad.size()])
		get_tree().quit(); return
	if arg("nettest") == "climb":          # walk to the wall, climb to the top
		var pl = world.player; var pg = world.get_node("PhysicsPlayground")
		var wall: Vector3 = pg.to_global(Vector3(-0.5, 0, -4.2) + Vector3(0, 0, 1.0))
		var face: Vector3 = pg.to_global(Vector3(-0.5, 0, -4.2)) - wall
		pl.global_position = wall; pl._yaw = atan2(-face.x, -face.z); pl._apply_look()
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
			pl.global_position = Vector3(3.0 + 1.5 * sin(t * 1.3), 0.0, 6.0)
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
			if pl.global_position.distance_to(tgt) < 0.5: tgt = Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-6, 16))
			var d: Vector3 = (tgt - pl.global_position); d.y = 0
			pl.global_position += d.normalized() * 3.0 / 90.0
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
		pl.global_position = world.TABLE_POS + Vector3(-0.3, 0, -1.0)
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

## ---------- CLI ----------
static func arg(name_: String) -> String:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a == "--" + name_: return "1"
		if a.begins_with("--" + name_ + "="): return a.split("=", true, 1)[1]
	return ""

## ---------- server ----------
func start_server(port := DEFAULT_PORT) -> int:
	if _cfg.load(SERVER_CFG) != OK or not _cfg.has_section_key("access", "join_code"):
		_cfg.set_value("access", "join_code", _new_code())
		_cfg.set_value("access", "allowed_names", PackedStringArray())
		_cfg.save(SERVER_CFG)
	if not _cfg.has_section_key("access", "admin_code"):
		_cfg.set_value("access", "admin_code", _new_code() + _new_code())
		_cfg.save(SERVER_CFG)
	_join_code = str(_cfg.get_value("access", "join_code"))
	_admin_code = str(_cfg.get_value("access", "admin_code"))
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
	_lock_down_multiplayer()
	is_server = true
	if arg("loadstats") != "": _loadstats.call_deferred()
	_watch_cfg.call_deferred()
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
		sm.auth_timeout = AUTH_TIMEOUT_S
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
		n += 3; await get_tree().create_timer(0.1).timeout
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
const AUTH_VERSION := 1
const VERSION_MISMATCH := "version mismatch"
const AUTH_MAX_BYTES := 2048
var _authed := {}               ## server: peer_id -> the accepted hello, waiting for the engine to admit the peer
var _auth_done := {}            ## server: peer_id -> true once its hello was decided (accepted or refused)

func _hello_payload() -> PackedByteArray:
	return var_to_bytes({"v": AUTH_VERSION, "name": str(Settings.get_value("profile", "name")), "code": str(Settings.get_value("net", "join_code")),
		"kind": _rig_kind(), "admin_code": str(Settings.get_value("net", "admin_code")), "avatar": _public_avatar(),
		"h": float(Settings.get_value("profile", "height_m")), "arm": _my_arm_scale()})

func _on_peer_authenticating(id: int) -> void:
	var sm := multiplayer as SceneMultiplayer
	if is_server:
		print("[net] peer %d connecting (authenticating, %.0fs to say hello)" % [id, AUTH_TIMEOUT_S]); return
	if id != 1: return
	_set_status("connected — saying hello…")
	sm.send_auth(1, _hello_payload())
	sm.complete_auth(1)             # (the server is already proven by the pinned DTLS cert)

func _on_peer_auth_failed(id: int) -> void:
	if is_server:
		if not _auth_done.has(id): print("[net] SECURITY drop %d: no hello within %.0fs" % [id, AUTH_TIMEOUT_S])
		_forget_pending(id)
	elif id == 1 and not _refused:
		_set_status("the server didn't finish the handshake (older/newer version?)")

func _forget_pending(id: int) -> void:
	_authed.erase(id); _auth_done.erase(id)
	if not names.has(id):
		_peer_key.erase(id); _last_seen.erase(id); _buckets.erase(id); _flood.erase(id); _strikes.erase(id)

## the engine's auth callback: client = the server's answer; server = the hello itself (decided ONCE per peer)
func _on_auth(id: int, data: PackedByteArray) -> void:
	var sm := multiplayer as SceneMultiplayer
	if not is_server:
		if id != 1 or data.size() > AUTH_MAX_BYTES: return
		var r = bytes_to_var(data)
		if r is Array and r.size() == 2 and str(r[0]) == "rejected": rejected(str(r[1]))
		return
	if _auth_done.has(id): return
	_auth_done[id] = true
	var h = bytes_to_var(data) if data.size() <= AUTH_MAX_BYTES else null    # (never with objects)
	if h is Dictionary and h.get("v") is int and int(h.v) != AUTH_VERSION:   # (client-1031) an older/newer game: say so
		print("[net] reject %d: version %d (this server speaks %d)" % [id, int(h.v), AUTH_VERSION])
		_auth_reject(id, "%s: the temple runs v%d" % [VERSION_MISMATCH, AUTH_VERSION]); return
	var ok: bool = h is Dictionary and int(h.get("v", 0)) == AUTH_VERSION
	for k in ["name", "code", "kind", "admin_code", "avatar"]: ok = ok and h.get(k) is String
	for k in ["h", "arm"]: ok = ok and (h.get(k) is float or h.get(k) is int)
	if not ok:
		print("[net] SECURITY reject %d: malformed hello (%d bytes)" % [id, data.size()])
		_auth_reject(id, "bad request"); return
	var res := _check_hello(id, h.name, h.code, h.kind, h.admin_code, h.avatar, float(h.h), float(h.arm))
	if res.has("why"): _auth_reject(id, res.why); return
	_authed[id] = res
	sm.complete_auth(id)            # the engine admits the peer → _on_peer_connected → _admit

func _auth_reject(id: int, reason: String) -> void:
	var sm := multiplayer as SceneMultiplayer
	sm.send_auth(id, var_to_bytes(["rejected", reason]))
	await get_tree().create_timer(0.5).timeout   # let the reason arrive first
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp and not names.has(id) and mp.get_peer(id): mp.disconnect_peer(id)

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
	_last_seen[id] = Time.get_ticks_msec() / 1000.0
	var admin: bool = a.admin
	if admin: admins[id] = true                       # (before the look: only admins may share an avatar, audit M1)
	var nk := clean_nick(str(a.get("asked", "")), name_, _taken_names(id), _owner_names() + _invite_names(name_))
	if nk != "": nicks[id] = nk
	looks[id] = _with_nick(id, _clean_look(a.avatar, a.h, id, a.arm))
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
	Props.send_snapshot_to(id)
	for key in tugs: tug_down.rpc_id(id, tugs[key][0], tugs[key][1], tugs[key][2], int(str(key).get_slice(":", 1)), true)
	powers.send_all_to(id)             # who has which superpower + webs that are on right now (powers.gd)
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
	if reason.begins_with(VERSION_MISMATCH):              # (client-1031) say what to DO (the auto-updater, open list §D, will act on it)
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
	_ensure_remote(id, names[id]).push_pose(u[4], u[1], u[2], u[3], u[5], u[6], u[7], u[8])   # the server keeps a copy too
	for other in names.keys():
		if other != id: peer_pose.rpc_id(other, id, pk)

@rpc("authority", "unreliable_ordered")
func peer_pose(id: int, pk: PackedByteArray) -> void:
	if not _remotes.has(id): return
	var u := PosePack.unpack(pk)
	if u[0]: _remotes[id].push_pose(u[4], u[1], u[2], u[3], u[5], u[6], u[7], u[8])

@rpc("any_peer", "reliable")
func request_action(action: String, data: Dictionary) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action"): return
	if not action in ALLOWED_ACTIONS or data.size() > 1: return
	if data.has("head") and not (data["head"] is Transform3D and _xf_ok(data["head"])): return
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
				world.daynight.sync_phase(tgt)                       # glides ~30 s (10-26: nothing snaps)
				if is_server: daytime.rpc(tgt)
		"drop_test", "reset_cans", "lanes_test", "ragdoll_reset":
			var ps = world.get_node_or_null("PhysicsPlayground") if world else null
			if ps: ps.call(action)
		"prop_storm":                      # host diagnostics: every server-owned prop hops at once (sync stress test)
			for id in Props._props:
				var sp = Props._props[id]
				if sp.owner_peer == 1 and not sp.freeze and not sp.get_meta("broken", false) and sp.mass < 60.0:
					sp.apply_central_impulse(Vector3(randf_range(-0.5, 0.5), 3.5, randf_range(-0.5, 0.5)) * sp.mass)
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
	else: teleport_go.rpc_id(sender, to, r.at, r.face)

@rpc("authority", "reliable")
func teleport_go(to: String, at: Vector3, face: Vector3) -> void:
	if not at.is_finite() or at.length() > PosePack.MAX_RANGE: return
	var ds = world.get_node_or_null("Destinations") if world else null
	if ds: ds.go(to, at, face)

## the server's (newest) copy of a peer's head — what it believes, not what the peer claims now
func _remote_head(id: int) -> Vector3:
	var ra = _remotes.get(id)
	if ra == null or ra._buf.is_empty(): return Vector3.INF
	return (ra._buf.back()[1] as Transform3D).origin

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
func _clean_look(avatar: String, h: float, id := 0, arm := 1.0) -> Array:
	# "iris_eye" is MY body — only the peer whose INVITE name is Iris may wear it
	if avatar.begins_with("iris_eye"):
		var me_ok: bool = id != 0 and str(names.get(id, "")) == "Iris"
		var col := avatar.trim_prefix("iris_eye").trim_prefix(":")
		if col != "" and not (col.length() == 7 and col.begins_with("#") and Color.html_is_valid(col)): col = ""
		return [("iris_eye" + (":" + col if col != "" else "")) if me_ok else "", 1.7, 1.0]
	h = clamp(h if is_finite(h) else 1.7, 1.0, 2.3)
	arm = clampf(arm if is_finite(arm) else 1.0, 0.85, 1.15)          # = AvatarBody.arm_scale_for's range
	if AvatarShare.is_shared(avatar):
		# someone's own avatar, shared VRChat-style (avatar_share.gd): only its uploader may wear it
		var pr := AvatarShare.parse(avatar)
		var fb: String = pr[1] if pr[1] in AvatarBodyList.ids() else ""
		if pr[0] == "": return [fb, h, arm]
		if is_server and id != 0 and not AvatarShare.server_on_look(id, avatar, str(names.get(id, ""))): return [fb, h, arm]
		return ["u:%s:%s" % [pr[0], fb], h, arm]
	var ok := avatar in AvatarBodyList.ids()
	return [avatar if ok else "", h, arm]

## Changed avatar/height in Settings while online.
func send_look() -> void:
	if _accepted: update_look.rpc_id(1, _public_avatar(), float(Settings.get_value("profile", "height_m")), _my_arm_scale())

func _my_arm_scale() -> float:
	var v = Settings.get_value("profile", "arm_scale")
	return float(v) if v != null else 1.0

## a look onto a remote ([avatar, height] from an older server, [avatar, height, arm_scale] now)
static func apply_look(ra: Node, look: Array) -> void:
	ra.set_look(look[0], look[1], float(look[2]) if look.size() > 2 else 1.0)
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
	return look + [str(nicks[id])] if nicks.has(id) else look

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
func update_look(avatar: String, height_m: float, arm := 1.0) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or not _rate_ok(id, "action") or avatar.length() > 128: return
	looks[id] = _with_nick(id, _clean_look(avatar, height_m, id, arm))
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
	if on: sits[id] = xf
	else: sits.erase(id)
	if _remotes.has(id): _remotes[id].set_seat(on, xf)
	for other in names.keys():
		if other != id: peer_sit.rpc_id(other, id, on, xf)

@rpc("authority", "reliable")
func peer_sit(id: int, on: bool, xf: Transform3D) -> void:
	if on: sits[id] = xf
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
	if is_server and names.has(id):
		print("[net] %s left" % names[id])
		if str(names[id]) == "Iris":
			iris_gun_on = false
			if iris_comm_to != ["*"]: iris_comm_to = ["*"]; iris_comm_down.rpc(iris_comm_to)   # her next body starts open again
		names.erase(id)
		looks.erase(id); nicks.erase(id)
		admins.erase(id)
		sits.erase(id)
		Props.reclaim_from(id)
		Slimes.reclaim_from(id)
		if DJ.dj_peer == id: DJ.dj_peer = 0; DJ.current_dj = 0; DJ._dj_is.rpc(0)
		_drop_tugs_of(id, true)
		powers.peer_gone(id)
		_remove_remote(id)
		player_left.rpc(id)
		roster_changed.emit()
	_buckets.erase(id); _strikes.erase(id); _flood.erase(id); _peer_key.erase(id); _last_seen.erase(id); _authed.erase(id); _auth_done.erase(id)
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
	if _pose_trace: _trace_send(p["head"].origin)
	pose.rpc_id(1, PosePack.pack(p["head"], p["left"], p["right"], sim_t, p.get("curl", Vector4(0.15, 0.15, 0.15, 0.15)), p.get("fbt", {}), p.get("gest", [0, 0]),
		(p["head"].origin.y - float(p["floor"])) if p.has("floor") else -1.0))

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

@rpc("any_peer", "reliable")
func air_up(on: bool) -> void:
	if not is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not names.has(id) or (on and not _rate_ok(id, "fx")): return
	if _remotes.has(id): _remotes[id].set_air(on)
	for other in names.keys():
		if other != id: air_down.rpc_id(other, id, on)

@rpc("authority", "reliable")
func air_down(id: int, on: bool) -> void:
	if _remotes.has(id): _remotes[id].set_air(on)
