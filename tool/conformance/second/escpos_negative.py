"""Extra TM counterexamples and accepted device-dependent settings."""

from collections import defaultdict
from .escpos import cases as prior_cases

# The first operand is replaced except where the payload field is specified.
# Rows with multiple function aliases have the same restriction on this field.
INVALID = {
    "指令选择值不在功能表内": {
        6: 255,
        8: 2,
        11: 255,
        21: 255,
        23: 254,
        25: 255,
        26: 34,
        27: 3,
        40: 255,
        41: 255,
        43: 4,
        45: 3,
        48: 3,
        56: 2,
        65: 255,
        67: 255,
        68: 255,
        70: 255,
        71: 255,
        75: 255,
        77: 255,
        78: 255,
        80: 255,
        81: 255,
        82: 255,
        83: 255,
        94: 0,
        98: 3,
        100: 49,
        101: 50,
        102: 51,
        103: 52,
        104: 53,
        105: 54,
        106: 55,
        120: 5,
        122: 255,
        123: 255,
        124: 255,
        127: 81,
        128: 99,
        131: 6,
        134: 3,
        136: 5,
        138: 18,
        139: 5,
        142: 51,
        165: 52,
        166: 52,
        167: 2,
        174: 2,
        175: 2,
        176: 2,
        199: 255,
        205: 255,
        214: 255,
        230: 4,
        231: 255,
        236: 255,
        239: 0,
        243: 255,
        245: 255,
    },
    "单字节参数不能表示 256": {
        24: 256,
        29: 256,
        35: 256,
        36: 256,
        37: 256,
        52: 256,
        58: 256,
        84: 256,
        90: 256,
        137: 256,
        233: 256,
        10: 256,
        22: 256,
        112: 256,
        114: 256,
        129: 256,
        161: 256,
        162: 256,
        163: 256,
        252: 256,
    },
    "双字节参数越界": {
        46: 65536,
        92: 65536,
        93: 65536,
        169: 65536,
        171: 65536,
        172: 65536,
        224: 65536,
        226: 65536,
        198: 65536,
        203: 65536,
    },
    "0 不能表示键码、字码或图形标识": {72: 0, 73: 0, 87: 0, 88: 0, 118: 0, 148: 0, 151: 0, 154: 0, 157: 0},
    "宽高倍数、位数、纸型或条码尺寸超出范围": {96: 9, 126: 255, 223: 6, 246: 0, 251: 0},
    "记录缺少配对字段或固定长度不符": {74: "40", 107: "01", 130: "010105", 133: "ABC"},
    "符号存储缺少符号数据": {184: "", 190: "", 194: "", 211: "", 216: ""},
    "制表位未严格递增": {34: "0804"},
}
SPECIAL = {
    "TEXT": (0, "A\nB", "纯文本别名不能携带换行控制指令"),
    "ESC &": (-1, "010102", "字形宽度及指定区间要求完整字模"),
    "FS q": (0, "0100010000", "图形记录必须具有完整的八点列"),
    "FS q <image>": (-1, "00", "单幅 NV 图片的字节数与宽高不符"),
    "GS *": (-1, "00", "下载位图必须具有完整的八点列"),
    "GS ( E <fn=3>": (1, "51", "开关只有置位、复位和不变"),
    "GS ( E <fn=3> <records>": (0, "0130", "截短的九字节开关记录"),
    "GS ( E <fn=5>": (1, "65536", "自定义值超出双字节"),
    "GS ( E <fn=5> <records>": (0, "0102", "截短的三字节自定义记录"),
    "GS ( E <fn=8>": (-1, "00", "完整字模长度不符"),
    "GS ( E <fn=9>": (-1, "00", "完整字模长度不符"),
    "GS ( E <fn=13> <legacy bytes>": (1, "0", "十六进制必须成对"),
}


def invalid(row, op):
    if op in SPECIAL:
        return SPECIAL[op]
    if row == 119:
        return 0, "999", "不支持的串口速度或参数"
    if row == 121:
        return 0, "A\nB", "参数中包含非法控制符"
    for rule, replacements in INVALID.items():
        if row in replacements:
            return 0, str(replacements[row]), rule
    raise ValueError(op)


def supplement():
    groups = defaultdict(list)
    for item in prior_cases():
        groups[item["form"]].append(item)
    fixed, probes = [], []
    for name, records in sorted(groups.items()):
        if any(r["expected"] is None for r in records):
            continue
        sample = max(records, key=lambda r: len(r["args"]))
        page = int(sample["page"])
        args = sample["args"][:]
        if not args:
            fixed.append([page, name, "固定指令", "无命令参数", "", ""])
            continue
        i, value, rule = invalid(page, name)
        args[i] = value
        probes.append(dict(form=name, args=args, page=page, rule=rule, expected=None))
    # The generic Epson description lists these values despite narrower
    # ranges in individual device tables. Preserve them in the union.
    additions = []
    for page, group, fn, options in [
        (136, "K", 48, [1, 2, 3, 4, 48, 49, 50, 51, 52]),
        (138, "K", 50, range(12, 18)),
        (139, "K", 97, [3, 51]),
        (165, "N", 48, [50, 51]),
        (166, "N", 49, [50, 51]),
        (167, "N", 50, [50, 51]),
    ]:
        for option in options:
            for prefix in [[]] if page != 167 else [[0], [1], [48], [49]]:
                body = [*prefix, option]
                additions.append(
                    dict(
                        form=f"GS ( {group} <fn={fn}>",
                        page=page,
                        args=list(map(str, body)),
                        rule="通用功能表中另列的机型相关选项",
                        expected=bytes([29, 40, ord(group), 1 + len(body), 0, fn, *body]),
                    )
                )
    return fixed, probes, additions


def cases():
    _, probes, additions = supplement()
    yield from probes
    yield from additions
