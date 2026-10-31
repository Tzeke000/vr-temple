extends Node

var audioplayeropus = null
var audiostreamopus : AudioStreamOpus = null
var audio_stream_playback_opus : AudioStreamPlaybackOpus = null

# Consider looking at netem for simulating network traffic
# https://man7.org/linux/man-pages/man8/tc-netem.8.html

#frametimems = opusframesize*1000.0/opusframesize
var audioserveroutputlatency = AudioServer.get_output_latency()
@export var audio_buffer_lag_time_target = 0.6
@export var audio_buffer_lag_time_target_tolerance = 0.35

const asciiopenbrace = 123 # "{".to_ascii_buffer()[0]
const asciiclosebrace = 125 # "}".to_ascii_buffer()[0]
var lenchunkprefix = 2
var opusstreamcount = 0
var inopusstream = false
var opusframecount = 0
var opusframesize = 960
const Noutoforderqueue = 4
const Npacketinitialbatching = 2
var outoforderchunkqueue = [ ]
var opusframequeuecount = 0

var playbackpausedonmark = false

var lastemittedaudiobufferpitchscale = 1.0
var runninglagtimeminimum = -1.0

## CATCH-UP WITHOUT A PITCH SHIFT (VR Iris 10-31, open list 10-29: "your voice pitches UP when my game catches up after a
## stall"). Stock TwoVoIP drained a backlog by playing at pitch_scale 1.4 (a fifth higher, ~2 s after a 1 s hitch) and
## stretched a short buffer at 0.7. Now the decoder is only fed up to the lag target; packets past that wait here, and when
## the whole lag (decoded + held + output latency) goes past target + tolerance the OLDEST held packets are dropped back to
## the target — the listener skips the stale audio and hears the talker live again, at the talker's own pitch.
var held_packets = [ ]           # [packet, fec] in play order, not yet decoded
var dropped_frames = 0           # audio frames dropped for latency (stats / tests)

func pending_frames() -> int:
	return held_packets.size()*opusframesize

func _lag_time(with_held: bool) -> float:
	var n = audio_stream_playback_opus.queue_length_frames() + (pending_frames() if with_held else 0)
	return audioserveroutputlatency + n*1.0/audiostreamopus.opus_sample_rate

func _push(packet, fec):
	if playingrecording:
		audio_stream_playback_opus.push_opus_packet(packet, lenchunkprefix, fec)
		return
	held_packets.push_back([packet, fec])
	_feed()

## decode held packets until the decoder holds the lag target (one frame of headroom: physics ticks are ~11 ms)
func _feed():
	var frametime = opusframesize*1.0/audiostreamopus.opus_sample_rate
	while held_packets.size() > 0 and _lag_time(false) < audio_buffer_lag_time_target + frametime \
			and opusframesize <= audio_stream_playback_opus.available_space_frames():
		var hp = held_packets.pop_front()
		audio_stream_playback_opus.push_opus_packet(hp[0], lenchunkprefix, hp[1])

## past the latency bound: drop the oldest held audio back down to the target (never while waiting to start). Once per
## physics tick, not per packet: a stall's backlog arrives in one frame, and trimming mid-burst left its tail on top
func _trim():
	if playbackpausedonmark or held_packets.is_empty():
		return
	if _lag_time(true) <= audio_buffer_lag_time_target + audio_buffer_lag_time_target_tolerance:
		return
	var n = 0
	while held_packets.size() > 0 and _lag_time(true) > audio_buffer_lag_time_target:
		held_packets.pop_front()
		n += 1
	dropped_frames += n*opusframesize
	print("voip catch-up: dropped ", n, " old frames (", n*opusframesize*1000/audiostreamopus.opus_sample_rate, " ms) for latency")

## the stream ends / restarts: everything held goes to the decoder first (what won't fit is dropped, oldest first)
func _flush_held():
	while held_packets.size() > 0:
		if opusframesize > audio_stream_playback_opus.available_space_frames():
			dropped_frames += pending_frames()
			held_packets.clear()
			break
		var hp = held_packets.pop_front()
		audio_stream_playback_opus.push_opus_packet(hp[0], lenchunkprefix, hp[1])


func _ready():
	audioplayeropus = get_parent().findaudioplayer() if get_parent().has_method("findaudioplayer") else get_parent()
	if audioplayeropus.has_method("set_stream"):
		audiostreamopus = AudioStreamOpus.new()
		audioplayeropus.set_stream(audiostreamopus)
	else:
		audioplayeropus = null
		assert(false, "Audiostream player not found!")


func setrecopusvalues(opus_sample_rate, opus_channels):
	if not audioplayeropus.playing or audiostreamopus.opus_sample_rate != opus_sample_rate or audiostreamopus.opus_channels != opus_channels:
		prints(":newplay: ", audioplayeropus.playing, audiostreamopus.opus_sample_rate, opus_sample_rate, audiostreamopus.opus_channels, opus_channels)
		audiostreamopus.opus_sample_rate = opus_sample_rate
		audiostreamopus.opus_channels = opus_channels
		audioplayeropus.play()  # creates a new playback
		audio_stream_playback_opus = audioplayeropus.get_stream_playback()
		set_sinewave_out(sinewaveoutmode)
		# begins in a paused state
		# audio_stream_playback_opus.mark_end_opus_stream(false)
		playbackpausedonmark = true
		pausereached = false

func unpausewhenbufferready():
	assert (playbackpausedonmark)
	var bufferlengthtime = _lag_time(true)
	if bufferlengthtime > audio_buffer_lag_time_target:
		audio_stream_playback_opus.mark_end_opus_stream(true)
		playbackpausedonmark = false
		runninglagtimeminimum = bufferlengthtime

func external_end_stream():
	if inopusstream:
		print(":externally ending the stream at cutout")
		receive_audio_packet(JSON.stringify({"talkingtimeend":-1}).to_ascii_buffer())

func receive_audio_packet(packet):
	if audiostreamopus == null:
		return
	if len(packet) <= 3:
		print("Bad packet too short")
	elif packet[0] == asciiopenbrace and packet[-1] == asciiclosebrace:
		var h = JSON.parse_string(packet.get_string_from_ascii())
		if h != null:
			print("audio json packet ", h)

			if h.has("talkingtimestart"):
				if audio_stream_playback_opus != null:
					_flush_held()
				setrecopusvalues(h["opussamplerate"], h.get("opuschannels", 2))
				lenchunkprefix = int(h["lenchunkprefix"])
				opusstreamcount = int(h["opusstreamcount"])
				opusframesize = int(h["opusframesize"])
				opusframecount = 0
				if h.get("opusframecount", 0) != 0:
					prints("Mid speech header!!! ", h["opusframecount"])
					opusframecount = int(h["opusframecount"]) + 1
				outoforderchunkqueue.clear()
				for i in range(Noutoforderqueue):
					outoforderchunkqueue.push_back(null)
				opusframequeuecount = 0
				assert (Npacketinitialbatching < Noutoforderqueue)
				runninglagtimeminimum = -1.0
				inopusstream = true

			elif h.has("talkingtimeend"):
				_flush_held()
				if playbackpausedonmark and audio_stream_playback_opus.queue_length_frames() == 0:
					audio_stream_playback_opus.mark_end_opus_stream(true)
				audio_stream_playback_opus.mark_end_opus_stream(false)
				playbackpausedonmark = true
				pausereached = false
				print("runninglagtimeminimum: ", runninglagtimeminimum, " (target: ", audio_buffer_lag_time_target, ")")
				inopusstream = true

	elif lenchunkprefix == -1:
		pass

	elif lenchunkprefix == 0:
		_push(packet, 0)
		opusframecount += 1
		if playbackpausedonmark:
			unpausewhenbufferready()

	elif packet[1]&128 == (opusstreamcount%2)*128:
		assert (lenchunkprefix == 2)
		var opusframecountI = packet[0] + (packet[1]&127)*256
		var opusframecountR = opusframecountI - opusframecount
		if opusframecountR < 0:
			if opusframecountR < -30000:
				print("framecount Wrapround 10mins? ", opusframecount, " ", opusframecountI)
				opusframecount = opusframecountI
				opusframecountR = 0
			else:
				print("late arriving frame ignored ", opusframecountR)
			
		if opusframecountR >= 0:
			while opusframecountR >= Noutoforderqueue:
				print("shifting outoforderqueue ", opusframecountI, " ", ("null" if outoforderchunkqueue[0] == null else len(outoforderchunkqueue[0])))
				if outoforderchunkqueue[0] != null:
					_push(outoforderchunkqueue[0], 0)
					opusframequeuecount -= 1
				else:
					var nextvalidpacketforfec = packet
					for i in range(1, Noutoforderqueue):
						if outoforderchunkqueue[i] != null:
							nextvalidpacketforfec = outoforderchunkqueue[i]
							break
					_push(nextvalidpacketforfec, 1)
				outoforderchunkqueue.pop_front()
				outoforderchunkqueue.push_back(null)
				opusframecountR -= 1
				opusframecount += 1
				assert (opusframequeuecount >= 0)

			outoforderchunkqueue[opusframecountR] = packet
			opusframequeuecount += 1
			while outoforderchunkqueue[0] != null and opusframecount + opusframequeuecount >= Npacketinitialbatching:
				_push(outoforderchunkqueue.pop_front(), 0)
				outoforderchunkqueue.push_back(null)
				opusframecount += 1
				opusframequeuecount -= 1
				assert (opusframequeuecount >= 0)

		if playbackpausedonmark:
			unpausewhenbufferready()
	
	else:
		prints("dropping frame with opusstream number mismatch", opusstreamcount, packet[0], packet[1], "streamcount", opusstreamcount)

func setpitchscale(pitchscale):
	if pitchscale != lastemittedaudiobufferpitchscale:
		audioplayeropus.pitch_scale = pitchscale
		lastemittedaudiobufferpitchscale = pitchscale

var playingrecording = false
var pausereached = false
var prevskips = 0
func _physics_process(delta):
	if audio_stream_playback_opus == null:
		return
	if playingrecording:
		return
	var queuelengthframes = audio_stream_playback_opus.queue_length_frames()
	if not pausereached and queuelengthframes == 0:
		pausereached = true
		var currskips = audio_stream_playback_opus.get_skips(false)
		print("Skips during playback: ", currskips - prevskips)
		prevskips = currskips
		
	_feed()
	if playbackpausedonmark and held_packets.size() > 0:
		unpausewhenbufferready()
	_trim()
	if not playbackpausedonmark:
		runninglagtimeminimum = _lag_time(true)
	# (no pitch_scale catch-up any more: 1.4x to drain a backlog / 0.7x to stretch a short one shifted the voice's pitch —
	# a backlog is dropped by _trim, a short buffer just plays on)


func replayrecording(speedup, recordedheader, recordedopuspackets, recordedfooter):
	playingrecording = true
	receive_audio_packet(JSON.stringify(recordedheader).to_ascii_buffer())
	setpitchscale(speedup)
	for x in recordedopuspackets:
		if recordedheader["opusframesize"] > audio_stream_playback_opus.available_space_frames():
			var tmm = audio_stream_playback_opus.queue_length_frames()*0.5/audiostreamopus.opus_sample_rate
			await get_tree().create_timer(tmm).timeout
		receive_audio_packet(x)
	receive_audio_packet(JSON.stringify(recordedfooter).to_ascii_buffer())
	playingrecording = false

var sinewaveoutmode = false
func set_sinewave_out(toggled_on):
	sinewaveoutmode = toggled_on
	if audio_stream_playback_opus:
		audio_stream_playback_opus.set_sinewave_frames(audiostreamopus.opus_sample_rate/440 if toggled_on else 0, 0.05)
