"""Run supplemental choices on both encoders without promoting field metadata to an oracle."""

from collections import Counter
import csv
import hashlib
from importlib import import_module
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool import verify_stability


def check(ok, label):
    if not ok:
        raise ValueError(label)


def run(root, name):
    verify_stability.verify_sources(root / "final.json")
    output = root / name
    output.mkdir()
    lock = json.loads(gate.LOCK.read_text())
    all_rows = []
    groups = {}
    sources = {}
    for entry in gate.SUITES:
        rows = []
        for kind in ("choices", "bounds"):
            if entry.endswith(".sgd"):
                module = import_module("sgd_" + kind)
                items = list(module.requests(entry.split(".")[0], gate.core.manuals.digest))
            else:
                module = import_module(entry.lower() + "_" + kind)
                items = gate.prepare(entry, module.cases())
            rows.extend(items)
            groups[entry + "/" + kind] = dict(
                total=len(items), positive=sum("bytes" in r["expected"] for r in items)
            )
            sources.update({r["id"]: kind for r in items})
        baseline = gate.generate(entry, extended=True)
        check(lock[entry] == gate.signature(baseline), entry + " changed baseline")
        ids = {r["id"] for r in rows}
        check(
            not ids.intersection(r["id"] for r in baseline) and len(ids) == len(rows), entry + " repeated ID"
        )
        check({r["command"] for r in rows} <= {r["command"] for r in baseline}, entry + " command name")
        print(entry, len(rows), flush=True)
        all_rows.extend(rows)
    check(len(sources) == len(all_rows), "Repeated across groups")
    actual, programs = gate.observe(all_rows)
    errors = []
    for key, records in [("cases", all_rows), ("actual", actual), ("programs", programs)]:
        gate.core.write(output / (key + ".json"), records)
        if key != "cases":
            errors.extend(dict(r, route=key) for r in gate.verify(all_rows, records))
    gate.core.write(output / "errors.json", errors)
    print("disagreements", len(errors), Counter(r["command"] for r in errors).most_common(10))
    check(not errors, "Review mismatches " + str(output))
    verify_stability.verify_sources(root / "final.json")
    # Only after every independent expectation passed, compare against the unexercised options.
    with (HERE / "fields.tsv").open() as f:
        table = list(csv.reader(f, delimiter="\t"))[1:]
    gaps = {
        (e, form, int(i) - 1): set(json.loads(choices)) for e, form, i, *rest in table if (choices := rest[6])
    }
    slots = {(e, n): len(m) for e, n, *m in map(json.loads, (root / "fields.jsonl").read_text().splitlines())}
    numeric = {}
    for entry, form, index, label, *cols in table:
        outstanding = {key: value for key, value in zip(("下界", "上界"), cols[6:8]) if value}
        if int(cols[8]):
            outstanding["省略"] = ""
        if outstanding:
            numeric[entry, form, int(index) - 1] = (label, outstanding)
    original_numeric = Counter()
    for (entry, form, i), (_, ends) in numeric.items():
        original_numeric[entry] += len(ends)
    original = Counter()
    for (entry, form, i), options in gaps.items():
        original[entry] += len(options)
    digest = gate.core.manuals.digest
    by_id = [
        ["入口", "组别", "命令", "手册", "判据", "样本 ID", "预期类型", "预期摘要", "原生观察", "SDK 观察"]
    ]
    for c, a, b in zip(all_rows, actual, programs, strict=True):
        entry = c["protocol"] + (".sgd" if "sgd" in c else "")
        form = c["command"]
        if len(c["args"]) == slots[entry, form] and "bytes" in c["expected"]:
            for i, arg in enumerate(c["args"]):
                key = entry, form, i
                gaps.get(key, set()).discard(arg)
                if key in numeric:
                    label, ends = numeric[key]
                    for end in list(ends):
                        if ends[end] == arg:
                            del ends[end]
        by_id.append(
            [
                entry,
                sources[c["id"]],
                form,
                c["source"],
                c["rule"],
                c["id"],
                "拒绝" if "error" in c["expected"] else "字节",
                digest(c["expected"]),
                digest(a["actual"]),
                digest(b["actual"]),
            ]
        )
    remaining = Counter()
    missing = [["入口", "命令", "位置", "本次未直接出现的候选值"]]
    for (entry, form, i), values in gaps.items():
        if values:
            remaining[entry] += len(values)
            missing.append([entry, form, i + 1, json.dumps(sorted(values), ensure_ascii=False)])
    rest = Counter()
    unsampled = [["入口", "命令", "位置", "字段名", "未见目标", "字面值"]]
    for (entry, form, i), (label, ends) in numeric.items():
        for kind, val in ends.items():
            rest[entry] += 1
            unsampled.append([entry, form, i + 1, label, kind, val])
    print("numeric", original_numeric, "unseen", rest)
    for filename, rows in [
        ("choice-proof.tsv", by_id),
        ("choice-open.tsv", missing),
        ("bounds-open.tsv", unsampled),
    ]:
        with (HERE / filename).open("w", encoding="utf-8", newline="") as f:
            csv.writer(f, delimiter="\t", lineterminator="\n").writerows(rows)
    print("options", original, "unseen", remaining)
    gate.core.write(
        output / "verified.json",
        dict(
            inputs=gate.signature(all_rows),
            original=original,
            remaining=remaining,
            groups=groups,
            numeric=original_numeric,
            numeric_unseen=rest,
        ),
    )
    with (HERE / "choices.sha256").open("w") as out:
        for file in sorted(
            [
                Path(__file__),
                *HERE.glob("*_choices.py"),
                *HERE.glob("*_bounds.py"),
                HERE / "bounds-open.tsv",
                *HERE.glob("choice-*.tsv"),
            ]
        ):
            print(
                hashlib.sha256(file.read_bytes()).hexdigest(),
                str(file.relative_to(HERE.parents[3])),
                sep="  ",
                file=out,
            )


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve(), sys.argv[2])
