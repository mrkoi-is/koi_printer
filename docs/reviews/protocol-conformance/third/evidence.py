"""Verify a complete run without treating the sample count as vendor coverage."""

import json
import sys
from collections import Counter
from hashlib import sha256
from pathlib import Path

from inventory import ROOT, ensure, save


def load(path):
    return json.loads(path.read_text())


def match(path, digest):
    ensure(sha256(path.read_bytes()).hexdigest() == digest, path)


def mobile(directory, platform):
    for name, digest in load(directory / "sources.json").items():
        path = ROOT / name
        if not path.exists() and name.endswith(("/gradlew", "/gradle-wrapper.jar")):
            path = (
                ROOT
                / ".fvm/flutter_sdk/bin/cache/artifacts/gradle_wrapper"
                / Path(name).relative_to("koi_printer/example/android")
            )
        match(path, digest)
    result = load(directory / "result.json")
    ensure(result["platform"] == platform, platform)
    ensure(len({s["pid"] for s in result["sessions"]}) == 4, platform)
    ensure(
        {s["receiverId"] for s in result["sessions"]} == {result["receiver"]}, platform
    )
    ensure(
        len(result["jobs"]) == len(result["submits"]) == 5
        and set(result["submits"].values()) == {1},
        platform,
    )
    for i, job in enumerate(result["jobs"]):
        match(directory / f"job-{i}.zpl", job["sha256"])
    expected = {
        platform + "-" + s: ("transferred" if s == "transferred" else "unknown")
        for s in ["transferred", "accepted", "transmitting"]
    }
    for action in ("status", "replay"):
        ensure(
            {e["id"]: e[action]["phase"] for e in result["results"]} == expected,
            (platform, action),
        )


def quality(directory):
    checks = load(directory / "checks.json")
    names = [r["name"] for r in checks]
    ensure(
        len(names) == len(set(names))
        and names[-1] == "editor-web"
        and all(r["exitCode"] == 0 for r in checks),
        "quality checks",
    )
    required = {
        "format",
        "protocol-second",
        "coverage-gate-contract",
        "stability-verifier-contract",
        "analyze",
        "analyze-sdk-example",
        "analyze-other-examples",
        "protocol-vectors",
        "dependencies",
        "public-command-coverage",
        "coverage-inventory",
        "readme-examples",
        "protocol-evidence-contract",
        "editor-web",
        "run1-koi_printer_command-lcov",
    }
    reports = []
    for package in [
        "koi_printer_command",
        "koi_printer_connection",
        "koi_printer",
        "koi_printer_editor",
        "sdk-example",
    ]:
        label = "run1-" + package
        required.update([label, label + "-evidence"])
        result = load(directory / (label + "-tests.json"))
        ensure(sum(result["testsByFile"].values()) == result["passed"] > 0, label)
        totals = ["-", "-"]
        if package != "sdk-example":
            required.add(label + "-gate")
            coverage = load(directory / (label + "-coverage.json"))
            totals = [coverage["hit"], coverage["total"]]
        reports.append([package, result["suites"], result["passed"], *totals])
    ensure(required == set(names), required.symmetric_difference(names))
    for path, digest in load(directory / "source-sha256.json").items():
        match(ROOT / path, digest)
    return reports


def web(directory, source):
    summary = load(directory / "summary.json")
    ensure(summary["result"] == "passed" and not summary["errors"], "web results")
    ensure(
        Counter(f[0] for f in summary["frames"]) == {"print": 2, "status": 8}, "frames"
    )
    ensure(
        len({f[1] for f in summary["frames"] if f[0] == "print"}) == 2,
        "duplicate print",
    )
    for path, digest in summary["sha256"].items():
        match(source / path, digest)


if __name__ == "__main__":
    from tool.verify_stability import verify_sources

    validation, editor, android, ios, replay = [Path(p) for p in sys.argv[1:]]
    verify_sources(replay / "replay/sources.json")
    for name in ["replay", "tspl-replay", "positive-editor", "direct-reply"]:
        path = name + ".tsv"
        ensure(
            (replay / path).read_bytes()
            == (Path(__file__).resolve().parent.parent / "second" / path).read_bytes(),
            name,
        )
    mobile(android, "android")
    mobile(ios, "ios")
    web(editor, validation.parents[2])
    results = quality(validation)
    save("quality.tsv", "包 套件 通过 行命中 统计行", results)
    print("Tests", sum(row[2] for row in results))
