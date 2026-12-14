"""Positive evidence for the absence of a command-specific reply descriptor.

Usage: python3 -B docs/reviews/protocol-conformance/second/reply_absence.py \
build/quality/second/accept/gate-03/second [--rows]

The allow-list is transcribed by function from the revisions in manuals.json.
These local formatting, rendering, print-parameter, clock, display or panel
operations consume data without requesting a return to the host.
This is a software contract for a single stimulus, not a claim of wire silence.
ASB, handshakes, notifications, job completion, status, RFID, host I/O, custom
file execution and SGD are outside this proof. Unlisted commands stay open.
No producer, observation or command inventory supplies the expected value.
"""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path
import re
import sys

from reply_proof import ENDPOINTS, HERE, indexed, require, verify


# Cross references describe CCL keys, line endings, units, encodings,
# format/control prefixes, clock literals, font syntax and compression.
CROSS_REFERENCES = {
    "escPos": set(), "cpcl": {20, 272, 293},
    "tspl": {353, 354}, "zpl": {152, 153, 166, 193, 312, 313, 1602, 1603, 1604},
}
# References for secondary aspects of a named form, e.g. ML embeds TEXT or ST.
COMPANION_PAGES = {
    ("cpcl", "124–126"): {107, 144, 145, 146, 158, 159},
    ("cpcl", "158–159"): {107},
    ("zpl", "60"): {104}, ("zpl", "62–63"): {104, 595, 596},
    ("zpl", "186"): {294}, ("zpl", "356"): {294}, ("zpl", "304"): {294},
}
RTC_FIELDS = {
    "YEAR": (336, 349), "MONTH": (338, 350), "DATE": (340, 351),
    "HOUR": (343, 353), "MINUTE": (345, 354), "SECOND": (347, 355),
}
# The frozen gate has no untagged positive for these exact supplemental forms.
EXTRA_ONLY = {
    "zpl": {"^MU", "^ML"},
}

# Baseline population and independently selected subset. A revision of the
# corpus or the review requires reconciling the partition for each endpoint.
POPULATION = {
    "escPos": (5816, 4254),
    "cpcl": (2336, 1857),
    "tspl": (6601, 5677),
    "zpl": (11607, 9808),
    "cpcl.sgd": (0, 0),
    "zpl.sgd": (0, 0),
}


def rules(endpoint):
    """Map exact reviewed forms to body pages (Epson index rows) and effects."""
    result = {}

    def add(pages, effect, *names):
        for name in names:
            require(name not in result, "Duplicate manual rule " + name)
            result[name] = (pages, effect)

    if endpoint == "escPos":
        # Epson TM ESC/POS Commands in Code Order, 2026-12-13.
        # Do not include GS a, GS j, FS ( e or GS ( H, even for disable values.
        for row, group in (
            (1, "HT"), (15, "ESC SP"), (16, "ESC !"), (17, "ESC $"),
            (18, "ESC %"), (19, "ESC &"), (26, "ESC *"), (27, "ESC -"),
            (28, "ESC 2"), (29, "ESC 3"), (32, "ESC ?"), (34, "ESC D"),
            (35, "ESC E"), (36, "ESC G"), (39, "ESC L"), (40, "ESC M"),
            (41, "ESC R"), (42, "ESC S"), (43, "ESC T"), (44, "ESC U"),
            (45, "ESC V"), (46, "ESC W"), (47, "ESC \\"), (48, "ESC a"),
            (57, "ESC r"), (58, "ESC t"), (61, "ESC {"), (62, "FS !"),
            (63, "FS &"), (65, "FS ( A <fn=48>"), (67, "FS ( C <fn=48>"),
            (68, "FS ( C <fn=60>"), (85, "FS -"), (86, "FS ."), (87, "FS 2"),
            (88, "FS ?"), (89, "FS C"), (90, "FS S"), (91, "FS W"), (96, "GS !"),
            (97, "GS $"), (222, "GS B"), (232, "GS L"), (233, "GS P"),
            (235, "GS T"), (237, "GS W"), (238, "GS \\"), (241, "GS b"),
        ):
            add(str(row), "字符、位图模式及打印位置", group)
        # ESC c 5 controls the local button mask. Do not extend this to ESC c 3
        # (paper-end signal), ESC c 4 (offline transition), or ESC = (ASB caveat).
        add("51", "面板按键使能位，仅控制本机按键", "ESC c 5")
        add("219", "下载位图定义", "GS *")
        add("220", "打印下载位图", "GS /")
        add("234", "打印可变高度位图", "GS Q 0")
        for row, op in ((223, "GS C 0"), (224, "GS C 1"), (225, "GS C 2"), (226, "GS C ;")):
            add(str(row), "计数器打印及递增设置", op)
        add("242", "打印计数器值", "GS c")
        for row, group in (
            (37, "ESC J"), (38, "ESC K"), (52, "ESC d"), (53, "ESC e"),
        ):
            add(str(row), "打印缓冲内容并按指定量进退纸", group)
        for row, family, fn, effect in (
            (136, "K", 48, "打印控制模式"), (137, "K", 49, "打印浓度"),
            (138, "K", 50, "打印速度"), (139, "K", 97, "热敏头分段"),
            (165, "N", 48, "字符颜色"), (166, "N", 49, "背景颜色"),
            (167, "N", 50, "底纹"), (169, "P", 48, "页模式区域"),
            (171, "Q", 48, "绘线"), (172, "Q", 49, "绘制矩形"),
        ):
            add(str(row), effect, f"GS ( {family} <fn={fn}>")
        for row, fn in ((158, 112), (159, 113)):
            add(str(row), "图形写入打印缓冲", f"GS ( L <fn={fn}>", f"GS 8 L <fn={fn}>")
        # Selectors address format parameters and symbol storage, not size queries.
        for start, symbol, codes in (
            (178, "PDF417", "065 066 067 068 069 070 080"),
            (187, "QR", "165 167 169 180"), (193, "MaxiCode", "265 280"),
            (197, "GS1 DataBar", "367 371 380"), (202, "Composite", "467 471 472 480"),
            (208, "Aztec", "566 567 569 580"), (214, "DataMatrix", "666 667 680"),
        ):
            for row, fn in enumerate(codes.split(), start):
                add(str(row), symbol + " 符号设置或写入", f"GS ( k <fn={fn}>")
        for row, name in ((230, "GS H"), (243, "GS f"), (246, "GS h"), (251, "GS w")):
            add(str(row), "条码尺寸及人眼可读字符", name)
        add("248", "条码打印", "GS k", *(f"GS k <m={m}>" for m in (*range(7), *range(65, 80))))
        add("250", "光栅位图打印", "GS v 0")

    elif endpoint == "cpcl":
        # P1073699-001 Rev A, §§6.2–6.34, 7.2–7.7 and 7.10. The optional
        # 272,293 citations describe line termination / CCL key, not new reads.
        linear = (
            "128 128A 128B 128C 128E 39 39C 93 CODABAR CODABAR16 EAN13 EAN132 "
            "EAN135 EAN8 EAN82 EAN85 F39 F39C FIM I2OF5 I2OF5C I2OF5G INDUST2OF5 "
            "INDUST2OF5C MSI MSI10 MSI1010 MSI1110 NW7 NW7HEX PLESSEY PLUS2 PLUS5 "
            "POSTNET UCCEAN128 UCCEAN128E UPCA UPCA2 UPCA5 UPCE UPCE2 UPCE5"
        ).split()
        for name in ("BARCODE", "VBARCODE"):
            add("40–42", "§6.2.1 一维条码", *(f"{name} type {code}" for code in linear))
        for name in ("B", "VB", "BARCODE", "VBARCODE"):
            for span, suffixes in (
                ("40–42", ("", " <bytes>")), ("44–50", (" AZTEC", " AZTEC <bytes>")),
                ("51–56", (" DATAMATRIX", " DATAMATRIX <bytes>")),
                ("58–63", (" RSS", " RSS <bytes>")), ("69–72", (" MAXICODE",)),
                ("73–75", (" PDF-417",)), ("78–82", (" QR", " QR BYTES", " QR MANUAL")),
            ):
                add(span, "§6.2 横向或纵向条码绘制", *(name + tail for tail in suffixes))
        for span, group in (
            ("85", ("BARCODE-TEXT", "BT", "BT <scalable font>", "BARCODE-TEXT <scalable font>")),
            ("89", ("BOX", "VBOX")), ("92", ("CENTER",)), ("96–99", ("CONCAT", "VCONCAT")),
            ("94", ("COMPRESSED-GRAPHICS", "CG", "VCOMPRESSED-GRAPHICS", "VCG")),
            ("101", ("COUNT",)), ("104", ("EG", "EXPANDED-GRAPHICS", "VEG", "VEXPANDED-GRAPHICS")),
            ("107", ("FG", "FONT-GROUP")), ("110", ("IMAGE",)),
            ("114", ("IL", "INVERSE-LINE", "REVERSE-LINE", "RL")), ("117", ("LEFT",)),
            ("118", ("LINE", "L")), ("120", ("MOVE",)), ("127", ("PAGE-WIDTH", "PW")),
            ("130", ("PATTERN",)), ("134", ("PCX", "PCX90", "PCX180", "PCX270")),
            ("136", ("PCXMAG",)), ("140", ("RIGHT",)), ("142", ("R", "ROTATE")),
            ("148", ("SETBOLD",)), ("151", ("SETMAG",)), ("154", ("SETSP",)),
            ("156", ("TEMP-MOVE",)),
        ):
            add(span, "第 6 章标签图文及布局", *group)
        for name in ("ML", "MULTILINE"):
            add("124–126", "§6.19 多行文本",
                *(name + tail for tail in ("", " FG", " <TrueType>", " <fitted>", " <scaled>")))
        for span, names in (
            ("144", "SCALE-TEXT ST VSCALE-TEXT VST"), ("146", "SCALE-TO-FIT STF VSCALE-TO-FIT VSTF"),
        ):
            for name in names.split():
                add(span, "缩放文字", name, name + " <bytes>")
        for name in "T T180 T270 T90 TEXT TEXT180 TEXT270 TEXT90 VT VTEXT".split():
            for tail in ("", " FG", " <TrueType>"):
                add("158–159", "§6.34 文本绘制", name + tail, name + tail + " <bytes>")
        for span, names in (
            ("166", ("LMARGIN",)), ("168", ("LP-LF-EQUALS-CRLF",)), ("170", ("LP-ORIENT",)),
            ("173", ("RX", "RY", "RXY")), ("175", ("SETLF",)),
            ("176", ("SETLP", "SETLP <truetype>")),
            ("181", ("X (Line Print)", "Y (Line Print)", "XY (Line Print)")),
        ):
            add(span, "第 7 章行打印位置及字体", *names)

        # §3.4, only these exact U1 utility-session commands, not arbitrary U1.
        for span, names in (
            ("92", ("! U1 CENTER",)), ("107", ("! U1 FG", "! U1 FONT-GROUP")),
            ("110", ("! U1 IMAGE",)), ("154", ("! U1 SETSP",)),
        ):
            add(span, "工具会话中设置对齐、字体、绘图方式或字距", *names)
        add("289", "§11.29 标签坐标", "X", "Y", "XY")
        add("213", "§9.4 粗调打印浓度", "CONTRAST", "! U1 CONTRAST")
        add("234", "§9.23 设置打印速度", "SPEED", "! U1 SPEED")
        add("235", "§9.24 细调打印浓度", "TONE", "! U1 TONE")

        # Battery level is drawn on the label, including the P/DBG variants.
        # No low-battery alarm, alert recipient or status request is included.
        add("87", "§6.4 标签绘制电池图示", "BAT-INDICATOR", "BI", "! U1 BAT-INDICATOR", "! U1 BI")
        add("138", "§6.24 标签图像保留策略", "PERSIST", "! U1 PERSIST")
        for span, name, effect in (
            ("227", "POSTFEED", "打印后走纸距离"), ("228", "PREFEED", "打印前走纸距离"),
            ("229", "PRESENT-AT", "标签呈送距离与延时"), ("229", "PA", "标签呈送距离与延时"),
            ("232–233", "SETFF", "走纸长度与间隔"), ("233", "SET-TOF", "标记相对位置"),
            ("236", "TURN", "打印方向旋转"),
        ):
            add(span, effect, name, "! U1 " + name)
        add("262", "§11.10 本机显示文字", "DISPLAY T", "DISPLAY TEXT")
        add("281", "§11.22 设定本机时钟日期", "SET-DATE")
        add("282", "§11.23 设定本机时钟时间", "SET-TIME")

    elif endpoint == "tspl":
        # TSPL/TSPL2 3.0, printed page numbers (PDF page = page + 18).
        for span, names in (
            ("1", ("SIZE", "SIZE <width>")), ("3", ("GAP",)), ("9", ("BLINE",)),
            ("11", ("OFFSET",)), ("13–14", ("SPEED",)), ("16", ("DENSITY",)),
            ("17", ("DIRECTION", "DIRECTION <mirror>")), ("18", ("REFERENCE",)),
            ("20", ("SHIFT", "SHIFT <xy>")), ("22", ("COUNTRY",)),
            ("24", ("CODEPAGE",)), ("26", ("CLS",)), ("49", ("VERTICAL", "VERTICAL OFF")),
        ):
            add(span, "Setup and System Commands 标签参数、字符集及清空图像缓冲", *names)
        linear = (
            "11 25 25C 25I 25S 39 39C 39S 93 CODA CODE49 CPOST DPI DPL EAN14 ITF14 "
            "LOGMARS MSI MSIC PLANET PLESSEY POST TELEPEN TELEPENN 128 EAN128 128M EAN128M "
            "EAN13+2 EAN13+5 EAN13 EAN8+2 EAN8+5 EAN8 UPA+5 UPCA+2 UPCA+5 UPCA "
            "UPCE+2 UPCE+5 UPCE UPE+5"
        ).split()
        add("54–63", "一维条码绘制", "BARCODE", "BARCODE <bytes>", *("BARCODE " + t for t in linear))
        rss = "EAN13 EAN8 RSS14 RSS14S RSS14SO RSS14T RSSEXP RSSLIM UCC128CCA UCC128CCC UPCA UPCE"
        add("106–110", "RSS 码绘制", "RSS", *("RSS " + t for t in rss.split()))
        for span, names in (
            ("52", ("BAR",)), ("65", ("TLC39",)), ("67", ("BITMAP",)), ("70", ("BOX", "BOX RADIUS")),
            ("72", ("CIRCLE",)), ("73", ("ELLIPSE",)), ("74", ("CODABLOCK",)),
            ("76–78", ("DMATRIX", "DMATRIX <bytes>")), ("80", ("ERASE",)),
            ("81", ("MAXICODE", "MAXICODE <bytes>", "MAXICODE <postal>")),
            ("83–86", ("PDF417", "PDF417 <bytes>")), ("88–89", ("AZTEC", "AZTEC <bytes>")),
            ("90", ("MPDF417",)), ("92", ("PUTBMP", "PUTBMP BPP", "PUTBMP BPP CONTRAST")),
            ("94", ("PUTPCX",)), ("95", ("PUTPNG",)),
            ("96–98", ("QRCODE", "QRCODE <bytes>", "QRCODE <manual>", "QRCODE <manual quoted>")),
            ("103", ("RMQR",)), ("112", ("REVERSE",)), ("113", ("DIAGONAL",)),
            ("114–115", ("TEXT", "TEXT <bytes>", "TEXT <expression>")),
            ("118–120", ("BLOCK", "BLOCK <bytes>")),
        ):
            add(span, "Label Formatting Commands 写入图文及条码", *names)
        add("269", "设置打印计数器步长或赋值", "SET COUNTER", "@n=")
        add("404", "Alpha-2R/TDM 打印质量", "SET PRINTQUALITY")

        add("43–44", "打印机 LCD 面板图文设置",
            "DISPLAY IMAGE", "DISPLAY OFF", "DISPLAY CLS", "DISPLAY <align>", "DISPLAY <bar>",
            "DISPLAY <bmp>", "DISPLAY <colors>", "DISPLAY <frame>", "DISPLAY <rotate>",
            "DISPLAY <rounded>", "DISPLAY <text>", "DISPLAY <scale>", "DISPLAY <scale-xy>")
        add("279", "LED 本机显示功能开关", "SET LED1", "SET LED2", "SET LED3")
        add("300", "FEED 键走纸长度", "SET FEED_LEN")
        add("316–317", "夏令时设置", "SET DAYLIGHT_SAVE", "SET DAYLIGHT_SAVE <schedule>")
        add("318", "多规格标签定位模式", "SET REGISTRATION")
        add("324", "只写的本机 LED 开关", "LED1", "LED2", "LED3")
        # Local RTC assignments only, excluding explicit output via OUT / OUTR.
        for name, (number, text) in RTC_FIELDS.items():
            for field, location in ((name, number), ("@" + name, text)):
                add(str(location), "写入 RTC 日期或时间", field)
                add(str(location), "RTC 赋值给本地变量", field + " <read>")
        add("342", "星期值赋给本地数值变量", "WEEK")
        add("352", "星期值赋给本地字符串变量", "@DAY")

    elif endpoint == "zpl":
        # P1134473-11EN Rev A, ZPL Commands. No host, RFID or alert operations.
        for span, cmd in (
            ("64–65", "^B0"), ("66", "^B1"), ("68", "^B2"), ("70", "^B3"), ("74–75", "^B4"),
            ("78", "^B5"), ("79–80", "^B7"), ("83", "^B8"), ("85", "^B9"), ("87", "^BA"),
            ("90–91", "^BB"), ("94–95", "^BC"), ("106", "^BD"), ("109", "^BE"), ("111", "^BF"),
            ("114", "^BI"), ("116", "^BJ"), ("118", "^BK"), ("120", "^BL"), ("122", "^BM"),
            ("124–125", "^BO"), ("126–127", "^BP"), ("128", "^BQ"), ("135", "^BR"), ("137", "^BS"),
            ("140", "^BT"), ("142", "^BU"), ("144–146", "^BX"), ("148", "^BY"), ("150", "^BZ"),
        ):
            add(span, "条码类型与尺寸", cmd)
        for span, names in (
            ("60", ("^A",)), ("62–63", ("^A@",)), ("154", ("^CF",)), ("155–157", ("^CI", "^CI <remap>")),
            ("186", ("^FB",)), ("189", ("^FC",)), ("190", ("^FD", "^FD <hex>")),
            ("87–89", ("^FD <Code 93>",)), ("193", ("^FH",)), ("195", ("^FL",)), ("197", ("^FM",)),
            ("200", ("^FN",)), ("201", ("^FO", "^FO <align>")), ("202", ("^FP",)),
            ("205", ("^FT", "^FT <align>", "^FT <inline>")), ("207", ("^FV",)),
            ("208", ("^FW",)), ("209", ("^FX",)), ("210–211", ("^GB",)), ("212", ("^GC",)),
            ("213", ("^GD",)), ("214", ("^GE",)), ("215", ("^GF", "^GF <binary>", "^GF <compressed>")),
            ("217", ("^GS",)), ("293", ("^LH",)), ("294", ("^LL",)), ("296", ("^LS",)),
            ("297", ("^LT",)), ("312", ("^MU <dpi>",)), ("315", ("^PA",)), ("329", ("^PW",)),
            ("335", ("^SF",)), ("339", ("^SL",)), ("341", ("^SN",)), ("356", ("^TB",)),
            ("373", ("^XG",)),
        ):
            add(span, "ZPL Commands 字段、图形和版面格式", *names)
        add("152", "设置格式前缀", "^CC", "~CC")
        add("153", "设置参数分隔符", "^CD", "~CD")
        add("160–161", "设置存储设备别名", "^CM")
        add("163", "字符缓存容量设置", "^CO")
        add("166", "设置控制指令前缀", "^CT", "~CT")
        add("168", "分配字体标识", "^CW")
        add("191", "字段拼接字符", "^FE")
        add("301", "相对打印浓度", "^MD")
        add("304", "标签最大长度", "^ML")
        add("312", "字段计量单位", "^MU")
        add("343", "设置 RTC 辅助时钟偏移", "^SO")
        add("351", "设置 RTC 日期时间", "^ST")
        add("326–327", "Print Rate 打印、走纸及回退速度", "^PR")
        add("333", "打印浓度设定", "~SD", "~SD <decimal>")
    return result


def pages(text):
    result = set()
    for part in text.split(","):
        span = part.split("–")
        start, end = int(span[0]), int(span[-1])
        require(0 < start <= end and len(span) <= 2, "Invalid source " + text)
        result.update(range(start, end + 1))
    return result


def check_pair(case, direct, program):
    key = case["id"]
    for name, obs in (("direct", direct), ("program", program)):
        message = f"{name} {key}"
        require(obs.get("id") == key, "Missing or incorrect ID " + message)
        got = obs.get("actual")
        require(isinstance(got, dict), "Missing observation " + message)
        payload = got.get("bytes")
        expected = case["expected"]["bytes"]
        require(isinstance(payload, list) and all(type(b) is int and 0 <= b <= 255 for b in payload),
                "Malformed stimulus " + message)
        if case["protocol"] == "zpl" and case["command"] == "~DY <png>":
            from tool.conformance.second.zpl import verify_png
            require(all(verify_png(case["args"], bytes(data)) for data in (expected, payload)),
                    "Wrong PNG stimulus " + message)
        else:
            require(payload == expected, "Wrong stimulus " + message)
        require("error" not in got and "reply" in got and got["reply"] is None,
                "Expected an explicit null descriptor " + message)


def mutate(case, direct, program):
    """Remove either route, remove the field, set a tag, or substitute the stimulus."""
    rejected = 0
    for route in (0, 1):
        pair = [direct, program]
        fields = dict(pair[route]["actual"])
        fields.pop("reply")
        for change in (None, fields, dict(fields, reply="unexpected"), dict(fields, reply=None, bytes=None)):
            pair[route] = {} if change is None else {"id": case["id"], "actual": change}
            try:
                check_pair(case, *pair)
            except ValueError:
                rejected += 1
            else:
                raise ValueError("Mutation accepted " + case["id"])
    return rejected


def check_source(endpoint, op, case, span):
    key = case["id"]
    cited, anchor = pages(case["source"]), pages(span)
    other = CROSS_REFERENCES[endpoint] | COMPANION_PAGES.get((endpoint, span), set())
    require(bool(cited & anchor) and cited - anchor <= other, "Wrong manual section " + key)
    if endpoint != "tspl":
        return
    if op == "TEXT <expression>":
        require(case["args"][-1] in {'@HOUR+":"+@MINUTE', '@HOUR'}, "Unexpected expression " + key)
    # The RTC cases may only address a literal value or one BASIC destination.
    field = op.removesuffix(" <read>")
    if field.lstrip("@") not in RTC_FIELDS and field not in {"@DAY", "WEEK"}:
        return
    if op.endswith(" <read>") or field in {"@DAY", "WEEK"}:
        pattern = r"[A-Z][A-Z0-9]*" + (r"\$" if field.startswith("@") else "") + "=" + field
    else:
        literal = r'"[0-9]{2}"' if field.startswith("@") else r"[0-9]{2}"
        pattern = field + " = " + literal
    payload = bytes(case["expected"]["bytes"]).decode("ascii")
    require(re.fullmatch(pattern + r"\r\n", payload), "Nonlocal RTC operation " + key)


def review(endpoint, cases, direct, programs, *, baseline=True):
    mapping = rules(endpoint)
    selected = {}
    for key, case in cases.items():
        want, op = case["expected"], case["command"]
        if "bytes" not in want or "reply" in want or op not in mapping:
            continue
        span, effect = mapping[op]
        check_source(endpoint, op, case, span)
        selected[key] = (endpoint, op, case["source"], key, span, effect)
    if baseline:
        unused = set(mapping) - {r[1] for r in selected.values()}
        require(unused == EXTRA_ONLY.get(endpoint, set()), "Unused manual rules " + str(unused))
    require(cases.keys() == direct.keys() == programs.keys(), "Mismatched observations " + endpoint)
    rejected = 0
    for key in selected:
        triple = cases[key], direct[key], programs[key]
        check_pair(*triple)
        selected[key] += tuple(json.dumps(observation["actual"]["reply"]) for observation in triple[1:])
        rejected += mutate(*triple)
    require(rejected == 8 * len(selected), "Missing negative checks " + endpoint)
    return selected, rejected


def main(folder, rows=False):
    frozen = json.loads((HERE / "evidence-lock.json").read_text())
    manifest = json.loads((folder / "verified-samples.json").read_text())["entries"]
    guides = json.loads((HERE.parent / "manuals.json").read_text())["protocols"]
    require(set(ENDPOINTS) == set(manifest) == set(frozen), "Incomplete endpoint set")
    totals = Counter()
    reviewed = []
    output = sys.stderr if rows else sys.stdout
    for endpoint in ENDPOINTS:
        root, info = folder / endpoint, manifest[endpoint]
        require(info == json.loads((root / "passed.json").read_text()), "Stale marker " + endpoint)
        require(info["sha256"] == frozen[endpoint]["sha256"], "Unexpected inputs " + endpoint)
        cases = indexed(root, "cases", info["sha256"])
        require(len(cases) == frozen[endpoint]["cases"] == info["cases"], "Case count " + endpoint)
        direct = indexed(root, "actual", info["observationsSha256"])
        programs = indexed(root, "programs", info["programsSha256"])
        selected, rejected = review(endpoint, cases, direct, programs)
        _, baseline = verify(endpoint, cases, direct, programs)
        require(baseline["explicit"] + baseline["additional"] == info["replies"], endpoint)
        pending = baseline["unreviewedNull"] - len(selected)
        require((baseline["unreviewedNull"], len(selected)) == POPULATION[endpoint],
                "Review partition changed " + endpoint)
        counts = Counter(forms=len({item[1] for item in selected.values()}), untagged=baseline["unreviewedNull"],
                         verifiedNull=len(selected), remaining=pending, corruptRejected=rejected)
        print(endpoint, dict(counts), file=output)
        totals.update(counts)
        reviewed.extend(selected.values())
    require(totals["untagged"] == 26360, "Review denominator changed")
    require(len({item[3] for item in reviewed}) == totals["verifiedNull"], "Duplicate ID")
    print("Total", dict(totals), file=output)
    if rows:
        writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
        writer.writerow(["入口", "指令", "样本定位", "样本 ID", "审核章节", "依据", "手册", "链接",
                         "独立预期", "原生", "SDK 序列"])
        for row in reviewed:
            endpoint, _, _, _, span, _ = row[:6]
            guide = guides[endpoint]
            url = guide["url"]
            if endpoint != "escPos":
                physical = min(pages(span)) + (18 if endpoint == "tspl" else 0)
                url += f"#page={physical}"
            if endpoint == "escPos" and span == "51":
                url = url.rsplit("/", 1)[0] + "/esc_lc_5.html"
            writer.writerow([*row[:6], guide["revision"], url, "null", *row[6:]])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--rows", action="store_true", help="Write verified TSV to standard output")
    options = parser.parse_args()
    main(options.folder, rows=options.rows)
