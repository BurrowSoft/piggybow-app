#!/usr/bin/env bash
# iPhone store builds only, on the build machine: takes the dev_dependencies
# out of pubspec.yaml and pubspec.lock before `flutter build`.
#
# Why: Flutter leaves dev-dependency plugins out of Android release builds,
# but not yet out of iOS ones (flutter/flutter#163874): integration_test's
# native plugin was linked and registered in the iPhone app. Without the dev
# dependencies there is nothing to link.
#
# Run it from the app's root after `flutter pub get`. It writes the names of
# the dev-dependency plugins it found to build/dev-plugins.txt, for
# check_no_dev_plugins_ios.sh after the build, and fails if removing them
# moved any other package's locked version.
set -euo pipefail

test -f pubspec.yaml && test -f pubspec.lock && test -f .flutter-plugins-dependencies || {
  echo "Run from the app's root, after flutter pub get." >&2
  exit 1
}

# The plugins Flutter marks as dev dependencies (any platform), one per line.
mkdir -p build
tr '{' '\n' < .flutter-plugins-dependencies \
  | grep '"dev_dependency":true' \
  | sed -n 's/.*"name":"\([^"]*\)".*/\1/p' \
  | sort -u > build/dev-plugins.txt || true
echo "dev-dependency plugins: $(tr '\n' ' ' < build/dev-plugins.txt)"

# The direct dev_dependencies: the keys indented two spaces under
# dev_dependencies:, up to the next top-level key.
names=$(awk '
  /^dev_dependencies:/ { inside = 1; next }
  inside && /^[^[:space:]#]/ { inside = 0 }
  inside && /^  [a-z0-9_]+:/ { sub(/:.*/, ""); sub(/^ +/, ""); print }
' pubspec.yaml)
test -n "$names" || { echo "pubspec.yaml has no dev_dependencies to remove." >&2; exit 1; }

# Every locked package as "name version", before and after.
locked() {
  awk '
    /^  [a-z0-9_]+:$/ { name = $1; sub(/:$/, "", name) }
    /^    version: / { version = $2; gsub(/"/, "", version); print name " " version }
  ' pubspec.lock | sort
}
before=$(mktemp)
after=$(mktemp)
locked > "$before"
test -s "$before" || { echo "pubspec.lock lists no package." >&2; exit 1; }

# shellcheck disable=SC2086 # one argument per name
flutter pub remove $names

locked > "$after"
added=$(comm -13 "$before" "$after")
if [ -n "$added" ]; then
  echo "Removing the dev dependencies changed other packages:" >&2
  echo "$added" >&2
  exit 1
fi
echo "removed for this build:"
comm -23 "$before" "$after"
left=$(awk '
  /^dev_dependencies:/ { inside = 1; next }
  inside && /^[^[:space:]#]/ { inside = 0 }
  inside && /^  [a-z0-9_]+:/ { print }
' pubspec.yaml)
test -z "$left" || { echo "pubspec.yaml still lists dev_dependencies: $left" >&2; exit 1; }
