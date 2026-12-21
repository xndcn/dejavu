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

MODE="apk"
TARGET_PLATFORM="android-arm64,android-arm"
APP_VERSION="$(awk '/^version:/ {print $2; exit}' "$APP_DIR/pubspec.yaml" | tr -d '\r')"
code=$("$ROOT/tool/android_version.sh")
if [[ ${DEJAVU_BUILD_NUMBER:-$code} != "$code" ]]; then
  echo "Expected DEJAVU_BUILD_NUMBER=$code for $APP_VERSION" >&2
  exit 1
fi
APP_VERSION="${APP_VERSION%+*}+$code"
EXTRA_ARGS=("--build-number=$code")
GIT_SHA="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo 'nogit')"
BUILD_TIME="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
SYMBOLS_DIR="$APP_DIR/build/app/outputs/symbols/v${APP_VERSION}-${GIT_SHA}"
usage() {
  cat <<'EOF'
Usage: ./tool/build_android_release.sh [options] [-- <extra flutter args>]

Builds shrunk, obfuscated Android release artifacts (Plan A: split-per-abi,
Dart obfuscation + split debug info, R8 minify/shrinkResources, zh/en resConfigs).

Options:
  --aab                        Build Play App Bundle (.aab) instead of split APKs
  --target-platform <list>     Comma-separated platforms for APK mode
                               (default: android-arm64,android-arm)
  --symbols-dir <dir>          Directory for split Dart debug symbols
                               (default: apps/dejavu/build/app/outputs/symbols/v<version>-<sha>/)
  -h, --help                   Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --aab)
      MODE="aab"
      shift
      ;;
    --target-platform)
      TARGET_PLATFORM="$2"
      shift 2
      ;;
    --symbols-dir)
      SYMBOLS_DIR="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      EXTRA_ARGS+=("$@")
      break
      ;;
    *)
      EXTRA_ARGS+=("$1")
      shift
      ;;
  esac
done

mkdir -p "$SYMBOLS_DIR"
cd "$APP_DIR"

DART_DEFINES=(
  "--dart-define=DEJAVU_APP_VERSION=$APP_VERSION"
  "--dart-define=DEJAVU_GIT_SHA=$GIT_SHA"
  "--dart-define=DEJAVU_BUILD_TIME=$BUILD_TIME"
  "--dart-define=DEJAVU_TARGET_PLATFORM=$TARGET_PLATFORM"
)

if [[ "$MODE" == "aab" ]]; then
  "$FLUTTER" build appbundle --release \
    --obfuscate \
    --split-debug-info="$SYMBOLS_DIR" \
    "${DART_DEFINES[@]}" \
    "${EXTRA_ARGS[@]}"
  echo ""
  echo "=== Release AAB ==="
  ls -lh "$APP_DIR/build/app/outputs/bundle/release/app-release.aab"
else
  "$FLUTTER" build apk --release \
    --split-per-abi \
    --target-platform "$TARGET_PLATFORM" \
    --obfuscate \
    --split-debug-info="$SYMBOLS_DIR" \
    "${DART_DEFINES[@]}" \
    "${EXTRA_ARGS[@]}"
  echo ""
  echo "=== Split Release APKs ==="
  # An incremental build can leave APKs from earlier builds in this directory.
  IFS=, read -ra platforms <<< "$TARGET_PLATFORM"
  for platform in "${platforms[@]}"; do
    case "$platform" in
      android-arm64) abi=arm64-v8a ;;
      android-arm) abi=armeabi-v7a ;;
      android-x64) abi=x86_64 ;;
      *) abi="${platform#android-}" ;;
    esac
    ls -lh "$APP_DIR/build/app/outputs/flutter-apk/app-$abi-release.apk"
  done
fi

echo ""
echo "=== Debug Symbols (archived as v${APP_VERSION}-${GIT_SHA} for tool/symbolize_report.sh) ==="
ls -lh "$SYMBOLS_DIR"
