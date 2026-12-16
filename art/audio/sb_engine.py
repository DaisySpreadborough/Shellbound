"""The rover's engine: a big, low-revving cross-plane V8 heard from inside the sealed cab.

The sound is built the way a real one happens, one firing at a time:

1. Every cylinder fires in the cross-plane order 1-8-4-3-6-5-7-2. Each firing pushes a
   pressure pulse into the exhaust of its own bank. A cross-plane crank fires each bank
   at uneven intervals (270, 180, 90, 180 degrees), and that unevenness is the V8 burble.
2. Cylinders are not identical (a fixed imbalance that gives the engine its character)
   and no two firings are either (cycle-to-cycle variation, much larger at idle, so the
   idle lopes, with the odd soft, almost-missed beat).
3. Each bank's pulses ring through its own pipe (a waveguide with a reflecting open end)
   and muffler. The two pipes differ in length, so the banks sound different, and the
   pipes' resonances move against the firing harmonics as the revs change.
4. Intake roar, valve-train ticks, a little combustion clatter and the engine's shake
   coming up through the mounts are added.
5. All of it is heard through the cab: highs damped, lows lifted, a cab boom.

Loops hold a whole number of engine cycles, so they repeat seamlessly. The game
crossfades between loops made at several engine speeds, on and off the throttle, and
fine-tunes their pitch to the exact revs. `render_run` makes one-off clips (start-up,
shut-down, previews) with the revs and throttle changing over time.
"""
from __future__ import annotations

import numpy as np
from numba import njit

import sb_dsp as d
from sb_dsp import SR

# Firing order and which bank each cylinder is on (odd = left, even = right).
ORDER = np.array([1, 8, 4, 3, 6, 5, 7, 2])
BANK = np.array([0, 0, 1, 0, 1, 0, 1, 0, 1])  # index by cylinder number

# The engine's personality, shared by every loop so they sound like one engine.
PERSONALITY_SEED = 1971
LOOP_SECONDS = 2.6
IDLE_RPM = 650.0
C_GAS = 480.0  # speed of sound in hot exhaust gas, m/s


def bands():
    """Engine speeds the loops are made at. The game crossfades between neighbours."""
    return [650, 900, 1250, 1700, 2300, 3000, 3800]


def personality():
    r = d.rng(PERSONALITY_SEED)
    return {
        "imbalance": r.normal(0, 0.16, 9),  # per cylinder (index 1..8)
        "timing": r.normal(0, 0.012, 9),    # per cylinder, fraction of a firing gap
        "pipe": [3.6, 4.55],                # main pipe length per bank, metres
        "header": [0.75, 1.03],
    }


def _rpm_frac(rpm):
    return np.clip((np.asarray(rpm, float) - 600.0) / 3200.0, 0, 1)


# --- the firing events --------------------------------------------------------------------

def _events(count, rpm_ev, load_ev, r, pers):
    """Amplitudes and banks of `count` firings, the first being cylinder 1."""
    k = np.arange(count)
    cyl = ORDER[k % 8]
    bank = BANK[cyl]
    rf = _rpm_frac(rpm_ev)
    cv = 0.16 * (1 - rf) ** 1.5 + 0.035
    imb = pers["imbalance"][cyl] * (1.0 - 0.55 * rf)
    a = (1 + imb) * (1 + r.normal(0, 1, count) * cv)
    # The odd weak firing at idle: the lumpy, almost-missing beat of a big V8.
    weak = (rpm_ev < 800) & (r.random(count) < 0.05)
    a = np.where(weak, a * r.uniform(0.35, 0.7, count), a)
    # The right bank breathes a little less freely: its firings land softer, which keeps
    # the uneven per-bank rhythm audible even where the two banks mix.
    a *= np.where(bank == 0, 1.0, 1.0 - 0.32 * (1 - 0.5 * rf))
    # More revs, more gas through the pipes: louder, as a real engine is. Off the
    # throttle the firings are soft puffs.
    a *= (0.22 + 0.78 * load_ev ** 0.8) * (rpm_ev / IDLE_RPM) ** 0.38
    return np.maximum(a, 0.03), bank.astype(np.int64)


def _pulse_shape(rpm_ev, load_ev):
    """Per-firing pulse timing in samples: the valve is open ~110 crank degrees."""
    open_s = 110.0 / (6.0 * rpm_ev)
    decay = open_s * (0.28 + 0.08 * (1 - load_ev)) * SR
    fast = 0.0042 * (IDLE_RPM / rpm_ev) ** 0.5 * (1.25 - 0.25 * load_ev) * SR
    rise = (0.0009 - 0.0006 * load_ev) * SR
    push = 0.35 + 0.25 * (1 - load_ev)
    return rise, fast, decay, push


@njit(cache=True)
def _render_pulses(n, wrap, times, amps, banks, rise, fast, decay, push):
    """Exhaust pressure pulses into two banks: a sharp blowdown crack as the valve opens
    (`fast`), the slower push of the stroke (`decay`, weighted by `push`) and the suck-back
    after it. Times in samples (fractional). With `wrap` the result loops."""
    out = np.zeros((n, 2))
    for k in range(times.shape[0]):
        t0 = times[k]
        i0 = int(np.floor(t0))
        b = banks[k]
        a = amps[k]
        dc = decay[k]
        suck_at = dc * 2.2
        suck_w = dc * 1.1
        suck_amt = 0.22 * (1 + push[k])
        span = int(max(dc * 7, suck_at + suck_w * 3)) + 2
        for j in range(span):
            tau = i0 + j - t0
            if tau < 0:
                continue
            idx = i0 + j
            if wrap:
                idx = idx % n
            elif idx >= n:
                break
            on = 1.0 - np.exp(-tau / rise[k])
            v = on * (np.exp(-tau / fast[k]) + push[k] * np.exp(-tau / dc))
            g = (tau - suck_at) / suck_w
            v -= suck_amt * np.exp(-g * g)
            out[idx, b] += a * v
    return out


@njit(cache=True)
def _windows(n, wrap, starts, widths, amps):
    """Half-sine windows (intake strokes)."""
    out = np.zeros(n)
    for k in range(starts.shape[0]):
        w = widths[k]
        i0 = int(starts[k])
        for j in range(int(w) + 1):
            idx = i0 + j
            if wrap:
                idx = idx % n
            elif idx >= n or idx < 0:
                continue
            out[idx] += amps[k] * np.sin(np.pi * min(j / w, 1.0))
    return out


@njit(cache=True)
def _pipe(x, d1, r1, c1, d2, r2, c2):
    """Two pipe sections, each a delay with an inverting, low-passed reflection at its
    open end (y = x - r * lowpass(y delayed)). Gives the exhaust its resonances."""
    n = x.shape[0]
    y = np.zeros(n)
    z = np.zeros(n)
    s1 = 0.0
    s2 = 0.0
    for i in range(n):
        fb1 = y[i - d1] if i >= d1 else 0.0
        s1 += c1 * (fb1 - s1)
        y[i] = x[i] - r1 * s1
        fb2 = z[i - d2] if i >= d2 else 0.0
        s2 += c2 * (fb2 - s2)
        z[i] = y[i] - r2 * s2
    return z


def _coef(hz):
    return 1 - np.exp(-2 * np.pi * hz / SR)


def cab(x):
    """Heard through the cab walls and floor."""
    x = d.shelf(x, 700, -7.0, high=True)
    x = d.lowpass(x, 5000, 2)
    x = d.shelf(x, 130, 4.5, high=False)
    x = d.peak(x, 56, 3.5, 1.4)   # cab boom
    x = d.peak(x, 165, 2.0, 1.4)
    return d.highpass(x, 24, 2)


def _synth(n, times, rpm_ev, load_ev, load_s, wrap, r):
    """Everything after the firing times are known. load_s is the throttle per sample."""
    pers = personality()

    def run(f, x):
        return d.periodic(f, x) if wrap else f(x)

    amps, banks = _events(len(times), rpm_ev, load_ev, r, pers)
    rise, fast, decay, push = _pulse_shape(rpm_ev, load_ev)
    pulses = _render_pulses(n, wrap, times, amps, banks, rise, fast, decay, push)

    # Exhaust pipes, one per bank, and their mufflers (brighter under load).
    banks_out = []
    for b in range(2):
        d1 = int(2 * pers["header"][b] / C_GAS * SR)
        d2 = int(2 * pers["pipe"][b] / C_GAS * SR)

        def chain(x, d1=d1, d2=d2, b=b):
            y = _pipe(x, d1, 0.45, _coef(2200), d2, 0.62, _coef(700))
            y = d.peak(y, 95 + 22 * b, 4.0, 1.6)   # muffler chambers
            y = d.peak(y, 260, 2.5, 2.0)
            lp = 1800 + 1800 * (np.tile(load_s, len(y) // n) if wrap else load_s)
            y = d.sweep_lowpass(d.sweep_lowpass(y, lp), lp)
            return d.highpass(y, 35, 1)  # the tailpipe radiates the rate of change
        banks_out.append(run(chain, pulses[:, b]))
    ex_l, ex_r = banks_out

    # Intake roar: drawn in on each intake stroke (half a cycle after firing).
    rf = _rpm_frac(rpm_ev)
    gap = 120.0 / rpm_ev / 8 * SR
    intake_env = _windows(n, wrap, times + gap * 4, gap * 1.6, (0.15 + 0.85 * load_ev) * (0.2 + 0.8 * rf))
    rf_mean = float(np.mean(rf))
    intake = run(lambda x: d.bandpass(x, 220 + 300 * rf_mean, 1100 + 900 * rf_mean, 2), d.white(r, n)) * intake_env

    # Valve train: small ticks, two valve closings per firing.
    tick = d.bandpass(d.white(r, 96) * np.exp(-np.arange(96) / 14), 2500, 7000, 2)
    tpos = np.concatenate([times + gap * 0.3, times + gap * 0.8]) + r.normal(0, 3, 2 * len(times))
    tpos = tpos % n if wrap else np.clip(tpos, 0, n - 1)
    ticks = d.scatter(n, tpos, r.uniform(0.6, 1.0, len(tpos)), tick)

    # Combustion clatter: a short metallic knock with each firing, mostly at low revs.
    kl = int(0.012 * SR)
    knock = d.bandpass(d.white(r, kl), 900, 2600, 2) * np.exp(-np.arange(kl) / (0.0035 * SR))
    knock += d.modal_hit(kl, [1650, 2310, 3150], [0.004, 0.003, 0.002], [0.6, 0.4, 0.3], r=r)
    knocks = d.scatter(n, times, amps * (0.4 + 0.6 * load_ev) * (1 - 0.6 * rf), knock)

    # The engine's shake through its mounts and the floor: the felt rumble.
    struct = run(lambda x: d.highpass(d.lowpass(x, 170, 2), 25, 2), pulses[:, 0] + pulses[:, 1])

    # In the cab each bank leans to its side and the other bank crosses over.
    def side(a, b):
        return a * 0.85 + np.roll(b, int(0.0009 * SR)) * 0.25

    mech = (intake * 0.55 + ticks * 0.05 + knocks * 0.10) * (0.6 + 0.4 * load_s)
    st = np.stack([side(ex_l, ex_r) + mech + struct * 0.6,
                   side(ex_r, ex_l) + mech * 0.92 + struct * 0.6], 1)
    return run(cab, st)


def loop_length(rpm: float, seconds: float | None = None):
    """Whole engine cycles in about `seconds`, and the loop's length in samples. Idle
    loops are longer: you sit and listen to an idle, and its lope mustn't repeat audibly."""
    if seconds is None:
        seconds = 6.0 if rpm < 1000 else LOOP_SECONDS
    cycle = 120.0 / rpm
    cycles = max(int(round(seconds / cycle)), 1)
    return cycles, int(round(cycles * cycle * SR))


def render(rpm: float, load: float, seed: int = 0) -> np.ndarray:
    """One seamless loop (stereo, SR) of the engine at `rpm`, throttle `load` 0..1, as
    heard in the cab. Not normalised: loudness follows revs and load."""
    # The same seed on and off load: the game blends the two, and they must fire in step.
    r = d.rng(seed * 7919 + int(rpm) * 3)
    cycles, n = loop_length(rpm)
    gap = n / cycles / 8
    pers = personality()
    k = np.arange(cycles * 8)
    jitter = r.normal(0, 1, len(k)) * (0.012 + 0.03 * (1 - _rpm_frac(rpm))) + pers["timing"][ORDER[k % 8]]
    times = ((k + jitter) * gap) % n
    m = len(k)
    return _synth(n, times, np.full(m, float(rpm)), np.full(m, float(load)), np.full(n, float(load)), True, r)


def render_run(rpm_curve: np.ndarray, load_curve: np.ndarray, seed: int = 0) -> np.ndarray:
    """A one-off clip with revs and throttle given per sample (0 rpm = stopped)."""
    r = d.rng(seed)
    n = len(rpm_curve)
    pers = personality()
    phase = np.cumsum(np.maximum(rpm_curve, 0) / 120.0 * 8 / SR)  # firings so far
    count = int(phase[-1])
    k = np.arange(1, count + 1)
    idx = np.minimum(np.searchsorted(phase, k), n - 1)
    rpm_ev = np.maximum(rpm_curve[idx], 60.0)
    load_ev = load_curve[idx]
    gap = 120.0 / rpm_ev / 8 * SR
    times = idx + (r.normal(0, 1, count) * (0.012 + 0.03 * (1 - _rpm_frac(rpm_ev)))
                   + pers["timing"][ORDER[(k - 1) % 8]]) * gap
    times = np.clip(times, 0, n - 1)
    return _synth(n, times, rpm_ev, load_ev, load_curve, False, r)


# --- the rest of the drivetrain -------------------------------------------------------------

def turbo_whine(seconds=2.0, seed=5) -> np.ndarray:
    """The turbo spinning up: a narrow whistle and its blade tone. Pitched in game."""
    r = d.rng(seed)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    f = round(2200.0 * seconds) / seconds
    tone = np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * 2 * f * t + 1.0)
    air = d.periodic(lambda x: d.bandpass(x, 1500, 4200, 2), d.white(r, n))
    wob = 1 + 0.12 * d.periodic_smooth_random(r, n, 9)
    y = tone * 0.35 * wob + air * 0.5
    return d.periodic(lambda x: d.shelf(d.lowpass(x, 6000, 2), 1000, -6, True), y)


def gear_whine(seconds=2.0, seed=6) -> np.ndarray:
    """Transfer box and diffs singing with road speed. Pitched in game."""
    r = d.rng(seed)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f, a in [(420, 1.0), (840, 0.35), (630, 0.25), (1260, 0.12)]:
        f = round(f * seconds) / seconds
        y += a * np.sin(2 * np.pi * f * t + r.uniform(0, 6))
    y *= 1 + 0.25 * d.periodic_smooth_random(r, n, 7)
    y += 0.3 * d.periodic(lambda x: d.bandpass(x, 300, 1400, 2), d.white(r, n))
    return d.periodic(lambda x: d.shelf(x, 800, -6, True), y)


def starter_and_catch(seed=11) -> tuple[np.ndarray, float]:
    """Turning the key: the starter grinds the engine over, it catches, flares and
    settles to idle. Returns the clip and the time (s) at which it is idling steadily
    (where the game's idle loops take over)."""
    r = d.rng(seed)
    crank_s, catch_s, settle_s = 1.15, 0.3, 1.6
    n = int((crank_s + catch_s + settle_s + 0.6) * SR)
    t = np.arange(n) / SR
    after = t - crank_s
    rpm = np.where(t < crank_s, 150 + 40 * np.sin(np.minimum(t / crank_s, 1) * np.pi * 0.5),
                   np.where(after < catch_s, 190 + (1250 - 190) * np.clip(after / catch_s, 0, 1) ** 1.5,
                            650 + 600 * np.exp(-(after - catch_s) / 0.38)))
    load = np.where(t < crank_s, 0.05, np.where(after < catch_s + 0.1, 0.9, 0.0))
    load = d.lowpass(load, 8, 1)
    eng = render_run(rpm, load, seed)
    # While cranking only compression pulses come through, weakly.
    eng *= d.lowpass(np.where(t < crank_s, 0.35, 1.0), 20, 1)[:, None]
    # The starter motor: a geared whine that sags on each compression stroke.
    crank_phase = np.cumsum(np.where(t < crank_s, rpm, 0) / 60 * 4 / SR)
    sag = 0.5 + 0.5 * np.cos(2 * np.pi * crank_phase)
    f = 260 + 60 * np.clip(t / 0.25, 0, 1) - 40 * sag
    ph = np.cumsum(2 * np.pi * f / SR)
    mot = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.3 * np.sin(3.02 * ph) + 0.4 * d.bandpass(d.white(r, n), 800, 3000)
    mot *= np.clip(t / 0.03, 0, 1) * np.clip((crank_s + 0.12 - t) / 0.12, 0, 1) * (0.7 + 0.3 * sag)
    mot = cab(np.stack([mot, mot], 1)) * 0.2
    # The solenoid's clack at the very start.
    cn = int(0.08 * SR)
    clack = d.modal_hit(cn, [740, 1610, 2900], [0.02, 0.012, 0.006], [1, 0.6, 0.4], r=r)
    clack += d.highpass(d.white(r, cn), 1500) * np.exp(-np.arange(cn) / (0.004 * SR)) * 0.6
    out = eng + mot
    out[:cn] += (clack * 0.25)[:, None]
    return out, crank_s + catch_s + settle_s


def shutdown(seed=12) -> np.ndarray:
    """Switching off (or running dry): the revs die over a few lumpy turns, the engine
    rocks on its mounts with a thump, then the hot metal ticks as it cools."""
    r = d.rng(seed)
    n = int(6.5 * SR)
    t = np.arange(n) / SR
    rpm = np.where(t < 0.85, np.maximum(650 * np.clip(1 - t / 0.85, 0, 1) ** 1.3, 70), 0)
    eng = render_run(rpm, np.zeros(n) + 0.02, seed)
    eng *= np.clip((0.95 - t) / 0.25, 0, 1)[:, None]
    # The rock back on the mounts.
    thump_n = int(0.6 * SR)
    tt = np.arange(thump_n) / SR
    thump = np.sin(2 * np.pi * (48 * tt - 14 * tt * tt)) * np.exp(-tt / 0.12)
    thump += 0.25 * d.modal_hit(thump_n, [210, 470, 980], [0.12, 0.08, 0.05], [1, 0.6, 0.3], r=r)
    at = int(0.86 * SR)
    eng[at:at + thump_n] += cab(np.stack([thump, thump], 1)) * 0.6
    # Cooling ticks: the exhaust contracting, sparse, slowing down.
    ticks = np.zeros(n)
    tk = 1.4
    L = int(0.03 * SR)
    while tk < 6.2:
        f = r.uniform(2600, 5200)
        g = d.modal_hit(L, [f, f * 1.47], [0.006, 0.003], [1, 0.4], r=r)
        i = int(tk * SR)
        ticks[i:i + L] += g * r.uniform(0.3, 1.0)
        tk += r.uniform(0.25, 1.1) * (1 + (tk - 1.4) * 0.3)
    ticks = d.lowpass(ticks, 4000) * 0.05
    eng += np.stack([ticks * 0.8, ticks], 1)
    return eng


def blowoff(seed=13) -> np.ndarray:
    """The turbo's wastegate dumping boost when the throttle shuts: a soft pssh."""
    r = d.rng(seed)
    n = int(0.7 * SR)
    t = np.arange(n) / SR
    env = np.clip(t / 0.01, 0, 1) * np.exp(-t / 0.13)
    y = d.bandpass(d.white(r, n), 900, 5500) * env
    y = d.sweep_lowpass(y, 6000 * np.exp(-t / 0.3) + 800)
    return cab(d.stereo_spread(y, r, 0.4)) * 0.8
