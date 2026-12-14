"""Epson TM command table, positions in the 2026-12-13 reference.

Inputs are public API fields. Wire octets and value domains below follow
the reference tables directly, without invoking a renderer or its samples.
Only the union of the referenced printer profiles is being tested.
"""

from itertools import product
from struct import pack


def _case(row, form, args, expected, rule, **extra):
    return dict(page=str(row), form=form, args=[str(x) for x in args], expected=expected, rule=rule, **extra)


def _framed(prefix, body):
    return prefix + pack("<H", len(body)) + body


def _basic():
    # For these settings all 256 wire values are permitted. The semantics
    # of e.g. the low bit and model-dependent masks require separate tests.
    for row, form, prefix in (
        (15, "ESC SP", b"\x1b "),
        (16, "ESC !", b"\x1b!"),
        (18, "ESC %", b"\x1b%"),
        (31, "ESC =", b"\x1b="),
        (38, "ESC K", b"\x1bK"),
        (44, "ESC U", b"\x1bU"),
        (49, "ESC c 3", b"\x1bc3"),
        (50, "ESC c 4", b"\x1bc4"),
        (51, "ESC c 5", b"\x1bc5"),
        (53, "ESC e", b"\x1be"),
        (61, "ESC {", b"\x1b{"),
        (62, "FS !", b"\x1c!"),
        (91, "FS W", b"\x1cW"),
        (222, "GS B", b"\x1dB"),
        (240, "GS a", b"\x1da"),
        (241, "GS b", b"\x1db"),
        (247, "GS j", b"\x1dj"),
    ):
        for n in range(-1, 257):
            yield _case(
                row,
                form,
                [n],
                prefix + bytes([n]) if 0 <= n <= 255 else None,
                "单字节参数保留各位，拒绝边界外值",
            )
    for row, form, prefix, allowed in (
        (7, "DLE ENQ", b"\x10\x05", (0, 1, 2)),
        (32, "ESC ?", b"\x1b?", range(32, 127)),
        (57, "ESC r", b"\x1br", (0, 1, 48, 49)),
        (59, "ESC u", b"\x1bu", (0, 48)),
        (85, "FS -", b"\x1c-", (0, 1, 2, 48, 49, 50)),
        (89, "FS C", b"\x1cC", (0, 1, 2, 48, 49, 50)),
        (220, "GS /", b"\x1d/", (0, 1, 2, 3, 48, 49, 50, 51)),
        (235, "GS T", b"\x1dT", (0, 1, 48, 49)),
        (236, "GS V", b"\x1dV", (0, 1, 48, 49)),
        (249, "GS r", b"\x1dr", (1, 2, 4, 49, 50, 52)),
    ):
        for n in range(-1, 257):
            yield _case(
                row, form, [n], prefix + bytes([n]) if n in allowed else None, "功能选择值、数字别名及保留值"
            )
    for row, form, prefix in (
        (17, "ESC $", b"\x1b$"),
        (97, "GS $", b"\x1d$"),
        (225, "GS C 2", b"\x1dC2"),
        (232, "GS L", b"\x1dL"),
        (237, "GS W", b"\x1dW"),
    ):
        for n in (-1, 0, 1, 255, 256, 32768, 65535, 65536):
            yield _case(
                row, form, [n], prefix + pack("<H", n) if 0 <= n <= 65535 else None, "无符号十六位小端与越界"
            )
    for row, form, prefix in [(47, "ESC \\", b"\x1b\\"), (238, "GS \\", b"\x1d\\")]:
        for n in (-32769, -32768, -256, -1, 0, 1, 256, 32767, 32768):
            yield _case(
                row,
                form,
                [n],
                prefix + pack("<h", n) if -32768 <= n <= 32767 else None,
                "相对偏移按二进制补码小端发送",
            )
    for row, form, prefix in (
        (90, "FS S", b"\x1cS"),
        (233, "GS P", b"\x1dP"),
        (252, "GS z 0", b"\x1dz0"),
    ):
        for a, b in product((0, 1, 127, 255), repeat=2):
            yield _case(row, form, [a, b], prefix + bytes([a, b]), "双字节字段顺序和边界")
    for row, form, wire in [
        (63, "FS &", b"\x1c&"),
        (86, "FS .", b"\x1c."),
        (221, "GS :", b"\x1d:"),
        (242, "GS c", b"\x1dc"),
        (60, "ESC v", b"\x1bv"),
        (9, "DLE DC4 <fn=2>", b"\x10\x14\x02\x01\x08"),
        (10, "DLE DC4 (fn=3)", b"\x10\x14\x03\x00\x00\x00\x01\x00"),
        (12, "DLE DC4 <fn=8>", bytes([16, 20, 8, 1, 3, 20, 1, 6, 2, 8])),
        (6, "DLE EOT <n=8>", b"\x10\x04\x08\x03"),
    ]:
        yield _case(row, form, [], wire, "固定功能号及保留字节")
        yield _case(row, form, ["1"], None, "拒绝多余参数")
    for n in (7, 18):
        for a in (1, 2):
            yield _case(6, f"DLE EOT <n={n}>", [a], bytes([16, 4, n, a]), "扩展查询附目标编号")
    for pin, interval in product((0, 1), (1, 2, 8)):
        yield _case(
            8, "DLE DC4 <fn=1>", [pin, interval], bytes([16, 20, 1, pin, interval]), "抽屉脉冲引脚和间隔"
        )
    for pin in (0, 1, 48, 49):
        yield _case(56, "ESC p", [pin, 12, 34], bytes([27, 112, pin, 12, 34]), "脉冲开关周期独立字段")
    for m, n in product((0, 1, 48, 49), repeat=2):
        yield _case(25, "ESC ( Y", [m, n], bytes([27, 40, 89, 2, 0, m, n]), "批量与方向可分别使用数字别名")
    for mode, group in zip((65, 97, 103), "BCD"):
        for m in [mode, mode + 1]:
            for feed in (0, 1, 255):
                yield _case(236, f"GS V <{group}>", [m, feed], bytes([29, 86, m, feed]), "切纸功能及额外距离")
    for m in (0, 1, 2, 3, 48, 49, 50, 51):
        yield _case(94, "FS p", [1, m], bytes([28, 112, 1, m]), "存储图形缩放及数字别名")
    yield _case(223, "GS C 0", [4, 1], b"\x1dC0\x04\x01", "计数器最小位数及对齐")
    yield _case(
        224, "GS C 1", [258, 513, 2, 3], b"\x1dC1\x02\x01\x01\x02\x02\x03", "起止值按字发送，步长与重复数为字节"
    )
    yield _case(226, "GS C ;", [1, 254, 2, 3, 4], b"\x1dC;1;254;2;3;4;", "可变长度计数器字段用分号终止")
    yield _case(239, "GS ^", [2, 4, 0], b"\x1d^\x02\x04\x00", "宏执行次数、间隔与方式")
    yield _case(245, "GS g 2", [198], b"\x1dg2\x00\xc6\x00", "读取维护计数器", reply="escPosCounter")
    yield _case(244, "GS g 0", [198], None, "总量计数器不支持复位")
    yield _case(231, "GS I", [1], b"\x1dI\x01", "查询机型标识")
    yield _case(34, "ESC D", ["04 08 0C"], b"\x1bD\x04\x08\x0c\x00", "制表位仅末尾附 NUL")
    for m, reply in [
        (1, "escPosBasicAsb"),
        (2, "escPosExtendedAsb"),
        (4, "escPosOffline"),
        (5, "escPosBattery"),
    ]:
        yield _case(11, "DLE DC4 <fn=7>", [m], bytes([16, 20, 7, m]), "实时查询选择对应回包", reply=reply)
    for n in (20, 21, 22, 50, 70):
        yield _case(244, "GS g 0", [n], bytes([29, 103, 48, 0, n, 0]), "可复位维护计数器")
    for row, form, args, hexbytes in (
        (19, "ESC &", [3, 65, 66, "0101020302040506070809"], "1b260341420101020302040506070809"),
        (21, "ESC ( A <fn=48>", [49, 2, 10], "1b284104003031020a"),
        (22, "ESC ( A <fn=97>", [1, 2], "1b28410300610102"),
        (22, "ESC ( A <fn=97> <timed>", [2, 3, 4], "1b284105006164020304"),
        (23, "ESC ( A <fn=98>", [48, 1, 100, 255, 3, 4], "1b2841070062300164ff0304"),
        (24, "ESC ( A <fn=99>", [255, 3, 4], "1b2841070063300164ff0304"),
    ):
        yield _case(row, form, args, bytes.fromhex(hexbytes), "多字节字段、固定选择器及记录长度")


def _graphics():
    for row, form, prefix in [(234, "GS Q 0", b"\x1dQ0"), (250, "GS v 0", b"\x1dv0")]:
        for m in (0, 1, 2, 3, 48, 49, 50, 51):
            for w, h in [(1, 1), (2, 3), (1, 256)]:
                data = (b"\x00\x1b\xff" * (w * h))[: w * h]
                yield _case(
                    row,
                    form,
                    [m, w, h, data.hex()],
                    prefix + pack("<BHH", m, w, h) + data if row != 234 or h <= 16 else None,
                    "行宽以字节计，保留图形中的控制字节",
                )
                yield _case(row, form, [m, w, h, data.hex() + "01"], None, "行宽乘行数与图像字节数不符")
    for x, y in ((1, 1), (2, 3), (8, 8)):
        data = b"\x1b\x80\x00\xff\x0a\x1c\x1d\x00" * (x * y)
        yield _case(219, "GS *", [x, y, data.hex()], bytes([29, 42, x, y]) + data, "下载点阵按列排列")
        img = pack("<HH", x, y) + data
        yield _case(95, "FS q", [img.hex()], b"\x1cq\x01" + img, "图形记录含宽高，自动统计记录数")
        yield _case(95, "FS q <image>", [x, y, data.hex()], b"\x1cq\x01" + img, "图形尺寸拆分传入")
        yield _case(95, "FS q", [(img * 2).hex()], b"\x1cq\x02" + img * 2, "图形连续记录计数")
    for base, fn in [(147, 65), (153, 81)]:
        for i, args, payload in [(0, [], b"CLR"), (1, [65, 66], b"AB"), (4, [65, 66, 1, 2], b"AB\x01\x02")]:
            yield _case(
                base + i,
                f"GS ( L <fn={fn + i}>",
                args,
                _framed(b"\x1d(L", bytes([48, fn + i]) + payload),
                "图形目录的清除、按键删除与缩放打印",
            )
    yield _case(152, "GS ( L <fn=80>", [], bytes([29, 40, 76, 4, 0, 48, 80, 75, 67]), "查询下载键码列表")
    for row, first in [(149, 67), (155, 83), (158, 112)]:
        for col, long, wide in product((0, 1), (False, True), (False, True)):
            fn = first + col
            w, h = (9, 2) if wide else (1, 1)
            n = w * ((h + 7) // 8) if col else ((w + 7) // 8) * h
            bits = bytes(range(128, 128 + n))
            stored = first != 112
            fields = [65, 66, 1] if stored else [1, 2, 49]
            payload = (b"1" if stored else b"") + bits
            body = bytes([48, fn, 48, *fields]) + pack("<HH", w, h) + payload
            prefix = b"\x1d8L" if long else b"\x1d(L"
            wire = prefix + len(body).to_bytes(4 if long else 2, "little") + body
            name = f"GS {'8' if long else '('} L <fn={fn}>"
            args = ([] if col else [48]) + fields + [w, h]
            yield _case(row + col, name, args + [payload.hex()], wire, "列与行式位图、两字节和四字节长度")
            yield _case(row + col, name, args + [payload.hex() + "ff"], None, "按图像布局校验像素数")
    # One monochrome, bottom-up, DWORD-aligned BMP with a two-entry palette.
    bmp = (
        b"BM"
        + pack("<IHHI", 66, 0, 0, 62)
        + pack("<IiiHHIIiiII", 40, 8, 1, 1, 1, 0, 4, 0, 0, 2, 2)
        + bytes.fromhex("00000000ffffff00a5000000")
    )
    for row, fn in [(228, 67), (229, 83)]:
        yield _case(
            row,
            f"GS D <fn={fn}>",
            [65, 66, 48, bmp.hex()],
            bytes([29, 68, 48, fn, 48, 65, 66, 48, 49]) + bmp,
            "完整 BMP 文件头、调色板、行填充",
        )
        yield _case(row, f"GS D <fn={fn}>", [65, 66, 48, bmp[:-1].hex()], None, "截断 BMP 必须拒绝")


def _symbols():
    # The hundreds digit selects cn; the last two digits identify fn.
    def symbol(row, index, args, payload, rule, **extra):
        family, op = divmod(index, 100)
        expected = None if payload is None else _framed(b"\x1d(k", bytes([48 + family, op]) + payload)
        return _case(row, f"GS ( k <fn={index:03d}>", args, expected, rule, **extra)

    for row, index, domain in (
        (178, 65, range(31)),
        (179, 66, [0, *range(3, 91)]),
        (180, 67, [2, 3, 4]),
        (181, 68, [2, 3, 4]),
        (183, 70, [0, 1]),
        (187, 165, [49, 50, 51]),
        (188, 167, range(1, 17)),
        (189, 169, range(48, 52)),
        (193, 265, range(50, 55)),
        (197, 367, [2, 3, 4]),
        (202, 467, [2, 3, 4]),
        (204, 472, [0, 1, 2, 3, 48, 49, 50, 51, 97, 98]),
        (209, 567, range(2, 17)),
        (210, 569, range(5, 96)),
        (215, 667, range(2, 17)),
    ):
        for n in domain:
            yield symbol(
                row, index, [n], bytes([n, 0]) if index == 165 else bytes([n]), "符号尺寸、模式或纠错字段"
            )
        for n in (-1, 256):
            yield symbol(row, index, [n], None, "拒绝超出字节表示的参数")
    for m in (48, 49):
        for n in range(0, 58):
            ok = (48 <= n <= 56) if m == 48 else (1 <= n <= 40)
            yield symbol(182, 69, [m, n], bytes([m, n]) if ok else None, "PDF417 级别与比例分别限值")
    for m in (0, 1, 48, 49):
        for n in range(34):
            ok = not n or (4 <= n <= 32 if m in (0, 48) else 1 <= n <= 4)
            yield symbol(208, 566, [m, n], bytes([m, n]) if ok else None, "Aztec 全模式和紧凑模式层数")
        sizes = (
            [
                (n, n)
                for n in (
                    10,
                    12,
                    14,
                    16,
                    18,
                    20,
                    22,
                    24,
                    26,
                    32,
                    36,
                    40,
                    44,
                    48,
                    52,
                    64,
                    72,
                    80,
                    88,
                    96,
                    104,
                    120,
                    132,
                    144,
                )
            ]
            if m in (0, 48)
            else [(8, 18), (8, 32), (12, 26), (12, 36), (16, 36), (16, 48)]
        )
        for w, h in [(0, 0), *sizes] if m in (0, 48) else [(8, 0), (12, 0), (16, 0), *sizes]:
            yield symbol(214, 666, [m, w, h], bytes([m, w, h]), "Data Matrix 方形与矩形尺寸")
    for row, index in [(198, 371), (203, 471)]:
        for w in (0, 256):
            yield symbol(row, index, [w], pack("<H", w), "符号最大宽度小端数")
    for family, first, reply in [
        (0, 184, "pdf417"),
        (1, 190, "qrCode"),
        (2, 194, "maxiCode"),
        (3, 199, "gs1DataBar"),
        (4, 205, "composite"),
        (5, 211, "aztec"),
        (6, 216, "dataMatrix"),
    ]:
        if family in (3, 4):
            raw = b"0123456789012"
            prefix = [72] if family == 3 else [48, 72]
        else:
            raw = b"K123"
            prefix = []
        yield symbol(
            first,
            100 * family + 80,
            [*prefix, raw.hex()],
            bytes([48, *prefix]) + raw,
            "存储符号时标注类型和精确长度",
        )
        yield symbol(first + 1, 100 * family + 81, [], b"0", "打印符号时不发起尺寸查询", reply=None)
        yield symbol(first + 2, 100 * family + 82, [], b"0", "尺寸查询返回对应符号族", reply="symbol/" + reply)
    for n in [1, 252, 253, 254, 255, 256, 512]:
        raw = (b"\x00\x0a\xff\x1d" * ((n + 3) // 4))[:n]
        yield symbol(190, 180, [raw.hex()], b"0" + raw, "QR 二进制数据跨越单字节长度边界")


def _linear():
    types = {
        0: b"01234567890",
        1: b"0123456",
        2: b"400638133393",
        3: b"1234567",
        4: b"KOI-123",
        5: b"0102",
        6: b"A12B",
    }
    types.update({65 + n: v for n, v in types.items()})
    types.update(
        {
            72: b"AB",
            73: b"{C09",
            74: b"(01)0123456789012*",
            75: b"1234567890123",
            76: b"1234567890123",
            77: b"0123456789012",
            78: b"12345",
            79: b"A\x00\xff",
        }
    )
    for m, data in types.items():
        wire = bytes([29, 107, m]) + (data + b"\x00" if m < 7 else bytes([len(data)]) + data)
        arg = data.hex() if m in (72, 73, 74, 79) else data.decode()
        yield _case(248, f"GS k <m={m}>", [arg], wire, "功能 A 以 NUL 结尾，功能 B 显式写入长度")
        yield _case(248, "GS k", [m, data.hex()], wire, "原始字节和有类型的条码入口分别核对")
        yield _case(248, f"GS k <m={m}>", [""], None, "无载荷不能打印")
    for n in (7, 10, 64, 80, 255):
        yield _case(248, "GS k", [n, "3132"], None, "未定义的码制号")


def _paper():
    def fs(row, group, fn, args, payload, note):
        return _case(
            row,
            f"FS ( {group} <fn={fn}>",
            args,
            _framed(b"\x1c(" + group.encode(), bytes([fn]) + payload),
            note,
        )

    for m in (0, 1, 48, 49):
        yield fs(65, "A", 48, [m], bytes([m]), "选择汉字字体")
    for m in (1, 2, 49, 50):
        yield fs(67, "C", 48, [m], bytes([m]), "切换多字节编码")
    for m, a in product((0, 1), (0, 11, 20, 30, 41)):
        yield fs(68, "C", 60, [m, a], bytes([m, a]), "字体优先顺序与编号")
    for c in (48, 49):
        yield fs(70, "E", 60, [c], bytes([2, c]) + b"CLR", "清除页顶或页底标志")
        for n in (48, 49):
            yield fs(75, "E", 65, [c, n], bytes([2, c, n]), "标志临时开关")
    for c in (48, 49, 50):
        yield fs(71, "E", 61, [c], bytes([2, c]), "读取标志设置")
        yield fs(72, "E", 62, [65, 66, c, 5], bytes([2, 65, 66, c, 5]), "页顶标志对齐和走纸")
        yield fs(73, "E", 63, [65, 66, c], bytes([2, 65, 66, c]), "页底标志对齐")
    yield fs(74, "E", 64, ["40304131"], bytes([2, 64, 48, 65, 49]), "两项事件开关")
    yield fs(77, "L", 33, [0, 0, 0, 0, 0, 0, 580], b"00;0;0;0;0;580;", "小票布局与十分之一毫米纸宽")
    for n in (64, 80):
        yield fs(78, "L", 34, [n], bytes([n]), "读取布局单位")
    yield fs(79, "L", 48, [], b"0", "定位信息")
    for fn in (65, 66, 67):
        for m in range(48, 51 if fn == 67 else 50):
            yield fs(fn + 15, "L", fn, [m], bytes([m]), "剥离、切纸、下页起印位置")
    yield fs(83, "L", 80, [0], b"0", "十进制容差文本")
    for mask in (0, 1, 127, 255):
        yield _case(84, "FS ( e", [mask], bytes([28, 40, 101, 2, 0, 51, mask]), "扩展自动状态位掩码")
    for addr, length in [(0, 1), (255, 2), (512, 8), (1023, 1)]:
        data = bytes(range(32, 32 + length))
        offset = pack("<IH", addr, length)
        yield _case(92, "FS g 1", [addr, data.hex()], b"\x1cg1\0" + offset + data, "四字节地址及两字节长度")
        yield _case(93, "FS g 2", [addr, length], b"\x1cg2\0" + offset, "读取指定地址及长度")
    yield _case(87, "FS 2", [119, 33, "A5" * 72], b"\x1c2\x77\x21" + b"\xa5" * 72, "JIS 自定义字形")
    yield _case(88, "FS ?", [119, 33], b"\x1c?\x77\x21", "取消自定义字形")


def _control():
    def gs(row, group, fn, args, data, rule, suffix="", **opt):
        expected = None if data is None else _framed(b"\x1d(" + group.encode(), bytes([fn]) + data)
        return _case(row, f"GS ( {group} <fn={fn}>" + suffix, args, expected, rule, **opt)

    for sheet, kind in product([0, 1, 2, 48, 49, 50], [1, 2, 3, 49, 50, 51]):
        yield _case(98, "GS ( A", [sheet, kind], bytes([29, 40, 65, 2, 0, sheet, kind]), "测试纸与自检类型")
    for fn in range(7):
        for code in [fn, 48 + fn]:
            args = [code, 0]
            data = bytes([0, code, 0])
            if fn < 3:
                args.extend([65, 66])
                data += b"AB"
            if fn == 1:
                args.append("415a")
                data += b"AZ"
            if fn == 6:
                data += b"CLR"
            yield _case(
                100 + fn, f"GS ( C <fn={fn}>", args, _framed(b"\x1d(C", data), "NV 用户区二进制与十进制数字别名"
            )
    yield _case(107, "GS ( D", ["0101"], b"\x1d(D\x03\x00\x14\x01\x01", "实时指令开关对")
    for row, fn, payload in [(109, 1, b"IN"), (110, 2, b"OUT"), (125, 48, b"CLR")]:
        yield gs(row, "E", fn, [], payload, "设置模式固定确认码")
    for n in (1, 2):
        yield gs(111, "E", 3, [n, 48, 49, 50, 48, 49, 50, 48, 49], bytes([n]) + b"01201201", "八位开关从高到低")
        yield gs(112, "E", 4, [n], bytes([n]), "读取内存开关")
    yield gs(
        111,
        "E",
        3,
        ["013031323031323031023232323232323232"],
        b"\x0101201201\x0222222222",
        "多条开关记录",
        " <records>",
    )
    yield gs(113, "E", 5, [5, 258], b"\x05\x02\x01", "自定义值低位在前")
    yield gs(113, "E", 5, ["050201060000"], b"\x05\x02\x01\x06\x00\x00", "两项自定义值", " <records>")
    yield gs(114, "E", 6, [5], b"\x05", "读取自定义设置")
    for font, src, dst in product((10, 12, 17, 18), (30, 31, 48, 49), (30, 31, 48, 49)):
        valid = (src, dst) in ((30, 31), (31, 30), (48, 49), (49, 48))
        yield gs(
            115,
            "E",
            7,
            [font, src, dst],
            bytes([font, src, dst]) if valid else None,
            "编辑区与存储区必须不同，手册十进制 30/31 与历史 48/49 分开成对",
        )
    for fn in (8, 9):
        for font, w, h in ((10, 9, 3), (12, 12, 3), (17, 8, 2), (18, 10, 3)):
            if fn == 9:
                w, h = {10: (17, 2), 12: (24, 2), 17: (16, 1), 18: (24, 2)}[font]
            raw = b"\x1b" * (w * h)
            yield gs(
                fn + 108,
                "E",
                fn,
                [font, 128, 128, raw.hex()],
                bytes([h, 128, 128, w]) + raw,
                "每个字模携带点宽与纵向字节数",
            )
    yield gs(118, "E", 10, [128, 255], b"\x80\xff", "起止字码")
    for item, vals in [(1, [9600, 19200, 115200]), (2, [48, 49, 50]), (3, [48, 49]), (4, [55, 56])]:
        for value in vals:
            yield gs(
                119,
                "E",
                11,
                [value if item == 1 else chr(value)],
                bytes([item]) + (str(value).encode() if item == 1 else bytes([value])),
                "波特率使用十进制文本，其他参数为单字节",
                "" if item == 1 else f" <item={item}>",
            )
        yield gs(120, "E", 12, [item], bytes([item]), "串口参数查询")
    for item, value, suffix in [
        (49, "1234", ""),
        (65, "Printer A", " <item=65>"),
        (70, "ABCDEFGHIJ", " <item=70>"),
        (70, "ABC", " <item=70 legacy>"),
        (73, "1", " <item=73>"),
    ]:
        yield gs(121, "E", 13, [value], bytes([item]) + value.encode(), "按设置项写 ASCII 和历史长度", suffix)
    yield gs(121, "E", 13, [65, "8041"], b"A\x80A", "早期版本保留非 ASCII 名称字节", " <legacy bytes>")
    for item in (48, 49, 65, 70, 73):
        yield gs(122, "E", 14, [item], bytes([item]), "按选择器查询蓝牙参数")
    for item in (1, 32):
        for opt in (48, 49):
            yield gs(123, "E", 15, [item, opt], bytes([item, opt]), "USB 类与 IEEE1284 设备标识")
        yield gs(124, "E", 16, [item], bytes([item]), "USB 查询")
    yield gs(
        126,
        "E",
        49,
        [49, 500, 35, 10, 460, 400, 55, 510],
        b"49;500;35;10;460;400;55;510;",
        "纸宽和七个定位字段",
    )
    for unit in (64, 80):
        yield gs(127, "E", 50, [unit], bytes([unit]), "纸张布局单位")
    yield gs(
        128,
        "E",
        51,
        [6, "Arbitrary"],
        b'{"LinerFreeLabel":{"DensityLevel":"Level 6","StopPosition":"Arbitrary"}}',
        "无底纸标签设置 JSON",
    )
    yield gs(129, "E", 52, [0], b"\x00LinerFreeLabel\x00", "无底纸标签参数查询")
    tone = bytes([1, 1, 5] + [0] * 10)
    yield gs(130, "E", 99, [tone.hex()], tone, "蜂鸣模式编号与六对音调和时长")
    for n in range(1, 6):
        yield gs(131, "E", 100, [n], bytes([n]), "按编号读取蜂鸣模式")
    yield gs(133, "H", 48, ["K123"], b"0K123", "四字节处理标识")
    for n in (0, 1, 2, 48, 49, 50):
        yield gs(134, "H", 49, [n], bytes([48, n]), "离线事件通知")
    for row, group, fn, values in (
        (136, "K", 48, [0]),
        (137, "K", 49, range(256)),
        (138, "K", 50, [*range(12), *range(48, 58)]),
        (139, "K", 97, [0, 1, 2, 4, 48, 49, 50, 52, 128]),
        (165, "N", 48, [48, 49]),
        (166, "N", 49, [48, 49]),
    ):
        for n in values:
            yield gs(row, group, fn, [n], bytes([n]), "模式、浓度、速度及颜色单字节枚举")
    for m, a in product((0, 1, 48, 49), (48, 49)):
        yield gs(167, "N", 50, [m, a], bytes([m, a]), "阴影开关与颜色")
    yield gs(169, "P", 48, [256], pack("<HHHB", 65535, 256, 0, 1), "页模式区域高度，固定水平跨度")
    for fn, w in product((48, 49), (1, 2, 3)):
        y2 = 20 if fn == 48 else 125
        payload = pack("<HHHHBBB", 10, 20, 270, y2, 1, w, 48) + (b"0\x01" if fn == 49 else b"")
        yield gs(123 + fn, "Q", fn, [10, 20, 270, y2, 1, w], payload, "起止坐标与线宽，矩形含两个额外参数")
    for row, fn in [(174, 48), (175, 49), (176, 51)]:
        for m in range(2):
            args = [m] if fn == 48 else [m, 25]
            yield gs(row, "V", fn, args, bytes(args), "切纸、进纸后切纸、预设切纸")


def _standard():
    for page, form, wire in (
        (1, "HT", b"\t"),
        (2, "LF", b"\n"),
        (3, "FF (in Page mode)", b"\f"),
        (4, "FF (in Standard mode)", b"\f"),
        (3, "FF", b"\f"),
        (5, "CR", b"\r"),
        (13, "CAN", b"\x18"),
        (14, "ESC FF", b"\x1b\f"),
        (28, "ESC 2", b"\x1b2"),
        (30, "ESC <", b"\x1b<"),
        (33, "ESC @", b"\x1b@"),
        (39, "ESC L", b"\x1bL"),
        (42, "ESC S", b"\x1bS"),
        (54, "ESC i", b"\x1bi"),
        (55, "ESC m", b"\x1bm"),
        (99, "ACK", b"\x06"),
        (99, "NAK", b"\x15"),
        (99, "CAN <response>", b"\x18"),
    ):
        yield _case(page, form, [], wire, "控制字节及上下文别名")
        yield _case(page, form, [""], None, "无参数命令拒绝附加字段")
    yield _case(58, "TEXT", ["Koi 12"], b"Koi 12", "SDK 明文入口，ASCII 不做代码页转换")
    for n in range(1, 5):
        yield _case(6, "DLE EOT", [n], bytes([16, 4, n]), "四种实时状态选择器", reply="escPosPolledStatus")
    for i in (0, 1):
        yield _case(
            10, "DLE DC4 <fn=3> <pattern>", [1, 1, i, 5, 3], bytes([16, 20, 3, 1, 1, i, 5, 3]), "持续与单次蜂鸣"
        )
    for m in (0, 1, 32, 33):
        data = b"\x00\xfe" * (3 if m >= 32 else 1)
        yield _case(
            26, "ESC *", [m, 2, data.hex()], bytes([27, 42, m, 2, 0]) + data, "位图数据按列，每列一或三字节"
        )
    for page, form, prefix, n in [
        (27, "ESC -", b"\x1b-", 2),
        (29, "ESC 3", b"\x1b3", 7),
        (35, "ESC E", b"\x1bE", 1),
        (36, "ESC G", b"\x1bG", 1),
        (37, "ESC J", b"\x1bJ", 12),
        (40, "ESC M", b"\x1bM", 0),
        (41, "ESC R", b"\x1bR", 0),
        (43, "ESC T", b"\x1bT", 1),
        (45, "ESC V", b"\x1bV", 1),
        (48, "ESC a", b"\x1ba", 2),
        (52, "ESC d", b"\x1bd", 4),
        (58, "ESC t", b"\x1bt", 0),
        (230, "GS H", b"\x1dH", 3),
        (243, "GS f", b"\x1df", 1),
        (246, "GS h", b"\x1dh", 80),
        (251, "GS w", b"\x1dw", 3),
    ]:
        yield _case(page, form, [n], prefix + bytes([n]), "基础排版和条码参数，枚举另由第一批核验")
    yield _case(46, "ESC W", [1, 2, 300, 400], b"\x1bW\x01\x00\x02\x00\x2c\x01\x90\x01", "区域几何小端次序")
    yield _case(96, "GS !", [3, 2], b"\x1d!\x21", "宽高分别减一再装入高低半字节")
    for idx in range(5):
        for fn in (idx, idx + 48):
            args = [50, 50] if idx == 1 else []
            yield _case(
                141 + idx,
                f"GS ( L <fn={fn}>",
                args,
                _framed(b"\x1d(L", bytes([48, fn, *args])),
                "图形功能号数字与二进制别名",
                reply={0: "capacity/nvTotal", 3: "capacity/nvFree", 4: "capacity/downloadFree"}.get(idx),
            )
    yield _case(
        146, "GS ( L <fn=64>", [], b"\x1d(L\x04\x000@KC", "图形键码分块握手", reply="handshake/nvGraphicsKeys"
    )
    for mode in (1, 2, 3):
        for fn in (mode, 48 + mode):
            yield _case(
                160 + mode, f"GS ( M <fn={fn}>", [1], bytes([29, 40, 77, 2, 0, fn, 1]), "设置存取功能号两种别名"
            )


def cases():
    yield from _basic()
    yield from _graphics()
    yield from _symbols()
    yield from _linear()
    yield from _paper()
    yield from _control()
    yield from _standard()
