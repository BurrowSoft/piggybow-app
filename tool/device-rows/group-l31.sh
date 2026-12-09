#!/usr/bin/env bash
# Backlog L31: on Home at 320 dp wide and font scale 2.0 (en), the reminder
# offer ("A gentle nudge?") at rest, nothing scrolled. Does the + (home-add)
# cover the card's text or buttons, or only the card's empty padding? A
# measurement on master; kind=debug.
#   L31-1  320 dp, x2, a fresh start, the first spend; the Added snack gone by itself; the dump has home-add and the offer
#   L31-2  INFO: home-add's bounds against each of the card's nodes (title, body, yes, no) and the card's edge
#          (its content plus the 16 dp padding), overlaps in dp. Recorded, not counted: the verdict is UX's.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell wm density reset >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

A shell settings put system font_scale 1.0
A shell wm density reset
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x[0-9]*$/\1/p' | tail -1)
case "$W" in ''|*[!0-9]*) row L31-1 FAIL "setup: no screen width from wm size"; exit 1;; esac
D=$(( W * 160 / 320 ))
A shell wm density "$D"
A shell settings put system font_scale 2.0
sleep 3
echo "$(stamp) width ${W} px, density $D (320 dp wide), font scale $(A shell settings get system font_scale | tr -d '\r'), wm density: $(A shell wm density | tr -d '\r' | tr '\n' ' ')"

if ! MF_NAME=l31-home mf flows/pb1/150s_home.yaml; then row L31-1 FAIL "flow 150s (the fresh start to Home)"; exit 1; fi
if ! mf flows/pb1/l31_offer_rest.yaml; then row L31-1 FAIL "flow l31_offer_rest (the first spend, the snack gone; the step is in its log)"; exit 1; fi

X="$OUT/l31-ui.xml"
A shell uiautomator dump /sdcard/l31-ui.xml >/dev/null 2>&1
A pull /sdcard/l31-ui.xml "$X" >/dev/null 2>&1
A shell rm -f /sdcard/l31-ui.xml
snap l31-offer-rest-dump
[ -s "$X" ] || { row L31-1 FAIL "no accessibility dump"; exit 1; }

node(){ tr '>' '\n' < "$X" | grep -F -- "$1" | head -1; }
bnd(){ printf '%s' "$1" | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p'; }
dp(){ echo $(( ($1 * 320 + W / 2) / W )); }

NF=$(node 'resource-id="home-add"');   BF=$(bnd "$NF")
NT=$(node 'A gentle nudge?');           BT=$(bnd "$NT")
NB=$(node 'I can remind you each evening'); BB=$(bnd "$NB")
NY=$(node 'resource-id="home-reminder-yes"'); BY=$(bnd "$NY")
NN=$(node 'resource-id="home-reminder-no"');  BN=$(bnd "$NN")
for v in NF NT NB NY NN; do echo "$(stamp) node $v: ${!v:-none}"; done
if [ -z "$BF" ] || [ -z "$BT" ]; then
  row L31-1 FAIL "the dump lacks home-add (${BF:-none}) or the offer's title (${BT:-none})"
  exit 1
fi
row L31-1 PASS "320 dp (${W} px, density $D), x2, en: Home at rest with the offer; home-add [$BF] px (shot l31-offer-rest, dump l31-ui.xml)"

# overlap <name> <l t r b>: the part of home-add's box it shares, in dp
REPORT=""
overlap(){
  local n=$1; shift
  [ $# -eq 4 ] || { REPORT="$REPORT; $n: not in the dump (off screen)"; return; }
  set -- $BF "$@"
  local x=$(( ($3 < $7 ? $3 : $7) - ($1 > $5 ? $1 : $5) ))
  local y=$(( ($4 < $8 ? $4 : $8) - ($2 > $6 ? $2 : $6) ))
  if [ "$x" -gt 0 ] && [ "$y" -gt 0 ]; then
    REPORT="$REPORT; $n [$5,$6][$7,$8]: OVERLAP $(dp $x) x $(dp $y) dp"
  else
    REPORT="$REPORT; $n [$5,$6][$7,$8]: clear (gap x $(dp $x), y $(dp $y) dp)"
  fi
}
overlap title $BT
overlap body $BB
overlap yes $BY
overlap no $BN
# the card's edge: its content's union, plus the 16 dp padding
P16=$(( 16 * W / 320 ))
set -- $BT $BB $BY $BN
L=$1; T=$2; R=$3; Bo=$4
while [ $# -ge 4 ]; do
  [ "$1" -lt "$L" ] && L=$1; [ "$2" -lt "$T" ] && T=$2
  [ "$3" -gt "$R" ] && R=$3; [ "$4" -gt "$Bo" ] && Bo=$4
  shift 4
done
overlap card $(( L - P16 )) $(( T - P16 )) $(( R + P16 )) $(( Bo + P16 ))
set -- $BF
row L31-2 INFO "home-add [$BF] px, $(dp $(( $4 - $2 ))) dp tall${REPORT} (1 dp = $(( W / 320 )).$(( (W * 10 / 320) % 10 )) px; the card's edge is its content plus 16 dp)"
