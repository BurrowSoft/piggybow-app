#!/usr/bin/env bash
# L72: "Wait a day instead" on the Add sheet (add-wait-instead, the form's last
# row). A new spend goes to the wait list as a 1-day wait instead of the journal.
# kind=debug (the journal read by run-as), en, home currency USD, zone UTC
# until WD-7's last case moves the clock a day by root.
#   WD-1  shown for a new spend, and its state: empty → off; an amount but no
#         name (no note, no category) → off; with a category → on. Off reads
#         enabled=false and clickable=false in the accessibility tree (what
#         TalkBack announces as unavailable, as #276's Repeat row)
#   WD-3  that sheet (12, Food & drinks, no note) tapped: the snack and Undo,
#         the sheet gone; the want named by its category "Food & drinks",
#         1200, USD, 1 day, waiting, due the next day; no entry; the wait
#         list's row asks tomorrow, Timeline has none
#   WD-2  with a note (45, "Concert tickets"): the note is the want's name, 4500
#   WD-4  in another currency (20 EUR at 1.10, "Paris"): no amount
#         (amount_minor null), the currency the home one (USD)
#   WD-5  Undo on the snack: the want goes, nothing else changes, the sheet
#         doesn't come back
#   WD-6  a 45-character note with an emoji at 38: the name is 39 characters
#         plus "…", the emoji whole (counted as characters, not code units)
#   WD-8  the snack by touch, timed: closes by itself in about 8 s (or the phone's
#         longer "Time to take action"); the phone's accessibility state logged
#   WD-7  hidden: on Saved; with Repeat on; on an entry's edit sheet; and
#         opened from Home's "Yes, add it" (the next day) - each with an
#         amount set, and each looked for down the whole form (absent.yaml)
# Every step's journal is kept (journal-wd*.json). Entries stay at 0 until
# WD-7's edit case adds one with Add.
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "${KIND:-}" = debug ] || { echo "STOP: kind '${KIND:-?}': these rows read the journal by run-as: kind=debug"; exit 1; }
cleanup(){ RC=$?
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell settings put global auto_time_zone 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 8   # WD-1..WD-8
}
trap cleanup EXIT
install_verify || exit $?
HERE=$(dirname "$0"); DIN="perl $HERE/dump_in.pl"
dumpx(){ rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/wd.xml >/dev/null 2>&1; A pull /sdcard/wd.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/wd.xml; grep -q "<node " "$OUT/$1.xml" 2>/dev/null; }
attr(){ $DIN "$OUT/$1.xml" add-wait-instead "attr:$2" 2>/dev/null; }
state(){ dumpx "$1" || { echo "no dump"; return; }; echo "enabled=$(attr "$1" enabled) clickable=$(attr "$1" clickable) text='$(attr "$1" content-desc)'"; }
# newwant <before> <after> <name> <amount_minor|null> <currency>: exactly one new want, with these
# fields, wait_days 1, status waiting, due_on = added_on + 1; the entries store unchanged.
newwant(){
  python3 - "$OUT/journal-$1.json" "$OUT/journal-$2.json" "$3" "$4" "$5" <<'PY'
import json, sys, datetime
a = json.load(open(sys.argv[1], encoding="utf-8")); b = json.load(open(sys.argv[2], encoding="utf-8"))
name, amt, cur = sys.argv[3], sys.argv[4], sys.argv[5]
wa, wb = a.get("wants", {}), b.get("wants", {})
new = [wb[k] for k in wb if k not in wa]
gone = [k for k in wa if k not in wb]
bad = []
if len(new) != 1 or gone: bad.append("wants: %d new, %d gone" % (len(new), len(gone)))
if a.get("entries", {}) != b.get("entries", {}): bad.append("entries changed: %d -> %d" % (len(a.get("entries", {})), len(b.get("entries", {}))))
if len(new) == 1:
    w = new[0]
    want_amt = None if amt == "null" else int(amt)
    for k, v in (("name", name), ("amount_minor", want_amt), ("currency", cur), ("wait_days", 1), ("status", "waiting")):
        if w.get(k) != v: bad.append("%s %r, want %r" % (k, w.get(k), v))
    try:
        d0 = datetime.date.fromisoformat(w.get("added_on")); d1 = datetime.date.fromisoformat(w.get("due_on"))
        if (d1 - d0).days != 1: bad.append("due_on %s is not added_on %s + 1" % (d1, d0))
    except Exception as e: bad.append("dates unreadable: %r %r" % (w.get("added_on"), w.get("due_on")))
    print(("OK " if not bad else "BAD ") + json.dumps(w, ensure_ascii=False, sort_keys=True) + ("" if not bad else " | " + "; ".join(bad)))
else:
    print("BAD " + "; ".join(bad))
PY
}
# same <before> <after>: the wants and entries stores record for record the same
same(){
  python3 - "$OUT/journal-$1.json" "$OUT/journal-$2.json" <<'PY'
import json, sys
a = json.load(open(sys.argv[1], encoding="utf-8")); b = json.load(open(sys.argv[2], encoding="utf-8"))
d = [s for s in ("wants", "entries") if a.get(s, {}) != b.get(s, {})]
print("SAME wants %d, entries %d" % (len(b.get("wants", {})), len(b.get("entries", {}))) if not d else "DIFFERENT: " + ", ".join(d))
PY
}
jr(){ journal_all "$1" >/dev/null || echo "$(stamp) journal $1: not read"; }

if ! MF_NAME=wd-home mf flows/pb1/150s_home.yaml; then
  for r in WD-1 WD-3 WD-2 WD-4 WD-5 WD-6 WD-8 WD-7; do row $r FAIL "flow 150s (a fresh start to Home)"; done; exit 1; fi
jr wd0

# WD-1, then WD-3 on the same sheet
S0=""; S1=""; S2=""
if MF_NAME=wd1-open mf flows/pb1/wd_open.yaml && MF_NAME=wd1-e mf flows/pb1/wd_end.yaml -e TAG=empty; then S0=$(state wd1-empty); fi
if [ -n "$S0" ] && MF_NAME=wd1-a mf flows/pb1/wd_amount.yaml -e AMOUNT=12 && MF_NAME=wd1-ae mf flows/pb1/wd_end.yaml -e TAG=amount; then S1=$(state wd1-amount); fi
if [ -n "$S1" ] && MF_NAME=wd1-c mf flows/pb1/wd_cat.yaml -e CAT=food && MF_NAME=wd1-ce mf flows/pb1/wd_end.yaml -e TAG=ready; then S2=$(state wd1-ready); fi
echo "$(stamp) WD-1 empty: $S0 | amount, no name: $S1 | with a category: $S2"
case "$S0|$S1|$S2" in
  "enabled=false clickable=false "*"|enabled=false clickable=false "*"|enabled=true clickable=true "*)
    row WD-1 PASS "a new spend's sheet ends with Wait a day instead: empty → off, 12 without a name → off (enabled=false clickable=false: unavailable to TalkBack), with Food & drinks → on (enabled=true clickable=true) (shots wd-empty, wd-amount, wd-ready)";;
  *) row WD-1 FAIL "empty: ${S0:-not reached}; 12 without a name: ${S1:-not reached}; with a category: ${S2:-not reached} (want off, off, on)";;
esac

if [ -n "$S2" ] && MF_NAME=wd3-tap mf flows/pb1/wd_tap.yaml -e TAG=food; then
  jr wd3; R=$(newwant wd0 wd3 "Food & drinks" 1200 USD)
  if case "$R" in OK*) true;; *) false;; esac && MF_NAME=wd3-list mf flows/pb1/wd_list.yaml -e "NAME=Food & drinks" -e TAG=food; then
    row WD-3 PASS "tapped: the snack 'On your wait list. I'll ask you tomorrow.' with Undo, the sheet gone (shot wd-snack-food); the want: $R; the wait list's row asks tomorrow, Timeline has none (shots wd-list-food, wd-tl-food)"
  else row WD-3 FAIL "the want: $R (or flow wd_list: the step is in its log)"; fi
else row WD-3 FAIL "flow wd_tap after WD-1 (the step is in its log)"; jr wd3; fi

# WD-2: the note names it
if MF_NAME=wd2-open mf flows/pb1/wd_open.yaml && MF_NAME=wd2-a mf flows/pb1/wd_amount.yaml -e AMOUNT=45 \
   && MF_NAME=wd2-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd2-n mf flows/pb1/wd_note.yaml -e "NOTE=Concert tickets" -e "EXPECT=.*Concert tickets.*" && MF_NAME=wd2-tap mf flows/pb1/wd_tap.yaml -e TAG=note; then
  jr wd2; R=$(newwant wd3 wd2 "Concert tickets" 4500 USD)
  if case "$R" in OK*) true;; *) false;; esac && MF_NAME=wd2-list mf flows/pb1/wd_list.yaml -e "NAME=Concert tickets" -e TAG=note; then
    row WD-2 PASS "with a note: the want: $R; the row asks tomorrow, Timeline has none (shots wd-list-note, wd-tl-note)"
  else row WD-2 FAIL "the want: $R (or flow wd_list)"; fi
else row WD-2 FAIL "flows wd_open/wd_amount/wd_cat/wd_note/wd_tap (the step is in their logs)"; jr wd2; fi

# The snack by touch closes on its own after 8 s; wd_list records it if it was still up at 12 s
STAYS=$(find "$OUT" -name 'wd-snack-stays-*.png' 2>/dev/null | sed 's#.*/##' | sort | tr '\n' ' ')
if [ -n "$STAYS" ]; then row WD-SNACK INFO "'On your wait list' still up 12 s after the tap, swiped away to go on: $STAYS(by touch it should close after 8 s; with keys or a screen reader it stays until used)"
else row WD-SNACK INFO "'On your wait list' closed by itself within 12 s each time wd_list ran"; fi

# WD-4: another currency, no amount
if MF_NAME=wd4-open mf flows/pb1/wd_open.yaml && MF_NAME=wd4-eur mf flows/pb1/wd_abroad.yaml \
   && MF_NAME=wd4-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd4-n mf flows/pb1/wd_note.yaml -e NOTE=Paris -e "EXPECT=.*Paris.*" && MF_NAME=wd4-tap mf flows/pb1/wd_tap.yaml -e TAG=eur; then
  jr wd4; R=$(newwant wd2 wd4 Paris null USD)
  case "$R" in OK*) row WD-4 PASS "20 EUR at 1.10: the want: $R (no amount; the home currency; never converted) (shot wd-snack-eur)";; *) row WD-4 FAIL "the want: $R";; esac
else row WD-4 FAIL "flows wd_open/wd_abroad/wd_cat/wd_note/wd_tap (the step is in their logs)"; jr wd4; fi

# WD-5: Undo
if MF_NAME=wd5-open mf flows/pb1/wd_open.yaml && MF_NAME=wd5-a mf flows/pb1/wd_amount.yaml -e AMOUNT=7 \
   && MF_NAME=wd5-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd5-n mf flows/pb1/wd_note.yaml -e "NOTE=Undo me" -e "EXPECT=.*Undo me.*" && MF_NAME=wd5-undo mf flows/pb1/wd_undo.yaml; then
  jr wd5; R=$(same wd4 wd5)
  case "$R" in SAME*) row WD-5 PASS "Undo on the snack: the want is gone, the wants and entries record for record as before ($R); the sheet didn't come back (shot wd-undone)";; *) row WD-5 FAIL "after Undo: $R";; esac
else row WD-5 FAIL "flows wd_open/wd_amount/wd_cat/wd_note/wd_undo (the step is in their logs)"; jr wd5; fi

# WD-6: the name's length, by characters
LONG="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx🐷yyyyyyy"   # 37 x, the pig, 7 y: 45 characters (46 UTF-16 units)
CUT="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx🐷y…"         # 39 characters, then the ellipsis
if MF_NAME=wd6-open mf flows/pb1/wd_open.yaml && MF_NAME=wd6-a mf flows/pb1/wd_amount.yaml -e AMOUNT=3 \
   && MF_NAME=wd6-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd6-n mf flows/pb1/wd_note.yaml -e "NOTE=$LONG" -e "EXPECT=.*xxx.*yyy.*" && MF_NAME=wd6-tap mf flows/pb1/wd_tap.yaml -e TAG=long; then
  jr wd6; R=$(newwant wd4 wd6 "$CUT" 300 USD)
  case "$R" in OK*) row WD-6 PASS "a 45-character note (an emoji at 38): the name is 39 characters and '…', the emoji whole: $R";; *) row WD-6 FAIL "want the name '$CUT': $R";; esac
else row WD-6 FAIL "flows wd_open/wd_amount/wd_cat/wd_note/wd_tap (the step is in their logs)"; fi

# WD-8: the snack's own close by touch, timed, with the "Added" snack (Add's Undo, the
# same showActionSnack) as the control in the same run. The phone's side, read verbatim:
# a screen reader (touch exploration, a service) keeps both by design, and so does a longer
# "Time to take action" (accessibility_interactive_ui_timeout_ms: the longer of 8 s and that).
a11y(){ echo "accessibility_interactive_ui_timeout_ms=$(A shell settings get secure accessibility_interactive_ui_timeout_ms | tr -d '\r') touch_exploration_enabled=$(A shell settings get secure touch_exploration_enabled | tr -d '\r') enabled_accessibility_services=$(A shell settings get secure enabled_accessibility_services | tr -d '\r') (accessibility_enabled=$(A shell settings get secure accessibility_enabled | tr -d '\r'))"; }
AX=$(a11y); echo "$(stamp) WD-8 phone before: $AX"
TO=$(echo "$AX" | sed -n 's/^accessibility_interactive_ui_timeout_ms=\([0-9]*\) .*/\1/p'); WANT=8
[ -n "$TO" ] && [ "$TO" -gt 8000 ] 2>/dev/null && WANT=$(( (TO + 999) / 1000 ))
# time_snack <tag> <ERE in the dump>: "<s|UP|UNSEEN> dumps=N failed=F". Only a real dump
# (non-empty, a <hierarchy>) counts; a failed one is skipped and counted. The snack must be
# seen first (UNSEEN: the first real dump had no match, so nothing was timed); then <s> is
# the seconds from now to the first real dump without it, UP if it's still there at 30 s.
# Kept: $OUT/<tag>-seen.xml (a dump with it), $OUT/<tag>.xml (the last dump).
time_snack(){
  local t0 n=0 f=0 seen="" x="$OUT/$1.xml"; t0=$(date +%s)
  while [ $(( $(date +%s) - t0 )) -lt 30 ]; do n=$((n + 1)); rm -f "$x"
    A shell uiautomator dump /sdcard/wd8.xml >/dev/null 2>&1; A pull /sdcard/wd8.xml "$x" >/dev/null 2>&1; A shell rm -f /sdcard/wd8.xml
    if ! { [ -s "$x" ] && grep -q '<hierarchy' "$x"; }; then f=$((f + 1)); sleep 1; continue; fi
    if grep -qE "$2" "$x"; then seen=1; cp "$x" "$OUT/$1-seen.xml"; continue; fi
    [ -n "$seen" ] || { echo "UNSEEN dumps=$n failed=$f"; return; }
    echo "$(( $(date +%s) - t0 )) dumps=$n failed=$f"; return
  done; echo "$([ -n "$seen" ] && echo UP || echo UNSEEN) dumps=$n failed=$f"; }
WS=""; AS=""; WOK=""; AOK=""
# the wait snack: wd_tap ends once it's seen (the tap, a touch, a second or two before)
if MF_NAME=wd8-open mf flows/pb1/wd_open.yaml && MF_NAME=wd8-a mf flows/pb1/wd_amount.yaml -e AMOUNT=8 \
   && MF_NAME=wd8-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd8-n mf flows/pb1/wd_note.yaml -e NOTE=Timed -e "EXPECT=.*Timed.*" && MF_NAME=wd8-tap mf flows/pb1/wd_tap.yaml -e TAG=timed; then
  WOK=1; WS=$(time_snack wd8-wait "On your wait list")
fi
# the control: a plain Add (the "Added" snack with Undo); wd_submit ends once the sheet is gone
if MF_NAME=wd8-ctl-open mf flows/pb1/wd_open.yaml && MF_NAME=wd8-ctl-a mf flows/pb1/wd_amount.yaml -e AMOUNT=6 \
   && MF_NAME=wd8-ctl-c mf flows/pb1/wd_cat.yaml -e CAT=food && MF_NAME=wd8-ctl-add mf flows/pb1/wd_submit.yaml; then
  # the snack's text or label is "Added" or starts "Added." / "Added" and a new line,
  # never "Added again…" (Home's line); a dump with it is kept as wd8-added-seen.xml
  AOK=1; AS=$(time_snack wd8-added '="Added([".]|&#)')
fi
AX2=$(a11y); echo "$(stamp) WD-8 wait snack: ${WS:-not timed}; Added snack: ${AS:-not timed}; phone after: $AX2"
W=${WS%% *}; AD=${AS%% *}
up(){ [ "$1" = UP ] || { [ "$1" -eq "$1" ] 2>/dev/null && [ "$1" -gt $((WANT + 5)) ]; }; }
A11Y_ON=""; case "$AX" in *"touch_exploration_enabled=1"*) A11Y_ON=1;; esac
case "$AX" in *"enabled_accessibility_services=null "*|*"enabled_accessibility_services= "*) ;; *) A11Y_ON=1;; esac
[ "$WANT" -gt 8 ] && A11Y_ON=1
EV="wait snack: ${WS:-not timed}; Added snack: ${AS:-not timed} (seconds to gone, UP = still up at 30 s; want about ${WANT} s by touch; each from the flow's end, the tap a second or two before); phone: $AX"
if [ -z "$WOK" ] || [ -z "$AOK" ]; then row WD-8 FAIL "flows wd8-* or wd8-ctl-* (the step is in their logs); $EV"
elif [ "$W" = UNSEEN ] || [ "$AD" = UNSEEN ]; then row WD-8 FAIL "harness: a snack not seen in the first real dump, so not timed (dumps kept as wd8-wait.xml / wd8-added.xml); $EV"
elif ! up "$W" && ! up "$AD"; then row WD-8 PASS "both close by themselves by touch: $EV"
elif up "$W" && ! up "$AD"; then row WD-8 FAIL "only the wait snack stays (the Added control closes): a finding on this head; $EV"
elif ! up "$W" && up "$AD"; then row WD-8 FAIL "only the Added control stays (the wait snack closes): not this PR's, the control to look at; $EV"
elif [ -n "$A11Y_ON" ]; then row WD-8 FAIL "both stay, and the phone's accessibility side explains it (harness, not the app); $EV"
else row WD-8 FAIL "both stay with the phone's accessibility settings off: app-wide, not this PR's (the 8 s close by touch); $EV"; fi

# WD-7: hidden
H=""; E=""
if MF_NAME=wd7s-open mf flows/pb1/wd_open.yaml && MF_NAME=wd7s-seg mf flows/pb1/wd_saved.yaml && MF_NAME=wd7s-a mf flows/pb1/wd_amount.yaml -e AMOUNT=5 \
   && MF_NAME=wd7s mf flows/pb1/wd_hidden.yaml -e TAG=saved -e ANCHOR=add-submit; then H="$H Saved;"; else E="$E Saved (flows wd7s-*);"; fi
if MF_NAME=wd7r-open mf flows/pb1/wd_open.yaml && MF_NAME=wd7r-a mf flows/pb1/wd_amount.yaml -e AMOUNT=12 && MF_NAME=wd7r-c mf flows/pb1/wd_cat.yaml -e CAT=food \
   && MF_NAME=wd7r-rep mf flows/pb1/wd_repeat_on.yaml && MF_NAME=wd7r mf flows/pb1/wd_hidden.yaml -e TAG=repeat -e ANCHOR=add-submit; then H="$H Repeat on;"; else E="$E Repeat on (flows wd7r-*);"; fi
if MF_NAME=wd7e-open mf flows/pb1/wd_open.yaml && MF_NAME=wd7e-a mf flows/pb1/wd_amount.yaml -e AMOUNT=9 \
   && MF_NAME=wd7e-c mf flows/pb1/wd_cat.yaml -e CAT=food && MF_NAME=wd7e-n mf flows/pb1/wd_note.yaml -e NOTE=Lunch -e "EXPECT=.*Lunch.*" \
   && MF_NAME=wd7e-add mf flows/pb1/wd_submit.yaml && MF_NAME=wd7e-edit mf flows/pb1/wd_edit.yaml -e NAME=Lunch \
   && MF_NAME=wd7e mf flows/pb1/wd_hidden.yaml -e TAG=edit -e ANCHOR=edit-save; then H="$H the edit sheet;"; else E="$E the edit sheet (flows wd7e-*);"; fi
# the next day, Home asks about one of the wants; Yes, add it
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
# The app's day, not UTC's: the wants' added_on (the latest, from the last journal read) is
# the day they were made in the phone's zone; noon the day after, set in local time (no -u).
ADDED=$(python3 - "$OUT"/journal-wd*.json <<'PY'
import json, sys
d = []
for p in sys.argv[1:]:
    try: d += [w.get("added_on") for w in json.load(open(p, encoding="utf-8")).get("wants", {}).values() if w.get("added_on")]
    except Exception: pass
print(max(d) if d else "")
PY
)
[ -n "$ADDED" ] || ADDED=$(A shell date +%Y-%m-%d | tr -d '\r')   # no want read: the phone's local date
NEXT=$(date -u -d "$ADDED +1 day" +%m%d%Y 2>/dev/null)
echo "$(stamp) before: device local $(A shell date '+%Y-%m-%d %H:%M %Z' | tr -d '\r'); the wants' added_on $ADDED"
if ! [[ "$NEXT" =~ ^[0-9]{8}$ ]]; then
  echo "$(stamp) no next day computed (added_on '$ADDED', NEXT '$NEXT'): the clock is left alone"
  E="$E Yes, add it (no next day computed from added_on '$ADDED');"
else
A shell settings put global auto_time 0; A shell settings put global auto_time_zone 0
A shell date "${NEXT:0:4}1200${NEXT:4:4}.00" >/dev/null; A shell am force-stop "$P"; sleep 20
echo "$(stamp) device now: local $(A shell date '+%Y-%m-%d %H:%M %Z' | tr -d '\r') (UTC $(A shell date -u '+%Y-%m-%d %H:%M' | tr -d '\r')); due_on wanted: ${NEXT:4:4}-${NEXT:0:2}-${NEXT:2:2}"
WANTS="(Food & drinks|Concert tickets|Paris|xxx|Timed)"
if MF_NAME=wd7y-relaunch mf flows/pb1/137a_relaunch.yaml && MF_NAME=wd7y-card mf flows/pb1/165h_home_card.yaml -e "NAME=$WANTS" \
   && MF_NAME=wd7y-yes mf flows/pb1/wd_yes.yaml -e "AMOUNT=" && MF_NAME=wd7y mf flows/pb1/wd_hidden.yaml -e TAG=yes -e ANCHOR=add-submit; then H="$H Yes, add it (the next day);"; else E="$E Yes, add it (flows wd7y-*);"; fi
fi
if [ -z "$E" ]; then row WD-7 PASS "hidden, looked for down the whole form each time:$H (shots wd-hidden-saved, -repeat, -edit, -yes; the Yes case proves the sheet opened from the card, not its amount); WD-1's sheet is the positive control (the same search finds it on a new spend)"
else row WD-7 FAIL "not shown as hidden:$E hidden:${H:- none}"; fi
