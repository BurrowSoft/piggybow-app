#!/usr/bin/env bash
# #180 (Timeline's month calendar, Plus), zone UTC. CAL_MODE (set by the
# wrappers) says which build this is: free (kind=plus-rows: Plus in the
# build, nothing owned) or plus (kind=plus-owned: Plus on).
#   CAL-1 (free) the calendar toggle opens Plus's paywall; back, still the list
#   CAL-2 (plus) the toggle shows the month calendar: the month, today's cell
#   CAL-3 (plus) today's cell tapped: the day's sheet, over the tabs (no tab
#         in the accessibility tree while it's up: the sheet is on the root
#         navigator, above the tabs' shell)
#   CAL-4 (plus) Back closes the sheet onto the calendar; the toggle goes
#         back to the list
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
MODE=${CAL_MODE:-free}
dump(){ A shell uiautomator dump /sdcard/180.xml >/dev/null 2>&1; A pull /sdcard/180.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/180.xml; }

MF_NAME=180e mf flows/pb1/180e_entry.yaml || { row CAL-0 FAIL "flow 180e (a spend, then Timeline's toggle)"; exit 1; }

if [ "$MODE" = free ]; then
  if MF_NAME=180f mf flows/pb1/180f_paywall.yaml; then row CAL-1 PASS "free: the calendar toggle opened Plus's paywall (shot 180-paywall); back, still the list"
  else row CAL-1 FAIL "flow 180f (the paywall, or the list after it)"; fi
  exit 0
fi

if MF_NAME=180c mf flows/pb1/180c_calendar.yaml; then row CAL-2 PASS "Plus: the toggle showed the month calendar, no paywall (shot 180-calendar)"
else row CAL-2 FAIL "flow 180c (the calendar)"; exit 1; fi

DAY=$(A shell date +%F | tr -d '\r')
if MF_NAME=180d mf flows/pb1/180d_day.yaml -e DAY="$DAY"; then
  dump cal3
  TABS=$(grep -oE 'resource-id="tab-(home|timeline|summary|me)"' "$OUT/cal3.xml" | sort -u | tr '\n' ' ')
  # no pass by not looking: the day's sheet itself in the same dump first
  if ! grep -q 'resource-id="cal-day-sheet"' "$OUT/cal3.xml"; then row CAL-3 FAIL "no day's sheet in the dump (cal3): 'no tabs' couldn't be read on it"
  elif [ -z "$TABS" ]; then row CAL-3 PASS "today ($DAY) tapped: the day's sheet (in the dump), over the tabs (none in the tree while it's up; shot 180-day-sheet)"
  else row CAL-3 FAIL "the day's sheet up, but the tabs are still in the tree: $TABS (under the sheet, not covered?)"; fi
else row CAL-3 FAIL "flow 180d (today's cell cal-day-$DAY, or its sheet)"; fi

if MF_NAME=180b mf flows/pb1/180b_back.yaml; then row CAL-4 PASS "Back closed the sheet onto the calendar; the toggle went back to the list"
else row CAL-4 FAIL "flow 180b"; fi
