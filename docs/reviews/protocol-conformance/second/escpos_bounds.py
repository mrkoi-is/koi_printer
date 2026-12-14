"""Supplemental positive bounds from Epson's TM command tables.

Secondary reference for legacy model-specific limits (APG 10.13):
https://www.novopos.ch/client/EPSON/TM-T88V/APG/Guide_Roll%20Paper%201.0st_10.13.pdf
The current Epson pages use the command index row in each case. Limits are
per model, not a claim that a single printer accepts their Cartesian product.

Keep unresolved: GS ( E 52 does not define the domain of m. Generic byte
maxima for switch, user-setting, storage and buzzer selectors are not listed
options. GS ( Q 49 requires a strictly increasing rectangle on BOTH axes.
"""

from struct import pack


def _case(page, form, args, data, note, reply=None):
    return dict(
        page=page,
        form=form,
        args=list(map(str, args)),
        expected=data,
        rule=note,
        **({"reply": reply} if data is not None else {}),
    )


def _frame(prefix, body):
    return prefix + pack("<H", len(body)) + body


def _text():
    glyph = b"\x01\xff\x00\x80"
    yield _case(19, "ESC &", [3, 32, 32, glyph.hex()], b"\x1b&\x03  " + glyph, "首个可定义字符，单列字模")
    dots = b"\x00\xff\x80" * 24
    yield _case(87, "FS 2", [254, 254, dots.hex()], b"\x1c2\xfe\xfe" + dots, "中文字符区最末字码")
    yield _case(88, "FS ?", [254, 254], b"\x1c?\xfe\xfe", "取消中文字符区最末字码")
    for x, y, w, h in [(65535, 0, 1, 1), (0, 65535, 1, 1), (0, 0, 65535, 65535)]:
        args = [x, y, w, h]
        yield _case(46, "ESC W", args, b"\x1bW" + pack("<4H", *args), "页区域坐标或宽高的无符号字上界")
    for t1, t2 in [(0, 0), (255, 255)]:
        yield _case(56, "ESC p", [0, t1, t2], bytes([27, 112, 0, t1, t2]), "脉冲保持和关闭间隔的字节边界")
    # ESC ( A fn=48 TM-P60; fn=97 APG 10.13 pp.449-450.
    for page, op, args, body, rule in [
        (21, "ESC ( A <fn=48>", [58, 1, 10], [48, 58, 1, 10], "TM-P60 最高音色和单次蜂鸣"),
        (21, "ESC ( A <fn=48>", [58, 63, 255], [48, 58, 63, 255], "TM-P60 蜂鸣次数和周期上界"),
        (22, "ESC ( A <fn=97>", [7, 0], [97, 7, 0], "TM-T88V 缺纸音型，持续提示"),
        (22, "ESC ( A <fn=97>", [7, 255], [97, 7, 255], "TM-T20 预注册音型次数上界"),
        (
            22,
            "ESC ( A <fn=97> <timed>",
            [0, 50, 1],
            [97, 100, 0, 50, 1],
            "TM-U230 零次表示持续，独立音长和间隔",
        ),
        (22, "ESC ( A <fn=97> <timed>", [63, 1, 1], [97, 100, 63, 1, 1], "TM-U230 定时格式重复上界"),
        (23, "ESC ( A <fn=98>", [48, 1, 100, 255, 1, 1], [98, 48, 1, 100, 255, 1, 1], "离线蜂鸣最短间隔"),
        (24, "ESC ( A <fn=99>", [255, 50, 1], [99, 48, 1, 100, 255, 50, 1], "事件蜂鸣最短间隔"),
    ]:
        yield _case(page, op, args, _frame(b"\x1b(A", bytes(body)), rule)
    for m in (0, 33):
        for width in (1, 2400):
            pixels = (b"\xa5" if m == 0 else b"\x81\x00\x42") * width
            wire = b"\x1b*" + pack("<BH", m, width) + pixels
            yield _case(
                26, "ESC *", [m, width, pixels.hex()], wire, "机型列数 1 或 2400，按高度取每列一或三字节"
            )


def _settings():
    for left, right, feed in [(32, 126, 0), (126, 32, 255)]:
        for fn in (62, 63):
            args = [left, right, 49] + ([feed] if fn == 62 else [])
            wire = _frame(b"\x1c(E", bytes([fn, 2, *args]))
            yield _case(10 + fn, f"FS ( E <fn={fn}>", args, wire, "标志键码边界，页顶带附加进纸量")
        for fn in (0, 1, 2):
            args = [fn, 0, left, right]
            payload = b"\x20\xfe" if fn == 1 else b""
            wire = _frame(b"\x1d(C", bytes([0, *args]) + payload)
            if payload:
                args.append(payload.hex())
            yield _case(
                100 + fn,
                f"GS ( C <fn={fn}>",
                args,
                wire,
                "用户记录键和内容字节边界",
                "handshake/nvRecord" if fn == 2 else None,
            )
    yield _case(83, "FS ( L <fn=80>", [50], _frame(b"\x1c(L", b"P50"), "旧款 TM-P60 纵向容差 5 mm")
    yield _case(
        93,
        "FS g 2",
        [0, 1024],
        b"\x1cg2\0" + pack("<IH", 0, 1024),
        "地址零起读完整 1024 字节",
        "selected/byteCount/1024",
    )
    yield _case(94, "FS p", [255, 0], b"\x1cp\xff\0", "NV 图像序号 255，实际资源需事先定义")
    for key, value in [(1, 1), (5, 0)]:
        body = pack("<BBH", 5, key, value)
        yield _case(
            113, "GS ( E <fn=5>", [key, value], _frame(b"\x1d(E", body), "配置项 1 的最小值及配置项 5 的零值"
        )
    yield _case(
        114,
        "GS ( E <fn=6>",
        [1],
        _frame(b"\x1d(E", b"\x06\x01"),
        "读取第一项自定义设置",
        "selected/customized/1",
    )
    for fn, stride, count in [(8, 3, 12), (9, 2, 24)]:
        bitmap = b"\x80" * (stride * count)
        body = bytes([fn, stride, 255, 255, count]) + bitmap
        yield _case(
            108 + fn,
            f"GS ( E <fn={fn}>",
            [12, 255, 255, bitmap.hex()],
            _frame(b"\x1d(E", body),
            "12×24 字体只定义 255 号字模，分别按列和行组织",
        )
    for fn, page in [(49, 175), (51, 176)]:
        for extra in [0, 255]:
            args = [1, extra]
            yield _case(
                page, f"GS ( V <fn={fn}>", args, _frame(b"\x1d(V", bytes([fn, *args])), "切纸额外距离边界"
            )
    yield _case(
        224, "GS C 1", [0, 65535, 1, 255], b"\x1dC1\0\0\xff\xff\x01\xff", "二进制升序计数，最高终值和重复数"
    )
    yield _case(
        226, "GS C ;", [0, 65535, 1, 255, 0], b"\x1dC;0;65535;1;255;0;", "文本升序计数，最高终值和重复数"
    )
    yield _case(239, "GS ^", [255, 255, 0], b"\x1d^\xff\xff\0", "宏重复次数和等待时间各取 255")


def _page():
    for h in (1, 4800):
        data = pack("<BHHHB", 48, 65535, h, 0, 1)
        yield _case(
            169, "GS ( P <fn=48>", [h], _frame(b"\x1d(P", data), "单移动单位或高分辨率机型最大垂直范围"
        )
    # GS ( Q notes: only axis-aligned, distinct points. Orientation set
    # by ESC T determines which axis can reach 4799. Never combine maxima.
    for fn, shapes in [
        (48, [(0, 0, 4799, 0), (4799, 0, 0, 0), (0, 0, 0, 4799), (0, 4799, 0, 0)]),
        (49, [(0, 0, 1, 1), (4798, 0, 4799, 1), (0, 4798, 1, 4799)]),
    ]:
        for shape in shapes:
            data = pack("<B4HBBB", fn, *shape, 1, 1, 48) + (b"0\x01" if fn == 49 else b"")
            yield _case(
                123 + fn,
                f"GS ( Q <fn={fn}>",
                [*shape, 1, 1],
                _frame(b"\x1d(Q", data),
                "按起印方向分别取最长轴，直线双向，矩形两轴严格递增",
            )
    # Model-specific ranges in APG 10.13, pp.599, 601, 639–640, 650, 652.
    for page, idx in [(180, 67), (181, 68), (197, 367), (202, 467)]:
        cn, fn = divmod(idx, 100)
        frame = _frame(b"\x1d(k", bytes([48 + cn, fn, 8]))
        yield _case(page, f"GS ( k <fn={idx:03d}>", [8], frame, "PDF417、堆叠码或复合码模块参数上界")
    for page, cn in [(198, 3), (203, 4)]:
        for limit in (106, 3952):
            wire = _frame(b"\x1d(k", pack("<BBH", 48 + cn, 71, limit))
            yield _case(page, f"GS ( k <fn={cn}71>", [limit], wire, "TM-T88V 显式最大宽度的两个端点")
    digits = b"(01)0123456789012*"
    yield _case(
        205,
        "GS ( k <fn=480>",
        [48, 77, digits.hex()],
        _frame(b"\x1d(k", b"4P00M" + digits),
        "复合码线性组件为 GS1-128，应用标识 01 和自动校验位",
    )


def _bitmaps():
    # APG 10.13 pp.302,306. Model limits, not 65535 on every 16-bit axis.
    for w, h in [(1023, 1), (1, 576)]:
        pixels = b"\x5a" * (8 * w * h)
        wire = b"\x1cq\x01" + pack("<HH", w, h) + pixels
        yield _case(95, "FS q <image>", [w, h, pixels.hex()], wire, "TM-J2000 的 NV 图像横向或纵向上界")
    for w, h in [(255, 1), (1, 48)]:
        pixels = b"\x81" * (8 * w * h)
        wire = bytes([29, 42, w, h]) + pixels
        yield _case(219, "GS *", [w, h, pixels.hex()], wire, "TM-L90 4 系列下载点阵，两轴不同时取上界")
    for page, form, prefix, dimensions in [
        (234, "GS Q 0", b"\x1dQ0", [(4256, 1), (1, 16)]),
        (250, "GS v 0", b"\x1dv0", [(65535, 1), (1, 2303), (1, 4607)]),
    ]:
        for w, h in dimensions:
            pixels = b"\x81" * (w * h)
            yield _case(
                page,
                form,
                [0, w, h, pixels.hex()],
                prefix + pack("<BHH", 0, w, h) + pixels,
                "每行字节数与行数分开取手册端点，图像内无补列",
            )
    bmp = (
        b"BM"
        + pack("<IHHI", 66, 0, 0, 62)
        + pack("<IiiHHIIiiII", 40, 8, 1, 1, 1, 0, 4, 0, 0, 2, 2)
        + bytes.fromhex("00000000ffffff0081000000")
    )
    for page, fn in [(228, 67), (229, 83)]:
        for first, second in [(32, 126), (126, 32)]:
            wire = bytes([29, 68, 48, fn, 48, first, second, 48, 49]) + bmp
            yield _case(
                page, f"GS D <fn={fn}>", [first, second, 48, bmp.hex()], wire, "BMP 键码的可打印字符端点"
            )


def _planes():
    for name, prefix, width in [("GS ( L", b"\x1d(L", 2), ("GS 8 L", b"\x1d8L", 4)]:

        def record(page, fn, args, body, rule):
            wire = prefix + len(body).to_bytes(width, "little") + body
            return _case(page, f"{name} <fn={fn}>", args, wire, rule)

        for page, fn in [(149, 67), (150, 68), (155, 83), (156, 84)]:
            col = fn in (68, 84)
            for first, second, w, h, groups in [
                (32, 126, 8192, 1, 1),
                (126, 32, 1, 2304, 1),
                (40, 52, 8, 8, 2 if col else 4),
            ]:
                tone = 52 if groups == 4 else 48
                count = w * ((h + 7) // 8) if col else ((w + 7) // 8) * h
                planes = b"".join(bytes([49 + i]) + bytes([128 >> i]) * count for i in range(groups))
                body = bytes([48, fn, tone, first, second, groups]) + pack("<HH", w, h) + planes
                args = ([] if col else [tone]) + [first, second, groups, w, h, planes.hex()]
                yield record(page, fn, args, body, "图形存储的两轴独立上界及分色组，每组携带不同色号")
        # Function 112 allows 8192 columns or, on other models, 2400 rows.
        # APG 10.13 p.295 lists 2048 x 128 for 113 on TM-J2000/J2100.
        for page, fn, settings in [
            (158, 112, [(1, 1, 255, 8192, 1), (1, 1, 49, 1, 2400), (2, 1, 49, 8, 8)]),
            (159, 113, [(1, 1, 49, 2048, 1), (1, 1, 49, 1, 128), (2, 1, 49, 8, 8)]),
        ]:
            for bx, by, colour, w, h in settings:
                count = ((w + 7) // 8) * h if fn == 112 else w * ((h + 7) // 8)
                pixels = b"\x80" * count
                body = bytes([48, fn, 48, bx, by, colour]) + pack("<HH", w, h) + pixels
                args = ([48] if fn == 112 else []) + [bx, by, colour, w, h, pixels.hex()]
                yield record(page, fn, args, body, "打印缓冲区的光栅与列数据按各自机型和放大方向选择上界")


def cases():
    yield from _text()
    yield from _settings()
    yield from _page()
    yield from _bitmaps()
    yield from _planes()
    # Epson TM Notes, checked separately from individual unsigned 16-bit ranges.
    for line_width in (1, 2, 3):
        for x2, y2 in [(270, 125), (10, 20)]:
            yield _case(
                171,
                "GS ( Q <fn=48>",
                [10, 20, x2, y2, 1, line_width],
                None,
                "同一点及斜线均不构成有效横线或竖线",
            )
        for x2, y2 in [(9, 40), (10, 40), (11, 20), (11, 19)]:
            yield _case(
                172, "GS ( Q <fn=49>", [10, 20, x2, y2, 1, line_width], None, "矩形两个终点坐标均须严格递增"
            )
