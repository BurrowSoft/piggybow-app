#!/usr/bin/env bash
# #124 NT-0 alone: at 17:30 (zone UTC, by root) on a day with no entries,
# no "Nothing today" button (flow 124a).
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "$KIND" = debug ] || [ "$KIND" = plus-owned ] || { echo "$(stamp) STOP: kind debug or plus-owned (kind is $KIND)"; exit 7; }
finish_extra(){ A shell settings put global auto_time 1 >/dev/null 2>&1; }
cleanup(){
  finish_extra
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

at(){ # at <hhmm>: today's date, that time, zone UTC, by root
  local d
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  A shell settings put global auto_time 0
  A shell settings put global auto_time_zone 0
  A shell setprop persist.sys.timezone UTC
  d=$(date -u +%Y-%m-%d)
  A shell date -u "${d:5:2}${d:8:2}${1}${d:0:4}.00" >/dev/null
  echo "$(stamp) device clock: $(A shell date -u | tr -d '\r')"
}
at 1730   # well before 18:00: the fresh launch and onboarding take over a minute
if mf flows/pb1/124a_before_six.yaml; then
  row NT-0 PASS "flow 124a: 17:30 with no entries: no 'Nothing today' button"
else
  row NT-0 FAIL "flow 124a: at 17:30 (shot 124a-1759)"
fi
