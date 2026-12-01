#!/usr/bin/env bash
# On master after #146: the goal's name is now a heading at the top of the
# goal's detail, so the rest of that screen sits lower. The goal-screen flows
# that run at the real clock; staging debug, zone UTC, no fake_now.
#   GM-21   flow 21 (the goal reached once; the read-only detail)
#   GM-86a  flow 86a (take money out, at font scale 1.0)
#   GM-86b  flow 86b (the take-out refusal at font scale 2.0)
#   GM-93b  flow 93b (a euro save on a goal with a take-out; it taps the
#           "Saved Today" row on the detail with no scroll first)
# Flows 79a–c (target and pace, 79a asserts goal-outlook with no scroll)
# need fake_now: they run in pr60.sh, in a run of their own.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
between_rows(){ # a row starts clean whatever the last one left open
  A shell am force-stop "$P"; A shell input keyevent KEYCODE_HOME; sleep 1
}
install_verify || exit $?
A shell settings put system font_scale 1.0

if mf flows/pb1/21_goal_reached_once.yaml; then
  row GM-21 PASS "flow 21: the celebration once; 'You reached Bike!' at once, never the first-save line; the reached goal's detail read-only; the same line after a relaunch"
else
  row GM-21 FAIL "flow 21 (the step is in its log)"
fi

between_rows
if mf flows/pb1/86a_take_out.yaml; then
  row GM-86a PASS "flow 86a: \$300 of \$200 refused; \$50 taken out on the goal, Timeline and Summary; deleted from the goal: gone again"
else
  row GM-86a FAIL "flow 86a (the step is in its log)"
fi

between_rows
A shell settings put system font_scale 2.0; sleep 2
if mf flows/pb1/86b_take_out_large_text.yaml; then
  row GM-86b PASS "flow 86b: the refusal at font scale 2.0 (shot 86-too-much-x2)"
else
  row GM-86b FAIL "flow 86b (font scale 2.0)"
fi
A shell settings put system font_scale 1.0; sleep 2

between_rows
if mf flows/pb1/93b_euro_save_take_out.yaml; then
  row GM-93b PASS "flow 93b: EUR 100 at 1.10 (\$110), \$50 out (\$60); editing to EUR 10 refused; EUR 120 kept: \$82.00"
else
  row GM-93b FAIL "flow 93b (the step is in its log)"
fi
