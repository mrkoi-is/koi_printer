"""Supplementary legal SGD alternatives from P1134473-11EN Rev A.

Page numbers follow the frozen PDF. No registry, editor options or Dart code
participate in the expected wire bytes. Every example is for encoding only.
"""

# Scalar entries are setvar unless otherwise stated. Keep spaces, case and
# punctuation as printed. Pages 607-608 supply the three envelopes.
SCALARS = [
    ("635", "apl.enable", ("apl-d", "apl-i", "apl-e", "apl-l", "apl-m", "apl-mi", "apl-o", "apl-t")),
    ("651", "capture.channel1.port", ("serial", "usb", "bt")),
    ("661", "cradle.comm.baud", ("1200", "2400", "4800", "9600", "19200", "38400", "57600", "230400", "460800", "921600")),
    ("664", "cutter.clean_reminder_enable", ("2",)),
    ("672", "device.applicator.error_on_pause", ("disabled",)),
    ("693", "device.restore_defaults", ("device.download_interactive_mode",)),
    ("718", "device.idle_display_format", ("ip-address", "mm/dd/yy-24-hr", "mm/dd/yy-12-hr", "dd/mm/yy-24-hr", "dd/mm/yy-12-hr")),
    ("760", "device.sensor_profile", ("store", "usb_host")),
    ("842", "device.diagnostic_print", ("enabled",)),
    ("852", "mcr.out", ("alert",)),
    ("866", "media.dynamic_length_calibration", ("off",)),
    ("871", "media.media_low.warning", ("enabled",)),
    ("881", "media.printmode", ("P", "A", "C", "D", "F", "L", "U", "K", "V", "S")),
    ("949", "power.battery_led_enable", ("off",)),
    ("968", "power.wake.radio", ("off",)),
    ("1036", "usb.host.config_info_to_usb", ("no",)),
    ("1092", "zpl.label_orientation", ("180", "270")),
    ("1107", "device.allow_non_display_numeric_comparison", ("no print",)),
    ("1112", "bluetooth.discoverable", ("off",)),
    ("1117", "bluetooth.power_class", ("3",)),
    ("1121", "bluetooth.page_scan_window", ("60",)),
    ("1123", "bluetooth.minimum_security_mode", ("3", "4")),
    ("1188", "internal_wired.ip.dhcp.arp_verify", ("on",)),
    ("1233", "ip.address_mode", ("all",)),
    ("1269", "ip.ftp.request_password", ("yes",)),
    ("1295", "ip.mirror.interface", ("wired", "wireless")),
    ("1315", "ip.pop3.print_body", ("on",)),
    ("1326", "ip.primary_network", ("2",)),
    ("1330", "ip.snmp.enable", ("off",)),
    ("1342", "ip.tcp.nagle_algorithm", ("disabled",)),
    ("1389", "wlan.8021x.authentication", ("leap", "eap-tls", "peap", "ttls", "fast")),
    ("1402", "wlan.allowed_band", ("5",)),
    ("1454", "wlan.ip.wins.permanent_source", ("on",)),
    ("1467", "wlan.keep_alive.enable", ("off",)),
    ("1482", "wlan.pmf", ("required",)),
    ("1484", "wlan.preamble", ("short",)),
    ("1491", "wlan.roam.monitor", ("print", "serial", "file")),
    ("1492", "wlan.roam.neighbor_assist", ("off",)),
    ("1496–1497", "wlan.security", ("none", "wep 40-bit", "wep 128-bit", "eap-tls", "eap-ttls", "eap-fast", "peap", "leap", "wpa psk", "wpa eap-tls", "wpa eap-ttls", "wpa eap-fast", "wpa peap", "wpa leap", "kerberos", "wpa sae")),
    ("1510", "wlan.tx_power", ("1", "5", "20", "30", "50")),
    ("1511", "wlan.tx_rate", ("2", "5.5", "11")),
    ("1514", "wlan.wep.auth_type", ("shared",)),
    ("1529", "rfid.enable", ("off",)),
    ("1535", "rfid.reader_1.antenna_port", ("E1", "E2", "E3", "E4", "D1", "D2", "D4", "C1", "C2", "C3", "C4", "B1", "B2", "B3", "B4", "A1", "A2", "A3")),
    ("1560", "rfid.tag.type", ("none", "class0", "class0+", "class1_64bit", "class1_96bit", "ucode_epc_1_19", "class0+_impinj", "ISO18000A", "ISO18000B", "detect", "tagit", "icode", "pico", "ISO15693", "EPC", "UIC", "mifare_ultralight")),
]

# Pages 795–797. Each range change presumes the given name already exists
# with the indicated type. Creation and modification use distinct domains.
VARIABLES = [
    ("memo", "STRING", "1-8", "note", "1-10"),
    ("count", "INTEGER", "1-9", "3", "1-12"),
    ("rate", "DOUBLE", "1.0-5.0", "2.5", "1.0-6.0"),
    ("color", "CHOICES", "red,blue", "blue", "red,blue,green"),
    ("paper", "UPDOWNCHOICES", "a,b,c", "b", "a,b,c,d"),
    ("copies", "UPDOWNINTEGER", "1-8", "2", "1-10"),
    ("size", "UPDOWNDOUBLE", "0.0-3.0", "1.5", "0.0-4.0"),
]


def options():
    for page, name, values in SCALARS:
        for value in values:
            yield page, "setvar", name, [value], value
    for connection in ("conn1", "conn2"):
        for verb in ("setvar", "do"):
            for value in ("off", "interval", "both"):
                yield "1363", verb, f"weblink.ip.{connection}.test.test_on", [value], value
    for key, kind, limits, default, changed in VARIABLES:
        if kind != "INTEGER":  # already exercised by the printed example
            args = [key, kind, limits, default]
            yield "796–797", "setvar", "device.user_vars.create", args, f"{key}:{kind}:{limits}:{default}"
        if kind != "CHOICES":  # already exercised by the printed example
            args = [key, kind, changed]
            yield "795–797", "setvar", "device.user_vars.set_range", args, f"{key}:{kind}:{changed}"


def requests(protocol, digest):
    if protocol not in ("cpcl", "zpl"):
        raise ValueError(protocol)
    rows = []
    seen = set()
    for page, verb, name, args, value in options():
        op = f"{verb} {name}"
        command = f'{verb} "{name}" "{value}"'
        for mode, frame in (
            ("crLf", f"! U1 {command}\r\n"),
            ("space", f"! U1 {command} "),
            ("batch", f"! U {command} END \r\n"),
        ):
            params = dict(protocol=protocol, command=op, args=list(args), sgd=mode)
            key = f"{protocol}/sgd/{op}/" + digest(params)[:20]
            if key in seen:
                raise ValueError(key)
            seen.add(key)
            expected = {"bytes": list(frame.encode("ascii")), "reply": None}
            rows.append(dict(params, source=page, rule="manual/choice", id=key, expected=expected))
    return rows
