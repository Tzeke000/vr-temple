## WHO'S ONLINE, CLIENT HALF (presence-1128) — the #191 Client's Friends panel asks the temple who is in the world.
## One short DTLS connection on the temple's own port (pinned cert, same as a join), one OP_WHO in SceneMultiplayer's auth step,
## one OP_ONLINE back; the server closes it. Interface: /data/projects/vr_iris/hub9d_look/presence_api.md.
##   var r: Dictionary = await Presence.ask(self)   →  {"you", "now", "players": [{"name", "since", "where"}]}  or  {"error": text}
extends RefCounted

const Core := preload("res://scripts/updater/update_core.gd")
const TIMEOUT_MS := 8000

## empty host/port/code = the game's own (Settings net/*: join.txt + invite.txt beside the exe). Never two asks at once.
static func ask(node: Node, host := "", port := 0, code := "") -> Dictionary:
	var S := node.get_node_or_null("/root/Settings")
	if host == "" and S: host = str(S.get_value("net", "address"))
	if port == 0 and S: port = int(S.get_value("net", "port"))
	if code == "" and S: code = str(S.get_value("net", "join_code"))
	if host == "" or port <= 0: return {"error": "no temple address"}
	var net := node.get_node_or_null("/root/Net")
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(host, port) != OK: return {"error": "can't reach the temple"}
	if net == null or net._secure_client(peer) != OK: peer.close(); return {"error": "no pinned temple certificate"}
	var mp := SceneMultiplayer.new()
	mp.allow_object_decoding = false
	mp.auth_timeout = 0
	var r := {}
	mp.auth_callback = func(id: int, data: PackedByteArray) -> void:
		if id != 1 or not Core.is_lane(data) or data.size() > 65536: return
		var txt := data.slice(5).get_string_from_utf8()
		if data[4] == Core.OP_ONLINE:
			var j = JSON.parse_string(txt)
			r.merge(j if j is Dictionary and j.get("players") is Array else {"error": "the temple sent a bad answer"})
		elif data[4] == Core.OP_ERROR:
			r["error"] = "this temple doesn't show who's online yet" if txt == "no hello" else txt.left(200)
	mp.peer_authenticating.connect(func(id: int) -> void:
		if id == 1: mp.send_auth(1, Core.lane_packet(Core.OP_WHO, JSON.stringify({"code": code, "proto": Core.LANE_PROTO}).to_utf8_buffer())))
	mp.multiplayer_peer = peer
	var t0 := Time.get_ticks_msec()
	while r.is_empty() and Time.get_ticks_msec() - t0 < TIMEOUT_MS and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		mp.poll()
		await node.get_tree().process_frame
	peer.close()
	return r if not r.is_empty() else {"error": "can't reach the temple"}
