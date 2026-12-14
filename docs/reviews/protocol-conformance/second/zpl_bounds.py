"""P1134473-11EN, Rev A. Independent ZPL boundary and omission witnesses.

All entries are offline byte assertions. Media-dependent dimensions use the
large-label scenario (^LL, p. 294). File and tag capacities, printer effects,
rasterization and execution of privileged settings are outside these tests.
No field export, catalogue, production implementation or observation is read.
"""

from itertools import product

from tool.conformance.second.zpl import _case, _fields


def _labels():
    # Font 0 is scalable. Page 60 says 10..32000, unlike ^CF (p.154).
    yield _case(
        "60,104",
        "^A",
        ["E", "N", "0", "0"],
        "^AEN,0,0",
        "第 104 页字段数据前的位图字体双零例，与可缩放字体规则分开",
    )
    yield _fields(
        "62–63,104,595–596",
        "^A@",
        ["N", "0", "0", "B:CYRI_UB.FNT"],
        "位图字体显式双零的兼容编码探测，命名字体章节未承诺零值的渲染行为",
    )
    for h, w in [("10", "32000"), ("32000", "10"), ("32000", "")]:
        yield _case(60, "^A", ["0", "N", h, w], f"^A0N,{h},{w}".rstrip(","), "可缩放字体尺寸端点或继承宽度")
        yield _fields(62, "^A@", ["N", h, w, "E:ROMAN.TTF"], "外部可缩放字体，保留文件前空位")
    for dims in [["32000", "0"], ["32000", ""], ["0", "0"]]:
        yield _fields(154, "^CF", ["0", *dims], "默认字体尺寸，显式零与省略分开")
    for h, w in [("0", "32000"), ("32000", "0")]:
        yield _fields(217, "^GS", ["N", h, w], "图形符号高宽反向取端点")
    yield _fields("155–157", "^CI <remap>", ["0", "65,97,66,98"], "x.14 起字符集 0 可重映射")
    for kb in ("1", "9999"):
        yield _fields(163, "^CO", ["Y", kb, "0"], "启用字符缓存，附加空间以 KB 计")
    for n in ("0", "9999"):
        yield _case(200, "^FN <prompt>", [n, "Part 1"], f'^FN{n}"Part 1"', "字段号与提示之间无逗号")
    for page, form in [(201, "^FO <align>"), (205, "^FT <align>")]:
        for x, y in product(("0", "32000", ""), repeat=2):
            yield _fields(page, form, [x, y, "1"], "显式右对齐，单独继承横纵坐标或写入端点")
    for direction in "HVR":
        for gap in ("", "0"):
            yield _fields(202, "^FP", [direction, gap], "省略或显式指定零附加字符间距")
    for fields in [["0", "1", "0", "L", "0"], ["32000", "9999", "0", "R", "9999"]]:
        yield _fields("186,294", "^FB", fields, "行数与悬挂缩进端点，零宽不显示文字")
    for x, y in product(("0", "32000", ""), repeat=2):
        if (x, y) == ("32000", "0"):  # Existing independent witness.
            continue
        yield _fields(293, "^LH", [x, y], "标签原点，省略一轴或两轴")
    for size in ("1", "32000"):
        yield _fields(294, "^LL", [size, "Y"], "适用全部介质，实际长度受机型限制")
        yield _fields("294,356", "^TB", ["N", size, size], "单点与大幅标签文字块，限编码")
    yield _fields(329, "^PW", ["32000"], "大幅标签打印宽度，限编码")
    for length in ("300", "32000"):
        yield _fields("294,304", "^ML", [length], "150 dpi 的两倍与大幅标签长度，限编码")


def _barcodes():
    # Each entry fixes the command-specific position of the bar height.
    for direction, height in product("NRIB", ("1", "32000")):
        for page, form, options in [
            (66, "^B1", ["Y", height, "Y", "N"]),
            (68, "^B2", [height, "Y", "N", "N"]),
            (70, "^B3", ["N", height, "Y", "N"]),
            ("74–75", "^B4", [height, "B", "A"]),
            (83, "^B8", [height, "N", "N"]),
            (85, "^B9", [height, "Y", "N", "Y"]),
            (87, "^BA", [height, "Y", "N", "N"]),
            ("94–95", "^BC", [height, "Y", "N", "N", "A"]),
            (109, "^BE", [height, "N", "N"]),
            (114, "^BI", [height, "Y", "N"]),
            (116, "^BJ", [height, "Y", "N"]),
            (118, "^BK", ["N", height, "Y", "N", "A", "D"]),
            (120, "^BL", [height, "N"]),
            (122, "^BM", ["B", height, "Y", "N", "Y"]),
            (137, "^BS", [height, "Y", "N"]),
            (150, "^BZ", [height, "Y", "N", "0"]),
        ]:
            note = "Code 49 行高，受标签高度限制" if form == "^B4" else "条码高度 1 至 32000 点"
            yield _fields(page, form, [direction, *options], note + "，方向 " + direction)
        # ^BP calls h a dot height but prints a Y/N table for it (p.126).
        # Exercise the documented numeric syntax, without claiming a firmware range.
        yield _fields(
            "126–127",
            "^BP",
            [direction, "N", height, "Y", "N"],
            "按点数编码 Plessey 高度，参数表误列为开关，限数值兼容探测",
        )
        for level in ("0", "1", "8"):
            yield _fields(
                "79–80",
                "^B7",
                [direction, height, level, "30", "30", "N"],
                "PDF417 行高受介质限制，默认检错 0 与纠错 1、8，行列乘积 900",
            )
    for h in ("1", "9999"):
        yield _fields(78, "^B5", ["N", h, "Y", "N"], "PLANET 条高")
        yield _fields(142, "^BU", ["N", h, "Y", "N", "Y"], "UPC-A 条高")
    for h in ("2", "32000"):
        yield _fields("90–91", "^BB", ["N", h, "N", "12", "3", "A"], "CODABLOCK A 行高倍数")
    for page, command in [("64–65", "^B0"), ("124–125", "^BO")]:
        for scale, count in product(("1", "10"), ("1", "26")):
            yield _fields(
                page,
                command,
                ["N", scale, "N", "0", "N", count, "Z" * 24],
                "Aztec 模块倍率与追加数量两端，24 字符标识",
            )
    for scale, model in product(("1", "100"), ("1", "2")):
        yield _fields(128, "^BQ", ["N", model, scale, "M", "7"], "两种 QR 型号的倍率端点")
    for kind in range(1, 13):
        for scale, sep, height in [("1", "1", "1"), ("10", "2", "32000")]:
            h = height if kind in (11, 12) else ""
            segment = ("2" if scale == "1" else "22") if kind == 6 else ""
            yield _fields(
                135,
                "^BR",
                ["N", str(kind), scale, sep, h, segment],
                "GS1 DataBar 型号，只有 11、12 设线性条高，只有 6 设段宽",
            )
    for scale, ratio in product(("1", "10"), ("2", "3", "2.0", "3.0")):
        height, rows = ("1", "1") if scale == "1" else ("9999", "255")
        yield _fields(
            140, "^BT", ["N", scale, ratio, height, scale, rows], "TLC39 的 Code 39 比例、主码高度与副码行高"
        )
        default = "1" if scale == "1" else "32000"
        yield _fields(148, "^BY", [scale, ratio, default], "模块宽度与比例端点，默认高度以点计")
    for module in ("", "0", "1", "32000"):
        for size in ("0", "10", "144"):
            yield _fields(
                "144–146",
                "^BX",
                ["N", module, "200", size, size, "", "!", "1"],
                "ECC 200，继承或指定模块，自动或偶数方形尺寸，限编码",
            )
        for legacy in ("0", "1", "6"):
            yield _fields(
                "144–146",
                "^BX",
                ["N", module, "140", "19", "19", legacy, "", ""],
                "旧式 ECC 的格式编号，表头 0..6，正文详述 1..6",
            )


def _graphics():
    for w, h, t, rounding in [
        ("32000", "32000", "32000", "0"),
        ("0", "32000", "1", ""),
        ("32000", "0", "1", ""),
        ("", "", "9", "0"),
        ("", "20", "", ""),
        ("22", "", "", "0"),
        ("", "", "", ""),
    ]:
        yield _fields(
            "210–211", "^GB", [w, h, t, "B", rounding], "宽高未指定时继承厚度，零尺寸按横线或竖线示例"
        )
    for diameter, stroke in [("3", "1"), ("3", "2"), ("4095", "4095")]:
        yield _fields(212, "^GC", [diameter, stroke, "B"], "圆形，1 是缺省厚度，2 是列明下界")
        yield _fields(214, "^GE", [diameter, diameter, stroke, "B"], "椭圆，1 是缺省厚度，2 是列明下界")
    for dimension, thickness in [("3", "1"), ("32000", "32000")]:
        yield _fields(213, "^GD", [dimension, dimension, thickness, "W", "R"], "斜线外接框和线宽端点")
    yield _fields(373, "^XG", ["R:EDGE.GRF", "10", ""], "仅指定水平十倍，垂直沿用一倍")

    # A single 1x1 glyph occupies one byte after padding. The font header
    # specifies maxima, distinct from the actual dimensions of this glyph.
    glyph = "#0041.1.1.0.0.1.80"
    for n in ("1", "32000"):
        yield _case(
            "170–171",
            "~DB",
            ["R:DOT.FNT", n, n, n, n, "LAB", "HEX", glyph],
            f"~DBR:DOT.FNT,N,{n},{n},{n},{n},1,LAB,{glyph}",
            "单字模字库的四个尺寸声明",
        )
    # One complete row, including at the largest ^GF byte count. Do not
    # shorten the input data to fake testing a large row length.
    for n in (1, 99999):
        row = b"\xa5" * n
        hex_row, width = "A5" * n, str(n)
        rule = "单行完整载荷，行字节数等于总字节数"
        yield _case(215, "^GF", [width, "HEX", hex_row], f"^GFA,{n},{n},{n}," + hex_row, rule)
        yield _case(215, "^GF <binary>", [width, hex_row], f"^GFB,{n},{n},{n},".encode() + row, rule)
        yield _case(
            "175–176", "~DG", ["R:EDGE.GRF", width, "HEX", hex_row], f"~DGR:EDGE.GRF,{n},{n}," + hex_row, rule
        )
        yield _case(
            "181–183",
            "~DY <raster>",
            ["R:FULL.GRF", width, "HEX", hex_row],
            f"~DYR:FULL.GRF,A,G,{n},{n}," + hex_row,
            rule,
        )
        # Like the other independent compressed fixtures, these assert
        # only the envelope, never that the opaque bytes decompress.
        note = "预压缩二进制封装，区分传输长度与声明的展开长度，未断言解压"
        yield _case(
            215, "^GF <compressed>", [width, width, "A5"], f"^GFC,1,{n},{n},".encode() + b"\xa5", note
        )
        yield _case(
            "181–183",
            "~DY <ar>",
            ["R:OPAQUE.GRF", width, width, "A5"],
            f"~DYR:OPAQUE.GRF,C,G,{n},{n},".encode() + b"\xa5",
            note,
        )

    # Declared uncompressed length only. Do not allocate an expanded image.
    length = (1 << 31) - 1
    yield _case(
        "181–183",
        "~DY <ar>",
        ["R:DECL.GRF", "1", str(length), "A5"],
        f"~DYR:DECL.GRF,C,G,{length},1,".encode() + b"\xa5",
        "有符号整型声明长度的编码探测，非手册容量上限，未验证解压",
    )


def _host():
    for field, count, mode in product(("0", "9999"), ("1", "256"), "FL"):
        yield _fields(
            239,
            "^HV",
            [field, count, "A", "Z", mode],
            "回传字段号、定长与响应频率",
            reply=f"verification/[65]/[90]/{count}/{'true' if mode == 'L' else 'false'}",
        )
    for field, count in product(("", "0", "9999"), ("", "1", "256")):
        yield _case(
            "193,239",
            "^HV <binary>",
            [field, count, "01", "04", "F"],
            f"^FH_^HV{field},{count},_01,_04,F",
            "二进制首尾标记，缺省回传长度 64",
            reply=f"verification/[1]/[4]/{count or '64'}/false",
        )
    for dest in "AB":
        yield _fields(
            "352–353", "^SX", ["A", dest, "Y", "Y", "", ""], "串并口告警仅指定四项，省略目的地址与端口"
        )
    for port in ("", "0", "65535"):
        yield _fields(
            "352–353",
            "^SX",
            ["B", "D", "Y", "N", "192.0.2.58", port],
            "TCP 路由使用文档示例网段，端口边界及缺省",
        )


def _devices():
    for interval, life in [("0", "0"), ("1", "100"), ("16", "3500000")]:
        yield _fields(
            "259–262",
            "^JH",
            ["E", "9999", "N", "1", "N", "E", interval, "N", life, "N"],
            "每卷标签数、清洁间隔与寿命预警端点，型号支持范围不同",
        )
    for n, point in [("0", "0"), ("9999", "9999")]:
        yield _case(
            277,
            "^JT <range>",
            [n, "Y", point, point],
            f"^JT{n.zfill(4)},Y,{point},{point}",
            "间隔四位，首末元件同号",
        )
        yield _case(287, "^KP <level>", [n, "1"], f"^KP{n.zfill(4)},1", "面板参数固定四位，仅测试编码")
    yield _case(399, "^WP", ["9999", "0"], "^WP9999,0000", "面板无线参数定长，左补零")
    for cut, margin, action, timeout, loop in [
        ("0", "2", "0", "0", "0"),
        ("10", "5", "1", "1", "3"),
        ("60", "9", "2", "300", "1023"),
    ]:
        yield _fields(
            "288–289", "^KV", [cut, margin, action, timeout, loop], "KR403 全切与部分切纸，直出与环长区间"
        )
    yield _fields(320, "~PM", ["TESTONLY", ""], "模拟标识和空可选次数，仅作离线编码")
    for interval, copies in product(("0", "1", "99999999"), ("0", "99999999")):
        yield _fields(
            324, "^PQ", ["99999999", interval, copies, "N", "Y"], "显式无暂停、暂停间隔与序列号复印数两端"
        )
    for amount in ("0", "30"):
        yield _fields(333, "~SD <decimal>", [amount], "十分位浓度的整值端点")
    for step in ("-999999999999", "999999999999", ""):
        yield _case(
            341, "^SN", ["BOX123", step, "Y"], f"^FH_^SNBOX123,{step},Y", "十二位数增减量，留空时默认递增一"
        )
    # Test individual offset omissions as well as all combinations of
    # default and explicitly specified components on both clock sets.
    for clock, value in product(("2", "3"), ("-32000", "32000")):
        for offset in product((value, ""), repeat=6):
            if not any(offset) and value == "32000":
                continue
            yield _fields(343, "^SO", [clock, *offset], "六项时间偏移独立缺省，内部空位保留")
    for fields in [
        ["000", "000", "000", "0001", "000", "000", "000", "000", "000"],
        ["100", "100", "100", "32000", "255", "255", "100", "100", "255"],
    ]:
        yield _fields(349, "^SS", fields, "读数和 LED 三位，标签点行至少四位")
    for supplied in product((True, False), repeat=6):
        parts = ("01", "01", "1998", "00", "00", "00")
        args = [v if enabled else "" for v, enabled in zip(parts, supplied)]
        yield _fields(351, "^ST", [*args, "M"], "24 小时制，按字段独立继承设备当前日期时间")


def _rfid():
    for begin, end in product(("", "0", "30"), repeat=2):
        if (begin, end) == ("30", "0"):
            continue
        yield _fields(
            "415–417",
            "^HR <range>",
            ["LOW", "HIGH", "B5", "F15", "A", begin, end, "A1", "A1"],
            "单天线自动校准的功率上下界及内部省略",
            reply="calibration/LOW/HIGH",
        )
    for length, parts in [("1", "1"), ("1024", ",".join(["64"] * 16)), ("", "")]:
        yield _fields(424, "^RB", [length, parts], "分区总长为各段之和，最多十六段，空值继承")
    for start, count in [("65535", "1"), ("0", "65536")]:
        yield _case(
            "431–432",
            "^RLB",
            [start, count],
            f"^RLB,{start},{count}",
            "假设十六位区段索引的十进制序列化，不推断芯片容量，仅离线检查",
        )
    for void_length, retries in product(("0", "32000"), ("1", "10")):
        args = ["8", "F0", void_length, retries, "N", "S", ""]
        yield _fields("434–437", "^RS", args, "作废长度以标签长度为限，尝试次数 1 至 10")


def cases():
    yield from _labels()
    yield from _barcodes()
    yield from _graphics()
    yield from _host()
    yield from _devices()
    yield from _rfid()
