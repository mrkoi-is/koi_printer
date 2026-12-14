"""Feed independently authored programs into the actual clipboard actions."""

from collections import defaultdict
import json
import os
import subprocess
from pathlib import Path

from .zpl import verify_png

ROOT = Path(__file__).resolve().parents[3]


def programs(key, forms, defaults):
    """Combine commands only when they preserve the common initial syntax."""
    modes = ("crLf", "space", "batch") if key.endswith(".sgd") else (None,)
    for sgd in modes:
        yield from _programs(key, forms, defaults, sgd)


def _programs(key, forms, defaults, sgd):
    grouped = defaultdict(list)
    protocol = key.split(".")[0]
    for op, rows in sorted(forms.items()):
        row = min(
            (r for r in rows if "bytes" in r["expected"] and r.get("sgd") == sgd),
            key=lambda r: (len(r["expected"]["bytes"]), r["id"]),
        )
        start = row.get("state", defaults.get(protocol, {})) if not sgd else {}
        fields = (
            ("startKey", "lineMode")
            if protocol == "cpcl"
            else ("formatPrefix", "controlPrefix", "delimiter", "measurementUnit")
        )
        syntax = tuple(start[k] for k in fields) if start else ()
        solo = op in ("~JK", "~DY <png>") or row["expected"].get("after", start) != start
        grouped[syntax, op if solo else ""].append(row)
    for (syntax, _), rows in grouped.items():
        for pos in range(0, len(rows), 32):
            part = rows[pos : pos + 32]
            program = {
                "protocol": protocol,
                "version": 1,
                "sgd": sgd,
                "commands": [[r["command"], r["args"]] for r in part],
            }
            if syntax:
                program["syntax"] = list(syntax)
            yield program, part


def check(received, batches):
    if len(received) != len(batches) or not received:
        raise ValueError("Unexpected editor observation count")
    total = 0
    for (program, rows), actual in zip(batches, received):
        if program["sgd"] in ("space", "batch"):
            frames = [bytes(row["expected"]["bytes"]) for row in rows]
            if program["sgd"] == "batch":
                # P1134473-11EN pp. 607–608. Keep spaces inside quoted values.
                prefix, tail = b"! U ", b" END \r\n"
                if not all(f.startswith(prefix) and f.endswith(tail) for f in frames):
                    raise ValueError("Missing SGD batch envelope")
                bodies = [f[len(prefix) : -len(tail)] for f in frames]
                expected = prefix + b" ".join(bodies) + tail
            else:
                expected = b"".join(frames)
            if "\n" in actual or bytes.fromhex(actual) != expected:
                raise ValueError("Incorrect editor " + program["sgd"] + " frame at " + rows[0]["id"])
            total += len(rows)
            continue
        lines = actual.split("\n")
        if len(lines) != len(rows):
            raise ValueError("Incorrect number of copied instructions")
        for row, line in zip(rows, lines):
            wire = bytes.fromhex(line)
            if program["protocol"] == "zpl" and row["command"] == "~DY <png>":
                ok = verify_png(row["args"], wire)
            else:
                ok = list(wire) == row["expected"]["bytes"]
            if not ok:
                raise ValueError("Unexpected copied bytes for " + row["id"])
            total += 1
    return total


def run(out, batches):
    requests = out / "editor-inputs.json"
    observations = out / "editor-wire.json"
    observations.unlink(missing_ok=True)
    requests.write_text(json.dumps([doc for doc, _ in batches]))
    subprocess.run(
        ["flutter", "test", "--no-pub", "-r", "expanded", "tool/verify_native_program_test.dart"],
        check=True,
        cwd=ROOT / "koi_printer_editor",
        env={**os.environ, "KOI_EDITOR_PROBE": str(out.resolve())},
    )
    count = check(json.loads(observations.read_text()), batches)
    print(count, "editor instructions verified in", len(batches), "programs")
    identities = [(p["protocol"], p["sgd"], r["command"]) for p, rows in batches for r in rows]
    if len(set(identities)) != count:
        raise ValueError("Repeated editor endpoint, framing and form")
    distinct = {(protocol, mode is not None, name) for protocol, mode, name in identities}
    return {"programs": len(batches), "forms": len(distinct), "instructions": count}
