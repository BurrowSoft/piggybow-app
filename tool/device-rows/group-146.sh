#!/usr/bin/env bash
# #146: the goal's detail. The bar says "Savings goal" (one line, scaled to fit), and the goal's whole name is
# the heading under it: whole words over as many lines as it needs, no "…",
# no word cut, read out as a heading. kind=debug.
#   HD-1  font scale 1.0: the heading and the bar (flow 146a, which also makes the goal)
#   HD-2  320 dp wide (the density set for it) and font scale 2.0 (flow 146b): the heading whole; its shot is looked at
#   HD-3  the accessibility dump on that screen: the heading's node, its text,
#         its bounds inside the screen, and the heading flag when the dump has one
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

NAME="Unforgettable mountain holidays together"
A shell settings put system font_scale 1.0
A shell wm density reset
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x[0-9]*$/\1/p' | tail -1)
case "$W" in ''|*[!0-9]*) row HD-1 FAIL "setup: no screen width from wm size"; exit 1;; esac

if mf flows/pb1/146a_goal_heading_setup.yaml; then
  row HD-1 PASS "font scale 1.0: the bar says 'Savings goal'; '$NAME' is the heading (shot 146-heading-1x)"
else
  row HD-1 FAIL "flow 146a (the step is in its log)"
  exit 1
fi

D=$(( W * 160 / 320 ))
A shell wm density "$D"
A shell settings put system font_scale 2.0
sleep 3
echo "$(stamp) width ${W} px, density $D (320 dp wide), font scale $(A shell settings get system font_scale | tr -d '\r'), wm density: $(A shell wm density | tr -d '\r' | tr '\n' ' ')"

if mf flows/pb1/146b_goal_heading_x2.yaml; then
  row HD-2 PASS "320 dp, font scale 2.0: the bar says 'Savings goal'; the heading holds '$NAME' (shot 146-heading-320-x2, to look at: whole words, no '…')"
else
  row HD-2 FAIL "flow 146b (the step is in its log)"
  exit 1
fi

# HD-3, with the goal's detail still in front
X="$OUT/146-ui.xml"
A shell uiautomator dump /sdcard/146-ui.xml >/dev/null 2>&1
A pull /sdcard/146-ui.xml "$X" >/dev/null 2>&1
A shell rm -f /sdcard/146-ui.xml
if [ ! -s "$X" ]; then
  row HD-3 FAIL "no accessibility dump"
  exit 1
fi
NODE=$(tr '>' '\n' < "$X" | grep -F "$NAME" | head -1)
echo "$(stamp) HD-3 node: $NODE"
echo "$(stamp) HD-3 'Savings goal' node: $(tr '>' '\n' < "$X" | grep -F 'text="Savings goal"' | head -1)"
if [ -z "$NODE" ]; then
  row HD-3 FAIL "no node with the goal's name in the dump"
  exit 1
fi
B=$(printf '%s' "$NODE" | sed -n 's/.*bounds="\[\([0-9]*\),[0-9]*\]\[\([0-9]*\),[0-9]*\]".*/\1 \2/p')
set -- $B
if [ -z "$B" ] || [ "$1" -lt 0 ] || [ "$2" -gt "$W" ]; then
  row HD-3 FAIL "the heading's bounds aren't inside the screen's ${W} px (bounds: ${B:-none})"
  exit 1
fi
if grep -q 'heading="' "$X"; then
  if printf '%s' "$NODE" | grep -q 'heading="true"'; then
    row HD-3 PASS "the node holds the whole name, x $1-$2 of ${W} px, heading=\"true\""
  else
    row HD-3 FAIL "the dump has the heading attribute, and this node's isn't true"
  fi
else
  row HD-3 PASS "the node holds the whole name, x $1-$2 of ${W} px; this dump has no heading attribute, so the flag rests on the widget test (isHeader)"
fi
