#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache=tool/.eval_cache
mkdir -p "$cache"
exec 9>"$cache/build.lock"
flock 9
dart="${DART_BIN:-$(command -v dart || echo "$HOME/toolchains/flutter/bin/dart")}"
# Include SDK and package resolution as well as transitive workspace sources.
stamp=$({ "$dart" --version; sha256sum pubspec.lock .dart_tool/package_config.json; find packages/*/lib apps/dejavu/{lib,tool} tool -name '*.dart' -type f -print0 | sort -z | xargs -0 sha256sum; } | sha256sum)
exe="$cache/bundle/bin/eval_driver"
if [[ ! -x "$exe" || ! -f "$cache/key" || $(cat "$cache/key") != "$stamp" ]]; then
  build_dir="$(mktemp -d "$cache"/stage.XXXXXXXX)"
  trap 'rm -rf "$build_dir"' EXIT
  "$dart" build cli -t tool/eval_driver.dart -o "$build_dir" --verbosity=error >&2
  test -x "$build_dir/bundle/bin/eval_driver"
  mkdir -p "$cache/bundle/"{lib,bin}
  mv -f "$build_dir/bundle/lib/"* "$cache/bundle/lib/"
  mv -f "$build_dir/bundle/bin/eval_driver" "$exe"
  test -x "$exe"
  echo "$stamp" > "$cache/key"
fi
echo "$PWD/$exe"
