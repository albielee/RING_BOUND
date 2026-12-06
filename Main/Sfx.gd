extends Node
# Tiny procedural sound effects: every sound is synthesised at start-up into
# an AudioStreamSample, so the game ships without any audio files.

const RATE = 22050
var streams = {}
var players = []
var next_player = 0
var muted = false

func _ready():
	for _i in range(6):
		var p = AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		players.append(p)
	streams["hop"] = sweep(380.0, 720.0, 0.08, "square", 0.25)
	streams["leap"] = sweep(260.0, 1250.0, 0.24, "square", 0.25)
	streams["land"] = noise_hit(0.05, 0.35)
	streams["coin"] = concat([tone(988.0, 0.06, "square", 0.22), tone(1319.0, 0.12, "square", 0.22)])
	streams["twist"] = wobble(500.0, 0.3)
	streams["time"] = concat([tone(660.0, 0.06, "sine", 0.4), tone(880.0, 0.06, "sine", 0.4), tone(1100.0, 0.1, "sine", 0.4)])
	streams["flip"] = whoosh(0.35)
	streams["tick"] = render(tone(1800.0, 0.025, "square", 0.15))
	streams["fall"] = sweep(700.0, 120.0, 0.45, "triangle", 0.4)
	streams["crumble"] = noise_hit(0.4, 0.4)
	streams["death"] = sweep(520.0, 70.0, 0.5, "square", 0.25)
	streams["power"] = concat([tone(523.0, 0.05, "square", 0.2), tone(659.0, 0.05, "square", 0.2), tone(784.0, 0.05, "square", 0.2), tone(1047.0, 0.12, "square", 0.2)])
	streams["power_end"] = concat([tone(784.0, 0.06, "triangle", 0.35), tone(523.0, 0.12, "triangle", 0.35)])
	streams["shield_break"] = concat([tone(1200.0, 0.04, "square", 0.2), tone(900.0, 0.04, "square", 0.2), tone(600.0, 0.1, "square", 0.2)])
	streams["ready"] = concat([tone(1320.0, 0.03, "sine", 0.35), tone(1760.0, 0.06, "sine", 0.35)])
	streams["deny"] = sweep(180.0, 120.0, 0.09, "square", 0.18)
	streams["clear"] = concat([tone(784.0, 0.05, "square", 0.2), tone(988.0, 0.05, "square", 0.2), tone(1175.0, 0.05, "square", 0.2), tone(1568.0, 0.16, "square", 0.2)])
	streams["close"] = concat([tone(1480.0, 0.03, "square", 0.16), tone(1976.0, 0.05, "square", 0.16)])
	streams["fanfare"] = concat([tone(523.0, 0.08, "square", 0.2), tone(659.0, 0.08, "square", 0.2), tone(784.0, 0.08, "square", 0.2), tone(1047.0, 0.08, "square", 0.2), tone(784.0, 0.06, "square", 0.2), tone(1047.0, 0.24, "square", 0.2)])
	streams["start"] = concat([tone(523.0, 0.07, "square", 0.2), tone(784.0, 0.1, "square", 0.2)])

func play(name, pitch = 1.0):
	if muted or not streams.has(name):
		return
	var p = players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = streams[name]
	p.pitch_scale = pitch
	p.play()

func play_varied(name, spread = 0.06):
	# small random pitch changes stop frequent sounds from feeling repetitive
	play(name, 1.0 + rand_range(-spread, spread))

# --- synthesis helpers -----------------------------------------------------

func osc(kind, ph):
	var x = fmod(ph, 1.0)
	match kind:
		"square":
			return 1.0 if x < 0.5 else -1.0
		"triangle":
			return 4.0 * abs(x - 0.5) - 1.0
		_:
			return sin(ph * TAU)

func render(samples):
	var data = PoolByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		var s = int(clamp(samples[i], -1.0, 1.0) * 32767.0)
		if s < 0:
			s += 65536
		data[i * 2] = s & 0xFF
		data[i * 2 + 1] = (s >> 8) & 0xFF
	var st = AudioStreamSample.new()
	st.format = AudioStreamSample.FORMAT_16_BITS
	st.mix_rate = RATE
	st.stereo = false
	st.data = data
	return st

func env(i, n):
	var t = float(i) / n
	var attack = min(1.0, t * 40.0)
	return attack * pow(1.0 - t, 1.6)

func tone_samples(freq, dur, kind, vol):
	var n = int(RATE * dur)
	var out = []
	var ph = 0.0
	for i in range(n):
		ph += freq / RATE
		out.append(osc(kind, ph) * env(i, n) * vol)
	return out

func tone(freq, dur, kind, vol):
	return tone_samples(freq, dur, kind, vol)

func sweep(f0, f1, dur, kind, vol):
	var n = int(RATE * dur)
	var out = []
	var ph = 0.0
	for i in range(n):
		var t = float(i) / n
		ph += lerp(f0, f1, t) / RATE
		out.append(osc(kind, ph) * env(i, n) * vol)
	return render(out)

func wobble(freq, dur):
	var n = int(RATE * dur)
	var out = []
	var ph = 0.0
	for i in range(n):
		var t = float(i) / RATE
		ph += (freq + 250.0 * sin(t * 40.0)) / RATE
		out.append(osc("triangle", ph) * env(i, n) * 0.4)
	return render(out)

func noise_hit(dur, vol):
	var n = int(RATE * dur)
	var out = []
	var lp = 0.0
	for i in range(n):
		lp = lerp(lp, rand_range(-1.0, 1.0), 0.25)
		out.append(lp * env(i, n) * vol * 2.0)
	return render(out)

func whoosh(dur):
	var n = int(RATE * dur)
	var out = []
	var lp = 0.0
	for i in range(n):
		var t = float(i) / n
		lp = lerp(lp, rand_range(-1.0, 1.0), 0.05 + 0.25 * sin(t * PI))
		out.append(lp * sin(t * PI) * 0.6)
	return render(out)

func concat(parts):
	var out = []
	for p in parts:
		out += p
	return render(out)
