"""Audit independent expectations, not the catalog that implements them."""
import csv
import hashlib
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SECOND = HERE.parent / "second"


def require(value, why):
    if not value:
        raise ValueError(why)


sys.path.insert(0, str(SECOND))
from reply_absence import check_source, rules


def rows(path):
    with path.open(newline="") as stream:
        yield from csv.DictReader(stream, delimiter="\t")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(case, required, actual):
    """Absence is never proof of no response or unchanged state."""
    expected = case["expected"]
    for name in required:
        require(name in expected, (case["id"], "missing expectation", name))
        require(name in actual and actual[name] == expected[name],
                (case["id"], "absent or incorrect observation", name))


def audit(replay, out):
    locked = {r["file"]: r["sha256"] for r in rows(HERE / "inputs.tsv")}
    require(len(locked) == 9, "input ledger")
    prior = {p: rules(p) for p in ("escPos", "tspl", "cpcl", "zpl")}
    reviewed = set()
    context = set()
    for r in rows(SECOND / "direct-reply.tsv"):
        if r["类别"] == "reviewed":
            reviewed.add(r["ID"])
        if r["类别"] == "context":
            context.add(r["ID"])
    seen, mutants = set(), set()
    groups = defaultdict(Counter)
    with (out / "expectations.tsv").open("w", newline="") as stream:
        write = csv.writer(stream, delimiter="\t", lineterminator="\n").writerow
        write(["入口", "封装", "指令", "锚点", "ID", "声明", "语法终态", "输入文件", "行"])
        for name, sha in locked.items():
            path = replay / name
            require(digest(path) == sha, f"Historical stimulus or expectation changed in {name}")
            actual = []
            for source in ["actual.jsonl", "programs.jsonl"]:
                data = {}
                with (path.parent / source).open() as file:
                    for line in file:
                        result = json.loads(line)
                        require(result["id"] not in data, result["id"])
                        data[result["id"]] = result["actual"]
                actual.append(data)
            with path.open() as file:
                for index, line in enumerate(file, 1):
                    case = json.loads(line)
                    key, want = case["id"], case["expected"]
                    require(key not in seen, key)
                    seen.add(key)
                    group = case["protocol"] + (".sgd" if case.get("sgd") else "")
                    count = groups[group]
                    count["inputs"] += 1
                    observations = [data.pop(key) for data in actual]
                    if "error" in want:
                        for got in observations:
                            validate(case, {"error"}, got)
                        count["rejected"] += 1
                        continue
                    count["encoded"] += 1
                    required = {k for k in ("reply", "after") if k in want}
                    if "state" in case:
                        required.add("after")
                    if "reply" not in want and case["command"] in prior[case["protocol"]]:
                        span, _ = prior[case["protocol"]][case["command"]]
                        if name.startswith("tspl-replay") and case["command"] == "BITMAP":
                            span = "67–69"
                        check_source(case["protocol"], case["command"], case, span)
                        reviewed.add(key)
                    if "reply" in want:
                        reply = "none" if want["reply"] is None else "descriptor"
                    elif key in reviewed or key in context:
                        reply = "context" if key in context else "reviewedNone"
                        for got in observations:
                            require("reply" in got and got["reply"] is None, key)
                    else:
                        reply = "missingReply"
                    state = "missingState"
                    if "after" in want:
                        state = "unchanged" if want["after"] == case.get("state") else "transition"
                    count[reply] += 1
                    count[state] += 1
                    for got in observations:
                        validate(case, required, got)
                    for field in required - mutants:
                        damaged = dict(case, expected=dict(want))
                        del damaged["expected"][field]
                        try:
                            validate(damaged, required, observations[0])
                        except ValueError as error:
                            require("missing expectation" in str(error), error)
                            mutants.add(field)
                        else:
                            raise ValueError("Missing expectation accepted " + field)
                    write([group, case.get("sgd", "-"), case["command"], case["source"],
                           key, reply, state, name, index])
            require(not any(actual), "Unexpected observations")
    require(mutants == {"reply", "after"} and len(seen) == 63849, "Deletion probes or scope")
    fields = ["inputs", "rejected", "encoded", "none", "reviewedNone", "context",
              "descriptor", "missingReply", "unchanged", "transition", "missingState"]
    with (out / "matrix.tsv").open("w", newline="") as stream:
        write = csv.writer(stream, delimiter="\t", lineterminator="\n").writerow
        write(["route", *fields])
        for group, counts in sorted(groups.items()):
            write([group, *(counts[k] for k in fields)])
    print("Detected deleted reply and after expectations. Missing fields remain open.")
    return sum(groups.values(), Counter())


def timings(path):
    result = defaultdict(dict)
    with path.open() as stream:
        for line in stream:
            item = json.loads(line)
            op = item["op"]
            if item["count"] != 8192 or op not in {"hit", "progress", "terminal"}:
                continue
            values = item["us"]
            require(len(values) == 100 and min(values) > 0, op)
            result[op][item["round"]] = sorted(values)[94]
    require(len(result) == 3 and all(len(v) == 3 for v in result.values()), path)
    return {k: statistics.median(v.values()) for k, v in result.items()}


def verify_additional(out):
    sys.path.insert(0, str(HERE.parent / "sixth"))
    import check as sixth
    sixth.check_inputs(out)
    sixth.probes(out / "apg")
    for name, count in {"cross": 5, "firmware": 26, "apg/target": 1, "apg/version": 1,
                        "models": 2, "version-final": 1, "zebra": 6}.items():
        log = (out / (name + ".log")).read_text()
        require(log.rstrip().endswith(f"+{count}: All tests passed!"), name)
    require(digest(HERE / "tsc-downloads.tsv") ==
            "e251f11510eb3a5cf5defd18ac151a9c5d02dd29d30bbab8e81e0e1ce04590b2", "TSC listings")


def verify(out):
    import subprocess
    subprocess.run([sys.executable, "-B", str(HERE.parent / "seventh/check.py"), str(out)],
                   check=True)
    verify_additional(out)
    endpoints = out / "endpoints"
    require(digest(HERE.parent / "fourth/endpoints.tsv") ==
            "d85b6126e9ceabc6e0800d8209fc386874e65635f511d83257735f614c1c4f36", "225 literal limits")
    require(digest(HERE.parent / "fourth/clipboard.tsv") ==
            "e09323f0b25520b59bd89c1c497888e608080cb5b5f61bbde8a64deb18ecf864", "clipboard baseline")
    require(json.loads((endpoints / "passed.json").read_text())["cases"] == 293, "endpoint probes")
    require("All tests passed!" in (out / "endpoints.log").read_text(), "clipboard")
    baseline = timings(ROOT / "docs/reviews/2026-12-12/receipts/json.jsonl")
    current = timings(out / "bench.jsonl")
    for key, value in current.items():
        print(key, baseline[key], value, f"{1-value/baseline[key]:.2%}")
        require(value * 5 <= baseline[key], key)
    totals = audit(out / "confirmed-replay", out)
    print(dict(totals))
    gaps = {row["id"]: row for row in rows(HERE / "gaps.tsv")}
    require({"history", "syntax", "setter", "session", "receiver", "storage",
             "editor", "preview"}.issubset(gaps), "Missing issue")
    pending = {key for key, row in gaps.items() if row["status"] != "verified"}
    if totals["missingReply"] or totals["missingState"]:
        pending.add("expectations")
    if pending:
        print("NOT ACCEPTED:", ", ".join(sorted(pending)))
        return 1
    return 0


if __name__ == "__main__":
    folder = Path(sys.argv[1]).resolve()
    if sys.argv[2:] == ["--matrix"]:
        print(dict(audit(folder / "confirmed-replay", folder)))
    else:
        sys.exit(verify(folder))
