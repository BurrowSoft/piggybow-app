# Fingerprint helpers for the CI emulator. Source after lib.sh (it needs A,
# stamp, snap, OUT) and after guard_emulator has run.
# Proven by group-fpprobe (run 48024348640): on the Android 14 CI image, a
# screen lock + Settings' enroll flow + `emu finger touch 1` enrolls a print;
# finger 2 is then refused and finger 1 accepted.

fp_dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/fp.xml >/dev/null 2>&1; A pull /sdcard/fp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/fp.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
# Every node's text or content-desc, one per line (for the log).
fp_texts(){ perl -ne 'while (/<node\s([^>]*?)\/?>/g) { my $a=$1; for my $k ("text","content-desc") { print "$1\n" if $a =~ /\b$k="([^"]+)"/ } }' "$1" | sort -u; }
# The centre of the first node (any node, clickable or not) whose text
# matches the regex $2 in full, case-insensitive, as "x y".
fp_centre_of(){ perl -e '
  my ($f, $re) = @ARGV; local $/; open my $h, "<", $f or exit 1; my $x = <$h>;
  while ($x =~ /<node\s([^>]*?)\/?>/g) { my $a = $1;
    my ($t) = $a =~ /\btext="([^"]*)"/; next unless defined $t && $t =~ /^(?:$re)$/i;
    my ($x1,$y1,$x2,$y2) = $a =~ /bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/ or next;
    print int(($x1+$x2)/2), " ", int(($y1+$y2)/2), "\n"; exit 0 }
  exit 1' "$1" "$2"; }
fp_has_password_field(){ grep -q 'password="true"' "$1"; }
fp_enrolled_count(){ # enrolled prints for user 0; empty when unreadable
  A shell dumpsys fingerprint 2>/dev/null | tr -d '\r' | perl -ne 'if (/"count"\s*:\s*(\d+)/) { print "$1\n"; exit }'
}
fp_touch(){ A emu finger touch "$1" >/dev/null 2>&1; sleep 1; A emu finger remove "$1" >/dev/null 2>&1; sleep 1; }
# The keyguard: "showing" / "gone" / "unknown" from dumpsys window. Reads
# isKeyguardShowing, mShowingLockscreen, mDreamingLockscreen and
# mKeyguardShowing (an image may report only that one); the raw lines go to
# stderr for the log.
fp_keyguard(){
  local w; w=$(A shell dumpsys window 2>/dev/null | tr -d '\r')
  echo "$w" | grep -oE '(isKeyguardShowing|mShowingLockscreen|mDreamingLockscreen|mKeyguardShowing)=(true|false)' | sort -u | sed 's/^/    /' >&2
  if echo "$w" | grep -qE '(isKeyguardShowing|mShowingLockscreen|mDreamingLockscreen|mKeyguardShowing)=true'; then echo showing
  elif echo "$w" | grep -qE '(isKeyguardShowing|mShowingLockscreen|mKeyguardShowing)=false'; then echo gone
  else echo unknown; fi
}

# fp_enroll: the emulator's screen lock (PIN 1111, a throwaway CI image),
# then Settings' enroll flow driven from dumps (never Skip / Cancel / No
# thanks / Do it later), finger 1 on the sensor screens. 0 when dumpsys
# counts at least one print afterwards. Dumps fp-NN.xml, shot fp-enrolled.
fp_enroll(){
  local GO='I agree|Agree|More|Next|Start|Continue|Got it|OK' i=0 n c E
  echo "$(stamp) prints before: '$(fp_enrolled_count)'"
  echo "$(stamp) locksettings set-pin 1111: $(A shell locksettings set-pin 1111 2>&1 | tr -d '\r' | head -2)"
  A shell input keyevent 82 >/dev/null 2>&1
  A shell am start -a android.settings.FINGERPRINT_ENROLL >/dev/null 2>&1 \
    || A shell am start -a android.settings.BIOMETRIC_ENROLL >/dev/null 2>&1
  sleep 3
  while [ $i -lt 40 ]; do
    i=$((i + 1)); n=$(printf 'fp-%02d' $i)
    fp_dump "$n" || { echo "$(stamp) $n: no dump"; sleep 2; continue; }
    echo "$(stamp) $n: $(fp_texts "$OUT/$n.xml" | tr '\n' '|' | cut -c1-300)"
    if fp_has_password_field "$OUT/$n.xml"; then
      echo "$(stamp)   the PIN asked: 1111 + Enter"; A shell input text 1111; A shell input keyevent 66; sleep 3; continue
    fi
    if c=$(fp_centre_of "$OUT/$n.xml" 'Done'); then echo "$(stamp)   Done at $c"; A shell input tap $c; sleep 2; break; fi
    if c=$(fp_centre_of "$OUT/$n.xml" "$GO"); then echo "$(stamp)   tap $c"; A shell input tap $c; sleep 2; continue; fi
    echo "$(stamp)   finger 1 touch"; fp_touch 1
  done
  A shell input keyevent KEYCODE_HOME >/dev/null 2>&1
  snap fp-enrolled
  E=$(fp_enrolled_count)
  echo "$(stamp) prints after $i steps: '${E:-unreadable}'"
  [ -n "$E" ] && [ "$E" -ge 1 ]
}

# fp_prompt_up <dump name> <reason regex>: the system's biometric prompt is
# on screen, showing that reason (a com.android.systemui node with that
# text, in full). Waits up to 10 s; logs the dump's texts each try.
fp_prompt_up(){
  local k
  for k in 1 2 3 4 5; do
    fp_dump "$1" || { sleep 2; continue; }
    if perl -e '
        my ($f, $re) = @ARGV; local $/; open my $h, "<", $f or exit 1; my $x = <$h>;
        while ($x =~ /<node\s([^>]*?)\/?>/g) { my $a = $1;
          next unless $a =~ /\bpackage="com\.android\.systemui"/;
          my ($t) = $a =~ /\btext="([^"]*)"/; exit 0 if defined $t && $t =~ /^(?:$re)$/ }
        exit 1' "$OUT/$1.xml" "$2"; then
      echo "$(stamp) $1: the prompt is up ($(fp_texts "$OUT/$1.xml" | tr '\n' '|' | cut -c1-200))"; return 0
    fi
    sleep 2
  done
  echo "$(stamp) $1: no prompt with '$2' ($(fp_texts "$OUT/$1.xml" 2>/dev/null | tr '\n' '|' | cut -c1-200))"; return 1
}
