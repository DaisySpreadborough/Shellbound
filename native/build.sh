#!/usr/bin/env bash
# Builds the shellbound_wheels GDExtension for Windows (cross-compiled with MinGW) and Linux.
# Output goes to game/addons/shellbound_wheels/bin/. Needs: git, cmake, scons, g++,
# and x86_64-w64-mingw32-g++ (Ubuntu: apt install g++-mingw-w64-x86-64-posix cmake; pip install scons).
#   native/build.sh              # debug builds for both platforms
#   TARGET=template_release native/build.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEPS="${DEPS:-$HERE/.deps}"
TARGET="${TARGET:-template_debug}"
GODOT_CPP_TAG="godot-4.5-stable"   # godot-cpp builds for 4.5 load in 4.5 and later
SDL_TAG="release-3.4.22"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$DEPS"
[ -d "$DEPS/godot-cpp" ] || git clone -q --depth 1 --branch "$GODOT_CPP_TAG" https://github.com/godotengine/godot-cpp "$DEPS/godot-cpp"
[ -d "$DEPS/SDL" ] || git clone -q --depth 1 --branch "$SDL_TAG" https://github.com/libsdl-org/SDL "$DEPS/SDL"

# A small static SDL3: joystick and haptic only, no video or audio.
SDL_OPTS=(-DCMAKE_BUILD_TYPE=Release -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF
  -DSDL_EXAMPLES=OFF -DSDL_VIDEO=OFF -DSDL_AUDIO=OFF -DSDL_RENDER=OFF -DSDL_GPU=OFF -DSDL_CAMERA=OFF
  -DSDL_DIALOG=OFF -DSDL_TRAY=OFF -DSDL_POWER=OFF -DSDL_JOYSTICK=ON -DSDL_HAPTIC=ON -DSDL_HIDAPI=ON
  -DSDL_SENSOR=ON -DSDL_UNIX_CONSOLE_BUILD=ON -DSDL_DISABLE_INSTALL_DOCS=ON -DCMAKE_POSITION_INDEPENDENT_CODE=ON)

build_sdl() { # name, extra cmake args...
  local name="$1"; shift
  if [ ! -f "$DEPS/sdl-$name-install/lib/libSDL3.a" ]; then
    cmake -S "$DEPS/SDL" -B "$DEPS/sdl-$name" -G "Unix Makefiles" "${SDL_OPTS[@]}" \
      -DCMAKE_INSTALL_PREFIX="$DEPS/sdl-$name-install" "$@"
    cmake --build "$DEPS/sdl-$name" -j"$JOBS"
    cmake --install "$DEPS/sdl-$name"
  fi
}

build_sdl linux -DCMAKE_C_FLAGS="-fPIC -fvisibility=hidden"
# SDL only probes for dinput.h when its audio or video module is on. Without DirectInput
# the Windows build finds no wheels and has no force feedback at all, so force it.
build_sdl windows -DCMAKE_TOOLCHAIN_FILE="$DEPS/SDL/build-scripts/cmake-toolchain-mingw64-x86_64.cmake" -DHAVE_DINPUT_H=1

cd "$HERE/shellbound_wheels"
scons -j"$JOBS" platform=linux target="$TARGET" godot_cpp="$DEPS/godot-cpp" sdl_prefix="$DEPS/sdl-linux-install"
scons -j"$JOBS" platform=windows use_mingw=yes target="$TARGET" godot_cpp="$DEPS/godot-cpp" sdl_prefix="$DEPS/sdl-windows-install"
echo "Built into game/addons/shellbound_wheels/bin/"
