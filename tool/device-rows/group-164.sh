#!/usr/bin/env bash
# #164 (the entry sheet comes back after Android closes the app during a
# photo pick), kind=debug (staging, run-as), zone UTC. The sheet: 12 in Food,
# the note "Lunch receipt", then Add a receipt photo → Choose, the photo
# picker left up. Android closing the app is stood in for by a force-stop
# while the picker is up (the gallery only pauses the app, RP-7 on #140);
# the camera with "Don't keep activities" is the phone's row.
#   DR-1  the draft: files/entry_draft.json written when the pick begins,
#         holding what was typed; gone once the pick answers
#   DR-2  an ordinary pick and Add still work: Timeline marks the entry
#         with its photo
#   DR-3  closed during the pick: the next start reopens the Add sheet as
#         typed (12, Food, Lunch receipt); the draft gone once the sheet has
#         it; Add saves it
#   DR-4  the same with the app lock on: the lock first, nothing of the
#         sheet over it; after the PIN, the sheet as typed
#   DR-3k the process killed (kill -9 as root, as low memory would) while
#         the picker is up, then the photo picked: Android starts Piggybow
#         again; the sheet comes back as typed WITH the picked photo (the
#         plugin's lost data), and Add saves it
#   DR-3d "Don't keep activities" on (the emulator's developer setting): the
#         pick reaches a new screen; the sheet back as typed WITH the photo
#   DR-3c (after DR-3d; DR-3c-k after DR-3k) that photo through the same compress path as an ordinary pick's
#         (DR-2): the same bytes, or the same dimensions and size within 2%
#   DR-6  Delete everything wipes a draft (entry_draft.json gone, files/
#         read), and the next start opens no sheet
#   DR-5  a draft older than a day (the clock 25 hours on) is dropped: the
#         start opens Home, no sheet, the draft gone
# (DR-3/DR-4 close the picker with Back after the force-stop: Android's photo
# picker, another process in our task, stays up otherwise, as the first run
# on d3fd1504 found.)
. "$(dirname "$0")/lib.sh"
guard_emulator
SRC="$HERE/fixtures/receipt-test.jpg"
PIC=/sdcard/Pictures/pb-receipt-test.jpg
cleanup(){
  A shell rm -f "$PIC" >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1   # DR-5 moved the clock
  A shell settings put global always_finish_activities 0 >/dev/null 2>&1   # DR-3d
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
# Root, for DR-3k's kill -9 of the app's process (run.sh roots adbd on
# google_apis images; run-as still works)
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
[ "$(A shell id -u | tr -d '\r')" = 0 ] || echo "$(stamp) no root: DR-3k will fail at its kill"
install_verify || exit $?
top_activity(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 'topResumedActivity=' | sed 's/^ *//'; }
top_is(){ top_activity | grep -qi "$1"; }
A push "$SRC" "$PIC" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PIC" >/dev/null 2>&1
sleep 3

D=files/entry_draft.json
draft_here(){ [ "$(A shell run-as "$P" ls "$D" 2>/dev/null | tr -d '\r')" = "$D" ]; }
draft_body(){ A shell run-as "$P" cat "$D" 2>/dev/null | tr -d '\r'; }
draft_holds(){ local b; b=$(draft_body); printf '%s' "$b" | grep -q 'Lunch receipt' && printf '%s' "$b" | grep -q '"12'; }
files_ls(){ A shell run-as "$P" ls -A files 2>/dev/null | tr -d '\r' | tr '\n' ' '; }
photo_info(){ # photo_info <tag>: the newest stored receipt photo: "sha16 bytes WxH", or "none"
  local f; f=$(A shell run-as "$P" ls -t files/receipt_photos 2>/dev/null | tr -d '\r' | grep -E '\.jpg$' | head -1)
  [ -n "$f" ] || { echo none; return; }
  A exec-out run-as "$P" cat "files/receipt_photos/$f" > "$T/164-$1.jpg"
  printf '%s %s %s\n' "$(sha256sum < "$T/164-$1.jpg" | cut -c1-16)" "$(wc -c < "$T/164-$1.jpg" | tr -d ' ')" "$(python3 - "$T/164-$1.jpg" <<'PY'
import sys, struct
d = open(sys.argv[1], "rb").read(); i = 2
while i < len(d) - 9:
    if d[i] != 0xFF: i += 1; continue
    m = d[i + 1]
    if m in (0xC0, 0xC1, 0xC2):
        h, w = struct.unpack(">HH", d[i + 5:i + 9]); print("%dx%d" % (w, h)); break
    i += 2 + struct.unpack(">H", d[i + 2:i + 4])[0]
else:
    print("?x?")
PY
)"
}

# DR-1, DR-2
if mf flows/pb1/164s_plain.yaml; then
  echo "$(stamp) DR-1 files/ with the picker up: $(files_ls)"
  echo "$(stamp) DR-1 the draft: $(draft_body | head -c 400)"
  if draft_here && draft_holds; then H1=1; else H1=0; fi
  if MF_NAME=164-pick mf flows/pb1/140p_pick.yaml; then
    sleep 2; echo "$(stamp) DR-1 files/ after the pick: $(files_ls)"
    if [ "$H1" = 1 ] && ! draft_here; then
      row DR-1 PASS "entry_draft.json written when the pick began (it holds 12 and 'Lunch receipt'), gone once the pick answered"
    else
      row DR-1 FAIL "the draft with the picker up: $([ "$H1" = 1 ] && echo 'there, as typed' || echo 'missing or not as typed'); after the pick: $(draft_here && echo 'still there' || echo 'gone')"
    fi
    if mf flows/pb1/164a_add_with_photo.yaml; then row DR-2 PASS "an ordinary pick, then Add: Timeline's row 'Lunch receipt' marked 'Has a receipt photo' (shot 164-added-with-photo)"; PH2=$(photo_info dr2); echo "$(stamp) DR-2's stored photo: $PH2"; else row DR-2 FAIL "flow 164a (the step is in its log)"; fi
  else
    row DR-1 FAIL "the pick (flow 140p_pick)"; row DR-2 FAIL "not reached"
  fi
else
  row DR-1 FAIL "flow 164s_plain (the setup)"; row DR-2 FAIL "not reached"
fi

restored(){ # restored <row> <setup flow> <check flow> <what>
  if MF_NAME="$1-setup" mf "flows/pb1/$2"; then
    if draft_here && draft_holds; then
      A shell am force-stop "$P"; sleep 2
      # Android's photo picker (another process, in our task) stays up after a
      # force-stop: closed with Back, as a person leaving it would, so the
      # next start is Piggybow's own
      for k in 1 2 3; do
        top_is "$P/" && break
        top_is "launcher" && break
        A shell input keyevent KEYCODE_BACK; sleep 2
      done
      echo "$(stamp) $1 after the force-stop and the picker closed: pid '$(A shell pidof "$P" | tr -d '\r')', top: $(top_activity), files/: $(files_ls)"
      if MF_NAME="$1-check" mf "flows/pb1/$3"; then
        sleep 1
        if draft_here; then row "$1" FAIL "$4: the sheet came back and Add saved, but entry_draft.json is still there"
        else row "$1" PASS "$4 (shot 164-restored-*); the draft gone once the sheet had it"; fi
      else
        row "$1" FAIL "$4: the next start (flow $3; the step is in its log)"
      fi
    else
      row "$1" FAIL "no draft as typed with the picker up: $(draft_body | head -c 200)"
    fi
  else
    row "$1" FAIL "flow $2 (the setup)"
  fi
}
restored DR-3 164s_plain.yaml 164r_restored.yaml "closed during the pick (a force-stop, then the picker left): the next start reopened the Add sheet as typed (12, Food selected, 'Lunch receipt'), and Add saved it to Timeline"

# DR-3k: the process killed (as low memory would) while the picker is up,
# then the photo picked: Android starts Piggybow again with the pick's answer
if MF_NAME=DR-3k-setup mf flows/pb1/164s_plain.yaml; then
  if draft_here && draft_holds; then
    PK=$(A shell pidof "$P" | tr -d '\r')
    A shell kill -9 "$PK" 2>&1 | head -1; sleep 2
    echo "$(stamp) DR-3k killed pid $PK; now pid '$(A shell pidof "$P" | tr -d '\r')', top: $(top_activity)"
    if MF_NAME=DR-3k-back mf flows/pb1/164k_after_kill.yaml; then
      echo "$(stamp) DR-3k back: pid '$(A shell pidof "$P" | tr -d '\r')', top: $(top_activity), files/: $(files_ls)"
      A shell uiautomator dump /sdcard/164.xml >/dev/null 2>&1; A pull /sdcard/164.xml "$OUT/164-after-kill.xml" >/dev/null 2>&1
      THUMB=$(grep -c 'resource-id="photo-thumb"' "$OUT/164-after-kill.xml" 2>/dev/null)
      echo "$(stamp) DR-3k the photo on the restored sheet: $([ "${THUMB:-0}" -gt 0 ] && echo attached || echo 'not attached')"
      if MF_NAME=DR-3k-check mf flows/pb1/164_sheet_check.yaml -e TAG=killed; then
        sleep 1
        if [ "${THUMB:-0}" -gt 0 ]; then
          row DR-3k PASS "the process killed while the picker was up, the photo picked: Piggybow came back with the Add sheet as typed (12, Food, 'Lunch receipt') and the picked photo attached (the lost data), and Add saved it; the draft $(draft_here && echo 'still there' || echo gone) (shot 164-after-kill)"
          # DR-3c: the photo that came back went through the same compress path
          # as an ordinary pick (the same source picture): the same bytes, or
          # at least the same size class and pixel dimensions
          PH3=$(photo_info dr3k); echo "$(stamp) DR-3k's stored photo: $PH3 (DR-2's: ${PH2:-not read})"
          read -r s2 b2 d2 <<<"${PH2:-none}"; read -r s3 b3 d3 <<<"$PH3"
          if [ "$s2" = none ] || [ "$s3" = none ] || [ -z "${PH2:-}" ]; then row DR-3c-k FAIL "a stored photo not read (DR-2 '${PH2:-not read}', DR-3k '$PH3')"
          elif [ "$s3" = "$s2" ]; then row DR-3c-k PASS "the restored pick's stored photo is byte for byte the ordinary pick's ($s3, $b3 bytes, $d3): the same compress path"
          elif [ "$d3" = "$d2" ] && [ "$d3" != "?x?" ] && awk -v a="$b2" -v b="$b3" 'BEGIN { exit !(b >= a * 0.98 && b <= a * 1.02) }'; then row DR-3c-k PASS "the restored pick's stored photo has the ordinary pick's dimensions ($d3) and size within 2% ($b2 → $b3 bytes): the same compress path (bytes differ: $s2 / $s3)"
          else row DR-3c-k FAIL "the restored pick's stored photo ($PH3) isn't the ordinary pick's ($PH2): another path?"; fi
        else
          row DR-3k FAIL "the sheet came back as typed and Add saved it, but the picked photo was NOT attached (the lost data read before it was stored?) (shot 164-after-kill, 164-after-kill.xml)"
        fi
      else
        row DR-3k FAIL "after the kill and the pick, the sheet as typed didn't come back (flow 164_sheet_check; shot 164-after-kill)"
      fi
    else
      # Seen on d3fd1504 (run 46734798884): Android drops an activity whose
      # process dies while it's only paused under the picker's sheet (no saved
      # state), so the pick's answer has nowhere to go and the launcher comes
      # back. Not low memory's path (that kills stopped apps, as behind a
      # full-screen camera on a phone): recorded, then the next start.
      echo "$(stamp) DR-3k after the pick: top $(top_activity), pid '$(A shell pidof "$P" | tr -d '\r')', files/: $(files_ls)"
      if MF_NAME=DR-3k-start mf flows/pb1/164r_restored.yaml; then
        row DR-3k INFO "killed while only paused under the photo picker: Android dropped Piggybow's screen, so the pick went nowhere (the launcher came back); the next start reopened the Add sheet as typed and Add saved it (the photo not carried: no screen took the pick). The lost-data path (the camera, full-screen) is a phone row"
      else
        row DR-3k INFO "killed while only paused under the photo picker: the launcher came back after the pick, and the next start didn't bring the sheet back (flow 164r's log)"
      fi
    fi
  else
    row DR-3k FAIL "no draft as typed with the picker up"
  fi
else
  row DR-3k FAIL "flow 164s_plain (the setup)"
fi
restored DR-4 164s_lock.yaml 164l_restored_locked.yaml "with the app lock on: the lock screen first, no sheet over it; after the PIN 1357, the sheet as typed, and Add saved it"

# DR-6: Delete everything wipes a draft. A real draft's body (from the
# picker setup) kept; the start that brings the sheet back, the sheet closed
# with its ✕ (it drops that draft), Me; the body written back to
# entry_draft.json with Piggybow in front on Me (no launch after, so it isn't
# read again); Me → Delete all my data (flow 164d, no launch): the file gone
# (read where files/ is still readable: no pass by not looking), and the next
# start opens Home with no sheet.
if MF_NAME=DR-6-setup mf flows/pb1/164s_plain.yaml && draft_here && draft_holds; then
  BODY=$(draft_body); A shell am force-stop "$P"; A shell input keyevent KEYCODE_BACK; sleep 1
  if MF_NAME=DR-6-me mf flows/pb1/164c_close_to_me.yaml -e TAG=dr6; then
    B=$(printf '%s' "$BODY" | base64 -w0)
    A shell "run-as $P sh -c 'echo $B | base64 -d > $D'"
    if draft_here && draft_holds && MF_NAME=DR-6-delete mf flows/pb1/164d_delete_here.yaml; then
      LS=$(files_ls); A shell am force-stop "$P"
      if [ -n "$LS" ] && ! draft_here && MF_NAME=DR-6-after mf flows/pb1/164o_open.yaml -e TAG=dr6-after; then
        sleep 4; A shell uiautomator dump /sdcard/164.xml >/dev/null 2>&1; A pull /sdcard/164.xml "$OUT/164-dr6.xml" >/dev/null 2>&1
        if grep -q 'resource-id="tab-home"' "$OUT/164-dr6.xml" && ! grep -q 'resource-id="add-amount"' "$OUT/164-dr6.xml"; then
          row DR-6 PASS "a draft in entry_draft.json under Me, then Delete all my data: the draft gone (files/ read: $LS), and the next start opened Home with no sheet, 4 s after the tabs (shot 164-open-dr6-after)"
        else row DR-6 FAIL "after Delete all my data the next start showed the sheet, or not Home (164-dr6.xml)"; fi
      else row DR-6 FAIL "after Delete all my data: files/ '$LS', the draft $(draft_here && echo 'STILL THERE' || echo gone)"; fi
    else row DR-6 FAIL "the draft written back while on Me ($(draft_here && echo there || echo 'not there')), or Delete all my data (flow 164d)"; fi
  else row DR-6 FAIL "the start with the draft: the sheet, its ✕, then Me (flow 164c)"; fi
else row DR-6 FAIL "no draft as typed with the picker up (flow 164s_plain)"; fi

# DR-3d: Android's "Don't keep activities" (the emulator's developer setting,
# always_finish_activities; never a phone's): Piggybow's screen is finished
# as the photo picker opens, so the pick's answer reaches a new one (the
# plugin's lost data, as behind a phone's full-screen camera). The sheet
# comes back as typed WITH the picked photo; Add saves it; then DR-3c: that
# photo through the ordinary pick's compress path.
A shell settings put global always_finish_activities 1
echo "$(stamp) DR-3d always_finish_activities: $(A shell settings get global always_finish_activities | tr -d '\r')"
if MF_NAME=DR-3d-setup mf flows/pb1/164s_plain.yaml && draft_here && draft_holds; then
  if MF_NAME=DR-3d-pick mf flows/pb1/140p_pick.yaml; then
    sleep 4; A shell uiautomator dump /sdcard/164.xml >/dev/null 2>&1; A pull /sdcard/164.xml "$OUT/164-dka.xml" >/dev/null 2>&1
    THUMB=$(grep -c 'resource-id="photo-thumb"' "$OUT/164-dka.xml" 2>/dev/null)
    AMT=$(grep -c 'resource-id="add-amount"' "$OUT/164-dka.xml" 2>/dev/null)
    echo "$(stamp) DR-3d after the pick: top $(top_activity); the sheet $([ "${AMT:-0}" -gt 0 ] && echo up || echo 'not in the dump'), the photo $([ "${THUMB:-0}" -gt 0 ] && echo attached || echo 'not attached')"
    if MF_NAME=DR-3d-check mf flows/pb1/164_sheet_check.yaml -e TAG=dka; then
      if [ "${THUMB:-0}" -gt 0 ]; then
        row DR-3d PASS "\"Don't keep activities\" on: Piggybow's screen finished as the picker opened; the pick came back to a new one with the Add sheet as typed (12, Food, 'Lunch receipt') and the photo attached, and Add saved it (164-dka.xml)"
        PH3=$(photo_info dr3d); echo "$(stamp) DR-3d's stored photo: $PH3 (DR-2's: ${PH2:-not read})"
        read -r s2 b2 d2 <<<"${PH2:-none}"; read -r s3 b3 d3 <<<"$PH3"
        if [ -z "${PH2:-}" ] || [ "$s2" = none ] || [ "$s3" = none ]; then row DR-3c FAIL "a stored photo not read (DR-2 '${PH2:-not read}', DR-3d '$PH3')"
        elif [ "$s3" = "$s2" ]; then row DR-3c PASS "the photo that came back is stored byte for byte as the ordinary pick's ($s3, $b3 bytes, $d3): the same compress path"
        elif [ "$d3" = "$d2" ] && [ "$d3" != "?x?" ] && awk -v a="$b2" -v b="$b3" 'BEGIN { exit !(b >= a * 0.98 && b <= a * 1.02) }'; then row DR-3c PASS "the photo that came back has the ordinary pick's dimensions ($d3) and size within 2% ($b2 → $b3 bytes): the same compress path (bytes differ: $s2 / $s3)"
        else row DR-3c FAIL "the photo that came back ($PH3) isn't stored as the ordinary pick's ($PH2): another path?"; fi
      else row DR-3d FAIL "the sheet came back as typed and Add saved it, but the picked photo was NOT attached (164-dka.xml)"; row DR-3c FAIL "no photo came back to compare"; fi
    else row DR-3d FAIL "after the pick, the sheet as typed didn't come back, or Add (flow 164_sheet_check; 164-dka.xml)"; fi
  else row DR-3d FAIL "the pick (flow 140p_pick) with Don't keep activities on"; fi
else row DR-3d FAIL "no draft as typed with the picker up (flow 164s_plain), Don't keep activities on"; fi
A shell settings put global always_finish_activities 0

# DR-5: a draft older than a day is dropped. The picker up, the app
# stopped, the clock 25 hours on (root): the next start opens Home, no sheet,
# and the draft is gone.
if MF_NAME=DR-5-setup mf flows/pb1/164s_plain.yaml && draft_here && draft_holds; then
  A shell am force-stop "$P"; A shell input keyevent KEYCODE_BACK; sleep 1
  A shell settings put global auto_time 0
  NOW=$(A shell date -u +%s | tr -d '\r'); A shell date -u "$(date -u -d "@$((NOW + 90000))" +%m%d%H%M%Y.%S)" >/dev/null
  echo "$(stamp) DR-5 the clock moved to $(A shell date -u | tr -d '\r')"
  if MF_NAME=DR-5-open mf flows/pb1/164o_open.yaml -e TAG=dr5; then
    sleep 2; A shell uiautomator dump /sdcard/164.xml >/dev/null 2>&1; A pull /sdcard/164.xml "$OUT/164-dr5.xml" >/dev/null 2>&1
    LS=$(files_ls)
    if grep -q 'resource-id="tab-home"' "$OUT/164-dr5.xml" && ! grep -q 'resource-id="add-amount"' "$OUT/164-dr5.xml" && [ -n "$LS" ] && ! draft_here; then
      row DR-5 PASS "a draft from 25 hours before: the start opened Home with no sheet (Home's tab in the dump, no amount field), and the draft is gone (files/ read: $LS) (shot 164-open-dr5)"
    else row DR-5 FAIL "a draft from 25 hours before: Home $(grep -q 'resource-id="tab-home"' "$OUT/164-dr5.xml" && echo yes || echo no), the sheet $(grep -q 'resource-id="add-amount"' "$OUT/164-dr5.xml" && echo 'BACK' || echo no), the draft $(draft_here && echo 'still there' || echo gone) (files/: '$LS')"; fi
  else row DR-5 FAIL "the start after the clock moved (flow 164o)"; fi
  A shell settings put global auto_time 1 >/dev/null 2>&1
else row DR-5 FAIL "no draft as typed with the picker up (flow 164s_plain)"; fi
