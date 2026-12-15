"""Crosswalk only. An operation name or an encoding test cannot certify firmware."""

from collections import Counter
from hashlib import sha256

from history import HERE, check, table, write
from matrix import epson


def outputs(name, digest):
    path = HERE / name
    check(sha256(path.read_bytes()).hexdigest() == digest, name)
    return table("../fourth/" + name)[1:]


def zebra(legacy):
    builds = [
        ("7.2", page, model, version)
        for page, model, version in table("link-os.tsv")[1:]
    ]
    builds.extend(
        ("7.2", page, model, version) for _, page, version, model, _ in legacy
    )
    builds.extend(
        (edition if source == "原件" else edition + "转引", page, model, version)
        for edition, page, source, model, version, _ in table("supplement.tsv")[1:]
    )
    check(len(builds) == len(set(builds)) == 686, "release list")
    columns = {}
    for group, index, _, names, *_ in table("../second/sgd-models-columns.tsv")[1:]:
        for model in names.split("/"):
            if not model:
                continue
            check(model not in columns, model)
            columns[model] = (
                ["Industrial", "Desktop", "Mobile"].index(group) + 3,
                int(index) - 1,
            )
    ops = {row[1]: row for row in table("../second/sgd-models-operations.tsv")[1:]}
    rows = []
    for edition, page, model, version in builds:
        for op in ["getvar wlan.region_code", "setvar device.unpause"]:
            ref, mark = "-", "未匹配"
            if model in columns:
                group, n = columns[model]
                ref, flags = ops[op][group].split()
                mark = flags[n]
            if op.startswith("getvar"):
                note = "仅有 QNx V68.18.7Z 历史语法"
            elif version == "V72.18.2Z" and model in ("ZT210", "ZT220", "ZT230"):
                note = "发行说明第142页仅列键名"
            else:
                note = "不可借用 do"
            rows.append([edition, page, model, version, op, ref, mark, note, "待证"])
    check(len(rows) == 1372 and all(r[-1] == "待证" for r in rows), "invalid inference")
    write(
        "sgd.tsv",
        "资料版次 发行页 机型 固件 操作 名称页行 名称标记 证据限制 机型动词",
        rows,
    )
    print("SGD", Counter(r[6] for r in rows))


def escpos(tests):
    data = table("epson-models.tsv")
    manual = table("../second/manual-proof.tsv")[1:]
    epson(data, manual)
    labels = {r[1]: r[2] for r in manual if r[0] == "escPos"}
    rows = []
    for protocol, form, slot, field, kind, value, loc, key, result, digest in tests:
        if protocol != "escPos":
            continue
        check(result == "编码" and labels[loc].split()[0] == form.split()[0], form)
        marks = data[int(loc)][1:]
        groups = [
            ",".join(
                m for m, flag in zip(data[0][1:], marks, strict=True) if flag == symbol
            )
            or "-"
            for symbol in "Xv-"
        ]
        rows.append([key, slot, value, loc, labels[loc], *groups, "固件及参数范围待证"])
    check(len(rows) == 29, "missing ESC/POS cases")
    write("epson.tsv", "输入ID 槽位 字面值 手册行 指令 X v 横线 结论", rows)
    print("Epson", Counter(flag for row in rows for flag in data[int(row[3])][1:]))


def tsc():
    versions = {int(r[2]): r for r in table("firmware-index.tsv")[1:] if r[0] == "tspl"}
    rows = []
    for op, line, threshold in [
        ("ELLIPSE", 2155, "6.91"),
        ("TEXT 字体", 3267, "6.80"),
        ("BLOCK 字体", 3411, "6.80"),
        ("TEXT 对齐", 3298, "6.73"),
        ("BLOCK 对齐", 3443, "6.73"),
    ]:
        anchor = versions[line]
        check(anchor[3] == f"V{threshold} EZ", op)
        for page, num, series, models, language, family, _ in table("tsc.tsv")[1:]:
            check(family in ("V", "A"), series)
            rows.append(
                [
                    page,
                    num,
                    series,
                    models,
                    language,
                    family,
                    op,
                    anchor[1],
                    line,
                    anchor[3],
                    "具体 EZ 版本待证" if family == "V" else "A 系不比较",
                ]
            )
    check(len(rows) == 310, "family table")
    write(
        "tsc.tsv",
        "机型页 行 系列 机型 语言 固件族 功能 规则页 规则行 最低版本 限制",
        rows,
    )
    print("TSC", Counter(r[-1] for r in rows))


if __name__ == "__main__":
    outputs(
        "release.tsv",
        "c1d91ceac6e269320b36ca1c03db678fa8393cf8d74d3247075f5b5582bf31ef",
    )
    zebra(
        outputs(
            "legacy.tsv",
            "108b92ee7513e122b45189c75b71bf132b8bae174ae04ab1433eb2d8c5dfb114",
        )
    )
    escpos(
        outputs(
            "endpoints.tsv",
            "d85b6126e9ceabc6e0800d8209fc386874e65635f511d83257735f614c1c4f36",
        )
    )
    tsc()
