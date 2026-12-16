extends SceneTree
## Drives a scripted run for listening to the game's sound, with Godot's movie writer
## recording picture and sound together:
##   godot --path game --write-movie <out.avi> --fixed-fps 30 --resolution 1280x720 \
##     --script res://tools/record_audio_demo.gd [-- route|track|all]
## "route": out at a shelter, back in, key on, out of the door. "track": the test track's
## road flat out through the gears, over the ice sheet, a slide, a stop, the engine off.
## The movie writer runs the game at a fixed rate, so it takes a while on a slow machine.

const ROUTE := "res://levels/route/route.tscn"
const TRACK := "res://levels/test_track/test_track.tscn"

var level: Node
var rover: Rover
var audio: RoverAudio
var _plan := {}  # what the autopilot is doing


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var which: String = args[0] if args.size() > 0 else "all"
	root.get_node("VisualQuality").set_quality("low")
	if which in ["route", "all"]:
		await _route()
	if which in ["track", "all"]:
		await _track()
	quit(0)


## At a shelter: the driver is out (room tone, the world muffled outside), climbs back in
## (the airlock shuts), turns the key and drives out of the door.
func _route() -> void:
	_load(ROUTE)
	var flow: GameFlow = level.get_node("GameFlow")
	await _seconds(7.0)
	flow.leave_shelter()
	await _seconds(6.5)
	_autopilot(0.35, rover.global_basis.z)
	await _seconds(7.0)
	_autopilot(0.0, rover.global_basis.z)
	await _seconds(2.0)


## The test track: pull away, flat out up the road through the gears and over the ice,
## lift (the turbo dumps), cruise, slide, stop, idle while the world goes on, switch off.
func _track() -> void:
	_load(TRACK)
	var amb := audio.get_node("WorldAmbience") as WorldAmbience
	amb.next_event_in = 2.5
	await _seconds(6.0)
	_autopilot(0.45)
	await _seconds(3.0)
	_autopilot(1.0)
	await _seconds(12.0)
	_autopilot(0.0)
	await _seconds(4.0)
	_autopilot(0.7)
	while rover.global_position.z < 820.0 and rover.global_position.z > -1.0:
		await _seconds(0.5)
	_autopilot(0.5)
	await _seconds(4.0)
	_plan = {throttle = 0.0, brake = 1.0}
	await _seconds(4.0)
	_plan = {throttle = 0.0}
	amb.next_event_in = 1.0
	await _seconds(9.0)
	rover.engine_running = false
	await _seconds(9.0)


func _load(path: String) -> void:
	if level:
		level.free()
	level = load(path).instantiate()
	root.add_child(level)
	rover = level.get_node("Rover")
	audio = (rover.get_node("RoverEffects") as RoverEffects).audio
	_plan = {throttle = 0.0}
	rover.input_override = _drive


## Hold `throttle` and steer along `heading` (or up the test track's road, x = 0).
func _autopilot(throttle: float, heading := Vector3.ZERO) -> void:
	_plan = {throttle = throttle, heading = heading}


func _drive() -> Dictionary:
	var fwd := rover.global_basis.z
	fwd.y = 0.0
	var aim: Vector3 = _plan.get("heading", Vector3.ZERO)
	if aim == Vector3.ZERO:
		var p := rover.global_position
		aim = Vector3(-p.x, 0.0, 30.0)
	aim.y = 0.0
	var turn := fwd.normalized().cross(aim.normalized()).y
	return {accelerate = _plan.get("throttle", 0.0), reverse = _plan.get("brake", 0.0),
		steer = clampf(turn * 2.5, -1.0, 1.0), handbrake = false}


func _seconds(s: float) -> void:
	for i in int(s * Engine.physics_ticks_per_second):
		await physics_frame
