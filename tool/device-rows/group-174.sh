#!/usr/bin/env bash
# #174 (gentle challenges: the page, Home's line), kind=debug, zone UTC,
# English (a fresh install). Rows from UX's list:
#   CH-1  Me → Gentle challenges → Start on "Note 7 days": its progress reads
#         "0 of 7 days", Stop is offered, the other challenges say "One at a
#         time" (flow 174s)
#   CH-2  a spend noted: Home's line reads "Your challenge: 1 of 7 days", and
#         the page "1 of 7 days" (flow 174n)
#   CH-3  Stop is one tap with no message: Start is back with no other tap,
#         and the screen right after holds no question, Undo or "stopped"
#         line (flow 174x, then the dump)
#   CH-4  Home has no challenge line after Stop (flow 174h)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

dump(){ A shell uiautomator dump /sdcard/174.xml >/dev/null 2>&1; A pull /sdcard/174.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/174.xml; }
texts(){ grep -oE '(text|content-desc)="[^"]+"' "$OUT/$1.xml" | sed -E 's/^[a-z-]+="//; s/"$//' | sort -u; }

if MF_NAME=174s mf flows/pb1/174s_start.yaml; then
  row CH-1 PASS "Start on Note 7 days: '0 of 7 days', Stop offered, No-spend weekend says One at a time (shot 174-started)"
else
  row CH-1 FAIL "flow 174s (the step is in its log)"; exit 1
fi

if MF_NAME=174n mf flows/pb1/174n_note.yaml; then
  row CH-2 PASS "a spend noted: Home 'Your challenge: 1 of 7 days', the page '1 of 7 days' (shots 174-home-line, 174-page-1)"
else
  row CH-2 FAIL "flow 174n (the step is in its log)"
fi

if MF_NAME=174x mf flows/pb1/174x_stop.yaml; then
  dump ch3-after; snap ch3-after
  ASK=$(texts ch3-after | grep -iE '\?|undo|stopped|are you sure|keep going' | tr '\n' '|')
  if [ -z "$ASK" ]; then
    row CH-3 PASS "one tap on Stop this challenge: Start back with no other tap; no question, Undo or message on the screen after (shot ch3-after)"
  else
    row CH-3 FAIL "after Stop the screen holds: $ASK (shot ch3-after)"
  fi
else
  row CH-3 FAIL "flow 174x: Start didn't come back within 5 s of one tap on Stop (a confirmation in between?)"
fi

if MF_NAME=174h mf flows/pb1/174h_home.yaml; then
  row CH-4 PASS "Home after Stop: no challenge line"
else
  row CH-4 FAIL "flow 174h (Home's challenge line still there, or the way back)"
fi
