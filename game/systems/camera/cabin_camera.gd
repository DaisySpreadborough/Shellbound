class_name CabinCamera
extends Camera3D
## First-person driver's view. Look around with the mouse or right stick;
## the view drifts back to the road when the stick is released. Q and E glance
## out of the side windows while held, for keyboard drivers.

@export_range(0.01, 1.0, 0.01) var mouse_sensitivity := 0.15  ## degrees per pixel
@export_range(10.0, 360.0, 1.0) var stick_speed_deg := 140.0
@export_range(0.0, 179.0, 1.0) var max_yaw_deg := 120.0
@export_range(0.0, 89.0, 1.0) var max_pitch_up_deg := 50.0
@export_range(0.0, 89.0, 1.0) var max_pitch_down_deg := 35.0
## How fast the view returns forward after stick look stops (per second).
@export_range(0.0, 20.0, 0.1) var recenter_rate := 2.5
## Seconds of no stick input before recentering starts.
@export_range(0.0, 5.0, 0.1) var recenter_delay := 1.0

## How far a held glance key (Q/E) turns the head.
@export_range(0.0, 150.0, 1.0) var glance_deg := 75.0
## How quickly the head turns into and out of a glance (per second).
@export_range(1.0, 40.0, 0.5) var glance_rate := 10.0

## Set every frame by RoverEffects: a small head shake (pitch, yaw, roll in degrees, and a
## position nudge in metres) and extra field of view at speed. Zero means a steady view.
var shake_deg := Vector3.ZERO
var shake_offset := Vector3.ZERO
var fov_boost := 0.0
## Set by RoverEffects: the visual lean of the rover's body (the cabin moves with it) and
## the driver's head swaying in corners (roll, then sideways and fore-aft slide).
var body_lean := Transform3D.IDENTITY
var head_sway_deg := Vector3.ZERO
var head_slide := Vector3.ZERO

var _yaw := 0.0
var _glance := 0.0
var _pitch := 0.0
var _idle := 0.0
var _rest_basis: Basis
var _rest_position: Vector3
var _rest_fov: float


func _ready() -> void:
	_rest_basis = transform.basis
	_rest_position = transform.origin
	_rest_fov = fov


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch -= event.relative.y * mouse_sensitivity
		_clamp()


func _process(delta: float) -> void:
	var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	if stick.length() > 0.0:
		_yaw -= stick.x * stick_speed_deg * delta
		_pitch -= stick.y * stick_speed_deg * delta
		_clamp()
		_idle = 0.0
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# Mouse look holds its angle; stick look (or a freed mouse) drifts back.
		_idle += delta
		if _idle > recenter_delay:
			var t := 1.0 - exp(-recenter_rate * delta)
			_yaw = lerpf(_yaw, 0.0, t)
			_pitch = lerpf(_pitch, 0.0, t)
	if Input.is_action_just_pressed(&"look_reset"):
		_yaw = 0.0
		_pitch = 0.0
	var glance_target := Input.get_axis(&"glance_right", &"glance_left") * glance_deg
	_glance = lerpf(_glance, glance_target, 1.0 - exp(-glance_rate * delta))
	var yaw := clampf(_yaw + _glance, -max_yaw_deg, max_yaw_deg)
	# Head sway is in the rover's frame (before the look), so it tilts the horizon the same
	# way whichever direction the driver is looking.
	var head := Basis.from_euler(head_sway_deg * (PI / 180.0))
	var look := head * _rest_basis \
		* Basis(Vector3.UP, deg_to_rad(yaw)) \
		* Basis(Vector3.RIGHT, deg_to_rad(_pitch)) \
		* Basis.from_euler(shake_deg * (PI / 180.0))
	transform = body_lean * Transform3D(look, _rest_position + head_slide + _rest_basis * shake_offset)
	fov = _rest_fov + fov_boost


func _clamp() -> void:
	_yaw = clampf(_yaw, -max_yaw_deg, max_yaw_deg)
	_pitch = clampf(_pitch, -max_pitch_down_deg, max_pitch_up_deg)
