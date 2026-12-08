#!/usr/bin/env bash
# #260 (F-PIN-CORRUPT-INAPP: Forgot PIN on Change PIN and Turn off app lock
# when the saved PIN can't be read). kind=debug (run-as), zone UTC, en.
# The damaged PIN, with no app change: flutter_secure_storage 11.2 keeps each
# value AES-GCM-encrypted with one key and no AAD, so a value isn't tied to
# its key's name. With the app stopped, damage_pin copies app_lock.settings'
# encrypted value over app_lock.pin_hash's in the plugin's prefs file: it
# decrypts fine, to text that isn't a stored PIN (no v2:/v3:, no old salt),
# so StoredPin.parse throws FormatException: AppLock.pinDamaged.
# A cold start then locks, and no PIN can open it: finger 1 does (the lock
# set up with the fingerprint on). The phone: device PIN 1111, finger 1.
#   PC-0  control, before any swap: the lock on with 1357 + fingerprint;
#         Change PIN has no Forgot PIN; 2468 is a plain "Wrong PIN", still no
#         Forgot PIN and no "can't be read". Else STOP.
#   PC-1  damaged; in by finger 1: Change PIN, 1357 + OK: "Your saved PIN
#         can't be read." and Forgot PIN (before the check: no Forgot PIN)
#   PC-2  Forgot PIN: the in-app dialog; the phone's screen lock (finger 1)
#         → the new PIN 2468 twice → "PIN changed."; a cold start: the
#         lock screen's prompt cancelled, 2468 auto-submits and opens
#   PC-3  damaged again; in by finger 1; the fingerprint switch off (so the
#         Turn off page opens no prompt of its own); Turn off, 1357 + OK:
#         the same message; Forgot PIN → the phone's screen lock by its PIN
#         1111 → the lock off; a cold start: no lock screen
#   PC-4  a fresh install, the lock on again, damaged; in by finger 1;
#         Change PIN → Forgot PIN → Erase → Delete everything? confirmed:
#         onboarding, with no lock screen at any point of the wipe (dumps
#         back to back from the tap until onboarding, and a screen recording);
#         a cold start after: onboarding, no lock screen
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/fp_lib.sh"
guard_emulator
cleanup(){ RC=$?
  A shell rm -f /data/local/tmp/pc-fss.xml >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # PC-0..PC-4
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"
FSS=shared_prefs/FlutterSecureStorage.xml
WORK=$T/group-pincorrupt; mkdir -p "$WORK"   # the prefs copies stay out of the evidence
REASON='Unlock Piggybow'                      # lockBiometricReason (en): every prompt here
E=""                                          # the problems the helpers find, row by row

# The plugin's key names, without its prefix (never a value).
key_names(){ grep -oE 'name="[^"]*"' "$1" | sed -E 's/^name="[^_]*_//; s/"$//' | tr '\n' ' '; }

# damage_pin <tag>: the app stopped; app_lock.pin_hash's encrypted value
# replaced by app_lock.settings'; written back with run-as and read back
# byte-equal. Logs the key names and 8-hex digests of the values, never a
# value. 1 (with E) when it can't.
damage_pin(){ local in="$WORK/$1-in.xml" out="$WORK/$1-out.xml" back="$WORK/$1-back.xml" r rc
  A shell am force-stop "$P" >/dev/null 2>&1; sleep 2
  A exec-out run-as "$P" cat "$FSS" > "$in" 2>/dev/null
  echo "$(stamp) $1: $FSS keys: $(key_names "$in")"
  r=$(perl -e '
    use Digest::SHA qw(sha256_hex);
    my ($i, $o) = @ARGV; local $/; open my $h, "<", $i or exit 2; my $x = <$h>; close $h;
    my ($pin) = $x =~ /name="[^"]*_app_lock\.pin_hash">([^<]+)</ or exit 3;
    my ($set) = $x =~ /name="[^"]*_app_lock\.settings">([^<]+)</ or exit 4;
    $pin ne $set or exit 5;
    $x =~ s/(name="[^"]*_app_lock\.pin_hash">)[^<]+</$1$set</ or exit 6;
    open my $w, ">", $o or exit 7; print $w $x; close $w;
    printf "pin_hash %s -> %s (settings%s)\n", substr(sha256_hex($pin),0,8), substr(sha256_hex($set),0,8), "";' "$in" "$out"); rc=$?
  case $rc in 0) ;; 3) E="$E no app_lock.pin_hash in $FSS;"; return 1 ;; 4) E="$E no app_lock.settings in $FSS;"; return 1 ;;
    *) E="$E the prefs copy couldn't be edited (perl exit $rc);"; return 1 ;; esac
  echo "$(stamp) $1: $r"
  A push "$out" /data/local/tmp/pc-fss.xml >/dev/null 2>&1; A shell chmod 644 /data/local/tmp/pc-fss.xml
  A shell run-as "$P" cp /data/local/tmp/pc-fss.xml "$FSS" 2>&1 | tr -d '\r' | sed "s/^/$(stamp) $1: cp: /"
  A exec-out run-as "$P" cat "$FSS" > "$back" 2>/dev/null
  if ! cmp -s "$out" "$back"; then
    echo "$(stamp) $1: cp didn't land; exec-in instead"
    A exec-in run-as "$P" sh -c "cat > $FSS" < "$out"
    A exec-out run-as "$P" cat "$FSS" > "$back" 2>/dev/null
  fi
  A shell run-as "$P" rm -f "$FSS.bak" >/dev/null 2>&1   # a .bak would be restored over it at the next load
  A shell rm -f /data/local/tmp/pc-fss.xml >/dev/null 2>&1
  cmp -s "$out" "$back" || { E="$E the edited prefs didn't read back byte-equal;"; return 1; }
  echo "$(stamp) $1: written and read back byte-equal: the PIN is damaged"
}

# in_by_finger <tag>: a cold start, the lock screen, its prompt, finger 1, in.
in_by_finger(){
  MF_NAME="$1-cold" mf flows/pb1/pc_cold_locked.yaml || { E="$E no lock screen on the cold start (flow pc_cold_locked);"; return 1; }
  fp_prompt_up "$1-prompt" "$REASON" || { E="$E no fingerprint prompt on the lock screen (dump $1-prompt);"; return 1; }
  fp_touch 1
  MF_NAME="$1-in" mf flows/pb1/pc_in.yaml || { E="$E finger 1 didn't open the app (flow pc_in);"; return 1; }
}

# setup_lock <tag>: a fresh install, the lock on with 1357, the setup's
# prompt answered with finger 1: the fingerprint switch on.
setup_lock(){
  MF_NAME="$1-setup" mf flows/pb1/lo8a_setup.yaml || { E="$E the lock's setup (flow lo8a_setup);"; return 1; }
  fp_prompt_up "$1-setup-prompt" "$REASON" || { E="$E no prompt after the setup (dump $1-setup-prompt);"; return 1; }
  fp_touch 1
  MF_NAME="$1-on" mf flows/pb1/pc_bio_on.yaml || { E="$E not back on App lock with both switches on (flow pc_bio_on);"; return 1; }
}

# pad_reads <dump>: "" when the dump has "Your saved PIN can't be read." and
# pin-forgot reading "Forgot PIN?"; else the problems.
pad_reads(){ local f
  fp_dump "$1" || { E="$E no dump $1;"; return 1; }
  grep -qF "Your saved PIN can&apos;t be read." "$OUT/$1.xml" || grep -qF "Your saved PIN can't be read." "$OUT/$1.xml" \
    || E="$E no \"Your saved PIN can't be read.\" in dump $1;"
  f=$($DIN "$OUT/$1.xml" pin-forgot text); echo "$(stamp) $1: pin-forgot reads '$f'"
  case "$f" in *"Forgot PIN?"*) ;; *) E="$E pin-forgot reads '$f' (dump $1);" ;; esac
}

install_verify || exit $?
A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
A shell svc power stayon true >/dev/null 2>&1
A shell settings put system screen_off_timeout 1800000 >/dev/null 2>&1
if ! fp_enroll; then row PC-0 FAIL "finger 1 not enrolled on the emulator (fp-NN dumps): STOP, no other row"; exit 1; fi

# PC-0
E=""
setup_lock pc0 && { MF_NAME=pc0 mf flows/pb1/pc0_control.yaml || E="$E the control (flow pc0_control);"; }
if [ -z "$E" ]; then row PC-0 PASS "before any swap: the lock on with 1357 and the fingerprint; Change PIN had no Forgot PIN; 2468: 'Wrong PIN. Try again.', still no Forgot PIN, no 'can't be read' (shot pc0-wrong)"
else row PC-0 FAIL "control:$E STOP, no other row"; exit 1; fi

# PC-1, then PC-2 on the pad it leaves
E=""; pc1=no
damage_pin pc1 && in_by_finger pc1 && { MF_NAME=pc1 mf flows/pb1/pc1_change_damaged.yaml || E="$E Change PIN's pad (flow pc1_change_damaged);"; } && pad_reads pc1-pad
if [ -z "$E" ]; then pc1=yes; row PC-1 PASS "the PIN damaged (pin_hash ← settings' value, read back byte-equal); finger 1 opened the cold start; Change PIN: no Forgot PIN before the check; 1357 + OK: 'Your saved PIN can't be read.', no 'Wrong PIN', pin-forgot 'Forgot PIN?' (dump pc1-pad, shot pc1-change-damaged)"
else row PC-1 FAIL "$E"; fi

E=""
if [ "$pc1" = yes ]; then
  if MF_NAME=pc2-dialog mf flows/pb1/pc_forgot_dialog.yaml -e PICK=lock-forgot-device -e SHOT=change; then
    if fp_prompt_up pc2-prompt "$REASON"; then fp_touch 1
      MF_NAME=pc2-new mf flows/pb1/pc2_new_pin.yaml || E="$E the new PIN after the screen lock (flow pc2_new_pin);"
      if [ -z "$E" ]; then
        if MF_NAME=pc2-cold mf flows/pb1/pc_cold_locked.yaml && fp_prompt_up pc2-cold-prompt "$REASON"; then
          A shell input keyevent 4; sleep 2   # the prompt cancelled: the PIN pad
          MF_NAME=pc2-opens mf flows/pb1/pc2_new_pin_opens.yaml || E="$E 2468 didn't open the cold start (flow pc2_new_pin_opens);"
        else E="$E the cold start's lock screen or its prompt (flow pc_cold_locked, dump pc2-cold-prompt);"; fi
      fi
    else E="$E no screen-lock prompt after Use phone screen lock (dump pc2-prompt);"; fi
  else E="$E Forgot PIN's dialog (flow pc_forgot_dialog);"; fi
else E=" PC-1 failed: no damaged pad to start from;"; fi
if [ -z "$E" ]; then row PC-2 PASS "Forgot PIN: the in-app dialog ('…confirm it's you.', '…the only way to fix this…'); Use phone screen lock → the system prompt ('$REASON'), finger 1 → 'Choose a 4–6 digit PIN', 2468 twice, 'PIN changed.'; a cold start: prompt cancelled, 2468 auto-submitted (a readable v3 PIN) and opened (shots pc-forgot-change)"
else row PC-2 FAIL "$E"; fi

# PC-3: the lock (2468 now, fingerprint on) damaged again
E=""
damage_pin pc3 && in_by_finger pc3 && { MF_NAME=pc3 mf flows/pb1/pc3_off_damaged.yaml || E="$E Turn off's pad (flow pc3_off_damaged);"; } && pad_reads pc3-pad
if [ -z "$E" ]; then
  if MF_NAME=pc3-dialog mf flows/pb1/pc_forgot_dialog.yaml -e PICK=lock-forgot-device -e SHOT=off && fp_prompt_up pc3-prompt "$REASON"; then
    if c=$(fp_centre_of "$OUT/pc3-prompt.xml" 'Use PIN'); then
      echo "$(stamp) pc3: Use PIN at $c"; A shell input tap $c; sleep 3
      if fp_dump pc3-cred && fp_has_password_field "$OUT/pc3-cred.xml"; then
        A shell input text 1111; A shell input keyevent 66; sleep 3
        MF_NAME=pc3-done mf flows/pb1/pc3_off_done.yaml || E="$E not off after the phone's PIN, or a lock screen on the cold start (flow pc3_off_done);"
      else E="$E no PIN field after Use PIN (dump pc3-cred: $(fp_texts "$OUT/pc3-cred.xml" 2>/dev/null | tr '\n' '|' | cut -c1-160));"; fi
    else E="$E no 'Use PIN' on the prompt (dump pc3-prompt);"; fi
  else E="$E Forgot PIN's dialog or its prompt (flow pc_forgot_dialog, dump pc3-prompt);"; fi
fi
if [ -z "$E" ]; then row PC-3 PASS "damaged again; finger 1 opened; the fingerprint switch off; Turn off, 1357 + OK: 'Your saved PIN can't be read.', pin-forgot 'Forgot PIN?' (dump pc3-pad); Forgot PIN → the system prompt → Use PIN → 1111: App lock off, no Change PIN row; a cold start: no lock screen (shots pc3-off-damaged, pc-forgot-off)"
else row PC-3 FAIL "$E"; fi

# PC-4: erase from Change PIN; no lock screen through the wipe
E=""
setup_lock pc4 && damage_pin pc4 && in_by_finger pc4 && { MF_NAME=pc4 mf flows/pb1/pc4_erase_open.yaml || E="$E up to the confirm (flow pc4_erase_open);"; }
if [ -z "$E" ]; then
  fp_dump pc4-confirm || E="$E no dump of the confirm;"
  b=$($DIN "$OUT/pc4-confirm.xml" lock-erase-confirm bounds 2>/dev/null)
  case "$b" in [0-9]*) ;; *) E="$E lock-erase-confirm not in dump pc4-confirm ('$b');" ;; esac
fi
if [ -z "$E" ]; then
  set -- $b; cx=$(( ($1 + $3) / 2 )); cy=$(( ($2 + $4) / 2 ))
  A shell screenrecord --time-limit 25 /sdcard/pc4-wipe.mp4 >/dev/null 2>&1 & REC=$!
  sleep 1
  echo "$(stamp) pc4: lock-erase-confirm tapped at $cx $cy"; A shell input tap $cx $cy
  n=0; seen_lock=""; onb=0; before=0
  while [ $n -lt 20 ] && [ $onb -lt 2 ]; do
    n=$((n + 1)); d=$(printf 'pc4-wipe-%02d' $n)
    rm -f "$OUT/$d.xml"; A shell uiautomator dump /sdcard/pc.xml >/dev/null 2>&1; A pull /sdcard/pc.xml "$OUT/$d.xml" >/dev/null 2>&1; A shell rm -f /sdcard/pc.xml
    grep -q "<node " "$OUT/$d.xml" 2>/dev/null || { echo "$(stamp) $d: no dump"; continue; }
    ids=$(grep -oE 'resource-id="(lock-screen|lock-cover|onb-start|pin-change-screen|lock-erase-confirm)"' "$OUT/$d.xml" | sed 's/resource-id=//' | tr -d '"' | sort -u | tr '\n' ' ')
    echo "$(stamp) $d: ${ids:-(none of the watched ids)}"
    case " $ids " in *" lock-screen "*|*" lock-cover "*) seen_lock="$seen_lock $d" ;; esac
    case " $ids " in *" onb-start "*) onb=$((onb + 1)) ;; *) before=$((before + 1)) ;; esac
  done
  wait $REC 2>/dev/null; sleep 2
  A pull /sdcard/pc4-wipe.mp4 "$OUT/shots/pc4-wipe.mp4" >/dev/null 2>&1; A shell rm -f /sdcard/pc4-wipe.mp4
  [ -s "$OUT/shots/pc4-wipe.mp4" ] && echo "$(stamp) pc4: recording shots/pc4-wipe.mp4" || echo "$(stamp) pc4: no recording"
  [ -z "$seen_lock" ] || E="$E a lock screen in$seen_lock;"
  [ $onb -ge 1 ] || E="$E no onboarding within $n dumps;"
  [ -z "$E" ] && { MF_NAME=pc4-after mf flows/pb1/pc4_after.yaml || E="$E onboarding, or the cold start after (flow pc4_after);"; }
fi
if [ -z "$E" ]; then row PC-4 PASS "damaged; finger 1 opened; Change PIN → 'can't be read' → Forgot PIN → Erase → confirmed: $before dump(s) before onboarding and $onb on it (pc4-wipe-NN), none with lock-screen or lock-cover; a cold start after: onboarding, no lock screen (shots pc-forgot-erase, pc4-confirm, pc4-wipe.mp4)"
else row PC-4 FAIL "$E"; fi
