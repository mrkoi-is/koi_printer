"""Epson APG 10.13 (mirror). Keep printed model constraints separate from firmware."""

import re
import sys
from hashlib import sha256
from pathlib import Path

from endpoints import _case, epson, gate
from history import check, table, write


def run(src, out):
    check(
        sha256(src.read_bytes()).hexdigest()
        == "11cb0cc37df13f5e24ee81c205ebad084e0a6c47b2aea320cb8bc09bd7f08132",
        "APG 10.13 text",
    )
    pages = re.split("--- PAGE [0-9]+ ---", src.read_text())
    targets = [r for r in table("../fourth/endpoints.tsv")[1:] if r[0] == "escPos"]
    models = table("epson-models.tsv")
    records = []
    cases = {}

    def limit(page, form, slot, names, allowed):
        (target,) = [r for r in targets if r[1] == form and int(r[2]) == slot]
        _, _, _, _, _, literal, loc, key, *_ = target
        check(int(literal) not in allowed, form)
        check("Ver. 10.13 p. " + str(page) in pages[page], page)
        if isinstance(allowed, range):
            desc = f"1..{allowed.stop - 1}"
            check("≤ " + str(allowed.stop - 1) + " " in pages[page], desc)
            for value in (allowed.stop - 1, allowed.stop):
                a, wire = epson(form, slot - 1, value)
                check(a[slot - 1] == value, form)
                row = gate.prepare(
                    "escPos",
                    [
                        _case(
                            loc, form, a, wire, "APG 10.13 p." + str(page) + " 参数编码"
                        )
                    ],
                )[0]
                cases[row["id"]] = row
        else:
            desc = ",".join(map(str, allowed))
        for name in names.split():
            marker = models[int(loc)][models[0].index(name)]
            records.append(
                [
                    page,
                    "TM-" + name,
                    form,
                    slot,
                    desc,
                    literal,
                    marker,
                    key,
                    "超出该版参数表",
                    "实际固件待证",
                ]
            )

    for n, group in [
        (4607, "J2000 J2100"),
        (4095, "T90 L90"),
        (2303, "T88IV T20 T88V T70"),
    ]:
        limit(306, "GS v 0", 3, group, range(1, n + 1))
    for n, group in [(576, "J2000 J2100"), (288, "T90 T70 T20 T88IV T88V U220")]:
        limit(302, "FS q <image>", 2, group, range(1, n + 1))
    for form in ["GS ( L <fn=113>", "GS 8 L <fn=113>"]:
        limit(295, form, 4, "J2000 J2100", range(1, 2049))
        limit(295, form, 5, "J2000 J2100", range(1, 129))
    for fn, page in [(3, 705), (4, 719), (5, 721), (6, 751)]:
        limit(
            page,
            f"GS ( E <fn={fn}>",
            1,
            "J2000 J2100 T90" if fn <= 4 else "J2000 J2100",
            [1, 2, 8] if fn <= 4 else [3],
        )
    for fn in [1, 2, 3, 49, 50, 51]:
        limit(
            790 + fn % 48,
            f"GS ( M <fn={fn}>",
            1,
            "J2000 J2100 T90 L90 P60",
            [1, 49] if fn % 48 == 1 else [0, 1, 48, 49],
        )
    limit(446, "ESC ( A <fn=48>", 2, "P60", list(range(1, 64)))
    limit(449, "ESC ( A <fn=97> <timed>", 1, "U230", list(range(64)))
    out.mkdir(exist_ok=True, parents=True)
    (out / "passed.json").unlink(missing_ok=True)
    probes = list(cases.values())
    check(len(probes) == 18 and len(records) == 66, "unexpected scope")
    gate.record_results("APG encoding", out, probes, *gate.observe(probes))
    write(
        "apg.tsv",
        "10.13页 机型 指令 槽位 该版取值 本次端点 现行名称标记 输入ID 手册判断 设备判断",
        records,
    )
    print(len(records), len({r[7] for r in records}))


if __name__ == "__main__":
    run(*map(Path, sys.argv[1:]))
