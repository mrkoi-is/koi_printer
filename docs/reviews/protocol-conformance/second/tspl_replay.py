"""Verify the additional TSPL group, disjoint from the complete main replay."""

from pathlib import Path
import csv
import json
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool import verify_stability
import tspl_limits_more


def run(root, output):
    verify_stability.verify_sources(root / "sources.json")
    known = {
        json.loads(line)["id"]
        for file in root.glob("*/cases.jsonl")
        for line in file.read_text().splitlines()
    }
    cases = gate.prepare("tspl", tspl_limits_more.cases())
    if len(known) != 63300 or any(r["id"] in known for r in cases):
        raise ValueError("Unexpected baseline or overlapping TSPL inputs")
    if (
        gate.signature(cases)["sha256"]
        != "f91a0109cd2a6e30c5eb1660a6481c972e81dca2fa2d9f3deb7a35342053799d"
    ):
        raise ValueError("Changed TSPL probes")
    output.mkdir()
    a, b = gate.observe(cases)
    gate.record_results("tspl-limits", output, cases, a, b)
    verify_stability.verify_sources(root / "sources.json")
    with (HERE / "tspl-replay.tsv").open("w", newline="") as stream:
        w = csv.writer(stream, delimiter="\t", lineterminator="\n")
        w.writerow(["命令", "手册", "判据", "ID", "预期", "原生摘要", "SDK 摘要"])
        for row, direct, program in zip(cases, a, b, strict=True):
            if not row["id"] == direct["id"] == program["id"]:
                raise ValueError("Observation sequence mismatch")
            w.writerow(
                [
                    row["command"],
                    row["source"],
                    row["rule"],
                    row["id"],
                    "拒绝" if "error" in row["expected"] else "字节",
                    gate.core.manuals.digest(direct["actual"]),
                    gate.core.manuals.digest(program["actual"]),
                ]
            )


if __name__ == "__main__":
    run(*(Path(p).resolve() for p in sys.argv[1:]))
