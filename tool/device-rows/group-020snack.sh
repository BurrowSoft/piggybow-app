#!/usr/bin/env bash
# Do 0.2.0's snacks close by themselves with animations at 0 (Android's
# "Remove animations"; this emulator runs that way)? One flow, two rows:
#   SN-1 "Added" (no action), 15 s
#   SN-2 "Added again for today" with Undo (0.2.0's only snack with an
#        action), 15 s
# A shot of each before and after; the failure's hierarchy shows whether the
# snack is still drawn.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
echo "$(stamp) touch_exploration_enabled=$(A shell settings get secure touch_exploration_enabled | tr -d '\r') animator_duration_scale=$(A shell settings get global animator_duration_scale | tr -d '\r') transition_animation_scale=$(A shell settings get global transition_animation_scale | tr -d '\r') window_animation_scale=$(A shell settings get global window_animation_scale | tr -d '\r')"

if mf flows/pb1/020a_snacks_close.yaml; then
  row SN-1 PASS "flow 020a: 'Added' closed by itself within 15 s (animations at 0)"
else
  row SN-1 FAIL "flow 020a: 'Added' still up after 15 s (animations at 0; shots 020-added-*)"
fi
if mf flows/pb1/020b_snack_again_closes.yaml; then
  row SN-2 PASS "flow 020b: 'Added again for today' with Undo closed by itself within 15 s (animations at 0)"
else
  row SN-2 FAIL "flow 020b: 'Added again for today' with Undo still up after 15 s (animations at 0; shots 020-again-*)"
fi
