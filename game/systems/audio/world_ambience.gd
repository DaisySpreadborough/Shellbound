class_name WorldAmbience
extends Node
## The sound of the world under the shell, heard from wherever the camera is.
##
## - A deep bed that never stops: sub-bass pressure breathing slowly, the beating hum of
##   something vast running very far away, air moving in enormous spaces.
## - Now and then, something far off: the shell groaning overhead, a boom rolling round
##   the roof and coming back as an echo, heavy clanks, a hollow howl of wind through
##   structure, a machine still cycling with no one to work for. Each comes from its own
##   direction, so turning the camera turns it.
## - Near a tower, a low chord that seems to come from the structure itself.
## - Under a roof (a shelter, a hall) the outside is muffled and a room tone takes over;
##   with the driver out at a shelter the room is all there is.
## The outside reaches the cab through its walls: the World bus loses its highs (its
## low-pass is driven from here), and opens up when the drone is out.

const KINDS := {"world/groan": 0.32, "world/howl": 0.2, "world/boom": 0.16, "world/clank": 0.16,
	"world/machine": 0.16}

var tuning: AudioTuning
## 0 in the open, 1 under a roof (smoothed).
var indoors := 0.0
## Seconds until the next far-off sound.
var next_event_in := 0.0
var events_played := 0
## 0..1, how close the nearest tower is.
var tower := 0.0

var _audio: RoverAudio
var _bed: AudioStreamPlayer
var _room: AudioStreamPlayer
var _tower: AudioStreamPlayer
var _events: Array[AudioStreamPlayer3D] = []
var _rng := RandomNumberGenerator.new()
var _last_kind := ""
var _last_take := {}
var _roof_check := 0.0
var _roofed := false
var _region: Node
var _region_looked := false
var _world_bus := -1
var _muffle := 20000.0


func setup(audio: RoverAudio, audio_tuning: AudioTuning) -> void:
	_audio = audio
	tuning = audio_tuning


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_bed = _loop("world/world_bed", &"World")
	_room = _loop("world/shelter_bed", &"Master")
	_tower = _loop("world/tower_hum", &"World")
	for i in 3:
		var p := AudioStreamPlayer3D.new()
		p.name = "Far%d" % i
		p.bus = &"World"
		p.top_level = true
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p.panning_strength = 0.7
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_events.append(p)
	next_event_in = _rng.randf_range(4.0, tuning.distant_min_s)
	_world_bus = AudioServer.get_bus_index(&"World")


func _process(delta: float) -> void:
	var out := _audio.in_shelter
	var drone := _audio.drone_out()
	_roof_check -= delta
	if _roof_check <= 0.0 and not get_tree().paused:
		_roof_check = 0.3
		_roofed = _is_roofed()
	indoors = move_toward(indoors, 1.0 if (_roofed or out) else 0.0, delta / 1.5)

	# The outside through the cab's walls, or the shelter's, or straight in from the drone.
	var target_hz := tuning.cab_muffle_hz
	if drone:
		target_hz = 16000.0
	target_hz = lerpf(target_hz, tuning.shelter_muffle_hz, indoors)
	_muffle = lerpf(_muffle, target_hz, 1.0 - exp(-3.0 * delta))
	_set_world_lowpass(_muffle)

	_level(_bed, 1.0 - 0.6 * indoors, tuning.world_bed_db)
	_level(_room, indoors * (1.0 if out else 0.55), tuning.shelter_db)
	tower = lerpf(tower, _tower_closeness(), 1.0 - exp(-0.5 * delta))
	_level(_tower, tower * tower * (1.0 - 0.5 * indoors), tuning.tower_db)

	next_event_in -= delta
	if next_event_in <= 0.0:
		next_event_in = _rng.randf_range(tuning.distant_min_s, tuning.distant_max_s)
		_play_distant()


## Play one far-off sound now, from a random direction.
func _play_distant() -> void:
	var kind := _pick_kind()
	var takes := SoundBank.takes(kind)
	if takes.is_empty():
		return
	var i := _rng.randi() % takes.size()
	if takes.size() > 1 and i == _last_take.get(kind, -1):
		i = (i + 1) % takes.size()
	_last_take[kind] = i
	var p: AudioStreamPlayer3D = _events[0]
	for e in _events:
		if not e.playing:
			p = e
			break
	var cam := get_viewport().get_camera_3d()
	var here := cam.global_position if cam else Vector3.ZERO
	var angle := _rng.randf() * TAU
	# The shell groans from overhead; everything else from out across the land.
	var up := _rng.randf_range(25.0, 60.0) if kind == "world/groan" else _rng.randf_range(0.0, 10.0)
	p.global_position = here + Vector3(cos(angle) * 50.0, up, sin(angle) * 50.0)
	p.stream = takes[i]
	p.volume_db = tuning.distant_db + _rng.randf_range(-6.0, 0.0)
	p.pitch_scale = _rng.randf_range(0.85, 1.1)
	p.play()
	events_played += 1


func _pick_kind() -> String:
	var roll := _rng.randf()
	var acc := 0.0
	for k: String in KINDS:
		acc += KINDS[k]
		if roll <= acc and k != _last_kind:
			_last_kind = k
			return k
	_last_kind = "world/groan" if _last_kind != "world/groan" else "world/howl"
	return _last_kind


## Something solid overhead within a few storeys: a shelter, a hall, a gantry.
func _is_roofed() -> bool:
	var rover := _audio.rover()
	if rover == null or not rover.is_inside_tree():
		return false
	var space := rover.get_world_3d().direct_space_state
	var from := rover.global_position + rover.global_basis.y * 3.2
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 22.0)
	q.exclude = [rover.get_rid()]
	return not space.intersect_ray(q).is_empty()


func _tower_closeness() -> float:
	if not _region_looked:
		_region_looked = true
		var scene := get_tree().current_scene
		if scene:
			for child in scene.get_children():
				if child is RegionWorld:
					_region = child
	if _region == null or _region.plan == null:
		return 0.0
	var here: Vector2 = _region.rover_map()
	var best := INF
	for tw: Dictionary in _region.plan.towers:
		best = minf(best, here.distance_to(tw.pos))
	var radius: float = _region.plan.tuning.tower_radius_m
	return clampf(1.0 - (best - radius) / tuning.tower_hum_range_m, 0.0, 1.0)


func _set_world_lowpass(hz: float) -> void:
	if _world_bus < 0:
		return
	for i in AudioServer.get_bus_effect_count(_world_bus):
		var fx := AudioServer.get_bus_effect(_world_bus, i)
		if fx is AudioEffectLowPassFilter:
			fx.cutoff_hz = hz


func _loop(path: String, bus: StringName) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = path.get_file().to_pascal_case()
	p.stream = SoundBank.loop(path)
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	if p.stream:
		p.play(_rng.randf() * p.stream.get_length())
	return p


func _level(p: AudioStreamPlayer, level: float, db: float) -> void:
	var silent := level < 0.0005
	p.volume_db = -80.0 if silent else db + linear_to_db(level)
	p.stream_paused = silent
