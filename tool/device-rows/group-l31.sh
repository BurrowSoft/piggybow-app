#!/usr/bin/env bash
# Backlog L31 / F-L31-FAB: on Home, the reminder offer ("A gentle nudge?") at rest, nothing
# scrolled, against the + (home-add). kind=debug, en.
#   L31-1   320 dp, x2, a fresh start, the first spend; the Added snack gone by itself; the dump has home-add and the offer
#   L31-2   INFO: home-add's box against the offer's text column, yes, no and the card (from the code's layout),
#           overlaps in dp; and where the offer sits against the pig
#   L31-2P  320 dp, x2: no offer text or button under the + (the card's empty padding may be)
#   L31-4   360 dp, x1, still at rest: the offer (title, yes, no), the pig and its line all whole on screen,
#           above the tab bar; no offer text or button under the +
#   L31-3   360 dp, x1: "No thanks" answers the offer; the offer is gone and Home is pig-first again
#           (the pig higher than before, nothing of the offer left, the goal card's button under the pig's line)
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

# size <dp wide> <font scale>: the screen as that many dp, the text at that scale
WD=320
size(){
  WD=$1
  A shell wm density $(( W * 160 / WD ))
  A shell settings put system font_scale "$2"
  sleep 3
  echo "$(stamp) width ${W} px, density $(( W * 160 / WD )) ($WD dp wide), font scale $(A shell settings get system font_scale | tr -d '\r'), wm density: $(A shell wm density | tr -d '\r' | tr '\n' ' ')"
}
# dump <tag>: the accessibility dump (X) and a shot, both named for the tag
X=""
dump(){
  X="$OUT/$1-ui.xml"
  A shell uiautomator dump /sdcard/l31-ui.xml >/dev/null 2>&1
  A pull /sdcard/l31-ui.xml "$X" >/dev/null 2>&1
  A shell rm -f /sdcard/l31-ui.xml
  snap "$1-dump"
  [ -s "$X" ]
}
node(){ tr -d '\r\n' < "$X" | tr '>' '\n' | grep -F -- "$1" | head -1; }  # one node per line, even if a label holds a raw line break
bnd(){ printf '%s' "$1" | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p'; }
dp(){ echo $(( ($1 * WD + W / 2) / W )); }
px(){ echo $(( ($1 * W + WD / 2) / WD )); }
min(){ local m=$1; shift; for v; do [ "$v" -lt "$m" ] && m=$v; done; echo $m; }
max(){ local m=$1; shift; for v; do [ "$v" -gt "$m" ] && m=$v; done; echo $m; }

# read_nodes: the + , the offer's nodes, the pig, its line, the tab bar, the goal card's button
read_nodes(){
  NF=$(node 'resource-id="home-add"');          BF=$(bnd "$NF")
  NT=$(node 'A gentle nudge?');                  BT=$(bnd "$NT")
  NB=$(node 'I can remind you each evening');    BB=$(bnd "$NB")
  NY=$(node 'resource-id="home-reminder-yes"');  BY=$(bnd "$NY")
  NN=$(node 'resource-id="home-reminder-no"');   BN=$(bnd "$NN")
  NP=$(node 'resource-id="home-pig"');           BP=$(bnd "$NP")
  NL=$(node 'resource-id="home-pig-line"');      BL=$(bnd "$NL")
  NH=$(node 'resource-id="tab-home"');           BH=$(bnd "$NH")
  NG=$(node 'resource-id="goal-create"');        BG=$(bnd "$NG")
  for v in NF NT NB NY NN NP NL NH NG; do echo "$(stamp) node $v: ${!v:-none}"; done
}

# measure: the card and its text column from the code's layout (home_screen.dart _ReminderOffer:
# Card (Material 3's 4 dp margin, no cardTheme) > Padding 16 > Column [title, body, SizedBox 12,
# ButtonPair(no, yes)]). A Text makes no node of its own: title and body may be one node, the
# Card's container, whose box is the card plus its margin. Then home-add's overlap with each.
# Sets CASE, REPORT, HIT, SUM.
measure(){
  local M4 P16 G12 TL TT TR TB BTOPS="" BBOTS="" BLS="" BRS="" b
  M4=$(px 4); P16=$(px 16); G12=$(px 12)
  set -- $BT; TL=$1; TT=$2; TR=$3; TB=$4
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
  REPORT=""; HIT=""
  overlap text $XL $XT $XR $XB
  overlap yes $BY
  overlap no $BN
  overlap card $CL $CT $CR $CB
  overlap pig-line $BL
  case "$HIT" in
    *text*|*yes*|*" no"*) SUM="the + covers the card's content:$HIT" ;;
    *card*) SUM="the + covers the card's padding only" ;;
    *) SUM="the + is clear of the card" ;;
  esac
  case "$HIT" in *pig-line*) SUM="$SUM; the + is over the pig's line (not part of the pass rule)";; esac
}
# overlap <name> <l t r b>: the part of home-add's box it shares, in dp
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
content_hit(){ case "$HIT" in *text*|*yes*|*" no"*) return 0;; esac; return 1; }
top_of(){ set -- $1; echo "${2:-}"; }

# ---- 320 dp, x2 ----
# The fresh start at the normal size (at 320 dp and x2, onboarding's Start sits below the
# fold and the launch check can't see it); then 320 dp and x2 with Home up, as group-146
# and group-150 (FS-6) switch them with the app open.
if ! MF_NAME=l31-home mf flows/pb1/150s_home.yaml; then row L31-1 FAIL "flow 150s (the fresh start to Home)"; exit 1; fi
size 320 2.0
if ! mf flows/pb1/l31_offer_rest.yaml; then row L31-1 FAIL "flow l31_offer_rest (the first spend, the snack gone; the step is in its log)"; exit 1; fi
dump l31-320x2 || { row L31-1 FAIL "no accessibility dump"; exit 1; }
read_nodes
if [ -z "$BF" ] || [ -z "$BT" ]; then
  row L31-1 FAIL "the dump lacks home-add (${BF:-none}) or the offer's title (${BT:-none})"
  exit 1
fi
row L31-1 PASS "320 dp (${W} px), x2, en: Home at rest with the offer; home-add [$BF] px (shot l31-320x2-dump, dump l31-320x2-ui.xml)"
measure
set -- $BF
ORDER="the pig: ${BP:-not in the dump}"
[ -n "$BP" ] && { if [ "$(top_of "$BT")" -lt "$(top_of "$BP")" ]; then ORDER="the offer's top above the pig's ($(top_of "$BT") < $(top_of "$BP") px)"; else ORDER="the offer's top under the pig's ($(top_of "$BT") >= $(top_of "$BP") px)"; fi; }
row L31-2 INFO "$SUM (text = the text column, an upper bound: the dump shows no glyph extents). home-add [$BF] px, $(dp $(( $4 - $2 ))) dp tall${REPORT}. $CASE. Order: $ORDER (1 dp = $(( W / WD )).$(( (W * 10 / WD) % 10 )) px)"
if content_hit; then row L31-2P FAIL "320 dp x2: the + covers offer content:$HIT (see L31-2)"
else row L31-2P PASS "320 dp x2: no offer text or button under the + ($SUM)"; fi

# ---- 360 dp, x1, the same Home, still at rest ----
size 360 1.0
if ! dump l31-360x1; then row L31-4 FAIL "no accessibility dump at 360 dp"; row L31-3 FAIL "not reached"; exit 1; fi
read_nodes
TABTOP=$(top_of "$BH")
WHOLE=""; NOTW=""
whole(){ # whole <name> <bounds> [min height dp]: on screen, above the tab bar, not cut short
  local n=$1 b=$2 h=${3:-0}
  [ -n "$b" ] || { NOTW="$NOTW $n(not in the dump)"; return; }
  set -- $b
  if [ "$2" -ge 0 ] && [ -n "$TABTOP" ] && [ "$4" -lt "$TABTOP" ] && [ "$(dp $(( $4 - $2 )))" -ge "$h" ]; then WHOLE="$WHOLE $n[$b]"
  else NOTW="$NOTW $n[$b]"; fi
}
whole title "$BT"
whole yes "$BY" 40
whole no "$BN" 40
whole pig "$BP"
whole pig-line "$BL"
if [ -n "$BF" ] && [ -n "$BT" ]; then measure; else HIT=""; SUM="(no + or offer to measure)"; REPORT=""; fi
P_BEFORE=$(top_of "$BP")
if [ -z "$NOTW" ] && [ -n "$BF" ] && ! content_hit; then
  row L31-4 PASS "360 dp x1 at rest: all whole above the tab bar (top ${TABTOP} px):$WHOLE; $SUM${REPORT} (shot l31-360x1-dump)"
else
  row L31-4 FAIL "360 dp x1 at rest: not whole or missing:${NOTW:- none}; whole:${WHOLE:- none}; tab bar top ${TABTOP:-none}; $SUM${REPORT} (shot l31-360x1-dump)"
fi

# ---- 360 dp, x1: No thanks ----
if ! mf flows/pb1/l31_answer_no.yaml; then row L31-3 FAIL "flow l31_answer_no (No thanks; the step is in its log)"; exit 1; fi
if ! dump l31-answered; then row L31-3 FAIL "no accessibility dump after the answer"; exit 1; fi
read_nodes
P_AFTER=$(top_of "$BP")
WHY=""
[ -z "$BT$BY$BN" ] || WHY="$WHY the offer is still in the dump;"
[ -n "$P_AFTER" ] || WHY="$WHY no pig in the dump;"
if [ -n "$P_AFTER" ] && [ -n "$P_BEFORE" ] && [ "$P_AFTER" -ge "$P_BEFORE" ]; then WHY="$WHY the pig didn't move up ($P_BEFORE -> $P_AFTER px);"; fi
if [ -n "$BG" ] && [ -n "$BL" ]; then set -- $BL; LB=$4; [ "$(top_of "$BG")" -gt "$LB" ] || WHY="$WHY goal-create [$BG] isn't under the pig's line [$BL];"; fi
if [ -z "$WHY" ]; then
  row L31-3 PASS "No thanks: the offer is gone; pig-first: the pig's top ${P_BEFORE:-?} -> $P_AFTER px, its line [${BL:-none}], goal-create [${BG:-off screen}] under it (shot l31-answered-dump)"
else
  row L31-3 FAIL "after No thanks:$WHY (pig [${BP:-none}], line [${BL:-none}], goal-create [${BG:-none}]; shot l31-answered-dump)"
fi
