class_name RoverBody
extends Node3D
## The rover's outside: the Blender body in art/rover/body.glb (built by
## art/blender/rover_body.py) with the airlock module behind the cab, and the modelled
## wheels (art/rover/tire.glb, already on each VehicleWheel3D as its "Mesh"). The
## airlock's outer door swings open while the driver is out at a shelter.
##
## Visual only, under Rover/Body so it leans with the body. The hull's collision box
## and the wheels' physics are untouched.

const GLASS_GRIME := preload("res://art/rover/textures/glass_grime.png")
const WHEELS: Array[NodePath] = [^"WheelFrontLeft", ^"WheelFrontRight", ^"WheelRearLeft", ^"WheelRearRight"]

@export var model: PackedScene = preload("res://art/rover/body.glb")
## How far the airlock door swings open, and how long it takes.
@export_range(30.0, 170.0, 1.0, "suffix:°") var door_open_deg := 105.0
@export_range(0.2, 5.0, 0.1, "suffix:s") var door_seconds := 1.4

## 0 shut, 1 fully open.
var door_amount := 0.0
var airlock_open := false

var _root: Node3D
var _door: Node3D
var _door_rest: Transform3D


func _ready() -> void:
	# Shelters pause the game while the driver is out; the door still has to move.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = model.instantiate()
	_root.name = "Model"
	add_child(_root)
	RoverMaterials.dress(_root)
	var porthole := _root.find_child("AirlockPorthole", true, false) as MeshInstance3D
	_door = _root.find_child("AirlockDoor", true, false) as Node3D
	if _door:
		_door_rest = _door.transform
		if porthole:
			# The porthole rides on the door.
			porthole.reparent(_door, true)
			RoverMaterials.glass(porthole, GLASS_GRIME).set_shader_parameter(&"dust", 0.8)
	var rover := get_parent().get_parent() as Node3D
	if rover:
		for p in WHEELS:
			var w := rover.get_node_or_null(p)
			if w and w.has_node(^"Mesh"):
				RoverMaterials.dress(w.get_node(^"Mesh"))


## Open or shut the airlock's outer door (GameFlow opens it at shelters).
func set_airlock_open(on: bool) -> void:
	airlock_open = on


func _process(delta: float) -> void:
	if _door == null:
		return
	var target := 1.0 if airlock_open else 0.0
	if is_equal_approx(door_amount, target):
		return
	door_amount = move_toward(door_amount, target, delta / door_seconds)
	var eased := door_amount * door_amount * (3.0 - 2.0 * door_amount)
	# Hinged on the driver's side, it swings outward, away from the rover.
	_door.transform = _door_rest * Transform3D(Basis(Vector3.UP, -deg_to_rad(door_open_deg) * eased), Vector3.ZERO)
