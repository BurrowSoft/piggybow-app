#!/usr/bin/env bash
# #213 (F-WG-1: Delete everything clears the home-screen widget's store,
# whatever Plus says), kind=plus-owned with switch_kind=debug (Plus not in
# the build at all, so the widget's sync isn't mounted; the same data), zone
# UTC. (plus-rows isn't it: Plus is in that build, its sync rewrites the
# snapshot to the "plus" state; run 47099265288.) The widget's store is
# shared_prefs/piggybow_widget.xml (its last snapshot: today's spend, a goal's
# name). A listing that can't be read is "unread", a FAIL, never a pass.
#   WG-1 Plus on: a first spend (5), the widget placed, Piggybow opened and
#        left: piggybow_widget.xml exists and holds the spend ("$5.00")
#   WG-0 (precondition) the build without Plus (debug) in place (the same
#        uid): the snapshot is still there with the spend (no sync rewrites it)
#   WG-2 Plus off: Delete everything → shared_prefs listed: no
#        piggybow_widget.xml; the widget's face read before and after (info)
# Run on master's build too, as the control: there WG-2 is expected to FAIL
# (the snapshot left behind: F-WG-1).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
LAUNCHER=$(A shell cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | tr -d '\r' | tail -1)
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1); SW=${W% *}; SH=${W#* }
echo "$(stamp) device: $(A shell date -u | tr -d '\r'), launcher $LAUNCHER, screen ${SW}x$SH"

# --- the screen ---------------------------------------------------------
dump(){ # dump <tag>: the accessibility tree, retried while the screen settles
  local k
  for k in 1 2 3 4; do
    rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/205.xml >/dev/null 2>&1; A pull /sdcard/205.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/205.xml
    [ -s "$OUT/$1.xml" ] && grep -q "<node " "$OUT/$1.xml" && return 0
    sleep 2
  done
  return 1
}
at(){ # at <tag> <regex on text or content-desc>: "x y count" of the first match's centre
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read(); want = re.compile(sys.argv[2])
hits = []
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r' content-desc="([^"]*)"', n)
    lab = html.unescape((t.group(1) if t else "") or (d.group(1) if d else ""))
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if b and lab and want.fullmatch(lab):
        x1, y1, x2, y2 = map(int, b.groups()); hits.append(((x1 + x2) // 2, (y1 + y2) // 2))
print("%d %d %d" % (hits[0][0], hits[0][1], len(hits)) if hits else "0 0 0")
PY
}
rid(){ # rid <tag> <regex on resource-id>: "x y" of the first such node's centre, or nothing
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys
x = open(sys.argv[1], encoding="utf-8").read(); want = re.compile(sys.argv[2])
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    r = re.search(r' resource-id="([^"]*)"', n); b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if r and b and want.fullmatch(r.group(1)):
        x1, y1, x2, y2 = map(int, b.groups()); print((x1 + x2) // 2, (y1 + y2) // 2); break
PY
}
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }
home(){ A shell input keyevent KEYCODE_HOME; sleep 2; }
back(){ A shell input keyevent KEYCODE_BACK; sleep 1.5; }
in_front(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 topResumedActivity | grep -q "$P/"; }
front(){ A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 5; }

sheet(){ # sheet <tag> [secs]: "lock <sheet nodes in view> -" | "<spent|other> <add-submit nodes> <amount text|<not in view>>" | "none 0 -"
  local k n=${2:-15} c t s
  for k in $(seq 1 "$n"); do
    dump "$1"
    if grep -q 'resource-id="lock-screen"' "$OUT/$1.xml"; then
      c=$(grep -oE 'resource-id="add-(submit|amount|note)"' "$OUT/$1.xml" | wc -l | tr -d ' ')
      echo "lock $c -"; return 0
    fi
    # the sheet by its pinned Add button (always in view; the amount can be
    # scrolled out of the dump: run 47012912950's LA-6w)
    c=$(grep -oE 'resource-id="add-submit"' "$OUT/$1.xml" | wc -l | tr -d ' ')
    if [ "$c" -gt 0 ]; then
      s=other; [ "$(att "$(node "$1" add-seg-spent)" selected)" = true ] && s=spent
      if [ -n "$(node "$1" add-amount)" ]; then t=$(att "$(node "$1" add-amount)" text); t=${t:-<empty>}; else t="<not in view>"; fi
      echo "$s $c $t"; return 0
    fi
    sleep 1
  done
  echo "none 0 -"
}
add_ok(){ # add_ok <sheet result>: on Spent, one sheet, the amount empty
  local s c t; read -r s c t <<<"$1"
  [ "$s" = spent ] && [ "$c" = 1 ] && [ "$t" != "<not in view>" ] && ! printf '%s' "$t" | grep -q '[0-9]'
}
close_sheet(){ # close_sheet <tag>: Back until the sheet is gone (2 at most: the keyboard first); "closed" or what's left
  local k
  for k in 1 2; do back; dump "$1"
    if ! grep -q 'resource-id="add-submit"' "$OUT/$1.xml"; then   # gone, and Piggybow still there under it (not left)
      in_front && grep -qE 'resource-id="(tab-home|tab-timeline|tab-summary|tab-me)"' "$OUT/$1.xml" && { echo closed; return 0; }
      echo "gone, but Piggybow not on its tabs"; return 1
    fi
  done
  echo "still open"; return 1
}
entries(){ # the journal's live entries, or "unread" (never a 0 from a file not read)
  local out n; out=$(journal_all "$1") || { echo unread; return; }
  n=$(printf '%s\n' "$out" | awk '$1=="entries"{print $2}'); echo "${n:-0}"
}
tab_sel(){ [ "$(att "$(node "$1" "$2")" selected)" = true ]; }
stamp_of(){
  local f=${1:-}
  if [ -z "$f" ]; then f="$T/notif-now.txt"; A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$f"; fi
  awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$f" | grep -oE '(when|mCreationTimeMs|mUpdateTimeMs|postTime)=[0-9]+' | sort -u | tr '\n' ' '
}
sched_first(){ A shell run-as "$P" cat shared_prefs/scheduled_notifications.xml 2>/dev/null | tr -d '\r' | sed 's/&quot;/"/g' | grep -oE '"scheduledDateTime":"[^"]*"' | cut -d'"' -f4 | sort | head -1; }
fire_next(){ # fire_next <tag>: the reminder made to post soon (the clock moved, Piggybow restarted); wait for it
  local first secs at before got="" i
  first=$(sched_first); [ -n "$first" ] || { echo "$(stamp) $1: nothing scheduled"; return 1; }
  secs=$(date -u -d "$(echo "$first" | cut -c1-19 | tr T ' ') UTC" +%s) || return 1
  at=$((secs - 150)); before=$(stamp_of)
  A shell date -u "$(date -u -d "@$at" +%m%d%H%M%Y.%S)" >/dev/null
  A shell am force-stop "$P"; sleep 1; front; sleep 5; home
  echo "$(stamp) $1: the clock to $(A shell "date -u '+%F %T'" | tr -d '\r'); first reminder $(sched_first)"
  for i in $(seq 1 160); do
    A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$T/notif-$1.txt"
    if grep -q "pkg=$P" "$T/notif-$1.txt" && [ "$(stamp_of "$T/notif-$1.txt")" != "$before" ]; then got=1; break; fi
    sleep 3
  done
  [ -n "$got" ] || { echo "$(stamp) $1: no new notification within 8 minutes"; return 1; }
  echo "$(stamp) $1: posted"
}
tap_text(){ local r; r=$(at "$1" "(?i)$2"); [ "${r##* }" != 0 ] && echo "${r% *}"; }
shade_tap(){ # shade_tap <tag> <text>: expand the shade, tap that text (the notification expanded once if needed)
  local xy
  A shell cmd statusbar expand-notifications; sleep 2
  dump "$1"; xy=$(tap_text "$1" "$2")
  if [ -z "$xy" ]; then
    xy=$(tap_text "$1" "Piggybow( Staging)?")
    [ -n "$xy" ] && A shell input swipe ${xy% *} ${xy#* } ${xy% *} $(( ${xy#* } + 400 )) 300 && sleep 1
    dump "$1-x"; xy=$(tap_text "$1-x" "$2")
  fi
  [ -n "$xy" ] || { echo "$(stamp) $1: '$2' not in the shade"; return 1; }
  A shell input tap $xy
}
bound(){ A shell dumpsys appwidget | tr -d '\r' | grep -c "ComponentInfo{$P/" ; }
place_widget(){
  local b a
  MF_NAME=205p mf flows/pb1/205p_widget_picker.yaml || return 1
  b=$(bound); A shell input draganddrop 540 1180 540 1000 2500; sleep 3; a=$(bound)
  echo "$(stamp) widgets bound after input draganddrop: $b → $a"
  if [ "$a" -le "$b" ]; then   # group D's second way: a held long press, a slow move up, the drop
    home; MF_NAME=205p-again mf flows/pb1/205p_widget_picker.yaml || return 1
    A shell input motionevent DOWN 540 1180; sleep 1.5
    for y in 1150 1100 1050 1000 950 900; do A shell input motionevent MOVE 540 "$y"; sleep 0.15; done
    sleep 1; A shell input motionevent UP 540 900; sleep 3; a=$(bound)
    echo "$(stamp) widgets bound after the held long press: $b → $a"
  fi
  [ "$a" -gt "$b" ] || return 1
  back; home; dump wg-placed; snap wg-placed
  [ -n "$(rid wg-placed '.*:id/widget_root')" ]
}
WIDGET=""

prefs_ls(){ # prefs_ls: shared_prefs listed ("." and ".." in it), or "unread: …" (false)
  local l; l=$(A shell run-as "$P" ls -la shared_prefs 2>&1 | tr -d '\r')
  printf '%s\n' "$l" | grep -qE ' \.\.$' || { echo "unread: $(printf '%s' "$l" | head -2 | tr '\n' ' ' | cut -c1-160)"; return 1; }
  printf '%s\n' "$l" | awk '/^-/ { print $NF }' | tr '\n' ' '
}
snap_text(){ # the widget store's snapshot text (unescaped), or empty
  A shell run-as "$P" cat shared_prefs/piggybow_widget.xml 2>/dev/null | tr -d '\r' | sed 's/&quot;/"/g; s/&amp;/\&/g' | tr -d '\n'
}
face(){ # face <tag>: the widget's words on the home screen, from a dump
  home; dump "$1"; snap "$1" >/dev/null
  grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "$P" | grep -oE ' (text|content-desc)="[^"]+"' | sed -E 's/^ [a-z-]+="(.*)"$/\1/' | sort -u | tr '\n' '|' | cut -c1-200
}

# --- WG-1 Plus on: a first spend, the widget, the snapshot written
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1; A shell cmd locale set-app-locales "$P" --locales en-US
if ! MF_NAME=114r-213 mf flows/pb1/114r_reminder_on.yaml; then
  echo "$(stamp) set-up: flow 114r failed once; again from a clean start"
  A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1; A shell cmd locale set-app-locales "$P" --locales en-US
  MF_NAME=114r-213-2 mf flows/pb1/114r_reminder_on.yaml || { row WG-1 FAIL "flow 114r (the start, a first spend of 5), twice"; exit 1; }
fi
place_widget && WIDGET=1 || echo "$(stamp) the widget wasn't placed"
front; home
ST=""; for i in $(seq 1 20); do ST=$(snap_text); printf '%s' "$ST" | grep -q '\$5\.00' && break; sleep 1; done
L1=$(prefs_ls); echo "$(stamp) WG-1 widget placed: ${WIDGET:-no}; shared_prefs: $L1; the snapshot: $(printf '%s' "$ST" | cut -c1-240)"
F1=$(face wg1-face); echo "$(stamp) WG-1 the widget's face: $F1"
if [ -n "$WIDGET" ] && printf '%s' "$L1" | grep -q 'piggybow_widget\.xml' && printf '%s' "$ST" | grep -q '"spentToday":"\$5\.00"'; then
  row WG-1 PASS "Plus on: a first spend of 5 and the widget placed: shared_prefs/piggybow_widget.xml holds the snapshot with \"spentToday\":\"\$5.00\" (the widget's face: '$F1'; shot wg1-face)"
else row WG-1 FAIL "Plus on: the widget placed '${WIDGET:-no}', shared_prefs '$L1', the snapshot '$(printf '%s' "$ST" | cut -c1-160)': no snapshot with the spend to clear"; exit 1; fi

# --- WG-0 the build without Plus in place: the snapshot still there
if [ -z "${SWITCH_APK:-}" ]; then row WG-0 FAIL "no switch_kind build (SWITCH_APK): Plus can't be turned off"; exit 1; fi
replace_with "$SWITCH_APK" "the build without Plus (switch_kind)" || { row WG-0 FAIL "the build without Plus not installed in place (the same uid)"; exit 1; }
front; home
L0=$(prefs_ls); S0=$(snap_text)
if printf '%s' "$L0" | grep -q 'piggybow_widget\.xml' && printf '%s' "$S0" | grep -q '\$5\.00'; then
  row WG-0 PASS "(precondition) the build without Plus in place, the same uid: piggybow_widget.xml still there with the spend (shared_prefs: $L0)"
else row WG-0 FAIL "(precondition) after the build without Plus: shared_prefs '$L0', the snapshot '$(printf '%s' "$S0" | cut -c1-120)': nothing left to prove WG-2 with"; exit 1; fi

# --- WG-2 Plus off: Delete everything clears it
if MF_NAME=186d-213 mf flows/pb1/186d_delete.yaml; then
  sleep 2; L2=$(prefs_ls); R=$?; F2=$(face wg2-face)
  echo "$(stamp) WG-2 after Delete everything: shared_prefs: $L2; the widget's face: $F2"
  if [ $R != 0 ]; then row WG-2 FAIL "$L2: no pass without the listing"
  elif printf '%s' "$L2" | grep -q 'piggybow_widget\.xml'; then row WG-2 FAIL "Plus off, Delete everything: shared_prefs/piggybow_widget.xml is still there ('$(snap_text | cut -c1-160)'; shared_prefs: $L2)"
  else row WG-2 PASS "Plus off, Delete everything: shared_prefs listed ($L2), no piggybow_widget.xml (the widget's face before: '$F1', after: '$F2'; shots wg1-face, wg2-face)"; fi
else row WG-2 FAIL "flow 186d (Delete everything) on the build without Plus"; fi
