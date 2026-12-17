class_name ConvoyWreck
extends Node3D
## One abandoned truck of a convoy on a road verge (TowerClues). It faces the way it was
## driving when it stopped, which is along its road toward the true tower. Solid, so it
## can be bumped into, and sinks for the planet's curve as a whole node (RegionWorld).

## The plan's truck record: {pos, dir, road, burnt, height, tint}.
var record: Dictionary


func _ready() -> void:
	add_to_group(&"convoy_wreck")
	var burnt: bool = record.get("burnt", false)
	var view := MeshInstance3D.new()
	view.name = "Truck"
	view.mesh = PropLibrary.mesh("ClueTruckBurnt" if burnt else "ClueTruck", {bend = false})
	add_child(view)
	var body := StaticBody3D.new()
	body.name = "Body"
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 3.6, 11.4)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, 2.3, -0.2)
	body.add_child(col)
	add_child(body)


## The way the truck faces, on the map (x east, y = world z).
func heading() -> Vector2:
	var f := global_transform.basis.z  # the truck's front is +Z
	return Vector2(f.x, f.z).normalized()
