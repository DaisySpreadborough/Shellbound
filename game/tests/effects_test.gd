extends SceneTree
## Headless checks for the rover's sound and visual effects: the sound files, engine
## revs, gears and turbo, start-up and shut-down, road noise, wind, tyre squeal, the world
## ambience, dust, knocks, camera shake, pause and mute.
##   godot --headless --path game --script res://tests/effects_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"
const LAKE := Vector3(-58.0, 0.6, 650.0)
const DIRT := Vector3(-120.0, 0.6, -150.0)

var _failures: Array[String] = []
var track: Node
var rover: Rover
var fx: RoverEffects
var cam: CabinCamera


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Most checks want a running engine from the first frame; _start_checks turns the
	# key itself.
	var audio_tuning := load(RoverEffects.DEFAULT_AUDIO) as AudioTuning
	audio_tuning.start_on_spawn = false
	_sound_checks()
	await _start_checks(audio_tuning)
	await _driving_checks()
	await _ice_checks()
	await _body_lean_checks()
	await _knock_and_stall_checks()
	await _pause_and_mute_checks()
	if _failures.is_empty():
		print("EFFECTS TEST PASSED")
	else:
		print("EFFECTS TEST FAILED: %d check(s)" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _sound_checks() -> void:
	var started := Time.get_ticks_msec()
	var missing: Array[String] = []
	for rpm in SoundBank.ENGINE_BANDS:
		for on in [true, false]:
			var e := SoundBank.engine_loop(rpm, on)
			if e == null or not (e as AudioStreamOggVorbis).loop or e.get_length() < 2.0:
				missing.append("engine %d %s" % [rpm, on])
	_check(missing.is_empty(), "every engine loop is there and loops %s" % [missing])
	for key in ["engine/turbo", "engine/gear_whine", "vehicle/roll_paved", "vehicle/roll_loose",
			"vehicle/roll_ice", "vehicle/skid_squeal", "vehicle/skid_scrub", "vehicle/skid_ice",
			"vehicle/wind_hull", "vehicle/wind_whistle", "vehicle/rattle", "cabin/cabin_air",
			"machines/servo", "machines/drone_rotors", "machines/fuel_pump", "world/world_bed",
			"world/shelter_bed", "world/tower_hum"]:
		var l := SoundBank.loop(key)
		_check(l != null and l.loop, "%s loops" % key)
	var start := SoundBank.get_sound("engine/engine_start")
	_check(start != null and start.get_length() > SoundBank.START_IDLE_AT, "the start clip runs past the idle hand-over")
	_check(SoundBank.loop("engine/turbo").loop and not SoundBank.get_sound("engine/turbo").loop,
		"looping a sound doesn't change the one-shot copy")
	for prefix in ["vehicle/creak", "vehicle/clunk", "vehicle/impact_heavy", "vehicle/road_joint",
			"engine/shift", "world/groan", "world/boom", "world/howl", "world/clank", "world/machine",
			"world/ice_crack", "cabin/transponder", "machines/arm_clunk"]:
		_check(SoundBank.takes(prefix).size() >= 2, "%s has several takes (%d)" % [prefix, SoundBank.takes(prefix).size()])
	print("loaded the sounds in %d ms" % (Time.get_ticks_msec() - started))
	_check(AudioServer.get_bus_index(&"World") > 0 and AudioServer.get_bus_index(&"Vehicle") > 0,
		"the Vehicle and World buses exist")


## Turning the key at spawn: the starter clip plays, the idle loops take over, and the
## engine switches off and on again with the fuel.
func _start_checks(audio_tuning: AudioTuning) -> void:
	audio_tuning.start_on_spawn = true
	await _start(DIRT)
	var audio := fx.audio
	_check(audio.starts == 1, "the engine is started at spawn")
	var starter := audio.get_node("Starter") as AudioStreamPlayer
	_check(starter.playing, "the starter clip is playing")
	var during: float = fx.levels.engine
	await _process_frames(150)
	print("start: engine level %.2f while cranking, %.2f after; state %d" % [during, fx.levels.engine, audio.engine_state])
	_check(during < 0.2, "the idle loops wait for the engine to catch")
	_check(audio.engine_state == RoverAudio.EngineState.RUNNING and fx.levels.engine > 0.3, "then it idles")
	rover.engine_running = false
	await _process_frames(60)
	_check(audio.stops == 1 and audio.engine_state == RoverAudio.EngineState.STOPPED, "running dry stops it")
	_check(fx.levels.engine < 0.05 and fx.engine_rpm < 50.0, "the engine falls silent (%.2f)" % fx.levels.engine)
	rover.engine_running = true
	await _process_frames(90)
	_check(audio.starts == 2, "fuel back in: the key turns again")
	audio_tuning.start_on_spawn = false


func _driving_checks() -> void:
	await _start(DIRT)
	var at_rest := fx.levels.duplicate()
	print("at rest: %.0f rpm, engine %.2f, road %.2f, wind %.2f, dust %.2f" % [fx.engine_rpm, at_rest.engine, at_rest.road_hum, at_rest.wind, fx.dust_level])
	_check(absf(fx.engine_rpm - fx.tuning.idle_rpm) < 50.0, "the engine idles at rest (%.0f rpm)" % fx.engine_rpm)
	_check(at_rest.engine > 0.3, "the idle is audible")
	_check(at_rest.road_hum < 0.02 and fx.dust_level < 0.03, "no road noise or dust standing still")
	_check(at_rest.wind > 0.05 and at_rest.wind < 0.3, "a faint draft at rest (%.2f)" % at_rest.wind)
	var idle_loop: AudioStreamPlayer = fx.audio._engine[0].off
	_check(idle_loop.playing and not idle_loop.stream_paused, "the idle loop is playing")
	_check(fx.audio.get_node("WorldAmbience/WorldBed").playing, "the world's bed is playing")

	rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}
	var rpm_seen := 0.0
	var shifts := 0
	var last_gear := fx.gear
	for i in 8 * 120:
		await physics_frame
		rpm_seen = maxf(rpm_seen, fx.engine_rpm)
		if fx.gear != last_gear:
			shifts += 1
			last_gear = fx.gear
	var speed := rover.linear_velocity.length()
	print("dirt, 8 s floored: %.0f km/h, gear %d, %.0f rpm (peak %.0f), road %.2f/%.2f, wind %.2f, dust %.2f, shake %.2f°, fov +%.1f°" % [
		speed * 3.6, fx.gear, fx.engine_rpm, rpm_seen, fx.levels.road_hum, fx.levels.road_grit, fx.levels.wind, fx.dust_level, fx.shake_amount, cam.fov_boost])
	_check(rpm_seen > fx.tuning.idle_rpm * 2.5, "the revs climb under throttle")
	_check(shifts >= 1, "the gearbox shifts up (%d shifts)" % shifts)
	_check(fx.audio.shifts >= 1, "the shifts clunk (%d)" % fx.audio.shifts)
	_check(fx.audio.boost > 0.2, "the turbo spools under load (%.2f)" % fx.audio.boost)
	var band_on: int = 0
	for e in fx.audio._engine:
		if not e.on.stream_paused:
			band_on += 1
	_check(band_on >= 1 and band_on <= 2, "one or two engine bands sound at a time (%d)" % band_on)
	_check(fx.levels.road_hum > 0.3 and fx.levels.road_grit > 0.3, "road noise rises with speed")
	_check(fx.levels.wind > at_rest.wind * 3.0, "wind rises with speed")
	_check(fx.dust_level > 0.3, "the tyres throw dust on dirt")
	var emitting := 0
	for p in fx.find_children("Dust*", "GPUParticles3D", false, false):
		if p.emitting:
			emitting += 1
	_check(emitting == 4, "all four tyres are throwing dust (%d)" % emitting)
	_check(fx.shake_amount > 0.05, "the cabin shakes a little at speed")
	_check(cam.shake_deg.length() > 0.0, "the shake reaches the cabin camera")
	_check(cam.fov_boost > 0.5, "the view widens a touch at speed")


func _ice_checks() -> void:
	await _start(LAKE)
	rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}
	await _process_frames(90)
	print("ice, floored from rest: %d tyres spinning, %.0f rpm, squeal %.2f" % [rover.spinning_wheels, fx.engine_rpm, fx.levels.skid])
	_check(rover.spinning_wheels > 0, "flooring it on ice spins the tyres")
	_check(fx.engine_rpm > fx.tuning.max_rpm * 0.7, "wheelspin sends the revs up")
	_check(fx.levels.skid > 0.05, "spinning tyres squeal")
	# A locked-wheel slide on the dry dirt squeals too.
	await _start(DIRT, 15.0)
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 1.0, handbrake = true}
	var squeal := 0.0
	for i in 120:
		await physics_frame
		squeal = maxf(squeal, fx.levels.skid)
	_check(squeal > 0.1, "a handbrake slide squeals (%.2f)" % squeal)


func _body_lean_checks() -> void:
	# A steady left turn at speed: the body rolls out of the turn (left side up).
	await _start(DIRT, 14.0)
	var hull_before: Transform3D = (rover.get_node("Hull") as Node3D).transform
	rover.input_override = func(): return {accelerate = 0.4, reverse = 0.0, steer = 0.6, handbrake = false}
	var roll := 0.0
	var head := 0.0
	for i in 240:
		await physics_frame
		roll = maxf(roll, fx.body_lean_deg.z)
		head = maxf(head, cam.head_sway_deg.z)
	await process_frame
	var body := rover.get_node("Body") as Node3D
	print("left turn at %.0f km/h: body rolled %.1f°, head swayed %.1f°" % [rover.linear_velocity.length() * 3.6, roll, head])
	_check(roll > 2.0, "the body leans out of a turn (%.1f°)" % roll)
	_check(roll <= fx.tuning.body_max_lean_deg, "but no further than the limit")
	_check(head > 0.3, "the driver's head sways with it")
	_check(not body.transform.basis.is_equal_approx(Basis.IDENTITY), "the hull and cabin meshes lean")
	_check((rover.get_node("Hull") as Node3D).transform.is_equal_approx(hull_before), "the collision hull doesn't (handling unchanged)")
	# Braking hard: the nose dips. Pulling away: it lifts.
	await _start(DIRT, 15.0)
	rover.input_override = func(): return {accelerate = 0.0, reverse = 1.0, steer = 0.0, handbrake = false}
	var dive := 0.0
	for i in 90:
		await physics_frame
		dive = maxf(dive, fx.body_lean_deg.x)
	await _start(DIRT)
	rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}
	var squat := 0.0
	for i in 90:
		await physics_frame
		squat = minf(squat, fx.body_lean_deg.x)
	print("braking: nose down %.1f°; pulling away: nose up %.1f°" % [dive, -squat])
	_check(dive > 1.0, "the nose dips under braking")
	_check(squat < -0.5, "and lifts when pulling away")


func _knock_and_stall_checks() -> void:
	await _start(DIRT)
	var before := fx.impacts
	rover.global_position += Vector3.UP * 4.0
	var kick := 0.0
	for i in 240:
		await physics_frame
		kick = maxf(kick, fx.shake_amount)
	print("dropped from 4 m: %d knock(s), shake peaked at %.2f°" % [fx.impacts - before, kick])
	_check(fx.impacts > before, "landing a drop thuds")
	_check(kick > 0.5, "and jolts the camera")

	# Far-off sounds come round on their own; make one come now.
	var amb := fx.audio.get_node("WorldAmbience") as WorldAmbience
	var played := amb.events_played
	amb.next_event_in = 0.0
	await _process_frames(2)
	_check(amb.events_played == played + 1, "the world plays something far off")


func _pause_and_mute_checks() -> void:
	await _start(DIRT)
	paused = true
	await process_frame
	var held := true
	for p in fx.audio.find_children("*", "AudioStreamPlayer", false, false):
		if p.playing and not p.stream_paused:
			print("    still playing: ", p.name)
			held = false
	_check(held, "pausing holds the rover's sounds")
	_check(not fx.audio.get_node("WorldAmbience/WorldBed").stream_paused, "the world goes on")
	paused = false
	await process_frame
	await process_frame
	_check(not fx.audio.get_node("CabinAir").stream_paused, "resuming lets them play again")

	var cfg := ConfigFile.new()
	var had_settings := cfg.load(RoverEffects.SETTINGS) == OK
	_press(&"mute_sound")
	await process_frame
	_check(AudioServer.is_bus_mute(0), "M mutes the game")
	_press(&"mute_sound")
	await process_frame
	_check(not AudioServer.is_bus_mute(0), "M again brings the sound back")
	if had_settings:
		cfg.save(RoverEffects.SETTINGS)


## Fresh track, rover at `at` facing +Z, rolling forward at `speed`.
func _start(at: Vector3, speed := 0.0) -> void:
	if track:
		track.free()
	track = load(TRACK).instantiate()
	root.add_child(track)
	rover = track.get_node("Rover")
	fx = rover.get_node("RoverEffects")
	cam = rover.get_node("CabinCamera")
	await _process_frames(30)
	rover.global_transform = Transform3D(Basis.IDENTITY, at)
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = false}
	await _process_frames(90)
	rover.linear_velocity = Vector3(0.0, 0.0, speed)


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


## Wait n/60 s of game time (physics runs at 120 Hz), then let one frame draw.
func _process_frames(n: int) -> void:
	for i in n * 2:
		await physics_frame
	await process_frame
