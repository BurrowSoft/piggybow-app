#!/usr/bin/env bash
# Probe for F-LOCK-OFF's fingerprint rows (LO-8, LO-9): can the CI
# emulator enroll a fingerprint, and does `emu finger touch` then tell an
# enrolled finger from another? No app involved: the device's own keyguard
# is the judge. The emulator gets its own screen lock (PIN 1111) for this;
# it's a throwaway CI image. This script refuses any serial that isn't an
# emulator (lib.sh's guard).
#   FP-1 enrollment: Settings' enroll flow, driven from uiautomator dumps
#        (confirm the PIN, accept the intro screens, touch the sensor until
#        done); then dumpsys fingerprint must count 1 enrolled print.
#   FP-2 control: the screen locked, `finger touch 2` (never enrolled): the
#        keyguard stays.
#   FP-3 the screen locked, `finger touch 1`: the keyguard goes.
# Every dump (fp-NN.xml), screenshot and dumpsys excerpt is kept.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 3   # FP-1..FP-3
}
trap cleanup EXIT

dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/fp.xml >/dev/null 2>&1; A pull /sdcard/fp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/fp.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
# Every node's text or content-desc, one per line (for the log).
texts(){ perl -ne 'while (/<node\s([^>]*?)\/?>/g) { my $a=$1; for my $k ("text","content-desc") { print "$1\n" if $a =~ /\b$k="([^"]+)"/ } }' "$1" | sort -u; }
# The centre of the first clickable node whose text matches the regex $2 (case-insensitive), as "x y".
centre_of(){ perl -e '
  my ($f, $re) = @ARGV; local $/; open my $h, "<", $f or exit 1; my $x = <$h>;
  while ($x =~ /<node\s([^>]*?)\/?>/g) { my $a = $1;
    my ($t) = $a =~ /\btext="([^"]*)"/; next unless defined $t && $t =~ /^(?:$re)$/i;
    my ($x1,$y1,$x2,$y2) = $a =~ /bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/ or next;
    print int(($x1+$x2)/2), " ", int(($y1+$y2)/2), "\n"; exit 0 }
  exit 1' "$1" "$2"; }
has_password_field(){ grep -q 'password="true"' "$1"; }
enrolled_count(){ # the number of enrolled prints dumpsys reports for user 0; empty when unreadable
  A shell dumpsys fingerprint 2>/dev/null | tr -d '\r' | perl -ne 'if (/"count"\s*:\s*(\d+)/) { print "$1\n"; exit }'
}
keyguard(){ # "showing" / "gone" / "unknown", from dumpsys window
  local w; w=$(A shell dumpsys window 2>/dev/null | tr -d '\r')
  echo "$w" | grep -oE '(mDreamingLockscreen|isKeyguardShowing|mShowingLockscreen|KeyguardShowing)=(true|false)' | sort -u | sed 's/^/    /' >&2
  if echo "$w" | grep -qE '(isKeyguardShowing|mShowingLockscreen|mDreamingLockscreen)=true'; then echo showing
  elif echo "$w" | grep -qE '(isKeyguardShowing|mShowingLockscreen)=false'; then echo gone
  else echo unknown; fi
}

echo "$(stamp) fingerprint HAL before:"
A shell dumpsys fingerprint 2>/dev/null | tr -d '\r' | head -15 | sed 's/^/    /'
echo "$(stamp) enrolled before: '$(enrolled_count)'"

# The device's screen lock: needed before any fingerprint can be enrolled.
echo "$(stamp) locksettings set-pin 1111: $(A shell locksettings set-pin 1111 2>&1 | tr -d '\r' | head -2)"
A shell input keyevent 82 >/dev/null 2>&1   # wake / menu
A shell am start -a android.settings.FINGERPRINT_ENROLL >/dev/null 2>&1 \
  || A shell am start -a android.settings.BIOMETRIC_ENROLL >/dev/null 2>&1
sleep 3

# Drive the enroll flow: up to 40 steps. Never tap Skip / Cancel / No thanks.
GO='I agree|Agree|More|Next|Start|Continue|Got it|OK|Done'
done_seen=0; i=0
while [ $i -lt 40 ]; do
  i=$((i + 1)); n=$(printf 'fp-%02d' $i)
  dump "$n" || { echo "$(stamp) $n: no dump"; sleep 2; continue; }
  echo "$(stamp) $n: $(texts "$OUT/$n.xml" | tr '\n' '|' | cut -c1-300)"
  if has_password_field "$OUT/$n.xml"; then
    echo "$(stamp)   the PIN asked: 1111 + Enter"; A shell input text 1111; A shell input keyevent 66; sleep 3; continue
  fi
  if c=$(centre_of "$OUT/$n.xml" 'Done'); then
    echo "$(stamp)   Done at $c"; A shell input tap $c; done_seen=1; sleep 2; break
  fi
  if c=$(centre_of "$OUT/$n.xml" "$GO"); then
    echo "$(stamp)   tap $c"; A shell input tap $c; sleep 2; continue
  fi
  # The sensor screen (or an unknown one): one touch and lift of finger 1.
  echo "$(stamp)   finger 1 touch"; A emu finger touch 1 >/dev/null 2>&1; sleep 1; A emu finger remove 1 >/dev/null 2>&1; sleep 1
done
snap fp-after-enroll
E=$(enrolled_count)
echo "$(stamp) dumpsys fingerprint after:"
A shell dumpsys fingerprint 2>/dev/null | tr -d '\r' | head -15 | sed 's/^/    /'
if [ -n "$E" ] && [ "$E" -ge 1 ]; then
  row FP-1 PASS "enrolled: dumpsys fingerprint counts $E print(s) after $i steps (Done seen: $done_seen; dumps fp-01..$(printf '%02d' $i), shot fp-after-enroll)"
else
  row FP-1 FAIL "not enrolled after $i steps: dumpsys count '${E:-unreadable}' (Done seen: $done_seen; dumps fp-01..$(printf '%02d' $i), shot fp-after-enroll)"
  exit 1   # FP-2/3 mean nothing without a print
fi

# Lock the screen, wake it: the keyguard asks.
lock_and_wake(){ A shell input keyevent 26; sleep 2; A shell input keyevent 224; sleep 2; }
lock_and_wake
K0=$(keyguard); snap fp-locked
echo "$(stamp) keyguard after lock + wake: $K0"
A emu finger touch 2 >/dev/null 2>&1; sleep 1; A emu finger remove 2 >/dev/null 2>&1; sleep 2
K2=$(keyguard); snap fp-after-finger-2
if [ "$K0" = showing ] && [ "$K2" = showing ]; then
  row FP-2 PASS "finger 2 (never enrolled): the keyguard stays (before: $K0, after: $K2; shots fp-locked, fp-after-finger-2)"
else
  row FP-2 FAIL "finger 2: keyguard before '$K0', after '$K2' (wanted showing, showing; shots fp-locked, fp-after-finger-2)"
fi
A emu finger touch 1 >/dev/null 2>&1; sleep 1; A emu finger remove 1 >/dev/null 2>&1; sleep 2
K1=$(keyguard); snap fp-after-finger-1
if [ "$K2" = showing ] && [ "$K1" = gone ]; then
  row FP-3 PASS "finger 1 (enrolled): the keyguard goes (before: $K2, after: $K1; shot fp-after-finger-1)"
else
  row FP-3 FAIL "finger 1: keyguard before '$K2', after '$K1' (wanted showing, gone; shot fp-after-finger-1)"
fi
