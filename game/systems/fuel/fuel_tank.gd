class_name FuelTank
extends Node
## Burns fuel from the parent Rover's throttle and speed, scaled by the ground under it
## and the cargo it carries, and estimates range from recent economy.
## Fuel numbers live in a FuelTuning resource (game/data/fuel.tres).

signal changed(litres: float, capacity: float)
signal ran_low
signal emptied

@export var tuning: FuelTuning

var litres := 0.0
## Litres burned per second right now.
var burn_lps := 0.0
## Recent economy, smoothed over distance driven.
var metres_per_litre := 0.0
## Multiplies driving burn (not idle). Fitted parts and engine damage set it; 1 = as tuned.
var burn_scale := 1.0

var _rover: Rover
var _was_low := false
var _sample_distance := 0.0
var _sample_fuel := 0.0

## Distance and fuel batched into one economy sample before the estimate updates.
const SAMPLE_METRES := 25.0


func _ready() -> void:
	if tuning == null:
		tuning = FuelTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "FuelTank must be a child of a Rover")
	reset()


func reset() -> void:
	litres = minf(tuning.start_l, tuning.capacity_l)
	metres_per_litre = tuning.nominal_m_per_l
	_sample_distance = 0.0
	_sample_fuel = 0.0
	_was_low = is_low()
	_rover.engine_running = litres > 0.0
	changed.emit(litres, tuning.capacity_l)


func fraction() -> float:
	return litres / tuning.capacity_l if tuning.capacity_l > 0.0 else 0.0


func is_low() -> bool:
	return fraction() <= tuning.low_fraction


## Estimated metres left at the recent rate of economy.
func range_m() -> float:
	return litres * metres_per_litre


## Set the tank to an amount outright (a level that starts part-full).
func set_level(amount_l: float) -> void:
	litres = clampf(amount_l, 0.0, tuning.capacity_l)
	_was_low = is_low()
	_rover.engine_running = litres > 0.0
	changed.emit(litres, tuning.capacity_l)


## Add fuel (pickups, shelters). Returns the litres that fit.
func refuel(amount_l: float) -> float:
	var added := clampf(amount_l, 0.0, tuning.capacity_l - litres)
	litres += added
	if litres > 0.0:
		_rover.engine_running = true
	_was_low = is_low()
	changed.emit(litres, tuning.capacity_l)
	return added


## Spend fuel on something other than driving (drone, arm recovery). Returns litres spent.
func spend(amount_l: float) -> float:
	var spent := clampf(amount_l, 0.0, litres)
	_consume(spent)
	return spent


## How much harder than on the tuned ground the engine works right now: surface times load.
func driving_burn_factor() -> float:
	var load_factor := 1.0 + tuning.load_burn_per_tonne * _rover.cargo_kg / 1000.0
	return _rover.surface_fuel_factor * load_factor * burn_scale


func _physics_process(delta: float) -> void:
	if litres <= 0.0 or not _rover.engine_running:
		burn_lps = 0.0
		return
	var speed := absf(_rover.forward_speed)
	burn_lps = tuning.idle_burn_lps + driving_burn_factor() * (
		tuning.throttle_burn_lps * _rover.throttle + tuning.speed_burn_lps * speed)
	var used := minf(burn_lps * delta, litres)
	_update_economy(speed * delta, used)
	_consume(used)


func _consume(amount_l: float) -> void:
	if amount_l <= 0.0:
		return
	litres = maxf(litres - amount_l, 0.0)
	changed.emit(litres, tuning.capacity_l)
	if not _was_low and is_low():
		_was_low = true
		ran_low.emit()
	if litres <= 0.0:
		_rover.engine_running = false
		emptied.emit()


func _update_economy(distance_m: float, fuel_l: float) -> void:
	_sample_distance += distance_m
	_sample_fuel += fuel_l
	if _sample_distance < SAMPLE_METRES:
		return
	var sample := _sample_distance / maxf(_sample_fuel, 0.0001)
	metres_per_litre = lerpf(metres_per_litre, sample, tuning.estimate_smoothing)
	_sample_distance = 0.0
	_sample_fuel = 0.0
