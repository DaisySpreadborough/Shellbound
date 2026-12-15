class_name GameFlow
extends Node
## Run state for a level: tracks distance, ends the run on an empty tank, wins it at a
## GoalZone, pauses, restarts, rights a rolled rover, and raises cabin prompts (low fuel,
## ice ahead, rolled over).

signal run_ended(won: bool)

enum State { DRIVING, PAUSED, WON, LOST }

@export var rover: Rover
@export var hud: Hud
## Seconds to coast after the tank empties before the run ends.
@export_range(0.0, 10.0, 0.1) var coast_seconds := 2.5
## Shown as a prompt when the level starts. Empty for none.
@export_multiline var intro_prompt := ""
## A surface's warning prompt shows at most this often.
@export_range(0.0, 120.0, 1.0) var surface_warning_cooldown := 20.0
## Seconds on its side or roof, nearly still, before the rover offers to right itself.
@export_range(0.0, 10.0, 0.1) var tipped_prompt_delay := 1.5

var state := State.DRIVING
var distance_m := 0.0
## True once the run has ended in a loss. Kept for callers from Phase 0.
var run_over: bool:
	get:
		return state == State.LOST

var _fuel: FuelTank
var _empty_timer := -1.0
var _spawn_index := 0
var _goals: Array[GoalZone] = []
var _mouse_before_pause := Input.MOUSE_MODE_VISIBLE
var _warned_at := {}  # SurfaceType -> time of last warning (s)
var _clock := 0.0
var _tipped_time := 0.0


func _ready() -> void:
	# Listen for Start/Esc while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fuel = rover.get_node("FuelTank") as FuelTank
	_fuel.emptied.connect(_on_fuel_emptied)
	_fuel.ran_low.connect(_on_fuel_low)
	rover.surface_changed.connect(_on_surface_changed)
	if hud:
		hud.resume_pressed.connect(set_paused.bind(false))
		hud.restart_pressed.connect(restart)
		hud.quit_pressed.connect(func(): get_tree().quit())
	for node in get_tree().get_nodes_in_group(&"goal"):
		if node is GoalZone and get_parent().is_ancestor_of(node):
			_goals.append(node)
			node.reached.connect(_on_goal_reached.bind(node))
	if hud and not _goals.is_empty():
		hud.set_goal(_goals[0])
	if hud and not intro_prompt.is_empty():
		hud.show_prompt(intro_prompt, 7.0)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	_clock += delta
	if state == State.DRIVING:
		distance_m += absf(rover.forward_speed) * delta
		_watch_for_rollover(delta)
	if _empty_timer >= 0.0 and state == State.DRIVING:
		_empty_timer += delta
		var stopped := rover.linear_velocity.length() < 0.5
		if stopped or _empty_timer >= coast_seconds:
			_end_run()


func _unhandled_input(event: InputEvent) -> void:
	# Keep the viewport: restart() takes this node out of the tree.
	var viewport := get_viewport()
	if event.is_action_pressed(&"restart"):
		restart()
	elif event.is_action_pressed(&"pause"):
		match state:
			State.DRIVING: set_paused(true)
			State.PAUSED: set_paused(false)
			State.WON, State.LOST: restart()
	elif state == State.WON and event.is_action_pressed(&"ui_accept"):
		keep_driving()
	elif event.is_action_pressed(&"next_spawn") and state == State.DRIVING:
		jump_to_next_spawn()
	elif event.is_action_pressed(&"recover") and state == State.DRIVING and can_right_rover():
		right_rover()
	else:
		return
	viewport.set_input_as_handled()


## Pause or resume: stops physics, lets go of the racing wheel, frees the mouse.
func set_paused(on: bool) -> void:
	if on == (state == State.PAUSED) or state == State.WON or state == State.LOST:
		return
	state = State.PAUSED if on else State.DRIVING
	_freeze(on)
	if hud:
		hud.show_pause(on)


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


## True when the rover is on its side or roof and has nearly stopped moving.
func can_right_rover() -> bool:
	return rover.is_tipped() and rover.linear_velocity.length() < 2.0


## Winch the rolled rover back onto its wheels (T or Y).
func right_rover() -> void:
	rover.right_itself()
	_tipped_time = 0.0


func _watch_for_rollover(delta: float) -> void:
	if not can_right_rover():
		_tipped_time = 0.0
		return
	var before := _tipped_time
	_tipped_time += delta
	if hud and before < tipped_prompt_delay and _tipped_time >= tipped_prompt_delay:
		hud.show_prompt("Rolled over. Press T (or Y on a gamepad) to winch the rover back onto its wheels.", 8.0)


func restart() -> void:
	if get_tree().paused:
		_freeze(false)
	get_tree().reload_current_scene()


## After a win on the test track: close the win screen and carry on driving.
func keep_driving() -> void:
	if state != State.WON:
		return
	state = State.DRIVING
	_freeze(false)
	if hud:
		hud.hide_game_over()


func _freeze(on: bool) -> void:
	get_tree().paused = on
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels:
		wheels.suspended = on
		if on:
			wheels.stop_forces()
	if on:
		_mouse_before_pause = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = _mouse_before_pause


func _on_fuel_emptied() -> void:
	if _empty_timer < 0.0:
		_empty_timer = 0.0


func _on_fuel_low() -> void:
	if hud and state == State.DRIVING:
		hud.show_prompt("Fuel low: about %.1f km of range left." % (_fuel.range_m() / 1000.0), 5.0)


func _on_surface_changed(surface: SurfaceType) -> void:
	if hud == null or not surface.warn_on_enter or state != State.DRIVING:
		return
	var last: float = _warned_at.get(surface, -INF)
	if _clock - last < surface_warning_cooldown:
		return
	_warned_at[surface] = _clock
	hud.show_prompt(surface.warning, 4.0)


func _on_goal_reached(_by: Rover, goal: GoalZone) -> void:
	if state != State.DRIVING:
		goal.armed = true
		return
	state = State.WON
	_freeze(true)
	if hud:
		hud.show_win(goal.title,
			"%.2f km driven, %.1f L left in the tank." % [distance_m / 1000.0, _fuel.litres],
			"Enter or A to keep driving · R or Start to restart")
	run_ended.emit(true)


func _end_run() -> void:
	state = State.LOST
	if hud:
		hud.show_game_over("The engine is dead after %.2f km." % (distance_m / 1000.0))
	run_ended.emit(false)
