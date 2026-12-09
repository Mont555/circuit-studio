class_name CgiSfx
extends RefCounted
## Placeholder sounds (until milestone 7), synthesised in code as 16-bit WAVs and
## cached: slot-machine ticks, dings and jackpot, a fail buzz and a sad trombone.

const RATE := 22050
const VOLUME_DB := -10.0

static var _cache: Dictionary = {}  # String -> AudioStreamWAV


## Plays `sound` once on a throw-away player under `owner`.
static func play(owner: Node, sound: String, pitch: float = 1.0, volume_db: float = VOLUME_DB) -> void:
	if not owner.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream(sound)
	p.pitch_scale = pitch
	p.volume_db = volume_db
	owner.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


static func stream(sound: String) -> AudioStreamWAV:
	if not _cache.has(sound):
		_cache[sound] = _build(sound)
	return _cache[sound]


static func _build(sound: String) -> AudioStreamWAV:
	match sound:
		"tick":
			return _render([[2400.0, 0.03]], "square", 0.35)
		"ding":
			return _render([[1318.5, 0.35]], "bell", 0.5)
		"coin":
			return _render([[1975.5, 0.07], [2637.0, 0.3]], "square", 0.3)
		"jackpot":
			return _render([[523.3, 0.07], [659.3, 0.07], [784.0, 0.07], [1046.5, 0.07],
					[1318.5, 0.07], [1568.0, 0.07], [2093.0, 0.55]], "square", 0.32)
		"register":
			return _render([[2637.0, 0.55]], "register", 0.45)
		"womp":
			return _render([[392.0, 0.22], [293.7, 0.5]], "wah", 0.5)
		"buzz":
			return _render([[98.0, 0.2]], "buzz", 0.4)
		"sad":
			return _render([[311.1, 0.38], [293.7, 0.38], [277.2, 0.38], [261.6, 1.3]], "wah", 0.5)
		"zap":
			return _render([[60.0, 0.45]], "zap", 0.55)
		"pop":
			return _render([[900.0, 0.18]], "pop", 0.6)
	push_warning("CgiSfx: unknown sound '%s'" % sound)
	return _render([[440.0, 0.1]], "square", 0.2)


## Renders [frequency, seconds] notes back to back in one voice.
static func _render(notes: Array, voice: String, gain: float) -> AudioStreamWAV:
	var total := 0
	for n: Array in notes:
		total += int(float(n[1]) * RATE)
	var data := PackedByteArray()
	data.resize(total * 2)
	var at := 0
	var phase := 0.0
	for k in notes.size():
		var freq: float = notes[k][0]
		var dur: float = notes[k][1]
		var count := int(dur * RATE)
		var last := k == notes.size() - 1
		for i in count:
			var t := float(i) / RATE
			var f := freq
			if voice == "wah" and last:
				f *= 1.0 + 0.025 * sin(TAU * 5.5 * t) * minf(t * 2.0, 1.0)
			phase = fmod(phase + f / RATE, 1.0)
			var s := 0.0
			var env := 1.0
			match voice:
				"square":
					s = 1.0 if phase < 0.5 else -1.0
					env = exp(-t * (4.0 if last else 18.0))
				"bell":
					s = sin(TAU * phase) + 0.4 * sin(TAU * phase * 2.76) + 0.2 * sin(TAU * phase * 5.4)
					env = exp(-t * 9.0)
				"register":
					# Cash register: a short mechanical rattle, then a bright "ching".
					var rattle := fmod(absf(sin(float(at + i) * 12.9898) * 43758.5453), 1.0) * 2.0 - 1.0
					var bell := sin(TAU * phase) + 0.5 * sin(TAU * phase * 2.4) + 0.25 * sin(TAU * phase * 3.9)
					var ching := 0.0 if t < 0.04 else exp(-(t - 0.04) * 7.0)
					s = rattle * exp(-t * 70.0) * 0.8 + bell * ching * 0.6
				"buzz":
					s = (1.0 if phase < 0.5 else -1.0) * 0.6 + (2.0 * phase - 1.0) * 0.4
					env = 1.0 - t / dur
				"zap":
					# Short circuit: crackling noise over a mains-like hum.
					var crackle := fmod(absf(sin(float(at + i) * 78.233) * 43758.5453), 1.0) * 2.0 - 1.0
					var gate := 1.0 if fmod(t * 37.0, 1.0) < 0.45 else 0.25
					s = crackle * gate * 0.8 + (1.0 if phase < 0.5 else -1.0) * 0.3
					env = exp(-t * 5.0)
				"pop":
					# LED burnout: a snappy pitch drop with a puff of noise.
					var noise := fmod(absf(sin(float(at + i) * 12.9898) * 43758.5453), 1.0) * 2.0 - 1.0
					s = sin(TAU * phase * (1.0 - minf(t * 4.0, 0.8))) * 0.7 + noise * exp(-t * 40.0) * 0.6
					env = exp(-t * 18.0)
				"wah":
					# Muted-trombone "wah": the bright saw fades in with the swell.
					var swell := sin(PI * minf(t / dur, 1.0))
					var saw := 2.0 * phase - 1.0
					s = lerpf(sin(TAU * phase), saw, 0.25 + 0.5 * swell)
					env = pow(swell, 0.6) if not last else minf(t * 8.0, 1.0) * (1.0 - pow(t / dur, 3.0))
			# 4 ms fades at note edges avoid clicks.
			env *= minf(1.0, minf(t, dur - t) / 0.004)
			data.encode_s16((at + i) * 2, int(clampf(s * env * gain, -1.0, 1.0) * 32767.0))
		at += count
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
