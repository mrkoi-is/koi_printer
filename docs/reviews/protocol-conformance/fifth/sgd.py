"""Detect the ambiguous examples in Zebra P1134473-11EN Rev A PDFKit export."""

import re
import sys
from hashlib import sha256
from pathlib import Path


def verify(source):
    raw = source.read_bytes()
    if (
        sha256(raw).hexdigest()
        != "c07b2e9b78b0118c6a4190c798e62479b383516721533cfa88b69763472af7c6"
    ):
        raise ValueError("Re-review the changed Zebra edition before applying errata")
    text = raw.decode()
    for page, command, equivalent in [(737, "pause", "~PP"), (791, "unpause", "~PS")]:
        section = text.split(f"--- PAGE {page} ---")[1].split("--- PAGE")[0]
        if f"\ndevice.{command}\n" not in section or equivalent not in section:
            raise ValueError(page)
        verbs = re.findall(
            r'^! U1 (setvar|do) "([^"]+)" ""$', section, re.IGNORECASE | re.MULTILINE
        )
        if [(verb.lower(), key) for verb, key in verbs] != [
            ("setvar", "device.pause"),
            ("do", "device.pause"),
        ]:
            raise ValueError((page, verbs))
    print(
        "Confirmed conflicting examples on page 791. SETVAR device.unpause remains unverified."
    )


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
