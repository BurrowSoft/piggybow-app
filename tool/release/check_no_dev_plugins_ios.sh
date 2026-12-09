#!/usr/bin/env bash
# After an iPhone release build: no dev-dependency plugin in the app.
#
#   tool/release/check_no_dev_plugins_ios.sh <path to Runner.app>
#
# Reads build/dev-plugins.txt, written by drop_dev_dependencies.sh before the
# build. None of those plugins may be in the plugin registrant Flutter
# generated, in its Swift package of plugins, or named in the app's binary;
# and integration_test's plugin class, by name, must not be in the binary
# either, whatever the list says. The registrant must register some plugin
# and the binary must hold the registrant, or the check would prove nothing.
set -euo pipefail

app=${1:?usage: check_no_dev_plugins_ios.sh <path to Runner.app>}
binary="$app/Runner"
registrant=ios/Runner/GeneratedPluginRegistrant.m
package=ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift
list=build/dev-plugins.txt

test -f "$binary" || { echo "::error::No app binary at $binary." >&2; exit 1; }
test -f "$registrant" || { echo "::error::No $registrant: was the app built?" >&2; exit 1; }
test -f "$list" || { echo "::error::No $list: drop_dev_dependencies.sh didn't run before the build." >&2; exit 1; }

registered=$(grep -c 'registerWithRegistrar:' "$registrant" || true)
if [ "$registered" -lt 1 ]; then
  echo "::error::$registrant registers no plugin, so this check can't be read." >&2
  exit 1
fi
if ! LC_ALL=C grep -aqF 'GeneratedPluginRegistrant' "$binary"; then
  echo "::error::The binary doesn't hold the plugin registrant, so this check can't be read." >&2
  exit 1
fi
echo "registrant: $registered plugins"

bad=0
# found <file> <text>: 0 found, 1 not found; anything else (an error) fails.
found() {
  local status=0
  LC_ALL=C grep -aqF -- "$2" "$1" || status=$?
  if [ "$status" -gt 1 ]; then
    echo "::error::Couldn't search $1 (grep exit $status)." >&2
    exit 1
  fi
  return "$status"
}
while IFS= read -r name; do
  [ -n "$name" ] || continue
  if found "$registrant" "<$name/"; then
    echo "::error::$registrant registers the dev-dependency plugin $name." >&2
    bad=1
  fi
  if [ -f "$package" ] && found "$package" "\"$name\""; then
    echo "::error::The Swift package of plugins links the dev-dependency plugin $name." >&2
    bad=1
  fi
  if found "$binary" "$name"; then
    echo "::error::The app binary names the dev-dependency plugin $name." >&2
    bad=1
  fi
done < "$list"
if found "$binary" 'IntegrationTestPlugin'; then
  echo "::error::The app binary holds IntegrationTestPlugin (integration_test's native plugin)." >&2
  bad=1
fi
test "$bad" = 0
echo "no dev-dependency plugin in the app ($(wc -l < "$list" | tr -d ' ') checked, and IntegrationTestPlugin)"
