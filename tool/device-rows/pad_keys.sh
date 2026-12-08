#!/usr/bin/env bash
# pad_keys.sh <uiautomator.xml> <master|on|wait>
# The PIN pad's 12 keys (pin-key-1..9, -0, -delete, -ok) as Android's
# accessibility tree has them, which is what TalkBack reads. One line per key,
# verbatim: "pin-key-<k> clickable=<c> enabled=<e> content-desc=<d>". Then OK,
# or BAD with each key that doesn't match, and exit 1.
#   master  the bug (F-PINPAD-A11Y): every key clickable=false (no tap action
#           for a screen reader), enabled=true. PP-0's control: a master APK
#           has to show this, or the PP-1 check has no teeth.
#   on      every key clickable=true, enabled=true, labelled "0".."9",
#           "Delete", "OK" (the app in English).
#   wait    the lock's wait: digits and OK clickable=false, enabled=false;
#           Delete still clickable=true, enabled=true; the same labels.
# A key missing from the dump, or an attribute missing from its node, is BAD
# (dump_in.pl prints NOID / NOATTR): never read as "false".
set -u
X=${1:?dump}; MODE=${2:?mode}
case "$MODE" in master|on|wait) ;; *) echo "mode: master, on or wait"; exit 2;; esac
DIN="perl $(dirname "$0")/dump_in.pl"
bad=""
for k in 1 2 3 4 5 6 7 8 9 0 delete ok; do
  id="pin-key-$k"
  c=$($DIN "$X" "$id" attr:clickable); e=$($DIN "$X" "$id" attr:enabled); d=$($DIN "$X" "$id" attr:content-desc)
  echo "$id clickable=$c enabled=$e content-desc=$d"
  case "$k" in delete) want_d=Delete;; ok) want_d=OK;; *) want_d=$k;; esac
  case "$MODE" in
    master) want_c=false; want_e=true;;
    on)     want_c=true;  want_e=true;;
    wait)   if [ "$k" = delete ]; then want_c=true; want_e=true; else want_c=false; want_e=false; fi;;
  esac
  [ "$c" = "$want_c" ] || bad="$bad $id:clickable=$c(want $want_c)"
  [ "$e" = "$want_e" ] || bad="$bad $id:enabled=$e(want $want_e)"
  [ "$d" = "$want_d" ] || bad="$bad $id:content-desc=$d(want $want_d)"
done
if [ -z "$bad" ]; then echo "OK $MODE"; exit 0; fi
echo "BAD $MODE:$bad"; exit 1
