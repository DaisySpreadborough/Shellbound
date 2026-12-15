extends SceneTree
## Headless check for the V0 mood pass: quality presets load and apply, F3's cycle
## wraps around, and the scenery (hills, tower, bollards, mist) is built.
##   godot --headless --path game --script res://tests/visual_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var vq: Node = root.get_node("VisualQuality")
	var start_index: int = vq.index
	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	await process_frame
	var env: Environment = track.get_node("WorldEnvironment").environment
	var light: DirectionalLight3D = track.get_node("RoofLight")

	_check(vq.PRESETS.size() == 3, "three quality presets")
	vq.set_quality("low")
	_check(not env.volumetric_fog_enabled and not env.ssr_enabled and not env.sdfgi_enabled,
		"low turns off volumetric fog, SSR and SDFGI")
	_check(env.fog_enabled, "low keeps distance fog")
	_check(is_equal_approx(light.directional_shadow_max_distance, 120.0), "low shortens shadows")
	var lights := track.get_node("Scenery/Bollards").find_children("*", "OmniLight3D", false, false)
	_check(lights.size() > 50, "bollards have lights (%d)" % lights.size())
	_check(lights.all(func(l): return not l.visible), "low hides bollard lights")
	vq.set_quality("high")
	_check(env.volumetric_fog_enabled and env.ssr_enabled and env.sdfgi_enabled, "high turns them on")
	_check(lights.all(func(l): return l.visible), "high shows bollard lights")
	vq.cycle()
	_check(vq.current().display_name == "Low", "cycling from high wraps to low")

	for path in ["Scenery/Hills", "Scenery/Tower", "Scenery/Bollards", "Scenery/Mist"]:
		_check(track.has_node(path), "%s is built" % path)
	var sky_mat := env.sky.sky_material as ShaderMaterial
	_check(sky_mat != null and sky_mat.shader.resource_path.ends_with("shell_sky.gdshader"), "shell sky shader in use")

	vq.set_quality(start_index)
	_finish()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("visual test: all checks passed")
		quit(0)
	else:
		print("visual test: %d failed" % _failures.size())
		quit(1)
