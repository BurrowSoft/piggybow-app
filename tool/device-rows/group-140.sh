#!/usr/bin/env bash
# #140 (receipt photos: picking, the app's copy, the sheet, the Timeline
# mark), kind=debug (staging, run-as), zone UTC. A generated test receipt
# (fixtures/receipt-test.jpg: 1500 x 3200, never a real photo, with an Exif
# segment and a comment as markers) is pushed to /sdcard/Pictures.
#   MF-1  the merged manifest of this job's APK (manifest-components.sh)
#   RP-1  Add, Add a receipt photo, Choose: the system's picker (which one is
#         logged), the test receipt; back on the sheet: the thumbnail,
#         Replace, Remove; the viewer opens and closes; Add; Timeline marks
#         the row "Has a receipt photo"
#   RP-2  the app's copy: one <v4 id>.jpg in files/receipt_photos, its long
#         side at most 1600 with the shape kept, no Exif and neither marker
#         (both in the source: the control); no picker copy left in the
#         cache; the original in Pictures untouched (the same sha256)
#   RP-3  Remove photo, then Save changes: the mark goes, and the file
#   RP-4  a photo again, then Delete everything: the folder absent or empty;
#         the original untouched
#   RP-5  the camera (best effort on this image): Take a photo → the camera
#         app → the shutter → Done → back on the sheet with the photo
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-140; mkdir -p "$WORK"
SRC="$HERE/fixtures/receipt-test.jpg"
PIC=/sdcard/Pictures/pb-receipt-test.jpg
D=files/receipt_photos
cleanup(){
  A shell rm -f "$PIC" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT

# MF-1 (no device needed; its own rows)
bash "$HERE/manifest-components.sh" || true
install_verify || exit $?

photos(){ A shell run-as "$P" ls -A "$D" 2>/dev/null | tr -d '\r' | grep . ; }
ls_photos(){ echo "$(stamp) $1: $(A shell run-as "$P" ls -la "$D" 2>&1 | tr -d '\r' | tr '\n' '|')"; }
focus(){ A shell dumpsys window 2>/dev/null | tr -d '\r' | grep -m1 -E 'mCurrentFocus=' ; }
pic_sha(){ A shell sha256sum "$PIC" 2>/dev/null | tr -d '\r' | cut -c1-64; }
jpeg_info(){ # jpeg_info <file>: "<w>x<h> exif=<0|1> exifdesc=<0|1> comment=<0|1>"
  python3 - "$1" <<'PY'
import sys
b = open(sys.argv[1], "rb").read()
w = h = 0
i = 2
while i + 9 < len(b) and b[i] == 0xFF:
    m, ln = b[i + 1], int.from_bytes(b[i + 2:i + 4], "big")
    if m in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
        h, w = int.from_bytes(b[i + 5:i + 7], "big"), int.from_bytes(b[i + 7:i + 9], "big")
        break
    i += 2 + ln
print(f"{w}x{h} exif={int(b'Exif' in b)} exifdesc={int(b'PB-TEST-EXIF' in b)} comment={int(b'PB-TEST-COMMENT' in b)}")
PY
}
pick_from_picker(){ # pick_from_picker <row>: the picker in front → the matching flow
  local f; f=$(focus); echo "$(stamp) $1 the window in front: $f"
  case "$f" in
    *providers.media*|*PhotoPicker*) PICKER="the photo picker"; MF_NAME="$1-photopicker" mf flows/pb1/140p_photopicker.yaml ;;
    *documentsui*) PICKER="the file picker (DocumentsUI)"; MF_NAME="$1-docsui" mf flows/pb1/140p_docsui.yaml ;;
    *) PICKER="unknown"; snap "$1-picker-unknown"; return 1 ;;
  esac
}

# The test receipt, pushed and scanned; its own markers checked (the control)
SRCINFO=$(jpeg_info "$SRC"); echo "$(stamp) the source: $SRCINFO"
A push "$SRC" "$PIC" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PIC" >/dev/null 2>&1
sleep 3
PIC0=$(pic_sha); echo "$(stamp) $PIC sha256 $PIC0"
echo "$(stamp) MediaStore: $(A shell content query --uri content://media/external/images/media --projection _display_name 2>/dev/null | tr -d '\r' | grep -c pb-receipt-test) row(s) named pb-receipt-test"

# RP-1
RP1=0
if MF_NAME=140a-choose mf flows/pb1/140a_pick_open.yaml -e SOURCE=photo-choose \
   && pick_from_picker RP-1 && mf flows/pb1/140b_after_pick.yaml; then
  RP1=1
  row RP-1 PASS "Add a receipt photo → Choose → $PICKER → the test receipt; the sheet shows the thumbnail, Replace, Remove; the viewer opens and closes; Add; Timeline: 'Has a receipt photo' (shots 140-*)"
else
  row RP-1 FAIL "the pick (picker: ${PICKER:-not reached}; the step is in the flows' logs)"
fi

# RP-2
if [ "$RP1" = 1 ]; then
  ls_photos "RP-2 the folder"
  NAMES=$(photos); N=$(printf '%s\n' "$NAMES" | grep -c .)
  NAME=$(printf '%s\n' "$NAMES" | head -1)
  CACHE=$(A shell run-as "$P" ls -A cache 2>/dev/null | tr -d '\r' | tr '\n' ' ')
  echo "$(stamp) RP-2 the cache: $CACHE"
  LEFT=$(printf '%s\n' $CACHE | grep -cE '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}([0-9]*\.(jpe?g|png|heic|heif|webp|gif))?|scaled_.+)$')
  PIC1=$(pic_sha)
  if [ "$N" = 1 ] && printf '%s' "$NAME" | grep -qE '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.jpg$'; then
    A exec-out run-as "$P" cat "$D/$NAME" > "$WORK/copy.jpg"
    INFO=$(jpeg_info "$WORK/copy.jpg"); BYTES=$(wc -c < "$WORK/copy.jpg")
    echo "$(stamp) RP-2 the app's copy $NAME: $BYTES bytes, $INFO"
    WH=${INFO%% *}; W=${WH%x*}; H=${WH#*x}
    LONG=$(( W > H ? W : H ))
    # the shape: 1500 x 3200 → width/height 0.469, within 1%
    SHAPE=$(python3 -c "print(int(abs($W/$H - 1500/3200) < 0.01))" 2>/dev/null || echo 0)
    case "$SRCINFO" in *"exif=1 exifdesc=1 comment=1"*) CTL=1 ;; *) CTL=0 ;; esac
    if [ "$CTL" != 1 ]; then
      row RP-2 FAIL "the control: the source lacks its markers ($SRCINFO)"
    elif [ "$LONG" -le 1600 ] && [ "$LONG" -gt 0 ] && [ "$SHAPE" = 1 ] \
       && printf '%s' "$INFO" | grep -q "exif=0 exifdesc=0 comment=0" \
       && [ "$LEFT" = 0 ] && [ -n "$PIC0" ] && [ "$PIC1" = "$PIC0" ]; then
      row RP-2 PASS "one $NAME ($BYTES bytes, ${W}x${H} from 1500x3200: long side <= 1600, the shape kept); no Exif and neither marker (the source has both); no picker copy in the cache; the original in Pictures unchanged (sha256 ${PIC0:0:12}…)"
    else
      row RP-2 FAIL "the copy ${W}x${H} ($INFO), picker leftovers in the cache: $LEFT, the original's sha256 before ${PIC0:0:12} after ${PIC1:0:12}"
    fi
  else
    row RP-2 FAIL "files/receipt_photos holds $N entries: $(printf '%s ' $NAMES)"
  fi
else
  row RP-2 FAIL "not reached (RP-1)"
fi

# RP-3
if [ "$RP1" = 1 ]; then
  if mf flows/pb1/140c_remove_photo.yaml; then
    sleep 2; ls_photos "RP-3 after Save changes"
    N=$(photos | grep -c .)
    if [ "$N" = 0 ]; then
      row RP-3 PASS "Remove photo, then Save changes: Timeline's mark gone, files/receipt_photos empty"
    else
      row RP-3 FAIL "the mark went, but files/receipt_photos holds $N entries"
    fi
  else
    row RP-3 FAIL "flow 140c (the step is in its log)"
  fi
else
  row RP-3 FAIL "not reached (RP-1)"
fi

# RP-4
if MF_NAME=140a-choose-2 mf flows/pb1/140a_pick_open.yaml -e SOURCE=photo-choose \
   && pick_from_picker RP-4 && MF_NAME=140b-2 mf flows/pb1/140b_after_pick.yaml; then
  N0=$(photos | grep -c .); ls_photos "RP-4 before Delete everything"
  if [ "$N0" != 1 ]; then
    row RP-4 FAIL "the control: one photo expected before Delete everything, $N0 listed"
  elif mf flows/pb1/137b_delete_everything.yaml; then
    sleep 2; ls_photos "RP-4 after Delete everything"
    N=$(photos | grep -c .); PIC2=$(pic_sha)
    if [ "$N" = 0 ] && [ "$PIC2" = "$PIC0" ]; then
      row RP-4 PASS "with a photo kept (1 listed), Delete everything: files/receipt_photos absent or empty; the original in Pictures unchanged"
    else
      row RP-4 FAIL "after Delete everything: $N photo entries; the original's sha256 ${PIC2:0:12} (was ${PIC0:0:12})"
    fi
  else
    row RP-4 FAIL "flow 137b (Delete everything; the step is in its log)"
  fi
else
  row RP-4 FAIL "the second pick (the step is in the flows' logs)"
fi

# RP-5, best effort: the emulator image's own camera app
if MF_NAME=140a-take mf flows/pb1/140a_pick_open.yaml -e SOURCE=photo-take; then
  F=$(focus); echo "$(stamp) RP-5 the window in front: $F"
  case "$F" in
    *[Cc]amera*)
      if mf flows/pb1/140cam_capture.yaml && MF_NAME=140b-camera mf flows/pb1/140b_after_pick.yaml; then
        row RP-5 PASS "Take a photo → the camera app → the shutter → Done → the sheet with its thumbnail, the viewer; Add; Timeline marks the row"
      else
        snap RP-5-camera-end
        row RP-5 INFO "the camera app opened ($F) but the capture didn't come back through the flows: a phone row (shot RP-5-camera-end)"
      fi ;;
    *piggybow*) snap RP-5-in-app; row RP-5 INFO "no camera app took the intent on this image: Piggybow stayed in front (shot RP-5-in-app; its message, if any, in it)" ;;
    *) snap RP-5-other; row RP-5 INFO "another window took the intent: $F (shot RP-5-other)" ;;
  esac
else
  row RP-5 INFO "flow 140a with Take a photo (the step is in its log)"
fi
