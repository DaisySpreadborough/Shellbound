# Systems

One folder per system from the development plan. Phases 1 and 2 have:

| Folder | Plan system | What is here |
|---|---|---|
| `vehicle/` | 1. Vehicle physics and handling | `Rover` (VehicleBody3D, forward is +Z, `cargo_kg`), `RoverTuning`, `SurfaceType` (grip, drag, fuel per ground type), `RoverBody` (the Blender exterior `art/rover/body.glb` and tyres; the rear airlock door swings open at shelters), `RoverMaterials` (swaps Blender material slots for `art/rover/materials/*.tres`) |
| `cabin/` | V1 cabin | `RoverCabin` (the Blender cabin `art/rover/cabin.glb` dressed with the game's materials; steering wheel follows the steering, G wipers, dust on the glass), `DashDisplay` (the three live dash screens: fuel and speed, surface and next stop, condition; they take over from the HUD in the cabin view), `CabinTuning` (`data/cabin.tres`) |
| `camera/` | 2. Cabin camera and controls | `CabinCamera`: first-person look with mouse or right stick, Q/E glance |
| `fuel/` | 3. Fuel and range | `FuelTank` (burn by throttle, surface and cargo; refuel, spend, range estimate), `FuelTuning` |
| `hud/` | 4. HUD and game flow | `Hud` (gauge, range, traction lamp, goal distance, vehicle messages, pause, end screens), `HeadUpDisplay` + `head_up.gdshader` (from the driver's seat, everything that isn't part of the car is projected on the windscreen instead: messages, speed and navigation, alerts, the arm menu, the key legend; `RoverCabin.attach_head_up` places it, `CabinTuning` head_up_* sizes it), `GameFlow` (pause, win, lose, restart), `GoalZone` (beacon the rover drives into) |
| `visuals/` | Visual pipeline (V0) | `VisualQuality` autoload (Low/Medium/High, F3 cycles, saved to `user://settings.cfg`), `QualityPreset` (presets in `data/quality/`) |
| `roads/` | 5. Road network | `RouteLayout` (hand-placed graph of `RouteStop`s and `RoadSpan`s, in `data/routes/`), `RoadNetwork` (builds road, ice, the collapsed stretch, shelters and salvage yards from it), `RouteMap` (map on the shelter screen) |
| `damage/` | 6. Damage and wear | `RoverCondition` (tires, chassis, engine health; wear by surface, knocks; applies parts and wear to the rover), `ConditionTuning` |
| `parts/` | 7. Parts and loadout | `PartDef` (one part, multipliers on the stock rover; `data/parts/`), `Loadout` (fitted parts, one per slot) |
| `cargo/` | 8. Cargo and food | `Cargo` (rations, repair kits, spare parts, fed or hungry), `CargoTuning` |
| `arm/` | 9. Robot arm | `RobotArm` (three-joint arm from `art/rover/arm.glb` on the airlock roof, reaches with two-bone IK; salvage, repair with a kit, winch free for fuel), `ArmPanel` (Tab menu), `SalvageCrate`, `ArmTuning` |
| `shelters/` | 10. Shelters | `Shelter` (drive-in garage with a bay, built by `RoadNetwork`), `ShelterScreen` (eat, repair, swap parts, map) |
| `drone/` | 11. Drone camera | `DroneCamera` (V: short third-person flight for fuel), `DroneTuning` |
| `effects/` | (effects) | `RoverEffects` (tyre dust and spray, air motes, cabin camera shake, visual body roll and pitch, head sway, knocks; adds the rover's `RoverAudio`; M mutes), `EffectsTuning` (`data/effects.tres`: engine rpm and gearbox, dust, body motion, shake). Per-ground sound and dust are on each `SurfaceType` |
| `audio/` | (sound) | `RoverAudio` (everything heard in the cab: the engine crossfaded across seven rpm bands on and off load, starter and shut-down, turbo, gear clunks; tyres per kind of ground, slab joints, skids, ice cracks; wind, seal whistle, rattles, suspension knocks, impacts; air recycler, transponder static, low-fuel chime; arm servos, airlock, drone, fuel pump), `WorldAmbience` (the shell's bed, far-off groans, booms, howls, clanks and machines from random directions, tower hum, shelter room tone, the outside muffled through the cab), `SoundBank` (loads `game/audio/` by name), `AudioTuning` (`data/audio.tres`). Buses in `default_bus_layout.tres`: Vehicle, World (its low-pass is the cab wall), Cabin, and a limiter on Master |
| `region/` | Procedural map (prototype) | `RegionGenerator` (seed -> `RegionPlan`: towers, one secretly true, shelters sparser toward towers, a road graph with 2-4 links each and two ways into every tower, ice, depots on links longer than a tank, validation and reseeding, then salvage caches from a random stream of their own), `RegionPlan` (the map as data and the ground's height anywhere), `RegionWorld` (streams terrain chunks on worker threads, roads, shelters, depots and towers around the rover; floating origin; planet curvature; sky towers), `FuelDepot` (pump, never refills), `TowerSite` + `TowerModel`, `RegionChart` (shelter map, shows the seed), `SeedPanel` (F6), `RegionSeed` (shareable codes), `RegionTuning` (`data/region.tres`, `data/region_test.tres` quarter scale) |
| `atmosphere/` | (atmosphere and lighting) | `Atmosphere` (on a generated region: drifting ground haze in volumetric fog round the camera, headlights whose beams show in the dust (H), and the air of the halls: breath and ice crystals in a freezer, embers and heat shimmer in an oven), `AtmosphereTuning` (`data/atmosphere.tres`). The halls' own mist and glowing haze are `hall_air.gdshader` fog volumes built by `IndustrialHall`; the roof lamps' light shafts are in `shell_sky.gdshader` (samples per quality preset, 0 on Low); frosted and hot-plate hall floors in `art/environment/hall_floor.gdshader`; puddle ripples, road frost and glowing cracks in `road_wet.gdshader`; wet runs, rust bleed and standing water on props in `industrial.gdshaderinc`. Stills: `tools/capture_atmosphere.gd` |
| `run/` | The run loop | `RunLoop` (on a generated region: the flare switch, L or D-pad down, and the roof crane that carries the rover back to the last shelter; stranded with an empty tank and no flare, the cabin goes cold and the air thin, the drone's last flight marks the nearest fuel, and the run ends for good; the next run is a new seed), `RunKit` (on the rover: salvage, flares, the fitted tank; bigger tanks bought at a shelter's tablet), `CraneRescue` (the flare, the crane, the chase camera), `SalvageCache` (crates of scrap salvage, sometimes a flare or fuel, streamed in by `RegionWorld` from `RegionPlan.caches`), `RunTuning` (`data/run.tres`: tank sizes and costs, flare and crane timings, how long the cold takes) |
| `boot/` | (startup) | `ClassCacheCheck` autoload: stops with a clear message if Godot's class_name cache is stale after a pull |
| `wheel/` | 2. Cabin camera and controls | Racing wheels: `WheelManager` autoload, `WheelProfile`, `WheelForceFeedback`, `WheelSetup` (F1) |

Rules of thumb:

- Tunable numbers go in a Resource in `game/data/`, never as constants in code.
- Ground surfaces: set a StaticBody3D's `surface` metadata to a `SurfaceType` from
  `game/data/surfaces/`. Untagged ground uses `RoverTuning.default_surface` (dirt).
- Systems talk through signals (`FuelTank.emptied`, `FuelTank.changed`, `Rover.stalled`,
  `Rover.surface_changed`, `GoalZone.reached`, `GameFlow.run_ended`)
  so later systems (drone, robot arm, shelters) can hook in without edits here.
- Other systems spend fuel through `FuelTank.spend()` and add it through `FuelTank.refuel()`.
- Parts and wear reach the driving only through `Rover.grip_modifier`, `Rover.power_scale` and
  `FuelTank.burn_scale`, all set in one place (`RoverCondition.apply_to_rover()`). Stock parts on a
  healthy rover leave all three at "as tuned", so handling only changes when a part is fitted
  or something is badly worn.
- Carried weight goes through `Rover.set_load(key, kg)` (`&"cargo"`, `&"parts"`).

Levels (F4 cycles region -> route -> test track):

- `levels/region/` is the main scene: a generated region from a seed (procedural map prototype).
  F6 shows the seed and plays another; `-- --seed=KT4-MZ8 --test-scale` on the command line.
  The world curves with the planet (`art/environment/curve.gdshaderinc`, shader globals
  `sb_curve_radius` and `sb_origin`, both 0 outside the region so other levels are unchanged).
  Screenshots: `godot --path game --script res://tools/capture_region.gd -- <out_dir> [seed] [quality]`.
- `levels/route/` is the hand-built Phase 2 leg from Shelter 7 to Shelter 12. Its road
  graph is `data/routes/slice.tres`; the start fuel is on the Route node.
- `levels/test_track/` is the tuning ground. Wear and damage are off there and the cargo hold
  starts empty, so the rover drives exactly as tuned. F4 switches between the two.

Visuals (see the visual pipeline plan):

- The rover cabin is modelled by a script, `art/blender/rover_cabin.py` (Blender 5.2, or `pip install bpy==5.2.*`), which writes `game/art/rover/cabin.glb`. Its materials are in `game/art/rover/materials/` and tile CC0 textures from `game/art/rover/textures/` (fetched and packed by `art/textures/fetch_cabin_textures.py`; sources in `CREDITS.md`). The exterior, tyres and arm come from `art/blender/rover_body.py` (writes `body.glb`, `tire.glb`, `arm.glb`; reuses the cabin script's materials and AO bake). Cabin and exterior screenshots: `godot --path game --script res://tools/capture_cabin.gd -- <out_dir> [quality] [views]`.
- Environment shaders and art live in `game/art/` (`art/environment/` has the shell sky, wet road and shared noise).
- The test track's look is in its `WorldEnvironment` and `levels/test_track/scenery.gd` (hills, tower, bollards, mist; visual only, no collision).
- Screenshots for comparing passes: `godot --path game --script res://tools/capture_shots.gd -- <out_dir> [low|medium|high]` (needs a real renderer, not `--headless`).

Sound:

- Every sound is generated, not recorded: `art/audio/make_sounds.py` (numpy, scipy, numba, soundfile)
  writes the Ogg files in `game/audio/`. The engine is a model of a cross-plane V8 fired one cylinder
  at a time through its exhaust pipes and heard through the cab (`art/audio/sb_engine.py`); the rest
  is in `art/audio/sb_sounds.py`. Change a sound there and regenerate it; loudness in game is set in
  `data/audio.tres`.
- To hear the game without playing it: `godot --path game --write-movie out.avi --fixed-fps 30
  --resolution 960x540 --script res://tools/record_audio_demo.gd -- route|track|all` (needs a real
  renderer: on Linux without a GPU, `xvfb-run` and `--rendering-driver opengl3`).
