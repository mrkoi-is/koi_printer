"""Join the independent SGD chapter inventory to each entry separately."""

import csv
import json
from collections import Counter
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
SUPPLEMENT = {
    "do alerts.tracked_settings.zbi_notified": "补编明确",
    "getvar device.applicator.error_on_pause": "历史例证",
    "setvar mqtt.conn1.server_address": "发布说明例证",
    "setvar mqtt.conn2.server_address": "连接号替换规则，缺逐字样例",
    "setvar usb.host.template_list": "历史例证",
    "do weblink.logging.max_entries": "补编明确",
    "setvar usb.mirror.path": "机型手册明确，传输方向待核",
    "getvar rfid.antenna_sweep": "历史副本例证，现行版待核",
    "setvar device.unpause": "标题冲突，缺写入依据",
    "getvar wlan.region_code": "标题冲突，编号内有空格，缺精确查询样例",
    "do device.unpause": "参数有历史和支持文章例证，原页目标冲突",
}


def main(directory):
    raw = json.loads((HERE.parent / "sgd-operations.json").read_text())
    with (HERE / "sgd-review.tsv").open() as f:
        review = {r["operation"]: r["decision"] for r in csv.DictReader(f, delimiter="\t")}
    items = {}
    for page, verb, name, status, _ in raw:
        key = verb + " " + name
        if key in items or (key in review) != (status == "review"):
            raise ValueError(key)
        items[key] = (page, status)
    if len(items) != 1490 or len(review) != 39 or not SUPPLEMENT.keys() <= items.keys():
        raise ValueError("Review operation inventory")
    stats = {}
    for entry in ("cpcl.sgd", "zpl.sgd"):
        folder = Path(directory) / "second" / entry
        result = json.loads((folder / "passed.json").read_text())
        groups = {}
        for r in map(json.loads, (folder / "cases.jsonl").read_text().splitlines()):
            counts = groups.setdefault(r["command"], Counter())
            if "bytes" in r["expected"]:
                counts[r["sgd"]] += 1
                counts["reply"] += int("reply" in r["expected"])
            else:
                counts["reject"] += 1
        if len(groups) != result["positiveForms"] or len(groups) != 1506:
            raise ValueError(entry)
        stats[entry] = groups
    c, z = stats.values()
    if set(c) != set(z) or set(items) - set(c) != {"setvar device.unpause", "getvar wlan.region_code"}:
        raise ValueError("SGD endpoint disagreement")
    rows = [
        [
            "操作",
            "页码",
            "原始分类",
            "交叉复核",
            "CPCL CRLF",
            "CPCL 空格",
            "CPCL 批量",
            "CPCL 拒绝",
            "CPCL 回执声明",
            "ZPL CRLF",
            "ZPL 空格",
            "ZPL 批量",
            "ZPL 拒绝",
            "ZPL 回执声明",
        ]
    ]
    for key in sorted(set(items) | set(c)):
        page, status = items.get(key, ("", "supplement"))
        note = SUPPLEMENT.get(
            key, review.get(key, {"syntax": "通用语法样例", "supplement": "额外入口或兼容项"}.get(status))
        )
        if not note:
            raise ValueError(key)
        row = [key, page, status, note]
        for data in (c, z):
            counts = data.get(key, Counter())
            if key in data and (
                not all(counts[m] for m in ["crLf", "space", "batch", "reject"])
                or counts["reply"] != sum(counts[m] for m in ["crLf", "space", "batch"])
            ):
                raise ValueError(key)
            row.extend(counts[k] for k in ("crLf", "space", "batch", "reject", "reply"))
        rows.append(row)
    with (HERE / "sgd-proof.tsv").open("w", newline="", encoding="utf-8") as f:
        csv.writer(f, delimiter="\t", lineterminator="\n").writerows(rows)
    print(Counter(r[2] for r in rows[1:]))


if __name__ == "__main__":
    main(sys.argv[1])
