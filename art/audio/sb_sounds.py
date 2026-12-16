"""Everything except the engine: tyres, wind, the body, the cab, the arm, and the world.

Most sounds are heard from inside the sealed cab, so outside sounds pass through
`through_hull` (muffled, lows kept). The world's sounds are built huge and far away:
long, dark reverb tails, lows that carry, highs lost to distance.
"""
from __future__ import annotations

import numpy as np
from numba import njit

import sb_dsp as d
from sb_dsp import SR


def through_hull(x, amount=1.0):
    """An outside sound heard through the sealed hull."""
    x = d.shelf(x, 500, -12.0 * amount, high=True)
    x = d.lowpass(x, 6000 - 2500 * amount, 2)
    return d.shelf(x, 120, 2.0 * amount, high=False)


def far(x, metres: float):
    """Air eats the highs of distant sounds."""
    cutoff = float(np.clip(9000 / (1 + metres / 120), 250, 9000))
    return d.lowpass(d.lowpass(x, cutoff, 2), cutoff * 1.5, 2)


def _norm(x, peak=0.9):
    return x * (peak / (d.peak_abs(x) + 1e-9))


def _len(s):
    return int(s * SR)


# ---------------------------------------------------------------------------------------
# Tyres on the ground (mono loops, pitched with speed in game)
# ---------------------------------------------------------------------------------------

def roll_paved(seconds=4.0, seed=21):
    """Tyres on concrete: a broad roar with the tread's hum and the aggregate's fizz."""
    r = d.rng(seed)
    n = _len(seconds)
    roar = d.pink(r, n + SR)
    roar = d.bandpass(roar, 70, 1100, 2)
    roar = d.peak(roar, 125, 5, 1.3)   # the tyres' air cavity
    roar = d.peak(roar, 820, 4, 1.8)   # tread blocks pumping air
    # Tread pattern: blocks striking the road at a few hundred hertz, a little irregular.
    t = np.arange(n + SR) / SR
    ph = 2 * np.pi * 190 * t + 0.6 * np.cumsum(d.lowpass(d.white(r, n + SR), 3, 1)) / SR * 40
    tread = (np.sin(ph) + 0.4 * np.sin(2 * ph + 0.3)) * 0.18
    fizz = d.highpass(d.white(r, n + SR), 2500, 2) * 0.12
    rumble = d.lowpass(d.brown(r, n + SR), 90, 2) * 0.9
    y = roar + tread + fizz + rumble
    y *= 1 + 0.2 * d.smooth_random(r, n + SR, 2.5)
    return _norm(through_hull(d.crossfade_loop(y, n), 0.8))


@njit(cache=True)
def _gravel(n, rate, seed):
    """Stones crunching and popping under the tyres: a dense random rain of tiny clicks
    with the odd larger one."""
    np.random.seed(seed)
    out = np.zeros(n)
    i = 0
    while i < n:
        i += int(np.random.exponential(44100.0 / rate)) + 1
        if i >= n:
            break
        big = np.random.random() < 0.04
        amp = np.random.random() ** 2 * (3.0 if big else 1.0)
        L = 60 if not big else 260
        f = 1500.0 + np.random.random() * 3500.0 if not big else 700.0 + np.random.random() * 1500.0
        ph = np.random.random() * 6.28
        for j in range(L):
            if i + j >= n:
                break
            out[i + j] += amp * np.sin(ph + 6.2832 * f * j / 44100.0) * np.exp(-j / (L * 0.25))
    return out


def roll_loose(seconds=4.0, seed=22):
    """Tyres on dirt and gravel: crunching, stones popping, the odd one pinging off the
    underbody, over a deep rumble."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + SR
    crunch = d.bandpass(_gravel(m, 1800, seed), 250, 6000, 2)
    grit_env = 0.6 + 0.4 * np.abs(d.smooth_random(r, m, 9))
    crunch *= grit_env
    rumble = d.lowpass(d.brown(r, m), 110, 2) * 1.2 * (1 + 0.35 * d.smooth_random(r, m, 6))
    body = d.bandpass(d.pink(r, m), 90, 700, 2) * 0.55
    # Stones flicked up against the underbody: bright pings, a few a second.
    pings = np.zeros(m)
    k = 0.1
    while k < m / SR - 0.2:
        L = _len(0.09)
        f = r.uniform(1800, 4200)
        g = d.modal_hit(L, [f, f * 1.53, f * 2.31], [0.02, 0.012, 0.008], [1, 0.5, 0.3], r=r)
        i = int(k * SR)
        pings[i:i + L] += g * r.uniform(0.2, 1.0) ** 2
        k += r.exponential(0.45)
    y = crunch * 0.32 + rumble + body + pings * 0.10
    return _norm(through_hull(d.crossfade_loop(y, n), 0.75))


def roll_ice(seconds=5.0, seed=23):
    """Tyres on ice: smooth and quiet, a glassy hiss, small squeaks and crackles."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + SR
    hum = d.bandpass(d.pink(r, m), 60, 400, 2) * 0.55
    hiss = d.bandpass(d.white(r, m), 1800, 7000, 2) * 0.22 * (1 + 0.4 * d.smooth_random(r, m, 3))
    crackle = d.bandpass(_gravel(m, 90, seed + 1), 2000, 8000, 2) * 0.25
    squeaks = np.zeros(m)
    k = 0.2
    while k < m / SR - 0.3:
        L = _len(r.uniform(0.04, 0.12))
        tt = np.arange(L) / SR
        f0 = r.uniform(900, 1800)
        s = np.sin(2 * np.pi * (f0 * tt + r.uniform(-1, 1) * 2500 * tt * tt))
        s *= np.sin(np.pi * tt / tt[-1]) ** 2
        i = int(k * SR)
        squeaks[i:i + L] += s * r.uniform(0.1, 0.4)
        k += r.exponential(0.9)
    y = hum + hiss + crackle + squeaks * 0.25
    return _norm(through_hull(d.crossfade_loop(y, n), 0.7))


def road_joint(seed=24):
    """The tyres crossing a joint between concrete slabs: a dull double knock."""
    r = d.rng(seed)
    n = _len(0.35)
    t = np.arange(n) / SR
    k = np.sin(2 * np.pi * (70 * t - 30 * t * t)) * np.exp(-t / 0.045)
    k += 0.5 * d.lowpass(d.white(r, n), 900) * np.exp(-t / 0.012)
    k += 0.12 * d.modal_hit(n, [310, 690, 1240], [0.05, 0.03, 0.02], [1, 0.6, 0.3], r=r)
    return _norm(through_hull(k, 0.6))


# ---------------------------------------------------------------------------------------
# Slides
# ---------------------------------------------------------------------------------------

def skid_squeal(seconds=2.0, seed=31):
    """Rubber squealing on hard ground: a wavering howl with rough harmonics."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + _len(0.4)
    wob = d.smooth_random(r, m, 6)
    jit = d.lowpass(d.white(r, m), 60, 1) * 30
    f = 720 + 110 * wob + jit
    ph = np.cumsum(2 * np.pi * f / SR)
    rough = 1 + 0.5 * d.bandpass(d.white(r, m), 30, 200, 1)
    y = (np.sin(ph) + 0.45 * np.sin(2 * ph) + 0.25 * np.sin(3 * ph + 1)) * rough
    y += 0.6 * d.bandpass(d.white(r, m), 500, 3500, 2)
    return _norm(through_hull(d.crossfade_loop(y, n), 0.5))


def skid_scrub(seconds=2.0, seed=32):
    """Tyres sliding over dirt: a rough tearing scrape full of grit."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + _len(0.4)
    tear = d.bandpass(d.white(r, m), 200, 2400, 2) * (0.6 + 0.4 * np.abs(d.smooth_random(r, m, 25)))
    grit = d.bandpass(_gravel(m, 4000, seed), 400, 6000, 2) * 0.5
    low = d.lowpass(d.brown(r, m), 150) * 0.6
    return _norm(through_hull(d.crossfade_loop(tear + grit + low, n), 0.6))


def skid_ice(seconds=2.0, seed=33):
    """Sliding on ice: a long glassy hiss and the scrape of studs, almost no rumble."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + _len(0.4)
    hiss = d.bandpass(d.white(r, m), 1200, 8000, 2) * (0.7 + 0.3 * d.smooth_random(r, m, 4))
    scrape = d.bandpass(_gravel(m, 900, seed), 2500, 9000, 2) * 0.4
    sing = np.zeros(m)
    for f in (1830, 2770):
        sing += d.resonator(d.white(r, m), f, 60) * 0.5
    y = hiss + scrape + sing + d.lowpass(d.pink(r, m), 200) * 0.25
    return _norm(through_hull(d.crossfade_loop(y, n), 0.55))


# ---------------------------------------------------------------------------------------
# Air
# ---------------------------------------------------------------------------------------

def wind_hull(seconds=6.0, seed=41):
    """Air tearing past the hull at speed: low buffeting and a broad rush."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + SR
    buffet = d.lowpass(d.brown(r, m, corner=8), 70, 2) * (1 + 0.5 * d.smooth_random(r, m, 1.5))
    rush = d.bandpass(d.pink(r, m), 180, 2200, 2) * (0.7 + 0.3 * d.smooth_random(r, m, 0.7))
    y = buffet * 1.3 + rush * 0.7
    return _norm(through_hull(d.crossfade_loop(y, n), 0.7))


def wind_whistle(seconds=6.0, seed=42):
    """A door seal whistling at speed: two thin, wavering tones."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + SR
    y = np.zeros(m)
    for f, a in [(1180, 1.0), (1730, 0.6), (2410, 0.25)]:
        nz = d.white(r, m) * (0.5 + 0.5 * np.abs(d.smooth_random(r, m, 1.2))) ** 2
        y += a * d.resonator(nz, f * (1 + 0.01 * d.smooth_random(r, 1, 1)[0]), 90)
    return _norm(d.crossfade_loop(y, n))


# ---------------------------------------------------------------------------------------
# The body: bumps, rattles, creaks, knocks
# ---------------------------------------------------------------------------------------

def rattle(seconds=4.0, seed=51):
    """Loose things in a working vehicle: panels buzzing, tools and fittings chattering.
    Played louder the rougher the ground."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + _len(0.5)
    y = np.zeros(m)
    objs = [([230, 515, 1090], 0.05), ([780, 1720, 2600], 0.02), ([1300, 2950, 4100], 0.012),
            ([410, 960, 1880], 0.03)]
    for freqs, dec in objs:
        L = _len(dec * 6)
        rate = r.uniform(4, 11)
        k = r.uniform(0, 0.2)
        while k < m / SR - 0.3:
            # Rattles come in little bursts of 2-5 knocks.
            for _ in range(r.integers(2, 6)):
                g = d.modal_hit(L, freqs, [dec, dec * 0.6, dec * 0.4], [1, 0.5, 0.3], r=r, detune=0.01)
                i = int(k * SR)
                if i + L < m:
                    y[i:i + L] += g * r.uniform(0.2, 1.0)
                k += r.uniform(0.012, 0.04)
            k += r.exponential(1 / rate)
    y += 0.2 * d.lowpass(d.brown(r, m), 200)
    return _norm(d.crossfade_loop(y, n))


@njit(cache=True)
def _stick_slip(n, rate, seed):
    """Friction creak: the joint sticks, strain builds, it slips with a tick. The slip
    rate follows `rate` (Hz per sample)."""
    np.random.seed(seed)
    out = np.zeros(n)
    acc = 0.0
    for i in range(n):
        acc += rate[i] / 44100.0 * (0.8 + 0.4 * np.random.random())
        if acc >= 1.0:
            acc -= 1.0
            out[i] = 0.6 + 0.4 * np.random.random()
    return out


def creak(seed, seconds=None):
    """The chassis or the cab mounts creaking as the body twists: stick-slip friction
    through the ringing of the frame."""
    r = d.rng(seed)
    secs = seconds or r.uniform(0.5, 1.2)
    n = _len(secs)
    t = np.arange(n) / SR
    base = r.uniform(25, 70)
    glide = r.uniform(0.5, 1.8)
    rate = base * (1 + (glide - 1) * t / secs) * (1 + 0.15 * d.smooth_random(r, n, 8))
    ex = _stick_slip(n, rate, seed)
    modes = r.uniform([180, 420, 900, 1700], [300, 700, 1300, 2600])
    y = sum(d.resonator(ex, f, q) * a for f, q, a in zip(modes, [18, 25, 30, 35], [1, 0.8, 0.5, 0.3]))
    env = np.sin(np.pi * np.clip(t / secs, 0, 1)) ** 0.7
    return _norm(through_hull(y * env, 0.35))


def clunk(seed):
    """A suspension knock over a bump: a dull thud, a spring's twang, a rattle."""
    r = d.rng(seed)
    n = _len(0.5)
    t = np.arange(n) / SR
    f0 = r.uniform(55, 85)
    y = np.sin(2 * np.pi * (f0 * t - 18 * t * t)) * np.exp(-t / 0.07)
    y += 0.4 * d.lowpass(d.white(r, n), 700) * np.exp(-t / 0.01)
    y += 0.12 * d.modal_hit(n, r.uniform([300, 700, 1500], [450, 1000, 2100]), [0.08, 0.05, 0.03], [1, 0.6, 0.4], r=r)
    y += 0.08 * np.sin(2 * np.pi * r.uniform(95, 130) * t) * np.exp(-t / 0.18)  # spring
    return _norm(through_hull(y, 0.5))


def impact(seed, heavy=True):
    """A hard knock: the whole body booms, the frame rings, loose things clatter after."""
    r = d.rng(seed)
    n = _len(1.8 if heavy else 0.9)
    t = np.arange(n) / SR
    f0 = r.uniform(38, 50) if heavy else r.uniform(60, 80)
    y = np.sin(2 * np.pi * (f0 * t - 9 * t * t)) * np.exp(-t / (0.18 if heavy else 0.09))
    y += 0.8 * d.lowpass(d.white(r, n), 1200) * np.exp(-t / 0.015)
    ring = d.modal_hit(n, r.uniform([90, 160, 330, 610, 1150], [120, 220, 420, 780, 1500]),
                       [0.6, 0.45, 0.3, 0.2, 0.12], [1, 0.8, 0.5, 0.35, 0.2], r=r)
    y += ring * (0.25 if heavy else 0.12)
    # Debris settling: a short tumble of rattles.
    k = 0.04
    while k < (0.7 if heavy else 0.3):
        L = _len(0.05)
        g = d.modal_hit(L, r.uniform([700, 1500, 2900], [1100, 2300, 4200]), [0.015, 0.01, 0.006], [1, 0.5, 0.3], r=r)
        i = int(k * SR)
        y[i:i + L] += g * r.uniform(0.05, 0.25) * np.exp(-k / 0.3)
        k += r.exponential(0.05)
    return _norm(d.stereo_spread(through_hull(y, 0.45), r, 0.35))


def shift(seed):
    """A gear change felt through the floor: a metallic clunk and a click."""
    r = d.rng(seed)
    n = _len(0.35)
    t = np.arange(n) / SR
    y = d.modal_hit(n, r.uniform([170, 390, 820], [210, 450, 950]), [0.06, 0.04, 0.025], [1, 0.6, 0.35], r=r)
    y += 0.5 * np.sin(2 * np.pi * 60 * t) * np.exp(-t / 0.05)
    y += 0.3 * d.highpass(d.white(r, n), 2000) * np.exp(-t / 0.004)
    return _norm(through_hull(y, 0.5))


# ---------------------------------------------------------------------------------------
# The cab
# ---------------------------------------------------------------------------------------

def cabin_air(seconds=8.0, seed=61):
    """Life support: the air recycler's fan, its soft rush through the vents, and the
    faint hum of the cab's electrics. Always there, under everything."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    fan = 0.0
    for k, a in [(1, 1.0), (2, 0.35), (3, 0.15)]:
        f = round(142 * k * seconds) / seconds
        fan = fan + a * np.sin(2 * np.pi * f * t + r.uniform(0, 6))
    fan *= 1 + 0.15 * d.periodic_smooth_random(r, n, 5)
    rush = d.periodic(lambda x: d.bandpass(x, 300, 3500, 2), d.pink(r, n))
    hum = 0
    for k, a in [(1, 1.0), (2, 0.5), (3, 0.4), (5, 0.15)]:
        f = round(100 * k * seconds) / seconds
        hum = hum + a * np.sin(2 * np.pi * f * t)
    y = fan * 0.18 + rush * 0.55 + hum * 0.035
    return _norm(y)


def transponder(seed):
    """The transponder catching something: static swelling in and out of the dash speaker,
    a far carrier whistle, a few faint pips that might be a signal."""
    r = d.rng(seed)
    secs = r.uniform(3.5, 5.5)
    n = _len(secs)
    t = np.arange(n) / SR
    env = np.clip(t / 0.4, 0, 1) * np.clip((secs - t) / 1.2, 0, 1)
    static = d.bandpass(d.white(r, n), 300, 3400, 2) * (0.5 + 0.5 * np.abs(d.smooth_random(r, n, 3)))
    crackle = d.bandpass(_gravel(n, 120, seed), 800, 3400, 2) * 0.8
    f = 1250 + 400 * d.smooth_random(r, n, 0.6)
    carrier = np.sin(np.cumsum(2 * np.pi * f / SR)) * 0.25 * np.abs(d.smooth_random(r, n, 1.5))
    pips = np.zeros(n)
    start = r.uniform(0.8, 1.5)
    pattern = r.choice([1, 3], size=r.integers(4, 8))
    k = start
    for p in pattern:
        L = _len(0.07 * p)
        i = int(k * SR)
        if i + L < n:
            pips[i:i + L] = np.sin(2 * np.pi * 880 * np.arange(L) / SR) * np.hanning(L) ** 0.3
        k += 0.07 * p + 0.09
    y = (static * 0.5 + crackle + carrier + pips * 0.3) * env
    y = d.bandpass(y, 350, 3200, 2)   # a small dash speaker
    return _norm(d.pan(y, 0.25), 0.8)


def dash_alert(seed=71):
    """A soft two-tone chime from the dash: something needs looking at."""
    n = _len(1.2)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for i, f in enumerate([784, 587]):
        tt = t - i * 0.22
        on = tt >= 0
        y += on * (np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(2 * np.pi * 2 * f * tt)) * np.exp(-np.maximum(tt, 0) / 0.35)
    y = d.bandpass(y, 300, 4000, 2)
    return _norm(d.pan(y, 0.15), 0.7)


# ---------------------------------------------------------------------------------------
# Machines on the rover
# ---------------------------------------------------------------------------------------

def servo(seconds=3.0, seed=81):
    """The arm's joint motors: an electric whine with its gearbox's teeth. Pitched by how
    fast the arm moves."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f, a in [(310, 1.0), (620, 0.5), (1240, 0.35), (1863, 0.2)]:
        f = round(f * seconds) / seconds
        y += a * np.sin(2 * np.pi * f * t + r.uniform(0, 6))
    y *= 1 + 0.2 * d.periodic_smooth_random(r, n, 11)
    y += 0.25 * d.periodic(lambda x: d.bandpass(x, 1500, 5000), d.white(r, n))
    return _norm(through_hull(y, 0.4))


def arm_clunk(seed):
    """The arm's claw closing or a joint hitting its stop, heard on the roof."""
    r = d.rng(seed)
    n = _len(0.6)
    t = np.arange(n) / SR
    y = d.modal_hit(n, r.uniform([140, 380, 900, 2100], [200, 520, 1200, 2700]), [0.18, 0.1, 0.06, 0.03], [1, 0.7, 0.4, 0.2], r=r)
    y += 0.6 * np.sin(2 * np.pi * 75 * t) * np.exp(-t / 0.05)
    return _norm(through_hull(y, 0.4))


def airlock(opening: bool, seed=91):
    """The rear airlock: latches thrown, pressure equalising with a long hiss, the door's
    motor and hinge, and the heavy seat of the seal."""
    r = d.rng(seed + int(opening))
    secs = 3.2
    n = _len(secs)
    t = np.arange(n) / SR
    y = np.zeros(n)

    def put(at, x):
        i = int(at * SR)
        y[i:i + len(x)] += x[:n - i]

    latch = d.modal_hit(_len(0.4), [180, 520, 1300], [0.12, 0.06, 0.03], [1, 0.6, 0.3], r=r)
    latch += 0.5 * np.sin(2 * np.pi * 60 * np.arange(_len(0.4)) / SR) * np.exp(-np.arange(_len(0.4)) / (0.04 * SR))
    hiss_n = _len(1.4)
    ht = np.arange(hiss_n) / SR
    hiss = d.bandpass(d.white(r, hiss_n), 1500, 9000, 2) * np.clip(ht / 0.03, 0, 1) * np.exp(-ht / 0.45)
    motor_n = _len(1.5)
    mt = np.arange(motor_n) / SR
    mf = 180 + 30 * np.sin(np.pi * mt / mt[-1])
    mph = np.cumsum(2 * np.pi * mf / SR)
    motor = (np.sin(mph) + 0.4 * np.sin(2 * mph) + 0.2 * d.bandpass(d.white(r, motor_n), 500, 2000)) * np.sin(np.pi * mt / mt[-1]) ** 0.5
    hinge = creak(seed + 5, 1.3)
    if opening:
        put(0.0, latch * 0.8)
        put(0.15, hiss * 0.7)
        put(0.6, motor * 0.25)
        put(0.65, hinge * 0.3)
        put(2.1, latch * 0.4)
    else:
        put(0.0, motor * 0.25)
        put(0.05, hinge * 0.3)
        thud = np.sin(2 * np.pi * 52 * np.arange(_len(0.5)) / SR) * np.exp(-np.arange(_len(0.5)) / (0.09 * SR))
        put(1.45, thud * 0.9)
        put(1.5, latch)
        put(1.7, hiss * 0.35)
    return _norm(d.stereo_spread(through_hull(y, 0.3), r, 0.3))


def drone_rotors(seconds=3.0, seed=101):
    """The drone's four rotors: close, buzzing blade tones beating against each other."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f in [176, 181, 188, 193]:
        f = round(f * seconds) / seconds
        ph = 2 * np.pi * f * t + r.uniform(0, 6)
        saw = sum(np.sin(k * ph) / k for k in range(1, 9))
        y += saw
    y += 0.8 * d.periodic(lambda x: d.bandpass(x, 400, 6000), d.white(r, n))
    return _norm(d.periodic(lambda x: d.lowpass(x, 7000), y))


def fuel_pump(seconds=4.0, seed=111):
    """Fuel going in at a depot: the pump's hum, the flow, and bubbles in the filler neck."""
    r = d.rng(seed)
    n = _len(seconds)
    m = n + SR
    t = np.arange(m) / SR
    hum = sum(a * np.sin(2 * np.pi * 98 * k * t) for k, a in [(1, 1), (2, 0.5), (3, 0.3)]) * 0.15
    flow = d.bandpass(d.pink(r, m), 150, 1400) * 0.6
    gl = np.zeros(m)
    k = 0.0
    while k < m / SR - 0.1:
        L = _len(r.uniform(0.02, 0.06))
        tt = np.arange(L) / SR
        f0 = r.uniform(250, 700)
        gl[int(k * SR):int(k * SR) + L] += np.sin(2 * np.pi * f0 * tt * (1 + 6 * tt)) * np.exp(-tt / 0.012) * r.uniform(0.2, 1)
        k += r.exponential(0.07)
    y = hum + flow + gl * 0.35
    return _norm(through_hull(d.crossfade_loop(y, n), 0.4))


# ---------------------------------------------------------------------------------------
# The world under the shell
# ---------------------------------------------------------------------------------------

def _giant_ir(r, seconds=9.0, t60_low=8.0, t60_high=2.5, predelay=0.08):
    return d.reverb_ir(seconds, t60_low, t60_high, r, predelay=predelay, early=10,
                       early_spread=0.35, crossover=500)


def world_bed(seconds=64.0, seed=201):
    """The sound of being inside something enormous. A sub-bass pressure that slowly
    breathes; the far, beating hum of machinery or air handling somewhere in the shell;
    air moving in vast spaces. All of it smeared through a reverb many seconds long."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    cyc = lambda c: d.periodic_smooth_random(r, n, c)
    # Sub pressure.
    sub = d.periodic(lambda x: d.lowpass(x, 45, 2), d.brown(r, n, corner=5)) * (1 + 0.45 * cyc(7))
    # The far hum: a cluster of low partials that drift against each other, as if a
    # machine the size of a city is running somewhere very far away.
    hum = np.zeros(n)
    for f, a in [(27.5, 1.0), (41.2, 0.7), (55.0, 0.6), (82.4, 0.3), (110.0, 0.12), (164.8, 0.06)]:
        cyc_f = round(f * seconds) / seconds
        det = round(0.08 * seconds) / seconds  # slow beating, still loops
        hum += a * (np.sin(2 * np.pi * cyc_f * t + r.uniform(0, 6))
                    + 0.7 * np.sin(2 * np.pi * (cyc_f + det) * t + r.uniform(0, 6)))
    hum *= 0.55 + 0.45 * (0.5 + 0.5 * cyc(5))
    # Air: two decorrelated bands of slow, gusting movement.
    air = np.stack([d.periodic(lambda x: d.bandpass(x, 120, 900, 2), d.pink(r, n)) * (0.6 + 0.4 * cyc(9)) for _ in range(2)], 1)
    high_air = np.stack([d.periodic(lambda x: d.bandpass(x, 900, 3500, 2), d.white(r, n)) * np.maximum(cyc(6), 0) ** 2 for _ in range(2)], 1)
    dry = np.stack([sub + hum * 0.08, sub + hum * 0.08], 1) * 1.0 + air * 0.25 + high_air * 0.04
    wet = d.loop_convolve(dry, _giant_ir(r, 7.0, 7.0, 2.0, 0.05))
    y = dry * 0.5 + wet * 0.5
    y = d.periodic(lambda x: d.highpass(x, 18, 2), y)
    return _norm(y, 0.8)


def shelter_bed(seconds=24.0, seed=211):
    """Inside a shelter: the strip lights' hum and buzz, a ventilation fan in the wall,
    the faint tick of something electrical. A small, hard concrete room."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    hum = sum(a * np.sin(2 * np.pi * 100 * k * t + r.uniform(0, 6)) for k, a in [(1, 1), (2, 0.4), (3, 0.5), (5, 0.25), (7, 0.12)])
    buzz = d.periodic(lambda x: d.bandpass(x, 2000, 6000), np.sign(np.sin(2 * np.pi * 100 * t)) * 1.0) * 0.08
    buzz *= 0.5 + 0.5 * np.maximum(d.periodic_smooth_random(r, n, 11), 0)
    vent = d.periodic(lambda x: d.bandpass(x, 150, 2500), d.pink(r, n)) * 0.7
    fan = sum(np.sin(2 * np.pi * round(87 * k * seconds) / seconds * t) * a for k, a in [(1, 1), (2, 0.3)]) * 0.2
    ticks = np.zeros(n)
    k = 1.0
    while k < seconds - 0.2:
        L = _len(0.02)
        ticks[int(k * SR):int(k * SR) + L] += d.modal_hit(L, [3100, 4700], [0.004, 0.002], [1, 0.5], r=r) * r.uniform(0.2, 0.6)
        k += r.exponential(4.0)
    dry = hum * 0.05 + buzz + vent + fan + ticks * 0.3
    ir = d.reverb_ir(1.6, 1.3, 0.8, r, early=12, early_spread=0.04)
    y = d.loop_convolve(dry, ir) * 0.35 + d.stereo_spread(dry, r, 0.4) * 0.65
    return _norm(y, 0.8)


def _distant(dry, r, metres, ir_seconds=9.0, t60_low=8.0, t60_high=2.0, echo=None, wet=0.8):
    """Place a sound far off under the shell: air absorption, then a vast reverb, and
    maybe a discrete echo from some wall kilometres away."""
    x = far(dry, metres)
    pad = np.concatenate([x, np.zeros(_len(0.2))])
    ir = _giant_ir(r, ir_seconds, t60_low, t60_high, predelay=metres / 343 * 0.05)
    y = d.convolve(pad, ir)
    dpan = d.pan(pad, r.uniform(-0.3, 0.3))
    out = np.zeros_like(y)
    out[:len(dpan)] += dpan * (1 - wet)
    out += y * wet * 0.35
    if echo:
        lag = _len(echo)
        e = d.lowpass(np.concatenate([np.zeros((lag, 2)), out[:len(out) - lag]]), 600)
        out += e[:, ::-1] * 0.35
    tail = int(len(out) * 0.15)
    return d.fade(out, 0.0, len(out[-tail:]) / SR)


def groan(seed):
    """The shell itself under strain: an enormous, slow metal groan, like a ship's hull
    working in a swell, far overhead."""
    r = d.rng(seed)
    secs = r.uniform(3.0, 5.5)
    n = _len(secs)
    t = np.arange(n) / SR
    base = r.uniform(9, 22)
    shape = r.integers(3)
    curve = [1 + 0.6 * t / secs, 1.5 - 0.6 * t / secs, 1 + 0.5 * np.sin(np.pi * t / secs)][shape]
    rate = base * curve * (1 + 0.2 * d.smooth_random(r, n, 3))
    ex = _stick_slip(n, rate, seed)
    ex = d.lowpass(ex, 1500)
    modes = r.uniform([38, 70, 118, 190, 310], [52, 95, 150, 240, 380])
    y = sum(d.resonator(ex, f, q) * a for f, q, a in zip(modes, [25, 30, 35, 40, 40], [1, 0.8, 0.6, 0.4, 0.25]))
    env = np.sin(np.pi * np.clip(t / secs, 0, 1)) ** 0.6 * (0.7 + 0.3 * d.smooth_random(r, n, 1.5))
    dry = y * env
    return _norm(_distant(dry, r, r.uniform(800, 2500), 10.0, 9.0, 2.5, echo=r.uniform(1.4, 2.6)), 0.8)


def boom(seed):
    """Something huge and far away settling or falling: a deep impact that rolls around
    the shell and comes back as an echo."""
    r = d.rng(seed)
    n = _len(2.5)
    t = np.arange(n) / SR
    f0 = r.uniform(28, 40)
    y = np.sin(2 * np.pi * (f0 * t - 4 * t * t)) * np.exp(-t / 0.5)
    y += 0.6 * d.lowpass(d.white(r, n), 400) * np.exp(-t / 0.08)
    y += 0.4 * d.modal_hit(n, r.uniform([55, 90, 140, 210], [70, 115, 175, 260]), [1.5, 1.2, 0.9, 0.6], [1, 0.7, 0.5, 0.3], r=r)
    return _norm(_distant(y, r, r.uniform(1500, 4000), 11.0, 10.0, 2.0, echo=r.uniform(1.8, 3.2)), 0.85)


def clank(seed):
    """Distant mechanism: a few heavy metal clanks, a chain running out, something that
    still works somewhere in the warehouse."""
    r = d.rng(seed)
    secs = 3.0
    n = _len(secs)
    y = np.zeros(n)
    k = 0.05
    for _ in range(r.integers(3, 7)):
        L = _len(1.0)
        g = d.modal_hit(L, r.uniform([120, 310, 640, 1300], [160, 380, 760, 1500]), [0.5, 0.3, 0.2, 0.1], [1, 0.7, 0.4, 0.2], r=r)
        i = int(k * SR)
        y[i:i + L] += g[:n - i] * r.uniform(0.4, 1.0)
        k += r.uniform(0.18, 0.6)
        if k > secs - 1.1:
            break
    return _norm(_distant(y, r, r.uniform(500, 1500), 8.0, 6.0, 1.8, echo=r.uniform(1.0, 2.0)), 0.8)


def howl(seed):
    """Wind finding a gap somewhere in the structure: a long hollow tone that swells and
    bends, like breath over a bottle the size of a hangar."""
    r = d.rng(seed)
    secs = r.uniform(6.0, 9.0)
    n = _len(secs)
    t = np.arange(n) / SR
    f = r.uniform(110, 260) * (1 + 0.08 * d.smooth_random(r, n, 0.5))
    nz = d.pink(r, n)
    y = d.sweep_lowpass(nz, f * 3)
    tone = np.sin(np.cumsum(2 * np.pi * f / SR)) * (0.6 + 0.4 * d.smooth_random(r, n, 3))
    tone2 = np.sin(np.cumsum(2 * np.pi * f * 1.5 / SR)) * 0.25
    env = np.sin(np.pi * np.clip(t / secs, 0, 1)) ** 1.5
    dry = (tone + tone2 + 0.4 * d.bandpass(nz, 100, 600)) * env
    return _norm(_distant(dry, r, r.uniform(600, 2000), 8.0, 7.0, 2.0), 0.75)


def machine(seed):
    """Far-off automation: a slow, regular cycle of thumps and a hiss, repeating, as if
    some loader is still doing its job with no one to do it for."""
    r = d.rng(seed)
    period = r.uniform(1.1, 1.8)
    beats = r.integers(4, 7)
    secs = period * beats + 1.0
    n = _len(secs)
    y = np.zeros(n)
    for b in range(beats):
        at = int(b * period * SR)
        L = _len(0.6)
        tt = np.arange(L) / SR
        thump = np.sin(2 * np.pi * (60 * tt - 20 * tt * tt)) * np.exp(-tt / 0.08)
        thump += 0.3 * d.modal_hit(L, [240, 560], [0.2, 0.1], [1, 0.5], r=r)
        y[at:at + L] += thump[:n - at] * (0.8 + 0.2 * r.random())
        hs = at + _len(period * 0.45)
        HL = _len(0.35)
        if hs + HL < n:
            y[hs:hs + HL] += d.bandpass(d.white(r, HL), 800, 4000) * np.hanning(HL) * 0.25
    return _norm(_distant(y, r, r.uniform(700, 1800), 8.0, 6.0, 2.0, echo=r.uniform(1.2, 2.2)), 0.75)


def ice_crack(seed):
    """Ice under the tyres or nearby giving: a sharp crack and the strange descending
    'pew' that cracks make running through a frozen sheet."""
    r = d.rng(seed)
    n = _len(1.6)
    t = np.arange(n) / SR
    crack = d.highpass(d.white(r, n), 600) * np.exp(-t / 0.006)
    # Dispersion: high frequencies arrive first, so a click smears into a falling chirp.
    f = 2600 * np.exp(-t / 0.08) + 180
    chirp = np.sin(np.cumsum(2 * np.pi * f / SR)) * np.exp(-t / 0.25)
    low = np.sin(2 * np.pi * (70 * t)) * np.exp(-t / 0.15) * 0.5
    y = crack * 0.6 + chirp * 0.45 + low
    ir = d.reverb_ir(2.0, 1.8, 0.8, r, early=6, early_spread=0.1)
    out = d.convolve(y, ir)[:n] * 0.3 + d.pan(y, r.uniform(-0.4, 0.4))
    return _norm(through_hull(out, 0.35), 0.8)


def tower_hum(seconds=40.0, seed=221):
    """Near the tower: a vast, low chord seeming to come from the structure itself, with
    a faint high shimmer of air in its throat. Unsettling, never loud."""
    r = d.rng(seed)
    n = _len(seconds)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f, a in [(36.7, 1.0), (55.0, 0.8), (73.4, 0.5), (110.0, 0.25), (146.8, 0.12)]:
        cf = round(f * seconds) / seconds
        for det in (0, round(0.11 * seconds) / seconds):
            y += a * np.sin(2 * np.pi * (cf + det) * t + r.uniform(0, 6))
    y *= 0.6 + 0.4 * d.periodic_smooth_random(r, n, 4)
    shimmer = np.zeros(n)
    for f in (880, 1318, 1760):
        shimmer += d.periodic(lambda x, f=f: d.resonator(x, f, 120), d.white(r, n))
    shimmer *= np.maximum(d.periodic_smooth_random(r, n, 5), 0) ** 2
    dry = np.stack([y, y], 1) * 0.1 + d.stereo_spread(shimmer, r, 0.8) * 0.08
    wet = d.loop_convolve(dry, _giant_ir(r, 6.0, 6.0, 2.0, 0.05))
    return _norm(dry * 0.4 + wet * 0.6, 0.8)
