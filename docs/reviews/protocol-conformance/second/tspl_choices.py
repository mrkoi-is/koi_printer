"""TSPL/TSPL2 3.0 optional fields and alternate selectors. Offline only.

Program pages are printed numbers. No observed values, form metadata, or
production encoder are inputs to this generator.
"""

from itertools import product


def _case(page, name, args, line, rule, *, read=False):
    row = {
        "page": str(page),
        "form": name,
        "args": list(map(str, args)),
        "expected": line.encode("ascii") + b"\r\n",
        "rule": rule,
    }
    if read:
        row["reply"] = "responseWindow"
    return row


def _linear():
    # TSC pp. 54–60: data lengths include the add-on but not the check digit.
    # Widths follow the ratio table or the printed examples on pp. 62–63.
    symbols = [
        ("25", 2, 4, "0022"),
        ("25C", 2, 5, "12345"),
        ("25S", 2, 6, "2435"),
        ("25I", 1, 2, "6677"),
        ("39", 1, 2, "TSPL"),
        ("39C", 1, 3, "AA-1"),
        ("39S", 2, 4, "AA-2"),
        ("93", 2, 6, "AC1"),
        ("CODA", 2, 4, "0001"),
        ("POST", 1, 1, "01234"),
        ("CPOST", 3, 7, "100001"),
        ("MSI", 1, 3, "0003"),
        ("MSIC", 1, 3, "0004"),
        ("PLESSEY", 2, 6, "0024"),
        ("ITF14", 2, 4, "1012345678901"),
        ("EAN14", 2, 2, "2012345678901"),
        ("11", 2, 6, "12-34"),
        ("TELEPEN", 2, 6, "abcXYZ"),
        ("TELEPENN", 2, 6, "910233"),
        ("PLANET", 2, 2, "12345678901"),
        ("CODE49", 2, 2, "ABC1234"),
        ("DPI", 2, 6, "00123456789"),
        ("DPL", 2, 6, "0012345678912"),
        ("LOGMARS", 2, 4, "CODE.39"),
    ]
    for family, value in (("EAN13", "123456789012"), ("EAN8", "1234567"),
                          ("UPCA", "12345678901"), ("UPCE", "123450")):
        symbols.extend([(family, 2, 2, value), (family + "+2", 2, 2, value + "12"),
                        (family + "+5", 2, 2, value + "12345")])
        if family.startswith("UPC"):
            symbols.append((family.replace("UPC", "UP") + "+5", 2, 2, value + "12345"))
    code128 = [
        ("128", 2, 2, "abc123"),
        ("EAN128", 2, 2, "101234"),
        ("128M", 2, 2, "!1051234"),
        ("EAN128M", 2, 2, "!105!102101234"),
    ]
    for symbol, narrow, wide, data in symbols + code128:
        # Couple the three input routes to one independently stated wire line.
        controls = [(2, 180, 3)]
        if symbol in {"128", "EAN128", "128M", "EAN128M"}:
            controls = product(range(4), (0, 90, 180, 270), ("", "0", "1", "2", "3"))
        for hri, rot, align in controls:
            option = "" if align == "" else f"{align},"
            wire = f'BARCODE 320,240,"{symbol}",50,{hri},{rot},{narrow},{wide},{option}"{data}"'
            args = [320, 240, symbol, 50, hri, rot, narrow, wide, align]
            reason = f"{symbol} 可读文字 {hri}，旋转 {rot}，对齐 {option[:-1] or '省略'}"
            yield _case("54–63", "BARCODE", [*args, data], wire, reason)
            yield _case("54–63", "BARCODE <bytes>", [*args, data.encode("ascii").hex()], wire, reason)
            if symbol in {"128", "EAN128", "128M", "EAN128M"}:
                yield _case("54–63", "BARCODE " + symbol, [*args[:2], *args[3:], data], wire, reason)


def _two_dimensional():
    # Page 78 shows row and col immediately after x6 with no a0.
    for suffix, data in [("", "TEST"), (" <bytes>", "54455354")]:
        yield _case("76–78", "DMATRIX" + suffix, [100, 50, 400, 400, 126, 6, 0, "", 18, 18, data],
                    'DMATRIX 100,50,400,400,c126,x6,18,18,"TEST"',
                    "省略默认方形参数，行列数保留")
        for comp, center, trunc in product(range(2), repeat=3):
            args = [50, 50, 900, 600, 0, comp, 4, center, 50, 300, 50, 4, 4, 40, 4, trunc, data]
            body = "L4,TEST" if suffix else '"TEST"'
            wire = f"PDF417 50,50,900,600,0,P{comp},E4,M{center},U50,300,50,W4,H4,R40,C4,T{trunc},{body}"
            yield _case("83–86", "PDF417" + suffix, args, wire,
                        f"压缩 {comp}、居中 {center} 与截短 {trunc} 独立取值")
        for flag, menu, reverse in product(range(2), repeat=3):
            args = [10, 310, 0, 4, 1, flag, menu, 1, reverse, data]
            body = "4,TEST" if suffix else '"TEST"'
            yield _case("88–89", "AZTEC" + suffix, args,
                        f"AZTEC 10,310,0,4,1,{flag},{menu},1,{reverse},{body}",
                        f"启用 ESC 解释 {flag}、菜单标记 {menu}、反白 {reverse}")
        for angle, (alignment, end) in product((0, 90, 180, 270), [("", ""), (2, ",2")]):
            args = [15, 15, 790, 90, "0", angle, 8, 8, 20, alignment, "", data]
            yield _case("118–120", "BLOCK" + suffix, args, f'BLOCK 15,15,790,90,"0",{angle},8,8,20{end},"TEST"',
                        f"旋转 {angle}，行距 20，对齐 {end[1:] or '省略'}，省略收缩位")
    # The version and mask selectors are independent of the mode and raw-byte framing.
    for model, mask in product((1, 2), range(9)):
        opts = [100, 10, "M", 7, 0, 0, model, mask, 0]
        header = f"QRCODE 100,10,M,7,A,0,M{model},S{mask},"
        for name, value, field in (("QRCODE", "XY", '"XY"'), ("QRCODE <bytes>", "5859", "L2,XY")):
            yield _case("96–98", name, [*opts, value], header + field, f"自动编码，型号 {model}，掩码 {mask}")
    for ecc, angle in product("LMQH", (0, 90, 180, 270)):
        args = [100, 10, ecc, 7, angle, 0, "", "", 0, "N 123456"]
        for name, field in (("manual", "L7,N123456"), ("manual quoted", '"N123456"')):
            yield _case("96–98", f"QRCODE <{name}>", args, f"QRCODE 100,10,{ecc},7,M,{angle},{field}",
                        f"手动数字段，纠错 {ecc}，旋转 {angle}，省略型号及掩码")
    for ecc, typ, angle in product("MH", range(39), (90, 180, 270)):
        yield _case(103, "RMQR", [4, 7, ecc, 3, typ, angle, "1"],
                    f'RMQR 4,7,{ecc},3,{typ},{angle},"1"', f"纠错 {ecc}，尺寸编号 {typ}，旋转 {angle}")
    for angle in (180, 270):
        payload = "001220000456|ABCDEFG"
        statement = f'RSS 310,10,"UPCE",{angle},2,2,"{payload}"'
        yield _case("106–110", "RSS", [310, 10, "UPCE", angle, 2, 2, 2, 1, payload],
                    statement, f"通用入口，压缩规则一，旋转 {angle}")
        yield _case("106–110", "RSS UPCE", [310, 10, angle, 2, 2, payload],
                    statement, f"直接入口，压缩规则一，旋转 {angle}")


def _gpio():
    # PRINTER is a worked example on p. 38 despite the omission on p. 36.
    yield _case("36,38", "SELFTEST <page>", ["PRINTER"], "SELFTEST PRINTER", "第 38 页自测命令示例")
    yield _case(145, "~#", ["Testing", ""], 'OUT "~#Testing~&"', "提示结束后省略行号")
    conditions = (
        "FAULT", "FAULT RIBBON", "FAULT PAPER", "FAULT CARRIAGE", "FAULT MEMORY",
        "FAULT CUTTER", "FAULT OVERHEAT", "PAUSE", "TAKELABEL", "PRINT",
        "FORWARD", "BACKWARD", "LOWLABEL", "LOWRIBBON",
    )
    for signal, pulse in (("HIGH", 0), ("LOW", 0), ("POS", 100), ("NEG", 100)):
        for port, state in product(range(1, 8), conditions):
            yield _case("407–408", "SET GPO", [port, signal, 100, pulse, 100, pulse, state],
                        f"SET GPO{port} {signal},100,{pulse},100,{pulse},{state}",
                        f"输出口 {port}、信号 {signal} 与触发条件 {state}")
        for port in range(1, 5):
            yield _case(409, "SET GPI", [port, signal, pulse, "PRINT", 0, "", "OFF"],
                        f"SET GPI{port} {signal},{pulse},PRINT",
                        f"输入口 {port}、信号 {signal}，PRINT 批处理不附份数")


def _rfid():
    # Page 383 calls the size a bit length, while pp. 384–388 count the
    # actual hex digits in the examples. Follow those examples verbatim
    # for the lengths of identification and password fields.
    for bank, fmt, size, value in [
        ("TID", "H", 16, None),
        ("USR", "A", 8, "Label123"),
        ("USR", "H", 12, "987654321012"),
        ("ACS", "H", 8, "12345678"),
        ("KIL", "H", 8, "12345678"),
        ("PC", "H", 4, "3400"),
    ]:
        label = bank + ": "
        yield _case("383–388", "RFID READ <UHF>", [0, fmt, 0, size, bank, label],
                    f'RFID READ,0,{fmt},0,{size},{bank},"{label}"',
                    f"UHF 读取 {bank}，表示方式 {fmt}，带提示", read=True)
        if value is None:  # TID can be read only.
            continue
        for suffix, data, wire in [("", value, f'"{value}"'), (" variable", "DATA$", "DATA$")]:
            yield _case("383–388", f"RFID WRITE <UHF{suffix}>", [0, fmt, 0, size, bank, data],
                        f"RFID WRITE,0,{fmt},0,{size},{bank},{wire}", f"UHF {bank}，表示方式 {fmt}")
    # Page 389 defines a 32-bit passcode. Use four ASCII digits in A format.
    # This is a grammar-derived case. The worked examples use eight H digits.
    yield _case("383,389–390", "RFID RFLOCK", ["LOCK", "ON", "OFF", "OFF", "OFF", "A", "1234"],
                "RFID RFLOCK,LOCK,EPC,,,,A,1234", "A 格式四个 ASCII 字符，EPC 后保留空位")
    yield _case("383,389–390", "RFID RFLOCK PERMABLOCK", [1, 2, "A", "1234"],
                "RFID RFLOCK,PERMABLOCK,1,2,A,1234", "连续两个块，A 格式四个 ASCII 字符")
    # p. 397 uses the number of encoded characters. For the single-bit EAS
    # field, a size of one with ASCII '1' checks the grammar only.
    for bank, fmt, size, value, lock in [
        ("USR", "H", 8, "41424344", 1),
        ("USR", "A", 4, "ABCD", 1),
        ("AFI", "A", 1, "A", 0),
        ("DSFID", "A", 1, "B", 0),
        ("EAS", "A", 1, "1", 0),
    ]:
        yield _case("396–397", "RFID READ <HF>", ["15693", fmt, 0, size, bank, "Read:"],
                    f'RFID READ,15693,0,0,{fmt},0,{size},{bank},"Read:"',
                    f"15693 读取 {bank}，表示方式 {fmt}", read=True)
        for suffix, data, wire in [("", value, f'"{value}"'), (" variable", "DATA$", "DATA$")]:
            args = ["15693", lock, fmt, 0, size, bank, data]
            yield _case("396–397", f"RFID WRITE <HF{suffix}>", args,
                        f"RFID WRITE,15693,0,{lock},{fmt},0,{size},{bank},{wire}",
                        f"15693 写入 {bank}，表示方式 {fmt}，锁定位 {lock}")


def cases():
    yield from _linear()
    yield from _two_dimensional()
    yield from _gpio()
    yield from _rfid()
