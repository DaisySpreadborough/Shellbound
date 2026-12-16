class_name SalvageCache
extends Node3D
## A salvage cache in a generated region: a few crates dumped on a little pad beside a
## post with a pale lamp, so it can be spotted from the road at dusk-level light. The
## robot arm empties the crates (scrap salvage, now and then a flare or some fuel). What's
## taken is written back into the plan's record, so the cache stays emptied when it
## streams out and back in.

const LAMP := Color("e8e2d0")

## The plan's record ({pos, crates: [{kind, amount}], ...}); changed in place.
var record: Dictionary = {}

var crates: Array[SalvageCrate] = []
var _lamp_mat: StandardMaterial3D
var _light: OmniLight3D


func _ready() -> void:
	add_to_group(&"salvage_cache")
	_build()
	_refresh()


## True once every crate has been emptied.
func is_empty() -> bool:
	for c: Dictionary in record.get("crates", []):
		if c.amount > 0.0:
			return false
	return true


func _build() -> void:
	var list: Array = record.get("crates", [])
	var n := list.size()
	for k in n:
		var c: Dictionary = list[k]
		var crate := SalvageCrate.new()
		crate.kind = c.kind
		crate.amount = c.amount
		crate.record = c
		var a := TAU * k / maxf(n, 1.0) + 0.4
		crate.position = Vector3(cos(a), 0.0, sin(a)) * 4.2
		crate.rotation.y = -a + 0.3 * k
		add_child(crate)
		crate.emptied.connect(_refresh)
		crates.append(crate)
	# A marker post with a pale lamp, the cache's one landmark.
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("2b2330")
	var pole := CylinderMesh.new()
	pole.top_radius = 0.09
	pole.bottom_radius = 0.12
	pole.height = 7.0
	pole.material = dark
	var post := MeshInstance3D.new()
	post.mesh = pole
	post.position = Vector3(0.0, 3.5, 0.0)
	add_child(post)
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.albedo_color = LAMP
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = LAMP
	_lamp_mat.emission_energy_multiplier = 5.0
	var bulb := SphereMesh.new()
	bulb.radius = 0.3
	bulb.height = 0.6
	bulb.material = _lamp_mat
	var lamp := MeshInstance3D.new()
	lamp.mesh = bulb
	lamp.position = Vector3(0.0, 7.2, 0.0)
	add_child(lamp)
	_light = OmniLight3D.new()
	_light.light_color = LAMP
	_light.light_energy = 1.2
	_light.omni_range = 18.0
	_light.position = lamp.position
	add_child(_light)


## An emptied cache's lamp goes out, so it isn't driven to twice.
func _refresh() -> void:
	var on := not is_empty()
	if _light:
		_light.visible = on
	if _lamp_mat:
		_lamp_mat.emission_enabled = on
		_lamp_mat.albedo_color = LAMP if on else Color("2b2330")
