"""Audit direct request descriptors separately from asynchronous/status traffic.
Uses the frozen final native and SDK observations. No printer or network.
"""

from collections import Counter, defaultdict
import csv
from pathlib import Path
import json
import sys

from reply_absence import rules, check_source, check_pair, mutate, pages
from reply_proof import HERE, indexed, require, check_second
from tool import verify_stability


def catalogue():
    # Exact reviewed commands and anchors. Never infer a contract from an observed null.
    result = defaultdict(dict)

    def add(p, section, reason, *names):
        for name in names:
            require(name not in result[p], name)
            result[p][name] = (str(section), reason)

    def e(section, reason, *names):
        add("escPos", section, reason, *names)

    for ref, name in [(31, "ESC ="), (49, "ESC c 3"), (50, "ESC c 4")]:
        e(ref, "选择设备、纸尽信号或停止条件，接口电平和 ASB 独立", name)
    for ref, name in [(240, "GS a"), (247, "GS j")]:
        e(ref, "订阅配置，首次状态和后续事件另验", name)
    for ref, names in [
        (2, ["LF"]),
        (3, ["FF", "FF (in Page mode)"]),
        (4, ["FF (in Standard mode)"]),
        (5, ["CR"]),
        (13, ["CAN"]),
        (14, ["ESC FF"]),
        (30, ["ESC <"]),
        (33, ["ESC @"]),
        (54, ["ESC i"]),
        (55, ["ESC m"]),
        (58, ["TEXT"]),
        (94, ["FS p"]),
        (95, ["FS q", "FS q <image>"]),
        (98, ["GS ( A"]),
        (221, ["GS :"]),
        (236, ["GS V", "GS V <B>", "GS V <C>", "GS V <D>"]),
        (239, ["GS ^"]),
        (252, ["GS z 0"]),
    ]:
        e(ref, "打印、机械动作或本地缓冲区", *names)
    for ref, fn in [(174, 48), (175, 49), (176, 51)]:
        e(ref, "纸张和切纸控制", f"GS ( V <fn={fn}>")

    def z(section, effect, *names):
        add("zpl", section, effect, *names)

    z("346–347", "停止告警，非告警消息读取", "^SQ")
    z("352–353", "配置告警目的地，异步传送另验", "^SX")
    z("431–433", "RFID 存储锁操作，状态回读需其他命令", "^RL", "^RLB", "^RLM")
    z("434–437", "设置 RFID 位置与重试，错误信号单列", "^RS")
    z("441–444", "选择天线与功率", "^RW")
    z(424, "定义 EPC 数据结构", "^RB")
    z("426–430", "只构造写入或本地访问字段", "^RF <write>", "^RF <use password>", "^RF <write password>")
    for section, name in [
        (174, "^DF"),
        (249, "^IS"),
        ("259–262", "^JH"),
        ("266–267", "^JJ"),
        (277, "^JT"),
        (277, "^JT <range>"),
        (278, "^JU"),
        (285, "^KN"),
        (287, "^KP"),
        (287, "^KP <level>"),
        ("288–289", "^KV"),
        ("298–299", "^MA"),
        (302, "^MF"),
        (303, "^MI"),
        (305, "^MM"),
        (307, "^MN <mark>"),
        (316, "^PF"),
        (321, "^PN"),
        (324, "^PQ"),
        (332, "^SC"),
        (338, "^SI"),
        (344, "^SP"),
        (348, "^SR"),
        (349, "^SS"),
        (355, "~TA"),
        (357, "^TO"),
        (376, "^ZZ"),
    ]:
        z(section, "本地设置、介质或标签作业参数", name)
    for section, name in [
        (378, "^KC"),
        (379, "^NB"),
        (380, "^NC"),
        ("382–383", "^ND"),
        (384, "^NI"),
        (385, "^NN"),
        (386, "^NP"),
        (388, "^NS"),
        (390, "^NT"),
        (392, "^NW"),
        (393, "^WA"),
        (394, "^WE"),
        ("394–395", "^WE 40"),
        ("394–395", "^WE 128"),
        (396, "^WL"),
        (396, "^WL ON"),
        (399, "^WP"),
        (400, "^WR"),
        ("402–403", "^WS"),
    ]:
        z(section, "网络配置，非主机查询", name)
    z("405–411", "无线配置，非主机查询", "^WX", *(f"^WX {i:02}" for i in range(2, 16)))

    def t(section, effect, *names):
        add("tspl", section, effect, *names)

    t("407–408", "设置外部引脚输出时序，非主机查询", "SET GPO")
    t("409–410", "定义外部输入触发器，触发后的程序单列", "SET GPI")
    t(295, "配置串行端口", "SET COM1")
    t(313, "作业通知配置，实际事件另验", "SET RESPONSE", "SET RESPONSE <job>")
    for i in range(7):
        t(276, "本地按键绑定，用户回调另验", *(f"SET KEY{i}" + s for s in ("", " INPUT", " PRINT")))
    for section, name in [
        (27, "FEED"),
        (28, "BACKFEED"),
        (28, "BACKUP"),
        (29, "FORMFEED"),
        (30, "HOME"),
        (33, "SOUND"),
        (34, "CUT"),
        (35, "LIMITFEED"),
        (35, "LIMITFEED <paper>"),
        (36, "SELFTEST"),
        (36, "SELFTEST <page>"),
        (41, "DELAY"),
        (245, "BEEP"),
        (271, "SET CUTTER"),
        (271, "SET CUTTER <pieces>"),
        (273, "SET PARTIAL_CUTTER"),
        (273, "SET PARTIAL_CUTTER <pieces>"),
        (275, "SET BACK"),
        (281, "SET PEEL"),
        (282, "SET REWIND"),
        (284, "SET STRIPER"),
        (284, "SET TEAR"),
        (286, "SET GAP"),
        (286, "SET GAP <power>"),
        ("288–289", "SET BLINE"),
        (290, "SET HEAD"),
        (291, "SET RIBBON"),
        (293, "SET ENCODER"),
        (294, "SET RIBBONEND"),
        (297, "SET PRINTKEY"),
        (297, "SET PRINTKEY <copies>"),
        (299, "SET REPRINT"),
        (321, "SET MENULOCK"),
        (321, "SET MENULOCK <password>"),
        (328, "SET SENSOR_REF"),
        (329, "SET RIBBON_SAVER"),
        (333, "SET COVER"),
    ]:
        t(section, "本地参数、纸路和面板动作", name)
    for section, name in [
        (359, "BT NAME"),
        (360, "BT PINCODE"),
        (361, "BT PAIRMODE"),
        (361, "BT PAIRMODE <unquoted>"),
        (362, "BT MODE"),
        (362, "BT MODE <wlan>"),
        (363, "WLAN MODULE SAVECFG"),
        (364, "WLAN SSID"),
        (365, "WLAN WPA"),
        (365, "WLAN WPA OFF"),
        (366, "WLAN WEP"),
        (366, "WLAN WEP OFF"),
        (367, "WLAN DHCP"),
        (368, "WLAN IP"),
        (369, "WLAN PORT"),
        (370, "NET DHCP"),
        (371, "NET IP"),
        (372, "NET PORT"),
        (373, "NET NAME"),
        (374, "NET DNS"),
        (375, "NET SNMP"),
    ]:
        t(section, "通信配置，非读取接口", name)
    for section, name in [
        (376, "RFID ON/OFF"),
        (377, "RFID ERROR"),
        (378, "RFID RETRY"),
        (379, "RFID RETRYERROR ON/OFF"),
        (380, "RFID POSITION"),
        (381, "RFID POWER"),
        (382, "RFID COUNTRESET"),
        ("389–390", "RFID RFLOCK"),
        ("389–391", "RFID RFLOCK PERMABLOCK"),
        (390, "RFID RFLOCK PERMACHIP"),
    ]:
        t(section, "标签操作或默认配置，设备错误处理另验", name)
    for section, name in [
        (25, "LINE PRINT TEXT"),
        (179, "SETLP-BUFFER"),
        (180, "SETLP-TIMEOUT"),
        (214, "FEED"),
        (230, "REVERSE"),
        (231, "REVERSE (Utilities Command)"),
        (256, "BAUD"),
        (275, "ON-FEED"),
        (286, "TIMEOUT"),
        (287, "WAIT"),
    ]:
        add("cpcl", section, "本地纸路、格式及通信设置", name)
    for section, name in [
        (205, "CHAR-SET"),
        (205, "COUNTRY"),
        (210, "AUTO-PACE"),
        (212, "BAR-SENSE <threshold>"),
        (216, "GAP-SENSE <threshold>"),
        (219, "MULTI"),
        (257, "BEEP"),
        (275, "ON-FEED"),
    ]:
        for prefix in ("! U1 ", ""):
            if name == "ON-FEED" and not prefix:
                continue
            add("cpcl", section, "工具会话或标签本地设置", prefix + name)
    for stem in ("OLB", "ON-LOW-BATTERY"):
        add(
            "cpcl",
            "276–277",
            "电池事件的显示和蜂鸣配置",
            stem,
            "! U1 " + stem,
            stem + " ALARM",
            stem + " ALERT",
            stem + " <alert alarm>",
        )
    for stem in ("PAPER-JAM", "PJ", "ON-INDEX-MARK-ERROR"):
        for prefix in ("! U1 ", ""):
            add(
                "cpcl",
                "225–226",
                "纸张异常显示配置",
                *(prefix + stem + s for s in ("", " <sensor>", " <alert>", " <sensor alert>")),
            )
    # Local variables and labels consume data inside BASIC. User programs may
    # separately issue OUT/OUTR. Do not classify arbitrary program execution.
    for section, names in [
        (159, "ABS( )"),
        (160, "ASC( )"),
        (161, "CHR$( )"),
        (162, "XOR$( )"),
        (165, "EOF( )"),
        (175, "LOF( )"),
        (177, "LOC( )"),
        (179, "FREAD$( )"),
        (219, "GETKEY( )"),
        (221, "INT( )"),
        (223, "LEFT$( )"),
        (224, "LEN( )"),
        (225, "MID$( )"),
        (226, "RIGHT$( )"),
        (227, "STR$( )"),
        (229, "STRCOMP( )"),
        (231, "INSTR( )"),
        (233, "TRIM$( )"),
        (235, "LTRIM$( )"),
        (237, "RTRIM$( )"),
        (239, "TEXTPIXEL( )"),
        (241, "BARCODEPIXEL( )"),
        (243, "VAL( )"),
        (246, "NOW$( )"),
        (247, "NOW"),
        (248, "FORMAT$( )"),
        (254, "DATEADD()"),
        (257, "FSEARCH()"),
        (259, "TOUCHPRESS()"),
        ("261–263", "MULTIKEY()"),
        (264, "RECORDSET$ ( )"),
        (268, "REPLACE$()"),
        (301, "GETSENSOR()"),
        (305, "GETSETTING$()"),
        (334, "@LABEL|@LABEL <quoted>|LABEL <read string>|LABEL <read>"),
        (356, "_MODEL$"),
        (357, "_SERIAL$"),
        (358, "_VERSION$"),
        (407, "GPM"),
        (187, "FOR|NEXT|EXITFOR"),
        (189, "WHILE|WEND"),
        ("191–192", "DO|LOOP|EXITDO|DO WHILE|DO UNTIL|LOOP WHILE|LOOP UNTIL"),
        ("195–196", "IF|ELSEIF|ELSE|ENDIF"),
        (412, "END IF"),
        (199, ":LABEL|GOSUB|RETURN"),
        (201, "GOTO"),
        (214, "REM"),
    ]:
        t(section, "BASIC 局部计算、变量或控制流，返回值留在解释器", *names.split("|"))
    for section, names in [
        (146, "!B"),
        (147, "!J"),
        (148, "!N"),
        (31, "PRINT|PRINT <groups>"),
        (39, "EOJ"),
        (154, "KILL|KILL E|KILL F"),
        (156, "MOVE"),
        (167, "OPEN|OPEN <expression>"),
        (169, "CLOSE"),
        (170, "WRITE"),
        (171, "READ"),
        (173, "SEEK"),
        (181, "PUT"),
        (183, "GET"),
        (185, "COPY"),
        (310, "SET USBHOST"),
        (311, "SET AUTORUN"),
        (320, "SET APPLICATOR"),
        (322, "PEEL"),
        (330, "SET SBPLIMCMD"),
        (331, "SET DPLIMCMD"),
        (332, "SET ZPLIMCMD"),
        (400, "NFC TIMEOUT"),
        (402, "NFC WRITE"),
        (403, "NFC MODE"),
        (405, "SET STANDBYTIME|SET STANDBYTIME OFF"),
        (406, "SET SLEEPTIME|SET SLEEPTIME OFF"),
        ("383–388", "RFID WRITE <UHF>|RFID WRITE <UHF variable>"),
        ("396–397", "RFID WRITE <HF>|RFID WRITE <HF variable>"),
    ]:
        t(section, "本地文件、作业参数或标签写入，作业通知另验", *names.split("|"))
    for section, names in [
        (22, ["! U1"]),
        (38, ["!"]),
        ("185–186", ["<ESC>g"]),
        (283, ["SET-VERSION"]),
        ("312–315", ["! CISDF", "! CISDFCRC16", "! CISDFRCRC16"]),
        (318, ["DEL", "DELETE"]),
        ("278–280", ["! U1 SET", "! U1 SET <bytes>", "SET", "SET <bytes>"]),
    ]:
        add("cpcl", section, "启动会话、绘图或本地文件设置，校验查询独立", *names)
    for stem in ("OOP", "ON-OUT-OF-PAPER"):
        for prefix in ("", "! U1 "):
            add(
                "cpcl",
                "221–222",
                "缺纸动作，执行外部文件的变体另审",
                prefix + stem,
                prefix + stem + " PURGE-LP",
            )
    z("426–429", "标签数据放入字段，独立 ^RF 未请求 ^HV 回送", "^RF")
    z(439, "在 EPC 中使用芯片序列号", "^RU")
    z("652–653", "单向文件下载", "! CISDFCRC16")
    for section, name in [(162, "^CN"), (165, "^CP"), (167, "^CV"), (318, "~PL"), (374, "^XS")]:
        z(section, "机械动作或格式开关", name)
    for section, name in [
        ("170–171", "~DB"),
        (172, "~DE"),
        ("175–176", "~DG"),
        (178, "~DS"),
        (179, "~DT"),
        (180, "~DU"),
        ("181–183", "~DY"),
        ("181–183", "~DY <ar>"),
        ("181–183", "~DY <binary font>"),
        ("181–183", "~DY <raster>"),
    ]:
        z(section, "资源下载，未发起回读", name)
    for ref, name in [(8, "DLE DC4 <fn=1>"), (56, "ESC p"), (92, "FS g 1"), (244, "GS g 0")]:
        e(ref, "脉冲、存储或计数器设置", name)
    for ref, fn in [
        (147, 65),
        (148, 66),
        (149, 67),
        (150, 68),
        (151, 69),
        (153, 81),
        (154, 82),
        (155, 83),
        (156, 84),
        (157, 85),
    ]:
        for prefix in ["(", "8"] if fn in (67, 68, 83, 84) else ["("]:
            e(ref, "图形定义、清除或打印", f"GS {prefix} L <fn={fn}>")
    # Epson ESC/POS function tables distinguish setting and transmit functions.
    for prefix, reason, functions in [
        ("ESC ( A", "蜂鸣器控制", [(21, 48), (22, 97), (23, 98), (24, 99)]),
        ("FS ( E", "设置或取消页眉页脚图标", [(70, 60), (72, 62), (73, 63), (74, 64), (75, 65)]),
        ("FS ( L", "定位、进纸或边距设置", [(77, 33), (80, 65), (81, 66), (82, 67), (83, 80)]),
        ("GS ( C", "写入或删除记录，分块读取和握手另验", [(100, 0), (101, 1), (106, 6)]),
        (
            "GS ( E",
            "结束设置、写入或清除配置",
            [
                (110, 2),
                (111, 3),
                (113, 5),
                (115, 7),
                (116, 8),
                (117, 9),
                (118, 10),
                (119, 11),
                (121, 13),
                (123, 15),
                (125, 48),
                (126, 49),
                (130, 99),
            ],
        ),
        ("GS ( M", "保存、载入或选择设置", [(161, 1), (161, 49), (162, 2), (162, 50), (163, 3), (163, 51)]),
        ("GS D", "定义 BMP 图形", [(228, 67), (229, 83)]),
    ]:
        for section, fn in functions:
            e(section, reason, f"{prefix} <fn={fn}>")
    e(22, "定时蜂鸣", "ESC ( A <fn=97> <timed>")
    e(25, "批量设置", "ESC ( Y")
    e(84, "扩展 ASB 订阅，首次状态和后续事件另验", "FS ( e")
    e(134, "配置离线自动传输，事件及确认另验", "GS ( H <fn=49>")
    for section, fn, variants in [
        (111, 3, ["records"]),
        (113, 5, ["records"]),
        (119, 11, ["item=2", "item=3", "item=4"]),
        (121, 13, ["item=65", "item=70 legacy", "item=70", "item=73", "legacy bytes"]),
    ]:
        e(section, "设置记录或通信选项", *(f"GS ( E <fn={fn}> <{v}>" for v in variants))
    z(200, "字段编号与面板提示，未请求主机校验", "^FN <prompt>")
    z(381, "选择网络目标", "~NC")
    z("181–183", "下载 PNG，按图像内容、头和 CRC 核对", "~DY <png>")
    for ref, names in [
        (6, ["GAPDETECT", "GAPDETECT <size>"]),
        (7, ["BLINEDETECT", "BLINEDETECT <size>"]),
        (8, ["AUTODETECT", "AUTODETECT <size>"]),
        (45, ["INITIALPRINTER"]),
        (392, ["RFIDDETECT"]),
    ]:
        t(ref, "本地校准或初始化", *names)
    t("46–47", "机内菜单及选中变量", "MENU", "MENU <items>")
    t(
        50,
        "导出至外部存储设备",
        "EXPORT CONFIG",
        "EXPORT CONFIG <device>",
        "EXPORT FIRMWARE",
        "EXPORT FIRMWARE <device>",
    )
    t(
        "149–150",
        "下载到设备存储区",
        "DOWNLOAD",
        "DOWNLOAD E",
        "DOWNLOAD F",
        "DOWNLOAD DATA",
        "DOWNLOAD DATA E",
        "DOWNLOAD DATA F",
    )
    t(152, "程序定义结束", "EOP")
    t(163, "BASIC 程序结束", "END")
    t(201, "示例中的本地变量赋值", "<assignment>")
    t(
        "201,263–264,326",
        "按键读入 BASIC 变量，赋值语法见 201，按键另见 263–264、326",
        *[f"KEY{i}" for i in range(1, 7)],
    )
    for ref, name in [(203, "INP$( )"), (204, "INP( )"), (206, "LOB( )")]:
        t(ref, "BASIC 在设备端读端口或缓冲区到变量", name)
    t(210, "设置 INPUT 起始字符", "PREINPUT", "PREINPUT <character>")
    t(211, "设置 INPUT 结束字符", "POSTINPUT", "POSTINPUT <character>")
    t(212, "设置 INPUT 过滤开关", "SET FILTER ON/OFF")
    add("cpcl", "22,258", "配置本地输入文件捕获", "CAPTURE")
    add("cpcl", 23, "开始存储格式定义", "! DEFINE-FORMAT", "! DF")
    add(
        "cpcl",
        "232–233,284–285",
        "只设置本批波特率或走纸选项",
        "! U1 SETVAR",
        "SETVAR",
        "SETVAR <session>",
        "setvar",
        "setvar <session>",
    )
    add(
        "cpcl",
        "284–285",
        "只覆盖本批 device.reset，断连另验",
        "! U1 DO",
        "DO",
        "DO <session>",
        "do",
        "do <session>",
    )
    add(
        "cpcl",
        "221–222",
        "注册缺纸动作，触发时的程序输出另验",
        "! U1 ON-OUT-OF-PAPER RUN",
        "! U1 OOP RUN",
        "ON-OUT-OF-PAPER RUN",
        "OOP RUN",
    )
    t("201,409,412", "GPI 信号读入 BASIC 变量，组合语法另验", *[f"GPI{i}" for i in range(1, 5)])
    t(145, "OUT 输出至 KP-200 的提示消息，未声明主机读取，键盘交互另验", "~#")
    t(208, "机内 INPUT 从端口收取数据，提示与交互另验", "INPUT")
    z(320, "本地模式切换，面板提示另验，仅离线构造", "~PM")
    e(7, "恢复联机或从可恢复错误重启打印", "DLE ENQ")
    e(107, "实时命令处理开关", "GS ( D")
    e(128, "设置指定介质的配置值", "GS ( E <fn=51>")
    e(99, "终止分块传输", "CAN <response>")
    e(10, "仅验证 a=1 启动音型，停止音型的应答另验", "DLE DC4 <fn=3> <pattern>")
    return result


# The wire command alone cannot select a reply length or format.
CONTEXT = {
    ("escPos", "ACK"): ("99", "依赖上一块是否为末块"),
    ("cpcl", "! UF"): ("23", "依赖引用的格式文件"),
    ("cpcl", "! USE-FORMAT"): ("23", "依赖引用的格式文件"),
    ("cpcl", "! UF <fields>"): ("309–310", "依赖格式文件和字段替换"),
    ("cpcl", "! USE-FORMAT <fields>"): ("309–310", "依赖格式文件和字段替换"),
    ("cpcl", "DELAYED-ACTIONS"): ("261", "依赖延迟执行的文件内容"),
    ("tspl", "RUN"): ("157", "依赖 BASIC 文件内容"),
}


def audit(root):
    verify_stability.verify_sources(root / "replay/sources.json")
    prior = {p: rules(p) for p in ("escPos", "cpcl", "tspl", "zpl")}
    table = catalogue()
    with (HERE / "replay.tsv").open() as stream:
        signatures = {r[0]: r[4:] for r in list(csv.reader(stream, delimiter="\t"))[1:]}
    totals = Counter()
    ids = set()
    contexts = []
    ledger = [["组", "协议", "命令", "页或行", "ID", "类别", "依据"]]
    for group in [*signatures, "tspl-replay"]:
        folder = root / group if group == "tspl-replay" else root / "replay" / group
        meta = json.loads((folder / "passed.json").read_text())
        sha = [meta[k] for k in ("sha256", "observationsSha256", "programsSha256")]
        if group in signatures:
            require(sha == signatures[group], group)
        else:
            require(sha[0] == "f91a0109cd2a6e30c5eb1660a6481c972e81dca2fa2d9f3deb7a35342053799d", group)
        cases, a, b = [indexed(folder, n, h) for n, h in zip(("cases", "actual", "programs"), sha)]
        require(cases.keys() == a.keys() == b.keys() and not ids.intersection(cases), group)
        ids.update(cases)
        for route in (a, b):
            require(not check_second.verify(list(cases.values()), route.values()), group)
        for k, r in cases.items():
            p = r["protocol"]
            op = r["command"]
            ex = r["expected"]
            if "error" in ex:
                totals["rejected"] += 1
                continue
            if "reply" in ex:
                totals["explicit"] += 1
                continue
            if op in prior[p]:
                span, reason = prior[p][op]
                if p == "tspl" and op == "BITMAP" and group == "tspl-replay":
                    span = "67–69"  # Two pages of raster and sample data follow the grammar.
                check_source(p, op, r, span)
                category = "prior"
            elif op in table[p]:
                span, reason = table[p][op]
                require(pages(r["source"]) & pages(span), k)
                if op == "DLE DC4 <fn=3> <pattern>":
                    require(ex["bytes"][:4] == [16, 20, 3, 1], k)
                category = "reviewed"
            elif (p, op) in CONTEXT:
                span, reason = CONTEXT[p, op]
                require(pages(r["source"]) & pages(span), k)
                contexts.append(dict(id=k, command=op, wire=ex["bytes"]))
                category = "context"
            else:
                category = "open"
                reason = "未独立确认"
            if category != "open":
                check_pair(r, a[k], b[k])
                if category in ("reviewed", "context"):
                    totals["mutations"] += mutate(r, a[k], b[k])
            totals[category] += 1
            if category != "prior":
                ledger.append([group, p, op, r["source"], k, category, reason])
        print(group, totals, flush=True)
    require(len(ids) == 63849 and totals["rejected"] == 10766, "Changed inputs")
    require(totals["mutations"] == 8 * (totals["reviewed"] + totals["context"]), "Mutation checks")
    verify_stability.verify_sources(root / "replay/sources.json")
    require(totals["context"] == 25 and not totals["open"], "Review context changes")
    (root / "context-inputs.json").write_text(json.dumps(contexts))
    with (HERE / "direct-reply.tsv").open("w", newline="") as f:
        csv.writer(f, delimiter="\t", lineterminator="\n").writerows(ledger)


if __name__ == "__main__":
    audit(Path(sys.argv[1]).resolve())
