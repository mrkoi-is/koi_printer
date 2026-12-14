"""Supplement CPCL positive-only IDs. Run with python3 -B, from repo root.

Uses the published manual, not a production catalog, to choose invalid inputs.
The frozen independent case suite supplies only the gap inventory and the
reference IDs of existing positive controls. No generated case is rewritten.
"""

import csv
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool.check_second import core, prepare, verify
from tool.conformance.second.cpcl import cases as prior_cases


from tool.conformance.second.cpcl_negative import cases


def run():
    previous = prepare("cpcl", prior_cases())
    rejected = {r["command"] for r in previous if "error" in r["expected"]}
    # The earlier gap list predates the independent p.289 limits.
    # Keep the old non-numeric cases for these forms as well.
    added_limits = {"X", "Y", "XY"}
    if not added_limits <= rejected:
        raise ValueError("Coordinate limits missing")
    gaps = {}
    for r in previous:
        if "bytes" in r["expected"] and r["command"] not in rejected - added_limits:
            gaps.setdefault(r["command"], r)
    fixed = {name for name, r in gaps.items() if not r["args"]}
    tests = prepare("cpcl", cases())
    forms = {r["command"] for r in tests}
    if forms != gaps.keys() - fixed:
        raise ValueError(("Inventory mismatch", forms ^ (gaps.keys() - fixed)))
    if {r["id"] for r in tests} & {r["id"] for r in previous}:
        raise ValueError("Repeated input from the baseline")
    for r in tests:
        if len(r["args"]) != len(gaps[r["command"]]["args"]):
            raise ValueError("Input must use the normal arity: " + r["id"])

    inputs = [{k: r[k] for k in ("protocol", "command", "args", "id")} for r in tests]
    native = core.observe(inputs)
    program = core.observe([dict(r, program=True) for r in inputs])
    failures = {r["id"] for results in (native, program) for r in verify(tests, results)}
    indexes = [{r["id"]: r["actual"] for r in rows} for rows in (native, program)]

    def actual(index, key):
        result = index[key]
        if "error" in result:
            return result["error"]
        return "bytes " + bytes(result["bytes"]).hex()

    with (HERE / "cpcl-negative.tsv").open("w", encoding="utf-8", newline="") as stream:
        out = csv.writer(stream, delimiter="\t", lineterminator="\n")
        out.writerow(
            [
                "protocol",
                "locator",
                "form",
                "arity",
                "case",
                "args",
                "rule",
                "expected",
                "native",
                "program",
                "result",
            ]
        )
        for name in sorted(fixed):
            prior = gaps[name]
            out.writerow(
                [
                    "cpcl",
                    prior["source"],
                    name,
                    0,
                    prior["id"],
                    "[]",
                    "固定表单，无参数。沿用原正例 ID，不重复探测额外操作数",
                    "bytes " + bytes(prior["expected"]["bytes"]).hex(),
                    "",
                    "",
                    "FIXED",
                ]
            )
        for row in tests:
            rid = row["id"]
            args = [
                a
                if len(a) < 500
                else f"{a[0]} × {len(a)}"
                if len(set(a)) == 1
                else f"见脚本，共 {len(a)} 字符"
                for a in row["args"]
            ]
            out.writerow(
                [
                    "cpcl",
                    row["source"],
                    row["command"],
                    len(args),
                    rid,
                    json.dumps(args, ensure_ascii=False),
                    row["rule"],
                    "argument",
                    *(actual(index, rid) for index in indexes),
                    "FAIL" if rid in failures else "PASS",
                ]
            )
    print(
        f"CPCL {len(gaps)} gaps: {len(fixed)} fixed, {len(forms)} parameterized, "
        f"{len(tests)} negative inputs, {len(failures)} mismatches"
    )
    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(run())
