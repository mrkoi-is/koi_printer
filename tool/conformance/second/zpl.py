"""ZPL II manual P1134473-11EN Rev A. No SDK, generated fixture or catalog inputs."""

import base64
import binascii
import itertools
import struct
import zlib


def _case(page, form, args, expected, rule, **checks):
    if isinstance(expected, str):
        expected = expected.encode("ascii")
    return dict(page=str(page), form=form, args=args, expected=expected, rule=rule, **checks)


def _fields(page, form, fields, rule, **checks):
    """Standard ZPL positional comma grammar. Retain blank internal slots."""
    return _case(page, form, fields, form.split()[0] + ",".join(fields).rstrip(","), rule, **checks)


def _options(page, form, values, rule, **checks):
    for value in values:
        yield _fields(page, form, [str(value)], f"{rule}，取值 {value}", **checks)


def _omissions(page, form, values, rule):
    """Only for independent optional fields. Exercise fixed and abbreviated lists."""
    for mask in itertools.product((True, False), repeat=len(values)):
        args = [v if included else "" for v, included in zip(values, mask)]
        omissions = ",".join(str(i + 1) for i, b in enumerate(mask) if not b)
        label = f"{rule}，省略位置 {omissions or '无'}"
        yield _fields(page, form, args, label)
        if not args[-1]:
            abbreviated = args[:]
            while abbreviated and not abbreviated[-1]:
                abbreviated.pop()
            yield _fields(page, form, abbreviated, label + "，省略末尾形参")


def _bounds(page, form, args, slot, low, high, rule):
    for value, valid in ((low - 1, False), (low, True), (high, True), (high + 1, False)):
        sample = args[:]
        sample[slot] = str(value)
        label = f"{rule}，第 {slot + 1} 位 {value}，范围 {low}–{high}"
        if valid:
            yield _fields(page, form, sample, label)
        else:
            yield _case(page, form, sample, None, label + "，越界拒绝")


def _barcodes():
    yield _case(60, "^A", ["0", "R", "60", "30"], "^A0R,60,30", "字体编号紧接方向")
    yield _case(60, "^A", ["H", "", "", "35"], "^AH,,35", "使用 ^FW 方向并只指定宽度")
    yield _case(60, "^A", ["B"], "^AB", "沿用方向及字体尺寸")
    yield from _omissions(
        62, "^A@", ["I", "34", "16", "E:ARABIC.TTF"], "按文件选择字体，省略文件沿用上次选择"
    )
    for page, form, pattern, title in (
        ("64–65", "^B0", "R,7,N,103,Y,5,RUN", "Aztec 紧凑层"),
        (66, "^B1", "B,N,34,Y,N", "Code 11 双校验"),
        (68, "^B2", "I,186,Y,N,Y", "交插二五码，参数表至 e"),
        (70, "^B3", "R,Y,90,N,Y", "Code 39 模 43 校验"),
        (74, "^B4", "B,51,A,4", "Code 49 解释行与起始模式"),
        (78, "^B5", "R,548,Y,N", "PLANET 解释行"),
        ("79–80", "^B7", "I,5,4,6,18,Y", "PDF417 行列与截断"),
        (83, "^B8", "R,87,Y,Y", "EAN 8 解释行"),
        (85, "^B9", "B,54,Y,N,Y", "UPC-E 参数表含方向"),
        (87, "^BA", "I,65,N,Y,N", "Code 93 解释行与校验"),
        ("90–91", "^BB", "R,7,Y,24,4,E", "CODABLOCK 校验及行列模式"),
        ("94–95", "^BC", "R,121,N,Y,N,A", "Code 128 高度继承与自动模式"),
        (106, "^BD", "5,1,4", "MaxiCode 分段默认从 1 开始"),
        (109, "^BE", "B,233,N,Y", "EAN 13 解释行"),
        (111, "^BF", "I,43,26", "MicroPDF417 行高与模式"),
        (114, "^BI", "R,62,N,Y", "工业二五码"),
        (116, "^BJ", "I,20,Y,N", "标准二五码"),
        (118, "^BK", "R,N,66,Y,N,C,D", "Codabar 起始终止字符"),
        (120, "^BL", "B,130,Y", "LOGMARS 解释行位置"),
        (122, "^BM", "I,D,89,Y,N,Y", "MSI 校验组合与显示"),
        ("124–125", "^BO", "I,9,Y,228,N,15,PLAN", "Aztec 全尺寸层"),
        (126, "^BP", "R,Y,44,N,Y", "Plessey 高度取数值点数"),
        (128, "^BQ", "N,2,8,H,5", "QR 模型、模块与掩码"),
        (135, "^BR", "I,6,3,2,73,12", "GS1 DataBar 线性部分与偶数分段"),
        (137, "^BS", "R,145,Y,N", "UPC/EAN 附加码"),
        (140, "^BT", "I,3,2.7,63,4,6", "TLC39 主码及 MicroPDF417 副码"),
        (142, "^BU", "R,92,Y,N,Y", "UPC-A 解释行及校验"),
        (148, "^BY", "4,2.6,92", "条码宽度、宽窄比例及默认高度"),
        (150, "^BZ", "I,79,N,Y,3", "USPS Intelligent Mail"),
    ):
        yield from _omissions(page, form, pattern.split(","), title)
    for page, form in ((64, "^B0"), (124, "^BO")):
        levels = ["0"] + [f"{v:02}" for v in range(1, 100)]
        levels.extend(str(v) for v in (*range(101, 105), *range(201, 233), 300))
        for level in levels:
            yield _fields(page, form, ["N", "2", "N", level], f"Aztec 纠错或层级代号 {level}")
        for level in ("00", "100", "105", "200", "233", "301"):
            yield _case(page, form, ["N", "2", "N", level], None, f"未定义的 Aztec 层级 {level}")
        yield from _bounds(page, form, ["N", "3"], 1, 1, 10, "放大倍数")
        yield from _bounds(page, form, ["N", "3", "N", "0", "N", "2"], 5, 1, 26, "结构追加符号数")
    for page, form, pattern, slot, low, high, name in (
        (66, "^B1", "N,Y,60", 2, 1, 32000, "高度"),
        (78, "^B5", "I,60", 1, 1, 9999, "高度"),
        ("79–80", "^B7", "B,3,2", 2, 0, 8, "安全等级"),
        ("79–80", "^B7", "B,3,1,8,20", 3, 1, 30, "列数"),
        ("79–80", "^B7", "I,4,0,4,20", 4, 3, 90, "行数"),
        (90, "^BB", "N,5", 1, 2, 32000, "行高"),
        (90, "^BB", "R,5,N,7,4,A", 3, 2, 62, "每行字符"),
        (91, "^BB", "N,4,Y,10,3,A", 4, 1, 22, "模式 A 行数"),
        (91, "^BB", "I,6,Y,11,3,F", 4, 2, 4, "模式 F 行数"),
        (91, "^BB", "I,6,Y,11,3,E", 4, 2, 4, "模式 E 行数"),
        (106, "^BD", "3,2,7", 0, 2, 6, "模式"),
        (106, "^BD", "4,2,8", 1, 1, 8, "分段序号"),
        (106, "^BD", "5,1,8", 2, 1, 8, "分段总数"),
        (111, "^BF", "N,24,8", 1, 1, 9999, "行高"),
        (111, "^BF", "B,15,9", 2, 0, 33, "模式"),
        (128, "^BQ", "N,2,9,L", 2, 1, 100, "模块宽度"),
        (128, "^BQ", "N,2,3,L,5", 4, 0, 7, "掩码"),
        (135, "^BR", "N,3", 1, 1, 12, "码制"),
        (135, "^BR", "N,4,5", 2, 1, 10, "放大倍数"),
        (135, "^BR", "N,4,3,1", 3, 1, 2, "分隔条高度"),
        (140, "^BT", "N,4,2.5,98,3,2", 5, 1, 255, "副码行高"),
        (142, "^BU", "I,53", 1, 1, 9999, "高度"),
        (150, "^BZ", "R,38", 1, 1, 32000, "高度"),
    ):
        yield from _bounds(page, form, pattern.split(","), slot, low, high, name)
    yield _case(79, "^B7", ["N", "6", "1", "30", "31"], None, "行列乘积超过 928")
    yield _case(106, "^BD", ["3", "5", "4"], None, "序号大于分段总数")
    yield _case(135, "^BR", ["N", "6", "2", "1", "70", "11"], None, "Expanded 分段数须为偶数")
    yield _case(150, "^BZ", ["N", "61", "Y", "N", "2"], None, "邮政类型 2 保留")
    for level in ("0", "50", "80", "100", "140"):
        for dimension in ("9", "49", "10", "51"):
            args = ["I", "2", level, dimension, dimension]
            if dimension in ("9", "49"):
                yield _fields("144–145", "^BX", args, f"ECC {level} 旧式方形尺寸 {dimension}")
            else:
                yield _case("144–145", "^BX", args, None, f"ECC {level} 尺寸须为 9–49 奇数")
    for text, note in (
        ("N,10,200", "ECC 200 自动尺寸，省略转义符"),
        ("N,10,200,,,,,2", "ECC 200 矩形，省略转义符"),
        ("I,3,200,,,,!,1", "ECC 200 指定转义字符与正方形"),
        (",2,200,,,,~", "ECC 200 显式波浪号"),
        ("B,8,140,19,19,6", "旧式 8 位数据"),
        (",6", "沿用方向，省略 ECC"),
    ):
        yield _fields("144–146", "^BX", text.split(","), note)


def _syntax():
    for prefix in "^~":
        for page, cmd, field, value in (
            (152, "CC", "formatPrefix", 33),
            (153, "CD", "delimiter", 58),
            (166, "CT", "controlPrefix", 35),
        ):
            form = prefix + cmd
            for number in (0, 31, value, 127):
                yield _case(
                    page,
                    form,
                    [f"{number:02X}"],
                    form + chr(number),
                    f"按 ASCII 字节 {number} 更新 {field}",
                    after={field: number},
                    reply=None,
                )
            custom = dict(formatPrefix=47, controlPrefix=43, delimiter=59)
            yield _case(
                page,
                form,
                [f"{value:02X}"],
                ("/" if prefix == "^" else "+") + cmd + chr(value),
                f"按已有语法修改 {field}，其他状态不变",
                state=custom,
                after={field: value},
            )
            yield _case(page, form, ["80"], None, "超出 ASCII 范围")
            for key, byte in (("formatPrefix", "5E"), ("controlPrefix", "7E"), ("delimiter", "2C")):
                if key != field:
                    yield _case("152–153,166", form, [byte], None, f"与现有 {key} 冲突")
    custom = dict(formatPrefix=47, controlPrefix=43, delimiter=59)
    yield _case(
        "152–153,201", "^FO", ["75", "80"], "/FO75;80", "自定义格式前缀和分隔符", state=custom, after={}
    )
    yield _case(
        "166,233", "~HS", [], "+HS", "自定义控制前缀后请求状态", state=custom, after={}, reply="zplHostStatus"
    )
    yield _case(
        "152–153,166,190,193",
        "^FD",
        ["/+_"],
        "/FH_/FD_2F_2B_5F",
        "字段转义活动前缀和下划线",
        state=custom,
        after={},
    )
    for code, unit in (("D", "dots"), ("I", "inches"), ("M", "millimeters")):
        for initial in ("dots", "inches", "millimeters"):
            yield _case(
                312,
                "^MU",
                [code],
                "^MU" + code,
                f"从 {initial} 切换至 {unit}",
                state={"measurementUnit": initial},
                after={"measurementUnit": unit},
                reply=None,
            )
    for unit in ("inches", "millimeters"):
        yield _case(
            "201,312–313",
            "^FO",
            ["0.25", "1.75"],
            "^FO0.25,1.75",
            f"{unit} 下保留小数坐标",
            state=dict(measurementUnit=unit),
            after={},
        )
    yield _case("201,312–313", "^FO", ["0.25", "1.75"], None, "点单位拒绝非整数")


def _objects():
    for page, form, extensions, title, reply in (
        (174, "^DF", ["ZPL"], "存储标签格式", None),
        (220, "^HF", ["ZPL"], "按手册实例读取标签格式", "responseWindow"),
        (221, "^HG", ["GRF"], "上传图形", "responseWindow"),
        (242, "^HY", ["GRF", "PNG"], "上传压缩或未压缩图形", "responseWindow"),
        (245, "^ID", ["GRF", "DAT", "ZPL"], "删除指定对象", None),
        (247, "^IL", ["GRF", "PNG"], "加载已存图形", None),
        (248, "^IM", ["GRF", "PNG"], "移动图形到字段原点", None),
        (334, "^SE", ["DAT"], "选择编码映射表", None),
        (361, "^WD", ["ZPL", "GRF"], "按设备与类型输出目录", None),
        (372, "^XF", ["ZPL"], "调用已存格式", None),
    ):
        for drive, ext in itertools.product("REBA", extensions):
            yield _fields(
                page,
                form,
                [f"{drive}:SUNRISE.{ext}"],
                f"{title}，驱动器 {drive} 和文件类型 {ext}",
                reply=reply,
            )
    for ext in ("TTF", "TTE", "FNT"):
        yield _fields(168, "^CW", ["Q", "R:INK." + ext], "字母标识绑定 " + ext)
    for mode in ("0", "1"):
        yield _fields(195, "^FL", ["E:SERIF.TTF", "E:MAIN.TTF", mode], "解除或启用字体链接 " + mode)
    for ext, print_after in itertools.product(("PNG", "GRF"), ("N", "Y", "")):
        yield _fields(
            249, "^IS", [f"A:TREE.{ext}", print_after], "保存图像后打印选项 " + (print_after or "默认")
        )
    for fmt in ("c", "d", ""):
        yield _fields(
            240, "^HW", ["E:*.GRF", fmt], "目录通配符与返回格式 " + (fmt or "默认"), reply="zplDirectory"
        )
    yield _case(
        "243–244",
        "^HZ <object>",
        ["E:PINE.GRF"],
        "^HZO,E:PINE.GRF",
        "省略长文件名选项",
        reply="responseWindow",
    )
    yield _case(
        "243–244",
        "^HZ <object>",
        ["R:SUNFLOWER.ZPL", "Y"],
        "^HZO,R:SUNFLOWER.ZPL,Y",
        "允许长文件名",
        reply="responseWindow",
    )
    yield _case("243–244", "^HZ <object>", ["R:SUNFLOWER.ZPL", "N"], None, "禁用长文件名时不得超过 8 字符")
    yield _case(174, "^DF", ["E:ABCDEFGHIJKLMNOP.ZPL"], "^DFE:ABCDEFGHIJKLMNOP.ZPL", "允许 16 字符名")
    yield _case(174, "^DF", ["E:ABCDEFGHIJKLMNOPQ.ZPL"], None, "超过 16 字符")
    yield _fields(357, "^TO", ["R:PINE.GRF", "E:TREE.GRF"], "跨设备复制并更名")
    yield _fields(373, "^XG", ["A:PINE.GRF", "", "5"], "仅设纵向放大")
    for slot in (1, 2):
        yield from _bounds(373, "^XG", ["R:BEE.GRF", "6", "7"], slot, 1, 10, "图形放大")


def _zb64(data, mode):
    if mode == "HEX":
        return data.hex().upper()
    payload = base64.b64encode(zlib.compress(data) if mode == "Z64" else data)
    return f":{mode}:{payload.decode('ascii')}:{binascii.crc_hqx(payload, 0):04X}"


def _png():
    """Construct a 2 x 1, one-bit grayscale image with one black and one white pixel."""

    def chunk(name, payload):
        return (
            struct.pack(">I", len(payload))
            + name
            + payload
            + struct.pack(">I", binascii.crc32(name + payload))
        )

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 1, 1, 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"\x00\x40"))
        + chunk(b"IEND", b"")
    )


def _downloads():
    glyph = "#31.2.8.0.0.9.4080"
    font = ["B:MOON.FNT", "3", "8", "2", "4", "ZED", "HEX"]
    yield _case(
        "170–171", "~DB", font + [glyph], "~DBB:MOON.FNT,N,3,8,2,4,1,ZED," + glyph, "单字符位图字库，计数 1"
    )
    two = glyph + "#32.3.8.0.0.9.FFAAFF"
    yield _case(
        "170–171", "~DB", font + [two], "~DBB:MOON.FNT,N,3,8,2,4,2,ZED," + two, "两字模独立尺寸，计数 2"
    )
    yield _case("170–171", "~DB", font + [glyph[:-2]], None, "字模高度和字节数不符")
    data = bytes.fromhex("0042006500430066")
    for mode in ("HEX", "B64", "Z64"):
        text = _zb64(data, mode)
        for page, form, name in (
            (172, "~DE", "R:LATIN.DAT"),
            (178, "~DS", "R:ROMAN.FNT"),
            (179, "~DT", "B:SANS.DAT"),
            (180, "~DU", "A:SANS.FNT"),
        ):
            yield _case(
                f"{page},1602–1604",
                form,
                [name, mode, data.hex()],
                f"{form}{name},8,{text}",
                f"{mode} 数据，计数按文件原始 8 字节，限外层封装",
            )
        yield _case(
            "175,1602–1604",
            "~DG",
            ["B:MESH.GRF", "2", mode, data.hex()],
            "~DGB:MESH.GRF,8,2," + text,
            f"四行二字节图像 {mode}",
        )
        yield _case(
            "215,1602–1604", "^GF", ["4", mode, data.hex()], "^GFA,8,8,4," + text, f"每行四字节 {mode}"
        )
        yield _case(
            "181–183,1602–1604",
            "~DY <raster>",
            ["R:NET.GRF", "4", mode, data.hex()],
            "~DYR:NET.GRF,A,G,8,4," + text,
            f"未压缩位图 {mode}",
        )
        for kind, ext in (
            ("B", "BMP"),
            ("E", "TTE"),
            ("T", "TTF"),
            ("X", "PCX"),
            ("NRD", "NRD"),
            ("PAC", "PAC"),
            ("C", "WML"),
            ("F", "HTM"),
            ("H", "GET"),
        ):
            name = "E:OBJECT." + ext
            yield _case(
                "181–183,1602–1604",
                "~DY",
                [name, kind, mode, data.hex()],
                f"~DY{name},A,{kind},8,,{text}",
                f"{kind} 类型 {mode}，行宽留空，限传输封装",
            )
    image = _png()
    yield _case(
        "181–183,1602–1604",
        "~DY <png>",
        ["R:DOTS.PNG", image.hex()],
        f"~DYR:DOTS.PNG,P,P,{len(image)},," + _zb64(image, "Z64"),
        "独立构造 1 位灰度 PNG，计算压缩编码和 CRC",
    )
    yield _case("181–183", "~DY <png>", ["R:DOTS.PNG", data.hex()], None, "拒绝非 PNG 签名")
    yield _case("172–173", "~DE", ["E:BAD.DAT", "HEX", "0005000400060002"], None, "编码映射表源字符码须递增")
    yield _case(215, "^GF", ["3", "HEX", "0011"], None, "图形数据行不完整")
    yield _case(175, "~DG", ["R:DOTS.GRF", "4", "HEX", "FF"], None, "下载图像字节未填满一行")
    yield _case(215, "^GF <binary>", ["2", "005E7EFF"], b"^GFB,4,4,2,\x00^~\xff", "二进制数据中的前缀不转义")


def verify_png(args, actual_bytes):
    """Accept only a different lossless DEFLATE stream for the exact same PNG."""
    if not isinstance(actual_bytes, bytes) or len(args) != 2:
        return False
    try:
        original = bytes.fromhex(args[1])
        if not original.startswith(b"\x89PNG\r\n\x1a\n"):
            return False
        header = f"~DY{args[0]},P,P,{len(original)},,:Z64:".encode("ascii")
        if not actual_bytes.startswith(header):
            return False
        encoded, checksum = actual_bytes[len(header) :].split(b":")
        if checksum != f"{binascii.crc_hqx(encoded, 0):04X}".encode("ascii"):
            return False
        compressed = base64.b64decode(encoded, validate=True)
        if base64.b64encode(compressed) != encoded:
            return False
        decoder = zlib.decompressobj()
        restored = decoder.decompress(compressed, len(original) + 1)
        return (
            decoder.eof and not decoder.unused_data and not decoder.unconsumed_tail and restored == original
        )
    except (ValueError, zlib.error, UnicodeError, binascii.Error):
        return False


def _png_self_test():
    image = _png()
    args = ["R:DOTS.PNG", image.hex()]
    header = f"~DYR:DOTS.PNG,P,P,{len(image)},,:Z64:".encode("ascii")

    def packet(compressed):
        payload = base64.b64encode(compressed)
        return header + payload + f":{binascii.crc_hqx(payload, 0):04X}".encode("ascii")

    valid = packet(zlib.compress(image, 0))
    if not verify_png(args, valid) or not verify_png(args, packet(zlib.compress(image, 9))):
        raise ValueError("Valid PNG compression rejected")
    for bad in (
        valid.replace(b"DOTS", b"WRONG"),
        valid.replace(b"P,P", b"A,P"),
        valid.replace(b",67,", b",68,"),
        valid.replace(b":Z64:", b":B64:"),
        valid + b"#",
        valid[:-1] + b"G",
        valid[:-1] + (b"0" if valid[-1:] != b"0" else b"1"),
        packet(zlib.compress(image + b"\x00")),
        packet(zlib.compress(image[:-1] + b"\x00")),
        packet(zlib.compress(image)[:-1]),
        packet(zlib.compress(image) + b"\x00"),
        packet(zlib.compress(image) + zlib.compress(image)),
        packet(b"not deflated"),
    ):
        if verify_png(args, bad):
            raise ValueError("Malformed PNG packet accepted")


def _labels():
    for mode in ("E", "F", ""):
        yield _case("90–91", "^BB", ["R", "7", "N", "24", "4", mode], None, "仅模式 A 可禁用校验")
    for page, form, values, note in (
        ("156–157", "^CI", [*range(18), 24, *range(26, 32), 33, 34, 35, 36], "选择手册列出的字符集"),
        (162, "^CN", "01", "立即切纸覆盖配置"),
        (165, "^CP", "012", "移出、回收或使用 ^KV"),
        (167, "^CV", "NY", "条码内容校验"),
        (191, "^FE", ["#", "!", ""], "拼接符或默认值"),
        (193, "^FH", ["_", "%", ""], "十六进制标识或默认值"),
        (200, "^FN", [0, 9999], "字段号边界"),
    ):
        yield from _options(page, form, values, note)
    for code in (*range(18, 24), 25):
        yield _case(157, "^CI", [str(code)], None, f"保留字符集 {code}")
    for code in (1, 13):
        pairs = ",".join(f"{v},{255 - v}" for v in range(256))
        yield _case(
            157, "^CI <remap>", [str(code), pairs], f"^CI{code},{pairs}", "256 对重映射，包含字节上下界"
        )
        yield _case(157, "^CI <remap>", [str(code), pairs + ",0,1"], None, "超过 256 对")
    for fields in (
        ["E", "B", "R", "A", ""],
        ["B", "E", "R", "E", "M"],
        ["E", "E", "R", "A", "M"],
        ["E", "E", "R", "E", "M"],
    ):
        yield _fields("160–161", "^CM", fields, "普通盘符交换和手册列明的三种多别名")
    yield _case(160, "^CM", ["E", "E", "R", "A", ""], None, "无多别名选项，拒绝将导致复位的重复盘符")
    yield _case(161, "^CM", ["A", "A", "R", "E", "M"], None, "多别名仅支持手册列举的三组")
    for page, form, pattern, rule in (
        (163, "^CO", "Y,41,1", "字体缓存与内置缓存"),
        (186, "^FB", "300,5,-12,J,28", "文本块带负行距、两端对齐与悬挂缩进"),
        (189, "^FC", "$,!,@", "实时时钟三种指示符"),
        (208, "^FW", "B,2", "默认方向与脚本自动对齐"),
        (212, "^GC", "103,3,W", "圆形和线条颜色"),
        (213, "^GD", "77,43,5,B,/", "斜线方向与粗细"),
        (214, "^GE", "83,26,2,W", "椭圆"),
    ):
        yield from _omissions(page, form, pattern.split(","), rule)
    for page, form, pattern, rule in (
        (154, "^CF", "Q,0,32000", "字体尺寸上下界"),
        (154, "^CF", "3,,85", "仅指定字体宽度"),
        (202, "^FP", "R,19", "反向书写及额外字符间距"),
        (201, "^FO", "150,70", "字段原点"),
        (205, "^FT", "28,197", "排版基线"),
        (210, "^GB", "210,78,3,W,6", "带圆角的白色矩形"),
        (213, "^GD", "66,99,1,W,\\", "反斜线别名"),
        (217, "^GS", "B,80,40", "图形符号方向、高度、宽度"),
    ):
        yield _fields(page, form, pattern.split(","), rule)
    for page, form in ((201, "^FO"), (205, "^FT")):
        for align in ("0", "1", "2"):
            yield _fields(page, form + " <align>", ["13", "201", align], f"位置对齐 {align}")
        for slot in (0, 1):
            yield from _bounds(page, form, ["5", "10"], slot, 0, 32000, "位置坐标")
    yield _case(205, "^FT <inline>", [], "^FT", "沿用前一字段结束位置")
    yield _case(197, "^FM", ["216,18,e,e,34,57"], "^FM216,18,e,e,34,57", "中间排除一个条码位置")
    yield _case(197, "^FM", ["75,10,51"], None, "坐标未成对")
    yield _case(209, "^FX", ["Test note"], "^FXTest note^FS", "非打印注释以字段结束符终止")
    for page, form in ((190, "^FD"), (207, "^FV")):
        for text in ("", "Koi", "A" * 3072):
            yield _case(f"{page},193", form, [text], "^FH_" + form + text, f"字段长度 {len(text)} 字节")
        yield _case(f"{page},193", form, ["x_~^"], "^FH_" + form + "x_5F_7E_5E", "活动前缀与十六进制引导符")
        yield _case(page, form, ["A" * 3073], None, "字段超出 3072 字节")
    yield _case(
        "190,193", "^FD <hex>", ["00FF2C5E"], "^FH_^FD_00_FF_2C_5E", "包含 NUL、扩展字节、分隔符和前缀"
    )
    yield _case(210, "^GB", ["45", "5", "6", "W", "3"], None, "厚度超过矩形高度")
    yield from _bounds(210, "^GB", ["80", "40", "5", "W", "3"], 4, 0, 8, "圆角等级")
    yield from _bounds(212, "^GC", ["24", "3", "B"], 0, 3, 4095, "直径")
    yield from _bounds(186, "^FB", ["124", "4", "20", "C", "30"], 2, -9999, 9999, "行距增量")


def _queries():
    for page, form, reply, note in (
        (185, "~EG", None, "清除图形"),
        (233, "~HS", "zplHostStatus", "三行状态帧"),
        (237, "^HT", "responseWindow", "链接字体清单"),
        (292, "^LF", None, "打印字体链接"),
        (317, "^PH", None, "格式末送纸"),
        (317, "~PH", None, "立即送纸"),
        (323, "^PP", None, "标签后暂停"),
        (323, "~PP", None, "立即暂停"),
        (328, "~PS", None, "恢复打印"),
        (413, "^HL", "zplRfidLog", "读取标签日志"),
        (413, "~HL", "zplRfidLog", "立即读取标签日志"),
        (415, "^HR", "calibration/start/end", "默认标签校准"),
    ):
        yield _case(page, form, [], form, note, reply=reply)
    for kind in "ES HA JT MA MI OD PH PP SN UI".split():
        yield _fields(
            226, "~HQ", [kind], f"查询类别 {kind} 字段", reply="zplStatus" if kind == "ES" else "zplQuery"
        )
    yield from _options(243, "^HZ", "AFLR", "XML 设置或状态", reply="responseWindow")
    yield _case(
        239,
        "^HV",
        ["27", "21", "[", "]", "L"],
        "^HV27,21,[,],L",
        "定长主机校验，每张标签回复",
        reply="verification/[91]/[93]/21/true",
    )
    yield _case(
        239,
        "^HV",
        ["28", "256", "X", "Z", "F"],
        "^HV28,256,X,Z,F",
        "主机校验每个格式回复",
        reply="verification/[88]/[90]/256/false",
    )
    yield _case(239, "^HV", ["88", "257", "X", "Z", "F"], None, "校验请求上限 256 字节")


def _devices():
    for page, form, values, note in (
        (252, "^JB", "ABE", "存储盘标识"),
        (257, "~JF", "YN", "低电量暂停"),
        (269, "^JM", "AB", "本机或半分辨率"),
        (275, "^JS", "ART", "传感器类型"),
        (276, "~JS", ["A", "B", "N", "O", *range(10, 91)], "回送比例，非整十由固件舍入"),
        (278, "^JU", "FNRS", "配置加载与保存"),
        (279, "^JW", "LMH", "碳带张力"),
        (281, "^JZ", "NY", "错误后再印"),
        (283, "^KD", range(5), "日期时钟格式"),
        (284, "^KL", range(1, 21), "显示语言"),
        (295, "^LR", "NY", "反色"),
        (300, "^MC", "NY", "清除位图"),
        (301, "^MD", ["-29.9", "-0.1", "0", "12.3"], "相对浓度，支持小数的机型"),
        (304, "^ML", [406, 600, 1200], "最大标签长度，203/300/600 dpi 的两倍"),
        (307, "^MN", "NYWMAV", "介质传感模式，V 仅 KR403"),
        (309, "^MP", "DPCESWFXM", "面板保护模式"),
        (311, "^MT", "TD", "热转印或热敏"),
        (314, "^MW", "YN", "打印头低温提示"),
        (319, "^PM", "YN", "镜像"),
        (322, "^PO", "NI", "标签方向"),
        (330, "~RO", "1234CR", "计数器选择"),
        (354, "^SZ", "12", "ZPL 版本"),
        (363, "~WQ", "ES HA JT MA MI OD PH PP SN UI".split(), "打印信息标签"),
    ):
        yield from _options(page, form, values, note, reply=None)
    for page, form, pattern, rule in (
        ("259–262", "^JH", "E,2500,N,7,Y,E,4,N,500000,Y", "耗材及维护预警"),
        ("266–267", "^JJ", "2,3,l,f,e,d", "贴标接口、脉冲和重印设置"),
        (285, "^KN", "Office,Lobby", "设置名称和说明"),
        ("288–289", "^KV", "17,3,1,59,96", "自助终端等待与出纸"),
        (293, "^LH", "13,105", "标签原点偏移"),
        (294, "^LL", "1189,y", "小写 y 对全部介质生效"),
        (294, "^LL", "66,n", "小写 n 对连续纸生效"),
        ("298–299", "^MA", "C,Y,100,5,C", "清洁提醒单位厘米"),
        ("298–299", "^MA", "R,N,150,0,I", "更换提醒，禁用打印"),
        (303, "^MI", "C,CLEAN HEAD", "清洁提示文案"),
        (303, "^MI", "R,CHANGE HEAD", "更换提示文案"),
        (320, "~PM", "TESTONLY,2", "序列号和次数，仅构造字节"),
        (335, "^SF", "DDDD,0007", "十进制序列掩码和增量"),
        (343, "^SO", "3,-1,1,0,2,0,-20", "第三时钟与负偏移"),
        (343, "^SO", "2,,,,12", "第二时钟仅设小时偏移"),
        (349, "^SS", "036,100,004,0769,180,010,001,070,200", "传感器三位读数及四位点行"),
        (351, "^ST", "02,29,2024,23,59,59,M", "闰年日期与 24 小时时制"),
        (351, "^ST", "12,31,2097,11,59,59,P", "上界年份及下午时制"),
        (351, "^ST", "01,01,1998,01,00,00,A", "下界年份及上午时制"),
    ):
        yield _fields(page, form, pattern.split(","), rule)
    for page, form, pattern, rule in (
        (302, "^MF", "S,C", "开机和关盖送纸"),
        (315, "^PA", "0,1,0,1", "默认字形、双向布局、整形和 OpenType"),
        (324, "^PQ", "71,8,3,Y,N", "总量、暂停、重复及错误切纸"),
        (356, "^TB", "I,128,87", "文字块旋转及宽高"),
        (374, "^XS", "N,Y", "动态长度和阈值，增益为未来功能"),
    ):
        yield from _omissions(page, form, pattern.split(","), rule)
    for mode in "TPRACDFK":
        yield _fields(305, "^MM", [mode, ""], "指定打印模式 " + mode)
    for mode in "YN":
        yield _fields(305, "^MM", ["P", mode], "剥离模式提前剥离开关 " + mode)
    for mode in "LU":
        yield _case(305, "^MM", [mode, ""], None, f"模式 {mode} 保留")
    for v in (-240, -120, -80, -75, 0, 283, 566):
        yield _case(307, "^MN <mark>", [str(v)], f"^MNM,{v}", "不同机型的黑标偏移界值")
    for v in (-241, 567):
        yield _case(307, "^MN <mark>", [str(v)], None, "超出所有机型黑标偏移范围")
    for v in "YNyn":
        yield _fields(294, "^LL", ["123", v], "介质开关保留大小写 " + v)
    yield _fields(294, "^LL", ["500"], "未给出介质选项")
    yield _fields(320, "~PM", ["TESTONLY"], "USB 专用请求省略可选次数，仅构造字节")
    yield _case(351, "^ST", ["02", "29", "2023", "00", "00", "00", "M"], None, "非闰年二月无 29 日")
    yield _case(341, "^SN", ["REC0007", "-1", "Y"], "^FH_^SNREC0007,-1,Y", "递减且保留前导零")
    yield _case(341, "^SN", ["REC1234567890123", "1", "N"], None, "可变数字部分超过 12 位")
    yield _case(335, "^SF", ["D" * 3072, "1"], None, "掩码与增量合计超出 3 KB")
    for n in (0, 8, 30):
        yield _case(333, "~SD", [str(n)], f"~SD{n:02}", "两位绝对浓度")
    for n in (-120, -5, 0, 8, 120):
        yield _case(355, "~TA", [str(n)], f"~TA{n:03}", "撕纸位置至少三字符，含负号")
    for page, form, width, lo, hi, label in (
        (277, "^JT", 4, 0, 9999, "打印头测试周期"),
        (287, "^KP", 4, 0, 9999, "四位面板代码"),
        (318, "~PL", 3, 0, 255, "按标题与正文采用波浪号，送出长度三位"),
        (348, "^SR", 4, 488, 1175, "打印头阻值"),
        (381, "~NC", 3, 1, 999, "网络唤醒编号"),
        (384, "^NI", 3, 1, 999, "串行网络编号"),
    ):
        for value in (lo - 1, lo, hi, hi + 1):
            expected = form + f"{value:0{width}}" if lo <= value <= hi else None
            yield _case(page, form, [str(value)], expected, f"{label}，范围 {lo}–{hi}")
    for page, form, low, high, name in (
        (296, "^LS", -9999, 9999, "水平偏移"),
        (297, "^LT", -240, 240, "600 dpi XiIIIPlus 的顶部偏移"),
        (301, "^MD", -30, 30, "相对浓度"),
        (316, "^PF", 0, 32000, "跳过行数"),
        (321, "^PN", 0, 255, "KR403 送出长度"),
        (344, "^SP", 0, 32000, "起始点行"),
        (392, "^NW", 0, 255, "管理页面超时分钟"),
    ):
        yield from _bounds(page, form, [""], 0, low, high, name)
    for page, form, pattern, slot, low, high, label in (
        (288, "^KV", "10,5,2,6,30", 3, 0, 300, "超时秒数"),
        (320, "~PM", "TESTONLY,0", 1, 0, 3, "次数"),
        (324, "^PQ", "12,7,4,Y,Y", 0, 1, 99999999, "标签总数"),
        (338, "^SI", "1,40", 1, 0, 196, "透射传感器亮度"),
        (338, "^SI", "2,40", 1, 0, 196, "透射传感器基准"),
        (339, "^SL", "1,16", 0, 0, 999, "时钟容差"),
        (376, "^ZZ", "5,Y", 0, 0, 999999, "自动关机秒数"),
    ):
        yield from _bounds(page, form, pattern.split(","), slot, low, high, label)
    for mode, language in itertools.product("ST", range(1, 19)):
        yield _fields(339, "^SL", [mode, str(language)], f"取时 {mode}，语言 {language}")
    for dpi, target in [(150, 150), (200, 200), (300, 300), (150, 300), (150, 600), (200, 600), (300, 600)]:
        yield _fields(
            312,
            "^MU <dpi>",
            ["d", str(dpi), str(target)],
            "整倍缩放或同值复位",
            after={"measurementUnit": "dots"},
        )
    speeds = ["", *"ABCDE", *map(str, range(2, 15))]
    for print_speed, feed, back in itertools.product(["1", *speeds], speeds, speeds):
        yield _fields(
            "326–327", "^PR", [print_speed, feed, back], "打印、走纸、回退各自省略或采用有效数字/字母代号"
        )
    for args in (["A", "1", ""], ["E", "", "1"], ["15", "", ""], ["F", "2", "2"]):
        yield _case("326–327", "^PR", args, None, "速度代号不在对应参数的可用范围")
    for rate in (110, 300, 600, 1200, 2400, 4800, 9600, 14400, 19200, 28800, 38400, 57600, 115200):
        yield _fields(
            332, "^SC", [str(rate), "7" if rate != 19200 else "8", "O", "2", "X", "A"], f"串口速率 {rate}"
        )
    for bits, parity, stop, flow, protocol in itertools.product("78", "NEO", "12", "XDRM", "ANZ"):
        yield _fields(
            332,
            "^SC",
            ["9600", bits, parity, stop, flow, protocol]
            if bits != "7"
            else ["19200", bits, parity, stop, flow, protocol],
            "数据位、奇偶校验、停止位、流控及 Zebra 协议组合",
        )


def _network():
    yield _fields(329, "^PW", ["2"], "最小标签宽度为 2 点")
    yield _case(329, "^PW", ["1"], None, "不足最小宽度")
    yield from _options(379, "^NB", "CS", "启动时检查或跳过有线服务")
    yield from _options(380, "^NC", "12", "有线或无线主服务")
    yield from _options(386, "^NP", "PM", "地址分配时的标识来源")
    for channel in "0123":
        for mode, prefix, ident in (("0", "", ""), ("1", "", ""), ("2", "Site", "T2"), ("3", "0B", "00FF")):
            yield _fields(
                378, "^KC", [mode, channel, prefix, ident], f"客户端标识来源 {mode}，设备 {channel}"
            )
    for mode, size, limit, fill in (("2", 11, 60, "Z"), ("3", 22, 120, "A")):
        yield _fields(378, "^KC", [mode, "1", fill * size, fill * limit], "前缀与标识的最大长度")
        yield _case(378, "^KC", [mode, "1", fill * (size + 2), "FEFE"], None, "超出 11 字节的标识前缀")
        yield _case(378, "^KC", [mode, "1", "", fill * (limit + 2)], None, "超出 60 字节的标识")
    for form, page, devices in (("^ND", "382–383", "123"), ("^NS", 388, [""])):
        net = ["192.0.2.99", "255.255.255.0", "192.0.2.3", "192.0.2.2", "Y", "15", "20", "6767"]
        for dev, method in itertools.product(devices, "ABCDGRP"):
            args = [*dev, method, *net]
            yield _fields(page, form, args, f"网络服务 {dev or '默认'}，解析方式 {method}")
        sample = [*devices[0], "P", *net]
        for slot, lo, hi, name in (
            (-3, 0, 9999, "超时"),
            (-2, 0, 30, "ARP 间隔"),
            (-1, 1, 65535, "RAW 端口"),
        ):
            yield from _bounds(page, form, sample, len(sample) + slot, lo, hi, name)
        sample[-8] = "192.0.2.256"
        yield _case(page, form, sample, None, "IPv4 分段溢出")
    yield _fields(390, "^NT", ["192.0.2.35", "labels.example.org"], "邮件网关和打印服务域名")
    names = ["Koi7", "Desk7", "Studio6", "GroupA", "GroupB", "GroupC"]
    yield _fields(385, "^NN", names[:3], "使用默认 GET、SET 和 TRAP 团体名")
    for i, limit in enumerate((17, 50, 50, 19, 19, 20)):
        args = names[:]
        args[i] = "X" * limit
        yield _fields(385, "^NN", args, f"第 {i + 1} 项长度上界 {limit}")
        over = args[:]
        over[i] += "Y"
        yield _case(385, "^NN", over, None, f"第 {i + 1} 项超过 {limit} 个字符")
    for rx, tx in itertools.product("DLR", repeat=2):
        if (rx, tx) == ("L", "R"):  # Covered in the omission matrix.
            continue
        yield _fields(393, "^WA", [rx, tx], f"接收天线 {rx}，发射天线 {tx}")
    yield _case(399, "^WP", ["5", "9999"], "^WP0005,9999", "四位数左补零")
    for power in ("1", "5", "20", "30", "50", "100"):
        yield _fields(400, "^WR", ["Y", "N", "Y", "N", power], f"无线速率与功率 {power} mW")
    for mode, preamble, pulse, international in itertools.product("IA", "LS", "01", "01"):
        yield _fields(
            "402–403",
            "^WS",
            ["PrintLab", mode, preamble, pulse, "35", "0x0AAA", international],
            "网络模式、前导、保持在线及国际模式组合",
        )
    yield from _bounds(
        "402–403", "^WS", ["Hall", "I", "S", "1", "20", "0x000F", "0"], 4, 5, 300, "在线信号间隔"
    )
    for event, destination, halt in itertools.product("ABCDEFGHIJKLMNOQRSTUVW*", "ABCDEF*", "YN"):
        yield _fields(
            "346–347", "^SQ", [event, destination, halt], f"告警 {event}，目的 {destination}，暂停开关 {halt}"
        )
    yield _fields("346–347", "^SQ", ["A", "*"], "针对全部目的地，缺省暂停告警")
    for event in "ABCDEFGHIJKLMNOPQRSTUV*":
        for destination, extra in (
            ("A", []),
            ("B", []),
            ("C", ["alerts@example.org"]),
            ("D", ["192.0.2.4", "0"]),
            ("E", ["192.0.2.8", "65535"]),
            ("F", ["192.0.2.16"]),
        ):
            yield _fields(
                "352–353",
                "^SX",
                [event, destination, "Y", "N", *extra],
                f"告警 {event} 采用 {destination} 目的地的可选字段",
            )
    yield _fields("352–353", "^SX", ["V", "D"], "沿用设备的告警开关默认值")
    yield _case("352–353", "^SX", ["A", "D", "Y", "N", "192.0.2.99", "65536"], None, "端口超过 65535")


def _rfid():
    for position in ("F0", "B0", "F999", "B30", "0", "520", "up", "down"):
        yield _fields("434–437", "^RS", ["", position, "", "", "", "", ""], "仅设置编程位置 " + position)
    for action in "NPE":
        for signal in "SD":
            args = ["8", "F5", "90", "8", action, signal, "A"]
            yield _case(
                "434–437", "^RS", args, f"^RS8,F5,90,8,{action},{signal},,A", "作废速度前保留未使用参数位置"
            )
    for position in ("B31", "F1000"):
        yield _case("434–437", "^RS", ["8", position, "", "", "", "", ""], None, "越界的毫米偏移")
    for marker in ("?", "#", ""):
        yield _fields(439, "^RU", ["10" * 19, marker], "二进制前缀 38 位，替换字符 " + (marker or "默认"))
    for bad in ("0" * 39, "02"):
        yield _case(439, "^RU", [bad, "#"], None, "前缀非 38 位以内的二进制")
    for antenna in ("1", "2", "A1", "B2", "C3", "D1", "D4", "E1", "F2", "F4"):
        yield _fields("441–444", "^RW", ["", "", antenna], "只指定天线 " + antenna)
    for read, write in itertools.product(["H", "M", "L", "0", "30"], repeat=2):
        yield _fields("441–442", "^RW", [read, write, ""], f"读取功率 {read} 和写入功率 {write}")
    for args in (["", "", "F1"], ["31", "1", ""], ["30", "-1", ""]):
        yield _case("441–444", "^RW", args, None, "不存在的天线或超出所有机型的功率")
    # Zebra's non-augmented CCITT residue is CRC-XMODEM(data[:-2]) XOR
    # the last 16 bits. The first raw two bytes are the initial register.
    data = bytes.fromhex("25623F52")
    crc = binascii.crc_hqx(data[:-2], 0) ^ int.from_bytes(data[-2:], "big")
    for crc_mode, checksum in itertools.product("01", "0123"):
        check = {"0": 0, "1": (-sum(data)) & 65535, "2": sum(data) & 65535, "3": 0xE8}[checksum]
        wire = (
            f"! CISDFCRC16\r\n{crc if crc_mode == '1' else 0:04X}\r\nE:TEST.NRD\r\n00000004\r\n{check:04X}\r\n"
        ).encode("ascii")
        yield _case(
            "652–653",
            "! CISDFCRC16",
            ["E:TEST.NRD", crc_mode, checksum, data.hex()],
            wire + data,
            "CRC 开关与校验和模式 "
            + {"0": "禁用", "1": "示例 1 补码", "2": "参数表原和", "3": "示例 2 低字节补码"}[checksum],
        )


def _control():
    for page, form, purpose in (
        (177, "~DN", "终止下载"),
        (203, "^FR", "字段反色"),
        (204, "^FS", "结束字段"),
        (251, "~JA", "取消缓冲区格式"),
        (253, "~JB", "可选存储复位"),
        (254, "~JC", "介质校准"),
        (255, "~JD", "启用诊断"),
        (256, "~JE", "结束诊断"),
        (258, "~JG", "介质传感器曲线"),
        (265, "~JI", "立即启动解释器"),
        (306, "~JK", "延迟切纸须独立发送"),
        (268, "~JL", "测量标签长度"),
        (270, "~JN", "打印头检测失败后停止"),
        (271, "~JO", "检测失败后继续"),
        (272, "~JP", "清当前格式并暂停"),
        (273, "~JQ", "退出解释器"),
        (274, "~JR", "软件复位"),
        (280, "~JX", "取消正在接收的格式"),
        (282, "~KB", "电池放电"),
        (325, "~PR", "重印一张"),
        (359, "~WC", "打印配置信息"),
        (370, "^XA", "开始标签"),
        (371, "^XB", "抑制进退纸"),
        (375, "^XZ", "结束标签"),
        (387, "~NR", "串行网络全体透明模式"),
        (391, "~NT", "单机透明模式"),
        (397, "~WL", "网络配置标签"),
        (401, "~WR", "无线模块复位"),
    ):
        response = "responseWindow" if form == "~JI" else None
        yield _case(
            page,
            form,
            [],
            form,
            purpose + ("，控制台返回版本头" if form == "~JI" else "，仅校验请求"),
            reply=response,
        )
        yield _case(
            f"{page},152,166",
            form,
            [],
            ("!" if form[0] == "^" else "@") + form[1:],
            "自定义双前缀，" + purpose,
            state=dict(formatPrefix=33, controlPrefix=64),
            after={},
            reply=response,
        )
    yield _fields(
        263,
        "^JI",
        ["R:LOOP.BAS", "Y", "N", "24"],
        "启动 ZBI，控制台返回版本头，关回显",
        reply="responseWindow",
    )
    for record in _bounds(263, "^JI", ["R:LOOP.BAS", "N", "Y", "24"], 3, 20, 1024, "ZBI 内存"):
        if record["expected"] is not None:
            record["reply"] = None
        yield record
    for page, form, reply, title in (
        (218, "~HB", "zplBattery", "电池状态"),
        (219, "~HD", "responseWindow", "打印头诊断"),
        (222, "^HH", "responseWindow", "回传打印机配置"),
        (224, "~HI", "zplIdentification", "主机标识"),
        (225, "~HM", "zplRam", "内存状态"),
        (238, "~HU", "responseWindow", "告警配置表"),
    ):
        yield _case(page, form, [], form, title + "应答类型", reply=reply)
    yield _case("87–89,193", "^FD <Code 93>", ["4142433938"], "^FH_^FDABC98", "Code 93 基本集无需配对控制符")
    yield _case("87–89", "^FD <Code 93>", ["8043"], None, "只支持 7 位 ASCII")
    yield _case(200, "^FN <prompt>", ["92", "Batch 9"], '^FN92"Batch 9"', "提示文字直接跟在字段编号之后")
    yield _case(200, "^FN <prompt>", ["17", "Z" * 256], None, "提示文字超出 255 字符")
    yield _case(
        215,
        "^GF <compressed>",
        ["2", "8", "00AAFE"],
        b"^GFC,3,8,2,\x00\xaa\xfe",
        "预压缩图形封装，传输与解压长度独立，未验证预压缩内容",
    )
    yield _case(
        "181–183",
        "~DY <ar>",
        ["R:ANT.GRF", "2", "6", "11AAEE"],
        b"~DYR:ANT.GRF,C,G,6,2,\x11\xaa\xee",
        "BAR-ONE AR 的 t 取展开后长度，限外层封装",
    )
    for kind, ext in (("E", "TTE"), ("T", "TTF")):
        name = "E:PEN." + ext
        yield _case(
            "181–183",
            "~DY <binary font>",
            [name, kind, "005E2C7E"],
            f"~DY{name},B,{kind},4,,".encode("ascii") + b"\x00^,~",
            "二进制字体传输封装，保留控制字节",
        )
    yield _case(
        "193,239",
        "^HV <binary>",
        ["77", "32", "0002", "030A", "F"],
        "^FH_^HV77,32,_00_02,_03_0A,F",
        "回执边界按字节转义",
        reply="verification/[0, 2]/[3, 10]/32/false",
    )
    yield _case(277, "^JT <range>", ["31", "Y", "1", "120"], "^JT0031,Y,1,120", "测试周期补位，手动区间")
    yield _case(277, "^JT <range>", ["20", "Y", "200", "199"], None, "反向区间无效")
    for level in "1234":
        yield _case(287, "^KP <level>", ["32", level], "^KP0032," + level, "S4M 密码级别 " + level)
    for density in ("0.0", "0.1", "9.5", "29.9", "30.0"):
        yield _fields(333, "~SD <decimal>", [density], f"高分辨率机型十分位绝对浓度 {density}")


def _wireless():
    yield _case(394, "^WE", [], "^WEOFF", "旧版关闭 WEP")
    yield _case(396, "^WL", [], "^WLOFF", "旧版关闭 LEAP")
    yield _case(396, "^WL ON", ["Lab", "TestKey"], "^WLON,Lab,TestKey", "旧版启用 LEAP")
    yield _case(396, "^WL ON", ["L" * 33, "TestKey"], None, "LEAP 用户名最多 32 字符")
    yield _case(408, "^WX", [], "^WX01", "安全类型 01")
    for size, code, length in (("40", "02", 5), ("128", "03", 13)):
        old = "^WE " + size
        new = "^WX " + code
        yield _case(395, old, ["1"], f"^WE{size},1", "仅激活已有密钥索引，省略其余字段")
        for slot, fmt, auth in itertools.product(range(1, 5), "HS", "OS"):
            key = ("3C" if fmt == "H" else "Z") * length
            args = [str(slot), auth, fmt] + [""] * 4
            args[slot + 2] = key
            yield _case(
                "394–395",
                old,
                args,
                f"^WE{size}," + ",".join(args).rstrip(","),
                f"旧版 {size} 位指定槽 {slot}、格式 {fmt}、认证 {auth}",
            )
            yield _case(
                "405–408",
                new,
                args,
                f"^WX{code}," + ",".join(args),
                f"类型 {code} 维持四个槽位，槽 {slot}、格式 {fmt}、认证 {auth}",
            )
        for page, form, prefix in (("394–395", old, f"^WE{size},"), ("405–408", new, f"^WX{code},")):
            args = ["4", "S", "S", "", "", "", "Z" * (length * 2)]
            yield _case(page, form, args, prefix + ",".join(args), "按参数表接收 10 或 26 个字母数字字符")
            yield _case(
                page, form, ["2", "O", "H", "", "0x" + "FA" * length, "", ""], None, "十六进制密钥不得带 0x"
            )
        yield _case(406, new, ["2", "S", "H", "", "", "", ""], None, "至少须有一个 WEP 密钥")
    for page, code, fields, mode in (
        (408, "04", ["DemoOnly"], "EAP-TLS"),
        (409, "05", ["Lab", "Test1"], "EAP-TTLS"),
        (409, "06", ["Lab", "Test2", "DemoOnly"], "EAP-FAST"),
        (409, "07", ["Lab", "Test3"], "PEAP"),
        (409, "08", ["Lab", "Test4"], "LEAP"),
        ("409–410", "09", ["AB" * 32], "WPA PSK"),
        (410, "10", ["DemoOnly"], "WPA EAP-TLS"),
        (410, "11", ["Lab", "Test5"], "WPA EAP-TTLS"),
        (410, "12", ["Lab", "Test6", "DemoOnly"], "WPA EAP-FAST"),
        (411, "13", ["Lab", "Test7"], "WPA PEAP"),
        (411, "14", ["Lab", "Test8"], "WPA LEAP"),
        (411, "15", ["Lab", "Test9", "DEMO", "KeyCenter"], "Kerberos"),
    ):
        yield _case(
            page,
            "^WX " + code,
            fields,
            "^WX" + code + "," + ",".join(fields),
            f"按 {mode} 的独立短格式发出参数",
        )
    for key in ("FF" * 31, "ZZ" * 32):
        yield _case(407, "^WX 09", [key], None, "PSK 至少 64 个十六进制数字")


def _rfid_variant():
    yield _fields(
        "415–417",
        "^HR <range>",
        ["OPEN", "CLOSE", "B6", "F20", "A", "0", "30", "A1", "B4"],
        "自定义校准区间和结果标识",
        reply="calibration/OPEN/CLOSE",
    )
    yield _case("415–417", "^HR <range>", ["A" * 65, "Z", "F1", "A"], None, "结果开头最多 64 个字符")
    yield _fields(424, "^RB", ["96", "8,8,16,64"], "四个分区合计 96 位")
    yield _fields(424, "^RB", ["16", ",".join(["1"] * 16)], "最大 16 个分区")
    yield _case(424, "^RB", ["17", ",".join(["1"] * 17)], None, "超过分区个数上限")
    yield _case(424, "^RB", ["96", "31,65"], None, "单个分区超过 64 位")
    yield _case(424, "^RB", ["96", "31,64"], None, "分区之和与总位数不符")
    for bank in "EA0123":
        yield _fields("426–429", "^RF", ["R", "H", "2", "6", bank], f"十六进制读取，存储区标识 {bank}")
    yield _case(
        "426–429",
        "^RF <write>",
        ["W", "H", "1", "4", "3", "05060708", ""],
        "^RFW,H,1,4,3^FD05060708^FS",
        "十六进制写入用户区，按原始字节数",
    )
    yield _case(
        "426–429",
        "^RF <write>",
        ["W", "A", "0", "3", "3", "AB^", ""],
        "^RFW,A,0,3,3^FH_^FDAB_5E^FS",
        "ASCII 写入含前缀数据",
    )
    yield _case(
        "426–429", "^RF <write>", ["W", "H", "0", "4", "3", "010203", ""], None, "声明与实际字节数不同"
    )
    for access, kill in (("AABBCCDD", ""), ("", "11224488"), ("AABBCCDD", "11224488")):
        yield _case(
            "427,429",
            "^RF <write password>",
            [access, kill],
            "^RFW,H,P^FD" + (access + "," + kill).rstrip(",") + "^FS",
            "按密码类型保留相应槽位",
        )
    yield _case(
        "427,430", "^RF <use password>", ["AAAABBBB"], "^RFS,H,P^FDAAAABBBB^FS", "提供 8 位十六进制访问码"
    )
    yield _case("427,430", "^RF <use password>", ["AABBCC"], None, "访问码不足 4 字节")
    yield _case(431, "^RL", [], "^RLP", "整标签锁定请求，限字节构造")
    yield _case("431–432", "^RLB", ["3", "4"], "^RLB,3,4", "指定起始区段和连续区段数")
    for modes in itertools.product(["", "U", "L", "O", "P"], repeat=4):
        wire = "^RLM," + ",".join(modes).rstrip(",") if any(modes) else None
        yield _case("431–433", "^RLM", list(modes), wire, "四区独立锁定模式与保留槽位，全部留空拒绝")


def _inheritance():
    for page, form, pattern, note in (
        (201, "^FO", ["13", "24"], "字段默认坐标为原点"),
        (205, "^FT", ["21", "63"], "排版坐标沿用上一字段位置"),
        (217, "^GS", ["R", "79", "31"], "图形符号采用默认方向和尺寸"),
        (239, "^HV", ["9", "11", "BEGIN", "END", "L"], "字段回传标记和长度的默认值"),
        (393, "^WA", ["L", "R"], "收发天线缺省采用分集"),
        ("426–428", "^RF", ["R", "H", "2", "4", "3"], "Gen 2 读写字段缺省值"),
        (439, "^RU", ["110", "!"], "TID 前缀和序列号占位符缺省"),
    ):
        for case in _omissions(page, form, pattern, note):
            if form == "^HV":
                _, count, header, trailer, mode = (case["args"] + [""] * 5)[:5]
                case["reply"] = (
                    f"verification/{list(header.encode('ascii'))}/{list(trailer.encode('ascii'))}/"
                    f"{count or '64'}/{'true' if mode == 'L' else 'false'}"
                )
            yield case
    for page, form, args, note in (
        (378, "^KC", [], "按默认值停用客户端标识"),
        (378, "^KC", ["1"], "使用 MAC 地址，省略接口与两段自定义值"),
        (424, "^RB", [], "沿用存储的 EPC 分区"),
        (424, "^RB", ["96"], "指定总位数，沿用存储的 EPC 分区"),
        ("434–437", "^RS", [], "使用 Gen 2 默认配置"),
        ("434–437", "^RS", ["8"], "只设置 Gen 2 标签类型"),
    ):
        yield _fields(page, form, args, note)
    yield _fields(
        "415–417",
        "^HR <range>",
        ["begin", "done"],
        "仅设起止文本，其他项默认",
        reply="calibration/begin/done",
    )
    yield _fields(
        "415–417",
        "^HR <range>",
        ["begin", "", "B5"],
        "省略结束文本，返回默认标记",
        reply="calibration/begin/end",
    )


def cases():
    yield from _barcodes()
    yield from _syntax()
    yield from _objects()
    yield from _downloads()
    _png_self_test()
    yield from _labels()
    yield from _queries()
    yield from _devices()
    yield from _network()
    yield from _rfid()
    yield from _control()
    yield from _wireless()
    yield from _rfid_variant()
    yield from _inheritance()
