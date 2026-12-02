#!/usr/bin/env bash
# #115 (the store's rating prompt at a happy moment), kind=debug, zone UTC.
# The CI emulator has no Play Store (google_apis) and signing in is barred, so
# the dialog itself never shows here (phone row P11). What's read: the app's
# own debug lines ("review: asked", then "review: flow unavailable" / "review:
# flow done"), the two days the rule keeps (FlutterSharedPreferences:
# device.rating_first_seen, device.rating_last_asked), and that nothing
# breaks. The happy moment is a goal reached: the app asks once its
# celebration is closed and gone (goal_screens.dart _askAfterClose), so each
# moment is read after the close. The clock is
# moved by root for the rule's 14 and 90 days.
#   RV-0  the min-age control: a goal reached on the first day asks nothing;
#         first_seen is that day, last_asked unset
#   RV-1  (a) 14 days on, a goal reached: one "review: asked", last_asked
#         that day, then the store's answer line (unavailable here)
#   RV-2  (b) harmless: Piggybow alive, no ANR, in front on the screen the
#         close leads to (Home's goal card)
#   RV-3  (c) a second goal reached the same day: no ask, last_asked unchanged
#   RV-4  90 days after that ask, a goal reached: one ask again
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0

pref(){ # pref <key>: the string stored under flutter.<key>, or empty
  A shell run-as "$P" cat shared_prefs/FlutterSharedPreferences.xml 2>/dev/null | tr -d '\r' \
    | grep -oE "<string name=\"flutter\.$1\">[^<]*</string>" | sed -E 's/.*">([^<]*)<.*/\1/'
}
asks(){ A logcat -d 2>/dev/null | grep -c 'review: asked'; }
answer(){ A logcat -d 2>/dev/null | grep -oE 'review: flow (unavailable|done)[^\r]*' | tail -1; }
playcore(){ A logcat -d 2>/dev/null | grep -iE 'PlayCore|ReviewService|In-App Review' | tail -2 | sed -E 's/^.{0,40}: //' | tr '\n' ' ' | cut -c1-200; }
anrs(){ A logcat -d 2>/dev/null | grep -c "ANR in $P"; }
alive(){ [ -n "$(A shell pidof "$P" | tr -d '\r')" ]; }
on_home(){ A shell uiautomator dump /sdcard/115.xml >/dev/null 2>&1; A pull /sdcard/115.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/115.xml; grep -q 'resource-id="goal-create"' "$OUT/$1.xml"; }
day_of(){ A shell date -u +%F | tr -d '\r'; }
clock_to(){ # clock_to <YYYY-MM-DD>: noon UTC that day (no Back after: on Home it closes Piggybow, run 46811443663; 115g brings it to the front)
  A shell date -u "$(date -u -d "$1 12:00:00 UTC" +%m%d%H%M%Y.%S)" >/dev/null
  echo "$(stamp) the clock to $(A shell "date -u '+%F %T'" | tr -d '\r')"
  sleep 3
}
moment(){ # moment <name> <tag>: logcat cleared, a goal reached (shot), the celebration closed, 4 s on
  A logcat -c >/dev/null 2>&1
  MF_NAME="115g-$2" mf flows/pb1/115g_goal_reach.yaml -e NAME="$1" || return 1
  MF_NAME="115c-$2" mf flows/pb1/115c_close.yaml || return 2
  sleep 4
}

MF_NAME=115-start mf flows/pb1/150s_home.yaml || { row RV-0 FAIL "the start"; exit 1; }
D0=$(day_of); echo "$(stamp) day 0: $D0"

# RV-0
moment Bike1 rv0; M=$?
if [ "$M" = 0 ]; then
  N=$(asks); FS=$(pref device.rating_first_seen); LA=$(pref device.rating_last_asked)
  echo "$(stamp) RV-0 asks $N, first_seen '$FS', last_asked '$LA'"
  if [ "$N" = 0 ] && [ "$FS" = "$D0" ] && [ -z "$LA" ]; then row RV-0 PASS "a goal reached on the first day ($D0), its celebration closed: no ask; first_seen $FS, last_asked unset"
  else row RV-0 FAIL "asks $N (0 expected), first_seen '$FS' ($D0 expected), last_asked '$LA' (unset expected)"; fi
else row RV-0 FAIL "flow $([ "$M" = 2 ] && echo 115c || echo 115g) (Bike1)"; fi

# RV-1 and RV-2: 14 days on
D14=$(date -u -d "$D0 + 14 days" +%F); clock_to "$D14"
moment Bike2 rv1; M=$?
if [ "$M" = 0 ]; then
  N=$(asks); LA=$(pref device.rating_last_asked); ANS=$(answer); PC=$(playcore)
  echo "$(stamp) RV-1 asks $N, last_asked '$LA', answer '$ANS', Play Core: $PC"
  if [ "$N" = 1 ] && [ "$LA" = "$D14" ]; then row RV-1 PASS "14 days on ($D14), a goal reached and its celebration closed: one ask; last_asked $LA; the answer: '${ANS:-none logged}'"
  else row RV-1 FAIL "asks $N (1 expected), last_asked '$LA' ($D14 expected), answer '$ANS'"; fi
  A1=$(anrs)
  if alive && [ "$A1" = 0 ] && on_home rv2; then row RV-2 PASS "after the ask: Piggybow alive, no ANR, in front on Home's goal card"
  else row RV-2 FAIL "alive: $(alive && echo yes || echo NO), ANRs $A1, on Home: $(on_home rv2b && echo yes || echo NO)"; fi
else row RV-1 FAIL "flow $([ "$M" = 2 ] && echo 115c || echo 115g) (Bike2)"; row RV-2 FAIL "no moment (RV-1)"; fi

# RV-3: the same day again
moment Bike3 rv3; M=$?
if [ "$M" = 0 ]; then
  N=$(asks); LA3=$(pref device.rating_last_asked)
  if [ "$N" = 0 ] && [ "$LA3" = "$D14" ]; then row RV-3 PASS "a second goal reached the same day, closed: no ask; last_asked still $LA3"
  else row RV-3 FAIL "asks $N (0 expected), last_asked '$LA3' ($D14 expected)"; fi
else row RV-3 FAIL "flow $([ "$M" = 2 ] && echo 115c || echo 115g) (Bike3)"; fi

# RV-4: 90 days after that ask
D104=$(date -u -d "$D14 + 90 days" +%F); clock_to "$D104"
moment Bike4 rv4; M=$?
if [ "$M" = 0 ]; then
  N=$(asks); LA4=$(pref device.rating_last_asked)
  if [ "$N" = 1 ] && [ "$LA4" = "$D104" ]; then row RV-4 PASS "90 days after the ask ($D104), a goal reached and closed: one ask again; last_asked $LA4"
  else row RV-4 FAIL "asks $N (1 expected), last_asked '$LA4' ($D104 expected)"; fi
else row RV-4 FAIL "flow $([ "$M" = 2 ] && echo 115c || echo 115g) (Bike4)"; fi
