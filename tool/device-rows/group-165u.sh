#!/usr/bin/env bash
# #165 WL-7u, kind=debug: Undo after a Remove, by touch and by keyboard, the
# same way. In run 46892718454 (0e057cc) Undo after the keyboard's Remove
# didn't bring the row back (the snack seen in the dump before the tap, gone
# after it), while the touch path's Undo (Maestro) did. Here both Removes are
# followed by the same `input tap` on Undo about 2 s after Enter / the tap on
# Remove, with the times logged and a shot just before the tap:
#   WL-7u-t  by touch (⋮ and Remove tapped by their nodes): Undo brings the
#            row back, the same label
#   WL-7u-k  by keyboard (hardware Tab to ⋮, Enter, the focus on Remove,
#            Enter): Undo brings the row back, the same label
#   WL-7u-g  a Remove left alone: the row still gone after a relaunch
# u-t passes and u-k fails: keyboard-only (a finding). Both fail: the tap.
# Both pass: the earlier tap was late (about 2.5-3 s after the snack).
. "$(dirname "$0")/lib.sh"
guard_emulator
trap 'echo "$(stamp) END: $PASSES pass, $FAILS fail"; rows_exit' EXIT
install_verify || exit $?

KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
key(){ A shell "sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0"; sleep 1; }
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/165.xml >/dev/null 2>&1; A pull /sdcard/165.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/165.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }
focused_id(){ grep -oE '<node [^>]*focused="true"[^>]*>' "$OUT/$1.xml" | grep -oE 'resource-id="[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/'; }
center(){ att "$(node "$1" "$2")" bounds | sed -E 's/\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]/\1 \2 \3 \4/' | awk 'NF == 4 { print int(($1 + $3) / 2), int(($2 + $4) / 2) }'; }
idof(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep -F "content-desc=\"$2" | grep -oE 'resource-id="want-row-[^"]+"' | grep -v 'want-row-menu-' | head -1 | sed -E 's/^resource-id="want-row-(.*)"$/\1/'; }
label(){ att "$(node "$1" "want-row-$2")" content-desc; }
ms(){ date -u +%T.%3N; }
# The snack's Undo on this device profile (1080x2400, run 46892718454's dump:
# wants-undo [845,1938][999,2064]); checked again from the dump after each
# Remove, for the log
UNDO="922 2001"

if ! MF_NAME=150s-u mf flows/pb1/150s_home.yaml; then row WL-7u FAIL "the start (flow 150s)"; exit 1; fi
MF_NAME=165a-u1 mf flows/pb1/165a_add_want.yaml -e NAME="Bike bell" -e AMOUNT=15 -e DAYS=7 -e ASKS="Asks on "
MF_NAME=165a-u2 mf flows/pb1/165a_add_want.yaml -e NAME=Kettle -e AMOUNT=30 -e DAYS=7 -e ASKS="Asks on "
if ! MF_NAME=165w-u mf flows/pb1/165w_open.yaml -e TAG=u || ! dump u-list; then row WL-7u FAIL "flow 165w (Me → Wait list)"; exit 1; fi
I1=$(idof u-list "Bike bell"); I2=$(idof u-list "Kettle"); L1=$(label u-list "$I1"); L2=$(label u-list "$I2")
echo "$(stamp) Bike bell $I1 '$L1'; Kettle $I2 '$L2'"

# WL-7u-t: by touch, then the tap on Undo
MP=$(center u-list "want-row-menu-$I1")
if [ -n "$I1" ] && [ -n "$MP" ]; then
  A shell input tap $MP; sleep 1.5; dump u-t-menu; RP=$(center u-t-menu "want-remove-$I1")
  if [ -n "$RP" ]; then
    T0=$(ms); A shell input tap $RP; sleep 1; snap u-t-snack; T1=$(ms); A shell input tap $UNDO; T2=$(ms)
    sleep 2; dump u-t-back; B1=$(label u-t-back "$I1")
    echo "$(stamp) WL-7u-t Remove tapped $T0, the shot $T1, Undo tapped $T2; back as '$B1'"
    if [ -n "$B1" ] && [ "$B1" = "$L1" ]; then row WL-7u-t PASS "by touch: Remove at $T0, Undo tapped at $T2 (shot u-t-snack just before): the row back as it was ('$B1')"
    else row WL-7u-t FAIL "by touch: Remove at $T0, Undo tapped at $T2 (shot u-t-snack): the row back as '$B1'"; fi
  else row WL-7u-t FAIL "the menu didn't show Remove (dump u-t-menu)"; fi
else row WL-7u-t FAIL "no Bike bell row or no menu node (dump u-list)"; fi

# WL-7u-k: by keyboard, then the same tap on Undo
dump u-k-start
K=""; F=""; FM=""
if [ -z "$KBD" ] || [ -z "$I2" ]; then K="no hardware keyboard device or no Kettle row"
else
  for t in $(seq 1 25); do key 15; dump "u-k-tab$t"; F=$(focused_id "u-k-tab$t"); [ "$F" = "want-row-menu-$I2" ] && break; done
  if [ "$F" != "want-row-menu-$I2" ]; then K="Tab never reached want-row-menu-$I2 (last '$F')"
  else
    key 28; dump u-k-menu; FM=$(focused_id u-k-menu)
    [ "$FM" = "want-remove-$I2" ] || { key 15; dump u-k-menu2; FM=$(focused_id u-k-menu2); }
    if [ "$FM" != "want-remove-$I2" ]; then K="after Enter on ⋮ the focus on '$FM', not want-remove-$I2"
    else
      echo "$(stamp) touch mode before the keyboard's Remove: $(A shell dumpsys window 2>/dev/null | tr -d '\r' | grep -m1 -oE 'mInTouchMode=[a-z]+|InTouchMode=[a-z]+')"
      T0=$(ms); key 28; snap u-k-snack; T1=$(ms); A shell input tap $UNDO; T2=$(ms)
      sleep 2; dump u-k-back; B2=$(label u-k-back "$I2")
      echo "$(stamp) WL-7u-k Enter on Remove $T0, the shot $T1, Undo tapped $T2; back as '$B2'; touch mode after: $(A shell dumpsys window 2>/dev/null | tr -d '\r' | grep -m1 -oE 'mInTouchMode=[a-z]+|InTouchMode=[a-z]+')"
      [ -n "$B2" ] && [ "$B2" = "$L2" ] || K="Enter on Remove at $T0, Undo tapped at $T2 (shot u-k-snack just before): the row back as '$B2'"
    fi
  fi
fi
if [ -z "$K" ]; then row WL-7u-k PASS "by keyboard: Tab ×$t to ⋮, Enter, the focus on Remove, Enter at $T0; Undo tapped at $T2 (shot u-k-snack just before): the row back as it was ('$B2')"
else row WL-7u-k FAIL "$K"; fi

# WL-7u-g: a Remove left alone, then a relaunch: Kettle by touch if it's back,
# else whichever row stayed removed
if [ -n "$(node u-k-back "want-row-$I2")" ]; then
  if MF_NAME=165k-u mf flows/pb1/165k_remove_keep.yaml -e ID="$I2"; then row WL-7u-g PASS "a Remove left alone (Kettle, by touch): the snack closed, the row gone, still gone after a relaunch (shots 165-removed-kept, 165-gone-relaunch)"
  else row WL-7u-g FAIL "flow 165k (Kettle)"; fi
else
  G=$I2; [ -n "$(node u-t-back "want-row-$I1")" ] || G=$I1
  if MF_NAME=165g-u mf flows/pb1/165g_gone_relaunch.yaml -e ID="$G" -e TAG=u; then row WL-7u-g PASS "the row whose Undo didn't bring it back ($G) is still gone after a relaunch (shot 165-gone-relaunch-u)"
  else row WL-7u-g FAIL "flow 165g ($G)"; fi
fi
