#!/usr/bin/env bash
# #163 (the wait list's data: the backup's schema 5, a new 4 → 5 step),
# kind=debug, zone UTC. Generated pictures only (fixtures/receipt-test.jpg).
#   WB-1  (with upgrade_from = a master sha before #163, schema 4) a backup
#         made on that older build, with one entry and its photo, restored on
#         #163's build after a fresh install: the entry back (Timeline shows
#         its note) and its photo back under the same name with the same
#         sha256
#   WB-2  a round trip on #163's build itself: an entry with its photo, Back
#         up, Delete everything, Restore: the entry and the photo back, the
#         same name and sha256
# Without upgrade_from, WB-1 is INFO (no older build in this job).
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-163; mkdir -p "$WORK"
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
snapshot(){ # "name sha" of the one photo kept
  local f; f=$(photos | head -1); [ -n "$f" ] && echo "$f $(photo_sha "$f")" || echo "none none"
}

push_pic receipt-test.jpg pb-receipt-test.jpg

# WB-1: the older build first (install_verify put UPGRADE_APK on)
if [ -n "${UPGRADE_APK:-}" ]; then
  if MF_NAME=150s-wb1 mf flows/pb1/150s_home.yaml && MF_NAME=142e-wb1 mf flows/pb1/142e_entry_photo.yaml -e NOTE=Older1; then
    OLD=$(snapshot); echo "$(stamp) WB-1 on the older build: the photo $OLD"
    if MF_NAME=142b-wb1 mf flows/pb1/142b_backup_here.yaml -e TAG=wb1; then
      SZ=$(backup_copy wb1); A shell input keyevent KEYCODE_BACK; sleep 2
      echo "$(stamp) WB-1 the older build's backup: $SZ bytes"
      A uninstall "$P" >/dev/null 2>&1
      echo "$(stamp) WB-1 #163's build, a fresh install: $(A install "$APK" | tail -1)"
      if [ "${SZ:-0}" -gt 0 ] && MF_NAME=186r-wb1 mf flows/pb1/186r_restore.yaml && MF_NAME=wb1-note mf flows/pb1/163n_note.yaml -e NOTE=Older1; then
        NEW=$(snapshot); echo "$(stamp) WB-1 after the restore on #163's build: the photo $NEW"
        if [ "${OLD%% *}" != none ] && [ "$NEW" = "$OLD" ]; then row WB-1 PASS "a schema-4 backup from the older build ($SZ bytes) restored on #163's build after a fresh install: 'Older1' back, its photo the same name and sha256 (${OLD#* })"
        else row WB-1 FAIL "the photo before '$OLD', after '$NEW'"; fi
      else row WB-1 FAIL "the restore on #163's build, or 'Older1' not on Timeline (flows 186r / 163n; the step is in its log)"; fi
    else row WB-1 FAIL "flow 142b on the older build (Back up)"; fi
  else row WB-1 FAIL "the start or the entry with a photo on the older build (flows 150s / 142e)"; fi
else
  row WB-1 INFO "no upgrade_from in this run: no older build to back up from"
  A uninstall "$P" >/dev/null 2>&1; A install "$APK" >/dev/null 2>&1
fi

# WB-2: on #163's build
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
if MF_NAME=150s-wb2 mf flows/pb1/150s_home.yaml && MF_NAME=142e-wb2 mf flows/pb1/142e_entry_photo.yaml -e NOTE=Round2; then
  BEFORE=$(snapshot)
  if MF_NAME=142b-wb2 mf flows/pb1/142b_backup_here.yaml -e TAG=wb2; then
    SZ=$(backup_copy wb2); A shell input keyevent KEYCODE_BACK; sleep 2
    if [ "${SZ:-0}" -gt 0 ] && MF_NAME=142c-wb2 mf flows/pb1/142c_restore.yaml -e NOTE=Round2 -e TAG=wb2; then
      AFTER=$(snapshot); echo "$(stamp) WB-2 the photo before '$BEFORE', after '$AFTER'"
      if [ "${BEFORE%% *}" != none ] && [ "$AFTER" = "$BEFORE" ]; then row WB-2 PASS "#163's own round trip ($SZ bytes): Delete everything, Restore: 'Round2' back, its photo the same name and sha256 (${BEFORE#* })"
      else row WB-2 FAIL "the photo before '$BEFORE', after '$AFTER'"; fi
    else row WB-2 FAIL "the restore (flow 142c), or the file not made"; fi
  else row WB-2 FAIL "flow 142b (Back up)"; fi
else row WB-2 FAIL "the start or the entry with a photo (flows 150s / 142e)"; fi
