#!/usr/bin/env bash
# #125 (28 round-up saves) on its head, staging debug:
#   RU-1 flow 125a: the switch on, a goal: $12.40 → "Round up and save $0.60
#        toward Bike?" → Save → a $0.60 save on Timeline
#   RU-2 flow 125a: $12.00 → no offer
#   RU-3 flow 125a: the switch off → $12.40, no offer
#   RU-4 flow 125b: home JPY, ¥437 → ¥63; home KRW, ₩4,350 → ₩650, each saved
# Device-free in #125's own tests (not repeated here): every currency pinned;
# abroad, the home amount rounds up in the home currency; the switch carried by
# a backup and restored; a schema-2 file still restores.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if mf flows/pb1/125a_round_up_usd.yaml; then
  row RU-1 PASS "flow 125a: \$12.40 → 'Round up and save \$0.60 toward Bike?' → Save → a \$0.60 save on Timeline"
  row RU-2 PASS "flow 125a: \$12.00 → no offer"
  row RU-3 PASS "flow 125a: the switch off → \$12.40, no offer"
else
  row RU-1 FAIL "flow 125a (RU-1..3 share it; the step is in its log)"
fi

ok=1
MF_NAME=125b-JPY mf flows/pb1/125b_round_up_currency.yaml -e CUR=JPY -e GOAL=10000 -e SPEND=437 -e 'EXPECT=¥ ?63\b' || ok=0
MF_NAME=125b-KRW mf flows/pb1/125b_round_up_currency.yaml -e CUR=KRW -e GOAL=1000000 -e SPEND=4350 -e 'EXPECT=₩ ?650\b' || ok=0
if [ "$ok" = 1 ]; then
  row RU-4 PASS "flow 125b: home JPY ¥437 → ¥63 offered and saved; home KRW ₩4,350 → ₩650 offered and saved"
else
  row RU-4 FAIL "flow 125b (JPY or KRW; the run names which)"
fi
