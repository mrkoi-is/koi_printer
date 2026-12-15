"""Generate immutable test rows using exact fractions and incoming error contributions."""

import sys
from fractions import Fraction
from pathlib import Path


def pixel(x, y):
    return (
        (31 * x + 7 * y) % 256,
        (13 * x + 59 * y) % 256,
        (237 - 15 * x - 37 * y) % 256,
        [0, 1, 96, 127, 128, 193, 254, 255, 255][(x + 2 * y) % 9],
    )


def bitmap(threshold, diffuse):
    errors = {}
    result = []
    for y in range(5):
        row = 0
        for x in range(9):
            r, g, b, a = pixel(x, y)
            gray = 255 - a + Fraction((299 * r + 587 * g + 114 * b) * a, 255000)
            if diffuse:
                gray += sum(
                    errors.get((x + dx, y + dy), 0) * w
                    for dx, dy, w in [(-1, 0, 7), (1, -1, 3), (0, -1, 5), (-1, -1, 1)]
                )
            black = gray < threshold
            errors[x, y] = (gray - (0 if black else 255)) / 16
            if black:
                row += 1 << (15 - x)
        result.append(f"{row:04X}")
    return "".join(result)


def table():
    return "".join(f"{t}\t{bitmap(t, False)}\t{bitmap(t, True)}\n" for t in range(256))


if __name__ == "__main__":
    Path(sys.argv[1]).write_text(table())
