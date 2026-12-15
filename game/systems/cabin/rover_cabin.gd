class_name RoverCabin
extends Node3D
## The rover's detailed cabin (V1): the Blender model in art/rover/cabin.glb (built by
## art/blender/rover_cabin.py), dressed with the game's materials, with live dash
## screens, a steering wheel that turns with the steering, wipers (G) that clear arcs
## in the dust on the windscreen, and the screen glow that lights the dash.
##
## Sits under Rover/Body so it leans with the body. Layout is rover space: +Z forward,
## +Y up, +X the driver's (left) side.

const MATERIAL_DIR := "res://art/rover/materials/"
const GLASS_SHADER := preload("res://art/rover/materials/cabin_glass.gdshader")
const GLASS_GRIME := preload("res://art/rover/textures/glass_grime.png")
## Where the wipers park, degrees from straight up toward the passenger side. Fixed by
## the model (WIPER_REST in art/blender/rover_cabin.py); they sweep back from here.
const WIPER_REST_DEG: Array[float] = [80.0, 78.0]
const SCREENS := {
	&"ScreenDriver": [DashDisplay.Kind.DRIVER, Vector2i(720, 240)],
	&"ScreenCentre": [DashDisplay.Kind.CENTRE, Vector2i(450, 255)],
	&"ScreenCondition": [DashDisplay.Kind.CONDITION, Vector2i(560, 308)],
}

@export var model: PackedScene = preload("res://art/rover/cabin.glb")
@export var tuning: CabinTuning

var wipers_on := false
## 0 at rest, 1 at the far end of the sweep.
var wiper_phase := 0.0
## Overall dust on the glass, and how clean the wiper arcs are.
var dust := 0.6
var wiped := 0.75

var _rover: Rover
var _camera: Camera3D
var _drone: Camera3D
var _fuel: FuelTank
var _condition: RoverCondition
var _cargo: Cargo
var _arm: RobotArm
var _hud: Node
var _root: Node3D
var _wheel: Node3D
var _wheel_rest: Transform3D
var _wipers: Array[Node3D] = []
var _wiper_rest: Array[Transform3D] = []
var _wiper_t := 0.0
var _windscreen_mat: ShaderMaterial
var _glass_mats: Array[ShaderMaterial] = []
var _displays: Array[DashDisplay] = []
var _screen_clock := 0.0
var _clock := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = CabinTuning.new()
	dust = tuning.start_dust
	_rover = _find_rover()
	_root = model.instantiate()
	_root.name = "Model"
	add_child(_root)
	_dress(_root)
	_wheel = _root.find_child("SteeringWheel", true, false) as Node3D
	if _wheel:
		_wheel_rest = _wheel.transform
	for n in [&"WiperDriver", &"WiperPassenger"]:
		var w := _root.find_child(n, true, false) as Node3D
		if w:
			_wipers.append(w)
			_wiper_rest.append(w.transform)
	_build_lights()
	_build_labels()
	if _rover:
		_camera = _rover.get_node_or_null(^"CabinCamera")
		_drone = _rover.get_node_or_null(^"DroneCamera")
		_fuel = _rover.get_node_or_null(^"FuelTank")
		_condition = _rover.get_node_or_null(^"RoverCondition")
		_cargo = _rover.get_node_or_null(^"Cargo")
		_arm = _rover.get_node_or_null(^"RobotArm")
	_refresh_screens()


func _find_rover() -> Rover:
	var n := get_parent()
	while n and not n is Rover:
		n = n.get_parent()
	return n as Rover


## True while the dash screens are what the driver sees (so the HUD can step back).
func is_showing_dash() -> bool:
	if not is_visible_in_tree():
		return false
	return _camera == null or _camera.current


func set_wipers(on: bool) -> void:
	wipers_on = on


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"wipers"):
		set_wipers(not wipers_on)


func _process(delta: float) -> void:
	_clock += delta
	_turn_wheel()
	_sweep_wipers(delta)
	_update_glass(delta)
	_screen_clock += delta
	if _screen_clock >= 1.0 / tuning.screen_hz:
		_screen_clock = 0.0
		_refresh_screens()


# --- materials -------------------------------------------------------------

func _dress(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		if SCREENS.has(StringName(mi.name)):
			_make_screen(mi)
		elif mi.name.begins_with("Windscreen") or mi.name.begins_with("SideWindow"):
			_make_glass(mi)
		else:
			for i in mi.mesh.get_surface_count():
				var src := mi.mesh.surface_get_material(i)
				var path := MATERIAL_DIR + (src.resource_name if src else "") + ".tres"
				if src and ResourceLoader.exists(path):
					mi.set_surface_override_material(i, load(path))
		# Small trim casts no useful shadow; the shell and big panels do.
		if mi.name.begins_with("Wiper") or mi.name == "SteeringWheel":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in node.get_children():
		_dress(c)


func _make_glass(mi: MeshInstance3D) -> void:
	var m := ShaderMaterial.new()
	m.shader = GLASS_SHADER
	var box := mi.mesh.get_aabb()
	m.set_shader_parameter(&"size", Vector2(box.size.x, box.size.y))
	m.set_shader_parameter(&"grime_tex", GLASS_GRIME)
	var is_windscreen := mi.name.begins_with("Windscreen")
	m.set_shader_parameter(&"has_wipers", is_windscreen)
	if is_windscreen:
		_windscreen_mat = m
		# Wiper pivots in the glass's own plane (the pivots sit just below it).
		var inv := mi.transform.affine_inverse()
		var pivots: Array[Vector2] = []
		for n in [&"WiperDriver", &"WiperPassenger"]:
			var w := _root.find_child(n, true, false) as Node3D
			if w:
				var p := inv * w.transform.origin
				pivots.append(Vector2(p.x, p.y))
		if pivots.size() == 2:
			m.set_shader_parameter(&"pivot_a", pivots[0])
			m.set_shader_parameter(&"pivot_b", pivots[1])
		var sweep := tuning.wiper_sweep_deg
		m.set_shader_parameter(&"sweep_a", Vector2(WIPER_REST_DEG[0] - sweep, WIPER_REST_DEG[0]))
		m.set_shader_parameter(&"sweep_b", Vector2(WIPER_REST_DEG[1] - sweep, WIPER_REST_DEG[1]))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glass_mats.append(m)


func _make_screen(mi: MeshInstance3D) -> void:
	var spec: Array = SCREENS[StringName(mi.name)]
	var vp := SubViewport.new()
	vp.name = String(mi.name) + "View"
	vp.size = spec[1]
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var display := DashDisplay.new()
	display.kind = spec[0]
	display.size = Vector2(spec[1])
	vp.add_child(display)
	add_child(vp)
	_displays.append(display)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = vp.get_texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_lights() -> void:
	# Screens light the dash and the driver a little.
	for spec in [[Vector3(0.45, 1.5, 0.82), Color("f4a259"), 0.08], [Vector3(-0.1, 1.39, 0.8), Color("f4a259"), 0.12],
			[Vector3(-0.58, 1.43, 0.82), Color("7fd8f0"), 0.15]]:
		var l := OmniLight3D.new()
		l.position = spec[0]
		l.light_color = spec[1]
		l.light_energy = spec[2]
		l.omni_range = 0.9
		l.shadow_enabled = false
		add_child(l)
	# Soft fill standing in for light bouncing in through the glass.
	var fill := OmniLight3D.new()
	fill.name = "CabinFill"
	fill.position = Vector3(0.0, 1.85, 0.6)
	fill.light_color = Color(0.82, 0.8, 0.88)
	fill.light_energy = 0.35
	fill.omni_range = 2.2
	add_child(fill)


## Stencils and switch legends: small, but they make the switches read as switches.
func _build_labels() -> void:
	var eye := Vector3(0.45, 1.72, 0.35)
	var rows := [
		# pivot (same as the model's switch plates), extra pitch, legend y, x start, step, names
		[Vector3(0.45, 1.24, 0.84), 15.0, 0.03, -0.17, 0.068, ["MODE", "LOW", "DIFF", "LOCK", "CAB", "HAZ"]],
		[Vector3(-0.1, 1.2, 0.84), 22.0, 0.068, -0.14, 0.07, ["PUMP A", "PUMP B", "HEAT", "VENT", "SEAL"]],
		[Vector3(-0.54, 1.22, 0.84), 15.0, 0.033, -0.16, 0.08, ["ARM", "CLAW", "DRONE", "LAMP", "PURGE"]],
		[Vector3(-0.1, 1.53, 1.0), 0.0, -0.03, -0.14, 0.07, ["FUEL", "AIR", "BEACON", "RADIO", "ALARM"]],
	]
	for r in rows:
		var pivot := _facing(r[0], eye, r[1])
		for k in r[5].size():
			var l := _label(r[5][k], 9, Color("f4a259", 0.75), false)
			l.transform = pivot * Transform3D(Basis.IDENTITY, Vector3(r[3] + k * r[4], r[2], 0.004))
	# Stencils on the bulkhead hatch (it faces forward, into the cabin).
	var hatch := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.55, -0.998))
	var s := _label("ARM BAY · AIRLOCK", 22, Color(0.85, 0.82, 0.78, 0.8), true)
	s.transform = hatch * Transform3D(Basis.IDENTITY, Vector3(0, 0.25, 0.0))
	var k2 := _label("SEAL BEFORE OPENING", 12, Color(0.95, 0.6, 0.25, 0.85), true)
	k2.transform = hatch * Transform3D(Basis.IDENTITY, Vector3(0, -0.2, 0.0))
	var unit := _label("SB-07", 16, Color(0.85, 0.82, 0.88, 0.7), true)
	unit.transform = _facing(Vector3(-0.58, 1.06, 0.86), eye, -8.0) * Transform3D(Basis.IDENTITY, Vector3(0.16, 0.06, 0.012))


func _label(text: String, size: int, col: Color, shaded: bool) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size * 4
	l.outline_size = 0
	l.pixel_size = 0.00025
	l.modulate = col
	l.shaded = shaded
	l.double_sided = false
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(l)
	return l


## A transform at pos whose +Z faces the eye (pitch only), like the model's panels.
static func _facing(pos: Vector3, eye: Vector3, extra_pitch: float) -> Transform3D:
	var to_eye := eye - pos
	to_eye.x = 0.0
	var b := Basis.looking_at(-to_eye.normalized(), Vector3.UP)
	return Transform3D(b * Basis(Vector3.RIGHT, deg_to_rad(extra_pitch)), pos)


# --- moving parts ----------------------------------------------------------

func steering_wheel_deg() -> float:
	if _rover == null:
		return 0.0
	var lock := tuning.pad_wheel_lock_deg
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels and wheels.has_wheel() and wheels.profile:
		lock = wheels.profile.steer_lock_deg
	return _rover.steer_fraction() * lock * 0.5


func _turn_wheel() -> void:
	if _wheel == null:
		return
	# The wheel's local +Z points at the driver: positive turns it anticlockwise, to the left.
	_wheel.transform = _wheel_rest * Transform3D(Basis(Vector3.BACK, deg_to_rad(steering_wheel_deg())), Vector3.ZERO)


func _sweep_wipers(delta: float) -> void:
	if _wipers.is_empty():
		return
	if wipers_on or _wiper_t > 0.0:
		_wiper_t += delta / tuning.wiper_period
		if _wiper_t >= 1.0:
			_wiper_t = fmod(_wiper_t, 1.0) if wipers_on else 0.0
	wiper_phase = 0.5 - 0.5 * cos(_wiper_t * TAU)
	var angle := -deg_to_rad(tuning.wiper_sweep_deg) * wiper_phase
	for i in _wipers.size():
		_wipers[i].transform = _wiper_rest[i] * Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO)


func _update_glass(delta: float) -> void:
	if _rover:
		var speed := absf(_rover.forward_speed)
		var s := _rover.surface
		var dusty := s.dust if s else 0.5
		var gain := speed * delta / 1000.0 * tuning.dust_per_km * dusty
		dust = minf(dust + gain, tuning.max_dust)
		wiped = maxf(wiped - gain * 2.0, 0.0)
	if wipers_on:
		wiped = minf(wiped + delta * tuning.wipe_rate, 1.0)
	for m in _glass_mats:
		m.set_shader_parameter(&"dust", dust)
	if _windscreen_mat:
		_windscreen_mat.set_shader_parameter(&"wiped", wiped)


# --- screens ---------------------------------------------------------------

func _refresh_screens() -> void:
	var d := screen_data()
	for disp in _displays:
		disp.data = d
		disp.clock = _clock
		disp.queue_redraw()


## Everything the three screens show, read from the rover's systems.
func screen_data() -> Dictionary:
	var d := {}
	if _rover == null:
		return d
	d.speed_kmh = roundi(absf(_rover.forward_speed) * 3.6)
	d.engine_running = _rover.engine_running
	d.drive_mode = "AWD" if _rover.tuning and _rover.tuning.all_wheel_drive else "2WD"
	if _rover.parked:
		d.drive_mode = "PARK"
	if _fuel and _fuel.tuning:
		d.litres = _fuel.litres
		d.capacity = _fuel.tuning.capacity_l
		d.fuel_fraction = _fuel.fraction()
		d.fuel_low = _fuel.is_low()
		d.range_km = _fuel.range_m() / 1000.0
	var s := _rover.surface
	if s:
		d.surface_name = s.display_name.to_upper()
		d.surface_kind = s.kind
		d.surface_color = s.lamp_color
		d.grip = _rover.surface_grip
	if _rover.locked_wheels > 0:
		d.slip = "WHEELS LOCKED"
	elif _rover.spinning_wheels > 0:
		d.slip = "WHEELSPIN"
	var goal := _goal()
	if goal:
		var to_goal := goal.global_position - _rover.global_position
		to_goal.y = 0.0
		var fwd := _rover.global_basis.z
		fwd.y = 0.0
		d.next_stop = str(goal.get(&"label"))
		d.next_stop_km = to_goal.length() / 1000.0
		d.next_stop_bearing = fwd.signed_angle_to(to_goal, Vector3.UP) if to_goal.length() > 1.0 else 0.0
		if _fuel:
			d.range_short = _fuel.range_m() < to_goal.length()
	if _condition:
		d.tires = _condition.health(RoverCondition.Part.TIRES)
		d.chassis = _condition.health(RoverCondition.Part.CHASSIS)
		d.engine = _condition.health(RoverCondition.Part.ENGINE)
		d.leak = _condition.leak_lps() > 0.0
	if _cargo:
		d.rations = _cargo.rations
		d.kits = _cargo.repair_kits
		d.fed = _cargo.fed
	return d


func _goal() -> Node3D:
	if _hud == null or not is_instance_valid(_hud):
		_hud = get_tree().get_first_node_in_group(&"hud")
	if _hud and _hud.has_method(&"goal"):
		var g: Node3D = _hud.goal()
		if g and is_instance_valid(g):
			return g
	return null
