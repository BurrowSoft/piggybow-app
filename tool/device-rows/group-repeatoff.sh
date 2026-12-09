#!/usr/bin/env bash
# #276 (the off Repeat row heard as unavailable). kind=debug, zone UTC, en-US
# (home currency USD), upgrade_from = a master sha before #276 (the control,
# built in the same job). The Add sheet with a $20 spend in EUR at 1.10: the
# Repeat row is off with "Repeats work in your home currency for now.". The
# script reads add-repeat's own node from a uiautomator dump.
#   RF-0  master's APK: the off row's node reads enabled=true (what #276
#         fixes; seen on the own-category line in #269's RO-0). Else STOP.
#   RF-1  the head: enabled=false, clickable=false, content-desc the three
#         lines "Repeat / Doesn't repeat / Repeats work in your home currency
#         for now."; a tap opens no choices
#   RF-2  the head, back to USD on the same sheet: the same node enabled=true,
#         clickable=true, no home-currency line; a tap opens the choices
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 3   # RF-0..RF-2
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"
OFF="Repeat / Doesn't repeat / Repeats work in your home currency for now."
dumpx(){ rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/rf.xml >/dev/null 2>&1; A pull /sdcard/rf.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/rf.xml; grep -q "<node " "$OUT/$1.xml" 2>/dev/null; }
# node <dump>: sets EN, CL, CD from add-repeat's own node; logs them
node(){
  dumpx "$1" || { EN=NODUMP; CL=NODUMP; CD=NODUMP; echo "$(stamp) $1: no dump"; return 1; }
  EN=$($DIN "$OUT/$1.xml" add-repeat attr:enabled)
  CL=$($DIN "$OUT/$1.xml" add-repeat attr:clickable)
  CD=$($DIN "$OUT/$1.xml" add-repeat attr:content-desc)
  echo "$(stamp) $1: add-repeat enabled=$EN clickable=$CL content-desc='$CD'"
}

if [ -z "${UPGRADE_APK:-}" ]; then
  row RF-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK (UPGRADE_APK)
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1

# RF-0
if MF_NAME=rf0 mf flows/pb1/rf_abroad.yaml && node rf0-node && [ "$EN" = true ]; then
  row RF-0 PASS "master's APK, a \$20 spend in EUR: the Repeat row shows 'Repeats work in your home currency for now.' and its node reads enabled=true (clickable=$CL; dump rf0-node, shot rf-abroad): the control sees what #276 fixes"
else row RF-0 FAIL "control: flow rf_abroad, or master's node not enabled=true (enabled=$EN clickable=$CL). STOP, no other row"; exit 1; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# RF-1
E=""
if MF_NAME=rf1 mf flows/pb1/rf_abroad.yaml; then
  node rf1-node
  [ "$EN" = false ] || E="$E enabled=$EN;"
  [ "$CL" = false ] || E="$E clickable=$CL;"
  [ "$CD" = "$OFF" ] || E="$E content-desc '$CD';"
  MF_NAME=rf1-tap mf flows/pb1/rf_tap_dead.yaml || E="$E a tap opened the choices, or the row changed (flow rf_tap_dead);"
else E="$E up to the off row (flow rf_abroad);"; fi
if [ -z "$E" ]; then row RF-1 PASS "the head, EUR: add-repeat enabled=false, clickable=false, content-desc '$CD'; a tap opened no choices (dump rf1-node)"
else row RF-1 FAIL "$E"; fi

# RF-2 (on the sheet RF-1 left)
E=""
if [ "$FAILS" = 0 ] && MF_NAME=rf2 mf flows/pb1/rf_home_again.yaml; then
  node rf2-node
  [ "$EN" = true ] || E="$E enabled=$EN;"
  [ "$CL" = true ] || E="$E clickable=$CL;"
  case "$CD" in *"home currency"*) E="$E the home-currency line still in '$CD';" ;; esac
  MF_NAME=rf2-tap mf flows/pb1/rf_tap_live.yaml || E="$E a tap didn't open the choices (flow rf_tap_live);"
else E="$E not run: RF-1 failed, or back to USD (flow rf_home_again);"; fi
if [ -z "$E" ]; then row RF-2 PASS "the head, back to USD on the same sheet: add-repeat enabled=true, clickable=true (content-desc '$CD'); a tap opened the choices (dump rf2-node, shot rf-choices)"
else row RF-2 FAIL "$E"; fi
