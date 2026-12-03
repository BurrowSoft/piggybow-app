#!/usr/bin/env bash
# #217 (the app's keyboard focus ring on list rows and switches; F-158-1),
# kind=debug, zone UTC. group-158's way: Tab as the emulator's hardware
# keyboard's own events, the dark pixels in the row's box (luma < 90),
# focused against just after the next Tab, must rise by at least the box's
# perimeter (a ring drawn round it); a shot of each (looked at).
#   FR-4 Me's "How did yesterday feel?" switch row (on master: no ring, F-158-1)
#   FR-5 Me's Home currency row (me-currency)
#   FR-6 Me's letters switch row (me-letters)
#   FE-<n> the curved-edge check: the leftmost and rightmost columns whose
#        pixels turned dark with the focus, as px and dp from each screen
#        edge, must be 4 dp or more in (0.25 dp allowed for anti-aliasing),
#        so the ring never sits on a phone's curved edge (UX: the ring drawn
#        inset 4 dp with rounded corners; on 2e1fac8f it read 0 dp, run
#        47104492277)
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
  ED=$(edges "$OUT/fr-$row-on.raw" "$OUT/fr-$row-off.raw" "$B")
  EL=$(printf '%s' "$ED" | grep -oE '\(([0-9.]+) dp\) from the left' | grep -oE '[0-9.]+'); ER=$(printf '%s' "$ED" | grep -oE '\(([0-9.]+) dp\) from the right' | grep -oE '[0-9.]+')
  if [ -n "$EL" ] && [ -n "$ER" ] && awk -v l="$EL" -v r="$ER" 'BEGIN { exit !(l >= 3.75 && r >= 3.75) }'; then row "FE-${row#FR-}" PASS "$label: the ring inset from the screen's edges, off any curve: its side lines $ED (want 4 dp or more, 0.25 dp allowed for the line's anti-aliasing)"
  else row "FE-${row#FR-}" FAIL "$label: the ring's side lines $ED (want 4 dp or more from each edge, so they never sit on a curved screen edge)"; fi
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

DPI=$(A shell wm density | tr -d '\r' | grep -oE '[0-9]+' | tail -1)
edges(){ # edges <on.raw> <off.raw> <x1,y1,x2,y2>: the leftmost and rightmost columns that turned dark with the focus, as insets from the screen's edges
  python3 - "$1" "$2" "$3" "${DPI:-420}" <<'PY'
import sys, struct
on = open(sys.argv[1], "rb").read(); off = open(sys.argv[2], "rb").read(); dpi = int(sys.argv[4])
w, h = struct.unpack("<II", on[:8]); head = len(on) - w * h * 4
x1, y1, x2, y2 = map(int, sys.argv[3].split(","))
x1, y1, x2, y2 = max(0, x1 - 10), max(0, y1 - 10), min(w - 1, x2 + 10), min(h - 1, y2 + 10)
def dark(d, i): return 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2] < 90
cols = []
for x in range(x1, x2 + 1):
    n = 0
    for y in range(y1, y2 + 1):
        i = head + (y * w + x) * 4
        if dark(on, i) and not dark(off, i): n += 1
    if n >= (y2 - y1) // 3: cols.append(x)   # a side line: dark down a third of the box or more
if not cols:
    print("not found (no column turned dark down a third of the box)")
else:
    l, r = cols[0], cols[-1]; dp = lambda px: px * 160.0 / dpi
    print("at x %d and %d of %d px: %d px (%.1f dp) from the left edge, %d px (%.1f dp) from the right (density %d)" % (l, r, w, l, dp(l), w - 1 - r, dp(w - 1 - r), dpi))
PY
}

# Each row from a fresh launch: Tab moves down only, so a row above the last focus is never reached (run 47104492277, FR-6)
fresh_me(){ A shell am force-stop "$P"; MF_NAME="137a-fr$1" mf flows/pb1/137a_relaunch.yaml && MF_NAME="158m-$1" mf flows/pb1/158m_me.yaml; }

MF_NAME=158a mf flows/pb1/158a_start.yaml || { row FR-0 FAIL "the start"; exit 1; }
MF_NAME=158m mf flows/pb1/158m_me.yaml && ring_row FR-4 "me-yesterday-feel|How_did_yesterday_feel.*" "Me's How did yesterday feel? switch row" || row FR-4 FAIL "flow 158m"
fresh_me 5 && ring_row FR-5 "me-currency" "Me's Home currency row" || row FR-5 FAIL "flow 158m (FR-5)"
fresh_me 6 && ring_row FR-6 "me-letters" "Me's letters switch row" || row FR-6 FAIL "flow 158m (FR-6)"
