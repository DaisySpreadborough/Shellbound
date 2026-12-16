"""Generate every Shellbound sound into game/audio/ as Ogg Vorbis.

    pip install numpy scipy numba soundfile
    python art/audio/make_sounds.py            # everything (about two minutes)
    python art/audio/make_sounds.py engine     # only the groups named

Nothing is recorded: each sound is synthesised from a model of what makes it (see
sb_engine.py for the engine, sb_sounds.py for the rest), so it can be re-tuned here and
regenerated. The game reads the files by name through SoundBank
(game/systems/audio/sound_bank.gd); if you change the engine's band list, change
SoundBank.ENGINE_BANDS to match.
"""
from __future__ import annotations

import os
import sys
import time

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import sb_dsp as d  # noqa: E402
import sb_engine as eng  # noqa: E402
import sb_sounds as s  # noqa: E402

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "audio"))
RATE = 44100


def write(group: str, name: str, x: np.ndarray, loop: bool = False):
    path = os.path.join(OUT, group, name + ".ogg")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    y = d.resample_loop(x, d.SR, RATE) if loop else d.resample(x, d.SR, RATE)
    peak = d.peak_abs(y)
    if peak > 0.99:
        print(f"  ! {name} peaked at {peak:.2f}, scaled down")
        y = y * (0.99 / peak)
    ch = 1 if y.ndim == 1 else y.shape[1]
    # Written in blocks: libsndfile's Vorbis encoder crashes on very large single writes.
    with sf.SoundFile(path, "w", RATE, ch, format="OGG", subtype="VORBIS") as f:
        for i in range(0, len(y), 8192):
            f.write(y[i:i + 8192].astype(np.float32))
    print(f"  {group}/{name}.ogg  {len(y) / RATE:5.2f} s  {'stereo' if ch == 2 else 'mono  '}  "
          f"peak {d.db(peak):6.1f} dB  rms {d.db(d.rms(y)):6.1f} dB{'  loop' if loop else ''}")


def engine():
    # All loops share one gain, so the bands keep their natural balance: louder with revs
    # and throttle, as the engine model makes them.
    loops = {}
    for rpm in eng.bands():
        for load, tag in [(1.0, "on"), (0.0, "off")]:
            loops[f"engine_{rpm}_{tag}"] = eng.render(rpm, load)
    gain = 0.92 / max(d.peak_abs(x) for x in loops.values())
    for name, x in loops.items():
        write("engine", name, x * gain, loop=True)
    start, idle_at = eng.starter_and_catch()
    write("engine", "engine_start", d.fade(start * gain, 0.0, 0.5))  # the idle loops take over
    print(f"    (start clip reaches steady idle at {idle_at:.2f} s)")
    write("engine", "engine_stop", eng.shutdown() * gain)
    write("engine", "turbo", s._norm(eng.turbo_whine()), loop=True)
    write("engine", "blowoff", s._norm(eng.blowoff(), 0.8))
    write("engine", "gear_whine", s._norm(eng.gear_whine()), loop=True)
    for i in range(3):
        write("engine", f"shift_{i + 1}", s.shift(300 + i))


def vehicle():
    write("vehicle", "roll_paved", s.roll_paved(), loop=True)
    write("vehicle", "roll_loose", s.roll_loose(), loop=True)
    write("vehicle", "roll_ice", s.roll_ice(), loop=True)
    for i in range(2):
        write("vehicle", f"road_joint_{i + 1}", s.road_joint(24 + i))
    write("vehicle", "skid_squeal", s.skid_squeal(), loop=True)
    write("vehicle", "skid_scrub", s.skid_scrub(), loop=True)
    write("vehicle", "skid_ice", s.skid_ice(), loop=True)
    write("vehicle", "wind_hull", s.wind_hull(), loop=True)
    write("vehicle", "wind_whistle", s.wind_whistle(), loop=True)
    write("vehicle", "rattle", s.rattle(), loop=True)
    for i in range(5):
        write("vehicle", f"creak_{i + 1}", s.creak(500 + i))
    for i in range(4):
        write("vehicle", f"clunk_{i + 1}", s.clunk(520 + i))
    for i in range(3):
        write("vehicle", f"impact_heavy_{i + 1}", s.impact(540 + i, True))
        write("vehicle", f"impact_light_{i + 1}", s.impact(550 + i, False))


def cabin():
    write("cabin", "cabin_air", s.cabin_air(), loop=True)
    for i in range(4):
        write("cabin", f"transponder_{i + 1}", s.transponder(600 + i))
    write("cabin", "dash_alert", s.dash_alert())


def machines():
    write("machines", "servo", s.servo(), loop=True)
    for i in range(3):
        write("machines", f"arm_clunk_{i + 1}", s.arm_clunk(700 + i))
    write("machines", "airlock_open", s.airlock(True))
    write("machines", "airlock_close", s.airlock(False))
    write("machines", "drone_rotors", s.drone_rotors(), loop=True)
    write("machines", "fuel_pump", s.fuel_pump(), loop=True)


def world():
    write("world", "world_bed", s.world_bed(), loop=True)
    write("world", "shelter_bed", s.shelter_bed(), loop=True)
    write("world", "tower_hum", s.tower_hum(), loop=True)
    for i in range(6):
        write("world", f"groan_{i + 1}", s.groan(800 + i))
    for i in range(4):
        write("world", f"boom_{i + 1}", s.boom(820 + i))
    for i in range(4):
        write("world", f"clank_{i + 1}", s.clank(840 + i))
    for i in range(3):
        write("world", f"howl_{i + 1}", s.howl(860 + i))
    for i in range(3):
        write("world", f"machine_{i + 1}", s.machine(880 + i))
    for i in range(4):
        write("world", f"ice_crack_{i + 1}", s.ice_crack(900 + i))


GROUPS = {"engine": engine, "vehicle": vehicle, "cabin": cabin, "machines": machines, "world": world}

if __name__ == "__main__":
    wanted = sys.argv[1:] or list(GROUPS)
    for g in wanted:
        t = time.time()
        print(g)
        GROUPS[g]()
        print(f"  ({time.time() - t:.1f} s)")
