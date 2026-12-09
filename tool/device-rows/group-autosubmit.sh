#!/usr/bin/env bash
# F-PIN-AUTOSUBMIT: a PIN pad submits on its own when the 4th digit of a v3
# PIN is typed (the first new-PIN entry, and a v2 PIN, still wait for OK).
# kind=debug, zone UTC, upgrade_from = a master sha before the change: that
# APK is AS-0's control and sets AS-9's v2 PIN, built in the same job.
#   AS-0  master's APK: 1357 with no OK leaves the lock screen up, dots 4
#         (the old behaviour). Anything else: STOP.
#   AS-9  the head on top (in place): the v2 PIN set in AS-0 waits for OK
#         once; after a cold start 1357 opens with no OK (now v3)
#   AS-1  the lock screen: 1357 with no OK opens within 3 s
#   AS-2  3 digits: still locked after 3 s, dots 3, no Wrong PIN
#   AS-3  2468 with no OK, 4 times: Wrong PIN, dots 0, no wait; the 5th: the
#         wait; 1357 typed in it ignored; after it 1357 opens
#   AS-4  2,4,6,8,9,9 tapped back to back by adb: Wrong PIN, dots 0 (the two
#         9s, typed during the check, ignored). Dots 2: INFO (the check may
#         have ended first; the widget test owns this)
#   AS-5  Change PIN: the current PIN with no OK → the new-PIN step
#   AS-6  the first new entry waits for OK; the confirm submits on its own;
#         a cold start: 1357 refused, 2468 opens
#   AS-7  a confirm that doesn't match: back to the first entry, nothing saved
#   AS-8  Turn off app lock: 1357 with no OK turns it off; no lock screen after
#   AS-10 the lock screen's tree: the keys clickable (pad_keys on); a hardware
#         keyboard's 1,3,5,7 opens with no Enter
#   AS-11c master's APK (after AS-0): the dots' label is the bare count, "1"
#         then "2" (the control for AS-11)
#   AS-11 the head: the dots' label read whole after 1 and 2 digits typed by
#         adb: the lock screen "N of 4 digits" (en), "N von 4 Ziffern" (de-DE),
#         "1 chiffre sur 4" / "2 chiffres sur 4" (fr-FR); Change PIN's first
#         new-PIN entry "1 digit" / "2 digits" (en); and first, right after the
#         update, the v2 PIN from master (length unknown, 6 circles): "1 digit" /
#         "2 digits", never "of 6"
. "$(dirname "$0")/lib.sh"
guard_emulator
WANT_ROWS=13   # AS-0..AS-10, AS-11c, AS-11; one less when AS-4 is INFO
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want "$WANT_ROWS"
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"
PK="$(dirname "$0")/pad_keys.sh"
adump(){ # adump <tag>: the accessibility tree into $OUT/<tag>.xml (3 tries)
  local k
  for k in 1 2 3; do
    rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/as.xml >/dev/null 2>&1; A pull /sdcard/as.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/as.xml
    grep -q "<node " "$OUT/$1.xml" 2>/dev/null && return 0
    sleep 1
  done
  return 1
}
centre(){ # centre <tag> <resource id>: "x y", or nothing
  perl -e 'local $/; open my $h, "<", $ARGV[0] or exit 1; my $x = <$h>;
    while ($x =~ /<node\s([^>]*?)\/?>/g) { my $a = $1;
      next unless $a =~ /\bresource-id="\Q$ARGV[1]\E"/;
      my @b = $a =~ /bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/ or next;
      printf "%d %d\n", ($b[0] + $b[2]) / 2, ($b[1] + $b[3]) / 2; exit 0 }
    exit 1' "$OUT/$1.xml" "$2"
}
dots(){ $DIN "$OUT/$1.xml" pin-dots attr:content-desc | cut -d" " -f1; }
has_id(){ grep -q "resource-id=\"$2\"" "$OUT/$1.xml" 2>/dev/null; }

if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for AS-0's control. STOP"
  row AS-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1

if MF_NAME=AS-0 mf flows/pb1/as_lock.yaml -e WANT=stay; then
  row AS-0 PASS "master's APK: 1357 with no OK, 3 s later still the lock screen with dots 4; OK then opened (the old behaviour, as the control needs; shot as-stay)"
else
  row AS-0 FAIL "master's APK didn't wait for OK (flow as_lock WANT=stay): STOP, no other row"; exit 1
fi
# AS-11c: the dots' label on master's APK, read whole: the bare count (the
# control AS-11 needs to see a difference). Typed by adb, then deleted, so
# nothing is submitted and AS-9's v2 PIN is untouched.
label(){ $DIN "$OUT/$1.xml" pin-dots attr:content-desc; }
key_tap(){ # key_tap <pad dump tag> <key>: an adb tap on that key's centre
  local xy; xy=$(centre "$1" "pin-key-$2") || return 1; A shell input tap $xy; sleep 1.5; }
lab_read(){ # lab_read <tag> <want after 1 digit> <want after 2>: on a pad with nothing
  # typed: 1 then 3 by adb, the label dumped after each; Delete twice after.
  local t=$1 w1=$2 w2=$3 g1="" g2=""
  adump "$t-pad" || { E11="$E11 $t: no dump;"; return 1; }
  key_tap "$t-pad" 1 && adump "$t-1" && g1=$(label "$t-1")
  key_tap "$t-pad" 3 && adump "$t-2" && g2=$(label "$t-2")
  key_tap "$t-pad" delete; key_tap "$t-pad" delete
  echo "$(stamp) $t: 1 digit '$g1', 2 digits '$g2'"
  L11="$L11 $t '$g1' / '$g2';"
  [ "$g1" = "$w1" ] && [ "$g2" = "$w2" ] || E11="$E11 $t: want '$w1' / '$w2', got '$g1' / '$g2';"
}
E11=""; L11=""
if MF_NAME=as11-m mf flows/pb1/as11_lock.yaml; then lab_read as11-m 1 2; else E11="no lock screen on master (flow as11_lock);"; fi
CTL11=$E11
if [ -z "$E11" ]; then row AS-11c PASS "master's APK, the lock screen: the dots read the bare count,$L11 (dumps as11-m-1, as11-m-2): the control sees the old label"
else row AS-11c FAIL "control:$E11 so AS-11 can't count"; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# AS-11, its first reading: the head on top, the v2 PIN from master still
# saved (before AS-9 makes it v3). Its length isn't known: the dots must read
# "1 digit" / "2 digits", never "of 6". Typed by adb and deleted, nothing
# submitted, so AS-9 still sees the v2 PIN.
E11=""; L11=""
if MF_NAME=as11-v2 mf flows/pb1/as11_lock.yaml; then lab_read as11-v2 "1 digit" "2 digits"; else E11="v2 PIN: no lock screen (flow as11_lock);"; fi
E11V=$E11; L11V=$L11

run_row(){ # run_row <row> <flow> <pass text> <fail text> [maestro args…]
  local r=$1 f=$2 p=$3 x=$4; shift 4
  if MF_NAME="$r" mf "flows/pb1/$f" "$@"; then row "$r" PASS "$p"; else row "$r" FAIL "$x (flow $f; the step is in its log)"; fi
}

run_row AS-9 as9_v2.yaml \
  "the v2 PIN from master's APK, the head on top: 1357 with no OK, 3 s later still locked with dots 4; OK opened; a cold start: 1357 with no OK opened (shots as9-v2-pad, as9-v3-pad: the circles for UX)" \
  "the v2 PIN after the update"
run_row AS-1 as_lock.yaml \
  "the lock screen: 1357 with no OK, the lock screen gone within 3 s, the tabs" \
  "1357 with no OK on the lock screen" -e WANT=open
run_row AS-2 as2_short.yaml \
  "1, 3, 5: 3 s later still the lock screen, dots 3, no Wrong PIN; the 7 then opened" \
  "three digits"
run_row AS-3 as3_wrong.yaml \
  "2468 with no OK, 4 times: each 'Wrong PIN. Try again.', dots 0, no countdown (the 4th still plain, so each counted once); the 5th: the countdown; 1, 3, 5, 7 in it each left the dots at 0, the lock screen up; after it 1357 with no OK opened (shot as-wait)" \
  "a full wrong PIN with no OK"

# AS-4: the digits back to back, in one adb shell (no Maestro between taps)
if MF_NAME=as4-setup mf flows/pb1/as_to_lock.yaml && adump as4-pad; then
  xy=""; miss=""
  for k in 2 4 6 8 9 9; do c=$(centre as4-pad "pin-key-$k") || { miss="$miss $k"; continue; }; xy="$xy input tap $c;"; done
  if [ -n "$miss" ]; then row AS-4 FAIL "keys not found in the pad's dump:$miss (dump as4-pad.xml)"
  else
    t=$(A shell "s=\$(date +%s%N); $xy e=\$(date +%s%N); echo \$(( (e - s) / 1000000 ))" | tr -d '\r')
    echo "$(stamp) AS-4: the 6 taps took ${t} ms on the device (each 'input tap' starts its own process)"
    sleep 3
    if ! adump as4-after; then row AS-4 FAIL "no dump after the taps"
    else
    snap as4-after
    d=$(dots as4-after); wrong=$($DIN "$OUT/as4-after.xml" pin-error text 2>/dev/null)
    echo "$(stamp) AS-4: dots '$d', pin-error '$wrong'"
    # dots 0 is also an untouched pad: the PASS needs the Wrong PIN too
    if ! has_id as4-after lock-screen; then row AS-4 FAIL "the lock screen gone after 2,4,6,8,9,9 (dump as4-after.xml)"
    elif [ "$d" = 0 ] && [[ "$wrong" != *"Wrong PIN. Try again."* ]]; then row AS-4 FAIL "dots 0 but no 'Wrong PIN. Try again.' (pin-error '$wrong'): the taps may not have landed (dump as4-after.xml)"
    elif [ "$d" = 0 ]; then row AS-4 PASS "2,4,6,8,9,9 in ${t} ms: the lock screen, dots 0, pin-error '$wrong': the two 9s typed during the check were ignored (dump as4-after.xml)"
    elif [ "$d" = 2 ]; then WANT_ROWS=$((WANT_ROWS - 1)); row AS-4 INFO "dots 2 after 2,4,6,8,9,9 in ${t} ms: the check may have ended before the 9s landed (adb taps are slow); the widget test owns this"
    else row AS-4 FAIL "dots '$d' after 2,4,6,8,9,9 (want 0, or 2 as INFO) (dump as4-after.xml)"; fi
    fi
  fi
else
  row AS-4 FAIL "no locked pad to tap (flow as_to_lock or the dump)"
fi

if MF_NAME=AS-56 mf flows/pb1/as56_change.yaml; then
  row AS-5 PASS "Change PIN: 1357 with no OK → the new-PIN step ('Choose a 4–6 digit PIN', dots 0)"
  row AS-6 PASS "2468 with no OK: 3 s later still the first entry, dots 4; OK → 'Enter it again'; 2468 with no OK → 'PIN changed.'; a cold start: 1357 'Wrong PIN', 2468 with no OK opened (shot as-changed)"
else
  f=$(grep -l '"status" *: *"FAILED"' "$OUT/maestro/AS-56"/*/commands*.json 2>/dev/null | head -1)
  row AS-5 FAIL "flow as56_change failed; AS-5 holds only if its step passed: read the log ($f)"
  row AS-6 FAIL "flow as56_change failed (the step is in its log)"
fi
run_row AS-7 as7_mismatch.yaml \
  "first 2468 with OK, the confirm 8642 with no OK: 'The PINs don't match', back to 'Choose a 4–6 digit PIN', dots 0; a cold start: 1357 with no OK opened (shot as-mismatch)" \
  "a confirm that doesn't match"
run_row AS-8 as8_off.yaml \
  "Turn off app lock: 1357 with no OK → App lock with the switch off; a cold start: no lock screen" \
  "1357 with no OK on Turn off app lock"

# AS-10: the tree, then a hardware keyboard
if MF_NAME=as10-setup mf flows/pb1/as_to_lock.yaml && adump as10-pad; then
  as10=""
  echo "$(stamp) as10 (on):"; "$PK" "$OUT/as10-pad.xml" on | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ] || as10="$as10 a key not clickable/enabled/labelled (the lines above);"
  A shell input keyevent KEYCODE_1 KEYCODE_3 KEYCODE_5 KEYCODE_7
  sleep 3
  if adump as10-after; then
    snap as10-after
    if has_id as10-after lock-screen; then as10="$as10 the lock screen still up 3 s after 1,3,5,7 on the keyboard (dots '$(dots as10-after)');"
    elif ! grep -qE 'resource-id="(home-pig|tab-me|me-lock-screen)"' "$OUT/as10-after.xml"; then as10="$as10 no lock screen, but no app screen either (home-pig, tab-me, me-lock-screen) after the keys;"; fi
  else as10="$as10 no dump after the keys;"; fi
  if [ -z "$as10" ]; then row AS-10 PASS "the lock screen's tree: all 12 keys clickable=true, enabled=true, labelled (pad_keys on); the keyboard's 1,3,5,7 with no Enter opened the app (dumps as10-pad, as10-after)"
  else row AS-10 FAIL "$as10"; fi
else
  row AS-10 FAIL "no locked pad (flow as_to_lock or the dump)"
fi

# AS-11: the dots' spoken label, read whole (pinDotsOf on the lock screen, a
# v3 PIN of 4: en, de-DE, fr-FR, the language set as LO-10 does; pinDotsCount
# on Change PIN's first new-PIN entry, its length not fixed: en)
E11=$E11V; L11=$L11V   # the v2 reading, after the upgrade
for loc in "en-US|1 of 4 digits|2 of 4 digits" "de-DE|1 von 4 Ziffern|2 von 4 Ziffern" "fr-FR|1 chiffre sur 4|2 chiffres sur 4"; do
  IFS='|' read -r tag w1 w2 <<<"$loc"
  A shell cmd locale set-app-locales "$P" --locales "$tag" >/dev/null 2>&1
  echo "$(stamp) $tag: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"
  if MF_NAME="as11-$tag" mf flows/pb1/as11_lock.yaml; then lab_read "as11-$tag" "$w1" "$w2"; else E11="$E11 $tag: no lock screen (flow as11_lock);"; fi
done
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
if MF_NAME=as11-new mf flows/pb1/as11_newpin.yaml; then lab_read as11-new "1 digit" "2 digits"; else E11="$E11 new PIN: flow as11_newpin;"; fi
if [ -n "$CTL11" ]; then row AS-11 FAIL "the control AS-11c failed ($CTL11); the head read:$L11"
elif [ -z "$E11" ]; then row AS-11 PASS "the dots' spoken label, whole:$L11 (the v2 PIN from master right after the update; the lock screen in en, de, fr; Change PIN's first new-PIN entry in en; dumps as11-*)"
else row AS-11 FAIL "$E11"; fi
