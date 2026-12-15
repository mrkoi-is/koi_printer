"""Offline cross-check of third-round inventory; never derive expected bytes here."""

import csv
import hashlib
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
OLD = HERE.parent / "second"
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT))
from tool import check_second


def rows(name):
    with (OLD / name).open(newline="") as stream:
        return list(csv.reader(stream, delimiter="\t"))[1:]


def save(name, header, records):
    with (HERE / name).open("w", newline="") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow(header.split())
        writer.writerows(records)


def ensure(condition, item):
    if not condition:
        raise ValueError(item)


def inventory(root, fields):
    slots = {
        (p, form): args
        for p, form, *args in map(json.loads, fields.read_text().splitlines())
    }
    baselines = {row[0]: row[4] for row in rows("replay.tsv")}
    baselines["tspl-replay"] = (
        "f91a0109cd2a6e30c5eb1660a6481c972e81dca2fa2d9f3deb7a35342053799d"
    )
    values = defaultdict(dict)
    ids = set()
    forms = Counter()
    for group, sha in baselines.items():
        path = root / group if group == "tspl-replay" else root / "replay" / group
        cases = list(map(json.loads, (path / "cases.jsonl").read_text().splitlines()))
        ensure(check_second.core.manuals.digest(cases) == sha, group)
        for r in cases:
            ensure(r["id"] not in ids, r["id"])
            ids.add(r["id"])
            if "bytes" not in r["expected"]:
                continue
            p = r["protocol"] + (".sgd" if "sgd" in r else "")
            key = p, r["command"]
            forms[key] += 1
            if len(r["args"]) == len(slots[key]):
                for index, arg in enumerate(r["args"], 1):
                    values[*key, index].setdefault(arg, r["id"])
    ensure(
        set(forms) == set(slots) and len(ids) == 63849 and sum(forms.values()) == 53083,
        "population",
    )
    old = {
        (p, c, int(i), kind, value): label
        for p, c, i, label, kind, value in rows("bounds-open.tsv")
    }
    current = {}
    for (p, c), args in slots.items():
        for i, a in enumerate(args, 1):
            for kind, value in [
                ("下界", a["min"]),
                ("上界", a["max"]),
                ("省略", "" if a["optionalNumber"] else None),
            ]:
                if value is not None:
                    current[p, c, i, kind, str(value)] = a["label"]
    result = []
    for k in sorted(old.keys() | current.keys()):
        p, c, i, kind, v = k
        seen = values[p, c, i]
        if k not in old and v in seen:
            continue
        if k not in current:
            reason, proof = "定义变化", "待核"
        elif v in seen:
            reason, proof = "正例命中", seen[v]
        else:
            proof = next(
                (
                    case
                    for s, case in seen.items()
                    if re.fullmatch(r"[+-]?[0-9]+", s) and v and int(s) == int(v)
                ),
                None,
            )
            reason = "数字等值待核" if proof else "未直接命中"
        result.append(
            [
                p,
                c,
                i,
                current.get(k, old.get(k)),
                kind,
                v,
                "原有" if k in old else "新增",
                reason,
                proof or "待核",
            ]
        )
    ensure(len(old) == 313, "old baseline")
    save("bounds.tsv", "入口 命令 槽位 字段 目标 字面值 来源 分类 关联", result)
    print("bounds", Counter((r[6], r[7]) for r in result))
    print("forms", len(forms), "samples", len(ids))


def releases(pdf):
    ensure(
        hashlib.sha256(pdf.read_bytes()).hexdigest()
        == "70b9196bd55ca633173aebb24d2d0895a9ffd9ae453830451c37403d429b31b4",
        "P1105470-20EN Rev B",
    )
    ensure(
        hashlib.sha256(pdf.with_suffix(".txt").read_bytes()).hexdigest()
        == "be07a2b19bad001d12cc39a3322975020f790ef17540b3acb1b9fc21a6e8eba0",
        "Link-OS text",
    )
    pages = re.split(r"--- PAGE [0-9]+ ---", pdf.with_suffix(".txt").read_text())
    models = []
    versions = []
    for number, page in enumerate(pages):
        lines = page.strip().splitlines()
        for i, line in enumerate(lines):
            if line.startswith("Release Date:") and i:
                candidate = next(
                    (
                        item
                        for item in reversed(lines[max(0, i - 7) : i])
                        if re.fullmatch(r"V[0-9.]+Z[A-Z]?|Link-OS v.+", item)
                    ),
                    "待核",
                )
                versions.append(
                    (number, candidate, lines[i - 1], line.split(":", 1)[1].strip())
                )
        if number not in [6, 9, 12, 24, 27, 29, 32, 36, 38, 40, 42, 52, 58, 65]:
            continue
        pending = []
        for line in lines:
            if re.fullmatch(r"Z[DTQRE]\d{3}( Plus|XX|[CDT])?", line):
                pending.append(line)
            elif re.fullmatch(r"V\d+\. \d+\.\d+Z", line):
                ensure(pending, (number, line))
                models.extend((number, m, line.replace(" ", "")) for m in pending)
                pending = []
            else:
                ensure(not pending, (number, pending, line))
        ensure(not pending, number)
    ensure(
        len(models) == len(set(models)) and len(models) == 183 and len(versions) == 127,
        Counter(r[0] for r in models),
    )
    from link_columns import paired

    models.extend(paired())
    models.sort(key=lambda r: r[0])
    save("link-os.tsv", "页 型号 固件", models)
    save("release-index.tsv", "页 同页候选版本 日期前原文定位 发布日期", versions)
    print("Link-OS", len(models), len(versions))


if __name__ == "__main__":
    inventory(Path(sys.argv[1]), Path(sys.argv[2]))
    releases(Path(sys.argv[3]))
