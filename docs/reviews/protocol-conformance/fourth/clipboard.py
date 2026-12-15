"""Exercise every positive fourth-round case in real editor clipboard actions."""

import json
import os
import subprocess
import sys
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "second"))
from positive_editor import ROOT, batches, editor, gate, require


def run(directory):
    rows = [
        json.loads(line)
        for line in (directory / "cases.jsonl").read_text().splitlines()
    ]
    proof = json.loads((directory / "passed.json").read_text())
    require(
        gate.signature(rows)
        == {
            "cases": 293,
            "sha256": "16d0782c6eb7c190167784d635c4e5fe706e7dfba17db138c1604f620048de0c",
        },
        "Changed endpoint cases",
    )
    for name in ["actual", "programs"]:
        route = [
            json.loads(line)
            for line in (directory / f"{name}.jsonl").read_text().splitlines()
        ]
        require(not gate.verify(rows, route), name)
        key = "observationsSha256" if name == "actual" else "programsSha256"
        require(gate.core.manuals.digest(route) == proof[key], name)
    for protocol in ["cpcl.sgd", "zpl.sgd"]:
        rows.extend(gate.historical_queries(protocol))
    positives = [r for r in rows if "bytes" in r["expected"]]
    work = list(batches(positives))
    require(
        len(positives) == len({row["id"] for row in positives}) == 130,
        "unexpected positive count",
    )
    output = directory / "editor-wire.json"
    output.unlink(missing_ok=True)
    (directory / "editor-inputs.json").write_text(json.dumps([p for p, _ in work]))
    subprocess.run(
        [
            "flutter",
            "test",
            "--no-pub",
            "-r",
            "expanded",
            "tool/verify_native_program_test.dart",
        ],
        check=True,
        cwd=ROOT / "koi_printer_editor",
        env={**os.environ, "KOI_EDITOR_PROBE": str(directory.resolve())},
    )
    received = json.loads(output.read_text())
    require(editor.check(received, work) == 130, "clipboard count")
    with (HERE / "clipboard.tsv").open("w") as dst:
        print("组", "位置", "输入ID", "复制字节SHA256", sep="\t", file=dst)
        for group, ((program, records), wire) in enumerate(
            zip(work, received, strict=True), 1
        ):
            for pos, (row, line) in enumerate(
                zip(records, wire.split("\n"), strict=True), 1
            ):
                print(
                    group,
                    pos,
                    row["id"],
                    sha256(bytes.fromhex(line)).hexdigest(),
                    sep="\t",
                    file=dst,
                )
    print(len(work), len(positives))


if __name__ == "__main__":
    run(Path(sys.argv[1]))
