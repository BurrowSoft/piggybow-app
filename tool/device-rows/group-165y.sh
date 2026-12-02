#!/usr/bin/env bash
# F-UNDO-1 (UX), kind=debug: master's Timeline delete snack and the
# keyboard, the part group-165x's UX-5 couldn't measure (its dump came before
# "Deleted." showed: the snack follows the sheet's close by about 1.5 s).
#   TU-1  Timeline delete by keyboard, one entry left: after Enter on Delete,
#         the dumps wait for "Undo"; the focus then; the Tabs to Undo (from
#         no focused button, the first Tab goes to the first one); that many
#         Tabs at once, a shot, Enter: the entry back?
#   TU-2  the same with no entry left
# Each with the snack's time on screen (pb-poll.sh).
. "$(dirname "$0")/lib.sh"
guard_emulator
trap 'A shell rm -f /data/local/tmp/pb-poll.sh /data/local/tmp/pb-h.raw /data/local/tmp/pb-p.raw >/dev/null 2>&1; echo "$(stamp) END: $PASSES pass, $FAILS fail"; rows_exit' EXIT
install_verify || exit $?

KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
keys(){ local c="" i; for i in $(seq 1 "$2"); do c="$c sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0; sleep 0.15;"; done; A shell "$c"; }
key(){ keys "$1" 1; sleep 1; }
# the uptime, read on the host (adb shell drops a quoted space: 165x's up() read nothing)
up(){ A shell cat /proc/uptime | tr -d '\r' | awk '{ print $1 }'; }
dt(){ awk -v a="$1" -v b="$2" 'BEGIN { printf "%.1f", a - b }'; }
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/165.xml >/dev/null 2>&1; A pull /sdcard/165.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/165.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 1; done; return 1; }
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }
center(){ att "$(node "$1" "$2")" bounds | sed -E 's/\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]/\1 \2 \3 \4/' | awk 'NF == 4 { print int(($1 + $3) / 2), int(($2 + $4) / 2) }'; }
focused_id(){ grep -oE '<node [^>]*focused="true"[^>]*>' "$OUT/$1.xml" | grep -oE 'resource-id="[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/'; }
buttons(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep 'clickable="true"' | grep 'focusable="true"' | sed -E 's/.* resource-id="([^"]*)".* content-desc="([^"]*)".*/\1|\2/'; }
focused_button(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" | grep 'focused="true"' | grep 'clickable="true"' | tail -1 | sed -E 's/.* resource-id="([^"]*)".* content-desc="([^"]*)".*/\1|\2/'; }

A push "$HERE/pb-poll.sh" /data/local/tmp/pb-poll.sh >/dev/null && A shell chmod 755 /data/local/tmp/pb-poll.sh
A shell screencap /data/local/tmp/pb-h.raw
SZ=$(A shell stat -c %s /data/local/tmp/pb-h.raw | tr -d '\r'); set -- $(A exec-out "head -c 8 /data/local/tmp/pb-h.raw" | od -An -tu4); W=$1; H=$2
HDR=$((SZ - W * H * 4)); OFFS=""; for xy in "540 1900" "540 2070" "200 2070"; do set -- $xy; OFFS="$OFFS $((HDR + ($2 * W + $1) * 4))"; done
# the poll runs in the background of THIS shell; poll_done waits for it here
# (165x read it from a $(…) subshell, which can't wait: 1 line read)
poll_start(){ A shell "/data/local/tmp/pb-poll.sh 30$OFFS" > "$OUT/poll-$1.txt" 2>&1 & POLL=$!; sleep 0.3; }
poll_done(){ wait "$POLL" 2>/dev/null; tr -d '\r' < "$OUT/poll-$1.txt" | awk -v t0="$2" '
  NF >= 2 { dark = 0; for (i = 2; i <= NF; i++) { split($i, a, ","); if (a[1] + a[2] + a[3] < 300) dark = 1 }
    if (dark) { if (f == "") { f = $1; b = pl } l = $1 } else if (f != "" && g == "") g = $1; pl = $1 }
  END { if (f == "") print "the snack never seen"; else printf "the snack seen %.1f s after Enter, gone by %.1f s: on screen %.1f to %.1f s", f - t0, (g == "" ? l : g) - t0, l - f, (g == "" ? l : g) - b }'; }

if ! MF_NAME=150s-y mf flows/pb1/150s_home.yaml || ! MF_NAME=165x-spends-y mf flows/pb1/165x_spends.yaml; then row TU-0 FAIL "the start or the two spends (flows 150s, 165x)"; exit 1; fi

# tu <row> <note>: delete that entry by keyboard, then reach Undo by keyboard
tu(){ local r=$1 note=$2 tg=$3 t F R N FB T0 T1 T2 BK U
  dump "$tg-tl"; R=$(grep -oE '<node [^>]*>' "$OUT/$tg-tl.xml" | grep -F "$note" | grep -oE 'resource-id="tl-row-[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/')
  [ -n "$R" ] || { row "$r" FAIL "no $note row"; return; }
  for t in $(seq 1 25); do key 15; dump "$tg-tab$t"; F=$(focused_id "$tg-tab$t"); [ "$F" = "$R" ] && break; done
  [ "$F" = "$R" ] || { row "$r" FAIL "Tab never reached $R (last '$F')"; return; }
  key 28; sleep 1
  for t in $(seq 1 30); do key 15; dump "$tg-stab$t"; F=$(focused_id "$tg-stab$t"); [ "$F" = edit-delete ] && break; done
  [ "$F" = edit-delete ] || { row "$r" FAIL "Tab never reached edit-delete in the sheet (last '$F')"; return; }
  poll_start "$tg"; T0=$(up); keys 28 1
  for t in 1 2 3 4; do dump "$tg-after"; grep -q 'content-desc="Undo"' "$OUT/$tg-after.xml" && break; done
  T1=$(up); FB=$(focused_button "$tg-after"); buttons "$tg-after" > "$OUT/$tg-after.buttons"
  U=$(grep -nE '\|Undo$' "$OUT/$tg-after.buttons" | head -1 | cut -d: -f1)
  if [ -z "$U" ]; then N="?"
  elif [ -z "$FB" ]; then N=$U
  else F=$(grep -nxF "$FB" "$OUT/$tg-after.buttons" | head -1 | cut -d: -f1); [ -n "$F" ] && [ "$U" -gt "$F" ] && N=$((U - F)) || N="?"; fi
  if [ "$N" != "?" ]; then keys 15 "$N"; snap "$tg-on-undo"; keys 28 1; fi; T2=$(up)
  sleep 1.5; dump "$tg-back"; [ -n "$(node "$tg-back" "$R")" ] && BK=yes || BK=no
  wait "$POLL" 2>/dev/null   # here, in this shell: a $(…) can't wait for it
  P=$(poll_done "$tg" "$T0")
  local M="Timeline delete by keyboard ($note): after Enter on Delete the focus on '${FB:-no button (the root)}', Undo seen in the dump $(dt "$T1" "$T0") s after Enter; the buttons: $(tr '\n' ' ' < "$OUT/$tg-after.buttons"); Tabs to Undo: $N; Tabs + Enter done $(dt "$T2" "$T0") s after Enter; the entry back: $BK; $P (poll-$tg.txt; shot $tg-on-undo)"
  [ "$BK" = yes ] && row "$r" PASS "$M" || row "$r" FAIL "$M"
}

if [ -z "$KBD" ]; then row TU-1 FAIL "no hardware keyboard device"; exit 1; fi
tu TU-1 Lunch y1
# TU-2: no entry left (Lunch deleted for good first, by touch, if it came
# back; its snack left to close on its own: no flow runs, so it does)
LR=$(grep -oE '<node [^>]*>' "$OUT/y1-tl.xml" | grep -F Lunch | grep -oE 'resource-id="tl-row-[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/')
if [ -n "$LR" ] && [ -n "$(node y1-back "$LR")" ]; then
  A shell input tap $(center y1-back "$LR"); sleep 2; dump y2-pre; DP=$(center y2-pre edit-delete)
  [ -n "$DP" ] && A shell input tap $DP; sleep 7
  echo "$(stamp) Lunch deleted by touch first (Delete at '${DP:-not found}')"
fi
tu TU-2 Coffee y2
