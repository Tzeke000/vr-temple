extends Node
## ArtNet — autoload. ART-NET IN (research dj_set §4): real lighting software (QLC+ on the DJ's PC) drives the stage.
## QLC+ sends ArtDmx to 127.0.0.1:6454 (universe 0 = QLC+ "Universe 1"); this listens (only when Settings ▸ Audio ▸
## "Art-Net in" is on), keeps the latest 512 slots, and while frames keep coming the stage show uses them instead of its
## own engine. The DJ's machine also shares the patch's 108 channels with everyone (~25 Hz through the server), so the
## whole crowd sees the same lights. Packet: "Art-Net\0" · OpCode 0x5000 (LE) · ProtVer 14 (BE) · Sequence · Physical ·
## SubUni · Net · Length (BE) · data (from byte 18).
## PATCH (1-based DMX addresses, matching the QLC+ files in D:\IrisDeliver\VR\QLC+):
##   moving heads 1-10 : 8 ch each from 1   — pan, tilt, dimmer, red, green, blue, strobe, zoom
##   lasers 1-4        : 6 ch each from 81  — dimmer, pattern, red, green, blue, speed
##   stage             : 14 ch from 105     — master, wall mode, wall brightness, CONTROL (≥128 = QLC+ drives; lower = my engine)
##                                          then THE DESK (Zeke 10-23), steering my music-reactive engine — 0 = automatic:
##                                          109 look · 110 colour preset · 111 hue · 112 strobe · 113 laser pattern ·
##                                          114 move speed · 115 dimmer · 116 strobe hit · 117 DROP · 118 reactivity
const PORT := 6454
const USED := 118
var dmx := PackedByteArray()          # 512 slots, index 0 = DMX address 1
var last_rx := -100.0                 # engine time of the last frame (local or shared)
var source := ""                      # "local" (my QLC+) | "shared" (the DJ's, via the server)
var _udp := PacketPeerUDP.new()
var _listening := false
var _share_t := 0.0
var frames := 0

func _ready() -> void:
	dmx.resize(512)
	Settings.changed.connect(func(s, k, v): if s == "audio" and k == "artnet_in": _set_listen(bool(v)))
	_set_listen(bool(Settings.get_value("audio", "artnet_in")) or Net.arg("artnet") != "")

func _set_listen(on: bool) -> void:
	if on == _listening: return
	if on:
		var err := _udp.bind(PORT, "127.0.0.1" if Net.arg("server") != "" else "*")   # the server: its own QLC+ only
		_listening = err == OK
		print("[artnet] %s" % ("listening on UDP %d" % PORT if _listening else "COULDN'T bind UDP %d (error %d) — is another program holding it?" % [PORT, err]))
	else:
		_udp.close(); _listening = false

func listening() -> bool:
	return _listening

func active() -> bool:
	return Time.get_ticks_msec() / 1000.0 - last_rx < 2.0

## a slot by 1-based DMX address (0..1)
func ch(addr: int) -> float:
	return dmx[addr - 1] / 255.0 if addr >= 1 and addr <= 512 else 0.0

func _process(delta: float) -> void:
	if _listening:
		while _udp.get_available_packet_count() > 0:
			var p := _udp.get_packet()
			var ip := _udp.get_packet_ip()
			if not _trusted(ip): continue          # this PC or the home LAN only
			_parse(p)
	# THE SERVER's own QLC+ (in the game box, Zeke 10-23: "for the world, not from my PC") → everyone —
	# unless a DJ/host is sharing their own desk right now (theirs wins; two sources flickered the rig 50×/s)
	if source == "local" and active() and Net.is_server and Net.online() and Time.get_ticks_msec() / 1000.0 - _last_shared > 2.0:
		_share_t += delta
		if _share_t >= 0.04:
			_share_t = 0.0
			_down.rpc(dmx.slice(0, USED))
	# share my QLC+ frames with everyone while I'm the DJ (or offline: nothing to share)
	elif source == "local" and active() and Net.online() and not Net.is_server:
		_share_t += delta
		if _share_t >= 0.04:
			_share_t = 0.0
			_up.rpc_id(1, dmx.slice(0, USED))

## QLC+ sends from whichever network adapter its output line is on (on Zeke's PC line 0 was the TAILSCALE adapter,
## 100.x — tested 10-23), so trust this machine's own addresses + private ranges, nothing else
var _mine := {}
func _trusted(ip: String) -> bool:
	if _mine.is_empty():
		for a in IP.get_local_addresses(): _mine[a] = true
	return _mine.has(ip) or ip.begins_with("127.") or ip.begins_with("192.168.") or ip.begins_with("10.") or ip == "::1"

func _parse(p: PackedByteArray) -> void:
	if p.size() < 18 or p.slice(0, 8).get_string_from_ascii() != "Art-Net": return
	var op := p[8] | (p[9] << 8)
	if op != 0x5000: return
	var uni := p[14] | ((p[15] & 0x7F) << 8)
	if uni != 0: return
	var n: int = min((p[16] << 8) | p[17], p.size() - 18, 512)
	for i in n: dmx[i] = p[18 + i]
	last_rx = Time.get_ticks_msec() / 1000.0; _last_local = last_rx; source = "local"; frames += 1

@rpc("any_peer", "unreliable_ordered")
func _up(d: PackedByteArray) -> void:
	if not Net.is_server or d.size() != USED: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "dmx"): return
	if DJ.dj_peer != who and not Net.admins.has(who): return               # the DJ (or a host) runs the lights
	_apply_shared(d)
	for other in Net.names.keys(): if other != who: _down.rpc_id(other, d)

@rpc("authority", "unreliable_ordered")
func _down(d: PackedByteArray) -> void:
	if d.size() == USED and Time.get_ticks_msec() / 1000.0 - _last_local > 2.0: _apply_shared(d)   # my own desk wins while it runs

var _last_shared := -100.0
var _last_local := -100.0
func _apply_shared(d: PackedByteArray) -> void:
	_last_shared = Time.get_ticks_msec() / 1000.0
	for i in USED: dmx[i] = d[i]
	last_rx = _last_shared
	source = "shared"

func status() -> Dictionary:
	return {"listening": _listening, "active": active(), "source": source, "frames": frames, "first_16": Array(dmx.slice(0, 16)),
		"stage_105_118": Array(dmx.slice(104, 118))}
