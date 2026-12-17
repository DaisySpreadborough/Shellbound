extends Node3D
## A generated region (the procedural map prototype): one seed builds at least four
## towers about 31 km apart (only one has the way up), shelters that thin out toward
## the towers, a road network between them, fuel depots that never refill and salvage
## caches. The run starts parked in the start shelter with the stock 45 L tank and one
## flare (RunLoop: flare and roof crane, running dry, tank upgrades, permadeath). Driving
## into the true tower's open ramp wins. Dying starts a new run on a new seed.
##
## Seeds: F6 shows this run's seed and starts another (typed, or random; full or quarter
## scale). From the command line: `-- --seed=KT4-MZ8 --test-scale`.

## The seed the next load of this scene uses ("" = a new random one). Kept across
## reloads (R restarts the same map).
static var next_seed := ""
static var next_test_scale := false
static var _read_command_line := false

@export var tuning: RegionTuning
## The quarter-scale map for quick iteration (F6, or --test-scale).
@export var test_tuning: RegionTuning

@onready var world: RegionWorld = $World
@onready var rover: Rover = $Rover
@onready var flow: GameFlow = $GameFlow
@onready var hud: Hud = $Hud
@onready var screen: ShelterScreen = $ShelterScreen
@onready var seed_panel: SeedPanel = $SeedPanel
@onready var run: RunLoop = $RunLoop

var plan: RegionPlan
var chart: RegionChart
var _seen_clock := 0.0


func _ready() -> void:
	_take_command_line()
	if next_seed.is_empty():
		next_seed = RegionSeed.random_code()
	var t := test_tuning if next_test_scale else tuning
	var started := Time.get_ticks_msec()
	plan = RegionGenerator.generate(next_seed, t)
	if plan == null:
		next_seed = RegionSeed.random_code()
		plan = RegionGenerator.generate(next_seed, t)
	print("%s (built in %d ms)" % [plan.summary(), Time.get_ticks_msec() - started])

	VisualQuality.changed.connect(_on_quality_changed)
	_apply_quality()
	var sky := ($WorldEnvironment as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
	var start: Dictionary = plan.shelters[plan.start_shelter]
	world.setup(plan, start.pos, rover, sky, flow)
	world.build_around(start.pos)

	chart = RegionChart.new()
	chart.world = world
	chart.chart_radius_m = t.s(t.open_spacing_m) * 2.5

	# The run: the stock tank (full), one flare, no salvage; running dry; permadeath.
	run.setup(rover, flow, hud, world, plan, chart)
	run.died.connect(func(): next_seed = "")
	screen.use_map(chart)
	seed_panel.plan = plan
	seed_panel.chart = chart
	seed_panel.play_requested.connect(play_seed)

	var shelter := world.shelter_node(plan.start_shelter)
	rover.global_transform = shelter.spawn_transform()
	_enter.call_deferred(shelter)


## Start a new run on a seed (from the seed panel).
func play_seed(seed_text: String, test_scale: bool) -> void:
	next_seed = seed_text
	next_test_scale = test_scale
	flow.restart()


func _enter(start: Shelter) -> void:
	flow.enter_shelter(start)
	hud.show_prompt("REGION %s\nF6 to share this seed or play another." % plan.seed_text, 8.0)


func _process(delta: float) -> void:
	# Depots go on the shelter map once the rover has been near them.
	_seen_clock -= delta
	if _seen_clock > 0.0 or plan == null:
		return
	_seen_clock = 0.5
	var here := world.rover_map()
	for i in plan.depots.size():
		if not chart.seen_depots.has(i) and here.distance_to(plan.depots[i].pos) < 400.0:
			chart.seen_depots[i] = true
	for i in plan.caches.size():
		if not chart.seen_caches.has(i) and here.distance_to(plan.caches[i].pos) < 250.0:
			chart.seen_caches[i] = true


## `-- --seed=ABC-DEF --test-scale` on the command line, read once per launch.
func _take_command_line() -> void:
	if _read_command_line:
		return
	_read_command_line = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			next_seed = RegionSeed.format(arg.trim_prefix("--seed="))
		elif arg == "--test-scale":
			next_test_scale = true


func _apply_quality() -> void:
	VisualQuality.apply($WorldEnvironment.environment, $RoofLight, get_viewport())


func _on_quality_changed(preset: QualityPreset) -> void:
	_apply_quality()
	hud.show_prompt("DISPLAY\nGraphics quality: %s. F3 to change." % preset.display_name, 2.0)
