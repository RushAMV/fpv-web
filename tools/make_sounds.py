"""Generate the drone sounds (needs numpy). Every file is synthesised; no recordings.

The motor loop was shaped to match the spectrum of real high-speed 5" quads: a
blade-pass whine with strong overtones up to 8 kHz. It is rendered at a 1000 Hz
blade-pass pitch; the game plays it four times, once per motor, and repitches each.
"""
import wave
from pathlib import Path
import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "assets"
rng = np.random.default_rng(7)


def noise(n, shape):
    """Seamlessly looping noise: random phases under a spectrum given by shape(freq)."""
    f = np.fft.rfftfreq(n, 1 / RATE)
    x = np.fft.irfft(shape(f) * np.exp(2j * np.pi * rng.random(f.size)), n)
    return x / x.std()


def save(name, x, peak=0.85):
    x = np.asarray(x) / np.abs(x).max() * peak
    with wave.open(str(OUT / name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())
    print(name, len(x) / RATE, "s")


# Motor: harmonics of the 1000 Hz blade pass plus weak shaft tones (3 blades).
n = RATE
t = np.arange(n) / RATE
wobble = noise(n, lambda f: (f > 0) * (f < 45) * 1.0) * 0.22  # smears the lines like a real motor
flutter = 1 + 0.10 * noise(n, lambda f: (f > 2) * (f < 60) * 1.0)
x = np.zeros(n)
for k, a in enumerate([0.75, 0.95, 0.85, 0.80, 0.42, 0.30, 0.18, 0.12, 0.07], 1):
    x += a * np.sin(2 * np.pi * 1000 * k * t + k * wobble + rng.random() * 6.28)
for k, a in [(1, 0.10), (2, 0.13), (4, 0.12), (5, 0.10), (7, 0.09), (8, 0.07)]:
    x += a * np.sin(2 * np.pi * 333 * k * t + k * wobble / 3 + rng.random() * 6.28)
x = np.tanh(x * flutter * 0.55)
x += 0.07 * noise(n, lambda f: np.exp(-((f - 4500) / 2600) ** 2))
save("motor_loop.wav", x)

# Prop wash: broadband air chopped by the blades.
save("prop_wash.wav", noise(2 * RATE, lambda f: (f > 60) / (1 + (f / 900) ** 1.6))
     * (1 + 0.25 * noise(2 * RATE, lambda f: (f > 1) * (f < 25) * 1.0)), 0.7)

# Wind over the camera: low rumble with gusts.
save("wind_loop.wav", noise(3 * RATE, lambda f: (f > 25) / (1 + (f / 260) ** 1.9))
     * (1 + 0.3 * np.clip(noise(3 * RATE, lambda f: (f > 0) * (f < 5) * 1.0), -2, 2)), 0.8)

# Crash: thud, plastic crack and debris ticks.
n = int(RATE * 0.9)
t = np.arange(n) / RATE
x = 1.2 * np.sin(2 * np.pi * (70 * t + 40 * (1 - np.exp(-t * 25)) / 25)) * np.exp(-t * 14)
x += 0.5 * noise(n, lambda f: (f > 400) / (1 + (f / 2500) ** 2)) * np.exp(-t * 28)
for at in (0.07, 0.13, 0.22, 0.31, 0.45, 0.6):
    e = np.where(t > at, np.exp(-(t - at) * 90), 0)
    x += 0.35 * (1 - at) * np.sin(2 * np.pi * rng.uniform(1400, 3800) * t) * e
save("crash.wav", x)

# Explosion: hard crack, deep falling boom, long rolling tail.
n = int(RATE * 3.2)
t = np.arange(n) / RATE
x = 1.5 * np.sin(2 * np.pi * (34 * t + 70 * (1 - np.exp(-t * 9)) / 9)) * np.exp(-t * 3.2)
x += 1.1 * noise(n, lambda f: (f > 20) / (1 + (f / 180) ** 1.7)) * np.exp(-t * 1.9)
x += 0.9 * noise(n, lambda f: (f > 200) / (1 + (f / 1800) ** 1.5)) * np.exp(-t * 11)
x += 0.16 * noise(n, lambda f: (f > 900) / (1 + (f / 3500) ** 2)) * np.exp(-t * 2.4) * (t > 0.12)
x = np.tanh(x * 1.6) * np.minimum(1, t * 900) * np.minimum(1, (t[-1] - t) * 4)
save("explosion.wav", x, 0.95)

# Gun shot: sharp crack with a short thump.
n = int(RATE * 0.35)
t = np.arange(n) / RATE
x = 1.0 * noise(n, lambda f: (f > 300) / (1 + (f / 3000) ** 1.6)) * np.exp(-t * 55)
x += 0.9 * np.sin(2 * np.pi * (95 * t + 160 * (1 - np.exp(-t * 60)) / 60)) * np.exp(-t * 26)
x += 0.18 * noise(n, lambda f: (f > 150) / (1 + (f / 900) ** 2)) * np.exp(-t * 11)
save("gun.wav", np.tanh(x * 1.5) * np.minimum(1, (t[-1] - t) * 40), 0.9)

# Hit on the airframe: metallic clank.
n = int(RATE * 0.3)
t = np.arange(n) / RATE
x = sum(a * np.sin(2 * np.pi * f * t + a) * np.exp(-t * d) for f, a, d in ((610, 1, 30), (1370, .8, 38), (2290, .6, 45), (3710, .4, 60)))
x += 1.2 * noise(n, lambda f: (f > 500) / (1 + (f / 4000) ** 2)) * np.exp(-t * 70)
save("hit.wav", x, 0.8)

# Missile motor (loop) and the lock-on beep.
save("missile_loop.wav", noise(RATE, lambda f: (f > 120) / (1 + (f / 1100) ** 1.5)) + 0.5 * np.sin(2 * np.pi * 140 * np.arange(RATE) / RATE), 0.8)
t = np.arange(int(RATE * 0.09)) / RATE
save("lock.wav", np.sin(2 * np.pi * 1850 * t) * np.minimum(1, t * 400) * np.minimum(1, (t[-1] - t) * 400), 0.5)

# Lesson finished: two soft bell notes.
t = np.arange(int(RATE * 0.55)) / RATE
x = np.zeros_like(t)
for at, f in ((0.0, 880), (0.11, 1318.5)):
    u = np.maximum(t - at, 0)
    x += (t >= at) * (np.sin(2 * np.pi * f * u) + 0.3 * np.sin(4 * np.pi * f * u)) * np.exp(-u * 9) * np.minimum(1, u * 300)
save("ding.wav", x * np.minimum(1, (t[-1] - t) * 30), 0.6)

# Video link cut off: a hard click, then stuttering digital hash that dies away.
n = int(RATE * 0.95)
t = np.arange(n) / RATE
hold = np.repeat(rng.normal(size=n // 9 + 1), 9)[:n] * 0.5 + 0.4 * rng.normal(size=n)
gate = np.repeat(rng.random(n // 1100 + 1) > 0.32, 1100)[:n]
buzz = np.sign(np.sin(2 * np.pi * 118 * t)) * 0.35
x = (hold + buzz) * (0.25 + 0.75 * gate) * np.exp(-t * 2.6) * np.minimum(1, (t[-1] - t) * 20)
x[:500] += 2.5 * np.exp(-np.arange(500) / 90)
save("signal_lost.wav", np.tanh(x), 0.55)
