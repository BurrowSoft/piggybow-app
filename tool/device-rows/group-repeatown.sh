#!/usr/bin/env bash
# #269 (a repeat can use a category of your own). kind=plus-owned,
# switch_kind=plus-rows (the same head without Plus owned, installed in place
# to end Plus), upgrade_from = a master sha before #269 (the control, built
# in the same job as plus-owned), zone UTC, the device clock moved by root
# (as group-e).
#   RO-0  master's APK: two own categories (Coffee runs, Book club); a spend
#         in Coffee runs has the Repeat row off with the built-in-only line.
#         Anything else: STOP.
#   RO-1  the head: a $9 Coffee runs spend repeats every month; the list and
#         the page name Coffee runs; the page's picker has Coffee runs picked
#         and offers Book club (Plus on); the journal: 1 entry, 1 repeat in it
#   RO-2  a month on, a cold start adds it: "Added from your repeats";
#         Timeline's row in Coffee runs, marked; the journal: 2 entries
#   RO-4  back up and restore on the same build: the repeat back with its
#         category (list, page, picker); the journal's repeats and
#         categories the same as before the backup, 2 entries
#   RO-3  plus-rows over it (Plus off), a month on: the repeat still adds in
#         Coffee runs (3 entries); its page keeps Coffee runs and doesn't
#         offer Book club (RO-1/RO-4 saw it at the same scroll)
. "$(dirname "$0")/lib.sh"
guard_emulator

setclock(){ # setclock <YYYY-MM-DD> <HH:MM:SS>, UTC (the zone is UTC)
  local d=$1 t=$2
  A shell date "${d:5:2}${d:8:2}${t:0:2}${t:3:2}${d:0:4}.${t:6:2}" >/dev/null
  echo "$(stamp) device clock: $(A shell date -u | tr -d '\r')"
}
cleanup(){ RC=$?
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # RO-0..RO-4
}
trap cleanup EXIT

# ro_count <tag>: from journal_all <tag>, "entries=<n> repeats=<n>": the $9
# spends (amount_minor 900) whose category is Coffee runs' id, and the
# repeats in that category; "cid=none" when no category is named Coffee runs
ro_count(){
  journal_all "$1" >/dev/null || { echo "journal not read"; return; }
  python3 - "$OUT/journal-$1.json" <<'PY'
import json, sys
j = json.load(open(sys.argv[1], encoding="utf-8"))
cid = [k for k, v in j.get("categories", {}).items() if isinstance(v, dict) and v.get("name") == "Coffee runs"]
cid += [v.get("id") for v in j.get("categories", {}).values() if isinstance(v, dict) and v.get("name") == "Coffee runs" and v.get("id")]
cid = set(cid)
if not cid:
    print("cid=none"); sys.exit(0)
e = [v for v in j.get("entries", {}).values() if isinstance(v, dict) and v.get("category") in cid and v.get("amount_minor") == 900]
r = [v for v in j.get("repeats", {}).values() if isinstance(v, dict) and v.get("category") in cid]
print("entries=%d repeats=%d" % (len(e), len(r)))
PY
}

if [ -z "${UPGRADE_APK:-}" ] || [ -z "${SWITCH_APK:-}" ]; then
  echo "$(stamp) upgrade_from or switch_kind missing: no control or no Plus-off build. STOP"
  row RO-0 FAIL "no upgrade_from/switch_kind: the control can't run, so no row does"; exit 1
fi

# Root, to move the device clock (google_apis images allow it)
A root >/dev/null 2>&1; sleep 3; A wait-for-device
if [ "$(A shell id -u | tr -d '\r')" != 0 ]; then
  row RO-0 FAIL "no root on this image: the device clock can't be moved"; exit 1
fi
A shell settings put global auto_time 0
# The 10th, noon UTC, of next month: clear of month ends and midnight; the
# clock only moves forward from here.
M0=$(date -u -d "$(date -u +%Y-%m-01) + 1 month" +%Y-%m-10)
setclock "$M0" 12:00:00

install_verify || exit $?   # master's plus-owned APK (UPGRADE_APK)

if MF_NAME=ro0 mf flows/pb1/ro0_control.yaml; then
  row RO-0 PASS "master's APK: two own categories made; a \$9 spend in Coffee runs: Repeat row off (enabled=false) with 'Repeats use the built-in categories for now.', a tap opened no choices (shot ro0-repeat-off): the control sees the old behaviour"
else row RO-0 FAIL "control: master didn't show the old behaviour (flow ro0). STOP, no other row"; exit 1; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

if MF_NAME=ro1 mf flows/pb1/ro1_repeat_own.yaml; then
  C=$(ro_count ro1)
  if [ "$C" = "entries=1 repeats=1" ]; then
    row RO-1 PASS "flow ro1: \$9 Coffee runs spend, Repeat → every month; list row and page name Coffee runs; picker: Coffee runs picked, Book club offered (Plus on); journal: $C"
  else row RO-1 FAIL "flow ro1 passed but the journal says: $C (want entries=1 repeats=1)"; fi
else row RO-1 FAIL "flow ro1: see the failing step and its screenshot"; fi

A shell am force-stop "$APP_ID"
M1=$(date -u -d "$M0 + 1 month" +%Y-%m-%d)
setclock "$M1" 12:00:00
if MF_NAME=ro2 mf flows/pb1/ro2_catch_up.yaml; then
  C=$(ro_count ro2)
  if [ "$C" = "entries=2 repeats=1" ]; then
    row RO-2 PASS "flow ro2: a month on, 'Added from your repeats'; Timeline shows a Coffee runs row marked repeating (RO-1's own may match it too); the journal proves the added one: $C"
  else row RO-2 FAIL "flow ro2 passed but the journal says: $C (want entries=2 repeats=1)"; fi
else row RO-2 FAIL "flow ro2"; fi

WORK=/tmp/group-repeatown; mkdir -p "$WORK"; DL=/sdcard/Download
journal_all ro4pre >/dev/null
if MF_NAME=ro4a mf flows/pb1/ro4a_backup.yaml; then
  NAME=$(A shell run-as "$APP_ID" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1 || true)
  if [ -n "$NAME" ]; then
    A exec-out run-as "$APP_ID" cat "cache/export/$NAME" > "$WORK/$NAME"
    A push "$WORK/$NAME" "$DL/$NAME" >/dev/null
    A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$NAME" >/dev/null
    if MF_NAME=ro4b mf flows/pb1/ro4b_restore.yaml; then
      C=$(ro_count ro4post)
      D=$(journal_diff ro4pre ro4post | grep -E '^(repeats|categories)/|not read|empty' || true)
      if [ "$C" = "entries=2 repeats=1" ] && [ -z "$D" ]; then
        row RO-4 PASS "flows ro4a + ro4b: a backup ($(wc -c < "$WORK/$NAME") bytes) restored on the same build: the repeat back in Coffee runs (list, page, picker; Book club offered); repeats and categories the same record by record; journal: $C"
      else row RO-4 FAIL "flow ro4b passed but the journal says: $C; diff: ${D:-none}"; fi
    else row RO-4 FAIL "flow ro4b (restore)"; fi
  else row RO-4 FAIL "no backup file in cache/export while the sheet was open"; fi
else row RO-4 FAIL "flow ro4a"; fi

A shell am force-stop "$APP_ID"
if replace_with "$SWITCH_APK" "the plus-rows build (Plus off)"; then
  M2=$(date -u -d "$M0 + 2 months" +%Y-%m-%d)
  setclock "$M2" 12:00:00
  if MF_NAME=ro3 mf flows/pb1/ro3_plus_off.yaml; then
    C=$(ro_count ro3)
    if [ "$C" = "entries=3 repeats=1" ]; then
      row RO-3 PASS "flow ro3: Plus off (plus-rows in place, Me not 'On'); a month on the repeat added in Coffee runs; its page keeps Coffee runs picked, Book club not offered (absent at RO-1's scroll and after a full scroll); journal: $C"
    else row RO-3 FAIL "flow ro3 passed but the journal says: $C (want entries=3 repeats=1)"; fi
  else row RO-3 FAIL "flow ro3"; fi
else row RO-3 FAIL "the plus-rows build not installed in place (the same uid)"; fi
