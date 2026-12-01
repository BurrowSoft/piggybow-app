#!/usr/bin/env bash
# #145: Sentry's start-up provider removed from the Android manifest. On the
# store build (kind=prod-release):
#   SP-1  the installed package no longer declares SentryPerformanceProvider
#         (dumpsys package; the other providers listed as the control)
#   then r1-net-backup unchanged: R1 (the store build sends nothing, with the control)
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "$KIND" = prod-release ] || { echo "$(stamp) STOP: dispatch with kind=prod-release (kind is $KIND)"; exit 7; }
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  echo "$(stamp) ===== r1-net-backup: exit ${R1RC:-not run} ====="
  [ "${R1RC:-1}" = 0 ] || FAILS=$((FAILS + 1))
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

A shell dumpsys package "$P" | tr -d '\r' > "$OUT/145-dumpsys-package.txt"
# The providers the installed package declares (the control: there must be
# some, or the absence below proves nothing), and any Sentry one among them.
sed -n '/ContentProvider Authorities:/,/^[A-Za-z]/p' "$OUT/145-dumpsys-package.txt" | grep -o '[A-Za-z0-9_.]*/[A-Za-z0-9_.$]*' | sort -u > "$OUT/145-providers.txt"
providers=$(wc -l < "$OUT/145-providers.txt" | tr -d ' ')
echo "$(stamp) providers declared ($providers):"; sed 's/^/  /' "$OUT/145-providers.txt"
perf=$(grep -c "SentryPerformanceProvider" "$OUT/145-dumpsys-package.txt" || true)
if [ "$providers" -eq 0 ]; then
  row SP-1 FAIL "the control failed: no provider listed at all, so an absence proves nothing (145-dumpsys-package.txt)"
elif [ "$perf" = 0 ]; then
  row SP-1 PASS "no SentryPerformanceProvider in the installed package; $providers other providers listed (145-providers.txt)"
else
  row SP-1 FAIL "SentryPerformanceProvider is still declared ($perf lines in 145-dumpsys-package.txt)"
fi
echo "$(stamp) ===== r1-net-backup ====="
R1RC=0; bash "$HERE/r1-net-backup.sh" || R1RC=$?
