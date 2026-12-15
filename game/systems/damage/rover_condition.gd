class_name RoverCondition
extends Node
## Health of the parent Rover's tires, chassis and engine, from 1 (new) to 0 (wrecked).
## Tires wear with distance (more on rough ground, more when spinning or locked); the chassis
## wears on broken ground and takes knocks; a head-on knock also hurts the engine.
##
## Also the one place that applies the rover's upkeep to the driving: it sets the Rover's
## grip_modifier and power_scale and the FuelTank's burn_scale from the fitted parts (Loadout)
## and from wear. A healthy rover on stock parts drives exactly as tuned.

signal changed
## A knock or wear crossed into a worse band (or a knock took a visible chunk off).
signal damaged(part: Part, health: float)

enum Part { TIRES, CHASSIS, ENGINE }
const PART_NAMES := ["Tires", "Chassis", "Engine"]

@export var tuning: ConditionTuning
## Turn off to stop wear and knocks (the test track, for tuning handling in peace).
@export var enabled := true

var tires := 1.0
var chassis := 1.0
var engine := 1.0

var _rover: Rover
var _fuel: FuelTank
var _loadout: Loadout
var _prev_velocity := Vector3.ZERO
var _prev_position := Vector3.ZERO
var _settle := 30  # physics steps to ignore after start or a teleport


func _ready() -> void:
	if tuning == null:
		tuning = ConditionTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "RoverCondition must be a child of a Rover")
	_fuel = _rover.get_node_or_null(^"FuelTank") as FuelTank
	_loadout = _rover.get_node_or_null(^"Loadout") as Loadout
	if _loadout:
		_loadout.changed.connect(apply_to_rover)
	apply_to_rover()


func health(part: Part) -> float:
	return [tires, chassis, engine][part]


func set_health(part: Part, value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	match part:
		Part.TIRES: tires = value
		Part.CHASSIS: chassis = value
		Part.ENGINE: engine = value
	apply_to_rover()
	changed.emit()


## Mend one part by an amount (robot arm with a repair kit). Returns the health gained.
func repair(part: Part, amount: float) -> float:
	var before := health(part)
	set_health(part, before + amount)
	return health(part) - before


## Back to new (a shelter workshop).
func repair_all() -> void:
	tires = 1.0
	chassis = 1.0
	engine = 1.0
	apply_to_rover()
	changed.emit()


## The most worn part.
func worst_part() -> Part:
	var worst := Part.TIRES
	for p in Part.values():
		if health(p) < health(worst):
			worst = p
	return worst


## True when a part is worn enough to change how the rover drives.
func is_hurting(part: Part) -> bool:
	match part:
		Part.TIRES: return tires < tuning.tires_worn_below
		Part.CHASSIS: return chassis < tuning.chassis_leaks_below
	return engine < tuning.engine_weak_below


## Grip left in the tires: 1 until they are worn past tires_worn_below, then down to bald_grip.
func tire_grip_factor() -> float:
	return lerpf(tuning.bald_grip, 1.0, _band(tires, tuning.tires_worn_below))


func engine_power_factor() -> float:
	return lerpf(tuning.wrecked_power, 1.0, _band(engine, tuning.engine_weak_below))


func engine_burn_factor() -> float:
	return lerpf(tuning.wrecked_burn, 1.0, _band(engine, tuning.engine_weak_below))


## Fuel lost through a cracked tank, litres per second.
func leak_lps() -> float:
	return lerpf(tuning.leak_lps_at_zero, 0.0, _band(chassis, tuning.chassis_leaks_below))


## Push parts and wear into the rover and fuel tank. Called whenever either changes.
func apply_to_rover() -> void:
	var grip_factor := tire_grip_factor()
	var loadout := _loadout
	if loadout or grip_factor < 1.0:
		_rover.grip_modifier = func(s: SurfaceType) -> float:
			return (loadout.grip_on(s) if loadout else 1.0) * grip_factor
	else:
		_rover.grip_modifier = Callable()
	_rover.power_scale = engine_power_factor()
	if _fuel:
		_fuel.burn_scale = engine_burn_factor() * (_loadout.product(&"fuel_scale") if _loadout else 1.0)


## Forget the last velocity, so a teleport (spawn jump, righting) isn't read as a crash.
func settle() -> void:
	_settle = 10


func _physics_process(delta: float) -> void:
	var v := _rover.linear_velocity
	var pos := _rover.global_position
	var jumped := pos.distance_to(_prev_position + _prev_velocity * delta) > 1.0
	if _settle > 0 or jumped:
		_settle = maxi(_settle - 1, 0)
	elif enabled:
		_check_impact(v - _prev_velocity)
		_wear(delta)
	_prev_velocity = v
	_prev_position = pos
	if enabled and _fuel and chassis < tuning.chassis_leaks_below and _fuel.litres > 0.0:
		_fuel.spend(leak_lps() * delta)


func _check_impact(dv: Vector3) -> void:
	var knock := dv.length()
	if knock < tuning.impact_threshold_mps:
		return
	var scale := _loadout.product(&"damage_scale") if _loadout else 1.0
	var hit := (knock - tuning.impact_threshold_mps) * tuning.impact_damage_per_mps * scale
	# A knock that pushes the rover backwards came from the front, where the engine is.
	var local := _rover.global_basis.inverse() * dv
	var head_on := clampf(-local.z / knock, 0.0, 1.0)
	_hurt(Part.CHASSIS, hit)
	if head_on > 0.5:
		_hurt(Part.ENGINE, hit * tuning.engine_impact_share * head_on)


func _wear(delta: float) -> void:
	if _rover.grounded_wheels == 0:
		return
	var s := _rover.surface
	var km := absf(_rover.forward_speed) * delta / 1000.0
	var tire_scale := 1.0
	var chassis_scale := 1.0
	if _loadout:
		tire_scale = _loadout.product(&"tire_wear_scale")
		chassis_scale = _loadout.product(&"chassis_wear_scale")
		var t := _loadout.part_in(PartDef.Slot.TIRES)
		if t and s and s.kind == SurfaceType.Kind.PAVED:
			tire_scale *= t.paved_wear_scale
	var tire_loss := km * tuning.tire_wear_per_km * (s.tire_wear if s else 1.0) * tire_scale
	tire_loss += (_rover.spinning_wheels + _rover.locked_wheels) * tuning.slip_wear_per_s * delta * tire_scale
	var chassis_loss := km * tuning.chassis_wear_per_km * (s.chassis_wear if s else 0.0) * chassis_scale
	if tire_loss > 0.0:
		_hurt(Part.TIRES, tire_loss)
	if chassis_loss > 0.0:
		_hurt(Part.CHASSIS, chassis_loss)


func _hurt(part: Part, amount: float) -> void:
	var before := health(part)
	var after := maxf(before - amount, 0.0)
	if after == before:
		return
	match part:
		Part.TIRES: tires = after
		Part.CHASSIS: chassis = after
		Part.ENGINE: engine = after
	apply_to_rover()
	# Say so each time a part drops past 75%, 50% and 25%, or on a big knock.
	if ceili(before * 4.0) != ceili(after * 4.0) or amount >= 0.05:
		damaged.emit(part, after)
	changed.emit()


## 1 at or above `below`, falling to 0 at zero health.
static func _band(h: float, below: float) -> float:
	return clampf(h / below, 0.0, 1.0) if below > 0.0 else 1.0
