#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
x="$d/../tenth"
v="${1:-$PWD/build/quality/tenth/verified}"
w="$(mktemp -d "$PWD/build/quality/twelfth-XXXXXX")"
echo "Output $w"
export KOI_TENTH="$w"
export ELEVEN_HC="$w/hc.jsonl"
python3 -B "$d/../eleventh/prepare.py" "$v" "$w"
cp "$v/inputs.jsonl" "$w/"
dart analyze "$d" koi_printer/lib/src/preview koi_printer_editor/lib/widgets/native_command_dialog.dart > "$w/analyze.log"
(cd koi_printer && flutter test --no-pub -r expanded "$x/test/trace_test.dart" "$x/test/transitions_test.dart" test/native_v2_test.dart test/koi_preview_test.dart) >"$w/trace.log" 2>&1
(cd koi_printer_editor && flutter test --no-pub -r expanded "$d/test/esc_test.dart" test/native_program_test.dart "$d/../eleventh/test/model_test.dart") >"$w/editor.log" 2>&1
export TWELVE_DATA="$v/final/second"
(cd koi_printer_editor && flutter test --no-pub -r expanded "$d/test/catalog_test.dart") >"$w/catalog.log" 2>&1
python3 -B "$d/check.py" "$v" "$w"
