"""TSPL 3.0 manual thresholds with frozen independent syntax fixtures."""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parents[3]))
from tool import check_second as gate


def create(out):
    samples = gate.generate("tspl", extended=True)
    if gate.signature(samples) != json.loads(gate.LOCK.read_text())["tspl"]:
        raise ValueError("TSPL inputs changed")
    cases = []

    def add(form, page, before, at, unit=None, custom=None):
        if custom:
            args, wire = custom
            expected = wire.encode().hex()
        else:
            row = next(
                r
                for r in samples
                if r["command"] == form
                and "bytes" in r["expected"]
                and (not unit or r["args"][0] == unit)
            )
            args = row["args"]
            expected = bytes(row["expected"]["bytes"]).hex()
        for version, verdict in [
            (before, "unsupportedFirmware"),
            (at, "ok"),
            ("unknown", "unknownFirmware"),
        ]:
            cases.append([form, args, expected, version, verdict, page])

    for form, page, old, new in [
        ("AUTODETECT", 8, "6.85", "6.86"),
        ("AUTODETECT <size>", 8, "6.85", "6.86"),
        ("BOX RADIUS", 70, "5.27", "5.28"),
        ("DELAY", 41, "6.33", "6.34"),
        ("LIMITFEED", 35, "6.33", "6.34"),
        ("LIMITFEED <paper>", 35, "6.98.6", "6.98.7"),
        ("ELLIPSE", 73, "6.90", "6.91"),
        ("EOJ", 39, "6.38", "6.39"),
        ("TLC39", 65, "6.88", "6.89"),
        ("MPDF417", 90, "6.60", "6.61"),
    ]:
        add(form, page, "V" + old + " EZ", "V" + new + " EZ")
    for symbol, old, new in [
        ("TELEPEN", 88, 89),
        ("TELEPENN", 88, 89),
        ("PLANET", 88, 89),
        ("CODE49", 88, 89),
        ("DPI", 90, 91),
        ("DPL", 90, 91),
        ("LOGMARS", 87, 88),
    ]:
        add("BARCODE " + symbol, 55, f"V6.{old} EZ", f"V6.{new} EZ")
    for form, page in [("GAP", 3), ("BLINE", 9), ("SIZE", 1), ("OFFSET", 11)]:
        add(form, page, "V6.26 EZ", "V6.27 EZ", "dot")
        if form in ("GAP", "BLINE"):
            for unit, v, wire in [("mm", "26", "26 mm,0 mm"), ("inch", "2", "2,0")]:
                add(
                    form,
                    page,
                    "V6.20 EZ",
                    "V6.21 EZ",
                    custom=([unit, v, "0"], form + " " + wire + "\r\n"),
                )
    for old, new in [("A2.09", "A2.10"), ("V8.12", "V8.13")]:
        add("SIZE <width>", 1, old, new, "mm")
    unique = {json.dumps(r): r for r in cases}
    if len(unique) != 80:
        raise ValueError(len(unique))
    (out / "versions.json").write_text(json.dumps(list(unique.values())))
    print(len(unique))


if __name__ == "__main__":
    create(Path(sys.argv[1]))
