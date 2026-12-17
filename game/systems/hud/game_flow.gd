class_name GameFlow
extends Node
## Run state for a level: tracks distance, ends the run on an empty tank, wins it at a
## GoalZone, pauses, restarts, rights a rolled rover, and raises cabin prompts (low fuel,
## ice ahead, rolled over). On a route it also runs the shelters: park in one and press F
## to get out (ShelterScreen); driving from one shelter to another completes a leg.

signal run_ended(won: bool)
## The rover arrived at a different shelter from the one it set out from.
signal leg_completed(from: Shelter, to: Shelter)
## The driver got out at a shelter (any shelter, the start included).
signal shelter_entered(shelter: Shelter)

## CUTSCENE: something else has the rover for a while (the roof crane carrying it home);
## only restart and level switching are listened for.
enum State { DRIVING, PAUSED, WON, LOST, SHELTER, CUTSCENE }

@export var rover: Rover
@export var hud: Hud
## Seconds to coast after the tank empties before the run ends.
@export_range(0.0, 10.0, 0.1) var coast_seconds := 2.5
## When true, running the tank dry ends the run after coast_seconds. A level with the run
## loop (RunLoop) turns this off and handles running dry itself.
@export var empty_tank_ends_run := true
## Shown as a prompt when the level starts. Empty for none.
@export_multiline var intro_prompt := ""
## A surface's warning prompt shows at most this often.
@export_range(0.0, 120.0, 1.0) var surface_warning_cooldown := 20.0
## Seconds on its side or roof, nearly still, before the rover offers to right itself.
@export_range(0.0, 10.0, 0.1) var tipped_prompt_delay := 1.5
## Shelter screen for this level (routes). Leave empty on levels without shelters.
@export var shelter_screen: ShelterScreen
## When true, T / Y rights the rover with the robot arm, which costs fuel and takes time.
## When false (test track) it's a free, instant winch.
@export var recovery_uses_arm := false
## F4 switches to this level (generated region -> route -> test track -> region).
@export_file("*.tscn") var other_level := ""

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
## Legs driven shelter to shelter this run.
var legs_completed := 0
## The shelter the current leg set out from (null before the first departure).
var leg_from: Shelter
var _leg_clock := 0.0
var _leg_distance := 0.0
var _leg_fuel := 0.0
var _shelter: Shelter  # the one the driver is in
var _bay_prompted: Shelter
## Said first on the shelter screen the next time the driver gets out (then cleared).
var arrival_note := ""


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
			add_goal(node)
	if hud and not _goals.is_empty():
		hud.set_goal(_goals[0])
	if hud and not intro_prompt.is_empty():
		hud.show_prompt(intro_prompt, 7.0)
	if shelter_screen:
		shelter_screen.leave_pressed.connect(leave_shelter)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	_clock += delta
	if state == State.DRIVING:
		distance_m += absf(rover.forward_speed) * delta
		_watch_for_rollover(delta)
		_watch_shelter_bays()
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
	elif event.is_action_pressed(&"switch_level") and not other_level.is_empty():
		switch_level()
	elif state == State.SHELTER or state == State.CUTSCENE:
		return  # the shelter screen (or the cutscene) has the keys
	elif event.is_action_pressed(&"interact") and state == State.DRIVING and _parked_shelter():
		enter_shelter(_parked_shelter())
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


## Win the run when the rover reaches this GoalZone (ones the level adds after starting,
## such as a generated region's tower ramp).
func add_goal(goal: GoalZone) -> void:
	if goal in _goals:
		return
	_goals.append(goal)
	goal.reached.connect(_on_goal_reached.bind(goal))
	goal.tree_exiting.connect(func(): _goals.erase(goal))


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


## Winch the rolled rover back onto its wheels (T or Y). On routes the robot arm does it,
## for fuel (see recovery_uses_arm).
func right_rover() -> void:
	_tipped_time = 0.0
	var arm := rover.get_node_or_null(^"RobotArm") as RobotArm
	if recovery_uses_arm and arm:
		var action := arm.recover_action()
		if not arm.start(action) and hud:
			var why := str(action.get("why", "busy"))
			hud.show_prompt("WINCH UNAVAILABLE\n%s%s." % [why.left(1).to_upper(), why.substr(1)], 4.0, Hud.Level.CAUTION)
		return
	rover.right_itself()
	var condition := rover.get_node_or_null(^"RoverCondition") as RoverCondition
	if condition:
		condition.settle()


## Get out at a shelter: the world pauses and the shelter screen opens. Arriving at a
## different shelter from the last one completes a leg.
func enter_shelter(shelter: Shelter) -> void:
	if state != State.DRIVING:
		return
	state = State.SHELTER
	_shelter = shelter
	_freeze(true)
	_set_airlock(true)
	var cargo := rover.get_node_or_null(^"Cargo") as Cargo
	var lines: PackedStringArray = []
	if not arrival_note.is_empty():
		lines.append(arrival_note)
		arrival_note = ""
	if leg_from and leg_from != shelter:
		legs_completed += 1
		var secs := _clock - _leg_clock
		lines.append("Leg complete: %s to %s in %d:%02d, %.2f km, %.1f L of fuel used." % [
			leg_from.label, shelter.label, int(secs) / 60, int(secs) % 60,
			(distance_m - _leg_distance) / 1000.0, _leg_fuel - _fuel.litres])
		if cargo:
			cargo.end_leg()
		leg_completed.emit(leg_from, shelter)
	elif leg_from == null:
		lines.append("You start here. Check the rover, eat, pick your parts and read the map, then drive to the next shelter.")
	if shelter.free_fuel:
		var added := _fuel.refuel(_fuel.tuning.capacity_l)
		if added > 0.05:
			lines.append("The shelter pump fills the tank: %.1f L." % added)
	if cargo:
		var pantry := shelter.unload_pantry(cargo)
		if not pantry.is_empty():
			lines.append(pantry)
	shelter_entered.emit(shelter)
	if shelter_screen:
		shelter_screen.open(shelter, "\n".join(lines))


## Back in the rover and out of the door: a new leg starts here.
func leave_shelter() -> void:
	if state != State.SHELTER:
		return
	if shelter_screen:
		shelter_screen.close()
	state = State.DRIVING
	_freeze(false)
	_set_airlock(false)
	leg_from = _shelter
	_leg_clock = _clock
	_leg_distance = distance_m
	_leg_fuel = _fuel.litres
	_bay_prompted = _shelter
	var next := _next_shelter(_shelter)
	if hud and next:
		hud.set_goal(next)
		hud.show_prompt("ROUTE SET · %s\nFollow the arrow on the centre screen. Robot arm: Tab · Drone: V." % next.label.to_upper(), 6.0)
	_shelter = null


## The driver leaves and boards through the airlock at the back of the cab.
func _set_airlock(open: bool) -> void:
	var body := rover.get_node_or_null(^"Body/Exterior") as RoverBody
	if body:
		body.set_airlock_open(open)


## Load another level (F4).
func switch_level() -> void:
	if get_tree().paused:
		_freeze(false)
	get_tree().change_scene_to_file(other_level)


## The shelter whose bay holds the stopped rover, or null.
func _parked_shelter() -> Shelter:
	for node in get_tree().get_nodes_in_group(&"shelter"):
		var s := node as Shelter
		if s and s.rover_inside() == rover and s.can_leave_rover():
			return s
	return null


func _watch_shelter_bays() -> void:
	var s := _parked_shelter()
	if s and s != _bay_prompted and hud:
		_bay_prompted = s
		hud.show_prompt("%s · PARKED IN BAY\nPress F (B on a gamepad) to get out of the vehicle." % s.label.to_upper(), 6.0)
	elif s == null and _bay_prompted and _bay_prompted.global_position.distance_to(rover.global_position) > 40.0:
		_bay_prompted = null  # well clear of it: prompt again on the way back in


## Where to head from a shelter: the nearest one not yet visited, else the nearest other one.
func _next_shelter(from: Shelter) -> Shelter:
	var best: Shelter
	var best_score := INF
	for node in get_tree().get_nodes_in_group(&"shelter"):
		var s := node as Shelter
		if s == null or s == from:
			continue
		var score := s.global_position.distance_to(from.global_position) + (0.0 if not s.visited else 1e6)
		if score < best_score:
			best = s
			best_score = score
	return best


func _watch_for_rollover(delta: float) -> void:
	if not can_right_rover():
		_tipped_time = 0.0
		return
	var before := _tipped_time
	_tipped_time += delta
	if hud and before < tipped_prompt_delay and _tipped_time >= tipped_prompt_delay:
		var arm := rover.get_node_or_null(^"RobotArm") as RobotArm
		if recovery_uses_arm and arm:
			hud.show_prompt("ROLLOVER DETECTED\nPress T (Y on a gamepad) to winch the vehicle upright with the robot arm. Uses %.0f L of fuel." % arm.tuning.recover_fuel_l, 8.0, Hud.Level.WARNING)
		else:
			hud.show_prompt("ROLLOVER DETECTED\nPress T (Y on a gamepad) to winch the vehicle upright.", 8.0, Hud.Level.WARNING)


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
	if not empty_tank_ends_run:
		return
	if _empty_timer < 0.0:
		_empty_timer = 0.0


func _on_fuel_low() -> void:
	if hud and state == State.DRIVING:
		hud.show_prompt("LOW FUEL\nRange about %.1f km. Refuel soon." % (_fuel.range_m() / 1000.0), 5.0, Hud.Level.CAUTION)


func _on_surface_changed(surface: SurfaceType) -> void:
	if hud == null or not surface.warn_on_enter or state != State.DRIVING:
		return
	var last: float = _warned_at.get(surface, -INF)
	if _clock - last < surface_warning_cooldown:
		return
	_warned_at[surface] = _clock
	hud.show_prompt(surface.warning, 4.0, Hud.Level.CAUTION)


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


## End the run in a loss with an end screen of the caller's own (RunLoop's cold death).
func lose(detail: String, title: String, hint: String) -> void:
	if state == State.LOST or state == State.WON:
		return
	if state == State.PAUSED or state == State.SHELTER:
		_freeze(false)
	state = State.LOST
	if hud:
		hud.show_game_over(detail, title, hint)
	run_ended.emit(false)


func _end_run() -> void:
	state = State.LOST
	if hud:
		hud.show_game_over("The engine is dead after %.2f km." % (distance_m / 1000.0))
	run_ended.emit(false)
