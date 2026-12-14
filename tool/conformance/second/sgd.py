"""SGD packet and operation checks. Input data is the independently reviewed
manual extract, never the device registry. Page references are P1134473-11EN.
"""

import json
from .sgd_limits import domain
from pathlib import Path

GUIDE = Path(__file__).resolve().parents[3] / "docs/reviews/protocol-conformance/sgd-operations.json"
EMPTY_LITERAL = {
    686,
    737,
    744,
    755,
    783,
    805,
    816,
    825,
    827,
    835,
    839,
    849,
    863,
    900,
    961,
    1063,
    1064,
    1067,
    1068,
    1069,
    1070,
    1085,
    1292,
    1509,
    1564,
}
FILE_RESPONSES = {"setvar file.dir", "do file.dir", "setvar file.type", "do file.type"}
EXTRA_QUERIES = {
    "all": "587",
    "allc": "607",
    "allcv": "607",
    "allv": "607",
    "device.serial_number.option_board_date": "online option_board_date",
    "device.user_vars": "795–798",
    "rfid.adaptive_antenna": "legacy p.868",
    "rfid.adaptive_sweep": "1527",
    "wlan": "1412",
    "wlan.wep.key_format": "1498–1499",
    "ip.telnet.enable": "608",
    "alerts.tracked_settings.log": "632",
    "weblink": "1742",
    "alerts": "1750",
}
CONFLICTS = {
    "setvar device.unpause": ("setvar device.pause", []),
    "setvar usb.mirror.path": ("setvar usb.mirror.appl_path", ["zebra"]),
    "getvar wlan.region_code": ("getvar wlan.country_code", []),
    "getvar rfid.antenna_sweep": ("getvar rfid.adaptive_sweep", []),
}


def operations():
    """Yield (page, source classification, ID, arguments, on-wire name, value)."""
    for page, verb, name, status, inputs in json.loads(GUIDE.read_text()):
        if status == "conflict":
            if verb + " " + name not in CONFLICTS or inputs:
                raise ValueError(f"Unexpected dispute: {name}")
            continue
        for val in inputs:
            args = [] if val is None or page in EMPTY_LITERAL else [val]
            yield str(page), status, verb + " " + name, args, name, val
    for path in ["zebra", "root/appl", "a" * 255]:
        yield (
            "ZE511/521 p.115; guide p.1058",
            "model",
            "setvar usb.mirror.path",
            [path],
            "usb.mirror.path",
            path,
        )
    yield "P1062165-004 p.82", "historical", "getvar rfid.antenna_sweep", [], "rfid.antenna_sweep", None
    for name, locator in EXTRA_QUERIES.items():
        yield locator, "supplement", "getvar " + name, [], name, None
    for loc, op, args, target, value in [
        ("795–798", "getvar device.user_vars.*", ["Qty.One"], "device.user_vars.qty_one", None),
        ("795–798", "setvar device.user_vars.*", ["Qty.One", "5"], "device.user_vars.qty_one", "5"),
        ("842–843", "setvar device.diagnostic_print", ["disabled"], "device.diagnostic_print", "disabled"),
        ("983", "do device.reset", [], "device.reset", ""),
        ("legacy p.703", "do device.unpause", [""], "device.unpause", ""),
        (
            "795",
            "setvar device.user_vars.set_range",
            ["my_var", "CHOICES", "a,b,c,d,e"],
            "device.user_vars.set_range",
            "my_var:CHOICES:a,b,c,d,e",
        ),
        (
            "796",
            "setvar device.user_vars.create",
            ["userVar1", "INTEGER", "1-10", "5"],
            "device.user_vars.create",
            "userVar1:INTEGER:1-10:5",
        ),
    ]:
        yield loc, "supplement", op, args, target, value


def cases(protocol):
    seen = set()
    for page, status, op, args, name, value in operations():
        verb = op.split(" ")[0]
        command = f'{verb} "{name}"' + ("" if value is None else f' "{value}"')
        reply = "sgd/" + name if verb == "getvar" else "responseWindow" if op in FILE_RESPONSES else None
        # Section 607–608 specifies single-line, space, and batch formats.
        for mode, frame in [
            ("crLf", "! U1 " + command + "\r\n"),
            ("space", "! U1 " + command + " "),
            ("batch", "! U " + command + " END \r\n"),
        ]:
            yield (op, args, mode, page, status, {"bytes": list(frame.encode("ascii")), "reply": reply})
        if op in seen:
            continue
        seen.add(op)
        # Extra fields and line breaks must never cause a second SGD action.
        yield (
            op,
            [*args, "extra", "extra", "extra", "extra", "extra"],
            "crLf",
            page,
            "arity",
            {"error": "argument"},
        )
        if args:
            yield (
                op,
                [*args[:-1], args[-1] + '\r\n! U1 getvar "all"'],
                "batch",
                page,
                "line",
                {"error": "argument"},
            )
    for page, verb, name, status, values in json.loads(GUIDE.read_text()):
        if verb == "getvar" or status == "conflict":
            continue
        for value, valid in domain(page, name):
            if value in values and valid:
                continue
            frame = f'! U1 {verb} "{name}" "{value}"\r\n'
            expected = {"bytes": list(frame.encode("ascii")), "reply": None} if valid else {"error": "argument"}
            yield (verb + " " + name, [value], "crLf", str(page), "domain/" + status, expected)
    path = "a" * 254
    frame = f'! U1 setvar "usb.mirror.path" "{path}"\r\n'
    yield (
        "setvar usb.mirror.path",
        [path],
        "crLf",
        "1058",
        "domain/model",
        {"bytes": list(frame.encode("ascii")), "reply": None},
    )
    yield ("setvar usb.mirror.path", ["b" * 256], "space", "1058", "domain/model", {"error": "argument"})
    if len(seen) != 1506 or set(CONFLICTS) - seen != {"setvar device.unpause", "getvar wlan.region_code"}:
        raise ValueError("SGD registry evidence requires review")


def requests(protocol, digest):
    rows = []
    identities = set()
    for op, args, mode, page, status, want in cases(protocol):
        inp = dict(protocol=protocol, command=op, args=args, sgd=mode)
        key = f"{protocol}/sgd/{op}/" + digest(inp)[:20]
        if key in identities:
            raise ValueError(f"Duplicate SGD stimulus {key} {args}")
        identities.add(key)
        rows.append(dict(inp, source=page, rule=status, id=key, expected=want))
    return rows
