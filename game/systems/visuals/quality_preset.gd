class_name QualityPreset
extends Resource
## One graphics quality level. The expensive effects (fog, GI, reflections) are the
## ones that change between presets; the look itself lives in the level's Environment.

@export var display_name := "High"
## Light-scattering fog with light shafts. Plain distance fog stays on at every level.
@export var volumetric_fog := true
## Froxel grid width and height for volumetric fog (depth is half of this).
@export_range(32, 256, 8) var fog_grid := 128
## Samples for the light shafts under the roof lamps (sky shader); 0 turns them off.
@export_range(0, 8, 1) var light_shafts := 5
## Screen-space reflections, for the wet road.
@export var ssr := true
@export_range(8, 256, 1) var ssr_steps := 64
@export var ssao := true
## Bounced light from the terrain (SDFGI). The most expensive option.
@export var sdfgi := false
@export var glow := true
@export_range(50.0, 1000.0, 10.0) var shadow_distance := 300.0
## Small lights on the roadside bollards.
@export var marker_lights := true
@export var msaa := Viewport.MSAA_2X
