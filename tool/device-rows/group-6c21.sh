#!/usr/bin/env bash
# The 6c smoke's flow 21 alone (goal reached once). Since #144, the goal
# reached outranks the first-save milestone of the same Add: Home says
# "You reached Bike!" at once and after a relaunch, never the first-save line.
#   6C-21  flow 21_goal_reached_once
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/21_goal_reached_once.yaml; then
  row 6C-21 PASS "flow 21_goal_reached_once: the celebration once; Home's pig delighted with 'You reached Bike!' at once and no first-save line; the same after a relaunch, with no second celebration"
else
  row 6C-21 FAIL "flow 21_goal_reached_once (the step is in its log)"
fi
