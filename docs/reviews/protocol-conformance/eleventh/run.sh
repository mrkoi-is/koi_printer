#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
x="$d/../tenth"
n="$d/../ninth"
v="${1:-$PWD/build/quality/tenth/verified}"
u="$(mktemp -d "$PWD/build/quality/eleventh-XXXXXX")"
echo "Output $u"
export KOI_TENTH="$u" KOI_TSC_NINTH="$n/tsc.tsv" ELEVEN_HC="$u/hc.jsonl"
python3 -B "$d/prepare.py" "$v" "$u"
cp "$v/inputs.jsonl" "$u/"
dart analyze "$d" koi_printer/lib/src/service/koi_compatibility.dart koi_printer/lib/src/preview/koi_preview_renderer.dart > "$u/analyze.log"
suite(){
  local log="$1" package="$2"
  shift 2
  (cd "$package" && flutter test --no-pub -r expanded "$@") > "$u/$log.log" 2>&1
}
suite sdk koi_printer "$x/test/trace_test.dart" "$x/test/transitions_test.dart" "$n/test/recovery_test.dart"
suite storage koi_printer "$d/test/storage_test.dart"
suite transport koi_printer_connection "$n/test/transport_test.dart"
suite async koi_printer_connection "$d/test/async_test.dart"
suite editor koi_printer_editor "$d/test/model_test.dart" "$n/test/branches_test.dart" "$x/test/workflows_test.dart"
python3 -B "$d/check.py" "$v" "$u"
