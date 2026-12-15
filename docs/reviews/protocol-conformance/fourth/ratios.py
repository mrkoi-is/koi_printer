"""Additional independent ratio-specific maxima for TSPL 3.0 table, pp. 58–59."""

import sys
from pathlib import Path

from endpoints import _case, barcode, gate


def run(out):
    rows = []
    for sym in ["25", "25C", "25S", "25I", "39", "39C", "CODA", "ITF14", "11"]:
        form = "BARCODE " + sym
        for n, w in [(1, 2), (2, 5)]:
            limit = 10 if n == 1 else 5
            for k in [limit - 1, limit, limit + 1]:
                args, wire = barcode(form, k * n, k * w, k <= limit)
                rows.append(
                    _case("58–59", form, args, wire, f"{n}:{w} 最高 {limit} 倍")
                )
    tests = gate.prepare("tspl", rows)
    out.mkdir(parents=True, exist_ok=True)
    (out / "passed.json").unlink(missing_ok=True)
    gate.record_results("ratios", out, tests, *gate.observe(tests))


if __name__ == "__main__":
    run(Path(sys.argv[1]))
