#!/usr/bin/env bash
# #79 (iPhone first) on Android: the shared paths it touches, besides backup
# (pr87 runs those): the launch, the journal loop and the lock with its PIN.
#   79-00  flow 00_smoke_launch
#   79-10  flow 10_journal_loop
#   79-42  flow 42_lock_pin
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

for f in 00_smoke_launch 10_journal_loop 42_lock_pin; do
  if mf "flows/pb1/$f.yaml"; then row "79-${f%%_*}" PASS "flow $f"; else row "79-${f%%_*}" FAIL "flow $f (the step is in its log)"; fi
done
