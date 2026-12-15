"""Independent literal-slot probes. No DUT catalogue or output supplies expected bytes."""

import csv
import re
import sys
from collections import Counter
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate
from tool.conformance.second.tspl import _case
from tool.conformance.second.tspl_more import _symbols


def little(n):
    return n.to_bytes(2, "little")


def epson(f, i, v):
    def at(*args):
        a = list(args)
        a[i] = v
        return a

    if f.startswith("DLE"):
        a = at(1, 1, 1, 5, 3)
        return a, bytes([16, 20, 3, *a])
    if f.startswith("ESC"):
        if "48>" in f:
            a = at(48, 3, 10)
            return a, bytes([27, 40, 65, 4, 0, 48, *a])
        a = at(1, 1, 50)
        return a, bytes([27, 40, 65, 5, 0, 97, 100, *a])
    if f.startswith("FS ("):
        return [99], b"\x1c(L\x03\0P99"
    if f.startswith("FS q"):
        return [1, v, "00" * (8 * v)], bytes([28, 113, 1, 1, 0]) + little(v) + bytes(
            8 * v
        )
    if f == "GS v 0":
        return [48, 1, v, "00" * v], bytes([29, 118, 48, 48, 1, 0]) + little(v) + bytes(
            v
        )
    fn = int(re.search(r"fn=(\d+)", f)[1])
    if fn == 113:
        w, h = (v, 1) if i == 3 else (1, v)
        size = w * ((h + 7) // 8)
        payload = b"0q0\x01\x02\x31" + little(w) + little(h) + bytes(size)
        header = (
            b"\x1d(L" + little(len(payload))
            if "(" in f
            else b"\x1d8L" + len(payload).to_bytes(4, "little")
        )
        return [1, 2, 49, w, h, "00" * size], header + payload
    a = [v]
    payload = bytes([fn, v])
    if f.startswith("GS ( E"):
        if fn == 3:
            a.extend([48, 49, 50, 48, 49, 50, 48, 49])
            payload += bytes(a[1:])
        elif fn == 5:
            a.append(258)
            payload += little(258)
        elif fn == 52:
            payload += b"LinerFreeLabel\0"
    return a, f"\x1d({f[5]}".encode() + little(len(payload)) + payload


# TSPL 3.0 pp. 58–59. Keep unspecified ceilings separate.
data = {s: d for s, _, _, d in _symbols()}
data.update(
    {
        "128": "012345",
        "128M": "!1051234",
        "EAN128": "101234",
        "EAN128M": "!105!102101234",
    }
)
eight = {
    "EAN13",
    "EAN13+2",
    "EAN13+5",
    "EAN8",
    "EAN8+2",
    "EAN8+5",
    "EAN14",
    "UPCA",
    "UPCA+2",
    "UPCA+5",
    "UPA+5",
    "UPCE",
    "UPCE+2",
    "UPCE+5",
    "UPE+5",
}
single = eight | {"128", "128M", "EAN128", "EAN128M", "POST", "PLANET", "CODE49"}
limits = {s: 8 for s in eight}
limits.update(
    {
        s: 10
        for s in [
            "128",
            "EAN128",
            "EAN128M",
            "25",
            "25C",
            "25S",
            "25I",
            "39",
            "39C",
            "93",
            "CODA",
            "MSI",
            "MSIC",
            "PLESSEY",
            "ITF14",
            "11",
        ]
    }
)
limits.update(POST=1, CPOST=3)


def barcode(f, n, w, accept, x=17):
    generic = f in ("BARCODE", "BARCODE <bytes>")
    s = "128" if generic else f.split()[1]
    value = data[s]
    a = (
        [x, 19]
        + ([s] if generic else [])
        + [48, 1, 0, n, w, "", value.encode().hex() if "<bytes>" in f else value]
    )
    return a, f'BARCODE {x},19,"{s}",48,1,0,{n},{w},"{value}"' if accept else None


def join(a):
    return ",".join(map(str, a))


def tspl(f, i, v):
    def at(*args):
        a = list(args)
        a[i] = v
        return a

    op = f.split()[0]
    binary = "<bytes>" in f
    if op == "BARCODE":
        s = f.split()[1] if f not in ("BARCODE", "BARCODE <bytes>") else "128"
        if s in single:
            return barcode(f, v, v, s not in limits, 17 + i)
        if i == 6 and v == 65535:
            return barcode(f, 21845, v, s not in limits)
        return barcode(f, v, v, False, 17 + i)
    if op in ("TEXT", "BLOCK"):
        a = (
            [7, 9]
            + ([180, 75] if op == "BLOCK" else [])
            + ["3", 0, 1, 1]
            + ([2, 0, 0] if op == "BLOCK" else [""])
        )
        return at(
            *a, "414243" if binary else "@1" if "expression" in f else "ABC"
        ), None
    if op in ("BOX", "CIRCLE", "ELLIPSE", "DISPLAY"):
        a = at(
            0,
            0,
            65535,
            65535,
            *([1] if op != "CIRCLE" else []),
            *([1] if f.endswith(("RADIUS", "rounded>")) else []),
        )
        return a, op + " " + join(a)
    if "DETECT" in op:
        return [65535, 65535], None
    if op == "SIZE":
        return at("dot", 20) if "<" in f else at(
            "dot", 20, 20
        ), "SIZE 20 dot,0 dot" if i == 2 else None
    if op == "LIMITFEED":
        a = ["dot"] + [0] * (3 if "<" in f else 1)
        return a, "LIMITFEED " + join(["0 dot"] * (len(a) - 1))
    if op == "DMATRIX":
        a = at(22, 23, 400, 400, 126, 2, 0, "", 0, 0, "4142" if binary else "AB")
        return a, None if i == 4 else f'DMATRIX {join(a[:4])},c126,x{a[5]},"AB"'
    if op == "PDF417":
        a = at(
            7,
            11,
            600,
            600,
            0,
            int(binary),
            2,
            1,
            40,
            100,
            12,
            2,
            7,
            30,
            6,
            0,
            "4100ff" if binary else "ABC",
        )
        # One dot cannot hold a single 2-by-7 module, even before start/stop.
        if min(a[2:4]) == 1:
            return a, None
        prefix = (
            f"PDF417 {join(a[:5])},P{int(binary)},E2,M1,U40,100,12,W2,H7,R30,C6,T0,"
        )
        return a, prefix.encode() + (b"L3,A\0\xff" if binary else b'"ABC"') + b"\r\n"
    if op == "MPDF417":
        a = at(9, 18, 0, 2, 8, 3, "AB")
        return a, f'MPDF417 9,18,0,W{a[3]},H{a[4]},C3,"AB"'
    if op == "CODABLOCK":
        a = at(9, 18, 90, 8, 2, "AB123")
        return a, f'CODABLOCK {join(a[:5])},"AB123"'
    if op == "RMQR":
        return [4, 7, "H", 65535, 36, 0, 1], 'RMQR 4,7,H,65535,36,0,"1"'
    if op == "TLC39":
        a = at(
            9, 18, 0, 40, 21845 if i == 5 and v > 1 else 2, 4, 2, 4, "012345", "AB123"
        )
        return a, None if i == 4 or v == 1 else f'TLC39 {join(a[:8])},"012345,AB123"'
    if f == "RFID POSITION":
        return ["dot", -65535], "RFID POSITION -65535 dot"
    if f == "RFID RFLOCK PERMABLOCK":
        a = at(0, 3, "H", "12345678")
        return a, "RFID RFLOCK,PERMABLOCK," + join(a)
    if op != "RFID":
        raise ValueError(f)
    read = "READ" in f
    hf = "<HF" in f
    header = ([15693] if read else [15693, 0]) if hf else [0]
    variable = "variable" in f
    a = at(*header, "A", 0, 4, "USR", "DATA$" if variable else "ABCD")
    command = "RFID " + ("READ," if read else "WRITE,") + ("15693,0,0," if hf else "0,")
    return a, command + join(a[-5:-1]) + (
        "," + "DATA$" if variable else ',"ABCD"'
    ) if v else None


def run(out):
    out.mkdir(parents=True, exist_ok=True)
    (out / "passed.json").unlink(missing_ok=True)
    baseline = HERE.parent / "third/bounds.tsv"
    if (
        sha256(baseline.read_bytes()).hexdigest()
        != "5af639ba7864e70a75e5926fba168e2d584a1f9ca616739a7a2aa2f0ee035cac"
    ):
        raise ValueError("Check boundary baseline")
    with baseline.open() as src:
        rows = [
            r
            for r in csv.reader(src, delimiter="\t")
            if r[7] == "未直接命中" and r[0] != "cpcl" and r[1] != "GS ( Q <fn=49>"
        ]
    if (
        Counter(r[0] for r in rows) != {"escPos": 29, "tspl": 196}
        or len({tuple(r[:6]) for r in rows}) != 225
    ):
        raise ValueError("target drift")
    pages = {}
    for p in ("escPos", "tspl"):
        for item in gate.generate(p, extended=True):
            if "bytes" in item["expected"]:
                pages.setdefault((p, item["command"]), item["source"])
    cases = {}
    index = []

    def add(p, f, args, want, rule):
        case = gate.prepare(p, [_case(pages[p, f], f, args, want, rule)])[0]
        key = case["id"]
        if cases.setdefault(key, case)["expected"] != case["expected"]:
            raise ValueError(key)
        return key

    for r in rows:
        p, f, slot, field, kind, value = r[:6]
        i = int(slot) - 1
        a, want = (epson if p == "escPos" else tspl)(f, i, int(value))
        if str(a[i]) != value:
            raise ValueError(r)
        key = add(p, f, a, want, f"{field} {kind} {value}")
        index.append(
            r[:6]
            + [
                pages[p, f],
                key,
                "拒绝" if want is None else "编码",
                sha256(
                    want.encode() + b"\r\n" if isinstance(want, str) else want or b""
                ).hexdigest()
                if want is not None
                else "-",
            ]
        )
    for form in ["PDF417", "PDF417 <bytes>"]:
        add("tspl", form, *tspl(form, 2, 600), "600 × 600 容纳 2 × 7 模块")
    for s, n in sorted(limits.items()):
        for factor in [1, 2] if s == "CPOST" else [n, n + 1]:
            narrow = 3 * factor if s == "CPOST" else factor
            wide = 7 * factor if s == "CPOST" else factor if s in single else factor * 3
            f = "BARCODE " + s
            add(
                "tspl",
                f,
                *barcode(f, narrow, wide, narrow == n),
                "合法比例下验证倍率上限及越界",
            )
    if len({r[7] for r in index}) != 225 or len(cases) != 293:
        raise ValueError("Missing distinct stimuli")
    tests = list(cases.values())
    gate.record_results("endpoints", out, tests, *gate.observe(tests))
    with (HERE / "endpoints.tsv").open("w", newline="") as dst:
        w = csv.writer(dst, delimiter="\t", lineterminator="\n")
        w.writerow(
            [
                "入口",
                "命令",
                "槽位",
                "字段",
                "目标",
                "字面值",
                "语法页",
                "输入ID",
                "结果",
                "字节SHA256",
            ]
        )
        w.writerows(index)
    print(
        Counter((r[0], r[-2]) for r in index),
        len({r[7] for r in index}),
        len(limits),
    )


if __name__ == "__main__":
    run(Path(sys.argv[1]))
