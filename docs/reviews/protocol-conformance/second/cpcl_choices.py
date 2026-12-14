"""P1073699-001 Rev A, alternative settings and bar code options."""

from tool.conformance.second.cpcl import _line, _LINEAR, _VERBS


def cases():
    # Table pp.40–42 requires a valid ratio even for symbologies that
    # ignore its value. Use distinct geometry from the initial sample.
    for verb in _VERBS:
        for n in (0, 1, 2, 3, 4, *range(20, 31)):
            for code, data in _LINEAR.items():
                args = ["3", str(n), "34", "14", "16"]
                line = f"{verb} {code} 3 {n} 34 14 16 {data}"
                if verb in ("BARCODE", "VBARCODE"):
                    yield _line(
                        verb + " type " + code, [*args, data], "40–42", line, f"{code} 必填比例代码 {n}"
                    )
                if code == "39":
                    for suffix, text in [("", data), (" <bytes>", data.encode().hex())]:
                        yield _line(
                            verb + suffix,
                            [code, *args, text],
                            "40–42",
                            line,
                            f"Code 39 文本或字节，比例代码 {n}",
                        )
        for mode in ("", "1", "2"):
            model = " M " + mode if mode else ""
            head = f"{verb} QR 21 34{model} U 3\r\n"
            for mask in ["", *map(str, range(10))]:
                args = ["21", "34", mode, "3", "M", mask, "1", "1", "00"]
                for mark in ("", "A"):
                    for name, data in [(" QR", "QR7"), (" QR BYTES", "515237")]:
                        yield _line(
                            verb + name,
                            [*args, data, mark],
                            "78–82",
                            head + f"M{mask}{mark},QR7\r\nENDQR",
                            "模式和掩码可省略，8 禁用，9 等同 8，A 显式自动",
                        )
                yield _line(
                    verb + " QR MANUAL",
                    [*args, "N 123"],
                    "78–82",
                    head + f"M{mask}M,N123\r\nENDQR",
                    "手工数字模式，保留掩码与机型",
                )
        yield _line(
            verb + " PDF-417",
            ["8", "9", "2", "6", "4", "8", "2", "B0", "313233"],
            "73–75",
            f"{verb} PDF-417 8 9 XD 2 YD 6 C 4 R 8 S 2 B0\r\n123\r\nENDPDF",
            "显式使用 B0 自动压缩",
        )
        for ecc in ("0", "50", "80", "100", "140"):
            for fmt in ("1", "2", "3", "4", "5", "6"):
                body = "AB" if fmt == "2" else "12"
                for suffix, data in [("", body), (" <bytes>", body.encode().hex())]:
                    yield _line(
                        verb + " DATAMATRIX" + suffix,
                        ["21", "34", "3", ecc, "", "", fmt, "", data],
                        "51–55",
                        f"{verb} DATAMATRIX 21 34 H 3 S {ecc} F {fmt}\r\n{body}\r\nENDDATAMATRIX",
                        f"旧版 ECC {ecc} 及编码方式 {fmt}，按格式使用数字或大写字母",
                    )
    for prefix in ("", "! U1 "):
        for verb in ("BAT-INDICATOR", "BI"):
            form = prefix + verb
            for size, extra in [("", ""), ("M", "DBG"), ("L", "P")]:
                body = form + " 10 15" + (f" {size} {extra}" if size else "")
                yield _line(
                    form, ["10", "15", size, extra], 87, body, "缺省图标、中或大尺寸与调试、百分比显示"
                )
        for verb in ("OOP", "ON-OUT-OF-PAPER"):
            form = prefix + verb
            yield _line(form, ["PURGE", "1"], "221–222", form + " PURGE 1", "缺纸清空，缺省重试一次")
            yield _line(form + " PURGE-LP", ["OFF"], "221–222", form + " PURGE-LP OFF", "缺纸保留行缓存")
        for verb in ("ON-INDEX-MARK-ERROR", "PAPER-JAM", "PJ"):
            form = prefix + verb
            for mode in ("NONE", "PRESENTATION", "BAR"):
                sensor = mode == "BAR"
                args = [mode, "0"] if sensor else [mode]
                for flag in (False, True):
                    suffix = (
                        (" <sensor alert>" if flag else " <sensor>")
                        if sensor
                        else (" <alert>" if flag else "")
                    )
                    text = ' ALERT "Jam"' if flag else ""
                    yield _line(
                        form + suffix,
                        args + (["ALERT", "Jam"] if flag else []),
                        "225–226",
                        form + " " + " ".join(args) + text,
                        "检测模式决定是否需要保留参数",
                    )
        for page, verb, option in [(110, "IMAGE", "XOR"), (236, "TURN", "180"), (275, "ON-FEED", "FEED")]:
            if not prefix and page in (110, 236):
                continue
            yield _line(
                prefix + verb, [option], page, prefix + verb + " " + option, "标签或工具会话的替代选项"
            )
    yield _line("! U1 ON-FEED", ["REPRINT"], 275, "! U1 ON-FEED REPRINT", "单项工具会话重新打印")
    for n in (115200, 57600, 38400, 4800, 2400, 1200):
        yield _line("BAUD", [str(n)], 256, f"BAUD {n}", "串口速率表，受机型限制")
    for mode in ("PRINT", "OFF"):
        yield _line("CAPTURE", [mode], "22,258", "! U1 CAPTURE " + mode, "单项工具会话，打印或关闭记录")
    yield _line(
        "DUMP-IMAGE",
        ["BITS", "8", "2"],
        265,
        "DUMP-IMAGE BITS 8 2",
        "位输出指定起始行",
        reply="responseWindow",
    )
    yield _line(
        "DUMP-IMAGE <first row>",
        ["BYTES", "5"],
        265,
        "DUMP-IMAGE BYTES 5",
        "字节输出省略起始行",
        reply="responseWindow",
    )

    yield from _remaining_choices()


def _remaining_choices():
    for page, form, command, value, rule in [
        (110, "IMAGE", "IMAGE", "OR", "切回叠加黑点的缺省方式"),
        (138, "PERSIST", "PERSIST", "OFF", "关闭标签缓冲保留"),
        (138, "! U1 PERSIST", "! U1 PERSIST", "ON", "单项工具会话开启标签缓冲保留"),
        (168, "LP-LF-EQUALS-CRLF", "! U1 LP-LF-EQUALS-CRLF", "OFF", "LF 保持单独换行语义"),
        (170, "LP-ORIENT", "! U1 LP-ORIENT", "0", "恢复正常行打印方向"),
        (236, "TURN", "TURN", "0", "标签顶边先出"),
        (275, "ON-FEED", "ON-FEED", "IGNORE", "忽略进纸键"),
    ]:
        yield _line(form, [value], page, f"{command} {value}", rule)

    for prefix in ("", "! U1 "):
        for verb in ("OLB", "ON-LOW-BATTERY"):
            form = prefix + verb
            yield _line(form, ["0", "", "1", "8"], "276–277", form + " ALARM 8", "只指定一秒警报，无文字选项")
            yield _line(
                form,
                ["1", "Battery", "0", "0"],
                "276–277",
                form + ' ALERT "Battery"',
                "只指定文字通知，不附警报选项",
            )
        # p. 299 prints the three interface selectors. QUERY suppresses the
        # immediate read response, so no interface-specific data is simulated.
        for port in ("SER", "SRF"):
            args = ["80", "1", "0", "0", "QUERY", "SINGLE", "", "", "TN", "", "", "", "", port]
            yield _line(
                prefix + "MCR",
                args,
                "299–301",
                prefix + "MCR 80 T1 QUERY SINGLE TN " + port,
                f"单独第一磁道，QUERY 延迟回执，末尾选择 {port}",
                reply=None,
            )

    # MULTILINE accepts a text command minus its final payload. The aliases
    # are listed on p. 124, and p. 125 permits either terminator for either verb.
    oriented = ("T90", "T180", "T270", "TEXT90", "TEXT180", "TEXT270", "VT", "VTEXT")
    for block in ("ML", "MULTILINE"):
        for suffix, choices, args, font in [
            ("", oriented, ["7", "0"], "7 0"),
            (" FG", oriented, ["1"], "FG 1"),
            (" <TrueType>", oriented, ["VERA.TTF", "14", "24"], "VERA.TTF 14 24"),
            (" <scaled>", ("VSCALE-TEXT", "VST"), ["VERA.TTF", "10", "10"], "VERA.TTF 10 10"),
            (" <fitted>", ("VSCALE-TO-FIT", "VSTF"), ["VERA.TTF", "90", "24"], "VERA.TTF 90 24"),
        ]:
            for verb in choices:
                for end in ("ENDML", "ENDMULTILINE"):
                    fields = ["30", verb, *args, "140", "180", "AA\nBB", end]
                    wire = f"{block} 30 {verb} {font} 140 180\r\nAA\r\nBB\r\n{end}"
                    yield _line(
                        block + suffix,
                        fields,
                        "124–125,144–146,158–159",
                        wire,
                        f"多行嵌套 {verb}，两条独立数据，以 {end} 结束",
                    )

    for verb in _VERBS:
        for suffix, data in [("", "12"), (" <bytes>", "3132")]:
            # p. 44 prints ENDQR, but the dedicated termination section and
            # the worked examples on pp. 47–50 specify ENDAZTEC.
            yield _line(
                verb + " AZTEC" + suffix,
                ["16", "20", "4", "25", "1", "0", "0", "", data],
                "44–50",
                f"{verb} AZTEC 16 20 XD 4 EC 25 F 1 ME 0\r\n12\r\nENDAZTEC",
                "启用转义识别，未带转义符的两位数字原样发送",
            )
            yield _line(
                verb + " DATAMATRIX" + suffix,
                ["16", "20", "4", "", "", "", "1", "", data],
                "51–53",
                f"{verb} DATAMATRIX 16 20 H 4 F 1\r\n12\r\nENDDATAMATRIX",
                "省略 ECC 表示缺省 0，显式 F 1 数字编码",
            )
        for ecc in ("L", "Q"):
            head = f"{verb} QR 10 20 M 2 U 5\r\n{ecc}"
            args = ["10", "20", "2", "5", ecc, "", "1", "1", "00"]
            for suffix, value in [(" QR", "234"), (" QR BYTES", "323334")]:
                yield _line(
                    verb + suffix,
                    [*args, value, "A"],
                    "78–82",
                    head + "A,234\r\nENDQR",
                    f"纠错 {ecc}，自动输入，省略掩码",
                )
            yield _line(
                verb + " QR MANUAL",
                [*args, "N 234"],
                "78–82",
                head + "M,N234\r\nENDQR",
                f"纠错 {ecc}，手工数字模式，省略掩码",
            )
