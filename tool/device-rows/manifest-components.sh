#!/usr/bin/env bash
# MF-1: the merged manifest of the APK this job built (aapt2 from the
# runner's Android SDK): its components, <queries> and permissions, saved as
# manifest-components.txt (and the whole tree as manifest-tree.txt). Run it
# on a PR's head and on master to diff the two. Needs no device.
. "$(dirname "$0")/lib.sh"
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
[ -f "$APK" ] || { row MF-1 FAIL "APK missing: $APK"; exit 1; }
echo "head $HEAD_SHA | APK sha256 $(sha256sum < "$APK" | cut -c1-64) (built in this job)"
SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}
AAPT2=$(ls "$SDK"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
if [ -z "$AAPT2" ] || [ ! -x "$AAPT2" ]; then
  row MF-1 FAIL "no aapt2 under $SDK/build-tools"
  exit 1
fi
echo "$(stamp) aapt2: $AAPT2"
"$AAPT2" dump xmltree --file AndroidManifest.xml "$APK" > "$OUT/manifest-tree.txt" 2>&1
python3 "$HERE/manifest_components.py" "$OUT/manifest-tree.txt" > "$OUT/manifest-components.txt"
echo "$(stamp) manifest-components.txt:"
cat "$OUT/manifest-components.txt"
N=$(grep -cE "^(activity|activity-alias|service|provider|receiver) " "$OUT/manifest-components.txt")
if [ "$N" -gt 0 ]; then
  row MF-1 PASS "the merged manifest: $N components, the queries and permissions listed (manifest-components.txt)"
else
  row MF-1 FAIL "no component parsed from the manifest (the control: the app's own activity must show)"
fi
