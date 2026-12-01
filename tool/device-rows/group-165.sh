#!/usr/bin/env bash
# #165 (the wait list: its screens, Home's card, what was let go), kind=debug,
# zone Asia/Bangkok, the clock moved day by day by root (as group-122; each
# jump, then a relaunch with the journal kept, flow 137a, which dismisses the
# launcher's ANR dialog).
#   WL-1  1 Dec: Me → Wait list → Add something: Headphones, about 80, wait
#         1 day; its row "Asks tomorrow"
#   WL-2  the same day: no Still want it? card on Home
#   WL-3  2 Dec: the card names Headphones; Let it go → "Let go. $80.00 not
#         spent."; the card goes; Summary's month: "Wants you let go: $80.00"
#   WL-4  Shoes, 50, 1 day; 3 Dec: Yes, add it → the Add sheet on a spend
#         of 50 with the note Shoes; Add → Timeline has it
#   WL-5  Book, 20, 1 day; 4 Dec: Ask me tomorrow → no card that day; 5 Dec:
#         the card again; let go: Summary adds up to $100.00
#   WL-6  Bike bell, 15, wait 7 days: its row "Asks on …"; 6 Dec: no card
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

day(){ # day <MMDD> <YYYY>: noon in UTC+7 on that day, zone Asia/Bangkok, by root
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  A shell settings put global auto_time 0
  A shell settings put global auto_time_zone 0
  A shell setprop persist.sys.timezone Asia/Bangkok
  A shell date -u "${1}0500${2}.00" >/dev/null
  A shell am force-stop "$P"
  sleep 20
  echo "$(stamp) device: $(A shell date | tr -d '\r')"
}
next_day(){ day "$1" 2026; MF_NAME="165-relaunch-$1" mf flows/pb1/137a_relaunch.yaml; }
add_want(){ MF_NAME="165a-$1" mf flows/pb1/165a_add_want.yaml -e NAME="$1" -e AMOUNT="$2" -e DAYS="$3" -e ASKS="$4"; }

day 1201 2026
if ! MF_NAME=150s-165 mf flows/pb1/150s_home.yaml; then row WL-0 FAIL "the start"; exit 1; fi

# WL-1, WL-2
if add_want Headphones 80 1 "Asks tomorrow"; then row WL-1 PASS "Headphones, about 80, wait 1 day: its row reads 'Asks tomorrow' (shot 165-list-Headphones)"; else row WL-1 FAIL "flow 165a (Headphones)"; fi
if MF_NAME=165n-1201 mf flows/pb1/165n_no_card.yaml; then row WL-2 PASS "the day it was added: no Still want it? card"; else row WL-2 FAIL "a card on the day it was added"; fi

# WL-3
if next_day 1202 && MF_NAME=165h-Headphones mf flows/pb1/165h_home_card.yaml -e NAME=Headphones \
   && MF_NAME=165l-Headphones mf flows/pb1/165l_let_go.yaml -e NAME=Headphones \
        -e 'LETGO_RX=(?s).*Let go\. \$80\.00 not spent\..*' -e 'SUM_RX=(?s).*Wants you let go: \$80\.00.*'; then
  row WL-3 PASS "the next day the card asks about Headphones; Let it go: 'Let go. \$80.00 not spent.', the card gone; Summary's month 'Wants you let go: \$80.00' (shots 165-*)"
else
  row WL-3 FAIL "the card, Let it go or Summary (the step is in the flows' logs)"
fi

# WL-4
if add_want Shoes 50 1 "Asks tomorrow" && next_day 1203 && MF_NAME=165h-Shoes mf flows/pb1/165h_home_card.yaml -e NAME=Shoes \
   && mf flows/pb1/165y_yes.yaml -e NAME=Shoes -e AMOUNT=50; then
  row WL-4 PASS "Yes, add it: the Add sheet on a spend of 50 with the note Shoes; Add put it on Timeline (shot 165-yes-sheet)"
else
  row WL-4 FAIL "Shoes: the card, Yes or the sheet (the step is in the flows' logs)"
fi

# WL-5
if add_want Book 20 1 "Asks tomorrow" && next_day 1204 && MF_NAME=165h-Book mf flows/pb1/165h_home_card.yaml -e NAME=Book \
   && mf flows/pb1/165t_later.yaml && next_day 1205 && MF_NAME=165h-Book-2 mf flows/pb1/165h_home_card.yaml -e NAME=Book \
   && MF_NAME=165l-Book mf flows/pb1/165l_let_go.yaml -e NAME=Book \
        -e 'LETGO_RX=(?s).*Let go\. \$20\.00 not spent\..*' -e 'SUM_RX=(?s).*Wants you let go: \$100\.00.*'; then
  row WL-5 PASS "Book: Ask me tomorrow took the card away that day; the next day it asked again; let go, Summary's month adds up to 'Wants you let go: \$100.00'"
else
  row WL-5 FAIL "Book: the card, Ask me tomorrow, or the next day (the step is in the flows' logs)"
fi

# WL-6
if add_want "Bike bell" 15 7 "Asks on " && next_day 1206 && MF_NAME=165n-1206 mf flows/pb1/165n_no_card.yaml; then
  row WL-6 PASS "Bike bell, wait 7 days: its row reads 'Asks on …'; the next day no card for it"
else
  row WL-6 FAIL "Bike bell (7 days): the row or the next day (the step is in the flows' logs)"
fi
