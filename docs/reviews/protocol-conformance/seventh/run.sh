#!/bin/bash
# Run from a checkout containing the pinned manual exports and offline caches.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
export CHROMIUM_EXECUTABLE_PATH="${CHROMIUM_EXECUTABLE_PATH:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
export KOI_ZT610="$d/zt610.tsv"
mkdir -p build/quality
v="$(mktemp -d "$PWD/build/quality/seventh-XXXXXX")"
echo "Output $v"
trap 'echo "Failed at line $LINENO. See $v" >&2' ERR
python3 -B "$d/check.py" --inputs
python3 -B tool/run_quality.py --offline --output "$v/final" >"$v/final.log" 2>&1
node tool/web_stability/run.cjs "$v/web" >"$v/web.log" 2>&1
python3 -B "$d/../sixth/dither.py" "$v/dither.tsv"
export KOI_DITHER="$v/dither.tsv"
(
  cd koi_printer
  for name in job raw status; do
    flutter test --no-pub -r expanded "$d/${name}_test.dart" >"$v/$name.log" 2>&1
  done
  flutter test --no-pub -r expanded "$d/../sixth/edges_contract_test.dart" \
    "$d/../sixth/dither_contract_test.dart" "$d/../sixth/gray_contract_test.dart" \
    "$d/../fifth/paper_contract_test.dart" "$d/../fifth/pixel_contract_test.dart" >"$v/images.log" 2>&1
)
(cd koi_printer_connection && flutter test --no-pub -r expanded "$d/router_test.dart" >"$v/router.log" 2>&1)
(cd koi_printer_editor && flutter test --no-pub -r expanded "$d/calibration_test.dart" "$d/../sixth/sgd_contract_test.dart" >"$v/sgd.log" 2>&1)
python3 -B "$d/../third/recheck.py" "$v/confirmed-replay" >"$v/replay.log" 2>&1
python3 -B "$d/../third/reply.py" "$v/confirmed-replay" >>"$v/replay.log" 2>&1
python3 -B "$d/check.py" "$v"
