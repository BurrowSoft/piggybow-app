#!/usr/bin/env bash
# #254 (F-LOCK-OFF: turning App lock off asks first). kind=debug, zone UTC,
# upgrade_from = a master sha before #254: that APK is LO-0's control, built
# in the same job. Each row starts from a fresh install with the lock on
# (1357), so no row leans on another's state.
#   LO-0  master's APK: the switch tapped off turns the lock off at once, no
#         page (the behaviour #254 replaces). Anything else: STOP.
#   LO-1  the head: the switch off opens "Turn off app lock", the current-PIN
#         pad, no Forgot PIN, no fingerprint button (none enrolled yet)
#   LO-11 the same page's accessibility tree: the 12 keys clickable=true
#         (pad_keys.sh on), the back read "Back to App lock", the title
#   LO-2  a wrong PIN: "Wrong PIN", the lock stays on (switch; cold start)
#   LO-3  the right PIN: "App lock is off.", the switch off; no lock screen
#         after the background or a cold start
#   LO-4  Back (arrow, Android back): no change; the background and a cold
#         start still lock
#   LO-5  5 wrong here: the wait; it holds after Back and in again, and on
#         the lock screen after the background, the right PIN refused in it
#   LO-6  3 here + 2 on the lock screen start the wait (the 4th plain)
#   LO-7  Lock after → Immediately asks nothing
#   LO-10 de-DE, fr-FR: the title and the snack from the app's own ARB
#   LO-8  (after finger 1 is enrolled on the emulator) the page's prompt,
#         finger 1: off, the snack; a cold start has no lock screen
#   LO-9  finger 2 refused, the prompt cancelled: still on, nothing typed;
#         the button asks again; Back: still on; the fingerprint switch off
#         asks nothing; then no prompt, no button, and 1357 turns it off
# LO-10 runs before the enrollment: with a print on the phone, the PIN setup
# itself opens a fingerprint prompt (PinSetupPage), which LO-8/9 answer.
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/fp_lib.sh"
guard_emulator
ARB_DIR="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/l10n"
cleanup(){ RC=$?
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 13   # LO-0..LO-9, LO-10 de-DE and fr-FR, LO-11
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"
PK="$(dirname "$0")/pad_keys.sh"

if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for LO-0's control. STOP"
  row LO-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1

if MF_NAME=lo0 mf flows/pb1/lo0_master.yaml; then
  row LO-0 PASS "master's APK: the switch tapped off went off at once, no Turn off page (the old behaviour, as the control needs; shot lo0-master-off)"
else
  row LO-0 FAIL "master's APK didn't turn off at once (flow lo0_master): STOP, no other row"; exit 1
fi
upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

run_row(){ # run_row <row> <flow> <pass text> <fail text>
  if MF_NAME="$1" mf "flows/pb1/$2"; then row "$1" PASS "$3"; else row "$1" FAIL "$4 (flow $2; the step is in its log)"; fi
}

# LO-1, then LO-11 on the page it leaves open
if MF_NAME=LO-1 mf flows/pb1/lo1_page.yaml; then
  row LO-1 PASS "the switch tapped off: 'Turn off app lock', 'Enter your current PIN', no Forgot PIN, no fingerprint button, dots 0 (shot lo-page)"
  lo11=""
  rm -f "$OUT/lo11.xml"; A shell uiautomator dump /sdcard/lo.xml >/dev/null 2>&1; A pull /sdcard/lo.xml "$OUT/lo11.xml" >/dev/null 2>&1; A shell rm -f /sdcard/lo.xml
  if [ -s "$OUT/lo11.xml" ]; then
    echo "$(stamp) lo11 (on):"; "$PK" "$OUT/lo11.xml" on | sed 's/^/    /'; [ "${PIPESTATUS[0]}" = 0 ] || lo11="$lo11 a key not clickable/enabled/labelled (the lines above);"
    back=$($DIN "$OUT/lo11.xml" lock-off-back text); echo "$(stamp) lock-off-back: $back"
    case "$back" in *"Back to App lock"*) ;; *) lo11="$lo11 the back reads '$back', not 'Back to App lock';" ;; esac
    page=$($DIN "$OUT/lo11.xml" lock-off-screen text); echo "$(stamp) lock-off-screen: $(echo "$page" | cut -c1-200)"
    case "$page" in *"Turn off app lock"*) ;; *) lo11="$lo11 no 'Turn off app lock' in the page's tree;" ;; esac
  else lo11=" no dump;"; fi
  if [ -z "$lo11" ]; then row LO-11 PASS "the page's accessibility tree: all 12 keys clickable=true, enabled=true, labelled 0..9, Delete, OK; the back read 'Back to App lock'; the title 'Turn off app lock' (dump lo11.xml)"
  else row LO-11 FAIL "$lo11 (dump lo11.xml)"; fi
else
  row LO-1 FAIL "the Turn off page (flow lo1_page; the step is in its log)"
  row LO-11 FAIL "no page to read (LO-1 failed)"
fi

run_row LO-2 lo2_wrong.yaml \
  "2468: 'Wrong PIN. Try again.'; Back: the switch still on; a cold start: the lock screen, 1357 opened (shot lo-wrong)" \
  "a wrong PIN"
run_row LO-3 lo3_right.yaml \
  "1357: back on App lock, 'App lock is off.', the switch off, no Change PIN row; after the background and after a cold start, no lock screen (shot lo-off-snack)" \
  "the right PIN turning it off"
run_row LO-4 lo4_back.yaml \
  "the page's arrow, then Android back: App lock, the switch on, no snack; after the background and after a cold start, the lock screen (1357 opened)" \
  "Back changing nothing"
run_row LO-5 lo5_wait.yaml \
  "5 wrong here: the countdown, the pad off; again after Back and in; after the background the lock screen waits too; 1357 typed in it: the 1, and each later digit typed while the countdown still showed, left the dots at 0; OK (if the wait still showed) and a 5 s settle left the lock screen up (commands.json says which digits went in during the wait); after it 1357 opened; the switch still on (shots lo-wait-on-page, lo-wait-on-lock)" \
  "the wait from the Turn off page"
run_row LO-6 lo6_shared.yaml \
  "3 wrong here, then on the lock screen the 4th plain 'Wrong PIN' and the 5th the countdown; after it 1357 opened (shot lo-shared-wait)" \
  "the shared count (3 + 2)"
run_row LO-7 lo7_stricter.yaml \
  "Lock after → 1 minute, then → Immediately: each selected at once, no Turn off page; the lock still on" \
  "Lock after asking nothing"

arb_for(){ local f; for f in "app_${1//-/_}.arb" "app_${1%%-*}.arb"; do [ -f "$ARB_DIR/$f" ] && { echo "$ARB_DIR/$f"; return 0; }; done; return 1; }
arb_get(){ perl -MJSON::PP -e 'local $/; open my $h, "<:raw", $ARGV[0] or exit 1; my $j = JSON::PP->new->utf8->decode(<$h>); my $v = $j->{$ARGV[1]}; exit 1 unless defined $v && length $v; binmode STDOUT, ":utf8"; print $v' "$1" "$2"; }
anchor(){ local v; v=$(arb_get "$1" "$2") || return 1; printf '%s' "$v" | sed 's/[][\.*^$?+(){}|/]/\\&/g'; }
for tag in de-DE fr-FR; do
  arb=$(arb_for "$tag") || { row "LO-10-$tag" FAIL "no ARB for $tag in $ARB_DIR"; continue; }
  ok=1; for k in lockSetPin lockConfirmPin lockChangeCurrent lockOffTitle lockOffDone; do
    anchor "$arb" "$k" >/dev/null || { row "LO-10-$tag" FAIL "no $k in $(basename "$arb")"; ok=0; break; }; done
  [ "$ok" = 1 ] || continue
  A shell pm clear "$P" >/dev/null
  A shell cmd locale set-app-locales "$P" --locales "$tag"
  echo "$(stamp) $tag: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"
  if MF_NAME="lo10-$tag" mf flows/pb1/lo10_lang.yaml -e LANG_TAG="$tag" \
      -e SETPIN="$(anchor "$arb" lockSetPin)" -e CONFIRM="$(anchor "$arb" lockConfirmPin)" \
      -e CURRENT="$(anchor "$arb" lockChangeCurrent)" -e TITLE="$(anchor "$arb" lockOffTitle)" -e DONE="$(anchor "$arb" lockOffDone)"; then
    row "LO-10-$tag" PASS "the app in $tag: '$(arb_get "$arb" lockOffTitle)' on the page, '$(arb_get "$arb" lockOffDone)' after 1357; no English title (shots lo-page-$tag, lo-off-$tag)"
  else
    row "LO-10-$tag" FAIL "flow lo10_lang in $tag; the language after it: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"
  fi
done
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1

# The emulator's fingerprint: from here on the phone has a print, and a
# device PIN (1111). The screen stays on, so the device's own keyguard can't
# come up mid-row (as group-186n does).
# snack_seen <dump name> <text regex>: a node of the app (package $P) whose
# text or content-desc (Flutter often puts a label in content-desc only)
# matches in full, in one of up to 3 dumps taken back to back.
snack_seen(){
  local k
  for k in 1 2 3; do
    fp_dump "$1-$k" || continue
    if perl -e '
        my ($f, $p, $re) = @ARGV; local $/; open my $h, "<", $f or exit 1; my $x = <$h>;
        while ($x =~ /<node\s([^>]*?)\/?>/g) { my $a = $1;
          next unless $a =~ /\bpackage="\Q$p\E"/;
          for my $k ("text", "content-desc") {
            my ($t) = $a =~ /\b\Q$k\E="([^"]*)"/; exit 0 if defined $t && $t =~ /^(?:$re)$/ } }
        exit 1' "$OUT/$1-$k.xml" "$P" "$2"; then
      echo "$(stamp) $1-$k: the snack is there"; return 0
    fi
  done
  return 1
}
A shell svc power stayon true >/dev/null 2>&1
A shell settings put system screen_off_timeout 1800000 >/dev/null 2>&1
if fp_enroll; then
  echo "$(stamp) finger 1 enrolled"
  REASON_SETUP='Unlock Piggybow'      # lockBiometricReason (en): the setup's prompt
  REASON_OFF='Turn off app lock'      # lockOffTitle (en): the Turn off page's prompt

  # LO-8: the setup's prompt (finger 1: the app's switch on), then the page's prompt, finger 1
  lo8=""
  if MF_NAME=lo8-setup mf flows/pb1/lo8a_setup.yaml; then
    if fp_prompt_up lo8-setup-prompt "$REASON_SETUP"; then fp_touch 1; else lo8="$lo8 no setup prompt;"; fi
    if [ -z "$lo8" ] && MF_NAME=lo8-tap mf flows/pb1/lo8a2_bio_on_tap_off.yaml; then
      if fp_prompt_up lo8-prompt "$REASON_OFF"; then snap lo8-prompt
        # The snack lasts 4 s, less than a Maestro start (run 48042329827
        # missed it with the lock already off): read it here, from a shot and
        # dumps taken right after the finger lifts.
        A emu finger touch 1 >/dev/null 2>&1; sleep 0.5; A emu finger remove 1 >/dev/null 2>&1
        snack_seen lo8-snack 'App lock is off\.' || lo8="$lo8 no 'App lock is off.' within 4 s of finger 1 (dumps lo8-snack-N, shot lo8-snack);"
        snap lo8-snack   # after the dumps: the screencap would eat into the snack's 4 s
        MF_NAME=lo8-done mf flows/pb1/lo8b_bio_off_done.yaml || lo8="$lo8 not off after finger 1 (flow lo8b);"
      else lo8="$lo8 no prompt on the Turn off page;"; fi
    else [ -n "$lo8" ] || lo8="$lo8 the fingerprint switch not on, or the tap (flow lo8a2);"; fi
  else lo8="$lo8 the setup (flow lo8a_setup);"; fi
  if [ -z "$lo8" ]; then row LO-8 PASS "the page opened its prompt ('$REASON_OFF'); finger 1: 'App lock is off.' read from a dump right after it; back on App lock, the switch off, no Change PIN row; a cold start, no lock screen (shots lo8-prompt, lo8-snack, lo-bio-off)"
  else row LO-8 FAIL "$lo8"; fi

  # LO-9: finger 2, cancel; the button asks again, cancel; Back; switch off; PIN
  lo9=""
  if MF_NAME=lo9-setup mf flows/pb1/lo8a_setup.yaml && fp_prompt_up lo9-setup-prompt "$REASON_SETUP"; then
    fp_touch 1
    if MF_NAME=lo9-tap mf flows/pb1/lo8a2_bio_on_tap_off.yaml && fp_prompt_up lo9-prompt "$REASON_OFF"; then
      fp_touch 2; sleep 1
      fp_prompt_up lo9-after-finger-2 "$REASON_OFF" || lo9="$lo9 the prompt gone after finger 2;"
      snap lo9-finger-2
      A shell input keyevent KEYCODE_BACK; sleep 2   # cancel the prompt
      if MF_NAME=lo9-still-on mf flows/pb1/lo9b_bio_still_on.yaml; then
        if fp_prompt_up lo9-asked-again "$REASON_OFF"; then A shell input keyevent KEYCODE_BACK; sleep 2
          MF_NAME=lo9-end mf flows/pb1/lo9c_bio_pin_and_off.yaml || lo9="$lo9 Back / the switch off / the PIN after it (flow lo9c);"
        else lo9="$lo9 the button didn't ask again;"; fi
      else lo9="$lo9 not still on after finger 2 + cancel (flow lo9b);"; fi
    else lo9="$lo9 no prompt on the Turn off page;"; fi
  else lo9="$lo9 the setup or its prompt;"; fi
  if [ -z "$lo9" ]; then row LO-9 PASS "finger 2 refused (the prompt stayed), cancelled: still on the page, dots 0, the fingerprint button there; tapped, it asked again; cancelled, Back: the switch on; the fingerprint switch off went straight through; then no prompt and no button, and 1357 turned the lock off (shots lo9-finger-2, lo-bio-failed)"
  else row LO-9 FAIL "$lo9"; fi
else
  row LO-8 FAIL "the emulator didn't enroll a print (dumps fp-NN, shot fp-enrolled): the fingerprint rows can't run here"
  row LO-9 FAIL "no print (as LO-8)"
fi
