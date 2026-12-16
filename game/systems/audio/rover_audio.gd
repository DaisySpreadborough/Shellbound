class_name RoverAudio
extends Node3D
## Everything the driver hears from the rover, from inside the sealed cab. RoverEffects
## adds one to its rover; it sits at the rover's origin so the 3D sounds (creaks, knocks,
## the arm, the airlock) come from where they happen on the vehicle.
##
## Engine: loops made at seven engine speeds, on and off the throttle, crossfaded and
## pitched to the exact revs (the revs follow speed through a simple gearbox, flare with
## the throttle, bounce off the limiter on wheelspin). A turbo spools under load and
## dumps with a pssh when you lift; gears clunk as they change; the transfer box whines
## with road speed. The engine is started with the key at spawn and after every stop,
## and switched off while the driver is out at a shelter.
## Tyres: a roll loop per kind of ground (concrete, dirt and gravel, ice) mixed by the
## ground under each wheel, slab joints knocking on concrete roads, squeal, scrub or
## hiss when the tyres slide, and ice cracking now and then.
## Body: wind and a whistling seal at speed, rattles on rough ground, suspension knocks,
## the frame creaking as the body leans, heavy knocks on hard landings.
## Cab: the air recycler, the transponder's occasional static, a chime on low fuel.
## Machines: the arm's servos and claw, the airlock, the drone's rotors, the fuel pump.
## The world outside (WorldAmbience) is a child of this node.

enum EngineState { RUNNING, STARTING, STOPPED }

const CAB_SPOTS := [Vector3(-0.8, 2.0, 0.6), Vector3(0.8, 2.0, 0.6), Vector3(0.0, 2.6, 0.2),
	Vector3(-0.9, 1.4, 1.4), Vector3(0.9, 1.4, 1.4), Vector3(0.0, 1.8, -0.8)]
const AIRLOCK_SPOT := Vector3(0.0, 1.8, -2.0)

var tuning: AudioTuning
var fx: EffectsTuning

## Readouts, for tests, debugging and the camera's engine shiver.
var engine_rpm := 0.0
var gear := 1
var engine_state := EngineState.RUNNING
## The throttle as heard: the pedal, plus the work of idling, minus gear-change lifts.
var load_heard := 0.0
var boost := 0.0
## Linear loudness of each layer before its dB, by name.
var levels := {engine = 0.0, road_hum = 0.0, road_grit = 0.0, wind = 0.0, skid = 0.0,
	rattle = 0.0, turbo = 0.0, servo = 0.0, pump = 0.0}
## True while the driver is out of the rover at a shelter.
var in_shelter := false
var shifts := 0
var starts := 0
var stops := 0

var _rover: Rover
var _effects: RoverEffects
var _wheels: Array[VehicleWheel3D] = []
var _wheelbase := 3.0
var _engine := []  # [{rpm, on, off}]
var _loops := {}  # name -> AudioStreamPlayer
var _shots: Array[AudioStreamPlayer] = []
var _shots_3d: Array[AudioStreamPlayer3D] = []
var _servo: AudioStreamPlayer3D
var _starter: AudioStreamPlayer
var _gate := 1.0  # engine loops' level: 0 while stopped, rising as it catches
var _state_time := 0.0
var _noise := FastNoiseLite.new()
var _time := 0.0
var _last_gear := 1
var _lift := 0.0  # seconds left of a gear-change throttle lift
var _cut := 0.0  # limiter
var _cut_timer := 0.0
var _load_history := 0.0
var _joint_travel := 0.0
var _rear_joint_in := -1.0
var _ice_timer := 0.0
var _creak_cool := 0.0
var _last_lean := Vector3.ZERO
var _last_lengths := {}
var _clunk_cool := {}
var _transponder_in := 0.0
var _pump_timer := 0.0
var _last_litres := -1.0
var _arm: Node3D
var _arm_joints: Array[Node3D] = []
var _arm_last: Array[Quaternion] = []
var _body: RoverBody
var _airlock_was := false
var _drone: DroneCamera
var _drone_last := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _last_take := {}
var _spawn_wait := -1.0


func setup(rover: Rover, effects: RoverEffects, audio_tuning: AudioTuning) -> void:
	_rover = rover
	_effects = effects
	fx = effects.tuning
	tuning = audio_tuning if audio_tuning else AudioTuning.new()


func _ready() -> void:
	# Runs through pauses: the shelter (which pauses the world) still has its sounds.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_noise.frequency = 0.7
	engine_rpm = fx.idle_rpm
	for child in _rover.get_children():
		if child is VehicleWheel3D:
			_wheels.append(child)
			_last_lengths[child] = child.wheel_rest_length
			_clunk_cool[child] = 0.0
	if _wheels.size() >= 2:
		var zs := _wheels.map(func(w: VehicleWheel3D) -> float: return w.position.z)
		_wheelbase = maxf(zs.max() - zs.min(), 1.0)

	for rpm in SoundBank.ENGINE_BANDS:
		# On and off load fire in step (made from the same firings), so play them in step
		# and the throttle blends one sound rather than two.
		var at := _rng.randf() * 2.0
		var on := _loop_player(SoundBank.engine_loop(rpm, true), &"Vehicle", "Engine%dOn" % rpm, at)
		var off := _loop_player(SoundBank.engine_loop(rpm, false), &"Vehicle", "Engine%dOff" % rpm, at)
		_engine.append({rpm = rpm, on = on, off = off})
	for key in ["engine/turbo", "engine/gear_whine", "vehicle/roll_paved", "vehicle/roll_loose",
			"vehicle/roll_ice", "vehicle/skid_squeal", "vehicle/skid_scrub", "vehicle/skid_ice",
			"vehicle/wind_hull", "vehicle/wind_whistle", "vehicle/rattle", "cabin/cabin_air",
			"machines/drone_rotors", "machines/fuel_pump"]:
		var bus := &"Cabin" if key.begins_with("cabin") or key.begins_with("machines/drone") else &"Vehicle"
		_loops[key.get_file()] = _loop_player(SoundBank.loop(key), bus, key.get_file().to_pascal_case())
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.name = "Shot%d" % i
		p.bus = &"Vehicle"
		add_child(p)
		_shots.append(p)
	for i in 6:
		var p := AudioStreamPlayer3D.new()
		p.name = "Spot%d" % i
		p.bus = &"Vehicle"
		p.unit_size = 4.0
		p.panning_strength = 0.5  # inside the cab sounds come from around you, not hard left
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_shots_3d.append(p)
	_starter = AudioStreamPlayer.new()
	_starter.name = "Starter"
	_starter.bus = &"Vehicle"
	add_child(_starter)

	_arm = _rover.get_node_or_null(^"RobotArm") as Node3D
	if _arm:
		for joint_name in ["Base", "Shoulder", "Elbow", "Wrist", "ClawLeft"]:
			var j := _arm.find_child(joint_name, true, false) as Node3D
			if j:
				_arm_joints.append(j)
				_arm_last.append(j.quaternion)
		_servo = AudioStreamPlayer3D.new()
		_servo.name = "Servo"
		_servo.bus = &"Vehicle"
		_servo.stream = SoundBank.loop("machines/servo")
		_servo.unit_size = 4.0
		_servo.volume_db = -80.0
		add_child(_servo)
		_servo.position = _arm.position
		_servo.play()
		if _arm.has_signal(&"action_started"):
			_arm.action_started.connect(func(_l: String, _s: float) -> void: _arm_clunk())
			_arm.action_finished.connect(func(_m: String) -> void: _arm_clunk())
	_body = _rover.get_node_or_null(^"Body/Exterior") as RoverBody
	_drone = _rover.get_node_or_null(^"DroneCamera") as DroneCamera
	var tank := _rover.get_node_or_null(^"FuelTank") as FuelTank
	if tank:
		tank.ran_low.connect(func() -> void: _shot(SoundBank.get_sound("cabin/dash_alert"), tuning.alert_db, 1.0, &"Cabin"))
		tank.changed.connect(_on_fuel_changed)
	_effects.knocked.connect(_on_knock)
	_transponder_in = _rng.randf_range(tuning.transponder_min_s * 0.5, tuning.transponder_max_s)

	var ambience := WorldAmbience.new()
	ambience.name = "WorldAmbience"
	ambience.setup(self, tuning)
	add_child(ambience)

	if tuning.start_on_spawn:
		# Turned a moment after spawning, once it's clear whether the driver is out at a
		# shelter (then it waits until they're back in).
		engine_state = EngineState.STOPPED
		_gate = 0.0
		_spawn_wait = 0.3


func rover() -> Rover:
	return _rover


## True while the drone is flying (the camera is outside).
func drone_out() -> bool:
	return _drone != null and _drone.flying


## Turn the key: starter, catch, idle. Does nothing if the engine is already running.
func start_engine() -> void:
	if engine_state != EngineState.STOPPED:
		return
	engine_state = EngineState.STARTING
	_state_time = 0.0
	_gate = 0.0
	starts += 1
	_starter.stream = SoundBank.get_sound("engine/engine_start")
	_starter.volume_db = tuning.engine_db
	_starter.play()


## Switch off: the revs die, the engine rocks on its mounts, the exhaust ticks as it cools.
func stop_engine() -> void:
	if engine_state == EngineState.STOPPED:
		return
	engine_state = EngineState.STOPPED
	_state_time = 0.0
	stops += 1
	_starter.stream = SoundBank.get_sound("engine/engine_stop")
	_starter.volume_db = tuning.engine_db
	_starter.play()


func _process(delta: float) -> void:
	var paused := get_tree().paused
	var out := paused and _body != null and _body.airlock_open
	if _spawn_wait >= 0.0:
		_spawn_wait -= delta
		in_shelter = out
		if _spawn_wait < 0.0 and not out and _rover.engine_running:
			start_engine()
	elif out != in_shelter:
		in_shelter = out
		if out:
			stop_engine()
		elif _rover.engine_running:
			start_engine()
	if paused and not in_shelter:
		_set_paused(true)  # the pause menu holds the rover's sounds where they are
		return
	_set_paused(false)
	_time += delta
	_state_time += delta
	_follow_engine_switch()
	_update_engine(delta)
	if in_shelter:
		_quiet_while_out(delta)
	else:
		_update_road(delta)
		_update_air(delta)
		_update_body(delta)
		_update_cab(delta)
		_update_machines(delta)
	_update_airlock()


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	# Suspension knocks: a wheel's spring moving fast enough to bottom or top out.
	for wheel in _wheels:
		var length := wheel.wheel_rest_length
		if wheel.is_in_contact():
			length = (wheel.global_position - wheel.get_contact_point()).dot(_rover.global_basis.y) - wheel.wheel_radius
		var speed := absf(length - _last_lengths[wheel]) / maxf(delta, 0.0001)
		_last_lengths[wheel] = length
		_clunk_cool[wheel] = maxf(_clunk_cool[wheel] - delta, 0.0)
		if speed > tuning.clunk_threshold and _clunk_cool[wheel] <= 0.0:
			_clunk_cool[wheel] = 0.3
			var strength := clampf((speed - tuning.clunk_threshold) / (tuning.clunk_threshold * 2.0), 0.15, 1.0)
			_shot_3d(_take("vehicle/clunk"), tuning.clunk_db + linear_to_db(strength), wheel.position + Vector3.UP * 0.6)


# --- engine ------------------------------------------------------------------------------

func _follow_engine_switch() -> void:
	if not _rover.engine_running and engine_state != EngineState.STOPPED:
		stop_engine()
	elif _rover.engine_running and engine_state == EngineState.STOPPED and not in_shelter \
			and _state_time > 1.0 and _spawn_wait < 0.0:
		start_engine()


func _update_engine(delta: float) -> void:
	var speed_frac := clampf(absf(_rover.forward_speed) / maxf(_rover.tuning.top_speed_mps, 1.0), 0.0, 1.0)
	var throttle := _rover.throttle if not in_shelter else 0.0
	# The gearbox: the revs climb through each gear and drop at the shift.
	var span := 1.0 / fx.gears
	gear = mini(int(speed_frac / span), fx.gears - 1) + 1
	var within := clampf((speed_frac - (gear - 1) * span) / span, 0.0, 1.0)
	var rev_range := fx.max_rpm - fx.idle_rpm
	var target := fx.idle_rpm
	if absf(_rover.forward_speed) > 0.5:
		target = fx.idle_rpm + rev_range * (0.2 + 0.65 * within)
	target += throttle * fx.throttle_flare * rev_range
	if _rover.spinning_wheels > 0:
		target = lerpf(target, fx.max_rpm * 1.02, throttle * 0.85)
	# A big engine never idles quite evenly.
	target += _noise.get_noise_1d(_time * 0.9) * tuning.idle_wander_rpm * (1.0 - clampf(throttle * 2.0, 0.0, 1.0))
	# The limiter: at the top the spark is cut and the revs bounce.
	_cut_timer -= delta
	if target >= fx.max_rpm and engine_rpm >= fx.max_rpm * 0.985:
		if _cut_timer <= 0.0:
			_cut = 1.0 - _cut
			_cut_timer = 0.07 if _cut > 0.5 else 0.11
	else:
		_cut = 0.0
	target = minf(target, fx.max_rpm) - _cut * 160.0

	match engine_state:
		EngineState.STOPPED:
			target = 0.0
			_gate = move_toward(_gate, 0.0, delta / 0.25)
		EngineState.STARTING:
			# The start clip carries the sound until the idle loops take over.
			var t := _state_time
			var catch_at := SoundBank.START_IDLE_AT - 1.9
			target = 0.0 if t < catch_at else fx.idle_rpm
			if t >= catch_at and engine_rpm < 200.0:
				engine_rpm = fx.idle_rpm
			_gate = smoothstep(SoundBank.START_IDLE_AT - 0.35, SoundBank.START_IDLE_AT + 0.2, t)
			# Pressing on while it's still settling cuts the wait short.
			if t > catch_at + 0.3 and throttle > 0.3:
				_gate = maxf(_gate, minf((t - catch_at - 0.3) * 3.0, 1.0))
			if _gate >= 1.0:
				engine_state = EngineState.RUNNING
		EngineState.RUNNING:
			_gate = move_toward(_gate, 1.0, delta / 0.3)
	var rate := fx.rev_rate * (1.6 if target > engine_rpm else 1.0)
	engine_rpm = lerpf(engine_rpm, target, 1.0 - exp(-rate * delta))
	if engine_state == EngineState.STOPPED and engine_rpm < 5.0:
		engine_rpm = 0.0

	# Gear changes: a clunk through the floor and a moment off the throttle.
	if gear != _last_gear:
		if gear > _last_gear and absf(_rover.forward_speed) > 2.0 and engine_state == EngineState.RUNNING:
			shifts += 1
			_lift = 0.24
			_shot_3d(_take("engine/shift"), tuning.shift_db, Vector3(0.0, 0.9, 1.2))
		_last_gear = gear
	_lift = maxf(_lift - delta, 0.0)

	var rev := clampf((engine_rpm - fx.idle_rpm) / maxf(rev_range, 1.0), 0.0, 1.0)
	var load_target := clampf(throttle + tuning.idle_load * (1.0 - rev * 2.5), 0.0, 1.0)
	if _lift > 0.0 or _cut > 0.5:
		load_target = 0.0
	var before := load_heard
	load_heard = lerpf(load_heard, load_target, 1.0 - exp(-tuning.load_rate * delta))
	_load_history = maxf(_load_history - delta * 2.5, before)

	# Turbo: spools with revs under load; a sharp lift from boost dumps it with a pssh.
	var boost_target := clampf(rev * 1.4, 0.0, 1.0) * clampf((load_heard - 0.3) / 0.6, 0.0, 1.0)
	var up := delta / tuning.turbo_spool_s
	boost = move_toward(boost, boost_target, up if boost_target > boost else up * 2.5)
	if boost > 0.45 and _load_history - load_heard > 0.45:
		_shot(SoundBank.get_sound("engine/blowoff"), tuning.blowoff_db + linear_to_db(boost), _rng.randf_range(0.92, 1.08))
		boost *= 0.35
		_load_history = load_heard
	levels.turbo = boost * boost * _gate
	_set_loop("turbo", levels.turbo, tuning.turbo_db, 0.55 + 0.75 * boost + 0.15 * rev)
	_set_loop("gear_whine", speed_frac * (0.35 + 0.65 * load_heard) * _gate, tuning.gear_whine_db, 0.3 + 1.2 * speed_frac)

	# The engine loops: the two bands either side of the revs, on and off load.
	var bands := SoundBank.ENGINE_BANDS
	var r := maxf(engine_rpm, 1.0)
	var k := 0
	while k < bands.size() - 2 and r >= bands[k + 1]:
		k += 1
	var x := clampf((r - bands[k]) / (bands[k + 1] - bands[k]), 0.0, 1.0)
	var on_w := sqrt(load_heard)
	var off_w := sqrt(1.0 - load_heard)
	var gate := _gate * clampf(engine_rpm / (fx.idle_rpm * 0.5), 0.0, 1.0)
	for i in _engine.size():
		var w := 0.0
		if i == k:
			w = cos(x * PI * 0.5)
		elif i == k + 1:
			w = sin(x * PI * 0.5)
		var e: Dictionary = _engine[i]
		var pitch := clampf(r / e.rpm, 0.3, 2.5)
		# A band's pair pauses and resumes together, so the two stay in step.
		var silent := w * gate < 0.0005
		for pair in [[e.on, on_w], [e.off, off_w]]:
			var p: AudioStreamPlayer = pair[0]
			var level: float = w * pair[1] * gate
			p.volume_db = -80.0 if level < 0.0005 else tuning.engine_db + linear_to_db(level)
			p.pitch_scale = pitch
			p.stream_paused = silent
	levels.engine = gate * (0.55 + 0.35 * rev + 0.25 * load_heard)


# --- tyres, air, body --------------------------------------------------------------------

func _update_road(delta: float) -> void:
	var speed := absf(_rover.forward_speed)
	var t := 1.0 - exp(-10.0 * delta)
	var kinds := [0.0, 0.0, 0.0]  # SurfaceType.Kind PAVED, LOOSE, ICE
	var grounded := 0.0
	for wheel in _wheels:
		if not wheel.is_in_contact():
			continue
		var s := _rover.surface_under(wheel)
		if s == null:
			continue
		grounded += 1.0
		match s.kind:
			SurfaceType.Kind.PAVED:
				kinds[0] += s.sound_hum
			SurfaceType.Kind.LOOSE:
				kinds[1] += (s.sound_hum + s.sound_grit) * 0.5
			_:
				kinds[2] += 1.0
	var n := maxf(_wheels.size(), 1.0)
	for i in 3:
		kinds[i] /= n
	var road := pow(clampf(speed / tuning.road_full_speed, 0.0, 1.25), 0.8)
	var pitch := 0.65 + 0.55 * clampf(speed / tuning.road_full_speed, 0.0, 1.3)
	levels.road_hum = lerpf(levels.road_hum, road * (kinds[0] + kinds[1] + kinds[2]), t)
	levels.road_grit = lerpf(levels.road_grit, road * kinds[1], t)
	_set_loop("roll_paved", road * kinds[0], tuning.road_db, pitch)
	_set_loop("roll_loose", road * kinds[1], tuning.road_db, pitch * 0.95)
	_set_loop("roll_ice", road * kinds[2], tuning.road_db, pitch)

	# Slab joints on concrete: front axle, then the rear a wheelbase later.
	if kinds[0] > 0.4 and speed > 4.0:
		_joint_travel += speed * delta
		if _joint_travel >= tuning.road_joint_spacing_m * _rng.randf_range(0.92, 1.08):
			_joint_travel = 0.0
			_joint_knock(speed, 1.6)
			_rear_joint_in = _wheelbase / speed
	if _rear_joint_in >= 0.0:
		_rear_joint_in -= delta
		if _rear_joint_in < 0.0:
			_joint_knock(speed, -1.6)

	# Ice: the sheet cracks now and then under the weight.
	if kinds[2] > 0.3 and speed > 2.0:
		_ice_timer -= delta * clampf(speed / tuning.road_full_speed, 0.3, 1.2)
		if _ice_timer <= 0.0:
			_ice_timer = _rng.randf_range(0.5, 1.5) * tuning.ice_crack_every_s
			_shot(_take("world/ice_crack"), tuning.ice_crack_db + _rng.randf_range(-6.0, 0.0), _rng.randf_range(0.85, 1.15))

	# Sliding: squeal on hard ground, a gritty scrub on dirt, a glassy hiss on ice.
	var slipping := float(_rover.spinning_wheels + _rover.locked_wheels) / n
	var side := absf(_rover.linear_velocity.dot(_rover.global_basis.x))
	var slide := clampf((side - 2.0) / 6.0, 0.0, 1.0) * grounded / n
	var surface := _rover.surface
	var squeal := maxf(slipping, slide) * clampf(maxf(speed, _rover.linear_velocity.length()) / 4.0, 0.0, 1.0)
	levels.skid = lerpf(levels.skid, squeal * (surface.sound_skid if surface else 1.0), t)
	var total := maxf(kinds[0] + kinds[1] + kinds[2], 0.001)
	var wob := 0.04 * sin(_time * 7.0)
	_set_loop("skid_squeal", levels.skid * kinds[0] / total, tuning.skid_db, 0.92 + 0.15 * speed / 26.0 + wob)
	_set_loop("skid_scrub", levels.skid * kinds[1] / total * 1.4, tuning.skid_db, 0.9 + 0.2 * speed / 26.0)
	_set_loop("skid_ice", levels.skid * kinds[2] / total * 2.5, tuning.skid_db, 0.95 + 0.1 * speed / 26.0)


func _joint_knock(speed: float, z: float) -> void:
	var loud := clampf(speed / 20.0, 0.35, 1.1)
	_shot_3d(_take("vehicle/road_joint"), tuning.road_joint_db + linear_to_db(loud), Vector3(0.0, 0.4, z),
		_rng.randf_range(0.9, 1.1))


func _update_air(delta: float) -> void:
	var t := 1.0 - exp(-10.0 * delta)
	var air := _rover.linear_velocity.length()
	var frac := air / tuning.wind_full_speed
	var gust := tuning.still_air + (1.0 - tuning.still_air) * frac * frac
	levels.wind = lerpf(levels.wind, clampf(gust, 0.0, 1.6), t)
	_set_loop("wind_hull", levels.wind, tuning.wind_db, 0.7 + 0.6 * clampf(frac, 0.0, 1.5))
	var whistle := clampf((air - tuning.whistle_from_speed) / 12.0, 0.0, 1.2)
	_set_loop("wind_whistle", whistle * whistle * (0.8 + 0.2 * _noise.get_noise_1d(_time * 2.0 + 40.0)),
		tuning.whistle_db, 0.9 + 0.15 * clampf(frac, 0.0, 1.5))


func _update_body(delta: float) -> void:
	var speed := absf(_rover.forward_speed)
	var t := 1.0 - exp(-6.0 * delta)
	var lean := _effects.body_lean_deg
	var lean_rate := (lean - _last_lean).length() / maxf(delta, 0.0001)
	_last_lean = lean
	var rough := clampf(_rover.surface_rumble * 4.0, 0.0, 1.0) * clampf(speed / 6.0, 0.0, 1.0)
	levels.rattle = lerpf(levels.rattle, clampf(rough + lean_rate * 0.02, 0.0, 1.0), t)
	_set_loop("rattle", levels.rattle, tuning.rattle_db, 0.95 + 0.1 * _noise.get_noise_1d(_time * 0.5 + 9.0))
	# The frame creaks as the body twists: on rough ground, and when it rolls and pitches.
	_creak_cool -= delta
	var chance := (clampf((lean_rate - 3.0) / 10.0, 0.0, 1.0) * 1.2 + rough * 0.6) * delta
	if _creak_cool <= 0.0 and _rng.randf() < chance:
		_creak_cool = _rng.randf_range(0.8, 2.5)
		var spot: Vector3 = CAB_SPOTS[_rng.randi() % CAB_SPOTS.size()]
		_shot_3d(_take("vehicle/creak"), tuning.creak_db + _rng.randf_range(-6.0, 0.0), spot, _rng.randf_range(0.85, 1.15))


func _update_cab(delta: float) -> void:
	_set_loop("cabin_air", 1.0, tuning.cabin_air_db, 1.0)
	_transponder_in -= delta
	if _transponder_in <= 0.0:
		_transponder_in = _rng.randf_range(tuning.transponder_min_s, tuning.transponder_max_s)
		_shot(_take("cabin/transponder"), tuning.transponder_db, 1.0, &"Cabin")


func _update_machines(delta: float) -> void:
	# The arm's servos whine with how fast its joints are turning.
	if _servo:
		var turn := 0.0
		for i in _arm_joints.size():
			var q := _arm_joints[i].quaternion
			turn += _arm_last[i].angle_to(q)
			_arm_last[i] = q
		var rate := turn / maxf(delta, 0.0001)
		levels.servo = lerpf(levels.servo, clampf(rate / 1.2, 0.0, 1.0), 1.0 - exp(-12.0 * delta))
		_set_player(_servo, levels.servo, tuning.servo_db, 0.75 + 0.5 * levels.servo)
	# The drone: rotors, working harder when it moves.
	var flying := _drone != null and _drone.flying
	var drone_speed := 0.0
	if _drone:
		drone_speed = (_drone.global_position - _drone_last).length() / maxf(delta, 0.0001)
		_drone_last = _drone.global_position
	_set_loop("drone_rotors", 1.0 if flying else 0.0, tuning.drone_db, 0.95 + clampf(drone_speed / 20.0, 0.0, 0.25))
	# The fuel pump, while fuel is going in.
	_pump_timer = maxf(_pump_timer - delta, 0.0)
	levels.pump = move_toward(levels.pump, 1.0 if _pump_timer > 0.0 else 0.0, delta * 3.0)
	_set_loop("fuel_pump", levels.pump, tuning.fuel_pump_db, 1.0)


func _quiet_while_out(delta: float) -> void:
	for key in _loops:
		var p: AudioStreamPlayer = _loops[key]
		p.volume_db = move_toward(p.volume_db, -80.0, delta * 60.0)
	if _servo:
		_servo.volume_db = -80.0


func _update_airlock() -> void:
	if _body == null:
		return
	if _body.airlock_open != _airlock_was:
		_airlock_was = _body.airlock_open
		var s := SoundBank.get_sound("machines/airlock_open" if _airlock_was else "machines/airlock_close")
		_shot_3d(s, tuning.airlock_db, AIRLOCK_SPOT)


func _on_knock(strength: float) -> void:
	var heavy := strength > 0.55
	var s := _take("vehicle/impact_heavy" if heavy else "vehicle/impact_light")
	_shot(s, tuning.impact_db + linear_to_db(strength), _rng.randf_range(0.9, 1.08))


func _on_fuel_changed(litres: float, _capacity: float) -> void:
	if _last_litres >= 0.0 and litres > _last_litres + 0.0001 and not get_tree().paused:
		_pump_timer = 0.6
	_last_litres = litres


func _arm_clunk() -> void:
	if _arm:
		_shot_3d(_take("machines/arm_clunk"), tuning.arm_clunk_db, _arm.position + Vector3.UP * 0.4)


# --- players -------------------------------------------------------------------------------

func _loop_player(stream: AudioStream, bus: StringName, node_name: String, at := -1.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.stream = stream
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	if stream:
		p.play(at if at >= 0.0 else _rng.randf() * stream.get_length())
	return p


func _set_loop(key: String, level: float, db: float, pitch: float) -> void:
	_set_player(_loops[key], level, db, pitch)


## Silent players are paused so they cost nothing; they pick up again where they were.
func _set_player(p: Node, level: float, db: float, pitch: float) -> void:
	var silent := level < 0.0005
	p.volume_db = -80.0 if silent else db + linear_to_db(level)
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	p.stream_paused = silent


func _set_paused(on: bool) -> void:
	for e in _engine:
		var silent: bool = e.on.volume_db <= -79.0 and e.off.volume_db <= -79.0
		e.on.stream_paused = on or silent
		e.off.stream_paused = on or silent
	for p: AudioStreamPlayer in _loops.values():
		p.stream_paused = on or p.volume_db <= -79.0
	_starter.stream_paused = on
	for p in _shots:
		p.stream_paused = on
	for p in _shots_3d:
		p.stream_paused = on
	if _servo:
		_servo.stream_paused = on or _servo.volume_db <= -79.0


## A random take of a numbered sound, never the same one twice running.
func _take(prefix: String) -> AudioStream:
	var all := SoundBank.takes(prefix)
	if all.is_empty():
		return null
	var i := _rng.randi() % all.size()
	if all.size() > 1 and i == _last_take.get(prefix, -1):
		i = (i + 1) % all.size()
	_last_take[prefix] = i
	return all[i]


func _shot(stream: AudioStream, db: float, pitch := 1.0, bus := &"Vehicle") -> void:
	if stream == null:
		return
	var p := _free_player(_shots)
	p.stream = stream
	p.bus = bus
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


func _shot_3d(stream: AudioStream, db: float, local_pos: Vector3, pitch := 1.0) -> void:
	if stream == null:
		return
	var p: AudioStreamPlayer3D = _free_player(_shots_3d)
	p.stream = stream
	p.position = local_pos
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


func _free_player(pool: Array) -> Node:
	for p in pool:
		if not p.playing:
			return p
	# All busy: take the one that has played longest.
	var best: Node = pool[0]
	for p in pool:
		if p.get_playback_position() > best.get_playback_position():
			best = p
	return best
