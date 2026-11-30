#!/usr/bin/env bash
# #124 (27 Nothing today, 31 milestones, 7 the pig at its moments) on its
# post-merge head, staging debug, zone UTC, the device clock by root:
#   NT-0   17:30, no entries: no "Nothing today" button (flow 124a)
#   NT-1   18:00: the button; a tap → the pig's no-spend line and
#          "Noted: a no-spend day." with Undo (flow 124b)
#   NT-U   Undo clears it: the button is back (flow 124b)
#   NT-2   noted again, then a spend the same day: the mark goes (flow 124b)
#   GM-1   the first save's line; the 10th note's line, once (flow 124c)
# Then two unchanged children: fb1-night.sh (NB-1..3; the night pig changed
# on this branch) and group-ns2b.sh (#123's follow-up, F-NS-1).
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
A shell am force-stop "$APP_ID"
at 1800
if mf flows/pb1/124b_nothing_today.yaml; then
  row NT-1 PASS "flow 124b: 18:00, the button; a tap → 'A no-spend day. Nice and calm.' and 'Noted: a no-spend day.' with Undo"
  row NT-U PASS "flow 124b: Undo clears it, the button is back"
  row NT-2 PASS "flow 124b: noted again, then a spend the same day: the button gone"
else
  row NT-1 FAIL "flow 124b (NT-1, NT-U and NT-2 share it; the step is in its log)"
fi
A shell settings put global auto_time 1 >/dev/null 2>&1
if mf flows/pb1/124c_milestones.yaml; then
  row GM-1 PASS "flow 124c: the first save → 'Your first save. Your rainbow has begun.'; the 10th note → 'Your 10th note. A lovely start.'; not again after a relaunch"
else
  row GM-1 FAIL "flow 124c (the step is in its log)"
fi

rc=0
echo "$(stamp) ===== fb1-night ====="; bash "$HERE/fb1-night.sh" || rc=1
echo "$(stamp) ===== group-ns2b ====="; bash "$HERE/group-ns2b.sh" || rc=1
[ "$rc" = 0 ] || FAILS=$((FAILS + 1))
