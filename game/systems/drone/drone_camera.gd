class_name DroneCamera
extends Camera3D
## A short third-person look from a drone launched off the roof. V (D-pad up) launches it
## for a fixed fuel cost; it climbs behind the rover, follows it for flight_seconds, then
## lands and the view goes back to the cabin. Press again to land early (no refund).
## The rover can still be driven while it's up. Mouse or right stick orbits the view.

signal launched
signal landed
## Asked to launch but couldn't (not enough fuel).
signal refused(reason: String)

@export var tuning: DroneTuning

var flying := false
## Seconds of flight left.
var time_left := 0.0

var _rover: Rover
var _fuel: FuelTank
var _cabin: Camera3D
var _orbit := 0.0  # degrees around the rover, 0 = straight behind
var _elapsed := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = DroneTuning.new()
	top_level = true
	current = false
	_rover = get_parent() as Rover
	assert(_rover != null, "DroneCamera must be a child of a Rover")
	_fuel = _rover.get_node_or_null(^"FuelTank")
	_cabin = _rover.get_node_or_null(^"CabinCamera")


## Why the drone can't fly now, or "" if it can.
func blocked_reason() -> String:
	if flying:
		return ""
	if _fuel and _fuel.litres < tuning.fuel_cost_l:
		return "DRONE UNAVAILABLE\nNot enough fuel to charge it (needs %.1f L)." % tuning.fuel_cost_l
	return ""


func launch() -> bool:
	if flying:
		return false
	var why := blocked_reason()
	if not why.is_empty():
		refused.emit(why)
		return false
	if _fuel:
		_fuel.spend(tuning.fuel_cost_l)
	flying = true
	time_left = tuning.flight_seconds
	_elapsed = 0.0
	_orbit = 0.0
	global_transform = _rover.global_transform.translated_local(Vector3(0.0, 2.3, 0.0))
	make_current()
	launched.emit()
	return true


func land() -> void:
	if not flying:
		return
	flying = false
	current = false
	if _cabin:
		_cabin.make_current()
	landed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"drone"):
		if flying:
			land()
		else:
			launch()
		get_viewport().set_input_as_handled()
	elif flying and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_orbit -= event.relative.x * 0.2


func _process(delta: float) -> void:
	if not flying:
		return
	_elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		land()
		return
	var stick := Input.get_axis(&"look_left", &"look_right")
	_orbit -= stick * tuning.orbit_speed_deg * delta
	var climb := smoothstep(0.0, 1.0, _elapsed / tuning.climb_seconds)
	var back := -_rover.global_basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	back = back.rotated(Vector3.UP, deg_to_rad(_orbit))
	var focus := _rover.global_position + Vector3.UP * 1.0
	var target := focus + back * tuning.distance_m * climb + Vector3.UP * (2.3 + (tuning.height_m - 2.3) * climb)
	global_position = global_position.lerp(target, 1.0 - exp(-6.0 * delta))
	if global_position.distance_to(focus) > 0.5:
		look_at(focus, Vector3.UP)
