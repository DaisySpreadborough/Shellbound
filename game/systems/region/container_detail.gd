class_name ContainerDetail
extends MultiMeshInstance3D
## Draws the fully detailed Container model (corrugated walls, door bars, corner castings)
## over the containers nearest the camera. Every chunk always draws its boxes with the
## light ContainerFar model, which sits just inside the detailed one, so where both are
## drawn only the detail shows and nothing pops out of existence when a box leaves the
## pool. Thousands of boxes per chunk would be millions of triangles in full detail;
## this keeps it to the few hundred close enough to see it.

## Boxes nearer than this (metres, to the box's centre) get the detailed model.
@export var radius_m := 230.0
## Re-pick when the camera has moved this far.
@export var repick_m := 12.0
## Half a chunk's side (RegionWorld sets it from the tuning).
var chunk_half := 512.0

var _sources := {}  # Node3D chunk -> PackedFloat32Array boxes (chunk-local)
var _last := Vector3(INF, INF, INF)
var _dirty := true
var _drawn := PackedFloat32Array()


func _ready() -> void:
	name = "ContainerDetail"
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = ContainerYard.part_mesh("container")
	# Curvature moves vertices in the shader; the pool's bounds follow the camera anyway.
	extra_cull_margin = 60.0


## A chunk's near boxes (ContainerYard.layout()'s `boxes`, one per box).
func add_chunk(chunk: Node3D, boxes: PackedFloat32Array) -> void:
	_sources[chunk] = boxes
	_dirty = true


func remove_chunk(chunk: Node3D) -> void:
	if _sources.erase(chunk):
		_dirty = true


## The boxes drawn in detail now, as a MultiMesh buffer in world space.
func drawn() -> PackedFloat32Array:
	return _drawn


## The world moved under the camera (floating origin): pick again.
func invalidate() -> void:
	_dirty = true


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	if not _dirty and at.distance_squared_to(_last) < repick_m * repick_m:
		return
	_last = at
	_dirty = false
	_pick(at)


func _pick(at: Vector3) -> void:
	var r2 := radius_m * radius_m
	var out := PackedFloat32Array()
	var reach := radius_m + chunk_half * 1.5  # past a chunk's half-diagonal
	for chunk: Node3D in _sources.keys():
		if not is_instance_valid(chunk) or not chunk.is_inside_tree():
			_sources.erase(chunk)
			continue
		var o := chunk.global_position
		var local := at - o
		if Vector2(local.x - chunk_half, local.z - chunk_half).length() > reach:
			continue
		var buf: PackedFloat32Array = _sources[chunk]
		for i in range(0, buf.size(), 16):
			var dx := buf[i + 3] - local.x
			var dy := buf[i + 7] - local.y
			var dz := buf[i + 11] - local.z
			if dx * dx + dy * dy + dz * dz > r2:
				continue
			var k := out.size()
			out.append_array(buf.slice(i, i + 16))
			out[k + 3] += o.x
			out[k + 7] += o.y
			out[k + 11] += o.z
	global_transform = Transform3D.IDENTITY
	_drawn = out
	multimesh.instance_count = out.size() / 16
	if not out.is_empty():
		multimesh.buffer = out
