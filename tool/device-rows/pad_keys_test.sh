#!/usr/bin/env bash
# Host tests for dump_in.pl's attr: mode and pad_keys.sh. No device.
# testdata/pad_master.xml is real: the pin-dots and 12 key nodes, verbatim
# (package attribute dropped), from a lock-screen uiautomator dump of a
# master build before the PIN pad fix (run 031p3, k1-start.xml): every key
# clickable="false" enabled="true". The "fixed" and "wait" dumps are made
# from it here, by changing only those two attributes.
set -u
H=$(cd "$(dirname "$0")" && pwd); DIN="perl $H/dump_in.pl"; PK="$H/pad_keys.sh"
M="$H/testdata/pad_master.xml"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok(){ pass=$((pass+1)); }
no(){ fail=$((fail+1)); echo "FAIL: $*"; }
want(){ local exp=$1; shift; local got; got=$("$@" 2>&1 | tail -1); [ "$got" = "$exp" ] && ok || no "$* → '$got', want '$exp'"; }
rc(){ local exp=$1; shift; "$@" >/dev/null 2>&1; local r=$?; [ $r = "$exp" ] && ok || no "$* → exit $r, want $exp"; }

# Derived dumps: the fix (every key clickable), and the fix in the wait
# (digits and OK off, Delete on).
perl -pe 's/clickable="false"/clickable="true"/ if /resource-id="pin-key-/' "$M" > "$T/on.xml"
perl -pe 'if (/resource-id="pin-key-(?!delete)/) { s/clickable="\w+"/clickable="false"/; s/enabled="\w+"/enabled="false"/ }
          elsif (/resource-id="pin-key-delete"/) { s/clickable="\w+"/clickable="true"/ }' "$M" > "$T/wait.xml"

# dump_in.pl attr:
want false $DIN "$M" pin-key-1 attr:clickable
want true  $DIN "$M" pin-key-1 attr:enabled
want 1     $DIN "$M" pin-key-1 attr:content-desc
want Delete $DIN "$M" pin-key-delete attr:content-desc
want 0     $DIN "$M" pin-dots attr:content-desc
want NOATTR $DIN "$M" pin-key-1 attr:nosuch;  rc 5 $DIN "$M" pin-key-1 attr:nosuch
want NOID  $DIN "$M" pin-key-x attr:clickable; rc 3 $DIN "$M" pin-key-x attr:clickable
want NODUMP $DIN "$T/none.xml" pin-key-1 attr:clickable; rc 2 $DIN "$T/none.xml" pin-key-1 attr:clickable
want true  $DIN "$T/on.xml" pin-key-ok attr:clickable
# the old modes are unchanged
want "204 967 393 1156" $DIN "$M" pin-key-1 bounds

# pad_keys.sh: each dump passes its own mode...
rc 0 "$PK" "$M" master
rc 0 "$PK" "$T/on.xml" on
rc 0 "$PK" "$T/wait.xml" wait
# ...and the red controls: the real master dump is not "on" (PP-1 would catch
# the bug) nor "wait"; the fix is not "master" (PP-0 would catch a master APK
# that already has the fix); the wait is not "on".
rc 1 "$PK" "$M" on
rc 1 "$PK" "$M" wait
rc 1 "$PK" "$T/on.xml" master
rc 1 "$PK" "$T/wait.xml" on
rc 1 "$PK" "$T/on.xml" wait
# one key off is enough to fail, and is named
perl -pe 's/clickable="true"/clickable="false"/ if /resource-id="pin-key-7"/' "$T/on.xml" > "$T/on7.xml"
want "BAD on: pin-key-7:clickable=false(want true)" "$PK" "$T/on7.xml" on
# a wrong label fails
perl -pe 's/content-desc="OK"/content-desc="Ok"/' "$T/on.xml" > "$T/onlabel.xml"
want "BAD on: pin-key-ok:content-desc=Ok(want OK)" "$PK" "$T/onlabel.xml" on
# a missing key is BAD, never read as false
grep -v 'pin-key-3"' "$T/on.xml" > "$T/no3.xml"
rc 1 "$PK" "$T/no3.xml" on
"$PK" "$T/no3.xml" on | grep -q "pin-key-3 clickable=NOID" && ok || no "missing key not logged as NOID"
# the log lines are verbatim, one a key
[ "$("$PK" "$M" master | grep -c '^pin-key-')" = 12 ] && ok || no "12 key lines"
"$PK" "$M" master | grep -qx "pin-key-delete clickable=false enabled=true content-desc=Delete" && ok || no "verbatim line"

echo "pad_keys_test: $pass passed, $fail failed"
[ $fail = 0 ]
