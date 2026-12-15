#!/bin/bash
# From a checkout with local SDK, cached packages, manuals and Chrome.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
mkdir -p build/quality
log="$(mktemp "$PWD/build/quality/ninth-run-XXXXXX")"
# Eighth's known open issues give exit 1. Never continue on a test failure.
code=0
bash "$d/../eighth/run.sh" 2>&1 | tee "$log" || code=$?
if [[ "$code" != 0 ]]; then
  [[ "$code" == 1 ]] && tail -1 "$log" | grep -q '^NOT ACCEPTED:' || exit "$code"
fi
v="$(sed -n '1s/^Output //p' "$log")"
test -d "$v"
bash "$d/additional.sh" "$v"
python3 -B "$d/audit.py" "$v"
