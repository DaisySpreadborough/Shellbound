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

## The camcorder look over the view while it flies.
var feed: DroneFeed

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
	feed = DroneFeed.new()
	feed.name = "Feed"
	add_child(feed)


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
	target = _keep_clear(focus, target)
	global_position = global_position.lerp(target, 1.0 - exp(-6.0 * delta))
	var aim := focus + Vector3.UP * tuning.aim_above_m * climb
	var to := aim - global_position
	if to.length() > 0.5 and Vector2(to.x, to.z).length() > 0.05:
		look_at(aim, Vector3.UP)
	_sway()


## A small hovering drift and buzz, so it reads as a camera on a drone, not a rail.
func _sway() -> void:
	var t := _elapsed
	var a := deg_to_rad(tuning.sway_deg)
	rotate_object_local(Vector3.RIGHT, a * (0.6 * sin(t * 0.9) + 0.25 * sin(t * 2.3 + 1.0) + 0.08 * sin(t * 13.0)))
	rotate_object_local(Vector3.UP, a * (0.5 * sin(t * 0.7 + 2.0) + 0.2 * sin(t * 1.9)))
	rotate_object_local(Vector3.FORWARD, a * 0.4 * sin(t * 0.5 + 4.0))


## Pulls the hover point in toward the rover if a hill or wall is in the way, so the low
## drone never ends up inside the ground or behind a building.
func _keep_clear(focus: Vector3, target: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return target
	var query := PhysicsRayQueryParameters3D.create(focus, target)
	query.exclude = [_rover.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return target
	var dir := target - focus
	var reach := maxf(focus.distance_to(hit.position) - tuning.clearance_m, 2.0)
	return focus + dir.normalized() * minf(reach, dir.length())
