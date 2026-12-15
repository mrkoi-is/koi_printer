"""Require current inputs, matching baselines and fresh offline regression evidence."""

import csv
import sys
from collections import Counter
from itertools import product
from pathlib import Path

from release_table import read, rows
from verify import ROOT, ensure, load, quality, table, verify_sources, web

HERE = Path(__file__).resolve().parent
REF = ROOT / "build/quality/full-command-reference"


def check_unpause():
    """An X marks the name only, never authorization for a specific verb."""
    with (HERE.parent / "third/disputes.tsv").open(newline="") as f:
        rows = [
            r
            for r in csv.DictReader(f, delimiter="\t")
            if r["操作"] == "setvar device.unpause"
        ]
    pages = (REF / "zpl.txt").read_text().split("--- PAGE ")
    for n in (1631, 1655, 1678):
        marks = [
            line.split()[1:]
            for line in pages[n].splitlines()
            if line.startswith("device.unpause ")
        ]
        ensure(len(marks) == 1 and set(marks[0]) == {"X"}, n)
    expected = set(product(["cpcl", "zpl"], ["crLf", "space", "batch"]))
    releases = {}
    for row in rows:
        ensure(row["判定"] == "待证" and row["指令页"] == "791", row["ID"])
        key = (row["机型"], row["固件"], row["发行页"])
        releases.setdefault(key, set()).add((row["入口"], row["封装"]))
    ensure(
        len(releases) == 411 and all(r == expected for r in releases.values()),
        "release coverage",
    )
    ensure(
        Counter(r["名称标记"] for r in rows) == {"X": 1176, "无同名机型": 1290},
        "SGD name marks",
    )
    print(
        "SETVAR unknown for 411 release rows x 6 routes, including 1176 name-only matches"
    )


def inputs():
    releases = rows(ROOT / "build/quality/third/link7.3.txt", REF / "zpl.txt")
    ensure(
        (HERE / "zt610.tsv").read_text() == "".join(row + "\n" for row in releases),
        "firmware matrix",
    )
    check_unpause()
    cpcl = read(
        REF / "cpcl.txt",
        "97e1a6abdbb11d80e87cc4959373a3d8ebf72feb872c16afe34129c3629be912",
    ).split("--- PAGE ")[242]
    ensure(
        "bit 4 of <ESC>h" in cpcl and "clear the bit, send the <ESC>N" in cpcl,
        "CPCL reset",
    )
    tspl = read(
        REF / "tspl.txt",
        "fd6738b92f4e2986cc18d66896be83c31991091faa8122cbc3676ee0866c8f15",
    ).split("--- PAGE ")
    ensure(
        "V6.29 EZ" in tspl[147]
        and tspl[147].count("A2.08 EZD") == 2
        and "V7.01 EZ" in tspl[148],
        "TSPL status milestones",
    )
    activities = tspl[147].split("Status Byte #1:")[1].split("Status Byte #2:")[0]
    codes = [
        int(line.split()[8], 16)
        for line in activities.splitlines()
        if line.startswith("0 1 ")
    ]
    ensure(codes == list(b"@`BCEFKLPW"), "TSPL activity codes")


def verify(out):
    suites = {"job": 7, "raw": 3, "router": 31, "status": 9, "sgd": 18, "images": 194}
    for suite, count in suites.items():
        log = (out / (suite + ".log")).read_text()
        ensure(log.rstrip().endswith(f"+{count}: All tests passed!"), suite)
    replay = out / "confirmed-replay"
    verify_sources(replay / "replay/sources.json")
    for name in [
        "replay.tsv",
        "tspl-replay.tsv",
        "positive-editor.tsv",
        "direct-reply.tsv",
    ]:
        ensure(
            (replay / name).read_bytes()
            == (HERE.parent / "second" / name).read_bytes(),
            name,
        )
    summary = load(out / "final/second/verified-samples.json")
    ensure(
        summary["inputs"] == 51033
        and summary["editor"]
        == {"forms": 4521, "programs": 354, "instructions": 10549},
        "second baseline",
    )
    reports = quality(out / "final")
    web(out / "web", ROOT)
    ensure(
        sum(s.startswith("PASS ") for s in (out / "web.log").read_text().splitlines())
        == 11,
        "web regressions",
    )
    result = table("包\t套件\t测试\t命中行\t可测行", reports)
    (out / "quality.tsv").write_text(result)
    print(result)
    print(
        "Engineering tests",
        sum(row[2] for row in reports),
        "separate tests",
        sum(suites.values()),
    )
    print("Historical universe and device.unpause SETVAR remain unverified.")


if __name__ == "__main__":
    inputs()
    if sys.argv[1:] != ["--inputs"]:
        verify(Path(sys.argv[1]).resolve())
