# Systems

One folder per system from the development plan. Phase 1 has:

| Folder | Plan system | What is here |
|---|---|---|
| `vehicle/` | 1. Vehicle physics and handling | `Rover` (VehicleBody3D, forward is +Z, `cargo_kg`), `RoverTuning`, `SurfaceType` (grip, drag, fuel per ground type) |
| `camera/` | 2. Cabin camera and controls | `CabinCamera`: first-person look with mouse or right stick, Q/E glance |
| `fuel/` | 3. Fuel and range | `FuelTank` (burn by throttle, surface and cargo; refuel, spend, range estimate), `FuelTuning` |
| `hud/` | 4. HUD and game flow | `Hud` (gauge, range, traction lamp, goal distance, prompts, pause, end screens), `GameFlow` (pause, win, lose, restart), `GoalZone` (beacon the rover drives into) |
| `wheel/` | 2. Cabin camera and controls | Racing wheels: `WheelManager` autoload, `WheelProfile`, `WheelForceFeedback`, `WheelSetup` (F1) |

Rules of thumb:

- Tunable numbers go in a Resource in `game/data/`, never as constants in code.
- Ground surfaces: set a StaticBody3D's `surface` metadata to a `SurfaceType` from
  `game/data/surfaces/`. Untagged ground uses `RoverTuning.default_surface` (dirt).
- Systems talk through signals (`FuelTank.emptied`, `FuelTank.changed`, `Rover.stalled`,
  `Rover.surface_changed`, `GoalZone.reached`, `GameFlow.run_ended`)
  so later systems (drone, robot arm, shelters) can hook in without edits here.
- Other systems spend fuel through `FuelTank.spend()` and add it through `FuelTank.refuel()`.
