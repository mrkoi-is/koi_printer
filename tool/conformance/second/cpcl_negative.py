"""CPCL manual counterexamples for the remaining parameterized forms."""


def reject(form, args, page, rule):
    return dict(form=form, args=list(args), page=str(page), expected=None, rule=rule)


def cases():
    """Zebra CPCL P1073699-001 Rev. A. Never use excess-argument probes."""
    for page, names in [
        (144, ("ST", "VST", "SCALE-TEXT", "VSCALE-TEXT")),
        (146, ("STF", "VSTF", "SCALE-TO-FIT", "VSCALE-TO-FIT")),
    ]:
        for name in names:
            for suffix, value in [("", "A"), (" <bytes>", "41")]:
                form = name + suffix
                yield reject(
                    form,
                    ["ITEM.TTF", "65536", "24", "8", "3", value],
                    page,
                    "横向字号超出 65535 磅" if page == 144 else "适配框宽度超出 65535 个单位",
                )
                yield reject(
                    form, ["ITEM.TTF", "12", "24", "8", "65536", value], page, "纵向坐标超过 65535 个单位"
                )
            yield reject(
                name + " <bytes>",
                ["ITEM.TTF", "12", "24", "8", "3", "410D0A42"],
                f"21,{page}",
                "行终止符会提前结束文字并留下另一行数据",
            )

    for verb in ("ML", "MULTILINE"):
        for suffix, font in [
            ("", ["T", "7", "1"]),
            (" FG", ["TEXT", "1"]),
            (" <TrueType>", ["T", "VERA.TTF", "14", "20"]),
            (" <scaled>", ["ST", "VERA.TTF", "12", "14"]),
            (" <fitted>", ["STF", "VERA.TTF", "120", "46"]),
        ]:
            form = verb + suffix
            yield reject(form, ["65536", *font, "4", "2", "AB", "ENDML"], 124, "行距上限 65535")
            yield reject(form, ["18", *font, "4", "2", "AB", "ENDCONCAT"], 125, "串接结束符不终止多行文本")
            for end in ("ENDML", "ENDMULTILINE"):
                yield reject(
                    form,
                    ["18", *font, "4", "2", f"A\n{end}\nB", end],
                    "124–125",
                    f"正文中单独一行 {end} 会提前结束多行块",
                )

    for verb in ("CONCAT", "VCONCAT"):
        yield reject(verb, ["1", "2", "7 0 1 A\nENDCONCAT\n7 0 1 B"], 96, "正文混入串接结束命令")
        yield reject(
            verb, ["1", "2", "7 0 1 " + "A" * 2024 + "\n7 0 1 B"], 96, "两段正文合计 2025 字节，超过 2024"
        )
    for verb in ("BT", "BARCODE-TEXT"):
        yield reject(verb, ["7", "1000", "4"], 85, "预缩放字号超过三位数 999")
        yield reject(verb, ["7", "0", "1000"], 85, "文字偏移超过 999")
        yield reject(
            verb + " <scalable font>", ["A.TTF", "14", "1000", "3"], 85, "可缩放字体纵向点数超过 999"
        )
    yield reject("COUNT", ["-" + "1" * 21], 101, "去掉符号后仍多于 20 位")
    yield reject("COUNT", ["+1.2"], 101, "增量只允许符号及十进制整数")
    for verb in ("FONT-GROUP", "FG"):
        yield reject(verb, ["10", "7 0"], 107, "组编号只能为 0–9")
        yield reject(verb, ["0", "\n".join(["7 0"] * 11)], 107, "组内不能超过十对字体和字号")

    for page, names in [
        (89, ("BOX", "VBOX")),
        (118, ("LINE", "L")),
        (114, ("IL", "INVERSE-LINE", "RL", "REVERSE-LINE")),
    ]:
        for name in names:
            yield reject(name, ["1", "2", "65536", "50", "3"], page, "终点横坐标超过 65535")
            yield reject(name, ["1", "2", "62", "50", "65536"], page, "线宽超过 65535")
    for name in ("PCX", "PCX90", "PCX180", "PCX270", "PCXMAG"):
        args = ["1", "2"] + (["2", "3"] if name == "PCXMAG" else [])
        # A 16-pixel one-plane PCX row needs 2 bytes. C2 must be followed
        # by a value byte. Also try a header explicitly declaring two planes.
        for planes, payload, desc in [
            (1, "C2", "RLE 重复标记后缺少字节值"),
            (2, "C4AA", "文件声明两个位平面，CPCL 只允许单平面"),
        ]:
            header = bytearray(128)
            header[:4] = bytes([10, 5, 1, 1])
            header[8], header[65], header[66] = 15, planes, 2
            header[19:22] = b"\xff\xff\xff"
            yield reject(name, [*args, header.hex() + payload], "134,136", desc)
    yield reject("<ESC>g", ["AA" * 65536], "185–186", "65536 字节的行长度不能装入两个字节的宽度字段")
    for verb in ("BI", "BAT-INDICATOR"):
        yield reject(verb, ["1", "2", "XL", "P"], 87, "电池图标大小不含 XL")
        yield reject(verb, ["1", "2", "S", "V"], 87, "标注只支持 P、DBG 或省略")

    for page, name, values, desc in [
        (110, "IMAGE", ["AND"], "图层合并方式只有 OR 或 XOR"),
        (120, "MOVE", ["65536", "0"], "右移距离超出 65535"),
        (156, "TEMP-MOVE", ["0", "65536"], "临时上移距离超出 65535"),
        (138, "PERSIST", ["YES"], "缓冲区保留开关只接受 ON 或 OFF"),
        (154, "SETSP", ["1000"], "间距超出预缩放和缩放字体的范围"),
        (205, "COUNTRY", ["LOCAL.DAT"], "自定义映射名不应带 DAT 扩展名"),
        (205, "CHAR-SET", ["LOCAL.DAT"], "自定义映射名不应带 DAT 扩展名"),
        ("25,164", "LINE PRINT TEXT", ["A\nB"], "单行文字内出现独立换行控制"),
        (272, "LT", ["LF-CR"], "没有先 LF 后 CR 的终止符模式"),
        (210, "AUTO-PACE", ["65536"], "延时超过 65535 个单位"),
        ("20,289", "X", ["1mm"], "坐标参数不支持拼接单位名称"),
        ("20,289", "Y", ["up"], "坐标须为数字"),
        ("20,289", "XY", ["-1", "+"], "取消省略横坐标时纵坐标仍须给出数字"),
        (265, "DUMP-IMAGE", ["BITS", "12", "65536"], "起始行超出 65535"),
        (265, "DUMP-IMAGE <first row>", ["HEX", "4"], "只允许 BITS 或 BYTES"),
    ]:
        yield reject(name, values, page, desc)
    for verb in ("ON-LOW-BATTERY", "OLB"):
        yield reject(verb, ["1", "A" * 101, "1", "12"], 276, "低电量告警正文超过 100 字符")
        yield reject(verb + " ALERT", ["A" * 101], 276, "单独告警正文超过 100 字符")
        yield reject(verb + " ALARM", ["65536"], 277, "单独蜂鸣超出 65535 个时间单位")
        yield reject(
            verb + " <alert alarm>", ["Low", "ALARM", "65536"], "276–277", "告警后蜂鸣持续时间超出 65535"
        )
    for verb in ("GETVAR", "getvar", "SETVAR", "setvar", "DO", "do"):
        reads = verb.lower() == "getvar"
        tail = [] if reads else ["1"]
        yield reject(
            verb + " <session>",
            ["comm.\x00baud", *tail],
            "21,269" if reads else "21,284",
            "变量名含 NUL，无法作为完整设置名发送",
        )

    for name in ("B", "VB", "BARCODE", "VBARCODE"):
        for suffix, primary in [("", "123456789012"), (" <bytes>", "313233343536373839303132")]:
            form = name + " RSS" + suffix
            yield reject(
                form,
                ["3", "4", "2", "0", "0", "0", "1", primary, ""],
                60,
                "GS1 DataBar 类型 1 规定 13 位数字，此处只有 12 位",
            )
            yield reject(form, ["3", "4", "2", "0", "0", "0", "13", primary, ""], 59, "RSS 类型只允许 1–12")
            yield reject(
                form,
                ["3", "4", "2", "0", "0", "0", "10", primary, ""],
                60,
                "类型 10 是 EAN-8，需要 7 位数字，不能用 12 位 UPC-A",
            )
        yield reject(
            name + " DATAMATRIX <bytes>",
            ["1", "1", "4", "200", "14", "16", "", "", "41"],
            52,
            "仅支持方形矩阵，行列均显式给出却不同",
        )
        yield reject(
            name + " DATAMATRIX <bytes>",
            ["1", "1", "4", "80", "", "", "6", "", "410D0A"],
            "53–54",
            "旧式 ECC 不支持通过 ECC 200 的十进制转义保留 CR、LF",
        )
        yield reject(
            name + " DATAMATRIX <bytes>",
            ["1", "1", "4", "200", "10", "10", "", "", "FEFF"],
            52,
            "ECC 200 的 10×10 矩阵不足以编码两个高位二进制字节",
        )
        yield reject(
            name + " DATAMATRIX <bytes>",
            ["1", "1", "4", "200", "28", "28", "", "", "31"],
            52,
            "28×28 不在 ECC 200 允许尺寸表内",
        )
        yield reject(name + " MAXICODE", ["1", "2", "CC 65536\nMSG A"], 70, "国家代码超出 65535")
        yield reject(name + " MAXICODE", ["1", "2", "RS AB\nMSG A"], 70, "记录分隔符必须是一个 ASCII 字节")
        yield reject(
            name + " QR BYTES",
            ["1", "2", "2", "4", "L", "", "3", "2", "33", "33", "A"],
            79,
            "追加编号 3 超过总数 2",
        )
        yield reject(
            name + " QR BYTES",
            ["1", "2", "2", "4", "L", "", "1", "17", "33", "33", "A"],
            79,
            "结构化追加最多允许 16 张",
        )
        yield reject(
            name + " QR BYTES",
            ["1", "2", "2", "4", "L", "", "1", "1", "00", "81", "A"],
            81,
            "自动模式将 81 当作 Shift-JIS 首字节，但缺少尾字节",
        )

    for verb in ("OOP", "ON-OUT-OF-PAPER"):
        yield reject(verb, ["WAIT", "65536"], "221–222", "缺纸重试次数超过 65535")
        yield reject(verb + " PURGE-LP", ["WAIT"], "221–222", "清除行打印缓存开关只接受 ON 或 OFF")
        yield reject(verb + " RUN", ["ERR.BAT", "65536"], 221, "保留参数仍须在 0–65535 范围内")
        for drive in ("R", "Z"):
            yield reject(verb + " RUN", [f"{drive}:ERR.BAT", "0"], 222, "缺纸时执行的文件只能位于 E 盘")
    for verb in ("PJ", "PAPER-JAM", "ON-INDEX-MARK-ERROR"):
        yield reject(verb, ["BAR"], "225–226", "BAR 传感器需要附带保留参数")
        yield reject(verb + " <sensor>", ["INDEX", "0"], "225–226", "INDEX 不使用传感器专有保留参数")
        yield reject(verb + " <alert>", ["INDEX", "ALERT", "X" * 101], "225–226", "卡纸返回消息超过 100 字符")
        yield reject(
            verb + " <sensor alert>",
            ["BAR", "0", "ALERT", "X" * 101],
            "225–226",
            "带传感器的卡纸返回消息超过 100 字符",
        )
    for bits, delimiter, reason in [
        (["0", "0", "0"], "!?", "至少启用一个磁道"),
        (["1", "0", "0"], "?", "自定义磁道分隔符必须恰好两个字符"),
        (["0", "1", "0"], "X ", "双字符分隔符不能包含空格"),
    ]:
        yield reject(
            "MCR", ["12", *bits, "", "SINGLE", "", "", "TN", delimiter, "", "", "", ""], "299–300", reason
        )
    yield reject("SET", ["A" * 4090, "BC"], 279, "查找、替换和五字节开销合计 4097，超过整个宏区")
    yield reject("SET <bytes>", ["4142", "43" * 4090], 279, "原始数据加五字节开销超过 4096 字节")
    yield reject("SET <bytes>", ["4142", "430044"], "21,279", "替换值含 NUL，在设备端可能静默丢失")
