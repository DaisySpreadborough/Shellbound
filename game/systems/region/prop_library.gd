class_name PropLibrary
extends RefCounted
## The world's detailed props (art/world/props.glb, built by art/blender/world_props.py)
## dressed in the game's materials (art/world/industrial.gdshader with CC0 textures from
## art/world/textures/). Each Blender object is one mesh, looked up by name; each of its
## named material slots ("w_paint", "w_steel"...) gets the material of the same look.
##
## Looks are made once and shared. Props that RegionWorld sinks as whole nodes for the
## planet's curve (shelters) ask for unbent copies with `bend = false`, so they don't drop
## twice. Made on first use, on the main thread.

const SCENE := "res://art/world/props.glb"
const TEX := "res://art/world/textures/"
const SHADER := preload("res://art/world/industrial.gdshader")
const CUTOUT := preload("res://art/world/industrial_cutout.gdshader")
const SKY_FOG := preload("res://art/world/tower.gdshader")
const TOWER_SCENE := "res://art/world/tower.glb"
## The tower clue props (art/blender/clue_props.py): names starting "Clue".
const CLUE_SCENE := "res://art/world/clue_props.glb"
## The roadside set dressing (art/blender/site_props.py): the work robots ("Walker") and
## their sites' equipment ("Site").
const SITE_SCENE := "res://art/world/site_props.glb"
const GRIME := preload("res://art/rover/textures/surfaceimperfections003_color.jpg")

## Container paint colours, faded: rust red, ocean blue, sea green, grey, cream, the
## Shellbound violet and amber. One is picked per box.
const CONTAINER_TINTS := [Color(0.48, 0.2, 0.15), Color(0.17, 0.27, 0.42), Color(0.2, 0.36, 0.33),
	Color(0.45, 0.45, 0.47), Color(0.66, 0.62, 0.53), Color(0.33, 0.25, 0.44), Color(0.66, 0.42, 0.2),
	Color(0.55, 0.3, 0.2), Color(0.28, 0.3, 0.33), Color(0.62, 0.6, 0.6)]
## Tank and shed colours: off-whites and greys.
const PALE_TINTS := [Color(0.72, 0.71, 0.68), Color(0.62, 0.63, 0.65), Color(0.7, 0.66, 0.6),
	Color(0.55, 0.57, 0.6)]

## look -> settings for industrial.gdshader. "surface": 0 paint, 1 cladding, 2 textured.
const LOOKS := {
	"w_paint": {surface = 0, tint = Color(1, 1, 1), instance_tint = true, wear = 0.22, metallic = 0.3, tex_size = 7.0,
		streak_amount = 0.55, streak_length = 9.0},
	"w_steel": {surface = 0, tint = Color(0.15, 0.15, 0.17), wear = 0.4, metallic = 0.5},
	## The work robots' paint. Each robot asks for its own tint (mesh()'s `paint`).
	"w_bot": {surface = 0, tint = Color(0.78, 0.5, 0.18), wear = 0.3, metallic = 0.35, tex_size = 2.0,
		streak_amount = 0.35, streak_length = 2.5, dirt_height = 0.9},
	"w_robot": {surface = 0, tint = Color(0.78, 0.56, 0.27), wear = 0.32, metallic = 0.35,
		streak_amount = 0.45, streak_length = 20.0, dirt_height = 6.0},
	"w_hazard": {surface = 2, base = "hazard", tex_size = 2.5, metallic = 0.2, normal_strength = 0.0},
	"w_concrete": {surface = 2, base = "concrete", tex_size = 6.0, metallic = 0.0, seam_across = 8.0,
		streak_amount = 0.3, grime_amount = 0.4},
	"w_cladding": {surface = 1, tint = Color(0.58, 0.59, 0.63), tex_size = 5.0, metallic = 0.45,
		normal_strength = 1.2, streak_amount = 0.5, streak_length = 14.0},
	"w_metal": {surface = 0, tint = Color(0.55, 0.55, 0.57), wear = 0.15, metallic = 0.85,
		streak_amount = 0.0, roughness_scale = 0.7},
	"w_rubber": {surface = 0, tint = Color(0.05, 0.05, 0.05), wear = 0.0, metallic = 0.0,
		streak_amount = 0.0, roughness_scale = 1.3},
	"w_glass": {surface = 0, tint = Color(0.03, 0.035, 0.045), wear = 0.0, metallic = 0.7,
		streak_amount = 0.0, roughness_scale = 0.15, grime_amount = 0.1},
	"w_glass_lit": {surface = 0, tint = Color(0.1, 0.08, 0.06), wear = 0.0, streak_amount = 0.0,
		emission = Color(1.0, 0.72, 0.42), emission_energy = 2.5},
	"w_lamp": {surface = 0, tint = Color(1.0, 0.7, 0.4), wear = 0.0, streak_amount = 0.0,
		emission = Color(1.0, 0.64, 0.3), emission_energy = 6.0},
	"w_lamp_cold": {surface = 0, tint = Color(0.9, 0.95, 1.0), wear = 0.0, streak_amount = 0.0,
		emission = Color(0.8, 0.9, 1.0), emission_energy = 5.0},
	"w_grate": {surface = 2, base = "perforated", tex_size = 1.6, metallic = 0.8, cutout = true,
		tint = Color(0.5, 0.5, 0.52), streak_amount = 0.0},
	"w_frost": {surface = 2, base = "concrete", tex_size = 9.0, tint = Color(0.95, 1.0, 1.08),
		metallic = 0.0, roughness_scale = 0.5, grime_amount = 0.05, streak_amount = 0.0,
		dirt_amount = 0.0},
	"w_line": {surface = 0, tint = Color(0.85, 0.6, 0.2), wear = 0.55, metallic = 0.0, streak_amount = 0.0},
	"w_lining": {surface = 1, tint = Color(0.66, 0.64, 0.7), tex_size = 3.0, metallic = 0.2,
		normal_strength = 0.5, streak_amount = 0.15, streak_length = 3.0, dirt_height = 0.8},
}

## The tower's slots (art/blender/tower.py). Huge: textures tile tens of metres.
const TOWER_LOOKS := {
	"t_body": {surface = 2, base = "plates", tint = Color(0.62, 0.6, 0.66), tex_size = 36.0, metallic = 0.5,
		seam_across = 48.0, seam_up = 65.0, streak_amount = 0.45, streak_length = 260.0, grime_amount = 0.35,
		dirt_height = 0.0, normal_strength = 1.4},
	"t_pier": {surface = 0, tint = Color(0.21, 0.2, 0.24), wear = 0.18, tex_size = 30.0, metallic = 0.55,
		streak_amount = 0.4, streak_length = 300.0, dirt_height = 0.0, seam_up = 90.0},
	"t_band": {surface = 0, tint = Color(0.32, 0.31, 0.35), wear = 0.2, tex_size = 20.0, metallic = 0.55,
		streak_amount = 0.3, streak_length = 40.0, dirt_height = 0.0},
	"t_base": {surface = 2, base = "concrete", tex_size = 30.0, metallic = 0.0, seam_across = 36.0,
		seam_up = 24.0, streak_amount = 0.4, streak_length = 60.0, dirt_height = 0.0},
	"t_window": {surface = 0, tint = Color(0.6, 0.75, 0.85), wear = 0.0, streak_amount = 0.0, dirt_height = 0.0,
		emission = Color(0.75, 0.9, 1.0), emission_energy = 2.2},
	"t_lamp": {surface = 0, tint = Color(1.0, 0.8, 0.55), wear = 0.0, streak_amount = 0.0, dirt_height = 0.0,
		emission = Color(1.0, 0.82, 0.6), emission_energy = 9.0},
}

static var _meshes := {}
static var _materials := {}
static var _scenes := {}


## A look as a material. `extra` overrides any shader parameter (and keys the cache).
static func material(look: String, extra := {}) -> ShaderMaterial:
	var key := look + str(extra)
	if _materials.has(key):
		return _materials[key]
	var d: Dictionary = (LOOKS[look] if LOOKS.has(look) else TOWER_LOOKS[look]).duplicate()
	d.merge(extra, true)
	var m := ShaderMaterial.new()
	m.resource_name = look
	m.shader = SKY_FOG if d.get("sky_fog", false) else (CUTOUT if d.get("cutout", false) else SHADER)
	m.set_shader_parameter(&"wear_tex", load(TEX + "paint_wear.png"))
	m.set_shader_parameter(&"wear_normal", load(TEX + "paint_wear_n.png"))
	m.set_shader_parameter(&"cladding_tex", load(TEX + "cladding.png"))
	m.set_shader_parameter(&"cladding_normal", load(TEX + "cladding_n.png"))
	m.set_shader_parameter(&"rust_tex", load(TEX + "rust.png"))
	m.set_shader_parameter(&"streak_tex", load(TEX + "streaks.png"))
	m.set_shader_parameter(&"grime_tex", GRIME)
	if d.has("base"):
		m.set_shader_parameter(&"base_tex", load(TEX + d.base + ".png"))
		if ResourceLoader.exists(TEX + d.base + "_n.png"):
			m.set_shader_parameter(&"base_normal", load(TEX + d.base + "_n.png"))
	for k: String in d:
		match k:
			"base", "cutout", "sky_fog":
				pass
			"emission":
				m.set_shader_parameter(&"emission_color", d[k])
			"dirt_amount":
				if d[k] <= 0.0:
					m.set_shader_parameter(&"dirt_height", 0.0)
			_:
				m.set_shader_parameter(StringName(k), d[k])
	_materials[key] = m
	return m


## The named Blender object's mesh, dressed. `extra` goes to every look on it (e.g.
## {bend = false}); obj_top/obj_bottom come from the mesh's own bounds. `paint` overrides
## settings of single looks: {"w_bot": {tint = ...}}.
static func mesh(prop: String, extra := {}, paint := {}) -> Mesh:
	var key := prop + str(extra) + str(paint)
	if _meshes.has(key):
		return _meshes[key]
	var src := _source(prop)
	var out := src.duplicate() as Mesh
	var box := src.get_aabb()
	var bounds := {obj_top = box.end.y, obj_bottom = box.position.y, ao_strength = 0.85}
	bounds.merge(extra, true)
	for i in out.get_surface_count():
		var slot := src.surface_get_material(i)
		var look := slot.resource_name if slot else "w_steel"
		if not LOOKS.has(look) and not TOWER_LOOKS.has(look):
			look = "w_steel"
		var settings := bounds
		if paint.has(look):
			settings = bounds.duplicate()
			settings.merge(paint[look], true)
		out.surface_set_material(i, material(look, settings))
	_meshes[key] = out
	return out


## A plain box (1 x 1 x 1) wearing a look: walls and slabs stretched by their transform.
static func box(look: String, extra := {}) -> BoxMesh:
	var key := "box:" + look + str(extra)
	if _meshes.has(key):
		return _meshes[key]
	var b := BoxMesh.new()
	b.material = material(look, extra)
	_meshes[key] = b
	return b


static func _source(prop: String) -> Mesh:
	var path := SCENE
	if prop.begins_with("Tower"):
		path = TOWER_SCENE
	elif prop.begins_with("Clue"):
		path = CLUE_SCENE
	elif prop.begins_with("Walker") or prop.begins_with("Site"):
		path = SITE_SCENE
	if not _scenes.has(path):
		_scenes[path] = (load(path) as PackedScene).instantiate()
	var node: Node = (_scenes[path] as Node).find_child(prop, true, false)
	if node is MeshInstance3D:
		return (node as MeshInstance3D).mesh
	for c in node.get_children():
		if c is MeshInstance3D:
			return (c as MeshInstance3D).mesh
	push_error("PropLibrary: no mesh named %s in %s" % [prop, path])
	return BoxMesh.new()
