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
. "$(dirname "$0")/lib.sh"
guard_emulator
SRC="$HERE/fixtures/receipt-test.jpg"
PIC=/sdcard/Pictures/pb-receipt-test.jpg
cleanup(){
  A shell rm -f "$PIC" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
A push "$SRC" "$PIC" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PIC" >/dev/null 2>&1
sleep 3

D=files/entry_draft.json
draft_here(){ [ "$(A shell run-as "$P" ls "$D" 2>/dev/null | tr -d '\r')" = "$D" ]; }
draft_body(){ A shell run-as "$P" cat "$D" 2>/dev/null | tr -d '\r'; }
draft_holds(){ local b; b=$(draft_body); printf '%s' "$b" | grep -q 'Lunch receipt' && printf '%s' "$b" | grep -q '"12'; }
files_ls(){ A shell run-as "$P" ls -A files 2>/dev/null | tr -d '\r' | tr '\n' ' '; }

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
    if mf flows/pb1/164a_add_with_photo.yaml; then row DR-2 PASS "an ordinary pick, then Add: Timeline's row 'Lunch receipt' marked 'Has a receipt photo' (shot 164-added-with-photo)"; else row DR-2 FAIL "flow 164a (the step is in its log)"; fi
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
      echo "$(stamp) $1 after the force-stop: pid '$(A shell pidof "$P" | tr -d '\r')', files/: $(files_ls)"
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
restored DR-3 164s_plain.yaml 164r_restored.yaml "closed during the pick: the next start reopened the Add sheet as typed (12, Food selected, 'Lunch receipt'), and Add saved it to Timeline"
restored DR-4 164s_lock.yaml 164l_restored_locked.yaml "with the app lock on: the lock screen first, no sheet over it; after the PIN 1357, the sheet as typed, and Add saved it"
