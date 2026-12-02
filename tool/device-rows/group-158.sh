#!/usr/bin/env bash
# #158 retro (UX: its device proof; it landed on a waiver): the theme's
# keyboard focus ring on a back button, a chip, the + button and a switch,
# with Tab sent as the emulator's hardware keyboard's own events (`input
# keyevent` leaves Flutter out of its keyboard highlight mode: no ring). The
# on-screen keyboard is off beside the hardware one, as on a phone with a
# keyboard attached. kind=debug, zone UTC.
# For each target: Tab until it has the focus (the accessibility dump), a
# shot (looked at), then one Tab more; the dark pixels (luma < 90) in the
# target's box grown by 10 px, focused against just after, should rise by
# at least its perimeter (a ring drawn round it). If the next Tab moved the
# target, that check is INFO and the shot decides.
#   FR-1  Categories' back button (no id: "Back")
#   FR-2  the add sheet's Worth it chip (add-feel-worth)
#   FR-3  Timeline's + button (tl-add)
#   FR-4  Me's "How did yesterday feel?" switch (me-yesterday-feel)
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
dark(){ # dark <raw> <x1,y1,x2,y2>: dark pixels in that box grown by 10 px
  python3 - "$1" "$2" <<'PY'
import sys, struct
d = open(sys.argv[1], "rb").read()
w, h = struct.unpack("<II", d[:8]); head = len(d) - w * h * 4
x1, y1, x2, y2 = map(int, sys.argv[2].split(","))
x1, y1, x2, y2 = max(0, x1 - 10), max(0, y1 - 10), min(w - 1, x2 + 10), min(h - 1, y2 + 10)
n = 0
for y in range(y1, y2 + 1):
    base = head + y * w * 4
    for x in range(x1, x2 + 1):
        i = base + x * 4
        if 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2] < 90: n += 1
print(n)
PY
}
ring_row(){ # ring_row <row> <target (id or desc)> <label>
  local row=$1 want=$2 label=$3 F="none" t B A2 B2 dA dB per
  for t in $(seq 1 40); do
    tab; dump "$row-tab$t"; F=$(focused "$row-tab$t")
    echo "${F%% *}" | grep -qE "^($want)$" && break
  done
  if ! echo "${F%% *}" | grep -qE "^($want)$"; then row "$row" FAIL "$label: Tab never reached it in 40 presses (last focus: ${F%% *})"; return; fi
  B=${F#* }
  A shell screencap -p /sdcard/158.png; A pull /sdcard/158.png "$OUT/shots/158-$row.png" >/dev/null 2>&1; A shell rm -f /sdcard/158.png
  A exec-out screencap > "$OUT/fr-$row-on.raw"
  tab; dump "$row-next"; B2=$(focused "$row-next")
  A exec-out screencap > "$OUT/fr-$row-off.raw"
  # the target's box after the next Tab, to know whether it moved
  A2=$(python3 - "$OUT/$row-next.xml" "$want" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read(); want = sys.argv[2]
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', n); rid = rid.group(1) if rid else ""
    d = re.search(r'content-desc="([^"]*)"', n); d = html.unescape(d.group(1)).replace(" ", "_") if d else ""
    t = re.search(r' text="([^"]*)"', n); t = html.unescape(t.group(1)).replace(" ", "_") if t else ""
    if any(v and re.fullmatch(want, v) for v in (rid, d, t)):
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n); print(",".join(b.groups())); break
PY
)
  dA=$(dark "$OUT/fr-$row-on.raw" "$B"); dB=$(dark "$OUT/fr-$row-off.raw" "$B")
  per=$(echo "$B" | awk -F, '{ print 2 * (($3 - $1) + ($4 - $2)) }')
  echo "$(stamp) $row: focused $want at $B after $t Tab(s); dark px focused $dA, after the next Tab ($(echo "${B2%% *}")) $dB; the box then ${A2:-gone}; perimeter $per"
  # moved: any edge more than 8 px away (a focused chip's box grows a few px: run 46830075474)
  MOVED=$(awk -v a="$A2" -v b="$B" 'BEGIN { n = split(a, x, ","); split(b, y, ","); if (n != 4) { print 1; exit } for (i = 1; i <= 4; i++) { d = x[i] - y[i]; if (d < 0) d = -d; if (d > 8) { print 1; exit } } print 0 }')
  if [ "$MOVED" = 1 ]; then
    row "$row" INFO "$label focused by Tab ($t) (shot 158-$row): the next Tab moved it, so the pixel check is skipped; the shot decides"
  elif [ $((dA - dB)) -ge "$per" ]; then
    row "$row" PASS "$label focused by Tab ($t): a ring drawn round it (dark px $dA focused, $dB after the next Tab; perimeter $per; shot 158-$row)"
  else
    row "$row" FAIL "$label focused by Tab ($t), but no ring found (dark px $dA focused, $dB after; perimeter $per; shot 158-$row)"
  fi
}

MF_NAME=158a mf flows/pb1/158a_start.yaml || { row FR-0 FAIL "the start"; exit 1; }
MF_NAME=158c mf flows/pb1/158c_categories.yaml && ring_row FR-1 Back "Categories' back button" || row FR-1 FAIL "flow 158c"
MF_NAME=158t mf flows/pb1/158t_timeline.yaml && ring_row FR-3 tl-add "Timeline's + button" || row FR-3 FAIL "flow 158t"
MF_NAME=158s mf flows/pb1/158s_sheet.yaml && ring_row FR-2 add-feel-worth "the add sheet's Worth it chip" || row FR-2 FAIL "flow 158s"
MF_NAME=158m mf flows/pb1/158m_me.yaml && ring_row FR-4 "me-yesterday-feel|How_did_yesterday_feel.*" "Me's How did yesterday feel? switch" || row FR-4 FAIL "flow 158m"
