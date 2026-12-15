#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
dart analyze "$d" koi_printer/lib/src/preview >"$1/analyze.log"
cd koi_printer
flutter test --no-pub -r expanded "$d/test/state_test.dart" "$d/test/pixels_test.dart" >"$1/state.log" 2>&1
