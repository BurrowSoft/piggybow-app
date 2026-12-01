#!/usr/bin/env bash
# The 6c smoke's flow 21 alone (goal reached once), after its update for #124:
# a gentle milestone reached in this visit takes the pig's line until the app
# goes to the background, so the goal's own line is checked after a relaunch.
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
  row 6C-21 PASS "flow 21_goal_reached_once: the celebration once; Home's pig delighted with the first-save milestone line this visit; after a relaunch 'You reached Bike!' and no second celebration"
else
  row 6C-21 FAIL "flow 21_goal_reached_once (the step is in its log)"
fi
