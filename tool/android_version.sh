#!/usr/bin/env bash
# Print the canonical Android build number. An optional tag must name this version.
set -euo pipefail
pubspec="$(dirname "$0")/../apps/dejavu/pubspec.yaml"
version=$(awk '/^version:/ {print $2; exit}' "$pubspec" | tr -d '\r')
if [[ ! $version =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)(\+[0-9]+)?$ ]]; then
  echo "Invalid release version '$version' (expected X.Y.Z, minor and patch < 100)" >&2
  exit 1
fi
code=$((BASH_REMATCH[1] * 10000 + BASH_REMATCH[2] * 100 + BASH_REMATCH[3]))
if (( code < 1 || code > 2100000000 )); then
  echo "Android versionCode out of range: $code" >&2
  exit 1
fi
if (( $# > 0 )) && [[ $1 != "v${version%+*}" ]]; then
  echo "Tag '$1' does not match pubspec v${version%+*}" >&2
  exit 1
fi
echo "$code"
