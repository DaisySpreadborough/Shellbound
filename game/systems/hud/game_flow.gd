class_name GameFlow
extends Node
## Run state for a level: tracks distance, ends the run on an empty tank,
## and restarts the level.

@export var rover: Rover
@export var hud: Hud
## Seconds to coast after the tank empties before the run ends.
@export_range(0.0, 10.0, 0.1) var coast_seconds := 2.5

var distance_m := 0.0
var run_over := false

var _empty_timer := -1.0
var _spawn_index := 0


func _ready() -> void:
	var fuel := rover.get_node("FuelTank") as FuelTank
	fuel.emptied.connect(_on_fuel_emptied)


func _physics_process(delta: float) -> void:
	if not run_over:
		distance_m += absf(rover.forward_speed) * delta
	if _empty_timer >= 0.0 and not run_over:
		_empty_timer += delta
		var stopped := rover.linear_velocity.length() < 0.5
		if stopped or _empty_timer >= coast_seconds:
			_end_run()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"restart"):
		restart()
	elif event.is_action_pressed(&"next_spawn"):
		jump_to_next_spawn()


## Move the rover to the next Marker3D named "Spawn..." in the level (F2).
func jump_to_next_spawn() -> void:
	var spawns := get_parent().get_children().filter(func(n): return n is Marker3D and n.name.begins_with("Spawn"))
	if spawns.is_empty():
		return
	_spawn_index = (_spawn_index + 1) % spawns.size()
	var target: Marker3D = spawns[_spawn_index]
	rover.global_transform = target.global_transform
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO


func restart() -> void:
	get_tree().reload_current_scene()


func _on_fuel_emptied() -> void:
	if _empty_timer < 0.0:
		_empty_timer = 0.0


func _end_run() -> void:
	run_over = true
	if hud:
		hud.show_game_over("The engine is dead after %.2f km." % (distance_m / 1000.0))
