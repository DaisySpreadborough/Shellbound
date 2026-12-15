class_name PlaceholderSounds
extends RefCounted
## Builds the rover's placeholder sound loops in code, so the game has engine, road and
## wind sound before any recorded audio exists. Each loop is made once and cached.
## Swap any of them for a real recording by setting the matching stream on RoverEffects
## (an AudioStreamWAV or AudioStreamOggVorbis with looping on).

const MIX_RATE := 22050
## The engine loops' firing frequency at pitch_scale 1. RoverEffects sets pitch_scale to
## the engine's firing frequency divided by this.
const ENGINE_BASE_HZ := 30.0

static var _cache := {}


## Smooth idle drone: a stack of harmonics with a soft beat on every firing pulse.
static func engine_idle() -> AudioStreamWAV:
	return _cached(&"engine_idle", func() -> PackedFloat32Array:
		return _engine(0.25, 0.05, 1)
	)


## Rough, loaded engine for when the throttle is down: brighter, with combustion noise.
static func engine_load() -> AudioStreamWAV:
	return _cached(&"engine_load", func() -> PackedFloat32Array:
		return _engine(0.75, 0.3, 2)
	)


## Low tyre roar: deep, rumbling noise.
static func road_hum() -> AudioStreamWAV:
	return _cached(&"road_hum", func() -> PackedFloat32Array:
		var rng := _rng(11)
		var n := MIX_RATE * 2
		var out := _noise(rng, n + 2000)
		out = _lowpass(out, 220.0)
		out = _lowpass(out, 220.0)
		return _loop_and_normalise(out, n, 2000, 0.9)
	)


## Gravel crackle and tyre hiss: sparse ticks over thin high noise.
static func road_grit() -> AudioStreamWAV:
	return _cached(&"road_grit", func() -> PackedFloat32Array:
		var rng := _rng(23)
		var n := MIX_RATE * 2
		var hiss := _highpass(_lowpass(_noise(rng, n + 2000), 3500.0), 900.0)
		var out := PackedFloat32Array()
		out.resize(n + 2000)
		var tick := 0.0
		for i in out.size():
			if rng.randf() < 0.004:
				tick = rng.randf_range(0.4, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			out[i] = hiss[i] * 0.35 + tick * rng.randf_range(-1.0, 1.0)
			tick *= 0.93
		return _loop_and_normalise(_lowpass(out, 5000.0), n, 2000, 0.8)
	)


## Wind over the hull: band-limited noise that gusts a little over the loop.
static func wind() -> AudioStreamWAV:
	return _cached(&"wind", func() -> PackedFloat32Array:
		var rng := _rng(37)
		var n := MIX_RATE * 4
		var out := _highpass(_lowpass(_lowpass(_noise(rng, n + 4000), 900.0), 900.0), 150.0)
		for i in out.size():
			var t := float(i) / n
			# Two slow gusts per loop (whole cycles, so the loop joins cleanly).
			out[i] *= 0.7 + 0.3 * sin(t * TAU * 2.0) * sin(t * TAU + 1.0)
		return _loop_and_normalise(out, n, 4000, 0.85)
	)


## Tyre squeal for skids and wheelspin on hard ground.
static func skid() -> AudioStreamWAV:
	return _cached(&"skid", func() -> PackedFloat32Array:
		var rng := _rng(51)
		var n := MIX_RATE
		var out := PackedFloat32Array()
		out.resize(n + 1000)
		var noise := _highpass(_lowpass(_noise(rng, n + 1000), 2500.0), 600.0)
		var phase := 0.0
		var wobble := 0.0
		for i in out.size():
			wobble = lerpf(wobble, rng.randf_range(-1.0, 1.0), 0.002)
			phase += TAU * (780.0 + wobble * 120.0) / MIX_RATE
			out[i] = sin(phase) * 0.5 + sin(phase * 2.03) * 0.15 + noise[i] * 0.6
		return _loop_and_normalise(out, n, 1000, 0.7)
	)


## A dull thump for hard landings and knocks (plays once).
static func thud() -> AudioStreamWAV:
	return _cached(&"thud", func() -> PackedFloat32Array:
		var rng := _rng(67)
		var n := int(MIX_RATE * 0.45)
		var out := _lowpass(_noise(rng, n), 160.0)
		var phase := 0.0
		for i in n:
			var t := float(i) / MIX_RATE
			phase += TAU * lerpf(70.0, 38.0, minf(t / 0.3, 1.0)) / MIX_RATE
			out[i] = (out[i] * 3.0 + sin(phase)) * exp(-t * 11.0)
		return _normalise(out, 0.95)
	, false)


static func _engine(roughness: float, noise_amount: float, seed_offset: int) -> PackedFloat32Array:
	var rng := _rng(5 + seed_offset)
	var n := MIX_RATE  # one second = exactly 30 firing cycles, so it loops cleanly
	var out := PackedFloat32Array()
	out.resize(n)
	var phases := []
	for k in 16:
		phases.append(rng.randf() * TAU)
	var noise := _lowpass(_noise(rng, n), 1800.0)
	for i in n:
		var t := float(i) / MIX_RATE
		var cycle := fposmod(t * ENGINE_BASE_HZ, 1.0)
		var s := 0.0
		for k in range(1, 17):
			# Odd harmonics stand out a bit more; roughness lifts the upper ones.
			var amp := 1.0 / pow(k, 1.3 - roughness * 0.6) * (1.2 if k % 2 == 1 else 0.8)
			s += sin(TAU * ENGINE_BASE_HZ * 0.5 * k * t + phases[k - 1]) * amp
		# Each firing pulse: a quick swell that decays through the cycle.
		var pulse := exp(-cycle * (6.0 - roughness * 2.0))
		out[i] = s * (0.55 + 0.45 * pulse) + noise[i] * noise_amount * pulse * 6.0
	return _normalise(_lowpass(out, 2400.0 + roughness * 2000.0), 0.85)


static func _cached(key: StringName, build: Callable, loop := true) -> AudioStreamWAV:
	if _cache.has(key):
		return _cache[key]
	var samples: PackedFloat32Array = build.call()
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	_cache[key] = wav
	return wav


static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


static func _noise(rng: RandomNumberGenerator, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = rng.randf_range(-1.0, 1.0)
	return out


## One-pole low-pass at `hz`.
static func _lowpass(x: PackedFloat32Array, hz: float) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * hz / MIX_RATE)
	var y := 0.0
	for i in x.size():
		y += a * (x[i] - y)
		x[i] = y
	return x


## One-pole high-pass at `hz`.
static func _highpass(x: PackedFloat32Array, hz: float) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * hz / MIX_RATE)
	var low := 0.0
	for i in x.size():
		low += a * (x[i] - low)
		x[i] = x[i] - low
	return x


## Keep the first `n` samples and fade the `fade` extra ones after them into the start,
## so the loop point is seamless.
static func _loop_and_normalise(x: PackedFloat32Array, n: int, fade: int, peak: float) -> PackedFloat32Array:
	var out := x.slice(0, n)
	for i in fade:
		var t := float(i) / fade
		out[i] = x[n + i] * cos(t * PI * 0.5) + x[i] * sin(t * PI * 0.5)
	return _normalise(out, peak)


static func _normalise(x: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var top := 0.0001
	for v in x:
		top = maxf(top, absf(v))
	for i in x.size():
		x[i] = x[i] * peak / top
	return x
