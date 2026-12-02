#!/usr/bin/env bash
# #157 (Year in review: the arrow keys turn the cards; on the last card the
# focus moves to Share), kind=debug, YEAR_FULL on its day (the clock set by
# root, as group-122). Keys through `input keyevent` (DPAD_LEFT/RIGHT reach
# Flutter as the arrow keys; TAB and ENTER move and press the focus). What's
# on screen from the accessibility dump: the yir-card-* node inside the
# screen, and the node with focused="true".
#   YK-1  → six times from the first card: noted, saved, worth, goals, calm,
#         thanks, in order; ← once: calm again
#   YK-2  Tab to →, then Enter to the last card: there → turns off and the
#         focus is on Share my year (yir-share)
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
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x[0-9]*$/\1/p' | tail -1)
state(){ # state <tag>: "<the card on screen> <the focused id>"
  A shell uiautomator dump /sdcard/157.xml >/dev/null 2>&1
  A pull /sdcard/157.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/157.xml
  python3 - "$OUT/$1.xml" "$W" <<'PY'
import re, sys
x = open(sys.argv[1], encoding="utf-8").read(); w = int(sys.argv[2])
card, focus = "none", "none"
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', n); rid = rid.group(1) if rid else ""
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if rid.startswith("yir-card-") and b:
        x1, _, x2, _ = map(int, b.groups())
        if x1 >= 0 and x2 <= w and x2 - x1 > w // 2:
            card = rid[len("yir-card-"):]
    if 'focused="true"' in n and rid:
        focus = rid
print(card, focus)
PY
}
# KEYS=hw (group-157r.sh): the keys as the emulator's hardware keyboard's own
# events (sendevent), not `input keyevent` (the virtual keyboard)
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
key(){
  local c=""
  if [ "${KEYS:-}" = hw ] && [ -n "$KBD" ]; then
    case $1 in KEYCODE_DPAD_RIGHT) c=106 ;; KEYCODE_DPAD_LEFT) c=105 ;; KEYCODE_TAB) c=15 ;; KEYCODE_ENTER) c=28 ;; esac
  fi
  if [ -n "$c" ]; then A shell "sendevent $KBD 1 $c 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $c 0; sendevent $KBD 0 0 0"
  else A shell input keyevent "$1"; fi
  sleep 1
}
echo "$(stamp) keys: ${KEYS:-input keyevent}${KEYS:+ via ${KBD:-no keyboard device found}}"
anyfocus(){ grep -o 'focused="true"' "$OUT/$1.xml" 2>/dev/null | grep -c .; }

day 1201 2026

# YK-1
if MF_NAME=157o-1 mf flows/pb1/157o_open.yaml; then
  SEQ="$(state yk1-0 | cut -d' ' -f1)"
  for i in 1 2 3 4 5 6; do key KEYCODE_DPAD_RIGHT; SEQ="$SEQ $(state "yk1-$i" | cut -d' ' -f1)"; done
  key KEYCODE_DPAD_LEFT; BACK=$(state yk1-left | cut -d' ' -f1)
  echo "$(stamp) YK-1 cards: $SEQ; after ←: $BACK; nodes with input focus before the first → $(anyfocus yk1-0), after it $(anyfocus yk1-1) (none before = a touch-started window with no focused view)"
  if [ "$SEQ" = "intro noted saved worth goals calm thanks" ] && [ "$BACK" = calm ]; then
    row YK-1 PASS "→ from the first card: $SEQ; ← once: $BACK"
  else
    row YK-1 FAIL "→: '$SEQ' (intro noted saved worth goals calm thanks expected); ←: '$BACK' (calm expected)"
  fi
else
  row YK-1 FAIL "flow 157o (opening the review)"
fi

# YK-2
A shell am force-stop "$P"
if MF_NAME=157o-2 mf flows/pb1/157o_open.yaml; then
  F="none"
  for t in 1 2 3 4 5 6 7 8; do key KEYCODE_TAB; F=$(state "yk2-tab$t" | cut -d' ' -f2); [ "$F" = yir-next ] && break; done
  echo "$(stamp) YK-2 the focus after Tab: $F"
  if [ "$F" = yir-next ]; then
    for i in 1 2 3 4 5 6; do key KEYCODE_ENTER; done
    sleep 1; S=$(state yk2-last); echo "$(stamp) YK-2 on the last card: $S"
    if [ "$S" = "thanks yir-share" ]; then
      row YK-2 PASS "Tab to →, Enter six times: the last card (thanks), and the focus on Share my year"
    else
      row YK-2 FAIL "after Enter six times: card and focus '$S' ('thanks yir-share' expected)"
    fi
  else
    row YK-2 FAIL "Tab never reached → (yir-next): the focus read '$F'"
  fi
else
  row YK-2 FAIL "flow 157o (opening the review again)"
fi

# YK-1k (the control for YK-1): Year in review opened with the keyboard, not
# a tap: the app started with no tap, Tab to Home's card, Enter. With the
# window's focus already on the app, every → turns a card. If YK-1 loses only
# its first → while this passes, the loss is Android's leaving touch mode
# (the first navigation key in a window with no focused view gives the focus
# and is used up), not the review's keys.
A shell am force-stop "$P"
if MF_NAME=157h-1k mf flows/pb1/157h_home.yaml; then
  F="none"
  for t in $(seq 1 40); do key KEYCODE_TAB; F=$(state "yk1k-tab$t" | cut -d' ' -f2); [ "$F" = home-year-review-open ] && break; done
  echo "$(stamp) YK-1k the focus after Tab: $F"
  if [ "$F" = home-year-review-open ]; then
    key KEYCODE_ENTER; sleep 2
    SEQ="$(state yk1k-0 | cut -d' ' -f1)"
    for i in 1 2 3 4 5 6; do key KEYCODE_DPAD_RIGHT; SEQ="$SEQ $(state "yk1k-$i" | cut -d' ' -f1)"; done
    key KEYCODE_DPAD_LEFT; BACK=$(state yk1k-left | cut -d' ' -f1)
    echo "$(stamp) YK-1k cards: $SEQ; after ←: $BACK"
    if [ "$SEQ" = "intro noted saved worth goals calm thanks" ] && [ "$BACK" = calm ]; then
      row YK-1k PASS "opened with Tab + Enter, then → from the first card: $SEQ; ← once: $BACK"
    else
      row YK-1k FAIL "opened with Tab + Enter; →: '$SEQ' (intro noted saved worth goals calm thanks expected); ←: '$BACK' (calm expected)"
    fi
  else
    row YK-1k FAIL "Tab never reached Home's Year in review card (home-year-review-open): the focus read '$F'"
  fi
else
  row YK-1k FAIL "flow 157h (the app started with no tap)"
fi
