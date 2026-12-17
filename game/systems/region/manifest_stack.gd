class_name ManifestStack
extends Node3D
## Crates left outside a shelter for delivery (TowerClues): two of them are stencilled
## with a tower's mark each, one always the true tower's. Built as a child of the shelter,
## beside its door, with the stencils facing the forecourt.

const PAINT := Color(0.88, 0.85, 0.78)
const CRATE := 3.0

## Tower marks (TowerMarks symbols) to paint, one a crate.
var marks: Array[int] = []


func _ready() -> void:
	add_to_group(&"manifest_stack")
	var mesh := PropLibrary.mesh("ClueCrate", {bend = false})
	var body := StaticBody3D.new()
	body.name = "Crates"
	add_child(body)
	# Front row: the marked crates side by side; a plain one behind and one on top.
	var spots: Array[Vector3] = [Vector3(-1.65, 0.0, 0.0), Vector3(1.65, 0.0, 0.0),
		Vector3(0.0, 0.0, -3.2), Vector3(-1.5, CRATE, -0.1)]
	for i in spots.size():
		var view := MeshInstance3D.new()
		view.mesh = mesh
		view.position = spots[i]
		view.rotation.y = [0.0, 0.03, -0.05, 0.08][i]
		add_child(view)
		var shape := BoxShape3D.new()
		shape.size = Vector3.ONE * CRATE
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = spots[i] + Vector3.UP * CRATE * 0.5
		col.rotation.y = view.rotation.y
		body.add_child(col)
		if i < marks.size() and i < 2:
			var plate := TowerMarks.plate(marks[i], CRATE * 0.7, PAINT)
			plate.name = "Mark%d" % i
			plate.position = Vector3(0.0, CRATE * 0.5, CRATE * 0.5 + 0.02)
			view.add_child(plate)
