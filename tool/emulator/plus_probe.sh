#!/usr/bin/env bash
# The Plus probe: on the CI emulator, where run.sh calls it for kind
# plus-probe; or, with INSTALLED_FROM_PLAY=1, on a real phone where Play
# installed the app. Does the app stay up once Play Billing starts, with the
# store build's permissions (INTERNET for pig tips, no ACCESS_NETWORK_STATE)? Play
# Billing's logging library schedules its uploads with JobScheduler and a
# network constraint, which Android 14 may refuse without
# ACCESS_NETWORK_STATE (a SecurityException), and it uploads from the app's
# own process. The probe installs the app, starts it (Plus starts Play
# Billing at launch), waits, then says whether the app is still up, what was
# logged, and how many bytes the app's own uid received and sent meanwhile
# (net_bytes.sh: data, not a pass or fail).
#
# env: APK (a staging profile build with PLUS_ENABLED and the release
#      manifest overlay), APP_DIR (the app's checkout), OUT (the evidence
#      folder), SERIAL, APP_ID; PROBE_WAIT (seconds, default 120).
#
# INSTALLED_FROM_PLAY=1: the app is already installed from Play on a real
# phone, and is never installed or removed here. Instead of APK it needs:
#   EXPECT_VERSION_CODE  the build's versionCode
#   EXPECT_CERT_SHA256   Play's app-signing certificate (Play Console > App
#                        integrity), never the upload key; colons and case
#                        don't matter
#   APKSIGNER            the Android SDK's apksigner
# It checks that Play installed the app, its versionCode and its signing
# certificate, then probes as below. Its evidence stays in OUT; it prints
# counts and tags only.
# Exit: 0 the app stayed up; 1 it crashed or died; 3 inconclusive (Play
# Billing never showed up in the log); 7 the build or the image isn't the
# one to probe; 8 a set-up step failed; 9 reading the result failed.
set -Eeuo pipefail
PLAY=${INSTALLED_FROM_PLAY:-}
if [ -n "$PLAY" ] && [ "$PLAY" != 1 ]; then
  echo "STOP: INSTALLED_FROM_PLAY is 1 or unset"; exit 8
fi
if [ "$PLAY" = 1 ]; then
  need="APP_DIR OUT SERIAL APP_ID EXPECT_VERSION_CODE EXPECT_CERT_SHA256 APKSIGNER"
else
  need="APK APP_DIR OUT SERIAL APP_ID"
fi
for v in $need; do
  [ -n "${!v:-}" ] || { echo "STOP: $v is not set"; exit 8; }
done
if [ "$PLAY" = 1 ]; then
  [[ "$EXPECT_VERSION_CODE" =~ ^[0-9]+$ ]] || { echo "STOP: EXPECT_VERSION_CODE isn't a number"; exit 8; }
  want_cert=$(printf '%s' "$EXPECT_CERT_SHA256" | tr -d ': ' | tr 'A-F' 'a-f')
  [[ "$want_cert" =~ ^[0-9a-f]{64}$ ]] || { echo "STOP: EXPECT_CERT_SHA256 isn't a SHA-256 digest"; exit 8; }
  [ -f "$APKSIGNER" ] || { echo "STOP: APKSIGNER isn't a file"; exit 8; }
fi
# On a runner, its own temp folder; on a PC, a new one.
RUNNER_TEMP=${RUNNER_TEMP:-$(mktemp -d)}
WAIT=${PROBE_WAIT:-120}
A() { adb -s "$SERIAL" "$@"; }
# A failed set-up command (an install, a pull, adb itself) is never read as
# "the app died".
trap 'echo "STOP: a set-up step failed (line $LINENO)"; exit 8' ERR

if [ "$PLAY" = 1 ]; then
  # Installed from Play, never by this script: nothing is installed or
  # removed. Play installed it, it's the expected versionCode, and it's
  # signed with Play's app-signing certificate (never the upload key).
  installer=$(A shell pm list packages -i "$APP_ID" | tr -d '\r' \
    | sed -n "s/^package:$APP_ID  *installer=//p")
  if [ "$installer" != com.android.vending ]; then
    echo "STOP: $APP_ID wasn't installed by Play (installer: ${installer:-none})"; exit 7
  fi
  code=$(A shell dumpsys package "$APP_ID" | tr -d '\r' \
    | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)
  if [ "$code" != "$EXPECT_VERSION_CODE" ]; then
    echo "STOP: versionCode ${code:-none}, not $EXPECT_VERSION_CODE"; exit 7
  fi
  path=$(A shell pm path "$APP_ID" | tr -d '\r' | sed -n 's/^package:\(.*base\.apk\)$/\1/p' | head -1)
  A pull "$path" "$RUNNER_TEMP/installed.apk" >/dev/null
  cert=$("$APKSIGNER" verify --print-certs "$RUNNER_TEMP/installed.apk" | tr -d '\r' \
    | sed -n 's/^Signer #1 certificate SHA-256 digest: //p' | tr -d ': ' | tr 'A-F' 'a-f')
  rm -f "$RUNNER_TEMP/installed.apk"
  if [ "$cert" != "$want_cert" ]; then
    echo "STOP: not signed with Play's app-signing certificate"; exit 7
  fi
  echo "installed from Play: versionCode $code, Play's app-signing certificate"
else
  # The APK built in this job, installed, and the installed copy checked
  # byte for byte against it.
  built=$(sha256sum < "$APK" | cut -c1-64)
  A uninstall "$APP_ID" >/dev/null 2>&1 || true
  A install "$APK" | tail -1
  path=$(A shell pm path "$APP_ID" | tr -d '\r' | sed -n '1s/^package://p')
  A pull "$path" "$RUNNER_TEMP/installed.apk" >/dev/null
  installed=$(sha256sum < "$RUNNER_TEMP/installed.apk" | cut -c1-64)
  rm -f "$RUNNER_TEMP/installed.apk"
  if [ "$installed" != "$built" ]; then
    echo "STOP: the installed APK ($installed) isn't the one built ($built)"; exit 8
  fi
  echo "installed = built ($installed)"
fi

# What's under test: exactly the store build's permissions
# (android/expected-permissions.txt, the release list), the app's own
# permission named for this package. Read whole, then searched.
pkg=$(A shell dumpsys package "$APP_ID" | tr -d '\r')
awk '/requested permissions:/ { on = 1; next }
     on && /:/ { exit }
     on && NF { sub(/,$/, "", $1); print $1 }' <<< "$pkg" | sort -u > "$OUT/permissions.txt"
sed "s/^com\.burrowsoft\.piggybow\./$APP_ID./" "$APP_DIR/android/expected-permissions.txt" \
  | sort -u > "$RUNNER_TEMP/expected.txt"
echo "== $APP_ID: requested permissions"; cat "$OUT/permissions.txt"
if ! diff -u "$RUNNER_TEMP/expected.txt" "$OUT/permissions.txt"; then
  echo "STOP: the permissions aren't the store build's"; exit 7
fi
# Play Billing talks to the Play Store app: this image must have it.
store=$(A shell pm path com.android.vending | tr -d '\r' || true)
if [ -z "$store" ]; then echo "STOP: no Play Store app on this image"; exit 7; fi

# The app's own network use before it starts, for the bytes Play Billing sends.
NET="$(dirname "$0")/net_bytes.sh"
net_before=$(bash "$NET" "$SERIAL" "$APP_ID" "$OUT/probe-netstats-before.txt")
echo "before: $net_before"

if [ "$PLAY" = 1 ]; then
  # A real phone: its log is never cleared, and only this app's lines ever
  # leave it. The phone's own time before the launch bounds every read.
  # adb joins its arguments with spaces and the phone's shell splits them
  # again: each command goes whole, quoted, as one argument.
  since=$(A shell "date '+%m-%d %H:%M:%S.000'" | tr -d '\r')
  [[ "$since" =~ ^[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}\.000$ ]] || {
    echo "STOP: the phone's time isn't readable"; exit 8
  }
else
  A logcat -c
fi
A shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 > /dev/null
echo "started $APP_ID; watching for $WAIT s"
sleep "$WAIT"

trap 'echo "STOP: reading the result failed (line $LINENO)"; exit 9' ERR
pid=$(A shell pidof "$APP_ID" | tr -d '\r' || true)
if [ "$PLAY" = 1 ]; then
  # Filtered on the phone: the app's own process (--pid, Play Billing and
  # its logging library's tags included, never another app's), and the
  # crash buffer's lines naming this package. Nothing else is read.
  : > "$OUT/probe-logcat.txt"
  if [[ "$pid" =~ ^[0-9]+$ ]]; then
    A shell "logcat -d -v threadtime -T '$since' --pid=$pid" | tr -d '\r' > "$OUT/probe-logcat.txt"
  else
    # Never skipped silently: the crash buffer below covers its end.
    echo "app not running at read time: no --pid read (its crash lines, if any, are next)"
  fi
  A shell "logcat -d -b crash -v threadtime -T '$since' | grep -A30 -F 'Process: $APP_ID, ' || true" \
    | tr -d '\r' > "$OUT/probe-crash.txt"
  crashes=$(grep -cF "Process: $APP_ID, " "$OUT/probe-crash.txt" || true)
  # The app's own jobs only, filtered on the phone.
  A shell "dumpsys jobscheduler | grep -A6 -F '$APP_ID' || true" | tr -d '\r' > "$OUT/probe-jobs.txt"
  [ -s "$OUT/probe-jobs.txt" ] || echo "no job of $APP_ID" > "$OUT/probe-jobs.txt"
else
  A logcat -d -v threadtime > "$RUNNER_TEMP/logcat.txt"
  # The evidence is only the lines about the app, Play Billing and its
  # logging library, never the whole log.
  grep -E "$APP_ID|BillingClient|BillingLogger|TRuntime|JobInfoScheduler|SecurityException|FATAL EXCEPTION|ACCESS_NETWORK_STATE" \
    "$RUNNER_TEMP/logcat.txt" > "$OUT/probe-logcat.txt" || true
  crashes=$(grep -A3 'FATAL EXCEPTION' "$RUNNER_TEMP/logcat.txt" | grep -cF "Process: $APP_ID" || true)
  rm -f "$RUNNER_TEMP/logcat.txt"
  jobs=$(A shell dumpsys jobscheduler | tr -d '\r')
  grep -A6 -F "$APP_ID" <<< "$jobs" > "$OUT/probe-jobs.txt" || echo "no job of $APP_ID" > "$OUT/probe-jobs.txt"
fi
# The network, by the app's own uid: whatever Play Billing's logger sends
# from the app's process counts here, and no other app's.
net_after=$(bash "$NET" "$SERIAL" "$APP_ID" "$OUT/probe-netstats-after.txt")

security=$(grep -c 'SecurityException' "$OUT/probe-logcat.txt" || true)
billing=$(grep -cE 'BillingClient|BillingLogger' "$OUT/probe-logcat.txt" || true)
echo "app up: ${pid:-no} | crashes: $crashes | SecurityException lines: $security | Play Billing lines: $billing"
if [ "$PLAY" = 1 ]; then
  # A real phone's jobs and lines stay in OUT: counts only here.
  echo "== $APP_ID's jobs: $(grep -c 'JOB #' "$OUT/probe-jobs.txt" || true) (in $OUT/probe-jobs.txt)"
else
  echo "== $APP_ID's jobs"; cat "$OUT/probe-jobs.txt"
fi
echo "== $APP_ID's network: before $net_before | after $net_after"
if [ -z "$pid" ] || [ "$crashes" != 0 ]; then
  echo "PROBE: the app did not stay up"; exit 1
fi
if [ "$billing" = 0 ]; then
  echo "PROBE: inconclusive, Play Billing never showed up in the log"; exit 3
fi
echo "PROBE: the app stayed up with Play Billing started"
