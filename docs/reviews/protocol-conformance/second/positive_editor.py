"""Replay every distinct successful sample at the actual Flutter clipboard boundary.

The fixture includes only programs. Observed exports are checked in Flutter and
copied command bytes are checked afterwards in Python. No device I/O occurs.
"""

from collections import Counter, defaultdict
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT))
from tool import check_second as gate
from tool import verify_stability
from tool.conformance.second import editor


def require(test, why):
    if not test:
        raise ValueError(why)


def load_cases(b, extra):
    lock = json.loads(gate.LOCK.read_text())
    if extra == "--replay":
        for key in (*gate.SUITES, "extras", "graphics", "tspl-replay"):
            folder = b / key if key == "tspl-replay" else b / "replay" / key
            cases = [json.loads(line) for line in (folder / "cases.jsonl").read_text().splitlines()]
            record = json.loads((folder / "passed.json").read_text())
            expected = gate.signature(cases)
            require(all(record[k] == v for k, v in expected.items()), key)
            require(not (folder / "errors.jsonl").read_bytes(), key)
            if key in lock:
                require(expected == lock[key], key)
            for row in cases:
                yield key, row
        return
    for key in gate.SUITES:
        folder = b / "gate-03/second" / key
        cases = [json.loads(line) for line in (folder / "cases.jsonl").read_text().splitlines()]
        require(gate.signature(cases) == lock[key], key)
        for row in cases:
            yield "main", row
    folder = b / extra
    cases = json.loads((folder / "cases.json").read_text())
    require(gate.signature(cases) == json.loads((folder / "verified.json").read_text())["inputs"], "extras")
    require(not json.loads((folder / "errors.json").read_text()), "unverified inputs")
    for row in cases:
        yield "extra", row


def combine(p, sgd, syntax, items):
    program = {
        "protocol": p,
        "version": 1,
        "sgd": sgd,
        "commands": [[r["command"], r["args"]] for r in items],
    }
    if syntax:
        program["syntax"] = list(syntax)
    return program, items


def batches(rows):
    grouped = defaultdict(list)
    for row in rows:
        p = row["protocol"]
        sgd = row.get("sgd")
        start = {} if sgd else row.get("state", gate.DEFAULTS.get(p, {}))
        fields = (
            ("startKey", "lineMode")
            if p == "cpcl"
            else ("formatPrefix", "controlPrefix", "delimiter", "measurementUnit")
        )
        syntax = tuple(start[k] for k in fields) if start else ()
        separate = row["command"] in ("~JK", "~DY <png>") or row["expected"].get("after", start) != start
        grouped[p, sgd, syntax, row["id"] if separate else ""].append(row)
    for (p, sgd, syntax, _), records in grouped.items():
        chunk = []
        size = 0
        for row in records:
            n = len(row["expected"]["bytes"])
            if chunk and (size + n > 150000 or len(chunk) == 96):
                yield combine(p, sgd, syntax, chunk)
                chunk = []
                size = 0
            chunk.append(row)
            size += n
        if chunk:
            yield combine(p, sgd, syntax, chunk)


def main(b, name, verify=False):
    verify_stability.verify_sources(b / ("replay/sources.json" if name == "--replay" else "final.json"))
    unique = set()
    rows = {}
    origins = {}
    for source, row in load_cases(b, name):
        key = row["id"]
        require(key not in unique, key)
        unique.add(key)
        if "bytes" in row["expected"]:
            rows[key] = row
            origins[key] = source
    todo = list(batches(rows.values()))
    print("editor", len(rows), "positives", len(todo), "programs", flush=True)
    if name == "--replay":
        require(len(unique) == 63849 and len(rows) == 53083, "Unexpected scope")
    out = b / ("editor-replay" if name == "--replay" else "positive-editor")
    out.mkdir(exist_ok=True)
    proof = [["集合", "入口", "用例", "组", "序列", "位置", "复制内容摘要"]]
    checks = {}
    verified = set()
    for start in range(0, len(todo), 120):
        directory = out / f"{start // 120:02}"
        work = todo[start : start + 120]
        payload = json.dumps([program for program, _ in work]).encode()
        inputs = directory / "editor-inputs.json"
        copy = directory / "editor-wire.json"
        if not copy.exists() and not verify:
            directory.mkdir(exist_ok=True)
            inputs.write_bytes(payload)
            with (directory / "flutter.log").open("w") as log:
                subprocess.run(
                    ["flutter", "test", "--no-pub", "-r", "expanded", "tool/verify_native_program_test.dart"],
                    cwd=ROOT / "koi_printer_editor",
                    check=True,
                    stdout=log,
                    stderr=subprocess.STDOUT,
                    env={**os.environ, "KOI_EDITOR_PROBE": str(directory.resolve())},
                )
        require(inputs.read_bytes() == payload, "Stale input " + str(directory))
        log = directory / "flutter.log"
        require("All tests passed!" in log.read_text(), str(log))
        for path in (inputs, copy, log):
            checks[str(path.relative_to(out))] = hashlib.sha256(path.read_bytes()).hexdigest()
        got = json.loads(copy.read_text())
        editor.check(got, work)
        for i, ((program, items), observed) in enumerate(zip(work, got, strict=True), 1):
            # The digest is shared by every instruction in this clipboard sequence.
            digest = hashlib.sha256(observed.encode()).hexdigest()
            for j, row in enumerate(items, 1):
                identity = row["id"]
                require(identity not in verified, identity)
                verified.add(identity)
                p = row["protocol"] + (".sgd" if "sgd" in row else "")
                proof.append([origins[identity], p, identity, directory.name, i, j, digest])
        print(directory.name, len(verified), "/", len(rows), flush=True)
    require(verified == rows.keys(), "unverified")
    verify_stability.verify_sources(b / ("replay/sources.json" if name == "--replay" else "final.json"))
    totals = dict(
        instructions=len(rows), sources=Counter(origins.values()), programs=len(todo), sha256=checks
    )
    if verify:
        require(json.loads((out / "verified.json").read_text()) == totals, "changed checks")
        with (HERE / "positive-editor.tsv").open(newline="") as stream:
            require(list(csv.reader(stream, delimiter="\t")) == [list(map(str, r)) for r in proof], "index")
    else:
        gate.core.write(out / "verified.json", totals)
        with (HERE / "positive-editor.tsv").open("w", newline="") as stream:
            csv.writer(stream, delimiter="\t", lineterminator="\n").writerows(proof)
    print(totals["sources"])


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), sys.argv[2], "--check" in sys.argv[3:])
