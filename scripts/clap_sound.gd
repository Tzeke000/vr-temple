class_name ClapSound
## A palm-slap made in code (no audio asset): a short noise burst with a fast decay and a
## low "body" thump under it. Cached after first build.
static var _cached: AudioStreamWAV

static func stream() -> AudioStreamWAV:
	if _cached: return _cached
	var rate := 22050
	var n := int(rate * 0.12)
	var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 42
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lp + 0.35 * (noise - lp)                  # soften the hiss a little
		var s := lp * exp(-t * 55.0) * 0.9 + sin(TAU * 140.0 * t) * exp(-t * 40.0) * 0.35
		data.encode_s16(i * 2, int(clamp(s, -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
	_cached = w
	return w

static func play_at(parent: Node, at: Vector3, strength: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(); p.bus = "SFX"
	p.volume_db = linear_to_db(clamp(strength, 0.15, 1.0))
	p.pitch_scale = randf_range(0.92, 1.08)
	parent.add_child(p); p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)
