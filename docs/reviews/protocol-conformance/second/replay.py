"""Rebuild independent inputs, then recheck each ID through both public APIs."""

import csv
from importlib import import_module
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool import verify_stability


def graphics():
    from tool.conformance.second.escpos import _case
    from struct import pack

    for x in (1023, 1024):
        pixels = b"\x81" * (x * 8)
        record = pack("<HH", x, 1) + pixels
        first = pack("<HH", 1, 1) + b"\xaa" * 8
        yield _case(
            95,
            "FS q <image>",
            [x, 1, pixels.hex()],
            b"\x1cq\x01" + record if x == 1023 else None,
            "单图横向 1023 字节上界",
        )
        yield _case(
            95,
            "FS q",
            [(first + record).hex()],
            b"\x1cq\x02" + first + record if x == 1023 else None,
            "第二幅图横向 1023 字节上界",
        )
    for style, width in [("(", 2), ("8", 4)]:
        for color in (48, 49, 50, 51, 52, 255):
            body = bytes([48, 113, 48, 1, 1, color, 1, 0, 1, 0, 129])
            frame = b"\x1d" + style.encode() + b"L" + len(body).to_bytes(width, "little") + body
            yield _case(
                159,
                f"GS {style} L <fn=113>",
                [1, 1, color, 1, 1, "81"],
                frame if 49 <= color <= 51 else None,
                "列位图颜色表 49 至 51",
            )


def run(out):
    out.mkdir()
    snapshot = verify_stability.snapshot()
    gate.core.write(out / "sources.json", snapshot)
    lock = json.loads(gate.LOCK.read_text())
    groups = {}
    extras = []
    for k in gate.SUITES:
        base = gate.generate(k, extended=True)
        if gate.signature(base) != lock[k]:
            raise ValueError(k)
        groups[k] = base
        for type_ in ("choices", "bounds"):
            m = import_module(k.split(".")[-1].lower() + "_" + type_)
            extras.extend(
                m.requests(k.split(".")[0], gate.core.manuals.digest)
                if k.endswith(".sgd")
                else gate.prepare(k, m.cases())
            )
    if (
        gate.signature(extras)["sha256"]
        != "6642732f657e99db9f6a0f7c5729ca6310f4bfaec56e1c8aa90df564cb290c7a"
    ):
        raise ValueError("Changed supplemental inputs")
    groups["extras"] = extras
    groups["graphics"] = gate.prepare("escPos", graphics())
    rows = [r for items in groups.values() for r in items]
    if len(set(r["id"] for r in rows)) != len(rows):
        raise ValueError("Repeated input")
    print(len(rows), "distinct inputs", flush=True)
    proof = [["集合", "总数", "成功", "拒绝", "输入摘要", "原生摘要", "SDK 摘要"]]
    for names in (gate.SUITES, ["extras", "graphics"]):
        requests = [r for name in names for r in groups[name]]
        direct, sdk = gate.observe(requests)
        pos = 0
        for name in names:
            items = groups[name]
            end = pos + len(items)
            a, b = direct[pos:end], sdk[pos:end]
            folder = out / name
            folder.mkdir()
            gate.record_results(name, folder, items, a, b)
            good = sum("bytes" in r["expected"] for r in items)
            proof.append(
                [name, len(items), good, len(items) - good, *map(gate.core.manuals.digest, (items, a, b))]
            )
            pos = end
    verify_stability.verify_sources(out / "sources.json")
    with (HERE / "replay.tsv").open("w", newline="") as f:
        csv.writer(f, delimiter="\t", lineterminator="\n").writerows(proof)


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve())
