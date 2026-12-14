"""Additional positive Epson command-table examples for the second pass.

Use the published command layout and explicit fields only. Never consult the
Dart form registry or observed bytes. Each case has an explicit reply contract.
"""

from struct import pack


def _row(page, form, args, wire, rule, reply=None):
    return {
        "page": page,
        "form": form,
        "args": list(map(str, args)),
        "expected": wire,
        "rule": rule,
        "reply": reply,
    }


def _block(prefix, payload):
    return prefix + pack("<H", len(payload)) + payload


def _text():
    # Numeric ranges refer to the union of the TM model tables.
    for page, name, prefix, options, rule in [
        (27, "ESC -", b"\x1b-", [0, 1, 48, 49, 50], "取消、单线及 ASCII 数字别名"),
        (29, "ESC 3", b"\x1b3", [0, 1, 255], "零行距、最小正行距和字节上界"),
        (35, "ESC E", b"\x1bE", [0, 2, 255], "最低位决定强调，保留其余位"),
        (36, "ESC G", b"\x1bG", [0, 254, 255], "重叠打印开关保留高位"),
        (37, "ESC J", b"\x1bJ", [0, 1, 255], "按移动单位进纸的零值和边界"),
        (40, "ESC M", b"\x1bM", [1, 48, 49, 97, 98], "字体 B、数字别名及机型小字库"),
        (41, "ESC R", b"\x1bR", [1, 8, 17, 66, 82], "国际字符集连续区和非连续区"),
        (43, "ESC T", b"\x1bT", [0, 2, 3, 48, 49, 50, 51], "四个页模式方向含 ASCII 别名"),
        (45, "ESC V", b"\x1bV", [0, 2, 48, 49, 50], "取消及两种顺时针旋转设置"),
        (48, "ESC a", b"\x1ba", [0, 1, 48, 49, 50], "左中右对齐及数字别名"),
        (52, "ESC d", b"\x1bd", [0, 1, 255], "按行进纸的零值和边界"),
        (58, "ESC t", b"\x1bt", [1, 16, 66, 254, 255], "代码页标准、区域及用户区选择"),
        (230, "GS H", b"\x1dH", [0, 1, 2, 48, 49, 50, 51], "条码文字四种位置及数字别名"),
        (243, "GS f", b"\x1df", [0, 48, 49, 97, 98], "条码文字字体和机型小字库"),
        (246, "GS h", b"\x1dh", [1, 255], "条码高度最小值和最大值"),
        (251, "GS w", b"\x1dw", [2, 6, 69, 75], "窄条点数和不同打印密度下的扩展档"),
    ]:
        for n in options:
            yield _row(page, name, [n], prefix + bytes([n]), rule)
    for x, y in [(1, 1), (8, 1), (1, 8), (8, 8)]:
        yield _row(96, "GS !", [x, y], bytes([29, 33, 16 * (x - 1) + y - 1]), "横向与纵向倍率独立边界")
    for region in [(0, 0, 1, 1), (256, 255, 512, 257)]:
        yield _row(46, "ESC W", region, b"\x1bW" + pack("<4H", *region), "原点单位区域和跨字节坐标")
    yield _row(58, "TEXT", [" !#~"], b" !#~", "保留可打印 ASCII 两端和前导空格")
    for positions in [b"\x01", bytes(range(1, 33))]:
        yield _row(34, "ESC D", [positions.hex()], b"\x1bD" + positions + b"\0", "单个制表位与 32 个递增位置")
    glyph = b"\x02\x80\x00\x01\x1b\xff\x00"
    yield _row(19, "ESC &", [3, 126, 126, glyph.hex()], b"\x1b&\x03~~" + glyph, "末尾单字符，两列各三字节")
    for first, last in [(0x77, 0x7E), (0xFE, 0xA1)]:
        key = bytes([first, last])
        dots = b"\x80\x00\x01" * 24
        yield _row(
            87, "FS 2", [first, last, dots.hex()], b"\x1c2" + key + dots, "JIS 末码和中文区首码 24×24 字模"
        )
        yield _row(88, "FS ?", [first, last], b"\x1c?" + key, "按字码取消 JIS 末码或中文区首码")


def _devices():
    for page, form, args, fields, note in [
        (21, "ESC ( A <fn=48>", [48, 3, 10], [48, 48, 3, 10], "静音模式仍附周期与次数"),
        (22, "ESC ( A <fn=97>", [2, 1], [97, 2, 1], "预注册模式 B 一次"),
        (22, "ESC ( A <fn=97> <timed>", [1, 1, 50], [97, 100, 1, 1, 50], "定时格式固定 n 为 100"),
        (23, "ESC ( A <fn=98>", [49, 1, 100, 0, 1, 50], [98, 49, 1, 100, 0, 1, 50], "更换事件并取消蜂鸣"),
        (24, "ESC ( A <fn=99>", [0, 1, 50], [99, 48, 1, 100, 0, 1, 50], "固定事件头后禁用蜂鸣"),
    ]:
        yield _row(page, form, args, _block(b"\x1b(A", bytes(fields)), note)
    for events in [b"@1", b"@1A0B0C1"]:
        yield _row(
            74, "FS ( E <fn=64>", [events.hex()], _block(b"\x1c(E", b"@\x02" + events), "单个或四个页标事件"
        )
    yield _row(
        77,
        "FS ( L <fn=33>",
        [3, 300, 0, 0, 0, 0, 580],
        _block(b"\x1c(L", b"!3300;0;0;0;0;580;"),
        "布局 3 带非零纵向长度，纸宽 58 mm",
    )
    yield _row(83, "FS ( L <fn=80>", [10], _block(b"\x1c(L", b"P10"), "手册示例的两位十进制容差")
    for pairs in [b"\x01\x00", b"\x010\x021"]:
        yield _row(
            107, "GS ( D", [pairs.hex()], _block(b"\x1d(D", b"\x14" + pairs), "实时操作关闭及多项 ASCII 开关"
        )
    yield _row(231, "GS I", [49], b"\x1dI1", "机型 ID 的 ASCII 数字别名", "escPosStatus")
    for n in [20, 21, 50, 70, 148, 149, 178]:
        yield _row(
            245, "GS g 2", [n], b"\x1dg2\x00" + pack("<H", n), "可复位与累计维护计数器", "escPosCounter"
        )
    yield _row(239, "GS ^", [1, 0, 1], b"\x1d^\x01\x00\x01", "面板启动，单次执行和零间隔")
    for n, m in [(0, 0), (5, 50)]:
        yield _row(223, "GS C 0", [n, m], b"\x1dC0" + bytes([n, m]), "实际位数及五位补零")
    for a, b, n, r, c in [(65535, 0, 255, 1, 65535), (0, 0, 0, 0, 0)]:
        args = [a, b, n, r]
        yield _row(224, "GS C 1", args, b"\x1dC1" + pack("<HHBB", *args), "二进制计数器递减与停止")
        yield _row(
            226, "GS C ;", args + [c], b"\x1dC;" + f"{a};{b};{n};{r};{c};".encode(), "文本计数器递减与停止"
        )


def _settings():
    def setting(page, fn, args, payload, reason, suffix="", reply=None):
        wire = _block(b"\x1d(E", bytes([fn]) + payload)
        return _row(page, f"GS ( E <fn={fn}>" + suffix, args, wire, reason, reply)

    switches = b"\x0211111111\x0100000000"
    yield setting(111, 3, [switches.hex()], switches, "两项逆序写入，先全开再全关", " <records>")
    for key, val in [(5, 65535), (6, 1)]:
        yield setting(113, 5, [key, val], pack("<BH", key, val), "设置 5 的高端区及设置 6 的最小值")
    records = b"\x06\x0d\x00\x05\xfa\xff"
    yield setting(113, 5, [records.hex()], records, "逆序写入两种设置，高端区以小端字存储", " <records>")
    yield setting(114, 6, [6], b"\x06", "按编号读取另一种设置", reply="selected/customized/6")
    for code in [128, 255]:
        yield setting(118, 10, [code, code], bytes([code] * 2), "只删除单字符，区间端点相同")
    for item, value, suffix, note in [
        (49, "0123456789ABCDEF", "", "16 位 PIN 含十六进制字符"),
        (65, "!", " <item=65>", "最短蓝牙名称"),
        (65, "A" * 30 + "~", " <item=65>", "31 字节名称，末尾可打印上界"),
        (70, "0123456789", " <item=70>", "固定 10 字节且保留前导零"),
        (70, "Z", " <item=70 legacy>", "旧版一字节名称"),
        (73, "0", " <item=73>", "关闭设置，使用 ASCII 数字零"),
    ]:
        yield setting(121, 13, [value], bytes([item]) + value.encode(), note, suffix)
    yield setting(121, 13, [65, "ff"], b"A\xff", "旧版名称字节 255，不转为 UTF-8", " <legacy bytes>")
    yield setting(
        126,
        49,
        [48, 500, 35, 10, 460, 400, 55, 510],
        b"48;500;35;10;460;400;55;510;",
        "纸型 48 及八个分号终止的十进制字段",
    )
    for density in [1, 2, 3, 4, 5, 6]:
        for stop in ["Specified", "Arbitrary"]:
            if (density, stop) == (6, "Arbitrary"):
                continue
            literal = b'{"LinerFreeLabel":{"DensityLevel":"Level %d","StopPosition":"%s"}}' % (
                density,
                stop.encode(),
            )
            yield setting(128, 51, [density, stop], literal, "无底纸标签六种浓度与两种停纸方式")
    patterns = bytes([5, 1, 100, 0, 1, 1, 5, 0, 10, 1, 10, 0, 0])
    yield setting(130, 99, [patterns.hex()], patterns, "最高模式号与 100 单位的最长音段")
    yield _row(
        133,
        "GS ( H <fn=48>",
        ["0001"],
        _block(b"\x1d(H", b"000001"),
        "保留四位处理编号的前导零",
        "process/0001",
    )
    # SB-m30 ESC/POS Rev.B, pp. 76–77 lists m=49 for save too.
    for i in [1, 2, 3]:
        for fn in [i, 48 + i]:
            for m in [49] if i == 1 else [0, 48, 49]:
                yield _row(
                    160 + i,
                    f"GS ( M <fn={fn}>",
                    [m],
                    bytes([29, 40, 77, 2, 0, fn, m]),
                    "Epson SB-m30 第 77 页，存储区 49 或恢复默认值 0/48",
                )
    for height in [255, 1662]:
        yield _row(
            169,
            "GS ( P <fn=48>",
            [height],
            _block(b"\x1d(P", pack("<BHHHB", 48, 65535, height, 0, 1)),
            "低字节上界或示例机型的默认垂直范围",
        )


def _graphics():
    for fn in [1, 49]:
        yield _row(
            142,
            f"GS ( L <fn={fn}>",
            [51, 51],
            _block(b"\x1d(L", bytes([48, fn, 51, 51])),
            "360 dpi，横纵分辨率必须一致",
        )
    for page, fn in [(148, 66), (151, 69), (154, 82), (157, 85)]:
        for keys in [[32, 126], [126, 32]]:
            fields = keys if fn in (66, 82) else [*keys, 2, 1]
            yield _row(
                page,
                f"GS ( L <fn={fn}>",
                fields,
                _block(b"\x1d(L", bytes([48, fn, *fields])),
                "键码两端按序发送，打印时仅横向加倍",
            )
    # Width nine spans two bytes. BMP rows are DWORD padded and bottom-up.
    raster = bytes.fromhex("00800000ff000000")
    image = (
        b"BM"
        + pack("<IHHI", 62 + len(raster), 0, 0, 62)
        + pack("<IiiHHIIiiII", 40, 9, 2, 1, 1, 0, len(raster), 0, 0, 2, 2)
        + bytes.fromhex("00000000ffffff00")
        + raster
    )
    for page, fn in [(228, 67), (229, 83)]:
        yield _row(
            page,
            f"GS D <fn={fn}>",
            [90, 49, 48, image.hex()],
            bytes([29, 68, 48, fn, 48, 90, 49, 48, 49]) + image,
            "跨字节行宽，逐行填充到四字节",
        )
    for page, family, max_len in [(184, 0, 65532), (194, 2, 138), (211, 5, 3832), (216, 6, 3116)]:
        for count in sorted({1, min(max_len, 253), max_len}):
            data = (b"\0\xff\x7f\x80" * ((count + 3) // 4))[:count]
            yield _row(
                page,
                f"GS ( k <fn={family}80>",
                [data.hex()],
                _block(b"\x1d(k", bytes([48 + family, 80, 48]) + data),
                "二进制符号存储长度边界，含控制字节",
            )
    yield _row(
        199,
        "GS ( k <fn=380>",
        [73, b"1234567890123".hex()],
        _block(b"\x1d(k", b"3P0I1234567890123"),
        "全向堆叠码，首位取 1",
    )
    for kind, data in [(65, b"1234567"), (66, b"400638133393"), (67, b"01234567890"), (68, b"123456")]:
        yield _row(
            205,
            "GS ( k <fn=480>",
            [48, kind, data.hex()],
            _block(b"\x1d(k", b"4P00" + bytes([kind]) + data),
            "复合码线性部分，按类型省略校验位",
        )


def _linear():
    common = [
        (0, b"012345678905", "UPC-A 含校验位"),
        (1, b"123456", "UPC-E 省略系统码和校验位"),
        (1, b"04252614", "UPC-E 含系统码和校验位"),
        (1, b"04210000526", "UPC-E 输入未压缩的 11 位"),
        (1, b"042100005264", "UPC-E 输入未压缩的 12 位"),
        (2, b"4006381333931", "EAN-13 含校验位"),
        (3, b"12345670", "EAN-8 含校验位"),
        (4, b"A", "Code 39 单字符"),
        (4, b"A$%+./-2", "Code 39 允许的符号"),
        (5, b"09", "ITF 最短偶数字符"),
        (6, b"C9:$D", "CODABAR 的 C 和 D 起止字符与符号"),
    ]
    long_only = [
        (69, b"A" * 255, "Code 39 长度字节上界"),
        (70, b"09" * 127, "ITF 最大偶数长度"),
        (72, b"\x00\x7f", "Code 93 控制字符两端"),
        (73, b"{A\x01{Bz{C12", "Code 128 在 A、B、C 之间切换"),
        (73, b"{B01{{A", "Code 128 转义字面花括号"),
        (74, b"(01)01234567890128", "GS1-128 在 AI 01 中明确给出校验位"),
        (75, b"0000000000000", "全向码保留全部前导零"),
        (76, b"9999999999999", "截短码保留十三位上界"),
        (77, b"1000000000000", "受限码首位取 1"),
        (78, b"(10)ABC", "扩展码含括号内的应用标识和字母"),
        (79, b"\0", "Code 128 自动模式的单字节零"),
    ]
    entries = [*common, *((65 + i, data, note) for i, data, note in common), *long_only]
    for m, data, note in entries:
        arg = data.hex() if m in (72, 73, 74, 79) else data.decode("ascii")
        suffix = data + b"\x00" if m < 7 else bytes([len(data)]) + data
        yield _row(248, f"GS k <m={m}>", [arg], bytes([29, 107, m]) + suffix, note)


def cases():
    yield from _text()
    yield from _devices()
    yield from _settings()
    yield from _graphics()
    yield from _linear()
