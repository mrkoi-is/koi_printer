"""Replay the six frozen observation sets and link manual, SDK and editor witnesses."""

import csv
import json
import re
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT))
from tool import check_second as audit
from tool.conformance.second import editor


def read_tsv(path):
    with path.open(encoding="utf-8", newline="") as src:
        return list(csv.reader(src, delimiter="\t"))


def write_tsv(name, rows):
    with (HERE / name).open("w", encoding="utf-8", newline="") as out:
        csv.writer(out, delimiter="\t", lineterminator="\n").writerows(rows)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def contains(source, page):
    for part in source.split(","):
        ends = re.split("[–-]", part)
        if int(ends[0]) <= int(page) <= int(ends[-1]):
            return True
    return False


EPSON_FAMILIES = {
    20: 24,
    64: 65,
    66: 68,
    69: 75,
    76: 83,
    99: 106,
    108: 131,
    132: 134,
    135: 139,
    140: 159,
    160: 163,
    164: 167,
    168: 169,
    170: 172,
    173: 176,
    177: 218,
    227: 229,
}
ZPL_BODY = json.loads((HERE.parent / "manuals.json").read_text())["protocols"]["zpl"]["bodyPages"]
CPCL_INDEX = {(pg, name): int(body) for pg, name, body in read_tsv(HERE / "cpcl-pages.tsv")}
# Explicitly reviewed corrections to the printed index and cross-references.
CPCL_BODY = {
    "IMAGE": (110, "目录误指 FONT-GROUP，正文 6.13"),
    "LINE": (118, "目录误指展开图形参数，正文 6.17"),
    "LMARGIN": (166, "目录指章节概述，命令在 7.2"),
    "PRINT": (104, "第 139 页同列 PRINT 和 END，第 104 页给出相同别名"),
    "ENDQR": (81, "QR 语法及样例"),
    "ENDDATAMATRIX": (55, "Data Matrix 语法及终止行示例"),
    "ENDMAXICODE": (71, "MaxiCode 语法及终止行示例"),
    "ENDPDF": (75, "PDF417 语法及终止行示例"),
    "ENDML": (124, "第 124 页给出语法，第 125 页举例"),
    "ENDMULTILINE": (124, "第 124 页给出语法，第 125 页举例"),
}


def body(entry, page, name, form=None):
    p = int(page)
    reason = "正文"
    if entry == "tspl" and name == "DOWNLOAD":
        return [149, 150], "下载语法续表"
    if entry == "tspl" and form:
        if form == "END IF":
            return [412], "原候选 END 为程序结束，条件分支另见 GPm 示例"
        if form == "BARCODE <bytes>":
            return [56, 58, 59, 61, 62], "条码参数与数据示例"
        if name == "RFID RFLOCK":
            return [389, 390], "锁定语法及示例"
    if entry == "escPos" and p in EPSON_FAMILIES:
        return list(range(p + 1, EPSON_FAMILIES[p] + 1)), "命令组的子功能行"
    if entry == "zpl":
        if name == "^CI":
            return [155, 156, 157], "字符集参数续表"
        if name == "^WX":
            return [404, 408], "无线模式分项"
        return [306 if name == "~JK" else ZPL_BODY[name]], "正文起始页"
    if entry == "cpcl":
        if form == "LINE PRINT TEXT":
            return [25], "原候选 LINE 为绘线，行打印正文另见第 25 页"
        if 29 <= p <= 33:
            p = CPCL_INDEX[page, name]
            reason = "字母索引目的页"
        if name == "ENDQR" and p == 44:
            return [44], "Aztec 语法误列 ENDQR，示例使用 ENDAZTEC，不能以 QR 的同名字节验收"
        if name in CPCL_BODY:
            p, reason = CPCL_BODY[name]
        if name.startswith("! CISDF"):
            p, reason = 312, "文件会话详述"
        if name in ("B", "VB", "BARCODE", "VBARCODE"):
            p, reason = 40, "目录指标签会话，条码语法在 6.2"
            if form:
                for kind, first in [
                    ("AZTEC", 44),
                    ("DATAMATRIX", 51),
                    ("RSS", 58),
                    ("MAXICODE", 69),
                    ("PDF-417", 73),
                    ("QR", 78),
                ]:
                    if form.startswith(name + " " + kind):
                        p, reason = first, "条码分项"
                if " type " in form:
                    return [40, 41], "条码类型表"
    return [p], reason


def match(witnesses, target):
    return [r for r in witnesses if any(contains(r["source"], pg) for pg in target)]


def main(directory, counts):
    gate = Path(directory)
    catalog = json.loads((gate / "catalog.json").read_text())
    data = gate / "second"
    result = json.loads((data / "verified-samples.json").read_text())
    lock = json.loads(audit.LOCK.read_text())
    require(set(result["entries"]) == set(audit.SUITES) == set(lock), "Missing endpoint")
    fields = read_tsv(Path(counts))
    arity = {(k, n): int(size) for k, n, size in fields}
    require(len(arity) == len(fields) == result["formRows"], "Invalid argument counts")
    old = {(r[0], r[1]): r[2:] for r in read_tsv(HERE.parent / "verification/form-index.tsv")[1:]}
    batches = []
    summary = {}
    by_name = {}
    for entry in audit.SUITES:
        cases = audit.generate(entry, extended=True)
        folder = data / entry
        saved = [json.loads(line) for line in (folder / "cases.jsonl").read_text().splitlines()]
        require(audit.signature(saved) == audit.signature(cases) == lock[entry], f"{entry} input mismatch")
        forms = audit.index(entry, cases, catalog["catalogs"][entry])
        for route, sha in [("actual", "observationsSha256"), ("programs", "programsSha256")]:
            observed = [json.loads(line) for line in (folder / (route + ".jsonl")).read_text().splitlines()]
            require(
                audit.core.manuals.digest(observed) == result["entries"][entry][sha],
                f"{entry} {route} digest",
            )
            require(not audit.verify(cases, observed), f"{entry} {route} mismatch")
        batches.extend(editor.programs(entry, forms, audit.DEFAULTS))
        summary[entry] = Counter()
        for name, witnesses in forms.items():
            key = (entry, name)
            by_name[key] = witnesses
            summary[entry]["fixed" if not arity[key] else "parameterized"] += 1
            require(not arity[key] or any("error" in r["expected"] for r in witnesses), f"no negative {key}")
    require(set(arity) == set(by_name), "Missing form")
    require({k for k in arity if k[0] in audit.PROTOCOLS} == set(old), "Core catalog changed")
    require(
        json.loads((data / "editor-inputs.json").read_text()) == [p for p, _ in batches],
        "Changed editor input",
    )
    wire = json.loads((data / "editor-wire.json").read_text())
    expected = {
        (k, n, mode)
        for k, n in arity
        for mode in (["crLf", "space", "batch"] if k.endswith(".sgd") else [None])
    }
    require(editor.check(wire, batches) == len(expected), "Editor coverage")
    locations = {}
    for program, (_, rows) in enumerate(batches, 1):
        for line, row in enumerate(rows, 1):
            key = (row["protocol"] + (".sgd" if "sgd" in row else ""), row["command"], row.get("sgd"))
            require(key not in locations, f"Duplicate editor form {key}")
            locations[key] = (program, line, row["id"])
    require(set(locations) == expected, "Editor IDs differ")
    write_tsv(
        "editor-proof.tsv",
        [["入口", "指令", "封装", "序列", "行号", "样本ID"]]
        + [[*key, *loc] for key, loc in locations.items()],
    )
    lines = [
        [
            "入口",
            "指令",
            "参数槽位",
            "定位",
            "正例",
            "拒绝",
            "回执声明",
            "状态断言",
            "编辑器序列",
            "行号",
            "编辑器样本ID",
            "拒绝样本ID",
            "预期SHA256",
        ]
    ]
    legacy = [
        [
            "协议",
            "变体",
            "原候选",
            "原定位",
            "归一正文",
            "本轮直接定位",
            "样本ID",
            "独立断言",
            "对应依据",
            "定位交集",
        ]
    ]
    for key, rows in sorted(by_name.items()):
        counts = Counter(k for row in rows for k in row["expected"])
        ref = "|".join(sorted({row["source"] for row in rows}))
        negative = next((row["id"] for row in rows if "error" in row["expected"]), "")
        lines.append(
            [
                *key,
                arity[key],
                ref,
                counts["bytes"],
                counts["error"],
                counts["reply"],
                counts["after"],
                *locations[(*key, "crLf" if key[0].endswith(".sgd") else None)],
                negative,
                audit.core.manuals.digest(rows),
            ]
        )
        if key in old and old[key][1].startswith("名称候选"):
            locators = old[key][0].split(",")
            positive = [row for row in rows if "bytes" in row["expected"]]
            candidate = old[key][1][5:].split("，")[0]
            target = sorted({pg for page in locators for pg in body(key[0], page, candidate, key[1])[0]})
            matched = match(positive, target)
            witness = (matched or positive)[0]
            legacy.append(
                [
                    *key,
                    candidate,
                    old[key][0],
                    ",".join(map(str, target)),
                    ref,
                    witness["id"],
                    witness["rule"],
                    " / ".join(dict.fromkeys(body(key[0], page, candidate, key[1])[1] for page in locators)),
                    "相交" if matched else "异页待核",
                ]
            )
    links = [
        [
            "入口",
            "目录页或行",
            "指令",
            "绑定数",
            "正文页或行",
            "同定位正例数",
            "对应样本",
            "样本页或行",
            "判据",
            "说明",
            "定位核对",
        ]
    ]
    require(len(CPCL_INDEX) == 175, "Incomplete CPCL alphabetical index")
    for entry, records in catalog["bindings"].items():
        for record in records:
            witnesses = [
                r for name in record["forms"] for r in by_name[entry, name] if "bytes" in r["expected"]
            ]
            target, note = body(entry, record["locator"], record["id"])
            aligned = match(witnesses, target)
            witness = (aligned or witnesses)[0]
            links.append(
                [
                    entry,
                    record["locator"],
                    record["id"],
                    len(record["forms"]),
                    ",".join(map(str, target)),
                    len(aligned),
                    witness["id"],
                    witness["source"],
                    witness["rule"],
                    note,
                    "相交"
                    if aligned
                    else "冲突"
                    if record["id"] == "ENDQR" and record["locator"] == "44"
                    else "异页待核",
                ]
            )
    require(len(links) == 971 and len(legacy) == 308, "Expected manual rows or name candidates missing")
    write_tsv("form-proof.tsv", lines)
    write_tsv("variants.tsv", legacy)
    write_tsv("manual-proof.tsv", links)
    print(summary)
    print(
        "forms",
        len(lines) - 1,
        "variants",
        Counter(r[-1] for r in legacy[1:]),
        "manual",
        Counter(r[-1] for r in links[1:]),
    )


if __name__ == "__main__":
    main(*sys.argv[1:])
