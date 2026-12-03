#!/usr/bin/env bash
# #221 (Wait list: a restored Add sheet still answers the want it came
# from), kind debug, zone Asia/Bangkok, the clock moved by root (as
# group-165), Android's "Don't keep activities" for the photo pick (as
# group-164's DR-3d; the emulator's developer setting, never a phone's).
# The journal and the draft are read from the app's files (run-as).
#   WD-0 Shoes, about 50, wait 1 day; the next day Home asks "Still want it?"
#   WD-1 "Yes, add it", Shopping, a receipt photo: while the picker is open,
#        files/entry_draft.json names the want ("want" = the Shoes want's key)
#   WD-2 "Don't keep activities" on: Piggybow's screen finished as the picker
#        opened; the pick comes back to a new one with the sheet as it was
#        (50, the note Shoes, the photo), and Add saves it
#   WD-3 the want answered: its status "added", its entry_id the one new
#        spend (the note Shoes, 5000 minor units), one such spend only; Home
#        asks no more, and not after a relaunch either
# Run on master's build too, as the control: there WD-1 and WD-3 are
# expected to FAIL (the link not in the draft; the want left waiting).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put global always_finish_activities 0 >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell settings put global auto_time_zone 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

day(){ # day <MMDD> <YYYY>: noon in UTC+7 on that day, zone Asia/Bangkok, by root (as group-165)
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  A shell settings put global auto_time 0
  A shell settings put global auto_time_zone 0
  A shell setprop persist.sys.timezone Asia/Bangkok
  A shell date -u "${1}0500${2}.00" >/dev/null
  A shell am force-stop "$P"
  sleep 20
  echo "$(stamp) device: $(A shell date | tr -d '\r')"
}
next_day(){ day "$1" 2026; MF_NAME="221-relaunch-$1" mf flows/pb1/137a_relaunch.yaml; }
add_want(){ MF_NAME="165a-$1" mf flows/pb1/165a_add_want.yaml -e NAME="$1" -e AMOUNT="$2" -e DAYS="$3" -e ASKS="$4"; }
top_activity(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 'topResumedActivity=' | sed 's/^ *//'; }
D=files/entry_draft.json
SRC="$HERE/fixtures/receipt-test.jpg"; PIC=/sdcard/Pictures/pb-receipt-test.jpg
J(){ jq -r "$2" "$OUT/journal-$1.json" 2>/dev/null; }   # J <tag> <jq>: a reading of journal_all's file for that tag

# --- WD-0 the want, due the next day
day 1201 2026
MF_NAME=150s-221 mf flows/pb1/150s_home.yaml || { row WD-0 FAIL "the start (flow 150s)"; exit 1; }
if add_want Shoes 50 1 "Asks tomorrow" && next_day 1202 && MF_NAME=165h-Shoes mf flows/pb1/165h_home_card.yaml -e NAME=Shoes; then
  row WD-0 PASS "Shoes, about 50, wait 1 day; on 2 Dec Home asks 'Still want it?' about it (shot 165-card-Shoes)"
else row WD-0 FAIL "the want or its card the next day (flows 165a, 165h)"; exit 1; fi
journal_all wd0 >/dev/null || { row WD-0 FAIL "the journal not read"; exit 1; }
WID=$(J wd0 '.wants // {} | to_entries[] | select(.value.name == "Shoes") | .key' | head -1)
WS0=$(J wd0 ".wants[\"$WID\"].status"); E0=$(J wd0 '.entries // {} | length')
echo "$(stamp) WD-0 the want's key '$WID', status '$WS0'; entries $E0"
[ -n "$WID" ] && [ "$WS0" = waiting ] || { row WD-0 FAIL "the Shoes want not read as waiting from the journal (key '$WID', status '$WS0')"; exit 1; }

# --- WD-1 Yes, add it, a photo: the draft names the want
A push "$SRC" "$PIC" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PIC" >/dev/null 2>&1
sleep 3
A shell settings put global always_finish_activities 1
echo "$(stamp) always_finish_activities: $(A shell settings get global always_finish_activities | tr -d '\r')"
if MF_NAME=221y mf flows/pb1/221y_yes_photo.yaml -e NAME=Shoes -e AMOUNT=50; then
  sleep 2; DB=$(A shell run-as "$P" cat "$D" 2>/dev/null | tr -d '\r'); printf '%s' "$DB" > "$OUT/221-draft.json"
  DW=$(printf '%s' "$DB" | jq -r '.want // empty' 2>/dev/null)
  echo "$(stamp) WD-1 the draft while the picker is open: $(printf '%s' "$DB" | cut -c1-240)"
  if [ -z "$DB" ]; then row WD-1 FAIL "no entry_draft.json while the picker was open (221-draft.json)"
  elif [ "$DW" = "$WID" ]; then row WD-1 PASS "while the picker is open, entry_draft.json names the want (\"want\": \"$WID\", the Shoes want's key) beside 50 and the note (221-draft.json)"
  else row WD-1 FAIL "the draft's want is '${DW:-none}', not the Shoes want's '$WID' (221-draft.json)"; fi
else row WD-1 FAIL "flow 221y (Yes, add it, Shopping, the photo picker)"; exit 1; fi

# --- WD-2 the pick comes back to a new screen: the sheet as it was, the photo; Add
if MF_NAME=221-pick mf flows/pb1/140p_pick.yaml; then
  sleep 4; echo "$(stamp) WD-2 after the pick: top $(top_activity)"
  if MF_NAME=221c mf flows/pb1/221c_restored_add.yaml -e NAME=Shoes -e AMOUNT=50; then
    row WD-2 PASS "\"Don't keep activities\" on: the pick came back to a new screen with the sheet as it was (50, the note Shoes, the photo; shot 221-restored), and Add saved it"
  else row WD-2 FAIL "the sheet after the pick (50, Shoes, the photo) or its Add (flow 221c)"; fi
else row WD-2 FAIL "the system's picker (flow 140p)"; fi
A shell settings put global always_finish_activities 0

# --- WD-3 the want answered by that spend; Home asks no more
sleep 2
if journal_all wd3 >/dev/null; then
  WS=$(J wd3 ".wants[\"$WID\"].status"); WE=$(J wd3 ".wants[\"$WID\"].entry_id")
  NS=$(J wd3 '[.entries // {} | to_entries[] | select(.value.note == "Shoes")] | length')
  EK=$(J wd3 '.entries // {} | to_entries[] | select(.value.note == "Shoes" and .value.amount_minor == 5000) | .key' | head -1)
  echo "$(stamp) WD-3 the want: status '$WS', entry_id '$WE'; spends noted Shoes: $NS (50: '$EK'); entries $E0 → $(J wd3 '.entries // {} | length')"
  H1=no; MF_NAME=221n-after mf flows/pb1/221n_no_card.yaml -e TAG=after && H1=yes
  H2=no; MF_NAME=221-relaunch mf flows/pb1/137a_relaunch.yaml && MF_NAME=221n-relaunch mf flows/pb1/221n_no_card.yaml -e TAG=relaunch && H2=yes
  if [ "$WS" = added ] && [ -n "$EK" ] && [ "$WE" = "$EK" ] && [ "$NS" = 1 ] && [ $H1 = yes ] && [ $H2 = yes ]; then
    row WD-3 PASS "the want answered by that spend: status 'added', entry_id '$WE' = the one spend noted Shoes (5000 minor units); Home asks no more, and not after a relaunch (shots 221-home-after, 221-home-relaunch)"
  else row WD-3 FAIL "the want: status '$WS' (want added), entry_id '$WE' (want the Shoes spend '$EK'); spends noted Shoes $NS (want 1); Home without the card: $H1, after a relaunch: $H2"; fi
else row WD-3 FAIL "the journal not read after the Add"; fi
