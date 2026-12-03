#!/usr/bin/env bash
# #186 (the app icon, Plus): the app's other doors once another icon is on,
# kind=plus-owned, zone UTC, the clock moved by root. With Sleepy chosen,
# .MainActivity (Happy's launcher entry) is disabled, so anything still
# aimed at it would open nothing. The widget and reminders are set up while
# Happy is on, then Sleepy is picked and the app left (the switch).
#   IC-7b a reminder POSTED while Happy was still on and the switch waited
#         (Piggybow in front with Sleepy picked: every resume cancels the
#         shown reminders, so this is the one way a reminder in the shade can
#         name the old entry), then the leave (the switch), then its body
#         tapped: the Add sheet on Spent (a reminder's own tap opens it), Back:
#         nothing saved; reusing the running activity: ONE
#         activity record after the tap, the same task and the same record as at
#         the leave (dumpsys activity activities)
#   IC-7r the same with a fresh reminder (Happy picked again first), its "Add
#         a spend" tapped: the Add sheet on Spent; Back: nothing saved
#   IC-7i the posted reminders' and the widget's pending intents (dumpsys
#         activity intents): they name the activity, never a launcher alias
#   IC-7w the widget placed while Happy was on, its "+" tapped after the
#         switch (on its face, never by its intent): the Add sheet on Spent
#   IC-7d the app drawer shows ONE Piggybow after the switch, again after
#         the app restarted, and again after the launcher restarted (the
#         activity's INFO filter adds no entry); the package manager's
#         launcher entries read alongside
#   IC-7s Settings → Apps → Piggybow → Open: Piggybow opens
#   IC-7n a reminder posted after the switch, its "Add a spend": the sheet
# Helpers copied from group-205.sh (its rows run on source, so it isn't
# sourced); the launcher entries read as in group-186.sh.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell svc power stayon false >/dev/null 2>&1
  A shell cmd statusbar collapse >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0
LAUNCHER=$(A shell cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | tr -d '\r' | tail -1)
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1); SW=${W% *}; SH=${W#* }
echo "$(stamp) device: $(A shell date -u | tr -d '\r'), launcher $LAUNCHER, screen ${SW}x$SH"

launch_on(){ # the launcher entries now enabled, by class's last part
  A shell pm query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$P" 2>/dev/null \
    | tr -d '\r' | grep -oE "$P/[A-Za-z0-9_.]+" | sed -E 's/.*\.//' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
wait_on(){ local k e; for k in $(seq 1 "$2"); do e=$(launch_on); [ "$e" = "$1" ] && { echo "$e"; return 0; }; sleep 1; done; echo "$e"; return 1; }
top_act(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -oE "topResumedActivity=ActivityRecord\{[^}]*\}" | grep -oE '[^ ]+/[^ ]+' | head -1; }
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

widget_plus_face(){ # widget_plus_face <tag>: the home screen, the "+" on the widget's face tapped; false when it isn't there
  local xy; home; dump "$1-home"; snap "$1-home" >/dev/null
  xy=$(rid "$1-home" '.*:id/widget_add'); [ -n "$xy" ] || return 1
  A shell input tap $xy; sleep 3
}
acts(){ # the package's activity records (each once), "ActivityRecord{hash u0 pkg/name tN}" space-separated
  A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -oE "ActivityRecord\{[0-9a-f]+ u0 $P/[^ ]+ t[0-9]+\}" | sort -u | tr '\n' ' ' | sed 's/ $//'
}
INST_BEFORE=""
inst_check(){ # inst_check: sets INST_NOTE; true when INST_BEFORE is empty (not asked), or ONE record now, in the same task, the same record (reused)
  INST_NOTE=""; [ -n "$INST_BEFORE" ] || return 0
  local now n hb ha tb ta; now=$(acts); n=$(printf '%s' "$now" | grep -oE "ActivityRecord" | wc -l | tr -d ' ')
  hb=$(printf '%s' "$INST_BEFORE" | grep -oE "\{[0-9a-f]+" | head -1); ha=$(printf '%s' "$now" | grep -oE "\{[0-9a-f]+" | head -1)
  tb=$(printf '%s' "$INST_BEFORE" | grep -oE " t[0-9]+\}" | head -1); ta=$(printf '%s' "$now" | grep -oE " t[0-9]+\}" | head -1)
  INST_NOTE="activities at the leave [$INST_BEFORE], after the tap [$now]"
  [ "$n" = 1 ] && [ -n "$ta" ] && [ "$ta" = "$tb" ] && [ "$ha" = "$hb" ]
}
door_row(){ # door_row <row> <tag> <what>: the sheet as it should be in Piggybow (and, when INST_BEFORE is set, the running activity reused), then Back, nothing saved
  local S C N2 TA IOK; S=$(sheet "$2"); TA=$(top_act); inst_check; IOK=$?; snap "$2" >/dev/null
  if add_ok "$S"; then
    C=$(close_sheet "$2-closed"); sleep 2; N2=$(entries "$2")
    if [ "$C" = closed ] && [ "$N2" = "$E0" ] && [ $IOK = 0 ]; then row "$1" PASS "$3: the Add sheet on Spent, empty, one sheet ($S) in $TA${INST_NOTE:+; one activity, the same task and record: $INST_NOTE}; Back: closed, nothing saved (entries $E0 → $N2; shot $2)"
    elif [ $IOK != 0 ]; then row "$1" FAIL "$3: the sheet came, but not in the running activity alone: $INST_NOTE"
    else row "$1" FAIL "$3: the sheet came, but after Back: $C, entries $E0 → $N2"; fi
  else
    row "$1" FAIL "$3: no Add sheet ('$S'); in front: '$TA'; ${INST_NOTE:+$INST_NOTE; }Android's lines: $(A logcat -d 2>/dev/null | tr -d '\r' | grep -E "$P|PendingIntent|ActivityNotFound|not (exported|enabled)" | grep -iE 'start|fail|denied|not found|unable|cancel' | tail -3 | tr '\n' ' ' | cut -c1-300) (shot $2)"
  fi
}
opened_row(){ # opened_row <row> <tag> <what>: Piggybow in front, on its tabs (and, when INST_BEFORE is set, the running activity reused)
  local ok=no k TA IOK
  for k in 1 2 3 4 5 6; do sleep 1; in_front && { dump "$2"; grep -qE 'resource-id="(tab-home|tab-timeline|tab-summary|tab-me)"' "$OUT/$2.xml" && { ok=yes; break; }; }; done
  TA=$(top_act); inst_check; IOK=$?; snap "$2" >/dev/null
  if [ "$ok" = yes ] && [ $IOK = 0 ]; then row "$1" PASS "$3: Piggybow opened on its tabs ($TA${INST_NOTE:+; one activity, the same task and record: $INST_NOTE}; shot $2)"
  elif [ "$ok" = yes ]; then row "$1" FAIL "$3: Piggybow opened, but not in the running activity alone: $INST_NOTE (shot $2)"
  else row "$1" FAIL "$3: Piggybow not opened on its tabs; in front: '$TA'; ${INST_NOTE:+$INST_NOTE; }Android's lines: $(A logcat -d 2>/dev/null | tr -d '\r' | grep -E "$P|PendingIntent|ActivityNotFound" | grep -iE 'start|fail|denied|not found|unable|cancel|disabled' | tail -3 | tr '\n' ' ' | cut -c1-300) (shot $2)"; fi
}
pick(){ MF_NAME="186o-$3" mf flows/pb1/186o_open.yaml -e TAG="$3" && MF_NAME="186p-$3" mf flows/pb1/186p_pick.yaml -e ICON="$1" -e NAME="$2"; }

APPRE='Piggybow( Staging)?'
BODYRE='.*(Anything to note today|A minute for your money journal|Spent or saved something today).*'
ALIASES='MainActivity|IconCalm|IconDelighted|IconSleepy'
drawer(){ home; A shell input swipe $((SW / 2)) $((SH * 85 / 100)) $((SW / 2)) $((SH * 25 / 100)) 300; sleep 2; }
drawer_count(){ # drawer_count <tag>: the drawer opened (3 tries) and dumped; prints how many entries read Piggybow
  local k r
  for k in 1 2 3; do drawer; dump "$1"; r=$(at "$1" "$APPRE"); [ "${r##* }" != 0 ] && break; done
  snap "$1" >/dev/null; echo "${r##* }"
}
pi_targets(){ # the components the package's pending intents name, with counts, or "unread"
  local x; x=$(A shell dumpsys activity intents 2>/dev/null | tr -d '\r')
  printf '%s' "$x" | grep -q 'PendingIntentRecord' || { echo unread; return; }
  printf '%s' "$x" | grep -oE "cmp=$P/[A-Za-z0-9_.]+" | sed -E 's/.*\.//' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}'
}
switch_to(){ # switch_to <icon> <Name> <Entry> <tag>: picked in Me, the app left; true when only <Entry> is on
  pick "$1" "$2" "$4" && home && wait_on "$3" 10 >/dev/null
}

# --- a reminder posted while the switch waits (the only way one in the shade
# can name the old entry: every resume cancels the shown reminders, so it must
# post while Piggybow is in front with the new icon picked, before the leave)
clock_before_next(){ # clock_before_next <tag>: Piggybow stopped, the clock 150 s before the next reminder
  local first secs at
  first=$(sched_first); [ -n "$first" ] || { echo "$(stamp) $1: nothing scheduled"; return 1; }
  secs=$(date -u -d "$(echo "$first" | cut -c1-19 | tr T ' ') UTC" +%s) || return 1
  at=$((secs - 150)); A shell am force-stop "$P"; sleep 1
  A shell date -u "$(date -u -d "@$at" +%m%d%H%M%Y.%S)" >/dev/null
  echo "$(stamp) $1: the clock to $(A shell "date -u '+%F %T'" | tr -d '\r'); first reminder $first"
}
wait_posted(){ # wait_posted <tag> <the notification stamps before>: a new notification of the package (8 minutes at most)
  local i; for i in $(seq 1 160); do
    A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$T/notif-$1.txt"
    grep -q "pkg=$P" "$T/notif-$1.txt" && [ "$(stamp_of "$T/notif-$1.txt")" != "$2" ] && return 0
    sleep 3
  done; return 1
}
PENDING_NOTE=""; PI_AT_POST=""
pending_post(){ # pending_post <tag>: Happy on → Piggybow opened, Sleepy picked (the switch waits, the app in front) → the reminder posts → Home: the switch
  local before e_pick e_post
  PENDING_NOTE=""; PI_AT_POST=""
  [ "$(launch_on)" = MainActivity ] || { PENDING_NOTE="Happy not on at the start: '$(launch_on)'"; return 1; }
  before=$(stamp_of)
  clock_before_next "$1" || { PENDING_NOTE="no reminder scheduled"; return 1; }
  pick sleepy Sleepy "$1" || { PENDING_NOTE="flows 186o/186p (Sleepy)"; return 1; }
  e_pick=$(launch_on); in_front || { PENDING_NOTE="Piggybow not in front after the pick"; return 1; }
  wait_posted "$1" "$before" || { PENDING_NOTE="no reminder posted while Piggybow was in front"; return 1; }
  e_post=$(launch_on); PI_AT_POST=$(pi_targets); in_front || PENDING_NOTE="(Piggybow had left before the post) "
  echo "$(stamp) $1: posted with Piggybow in front; launcher entries at the pick '$e_pick', at the post '$e_post'; pending intents then: $PI_AT_POST"
  [ "$e_post" = MainActivity ] || { PENDING_NOTE="${PENDING_NOTE}the switch came before the post ('$e_post'): not the stale case"; return 1; }
  home; wait_on IconSleepy 10 >/dev/null || { PENDING_NOTE="Sleepy not on after the leave: '$(launch_on)'"; return 1; }
  INST_BEFORE=$(acts)   # the running activity at the leave: the tap must reuse it (one record, the same task)
  PENDING_NOTE="${PENDING_NOTE}posted while the switch waited (entries at the post: $e_post), then the leave: $(launch_on)"
}

# --- set-up, Happy on: the start, a first spend, the reminder on; the widget; the screen kept on
A shell settings put system screen_off_timeout 1800000 >/dev/null 2>&1; A shell svc power stayon true >/dev/null 2>&1
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales en-US
# one retry from a clean start: another app's "isn't responding" dialog at the first launch left no Home (run 47078377841)
if ! MF_NAME=114r-186n mf flows/pb1/114r_reminder_on.yaml; then
  echo "$(stamp) set-up: flow 114r failed once; again from a clean start"
  A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1; A shell cmd locale set-app-locales "$P" --locales en-US
  MF_NAME=114r-186n-2 mf flows/pb1/114r_reminder_on.yaml || { row IC-7-0 FAIL "flow 114r (the start, a first spend, the reminder on), twice"; exit 1; }
fi
E0=$(entries ic7-0); echo "$(stamp) set-up: entries $E0; launcher entries '$(launch_on)'; INFO entries '$(A shell cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.INFO "$P" 2>/dev/null | tr -d '\r' | grep -oE "$P/[A-Za-z0-9_.]+" | tr '\n' ' ')'"
case "$E0" in ''|unread|0) row IC-7-0 FAIL "the set-up's journal read as entries '$E0' (want 1 or more)"; exit 1 ;; esac
[ "$(launch_on)" = MainActivity ] || { row IC-7-0 FAIL "Happy isn't the entry on at the start: '$(launch_on)'"; exit 1; }
place_widget && WIDGET=1 || echo "$(stamp) the widget wasn't placed"

# IC-7b (a): a reminder posted while the switch waited, its body tapped after the leave
PI1=""
if pending_post ic7b; then
  PI1=$PI_AT_POST; A logcat -c
  if shade_tap ic7b-shade "$BODYRE"; then sleep 2; door_row IC-7b ic7b "a reminder $PENDING_NOTE; its body tapped (a reminder's own tap opens the Add sheet: home_shell's _reminderTapped)"
  else row IC-7b FAIL "the reminder ($PENDING_NOTE) isn't in the shade after the leave (ic7b-shade.xml)"; fi
else row IC-7b FAIL "the set-up for a stale reminder: $PENDING_NOTE"; [ "$(launch_on)" = IconSleepy ] || switch_to sleepy Sleepy IconSleepy ic7s1 >/dev/null; fi
INST_BEFORE=""; A shell cmd statusbar collapse >/dev/null 2>&1; home
echo "$(stamp) after IC-7b: launcher entries '$(launch_on)'; widgets bound $(bound)"

# IC-7w
if [ -z "$WIDGET" ]; then row IC-7w FAIL "the widget couldn't be placed while Happy was on (flow 205p and the drag)"
elif widget_plus_face ic7w; then door_row IC-7w ic7w "the widget placed with Happy on, its '+' tapped with Sleepy on"
else row IC-7w FAIL "no '+' on the widget's face after the switch (shot ic7w-home; widgets bound $(bound))"; fi

# IC-7d (b): one Piggybow in the drawer, after the switch, an app restart and a launcher restart
D1=$(drawer_count ic7d-switch); L1=$(launch_on)
A shell am force-stop "$P"; A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 5; home
D2=$(drawer_count ic7d-app); L2=$(launch_on)
LPKG=${LAUNCHER%%/*}; [ -n "$LPKG" ] && A shell am force-stop "$LPKG"; sleep 2; home; sleep 3
D3=$(drawer_count ic7d-launcher); L3=$(launch_on)
echo "$(stamp) IC-7d drawer entries reading Piggybow: after the switch $D1, after an app restart $D2, after the launcher ($LPKG) restarted $D3; the package's launcher entries '$L1' / '$L2' / '$L3'"
if [ "$D1" = 1 ] && [ "$D2" = 1 ] && [ "$D3" = 1 ] && [ "$L1" = IconSleepy ] && [ "$L2" = IconSleepy ] && [ "$L3" = IconSleepy ]; then
  row IC-7d PASS "one Piggybow in the drawer after the switch, after an app restart and after the launcher restarted (dumps ic7d-switch, ic7d-app, ic7d-launcher; shots looked at); the launcher entries: IconSleepy alone each time"
else row IC-7d FAIL "the drawer's Piggybow entries $D1 / $D2 / $D3 (want 1 each); the launcher entries '$L1' / '$L2' / '$L3'"; fi

# IC-7s (c): Settings → Apps → Piggybow → Open
A logcat -c; A shell am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d "package:$P" >/dev/null 2>&1; sleep 3
dump ic7s-info; snap ic7s-info >/dev/null; XY=$(tap_text ic7s-info "open")
if [ -n "$XY" ]; then A shell input tap $XY; opened_row IC-7s ic7s "Settings → Apps → Piggybow → Open, with Sleepy on"
else row IC-7s FAIL "no Open on Piggybow's App info page with Sleepy on (ic7s-info.xml; shot ic7s-info)"; fi
home

# IC-7r (a): Happy again, a reminder posted while the switch waited, its "Add a spend" after the leave
PI2=""
if switch_to happy Happy MainActivity ic7h && pending_post ic7r; then
  PI2=$PI_AT_POST; A logcat -c
  if shade_tap ic7r-shade "Add a spend"; then sleep 2; door_row IC-7r ic7r "a reminder $PENDING_NOTE; its 'Add a spend' tapped"
  else row IC-7r FAIL "the reminder ($PENDING_NOTE) isn't in the shade after the leave, or has no 'Add a spend' (ic7r-shade.xml)"; fi
else row IC-7r FAIL "Happy not on again ('$(launch_on)'), or the set-up for a stale reminder: $PENDING_NOTE"; fi
INST_BEFORE=""; A shell cmd statusbar collapse >/dev/null 2>&1

# IC-7i: what the pending intents named when each reminder posted (the switch waiting)
if [ -z "$PI1$PI2" ] || [ "$PI1" = unread ] || [ "$PI2" = unread ]; then row IC-7i INFO "the pending intents weren't read at the posts ('$PI1' / '$PI2')"
elif printf '%s %s' "$PI1" "$PI2" | grep -qE "(^| )($ALIASES)×"; then row IC-7i FAIL "a pending intent names a launcher alias: at the first post '$PI1', at the second '$PI2'"
else row IC-7i PASS "the pending intents name the activity, never an alias: at the first post '$PI1', at the second '$PI2'"; fi

# IC-7n
if fire_next ic7n; then
  A logcat -c
  if shade_tap ic7n-shade "Add a spend"; then sleep 2; door_row IC-7n ic7n "a reminder posted with Sleepy on, its 'Add a spend'"
  else row IC-7n FAIL "the reminder's 'Add a spend' not in the shade (ic7n-shade.xml)"; fi
else row IC-7n FAIL "no reminder posted with Sleepy on"; fi
