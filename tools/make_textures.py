"""Generate every texture of the factory map (needs numpy + Pillow). All original, all tileable."""
import math
import random
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = Path(__file__).resolve().parents[1] / "assets" / "tex"
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(11)
random.seed(11)
N = 1024


def fbm(beta=1.8, n=N, lo=1, ax=1.0, ay=1.0):
    """Tileable fractal noise, 0..1. ax/ay stretch it (small ay = vertical streaks)."""
    fy, fx = np.meshgrid(np.fft.fftfreq(n) * n, np.fft.rfftfreq(n) * n, indexing="ij")
    r = np.hypot(fx / ax, fy / ay)
    amp = np.where(r >= lo, 1 / np.maximum(r, 1) ** (beta / 2 + 0.5), 0)
    x = np.fft.irfft2(amp * np.exp(2j * np.pi * rng.random(r.shape)), (n, n))
    x = (x - x.mean()) / x.std()
    return np.clip(0.5 + x * 0.2, 0, 1)


def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, m):
    return np.asarray(a) * (1 - m[..., None]) + np.asarray(b) * m[..., None]


def solid(c):
    return np.broadcast_to(np.array(c, float), (N, N, 3)).copy()


def cracks(width=0.012):
    a, b = fbm(2.4, lo=2), fbm(2.2, lo=3)
    return np.maximum(1 - step(np.abs(a - 0.5), 0, width), (1 - step(np.abs(b - 0.5), 0, width * 0.7)) * step(a, 0.5, 0.6))


def save(name, rgb, height=None, strength=2.0, size=N):
    im = Image.fromarray((np.clip(rgb, 0, 1) * 255).astype("uint8"))
    im.resize((size, size), Image.LANCZOS).save(OUT / f"{name}.jpg", quality=90)
    if height is not None:
        dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength * 8
        dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength * 8
        n = np.dstack([-dx, dy, np.ones_like(dx)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        im = Image.fromarray(((n * 0.5 + 0.5) * 255).astype("uint8"))
        im.resize((size, size), Image.LANCZOS).save(OUT / f"{name}_n.jpg", quality=92)


# Shared noise: R = soft clouds, G = fine detail, B = vertical streaks.
Image.fromarray((np.dstack([fbm(2.6), fbm(1.4, lo=6), fbm(1.8, ax=1.0, ay=0.08)]) * 255).astype("uint8")).resize((512, 512), Image.LANCZOS).save(OUT / "noise.png")

# Weathered concrete with peeling plaster.
big, mid, fine, st = fbm(2.6, lo=2), fbm(1.8, lo=4), fbm(0.7, lo=30), fbm(1.7, ax=1, ay=0.1)
c = mix(solid((0.56, 0.53, 0.48)), (0.70, 0.67, 0.61), big)
peel = step(fbm(2.0, lo=3), 0.60, 0.625)
c = mix(c, (0.50, 0.465, 0.42), peel * 0.75)
c *= (0.80 + 0.40 * fine)[..., None] * (0.82 + 0.32 * mid)[..., None]
c = mix(c, (0.20, 0.18, 0.15), step(st, 0.56, 0.85) * 0.40)
cr = cracks()
c = mix(c, (0.13, 0.12, 0.10), cr * 0.75)
save("concrete", c, mid * 0.25 + fine * 0.22 - peel * 0.25 - cr * 0.3, 1.6)

# Bricks, 8 x 24 per tile, irregular and mortared.
ROWS, COLS = 24, 8
yy, xx = np.mgrid[0:N, 0:N] / N
wx, wy = (fbm(1.6, lo=8) - 0.5) * 0.010, (fbm(1.6, lo=8) - 0.5) * 0.008
v = (yy + wy) * ROWS
row = np.floor(v).astype(int)
u = (xx + wx) * COLS + (row % 2) * 0.5
col = np.floor(u).astype(int)
fu, fv = u - col, v - row
edge = np.minimum(np.minimum(fu, 1 - fu) * (ROWS / COLS), np.minimum(fv, 1 - fv))
brick = step(edge + (fine - 0.5) * 0.10, 0.05, 0.13)
rnd = rng.random((ROWS, COLS, 3))[row % ROWS, col % COLS]
c = mix(solid((0.60, 0.38, 0.27)), (0.76, 0.56, 0.42), rnd[..., 0])
c = mix(c, (0.42, 0.25, 0.19), step(rnd[..., 1], 0.80, 0.9) * 0.8)
c = mix(c, (0.80, 0.70, 0.58), step(fbm(2.0, lo=3), 0.60, 0.72) * 0.55)
c *= (0.72 + 0.56 * fine)[..., None]
c = mix(solid((0.56, 0.51, 0.44)) * (0.7 + 0.6 * fine)[..., None], c, brick)
gone = step(rnd[..., 2], 0.955, 0.96) * brick
c = mix(c, (0.20, 0.14, 0.11), gone * 0.8)
save("brick", c, brick * (0.6 + 0.25 * rnd[..., 1]) + fine * 0.15 - gone * 0.6, 1.1)

# Rusty painted steel.
a, b = fbm(2.0, lo=3), fbm(1.2, lo=10)
c = mix(solid((0.36, 0.17, 0.085)), (0.58, 0.30, 0.14), b)
c = mix(c, (0.20, 0.10, 0.06), step(a, 0.55, 0.8) * 0.7)
paint = step(fbm(2.0, lo=3) + (b - 0.5) * 0.35, 0.60, 0.64)
c = mix(c, (0.50, 0.50, 0.45), paint * 0.75)
c *= (0.75 + 0.5 * fine)[..., None]
save("rust", c, b * 0.4 + fine * 0.2 + paint * 0.25, 1.1)

# Ground covers.
def blades(n, count, cols, lmin, lmax, width):
    im = Image.new("RGB", (n, n), cols[0]); d = ImageDraw.Draw(im)
    for _ in range(count):
        x, y, a, l = random.random() * n, random.random() * n, random.random() * 6.28, random.uniform(lmin, lmax)
        k = random.choice(cols); s = random.uniform(0.7, 1.25)
        k = tuple(min(255, int(q * s)) for q in k)
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                if -40 < x + ox < n + 40 and -40 < y + oy < n + 40:
                    d.line((x + ox, y + oy, x + ox + math.cos(a) * l, y + oy + math.sin(a) * l), fill=k, width=width)
    return np.asarray(im) / 255.0


g = blades(N, 42000, [(44, 58, 24), (70, 92, 36), (92, 112, 48), (58, 78, 30), (122, 118, 66)], 8, 26, 2)
g *= (0.65 + 0.7 * fbm(2.0, lo=3))[..., None]
save("grass_ground", g, g.mean(2), 1.4)
dots = fbm(0.3, lo=60)
c = mix(solid((0.33, 0.27, 0.20)), (0.50, 0.43, 0.34), fbm(1.8, lo=3))
c = mix(c, (0.62, 0.58, 0.51), step(dots, 0.66, 0.74) * 0.8)
c *= (0.7 + 0.6 * fine)[..., None]
save("dirt", c, step(dots, 0.60, 0.8) * 0.5 + mid * 0.4, 1.3)


# Cut-out foliage. Colour is bled under the transparent area to avoid pale fringes.
def finish(im, name, size, base):
    im = im.resize((size, size), Image.LANCZOS)
    a = im.split()[3]
    bg = Image.new("RGBA", im.size, base + (255,)); bg.alpha_composite(im)
    blur = bg.convert("RGB"); blur.putalpha(a); blur.save(OUT / name)


def leaf(d, x, y, ang, l, w, colr):
    ca, sa = math.cos(ang), math.sin(ang)
    pts = [(0, 0), (.25, .75), (.5, 1), (.78, .6), (1, 0), (.78, -.6), (.5, -1), (.25, -.75)]
    d.polygon([(x + p * l * ca - q * w * sa, y + p * l * sa + q * w * ca) for p, q in pts], fill=colr + (255,))
    d.line((x, y, x + l * .9 * ca, y + l * .9 * sa), fill=tuple(int(k * 1.25) for k in colr) + (255,), width=3)


for name, cols in (("leaves", [(62, 92, 30), (80, 116, 38), (102, 138, 48), (48, 74, 26), (126, 150, 62)]),
                   ("leaves_b", [(74, 98, 44), (96, 116, 50), (120, 134, 62), (58, 80, 36), (146, 142, 74)])):
    im = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    for _ in range(13):
        a = random.random() * 6.28; r = random.uniform(300, 440)
        ex, ey = 512 + math.cos(a) * r, 512 + math.sin(a) * r
        d.line((512, 512, ex, ey), fill=(70, 56, 38, 255), width=7)
        for k in range(26):
            f = random.uniform(0.15, 1.0); px, py = 512 + (ex - 512) * f, 512 + (ey - 512) * f
            c0 = random.choice(cols); s = random.uniform(0.75, 1.15)
            leaf(d, px, py, a + random.uniform(-1.5, 1.5), random.uniform(56, 100), random.uniform(15, 25), tuple(int(q * s) for q in c0))
    finish(im, f"{name}.png", 512, cols[0])

im = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
for _ in range(150):
    x0 = random.gauss(512, 190); h = random.uniform(350, 960); lean = random.gauss(0, 150) + (x0 - 512) * .5
    c0 = random.choice([(78, 104, 38), (98, 128, 50), (60, 84, 30), (128, 138, 66), (150, 142, 84)]); w = random.uniform(8, 15)
    L, R = [], []
    for i in range(9):
        f = i / 8; x = x0 + lean * f * f; y = 1024 - h * f; ww = w * (1 - f) + 1
        L.append((x - ww, y)); R.append((x + ww, y))
    d.polygon(L + R[::-1], fill=c0 + (255,))
finish(im, "grass.png", 512, (78, 104, 38))

# Graffiti sheet: 4 original pieces side by side (2 x 2).
font = next((f for f in ("C:/Windows/Fonts/impact.ttf", "C:/Windows/Fonts/arialbd.ttf") if Path(f).exists()), None)
sheet = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
for i, (txt, fill, line, glow) in enumerate([("RUSH", (196, 120, 214), (40, 20, 60), (240, 236, 244)), ("FPV", (92, 196, 214), (20, 40, 70), (238, 240, 236)),
                                              ("SEND IT", (226, 92, 84), (50, 20, 24), (240, 232, 220)), ("BANDO", (128, 200, 112), (24, 50, 34), (236, 240, 230))]):
    im = Image.new("RGBA", (512, 512), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    size = {4: 215, 3: 270, 7: 145, 5: 185}[len(txt)]; f = ImageFont.truetype(font, size) if font else ImageFont.load_default(size)
    for _ in range(26):
        x, y, r = random.gauss(256, 110), random.gauss(256, 55), random.uniform(20, 60)
        d.ellipse((x - r, y - r, x + r, y + r), fill=glow + (255,))
    d.text((264, 264), txt, font=f, fill=line + (255,), anchor="mm", stroke_width=20, stroke_fill=line + (255,))
    d.text((256, 256), txt, font=f, fill=fill + (255,), anchor="mm", stroke_width=6, stroke_fill=(250, 250, 250, 255))
    for _ in range(8):
        x = random.uniform(110, 400); d.line((x, 300, x, random.uniform(350, 440)), fill=line + (220,), width=5)
    im = im.rotate(random.uniform(-7, 7), resample=Image.BICUBIC)
    a = np.asarray(im).astype(float); wear = np.asarray(Image.fromarray((fbm(1.4, lo=5) * 255).astype("uint8")).resize((512, 512))) / 255
    a[..., 3] *= step(wear, 0.28, 0.42) * 0.93
    sheet.paste(Image.fromarray(a.astype("uint8")), ((i % 2) * 512, (i // 2) * 512))
sheet.save(OUT / "graffiti.png")
# Lumpy puff for fire and smoke.
yy, xx = np.mgrid[0:N, 0:N] / (N / 2) - 1
lump, small = fbm(2.6, lo=2), fbm(1.7, lo=6)
a = step(1 - np.hypot(xx, yy) + (lump - 0.5) * 0.9 + (small - 0.5) * 0.35, 0.12, 0.62) * step(1 - np.hypot(xx, yy), 0.0, 0.15)
g = np.clip(0.62 + (small - 0.5) * 1.3 + (lump - 0.5) * 0.8 - yy * 0.18, 0, 1)
Image.fromarray((np.dstack([g, g, g, a]) * 255).astype("uint8")).resize((256, 256), Image.LANCZOS).save(OUT / "puff.png")
# Faded military camouflage, chipped at random.
one, two, chip = fbm(2.6, lo=3), fbm(2.6, lo=3), fbm(1.3, lo=10)
c = solid((0.36, 0.37, 0.22))
c = mix(c, (0.24, 0.27, 0.15), step(one, 0.52, 0.54))
c = mix(c, (0.40, 0.31, 0.20), step(two, 0.58, 0.60))
c = mix(c, (0.13, 0.13, 0.11), step(one - two, 0.17, 0.19))
c *= (0.86 + 0.28 * fine)[..., None]
c = mix(c, (0.47, 0.43, 0.34), step(fbm(2.0, lo=2), 0.55, 0.9) * 0.45)  # dust
bare = step(chip, 0.80, 0.83)
c = mix(c, (0.30, 0.20, 0.14), bare * 0.8)
save("camo", c, fine * 0.10 - bare * 0.3 + mid * 0.08, 0.8, 512)
# --- Ruined housing blocks: painted plaster, gouged stucco bands, bare wood, rubble. ---
def drip(k=0.05, lo=0.55, hi=0.85):
    return step(fbm(1.7, ax=1.0, ay=k), lo, hi)


# Pale painted plaster: stains, hairline cracks, scabs where paint and skin have fallen.
big, mid, fine, grit = fbm(2.8), fbm(1.7, lo=5), fbm(0.8, lo=40), fbm(0.35, lo=120)
c = mix(solid((0.60, 0.60, 0.575)), (0.70, 0.695, 0.665), big)
c = mix(c, (0.50, 0.50, 0.48), step(mid, 0.55, 0.85) * 0.45)
field = fbm(2.3, lo=3) + (fine - 0.5) * 0.10
scab, skin = step(field, 0.655, 0.665), step(field, 0.64, 0.668)
c = mix(c, (0.80, 0.79, 0.76), (skin - scab).clip(0, 1) * 0.6)  # bright torn edge
c = mix(c, np.array((0.43, 0.41, 0.375)), scab)
c = mix(c, (0.30, 0.285, 0.25), drip() * 0.38)
c = mix(c, (0.36, 0.37, 0.30), step(fbm(2.2, lo=2), 0.62, 0.9) * 0.4)
cr = cracks(0.006)
c = mix(c, (0.30, 0.29, 0.27), cr * 0.45)
c *= (0.90 + 0.20 * fine)[..., None] * (0.93 + 0.14 * grit)[..., None]
save("plaster", c, mid * 0.18 + fine * 0.12 + grit * 0.05 - scab * 0.35 * (0.8 + 0.6 * fine) - cr * 0.25, 0.55)

# Stucco thrown on by hand and gouged by weather: deep horizontal scoops.
sc = fbm(1.5, lo=9, ax=0.7, ay=1.6)
ridge = 1 - np.abs(fbm(2.1, lo=4, ax=0.8, ay=1.7) - 0.5) * 7
gouge = np.clip(ridge, 0, 1) ** 1.5
c = mix(solid((0.545, 0.54, 0.515)), (0.67, 0.665, 0.64), sc)
c = mix(c, (0.27, 0.262, 0.24), gouge * step(sc, 0.30, 0.6) * 0.42)
c = mix(c, (0.33, 0.32, 0.285), drip(0.08) * 0.42)
c *= (0.84 + 0.32 * fine)[..., None]
save("stucco", c, sc * 0.45 - gouge * 0.5 + fine * 0.08, 0.6)

# Board-marked structural concrete, calmer than the first one so it reads right far away.
yy = np.mgrid[0:N, 0:N][0] / N
board = np.floor(yy * 10)
tone = rng.random(10)[board.astype(int) % 10]
seam = 1 - step(np.abs(yy * 10 - board - 0.5) * 2, 0.0, 1.0)
seam = step(np.abs((yy * 10) % 1 - 0.5), 0.475, 0.497)
c = mix(solid((0.47, 0.455, 0.425)), (0.60, 0.585, 0.55), 0.55 * big + 0.45 * mid)
c *= (0.93 + 0.12 * tone)[..., None]
c = mix(c, (0.27, 0.26, 0.235), seam * 0.38)
spall = step(fbm(2.1, lo=4) + (fine - 0.5) * 0.12, 0.69, 0.70)
c = mix(c, (0.38, 0.345, 0.30), spall * 0.8)
c = mix(c, (0.22, 0.21, 0.185), drip(0.06) * 0.42)
c = mix(c, (0.42, 0.27, 0.16), drip(0.04, 0.70, 0.95) * 0.35)  # rust from the bars inside
holes = step(fbm(0.2, lo=90), 0.80, 0.86)
c = mix(c, (0.18, 0.17, 0.155), holes * 0.6)
c *= (0.88 + 0.24 * fine)[..., None]
save("cast", c, fine * 0.18 + mid * 0.12 - seam * 0.2 - spall * 0.35 - holes * 0.3, 0.5)

# Grey weathered timber, grain along the vertical, boards 1/6 of the tile wide.
xx = np.mgrid[0:N, 0:N][1] / N
plank = np.floor(xx * 6).astype(int) % 6
off = rng.integers(0, N, 6)[plank]
grain = fbm(1.1, lo=12, ax=1.0, ay=0.035)
rows = np.mgrid[0:N, 0:N][0]
grain = grain[(rows + off) % N, np.mgrid[0:N, 0:N][1]]
c = mix(solid((0.36, 0.315, 0.26)), (0.58, 0.535, 0.465), grain)
c *= (0.82 + 0.36 * rng.random(6)[plank])[..., None]
gap = step(np.abs((xx * 6) % 1 - 0.5), 0.47, 0.49)
c = mix(c, (0.10, 0.085, 0.07), gap * 0.9)
c = mix(c, (0.62, 0.60, 0.55), step(fbm(1.8, lo=6, ax=1, ay=0.3), 0.62, 0.70) * 0.55)  # last flakes of paint
save("wood", c, grain * 0.6 - gap * 0.8, 0.6, 512)
print(sum(p.stat().st_size for p in OUT.iterdir() if p.suffix in (".png", ".jpg")) // 1024, "KB")
