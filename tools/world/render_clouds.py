"""Clouds of the moving sky: a real volume of cumulus (piles of puffs with a flat base, eaten away by noise) rendered
once, offline, into two maps of the sky's dome. For every pixel they keep how much light gets there from above, from
the sky and from the four sides, so the game's sky shader lights the clouds from wherever the sun is with three reads.

  assets/textures/sky/clouds_a.webp   R light from above, G light from the sky, B how far (haze), A opacity
  assets/textures/sky/clouds_b.webp   R G B A light from +X -X +Z -Z (a low sun)
  assets/textures/sky/clouds_soft.webp  R opacity, G light: small and blurred, what the cars' lacquer mirrors

Dome map: u = azimuth (atan(x, -z) / 2 pi), v = 0 at the zenith, 1 at the horizon, e = 1 - v ^ (1 / 1.7) of 90 degrees.
Needs numba (pip install numba).   python3 tools/world/render_clouds.py [width] [out folder]"""
import os, sys, time
import numpy as np
from numba import njit, prange
from PIL import Image
from scipy import ndimage as nd
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = int(sys.argv[1]) if len(sys.argv) > 1 else 8192
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, 'assets', 'textures', 'sky')
H = W // 8
SEED = 21
L = 51200.0                                                # metres, repeats
N = 640; CELL = L / N                                      # 80 m
TOP = 4000.0; NY = 100; CY = TOP / NY                      # 40 m
BASE = 1500.0                                              # cloud base above the player
SIGMA = 0.03                                               # extinction per metre inside a cloud
rng = np.random.default_rng(SEED)


def puffs():
    """Every cumulus: a flat-based heap of spheres, the big ones low, small ones boiling on top."""
    out = []; spots = []
    tries = 0
    while len(spots) < 150 and tries < 20000:
        tries += 1
        x, z = rng.uniform(-L / 2, L / 2, 2); d = np.hypot(x, z)
        r = float(np.clip(rng.lognormal(6.75, .55), 380, 2600)) * (1.25 if d > 9000 else .8)
        if d < 3200 + r: continue                          # open sky overhead
        if any(np.hypot(x - a, z - b) < (r + c) * 1.15 for a, b, c in spots): continue
        spots.append((x, z, r))
    for x, z, r in spots:
        tall = min(r * rng.uniform(.6, 1.9), 3300) if r > 900 else r * rng.uniform(.45, .85)
        stretch = rng.uniform(1.0, 1.9); a = rng.uniform(0, np.pi); ca, sa = np.cos(a), np.sin(a)
        n = int(26 + r / 22)
        cores = [(rng.normal(0, .38), rng.normal(0, .38), rng.uniform(.5, 1)) for _ in range(rng.integers(2, 6))]
        for _ in range(n):
            cx, cz, ch = cores[rng.integers(len(cores))]
            u = cx + rng.normal(0, .26); v = cz + rng.normal(0, .26); q = np.hypot(u, v)
            if q > 1.0: continue
            hmax = tall * ch * max(1 - q * q, 0) ** .6
            h = hmax * rng.uniform(0, 1) ** .8
            s = r * rng.uniform(.17, .34) * (1 - .45 * h / max(tall, 1)) * (1 - .35 * q)
            px, pz = u * stretch * r, v * r
            out.append((x + px * ca - pz * sa, h + s * .25, z + px * sa + pz * ca, s))
    return np.array(out, np.float32)


@njit(parallel=True, fastmath=True, cache=True)
def field(P, N, NY, cell, cy, L):
    """Signed distance (m, negative inside) to the smooth union of the puffs."""
    D = np.full((N, NY, N), np.float32(1500.0), np.float32)
    for ix in prange(N):
        x = (ix + .5) * cell - L / 2
        for p in range(P.shape[0]):
            dx = x - P[p, 0]; dx -= L * np.round(dx / L); r = P[p, 3]
            reach = r + 700.0
            if abs(dx) > reach: continue
            z0 = int(np.floor((P[p, 2] - reach + L / 2) / cell)); z1 = int(np.ceil((P[p, 2] + reach + L / 2) / cell))
            y0 = max(int((P[p, 1] - reach) / cy), 0); y1 = min(int((P[p, 1] + reach) / cy) + 1, NY)
            for iz in range(z0, z1):
                dz = (iz + .5) * cell - L / 2 - P[p, 2]; jz = iz % N
                for iy in range(y0, y1):
                    dy = (iy + .5) * cy - P[p, 1]
                    d = np.sqrt(dx * dx + dy * dy + dz * dz) - r
                    e = D[ix, iy, jz]; k = .28 * r
                    h = max(k - abs(d - e), 0.0) / k
                    D[ix, iy, jz] = min(d, e) - h * h * k * .25
    return D


def worley(n, cells, seed):
    """Tiling cell noise, 1 at the cell centres."""
    r = np.random.default_rng(seed); pts = r.uniform(0, 1, (cells, cells, cells, 3)).astype(np.float32)
    return _worley(n, cells, pts)


@njit(parallel=True, fastmath=True, cache=True)
def _worley(n, cells, pts):
    out = np.empty((n, n, n), np.float32)
    for i in prange(n):
        for j in range(n):
            for k in range(n):
                x = i / n * cells; y = j / n * cells; z = k / n * cells
                a = int(x); b = int(y); c = int(z); m = 9.0
                for u in range(-1, 2):
                    for v in range(-1, 2):
                        for w in range(-1, 2):
                            q = pts[(a + u) % cells, (b + v) % cells, (c + w) % cells]
                            d = (a + u + q[0] - x) ** 2 + (b + v + q[1] - y) ** 2 + (c + w + q[2] - z) ** 2
                            if d < m: m = d
                out[i, j, k] = 1.0 - min(np.sqrt(m), 1.0)
    return out


@njit(fastmath=True, inline='always')
def tri_wrap(A, x, y, z):
    n = A.shape[0]
    fx = np.floor(x); fy = np.floor(y); fz = np.floor(z)
    a = int(fx) % n; b = int(fy) % n; c = int(fz) % n
    a1 = (a + 1) % n; b1 = (b + 1) % n; c1 = (c + 1) % n
    u = x - fx; v = y - fy; w = z - fz
    return ((A[a, b, c] * (1 - w) + A[a, b, c1] * w) * (1 - v) + (A[a, b1, c] * (1 - w) + A[a, b1, c1] * w) * v) * (1 - u) + \
           ((A[a1, b, c] * (1 - w) + A[a1, b, c1] * w) * (1 - v) + (A[a1, b1, c] * (1 - w) + A[a1, b1, c1] * w) * v) * u


@njit(fastmath=True, inline='always')
def tri(A, x, y, z):
    """x, z wrap; y is clamped. Grid coordinates of the cell centres."""
    n = A.shape[0]; ny = A.shape[1]
    y = min(max(y, 0.0), ny - 1.001)
    fx = np.floor(x); fz = np.floor(z); b = int(y); v = y - b
    a = int(fx) % n; c = int(fz) % n; a1 = (a + 1) % n; c1 = (c + 1) % n
    u = x - fx; w = z - fz
    return ((A[a, b, c] * (1 - w) + A[a, b, c1] * w) * (1 - v) + (A[a, b + 1, c] * (1 - w) + A[a, b + 1, c1] * w) * v) * (1 - u) + \
           ((A[a1, b, c] * (1 - w) + A[a1, b, c1] * w) * (1 - v) + (A[a1, b + 1, c] * (1 - w) + A[a1, b + 1, c1] * w) * v) * u


@njit(fastmath=True, inline='always')
def dens(D, NZ, x, y, z, cell, cy, L, fine):
    """Density 0..1 at a point, and the distance to the nearest cloud."""
    d = tri(D, (x + L / 2) / cell - .5, y / cy - .5, (z + L / 2) / cell - .5)
    if d > 260.0: return 0.0, d
    n = NZ.shape[0]; s1 = n / 2300.0
    a = tri_wrap(NZ, x * s1, y * s1 * 1.1, z * s1)
    e = d + (0.56 - a) * 430.0
    if fine and e < 90.0:
        s2 = n / 610.0
        b = tri_wrap(NZ, x * s2 + 31.0, y * s2, z * s2 + 17.0)
        e += (0.56 - b) * 150.0
        s3 = n / 170.0
        c = tri_wrap(NZ, x * s3 + 3.0, y * s3 + 40.0, z * s3)
        e += (0.56 - c) * 46.0
    flat = min(max((y - 20.0) / 90.0, 0.0), 1.0)             # the flat base
    soft = 70.0 + 0.03 * y
    k = min(max(-e / soft, 0.0), 1.0) * flat
    return k * (0.55 + 0.45 * min(y / 700.0, 1.0)), max(e, d - 200.0)


@njit(parallel=True, fastmath=True, cache=True)
def grid_density(D, NZ, cell, cy, L):
    n, ny, _ = D.shape
    G = np.empty((n, ny, n), np.float32)
    for i in prange(n):
        for j in range(ny):
            for k in range(n):
                G[i, j, k] = dens(D, NZ, (i + .5) * cell - L / 2, (j + .5) * cy, (k + .5) * cell - L / 2, cell, cy, L, True)[0]
    return G


@njit(parallel=True, fastmath=True, cache=True)
def tau_top(G, cy, sigma):
    n, ny, _ = G.shape; T = np.zeros_like(G)
    for i in prange(n):
        for k in range(n):
            s = 0.0
            for j in range(ny - 1, -1, -1):
                s += G[i, j, k] * sigma * cy * .5; T[i, j, k] = s; s += G[i, j, k] * sigma * cy * .5
    return T


@njit(parallel=True, fastmath=True, cache=True)
def tau_side(G, cell, cy, sigma, axis, sgn, tilt):
    """Optical depth towards a low sun on one side (tilt: metres up per metre along)."""
    n, ny, _ = G.shape; T = np.zeros_like(G); shift = tilt * cell / cy; ds = cell * np.sqrt(1 + tilt * tilt) * sigma
    for m in prange(n):
        prev = np.zeros(ny + 1, np.float32); cur = np.zeros(ny + 1, np.float32)
        for step in range(n + n // 3):                      # once round and a bit: the domain repeats
            q = (n - 1 - step) % n if sgn > 0 else step % n
            for j in range(ny):
                y = j + shift; b = int(y); f = y - b
                up = prev[b] * (1 - f) + prev[b + 1] * f if b + 1 <= ny else 0.0
                g = G[q, j, m] if axis == 0 else G[m, j, q]
                cur[j] = up + g * ds
                t = up + g * ds * .5
                if axis == 0: T[q, j, m] = t
                else: T[m, j, q] = t
            cur[ny] = 0.0
            for j in range(ny + 1): prev[j] = cur[j]
    return T


@njit(fastmath=True, inline='always')
def lit(t):                                                # light scattered many times reaches deeper
    return (np.exp(-t) + .55 * np.exp(-t * .3) + .32 * np.exp(-t * .09)) / 1.87


@njit(parallel=True, fastmath=True, cache=True)
def render(D, NZ, TT, T0, T1, T2, T3, W, H, cell, cy, L, top, base, sigma):
    out = np.zeros((H, W, 8), np.float32)
    for r in prange(H * W):
        i = r // W; j = r % W
        v = (i + .5) / H; e = 1.0 - v ** (1 / 1.7)
        el = e * np.pi / 2; az = (j + .5) / W * 2 * np.pi
        dy = np.sin(el); ch = np.cos(el); dx = np.sin(az) * ch; dz = -np.cos(az) * ch
        if dy < .008: continue
        t = base / dy; end = min((base + top) / dy, 60000.0)
        T = 1.0; acc0 = 0.0; acc1 = 0.0; acc2 = 0.0; acc3 = 0.0; acc4 = 0.0; acc5 = 0.0; dist = 0.0; got = 0.0
        jit = np.sin(i * 12.9898 + j * 78.233) * 43758.5453; t += (jit - np.floor(jit)) * 30.0
        while t < end and T > .01:
            x = dx * t; y = dy * t - base; z = dz * t
            q, d = dens(D, NZ, x, y, z, cell, cy, L, True)
            step = max(28.0, t * .0016)
            if q > .003:
                gx = (x + L / 2) / cell - .5; gy = y / cy - .5; gz = (z + L / 2) / cell - .5
                a = 1.0 - np.exp(-q * sigma * step); w = T * a
                tt = tri(TT, gx, gy, gz)
                acc0 += w * lit(tt); acc1 += w * (.22 + .78 * np.exp(-tt * .14)) * (.45 + .55 * min(y / 1100.0, 1.0))
                acc2 += w * lit(tri(T0, gx, gy, gz)); acc3 += w * lit(tri(T1, gx, gy, gz))
                acc4 += w * lit(tri(T2, gx, gy, gz)); acc5 += w * lit(tri(T3, gx, gy, gz))
                dist += w * t; got += w; T *= 1.0 - a
            elif d > 60.0:
                step = max(step, min(d * .75, 900.0))
            t += step
        if got > 1e-4:
            o = out[i, j]
            o[0] = min(got / .99, 1.0); o[1] = acc0 / got; o[2] = acc1 / got; o[3] = dist / got
            o[4] = acc2 / got; o[5] = acc3 / got; o[6] = acc4 / got; o[7] = acc5 / got
    return out


def cirrus(W, H):
    """High ice clouds: long combed streaks, thin."""
    r = np.random.default_rng(SEED + 4)
    def fbm(n, beta):
        f = np.fft.fftfreq(n); k = np.hypot(*np.meshgrid(f, f)); k[0, 0] = 1
        a = np.fft.ifft2(np.fft.fft2(r.standard_normal((n, n))) * k ** -beta).real
        return ((a - a.mean()) / a.std()).astype(np.float32)
    n = 2048; warp1, warp2, big, fine = fbm(n, 1.9), fbm(n, 1.9), fbm(n, 1.7), fbm(n, 1.6)
    v = (np.arange(H) + .5) / H; e = 1 - v ** (1 / 1.7); el = e * np.pi / 2; az = (np.arange(W) + .5) / W * 2 * np.pi
    d = 1 / np.maximum(np.sin(el), .03)
    X = (np.sin(az)[None] * (np.cos(el) * d)[:, None]).astype(np.float32); Z = (-np.cos(az)[None] * (np.cos(el) * d)[:, None]).astype(np.float32)
    g = lambda a, x, z: nd.map_coordinates(a, [np.mod(x, n), np.mod(z, n)], order=1, mode='wrap')
    a1 = X * .85 + Z * .5; a2 = -X * .5 + Z * .85           # along and across the wind
    w1 = g(warp1, a1 * 45, a2 * 45); w2 = g(warp2, a1 * 45, a2 * 45)
    streak = g(fine, a1 * 9 + w1 * 7, a2 * 74 + w2 * 30) * .65 + g(fine, a1 * 24 + w1 * 14 + 300, a2 * 190 + w2 * 62) * .35
    where = np.clip((g(big, a1 * 30 + 700, a2 * 38 + 200) - .15) / 1.3, 0, 1)
    c = np.clip((streak + 1.1) / 3.2, 0, 1) * where
    return np.clip((c - .12) * 1.5, 0, .7) * np.clip((e - .03) / .12, 0, 1)[:, None]


if __name__ == '__main__':
    t0 = time.time(); say = lambda *a: print('%5.0f s' % (time.time() - t0), *a, flush=True)
    P = puffs(); say(len(P), 'puffs')
    D = field(P, N, NY, CELL, CY, L); say('field')
    NZ = worley(96, 4, 1) * .55 + worley(96, 9, 2) * .28 + worley(96, 19, 3) * .17
    NZ = ((NZ - NZ.mean()) / NZ.std() * .16 + .56).clip(0, 1.1).astype(np.float32); say('noise')
    G = grid_density(D, NZ, CELL, CY, L); say('density', round(float((G > .01).mean()), 3))
    TT = tau_top(G, CY, SIGMA)
    S = [tau_side(G, CELL, CY, SIGMA * .8, a, s, .24) for a, s in ((0, 1), (0, -1), (2, 1), (2, -1))]; say('light')
    O = render(D, NZ, TT, *S, W, H, CELL, CY, L, TOP, BASE, SIGMA); say('render')
    a = O[..., 0]; ci = cirrus(W, H).astype(np.float32); say('cirrus')
    full = a + ci * (1 - a); f = np.where(full > 1e-4, ci * (1 - a) / np.maximum(full, 1e-4), 0)[..., None]
    light = O[..., [1, 2, 4, 5, 6, 7]] * (1 - f) + np.array([.82, .9, .8, .8, .8, .8], np.float32) * f
    far = O[..., 3] / 45000 * (1 - f[..., 0]) + .25 * f[..., 0]
    # colours run on under the transparent parts, so that filtering never drags in black
    hole = full < .004
    w = np.where(hole, 0, np.minimum(full, .3)).astype(np.float32); lf = np.dstack([light, far]) * w[..., None]
    blur = np.zeros_like(lf); bw = np.zeros_like(w)
    for sg in (W / 1024, W / 256, W / 48):
        bw += nd.gaussian_filter(w, sg, mode=('nearest', 'wrap'), truncate=2.5) * (1 if sg < W / 512 else .02 if sg < W / 100 else .0004)
        for c in range(7): blur[..., c] += nd.gaussian_filter(lf[..., c], sg, mode=('nearest', 'wrap'), truncate=2.5) * (1 if sg < W / 512 else .02 if sg < W / 100 else .0004)
    blur /= np.maximum(bw, 1e-9)[..., None]; thin = np.clip(full / .06, 0, 1)[..., None]
    lf = blur * (1 - thin) + np.dstack([light, far]) * thin; light, far = lf[..., :6], lf[..., 6]
    g8 = lambda x: np.clip(np.round(np.sqrt(np.clip(x, 0, 1)) * 255), 0, 255).astype(np.uint8)      # square root: more steps in the dark
    A = np.stack([g8(light[..., 0]), g8(light[..., 1]), np.clip(255 * far, 0, 255).astype(np.uint8), np.clip(np.round(full * 255), 0, 255).astype(np.uint8)], -1)
    B = np.stack([g8(light[..., k]) for k in (2, 3, 4, 5)], -1)
    os.makedirs(OUT, exist_ok=True)
    Image.fromarray(A, 'RGBA').save(os.path.join(OUT, 'clouds_a.webp'), quality=94, method=4, exact=True, alpha_quality=100)
    Image.fromarray(B, 'RGBA').save(os.path.join(OUT, 'clouds_b.webp'), quality=94, method=4, exact=True, alpha_quality=100)
    k = W // 256; small = np.stack([full, light[..., 0] * .5 + light[..., 1] * .5], -1).reshape(H // k, k, 256, k, 2).mean((1, 3))
    small = nd.gaussian_filter(small, (1.0, 1.6, 0), mode=('nearest', 'wrap', 'nearest'))
    Image.fromarray(np.dstack([np.round(small * 255), np.zeros(small.shape[:2])]).clip(0, 255).astype(np.uint8)).save(os.path.join(OUT, 'clouds_soft.webp'), lossless=True)
    say('done', [os.path.getsize(os.path.join(OUT, f)) // 1024 for f in ('clouds_a.webp', 'clouds_b.webp', 'clouds_soft.webp')], 'KB')
