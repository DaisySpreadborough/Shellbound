class_name CraneRescue
extends Node3D
## The flare and the roof crane. fire() sends a red flare up from the rover; a little later
## a monstrously large crane robot comes down out of the roof haze on cables kilometres
## long, closes its claws round the rover and hauls it up. A chase camera watches from the
## ground. When the rover is high in the claws `carried` is emitted: the caller fades the
## screen, sets the rover down in the last shelter and frees this node.
##
## Timings are in RunTuning (game/data/run.tres). Built in code from the shared prop
## materials, so it bends with the planet like the rest of the region.

signal crane_arriving
signal grabbed
## The rover is high in the claws: time to fade out and put it down at the shelter.
signal carried

enum Step { FLARE, WAIT, DESCEND, GRAB, LIFT, DONE }

const FLARE_RED := Color("ff3d2e")
## Seconds the flare takes to climb before the wait for the crane starts.
const FLARE_RISE_S := 3.5
## Where the claws hold the rover, below the crane head's origin.
const GRAB_DEPTH := 0.0
## Housing above the grab point.
const BODY_Y := 17.0

var tuning: RunTuning
var rover: Rover
var step := Step.FLARE
## Seconds into the current step.
var clock := 0.0
var camera: Camera3D

var _flare: Node3D
var _flare_light: OmniLight3D
var _flare_from := Vector3.ZERO
var _head: Node3D
var _claws: Array[Node3D] = []
var _beacons: Array[OmniLight3D] = []
var _carry := Transform3D.IDENTITY
var _gravity_before := 1.0
var _holding := false
var _above := Vector3.ZERO  # head position when it reaches the rover
var _sound: AudioStreamPlayer
var _hum: AudioStreamPlayer


## Fire the flare from the rover and start the whole rescue.
func fire(on: Rover, with: RunTuning) -> void:
	rover = on
	tuning = with
	top_level = true
	global_transform = Transform3D.IDENTITY
	_build_flare()
	_build_crane()
	_head.visible = false
	_sound = AudioStreamPlayer.new()
	_sound.bus = &"World"
	add_child(_sound)
	_play("vehicle/impact_light_2", -4.0)
	step = Step.FLARE
	clock = 0.0


func head_position() -> Vector3:
	return _head.global_position


func _physics_process(delta: float) -> void:
	if rover == null:
		return
	clock += delta
	match step:
		Step.FLARE:
			_fly_flare()
			if clock >= FLARE_RISE_S:
				_next(Step.WAIT)
		Step.WAIT:
			_fly_flare()
			if clock >= tuning.crane_delay_s:
				_start_descent()
		Step.DESCEND:
			_fly_flare()
			var f := clampf(clock / tuning.crane_descend_s, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - f, 3.0)  # fast out of the haze, slow at the end
			_above = rover.global_position + Vector3.UP * GRAB_DEPTH
			_head.global_position = _above + Vector3.UP * tuning.crane_start_height_m * (1.0 - e)
			_head.rotation.y = lerp_angle(_head.rotation.y, rover.global_rotation.y, 1.0 - exp(-1.5 * delta))
			_set_claws(1.0)
			if f >= 1.0:
				_start_grab()
		Step.GRAB:
			_hold(false)
			_set_claws(1.0 - smoothstep(0.0, 1.0, clock / tuning.crane_grab_s))
			if clock >= tuning.crane_grab_s:
				_next(Step.LIFT)
				_play("world/clank_2", 2.0)
		Step.LIFT:
			var f := clock / tuning.crane_lift_s
			# Slow to take the weight, then away up into the haze.
			_head.global_position = _above + Vector3.UP * (f * f * 420.0 + f * 6.0)
			_hold()
			if f >= 1.0:
				_next(Step.DONE)
				carried.emit()
		Step.DONE:
			_hold()
	_aim_camera(delta)
	if not _head.global_transform.is_finite() or (camera and not camera.global_transform.is_finite()):
		print("NAN step ", step, " head ", _head.global_transform, " cam ", camera.global_transform if camera else null, " rover ", rover.global_transform)
	# Warning lamps turn.
	for k in _beacons.size():
		_beacons[k].light_energy = 3.0 + 3.0 * sin(clock * 4.0 + k * PI * 0.5)


## Keep the rover where the claws hold it, still.
func _hold(move := true) -> void:
	_holding = true
	if move:
		rover.global_transform = _head.global_transform * _carry
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO


## Let go of the rover (its weight back) before it's set down.
func release() -> void:
	if _holding:
		rover.gravity_scale = _gravity_before
		rover.linear_velocity = Vector3.ZERO
		rover.angular_velocity = Vector3.ZERO
		_holding = false


func _exit_tree() -> void:
	release()


func _next(s: Step) -> void:
	step = s
	clock = 0.0


func _start_descent() -> void:
	_next(Step.DESCEND)
	_head.visible = true
	_head.rotation.y = rover.global_rotation.y + 0.6
	_above = rover.global_position
	_head.global_position = _above + Vector3.UP * tuning.crane_start_height_m
	_play("world/groan_3", 4.0)
	_hum = AudioStreamPlayer.new()
	_hum.bus = &"World"
	_hum.stream = SoundBank.loop("world/tower_hum")
	_hum.volume_db = -6.0
	add_child(_hum)
	if _hum.stream:
		_hum.play()
	_make_camera()
	crane_arriving.emit()


func _start_grab() -> void:
	_next(Step.GRAB)
	_head.global_position = _above
	_play("world/clank_1", 2.0)
	# Not frozen: a frozen VehicleBody3D's wheels go to NaN. Weightless instead, and put
	# where the claws hold it every tick.
	_gravity_before = rover.gravity_scale
	rover.gravity_scale = 0.0
	_hold(false)
	_carry = _head.global_transform.affine_inverse() * rover.global_transform
	grabbed.emit()


## A chase camera on the ground a little way off, looking up at the crane as it comes
## down, then at the rover as it's carried off.
func _make_camera() -> void:
	camera = Camera3D.new()
	camera.name = "CraneCamera"
	camera.top_level = true
	camera.far = 9000.0
	camera.fov = 62.0
	add_child(camera)
	var side := rover.global_basis.x
	side.y = 0.0
	side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
	var back := -rover.global_basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	camera.global_position = rover.global_position + side * 26.0 + back * 22.0 + Vector3.UP * 3.5
	camera.look_at(_head.global_position, Vector3.UP)
	camera.make_current()


func _aim_camera(delta: float) -> void:
	if camera == null:
		return
	var focus: Vector3
	match step:
		Step.DESCEND:
			focus = rover.global_position.lerp(_head.global_position, 0.55) + Vector3.UP * 8.0
		_:
			focus = rover.global_position + Vector3.UP * 6.0
	var want := camera.global_transform.looking_at(focus, Vector3.UP)
	camera.global_basis = camera.global_basis.slerp(want.basis, 1.0 - exp(-3.0 * delta)).orthonormalized()


## 1 = claws open wide, 0 = closed under the rover.
func _set_claws(open: float) -> void:
	for claw in _claws:
		claw.rotation.x = lerpf(0.22, -0.62, open)  # + swings the tip inward


func _fly_flare() -> void:
	if _flare == null:
		return
	var t := clock if step == Step.FLARE else FLARE_RISE_S + clock + (tuning.crane_delay_s if step == Step.DESCEND else 0.0)
	var rise := 1.0 - pow(1.0 - clampf(t / FLARE_RISE_S, 0.0, 1.0), 2.0)
	var drift := maxf(t - FLARE_RISE_S, 0.0)
	_flare.global_position = _flare_from + Vector3(drift * 1.5, 240.0 * rise - drift * 0.8, drift * 0.6)
	_flare_light.light_energy = 14.0 + 4.0 * sin(t * 23.0) + 3.0 * sin(t * 37.0)


func _play(path: String, db: float) -> void:
	var s := SoundBank.get_sound(path)
	if s and _sound:
		_sound.stream = s
		_sound.volume_db = db
		_sound.play()


func _build_flare() -> void:
	_flare_from = rover.global_position + Vector3.UP * 3.0
	_flare = Node3D.new()
	_flare.name = "Flare"
	add_child(_flare)
	_flare.global_position = _flare_from
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = FLARE_RED.lightened(0.4)
	mat.emission_enabled = true
	mat.emission = FLARE_RED
	mat.emission_energy_multiplier = 12.0
	var ball := SphereMesh.new()
	ball.radius = 1.2
	ball.height = 2.4
	ball.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = ball
	_flare.add_child(mi)
	_flare_light = OmniLight3D.new()
	_flare_light.light_color = FLARE_RED
	_flare_light.light_energy = 14.0
	_flare_light.omni_range = 650.0
	_flare_light.omni_attenuation = 1.6
	_flare.add_child(_flare_light)


## The crane: a housing the size of a warehouse with four claws hung under it, warning
## lamps, a floodlight pointing down, and cables up into the roof.
func _build_crane() -> void:
	_head = Node3D.new()
	_head.name = "CraneHead"
	add_child(_head)
	var body := "robot"
	var dark := "robot_dark"
	_box(_head, dark, Vector3(30.0, 10.0, 30.0), Vector3(0.0, BODY_Y + 5.0, 0.0))
	_box(_head, body, Vector3(34.0, 2.0, 34.0), Vector3(0.0, BODY_Y, 0.0))
	_box(_head, body, Vector3(18.0, 8.0, 18.0), Vector3(0.0, BODY_Y + 13.0, 0.0))
	# Drum housings for the cables.
	for x in [-1.0, 1.0]:
		var drum := MeshInstance3D.new()
		drum.mesh = PropMaterials.unit_cylinder(dark)
		drum.scale = Vector3(7.0, 26.0, 7.0)
		drum.rotation.z = PI / 2.0
		drum.position = Vector3(0.0, BODY_Y + 19.0, x * 6.0)
		_head.add_child(drum)
	# Cables, up into the haze (and on to the roof, out of sight).
	for c: Vector2 in [Vector2(-5, -5), Vector2(5, -5), Vector2(5, 5), Vector2(-5, 5)]:
		var cable := MeshInstance3D.new()
		cable.mesh = PropMaterials.unit_cylinder(dark)
		cable.scale = Vector3(1.1, 5000.0, 1.1)
		cable.position = Vector3(c.x, BODY_Y + 2500.0, c.y)
		cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_head.add_child(cable)
	# Four claws, hinged under the housing's edges, each with a hooked finger at the tip.
	for k in 4:
		var turn := Node3D.new()
		turn.rotation.y = k * PI / 2.0
		_head.add_child(turn)
		var hinge := Node3D.new()
		hinge.position = Vector3(0.0, BODY_Y - 1.0, 9.0)
		turn.add_child(hinge)
		_box(hinge, dark, Vector3(5.0, 3.0, 3.0), Vector3.ZERO)
		_box(hinge, body, Vector3(3.2, 17.0, 2.4), Vector3(0.0, -8.5, 0.0))
		_box(hinge, dark, Vector3(3.6, 2.2, 7.5), Vector3(0.0, -17.2, -2.6))
		_box(hinge, "beacon", Vector3(0.6, 0.6, 0.6), Vector3(0.0, -14.0, 1.3))
		_claws.append(hinge)
	# Warning lamps round the housing, and a floodlight onto the rover.
	for k in 4:
		var a := k * PI / 2.0 + PI / 4.0
		var at := Vector3(cos(a) * 16.0, BODY_Y - 1.5, sin(a) * 16.0)
		_box(_head, "beacon", Vector3(1.4, 1.4, 1.4), at)
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.6, 0.25)
		lamp.light_energy = 4.0
		lamp.omni_range = 60.0
		lamp.position = at + Vector3.DOWN
		_head.add_child(lamp)
		_beacons.append(lamp)
	var flood := SpotLight3D.new()
	flood.light_color = Color(1.0, 0.92, 0.8)
	flood.light_energy = 12.0
	flood.spot_range = 140.0
	flood.spot_angle = 32.0
	flood.position = Vector3(0.0, BODY_Y - 1.5, 0.0)
	flood.rotation.x = -PI / 2.0
	flood.shadow_enabled = true
	_head.add_child(flood)


func _box(parent: Node3D, look: String, size: Vector3, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = PropMaterials.unit_box(look)
	mi.scale = size
	mi.position = pos
	parent.add_child(mi)
	return mi
