# Systems

One folder per system from the development plan. Phase 1 has:

| Folder | Plan system | What is here |
|---|---|---|
| `vehicle/` | 1. Vehicle physics and handling | `Rover` (VehicleBody3D, forward is +Z), `RoverTuning` resource |
| `camera/` | 2. Cabin camera and controls | `CabinCamera`: first-person look with mouse or right stick |
| `fuel/` | 3. Fuel and range | `FuelTank` (burn, refuel, spend, range estimate), `FuelTuning` resource |
| `hud/` | 4. HUD and game flow | `Hud` (fuel gauge, range, speed, game over), `GameFlow` (run end, restart) |
| `wheel/` | 2. Cabin camera and controls | Racing wheels: `WheelManager` autoload, `WheelProfile`, `WheelForceFeedback`, `WheelSetup` (F1) |

Rules of thumb:

- Tunable numbers go in a Resource in `game/data/`, never as constants in code.
- Systems talk through signals (`FuelTank.emptied`, `FuelTank.changed`, `Rover.stalled`)
  so later systems (drone, robot arm, shelters) can hook in without edits here.
- Other systems spend fuel through `FuelTank.spend()` and add it through `FuelTank.refuel()`.
