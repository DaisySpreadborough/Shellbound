class_name Hud
extends CanvasLayer
## Cabin readouts (fuel gauge, range estimate, speed) and the game-over screen.

@export var rover: Rover

@onready var _gauge: FuelGauge = %FuelGauge
@onready var _litres: Label = %Litres
@onready var _range: Label = %Range
@onready var _speed: Label = %Speed
@onready var _game_over: Control = %GameOver
@onready var _game_over_detail: Label = %GameOverDetail
@onready var _wheel: Label = %WheelStatus

var _fuel: FuelTank
var _blink_time := 0.0


func _ready() -> void:
	_game_over.hide()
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


func show_game_over(detail: String) -> void:
	_game_over_detail.text = detail
	_game_over.show()


func hide_game_over() -> void:
	_game_over.hide()


func _process(delta: float) -> void:
	if rover == null:
		return
	_speed.text = "%d km/h" % roundi(absf(rover.forward_speed) * 3.6)
	_range.text = "range ~%.1f km" % (_fuel.range_m() / 1000.0)
	_blink_time += delta
	_gauge.warn_blink = _fuel.is_low() and fmod(_blink_time, 0.8) < 0.4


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
