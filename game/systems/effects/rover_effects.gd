class_name RoverEffects
extends Node3D
## Placeholder sound and visual effects for the rover. Child of a Rover.
##
## Sound: engine (revs follow speed through a simple gearbox and flare with the throttle),
## road noise (low roar plus gravel crackle / tyre hiss, set per ground type), wind that
## grows with speed, tyre squeal when a wheel slips, and a thud on hard knocks.
## Visuals: dust, spray or ice powder from each tyre, motes in the air that streak past at
## speed, cabin camera shake, a touch more field of view at speed, and the body leaning
## on its springs in corners and under braking (visual only: the physics body stays put).
##
## The sounds are generated in code (PlaceholderSounds). Drop a recorded loop into any of
## the exported streams to replace one. M mutes all game sound.

const SETTINGS := "user://settings.cfg"

@export var tuning: EffectsTuning
@export_group("Sound overrides")
@export var engine_idle_stream: AudioStream
@export var engine_load_stream: AudioStream
@export var road_hum_stream: AudioStream
@export var road_grit_stream: AudioStream
@export var wind_stream: AudioStream
@export var skid_stream: AudioStream
@export var thud_stream: AudioStream

## Current readouts, for tests and debugging.
var engine_rpm := 0.0
var gear := 1
## Linear loudness 0..~1.5 of each layer before the tuning's dB, keyed by layer name.
var levels := {engine = 0.0, road_hum = 0.0, road_grit = 0.0, wind = 0.0, skid = 0.0}
## Most dust any one tyre is throwing, 0..1.
var dust_level := 0.0
## Total camera shake this frame, in degrees.
var shake_amount := 0.0
## Knocks heard since the rover spawned.
var impacts := 0
## The body's visual lean, degrees: x pitch (+ nose down), z roll (+ left side up).
var body_lean_deg := Vector3.ZERO

var _lean_rate := Vector3.ZERO
var _g_force := Vector3.ZERO  # smoothed acceleration in the rover's frame, in g
## Nodes that lean with the body, and their transforms at rest.
var _leaning := {}

var _rover: Rover
var _camera: CabinCamera
var _players := {}  # layer name -> AudioStreamPlayer
var _thud: AudioStreamPlayer
var _dust := {}  # VehicleWheel3D -> GPUParticles3D
var _motes: GPUParticles3D
var _noise := FastNoiseLite.new()
var _time := 0.0
var _load := 0.0
var _impact := 0.0
var _impact_cooldown := 0.0
var _last_velocity := Vector3.ZERO
var _last_lengths := {}
var _travel := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = EffectsTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "RoverEffects must be a child of a Rover")
	_camera = _rover.get_node_or_null(^"CabinCamera") as CabinCamera
	_noise.frequency = 1.0
	_noise.fractal_octaves = 2
	engine_rpm = tuning.idle_rpm
	_last_velocity = _rover.linear_velocity

	_add_layer(&"engine_idle", engine_idle_stream if engine_idle_stream else PlaceholderSounds.engine_idle())
	_add_layer(&"engine_load", engine_load_stream if engine_load_stream else PlaceholderSounds.engine_load())
	_add_layer(&"road_hum", road_hum_stream if road_hum_stream else PlaceholderSounds.road_hum())
	_add_layer(&"road_grit", road_grit_stream if road_grit_stream else PlaceholderSounds.road_grit())
	_add_layer(&"wind", wind_stream if wind_stream else PlaceholderSounds.wind())
	_add_layer(&"skid", skid_stream if skid_stream else PlaceholderSounds.skid())
	_thud = AudioStreamPlayer.new()
	_thud.name = "Thud"
	_thud.stream = thud_stream if thud_stream else PlaceholderSounds.thud()
	add_child(_thud)

	var dust_mesh := _particle_quad(0.6, true)
	for child in _rover.get_children():
		if child is VehicleWheel3D:
			_dust[child] = _make_dust(dust_mesh, "Dust" + child.name.trim_prefix("Wheel"))
			_last_lengths[child] = child.wheel_rest_length
	_motes = _make_motes()
	for path in [^"Body", ^"RobotArm"]:
		var n := _rover.get_node_or_null(path) as Node3D
		if n:
			_leaning[n] = n.transform

	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		_set_muted(cfg.get_value("audio", "muted", false))


func _notification(what: int) -> void:
	# Hold the loops where they are while the game is paused.
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		for p: AudioStreamPlayer in _players.values():
			p.stream_paused = what == NOTIFICATION_PAUSED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"mute_sound"):
		var muted := not AudioServer.is_bus_mute(0)
		_set_muted(muted)
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS)
		cfg.set_value("audio", "muted", muted)
		cfg.save(SETTINGS)


func _set_muted(muted: bool) -> void:
	AudioServer.set_bus_mute(0, muted)


func _physics_process(delta: float) -> void:
	# Knocks: a sudden change in the body's velocity (landing a jump, hitting something).
	var accel := (_rover.linear_velocity - _last_velocity) / maxf(delta, 0.0001)
	_last_velocity = _rover.linear_velocity
	_update_body_lean(delta, accel)
	_impact_cooldown = maxf(_impact_cooldown - delta, 0.0)
	if accel.length() > tuning.impact_threshold and _impact_cooldown <= 0.0:
		var strength := clampf(accel.length() / (tuning.impact_threshold * 3.0), 0.3, 1.0)
		_impact = maxf(_impact, strength)
		_impact_cooldown = 0.35
		impacts += 1
		_thud.volume_db = tuning.thud_db + linear_to_db(strength)
		_thud.play()
	# How busy the suspension is (bumps), in metres of travel per second.
	var travel := 0.0
	for wheel: VehicleWheel3D in _last_lengths:
		var length := wheel.wheel_rest_length
		if wheel.is_in_contact():
			length = (wheel.global_position - wheel.get_contact_point()).dot(_rover.global_basis.y) - wheel.wheel_radius
		travel += absf(length - _last_lengths[wheel])
		_last_lengths[wheel] = length
	_travel = lerpf(_travel, travel / maxf(delta, 0.0001), 0.2)


func _process(delta: float) -> void:
	_time += delta
	var speed := absf(_rover.forward_speed)
	var top := maxf(_rover.tuning.top_speed_mps, 1.0)
	var speed_frac := clampf(speed / top, 0.0, 1.0)
	var grounded := float(_rover.grounded_wheels) / maxf(_last_lengths.size(), 1.0)
	var surface := _rover.surface
	var slipping := float(_rover.spinning_wheels + _rover.locked_wheels) / maxf(_last_lengths.size(), 1.0)

	_update_engine(delta, speed_frac)
	var t := 1.0 - exp(-10.0 * delta)

	# Road noise: only from wheels on the ground, louder and deeper with speed.
	var road := pow(clampf(speed / tuning.road_full_speed, 0.0, 1.2), 0.8) * grounded
	levels.road_hum = lerpf(levels.road_hum, road * surface.sound_hum, t)
	levels.road_grit = lerpf(levels.road_grit, road * surface.sound_grit, t)
	_set_layer(&"road_hum", levels.road_hum, tuning.road_db, 0.6 + 0.8 * speed_frac)
	_set_layer(&"road_grit", levels.road_grit, tuning.road_db, 0.8 + 0.5 * speed_frac)

	# Wind: a faint draft at rest, rising with the square of airspeed.
	var air := _rover.linear_velocity.length()
	var gust := tuning.still_air + (1.0 - tuning.still_air) * pow(air / tuning.wind_full_speed, 2.0)
	levels.wind = lerpf(levels.wind, clampf(gust, 0.0, 1.6), t)
	_set_layer(&"wind", levels.wind, tuning.wind_db, 0.75 + 0.6 * clampf(air / tuning.wind_full_speed, 0.0, 1.5))

	# Tyre squeal: wheels spinning or locked, or the whole rover sliding sideways.
	var side := absf(_rover.linear_velocity.dot(_rover.global_basis.x))
	var slide := clampf((side - 2.0) / 6.0, 0.0, 1.0) * grounded
	var squeal := maxf(slipping, slide) * clampf(maxf(speed, air) / 4.0, 0.0, 1.0)
	levels.skid = lerpf(levels.skid, squeal * surface.sound_skid, t)
	_set_layer(&"skid", levels.skid, tuning.skid_db, 0.92 + 0.15 * speed_frac + 0.05 * sin(_time * 7.0))

	_apply_body_lean()
	_update_dust(speed)
	_update_motes(speed_frac)
	_update_camera(delta, speed_frac)


## A simple gearbox: the revs climb through each gear and drop at the shift, flare with
## the throttle, and run up to the limiter when the tyres spin.
func _update_engine(delta: float, speed_frac: float) -> void:
	var span := 1.0 / tuning.gears
	gear = mini(int(speed_frac / span), tuning.gears - 1) + 1
	var within := clampf((speed_frac - (gear - 1) * span) / span, 0.0, 1.0)
	var rev_range := tuning.max_rpm - tuning.idle_rpm
	var target := tuning.idle_rpm
	if absf(_rover.forward_speed) > 0.5:
		target = tuning.idle_rpm + rev_range * (0.2 + 0.65 * within)
	target += _rover.throttle * tuning.throttle_flare * rev_range
	if _rover.spinning_wheels > 0:
		target = lerpf(target, tuning.max_rpm, _rover.throttle * 0.8)
	target = minf(target, tuning.max_rpm)
	if not _rover.engine_running:
		target = 0.0
	engine_rpm = lerpf(engine_rpm, target, 1.0 - exp(-tuning.rev_rate * delta))
	_load = lerpf(_load, _rover.throttle, 1.0 - exp(-8.0 * delta))

	# Fades out as the revs die when the engine stalls.
	var alive := clampf(engine_rpm / tuning.idle_rpm, 0.0, 1.0)
	var rev := clampf(engine_rpm / tuning.max_rpm, 0.0, 1.0)
	levels.engine = alive * (0.55 + 0.35 * rev + 0.25 * _load)
	# Four-stroke four-cylinder: two firings per turn of the crank.
	var pitch := maxf(engine_rpm / 60.0 * 2.0 / PlaceholderSounds.ENGINE_BASE_HZ, 0.05)
	_set_layer(&"engine_idle", levels.engine * (1.0 - _load * 0.7), tuning.engine_db, pitch)
	_set_layer(&"engine_load", levels.engine * _load, tuning.engine_db, pitch)


## The body leans away from the turn and pitches against acceleration, on a soft spring
## that overshoots a little, like a tall vehicle on long-travel suspension.
func _update_body_lean(delta: float, accel: Vector3) -> void:
	var b := _rover.global_basis
	var g := Vector3(accel.dot(b.x), accel.dot(b.y), accel.dot(b.z)) / 9.8
	# Knocks and landings are far above any cornering force; don't let them fling the body.
	g = g.clamp(Vector3(-1.5, -1.5, -1.5), Vector3(1.5, 1.5, 1.5))
	if _rover.grounded_wheels == 0:
		g = Vector3.ZERO
	_g_force = _g_force.lerp(g, 1.0 - exp(-20.0 * delta))
	var limit := tuning.body_max_lean_deg
	var target := Vector3(
		clampf(-_g_force.z * tuning.body_pitch_deg_per_g, -limit, limit), 0.0,
		clampf(_g_force.x * tuning.body_roll_deg_per_g, -limit, limit))
	var w := TAU * tuning.body_spring_hz
	_lean_rate += ((target - body_lean_deg) * w * w - _lean_rate * 2.0 * tuning.body_damping * w) * delta
	body_lean_deg += _lean_rate * delta
	body_lean_deg = body_lean_deg.clamp(Vector3(-limit, 0.0, -limit), Vector3(limit, 0.0, limit))


func _apply_body_lean() -> void:
	var pivot := Vector3(0.0, tuning.body_roll_centre, 0.0)
	var lean := Transform3D(Basis.from_euler(body_lean_deg * (PI / 180.0)), Vector3.ZERO)
	lean = Transform3D(Basis.IDENTITY, pivot) * lean * Transform3D(Basis.IDENTITY, -pivot)
	for n: Node3D in _leaning:
		n.transform = lean * _leaning[n]
	if _camera:
		_camera.body_lean = lean
		# The head lags the cabin: it rolls out of the turn and slides toward the outside,
		# and nods forward under braking.
		var sway := tuning.head_sway_deg_per_g
		_camera.head_sway_deg = Vector3(-_g_force.z * sway * 0.6, 0.0, _g_force.x * sway)
		_camera.head_slide = Vector3(-_g_force.x, 0.0, -_g_force.z * 0.5) * tuning.head_slide_m_per_g


func _update_dust(speed: float) -> void:
	dust_level = 0.0
	for wheel: VehicleWheel3D in _dust:
		var p: GPUParticles3D = _dust[wheel]
		var s := _rover.surface_under(wheel)
		var amount := 0.0
		if s != null:
			p.global_position = wheel.get_contact_point() + Vector3.UP * 0.1
			var slip := tuning.slip_dust if _rover.tire_state(wheel) != Rover.Tire.GRIP else 0.0
			amount = s.dust * (clampf(speed / tuning.dust_full_speed, 0.0, 1.0) + slip)
			var mat := p.process_material as ParticleProcessMaterial
			mat.color = s.dust_color
		amount = clampf(amount, 0.0, 1.0)
		dust_level = maxf(dust_level, amount)
		p.emitting = amount > 0.03
		p.amount_ratio = amount


func _update_motes(speed_frac: float) -> void:
	if _motes:
		_motes.amount_ratio = 0.4 + 0.6 * speed_frac


func _update_camera(delta: float, speed_frac: float) -> void:
	_impact = move_toward(_impact, 0.0, delta * 3.0)
	var rumble := tuning.road_shake_deg * speed_frac * (0.3 + _rover.surface_rumble * 4.0) \
		* float(_rover.grounded_wheels) / maxf(_last_lengths.size(), 1.0)
	var bumps := clampf(_travel * 0.04, 0.0, 1.0) * tuning.road_shake_deg * 2.0
	var shiver := tuning.idle_shake_deg * clampf(engine_rpm / tuning.idle_rpm, 0.0, 2.0)
	var kick := tuning.impact_shake_deg * _impact * _impact
	shake_amount = (rumble + bumps + shiver + kick) * tuning.camera_shake
	if _camera == null:
		return
	var n := _time * (14.0 + 10.0 * speed_frac)
	var shake := Vector3(_noise.get_noise_2d(n, 0.0), _noise.get_noise_2d(n, 50.0) * 0.5,
		_noise.get_noise_2d(n, 100.0) * 0.7)
	_camera.shake_deg = shake * shake_amount
	_camera.shake_offset = Vector3(0.0, _noise.get_noise_2d(n, 150.0), 0.0) * shake_amount * 0.004
	_camera.fov_boost = tuning.speed_fov_deg * speed_frac * speed_frac


func _add_layer(key: StringName, stream: AudioStream) -> void:
	var p := AudioStreamPlayer.new()
	p.name = String(key).to_pascal_case()
	p.stream = stream
	p.volume_db = -80.0
	add_child(p)
	p.play()
	_players[key] = p


func _set_layer(key: StringName, level: float, db: float, pitch: float) -> void:
	var p: AudioStreamPlayer = _players[key]
	p.volume_db = db + linear_to_db(maxf(level, 0.0001))
	p.pitch_scale = clampf(pitch, 0.05, 8.0)


## A soft round billboard for dust and motes. Unshaded, because a lit billboard under the
## overhead roof light comes out as dark blotches; the scene's fog still tints it.
func _particle_quad(size: float, unshaded: bool) -> QuadMesh:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.disable_receive_shadows = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.roughness = 1.0
	if not unshaded or size > 0.1:
		mat.proximity_fade_enabled = true  # no hard edge where a puff meets the ground
		mat.proximity_fade_distance = 0.6
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	return quad


func _make_dust(mesh: QuadMesh, node_name: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = 48
	p.lifetime = 1.6
	p.local_coords = false
	p.emitting = false
	p.draw_pass_1 = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-6, -2, -10), Vector3(12, 8, 20))
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0.0, 0.7, -1.0)  # up and out behind the tyre
	m.spread = 35.0
	m.initial_velocity_min = 1.0
	m.initial_velocity_max = 3.5
	m.inherit_velocity_ratio = 0.25
	m.gravity = Vector3(0.0, -1.2, 0.0)
	m.damping_min = 1.5
	m.damping_max = 3.0
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(0.2, 0.05, 0.3)
	m.scale_min = 0.5
	m.scale_max = 1.1
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 2.2))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	m.color_ramp = fade_tex
	p.process_material = m
	add_child(p)
	return p


func _make_motes() -> GPUParticles3D:
	if tuning.air_motes <= 0:
		return null
	var p := GPUParticles3D.new()
	p.name = "AirMotes"
	p.amount = tuning.air_motes
	p.lifetime = 4.0
	p.preprocess = 4.0
	p.local_coords = false
	p.position = Vector3(0.0, 1.6, 18.0)  # a box of air ahead of the rover
	p.draw_pass_1 = _particle_quad(0.035, true)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -10, -140), Vector3(80, 20, 180))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(10.0, 3.0, 22.0)
	m.direction = Vector3(1.0, 0.05, 0.3)  # a slow draft across the road
	m.spread = 25.0
	m.initial_velocity_min = 0.3
	m.initial_velocity_max = 1.4
	m.gravity = Vector3.ZERO
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 0.4
	m.turbulence_influence_min = 0.02
	m.turbulence_influence_max = 0.08
	m.color = Color(0.85, 0.85, 0.9, 0.55)
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	m.color_ramp = fade_tex
	p.process_material = m
	add_child(p)
	return p
