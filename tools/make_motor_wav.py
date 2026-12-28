"""Generate a tiny, seamlessly loopable quadcopter motor hum WAV (no external assets)."""
import math
import struct
import wave
from pathlib import Path

RATE = 22050
DURATION = 0.5  # All frequency/amplitude components use integer cycles for a clean loop.
FUNDAMENTAL = 180.0
COUNT = int(RATE * DURATION)
OUT = Path(__file__).resolve().parents[1] / "assets" / "motor_loop.wav"
OUT.parent.mkdir(parents=True, exist_ok=True)

samples = []
for i in range(COUNT):
    t = i / RATE
    # Harmonic buzz approximating four brushless motors beating slightly.
    s = (
        0.55 * math.sin(2 * math.pi * FUNDAMENTAL * t)
        + 0.28 * math.sin(2 * math.pi * FUNDAMENTAL * 2 * t + 0.4)
        + 0.14 * math.sin(2 * math.pi * FUNDAMENTAL * 3 * t + 1.1)
        + 0.08 * math.sin(2 * math.pi * FUNDAMENTAL * 5 * t)
    )
    s *= 0.85 + 0.15 * math.sin(2 * math.pi * 8.0 * t)  # 4 cycles in 0.5 s
    s = max(-1.0, min(1.0, s * 0.65))
    samples.append(int(s * 32767))

with wave.open(str(OUT), "wb") as wav:
    wav.setnchannels(1)
    wav.setsampwidth(2)
    wav.setframerate(RATE)
    wav.writeframes(struct.pack("<" + "h" * COUNT, *samples))

print(f"Wrote {OUT} ({OUT.stat().st_size} bytes, {COUNT} frames)")
