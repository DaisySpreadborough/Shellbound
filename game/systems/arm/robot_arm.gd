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
var _base: Node3D  # turns about Y
var _shoulder: Node3D  # these three pitch about X
var _elbow: Node3D
var _wrist: Node3D
var _claws: Array[Node3D] = []
var _claw_open := 0.0
var _target := Vector3.ZERO  # world point the arm reaches for

const MODEL := preload("res://art/rover/arm.glb")
## Where the turret sits on the airlock roof, and the arm's joints from there. These match
## art/blender/rover_body.py (SHOULDER, UPPER_LEN, FORE_LEN, FORE_SIDE).
const MOUNT := Vector3(0.0, 2.065, -1.72)
const SHOULDER := Vector3(0.0, 0.36, 0.0)
const UPPER_LEN := 1.35
const FORE_LEN := 1.2
const FORE_SIDE := 0.17
const WRIST_TO_CLAW := Vector3(0.06, 0.0, 0.16)
## The claw's reach past the wrist, counted as part of the forearm for reaching.
const CLAW_REACH := 0.35
## Folded away: upper arm forward along the roof, forearm folded flat back beside it.
const STOWED_ELBOW := -PI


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
						return "NO REPAIR KITS\nFind kits in salvage crates."
					var gained := _condition.repair(part, tuning.kit_repair)
					return "REPAIR COMPLETE · %s %d%%\nRestored %d%% with a repair kit." % [RoverCondition.PART_NAMES[part].to_upper(), roundi(_condition.health(part) * 100.0), roundi(gained * 100.0)],
			})
	var fuel_why := ""
	if _fuel and _fuel.litres < tuning.recover_fuel_l:
		fuel_why = "needs %.0f L of fuel" % tuning.recover_fuel_l
	list.append({
		label = "Winch upright / free (uses %.0f L)" % tuning.recover_fuel_l,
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
	return "VEHICLE RECOVERED\nThe robot arm winch used %.0f L of fuel." % tuning.recover_fuel_l


func _reach_to(crate: Node3D) -> float:
	var d := crate.global_position - _rover.global_position
	d.y = 0.0
	return d.length()


## A jointed arm on the airlock roof: it unfolds toward its target while working, the
## claw opening and closing, and folds flat along the cab roof after.
func _build_rig() -> void:
	position = MOUNT
	var model: Node3D = MODEL.instantiate()
	RoverMaterials.dress(model)
	_base = Node3D.new()
	_base.name = "Base"
	add_child(_base)
	_shoulder = _joint(_base, "Shoulder", SHOULDER)
	_elbow = _joint(_shoulder, "Elbow", Vector3(0, 0, UPPER_LEN))
	_wrist = _joint(_elbow, "Wrist", Vector3(FORE_SIDE, 0, FORE_LEN))
	_claws = [_joint(_wrist, "ClawLeft", WRIST_TO_CLAW), _joint(_wrist, "ClawRight", WRIST_TO_CLAW * Vector3(-1, 1, 1))]
	# Each model part has its origin on its own pivot.
	for spec in [["ArmTurret", self], ["ArmBase", _base], ["ArmUpper", _shoulder], ["ArmFore", _elbow],
			["ArmWrist", _wrist], ["ClawLeft", _claws[0]], ["ClawRight", _claws[1]]]:
		var mi := model.find_child(spec[0], true, false) as Node3D
		if mi:
			mi.get_parent().remove_child(mi)
			mi.transform = Transform3D.IDENTITY
			spec[1].add_child(mi)
	model.free()
	_elbow.rotation.x = STOWED_ELBOW


func _joint(parent: Node3D, joint_name: String, at: Vector3) -> Node3D:
	var j := Node3D.new()
	j.name = joint_name
	j.position = at
	parent.add_child(j)
	return j


## Shoulder and elbow pitch (positive tips down) that put the claw on a point given as
## distance forward of and height above the shoulder. Two-bone IK, elbow up.
static func reach_angles(forward: float, up: float) -> Vector2:
	var l1 := UPPER_LEN
	var l2 := FORE_LEN + CLAW_REACH
	var d := clampf(Vector2(forward, up).length(), 0.4, l1 + l2 - 0.02)
	var aim := atan2(-up, forward)
	var b := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
	var c := acos(clampf((l1 * l1 + l2 * l2 - d * d) / (2.0 * l1 * l2), -1.0, 1.0))
	return Vector2(aim - b, PI - c)


func _animate(delta: float) -> void:
	var yaw := 0.0
	var shoulder := 0.0
	var elbow := STOWED_ELBOW
	var wrist := 0.0
	var claw := 0.0
	if busy:
		var local := to_local(_target)
		yaw = atan2(local.x, local.z)
		var forward := Vector2(local.x, local.z).length()
		var angles := reach_angles(forward, local.y - SHOULDER.y)
		# A little working wobble, and the claw working open and shut.
		shoulder = angles.x + sin(_elapsed * 6.0) * 0.03
		elbow = angles.y
		wrist = sin(_elapsed * 4.0) * 0.15
		claw = 0.35 + 0.25 * sin(_elapsed * 5.0)
	var t := 1.0 - exp(-3.0 * delta)
	_base.rotation.y = lerp_angle(_base.rotation.y, yaw, t)
	_shoulder.rotation.x = lerpf(_shoulder.rotation.x, shoulder, t)
	_elbow.rotation.x = lerpf(_elbow.rotation.x, elbow, t)
	_wrist.rotation.x = lerpf(_wrist.rotation.x, wrist, t)
	_claw_open = lerpf(_claw_open, claw, t)
	_claws[0].rotation.y = _claw_open
	_claws[1].rotation.y = -_claw_open


## Where the claw is now, in world space.
func claw_position() -> Vector3:
	return _wrist.global_transform * (WRIST_TO_CLAW + Vector3(-0.06, 0, 0.15))
