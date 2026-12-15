#!/bin/bash
# Run from a project with the SDK, cached dependencies, reference manuals and Chrome.
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../.."
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
mkdir -p build/quality
log="$(mktemp "$PWD/build/quality/tenth-run-XXXXXX")"
code=0
bash "$d/../ninth/run.sh" 2>&1 | tee "$log" || code=$?
if [[ "$code" != 0 ]]; then
  [[ "$code" == 1 ]] && tail -1 "$log" | grep -q '^NOT ACCEPTED:' || exit "$code"
fi
v="$(sed -n '1s/^Output //p' "$log")"
test -d "$v"
export KOI_TENTH="$v"
dart analyze "$d" >"$v/tenth-analyze.log"
dart format --output=none --set-exit-if-changed "$d/test"
python3 -B "$d/corpus.py" "$v"
for name in trace transitions workflows; do
  package=koi_printer
  if [[ "$name" == workflows ]]; then package=koi_printer_editor; fi
  (cd "$package" && flutter test --no-pub -r expanded "$d/test/${name}_test.dart") >"$v/tenth-$name.log" 2>&1
done
python3 -B "$d/audit.py" "$v"
