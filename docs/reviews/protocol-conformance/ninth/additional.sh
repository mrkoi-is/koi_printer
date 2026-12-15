#!/bin/bash
# Run from the workspace root after the canonical replay inputs are present.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
v="$(cd "$1" && pwd)"
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
export KOI_NINTH_OUT="$v" KOI_TSC_NINTH="$d/tsc.tsv"
python3 -B "$d/history.py" "$v" > "$v/history.log"
dart analyze "$d" >"$v/analyze-ninth.log"
dart format --output=none --set-exit-if-changed "$d/test"
for suite in recovery targets epson syntax branches; do
  package=koi_printer
  if [[ "$suite" == branches ]]; then package=koi_printer_editor; fi
  (cd "$package" && flutter test --no-pub -r expanded "$d/test/${suite}_test.dart") >"$v/$suite.log" 2>&1
done
(cd koi_printer_connection && flutter test --no-pub -r expanded "$d/test/transport_test.dart") >"$v/transport.log" 2>&1
