"""Step 2 of the light bake (needs numpy + Pillow): python tools/bake_light.py solids.txt

Turns the colliders written by dump_solids.gd into voxels, then works out for every
cubic metre how much sky it sees (R) and how much sunlight bounces into it (G).
Writes assets/tex/light.png: 32 slices of 208 x 208, eight per row.
"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image

X0, Z0, SIZE, HIGH, F = -104, -104, 208, 32, 2  # F voxels per metre
nx, ny, nz = SIZE * F, HIGH * F, SIZE * F
solid = np.zeros((ny, nz, nx), bool)
sun = np.array([0.0, 1.0, 0.0])


def mark(p):
    i = np.floor((p - [X0, 0, Z0]) * F).astype(int)
    ok = (i >= 0).all(1) & (i < [nx, ny, nz]).all(1)
    i = i[ok]
    solid[i[:, 1], i[:, 2], i[:, 0]] = True


for line in open(sys.argv[1]):
    k, *v = line.split()
    v = np.array(v, float).reshape(-1, 3)
    if k == "sun":
        sun = v[0] / np.linalg.norm(v[0])
    elif k == "box":
        c, bx, by, bz, s = v
        n = np.maximum(np.ceil(s * F * 1.3).astype(int), 1)
        g = np.stack(np.meshgrid(*[(np.arange(m) + 0.5) / m - 0.5 for m in n], indexing="ij"), -1).reshape(-1, 3) * s
        mark(c + g @ np.array([bx, by, bz]))
    else:
        a, b, c = v
        m = int(max(np.linalg.norm(b - a), np.linalg.norm(c - a), np.linalg.norm(c - b)) * F * 1.5) + 1
        u, w = np.meshgrid(np.arange(m + 1) / m, np.arange(m + 1) / m)
        keep = u + w <= 1
        mark(a + u[keep][:, None] * (b - a) + w[keep][:, None] * (c - a))
print("solid voxels", solid.mean())


def shifted(a, d, fill):
    """a[i + d]; outside the volume is fill, below the ground repeats the bottom."""
    out = np.full_like(a, fill)
    src, dst = [], []
    for size, k in zip(a.shape, d):
        if abs(k) >= size:
            return out
        src.append(slice(max(k, 0), size + min(k, 0)))
        dst.append(slice(max(-k, 0), size + min(-k, 0)))
    out[tuple(dst)] = a[tuple(src)]
    return out


def coarse(a):
    return a.reshape(HIGH, F, SIZE, F, SIZE, F).mean((1, 3, 5))


air = ~solid
weight = np.maximum(coarse(air.astype(np.float32)), 1e-4)
order = np.array([sun[1], sun[2], sun[0]])


def open_along(d, reach):
    seen = np.ones_like(solid)
    last = None
    for t in np.arange(1.0, reach * F, 1.0):
        k = tuple(np.round(d * t).astype(int))
        if k != last and k != (0, 0, 0):
            if k[0] >= ny:
                break
            seen &= ~shifted(solid, k, False)
            last = k
    return seen


# Sky: cosine-free average over the upper half, brighter overhead.
rng = np.random.default_rng(3)
N = 28
sky = np.zeros((HIGH, SIZE, SIZE), np.float32)
total = 0.0
for i in range(N):
    y = (i + 0.5) / N
    a = i * 2.39996 + 0.4
    r = np.sqrt(1 - y * y)
    w = 0.6 + 0.4 * y
    sky += w * coarse((open_along(np.array([y, r * np.sin(a), r * np.cos(a)]), 34) & air).astype(np.float32))
    total += w
sky = sky / total / weight

# Sunlit surfaces glow into the rooms: gather from solid neighbours that see the sun.
lit = open_along(order, 60) & air
near = np.zeros_like(solid)
for d in [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]:
    near |= shifted(solid, d, d[0] == -1)
glow = np.maximum(coarse((lit & near).astype(np.float32)) * 1.6, 0).clip(0, 1)
hard = coarse(solid.astype(np.float32)) > 0.45
bounce = np.zeros_like(sky)
M = 48
for i in range(M):
    y = 1 - 2 * (i + 0.5) / M
    a = i * 2.39996
    r = np.sqrt(1 - y * y)
    d = np.array([y, r * np.sin(a), r * np.cos(a)])
    free = np.ones_like(sky)
    for t in range(1, 15):
        k = tuple(np.round(d * t).astype(int))
        g = shifted(glow, k, 0.0)
        bounce += free * g * 0.8 / M
        free *= (1 - g) * ~shifted(hard, k, False)
bounce += 0.10 * sky * (sky > 0.02)

# Fill the walls themselves from the air beside them, so filtering never reads black.
for _ in range(2):
    for f in (sky, bounce):
        acc, cnt = np.zeros_like(f), np.zeros_like(f)
        ok = (weight > 0.2).astype(np.float32)
        for d in [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]:
            acc += shifted(f * ok, d, 0.0)
            cnt += shifted(ok, d, 0.0)
        f[ok == 0] = (acc / np.maximum(cnt, 1))[ok == 0]
sky = np.clip(sky * 1.25, 0, 1) ** 0.9
bounce = np.clip(bounce * 1.5, 0, 1)
print("sky", sky.mean(), "bounce", bounce.mean(), bounce.max())
sheet = np.zeros((4 * SIZE, 8 * SIZE, 3), np.uint8)
for y in range(HIGH):
    r, c = divmod(y, 8)
    sheet[r * SIZE:(r + 1) * SIZE, c * SIZE:(c + 1) * SIZE, 0] = sky[y] * 255
    sheet[r * SIZE:(r + 1) * SIZE, c * SIZE:(c + 1) * SIZE, 1] = bounce[y] * 255
Image.fromarray(sheet).save(Path(__file__).resolve().parents[1] / "assets" / "tex" / "light.png")
