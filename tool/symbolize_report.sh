#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/apps/dejavu"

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

usage() {
  cat <<'EOF'
Usage: ./tool/symbolize_report.sh <report-file-or-dash> [--symbols <symbols-file>] [--abi <arm64|arm|x64>]

Reads a Dejavu feedback report or stack trace, auto-detects build version/git SHA
and ABI when present, resolves the matching split debug symbols under
apps/dejavu/build/app/outputs/symbols/, and runs `flutter symbolize`.
EOF
}

INPUT=""
SYMBOLS_FILE=""
ABI_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --symbols|-d)
      SYMBOLS_FILE="$2"
      shift 2
      ;;
    --abi)
      ABI_OVERRIDE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [[ -z "$INPUT" ]]; then
        INPUT="$1"
      else
        echo "error: unexpected argument: $1" >&2
        exit 2
      fi
      shift
      ;;
  esac
done

if [[ -z "$INPUT" ]]; then
  usage >&2
  exit 2
fi

TMP_IN="$(mktemp)"
trap 'rm -f "$TMP_IN"' EXIT

if [[ "$INPUT" == "-" ]]; then
  cat >"$TMP_IN"
else
  cp "$INPUT" "$TMP_IN"
fi

if [[ -z "$SYMBOLS_FILE" ]]; then
  BUILD_TAG="$(grep -Eo 'v[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+-[0-9a-f]{6,12}' "$TMP_IN" | head -n1 || true)"
  if [[ -z "$BUILD_TAG" ]]; then
    VER="$(grep -Eo 'v[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+' "$TMP_IN" | head -n1 || true)"
    SHA="$(grep -Eo '\([0-9a-f]{6,12}\b' "$TMP_IN" | head -n1 | tr -d '(' || true)"
    if [[ -n "$VER" && -n "$SHA" ]]; then
      BUILD_TAG="${VER}-${SHA}"
    fi
  fi

  ABI="${ABI_OVERRIDE}"
  if [[ -z "$ABI" ]]; then
    if grep -qiE 'arm64|aarch64' "$TMP_IN"; then
      ABI="arm64"
    elif grep -qiE 'armeabi|android-arm\b' "$TMP_IN"; then
      ABI="arm"
    elif grep -qiE 'x86_64|x64' "$TMP_IN"; then
      ABI="x64"
    else
      ABI="arm64"
    fi
  fi

  CANDIDATE_DIRS=()
  if [[ -n "$BUILD_TAG" ]]; then
    CANDIDATE_DIRS+=("$APP_DIR/build/app/outputs/symbols/$BUILD_TAG")
  fi
  CANDIDATE_DIRS+=("$APP_DIR/build/app/outputs/symbols/release")

  for dir in "${CANDIDATE_DIRS[@]}"; do
    for name in "app.android-${ABI}.symbols" "app.linux-${ABI}.symbols"; do
      if [[ -f "$dir/$name" ]]; then
        SYMBOLS_FILE="$dir/$name"
        break 2
      fi
    done
  done
fi

if [[ -z "$SYMBOLS_FILE" || ! -f "$SYMBOLS_FILE" ]]; then
  echo "error: could not locate matching symbols file (use --symbols <path>)." >&2
  echo "searched under: $APP_DIR/build/app/outputs/symbols/" >&2
  exit 1
fi

echo "Using symbols: $SYMBOLS_FILE" >&2
"$FLUTTER" symbolize -i "$TMP_IN" -d "$SYMBOLS_FILE"
