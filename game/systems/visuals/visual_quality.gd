extends Node
## Autoload "VisualQuality": the current graphics preset. F3 cycles it in game, and
## the choice is saved to user://settings.cfg. Levels call apply() with their
## Environment and main light, and listen to changed to re-apply.

signal changed(preset: QualityPreset)

const PRESETS: Array[QualityPreset] = [
	preload("res://data/quality/low.tres"),
	preload("res://data/quality/medium.tres"),
	preload("res://data/quality/high.tres"),
]
const SETTINGS := "user://settings.cfg"
const DEFAULT_INDEX := 2

var index := DEFAULT_INDEX


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		index = clampi(cfg.get_value("graphics", "quality", DEFAULT_INDEX), 0, PRESETS.size() - 1)


func current() -> QualityPreset:
	return PRESETS[index]


## Switch to a preset by index or by name ("low", "medium", "high").
func set_quality(which: Variant) -> void:
	if which is String:
		for i in PRESETS.size():
			if PRESETS[i].display_name.to_lower() == which.to_lower():
				which = i
				break
	if not which is int:
		push_warning("Unknown quality preset %s" % which)
		return
	index = clampi(which, 0, PRESETS.size() - 1)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("graphics", "quality", index)
	cfg.save(SETTINGS)
	changed.emit(current())


func cycle() -> void:
	set_quality((index + 1) % PRESETS.size())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cycle_quality"):
		cycle()


## Push the preset's switches onto an Environment, the main light and the viewport.
func apply(env: Environment, light: DirectionalLight3D, viewport: Viewport) -> void:
	var p := current()
	env.volumetric_fog_enabled = p.volumetric_fog
	RenderingServer.environment_set_volumetric_fog_volume_size(p.fog_grid, p.fog_grid / 2)
	env.ssr_enabled = p.ssr
	env.ssr_max_steps = p.ssr_steps
	env.ssao_enabled = p.ssao
	env.sdfgi_enabled = p.sdfgi
	env.glow_enabled = p.glow
	if env.sky and env.sky.sky_material is ShaderMaterial:
		(env.sky.sky_material as ShaderMaterial).set_shader_parameter(&"shaft_samples", p.light_shafts)
	if light:
		light.directional_shadow_max_distance = p.shadow_distance
	if viewport:
		viewport.msaa_3d = p.msaa
