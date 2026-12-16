class_name PropMaterials
extends RefCounted
## Shared grey-box materials for the region's generated props (yards, halls, robots).
## All use region_prop.gdshader, so they bend with the planet like the ground. Made on
## first use, on the main thread.

const SHADER := preload("res://art/environment/region_prop.gdshader")

## name -> [albedo, emission, emission energy, roughness, metallic, tinted]
const LOOKS := {
	"container": [Color(1, 1, 1), Color.BLACK, 0.0, 0.7, 0.2, true],
	"tank": [Color(1, 1, 1), Color.BLACK, 0.0, 0.5, 0.3, true],
	"rail": [Color(0.36, 0.35, 0.38), Color.BLACK, 0.0, 0.35, 0.8, false],
	"rail_bed": [Color(0.3, 0.29, 0.31), Color.BLACK, 0.0, 0.9, 0.0, false],
	"robot": [Color(0.5, 0.49, 0.52), Color.BLACK, 0.0, 0.55, 0.5, false],
	"robot_dark": [Color(0.26, 0.25, 0.28), Color.BLACK, 0.0, 0.6, 0.4, false],
	"beacon": [Color(1.0, 0.65, 0.3), Color(1.0, 0.65, 0.3), 6.0, 0.5, 0.0, false],
	"freezer_wall": [Color(0.86, 0.89, 0.91), Color.BLACK, 0.0, 0.5, 0.0, false],
	"freezer_rib": [Color(0.55, 0.6, 0.65), Color.BLACK, 0.0, 0.5, 0.3, false],
	"freezer_floor": [Color(0.82, 0.9, 0.95), Color.BLACK, 0.0, 0.12, 0.0, false],
	"freezer_light": [Color(0.85, 0.95, 1.0), Color(0.75, 0.9, 1.0), 4.0, 0.5, 0.0, false],
	"freezer_stock": [Color(0.7, 0.75, 0.8), Color.BLACK, 0.0, 0.6, 0.0, false],
	"oven_wall": [Color(0.24, 0.21, 0.21), Color.BLACK, 0.0, 0.6, 0.6, false],
	"oven_rib": [Color(0.16, 0.14, 0.14), Color.BLACK, 0.0, 0.5, 0.7, false],
	"oven_floor": [Color(0.22, 0.17, 0.15), Color(1.0, 0.35, 0.1), 0.25, 0.7, 0.4, false],
	"oven_element": [Color(1.0, 0.45, 0.15), Color(1.0, 0.4, 0.1), 7.0, 0.5, 0.0, false],
	"oven_rack": [Color(0.3, 0.27, 0.26), Color.BLACK, 0.0, 0.5, 0.8, false],
	"hall_roof": [Color(0.36, 0.35, 0.38), Color.BLACK, 0.0, 0.8, 0.2, false],
}

static var _made := {}


static func named(look: String) -> ShaderMaterial:
	if _made.has(look):
		return _made[look]
	var d: Array = LOOKS[look]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"albedo", d[0])
	m.set_shader_parameter(&"emission", d[1])
	m.set_shader_parameter(&"emission_energy", d[2])
	m.set_shader_parameter(&"roughness", d[3])
	m.set_shader_parameter(&"metallic", d[4])
	m.set_shader_parameter(&"tinted", d[5])
	_made[look] = m
	return m


## A unit box mesh (1 x 1 x 1) wearing a look; shared.
static func unit_box(look: String) -> BoxMesh:
	var k := "box:" + look
	if _made.has(k):
		return _made[k]
	var b := BoxMesh.new()
	b.material = named(look)
	_made[k] = b
	return b


## A unit cylinder (diameter 1, height 1) wearing a look; shared.
static func unit_cylinder(look: String) -> CylinderMesh:
	var k := "cyl:" + look
	if _made.has(k):
		return _made[k]
	var c := CylinderMesh.new()
	c.top_radius = 0.5
	c.bottom_radius = 0.5
	c.height = 1.0
	c.radial_segments = 24
	c.material = named(look)
	_made[k] = c
	return c
