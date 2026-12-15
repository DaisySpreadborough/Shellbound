class_name Hud
extends CanvasLayer
## Cabin readouts (fuel gauge, range estimate, traction lamp, speed, goal distance),
## short prompts, the pause menu, and the end-of-run screens. GameFlow decides when
## each shows; the HUD only draws them.

signal resume_pressed
signal restart_pressed
signal quit_pressed

const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const SHORT := Color("ff7a59")  ## range will not reach the goal

@export var rover: Rover

@onready var _gauge: FuelGauge = %FuelGauge
@onready var _litres: Label = %Litres
@onready var _range: Label = %Range
@onready var _surface: Label = %Surface
@onready var _speed: Label = %Speed
@onready var _goal_label: Label = %Goal
@onready var _prompt: Control = %Prompt
@onready var _prompt_text: Label = %PromptText
@onready var _game_over: Control = %GameOver
@onready var _end_title: Label = %Title
@onready var _game_over_detail: Label = %GameOverDetail
@onready var _end_hint: Label = %Hint
@onready var _pause: Control = %Pause
@onready var _wheel: Label = %WheelStatus

var _fuel: FuelTank
var _goal: GoalZone
var _blink_time := 0.0
var _prompt_left := 0.0


func _ready() -> void:
	_game_over.hide()
	_pause.hide()
	_prompt.hide()
	%Resume.pressed.connect(resume_pressed.emit)
	%Restart.pressed.connect(restart_pressed.emit)
	%Quit.pressed.connect(quit_pressed.emit)
	if rover:
		bind(rover)
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels:
		wheels.wheel_changed.connect(_on_wheel_changed)
	_on_wheel_changed()


func bind(target: Rover) -> void:
	rover = target
	_fuel = rover.get_node("FuelTank") as FuelTank
	_gauge.low_fraction = _fuel.tuning.low_fraction
	_fuel.changed.connect(_on_fuel_changed)
	_on_fuel_changed(_fuel.litres, _fuel.tuning.capacity_l)


## Point the goal readout at a beacon (null hides it).
func set_goal(goal: GoalZone) -> void:
	_goal = goal
	_goal_label.visible = goal != null


## A short message across the top of the windscreen.
func show_prompt(text: String, seconds := 4.0) -> void:
	_prompt_text.text = text
	_prompt_left = seconds
	_prompt.modulate.a = 1.0
	_prompt.show()


func prompt_text() -> String:
	return _prompt_text.text if _prompt.visible else ""


func show_game_over(detail: String, title := "Out of fuel", hint := "Press R or Start to try again") -> void:
	_end_title.text = title
	_end_title.add_theme_color_override(&"font_color", AMBER)
	_game_over_detail.text = detail
	_end_hint.text = hint
	_game_over.show()


func show_win(title: String, detail: String, hint: String) -> void:
	_end_title.text = title
	_end_title.add_theme_color_override(&"font_color", Color("7fd8f0"))
	_game_over_detail.text = detail
	_end_hint.text = hint
	_game_over.show()


func hide_game_over() -> void:
	_game_over.hide()


func show_pause(on: bool) -> void:
	_pause.visible = on
	if on:
		%Resume.grab_focus()


func _process(delta: float) -> void:
	_update_prompt(delta)
	if rover == null:
		return
	_speed.text = "%d km/h" % roundi(absf(rover.forward_speed) * 3.6)
	var range_m := _fuel.range_m()
	_range.text = "range ~%.1f km" % (range_m / 1000.0)
	_blink_time += delta
	_gauge.warn_blink = _fuel.is_low() and fmod(_blink_time, 0.8) < 0.4

	# Traction lamp: what the tires are on; flashes when grip is poor.
	var s := rover.surface
	if s:
		_surface.text = "● " + s.display_name.to_upper()
		var lamp := s.lamp_color
		var flash := s.grip < 0.5
		# Tires breaking loose: say which way, and flash whatever the surface.
		if rover.locked_wheels > 0:
			_surface.text += "  WHEELS LOCKED"
			flash = true
		elif rover.spinning_wheels > 0:
			_surface.text += "  WHEELSPIN"
			flash = true
		if flash and fmod(_blink_time, 0.6) < 0.3:
			lamp = lamp.darkened(0.5)
		_surface.add_theme_color_override(&"font_color", lamp)

	if _goal and is_instance_valid(_goal):
		var to_goal := _goal.global_position - rover.global_position
		to_goal.y = 0.0
		var dist := to_goal.length()
		var fwd := rover.global_basis.z
		fwd.y = 0.0
		var angle := rad_to_deg(fwd.signed_angle_to(to_goal, Vector3.UP)) if dist > 1.0 else 0.0
		var where := "ahead"
		if absf(angle) > 135.0:
			where = "behind"
		elif angle > 30.0:
			where = "to the left"
		elif angle < -30.0:
			where = "to the right"
		_goal_label.text = "%s %.2f km %s" % [_goal.label, dist / 1000.0, where]
		# Warn on the range readout when the tank will not reach the goal at this economy.
		var short := range_m < dist
		_range.add_theme_color_override(&"font_color", SHORT if short else AMBER)
		_goal_label.add_theme_color_override(&"font_color", SHORT if short else LAVENDER)


func _update_prompt(delta: float) -> void:
	if not _prompt.visible:
		return
	_prompt_left -= delta
	if _prompt_left <= 0.0:
		_prompt.hide()
	elif _prompt_left < 0.5:
		_prompt.modulate.a = _prompt_left / 0.5


func _on_fuel_changed(litres: float, capacity: float) -> void:
	_gauge.fraction = litres / capacity if capacity > 0.0 else 0.0
	_litres.text = "%.1f / %d L" % [litres, roundi(capacity)]


func _on_wheel_changed() -> void:
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels == null or not wheels.has_wheel():
		_wheel.hide()
		return
	_wheel.show()
	var ffb := "force feedback on" if wheels.has_force_feedback() else "no force feedback"
	if wheels.profile.calibrated:
		_wheel.text = "%s · %s · F1 wheel setup" % [wheels.device_name, ffb]
		_wheel.modulate = Color(1, 1, 1, 0.6)
	else:
		_wheel.text = "%s found · %s · press F1 to set it up" % [wheels.device_name, ffb]
		_wheel.modulate = Color.WHITE
