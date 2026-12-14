"""TSPL/TSPL2 3.0, printed pages. Independent boundary fixtures.

Ranges in the manual take priority over generic argument types. Coordinates
also exercise unsigned 16-bit decimal serialization offline. Those records
test encoding only, never the printable area or limits of any particular
printer. No catalogue, field report or observed bytes are read here.
"""

from tool.conformance.second.tspl import _case
from tool.conformance.second.tspl_more import _symbols


_WORD = (1 << 16) - 1
_ORIGINS = ((0, "原点"), (_WORD, "16 位点坐标十进制编码，不推断机型范围"))


def _controls():
    yield _case(147, "!J", [0], b"!J0000", "四位十进制前置零，无行尾")
    for index in range(61):
        for step in (-999999999, 0, 999999999):
            yield _case(
                269,
                "SET COUNTER",
                [index, step],
                f"SET COUNTER @{index} {step}",
                "正负步长端点与固定变量，覆盖 @0..@60",
            )
    for port in range(1, 8):
        for signal, a, b in (("POS", 0, 32000), ("NEG", 32000, 0)):
            yield _case(
                "407–408",
                "SET GPO",
                [port, signal, a, 32000, b, 32000, "IDLE"],
                f"SET GPO{port} {signal},{a},32000,{b},32000,IDLE",
                "正负脉冲宽度上限，真、假状态交替零延迟和最大延迟",
            )
    for port in range(1, 5):
        yield _case(
            409,
            "SET GPI",
            [port, "NEG", 32000, "PAUSE", 0, "", "OFF"],
            f"SET GPI{port} NEG,32000,PAUSE",
            "负脉冲最大持续时间",
        )
    for page, command in [(369, "WLAN PORT"), (372, "NET PORT")]:
        for port in (1, _WORD):
            yield _case(page, command, [port], f"{command} {port}", "非零 TCP 端口的两端")
    for sep in ",;":
        yield _case(
            208,
            "INPUT",
            ["Item", 255, sep, "A$"],
            f'INPUT "Item"{sep}255{sep}A$',
            "最大接收字符数，分隔符一致",
        )
    for tag in ("15693", "14443A", "FELICA"):
        rule = "HF USR 保留空偏移槽，长度按第 397 页 ASCII 示例计数"
        yield dict(
            _case(
                "396–397",
                "RFID READ <HF>",
                [tag, "A", "", 4, "USR", "Read:"],
                f'RFID READ,{tag},0,0,A,,4,USR,"Read:"',
                rule,
            ),
            reply="responseWindow",
        )
        for kind, data, output in [("HF", "ABCD", '"ABCD"'), ("HF variable", "DATA$", "DATA$")]:
            yield _case(
                "396–397",
                f"RFID WRITE <{kind}>",
                [tag, 0, "A", "", 4, "USR", data],
                f"RFID WRITE,{tag},0,0,A,,4,USR,{output}",
                rule,
            )
    yield _case(
        "389–390",
        "RFID RFLOCK PERMABLOCK",
        [1, 1, "H", "12345678"],
        "RFID RFLOCK,PERMABLOCK,1,1,H,12345678",
        "单块锁定语句，仅校验编码",
    )
    for n in (0, (1 << 31) - 1):
        yield _case(41, "DELAY", [n], f"DELAY {n}", "毫秒数的十进制表示探测，不执行等待")
    for page, command, label in [
        (300, "SET FEED_LEN", "SET FEED_LEN"),
        (297, "SET PRINTKEY", "SET PRINTKEY <copies>"),
    ]:
        for n in (1, _WORD) if page == 300 else (_WORD,):
            yield _case(page, label, [n], f"{command} {n}", "一个单位与十六位正数十进制表示")


def _media():
    for n in (-600, 600):
        yield _case(11, "OFFSET", ["dot", n], f"OFFSET {n} dot", "600 dpi 下正负一英寸")
    for page, name in [(3, "GAP"), (9, "BLINE")]:
        yield _case(
            page,
            name,
            ["dot", 3048, 0],
            f"{name} 3048 dot,0 dot",
            "5 英寸按手册 127 mm × 24 dot/mm 换算，零偏移",
        )
    for page, name in [(6, "GAPDETECT"), (7, "BLINEDETECT"), (8, "AUTODETECT")]:
        for length, gap in [(1, 0), (_WORD, 16)]:
            yield _case(
                page,
                name + " <size>",
                [length, gap],
                f"{name} {length},{gap}",
                "单位纸长、零间距及十六位纸长序列化",
            )
    for n in (1, _WORD):
        yield _case(1, "SIZE <width>", ["dot", n], f"SIZE {n} dot", "仅指定宽度，单位前留空")
        yield _case(1, "SIZE", ["dot", n, n], f"SIZE {n} dot,{n} dot", "两轴独立标注 dot")
    yield _case(35, "LIMITFEED", ["dot", _WORD], f"LIMITFEED {_WORD} dot", "探测长度序列化")
    yield _case(
        35,
        "LIMITFEED <paper>",
        ["dot", _WORD, 16, 0],
        f"LIMITFEED {_WORD} dot,16 dot,0 dot",
        "预印纸带最小纸长，间隙为零",
    )
    yield _case(18, "REFERENCE", [_WORD, _WORD], f"REFERENCE {_WORD},{_WORD}", _ORIGINS[1][1])


def _linear():
    # p.58–59 list different legal ratios per family. Do not use an
    # arbitrary word-sized module width, even on word-sized coordinates.
    symbols = [
        *_symbols(),
        ("128", 1, 1, "abc"),
        ("128M", 1, 1, "!1051234"),
        ("EAN128", 1, 1, "101234"),
        ("EAN128M", 1, 1, "!105!102101234"),
    ]
    for sym, narrow, wide, value in symbols:
        if sym in ("11", "25", "CODA", "ITF14", "LOGMARS"):
            narrow, wide = 1, 2
        for pos, rule in _ORIGINS:
            height = pos or 1
            prefix = [pos, pos, sym, height, 0, 0, narrow, wide, ""]
            wire = f'BARCODE {pos},{pos},"{sym}",{height},0,0,{narrow},{wide},"{value}"'
            rule += f"，{sym} 窄宽比 {narrow}:{wide}，不输出可读文字"
            yield _case("54–63", "BARCODE " + sym, prefix[:2] + prefix[3:] + [value], wire, rule)
            yield _case("54–63", "BARCODE", prefix + [value], wire, rule)
            yield _case("54–63", "BARCODE <bytes>", prefix + [value.encode().hex()], wire, rule)
    for pos, rule in _ORIGINS:
        for code, digits in [
            ("RSS14", "1234567890"),
            ("RSS14T", "1234567890"),
            ("RSS14S", "1234567890"),
            ("RSS14SO", "1234567890"),
            ("RSSLIM", "1234567890"),
            ("RSSEXP", "1234567890"),
            ("EAN13", "123456789012"),
            ("EAN8", "1234567"),
            ("UPCA", "1234567890"),
            ("UPCE", "001220000456"),
            ("UCC128CCA", "1234567890"),
            ("UCC128CCC", "1234567890"),
        ]:
            data = digits + "|ABCDEFG"
            module, sep = (10, 2) if pos else (1, 1)
            columns = 22 if pos and code == "RSSEXP" else 2
            height = 500 if pos and code.startswith("UCC128") else 1
            extra = []
            if code == "RSSEXP":
                extra = [columns]
            elif code.startswith("UCC128"):
                extra = [height]
            field = f",{extra[0]}" if extra else ""
            wire = f'RSS {pos},{pos},"{code}",0,{module},{sep}{field},"{data}"'
            yield _case(
                "106–110",
                "RSS " + code,
                [pos, pos, 0, module, sep, *extra, data],
                wire,
                rule + "，模块宽度和分隔线端点",
            )
            yield _case(
                "106–110",
                "RSS",
                [pos, pos, code, 0, module, sep, columns, height, data],
                wire,
                rule + "，按复合码类别选用段宽或行高",
            )


def _draw():
    yield _case(43, "DISPLAY <colors>", [0xFFFFFF, 0], "DISPLAY 16777215,0", "白字黑底，RGB 转十进制")
    for x, rule in _ORIGINS:
        for page, command in [(52, "BAR"), (80, "ERASE"), (112, "REVERSE")]:
            width = 1 if x else _WORD
            yield _case(page, command, [x, x, width, 1], f"{command} {x},{x},{width},1", rule + "，单行矩形")
        for mode in range(3):
            raw = f"BITMAP {x},{x},1,1,{mode},".encode() + b"\x81\r\n"
            yield _case(67, "BITMAP", [x, x, 1, 1, mode, "81"], raw, rule + "，一行一字节")
        yield _case(72, "CIRCLE", [x, x, 1, 1], f"CIRCLE {x},{x},1,1", rule + "，单点直径")
        yield _case(73, "ELLIPSE", [x, x, 1, 1, 1], f"ELLIPSE {x},{x},1,1,1", rule + "，相等轴长")
        for page, ext in [(92, "BMP"), (94, "PCX"), (95, "PNG")]:
            yield _case(page, "PUT" + ext, [x, x, "L." + ext], f'PUT{ext} {x},{x},"L.{ext}"', rule)
        yield _case(92, "PUTBMP BPP", [x, x, "L.BMP", 8], f'PUTBMP {x},{x},"L.BMP",8', rule)
        for value in (60, 100):
            yield _case(
                92,
                "PUTBMP BPP CONTRAST",
                [x, x, "L.BMP", 8, value],
                f'PUTBMP {x},{x},"L.BMP",8,{value}',
                rule + "，灰度对比度建议区间端点",
            )
        yield _case(43, "DISPLAY <bmp>", [x, x, "L.BMP"], f'DISPLAY {x},{x},"L.BMP"', rule)
        for form, suffix in [("bar", []), ("frame", [1]), ("rounded", [1, 0])]:
            args = [x, x, 1, 1, *suffix]
            yield _case(
                43,
                f"DISPLAY <{form}>",
                args,
                "DISPLAY " + ",".join(map(str, args)),
                rule + "，单点尺寸与可选描边",
            )
        for n, kind in enumerate(["text", "rotate", "scale", "scale-xy", "align"]):
            fields = [0, 1, 1, 2][:n]
            options = "".join(f",{v}" for v in fields)
            yield _case(
                "43–44",
                f"DISPLAY <{kind}>",
                [x, x, "1", *fields, "AA"],
                f'DISPLAY {x},{x},"1"{options},"AA"',
                rule + "，依次延长选项",
            )
        for scale in (1, 10):
            for form, data, encoded in [
                ("TEXT", "A", '"A"'),
                ("TEXT <bytes>", "41", '"A"'),
                ("TEXT <expression>", "@HOUR", "@HOUR"),
            ]:
                yield _case(
                    "114–115",
                    form,
                    [x, x, "1", 0, scale, scale, "", data],
                    f'TEXT {x},{x},"1",0,{scale},{scale},{encoded}',
                    rule + "，点阵字倍率端点",
                )
            for form, data in [("BLOCK", "A"), ("BLOCK <bytes>", "41")]:
                size = 1 if scale == 1 else _WORD
                yield _case(
                    "118–119",
                    form,
                    [x, x, size, size, "1", 0, scale, scale, -1, 1, 1, data],
                    f'BLOCK {x},{x},{size},{size},"1",0,{scale},{scale},-1,1,1,"A"',
                    rule + "，单字符缩排，负行距",
                )
    for end in (1, _WORD):
        for y0, y1 in [(0, end), (end, 0)]:
            yield _case(
                113, "DIAGONAL", [0, y0, end, y1, 1], f"DIAGONAL 0,{y0},{end},{y1},1", "正负斜率的单点线宽"
            )
        yield _case(70, "BOX", [0, 0, end, end, 1], f"BOX 0,0,{end},{end},1", "方框终点")
        yield _case(
            70,
            "BOX RADIUS",
            [0, 0, end, end, 1, end // 2],
            f"BOX 0,0,{end},{end},1,{end // 2}",
            "圆角不超过边长一半",
        )


def _symbols_2d():
    for x, rule in _ORIGINS:
        eci = "999999" if x else "000000"
        yield _case(
            65,
            "TLC39",
            [x, x, 0, 1, 1, 2, 1, 1, eci, "AB123"],
            f'TLC39 {x},{x},0,1,1,2,1,1,"{eci},AB123"',
            rule + "，ECI 六位定长",
        )
        yield _case(74, "CODABLOCK", [x, x, 0, 1, 1, "AB"], f'CODABLOCK {x},{x},0,1,1,"AB"', rule)
        yield _case(
            90, "MPDF417", [x, x, 0, 1, 1, 0, "AB"], f'MPDF417 {x},{x},0,W1,H1,C0,"AB"', rule + "，自动列数"
        )
        yield _case(
            103, "RMQR", [x, x, "M", 1, 0, 0, "1"], f'RMQR {x},{x},M,1,0,0,"1"', rule + "，自动尺寸和单点模块"
        )
        service = "999" if x else "000"
        yield _case(
            81,
            "MAXICODE <postal>",
            [x, x, 3, service, 124, "H1A2B3", "BOX"],
            f'MAXICODE {x},{x},3,{service},124,"H1A2B3","BOX"',
            rule + "，三位服务类",
        )
        for binary in (False, True):
            suffix = " <bytes>" if binary else ""
            data = "4142" if binary else "AB"
            payload = "L2,AB" if binary else '"AB"'
            yield _case(81, "MAXICODE" + suffix, [x, x, 4, data], f"MAXICODE {x},{x},4,{payload}", rule)
            side = x or 200
            yield _case(
                "76–77",
                "DMATRIX" + suffix,
                [x, x, side, side, 126, 2, 0, 0, 12, 12, data],
                f'DMATRIX {x},{x},{side},{side},c126,x2,a0,12,12,"AB"',
                rule + "，方形 ECC200",
            )
            for ecc in "LMQH":
                region = x or 180
                yield _case(
                    "96–98",
                    "QRCODE" + suffix,
                    [x, x, ecc, 1, 0, 9, 2, 7, region, data],
                    f"QRCODE {x},{x},{ecc},1,A,0,J9,M2,S7,X{region},{payload}",
                    rule + "，J9 对齐及增强模型",
                )
                manual = "QRCODE <manual>" if binary else "QRCODE <manual quoted>"
                segment = "L4,N123" if binary else '"N123"'
                for width in (1, 10):
                    yield _case(
                        "96–98",
                        manual,
                        [x, x, ecc, width, 0, 0, "", "", 0, "N 123"],
                        f"QRCODE {x},{x},{ecc},{width},M,0,{segment}",
                        rule + "，手动数字段，省略可选项",
                    )
            for level, w, h, rows, cols in [(0, 2, 4, 90, 1), (8, 2, 4, 30, 30), (0, 9, 99, 3, 6)]:
                side = x or 2048
                args = [x, x, side, side, 0, 0, level, 1, 0, 0, 12, w, h, rows, cols, 0, data]
                wire = (
                    f"PDF417 {x},{x},{side},{side},0,P0,E{level},M1,U0,0,12,"
                    f"W{w},H{h},R{rows},C{cols},T0,{payload}"
                )
                yield _case("83–84", "PDF417" + suffix, args, wire, rule + "，纠错等级、模块和行高端点")
            for level in (0, 1, 99, 101, 104, 201, 232, 300):
                size = 20 if x else 1
                multi = 26 if level == 0 else 1
                text = "AB" * multi if level != 300 else "7"
                value = text.encode().hex() if binary else text
                tail = f"{len(text)},{text}" if binary else f'"{text}"'
                yield _case(
                    88,
                    "AZTEC" + suffix,
                    [x, x, 0, size, level, 0, 0, multi, 0, value],
                    f"AZTEC {x},{x},0,{size},{level},0,0,{multi},0,{tail}",
                    rule + "，纠错比例、Compact、Full-Range、Rune 分支和模块大小端点",
                )


def cases():
    yield from _controls()
    yield from _media()
    yield from _linear()
    yield from _draw()
    yield from _symbols_2d()
