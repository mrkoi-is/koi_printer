"""Compare independently specified byte, error, response and session contracts."""

from collections import Counter
from importlib import import_module
import argparse
import csv
import json
from pathlib import Path
import re
import sys

if __package__:
    from . import protocol_conformance as core
else:
    import protocol_conformance as core

DOCS = core.manuals.DOCS
PROTOCOLS = ("escPos", "cpcl", "tspl", "zpl")
SUITES = (*PROTOCOLS, "cpcl.sgd", "zpl.sgd")
LOCK = DOCS / "second" / "evidence-lock.json"
DEFAULTS = {
    "cpcl": {"lineMode": "crLf", "startKey": 33},
    "zpl": {"formatPrefix": 94, "controlPrefix": 126, "delimiter": 44, "measurementUnit": "dots"},
}


def prepare(protocol, rows):
    cases = []
    ids = set()
    limits = json.loads(core.manuals.MANIFEST.read_text())["protocols"]
    limit = 252 if protocol == "escPos" else limits[protocol]["pages"] - (18 if protocol == "tspl" else 0)
    for row in rows:
        name, args, data = row["form"], row["args"], row["expected"]
        if (
            set(row) - {"form", "page", "args", "rule", "expected", "state", "after", "reply"}
            or not all(isinstance(row[key], str) and row[key].strip() for key in ("form", "rule"))
            or not isinstance(args, list)
            or not all(isinstance(a, str) for a in args)
        ):
            raise ValueError(f"Invalid instruction {row!r}")
        page = str(row["page"])
        for part in page.split(","):
            m = re.fullmatch(r"(\d+)(?:[–-](\d+))?", part.strip())
            if not m or not 1 <= int(m[1]) <= int(m[2] or m[1]) <= limit:
                raise ValueError(f"Bad locator for {name}: {page}")
        if data is None:
            if "after" in row or "reply" in row:
                raise ValueError(f"Invalid postcondition on rejection {name}")
            want = {"error": "argument"}
        else:
            if not isinstance(data, bytes) or not data:
                raise ValueError(f"Missing byte assertion: {name} {args}")
            want = {"bytes": list(data)}
            if "reply" in row:
                if row["reply"] is not None and (not isinstance(row["reply"], str) or not row["reply"]):
                    raise ValueError(f"Invalid response contract {name}")
                want["reply"] = row["reply"]
        inp = {"protocol": protocol, "command": name, "args": args}
        if "state" in row or "after" in row:
            base = DEFAULTS[protocol]
            for field in ("state", "after"):
                if set(row.get(field, {})) - set(base):
                    raise ValueError(f"Unknown {field} key {name}")
            state = {**base, **row.get("state", {})}
            if state != base or "after" in row:
                inp["state"] = state
            if "after" in row:
                want["after"] = {**state, **row["after"]}
        # The identity deliberately excludes the expected result.
        identity = {**inp}
        if identity.get("state") == DEFAULTS.get(protocol):
            identity.pop("state", None)
        key = protocol + "/" + name + "/" + core.manuals.digest(identity)[:20]
        if key in ids:
            raise ValueError(f"Duplicate input {key}: {args}")
        ids.add(key)
        cases.append(dict(inp, id=key, expected=want, source=page, rule=row["rule"]))
    if not cases:
        raise ValueError(f"Empty {protocol} case list")
    return cases


def verify(cases, actual):
    remaining = {item["id"]: item for item in cases}
    if not remaining or len(remaining) != len(cases):
        raise ValueError("Empty or duplicate expectations")
    errors = []
    for row in actual:
        case = remaining.pop(row["id"], None)
        if not case or set(row) != {"id", "actual"}:
            raise ValueError("Unknown or duplicate result " + row["id"])
        want = case["expected"]
        got = dict(row["actual"])
        for opt in ("reply", "after"):
            if opt not in want and "bytes" in want:
                got.pop(opt, None)
        # DEFLATE has multiple correct bit streams. Decode and validate both
        # sides against the independently supplied image, including its CRC.
        if (
            case["protocol"] == "zpl"
            and case["command"] == "~DY <png>"
            and "bytes" in want
            and core.valid_bytes(got.get("bytes"))
        ):
            check = import_module(core.manuals.__package__ + ".second.zpl").verify_png
            if not all(check(case["args"], bytes(item["bytes"])) for item in (want, got)):
                errors.append({**case, "actual": row["actual"]})
                continue
            got = {**got, "bytes": want["bytes"]}
        if core.manuals.digest(want) != core.manuals.digest(got):
            errors.append({**case, "actual": row["actual"]})
    if remaining:
        raise ValueError(f"Missing observations: {len(remaining)}")
    return errors


def generate(protocol, *, extended=False, supplemental=True):
    package = core.manuals.__package__ + ".second."
    if protocol.endswith(".sgd"):
        module = import_module(package + "sgd")
        cases = module.requests(protocol.split(".")[0], core.manuals.digest)
    else:
        module = import_module(package + protocol.lower())
        rows = list(module.cases())
        if extended and protocol in ("escPos", "cpcl", "zpl"):
            extra = import_module(package + protocol.lower() + "_negative")
            rows.extend(extra.cases())
        if extended and supplemental and protocol in ("escPos", "tspl", "zpl"):
            additional = import_module(package + protocol.lower() + "_more")
            rows.extend(additional.cases())
        cases = prepare(protocol, rows)
        if extended:
            replies = import_module(package + "replies")
            for case in cases:
                if "bytes" in case["expected"] and "reply" not in case["expected"]:
                    contract = replies.supplement(protocol, case)
                    if contract:
                        case["expected"]["reply"] = contract[0]
    return sorted(cases, key=lambda row: row["id"])


def signature(cases):
    return {"cases": len(cases), "sha256": core.manuals.digest(cases)}


def index(protocol, cases, catalog):
    """Require exact positive membership and all three Zebra envelope formats."""
    forms = {key: [] for key in catalog}
    if not forms or len(forms) != len(catalog):
        raise ValueError(f"Empty or duplicate catalog: {protocol}")
    modes = {"crLf", "space", "batch"} if protocol.endswith(".sgd") else {None}
    for case in cases:
        op = case["command"]
        if case["protocol"] != protocol.split(".")[0] or op not in forms or case.get("sgd") not in modes:
            raise ValueError(f"Unexpected {protocol} stimulus: {op}")
        forms[op].append(case)
    for op, rows in forms.items():
        if {r.get("sgd") for r in rows if "bytes" in r["expected"]} != modes:
            raise ValueError(f"Missing positive evidence: {protocol} / {op}")
    return forms


def matrix_rows(protocol, forms):
    for op, rows in sorted(forms.items()):
        counts = Counter(field for r in rows for field in r["expected"])
        yield [
            protocol,
            op,
            "|".join(sorted({r["source"] for r in rows})),
            counts["bytes"],
            counts["error"],
            counts["reply"],
            counts["after"],
            core.manuals.digest(rows),
        ]


def observe(cases):
    # Keep the two routes in separate Dart processes. Batch protocols to avoid
    # recompiling the whole SDK for each individual entry point.
    inputs = [{k: v for k, v in case.items() if k not in ("expected", "source", "rule")} for case in cases]
    actual = core.observe(inputs)
    programs = core.observe([dict(row, program=True) for row in inputs])
    for rows in (actual, programs):
        if [r["id"] for r in rows] != [r["id"] for r in inputs]:
            raise ValueError("Observation order or identity changed")
    return actual, programs


def record_results(protocol, out, cases, actual, programs):
    marker = out / "passed.json"
    errors = verify(cases, actual)
    errors.extend(dict(item, route="program") for item in verify(cases, programs))
    for fname, rows in [("cases", cases), ("actual", actual), ("programs", programs), ("errors", errors)]:
        with (out / (fname + ".jsonl")).open("w", encoding="utf-8") as dst:
            for row in rows:
                print(json.dumps(row, ensure_ascii=False, separators=(",", ":")), file=dst)
    counts = Counter(row["command"] for row in cases if "bytes" in row["expected"])
    print(protocol, "cases", len(cases), "positive forms", len(counts), "mismatches", len(errors), flush=True)
    if errors:
        for item in errors[:10]:
            print(str(item)[:480])
        raise ValueError("Inspect " + str(out / "errors.jsonl"))
    result = {
        **signature(cases),
        "observationsSha256": core.manuals.digest(actual),
        "programsSha256": core.manuals.digest(programs),
        "positiveForms": len(counts),
        "rejected": sum("error" in row["expected"] for row in cases),
        "replies": sum("reply" in row["expected"] for row in cases),
        "transitions": sum("after" in row["expected"] for row in cases),
    }
    temp = marker.with_suffix(".tmp")
    core.write(temp, result)
    temp.replace(marker)
    return result


def historical_queries(protocol):
    """Independent V68.18.7Z supplement. Preserve the frozen second-round inputs."""
    if not protocol.endswith(".sgd"):
        return []
    cases = []
    for mode, wire in [
        ("crLf", '! U1 getvar "wlan.region_code"\r\n'),
        ("space", '! U1 getvar "wlan.region_code" '),
        ("batch", '! U getvar "wlan.region_code" END \r\n'),
    ]:
        for args in [[], ["extra"]]:
            entry = protocol.split(".")[0]
            command = "getvar wlan.region_code"
            stimulus = dict(protocol=entry, command=command, args=args, sgd=mode)
            identifier = f"{entry}/sgd/{command}/" + core.manuals.digest(stimulus)[:20]
            expected = {"error": "argument"} if args else {
                "bytes": list(wire.encode("ascii")),
                "reply": "sgd/wlan.region_code",
            }
            cases.append(dict(stimulus, id=identifier, source="P1105470-20EN p.113",
                              rule="V68.18.7Z region vs country", expected=expected))
    return cases


def evaluate(protocol, out):
    out.mkdir(parents=True, exist_ok=True)
    (out / "passed.json").unlink(missing_ok=True)
    cases = generate(protocol) + historical_queries(protocol)
    return cases, record_results(protocol, out, cases, *observe(cases))


def arity_probes(forms):
    """Separate API misuse probes. Never count these as grammar branches."""
    for values in forms.values():
        item = next(r for r in values if "bytes" in r["expected"])
        yield dict(
            item,
            args=[*item["args"], *(["unexpected"] * 64)],
            id="surplus/" + item["id"],
            rule="API surplus arguments",
            expected={"error": "argument"},
        )


def suite(catalog_file, out, *, editor=False):
    ui = import_module(core.manuals.__package__ + ".second.editor")
    batches = []
    out.mkdir(parents=True, exist_ok=True)
    marker = out / "verified-samples.json"
    table = out / "form-matrix.tsv"
    for path in (marker, table):
        path.unlink(missing_ok=True)
    catalog = json.loads(catalog_file.read_text())["catalogs"]
    lock = json.loads(LOCK.read_text())
    if set(lock) != set(SUITES) or set(catalog) != set(SUITES):
        raise ValueError("Catalog or lock does not cover exactly the six entry points")
    summary = {}
    rows = []
    work = {}
    probes = []
    for key in (*SUITES, "surplus"):
        (out / key).mkdir(exist_ok=True)
        (out / key / "passed.json").unlink(missing_ok=True)
    for key in SUITES:
        cases = generate(key, extended=True)
        if signature(cases) != lock[key]:
            raise ValueError("Review changed inputs or expectations for " + key)
        cases.extend(historical_queries(key))
        forms = index(key, cases, catalog[key])
        for name, samples in forms.items():
            if any(r["args"] and "bytes" in r["expected"] for r in samples) and not any(
                "error" in r["expected"] for r in samples
            ):
                raise ValueError(f"Missing rejection sample: {key} / {name}")
        work[key] = cases
        probes.extend(arity_probes(forms))
        rows.extend(matrix_rows(key, forms))
        if editor:
            batches.extend(ui.programs(key, forms, DEFAULTS))
    work["surplus"] = probes
    direct, program = observe([case for cases in work.values() for case in cases])
    start = 0
    for key, cases in work.items():
        end = start + len(cases)
        summary[key] = record_results(key, out / key, cases, direct[start:end], program[start:end])
        start = end
    surplus = summary.pop("surplus")
    with table.open("w", encoding="utf-8", newline="") as dst:
        w = csv.writer(dst, delimiter="\t", lineterminator="\n")
        w.writerow(
            [
                "entry",
                "id",
                "locators",
                "positive",
                "negative",
                "replyContracts",
                "stateChecks",
                "expectedSha256",
            ]
        )
        w.writerows(rows)
    result = {
        "entries": summary,
        "surplus": surplus,
        "inputs": sum(v["cases"] for v in summary.values()),
        "formRows": len(rows),
        "strictConformance": "not certified",
        "scope": "Command samples only. Full grammar, device states, replies and upper-layer equivalence remain separate.",
    }
    if editor:
        result["editor"] = ui.run(out, batches)
        instructions = sum(len(catalog[entry]) * (3 if entry.endswith(".sgd") else 1) for entry in SUITES)
        if result["editor"]["forms"] != len(rows) or result["editor"]["instructions"] != instructions:
            raise ValueError("Incomplete editor program coverage")
    tmp = marker.with_suffix(".tmp")
    core.write(tmp, result)
    tmp.replace(marker)
    print(result["inputs"], "inputs passed on both paths. Strict conformance not certified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("protocol", choices=(*SUITES, "all"))
    parser.add_argument("--catalog", type=Path)
    parser.add_argument("--editor", action="store_true", help="Run editor clipboard tests for every form")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.protocol == "all":
        if args.catalog is None:
            parser.error("all requires --catalog")
        suite(args.catalog, args.output, editor=args.editor)
    else:
        if args.editor:
            parser.error("--editor requires all")
        evaluate(args.protocol, args.output)


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        sys.exit(str(error))
