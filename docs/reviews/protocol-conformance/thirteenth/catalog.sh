#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../../../koi_printer_editor"
export TWELVE_DATA="$1/final/second" KOI_TENTH="$2"
for i in $(seq "${3:-0}" 2); do
  SHARD="$i" flutter test --no-pub -r expanded "$d/test/catalog_test.dart" > "$2/catalog-$i.log" 2>&1
done
