class_name RegionTuning
extends Resource
## Every number the procedural region generator uses (game/data/region.tres, and
## data/region_test.tres for the small test scale). Distances are full-scale metres;
## `scale` shrinks the map's layout for quick iteration without touching the rest.

## Multiplies every layout distance (tower spacing, shelter spacing, zones, depot reach).
## The hills and the towers themselves stay full size.
## 1 is the real game; 0.25 makes a region you can cross in a few minutes.
@export_range(0.05, 1.0, 0.01) var scale := 1.0
## Shown in the seed panel.
@export var display_name := "Full scale"

@export_group("Planet")
## Planet radius for the curved-world shader and the props that sink below the horizon.
@export_range(1000.0, 10000000.0, 1000.0, "suffix:m") var planet_radius_m := 2440000.0
## Height of the roof shell the towers hold up.
@export_range(500.0, 20000.0, 10.0, "suffix:m") var roof_height_m := 6000.0

@export_group("Towers")
@export_range(4, 8) var tower_count := 4
## Distance between neighbouring towers: 20 minutes at 26 m/s on a flat clear road.
@export_range(1000.0, 100000.0, 100.0, "suffix:m") var tower_spacing_m := 31000.0
## Each tower is moved up to this fraction of the spacing from its grid spot.
@export_range(0.0, 0.3, 0.01) var tower_jitter := 0.08
@export_range(20.0, 600.0, 1.0, "suffix:m") var tower_radius_m := 220.0
## Height of a tower's 3D model; the sky shader draws the trunk above it to the roof.
@export_range(100.0, 6000.0, 10.0, "suffix:m") var tower_model_height_m := 1500.0
## Land around the outer towers, so their far sides have shelters and roads too.
@export_range(0.0, 40000.0, 100.0, "suffix:m") var region_margin_m := 9000.0
## The base shelter stands this far from a tower's centre (outside its domed foundation).
@export_range(100.0, 3000.0, 10.0, "suffix:m") var base_shelter_distance_m := 1050.0

@export_group("Zones")
## Distance from the nearest tower where each zone begins (inward). Beyond
## broken_from_m is open land.
@export_range(0.0, 40000.0, 100.0, "suffix:m") var base_zone_m := 6000.0
@export_range(0.0, 40000.0, 100.0, "suffix:m") var approach_from_m := 10000.0
@export_range(0.0, 40000.0, 100.0, "suffix:m") var broken_from_m := 13500.0
## Shelter spacing in each zone, matched to the tank tiers (45 / 70 / 100 / 140 L).
@export_range(500.0, 30000.0, 100.0, "suffix:m") var open_spacing_m := 3600.0
@export_range(500.0, 30000.0, 100.0, "suffix:m") var broken_spacing_m := 5500.0
@export_range(500.0, 30000.0, 100.0, "suffix:m") var approach_spacing_m := 8500.0
## Random spots tried when scattering shelters (more fills the land more evenly).
## No ordinary shelter goes inside a base zone: the drive to the base shelter is the
## last, longest leg.
@export_range(1, 200000) var shelter_candidates := 30000

@export_group("Roads")
## Most links a shelter gets (the minimum is two where the land allows it).
@export_range(2, 6) var max_links := 4
## Links longer than this many times the local spacing are only kept to join the map up.
@export_range(1.0, 3.0, 0.05) var max_link_factor := 1.7
@export_range(3.0, 20.0, 0.5, "suffix:m") var road_width_m := 7.0
## How far a road wanders sideways from the straight line, as a fraction of its length.
@export_range(0.0, 0.3, 0.01) var road_meander := 0.07
## Distance between road centre-line points.
@export_range(5.0, 50.0, 1.0, "suffix:m") var road_step_m := 20.0
## Roads run on a low embankment this high above the ground beside them.
@export_range(0.0, 5.0, 0.05, "suffix:m") var road_raise_m := 1.2
## Flat gravel shoulder each side of the tarmac, on top of the embankment.
@export_range(0.0, 10.0, 0.1, "suffix:m") var road_shoulder_m := 2.2
## Embankment side slope: metres across for every metre down (4 is about 14 degrees, an
## easy drive up or down anywhere along a road).
@export_range(1.0, 10.0, 0.1) var road_batter := 4.0
## The embankment ramps down to ground level over this length where a road meets a
## shelter or ramp pad, or runs into a hall.
@export_range(10.0, 300.0, 1.0, "suffix:m") var road_ramp_m := 70.0

@export_group("Halls")
## Ice is inside giant drive-in freezers and heat inside giant industrial ovens, each
## built over a stretch of one link (other roads that cross one get doors too). Share of
## links that run through each, with at least `hall_min_count` of each per region.
@export_range(0.0, 0.5, 0.01) var freezer_share := 0.1
@export_range(0.0, 0.5, 0.01) var oven_share := 0.08
@export_range(0, 20) var hall_min_count := 2
## Only links at least this long (at scale) get a hall, so shelters stay outside.
@export_range(200.0, 20000.0, 50.0, "suffix:m") var hall_min_link_m := 1500.0
## Hall size (not scaled): length along its road is capped at half the link.
@export_range(100.0, 5000.0, 10.0, "suffix:m") var freezer_length_m := 1400.0
@export_range(50.0, 2000.0, 10.0, "suffix:m") var freezer_width_m := 360.0
@export_range(20.0, 500.0, 1.0, "suffix:m") var freezer_height_m := 90.0
@export_range(100.0, 5000.0, 10.0, "suffix:m") var oven_length_m := 1000.0
@export_range(50.0, 2000.0, 10.0, "suffix:m") var oven_width_m := 300.0
@export_range(20.0, 500.0, 1.0, "suffix:m") var oven_height_m := 130.0
## Doorways cut where a road meets a hall wall.
@export_range(10.0, 100.0, 1.0, "suffix:m") var hall_door_width_m := 34.0
@export_range(6.0, 80.0, 1.0, "suffix:m") var hall_door_height_m := 30.0

@export_group("Yards")
## The land between the halls is storage: each terrain chunk is one yard. Chance of each
## kind (the rest are empty hardstand). Container yards have giant gantry robots on rails.
@export_range(0.0, 1.0, 0.01) var container_yard_chance := 0.68
@export_range(0.0, 1.0, 0.01) var warehouse_chance := 0.17
@export_range(0.0, 1.0, 0.01) var tank_farm_chance := 0.1
## Containers are this many times a standard 40 ft shipping container (12.19 x 2.59 x 2.44 m).
@export_range(1.0, 10.0, 0.1) var container_scale := 5.0
## Nothing is stacked closer than this to a road's edge, a pad or a hall.
@export_range(2.0, 100.0, 1.0, "suffix:m") var yard_clearance_m := 16.0
## Chance a container bay has a gantry robot working it, and how fast robots roll.
@export_range(0.0, 1.0, 0.01) var robot_chance := 0.3
@export_range(0.5, 30.0, 0.5, "suffix:m/s") var robot_speed_mps := 5.0

@export_group("Work sites")
## Roadside work sites (SiteDressing): equipment set down beside the road, with bipedal
## work robots milling about it. Roads are tried every this many metres (roughly)...
@export_range(40.0, 2000.0, 10.0, "suffix:m") var site_spacing_m := 220.0
## ...and a site goes down at a try with this chance, on either side.
@export_range(0.0, 1.0, 0.01) var site_chance := 0.75
## Chance a shelter or depot has a site beside its pad.
@export_range(0.0, 1.0, 0.01) var pad_site_chance := 0.7
## Sites aren't put where the ground rises more than this across them.
@export_range(0.5, 20.0, 0.5, "suffix:m") var site_max_relief_m := 4.0
## Robots per site, and lone robots pacing the verges per chunk (up to).
@export_range(0, 8) var site_walkers_min := 1
@export_range(0, 8) var site_walkers_max := 4
@export_range(0, 12) var verge_walkers_max := 3
## Robots look round at the rover now and then when it is within this distance.
@export_range(5.0, 300.0, 5.0, "suffix:m") var walker_look_m := 90.0

@export_group("Depots")
## A link longer than this needs a depot along it (a bit under one stock tank's 4.5 km).
@export_range(500.0, 30000.0, 100.0, "suffix:m") var depot_link_m := 3800.0
## Depots stand this far off the road, so they have to be looked for.
@export_range(10.0, 1000.0, 5.0, "suffix:m") var depot_offset_min_m := 45.0
@export_range(10.0, 1000.0, 5.0, "suffix:m") var depot_offset_max_m := 140.0
@export_range(0.0, 200.0, 1.0, "suffix:L") var depot_stock_min_l := 20.0
@export_range(0.0, 200.0, 1.0, "suffix:L") var depot_stock_max_l := 60.0
## Extra depots scattered beside shorter links.
@export_range(0.0, 1.0, 0.01) var spare_depot_chance := 0.12
## Chance a depot turns out to be dry.
@export_range(0.0, 1.0, 0.01) var dry_depot_chance := 0.1
## Remote depots: out in the open between the roads, always on the shelter map, so
## there's a reason to leave the road. About one per `remote_depot_spacing_m` square (at
## scale), at least `remote_depot_road_m` (at scale) from any road.
@export_range(500.0, 30000.0, 100.0, "suffix:m") var remote_depot_spacing_m := 6000.0
@export_range(50.0, 5000.0, 10.0, "suffix:m") var remote_depot_road_m := 700.0
@export_range(0.0, 200.0, 1.0, "suffix:L") var remote_stock_min_l := 30.0
@export_range(0.0, 200.0, 1.0, "suffix:L") var remote_stock_max_l := 70.0
## Flat pad a remote depot stands on.
@export_range(5.0, 100.0, 1.0, "suffix:m") var remote_pad_radius_m := 30.0
## Litres a depot pump moves per second.
@export_range(0.5, 50.0, 0.5, "suffix:L/s") var pump_rate_lps := 4.0

@export_group("Tower clues")
## Share of ordinary shelters (beyond the start, one near it and every false tower's
## base) with a manifest crate stack outside naming the true tower and one other.
@export_range(0.0, 1.0, 0.01) var manifest_share := 0.25
## Share of links with an abandoned convoy on the verge, pointed toward the true tower.
@export_range(0.0, 1.0, 0.01) var convoy_share := 0.14
@export_range(1, 10) var convoy_min := 3
@export_range(1, 10) var convoy_max := 5
## Spacing of the trucks in a convoy, and how far past the embankment's foot they stand.
@export_range(10.0, 200.0, 1.0, "suffix:m") var convoy_gap_m := 20.0
@export_range(0.0, 40.0, 0.5, "suffix:m") var convoy_verge_m := 3.0
## Worn roads within this distance (at scale) of the true tower carry cable trays.
@export_range(0.0, 60000.0, 100.0, "suffix:m") var cable_reach_m := 16000.0
## Chance a false tower's ramp is buried under fallen roof rather than just sealed.
@export_range(0.0, 1.0, 0.01) var collapsed_ramp_chance := 0.5
## Share of roof lamps still burning away from the lit line toward the true tower.
@export_range(0.0, 1.0, 0.01) var roof_lamp_alive := 0.4

@export_group("Salvage")
## Salvage caches beside the roads: about one every `cache_road_spacing_m` of road (at
## scale), `cache_offset_min_m`..`cache_offset_max_m` off it.
@export_range(200.0, 30000.0, 50.0, "suffix:m") var cache_road_spacing_m := 4000.0
@export_range(10.0, 1000.0, 5.0, "suffix:m") var cache_offset_min_m := 35.0
@export_range(10.0, 1000.0, 5.0, "suffix:m") var cache_offset_max_m := 160.0
## Caches out in the open, about one per `cache_remote_spacing_m` square (at scale).
@export_range(500.0, 30000.0, 100.0, "suffix:m") var cache_remote_spacing_m := 5000.0
## Salvage in one scrap crate.
@export_range(1, 20) var scrap_min := 1
@export_range(1, 20) var scrap_max := 2
## Chance a cache also holds a flare (every tower's base cache has one).
@export_range(0.0, 1.0, 0.01) var cache_flare_chance := 0.15
## Chance a cache also holds a fuel crate, and how much.
@export_range(0.0, 1.0, 0.01) var cache_fuel_chance := 0.3
@export_range(0.0, 100.0, 1.0, "suffix:L") var cache_fuel_min_l := 8.0
@export_range(0.0, 100.0, 1.0, "suffix:L") var cache_fuel_max_l := 20.0
## Extra salvage stashed at every tower's base (towers are where the old crews camped).
@export_range(0, 40) var tower_cache_scrap := 5

@export_group("Terrain")
## Rolling hills: amplitude in each zone (open, broken, approach, base).
@export_range(0.0, 200.0, 0.5, "suffix:m") var hill_open_m := 7.0
@export_range(0.0, 200.0, 0.5, "suffix:m") var hill_broken_m := 16.0
@export_range(0.0, 200.0, 0.5, "suffix:m") var hill_approach_m := 22.0
@export_range(0.0, 200.0, 0.5, "suffix:m") var hill_base_m := 30.0
@export_range(100.0, 20000.0, 10.0, "suffix:m") var hill_wavelength_m := 2400.0
## Small lumps off the road; rough country gets more.
@export_range(0.0, 10.0, 0.05, "suffix:m") var lump_m := 0.5
@export_range(0.0, 10.0, 0.05, "suffix:m") var rough_lump_m := 1.4
## Ground is flat this far either side of a road's edge, then blends back to the hills.
@export_range(0.0, 50.0, 0.5, "suffix:m") var road_flat_m := 12.0
@export_range(1.0, 200.0, 1.0, "suffix:m") var road_blend_m := 45.0
## Flat pad around each shelter and depot.
@export_range(5.0, 200.0, 1.0, "suffix:m") var pad_radius_m := 34.0

@export_group("Streaming")
## Side of a terrain chunk. A power of two keeps chunk corners exact as the origin moves.
@export_range(128.0, 4096.0, 128.0, "suffix:m") var chunk_size_m := 1024.0
## Terrain grid spacing inside a chunk.
@export_range(2.0, 32.0, 1.0, "suffix:m") var cell_m := 8.0
## Chunks are built out to this distance (the horizon from the cab is about 3.1 km).
@export_range(500.0, 10000.0, 50.0, "suffix:m") var view_m := 3600.0
## Shelters, depots and signs are placed out to this distance.
@export_range(500.0, 10000.0, 50.0, "suffix:m") var props_m := 4200.0
## Tower models are placed out to this distance (further away only the sky draws them,
## which reads better through the haze; keep it inside the cameras' 6 km far plane).
@export_range(1000.0, 50000.0, 100.0, "suffix:m") var tower_view_m := 5500.0
## The world shifts back to the origin when the rover gets this far from it.
@export_range(128.0, 8192.0, 128.0, "suffix:m") var rebase_m := 1024.0


## A full-scale distance at this tuning's scale.
func s(metres: float) -> float:
	return metres * scale
