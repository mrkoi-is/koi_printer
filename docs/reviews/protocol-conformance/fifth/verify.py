"""Verify independent fifth-round probes and the shared regression baseline."""

import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parent / "third"))
from evidence import ROOT, ensure, load, match, quality, web

from tool.verify_stability import verify_sources


def ranges(values):
    result = []
    for n in sorted(values):
        if result and result[-1][1] + 1 == n:
            result[-1][1] = n
        else:
            result.append([n, n])
    return ",".join(str(a) if a == b else f"{a}..{b}" for a, b in result) or "-"


def table(header, rows):
    return header + "\n" + "".join("\t".join(map(str, row)) + "\n" for row in rows)


def probes(directory):
    for name, digest in {
        "fixtures.json": "dbffd07fe4253fe492093285e88a25310be08d61f02a9a34cc664cc2dd086685",
        "versions.json": "9b8f856b50bfb07e0139f899536c8bd5a072e1e6d97b458758b7c487fd65c8ee",
        "observed.tsv": "ccb7eecf400096420d03c29d33d34c778d952f2eef102a9f46eaa5896779cb22",
        "version-observed.tsv": "4cb8bbf6777313f4a15ba355b633b939b3335c296e1b00734c6b61abeacb9a9a",
    }.items():
        match(directory / name, digest)
    grouped = defaultdict(lambda: [set(), set()])
    rows = []
    for model, form, slot, value, ok, _, _, page in load(directory / "fixtures.json"):
        grouped[model, form, slot, page][ok].add(value)
        rows.append([model, form, slot, value, "编码" if ok else "拦截", page])
    ensure(
        len(grouped) == 66
        and len(rows) == 10779
        and sum(len(pair[1]) for pair in grouped.values()) == 273,
        "APG",
    )
    ensure(
        table("机型\t指令\t槽位\t数值\t结果\t手册页", rows)
        == (directory / "observed.tsv").read_text(),
        "APG results",
    )
    limits = table(
        "机型\t指令\t槽位\t手册页\t实测编码值\t实测拦截值",
        [(*key, ranges(yes), ranges(no)) for key, (no, yes) in grouped.items()],
    )
    rows = [
        [
            form,
            json.dumps(args, separators=(",", ":"), ensure_ascii=False),
            version,
            expected,
            page,
        ]
        for form, args, _, version, expected, page in load(directory / "versions.json")
    ]
    ensure(
        Counter(r[3] for r in rows)
        == {"ok": 27, "unsupportedFirmware": 27, "unknownFirmware": 26},
        "TSPL counts",
    )
    versions = table("命令\t参数\t固件\t结论\t手册页", rows)
    ensure(versions == (directory / "version-observed.tsv").read_text(), "TSPL results")
    return limits, versions


def verify(v):
    limits, versions = probes(v / "all")
    for name, count in [
        ("all/target", 1),
        ("all/version", 1),
        ("paper", 120),
        ("pixels", 11),
    ]:
        ensure(
            (v / (name + ".log"))
            .read_text()
            .rstrip()
            .endswith(f"+{count}: All tests passed!"),
            name,
        )
    verify_sources(v / "replay/replay/sources.json")
    for name in [
        "replay.tsv",
        "tspl-replay.tsv",
        "positive-editor.tsv",
        "direct-reply.tsv",
    ]:
        ensure(
            (v / "replay" / name).read_bytes()
            == (HERE.parent / "second" / name).read_bytes(),
            name,
        )
    sample = load(v / "quality/second/verified-samples.json")
    ensure(
        (sample["inputs"], sample["formRows"], sample["surplus"]["cases"])
        == (51033, 4521, 4521)
        and sample["editor"] == {"programs": 354, "forms": 4521, "instructions": 10549},
        "second",
    )
    reports = quality(v / "quality")
    web(v / "web", ROOT)
    for name, result in [
        ("limits", limits),
        ("versions", versions),
        ("quality", table("包\t套件\t测试\t命中行\t可测行", reports)),
    ]:
        (HERE / (name + ".tsv")).write_text(result)
    print(
        "Verified",
        sum(row[2] for row in reports),
        "package tests and 133 contract tests. Strict conformance remains open.",
    )


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
