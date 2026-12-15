class_name RoverMaterials
extends RefCounted
## Dresses the rover's Blender models (art/rover/*.glb) with the game's materials. Each
## model surface carries a named material slot ("paint", "hull", "tire"...), and the
## game's material of the same name lives in art/rover/materials/. Slots with no match
## (the live screens, the glass) are left for their owner to set up.

const MATERIAL_DIR := "res://art/rover/materials/"


## Swap every matching surface under `node` for the game material of the same name.
static func dress(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src == null:
				continue
			var path := MATERIAL_DIR + src.resource_name + ".tres"
			if ResourceLoader.exists(path):
				mi.set_surface_override_material(i, load(path))
	for c in node.get_children():
		dress(c)


## A pane of glass using the cabin's dusty glass shader, sized from its mesh.
static func glass(mi: MeshInstance3D, grime: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://art/rover/materials/cabin_glass.gdshader")
	var box := mi.mesh.get_aabb()
	m.set_shader_parameter(&"size", Vector2(box.size.x, box.size.y))
	m.set_shader_parameter(&"grime_tex", grime)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m
