"""Additional command response expectations, derived from the printed guides."""

import json
from pathlib import Path

EPSON = "https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/"
GUIDES = json.loads(
    (Path(__file__).resolve().parents[3] / "docs/reviews/protocol-conformance/manuals.json").read_text()
)["protocols"]
ENDPOINTS = ("escPos", "cpcl", "tspl", "zpl", "cpcl.sgd", "zpl.sgd")

# Epson command index row, detailed topic, response family, field interpretation.
# {0} and {1} reference the corresponding independently specified input fields.
EPSON_RULES = {
    "DLE EOT <n=7>": (6, "dle_eot", "escPosRealtimeStatus", "墨水 A/B 实时状态"),
    "DLE EOT <n=8>": (6, "dle_eot", "escPosRealtimeStatus", "剥离器实时状态"),
    "DLE EOT <n=18>": (6, "dle_eot", "escPosRealtimeStatus", "接口或显示器实时状态"),
    "DLE DC4 <fn=2>": (9, "dle_dc4_fn2", "escPosShutdown", "关机处理通知"),
    "DLE DC4 (fn=3)": (10, "dle_dc4_fn3", "escPosBuzzerStop", "蜂鸣停止响应"),
    "DLE DC4 <fn=8>": (12, "dle_dc4_fn8", "escPosClear", "缓冲区清空完成响应"),
    "ESC u": (59, "esc_lu", "escPosStatus", "外设状态单字节，历史指令"),
    "ESC v": (60, "esc_lv", "escPosPaper", "纸传感器单字节，历史指令"),
    "FS ( E <fn=61>": (71, "fs_lparen_ce_fn61", "selected/logo/{0}", "按 c 选择顶部、底部或扩展设置"),
    "FS ( L <fn=34>": (78, "fs_lparen_cl_fn34", "selected/label/{0}", "按 n 选择布局设置值或有效值"),
    "FS ( L <fn=48>": (79, "fs_lparen_cl_fn48", "escPosLabelPosition", "标签或黑标纸定位信息"),
    "FS g 2": (93, "fs_lg_2", "selected/byteCount/{1}", "读回长度取字节数，不取起始地址"),
    "NAK": (99, "gs_lparen_cc", "escPosRetry", "握手中重发上一块"),
    "GS ( C <fn=2>": (102, "gs_lparen_cc_fn2", "handshake/nvRecord", "读取记录，需要握手"),
    "GS ( C <fn=3>": (103, "gs_lparen_cc_fn3", "escPosNvUsed", "用户区已用容量，无握手"),
    "GS ( C <fn=4>": (104, "gs_lparen_cc_fn4", "escPosNvAvailable", "用户区剩余容量，无握手"),
    "GS ( C <fn=5>": (105, "gs_lparen_cc_fn5", "handshake/nvKeys", "记录键列表，需要握手"),
    "GS ( E <fn=1>": (109, "gs_lparen_ce_fn01", "escPosSettingsMode", "进入用户设置模式的通知"),
    "GS ( E <fn=4>": (112, "gs_lparen_ce_fn04", "escPosMemorySwitch", "存储开关的各位设置"),
    "GS ( E <fn=6>": (114, "gs_lparen_ce_fn06", "selected/customized/{0}", "按 a 返回自定义设置"),
    "GS ( E <fn=12>": (120, "gs_lparen_ce_fn12", "selected/serial/{0}", "按 a 返回串口设置"),
    "GS ( E <fn=14>": (122, "gs_lparen_ce_fn14", "selected/bluetooth/{0}", "按 a 返回蓝牙设置"),
    "GS ( E <fn=16>": (124, "gs_lparen_ce_fn16", "selected/usb/{0}", "按 a 返回 USB 设置"),
    "GS ( E <fn=50>": (127, "gs_lparen_ce_fn50", "selected/receipt/{0}", "按 n 返回收据纸布局"),
    "GS ( E <fn=52>": (129, "gs_lparen_ce_fn52", "handshake/mediaSettings", "介质设置，逐块应答"),
    "GS ( E <fn=100>": (131, "gs_lparen_ce_fn100", "selected/pattern/{0}", "按 n 选择蜂鸣模式"),
    "GS ( H <fn=48>": (133, "gs_lparen_ch_fn48", "process/{0}", "处理标识按输入原文返回"),
    "GS ( L <fn=80>": (
        152,
        "gs_lparen_cl_fn80",
        "handshake/downloadGraphicsKeys",
        "下载图形键列表，需要握手",
    ),
    "GS I": (231, "gs_ci", "escPosStatus", "n 为 1 时返回单字节机型标识"),
    "GS r": (249, "gs_lr", "escPosStatus", "纸传感器、钱箱或墨水状态单字节"),
}
# These commands yield output, but no universal fixed-size frame. responseWindow
# is the software convention for collecting variable data, not a promised port.
WINDOW_RULES = {
    ("cpcl", "DUMP-IMAGE"): (265, "标签会话按指定起始行输出位或字节"),
    ("cpcl", "DUMP-IMAGE <first row>"): (265, "从首行输出位或字节"),
    ("cpcl", "TYPE"): (325, "工具会话返回文件内容，某些扩展名无输出"),
    ("tspl", "OUT"): (215, "默认原端口，也可指定 COM、USB 或 NET"),
    ("tspl", "OUTR"): (217, "仅 RS-232 输出"),
    ("tspl", "LABELRATIO"): (267, "返回标签打印比率"),
    ("tspl", "RFID READ <UHF>"): (383, "第 383–384 页读取数据和可选提示"),
    ("tspl", "RFID READ <HF>"): (396, "第 396–397 页读取数据和提示，需先定位"),
}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def supplement(endpoint, case):
    op = case["command"]
    args = case["args"]
    if endpoint == "escPos" and op in EPSON_RULES:
        page, topic, tag, rule = EPSON_RULES[op]
        url = EPSON + topic + ".html"
        if op == "GS ( E <fn=14>":
            require(args[0] in {"48", "49", "65", "70", "73"}, case["id"])
            if args[0] == "65":
                tag, rule = "handshake/bluetoothName", "蓝牙名称字段 65 需握手"
        if op == "GS I":
            require(args == ["1"], case["id"])
        tag = tag.format(*args)
    elif (endpoint, op) in WINDOW_RULES:
        page, rule = WINDOW_RULES[endpoint, op]
        physical = page + (18 if endpoint == "tspl" else 0)
        url = GUIDES[endpoint]["url"] + f"#page={physical}"
        tag = "responseWindow"
    else:
        return None
    require(case["source"].split(",")[0].split("–")[0] == str(page), case["id"])
    return tag, rule, url
