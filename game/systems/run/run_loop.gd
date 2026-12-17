class_name RunLoop
extends Node
## The run, start to end, on a generated region. Shelters fill the tank for free; depots
## run dry and never refill (FuelDepot); salvage from caches buys bigger tanks at shelters
## (RunKit, ShelterScreen). What's added here is running out:
##
## - The flare switch (L, or D-pad down): fires the flare, and the roof crane (CraneRescue)
##   comes down, picks the rover up and sets it down in the last shelter the driver got
##   out at. One flare in the rack at a time; the run starts with one and more are found
##   only as salvage. It can be fired whenever the rover is out on the map, not only when
##   the tank is dry.
## - Stranded: stopped with an empty tank. With a flare racked, the cabin says to fire it.
##   With none, the heater dies with the engine: the cabin goes cold and the air thin over
##   RunTuning.succumb_s. Part way through, the drone lifts off on its last charge and
##   climbs toward the roof with its camera on the rover, and marks where the nearest fuel
##   depot was. Then the run is over.
## - Permadeath: the end screen starts a new run on a new seed. Nothing carries over.

signal stranded(has_flare: bool)
signal rescue_started
signal rescued(shelter: Shelter)
signal died

enum Phase { ROAMING, RESCUE, SUCCUMBING, DEAD }

@export var tuning: RunTuning

var phase := Phase.ROAMING
var rover: Rover
var flow: GameFlow
var hud: Hud
var world: RegionWorld
var plan: RegionPlan
var chart: RegionChart
var kit: RunKit
var fuel: FuelTank
## Index of the last shelter the driver got out at: where the crane takes the rover.
var last_shelter := -1
## Seconds stopped with an empty tank.
var dry_clock := 0.0
## Seconds into the cold (SUCCUMBING).
var cold_clock := 0.0
var cabin_c := 0.0
var air_pct := 0.0
## The depot the last drone marks (its plan index), -1 for none.
var marked_depot := -1
var rescue: CraneRescue
var drone_camera: Camera3D
var rescues := 0

var _overlay: CanvasLayer
var _frost: ColorRect
var _black: ColorRect
var _readout: Label
var _nag_clock := 0.0
var _said := {}
var _marker: Node3D
var _drone_from := Vector3.ZERO


## Wire the run up for a level. The rover gets its RunKit here.
func setup(r: Rover, f: GameFlow, h: Hud, w: RegionWorld, p: RegionPlan, c: RegionChart) -> void:
	rover = r
	flow = f
	hud = h
	world = w
	plan = p
	chart = c
	if tuning == null:
		tuning = RunTuning.new()
	fuel = rover.get_node(^"FuelTank") as FuelTank
	kit = RunKit.new()
	kit.name = "RunKit"
	kit.tuning = tuning
	rover.add_child(kit)
	kit.apply_tank()
	fuel.reset()
	flow.empty_tank_ends_run = false
	flow.shelter_entered.connect(_on_shelter_entered)
	last_shelter = plan.start_shelter
	cabin_c = tuning.cabin_start_c
	air_pct = tuning.air_start_pct
	_build_overlay()


## True when the flare switch would do something now.
func can_fire_flare() -> bool:
	return phase in [Phase.ROAMING, Phase.SUCCUMBING] and flow.state == GameFlow.State.DRIVING \
			and kit.flares > 0 and last_shelter >= 0


## Throw the flare switch. Returns false (with a cabin prompt) if it can't fire.
func fire_flare() -> bool:
	if not can_fire_flare():
		if kit.flares <= 0 and phase != Phase.DEAD and hud:
			hud.show_prompt("FLARE RACK EMPTY\nFlares can be found in salvage caches.", 4.0, Hud.Level.CAUTION)
		return false
	for node in get_tree().get_nodes_in_group(&"shelter"):
		if (node as Shelter).rover_inside() == rover:
			_say("FLARE NOT NEEDED\nThe vehicle is already in a shelter.", 3.0)
			return false
	kit.use_flare()
	_end_cold()
	phase = Phase.RESCUE
	flow.state = GameFlow.State.CUTSCENE
	var drone := rover.get_node_or_null(^"DroneCamera") as DroneCamera
	if drone and drone.flying:
		drone.land()
	if chart:
		chart.rescues.append(world.rover_map())
	rescue = CraneRescue.new()
	rescue.name = "CraneRescue"
	add_child(rescue)
	rescue.fire(rover, tuning)
	rescue.crane_arriving.connect(func(): _say("PROXIMITY ALERT\nLarge object descending from above.", 6.0, Hud.Level.WARNING))
	rescue.carried.connect(_set_down)
	_say("FLARE LAUNCHED\nRecovery requested. Stay in the vehicle.", 4.0)
	rescue_started.emit()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"flare") and not get_tree().paused:
		fire_flare()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if rover == null:
		return
	match phase:
		Phase.ROAMING:
			_watch_tank(delta)
		Phase.SUCCUMBING:
			if get_tree().paused:
				return
			if fuel.litres > 0.05:
				_end_cold()  # fuel found after all (a crate in the arm's reach)
				phase = Phase.ROAMING
				_say("ENGINE RESTARTED\nFuel restored. Cabin heating on.", 5.0)
				return
			_go_cold(delta)


# Running dry ------------------------------------------------------------------------

func _watch_tank(delta: float) -> void:
	if flow.state != GameFlow.State.DRIVING or fuel.litres > 0.0 or rover.linear_velocity.length() > 0.5:
		dry_clock = 0.0
		_nag_clock = 0.0
		return
	dry_clock += delta
	if dry_clock < tuning.stranded_after_s:
		return
	if kit.flares > 0:
		_nag_clock -= delta
		if _nag_clock <= 0.0:
			_nag_clock = 20.0
			_say("OUT OF FUEL\nPress L (D-pad down) to launch a flare. The roof crane will return the vehicle to %s." % _shelter_label(last_shelter), 10.0, Hud.Level.WARNING)
			stranded.emit(true)
		return
	stranded.emit(false)
	_start_cold()


func _start_cold() -> void:
	phase = Phase.SUCCUMBING
	cold_clock = 0.0
	_said.clear()
	_frost.show()
	_readout.show()
	_say("OUT OF FUEL · NO FLARES\nEngine stopped. Cabin heating off.", 7.0, Hud.Level.WARNING)


func _end_cold() -> void:
	cold_clock = 0.0
	cabin_c = tuning.cabin_start_c
	air_pct = tuning.air_start_pct
	_frost.hide()
	_readout.hide()
	if hud:
		hud.set_status("")
	_set_frost(0.0)
	if drone_camera:
		drone_camera.queue_free()
		drone_camera = null
		var cab := rover.get_node_or_null(^"CabinCamera") as Camera3D
		if cab:
			cab.make_current()
	if _marker:
		_marker.queue_free()
		_marker = null


func _go_cold(delta: float) -> void:
	cold_clock += delta
	var f := clampf(cold_clock / tuning.succumb_s, 0.0, 1.0)
	cabin_c = lerpf(tuning.cabin_start_c, tuning.cabin_end_c, 1.0 - pow(1.0 - f, 1.6))
	air_pct = lerpf(tuning.air_start_pct, tuning.air_end_pct, f * f)
	_readout.text = "HEATING OFF   ·   CABIN %+d °C   ·   O₂ %.1f %%" % [roundi(cabin_c), air_pct]
	_readout.modulate = Color("7fd8f0").lerp(Color("ff7a59"), f)
	# From the driver's seat it's a status line on the windscreen display.
	if hud:
		hud.set_status(_readout.text, _readout.modulate)
		_readout.visible = not hud.head_up_showing()
	_set_frost(f)
	if f > 0.2:
		_say_once(&"frost", "WINDSCREEN ICING\nDemister offline.", 6.0, Hud.Level.CAUTION)
	if f >= tuning.drone_from and drone_camera == null:
		_launch_last_drone()
	if f > 0.8:
		_say_once(&"thin", "CABIN OXYGEN CRITICAL\nLife support offline.", 6.0, Hud.Level.WARNING)
	if drone_camera:
		_fly_last_drone(delta, inverse_lerp(tuning.drone_from, 1.0, f))
	if f >= 1.0:
		_die()


## The drone's last flight: up toward the roof, camera on the rover, marking the depot
## that would have saved it.
func _launch_last_drone() -> void:
	marked_depot = nearest_depot(world.rover_map())
	drone_camera = Camera3D.new()
	drone_camera.name = "LastFlight"
	drone_camera.top_level = true
	drone_camera.far = 9000.0
	drone_camera.fov = 70.0
	add_child(drone_camera)
	_drone_from = rover.global_position + Vector3.UP * 2.4
	drone_camera.global_position = _drone_from
	drone_camera.make_current()
	if marked_depot >= 0:
		var d: Dictionary = plan.depots[marked_depot]
		var km := world.rover_map().distance_to(d.pos) / 1000.0
		_marker = _make_marker(world.map_to_world(d.pos, d.height), "FUEL  ·  %.1f km" % km)
		add_child(_marker)
		_say("DRONE LAUNCHED ON RESERVE\nFuel located %.1f km away." % km, 9.0)
	else:
		_say("DRONE LAUNCHED ON RESERVE\nNo fuel located.", 9.0, Hud.Level.WARNING)


func _fly_last_drone(delta: float, f: float) -> void:
	var r := rover.global_position
	var toward := Vector3.FORWARD
	var dist := 400.0
	if _marker:
		var to := _marker.global_position - r
		to.y = 0.0
		dist = maxf(to.length(), 1.0)
		toward = to / dist
	var height := clampf(maxf(tuning.drone_height_m, dist * 0.85), 50.0, 2600.0)
	var e := smoothstep(0.0, 1.0, f)
	var target := r + Vector3.UP * (2.4 + height * e) - toward * height * 0.3 * e
	var cam := drone_camera
	cam.global_position = cam.global_position.lerp(target, 1.0 - exp(-2.0 * delta))
	var focus := r
	if _marker:
		focus = r.lerp(_marker.global_position, 0.3 * e)
	if cam.global_position.distance_to(focus) > 1.0:
		var want := cam.global_transform.looking_at(focus, Vector3.UP)
		cam.global_basis = cam.global_basis.slerp(want.basis, 1.0 - exp(-4.0 * delta)).orthonormalized()


## The plan index of the nearest depot with fuel in it (or, if every one is dry, the
## nearest at all), or -1 if there are none.
func nearest_depot(at: Vector2) -> int:
	var best := -1
	var best_d := INF
	for wet in [true, false]:
		for i in plan.depots.size():
			var d: Dictionary = plan.depots[i]
			if wet and d.stock <= 0.05:
				continue
			var dist: float = at.distance_to(d.pos)
			if dist < best_d:
				best = i
				best_d = dist
		if best >= 0:
			return best
	return best


func _die() -> void:
	if phase == Phase.DEAD:
		return
	phase = Phase.DEAD
	var depot_line := ""
	if marked_depot >= 0:
		depot_line = "The nearest fuel was %.1f km away. " % (world.rover_map().distance_to(plan.depots[marked_depot].pos) / 1000.0)
	var detail := "%s%.1f km driven, %d shelter%s reached, %d salvage found, %d crane rescue%s. Seed %s." % [
		depot_line, flow.distance_m / 1000.0, world.visited_shelters().size(),
		"" if world.visited_shelters().size() == 1 else "s", kit.salvage_found, rescues,
		"" if rescues == 1 else "s", plan.seed_text]
	# Permadeath: the level listens to `died` and makes the next restart a new map.
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_black, ^"color:a", 0.85, 3.0)
	tw.tween_callback(func():
		flow.lose(detail, "Lost to the cold", "R or Start: a new run on a new map. Nothing carries over."))
	died.emit()


# The crane ---------------------------------------------------------------------------

## The rover is high in the claws: black out, set it down in the last shelter, get out.
func _set_down() -> void:
	# Keeps running while the shelter tablet pauses the world, or the screen stays black.
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_black, ^"color:a", 1.0, 1.2)
	tw.tween_callback(_arrive)
	tw.tween_interval(0.3)
	tw.tween_property(_black, ^"color:a", 0.0, 1.0)


func _arrive() -> void:
	var s: Dictionary = plan.shelters[last_shelter]
	if is_instance_valid(rescue):
		rescue.release()
		rescue.queue_free()
	rescue = null
	# Move the rover over the shelter before building there: the world sinks props by the
	# planet's curve as seen from the rover, so a shelter built while the rover was still
	# kilometres away would sit metres underground.
	world.move_rover_to(s.pos, s.height + 3.0)
	var shelter := world.shelter_node(last_shelter)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	if shelter:
		rover.global_transform = shelter.spawn_transform()
	var cab := rover.get_node_or_null(^"CabinCamera") as Camera3D
	if cab:
		cab.make_current()
	rescues += 1
	phase = Phase.ROAMING
	dry_clock = 0.0
	flow.state = GameFlow.State.DRIVING
	if shelter:
		# Not a leg driven: the crane brought it.
		flow.leg_from = shelter
		flow.arrival_note = "The roof crane set the rover down in the bay and went back up into the dark. %s" % (
			"No flare left in the rack: find one in salvage before the next long run." if kit.flares <= 0 else "")
		flow.enter_shelter(shelter)
		rescued.emit(shelter)


# Shelters ----------------------------------------------------------------------------

func _on_shelter_entered(shelter: Shelter) -> void:
	var i := world.shelter_index(shelter)
	if i >= 0:
		last_shelter = i


func _shelter_label(i: int) -> String:
	return plan.shelters[i].label if i >= 0 else "the last shelter"


# Cabin overlay -----------------------------------------------------------------------

func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "ColdOverlay"
	_overlay.layer = 0
	add_child(_overlay)
	_frost = ColorRect.new()
	_frost.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://systems/run/frost.gdshader")
	_frost.material = mat
	_frost.hide()
	_overlay.add_child(_frost)
	_black = ColorRect.new()
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.color = Color(0.0, 0.0, 0.0, 0.0)
	_overlay.add_child(_black)
	_readout = Label.new()
	_readout.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_readout.position.y -= 90.0
	_readout.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_readout.add_theme_font_size_override(&"font_size", 22)
	_readout.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	_readout.add_theme_constant_override(&"outline_size", 6)
	_readout.hide()
	_overlay.add_child(_readout)


func _set_frost(f: float) -> void:
	(_frost.material as ShaderMaterial).set_shader_parameter(&"amount", f)


## A pillar of light over a map point, with a label that stays readable from the air.
func _make_marker(at: Vector3, text: String) -> Node3D:
	var root := Node3D.new()
	root.name = "DepotMarker"
	root.top_level = true
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.5, 0.95, 1.0, 0.55)
	mat.emission_enabled = true
	mat.emission = Color("7fd8f0")
	mat.emission_energy_multiplier = 3.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := CylinderMesh.new()
	beam.top_radius = 6.0
	beam.bottom_radius = 6.0
	beam.height = 1600.0
	beam.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = beam
	mi.position.y = 800.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var label := Label3D.new()
	label.text = text
	label.fixed_size = true
	label.pixel_size = 0.0012
	label.font_size = 36
	label.outline_size = 10
	label.no_depth_test = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("7fd8f0")
	label.position.y = 120.0
	root.add_child(label)
	root.position = at
	return root


func _say(text: String, seconds := 5.0, level: int = Hud.Level.INFO) -> void:
	if hud:
		hud.show_prompt(text, seconds, level)


func _say_once(key: StringName, text: String, seconds := 5.0, level: int = Hud.Level.INFO) -> void:
	if not _said.has(key):
		_said[key] = true
		_say(text, seconds, level)
