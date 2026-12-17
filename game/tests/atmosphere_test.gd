extends SceneTree
## Headless checks for the atmosphere pass on a generated region: the ground haze and
## the headlights (H toggles them), the air inside the halls (a fog volume the size of
## each hall, its lamps lighting the mist), breath, ice crystals, embers and heat shimmer
## coming and going as the rover drives into a freezer and an oven, the hall floors'
## shaders, and the light shafts following the quality preset.
##   godot --headless --path game --script res://tests/atmosphere_test.gd

const REGION := "res://levels/region/region.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var script = load("res://levels/region/region.gd")
	script.next_seed = "KT4-MZ8"
	script.next_test_scale = false
	var level: Node = load(REGION).instantiate()
	root.add_child(level)
	await _frames(5)
	var atmos := level.get_node("Atmosphere") as Atmosphere
	var world: RegionWorld = level.world
	var plan: RegionPlan = level.plan
	var rover: Rover = level.get_node("Rover")
	level.flow.leave_shelter()
	_check(atmos != null, "the region has an Atmosphere")
	_check(atmos._haze != null and atmos._haze.material is ShaderMaterial, "ground haze is a fog volume with its shader")
	_check(atmos._headlights.size() == 2 and atmos._headlights.all(func(l): return l.visible and l.light_volumetric_fog_energy > 0.0),
			"two headlights, on, lighting the dust")
	var press := InputEventAction.new()
	press.action = &"headlights"
	press.pressed = true
	atmos._unhandled_input(press)
	_check(atmos._headlights.all(func(l): return not l.visible), "H turns the headlights off")
	atmos._unhandled_input(press)
	_check(atmos._headlights.all(func(l): return l.visible), "and on again")
	_check(atmos.cold == 0.0 and atmos.heat == 0.0, "no hall air at the start shelter")

	for kind in [RegionPlan.HallKind.FREEZER, RegionPlan.HallKind.OVEN]:
		var hi := -1
		for i in plan.halls.size():
			if plan.halls[i].kind == kind:
				hi = i
				break
		var h: Dictionary = plan.halls[hi]
		var name: String = RegionPlan.HALL_NAMES[kind]
		await _place(world, rover, h.centre, h.floor)
		var node := world.hall_node(hi)
		_check(node != null, "%s is built near the rover" % name)
		if node:
			var air := node.get_node_or_null("Air") as FogVolume
			_check(air != null and air.size.x >= (h.half as Vector2).x * 2.0 - 0.1, "the %s is filled with its air" % name)
			var lamps := node.find_children("*", "OmniLight3D", false, false)
			_check(not lamps.is_empty() and lamps.all(func(l): return l.light_volumetric_fog_energy > 0.0), "the %s's lamps light its air" % name)
		await create_timer(atmos.tuning.hall_blend_s + 1.0).timeout
		_check(atmos.hall == hi, "the atmosphere knows the rover is in %s %d (%d)" % [name, hi, atmos.hall])
		if kind == RegionPlan.HallKind.FREEZER:
			_check(atmos.cold > 0.9 and atmos.heat < 0.01, "cold air in the freezer (%.2f)" % atmos.cold)
			_check(atmos._crystals.emitting, "ice crystals glint in the freezer")
			_check(atmos._breath.emitting or atmos._breath_clock >= 0.9, "breath fogs the cold cab")
			_check(not atmos._shimmer.visible, "no heat shimmer in the freezer")
		else:
			_check(atmos.heat > 0.9 and atmos.cold < 0.01, "hot air in the oven (%.2f)" % atmos.heat)
			_check(atmos._embers.emitting and not atmos._crystals.emitting, "embers rise in the oven, no ice")
			_check(atmos._shimmer.visible, "the oven's heat shimmers")
			_check(not atmos._breath.emitting, "no breath in the heat")
	# Back out in the open, the hall air fades.
	var start: Dictionary = plan.shelters[plan.start_shelter]
	await _place(world, rover, start.pos + Vector2(60.0, 0.0), start.height)
	await create_timer(atmos.tuning.hall_blend_s + 1.0).timeout
	_check(atmos.cold == 0.0 and atmos.heat == 0.0 and not atmos._shimmer.visible, "the hall air fades outside")
	_check(world._freezer_floor_mat.shader.resource_path.ends_with("hall_floor.gdshader") and world._oven_floor_mat.get_shader_parameter(&"oven"),
			"hall floors use the frost and hot plate shader")

	var sky := (level.get_node("WorldEnvironment") as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
	var vq := root.get_node("VisualQuality")
	var was: int = vq.index
	vq.set_quality("low")
	_check(sky.get_shader_parameter(&"shaft_samples") == 0, "no light shafts on Low")
	vq.set_quality("high")
	_check(sky.get_shader_parameter(&"shaft_samples") > 0, "light shafts on High")
	vq.set_quality(was)

	if _failures.is_empty():
		print("ATMOSPHERE TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _place(world: RegionWorld, rover: Rover, p: Vector2, h: float) -> void:
	world.build_around(p)
	rover.global_transform = Transform3D(Basis.IDENTITY, world.map_to_world(p, h + 0.8))
	rover.linear_velocity = Vector3.ZERO
	await _frames(30)


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
