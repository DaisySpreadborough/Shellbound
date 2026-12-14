# Native code

## shellbound_wheels

A GDExtension that gives Godot racing wheel force feedback through SDL3's haptic API.
The game side is in `game/systems/wheel/`; player-facing notes are in
[`docs/racing-wheels.md`](../docs/racing-wheels.md).

Prebuilt binaries are committed in `game/addons/shellbound_wheels/bin/`, so nobody needs a
C++ toolchain to run the game. Rebuild them after changing anything under `shellbound_wheels/src/`:

```
native/build.sh                            # debug builds, Windows + Linux
TARGET=template_release native/build.sh    # release builds (add them to the .gdextension file)
```

The script downloads godot-cpp (`godot-4.5-stable`) and SDL (`release-3.4.22`) into
`native/.deps/`, builds a small static SDL3 (joystick and haptic only), and cross-compiles
the Windows DLL with MinGW. It runs on Linux or WSL.

Things worth knowing before changing it:

- The extension starts SDL at Godot's CORE init level, before Godot opens joypads, and sets
  `SDL_JOYSTICK_BLACKLIST_DEVICES` so Godot's own (statically linked) SDL skips the wheels it
  found. DirectInput force feedback needs exclusive access, so both can't hold the wheel.
- On Windows our SDL reads wheels through DirectInput only (Raw Input, WGI, XInput and HIDAPI
  off). Raw Input allows one listener per process and Godot needs it for gamepads.
- No Godot types in static storage: they would be constructed before godot-cpp is ready.
- `debug_*` methods attach an SDL virtual wheel; `game/tests/wheel_test.gd` uses them.
- The binaries statically include SDL3 (zlib licence) and godot-cpp (MIT).
