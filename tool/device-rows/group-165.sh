#!/usr/bin/env bash
# #165 (the wait list: its screens, Home's card, what was let go), kind=debug,
# zone Asia/Bangkok, the clock moved day by day by root (as group-122; each
# jump, then a relaunch with the journal kept, flow 137a, which dismisses the
# launcher's ANR dialog).
#   WL-1  1 Dec: Me → Wait list → Add something: Headphones, about 80, wait
#         1 day; its row "Asks tomorrow"
#   WL-2  the same day: no Still want it? card on Home
#   WL-3  2 Dec: the card names Headphones; Let it go → "Let go. $80.00 not
#         spent."; the card goes; Summary's month: "Wants you let go: $80.00"
#   WL-4  Shoes, 50, 1 day; 3 Dec: Yes, add it → the Add sheet on a spend
#         of 50 with the note Shoes; Add → Timeline has it
#   WL-5  Book, 20, 1 day; 4 Dec: Ask me tomorrow → no card that day; 5 Dec:
#         the card again; let go: Summary adds up to $100.00
#   WL-6  Bike bell, 15, wait 7 days: its row "Asks on …"; 6 Dec: no card
#   WL-7n/t/k/s  the row's menu (F-165-1), Remove by touch, by keyboard, a Remove kept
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
next_day(){ day "$1" 2026; MF_NAME="165-relaunch-$1" mf flows/pb1/137a_relaunch.yaml; }
add_want(){ MF_NAME="165a-$1" mf flows/pb1/165a_add_want.yaml -e NAME="$1" -e AMOUNT="$2" -e DAYS="$3" -e ASKS="$4"; }

day 1201 2026
if ! MF_NAME=150s-165 mf flows/pb1/150s_home.yaml; then row WL-0 FAIL "the start"; exit 1; fi

# WL-1, WL-2
if add_want Headphones 80 1 "Asks tomorrow"; then row WL-1 PASS "Headphones, about 80, wait 1 day: its row reads 'Asks tomorrow' (shot 165-list-Headphones)"; else row WL-1 FAIL "flow 165a (Headphones)"; fi
if MF_NAME=165n-1201 mf flows/pb1/165n_no_card.yaml; then row WL-2 PASS "the day it was added: no Still want it? card"; else row WL-2 FAIL "a card on the day it was added"; fi

# WL-3
if next_day 1202 && MF_NAME=165h-Headphones mf flows/pb1/165h_home_card.yaml -e NAME=Headphones \
   && MF_NAME=165l-Headphones mf flows/pb1/165l_let_go.yaml -e NAME=Headphones \
        -e 'LETGO_RX=(?s).*Let go\. \$80\.00 not spent\..*' -e 'SUM_RX=(?s).*Wants you let go: \$80\.00.*'; then
  row WL-3 PASS "the next day the card asks about Headphones; Let it go: 'Let go. \$80.00 not spent.', the card gone; Summary's month 'Wants you let go: \$80.00' (shots 165-*)"
else
  row WL-3 FAIL "the card, Let it go or Summary (the step is in the flows' logs)"
fi

# WL-4
if add_want Shoes 50 1 "Asks tomorrow" && next_day 1203 && MF_NAME=165h-Shoes mf flows/pb1/165h_home_card.yaml -e NAME=Shoes \
   && mf flows/pb1/165y_yes.yaml -e NAME=Shoes -e AMOUNT=50; then
  row WL-4 PASS "Yes, add it: the Add sheet on a spend of 50 with the note Shoes; Add put it on Timeline (shot 165-yes-sheet)"
else
  row WL-4 FAIL "Shoes: the card, Yes or the sheet (the step is in the flows' logs)"
fi

# WL-5
if add_want Book 20 1 "Asks tomorrow" && next_day 1204 && MF_NAME=165h-Book mf flows/pb1/165h_home_card.yaml -e NAME=Book \
   && mf flows/pb1/165t_later.yaml && next_day 1205 && MF_NAME=165h-Book-2 mf flows/pb1/165h_home_card.yaml -e NAME=Book \
   && MF_NAME=165l-Book mf flows/pb1/165l_let_go.yaml -e NAME=Book \
        -e 'LETGO_RX=(?s).*Let go\. \$20\.00 not spent\..*' -e 'SUM_RX=(?s).*Wants you let go: \$100\.00.*'; then
  row WL-5 PASS "Book: Ask me tomorrow took the card away that day; the next day it asked again; let go, Summary's month adds up to 'Wants you let go: \$100.00'"
else
  row WL-5 FAIL "Book: the card, Ask me tomorrow, or the next day (the step is in the flows' logs)"
fi

# WL-6
if add_want "Bike bell" 15 7 "Asks on " && next_day 1206 && MF_NAME=165n-1206 mf flows/pb1/165n_no_card.yaml; then
  row WL-6 PASS "Bike bell, wait 7 days: its row reads 'Asks on …'; the next day no card for it"
else
  row WL-6 FAIL "Bike bell (7 days): the row or the next day (the step is in the flows' logs)"
fi

# WL-7 (UX, after 48bbc56; F-165-1's fix): the row's ⋮ menu is a node of its
# own and the row's label is unchanged; Remove from the menu by touch and by
# keyboard, each undone, the row back exactly as it was; then a Remove kept,
# and Summary's let-go total unchanged by it (Remove deletes the want; it
# isn't an answer). Bike bell (WL-6) is the want.
#   WL-7n  want-row-menu-<id>: a node apart from want-row-<id>, clickable; the
#          row's label the same as on ba9b91e (nothing of the menu merged in);
#          a tap on the row still opens the question (want-dialog)
#   WL-7t  by touch: ⋮ → Remove → the row gone, Undo → back as it was
#   WL-7k  by keyboard (the hardware keyboard's own events): Tab to ⋮ (the
#          ring, shot wl7-kbd-dots), Enter, the focus on Remove (the ring, shot
#          wl7-kbd-menu), Enter → the row gone; Undo → back as it was
#   WL-7s  a Remove kept: the snack closes, the row stays gone after a
#          relaunch; Summary's let-go the same as before WL-7
# On ba9b91e (run 46877990540) the row was one merged node, with no node for
# its menu: F-165-1.
ROW_ON_BA9B91E='Bike bell&#10;$15.00 · Asks on Sat, Dec 12'
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
key(){ A shell "sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0"; sleep 1; }
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/165.xml >/dev/null 2>&1; A pull /sdcard/165.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/165.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
inside(){ # inside <tag> <resource-id>: the texts inside that node's bounds, joined
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read(); want = sys.argv[2]; nodes = []; box = None
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', n); rid = rid.group(1) if rid else ""
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r' content-desc="([^"]*)"', n)
    lab = html.unescape((t.group(1) if t else "") or (d.group(1) if d else ""))
    if b:
        bb = tuple(map(int, b.groups())); nodes.append((bb, lab))
        if rid == want and box is None: box = bb
if box: print(" | ".join(l for bb, l in nodes if l and bb[0] >= box[0] and bb[1] >= box[1] and bb[2] <= box[2] and bb[3] <= box[3]))
PY
}
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }  # node <tag> <resource-id>: its <node …>
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }    # att <node> <attribute>
focused_id(){ grep -oE '<node [^>]*focused="true"[^>]*>' "$OUT/$1.xml" | grep -oE 'resource-id="[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/'; }
row_label(){ att "$(node "$1" "want-row-$ID")" content-desc; }
undo_tap(){ # tap the snack's Undo (from the dump <tag>); prints the point
  local b; b=$(att "$(node "$1" wants-undo)" bounds)
  [ -n "$b" ] || return 1
  set -- $(printf '%s' "$b" | sed -E 's/\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]/\1 \2 \3 \4/')
  A shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)); echo "$((($1 + $3) / 2)),$((($2 + $4) / 2))"
}
echo "$(stamp) a screen reader on this image: $(A shell pm list packages 2>/dev/null | tr -d '\r' | grep -ciE 'talkback|accessibility') package(s)"

MF_NAME=165u-before mf flows/pb1/165u_summary.yaml -e TAG=before-remove && dump wl7-sum0; LG0=$(inside wl7-sum0 sum-let-go)
if ! MF_NAME=165w-wl7 mf flows/pb1/165w_open.yaml -e TAG=wl7; then
  for r in WL-7n WL-7t WL-7k WL-7s; do row $r FAIL "flow 165w (Me → Wait list)"; done
else
  dump wl7-list
  ID=$(grep -oE '<node [^>]*>' "$OUT/wl7-list.xml" | grep -F 'content-desc="Bike bell' | grep -oE 'resource-id="want-row-[^"]+"' | grep -v 'want-row-menu-' | head -1 | sed -E 's/^resource-id="want-row-(.*)"$/\1/')
  [ -n "$ID" ] || ID=$(grep -oE 'resource-id="want-row-[^"]+"' "$OUT/wl7-list.xml" | grep -v 'want-row-menu-' | tail -1 | sed -E 's/^resource-id="want-row-(.*)"$/\1/')
  RN=$(node wl7-list "want-row-$ID"); MN=$(node wl7-list "want-row-menu-$ID"); ROW0=$(row_label wl7-list)
  echo "$(stamp) WL-7 the want $ID"; echo "  the row:  ${RN:-none}"; echo "  the menu: ${MN:-none}"; echo "  Summary's let-go before: '$LG0'"

  # WL-7n
  N=""
  [ -n "$MN" ] || N="no want-row-menu-$ID node;"
  [ -z "$MN" ] || [ "$(att "$MN" clickable)" = true ] || N="$N the menu's node not clickable;"
  [ -z "$MN" ] || [ "$(att "$MN" bounds)" != "$(att "$RN" bounds)" ] || N="$N the menu's bounds = the row's;"
  [ "$ROW0" = "$ROW_ON_BA9B91E" ] || N="$N the row's label '$ROW0', on ba9b91e '$ROW_ON_BA9B91E';"
  if [ -n "$ID" ] && MF_NAME=165q-row-tap mf flows/pb1/165q_row_tap.yaml -e ID="$ID"; then :; else N="$N flow 165q (a tap on the row: the question);"; fi
  if [ -z "$N" ]; then
    row WL-7n PASS "the menu its own node (want-row-menu-$ID, clickable, bounds $(att "$MN" bounds); the row's $(att "$RN" bounds)), its label '$(att "$MN" content-desc)'; the row's label as on ba9b91e ('$ROW0'); a tap on the row: the question dialog (shot 165-row-tap)"
  else
    row WL-7n FAIL "$N"
  fi

  # WL-7t
  if [ -n "$MN" ] && MF_NAME=165r-touch mf flows/pb1/165r_remove_touch.yaml -e ID="$ID"; then
    dump wl7-touch-back; ROW1=$(row_label wl7-touch-back)
    if [ "$ROW1" = "$ROW0" ]; then row WL-7t PASS "⋮ → Remove: the row gone, Undo in the snack; Undo: the row back, the same id and label ('$ROW1') (shots 165-removed-touch, 165-undone-touch)"
    else row WL-7t FAIL "back with the label '$ROW1', not '$ROW0'"; fi
  else row WL-7t FAIL "flow 165r (⋮ → Remove → Undo), or no menu node"; fi

  # WL-7k
  K=""; F=""; FM=""
  if [ -z "$KBD" ]; then K="no hardware keyboard device"
  elif [ -z "$MN" ]; then K="no menu node"
  else
    for t in $(seq 1 25); do key 15; dump "wl7-tab$t"; F=$(focused_id "wl7-tab$t"); [ "$F" = "want-row-menu-$ID" ] && break; done
    if [ "$F" != "want-row-menu-$ID" ]; then K="Tab never reached want-row-menu-$ID (last '$F')"
    else
      snap wl7-kbd-dots
      key 28; sleep 1; dump wl7-menu; FM=$(focused_id wl7-menu)
      [ "$FM" = "want-remove-$ID" ] || { key 15; dump wl7-menu2; FM=$(focused_id wl7-menu2); }
      snap wl7-kbd-menu
      if [ "$FM" != "want-remove-$ID" ]; then K="after Enter on ⋮ the focus on '$FM', not want-remove-$ID"
      else
        key 28; sleep 1; dump wl7-kbd-removed
        if [ -n "$(node wl7-kbd-removed "want-row-$ID")" ]; then K="Enter on Remove: the row still there"
        else
          U=$(undo_tap wl7-kbd-removed) || U=""
          sleep 2; dump wl7-kbd-back; ROW2=$(row_label wl7-kbd-back)
          if [ -z "$U" ]; then K="no Undo in the snack after the keyboard's Remove"
          elif [ "$ROW2" != "$ROW0" ]; then K="Undo (at $U): the row back as '$ROW2', not '$ROW0'"; fi
        fi
      fi
    fi
  fi
  if [ -z "$K" ]; then row WL-7k PASS "Tab ×$t to ⋮ (focused want-row-menu-$ID; the ring: shot wl7-kbd-dots), Enter: the menu, the focus on want-remove-$ID (the ring: shot wl7-kbd-menu), Enter: the row gone; Undo: back, the same label ('$ROW2')"
  else row WL-7k FAIL "$K"; fi

  # WL-7s
  S=""
  if [ -n "$MN" ] && MF_NAME=165k-keep mf flows/pb1/165k_remove_keep.yaml -e ID="$ID"; then :; else S="flow 165k (a Remove kept, then a relaunch);"; fi
  MF_NAME=165u-after mf flows/pb1/165u_summary.yaml -e TAG=after-remove && dump wl7-sum1; LG1=$(inside wl7-sum1 sum-let-go)
  [ -n "$LG0" ] && [ "$LG0" = "$LG1" ] || S="$S Summary's let-go '$LG0' before, '$LG1' after;"
  if [ -z "$S" ]; then row WL-7s PASS "a Remove kept: the snack closed, the row gone, still gone after a relaunch (shots 165-removed-kept, 165-gone-relaunch); Summary's let-go the same ('$LG0' → '$LG1')"
  else row WL-7s FAIL "$S"; fi
fi
