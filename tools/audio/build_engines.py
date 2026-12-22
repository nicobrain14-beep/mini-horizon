#!/usr/bin/env python3
"""Engine sounds for the cars (assets/audio/engine/), made from scratch: nothing is recorded.

Each family (4 in line, boxer, 6 in line, V8, V12, small) is a train of exhaust pulses, one per
cylinder, at the real firing angles: that is what makes a V8 burble and a V12 scream. The pulses go
through a pipe (delays and resonances), a muffler and a little saturation, plus breath noise that
follows the pulses and valve ticks. Every loop holds a whole number of engine cycles and all the
filters are circular, so it repeats without a click.

The colour of the sound follows a real engine: the smoothed spectrum of a recorded loop
("Car Engine Loop 96kHz, 4s", qubodup, CC BY 3.0), given with --tone.

    python3 tools/audio/build_engines.py --tone engine-loop-1-normalized.wav --out assets/audio/engine

Writes <family>_<on|off>_<n>.wav and engines.json (the exact rpm of each loop).
"""
import argparse
import json
from pathlib import Path

import numpy as np
from scipy.io import wavfile

SR = 44100
LOOP_SECONDS = 1.5

# firing angles (degrees of the 720 degree cycle), how uneven the cylinders are, exhaust length per bank (ms),
# pipe resonance (Hz), brightness (low pass, Hz), rpm of the loops
FAMILIES = {
    "i4": dict(fire=[0, 180, 360, 540], uneven=0.10, bank=[0, 0, 0, 0], pipe=118.0, bright=2600.0, sub=0.5, rough=0.08,
               rpm=[900, 1800, 3000, 4400, 5800, 7200]),
    "boxer": dict(fire=[0, 180, 360, 540], uneven=0.30, bank=[0, 3.1, 3.1, 0], pipe=92.0, bright=1900.0, sub=0.8, rough=0.12,
                  rpm=[850, 1600, 2600, 3700, 4900, 6200]),
    "i6": dict(fire=[0, 120, 240, 360, 480, 600], uneven=0.07, bank=[0, 0.7, 0, 0.7, 0, 0.7], pipe=135.0, bright=3400.0, sub=0.4, rough=0.06,
               rpm=[900, 1800, 3100, 4600, 6100, 7600]),
    # cross-plane: the two banks fire unevenly, each into its own pipe
    "v8": dict(fire=[0, 90, 180, 270, 360, 450, 540, 630], uneven=0.22, bank=[0, 3.6, 3.6, 0, 3.6, 0, 0, 3.6], pipe=84.0, bright=2100.0, sub=1.0,
               rough=0.10, rpm=[750, 1400, 2300, 3400, 4600, 6000]),
    "v12": dict(fire=[i * 60 for i in range(12)], uneven=0.05, bank=[0, 1.1] * 6, pipe=165.0, bright=5200.0, sub=0.3, rough=0.05,
                rpm=[950, 2000, 3500, 5200, 7000, 8800]),
    # golf carts and tiny motors: one cylinder
    "small": dict(fire=[0], uneven=0.16, bank=[0], pipe=150.0, bright=1700.0, sub=0.35, rough=0.10,
                  rpm=[1100, 1900, 2800, 3800, 4900, 6000]),
}


def tone_envelope(path: Path, freqs: np.ndarray) -> np.ndarray:
    """Smoothed magnitude spectrum of a recorded engine (its colour, without its notes), about 0 dB on average."""
    sr, x = wavfile.read(path)
    x = x.astype(float)
    x = x if x.ndim == 1 else x.mean(1)
    n = 1 << 15
    mag = np.zeros(n // 2 + 1)
    for k in range(0, max(len(x) - 4096, 1), 1024):
        seg = x[k:k + 4096]
        mag += np.abs(np.fft.rfft(seg * np.hanning(len(seg)), n))
    f = np.fft.rfftfreq(n, 1 / sr)
    logf = np.log2(np.maximum(f, 20.0))
    centres = np.arange(np.log2(40.0), np.log2(12000.0), 1 / 6)
    lev = np.array([np.log(np.sqrt(np.mean(mag[np.abs(logf - c) < 1 / 3] ** 2)) + 1e-9) for c in centres])
    slope = np.polyval(np.polyfit(centres, lev, 1), centres)          # keep the bumps, not the overall tilt
    bumps = np.interp(np.log2(np.maximum(freqs, 20.0)), centres, lev - slope)
    return np.exp(np.clip(bumps, -1.6, 1.6))


def resonator(f: np.ndarray, f0: float, q: float) -> np.ndarray:
    s = 1j * f / f0
    return (s / q) / (1 + s / q + s * s)


def lowpass(f: np.ndarray, fc: float, order: int = 2) -> np.ndarray:
    return 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def make_loop(fam: dict, rpm: float, load: bool, tone: Path, seed: int) -> tuple[np.ndarray, float]:
    rng = np.random.default_rng(seed)
    cycle = 120.0 / rpm                                                # seconds for two turns
    cycles = max(int(round(LOOP_SECONDS / cycle)), 4)
    n = int(round(cycles * cycle * SR))
    rpm = 120.0 * cycles * SR / n
    cycle = n / SR / cycles
    f = np.fft.rfftfreq(n, 1 / SR)
    fire = np.array(fam["fire"], float) / 720.0
    cyl_gain = 1.0 + fam["uneven"] * rng.uniform(-1, 1, len(fire))
    rough = fam["rough"] * (1.0 if load else 2.4) * (1.6 if rpm < 1300 else 1.0)
    # impulses at fractional sample times, in the frequency domain
    spec = np.zeros(len(f), complex)
    env = np.zeros(n)
    for c in range(cycles):
        for k, a in enumerate(fire):
            t = (c + a) * cycle + fam["bank"][k] * 1e-3 + rng.normal(0, 0.0035 * cycle * (1 + rough))
            g = cyl_gain[k] * (1.0 + rng.normal(0, rough))
            if not load and rng.random() < 0.10:                       # overrun: a cylinder misses, the next one pops
                g *= rng.choice([0.25, 1.9])
            spec += g * np.exp(-2j * np.pi * f * t)
            env[int(t * SR) % n] += g
    # the pressure pulse: a sharp blow-down and the longer push of the piston behind it
    blow = 0.00055
    push = min(0.16 * cycle * 4 / max(len(fire), 4), 0.006)
    pulse = 1.0 / (1 + 2j * np.pi * f * blow) - 0.55 / (1 + 2j * np.pi * f * push)
    # pipe: a quarter wave with its odd partials, and the reflection coming back from the tail
    pipe = 0.55 + 1.9 * resonator(f, fam["pipe"], 2.2) + 0.9 * resonator(f, fam["pipe"] * 2.9, 3.0) + 0.55 * resonator(f, fam["pipe"] * 5.1, 3.5)
    back = 1.0 / (1.0 + 0.42 * np.exp(-2j * np.pi * f * (1.0 / (2.0 * fam["pipe"]))) * lowpass(f, 900.0))
    bright = fam["bright"] * (0.75 + 0.55 * rpm / max(fam["rpm"])) * (1.0 if load else 0.42)
    colour = tone_envelope(tone, f) ** 0.6
    colour *= 1.0 + (2.4 if load else 1.5) * (f / 420.0) ** 2 / (1.0 + (f / 420.0) ** 2)   # the mids a real exhaust has (small speakers need them)
    x = np.fft.irfft(spec * pulse * pipe * back * colour * lowpass(f, bright), n)
    x /= np.sqrt(np.mean(x ** 2)) + 1e-12
    # low body: the firing note and its half, felt more than heard
    fire_hz = len(fire) / cycle
    lowband = np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / max(fire_hz * 0.75, 38.0)) / 0.7) ** 2)
    low = np.fft.irfft(np.fft.rfft(x) * lowband, n)
    x = x + fam["sub"] * low
    x = np.tanh(x * (1.25 if load else 0.7)) / 1.1
    # breath: noise that swells with every pulse
    smooth = np.exp(-np.minimum(np.arange(n), n - np.arange(n)) / (0.0016 * SR))
    swell = np.fft.irfft(np.fft.rfft(env) * np.fft.rfft(smooth), n)
    swell = swell / (swell.mean() + 1e-9)
    noise = np.fft.irfft(np.fft.rfft(rng.normal(0, 1, n)) * resonator(f, 1500.0 if load else 700.0, 0.7) * lowpass(f, 6000.0), n)
    noise /= np.sqrt(np.mean(noise ** 2)) + 1e-12
    x += noise * swell * (0.10 + 0.10 * rpm / max(fam["rpm"])) * (1.0 if load else 0.7)
    # valve gear: light ticks, clear at idle
    ticks = np.zeros(n)
    for c in range(cycles * len(fire) * 2):
        ticks[int((c + 0.31) * n / (cycles * len(fire) * 2)) % n] += rng.uniform(0.5, 1.0)
    ticks = np.fft.irfft(np.fft.rfft(ticks) * resonator(f, 3400.0, 4.0), n)
    ticks /= np.abs(ticks).max() + 1e-12
    x += ticks * (0.10 if rpm < 1500 else 0.05)
    spec = np.fft.rfft(x)
    spec *= (f / 32.0) ** 2 / (1 + (f / 32.0) ** 2)                      # nothing under 30 Hz: it only moves the speaker
    x = np.fft.irfft(spec, n)
    x *= 0.20 / (np.sqrt(np.mean(x ** 2)) + 1e-12)                     # all loops equally loud; the game sets the volume
    peak = np.abs(x).max()
    if peak > 0.97:
        x = np.tanh(x / peak * 1.4) / np.tanh(1.4) * 0.97 * min(1.0, 1.0)
    return x, rpm


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tone", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    info = {}
    for i, (name, fam) in enumerate(FAMILIES.items()):
        info[name] = {"on": [], "off": []}
        for load in (True, False):
            rpms = fam["rpm"] if load else fam["rpm"][::2] + [fam["rpm"][-1]]
            for k, rpm in enumerate(rpms):
                x, real = make_loop(fam, rpm, load, args.tone, 100 * i + k + (50 if not load else 0))
                kind = "on" if load else "off"
                file = f"{name}_{kind}_{k}.wav"
                wavfile.write(args.out / file, SR, (np.clip(x, -1, 1) * 32000).astype(np.int16))
                info[name][kind].append({"file": file, "rpm": round(real, 2)})
    (args.out / "engines.json").write_text(json.dumps(info, indent=1) + "\n")
    print("wrote", sum(len(v["on"]) + len(v["off"]) for v in info.values()), "loops")


if __name__ == "__main__":
    main()
