# Shellbound

A first-person driving survival game. Keep one sealed rover alive across a roofed-over
planet, scavenge just far enough off the road to keep it running, and climb the one tower
that can call you home.

- Design document: [`docs/shellbound-gdd.md`](docs/shellbound-gdd.md) (original: `docs/shellbound-gdd.docx`)
- Development plan: [Shellbound development plan](https://claude.ai/artifact/YA1wzVTCJZJj5KxhLHJ9gq)
- Playtest notes: [`docs/playtest-notes.md`](docs/playtest-notes.md)

## Running it

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build; C# is not needed).
2. In the Godot Project Manager choose **Import**, and pick `game/project.godot` from this repo.
3. Press **F5** (or the Play button). The first open takes a moment while Godot imports files.

You start on the flat test track: posts every 100 m along the straight ahead, a cone ring
off to the right for cornering, and a rough patch and a ramp off to the left.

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

## Repo layout

| Folder | Holds |
|---|---|
| `game/` | Godot project (open `game/project.godot`) |
| `game/systems/` | One folder per game system: `vehicle`, `camera`, `fuel`, `hud` |
| `game/data/` | Tunable numbers: `rover.tres` (handling), `fuel.tres` (fuel) |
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
