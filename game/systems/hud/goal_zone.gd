@tool
class_name GoalZone
extends Area3D
## A place the rover has to reach: a lit beacon with a trigger around its base.
## GameFlow finds every GoalZone in the "goal" group and shows the win screen when
## the rover drives in. The test track's beacon stands in for the tower transponder.

signal reached(rover: Rover)

@export var title := "Beacon reached"
## Shown on the HUD's goal readout ("Beacon 1.4 km ahead").
@export var label := "Beacon"
@export_range(1.0, 50.0, 0.5, "suffix:m") var radius := 8.0:
	set(value):
		radius = value
		if is_node_ready():
			_build()
@export_range(2.0, 200.0, 1.0, "suffix:m") var beacon_height := 80.0:
	set(value):
		beacon_height = value
		if is_node_ready():
			_build()
@export var color := Color("7fd8f0")

## False once reached, until GameFlow re-arms it (keep driving after a win).
var armed := true

var _built: Array[Node] = []


func _ready() -> void:
	add_to_group(&"goal")
	monitorable = false
	_build()
	if not Engine.is_editor_hint():
		body_entered.connect(_on_body_entered)


## Flat distance from a point to the beacon, in metres.
func distance_from(point: Vector3) -> float:
	var d := global_position - point
	d.y = 0.0
	return d.length()


func _on_body_entered(body: Node3D) -> void:
	if armed and body is Rover:
		armed = false
		reached.emit(body)


func _build() -> void:
	for n in _built:
		n.queue_free()
	_built.clear()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 6.0
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 3.0
	_add(col)

	var glow := StandardMaterial3D.new()
	glow.albedo_color = color
	glow.emission_enabled = true
	glow.emission = color
	glow.emission_energy_multiplier = 2.0
	var pillar := CylinderMesh.new()
	pillar.top_radius = 0.8
	pillar.bottom_radius = 1.4
	pillar.height = beacon_height
	pillar.material = glow
	var pillar_view := MeshInstance3D.new()
	pillar_view.mesh = pillar
	pillar_view.position = Vector3(radius + 1.5, beacon_height / 2.0, 0.0)
	_add(pillar_view)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(color, 0.35)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ring := TorusMesh.new()
	ring.inner_radius = radius - 0.3
	ring.outer_radius = radius
	ring.material = ring_mat
	var ring_view := MeshInstance3D.new()
	ring_view.mesh = ring
	ring_view.position.y = 0.1
	_add(ring_view)

	var light := OmniLight3D.new()
	light.light_color = color
	light.omni_range = radius * 3.0
	light.light_energy = 2.0
	light.position = Vector3(radius + 1.5, beacon_height, 0.0)
	_add(light)


func _add(n: Node) -> void:
	add_child(n)
	_built.append(n)
