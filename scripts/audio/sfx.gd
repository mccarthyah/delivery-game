class_name SFX
## Tiny procedural sound kit. Every sound is synthesized at startup, so the
## game ships without any audio files.
##
## Usage: SFX.play("deliver")  /  SFX.set_engine(true, 180.0, -20.0)

const RATE := 22050

static var _streams := {}
static var _players: Array[AudioStreamPlayer] = []
static var _next := 0
static var _engine_player: AudioStreamPlayer
static var _engine_playback: AudioStreamGeneratorPlayback
static var _engine_phase := 0.0
static var _engine_target_hz := 0.0
static var _engine_hz := 0.0
static var _engine_gain := 0.0
static var _built := false
static var _has_audio := true


static func init(parent: Node) -> void:
	if _built and (not _has_audio or is_instance_valid(_engine_player)):
		return
	_players.clear()
	_next = 0
	_engine_gain = 0.0
	_engine_playback = null
	_built = true
	_has_audio = DisplayServer.get_name() != "headless"
	if not _has_audio:
		return
	for i in 6:
		var p := AudioStreamPlayer.new()
		parent.add_child(p)
		_players.append(p)
	if _streams.is_empty():
		_build_all()
	# Engine hum uses a live generator so the pitch can track speed.
	_engine_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.15
	_engine_player.stream = gen
	_engine_player.volume_db = -80.0
	parent.add_child(_engine_player)
	_engine_player.play()
	_engine_playback = _engine_player.get_stream_playback() as AudioStreamGeneratorPlayback


static func enabled() -> bool:
	return _has_audio and bool(GameState.settings.get("sfx", true))


static func play(id: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not enabled() or not _streams.has(id) or _players.is_empty():
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[id]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


## gain_db of -40 or lower fades the engine out.
static func set_engine(active: bool, speed_hz: float, gain_db: float) -> void:
	if not is_instance_valid(_engine_player):
		return
	_engine_target_hz = maxf(24.0, speed_hz)
	var target := 0.0 if (not active or not enabled()) else db_to_linear(clampf(gain_db, -40.0, 0.0))
	_engine_gain = lerpf(_engine_gain, target, 0.25)
	_engine_player.volume_db = 0.0


## Feeds the generator; call once per frame from the gameplay scene.
static func update_engine(delta: float) -> void:
	if not is_instance_valid(_engine_player) or _engine_playback == null:
		return
	var frames := _engine_playback.get_frames_available()
	if frames <= 0:
		return
	frames = mini(frames, 2048)
	_engine_hz = lerpf(_engine_hz, _engine_target_hz, clampf(delta * 8.0, 0.0, 1.0))
	var buf := PackedVector2Array()
	buf.resize(frames)
	var step := TAU * _engine_hz / float(RATE)
	var phase := _engine_phase
	for i in frames:
		var s := sin(phase) * 0.55 + sin(phase * 2.01) * 0.18 + sin(phase * 0.5) * 0.22
		s *= _engine_gain * 0.5
		buf[i] = Vector2(s, s)
		phase += step
		if phase > TAU:
			phase -= TAU
	_engine_phase = phase
	_engine_playback.push_buffer(buf)


# --- synthesis ---------------------------------------------------------------
# A "layer" is [freq, start, dur, shape, gain_db, decay] where shape is one of
# sine / square / saw / triangle / noise.

static func _build_all() -> void:
	_streams["hover"] = _mix([[1320.0, 0.0, 0.04, "sine", -24.0, 2.0]])
	_streams["click"] = _mix([[880.0, 0.0, 0.06, "square", -18.0, 1.6], [440.0, 0.01, 0.11, "sine", -19.0, 1.2]])
	_streams["back"] = _mix([[520.0, 0.0, 0.07, "square", -21.0, 1.6]])
	_streams["deliver"] = _mix([[784.0, 0.00, 0.14, "sine", -14.0, 1.6], [1046.5, 0.09, 0.16, "sine", -14.0, 1.6], [1318.5, 0.18, 0.30, "sine", -13.0, 1.4]])
	_streams["cash"] = _mix([[1046.5, 0.0, 0.08, "square", -22.0, 2.0], [1568.0, 0.05, 0.10, "square", -24.0, 1.8]])
	_streams["pickup"] = _mix([[659.3, 0.0, 0.10, "triangle", -15.0, 1.4], [880.0, 0.08, 0.16, "triangle", -15.0, 1.3]])
	_streams["deny"] = _mix([[196.0, 0.0, 0.16, "square", -18.0, 1.2], [147.0, 0.02, 0.24, "saw", -22.0, 1.0]])
	_streams["honk"] = _mix([[392.0, 0.0, 0.26, "square", -20.0, 0.25], [494.0, 0.0, 0.22, "square", -24.0, 0.25]])
	_streams["thud"] = _mix([[90.0, 0.0, 0.14, "noise", -12.0, 2.2], [70.0, 0.0, 0.10, "sine", -16.0, 1.6]])
	_streams["tick"] = _mix([[1760.0, 0.0, 0.035, "sine", -20.0, 2.2]])
	_streams["unlock"] = _mix([[523.3, 0.0, 0.16, "triangle", -12.0, 1.2], [659.3, 0.09, 0.18, "triangle", -12.0, 1.2], [784.0, 0.18, 0.22, "triangle", -12.0, 1.1], [1046.5, 0.27, 0.40, "sine", -12.0, 1.0]])
	_streams["boost"] = _mix([_sweep_layer(220.0, 880.0, 0.35, "triangle", -15.0)])


static func _sweep_layer(f0: float, f1: float, dur: float, shape: String, vol_db: float) -> Array:
	return [f0, 0.0, dur, shape, vol_db, 1.0, f1]


static func _mix(layers: Array) -> AudioStreamWAV:
	var total := 0.0
	for l in layers:
		total = maxf(total, float(l[1]) + float(l[2]))
	var n := int(RATE * total) + 1
	var acc := PackedFloat32Array()
	acc.resize(n)
	for l in layers:
		var f0: float = l[0]
		var start: float = l[1]
		var dur: float = l[2]
		var shape: String = l[3]
		var gain: float = db_to_linear(l[4])
		var decay: float = l[5]
		var f1: float = l[6] if l.size() > 6 else f0
		var start_i := int(start * RATE)
		var len_i := int(dur * RATE)
		var phase := 0.0
		var rng := RandomNumberGenerator.new()
		rng.seed = 9871
		var noise_lp := 0.0
		for i in len_i:
			var t := float(i) / float(len_i)
			var freq := lerpf(f0, f1, t * t)
			phase = fmod(phase + freq / RATE, 1.0)
			var s: float
			if shape == "noise":
				noise_lp = lerpf(rng.randf_range(-1.0, 1.0), noise_lp, 0.55)
				s = noise_lp
			else:
				s = _wave(phase, shape)
			s *= gain * pow(1.0 - t, decay * 2.0)
			var idx := start_i + i
			if idx < n:
				acc[idx] += s
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(acc[i], -1.0, 1.0) * 32767.0))
	return _wav(data)


static func _wave(phase: float, shape: String) -> float:
	match shape:
		"square":
			return 1.0 if phase < 0.5 else -1.0
		"saw":
			return phase * 2.0 - 1.0
		"triangle":
			return 2.0 * absf(phase * 2.0 - 1.0) - 1.0
		_:
			return sin(phase * TAU)


static func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
