#!/usr/bin/env bash
# #137's paths the journal already had: forgetting a deleted entry is now
# awaited (Undo, the snack closing) and Add again's Undo calls it too.
#   137-10  flow 10, the journal loop (add, edit, delete, Undo)
#   137-76  flow 76, Add again (the copy; Undo removes only the copy)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/10_journal_loop.yaml; then
  row 137-10 PASS "flow 10: add a spend, Timeline, edit it, delete it, Undo brings it back"
else
  row 137-10 FAIL "flow 10 (the step is in its log)"
fi
if mf flows/pb1/76_add_again.yaml; then
  row 137-76 PASS "flow 76: Add again today from a long-press and from the edit sheet's menu; Undo removes only the copy"
else
  row 137-76 FAIL "flow 76 (the step is in its log)"
fi
