#!/usr/bin/env bash
# #143 (F-DA-1): after Delete everything, Welcome offers the phone's currency
# again, as a fresh install does, not US dollar. Piggybow's per-app language
# is set to th-TH (cleared first: clearing drops it), so its region is TH.
#   DA-1  flow 143a: Thai baht on the first Welcome, and again after Delete everything
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

A shell pm clear "$P" >/dev/null
A shell cmd locale set-app-locales "$P" --locales th-TH
echo "$(stamp) per-app language: $(A shell cmd locale get-app-locales "$P" | tr -d '\r')"
if mf flows/pb1/143a_currency_after_delete.yaml; then
  row DA-1 PASS "region TH: Welcome offers Thai baht; after onboarding and Delete everything, Thai baht again (not US dollar)"
else
  row DA-1 FAIL "flow 143a (the step is in its log)"
fi
