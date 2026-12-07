#!/usr/bin/env bash
# #227 (F3: the app's keyboard focus ring on the other families), kind debug,
# zone UTC. As group-158/217: Tab as the emulator's hardware keyboard's own
# events (`input keyevent` leaves Flutter out of its keyboard highlight mode).
# For each target, three raw screen captures (ring_px.pl): a = the target
# focused by Tab; c = one Tab on (the target not focused); b = Shift+Tab back
# to it, then a touch on a blank spot (the left margin). The ring counts when
# the dark pixels (luma < 90) round the target rise from c to a by at least
# its box's perimeter; it goes on touch when b falls back to c's level (within
# a quarter of the perimeter) while the dump still has the target focused.
#   KR-1 the Add sheet's category tile (add-cat-food)
#   KR-2 Home's goal card (goal-card; a goal Bike, 500, 0)
#   KR-3 the lock's keypad key (pin-key-5; the lock on, PIN 1357)
#   KR-4w Summary's period pill, the SELECTED segment (sum-week): its ring
#        OUTSIDE it, in the gutter (the new dark pixels more outside the
#        segment than inside)
#   KR-4m the UNSELECTED segment (sum-month): its ring INSIDE it
#   KR-5 the tab bar (tab-timeline)
#   KR-6 the Add sheet's Spent/Saved with SAVED focused (Spent selected): the
#        ring round the whole button (both halves' box); the focused half's
#        tint recorded (info, with the shot)
#   KR-7 onboarding's TextButton (onb-restore, a fresh install): its ring
#        inside its stadium
#   KR-8 Home's + Add (home-add, the FAB): its ring inside its shape
#   KR-<n>t each: a touch, then the ring gone and the focus kept (only after
#        its ring was seen: no pass by not looking)
# Run on master first (the control: no ring anywhere, only Flutter's faint
# overlay), then on the PR's landing head. KR-7 and KR-8 (added for #227's
# fix d1c59369): on master their ring is there but STAYS after a touch, so
# their control is KR-7t and KR-8t red (group-227n: those two alone).
# KR_ONLY="<rows>" runs only those (KR-3, KR-7, KR-8).
. "$(dirname "$0")/lib.sh"
guard_emulator
SHOW_IME=$(A shell settings get secure show_ime_with_hard_keyboard | tr -d '\r')
cleanup(){
  [ -n "$SHOW_IME" ] && [ "$SHOW_IME" != null ] && A shell settings put secure show_ime_with_hard_keyboard "$SHOW_IME" >/dev/null 2>&1
  rm -f "$OUT"/fr-*.raw
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A shell settings put secure show_ime_with_hard_keyboard 0
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
echo "$(stamp) the keyboard device: '${KBD:-none found}'"
[ -n "$KBD" ] || { row FR-0 FAIL "no hardware keyboard device: the ring can't be shown with input keyevent"; exit 1; }
tab(){ A shell "sendevent $KBD 1 15 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 0; sendevent $KBD 0 0 0"; sleep 1; }
dump(){ A shell uiautomator dump /sdcard/158.xml >/dev/null 2>&1; A pull /sdcard/158.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/158.xml; }
focused(){ # focused <tag>: "<id or desc> <x1,y1,x2,y2>" of the focused node (not the window)
  python3 - "$OUT/$1.xml" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read()
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    if 'focused="true"' not in n: continue
    rid = re.search(r'resource-id="([^"]*)"', n); rid = rid.group(1) if rid else ""
    d = re.search(r'content-desc="([^"]*)"', n); d = html.unescape(d.group(1)) if d else ""
    c = re.search(r'class="([^"]*)"', n); c = c.group(1) if c else ""
    t = re.search(r' text="([^"]*)"', n); t = html.unescape(t.group(1)) if t else ""
    if c == "android.widget.FrameLayout" and not rid and not d: continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    print("%s %s" % ((rid or d or t or c).replace(" ", "_"), ",".join(b.groups()) if b else "0,0,0,0")); break
else:
    print("none 0,0,0,0")
PY
}
key(){ A shell "sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0"; sleep 1; }
stab(){ A shell "sendevent $KBD 1 42 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 1; sendevent $KBD 0 0 0; sendevent $KBD 1 15 0; sendevent $KBD 0 0 0; sendevent $KBD 1 42 0; sendevent $KBD 0 0 0"; sleep 1; }
cap(){ A exec-out screencap > "${T:?}/$1.raw"; }
shot(){ A exec-out screencap -p > "$OUT/shots/227-$1.png"; }   # not via /sdcard: a file there gets a MediaStore row that outlives rm, and a later photo pick in the same job took it (0.3.1 C-new, 231t T-B)
idbox(){ perl "$HERE/dump_in.pl" "$OUT/$1.xml" "$2" bounds 2>/dev/null | tr ' ' ','; }   # x1,y1,x2,y2 or NOID/NODUMP
relaunch(){ A shell am force-stop "$P"; MF_NAME="137a-$1" mf flows/pb1/137a_relaunch.yaml; }
scan_ring(){ # scan_ring <row> <target id> <label> <last dump tag>: the target never shows as focused in the dump (Flutter
  # gives it focus without saying so): Tab once round, a capture per stop; a ring is the box gaining at least its
  # perimeter of dark px at one stop over the box's least dark one
  local row=$1 want=$2 label=$3 B k n mx=-1 mn=999999 km=0 ns="" PE x1 y1 x2 y2 BK
  B=$(idbox "$4" "$want"); printf '%s' "$B" | grep -qE '^[0-9]+,[0-9]+,[0-9]+,[0-9]+$' || { row "$row" FAIL "$label: Tab never showed $want focused in 40 presses, and it's not in the dump ($B)"; row "${row}t" FAIL "not reached"; return; }
  IFS=, read -r x1 y1 x2 y2 <<<"$B"; PE=$(( 2 * ((x2 - x1) + (y2 - y1)) ))
  for k in $(seq 1 16); do tab; cap "$row-s$k"; n=$(perl "$HERE/ring_px.pl" --count "${T:?}/$row-s$k.raw" "$B"); ns="$ns $n"
    [ "$n" -gt "$mx" ] && { mx=$n; km=$k; }; [ "$n" -lt "$mn" ] && mn=$n; done
  echo "$(stamp) $row: $want never focused in the dump; dark px in its box per Tab stop:$ns (most at stop $km)"
  if [ $((mx - mn)) -lt "$PE" ]; then row "$row" FAIL "$label: Flutter doesn't report its focus, so 16 Tab stops scanned (one cycle and more): the box's dark px never rose by its perimeter $PE at any stop (most +$((mx - mn)), stop $km): no ring"; row "${row}t" FAIL "not judged: no ring was seen to go"
  else cp "${T:?}/$row-s$km.raw" "${T:?}/$row-a.raw"
    for k in $(seq 1 16); do tab; cap "$row-a2"; n=$(perl "$HERE/ring_px.pl" --count "${T:?}/$row-a2.raw" "$B"); [ "$n" -ge $((mx - PE / 4)) ] && break; done
    shot "$row-focused"; A shell input tap 6 1300; sleep 1.2; cap "$row-b"; shot "$row-touched"
    BK=$(( $(perl "$HERE/ring_px.pl" --count "${T:?}/$row-b.raw" "$B") - mn ))
    row "$row" PASS "$label: Flutter doesn't report its focus, so 16 Tab stops scanned: at stop $km its box gained +$((mx - mn)) dark px over the least (perimeter $PE): a ring (shot 227-$row-focused)"
    if [ "$BK" -le $((PE / 4)) ]; then row "${row}t" PASS "$label: after a touch the ring is gone (+$BK over the unfocused, under a quarter of $PE; the focus can't be read from the dump; shot 227-$row-touched)"
    else row "${row}t" FAIL "$label: after a touch +$BK dark px over the unfocused (the ring stays?; shot 227-$row-touched)"; fi; fi
  rm -f "${T:?}/${row:?}-"s*.raw "${T:?}/${row:?}-"[ab].raw "${T:?}/${row:?}-a2.raw"
}
measure(){ # measure <row> <target id> <label> <box|out|in|union:<other id>>
  local row=$1 want=$2 label=$3 mode=$4 t F B B2 FT M RG BK PE IN OU TI ok=1 why=""
  for t in $(seq 1 40); do tab; dump "$row-t$t"; F=$(focused "$row-t$t"); [ "${F%% *}" = "$want" ] && break; done
  if [ "${F%% *}" != "$want" ]; then echo "$(stamp) $row: Tab never showed $want focused in 40 presses (last focus: ${F%% *})"; scan_ring "$row" "$want" "$label" "$row-t40"; return; fi
  B=${F#* }; cap "$row-a"; shot "$row-focused"
  tab; dump "$row-next"; cap "$row-c"
  stab; dump "$row-back"; F=$(focused "$row-back")
  if [ "${F%% *}" != "$want" ]; then row "$row" FAIL "$label: Shift+Tab didn't come back to $want (focus: ${F%% *})"; row "${row}t" FAIL "not reached"; return; fi
  A shell input tap 6 1300; sleep 1.2; cap "$row-b"; dump "$row-touched"; FT=$(focused "$row-touched"); shot "$row-touched"
  local box=$B tbox=""
  case "$mode" in union:*) B2=$(idbox "$row-t$t" "${mode#union:}"); if printf '%s' "$B2" | grep -qE '^[0-9]+,[0-9]+,[0-9]+,[0-9]+$'; then
      box=$(awk -v a="$B" -v b="$B2" 'BEGIN { split(a, p, ","); split(b, q, ","); printf "%d,%d,%d,%d", (p[1]<q[1]?p[1]:q[1]), (p[2]<q[2]?p[2]:q[2]), (p[3]>q[3]?p[3]:q[3]), (p[4]>q[4]?p[4]:q[4]) }'); tbox=$B
    else row "$row" FAIL "$label: the other half (${mode#union:}) not in the dump ($B2)"; row "${row}t" FAIL "not reached"; return; fi ;; esac
  M=$(perl "$HERE/ring_px.pl" "${T:?}/$row-a.raw" "${T:?}/$row-c.raw" "${T:?}/$row-b.raw" "$box" $tbox)
  rm -f "${T:?}/${row:?}-"[acb].raw
  echo "$(stamp) $row: $want at $B (measured box $box) after $t Tab(s); $M; after the touch the focus on '${FT%% *}'"
  RG=$(printf '%s' "$M" | grep -oE 'ring=-?[0-9]+' | cut -d= -f2); BK=$(printf '%s' "$M" | grep -oE 'back=-?[0-9]+' | cut -d= -f2)
  PE=$(printf '%s' "$M" | grep -oE 'perim=[0-9]+' | cut -d= -f2); IN=$(printf '%s' "$M" | grep -oE 'in=[0-9]+' | cut -d= -f2); OU=$(printf '%s' "$M" | grep -oE 'out=[0-9]+' | cut -d= -f2)
  TI=$(printf '%s' "$M" | grep -oE 'tint=[-0-9.?]+' | cut -d= -f2)
  [ -n "$RG" ] || { row "$row" FAIL "$label: the captures not read ($M)"; row "${row}t" FAIL "not read"; return; }
  [ "$RG" -ge "$PE" ] || { ok=0; why="no ring: dark px rose by $RG round it, its perimeter $PE (only Flutter's faint overlay?)"; }
  if [ $ok = 1 ] && [ "$mode" = out ] && [ "$OU" -le "$IN" ]; then ok=0; why="the ring not outside the selected segment: new dark px inside $IN, outside $OU"; fi
  if [ $ok = 1 ] && [ "$mode" = in ] && [ "$IN" -le "$OU" ]; then ok=0; why="the ring not inside the unselected segment: new dark px inside $IN, outside $OU"; fi
  if [ $ok = 1 ]; then row "$row" PASS "$label focused by Tab ($t): a ring (dark px +$RG round it, perimeter $PE; inside $IN, outside $OU; shot 227-$row-focused)"
  else row "$row" FAIL "$label focused by Tab ($t): $why (shot 227-$row-focused)"; fi
  [ -n "$TI" ] && row "${row}i" INFO "$label: the focused half's mean luma, focused against not: $TI (a tint is a negative number on a light page; shot 227-$row-focused)"
  if [ $ok = 0 ]; then row "${row}t" FAIL "not judged: no ring was seen to go"
  elif [ "$BK" -le $((PE / 4)) ] && [ "${FT%% *}" = "$want" ]; then row "${row}t" PASS "$label: after a touch the ring is gone (dark px +$BK over the unfocused, under a quarter of $PE) and the focus is still on it (shot 227-$row-touched)"
  else row "${row}t" FAIL "$label: after a touch dark px +$BK over the unfocused (the ring stays?), the focus on '${FT%% *}' (shot 227-$row-touched)"; fi
}

want_row(){ [ -z "${KR_ONLY:-}" ] || [[ " $KR_ONLY " == *" $1 "* ]]; }   # KR_ONLY (group-227k / 227n): only the rows named

# KR-7 first: onboarding's TextButton, on the fresh install before any start
if want_row KR-7; then
  A shell am start -n "$P/com.burrowsoft.piggybow.MainActivity" >/dev/null 2>&1; sleep 6
  # up to ~30 s for onboarding: a dump can come back empty while the app starts (run 47777708419); the emulator's
  # own "<app> isn't responding" (the launcher's, run 47772218694) is answered Close app (see below); the app's own, Wait, and recorded
  for k in $(seq 1 10); do
    dump kr7-start; [ -s "$OUT/kr7-start.xml" ] || { echo "$(stamp) KR-7: an empty dump ($k)"; sleep 2; continue; }
    grep -q 'resource-id="onb-restore"' "$OUT/kr7-start.xml" && break
    if grep -qE 'resource-id="android:id/aerr_(wait|close)"' "$OUT/kr7-start.xml"; then
      # Close app (the launcher's own dialog, never the app's: that's checked below) rather than Wait: after Wait the
      # dialog came back in all three runs on 67c5822e; a closed launcher restarts without it
      AB=close; grep -q 'resource-id="android:id/aerr_close"' "$OUT/kr7-start.xml" || AB=wait
      DN=$(grep -oE 'text="[^"]*responding[^"]*"' "$OUT/kr7-start.xml" | head -1)
      if printf '%s' "$DN" | grep -qi 'piggybow'; then AB=wait; APPANR="$DN"; fi   # the app's own ANR: never closed, only waited; a FAIL row (KR-7a) below
      WB=$(perl "$HERE/dump_in.pl" "$OUT/kr7-start.xml" "android:id/aerr_$AB" bounds 2>/dev/null); echo "$(stamp) KR-7: a system dialog: $DN; $AB"
      if printf '%s' "$WB" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$'; then set -- $WB; A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); fi
      sleep 2; A shell am start -n "$P/com.burrowsoft.piggybow.MainActivity" >/dev/null 2>&1
    fi
    sleep 2
  done
  snap 227-KR-7-start
  [ -n "${APPANR:-}" ] && row KR-7a FAIL "the app's own ANR dialog at the start ($APPANR): waited, never closed; an ANR from the app is a defect (shot 227-KR-7-start)"
  if grep -q 'resource-id="onb-restore"' "$OUT/kr7-start.xml" 2>/dev/null; then measure KR-7 onb-restore "onboarding's TextButton 'Moving from another phone?'" box
  else row KR-7 FAIL "onboarding's onb-restore not on the first screen (kr7-start.xml)"; row KR-7t FAIL "not reached"; fi
fi
if ! MF_NAME=150s-227 mf flows/pb1/150s_home.yaml; then row KR-0 FAIL "the start (flow 150s)"; exit 1; fi
if want_row KR-8; then
  relaunch kr8 && MF_NAME=227h-kr8 mf flows/pb1/227h_home.yaml -e TAB=home && measure KR-8 home-add "Home's + Add button (FAB)" box || row KR-8 FAIL "the relaunch to Home"
fi
if [ -z "${KR_ONLY:-}" ] || [[ " $KR_ONLY " == *" KR-"[1-6]* ]]; then # the six first rows: all, or those KR_ONLY names (group-227c)
want_row KR-2 && { MF_NAME=227g mf flows/pb1/227g_goal.yaml || row KR-0 INFO "flow 227g (the goal for KR-2) failed" ; }

want_row KR-5 && { relaunch kr5 && MF_NAME=227h-kr5 mf flows/pb1/227h_home.yaml -e TAB=home && measure KR-5 tab-timeline "the tab bar's Timeline" box || row KR-5 FAIL "the relaunch to Home" ; }
want_row KR-2 && { relaunch kr2 && MF_NAME=227h-kr2 mf flows/pb1/227h_home.yaml -e TAB=home && measure KR-2 goal-card "Home's goal card" box || row KR-2 FAIL "the relaunch to Home" ; }
want_row KR-4w && { relaunch kr4w && MF_NAME=227h-kr4w mf flows/pb1/227h_home.yaml -e TAB=summary && measure KR-4w sum-week "Summary's selected Week segment" out || row KR-4w FAIL "the relaunch to Summary" ; }
want_row KR-4m && { relaunch kr4m && MF_NAME=227h-kr4m mf flows/pb1/227h_home.yaml -e TAB=summary && measure KR-4m sum-month "Summary's unselected Month segment" in || row KR-4m FAIL "the relaunch to Summary" ; }
want_row KR-1 && { relaunch kr1 && MF_NAME=227a-kr1 mf flows/pb1/227a_add.yaml && measure KR-1 add-cat-food "the Add sheet's Food & drinks tile" box || row KR-1 FAIL "the Add sheet" ; }
want_row KR-6 && { relaunch kr6 && MF_NAME=227a-kr6 mf flows/pb1/227a_add.yaml && measure KR-6 add-seg-saved "the Add sheet's Spent/Saved with Saved focused" union:add-seg-spent || row KR-6 FAIL "the Add sheet" ; }
fi
# the lock last: every start after it asks for the PIN
want_row KR-3 || exit 0
if A shell am force-stop "$P" && MF_NAME=137a-kr3 mf flows/pb1/137a_relaunch.yaml && MF_NAME=114l-kr3 mf flows/pb1/114l_lock_on.yaml; then
  A shell am force-stop "$P"
  MF_NAME=227l mf flows/pb1/227l_locked.yaml && measure KR-3 pin-key-5 "the lock's keypad key 5" box || row KR-3 FAIL "the lock screen after a start (flow 227l)"
else row KR-3 FAIL "the lock on (flow 114l)"; fi
