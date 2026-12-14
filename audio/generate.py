"""Synthesize a seeded stereo lakeshore ambience as 16-bit PCM."""
import argparse
import math
import random
import sys
import wave
from array import array

RATE = 48_000


def generate(path, duration, seed):
    rng = random.Random(seed)
    wind = [0.0, 0.0]
    water = [0.0, 0.0]
    samples = array("h")
    calls = [(duration * position, 0.28, frequency, pan)
             for position, frequency, pan in ((0.23, 1810, -0.55), (0.26, 2020, -0.55),
                                                (0.66, 2340, 0.54), (0.69, 2130, 0.54))]
    for index in range(round(duration * RATE)):
        time = index / RATE
        fade = min(1.0, time / 0.7, (duration - time) / 0.9)
        birds = [0.0, 0.0]
        for start, length, frequency, pan in calls:
            age = time - start
            if 0.0 <= age < length:
                envelope = math.sin(math.pi * age / length) ** 2
                phase = math.tau * (frequency * age + 980 * age * age)
                call = 0.045 * envelope * (math.sin(phase) + 0.16 * math.sin(2 * phase))
                birds[0] += call * (1.0 - pan)
                birds[1] += call * (1.0 + pan)
        for channel in range(2):
            wind[channel] += 0.015 * (rng.uniform(-1, 1) - wind[channel])
            water[channel] += 0.14 * (rng.uniform(-1, 1) - water[channel])
            swell = (0.5 + 0.5 * math.sin(math.tau * (0.43 * time + 0.09 * channel))) ** 3
            gust = 0.68 + 0.32 * math.sin(math.tau * 0.18 * time)
            value = fade * (0.35 * gust * wind[channel] + (0.035 + 0.22 * swell) * water[channel] + birds[channel])
            samples.append(round(32767 * value))

    if sys.byteorder == "big":
        samples.byteswap()
    with wave.open(path, "wb") as output:
        output.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
        output.writeframes(samples.tobytes())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output")
    parser.add_argument("--seconds", type=float, default=12.0)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    if not math.isfinite(args.seconds) or args.seconds <= 0:
        parser.error("--seconds must be a finite positive number")
    generate(args.output, args.seconds, args.seed)
