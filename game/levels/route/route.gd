extends Node3D
## The Phase 2 route: one leg from Shelter 7 to Shelter 12 (game/data/routes/slice.tres).
## The road forks (short and icy, or long and dry), then a collapsed stretch forces an
## off-road detour, near a salvage yard with fuel and a spare part. The run starts parked
## inside the first shelter with the shelter screen open.

## The shelter stop the run starts in.
@export var start_shelter: StringName = &"shelter_a"
## Fuel in the tank at the start, overriding FuelTuning.start_l: the leg is meant to need
## most of it, so the salvage yard's fuel is worth the detour.
@export_range(0.0, 200.0, 0.5, "suffix:L") var start_fuel_l := 45.0

@onready var roads: RoadNetwork = $Roads
@onready var rover: Rover = $Rover
@onready var flow: GameFlow = $GameFlow


func _ready() -> void:
	VisualQuality.changed.connect(_on_quality_changed)
	_apply_quality()
	var fuel := rover.get_node("FuelTank") as FuelTank
	fuel.set_level(start_fuel_l)
	var start := roads.shelter(start_shelter)
	if start:
		rover.global_transform = start.spawn_transform()
		_enter.call_deferred(start)


func _enter(start: Shelter) -> void:
	flow.enter_shelter(start)


func _apply_quality() -> void:
	VisualQuality.apply($WorldEnvironment.environment, $RoofLight, get_viewport())


func _on_quality_changed(preset: QualityPreset) -> void:
	_apply_quality()
	$Hud.show_prompt("DISPLAY\nGraphics quality: %s. F3 to change." % preset.display_name, 2.0)
