"""Locate version mentions without promoting textual matches to support claims."""

import re
import sys
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path

from inventory import ensure, rows, save

TEXT = {
    "tspl": "fd6738b92f4e2986cc18d66896be83c31991091faa8122cbc3676ee0866c8f15",
    "cpcl": "97e1a6abdbb11d80e87cc4959373a3d8ebf72feb872c16afe34129c3629be912",
    "zpl": "c07b2e9b78b0118c6a4190c798e62479b383516721533cfa88b69763472af7c6",
}
TOKEN = re.compile(
    r"(?<!\w)(?:VA?|A|B|X\.)(?:[0-9]+|x)(?:\.(?:[0-9]+|x)){1,4}(?:[A-Z]| ?EZD?)?(?!\w)",
    re.IGNORECASE,
)


def index(ref):
    commands = defaultdict(list)
    for p, _, cmd, _, loc, *_ in rows("manual-proof.tsv"):
        if loc.isdigit():
            commands[p, int(loc)].append(cmd)
    for op, page, *_ in rows("sgd-proof.tsv"):
        if page.isdigit():
            commands["zpl", int(page)].append(op)
    records = []
    for p, digest in TEXT.items():
        source = ref / (p + ".txt")
        ensure(sha256(source.read_bytes()).hexdigest() == digest, p)
        pdf = 0
        for lineno, line in enumerate(source.read_text().splitlines(), 1):
            if start := re.fullmatch(r"--- PAGE (\d+) ---", line):
                pdf = int(start[1])
            versions = TOKEN.findall(line)
            if not versions:
                continue
            page = pdf - 18 if p == "tspl" else pdf
            candidates = commands.get((p, page), [])
            records.append(
                [
                    p,
                    pdf,
                    lineno,
                    ",".join(versions),
                    "|".join(candidates) or "待核",
                    sha256(line.encode()).hexdigest(),
                ]
            )
    save(
        "firmware-index.tsv",
        "手册 PDF页 文本行 版本候选 同页起始命令候选 行摘要",
        records,
    )
    print("Version candidates by line", Counter(r[0] for r in records))


if __name__ == "__main__":
    index(Path(sys.argv[1]))
