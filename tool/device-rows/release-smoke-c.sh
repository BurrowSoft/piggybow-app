#!/usr/bin/env bash
# The 0.3.0 release smoke, part C, on the version-bump head, kind=prod-release
# (the store's flavour, release, R8, the same source as the AAB). The first
# store build with the photo picker's FileProvider, the shortcut's first stop,
# the icon aliases, the activity's INFO filter and share_plus: R8 can break
# exactly those in a release build while debug stays green. A release build
# isn't debuggable, so nothing here reads the app's files (no run-as): every
# row reads the screen, anchored to its own screen first (no pass by not
# looking). Zone UTC; the clock moved by root for the reminder and the wait list.
#   RC-1 a challenge starts (Me → Gentle challenges → Start: 0 of 7 days)
#   RC-2 a spend with a receipt photo: pick → the sheet shows it → Add →
#        Timeline's row marked "Has a receipt photo"
#   RC-3 share a reached goal: the moment's Share → the card → Share → the
#        system's share sheet over the app → Back: the card again
#   RC-4 the language switch: Me → Language → Deutsch (Me's tab "Ich", the
#        month in German), then the phone's (English) again
#   RC-5 the reminder's "Add a spend" (the reminder on, the clock to 19:57:30):
#        the Add sheet on Spent, one sheet, empty; Back closes it
#   RC-6 the home-screen shortcut (long-press in the drawer, "Add a spend"):
#        the same
#   RC-7 the wait list: a want for 1 day; the next day Home asks about it
. "$(dirname "$0")/lib.sh"
guard_emulator
# The store's build only (F-RC-EXIT): any other kind is refused before anything is installed,
# and after the install the package itself must not be debuggable (release_guard below).
case "${KIND:-}" in prod-release) ;; *) echo "REFUSING: release-smoke-c runs on kind=prod-release only (the store's build); this run's kind is '${KIND:-unset}'"; exit 9;; esac
[ "$P" = com.burrowsoft.piggybow ] || { echo "REFUSING: release-smoke-c needs the store's app id com.burrowsoft.piggybow; this run's is '$P'"; exit 9; }
cleanup(){ RC=$?
  A shell cmd statusbar collapse >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 7   # RC-1..RC-7: a short run is not a pass
}
trap cleanup EXIT
install_verify || exit $?
release_guard(){ # the installed package's flags are read, and must not say DEBUGGABLE
  local f; f=$(A shell dumpsys package "$P" | tr -d '\r' | grep -m1 -oE 'pkgFlags=\[[^]]*\]')
  [ -n "$f" ] || { echo "REFUSING: no pkgFlags for $P in dumpsys: can't tell a release build"; return 9; }
  case "$f" in *DEBUGGABLE*) echo "REFUSING: the installed $P is debuggable ($f): not the store's release build"; return 9;; esac
}
release_guard || exit 9   # no row has run: rows_exit_want 7 fails the run too
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
LAUNCHER=$(A shell cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | tr -d '\r' | tail -1)
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1); SW=${W% *}; SH=${W#* }
echo "$(stamp) device: $(A shell date -u | tr -d '\r'), launcher $LAUNCHER, screen ${SW}x$SH, app $P, debuggable: $(A shell dumpsys package "$P" | tr -d '\r' | grep -m1 -oE 'pkgFlags=\[[^]]*\]' | grep -c DEBUGGABLE)"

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
tab_sel(){ [ "$(att "$(node "$1" "$2")" selected)" = true ]; }
stamp_of(){
  local f=${1:-}
  if [ -z "$f" ]; then f="$T/notif-now.txt"; A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$f"; fi
  awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$f" | grep -oE '(when|mCreationTimeMs|mUpdateTimeMs|postTime)=[0-9]+' | sort -u | tr '\n' ' '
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
APPRE='Piggybow( Staging)?'
drawer(){ home; A shell input swipe $((SW / 2)) $((SH * 85 / 100)) $((SW / 2)) $((SH * 25 / 100)) 300; sleep 2; }
drawer_find(){ local k r; for k in 1 2 3; do drawer; dump "$1"; r=$(at "$1" "$APPRE"); [ "${r##* }" != 0 ] && { echo "$r"; return 0; }; done; echo "$r"; return 1; }
hold(){ local s; s=$(awk -v m="$3" 'BEGIN { printf "%.1f", m / 1000 }'); A shell "input motionevent DOWN $1 $2; sleep $s; input motionevent UP $1 $2"; }
shortcut(){ # shortcut <tag>: long-press Piggybow's icon in the drawer, then "Add a spend"
  local tag=$1 r x y n k ix iy
  r=$(drawer_find "$tag-drawer"); read -r x y n <<<"$r"
  [ "${n:-0}" -gt 0 ] || { echo "$(stamp) $tag: no Piggybow icon in the drawer"; return 1; }
  ix=$x; iy=$y
  for k in 1 2; do
    sleep 1; hold "$ix" "$iy" 1500; sleep 2; dump "$tag-menu"
    r=$(at "$tag-menu" "(Add a spend|Add)"); read -r x y n <<<"$r"
    [ "${n:-0}" -gt 0 ] && break
    back
  done
  [ "${n:-0}" -gt 0 ] || { echo "$(stamp) $tag: no 'Add a spend' in the long-press menu"; return 1; }
  snap "$tag-menu"; A shell input tap "$x" "$y"; sleep 3
  # Android's own record of what the shortcut started, with its flags (kept
  # per use: a long run's logcat buffer can rotate before the end)
  { echo "== $tag"; A logcat -d 2>/dev/null | tr -d '\r' | grep -E "START u0 .*($P/|action\.ADD_SPEND)" | tail -4; } >> "$OUT/shortcut-starts.txt"
}
APPRE='Piggybow( Staging)?'
top(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -E 'topResumedActivity'; }
chooser_up(){ local i; for i in $(seq 1 40); do top | grep -qE 'ChooserActivity|ResolverActivity' && return 0; sleep 0.5; done; return 1; }
app_top(){ local i; for i in $(seq 1 30); do top | grep -q "$P/" && return 0; sleep 0.5; done; return 1; }
run_flows(){ # run_flows <row> <pass text> <flow[:env…]>…: all the flows in order; the row passes when every one did
  local r=$1 t=$2 f; shift 2
  for f in "$@"; do
    local name=${f%%|*} args=(); [ "$f" != "$name" ] && IFS='|' read -r -a args <<<"${f#*|}"
    local e=(); for a in "${args[@]}"; do e+=(-e "$a"); done
    MF_NAME="$r-${name%.yaml}" mf "flows/pb1/$name" "${e[@]}" || { row "$r" FAIL "$t: flow ${name%.yaml} (the step is in its log)"; return 1; }
  done
  row "$r" PASS "$t"
}
door(){ # door <row> <tag> <what>: the Add sheet as it should be, then Back closes it
  local S C; S=$(sheet "$1-$2"); snap "$2" >/dev/null
  if add_ok "$S"; then C=$(close_sheet "$2-closed")
    if [ "$C" = closed ]; then row "$1" PASS "$3: the Add sheet on Spent, one sheet, the amount empty ($S); Back: closed (shot $2)"
    else row "$1" FAIL "$3: the sheet came, but after Back: $C"; fi
  else row "$1" FAIL "$3: not the Add sheet as it should be ('$S'; in front: $(top | grep -oE '[^ ]+/[^ ]+' | head -1); shot $2)"; fi
}
M=$(A shell date +%m | tr -d '\r'); M=$((10#$M))
EN=(January February March April May June July August September October November December)
DE=(Januar Februar März April Mai Juni Juli August September Oktober November Dezember)
MEN=${EN[$((M - 1))]}; MDE=${DE[$((M - 1))]}

# RC-1 a challenge starts
run_flows RC-1 "a fresh start, Me → Gentle challenges → Start on Note 7 days: its progress reads 0 of 7 days (shot 174-started)" 174s_start.yaml

# RC-2 a spend with a receipt photo
A push "$HERE/fixtures/receipt-test.jpg" /sdcard/Pictures/pb-receipt-test.jpg >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 3
run_flows RC-2 "a fresh start, Add on Timeline (12, Food, 'Lunch receipt'), Add a receipt photo, the system's picker, the test receipt: the sheet shows its thumbnail; Add: Timeline's row 'Lunch receipt' marked 'Has a receipt photo' (shot 164-added-with-photo)" \
  164s_plain.yaml 140p_pick.yaml 164a_add_with_photo.yaml

# RC-3 share a reached goal
if MF_NAME=RC-3-168a mf flows/pb1/168a_reach.yaml && MF_NAME=RC-3-168s mf flows/pb1/168s_open.yaml -e OPEN=goal-done-share -e TAG=rel \
   && MF_NAME=RC-3-168x mf flows/pb1/168x_send.yaml; then
  if chooser_up; then
    snap rc3-sheet >/dev/null; A shell input keyevent 4
    if app_top && MF_NAME=RC-3-168b mf flows/pb1/168b_back.yaml -e TAG=rel; then row RC-3 PASS "a goal reached (the moment's 'Share this goal'), the card's preview, Share: the system's share sheet over the app (shot rc3-sheet); Back: the card's preview again (shot 168-back-rel)"
    else row RC-3 FAIL "Back from the share sheet: the preview not back ($(top | grep -oE '[^ ]+/[^ ]+' | head -1))"; fi
  else row RC-3 FAIL "Share: no system share sheet came up ($(top | grep -oE '[^ ]+/[^ ]+' | head -1))"; fi
else row RC-3 FAIL "the goal, its moment or the card's preview (flows 168a, 168s, 168x)"; fi

# RC-4 the language switch
run_flows RC-4 "Me → Language → Deutsch: Me's tab reads 'Ich', Timeline's 5 spend in the phone's money format, Summary's month '$MDE'; then the phone's language again: 'Me', '$MEN'" \
  162s_setup.yaml "162c_choose.yaml|CODE=de" "162t_check.yaml|TAG=de|TABME=.*Ich.*|MONTH=$MDE" "162c_choose.yaml|CODE=phone" "162t_check.yaml|TAG=en|TABME=.*Me.*|MONTH=$MEN"

# RC-5 the reminder's "Add a spend" (a fresh start with notifications allowed)
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1; A shell cmd locale set-app-locales "$P" --locales en-US
if MF_NAME=RC-5-114r mf flows/pb1/114r_reminder_on.yaml; then
  A shell settings put global auto_time 0
  # TOMORROW at 19:57:30: 114r's first spend notes today, and a day with an
  # entry gets no reminder (the first scheduled is the next day's 20:00, as
  # the debug builds' schedule reads; run 47151414727 moved to today's 19:57
  # and nothing was due). A release build's schedule can't be read (no run-as).
  N=$(A shell date -u +%s | tr -d '\r'); TM=$((N + 86400))
  D=$(date -u -d "@$TM" +%m%d); Y=$(date -u -d "@$TM" +%Y)
  before=$(stamp_of)
  A shell date -u "${D}1957${Y}.30" >/dev/null; A shell am force-stop "$P"; sleep 1; front; sleep 5; home
  echo "$(stamp) RC-5 the clock to $(A shell date -u | tr -d '\r') (the next day); the reminder at 20:00"
  got=""; for i in $(seq 1 80); do A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$T/notif-rc5.txt"; grep -q "pkg=$P" "$T/notif-rc5.txt" && [ "$(stamp_of "$T/notif-rc5.txt")" != "$before" ] && { got=1; break; }; sleep 3; done
  rc5_log(){ A logcat -d 2>/dev/null | tr -d '\r' | grep -iE "$P|AlarmManager|NotificationService|ScheduledNotification|ActivityTaskManager: START" | tail -40 > "$OUT/rc5-logcat.txt"; echo "$(stamp) RC-5 logcat (rc5-logcat.txt), its last lines:"; tail -12 "$OUT/rc5-logcat.txt" | cut -c1-220; }
  if [ -z "$got" ]; then rc5_log; row RC-5 FAIL "no reminder posted by $(A shell date -u +%T | tr -d '\r') (rc5-logcat.txt)"
  elif shade_tap rc5-shade "Add a spend"; then sleep 2; F0=$FAILS; door RC-5 rc5 "the reminder posted; its 'Add a spend' action"; [ "$FAILS" = "$F0" ] || rc5_log
  else rc5_log; row RC-5 FAIL "the reminder posted, but no 'Add a spend' in the shade (rc5-shade.xml; rc5-logcat.txt)"; fi
  A shell cmd statusbar collapse >/dev/null 2>&1
else row RC-5 FAIL "flow 114r (the start, a first spend, the reminder on)"; fi

# RC-6 the home-screen shortcut
front; home
if shortcut rc6; then door RC-6 rc6 "the home-screen shortcut (a long-press in the drawer, 'Add a spend')"
else row RC-6 FAIL "the long-press menu's 'Add a spend' (rc6-drawer.xml, rc6-menu.xml)"; fi

# RC-7 the wait list: a want for 1 day; the next day Home asks
if MF_NAME=RC-7-165a mf flows/pb1/165a_add_want.yaml -e NAME=Shoes -e AMOUNT=50 -e DAYS=1 -e "ASKS=Asks tomorrow"; then
  A shell settings put global auto_time 0
  N=$(A shell date -u +%s | tr -d '\r'); A shell date -u "$(date -u -d "@$((N + 86400))" +%m%d%H%M%Y.%S)" >/dev/null; A shell am force-stop "$P"
  echo "$(stamp) RC-7 the clock a day on: $(A shell date -u | tr -d '\r')"
  if MF_NAME=RC-7-137a mf flows/pb1/137a_relaunch.yaml && MF_NAME=RC-7-165h mf flows/pb1/165h_home_card.yaml -e NAME=Shoes; then
    row RC-7 PASS "a want (Shoes, about 50, wait 1 day) added from Me's wait list; a day on, Home asks 'Still want it?' about it (shot 165-card-Shoes)"
  else row RC-7 FAIL "the next day's Home card for Shoes (flows 137a, 165h)"; fi
else row RC-7 FAIL "flow 165a (the want)"; fi
