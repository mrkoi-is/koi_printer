#!/bin/bash
# Run from a checkout with offline Flutter and web dependencies prepared.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
export CHROMIUM_EXECUTABLE_PATH="${CHROMIUM_EXECUTABLE_PATH:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
ref="$PWD/build/quality/full-command-reference"
mkdir -p build/quality
v="$(mktemp -d "$PWD/build/quality/sixth-XXXXXX")"
printf 'Output %s\n' "$v"
trap 'echo "Failed at line $LINENO. See $v" >&2' ERR

python3 -B "$d/../fifth/sgd.py" "$ref/zpl.txt"
python3 -B "$d/cases.py" "$v" "$ref/tspl.txt"
python3 -B "$d/dither.py" "$v/dither.tsv"
python3 -B "$d/../fifth/probes.py" "$v/apg"
python3 -B "$d/../fifth/version_cases.py" "$v/apg"
python3 -B tool/run_quality.py --offline --output "$v/checked" >"$v/checked.log" 2>&1
node tool/web_stability/run.cjs "$v/web" >"$v/web.log" 2>&1

(
  cd koi_printer
  export KOI_TARGET_PROBE="$v" KOI_MODELS="$d/../third/tsc.tsv" KOI_DITHER="$v/dither.tsv"
  flutter test --no-pub -r expanded "$d/models_contract_test.dart" >"$v/models.log" 2>&1
  flutter test --no-pub -r expanded "$d/edges_contract_test.dart" "$d/dither_contract_test.dart" \
    "$d/gray_contract_test.dart" "$d/../fifth/paper_contract_test.dart" \
    "$d/../fifth/pixel_contract_test.dart" >"$v/images-fixed.log" 2>&1
)
(
  cd koi_printer_editor
  export KOI_TARGET_PROBE="$v/apg"
  flutter test --no-pub -r expanded "$d/../fifth/version_contract_test.dart" >"$v/apg/version.log" 2>&1
  flutter test --no-pub -r expanded "$d/../fifth/target_contract_test.dart" >"$v/apg/target.log" 2>&1
  export KOI_TARGET_PROBE="$v"
  flutter test --no-pub -r expanded "$d/version_contract_test.dart" >"$v/version-final.log" 2>&1
  flutter test --no-pub -r expanded "$d/hostname_contract_test.dart" "$d/sgd_contract_test.dart" >"$v/zebra.log" 2>&1
)
python3 -B "$d/../third/recheck.py" "$v/confirmed-replay" >"$v/confirmed-replay.log" 2>&1
python3 -B "$d/../third/reply.py" "$v/confirmed-replay" >>"$v/confirmed-replay.log" 2>&1
python3 -B "$d/check.py" "$v"
