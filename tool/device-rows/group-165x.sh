#!/usr/bin/env bash
# #165 / UX: the Undo snacks and keyboard users, kind=debug, on #165's head
# (master plus #165, so master's own Timeline delete snack is on the same
# build). Per snack: how long it shows (its dark surface sampled from raw
# screencaps on the device, pb-poll.sh, from the action on), where the focus
# is after a keyboard action, how many Tab presses reach its Undo (the
# buttons in the dump's order, from the focused one to Undo), and whether
# that many Tabs sent at once (~0.15 s apart) and Enter bring it back.
#   UX-1  Wait list Remove by touch: the snack's time on screen
#   UX-2  Wait list Remove by keyboard, one row left: focus, Tabs to Undo,
#         Undo by keyboard in time
#   UX-3  the same with no row left
#   UX-4  Timeline delete (master's snack) by touch: its time on screen
#   UX-5  Timeline delete by keyboard (Tab to the row, Enter, Tab to Delete,
#         Enter), no entry left: focus, Tabs to Undo, Undo by keyboard in time
# The times are INFO; a keyboard Undo that isn't reached in time is FAIL.
. "$(dirname "$0")/lib.sh"
guard_emulator
trap 'A shell rm -f /data/local/tmp/pb-poll.sh /data/local/tmp/pb-h.raw /data/local/tmp/pb-p.raw >/dev/null 2>&1; echo "$(stamp) END: $PASSES pass, $FAILS fail"; rows_exit' EXIT
install_verify || exit $?

KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
keys(){ local c="" i; for i in $(seq 1 "$2"); do c="$c sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0; sleep 0.15;"; done; A shell "$c"; }  # keys <code> <n>
key(){ keys "$1" 1; sleep 1; }
up(){ A shell cut -d' ' -f1 /proc/uptime | tr -d '\r'; }
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/165.xml >/dev/null 2>&1; A pull /sdcard/165.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/165.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 1; done; return 1; }
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }
center(){ att "$(node "$1" "$2")" bounds | sed -E 's/\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]/\1 \2 \3 \4/' | awk 'NF == 4 { print int(($1 + $3) / 2), int(($2 + $4) / 2) }'; }
focused_id(){ grep -oE '<node [^>]*focused="true"[^>]*>' "$OUT/$1.xml" | grep -oE 'resource-id="[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/'; }
# the buttons (clickable and focusable) in the dump's order, as "id|label"
buttons(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep 'clickable="true"' | grep 'focusable="true"' | sed -E 's/.* resource-id="([^"]*)".* content-desc="([^"]*)".*/\1|\2/'; }
# the focused button: the last focused node that is a button
focused_button(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep 'focused="true"' | grep 'clickable="true"' | tail -1 | sed -E 's/.* resource-id="([^"]*)".* content-desc="([^"]*)".*/\1|\2/'; }
# tabs_to <tag> <undo regex on "id|label">: Tabs from the focused button to Undo, or "?"
tabs_to(){ local f u; f=$(focused_button "$1"); buttons "$1" > "$OUT/$1.buttons"; u=$(grep -nE "$2" "$OUT/$1.buttons" | head -1 | cut -d: -f1)
  local fi_; fi_=$(grep -nxF "$f" "$OUT/$1.buttons" | head -1 | cut -d: -f1)
  if [ -n "$u" ] && [ -n "$fi_" ] && [ "$u" -gt "$fi_" ]; then echo $((u - fi_)); else echo "?"; fi; }

# The poll: the snack's dark surface at three points (run 46892718454's shot:
# the snack spans about x 40-1040, y 1850-2100 on this profile)
A push "$HERE/pb-poll.sh" /data/local/tmp/pb-poll.sh >/dev/null && A shell chmod 755 /data/local/tmp/pb-poll.sh
A shell screencap /data/local/tmp/pb-h.raw
SZ=$(A shell stat -c %s /data/local/tmp/pb-h.raw | tr -d '\r'); set -- $(A exec-out "head -c 8 /data/local/tmp/pb-h.raw" | od -An -tu4); W=$1; H=$2
HDR=$((SZ - W * H * 4)); OFFS=""; for xy in "540 1900" "540 2070" "200 2070"; do set -- $xy; OFFS="$OFFS $((HDR + ($2 * W + $1) * 4))"; done
echo "$(stamp) raw screencap ${W}x${H}, header $HDR bytes; offsets$OFFS"
poll_start(){ A shell "/data/local/tmp/pb-poll.sh 30$OFFS" > "$OUT/poll-$1.txt" 2>&1 & POLL=$!; sleep 0.3; }
# poll_read <tag> <t0>: "shown_at hidden_at (s after t0) samples interval"
poll_read(){ wait "$POLL" 2>/dev/null; tr -d '\r' < "$OUT/poll-$1.txt" | awk -v t0="$2" '
  NF >= 2 { dark = 0; for (i = 2; i <= NF; i++) { split($i, a, ","); if (a[1] + a[2] + a[3] < 300) dark = 1 }
    n++; if (n > 1) iv += $1 - p; p = $1
    if (dark) { if (f == "") f = $1; l = $1; gone = "" } else if (f != "" && gone == "") gone = $1 }
  END { printf "%s %s %d %.2f", (f == "" ? "never" : sprintf("%.2f", f - t0)), (gone == "" ? "not-seen" : sprintf("%.2f", gone - t0)), n, (n > 1 ? iv / (n - 1) : 0) }'; }

idof(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep -F "content-desc=\"$2" | grep -oE 'resource-id="want-row-[^"]+"' | grep -v 'want-row-menu-' | head -1 | sed -E 's/^resource-id="want-row-(.*)"$/\1/'; }

if ! MF_NAME=150s-x mf flows/pb1/150s_home.yaml; then row UX-0 FAIL "the start (flow 150s)"; exit 1; fi
for w in "Bike bell 15" "Kettle 30" "Lamp 20"; do set -- $w; n="$1"; a="$2"; [ "$1" = Bike ] && { n="Bike bell"; a=15; }
  MF_NAME="165a-x-${n// /}" mf flows/pb1/165a_add_want.yaml -e NAME="$n" -e AMOUNT="$a" -e DAYS=7 -e ASKS="Asks on "; done
MF_NAME=165w-x mf flows/pb1/165w_open.yaml -e TAG=x && dump x-list
IB=$(idof x-list "Bike bell"); IK=$(idof x-list "Kettle"); IL=$(idof x-list "Lamp")
echo "$(stamp) Bike bell $IB, Kettle $IK, Lamp $IL"

# UX-1: Lamp by touch
MP=$(center x-list "want-row-menu-$IL")
if [ -n "$MP" ]; then
  A shell input tap $MP; sleep 1.5; dump x1-menu; RP=$(center x1-menu "want-remove-$IL")
  poll_start x1; T0=$(up); A shell input tap $RP
  R=$(poll_read x1 "$T0"); set -- $R
  row UX-1 INFO "Wait list Remove by touch: the snack seen ${1} s after the tap, gone at ${2} s (${3} samples, one every ${4} s; poll-x1.txt)"
else row UX-1 INFO "no menu node for Lamp (dump x-list)"; fi

# kbd_remove <want id> <tag>: Tab to its ⋮, Enter, the focus on Remove; then
# the poll, Enter, a dump at once, the Tabs counted, sent, a shot, Enter;
# prints "N|tabs|focus after Remove|back?|t0"
kbd_remove(){ local id=$1 tg=$2 t F FM N T0 T1 T2 BK FB
  for t in $(seq 1 25); do key 15; dump "$tg-tab$t"; F=$(focused_id "$tg-tab$t"); [ "$F" = "want-row-menu-$id" ] && break; done
  [ "$F" = "want-row-menu-$id" ] || { echo "Tab never reached want-row-menu-$id"; return 1; }
  key 28; dump "$tg-menu"; FM=$(focused_id "$tg-menu"); [ "$FM" = "want-remove-$id" ] || { key 15; dump "$tg-menu2"; FM=$(focused_id "$tg-menu2"); }
  [ "$FM" = "want-remove-$id" ] || { echo "the focus not on Remove ('$FM')"; return 1; }
  poll_start "$tg"; T0=$(up); keys 28 1; dump "$tg-after"; T1=$(up)
  FB=$(focused_button "$tg-after"); N=$(tabs_to "$tg-after" '^wants-undo\|')
  if [ "$N" != "?" ]; then keys 15 "$N"; snap "$tg-on-undo" >&2; keys 28 1; fi; T2=$(up)
  sleep 1.5; dump "$tg-back"; [ -n "$(node "$tg-back" "want-row-$id")" ] && BK=yes || BK=no
  R=$(poll_read "$tg" "$T0")
  echo "after Remove the focus on '$FB' (dump done $(awk -v a="$T1" -v b="$T0" 'BEGIN{printf "%.1f", a-b}') s after Enter); Tabs to Undo: $N; Tabs + Enter done at $(awk -v a="$T2" -v b="$T0" 'BEGIN{printf "%.1f", a-b}') s; the row back: $BK; the snack seen/gone at: $R (poll-$tg.txt; shot $tg-on-undo)"
  [ "$BK" = yes ]
}

# UX-2: Kettle by keyboard, Bike bell left
if [ -z "$KBD" ]; then row UX-2 FAIL "no hardware keyboard device"
elif OUT2=$(kbd_remove "$IK" x2); then row UX-2 PASS "Wait list Remove by keyboard, one row left: $OUT2"
else row UX-2 FAIL "Wait list Remove by keyboard, one row left: $OUT2"; fi
# UX-3: Bike bell by keyboard, then no row left (Kettle removed first by touch if it came back)
if [ -n "$(node x2-back "want-row-$IK")" ]; then
  MP=$(center x2-back "want-row-menu-$IK"); A shell input tap $MP; sleep 1.5; dump x3-pre; RP=$(center x3-pre "want-remove-$IK"); A shell input tap $RP; sleep 6
fi
if [ -n "$KBD" ] && OUT3=$(kbd_remove "$IB" x3); then row UX-3 PASS "Wait list Remove by keyboard, no row left: $OUT3"
else row UX-3 FAIL "Wait list Remove by keyboard, no row left: ${OUT3:-no keyboard}"; fi

# UX-4 / UX-5: Timeline (master's delete snack)
if MF_NAME=165x-spends mf flows/pb1/165x_spends.yaml && dump x4-tl; then
  # UX-4: Coffee by touch
  CR=$(grep -oE '<node [^>]*>' "$OUT/x4-tl.xml" | grep -F 'Coffee' | grep -oE 'resource-id="tl-row-[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/')
  if [ -n "$CR" ]; then
    A shell input tap $(center x4-tl "$CR"); sleep 2; dump x4-sheet; DP=$(center x4-sheet edit-delete)
    if [ -z "$DP" ]; then A shell input swipe 540 1800 540 900 300; sleep 1; dump x4-sheet; DP=$(center x4-sheet edit-delete); fi
    if [ -n "$DP" ]; then poll_start x4; T0=$(up); A shell input tap $DP; R=$(poll_read x4 "$T0"); set -- $R
      row UX-4 INFO "Timeline delete by touch: 'Deleted.' seen ${1} s after the tap, gone at ${2} s (${3} samples, one every ${4} s; poll-x4.txt)"
    else row UX-4 INFO "no edit-delete in the sheet (dump x4-sheet)"; fi
  else row UX-4 INFO "no Coffee row (dump x4-tl)"; fi
  # UX-5: Lunch by keyboard
  sleep 2; dump x5-tl
  LR=$(grep -oE '<node [^>]*>' "$OUT/x5-tl.xml" | grep -F 'Lunch' | grep -oE 'resource-id="tl-row-[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/')
  K=""; F=""
  if [ -z "$KBD" ] || [ -z "$LR" ]; then K="no keyboard or no Lunch row"
  else
    for t in $(seq 1 25); do key 15; dump "x5-tab$t"; F=$(focused_id "x5-tab$t"); [ "$F" = "$LR" ] && break; done
    if [ "$F" != "$LR" ]; then K="Tab never reached $LR (last '$F')"
    else
      key 28; sleep 1
      for t in $(seq 1 30); do key 15; dump "x5-stab$t"; F=$(focused_id "x5-stab$t"); [ "$F" = edit-delete ] && break; done
      if [ "$F" != edit-delete ]; then K="Tab never reached edit-delete in the sheet (last '$F')"
      else
        poll_start x5; T0=$(up); keys 28 1; dump x5-after; T1=$(up)
        FB=$(focused_button x5-after); N=$(tabs_to x5-after '\|Undo$')
        if [ "$N" != "?" ]; then keys 15 "$N"; snap x5-on-undo; keys 28 1; fi; T2=$(up)
        sleep 1.5; dump x5-back; [ -n "$(node x5-back "$LR")" ] && BK=yes || BK=no
        R=$(poll_read x5 "$T0")
        K5="after Delete the focus on '$FB' (dump done $(awk -v a="$T1" -v b="$T0" 'BEGIN{printf "%.1f", a-b}') s after Enter); Tabs to Undo: $N; Tabs + Enter done at $(awk -v a="$T2" -v b="$T0" 'BEGIN{printf "%.1f", a-b}') s; the entry back: $BK; 'Deleted.' seen/gone at: $R (poll-x5.txt; shot x5-on-undo)"
        [ "$BK" = yes ] || K="$K5"
      fi
    fi
  fi
  if [ -z "$K" ]; then row UX-5 PASS "Timeline delete by keyboard, no entry left: $K5"; else row UX-5 FAIL "Timeline delete by keyboard: $K"; fi
else row UX-4 INFO "flow 165x (two spends, Timeline)"; row UX-5 FAIL "flow 165x"; fi
