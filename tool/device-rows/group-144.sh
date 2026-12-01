#!/usr/bin/env bash
# #144: a goal reached outranks every milestone of the same Add. The first
# save reaches the goal "Bike": Home says "You reached Bike!" at once, and the
# first-save milestone never shows, then or after a relaunch.
#   GL-1  flow 21_goal_reached_once (strict since #144 landed; was flow 144a)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/21_goal_reached_once.yaml; then
  row GL-1 PASS "the first save reaches Bike: the celebration once; Home's pig delighted with 'You reached Bike!' at once, no first-save line; after a relaunch the same, no second celebration"
else
  row GL-1 FAIL "flow 21_goal_reached_once (the step is in its log)"
fi
