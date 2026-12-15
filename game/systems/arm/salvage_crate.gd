class_name SalvageCrate
extends StaticBody3D
## A crate the robot arm can empty: fuel, food, repair kits or a spare part. Lit while it
## still holds something. RobotArm finds crates in the "salvage" group.

signal emptied

enum Kind { FUEL, RATIONS, REPAIR_KITS, PART }
const COLORS := [Color("f4a259"), Color("9be08a"), Color("7fd8f0"), Color("b98cff")]

@export var kind := Kind.FUEL
## Litres for fuel, a count for rations and kits. Ignored for a part.
@export var amount := 1.0
@export var part: PartDef

var _light: OmniLight3D
var _lamp: MeshInstance3D


func _ready() -> void:
	add_to_group(&"salvage")
	_build()


func is_empty() -> bool:
	return part == null if kind == Kind.PART else amount <= 0.0


## What's inside, for the arm's menu ("Fuel 15 L").
func describe() -> String:
	match kind:
		Kind.FUEL: return "fuel %.0f L" % amount
		Kind.RATIONS: return "%d ration%s" % [int(amount), "" if int(amount) == 1 else "s"]
		Kind.REPAIR_KITS: return "%d repair kit%s" % [int(amount), "" if int(amount) == 1 else "s"]
	return part.display_name if part else "nothing"


## Move the contents into the rover. Returns what happened, for a cabin prompt.
func take_into(rover: Rover) -> String:
	if is_empty():
		return "The crate is empty."
	var text := ""
	match kind:
		Kind.FUEL:
			var fuel := rover.get_node("FuelTank") as FuelTank
			var added := fuel.refuel(amount)
			if added <= 0.0:
				return "The tank is already full."
			amount -= added
			text = "Took %.1f L of fuel%s." % [added, "" if amount <= 0.05 else " (%.0f L left in the crate)" % amount]
			if amount <= 0.05:
				amount = 0.0
		Kind.RATIONS:
			(rover.get_node("Cargo") as Cargo).add_rations(int(amount))
			text = "Loaded %s." % describe()
			amount = 0.0
		Kind.REPAIR_KITS:
			(rover.get_node("Cargo") as Cargo).add_repair_kits(int(amount))
			text = "Loaded %s." % describe()
			amount = 0.0
		Kind.PART:
			(rover.get_node("Cargo") as Cargo).add_part(part)
			text = "Loaded a spare part: %s. Fit it at a shelter." % part.display_name
			part = null
	if is_empty():
		_light.visible = false
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color("2b2330")
		_lamp.material_override = dark
		emptied.emit()
	return text


func _build() -> void:
	var size := Vector3(2.4, 1.4, 3.6) if kind != Kind.PART else Vector3(2.0, 1.2, 2.0)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = size.y / 2.0
	add_child(col)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("4a3f57")
	mat.roughness = 0.7
	mat.metallic = 0.3
	var box := BoxMesh.new()
	box.size = size
	box.material = mat
	var view := MeshInstance3D.new()
	view.mesh = box
	view.position.y = size.y / 2.0
	add_child(view)
	# A coloured lamp strip on top says what kind of crate it is.
	var c: Color = COLORS[kind]
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = c
	lamp_mat.emission_enabled = true
	lamp_mat.emission = c
	lamp_mat.emission_energy_multiplier = 3.0
	var strip := BoxMesh.new()
	strip.size = Vector3(size.x * 0.8, 0.12, 0.3)
	strip.material = lamp_mat
	_lamp = MeshInstance3D.new()
	_lamp.mesh = strip
	_lamp.position.y = size.y + 0.06
	add_child(_lamp)
	_light = OmniLight3D.new()
	_light.light_color = c
	_light.light_energy = 1.5
	_light.omni_range = 9.0
	_light.position.y = size.y + 1.0
	add_child(_light)
