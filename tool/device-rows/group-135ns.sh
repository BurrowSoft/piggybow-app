#!/usr/bin/env bash
# #135's post-merge head (F-NS-1: the note chips scroll into view), the short
# run UX asked for, staging debug:
#   NS-1   flow 123a: adding, "Co" in Food → the three Food notes, newest
#          first, at most 3; a tap fills the note
#   NS-2   flow 123a: editing, "Coffee" typed → never the entry's own note
#   then group-ns2b.sh unchanged (NS-2b, NS-2b+1: editing, real key input)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/123a_note_suggestions.yaml; then
  row NS-1 PASS "flow 123a: nothing at 'C'; at 'Co' in Food: 'Coffee with Mai', 'Cookies', 'Coffee beans' (newest first), no 4th; a tap fills the note"
  row NS-2 PASS "flow 123a: editing 'Coffee with Mai' with 'Coffee' typed: 'Coffee beans' offered, never its own note"
else
  row NS-1 FAIL "flow 123a (NS-1 and NS-2 share it; the step is in its log)"
fi
echo "$(stamp) ===== group-ns2b ====="
bash "$HERE/group-ns2b.sh" || FAILS=$((FAILS + 1))
