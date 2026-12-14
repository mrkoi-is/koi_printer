"""TM manual examples complementing the ESC/POS choice fields.

No runtime import of catalog metadata, implementation, or observed results.
Rows refer to the Epson TM command table. SB-m30 references use Rev.B.
"""

from struct import pack


def _case(page, name, args, wire, rule, reply=None):
    return dict(
        page=page, form=name, args=list(map(str, args)),
        expected=wire, rule=rule, reply=reply,
    )


def _frame(head, data):
    return head + pack("<H", len(data)) + data


def _text():
    # ESC & Font C: 8 x 16, eight columns with two vertical bytes each.
    glyph = b"\x08" + b"\xaa\x55" * 8
    yield _case(19, "ESC &", [2, 65, 65, glyph.hex()], b"\x1b&\x02AA" + glyph, "字库 C，每列两字节")
    for n in (2, 3, 4, 50, 51, 52):
        yield _case(40, "ESC M", [n], bytes([27, 77, n]), "西文字体 C、D、E 及 ASCII 别名")
        yield _case(243, "GS f", [n], bytes([29, 102, n]), "条码文字字体 C、D、E 及 ASCII 别名")
    for n in (2, 50):
        yield _case(65, "FS ( A <fn=48>", [n], bytes([28, 40, 65, 2, 0, 48, n]), "汉字字体 C 两种写法")
    for n in (*range(2, 8), *range(9, 17), *range(67, 76)):
        yield _case(41, "ESC R", [n], bytes([27, 82, n]), "普通与南亚机型的国际字符集")
    for n in (*range(2, 9), *range(11, 16), *range(17, 27), *range(30, 54), *range(67, 76), 82):
        yield _case(58, "ESC t", [n], bytes([27, 116, n]), "日文、南亚及其他机型的代码页区段")
    for c2 in (64, 126, 128, 158):
        key = bytes([236, c2])
        pattern = b"\x81\x00\x81" * 24
        yield _case(87, "FS 2", [236, c2, pattern.hex()], b"\x1c2" + key + pattern, "Shift JIS 两段边界，24 点汉字")
        yield _case(88, "FS ?", [236, c2], b"\x1c?" + key, "取消 Shift JIS 两段边界字码")
    for n in (4, 5, 68, *range(70, 75), 76):
        yield _case(251, "GS w", [n], bytes([29, 119, n]), "条码模块宽度的点数及扩展密度")
    for m in (2, 48, 49):
        yield _case(223, "GS C 0", [5, m], bytes([29, 67, 48, 5, m]), "五位计数文字的对齐及补位")


def _device():
    # C=255, t1 in [1,50] or 255, t2 in [1,50]. No buzzer is triggered.
    for t1 in (*range(1, 51), 255):
        for reason in (50, 51):
            args = [reason, 1, 100, 255, t1, 10]
            yield _case(23, "ESC ( A <fn=98>", args, _frame(b"\x1b(A", bytes([98, *args])),
                        "两种离线原因各自配完整发声时间表")
        yield _case(24, "ESC ( A <fn=99>", [255, t1, 10],
                    _frame(b"\x1b(A", bytes([99, 48, 1, 100, 255, t1, 10])), "固定事件的发声时间及特殊值")
    yield _case(98, "GS ( A", [0, 64], bytes([29, 40, 65, 2, 0, 0, 64]), "自动纸张布局测试")
    for rate in (1200, 2400, 4800, 38400, 57600):
        yield _case(119, "GS ( E <fn=11>", [rate], _frame(b"\x1d(E", b"\x0b\x01" + str(rate).encode("ascii")),
                    "机型对应的串行速率按十进制逐字符发送")
    pin = bytes([128, 129, 254, 255])
    yield _case(121, "GS ( E <fn=13> <legacy bytes>", [49, pin.hex()],
                _frame(b"\x1d(E", b"\x0d\x31" + pin), "仅旧版 3.01 及以前的 PIN 字节范围")
    for bits in (b"00000000", b"11111111", b"22222222", b"21021021", b"10210210"):
        yield _case(111, "GS ( E <fn=3>", [1, *bits], _frame(b"\x1d(E", b"\x03\x01" + bits),
                    "开关 1 按位 8 到位 1 发送，0 关闭、1 开启、2 不改")
    for n in (2, 3, 50, 51):
        yield _case(231, "GS I", [n], bytes([29, 73, n]), "单字节类型与版本 ID", "escPosStatus")
    for n in (33, 35, 36, 96, 110):
        yield _case(231, "GS I", [n], bytes([29, 73, n]), "设备信息 A 使用选择器标识", f"selected/id/{n}")
    for n in (65, 66, 67, 68, 69, 111, 112):
        yield _case(231, "GS I", [n], bytes([29, 73, n]), "设备信息 B 的字符串回复", "escPosIdentity")
    # The universal tables describe categories. 110/111 are separately
    # documented in SB-m30 Rev.B pp.116–118, with totals at 238/239.
    for n in (*range(10, 80), 110, 111):
        note = "SB-m30 切纸计数" if n >= 110 else "通用维护类别编号，具体机型另查"
        if n not in (20, 21, 22, 50, 70):
            yield _case(244, "GS g 0", [n], b"\x1dg0\0" + pack("<H", n), note + "，复位格式")
        for code in [n, n + 128]:
            if code not in (20, 21, 50, 70, 148, 149, 178, 198):
                yield _case(245, "GS g 2", [code], b"\x1dg2\0" + pack("<H", code),
                            note + ("，可复位读数" if code == n else "，累计读数"), "escPosCounter")


def _paper():
    for mode in (1, 2):
        fields = [mode, 400, 0, 0, 0, 0, 580]
        record = b"!" + bytes([48 + mode]) + b"400;0;0;0;0;580;"
        yield _case(77, "FS ( L <fn=33>", fields, _frame(b"\x1c(L", record), "标签间隙或标签黑标，纵长 40 mm")
    for origin in ["64", ""]:
        args = [origin, 500, 35, 60, 20, 400, 55, 450]
        record = b"1" + origin.encode("ascii") + b";500;35;60;20;400;55;450;"
        yield _case(126, "GS ( E <fn=49>", args, _frame(b"\x1d(E", record),
                    "标签底边为原点或沿用该原点，省略时保留首个分号")
    for args, document in [
        (["", "Specified"], b'{"LinerFreeLabel":{"StopPosition":"Specified"}}'),
        ([2, ""], b'{"LinerFreeLabel":{"DensityLevel":"Level 2"}}'),
    ]:
        yield _case(128, "GS ( E <fn=51>", args, _frame(b"\x1d(E", b"\x33" + document),
                    "只写一项无底纸标签设置，未选项不进入 JSON")


def _graphics():
    for name, prefix, size in [("GS ( L", b"\x1d(L", 2), ("GS 8 L", b"\x1d8L", 4)]:
        for page, fn in [(149, 67), (155, 83), (158, 112)]:
            stored = fn != 112
            # One colour in the stored record, one pixel byte per row.
            fields = [65, 66, 1] if stored else [1, 1, 49]
            payload = (b"1" if stored else b"") + b"\xaa\x55"
            body = bytes([48, fn, 52, *fields, 8, 0, 2, 0]) + payload
            wire = prefix + len(body).to_bytes(size, "little") + body
            yield _case(page, f"{name} <fn={fn}>", [52, *fields, 8, 2, payload.hex()], wire,
                        "多阶模式单色面，两行光栅与短、长长度头")
    # 8 x 1, 1bpp Windows BMP, with a two-colour palette and a padded row.
    bmp = (b"BM" + pack("<IHHI", 66, 0, 0, 62) + pack("<IiiHHIIiiII", 40, 8, 1, 1, 1, 0, 4, 0, 0, 2, 2)
           + bytes.fromhex("00000000ffffff0066000000"))
    for page, fn in [(228, 67), (229, 83)]:
        yield _case(page, f"GS D <fn={fn}>", [65, 66, 52, bmp.hex()],
                    bytes([29, 68, 48, fn, 48, 65, 66, 52, 49]) + bmp, "标准模式下将 BMP 转为多阶图形")
    data = b"(10)ABC"
    yield _case(199, "GS ( k <fn=380>", [76, data.hex()], _frame(b"\x1d(k", b"3P0L" + data),
                "堆叠扩展码携带批次应用标识")
    for component in (65, 66):
        yield _case(205, "GS ( k <fn=480>", [49, component, data.hex()],
                    _frame(b"\x1d(k", bytes([52, 80, 48, 49, component]) + data),
                    "复合码二维部分自动选择或固定 CC-C")


def cases():
    yield from _text()
    yield from _device()
    yield from _paper()
    yield from _graphics()
