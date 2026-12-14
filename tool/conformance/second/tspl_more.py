"""TSPL/TSPL2 manual 3.0. Printed page numbers correspond to PDF index +18.

Extra offline positive controls. Neither the production catalogue nor any
encoder output is an input. The declared statements are never executed.
"""

from itertools import product


def _line(page, form, args, statement, rule):
    # p. X. Required quotes and the position of every optional field are
    # supplied by the individual fixture, not by a generic text serializer.
    return dict(
        page=str(page),
        form=form,
        args=list(map(str, args)),
        expected=statement.encode("ascii") + b"\r\n",
        rule=rule,
    )


def _media():
    for page, command in [(6, "GAPDETECT"), (7, "BLINEDETECT"), (8, "AUTODETECT")]:
        yield _line(
            page,
            command + " <size>",
            [1200, 36],
            command + " 1200,36",
            "300 dpi 对应 100 mm 纸长、3 mm 间隔，发送点数",
        )
    yield _line(18, "REFERENCE", [0, 0], "REFERENCE 0,0", "恢复未平移的原点")
    for y in (-300, 0, 203, 300):
        yield _line(20, "SHIFT", [y], f"SHIFT {y}", "省略横向值，零与一英寸端点")
    for n in (203, 300):
        for x, y in product((-n, 0, n), repeat=2):
            if (x, y) in ((300, -300), (0, 0)) and n == 300:
                continue
            yield _line(20, "SHIFT <xy>", [x, y], f"SHIFT {x},{y}", f"{n} dpi 两轴一英寸内的正负方向及零值")
    yield _line(41, "DELAY", [3000], "DELAY 3000", "示例三秒以毫秒表示")


def _display():
    for kind, args, wire, reason in [
        ("colors", [0, 16777215], "0,16777215", "黑白两端的 24 位 RGB 十进制"),
        ("bar", [0, 0, 80, 1], "0,0,80,1", "从屏幕原点画一像素高横线"),
        ("frame", [0, 0, 80, 20, 1], "0,0,80,20,1", "细框省略半径"),
        ("rounded", [0, 0, 80, 20, 1, 10], "0,0,80,20,1,10", "半径为短边的一半"),
        ("bmp", [1, 2, "Logo2026.BMP"], '1,2,"Logo2026.BMP"', "保留图片文件名大小写"),
        ("text", [10, 30, "1", "1234567890"], '10,30,"1","1234567890"', "第 44 页无旋转及放大参数"),
    ]:
        yield _line("43–44", "DISPLAY <" + kind + ">", args, "DISPLAY " + wire, reason)
    for angle in (0, 90, 180, 270):
        fields = [10, 30, "1", angle]
        header = f'DISPLAY 10,30,"1",{angle}'
        for kind, scales, suffix in [("rotate", [], ""), ("scale", [1], ",1"), ("scale-xy", [1, 4], ",1,4")]:
            yield _line(
                "43–44",
                "DISPLAY <" + kind + ">",
                [*fields, *scales, "A,B"],
                header + suffix + ',"A,B"',
                f"旋转 {angle} 度，内容逗号保留在引号内",
            )
        for align in (1, 2, 3):
            yield _line(
                "43–44",
                "DISPLAY <align>",
                [*fields, 1, 4, align, "Left"],
                header + f',1,4,{align},"Left"',
                f"旋转 {angle} 度，两轴倍率与对齐 {align}",
            )
    yield _line(
        "46–47",
        "MENU",
        ['"TSPL"', "LIST$", "OPTION$"],
        'MENU "TSPL",LIST$,OPTION$',
        "第 47 页示例以字符串变量接收选择结果",
    )
    yield _line(
        46,
        "MENU <items>",
        ['"Media"', "Gap\nBlack Mark\nAuto", "CHOICE"],
        'MENU "Media","Gap"+CHR$(13)+CHR$(10)+"Black Mark"+CHR$(13)+CHR$(10)+"Auto",CHOICE',
        "三项列表插入两对 CR LF 表达式，保留项内空格",
    )


def _graphics():
    for page, name, fields, statement, reason in [
        (52, "BAR", [0, 0, 1, 1], "BAR 0,0,1,1", "单点黑色"),
        (70, "BOX", [0, 0, 40, 40, 1], "BOX 0,0,40,40,1", "原点方框，省略半径"),
        (70, "BOX RADIUS", [0, 0, 40, 40, 1, 0], "BOX 0,0,40,40,1,0", "显式使用默认半径"),
        (72, "CIRCLE", [250, 20, 100, 5], "CIRCLE 250,20,100,5", "手册以直径表达，不改为半径"),
        (73, "ELLIPSE", [10, 120, 100, 400, 5], "ELLIPSE 10,120,100,400,5", "纵向椭圆使用宽高"),
        (73, "ELLIPSE", [10, 10, 400, 100, 2], "ELLIPSE 10,10,400,100,2", "横向椭圆使用宽高"),
        (80, "ERASE", [0, 0, 1, 1], "ERASE 0,0,1,1", "擦除原点单个像素"),
        (92, "PUTBMP", [0, 0, "A1234567.BMP"], 'PUTBMP 0,0,"A1234567.BMP"', "省略灰阶参数"),
        (94, "PUTPCX", [10, 10, "SAMPLE.PCX"], 'PUTPCX 10,10,"SAMPLE.PCX"', "依语法行使用 PCX 动词"),
        (95, "PUTPNG", [100, 100, "test.png"], 'PUTPNG 100,100,"test.png"', "手册小写 PNG 文件名"),
        (112, "REVERSE", [0, 0, 1, 1], "REVERSE 0,0,1,1", "反转原点单个像素"),
        (113, "DIAGONAL", [50, 200, 200, 50, 16], "DIAGONAL 50,200,200,50,16", "终点纵坐标小于起点"),
    ]:
        yield _line(page, name, fields, statement, reason)


def _symbols():
    # pp. 54–60: permitted widths, check-digit parity and data sizes.
    yield from [
        ("11", 2, 6, "0123456789"),
        ("25", 2, 5, "0012"),
        ("25C", 1, 3, "007"),
        ("25I", 1, 2, "0038"),
        ("25S", 1, 3, "0083"),
        ("39", 1, 3, "A-1"),
        ("39C", 1, 3, "A-7"),
        ("39S", 1, 2, "A.1"),
        ("93", 1, 3, "011"),
        ("CODA", 2, 5, "01-23"),
        ("CODE49", 2, 2, "K" * 81),
        ("CPOST", 3, 7, "003012"),
        ("DPI", 2, 6, "01020304050"),
        ("DPL", 2, 6, "0102030405060"),
        ("EAN14", 1, 1, "0123456789012"),
        ("ITF14", 2, 5, "0123456789012"),
        ("LOGMARS", 2, 4, "A B-7"),
        ("MSI", 1, 3, "000001"),
        ("MSIC", 1, 3, "000009"),
        ("PLANET", 2, 2, "1234567890123"),
        ("PLESSEY", 1, 3, "00345"),
        ("POST", 1, 1, "123456789"),
        ("POST", 1, 1, "12345678901"),
        ("TELEPEN", 2, 6, "aZ9" * 10),
        ("TELEPENN", 2, 6, "0123456789" * 6),
    ]
    for code, base in [
        ("EAN13", "401234567890"),
        ("EAN8", "0012345"),
        ("UPCA", "01234567890"),
        ("UPCE", "234567"),
    ]:
        for name, suffix in [(code, ""), (code + "+2", "00"), (code + "+5", "00003")]:
            yield name, 1, 1, base + suffix
        if code in ("UPCA", "UPCE"):
            yield code.replace("UPC", "UP") + "+5", 1, 1, base + "00003"


def _linear():
    # Readable-text placement is independent of the symbol's alignment.
    for symbol, narrow, wide, data in _symbols():
        for hri, rotation, align in product(range(4), (0, 90, 180, 270), ("", "0", "1", "2", "3")):
            args = [400, 160, 60, hri, rotation, narrow, wide, align, data]
            field = "" if align == "" else align + ","
            line = f'BARCODE 400,160,"{symbol}",60,{hri},{rotation},{narrow},{wide},{field}"{data}"'
            reason = f"{symbol} 人眼可读文字 {hri}，旋转 {rotation}，条码对齐 {align or '省略'}"
            yield _line("54–63", "BARCODE " + symbol, args, line, reason)


def _rss():
    for code in (
        "RSS14",
        "RSS14T",
        "RSS14S",
        "RSS14SO",
        "RSSLIM",
        "RSSEXP",
        "EAN8",
        "EAN13",
        "UPCA",
        "UCC128CCA",
        "UCC128CCC",
    ):
        columns = (None,)
        if code == "RSSEXP":
            columns = range(2, 23, 2)
        if code.startswith("UCC"):
            columns = (1, 500)
        main = {"EAN8": "1234567", "EAN13": "123456789012"}.get(code, "1234567890")
        data = main + "|ABCDEFG"
        for rotation, module, sep, extra in product((0, 90, 180, 270), (1, 10), (1, 2), columns):
            tail = "" if extra is None else f",{extra}"
            args = [300, 300, rotation, module, sep]
            if extra is not None:
                args.append(extra)
            line = f'RSS 300,300,"{code}",{rotation},{module},{sep}{tail},"{data}"'
            yield _line(
                "106–108",
                "RSS " + code,
                [*args, data],
                line,
                f"{code} 旋转 {rotation}，倍率 {module}，分隔高度 {sep}，段宽或线高 {extra or '无'}",
            )


def _files_and_statements():
    for kind, file in (("FIRMWARE", "Save2026.NEW"), ("CONFIG", "Save2026.CFG")):
        yield _line(
            50, "EXPORT " + kind, [file], f'EXPORT {kind} "{file}"', "备份保留大小写及后缀，文件名不要求 AUTO"
        )
    for form, prefix in (("DOWNLOAD", ""), ("DOWNLOAD F", "F,"), ("DOWNLOAD E", "E,")):
        yield _line(
            "149–150",
            form,
            ["Label123.BAS"],
            f'DOWNLOAD {prefix}"Label123.BAS"',
            "程序名恰好占满 8.3，分别指定缺省、主板及扩展存储",
        )
    yield _line(157, "RUN", ["Label123.BAS"], 'RUN "Label123.BAS"', "八字符主文件名与大写程序扩展名")
    for op in ("<", ">", "<=", ">=", "<>"):
        condition = "COUNT" + op + "0"
        yield _line(195, "ELSEIF", [condition], "ELSEIF " + condition + " THEN", "关系运算 " + op)
    for target in ("A", "MAINLOOP"):
        yield _line(199, ":LABEL", [target], ":" + target, "定义一或八字符标签，冒号后无空格")
        yield _line(199, "GOSUB", [target], "GOSUB " + target, "调用一或八字符子过程")
        yield _line(201, "GOTO", [target], "GOTO " + target, "跳转标签上限八字符")
    yield _line(
        201,
        "<assignment>",
        ["B$", '"TOTAL="+STR$(TOTAL)'],
        'B$="TOTAL="+STR$(TOTAL)',
        "目标为字符串变量，右侧拼接字面量与函数调用",
    )
    yield _line(210, "PREINPUT", ['"<"'], 'PREINPUT "<"', "起始符为带引号的字面量")
    yield _line(211, "POSTINPUT", ['">"'], 'POSTINPUT ">"', "终止符为带引号的字面量")
    yield _line(
        214,
        "REM",
        ['TEXT 0,0,"1",0,1,1,"A"'],
        'REM TEXT 0,0,"1",0,1,1,"A"',
        "注释正文内部包含命令、逗号及引号",
    )


def _basic():
    # The assignment and call syntax are checked independently of evaluation.
    for page, name, fields, target, body, reason in [
        (159, "ABS", ["-100"], "A", "-100", "负整数"),
        (160, "ASC", ['"A"'], "CODE1", '"A"', "带数字的赋值目标"),
        (161, "CHR$", ["A"], "WORD$", "A", "字符码由变量提供"),
        (162, "XOR$", ["DATA$", "PASS$"], "ENC$", "DATA$,PASS$", "多字符变量和字符串赋值"),
        (165, "EOF", [0], "DONE", "0", "文件句柄零"),
        (175, "LOF", ['"DATA1"'], "SIZE1", '"DATA1"', "无扩展名的文件"),
        (177, "LOC", [1], "POS1", "1", "文件句柄一"),
        (179, "FREAD$", [0, 1], "ONE$", "0,1", "句柄零读一个字节"),
        (203, "INP$", [1], "BYTE1$", "1", "COM1 读字符至字符串变量"),
        (204, "INP", [1], "BYTE1", "1", "COM1 读字符码至数字变量"),
        (206, "LOB", [], "LEN1", "", "多字符赋值目标，无参数括号"),
        (219, "GETKEY", [], "PRESS1", "", "含数字的赋值目标，无参数括号"),
        (221, "INT", ["-0.75"], "NUM1", "-0.75", "负小数"),
        (223, "LEFT$", ["MSG$", 1], "F$", "MSG$,1", "首字符"),
        (224, "LEN", ['"X Y"'], "NUM", '"X Y"', "带空格的字符串常量"),
        (225, "MID$", ["A$", 2, 1], "M$", "A$,2,1", "起始位置大于一"),
        (226, "RIGHT$", ["MSG$", 1], "L$", "MSG$,1", "末字符"),
        (227, "STR$", ["F+G"], "H$", "F+G", "两变量求和"),
        (239, "TEXTPIXEL", ["MSG$", '"3"', 1], "W1", 'MSG$,"3",1', "三号字体原倍率"),
        (241, "BARCODEPIXEL", ["B$", '"128"', 1, 1], "W2", 'B$,"128",1,1', "Code 128 等宽比例"),
        (243, "VAL", ['"001.5"'], "COUNT1", '"001.5"', "含前导零和小数点"),
        (246, "NOW$", [], "TODAY$", "", "含字符串标记的赋值目标，无参数括号"),
        (257, "FSEARCH", [0, "KEY$"], "POS2", "0,KEY$", "零句柄，检索项为变量"),
        (259, "TOUCHPRESS", [0, 0, 20, 10], "HIT1", "0,0,20,10", "包含屏幕原点的检测区"),
        (268, "REPLACE$", ["A$", "OLD$", "NEW$"], "B$", "A$,OLD$,NEW$", "替换串和匹配串均由变量提供"),
    ]:
        form = name + ("( )" if page < 250 else "()")
        yield _line(page, form, [target, *fields], f"{target}={name}({body})", reason)
    # Page 262 skips several values, including 74 and 76. This is a list,
    # not a continuous range. Here use the key names explicitly cited in the
    # example, the final key, plus the adjacent function keys.
    for code, name in [(1, "ESC"), (72, "UP"), (80, "DOWN"), (87, "F11"), (88, "F12")]:
        yield _line("261–263", "MULTIKEY()", ["HIT2", code], f"HIT2=MULTIKEY({code})", "按键表扫描码 " + name)


def _reads():
    for page, source, destination in [
        (247, "NOW", "DAY1"),
        (322, "PEEL", "SENSE1"),
        (342, "WEEK", "W1"),
        (352, "@DAY", "D1$"),
        (356, "_MODEL$", "ID1$"),
        (357, "_SERIAL$", "ID2$"),
        (358, "_VERSION$", "ID3$"),
    ]:
        yield _line(
            page,
            source,
            [destination],
            destination + "=" + source,
            "带数字后缀的目标变量，保留系统变量前缀和类型标记",
        )
    for key in range(1, 7):
        page = "201,326" if key < 4 else "201,263,326"
        yield _line(page, f"KEY{key}", [f"K{key}"], f"K{key}=KEY{key}", "按键状态写入对应编号的变量")
    for pin in range(1, 5):
        yield _line("201,409,412", f"GPI{pin}", [f"P{pin}"], f"P{pin}=GPI{pin}", "输入引脚编号与结果变量同序")
    yield _line(334, "LABEL <read>", ["A"], "A=LABEL", "示例中的数字赋值")
    yield _line(334, "LABEL <read string>", ["A$"], "A$=STR$(LABEL)", "示例使用 STR$ 转成字符串")
    for page, pp, clock, target in [
        (336, 349, "YEAR", "YY"),
        (338, 350, "MONTH", "MO"),
        (340, 351, "DATE", "DD"),
        (343, 353, "HOUR", "HH"),
        (345, 354, "MINUTE", "MI"),
        (347, 355, "SECOND", "SS"),
    ]:
        yield _line(page, clock + " <read>", [target], f"{target}={clock}", "时钟数字分量赋值到双字符目标")
        yield _line(
            pp,
            "@" + clock + " <read>",
            [target + "$"],
            f"{target}$=@{clock}",
            "TSPL2 时钟字符串保留 @ 及目标类型",
        )


def _settings():
    for n in range(7):
        key = f"SET KEY{n} INPUT"
        yield _line(276, key, ["PRINT 1"], f'{key} "PRINT 1"', "键盘输入保留引号内的空格")
    for highest in (15, 31, 63, 255):
        yield _line(
            286, "SET GAP <power>", [highest], f"SET GAP {highest}", "选择第 286 页不同机型感应范围上端点"
        )
    yield _line(297, "SET PRINTKEY <copies>", [1], "SET PRINTKEY 1", "显式一份与开关选项区分")
    yield _line(300, "SET FEED_LEN", [100], "SET FEED_LEN 100", "手册一百点走纸")
    yield _line(311, "SET AUTORUN", ["AUTO.BAS"], 'SET AUTORUN "AUTO.BAS"', "默认程序名")
    for page, command, payload in [
        (359, "BT NAME", "Label1234567890"),
        (360, "BT PINCODE", "000012345678901"),
        (402, "NFC WRITE", "0123" * 512),
    ]:
        yield _line(page, command, [payload], f'{command} "{payload}"', f"纯 ASCII 恰好 {len(payload)} 字节")
    for page, prefix in [(368, "WLAN"), (371, "NET")]:
        yield _line(
            page,
            prefix + " IP",
            ["192.0.2.130", "255.255.255.128", "192.0.2.129"],
            prefix + ' IP "192.0.2.130","255.255.255.128","192.0.2.129"',
            "使用非整字节子网掩码",
        )
        yield _line(page + 1, prefix + " PORT", [8000], prefix + " PORT 8000", "显式非默认端口")
    yield _line(373, "NET NAME", ["TEST"], 'NET NAME "TEST"', "手册无连字符的服务器名")
    yield _line(
        374,
        "NET DNS",
        ["192.0.2.254", "198.51.100.1"],
        'NET DNS "192.0.2.254","198.51.100.1"',
        "分属两个子网的主次地址",
    )
    yield _line(
        "389–391",
        "RFID RFLOCK PERMABLOCK",
        [0, 3, "H", "12345678"],
        "RFID RFLOCK,PERMABLOCK,0,3,H,12345678",
        "第 391 页零起始地址，三块",
    )


def cases():
    yield from _media()
    yield from _display()
    yield from _graphics()
    yield from _linear()
    yield from _rss()
    yield from _files_and_statements()
    yield from _basic()
    yield from _reads()
    yield from _settings()
