#!/usr/bin/env bash
# NT (PR 283): "Not today", the close icon (home-reminder-later) on Home's reminder offer.
# kind=debug (the journal read by run-as), zone UTC; the clock moved a day at a time by root.
#   NT-1  en, a fresh start (notifications unset), a first spend: the offer with its x; the x
#         tapped: the card gone, the pig first, no permission dialog; a relaunch the same day:
#         still away. Journal: reminder_offer_later_day = the phone's day, _count 1, the offer
#         not answered (reminder_offer not true)
#   NT-2  the clock +1 day, a relaunch: the offer is back; the x again: away; count 2, not answered
#   NT-3  +1 day: back; the x a third time: away, and answered for good (reminder_offer true,
#         count 3); +1 day more, a relaunch: still away
#   NT-4  Me > Reminders after that: off, and it turns on (Allow; the 8:00 PM time row shows)
#   NT-5  en: the x's accessibility node: spoken label "Not today", a button, clickable, enabled
#         (what TalkBack reads as "Not today, button"; this image has no TalkBack, so the label
#         and role are read from the accessibility tree TalkBack reads)
#   NT-6  es: the same, "Hoy no"; the card at the normal size and at 320 dp x2 (shots and
#         the title's and the x's boxes as INFO, for the title wrapping beside the x)
# The positive control for each "away": the offer is asserted on screen first (nt_offer,
# nt_back, nt_later's first step), so absent can't pass by not looking.
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "${KIND:-}" = debug ] || { echo "STOP: kind '${KIND:-?}': these rows read the journal by run-as: kind=debug"; exit 1; }
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell wm density reset >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 6
}
trap cleanup EXIT
install_verify || exit $?
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0; A shell settings put global auto_time_zone 0
echo "$(stamp) device: local $(A shell date '+%Y-%m-%d %H:%M %Z' | tr -d '\r'), zone $(A shell getprop persist.sys.timezone | tr -d '\r')"
echo "$(stamp) a screen reader on this image: $(A shell pm list packages 2>/dev/null | tr -d '\r' | grep -ciE 'talkback') package(s) named talkback"

# dump <tag>: the accessibility dump (X) and a shot
X=""
dump(){
  X="$OUT/$1-ui.xml"
  A shell uiautomator dump /sdcard/nt-ui.xml >/dev/null 2>&1
  A pull /sdcard/nt-ui.xml "$X" >/dev/null 2>&1
  A shell rm -f /sdcard/nt-ui.xml
  snap "$1-dump"
  [ -s "$X" ]
}
node(){ tr -d '\r\n' < "$X" | tr '>' '\n' | grep -F -- "$1" | head -1; }
attr(){ printf '%s' "$1" | sed -n "s/.* $2=\"\\([^\"]*\\)\".*/\\1/p"; }
bnd(){ printf '%s' "$1" | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p'; }

# day: the phone's local day (YYYY-MM-DD), the app's day in zone UTC
day(){ A shell date +%Y-%m-%d | tr -d '\r'; }
# next_day: noon of the phone's next local day, set by root; the app stopped
next_day(){
  local d n; d=$(day); n=$(date -u -d "$d +1 day" +%m%d%Y 2>/dev/null)
  [[ "$n" =~ ^[0-9]{8}$ ]] || { echo "$(stamp) no next day from '$d'"; return 1; }
  A shell am force-stop "$P"
  A shell date "${n:0:4}1200${n:4:4}.00" >/dev/null; sleep 20
  echo "$(stamp) device now: local $(A shell date '+%Y-%m-%d %H:%M %Z' | tr -d '\r'); wanted ${n:4:4}-${n:0:2}-${n:2:2}"
  [ "$(day)" = "${n:4:4}-${n:0:2}-${n:2:2}" ]
}
# jset <tag>: "day=<later_day> count=<later_count> answered=<reminder_offer>" from journal-<tag>.json
jset(){
  journal_all "$1" >/dev/null || { echo "unread"; return; }
  python3 - "$OUT/journal-$1.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1], encoding="utf-8")).get("settings", {})
def v(k):
    x = s.get(k)
    return "none" if x is None else str(x).lower()
print("day=%s count=%s answered=%s" % (v("reminder_offer_later_day"), v("reminder_offer_later_count"), v("reminder_offer")))
PY
}

# lab <row> <tag> <label>: the x's node in a fresh dump: the spoken label, a button, clickable, enabled
lab(){
  local r=$1 t=$2 want=$3 n cd tx cl ck en said
  dump "$t" || { row "$r" FAIL "no accessibility dump ($t)"; return; }
  n=$(node 'resource-id="home-reminder-later"')
  [ -n "$n" ] || { row "$r" FAIL "no home-reminder-later node in the dump (shot $t-dump, $t-ui.xml)"; return; }
  cd=$(attr "$n" content-desc); tx=$(attr "$n" text); cl=$(attr "$n" class); ck=$(attr "$n" clickable); en=$(attr "$n" enabled)
  said=${cd:-$tx}
  echo "$(stamp) node home-reminder-later: $n"
  if [ "$said" = "$want" ] && [[ "$cl" == *Button* ]] && [ "$ck" = true ] && [ "$en" = true ]; then
    row "$r" PASS "the x: label '$said' (content-desc '$cd', text '$tx'), class $cl, clickable, enabled: read as \"$want, button\"; box [$(bnd "$n")] (shot $t-dump)"
  else
    row "$r" FAIL "the x: label '$said' ('$want' wanted; content-desc '$cd', text '$tx'), class '$cl', clickable '$ck', enabled '$en' (shot $t-dump, $t-ui.xml)"
  fi
}

A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales en-US

# ---- NT-1, NT-5: en ----
D1=$(day)
if ! MF_NAME=nt-start-en mf flows/pb1/nt_start.yaml -e TAG=en; then row NT-1 FAIL "flow nt_start (a fresh start, a first spend, the offer with its x)"; exit 1; fi
lab NT-5 nt-en "Not today"
E=""
MF_NAME=nt-later-1 mf flows/pb1/nt_later.yaml -e TAG=1 || E="$E the x didn't put it away, or a dialog showed (flow nt-later-1);"
MF_NAME=nt-gone-same mf flows/pb1/nt_gone.yaml -e TAG=same-day || E="$E back after a relaunch the same day (flow nt-gone-same);"
J=$(jset nt1)
[ "$J" = "day=$D1 count=1 answered=none" ] || [ "$J" = "day=$D1 count=1 answered=false" ] || E="$E journal '$J' (day=$D1 count=1, not answered wanted);"
if [ -z "$E" ]; then row NT-1 PASS "day $D1: the offer with its x (shot nt-offer-en); the x: the card gone, the pig first, no dialog (shot nt-later-1); a relaunch the same day: still away (shot nt-gone-same-day); journal $J"
else row NT-1 FAIL "day $D1:$E"; fi

# ---- NT-2: the next day ----
E=""
if next_day; then
  D2=$(day)
  MF_NAME=nt-back-2 mf flows/pb1/nt_back.yaml -e TAG=d2 || E="$E not back on the next day (flow nt-back-2);"
  [ -z "$E" ] && { MF_NAME=nt-later-2 mf flows/pb1/nt_later.yaml -e TAG=2 || E="$E the 2nd x (flow nt-later-2);"; }
  J=$(jset nt2)
  [ "$J" = "day=$D2 count=2 answered=none" ] || [ "$J" = "day=$D2 count=2 answered=false" ] || E="$E journal '$J' (day=$D2 count=2, not answered wanted);"
else D2="?"; E=" the clock didn't move a day;"; fi
if [ -z "$E" ]; then row NT-2 PASS "day $D2: back after a relaunch (shot nt-back-d2); the 2nd x: away (shot nt-later-2); journal $J"
else row NT-2 FAIL "day $D2:$E"; fi

# ---- NT-3: the day after: the 3rd x answers it ----
E=""
if next_day; then
  D3=$(day)
  MF_NAME=nt-back-3 mf flows/pb1/nt_back.yaml -e TAG=d3 || E="$E not back on day 3 (flow nt-back-3);"
  [ -z "$E" ] && { MF_NAME=nt-later-3 mf flows/pb1/nt_later.yaml -e TAG=3 || E="$E the 3rd x (flow nt-later-3);"; }
  J=$(jset nt3)
  [ "$J" = "day=$D3 count=3 answered=true" ] || E="$E journal '$J' (day=$D3 count=3 answered=true wanted);"
  if next_day; then
    D4=$(day)
    MF_NAME=nt-gone-4 mf flows/pb1/nt_gone.yaml -e TAG=d4 || E="$E back on $D4 after the 3rd (flow nt-gone-4);"
    J4=$(jset nt4)
    [ "$J4" = "$J" ] || E="$E journal moved on day 4: '$J4';"
  else E="$E the clock didn't move to day 4;"; fi
else D3="?"; E=" the clock didn't move a day;"; fi
if [ -z "$E" ]; then row NT-3 PASS "day $D3: back (shot nt-back-d3); the 3rd x: away and answered, journal $J; day $D4, a relaunch: still away (shot nt-gone-d4), the journal unchanged"
else row NT-3 FAIL "day $D3:$E"; fi

# ---- NT-4: Me > Reminders ----
if MF_NAME=nt-me mf flows/pb1/nt_me.yaml; then row NT-4 PASS "Me > Reminders after the 3rd x: off (shot nt-me-off), turned on with Allow, the 8:00 PM time row shown, no notifications-off note (shot nt-me-on)"
else row NT-4 FAIL "Me > Reminders (flow nt-me: off first, then on with Allow)"; fi

# ---- NT-6: es ----
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales es-ES
if MF_NAME=nt-start-es mf flows/pb1/nt_start_kept.yaml -e TAG=es; then
  lab NT-6 nt-es "Hoy no"
  W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x[0-9]*$/\1/p' | tail -1)
  for s in normal 320x2; do
    if [ "$s" = 320x2 ]; then
      case "$W" in ''|*[!0-9]*) row NT-6-L INFO "no screen width: no 320 dp pass"; break;; esac
      A shell wm density $(( W * 160 / 320 )); A shell settings put system font_scale 2.0; sleep 4
      MF_NAME=nt-es-top mf flows/pb1/nt_offer_top.yaml >/dev/null 2>&1
    fi
    dump "nt-es-$s" || continue
    NX=$(node 'resource-id="home-reminder-later"'); NT=$(node 'recordatorio')
    row "NT-6-$s" INFO "es, $s: the x [$(bnd "$NX")], the node holding the title [$(bnd "$NT")] ($( [ "$NT" = "$NX" ] && echo same node || echo its own node)) content-desc '$(attr "$NT" content-desc | cut -c1-120)' (shot nt-es-$s-dump)"
  done
else
  row NT-6 FAIL "flow nt_start_kept in es (a fresh start, a first spend, the offer)"
fi
