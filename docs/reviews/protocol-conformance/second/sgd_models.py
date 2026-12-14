"""Audit the printed SGD support columns without assigning verbs to an X."""

import csv
import hashlib
import json
import re
import subprocess
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
PDF = HERE.parents[3] / "build/quality/conformance/sources/zpl.pdf"
# Reviewed column order and X origins in hundredths of a point.
GROUPS = {
    "Industrial": (
        [27122, 31399, 36210, 41021, 45298, 49575, 53852],
        [
            "105SL",
            "110Xi4/140Xi4/170Xi4/220Xi4/",
            "ZM400/ZM600",
            "ZT210/ZT220/ZT230",
            "ZT410/ZT420",
            "ZT510",
            "ZT610/ZT620",
        ],
    ),
    "Desktop": (
        [27586, 30313, 33040, 35767, 38494, 41221, 45039, 48857, 52675, 55402],
        [
            "GK420",
            "GK888t",
            "GT800",
            "GX420d",
            "HC100",
            "ZD220/ZD230",
            "ZD410/ZD420",
            "ZD500/ZD510",
            "ZD620",
            "ZD888",
        ],
    ),
    "Mobile": (
        [27354, 30054, 31674, 35454, 39234, 41934, 44634, 48414, 50034, 53814],
        [
            "iMZ220/iMZ320",
            "KR403",
            "QLn220/QLn320/QLn420",
            "ZQ112/ZQ120/ZQ220",
            "ZQ310/ZQ320",
            "ZQ510/ZQ520",
            "ZQ610/ZQ620/ZQ630",
            "ZR138",
            "ZR318/ZR328/ZR338",
            "ZR628/ZR638/ZR658/ZR668",
        ],
    ),
}
BANDS = {1650: ["Industrial", "Desktop"]}
# Physical column totals from the reviewed edition. The full-page text
# comparison checks counts by row but cannot distinguish adjacent columns.
COLUMN_TOTALS = {
    "Industrial": [218, 218, 216, 539, 619, 620, 643],
    "Desktop": [217, 217, 214, 218, 209, 564, 581, 570, 568, 564],
    "Mobile": [528, 195, 564, 61, 519, 571, 580, 61, 514, 505],
}


def require(ok, label):
    if not ok:
        raise ValueError(label)


def read_glyphs(stream):
    pages = defaultdict(lambda: defaultdict(list))
    for line in stream:
        number, _index, char, x, y, height = line.rstrip("\n").split("\t")
        if height == "1000":
            pages[int(number)][int(y)].append((int(x), char))
    require(set(pages) == set(range(1626, 1699)), "missing matrix page")
    return pages


def chars(row):
    return "".join(c for x, c in row).strip()


def read_rows(pages):
    for p, sections in pages.items():
        rows = sorted(sections.items(), reverse=True)
        groups = BANDS.get(p, ["Industrial" if p < 1650 else "Desktop" if p < 1674 else "Mobile"])
        starts = [i for i, (_, row) in enumerate(rows) if "Command Name" in chars(row)]
        require(len(starts) == len(groups), (p, starts))
        line = 0
        for i, group in zip(starts, groups):
            x_positions, titles = GROUPS[group]
            require(chars(rows[i][1]) == group + "Command Name", (p, i))
            # Compare the full printed header in text order, including the slash after 220Xi4.
            components = [name.split("/") for name in titles]
            n = 2 if group == "Desktop" else 4
            for level in range(n):
                head = "".join(
                    label[level] + ("/" if level < len(label) - 1 else "")
                    for label in components
                    if level < len(label)
                )
                require(chars(rows[i + level + 1][1]).replace(" ", "") == head, (p, level, head))
            i += n + 1
            while i < len(rows):
                y, row = rows[i]
                if chars(row).startswith("An X indicates"):
                    require(p in (1650, 1673, 1698), p)
                    break
                line += 1
                i += 1
                bounds = [y]
                marks = [x for x, c in row if c == "X"]
                label = chars(row).split("X")[0].strip()
                note = ""
                if (p, y) in {(1665, 13090), (1697, 51754)}:
                    # Detached superscript-like 'a', preserve it rather than inferring an alias.
                    require(label == "a" and rows[i][0] == y - 697, (p, y))
                    bounds.append(rows[i][0])
                    label = chars(rows[i][1]) + label
                    note = "尾部 a 偏移"
                    i += 1
                if (p, y) in {(1630, 18162), (1655, 62594), (1678, 34074)}:
                    require(rows[i][0] == y - 1000 and chars(rows[i][1]) in {"_date", "date"}, (p, y))
                    bounds.append(rows[i][0])
                    label += chars(rows[i][1])
                    note = "跨行"
                    i += 1
                require("." in label and " " not in label, (p, y, label))
                require(all(not s.strip() for s in chars(row).split("X")[1:]), (p, y))
                if (p, y) == (1680, 14626):
                    require(marks[0] == 27515 and label.endswith("dhcp_received_host_name"), marks)
                    note = "首列 X 右移 1.61 pt"
                    coords = [27354, *marks[1:]]
                else:
                    coords = marks
                require(coords == [x for x in x_positions if x in coords], (p, y, coords))
                mask = "".join("X" if x in coords else "-" for x in x_positions)
                yield group, p, line, bounds, label, mask, marks, note


def table(suffix, header, records):
    with (HERE / ("sgd-models" + suffix + ".tsv")).open("w", newline="", encoding="utf-8") as out:
        writer = csv.writer(out, delimiter="\t", lineterminator="\n")
        writer.writerow(header.split())
        writer.writerows(records)


def check_text(rows):
    # Compare against the full-page export, independently of cell coordinates.
    # This catches omitted names, annex text mistaken for a row and lost marks.
    printed = PDF.with_suffix(".txt").read_text().split("--- PAGE ")
    body = defaultdict(list)
    for group, page, line, ys, name, mask, xs, note in rows:
        body[group, page].append(name + "X" * mask.count("X"))
    require(len(body) == 74, "printed sections")
    for (group, page), entries in body.items():
        source = "".join(printed[page].split())
        require(source.startswith(str(page) + "---") and source.endswith(str(page)), page)
        table_body = source.split(group + "CommandName", 1)[1][: -len(str(page))].split("AnXindicates")[0]
        names = GROUPS[group][1]
        heading = "".join(names)
        require(heading + "".join(entries) == table_body, (group, page, "full page text differs"))
    for g, expected in zip(GROUPS, [(776, 3073, 85), (771, 3922, 118), (780, 4098, 117)]):
        masks = [r[5] for r in rows if r[0] == g]
        require(
            (len(masks), sum(m.count("X") for m in masks), sum("X" not in m for m in masks)) == expected, g
        )
        require([col.count("X") for col in zip(*masks, strict=True)] == COLUMN_TOTALS[g], f"{g} columns")
        for target in ("device.unpause", "wlan.region_code"):
            matched = [r[5] for r in rows if r[0] == g and r[4] == target]
            require(
                matched == [{"Industrial": "---XXXX", "Desktop": "-----XXXXX", "Mobile": "X-X-XXX-XX"}[g]],
                (g, target),
            )


def by_operation(rows, proofs):
    positions = defaultdict(dict)
    for g, p, i, ys, name, mask, xs, note in rows:
        require(g not in positions[name], (g, p, name))
        positions[name][g] = f"{p}/{i} {mask}"
    output = []
    counts = Counter()
    for index, proof in enumerate(proofs, 2):
        op = proof["操作"]
        labels = positions.get(op.split(" ", 1)[1], {})
        status = (
            "无同名行"
            if not labels
            else "至少一格 X"
            if any("X" in m for m in labels.values())
            else "同名全空"
        )
        counts[proof["原始分类"], status] += 1
        output.append([index, op, proof["原始分类"], *(labels.get(g, "无") for g in GROUPS), status])
    print(counts)
    table("-operations", "证据行 操作 原始分类 工业 桌面 移动 按名称查表", output)


def outside_matrix(names, proofs):
    # Locate discrete mentions only, excluding extended property names such as
    # usb.mirror.success_time.fm when looking for usb.mirror.success_time.
    pages = PDF.with_suffix(".txt").read_text().split("--- PAGE ")
    text = {n: re.sub(r"\s*_\s*", "_", page) for n, page in enumerate(pages) if n < 1626 or n > 1698}
    found = {}
    for name in sorted(names):
        pattern = re.compile(r"(?<![\w.])" + re.escape(name) + r"(?!\w|\.\w)")
        matches = [str(n) for n, t in text.items() if name in t and pattern.search(t)]
        found[name] = ",".join(matches) or "未检出"
    # A heading and the getvar target on that page can legitimately differ.
    # Preserve the discrepancy even when the wire sample has passing tests.
    pairs = {
        "capture.channel1.count": (646, "capture.count"),
        "device.serial_numbers.wired_ethernet_option_board_date": (
            778,
            "device.serial_numbers.ethernet_option_board_date",
        ),
        "sensor.front_bar.ppr_out_thold": (1000, "sensor.front_bar.paper_out_threshold"),
        "usb.mirror.success_time": (1061, "usb.mirror.success_time.fm"),
        "interface.network.active.server_address": (1167, "interface.network.server_address"),
    }
    require(
        {k for k, v in found.items() if v != "未检出"} == set(pairs) | {"zpl.command_prefix"},
        "outside mentions",
    )
    for heading, (page, wire) in pairs.items():
        require(heading in text[page].splitlines() and f'! U1 getvar "{wire}"' in text[page], heading)
        require(
            any(
                r["操作"] == "getvar " + wire
                and r["页码"] == str(page)
                and int(r["CPCL CRLF"])
                and int(r["ZPL CRLF"])
                for r in proofs
            ),
            wire,
        )
    return found


def report(rows):
    operations = defaultdict(list)
    with (HERE / "sgd-proof.tsv").open(encoding="utf-8") as stream:
        proofs = list(csv.DictReader(stream, delimiter="\t"))
        for index, proof in enumerate(proofs, 2):
            verb, name = proof["操作"].split(" ", 1)
            operations[name].append(f"{verb}@{index}")
    require(len({r["操作"] for r in proofs}) == len(proofs) == 1508, "proof rows")
    require(len(operations) == 943, "proof names")
    locations = defaultdict(list)
    matrix = []
    columns = []
    for group, (positions, titles) in GROUPS.items():
        section = [r for r in rows if r[0] == group]
        for n, (x, title) in enumerate(zip(positions, titles)):
            columns.append([group, n + 1, x, title, len(section), sum(row[5][n] == "X" for row in section)])
        print(
            group, len(section), sum(r[5].count("X") for r in section), sum("X" not in r[5] for r in section)
        )
    for g, p, i, ys, name, mask, xs, note in rows:
        locations[name].append(f"{p}/{i}")
        status = "同名" if name in operations else "仅矩阵"
        if name not in operations and name[-1] in "ab" and name[:-1] in operations:
            status += "，疑似尾注，未合并"
        matrix.append(
            [
                g,
                p,
                i,
                "/".join(map(str, ys)),
                name,
                mask,
                ",".join(map(str, xs)) or "-",
                status,
                ",".join(operations.get(name, [])) or "-",
                note or "-",
            ]
        )
    mentions = outside_matrix(locations.keys() - operations.keys(), proofs)
    diff = []
    for name in sorted(set(operations) ^ set(locations)):
        diff.append(
            [
                name,
                "仅矩阵" if name in locations else "仅候选或补录",
                ",".join(locations.get(name, [])) or "-",
                ",".join(operations.get(name, [])) or "-",
                mentions.get(name, "-"),
            ]
        )
    print(
        "matrix",
        len(locations),
        "proof",
        len(operations),
        "intersect",
        len(locations.keys() & operations.keys()),
    )
    print("labels", Counter(r[7] for r in matrix), "diff", Counter(r[1] for r in diff))
    print("operations with exact names", sum(len(operations[k]) for k in locations if k in operations))
    print(
        "operations with X",
        sum(len(operations[k]) for k in {r[4] for r in rows if "X" in r[5]} if k in operations),
    )
    by_operation(rows, proofs)
    table("", "组 页 页内行 Y 名称 按列标记 X坐标 精确关联 操作及证据行 版面说明", matrix)
    table("-columns", "组 列 X原点 原表型号 组内行数 标记数", columns)
    table("-unmatched", "名称 来源 矩阵页与行 操作及证据行 仅矩阵名称在表外的页码", diff)


if __name__ == "__main__":
    reference = json.loads((HERE.parent / "manuals.json").read_text())["protocols"]["zpl"]
    with PDF.open("rb") as f:
        require(hashlib.file_digest(f, "sha256").hexdigest() == reference["pdfSha256"], "PDF mismatch")
    with subprocess.Popen(
        ["swift", HERE / "sgd_models.swift", PDF], text=True, stdout=subprocess.PIPE
    ) as proc:
        data = read_glyphs(proc.stdout)
        require(proc.wait() == 0, "glyph extraction")
    records = list(read_rows(data))
    check_text(records)
    report(records)
