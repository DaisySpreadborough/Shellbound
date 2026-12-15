class_name RobotArm
extends Node3D
## The rover's robot arm, worked from the cabin through the airlock. Point-and-select:
## the ArmPanel lists what the arm can do here and now, and the player picks one.
##   Salvage: empty a SalvageCrate within reach into the tank or the cargo hold.
##   Repair: spend a repair kit to mend the tires, chassis or engine (slower when hungry).
##   Recover: lever a stuck rover free, or winch a rolled one back onto its wheels, for fuel.
## The rover parks while the arm works. Every action needs the rover (nearly) stopped.

signal action_started(label: String, seconds: float)
signal action_finished(message: String)

@export var tuning: ArmTuning

var busy := false
## 0..1 through the current action.
var progress := 0.0

var _rover: Rover
var _fuel: FuelTank
var _cargo: Cargo
var _condition: RoverCondition
var _action := {}
var _elapsed := 0.0
var _seconds := 1.0
var _base: Node3D
var _boom: Node3D
var _target := Vector3.ZERO  # world point the arm reaches for

## The base's turn when the arm is folded away: boom pointing to the rear.
const STOWED_YAW := PI


func _ready() -> void:
	if tuning == null:
		tuning = ArmTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "RobotArm must be a child of a Rover")
	_fuel = _rover.get_node_or_null(^"FuelTank")
	_cargo = _rover.get_node_or_null(^"Cargo")
	_condition = _rover.get_node_or_null(^"RoverCondition")
	_build_rig()


## True when the rover is slow enough for the arm.
func is_stopped() -> bool:
	return _rover.linear_velocity.length() < tuning.max_speed_mps


## Crates within reach that still hold something, nearest first.
func nearby_crates() -> Array[SalvageCrate]:
	var out: Array[SalvageCrate] = []
	for node in get_tree().get_nodes_in_group(&"salvage"):
		var crate := node as SalvageCrate
		if crate and not crate.is_empty() and _reach_to(crate) <= tuning.reach_m:
			out.append(crate)
	out.sort_custom(func(a, b): return _reach_to(a) < _reach_to(b))
	return out


## What the arm can do right now. Each entry: label, enabled, why (when not), seconds,
## and run (a Callable returning the message to show when done).
func actions() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var stopped := is_stopped()
	var stop_why := "" if stopped else "stop the rover first"
	for crate in nearby_crates():
		list.append({
			label = "Salvage: %s" % crate.describe(),
			enabled = stopped, why = stop_why,
			seconds = tuning.salvage_seconds,
			target = crate.global_position + Vector3.UP,
			run = func() -> String: return crate.take_into(_rover),
		})
	if _condition:
		var hungry := _cargo != null and not _cargo.fed
		var secs := tuning.repair_seconds * (tuning.hungry_time_scale if hungry else 1.0)
		var kits := _cargo.repair_kits if _cargo else 0
		for part in RoverCondition.Part.values():
			var h := _condition.health(part)
			if h >= 0.995:
				continue
			var why := stop_why
			if kits <= 0:
				why = "no repair kits"
			list.append({
				label = "Repair %s (%d%%) with a kit%s" % [RoverCondition.PART_NAMES[part].to_lower(), roundi(h * 100.0), ", slow: hungry" if hungry else ""],
				enabled = why.is_empty(), why = why,
				seconds = secs,
				target = _rover.to_global(Vector3(-1.3, 0.6, 1.5 if part == RoverCondition.Part.ENGINE else 0.0)),
				run = func() -> String:
					if not _cargo.use_repair_kit():
						return "No repair kits left."
					var gained := _condition.repair(part, tuning.kit_repair)
					return "%s repaired to %d%% (+%d%%)." % [RoverCondition.PART_NAMES[part], roundi(_condition.health(part) * 100.0), roundi(gained * 100.0)],
			})
	var fuel_why := ""
	if _fuel and _fuel.litres < tuning.recover_fuel_l:
		fuel_why = "needs %.0f L of fuel" % tuning.recover_fuel_l
	list.append({
		label = "Winch free / right the rover (costs %.0f L)" % tuning.recover_fuel_l,
		enabled = fuel_why.is_empty() and _rover.linear_velocity.length() < 2.0,
		why = fuel_why if not fuel_why.is_empty() else ("" if _rover.linear_velocity.length() < 2.0 else "stop the rover first"),
		seconds = tuning.recover_seconds,
		target = _rover.to_global(Vector3(0.0, -0.5, -4.0)),
		run = _recover,
	})
	return list


## Start an action from actions(). False if it can't run now.
func start(action: Dictionary) -> bool:
	if busy or not action.get("enabled", false):
		return false
	busy = true
	_action = action
	_elapsed = 0.0
	_seconds = action.seconds
	_target = action.get("target", _rover.global_position)
	progress = 0.0
	_rover.parked = true
	action_started.emit(action.label, _seconds)
	return true


## The recovery action, ready to start (GameFlow uses it for T / Y on routes).
func recover_action() -> Dictionary:
	for a in actions():
		if a.run == _recover:
			return a
	return {}


func cancel() -> void:
	if not busy:
		return
	busy = false
	_rover.parked = false
	_action = {}


func _physics_process(delta: float) -> void:
	_animate(delta)
	if not busy:
		return
	_elapsed += delta
	progress = clampf(_elapsed / _seconds, 0.0, 1.0)
	if _elapsed < _seconds:
		return
	var run: Callable = _action.run
	busy = false
	_action = {}
	_rover.parked = false
	action_finished.emit(run.call())


func _recover() -> String:
	if _fuel:
		_fuel.spend(tuning.recover_fuel_l)
	_rover.right_itself()
	if _condition:
		_condition.settle()
	return "The arm levered the rover free (%.0f L of fuel)." % tuning.recover_fuel_l


func _reach_to(crate: Node3D) -> float:
	var d := crate.global_position - _rover.global_position
	d.y = 0.0
	return d.length()


## A two-piece arm on the roof: it swings toward its target while working and folds back after.
func _build_rig() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("d8d2e0")
	metal.metallic = 0.6
	metal.roughness = 0.35
	var joint_mat := StandardMaterial3D.new()
	joint_mat.albedo_color = Color("f4a259")
	joint_mat.emission_enabled = true
	joint_mat.emission = Color("f4a259")
	joint_mat.emission_energy_multiplier = 0.6
	# On the cab roof, above the driver's head: it stows folded back along the roof so
	# nothing hangs over the windscreen.
	position = Vector3(-0.55, 2.2, 0.35)
	_base = Node3D.new()
	add_child(_base)
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.22
	base_mesh.bottom_radius = 0.28
	base_mesh.height = 0.2
	base_mesh.material = joint_mat
	var bv := MeshInstance3D.new()
	bv.mesh = base_mesh
	_base.add_child(bv)
	_boom = Node3D.new()
	_boom.position.y = 0.12
	_base.add_child(_boom)
	var boom_mesh := BoxMesh.new()
	boom_mesh.size = Vector3(0.14, 0.14, 2.6)
	boom_mesh.material = metal
	var boom_view := MeshInstance3D.new()
	boom_view.mesh = boom_mesh
	boom_view.position.z = 1.3
	_boom.add_child(boom_view)
	var claw := BoxMesh.new()
	claw.size = Vector3(0.3, 0.3, 0.3)
	claw.material = joint_mat
	var cv := MeshInstance3D.new()
	cv.mesh = claw
	cv.position.z = 2.6
	_boom.add_child(cv)
	# Folded: lying along the roof, pointing back.
	_base.rotation.y = STOWED_YAW
	_boom.rotation.x = 0.0


func _animate(delta: float) -> void:
	var yaw := STOWED_YAW
	var pitch := 0.0
	if busy:
		var local := to_local(_target)
		yaw = atan2(local.x, local.z)
		var flat := Vector2(local.x, local.z).length()
		# Reach down toward the target, with a little working wobble.
		pitch = clampf(atan2(-local.y, flat), -0.3, 1.2) + sin(_elapsed * 6.0) * 0.05
	var t := 1.0 - exp(-4.0 * delta)
	_base.rotation.y = lerp_angle(_base.rotation.y, yaw, t)
	_boom.rotation.x = lerpf(_boom.rotation.x, pitch, t)
