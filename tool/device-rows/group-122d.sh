#!/usr/bin/env bash
# #122, the share row alone (YR-D2): run 46567000754's YR-D shot showed the
# button busy, not Android's share sheet, so this waits for the sheet itself.
#   YR-D2  flow 122b on YEAR_FULL (1 Dec 2026): amounts hidden, then shown;
#          Send → Android's share sheet (the intent resolver) on screen
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell settings put global auto_time_zone 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0
A shell settings put global auto_time_zone 0
A shell setprop persist.sys.timezone Asia/Bangkok
A shell date -u "120105002026.00" >/dev/null
A shell am force-stop "$P"
sleep 20   # the clock jump stalls the launcher: let its ANR dialog come up now, where the launch subflow dismisses it
echo "$(stamp) device: $(A shell date | tr -d '\r') | zone $(A shell getprop persist.sys.timezone | tr -d '\r')"

if MF_NAME=YR-D2-122b_year_share mf flows/pb1/122b_year_share.yaml; then
  row YR-D2 PASS "YEAR_FULL: the share card '2026 with Pip' with amounts hidden; Show amounts shows \$500.00; Send puts Android's share sheet on screen"
else
  row YR-D2 FAIL "flow 122b (the step is in its log)"
fi
