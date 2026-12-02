#!/usr/bin/env bash
# #166 (a keyboard focus comes fully into view above the add sheet's pinned
# Add bar, with 8 dp around it), kind=debug, zone UTC. Keys through `input
# keyevent`; the places from the accessibility dump (focus_box.py): the Worth
# it chip (add-feel-worth), the bottom of the list that holds it (where the
# pinned bar starts), Add's top (add-submit).
#   KF-1  Tab down the sheet until Worth it has the focus: the chip's bottom
#         plus 8 dp sits above both the list's bottom and Add (the ring whole)
#   KF-1h the control: the same Tab walk with no soft keyboard (input methods
#         disabled), as with a hardware keyboard
#   KF-2  the touch control: Worth it brought just into view by a scroll,
#         then tapped by touch: nothing on the sheet moves (the chip's own
#         top the same before and after)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

DPI=$(A shell wm density | tr -d '\r' | grep -oE '[0-9]+' | tail -1)
box(){ # box <tag>
  A shell uiautomator dump /sdcard/166.xml >/dev/null 2>&1
  A pull /sdcard/166.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/166.xml
  python3 "$HERE/focus_box.py" "$OUT/$1.xml" "$DPI" 2>&1
}

# KF-1
if MF_NAME=166s-1 mf flows/pb1/166s_sheet.yaml; then
  B="none"
  for t in $(seq 1 30); do
    A shell input keyevent KEYCODE_TAB; sleep 1
    B=$(box "kf1-tab$t"); case "$B" in "focused=add-feel-worth "*) break ;; esac
  done
  echo "$(stamp) KF-1 after $t Tab(s): $B"
  A shell screencap -p "/sdcard/166.png" && A pull /sdcard/166.png "$OUT/shots/166-kf1-worth-focused.png" >/dev/null 2>&1
  case "$B" in
    "focused=add-feel-worth "*"clear=1"*) row KF-1 PASS "Tab ($t) to Worth it: the chip and 8 dp around it above the pinned bar and Add ($B; shot 166-kf1-worth-focused)" ;;
    "focused=add-feel-worth "*) row KF-1 FAIL "Worth it focused, but its ring not clear of the pinned bar: $B (shot 166-kf1-worth-focused)" ;;
    *) row KF-1 FAIL "Tab never reached Worth it in 30 presses: $B" ;;
  esac
else
  row KF-1 FAIL "flow 166s (the sheet)"
fi

# KF-2
if MF_NAME=166s-2 mf flows/pb1/166s_sheet.yaml && mf flows/pb1/166t_touch.yaml; then
  B0=$(box kf2-before); echo "$(stamp) KF-2 before the tap: $B0"
  C=$(printf '%s' "$B0" | sed -n 's/.* chip=\([0-9]*\),\([0-9]*\),\([0-9]*\),\([0-9]*\) .*/\1 \2 \3 \4/p')
  set -- $C
  if [ -n "$C" ]; then
    A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); sleep 2
    B1=$(box kf2-after); echo "$(stamp) KF-2 after the tap: $B1"
    Y0=$2; Y1=$(printf '%s' "$B1" | sed -n 's/.* chip=[0-9]*,\([0-9]*\),.*/\1/p')
    if [ -n "$Y1" ] && [ "$Y0" = "$Y1" ]; then
      row KF-2 PASS "a touch on Worth it scrolled nothing: the chip's top $Y0 before and after ($B1)"
    else
      row KF-2 FAIL "a touch on Worth it moved the sheet: the chip's top $Y0 → ${Y1:-gone}"
    fi
  else
    row KF-2 FAIL "Worth it not found before the tap: $B0"
  fi
else
  row KF-2 FAIL "flows 166s/166t (the sheet)"
fi

# KF-1h (the control for KF-1): no on-screen keyboard, as with a hardware
# keyboard connected (Android then keeps the soft keyboard hidden by default).
# This emulator's keys come from `input keyevent`, which isn't a hardware
# keyboard, so focusing the note opens the soft keyboard; with it up the
# sheet is short, and the items under the note aren't built (KF-1's dumps).
# Here every input method is disabled on this throwaway emulator, then the
# same Tab walk; they're enabled again after.
IMES=$(A shell ime list -s 2>/dev/null | tr -d '\r')
for i in $IMES; do A shell ime disable "$i" >/dev/null 2>&1; done
echo "$(stamp) KF-1h input methods disabled: $(echo $IMES); enabled now: '$(A shell ime list -s 2>/dev/null | tr -d '\r' | tr '\n' ' ')'"
A shell am force-stop "$P"
if MF_NAME=166s-1h mf flows/pb1/166s_sheet.yaml; then
  B="none"; SEEN=""
  for t in $(seq 1 30); do
    A shell input keyevent KEYCODE_TAB; sleep 1
    B=$(box "kf1h-tab$t"); SEEN="$SEEN $(echo "$B" | sed -n 's/^focused=\([^ ]*\).*/\1/p')"
    case "$B" in "focused=add-feel-worth "*) break ;; esac
  done
  echo "$(stamp) KF-1h after $t Tab(s): $B; the focus went:$SEEN"
  A shell screencap -p "/sdcard/166h.png" && A pull /sdcard/166h.png "$OUT/shots/166-kf1h-worth-focused.png" >/dev/null 2>&1
  case "$B" in
    "focused=add-feel-worth "*"clear=1"*) row KF-1h PASS "no soft keyboard: Tab ($t) to Worth it, the chip and 8 dp around it above the pinned bar and Add ($B; shot 166-kf1h-worth-focused)" ;;
    "focused=add-feel-worth "*) row KF-1h FAIL "no soft keyboard: Worth it focused, its ring not clear of the pinned bar: $B" ;;
    *) row KF-1h FAIL "no soft keyboard: Tab never reached Worth it in 30 presses: $B; the focus went:$SEEN" ;;
  esac
else
  row KF-1h FAIL "flow 166s (the sheet, no input method)"
fi
for i in $IMES; do A shell ime enable "$i" >/dev/null 2>&1; done
[ -n "$IMES" ] && A shell ime set "$(echo $IMES | awk '{print $1}')" >/dev/null 2>&1
