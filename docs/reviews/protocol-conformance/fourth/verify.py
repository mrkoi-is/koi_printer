"""Verify local runs and derived inputs. Refuse to certify unknown device behavior."""

import json
import sys
from hashlib import sha256
from pathlib import Path

sys.path.insert(1, str(Path(__file__).resolve().parent.parent / "third"))
from evidence import ROOT, load, quality, web
from history import HERE, check, table, write

from tool import check_second as gate
from tool import verify_stability


def compare(endpoints, clipboard):
    check(len(endpoints) == len({r[7] for r in endpoints}) == 225, "endpoint identity")
    copied = {r[2]: r[3] for r in clipboard}
    check(len(copied) == len(clipboard) == 130, "clipboard identity")
    for row in endpoints:
        if row[8] == "编码":
            check(copied.get(row[7]) == row[9], row[7])
        else:
            check(row[8] == "拒绝" and row[7] not in copied and row[9] == "-", row[7])
    for key in ("cpcl.sgd", "zpl.sgd"):
        for r in gate.historical_queries(key):
            if "bytes" in r["expected"]:
                check(
                    copied[r["id"]]
                    == sha256(bytes(r["expected"]["bytes"])).hexdigest(),
                    key,
                )


def main(v):
    validation = v / "quality3"
    current = v / "replay2"
    verify_stability.verify_sources(current / "replay/sources.json")
    for name in ["replay", "tspl-replay", "positive-editor", "direct-reply"]:
        check(
            (current / (name + ".tsv")).read_bytes()
            == (HERE.parent / "second" / (name + ".tsv")).read_bytes(),
            name,
        )
    compare(table("../fourth/endpoints.tsv")[1:], table("../fourth/clipboard.tsv")[1:])
    summary = load(validation / "second/verified-samples.json")
    check(
        summary["inputs"] == 51033
        and summary["editor"]
        == {"forms": 4521, "programs": 354, "instructions": 10549},
        "sample drift",
    )
    for key in ("cpcl.sgd", "zpl.sgd"):
        entry = summary["entries"][key]
        check(entry["positiveForms"] == 1507 and entry["cases"] == 8931, key)
    for group, total, digest in [
        ("apg", 18, "af412174dadff01b4cc561122f979ee3130af01a87e9a3d789c9a2037c5ecce7"),
        (
            "endpoints",
            293,
            "16d0782c6eb7c190167784d635c4e5fe706e7dfba17db138c1604f620048de0c",
        ),
        (
            "ratios",
            54,
            "3a0771a21606f3ba0fa1b5379cc0ccbe500980be7887d3fb98d25c119f0f9e8a",
        ),
    ]:
        data = load(v / group / "passed.json")
        check(
            data["cases"] == total
            and data["observationsSha256"] == data["programsSha256"],
            group,
        )
        check(not (v / group / "errors.jsonl").read_bytes(), group)

        def records(name, group=group):
            return [
                json.loads(line)
                for line in (v / group / (name + ".jsonl")).read_text().splitlines()
            ]

        cases = records("cases")
        check(gate.signature(cases) == {"cases": total, "sha256": digest}, group)
        for route in ["actual", "programs"]:
            observations = records(route)
            check(
                not gate.verify(cases, observations)
                and gate.core.manuals.digest(observations)
                == data["observationsSha256"],
                route,
            )
    reports = quality(validation)
    web(v / "web", ROOT)
    write("quality.tsv", "包 套件 通过 行命中 统计行", reports)
    print(
        "quality",
        sum(r[2] for r in reports),
        "samples passed, strict device conformance not certified",
    )


if __name__ == "__main__":
    main(Path(sys.argv[1]))
