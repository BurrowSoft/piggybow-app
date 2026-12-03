#!/usr/bin/env bash
# #170 (gentle challenges: the rules and their place in the journal; the
# backup's schema 6), kind=debug, zone UTC, with upgrade_from = master (schema
# 5, with the wait list's screens). #170 has no screen for challenges: a
# challenge is put on by writing the journal's own records for it (the app
# stopped; debuggable builds only, run-as), and the journal file is read back
# to compare its records. Generated pictures only (fixtures/receipt-test.jpg).
#   CB-1  a schema-5 backup made on master's build (an entry with its photo,
#         a want on the wait list) restores on #170's build after a fresh
#         install: nothing lost (the entries and wants the same records,
#         Timeline shows the note, the Wait list the want, the photo the same
#         name and sha256), and no challenge on, none done
#   CB-2  #170's own round trip with a challenge on (wait_wants, started
#         today) and one done (note_seven_days): Back up, Delete everything,
#         Restore: both back as they were, the entries and wants the same
#         records, the photo the same
#   CB-3  CB-2's file (schema 6) on master's build, Me → Restore over a
#         journal with a note: "This backup was made by a newer Piggybow.
#         Update the app, then try again.", no Replace asked, no crash (the
#         same process), the journal as it was (the same records)
# Without upgrade_from, CB-1 and CB-3 are INFO (no master build in this job).
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-170; mkdir -p "$WORK"
DL=/sdcard/Download; PICS=/sdcard/Pictures
cleanup(){
  A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

push_pic(){ A push "$HERE/fixtures/$1" "$PICS/$2" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/$2" >/dev/null 2>&1; sleep 2; }
photos(){ A shell run-as "$P" ls -A files/receipt_photos 2>/dev/null | tr -d '\r' | grep -E '\.jpg$'; }
photo_sha(){ A exec-out run-as "$P" cat "files/receipt_photos/$1" | sha256sum | cut -c1-64; }
backup_copy(){ # backup_copy <tag>: the file in cache/export → $WORK and Downloads; echoes its size
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1-$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$1-$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$1-$name" | tr -d ' '
}
snapshot(){ local f; f=$(photos | head -1); [ -n "$f" ] && echo "$f $(photo_sha "$f")" || echo "none none"; }

# The journal (sembast, one JSON record per line, the last one per key wins):
# per store, the live records' count and a hash of them, and the two
# challenge settings as stored. The records themselves (test data only) go to
# the evidence for a diff.
jsum(){ # jsum <tag>
  A exec-out run-as "$P" cat files/journal.db > "$WORK/$1.db"
  [ -s "$WORK/$1.db" ] || { echo "no journal file"; return 1; }
  python3 - "$WORK/$1.db" "$OUT/journal-$1.json" <<'PY'
import json, sys, hashlib
live = {}
with open(sys.argv[1], encoding="utf-8") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            r = json.loads(line)
        except Exception:
            continue
        if not isinstance(r, dict) or "key" not in r:
            continue
        k = (r.get("store", "_main"), json.dumps(r["key"]))
        if r.get("deleted"):
            live.pop(k, None)
        else:
            live[k] = r.get("value")
keep = {}
for s in ("entries", "wants", "goals", "repeats", "categories"):
    recs = sorted((k[1], json.dumps(v, sort_keys=True)) for k, v in live.items() if k[0] == s)
    keep[s] = recs
    print("%s %d %s" % (s, len(recs), hashlib.sha256(repr(recs).encode()).hexdigest()[:16]))
for key in ("challenge", "challenges_done"):
    v = live.get(("settings", json.dumps(key)))
    print("%s %s" % (key, "none" if v is None else json.dumps(v, sort_keys=True, separators=(",", ":"))))
json.dump(keep, open(sys.argv[2], "w", encoding="utf-8"), indent=1, sort_keys=True)
PY
}
records(){ printf '%s\n' "$1" | grep -E '^(entries|wants|goals|repeats|categories) '; }   # the record lines of a jsum
setting(){ printf '%s\n' "$1" | grep -E "^$2 " | cut -d' ' -f2-; }                        # setting <jsum> <key>

# A challenge on (wait_wants, started $1) and one done (note_seven_days), as
# the journal's own settings records, appended with the app stopped.
put_challenge(){
  local last B
  A shell am force-stop "$P"; sleep 1
  echo "$(stamp) the journal's settings records look like: $(A exec-out run-as "$P" cat files/journal.db | grep -m1 -oE '\{"key":"[a-z_]+","store":"settings"' )…"
  printf '%s\n' "{\"key\":\"challenge\",\"store\":\"settings\",\"value\":{\"id\":\"wait_wants\",\"started_on\":\"$1\"}}" \
    "{\"key\":\"challenges_done\",\"store\":\"settings\",\"value\":[{\"id\":\"note_seven_days\",\"done_on\":\"2026-11-30\"}]}" > "$WORK/challenge.jsonl"
  last=$(A exec-out run-as "$P" tail -c 1 files/journal.db | od -An -tx1 | tr -d ' \n')
  [ "$last" = 0a ] || { printf '\n' | cat - "$WORK/challenge.jsonl" > "$WORK/challenge.nl"; mv "$WORK/challenge.nl" "$WORK/challenge.jsonl"; }
  B=$(base64 -w0 < "$WORK/challenge.jsonl")
  A shell "run-as $P sh -c 'echo $B | base64 -d >> files/journal.db'"
  echo "$(stamp) appended: $(tr '\n' ' ' < "$WORK/challenge.jsonl")"
}

push_pic receipt-test.jpg pb-receipt-test.jpg

# CB-1: master's build first (install_verify put UPGRADE_APK on)
if [ -n "${UPGRADE_APK:-}" ]; then
  # the full journal (UX's rule after F-BK-1): a goal, a repeat, an entry
  # with its photo, a want, the pig's name, the round-up switch (flow fj_full)
  if MF_NAME=150s-cb1 mf flows/pb1/150s_home.yaml && MF_NAME=fj-cb1 mf flows/pb1/fj_full.yaml -e NOTE=Older5 -e WANT=Kettle; then
    J0=$(jsum cb1-master); OLD=$(snapshot); S0=$(journal_all cb1-master); PF0=$(prefs_travel)
    echo "$(stamp) CB-1 on master's build:"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }; the photo $OLD"
    if MF_NAME=142b-cb1 mf flows/pb1/142b_backup_here.yaml -e TAG=cb1; then
      SZ=$(backup_copy cb1); A shell input keyevent KEYCODE_BACK; sleep 2
      echo "$(stamp) CB-1 master's backup: $SZ bytes"
      A uninstall "$P" >/dev/null 2>&1
      echo "$(stamp) CB-1 #170's build, a fresh install: $(A install "$APK" | tail -1)"
      if [ "${SZ:-0}" -gt 0 ] && MF_NAME=186r-cb1 mf flows/pb1/186r_restore.yaml && MF_NAME=cb1-note mf flows/pb1/163n_note.yaml -e NOTE=Older5 \
         && MF_NAME=170w-cb1 mf flows/pb1/170w_want.yaml -e NAME=Kettle -e TAG=cb1; then
        J1=$(jsum cb1-170); NEW=$(snapshot); S1=$(journal_all cb1-170); PF1=$(prefs_travel)
        echo "$(stamp) CB-1 on #170's build after the restore:"; printf '%s\n' "$S1" | sed 's/^/  /'; echo "  prefs: ${PF1//$'\n'/, }; the photo $NEW"
        D=$(journal_diff cb1-master cb1-170)
        W=""
        [ -z "$D" ] || W="$W the journal differs record by record: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-600) (journal-cb1-master.json, journal-cb1-170.json);"
        printf '%s' "$PF0" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi: '${PF0//$'\n'/, }');"
        [ "$PF1" = "$PF0" ] || W="$W the prefs before '${PF0//$'\n'/, }', after '${PF1//$'\n'/, }';"
        [ "$(setting "$J1" challenge)" = none ] || W="$W a challenge on: $(setting "$J1" challenge);"
        [ "$(setting "$J1" challenges_done)" = none ] || W="$W challenges done: $(setting "$J1" challenges_done);"
        { [ "${OLD%% *}" != none ] && [ "$NEW" = "$OLD" ]; } || W="$W the photo before '$OLD', after '$NEW';"
        if [ -z "$W" ]; then row CB-1 PASS "a schema-5 backup from master's build ($SZ bytes) restored on #170's build after a fresh install: the whole journal the same record by record ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs the same (${PF1//$'\n'/, }), 'Older5' on Timeline, 'Kettle' on the Wait list, the photo the same name and sha256 (${OLD#* }); no challenge on, none done"
        else row CB-1 FAIL "$W"; fi
      else row CB-1 FAIL "the restore on #170's build, 'Older5' on Timeline or 'Kettle' on the Wait list (flows 186r / 163n / 170w; the step is in its log)"; fi
    else row CB-1 FAIL "flow 142b on master's build (Back up)"; fi
  else row CB-1 FAIL "the start, the entry with a photo or the want on master's build (flows 150s / 142e / 165a)"; fi
else
  row CB-1 INFO "no upgrade_from in this run: no master build to back up from"
  A uninstall "$P" >/dev/null 2>&1; A install "$APK" >/dev/null 2>&1
  MF_NAME=150s-cb2 mf flows/pb1/150s_home.yaml && MF_NAME=fj-cb2 mf flows/pb1/fj_full.yaml -e NOTE=Older5 -e WANT=Kettle
fi

# CB-2: on #170's build, the journal from CB-1 (or its own), a challenge on
TODAY=$(A shell date +%F | tr -d '\r')
put_challenge "$TODAY"
if MF_NAME=137a-cb2 mf flows/pb1/137a_relaunch.yaml; then
  J0=$(jsum cb2-before); BEFORE=$(snapshot); S0=$(journal_all cb2-before); PF0=$(prefs_travel)
  echo "$(stamp) CB-2 before the backup:"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }; the photo $BEFORE"
  if MF_NAME=142b-cb2 mf flows/pb1/142b_backup_here.yaml -e TAG=cb2; then
    SZ2=$(backup_copy cb2); A shell input keyevent KEYCODE_BACK; sleep 2
    if [ "${SZ2:-0}" -gt 0 ] && MF_NAME=142c-cb2 mf flows/pb1/142c_restore.yaml -e NOTE=Older5 -e TAG=cb2; then
      J1=$(jsum cb2-after); AFTER=$(snapshot); S1=$(journal_all cb2-after); PF1=$(prefs_travel)
      echo "$(stamp) CB-2 after Delete everything and Restore:"; printf '%s\n' "$S1" | sed 's/^/  /'; echo "  prefs: ${PF1//$'\n'/, }; the photo $AFTER"
      D=$(journal_diff cb2-before cb2-after)
      W=""
      [ -z "$D" ] || W="$W the journal differs record by record: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-600) (journal-cb2-before.json, journal-cb2-after.json);"
      printf '%s' "$PF0" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi: '${PF0//$'\n'/, }');"
      [ "$PF1" = "$PF0" ] || W="$W the prefs before '${PF0//$'\n'/, }', after '${PF1//$'\n'/, }';"
      [ "$(setting "$J0" challenge)" = "{\"id\":\"wait_wants\",\"started_on\":\"$TODAY\"}" ] || W="$W the challenge before the backup: $(setting "$J0" challenge);"
      [ "$(setting "$J1" challenge)" = "$(setting "$J0" challenge)" ] || W="$W the challenge after: $(setting "$J1" challenge);"
      [ "$(setting "$J1" challenges_done)" = "$(setting "$J0" challenges_done)" ] && [ "$(setting "$J1" challenges_done)" != none ] || W="$W challenges done before $(setting "$J0" challenges_done), after $(setting "$J1" challenges_done);"
      [ "$(records "$J1")" = "$(records "$J0")" ] || W="$W the records differ (journal-cb2-before.json, journal-cb2-after.json);"
      { [ "${BEFORE%% *}" != none ] && [ "$AFTER" = "$BEFORE" ]; } || W="$W the photo before '$BEFORE', after '$AFTER';"
      if [ -z "$W" ]; then row CB-2 PASS "#170's round trip ($SZ2 bytes) with a challenge on: Delete everything, Restore: the challenge on ($(setting "$J1" challenge)) and the one done ($(setting "$J1" challenges_done)) back as they were, the whole journal the same record by record ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs the same, 'Older5' on Timeline, the photo the same name and sha256"
      else row CB-2 FAIL "$W"; fi
    else row CB-2 FAIL "the restore (flow 142c), or the file not made"; fi
  else row CB-2 FAIL "flow 142b (Back up) with a challenge on"; fi
else row CB-2 FAIL "the app's start after the challenge's records were written (flow 137a)"; fi

# CB-3: CB-2's file (in Downloads) on master's build, over a journal with a note
if [ -n "${UPGRADE_APK:-}" ] && [ "${SZ2:-0}" -gt 0 ]; then
  A uninstall "$P" >/dev/null 2>&1
  echo "$(stamp) CB-3 master's build, a fresh install: $(A install "$UPGRADE_APK" | tail -1)"
  B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r'); A pull "$B" "$WORK/installed.apk" >/dev/null 2>&1
  IS=$(sha256sum < "$WORK/installed.apk" | cut -c1-64); rm -f "$WORK/installed.apk"
  if [ "$IS" = "$(sha256sum < "$UPGRADE_APK" | cut -c1-64)" ] && MF_NAME=150s-cb3 mf flows/pb1/150s_home.yaml && MF_NAME=142e-cb3 mf flows/pb1/142e_entry_photo.yaml -e NOTE=Keep3; then
    J0=$(jsum cb3-before); PID0=$(A shell pidof "$P" | tr -d '\r')
    if MF_NAME=170t-cb3 mf flows/pb1/170t_too_new.yaml -e NOTE=Keep3; then
      PID1=$(A shell pidof "$P" | tr -d '\r'); J1=$(jsum cb3-after)
      ASKED=$(find "$OUT/maestro/170t-cb3" -name '170-replace-asked.png' | head -1)
      echo "$(stamp) CB-3 pid $PID0 → $PID1; before:"; printf '%s\n' "$J0" | sed 's/^/  /'; echo "  after:"; printf '%s\n' "$J1" | sed 's/^/  /'
      W=""
      [ -n "$PID0" ] && [ "$PID1" = "$PID0" ] || W="$W the process $PID0 → $PID1;"
      printf '%s\n' "$J0" | grep -q '^entries 1 ' || W="$W the journal not read before ('$(printf '%s' "$J0" | tr '\n' ';')');"
      [ "$J1" = "$J0" ] || W="$W the journal changed (journal-cb3-before.json, journal-cb3-after.json);"
      [ -z "$ASKED" ] || W="$W Replace was asked before the file was refused (shot 170-replace-asked);"
      if [ -z "$W" ]; then row CB-3 PASS "#170's schema-6 file on master's build, Me → Restore: 'This backup was made by a newer Piggybow. Update the app, then try again.' (shot 170-too-new), no Replace asked, the same process ($PID1), the journal as it was ($(records "$J1" | awk '{ printf "%s %s, ", $1, $2 }')'Keep3' on Timeline)"
      else row CB-3 FAIL "$W"; fi
    else row CB-3 FAIL "flow 170t: the message, or 'Keep3' on Timeline after it (the step is in its log)"; fi
  else row CB-3 FAIL "master's build fresh (installed $IS), or the start and the note on it (flows 150s / 142e)"; fi
else
  row CB-3 INFO "no upgrade_from, or no file from CB-2: master's build can't be asked"
fi
