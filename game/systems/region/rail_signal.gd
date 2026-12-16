class_name RailSignal
extends Node3D
## A level-crossing signal beside a container yard's rail where it crosses a road: a post
## with a crossbuck and two amber lamps that flash in turn while the bay's gantry robot
## is within `WARN_M` of the crossing (steady dark otherwise). Solid post. Grey box; uses
## the region prop shader so it bends with the planet like the rest of the chunk.

const WARN_M := 160.0
const HEIGHT := 6.0
const AMBER := Color(1.0, 0.55, 0.15)

## From ContainerYard.layout(): {pos, face, u, robot}.
var data: Dictionary
## The bay's robot, if it has one.
var robot: YardRobot

static var _mats := {}

var _lamps: Array[MeshInstance3D] = []
var _clock := 0.0


func _ready() -> void:
	position = data.pos
	var face: Vector3 = data.face
	if face.length_squared() > 0.0:
		basis = Basis.looking_at(face, Vector3.UP)
	_part("post", Vector3(0.35, HEIGHT, 0.35), Vector3(0.0, HEIGHT * 0.5, 0.0), 0.0)
	_part("post", Vector3(0.9, 0.4, 0.9), Vector3(0.0, 0.2, 0.0), 0.0)
	# Crossbuck: two white boards in an X near the top.
	for d: float in [-1.0, 1.0]:
		_part("board", Vector3(3.2, 0.45, 0.08), Vector3(0.0, HEIGHT - 0.6, -0.25), d * PI * 0.25)
	# Lamp bar with a lamp each end, below the crossbuck.
	_part("post", Vector3(2.6, 0.22, 0.22), Vector3(0.0, HEIGHT - 2.1, -0.2), 0.0)
	for side: float in [-1.0, 1.0]:
		_part("post", Vector3(0.7, 0.7, 0.5), Vector3(side * 1.1, HEIGHT - 2.1, -0.2), 0.0)
		_lamps.append(_part("lamp", Vector3(0.55, 0.55, 0.56), Vector3(side * 1.1, HEIGHT - 2.1, -0.2), 0.0))
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5, HEIGHT, 0.5)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, HEIGHT * 0.5, 0.0)
	body.add_child(col)
	add_child(body)
	_update()


func _process(delta: float) -> void:
	_clock += delta
	_update()


## True while the bay's robot is close enough for the lamps to flash.
func warning() -> bool:
	return robot != null and is_instance_valid(robot) and absf(robot.current_u() - float(data.u)) < WARN_M


func _update() -> void:
	var on := warning()
	var first := fmod(_clock, 1.0) < 0.5
	_lamps[0].visible = on and first
	_lamps[1].visible = on and not first


func _part(look: String, size: Vector3, at: Vector3, roll: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = unit_box(look)
	m.transform = Transform3D(Basis(Vector3.BACK, roll).scaled(size), at)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


## Shared unit boxes for the signals and the crossing panels.
static func unit_box(look: String) -> BoxMesh:
	if _mats.has(look):
		return _mats[look]
	var looks := {
		"post": [Color(0.22, 0.21, 0.24), Color.BLACK, 0.0, 0.6],
		"board": [Color(0.92, 0.9, 0.86), Color.BLACK, 0.0, 0.5],
		"lamp": [AMBER, AMBER, 8.0, 0.4],
		"panel": [Color(0.46, 0.45, 0.44), Color.BLACK, 0.0, 0.85],
	}
	var d: Array = looks[look]
	var mat := ShaderMaterial.new()
	mat.shader = PropMaterials.SHADER
	mat.set_shader_parameter(&"albedo", d[0])
	mat.set_shader_parameter(&"emission", d[1])
	mat.set_shader_parameter(&"emission_energy", d[2])
	mat.set_shader_parameter(&"roughness", d[3])
	var box := BoxMesh.new()
	box.material = mat
	_mats[look] = box
	return box
