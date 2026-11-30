#!/usr/bin/env bash
# #123 (26 Undo, 29 note suggestions, 34 haptics) on its head, staging debug:
#   UD-1 flow 10 (#123's own): delete → "Deleted." with Undo → Undo brings the
#        entry back as it was; delete again, no Undo → gone after the 5 s
#   NS-1 flow 123a: "Co" in Food → the three Food notes, newest first, at most
#        3; nothing at 1 character; a tap fills the note
#   NS-2 flow 123a: editing an entry never suggests its own note
#   HP-1 a save → a new vibration from the app in dumpsys vibrator_manager
#   HP-2 touch feedback off in Settings → a save adds none (the setting is
#        put back after)
# Haptics are read as the count of the app's lines in vibrator_manager's
# history; HP-1 is HP-2's control (if HP-1 sees nothing, HP-2 proves nothing).
. "$(dirname "$0")/lib.sh"
guard_emulator
HFE0=$(A shell settings get system haptic_feedback_enabled | tr -d "\r")
HFI0=$(A shell settings get system haptic_feedback_intensity | tr -d "\r")
put_back(){
  [ "$HFE0" = null ] && A shell settings delete system haptic_feedback_enabled >/dev/null 2>&1 || A shell settings put system haptic_feedback_enabled "$HFE0" >/dev/null 2>&1
  [ "$HFI0" = null ] && A shell settings delete system haptic_feedback_intensity >/dev/null 2>&1 || A shell settings put system haptic_feedback_intensity "$HFI0" >/dev/null 2>&1
}
cleanup(){
  put_back
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

# UD-1's question: the app keeps Undo up while Android reports touch
# exploration (TalkBack). What does this emulator report under Maestro?
{ echo "accessibility_enabled=$(A shell settings get secure accessibility_enabled | tr -d "\r")"
  echo "touch_exploration_enabled=$(A shell settings get secure touch_exploration_enabled | tr -d "\r")"
  echo "enabled_accessibility_services=$(A shell settings get secure enabled_accessibility_services | tr -d "\r")"
  A shell dumpsys accessibility | tr -d "\r" | grep -iE "touchExploration|isTouchExplorationEnabled|Bound services|installed" | head -20
} > "$OUT/a11y-state.txt" 2>&1
echo "$(stamp) accessibility state:"; cat "$OUT/a11y-state.txt"

if mf flows/pb1/10_journal_loop.yaml; then
  row UD-1 PASS "flow 10 (#123's): delete → 'Deleted.' with Undo → Undo brings it back as it was (8.75); delete again with no Undo → gone after the 5 s"
else
  row UD-1 FAIL "flow 10 (#123's)"
fi

if mf flows/pb1/123a_note_suggestions.yaml; then
  row NS-1 PASS "flow 123a: nothing at 'C'; at 'Co' in Food: 'Coffee with Mai', 'Cookies', 'Coffee beans' (newest first), no 4th ('Coach fare' is Transport's); a tap fills the note"
  row NS-2 PASS "flow 123a: editing 'Coffee with Mai' with 'Coffee' typed: never its own note, 'Coffee beans' offered"
else
  row NS-1 FAIL "flow 123a (NS-1 and NS-2 share it; the step is in its log)"
fi

vib(){ # vib <label>: the app's vibrations that actually ran (status: finished), kept as evidence; prints the count
  # (with touch feedback off, the system still records the attempt, as status: ignored_for_settings)
  A shell dumpsys vibrator_manager | tr -d '\r' | grep -F "$APP_ID" > "$OUT/vib-$1.txt" || true
  grep -c 'status: finished' "$OUT/vib-$1.txt" || true
}
put_back
v0=$(vib before)
mf flows/pb1/11_add_save_no_goal.yaml || true
v1=$(vib after-save)
echo "$(stamp) vibrations from $APP_ID: before $v0, after a save $v1"
if [ "$v1" -gt "$v0" ]; then
  row HP-1 PASS "a save added $((v1 - v0)) vibration line(s) from the app (vib-before.txt, vib-after-save.txt)"
  # Android 13+: "Touch feedback" is its intensity; the old flag is kept off too
A shell settings put system haptic_feedback_enabled 0
A shell settings put system haptic_feedback_intensity 0
  mf flows/pb1/11_add_save_no_goal.yaml || true
  v2=$(vib after-save-off)
  put_back
  if [ "$v2" -eq "$v1" ]; then
    row HP-2 PASS "touch feedback off: a save added no vibration ($v1 → $v2); the setting put back"
  else
    row HP-2 FAIL "touch feedback off, yet a save made $((v2 - v1)) vibration(s) that ran (status: finished)"
  fi
else
  row HP-1 FAIL "a save added no vibration line from the app ($v0 → $v1): either none was made, or this image's history doesn't record it (vib-*.txt)"
  row HP-2 INFO "not run: HP-1 saw nothing, so no control"
fi
