"""Independent TSPL 3.0 limit witnesses. No observation, SDK or catalogue imports.

Tables are referenced by printed page. Tests never connect to a printer.
SDK-only checks are labelled explicitly, separate from vendor syntax.
"""

from tool.conformance.second.tspl import _case
from tool.conformance.second.tspl_more import _symbols


WORD = (1 << 16) - 1
PROBE = "仅验证十进制编码，不主张机型能够容纳此尺寸"


def _bar(symbol, value, narrow, wide, note, *, valid=True):
    # Keep label data, orientation and start position fixed within a family.
    rest = [48, 1, 0, narrow, wide, ""]
    prefix = [17, 19, symbol, *rest]
    wire = f'BARCODE 17,19,"{symbol}",48,1,0,{narrow},{wide},"{value}"' if valid else None
    why = f"{symbol} {narrow}:{wide}，{note}"
    yield _case("54–63", "BARCODE " + symbol, [17, 19, *rest, value], wire, why)
    yield _case("54–63", "BARCODE", [*prefix, value], wire, why)
    yield _case("54–63", "BARCODE <bytes>", [*prefix, value.encode().hex()], wire, why)


def _linear():
    # V marks verified against the five PDF columns on pp.54–55. Page 59
    # gives a narrower matrix for MSI, MSIC and PLESSEY. Use the intersection
    # here and leave the disagreement open in the accompanying assessment.
    payload = {symbol: value for symbol, _, _, value in _symbols()}
    payload.update(
        {
            "128": "012345",
            "128M": "!1051234",
            "EAN128": "101234",
            "EAN128M": "!105!102101234",
            "CODE49": "1234567890",
            "PLANET": "12345678901",
        }
    )
    families = [
        ("128 EAN128 EAN128M", [(1, 1), (10, 10)], (1, 2)),
        (
            "EAN13 EAN13+2 EAN13+5 EAN8 EAN8+2 EAN8+5 EAN14 UPCA UPCA+2 UPCA+5 "
            "UPCE UPCE+2 UPCE+5 UPA+5 UPE+5",
            [(1, 1), (8, 8)],
            (1, 2),
        ),
        ("POST", [(1, 1)], (1, 2)),
        ("CPOST", [(3, 7)], (3, 1)),
        (
            "11 25 25C 25I 25S 39 39C CODA ITF14",
            [(1, 2), (1, 3), (2, 5), (10, 20), (10, 30), (10, 25)],
            (1, 1),
        ),
        ("93 MSI MSIC PLESSEY", [(1, 3), (10, 30)], (1, 1)),
        ("128M CODE49 PLANET", [(1, 1), (2, 2)], (1, 2)),
        ("DPI DPL TELEPEN TELEPENN LOGMARS", [(1, 2), (1, 3), (2, 5)], (1, 1)),
    ]
    for family, pairs, bad in families:
        for sym in family.split():
            for a, b in pairs:
                yield from _bar(sym, payload[sym], a, b, "手册支持的比例与列明的倍率或单位比例")
            yield from _bar(sym, payload[sym], *bad, "手册表不支持的比例，不按设备容量拒绝", valid=False)
    # ^39S appears only in the Code 39 description, not the five-column matrix.
    yield from _bar("39S", payload["39S"], 1, 3, "Code 39 标准字符集的兼容输入")
    yield from _bar("CPOST", payload["CPOST"], 1, 7, "中国邮政码只支持 3:7", valid=False)


def _syntax():
    for sep in ",;":
        yield _case(
            208,
            "INPUT",
            ["CODE 39", 0, sep, "C39$"],
            f'INPUT "CODE 39"{sep}C39$',
            "结构化长度零表示省略，手册示例不含长度",
        )
    for suffix, data in [("", "AB"), (" <bytes>", "4142")]:
        for c, module, shape, dim, options in [
            (0, 0, "", 0, ""),
            (0, 6, "", 0, "x6,"),
            (0, 8, "", 18, "x8,18,18,"),
            (126, 0, 1, 0, "c126,a1,"),
            (255, 2, 0, 12, "c255,x2,a0,12,12,"),
        ]:
            args = [10, 110, 400, 400, c, module, 0, shape, dim, dim, data]
            if c == 255 or (suffix and not c):
                note = "转义标识须为可见 ASCII" if c else "原始字节入口须指定转义字符"
                yield _case("76–78", "DMATRIX" + suffix, args, None, "仅 SDK 约束，" + note)
                args = [*args[:4], 126, *args[5:]]
                options = "c126," + options.removeprefix("c255,")
            yield _case(
                "76–78",
                "DMATRIX" + suffix,
                args,
                f'DMATRIX 10,110,400,400,{options}"AB"',
                "显式 c126 或文本省略转义标识，模块、行列为零时省略",
            )
        for x, y, count, visible in [(0, 0, 0, ""), (WORD, WORD, 2048, f"U{WORD},{WORD},2048,")]:
            args = [50, 50, 900, 600, 0, 1, 4, 1, x, y, count, 4, 4, 40, 4, 0, data]
            body = "L2,AB" if suffix else '"AB"'
            yield _case(
                "83–86",
                "PDF417" + suffix,
                args,
                f"PDF417 50,50,900,600,0,P1,E4,M1,{visible}W4,H4,R40,C4,T0,{body}",
                "省略 U 组或指定可读文本位置和每行字数，2048 不推断为 U 上限",
            )
        for space in (-WORD, WORD):
            yield _case(
                "118–119",
                "BLOCK" + suffix,
                [0, 0, 300, 150, "1", 0, 1, 1, space, 1, 0, data],
                f'BLOCK 0,0,300,150,"1",0,1,1,{space},1,0,"AB"',
                "有符号行距，" + PROBE,
            )
    for label, segment in [("manual", "L4,N123"), ("manual quoted", '"N123"')]:
        yield _case(
            "96–98",
            "QRCODE <" + label + ">",
            [9, 7, "M", 3, 0, 1, 2, 7, WORD, "N 123"],
            f"QRCODE 9,7,M,3,M,0,J1,M2,S7,X{WORD},{segment}",
            "手动数字段和最大区域，" + PROBE,
        )
    for country in ("000", "999"):
        yield _case(
            81,
            "MAXICODE <postal>",
            [5, 8, 3, "001", country, "A1B2C3", "BOX"],
            f'MAXICODE 5,8,3,001,{country},"A1B2C3","BOX"',
            "非 840 的三位国家代码，限字面语法，不表示实际存在的目的地",
        )


def _geometry():
    for width, height in [(1, WORD), (WORD, 1)]:
        bits = b"\x81" * (width * height)
        wire = f"BITMAP 5,7,{width},{height},0,".encode() + bits + b"\r\n"
        yield _case(
            "67–69",
            "BITMAP",
            [5, 7, width, height, 0, bits.hex()],
            wire,
            "一字节宽或单行，实际给足宽乘高字节，" + PROBE,
        )
    for page, name in [(52, "BAR"), (80, "ERASE"), (112, "REVERSE")]:
        yield _case(page, name, [0, 0, 1, WORD], f"{name} 0,0,1,{WORD}", "单点宽竖条，" + PROBE)
    yield _case(
        113, "DIAGONAL", [WORD, 0, 0, WORD, 1], f"DIAGONAL {WORD},0,0,{WORD},1", "从右上到左下，" + PROBE
    )
    for page, name, values in [
        (72, "CIRCLE", [0, 0, WORD, 1]),
        (73, "ELLIPSE", [0, 0, WORD, WORD, 1]),
        (113, "DIAGONAL", [0, 0, WORD, WORD, WORD]),
        (43, "DISPLAY <bar>", [0, 0, WORD, WORD]),
        (43, "DISPLAY <frame>", [0, 0, WORD, WORD, 1]),
        (43, "DISPLAY <rounded>", [0, 0, WORD, WORD, 1, WORD // 2]),
    ]:
        wire = name.split()[0] + " " + ",".join(map(str, values))
        yield _case(page, name, values, wire, PROBE)
    for label, scale in [("scale", [255]), ("scale-xy", [255, 255]), ("align", [255, 255, 2])]:
        option = ",".join(map(str, scale))
        yield _case(
            "43–44",
            f"DISPLAY <{label}>",
            [2, 4, "1", 0, *scale, "A"],
            f'DISPLAY 2,4,"1",0,{option},"A"',
            "LCD 文字倍率，" + PROBE,
        )
    for contrast in (0, 255):
        yield _case(
            92,
            "PUTBMP BPP CONTRAST",
            [2, 5, "T.BMP", 8, contrast],
            f'PUTBMP 2,5,"T.BMP",8,{contrast}',
            "超出建议区间 60..100，仅测八位表示",
        )
    for page, name in [(6, "GAPDETECT"), (7, "BLINEDETECT"), (8, "AUTODETECT")]:
        yield _case(page, name + " <size>", [WORD, WORD], None, "仅 SDK 约束，标记不能占满整张纸")
        yield _case(
            page,
            name + " <size>",
            [WORD, WORD - 1],
            f"{name} {WORD},{WORD - 1}",
            "仅 SDK 约束，保留一点纸长，" + PROBE,
        )
    for page, name in [(3, "GAP"), (9, "BLINE")]:
        yield _case(
            page, name, ["dot", 16, WORD], f"{name} 16 dot,{WORD} dot", "假定介质长度等于偏移量，" + PROBE
        )
    for minimum, gap in [(WORD, 0), (0, WORD)]:
        yield _case(
            35,
            "LIMITFEED <paper>",
            ["dot", WORD, minimum, gap],
            f"LIMITFEED {WORD} dot,{minimum} dot,{gap} dot",
            "校准参数，" + PROBE,
        )
    yield _case(
        "380,395",
        "RFID POSITION",
        ["dot", WORD],
        f"RFID POSITION {WORD} dot",
        "标签起点至嵌体距离，" + PROBE,
    )


def cases():
    yield from _linear()
    yield from _syntax()
    yield from _geometry()
