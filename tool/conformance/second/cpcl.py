"""Independent CPCL expectations, Zebra P1073699-001 Rev. A, printed pages.

Fixtures use the guide's syntax and explicit input data, including binary bodies.
No catalog, product encoder, default values or prior observations are consulted.
A form names the API surface, not the wire grammar (notably FG, SET and ! U1).
"""

import binascii
import struct

CRLF = b"\r\n"


def _case(form, args, page, expected, rule, **options):
    return dict(form=form, args=list(args), page=str(page), expected=expected, rule=rule, **options)


def _line(form, args, page, body, rule, **options):
    return _case(form, args, page, body.encode("ascii") + CRLF, rule, **options)


def _bad(form, args, page, rule, **options):
    return _case(form, args, page, None, rule, **options)


def _text():
    # Page 158. FG occurs after the orientation verb and replaces both
    # font name and size. A TrueType file takes two independent dot sizes.
    variants = [
        ("", ["7", "1"], "7 1", "预缩放字体号、字号"),
        (" <TrueType>", ["VERA.TTF", "23", "31"], "VERA.TTF 23 31", "TTF 横纵点数"),
        (" FG", ["2"], "FG 2", "已定义字体组编号"),
    ]
    for verb in ("TEXT", "T", "VTEXT", "VT", "TEXT90", "T90", "TEXT180", "T180", "TEXT270", "T270"):
        for suffix, fields, font, kind in variants:
            form = verb + suffix
            head = f"{verb} {font} 29 56 "
            args = fields + ["29", "56"]
            yield _line(
                form, args + ["Koi 7"], 158, head + "Koi 7", f"{kind}后接水平和垂直坐标，保留数据中的空格"
            )
            yield _case(
                form + " <bytes>",
                args + ["41 20 83 61"],
                "158–159",
                head.encode() + b"A \x83a\r\n",
                f"{kind}后保留当前代码页原始字节，不转写为十六进制文本",
            )

    scaled = ["VERA.TTF", "12", "18"]
    fitted = ["VERA.TTF", "124", "72"]
    for page, verbs, fields, head, kind in [
        (144, ("SCALE-TEXT", "ST", "VSCALE-TEXT", "VST"), scaled, "VERA.TTF 12 18", "缩放字号以磅指定"),
        (
            146,
            ("SCALE-TO-FIT", "STF", "VSCALE-TO-FIT", "VSTF"),
            fitted,
            "VERA.TTF 124 72",
            "适配矩形宽度与高度",
        ),
    ]:
        for verb in verbs:
            args = fields + ["26", "71"]
            prefix = f"{verb} {head} 26 71 "
            yield _line(verb, args + ["AB"], page, prefix + "AB", kind + "，正文按 ASCII 发送")
            yield _case(
                verb + " <bytes>",
                args + ["C1 42"],
                page,
                prefix.encode() + b"\xc1B\r\n",
                kind + "，原始高位字节保持不变",
            )

    for verb in ("ML", "MULTILINE"):
        for suffix, choices, fields, desc in [
            ("", ("T", "TEXT"), ["7", "0"], "7 0"),
            (" <TrueType>", ("T", "TEXT"), ["VERA.TTF", "14", "24"], "VERA.TTF 14 24"),
            (" FG", ("T", "TEXT"), ["1"], "FG 1"),
            (" <scaled>", ("ST", "SCALE-TEXT"), scaled, "VERA.TTF 12 18"),
            (" <fitted>", ("STF", "SCALE-TO-FIT"), fitted, "VERA.TTF 124 72"),
        ]:
            for command in choices:
                for endl in ("ENDML", "ENDMULTILINE"):
                    for split in (False, True):
                        continuation = "\r\n" if split else " "
                        option = ("NEWLINE + " if split else "") + endl
                        args = ["35", command, *fields, "32", "16", "AB\nCD", option]
                        body = f"{verb} 35{continuation}{command} {desc} 32 16\r\nAB\r\nCD\r\n{endl}"
                        yield _line(
                            verb + suffix,
                            args,
                            "124–126",
                            body,
                            f"{command} 采用{'换行' if split else '空格'}分隔，两行独立数据后以 {endl} 结束",
                        )
    for verb in ("CONCAT", "VCONCAT"):
        yield _line(
            verb,
            ["17", "24", "7 0 2 A\n0 1 3 B"],
            "96–99",
            f"{verb} 17 24\r\n7 0 2 A\r\n0 1 3 B\r\nENDCONCAT",
            "两段使用不同字体和偏移，独立行终止串接",
        )
    for verb in ("BT", "BARCODE-TEXT"):
        yield _line(verb, ["7", "1", "3"], 85, f"{verb} 7 1 3", "条码说明文字使用预缩放字体、字号、偏移量")
        yield _line(
            verb + " <scalable font>",
            ["VERA.TTF", "12", "14", "3"],
            85,
            f"{verb} VERA.TTF 12 14 3",
            "TTF 两个点数与偏移量分开",
        )
    yield _line("COUNT", ["-12"], 101, "COUNT -12", "递减计数保留负号")


def _pcx():
    # p. 134. One 16-pixel monochrome row, two uncompressed bytes per
    # plane. Encode a run of two black/white checkerboard bytes using PCX RLE.
    header = bytearray(128)
    header[:4] = bytes([10, 5, 1, 1])
    struct.pack_into("<HHHHHH", header, 4, 0, 0, 15, 0, 200, 200)
    header[19:22] = b"\xff\xff\xff"
    header[65] = 1
    struct.pack_into("<HH", header, 66, 2, 1)
    return bytes(header) + b"\xc2\x55"


def _drawing():
    for page, verbs in [
        (89, ("BOX", "VBOX")),
        (114, ("INVERSE-LINE", "IL", "REVERSE-LINE", "RL")),
        (118, ("LINE", "L")),
    ]:
        for verb in verbs:
            yield _line(
                verb,
                ["12", "34", "105", "118", "2"],
                page,
                f"{verb} 12 34 105 118 2",
                "两个端点在前，最后一项为线宽",
            )
    for page, verbs, body in [
        (94, ("COMPRESSED-GRAPHICS", "CG", "VCOMPRESSED-GRAPHICS", "VCG"), b"\x12\x00\x92\x34"),
        (104, ("EXPANDED-GRAPHICS", "EG", "VEXPANDED-GRAPHICS", "VEG"), b"12009234"),
    ]:
        for verb in verbs:
            yield _case(
                verb,
                ["2", "2", "17", "38", "12 00 92 34"],
                page,
                f"{verb} 2 2 17 38 ".encode() + body + CRLF,
                "两字节宽、两行，图像以" + ("二进制" if page == 94 else "十六进制 ASCII") + "表示",
            )
    image = _pcx()
    for verb in ("PCX", "PCX90", "PCX180", "PCX270", "PCXMAG"):
        mag = verb == "PCXMAG"
        args = ["11", "12"] + (["2", "3"] if mag else []) + [image.hex()]
        head = "PCXMAG 11 12 2 3 " if mag else f"{verb} 11 12 "
        yield _case(
            verb,
            args,
            136 if mag else 134,
            head.encode() + image + CRLF,
            "位置和倍率后发送整份 PCX 文件" if mag else "位置后发送整份 PCX 文件，末尾 CR/LF",
        )
    yield _case(
        "<ESC>g",
        ["55 AA 00"],
        "185–186",
        b"\x1bg\x00\x03\x55\xaa\x00",
        "单行位图长度为双字节大端，后续打印换行另发",
    )
    for page, verbs, fields, rule in [
        (92, ["CENTER"], "350", "文字围绕指定范围居中"),
        (110, ["IMAGE"], "XOR", "混合方式选择异或"),
        (117, ["LEFT"], "240", "指定左对齐范围"),
        (120, ["MOVE"], "20 40", "持续偏移量，向右在前、向上在后"),
        (127, ["PAGE-WIDTH", "PW"], "480", "标签宽度使用当前单位"),
        (130, ["PATTERN"], "3", "选择填充图案编号"),
        (138, ["PERSIST"], "ON", "保留标签缓冲区"),
        (140, ["RIGHT"], "360", "指定右对齐范围"),
        (142, ["ROTATE", "R"], "45", "逆时针旋转角度"),
        (148, ["SETBOLD"], "2", "加粗次数"),
        (151, ["SETMAG"], "2 3", "横纵倍率分开"),
        (154, ["SETSP"], "7", "字符额外间距"),
        (156, ["TEMP-MOVE"], "5 11", "临时右移与上移"),
        (205, ["COUNTRY", "CHAR-SET"], "KOREA", "代码页映射名称"),
    ]:
        for verb in verbs:
            yield _line(verb, fields.split(), page, f"{verb} {fields}", rule)


def _sessions():
    for verb in ("! DEFINE-FORMAT", "! DF", "! USE-FORMAT", "! UF"):
        yield _line(
            verb, ["ITEM.FMT"], 23, verb + " ITEM.FMT", "文件名与会话关键字同行，文件内容或替换字段另发"
        )
    for verb in ("! UF", "! USE-FORMAT"):
        yield _line(
            verb + " <fields>",
            ["ITEM.FMT", "A\n\nB"],
            "309–310",
            verb + " ITEM.FMT\r\nA\r\n\r\nB",
            "存储格式的三个替换字段保留中间空行",
        )
    yield _line(
        "!",
        ["0", "200", "200", "330", "2"],
        38,
        "! 0 200 200 330 2",
        "标签会话以横向偏移、两个分辨率、长度、份数开启",
    )
    yield _line("LINE PRINT TEXT", ["Line 51"], 25, "Line 51", "行打印模式纯文字直接以 CR/LF 结束")
    for verb in ("LT", "! U1 LT"):
        for mode, label in [("lf", "LF"), ("crLf", "CR-LF"), ("cr", "CR"), ("crXLf", "CR-X-LF")]:
            yield _line(
                verb,
                [label],
                272,
                f"{verb} {label}",
                f"使用旧终止符发送 LT，后续切换到 {label}",
                after={"lineMode": mode},
                reply=None,
            )
    yield _case(
        "<ESC>}W1",
        ["35"],
        293,
        b"\x1b}W1#",
        "一个原始字节设置会话键，不附加换行",
        after={"startKey": 35},
        reply=None,
    )

    for page, form, body, description in [
        (166, "LMARGIN", "20", "行打印左边距"),
        (168, "LP-LF-EQUALS-CRLF", "ON", "换行同时回车"),
        (170, "LP-ORIENT", "270", "行打印旋转"),
        (175, "SETLF", "12", "每个 LF 移动的点数"),
        (176, "SETLP", "7 0 22", "预缩放字体与行高"),
        (176, "SETLP <truetype>", "VERA.TTF 16 24 26", "TTF 横纵字号与行高"),
        (179, "SETLP-BUFFER", "2400", "行打印缓冲区高度"),
        (180, "SETLP-TIMEOUT", "24", "行打印超时，八分之一秒单位"),
        (214, "FEED", "50", "工具会话立即走纸"),
        (231, "REVERSE (Utilities Command)", "50", "工具会话立即反向走纸"),
        (258, "CAPTURE", "RUN", "开始记录输入"),
        (261, "DELAYED-ACTIONS", "BEEPER.BAT 16", "延迟执行存储文件"),
        (281, "SET-DATE", "02-29-2024", "闰年日历日期"),
        (282, "SET-TIME", "23:59:59", "24 小时制最后一秒"),
        (283, "SET-VERSION", "6816", "版本字符串"),
        (286, "TIMEOUT", "14400", "不活动超时"),
        (318, "DELETE", "ITEM.FMT", "删除文件全名"),
        (318, "DEL", "ITEM.FMT", "删除文件别名"),
        (325, "TYPE", "ITEM.FMT", "读取文件内容"),
    ]:
        verb = form.split()[0]
        yield _line(form, body.split(), page, f"! U1 {verb} {body}", "单指令工具会话，" + description)

    for page, verb, body, rule in [
        (210, "AUTO-PACE", "5", "自动节奏等待时间"),
        (213, "CONTRAST", "2", "浓度等级"),
        (219, "MULTI", "3", "每行打印数量"),
        (227, "POSTFEED", "15", "打印后走纸"),
        (228, "PREFEED", "19", "打印前走纸"),
        (229, "PRESENT-AT", "24 2", "出纸量与延迟"),
        (229, "PA", "24 2", "出纸量与延迟短别名"),
        (230, "REVERSE", "15", "标签会话下张标签前反向走纸"),
        (232, "SETFF", "1050 10", "最大走纸与额外距离"),
        (233, "SET-TOF", "50", "页首偏移量"),
        (234, "SPEED", "5", "打印速度等级"),
        (235, "TONE", "50", "打印浓度调节"),
        (236, "TURN", "180", "标签倒置"),
        (256, "BAUD", "19200", "多指令工具会话中的串口速率"),
        (257, "BEEP", "8", "蜂鸣持续时间"),
        (275, "ON-FEED", "REPRINT", "进纸键打印最近标签"),
        (287, "WAIT", "16", "标签打印等待时长"),
    ]:
        yield _line(verb, body.split(), page, f"{verb} {body}", "会话正文，" + rule)

    for command, position in [("X", "25"), ("Y", "37"), ("XY", "25 37")]:
        args = position.split()
        yield _line(command, args, 289, f"{command} {position}", "后续标签指令可省略相应坐标")
        yield _line(
            command + " (Line Print)", args, 181, f"! U1 {command} {position}", "行打印绝对坐标使用工具会话"
        )
        yield _line("R" + command, args, 173, f"! U1 R{command} {position}", "行打印相对移动使用工具会话")
    for name in ["DISPLAY T", "DISPLAY TEXT"]:
        yield _line(name, ["Shelf 3"], 262, f"! U1 {name} Shelf 3", "显示屏整行消息保留内部空格")
    yield _line(
        "DUMP-IMAGE", ["BYTES", "9", "4"], 265, "DUMP-IMAGE BYTES 9 4", "按字节输出，起始行在行数之后"
    )
    yield _line("DUMP-IMAGE <first row>", ["BITS", "2"], 265, "DUMP-IMAGE BITS 2", "省略起始行的位输出")

    for verb in ("ON-LOW-BATTERY", "OLB"):
        yield _line(verb + " ALARM", ["18"], 276, f"{verb} ALARM 18", "只启用低电量提示音")
        yield _line(
            verb + " ALERT", ["Low battery"], 276, f'{verb} ALERT "Low battery"', "只启用低电量主机通知"
        )
        yield _line(
            verb + " <alert alarm>",
            ["Low battery", "ALARM", "18"],
            276,
            f'{verb} ALERT "Low battery" ALARM 18',
            "先通知主机再指定铃声时长",
        )
    for word in ("GETVAR", "getvar", "SETVAR", "setvar", "DO", "do"):
        for session in (True, False):
            form = word + (" <session>" if session else "")
            prefix = ("" if session else "! U1 ") + word
            if word.upper() == "GETVAR":
                yield _line(
                    form,
                    ["comm.baud"],
                    "269–270",
                    f'{prefix} "comm.baud"',
                    "读取名称带引号，保留动词大小写",
                    reply="sgd/comm.baud",
                )
            elif word.upper() == "SETVAR":
                yield _line(
                    form,
                    ["comm.baud", "115200"],
                    "284–285",
                    f'{prefix} "comm.baud" "115200"',
                    "设置独立的带引号参数值",
                )
            else:
                yield _line(
                    form,
                    ["device.reset", ""],
                    "284–285",
                    f'{prefix} "device.reset" ""',
                    "执行空字符串参数保留双引号",
                )


def _files():
    for suffix, args, fields in [
        ("crc16", [], "CRC16"),
        ("rename", ["RENAME", "NEXT.DAT"], "RENAME NEXT.DAT"),
        ("crc16 rename", ["CRC16", "RENAME", "NEXT.DAT"], "CRC16 RENAME NEXT.DAT"),
        ("rename crc16", ["RENAME", "NEXT.DAT"], "RENAME NEXT.DAT CRC16"),
    ]:
        yield _line(
            f"FILE <{suffix}>",
            ["ITEM.DAT", *args],
            "322–323",
            f"! U1 FILE ITEM.DAT {fields}",
            f"文件操作次序 {suffix}",
            reply="cpclFileCrc16" if "crc16" in suffix else None,
        )
    # pp. 312–315: custom XMODEM-like CRC without two augmentation bytes.
    # A standard-library augmented CRC of all but the last two bytes, XOR
    # those bytes as a big-endian word, gives the non-augmented remainder.
    for keyword in ("! CISDF", "! CISDFCRC16", "! CISDFRCRC16"):
        for crc in [None] if keyword == "! CISDF" else ["0", "1"]:
            for mode, definition in [("0", "禁用"), ("1", "第 314 页示例补码"), ("2", "第 315 页公式正和")]:
                for data in (b"\x80\x00\x0d\x0a\xff", b"\x82", b"\xff" * 258):
                    args = ["ITEM.DAT"]
                    lines = [keyword]
                    if crc is not None:
                        args.append(crc)
                        remainder = binascii.crc_hqx(data[:-2], 0) ^ int.from_bytes(data[-2:], "big")
                        lines.append(f"{remainder:04X}" if crc == "1" else "0000")
                    args.extend([mode, data.hex()])
                    checksum = {"0": 0, "1": -sum(data), "2": sum(data)}[mode] % 65536
                    lines.extend(["ITEM.DAT", f"{len(data):08X}", f"{checksum:04X}"])
                    yield _case(
                        keyword,
                        args,
                        "312–315",
                        ("\r\n".join(lines) + "\r\n").encode() + data,
                        f"{len(data)} 个原始字节，校验和{definition}，"
                        f"CRC16 {'开启' if crc == '1' else '未启用'}，文件尾不附加换行",
                    )


def _positive_examples():
    yield from _text()
    yield from _drawing()
    yield from _sessions()
    yield from _files()
    yield from _linear()
    yield from _matrix()
    yield from _controls()


# The type table is transcribed from pp. 40–41. Inputs use different data
# patterns for the applicable character classes and supplemental digit counts.
_LINEAR = {
    "128": "Shelf42",
    "128A": "ABC123",
    "128B": "code b",
    "128C": "8173",
    "128E": "Unit 72",
    "39": "AB-12",
    "39C": "AB-12",
    "93": "AB12",
    "CODABAR": "A12-3B",
    "CODABAR16": "C98+D",
    "EAN13": "400638133393",
    "EAN132": "4006381333931 17",
    "EAN135": "400638133393 01234",
    "EAN8": "9638507",
    "EAN82": "96385074 81",
    "EAN85": "963850 69284",
    "F39": "alpha",
    "F39C": "alpha",
    "FIM": "C",
    "I2OF5": "5421",
    "I2OF5C": "542",
    "I2OF5G": "12345678901",
    "INDUST2OF5": "123456",
    "INDUST2OF5C": "12345",
    "MSI": "90124",
    "MSI10": "90124",
    "MSI1010": "90124",
    "MSI1110": "90124",
    "NW7": "B12$3A",
    "NW7HEX": "A12.3D",
    "PLESSEY": "1962",
    "PLUS2": "03",
    "PLUS5": "75000",
    "POSTNET": "12345-6789",
    "UCCEAN128": "0104006381333931",
    "UCCEAN128E": "0104006381333931",
    "UPCA": "03600029145",
    "UPCA2": "036000291452 31",
    "UPCA5": "03600029145 01234",
    "UPCE": "0425261",
    "UPCE2": "425261 31",
    "UPCE5": "0425261 00001",
}
_VERBS = ("BARCODE", "VBARCODE", "B", "VB")


def _linear():
    for verb in _VERBS:
        for code, data in _LINEAR.items():
            fields = ["2", "23", "64", "25", "43"]
            wire = f"{verb} {code} 2 23 64 25 43 {data}"
            yield _line(
                verb, [code, *fields, data], "40–42", wire, f"一维条码 {code} 文本入口，含必需宽窄比参数"
            )
            yield _line(
                verb + " <bytes>",
                [code, *fields, data.encode().hex()],
                "40–42",
                wire,
                f"一维条码 {code} 字节入口，保持 ASCII 数据",
            )
            if verb in ("BARCODE", "VBARCODE"):
                yield _line(
                    f"{verb} type {code}",
                    [*fields, data],
                    "40–42",
                    wire,
                    f"固定码制 {code}，按类型表核对数据、字段和分隔符",
                )


def _matrix():
    for verb in _VERBS:
        xy = ["23", "45"]
        # p. 44 says ENDQR, but the parser description and every worked
        # example in pp. 47–50 explicitly say ENDAZTEC.
        for typ, page, args, options, data, end, rule in [
            (
                "AZTEC",
                "44–50",
                ["5", "25", "0", "1", "2", "A12"],
                "XD 5 EC 25 F 0 ME 1 M 2 ID A12",
                "Store 35",
                "ENDAZTEC",
                "开启菜单符号和两张结构化追加，标识位于张数后",
            ),
            (
                "AZTEC",
                "44–50",
                ["7", "300", "0", "0", "0", ""],
                "XD 7 EC 300 F 0 ME 0",
                "255",
                "ENDAZTEC",
                "单个 Rune 的十进制上界，省略追加字段",
            ),
            (
                "DATAMATRIX",
                "51–56",
                ["4", "200", "24", "24", "", "21"],
                "H 4 S 200 C 24 R 24 G !",
                "!1ABC",
                "ENDDATAMATRIX",
                "ECC 200 指定方形尺寸和自定义转义字符",
            ),
            (
                "DATAMATRIX",
                "51–53",
                ["5", "80", "", "", "6", ""],
                "H 5 S 80 F 6",
                "Store 35",
                "ENDDATAMATRIX",
                "旧版 ECC 指定编码格式，省略尺寸",
            ),
        ]:
            text = f"{verb} {typ} 23 45 {options}\r\n{data}\r\n{end}"
            yield _line(f"{verb} {typ}", [*xy, *args, data], page, text, rule + "，文本形式")
            if typ == "DATAMATRIX" and args[1] == "200":
                # p. 54. In binary mode even the two literal bytes "!1"
                # must survive, not be interpreted as a GS1 FNC1 prefix.
                yield _line(
                    f"{verb} DATAMATRIX <bytes>",
                    [*xy, *args, "00 0D 0A 21 31 FF"],
                    "51–55",
                    f"{verb} DATAMATRIX 23 45 {options}\r\n!d000!d013!d010!d033!d049!d255\r\nENDDATAMATRIX",
                    "ECC 200 原始字节含 NUL、CR、LF、字面 !1 和 FF，转义值固定三位",
                )
            else:
                yield _line(
                    f"{verb} {typ} <bytes>",
                    [*xy, *args, data.encode().hex()],
                    page,
                    text,
                    rule + "，原始字节形式",
                )

        primary = "1234567890123"
        for extra in ("", "Unit 95"):
            coding = "一维符号，省略分隔符" if not extra else "复合符号，竖线分隔两部分"
            wire = f"{verb} RSS 23 45 2 0 2 0 1 {primary}" + ("|" + extra if extra else "")
            fields = [*xy, "2", "0", "2", "0", "1"]
            yield _line(f"{verb} RSS", [*fields, primary, extra], "58–63", wire, coding)
            yield _line(
                f"{verb} RSS <bytes>",
                [*fields, primary.encode().hex(), extra.encode().hex()],
                "58–63",
                wire,
                coding + "，原始字节形式",
            )

        maxicode = "ZIPPER 1\nCC 840\nSC 001\nPOST 902109999\nMSG Shelf 17"
        yield _line(
            f"{verb} MAXICODE",
            [*xy, maxicode],
            "69–72",
            f"{verb} MAXICODE 23 45\r\nZIPPER 1\r\nCC 840\r\nSC 001\r\n"
            "POST 902109999\r\nMSG Shelf 17\r\nENDMAXICODE",
            "MaxiCode 主消息邮编、国家、服务级别及次消息分行",
        )

        yield _case(
            f"{verb} PDF-417",
            [*xy, "3", "7", "5", "12", "2", "B1", "41FFF1"],
            "73–75",
            f"{verb} PDF-417 23 45 XD 3 YD 7 C 5 R 12 S 2 B1\r\n".encode() + b"A\xff\xf1\r\nENDPDF\r\n",
            "强制字节压缩，B1 连写，ENDPDF 独立成行",
        )
        yield _line(
            f"{verb} PDF-417",
            [*xy, "", "", "", "", "2", "", "313233"],
            "73–75",
            f"{verb} PDF-417 23 45 S 2\r\n123\r\nENDPDF",
            "省略尺寸、行列数和压缩模式，只指定纠错级别",
        )
        head = f"{verb} QR 23 45 M 2 U 6\r\n"
        spec = [*xy, "2", "6", "H", "4", "1", "1", "00"]
        yield _line(
            f"{verb} QR",
            [*spec, "Shelf 17", "A"],
            "78–82",
            head + "H4A,Shelf 17\r\nENDQR",
            "指定掩码与自动编码标记",
        )
        yield _case(
            f"{verb} QR BYTES",
            [*spec, "83 61", ""],
            "78–82",
            head.encode() + b"H4,\x83a\r\nENDQR\r\n",
            "省略自动标记，原始代码页字节紧跟逗号",
        )
        yield _case(
            f"{verb} QR MANUAL",
            [*spec, "N 321\nA ABC\nB FF 5A\nK 8361"],
            "78–82",
            head.encode() + b"H4M,N321,AABC,B0002\xffZ,K\x83a\r\nENDQR\r\n",
            "数字、字母数字、二进制及 Shift-JIS 分段，字节数固定四位",
        )


def _controls():
    yield _case("! U1", [], 22, b"! U1 ", "带尾随空格的单项工具会话前缀，与后续正文同行")
    for page, verb, desc in [
        (22, "! U", "工具会话短前缀"),
        (22, "! UTILITIES", "工具会话长前缀"),
        (47, "ENDAZTEC", "Aztec 终止行"),
        (55, "ENDDATAMATRIX", "Data Matrix 终止行"),
        (71, "ENDMAXICODE", "MaxiCode 终止行"),
        (75, "ENDPDF", "PDF417 终止行"),
        (81, "ENDQR", "QR 终止行"),
        (85, "BT OFF", "短命令关闭条码文字"),
        (85, "BARCODE-TEXT OFF", "关闭条码文字"),
        (96, "ENDCONCAT", "串接终止行"),
        (104, "END", "结束标签"),
        (104, "PRINT", "打印并结束标签"),
        (112, "IN-DOTS", "设为点单位"),
        (112, "IN-INCHES", "设为英寸"),
        (112, "IN-MILLIMETERS", "设为毫米"),
        (112, "IN-CENTIMETERS", "设为厘米"),
        (124, "ENDML", "多行短终止行"),
        (124, "ENDMULTILINE", "多行长终止行"),
        (215, "FORM", "标签会话走纸到下一张"),
        (255, "ABORT", "放弃当前标签"),
        (277, "RE-RUN", "再次执行当前文件"),
    ]:
        yield _line(verb, [], page, verb, desc, reply=None)

    for page, form, keyword, reply in [
        (215, "FORM (Utilities Command)", "FORM", None),
        (259, "CHECKSUM", "CHECKSUM", "cpclChecksum"),
        (260, "CHAR-COUNT", "CHAR-COUNT", "cpclCharacterCount"),
        (260, "CC", "CC", "cpclCharacterCount"),
        (262, "DISPLAY", "DISPLAY LCD-DBG INFO", "responseWindow"),
        (264, "DUMP", "DUMP", None),
        (267, "GET-DATE", "GET-DATE", "cpclDate"),
        (268, "GET-TIME", "GET-TIME", "cpclTime"),
        (320, "DIR", "DIR", "responseWindow"),
    ]:
        yield _line(form, [], page, f"! U1 {keyword}", f"单行工具会话 {keyword} 与应答约定", reply=reply)
    yield _line("DUMP <session>", [], 264, "DUMP", "当前会话打印捕获的数据", reply=None)
    yield _line("END (File Session Command)", [], 321, "END", "结束文件定义", reply=None)
    yield _line("PRINT (File Session Command)", [], 324, "PRINT", "结束文件定义并打印", reply=None)

    for page, form, data, reply, desc in [
        (183, "<LF>", b"\n", None, "换行"),
        (184, "<CR>", b"\r", None, "回车"),
        (237, "<FF>", b"\x0c", None, "换页"),
        (291, "<BEL>", b"\x07", None, "发声"),
        (292, "<BS>", b"\x08", None, "退格"),
        (242, "<ESC>h", b"\x1bh", "singleByteStatus", "状态位"),
        (243, "<ESC>i", b"\x1bi", "cpclExtendedStatus", "扩展状态"),
        (244, "<ESC>v", b"\x1bv", "cpclVersionInformation", "产品和版本信息"),
        (293, "<ESC>}R1", b"\x1b}R1", "singleByte", "当前会话键"),
        (294, "<ESC>I", b"\x1bI", "responseWindow", "主机诊断报告"),
        (294, "<ESC>JRU", b"\x1bJRU", "cpclLabelCount", "用户标签计数"),
        (295, "<ESC>N", b"\x1bN", None, "确认复位"),
        (295, "<ESC>p", b"\x1bp", None, "设备关机"),
        (296, "<ESC>V", b"\x1bV", None, "打印诊断报告"),
    ]:
        yield _case(form, [], page, data, desc + "，裸控制字节不附加换行", reply=reply)

    for prefix in ("", "! U1 "):
        for page, verb, reply in [
            (209, "AUTOCAL", "cpclCalibration"),
            (212, "BAR-SENSE", None),
            (216, "GAP-SENSE", None),
            (217, "JOURNAL", None),
            (218, "LABEL", None),
            (220, "NO-PACE", None),
            (224, "PACE", None),
            (241, "NAME", "cpclVersionInformation"),
            (241, "VERSION", "cpclVersion"),
            (274, "MAX-LABEL-HEIGHT", "cpclMaximumLabelHeight"),
            (277, "OLB NONE", None),
            (277, "ON-LOW-BATTERY NONE", None),
            (288, "VCHECKSUM", "cpclFirmwareVerification"),
            (303, "MCR-CAN", None),
            (304, "MCR-QUERY", "cpclMagneticReader"),
        ]:
            yield _line(prefix + verb, [], page, prefix + verb, f"{verb} 无参数形式及回包声明", reply=reply)
        yield _line(
            prefix + "AUTO-PACE <default>",
            [],
            210,
            prefix + "AUTO-PACE",
            "省略延迟值，使用设备默认值",
            reply=None,
        )
        for page, verb in [(212, "BAR-SENSE"), (216, "GAP-SENSE")]:
            for threshold in ("0", "128", "255"):
                yield _line(
                    prefix + verb + " <threshold>",
                    [threshold],
                    page,
                    prefix + verb + " " + threshold,
                    "显式传感器阈值 " + threshold,
                )
        for verb in ("FONT-GROUP", "FG"):
            yield _line(
                prefix + verb, ["9", "7 0\n0 1"], 107, f"{prefix}{verb} 9 7 0 0 1", "两组字体字号平铺在同一行"
            )
        for verb in ("BAT-INDICATOR", "BI"):
            yield _line(
                prefix + verb, ["12", "25", "S", "P"], 87, f"{prefix}{verb} 12 25 S P", "小型电量图标附百分比"
            )
        for verb in ("OLB", "ON-LOW-BATTERY"):
            yield _line(
                prefix + verb,
                ["1", "Battery low", "1", "12"],
                "276–277",
                f'{prefix}{verb} ALARM 12 ALERT "Battery low"',
                "先设警报持续时间，再发带空格的通知",
            )
        for verb in ("OOP", "ON-OUT-OF-PAPER"):
            form = prefix + verb
            yield _line(form, ["WAIT", "4"], "221–222", form + " WAIT 4", "缺纸等待，四次重试")
            yield _line(form + " PURGE-LP", ["ON"], "221–222", form + " PURGE-LP ON", "缺纸时清除行打印缓存")
            yield _line(
                form + " RUN",
                ["ERR.BAT", "0"],
                "221–222",
                form + " RUN ERR.BAT 0",
                "缺纸执行文件名后保留未使用数值",
            )
        for verb in ("PAPER-JAM", "PJ", "ON-INDEX-MARK-ERROR"):
            for suffix, mode in [("", "INDEX"), (" <sensor>", "GAP 0")]:
                form = prefix + verb
                yield _line(
                    form + suffix,
                    mode.split(),
                    "225–226",
                    form + " " + mode,
                    "卡纸检测模式与保留参数 " + mode,
                )
                with_alert = " <sensor alert>" if suffix else " <alert>"
                yield _line(
                    form + with_alert,
                    [*mode.split(), "ALERT", "Jam 4"],
                    "225–226",
                    form + " " + mode + ' ALERT "Jam 4"',
                    "卡纸检测通知文字带双引号",
                )
        yield _line(
            prefix + "MCR",
            ["12", "1", "1", "1", "QUERY", "SINGLE", "BELL", "ERRORS", "TN", "!?", "ERR", "OK", "END", "TCP"],
            "299–301",
            prefix
            + "MCR 12 T1 T2 T3 QUERY SINGLE BELL ERRORS TN DEL !? EPREFIX ERR PREFIX OK POSTFIX END TCP",
            "三磁道查询，分隔符、成败前缀、后缀、接口顺序，QUERY 推迟回包",
            reply=None,
        )
        yield _line(
            prefix + "MCR",
            ["0", "0", "1", "0", "", "MULTIPLE", "", "", "NTN", "", "", "", "", ""],
            "299–301",
            prefix + "MCR 0 T2 MULTIPLE NTN",
            "只启用磁道二，连续读取时直接回包",
            reply="cpclMagneticReader",
        )
        yield _case(
            prefix + "SET",
            ["A1", "Shelf A"],
            "278–280",
            prefix.encode() + b'SET "A1"="Shelf A"',
            "替换宏以结束引号终止，无行尾",
        )
        yield _case(
            prefix + "SET <bytes>",
            ["1B 70", "80 81"],
            "278–280",
            prefix.encode() + b'SET "\x1bp"="\x80\x81"',
            "替换宏含控制字符和高位字节，以结束引号终止",
        )

    for page, verb, opt in [
        (92, "CENTER", "310"),
        (110, "IMAGE", "OR"),
        (138, "PERSIST", "OFF"),
        (154, "SETSP", "5"),
        (205, "CHAR-SET", "USA"),
        (205, "COUNTRY", "USA"),
        (210, "AUTO-PACE", "9"),
        (213, "CONTRAST", "1"),
        (219, "MULTI", "2"),
        (227, "POSTFEED", "14"),
        (228, "PREFEED", "15"),
        (229, "PA", "5 3"),
        (229, "PRESENT-AT", "5 3"),
        (232, "SETFF", "384 5"),
        (233, "SET-TOF", "43"),
        (234, "SPEED", "3"),
        (235, "TONE", "82"),
        (236, "TURN", "0"),
        (257, "BEEP", "12"),
        (275, "ON-FEED", "IGNORE"),
    ]:
        yield _line("! U1 " + verb, opt.split(), page, f"! U1 {verb} {opt}", "工具会话指定参数 " + opt)
    yield _line(
        "! U1 GETVAR",
        ["comm.baud"],
        "269–271",
        '! U1 GETVAR "comm.baud"',
        "读取指定串口波特率变量",
        reply="sgd/comm.baud",
    )
    yield _line(
        "! U1 SETVAR",
        ["comm.baud", "19200"],
        "284–285",
        '! U1 SETVAR "comm.baud" "19200"',
        "指定串口波特率变量写入",
    )
    yield _line(
        "! U1 DO", ["device.reset", ""], "284–285", '! U1 DO "device.reset" ""', "显式空参数的指令入口"
    )


def _session_matrix(examples):
    # Key substitution applies only to the first byte of a session. p. 272
    # permits LF in CR mode (a CR/LF pair leaves the LF for another parser).
    # Bytes within a file, bitmap or a quoted parameter are not terminators.
    for form, ex in examples.items():
        data, args = ex["expected"], ex["args"]
        opens = data.startswith(b"! ")
        binary_file = form.startswith("! CISDF")
        quoted = form in ("SET", "SET <bytes>", "! U1 SET", "! U1 SET <bytes>")
        sgd = form.split()[0].upper() in ("GETVAR", "SETVAR", "DO")
        fixed = binary_file or quoted or sgd or form == "LINE PRINT TEXT"
        # The symbol terminators are literal sequences. pp. 47, 55, 71,
        # 75, 81 require CR/LF even where the command header uses LT.
        terminator = next(
            (
                t
                for t in (b"ENDAZTEC", b"ENDDATAMATRIX", b"ENDMAXICODE", b"ENDPDF", b"ENDQR")
                if data.endswith(CRLF + t + CRLF)
            ),
            None,
        )
        options = {k: ex[k] for k in ("reply", "after") if k in ex}
        options.setdefault("after", {})
        if opens:
            yield _bad(form, args, "22,293", "当前会话键为零时禁止新会话", state={"startKey": 0})
        for key, mode, end in [(35, "lf", b"\n"), (255, "cr", b"\n"), (128, "crXLf", CRLF)]:
            wire = bytes([key]) + data[1:] if opens else data
            if not fixed and end == b"\n":
                if terminator:
                    closing = CRLF + terminator + CRLF
                    wire = wire[: -len(closing)].replace(CRLF, end) + closing
                elif form.startswith("PCX") or form in (
                    "CG",
                    "VCG",
                    "COMPRESSED-GRAPHICS",
                    "VCOMPRESSED-GRAPHICS",
                ):
                    assert wire.endswith(CRLF)
                    wire = wire[:-2] + end
                else:
                    wire = wire.replace(CRLF, end)
            desc = "起始键替换" if opens else "不改写会话内正文或控制字节"
            frame = "保留固定格式" if fixed else "使用当前行终止规则"
            if terminator:
                frame = "标题采用 LT 终止符，符号结束标记保留 CR/LF"
            yield _case(
                form,
                args,
                ex["page"] + ",272,293",
                wire,
                f"{desc}，{mode} 下{frame}，{ex['rule']}",
                state={"startKey": key, "lineMode": mode},
                **options,
            )

    modes = {"lf": ("LF", b"\n"), "cr": ("CR", b"\n"), "crLf": ("CR-LF", CRLF), "crXLf": ("CR-X-LF", CRLF)}
    for before, (_, end) in modes.items():
        start = {"startKey": 64, "lineMode": before}
        for after, (word, _) in modes.items():
            for form, command in [("LT", b"LT "), ("! U1 LT", b"@ U1 LT ")]:
                yield _case(
                    form,
                    [word],
                    "272,293",
                    command + word.encode() + end,
                    f"由 {before} 切换为 {after}，指令本身沿用旧终止符",
                    state=start,
                    after={"lineMode": after},
                    reply=None,
                )
        for key in (0, 1, 10, 13, 33, 127, 128, 254, 255):
            yield _case(
                "<ESC>}W1",
                [str(key)],
                293,
                b"\x1b}W1" + bytes([key]),
                f"LT={before} 不影响原始会话键 {key}，禁用后也能恢复",
                state={"lineMode": before, "startKey": 0},
                after={"startKey": key},
                reply=None,
            )
        yield _case(
            "CG",
            ["2", "2", "0", "0", "210D0AFF"],
            "94,272,293",
            b"CG 2 2 0 0 !\r\n\xff" + end,
            "位图内的会话键和换行保留，只有外部终止符变化",
            state=start,
            after={},
        )
        for key in ("-1", "256"):
            yield _bad("<ESC>}W1", [key], 293, "会话键超出单字节范围", state=start)


def cases():
    examples = {}
    for item in _positive_examples():
        yield item
        examples.setdefault(item["form"], item)
    yield from _session_matrix(examples)
    yield from _boundaries()
    yield from _payload_edges()


def _boundaries():
    # Units here are dots. Parameters independent of the unit system (e.g.
    # density and count) have the same bounds in each unit mode.
    for form in ("X", "Y", "XY"):
        for axis in range(len(form)):
            for n in (-2, -1, 0, 65535, 65536):
                args = ["50"] * len(form)
                args[axis] = str(n)
                if -1 <= n <= 65535:
                    rule = "恢复显式坐标" if n == -1 else "标签会话预设坐标"
                    yield _line(form, args, 289, form + " " + " ".join(args), form[axis] + rule, reply=None)
                else:
                    yield _bad(form, args, 289, form[axis] + " 超出标签坐标 -1..65535")
    yield _line("XY", ["-1", "-1"], 289, "XY -1 -1", "两轴同时恢复显式坐标", reply=None)

    for page, name, low, high, utility in [
        (92, "CENTER", 0, 65535, True),
        (117, "LEFT", 0, 65535, False),
        (127, "PAGE-WIDTH", 0, 65535, False),
        (127, "PW", 0, 65535, False),
        (130, "PATTERN", 0, 106, False),
        (140, "RIGHT", 0, 65535, False),
        (142, "ROTATE", 0, 65535, False),
        (142, "R", 0, 65535, False),
        (148, "SETBOLD", 0, 999, False),
        (213, "CONTRAST", 0, 3, True),
        (219, "MULTI", 1, 3, True),
        (227, "POSTFEED", -4000, 4000, True),
        (228, "PREFEED", -4000, 4000, True),
        (230, "REVERSE", 0, 4000, False),
        (233, "SET-TOF", -400, 400, True),
        (234, "SPEED", 0, 5, True),
        (235, "TONE", -100, 200, True),
        (257, "BEEP", 0, 65535, True),
        (287, "WAIT", 0, 65535, False),
    ]:
        for prefix in ("", "! U1 ") if utility else ("",):
            form = prefix + name
            for value in (low - 1, high + 1):
                yield _bad(form, [str(value)], page, f"数值 {value} 超出 {low}–{high}")
            for value in (low, high):
                if form == "MULTI" and value == 3:  # already sent in _sessions
                    continue
                if form == "SPEED" and value == 5:
                    continue
                yield _line(form, [str(value)], page, f"{form} {value}", f"允许端点 {value}")

    for page, name, low, high in [
        (166, "LMARGIN", 0, 999),
        (173, "RX", -32767, 32767),
        (173, "RY", -32767, 32767),
        (175, "SETLF", 0, 32767),
        (179, "SETLP-BUFFER", 0, 2400),
        (180, "SETLP-TIMEOUT", 0, 99999),
        (181, "X (Line Print)", -32767, 32767),
        (181, "Y (Line Print)", -32767, 32767),
        (286, "TIMEOUT", 0, 65535),
    ]:
        for value in (low - 1, high + 1):
            yield _bad(name, [str(value)], page, f"参数 {value} 不在允许范围 {low}–{high} 内")
        for value in (low, high):
            if name == "SETLP-BUFFER" and value == 2400:
                continue
            yield _line(
                name, [str(value)], page, f"! U1 {name.split()[0]} {value}", f"单行工具会话允许端点 {value}"
            )

    for page, form, args, reason in [
        (38, "!", ["65536", "200", "200", "10", "1"], "偏移超出无符号 16 位"),
        (38, "!", ["0", "300", "200", "10", "1"], "水平分辨率只支持 100 或 200"),
        (38, "!", ["0", "200", "300", "10", "1"], "垂直分辨率只支持 100 或 200"),
        (38, "!", ["0", "200", "200", "65536", "1"], "高度超限"),
        (38, "!", ["0", "200", "200", "10", "1025"], "份数超限"),
        (151, "SETMAG", ["17", "1"], "水平倍率超过 16"),
        (151, "SETMAG", ["1", "128"], "垂直倍率超过 127"),
        (170, "LP-ORIENT", ["180"], "行打印只支持 0 或 270 度"),
        (212, "BAR-SENSE <threshold>", ["256"], "黑标传感器阈值上限 255"),
        (216, "GAP-SENSE <threshold>", ["-1"], "间隙传感器阈值下限 0"),
        (229, "PA", ["20001", "0"], "最大走纸距离 20000 点"),
        (229, "PRESENT-AT", ["0", "241"], "最大延迟 240 单位"),
        (232, "SETFF", ["20001", "5"], "查找距离超限"),
        (232, "SETFF", ["100", "51"], "超过最大偏移 50 点"),
        (236, "TURN", ["270"], "标签方向不使用行打印旋转角度"),
        (256, "BAUD", ["230400"], "不在可用速率列表"),
        (272, "! U1 LT", ["CRLF"], "缺少连字符的无效 LT 参数"),
        (275, "ON-FEED", ["PRINT"], "进纸键只支持 FEED、REPRINT 和 IGNORE"),
    ]:
        yield _bad(form, args, page, reason)
    for args in [
        ("0", "100", "100", "0", "0"),
        ("65535", "200", "200", "65535", "1024"),
        ("3", "100", "200", "720", "1"),
        ("4", "200", "100", "360", "1"),
    ]:
        yield _line("!", args, 38, "! " + " ".join(args), "分辨率组合与数量、偏移的闭区间端点")
    for page, name, ok, invalid in [
        (
            281,
            "SET-DATE",
            ["01-01-1990", "12-31-2089", "02-29-2000"],
            ["01-01-1989", "01-01-2090", "02-29-2023", "04-31-2024", "00-01-2001", "1-2-2025"],
        ),
        (282, "SET-TIME", ["00:00:00", "13:45:00"], ["24:00:00", "00:60:00", "00:00:60", "00:1:02"]),
    ]:
        for val in ok:
            yield _line(name, [val], page, f"! U1 {name} {val}", "有效日期或时刻 " + val)
        for val in invalid:
            yield _bad(name, [val], page, "无效日期、时刻或缺少前导零 " + val)
    yield _line("SETLF", ["0.125"], "20,175", "! U1 SETLF 0.125", "行间距允许用当前单位指定小数值")
    for form in ("SETFF", "! U1 SETFF"):
        for zero in ("0", "0.0000"):
            yield _bad(form, ["120", zero], "232–233", "越过标记距离转换后至少五点，零在任何单位下均不合规")
        for skip in ("4", "5", "50", "0.125"):
            yield _line(
                form,
                ["120", skip],
                "20,232–233",
                f"{form} 120 {skip}",
                "保留 DOT 合法端点及其他单位下可合法的正值，换算后须为 5–50 点",
            )
    yield _line(
        "setvar",
        ["media.feed_skip", "0"],
        "232–233,284",
        '! U1 setvar "media.feed_skip" "0"',
        "SGD 直写允许零，区别于 SETFF",
    )


def _payload_edges():
    # Each fixed type, both generic entries and both short aliases must
    # reject an invalid ratio even for symbologies with a fixed ratio.
    for verb in _VERBS:
        for code, value in _LINEAR.items():
            bad = ["1", "19", "20", "2", "3"]
            rule = f"{code} 不允许宽窄比 19，忽略宽窄比的码制仍须验证此字段"
            yield _bad(verb, [code, *bad, value], "40–41", rule)
            yield _bad(verb + " <bytes>", [code, *bad, value.encode().hex()], "40–41", rule)
            if verb in ("BARCODE", "VBARCODE"):
                yield _bad(f"{verb} type {code}", [*bad, value], "40–41", rule)
        for ratio in [*range(5), *range(20, 31)]:
            yield _line(
                verb,
                ["39", "2", str(ratio), "30", "0", "1", "AB"],
                "40–41",
                f"{verb} 39 2 {ratio} 30 0 1 AB",
                f"合法宽窄比 {ratio}",
            )
        for typ, value in [
            ("128A", "a"),
            ("128C", "AB"),
            ("CODABAR", "1B2"),
            ("FIM", "D"),
            ("EAN13", "12345678901"),
            ("EAN132", "400638133393 3"),
            ("EAN85", "1234567 1234"),
            ("UPCA5", "03600029145 123456"),
            ("UPCE", "12345678"),
            ("PLUS2", "123"),
            ("PLUS5", "1234"),
            ("I2OF5G", "1234567890"),
            ("INDUST2OF5C", "123A"),
            ("MSI10", "0" * 14),
            ("POSTNET", "123.45"),
            ("NW7", "12#3"),
        ]:
            fields = ["1", "2", "30", "10", "25"]
            rule = f"{typ} 不允许该数据字符或长度"
            yield _bad(verb, [typ, *fields, value], "40–41", rule)
            yield _bad(verb + " <bytes>", [typ, *fields, value.encode().hex()], "40–41", rule)
            if verb in ("BARCODE", "VBARCODE"):
                yield _bad(f"{verb} type {typ}", [*fields, value], "40–41", rule)
        yield _case(
            verb + " <bytes>",
            ["128A", "2", "1", "50", "0", "1", "000A0D"],
            42,
            f"{verb} 128A 2 1 50 0 1 ".encode() + b"\x87\x88\x89\r\n",
            "Code 128 的 NUL、LF、CR 经特殊字节 135、136、137 传递",
        )
        for page, form, args, rule in [
            (45, "AZTEC", ["5", "100", "0", "0", "0", "", "A"], "100 不属于百分比或层编号"),
            (47, "AZTEC", ["5", "300", "0", "0", "0", "", "256"], "Rune 只能表示一个字节"),
            (46, "AZTEC", ["5", "20", "0", "0", "27", "A", "AB"], "最多 26 个追加符号"),
            (47, "AZTEC <bytes>", ["5", "20", "1", "0", "0", "", "1B3231"], "ECI 后缺一位数字"),
            (52, "DATAMATRIX", ["4", "200", "12", "14", "", "", "A"], "非方形尺寸"),
            (54, "DATAMATRIX", ["4", "200", "", "", "", "", "_d256"], "转义字节超出范围"),
            (74, "PDF-417", ["2", "5", "0", "", "2", "B1", "41"], "不允许零列"),
            (74, "PDF-417", ["2", "5", "3", "91", "2", "B1", "41"], "超过九十行"),
            (79, "QR", ["2", "4", "L", "", "3", "2", "41", "A", "A"], "分片序号超过总数"),
            (81, "QR MANUAL", ["2", "4", "L", "", "1", "1", "00", "K 81"], "孤立的双字节首字节"),
            (80, "QR MANUAL", ["2", "4", "L", "", "1", "1", "00", "N 9A"], "数字分段有字母"),
        ]:
            yield _bad(f"{verb} {form}", ["10", "20", *args], page, rule)
        yield _line(
            f"{verb} QR",
            ["10", "20", "2", "3", "Q", "", "1", "2", "7A", "z", "A"],
            "78–81",
            f"{verb} QR 10 20 M 2 U 3\r\nD01027A,QA,z\r\nENDQR",
            "结构化追加的当前片为 z，单字节异或是 7A，序号和总数补零",
        )

    for verb in ("TEXT", "T", "VTEXT", "VT", "TEXT90", "T90", "TEXT180", "T180", "TEXT270", "T270"):
        for suffix in ("", " <bytes>"):
            data = "A" if not suffix else "41"
            yield _line(
                verb + " <TrueType>" + suffix,
                ["VERA.TTF", "10", "1450", "0", "0", data],
                159,
                f"{verb} VERA.TTF 10 1450 0 0 A",
                "横纵点数均取合法边界",
            )
            for left, right in [("9", "10"), ("10", "1451")]:
                yield _bad(
                    verb + " <TrueType>" + suffix,
                    ["VERA.TTF", left, right, "0", "0", data],
                    159,
                    "TTF 字号超出 10–1450 点",
                )
            yield _bad(verb + " FG" + suffix, ["10", "0", "0", data], 107, "字体组超过 9")
            yield _bad(verb + suffix, ["7", "0", "65536", "1", data], 159, "横向坐标越界")
    for verb, fmt in [("TEXT", "A"), ("TEXT <bytes>", "41")]:
        fields = ["7", "0", "1", "2"]
        yield _line(verb, [*fields, fmt * 8191], 159, "TEXT 7 0 1 2 " + "A" * 8191, "文字允许 8191 个字节")
        yield _bad(verb, [*fields, fmt * 8192], 159, "文字超过 8191 个字节")
    for keyword in ("! CISDF", "! CISDFCRC16", "! CISDFRCRC16"):
        options = [] if keyword == "! CISDF" else ["1"]
        for name, check, data, rule in [
            ("X.DAT", "3", "00", "CPCL 不使用 ZPL 示例的八位补码"),
            ("X.DAT", "1", "AAA", "不足一个字节的十六进制数据"),
            ("X.YYYYYY", "2", "01", "扩展名超过五字符"),
            ("X" * 39 + ".DAT", "2", "01", "主文件名超过三十八字符"),
        ]:
            yield _bad(keyword, [name, *options, check, data], "312–315", rule)
    for name in (
        "CG",
        "VCG",
        "COMPRESSED-GRAPHICS",
        "VCOMPRESSED-GRAPHICS",
        "EG",
        "VEG",
        "EXPANDED-GRAPHICS",
        "VEXPANDED-GRAPHICS",
    ):
        for data in ("FF", "FFFFFF"):
            yield _bad(name, ["1", "2", "0", "0", data], "94,104", "位图实际字节数不等于每行字节乘行数")
