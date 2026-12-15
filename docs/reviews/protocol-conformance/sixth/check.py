"""Verify a fresh sixth-round software run without changing any earlier records."""

import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from cases import generate
from dither import table as dither_table
from history import history

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parent / "fifth"))
from sgd import verify as check_conflict
from verify import ROOT, ensure, load, match, probes, quality, table, web

from tool.verify_stability import verify_sources


def check_inputs(out):
    ref = ROOT / "build/quality/full-command-reference"
    match(
        ref / "tspl.pdf",
        "72e214e4dd0c2ddaf342b6171d37519b655422c4e2f6eb849aadea05760791a9",
    )
    match(
        HERE.parent / "third/tsc.tsv",
        "42ef4526c0430642de6342d7114e748e416daf15f63160d8961c9d509fa59028",
    )
    match(
        HERE / "thresholds.tsv",
        "1a02a4ab37cc4f967adfb7d34244d22b977d0900946ff28e978d6ed4b1fdc81b",
    )
    check_conflict(ref / "zpl.txt")
    ensure(
        history(ROOT / "build/quality/third/link7.3.txt")
        == (HERE / "zebra.tsv").read_text(),
        "Zebra release rows",
    )
    with TemporaryDirectory() as tmp:
        generated = Path(tmp)
        generate(generated, ref / "tspl.txt")
        match(
            generated / "versions.json",
            "4079d0d22b8b5bfee2aa570c0522403f830448f855e22803c7a2011503513fb2",
        )
        ensure(
            (out / "versions.json").read_bytes()
            == (generated / "versions.json").read_bytes(),
            "version fixtures",
        )
    match(
        out / "dither.tsv",
        "a85f377d652eb99d3c62a32ca2f1aac8da7c5c902813bb8fbf6580571c263318",
    )
    ensure((out / "dither.tsv").read_text() == dither_table(), "dither fixtures")
    match(
        out / "models.tsv",
        "d0265a96dd30588c5762eaa989b082660ea0f1779acab57827ecd40f5e1bc427",
    )
    match(
        out / "version-observed.tsv",
        "53427e610f1919665ba5dc92ba58f3b73602ee1416908d4c90d1db279632e0c9",
    )
    result = table(
        "命令\t参数\t固件\t结论\t手册页",
        [
            (f, json.dumps(a, separators=(",", ":"), ensure_ascii=False), v, r, p)
            for f, a, _, v, r, p in load(out / "versions.json")
        ],
    )
    ensure(
        (out / "version-observed.tsv").read_text() == result,
        "SDK/editor firmware verdicts",
    )
    return result


def verify(out):
    versions = check_inputs(out)
    probes(out / "apg")
    counts = {
        "apg/target": 1,
        "apg/version": 1,
        "version-final": 1,
        "images-fixed": 194,
        "zebra": 12,
        "models": 2,
    }
    for name, n in counts.items():
        log = (out / (name + ".log")).read_text()
        ensure(log.rstrip().endswith(f"+{n}: All tests passed!"), name)
    replay = out / "confirmed-replay"
    verify_sources(replay / "replay/sources.json")
    for path in [
        "replay.tsv",
        "tspl-replay.tsv",
        "positive-editor.tsv",
        "direct-reply.tsv",
    ]:
        ensure(
            (replay / path).read_bytes()
            == (HERE.parent / "second" / path).read_bytes(),
            path,
        )
    summary = load(out / "checked/second/verified-samples.json")
    ensure(
        summary["inputs"] == 51033
        and summary["formRows"] == 4521
        and summary["surplus"]["cases"] == 4521
        and summary["editor"]
        == {"forms": 4521, "programs": 354, "instructions": 10549},
        "second baseline",
    )
    reports = quality(out / "checked")
    web(out / "web", ROOT)
    ensure(
        sum(
            line.startswith("PASS ")
            for line in (out / "web.log").read_text().splitlines()
        )
        == 11,
        "web checks",
    )
    (HERE / "versions.tsv").write_text(versions)
    (HERE / "models.tsv").write_bytes((out / "models.tsv").read_bytes())
    (HERE / "quality.tsv").write_text(table("包\t套件\t测试\t命中行\t可测行", reports))
    print(
        "Package tests:",
        sum(row[2] for row in reports),
        "Contract tests:",
        sum(counts.values()),
        "Strict conformance remains open.",
    )


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
