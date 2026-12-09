#!/usr/bin/env bash
# After an Android release build: no dev-dependency plugin in the app.
#
#   tool/release/check_no_dev_plugins_android.sh <R8 mapping.txt>
#
# Flutter leaves dev-dependency plugins out of Android release builds itself
# (the iPhone needs tool/release/drop_dev_dependencies.sh); this checks it.
# The plugins Flutter marks as dev dependencies must not be in the plugin
# registrant it generated for this build, and integration_test's plugin class
# must not be among the classes R8 wrote to the mapping. Every plugin the
# registrant adds must be in the mapping, or the check would prove nothing.
set -euo pipefail

mapping=${1:?usage: check_no_dev_plugins_android.sh <R8 mapping.txt>}
registrant=android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java

test -s "$mapping" || { echo "::error::No R8 mapping at $mapping." >&2; exit 1; }
test -f "$registrant" || { echo "::error::No $registrant: was the app built?" >&2; exit 1; }
test -f .flutter-plugins-dependencies || { echo "::error::No .flutter-plugins-dependencies." >&2; exit 1; }

# found <file> <text>: 0 found, 1 not found; anything else (an error) fails.
found() {
  local status=0
  grep -qF -- "$2" "$1" || status=$?
  if [ "$status" -gt 1 ]; then
    echo "::error::Couldn't search $1 (grep exit $status)." >&2
    exit 1
  fi
  return "$status"
}

# Every plugin class the registrant adds is in the mapping (R8 keeps every
# FlutterPlugin), so the mapping does list plugin classes.
classes=$(sed -n 's/.*flutterEngine.getPlugins().add(new \([A-Za-z0-9_.$]*\)());.*/\1/p' "$registrant")
if [ -z "$classes" ]; then
  echo "::error::$registrant registers no plugin, so this check can't be read." >&2
  exit 1
fi
for class in $classes; do
  if ! found "$mapping" "$class -> "; then
    echo "::error::The mapping doesn't hold the registered plugin $class, so this check can't be read." >&2
    exit 1
  fi
done
echo "registrant: $(echo "$classes" | wc -l | tr -d ' ') plugins, each in the mapping"

devs=$(tr '{' '\n' < .flutter-plugins-dependencies \
  | grep '"dev_dependency":true' \
  | sed -n 's/.*"name":"\([^"]*\)".*/\1/p' \
  | sort -u || true)
echo "dev-dependency plugins: $(echo $devs)"

bad=0
for name in $devs; do
  if found "$registrant" "$name"; then
    echo "::error::$registrant registers the dev-dependency plugin $name." >&2
    bad=1
  fi
done
if found "$mapping" 'IntegrationTestPlugin'; then
  echo "::error::The AAB holds IntegrationTestPlugin (integration_test's native plugin)." >&2
  bad=1
fi
test "$bad" = 0
echo "no dev-dependency plugin in the AAB"
