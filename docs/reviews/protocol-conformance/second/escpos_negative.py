"""Second review, Epson TM command-table rows. Run with python3 -B at the root."""

import csv
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool.conformance.second.escpos_negative import supplement

def main():
    fixed, probes, additions = supplement()
    tests = gate.prepare("escPos", probes + additions)
    direct, sdk = gate.observe(tests)
    failures = {r["id"] for path in (direct, sdk) for r in gate.verify(tests, path)}
    for r in tests:
        if r["id"] in failures:
            print(r["source"], r["command"], r["args"][:3], r["rule"])
    print(f"fixed={len(fixed)}, tested={len(tests)}, mismatches={len(failures)}")
    with (HERE / "escpos-negative.tsv").open("w", newline="") as out:
        w = csv.writer(out, delimiter="\t", lineterminator="\n")
        w.writerow(["Epson 行号", "命令", "类型", "判据", "用例", "单指令和 SDK"])
        w.writerows(fixed)
        for r in tests:
            w.writerow(
                [
                    r["source"],
                    r["command"],
                    "补充正例" if "bytes" in r["expected"] else "带参",
                    r["rule"],
                    r["id"],
                    "不符" if r["id"] in failures else ("字节一致" if "bytes" in r["expected"] else "均拒绝"),
                ]
            )
    if failures or len(fixed) + len(probes) != 176:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
