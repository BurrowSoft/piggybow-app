#!/usr/bin/env bash
# #114 (the daily reminder's "Add a spend" action), kind=debug, zone UTC. The
# action is drawn by the system, so no golden shows it: these rows and shots
# are UX's look. The reminder is made to post by moving the clock (root) to
# 4 min before the first one the app scheduled and restarting Piggybow (fire_next; a first spend drops today's,
# so that's tomorrow at 20:00), not through the reminder-now build.
#   RA-1-<lang> per language (en-US de-DE es-ES fr-FR pt-BR): pm clear, the
#         per-app language, a first start with notifications allowed, a
#         first spend, Yes to the offer (flow 114r); the reminder posted: its
#         action's label from `dumpsys notification` against the language's
#         ARB text; the shade expanded, one shot (ra1-<lang>), looked at
#   RA-2w (en) warm: Piggybow in the background (Home key), the action tapped
#         in the shade: the Add sheet, on Spent (add-seg-spent selected)
#   RA-2c (en) cold: the process killed with the notification kept (am kill
#         from the background), the action tapped: the Add sheet, on Spent
#   RA-2t (en) the reminder's own tap (not the action): the Add sheet (#32)
#   RA-2l (en) the App lock on (1357): the action → the lock screen first;
#         the PIN → the Add sheet
# An emulator holds only Piggybow's notification, so a shade shot is fine
# here; never on a family phone.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell cmd statusbar collapse >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0
echo "$(stamp) device: $(A shell date -u | tr -d '\r'), zone $(A shell getprop persist.sys.timezone | tr -d '\r')"

# The action's label per language: the ARBs' reminderAddSpend on #114
declare -A LABEL=( [en-US]="Add a spend" [de-DE]="Ausgabe hinzufügen" [es-ES]="Agregar gasto" [fr-FR]="Ajouter une dépense" [pt-BR]="Adicionar gasto" )

stamp_of(){ # stamp_of [file]: the time fields of Piggybow's notification records (empty if none is up)
  local f=${1:-}
  if [ -z "$f" ]; then f="$T/notif-now.txt"; A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$f"; fi
  awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$f" | grep -oE '(when|mCreationTimeMs|mUpdateTimeMs|postTime)=[0-9]+' | sort -u | tr '\n' ' '
}
dots_of(){ # dots_of <dump tag>: pin-dots' label (content-desc, else text), or nothing
  grep -oE '<node [^>]*resource-id="pin-dots"[^>]*>' "$OUT/$1.xml" 2>/dev/null | head -1 | grep -oE ' (content-desc|text)="[^"]+"' | head -1 | cut -d'"' -f2 | cut -d" " -f1
}
ok_if_four(){ # ok_if_four <dump tag of the pad>: after 4 digits, OK only if the dots still read 4
  # F-PIN-AUTOSUBMIT: a pad that auto-submits leaves 4 (unlocks, or clears on
  # a wrong PIN) within a few seconds; one that waits for OK stays on 4.
  # A dump that failed (no nodes) is tried again, not read as "left 4"; a
  # good dump without pin-dots is "gone". No good dump at all: OK, as before.
  # OK's place comes from the pad's own dump (the pad hasn't moved).
  local k d=""
  for k in 1 2 3; do
    sleep 1; dump "$1-dots$k"
    grep -q "<node " "$OUT/$1-dots$k.xml" 2>/dev/null || continue
    d=$(dots_of "$1-dots$k"); [ -n "$d" ] || d=gone
    [ "$d" = 4 ] || break
  done
  if [ "$d" = 4 ] || [ -z "$d" ]; then
    xy=$(tap_id "$1" pin-key-ok); [ -n "$xy" ] && A shell input tap $xy || echo "$(stamp) $1: pin-key-ok not found"
  else echo "$(stamp) $1: no OK needed (dots '$d')"; fi
}
tap_id(){ # tap_id <dump tag> <resource id>: the centre of that node, or nothing
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys
x = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'<node [^>]*resource-id="%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % re.escape(sys.argv[2]), x)
print("" if not m else "%d %d" % ((int(m.group(1)) + int(m.group(3))) // 2, (int(m.group(2)) + int(m.group(4))) // 2))
PY
}
sched_first(){ # the earliest scheduledDateTime in the plugin's list (local time, as stored)
  A shell run-as "$P" cat shared_prefs/scheduled_notifications.xml 2>/dev/null | tr -d '\r' \
    | sed 's/&quot;/"/g' | grep -oE '"scheduledDateTime":"[^"]*"' | cut -d'"' -f4 | sort | head -1
}
fire_next(){ # fire_next <tag>: the reminder made to post soon; wait for it
  # The reminder is an inexact alarm, whose window is fixed when it's
  # scheduled (about 3/4 of the time still to go), so moving the clock to
  # just before a reminder scheduled a day ahead can leave it hours late (run
  # 46794314016: 1 of 9 posted). So: the clock to 4 minutes before the first
  # one, then Piggybow restarted, so its start schedules again from there (a
  # window of about 3 minutes); then Home, and up to 8 minutes for it.
  local first first2 at secs got=""
  first=$(sched_first)
  [ -n "$first" ] || { echo "$(stamp) $1: nothing scheduled"; return 1; }
  # the stored time is local (zone UTC here), like 2026-12-03T20:00:00.000
  secs=$(date -u -d "$(echo "$first" | cut -c1-19 | tr T ' ') UTC" +%s) || return 1
  at=$((secs - 150))
  # a notification of ours still up from an earlier step must not count: its
  # record's times now, compared with the record after the clock moves
  local before; before=$(stamp_of)
  A shell date -u "$(date -u -d "@$at" +%m%d%H%M%Y.%S)" >/dev/null
  A shell am force-stop "$P"; sleep 1
  A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 10
  A shell input keyevent KEYCODE_HOME; sleep 1
  first2=$(sched_first)
  echo "$(stamp) $1: the clock to $(A shell "date -u '+%F %T'" | tr -d '\r'), Piggybow restarted; first reminder now $first2 (before the restart $first); ours up before: ${before:-none}"
  for i in $(seq 1 160); do   # up to 8 minutes
    A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' > "$T/notif-$1.txt"
    if grep -q "pkg=$P" "$T/notif-$1.txt" && [ "$(stamp_of "$T/notif-$1.txt")" != "$before" ]; then got=1; break; fi
    sleep 3
  done
  [ -n "$got" ] || { echo "$(stamp) $1: no new notification from $P within 8 minutes"; return 1; }
  echo "$(stamp) $1: posted at $(A shell "date -u '+%T'" | tr -d '\r')"
  # dismiss another app's ANR dialog that a clock jump can raise
  A shell input keyevent KEYCODE_BACK >/dev/null 2>&1 || true
  return 0
}
actions_of(){ # actions_of <tag>: the action titles in Piggybow's notification record, one per line
  awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$T/notif-$1.txt" \
    | grep -oE '^ *\[[0-9]+\] "[^"]*"' | sed -E 's/^ *\[[0-9]+\] "(.*)"$/\1/'
}
title_of(){ awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$T/notif-$1.txt" | grep -m1 -oE 'android\.title=String \(.*\)' | sed -E 's/.*\((.*)\)/\1/'; }
text_of(){ awk -v p="pkg=$P" 'index($0,p){on=1;n=0} on{n++; print; if (n>80) on=0}' "$T/notif-$1.txt" | grep -m1 -oE 'android\.text=String \(.*\)' | sed -E 's/.*\((.*)\)/\1/'; }
dump(){ A shell uiautomator dump /sdcard/114.xml >/dev/null 2>&1; A pull /sdcard/114.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/114.xml; }
tap_text(){ # tap_text <dump tag> <exact text>: taps the centre of the first node with that text (the shade)
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys
x = open(sys.argv[1], encoding="utf-8").read(); want = sys.argv[2]
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r' content-desc="([^"]*)"', n)
    lab = (t.group(1) if t else "") or (d.group(1) if d else "")
    lab = lab.replace("&amp;", "&")
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if b and lab.strip().lower() == want.lower():
        x1, y1, x2, y2 = map(int, b.groups()); print((x1 + x2) // 2, (y1 + y2) // 2); break
PY
}
shade_tap(){ # shade_tap <tag> <text>: expand the shade, tap that text (expanding the notification once if needed)
  local xy
  A shell cmd statusbar expand-notifications; sleep 2
  dump "$1"; xy=$(tap_text "$1" "$2")
  if [ -z "$xy" ]; then   # collapsed: a swipe down on the notification shows its actions
    xy=$(tap_text "$1" "Piggybow")
    [ -n "$xy" ] && A shell input swipe ${xy% *} ${xy#* } ${xy% *} $(( ${xy#* } + 400 )) 300 && sleep 1
    dump "$1-x"; xy=$(tap_text "$1-x" "$2")
  fi
  [ -n "$xy" ] || { echo "$(stamp) $1: '$2' not found in the shade"; return 1; }
  A shell input tap $xy; return 0
}
add_on_spent(){ # add_on_spent <tag>: the Add sheet is up with Spent selected (within 15 s)
  local k
  for k in $(seq 1 15); do
    dump "$1"
    if grep -q 'resource-id="add-amount"' "$OUT/$1.xml"; then
      grep -oE '<node [^>]*resource-id="add-seg-spent"[^>]*>' "$OUT/$1.xml" | grep -q 'selected="true"' && { echo spent; return 0; }
      echo "add-but-not-spent"; return 1
    fi
    sleep 1
  done
  echo "no-add-sheet"; return 1
}

# RA-1, per language
# RA_PART: all (default), 1 (RA-1 only, group-114a), 2tl (RA-2t and RA-2l, group-114b), 2wcl (RA-2w, RA-2c, RA-2l, group-114c): one job has 60 minutes, and each reminder takes about 5
PART=${RA_PART:-all}
if [ "$PART" = all ] || [ "$PART" = 1 ]; then
for L in en-US de-DE es-ES fr-FR pt-BR; do
  A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales "$L"
  if MF_NAME="114r-$L" mf flows/pb1/114r_reminder_on.yaml; then
    A shell input keyevent KEYCODE_HOME
    if fire_next "ra1-$L"; then
      ACTS=$(actions_of "ra1-$L" | tr '\n' '|'); TI=$(title_of "ra1-$L"); TX=$(text_of "ra1-$L")
      A shell cmd statusbar expand-notifications; sleep 2; snap "ra1-$L"
      A shell cmd statusbar collapse >/dev/null 2>&1
      if [ "$ACTS" = "${LABEL[$L]}|" ]; then
        row "RA-1-$L" PASS "posted, title '$TI', text '$TX'; its one action '${LABEL[$L]}' (shot ra1-$L)"
      else
        row "RA-1-$L" FAIL "actions '$ACTS' ('${LABEL[$L]}|' expected); title '$TI', text '$TX' (shot ra1-$L)"
      fi
    else
      row "RA-1-$L" FAIL "the reminder didn't post (see the log)"
    fi
  else
    row "RA-1-$L" FAIL "flow 114r (start, first spend, Yes to the offer) in $L"
  fi
done
fi
[ "$PART" = 1 ] && exit 0

# RA-2, English, set up afresh
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales en-US
if ! MF_NAME=114r-ra2 mf flows/pb1/114r_reminder_on.yaml; then
  row RA-2 FAIL "flow 114r (the English set-up)"; exit 1
fi

if [ "$PART" = all ] || [ "$PART" = 2wcl ]; then
# RA-2w warm: in the background, the action
A shell input keyevent KEYCODE_HOME; sleep 1
if fire_next ra2w && shade_tap ra2w-shade "Add a spend"; then
  S=$(add_on_spent ra2w-add)
  [ "$S" = spent ] && row RA-2w PASS "warm: the action opened the Add sheet on Spent" || row RA-2w FAIL "warm: $S"
else row RA-2w FAIL "warm: the reminder or its action (see the log)"; fi
snap ra2w-add

# RA-2c cold: back to Home in the app (no restart), to the background, the process killed, then the action
A shell input keyevent KEYCODE_BACK; sleep 1; A shell input keyevent KEYCODE_HOME; sleep 1
if fire_next ra2c; then
  A shell am kill "$P"; sleep 2
  PID=$(A shell pidof "$P" | tr -d '\r'); echo "$(stamp) RA-2c after am kill: pid '${PID:-none}'"
  if shade_tap ra2c-shade "Add a spend"; then
    S=$(add_on_spent ra2c-add)
    if [ -z "$PID" ]; then
      [ "$S" = spent ] && row RA-2c PASS "cold (the process gone before the tap): the action opened the Add sheet on Spent" || row RA-2c FAIL "cold: $S"
    else
      [ "$S" = spent ] && row RA-2c INFO "the process survived am kill (pid $PID), so warm again: Add on Spent" || row RA-2c FAIL "$S (the process wasn't killed)"
    fi
  else row RA-2c FAIL "cold: the action not found in the shade"; fi
else row RA-2c FAIL "cold: the reminder didn't post"; fi
snap ra2c-add
fi

# RA-2t the reminder's own tap (not in the 2wcl part)
if [ "$PART" != 2wcl ]; then
A shell input keyevent KEYCODE_BACK; sleep 1; A shell input keyevent KEYCODE_HOME; sleep 1
# the body text, not "Piggybow" (the shade's header carries the app's name too, and tapping that only expands)
if fire_next ra2t && shade_tap ra2t-shade "$(text_of ra2t)"; then
  S=$(add_on_spent ra2t-add)
  case "$S" in spent|add-but-not-spent) row RA-2t PASS "the reminder's own tap opened the Add sheet ($S)" ;; *) row RA-2t FAIL "the reminder's own tap: $S" ;; esac
else row RA-2t FAIL "the reminder or its tap (see the log)"; fi
fi

# RA-2l with the lock on
if MF_NAME=114l mf flows/pb1/114l_lock_on.yaml; then
  A shell input keyevent KEYCODE_HOME; sleep 1
  if fire_next ra2l && shade_tap ra2l-shade "Add a spend"; then
    LK=""; for k in $(seq 1 15); do dump ra2l-lock; grep -q 'resource-id="lock-screen"' "$OUT/ra2l-lock.xml" && { LK=1; break; }; grep -q 'resource-id="add-amount"' "$OUT/ra2l-lock.xml" && break; sleep 1; done
    snap ra2l-lock
    if [ -n "$LK" ]; then
      for k in pin-key-1 pin-key-3 pin-key-5 pin-key-7; do
        xy=$(tap_id ra2l-lock "$k"); [ -n "$xy" ] && A shell input tap $xy || echo "$(stamp) RA-2l: $k not found"
        sleep 0.4
      done
      ok_if_four ra2l-lock
      S=$(add_on_spent ra2l-add)
      [ "$S" = spent ] && row RA-2l PASS "the lock first (shot ra2l-lock), then the PIN: the Add sheet on Spent" || row RA-2l FAIL "after the PIN: $S"
    else
      row RA-2l FAIL "no lock screen after the action (the Add sheet straight away, or nothing)"
    fi
  else row RA-2l FAIL "the reminder or its action (see the log)"; fi
else row RA-2l FAIL "flow 114l (the lock on)"; fi
