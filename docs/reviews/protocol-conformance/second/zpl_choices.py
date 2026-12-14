"""Independent format, bar code and printer options per P1134473-11EN."""

from itertools import product
from string import digits, ascii_uppercase
from tool.conformance.second.zpl import _fields, _case


def cases():
    for code in digits + ascii_uppercase:
        yield _fields(154, "^CF", [code, "20", "12"], "字体标识数字和大写字母，机型可能没有相应字库")
        for orientation in "NRIB":
            yield _case(
                60,
                "^A",
                [code, orientation, "24", "12"],
                f"^A{code}{orientation},24,12",
                "四种方向，字体标识紧邻方向",
            )
    for d in "NRIB":
        for page, form, args in [
            (62, "^A@", [d, "28", "18", "E:LATIN.TTF"]),
            (74, "^B4", [d, "29", "B", "A"]),
            (111, "^BF", [d, "42", "3"]),
            (120, "^BL", [d, "56", "N"]),
            (135, "^BR", [d, "6", "3", "2", "77", "8"]),
            (140, "^BT", [d, "2", "2.6", "63", "3", "8"]),
            (208, "^FW", [d, "1"]),
        ]:
            yield _fields(page, form, args, "方向 " + d + " 与显式参数")
        for read, top in product("NY", repeat=2):
            for page, form in [
                (78, "^B5"),
                (83, "^B8"),
                (109, "^BE"),
                (114, "^BI"),
                (116, "^BJ"),
                (137, "^BS"),
            ]:
                yield _fields(page, form, [d, "73", read, top], "方向、可读行与上方标志")
            for digit in "NY":
                for page, form in [(66, "^B1"), (70, "^B3"), (126, "^BP")]:
                    yield _fields(page, form, [d, digit, "73", read, top], "第二位校验及解释行")
                for page, form in [(68, "^B2"), (85, "^B9"), (87, "^BA"), (142, "^BU")]:
                    yield _fields(page, form, [d, "73", read, top, digit], "末位校验及解释行")
            for mode in "NUAD":
                yield _fields("94–95", "^BC", [d, "73", read, top, "Y", mode], "Code 128 模式和解释行")
            for code in "ABCD":
                yield _case(
                    118, "^BK", [d, "Y", "73", read, top, code, code], None, "Codabar 校验位固定 N，拒绝 Y"
                )
                yield _fields(
                    118, "^BK", [d, "N", "73", read, top, code, code], "Codabar 起始与终止字符 " + code
                )
                yield _fields(122, "^BM", [d, code, "73", read, top, "N"], "MSI 校验方案 " + code)
            for kind in "013":
                yield _fields(150, "^BZ", [d, "73", read, top, kind], "邮政类型 " + kind)
    for page, form in [(64, "^B0"), (124, "^BO")]:
        for level in [
            "0",
            *[f"{n:02d}" for n in range(1, 100)],
            *map(str, range(101, 105)),
            *map(str, range(201, 233)),
        ]:
            yield _fields(page, form, ["B", "3", "Y", level, "N", "2", "AB"], "Aztec 扩展通道及完整位置参数")
    for pos in "NAB":
        for start in "A012345":
            yield _fields(74, "^B4", ["I", "49", pos, start], "解释行与起始模式")
    for cols, rows in [*((n, 6) for n in range(1, 31)), *((8, n) for n in range(3, 91) if n != 6)]:
        yield _fields(
            "79–80", "^B7", ["R", "3", "1", str(cols), str(rows), "N"], "PDF417 列数和行数，容量限制内"
        )
    for cols, rows in [*((n, 5) for n in range(2, 63)), *((12, n) for n in range(1, 23) if n != 5)]:
        yield _fields("90–91", "^BB", ["B", "5", "N", str(cols), str(rows), "A"], "CODABLOCK A 模式行列")
    for model in ("1", "2"):
        for reliability in "HQLM":
            yield _fields(128, "^BQ", ["N", model, "6", reliability, "2"], "QR 模型和纠错等级")
    for n in range(2, 23, 2):
        yield _fields(135, "^BR", ["N", "6", "2", "1", "68", str(n)], "DataBar 每行偶数个分段")
    for d, level in product(["", "R", "B"], ["0", "50", "80", "100", "140"]):
        yield _fields(
            "144–146", "^BX", [d, "3", level, "19", "19", "6", "", ""], "旧式 ECC 方形，省略转义和形状"
        )
    for page, form, values in [
        (208, "^FW", "R,0"),
        (202, "^FP", "H,4"),
        (163, "^CO", "N,1,0"),
        ("266–267", "^JJ", "1,1,p,f,e,e"),
        ("266–267", "^JJ", "1,2,l,e,d,d"),
        (315, "^PA", "1,0,1,0"),
        (324, "^PQ", "2,1,1,N,Y"),
        (374, "^XS", "Y,N"),
        (376, "^ZZ", "10,N"),
        (400, "^WR", "N,Y,N,Y,20"),
    ]:
        yield _fields(page, form, values.split(","), "开关与替代值")
    for a, b in product("NFSCL", repeat=2):
        if (a, b) != ("S", "C"):
            yield _fields(302, "^MF", [a, b], "开机及关闭打印头后的介质动作")
    for a in ("L", "R"):
        yield _fields(186, "^FB", ["380", "3", "2", a, "9"], "左右对齐及缩进")
    for n in range(1, 31):
        yield _fields("441–442", "^RW", [str(n), str(31 - n), "A1"], "功率参数表，实际范围受打印机限制")
    from itertools import permutations

    for letter in ascii_uppercase + digits:
        yield _fields(168, "^CW", [letter, "E:FONT.FNT"], "下载字体绑定标识")
    for letters in permutations(("A", "B", "R", "E", "NONE"), 4):
        if letters != ("E", "B", "R", "A"):
            yield _fields(160, "^CM", [*letters, ""], "互异别名及取消别名，未开启多别名")
    for page, cmd in [(64, "^B0"), (124, "^BO")]:
        for orient in "NRIB":
            yield _fields(page, cmd, [orient, "4", "N", "300", "N", "", ""], "Aztec Rune 不用扩展通道")
            yield _fields(page, cmd, [orient, "4", "N", "0", "Y", "", ""], "Aztec 菜单符号")
    for d in "NRIB":
        yield _fields(79, "^B7", [d, "4", "1", "7", "6", "N"], "PDF417 方向和行列")
        yield _fields(217, "^GS", [d, "79", "40"], "图形符号旋转")
        yield _fields(356, "^TB", [d, "129", "87"], "文本框旋转")
    for page, form, text in [
        ("144–146", "^BX", "R,3,,,,,,"),
        (201, "^FO <align>", "14,32,"),
        (205, "^FT <align>", "14,32,"),
        (202, "^FP", ",5"),
        (210, "^GB", "53,19,2,,0"),
        (210, "^GB", "53,19,2,B,0"),
        (213, "^GD", "77,43,5,B,L"),
        (213, "^GD", "77,43,5,B,R"),
        (214, "^GE", "83,26,2,B"),
        ("266–267", "^JJ", "1,0,p,f,e,e"),
        (278, "^JU", "A"),
        (378, "^KC", ",,,"),
        (294, "^LL", "23,"),
        ("298–299", "^MA", "R,N,150,0,M"),
        ("298–299", "^MA", ",,,,M"),
        (339, "^SL", "S,"),
        (343, "^SO", "2,-1,1,0,2,0,-20"),
        (346, "^SQ", "B,A,"),
        (351, "^ST", "04,02,2026,11,11,11,"),
    ]:
        yield _fields(page, form, text.split(","), "显式开关及空位的逗号语法")
    yield _case(341, "^SN", ["ABC9", "1", ""], "^FH_^SNABC9,1", "默认前导零策略")
    for code, unit in [("", "dots"), ("d", "dots"), ("i", "inches"), ("m", "millimeters")]:
        yield _fields(312, "^MU", [code], "单位小写例和默认值", after={"measurementUnit": unit})
        for letter in [code, code.upper()] if code else [""]:
            if letter == "d":
                continue  # Already present in the main resolution matrix.
            yield _fields(
                312,
                "^MU <dpi>",
                [letter, "150", "600"],
                "整倍分辨率换算及单位",
                after={"measurementUnit": unit},
            )
    for page, form, prefix in [(382, "^ND", ["1"]), (388, "^NS", [])]:
        net = "P,192.0.2.99,255.255.255.0,192.0.2.3,192.0.2.2,N,9999,20,6767".split(",")
        yield _fields(page, form, prefix + net, "网络开关关闭，使用文档保留地址")
    for dest, target in [("A", ""), ("B", ""), ("C", "k@example.org"), ("F", "192.0.2.55")]:
        for start, end in product(("", "N"), ("", "Y")):
            yield _fields("352–353", "^SX", ["B", dest, start, end, target, ""], "告警开关与目的地址")
    for size, key in [("40", "12345"), ("128", "123456789ABCD")]:
        yield _case(
            395,
            "^WE " + size,
            ["", "", "", key, "", "", ""],
            f"^WE{size},,,,{key}",
            "旧格式使用示例默认占位，测试串",
        )
    for length in ["N", *map(str, range(8)), *map(str, range(10, 17))]:
        yield _fields(
            "259–262", "^JH", ["D", "102", "Y", length, "N", "D", "1", "Y", "500000", "N"], "PAX 碳带长度表"
        )
    yield _case(
        "193,239",
        "^HV <binary>",
        ["9999", "1", "02", "03", ""],
        "^FH_^HV9999,1,_02,_03",
        "缺省回送频率",
        reply="verification/[2]/[3]/1/false",
    )
    for long in ("", "N"):
        yield _case(
            "243–244",
            "^HZ <object>",
            ["E:TEST.ZPL", long],
            "^HZO,E:TEST.ZPL" + (",N" if long else ""),
            "短文件名，XML 对象",
            reply="responseWindow",
        )
    for array, maximum in [("AB", 7), ("CDE", 4)]:
        for row, column in product(array, range(1, maximum + 1)):
            antenna = row + str(column)
            yield _fields(
                "415–417",
                "^HR <range>",
                ["START", "DONE", "B6", "F20", "A", "0", "30", antenna, antenna],
                "相同天线起止，ZE5xx 或 ZT4xx",
                reply="calibration/START/DONE",
            )
    for mode in ("M", ""):
        yield _fields(
            "415–417",
            "^HR <range>",
            ["START", "DONE", "B6", "F20", mode, "", "", "", ""],
            "手动或默认校准",
            reply="calibration/START/DONE",
        )
    for row, column in product("ABCDEF", range(1, 5)):
        if column != 1 or row not in "DEF":
            yield _fields("441–444", "^RW", ["10", "12", row + str(column)], "R110Xi4 可用天线位置")
    for speed in [*map(str, range(1, 15)), *"BCDE"]:
        yield _case(
            "326,434–437",
            "^RS",
            ["8", "F5", "90", "8", "N", "D", speed],
            f"^RS8,F5,90,8,N,D,,{speed}",
            "作废速度取合法打印速度，保留空位",
        )
    for fields in ["W,A,2,12,E", "R,E,2,12,E", "L,H,1,4,", "P,H,,,"]:
        yield _fields("426–429", "^RF", fields.split(","), "只核对操作前缀，标签和分区依赖另验")
    for op, fmt, block, count, bank in [
        ("W", "H", "2", "12", "E"),
        ("", "", "2", "12", ""),
        ("W", "H", "2", "4", "A"),
        ("W", "H", "2", "4", "1"),
        ("L", "H", "1", "4", ""),
        ("W", "H", "0", "4", "0"),
        ("W", "H", "0", "4", "2"),
    ]:
        body = "AABBCCDD" * (int(count) // 4)
        args = [op, fmt, block, count, bank]
        yield _case(
            "426–429",
            "^RF <write>",
            args + [body, ""],
            "^RF" + ",".join(args).rstrip(",") + "^FD" + body + "^FS",
            "写入载荷的语法封装，不涉及标签权限及可写性",
        )

    # The first two probes were both rejected by the pre-fix implementation.
    yield _fields("298–299", "^MA", ["C", "Y", "5", "1"], "第 299 页短格式示例，表内清洁阈值范围另有冲突")
    yield _fields("298–299", "^MA", ["R", "", "", "10", ""], "更换提醒，省略首次提醒距离和单位")
    yield _fields("298–299", "^MA", ["C", "Y", "2000", "2000", "C"], "清洁阈值与重复距离上界")
    yield _fields("298–299", "^MA", ["C", "Y", "0", "0", "C"], "零值停用")
    yield _case("298–299", "^MA", ["R", "", "151", "10", "M"], None, "更换阈值超过 150 千米")
    epc = "16,3,5,78742,146165,1234567891"
    yield _case(
        429,
        "^RF <write>",
        ["W", "E", "", "", "", epc, ""],
        "^RFW,E^FD" + epc + "^FS",
        "EPC 十进制各段，前序示例采用 ^RB96,8,3,3,20,24,38",
    )
    from tool.conformance.second.zpl import _png, _zb64

    for mode in ["B64", "Z64"]:
        font = ["B:MOON.FNT", "3", "8", "2", "4", "ZED", mode, "#31.2.8.0.0.9.4080"]
        data = _zb64(bytes.fromhex("4080"), mode)
        yield _case(
            "170–171,1602–1604",
            "~DB",
            font,
            "~DBB:MOON.FNT,N,3,8,2,4,1,ZED,#31.2.8.0.0.9." + data,
            "字模位图通用 ZB64 替换，未证明全部设备解释该结构",
        )
    image = _png()
    yield _case(
        "181–183,1602–1604",
        "~DY",
        ["R:PNG1.PNG", "P", "B64", image.hex()],
        f"~DYR:PNG1.PNG,A,P,{len(image)},," + _zb64(image, "B64"),
        "一般对象入口，P 扩展名与 A 格式，单色 PNG 文件",
    )
    yield _fields(
        312,
        "^MU <dpi>",
        ["d", "600", "600"],
        "仅作历史兼容探测。相同数值复位的泛化，表中未列 600 基准",
        after={"measurementUnit": "dots"},
    )
