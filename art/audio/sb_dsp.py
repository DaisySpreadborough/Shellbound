"""Small DSP toolkit for Shellbound's generated sounds (numpy + scipy + numba).

Everything works on float64 arrays at the rate passed in (usually SR). Stereo is an
array of shape (n, 2). Nothing here knows about any one sound.
"""
from __future__ import annotations

import numpy as np
from numba import njit
from scipy import signal

SR = 48000  # internal synthesis rate; files are written at their own rate


# --- noise ----------------------------------------------------------------------------

def rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


def white(r: np.random.Generator, n: int) -> np.ndarray:
    return r.standard_normal(n)


def pink(r: np.random.Generator, n: int) -> np.ndarray:
    """-3 dB/octave noise (Paul Kellet's filter), unit-ish RMS."""
    x = white(r, n)
    b = [0.049922035, -0.095993537, 0.050612699, -0.004408786]
    a = [1, -2.494956002, 2.017265875, -0.522189400]
    y = signal.lfilter(b, a, x)
    return y / (np.std(y) + 1e-12)


def brown(r: np.random.Generator, n: int, sr: int = SR, corner: float = 20.0) -> np.ndarray:
    """-6 dB/octave noise above `corner` Hz (leaky integrator), unit RMS."""
    a = np.exp(-2 * np.pi * corner / sr)
    y = signal.lfilter([1 - a], [1, -a], white(r, n))
    return y / (np.std(y) + 1e-12)


def smooth_random(r: np.random.Generator, n: int, rate_hz: float, sr: int = SR) -> np.ndarray:
    """A slowly wandering control signal in about -1..1, changing at roughly `rate_hz`."""
    k = max(int(n * rate_hz / sr) + 4, 4)
    pts = r.uniform(-1, 1, k)
    x = np.linspace(0, k - 3 - 1e-6, n)
    i = np.floor(x).astype(int)
    f = x - i
    # Catmull-Rom through the random points.
    p0, p1, p2, p3 = pts[i], pts[i + 1], pts[i + 2], pts[i + 3]
    return 0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f)


def periodic_smooth_random(r: np.random.Generator, n: int, cycles: int) -> np.ndarray:
    """Like smooth_random, but loops cleanly: `cycles` random points around a circle."""
    pts = r.uniform(-1, 1, cycles)
    x = np.arange(n) * cycles / n
    i = np.floor(x).astype(int)
    f = x - i
    p0, p1, p2, p3 = (pts[(i + k - 1) % cycles] for k in range(4))
    return 0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f)


# --- filters --------------------------------------------------------------------------

def _sos(kind: str, hz, order: int, sr: int):
    nyq = sr / 2
    if np.ndim(hz):
        wn = [min(max(h / nyq, 1e-5), 0.999) for h in hz]
    else:
        wn = min(max(hz / nyq, 1e-5), 0.999)
    return signal.butter(order, wn, btype=kind, output="sos")


def lowpass(x, hz, order=2, sr=SR):
    return signal.sosfilt(_sos("lowpass", hz, order, sr), x, axis=0)


def highpass(x, hz, order=2, sr=SR):
    return signal.sosfilt(_sos("highpass", hz, order, sr), x, axis=0)


def bandpass(x, lo, hi, order=2, sr=SR):
    return signal.sosfilt(_sos("bandpass", [lo, hi], order, sr), x, axis=0)


def _biquad(b, a, x):
    return signal.lfilter(np.asarray(b) / a[0], np.asarray(a) / a[0], x, axis=0)


def peak(x, hz, gain_db, q=1.0, sr=SR):
    """RBJ peaking EQ."""
    A = 10 ** (gain_db / 40)
    w = 2 * np.pi * hz / sr
    al = np.sin(w) / (2 * q)
    b = [1 + al * A, -2 * np.cos(w), 1 - al * A]
    a = [1 + al / A, -2 * np.cos(w), 1 - al / A]
    return _biquad(b, a, x)


def resonator(x, hz, q, sr=SR):
    """Constant 0 dB peak gain band-pass (RBJ), for ringing modes."""
    w = 2 * np.pi * hz / sr
    al = np.sin(w) / (2 * q)
    b = [al, 0, -al]
    a = [1 + al, -2 * np.cos(w), 1 - al]
    return _biquad(b, a, x)


def shelf(x, hz, gain_db, high: bool, sr=SR, s=1.0):
    """RBJ low or high shelf."""
    A = 10 ** (gain_db / 40)
    w = 2 * np.pi * hz / sr
    al = np.sin(w) / 2 * np.sqrt((A + 1 / A) * (1 / s - 1) + 2)
    c = np.cos(w)
    sq = 2 * np.sqrt(A) * al
    if high:
        b = [A * ((A + 1) + (A - 1) * c + sq), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - sq)]
        a = [(A + 1) - (A - 1) * c + sq, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - sq]
    else:
        b = [A * ((A + 1) - (A - 1) * c + sq), 2 * A * ((A - 1) - (A + 1) * c), A * ((A + 1) - (A - 1) * c - sq)]
        a = [(A + 1) + (A - 1) * c + sq, -2 * ((A - 1) + (A + 1) * c), (A + 1) + (A - 1) * c - sq]
    return _biquad(b, a, x)


def periodic(fn, x, reps=3):
    """Run filter chain `fn` on a loop so the result loops too: filter several copies end
    to end and keep the last one, by which time the filters have settled."""
    n = len(x)
    tiled = np.concatenate([x] * reps, axis=0)
    return fn(tiled)[(reps - 1) * n:]


@njit(cache=True)
def _varlp(x, coef):
    y = np.empty_like(x)
    s = 0.0
    for i in range(x.shape[0]):
        s += coef[i] * (x[i] - s)
        y[i] = s
    return y


def sweep_lowpass(x, hz, sr=SR):
    """One-pole low-pass whose cutoff follows the array `hz` (same length as x)."""
    coef = 1 - np.exp(-2 * np.pi * np.asarray(hz, float) / sr)
    if x.ndim == 2:
        return np.stack([_varlp(x[:, c].copy(), coef) for c in range(x.shape[1])], 1)
    return _varlp(x.astype(float), coef)


# --- space ----------------------------------------------------------------------------

def reverb_ir(seconds: float, t60_low: float, t60_high: float, r: np.random.Generator,
              predelay: float = 0.0, early: int = 0, early_spread: float = 0.08,
              crossover: float = 900.0, sr: int = SR, stereo: bool = True) -> np.ndarray:
    """A synthetic room impulse response: decaying noise whose highs die faster than its
    lows, with a few sparse early reflections. Huge t60s make the shell feel enormous."""
    n = int(seconds * sr)
    t = np.arange(n) / sr
    chans = 2 if stereo else 1
    out = np.zeros((n, chans))
    for c in range(chans):
        nz = white(r, n)
        lo = lowpass(nz, crossover, 2, sr) * np.exp(-6.91 * t / t60_low)
        hi = highpass(nz, crossover, 2, sr) * np.exp(-6.91 * t / t60_high)
        tail = lo + hi
        # Fade the tail in so the early part is sparse, not a wall of noise.
        tail *= np.clip(t / max(early_spread, 1e-3), 0, 1) ** 1.5
        er = np.zeros(n)
        for _ in range(early):
            d = r.uniform(0.004, early_spread)
            er[int(d * sr)] += r.uniform(0.3, 1.0) * r.choice([-1, 1]) * np.exp(-d * 6)
        out[:, c] = er * 2 + tail
    pd = int(predelay * sr)
    out = np.concatenate([np.zeros((pd, chans)), out], 0)
    out /= np.sqrt(np.sum(out ** 2) / chans) + 1e-12
    return out if stereo else out[:, 0]


def convolve(x: np.ndarray, ir: np.ndarray) -> np.ndarray:
    """Mono or stereo x with a stereo (or mono) IR; returns full-length result."""
    if x.ndim == 1 and ir.ndim == 2:
        return np.stack([signal.fftconvolve(x, ir[:, c]) for c in range(2)], 1)
    if x.ndim == 2 and ir.ndim == 2:
        return np.stack([signal.fftconvolve(x[:, c], ir[:, c]) for c in range(2)], 1)
    if x.ndim == 2:
        return np.stack([signal.fftconvolve(x[:, c], ir) for c in range(2)], 1)
    return signal.fftconvolve(x, ir)


def loop_convolve(x: np.ndarray, ir: np.ndarray) -> np.ndarray:
    """Convolve a loop with an IR circularly, so the reverb tail wraps into the start and
    the result still loops."""
    n = len(x)
    y = convolve(x, ir)
    out = y[:n].copy()
    k = n
    while k < len(y):
        seg = y[k:k + n]
        out[:len(seg)] += seg
        k += n
    return out


# --- shaping --------------------------------------------------------------------------

def env_adsr(n, attack, decay_tau, sr=SR, hold=0.0):
    t = np.arange(n) / sr
    a = np.clip(t / max(attack, 1e-5), 0, 1)
    d = np.where(t < attack + hold, 1.0, np.exp(-(t - attack - hold) / decay_tau))
    return a * d


def fade(x, fade_in=0.0, fade_out=0.0, sr=SR):
    x = x.copy()
    n = len(x)
    i = int(fade_in * sr)
    o = int(fade_out * sr)
    if i:
        w = np.sin(np.linspace(0, np.pi / 2, i)) ** 2
        x[:i] *= w if x.ndim == 1 else w[:, None]
    if o:
        w = np.cos(np.linspace(0, np.pi / 2, o)) ** 2
        x[n - o:] *= w if x.ndim == 1 else w[:, None]
    return x


def crossfade_loop(x: np.ndarray, n: int) -> np.ndarray:
    """Make a seamless loop of length n from x (longer than n): the extra tail is faded
    over the start with an equal-power curve (for noise-like material)."""
    extra = len(x) - n
    assert extra > 0
    out = x[:n].copy()
    t = np.linspace(0, 1, extra)
    a = np.sin(t * np.pi / 2)
    b = np.cos(t * np.pi / 2)
    if x.ndim == 2:
        a, b = a[:, None], b[:, None]
    out[:extra] = x[:extra] * a + x[n:] * b
    return out


def stereo_spread(x: np.ndarray, r: np.random.Generator, width: float = 0.5, sr: int = SR) -> np.ndarray:
    """Mono -> stereo by mixing in a decorrelated copy (short all-pass-ish smear)."""
    ir = white(r, int(0.02 * sr)) * np.exp(-np.arange(int(0.02 * sr)) / (0.004 * sr))
    ir /= np.sqrt(np.sum(ir ** 2))
    d = signal.fftconvolve(x, ir)[:len(x)]
    return np.stack([x + width * d, x - width * d], 1) / (1 + width * 0.5)


def pan(x: np.ndarray, p: float) -> np.ndarray:
    """Equal-power pan of mono x, p in -1..1."""
    a = (p + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], 1)


def rms(x) -> float:
    return float(np.sqrt(np.mean(np.asarray(x) ** 2)))


def peak_abs(x) -> float:
    return float(np.max(np.abs(x)))


def db(x) -> float:
    return 20 * np.log10(max(x, 1e-12))


def soft_clip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def resample(x: np.ndarray, sr_from: int, sr_to: int) -> np.ndarray:
    if sr_from == sr_to:
        return x
    g = np.gcd(sr_from, sr_to)
    return signal.resample_poly(x, sr_to // g, sr_from // g, axis=0)


def resample_loop(x: np.ndarray, sr_from: int, sr_to: int) -> np.ndarray:
    """Resample a loop and keep it a loop (pads with its own wrap-around)."""
    if sr_from == sr_to:
        return x
    n = len(x)
    pad = min(n, 4096)
    y = resample(np.concatenate([x[-pad:], x, x[:pad]], 0), sr_from, sr_to)
    m = int(round(n * sr_to / sr_from))
    p2 = int(round(pad * sr_to / sr_from))
    return y[p2:p2 + m]


# --- modal / granular helpers -------------------------------------------------------------

def modal_hit(n: int, freqs, decays, amps, sr=SR, r: np.random.Generator | None = None,
              detune=0.0) -> np.ndarray:
    """Sum of exponentially decaying sines: a struck metal object."""
    t = np.arange(n) / sr
    y = np.zeros(n)
    for i, (f, d, a) in enumerate(zip(freqs, decays, amps)):
        ph = r.uniform(0, 2 * np.pi) if r is not None else 0.0
        fd = f * (1 + (r.uniform(-detune, detune) if r is not None else 0))
        y += a * np.sin(2 * np.pi * fd * t + ph) * np.exp(-t / d)
    return y


@njit(cache=True)
def _scatter(out, pos, amp, grain):
    g = grain.shape[0]
    n = out.shape[0]
    for k in range(pos.shape[0]):
        p = pos[k]
        a = amp[k]
        for j in range(g):
            out[(p + j) % n] += a * grain[j]
    return out


def scatter(n: int, pos: np.ndarray, amp: np.ndarray, grain: np.ndarray) -> np.ndarray:
    """Add `grain` at each position (wrapping around, so it loops), scaled by amp."""
    return _scatter(np.zeros(n), pos.astype(np.int64), amp.astype(float), grain.astype(float))
