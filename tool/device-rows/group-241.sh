#!/usr/bin/env bash
# #241 (App lock: Change PIN). kind=debug, zone UTC. Each row starts from a
# fresh install with the lock on (1357), so no row leans on another's state.
#   CP-1 flow 241a: no Change PIN row while the lock is off; with it on, the
#        row under the switch
#   CP-2 flow 241b: the current PIN (no Forgot PIN), the new PIN twice,
#        "PIN changed." on the App lock page, still unlocked; a cold start
#        refuses 1357 and opens with 2468
#   CP-3 flow 241c: a mismatch starts over at the new PIN's first entry
#   CP-4 flow 241d: 3 wrong on Change PIN + 2 on the lock screen = the wait
#        (the 4th still plain "Wrong PIN"); after it, 1357 opens
#   CP-5 flow 241e: 5 wrong on Change PIN: the wait there, after Back and in
#        again, and on the lock screen after a cold start
#   CP-6 flow 241f: a right PIN clears the count (AppLock._checkPin, line 601
#        at 0288a496): after a lock-screen unlock, and after a right current
#        PIN on Change PIN with no new PIN saved
#   CP-7 flow 241g: Back (the arrow on both steps, Android back) → the App
#        lock page; the PIN unchanged
#   CP-8 flow 241h in de-DE and fr-FR: the strings from the app's own ARB,
#        whole; the English title absent; shots for UX
# The control: master (no Change PIN row) fails CP-1..CP-8 at "me-lock-change".
# Waits: CP-4, CP-5 and CP-6 each sit out one 30 s wait.
. "$(dirname "$0")/lib.sh"
guard_emulator
ARB_DIR="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/l10n"
cleanup(){ RC=$?
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 9   # CP-1..CP-7, CP-8 de-DE and fr-FR
}
trap cleanup EXIT
install_verify || exit $?
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1

run_row(){ # run_row <row> <flow> <pass text> <fail text>
  if mf "flows/pb1/$2"; then row "$1" PASS "$3"; else row "$1" FAIL "$4 (flow $2; the step is in its log)"; fi
}
run_row CP-1 241a_row_when_on.yaml \
  "lock off: no Change PIN row; lock on (1357): 'Change PIN' under the switch (shots 241-lock-off, 241-lock-on)" \
  "the Change PIN row with the lock off or on"
run_row CP-2 241b_change_flow.yaml \
  "the current PIN asked first, no Forgot PIN; 2468 twice; 'PIN changed.' on the App lock page, no lock screen; a cold start refused 1357 (pin-error) and opened with 2468 (shots 241-current, 241-changed, 241-old-pin-refused)" \
  "changing 1357 to 2468"
run_row CP-3 241c_mismatch.yaml \
  "2468 then 8642: back to the new PIN's first entry on Change PIN (the current PIN not asked again, nothing saved); then 2468 twice: 'PIN changed.' (shot 241-mismatch)" \
  "a mismatch starting over"
run_row CP-4 241d_shared_wait.yaml \
  "3 wrong on Change PIN, then on the lock screen the 4th 'Wrong PIN' with the pad working and the 5th the countdown with the pad off; after it 1357 opened (shot 241-shared-wait)" \
  "the shared wait (3 + 2)"
run_row CP-5 241e_wait_holds.yaml \
  "5 wrong on Change PIN: the countdown there, again after Back and in, and on the lock screen after a cold start, the pad off each time; after it 1357 opened (shots 241-wait-on-change, 241-wait-on-lock)" \
  "the wait holding"
run_row CP-6 241f_right_pin_clears.yaml \
  "4 wrong on the lock screen + 1357: Change PIN's 1st..4th wrong plain 'Wrong PIN', the 5th the wait; after it a right current PIN then Back (no new PIN): the lock screen's next wrong plain 'Wrong PIN', no wait (shot 241-cleared)" \
  "a right PIN clearing the count"
run_row CP-7 241g_back.yaml \
  "the arrow on the current-PIN step, the arrow half way through the new PIN, and Android back: each to the App lock page, nothing saved; a cold start opened with 1357" \
  "Back from Change PIN"

arb_for(){ local f; for f in "app_${1//-/_}.arb" "app_${1%%-*}.arb"; do [ -f "$ARB_DIR/$f" ] && { echo "$ARB_DIR/$f"; return 0; }; done; return 1; }
anchor(){ local v; v=$(jq -r --arg k "$2" '.[$k] // empty' "$1"); [ -n "$v" ] || return 1; printf '%s' "$v" | sed 's/[][\.*^$?+(){}|/]/\\&/g'; }
for tag in de-DE fr-FR; do
  arb=$(arb_for "$tag") || { row "CP-8-$tag" FAIL "no ARB for $tag in $ARB_DIR"; continue; }
  ok=1; for k in meLockChangePin lockChangeCurrent lockSetPin lockConfirmPin lockPinChanged; do
    anchor "$arb" "$k" >/dev/null || { row "CP-8-$tag" FAIL "no $k in $(basename "$arb")"; ok=0; break; }; done
  [ "$ok" = 1 ] || continue
  A shell pm clear "$P" >/dev/null
  A shell cmd locale set-app-locales "$P" --locales "$tag"
  echo "$(stamp) $tag: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"
  if MF_NAME="241h-$tag" mf flows/pb1/241h_lang_fit.yaml -e LANG_TAG="$tag" \
      -e ROW="$(anchor "$arb" meLockChangePin)" -e CURRENT="$(anchor "$arb" lockChangeCurrent)" \
      -e SETPIN="$(anchor "$arb" lockSetPin)" -e CONFIRM="$(anchor "$arb" lockConfirmPin)" -e CHANGED="$(anchor "$arb" lockPinChanged)"; then
    row "CP-8-$tag" PASS "the app in $tag: '$(jq -r .meLockChangePin "$arb")', '$(jq -r .lockChangeCurrent "$arb")', '$(jq -r .lockPinChanged "$arb")' whole; no English title (shots 241-me-lock-$tag, 241-change-$tag, 241-changed-$tag)"
  else
    row "CP-8-$tag" FAIL "flow 241h in $tag; the language after it: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"
  fi
done
