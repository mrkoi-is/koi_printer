"""Reconcile supplemental cases with their two observations and manual rules.

Run against build/quality/second/accept, optionally adding --rows for a TSV
ledger. The lock and existing proof are used only for identity and integrity.
"Explicit" means the original positive case supplied a reply expectation.
"Unconfirmed" stays open even when both observed descriptors are null.
"""

import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import sys

from reply_absence import ENDPOINTS, EXTRA_ONLY, HERE, indexed, require, review
from tool.conformance.manuals import digest


CATEGORIES = ("explicit", "verifiedNull", "unconfirmed", "rejected")
INPUT_SIGNATURE = {
    "cases": 12263,
    "sha256": "6642732f657e99db9f6a0f7c5729ca6310f4bfaec56e1c8aa90df564cb290c7a",
}


def index(rows):
    result = {row["id"]: row for row in rows}
    require(len(result) == len(rows), "Duplicate supplemental ID")
    return result


def load(root):
    folder = root / "extras"
    recorded = json.loads((folder / "verified.json").read_text())
    inputs = json.loads((folder / "cases.json").read_text())
    signature = {"cases": len(inputs), "sha256": digest(inputs)}
    require(recorded["inputs"] == signature == INPUT_SIGNATURE, "Supplement changed")
    cases = index(inputs)
    direct = index(json.loads((folder / "actual.json").read_text()))
    sdk = index(json.loads((folder / "programs.json").read_text()))
    proof = HERE / "choice-proof.tsv"
    expected = hashlib.sha256(proof.read_bytes()).hexdigest()
    relative = proof.relative_to(HERE.parents[3]).as_posix()
    require(f"{expected}  {relative}" in (HERE / "choices.sha256").read_text().splitlines(),
            "Stale choice-proof.tsv")
    with proof.open(encoding="utf-8", newline="") as stream:
        records = list(csv.DictReader(stream, delimiter="\t"))
    by_id = {r["样本 ID"]: r for r in records}
    require(len(by_id) == len(records), "Repeated choice ledger ID")
    require(cases.keys() == direct.keys() == sdk.keys() == by_id.keys(), "Supplement IDs differ")
    frozen = json.loads((HERE / "evidence-lock.json").read_text())
    require(set(frozen) == set(ENDPOINTS), "Unexpected frozen inputs")
    for endpoint in ENDPOINTS:
        path = root / "gate-03" / "second" / endpoint
        original = indexed(path, "cases", frozen[endpoint]["sha256"])
        require(not original.keys() & cases.keys(), "Overlapping sample " + endpoint)
    return cases, direct, sdk, by_id


def endpoint_of(case):
    return case["protocol"] + (".sgd" if "sgd" in case else "")


def check_case(case, direct, sdk, record):
    key, want = case["id"], case["expected"]
    require(record["入口"] == endpoint_of(case) and record["命令"] == case["command"]
            and record["手册"] == case["source"] and record["判据"] == case["rule"],
            "Wrong reference " + key)
    require(digest(want) == record["预期摘要"], "Altered expectation " + key)
    require(("bytes" in want) != ("error" in want), "Malformed expectation " + key)
    for field, result in (("原生观察", direct), ("SDK 观察", sdk)):
        got = result["actual"]
        require(digest(got) == record[field], "Altered " + field + " " + key)
        if "error" in want:
            require(got == want, "Unexpectedly accepted " + key)
        else:
            require("reply" in got and "error" not in got, "Missing descriptor " + key)
            require(all(name in got and got[name] == value for name, value in want.items()),
                    "Observation mismatch " + key)
            if "reply" not in want:
                # Detect newly visible receipts without using silence to classify this case.
                require(got["reply"] is None, "Unreviewed descriptor " + key)


def classify(case, selected):
    if "error" in case["expected"]:
        return "rejected"
    if "reply" in case["expected"]:
        return "explicit"
    if case["id"] in selected:
        return "verifiedNull"
    return "unconfirmed"


def ledger_row(case, direct, sdk, selected, category):
    key, want = case["id"], case["expected"]
    slot = selected.get(key)
    expected = ("null" if slot else json.dumps(want["reply"]) if "reply" in want else "")
    fields = [json.dumps(item["actual"]["reply"]) if "bytes" in want else "" for item in (direct, sdk)]
    return [
        endpoint_of(case), case["command"], case["source"], key, category,
        slot[4] if slot else "", slot[5] if slot else case["rule"], expected, *fields,
    ]


def main(root, rows=False):
    cases, direct, sdk, records = load(root)
    require({endpoint_of(item) for item in cases.values()} == set(ENDPOINTS), "Unknown endpoints")
    totals = Counter()
    output = sys.stderr if rows else sys.stdout
    ledger = []
    for endpoint in ENDPOINTS:
        samples = {k: r for k, r in cases.items() if endpoint_of(r) == endpoint}
        selected, mutations = review(endpoint, samples, {k: direct[k] for k in samples},
                                     {k: sdk[k] for k in samples}, baseline=False)
        forms = {item[1] for item in selected.values()}
        require(EXTRA_ONLY.get(endpoint, set()) <= forms, "Missing supplemental forms " + endpoint)
        counts = Counter({k: 0 for k in CATEGORIES})
        counts.update(total=len(samples), forms=len(forms), corruptRejected=mutations)
        for key, case in samples.items():
            check_case(case, direct[key], sdk[key], records[key])
            category = classify(case, selected)
            counts[category] += 1
            if category == "explicit" and case["expected"]["reply"] is None:
                counts["explicitNull"] += 1
            if rows:
                ledger.append(ledger_row(case, direct[key], sdk[key], selected, category))
        require(sum(counts[k] for k in CATEGORIES) == len(samples), "Bad partition " + endpoint)
        print(endpoint, dict(counts), file=output)
        totals.update(counts)
    require(sum(totals[k] for k in CATEGORIES) == len(cases), "Incomplete supplement")
    print("Total", dict(totals), file=output)
    if rows:
        writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
        writer.writerow(["入口", "指令", "样本定位", "样本 ID", "分类", "审核章节", "依据",
                         "预期回执", "原生", "SDK 序列"])
        writer.writerows(ledger)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--rows", action="store_true", help="Export TSV through standard output")
    options = parser.parse_args()
    main(options.root, rows=options.rows)
