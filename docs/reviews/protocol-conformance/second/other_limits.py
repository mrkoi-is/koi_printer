"""Classify remaining non-TSPL goals without suppressing any missing row.

Read-only replay of the two observed routes. No command encoding or printer I/O.
Only the exact fixed-width ZPL requests below can establish numeric equality.
"""

import csv
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT))
from tool import check_second as gate

FIXED = {
    "^SS": ("349", "000,000,000,0001,000,000,000,000,000"),
    "^ST": ("351", "01,01,1998,00,00,00,M"),
}
EPSON = {
    "DLE DC4 <fn=3> <pattern>": (10, "a、n、r、t1、t2 按机型指定，需同一机型的组合表"),
    "ESC ( A <fn=48>": (21, "蜂鸣次数和周期未获此端点的适用机型依据"),
    "ESC ( A <fn=97> <timed>": (22, "不能套用预设音型的次数范围"),
    "FS ( L <fn=80>": (83, "两位十进制字符能表示 99，容差还取决于机型"),
    "GS ( E <fn=3>": (111, "内存开关编号与写入位掩码取决于机型"),
    "GS ( E <fn=4>": (112, "内存开关编号取决于机型"),
    "GS ( E <fn=5>": (113, "自定义项编号与取值需配对，依机型而定"),
    "GS ( E <fn=6>": (114, "可查询的自定义项编号取决于机型"),
    "GS v 0": (250, "纵向点数按机型确定，横向字节数上限不能横移"),
}
for alias in (1, 2, 3, 49, 50, 51):
    EPSON[f"GS ( M <fn={alias}>"] = (160 + alias % 48, "存储区编号取决于机型")


def check(condition, label):
    if not condition:
        raise ValueError(label)


def read_json(path):
    return json.loads(path.read_text())


def read_rows(path):
    with path.open(encoding="utf-8", newline="") as stream:
        return list(csv.reader(stream, delimiter="\t"))


def witnesses(root, keys):
    """Use ID joins, not positional matches, and validate all target assertions."""
    found = defaultdict(list)
    lock = read_json(gate.LOCK)
    baseline = root / "gate-03/second"
    for name in [*sorted({p for p, command in keys}), "extras"]:
        extra = name == "extras"
        folder = root / "extras" if extra else baseline / name

        def read(stem, folder=folder, extra=extra):
            if extra:
                return read_json(folder / (stem + ".json"))
            with (folder / (stem + ".jsonl")).open() as stream:
                return [json.loads(line) for line in stream]

        rows = read("cases")
        signature = read_json(folder / "verified.json")["inputs"] if extra else lock[name]
        check(gate.signature(rows) == signature, f"{name} digest")
        targets = [row for row in rows if (row["protocol"], row["command"]) in keys and "sgd" not in row]
        ids = {row["id"] for row in targets}
        check(len(ids) == len(targets), f"{name} repeated id")
        for route in ("actual", "programs"):
            seen = [row for row in read(route) if row["id"] in ids]
            check(not gate.verify(targets, seen), (name, route))
        for row in targets:
            found[row["protocol"], row["command"]].append(row)
    return found


def describe(target, records):
    protocol, command, field, label, direction, requested = target
    idx = int(field) - 1
    legal = [r for r in records if "bytes" in r["expected"]]
    illegal = [r for r in records if "error" in r["expected"]]

    def one(rows, test):
        answer = next((r for r in rows if test(r["args"])), None)
        check(answer is not None, target)
        return answer

    if protocol == "zpl":
        page, literal = FIXED[command]
        row = one(legal, lambda a: a == literal.split(","))
        actual = row["args"][idx]
        check(direction == "下界" and actual.isdecimal() and int(actual) == int(requested), target)
        check(bytes(row["expected"]["bytes"]) == (command + literal).encode("ascii"), command)
        return ["定宽同值", page, "字节含前导零，未验证无前导零的输入", actual, row["id"], "-", "-"]

    def compare(kind, page, note, positive, rejected=None):
        return [kind, page, note, "-", "-", positive["id"], rejected["id"] if rejected else "-"]

    if protocol == "cpcl":
        check(command in ("SETFF", "! U1 SETFF") and idx == 1 and requested == "0", target)
        positive = one(legal, lambda a: a == ["120", "5"])
        rejected = one(illegal, lambda a: a == ["120", "0"])
        return compare("违反单位约束", 232, "换算后至少五点，零无法满足", positive, rejected)

    check(protocol == "escPos", target)
    if command == "GS ( Q <fn=49>":
        check(requested == ("4799" if idx < 2 else "0"), target)
        good = [4798, 4798, 1, 1][idx]
        positive = one(legal, lambda a: int(a[idx]) == good)
        rejected = one(illegal, lambda a: a[:2] == ["10", "20"] and a[idx % 2] == a[2 + idx % 2])
        return compare("端点互斥", 172, "矩形的起点必须在两个轴上都严格小于终点", positive, rejected)

    if command == "FS q <image>":
        check(requested == "65535", target)
        positive = one(legal, lambda a: a[idx] == ("1023", "576")[idx])
        if idx == 0:
            return compare("超出明文范围", 95, "横向字节数上界 1023，需另验超限拒绝", positive)
        return compare("机型依据缺失", 95, "纵向字节数与可用 NV 容量受机型限制", positive)
    if command in ("GS ( L <fn=113>", "GS 8 L <fn=113>"):
        positive = one(legal, lambda a: a[idx] == {2: "49", 3: "2048", 4: "128"}[idx])
        if idx == 2:
            return compare("颜色表未列", 159, "列图颜色表只列 49、50、51，不能套用光栅图 255", positive)
        return compare("机型依据缺失", 159, "列格式两轴按机型指定，功能 112 的样本不能代替", positive)
    if command == "GS ( E <fn=52>":
        return compare("手册未列值域", 129, "格式出现 m，范围只列长度、功能和介质串", one(legal, lambda a: a == ["0"]))

    page, note = EPSON[command]
    values = [r for r in legal if len(r["args"]) > idx and r["args"][idx].isdecimal()]
    choose = min if direction == "下界" else max
    return compare("机型依据缺失", page, note, choose(values, key=lambda r: int(r["args"][idx])))


def main(root):
    header, *rows = read_rows(HERE / "bounds-open.tsv")
    targets = [r for r in rows if r[0] in ("escPos", "cpcl", "zpl")]
    check(len({tuple(row) for row in targets}) == len(targets), "Repeated target")
    data = witnesses(root, {(r[0], r[1]) for r in targets})
    output = [row + describe(row, data[row[0], row[1]]) for row in targets]
    with (HERE / "other-limits.tsv").open("w", newline="", encoding="utf-8") as out:
        writer = csv.writer(out, delimiter="\t", lineterminator="\n")
        writer.writerow(header + "分类 手册页或表行 依据 同值写法 同值ID 参考正例ID 参考拒绝ID".split())
        writer.writerows(output)
    print(Counter(r[0] for r in output), Counter(r[6] for r in output))


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build/quality/second/accept")
