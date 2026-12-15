#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
v="${1:-$PWD/build/quality/tenth/verified}"
v="$(cd "$v" && pwd)"
z="$(mktemp -d "$PWD/build/quality/thirteenth-XXXXXX")"
echo "Output $z"
bash "$d/special.sh" "$z"
bash "$d/core.sh" "$v" "$z"
bash "$d/catalog.sh" "$v" "$z"
python3 -B "$d/check.py" "$v" "$z"
