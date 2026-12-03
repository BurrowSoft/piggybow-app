#!/usr/bin/env bash
# A full backup round trip on one build (UX's rule after F-BK-1, 2 Dec),
# kind=debug, zone UTC: a journal with a record of every kind the UI makes
# (flow fj_full: a goal, a repeating spend, an entry with its photo, a want,
# the pig's name, the round-up switch), Back up, Delete everything, Restore;
# then the whole journal compared record by record (journal_all /
# journal_diff), the prefs a backup carries, and the photo's name and sha256.
#   BK-1  the round trip: nothing lost, nothing changed
# Run as kind plus-owned: an own category (a Plus feature) is only made with
# Plus on (fj_full skips it otherwise), and the categories store is then covered.
# On master before F-BK-1's fix, BK-1 fails naming the want (wants/<id>:
# missing after): the control for this row.
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-bk; mkdir -p "$WORK"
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
snapshot(){ local f; f=$(photos | head -1); [ -n "$f" ] && echo "$f $(photo_sha "$f")" || echo "none none"; }
backup_copy(){
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1-$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$1-$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$1-$name" | tr -d ' '
}

push_pic receipt-test.jpg pb-receipt-test.jpg
if MF_NAME=150s-bk mf flows/pb1/150s_home.yaml && MF_NAME=fj-bk mf flows/pb1/fj_full.yaml -e NOTE=Round1 -e WANT=Kettle; then
  S0=$(journal_all bk-before); PF0=$(prefs_travel); BEFORE=$(snapshot)
  echo "$(stamp) BK-1 before the backup:"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }; the photo $BEFORE"
  if MF_NAME=142b-bk mf flows/pb1/142b_backup_here.yaml -e TAG=bk; then
    SZ=$(backup_copy bk); A shell input keyevent KEYCODE_BACK; sleep 2
    if [ "${SZ:-0}" -gt 0 ] && MF_NAME=142c-bk mf flows/pb1/142c_restore.yaml -e NOTE=Round1 -e TAG=bk; then
      S1=$(journal_all bk-after); PF1=$(prefs_travel); AFTER=$(snapshot)
      echo "$(stamp) BK-1 after Delete everything and Restore:"; printf '%s\n' "$S1" | sed 's/^/  /'; echo "  prefs: ${PF1//$'\n'/, }; the photo $AFTER"
      D=$(journal_diff bk-before bk-after)
      W=""
      [ -z "$D" ] || W="$W the journal differs record by record: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-600) (journal-bk-before.json, journal-bk-after.json);"
      printf '%s' "$PF0" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi: '${PF0//$'\n'/, }');"
      [ "$PF1" = "$PF0" ] || W="$W the prefs before '${PF0//$'\n'/, }', after '${PF1//$'\n'/, }';"
      { [ "${BEFORE%% *}" != none ] && [ "$AFTER" = "$BEFORE" ]; } || W="$W the photo before '$BEFORE', after '$AFTER';"
      if [ -z "$W" ]; then row BK-1 PASS "a full journal ($SZ bytes): Delete everything, Restore: the whole journal the same record by record ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs the same (${PF1//$'\n'/, }), the photo the same name and sha256"
      else row BK-1 FAIL "$W"; fi
    else row BK-1 FAIL "the restore (flow 142c), or the file not made"; fi
  else row BK-1 FAIL "flow 142b (Back up)"; fi
else row BK-1 FAIL "the start or the full journal (flows 150s / fj_full; the step is in its log)"; fi
