#!/usr/bin/env bash
# #235 a PIN typed on a keyboard (the lock screen), kind debug, zone UTC. The
# keys come from `input keyevent` (Android's virtual keyboard device); the PIN
# is 1357 (flow 114l). The count of digits is read from the dots' label
# (resource-id pin-dots, content-desc = how many digits are in).
#   K-1 a fresh lock screen, 1 and 3 typed: 2 dots (master: 0, typed digits do nothing)
#   K-2 then Backspace (DEL): 1 dot; then Delete (FORWARD_DEL): 0 dots
#   K-3 1 3 5 7 typed, then Enter: unlocked (the lock screen gone, Home's tabs shown)
#   K-4 a fresh lock screen, key 5 by touch: 1 dot, and no focus ring round the
#       key (its dark pixels, 1 s after the tap, within 40 of before it)
# Master (the control) fails K-1, K-2 and K-3, for the dots staying at 0 and the
# lock screen staying; K-4 passes on both builds (a guard: touch stays as it was).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  rm -f "${OUT:?}"/k4-*.raw
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 4   # K-1..K-4
}
trap cleanup EXIT
install_verify || exit $?

dump(){ local k; for k in 1 2 3; do rm -f "${OUT:?}/${1:?}.xml"; A shell uiautomator dump /sdcard/235.xml >/dev/null 2>&1; A pull /sdcard/235.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/235.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 1; done; return 1; }
dots(){ # dots <dump name>: the digit count on the dots, or NODOTS / NODUMP
  dump "$1" || { echo NODUMP; return; }
  local d; d=$(grep -oE '<node [^>]*resource-id="pin-dots"[^>]*>' "$OUT/$1.xml" | head -1 | grep -oE 'content-desc="[0-9]*"' | grep -oE '[0-9]+')
  echo "${d:-NODOTS}"; }
keys(){ local k; for k in "$@"; do A shell input keyevent "$k"; sleep 0.4; done; sleep 0.6; }
locked(){ # a fresh start with the lock on: the lock screen and its keypad
  A shell am force-stop "$P"; MF_NAME="227l-$1" mf flows/pb1/227l_locked.yaml; }

if ! { MF_NAME=150s-k mf flows/pb1/150s_home.yaml && MF_NAME=114l-k mf flows/pb1/114l_lock_on.yaml; }; then
  row K-1 FAIL "the lock on (flows 150s / 114l)"; exit 1; fi

# --- K-1, K-2
if locked k1; then
  D0=$(dots k1-start); keys KEYCODE_1 KEYCODE_3; D1=$(dots k1-typed); snap 235-K-1
  [ "$D0" = 0 ] && [ "$D1" = 2 ] && row K-1 PASS "1 and 3 typed on the lock screen: the dots $D0 → $D1 (shot 235-K-1)" \
    || row K-1 FAIL "1 and 3 typed: the dots $D0 → $D1, not 0 → 2 (k1-start.xml, k1-typed.xml, shot 235-K-1)"
  keys KEYCODE_DEL; D2=$(dots k2-del); keys KEYCODE_FORWARD_DEL; D3=$(dots k2-fdel); snap 235-K-2
  [ "$D1" = 2 ] && [ "$D2" = 1 ] && [ "$D3" = 0 ] && row K-2 PASS "Backspace then Delete: the dots 2 → $D2 → $D3 (shot 235-K-2)" \
    || row K-2 FAIL "Backspace then Delete: the dots $D1 → $D2 → $D3, not 2 → 1 → 0 (k2-del.xml, k2-fdel.xml)"
else row K-1 FAIL "the lock screen after a start (flow 227l)"; row K-2 FAIL "no lock screen (K-1)"; fi

# --- K-3
if locked k3; then
  keys KEYCODE_1 KEYCODE_3 KEYCODE_5 KEYCODE_7; D4=$(dots k3-typed); keys KEYCODE_ENTER; sleep 1.5; dump k3-after; snap 235-K-3
  if ! grep -q 'resource-id="lock-screen"' "$OUT/k3-after.xml" && grep -q 'resource-id="tab-home"' "$OUT/k3-after.xml"; then
    row K-3 PASS "1 3 5 7 typed (dots $D4), then Enter: unlocked, Home's tabs shown (k3-after.xml, shot 235-K-3)"
  else row K-3 FAIL "1 3 5 7 typed (dots $D4), then Enter: still locked or no Home (lock-screen in the dump: $(grep -c 'resource-id="lock-screen"' "$OUT/k3-after.xml"); k3-after.xml, shot 235-K-3)"; fi
else row K-3 FAIL "the lock screen after a start (flow 227l)"; fi

# --- K-4
if locked k4; then
  dump k4-start; B=$(perl "$HERE/dump_in.pl" "$OUT/k4-start.xml" pin-key-5 bounds 2>/dev/null)
  if printf '%s' "$B" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$'; then
    set -- $B; BOX="$1,$2,$3,$4"
    A shell screencap /data/local/tmp/k4a.raw; A pull /data/local/tmp/k4a.raw "$OUT/k4-a.raw" >/dev/null 2>&1
    A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); sleep 1
    A shell screencap /data/local/tmp/k4b.raw; A pull /data/local/tmp/k4b.raw "$OUT/k4-b.raw" >/dev/null 2>&1; A shell rm -f /data/local/tmp/k4a.raw /data/local/tmp/k4b.raw
    D5=$(dots k4-tapped); snap 235-K-4
    NA=$(perl "$HERE/ring_px.pl" --count "$OUT/k4-a.raw" "$BOX"); NB=$(perl "$HERE/ring_px.pl" --count "$OUT/k4-b.raw" "$BOX")
    if ! printf '%s %s' "$NA" "$NB" | grep -qE '^[0-9]+ [0-9]+$'; then row K-4 FAIL "key 5 by touch: the captures not read ('$NA' '$NB'): no pass by not looking"
    elif [ "$D5" = 1 ] && [ $((NB - NA)) -le 40 ]; then row K-4 PASS "key 5 by touch: 1 dot, no ring (dark px round the key $NA → $NB; shot 235-K-4)"
    else row K-4 FAIL "key 5 by touch: dots $D5 (want 1), dark px round the key $NA → $NB (a ring if over +40; shot 235-K-4)"; fi
  else row K-4 FAIL "no pin-key-5 in the dump ($B)"; fi
else row K-4 FAIL "the lock screen after a start (flow 227l)"; fi
