#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export KOI_TENTH="$2"
cp "$1/inputs.jsonl" "$2/"
(cd koi_printer && flutter test --no-pub -r expanded "$d/../tenth/test/trace_test.dart" "$d/../tenth/test/transitions_test.dart" test/native_v2_test.dart test/koi_preview_test.dart) >"$2/trace.log" 2>&1
export ELEVEN_HC="$2/hc.jsonl"
python3 -B "$d/../eleventh/prepare.py" "$1" "$2"
(cd koi_printer_editor && flutter test --no-pub -r expanded "$d/../twelfth/test/esc_test.dart" test/native_program_test.dart "$d/../eleventh/test/model_test.dart") >"$2/editor.log" 2>&1
