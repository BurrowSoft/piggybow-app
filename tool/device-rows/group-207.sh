#!/usr/bin/env bash
# #207 (messages with a button: stay for keys, 8 s by touch; F-UNDO-1),
# kind=debug, zone UTC. The wait list's "Removed" message and its Undo
# (wants-undo), read from dumps about once a second (timings to ~2 s).
#   UT-1 by touch: Remove (⋮, Remove tapped by their nodes): the message is
#        there at 6 s and gone by 11 s (8 s), the row gone after it
#   UT-2 Android's "Time to take action" at 30 s (the emulator's
#        accessibility_interactive_ui_timeout_ms; Piggybow restarted after
#        setting it; reset after): by touch the message is there at 20 s and
#        gone by 34 s: the phone's answer through PiggybowActivity's
#        actionTimeout (AccessibilityManager.getRecommendedTimeoutMillis)
#   UT-3 by keyboard, with the setting back to its default: Tab to ⋮ (the
#        hardware keyboard's own events, as group-165u), Enter, Enter on
#        Remove: the Undo button takes the focus, the message is still there
#        at 15 s, and Enter on it brings the row back as it was
. "$(dirname "$0")/lib.sh"
guard_emulator
T_PREV=$(A shell settings get secure accessibility_interactive_ui_timeout_ms | tr -d '\r')
cleanup(){
  if [ -z "$T_PREV" ] || [ "$T_PREV" = null ]; then A shell settings delete secure accessibility_interactive_ui_timeout_ms >/dev/null 2>&1
  else A shell settings put secure accessibility_interactive_ui_timeout_ms "$T_PREV" >/dev/null 2>&1; fi
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
echo "$(stamp) Time to take action before the rows: '${T_PREV:-unset}'"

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
now(){ date -u +%s.%N; }
since(){ awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }'; }
snack_here(){ dump "$1" && [ -n "$(node "$1" wants-undo)" ]; }
watch(){ # watch <tag> <t0> <limit s>: dumps about once a second; WL "last there" and WG "first gone" (s after t0), or WG empty if still there at the limit
  WL=""; WG=""; local k s
  for k in $(seq 1 80); do
    s=$(since "$2")
    if snack_here "$1-w$k"; then WL=$s; else WG=$s; return 0; fi
    awk -v s="$s" -v l="$3" 'BEGIN { exit !(s >= l) }' && return 1
    sleep 0.5
  done; return 1
}
remove_touch(){ # remove_touch <tag> <want id>: ⋮ then Remove, by their nodes; T0 at the Remove tap
  local mp rp; dump "$1-list"; mp=$(center "$1-list" "want-row-menu-$2"); [ -n "$mp" ] || return 1
  A shell input tap $mp; sleep 1.5; dump "$1-menu"; rp=$(center "$1-menu" "want-remove-$2"); [ -n "$rp" ] || return 1
  T0=$(now); A shell input tap $rp
}
open_list(){ MF_NAME="165w-$1" mf flows/pb1/165w_open.yaml -e TAG="$1" && dump "$1-list"; }
ge(){ awk -v a="$1" -v b="$2" 'BEGIN { exit !(a != "" && a >= b) }'; }
le(){ awk -v a="$1" -v b="$2" 'BEGIN { exit !(a != "" && a <= b) }'; }

# --- set-up: three wants on the wait list (7 days each)
if ! MF_NAME=150s-207 mf flows/pb1/150s_home.yaml; then row UT-0 FAIL "the start (flow 150s)"; exit 1; fi
for w in "Bike bell:15" "Kettle:30" "Lamp:40"; do MF_NAME="165a-${w%%:*}" mf flows/pb1/165a_add_want.yaml -e NAME="${w%%:*}" -e AMOUNT="${w##*:}" -e DAYS=7 -e ASKS="Asks on "; done
open_list s || { row UT-0 FAIL "flow 165w (Me → Wait list)"; exit 1; }
I1=$(idof s-list "Bike bell"); I2=$(idof s-list "Kettle"); I3=$(idof s-list "Lamp"); L3=$(label s-list "$I3")
echo "$(stamp) Bike bell $I1; Kettle $I2; Lamp $I3 '$L3'"
[ -n "$I1" ] && [ -n "$I2" ] && [ -n "$I3" ] || { row UT-0 FAIL "the three wants not all on the list (s-list.xml)"; exit 1; }

# The message read from the screen's pixels, never through accessibility (a
# uiautomator dump goes through it: run 47106874430's dump-timed readings
# disagreed with #207 both ways): the snack bar's dark body at the bottom
# of the wait list (x 540, y 2060 on this 1080x2400 profile; the list's own
# background there is light).
bar_dark(){ # bar_dark <raw>: true when the snack bar's body is at the sample point
  python3 - "$1" <<'PY'
import sys, struct
d = open(sys.argv[1], "rb").read(); w, h = struct.unpack("<II", d[:8]); head = len(d) - w * h * 4
def luma(x, y):
    i = head + (y * w + x) * 4; return 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2]
pts = [(540, 2060), (300, 2060), (200, 1950)]
sys.exit(0 if sum(1 for p in pts if luma(*p) < 90) >= 2 else 1)
PY
}
watch_px(){ # watch_px <t0> <limit s>: screencaps about every half second; WL last there, WG first gone (s after t0)
  WL=""; WG=""; local s
  while :; do
    s=$(since "$1"); A exec-out screencap > "$T/w.raw" 2>/dev/null
    if bar_dark "$T/w.raw"; then WL=$s; else [ -n "$WL" ] && { WG=$s; return 0; }; fi
    awk -v s="$s" -v l="$2" 'BEGIN { exit !(s >= l) }' && return 1
    sleep 0.3
  done
}

# --- UT-1 by touch: about 8 s
if remove_touch ut1 "$I1"; then
  watch_px "$T0" 20; echo "$(stamp) UT-1 (pixels) the message last there at ${WL:-never} s, first gone at ${WG:-not by 20 s}"
  if ge "$WL" 6 && le "$WG" 11; then row UT-1 PASS "by touch: the Removed message on screen at $WL s and gone at $WG s after Remove (8 s; read from the screen's pixels)"
  else row UT-1 FAIL "by touch: the message last on screen at ${WL:-never} s, gone at ${WG:-not by 20 s} (want there at 6 s, gone by 11 s; read from the screen's pixels)"; fi
else row UT-1 FAIL "Bike bell's ⋮ or Remove not found (ut1-list.xml, ut1-menu.xml)"; fi

# --- UT-2 Time to take action: 30 s, through the native path
A shell settings put secure accessibility_interactive_ui_timeout_ms 30000
echo "$(stamp) Time to take action: $(A shell settings get secure accessibility_interactive_ui_timeout_ms | tr -d '\r') ms; Piggybow restarted"
A shell am force-stop "$P"
if MF_NAME=137a-ut2 mf flows/pb1/137a_relaunch.yaml && open_list ut2 && remove_touch ut2 "$I2"; then
  watch_px "$T0" 45; echo "$(stamp) UT-2 (pixels) the message last there at ${WL:-never} s, first gone at ${WG:-not by 45 s}"
  if ge "$WL" 20 && le "$WG" 34; then row UT-2 PASS "Android's Time to take action at 30 s: by touch the message on screen at $WL s and gone at $WG s (the phone's answer through PiggybowActivity's actionTimeout; read from the screen's pixels)"
  else row UT-2 FAIL "Time to take action at 30 s: the message last on screen at ${WL:-never} s, gone at ${WG:-not by 45 s} (want there at 20 s, gone by 34 s; read from the screen's pixels)"; fi
else row UT-2 FAIL "the relaunch, the wait list or Kettle's Remove (ut2-*.xml)"; fi

# --- UT-3 by keyboard, the setting back to its default
if [ -z "$T_PREV" ] || [ "$T_PREV" = null ]; then A shell settings delete secure accessibility_interactive_ui_timeout_ms >/dev/null 2>&1; else A shell settings put secure accessibility_interactive_ui_timeout_ms "$T_PREV"; fi
echo "$(stamp) Time to take action back to '$(A shell settings get secure accessibility_interactive_ui_timeout_ms | tr -d '\r')'; Piggybow restarted"
A shell am force-stop "$P"
K=""; F=""; FM=""; FU=""
if [ -z "$KBD" ]; then K="no hardware keyboard device"
elif ! { MF_NAME=137a-ut3 mf flows/pb1/137a_relaunch.yaml && open_list ut3; }; then K="the relaunch or the wait list"
else
  for t in $(seq 1 25); do key 15; dump "ut3-tab$t"; F=$(focused_id "ut3-tab$t"); [ "$F" = "want-row-menu-$I3" ] && break; done
  if [ "$F" != "want-row-menu-$I3" ]; then K="Tab never reached want-row-menu-$I3 (last '$F')"
  else
    key 28; dump ut3-menu; FM=$(focused_id ut3-menu)
    [ "$FM" = "want-remove-$I3" ] || { key 15; dump ut3-menu2; FM=$(focused_id ut3-menu2); }
    if [ "$FM" != "want-remove-$I3" ]; then K="after Enter on ⋮ the focus on '$FM', not want-remove-$I3"
    else
      # no dump while the message is new: a dump then can hold a half-built tree
      # (run 47115238561: at 1 s the dump had no Undo node while the shot showed
      # it with its focus ring). The message's life read from pixels to 16 s,
      # then the focus from a dump of the settled screen (with a shot beside it)
      T0=$(now); key 28; sleep 1; snap ut3-snack >/dev/null
      watch_px "$T0" 16; R=$?; S15=$(since "$T0"); snap ut3-16 >/dev/null; dump ut3-16; U16=$(grep -c 'resource-id="wants-undo"' "$OUT/ut3-16.xml" 2>/dev/null)
      FU=$(grep -oE '<node [^>]*resource-id="wants-undo"[^>]*>' "$OUT/ut3-16.xml" 2>/dev/null | grep -q 'focused="true"' && echo wants-undo || focused_id ut3-16)
      echo "$(stamp) UT-3 after Enter on Remove: on screen (pixels) to ${WL:-never} s, gone ${WG:-not by 16 s}; at $S15 s the dump has Undo: ${U16:-0}, the focus on '$FU'"
      if [ "$FU" != wants-undo ] || [ $R = 0 ] || ! ge "$WL" 15; then K="the focus after Remove on '$FU' (want wants-undo); the message on screen to ${WL:-never} s, gone at ${WG:-not by 16 s} (want still there at 15 s)"
      else
        key 28; sleep 2; dump ut3-back; B3=$(label ut3-back "$I3")
        [ -n "$B3" ] && [ "$B3" = "$L3" ] || K="Enter on Undo after $S15 s: the row back as '$B3' (want '$L3')"
      fi
      [ "${U16:-0}" -gt 0 ] || row UT-3a INFO "by keyboard, at $S15 s: the message and its focused Undo on screen (shot ut3-16), but the accessibility dump then has no wants-undo node (ut3-16.xml); at 1 s it had (ut3-snack.xml)"
    fi
  fi
fi
if [ -z "$K" ]; then row UT-3 PASS "by keyboard (Tab ×$t to ⋮, Enter, Enter on Remove): Undo took the focus, the message still on screen at $S15 s (default timing; pixels), and Enter on Undo brought the row back as it was ('$B3'; shots ut3-snack, ut3-16)"
else row UT-3 FAIL "$K"; fi
