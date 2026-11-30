#!/usr/bin/env bash
# NS-2b (#123's follow-up): note suggestions while editing, typed with real
# key input (`input text` through the keyboard), not Maestro's inputText.
#   NS-2b   Edit "Coffee with Mai" → clear the note → type "Coffee": the chips
#           offer "Coffee beans", never the entry's own note
#   NS-2b+1 one more character ("Coffee "): the chips still offer it
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if ! mf flows/pb1/123d_edit_note_focus.yaml; then
  row NS-2b FAIL "flow 123d: couldn't open the edit sheet with its note focused"; exit 1
fi
# Clear the note with key events, then type with real key input
A shell input keyevent KEYCODE_MOVE_END
for _ in $(seq 1 24); do A shell input keyevent KEYCODE_DEL; done
A shell input text Coffee
sleep 2
if MF_NAME=123e-coffee mf flows/pb1/123e_edit_chips.yaml -e 'TYPED=Coffee' -e SHOT=123e-coffee; then
  row NS-2b PASS "edit sheet, 'Coffee' typed with real key input: 'Coffee beans' offered, the entry's own 'Coffee with Mai' never"
else
  row NS-2b FAIL "edit sheet, 'Coffee' typed with real key input: the chips not as expected (shot 123e-coffee)"
fi
A shell input keyevent KEYCODE_SPACE
sleep 2
if MF_NAME=123e-coffee-space mf flows/pb1/123e_edit_chips.yaml -e 'TYPED=Coffee ?' -e SHOT=123e-coffee-space; then
  row NS-2b+1 PASS "one more character ('Coffee '): 'Coffee beans' still offered, the own note never"
else
  row NS-2b+1 FAIL "one more character ('Coffee '): the chips not as expected (shot 123e-coffee-space)"
fi
