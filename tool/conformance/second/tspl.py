"""TSPL/TSPL2 3.0 offline fixtures. Pages are printed numbers (+18 in PDF).

The tables are transcribed from the vendor syntax, parameter tables and
worked examples. No catalogue, examples, DUT output or package is loaded.
Strings denote complete ASCII statements terminated as specified on page X.
Bytes denote exact records, including binary data and any terminators.
"""

from itertools import product


def _case(page, form, args, expected, rule):
    if isinstance(expected, str):
        expected = expected.encode("ascii") + b"\r\n"
    return dict(form=form, page=str(page), args=list(map(str, args)), expected=expected, rule=rule)


def _numbers(page, name, lo, hi):
    for v in (lo - 1, lo, hi, hi + 1):
        yield _case(
            page, name, [v], f"{name} {v}" if lo <= v <= hi else None, f"整数闭区间 {lo}..{hi}，输入 {v}"
        )


def _choices(page, name, values, rule):
    for word in values.split():
        yield _case(page, name, [word], f"{name} {word}", f"{rule} {word}")


def _media():
    # 1–11, 35. Units follow each number, not just the last coordinate.
    for unit, width, height, mark, offset in [
        ("inch", "3", "2.5", "0.125", "-1"),
        ("mm", "72", "51.5", "3", "-25.4"),
        ("dot", "576", "408", "24", "-15"),
    ]:
        suffix = "" if unit == "inch" else " " + unit
        for page, name, values, keyword in [
            (1, "SIZE", [width, height], "SIZE"),
            (1, "SIZE <width>", [width], "SIZE"),
            (3, "GAP", [mark, "0"], "GAP"),
            (9, "BLINE", [mark, "0"], "BLINE"),
            (11, "OFFSET", [offset], "OFFSET"),
            (35, "LIMITFEED", [width], "LIMITFEED"),
            (35, "LIMITFEED <paper>", [width, height, mark], "LIMITFEED"),
        ]:
            payload = ",".join(v + suffix for v in values)
            yield _case(
                page, name, [unit, *values], f"{keyword} {payload}", f"{unit} 单位，{len(values)} 个长度参数"
            )
    for page, name in [(3, "GAP"), (9, "BLINE")]:
        for unit, hi, over in [("mm", "127", "127.1"), ("inch", "5", "5.001")]:
            suffix = " mm" if unit == "mm" else ""
            for amount in ("0", hi, over, "-0.1"):
                expected = f"{name} {amount}{suffix},0{suffix}" if amount in ("0", hi) else None
                yield _case(
                    page,
                    name,
                    [unit, amount, 0],
                    expected,
                    f"V6.21 EZ 起 {unit} 标记长度 0..{hi}，取 {amount}",
                )
    for page, name in [(6, "GAPDETECT"), (7, "BLINEDETECT"), (8, "AUTODETECT")]:
        yield _case(page, name, [], name, "无尺寸参数，自动测量")
        yield _case(page, name + " <size>", [416, 16], name + " 416,16", "按点给出纸长和标记长度")
    yield _case(11, "OFFSET", ["inch", "1.01"], None, "超过一英寸")
    yield from _choices("13–14", "SPEED", "10 11 12 13 14 15 16 17 18", "机型表高速值")
    yield from _choices(13, "SPEED", "1 1.5 2 2.5 3 3.5 4 5 6 7 8 9", "机型表速度值")
    yield from _numbers(16, "DENSITY", 0, 15)
    yield from _choices(17, "DIRECTION", "0 1", "方向，不带镜像")
    for direction, mirror in product((0, 1), (0, 1)):
        yield _case(
            17,
            "DIRECTION <mirror>",
            [direction, mirror],
            f"DIRECTION {direction},{mirror}",
            f"方向 {direction} 镜像 {mirror}",
        )
    yield _case(17, "DIRECTION <mirror>", [0, 2], None, "镜像值超过 1")
    yield _case(18, "REFERENCE", [13, 29], "REFERENCE 13,29", "点坐标，先横后纵")
    yield _case(20, "SHIFT", [-203], "SHIFT -203", "仅纵向，203 点下限")
    yield _case(20, "SHIFT <xy>", [300, -300], "SHIFT 300,-300", "300 dpi 双轴正负边界")
    yield from _choices(
        22,
        "COUNTRY",
        "001 002 003 031 032 033 034 036 038 039 041 042 044 045 046 047 048 049 055 061 351 358",
        "三位地区编号",
    )
    yield from _choices(
        24,
        "CODEPAGE",
        "USA BRI GER FRE DAN ITA SPA SWE SWI 437 737 850 851 852 "
        "855 857 860 861 862 863 864 865 866 869 1250 1251 1252 "
        "1253 1254 1255 1256 1257 1258 932 936 949 950 UTF-8 "
        "8859-1 8859-2 8859-3 8859-4 8859-5 8859-6 8859-7 "
        "8859-8 8859-9 8859-10 8859-15",
        "字符集代号",
    )
    for page, name in [(27, "FEED"), (28, "BACKFEED"), (28, "BACKUP")]:
        yield from _numbers(page, name, 1, 9999)
    for n in [0, 1, 999999999, 1000000000]:
        yield _case(
            31, "PRINT <groups>", [n], f"PRINT {n}" if 1 <= n <= 999999999 else None, f"省略份数，组数 {n}"
        )
    for a, b in product([0, 1, 999999999, 1000000000], repeat=2):
        valid = min(a, b) > 0 and max(a, b) < 1000000000
        yield _case(
            31, "PRINT", [a, b], f"PRINT {a},{b}" if valid else None, f"组数 {a} 与每组份数 {b} 的组合边界"
        )
    for level, interval in product([-1, *range(11)], [0, 1, 4095, 4096]):
        valid = 0 <= level <= 9 and 1 <= interval <= 4095
        yield _case(
            33,
            "SOUND",
            [level, interval],
            f"SOUND {level},{interval}" if valid else None,
            f"音级 {level} 与时长 {interval} 的组合边界",
        )
    yield _case(36, "SELFTEST", [], "SELFTEST", "完整自检页")
    for name in "PATTERN ETHERNET WLAN RS232 SYSTEM Z BT".split():
        yield _case(36, "SELFTEST <page>", [name], f"SELFTEST {name}", f"指定自检页 {name}")
    yield _case(41, "DELAY", [1200], "DELAY 1200", "等待毫秒数")
    for n in ("89.9", "90", "105", "105.1"):
        yield _case(
            49,
            "VERTICAL",
            [n],
            f"VERTICAL {n}" if n in ["90", "105"] else None,
            f"垂直调整 90..105 百分比，取 {n}",
        )
    yield _case(49, "VERTICAL OFF", [], "VERTICAL OFF", "停止调整")
    for name, ext, other in [("EXPORT CONFIG", "CFG", "NEW"), ("EXPORT FIRMWARE", "NEW", "CFG")]:
        file = f"AUTO.{ext}"
        yield _case(50, name, [file], f'{name} "{file}"', "自动选取存储设备")
        yield _case(50, name, [f"AUTO.{other}"], None, f"扩展名必须是 .{ext}")
        for dev in "EUC":
            yield _case(
                50,
                name + " <device>",
                [dev, file],
                f'{name} {dev},"{file}"',
                f"存储设备 {dev} 与自动载入文件名",
            )


def _panel():
    for action in ["IMAGE", "OFF", "CLS"]:
        yield _case(43, "DISPLAY " + action, [], "DISPLAY " + action, "LCD " + action)
    for variant, args, field in [
        ("colors", [255, 16711680], "255,16711680"),
        ("bar", [13, 17, 60, 32], "13,17,60,32"),
        ("frame", [13, 17, 60, 32, 2], "13,17,60,32,2"),
        ("rounded", [13, 17, 60, 32, 2, 5], "13,17,60,32,2,5"),
        ("bmp", [12, 19, "logo.BMP"], '12,19,"logo.BMP"'),
        ("text", [12, 19, "2", "TS"], '12,19,"2","TS"'),
        ("rotate", [12, 19, "2", 90, "TS"], '12,19,"2",90,"TS"'),
        ("scale", [12, 19, "2", 180, 3, "TS"], '12,19,"2",180,3,"TS"'),
        ("scale-xy", [12, 19, "2", 270, 3, 2, "TS"], '12,19,"2",270,3,2,"TS"'),
        ("align", [12, 19, "2", 0, 3, 2, 3, "TS"], '12,19,"2",0,3,2,3,"TS"'),
    ]:
        yield _case(
            "43–44", f"DISPLAY <{variant}>", args, "DISPLAY " + field, "LCD 选项及参数顺序 " + variant
        )
    yield _case(46, "MENU", ['"PICK"', "LIST$", "N"], 'MENU "PICK",LIST$,N', "以列表变量和结果变量构建菜单")
    yield _case(
        46,
        "MENU <items>",
        ['"PICK"', "A\nB", "N"],
        'MENU "PICK","A"+CHR$(13)+CHR$(10)+"B",N',
        "多项之间以 CR LF 分隔",
    )


def _graphics():
    for page, form, args, line in [
        (52, "BAR", [21, 39, 16, 8], "BAR 21,39,16,8"),
        (70, "BOX", [13, 20, 71, 90, 3], "BOX 13,20,71,90,3"),
        (70, "BOX RADIUS", [13, 20, 71, 90, 3, 9], "BOX 13,20,71,90,3,9"),
        (72, "CIRCLE", [22, 18, 64, 4], "CIRCLE 22,18,64,4"),
        (73, "ELLIPSE", [13, 20, 71, 90, 3], "ELLIPSE 13,20,71,90,3"),
        (80, "ERASE", [21, 39, 16, 8], "ERASE 21,39,16,8"),
        (112, "REVERSE", [21, 39, 16, 8], "REVERSE 21,39,16,8"),
        (113, "DIAGONAL", [13, 20, 71, 90, 3], "DIAGONAL 13,20,71,90,3"),
    ]:
        yield _case(page, form, args, line, "点坐标、尺寸与可选字段 " + form)
    for m in range(3):
        args = [4, 12, 2, 3, m]
        body = b"\xf0\x0f\x00\xff\r\n"
        yield _case(
            67,
            "BITMAP",
            [*args, body.hex()],
            f"BITMAP 4,12,2,3,{m},".encode() + body + b"\r\n",
            f"模式 {m} 载荷 2 字节乘 3 行，可含换行",
        )
        yield _case(67, "BITMAP", [*args, body[:-1].hex()], None, f"模式 {m} 载荷少一字节")
    for page, verb, name in [(92, "PUTBMP", "mix.BMP"), (94, "PUTPCX", "mix.PCX"), (95, "PUTPNG", "mix.png")]:
        yield _case(page, verb, [11, 23, name], f'{verb} 11,23,"{name}"', "保留文件名大小写")
    for bpp in (1, 8):
        yield _case(
            92,
            "PUTBMP BPP",
            [12, 29, "m.bmp", bpp],
            f'PUTBMP 12,29,"m.bmp",{bpp}',
            f"灰阶位深 {bpp}，省略对比度",
        )
        for contrast in (60, 100):
            yield _case(
                92,
                "PUTBMP BPP CONTRAST",
                [12, 29, "m.bmp", bpp, contrast],
                f'PUTBMP 12,29,"m.bmp",{bpp},{contrast}',
                f"位深 {bpp}，建议对比度边界 {contrast}",
            )
    yield _case(92, "PUTBMP BPP", [12, 29, "m.bmp", 4], None, "位深不在 1、8 中")


def _settings():
    for page, noun in [
        (281, "PEEL"),
        (284, "TEAR"),
        (284, "STRIPER"),
        (290, "HEAD"),
        (293, "ENCODER"),
        (294, "RIBBONEND"),
        (299, "REPRINT"),
        (316, "DAYLIGHT_SAVE"),
        (320, "APPLICATOR"),
        (321, "MENULOCK"),
        (329, "RIBBON_SAVER"),
        (330, "SBPLIMCMD"),
        (331, "DPLIMCMD"),
        (332, "ZPLIMCMD"),
        (333, "COVER"),
    ]:
        yield from _choices(page, "SET " + noun, "ON OFF", noun + " 开关")
    for page, noun, values in [
        (275, "BACK", "ON OFF SUPRESS"),
        (282, "REWIND", "ON OFF RS232"),
        (286, "GAP", "AUTO OFF 0, REVERSE OBVERSE"),
        (288, "BLINE", "REVERSE OBVERSE"),
        (289, "BLINE", "PRINTSIDE BACKSIDE"),
        (291, "RIBBON", "ON OFF INSIDE OUTSIDE"),
        (297, "PRINTKEY", "ON OFF AUTO"),
        (310, "USBHOST", "KEYBOARD SCANNER"),
        (313, "RESPONSE", "ON OFF BATCH"),
        (318, "REGISTRATION", "BYSIZE ACTUAL"),
        (328, "SENSOR_REF", "AUTO MANUAL"),
        (404, "PRINTQUALITY", "DRAFT STANDARD OPTIMUM"),
    ]:
        yield from _choices(page, "SET " + noun, values, noun + " 模式")
    for page, name in [(271, "SET CUTTER"), (273, "SET PARTIAL_CUTTER")]:
        yield from _choices(page, name, "OFF BATCH", "切纸模式")
        for n in (-1, 0, 65535, 65536):
            yield _case(
                page,
                name + " <pieces>",
                [n],
                f"{name} {n}" if 0 <= n <= 65535 else None,
                f"每切标签数 0..65535，取 {n}",
            )
    for pin in range(7):
        key = f"SET KEY{pin}"
        yield from _choices(
            276, key, "ON OFF DEFAULT MENU PAUSE FEED BACKFEED FORMFEED CUT", f"第 {pin} 键通用功能"
        )
        for copies in [0, 1, 31999, 32000]:
            yield _case(
                276,
                key + " PRINT",
                [copies],
                f"{key} PRINT {copies}" if 0 < copies < 32000 else None,
                f"第 {pin} 键打印份数 {copies}",
            )
        yield _case(276, key + " INPUT", ["PICK"], f'{key} INPUT "PICK"', f"第 {pin} 键发送文字")
    for pin in [1, 2, 3]:
        yield from _choices(279, f"SET LED{pin}", "ON OFF", "指示灯默认功能")
        for level in [0, 1]:
            yield _case(324, f"LED{pin}", [level], f"LED{pin} = {level}", f"指示灯 {pin} 电平 {level}")
    yield _case(286, "SET GAP <power>", [0], "SET GAP 0", "最低灵敏度与 0, 自动校准分开")
    for baud, parity, data, stop in product([24, 48, 96, 19, 38, 57, 115], "NEO", [7, 8], [1, 2]):
        yield _case(
            295,
            "SET COM1",
            [baud, parity, data, stop],
            f"SET COM1 {baud},{parity},{data},{stop}",
            f"波特率代号 {baud}，数据 {data} 校验 {parity} 停止 {stop}",
        )
    yield _case(297, "SET PRINTKEY <copies>", [9], "SET PRINTKEY 9", "指定 FEED 键打印张数")
    yield _case(300, "SET FEED_LEN", [104], "SET FEED_LEN 104", "FEED 键走纸点数")
    yield _case(311, "SET AUTORUN", ["Boot.BAS"], 'SET AUTORUN "Boot.BAS"', "保留程序名大小写")
    for mode in ["OFF", "ON", "BATCH"]:
        yield _case(
            313,
            "SET RESPONSE <job>",
            ["TASK7", mode],
            f'SET RESPONSE "TASK7",{mode}',
            "显式作业标识回传模式 " + mode,
        )
    for start, end in [("MAR 1 4:00", "NOV 1 5:00"), ("MAR FIRST SUN 2:00", "NOV LAST SUN 3:00")]:
        yield _case(
            "316–317",
            "SET DAYLIGHT_SAVE <schedule>",
            [start, end],
            f'SET DAYLIGHT_SAVE "{start}","{end}"',
            "夏令时起止 " + start,
        )
    for password in ["0000", "0007", "9999"]:
        yield _case(
            321,
            "SET MENULOCK <password>",
            [password],
            f"SET MENULOCK {password}",
            "语法 SET MENULOCK n，数值 " + password,
        )
        yield _case(
            321,
            "SET MENULOCK <password>",
            [f'"{password}"'],
            f'SET MENULOCK "{password}"',
            "手册示例带引号的四位菜单码 " + password,
        )
    for index, invalid in enumerate(
        ['"1234', '1234"', '"123"', '"12345"', '12"3', "1234\n", "1234\r\nPRINT 1", '"1234"\0', "10000", "-1"]
    ):
        yield _case(
            321, "SET MENULOCK <password>", [invalid], None, f"非法菜单码、引号或控制字符样本 {index + 1}"
        )
    for page, name in [(405, "SET STANDBYTIME"), (406, "SET SLEEPTIME")]:
        yield _case(page, name + " OFF", [], name + " OFF", "禁用计时")
        yield from _numbers(page, name, 0, 65534)


def _network():
    for page, name, text in [
        (359, "BT NAME", "Label03"),
        (360, "BT PINCODE", "0042"),
        (364, "WLAN SSID", "MixedCase-01"),
        (364, "WLAN SSID", "S" * 32),
        (365, "WLAN WPA", "w" * 8),
        (365, "WLAN WPA", "w" * 63),
        (365, "WLAN WPA", "AB09" * 16),
        (373, "NET NAME", "PRINT-A"),
    ]:
        yield _case(page, name, [text], f'{name} "{text}"', f"引号包裹的 {len(text)} 字节 ASCII 参数")
    for page, name, text in [
        (364, "WLAN SSID", "a" * 33),
        (365, "WLAN WPA", "x" * 7),
        (365, "WLAN WPA", "q" * 64),
    ]:
        yield _case(page, name, [text], None, f"无效的 {len(text)} 字节 ASCII 参数")
    for mode in ["LEGACY", "SSP_JUSTWORK", "SSP_USERCONFIRM"]:
        yield _case(361, "BT PAIRMODE", [mode], f'BT PAIRMODE "{mode}"', "语法表带引号 " + mode)
        yield _case(361, "BT PAIRMODE <unquoted>", [mode], "BT PAIRMODE " + mode, "示例不带引号 " + mode)
    yield from _choices(362, "BT MODE", "BT3.0 BT4.0 DUAL", "MFi 模块")
    for mode in ["BT2.1", "BT4.0"]:
        yield _case(362, "BT MODE <wlan>", [mode], f'BT MODE "{mode}"', "Wi-Fi 模块 " + mode)
    yield _case(363, "WLAN MODULE SAVECFG", [], "WLAN MODULE SAVECFG", "保存模块设置")
    for page, name in [(365, "WLAN WPA OFF"), (366, "WLAN WEP OFF")]:
        yield _case(page, name, [], name, "禁用无线选项")
    for index, key in product(range(1, 5), ("ABCDE", "w" * 13, "0145ABCD23", "a0" * 13)):
        yield _case(
            366, "WLAN WEP", [index, key], f'WLAN WEP {index},"{key}"', f"索引 {index}，长度 {len(key)}"
        )
    for page, name in [(368, "WLAN IP"), (371, "NET IP")]:
        yield _case(
            page,
            name,
            ["192.0.2.17", "255.255.255.0", "192.0.2.1"],
            name + ' "192.0.2.17","255.255.255.0","192.0.2.1"',
            "地址、掩码、网关顺序",
        )
        yield _case(page, name, ["192.0.2.256", "255.255.255.0", "192.0.2.1"], None, "IPv4 末段超过 255")
    for page, name in [(369, "WLAN PORT"), (372, "NET PORT")]:
        yield _case(page, name, [9100], name + " 9100", "默认原始端口号")
    yield _case(
        374, "NET DNS", ["192.0.2.2", "192.0.2.3"], 'NET DNS "192.0.2.2","192.0.2.3"', "主 DNS 与备 DNS"
    )
    yield from _choices(375, "NET SNMP", "OFF V1 V2C V3", "仅 USB 设置 SNMP")


def cases():
    # Each seed is a hand-authored valid call below. Change one field at a
    # time so an unrelated invalid operand cannot satisfy a rejection check.
    seeds = {}
    for example in _examples():
        if example["expected"] is not None:
            seeds.setdefault(example["form"], example)
        yield example
    for name, index, invalid, rule in _invalid_fields():
        seed = seeds[name]
        args = seed["args"].copy()
        args[index] = str(invalid)
        yield _case(seed["page"], name, args, None, rule)


def _examples():
    yield from _media()
    yield from _panel()
    yield from _graphics()
    yield from _settings()
    yield from _network()

    yield from _files()
    yield from _statements()
    yield from _functions()
    yield from _variables()
    yield from _rfid()
    yield from _gpio()
    yield from _labels()
    yield from _linear()
    yield from _manual_code128()
    yield from _matrix()
    yield from _control()
    yield from _counter()


def _files():
    for n in [1, 255, 999, 1000]:
        body = bytes(i % 256 for i in range(n))
        yield _case(
            146, "!B", [body.hex()], b"!B%03d" % n + body if n < 1000 else None, f"三位十进制长度 {n}，无行尾"
        )
    for page, name, width in [(147, "!J", 4), (148, "!N", 3)]:
        for n in (1, 10**width - 1, 10**width):
            wire = f"{name}{n:0{width}d}".encode() if n < 10**width else None
            yield _case(page, name, [n], wire, f"定长 {width} 位，取 {n}")
    for storage, prefix in [("", ""), (" F", "F,"), (" E", "E,")]:
        yield _case(
            150, "DOWNLOAD" + storage, ["Cap.BAS"], f'DOWNLOAD {prefix}"Cap.BAS"', "程序名需大写 .BAS 后缀"
        )
        for name in ["TooLong99.BAS", "Cap.bas", "Cap.DAT"]:
            yield _case(150, "DOWNLOAD" + storage, [name], None, "拒绝不合 8.3 程序名 " + name)
        for data in (b"abc\r\n", b"\xff\x00\x0d\x0a\x01\x02", bytes(range(256))):
            header = f'DOWNLOAD {prefix}"Data.bin",{len(data)},'.encode()
            yield _case(
                150,
                "DOWNLOAD DATA" + storage,
                ["Data.bin", data.hex()],
                header + data,
                f"数据文件仅按载荷计 {len(data)} 字节，不另加换行",
            )
        for name in ["*", "Data.bin"]:
            yield _case(
                154, "KILL" + storage, [name], f'KILL {prefix}"{name}"', "指定存储区和删除目标 " + name
            )
    yield _case(157, "RUN", ["Cap.BAS"], 'RUN "Cap.BAS"', "TSPL2 驻留程序名")
    for h in [0, 1]:
        for store, prefix in [("", ""), ("F", "F,"), ("E", "E,")]:
            yield _case(
                167,
                "OPEN",
                [store, "Log.dat", h],
                f'OPEN {prefix}"Log.dat",{h}',
                f"存储区 {store or 'DRAM'} 句柄 {h}",
            )
            yield _case(
                167,
                "OPEN <expression>",
                [store, "FILE$", h],
                f"OPEN {prefix}FILE$,{h}",
                f"文件名由变量指定，句柄 {h}",
            )
        yield _case(169, "CLOSE", [h], f"CLOSE {h}", f"关闭句柄 {h}")
        yield _case(173, "SEEK", [h, 4], f"SEEK {h},4", f"句柄 {h} 偏移 4")
        for page, form, fields in [
            (170, "WRITE", "A$,N"),
            (171, "READ", "B$,X"),
            (181, "PUT", '"X",ASC(","),13'),
            (183, "GET", "C$,D"),
        ]:
            yield _case(page, form, [h, fields], f"{form} {h},{fields}", f"句柄 {h} 多字段，保留引号内逗号")
    for page, form, tail in [(165, "EOF( )", ["N"]), (169, "CLOSE", []), (177, "LOC( )", ["N"])]:
        for n in [-1, 2]:
            yield _case(page, form, [*tail, n], None, f"句柄 {n} 不在 0、1 中")
    for src, dst in product(["", "F", "U", "E"], ["", "F"]):
        a = src + "," if src else ""
        b = dst + "," if dst else ""
        yield _case(
            185,
            "COPY",
            [src, "A.DAT", dst, "B.DAT"],
            f'COPY {a}"A.DAT",{b}"B.DAT"',
            f"源 {src or 'DRAM'}，目标 {dst or 'DRAM'}",
        )


def _statements():
    for page, form in [
        (187, "NEXT"),
        (189, "WEND"),
        (191, "DO"),
        (191, "LOOP"),
        (195, "ELSE"),
        (195, "ENDIF"),
        (412, "END IF"),
        (199, "RETURN"),
        (267, "LABELRATIO"),
    ]:
        yield _case(page, form, [], form, "无参数语句，保留单词间空格")
    for page, name, args, line in [
        (187, "FOR", ["I", "10", "1", "-1"], "FOR I=10 TO 1 STEP -1"),
        (187, "FOR", ["I", "1", "10", "0.5"], "FOR I=1 TO 10 STEP 0.5"),
        (195, "IF", ["I=1", "", ""], "IF I=1 THEN"),
        (195, "IF", ["I=1", "N=N+1", ""], "IF I=1 THEN N=N+1"),
        (196, "IF", ["I=1", "N=N+1", "N=0"], "IF I=1 THEN N=N+1 ELSE N=0"),
        (195, "ELSEIF", ["I=2"], "ELSEIF I=2 THEN"),
        (199, "GOSUB", ["DO_LINE"], "GOSUB DO_LINE"),
        (201, "GOTO", ["START"], "GOTO START"),
        (214, "REM", ["loop here"], "REM loop here"),
    ]:
        yield _case(page, name, args, line, "BASIC 语句 " + line)
    for name in ("WHILE", "DO WHILE", "DO UNTIL", "LOOP WHILE", "LOOP UNTIL"):
        for op in ("<", ">", "<=", ">=", "=", "<>"):
            condition = "I" + op + "5"
            yield _case(
                189 if name == "WHILE" else "191–192",
                name,
                [condition],
                name + " " + condition,
                f"循环条件关系 {op}",
            )
    for page, name in [(199, "GOSUB"), (201, "GOTO"), (201, ":LABEL")]:
        yield _case(page, name, ["ABCDEFGHI"], None, "拒绝 9 字符跳转标签")
    for page, name in [(210, "PREINPUT"), (211, "POSTINPUT")]:
        yield _case(page, name, ["MARK$"], name + " MARK$", "输入标记变量")
        for n in [0, 1, 255, 256]:
            yield _case(
                page,
                name + " <character>",
                [n],
                f"{name} CHR$({n})" if 1 <= n <= 255 else None,
                f"标记字符码 {n}",
            )
    for word in ["ON", "OFF"]:
        yield _case(212, "SET FILTER ON/OFF", [word], "SET FILTER " + word, "输入过滤 " + word)
    for separator in [",", ";"]:
        yield _case(
            208,
            "INPUT",
            ["Item", 6, separator, "X$"],
            f'INPUT "Item"{separator}6{separator}X$',
            "提示与输入位数分隔符 " + separator,
        )
        yield _case(
            217, "OUTR", ['"Num"', separator, "X"], f'OUTR "Num"{separator}X', "串口输出分隔符 " + separator
        )
        for port in ["", "USB", "NET", "COM"]:
            prefix = port + " " if port else ""
            yield _case(
                215,
                "OUT",
                [port, '"Num"', separator, "X"],
                f'OUT {prefix}"Num"{separator}X',
                f"输出 {port or '原端口'} 分隔符 {separator}",
            )
    for row in ["@0", "@1"]:
        yield _case(145, "~#", ["Item", row], f'OUT "~#Item~&{row}"', "液晶提示行 " + row)


def _functions():
    # Spelling of operands and optional commas follows the syntax row.
    for page, verb, args, field in [
        (159, "ABS", ["-47.5"], "-47.5"),
        (160, "ASC", ['"Q"'], '"Q"'),
        (161, "CHR$", [13], "13"),
        (162, "XOR$", ["A$", "K$"], "A$,K$"),
        (165, "EOF", [1], "1"),
        (175, "LOF", ['"Log.dat"'], '"Log.dat"'),
        (177, "LOC", [0], "0"),
        (179, "FREAD$", [1, 4], "1,4"),
        (203, "INP$", [1], "1"),
        (204, "INP", [1], "1"),
        (206, "LOB", [], ""),
        (219, "GETKEY", [], ""),
        (221, "INT", ["I+0.5"], "I+0.5"),
        (223, "LEFT$", ["A$", 2], "A$,2"),
        (224, "LEN", ["A$"], "A$"),
        (225, "MID$", ["A$", 1, 2], "A$,1,2"),
        (226, "RIGHT$", ["A$", 3], "A$,3"),
        (227, "STR$", ["I*2"], "I*2"),
        (229, "STRCOMP", ["A$", "B$", 1], "A$,B$,1"),
        (229, "STRCOMP", ["A$", "B$", 0], "A$,B$,0"),
        (229, "STRCOMP", ["A$", "B$", ""], "A$,B$"),
        (231, "INSTR", ["", "A$", "B$"], "A$,B$"),
        (231, "INSTR", [2, "A$", "B$"], "2,A$,B$"),
        (239, "TEXTPIXEL", ["A$", '"2"', 2], 'A$,"2",2'),
        (241, "BARCODEPIXEL", ["A$", '"39"', 2, 4], 'A$,"39",2,4'),
        (243, "VAL", ['"12"'], '"12"'),
        (246, "NOW$", [], ""),
        (248, "FORMAT$", ["NOW", ""], "NOW"),
        (248, "FORMAT$", ["NOW", '"Short Date"'], 'NOW,"Short Date"'),
        (257, "FSEARCH", [1, '"ROW"'], '1,"ROW"'),
        (259, "TOUCHPRESS", [1, 2, 14, 26], "1,2,14,26"),
        (261, "MULTIKEY", [28], "28"),
        (264, "RECORDSET$", ['"A.TXT"', 2, 1, ""], '"A.TXT",2,1'),
        (264, "RECORDSET$", ['"A.CSV"', 2, '"Age"', 'ASC(",")'], '"A.CSV",2,"Age",ASC(",")'),
        (268, "REPLACE$", ["A$", '"X"', '"Y"'], 'A$,"X","Y"'),
        (305, "GETSETTING$", ['"SYSTEM"', '"INFORMATION"', '"MODEL"', ""], '"SYSTEM","INFORMATION","MODEL"'),
        (
            305,
            "GETSETTING$",
            ['"SYSTEM"', '"INFORMATION"', '"MODEL"', '"n/a"'],
            '"SYSTEM","INFORMATION","MODEL","n/a"',
        ),
    ]:
        target = "C$" if verb.endswith("$") else "N"
        suffix = " ( )" if verb == "RECORDSET$" else ("( )" if page < 250 else "()")
        call = f"{verb}({field})"
        yield _case(page, verb + suffix, [target, *args], f"{target}={call}", "赋值与函数调用 " + call)
    for unit in "yyyy q m y d w ww h n s".split():
        yield _case(
            254,
            "DATEADD()",
            ["D", f'"{unit}"', "-2", "NOW"],
            f'D=DATEADD("{unit}",-2,NOW)',
            f"日期单位 {unit}，负间隔",
        )
    for page, name in [(233, "TRIM$"), (235, "LTRIM$"), (237, "RTRIM$")]:
        for option, field in [("", ""), ('"x"', ',"x"')]:
            yield _case(
                page,
                name + "( )",
                ["C$", "A$", option],
                f"C$={name}(A$" + field + ")",
                "可选字符列表 " + (option or "省略"),
            )
    for sensor in [
        "GAP",
        "BLINE",
        "RIBBON",
        "PEEL",
        "HEAD UP",
        "HEAD TEMP",
        "HEAD VOLT",
        "BATTERY VOLT",
        "BATTERY CAP",
    ]:
        yield _case(
            301,
            "GETSENSOR()",
            ["N", f'"{sensor}"', ""],
            f'N=GETSENSOR("{sensor}")',
            f"传感器 {sensor} 不指定强度",
        )
    for n in range(4):
        yield _case(
            301, "GETSENSOR()", ["N", '"RIBBON"', n], f'N=GETSENSOR("RIBBON",{n})', f"碳带传感器强度 {n}"
        )


def _variables():
    for page, operand in [
        (247, "NOW"),
        (322, "PEEL"),
        (342, "WEEK"),
        (352, "@DAY"),
        (356, "_MODEL$"),
        (357, "_SERIAL$"),
        (358, "_VERSION$"),
        (326, "KEY1"),
        (326, "KEY2"),
        (326, "KEY3"),
    ]:
        target = "A$" if operand.startswith(("@", "_")) else "A"
        yield _case(page, operand, [target], f"{target}={operand}", "BASIC 读取 " + operand)
    for name, field in [("LABEL <read>", "N=LABEL"), ("LABEL <read string>", "N$=STR$(LABEL)")]:
        yield _case(334, name, [field.split("=")[0]], field, "计数读取 " + field)
    for n in [-1, 0, 999999999, 1000000000]:
        # Page X permits optional whitespace. Keep the unquoted legacy
        # separator between the operator and the numeric argument.
        for form, field in [("@LABEL", f" {n}"), ("@LABEL <quoted>", f'"{n}"')]:
            yield _case(
                334, form, [n], f"@LABEL={field}" if 0 <= n <= 999999999 else None, f"累计张数写入 {field}"
            )
    for page, tspl2, name, low, high in [
        (336, 349, "YEAR", 0, 99),
        (338, 350, "MONTH", 1, 12),
        (340, 351, "DATE", 1, 31),
        (343, 353, "HOUR", 0, 23),
        (345, 354, "MINUTE", 0, 59),
        (347, 355, "SECOND", 0, 59),
    ]:
        for p, field, quote, target in [(page, name, "", "A"), (tspl2, "@" + name, '"', "A$")]:
            yield _case(p, field + " <read>", [target], f"{target}={field}", "读取时钟分量 " + field)
            for n in range(low - 1, high + 2):
                expected = f"{field} = {quote}{n:02d}{quote}" if low <= n <= high else None
                yield _case(p, field, [n], expected, f"{field} 两位值 {n}，范围 {low}..{high}")


def _rfid():
    for page, verb in [("376,393", "RFID"), (379, "RFID RETRYERROR")]:
        for word in ("ON", "OFF"):
            yield _case(page, verb + " ON/OFF", [word], verb + " " + word, "模块选项 " + word)
    yield from _choices("377,394", "RFID ERROR", "OFF STOP OVERSTRIKE", "两类标签失败时的操作")
    yield from _numbers(378, "RFID RETRY", 1, 10)
    for unit, field in [("inch", "1"), ("mm", "1 mm"), ("dot", "1 dot")]:
        yield _case("380,395", "RFID POSITION", [unit, 1], "RFID POSITION " + field, "天线位置单位 " + unit)
    for a, b in product([1, 27, 30], repeat=2):
        yield _case(381, "RFID POWER", [a, b], f"RFID POWER {a},{b}", f"PEX-2000 读 {a} 写 {b}")
    for offset in ["", "0"]:
        for prompt, suffix in [("", ""), ("Tag ", ',"Tag "')]:
            yield _case(
                "383–384",
                "RFID READ <UHF>",
                [0, "H", offset, 12, "EPC", prompt],
                f"RFID READ,0,H,{offset},12,EPC{suffix}",
                "EPC 偏移与可选提示 " + suffix,
            )
        for mode, value, text in [
            ("UHF", "031234567890", '"031234567890"'),
            ("UHF variable", "DATA$", "DATA$"),
        ]:
            yield _case(
                "383–384",
                f"RFID WRITE <{mode}>",
                [0, "H", offset, 12, "EPC", value],
                f"RFID WRITE,0,H,{offset},12,EPC,{text}",
                "EPC 省略或显式偏移，" + mode,
            )
    for tag in ["15693", "14443A", "FELICA"]:
        yield _case(
            396,
            "RFID READ <HF>",
            [tag, "H", "0", 0, "UID", "ID="],
            f'RFID READ,{tag},0,0,H,0,0,UID,"ID="',
            f"标签 {tag} UID 固定偏移和长度为零",
        )
        yield _case(
            396, "RFID READ <HF>", [tag, "H", "1", 0, "UID", ""], None, f"标签 {tag} 拒绝 UID 非零偏移"
        )
        for mode, value, text in [("HF", "ABCD", '"ABCD"'), ("HF variable", "DATA$", "DATA$")]:
            yield _case(
                "396–397",
                f"RFID WRITE <{mode}>",
                [tag, 0, "A", 0, 4, "USR", value],
                f"RFID WRITE,{tag},0,0,A,0,4,USR,{text}",
                f"标签 {tag} 用户区 {mode}",
            )
    for operation in ["LOCK", "UNLOCK", "PERMALOCK", "PERMAUNLOCK"]:
        for flags in product(["ON", "OFF"], repeat=4):
            if "ON" not in flags:
                continue
            banks = ",".join(
                bank if flag == "ON" else "" for bank, flag in zip(("EPC", "USR", "ACS", "KIL"), flags)
            )
            yield _case(
                "389–390",
                "RFID RFLOCK",
                [operation, *flags, "H", "12345678"],
                f"RFID RFLOCK,{operation},{banks},H,12345678",
                f"锁定操作 {operation} 按存储区保留空位 {banks}",
            )
        if operation in ("LOCK", "UNLOCK"):
            yield _case(
                389,
                "RFID RFLOCK",
                [operation, "ON", "OFF", "OFF", "OFF", "H", "00000000"],
                None,
                f"{operation} 不允许全零口令",
            )
    yield _case(390, "RFID RFLOCK PERMACHIP", [], "RFID RFLOCK,PERMACHIP", "整片操作无额外字段")
    yield _case(
        "389–390",
        "RFID RFLOCK PERMABLOCK",
        [1, 2, "H", "12345678"],
        "RFID RFLOCK,PERMABLOCK,1,2,H,12345678",
        "用户区起始块和连续块数",
    )
    yield from _numbers(400, "NFC TIMEOUT", 0, 3600)
    yield _case(402, "NFC WRITE", ["Demo-17"], 'NFC WRITE "Demo-17"', "NFC 写入带引号内容")
    yield from _choices(403, "NFC MODE", "OFF READ WRITE", "NFC 操作模式")


def _gpio():
    signals = [("HIGH", 0), ("LOW", 0), ("POS", 50), ("NEG", 50)]
    for port, (signal, pulse) in product(range(1, 8), signals):
        yield _case(
            "407–408",
            "SET GPO",
            [port, signal, 100, pulse, 100, pulse, "IDLE"],
            f"SET GPO{port} {signal},100,{pulse},100,{pulse},IDLE",
            f"输出口 {port} 空闲状态与信号 {signal}",
        )
    for port, level in product(range(1, 8), [0, 1]):
        yield _case(
            "407,412", "GPM", [port, level], f"GPO{port} = {level}", f"输出口 {port} 设置电平 {level}"
        )
    for port, (signal, pulse) in product(range(1, 5), signals):
        for action in ["PAUSE", "PAUSE ON", "PAUSE OFF", "CUT", "FORMFEED", "REBOOT"]:
            yield _case(
                "409–410",
                "SET GPI",
                [port, signal, pulse, action, 0, "", "OFF"],
                f"SET GPI{port} {signal},{pulse},{action}",
                f"输入口 {port} 信号 {signal} 动作 {action}",
            )
    for name in ["PRINT", "FEED", "BACKFEED"]:
        for n in [1, 32000, 32001]:
            line = f"SET GPI1 HIGH,0,{name} {n}"
            action = "PRINT n" if name == "PRINT" else name
            yield _case(
                409,
                "SET GPI",
                [1, "HIGH", 0, action, n, "", "OFF"],
                line if n <= 32000 else None,
                f"{name} 参数取 {n}",
            )
    for add, suffix in [("OFF", ""), ("ON", "+CHR$(13)+CHR$(10)")]:
        yield _case(
            410,
            "SET GPI",
            [2, "NEG", 100, "INPUT", 0, "Job.BAS", add],
            'SET GPI2 NEG,100,INPUT "Job.BAS"' + suffix,
            f"INPUT 追加换行 {add}",
        )


def _labels():
    for font, axis, scale in product(range(1, 9), (0, 1), (0, 1, "1.5", 10, 11)):
        x, y = (scale, 2) if axis == 0 else (2, scale)
        line = f'TEXT 1,2,"{font}",0,{x},{y},"X"'
        yield _case(
            "114–115",
            "TEXT",
            [1, 2, font, 0, x, y, "", "X"],
            line if scale in (1, 10) else None,
            f"点阵字体 {font} {'横向' if axis == 0 else '纵向'}倍率 {scale}",
        )
    yield _case(
        115,
        "TEXT",
        [1, 2, "ROMAN.TTF", 0, 1, "4.5", "", "X"],
        'TEXT 1,2,"ROMAN.TTF",0,1,4.5,"X"',
        "V6.91 EZ 起 TTF 小数点数",
    )
    for rotation, align in product((0, 90, 180, 270), ("", "0", "1", "2", "3")):
        args = [3, 7, "2", rotation, 2, 1, align]
        opt = "," + align if align else ""
        prefix = f'TEXT 3,7,"2",{rotation},2,1{opt},'
        for form, data, field in [
            ("TEXT <bytes>", "412242", r'"A\["]B"'),
            ("TEXT", 'A"B', r'"A\["]B"'),
            ("TEXT <expression>", '@HOUR+":"+@MINUTE', '@HOUR+":"+@MINUTE'),
        ]:
            yield _case(
                "114–115,353–354",
                form,
                [*args, data],
                prefix + field,
                f"文字旋转 {rotation} 对齐 {align or '省略'}",
            )
    for rot, align, fit in product((0, 90, 180, 270), range(4), range(2)):
        fields = [7, 9, 180, 75, "3", rot, 1, 1, 2, align, fit]
        header = f'BLOCK 7,9,180,75,"3",{rot},1,1,2,{align},{fit},'
        for form, data in [("BLOCK", "ABC"), ("BLOCK <bytes>", "414243")]:
            yield _case(
                "118–119", form, [*fields, data], header + '"ABC"', f"段落旋转 {rot} 对齐 {align} 收缩 {fit}"
            )
    for n in (4091, 4092, 4093):
        fields = [0, 0, 300, 250, "1", 0, 1, 1, 0, 1, 0]
        body = "a" * n
        expected = f'BLOCK 0,0,300,250,"1",0,1,1,0,1,0,"{body}"'
        yield _case(119, "BLOCK", [*fields, body], expected if n <= 4092 else None, f"段落 {n} 个 ASCII 字节")


def _linear():
    # pp. 54–60 give the ratio and character tables. The shorter UPA/UPE
    # names occur on pp. 54 and 60, the longer names on pp. 57–58.
    for sym, narrow, wide, content in [
        ("128", 2, 2, "Q123"),
        ("128M", 2, 2, "!104!096ABCD!101EFGH"),
        ("EAN128", 2, 2, "101234"),
        ("EAN128M", 2, 2, "!105!102101234"),
        ("25", 2, 4, "123456"),
        ("25C", 2, 5, "12345"),
        ("25I", 2, 4, "1234"),
        ("25S", 2, 6, "1234"),
        ("39", 2, 4, "ABC"),
        ("39C", 2, 4, "ABC9"),
        ("39S", 2, 4, "ABC"),
        ("93", 2, 6, "ABC"),
        ("CODA", 2, 4, "1234"),
        ("POST", 1, 1, "12345"),
        ("CPOST", 3, 7, "123456"),
        ("MSI", 2, 6, "987654"),
        ("MSIC", 2, 6, "987654"),
        ("PLESSEY", 2, 6, "987654"),
        ("ITF14", 2, 4, "1123456789012"),
        ("EAN14", 2, 2, "1123456789012"),
        ("11", 2, 6, "54-32"),
        ("TELEPEN", 2, 6, "Qabc1"),
        ("TELEPENN", 2, 6, "012345"),
        ("PLANET", 2, 2, "12345678901"),
        ("CODE49", 2, 2, "1234567890"),
        ("DPI", 2, 6, "12345678901"),
        ("DPL", 2, 6, "1234567890123"),
        ("LOGMARS", 2, 4, "ABC32"),
    ]:
        args = [13, 17, 64, 1, 90, narrow, wide, 2, content]
        wire = f'BARCODE 13,17,"{sym}",64,1,90,{narrow},{wide},2,"{content}"'
        yield _case("54–63", "BARCODE " + sym, args, wire, f"{sym} 比例 {narrow} 比 {wide}，居中旋转")
        yield _case("54–63", "BARCODE", [*args[:2], sym, *args[2:]], wire, f"通用条码入口选择 {sym}")
    for sym, base in [
        ("EAN13", "012345678901"),
        ("EAN8", "1234567"),
        ("UPCA", "01234567890"),
        ("UPCE", "123450"),
    ]:
        for addon in ("", "12", "12345"):
            name = sym + ("+" + str(len(addon)) if addon else "")
            codes = [name]
            if len(addon) == 5 and sym.startswith("UPC"):
                codes.append(sym.replace("UPC", "UP") + "+5")
            for code in codes:
                args = [13, 17, 64, 0, 0, 2, 2, ""]
                data = base + addon
                wire = f'BARCODE 13,17,"{code}",64,0,0,2,2,"{data}"'
                yield _case(
                    "54,57–60",
                    "BARCODE " + code,
                    [*args, data],
                    wire,
                    f"{code} 仅发送 {len(data)} 位数据，不带校验位",
                )
                yield _case("54,57–60", "BARCODE " + code, [*args, data + "11"], None, f"{code} 超过长度上限")
    for hri, rotation, align in product(range(4), (0, 90, 180, 270), ("", "0", "1", "2", "3")):
        args = [7, 21, "128", 72, hri, rotation, 2, 2, align, "413132"]
        field = "," + align if align else ""
        yield _case(
            "56,58–59",
            "BARCODE <bytes>",
            args,
            f'BARCODE 7,21,"128",72,{hri},{rotation},2,2{field},"A12"',
            f"可读文字 {hri} 旋转 {rotation} 对齐 {align or '省略'}",
        )
    for code, data in [
        ("25", "123"),
        ("25C", "12"),
        ("POST", "123456"),
        ("TELEPEN", "A" * 31),
        ("TELEPENN", "2" * 61),
        ("PLANET", "1" * 39),
        ("CODE49", "A" * 82),
    ]:
        n, w = (1, 1) if code in ("POST", "PLANET", "CODE49") else (2, 6)
        yield _case(
            "59–60",
            "BARCODE " + code,
            [12, 7, 64, 1, 0, n, w, "", data],
            None,
            f"{code} 非法长度 {len(data)}",
        )


def _manual_code128():
    # Transcribe the A/B/C columns on pp. 56 and 61. Keep the exact spelling
    # in the payload, including the optional start and literal punctuation.
    fields = [11, 27, 54, 1, 0, 2, 2, ""]
    examples = [
        ("Hello!", True, "默认 B，叹号是可打印字符"),
        ("!103A_", True, "A 字符上界"),
        ("!103a", False, "A 不支持小写"),
        ("!103!098aZ", True, "A 临时切 B 后回到 A"),
        ("!103!098ab", False, "SHIFT 只作用于一个字符"),
        ("!104!098", False, "缺少 SHIFT 的目标字符"),
        ("!104!098!101A", False, "SHIFT 的目标必须为数据字符"),
        ("!104A!103B", False, "起始码只能放在首位"),
        ("!105", False, "仅有码集没有数据"),
        ("!105123", False, "C 输入落单数字"),
        ("!1051!10223", False, "FNC1 不能切开数字对"),
        ("!10500!10299", True, "C 数字对与 FNC1"),
        ("!10500!100a", True, "C 切 B"),
        ("!10500!101Z", True, "C 切 A"),
        ("!10500!101a", False, "C 切 A 后不接受小写"),
        ("!10500!104Z", False, "起始 B 不能代替切换 B"),
        ("!10500A1", False, "C 数字对混入字母"),
        ("!104!096ABCD!101EFGH", True, "第 62 页 FNC3 与切换码"),
        ("!104!100A", True, "B 中 100 表示 FNC4"),
        ("!103!101Z", True, "A 中 101 表示 FNC4"),
        ("!104!101!100a", True, "B 切 A 再切 B"),
        ("!104!09901!101Z", True, "B 切 C 再切 A"),
    ]
    for n in range(96, 100):
        examples.append((f"!105!{n:03}12", False, f"C 不接受控制码 {n:03}"))
        examples.append((f"!105{n}", True, f"C 可直接编码数字对 {n}"))
    for prefix in ("!103", "!104"):
        for control in ("096", "097", "098", "099", "102"):
            examples.append((prefix + "!" + control + "12", True, f"{prefix} 控制码 {control}"))
    for sym, (data, valid, rule) in product(("128M", "EAN128M"), examples):
        wire = f'BARCODE 11,27,"{sym}",54,1,0,2,2,"{data}"' if valid else None
        generic = [*fields[:2], sym, *fields[2:]]
        for form, args in [
            ("BARCODE " + sym, [*fields, data]),
            ("BARCODE", [*generic, data]),
            ("BARCODE <bytes>", [*generic, data.encode("ascii").hex()]),
        ]:
            yield _case("56,61–62", form, args, wire, f"{sym} {rule}")
    for sym in ("128", "EAN128"):
        yield _case(
            56,
            "BARCODE " + sym,
            [*fields, "!105!09612"],
            f'BARCODE 11,27,"{sym}",54,1,0,2,2,"!105!09612"',
            f"{sym} 自动模式不解释手工切换标记",
        )


def _matrix():
    for rot in (0, 90, 180, 270):
        yield _case(
            65,
            "TLC39",
            [9, 18, rot, 40, 2, 4, 2, 4, "012345", "AB123"],
            f'TLC39 9,18,{rot},40,2,4,2,4,"012345,AB123"',
            f"六位 ECI 与序号，旋转 {rot}",
        )
        yield _case(
            74,
            "CODABLOCK",
            [9, 18, rot, 8, 2, "AB123"],
            f'CODABLOCK 9,18,{rot},8,2,"AB123"',
            f"显式行高及模块宽，旋转 {rot}",
        )
        for col in range(5):
            yield _case(
                90,
                "MPDF417",
                [9, 18, rot, 2, 8, col, "AB"],
                f'MPDF417 9,18,{rot},W2,H8,C{col},"AB"',
                f"列数 {col}，旋转 {rot}",
            )
        for binary in (False, True):
            form = " <bytes>" if binary else ""
            data = "4100ff" if binary else "ABC"
            args = [9, 18, rot, 4, 0, 0, 0, 1, 0, data]
            prefix = f"AZTEC 9,18,{rot},4,0,0,0,1,0,".encode()
            suffix = b"3,A\x00\xff" if binary else b'"ABC"'
            yield _case(
                88, "AZTEC" + form, args, prefix + suffix + b"\r\n", f"模块宽 4，默认纠错，旋转 {rot}"
            )
            args = [7, 11, 600, 600, rot, int(binary), 2, 1, 40, 100, 12, 2, 7, 30, 6, 0, data]
            prefix = f"PDF417 7,11,600,600,{rot},P{int(binary)},E2,M1,U40,100,12,W2,H7,R30,C6,T0,"
            suffix = b"L3,A\x00\xff" if binary else b'"ABC"'
            yield _case(
                "83–84",
                "PDF417" + form,
                args,
                prefix.encode() + suffix + b"\r\n",
                f"纠错 2，居中与可读文字，逆时针 {rot}",
            )
    yield _case(
        81,
        "MAXICODE",
        [4, 9, 6, "ABC"],
        'MAXICODE 4,9,6,"ABC"',
        "旧 TSPL 引号模式 6，手册明确排除 TSPL2 固件",
    )
    for mode in [4, 5]:
        yield _case(81, "MAXICODE", [4, 9, mode, "ABC"], f'MAXICODE 4,9,{mode},"ABC"', f"非邮政模式 {mode}")
        yield _case(
            81,
            "MAXICODE <bytes>",
            [4, 9, mode, "410042"],
            f"MAXICODE 4,9,{mode},L3,".encode() + b"A\x00B\r\n",
            f"计长模式 {mode}",
        )
    for mode, country, code, field in [
        (2, "840", "12345-6789", "12345,6789"),
        (3, "124", "H1A2B3", '"H1A2B3"'),
    ]:
        yield _case(
            81,
            "MAXICODE <postal>",
            [4, 9, mode, "111", country, code, "BOX"],
            f'MAXICODE 4,9,{mode},111,{country},{field},"BOX"',
            f"国家 {country} 邮编格式",
        )
    for h, w in [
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
    ] + [(8, 18), (8, 32), (12, 26), (12, 36), (16, 36), (16, 48)]:
        shape = int(h != w)
        # Page 78 omits the rotation field in the unrotated examples.
        for rot, field in ((0, ""), (90, "r90,"), (180, "r180,"), (270, "r270,")):
            args = [22, 23, 400, 400, 126, 2, rot, shape, h, w]
            prefix = f"DMATRIX 22,23,400,400,c126,x2,{field}a{shape},{h},{w},"
            note = f"ECC200 尺寸 {h}×{w}，旋转 {rot}"
            yield _case("76–78", "DMATRIX", [*args, "AB"], prefix + '"AB"', note)
            yield _case("76–78", "DMATRIX <bytes>", [*args, "0041"], prefix + '"~d000A"', note + "，NUL 转义")
    yield from _qr()
    yield from _rss()


def _qr():
    for ecc, size, rotation in product("LMQH", [0, 1, 10, 11], (0, 90, 180, 270)):
        args = [5, 9, ecc, size, rotation, 0, "", "", 0]
        prefix = f"QRCODE 5,9,{ecc},{size},A,{rotation},"
        for name, value, field in [("QRCODE", "AB", b'"AB"'), ("QRCODE <bytes>", "0041", b"L2,\x00A")]:
            wire = prefix.encode() + field + b"\r\n" if 1 <= size <= 10 else None
            yield _case(96, name, [*args, value], wire, f"纠错 {ecc} 点宽 {size} 旋转 {rotation}")
    for mask, model in product(range(9), [1, 2]):
        args = [8, 8, "M", 3, 0, mask + 1, model, mask, 180, "N 012\nA XY"]
        prefix = f"QRCODE 8,8,M,3,M,0,J{mask + 1},M{model},S{mask},X180,"
        for mode, field in [("manual", "L8,N012!AXY"), ("manual quoted", '"N012!AXY"')]:
            yield _case(
                "96–98",
                f"QRCODE <{mode}>",
                args,
                prefix + field,
                f"多段数据，锚点 {mask + 1} 型号 {model} 掩码 {mask}",
            )
    for ecc, typ in product("MH", range(40)):
        args = [4, 7, ecc, 3, typ, 0, "1"]
        yield _case(
            103,
            "RMQR",
            args,
            f'RMQR 4,7,{ecc},3,{typ},0,"1"' if typ <= 38 else None,
            f"rMQR 纠错 {ecc} 尺寸编号 {typ}",
        )


def _rss():
    for data, valid, rule in [
        ("000", True, "第 108 页短输入兼容"),
        ("001220000456", True, "规则一 c=2"),
        ("001230000456", False, "规则一 c=3 且不符合其他规则"),
        ("001230000045", True, "规则二"),
        ("001234000005", True, "规则三"),
        ("001234500004", False, "规则四 j=4"),
        ("001234500005", True, "规则四 j=5"),
        ("001234500009", True, "规则四 j=9"),
        ("001234510009", False, "规则四填零位非零"),
        ("123456789012", False, "十二位数据未以 00 开头"),
    ]:
        value = data + "|ABCDEFG"
        wire = f'RSS 10,10,"UPCE",0,2,2,"{value}"' if valid else None
        yield _case("107–110", "RSS UPCE", [10, 10, 0, 2, 2, value], wire, rule)
        yield _case("107–110", "RSS", [10, 10, "UPCE", 0, 2, 2, 2, 1, value], wire, rule)
    for code, data in [
        ("RSS14", "1234567890"),
        ("RSS14T", "1234567890"),
        ("RSS14S", "1234567890"),
        ("RSS14SO", "1234567890"),
        ("RSSLIM", "1234567890"),
        ("RSSEXP", "1234567890"),
        ("EAN13", "123456789012"),
        ("EAN8", "1234567"),
        ("UPCA", "1234567890"),
        ("UPCE", "001200000456"),
        ("UPCE", "001230000045"),
        ("UPCE", "001234000005"),
        ("UPCE", "001234500005"),
        ("UCC128CCA", "1234567890"),
        ("UCC128CCC", "1234567890"),
    ]:
        args = [8, 7, 90, 2, 2]
        columns = 22 if code == "RSSEXP" else 0
        height = 25 if code.startswith("UCC128") else 0
        extra = [columns or height] if columns or height else []
        field = f",{extra[0]}" if extra else ""
        value = data + "|ABCDEFG"
        wire = f'RSS 8,7,"{code}",90,2,2{field},"{value}"'
        yield _case("106–110", "RSS " + code, [*args, *extra, value], wire, f"复合码 {code} {data}")
        yield _case(
            "106–110",
            "RSS",
            [8, 7, code, 90, 2, 2, columns or 2, height or 1, value],
            wire,
            f"通用入口，复合码 {code} {data}",
        )


def _control():
    for page, command, wire, reply in [
        (122, "<ESC>!?", b"\x1b!?", "singleByteStatus"),
        (123, "<ESC>!C", b"\x1b!C", None),
        (124, "<ESC>!D", b"\x1b!D", None),
        (125, "<ESC>!O", b"\x1b!O", None),
        (126, "<ESC>!P", b"\x1b!P", None),
        (127, "<ESC>!Q", b"\x1b!Q", None),
        (128, "<ESC>!R", b"\x1b!R", None),
        (129, "<ESC>!S", b"\x1b!S", "tsplExtendedStatus"),
        (133, "<ESC>!F", b"\x1b!F", None),
        (134, "<ESC>!.", b"\x1b!.", None),
        (135, "~!@", b"~!@", "tsplDecimal"),
        (136, "~!A", b"~!A", "tsplDecimal"),
        (137, "~!C", b"~!C", "tsplRtc"),
        (138, "~!D", b"~!D", None),
        (139, "~!E", b"~!E", None),
        (140, "~!F", b"~!F", "tsplFiles"),
        (141, "~!I", b"~!I", "tsplCodePage"),
        (142, "~!T", b"~!T", "responseWindow"),
        (143, "<ESC> Y", b"\x1bY", None),
        (144, "<ESC> Z", b"\x1bZ", None),
    ]:
        rule = "无行尾控制命令，应答 " + (reply or "无")
        yield dict(_case(page, command, [], wire, rule), reply=reply)
    for page, command, reply in [
        (153, "FILES", "responseWindow"),
        (398, "NFC FEATURE", "tsplNfcFeature"),
        (399, "NFC STATUS", "tsplNfcStatus"),
        (401, "NFC READ", "responseWindow"),
    ]:
        yield dict(_case(page, command, [], command, "普通查询行与应答 " + reply), reply=reply)
    for page, command in [
        (26, "CLS"),
        (29, "FORMFEED"),
        (30, "HOME"),
        (34, "CUT"),
        (39, "EOJ"),
        (45, "INITIALPRINTER"),
        (152, "EOP"),
        (156, "MOVE"),
        (163, "END"),
        (187, "EXITFOR"),
        (191, "EXITDO"),
        (245, "BEEP"),
        (367, "WLAN DHCP"),
        (370, "NET DHCP"),
        (382, "RFID COUNTRESET"),
        (392, "RFIDDETECT"),
    ]:
        yield _case(page, command, [], command, "无参命令，词间空格和 CR LF")
    yield _case(199, ":LABEL", ["DR_BOX"], ":DR_BOX", "GOSUB 子程序标签")
    yield _case(201, "<assignment>", ["A", "A+1"], "A=A+1", "跳转示例中的数值累加")
    for port in range(1, 5):
        yield _case(
            "201,409,412", f"GPI{port}", ["FLAG"], f"FLAG=GPI{port}", f"组合推导，取输入端口 {port} 的值"
        )
    for key in range(4, 7):
        yield _case(
            "201,263,326", f"KEY{key}", ["FLAG"], f"FLAG=KEY{key}", f"组合推导，取面板按键 {key} 的值"
        )


def _counter():
    for i in range(61):
        for step in (-1000000000, -2, 2, 1000000000):
            wire = f"SET COUNTER @{i} {step}" if abs(step) <= 999999999 else None
            yield _case(269, "SET COUNTER", [i, step], wire, f"计数器 {i} 步长 {step}")
        for start in ("0009", "abz", "XYZ", "Z" * 101, "Z" * 102):
            wire = f'@{i}="{start}"' if len(start) <= 101 else None
            yield _case(269, "@n=", [i, start], wire, f"计数器 {i} 初值 {start[:3]}，长度 {len(start)}")


def _invalid_fields():
    # Only parameterised forms. A fixed instruction has no operand domain.
    for form in ("SIZE", "SIZE <width>", "LIMITFEED", "LIMITFEED <paper>", "RFID POSITION"):
        yield form, 0, "cm", "单位只列 inch、mm、dot"
    for name in ("GAPDETECT", "BLINEDETECT", "AUTODETECT"):
        yield name + " <size>", 0, "X", "纸长必须以点数指定"
    yield "SPEED", 0, 0, "零速不在机型表内"
    yield "DIRECTION", 0, 2, "方向仅 0、1"
    yield "REFERENCE", 1, "Y", "纵坐标必须用点数"
    yield "SHIFT", 0, -601, "超出 203/300 dpi 的一英寸偏移"
    yield "SHIFT <xy>", 0, 601, "超出 203/300 dpi 的一英寸偏移"
    yield "COUNTRY", 0, "XXX", "键盘国家编号表外值"
    yield "CODEPAGE", 0, "UTF-32", "代码页表未列 UTF-32"
    yield "SELFTEST <page>", 0, "UNKNOWN", "自检页名表外值"
    yield "DELAY", 0, "FAST", "延迟要求毫秒数"
    for form, name in [("EXPORT CONFIG <device>", "AUTO.NEW"), ("EXPORT FIRMWARE <device>", "AUTO.CFG")]:
        yield form, 1, name, "固件与配置的扩展名不能互换"
        yield form, 0, "F", "导出设备仅 E、U、C"
    yield "DISPLAY <colors>", 0, "BLUE", "颜色参数要求十进制"
    for variant in ("bar", "frame", "rounded"):
        yield f"DISPLAY <{variant}>", 2, "W", "宽度需为点数"
    for variant in ("rotate", "scale", "scale-xy", "align"):
        yield f"DISPLAY <{variant}>", 3, 45, "旋转角度未列 45 度"
    for form in ("MENU", "MENU <items>"):
        yield form, 2, "1+1", "选择结果必须写入变量"
    for form in ("BAR", "ERASE", "REVERSE", "BOX", "BOX RADIUS", "CIRCLE", "ELLIPSE", "DIAGONAL"):
        yield form, 2, "X", "图形端点或尺寸须为点数"
    yield "PUTBMP BPP CONTRAST", 3, 4, "灰阶位深为 1 或 8，建议对比度不作为硬限制"
    # Page X specifies CR LF as a command terminator. Raw line breaks must
    # not be smuggled into a single-line field as a second instruction.
    for form in (
        "PUTBMP",
        "PUTPCX",
        "PUTPNG",
        "DISPLAY <bmp>",
        "DISPLAY <text>",
        "BT NAME",
        "BT PINCODE",
        "NET NAME",
        "SET AUTORUN",
        "RUN",
        "REM",
        "NFC WRITE",
        "KILL",
        "KILL E",
        "KILL F",
        *(f"SET KEY{i} INPUT" for i in range(7)),
    ):
        yield form, -1, "X\r\nCLS", "第 X 页 CR LF 结束命令，单行字段不能追加 CLS"
    for form in ("DOWNLOAD DATA", "DOWNLOAD DATA F", "DOWNLOAD DATA E"):
        yield form, 0, "X\r\nCLS", "文件名不能包含命令结束符，二进制载荷另计"
    for name in (
        "PEEL TEAR STRIPER HEAD ENCODER RIBBONEND REPRINT DAYLIGHT_SAVE "
        "APPLICATOR MENULOCK RIBBON_SAVER SBPLIMCMD DPLIMCMD ZPLIMCMD COVER "
        "BACK REWIND GAP BLINE RIBBON PRINTKEY USBHOST RESPONSE REGISTRATION "
        "SENSOR_REF PRINTQUALITY CUTTER PARTIAL_CUTTER LED1 LED2 LED3 "
        "KEY0 KEY1 KEY2 KEY3 KEY4 KEY5 KEY6"
    ).split():
        yield "SET " + name, 0, "UNKNOWN", f"{name} 无 UNKNOWN 模式"
    for name in (
        "SET FILTER ON/OFF",
        "BT PAIRMODE",
        "BT PAIRMODE <unquoted>",
        "BT MODE",
        "BT MODE <wlan>",
        "NET SNMP",
        "RFID ON/OFF",
        "RFID RETRYERROR ON/OFF",
        "RFID ERROR",
        "NFC MODE",
    ):
        yield name, 0, "UNKNOWN", f"{name} 无 UNKNOWN 模式"
    for pin in range(1, 4):
        yield f"LED{pin}", 0, 2, "LED 只接受 0 或 1"
    yield "SET GAP <power>", 0, -1, "最低灵敏度为 0"
    for axis, value in enumerate([25, "X", 6, 3]):
        yield "SET COM1", axis, value, "波特率、校验、数据位、停止位第 %d 项表外值" % (axis + 1)
    yield "SET PRINTKEY <copies>", 0, "X", "数字模式要求标签数"
    yield "SET FEED_LEN", 0, "X", "走纸长度要求点数"
    yield "SET RESPONSE <job>", 1, "END", "回执模式只列 ON、OFF、BATCH"
    yield "SET DAYLIGHT_SAVE <schedule>", 0, "XYZ 1 4:00", "第 316 页月份枚举外值"
    for index in (0, 5):
        yield "WLAN WEP", 0, index, "密钥索引只允许 1 至 4"
    for value in ("abcd", "abcdef", "Z" * 10, "Z" * 26):
        yield "WLAN WEP", 1, value, "长度须为 5/13 字符或 10/26 十六进制数位"
    for form in ("WLAN PORT", "NET PORT"):
        yield form, 0, "X", "原始端口要求端口号"
    yield "NET DNS", 1, "10.0.0.256", "备用 DNS 必须是 IP 地址"
    for form in ("OPEN", "OPEN <expression>"):
        yield form, 2, 2, "文件句柄只列 0 或 1"
    for form in ("SEEK", "WRITE", "READ", "PUT", "GET"):
        yield form, 0, 2, "文件句柄只列 0 或 1"
    yield "COPY", 0, "Z", "来源存储器不存在 Z 区"
    yield "FOR", 0, "ABCDEFGHI", "循环变量最多 8 个字符"
    yield "FOR", 3, 0, "步长须为正数或负数"
    for form in ("IF", "ELSEIF", "WHILE", "DO WHILE", "DO UNTIL", "LOOP WHILE", "LOOP UNTIL"):
        yield form, 0, "(", "条件缺少右括号和操作数"
    for form in ("PREINPUT", "POSTINPUT"):
        yield form, 0, '"X', "字符串表达式缺少右引号"
    yield "INPUT", 0, "X" * 21, "提示最多 20 字符"
    yield "INPUT", 1, 256, "输入长度最多 255"
    yield "OUTR", 1, "|", "只列逗号与分号"
    yield "OUT", 0, "FAX", "端口只列 COM、USB、NET"
    yield "~#", 1, "@2", "屏幕只列 @0、@1"
    yield from _invalid_basic()
    yield from _invalid_symbols()


def _invalid_basic():
    for name in ("FREAD$( )", "FSEARCH()"):
        yield name, 1, 2, "文件句柄只列 0 或 1"
    for name in ("INP( )", "INP$( )"):
        yield name, 1, 2, "串口只列 COM1"
    # A BASIC assignment cannot write the result of a function into an
    # arithmetic expression. These check the destination, not evaluation.
    functions = (
        "ABS ASC CHR$ XOR$ LOF LOB GETKEY INT LEFT$ LEN MID$ RIGHT$ STR$ "
        "STRCOMP INSTR TEXTPIXEL BARCODEPIXEL VAL NOW$ FORMAT$ TRIM$ LTRIM$ RTRIM$"
    )
    for name in functions.split():
        yield name + "( )", 0, "1+1", "调用函数的赋值左侧必须是变量"
    for name in (
        "TOUCHPRESS()",
        "MULTIKEY()",
        "RECORDSET$ ( )",
        "REPLACE$()",
        "GETSETTING$()",
        "DATEADD()",
        "GETSENSOR()",
    ):
        yield name, 0, "1+1", "调用函数的赋值左侧必须是变量"
    for name in (
        "<assignment>",
        "NOW",
        "PEEL",
        "WEEK",
        "@DAY",
        "_MODEL$",
        "_SERIAL$",
        "_VERSION$",
        "LABEL <read>",
        "LABEL <read string>",
        *(f"GPI{n}" for n in range(1, 5)),
        *(f"KEY{n}" for n in range(1, 7)),
    ):
        yield name, 0, "1+1", "赋值左侧不能是算术表达式"
    for name in ("YEAR", "MONTH", "DATE", "HOUR", "MINUTE", "SECOND"):
        for prefix in ("", "@"):
            yield prefix + name + " <read>", 0, "1+1", "时钟变量读取到可赋值目标"
    for i in (0, 1):
        for power in (0, 31):
            yield "RFID POWER", i, power, "表内所有机型的读写功率均落在 1 至 30 内"
    for name in ("RFID WRITE <UHF>", "RFID WRITE <UHF variable>"):
        yield name, 4, "TID", "UHF 的 TID 区不能写入"
    yield "RFID READ <UHF>", 0, "100000000", "解锁口令超过 FFFFFFFF"
    for name in ("RFID WRITE <HF>", "RFID WRITE <HF variable>"):
        yield name, 1, 2, "写入锁定位只取 0、1"
    yield "RFID RFLOCK PERMABLOCK", 3, "GGGGGGGG", "H 格式口令要求十六进制"
    for pin in (0, 8):
        yield "SET GPO", 0, pin, "输出引脚只列 1 至 7"
    for field in range(2, 6):
        yield "SET GPO", field, 32001, "第 %d 个时序字段超过 32000 毫秒" % (field - 1)
    yield "GPM", 1, 2, "电平值只能是 0 或 1"


def _invalid_symbols():
    yield "TEXT <bytes>", 3, 45, "只列四个直角方向"
    yield "TEXT <expression>", 6, 4, "对齐参数只列 0 至 3"
    yield "BLOCK <bytes>", 10, 2, "自动缩放选项只列 0 或 1"
    for sym in ("128", "EAN128", "39", "39C", "93"):
        yield "BARCODE " + sym, 3, 4, "可读文字选项只列 0 至 3"
    for sym in ("25I", "25S", "CPOST", "MSI", "MSIC", "PLESSEY"):
        yield "BARCODE " + sym, -1, "12X3", "只允许十进制数字"
    for sym in ("39S", "LOGMARS"):
        yield "BARCODE " + sym, -1, "abc", "标准 Code 39 不接受小写字母"
    for sym in ("11", "CODA"):
        yield "BARCODE " + sym, -1, "12X3", "X 不在字符表中"
    for sym, limit in [("DPI", 11), ("DPL", 13), ("ITF14", 13), ("EAN14", 13)]:
        yield "BARCODE " + sym, -1, "1" * (limit + 1), "超出 %d 位数据上限" % limit
    yield "TLC39", 8, "1234567", "ECI 必须为 6 位数字"
    yield "CODABLOCK", 2, 45, "只列四个直角方向"
    yield "MPDF417", 5, 5, "列数只列 0 至 4"
    for suffix in ("", " <bytes>"):
        for field, value in [(3, 21), (4, 100), (4, 105), (4, 233), (7, 27)]:
            yield "AZTEC" + suffix, field, value, f"AZTEC 第 {field + 1} 项表外值 {value}"
        for field, value in [(5, 2), (6, 9), (11, 1), (11, 10), (12, 3), (12, 100), (15, 2)]:
            yield "PDF417" + suffix, field, value, f"PDF417 第 {field + 1} 项表外值 {value}"
        yield "MAXICODE" + suffix, 2, 7, "模式表不含 7"
        yield "DMATRIX" + suffix, 9, 11, "ECC 200 尺寸表无 10×11 正方形"
    yield "DMATRIX", -1, "~d256", "十进制转义上限 255"
    yield "MAXICODE <bytes>", 2, 6, "Lm 计长参数只适用于模式 4 和 5"
    yield "MAXICODE <postal>", 5, "12345", "美国模式 2 缺少附加 4 位"
    for name in ("QRCODE <manual>", "QRCODE <manual quoted>"):
        yield name, -1, "N 12A3", "数字分段混入字母"
        yield name, -1, "A abc", "字母数字分段不包含小写字母"
        yield name, -1, "K 0040", "日文分段超出列明的 Shift JIS 范围"
    for sym in (
        "RSS14",
        "RSS14T",
        "RSS14S",
        "RSS14SO",
        "RSSLIM",
        "RSSEXP",
        "EAN13",
        "EAN8",
        "UPCA",
        "UPCE",
        "UCC128CCA",
        "UCC128CCC",
    ):
        for idx, value in [(3, 0), (3, 11), (4, 0), (4, 3)]:
            yield "RSS " + sym, idx, value, "模块宽度限 1 至 10，分隔行高度限 1 至 2"
    for width in (1, 3, 21, 24):
        yield "RSS RSSEXP", 5, width, "扩展段宽要求 2 至 22 内偶数"
    for sym in ("UCC128CCA", "UCC128CCC"):
        for height in (0, 501):
            yield "RSS " + sym, 5, height, "线性码高度限 1 至 500 点"
