"""Independent SGD boundary stimuli for Zebra P1134473-11EN Rev A.

These tests only exercise local request serialization. No printer is contacted.
The source pages below are transcribed from the manual, not an argument catalog.
Rule names distinguish explicit limits, alternate numeric spellings, and a
derived compatibility probe. The latter is not an official lower-bound claim.
"""

from decimal import Decimal


def integers():
    # Page, attribute, inclusive limits, values already covered in all three
    # envelopes. Forbidden values immediately adjacent to each end are tested.
    yield "908", "netmanage.avalanche.available_port", 0, 65535, (0,)
    yield "950", "power.battery_led_off_duration", 0, 255, ()
    yield "951", "power.battery_led_on_duration", 0, 255, ()
    yield "1290", "ip.mirror.feedback.odometer", 0, 4294967295, (0,)
    yield "1311", "ip.ping_gateway_interval", 0, 30, (0,)
    yield "1488", "wlan.roam.interval", 5, 255, ()
    for connection in ("conn1", "conn2"):
        yield "899", f"mqtt.{connection}.ping_interval", 1, 300, ()
        # Page 902 spells the wire key "intreval" in both setvar lines.
        # The page heading spells it "interval" and is not a wire example.
        yield "902", f"mqtt.{connection}.retry_intreval_random_max", 1, 600, ()


def samples():
    for page, name, low, high, covered in integers():
        for n in (low - 1, low, low + 1, high - 1, high, high + 1):
            if n not in covered:
                yield page, name, str(n), low <= n <= high, "integer"

    # The first four pages allow decimal coordinates. Exercise literal ends,
    # six-place spellings, one micro-unit inside and one micro-unit outside.
    unit = Decimal("0.000001")
    for page, suffix, lower, upper in (
        ("740", "accuracy", "0", "406700000"),
        ("741", "altitude", "-10000", "406700000"),
        ("742", "latitude", "-90", "90"),
        ("743", "longitude", "-180", "180"),
    ):
        name = "device.position." + suffix
        for edge, step in ((Decimal(lower), unit), (Decimal(upper), -unit)):
            yield page, name, str(edge), True, "numeric-spelling"
            yield page, name, f"{edge:.6f}", True, "six-places"
            yield page, name, f"{edge + step:.6f}", True, "six-places"
            yield page, name, f"{edge - step:.6f}", False, "six-places"

    # Both 1.0 and 39.0 with CR/LF are in the earlier suite. The manual also
    # shows the integer spelling 14 and explicitly allows one decimal place.
    for value in ("1", "1.1", "38.9"):
        yield "814", "ezpl.label_length_max", value, True, "inches"

    # In the ZT411 table, the 203/300/600 dpi columns have different limits.
    # Never classify a valid value for another profile as a generic error.
    for n in (-1, 0, 1, 61, 75, 76, 90, 112, 113, 180, 224, 225, 226):
        yield "869", "media.linerless_offset", str(n), 0 <= n <= 225, "dpi-union"

    # Each alternate-port section requires a valid TCP port. Adjacent sections
    # give 1–65535 for the corresponding service. In-use ports depend on the
    # device. The page 611 allconfig example includes zero, so do not assume
    # that zero is an error or a supported alternate listening endpoint.
    for pages, name in (
        ("1209–1210", "internal_wired.ip.port_alternate"),
        ("1321–1322", "ip.port_alternate"),
        ("1447–1448", "wlan.ip.port_alternate"),
    ):
        for n in (-1, 1, 2, 65534, 65535, 65536):
            yield pages, name, str(n), 1 <= n <= 65535, "tcp-port"

    # Zero means immediately idle. Nonzero timeouts start at one second.
    for n in (-1, 0, 1, 2, 65534, 65535, 65536):
        yield "1325", "ip.port_single_conn_idle_timeout", str(n), 0 <= n <= 65535, "idle"

    # Page 971 differentiates unsigned absolute settings and signed changes.
    # Retain a leading plus, and exercise integer spellings separately from the
    # tenths examples in the previous suite.
    for value in ("0", "30", "-30", "+30"):
        yield "971", "print.tone", value, True, "numeric-spelling"
    for value in ("0.1", "29.9", "-29.9", "+29.9"):
        yield "971", "print.tone", value, True, "tone-tenths"
    for value in ("31", "-31", "+31"):
        yield "971", "print.tone", value, False, "tone-overflow"

    # Page 1094 shows -90, 153, 105 and the upper bound 300. The lower
    # value is missing in print. A -30 change on ^MD (301) is analogous to
    # -300 in tenths here. Keep this compatibility test explicitly separate
    # and do not infer a rejection at -301 from the blank range endpoint.
    for value in ("-90", "153", "105", "299", "300", "301"):
        yield "1094", "zpl.relative_darkness", value, value != "301", "relative"
    yield "301,1094", "zpl.relative_darkness", "-300", True, "derived-unconfirmed"


def requests(protocol, digest):
    if protocol not in ("cpcl", "zpl"):
        raise ValueError(protocol)
    rows = []
    seen = set()
    for page, name, value, valid, rule in samples():
        op = "setvar " + name
        command = f'setvar "{name}" "{value}"'
        # The SGD envelope follows the single-line and END forms on pp.607–608.
        for mode, wire in (
            ("crLf", f"! U1 {command}\r\n"),
            ("space", f"! U1 {command} "),
            ("batch", f"! U {command} END \r\n"),
        ):
            fields = dict(protocol=protocol, command=op, args=[value], sgd=mode)
            key = f"{protocol}/sgd/{op}/" + digest(fields)[:20]
            if key in seen:
                raise ValueError(f"Duplicate SGD input {key}")
            seen.add(key)
            expected = (
                {"bytes": list(wire.encode("ascii")), "reply": None} if valid else {"error": "argument"}
            )
            rows.append(dict(fields, source=page, rule="bounds/" + rule, id=key, expected=expected))
    return rows
