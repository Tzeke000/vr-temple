extends SceneTree
## (audit M2) the half-open attacker: N DTLS+ENet connections to the temple that NEVER authenticate. Each dropped one is
## re-opened at once (a cycling attacker), for --hold seconds. Prints one FLOOD {json} line: how many connections got
## through ENet, how long the server held each before dropping it, and how many it never dropped.
## godot --headless --path mp/authflood -s flood.gd -- --n=20 --port=7801 --hold=40 --cert=/path/temple_server.crt
var n := 20; var port := 7801; var hold := 40.0; var cert: X509Certificate
var slots := []          # [peer, opened_s, connected_s]
var held := []           # seconds from ENet-connected to dropped, per dropped connection
var opened := 0; var connected := 0; var t0 := 0.0; var max_live := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		if kv.size() < 2: continue
		match kv[0]:
			"n": n = int(kv[1])
			"port": port = int(kv[1])
			"hold": hold = float(kv[1])
			"cert": cert = X509Certificate.new(); cert.load(kv[1])
	t0 = _now()
	for i in n: slots.append(_open())

func _now() -> float: return Time.get_ticks_msec() / 1000.0

func _open() -> Array:
	var p := ENetMultiplayerPeer.new()
	p.create_client("127.0.0.1", port)
	p.host.dtls_client_setup("iris-temple", TLSOptions.client(cert))
	opened += 1
	return [p, _now(), -1.0]

func _process(_d: float) -> bool:
	var now := _now()
	for i in slots.size():
		var s: Array = slots[i]; var p: ENetMultiplayerPeer = s[0]
		p.poll()
		var st := p.get_connection_status()
		if st == MultiplayerPeer.CONNECTION_CONNECTED and s[2] < 0.0: s[2] = now; connected += 1
		elif st == MultiplayerPeer.CONNECTION_DISCONNECTED:
			if s[2] >= 0.0: held.append(now - s[2])
			p.close()
			slots[i] = _open() if now - t0 < hold else [null, 0.0, -2.0]
		elif st == MultiplayerPeer.CONNECTION_CONNECTING and now - s[1] > 10.0:   # never got an ENet slot: give up, retry
			p.close(); slots[i] = _open() if now - t0 < hold else [null, 0.0, -2.0]
	slots = slots.filter(func(s): return s[0] != null)
	max_live = max(max_live, slots.filter(func(s): return s[2] >= 0.0 and s[0].get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED).size())
	if now - t0 >= hold + 6.0 or (now - t0 >= hold and slots.is_empty()):
		var alive := slots.filter(func(s): return s[2] >= 0.0).size()
		held.sort()
		print("FLOOD " + JSON.stringify({"opened": opened, "connected": connected, "dropped": held.size(), "never_dropped": alive, "max_live": max_live,
			"held_max": held.back() if held.size() else -1.0, "held_p50": held[held.size() / 2] if held.size() else -1.0}))
		for s in slots: s[0].close()
		return true
	return false
