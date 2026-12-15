"""Rerun reply metadata review without modifying the historical evidence."""

import sys
from pathlib import Path

from recheck import compare

if __name__ == "__main__":
    import direct_reply

    current = Path(sys.argv[1]).resolve()
    compare(current, "replay.tsv")
    compare(current, "tspl-replay.tsv")
    direct_reply.HERE = current
    direct_reply.audit(current)
    compare(current, "direct-reply.tsv")
