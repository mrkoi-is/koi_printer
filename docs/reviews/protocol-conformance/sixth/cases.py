"""Cross-check printed page numbers and exercise frozen native syntax on both sides of each threshold."""

import csv
import json
import re
import sys
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(1, str(ROOT))
from tool import check_second as gate


def variants(version):
    base, *suffix = version.split()
    major, minor, *patch = map(int, base[1:].split("."))

    def release(m, n):
        return " ".join([f"{base[0]}{m}.{n:02}", *suffix])

    if patch:
        yield f"{release(major, minor)}.{patch[0] - 1}", "unsupportedFirmware"
        yield base.rsplit(".", 1)[0], "unknownFirmware"
        yield f"{release(major, minor)}.{patch[0] + 1}", "ok"
    else:
        yield (
            release(major, minor - 1) if minor else release(major - 1, 99),
            "unsupportedFirmware",
        )
        yield release(major, minor + 1), "ok"
    yield version, "ok"
    yield "unknown", "unknownFirmware"
    yield "A9.99 EZ" if base.startswith("V") else "V9.99 EZ", "unknownFirmware"
    if base.startswith("A") and suffix:
        yield base, "unknownFirmware"
        yield base + (" EZD" if suffix != ["EZD"] else " EZC"), "unknownFirmware"


def generate(out, manual):
    if (
        sha256(manual.read_bytes()).hexdigest()
        != "fd6738b92f4e2986cc18d66896be83c31991091faa8122cbc3676ee0866c8f15"
    ):
        raise ValueError("Review changed manual")
    pages = manual.read_text().split("--- PAGE ")
    samples = gate.generate("tspl", extended=True)
    if gate.signature(samples) != json.loads(gate.LOCK.read_text())["tspl"]:
        raise ValueError("TSPL inputs changed")
    cases = []
    for p, v, forms in list(
        csv.reader((HERE / "thresholds.tsv").read_text().splitlines(), delimiter="\t")
    )[1:]:
        if v.replace(" ", "") not in re.sub(r"\s", "", pages[int(p) + 18]):
            raise ValueError((p, v))
        for form in forms.split("|"):
            matches = [
                r for r in samples if r["command"] == form and "bytes" in r["expected"]
            ]
            chosen = matches[:1]
            if form == "GETSENSOR()":
                chosen = [
                    r
                    for r in matches
                    if ("BATTERY" in r["args"][1]) == v.startswith("A")
                ]
            if form.startswith("DMATRIX"):
                chosen = [
                    next(r for r in matches if r["args"][7] == shape)
                    for shape in (["0", "1"] if v.startswith("V8") else ["0"])
                ]
            for r in chosen:
                args = list(r["args"])
                wire = bytes(r["expected"]["bytes"])
                if form.startswith("DMATRIX") and v.startswith("V6"):
                    args[7] = ""
                    wire = wire.replace(b",a0,", b",", 1)
                for version, result in variants(v):
                    cases.append([form, args, wire.hex(), version, result, int(p)])
            if not chosen:
                raise ValueError(form)
    if len({json.dumps([f, a, v]) for f, a, _, v, *_ in cases}) != len(cases):
        raise ValueError("duplicate")
    out.mkdir(exist_ok=True, parents=True)
    (out / "versions.json").write_text(json.dumps(cases))
    print(len(cases), len({r[0] for r in cases}))


if __name__ == "__main__":
    generate(Path(sys.argv[1]), Path(sys.argv[2]))
