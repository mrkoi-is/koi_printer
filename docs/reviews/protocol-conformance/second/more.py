"""Supplement single-positive parameterized forms using reviewed manual cases.

Run at the repository root with -B. A failed attempt leaves its observations
outside the review tree. No case is removed when either path disagrees.
"""

import csv
from collections import Counter
import hashlib
from importlib import import_module
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool import verify_stability
from tool.conformance.second import editor


def read(path):
    with path.open(encoding="utf-8") as f:
        return list(csv.reader(f, delimiter="\t"))


def check(value, reason):
    if not value:
        raise ValueError(reason)


def collect(root, key):
    data = root / "gate-03/second"
    before = gate.generate(key, extended=True, supplemental=False)
    locked = {
        name: dict(cases=int(n), sha256=sha)
        for sha, name, n in (s.split() for s in (HERE / "first-set.sha256").read_text().splitlines())
    }
    check(gate.signature(before) == locked[key], key + " first set changed")
    count = Counter(r["command"] for r in before if "bytes" in r["expected"])
    forms = {name for name, n in count.items() if n == 1}
    fields = {r[1] for r in read(root / "arguments.tsv") if r[0] == key and int(r[2])}
    target = forms & fields
    check(len(target) == {"escPos": 97, "tspl": 171, "zpl": 38}[key], key)
    after = [json.loads(line) for line in (data / key / "cases.jsonl").read_text().splitlines()]
    check(json.loads(gate.LOCK.read_text())[key] == gate.signature(after), key + " lock")
    module = import_module("tool.conformance.second." + key.lower() + "_more")
    fresh = gate.prepare(key, module.cases())
    check(sorted(before + fresh, key=lambda r: r["id"]) == after, "Changed prior expectations " + key)
    side = {r["id"] for r in fresh}
    check(not side.intersection(r["id"] for r in before), "Repeated " + key + " stimulus")
    check(
        all(r["command"] in target for r in fresh),
        "Out of scope: " + str({r["command"] for r in fresh} - target),
    )
    return target, fresh


def main(root, suffix, protocols):
    verify_stability.verify_sources(root / "final.json")
    directory = root / suffix
    directory.mkdir()
    protocol_rows = {key: collect(root, key) for key in protocols}
    rows = [r for target, cases in protocol_rows.values() for r in cases]
    print("Additional inputs", len(rows), flush=True)
    for key, (target, cases) in protocol_rows.items():
        print(
            key,
            "remaining",
            sorted(target - {r["command"] for r in cases if "bytes" in r["expected"]}),
            flush=True,
        )
    direct, sdk = gate.observe(rows)
    for file, records in [("cases", rows), ("direct", direct), ("programs", sdk)]:
        gate.core.write(directory / (file + ".json"), records)
    errors = []
    for route, actual in [("direct", direct), ("program", sdk)]:
        errors.extend(dict(r, route=route) for r in gate.verify(rows, actual))
    gate.core.write(directory / "errors.json", errors)
    for item in errors:
        print(
            item["route"],
            item["command"],
            str(item["args"])[:65],
            str(item["expected"])[:80],
            str(item["actual"])[:80],
        )
    check(not errors, f"{len(errors)} disagreements")
    batches = []
    for key, (target, cases) in protocol_rows.items():
        successful = {}
        for r in cases:
            if "bytes" in r["expected"]:
                successful.setdefault(r["command"], []).append(r)
        batches.extend(editor.programs(key, successful, gate.DEFAULTS))
    result = editor.run(directory, batches)
    verify_stability.verify_sources(root / "final.json")
    lines = [
        ["入口", "指令", "依据", "ID", "分支", "独立预期摘要", "原生摘要", "SDK 摘要", "编辑器组号", "行号"]
    ]
    locations = {r["id"]: (i, j) for i, (_, items) in enumerate(batches, 1) for j, r in enumerate(items, 1)}
    digest = gate.core.manuals.digest
    for r, a, b in zip(rows, direct, sdk, strict=True):
        lines.append(
            [
                r["protocol"],
                r["command"],
                r["source"],
                r["id"],
                r["rule"],
                digest(r["expected"]),
                digest(a["actual"]),
                digest(b["actual"]),
                *locations.get(r["id"], ("", "")),
            ]
        )
    if set(protocols) == {"escPos", "tspl", "zpl"}:
        with (HERE / "additional.tsv").open("w", encoding="utf-8", newline="") as f:
            csv.writer(f, delimiter="\t", lineterminator="\n").writerows(lines)
        with (HERE / "additional.sha256").open("w") as f:
            for p in sorted(
                [
                    Path(__file__),
                    HERE / "additional.tsv",
                    *(HERE.parents[3] / "tool/conformance/second").glob("*_more.py"),
                ]
            ):
                print(
                    hashlib.sha256(p.read_bytes()).hexdigest(),
                    str(p.relative_to(HERE.parents[3])),
                    sep="  ",
                    file=f,
                )
    gate.core.write(directory / "verified.json", dict(inputs=gate.signature(rows), editor=result))
    print("Additional inputs verified", len(lines) - 1, result)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3:] or ["escPos", "tspl", "zpl"])
