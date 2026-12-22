#!/usr/bin/env python3
"""The game's other sounds (assets/audio/sfx, ambience, music), from free recordings (see CREDITS.md) and a few
noises made here (wind, tyres on the road, gravel): cut, mono, level, seamless loops, Ogg Vorbis.

    python3 tools/audio/build_sounds.py --src <folder with the downloads> --out assets/audio
"""
import argparse
import subprocess
from pathlib import Path

import numpy as np

SR = 44100


def read(path: Path, start: float = 0.0, seconds: float = 0.0, stereo: bool = False) -> np.ndarray:
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start), "-i", str(path)] + (["-t", str(seconds)] if seconds else [])
    raw = subprocess.run(cmd + ["-f", "f32le", "-ac", "2" if stereo else "1", "-ar", str(SR), "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).astype(float)
    return x.reshape(-1, 2) if stereo else x


def write(path: Path, x: np.ndarray, quality: float) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    ch = 1 if x.ndim == 1 else x.shape[1]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", str(ch), "-ar", str(SR), "-i", "-", "-map_metadata", "-1",
                    "-c:a", "libvorbis", "-q:a", str(quality), str(path)], input=np.clip(x, -1, 1).astype(np.float32).tobytes(), check=True)


def level(x: np.ndarray, rms: float, peak: float = 0.95) -> np.ndarray:
    x = x * rms / (np.sqrt(np.mean(x ** 2)) + 1e-12)
    top = np.abs(x).max()
    return x * peak / top if top > peak else x


def trim(x: np.ndarray, floor: float = 0.02) -> np.ndarray:
    """Cuts the silence before and after a short sound, with a small fade out."""
    loud = np.nonzero(np.abs(x) > floor * np.abs(x).max())[0]
    x = x[max(loud[0] - 60, 0):loud[-1] + 1].copy()
    k = min(len(x) // 4, int(0.05 * SR))
    x[-k:] *= np.linspace(1, 0, k)
    return x


def seamless(x: np.ndarray, fade: float) -> np.ndarray:
    """A loop: the end is mixed into the beginning (equal power, for sounds without a beat)."""
    k = int(fade * SR)
    t = np.linspace(0, np.pi / 2, k)
    if x.ndim == 2:
        t = t[:, None]
    head = x[:k] * np.sin(t) + x[-k:] * np.cos(t)
    return np.concatenate([head, x[k:-k]])


def shaped_noise(seconds: float, curve: list, seed: int) -> np.ndarray:
    """Noise with a given spectrum (Hz, dB points); it repeats exactly every `seconds`."""
    n = int(seconds * SR)
    rng = np.random.default_rng(seed)
    f = np.fft.rfftfreq(n, 1 / SR)
    hz, db = zip(*curve)
    gain = 10 ** (np.interp(np.log2(np.maximum(f, 10.0)), np.log2(hz), db) / 20)
    return np.fft.irfft(np.fft.rfft(rng.normal(0, 1, n)) * gain, n)


def gravel(seconds: float, per_second: float, seed: int) -> np.ndarray:
    """Little stones under the tyres: many short bright grains over a low rumble."""
    n = int(seconds * SR)
    rng = np.random.default_rng(seed)
    f = np.fft.rfftfreq(n, 1 / SR)
    out = np.zeros(n)
    for band, share in ((900.0, 0.5), (2100.0, 0.35), (4200.0, 0.15)):
        hits = np.zeros(n)
        idx = rng.integers(0, n, int(per_second * seconds * share))
        np.add.at(hits, idx, rng.normal(0, 1, len(idx)) * rng.pareto(3.0, len(idx)))
        s = 1j * f / band
        out += np.fft.irfft(np.fft.rfft(hits) * (s / 1.6) / (1 + s / 1.6 + s * s), n)
    out /= np.sqrt(np.mean(out ** 2))
    low = shaped_noise(seconds, [(10, -60), (60, -6), (160, 0), (400, -12), (2000, -40), (20000, -80)], seed + 1)
    return out + 0.8 * low / np.sqrt(np.mean(low ** 2))


def shutter(seed: int = 3) -> np.ndarray:
    """A camera shutter made here: two short clacks (mirror up, curtain) and the tail of the mechanism."""
    rng = np.random.default_rng(seed)
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for at, freq, decay, amp in ((0.004, 2300, 0.006, 1.0), (0.012, 900, 0.010, 0.7), (0.078, 2900, 0.005, 0.8), (0.086, 1300, 0.012, 0.6), (0.12, 600, 0.02, 0.15)):
        k = t > at
        d = t[k] - at
        out[k] += amp * np.exp(-d / decay) * (0.45 * np.sin(2 * np.pi * freq * d) + 0.55 * rng.normal(0, 0.6, len(d)))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    raw, x = a.src / "raw", a.src / "x"
    sfx, amb, mus = a.out / "sfx", a.out / "ambience", a.out / "music"

    # ---- car
    write(sfx / "tyre_squeal.ogg", level(seamless(read(raw / "tires_squal_loop.wav"), 0.25), 0.16), 5)
    write(sfx / "tyre_gravel.ogg", level(gravel(3.0, 2600, 5), 0.14), 5)
    write(sfx / "road_noise.ogg", level(shaped_noise(4.0, [(10, -60), (45, -9), (90, 0), (220, -3), (600, -13), (1500, -22), (6000, -42), (20000, -80)], 7), 0.16), 4)
    write(sfx / "wind.ogg", level(shaped_noise(5.0, [(10, -60), (120, -14), (350, -2), (700, 0), (1600, -6), (4000, -17), (9000, -34), (20000, -70)], 9), 0.13), 4)
    write(sfx / "horn.ogg", level(trim(read(x / "carpack/Car_Horn.ogg")), 0.2), 4)
    write(sfx / "engine_start.ogg", level(trim(read(x / "carpack/Car_Engine_Start_Up.ogg")), 0.16), 4)
    write(sfx / "handbrake.ogg", level(trim(read(x / "carpack/Car_Parking_Brake.ogg")), 0.12), 4)
    write(sfx / "door.ogg", level(trim(read(x / "carpack/Car_Door_Close.ogg")), 0.16), 4)
    for i, n in enumerate(["metal_hit_01", "metal_hit_03", "metal_hit_05", "metal_hit_06"]):
        write(sfx / f"scrape_hit_{i}.ogg", level(trim(read(x / f"breaking/bfh1_{n}.ogg")), 0.16), 4)
    crash = trim(read(raw / "crash.ogg"))
    for i, n in enumerate(["breaking_01", "breaking_02", "metal_falling_02"]):          # body, glass and trim together
        other = trim(read(x / f"breaking/bfh1_{n}.ogg"))
        thud = trim(read(raw / "thud2.wav"))
        m = np.zeros(max(len(crash), len(other), len(thud)))
        m[:len(crash)] += level(crash, 0.18)
        m[:len(other)] += level(other, 0.12)
        m[:len(thud)] += level(thud, 0.2)
        write(sfx / f"crash_{i}.ogg", level(m, 0.2), 4)
    write(sfx / "thud.ogg", level(trim(read(raw / "thud3.wav")), 0.2), 4)
    write(sfx / "glass.ogg", level(trim(read(raw / "glass_breaking.wav")), 0.14), 4)
    for i, n in enumerate(["wood_breaking_01", "wood_breaking_03"]):
        write(sfx / f"wood_break_{i}.ogg", level(trim(read(x / f"breaking/bfh1_{n}.ogg")), 0.18), 4)
    for i, n in enumerate(["metal_falling_01", "metal_falling_03", "metal_falling_04"]):
        write(sfx / f"metal_fall_{i}.ogg", level(trim(read(x / f"breaking/bfh1_{n}.ogg")), 0.15), 4)
    for i, n in enumerate(["hit_04", "hit_07"]):                                             # plastic, boxes
        write(sfx / f"soft_hit_{i}.ogg", level(trim(read(x / f"breaking/bfh1_{n}.ogg")), 0.17), 4)
    # a pop from the exhaust: a short low burst
    n = int(0.16 * SR)
    t = np.arange(n) / SR
    pop = shaped_noise(0.16, [(10, -60), (70, 0), (180, 0), (500, -6), (1600, -14), (6000, -30), (20000, -60)], 21) * np.exp(-t / 0.022)
    write(sfx / "shutter.ogg", level(shutter(), 0.12), 4)
    write(sfx / "exhaust_pop.ogg", level(pop, 0.2), 4)
    shift = shaped_noise(0.12, [(10, -60), (120, -6), (300, 0), (1200, -8), (4000, -20), (20000, -60)], 23)[:int(0.12 * SR)]
    write(sfx / "shift.ogg", level(shift * np.exp(-np.arange(len(shift)) / SR / 0.018), 0.14), 4)
    # ---- fireworks for the festival and wins
    for i in range(1, 7):
        write(sfx / f"firework_{i - 1}.ogg", level(trim(read(x / f"bang/fw_0{i}.ogg")), 0.15), 4)

    # ---- ambience (stereo loops)
    write(amb / "birds.ogg", level(seamless(read(raw / "park_ambience_birds.wav", 20, 44, True), 3.0), 0.07), 3)
    write(amb / "river.ogg", level(seamless(read(raw / "park_ambience_river.wav", 20, 26, True), 2.0), 0.08), 3)
    write(amb / "wind_trees.ogg", level(seamless(read(raw / "park_ambience_wind.wav", 15, 40, True), 3.0), 0.08), 3)
    write(amb / "crickets.ogg", level(seamless(read(raw / "crickets_1.mp3", 0.1, 11.2, True), 0.6), 0.06), 3)
    write(amb / "rain.ogg", level(seamless(read(raw / "amb_rain_loop_1.ogg", 5, 40, True), 2.0), 0.12), 3)
    write(amb / "waves.ogg", level(seamless(read(raw / "waves1.flac", 0, 0, True), 0.8), 0.10), 3)
    write(amb / "crowd.ogg", level(seamless(read(raw / "crowd.ogg", 0, 0, True), 1.0), 0.09), 3)
    write(amb / "applause.ogg", level(read(raw / "applause.wav", 1.0, 7.0, True) * np.minimum(1, np.linspace(7, 0, int(7 * SR)))[:, None][:len(read(raw / "applause.wav", 1.0, 7.0, True))], 0.12), 3)

    # ---- radio (CC0)
    for src, name in [("m_funked.mp3", "funked_up"), ("m_funky_house.mp3", "funky_house"), ("m_hot_roadway.ogg", "hot_roadway"),
                      ("m_getaway.mp3", "a_flawless_getaway"), ("m_gravity_calm.mp3", "gravity_turn_calm"), ("m_gravity_action.mp3", "gravity_turn"),
                      ("m_fever.ogg", "fever_stadium")]:
        write(mus / f"{name}.ogg", level(read(raw / src, 0, 0, True), 0.13), 3)
    total = sum(f.stat().st_size for f in a.out.rglob("*.ogg"))
    print("sounds", len(list(a.out.rglob("*.ogg"))), "%.1f MB" % (total / 1e6))


if __name__ == "__main__":
    main()
