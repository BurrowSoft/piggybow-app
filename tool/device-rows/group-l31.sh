#!/usr/bin/env bash
# Backlog L31: on Home at 320 dp wide and font scale 2.0 (en), the reminder
# offer ("A gentle nudge?") at rest, nothing scrolled. Does the + (home-add)
# cover the card's text or buttons, or only the card's empty padding? A
# measurement on master; kind=debug.
#   L31-1  320 dp, x2, a fresh start, the first spend; the Added snack gone by itself; the dump has home-add and the offer
#   L31-2  INFO: home-add's box against the offer's text column, yes, no and the card (from the code's layout),
#          overlaps in dp. Recorded, not counted: the verdict is UX's.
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

# The fresh start at the normal size (at 320 dp and x2, onboarding's Start sits below the
# fold and the launch check can't see it); then 320 dp and x2 with Home up, as group-146
# and group-150 (FS-6) switch them with the app open.
if ! MF_NAME=l31-home mf flows/pb1/150s_home.yaml; then row L31-1 FAIL "flow 150s (the fresh start to Home)"; exit 1; fi
A shell wm density "$D"
A shell settings put system font_scale 2.0
sleep 3
echo "$(stamp) width ${W} px, density $D (320 dp wide), font scale $(A shell settings get system font_scale | tr -d '\r'), wm density: $(A shell wm density | tr -d '\r' | tr '\n' ' ')"
if ! mf flows/pb1/l31_offer_rest.yaml; then row L31-1 FAIL "flow l31_offer_rest (the first spend, the snack gone; the step is in its log)"; exit 1; fi

X="$OUT/l31-ui.xml"
A shell uiautomator dump /sdcard/l31-ui.xml >/dev/null 2>&1
A pull /sdcard/l31-ui.xml "$X" >/dev/null 2>&1
A shell rm -f /sdcard/l31-ui.xml
snap l31-offer-rest-dump
[ -s "$X" ] || { row L31-1 FAIL "no accessibility dump"; exit 1; }

node(){ tr -d '\r\n' < "$X" | tr '>' '\n' | grep -F -- "$1" | head -1; }  # one node per line, even if a label holds a raw line break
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

# The card, from the code (home_screen.dart _ReminderOffer at 9b72efa7): Card (Material 3's
# 4 dp margin, no cardTheme) > Padding 16 > Column [title, body, SizedBox 12, ButtonPair(no, yes)].
# A Text makes no node of its own: title and body may be one node, the Card's container,
# whose box is the card plus its margin. Either way the card's box and the text column come
# from that layout, not from a union of nodes.
px(){ echo $(( ($1 * W + 160) / 320 )); }
M4=$(px 4); P16=$(px 16); G12=$(px 12)
min(){ local m=$1; shift; for v; do [ "$v" -lt "$m" ] && m=$v; done; echo $m; }
max(){ local m=$1; shift; for v; do [ "$v" -gt "$m" ] && m=$v; done; echo $m; }
set -- $BT; TL=$1; TT=$2; TR=$3; TB=$4
BTOPS=""; BBOTS=""; BLS=""; BRS=""
for b in "$BY" "$BN"; do
  [ -n "$b" ] || continue; set -- $b
  BLS="$BLS $1"; BTOPS="$BTOPS $2"; BRS="$BRS $3"; BBOTS="$BBOTS $4"
done
if [ "$NT" = "$NB" ]; then
  CASE="title+body are one node (the card's container) [$BT]: card = it inset 4 dp; text column = card inset 16 dp, down to the buttons' top less 12 dp"
  CL=$(( TL + M4 )); CT=$(( TT + M4 )); CR=$(( TR - M4 )); CB=$(( TB - M4 ))
  XL=$(( CL + P16 )); XT=$(( CT + P16 )); XR=$(( CR - P16 ))
  if [ -n "$BTOPS" ]; then XB=$(( $(min $BTOPS) - G12 )); else XB=$(( CB - P16 )); CASE="$CASE (no button in the dump: text column to the card's bottom less 16 dp)"; fi
else
  set -- $BB
  CASE="title [$BT] and body [${BB:-none}] are separate nodes: text column = their union; card = the text column's top and the buttons' sides and bottom, out by 16 dp"
  XL=$(min $TL ${1:-$TL}); XT=$(min $TT ${2:-$TT}); XR=$(max $TR ${3:-$TR}); XB=$(max $TB ${4:-$TB})
  CT=$(( XT - P16 ))
  if [ -n "$BTOPS" ]; then
    CL=$(( $(min $BLS) - P16 )); CR=$(( $(max $BRS) + P16 )); CB=$(( $(max $BBOTS) + P16 ))
  else
    CL=$(( XL - P16 )); CR=$(( XR + P16 )); CB=$(( XB + P16 )); CASE="$CASE (no button in the dump: card = the text column out by 16 dp)"
  fi
fi
echo "$(stamp) L31 case: $CASE"

# overlap <name> <l t r b>: the part of home-add's box it shares, in dp
REPORT=""; HIT=""
overlap(){
  local n=$1; shift
  [ $# -eq 4 ] || { REPORT="$REPORT; $n: not in the dump (off screen)"; return; }
  set -- $BF "$@"
  local x=$(( $(min $3 $7) - $(max $1 $5) ))
  local y=$(( $(min $4 $8) - $(max $2 $6) ))
  if [ "$x" -gt 0 ] && [ "$y" -gt 0 ]; then
    REPORT="$REPORT; $n [$5,$6][$7,$8]: OVERLAP $(dp $x) x $(dp $y) dp"; HIT="$HIT $n"
  else
    local g
    if [ "$x" -gt 0 ]; then g="$(dp $(( -y ))) dp apart vertically"
    elif [ "$y" -gt 0 ]; then g="$(dp $(( -x ))) dp apart sideways"
    else g="$(dp $(( -x ))) dp sideways and $(dp $(( -y ))) dp vertically apart"; fi
    REPORT="$REPORT; $n [$5,$6][$7,$8]: clear, $g"
  fi
}
overlap text $XL $XT $XR $XB
overlap yes $BY
overlap no $BN
overlap card $CL $CT $CR $CB
case "$HIT" in
  *text*|*yes*|*no*) SUM="the + covers the card's content:$HIT" ;;
  *card*) SUM="the + covers the card's padding only" ;;
  *) SUM="the + is clear of the card" ;;
esac
set -- $BF
row L31-2 INFO "$SUM (text = the text column, an upper bound: the dump shows no glyph extents). home-add [$BF] px, $(dp $(( $4 - $2 ))) dp tall${REPORT}. $CASE (1 dp = $(( W / 320 )).$(( (W * 10 / 320) % 10 )) px)"
