#!/usr/bin/env bash
# #248 (F-PINPAD-A11Y: each PIN key's own node carries its tap for a screen
# reader; in the lock's wait the digits and OK say they're off, Delete works).
# kind=debug, zone UTC, and upgrade_from = a master sha before #248: that
# APK is PP-0's control, built in the same job.
# What these rows read is Android's accessibility tree (uiautomator dumps),
# which is what TalkBack reads: a key with a tap action is clickable="true".
# It shows the action is there, not that TalkBack presses it: that is the
# phone rows' job, by hand on a real phone.
#   PP-0 master's APK, the lock screen after a cold start: every key
#        clickable=false (the bug). Anything else: STOP, no other row runs,
#        because PP-1 would have no teeth.
#   PP-1 the head's APK, the same screen: all 12 keys clickable=true,
#        enabled=true, labelled "0".."9", "Delete", "OK".
#   PP-2 the lock screen in the wait (5 wrong): digits and OK clickable=false,
#        enabled=false; Delete clickable=true, enabled=true. After the wait:
#        as PP-1 again.
#   PP-3 Change PIN's pad: as PP-1 on its first step, as PP-2 in its wait
#        (5 wrong current PINs) and after it.
#   PP-4 the taps still work: 1357 on the lock screen opens the app (after
#        PP-2's wait); on Change PIN after its wait, 1357 then 2468 twice
#        gives "PIN changed.".
# Every key's clickable / enabled / content-desc is logged verbatim from each
# dump (pad_keys.sh), and the dumps are kept (pp*.xml).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # PP-0..PP-4
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"
PK="$(dirname "$0")/pad_keys.sh"
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/pp.xml >/dev/null 2>&1; A pull /sdcard/pp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/pp.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
keys(){ # keys <dump name> <master|on|wait>: the dump, then pad_keys on it, its lines logged
  dump "$1" || { echo "$(stamp) $1: no dump"; return 1; }
  echo "$(stamp) $1 ($2):"; "$PK" "$OUT/$1.xml" "$2" | sed 's/^/    /'; return "${PIPESTATUS[0]}"
}

# PP-0 needs master's APK in this run: without it there is no control.
if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for PP-0's control. STOP"
  row PP-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)

# PP-0: master shows the bug
if MF_NAME=pp-lock-0 mf flows/pb1/pp_lock_shown.yaml && keys pp0 master; then
  row PP-0 PASS "master's APK: all 12 keys clickable=false, enabled=true (the bug, as the control needs; dump pp0.xml)"
else
  row PP-0 FAIL "master's APK didn't show every key clickable=false (or the flow/dump failed): STOP, no other row (dump pp0.xml)"
  exit 1
fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# PP-1: the head on the lock screen
if MF_NAME=pp-lock-1 mf flows/pb1/pp_lock_shown.yaml && keys pp1 on; then
  row PP-1 PASS "the head's APK, the lock screen: all 12 keys clickable=true, enabled=true, labelled 0..9, Delete, OK (dump pp1.xml)"
else row PP-1 FAIL "the lock screen's keys (dump pp1.xml, the lines above)"; fi

# PP-2: the lock screen in the wait, then after it
pp2=""
if MF_NAME=pp-wait-lock mf flows/pb1/pp_wait.yaml; then
  keys pp2-wait wait || pp2="$pp2 in the wait (pp2-wait.xml);"
  if MF_NAME=pp-after-lock mf flows/pb1/pp_after.yaml; then keys pp2-after on || pp2="$pp2 after the wait (pp2-after.xml);"
  else pp2="$pp2 the wait not over (flow pp_after);"; fi
else pp2="$pp2 5 wrong PINs (flow pp_wait);"; fi
if [ -z "$pp2" ]; then row PP-2 PASS "the lock screen's wait: digits and OK clickable=false, enabled=false; Delete clickable=true, enabled=true; after it all 12 on again (dumps pp2-wait, pp2-after)"
else row PP-2 FAIL "$pp2"; fi

# PP-4, part 1: the lock screen's taps (the pad is counting again after PP-2)
pp4=""
MF_NAME=pp-unlock mf flows/pb1/pp_unlock.yaml || pp4="$pp4 1357 on the lock screen (flow pp_unlock);"

# PP-3: Change PIN's pad (needs the app unlocked: PP-4 part 1)
pp3=""
if [ -z "$pp4" ] && MF_NAME=pp-change mf flows/pb1/pp_change_open.yaml; then
  keys pp3 on || pp3="$pp3 on its first step (pp3.xml);"
  if MF_NAME=pp-wait-change mf flows/pb1/pp_wait.yaml; then
    keys pp3-wait wait || pp3="$pp3 in its wait (pp3-wait.xml);"
    if MF_NAME=pp-after-change mf flows/pb1/pp_after.yaml; then keys pp3-after on || pp3="$pp3 after its wait (pp3-after.xml);"
    else pp3="$pp3 its wait not over (flow pp_after);"; fi
  else pp3="$pp3 5 wrong current PINs (flow pp_wait);"; fi
else pp3="$pp3 Change PIN not opened (flow pp_change_open, or PP-4's unlock failed);"; fi
if [ -z "$pp3" ]; then row PP-3 PASS "Change PIN's pad: all 12 on at its first step; in its wait digits and OK off, Delete on; after it all 12 on (dumps pp3, pp3-wait, pp3-after)"
else row PP-3 FAIL "$pp3"; fi

# PP-4, part 2: Change PIN's taps after its wait
if [ -z "$pp3" ]; then MF_NAME=pp-change-done mf flows/pb1/pp_change_done.yaml || pp4="$pp4 1357 then 2468 twice on Change PIN (flow pp_change_done);"
else pp4="$pp4 Change PIN's part not reached (PP-3);"; fi
if [ -z "$pp4" ]; then row PP-4 PASS "the taps still work: 1357 opened the app from the lock screen after its wait; on Change PIN after its wait, 1357 then 2468 twice: 'PIN changed.'"
else row PP-4 FAIL "$pp4"; fi
