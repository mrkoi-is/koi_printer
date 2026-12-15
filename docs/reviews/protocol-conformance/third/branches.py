"""Join command/firmware references conservatively. Keep conflicts as unknown."""

from collections import Counter

from inventory import save
from matrix import check, table


def generate(operations, columns, builds, versions):
    by_model = {}
    for group, index, _, models, *_ in columns:
        for model in models.split("/"):
            if model:
                check(model not in by_model, model)
                by_model[model] = (group, int(index) - 1)
    names = {row[1]: row for row in operations}
    out = []
    for verb, peer, page in [
        ("getvar wlan.region_code", "setvar wlan.region_code", 1486),
        ("setvar device.unpause", "do device.unpause", 791),
    ]:
        row = names[verb]
        check(row[2] == "conflict" and row[3:6] == names[peer][3:6], verb)
        for release, model, version in builds:
            flag = "无同名机型"
            source = "-"
            if model in by_model:
                group, index = by_model[model]
                offset = ["Industrial", "Desktop", "Mobile"].index(group)
                source, marks = row[3 + offset].split()
                flag = marks[index]
            for p in ["cpcl", "zpl"]:
                for frame in ["crLf", "space", "batch"]:
                    key = f"{p}/{verb}/{frame}/{model}/{version}/{release}"
                    out.append(
                        [
                            key,
                            model,
                            version,
                            release,
                            p,
                            verb,
                            frame,
                            page,
                            source,
                            flag,
                            "待证",
                            "禁止借用 " + peer,
                        ]
                    )
    ensure_unique(out)
    thresholds = [
        r
        for r in versions
        if r[0] == "tspl" and r[1] == "287" and r[4] == "SET COUNTER"
    ]
    check([r[3] for r in thresholds] == ["V6.37 EZ", "V6.74 EZ"], "counter anchors")
    ez = []
    for v in [636, 637, 673, 674]:
        for i in range(51, 61):
            ref = thresholds[0 if i <= 55 else 1]
            minimum = int(ref[3][1:5].replace(".", ""))
            version = f"V{v // 100}.{v % 100:02d} EZ"
            ez.append(
                [
                    f"tspl/SET COUNTER/@{i}/{version}",
                    version,
                    i,
                    ref[3],
                    ref[2],
                    "版本条件满足" if v >= minimum else "版本过低",
                    "具体机型待证",
                ]
            )
    return out, ez


def ensure_unique(rows):
    check(
        len(rows) == len({r[0] for r in rows}) == 4932,
        "missing or duplicate SGD branch",
    )


def reset_button(builds, proof):
    # Release notes p. 67 explicitly list ZD4, ZD6 and ZD888. Match only
    # the exact model names found in that release table.
    models = [
        (m, v)
        for page, m, v in builds
        if page == "67" and m.startswith(("ZD4", "ZD6", "ZD888"))
    ]
    check(len(models) == 7, "Link-OS 6.3")
    anchors = {r[0]: r[1] for r in proof}
    for model, version in models:
        check(version == ("V89.21.05Z" if model == "ZD888" else "V84.20.22Z"), model)
        for value in ("", "on", "off"):
            op = ("setvar" if value else "getvar") + " device.reset_button_enable"
            check(anchors[op] == "756", op)
            for p in ("cpcl", "zpl"):
                for frame in ("crLf", "space", "batch"):
                    yield [
                        model,
                        version,
                        "67",
                        "756",
                        p,
                        frame,
                        op,
                        value or "无参数",
                        "查询" if not value else "无直接回执",
                        "共享协议字节测试，机型运行待证",
                    ]


def main():
    save(
        "reset-button.tsv",
        "机型 固件 发行页 指令页 入口 封装 指令 参数 预期 复用范围",
        reset_button(table("link-os.tsv")[1:], table("../second/sgd-proof.tsv")[1:]),
    )
    records, counters = generate(
        *[
            table(name + ".tsv")[1:]
            for name in [
                "../second/sgd-models-operations",
                "../second/sgd-models-columns",
                "link-os",
                "firmware-index",
            ]
        ]
    )
    save(
        "disputes.tsv",
        "ID 机型 固件 发行页 入口 操作 封装 指令页 名称页行 名称标记 判定 限制",
        records,
    )
    save("counter.tsv", "ID 版本 序号 最低版本 文本行 版本判定 范围", counters)
    print("SGD disputed candidates", Counter(r[9] for r in records))
    print("Counter boundaries", Counter(r[5] for r in counters))


if __name__ == "__main__":
    main()
