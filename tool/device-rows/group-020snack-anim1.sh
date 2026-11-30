#!/usr/bin/env bash
# 0.2.0's "Added again for today" with Undo, with animations ON (animator,
# transition and window scales at 1, as most phones have them; this image
# starts at 0). Does it close by itself, and when?
#   SN-3 at 15 s after it shows: gone?
#   SN-4 at 60 s: gone?
# The scales are put back as they were.
. "$(dirname "$0")/lib.sh"
guard_emulator
S0=$(A shell settings get global animator_duration_scale | tr -d '\r')
S1=$(A shell settings get global transition_animation_scale | tr -d '\r')
S2=$(A shell settings get global window_animation_scale | tr -d '\r')
cleanup(){
  A shell settings put global animator_duration_scale "$S0" >/dev/null 2>&1
  A shell settings put global transition_animation_scale "$S1" >/dev/null 2>&1
  A shell settings put global window_animation_scale "$S2" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A shell settings put global animator_duration_scale 1
A shell settings put global transition_animation_scale 1
A shell settings put global window_animation_scale 1
echo "$(stamp) scales now: animator=$(A shell settings get global animator_duration_scale | tr -d '\r') transition=$(A shell settings get global transition_animation_scale | tr -d '\r') window=$(A shell settings get global window_animation_scale | tr -d '\r') (were $S0 $S1 $S2)"

if ! mf flows/pb1/020c_again_shown.yaml; then
  row SN-3 FAIL "flow 020c: 'Added again for today' never showed (the step in its log)"; exit 1
fi
t0=$(date +%s)
echo "$(stamp) the snack showed"
sleep 15
if MF_NAME=020d-15 mf flows/pb1/020d_again_gone.yaml -e AT=15s; then
  row SN-3 PASS "animations at 1: 'Added again for today' gone by 15 s after it showed ($(( $(date +%s) - t0 )) s)"
  row SN-4 PASS "animations at 1: gone by 60 s (already gone at 15 s)"
  exit 0
fi
row SN-3 FAIL "animations at 1: 'Added again for today' still up 15 s after it showed (shot 020d-at-15s)"
left=$(( 60 - ($(date +%s) - t0) ))
[ "$left" -gt 0 ] && sleep "$left"
if MF_NAME=020d-60 mf flows/pb1/020d_again_gone.yaml -e AT=60s; then
  row SN-4 PASS "animations at 1: gone by 60 s after it showed ($(( $(date +%s) - t0 )) s), not by 15 s"
else
  row SN-4 FAIL "animations at 1: still up 60 s after it showed ($(( $(date +%s) - t0 )) s; shot 020d-at-60s)"
fi
