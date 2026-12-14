"""Check the missing reply declarations against the two frozen observations.

Only contract tags are inspected. No decoding or device response is implied.
Rule selection depends on the manual, the stimulus and its original expectation.
"""

import csv
from collections import Counter
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second
from tool.conformance.second import escpos_more
from tool.conformance.second.replies import ENDPOINTS, EPSON_RULES, WINDOW_RULES, require, supplement


# Later Epson examples already declare their own response fields, including
# the ASCII selector 49. Compare them to those explicit expectations.
DECLARED = {
    row["id"]: row["expected"]["reply"] for row in check_second.prepare("escPos", escpos_more.cases())
}


def indexed(folder, name, expected_hash):
    with (folder / f"{name}.jsonl").open(encoding="utf-8") as stream:
        rows = [json.loads(line) for line in stream]
    canonical = json.dumps(rows, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode()
    require(hashlib.sha256(canonical).hexdigest() == expected_hash, f"Changed {folder.name}/{name}")
    by_id = {row["id"]: row for row in rows}
    require(len(by_id) == len(rows), f"Duplicate ID in {folder.name}/{name}")
    return by_id


def verify(endpoint, cases, direct, programs):
    require(cases.keys() == direct.keys() == programs.keys(), f"ID mismatch {endpoint}")
    rows = []
    counts = Counter()
    for key, case in cases.items():
        want = case["expected"]
        if "bytes" not in want:
            continue
        if key in DECLARED:
            require("reply" in want and want["reply"] == DECLARED[key], "Missing field " + key)
            extra = None
        else:
            extra = supplement(endpoint, case)
        if extra:
            require(want.get("reply") == extra[0], "Missing manual tag " + key)
        tag = extra[0] if extra else want.get("reply")
        for route, observations in [("direct", direct), ("program", programs)]:
            got = observations[key]["actual"]
            require("bytes" in got and "reply" in got, f"Missing field {route} {key}")
            if "reply" not in want and not extra:
                # Detect a newly unreviewed tag. Silence is not a manual assertion.
                require(got["reply"] is None, f"Unreviewed reply {route} {key}")
            else:
                require(got["reply"] == tag, f"Incorrect tag {route} {key}")
        if extra:
            rows.append(
                [
                    endpoint,
                    case["command"],
                    case["source"],
                    key,
                    json.dumps(case["args"]),
                    extra[1],
                    tag,
                    direct[key]["actual"]["reply"],
                    programs[key]["actual"]["reply"],
                    extra[2],
                ]
            )
            counts["additional"] += 1
        elif "reply" in want:
            counts["explicit"] += 1
        else:
            counts["unreviewedNull"] += 1
    return rows, counts


def mutations(endpoint, items, cases, direct, programs):
    rejected = 0
    for row in items:
        key = row[3]
        for n in (0, 1):
            original = [direct[key], programs[key]]
            fields = dict(original[n]["actual"])
            fields.pop("reply")
            for altered in (None, fields, dict(fields, reply=None), dict(fields, reply="incorrect")):
                routes = [{key: record} for record in original]
                routes[n] = {} if altered is None else {key: dict(id=key, actual=altered)}
                try:
                    verify(endpoint, {key: cases[key]}, *routes)
                except ValueError:
                    rejected += 1
                else:
                    raise ValueError("Corrupted reply accepted: " + key)
    return rejected


def main(gate):
    folder = Path(gate) / "second"
    frozen = json.loads((HERE / "evidence-lock.json").read_text())
    records = json.loads((folder / "verified-samples.json").read_text())["entries"]
    require(set(ENDPOINTS) == set(records) == set(frozen), "Unexpected entry points")
    rows = []
    totals = Counter()
    rejected = 0
    for endpoint in ENDPOINTS:
        root = folder / endpoint
        info = records[endpoint]
        cases = indexed(root, "cases", frozen[endpoint]["sha256"])
        require(len(cases) == frozen[endpoint]["cases"] == info["cases"], endpoint)
        direct = indexed(root, "actual", info["observationsSha256"])
        programs = indexed(root, "programs", info["programsSha256"])
        items, counts = verify(endpoint, cases, direct, programs)
        rejected += mutations(endpoint, items, cases, direct, programs)
        require(counts["explicit"] + counts["additional"] == info["replies"], endpoint)
        rows.extend(items)
        totals.update(counts)
        print(endpoint, dict(counts))
    require(Counter(r[0] for r in rows) == {"escPos": 62, "cpcl": 12, "tspl": 18}, "Review sample changes")
    require({r[1] for r in rows if r[0] == "escPos"} == set(EPSON_RULES), "Missing Epson forms")
    require({tuple(r[:2]) for r in rows if r[0] != "escPos"} == set(WINDOW_RULES), "Missing window forms")
    require(rejected == 736, "Missing mutation checks")
    print("Corrupt observations rejected", rejected)
    with (HERE / "reply-proof.tsv").open("w", encoding="utf-8", newline="") as stream:
        out = csv.writer(stream, delimiter="\t", lineterminator="\n")
        out.writerow(
            ["入口", "指令", "定位", "样本 ID", "输入", "回复依据", "独立预期", "原生", "SDK 序列", "正文"]
        )
        out.writerows(rows)
    print(dict(totals), "forms", len(EPSON_RULES) + len(WINDOW_RULES))


if __name__ == "__main__":
    main(*sys.argv[1:])
