"""Reproduce APG 10.13 parameter expectations from the reviewed fourth-round table."""

import csv
import json
import sys
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parent / "fourth"))
from endpoints import epson


def create(out):
    source = HERE.parent / "fourth/apg.tsv"
    if (
        sha256(source.read_bytes()).hexdigest()
        != "2ccb1515b8ee681f66beba3ba543d1bd78e3dc911446ad5df480ea2bb870389b"
    ):
        raise ValueError("Review changed model table")
    records = []
    for page, model, form, slot, limits, *_ in list(
        csv.reader(source.read_text().splitlines(), delimiter="\t")
    )[1:]:
        if ".." in limits:
            high = int(limits.split("..")[1])
            probes = [(high, True), (high + 1, False)]
        else:
            allowed = list(map(int, limits.split(",")))
            # Selectors with a nonzero lower bound are rejected by the generic
            # syntax layer before the device layer. Do not count those as APG probes.
            low = int(
                form.startswith("GS ( E")
                or form == "ESC ( A <fn=48>"
                or form in {"GS ( M <fn=1>", "GS ( M <fn=49>"}
            )
            probes = [(value, value in allowed) for value in range(low, 256)]
            probes.sort(key=lambda item: not item[1])
        for value, ok in probes:
            args, wire = epson(form, int(slot) - 1, value)
            if form == "GS ( E <fn=5>":
                args[1] = 2
                wire = wire[:-2] + bytes([2, 0])
            records.append(
                [model, form, slot, value, ok, list(map(str, args)), wire.hex(), page]
            )
    if len({tuple(r[:4]) for r in records}) != len(records):
        raise ValueError("Duplicate probe")
    out.mkdir(exist_ok=True, parents=True)
    (out / "fixtures.json").write_text(json.dumps(records))
    print(len(records), sum(r[4] for r in records))


if __name__ == "__main__":
    create(Path(sys.argv[1]))
