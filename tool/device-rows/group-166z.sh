#!/usr/bin/env bash
# #166 demo (low priority, UX): the case #166 fixes, on a device. At 320 dp
# wide (wm size 840x1867 at this density) and text x2, with the on-screen
# keyboard off beside the hardware one, Tab down the add sheet: Worth it
# comes into view from the bottom, where a ring is cut at the pinned bar
# unless 8 dp are kept (#166's RevealFocused). Onboarding runs at the normal
# size and text first (Continue is off-screen at x2).
#   KF-Z  Tab to Worth it at 320 dp, text x2: its bottom plus 8 dp clear of
#         the list's bottom and Add (expected to fail before #166, pass after)
. "$(dirname "$0")/lib.sh"
guard_emulator
SHOW_IME=$(A shell settings get secure show_ime_with_hard_keyboard | tr -d '\r')
cleanup(){
  A shell wm size reset >/dev/null 2>&1
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  [ -n "$SHOW_IME" ] && [ "$SHOW_IME" != null ] && A shell settings put secure show_ime_with_hard_keyboard "$SHOW_IME" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
DPI=$(A shell wm density | tr -d '\r' | grep -oE '[0-9]+' | tail -1)
box(){ A shell uiautomator dump /sdcard/166.xml >/dev/null 2>&1; A pull /sdcard/166.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/166.xml; python3 "$HERE/focus_box.py" "$OUT/$1.xml" "$DPI" 2>&1; }
# Tab as the hardware keyboard's own key events: `input keyevent` moves the focus but never
# puts Flutter in its keyboard highlight mode (no ring, so RevealFocused, which
# acts only in that mode, stays off: runs 46823783155, 46823814857)
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
tab(){ if [ -n "$KBD" ]; then A shell "sendevent $KBD 1 15 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 0; sendevent $KBD 0 0 0"; else A shell input keyevent KEYCODE_TAB; fi; }

A shell settings put secure show_ime_with_hard_keyboard 0
MF_NAME=166z-home mf flows/pb1/150s_home.yaml || { row KF-Z FAIL "the start"; exit 1; }
A shell wm size 840x1867; A shell settings put system font_scale 2.0; sleep 3
echo "$(stamp) the keyboard device ${KBD:-none (input keyevent)}; display $(A shell wm size | tr -d '\r' | tr '\n' ' '), density $DPI, font_scale $(A shell settings get system font_scale | tr -d '\r')"
if MF_NAME=166z-open mf flows/pb1/166o_open.yaml; then
  B="none"; SEEN=""
  for t in $(seq 1 30); do
    tab; sleep 1
    B=$(box "kfz-tab$t"); SEEN="$SEEN $(echo "$B" | sed -n 's/^focused=\([^ ]*\).*/\1/p')"
    case "$B" in "focused=add-feel-worth "*) break ;; esac
  done
  echo "$(stamp) KF-Z after $t Tab(s): $B; the focus went:$SEEN"
  A shell screencap -p /sdcard/166z.png && A pull /sdcard/166z.png "$OUT/shots/166-kfz-worth-focused.png" >/dev/null 2>&1
  case "$B" in
    "focused=add-feel-worth "*"clear=1"*) row KF-Z PASS "320 dp, text x2: Tab ($t) to Worth it, its bottom plus 8 dp clear of the bar and Add ($B; shot 166-kfz-worth-focused)" ;;
    "focused=add-feel-worth "*) row KF-Z FAIL "320 dp, text x2: Worth it focused, its ring not clear of the bar ($B; shot 166-kfz-worth-focused)" ;;
    *) row KF-Z FAIL "Tab never reached Worth it in 30 presses; the focus went:$SEEN" ;;
  esac
else
  row KF-Z FAIL "flow 166o (the sheet at 320 dp, text x2)"
fi
