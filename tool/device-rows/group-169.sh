#!/usr/bin/env bash
# #169 (the iPhone's lock and tips secrets as protected files; the shared
# app_lock.dart changed): no regression on Android, where the store is still
# the keystore. kind=debug, zone UTC.
#   AL-1  flow 42: set the PIN 1357; a cold start asks for it; a wrong PIN
#         shows the error; the right one opens Home
#   AL-2  change it: App lock off, then on with 2468; a cold start refuses
#         1357 with the error and opens with 2468
#   AL-3  remove it: App lock off, Me reads Off; a cold start opens Home
#         with no lock screen
# The iPhone's side (protected files, Keychain no more) isn't testable here.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/42_lock_pin.yaml; then
  row AL-1 PASS "flow 42: the PIN 1357 set; a cold start asks; 2468 shows the wrong-PIN error; 1357 opens Home"
  if mf flows/pb1/169c_change_pin.yaml; then
    row AL-2 PASS "App lock off, then on with 2468: a cold start refused the old 1357 with the error and opened with 2468 (shot 169-old-pin-refused)"
  else
    row AL-2 FAIL "flow 169c (changing the PIN; the step is in its log)"
  fi
  if mf flows/pb1/169r_remove.yaml; then
    row AL-3 PASS "App lock off: Me reads Off, and a cold start opened Home with no lock screen (shot 169-no-lock)"
  else
    row AL-3 FAIL "flow 169r (removing the lock; the step is in its log)"
  fi
else
  row AL-1 FAIL "flow 42 (the step is in its log)"
  row AL-2 FAIL "not reached"; row AL-3 FAIL "not reached"
fi
