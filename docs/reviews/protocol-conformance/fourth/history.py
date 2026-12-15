"""Release-scoped links only. A family in the overview is not a model list."""

import re
import sys
from collections import Counter
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parent / "third"))
from matrix import check, table


def write(name, headers, rows):
    import csv

    with (HERE / name).open("w", newline="") as out:
        w = csv.writer(out, delimiter="\t", lineterminator="\n")
        w.writerow(headers.split())
        w.writerows(rows)


def extract(path):
    check(
        sha256(path.read_bytes()).hexdigest()
        == "be07a2b19bad001d12cc39a3322975020f790ef17540b3acb1b9fc21a6e8eba0",
        "Wrong PDFKit export",
    )
    text = path.read_text()
    check(
        sha256((HERE.parent / "third/release-index.tsv").read_bytes()).hexdigest()
        == "ce417b9ef531248972c942d21bc29bb234b282c2f9445a83ef23926599e268fd",
        "Check date inventory",
    )
    original = table("release-index.tsv")[1:]
    dates = []
    for i, (page, version, line, date) in enumerate(original, 1):
        if version == "待核":
            version = {
                "123": "V68.16.2ZA",
                "124": "V68.16.1ZA",
                "85": "V85.20.16" if date.startswith("8 ") else "V81.20.16Z/V82.20.16Z",
            }[page]
        if page == "86":
            version = "20.15Z (build)"
        dates.append([i, page, version, date])
    check(len(dates) == 127 and len({r[2] for r in dates}) == 127, "duplicate release")
    groups = re.split(
        r"^(V\d+\.\d+\.\d+Z[A-Z]?)$",
        text.split("--- PAGE 88 ---")[1],
        flags=re.MULTILINE,
    )
    pairs = []
    for version, body in zip(groups[1::2], groups[2::2], strict=True):
        refs = [r for r in dates if r[2] == version]
        if not refs:
            continue
        i, page, _, date = refs[0]
        check("Release Date: " + date in body[:400], version)
        for match in re.finditer(r"printer\s+models:\n((?:• [^\n]+\n)+)", body[:2300]):
            for bullet in match[1].splitlines():
                names = bullet[2:].split(" (")[0].split(", ")
                if not all(
                    re.fullmatch(
                        r"(?:QLn|iMZ|Z[DTQRE])(?:\d{3}[dtR]?)?(?: Healthcare| HC)?",
                        name,
                    )
                    for name in names
                ):
                    break
                for model in names:
                    pairs.append([i, page, version, model, bullet[2:]])
        if version == "V74.19.6Z":
            check("initial firmware release for the ZD500R." in body, version)
            pairs.append(
                [i, page, version, "ZD500R", "initial firmware release for the ZD500R"]
            )
        if version == "V75.19.7Z":
            check(
                "for use on the following printers:" in body
                and "--- PAGE 184 ---" in body,
                version,
            )
            for name in ["ZT410", "ZT420"]:
                line = next(
                    x for x in body.splitlines() if x.startswith("• " + name + " (")
                )
                pairs.append([i, page, version, name, "p184 " + line])
        if version == "V68.16.1Z":
            check("Original release on QLn220" in body, version)
            pairs.append([i, page, version, "QLn220", "Original release on QLn220"])
    for firmware, models in [
        ("V85.20.16", ["ZQ630", "ZQ630R"]),
        ("V81.20.16Z", ["ZQ310", "ZQ320"]),
        ("V82.20.16Z", ["ZR318", "ZR328"]),
    ]:
        line = next(
            x
            for x in text.splitlines()
            if firmware in x and all(m in x for m in models)
        )
        i = next(row[0] for row in dates if firmware in row[2])
        pairs.extend([i, 85, firmware, m, line] for m in models)
    pairs.sort()
    check(len({(r[2], r[3]) for r in pairs}) == len(pairs), "repeated pairing")
    count = Counter(r[0] for r in pairs)
    write(
        "release.tsv",
        "记录 日期页 版次 日期 本次新增机型关联",
        [r + [count[r[0]]] for r in dates],
    )
    write("legacy.tsv", "记录 日期页 固件 机型 原文定位", pairs)
    print(len(pairs), len(count), len({r[3] for r in pairs}))


if __name__ == "__main__":
    extract(Path(sys.argv[1]))
