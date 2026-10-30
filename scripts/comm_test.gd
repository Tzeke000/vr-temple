extends Node
## TEST LISTENER for Iris's IN-EAR COMM (10-30, remote_avatar.gd comm mode). A headless desktop client joined to a local
## MP world (harness mp/comm.py drives Iris's bot: where she floats + a long tone through her real voice path).
## --nettest=comm --points="x,y,z,yaw,comm,db;…"  (comm 1|0 = Settings ▸ Audio "Iris in-ear comm", db = its volume)
## For each spot: settings applied (in memory), me placed + turned, 1.2 s to settle, then the Voice bus captured 1.5 s:
##   [commtest] P i at=x,y,z dist=… comm_setting=… comm_mode=… rms_l=… rms_r=… q=<queued frames> switch_m=…
## Only Iris talks in that world, so the Voice bus = her voice.
var net

func run(n) -> void:
	net = n
	var vb := AudioServer.get_bus_index("Voice")
	var cap := AudioEffectCapture.new(); cap.buffer_length = 3.0; AudioServer.add_bus_effect(vb, cap)
	var pts: PackedStringArray = Net.arg("points").split(";", false)
	for i in pts.size():
		var a: PackedStringArray = pts[i].split(",")
		if a.size() < 6: continue
		Settings.override("audio", "iris_comm", a[4].strip_edges() == "1")
		Settings.override("audio", "iris_comm_db", float(a[5]))
		var pl = net.world.player
		pl.global_position = Vector3(float(a[0]), float(a[1]), float(a[2]))
		pl._yaw = float(a[3]); pl._apply_look()
		await get_tree().create_timer(1.2).timeout
		cap.clear_buffer()
		await get_tree().create_timer(1.5).timeout
		var fr := cap.get_buffer(cap.get_frames_available())
		var rl := 0.0; var rr := 0.0
		for f in fr: rl += f.x * f.x; rr += f.y * f.y
		var ira = net.iris_remote()
		var d := -1.0; var mode := false; var q := -1
		if ira:
			var cam := get_viewport().get_camera_3d()
			d = (cam.global_position if cam else pl.global_position).distance_to(ira._head.global_position)
			mode = ira.comm_on
			var pb = ira._speaker.audio_stream_playback_opus if ira._speaker else null
			q = pb.queue_length_frames() if pb else -1
		if ira: print("[commtest] info P %d volume_db %.2f att_model %d pan %.2f" % [i, ira.voice.volume_db, ira.voice.attenuation_model, ira.voice.panning_strength])
		print("[commtest] P %d at=%s dist=%.2f comm_setting=%s comm_mode=%s rms_l=%.5f rms_r=%.5f q=%d switch_m=%.2f roster=%s" % [i,
			a.slice(0, 3), d, a[4], mode, sqrt(rl / max(fr.size(), 1)), sqrt(rr / max(fr.size(), 1)), q,
			ira.comm_switch_m() if ira else -1.0, ",".join(PackedStringArray(net.iris_comm_to.map(func(x): return str(x))))])
	print("[commtest] done")
