#!/usr/bin/env bash
# #174 (gentle challenges: the page, Home's line and the pig's moment),
# kind=plus-owned, zone UTC, English (a fresh install), the clock set by root
# (Thu 3 Dec 2026 on; "Nothing today" shows from 18:00). The challenges have
# no Plus split (free, as built); Plus on only so that fj_full makes an own
# category and CH-7's round trip covers every record kind. Rows from UX's
# list (2 Dec):
#   CH-1  Me → Gentle challenges → Start on "Note 7 days": "0 of 7 days", Stop
#         offered, the others "One at a time" (flow 174s)
#   CH-2  a spend noted: Home's line "Your challenge: 1 of 7 days", the page
#         "1 of 7 days" (flow 174n)
#   CH-5  a day with nothing noted (Fri): the progress stays "1 of 7 days",
#         Home's line too; no guilt word on the page or Home
#   CH-3  Stop is one tap with no message: Start back, nothing asked (174x)
#   CH-4  Home has no challenge line after Stop (174h)
#   CH-6  the pig's moment: No-spend weekend started; Sat and Sun 18:30
#         "Nothing today"; Home: "You did it: No-spend weekend."; after a
#         relaunch not again; the page: none on, Done lists it with its month
#   CH-7  a backup round trip (schema 6): Note 7 days on and No-spend weekend
#         done, Back up, Delete everything, Restore: both back, Home's line
#   CH-9  Back from the page: Home (from its line) or Me (from its row) again,
#         its tab still selected (flow 174b)
#   CH-8  accessibility: (n) each control its own node (Start / Stop buttons,
#         Home's line; the cards containers); (k) the keyboard ring on Stop and
#         on Start (hardware keys; shots); the page has no menus as built;
#         (w) 320 dp wide at text ×2 in German: the page and Home's line (shots,
#         looked at; no "…" in the dump)
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-174; mkdir -p "$WORK"
DL=/sdcard/Download
cleanup(){
  A shell wm size reset >/dev/null 2>&1
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/174.xml >/dev/null 2>&1; A pull /sdcard/174.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/174.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
texts(){ grep -oE '(text|content-desc)="[^"]+"' "$OUT/$1.xml" | sed -E 's/^[a-z-]+="//; s/"$//' | sort -u; }
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }
focused_id(){ grep -oE '<node [^>]*focused="true"[^>]*>' "$OUT/$1.xml" | grep -oE 'resource-id="[^"]+"' | head -1 | sed -E 's/resource-id="(.*)"/\1/'; }
GUILT='streak|fail|missed|broke|behind|reset|lost|gave up|give up|too late|again tomorrow'
clock(){ # clock <MMDDhhmmYYYY.ss UTC>, then a relaunch with the journal kept
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }; sleep 3; A wait-for-device
  A shell settings put global auto_time 0; A shell date -u "$1" >/dev/null; A shell am force-stop "$P"; sleep 3
  echo "$(stamp) device: $(A shell date | tr -d '\r')"
  MF_NAME="137a-$1" mf flows/pb1/137a_relaunch.yaml
}
KBD=$(A shell getevent -pl 2>/dev/null | tr -d '\r' | awk '/^add device/ { dev = $NF } /name:/ && /AT Translated Set 2 keyboard/ { print dev; exit }')
key(){ A shell "sendevent $KBD 1 $1 1; sendevent $KBD 0 0 0; sendevent $KBD 1 $1 0; sendevent $KBD 0 0 0"; sleep 1; }
tab_to(){ # tab_to <id> <tag>: Tab until that id has the focus (25 at most)
  local t F; for t in $(seq 1 25); do key 15; dump "$2-tab$t"; F=$(focused_id "$2-tab$t"); [ "$F" = "$1" ] && return 0; done; return 1; }
line_absent(){ # line_absent <tag>: Home's challenge line, read where it would be: "absent" | "present" | "not in view: …"
  # (flow 174w centres the week card; the line sits right below it, 126 px tall,
  # so "absent" needs the week card in the dump with room under it above the tabs)
  local wk b
  MF_NAME="174w-$1" mf flows/pb1/174w_week.yaml -e "TAG=$1" >&2 || { echo "not in view: flow 174w"; return; }   # its output to the log, not into the answer
  dump "$1-week"; wk=$(node "$1-week" home-week)
  [ -n "$wk" ] || { echo "not in view: no week card in the dump"; return; }
  [ -n "$(node "$1-week" home-challenge)" ] && { echo present; return; }
  b=$(att "$wk" bounds | sed -E 's/^.*\]\[[0-9]+,([0-9]+)\]$/\1/')
  if [ "${b:-9999}" -le 1990 ]; then echo absent; else echo "not in view: the week card's bottom at ${b:-?}"; fi
}
backup_copy(){
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1-$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$1-$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$1-$name" | tr -d ' '
}

# Thu 3 Dec, noon UTC: the start (174s begins with a fresh launch)
A root >/dev/null 2>&1; sleep 3; A wait-for-device
A shell settings put global auto_time 0; A shell date -u 120312002026.00 >/dev/null
echo "$(stamp) device: $(A shell date | tr -d '\r')"

if MF_NAME=174s mf flows/pb1/174s_start.yaml; then
  row CH-1 PASS "Start on Note 7 days: '0 of 7 days', Stop offered, the others 'One at a time' (shot 174-started)"
else row CH-1 FAIL "flow 174s (the step is in its log)"; exit 1; fi

if MF_NAME=174n mf flows/pb1/174n_note.yaml; then
  row CH-2 PASS "a spend noted: Home 'Your challenge: 1 of 7 days', the page '1 of 7 days' (shots 174-home-line, 174-page-1)"
else row CH-2 FAIL "flow 174n (the step is in its log)"; fi

# CH-5: Friday with nothing noted
clock 120412002026.00
if MF_NAME=174l-ch5 mf flows/pb1/174l_line.yaml -e 'TEXT=Your challenge: 1 of 7 days' -e TAG=friday && dump ch5-home \
   && MF_NAME=174o-ch5 mf flows/pb1/174o_open.yaml -e TAG=friday && dump ch5-page; then
  P5=$(att "$(node ch5-page challenge-progress)" content-desc); [ -n "$P5" ] || P5=$(att "$(node ch5-page challenge-progress)" text)
  G=$( { texts ch5-home; texts ch5-page; } | grep -iE "$GUILT" | tr '\n' '|')
  if printf '%s' "$P5" | grep -q '1 of 7 days' && [ -n "$(node ch5-home home-challenge)" ] && [ -n "$(node ch5-page challenges-screen)" ] && [ -z "$G" ]; then row CH-5 PASS "a day with nothing noted: the page still '$P5', Home's line 'Your challenge: 1 of 7 days'; no guilt word on either (shots 174-line-friday, 174-page-friday)"
  else row CH-5 FAIL "the page's progress '$P5'; Home's line in its dump $([ -n "$(node ch5-home home-challenge)" ] && echo yes || echo no), the page in its dump $([ -n "$(node ch5-page challenges-screen)" ] && echo yes || echo no); guilt words: '$G'"; fi
else row CH-5 FAIL "Friday: Home's line or the page (flows 174l / 174o)"; fi

# CH-9: Back from the page returns to the screen it came from, its tab still
# selected (UX, 3 Dec): from Home's line, then from Me's row (one on, so
# Home's line shows). The page is opened again after, for CH-3's Stop.
ch9(){ # ch9 <tag> <tab id> <row id> <screen name>
  local W=""
  if MF_NAME=174b-$1 mf flows/pb1/174b_back.yaml -e TAB=$2 -e ROW=$3 -e TAG=$1 && dump ch9-$1; then
    [ -z "$(node ch9-$1 challenges-screen)" ] || W="$W the page still there after Back;"
    [ "$(att "$(node ch9-$1 "$2")" selected)" = true ] || W="$W $2 not selected (selected='$(att "$(node ch9-$1 "$2")" selected)');"
    [ -n "$(node ch9-$1 "$3")" ] || W="$W $3 not on the screen after Back;"
    if [ -z "$W" ]; then row "CH-9$1" PASS "from $4 ($3), Back: $4 again, $2 selected, the page gone (shots 174-from-$1, 174-back-$1, looked at)"
    else row "CH-9$1" FAIL "$W (dump ch9-$1)"; fi
  else row "CH-9$1" FAIL "flow 174b from $4: the page didn't open from $3, or Back didn't leave it (the step is in its log)"; fi
}
ch9 h tab-home home-challenge Home
ch9 m tab-me me-challenges Me
MF_NAME=174o-ch9 mf flows/pb1/174o_open.yaml -e TAG=ch9 || echo "$(stamp) the page didn't open again after CH-9 (CH-3 starts on it)"

# CH-3, CH-4: Stop, from the page
if MF_NAME=174x mf flows/pb1/174x_stop.yaml; then
  dump ch3-after; snap ch3-after
  ASK=$(texts ch3-after | grep -iE '\?|undo|stopped|are you sure|keep going' | tr '\n' '|')
  if [ -n "$(node ch3-after challenges-screen)" ] && [ -n "$(node ch3-after challenge-start-note_seven_days)" ] && [ -z "$ASK" ]; then row CH-3 PASS "one tap on Stop this challenge: Start back with no other tap (the page and its Start in the dump); no question, Undo or message on the screen after (shot ch3-after)"
  else row CH-3 FAIL "after Stop: the page in the dump $([ -n "$(node ch3-after challenges-screen)" ] && echo yes || echo no), Start $([ -n "$(node ch3-after challenge-start-note_seven_days)" ] && echo yes || echo no); the screen holds: '$ASK' (shot ch3-after)"; fi
else row CH-3 FAIL "flow 174x: Start didn't come back within 5 s of one tap on Stop (a confirmation in between?)"; fi
if MF_NAME=174h mf flows/pb1/174h_home.yaml; then
  L4=$(line_absent ch4)
  if [ "$L4" = absent ]; then row CH-4 PASS "Home after Stop: no challenge line where it sits (the week card in view with room below it: shot 174-week-ch4)"
  else row CH-4 FAIL "Home after Stop: the line $L4 (shot 174-week-ch4)"; fi
else row CH-4 FAIL "flow 174h (Home's challenge line still there, or the way back)"; fi

# CH-6: No-spend weekend, done
if MF_NAME=174o-ch6 mf flows/pb1/174o_open.yaml -e TAG=friday-2 && MF_NAME=174st-ch6 mf flows/pb1/174st_start.yaml -e KIND=no_spend_weekend; then
  clock 120518302026.00
  MF_NAME=174k-sat mf flows/pb1/174k_nothing.yaml -e TAG=sat && MF_NAME=174o-sat mf flows/pb1/174o_open.yaml -e TAG=sat && dump ch6-sat
  PS=$(att "$(node ch6-sat challenge-progress)" content-desc)
  clock 120618302026.00
  if MF_NAME=174k-sun mf flows/pb1/174k_nothing.yaml -e TAG=sun && MF_NAME=174d mf flows/pb1/174d_done.yaml -e 'NAME=No-spend weekend'; then
    # 137a ends on Home (174h starts with Back, which would leave the app here)
    MF_NAME=137a-after-done mf flows/pb1/137a_relaunch.yaml; sleep 3; dump ch6-relaunch; snap ch6-relaunch
    AGAIN=$(texts ch6-relaunch | grep -c 'You did it')
    [ -n "$(node ch6-relaunch home-pig)" ] || AGAIN="$AGAIN (but Home's pig not in the dump: not looked)"
    L6=$(line_absent ch6); [ "$L6" = absent ] || AGAIN="$AGAIN (and Home's line: $L6)"
    MF_NAME=174o-done mf flows/pb1/174o_open.yaml -e TAG=done && dump ch6-page
    D0=$(grep -oE '<node [^>]*>' "$OUT/ch6-page.xml" | grep -E 'resource-id="challenge-done-0"' | head -1)
    DT=$(texts ch6-page | grep -E 'No-spend weekend|December 2026' | tr '\n' '|')
    STARTS=$(grep -oE 'resource-id="challenge-start-[a-z_]+"' "$OUT/ch6-page.xml" | wc -l)
    if [ "$AGAIN" = 0 ] && [ -n "$D0" ] && printf '%s' "$DT" | grep -q 'December 2026' && [ "$STARTS" = 4 ] && [ -z "$(node ch6-page challenge-progress)" ]; then
      row CH-6 PASS "No-spend weekend: Saturday '$PS'; Sunday's Nothing today: Home's pig 'You did it: No-spend weekend.' (shot 174-done); after a relaunch not again (no 'You did it'; Home without a line); the page: none on (4 Start), Done lists it ('$DT')"
    else row CH-6 FAIL "after the moment: 'You did it' on relaunch ×$AGAIN; Done '$DT' (node ${D0:+found}); Start buttons $STARTS; progress node $( [ -n "$(node ch6-page challenge-progress)" ] && echo present || echo absent)"; fi
  else row CH-6 FAIL "Sunday: Nothing today, or the pig's moment (flows 174k / 174d; Saturday read '$PS')"; fi
else row CH-6 FAIL "Start on No-spend weekend (flows 174o / 174st)"; fi

# CH-7: a backup round trip with one on and one done, in a full journal (UX's
# rule after F-BK-1: every kind; the whole journal compared record by record)
A push "$HERE/fixtures/receipt-test.jpg" /sdcard/Pictures/pb-receipt-test.jpg >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2
if MF_NAME=174o-ch7 mf flows/pb1/174o_open.yaml -e TAG=ch7 && MF_NAME=174st-ch7 mf flows/pb1/174st_start.yaml -e KIND=note_seven_days \
   && MF_NAME=fj-ch7 mf flows/pb1/fj_full.yaml -e NOTE=Lunch -e WANT=Kettle; then
  S0=$(journal_all ch7-before); PF0=$(prefs_travel); printf '%s\n' "$S0" | sed 's/^/  /'
  if MF_NAME=142b-ch7 mf flows/pb1/142b_backup_here.yaml -e TAG=ch7; then
  SZ=$(backup_copy ch7); A shell input keyevent KEYCODE_BACK; sleep 2
  if [ "${SZ:-0}" -gt 0 ] && MF_NAME=142c-ch7 mf flows/pb1/142c_restore.yaml -e NOTE=Lunch -e TAG=ch7 \
     && MF_NAME=174l-ch7 mf flows/pb1/174l_line.yaml -e 'TEXT=Your challenge: [0-9]+ of 7 days' -e TAG=restored \
     && MF_NAME=174o-ch7b mf flows/pb1/174o_open.yaml -e TAG=restored && dump ch7-page; then
    S1=$(journal_all ch7-after); PF1=$(prefs_travel); D=$(journal_diff ch7-before ch7-after)
    PR=$(att "$(node ch7-page challenge-progress)" content-desc); DT=$(texts ch7-page | grep -E 'No-spend weekend' | head -1)
    if [ -n "$(node ch7-page challenge-stop)" ] && [ -n "$(node ch7-page challenge-busy-no_spend_weekend)" ] && [ -n "$(node ch7-page challenge-done-0)" ] && [ -z "$D" ] && printf '%s' "$PF0" | grep -q 'pig_name=Mochi' && [ "$PF1" = "$PF0" ]; then
      row CH-7 PASS "a full journal ($SZ bytes) with Note 7 days on and No-spend weekend done: Delete everything, Restore: the whole journal the same record by record ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs the same; Note 7 days on ('$PR', Stop), Done lists No-spend weekend, Home's line back (shots 174-line-restored, 174-page-restored)"
    else row CH-7 FAIL "after the restore: progress '$PR', Stop $( [ -n "$(node ch7-page challenge-stop)" ] && echo yes || echo no), Done '$DT'; the journal's differences: '$(printf '%s' "$D" | tr '\n' ';' | cut -c1-500)'; prefs '${PF0//$'\n'/, }' → '${PF1//$'\n'/, }'"; fi
  else row CH-7 FAIL "the restore, Home's line or the page after it (flows 142c / 174l / 174o)"; fi
  else row CH-7 FAIL "flow 142b (Back up)"; fi
else row CH-7 FAIL "Note 7 days on, or the full journal (flows 174o / 174st / fj_full)"; fi

# CH-8n: each control its own node (the page with one on, then none on below; Home's line)
N=""
[ -s "$OUT/ch7-page.xml" ] || N=" no dump of the page with one on (CH-7 didn't reach it: its row says where);"
for b in challenge-stop; do X=$(node ch7-page "$b"); [ "$(att "$X" clickable)" = true ] || N="$N $b not a clickable node;"; done
for c in challenge-note_seven_days challenge-no_spend_weekend; do X=$(node ch7-page "$c"); [ "$(att "$X" clickable)" != true ] || N="$N $c (a card) clickable;"; done
for s in no_spend_weekend save_weekly note_seven_days wait_wants; do X=$(node ch6-page "challenge-start-$s"); [ "$(att "$X" clickable)" = true ] || N="$N challenge-start-$s not a clickable node;"; done
SB=$(for s in no_spend_weekend save_weekly note_seven_days wait_wants; do att "$(node ch6-page "challenge-start-$s")" bounds; done | sort -u | wc -l)
[ "$SB" = 4 ] || N="$N the 4 Start buttons share bounds ($SB distinct);"
HL=$(node ch5-home home-challenge); [ "$(att "$HL" clickable)" = true ] || N="$N Home's line not a clickable node;"
if [ -z "$N" ]; then row CH-8n PASS "each control its own node: Stop, the 4 Start buttons (4 distinct bounds), Home's line ('$(att "$HL" content-desc)'); the cards are containers, not controls"
else row CH-8n FAIL "$N"; fi

# CH-8k: the keyboard ring (the page has one on: Stop; after it, Start)
K=""
if [ -z "$KBD" ]; then K="no hardware keyboard device"
elif tab_to challenge-stop ch8k; then
  snap ch8k-stop; key 28; sleep 1; dump ch8k-after
  if [ -n "$(node ch8k-after challenge-start-note_seven_days)" ] && tab_to challenge-start-no_spend_weekend ch8k2; then snap ch8k-start
  else K="Enter on Stop didn't bring Start back, or Tab never reached a Start"; fi
else K="Tab never reached challenge-stop"; fi
if [ -z "$K" ]; then row CH-8k PASS "hardware Tab to Stop (the ring: shot ch8k-stop), Enter stops it; Tab to No-spend weekend's Start (the ring: shot ch8k-start). The page has no menus as built (no appMenuItem to ring)"
else row CH-8k FAIL "$K"; fi

# CH-8w: 320 dp at text ×2, German
if MF_NAME=162c-de mf flows/pb1/162c_choose.yaml -e CODE=de; then
  A shell wm size 840x1867; A shell settings put system font_scale 2.0; sleep 3
  echo "$(stamp) display $(A shell wm size | tr -d '\r' | tr '\n' ' '), font_scale $(A shell settings get system font_scale | tr -d '\r')"
  # A fresh start, so Me opens at its top: 162c leaves Me scrolled down to
  # Language, and at text ×2 the row is further up than reveal's 10 s scroll
  # reaches (run 47010597508: CH-8w then read Me, not the page)
  A shell am force-stop "$P"; sleep 1
  W=""
  if MF_NAME=174o-de mf flows/pb1/174o_open.yaml -e TAG=de-top && dump ch8w-top && [ -n "$(node ch8w-top challenges-screen)" ]; then
    A shell input swipe 420 1500 420 500 400; sleep 1; snap ch8w-mid; dump ch8w-mid
    A shell input swipe 420 1500 420 500 400; sleep 1; snap ch8w-end; dump ch8w-end
    { [ -n "$(node ch8w-mid challenges-screen)" ] && [ -n "$(node ch8w-end challenges-screen)" ]; } || W="$W the page left while scrolling (shots ch8w-mid, ch8w-end);"
    # the page again from its top (174o backs out and reopens it), so Start's reveal finds it
    if MF_NAME=174o-de2 mf flows/pb1/174o_open.yaml -e TAG=de-top2 && MF_NAME=174st-de mf flows/pb1/174st_start.yaml -e KIND=note_seven_days; then
      snap ch8w-on; dump ch8w-on
      if MF_NAME=174l-de mf flows/pb1/174l_line.yaml -e 'TEXT=.' -e TAG=de && dump ch8w-home && [ -n "$(node ch8w-home home-challenge)" ]; then :
      else W="$W Home's line not reached (flow 174l);"; fi
    else W="$W Start on Note 7 days not reached (flows 174o / 174st);"; fi
  else W="$W the page not opened at this size (flow 174o; the step is in its log);"; fi
  CUT=$( { texts ch8w-top; texts ch8w-mid; texts ch8w-end; texts ch8w-on; texts ch8w-home; } 2>/dev/null | grep -E '…|\.\.\.$' | tr '\n' '|')
  [ -z "$CUT" ] || W="$W text cut: $CUT;"
  if [ -z "$W" ]; then row CH-8w PASS "German, 320 dp at text ×2: the page top to end (the page in each dump), one on, Home's line, with no text cut in the dumps (shots 174-page-de-top, ch8w-mid, ch8w-end, ch8w-on, 174-line-de, looked at)"
  else row CH-8w FAIL "$W"; fi
else row CH-8w FAIL "Me → Language → Deutsch (flow 162c)"; fi
