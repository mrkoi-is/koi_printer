"""Check the release-specific names against the branch overview, without aliases."""

import re
import sys
from hashlib import sha256
from pathlib import Path

from inventory import ensure, save
from matrix import table


def branches(pages):
    for page in (4, 5):
        pending = []
        for line in pages[page].strip().splitlines()[3:]:
            if line.startswith("(") or line.isdecimal():
                continue
            split = line.rsplit(" ", 1)
            if not re.fullmatch("V[0-9]+", split[-1]):
                pending.append(line)
                continue
            if len(split) == 2:
                pending.append(split[0])
            ensure(pending, line)
            for model in pending:
                yield page, model, split[-1]
            pending = []
        ensure(not pending, page)


def builds(page):
    pending = []
    for line in page.split("Models OS Branch Build\n", 1)[1].strip().splitlines():
        if line.isdecimal():
            break
        if line.startswith("V"):
            ensure(pending and re.fullmatch(r"V\d+\. 21\.\d+Z", line), line)
            for model in pending:
                yield model, line.replace(" ", "")
            pending = []
        else:
            pending.append(line)
    ensure(not pending, pending)


def run(pdf):
    text = pdf.with_suffix(".txt")
    ensure(
        sha256(pdf.read_bytes()).hexdigest()
        == "cf6ef6223f326db39e8949d11184b176eb10ef64cb198e46e1c38347e413be10",
        "P1105470-21EN Rev A",
    )
    ensure(
        sha256(text.read_bytes()).hexdigest()
        == "76ff484780c41565ab00e232bddb48eef0490d1aee194449cfb56b8d0f3cbc15",
        "7.3 text",
    )
    pages = re.split(r"--- PAGE [0-9]+ ---", text.read_text())
    overview = list(branches(pages))
    old = [(m, v) for p, m, v in table("link-os.tsv") if p == "6"]
    ensure(list(builds(pages[10])) == old, "7.2 reprint")
    actual = list(builds(pages[6]))
    ensure(len(actual) == len(set(actual)) == 25, "7.3")
    # Transcribed separately from the v7.4 mirror p. 6. Keep these unverified.
    mirror = {
        "89": "ZD220,ZD230,ZD888",
        "91": "ZQ511,ZQ521",
        "92": "ZT411,ZT421",
        "93": "ZD411,ZD421,ZD611,ZD621",
        "94": "ZE511,ZE521",
        "96": "ZT510,ZT610,ZT620",
        "97": "ZT111,ZT211,ZT231",
        "100": "ZQ610 Plus,ZQ620 Plus,ZQ630 Plus",
        "101": "ZQ310 Plus,ZQ320 Plus,ZR300 Plus",
    }
    rows = []
    for edition, source, release in [
        ("7.3", "原件", actual),
        (
            "7.4",
            "转引待核",
            [
                (name, f"V{k}.21.39Z")
                for k, names in mirror.items()
                for name in names.split(",")
            ],
        ),
    ]:
        for model, version in release:
            match = any(
                m == model and v == version.partition(".")[0] for _, m, v in overview
            )
            rows.append(
                [edition, 6, source, model, version, "同名" if match else "待核"]
            )
    save("branch-index.tsv", "页 机型 分支", overview)
    save("supplement.tsv", "版次 页 来源 型号 固件 7.3分支表", rows)
    print(
        len(overview),
        "branch entries",
        len(rows),
        "releases",
        sorted({r[3] for r in rows if r[-1] == "待核"}),
    )


if __name__ == "__main__":
    run(Path(sys.argv[1]))
