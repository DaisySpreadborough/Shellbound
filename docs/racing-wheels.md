# Racing wheels and force feedback

Shellbound works with racing wheels (tested in code against a Logitech G27 layout; any wheel
that Windows sees as a game controller should work after the setup screen). Force feedback
comes from a small plugin, `game/addons/shellbound_wheels`, because Godot 4.8 has no force
feedback API of its own.

## Getting a Logitech G27 ready on Windows

1. Install **Logitech Gaming Software** (LGS). G HUB doesn't support the G27. Without LGS,
   Windows runs the G27 in a compatibility mode (200° of rotation, combined pedals) and
   force feedback may not work.
2. In LGS, set the wheel's **rotation to 900°** and leave **"Report combined pedals"
   unticked**. Leave "Allow game to adjust settings" ticked.
3. Make sure LGS is **running** (its icon is in the system tray) whenever you play. Having it
   installed isn't enough.
4. Plug the wheel in **before** starting the game (or pressing F5 in Godot). The plugin takes
   the wheel over at startup so it can drive force feedback. A wheel plugged in later still
   steers, but without force feedback until you restart.

## First run: the setup screen

Press **F1** in the game. It walks you through:

1. Centring the wheel with your feet off the pedals.
2. Turning to full left, then full right.
3. Pressing the accelerator, then the brake.
4. Picking a wheel button for the handbrake (or skipping).
5. A force feedback test: the game pushes the wheel left for a second and asks which way it
   went, so the force direction is right for your wheel.
6. Setting force feedback strength.

The result is saved per wheel in Godot's user folder (`user://wheels/`), so you only do it
once. The G27 has a built-in starting profile, so it should drive before setup too, but run
setup once anyway to confirm the pedals and force direction.

The keyboard and gamepad keep working alongside the wheel.

## What you feel

| Force | Comes from |
|---|---|
| Pull toward the direction of travel | Front tire slip angle. It builds as you corner and goes light when the front tires lose grip. |
| Return to centre | Steering angle, growing with speed. |
| Light centring spring | Only when parked or crawling. |
| Steering weight | A damper, much heavier when the engine dies (no power steering). |
| Road rumble | Suspension movement: the rough patch on the test track. |
| Jolts | Sudden hits and hard landings. |

All of these are tuned in `game/data/force_feedback.tres`. Per-wheel strength is on the setup
screen.

## How it works

- `native/shellbound_wheels/` is a GDExtension that opens wheels with its own copy of SDL3
  and uses SDL's haptic API (DirectInput force feedback on Windows, evdev on Linux).
- DirectInput force feedback needs exclusive access to the wheel, so at startup the plugin
  asks Godot's own joypad driver to skip wheels it has claimed.
- `game/systems/wheel/` holds the game side: `WheelManager` (autoload) finds the wheel and
  applies its profile, `WheelForceFeedback` works out the forces, `WheelSetup` is the F1
  screen, and `WheelProfile` is the saved mapping.
- If the plugin isn't there (or fails to load), Godot reads the wheel itself as a joystick.
  Steering and pedals still work through the same profiles; only force feedback is lost. Its
  axes are kept out of the gamepad bindings so resting pedals don't hold the throttle.

## If force feedback stays off

The F1 setup screen says why when force feedback is off, and Godot's Output panel prints a
`WheelManager:` line with the reason and the list of controllers the plugin can see.

- "The plugin can't see this wheel": start Logitech Gaming Software, unplug and replug the
  wheel, then restart the game.
- "The plugin didn't load": check `game/addons/shellbound_wheels/bin/` has the `.dll`.
- The first Windows build of the plugin (December 2026) was missing DirectInput, so it never
  saw any wheel. If you copied the project before that fix, replace the `.dll` in
  `game/addons/shellbound_wheels/bin/` with the current one.

## Known limits

- Built and tested headless in a cloud container with a virtual wheel. It has **not yet been
  tried on a real wheel**, so the force directions and strengths may need the setup screen's
  test and some tuning.
- Plugin binaries are for 64-bit Windows and Linux, debug builds only (the editor and debug
  exports). A release export runs without force feedback until release binaries are built
  (`TARGET=template_release native/build.sh`).
- Built-in profile: Logitech G27 only. Every other wheel goes through the F1 setup screen.
