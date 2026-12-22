#!/usr/bin/env python3
"""The cloud map of the moving sky (assets/textures/sky/clouds.png), cut out of real sky photos.

The game's sky changes with the hour, so it cannot be a photo; but its clouds can. From a photo with a deep
blue sky (Poly Haven, CC0) this takes how opaque each cloud is (white against blue: the red/blue ratio) and
how bright it is, and from an overcast photo the grey texture. The shader (assets/shaders/sky.gdshader)
paints them with the light of each moment.

Upper half of the sky only, 2048 x 512: R = cloud opacity, G = cloud brightness, B = overcast brightness.

    python3 tools/world/build_clouds.py --fair kloofendal_48d_partly_cloudy_puresky_2k.hdr --overcast kloofendal_overcast_puresky_2k.hdr
"""
import argparse
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

W, H = 2048, 1024


def load(path: Path) -> np.ndarray:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "rawvideo", "-pix_fmt", "gbrpf32le", "-"], capture_output=True, check=True).stdout
    g, b, r = np.frombuffer(raw, np.float32).reshape(3, H, W)
    return np.stack([r, g, b], -1)[:H // 2].astype(float)


def smooth(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fair", type=Path, required=True)
    ap.add_argument("--overcast", type=Path, required=True)
    ap.add_argument("--out", type=Path, default=Path("assets/textures/sky/clouds.png"))
    a = ap.parse_args()
    sky = load(a.fair)
    ratio = sky[..., 0] / np.maximum(sky[..., 2], 1e-6)
    clear = np.percentile(ratio, 22, axis=1)                          # the blue of each height (paler near the horizon)
    clear = gaussian_filter(clear, 12)[:, None]
    white = np.maximum(np.percentile(ratio, 97, axis=1), 0.86)[:, None]
    opacity = smooth(0.10, 0.80, (ratio - clear) / np.maximum(white - clear, 0.08))
    lum = sky.mean(-1)
    # brightness next to the other clouds around it: the photo's sun is on one side, the game's moves
    mask = np.where(opacity > 0.4, np.minimum(lum, np.percentile(lum[opacity > 0.8], 97)), 0.0)
    around = gaussian_filter(mask, 90, mode=("nearest", "wrap")) / np.maximum(gaussian_filter((opacity > 0.4) * 1.0, 90, mode=("nearest", "wrap")), 1e-3)
    bright = np.clip(0.66 * lum / np.maximum(around, 1e-6), 0, 1)
    # the photo's own sun: its glow is not a cloud
    y, x = np.unravel_index(lum.argmax(), lum.shape)
    el, az = (0.5 - (np.arange(H // 2) + 0.5) / H) * np.pi, (np.arange(W) + 0.5) / W * 2 * np.pi
    s_el, s_az = el[y], az[x]
    ang = np.degrees(np.arccos(np.clip(np.sin(el)[:, None] * np.sin(s_el) + np.cos(el)[:, None] * np.cos(s_el) * np.cos(az[None] - s_az), -1, 1)))
    near = 1 - smooth(5.0, 16.0, ang)
    detail = lum / np.maximum(gaussian_filter(lum, 9, mode=("nearest", "wrap")), 1e-6)
    opacity = opacity * (1 - near) + near * smooth(1.02, 1.5, detail) * 0.6
    bright = bright * (1 - near) + near * 0.8
    # overcast: only its texture, without the bright spot of its sun
    over = load(a.overcast).mean(-1)
    grey = over / gaussian_filter(over, 70, mode=("nearest", "wrap"))
    grey = np.clip(0.5 + (grey - 1.0) * 1.2, 0, 1)
    out = np.stack([opacity, bright, grey], -1)
    # no seam where the photo wraps around
    k = 24
    for i in range(k):
        t = 0.5 + 0.5 * i / k
        l, r = out[:, i].copy(), out[:, W - 1 - i].copy()
        out[:, i], out[:, W - 1 - i] = l * t + r * (1 - t), r * t + l * (1 - t)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)).save(a.out, optimize=True)
    print("clouds cover %.0f %% of the sky" % (opacity.mean() * 100), a.out.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
