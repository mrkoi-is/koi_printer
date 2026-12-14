"""Check result files, executable inputs and interrupted-job outcomes before publishing local tables."""

from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT))
from tool import check_second, verify_stability


def check(ok, label):
    if not ok:
        raise ValueError(label)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load(path):
    return json.loads(path.read_text())


def table(name, rows):
    with (HERE / name).open("w", encoding="utf-8", newline="") as stream:
        csv.writer(stream, delimiter="\t", lineterminator="\n").writerows(rows)


def main(out, android, ios, web):
    b = Path(out).resolve()
    gate = b / "gate-03"
    verify_stability.verify_sources(b / "final.json")
    report = load(gate / "second/verified-samples.json")
    check(
        report["strictConformance"] == "not certified"
        and report["formRows"] == 4519
        and report["inputs"] == 51021,
        "Unexpected scope",
    )
    check(report["editor"] == dict(programs=354, forms=4519, instructions=10543), "Editor matrix")
    added = load(b / "additional/verified.json")
    check(
        added["inputs"]["cases"] == 3916
        and added["editor"]["forms"] == 305
        and not load(b / "additional/errors.json"),
        "Additional cases",
    )
    extras = load(b / "extras/verified.json")
    external = load(b / "extras/cases.json")
    check(
        extras["inputs"] == check_second.signature(external)
        and extras["inputs"]["cases"] == 12263
        and extras["inputs"]["sha256"] == "6642732f657e99db9f6a0f7c5729ca6310f4bfaec56e1c8aa90df564cb290c7a"
        and not extras["remaining"]
        and sum(extras["original"].values()) == 3762
        and sum(extras["numeric_unseen"].values()) == 313
        and not load(b / "extras/errors.json"),
        "Branch supplement",
    )
    for route in ("actual", "programs"):
        check(not check_second.verify(external, load(b / "extras" / (route + ".json"))), route)
    rich = load(b / "positive-editor/verified.json")
    check(
        rich["instructions"] == 52660 and rich["sources"] == {"main": 40732, "extra": 11928},
        "Positive editors",
    )
    for path, value in rich["sha256"].items():
        check(digest(b / "positive-editor" / path) == value, path)
    check("All tests passed!" in (b / "clock-02.log").read_text(), "C02 clock")
    checks = load(gate / "checks.json")
    require = {"analyze", "protocol-second", "protocol-vectors", "editor-web"}
    check(
        require <= {c["name"] for c in checks} and all(c["exitCode"] == 0 for c in checks), "quality checks"
    )
    check(len(checks) == len(set(row["name"] for row in checks)) == 29, "Missing check")
    records = [["检查", "退出码", "秒", "日志 SHA256"]]
    for row in checks:
        records.append([row["name"], row["exitCode"], row["elapsedSeconds"], digest(ROOT / row["log"])])
    files = [["测试路径", "通过数", "源文件 SHA256"]]
    coverage = [["包", "测试文件", "通过数", "行命中", "总行", "分支命中", "总分支"]]
    inputs = {}
    snapshots = [b / "final.json", gate / "source-sha256.json"]
    for name in [
        "koi_printer_command",
        "koi_printer_connection",
        "koi_printer",
        "koi_printer_editor",
        "sdk-example",
    ]:
        path = "koi_printer/example" if name == "sdk-example" else name
        tests = load(gate / f"run1-{name}-tests.json")
        check(
            tests["passed"] == sum(tests["testsByFile"].values())
            and tests["suites"] == len(tests["testsByFile"]),
            name,
        )
        for test, count in sorted(tests["testsByFile"].items()):
            source = ROOT / path / test
            files.append([str(source.relative_to(ROOT)), count, digest(source)])
        numbers = [] if name == "sdk-example" else load(gate / f"run1-{name}-coverage.json")
        metrics = []
        if numbers:
            metrics = [numbers["hit"], numbers["total"]]
            if numbers.get("branchCoverage"):
                metrics.extend([numbers["branchCoverage"]["hit"], numbers["branchCoverage"]["total"]])
        coverage.append([name, tests["suites"], tests["passed"], *metrics, *([""] * (4 - len(metrics)))])
    mobile = [
        [
            "平台",
            "中断阶段",
            "首次提交",
            "完整输出",
            "恢复查单",
            "重放",
            "异文同号",
            "新单",
            "截获新单 SHA256",
        ]
    ]
    for platform, directory in [("android", android), ("ios", ios)]:
        folder = b / "mobile" / directory
        snapshots.append(folder / "sources.json")
        driver = (ROOT / "tool/mobile_stability/verify.mjs").read_text()
        if platform == "ios":
            driver = driver.replace(
                "timeout:45000", "timeout:args[0]==='xcrun' && args[2]==='launch'?180000:45000"
            )
        check(
            (folder / "driver.sha256").read_text().strip() == hashlib.sha256(driver.encode()).hexdigest(),
            platform + " verification script",
        )
        for stage in ("build", "install", "runtime", "shutdown"):
            check((folder / (stage + ".log")).read_text().rstrip().endswith("exit=0"), platform + " " + stage)
        evidence = load(folder / "result.json")
        check(
            len({s["pid"] for s in evidence["sessions"]}) == 4
            and len({s["receiverId"] for s in evidence["sessions"]}) == 1,
            platform + " restart evidence",
        )
        check(
            evidence["platform"] == platform
            and len(evidence["sessions"]) == 4
            and len(evidence["results"]) == 3,
            platform,
        )
        check(
            len(evidence["jobs"]) == 5
            and len(evidence["submits"]) == 5
            and sum(evidence["submits"].values()) == 5,
            platform,
        )
        for index, job in enumerate(evidence["jobs"]):
            check(job["sha256"] == digest(folder / f"job-{index}.zpl"), job["id"])
        for index, r in enumerate(evidence["results"]):
            stage = ["transferred", "accepted", "transmitting"][index]
            received = [1, 0, 1][index]
            state = "transferred" if index == 0 else "unknown"
            check(
                r["id"] == platform + "-" + stage
                and r["submits"] == r["completeJobs"] == received
                and r["replay"]["status"] == r["status"]["status"] == state
                and r["conflict"]["status"] == "failed"
                and r["fresh"]["status"] == "transferred",
                r["id"],
            )
            fresh = next(job for job in evidence["jobs"] if job["id"] == f"{platform}-fresh{index}")
            mobile.append(
                [
                    platform,
                    stage,
                    received,
                    r["completeJobs"],
                    state,
                    r["replay"]["status"],
                    r["conflict"]["status"],
                    r["fresh"]["status"],
                    fresh["sha256"],
                ]
            )
    check(load(snapshots[2]) == load(snapshots[3]), "Mobile inputs differ")
    for path in snapshots:
        for name, sha in load(path).items():
            check(inputs.setdefault(name, sha) == sha, name)
            file = ROOT / name
            if not file.exists() and name.startswith("koi_printer/example/android/"):
                file = (
                    ROOT
                    / ".fvm/flutter_sdk/bin/cache/artifacts/gradle_wrapper"
                    / name.split("/android/", 1)[1]
                )
            check(digest(file) == sha, f"Stale source: {name}")
    for mode, jobs in [("recovery", 3), ("pilot", 52)]:
        result = load(b / (mode + "-kernel.summary.json"))
        observed = verify_stability.summarize(b / (mode + "-kernel") / "events.jsonl")
        check(json.loads(json.dumps(observed)) == result, mode + " recheck")
        check(result["checkedJobs"] == jobs and result["mode"] == mode, mode)
    summary = load(b / web / "summary.json")
    for name, sha in summary["sha256"].items():
        check(digest(ROOT / name) == sha, "Web inputs differ: " + name)
    frames = Counter(frame[0] for frame in summary["frames"])
    check(
        summary["result"] == "passed"
        and not summary["blocked"]
        and not summary["errors"]
        and len(summary["passed"]) == 11
        and frames == {"print": 2, "status": 8},
        "Web assertions",
    )
    table("checks.tsv", records)
    table("suites.tsv", files)
    table("coverage.tsv", coverage)
    table("mobile.tsv", mobile)
    table("web.tsv", [["Chromium", "断言"]] + [[summary["browser"], test] for test in summary["passed"]])
    (HERE / "inputs.sha256").write_text("".join(f"{sha}  {path}\n" for path, sha in sorted(inputs.items())))
    core = [
        gate / "checks.json",
        gate / "second/verified-samples.json",
        gate / "second/form-matrix.tsv",
        gate / "second/editor-inputs.json",
        gate / "second/editor-wire.json",
        b / "arguments.tsv",
        b / "fields.jsonl",
        gate / "protocol/vectors.json",
        b / "clock-02.log",
        b / "positive-editor/verified.json",
        b / "checkpoint.dill",
        b / web / "summary.json",
        b / web / "events.jsonl",
        *snapshots,
    ]
    core.extend(sorted((b / "extras").glob("*.json")))
    core.extend(sorted((b / "positive-editor").glob("*/*.json")))
    core.extend(sorted((b / "additional").glob("*.json")))
    core.extend(sorted(gate.glob("run1-*.json*")))
    core.extend(sorted(gate.glob("run1-*.lcov")))
    for mode in ["pilot", "recovery"]:
        core.extend([b / (mode + "-kernel.summary.json"), b / (mode + "-kernel") / "events.jsonl"])
    for path in snapshots[2:]:
        core.extend(
            path.parent / name
            for name in [
                "result.json",
                "events.jsonl",
                "driver.sha256",
                "binary.json",
                "flutter.json",
                "build.log",
                "install.log",
                "runtime.log",
                "shutdown.log",
            ]
        )
        core.extend(sorted(path.parent.glob("job-*.zpl")))
    for folder in sorted((gate / "second").iterdir()):
        if folder.is_dir():
            core.extend(sorted(folder.glob("*.json*")))
    table("outputs.tsv", [["本地运行产物", "SHA256"]] + [[str(f.relative_to(ROOT)), digest(f)] for f in core])
    print("snapshots", list(map(lambda path: len(load(path)), snapshots)), len(inputs))
    print("checks", len(checks), "suites", len(files) - 1, "passed", sum(f[1] for f in files[1:]))
    print(coverage)


if __name__ == "__main__":
    main(*sys.argv[1:])
