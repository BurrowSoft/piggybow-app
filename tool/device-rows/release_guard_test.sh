#!/usr/bin/env bash
# Host test for the release smokes' guard (F-RC-EXIT): release-smoke-c.sh and
# release-smoke-c5c.sh. No device: each real script runs from a temp folder
# beside a stub lib.sh, whose adb (A) answers dumpsys from $FLAGS, and whose
# rows_exit and rows_exit_want are lib.sh's own. The guard must refuse any kind
# but prod-release, and any app id but the store's, before the install; and
# after it, a debuggable package or one whose flags can't be read. The control:
# prod-release, the store's id, flags without DEBUGGABLE; it gets past the
# guard, stops at the stub, and with no row written, rows_exit_want still
# fails it.
set -u
H=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
{
  echo 'P=${APP_ID:-com.burrowsoft.piggybow.staging}; PASSES=0; FAILS=0'
  echo 'stamp(){ echo 00:00:00; }; guard_emulator(){ :; }'
  echo 'install_verify(){ echo INSTALL; }'
  echo 'A(){ case "$*" in "shell dumpsys package "*) [ -n "${FLAGS:-}" ] && echo "    pkgFlags=[ $FLAGS ]";; root) echo "PAST GUARD" > "$MARK"; exit 0;; esac; return 0; }'
  grep '^rows_exit(){' "$H/lib.sh"
  sed -n '/^rows_exit_want(){/,/^}/p' "$H/lib.sh"
} > "$T/lib.sh"
pass=0; fail=0
case_(){ # case_ <script> <name> <want in output> <must not be in output> -- env…  (every case wants a non-zero exit)
  local s=$1 name=$2 has=$3 hasnt=$4; shift 5
  local out r ok=1
  rm -f "$T/mark"
  out=$(env -u KIND -u APP_ID -u FLAGS MARK="$T/mark" "$@" bash "$T/$s" 2>&1); r=$?
  [ -f "$T/mark" ] && out="$out
$(cat "$T/mark")"
  [ $r != 0 ] || ok=0
  printf '%s' "$out" | grep -qF -- "$has" || ok=0
  [ -z "$hasnt" ] || ! printf '%s' "$out" | grep -qF -- "$hasnt" || ok=0
  if [ $ok = 1 ]; then pass=$((pass+1)); echo "ok   $s: $name (exit $r)"
  else fail=$((fail+1)); echo "FAIL $s: $name: exit $r; output: $(printf '%s' "$out" | tr '\n' '|')"; fi
}
STORE=com.burrowsoft.piggybow
for s in release-smoke-c.sh release-smoke-c5c.sh; do
  cp "$H/$s" "$T/"
  case_ $s "kind debug: refused before the install"           "kind=prod-release only" INSTALL -- KIND=debug
  case_ $s "kind unset: refused"                              "kind is 'unset'"        INSTALL --
  case_ $s "kind release (staging, not the store's): refused" "kind is 'release'"      INSTALL -- KIND=release
  case_ $s "prod-release with the staging id: refused"        "store's app id"         INSTALL -- KIND=prod-release
  case_ $s "prod-release, store id, debuggable: refused"      "is debuggable"          "PAST GUARD" -- KIND=prod-release APP_ID=$STORE "FLAGS=DEBUGGABLE HAS_CODE ALLOW_CLEAR_USER_DATA"
  case_ $s "prod-release, store id, no flags: refused"        "no pkgFlags"            "PAST GUARD" -- KIND=prod-release APP_ID=$STORE
  case_ $s "control: the store's release build gets past the guard (then 0 rows: not a pass)" "PAST GUARD" REFUSING -- KIND=prod-release APP_ID=$STORE "FLAGS=HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP"
done
echo "release_guard_test: $pass pass, $fail fail"
[ $fail = 0 ]
