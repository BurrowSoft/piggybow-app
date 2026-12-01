#!/usr/bin/env bash
# #142 (receipt photos in the backup file, newest first up to 25 MiB, and
# restored), kind=debug (staging, run-as), zone UTC. Generated pictures only:
# fixtures/receipt-test.jpg and fixtures/receipt-noise.jpg (1600 x 1600
# noise, so each kept copy stays large).
#   BP-1  one entry with a photo → Back up (the file copied from cache/export
#         while the share sheet is up; it carries the photo: far above a
#         photo-less file's size) → Delete all my data → Restore → the
#         entry's mark, and the same photo back (its name and sha256)
#   BP-2  entries with the noise photo until the kept photos pass 26.5 MiB;
#         which fit worked out from the kept files (newest first, the first
#         that doesn't fit and every older one out) → Back up, the file
#         copied, the sheet dismissed → the file's size matches the photos
#         that fit (BP-1's bytes-per-photo-byte), well short of all of them.
#         The left-out line needs a backup that went somewhere, and no share
#         target here stays on the device: ⏳, on the widget test (never an
#         account-backed target)
#   BP-3  that file restored: total − N photos come back
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-142; mkdir -p "$WORK"
DL=/sdcard/Download; PICS=/sdcard/Pictures
CAP=$((25 * 1024 * 1024))
cleanup(){
  A shell rm -f "$PICS/pb-receipt-test.jpg" "$PICS/pb-receipt-noise.jpg" >/dev/null 2>&1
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
front_is_app(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 'topResumedActivity=' | grep -q "$P/"; }

# BP-1
push_pic receipt-test.jpg pb-receipt-test.jpg
if mf flows/pb1/150s_home.yaml && MF_NAME=142e-one mf flows/pb1/142e_entry_photo.yaml -e NOTE=Receipt1; then
  P1=$(photos | head -1); S1=$(photo_sha "$P1"); B1=$(A shell run-as "$P" stat -c %s "files/receipt_photos/$P1" | tr -d '\r')
  echo "$(stamp) BP-1 kept: $P1, $B1 bytes, sha256 ${S1:0:12}"
  if MF_NAME=142b-one mf flows/pb1/142b_backup_here.yaml -e TAG=one; then
    SZ=$(backup_copy one); echo "$(stamp) BP-1 the backup file: $SZ bytes"
    A shell input keyevent KEYCODE_BACK; sleep 3
    # The file is gzip(JSON) sealed (backup_file.dart), so its size says little
    # for a receipt that compresses: the round trip is the proof
    if [ "${SZ:-0}" -gt 0 ] && MF_NAME=142c-one mf flows/pb1/142c_restore.yaml -e NOTE=Receipt1 -e TAG=one; then
      R1=$(photos | tr '\n' ' '); RS=$(photo_sha "$P1" 2>/dev/null)
      echo "$(stamp) BP-1 after the restore: $R1 (sha256 ${RS:0:12})"
      if [ "$(photos | grep -c .)" = 1 ] && [ "$RS" = "$S1" ]; then
        row BP-1 PASS "the backup ($SZ bytes, gzip inside the seal) restored after Delete all my data: 'Receipt1' back, its photo $P1 back with the same sha256 (${S1:0:12}…)"
      else
        row BP-1 FAIL "after the restore: photos '$R1', sha256 ${RS:0:12} (was ${S1:0:12})"
      fi
    else
      row BP-1 FAIL "the backup file ($SZ bytes) or the restore (flow 142c)"
    fi
  else
    row BP-1 FAIL "flow 142b (Back up)"
  fi
else
  row BP-1 FAIL "the setup (flows 150s, 142e)"
fi

# BP-2, BP-3: past the cap
A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
push_pic receipt-noise.jpg pb-receipt-noise.jpg
TOTAL=0; N=0
MF_NAME=150s-cap mf flows/pb1/150s_home.yaml || true
for i in $(seq 1 20); do
  MF_NAME="142e-cap-$i" mf flows/pb1/142e_entry_photo.yaml -e NOTE="Noise$i" || break
  N=$((N + 1))
  TOTAL=0; for f in $(photos); do TOTAL=$((TOTAL + $(A shell run-as "$P" stat -c %s "files/receipt_photos/$f" | tr -d '\r'))); done
  echo "$(stamp) BP-2 $N entries with photos, $TOTAL bytes kept"
  [ "$TOTAL" -gt $((CAP + CAP / 20)) ] && break
done
# Newest first: by each file's mtime (the copy is made at the pick, entry by entry)
# (adb shell joins its arguments for the device's shell: the format is quoted
# there, or %s is read as a file name, as in run 46738624531)
for f in $(photos); do echo "$(A shell "run-as $P stat -c '%Y %s' files/receipt_photos/$f" | tr -d '\r') $f"; done | sort -rn > "$WORK/kept.txt"
cat "$WORK/kept.txt"
EXP=$(awk -v cap="$CAP" '{ if (!full && sum + $2 <= cap) { sum += $2 } else { full = 1; out++ } } END { print out + 0 }' "$WORK/kept.txt")
FIT=$(awk -v cap="$CAP" '{ if (!full && sum + $2 <= cap) { sum += $2 } else { full = 1 } } END { print sum + 0 }' "$WORK/kept.txt")
echo "$(stamp) BP-2 kept $N photos, $TOTAL bytes; expected in the file: $FIT bytes of photos, $EXP left out"
if [ "$TOTAL" -le "$CAP" ]; then
  row BP-2 FAIL "only $TOTAL bytes of photos after $N entries: not past the 25 MiB cap"
elif MF_NAME=142b-cap mf flows/pb1/142b_backup_here.yaml -e TAG=cap; then
  SZ2=$(backup_copy cap); echo "$(stamp) BP-2 the backup file: $SZ2 bytes"
  # The sheet dismissed: no target on this image stays on the device (only
  # Nearby Share, Drive, Gmail), so the left-out line (shown only after a
  # backup that went somewhere) rests on the widget test.
  A shell input keyevent KEYCODE_BACK; sleep 3
  # Noise photos don't compress: the sealed file is base64 of gzip of the
  # JSON, the photos in base64, so ~1.30-1.40 bytes per photo byte that fit
  # (1.337 in run 46738624531, where 16 of 18 fit); it must fall in that band
  # for the photos that fit and stay well below all of them.
  VERDICT=$(python3 -c "
fit, allp, sz = $FIT, $TOTAL, $SZ2
r = sz / max(fit, 1)
ok = sz > 0 and fit > 0 and 1.30 <= r <= 1.40 and sz < 1.30 * allp * 0.97
print(('ok' if ok else 'no') + f' ratio={r:.3f} per photo byte that fits; all {allp} bytes would be ~{1.337 * allp:.0f}')
" 2>&1)
  echo "$(stamp) BP-2 $VERDICT"
  case "$VERDICT" in
    ok*) row BP-2 PASS "$N photos, $TOTAL bytes kept (over 25 MiB): the backup file is $SZ2 bytes, as the $((N - EXP)) newest that fit ($FIT bytes) and not all $N ($VERDICT). The left-out line ⏳: no share target on this image stays on the device; the widget test covers it" ;;
    *) row BP-2 FAIL "the capped file: $SZ2 bytes ($VERDICT; sizes in kept.txt)" ;;
  esac
  # BP-3
  if [ "${SZ2:-0}" -gt 0 ] && MF_NAME=142c-cap mf flows/pb1/142c_restore.yaml -e NOTE="Noise$N" -e TAG=cap; then
    BACK=$(photos | grep -c .); WANT=$((N - EXP))
    echo "$(stamp) BP-3 photos after the restore: $BACK (want $WANT)"
    if [ "$BACK" = "$WANT" ]; then row BP-3 PASS "the capped file restored: $BACK photos back of $N ($EXP left out, the oldest)"; else row BP-3 FAIL "the capped file restored: $BACK photos back, $WANT expected"; fi
  else
    row BP-3 FAIL "the restore of the capped file (flow 142c)"
  fi
else
  row BP-2 FAIL "flow 142b (Back up) at the cap"; row BP-3 FAIL "not reached"
fi
