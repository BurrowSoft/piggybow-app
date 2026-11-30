#!/usr/bin/env bash
# #123's UD-1 diagnostic (for Dev 2), staging debug:
#   DG-1 flow 123c: one delete, no Undo: does "Deleted." close within 15 s?
#   DG-2 flow 10 (#123's), for the contrast: delete → Undo → delete
# Each failure keeps Maestro's logs/ and the hierarchy (the Undo node's
# enabled/clickable state tells a fresh snack from a stuck one).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
echo "$(stamp) touch_exploration_enabled=$(A shell settings get secure touch_exploration_enabled | tr -d '\r') animator_duration_scale=$(A shell settings get global animator_duration_scale | tr -d '\r') transition_animation_scale=$(A shell settings get global transition_animation_scale | tr -d '\r') window_animation_scale=$(A shell settings get global window_animation_scale | tr -d '\r')"

if mf flows/pb1/123c_lone_delete.yaml; then
  row DG-1 PASS "flow 123c: a lone delete, no Undo: 'Deleted.' closed by itself within 15 s"
else
  row DG-1 FAIL "flow 123c: a lone delete, no Undo: 'Deleted.' still up after 15 s"
fi
if mf flows/pb1/10_journal_loop.yaml; then
  row DG-2 PASS "flow 10: delete → Undo → delete: the second 'Deleted.' closed"
else
  row DG-2 FAIL "flow 10: delete → Undo → delete: the second 'Deleted.' still up after 15 s"
fi
