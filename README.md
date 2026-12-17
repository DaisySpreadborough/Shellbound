# Shellbound

A first-person driving survival game. Keep one sealed rover alive across a roofed-over
planet, scavenge just far enough off the road to keep it running, and climb the one tower
that can call you home.

- Design document: [`docs/shellbound-gdd.md`](docs/shellbound-gdd.md) (original: `docs/shellbound-gdd.docx`)
- Development plan: [Shellbound development plan](https://claude.ai/artifact/YA1wzVTCJZJj5KxhLHJ9gq)
- Playtest notes: [`docs/playtest-notes.md`](docs/playtest-notes.md)
- Racing wheels and force feedback: [`docs/racing-wheels.md`](docs/racing-wheels.md)

## Running it

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build; C# is not needed).
2. In the Godot Project Manager choose **Import**, and pick `game/project.godot` from this repo.
3. Press **F5** (or the Play button). The first open takes a moment while Godot imports files.

After pulling new code, open the project in the editor once before playing (or run
`godot --path game --import`). Godot only learns about new scripts when it rescans the
project; until then they fail to load, and the rover won't respond to any controls. The
game checks for this at startup and tells you if a rescan is needed.

You start on the flat test track: posts every 100 m along the straight ahead, a cone ring
off to the right for cornering, and a rough patch and a ramp off to the left.

Past the track's east side is the terrain area for testing the rover's handling: a rocky
hill road up a 22 m hill, 15°, 22° and 30° ramps, moguls, a side slope (15° and 25°), a
boulder field, logs to climb, and a tip ramp: a wedge under the left wheels only that leans
the rover over until it rolls (past about 55-65° of lean). A wide frozen lake sits beside the
ice sheet on the road, for practising wheelspin, locked-wheel slides and handbrake turns.
Press F2 (gamepad: Back) to jump between the start, the terrain area, the hill road, the tip
ramp, the road ice and the frozen lake.

Tires can break loose. Ask for more drive or braking than the ground can take and they spin
or lock up (the traction lamp says WHEELSPIN or WHEELS LOCKED). On ice the rover gets up
to speed easily but is hard to stop or steer: turning in swings the tail out, steering
against the slide holds a drift, holding full lock spins you round, and locked wheels don't
steer. If the rover rolls over, press T
(gamepad: Y) to winch it back onto its wheels.

## Controls

| Action | Keyboard and mouse | Gamepad |
|---|---|---|
| Accelerate | W or Up | Right trigger |
| Brake, then reverse | S or Down | Left trigger |
| Steer | A / D or Left / Right | Left stick |
| Handbrake | Space | A (south button) |
| Look around | Click to capture the mouse, then move it; Esc frees it | Right stick |
| Recentre view | C | Right stick click |
| Restart | R | Start |
| Jump to next test spot | F2 | Back |
| Right a rolled rover | T | Y (north button) |
| Fire the flare (the roof crane carries the rover back to the last shelter) | L | D-pad down |
| Wheel setup | F1 | |
| Mute sound | M | |

Racing wheels (a Logitech G27 or any other) work too, with force feedback. Plug the wheel in
before starting the game, then press F1 once to set it up. See
[`docs/racing-wheels.md`](docs/racing-wheels.md).

## Repo layout

| Folder | Holds |
|---|---|
| `game/` | Godot project (open `game/project.godot`) |
| `game/systems/` | One folder per game system: `vehicle`, `camera`, `fuel`, `hud`, `wheel` |
| `game/data/` | Tunable numbers: `rover.tres` (handling), `fuel.tres` (fuel), `force_feedback.tres`, wheel profiles in `wheels/` |
| `game/addons/shellbound_wheels/` | Force feedback plugin (prebuilt for Windows and Linux) |
| `native/` | Source and build script for that plugin |
| `game/levels/` | Playable scenes; `test_track` is the Phase 1 track |
| `game/tests/` | Headless checks |
| `art/` | Source art and concept images |
| `docs/` | Design document, playtest notes |

## Checking it works without the editor

```
godot --headless --path game --script res://tests/smoke_test.gd
```

This drives the rover with scripted input and checks that it moves, steers, brakes, burns
fuel, estimates range, and ends the run when the tank is empty. It prints
`SMOKE TEST PASSED` and exits 0 on success.

```
godot --headless --path game --script res://tests/wheel_test.gd
```

This drives the rover from a virtual racing wheel and checks the profile maths, force
feedback output, gamepad binding isolation and the F1 setup screen.

```
godot --headless --path game --script res://tests/terrain_test.gd
```

This drives the rover up the rocky hill road and the three ramps and checks it climbs them
without rolling over.

```
godot --headless --path game --script res://tests/effects_test.gd
```

This checks the placeholder sound and effects: the generated loops, engine revs and gear
shifts, road noise, wind, tyre squeal, dust, the thud and camera jolt on a hard landing,
and that pause holds the sound and M mutes it.

```
godot --headless --path game --script res://tests/run_test.gd
```

This checks the run loop on a generated region: salvage caches in the plan, the run kit
(one flare, the 45 L tank), salvage that stays taken, buying a bigger tank at a shelter,
the flare and the roof crane carrying the rover back to the last shelter, and running dry
with no flare (the cold, the drone marking the nearest depot, the end, a new seed next).

```
godot --headless --path game --script res://tests/dressing_test.gd
```

This checks the roadside work sites: the robot and equipment models, sites kept off the
roads, pads and container stacks, and a robot that walks between jobs, stays on its site,
keeps out of the rover's way and stops to watch the rover with brighter eyes.

```
godot --headless --path game --script res://tests/handling_test.gd
```

This checks tire slip and rollovers: wheelspin, locked wheels and a handbrake slide on the
frozen lake, grip on dirt, no rollover from a hard keyboard turn at speed, going over on the
tip ramp, and winching the rover back upright.
