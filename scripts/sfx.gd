class_name Sfx
extends Node
## All audio is synthesized in code — no asset files. The WebAudio graph of the
## original is ported to offline rendering: each effect is rendered once into
## an AudioStreamWAV on a background thread and played from a small player pool.

const SR := 22050
const MASTER := 0.45  # the JS master gain

const RENDER_ORDER := [
	"footstep", "swing", "hit_flesh", "hit_block", "roll", "message", "grace",
	"enemy_alert", "enemy_die", "player_hurt", "flask_drink", "heal",
	"rune_pickup", "swing_big", "guard_break", "boss_roar", "thud",
	"ambient", "drip0", "drip1", "drip2", "drip3",
	"died", "felled", "lever", "lift_rumble", "door_creak",
	"boss_drone", "boss_drums",
]

var _cache := {}
var _mutex := Mutex.new()
var _thread: Thread
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _amb_player: AudioStreamPlayer
var _drip_gen := 0
var _drone_player: AudioStreamPlayer
var _drums_player: AudioStreamPlayer
var _boss_active := false
var _started := false


func _ready() -> void:
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_amb_player = AudioStreamPlayer.new()
	add_child(_amb_player)
	_drone_player = AudioStreamPlayer.new()
	add_child(_drone_player)
	_drums_player = AudioStreamPlayer.new()
	add_child(_drums_player)


func _exit_tree() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()


func ensure() -> void:
	if _started:
		return
	_started = true
	_thread = Thread.new()
	_thread.start(_render_all)


func _render_all() -> void:
	for name in RENDER_ORDER:
		var stream := _render(name)
		_mutex.lock()
		_cache[name] = stream
		_mutex.unlock()


func _get_stream(name: String) -> AudioStream:
	_mutex.lock()
	var s: AudioStream = _cache.get(name)
	_mutex.unlock()
	return s


func play(name: String) -> void:
	var s := _get_stream(name)
	if s == null:
		return  # still rendering in the first seconds; skip silently
	var p := _pool[_pool_i % _pool.size()]
	_pool_i += 1
	p.stream = s
	p.volume_db = 0.0
	p.play()


# ---------------------------------------------------------------------------
# ambient loop (cave wind + drips)
# ---------------------------------------------------------------------------
func start_ambient() -> void:
	_drip_gen += 1
	_run_ambient(_drip_gen)


func _run_ambient(gen: int) -> void:
	while gen == _drip_gen and _get_stream("ambient") == null:
		await get_tree().create_timer(0.25).timeout
	if gen != _drip_gen:
		return
	_amb_player.stream = _get_stream("ambient")
	_amb_player.volume_db = 0.0
	_amb_player.play()
	await get_tree().create_timer(2.0).timeout
	while gen == _drip_gen:
		play("drip%d" % (randi() % 4))
		await get_tree().create_timer(2.5 + randf() * 6.0).timeout


func stop_ambient() -> void:
	_drip_gen += 1
	_amb_player.stop()


# ---------------------------------------------------------------------------
# boss music: low drone + slow war drums
# ---------------------------------------------------------------------------
func start_boss_music() -> void:
	if _boss_active:
		return
	_boss_active = true
	_run_boss_music()


func _run_boss_music() -> void:
	while _boss_active and (_get_stream("boss_drone") == null or _get_stream("boss_drums") == null):
		await get_tree().create_timer(0.25).timeout
	if not _boss_active:
		return
	_drone_player.stream = _get_stream("boss_drone")
	_drums_player.stream = _get_stream("boss_drums")
	for p in [_drone_player, _drums_player]:
		p.volume_db = -60.0
		p.play()
		var tw := create_tween()
		tw.tween_property(p, "volume_db", linear_to_db(0.5), 2.5)


func stop_boss_music() -> void:
	if not _boss_active:
		return
	_boss_active = false
	for p in [_drone_player, _drums_player]:
		var tw := create_tween()
		tw.tween_property(p, "volume_db", -60.0, 1.5)
		tw.tween_callback(p.stop)


# ---------------------------------------------------------------------------
# offline synth engine
# ---------------------------------------------------------------------------
static func _buf(secs: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(secs * SR))
	return b


## oscillator with linear attack, exponential decay, exponential freq sweep
static func _tone(buf: PackedFloat32Array, type: String, f0: float, f1: float, peak: float, attack: float, decay: float, when := 0.0) -> void:
	f1 = maxf(1.0, f1)
	var dur := attack + decay
	var n0 := int(when * SR)
	var n := int(dur * SR)
	var ph := 0.0
	for i in n:
		var j := n0 + i
		if j >= buf.size():
			break
		var t := float(i) / SR
		var f := f0 * pow(f1 / f0, t / dur)
		ph += TAU * f / SR
		var g: float
		if t < attack:
			g = peak * t / attack
		else:
			g = peak * pow(0.0001 / peak, (t - attack) / decay)
		var s: float
		match type:
			"square":
				s = 1.0 if sin(ph) >= 0.0 else -1.0
			"sawtooth":
				s = 2.0 * fmod(ph / TAU, 1.0) - 1.0
			_:
				s = sin(ph)
		buf[j] += s * g * MASTER


## filtered noise burst with a sweeping RBJ bandpass
static func _noise_burst(buf: PackedFloat32Array, fc0: float, fc1: float, q: float, peak: float, attack: float, decay: float, when := 0.0) -> void:
	fc1 = maxf(20.0, fc1)
	var dur := attack + decay
	var n0 := int(when * SR)
	var n := int(dur * SR)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var b0 := 0.0
	var b2 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	for i in n:
		var j := n0 + i
		if j >= buf.size():
			break
		var t := float(i) / SR
		if i % 16 == 0:
			var fc := clampf(fc0 * pow(fc1 / fc0, t / dur), 20.0, SR * 0.45)
			var w0 := TAU * fc / SR
			var alpha := sin(w0) / (2.0 * q)
			var a0 := 1.0 + alpha
			b0 = alpha / a0
			b2 = -alpha / a0
			a1 = -2.0 * cos(w0) / a0
			a2 = (1.0 - alpha) / a0
		var x := randf() * 2.0 - 1.0
		var y := b0 * x + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		var g: float
		if t < attack:
			g = peak * t / attack if attack > 0.0 else peak
		else:
			g = peak * pow(0.0001 / peak, (t - attack) / decay)
		buf[j] += y * g * MASTER


## percussive drum hit (boss music)
static func _drum(buf: PackedFloat32Array, when: float, f: float, peak: float) -> void:
	var n0 := int(when * SR)
	var n := int(0.5 * SR)
	var ph := 0.0
	for i in n:
		var j := n0 + i
		if j >= buf.size():
			break
		var t := float(i) / SR
		var fr := f * pow(0.4, minf(1.0, t / 0.3))
		ph += TAU * fr / SR
		var g := peak * pow(0.001 / peak, minf(1.0, t / 0.4))
		buf[j] += sin(ph) * g * MASTER


static func _wav(buf: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(buf.size() * 2)
	for i in buf.size():
		pcm.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SR
	w.stereo = false
	w.data = pcm
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w


static func _render(name: String) -> AudioStreamWAV:
	var b: PackedFloat32Array
	match name:
		"swing":
			b = _buf(0.25)
			_noise_burst(b, 900, 260, 1.6, 0.20, 0.03, 0.16)
		"swing_big":
			b = _buf(0.35)
			_noise_burst(b, 600, 150, 1.4, 0.28, 0.05, 0.24)
		"roll":
			b = _buf(0.32)
			_noise_burst(b, 420, 150, 1.0, 0.14, 0.04, 0.22)
		"footstep":
			b = _buf(0.12)
			_noise_burst(b, 300, 120, 1.2, 0.05, 0.005, 0.07)
		"hit_flesh":
			b = _buf(0.2)
			_noise_burst(b, 700, 180, 1.0, 0.35, 0.005, 0.13)
			_tone(b, "sine", 160, 55, 0.3, 0.005, 0.14)
		"hit_block":
			b = _buf(0.15)
			_tone(b, "square", 1900, 900, 0.10, 0.002, 0.07)
			_tone(b, "square", 2600, 1400, 0.06, 0.002, 0.05)
			_noise_burst(b, 3000, 1400, 2.5, 0.16, 0.002, 0.09)
		"guard_break":
			b = _buf(0.5)
			_tone(b, "square", 1900, 900, 0.10, 0.002, 0.07)
			_tone(b, "square", 2600, 1400, 0.06, 0.002, 0.05)
			_noise_burst(b, 3000, 1400, 2.5, 0.16, 0.002, 0.09)
			_tone(b, "sawtooth", 300, 70, 0.22, 0.01, 0.4)
		"player_hurt":
			b = _buf(0.4)
			_noise_burst(b, 700, 180, 1.0, 0.35, 0.005, 0.13)
			_tone(b, "sine", 160, 55, 0.3, 0.005, 0.14)
			_tone(b, "sine", 90, 40, 0.3, 0.01, 0.3)
		"flask_drink":
			b = _buf(0.6)
			_tone(b, "sine", 300, 600, 0.07, 0.05, 0.35)
			_noise_burst(b, 500, 900, 2, 0.04, 0.1, 0.4)
		"heal":
			b = _buf(1.0)
			_tone(b, "sine", 520, 880, 0.08, 0.2, 0.7)
		"enemy_alert":
			b = _buf(0.45)
			_tone(b, "sawtooth", 180, 90, 0.10, 0.02, 0.35)
		"enemy_die":
			b = _buf(0.7)
			_tone(b, "sawtooth", 140, 38, 0.16, 0.02, 0.6)
			_noise_burst(b, 400, 100, 1, 0.18, 0.01, 0.4)
		"grace":
			b = _buf(2.1)
			var gi := 0
			for f in [523.0, 659.0, 784.0, 1047.0]:
				_tone(b, "sine", f, f, 0.07, 0.02, 1.6, gi * 0.13)
				gi += 1
		"rune_pickup":
			b = _buf(0.75)
			var ri := 0
			for f in [880.0, 1175.0, 1568.0]:
				_tone(b, "sine", f, f, 0.05, 0.01, 0.5, ri * 0.06)
				ri += 1
		"message":
			b = _buf(0.5)
			_tone(b, "sine", 740, 740, 0.05, 0.01, 0.4)
		"died":
			b = _buf(2.9)
			_tone(b, "sine", 110, 36, 0.35, 0.02, 2.8)
			_tone(b, "sine", 165, 55, 0.18, 0.02, 2.4)
			_noise_burst(b, 200, 60, 1, 0.12, 0.05, 1.5)
		"felled":
			b = _buf(2.7)
			var fi := 0
			for f in [392.0, 494.0, 587.0, 784.0]:
				_tone(b, "sine", f, f, 0.09, 0.03, 2.0, fi * 0.18)
				fi += 1
			_tone(b, "sine", 98, 98, 0.16, 0.05, 2.6)
		"boss_roar":
			b = _buf(1.6)
			_tone(b, "sawtooth", 220, 60, 0.25, 0.08, 1.2)
			_tone(b, "sawtooth", 165, 45, 0.2, 0.08, 1.4)
			_noise_burst(b, 500, 120, 1, 0.2, 0.1, 1.2)
		"thud":
			b = _buf(0.45)
			_tone(b, "sine", 80, 30, 0.4, 0.005, 0.35)
			_noise_burst(b, 250, 70, 1, 0.25, 0.005, 0.25)
		"lift_rumble":
			b = _buf(6.6)
			_noise_burst(b, 120, 80, 0.8, 0.18, 1.5, 5.0)
			_tone(b, "sine", 55, 48, 0.2, 1.0, 5.5)
		"door_creak":
			b = _buf(2.7)
			_tone(b, "sawtooth", 70, 130, 0.07, 0.8, 1.8)
			_noise_burst(b, 400, 900, 3, 0.05, 0.9, 1.6)
			_tone(b, "sine", 50, 40, 0.22, 0.1, 2.2, 0.2)
		"lever":
			b = _buf(0.5)
			_tone(b, "square", 220, 110, 0.08, 0.005, 0.2)
			_tone(b, "sine", 80, 30, 0.4, 0.005, 0.35)
			_noise_burst(b, 250, 70, 1, 0.25, 0.005, 0.25)
		"drip0", "drip1", "drip2", "drip3":
			b = _buf(0.8)
			var fr := 950.0 + 400.0 * float(int(name[4]))
			_tone(b, "sine", fr, fr * 0.8, 0.025, 0.002, 0.4)
			_tone(b, "sine", fr, fr * 0.8, 0.012, 0.002, 0.5, 0.22)
		"ambient":
			return _render_ambient()
		"boss_drone":
			return _render_boss_drone()
		"boss_drums":
			return _render_boss_drums()
		_:
			b = _buf(0.1)
	return _wav(b)


## low-pass filtered wind loop
static func _render_ambient() -> AudioStreamWAV:
	var total := 4.4
	var raw := _buf(total)
	var lp1 := 0.0
	var lp2 := 0.0
	var a := 1.0 - exp(-TAU * 160.0 / SR)
	for i in raw.size():
		var x := randf() * 2.0 - 1.0
		lp1 += a * (x - lp1)
		lp2 += a * (lp1 - lp2)
		raw[i] = lp2 * 0.035 * MASTER * 3.0  # one-pole pair loses level vs biquad; compensate
	# crossfade the seam, keep a clean 4.0 s loop
	var fade := int(0.2 * SR)
	var n := int(4.0 * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = raw[i + fade]
	for i in fade:
		var k := float(i) / fade
		out[n - fade + i] = out[n - fade + i] * (1.0 - k) + raw[i] * k
	return _wav(out, true)


## three detuned saws through a low-pass — 0.8 s is an exact period for all
static func _render_boss_drone() -> AudioStreamWAV:
	var warm := int(0.8 * SR)
	var n := warm * 2
	var raw := _buf(float(n) / SR)
	var freqs := [55.0, 82.5, 110.0]
	var gains := [0.06, 0.03, 0.03]
	var a := 1.0 - exp(-TAU * 220.0 / SR)
	for v in 3:
		var ph := 0.0
		var lp := 0.0
		for i in n:
			ph = fmod(ph + freqs[v] / SR, 1.0)
			var s := 2.0 * ph - 1.0
			lp += a * (s - lp)
			raw[i] += lp * gains[v] * MASTER
	var out := PackedFloat32Array()
	out.resize(warm)
	for i in warm:
		out[i] = raw[warm + i]  # skip filter warm-up; steady state is periodic
	return _wav(out, true)


## the 4-bar war-drum phrase at 96 bpm as a seamless 10 s loop
static func _render_boss_drums() -> AudioStreamWAV:
	var beat := 60.0 / 96.0
	var bar := beat * 4.0
	var b := _buf(bar * 4.0)
	for bi in 4:
		var t0 := bi * bar
		_drum(b, t0, 70, 0.5)
		_drum(b, t0 + beat * 1.5, 58, 0.35)
		_drum(b, t0 + beat * 2.0, 70, 0.4)
		if bi % 2 == 1:
			_drum(b, t0 + beat * 3.5, 95, 0.3)
		if bi == 3:
			_drum(b, t0 + beat * 3.0, 58, 0.3)
			_drum(b, t0 + beat * 3.25, 58, 0.25)
	return _wav(b, true)
