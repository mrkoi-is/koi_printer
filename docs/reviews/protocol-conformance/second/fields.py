"""Classify exercised public input slots. Inventory never supplies test oracles."""

from collections import Counter, defaultdict
import csv
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool import verify_stability


def check(ok, reason):
    if not ok:
        raise ValueError(reason)


def audit(root):
    verify_stability.verify_sources(root / "final.json")
    lock = json.loads(gate.LOCK.read_text())
    fields = {}
    for entry, name, *slots in map(json.loads, (root / "fields.jsonl").read_text().splitlines()):
        key = entry, name
        check(key not in fields, key)
        fields[key] = slots
    rows = [
        [
            "入口",
            "表单",
            "参数位置",
            "字段名",
            "原始候选数",
            "正例中不同值数",
            "同参数数正例",
            "其余正例",
            "留空",
            "选项未直接出现",
            "未见下界",
            "未见上界",
            "数字可省但未见空值",
            "有单项差异的拒绝输入",
            "代表正例",
            "差异拒绝样本",
        ]
    ]
    stats = defaultdict(Counter)
    form_rows = 0
    for entry in gate.SUITES:
        data = root / "gate-03/second" / entry
        cases = [json.loads(line) for line in (data / "cases.jsonl").read_text().splitlines()]
        check(gate.signature(cases) == lock[entry], entry)
        check(not (data / "errors.jsonl").read_bytes(), entry)
        saved = json.loads((data / "passed.json").read_text())
        check(saved["cases"] == len(cases), entry)
        groups = defaultdict(list)
        for case in cases:
            groups[case["command"]].append(case)
        for name, items in sorted(groups.items()):
            slots = fields.pop((entry, name))
            form_rows += 1
            if not slots:
                continue
            matched = [r for r in items if len(r["args"]) == len(slots)]
            positive = [r for r in matched if "bytes" in r["expected"]]
            rejected = [r for r in matched if "error" in r["expected"]]
            other = sum("bytes" in r["expected"] for r in items) - len(positive)
            for i, field in enumerate(slots):
                values = {r["args"][i] for r in positive}

                def others(row):
                    a = row["args"]
                    syntax = row.get("state", gate.DEFAULTS.get(entry, {}))
                    return row.get("sgd"), tuple(sorted(syntax.items())), tuple(a[:i] + a[i + 1 :])

                controls = {others(r) for r in positive}
                local = [r for r in rejected if others(r) in controls]
                unseen = [choice for choice in field["choices"] if choice not in values]
                ends = [
                    str(field[limit]) if field[limit] is not None and str(field[limit]) not in values else ""
                    for limit in ("min", "max")
                ]
                empty = "" in values
                omitted = field["optionalNumber"] and not empty
                stats[entry].update(
                    slots=1,
                    noDirect=int(not values),
                    single=int(len(values) == 1),
                    choices=int(bool(unseen)),
                    bounds=int(any(ends)),
                    omissions=int(omitted),
                    isolated=int(bool(local)),
                )
                rows.append(
                    [
                        entry,
                        name,
                        i + 1,
                        field["label"],
                        len(field["choices"]),
                        len(values),
                        len(positive),
                        other,
                        int(empty),
                        json.dumps(unseen, ensure_ascii=False) if unseen else "",
                        *ends,
                        int(omitted),
                        len(local),
                        positive[0]["id"] if positive else "",
                        local[0]["id"] if local else "",
                    ]
                )
    check(not fields and form_rows == 4519, "Changed forms")
    with (HERE / "fields.tsv").open("w", encoding="utf-8", newline="") as out:
        csv.writer(out, delimiter="\t", lineterminator="\n").writerows(rows)
    for key, count in stats.items():
        print(key, dict(count))
    print("total", dict(sum(stats.values(), Counter())))


if __name__ == "__main__":
    audit(Path(sys.argv[1]).resolve())
