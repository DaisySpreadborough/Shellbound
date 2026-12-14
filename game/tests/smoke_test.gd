extends SceneTree
## Headless smoke test: loads the test track, drives the rover with scripted input,
## and checks that it moves, burns fuel, estimates range, and ends the run when empty.
##   godot --headless --path game --script res://tests/smoke_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	var rover: Rover = track.get_node("Rover")
	var fuel: FuelTank = rover.get_node("FuelTank")
	var flow: GameFlow = track.get_node("GameFlow")
	var hud: Hud = track.get_node("Hud")

	await _frames(120)  # settle on the suspension
	_check(rover.global_position.y > 0.2, "rover rests on its wheels (y=%.2f)" % rover.global_position.y)
	_check(absf(rover.forward_speed) < 0.3, "rover is still before input")

	# Full throttle for 8 seconds.
	var start := rover.global_position
	var start_fuel := fuel.litres
	rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}
	await _seconds(8.0)
	var speed := rover.forward_speed
	var moved := rover.global_position - start
	print("after 8 s full throttle: %.1f km/h, moved %.1f m forward, %.2f L used" % [
		speed * 3.6, moved.dot(rover.global_basis.z), start_fuel - fuel.litres])
	_check(speed > 10.0, "rover accelerates forward (%.1f m/s)" % speed)
	_check(moved.dot(rover.global_basis.z) > 30.0, "rover moved forward")
	_check(fuel.litres < start_fuel, "fuel burns while driving")

	# Steering left should turn toward +X (left when facing +Z).
	var heading_before := rover.global_basis.z
	rover.input_override = func(): return {accelerate = 0.5, reverse = 0.0, steer = 1.0, handbrake = false}
	await _seconds(1.5)
	var turned := heading_before.cross(rover.global_basis.z).y
	_check(turned > 0.0, "steer left turns left (cross.y=%.3f)" % turned)

	# Brake to a stop.
	rover.input_override = func(): return {accelerate = 0.0, reverse = 1.0, steer = 0.0, handbrake = false}
	await _seconds(5.0)
	_check(rover.forward_speed < 1.0, "braking stops the rover (%.1f m/s)" % rover.forward_speed)
	print("range estimate %.2f km at %.0f m/L" % [fuel.range_m() / 1000.0, fuel.metres_per_litre])
	_check(fuel.range_m() > 0.0, "range estimate is positive")

	# Drain the tank, drive on, and expect the engine to die and the run to end.
	fuel.spend(fuel.litres - 0.05)
	_check(fuel.is_low(), "nearly empty tank reads as low")
	rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}
	await _seconds(6.0)
	_check(is_zero_approx(fuel.litres), "tank runs dry")
	_check(not rover.engine_running, "engine stops on an empty tank")
	_check(flow.run_over, "run ends after the tank empties")
	_check(hud.get_node("%GameOver").visible, "game over screen shows")

	if _failures.is_empty():
		print("SMOKE TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _seconds(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))
