#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ -n "${FLUTTER_BIN:-}" ]]; then
  FLUTTER="$FLUTTER_BIN"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(command -v flutter)"
elif [[ -x "/home/xiong/toolchains/flutter/bin/flutter" ]]; then
  FLUTTER="/home/xiong/toolchains/flutter/bin/flutter"
else
  echo "error: flutter binary not found; set FLUTTER_BIN" >&2
  exit 1
fi
DART="$(dirname "$FLUTTER")/dart"

# CI runs the same gates in separate jobs. No arguments runs all gates locally.
group="${1:-all}"
case "$group" in
  all|static|dart|ui|app) ;;
  *) echo "usage: $0 [static|dart|ui|app [shard-index shard-count]]" >&2; exit 2 ;;
esac

if [[ "$group" == all || "$group" == static ]]; then
  mapfile -t DART_FILES < <(
    find packages apps tool -type f -name '*.dart' \
      -not -path '*/build/*' \
      -not -path '*/.dart_tool/*' \
      -not -path '*/linux/flutter/ephemeral/*' \
      -not -path '*/android/.gradle/*' | sort
  )
  "$DART" format --output=none --set-exit-if-changed "${DART_FILES[@]}"
  "$FLUTTER" analyze
  "$DART" run tool/scrub_fixture.dart --verify
fi

if [[ "$group" == all || "$group" == dart ]]; then
  for package in forum_core discuz7_adapter ai_core forum_store; do
    (
      cd "packages/$package"
      "$DART" run coverage:test_with_coverage
    )
  done

  "$DART" run tool/check_coverage.dart
fi

if [[ "$group" == all || "$group" == ui ]]; then
  (cd packages/dejavu_ui && "$FLUTTER" test --coverage)
fi

if [[ "$group" == all || "$group" == app ]]; then
  shard=()
  if [[ $# -gt 1 ]]; then
    shard=(--shard-index "$2" --total-shards "$3")
  fi
  (cd apps/dejavu && "$FLUTTER" test --coverage "${shard[@]}")
fi
