#!/usr/bin/env bash
# #178 (category plans: the setting, the month's rows and the backup's schema
# 7), on Train A's head (with #179's screens), kind=plus-owned, zone UTC,
# upgrade_from = master (schema 6). Every comparison reads the whole journal
# record by record (lib.sh journal_all / journal_diff; a journal not read is a
# difference) and the prefs a backup carries (the pig's name read first).
#   PL-0  the train's one update row: master's build with a full journal (fj_full:
#         an own category, entries with a photo, a goal, a repeat, a want, the
#         pig's name) and a challenge on, then the train's APK installed IN
#         PLACE (the same uid): the whole journal the same, no plans set
#   PL-1  master's schema-6 backup of that journal, restored on the train's
#         build after a fresh install: the whole journal the same, no plans
#   PL-2  the train's own round trip: plans set for Food 50, Transport 10,
#         Groceries 20 (flow 179p), Back up (schema 7), Delete everything,
#         Restore: the whole journal the same, settings' category_plans the
#         three plans (in minor units), Summary's Monthly plans card back
#   PL-3  PL-2's schema-7 file on master's build, Me → Restore over a journal
#         with a note: "This backup was made by a newer Piggybow.", no Replace
#         asked, the same process, the journal as it was
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-178; mkdir -p "$WORK"
DL=/sdcard/Download; PICS=/sdcard/Pictures
cleanup(){
  A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
[ -n "${UPGRADE_APK:-}" ] || { row PL-0 FAIL "no upgrade_from: this group needs master's build (run it with upgrade_from = master)"; exit 1; }
install_verify || exit $?

push_pic(){ A push "$HERE/fixtures/$1" "$PICS/$2" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/$2" >/dev/null 2>&1; sleep 2; }
backup_copy(){ # backup_copy <tag>: the file in cache/export → $WORK and Downloads; echoes its size
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1-$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$1-$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$1-$name" | tr -d ' '
}
put_challenge(){ # a challenge on (wait_wants, started $1), as the journal's own settings records, the app stopped
  local last B
  A shell am force-stop "$P"; sleep 1
  printf '%s\n' "{\"key\":\"challenge\",\"store\":\"settings\",\"value\":{\"id\":\"wait_wants\",\"started_on\":\"$1\"}}" > "$WORK/challenge.jsonl"
  last=$(A exec-out run-as "$P" tail -c 1 files/journal.db | od -An -tx1 | tr -d ' \n')
  [ "$last" = 0a ] || { printf '\n' | cat - "$WORK/challenge.jsonl" > "$WORK/challenge.nl"; mv "$WORK/challenge.nl" "$WORK/challenge.jsonl"; }
  B=$(base64 -w0 < "$WORK/challenge.jsonl")
  A shell "run-as $P sh -c 'echo $B | base64 -d >> files/journal.db'"
}
plans_of(){ # plans_of <tag>: settings' category_plans in journal-<tag>.json, compact ("none" when there is none)
  jq -c '.settings.category_plans // "none"' "$OUT/journal-$1.json" 2>/dev/null || echo unread
}
same(){ # same <before> <after> <PF0> <PF1>: "" when the whole journal and the prefs match and were read
  local D W=""
  D=$(journal_diff "$1" "$2")
  [ -z "$D" ] || W="$W the journal differs: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-500) (journal-$1.json, journal-$2.json);"
  printf '%s' "$3" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi);"
  [ "$4" = "$3" ] || W="$W the prefs before '${3//$'\n'/, }', after '${4//$'\n'/, }';"
  printf '%s' "$W"
}
stores(){ printf '%s\n' "$1" | awk '{ printf "%s %s, ", $1, $2 }'; }
TODAY=$(A shell date +%F | tr -d '\r')
push_pic receipt-test.jpg pb-receipt-test.jpg

# master's build (install_verify put UPGRADE_APK on): a full journal, a challenge on
if MF_NAME=150s-m mf flows/pb1/150s_home.yaml && MF_NAME=fj-m mf flows/pb1/fj_full.yaml -e NOTE=Older6 -e WANT=Kettle; then
  put_challenge "$TODAY"
  MF_NAME=137a-m mf flows/pb1/137a_relaunch.yaml
  S0=$(journal_all pl-master); PF0=$(prefs_travel)
  echo "$(stamp) master's build, the journal:"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }"
  SZ6=0
  if MF_NAME=142b-m mf flows/pb1/142b_backup_here.yaml -e TAG=m6; then SZ6=$(backup_copy m6); A shell input keyevent KEYCODE_BACK; sleep 2; fi
  echo "$(stamp) master's schema-6 backup: $SZ6 bytes"

  # PL-0: the train's APK in place over master's
  if upgrade_to_head && MF_NAME=137a-up mf flows/pb1/137a_relaunch.yaml && MF_NAME=up-note mf flows/pb1/163n_note.yaml -e NOTE=Older6; then
    S1=$(journal_all pl-upgraded); PF1=$(prefs_travel); W=$(same pl-master pl-upgraded "$PF0" "$PF1")
    PLN=$(plans_of pl-upgraded); [ "$PLN" = '"none"' ] || W="$W category_plans after the update: $PLN;"
    if [ -z "$W" ]; then row PL-0 PASS "master's build (schema 6) with a full journal and a challenge on, the train's APK installed in place (the same uid): the whole journal the same record by record ($(stores "$S1")), the prefs the same (${PF1//$'\n'/, }), 'Older6' on Timeline, no plans set"
    else row PL-0 FAIL "$W"; fi
  else row PL-0 FAIL "the update in place (uid kept?), the start after it, or 'Older6' on Timeline (flows 137a / 163n)"; fi

  # PL-1: master's schema-6 file, a fresh install of the train's build
  if [ "${SZ6:-0}" -gt 0 ]; then
    A uninstall "$P" >/dev/null 2>&1
    echo "$(stamp) PL-1 the train's build, a fresh install: $(A install "$APK" | tail -1)"
    if MF_NAME=186r-pl1 mf flows/pb1/186r_restore.yaml && MF_NAME=pl1-note mf flows/pb1/163n_note.yaml -e NOTE=Older6; then
      S2=$(journal_all pl-restored6); PF2=$(prefs_travel); W=$(same pl-master pl-restored6 "$PF0" "$PF2")
      PLN=$(plans_of pl-restored6); [ "$PLN" = '"none"' ] || W="$W category_plans after the restore: $PLN;"
      if [ -z "$W" ]; then row PL-1 PASS "master's schema-6 backup ($SZ6 bytes) restored on the train's build after a fresh install: the whole journal the same record by record ($(stores "$S2")), the prefs the same, 'Older6' on Timeline, no plans"
      else row PL-1 FAIL "$W"; fi
    else row PL-1 FAIL "the restore on the train's build, or 'Older6' on Timeline (flows 186r / 163n)"; fi
  else row PL-1 FAIL "no schema-6 file from master's build (flow 142b)"; fi
else
  row PL-0 FAIL "the start or the full journal on master's build (flows 150s / fj_full)"
  row PL-1 FAIL "not run: no journal on master's build"
fi

# PL-2: the train's own round trip with three plans
N=0
for p in "food 50" "transport 10" "groceries 20"; do
  set -- $p
  MF_NAME="179p-$1" mf flows/pb1/179p_plan.yaml -e CAT="$1" -e AMOUNT="$2" && N=$((N + 1))
done
S3=$(journal_all pl-plans); PF3=$(prefs_travel); PL3=$(plans_of pl-plans)
echo "$(stamp) PL-2 before the backup: plans $PL3"; printf '%s\n' "$S3" | sed 's/^/  /'
SZ7=0
if [ "$N" = 3 ] && MF_NAME=142b-pl2 mf flows/pb1/142b_backup_here.yaml -e TAG=pl2; then
  SZ7=$(backup_copy pl2); A shell input keyevent KEYCODE_BACK; sleep 2
  if [ "${SZ7:-0}" -gt 0 ] && MF_NAME=142c-pl2 mf flows/pb1/142c_restore.yaml -e NOTE=Older6 -e TAG=pl2; then
    # the journal read whatever the card does (run 47035376786 stopped at the card and never read it)
    S4=$(journal_all pl-plans-after); PF4=$(prefs_travel); W=$(same pl-plans pl-plans-after "$PF3" "$PF4"); PL4=$(plans_of pl-plans-after)
    echo "$(stamp) PL-2 after the restore: plans $PL4"; printf '%s\n' "$S4" | sed 's/^/  /'
    # the three plans, in minor units (cents for the journal's USD): read, not assumed
    printf '%s' "$PL3" | jq -e '(.food == 5000) and (.transport == 1000) and (.groceries == 2000)' >/dev/null 2>&1 || W="$W the plans before the backup read as '$PL3' (want food 5000, transport 1000, groceries 2000);"
    [ "$PL4" = "$PL3" ] || W="$W the plans after: '$PL4';"
    # Summary's card: the plans are monthly, so on Summary's Month (flow 179s taps it)
    MF_NAME=179s-pl2 mf flows/pb1/179s_summary.yaml || W="$W Summary's Monthly plans card not in view on Month (flow 179s);"
    if [ -z "$W" ]; then row PL-2 PASS "the train's round trip ($SZ7 bytes, schema 7) with three plans: Delete everything, Restore: the whole journal the same record by record ($(stores "$S4")), category_plans back as set ($PL4), the prefs the same, Summary's Monthly plans card back on Month (shot 179-summary-plans)"
    else row PL-2 FAIL "$W"; fi
  else row PL-2 FAIL "the restore (flow 142c), or the file not made"; fi
else row PL-2 FAIL "$N of 3 plans set (flow 179p), or Back up (flow 142b)"; fi

# PL-3: the schema-7 file on master's build
if [ "${SZ7:-0}" -gt 0 ]; then
  A uninstall "$P" >/dev/null 2>&1
  echo "$(stamp) PL-3 master's build, a fresh install: $(A install "$UPGRADE_APK" | tail -1)"
  B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r'); A pull "$B" "$WORK/installed.apk" >/dev/null 2>&1
  IS=$(sha256sum < "$WORK/installed.apk" | cut -c1-64); rm -f "$WORK/installed.apk"
  if [ "$IS" = "$(sha256sum < "$UPGRADE_APK" | cut -c1-64)" ] && MF_NAME=150s-pl3 mf flows/pb1/150s_home.yaml && MF_NAME=142e-pl3 mf flows/pb1/142e_entry_photo.yaml -e NOTE=Keep3; then
    S5=$(journal_all pl3-before); PID0=$(A shell pidof "$P" | tr -d '\r')
    if MF_NAME=170t-pl3 mf flows/pb1/170t_too_new.yaml -e NOTE=Keep3; then
      PID1=$(A shell pidof "$P" | tr -d '\r'); S6=$(journal_all pl3-after); D=$(journal_diff pl3-before pl3-after)
      ASKED=$(find "$OUT/maestro/170t-pl3" -name '170-replace-asked.png' | head -1)
      W=""
      printf '%s\n' "$S5" | grep -qE '^entries [1-9]' || W="$W the journal not read before ('$(printf '%s' "$S5" | tr '\n' ';')');"
      [ -n "$PID0" ] && [ "$PID1" = "$PID0" ] || W="$W the process $PID0 → $PID1;"
      [ -z "$D" ] || W="$W the journal changed: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-300);"
      [ -z "$ASKED" ] || W="$W Replace was asked before the file was refused (shot 170-replace-asked);"
      if [ -z "$W" ]; then row PL-3 PASS "the train's schema-7 file ($SZ7 bytes) on master's build, Me → Restore: 'This backup was made by a newer Piggybow. Update the app, then try again.' (shot 170-too-new), no Replace asked, the same process ($PID1), the journal as it was ($(stores "$S6")'Keep3' on Timeline)"
      else row PL-3 FAIL "$W"; fi
    else row PL-3 FAIL "flow 170t: the message, or 'Keep3' on Timeline after it (the step is in its log)"; fi
  else row PL-3 FAIL "master's build fresh (installed $IS), or the start and the note on it (flows 150s / 142e)"; fi
else row PL-3 FAIL "no schema-7 file from PL-2"; fi
