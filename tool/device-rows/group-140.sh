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
#   RP-6  F-140-1: the amount's keyboard still up, Add a receipt photo shows
#         the Take / Choose / Cancel sheet (3 tries)
#   RP-7  INFO for UX: "Don't keep activities" on while the picker is up;
#         back in Piggybow, the sheet, its draft, the photo, any crash, and
#         the photo folder before and after a restart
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
  A shell settings put global always_finish_activities "${DKA0:-0}" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT

# MF-1 (no device needed; its own rows)
bash "$HERE/manifest-components.sh" || true
install_verify || exit $?

photos(){ A shell run-as "$P" ls -A "$D" 2>/dev/null | tr -d '\r' | grep . ; }
ls_photos(){ echo "$(stamp) $1: $(A shell run-as "$P" ls -la "$D" 2>&1 | tr -d '\r' | tr '\n' '|')"; }
# What's in front: the top resumed activity (mCurrentFocus named the
# launcher while the photo picker's sheet was up, in the first run)
top_activity(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -E 'topResumedActivity=' | sed 's/^ *//'; }
app_pid(){ A shell pidof "$P" 2>/dev/null | tr -d '\r'; }
diag(){ # diag <tag>: what's in front, whether Piggybow's process lives, the crash buffer
  echo "$(stamp) $1 top: $(top_activity)"
  echo "$(stamp) $1 Piggybow pid: '$(app_pid)'"
  A logcat -b crash -d > "$OUT/crash-$1.txt" 2>/dev/null
  echo "$(stamp) $1 crash buffer: $(grep -c . "$OUT/crash-$1.txt") lines, $(grep -c "$P" "$OUT/crash-$1.txt") naming Piggybow"
}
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
pick_from_picker(){ # pick_from_picker <row>: logs what's up, then the pick flow
  diag "$1-picker"
  local t; t=$(top_activity)
  case "$t" in
    *providers.media*|*[Pp]hoto[Pp]icker*) PICKER="Android's photo picker" ;;
    *documentsui*) PICKER="the file picker (DocumentsUI)" ;;
    *) PICKER="the window in front: $t" ;;
  esac
  MF_NAME="$1-pick" mf flows/pb1/140p_pick.yaml
}

# The test receipt, pushed and scanned; its own markers checked (the control)
SRCINFO=$(jpeg_info "$SRC"); echo "$(stamp) the source: $SRCINFO"
A push "$SRC" "$PIC" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PIC" >/dev/null 2>&1
sleep 3
PIC0=$(pic_sha); echo "$(stamp) $PIC sha256 $PIC0"
A logcat -b crash -c >/dev/null 2>&1
echo "$(stamp) the camera intent resolves to: $(A shell cmd package resolve-activity --brief -a android.media.action.IMAGE_CAPTURE 2>&1 | tr -d '\r' | tail -1)"

# RP-1
RP1=0; PICKER="not reached"
if MF_NAME=140a-choose mf flows/pb1/140a_pick_open.yaml -e SOURCE=photo-choose \
   && pick_from_picker RP-1 && mf flows/pb1/140b_after_pick.yaml; then
  RP1=1
  row RP-1 PASS "Add a receipt photo → Choose → $PICKER → the test receipt; the sheet shows the thumbnail, Replace, Remove; the viewer opens and closes; Add; Timeline: 'Has a receipt photo' (shots 140-*)"
else
  diag RP-1-end; snap RP-1-end
  row RP-1 FAIL "the pick ($PICKER; the step is in the flows' logs; shot RP-1-end)"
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
  diag RP-4-end; snap RP-4-end
  row RP-4 FAIL "the second pick ($PICKER; the step is in the flows' logs; shot RP-4-end)"
fi

# RP-6 (F-140-1): the amount just typed, its keyboard up, Add a receipt photo
# in the middle of the sheet and tapped as it is: the choice sheet must show.
# Three tries from a fresh start; the keyboard's state logged before each tap.
ime(){ A shell dumpsys input_method 2>/dev/null | tr -d '\r' | grep -m1 -oE 'mInputShown=(true|false)'; }
OK6=0; KB6=0; NOTE6=""
for i in 1 2 3; do
  if MF_NAME="140k-$i" mf flows/pb1/140k_keyboard_up.yaml; then
    K=$(ime); echo "$(stamp) RP-6 try $i before the tap: $K"
    [ "$K" = "mInputShown=true" ] && KB6=$((KB6 + 1))
    if MF_NAME="140k2-$i" mf flows/pb1/140k2_tap_photo_row.yaml; then
      OK6=$((OK6 + 1)); NOTE6="$NOTE6 try$i:shown($K)"
    else
      snap "RP-6-try$i"; NOTE6="$NOTE6 try$i:NOT-shown($K, after: $(ime))"
    fi
  else
    NOTE6="$NOTE6 try$i:setup-failed"
  fi
done
if [ "$OK6" = 3 ]; then
  row RP-6 PASS "with the amount's keyboard up ($KB6 of 3 tries logged it shown), Add a receipt photo shows the Take / Choose / Cancel sheet 3 of 3 (shots 140-kb-*):$NOTE6"
else
  row RP-6 FAIL "F-140-1: with the amount's keyboard up ($KB6 of 3 tries logged it shown), the choice sheet showed $OK6 of 3 (shots RP-6-try*, 140-kb-before):$NOTE6"
fi

# RP-7 (INFO, evidence for UX): "Don't keep activities" on while the photo
# picker is up. Back in Piggybow: the screen (the sheet and its draft, the
# photo), any crash, and the photo folder before and after a restart. The
# setting is 1 only from the choice sheet to the pick's return, then put back
# (and again in cleanup).
DKA0=$(A shell settings get global always_finish_activities | tr -d '\r'); [ "$DKA0" = 1 ] || DKA0=0
echo "$(stamp) RP-7 always_finish_activities before: $DKA0"
A logcat -b crash -c >/dev/null 2>&1
NOTE7="the setup flow failed"
if MF_NAME=140d1 mf flows/pb1/140d1_dka_sheet.yaml; then
  A shell settings put global always_finish_activities 1
  echo "$(stamp) RP-7 always_finish_activities now: $(A shell settings get global always_finish_activities | tr -d '\r')"
  NOTE7="Choose failed"
  if MF_NAME=140d2 mf flows/pb1/140d2_dka_choose.yaml; then
    MA=$(A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -c "$P/.*MainActivity")
    diag RP-7-picker
    echo "$(stamp) RP-7 while the picker is up: $MA activity records of Piggybow's MainActivity in the stack"
    if MF_NAME=140d-pick mf flows/pb1/140p_pick.yaml; then PK=picked; else PK="the pick flow failed"; fi
    sleep 5
    diag RP-7-back; snap RP-7-back
    A shell settings put global always_finish_activities "$DKA0"
    A shell uiautomator dump /sdcard/rp7.xml >/dev/null 2>&1
    A pull /sdcard/rp7.xml "$OUT/rp7-ui.xml" >/dev/null 2>&1; A shell rm -f /sdcard/rp7.xml
    UI=$(tr '>' '\n' < "$OUT/rp7-ui.xml" 2>/dev/null | grep -F "package=\"$P\"")
    IDS=$(printf '%s\n' "$UI" | grep -oE 'resource-id="[a-z][a-z0-9-]*"' | sed 's/resource-id=//; s/"//g' | sort -u | tr '\n' ' ')
    TXT=$(printf '%s\n' "$UI" | grep -oE '(text|content-desc)="[^"]*(12|Lunch receipt|receipt photo)[^"]*"' | sort -u | tr '\n' ' ')
    echo "$(stamp) RP-7 back in Piggybow, ids: $IDS"
    echo "$(stamp) RP-7 back in Piggybow, texts: $TXT"
    ls_photos "RP-7 the folder, back from the picker"
    F7A=$(photos | tr '\n' ' ')
    CR7=$(grep -c "$P" "$OUT/crash-RP-7-back.txt" 2>/dev/null)
    if MF_NAME=140d-restart mf flows/pb1/137a_relaunch.yaml; then
      sleep 2; ls_photos "RP-7 the folder, after a restart"; F7B=$(photos | tr '\n' ' ')
    else
      F7B="(the restart flow failed)"
    fi
    NOTE7="the pick: $PK; MainActivity records while the picker was up: $MA; back: top $(top_activity | grep -oE '[a-z.]+/[A-Za-z.]+' | head -1), pid '$(app_pid)', crash lines naming Piggybow: ${CR7:-0}; ids on screen: ${IDS:-none}; texts: ${TXT:-none}; the photo folder back: ${F7A:-empty}; after a restart: ${F7B:-empty}"
  fi
fi
A shell settings put global always_finish_activities "$DKA0"
echo "$(stamp) RP-7 always_finish_activities after: $(A shell settings get global always_finish_activities | tr -d '\r')"
row RP-7 INFO "Don't keep activities on while the photo picker was up: $NOTE7 (shot RP-7-back, rp7-ui.xml)"

# RP-5, best effort for the capture on this image; Piggybow's process ending
# is a FAIL (the first run found the launcher in front after Take a photo)
if MF_NAME=140a-take mf flows/pb1/140a_pick_open.yaml -e SOURCE=photo-take; then
  diag RP-5
  A logcat -d -t 800 2>/dev/null | grep -E "AndroidRuntime|FATAL|ActivityManager|ActivityTaskManager|$P|image_picker|ImagePicker|[Cc]amera" > "$OUT/logcat-RP-5.txt"
  T5=$(top_activity); PID5=$(app_pid); CR5=$(grep -c "$P" "$OUT/crash-RP-5.txt")
  case "$T5" in
    *[Cc]amera*)
      if mf flows/pb1/140cam_capture.yaml && MF_NAME=140b-camera mf flows/pb1/140b_after_pick.yaml; then
        row RP-5 PASS "Take a photo → the camera app → the shutter → Done → the sheet with its thumbnail, the viewer; Add; Timeline marks the row"
      else
        snap RP-5-camera-end; diag RP-5-end
        row RP-5 INFO "the camera app opened ($T5) but the capture didn't come back through the flows (shot RP-5-camera-end): a phone row"
      fi ;;
    *)
      snap RP-5-front
      if [ -z "$PID5" ] || [ "$CR5" != 0 ]; then
        row RP-5 FAIL "after Take a photo, Piggybow's process ended (pid '$PID5', $CR5 crash lines naming it): $T5 in front (shot RP-5-front, crash-RP-5.txt, logcat-RP-5.txt)"
      else
        row RP-5 INFO "after Take a photo, Piggybow alive (pid $PID5) with $T5 in front, no camera (shot RP-5-front, logcat-RP-5.txt)"
      fi ;;
  esac
else
  row RP-5 INFO "flow 140a with Take a photo (the step is in its log)"
fi
