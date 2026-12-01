#!/usr/bin/env bash
# #122 Year in review on its post-merge head, staging debug, the year fixtures
# (each freezes the app's clock at noon UTC+7 on its day; the phone's own date,
# in its zone, must be that day: set here by root, zone Asia/Bangkok):
#   YR-A0  flow 122f: YEAR_FULL's journal, then a plain launch on the real
#          clock (no fixture): the card shows
#   YR-B   flow 122a on YEAR_FULL (1 Dec 2026): every card and its number;
#          Back; Done; Not now hides the card, Me keeps the row
#   YR-D   flow 122b on YEAR_FULL: the share card, amounts hidden, then shown;
#          Send opens the share sheet
#   YR-B2  flow 122c: YEAR_NOGOAL (Trip 15%) and YEAR_TIE (no worth card)
#   YR-C   flow 122d on YEAR_NINE (1 Dec 2026): no card, no row
#   YR-A1  flow 122e on YEAR_JAN (10 Jan 2026): the card reviews 2025
#   YR-A2  flow 122d on YEAR_JAN16 (16 Jan 2026): no card, no row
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

day(){ # day <MMDD> <YYYY>: noon in UTC+7 on that day (05:00 UTC), zone Asia/Bangkok, by root
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  A shell settings put global auto_time 0
  A shell settings put global auto_time_zone 0
  A shell setprop persist.sys.timezone Asia/Bangkok
  A shell date -u "${1}0500${2}.00" >/dev/null
  A shell am force-stop "$P"
  sleep 20   # the clock jump stalls the launcher: let its ANR dialog come up now, where the launch subflow dismisses it
  echo "$(stamp) device: $(A shell date | tr -d '\r') | zone $(A shell getprop persist.sys.timezone | tr -d '\r')"
}
run_row(){ # run_row <row> <flow> <pass text> [maestro -e args…]
  local r=$1 f=$2 t=$3; shift 3
  if MF_NAME="$r-${f%.yaml}" mf "flows/pb1/$f" "$@"; then row "$r" PASS "$t"; else row "$r" FAIL "flow ${f%.yaml} (the step is in its log)"; fi
}

day 1201 2026
run_row YR-A0 122f_year_realclock.yaml "YEAR_FULL's journal, then a plain launch on the phone's own clock (1 Dec 2026, noon Bangkok): Home shows 'Your 2026 with Pip'"
run_row YR-B 122a_year_full.yaml "YEAR_FULL: 'Your 2026 with Pip' opens the review; 40 things on 40 days; \$500.00 put aside; Food & drinks with 6; a goal reached (Bike); October calmest; thanks, 2027; Back and Done work; Not now hides the card, Me keeps 'Your year in review'"
run_row YR-D 122b_year_share.yaml "YEAR_FULL: the share card '2026 with Pip' with amounts hidden; Show amounts shows \$500.00; Send opens the share sheet"
run_row YR-B2 122c_year_variants.yaml "YEAR_NOGOAL: 'Trip is 15% of the way.' in place of the goals card; YEAR_TIE: no worth card"
run_row YR-C 122d_year_absent.yaml "YEAR_NINE (9 entries): no card on Home, no row in Me" -e FIXTURE=YEAR_NINE
day 0110 2026
run_row YR-A1 122e_year_jan.yaml "YEAR_JAN on 10 January 2026: the card reviews 2025, 'Your 2025 with your pig', 12 things"
day 0116 2026
run_row YR-A2 122d_year_absent.yaml "YEAR_JAN16 on 16 January 2026: no card on Home, no row in Me" -e FIXTURE=YEAR_JAN16
