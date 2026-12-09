#!/usr/bin/env bash
# #205 (Siri's "Add a spend in Piggybow" on iOS; on Android the shared path it
# changes: lib/core/launch_actions.dart, lib/features/shell/home_shell.dart),
# kind=plus-owned (the home-screen widget is Plus), zone UTC, en-US, the clock
# moved by root for the reminder (as group-114). For every Add row: the sheet
# on Spent, the amount empty, ONE sheet (one add-amount node), and nothing
# saved without Save (after Back, the journal's entries the same count).
#   LA-5c a plain launch from the icon, cold: Home, no sheet
#   LA-1  the launcher's shortcut (long-press the icon, "Add a spend"), cold
#   LA-2  the shortcut, warm, with the app left on Me: the sheet over Home
#         (Home's tab selected after Back)
#   LA-6  the sheet already open with 12 typed, the shortcut again: ONE sheet;
#         the 12 kept, or (INFO) gone with the activity when Android started
#         a new one (a static shortcut's NEW_TASK | CLEAR_TASK); the activity
#         record and the start's flags are logged
#   LA-6w the same with the widget's "+" (the running activity): one sheet,
#         the 12 kept
#   LA-5w a plain launch from the icon, warm, after a shortcut use: no sheet
# LA_PART=control (group-205s, upgrade_from = master): LA-6 and LA-6w on
# master's build, then on the head's in place, and LA-5w
#   LA-4w / LA-4c the daily reminder's "Add a spend", warm and cold
#   LA-7w / LA-7c the home-screen widget's "+", warm and cold
#   LA-3c the app lock on (PIN 1357), the shortcut cold: the lock first with
#         no sheet in view; after the PIN, the sheet
#   LA-3w the lock on, the widget's "+" (its own intent if the locked face
#         has no "+"): the lock first with no sheet in view; after the PIN,
#         the sheet
# Cold = Piggybow in the background, then `am kill` (its process gone, its
# widget and notification intents kept; force-stop would cancel them).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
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
cold(){ # cold <tag>: Piggybow to the background, then its process killed; true when gone
  home; A shell am kill "$P"; sleep 2
  local pid; pid=$(A shell pidof "$P" | tr -d '\r')
  echo "$(stamp) $1: after am kill, pid '${pid:-none}'"; [ -z "$pid" ]
}

# --- the launcher: the icon and its shortcut (group-186's way) ----------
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
icon(){ # icon <tag>: tap Piggybow's icon in the drawer (a plain launch)
  local r x y n; r=$(drawer_find "$1-drawer"); read -r x y n <<<"$r"
  [ "${n:-0}" -gt 0 ] || return 1
  A shell input tap "$x" "$y"; sleep 6
}
no_sheet_row(){ # no_sheet_row <row> <tag> <what>: Piggybow in front, its tabs, no sheet
  dump "$2"; snap "$2"
  local tabs; tabs=$(grep -oE 'resource-id="tab-(home|timeline|summary|me)"[^>]*selected="true"' "$OUT/$2.xml" | grep -oE 'tab-[a-z]+' | head -1)
  if in_front && [ -n "$tabs" ] && ! grep -q 'resource-id="add-amount"' "$OUT/$2.xml"; then row "$1" PASS "$3: Piggybow on its $tabs, no sheet (shot $2)"
  else row "$1" FAIL "$3: in front $(in_front && echo yes || echo no), the selected tab '${tabs:-none}', a sheet $(grep -q 'resource-id="add-amount"' "$OUT/$2.xml" && echo yes || echo no) (shot $2)"; fi
}
add_row(){ # add_row <row> <tag> <what> <entries before> [extra check text]: the sheet as it should be, closed, nothing saved
  local S C N2
  S=$(sheet "$2-add"); snap "$2-add"
  if add_ok "$S"; then
    C=$(close_sheet "$2-closed"); N2=$(entries "$2")
    if [ "$C" = closed ] && [ "$N2" = "$4" ]; then row "$1" PASS "$3: the Add sheet on Spent, one sheet, the amount empty ('${S#* * }'); Back: closed, nothing saved (entries $4 → $N2) (shot $2-add)${5:+; $5}"
    else row "$1" FAIL "$3: the sheet right, but after Back: $C, entries $4 → $N2"; fi
  else row "$1" FAIL "$3: '$S' (want: spent 1 <empty>) (shot $2-add)"; fi
}
pin(){ # pin <tag>: 1357 on the lock screen in that dump
  local k xy d=""
  for k in pin-key-1 pin-key-3 pin-key-5 pin-key-7; do
    xy=$(rid "$1" "$k"); [ -n "$xy" ] && A shell input tap $xy || echo "$(stamp) $1: $k not found"
    sleep 0.4
  done
  # F-PIN-AUTOSUBMIT: OK only if the dots still read 4 after up to 3 s (a pad
  # that auto-submits leaves 4; one that waits for OK stays there).
  # A dump that failed is tried again, not read as "left 4"; a good dump
  # without pin-dots is "gone". No good dump at all: OK, as before. OK's
  # place comes from the pad's own dump (the pad hasn't moved).
  for k in 1 2 3; do
    sleep 1; dump "$1-dots$k" || continue
    d=$(att "$(node "$1-dots$k" pin-dots)" content-desc); [ -n "$d" ] || d=$(att "$(node "$1-dots$k" pin-dots)" text); d=${d%% *}
    [ -n "$d" ] || d=gone
    [ "$d" = 4 ] || break
  done
  if [ "$d" = 4 ] || [ -z "$d" ]; then
    xy=$(rid "$1" pin-key-ok); [ -n "$xy" ] && A shell input tap $xy || echo "$(stamp) $1: pin-key-ok not found"
  else echo "$(stamp) $1: no OK needed (dots '$d')"; fi
}

# --- the reminder (group-114's way) ---------------------------------------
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

# --- the widget (group D's way) -------------------------------------------
bound(){ A shell dumpsys appwidget | tr -d '\r' | grep -c "ComponentInfo{$P/" ; }
WIDGET=""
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
plus_intent(){ A shell am start -a com.burrowsoft.piggybow.action.ADD_SPEND --ez com.burrowsoft.piggybow.extra.FROM_WIDGET true -f 0x10000000 -n "$P/com.burrowsoft.piggybow.MainActivity" >/dev/null 2>&1; sleep 3; }
widget_plus(){ # widget_plus <tag>: the home screen, the widget's "+" tapped (echo how)
  local xy; home; dump "$1-home"; snap "$1-home" >/dev/null
  xy=$(rid "$1-home" '.*:id/widget_add')
  if [ -n "$xy" ]; then A shell input tap $xy; sleep 3; echo "the widget's +"
  else plus_intent; echo "the +'s own intent (no + on the face)"; fi
}

# --- over an open sheet (LA-6, LA-6w) --------------------------------------
# The activity Android shows (its record) and how it was started, before and
# after: a launcher's static shortcut is started with NEW_TASK | CLEAR_TASK
# by default (a new activity, so a new Flutter engine: what was typed is
# gone, with one sheet); the widget's "+" and the reminder reach the running
# activity (onNewIntent), where the Dart side must keep the open sheet.
act(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -oE "ActivityRecord\{[0-9a-f]+ u0 $P/[^ ]+ t[0-9]+\}"; }
launch_of(){ # the start's intent as dumpsys prints it (Android 14 writes "Intent { … }" or "intent={…}"), flags included
  A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -oE "([Ii]ntent=?\{|Intent \{)[^}]*$P/[^}]*\}"
}
pics(){ A shell run-as "$P" find files cache -name '*.jpg' 2>/dev/null | tr -d '\r' | sort; }
state(){ # state <tag>: "amount|note|category|photo", each read where it's in view, the same
  # way before and after (run 47029977668 read the photo at the bottom before and at the
  # top after, and called it gone): the sheet scrolled to its photo (flow 205t), then to
  # its amount (flow 205a); the sheet is left at its top
  local a n c p
  MF_NAME="205t-$1" mf flows/pb1/205t_thumb.yaml >/dev/null 2>&1; dump "$1-low"
  p=$([ -n "$(node "$1-low" photo-thumb)" ] && echo photo || echo none)
  n=$(att "$(node "$1-low" add-note)" text)
  if MF_NAME="205a-$1" mf flows/pb1/205a_amount.yaml >/dev/null 2>&1 && dump "$1-top"; then
    a=$(att "$(node "$1-top" add-amount)" text)
    [ -n "$n" ] || n=$(att "$(node "$1-top" add-note)" text)
    c=$([ "$(att "$(node "$1-top" add-cat-food)" selected)" = true ] || [ "$(att "$(node "$1-top" add-cat-food)" checked)" = true ] && echo food || echo none)
  else a="<not read>"; c="<not read>"; fi
  echo "${a:-<empty>}|${n:-<empty>}|$c|$p"
}
over_open(){ # over_open <row> <tag> <shortcut|widget>: the sheet open and filled (12, Food, a note, a photo), not saved; then that Add again
  local A0 A1 P0 P1 F S s c t C N2 HOW ST0 ST1 PI0 PI1 PI2 NOTE="Open$2"
  A push "$HERE/fixtures/receipt-test.jpg" /sdcard/Pictures/pb-receipt-test.jpg >/dev/null 2>&1
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2
  front
  if ! MF_NAME="205f-$2" mf flows/pb1/205f_fill.yaml -e "NOTE=$NOTE"; then
    row "$1" FAIL "flow 205f: the sheet filled (12, Food, the note, the photo) (the step is in its log)"; front; close_sheet "$2-closed" >/dev/null; return
  fi
  for k in 1 2; do dump "$2-filled"; grep -q 'resource-id="add-amount"' "$OUT/$2-filled.xml" && break; sleep 1; done
  ST0=$(state "$2-filled"); PI0=$(pics | tr '\n' ' ')
  if ! printf '%s' "$ST0" | grep -qE "^[^|]*12[^|]*\|[^|]*$NOTE[^|]*\|[^|]*\|photo$"; then
    row "$1" FAIL "the filled sheet not read before the $3 ('$ST0'; want 12, the note $NOTE, a photo): nothing to compare"; front; close_sheet "$2-closed" >/dev/null; return
  fi
  A0=$(act); P0=$(A shell pidof "$P" | tr -d '\r')
  echo "$(stamp) $1: the sheet before: $ST0; the app's pictures: ${PI0:-none}"
  if [ "$3" = shortcut ]; then
    shortcut "$2" || { row "$1" FAIL "the long-press menu's 'Add a spend'"; front; close_sheet "$2-closed" >/dev/null; return; }
  else
    HOW=$(widget_plus "$2"); [ "$HOW" = "the widget's +" ] || { row "$1" FAIL "no + on the widget's face"; front; close_sheet "$2-closed" >/dev/null; return; }
  fi
  S=$(sheet "$2-again"); snap "$2-again" >/dev/null; read -r s c t <<<"$S"
  ST1=$(state "$2-again"); PI1=$(pics | tr '\n' ' ')
  A1=$(act); P1=$(A shell pidof "$P" | tr -d '\r'); F=$(launch_of)
  echo "$(stamp) $1: the activity $A0 → $A1; pid $P0 → $P1; its start $F"
  echo "$(stamp) $1: the sheet after: $ST1; the app's pictures: ${PI1:-none}"
  C=$(close_sheet "$2-closed"); sleep 2; N2=$(entries "$2"); PI2=$(pics | tr '\n' ' ')
  echo "$(stamp) $1: after Back: $C; entries $E0 → $N2; the app's pictures: ${PI2:-none}"
  local SAME; [ "$A1" = "$A0" ] && SAME=yes || SAME=no
  if [ "$c" != 1 ]; then row "$1" FAIL "the $3 over an open, filled sheet: '$S', not ONE sheet (shots 205-filled-$NOTE, $2-again)"
  elif [ "$ST1" = "$ST0" ]; then
    if [ "$C" = closed ] && [ "$N2" = "$E0" ] && { [ -z "${LA_REQUIRE_SAME:-}" ] || [ "$SAME" = yes ]; }; then row "$1" PASS "the sheet open and filled ($ST0), the $3: still one sheet, everything kept ($ST1), no sheet over it (the same activity: $SAME); Back: closed, nothing saved (entries $E0 → $N2); the app's pictures before / with it / after Back: ${PI0:-none} / ${PI1:-none} / ${PI2:-none} (shots 205-filled-$NOTE, $2-again)"
    elif [ -n "${LA_REQUIRE_SAME:-}" ] && [ "$SAME" != yes ]; then row "$1" FAIL "everything kept, but not in the same activity record and task ($A0 → $A1)"
    else row "$1" FAIL "one sheet with everything kept, but after Back: $C, entries $E0 → $N2"; fi
  elif [ "$SAME" = no ]; then LV=INFO; [ -n "${LA_EXPECT_KEEP:-}" ] && LV=FAIL; row "$1" "$LV" "the $3 over an open, filled sheet: one sheet ('$S'); what was in it before ($ST0) and after ($ST1): lost with the old activity, as Android started a new one ($A0 → $A1, pid $P0 → $P1; $F). Back: $C, entries $E0 → $N2; the app's pictures before / after / after Back: ${PI0:-none} / ${PI1:-none} / ${PI2:-none} (shots 205-filled-$NOTE, $2-again)"
  else row "$1" FAIL "the $3 over an open, filled sheet: one sheet, but in the same activity ($A1) it changed: $ST0 → $ST1 (the open sheet replaced?) (shots 205-filled-$NOTE, $2-again)"; fi
}

PART=${LA_PART:-all}   # control: group-205s (LA-6 and LA-6w on master, then on the head in place, and LA-5w)

# --- set-up: the start, a first spend, Yes to the reminder (flow 114r) ----
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales en-US
MF_NAME=114r-205 mf flows/pb1/114r_reminder_on.yaml || { row LA-0 FAIL "flow 114r (the start, a first spend, the reminder on)"; exit 1; }
E0=$(entries la0); echo "$(stamp) set-up: entries $E0"
case "$E0" in ''|unread|0) row LA-0 FAIL "the set-up's journal read as entries '$E0' (want 1 or more): 'nothing saved' couldn't be checked"; exit 1 ;; esac

# LA_PART=control (group-205s, with upgrade_from = master): over an open sheet
# on master's build first (the control), then the head's build in place
if [ "$PART" = control ]; then
  [ -n "${UPGRADE_APK:-}" ] || { row LA-6-master FAIL "no upgrade_from: no master build in this job"; exit 1; }
  place_widget && WIDGET=1 || echo "$(stamp) the widget wasn't placed: the widget rows can't run"
  over_open LA-6-master la6m shortcut
  if [ -n "$WIDGET" ]; then over_open LA-6w-master la6wm widget; else row LA-6w-master FAIL "the widget couldn't be placed"; fi
  upgrade_to_head || { row LA-6 FAIL "the head's APK, in place over master's"; exit 1; }
  front; sleep 3; home
  over_open LA-6 la6 shortcut
  if icon la5w; then no_sheet_row LA-5w la5w-app "a plain launch from the icon, warm, after the shortcut's use"
  else row LA-5w FAIL "Piggybow's icon not found in the drawer"; fi
  if [ -n "$WIDGET" ]; then over_open LA-6w la6w widget; else row LA-6w FAIL "the widget couldn't be placed"; fi
  exit 0
fi

if [ "$PART" = all ]; then
# LA-5c a plain launch, cold
A shell am force-stop "$P"; sleep 1
if icon la5c; then no_sheet_row LA-5c la5c-app "a plain launch from the icon, cold"
else row LA-5c FAIL "Piggybow's icon not found in the drawer"; fi

# LA-1 the shortcut, cold
if cold la1; then
  if shortcut la1; then add_row LA-1 la1 "the shortcut, cold" "$E0"
  else row LA-1 FAIL "the long-press menu's 'Add a spend' (see the log)"; fi
else row LA-1 INFO "am kill left the process (warm again), so not cold"; fi

# LA-2 the shortcut, warm, the app left on Me
front; dump la2-pre; xy=$(rid la2-pre tab-me); [ -n "$xy" ] && A shell input tap $xy; sleep 2
dump la2-me; ME=$(tab_sel la2-me tab-me && echo yes || echo no)
if shortcut la2; then
  S=$(sheet la2-add); snap la2-add
  if add_ok "$S"; then
    C=$(close_sheet la2-closed); N2=$(entries la2)
    if [ "$C" = closed ] && tab_sel la2-closed tab-home && [ "$N2" = "$E0" ]; then row LA-2 PASS "the shortcut, warm, Piggybow left on Me (selected: $ME): the Add sheet on Spent, one sheet, the amount empty; Back: Home with its tab selected, nothing saved (entries $E0 → $N2) (shots la2-add)"
    else row LA-2 FAIL "after Back: $C, Home's tab selected $(tab_sel la2-closed tab-home && echo yes || echo no), entries $E0 → $N2"; fi
  else row LA-2 FAIL "warm from Me: '$S' (shot la2-add)"; fi
else row LA-2 FAIL "the long-press menu's 'Add a spend' (see the log)"; fi
fi

# LA-6 the sheet already open with 12 typed, the shortcut again
over_open LA-6 la6 shortcut
# LA-6i (#215 re-merged on #186; the Reviewer): LA-6 with another icon on.
# Sleepy picked (Plus on in this build) and the app left, so Happy's
# .MainActivity is off; then the filled sheet and the shortcut again: the same
# activity record and task, everything kept. Happy back after, for the rows below.
if [ -n "${LA_215:-}" ]; then
  launch_on(){ A shell pm query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$P" 2>/dev/null | tr -d '\r' | grep -oE "$P/[A-Za-z0-9_.]+" | sed -E 's/.*\.//' | sort -u | tr '\n' ' ' | sed 's/ $//'; }
  wait_on(){ local k e; for k in $(seq 1 "$2"); do e=$(launch_on); [ "$e" = "$1" ] && return 0; sleep 1; done; echo "$(stamp) launcher entries '$e' (want $1)"; return 1; }
  if MF_NAME=186o-la6i mf flows/pb1/186o_open.yaml -e TAG=la6i && MF_NAME=186p-la6i mf flows/pb1/186p_pick.yaml -e ICON=sleepy -e NAME=Sleepy && home && wait_on IconSleepy 10; then
    echo "$(stamp) LA-6i: Sleepy on, launcher entries '$(launch_on)'"
    LA_REQUIRE_SAME=1 over_open LA-6i la6i shortcut
  else row LA-6i FAIL "Sleepy not on after the leave (launcher entries '$(launch_on)'; flows 186o/186p)"; fi
  if MF_NAME=186o-la6h mf flows/pb1/186o_open.yaml -e TAG=la6h && MF_NAME=186p-la6h mf flows/pb1/186p_pick.yaml -e ICON=happy -e NAME=Happy && home && wait_on MainActivity 10; then echo "$(stamp) Happy back: '$(launch_on)'"
  else echo "$(stamp) Happy not back ('$(launch_on)'): the rows below run with that entry"; fi
fi

# LA-5w a plain launch, warm, after a shortcut use
if icon la5w; then no_sheet_row LA-5w la5w-app "a plain launch from the icon, warm, after the shortcut's use"
else row LA-5w FAIL "Piggybow's icon not found in the drawer"; fi

if [ "$PART" = all ]; then
# LA-4w / LA-4c the reminder's "Add a spend"
home
if fire_next la4w && shade_tap la4w-shade "Add a spend"; then sleep 2; add_row LA-4w la4w "the reminder's 'Add a spend', warm" "$E0"
else row LA-4w FAIL "the reminder or its action (see the log)"; fi
home
if fire_next la4c; then
  if cold la4c; then
    if shade_tap la4c-shade "Add a spend"; then sleep 2; add_row LA-4c la4c "the reminder's 'Add a spend', cold" "$E0"
    else row LA-4c FAIL "the action not in the shade"; fi
  else row LA-4c INFO "am kill left the process, so not cold"; fi
else row LA-4c FAIL "the reminder didn't post"; fi
A shell cmd statusbar collapse >/dev/null 2>&1
fi

# The widget on the home screen
if place_widget; then WIDGET=1; else echo "$(stamp) the widget wasn't placed: LA-7 can't run"; fi

# LA-6w the sheet already open with 12 typed, the widget's "+" (the running activity)
if [ -n "$WIDGET" ]; then over_open LA-6w la6w widget
else row LA-6w FAIL "the widget couldn't be placed (flow 205p and the drag; see the log)"; fi
[ "$PART" = all ] || exit 0

# LA-7w / LA-7c the widget's "+"
if [ -n "$WIDGET" ]; then
  front; home
  HOW=$(widget_plus la7w); echo "$(stamp) LA-7w: $HOW"
  if [ "$HOW" = "the widget's +" ]; then add_row LA-7w la7w "the widget's +, warm" "$E0"; else row LA-7w FAIL "no + on the widget's face with the lock off (shot la7w-home)"; fi
  if cold la7c; then
    HOW=$(widget_plus la7c); echo "$(stamp) LA-7c: $HOW"
    if [ "$HOW" = "the widget's +" ]; then add_row LA-7c la7c "the widget's +, cold" "$E0"; else row LA-7c FAIL "no + on the widget's face (shot la7c-home)"; fi
  else row LA-7c INFO "am kill left the process, so not cold"; fi
else
  row LA-7w FAIL "the widget couldn't be placed (flow 205p and the drag; see the log)"
  row LA-7c FAIL "the widget couldn't be placed"
fi

# LA-3c / LA-3w the app lock on
locked_row(){ # locked_row <row> <tag> <what>: the lock first, no sheet in view; the PIN; then the sheet
  local S S2 N2 C
  S=$(sheet "$2-lock"); snap "$2-lock"
  case "$S" in
    "lock 0 -")
      pin "$2-lock"; sleep 2
      S2=$(sheet "$2-add"); snap "$2-add"
      if add_ok "$S2"; then
        C=$(close_sheet "$2-closed"); N2=$(entries "$2")
        if [ "$C" = closed ] && [ "$N2" = "$E0" ]; then row "$1" PASS "$3: the lock screen first with no sheet in view (shot $2-lock); after the PIN the Add sheet on Spent, one sheet, the amount empty (shot $2-add); Back: closed, nothing saved (entries $E0 → $N2)"
        else row "$1" FAIL "$3: after the PIN the sheet right, then Back: $C, entries $E0 → $N2"; fi
      else row "$1" FAIL "$3: the lock first, but after the PIN: '$S2' (shot $2-add)"; fi ;;
    lock*) row "$1" FAIL "$3: the lock screen with the sheet's field in view too ('$S') (shot $2-lock)" ;;
    *) row "$1" FAIL "$3: no lock screen first: '$S' (shot $2-lock)" ;;
  esac
}
if MF_NAME=114l-205 mf flows/pb1/114l_lock_on.yaml; then
  if cold la3c; then
    if shortcut la3c; then locked_row LA-3c la3c "the lock on, the shortcut, cold"
    else row LA-3c FAIL "the long-press menu's 'Add a spend'"; fi
  else row LA-3c INFO "am kill left the process, so not cold"; fi
  front; home
  HOW=$(widget_plus la3w); echo "$(stamp) LA-3w: $HOW"
  locked_row LA-3w la3w "the lock on, $HOW, warm"
else
  row LA-3c FAIL "flow 114l (the lock on)"; row LA-3w FAIL "flow 114l (the lock on)"
fi

# #215 (group-215, LA_215=1): the shortcut's first stop, and Recents
if [ -n "${LA_215:-}" ]; then
  # S215-6: the launcher's shortcut starts the non-exported first stop at all
  N6=$(grep -c "cmp=$P/com\.burrowsoft\.piggybow\.AddSpendShortcutActivity" "$OUT/shortcut-starts.txt" 2>/dev/null)
  D6=$(A logcat -d 2>/dev/null | tr -d '\r' | grep -c "Permission Denial.*AddSpendShortcutActivity")
  # the second hop of each use (re-merged on #186): the START right after the first stop's, by its component; never a launcher alias
  HOPS=$(awk '/^== /{ if (f) print (h == "" ? "none" : h); f = 0; h = ""; next } /AddSpendShortcutActivity/{ f = 1; h = ""; next } f == 1 && h == "" && /START u0/{ if (match($0, /cmp=[^ }]+/)) h = substr($0, RSTART + 4, RLENGTH - 4) } END { if (f) print (h == "" ? "none" : h) }' "$OUT/shortcut-starts.txt" 2>/dev/null | sed -E "s#^$P/com\.burrowsoft\.piggybow\.##" | sort | uniq -c | awk '{ printf "%s×%s ", $2, $1 }')
  echo "$(stamp) S215-6 the second hops: ${HOPS:-none read}"
  BADH=$(printf '%s' "$HOPS" | grep -oE '(^| )[^ ]+×' | grep -vE '(^| )PiggybowActivity×' | tr -d ' ')
  echo "$(stamp) S215-6: the shortcut's starts (shortcut-starts.txt):"; sed 's/^/  /' "$OUT/shortcut-starts.txt" 2>/dev/null | cut -c1-260
  if [ "${N6:-0}" -gt 0 ] && [ "$D6" = 0 ] && [ -n "$HOPS" ] && [ -z "$BADH" ]; then row S215-6 PASS "the launcher's shortcut starts the non-exported first stop (.AddSpendShortcutActivity in $N6 of Android's START lines, shortcut-starts.txt), no permission denial, and its second hop is the activity itself each time ($HOPS), never a launcher alias"
  else row S215-6 FAIL "START lines naming .AddSpendShortcutActivity: ${N6:-0}; permission denials: $D6; the second hops: ${HOPS:-none read} (want PiggybowActivity only; shortcut-starts.txt)"; fi
  # S215-5: a use of the shortcut adds nothing to Recents. Read as dumpsys's
  # recent tasks before and after one warm use (the overview's cards carry no
  # app name for the dump; and a test run leaves Recents entries of its own,
  # such as Maestro's first launch: run 47029977668's #8, so "exactly one" isn't
  # the shortcut's to answer)
  rc(){ A shell dumpsys activity recents 2>/dev/null | tr -d '\r' > "$OUT/recents-$1.txt"; grep -E '^\s*\* Recent #[0-9]+: Task\{' "$OUT/recents-$1.txt" | grep -c "$P"; }
  front; R0=$(rc before)
  if shortcut s215; then
    S=$(sheet s215-add)
    case "$S" in lock*) pin s215-add; sleep 2; S=$(sheet s215-add2) ;; esac   # the lock is on from LA-3: the PIN first
    C=$(close_sheet s215-closed)
    R1=$(rc after); F5=$(grep -c 'AddSpendShortcutActivity' "$OUT/recents-after.txt")
    home; A shell input keyevent KEYCODE_APP_SWITCH; sleep 3; snap s215-recents >/dev/null; A shell input keyevent KEYCODE_HOME; sleep 2
    if add_ok "$S" && [ "$C" = closed ] && [ "$R1" = "$R0" ] && [ "$F5" = 0 ]; then row S215-5 PASS "one more use of the shortcut, warm: the sheet as it should be ('$S'), and Recents the same: Piggybow's entries $R0 → $R1, the first stop never listed (recents-before.txt, recents-after.txt; the overview: shot s215-recents)"
    else row S215-5 FAIL "the sheet '$S', Back: $C; Piggybow's Recents entries $R0 → $R1; the first stop listed $F5 time(s)"; fi
  else row S215-5 FAIL "the long-press menu's 'Add a spend'"; fi
fi
