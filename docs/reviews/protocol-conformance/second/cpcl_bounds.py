"""CPCL P1073699-001 Rev A. Explicit parameter limits in the printed tables.

Targets are individual packet parameters in dot units. An extreme position or
zero module can be valid syntax without leaving a visible mark. Dependencies
(data length, QR parity, square sizes and PDF417 capacity) stay explicit.
"""

from tool.conformance.second.cpcl import CRLF, _case, _line, _LINEAR, _VERBS, _pcx

U = ("0", "65535")
SMALL = ("0", "999")
TTF = ("10", "1450")
GROUP = ("0", "9")


def changes(base, *ranges):
    for i, values in enumerate(ranges):
        for value in values:
            args = list(base)
            args[i] = value
            yield args, f"第 {i + 1} 项取 " + (value or "缺省")


def text_cases():
    # pp.107,159. Text on p.159 and the group definition agree on 0–9,
    # although the text table says 0–10.
    styles = [
        (
            "",
            ["7", "2"],
            [(), U],
            "158–159",
            ("TEXT", "T", "VTEXT", "VT", "TEXT90", "T90", "TEXT180", "T180", "TEXT270", "T270"),
        ),
        (" <TrueType>", ["VERA.TTF", "17", "23"], [(), TTF, TTF], "158–159", None),
        (" FG", ["4"], [GROUP], "107,158–159", None),
        (
            " <scaled>",
            ["VERA.TTF", "13", "19"],
            [(), U, U],
            "144",
            ("SCALE-TEXT", "VSCALE-TEXT", "ST", "VST"),
        ),
        (
            " <fitted>",
            ["VERA.TTF", "75", "51"],
            [(), U, U],
            "146",
            ("SCALE-TO-FIT", "VSCALE-TO-FIT", "STF", "VSTF"),
        ),
    ]
    for block in ("CONCAT", "VCONCAT"):
        for a, rule in changes(["27", "36"], U, U):
            body = f"{block} {a[0]} {a[1]}\r\n7 0 2 X\r\n0 1 3 Y\r\nENDCONCAT"
            yield _line(block, [*a, "7 0 2 X\n0 1 3 Y"], "96–99", body, rule)
    for suffix, font, limits, page, verbs in styles:
        fg = "FG " if suffix == " FG" else ""
        data = ["37", "81"]
        for word in verbs or styles[0][-1]:
            for args, rule in changes(font + data, *limits, U, U):
                line = f"{word} {fg}" + " ".join(args) + " K7"
                form = word if page in ("144", "146") else word + suffix
                for ext, payload in [("", "K7"), (" <bytes>", "4B37")]:
                    yield _line(form + ext, [*args, payload], page, line, rule)
        for block in ("ML", "MULTILINE"):
            word = (verbs or styles[0][-1])[0]
            base = ["29", word, *font, *data]
            for args, rule in changes(base, U, (), *limits, U, U):
                line = f"{block} {args[0]} {word} {fg}" + " ".join(args[2:]) + "\r\nK7\r\nC3\r\nENDML"
                yield _line(block + suffix, [*args, "K7\nC3", "ENDML"], "124–125," + page, line, rule)


def linear_cases():
    # p.40. Narrow width, height and both origins use 5-digit unit values.
    for verb in _VERBS:
        for code, payload in _LINEAR.items():
            for fields, rule in changes(["3", "22", "39", "17", "29"], U, (), U, U, U):
                body = f"{verb} {code} " + " ".join(fields) + " " + payload
                if verb in ("BARCODE", "VBARCODE"):
                    yield _line(verb + " type " + code, [*fields, payload], "40–42", body, "固定码制 " + rule)
                if code == "39":
                    for ext, data in [("", payload), (" <bytes>", payload.encode().hex())]:
                        yield _line(verb + ext, [code, *fields, data], "40–42", body, "码制之后的" + rule)


def matrix_cases():
    for word in _VERBS:
        loc = ["13", "39"]
        for suffix in ("", " <bytes>"):

            def payload(text, binary=bool(suffix)):
                return text.encode().hex() if binary else text

            # p.44 describes 0 as silent, over 36 as discouraged, not a
            # reliable print size. EC 0 requests the default correction.
            name = word + " AZTEC"
            data = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            for a, rule in changes([*loc, "5", "24", "0", "0", "2", "ID7"], U, U, U, ("0",), (), (), ("26",)):
                wire = (
                    f"{name} {a[0]} {a[1]} XD {a[2]} EC {a[3]} F 0 ME 0 M {a[6]} ID ID7\r\n{data}\r\nENDAZTEC"
                )
                yield _line(name + suffix, [*a, payload(data)], "44–50", wire, rule)
            # pp.52–53. ECC 200 permits 144 square, 0 selects automatic.
            name = word + " DATAMATRIX"
            for a, rule in changes([*loc, "6", "200", "20"], U, U, (*U, ""), (), ("0", "144")):
                x, y, h, ecc, size = a
                scale = " H " + h if h else ""
                body = "!d065!d066" if suffix else "AB"
                escape = " G !" if suffix else ""
                wire = f"{name} {x} {y}{scale} S {ecc} C {size} R {size}{escape}\r\n{body}\r\nENDDATAMATRIX"
                yield _line(
                    name + suffix,
                    [*a, size, "", "21" if suffix else "", payload("AB")],
                    "51–55",
                    wire,
                    rule + "，横纵同值",
                )
            # p.61 explicitly uses zero height for the ignored separator
            # of a type 1 symbol. A composite using separators must not.
            # Type 1 also ignores the segmented-row control per p.59.
            name = word + " RSS"
            for a, rule in changes(
                [*loc, "3", "7", "1", "2", "1"], U, U, U, ("65535",), U, ("65535",), ("12",)
            ):
                primary = "1234567890123"
                extra = "ABC" if a[6] == "12" else ""
                wire = name + " " + " ".join(a) + " " + primary + ("|" + extra if extra else "")
                yield _line(name + suffix, [*a, payload(primary), payload(extra)], "58–61", wire, rule)

        for a, rule in changes(loc, U, U):
            name = word + " MAXICODE"
            data = "ZIPPER 1\nCC 840\nSC 001\nPOST 902109999\nMSG Shelf 1"
            wire = f"{name} {a[0]} {a[1]}\r\n" + data.replace("\n", "\r\n") + "\r\nENDMAXICODE"
            yield _line(name, [*a, data], "69–72", wire, rule)

        name = word + " PDF-417"
        # pp.73–74. Keep rows automatic when varying column count. Level 8
        # needs 512 correction words, use 10 columns and 60 rows for it.
        for a, rule in changes(
            [*loc, "3", "8", "8", "0", "2"], U, U, U, U, ("1", "30"), ("90",), ("0", "8", "")
        ):
            if a[6] == "8":
                a[4:6] = ["10", "60"]
            x, y, xd, yd, columns, rows, ecc = a
            level = " S " + ecc if ecc else ""
            wire = f"{name} {x} {y} XD {xd} YD {yd} C {columns} R {rows}{level} B0\r\n55\r\nENDPDF"
            yield _line(name, [*a, "B0", "3535"], "73–75", wire, rule + "，总码字不超过 928")

        name = word + " QR"
        # pp.78–81. Two equal ASCII digits have XOR 00. In manual mode
        # neither the N marker nor the comma participates in the parity.
        for a, rule in changes(
            [*loc, "2", "5", "Q", "", "1", "1", "00"], U, U, (), (*U, ""), (), (), ("16",)
        ):
            if a[6] == "16":
                a[7] = "16"
            width = " U " + a[3] if a[3] else ""
            seq = "D161600," if a[6] == "16" else ""
            header = f"{name} {a[0]} {a[1]} M 2{width}\r\n{seq}Q"
            for suffix, tail, text in [
                ("", ["55", "A"], "A,55"),
                (" BYTES", ["3535", "A"], "A,55"),
                (" MANUAL", ["N 55"], "M,N55"),
            ]:
                yield _line(name + suffix, [*a, *tail], "78–81", header + text + "\r\nENDQR", rule)


def drawing_cases():
    for page, names in [
        (89, ("BOX", "VBOX")),
        (114, ("IL", "INVERSE-LINE", "REVERSE-LINE", "RL")),
        (118, ("L", "LINE")),
    ]:
        for name in names:
            for a, rule in changes(["8", "33", "101", "123", "3"], U, U, U, U, U):
                yield _line(name, a, page, name + " " + " ".join(a), rule)
    for page, names in [
        (94, ("CG", "VCG", "COMPRESSED-GRAPHICS", "VCOMPRESSED-GRAPHICS")),
        (104, ("EG", "VEG", "EXPANDED-GRAPHICS", "VEXPANDED-GRAPHICS")),
    ]:
        for name in names:
            for a, rule in changes(["1", "1", "25", "27"], SMALL, U, U, U):
                raw = b"\x35" * (int(a[0]) * int(a[1]))
                pixels = raw if page == 94 else raw.hex().encode()
                wire = (name + " " + " ".join(a) + " ").encode() + pixels + CRLF
                yield _case(name, [*a, raw.hex()], page, wire, rule + "，点单位行数乘行字节数")
    image = _pcx()
    for word in ("PCX", "PCX90", "PCX180", "PCX270", "PCXMAG"):
        mag = word == "PCXMAG"
        args = ["25", "37"] + (["3", "2"] if mag else [])
        for a, rule in changes(args, *([U] * len(args))):
            wire = (word + " " + " ".join(a) + " ").encode() + image + CRLF
            yield _case(word, [*a, image.hex()], 136 if mag else 134, wire, rule)


def utility_cases():
    for page, name, fields, ranges, single in [
        # pp.120 and 156 list unsigned magnitude in the table but allow
        # negatives in the text. Negative maxima combine these two rules.
        (120, "MOVE", ["13", "19"], [("-65535", "65535")] * 2, False),
        (156, "TEMP-MOVE", ["13", "19"], [("-65535", "65535")] * 2, False),
        (151, "SETMAG", ["4", "5"], [("0", "16"), ("0", "127")], False),
        (173, "RXY", ["13", "19"], [("-32767", "32767")] * 2, True),
        (181, "XY (Line Print)", ["13", "19"], [("-32767", "32767")] * 2, True),
        (176, "SETLP", ["7", "1", "21"], [(), U, U], True),
        (176, "SETLP <truetype>", ["VERA.TTF", "14", "17", "28"], [(), TTF, TTF, U], True),
        (214, "FEED", ["25"], [("-4000", "4000")], True),
        (231, "REVERSE (Utilities Command)", ["18"], [("0", "4000")], True),
        (261, "DELAYED-ACTIONS", ["TEST.BAT", "15"], [(), U], True),
        (265, "DUMP-IMAGE", ["BITS", "3", "7"], [(), U, U], False),
        (265, "DUMP-IMAGE <first row>", ["BYTES", "8"], [(), U], False),
    ]:
        wire = ("! U1 " if single else "") + name.split()[0]
        for a, rule in changes(fields, *ranges):
            extra = {"reply": "responseWindow"} if page == 265 else {}
            yield _line(name, a, page, wire + " " + " ".join(a), rule, **extra)
    for name in ("BT", "BARCODE-TEXT"):
        for ext, fields in [("", ["7", "2", "8"]), (" <scalable font>", ["VERA.TTF", "11", "16", "8"])]:
            for a, rule in changes(fields, (), *([SMALL] * (len(fields) - 1))):
                yield _line(name + ext, a, 85, name + " " + " ".join(a), rule)
    for form, page in [("CENTER", 92), ("! U1 CENTER", 92), ("LEFT", 117), ("RIGHT", 140)]:
        yield _line(form, [""], page, form, "省略对齐范围")
    for prefix in ("", "! U1 "):
        for page, words, base, limits in [
            (210, ["AUTO-PACE"], ["5"], [U]),
            (154, ["SETSP"], ["6"], [SMALL]),
            (229, ["PRESENT-AT", "PA"], ["34", "5"], [("0", "20000"), ("0", "240")]),
            # The p.232 FeedSkip must convert to 5–50 dots. Zero is
            # independently rejected by the core suite, never a positive.
            (232, ["SETFF"], ["404", "9"], [("0", "20000"), ("5", "50")]),
            (87, ["BI", "BAT-INDICATOR"], ["8", "18", "S", "P"], [U, U]),
            (221, ["ON-OUT-OF-PAPER", "OOP"], ["WAIT", "7"], [(), U]),
        ]:
            for word in words:
                form = prefix + word
                for a, rule in changes(base, *limits):
                    yield _line(form, a, page, form + " " + " ".join(a), rule)
        for word in ("ON-OUT-OF-PAPER", "OOP"):
            form = prefix + word + " RUN"
            yield _line(form, ["JAM.BAT", "65535"], 221, form + " JAM.BAT 65535", "执行文件命令保留参数")
        for word in ("PAPER-JAM", "PJ", "ON-INDEX-MARK-ERROR"):
            form = prefix + word
            yield _line(form + " <sensor>", ["GAP", "65535"], "225–226", form + " GAP 65535", "保留五位数")
            yield _line(
                form + " <sensor alert>",
                ["GAP", "65535", "ALERT", "Top"],
                "225–226",
                form + ' GAP 65535 ALERT "Top"',
                "保留五位数并附警报",
            )
        for word in ("FG", "FONT-GROUP"):
            form = prefix + word
            yield _line(form, ["0", "7 0\n0 1"], 107, form + " 0 7 0 0 1", "字体组下界")
        for word in ("OLB", "ON-LOW-BATTERY"):
            form = prefix + word
            for n in U:
                yield _line(
                    form,
                    ["1", "Power", "1", n],
                    "276–277",
                    form + f' ALARM {n} ALERT "Power"',
                    "时长按八分之一秒",
                )
                if not prefix:
                    yield _line(form + " ALARM", [n], "276–277", form + " ALARM " + n, "警报时长")
                    yield _line(
                        form + " <alert alarm>",
                        ["Power", "ALARM", n],
                        "276–277",
                        form + ' ALERT "Power" ALARM ' + n,
                        "通知后警报",
                    )
        form = prefix + "MCR"
        args = ["65535", "1", "0", "0", "QUERY", "SINGLE", "", "", "TN", "", "", "", "", "SER"]
        yield _line(
            form,
            args,
            "299–301",
            form + " 65535 T1 QUERY SINGLE TN SER",
            "超时上界，QUERY 推迟回执",
            reply=None,
        )


def cases():
    yield from linear_cases()
    yield from text_cases()
    yield from matrix_cases()
    yield from drawing_cases()
    yield from utility_cases()
