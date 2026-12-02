#!/usr/bin/env bash
# #166 (a keyboard focus comes fully into view above the add sheet's pinned
# Add bar, with 8 dp around it), kind=debug, zone UTC. Keys through `input
# keyevent`; the places from the accessibility dump (focus_box.py): the Worth
# it chip (add-feel-worth), the bottom of the list that holds it (where the
# pinned bar starts), Add's top (add-submit).
#   KF-1  Tab down the sheet until Worth it has the focus: the chip's bottom
#         plus 8 dp sits above both the list's bottom and Add (the ring whole)
#   KF-1r (UX: the deciding row) Tab to Add, then Shift+Tab back to Worth it
#         (the keyboard closed, every item built): its ring clear of the bar
#   KF-1h the control: the same Tab walk with no soft keyboard
#         (show_ime_with_hard_keyboard 0), as with a hardware keyboard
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
# The hardware keyboard's device, for Shift+Tab as real key events:
# `input keycombination` didn't hold Shift (run 46796108984); sendevent did
# (run 46802231297, backwards through Home)
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
shift_tab(){
  if [ -n "$KBD" ]; then
    A shell "sendevent $KBD 1 42 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 0; sendevent $KBD 0 0 0; sendevent $KBD 1 42 0; sendevent $KBD 0 0 0"
  else
    A shell input keycombination KEYCODE_SHIFT_LEFT KEYCODE_TAB
  fi
}
focus_of(){ echo "$1" | sed -n 's/^focused=\([^ ]*\).*/\1/p'; }
echo "$(stamp) the hardware keyboard device: '${KBD:-none found}'"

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

# KF-1r (UX: the deciding row): in the same sheet, Tab on to Add (the
# keyboard closes once the note loses the focus, and every item is built),
# then Shift+Tab back: Worth it reached by the keyboard, its ring clear
if [ "$(focus_of "$B")" != add-feel-worth ]; then
  for t in $(seq 1 30); do
    B=$(box "kf1r-to-add$t"); case "$B" in "focused=add-submit "*) break ;; esac
    A shell input keyevent KEYCODE_TAB; sleep 1
  done
fi
echo "$(stamp) KF-1r from: $B"
R="none"; RSEEN=""
for t in $(seq 1 12); do
  shift_tab; sleep 1
  R=$(box "kf1r-st$t"); RSEEN="$RSEEN $(focus_of "$R")"
  case "$R" in "focused=add-feel-worth "*) break ;; esac
done
echo "$(stamp) KF-1r after $t Shift+Tab(s): $R; the focus went:$RSEEN"
A shell screencap -p "/sdcard/166r.png" && A pull /sdcard/166r.png "$OUT/shots/166-kf1r-worth-focused.png" >/dev/null 2>&1
case "$R" in
  "focused=add-feel-worth "*"clear=1"*) row KF-1r PASS "Shift+Tab ($t) back from Add to Worth it: the chip and 8 dp around it above the pinned bar and Add ($R; the focus went:$RSEEN; shot 166-kf1r-worth-focused)" ;;
  "focused=add-feel-worth "*) row KF-1r FAIL "Shift+Tab to Worth it, its ring not clear of the pinned bar: $R" ;;
  *) row KF-1r FAIL "Shift+Tab back from Add never reached Worth it in 12 presses; the focus went:$RSEEN" ;;
esac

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
# Disabling the input methods doesn't hold: Android brings the default back
# (runs 46793909129, 46796108984). This emulator does have a hardware
# keyboard ("AT Translated Set 2 keyboard"), and the soft keyboard shows
# beside it only because "show the on-screen keyboard with a physical one"
# is on here; a phone with a keyboard attached has it off by default. So here
# it's turned off (show_ime_with_hard_keyboard 0) and put back after; whether
# a keyboard still shows at the note is logged, and a control that didn't
# hold is INFO, not a verdict.
SHOW_IME=$(A shell settings get secure show_ime_with_hard_keyboard | tr -d '\r')
A shell settings put secure show_ime_with_hard_keyboard 0
imestate(){ A shell dumpsys input_method 2>/dev/null | tr -d '\r' | grep -oE '(mInputShown|mCurMethodId|mCurId)=[^ ]*' | sort -u | tr '\n' ' '; }
echo "$(stamp) KF-1h show_ime_with_hard_keyboard was '$SHOW_IME', now '$(A shell settings get secure show_ime_with_hard_keyboard | tr -d '\r')'; $(imestate)"
A shell am force-stop "$P"
if MF_NAME=166h-1h mf flows/pb1/166h_sheet.yaml; then
  B="none"; SEEN=""; ATNOTE=""
  for t in $(seq 1 30); do
    A shell input keyevent KEYCODE_TAB; sleep 1
    B=$(box "kf1h-tab$t"); F=$(echo "$B" | sed -n 's/^focused=\([^ ]*\).*/\1/p'); SEEN="$SEEN $F"
    [ "$F" = add-note ] && [ -z "$ATNOTE" ] && ATNOTE="$(imestate) submit_top=$(echo "$B" | sed -n 's/.*submit_top=\([0-9]*\).*/\1/p')"
    case "$B" in "focused=add-feel-worth "*) break ;; esac
  done
  echo "$(stamp) KF-1h after $t Tab(s): $B; the focus went:$SEEN; at the note: $ATNOTE"
  A shell screencap -p "/sdcard/166h.png" && A pull /sdcard/166h.png "$OUT/shots/166-kf1h-worth-focused.png" >/dev/null 2>&1
  case "$B" in
    "focused=add-feel-worth "*"clear=1"*) row KF-1h PASS "no soft keyboard (at the note: $ATNOTE): Tab ($t) to Worth it, the chip and 8 dp around it above the pinned bar and Add ($B; shot 166-kf1h-worth-focused)" ;;
    "focused=add-feel-worth "*) row KF-1h FAIL "no soft keyboard: Worth it focused, its ring not clear of the pinned bar: $B" ;;
    *) case "$ATNOTE" in
         "") row KF-1h INFO "the walk never reached the note (not on the sheet?); the focus went:$SEEN" ;;
         *mInputShown=true*|*submit_top=1[0-9][0-9][0-9]\ *|*submit_top=1[0-9][0-9][0-9]) row KF-1h INFO "the control didn't hold: a keyboard still showed at the note ($ATNOTE); the focus went:$SEEN" ;;
         *) row KF-1h FAIL "no soft keyboard (at the note: $ATNOTE): Tab never reached Worth it in 30 presses; the focus went:$SEEN" ;;
       esac ;;
  esac
else
  row KF-1h FAIL "flow 166h (the sheet, no soft keyboard)"
fi
[ -n "$SHOW_IME" ] && [ "$SHOW_IME" != null ] && A shell settings put secure show_ime_with_hard_keyboard "$SHOW_IME" >/dev/null 2>&1
