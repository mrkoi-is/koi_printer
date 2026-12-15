#!/bin/bash
# Use installed Flutter, cached manual exports and the local Web fixture.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
export CHROMIUM_EXECUTABLE_PATH="${CHROMIUM_EXECUTABLE_PATH:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
c="$(dirname "$d")"
v="$(mktemp -d "$PWD/build/quality/eighth-XXXXXX")"
echo "Output $v"
export KOI_ZT610="$c/seventh/zt610.tsv" KOI_TSC_BUILDS="$d/tsc-downloads.tsv"
export KOI_DITHER="$v/dither.tsv" KOI_MODELS="$c/third/tsc.tsv"
export KOI_REPLAY="$v/confirmed-replay/replay"
python3 -B "$c/seventh/check.py" --inputs >"$v/inputs.log"
python3 -B "$c/sixth/dither.py" "$KOI_DITHER"
python3 -B "$c/sixth/cases.py" "$v" "$PWD/build/quality/full-command-reference/tspl.txt"
python3 -B "$c/fifth/probes.py" "$v/apg"
python3 -B "$c/fifth/version_cases.py" "$v/apg"
dart analyze "$d"
python3 -B tool/run_quality.py --offline --output "$v/final" >"$v/final.log" 2>&1
node tool/web_stability/run.cjs "$v/web" >"$v/web.log" 2>&1
python3 -B "$c/third/recheck.py" "$v/confirmed-replay" >"$v/replay.log" 2>&1
python3 -B "$c/third/reply.py" "$v/confirmed-replay" >>"$v/replay.log" 2>&1
python3 -B "$d/limits.py" "$v" >"$v/endpoints.log" 2>&1
function run_protocol_suite() {
  local out="$1"
  shift
  flutter test --no-pub -r expanded "$@" >"$v/$out.log" 2>&1
}
(
  cd koi_printer
  export KOI_TARGET_PROBE="$v"
  for name in job raw status; do
    run_protocol_suite "$name" "$c/seventh/${name}_test.dart"
  done
  run_protocol_suite models "$c/sixth/models_contract_test.dart"
  run_protocol_suite firmware "$d/test/firmware_test.dart"
  run_protocol_suite images "$c/sixth/edges_contract_test.dart" "$c/sixth/dither_contract_test.dart" \
    "$c/sixth/gray_contract_test.dart" "$c/fifth/paper_contract_test.dart" "$c/fifth/pixel_contract_test.dart"
  dart run tool/receipt_benchmark.dart sqlite "$v/bench.jsonl" >"$v/bench.log" 2>&1
)
(cd koi_printer_connection && run_protocol_suite router "$c/seventh/router_test.dart")
(
  cd koi_printer_editor
  export KOI_TARGET_PROBE="$v/apg"
  run_protocol_suite apg/version "$c/fifth/version_contract_test.dart"
  run_protocol_suite apg/target "$c/fifth/target_contract_test.dart"
  export KOI_TARGET_PROBE="$v"
  run_protocol_suite version-final "$c/sixth/version_contract_test.dart"
  run_protocol_suite zebra "$c/sixth/hostname_contract_test.dart"
  run_protocol_suite sgd "$c/seventh/calibration_test.dart" "$c/sixth/sgd_contract_test.dart"
  run_protocol_suite cross "$d/test/cross_layer_test.dart"
)
python3 -B "$d/audit.py" "$v"
