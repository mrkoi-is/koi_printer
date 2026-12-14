"""P1134473-11EN Rev A, additional ZPL witnesses. Only synthetic data."""

from .zpl import _case, _fields, _zb64

import binascii
import struct
import zlib


def png():
    """9 by 2 grayscale, different row padding from the 2 by 1 reference."""

    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", binascii.crc32(name + data))

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", 9, 2, 1, 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes.fromhex("00aa80005500")))
        + chunk(b"IEND", b"")
    )


def cases():
    yield _case("87–89,193", "^FD <Code 93>", ["31302D2E"], "^FH_^FD10-.", "基本集中的连字符和小数点")
    yield _case("190,193", "^FD <hex>", ["0D0A5F7E"], "^FH_^FD_0D_0A_5F_7E", "回车换行、转义符和控制前缀")
    yield _case(197, "^FM", ["0,32000,32000,0"], "^FM0,32000,32000,0", "两组相反的坐标端点")
    title = "B" * 255
    yield _case(200, "^FN <prompt>", ["9999", title], '^FN9999"' + title + '"', "字段编号与提示长度上端点")
    yield _fields(202, "^FP", ["V", "9999"], "垂直方向，最大额外间距")
    yield _case(209, "^FX", ["a b c"], "^FXa b c^FS", "注释内多个空格，显式终止字段")
    yield _case(
        215, "^GF <binary>", ["1", "0D0A2C"], b"^GFB,3,3,1,\r\n,", "最小行宽，三行包含分隔符与回车换行"
    )
    yield _case(
        215, "^GF <compressed>", ["1", "6", "5E2C7E"], b"^GFC,3,6,1,^,~", "不透明载荷含前缀与分隔符，检查封装"
    )
    yield _case(
        "193,239",
        "^HV <binary>",
        ["9999", "1", "02", "03", "L"],
        "^FH_^HV9999,1,_02,_03,L",
        "最大字段号，单字节读取，按标签逐张返回",
        reply="verification/[2]/[3]/1/true",
    )
    yield _fields(
        "259–262", "^JH", "D,100,Y,0,N,D,1,Y,500000,N".split(","), "关闭预警，最低标签卷数量和维护开关"
    )
    yield _fields("266–267", "^JJ", "0,4,p,e,d,e".split(","), "关闭校验，结束信号低电平脉冲，启用碳带提示")
    yield _case(277, "^JT <range>", ["9999", "Y", "0", "9999"], "^JT9999,Y,0,9999", "完整手动范围")
    yield _fields(285, "^KN", ["Q" * 16, "B" * 35], "名称与地点的保留长度")
    yield _fields(293, "^LH", ["32000", "0"], "上界与原点")
    yield _fields(390, "^NT", ["198.51.100.8", "example.org"], "保留测试地址，二级域名")
    yield _fields(329, "^PW", ["812"], "203 dpi 四英寸介质")
    yield _case(
        "427,430", "^RF <use password>", ["00000001"], "^RFS,H,P^FD00000001^FS", "保留合成数据的前导零"
    )
    yield _case("431–432", "^RLB", ["0", "1"], "^RLB,0,1", "首段一个区段")
    yield _fields(335, "^SF", ["D", "1"], "单数字掩码")
    yield _case(341, "^SN", ["123456789012", "1", "N"], "^FH_^SN123456789012,1,N", "十二位上界，递增且不补零")
    yield _fields(349, "^SS", "000,000,100,0001,000,255,100,000,255".split(","), "上下界及三位四位补零")
    yield _fields(357, "^TO", ["E:A.GRF", "R:B.GRF"], "从非易失存储到 RAM")
    yield _case(
        396,
        "^WL ON",
        ["A" * 32, "B" * 32],
        "^WLON," + "A" * 32 + "," + "B" * 32,
        "两个字段均为 32 字符，离线占位",
    )
    yield _case(399, "^WP", ["0", "1"], "^WP0000,0001", "两个四位字段同时左侧补零")
    # Change the active prefix and delimiter as well as the payload. No network.
    for page, mode, fields in [
        (408, "04", ["a"]),
        (409, "05", ["a", "b"]),
        (409, "06", ["a", "b", "c"]),
        (409, "07", ["a", "b"]),
        (409, "08", ["a", "b"]),
        ("409–410", "09", ["01" * 32]),
        (410, "10", ["a"]),
        (410, "11", ["a", "b"]),
        (410, "12", ["a", "b", "c"]),
        (411, "13", ["a", "b"]),
        (411, "14", ["a", "b"]),
        (411, "15", ["a", "b", "C", "d"]),
    ]:
        yield _case(
            f"152–153,{page}",
            "^WX " + mode,
            fields,
            "/WX" + mode + ";" + ";".join(fields),
            "旧版模式 " + mode + " 使用会话前缀和分隔符",
            state=dict(formatPrefix=47, delimiter=59),
            after={},
        )
    yield _case(
        "181–183",
        "~DY <ar>",
        ["E:A.GRF", "1", "7", "0D0A2C"],
        b"~DYE:A.GRF,C,G,7,1,\r\n,",
        "封装不透明预压缩数据，保留逗号和换行",
    )
    data = png()
    yield _case(
        "181–183,1602–1604",
        "~DY <png>",
        ["E:GRID.PNG", data.hex()],
        f"~DYE:GRID.PNG,P,P,{len(data)},," + _zb64(data, "Z64"),
        "两行九点宽图案，复核 Z64 长度、CRC 与解压内容",
    )
