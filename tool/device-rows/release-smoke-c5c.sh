#!/usr/bin/env bash
# RC-5c (PB UX & PM's design, 4 Dec): the reminder's "Add a spend" on the store
# build, read against the alarm Android actually holds. The reminder is an
# inexact alarm (AndroidScheduleMode.inexactAllowWhileIdle): Android may deliver
# it minutes after 20:00, so the wait follows the alarm's own window. Runs
# release-smoke-c's set-up and helpers, then:
#   RC-5c-a after 114r (a first spend today, the reminder on), the clock to
#           the next day's 19:57:30, a force-stop and a start (the start-up
#           re-plan), Home: `dumpsys alarm` holds an alarm of the app's for
#           20:00 that day (its line, window and maxWhen recorded). None: a
#           real release bug, and the row stops there
#   RC-5c-b the reminder posts within that window (polled every 3 s until the
#           alarm's maxWhen + 60 s, 20:20 at most). None: a real bug, with the
#           alarm dump and the logcat kept
#   RC-5c   its "Add a spend": the Add sheet on Spent, one sheet, the amount
#           empty; Back closes it
# The alarm dump is kept either way (rc5c-alarm.txt, rc5c-alarm-app.txt).
# The 0.3.0 release smoke, part C, on the version-bump head, kind=prod-release
# (the store's flavour, release, R8, the same source as the AAB). The first
# store build with the photo picker's FileProvider, the shortcut's first stop,
# the icon aliases, the activity's INFO filter and share_plus: R8 can break
# exactly those in a release build while debug stays green. A release build
# isn't debuggable, so nothing here reads the app's files (no run-as): every
# row reads the screen, anchored to its own screen first (no pass by not
# looking). Zone UTC; the clock moved by root for the reminder and the wait list.
#        Timeline's row marked "Has a receipt photo"
#        system's share sheet over the app → Back: the card again
#        month in German), then the phone's (English) again
#   RC-5 the reminder's "Add a spend" (the reminder on, the clock to 19:57:30):
#        the Add sheet on Spent, one sheet, empty; Back closes it
#        the same
. "$(dirname "$0")/lib.sh"
guard_emulator
# The store's build only (F-RC-EXIT): any other kind is refused before anything is installed,
# and after the install the package itself must not be debuggable (release_guard below).
case "${KIND:-}" in prod-release) ;; *) echo "REFUSING: release-smoke-c5c runs on kind=prod-release only (the store's build); this run's kind is '${KIND:-unset}'"; exit 9;; esac
[ "$P" = com.burrowsoft.piggybow ] || { echo "REFUSING: release-smoke-c5c needs the store's app id com.burrowsoft.piggybow; this run's is '$P'"; exit 9; }
cleanup(){ RC=$?
  A shell cmd statusbar collapse >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 3   # RC-5c-a, RC-5c-b, RC-5c: a short run is not a pass
}
trap cleanup EXIT
install_verify || exit $?
release_guard(){ # the installed package's flags are read, and must not say DEBUGGABLE
  local f; f=$(A shell dumpsys package "$P" | tr -d '\r' | grep -m1 -oE 'pkgFlags=\[[^]]*\]')
  [ -n "$f" ] || { echo "REFUSING: no pkgFlags for $P in dumpsys: can't tell a release build"; return 9; }
  case "$f" in *DEBUGGABLE*) echo "REFUSING: the installed $P is debuggable ($f): not the store's release build"; return 9;; esac
}
release_guard || exit 9   # no row has run: rows_exit_want 3 fails the run too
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


rc5_log(){ A logcat -d 2>/dev/null | tr -d '\r' | grep -iE "$P|AlarmManager|NotificationService|ScheduledNotification|ActivityTaskManager: START" | tail -60 > "$OUT/rc5c-logcat.txt"; echo "$(stamp) RC-5c logcat (rc5c-logcat.txt), its last lines:"; tail -12 "$OUT/rc5c-logcat.txt" | cut -c1-220; }
dsecs(){ # dsecs <+1h2m3s4ms or 1h2m3s>: whole seconds
  printf '%s' "$1" | awk '{ s = 0; t = $0; gsub(/^\+/, "", t); while (match(t, /^[0-9]+(ms|h|m|s|d)/)) { u = substr(t, RSTART, RLENGTH); n = u + 0; if (u ~ /ms$/) n = 0; else if (u ~ /d$/) n *= 86400; else if (u ~ /h$/) n *= 3600; else if (u ~ /m$/) n *= 60; s += n; t = substr(t, RLENGTH + 1) } print s }'
}

A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1; A shell cmd locale set-app-locales "$P" --locales en-US
if ! MF_NAME=RC-5c-114r mf flows/pb1/114r_reminder_on.yaml; then row RC-5c FAIL "flow 114r (the start, a first spend, the reminder on)"; exit 1; fi
A shell settings put global auto_time 0
N=$(A shell date -u +%s | tr -d '\r'); TM=$((N + 86400))
D=$(date -u -d "@$TM" +%m%d); Y=$(date -u -d "@$TM" +%Y); DAY=$(date -u -d "@$TM" +%F)
AT_MS=$(( $(date -u -d "$DAY 20:00:00" +%s) * 1000 ))   # 20:00 local (the zone is UTC) that day, as the alarm's origWhen in ms
before=$(stamp_of)
A shell date -u "${D}1957${Y}.30" >/dev/null; A shell am force-stop "$P"; sleep 1; front; sleep 5; home
echo "$(stamp) RC-5c the clock to $(A shell date -u | tr -d '\r') (the next day); 20:00 that day is origWhen $AT_MS"
sleep 10

# RC-5c-a: the alarm Android holds for the app
A shell dumpsys alarm 2>/dev/null | tr -d '\r' > "$OUT/rc5c-alarm.txt"
awk -v p="$P" 'index($0, p) && /Alarm\{/ { n = 12 } n > 0 { print; n-- }' "$OUT/rc5c-alarm.txt" > "$OUT/rc5c-alarm-app.txt"
NOW_DUMP=$(A shell date -u +%s | tr -d '\r')
HIT=$(grep -n "origWhen $AT_MS\|origWhen=$DAY 20:00:00" "$OUT/rc5c-alarm-app.txt" | head -1)
echo "$(stamp) RC-5c-a the app's alarms in dumpsys alarm ($(grep -c 'Alarm{' "$OUT/rc5c-alarm-app.txt") entries; rc5c-alarm-app.txt):"; sed 's/^/  /' "$OUT/rc5c-alarm-app.txt" | head -24 | cut -c1-220
if [ -z "$HIT" ]; then
  rc5_log
  row RC-5c-a FAIL "no alarm of the app's for 20:00 on $DAY after the start (origWhen $AT_MS not in rc5c-alarm-app.txt; the whole dump rc5c-alarm.txt): the start-up re-plan didn't schedule it, a real release bug"
  row RC-5c FAIL "not reached: no alarm"; exit 1
fi
L=${HIT%%:*}; BLOCK=$(sed -n "$((L > 1 ? L - 1 : 1)),$((L + 8))p" "$OUT/rc5c-alarm-app.txt" | tr '\n' ' ' | sed -E 's/ +/ /g')
WIN=$(printf '%s' "$BLOCK" | grep -oE 'window=[^ ]+' | head -1); MAXW=$(printf '%s' "$BLOCK" | grep -oE 'maxWhenElapsed=[^ ]+' | head -1 | sed 's/maxWhenElapsed=//')
MAXS=""; [ -n "$MAXW" ] && MAXS=$(dsecs "$MAXW")
CAP=$(date -u -d "$DAY 20:20:00" +%s)
if [ -n "$MAXS" ] && [ "$MAXS" -gt 0 ]; then DEAD=$((NOW_DUMP + MAXS + 60)); [ "$DEAD" -gt "$CAP" ] && DEAD=$CAP; else DEAD=$CAP; fi
echo "$(stamp) RC-5c-a the 20:00 alarm: ${WIN:-window not printed}, maxWhenElapsed ${MAXW:-not printed} (${MAXS:-?} s after the dump); polling until $(date -u -d "@$DEAD" +%T) device time"
row RC-5c-a PASS "after the start's re-plan, Android holds the app's alarm for 20:00 on $DAY (origWhen $AT_MS; ${WIN:-window not printed}; maxWhenElapsed ${MAXW:-not printed}; rc5c-alarm-app.txt)"

# RC-5c-b: the reminder posts within the alarm's window
got=""; while :; do
  A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$T/notif-rc5c.txt"
  grep -q "pkg=$P" "$T/notif-rc5c.txt" && [ "$(stamp_of "$T/notif-rc5c.txt")" != "$before" ] && { got=1; break; }
  [ "$(A shell date -u +%s | tr -d '\r')" -ge "$DEAD" ] && break
  sleep 3
done
POSTED=$(A shell date -u +%T | tr -d '\r')
A shell dumpsys alarm 2>/dev/null | tr -d '\r' > "$OUT/rc5c-alarm-end.txt"
if [ -z "$got" ]; then
  rc5_log
  row RC-5c-b FAIL "no reminder posted by $POSTED, past the 20:00 alarm's window (maxWhenElapsed ${MAXW:-?}; rc5c-alarm.txt, rc5c-alarm-end.txt, rc5c-logcat.txt): a real bug"
  row RC-5c FAIL "not reached: no reminder"; exit 1
fi
row RC-5c-b PASS "the reminder posted by $POSTED, within the 20:00 alarm's window (maxWhenElapsed ${MAXW:-not printed})"

# RC-5c: its "Add a spend"
if shade_tap rc5c-shade "Add a spend"; then sleep 2; F0=$FAILS; door RC-5c rc5c "the reminder's 'Add a spend' action"; [ "$FAILS" = "$F0" ] || rc5_log
else rc5_log; row RC-5c FAIL "the reminder posted, but no 'Add a spend' in the shade (rc5c-shade.xml; rc5c-logcat.txt)"; fi
A shell cmd statusbar collapse >/dev/null 2>&1
